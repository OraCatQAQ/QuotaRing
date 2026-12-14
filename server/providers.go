package main

import (
	"bufio"
	"context"
	"encoding/json"
	"fmt"
	"io"
	"math"
	"net/http"
	"os"
	"os/exec"
	"path/filepath"
	"runtime"
	"sort"
	"strings"
	"time"
)

type Window struct {
	Label string `json:"label"`
	Left  int    `json:"left"`
	Reset int64  `json:"reset"`
}
type Provider struct {
	ID      string   `json:"id"`
	Name    string   `json:"name"`
	Status  string   `json:"status"`
	Detail  string   `json:"detail"`
	Windows []Window `json:"windows"`
	Checked int64    `json:"checked"`
}
type Snapshot struct {
	Updated   int64      `json:"updated"`
	Providers []Provider `json:"providers"`
}
type Settings struct{ Region, Key string }

func initial() Snapshot {
	s := Snapshot{}
	for _, n := range []string{"Codex", "Antigravity", "Grok", "ZCode"} {
		s.Providers = append(s.Providers, Provider{ID: strings.ToLower(n), Name: n, Status: "loading", Detail: "正在读取", Windows: []Window{}})
	}
	return s
}
func stamp(raw any) int64 {
	switch v := raw.(type) {
	case string:
		t, err := time.Parse(time.RFC3339Nano, v)
		if err == nil {
			return max(0, t.Unix())
		}
	case float64:
		if v > 1e12 {
			v /= 1000
		}
		if v >= 1e9 && v < 1e11 {
			return int64(v)
		}
	case map[string]any:
		if n, ok := v["seconds"].(string); ok {
			var i int64
			fmt.Sscan(n, &i)
			return i
		}
		return stamp(v["seconds"])
	}
	return 0
}
func period(minutes int) string {
	switch minutes {
	case 0:
		return "订阅额度"
	case 10080:
		return "每周"
	case 1440:
		return "每日"
	case 43200:
		return "每月"
	}
	if minutes%1440 == 0 {
		return fmt.Sprintf("%d 天", minutes/1440)
	}
	if minutes%60 == 0 {
		return fmt.Sprintf("%d 小时", minutes/60)
	}
	return fmt.Sprintf("%d 分钟", minutes)
}
func (p *Provider) fail(status, detail string) { p.Status = status; p.Detail = detail }
func (p *Provider) add(label string, left float64, reset any) {
	if math.IsNaN(left) || math.IsInf(left, 0) || len(p.Windows) >= 16 {
		return
	}
	t := stamp(reset)
	if t != 0 && t <= time.Now().Unix() {
		return
	}
	// Never round a partially consumed allowance up to 100%, or a nonempty one down to 0%.
	value := int(math.Round(left))
	if left > 0 && left < 100 {
		value = min(99, max(1, value))
	}
	p.Windows = append(p.Windows, Window{label, max(0, min(100, value)), t})
}
func codexData(p *Provider, raw []byte) {
	type W struct {
		Used    *float64 `json:"usedPercent"`
		Minutes int      `json:"windowDurationMins"`
		Reset   any      `json:"resetsAt"`
	}
	type Bucket struct{ Primary, Secondary *W }
	var d struct {
		RateLimits          *Bucket
		RateLimitsByLimitID map[string]*Bucket
	}
	if json.Unmarshal(raw, &d) != nil {
		return
	}
	b := d.RateLimitsByLimitID["codex"]
	if b == nil {
		b = d.RateLimits
	}
	if b == nil {
		return
	}
	for _, w := range []*W{b.Primary, b.Secondary} {
		if w != nil && w.Used != nil && *w.Used >= 0 && w.Minutes >= 0 {
			p.add(period(w.Minutes), 100-*w.Used, w.Reset)
		}
	}
}
func agyData(p *Provider, raw []byte) {
	type Bucket struct {
		Name, Window string
		Left         *float64 `json:"remaining_fraction"`
		Other        *float64 `json:"remainingFraction"`
		Reset        any      `json:"reset_time"`
		OtherReset   any      `json:"resetTime"`
		Disabled     bool
		IsDisabled   bool `json:"is_disabled"`
	}
	type Groups struct {
		Groups []struct {
			Name     string
			Buckets  []Bucket
			Disabled bool
		}
	}
	var d struct {
		Groups
		Command struct {
			Name string
			Data Groups
		}
		Status string
	}
	if json.Unmarshal(raw, &d) != nil || d.Status == "error" {
		return
	}
	if d.Command.Name == "usage" {
		d.Groups = d.Command.Data
	}
	for _, g := range d.Groups.Groups {
		if g.Disabled {
			continue
		}
		name := "模型"
		low := strings.ToLower(g.Name)
		switch {
		case strings.Contains(low, "flash"):
			name = "Gemini Flash"
		case strings.Contains(low, "pro"):
			name = "Gemini Pro"
		case strings.Contains(low, "gemini"):
			name = "Gemini"
		case strings.Contains(low, "claude") && strings.Contains(low, "gpt"):
			name = "Claude/GPT"
		case strings.Contains(low, "claude"):
			name = "Claude"
		case strings.Contains(low, "gpt"):
			name = "GPT"
		}
		for _, b := range g.Buckets {
			if b.Left == nil {
				b.Left = b.Other
			}
			if b.Reset == nil {
				b.Reset = b.OtherReset
			}
			if b.Disabled || b.IsDisabled || b.Left == nil || *b.Left < 0 || *b.Left > 1 {
				continue
			}
			id := strings.ToLower(b.Name + " " + b.Window)
			label := "额度"
			switch {
			case strings.Contains(id, "week"):
				label = "每周"
			case strings.Contains(id, "five") || strings.Contains(id, "5h") || strings.Contains(id, "5_hour"):
				label = "5 小时"
			case strings.Contains(id, "daily"):
				label = "每日"
			case strings.Contains(id, "month"):
				label = "每月"
			}
			p.add(name+" · "+label, *b.Left*100, b.Reset)
		}
	}
}
func grokData(p *Provider, raw []byte) {
	type Period struct{ Start, End any }
	type Config struct {
		Percent          *float64 `json:"creditUsagePercent"`
		Snake            *float64 `json:"credit_usage_percent"`
		CurrentPeriod    Period
		SnakePeriod      Period `json:"current_period"`
		BillingPeriodEnd any
	}
	var d struct {
		Config         Config
		UsedPercent    *float64
		Status, Period string
		PartialFailure any
		ResetsAt       any
		MonthlyLimit   *float64
		Usage          struct{ TotalUsed *float64 }
	}
	if json.Unmarshal(raw, &d) != nil {
		return
	}
	c := d.Config
	if c.Percent == nil {
		c.Percent = c.Snake
	}
	if c.CurrentPeriod.End == nil {
		c.CurrentPeriod = c.SnakePeriod
	}
	if c.CurrentPeriod.End == nil {
		c.CurrentPeriod.End = c.BillingPeriodEnd
	}
	if c.Percent != nil && *c.Percent >= 0 {
		name := "订阅额度"
		if start, end := stamp(c.CurrentPeriod.Start), stamp(c.CurrentPeriod.End); start > 0 && end > start {
			days := (end - start) / 86400
			if days == 7 {
				name = "每周"
			} else if days >= 28 && days <= 31 {
				name = "每月"
			}
		}
		p.add(name, 100-*c.Percent, c.CurrentPeriod.End)
	} else if d.UsedPercent != nil && d.Status == "ok" && d.PartialFailure == nil && *d.UsedPercent >= 0 && *d.UsedPercent <= 100 {
		label := "订阅额度"
		if d.Period == "weekly" {
			label = "每周"
		}
		p.add(label, 100-*d.UsedPercent, d.ResetsAt)
	} else if d.MonthlyLimit != nil && *d.MonthlyLimit > 0 && d.Usage.TotalUsed != nil && *d.Usage.TotalUsed >= 0 {
		p.add("每月", 100-100*(*d.Usage.TotalUsed)/(*d.MonthlyLimit), d.ResetsAt)
	}
}

