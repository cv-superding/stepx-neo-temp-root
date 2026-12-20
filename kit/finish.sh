#!/system/bin/sh
# finish.sh —— 提权成功后的收尾（exp 以 root 身份执行）
# 顺序照抄闸门工具：permissive 窗口内先装 ksud，再装载模块，最后补阶段。
# 只写 /data/local/tmp/oneroot 与 /data/adb，不碰任何分区。

D=/data/local/tmp/oneroot
# 日志写到 /sdcard：即使内核崩了，已写内容也能留下来
L=/sdcard/Download/DSH-Go/finish.log
mkdir -p /sdcard/Download/DSH-Go 2>/dev/null
touch "$L" 2>/dev/null || L=/data/local/tmp/oneroot/finish.log
MGR=$(cat "$D/mgr" 2>/dev/null)
[ -n "$MGR" ] || MGR=com.rifsxd.ksunext
B=$(cat /proc/sys/kernel/random/boot_id 2>/dev/null)

log() { echo "$*" >> "$L" 2>&1; sync 2>/dev/null; }
: > "$L" 2>/dev/null; sync 2>/dev/null
log "=== finish $(date) boot=$B mgr=$MGR uid=$(id -u 2>/dev/null) ==="
log "enforce=$(cat /sys/fs/selinux/enforce 2>/dev/null) kptr=$(cat /proc/sys/kernel/kptr_restrict 2>/dev/null)"

loaded() { grep -qE '^(kernelsu|dshtestx) ' /proc/modules 2>/dev/null; }

# ---- 软重启修复：把 agmservice/palservice 改成非强制并 bind 覆盖，避免热重启卡死音频 HAL ----
# 本机 QTI 音频 HAL 在任何用户态/软重启时会 agm 注册失败(-114)崩溃循环 -> system_server 卡 AudioService。
# 改了这份 vendor 配置后，框架重启不再卡死（音频降级但系统能起）。会话内有效，不写分区。
audiofix() {
  VAI=/vendor/etc/audio/vendor_audio_interfaces.xml
  O=/data/local/tmp/vai_orig.xml
  P=/data/local/tmp/vai_patched.xml
  [ -f "$VAI" ] || { log "[audiofix] no vendor config, skip"; return; }
  if grep -q "vai_patched.xml $VAI" /proc/1/mountinfo 2>/dev/null; then log "[audiofix] already bound"; return; fi
  setenforce 0 2>/dev/null
  # 第一次运行时保存原始配置；之后都从原始文件生成，避免把 bind 后的文件当源文件而截断
  [ -s "$O" ] || cp -f "$VAI" "$O" 2>/dev/null
  awk '/<library/{name=$0}{ln=$0; if(name~/agmservice/||name~/palservice/) gsub(/mandatory="true"/,"mandatory=\"false\"",ln); print ln}' "$O" > "$P.tmp" 2>/dev/null
  if [ -s "$P.tmp" ]; then
    mv -f "$P.tmp" "$P" 2>/dev/null
    chcon u:object_r:vendor_configs_file:s0 "$P" 2>/dev/null
    umount "$VAI" 2>/dev/null
    if mount --bind "$P" "$VAI" 2>/dev/null; then log "[audiofix] soft-reboot HAL patch bound"; else log "[audiofix] bind FAILED"; fi
  else
    rm -f "$P.tmp" 2>/dev/null
    log "[audiofix] patch gen failed"
  fi
  setenforce 1 2>/dev/null
}

KS=$D/ksud_mgr
[ -x "$KS" ] || KS=$D/ksud
[ -x "$KS" ] || KS=/data/adb/ksud
if [ ! -x "$KS" ]; then
  log "[!] 没有可用的 ksud"
  [ "${CVE99491_AUDIOFIX:-0}" = 1 ] && audiofix
  exit 0
fi
KO=$D/kernelsu_mgr.ko
[ -s "$KO" ] || KO=$D/kernelsu.ko

if ! loaded; then
  # 1) 先装 ksud（必须在模块恢复 enforcing 之前）
  log "--- ksud install（装载之前） ---"
  "$KS" install >> "$L" 2>&1
  log "install rc=$?"
  if [ ! -x /data/adb/ksud ]; then
    cp -f "$KS" /data/adb/ksud 2>>"$L" && chmod 755 /data/adb/ksud 2>/dev/null \
      && log "已直接复制 ksud -> /data/adb/ksud"
  fi
  ln -sf /data/adb/ksud /data/adb/ksu/bin/su 2>/dev/null
  ln -sf /data/adb/ksud /data/adb/ksu/bin/ksud 2>/dev/null

  # 2) 装载管理器自带模块（带 allow_shell=1）
  log "--- insmod $KO ---"
  case "$(head -1 /proc/kallsyms 2>/dev/null | cut -c1-16)" in
    0000000000000000*) echo 0 > /proc/sys/kernel/kptr_restrict 2>/dev/null ;;
  esac
  "$KS" insmod "$KO" allow_shell=1 >> "$L" 2>&1
  log "insmod rc=$?"
  if ! loaded; then
    log "--- 退回 late-load ---"
    "$KS" late-load --allow-shell --kmi android16-6.12 --package-name "$MGR" >> "$L" 2>&1
    log "late-load rc=$?"
  fi
  # 3) 再补一次 install（模块可能已恢复 enforcing，失败也继续）
  "$KS" install >> "$L" 2>&1
fi

if loaded; then
  # caps 路线下 stage 的 shell 丢了 caps，bin 资产可能没解包全；以 root 补一次
  log "--- ksud install（root 补） ---"
  "$KS" install >> "$L" 2>&1
  log "root install rc=$?"
  for d in kernelsu dshtestx; do
    [ -w "/sys/module/$d/parameters/allow_shell" ] && echo 1 > "/sys/module/$d/parameters/allow_shell" 2>/dev/null
  done
  # 软重启卡死/无声修复：hal_audio_default 需允许 QMI socket 与 pd_locater 调试属性读取
  # 规则只存在于内核 SELinux 内存策略里，冷启动后由本脚本在提权完成时重新打上
  KP=/data/adb/ksu/bin/ksud
  [ -x "$KP" ] || KP=/data/adb/ksud
  [ -x "$KP" ] || KP=$KS
  log "--- audio sepolicy patch ($KP) ---"
  "$KP" sepolicy patch 'allow { hal_audio_default } { hal_audio_default } socket *;' >> "$L" 2>&1
  log "sepolicy socket rc=$?"
  "$KP" sepolicy patch 'allow { hal_audio_default } { vendor_pd_locater_dbg_prop } file { read getattr open map };' >> "$L" 2>&1
  log "sepolicy prop rc=$?"
  # 模块阶段（post-fs-data / services / boot-completed）不在本工具里跑：
  # Zygisk / 其它模块的装载由用户自己进管理器（软重启或重启）完成。
  log "stages skipped（模块与 Zygisk 交给管理器）"
  log "[+] loaded"
else
  log "[-] still not loaded"
fi

# 旧版 audiofix 会让音频降级（无声音/无麦克风）。默认关闭；
# 只有在没有安装 adsp-reset-softreboot 模块、且软重启确实卡死时才设
# CVE99491_AUDIOFIX=1 作为兜底。
[ "${CVE99491_AUDIOFIX:-0}" = 1 ] && audiofix

log "=== end ==="
