#!/system/bin/sh
# Runs on KernelSU module stage (e.g. manager-triggered soft-reboot) before audio HAL restarts.
# 1) Undo the legacy finish.sh audiofix bind (agmservice/palservice mandatory=false degrades audio).
# 2) Re-apply the two SELinux allow rules (sepolicy.rule is loaded by ksud; this is a safety net).
umount /vendor/etc/audio/vendor_audio_interfaces.xml 2>/dev/null
K=/data/adb/ksud
[ -x /data/adb/ksu/bin/ksud ] && K=/data/adb/ksu/bin/ksud
[ -x "$K" ] && "$K" sepolicy patch 'allow { hal_audio_default } { hal_audio_default } socket *;' >/dev/null 2>&1
[ -x "$K" ] && "$K" sepolicy patch 'allow { hal_audio_default } { vendor_pd_locater_dbg_prop } file { read getattr open map };' >/dev/null 2>&1
