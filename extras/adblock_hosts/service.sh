#!/system/bin/sh
MODDIR=${0%/*}
H="$MODDIR/hosts"
T=/system/etc/hosts
[ -f "$H" ] || exit 0
chcon u:object_r:system_file:s0 "$H" 2>/dev/null
umount "$T" 2>/dev/null
mount --bind "$H" "$T" 2>/dev/null
for n in /proc/[0-9]*/ns/mnt; do
  pid=${n#/proc/}; pid=${pid%/ns/mnt}
  [ "$pid" = "1" ] && continue
  nsenter -t "$pid" -m -- umount "$T" 2>/dev/null
  nsenter -t "$pid" -m -- mount --bind "$H" "$T" 2>/dev/null
done
log -t adblock_hosts "hosts applied: $(wc -l < "$H") lines"
