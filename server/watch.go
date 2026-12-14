package main

import (
	"bufio"
	"bytes"
	"encoding/json"
	"io"
	"os"
	"path/filepath"
	"strings"
	"time"
)

type emitTask func(string, time.Time, int64)

type taskWatcher struct {
	codex, grok string
	start       time.Time
	files       map[string]tailState
	seen        map[string]time.Time
}
type tailState struct {
	offset int64
	info   os.FileInfo
	ignore bool
}

func newWatcher(codex, grok string, start time.Time) *taskWatcher {
	return &taskWatcher{codex, grok, start, make(map[string]tailState), make(map[string]time.Time)}
}

func (s *taskWatcher) poll(emit emitTask) {
	for key, at := range s.seen {
		if time.Since(at) > time.Hour {
			delete(s.seen, key)
		}
	}
	// Only visit the providers' session trees, never workspace/project files.
	// Check old dates too: a resumed Codex thread appends to its original file.
	for _, root := range []string{s.codex, s.grok} {
		if root == "" {
			continue
		}
		codex := root == s.codex
		filepath.WalkDir(root, func(path string, d os.DirEntry, err error) error {
			if err != nil || d.Type()&os.ModeSymlink != 0 {
				return nil
			}
			if d.IsDir() {
				if strings.Count(path[len(root):], string(os.PathSeparator)) > 3 {
					return filepath.SkipDir
				}
				return nil
			}
			name := d.Name()
			if codex {
				if !strings.HasPrefix(name, "rollout-") || !strings.HasSuffix(name, ".jsonl") {
					return nil
				}
			} else if name != "events.jsonl" {
				return nil
			}
			info, err := d.Info()
			if err != nil || !info.Mode().IsRegular() || info.ModTime().Before(s.start) {
				return nil
			}
			v := s.files[path]
			if v.info != nil && os.SameFile(info, v.info) && info.Size() >= v.info.Size() {
				if v.ignore || (info.ModTime() == v.info.ModTime() && info.Size() == v.info.Size()) {
					return nil
				}
				if info.Size() == v.info.Size() {
					v = tailState{}
				}
			} else {
				v = tailState{}
			}
			s.files[path] = s.read(path, info, codex, v, emit)
			return nil
		})
	}
}

func (s *taskWatcher) read(path string, info os.FileInfo, codex bool, v tailState, emit emitTask) tailState {
	f, err := os.Open(path)
	if err != nil {
		return v
	}
	defer f.Close()
	if v.info == nil && codex {
		var meta struct {
			Type    string
			Payload struct {
				Parent string `json:"parent_thread_id"`
				Source json.RawMessage
			}
		}
		if json.NewDecoder(io.LimitReader(f, 2<<20)).Decode(&meta) != nil {
			return v
		}
		if meta.Type != "session_meta" || meta.Payload.Parent != "" || bytes.Contains(meta.Payload.Source, []byte("subagent")) {
			return tailState{info: info, ignore: true}
		}
	}
	// A resumed thread may already have gigabytes of history. Time-filter its
	// tail on the first read, then only parse newly appended, complete records.
	if v.info == nil {
		v.offset = max(0, info.Size()-(4<<20))
	}
	if _, err = f.Seek(v.offset, io.SeekStart); err != nil {
		return v
	}
	v.info = info
	reader := bufio.NewReaderSize(io.LimitReader(f, info.Size()-v.offset), 64<<10)
	var line []byte
	size := int64(0)
	for {
		raw, e := reader.ReadSlice('\n')
		size += int64(len(raw))
		if size <= 4<<20 {
			line = append(line, raw...)
		}
		if e == bufio.ErrBufferFull {
			continue
		}
		if e != nil {
			break
		} // Retry an incomplete last line on the next append.
		if size <= 4<<20 {
			s.event(path, codex, line, emit)
		}
		v.offset += size
		line = line[:0]
		size = 0
	}
	return v
}

func (s *taskWatcher) event(path string, codex bool, line []byte, emit emitTask) {
	var at time.Time
	var key, provider string
	var seconds int64
	if codex {
		if !bytes.Contains(line, []byte(`"task_complete"`)) {
			return
		}
		var e struct {
			Type      string
			Timestamp time.Time
			Payload   struct {
				Type     string
				Turn     string `json:"turn_id"`
				Duration int64  `json:"duration_ms"`
			}
		}
		if json.Unmarshal(line, &e) != nil || e.Type != "event_msg" || e.Payload.Type != "task_complete" || e.Payload.Turn == "" {
			return
		}
		key, provider, at, seconds = "c:"+e.Payload.Turn, "codex", e.Timestamp, e.Payload.Duration/1000
	} else {
		if !bytes.Contains(line, []byte(`"turn_ended"`)) {
			return
		}
		var e struct {
			Type, Outcome string
			Ts            time.Time
		}
		if json.Unmarshal(line, &e) != nil || e.Type != "turn_ended" || e.Outcome != "completed" {
			return
		}
		key, provider, at = "g:"+path+e.Ts.String(), "grok", e.Ts
	}
	if at.Before(s.start) || time.Since(at) > time.Hour || at.After(time.Now().Add(time.Minute)) {
		return
	}
	if _, seen := s.seen[key]; seen {
		return
	}
	s.seen[key] = at
	emit(provider, at, seconds)
}
