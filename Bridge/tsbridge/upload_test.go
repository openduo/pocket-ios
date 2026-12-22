// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

package tsbridge

import (
	"crypto/sha256"
	"encoding/hex"
	"io"
	"net/http"
	"os"
	"path/filepath"
	"runtime"
	"testing"
	"time"
)

// A 100 MB file arrives whole, with its length and the target's token, while
// the bridge's heap stays far below the file's size.
func TestUploadStreamsTheFileFromDisk(t *testing.T) {
	const size = 100 << 20
	path := filepath.Join(t.TempDir(), "big.mov")
	f, err := os.Create(path)
	if err != nil {
		t.Fatal(err)
	}
	sent := sha256.New()
	block := make([]byte, 1<<20)
	for i := 0; i < size; i += len(block) {
		block[0] = byte(i >> 20)
		f.Write(block)
		sent.Write(block)
	}
	f.Close()

	var peak uint64
	var length int64
	var auth, mime string
	setupUpstream(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		length, auth, mime = r.ContentLength, r.Header.Get("Authorization"), r.Header.Get("Content-Type")
		got := sha256.New()
		buf := make([]byte, 1<<20)
		for {
			n, err := r.Body.Read(buf)
			got.Write(buf[:n])
			var m runtime.MemStats
			runtime.ReadMemStats(&m)
			peak = max(peak, m.HeapAlloc)
			if err == io.EOF {
				break
			}
			if err != nil {
				return
			}
		}
		w.Write([]byte(hex.EncodeToString(got.Sum(nil))))
	}))
	retarget("tok")
	res, err := Upload(7, "/api/upload?name=big.mov", `{"Content-Type":"video/quicktime"}`, path, 60_000)
	if err != nil {
		t.Fatal(err)
	}
	if res.Status != 200 || string(res.Body) != hex.EncodeToString(sent.Sum(nil)) {
		t.Fatalf("status %d, body %q", res.Status, res.Body)
	}
	if length != size || auth != "Bearer tok" || mime != "video/quicktime" {
		t.Fatalf("length %d, Authorization %q, Content-Type %q", length, auth, mime)
	}
	if peak > size/4 {
		t.Fatalf("heap reached %d MB for a %d MB file", peak>>20, size>>20)
	}
}

// The channel refuses a file before reading it (413): the answer comes back.
func TestUploadReturnsAnEarlyRefusal(t *testing.T) {
	path := filepath.Join(t.TempDir(), "f")
	os.WriteFile(path, make([]byte, 8<<20), 0o600)
	setupUpstream(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusRequestEntityTooLarge)
		w.Write([]byte(`{"error":"body too large"}`))
	}))
	res, err := Upload(7, "/api/upload", "", path, 10_000)
	if err != nil || res.Status != http.StatusRequestEntityTooLarge {
		t.Fatalf("res %+v, err %v", res, err)
	}
}

func TestUploadMissingFileSendsNothing(t *testing.T) {
	hit := false
	setupUpstream(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) { hit = true }))
	if _, err := Upload(7, "/api/upload", "", filepath.Join(t.TempDir(), "gone"), 1000); err == nil || hit {
		t.Fatalf("err %v, request sent %v", err, hit)
	}
}

// Removing the attachment ends its upload at once.
func TestUploadCancel(t *testing.T) {
	path := filepath.Join(t.TempDir(), "f")
	os.WriteFile(path, make([]byte, 64<<20), 0o600)
	started, cut := make(chan struct{}), make(chan struct{})
	setupUpstream(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		r.Body.Read(make([]byte, 1))
		close(started)
		// Slower than the sender, so the upload is under way when it is cancelled.
		for buf := make([]byte, 1<<20); ; time.Sleep(20 * time.Millisecond) {
			if _, err := r.Body.Read(buf); err != nil {
				if err != io.EOF {
					close(cut)
				}
				return
			}
		}
	}))
	go func() {
		<-started
		StreamCancel(8)
	}()
	if _, err := Upload(8, "/api/upload", "", path, 60_000); err == nil {
		t.Fatal("a cancelled upload returned no error")
	}
	select {
	case <-cut:
	case <-time.After(5 * time.Second):
		t.Fatal("the channel kept receiving")
	}
}
