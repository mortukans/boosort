#!/bin/bash
# Review capture R01 on the owner's Mac mini. The part to run is the first word of .github/mac-part.txt:
# smoke | screens | record | bugs | tests. Uses only simulators made here (by ID) and deletes them at the end.
set -uo pipefail
cd "$(dirname "$0")/.."
PART=$(awk 'NR==1{print $1}' .github/mac-part.txt); S=app/Scripts/review; BUNDLE=lv.boosort.app; F=/tmp/boosort-review
rm -rf out; ln -s "$RESULTS_DIR" out
rm -rf $F /tmp/boosort-perf /tmp/boosort-shots
stamp() { echo "===== $(date -u '+%H:%M:%S') $*" | tee -a out/timeline.txt; }
CREATED=(); PIDS=()
cleanup() {
  for p in "${PIDS[@]:-}"; do [ -n "$p" ] && kill "$p" 2>/dev/null; done
  for id in "${CREATED[@]:-}"; do [ -n "$id" ] && { xcrun simctl shutdown "$id"; xcrun simctl delete "$id"; } >/dev/null 2>&1; done
  rm -rf $F /tmp/boosort-perf /tmp/boosort-shots out
}
trap cleanup EXIT
RT=$(xcrun simctl list runtimes -j | python3 -c "import json,sys; r=[x for x in json.load(sys.stdin)['runtimes'] if x.get('isAvailable') and x.get('platform')=='iOS']; r.sort(key=lambda x:[int(p) for p in x['version'].split('.')]); print(r[-1]['identifier'])")
newsim() { # out name, device types... ; sets UDID
  local label=$1; shift; UDID=""
  for t in "$@"; do UDID=$(xcrun simctl create "BooSort-$label-$$" "com.apple.CoreSimulator.SimDeviceType.$t" "$RT" 2>/dev/null) && { echo "$label: $t, $RT" >> out/devices.txt; break; }; done
  [ -n "$UDID" ] || { echo "no simulator for $label"; exit 1; }
  export UDID; CREATED+=("$UDID")
  xcrun simctl boot "$UDID"; xcrun simctl bootstatus "$UDID" -b >/dev/null
  xcrun simctl status_bar "$UDID" override --time 9:41 --batteryState charged --batteryLevel 100 >/dev/null 2>&1
  xcrun simctl install "$UDID" "$APP"
}
play() { # one ReviewVideos test
  stamp "$1"
  xcodebuild test-without-building -project app/BooSort.xcodeproj -scheme BooSort -configuration Debug -destination "id=$UDID" \
    -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" -parallel-testing-enabled NO \
    CODE_SIGNING_ALLOWED=NO "-only-testing:BooSortUITests/ReviewVideos/$1" 2>&1 | tee "out/run-$1.txt"
  [ "${PIPESTATUS[0]}" = 0 ] || FAILED="$FAILED $1"
}
startrecorder() {
  xcrun simctl terminate "$UDID" $BUNDLE >/dev/null 2>&1; xcrun simctl uninstall "$UDID" $BUNDLE; xcrun simctl install "$UDID" "$APP"
  bash $S/recorder.sh & PIDS+=($!)
  xcrun simctl spawn "$UDID" log stream --level info --style compact --predicate 'process == "BooSort"' > out/console-full.txt 2>&1 & PIDS+=($!)
}
FAILED=""
stamp "part $PART"
{ echo "part $PART"; git rev-parse HEAD; echo "app tree $(git rev-parse HEAD:app)"; xcodebuild -version; echo "$RT"; sw_vers; sysctl -n machdep.cpu.brand_string; } | tee out/BUILD-INFO.txt
(cd app && xcodegen generate) || exit 1
xcodebuild clean build-for-testing -project app/BooSort.xcodeproj -scheme BooSort -configuration Debug -destination "id=$SIMULATOR_ID" \
  -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" CODE_SIGNING_ALLOWED=NO 2>&1 | tee out/build.txt
