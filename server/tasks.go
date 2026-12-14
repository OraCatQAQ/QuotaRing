package main

import (
	"context"
	"crypto/subtle"
	"net/http"
	"os"
	"path/filepath"
	"strconv"
	"time"
)

// No session identifiers, workspace names, prompts or model output on the wire.
type completion struct {
	ID       int64  `json:"id"`
	Provider string `json:"provider"`
	At       int64  `json:"at"`
	Seconds  int64  `json:"seconds,omitempty"`
}
type taskPage struct {
	Cursor int64        `json:"cursor"`
	Events []completion `json:"events"`
}

// Protected by Bridge.Mutex. Bounded in-memory replay for short Wi-Fi outages.
type taskFeed struct {
	taskPage
	changed      chan struct{}
	since, until time.Time
}

func (f *taskFeed) wake() {
	if f.changed != nil {
		close(f.changed)
	}
	f.changed = make(chan struct{})
}
func (f *taskFeed) reset() {
	f.wake()
	*f = taskFeed{}
}
func (b *Bridge) allowed(hash string) bool {
	for _, h := range b.account.Devices {
		if subtle.ConstantTimeCompare([]byte(h), []byte(hash)) == 1 {
			return true
		}
	}
	return false
}
func (b *Bridge) publish(provider string, at time.Time, seconds int64) {
	switch provider {
	case "codex", "antigravity", "grok", "zcode", "test":
	default:
		return
	}
	b.Lock()
	defer b.Unlock()
	f := &b.tasks
	if len(b.account.Devices) == 0 || time.Since(at) > time.Hour || at.After(time.Now().Add(time.Minute)) {
		return
	}
	f.Cursor = max(time.Now().UnixMilli(), f.Cursor+1)
	f.Events = append(f.Events, completion{f.Cursor, provider, at.Unix(), max(0, seconds)})
	if len(f.Events) > 64 {
		f.Events = f.Events[1:]
	}
	f.wake()
}

// Each handset owns its cursor. A fresh subscription only gets the current
// watermark. A held request never blocks pairing, quota refresh or revocation.
func (b *Bridge) waitTasks(w http.ResponseWriter, r *http.Request, hash string) {
	s := r.Header.Get("X-QuotaRing-Cursor")
	after, err := strconv.ParseInt(s, 10, 64)
	if s != "" && (err != nil || after <= 0) {
		w.WriteHeader(400)
		return
	}
	wait := r.Header.Get("X-QuotaRing-Wait") == "1" && after > 0
	for {
		b.Lock()
		if !b.allowed(hash) {
			b.Unlock()
			w.WriteHeader(401)
			return
		}
		f := &b.tasks
		now := time.Now()
		if f.Cursor == 0 {
			f.Cursor = now.UnixMilli()
		}
		if !f.until.After(now) {
			f.since = now
		}
		f.until = now.Add(time.Hour)
		if !wait || after != f.Cursor {
			page := taskPage{Cursor: f.Cursor, Events: []completion{}}
			if after > 0 {
				for _, e := range f.Events {
					if e.ID > after && e.At >= now.Add(-time.Hour).Unix() {
						page.Events = append(page.Events, e)
					}
				}
			}
			b.Unlock()
			writeJSON(w, page)
			return
		}
		if f.changed == nil {
			f.wake()
		}
		ch := f.changed
		b.Unlock()
		select {
		case <-r.Context().Done():
			return
		case <-ch:
		case <-time.After(30 * time.Second):
		}
		wait = false
	}
}

func (b *Bridge) monitor(ctx context.Context, codex, grok string) {
	inbox := filepath.Join(b.dir, "signals")
	os.MkdirAll(inbox, 0700)
	var pulse time.Time
	tick := time.NewTicker(2 * time.Second)
	defer tick.Stop()
	var watcher *taskWatcher
	for {
		select {
		case <-ctx.Done():
			return
		case now := <-tick.C:
			b.Lock()
			active := b.tasks.until.After(now)
			since := b.tasks.since
			b.Unlock()
			if now.Sub(pulse) > time.Minute {
				if !active {
					drainHooks(b.dir, now, func(string, time.Time, int64) {})
				}
				os.Chtimes(inbox, now, now)
				pulse = now
			}
			if !active {
				watcher = nil
				continue
			}
			if watcher == nil || !watcher.start.Equal(since) {
				// Include events that finished between subscription and this tick.
				watcher = newWatcher(codex, grok, since)
			}
			watcher.poll(b.publish)
			drainHooks(b.dir, watcher.start, b.publish)
		}
	}
}
