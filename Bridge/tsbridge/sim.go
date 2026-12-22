// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

//go:build pocketsim

package tsbridge

import (
	"context"
	"net"
	"net/netip"
)

// simulated replaces the Tailscale node with one that always runs and whose
// only device is this machine, so the app in the iOS Simulator reaches
// Tools/mock-channel without a login. `scripts/build-tsbridge.sh sim` builds it
// for the simulator only; a device build or an archive cannot link it.
const simulated = true

// dialLoopback dials a loopback address and refuses every other target as the
// real node refuses a host outside the tailnet.
func dialLoopback(ctx context.Context, network, addr string) (net.Conn, error) {
	a, err := netip.ParseAddrPort(addr)
	if err != nil || !a.Addr().IsLoopback() {
		return nil, errNotOnTailnet
	}
	return (&net.Dialer{}).DialContext(ctx, network, addr)
}
