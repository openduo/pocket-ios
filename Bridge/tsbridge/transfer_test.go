// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

package tsbridge

import (
	"bytes"
	"context"
	"errors"
	"io"
	"net"
	"net/http"
	"testing"
	"testing/synctest"
	"time"
)

const (
	testStall = 25 * time.Second
	testChunk = 32 << 10
)

// pipes is a listener whose connections are in memory, so a server and the
// transport run on synctest's clock. A pipe has no buffer: a write waits for
// the other end's read.
type pipes struct {
	conns  chan net.Conn
	closed chan struct{}
}

func (p pipes) Accept() (net.Conn, error) {
	select {
	case c := <-p.conns:
		return c, nil
	case <-p.closed:
		return nil, net.ErrClosed
	}
}
func (p pipes) Close() error   { close(p.closed); return nil }
func (p pipes) Addr() net.Addr { return &net.UnixAddr{Name: "pipe"} }

// onFakeClock runs f in a synctest bubble with h as the channel.
func onFakeClock(t *testing.T, h http.HandlerFunc, f func(t *testing.T)) {
	synctest.Test(t, func(t *testing.T) {
		p := pipes{make(chan net.Conn), make(chan struct{})}
		s := &http.Server{Handler: h}
		go s.Serve(p)
		mu.Lock()
		useDialer(func(ctx context.Context, _, _ string) (net.Conn, error) {
			a, b := net.Pipe()
			select {
			case p.conns <- b:
				return a, nil
			case <-ctx.Done():
				return nil, ctx.Err()
			}
		})
		mu.Unlock()
		SetTarget("channel", 80, false, "")
		defer func() {
			CloseIdle()
			s.Shutdown(t.Context()) // waits for the handlers
		}()
		f(t)
	})
}

func transfer(method string, body []byte) (*Response, error) {
	return Transfer(1, method, "/f", "", body, testStall.Milliseconds())
}

// An upload that keeps moving is not cut, however long it takes.
func TestTransferSlowUploadSucceeds(t *testing.T) {
	sent := bytes.Repeat([]byte("0123456789abcdef"), 1<<16) // 1 MiB
	onFakeClock(t, func(w http.ResponseWriter, r *http.Request) {
		var got bytes.Buffer
		for {
			_, err := io.CopyN(&got, r.Body, testChunk)
			if err != nil {
				break
			}
			time.Sleep(testStall / 3)
		}
		if r.ContentLength != int64(len(sent)) || !bytes.Equal(got.Bytes(), sent) {
			w.WriteHeader(http.StatusBadRequest)
		}
	}, func(t *testing.T) {
		start := time.Now()
		res, err := transfer("POST", sent)
		if err != nil || res.Status != 200 {
			t.Fatalf("res %+v, err %v", res, err)
		}
		if took := time.Since(start); took < 10*testStall {
			t.Fatalf("took %v: not a slow upload", took)
		}
	})
}

// A download that keeps moving is not cut either.
func TestTransferSlowDownloadSucceeds(t *testing.T) {
	want := bytes.Repeat([]byte("0123456789abcdef"), 1<<16)
	onFakeClock(t, func(w http.ResponseWriter, r *http.Request) {
		for b := want; len(b) > 0; b = b[testChunk:] {
			w.Write(b[:testChunk])
			w.(http.Flusher).Flush()
			time.Sleep(testStall / 3)
		}
	}, func(t *testing.T) {
		res, err := transfer("GET", nil)
		if err != nil || !bytes.Equal(res.Body, want) {
			t.Fatalf("err %v", err)
		}
	})
}

// Nothing moves for the limit: the transfer fails then, and not before.
func TestTransferStalls(t *testing.T) {
	const before = 10 * time.Second // the time the transfer moves before it stops
	hang := func(r *http.Request) { <-r.Context().Done() }
	for name, c := range map[string]struct {
		method string
		h      http.HandlerFunc
	}{
		"upload stops": {"POST", func(w http.ResponseWriter, r *http.Request) {
			time.Sleep(before)
			io.CopyN(io.Discard, r.Body, testChunk)
			time.Sleep(time.Hour)
		}},
		"no answer after the last byte": {"POST", func(w http.ResponseWriter, r *http.Request) {
			time.Sleep(before)
			io.Copy(io.Discard, r.Body)
			hang(r)
		}},
		"download stops": {"GET", func(w http.ResponseWriter, r *http.Request) {
			time.Sleep(before)
			w.Write(make([]byte, testChunk))
			w.(http.Flusher).Flush()
			hang(r)
		}},
	} {
		t.Run(name, func(t *testing.T) {
			onFakeClock(t, c.h, func(t *testing.T) {
				start := time.Now()
				var body []byte
				if c.method == "POST" {
					body = make([]byte, 1<<20)
				}
				_, err := transfer(c.method, body)
				if !errors.Is(err, errStalled) {
					t.Fatalf("err %v", err)
				}
				if took := time.Since(start); took != before+testStall {
					t.Fatalf("failed after %v", took)
				}
			})
		})
	}
}

// The answer may take up to the limit after the last byte.
func TestTransferLateAnswer(t *testing.T) {
	onFakeClock(t, func(w http.ResponseWriter, r *http.Request) {
		io.Copy(io.Discard, r.Body)
		time.Sleep(testStall - time.Second)
		w.Write([]byte("ok"))
	}, func(t *testing.T) {
		res, err := transfer("POST", make([]byte, 1<<20))
		if err != nil || string(res.Body) != "ok" {
			t.Fatalf("res %+v, err %v", res, err)
		}
	})
}

// The channel refuses a file before reading it (413): the answer comes back.
func TestTransferReturnsAnEarlyRefusal(t *testing.T) {
	setupUpstream(t, http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		w.WriteHeader(http.StatusRequestEntityTooLarge)
		w.Write([]byte(`{"error":"body too large"}`))
	}))
	res, err := transfer("POST", make([]byte, 8<<20))
	if err != nil || res.Status != http.StatusRequestEntityTooLarge {
		t.Fatalf("res %+v, err %v", res, err)
	}
}

// Removing the attachment ends its upload at once.
func TestTransferCancel(t *testing.T) {
	onFakeClock(t, func(w http.ResponseWriter, r *http.Request) {
		io.CopyN(io.Discard, r.Body, testChunk)
		StreamCancel(1)
		io.Copy(io.Discard, r.Body)
	}, func(t *testing.T) {
		start := time.Now()
		if _, err := transfer("POST", make([]byte, 1<<20)); !errors.Is(err, context.Canceled) {
			t.Fatalf("err %v", err)
		}
		if took := time.Since(start); took != 0 {
			t.Fatalf("ended after %v", took)
		}
	})
}
