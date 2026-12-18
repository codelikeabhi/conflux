package main

import (
	"context"
	"encoding/json"
	"os/exec"
	"path/filepath"
	"strings"
	"syscall"
	"time"
	"unsafe"
)

func (platform) monitorCodes() []string {
	var codes []string
	enum := user.NewProc("EnumDisplayDevicesW")
	for i := uintptr(0); i < 128; i++ {
		var adapter displayDevice
		adapter.size = uint32(unsafe.Sizeof(adapter))
		if ok, _, _ := enum.Call(0, i, uintptr(unsafe.Pointer(&adapter)), 0); ok == 0 {
			break
		}
		if adapter.flags&1 == 0 {
			continue
		}
		for j := uintptr(0); j < 16; j++ {
			var monitor displayDevice
			monitor.size = uint32(unsafe.Sizeof(monitor))
			if ok, _, _ := enum.Call(uintptr(unsafe.Pointer(&adapter.name[0])), j, uintptr(unsafe.Pointer(&monitor)), 1); ok == 0 {
				break
			}
			if monitor.flags&1 == 0 {
				continue
			}
			parts := strings.Split(strings.ToUpper(syscall.UTF16ToString(monitor.id[:])), "#")
			if len(parts) >= 3 && len(parts[1]) == 7 {
				codes = append(codes, parts[1])
			}
		}
	}
	return codes
}
func (platform) diagnosticHints(p Profile) []string {
	return []string{"Windows monitor API • check graphics driver and dock support if DDC fails."}
}

// A live Follow worker owns the persistent PowerShell pipe. Use a separate,
// time-bounded inventory request so diagnostics cannot consume its events.
func (platform) diagnosticDevices() ([]Device, error) {
	ctx, cancel := context.WithTimeout(context.Background(), 12*time.Second)
	defer cancel()
	cmd := exec.CommandContext(ctx, filepath.Join(systemDir, "WindowsPowerShell", "v1.0", "powershell.exe"), "-NoLogo", "-NoProfile", "-NonInteractive", "-Command", enumerate)
	cmd.SysProcAttr = &syscall.SysProcAttr{HideWindow: true}
	cmd.Stdin = strings.NewReader("list\n")
	data, err := cmd.Output()
	if err != nil {
		return nil, err
	}
	var devices []Device
	if err = json.Unmarshal(data, &devices); err != nil {
		return nil, err
	}
	for i, d := range devices {
		devices[i] = Device{ID: digest(d.ID)}
	}
	return devices, nil
}