grep -qF "** TEST BUILD SUCCEEDED **" out/build.txt || exit 1
cp app/BooSort.xcodeproj/project.xcworkspace/xcshareddata/swiftpm/Package.resolved out/ 2>/dev/null
APP="$DERIVED_DATA/Build/Products/Debug-iphonesimulator/BooSort.app"
stamp "built"
case "$PART" in
smoke)
  newsim 390 iPhone-16e iPhone-17e iPhone-14
  printf '05-home|-shot home|8\n' > /tmp/boosort-smoke-$$.txt
  bash $S/shots.sh /tmp/boosort-smoke-$$.txt out/screens/390; rm -f /tmp/boosort-smoke-$$.txt
  startrecorder; play test08_Stress ;;
screens)
  LARGE='05-home|-shot home|6
11-how-to-play|-shot how-to-play|6
12-win|-shot level-24 -panel win|6
13-fail|-shot level-30 -panel fail|6
23-shop|-shot shop|6
25-settings|-shot settings|6'
  newsim 390 iPhone-16e iPhone-17e iPhone-14
  # The launch screen: pictures of the first two seconds after a cold start.
  mkdir -p out/screens/launch
  xcrun simctl launch "$UDID" $BUNDLE >/dev/null & for i in 1 2 3 4 5 6; do xcrun simctl io "$UDID" screenshot "out/screens/launch/$i.png" >/dev/null 2>&1; done; wait $!
  bash $S/shots.sh $S/screens-390.txt out/screens/390 | tee out/shots-390.log
  newsim 375 iPhone-SE-3rd-generation
  bash $S/shots.sh $S/screens-other.txt out/screens/375 | tee out/shots-375.log
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  echo "$LARGE" > out/large.txt; bash $S/shots.sh out/large.txt out/screens/375-largest-text; rm -f out/large.txt
  newsim 440 iPhone-17-Pro-Max iPhone-16-Pro-Max
  bash $S/shots.sh $S/screens-other.txt out/screens/440 | tee out/shots-440.log ;;
record)
  newsim 390 iPhone-16e iPhone-17e iPhone-14; startrecorder
  for t in test03_NewRules test04_HardLevel test05_FailAndRevive test06_Modes test08_Stress test07_AllMenus; do play $t; done ;;
fix2)
  newsim 390 iPhone-16e iPhone-17e iPhone-14; startrecorder
  for t in testExtra_ReplayLevel2 test05_FailAndRevive testBug11_BackAfterLevel300; do play $t; done ;;
fix)
  newsim 390 iPhone-16e iPhone-17e iPhone-14; startrecorder
  for t in test05_FailAndRevive test06_Modes; do play $t; done ;;
live)
  newsim 390 iPhone-16e iPhone-17e iPhone-14; startrecorder
  for t in test01_FirstStart test02_AdsLevels4To20; do play $t; done ;;
bugs)
  newsim 390 iPhone-16e iPhone-17e iPhone-14; startrecorder
  for t in $(grep -oE "func testBug[A-Za-z0-9_]+" app/UITests/ReviewBugs.swift | awk '{print $2}'); do play $t; done ;;
list)
  # Second word and after in mac-part.txt: the tests to run.
  xcodebuild test-without-building -project app/BooSort.xcodeproj -scheme BooSort -configuration Debug -destination "id=$SIMULATOR_ID" \
    -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" CODE_SIGNING_ALLOWED=NO -only-testing:BooSortTests 2>&1 | tee out/run-unit.txt
  [ "${PIPESTATUS[0]}" = 0 ] || FAILED="$FAILED unit"
  newsim 390 iPhone-16e iPhone-17e iPhone-14; startrecorder
  for t in $(awk 'NR==1{$1=""; print}' .github/mac-part.txt); do play $t; done ;;
