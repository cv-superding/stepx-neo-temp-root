# StepX Neo 临时 Root 软重启 Bug 交接文档

- 交接时间：2026-12-20 10:50 CST
- 设备：StepX Neo（`PZ261A` / `pandora` / 序列号 `ZYPZ261A01M6AJ000R4`）
- 目标：在**保持 BL 锁、临时 Root、不刷机**的前提下，修好 KernelSU Next 软重启后卡开机动画、音频 HAL 崩溃、无声音的问题。
- 当前状态：设备正常开机、有临时 root、有声音。**Bug 尚未修复**，但已定位到具体失败点，下一步是验证 SELinux 假说并做修复模块。

---

## 1. 设备与系统信息

| 项目 | 值 |
|---|---|
| 型号 / device | PZ261A / pandora（StepX Neo） |
| 序列号 | ZYPZ261A01M6AJ000R4 |
| 系统 | Android 16（API 36） |
| fingerprint | `StepX/pandora/pandora:16/BQ2A.260122.002-BP2A.250705.008/36:user/release-keys` |
| 内核 | `6.12.58-android16-6-g6eb1fd3c6de8-ab36-4k` |
| BL 状态 | **locked**（`verifiedbootstate=green`、`flash.locked=1`、`veritymode=enforcing`） |
| Root 方式 | KernelSU Next v33355，临时加载 LKM（`kernelsu 471040 ... Live`），`su` 上下文 `u:r:ksu:s0` |
| 已装模块 | `adblock_hosts`、`aegis_gfx_unlock` |

注意：BL **没有**解锁。OEM 解锁开关打开只代表允许解锁，实际仍 locked；不要尝试 `fastboot flashing unlock`（会清数据、且用户不接受）。

---

## 2. Windows 11 连接与操作前准备

1. 在电脑安装 Google platform-tools（`adb` / `fastboot`）：
   https://developer.android.com/tools/releases/platform-tools
2. 用支持数据传输的 C2C 线把 StepX 直接接到 Win11。
3. 手机保持亮屏、解锁；开发者选项里的“USB 调试”保持开启。首次接新电脑会弹“允许 USB 调试吗”，勾选“始终允许”并点允许。
4. 若 Windows 设备管理器不识别，安装 StepX/高通 USB 驱动（ADB Interface）。
5. 验证：
   ```
   adb devices -l
   ```
   应出现：
   ```
   ZYPZ261A01M6AJ000R4    device usb:... product:pandora model:PZ261A device:pandora ...
   ```
   - 若显示 `unauthorized`：在手机上点允许。
   - 若显示 `offline` / 无设备：`adb kill-server` 后 `adb start-server`，或重插 USB。

> 之前是用另一台 vivo 手机（PA2553，通过 Shizuku 启动 `/data/local/tmp/adbtool` 里的 adb）当宿主连着 StepX，现在改为 Win11 直连，不再需要 vivo 中转。

---

## 3. 当前设备状态（交接时刻）

- `boot_id = d8a81917-6842-48df-9490-add5a17fd204`，从 09:07 左右冷启动到现在（uptime ≈ 6100 秒）。
- `sys.boot_completed=1`、`init.svc.bootanim=stopped`。
- 临时 root 在：`su -c id` → `uid=0(root) ... context=u:r:ksu:s0`。
- 音频正常：`vendor.qti.hardware.agm.IAGM/default`、`vendor.qti.hardware.pal.IPAL/default` 均已注册；AudioFlinger 有输出写入；通知音测试无 ALSA 报错。
- 已装模块目录：`/data/adb/modules/` 下有 `adblock_hosts`、`aegis_gfx_unlock`。
- 之前调试留下的属性：`persist.vendor.pd_locater_debug=true`（通过 `resetprop` 设置），可改回 `false`。
- 设备端 root 套件：`/data/local/tmp/oneroot/`（`one.sh`、`prepko.sh`、`finish.sh`、`exp`、`profile.json`、`ko-syms-*.txt`、`PARKED` 等）。
- `PARKED` 当前内容是当前 boot_id `d8a81917...`，表示**本次开机已经尝试过一次 exploit**，在当前 boot 内再次运行 `one.sh` 会返回 `RESULT=NEED_REBOOT`。冷重启后会允许新的一次尝试。

---

## 4. 冷启动后重新拿临时 Root（每次重启后必须做）

```
adb shell "cd /data/local/tmp/oneroot && MGR=com.rifsxd.ksunext CVE99491_KSU_KSKUD=/data/adb/ksud_stage timeout 240 sh one.sh"
```

