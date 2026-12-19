#!/system/bin/sh
# Runs before KernelSU soft reboot stops services.
# Mark a pending reset; post-fs-data.sh runs after stop and before start.
echo "$(date) soft-reboot stage: mark pending" >> /data/local/tmp/adsp-reset.log 2>&1
touch /data/adb/adsp_reset_pending 2>/dev/null
sync
