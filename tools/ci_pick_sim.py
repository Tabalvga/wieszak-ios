#!/usr/bin/env python3
"""Pick an available iPhone simulator UDID from `xcrun simctl list devices available -j`."""
import json
import subprocess
import sys

raw = subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"], text=True)
data = json.loads(raw)["devices"]
candidates = []
for runtime, devices in data.items():
    if "iOS" not in runtime:
        continue
    for device in devices:
        if not device.get("isAvailable", True):
            continue
        name = device.get("name", "")
        if not name.startswith("iPhone"):
            continue
        # Prefer non-Pro, recent models with a stable runtime.
        priority = 0
        for score, needle in enumerate(["iPhone 16 (", "iPhone 16e", "iPhone 17 (", "iPhone 16 Pro", "iPhone 17 Pro", "iPhone 15 ("]):
            if needle in name:
                priority = score
                break
        else:
            priority = 50
        candidates.append((priority, runtime, name, device["udid"]))
candidates.sort(key=lambda item: (item[0], item[1]))
if not candidates:
    sys.exit("No iPhone simulator found")
print(candidates[0][3])
print(candidates[0][2], file=sys.stderr)