成功标志：
- 输出 `RESULT=OK`、`VERSION=33355`、`UAPI=5`
- `adb shell "su -c id"` 输出 `uid=0(root) ... context=u:r:ksu:s0`
- `adb shell "su -c 'grep -E \"^(kernelsu|dshtestx) \" /proc/modules'"` 能看到 `kernelsu ... Live`

注意事项：
- **每次启动只有一次 exploit 机会**。失败/看到 `RESULT=NEED_REBOOT` 时直接 `adb reboot` 冷重启，不要反复运行。
- 冷重启会掉 root，但数据不会丢；重新跑上面的命令即可。
- 不要用 KernelSU 的“软重启”/`/data/adb/ksud soft-reboot` 来做日常重启；这会触发本 bug。日常重启用 `adb reboot`。
- **不要**用 `CVE99491_AUDIOFIX=1` / `finish.sh` 的 audiofix 路径：它禁用 audio HAL 的 mandatory agm/pal 注册，系统能开但会**完全无声**。

---

## 5. 软重启 Bug 复现步骤

前置：确认当前有 root（`su -c id`）；建议先保存当前状态：

```
adb shell "cat /proc/sys/kernel/random/boot_id; cat /proc/uptime; getprop sys.boot_completed; getprop init.svc.bootanim"
adb shell "su -c id"
```

触发软重启（二选一）：
- `adb shell "su -c /data/adb/ksud soft-reboot"`
- 或在手机上的 KernelSU 管理器里点“软重启”

等 10～20 秒后预期出现故障：
- `boot_id` **不变**、`uptime` 继续增长（不是内核重启）
- root 仍在（`su -c id` 正常）
- `sys.boot_completed=0`、`init.svc.bootanim=running`（卡开机动画）
- `audiohalservice.qti` 反复崩溃/重启；`vendor.qti.hardware.agm.IAGM/default`、`vendor.qti.hardware.pal.IPAL/default` 不在 `service list` 中
- 日志里每秒重复 AGM 失败

抓日志（重要，复现后立刻保存，logcat 缓冲会轮转覆盖）：

```
adb logcat -d -b all > softboot_logcat.txt
adb shell "logcat -d -b all | findstr /I \"servreg gsl_init gsl_spf_ss_state agmservice AHAL_Service_QTI AHAL_StreamAlsa AVC\""
adb shell "su -c dmesg" > softboot_dmesg.txt
```

（Linux/PowerShell 下把 `findstr` 换成 `grep -iE`。）

### 关键错误链（本轮已实测）

```
E COSR   : ar_osal_servreg_get_domainlist:240 servreg_get_domainlist error status(1)servreg status(2)
E gsl    : gsl_spf_ss_state.c:gsl_servreg_setup:195 failed to get num domains with ar_osal state notifier 1
E gsl    : gsl_main.c:gsl_init:1049 gsl_spf_ss_state_init failed 1
E AGM    : graph: graph_init: 380 gsl_init failed error -131
E AGM    : API: agm_init: 101 Session_obj_init failed with -131
I AgmIpc::Service: failed to initialize AGM Service!
I AHAL_Service_QTI: failed to register service: Interface: [name: agmservice path: libagmipcservice.so mandatory: 1], retry count: N
F DEBUG  : Abort message: 'failed to register Interface: [name: agmservice path: libagmipcservice.so mandatory: 1] '
```

每秒还伴随 SELinux 拒绝（见第 7 节）：

```
avc: denied { read } ... name="u:object_r:vendor_pd_locater_dbg_prop:s0" ... scontext=u:r:hal_audio_default:s0 ...
avc: denied { create } for comm="binder:<pid>_2" scontext=u:r:hal_audio_default:s0 tcontext=u:r:hal_audio_default:s0 tclass=socket permissive=0
```

内核 dmesg 中每轮重试出现（1 秒一次）：

```
spf-core-platform soc:spf_core_platform: spf_core_apm_close_all: send_command
qcom-spf_core gprsvc:spf_core:2:3: spf_core_callback: Payload 2001005
qcom-spf_core gprsvc:spf_core:2:3: spf_core_callback: op 1001013 status 0
spf-core-platform soc:spf_core_platform: spf_core_apm_close_all: wait event unblocked
```

