"""Conflux optional direct-Bluetooth HID++ adapter. Run in isolated Python.

Only query direct Logitech vendor collections. Never write to a receiver, pair,
unpair or attempt to change a slot without matching both read-back reports.
"""
import ctypes as C
import hashlib
import json
import os
import sys
import time
from pathlib import Path

VENDOR = 0x046D
BLUETOOTH = 2
CHANGE, HOSTS, DEVICE = 0x1814, 0x1815, 0x0005
KINDS = {0: "Keyboard", 3: "Mouse"}
MISSING = "Install HIDAPI 0.14 or later for direct Bluetooth switching."


class Unsupported(Exception):
    pass


class Entry(C.Structure):
    pass


Entry._fields_ = [
    ("path", C.c_char_p), ("vendor", C.c_ushort), ("product", C.c_ushort),
    ("serial", C.c_void_p), ("release", C.c_ushort), ("maker", C.c_void_p),
    ("name", C.c_wchar_p), ("page", C.c_ushort), ("usage", C.c_ushort),
    ("interface", C.c_int), ("next", C.POINTER(Entry)), ("bus", C.c_int)
]


class Library:
    def __init__(self):
        if sys.platform == "darwin":
            choices = ["/opt/homebrew/lib/libhidapi.dylib"]
        elif sys.platform == "win32":
            choices = [str(Path(os.environ.get("ProgramFiles", r"C:\Program Files")) / "HIDAPI" / "hidapi.dll")]
        else:
            choices = ["libhidapi-hidraw.so.0"]
        self.lib = C.CDLL(choices[0])
        def api(name, out, *args):
            fn = getattr(self.lib, "hid_" + name)
            fn.argtypes = args
            fn.restype = out
            return fn
        version = api("version", C.POINTER(C.c_int))()
        if not version or version[0] != 0 or version[1] < 14:
            raise Unsupported(MISSING)
        if api("init", C.c_int)() != 0:
            raise Unsupported("HIDAPI could not start.")
        if sys.platform == "darwin":
            api("darwin_set_open_exclusive", None, C.c_int)(0)
        ptr, num, size, string = C.c_void_p, C.c_int, C.c_size_t, C.c_char_p
        self.list = api("enumerate", C.POINTER(Entry), C.c_ushort, C.c_ushort)
        self.free = api("free_enumeration", None, C.POINTER(Entry))
        self.open = api("open_path", ptr, string)
        self.close = api("close", None, ptr)
        self.write = api("write", num, ptr, string, size)
        self.read = api("read_timeout", num, ptr, ptr, size, num)

    def devices(self):
        head = self.list(VENDOR, 0)
        result = {}
        try:
            cur = head
            while cur:
                e = cur.contents
                if eligible(e):
                    name = "".join(x for x in (e.name or "") if x.isprintable())[:50]
                    result[e.path] = (name or "Logitech", e.product)
                cur = e.next
        finally:
            if head:
                self.free(head)
        return result


def eligible(e):
    return (e.vendor == VENDOR and e.bus == BLUETOOTH and e.page >= 0xff00
            and bool(e.path))


