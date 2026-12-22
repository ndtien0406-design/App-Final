#!/bin/bash
# Usage: tool/shots_quality.sh <outdir> <prefix> <scenario-file>
# Posts each scenario to the in-app harness, screencaps mid-measure, pulls the PNG.
ADB="${ADB:-adb}"; OUT="$1"; PRE="$2"; FILE="$3"; mkdir -p "$OUT"
"$ADB" shell am force-stop com.topic25.xuong_cau_flutter; sleep 1
"$ADB" shell monkey -p com.topic25.xuong_cau_flutter -c android.intent.category.LAUNCHER 1 >/dev/null 2>&1; sleep 12
"$ADB" forward tcp:8765 tcp:8765 >/dev/null
while IFS= read -r line; do
  [ -z "$line" ] && continue
  name="${line%% |*}"
  echo "$line" > /tmp/xc_one.txt
  curl -s -X POST --data-binary @/tmp/xc_one.txt http://127.0.0.1:8765/run >/dev/null
  warm=$(echo "$line" | grep -o 'warm=[0-9]*' | cut -d= -f2); warm=${warm:-5}
  sleep $((warm + 3))
  MSYS_NO_PATHCONV=1 "$ADB" shell screencap -p /sdcard/xcshot.png </dev/null
  MSYS_NO_PATHCONV=1 "$ADB" pull /sdcard/xcshot.png "$OUT/${PRE}-${name}.png" >/dev/null </dev/null
  meas=$(echo "$line" | grep -o 'meas=[0-9]*' | cut -d= -f2); meas=${meas:-8}
  sleep $((meas + 2))
  echo "shot $name"
done < "$FILE"