starts)
  # Cold starts. Map: must open at the current level. First start after a fresh install: must be past the logo after 6 s.
  for dev in "390 iPhone-16e iPhone-17e iPhone-14" "375 iPhone-SE-3rd-generation"; do
    newsim $dev; L=${dev%% *}; mkdir -p "out/starts/$L"; xcrun simctl launch "$UDID" $BUNDLE -preview -shot home >/dev/null; sleep 15
    for i in 01 02 03 04 05 06 07 08 09 10; do for n in 299 300 295 83; do
      xcrun simctl terminate "$UDID" $BUNDLE 2>/dev/null
      xcrun simctl launch "$UDID" $BUNDLE -preview -shot map -finished $n >/dev/null; sleep 4
      xcrun simctl io "$UDID" screenshot --type=jpeg "out/starts/$L/map-$n-$i.jpg" >/dev/null 2>&1
    done; done
    for i in 01; do
      xcrun simctl terminate "$UDID" $BUNDLE 2>/dev/null; xcrun simctl uninstall "$UDID" $BUNDLE; xcrun simctl install "$UDID" "$APP"
      xcrun simctl launch "$UDID" $BUNDLE >/dev/null; sleep 6
      xcrun simctl io "$UDID" screenshot --type=jpeg "out/starts/$L/first-$i.jpg" >/dev/null 2>&1
    done
  done
  printf '06-map|-shot map|7\nstate-map-new-player|-shot map -finished 0|7\nstate-map-end|-shot map -finished 299|7\nstate-map-300-won|-shot map -finished 300|7\n' > out/l.txt; bash $S/shots.sh out/l.txt out/screens/375
  newsim 440 iPhone-17-Pro-Max iPhone-16-Pro-Max; bash $S/shots.sh out/l.txt out/screens/440
  newsim 390 iPhone-16e iPhone-17e iPhone-14; bash $S/shots.sh out/l.txt out/screens/390; rm -f out/l.txt
  startrecorder; play testR02_MenusFilm; play testExtra_ReplayLevel2; play testR02_LessMotion ;;
hang)
  # The start while iOS's notification service does not answer (it is stopped on purpose, in our own simulator only).
  mkdir -p out/hang
  for i in 1 2 3 4; do
    case $((i % 3)) in 0) newsim h$i iPhone-SE-3rd-generation;; 1) newsim h$i iPhone-17-Pro-Max iPhone-16-Pro-Max;; 2) newsim h$i iPhone-16e iPhone-17e iPhone-14;; esac
    for k in normal frozen1 frozen2; do
      xcrun simctl terminate "$UDID" $BUNDLE 2>/dev/null
      if [ $k = frozen1 ]; then
        xcrun simctl spawn "$UDID" launchctl list | grep -i usernotif | tee -a out/hang/services.txt
        for d in $(xcrun simctl spawn "$UDID" launchctl list | awk 'tolower($3) ~ /usernotif/ && $1 ~ /^[0-9]+$/ {print $1}'); do ps -o pid=,command= -p "$d" | tee -a out/hang/services.txt; kill -STOP "$d"; done
      fi
      P=$(xcrun simctl launch "$UDID" $BUNDLE | awk '{print $2}'); sleep 6
      sample "$P" 1 -file out/hang/$i-$k.txt >/dev/null 2>&1
      xcrun simctl io "$UDID" screenshot --type=jpeg out/hang/$i-$k.jpg >/dev/null 2>&1
      echo "$i $k $(uptime | sed 's/.*load/load/')" >> out/hang/load.txt
    done
    for d in $(xcrun simctl spawn "$UDID" launchctl list | awk 'tolower($3) ~ /usernotif/ && $1 ~ /^[0-9]+$/ {print $1}'); do kill -CONT "$d"; done
    xcrun simctl shutdown "$UDID" >/dev/null 2>&1
  done ;;
extra)
  newsim 390 iPhone-16e iPhone-17e iPhone-14; startrecorder; play testExtra_RestartThenAd ;;
