// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

package tsbridge

import (
	"context"
	"errors"
	"fmt"
	"net"

	"tailscale.com/client/local"
	"tailscale.com/ipn"
	"tailscale.com/tsnet"
)

// ErrNotOnTailnet is the prefix of the error of a request or a `/live` open
// whose target is not a device on the user's tailnet. Nothing was sent to it.
const ErrNotOnTailnet = "tsbridge: not on the tailnet"

var errNotOnTailnet = errors.New(ErrNotOnTailnet)

// tailnetDialer dials devices of s's tailnet and nothing else.
//
// The name is resolved once and the address it gave is the one that is checked
// and dialled. The address must belong to a node of the network map. An address
// behind a subnet router or an exit node does not: traffic to it leaves the
// tailnet at the router, and no node there vouches for who answers. The
// connection is made in the node's own network stack, which has no path to the
// phone's ordinary network, also when the peer goes away after the check.
func tailnetDialer(s *tsnet.Server) func(ctx context.Context, network, addr string) (net.Conn, error) {
	return func(ctx context.Context, network, addr string) (net.Conn, error) {
		lc, err := s.LocalClient()
		if err != nil {
			return nil, err
		}
		// Before Running there is no network map to look a device up in.
		st, err := lc.StatusWithoutPeers(ctx)
		if err != nil {
			return nil, err
		}
		if st.BackendState != ipn.Running.String() {
			if _, err := s.Up(ctx); err != nil {
				return nil, err
			}
		}
		d := s.Sys().Dialer.Get()
		dst, _, err := d.UserDialPlan(ctx, network, addr)
		if err != nil {
			return nil, err
		}
		if _, err := lc.WhoIs(ctx, dst.Addr().String()); err != nil {
			if errors.Is(err, local.ErrPeerNotFound) {
				return nil, errNotOnTailnet
			}
			return nil, err
		}
		return d.NetstackDialTCP(ctx, dst)
	}
}

// refusal moves ErrNotOnTailnet to the front of an error that the HTTP or
// WebSocket client wrapped, so the app can tell it by its prefix.
func refusal(err error) error {
	if errors.Is(err, errNotOnTailnet) {
		return fmt.Errorf("%s: %w", ErrNotOnTailnet, err)
	}
	return err
}
