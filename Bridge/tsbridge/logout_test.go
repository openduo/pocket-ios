// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

package tsbridge

import (
	"context"
	"net"
	"net/http/httptest"
	"testing"
	"time"

	"tailscale.com/ipn/ipnstate"
	"tailscale.com/net/netns"
	"tailscale.com/tailcfg"
	"tailscale.com/tsnet"
	"tailscale.com/tstest/integration/testcontrol"
)

// startControl serves a stand-in for Tailscale's control server on addr.
func startControl(t *testing.T, addr string, requireAuth bool) *testcontrol.Server {
	t.Helper()
	l, err := net.Listen("tcp", addr)
	if err != nil {
		t.Fatal(err)
	}
	c := &testcontrol.Server{
		DERPMap:     &tailcfg.DERPMap{},
		RequireAuth: requireAuth,
		Logf:        func(string, ...any) {},
	}
	h := httptest.NewUnstartedServer(c)
	h.Listener.Close()
	h.Listener = l
	c.HTTPTestServer = h
	h.Start()
	t.Cleanup(func() { stopControl(c) })
	return c
}

func stopControl(c *testcontrol.Server) {
	c.HTTPTestServer.CloseClientConnections()
	c.HTTPTestServer.Close()
}

func startNode(t *testing.T, dir, control string) *tsnet.Server {
	t.Helper()
	s := &tsnet.Server{
		Dir:        dir,
		Hostname:   "pocket-test",
		ControlURL: control,
		Logf:       func(string, ...any) {},
		UserLogf:   func(string, ...any) {},
	}
	if err := s.Start(); err != nil {
		t.Fatal(err)
	}
	t.Cleanup(func() { s.Close() })
	return s
}

func waitStatus(t *testing.T, s *tsnet.Server, what string, ok func(*ipnstate.Status) bool) {
	t.Helper()
	lc, err := s.LocalClient()
	if err != nil {
		t.Fatal(err)
	}
	var st *ipnstate.Status
	for end := time.Now().Add(20 * time.Second); time.Now().Before(end); time.Sleep(20 * time.Millisecond) {
		if st, err = lc.StatusWithoutPeers(context.Background()); err == nil && ok(st) {
			return
		}
	}
	t.Fatalf("no %s; last status %+v, error %v", what, st, err)
}

func enrolled(st *ipnstate.Status) bool { return st.HaveNodeKey && st.BackendState == "Starting" }

func canLogin(st *ipnstate.Status) bool {
	return st.BackendState == "NeedsLogin" && st.AuthURL != "" && !st.HaveNodeKey
}

// logsInAgain finishes the login the node offers and checks the new node's name.
func logsInAgain(t *testing.T, s *tsnet.Server, c *testcontrol.Server) {
	t.Helper()
	waitStatus(t, s, "login URL", canLogin)
	lc, _ := s.LocalClient()
	st, err := lc.StatusWithoutPeers(context.Background())
	if err != nil {
		t.Fatal(err)
	}
	if !c.CompleteAuth(st.AuthURL) {
		t.Fatalf("the login URL %q is not the control server's", st.AuthURL)
	}
	waitStatus(t, s, "new enrolment", enrolled)
	for _, n := range c.AllNodes() {
		if h := n.Hostinfo.Hostname(); h != "pocket-test" {
			t.Errorf("node name after the new login = %q", h)
		}
	}
}

func setupLogout(t *testing.T) {
	// The test control server is on the loopback, which netns would bypass.
	netns.SetEnabled(false)
	t.Cleanup(func() { netns.SetEnabled(true) })
}

func TestLogoutOffersANewLogin(t *testing.T) {
	setupLogout(t)
	c := startControl(t, "127.0.0.1:0", true)
	s := startNode(t, t.TempDir(), c.HTTPTestServer.URL)
	logsInAgain(t, s, c)
	told, err := logout(s)
	if err != nil || !told {
		t.Fatalf("logout = %v, %v", told, err)
	}
	waitStatus(t, s, "login URL", canLogin)
}

// A phone restored from a backup carries the old phone's node. Without the
// control server it stays in NoState, and logging out must still drop the node.
func TestLogoutWithoutTheControlServer(t *testing.T) {
	setupLogout(t)
	dir := t.TempDir()
	c := startControl(t, "127.0.0.1:0", false)
	addr, url := c.HTTPTestServer.Listener.Addr().String(), c.HTTPTestServer.URL
	s := startNode(t, dir, url)
	waitStatus(t, s, "enrolment", enrolled)
	s.Close()
	stopControl(c)

	s = startNode(t, dir, url)
	waitStatus(t, s, "NoState with the old node", func(st *ipnstate.Status) bool {
		return st.BackendState == "NoState" && st.HaveNodeKey
	})
	told, err := logout(s)
	if err != nil || told {
		t.Fatalf("logout = %v, %v", told, err)
	}
	waitStatus(t, s, "logged-out node", func(st *ipnstate.Status) bool { return !st.HaveNodeKey })
	s.Close()

	// The next launch does not find the old node, and logs in once the server answers.
	s = startNode(t, dir, url)
	waitStatus(t, s, "logged-out node after a relaunch", func(st *ipnstate.Status) bool {
		return st.BackendState == "NeedsLogin" && !st.HaveNodeKey
	})
	logsInAgain(t, s, startControl(t, addr, true))
}
