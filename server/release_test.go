package main

import "testing"

func TestVersions(t *testing.T) {
	for tag, ok := range map[string]bool{"v1.2.0": false, "v1.2.1": true, "1.10.0": true, "v2.0.0": true, "v1.3.0-beta": false, "v1.1.15": false, "bad": false} {
		if newer(tag, "1.2.0") != ok {
			t.Error(tag)
		}
	}
}