class Radio:
    def __init__(self, lib, path):
        self.lib, self.path = lib, path
        self.fd = lib.open(path)
        if not self.fd:
            raise Unsupported("Bluetooth access denied.")
        self.token = 0

    def close(self):
        if self.fd:
            self.lib.close(self.fd)
            self.fd = None

    def query(self, feature, function, args=b"", switch=False):
        self.token = self.token % 15 + 1
        header = bytes((0x11, 0xff, feature, (function << 4) | self.token))
        request = (header + args).ljust(20, b"\0")
        if self.lib.write(self.fd, request, len(request)) != len(request):
            raise Unsupported("Bluetooth connection changed.")
        if switch:
            return
        until = time.monotonic() + 0.65
        buf = C.create_string_buffer(64)
        while time.monotonic() < until:
            n = self.lib.read(self.fd, buf, 64, 100)
            if n < 0:
                break
            msg = buf.raw[:n]
            if n not in (7, 20) or msg[0] not in (0x10, 0x11) or msg[1] not in (0, 255):
                continue
            if msg[2] in (0xff, 0x8f) and msg[3:5] == header[2:4]:
                break
            if msg[2:4] == header[2:4]:
                return msg[4:]
        raise Unsupported("No matching HID++ response.")

    def feature(self, code):
        index = self.query(0, 0, code.to_bytes(2, "big"))[0]
        if not 1 <= index < 0xf0:
            raise Unsupported("Missing HID++ capability.")
        return index

    def inspect(self):
        change = self.feature(CHANGE)
        hosts = self.feature(HOSTS)
        device = self.feature(DEVICE)
        if len({change, hosts, device}) != 3:
            raise Unsupported("Invalid feature mapping.")
        kind = KINDS.get(self.query(device, 2)[0])
        count, active = self.query(change, 0)[:2]
        info = self.query(hosts, 0)
        if (not kind or not 2 <= count <= 3 or active >= count or len(info) < 4
                or not info[0] & 1 or info[2:4] != bytes((count, active))):
            raise Unsupported("Unconfirmed host list.")
        paired = []
        for slot in range(count):
            reply = self.query(hosts, 1, bytes((slot,)))
            if len(reply) < 6 or reply[0] != slot or reply[1] not in (0, 1):
                raise Unsupported("Unknown pairing state.")
            if slot == active and reply[1] != 1:
                raise Unsupported("Active slot does not report a pairing.")
            if reply[1] == 1 and slot != active:
                paired.append(slot + 1)
        return kind, active + 1, paired, change

    def request(self, target, original):
        current = self.inspect()
        if original != current or target not in current[2]:
            raise Unsupported("Host list changed. Check the pair again.")
        self.query(current[3], 1, bytes((target - 1,)), switch=True)


def run(lib, slot=None, expected=None, wait=time.sleep):
    devices = lib.devices()
    if len(devices) > 8:
        raise Unsupported("Too many interfaces to identify a single pair.")
    radios, matched = [], {}
    try:
        for path, (name, product) in devices.items():
            try:
                radio = Radio(lib, path)
                radios.append(radio)
                info = radio.inspect()
            except Unsupported:
                continue
            if info[0] in matched:
                raise Unsupported("Multiple devices detected. Connect just one supported pair.")
            matched[info[0]] = (radio, info, name, product)
        if set(matched) != {"Keyboard", "Mouse"}:
            raise Unsupported("No compatible Logitech Bluetooth pair found. Use Bluetooth Follow instead.")
        keyboard, mouse = matched["Keyboard"], matched["Mouse"]
        available = sorted(set(keyboard[1][2]).intersection(mouse[1][2]))
        if not available:
            raise Unsupported("No shared paired destination. Check the slots on both devices.")
        digest = hashlib.sha256()
        for item in (keyboard, mouse):
            digest.update(item[0].path + b"\0")
            digest.update(repr(item[1:]).encode())
        key = digest.hexdigest()
        if slot is None:
            return dict(key=key, slots=available, keyboard=keyboard[2], mouse=mouse[2])
        if type(slot) is not int or slot not in available or key != expected:
            raise Unsupported("The pair or destination changed. Check again.")
        # Check the whole pair before touching either device. A successful
        # report write is not proof that a device joined the other computer.
        if mouse[0].inspect() != mouse[1]:
            raise Unsupported("Mouse changed. Check again.")
        for item in (keyboard, mouse):
            radio, info = item[:2]
            radio.request(slot, info)
            radio.close()
            # Space departures so the normal Follow filter can distinguish
            # them from a simultaneous radio reset. Never retry a command.
            wait(5 if item is keyboard else 2)
            if radio.path in lib.devices():
                raise Unsupported(info[0] + " departure unconfirmed. Check both hardware slots.")
        return dict(message="Both devices left. Check the other computer for arrival.")
    finally:
        for radio in radios:
            radio.close()


def main(args):
    try:
        if args == ["check"]:
            return run(Library())
        if len(args) == 3 and args[0] == "move" and args[1] in ("1","2","3"):
            return run(Library(), int(args[1]), args[2])
        raise Unsupported("Check the pair before switching.")
    except Unsupported as e:
        return {"error": str(e)}
    except (OSError, AttributeError):
        return {"error": MISSING}
    except Exception:
        return {"error":"Cannot verify both devices. Use the hardware slots to return."}


if __name__ == "__main__":
    print(json.dumps(main(sys.argv[1:])))
