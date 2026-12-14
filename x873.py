"""X873 V2.0 only. Keep GPIO requests alive across both control paths.
by codex on 2026.12.14
"""
import logging as log
import signal
import socket
import subprocess
import time
from contextlib import ExitStack
from pathlib import Path

VERSION = "0.1.0"
ADDRESS = "/run/x873/control"
MS = 1_000_000


class Controller:
    def __init__(self, initial, button):
        self.armed = initial == 0
        self.start = self.until = self.action = None
        self.retry = 0
        self.button = button

    def edge(self, rising, stamp):
        if not self.armed:
            self.armed = not rising
            return
        if self.action:
            return
        if rising:
            if self.start is not None:
                raise RuntimeError("Duplicate rising edge")
            self.start = stamp
        elif self.start is not None:
            self.classify(stamp)
            self.start = None

    def classify(self, stamp):
        width = stamp - self.start
        if width < 0:
            raise RuntimeError("Invalid GPIO timestamp")
        if width > 600 * MS:
            self.action = "poweroff"
        elif width > 200 * MS:
            self.action = "reboot"
        log.info("GPIO4 high %.3f ms -> %s", width / MS, self.action or "ignore")

    def request(self, now):
        if now < self.retry or not self.armed or self.start is not None or self.until or self.action:
            return b"busy"
        self.button.set_value(1)
        self.retry = now + 10000 * MS
        self.until = now + 2000 * MS
        log.info("GPIO23 high, software request accepted")
        return b"accepted"

    def restore(self, now):
        if self.until and now >= self.until:
            self.button.set_value(0)
            self.until = None
            log.info("GPIO23 restored low")

    def tick(self, now, level):
        self.restore(now)
        if level not in (0, 1):
            raise RuntimeError("Bad GPIO4 sample")
        if (not self.action and self.start is not None and level
                and now - self.start > 600 * MS):
            self.classify(now)
        return self.action if self.until is None else None


def monitor(g, line, button, server, stopping, dispatch):
    state = Controller(line.get_value(), button)
    log.info("v%s monitoring GPIO4, BOOT high, armed=%s", VERSION, state.armed)
    while not stopping():
        try:
            pending = line.event_wait(sec=0, nsec=10 * MS)
        except InterruptedError:
            continue
        state.restore(time.monotonic_ns())
        if pending:
            event = line.event_read()
            if event.type not in (g.LineEvent.RISING_EDGE, g.LineEvent.FALLING_EDGE):
                raise RuntimeError("Bad GPIO event")
            state.edge(event.type == g.LineEvent.RISING_EDGE,
                       event.sec * 10**9 + event.nsec)
            continue
        now = time.monotonic_ns()
        level = line.get_value()
        action = state.tick(now, level)
        if action:
            if not stopping():
                log.info("Requesting %s once", action)
                dispatch(action)
            return
        try:
            client, _ = server.accept()
        except BlockingIOError:
            continue
        with client:
            result = b"busy"
            try:
                client.settimeout(0.05)
                command = client.recv(4)
            except OSError:
                continue
            if command == b"OFF\n" and level == 0 and not stopping():
                result = state.request(time.monotonic_ns())
            try:
                client.sendall(result)
            except OSError:
                log.warning("Client disconnected")


def power(action):
    subprocess.run(["/usr/bin/systemctl", "--no-block", action], check=True, timeout=10)
    # Hold BOOT until systemd stops us. Never resubmit a successful request.
    while not stopped:
        time.sleep(0.1)


stopped = False


def stop(*_):
    global stopped
    stopped = True


def check_host():
    if not Path("/proc/device-tree/model").read_bytes().startswith(b"Raspberry Pi 4 Model B"):
        raise RuntimeError("Requires Raspberry Pi 4 Model B")
    import gpiod as g
    if not hasattr(g, "LINE_REQ_EV_BOTH_EDGES"):
        raise RuntimeError("Requires Bookworm python3-libgpiod 1.x")
    return g


def run(g):
    with ExitStack() as stack:
        chip = g.Chip("/dev/gpiochip0")
        stack.callback(chip.close)
        if "bcm2711" not in chip.label():
            raise RuntimeError("Unexpected GPIO controller")

        def claim(pin, kind, **settings):
            line = chip.get_line(pin)
            line.request(consumer="x873", type=kind, **settings)
            stack.callback(line.release)
            return line

        line = claim(4, g.LINE_REQ_EV_BOTH_EDGES)
        button = claim(23, g.LINE_REQ_DIR_OUT, default_vals=[0])
        claim(17, g.LINE_REQ_DIR_OUT, default_vals=[1])
        stack.callback(button.set_value, 0)
        server = stack.enter_context(socket.socket(socket.AF_UNIX))
        Path(ADDRESS).unlink(missing_ok=True)
        server.bind(ADDRESS)
        server.listen(1)
        server.setblocking(False)
        monitor(g, line, button, server, lambda: stopped, power)


if __name__ == "__main__":
    log.basicConfig(level=log.INFO, format="%(levelname)s %(message)s")
    signal.signal(signal.SIGTERM, stop)
    signal.signal(signal.SIGINT, stop)
    run(check_host())
