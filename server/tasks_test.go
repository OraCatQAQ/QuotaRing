package main

import (
	"encoding/json"
	"fmt"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strconv"
	"strings"
	"testing"
	"time"
)

func TestCompletions(t *testing.T) {
	root := t.TempDir()
	codex, grok := filepath.Join(root, "codex"), filepath.Join(root, "grok")
	cd := filepath.Join(codex, "2025", "02", "14")
	gd := filepath.Join(grok, "workspace", "session")
	os.MkdirAll(cd, 0700)
	os.MkdirAll(gd, 0700)
	add := func(path, s string) {
		f, err := os.OpenFile(path, os.O_CREATE|os.O_APPEND|os.O_WRONLY, 0600)
		if err != nil {
			t.Fatal(err)
		}
		defer f.Close()
		if _, err = f.WriteString(s); err != nil {
			t.Fatal(err)
		}
	}
	file := filepath.Join(cd, "rollout-old.jsonl")
	now := time.Now()
	event := func(at time.Time, id string) string {
		return fmt.Sprintf(`{"timestamp":"%s","type":"event_msg","payload":{"type":"task_complete","duration_ms":5234,"turn_id":"%s","last_agent_message":"private"}}`+"\n", at.Format(time.RFC3339Nano), id)
	}
	add(file, `{"type":"session_meta","payload":{"source":"vscode"}}`+"\n"+event(now.Add(-5*time.Minute), "old"))
	s := newWatcher(codex, grok, now.Add(-time.Second))
	var seen []string
	poll := func() { s.poll(func(p string, at time.Time, sec int64) { seen = append(seen, fmt.Sprint(p, sec)) }) }
	poll()
	finish := event(now, "1")
	add(file, strings.Repeat("x", 5<<20)+"\n"+finish[:20])
	add(filepath.Join(cd, "rollout-sub.jsonl"), `{"type":"session_meta","payload":{"source":{"subagent":{}}}}`+"\n"+event(now, "2"))
	poll()
	if len(seen) != 0 {
		t.Fatal(seen)
	}
	add(file, finish[20:]+finish+strings.Replace(finish, "task_complete", "turn_aborted", 1))
	poll()
	add(filepath.Join(gd, "events.jsonl"), fmt.Sprintf("{\"ts\":%q,\"type\":\"turn_ended\",\"outcome\":\"cancelled\"}\n{\"ts\":%q,\"type\":\"turn_ended\",\"outcome\":\"completed\"}\n", now, now.Format(time.RFC3339Nano)))
	poll()
	poll()
	if strings.Join(seen, ",") != "codex5,grok0" {
		t.Fatal(seen)
	}
}

func TestStop(t *testing.T) {
	dir := t.TempDir()
	os.Mkdir(filepath.Join(dir, "signals"), 0700)
	start := time.Now().Add(-time.Second)
	for _, reason := range []string{"USER_CANCELED", "ERROR", "MAX_INVOCATIONS", "NO_TOOL_CALL", "MAX_TOKEN_BUDGET_EXCEEDED"} {
		receiveHook(dir, "antigravity", strings.NewReader(fmt.Sprintf(`{"hookEventName":"Stop","fullyIdle":true,"terminationReason":%q,"lastUserInput":"not retained"}`, reason)))
	}
	for _, more := range []string{`"fullyIdle":false`, `"fullyIdle":true,"error":"x"`, `"fullyIdle":true,"conversationId":"a","rootConversationId":"b"`} {
		receiveHook(dir, "antigravity", strings.NewReader(`{"hookEventName":"Stop","terminationReason":"NO_TOOL_CALL",`+more+"}"))
	}
	receiveHook(dir, "zcode", strings.NewReader(`{"hook_event_name":"Stop","last_assistant_message":"private"}`))
	receiveHook(dir, "zcode", strings.NewReader(`{"hook_event_name":"PostToolUse"}`))
	seen := map[string]int{}
	for i := 0; i < 2; i++ {
		drainHooks(dir, start, func(provider string, _ time.Time, _ int64) { seen[provider]++ })
	}
	if len(seen) != 2 || seen["antigravity"] != 1 || seen["zcode"] != 1 {
		t.Fatal(seen)
	}
}

func TestHookSettings(t *testing.T) {
	dir := t.TempDir()
	path := filepath.Join(dir, "hooks.json")
	h := hookConfig{path, filepath.Join(dir, "a b's", "Bridge")}
	os.WriteFile(path, []byte(`{"mine":{"n":123456789123456789}}`), 0600)
	for _, action := range []string{"on", "on", "status", "off", "off"} {
		if on, note := h.configure(action); on != (action != "off") {
			t.Fatalf("%s %s", action, note)
		}
		raw, _ := os.ReadFile(path)
		if !strings.Contains(string(raw), "123456789123456789") || strings.Contains(string(raw), hookName) != (action != "off") {
			t.Fatal(string(raw))
		}
	}
	os.WriteFile(path, []byte("{bad"), 0600)
	if on, _ := h.configure("on"); on {
		t.Fatal("malformed")
	}
	raw, _ := os.ReadFile(path)
	if string(raw) != "{bad" {
		t.Fatal("overwritten")
	}
}

func TestTaskFeed(t *testing.T) {
	b, err := loadBridge(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	token := secret()
	b.account.Devices = []string{digest([]byte(token))}
	if hit(b, "/v1/tasks", secret()).Code != 401 {
		t.Fatal("unauthenticated")
	}
	get := func(id int64, wait bool) taskPage {
		r := httptest.NewRequest("GET", "/v1/tasks", nil)
		r.RemoteAddr = "192.168.1.10:1111"
		r.Header.Set("Authorization", "Bearer "+token)
		if id > 0 {
			r.Header.Set("X-QuotaRing-Cursor", strconv.FormatInt(id, 10))
		}
		if wait {
			r.Header.Set("X-QuotaRing-Wait", "1")
		}
		w := httptest.NewRecorder()
		b.handle(w, r)
		var p taskPage
		if w.Code == 401 {
			return p
		}
		if w.Code != 200 || json.Unmarshal(w.Body.Bytes(), &p) != nil {
			t.Error(w.Code)
		}
		return p
	}
	b.publish("grok", time.Now(), 0)
	initial := get(0, false)
	if initial.Cursor <= 0 || len(initial.Events) > 0 {
		t.Fatal("initial replay")
	}
	mail := make(chan taskPage, 2)
	for range 2 {
		go func() { mail <- get(initial.Cursor, true) }()
	}
	time.Sleep(20 * time.Millisecond)
	if hit(b, "/v1/quota", token).Code != 200 {
		t.Fatal("blocked")
	}
	b.publish("codex", time.Now(), 45)
	for range 2 {
		select {
		case p := <-mail:
			if len(p.Events) != 1 || p.Events[0].Seconds != 45 || get(p.Cursor, false).Cursor != p.Cursor || len(get(p.Cursor, false).Events) != 0 {
				t.Fatal(p)
			}
		case <-time.After(time.Second):
			t.Fatal("timeout")
		}
	}
	for range 70 {
		b.publish("test", time.Now(), 0)
	}
	current := get(initial.Cursor, false)
	if len(current.Events) != 64 {
		t.Fatal("bounded replay")
	}
	go func() { mail <- get(current.Cursor, true) }()
	time.Sleep(20 * time.Millisecond)
	b.revoke()
	select {
	case p := <-mail:
		if p.Cursor != 0 {
			t.Fatal("unauthorized")
		}
	case <-time.After(time.Second):
		t.Fatal("revocation")
	}
}
