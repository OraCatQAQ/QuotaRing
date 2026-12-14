package main

import (
	"crypto/ecdsa"
	"crypto/elliptic"
	"crypto/rand"
	"crypto/sha256"
	"crypto/subtle"
	"crypto/tls"
	"crypto/x509"
	"crypto/x509/pkix"
	"encoding/base64"
	"encoding/hex"
	"encoding/json"
	"errors"
	"fmt"
	"math/big"
	"net"
	"net/http"
	"os"
	"path/filepath"
	"sort"
	"strings"
	"sync"
	"time"
)

const port = 47971
const localAddr = "127.0.0.1:47972"

type Account struct {
	Cert, Key []byte
	Devices   []string
}
type Bridge struct {
	sync.Mutex
	dir        string
	account    Account
	tlsCert    tls.Certificate
	pin        string
	code, link string
	expires    int64
	server     *http.Server
	snap       Snapshot
	refreshing bool
	message    string
	notify     func()
	tasks      taskFeed
	agyHook    bool
	hookNote   string
}
type State struct {
	Snapshot Snapshot `json:"snapshot"`
	Hosts    []string `json:"hosts"`
	Pairing  string   `json:"pairing"`
	Expires  int64    `json:"expires"`
	Devices  int      `json:"devices"`
	Busy     bool     `json:"busy"`
	Message  string   `json:"message"`
	AgyHook  bool     `json:"agyHook"`
	HookNote string   `json:"hookNote"`
}

