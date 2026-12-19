package main

import (
	"context"
	"errors"
	"fmt"
	"net"
	"slices"
	"sort"
	"syscall"
	"time"
)

// A discovery datagram is only a hint, never a trust decision. It carries no
// hostname, port, identity, file metadata, clipboard or selectable destination.
const nearbyPort = 24804

var nearbyGroup = net.IPv4(239, 255, 24, 8)

func nearbyMessage(kind string) string {
	switch kind {
	case "pair", "temporary", "transfer", "offer":
		return "CONFLUX/1 " + kind
	}
	return ""
}

func nearbyQuery(kind string) string {
	if kind == "transfer" || kind == "offer" {
		return "CONFLUX/1 FIND " + kind
	}
	return ""
}

func nearbyInterfaces() map[*net.Interface][]*net.IPNet {
	result := make(map[*net.Interface][]*net.IPNet)
	interfaces, _ := net.Interfaces()
	for i := range interfaces {
		device := &interfaces[i]
		if device.Flags&net.FlagUp == 0 || device.Flags&net.FlagMulticast == 0 || device.Flags&(net.FlagLoopback|net.FlagPointToPoint) != 0 {
			continue
		}
		addrs, _ := device.Addrs()
		for _, a := range addrs {
			if subnet, ok := a.(*net.IPNet); ok && subnet.IP.To4() != nil && subnet.IP.IsPrivate() {
				result[device] = append(result[device], subnet)
			}
		}
	}
	return result
}

// Some docks, access points and isolated bridges suppress multicast. Only
// send a fallback inside the actual private subnet, never to a routed address.
func nearbyBroadcast(address *net.IPNet) net.IP {
	ones, bits := address.Mask.Size()
	if bits != 32 || ones < 16 || ones > 30 {
		return nil
	}
	ip := append(net.IP(nil), address.IP.To4()...)
	for i := range ip {
		ip[i] |= ^address.Mask[i]
	}
	if !ip.IsPrivate() {
		return nil
	}
	return ip
}

func advertiseNearby(ctx context.Context, kind string) {
	msg := nearbyMessage(kind)
	if msg == "" {
		return
	}
	if query := nearbyQuery(kind); query != "" {
		if sock, err := net.ListenUDP("udp4", &net.UDPAddr{Port: nearbyPort}); err == nil {
			go answerNearby(ctx, sock, query, msg)
		}
	}
	// Multicast IPv4 defaults to a single hop. Bind one socket per source.
	for _, subnets := range nearbyInterfaces() {
		for _, addr := range subnets {
			c, err := net.ListenUDP("udp4", &net.UDPAddr{IP: addr.IP})
			if err != nil {
				continue
			}
			raw, err := c.SyscallConn()
			if err != nil {
				c.Close()
				continue
			}
			var optionErr error
			err = raw.Control(func(fd uintptr) {
				_ = syscall.SetsockoptInt(nearbyFD(fd), syscall.SOL_SOCKET, syscall.SO_BROADCAST, 1)
				optionErr = syscall.SetsockoptInet4Addr(nearbyFD(fd), syscall.IPPROTO_IP, syscall.IP_MULTICAST_IF, [4]byte(addr.IP.To4()))
			})
			if err != nil || optionErr != nil {
				c.Close()
				continue
			}
			go func() {
				defer c.Close()
				ticker := time.NewTicker(time.Second)
				defer ticker.Stop()
				for i := 0; i < 180 && ctx.Err() == nil; i++ {
					_, _ = c.WriteToUDP([]byte(msg), &net.UDPAddr{IP: nearbyGroup, Port: nearbyPort})
					if dest := nearbyBroadcast(addr); dest != nil && i%2 == 0 {
						_, _ = c.WriteToUDP([]byte(msg), &net.UDPAddr{IP: dest, Port: nearbyPort})
					}
					select {
					case <-ctx.Done():
						return
					case <-ticker.C:
					}
				}
			}()
		}
	}
}

func nearbyNetworks() []*net.IPNet {
	var nets []*net.IPNet
	for _, subnets := range nearbyInterfaces() {
		nets = append(nets, subnets...)
	}
	return nets
}

