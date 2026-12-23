#!/bin/bash
# Records the simulator while /tmp/boosort-review/record exists (its text is the file name).
F=/tmp/boosort-review; mkdir -p $F out/video; rm -f $F/record $F/recording
while true; do
  if [ -f $F/record ]; then
    N=$(cat $F/record); rm -f $F/rec.log
    xcrun simctl io "$UDID" recordVideo --codec=h264 --force "out/video/$N.mp4" 2> $F/rec.log & P=$!
    for i in $(seq 1 100); do grep -q "Recording started" $F/rec.log 2>/dev/null && break; sleep 0.1; done
    touch $F/recording
    while [ -f $F/record ]; do sleep 0.2; done
    kill -INT $P; wait $P; rm -f $F/recording
  fi
  sleep 0.1
done