func digest(raw []byte) string {
	v := sha256.Sum256(raw)
	return hex.EncodeToString(v[:])
}
func secret() string {
	b := make([]byte, 24)
	rand.Read(b)
	return base64.RawURLEncoding.EncodeToString(b)
}
func makeCert() (Account, error) {
	key, err := ecdsa.GenerateKey(elliptic.P256(), rand.Reader)
	if err != nil {
		return Account{}, err
	}
	now := time.Now()
	sn, err := rand.Int(rand.Reader, new(big.Int).Lsh(big.NewInt(1), 127))
	if err != nil {
		return Account{}, err
	}
	template := x509.Certificate{SerialNumber: sn, Subject: pkix.Name{CommonName: "QuotaRing local"}, NotBefore: now.Add(-time.Hour * 24), NotAfter: now.AddDate(5, 0, 0), KeyUsage: x509.KeyUsageDigitalSignature, ExtKeyUsage: []x509.ExtKeyUsage{x509.ExtKeyUsageServerAuth}, DNSNames: []string{"quotaring.local"}}
	cert, err := x509.CreateCertificate(rand.Reader, &template, &template, &key.PublicKey, key)
	if err != nil {
		return Account{}, err
	}
	der, err := x509.MarshalECPrivateKey(key)
	return Account{Cert: cert, Key: der}, err
}
func (b *Bridge) save(a Account) error {
	data, err := json.Marshal(a)
	if err != nil {
		return err
	}
	f, err := os.CreateTemp(b.dir, "identity-*.tmp")
	if err != nil {
		return err
	}
	defer os.Remove(f.Name())
	_, err = f.Write(data)
	cerr := f.Close()
	if err != nil {
		return err
	}
	if cerr != nil {
		return cerr
	}
	return os.Rename(f.Name(), filepath.Join(b.dir, "identity.json"))
}
func loadBridge(dir string) (*Bridge, error) {
	if err := os.MkdirAll(dir, 0700); err != nil {
		return nil, err
	}
	b := &Bridge{dir: dir, snap: initial(), notify: func() {}}
	data, err := os.ReadFile(filepath.Join(dir, "identity.json"))
	if errors.Is(err, os.ErrNotExist) {
		if b.account, err = makeCert(); err != nil {
			return nil, err
		}
		if err = b.save(b.account); err != nil {
			return nil, err
		}
	} else if err != nil {
		return nil, err
	} else if err = json.Unmarshal(data, &b.account); err != nil {
		return nil, err
	}
	key, err := x509.ParseECPrivateKey(b.account.Key)
	if err != nil {
		return nil, err
	}
	cert, err := x509.ParseCertificate(b.account.Cert)
	if err != nil || !key.PublicKey.Equal(cert.PublicKey) {
		return nil, errors.New("invalid identity")
	}
	b.tlsCert = tls.Certificate{Certificate: [][]byte{b.account.Cert}, PrivateKey: key}
	b.pin = digest(b.account.Cert)
	return b, nil
}
func hosts() []string {
	var regular, others []string
	devices, _ := net.Interfaces()
	for _, dev := range devices {
		if dev.Flags&net.FlagUp == 0 || dev.Flags&net.FlagLoopback != 0 {
			continue
		}
		addrs, _ := dev.Addrs()
		for _, a := range addrs {
			ip, _, _ := net.ParseCIDR(a.String())
			if ip.To4() == nil || !(ip.IsPrivate() || (meshIP(ip) && tunnel(dev))) {
				continue
			}
			if strings.HasPrefix(dev.Name, "en") || strings.HasPrefix(dev.Name, "Ethernet") || strings.HasPrefix(dev.Name, "Wi-Fi") {
				regular = append(regular, ip.String())
			} else {
				others = append(others, ip.String())
			}
		}
	}
	sort.Strings(others)
	return append(append([]string{}, regular...), others...)
}
func (b *Bridge) state() State {
	h := hosts()
	b.Lock()
	defer b.Unlock()
	s := b.snap
	s.Providers = append([]Provider{}, s.Providers...)
	return State{s, h, b.link, b.expires, len(b.account.Devices), b.refreshing, b.message, b.agyHook, b.hookNote}
}
func (b *Bridge) startLocked() error {
	if b.server != nil {
		return nil
	}
	l, err := net.Listen("tcp4", fmt.Sprintf(":%d", port))
	if err != nil {
		return err
	}
	cfg := &tls.Config{MinVersion: tls.VersionTLS12, Certificates: []tls.Certificate{b.tlsCert}}
	b.server = &http.Server{Handler: http.HandlerFunc(b.handle), ReadTimeout: 6 * time.Second, WriteTimeout: 42 * time.Second, IdleTimeout: 12 * time.Second, MaxHeaderBytes: 4096}
	go b.server.Serve(tls.NewListener(l, cfg))
	return nil
}
func (b *Bridge) stopUnusedLocked() {
	if len(b.account.Devices) == 0 && b.code == "" && b.server != nil {
		go b.server.Close()
		b.server = nil
	}
}
func (b *Bridge) pair(host string) {
	b.Lock()
	defer b.Unlock()
	if ip := net.ParseIP(host); ip.To4() == nil || !(ip.IsPrivate() || meshHost(ip)) {
		b.message = "请先接入局域网"
		return
	}
	if b.startLocked() != nil {
		b.message = "无法启动手机服务，端口 47971 已被占用"
		return
	}
	b.message = ""
	b.code = secret()
	b.expires = time.Now().Unix() + 180
	b.link = fmt.Sprintf("qring://pair?host=%s&port=%d&pin=%s&code=%s", host, port, b.pin, b.code)
}
func (b *Bridge) clearLocked() { b.code = ""; b.link = ""; b.expires = 0; b.stopUnusedLocked() }
func (b *Bridge) revoke() {
	b.Lock()
	defer b.Unlock()
	updated := b.account
	updated.Devices = nil
	if b.save(updated) != nil {
		b.message = "无法保存设备变更"
		return
	}
	b.account = updated
	b.tasks.reset()
	b.clearLocked()
	b.message = "已断开所有手机"
}
func writeJSON(w http.ResponseWriter, v any) {
	w.Header().Set("Cache-Control", "no-store")
	w.Header().Set("Content-Type", "application/json")
	body, err := json.Marshal(v)
	if err != nil {
		w.WriteHeader(500)
		return
	}
	w.Header().Set("Content-Length", fmt.Sprint(len(body)))
	w.Write(body)
}
func (b *Bridge) handle(w http.ResponseWriter, r *http.Request) {
	host, _, _ := net.SplitHostPort(r.RemoteAddr)
	ip := net.ParseIP(host)
	if !allowedPeer(ip, r) || r.Header.Get("Origin") != "" || r.URL.RawQuery != "" {
		w.WriteHeader(403)
		return
	}
	auth := r.Header.Get("Authorization")
	if !strings.HasPrefix(auth, "Bearer ") || len(auth) != 39 {
		w.WriteHeader(401)
		return
	}
	token := auth[7:]
	if r.Method == "GET" && r.URL.Path == "/v1/tasks" {
		b.waitTasks(w, r, digest([]byte(token)))
		return
	}
	b.Lock()
	defer b.Unlock()
	switch {
	case r.Method == "POST" && r.URL.Path == "/v1/pair":
		if b.code == "" || time.Now().Unix() >= b.expires || subtle.ConstantTimeCompare([]byte(token), []byte(b.code)) != 1 {
			w.WriteHeader(401)
			return
		}
		if len(b.account.Devices) >= 16 {
			w.WriteHeader(409)
			return
		}
		device := secret()
		a := b.account
		a.Devices = append(append([]string{}, a.Devices...), digest([]byte(device)))
		if b.save(a) != nil {
			w.WriteHeader(500)
			return
		}
		b.account = a
		b.clearLocked()
		b.message = "已连接新手机"
		writeJSON(w, map[string]any{"token": device, "snapshot": b.snap})
		go b.notify()
	case r.Method == "GET" && r.URL.Path == "/v1/quota":
		if b.allowed(digest([]byte(token))) {
			writeJSON(w, b.snap)
			return
		}
		w.WriteHeader(401)
	default:
		w.WriteHeader(404)
	}
}

// The sandboxed WidgetKit extension can only read a sanitized snapshot on loopback.
// No browser requests, credentials, pairing or control actions on this listener.
func (b *Bridge) widget(w http.ResponseWriter, r *http.Request) {
	if r.Host != localAddr || r.Method != "GET" || r.URL.Path != "/widget" || r.Header.Get("X-QuotaRing") != "widget-v1" || r.Header.Get("Origin") != "" {
		w.WriteHeader(403)
		return
	}
	b.Lock()
	defer b.Unlock()
	writeJSON(w, b.snap)
}
