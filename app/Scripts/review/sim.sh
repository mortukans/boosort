#!/bin/bash
# Unpacks the one build, makes a fresh simulator and installs the app. Usage: source sim.sh "<device type name>"
set -x
mkdir -p "$RUNNER_TEMP/p" && tar xzf products.tgz -C "$RUNNER_TEMP/p"
export APP=$(find "$RUNNER_TEMP/p" -name "BooSort.app" -path "*iphonesimulator*" | head -1)
export RUNFILE=$(find "$RUNNER_TEMP/p" -name "*.xctestrun" | head -1)
RUNTIME=$(xcrun simctl list runtimes -j | python3 -c "import json,sys;r=[x for x in json.load(sys.stdin)['runtimes'] if x['isAvailable'] and x['platform']=='iOS'];r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]);print(r[-1]['identifier'])")
export UDID=$(xcrun simctl create Review "$1" "$RUNTIME")
xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b >/dev/null
xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 || true
mkdir -p out; { echo "device: $1"; echo "runtime: $RUNTIME"; xcodebuild -version; sw_vers; sysctl -n machdep.cpu.brand_string hw.ncpu; } > "out/device-$(echo "$1" | tr ' ()' '---').txt"
xcrun simctl install "$UDID" "$APP"
sleep 45   # a new simulator does a lot of work in its first minute
set +x