解读：
- 软重启后 `audiohalservice.qti` 初始化 AGM 时，调用 `gsl_init` → `gsl_spf_ss_state_init` → `gsl_servreg_setup` → `ar_osal_servreg_get_domainlist("avs/audio")`，QMI 查询返回错误 status 2（`SR_RESULT_ERR_QMI`）。
- 该失败让 AGM 无法注册 `agmservice`（mandatory），audio HAL 崩溃重启；`system_server` 初始化 AudioService 卡住；`boot_completed` 永远不置位，动画卡住；多次 watchdog 后 system_server 被杀重建。
- 为什么 QMI 在软重启后失败，是当前要查的核心问题。

---

## 6. 已经尝试过、确认无效的方案（不要重复）

1. **重启 ADSP**：`echo stop/start` 到 `/sys/class/remoteproc/remoteproc1/state`、等 10 秒、`echo 1 > /sys/kernel/boot_adsp/ssr`、重启 `audioserver`/`audiohalservice.qti` —— 均无效。
2. **重载 `audio_pkt_dlkm`**（先停 audio 服务后 `rmmod` + `insmod`）：`rmmod` 曾报 busy，之后停 ADSP 再 insmod 成功，但音频仍失败。
3. **unbind/rebind `soc:qcom,audio-pkt-core-platform`**：读写绑定节点成功，但无效。
4. **重启 `vendor.pd_mapper`**：`setprop ctl.restart vendor.pd_mapper` 后，QRTR 出现 `64 ... Service registry locator service`，但音频 HAL 仍报 `servreg status 2`。
5. **只重启 zygote 的 stop/start shim**（`/data/adb/ksu/bin/stop|start`）：zygote 自己的 `onrestart` 会连带重启 audioserver / audio HAL，仍然失败；已删除 shim。
6. **`persist.vendor.pd_locater_debug=true`**：无效果（且 HAL 读该属性被 SELinux 拒绝）。
7. **ADSP reset 模块**（`adsp-reset-softreboot`）：之前误以为修好，实际只恢复启动、无声；已从手机和仓库删除。
8. **`audiofix` 方案**：绕过 mandatory agm/pal 注册能开机，但无声；不要用。
9. **只用 ADSP running 状态判断修复**：不可靠；ADSP 一直在运行，不代表音频能用。

说明：之前查到的 GitHub PR `Kinue72/OnigiriDeX#18`（audio_pkt 驱动 probe/teardown 竞态，AGM gsl_init -131）和本机现象有相似报错，但本机直接报错在 `servreg_get_domainlist` QMI 查询；暂不认为是同一根因，先按本机日志走。

---

## 7. 最重要的新线索（优先验证）

### 7.1 SELinux 假说（最可能，先测）

故障时每次重试都出现：
```
avc: denied { create } for comm="binder:<pid>_2" scontext=u:r:hal_audio_default:s0 tcontext=u:r:hal_audio_default:s0 tclass=socket permissive=0
```
QMI 客户端初始化需要创建 socket；若被 SELinux 拒绝，`qmi_client_notifier_init` 立即失败 → `servreg_get_domainlist` 返回 `SR_RESULT_ERR_QMI=2`，与日志时间吻合（每秒重试、秒级返回，不是 5 秒超时）。

在**故障态**（先复现软重启并停在卡 logo 状态）执行：

```sh
adb shell "su -c setenforce 0"
adb shell "su -c getenforce"
adb shell "su -c killall audiohalservice.qti"
sleep 4
adb shell "service list | grep -iE 'agm|pal'"
adb shell "logcat -d | grep -iE 'servreg|gsl_init|failed to register|AgmIpc' | tail -20"
```

如果 permissive 后 AGM/PAL 能注册、音频恢复：
- 尝试只加一条规则（KernelSU 自带 sepolicy 在线 patch）：
  ```
  adb shell "su -c '/data/adb/ksud sepolicy check \"allow hal_audio_default socket:create;\"'"
  adb shell "su -c '/data/adb/ksud sepolicy patch \"allow hal_audio_default socket:create;\"'"
  ```
  （`ksud sepolicy` 还有 `apply <file>` 可加载规则文件；已在 KernelSU-Next 33355 的 CLI 列表中确认存在 `patch / apply / check` 子命令。）
- 如果还需别的权限，按 logcat 里实际 AVC 拒绝逐条加。
- 验证后恢复 `adb shell "su -c setenforce 1"`。

### 7.2 自动恢复现象（必须查清触发条件）

