"""Run a Linux portable build on two disposable hosts. No access to a real clipboard."""

import argparse
from contextlib import ExitStack
from pathlib import Path
import re
import select
import subprocess
import time
import uuid


CODE = re.compile(rb"(?:[0-9A-F]{4} ){5}[0-9A-F]{4}")
ITEM = "/tmp/ConfluxTest.dat"


def docker(*args):
    output = subprocess.check_output(["docker", *args], timeout=20)
    return output.decode().strip()


def until(process, marker):
    output = bytearray()
    end = time.monotonic() + 12
    while not marker.search(output):
        if len(output) > 4096 or time.monotonic() > end:
            raise RuntimeError(bytes(output))
        if not select.select([process.stdout], [], [], 1)[0]:
            continue
        data = process.stdout.read(1)
        if not data:
            raise RuntimeError(bytes(output))
        output.extend(data)
    return bytes(output)


def transfer(machine, *args):
    return subprocess.Popen(
        ["docker", "exec", "-i", machine, "/conflux-switch", "transfer", *args],
        stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, bufsize=0,
    )


def check(test, message):
    if not test:
        raise AssertionError(message)


def trip(receiver, sender, approve, reverse=False):
    host, joiner = (sender, receiver) if reverse else (receiver, sender)
    expected_ip = docker("inspect", "--format", "{{range .NetworkSettings.Networks}}{{.IPAddress}}{{end}}", host)
    docker("exec", sender, "sh", "-c", f"head -c 987654 /dev/urandom > {ITEM}")
    digest = docker("exec", sender, "sha256sum", ITEM)
    listener = transfer(sender, "offer", ITEM) if reverse else transfer(receiver, "receive", "/tmp")
    until(listener, re.compile(rb"Ctrl\+C to cancel"))
    kind = "offer" if reverse else "transfer"
    found = docker("exec", joiner, "/conflux-switch", "nearby", kind, *([expected_ip] if reverse else []))
    check(found == expected_ip, "Discovery returned the wrong address")
    if reverse:
        send = listener
        receive = transfer(receiver, "fetch", found, "/tmp")
    else:
        receive = listener
        send = transfer(sender, "send", found, ITEM)
    sender_code = CODE.search(until(send, re.compile(b"Type MATCH")))[0]
    receiver_code = CODE.search(until(receive, CODE))[0]
    check(sender_code == receiver_code, "The two TLS comparison codes differ")
    send.stdin.write(b"MATCH\n")
    offer = until(receive, re.compile(b"Type MATCH"))
    check(b"ConfluxTest.dat" in offer and b"987654" in offer, "Wrong offer")
    docker("exec", receiver, "test", "!", "-e", ITEM)
    receive.stdin.write(b"MATCH\n" if approve else b"\n")
    for proc in (receive, send):
        output, _ = proc.communicate(timeout=12)
        check((proc.returncode == 0) == approve, output)
    if approve:
        check(docker("exec", receiver, "sha256sum", ITEM) == digest, "Content mismatch")
    else:
        docker("exec", receiver, "test", "!", "-e", ITEM)
    print("PASS", kind, "Approved file, SHA-256 verified" if approve else "Receiver declined, no file published")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("binary", type=Path, help="Absolute or relative Linux binary path")
    parser.add_argument("image", help="Existing local Linux image with sh, sleep, head, test, unlink and sha256sum")
    options = parser.parse_args()
    binary = options.binary.resolve(strict=True)
    check(binary.is_file(), "Expected a file")
    network = "conflux-test-" + uuid.uuid4().hex[:12]
    with ExitStack() as stack:
        docker("network", "create", "--internal", network)
        stack.callback(docker, "network", "rm", network)
        hosts = [network + suffix for suffix in ("-a", "-b")]
        for name in hosts:
            docker("run", "--pull=never", "-d", "--network", network, "--name", name,
                   "-v", f"{binary}:/conflux-switch:ro", options.image, "sleep", "180")
            stack.callback(docker, "rm", "-f", name)
        for reverse in (False, True):
            trip(*hosts, False, reverse)
            trip(*hosts, True, reverse)
            # Swap the roles. The original source no longer needs its local sample.
            docker("exec", hosts[1], "unlink", ITEM)
            trip(*reversed(hosts), True, reverse)
            docker("exec", hosts[0], "unlink", ITEM)


if __name__ == "__main__":
    main()
