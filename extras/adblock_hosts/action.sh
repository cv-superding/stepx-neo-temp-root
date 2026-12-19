#!/system/bin/sh
MODDIR=${0%/*}
H="$MODDIR/hosts"
T=/system/etc/hosts
echo "AdBlock Hosts: $(wc -l < "$H") lines"
chcon u:object_r:system_file:s0 "$H" 2>/dev/null
umount "$T" 2>/dev/null
if mount --bind "$H" "$T"; then echo "global: OK"; else echo "global: FAIL"; fi
n=0; ok=0
for p in /proc/[0-9]*/ns/mnt; do
  pid=${p#/proc/}; pid=${pid%/ns/mnt}
  [ "$pid" = "1" ] && continue
  n=$((n+1))
  nsenter -t "$pid" -m -- umount "$T" 2>/dev/null
  nsenter -t "$pid" -m -- mount --bind "$H" "$T" 2>/dev/null && ok=$((ok+1))
done
echo "namespaces: $ok/$n bound"
head -3 "$T"