func zcodeData(p *Provider, raw []byte) {
	var d struct {
		Data struct {
			Limits []struct {
				Type                                       string
				Unit, Number                               int
				Percentage, Usage, CurrentValue, Remaining *float64
				NextResetTime                              any
			}
		}
	}
	if json.Unmarshal(raw, &d) != nil {
		return
	}
	names := map[int]string{2: "分钟", 3: "小时", 4: "天", 5: "个月", 6: "周"}
	for _, w := range d.Data.Limits {
		if w.Type != "CREDIT_LIMIT" && w.Type != "TOKENS_LIMIT" && w.Type != "TIME_LIMIT" {
			continue
		}
		name := "Coding Plan"
		if unit, ok := names[w.Unit]; ok && w.Number > 0 {
			name = fmt.Sprintf("%d %s", w.Number, unit)
		}
		if w.Number == 1 && w.Unit == 6 {
			name = "每周"
		}
		if w.Number == 1 && w.Unit == 5 {
			name = "每月"
		}
		if w.Type == "TIME_LIMIT" {
			name = "MCP · " + name
		}
		left := -1.0
		if w.Percentage != nil && *w.Percentage >= 0 {
			left = max(0, 100-*w.Percentage)
		}
		if w.Usage != nil && *w.Usage > 0 {
			if w.CurrentValue != nil && *w.CurrentValue >= 0 {
				left = max(0, 100-100*(*w.CurrentValue)/(*w.Usage))
			} else if w.Remaining != nil && *w.Remaining >= 0 {
				left = 100 * (*w.Remaining) / (*w.Usage)
			}
		}
		if left >= 0 {
			p.add(name, left, w.NextResetTime)
		}
	}
}
func keyFromEnv() Settings {
	for _, v := range []string{"BIGMODEL_API_KEY", "ZHIPU_API_KEY", "ZHIPUAI_API_KEY", "GLM_API_KEY", "Z_AI_API_KEY"} {
		if k := strings.TrimSpace(os.Getenv(v)); k != "" {
			r := "cn"
			if v == "Z_AI_API_KEY" {
				r = "global"
			}
			return Settings{r, k}
		}
	}
	return Settings{}
}
func queryZCode(ctx context.Context, p *Provider, s Settings) {
	if s.Key == "" {
		s = keyFromEnv()
	}
	if s.Key == "" {
		p.fail("setup", "配置 Coding Plan 密钥")
		return
	}
	base := "https://open.bigmodel.cn"
	if s.Region == "global" {
		base = "https://api.z.ai"
	} else if s.Region != "cn" {
		p.fail("setup", "请选择服务区域")
		return
	}
	req, _ := http.NewRequestWithContext(ctx, http.MethodGet, base+"/api/monitor/usage/quota/limit", nil)
	req.Header.Set("Authorization", "Bearer "+s.Key)
	req.Header.Set("Accept", "application/json")
	client := http.Client{Timeout: 12 * time.Second, CheckRedirect: func(*http.Request, []*http.Request) error { return http.ErrUseLastResponse }}
	res, err := client.Do(req)
	if err != nil {
		return
	}
	defer res.Body.Close()
	if res.StatusCode == 401 || res.StatusCode == 403 {
		p.fail("auth", "检查密钥和所选区域")
		return
	}
	if res.StatusCode != 200 {
		return
	}
	payload, err := io.ReadAll(io.LimitReader(res.Body, 1<<20))
	if err != nil {
		return
	}
	p.fail("setup", "请检查套餐、密钥和区域")
	zcodeData(p, payload)
}

