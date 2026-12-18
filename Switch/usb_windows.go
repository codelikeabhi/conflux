package main

import (
	"errors"
	"strings"

	"golang.org/x/sys/windows"
)

func (platform) usbDevices() ([]Device, error) {
	set, err := windows.SetupDiGetClassDevsEx(nil, "USB", 0, windows.DIGCF_PRESENT|windows.DIGCF_ALLCLASSES, 0, "")
	if err != nil {
		return nil, err
	}
	defer set.Close()
	var devices []Device
	controller := false
	for i := 0; ; i++ {
		info, err := set.EnumDeviceInfo(i)
		if errors.Is(err, windows.ERROR_NO_MORE_ITEMS) {
			break
		}
		if err != nil {
			return nil, err
		}
		raw, err := set.DeviceInstanceID(info)
		if err != nil {
			return nil, err
		}
		instance := strings.ToUpper(raw)
		if strings.HasPrefix(instance, `USB\ROOT_HUB`) {
			controller = true
			continue
		}
		parts := strings.Split(instance, `\`)
		if len(parts) != 3 || !strings.HasPrefix(parts[1], "VID_") || strings.Contains(parts[1], "&MI_") {
			continue
		}
		value, _ := set.DeviceRegistryProperty(info, windows.SPDRP_DEVICEDESC)
		name, _ := value.(string)
		devices = append(devices, Device{digest(instance), clean(name) + " · " + parts[1]})
	}
	if !controller {
		return nil, errors.New("no USB controller detected")
	}
	return devices, nil
}
