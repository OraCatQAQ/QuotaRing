package main

import (
	"context"
	"encoding/json"
	"fmt"
	"io"
	"net/http"
	"os"
	"regexp"
	"strconv"
	"strings"
	"time"
)

const appVersion = "1.2.0"
const latestPage = "https://github.com/OraCatQAQ/QuotaRing/releases/latest"
const latestAPI = "https://api.github.com/repos/OraCatQAQ/QuotaRing/releases/latest"

var stable = regexp.MustCompile(`^v?[0-9]{1,6}\.[0-9]{1,6}\.[0-9]{1,6}$`)

func newer(tag, version string) bool {
	if !stable.MatchString(tag) || !stable.MatchString(version) {
		return false
	}
	a, b := strings.Split(strings.TrimPrefix(tag, "v"), "."), strings.Split(strings.TrimPrefix(version, "v"), ".")
	for i := range a {
		x, _ := strconv.Atoi(a[i])
		y, _ := strconv.Atoi(b[i])
		if x != y {
			return x > y
		}
	}
	return false
}
func release(ctx context.Context) (string, error) {
	client := http.Client{Timeout: 9 * time.Second, CheckRedirect: func(_ *http.Request, _ []*http.Request) error { return http.ErrUseLastResponse }}
	req, err := http.NewRequestWithContext(ctx, http.MethodGet, latestAPI, nil)
	if err != nil {
		return "", err
	}
	req.Header.Set("User-Agent", "QuotaRing/"+appVersion)
	res, err := client.Do(req)
	if err != nil {
		return "", err
	}
	defer res.Body.Close()
	if res.StatusCode != 200 {
		return "", fmt.Errorf("HTTP %d", res.StatusCode)
	}
	var data struct {
		Tag               string `json:"tag_name"`
		Draft, Prerelease bool
	}
	if json.NewDecoder(io.LimitReader(res.Body, 1<<20)).Decode(&data) != nil || data.Draft || data.Prerelease || !stable.MatchString(data.Tag) {
		return "", fmt.Errorf("invalid release")
	}
	return data.Tag, nil
}
func printRelease(ctx context.Context, manual bool) {
	tag, err := release(ctx)
	if err != nil {
		if manual {
			fmt.Println("Unable to check GitHub Releases.")
		}
		return
	}
	if newer(tag, appVersion) {
		fmt.Println("Update available", tag, latestPage)
	} else if manual {
		fmt.Println("Up to date", appVersion)
	}
}
func checkUpdates(ctx context.Context) {
	if os.Getenv("QUOTARING_NO_UPDATES") == "1" {
		return
	}
	tick := time.NewTicker(24 * time.Hour)
	defer tick.Stop()
	for {
		printRelease(ctx, false)
		select {
		case <-ctx.Done():
			return
		case <-tick.C:
		}
	}
}