// The desktop programs own their own login and token refresh. Do not read their credential stores.
func binary(name string) string {
	if value := os.Getenv("QUOTARING_" + strings.ToUpper(name) + "_PATH"); filepath.IsAbs(value) {
		return value
	}
	home, _ := os.UserHomeDir()
	candidates := []string{}
	if runtime.GOOS == "darwin" && name == "codex" {
		candidates = append(candidates, "/Applications/ChatGPT.app/Contents/Resources/codex-cli/CodexCLI.app/Contents/MacOS/codex", "/Applications/Codex.app/Contents/Resources/codex")
	}
	if found, err := exec.LookPath(name); err == nil {
		candidates = append(candidates, found)
	}
	file := name
	if runtime.GOOS == "windows" {
		file += ".exe"
	}
	for _, dir := range []string{".local/bin", ".grok/bin", ".gemini/bin", ".cargo/bin"} {
		candidates = append(candidates, filepath.Join(home, dir, file))
	}
	if runtime.GOOS != "windows" {
		candidates = append(candidates, "/opt/homebrew/bin/"+name, "/usr/local/bin/"+name)
	}
	for _, path := range candidates {
		if fi, err := os.Stat(path); err == nil && fi.Mode().IsRegular() {
			return path
		}
	}
	return ""
}
func command(ctx context.Context, bin string, args ...string) *exec.Cmd {
	// The npm Windows wrapper has a fixed, trusted name. Only constant arguments are used.
	var cmd *exec.Cmd
	if runtime.GOOS == "windows" && (strings.EqualFold(filepath.Ext(bin), ".cmd") || strings.EqualFold(filepath.Ext(bin), ".bat")) {
		cmd = exec.CommandContext(ctx, "cmd.exe", append([]string{"/d", "/c", bin}, args...)...)
	} else {
		cmd = exec.CommandContext(ctx, bin, args...)
	}
	cmd.Dir = os.TempDir()
	cmd.WaitDelay = 2 * time.Second
	for _, v := range os.Environ() {
		k, _, _ := strings.Cut(v, "=")
		switch strings.ToUpper(k) {
		case "BIGMODEL_API_KEY", "ZHIPU_API_KEY", "ZHIPUAI_API_KEY", "GLM_API_KEY", "Z_AI_API_KEY", "BROWSER", "AGY_CLI_DISABLE_AUTO_UPDATE":
			continue
		}
		cmd.Env = append(cmd.Env, v)
	}
	cmd.Env = append(cmd.Env, "AGY_CLI_DISABLE_AUTO_UPDATE=true", "BROWSER=false")
	return cmd
}
func workDirectory(cmd *exec.Cmd) (func(), error) {
	dir, err := os.MkdirTemp("", "quotaring-cli-")
	if err != nil {
		return nil, err
	}
	cmd.Dir = dir
	return func() { _ = os.RemoveAll(dir) }, nil
}
func output(cmd *exec.Cmd) []byte {
	cleanup, err := workDirectory(cmd)
	if err != nil {
		return nil
	}
	defer cleanup()
	out, err := cmd.StdoutPipe()
	if err != nil || cmd.Start() != nil {
		return nil
	}
	buf, err := io.ReadAll(io.LimitReader(out, 1<<20))
	out.Close()
	if cmd.Wait() != nil || err != nil {
		return nil
	}
	return buf
}
func rpc(ctx context.Context, p *Provider, bin string) {
	args := []string{"app-server"}
	method := "account/rateLimits/read"
	init := map[string]any{"clientInfo": map[string]string{"name": "QuotaRing", "version": "1.0.0"}}
	if p.ID == "grok" {
		args = []string{"agent", "stdio"}
		method = "_x.ai/billing"
		init = map[string]any{"protocolVersion": 1, "clientCapabilities": map[string]any{}}
	}
	cmd := command(ctx, bin, args...)
	cleanup, err := workDirectory(cmd)
	if err != nil {
		return
	}
	defer cleanup()
	in, err := cmd.StdinPipe()
	if err != nil {
		return
	}
	out, err := cmd.StdoutPipe()
	if err != nil || cmd.Start() != nil {
		return
	}
	defer func() { in.Close(); out.Close(); cmd.Process.Kill(); cmd.Wait() }()
	send := json.NewEncoder(in)
	input := bufio.NewScanner(io.LimitReader(out, 4<<20))
	input.Buffer(make([]byte, 4096), 1<<20)
	invoke := func(id int, method string, params any) json.RawMessage {
		req := map[string]any{"jsonrpc": "2.0", "id": id, "method": method, "params": params}
		if send.Encode(req) != nil {
			return nil
		}
		for input.Scan() {
			var r struct {
				ID     int
				Result json.RawMessage
				Error  *struct {
					Code    int
					Message string
				}
			}
			if json.Unmarshal(input.Bytes(), &r) != nil || r.ID != id {
				continue
			}
			if r.Error != nil {
				m := strings.ToLower(r.Error.Message)
				if strings.Contains(m, "auth") || strings.Contains(m, "log in") || strings.Contains(m, "login") || strings.Contains(m, "sign in") || strings.Contains(m, "401") || strings.Contains(m, "chatgpt account") {
					p.fail("auth", "请登录 "+p.Name+" CLI")
				} else if r.Error.Code == -32601 {
					p.fail("setup", "请升级 "+p.Name+" CLI")
				}
				return nil
			}
			return r.Result
		}
		return nil
	}
	if invoke(1, "initialize", init) == nil {
		return
	}
	if p.ID == "codex" {
		send.Encode(map[string]any{"jsonrpc": "2.0", "method": "initialized", "params": map[string]any{}})
	}
	raw := invoke(2, method, map[string]any{})
	if len(raw) == 0 {
		return
	}
	p.fail("unavailable", "未返回订阅额度")
	if p.ID == "codex" {
		codexData(p, raw)
	} else {
		grokData(p, raw)
	}
}

