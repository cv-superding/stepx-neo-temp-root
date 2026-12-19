#!/system/bin/sh
FLAG=/data/adb/adsp_reset_pending
L=/data/local/tmp/adsp-reset.log
[ -f "$FLAG" ] || exit 0
echo "$(date) post-fs-data: flag found" >> "$L" 2>&1
R=/sys/class/remoteproc/remoteproc1
if [ -d "$R" ]; then
  echo stop > "$R/state" 2>/dev/null
  echo "  adsp stop rc=$? state=$(cat "$R/state" 2>/dev/null)" >> "$L" 2>&1
  sleep 1
  echo start > "$R/state" 2>/dev/null
  echo "  adsp start rc=$? state=$(cat "$R/state" 2>/dev/null)" >> "$L" 2>&1
  sleep 1
else
  echo "  no adsp remoteproc" >> "$L" 2>&1
fi
rm -f "$FLAG"
echo "  done" >> "$L" 2>&1
