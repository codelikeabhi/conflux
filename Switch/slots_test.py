import unittest
from types import SimpleNamespace
from slots import run, eligible, Unsupported, CHANGE, HOSTS, DEVICE


class Simulated:
    def __init__(self):
        self.devices_here = {b"a": ("Keys",1), b"b": ("Mouse",2)}
        self.moves = []
        self.stuck = self.unpaired = self.disabled = False

    def devices(self):
        return dict(self.devices_here)

    def open(self, p):
        return p

    def close(self, p):
        pass

    def write(self, path, request, n):
        assert request[:2] == b"\x11\xff" and n == 20
        idx, fn, arg = request[2], request[3] >> 4, request[4]
        if idx == 0:
            data = [0 if self.disabled else {CHANGE: 9, HOSTS: 10, DEVICE: 2}[int.from_bytes(request[4:6], "big")]]
        elif idx == 2 and fn == 2:
            data = [0 if path == b"a" else 3]
        elif idx == 9 and fn == 0:
            data = [3,0]
        elif idx == 10 and fn == 0:
            data = [1,0,3,0]
        elif idx == 10 and fn == 1:
            data = [arg, int(arg != 2 and not self.unpaired)]
        elif idx == 9 and fn == 1:
            self.moves.append((path,arg))
            if not self.stuck:
                self.devices_here.pop(path)
            return n
        else:
            raise AssertionError("unexpected request")
        self.msg = (request[:4] + bytes(data)).ljust(20,b"\0")
        return n

    def read(self, fd, data, size, timeout):
        data.raw = self.msg
        return len(self.msg)


class Tests(unittest.TestCase):
    def test_switch(self):
        sim=Simulated()
        info=run(sim)
        self.assertEqual(info["slots"],[2])
        self.assertEqual(sim.moves,[])
        times=[]
        run(sim,2,info["key"],times.append)
        self.assertEqual(sim.moves,[(b"a",1),(b"b",1)])
        self.assertEqual(times,[5,2])

    def test_safety(self):
        sim=Simulated()
        info=run(sim)
        for slot,key in [(2,"other"),(1,info["key"]),(3,info["key"])]:
            with self.assertRaises(Unsupported):
                run(sim,slot,key)
        sim.unpaired=True
        with self.assertRaises(Unsupported):
            run(sim)
        sim.disabled=True
        with self.assertRaises(Unsupported):
            run(sim)
        self.assertFalse(sim.moves)

    def test_stop_after_stale_departure(self):
        sim=Simulated()
        sim.stuck=True
        with self.assertRaises(Unsupported):
            run(sim,2,run(sim)["key"],lambda _: None)
        self.assertEqual(sim.moves,[(b"a",1)])

    def test_non_logitech_and_non_vendor_rejected(self):
        for vendor,page,bus in [(1,0xff00,2),(0x46d,1,2),(0x46d,0xff00,1)]:
            self.assertFalse(eligible(SimpleNamespace(vendor=vendor,page=page,bus=bus,path=b"test")))