tests)
  newsim 375 iPhone-SE-3rd-generation
  xcrun simctl ui "$UDID" content_size accessibility-extra-extra-extra-large
  printf '23-shop|-shot shop|6\n25-settings|-shot settings|6\n23-shop-12500-coins|-shot shop -coins 12500|6\n19-house-12500-coins|-shot house -coins 12500|6\n05-home|-shot home|6\n20-families-12500-coins|-shot families -coins 12500|6\n' > out/l.txt; bash $S/shots.sh out/l.txt out/screens/375-largest-text; rm -f out/l.txt
  printf '02-tutorial-1|-shot level-1|6\n05-home|-shot home|6\n06-map|-shot map|6\n19-house-room|-shot house|6\n12-win|-shot level-24 -panel win|6\n23-shop|-shot shop|6\n24-pass|-shot pass|6\n25-settings|-shot settings|6\nstate-map-300-won|-shot map -finished 300|6\nstate-map-end|-shot map -finished 299|6\nstate-map-new-player|-shot map -finished 0|6\n' > out/l.txt
  xcrun simctl ui "$UDID" content_size large; bash $S/shots.sh out/l.txt out/screens/375
  newsim 440 iPhone-17-Pro-Max iPhone-16-Pro-Max; bash $S/shots.sh out/l.txt out/screens/440
  newsim 390 iPhone-16e iPhone-17e iPhone-14; bash $S/shots.sh out/l.txt out/screens/390; rm -f out/l.txt
  xcodebuild test-without-building -project app/BooSort.xcodeproj -scheme BooSort -configuration Debug -destination "id=$UDID" \
    -derivedDataPath "$DERIVED_DATA" -clonedSourcePackagesDirPath "$PACKAGES_DIR" -parallel-testing-enabled NO CODE_SIGNING_ALLOWED=NO \
    -skip-testing:BooSortUITests/ReviewVideos 2>&1 | tee out/tests.txt
  [ "${PIPESTATUS[0]}" = 0 ] || FAILED="tests"
  # And the review tests named after the part.
  startrecorder; for t in $(awk 'NR==1{$1=""; print}' .github/mac-part.txt); do play $t; done ;;
esac
# Raw recordings are too large for the upload: 720 pixels wide, 30 frames per second, same speed, nothing cut.
sleep 2
for v in out/video/*.mp4; do
  [ -f "$v" ] || continue
  echo "$(basename "$v") source: $(ffprobe -v error -show_entries stream=width,height,avg_frame_rate,nb_frames:format=duration -of csv=p=0 "$v" | tr '\n' ' ')" >> out/video-source.txt
  ffmpeg -nostdin -loglevel error -y -i "$v" -vf "fps=30,scale=720:-2" -c:v libx264 -preset fast -crf 26 -pix_fmt yuv420p -movflags +faststart -an "$v.tmp.mp4" && mv "$v.tmp.mp4" "$v"
done
[ -d $F ] && cp -R $F out/review
if [ -f out/console-full.txt ]; then
  echo "console: $(wc -l < out/console-full.txt) lines, $(du -m out/console-full.txt | cut -f1) MB" | tee -a out/timeline.txt
  grep -aiE "error|fail|warning|fault|crash" out/console-full.txt | cut -c1-400 | head -20000 > out/console-problems.txt; rm -f out/console-full.txt
fi
rm -f out/review/ad-*-1[0-9].png out/review/ad-*-[23][0-9].png
mkdir -p out/crashes; find ~/Library/Logs/DiagnosticReports -iname "*BooSort*" -newer out/BUILD-INFO.txt -exec cp {} out/crashes/ \; 2>/dev/null
ls out/crashes | grep -q . || echo "No BooSort crash report during part $PART." > out/crashes/NONE.txt
du -sm out/* | sort -rn | head -8 | tee -a out/timeline.txt
stamp "end, failed: ${FAILED:-none}"
[ -z "$FAILED" ]
