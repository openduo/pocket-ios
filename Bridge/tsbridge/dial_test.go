// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

package tsbridge

import (
	"context"
	"crypto/tls"
	"crypto/x509"
	"net"
	"net/http"
	"net/http/httptest"
	"net/netip"
	"strconv"
	"strings"
	"testing"
	"time"

	"github.com/coder/websocket"
	"tailscale.com/derp/derpserver"
	"tailscale.com/ipn/ipnstate"
	"tailscale.com/net/netns"
	"tailscale.com/net/stun/stuntest"
	"tailscale.com/tailcfg"
	"tailscale.com/tsnet"
	"tailscale.com/tstest/integration/testcontrol"
	"tailscale.com/types/key"
	"tailscale.com/types/logger"
	"tailscale.com/types/nettype"
)

const (
	// The name in httptest's certificate, so the host's HTTPS verifies under it.
	serveName = "example.com"
	domain    = "tailtest.ts.net"
	lanAddr   = "192.0.2.10"
)

// join starts a node of the control server's tailnet and waits until it runs.
func join(t *testing.T, ctx context.Context, control *testcontrol.Server, name string) *tsnet.Server {
	t.Helper()
	s := &tsnet.Server{Dir: t.TempDir(), ControlURL: control.HTTPTestServer.URL, Hostname: name,
		Ephemeral: true, Logf: logger.Discard, UserLogf: logger.Discard}
	t.Cleanup(func() { s.Close() })
	if _, err := s.Up(ctx); err != nil {
		t.Fatalf("%s: %v", name, err)
	}
	return s
}

// relay runs a DERP and STUN server on loopback. (tstest/integration has one,
// but importing it pulls some fifty modules into go.mod.)
func relay(t *testing.T) *tailcfg.DERPMap {
	d := derpserver.New(key.NewNode(), logger.Discard)
	srv := httptest.NewUnstartedServer(derpserver.Handler(d))
	srv.Config.ErrorLog = logger.StdLogger(logger.Discard)
	srv.Config.TLSNextProto = map[string]func(*http.Server, *tls.Conn, http.Handler){}
	srv.StartTLS()
	stun, stopSTUN := stuntest.ServeWithPacketListener(t, nettype.Std{})
	t.Cleanup(func() {
		srv.CloseClientConnections()
		srv.Close()
		d.Close()
		stopSTUN()
	})
	return &tailcfg.DERPMap{Regions: map[tailcfg.DERPRegionID]*tailcfg.DERPRegion{1: {
		RegionID: 1, RegionCode: "test",
		Nodes: []*tailcfg.DERPNode{{
			Name: "t1", RegionID: 1, HostName: "127.0.0.1", IPv4: "127.0.0.1", IPv6: "none", STUNTestIP: "127.0.0.1",
			STUNPort: stun.Port, DERPPort: srv.Listener.Addr().(*net.TCPAddr).Port, InsecureForTests: true,
		}},
	}}}
}

