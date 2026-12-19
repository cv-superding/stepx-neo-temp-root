#!/system/bin/sh
T=/system/etc/hosts
umount "$T" 2>/dev/null
for p in /proc/[0-9]*/ns/mnt; do
  pid=${p#/proc/}; pid=${pid%/ns/mnt}
  [ "$pid" = "1" ] && continue
  nsenter -t "$pid" -m -- umount "$T" 2>/dev/null
done
