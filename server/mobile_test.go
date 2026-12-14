package main

import (
	"bytes"
	"crypto/tls"
	"encoding/json"
	qrcode "github.com/skip2/go-qrcode"
	"image"
	"image/color"
	"image/draw"
	"image/png"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"testing"
	"time"
)

// Optional emulator harness. Uses a separate ephemeral identity, the Mac widget's
// read-only snapshot and the actual production handlers. No release test endpoints.
func TestEmulator(t *testing.T) {
	path := os.Getenv("QUOTARING_EMULATOR")
	if path == "" {
		t.Skip("opt-in emulator test")
	}
	host := "10.0.2.2"
	b, err := loadBridge(t.TempDir())
	if err != nil {
		t.Fatal(err)
	}
	address := "127.0.0.1:47971"
	if os.Getenv("QUOTARING_ADB_REVERSE") == "1" {
		address = "127.0.0.1:47981"
		host = "10.0.2.15"
	}
	if os.Getenv("QUOTARING_IPHONE_TEST") == "1" {
		address = "127.0.0.1:47982"
	}
	go b.monitor(t.Context(), filepath.Join(path, "codex"), filepath.Join(path, "grok"))
	ln, err := net.Listen("tcp4", address)
	if err != nil {
		t.Fatal(err)
	}
	b.server = &http.Server{Handler: http.HandlerFunc(b.handle), ReadTimeout: 6 * time.Second, WriteTimeout: 42 * time.Second}
	go b.server.Serve(tls.NewListener(ln, &tls.Config{Certificates: []tls.Certificate{b.tlsCert}, MinVersion: tls.VersionTLS12}))
	defer b.server.Close()
	update := func() {
		req, _ := http.NewRequest("GET", "http://"+localAddr+"/widget", nil)
		req.Header.Set("X-QuotaRing", "widget-v1")
		res, err := http.DefaultClient.Do(req)
		if err == nil {
			defer res.Body.Close()
			b.Lock()
			defer b.Unlock()
			json.NewDecoder(res.Body).Decode(&b.snap)
		}
	}
	update()
	b.pair(host)
	file := filepath.Join(path, "QuotaRing-test.png")
	if err := qrcode.WriteFile(b.state().Pairing, qrcode.Medium, 640, file); err != nil {
		t.Fatal(err)
	}
	defer os.Remove(file)
	scene := image.NewRGBA(image.Rect(0, 0, 1280, 960))
	draw.Draw(scene, scene.Bounds(), image.NewUniform(color.White), image.Point{}, draw.Src)
	code, _ := qrcode.New(b.state().Pairing, qrcode.Medium)
	// The API 36 emulator crops one edge of its imagefile camera source.
	for _, x := range []int{90, 830} {
		draw.Draw(scene, image.Rect(x, 300, x+360, 660), code.Image(360), image.Point{}, draw.Src)
	}
	photo := filepath.Join(path, "camera.png")
	f, err := os.Create(photo)
	if err != nil {
		t.Fatal(err)
	}
	if err := png.Encode(f, scene); err != nil {
		t.Fatal(err)
	}
	f.Close()
	defer os.Remove(photo)
	testSent := false
	for i := 0; i < 1200; i++ {
		if !testSent && os.Getenv("QUOTARING_IPHONE_TEST") == "1" {
			b.Lock()
			subscribed := !b.tasks.until.IsZero()
			b.Unlock()
			if subscribed {
				b.publish("test", time.Now(), 0)
				testSent = true
			}
		}
		if os.Remove(filepath.Join(path, "test-alert")) == nil {
			b.publish("test", time.Now(), 0)
		}
		for _, provider := range []string{"antigravity", "zcode"} {
			if raw, err := os.ReadFile(filepath.Join(path, provider+".json")); err == nil {
				os.Remove(filepath.Join(path, provider+".json"))
				receiveHook(b.dir, provider, bytes.NewReader(raw))
			}
		}
		if i%10 == 0 {
			update()
		}
		if _, err := os.Stat(filepath.Join(path, "stop")); err == nil {
			break
		}
		if _, err := os.Stat(filepath.Join(path, "revoke")); err == nil {
			b.revoke()
			break
		}
		time.Sleep(time.Second)
	}
}