// The bridge reaches the devices of its tailnet, by every kind of name and
// address they have, and nothing else: for any other target neither a request
// nor the /live socket sends a byte.
func TestDialsOnlyTailnetDevices(t *testing.T) {
	netns.SetEnabled(false)
	t.Cleanup(func() { netns.SetEnabled(true) })
	ctx, cancel := context.WithTimeout(context.Background(), time.Minute)
	defer cancel()
	control := &testcontrol.Server{
		DERPMap:        relay(t),
		DNSConfig:      &tailcfg.DNSConfig{Proxied: true},
		MagicDNSDomain: domain,
		Logf:           logger.Discard,
	}
	control.HTTPTestServer = httptest.NewUnstartedServer(control)
	control.HTTPTestServer.Start()
	t.Cleanup(control.HTTPTestServer.Close)

	host := join(t, ctx, control, "home")
	v4, v6 := host.TailscaleIPs()
	control.AddDNSRecords(tailcfg.DNSRecord{Name: serveName, Value: v4.String()})
	hostStatus, err := mustLocal(t, host).StatusWithoutPeers(ctx)
	if err != nil {
		t.Fatal(err)
	}
	// The home host also routes a LAN.
	lan := netip.MustParsePrefix("192.0.2.0/24")
	control.SetSubnetRoutes(hostStatus.Self.PublicKey, []netip.Prefix{lan})
	phone := join(t, ctx, control, "phone")

	seen := make(chan string, 64)
	app := http.HandlerFunc(func(w http.ResponseWriter, r *http.Request) {
		seen <- r.Header.Get("Authorization")
		if r.URL.Path == "/live" {
			c, err := websocket.Accept(w, r, nil)
			if err != nil {
				return
			}
			defer c.CloseNow()
			c.Read(context.Background())
			return
		}
		w.WriteHeader(http.StatusOK)
	})
	plainLn, err := host.Listen("tcp", ":80")
	if err != nil {
		t.Fatal(err)
	}
	go http.Serve(plainLn, app)
	// As `tailscale serve` publishes the channel: HTTPS on 443 under the host's name.
	certs := httptest.NewUnstartedServer(nil)
	certs.StartTLS()
	t.Cleanup(certs.Close)
	tlsLn, err := host.Listen("tcp", ":443")
	if err != nil {
		t.Fatal(err)
	}
	go http.Serve(tls.NewListener(tlsLn, certs.TLS), app)

	outside := httptest.NewServer(app)
	t.Cleanup(outside.Close)
	_, p, _ := net.SplitHostPort(outside.Listener.Addr().String())
	outsidePort, _ := strconv.Atoi(p)

	mu.Lock()
	useDialer(tailnetDialer(phone))
	pool := x509.NewCertPool()
	pool.AddCert(certs.Certificate())
	tr.TLSClientConfig = &tls.Config{RootCAs: pool}
	mu.Unlock()
	t.Cleanup(LiveClose)

	for _, c := range []struct {
		name, host string
		port       int
		tls        bool
		reached    bool
	}{
		{"MagicDNS name", "home." + domain, 80, false, true},
		{"short MagicDNS name", "home", 80, false, true},
		{"IPv4 address", v4.String(), 80, false, true},
		{"IPv6 address", v6.String(), 80, false, true},
		{"Tailscale Serve HTTPS name", serveName, 443, true, true},
		{"loopback", "127.0.0.1", outsidePort, false, false},
		{"IPv4-mapped loopback", "::ffff:127.0.0.1", outsidePort, false, false},
		{"name that resolves outside", "localhost", outsidePort, false, false},
		{"subnet-routed address", lanAddr, 80, false, false},
		{"tailnet address no device has", "100.127.255.1", 80, false, false},
	} {
		t.Run(c.name, func(t *testing.T) {
			SetTarget(c.host, c.port, c.tls, "tok")
			for what, call := range map[string]func() error{
				"request": func() error { _, err := Do("GET", "/api/state", "", nil, 10_000); return err },
				"stream":  func() error { _, err := Stream(1, "POST", "/api/speech", "", nil, &chunks{}); return err },
				"live":    func() error { return LiveOpen("/live", "", 10_000) },
			} {
				err := call()
				if c.reached {
					if err != nil {
						t.Fatalf("%s: %v", what, err)
					}
					if a := <-seen; a != "Bearer tok" {
						t.Fatalf("%s: Authorization = %q", what, a)
					}
					continue
				}
				if err == nil || !strings.HasPrefix(err.Error(), ErrNotOnTailnet) {
					t.Errorf("%s: err = %v, want %q", what, err, ErrNotOnTailnet)
				}
				select {
				case a := <-seen:
					t.Errorf("%s: a server outside received a request, Authorization %q", what, a)
				default:
				}
			}
		})
	}
}

func mustLocal(t *testing.T, s *tsnet.Server) interface {
	StatusWithoutPeers(context.Context) (*ipnstate.Status, error)
} {
	t.Helper()
	lc, err := s.LocalClient()
	if err != nil {
		t.Fatal(err)
	}
	return lc
}
