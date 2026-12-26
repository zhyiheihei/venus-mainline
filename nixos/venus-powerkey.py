import argparse
import select
import subprocess
import sys
import threading
import time

import evdev
from evdev import ecodes

UNIT = "cage-tty1.service"
BACKLIGHT = "/etc/venus-bl-toggle.sh"
COOLDOWN = 0.8
RESCAN = 2.0
DRY_RUN_SWITCH_TIME = 0.5


def display_on():
    return (
        subprocess.run(["systemctl", "is-active", "--quiet", UNIT]).returncode
        == 0
    )


def backlight(action):
    subprocess.run(["/bin/sh", BACKLIGHT, action], check=False)


def switch():
    if display_on():
        subprocess.run(["systemctl", "stop", UNIT], check=False)
        backlight("off")
        print("local display off", flush=True)
    else:
        subprocess.run(["systemctl", "start", UNIT], check=False)
        backlight("on")
        print("local display on", flush=True)


class Toggler:
    def __init__(self, dry_run):
        self.dry_run = dry_run
        self.lock = threading.Lock()
        self.busy = False
        self.last = 0.0
        self.thread = None

    def feed(self, value):
        if value != 1:
            return
        with self.lock:
            if self.busy:
                print("key ignored, switch in progress", flush=True)
                return
            if time.monotonic() - self.last < COOLDOWN:
                print("key ignored, debounce", flush=True)
                return
            self.busy = True
            self.thread = threading.Thread(target=self._worker, daemon=True)
            self.thread.start()

    def apply_once(self):
        if self.dry_run:
            print("dry-run switch", flush=True)
            time.sleep(DRY_RUN_SWITCH_TIME)
        else:
            switch()

    def wait(self):
        thread = self.thread
        if thread is not None:
            thread.join()

    def _worker(self):
        try:
            self.apply_once()
        except Exception as error:
            print(f"switch failed: {error}", flush=True)
        finally:
            with self.lock:
                self.last = time.monotonic()
                self.busy = False


def power_name(name):
    name = name.lower()
    return "pwrkey" in name or "power button" in name


def power_devices():
    devices = []
    for path in evdev.list_devices():
        try:
            device = evdev.InputDevice(path)
        except OSError:
            continue
        try:
            keys = device.capabilities(absinfo=False).get(ecodes.EV_KEY, [])
        except OSError:
            device.close()
            continue
        if ecodes.KEY_POWER in keys and power_name(device.name):
            devices.append(device)
        else:
            device.close()
    return devices


def watch(toggler):
    devices = {}
    scanned = 0.0
    while True:
        if time.monotonic() - scanned > RESCAN:
            scanned = time.monotonic()
            for device in power_devices():
                if device.path in devices:
                    device.close()
                    continue
                try:
                    device.grab()
                except OSError:
                    pass
                devices[device.path] = device
                print(f"watching {device.path} ({device.name})", flush=True)
        if not devices:
            time.sleep(0.5)
            continue
        ready, _, _ = select.select(list(devices.values()), [], [], 1.0)
        for device in ready:
            try:
                events = list(device.read())
            except OSError:
                print(f"lost {device.path}", flush=True)
                devices.pop(device.path, None)
                device.close()
                continue
            for event in events:
                if (
                    event.type == ecodes.EV_KEY
                    and event.code == ecodes.KEY_POWER
                ):
                    toggler.feed(event.value)


def main():
    parser = argparse.ArgumentParser()
    parser.add_argument("--dry-run", action="store_true")
    parser.add_argument("--switch", action="store_true")
    parser.add_argument("--events-from-stdin", action="store_true")
    args = parser.parse_args()

    toggler = Toggler(args.dry_run)
    if args.switch:
        toggler.apply_once()
        return 0
    if args.events_from_stdin:
        for line in sys.stdin:
            line = line.strip()
            if line:
                toggler.feed(int(line))
        toggler.wait()
        return 0
    watch(toggler)
    return 0


if __name__ == "__main__":
    sys.exit(main())
