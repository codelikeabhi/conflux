package main

import (
	"context"
	"errors"
	"fmt"
	"net"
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
	case "pair", "temporary", "transfer":
		return "CONFLUX/1 " + kind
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

func acceptsNearby(kind, message string, from net.IP, subnets []*net.IPNet) bool {
	if message == "" || message != nearbyMessage(kind) || !from.IsPrivate() || from.To4() == nil {
		return false
	}
	for _, network := range subnets {
		if network.IP.Equal(from) {
			return false
		}
	}
	for _, network := range subnets {
		if network.Contains(from) {
			return true
		}
	}
	return false
}

func findNearby(ctx context.Context, kind string) []string {
	ctx, cancel := context.WithTimeout(ctx, 2400*time.Millisecond)
	defer cancel()
	var nets []*net.IPNet
	for _, subnets := range nearbyInterfaces() {
		nets = append(nets, subnets...)
	}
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
	var found []string
	guide{view}.working("Looking for nearby computers…", func() { found = findNearby(context.Background(), kind) })
	if len(found) == 0 {
		return "", nil
	}
	n, err := guide{view}.pick("Nearby Computers", "Choose the address shown on the other computer. Compare both codes before approving.", append(found, "Enter Address…"))
	if err != nil || n == len(found) {
		return "", err
	}
	return found[n], nil
}
func nearbyCommand(kind string) error {
	if nearbyMessage(kind) == "" {
		return errors.New("choose pair, temporary or transfer")
	}
	hosts := findNearby(context.Background(), kind)
	if len(hosts) == 0 {
		return errors.New("no nearby host found. Enter the address shown by the other computer")
	}
	for _, ip := range hosts {
		fmt.Println(ip)
	}
	return nil
}
