// Copyright 2026 openduo
// SPDX-License-Identifier: FSL-1.1-Apache-2.0

//go:build !pocketsim

package tsbridge

import (
	"context"
	"net"
)

// simulated: see sim.go. Never true in a bridge that runs on a phone.
const simulated = false

func dialLoopback(context.Context, string, string) (net.Conn, error) { return nil, errNotOnTailnet }
