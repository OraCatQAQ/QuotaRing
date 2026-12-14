package main

import (
	"bytes"
	"encoding/json"
	"errors"
	"fmt"
	"io"
	"os"
	"path/filepath"
	"runtime"
	"strings"
	"time"
)

// Hook processes have no network endpoint and never open an identity or
// transcript. The only IPC is an empty file under the user's private directory.
func receiveHook(dir, provider string, input io.Reader) {
	var e struct {
		HookEventName, TerminationReason, Error string
		FullyIdle                               bool
		ConversationID, RootConversationID      string
		ZEvent                                  string `json:"hook_event_name"`
	}
	if json.NewDecoder(io.LimitReader(input, 4<<20)).Decode(&e) != nil {
		return
	}
	switch provider {
	case "antigravity":
		if e.HookEventName != "Stop" || !e.FullyIdle || e.Error != "" ||
			(e.RootConversationID != "" && e.RootConversationID != e.ConversationID) {
			return
		}
		if e.TerminationReason != "NO_TOOL_CALL" && e.TerminationReason != "TERMINAL_STEP_TYPE" {
			return
		}
	case "zcode":
		if e.ZEvent != "Stop" {
			return
		}
	default:
		return
	}
	inbox := filepath.Join(dir, "signals")
	// Do not accumulate a history when the desktop service is not running.
	if info, err := os.Stat(inbox); err != nil || time.Since(info.ModTime()) > 2*time.Minute {
		return
	}
	if f, err := os.CreateTemp(inbox, provider+"-*.done"); err == nil {
		f.Close()
	}
}

func drainHooks(dir string, since time.Time, emit emitTask) {
	inbox := filepath.Join(dir, "signals")
	entries, _ := os.ReadDir(inbox)
	for _, d := range entries {
		name := d.Name()
		source, _, ok := strings.Cut(name, "-")
		if !ok || (source != "antigravity" && source != "zcode") || !strings.HasSuffix(name, ".done") || !d.Type().IsRegular() {
			continue
		}
		info, err := d.Info()
		if err != nil || info.Size() != 0 {
			continue
		}
		if os.Remove(filepath.Join(inbox, name)) == nil && !info.ModTime().Before(since) && time.Since(info.ModTime()) <= time.Hour {
			emit(source, info.ModTime(), 0)
		}
	}
}

const hookName = "quotaring-task-notification"

type hookConfig struct {
	path, program string
}

func userHook() hookConfig {
	home, _ := os.UserHomeDir()
	exe, _ := os.Executable()
	return hookConfig{filepath.Join(home, ".gemini", "config", "hooks.json"), exe}
}
func (h hookConfig) command() string {
	if runtime.GOOS == "windows" {
		return `"` + h.program + `" --hook antigravity`
	}
	return "'" + strings.ReplaceAll(h.program, "'", "'\\''") + "' --hook antigravity"
}
func (h hookConfig) configure(action string) (bool, string) {
	raw, err := os.ReadFile(h.path)
	missing := errors.Is(err, os.ErrNotExist)
	m := map[string]json.RawMessage{}
	if !missing && (err != nil || json.Unmarshal(raw, &m) != nil || m == nil) {
		return false, "无法解析 Antigravity 的 hooks.json，原文件未改动。"
	}
	existing, exists := m[hookName]
	type handler struct {
		Type    string `json:"type"`
		Command string `json:"command"`
		Timeout int    `json:"timeout"`
	}
	type rule struct {
		Enabled *bool     `json:"enabled,omitempty"`
		Stop    []handler `json:"Stop"`
	}
	var prev rule
	if exists && (json.Unmarshal(existing, &prev) != nil || len(prev.Stop) != 1 || prev.Stop[0].Type != "command" || !strings.HasSuffix(prev.Stop[0].Command, " --hook antigravity")) {
		return false, "已有同名配置，未覆盖。请检查 Antigravity 的 hooks.json。"
	}
	enabled := exists && (prev.Enabled == nil || *prev.Enabled) && prev.Stop[0].Command == h.command()
	if action == "status" {
		if exists && !enabled {
			return false, "配置已停用或应用位置已变化，请重新开启。"
		}
		return enabled, ""
	}
	if action == "on" {
		if enabled {
			return true, "Antigravity 提醒已开启。"
		}
		m[hookName], _ = json.Marshal(rule{Stop: []handler{{"command", h.command(), 5}}})
	} else if action == "off" {
		if !exists {
			return false, ""
		}
		delete(m, hookName)
	} else {
		return enabled, "请使用 on、off 或 status。"
	}
	if err := writeHooks(h.path, m, raw, missing); err != nil {
		return enabled, "无法安全更新 hooks.json，请检查文件或权限。"
	}
	if action == "on" {
		return true, "已启用。请在 Antigravity 中打开新会话，按提示允许此钩子。"
	}
	return false, "已移除余量环的 Antigravity 提醒。"
}

func writeHooks(path string, m map[string]json.RawMessage, original []byte, missing bool) error {
	dir := filepath.Dir(path)
	if err := os.MkdirAll(dir, 0700); err != nil {
		return err
	}
	tmp, err := os.CreateTemp(dir, ".quotaring-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(tmp.Name())
	enc := json.NewEncoder(tmp)
	enc.SetIndent("", "  ")
	err = enc.Encode(m)
	closeErr := tmp.Close()
	if err != nil {
		return err
	}
	if closeErr != nil {
		return closeErr
	}
	st, e := os.Lstat(path)
	if missing && !errors.Is(e, os.ErrNotExist) {
		return fmt.Errorf("hooks file created concurrently")
	}
	if !missing {
		if e != nil || !st.Mode().IsRegular() {
			return fmt.Errorf("not a regular file")
		}
		raw, e := os.ReadFile(path)
		if e != nil || !bytes.Equal(raw, original) {
			return fmt.Errorf("hooks file changed")
		}
	}
	return os.Rename(tmp.Name(), path)
}
