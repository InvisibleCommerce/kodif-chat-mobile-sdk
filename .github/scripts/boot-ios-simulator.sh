#!/usr/bin/env bash
# Boots an iPhone simulator on the runtime that matches the runner's default Xcode SDK (names change between images)
# and prints its udid. A newer runtime than the SDK runs WebKit very slowly: its processes took over a minute to launch.
# Booting before the tests keeps the simulator's first-boot work out of the first WKWebView test.
set -euo pipefail

sdk=$(xcrun --sdk iphonesimulator --show-sdk-version)
echo "iOS Simulator SDK $sdk" >&2
udid=$(SDK="$sdk" python3 -c 'import json, os, subprocess
devices = json.loads(subprocess.check_output(["xcrun", "simctl", "list", "devices", "available", "-j"]))["devices"]
sdk = os.environ["SDK"].replace(".", "-")
runtimes = sorted((r for r in devices if ".iOS-" in r), key=lambda r: [int(p) for p in r.split(".iOS-")[1].split("-")])
matching = [r for r in runtimes if r.endswith(".iOS-" + sdk)] or [r for r in runtimes if r.split(".iOS-")[1].split("-")[0] == sdk.split("-")[0]] or runtimes
print(next(d["udid"] for r in reversed(matching) for d in devices[r] if d["name"].startswith("iPhone")))')
xcrun simctl list devices | grep "$udid" >&2
xcrun simctl boot "$udid" || true
xcrun simctl bootstatus "$udid" -b >&2
echo "$udid"