本轮实测过程：
- 10:06:43 执行 `ksud soft-reboot`；
- 10:06～10:22 音频 HAL 每秒失败崩溃；
- 10:22:44 `Watchdog` 杀死 system_server（`*** WATCHDOG KILLING SYSTEM PROCESS: Blocked in handler on main thread (main) for 69s`），新 zygote(27011)/system_server(27088) 于 10:22:45 启动；
- 10:23:30 仍有 HAL 崩溃（pid 29411）；10:23:36 左右新 audio HAL(30416) 启动后**成功**；10:23:39 `StepOSAudioService: init`、`sf_stop_bootanim`、`BOOT_COMPLETED` 正常；之后 AGM/PAL 一直正常，root 保留，`boot_id` 未变。
- 也就是说：**故障态不是永久的，在 framework 被 watchdog 重启后，音频有时能自己恢复**；同时本轮 10:20 曾重启过 `vendor.pd_mapper`，可能与恢复有关。
- 需要一次受控复现，全程在 PC 上抓 `logcat -b all` 和 `dmesg`，确认恢复的精确触发点（是 watchdog 后的新 zygote？是 pd-mapper？是 QMI 连接重建？还是某个超时？）。

复现期间建议后台抓取：
```
adb logcat -b all -v time > softboot_live.log
```
（PowerShell 可用 `Start-Process` 或重定向；保持运行直到恢复或至少 30 分钟。）

### 7.3 其他可查项

- 重启 `vendor.pd_mapper` 后再重启 audio HAL；或同时重启 `vendor.qti.snapdragonServices`、`qmipriod`（谨慎：可能影响通信/传感器）。
- 故障时看 `qrtr-lookup`（`Service registry locator service` 64 是否在、node/port 是否变化）。
- 故障时 `logcat` 搜索 `qdsp`、`qmi`、`pd-mapper`、`locater`。
- 若 SELinux 假说不成立，尝试用 `strace` 跟 audio HAL 的 QMI 调用（设备上不一定有 strace；可试 `/system/bin/strace` 或 `toybox strace`，没有就需要其他手段）。

---

## 8. 建议的后续流程

1. **Win11 连接并确认状态**：`adb devices -l`、`su -c id`、音频正常（当前应正常）。
2. **备份**：保存当前 `boot_id`、`dmesg`、`logcat -b all`、`/data/adb/modules` 列表。
3. **复现软重启**（按第 5 节），全程开后台日志抓取，立即做第 7.1 的 `setenforce 0` 测试。
4. **根据结果**：
   - 若 permissive 修复 → 用 `ksud sepolicy patch` 加最小 SELinux 规则，做成 KernelSU 模块（或 `emulated-soft-reboot` 阶段脚本）自动应用；然后连续软重启验证。
   - 若不是 SELinux → 用抓到的完整日志定位 `servreg_get_domainlist` 的 QMI 失败点，与第 7.2 的恢复机制对照，继续找可在用户态/模块层做的修复。
5. **验证标准**（连续至少 2 次，建议 3 次）：
   - `ksud soft-reboot` 后 `sys.boot_completed=1`（合理时间，如 <60 秒）、`init.svc.bootanim=stopped`；
   - root 保留（`su -c id` uid=0）；
   - AGM/PAL 已注册；播放测试音无 `AHAL_StreamAlsa: Error writing into ALSA`；AudioFlinger 有写入；
   - 不出现 system_server watchdog 重启、不卡开机画面。
6. 验证通过后更新仓库 README §6.3、`docs/TECHNICAL-NOTES.md`，并上传修复模块/GitHub。

作为兜底：任何卡死状态都可以 `adb reboot` 冷重启恢复（声音会恢复，root 需重跑 one.sh）。

---

## 9. 重要提醒与风险

- **不要解锁 BL / 不要刷机**：保持临时 root 路线。
- **不要用 `audiofix`、不要装 ADSP reset 模块**。
- 软重启后卡住时不要一直按电源键；用 `adb reboot` 或等 watchdog 触发（约 16 分钟），避免测试中误以为彻底坏掉。
- 设备长时间实验注意电量，保持 USB 连接；之前宿主 vivo 手机因反向给 StepX 充电而耗尽电量，导致 adb 断开。
- 复现时 logcat 会产生大量 tombstone/crash 输出，注意及时保存日志，缓冲会轮转。
- Windows 上命令注意引号：cmd 中可用双引号，PowerShell 中 `adb shell` 后接命令建议用单引号包裹整个远程字符串（如 `adb shell 'su -c id'`）。
- 不要修改系统分区 / vendor；临时 root 改动都在 `/data/local/tmp` 与 `/data/adb`。

