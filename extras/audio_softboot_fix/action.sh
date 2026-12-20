#!/system/bin/sh
# Re-apply the two SELinux allow rules needed for soft-reboot audio on StepX Neo.
# KernelSU Next 33355 requires the brace-set syntax: allow { src } { tgt } class perm;
# Wrong syntax (e.g. "hal_audio_default self:socket") or apply/patch with a file path returns 0 but is a silent no-op.
K=/data/adb/ksu/bin/ksud
[ -x "$K" ] || K=/data/adb/ksud
[ -x "$K" ] || { echo "ksud not found"; exit 1; }
"$K" sepolicy patch 'allow { hal_audio_default } { hal_audio_default } socket *;' || exit 1
"$K" sepolicy patch 'allow { hal_audio_default } { vendor_pd_locater_dbg_prop } file { read getattr open map };' || exit 1
echo "audio_softboot_fix: sepolicy rules applied"