// Reply once per second at most, to the source on our fixed discovery port.
// Discovery never authenticates the peer or authorizes a transfer.
func answerNearby(ctx context.Context, sock *net.UDPConn, query, reply string) {
	defer sock.Close()
	stop := context.AfterFunc(ctx, func() { sock.Close() })
	defer stop()
	sock.SetReadDeadline(time.Now().Add(3 * time.Minute))
	var data [64]byte
	for ctx.Err() == nil {
		n, from, err := sock.ReadFromUDP(data[:])
		if err != nil {
			return
		}
		if from.Port == nearbyPort && string(data[:n]) == query && nearbyNeighbor(from.IP, nearbyNetworks()) {
			_, _ = sock.WriteToUDP([]byte(reply), from)
			select {
			case <-ctx.Done():
				return
			case <-time.After(time.Second):
			}
		}
	}
}

func nearbyNeighbor(from net.IP, subnets []*net.IPNet) bool {
	if !from.IsPrivate() || from.To4() == nil {
		return false
	}
	for _, network := range subnets {
		if network.IP.Equal(from) {
			return false
		}
	}
	for _, network := range subnets {
		if ones, bits := network.Mask.Size(); bits != 32 || ones == 0 || !network.Contains(from) {
			continue
		}
		base := from.Mask(network.Mask).To4()
		top := make(net.IP, 4)
		for i := range top {
			top[i] = base[i] | ^network.Mask[i]
		}
		if !base.Equal(from) && !top.Equal(from) {
			return true
		}
	}
	return false
}

func acceptsNearby(kind, message string, from net.IP, subnets []*net.IPNet) bool {
	return message != "" && message == nearbyMessage(kind) && nearbyNeighbor(from, subnets)
}

func findNearby(ctx context.Context, kind, hint string) []string {
	ctx, cancel := context.WithTimeout(ctx, 2400*time.Millisecond)
	defer cancel()
	nets := nearbyNetworks()
	if len(nets) == 0 {
		return nil
	}
	sock, err := net.ListenUDP("udp4", &net.UDPAddr{Port: nearbyPort})
	if err != nil {
		return nil
	}
	defer sock.Close()
	closeOnStop := context.AfterFunc(ctx, func() { sock.Close() })
	defer closeOnStop()
	if raw, err := sock.SyscallConn(); err == nil {
		raw.Control(func(fd uintptr) {
			for _, network := range nets {
				req := syscall.IPMreq{Multiaddr: [4]byte(nearbyGroup.To4()), Interface: [4]byte(network.IP.To4())}
				_ = syscall.SetsockoptIPMreq(nearbyFD(fd), syscall.IPPROTO_IP, syscall.IP_ADD_MEMBERSHIP, &req)
			}
		})
	}
	if query, ip := nearbyQuery(kind), net.ParseIP(hint); query != "" && nearbyNeighbor(ip, nets) {
		_, _ = sock.WriteToUDP([]byte(query), &net.UDPAddr{IP: ip, Port: nearbyPort})
	}
	var data [64]byte
	var list []string
	seen := map[string]bool{}
	for i := 0; i < 128 && len(list) < 8; i++ {
		n, from, err := sock.ReadFromUDP(data[:])
		if err != nil {
			break
		}
		if acceptsNearby(kind, string(data[:n]), from.IP, nets) && !seen[from.IP.String()] {
			list = append(list, from.IP.String())
			seen[from.IP.String()] = true
		}
	}
	sort.Strings(list)
	return list
}

func pickNearby(view graphical, kind string) (string, error) {
	return pickNearbyWithHint(view, kind, "")
}

func pickNearbyWithHint(view graphical, kind, hint string) (string, error) {
	var found []string
	guide{view}.working("Looking for nearby computers…", func() { found = findNearby(context.Background(), kind, hint) })
	return chooseNearby(view, found, hint)
}

func chooseNearby(view graphical, found []string, hint string) (string, error) {
	choices := append([]string{}, found...)
	if validHost(hint) && !slices.Contains(found, hint) {
		choices = append(choices, "Saved Address · "+hint)
	}
	if len(choices) == 0 {
		return "", nil
	}
	n, err := guide{view}.pick("Nearby Computers", "Check the address on the host. A saved address may be offline.", append(choices, "Enter Address…"))
	if err != nil || n == len(choices) {
		return "", err
	}
	if n == len(found) {
		return hint, nil
	}
	return found[n], nil
}

func nearbyCommand(kind, hint string) error {
	if nearbyMessage(kind) == "" {
		return errors.New("choose pair, temporary, transfer or offer")
	}
	hosts := findNearby(context.Background(), kind, hint)
	if len(hosts) == 0 {
		return errors.New("no nearby host found. Enter the address shown by the other computer")
	}
	for _, ip := range hosts {
		fmt.Println(ip)
	}
	return nil
}
