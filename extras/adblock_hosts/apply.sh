#!/system/bin/sh
H=/data/adb/modules/adblock_hosts/hosts
T=/system/etc/hosts
n=0; ok=0; fail=0
for p in /proc/[0-9]*/ns/mnt; do
  pid=${p#/proc/}; pid=${pid%/ns/mnt}
  [ "$pid" = "1" ] && continue
  n=$((n+1))
  if nsenter -t "$pid" -m -- mount --bind "$H" "$T" 2>/dev/null; then
    ok=$((ok+1))
  else
    fail=$((fail+1))
  fi
done
echo "ok=$ok fail=$fail total=$n"