func readProvider(ctx context.Context, previous Provider, s Settings) Provider {
	p := Provider{ID: previous.ID, Name: previous.Name, Windows: []Window{}}
	p.fail("offline", "暂时无法连接")
	ctx, cancel := context.WithTimeout(ctx, 30*time.Second)
	defer cancel()
	if p.ID == "zcode" {
		queryZCode(ctx, &p, s)
	} else {
		name := p.ID
		if name == "antigravity" {
			name = "agy"
		}
		bin := binary(name)
		if bin == "" {
			p.fail("setup", "请安装 "+name+" CLI")
		} else if name == "agy" {
			raw := output(command(ctx, bin, "usage", "--json"))
			if len(raw) == 0 {
				p.fail("auth", "请检查 agy 版本和登录")
			} else {
				p.fail("unavailable", "未返回模型额度")
				agyData(&p, raw)
			}
		} else {
			rpc(ctx, &p, bin)
			if name == "grok" && len(p.Windows) == 0 {
				grokData(&p, output(command(ctx, bin, "usage", "--json")))
			}
		}
	}
	if len(p.Windows) > 0 {
		sort.SliceStable(p.Windows, func(i, j int) bool {
			a, b := p.Windows[i], p.Windows[j]
			if strings.HasPrefix(a.Label, "MCP") != strings.HasPrefix(b.Label, "MCP") {
				return strings.HasPrefix(b.Label, "MCP")
			}
			return a.Left < b.Left
		})
		p.Status = "ready"
		p.Detail = p.Windows[0].Label
		p.Checked = time.Now().Unix()
	} else if p.Status == "offline" && time.Now().Unix()-previous.Checked < 3600 && len(previous.Windows) > 0 {
		for _, w := range previous.Windows {
			if w.Reset == 0 || w.Reset > time.Now().Unix() {
				p.Windows = append(p.Windows, w)
			}
		}
		if len(p.Windows) > 0 {
			p.fail("stale", "上次读数")
			p.Checked = previous.Checked
		}
	}
	return p
}
