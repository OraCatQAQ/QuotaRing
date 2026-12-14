package main

import (
	"bufio"
	"context"
	"encoding/json"
	"flag"
	"fmt"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"strings"
	"sync"
	"time"

	qrcode "github.com/skip2/go-qrcode"
)

type instruction struct{ Action, Host, Region, Key string }

func (b *Bridge) refresh(ctx context.Context, s Settings) {
	b.Lock()
	if b.refreshing {
		b.Unlock()
		return
	}
	b.refreshing = true
	previous := append([]Provider{}, b.snap.Providers...)
	b.Unlock()
	b.notify()
	var wg sync.WaitGroup
	for i, old := range previous {
		wg.Add(1)
		go func() {
			defer wg.Done()
			p := readProvider(ctx, old, s)
			b.Lock()
			b.snap.Providers[i] = p
			b.Unlock()
			b.notify()
		}()
	}
	wg.Wait()
	b.Lock()
	b.snap.Updated = time.Now().Unix()
	b.refreshing = false
	b.Unlock()
	b.notify()
}

func main() {
	stdio := flag.Bool("stdio", false, "native desktop bridge")
	once := flag.Bool("once", false, "print current snapshot and exit")
	dir := flag.String("data", "", "private state directory")
	hook := flag.String("hook", "", "local Stop hook: antigravity or zcode")
	agy := flag.String("antigravity", "", "Antigravity Stop hook: on, off, status")
	flag.Parse()
	ctx, cancel := context.WithCancel(context.Background())
	defer cancel()
	if *once {
		b := Bridge{snap: initial(), notify: func() {}}
		b.refresh(ctx, Settings{})
		json.NewEncoder(os.Stdout).Encode(b.snap)
		return
	}
	if *dir == "" {
		base, err := os.UserConfigDir()
		if err != nil {
			panic(err)
		}
		*dir = filepath.Join(base, "QuotaRing")
	}
	if *hook != "" {
		receiveHook(*dir, *hook, os.Stdin)
		return
	}
	if *agy != "" {
		on, note := userHook().configure(*agy)
		fmt.Println("Antigravity", on, note)
		if (*agy == "on" && !on) || (*agy == "off" && on) {
			os.Exit(1)
		}
		return
	}
	b, err := loadBridge(*dir)
	if err != nil {
		fmt.Fprintln(os.Stderr, "Cannot load local QuotaRing identity")
		os.Exit(1)
	}
	b.agyHook, b.hookNote = userHook().configure("status")
	home, _ := os.UserHomeDir()
	codexHome := os.Getenv("CODEX_HOME")
	if codexHome == "" {
		codexHome = filepath.Join(home, ".codex")
	}
	go b.monitor(ctx, filepath.Join(codexHome, "sessions"), filepath.Join(home, ".grok", "sessions"))
	var out sync.Mutex
	lastLink, qrFile := "", ""
	cleanQR := func() {
		if qrFile != "" {
			os.Remove(qrFile)
			qrFile = ""
		}
	}
	b.notify = func() {
		out.Lock()
		defer out.Unlock()
		st := b.state()
		if *stdio {
			json.NewEncoder(os.Stdout).Encode(st)
			return
		}
		if st.Busy {
			return
		}
		fmt.Println("\nQuotaRing   |  ", time.Now().Format("15:04"), "  |  devices:", st.Devices)
		for _, p := range st.Snapshot.Providers {
			fmt.Printf("%-13s", p.Name)
			if len(p.Windows) > 0 {
				fmt.Printf("%3d%%  ", p.Windows[0].Left)
			}
			fmt.Println(p.Detail)
		}
		if st.Message != "" {
			fmt.Println(st.Message)
		}
		for i, host := range st.Hosts {
			fmt.Printf("  %d. %s", i+1, host)
		}
		if lastLink != st.Pairing {
			cleanQR()
		}
		if st.Pairing != "" && lastLink != st.Pairing {
			qr, _ := qrcode.New(st.Pairing, qrcode.Medium)
			fmt.Println("\nScan in QuotaRing within 3 minutes:")
			fmt.Print(qr.ToSmallString(false))
			// Full-size PNG also works in terminals that lack Unicode half-blocks.
			if file, err := os.CreateTemp(b.dir, "pair-*.png"); err == nil {
				qrFile = file.Name()
				if png, err := qr.PNG(680); err == nil {
					if _, err = file.Write(png); err == nil {
						fmt.Println("QR image:", qrFile)
					}
				}
				file.Close()
			}
		}
		lastLink = st.Pairing
		fmt.Println("Antigravity alerts:", st.AgyHook, st.HookNote)
		fmt.Println("[u] check updates  [t] test alert  [a on/off] Antigravity alerts")
		fmt.Println("[p] pair  [p 2] other IP  [r] refresh  [x] revoke all  [q] quit")
	}
	if !*stdio {
		fmt.Println("QuotaRing", appVersion, " | Reading subscriptions…")
		go checkUpdates(ctx)
		defer func() { out.Lock(); defer out.Unlock(); cleanQR() }()
	}
	if *stdio {
		l, err := net.Listen("tcp4", localAddr)
		if err != nil {
			fmt.Fprintln(os.Stderr, "QuotaRing already running or widget port unavailable")
			os.Exit(2)
		}
		local := &http.Server{Handler: http.HandlerFunc(b.widget), ReadTimeout: 4 * time.Second, WriteTimeout: 4 * time.Second, IdleTimeout: 8 * time.Second}
		go local.Serve(l)
	}
	b.Lock()
	if len(b.account.Devices) > 0 && b.startLocked() != nil {
		b.message = "无法启动手机服务，请检查端口 47971"
	}
	b.Unlock()
	commands := make(chan instruction)
	go func() {
		defer close(commands)
		input := bufio.NewScanner(os.Stdin)
		for input.Scan() {
			var c instruction
			if *stdio {
				if json.Unmarshal(input.Bytes(), &c) != nil {
					continue
				}
			} else {
				line := strings.TrimSpace(input.Text())
				switch {
				case line == "q":
					return
				case line == "x":
					c.Action = "revoke"
				case line == "u":
					go printRelease(ctx, true)
					continue
				case line == "t":
					c.Action = "test"
				case line == "a on" || line == "a off":
					c.Action = "agy-" + line[2:]
				case line == "r":
					c.Action = "refresh"
				case strings.HasPrefix(line, "p"):
					i := 1
					fmt.Sscanf(line, "p %d", &i)
					h := hosts()
					if i > 0 && i <= len(h) {
						c.Host = h[i-1]
					}
					c.Action = "pair"
				default:
					c.Action = "status"
				}
			}
			commands <- c
		}
	}()
	tick := time.NewTicker(time.Second)
	defer tick.Stop()
	var settings Settings
	last := time.Time{}
	var currentCancel context.CancelFunc
	done := make(chan struct{}, 1)
	running, pending := false, false
	refresh := func(force bool) {
		if running {
			if force {
				pending = true
			}
			return
		}
		if !force && time.Since(last) < 10*time.Second {
			return
		}
		last = time.Now()
		running = true
		var child context.Context
		child, currentCancel = context.WithCancel(ctx)
		go func(cfg Settings) { b.refresh(child, cfg); done <- struct{}{} }(settings)
	}
	if !*stdio {
		refresh(true)
	} else {
		b.notify()
	}
	for {
		select {
		case c, ok := <-commands:
			if !ok || c.Action == "quit" {
				return
			}
			switch c.Action {
			case "pair":
				b.pair(c.Host)
			case "cancel":
				b.Lock()
				b.clearLocked()
				b.Unlock()
			case "test":
				b.publish("test", time.Now(), 0)
			case "agy-on", "agy-off":
				on, note := userHook().configure(strings.TrimPrefix(c.Action, "agy-"))
				b.Lock()
				b.agyHook, b.hookNote = on, note
				b.Unlock()
			case "revoke":
				b.revoke()
			case "refresh":
				refresh(false)
			case "setup":
				settings = Settings{c.Region, strings.TrimSpace(c.Key)}
				refresh(true)
			case "status":
			default:
				continue
			}
			b.notify()
		case <-done:
			currentCancel()
			running = false
			if pending {
				pending = false
				refresh(true)
			}
		case <-tick.C:
			b.Lock()
			expired := b.expires > 0 && b.expires <= time.Now().Unix()
			if expired {
				b.clearLocked()
			}
			b.Unlock()
			if expired {
				b.notify()
			}
			if time.Since(last) > 5*time.Minute && !last.IsZero() {
				refresh(false)
			}
		}
	}
}
