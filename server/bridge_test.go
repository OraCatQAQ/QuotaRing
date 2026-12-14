package main

import (
	"encoding/json"
	"net/http/httptest"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"sync/atomic"
	"testing"
	"time"
)

func TestAdapters(t *testing.T) {
	cases := []struct {
		name     string
		parse    func(*Provider, []byte)
		raw      string
		expected []int
	}{
		{"codex", codexData, `{"rateLimitsByLimitId":{"codex":{"primary":{"windowDurationMins":300,"usedPercent":23},"secondary":{"usedPercent":98,"windowDurationMins":10080}}},"accountId":"private"}`, []int{77, 2}},
		{"codex null", codexData, `{"rateLimits":{"primary":{"usedPercent":null}}}`, nil},
		{"codex zero", codexData, `{"rateLimits":{"primary":{"usedPercent":0}}}`, []int{100}},
		{"agy", agyData, `{"command":{"name":"usage","data":{"groups":[{"name":"Gemini Models","buckets":[{"remaining_fraction":0.51,"name":"Weekly Limit Remaining"},{"remainingFraction":0},{"disabled":true,"remaining_fraction":0.7}]}]}}}`, []int{51, 0}},
		{"agy unknown", agyData, `{"groups":[{"buckets":[{"remaining_fraction":-1},{},{"remaining_fraction":1.2}]}]}`, nil},
		{"grok nested", grokData, `{"config":{"creditUsagePercent":72.8}}`, []int{27}},
		{"grok snapshot", grokData, `{"status":"ok","usedPercent":5,"partialFailure":null}`, []int{95}},
		{"grok incomplete", grokData, `{"config":{"currentPeriod":{},"prepaidBalance":32}}`, nil},
		{"grok old", grokData, `{"monthlyLimit":30,"usage":{"totalUsed":15}}`, []int{50}},
		{"zcode", zcodeData, `{"data":{"limits":[{"type":"TOKENS_LIMIT","unit":3,"number":5,"percentage":60},{"type":"CREDIT_LIMIT","unit":6,"number":1,"currentValue":150,"usage":200},{"type":"TIME_LIMIT","percentage":100}]}}`, []int{40, 25, 0}},
		{"zcode incomplete", zcodeData, `{"data":{"limits":[{"type":"TOKENS_LIMIT"},{"type":"FAKE","percentage":22}]}}`, nil},
		{"expired", codexData, `{"rateLimits":{"primary":{"usedPercent":66,"resetsAt":1700000000}}}`, nil},
	}
	for _, c := range cases {
		t.Run(c.name, func(t *testing.T) {
			p := Provider{}
			c.parse(&p, []byte(c.raw))
			if len(p.Windows) != len(c.expected) {
				t.Fatalf("unexpected: %+v", p)
			}
			for i, v := range c.expected {
				if p.Windows[i].Left != v {
					t.Errorf("want %d, got %+v", v, p)
				}
			}
		})
	}
}

func hit(b *Bridge, path, token string) *httptest.ResponseRecorder {
	method := "GET"
	if path == "/v1/pair" {
		method = "POST"
	}
	r := httptest.NewRequest(method, path, nil)
	r.RemoteAddr = "192.168.0.7:4321"
	r.Header.Set("Authorization", "Bearer "+token)
	w := httptest.NewRecorder()
	b.handle(w, r)
	return w
}
func TestAuth(t *testing.T) {
	dir := t.TempDir()
	b, err := loadBridge(dir)
	if err != nil {
		t.Fatal(err)
	}
	b.code = secret()
	b.expires = time.Now().Unix() - 1
	if hit(b, "/v1/pair", b.code).Code != 401 {
		t.Fatal("expired")
	}
	b.expires = time.Now().Unix() + 60
	if hit(b, "/v1/pair", secret()).Code != 401 || hit(b, "/v1/quota", b.code).Code != 401 {
		t.Fatal("wrong token")
	}
	code := b.code
	var wins atomic.Int32
	var wg sync.WaitGroup
	var token string
	for i := 0; i < 10; i++ {
		wg.Add(1)
		go func() {
			defer wg.Done()
			w := hit(b, "/v1/pair", code)
			if w.Code == 200 {
				var d struct{ Token string }
				json.Unmarshal(w.Body.Bytes(), &d)
				wins.Add(1)
				token = d.Token
			}
		}()
	}
	wg.Wait()
	if wins.Load() != 1 || len(token) != 32 {
		t.Fatal("single use")
	}
	raw, _ := os.ReadFile(filepath.Join(dir, "identity.json"))
	if strings.Contains(string(raw), token) {
		t.Fatal("raw token stored")
	}
	b2, err := loadBridge(dir)
	if err != nil || b.pin != b2.pin {
		t.Fatal("persistent identity")
	}
	if hit(b2, "/v1/quota", token).Code != 200 {
		t.Fatal("auth")
	}
	b2.revoke()
	if hit(b2, "/v1/quota", token).Code != 401 {
		t.Fatal("revoked")
	}
}
func TestWidgetBoundary(t *testing.T) {
	b := Bridge{snap: initial(), code: "secret"}
	for _, tc := range []struct {
		host, header, origin string
		want                 int
	}{
		{localAddr, "widget-v1", "", 200}, {localAddr, "", "", 403}, {localAddr, "widget-v1", "https://example.org", 403}, {"other.host", "widget-v1", "", 403},
	} {
		req := httptest.NewRequest("GET", "http://"+tc.host+"/widget", nil)
		req.Header.Set("X-QuotaRing", tc.header)
		req.Header.Set("Origin", tc.origin)
		w := httptest.NewRecorder()
		b.widget(w, req)
		if w.Code != tc.want || strings.Contains(w.Body.String(), "secret") {
			t.Fatal(tc)
		}
	}
}