---

## 10. 文件、仓库和日志位置

- 本地仓库（DSH 内）：`/root/workspace/stepx-neo-temp-root`
- GitHub：https://github.com/cv-superding/stepx-neo-temp-root
  - 最新 commit：`4afd2d2`（说明软重启问题仅限 StepX QTI 音频，vivo/MTK 临时 root 软重启正常）；本地工作区在 `b8b5b7b` 附近，远端以 GitHub API 更新为准。
  - README §6.3 目前写着软重启会卡 logo/无声、只建议冷重启；修复后需按实际更新。
- 设备端套件：`/data/local/tmp/oneroot/`
- 本轮抓取的日志：`/tmp/stepx_log.txt`（145,797 行，约 21 MB，含 10:21～10:44 的故障/恢复窗口）
- 本交接文档：`/root/workspace/stepx-softreboot-handoff.md`，并复制到 `/sdcard/Download/DSH-Go/stepx-softreboot-handoff.md`

---

## 11. 一句话总结

本机软重启失败的直接原因是音频 HAL 初始化 AGM 时 `ar_osal_servreg_get_domainlist("avs/audio")` QMI 查询失败（status 2）→ `gsl_spf_ss_state_init` 失败 → `gsl_init -131` → AGM 注册失败 → 音频卡死/卡开机动画；每次失败伴随 `hal_audio_default` 创建 socket 的 SELinux 拒绝。**下一步先测 `setenforce 0`（或 `ksud sepolicy patch`），这是当前最有希望且成本最低的修复路径。**

---

## 12. 已修复（2026-12-20 11:11 CST，实测通过）

**根因**：SELinux Enforcing 下 `hal_audio_default` 缺少两条 allow，QMI 客户端建 `socket` 被拒 → `qmi_client_notifier_init` 失败 → `ar_osal_servreg_get_domainlist` 立即返回 `SR_RESULT_ERR_QMI=2` → `gsl_init -131` → AGM mandatory 注册失败 → audiohalservice 崩溃循环 → boot_completed 永不置位。

缺失规则（AVC）：
```
denied { create getattr } scontext=u:r:hal_audio_default:s0 tcontext=u:r:hal_audio_default:s0 tclass=socket
denied { read getattr } name="u:object_r:vendor_pd_locater_dbg_prop:s0" scontext=u:r:hal_audio_default:s0 tclass=file
```

**注意**：`persist.vendor.pd_locater_debug` 不是根因；删除该属性后 Enforcing 软重启仍失败，socket 规则才是关键。该属性已从 persistent storage 删除（原先 `true` 为调试遗留）。

**ksud sepolicy 正确用法**（用法错误时 `patch/apply 文件` 也返回 0 但静默不生效）：
```sh
/data/adb/ksu/bin/ksud sepolicy check 'allow { hal_audio_default } { hal_audio_default } socket *;'
/data/adb/ksu/bin/ksud sepolicy patch 'allow { hal_audio_default } { hal_audio_default } socket *;'
/data/adb/ksu/bin/ksud sepolicy patch 'allow { hal_audio_default } { vendor_pd_locater_dbg_prop } file { read getattr open map };'
```
必须用花括号集合语法，不能写 `hal_audio_default self:socket`。

**持久化**：
- `/data/local/tmp/oneroot/finish.sh` 在 `if loaded` 段新增两条 sepolicy patch（备份 `finish.sh.bak_pre_sepolicy`，本仓库 `fix/finish.sh`）。
- 新模块 `/data/adb/modules/audio_softboot_fix/`（`module.prop`、`sepolicy.rule`、`action.sh`），提权后可点模块 Action 手动重打。
- 备份/副本在 workspace `fix/` 目录。

**验证结果**（本轮实测，`getenforce=Enforcing`）：
- `ksud soft-reboot` 后 6 秒内 `sys.boot_completed=1`、`init.svc.bootanim=stopped`。
- `vendor.qti.hardware.agm.IAGM/default`、`vendor.qti.hardware.pal.IPAL/default` 均已注册；audiohalservice.qti 存活；AudioFlinger `AudioOut_D` 输出线程存在。
- 软重启不换内核，SELinux 内存策略保留，规则只需每次冷启动提权后打一次。

**冷启动后的流程**：每次冷启动 → 跑 `one.sh` 提权（自动调 `finish.sh`，自动打两条规则）→ 之后软重启安全。

