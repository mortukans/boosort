#!/bin/bash
# shots.sh <list> <out folder>. List line: file name | launch arguments | seconds to wait
mkdir -p "$2"
xcrun simctl launch "$UDID" lv.boosort.app -preview -shot home >/dev/null; sleep 20
while IFS='|' read -r name args wait <&3; do
  [ -z "$name" ] && continue
  xcrun simctl terminate "$UDID" lv.boosort.app 2>/dev/null
  rm -rf /tmp/boosort-shots
  if [ "$args" = "LIVE" ]; then xcrun simctl launch "$UDID" lv.boosort.app >/dev/null
  else xcrun simctl launch "$UDID" lv.boosort.app -preview -review /tmp/boosort-shots $args >/dev/null; fi
  sleep "${wait:-10}"
  case "$args" in *level-*|*endless-play*|*play*) for i in $(seq 1 40); do [ -f /tmp/boosort-shots/board.json ] && break; sleep 0.5; done; sleep 3;; esac
  xcrun simctl io "$UDID" screenshot "$2/$name.png" >/dev/null 2>&1
  # Nearly empty picture: the simulator was not ready. Wait and take it again (written in the log).
  if [ "$(stat -f%z "$2/$name.png")" -lt 200000 ]; then
    sleep 15; xcrun simctl io "$UDID" screenshot "$2/$name.png" >/dev/null 2>&1; echo "retaken: $name"
  fi
  echo "$name $(stat -f%z "$2/$name.png") $args"
done 3< "$1"
