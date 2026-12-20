# 技术笔记（StepX Neo / ab36-4k）

本文记录本次实测中确认的技术细节，供排查参考。

## 1. 设备与版本

| 项 | 值 |
|---|---|
| 型号 / 代号 | PZ261A / pandora |
| 内核 | `6.12.58-android16-6-g6eb1fd3c6de8-ab36-4k` |
| 内核 KMI | `android16-6.12` |
| Build | `BQ2A.260122.002-BP2A.250705.008` |
| KernelSU-Next | v3.4.2，ksud version `33355`，uapi `5` |
| 管理器包名 | `com.rifsxd.ksunext` |
| 管理器 APK 内 ksud | `lib/arm64-v8a/libksud.so`（7,059,584 字节） |
| 管理器内嵌模块 | `aarch64_android16-6.12_kernelsu.ko`（500,656 字节，SHA256 `67c5d9e9…`，与 KernelSU-Next v3.4.2 release 资产一致） |

## 2. 一次成功点火的完整流程

`one.sh` 的步骤：

1. 检查 `uname -r` 与 `profile.json` 的 `release` 一致。
2. 检查 `/proc/modules` 是否已有 `kernelsu`；有则直接收尾。
3. 检查 `PARKED` 是否包含当前 boot_id；包含则输出 `RESULT=NEED_REBOOT`。
4. 清理旧 cache，调用 `prepko.sh`：
   - 用 `pm path` 找到 KernelSU-Next APK；
   - 解出 `lib/arm64-v8a/libksud.so` → `$D/ksud`、`$D/ksud_mgr`；
   - `ksud debug extract-binary android16-6.12_kernelsu.ko $D/kernelsu_mgr.ko` 解出模块；
   - 用 `sed` 基于 `profile.json` 生成 `profile.com.rifsxd.ksunext.json`（替换 manager / lib 路径 / ksud 名）。
5. 调 `exp`：

```
exp --mode=real_cred --profile profile.com.rifsxd.ksunext.json \
    --workdir /data/local/tmp/oneroot --spread 4096 300 --cpu 0 \
    --ksu --syms ko-syms-kernelsu.txt --ksu-manager com.rifsxd.ksunext
```

6. `exp` 内部（`ksu_boot.c`）：
   - 从管理器 APK 解出 ksud 和 ko 到 `$workdir/cache`；
   - 漏洞利用取得 uid=0 + caps + permissive；
   - 修补 ko、`finit_module` 加载；
   - 执行 `ksu_install_userspace()`：

```
cp <work>/libksud.so <ksu_ksud_path>
chmod 755 <ksu_ksud_path>
<ksu_ksud_path> install
ln -sf <ksu_ksud_path> <ksu_ksu_bin_dir>/su
ln -sf <ksu_ksud_path> <ksu_ksu_bin_dir>/ksud
<ksu_ksud_path> feature set su_compat 1
<ksu_ksud_path> feature set shell_su_adb_only 0
```

7. `one.sh` 检测到 `kernelsu` 已加载后，用 `su -c "sh finish.sh"` 收尾，并检查 `su -c id`。

### 成功日志片段

```
[ksu] stage: cp '/data/local/tmp/oneroot/libksud.so' '/data/adb/ksud_stage'
[ksu] stage: mkdir -p '/data/adb/ksu/bin' '/data/adb/modules'
[ksu] stage: chmod 755 '/data/adb/ksud_stage'
[ksu] stage: '/data/adb/ksud_stage' install
[ksu] stage: ln -sf '/data/adb/ksud_stage' '/data/adb/ksu/bin'/su
[ksu] stage: ln -sf '/data/adb/ksud_stage' '/data/adb/ksu/bin'/ksud
[ksu] stage: '/data/adb/ksud_stage' feature set su_compat 1
[ksu] stage: '/data/adb/ksud_stage' feature set shell_su_adb_only 0
[ksu] module live, userspace failures=0 enforce=1
[+] ksu ready
RESULT=OK
VERSION=33355
UAPI=5
```

## 3. ksud 自删 bug 详解

KernelSU-Next `userspace/ksud/src/utils.rs`：

```rust
pub fn install(libadbroot: Option<PathBuf>) -> Result<()> {
    ensure_dir_exists(defs::ADB_DIR)?;
    let _ = std::fs::remove_file(defs::DAEMON_PATH);      // 删除 /data/adb/ksud
    std::fs::copy(
        std::env::current_exe()...,                       // 如果自己就是 /data/adb/ksud
        defs::DAEMON_PATH,                                 // → 源已不存在
    )?;
    ...
}
```

`defs::DAEMON_PATH = "/data/adb/ksud"`。当 `exp` 先把 ksud 复制到 `/data/adb/ksud` 再执行它时，
`current_exe()` 等于被删除的目标，`copy` 报 `ENOENT`。

**绕过**：让 `exp` 的 `ksu_ksud_path` 指向别的路径（本仓库用 `/data/adb/ksud_stage`），
由 `install` 自己把 `/data/adb/ksud_stage` 复制到 `/data/adb/ksud`。
`profile_paths_validate()` 只要求该路径在 `/data/adb/` 下，因此合法。

之后 `/data/adb/ksu/bin/su` 和 `/data/adb/ksu/bin/ksud` 都软链到 `/data/adb/ksud_stage`（同一个二进制），功能一致。
`/data/adb/ksud` 也已存在，`su` 的 su_compat 走 `/system/bin/su` → 内核 hook 重定向到 `/data/adb/ksud`。

## 4. 音频 HAL 软重启卡死（历史方案，已被 SELinux 修复取代）

早期误判为 AGM/ADSP 状态未复位，`finish.sh` 曾提供 `audiofix()`：把 `/vendor/etc/audio/vendor_audio_interfaces.xml` 里 `agmservice` / `palservice` 的 `mandatory="true"` 改成 `false` 并 bind 覆盖，让系统能起，但**音频降级/无声**。该函数现默认关闭，不要用。

真正根因与修复见 §8（SELinux 缺失 allow 规则，已在 `finish.sh` 自动打补丁）。

已卡死时的恢复：先补打两条 `ksud sepolicy patch` 再 `killall audiohalservice.qti`；无效则 `adb reboot` 冷重启（长按电源键 10 秒强制断电也可）。

## 5. 符号表与 profile

- `profile.json`：105 个键，包含关键内核符号地址（`sym_uhid_worker`、`sym_ihe_default`、`sym_inject_event`、`sym_selinux_state`、`sym_init_cred`、`sym_per_cpu_offset`、`sym_runqueues`、`sym_input_dev_list` 等）、`cred_site_low21`、cred 结构大小等。
- `ko-syms-kernelsu.txt`：271 个符号，`# format: 1`，供 `exp` 修补 `kernelsu.ko` 的重定位使用。
- 两者均来自上游 `guoshibu/StepX-Neo-CVE-2026-99491` 的 `adapt-data/stepx-adapt.json` 中 ab36 条目，与真机实测成功使用的版本逐字节一致。

## 6. 已知限制

- 只适配 ab36-4k。其它内核版本需要重新生成 profile 和符号表。
- 每次开机只有一次点火机会（PARKED）。
- 冷重启后 root 消失，需重新点火。
- 没有验证过 Android 16 以外的系统版本。

## 7. 踩坑记录（2026-12-19 复测）

### 7.1 StepOS AOD 频率控制器导致 `system_server` 崩溃循环

冷重启后（或息屏进入 AOD 时）可能出现界面每约 15 秒重启一次，日志特征：

```
FATAL EXCEPTION IN SYSTEM PROCESS: StepOSAodFreq
java.lang.UnsupportedOperationException
    at android.os.BinderProxy.transactNative(Native Method)
    at android.os.BinderProxy.transact(BinderProxy.java:601)
    at com.android.server.display.StepOSAodFreqController.applySfRenderRate(StepOSAodFreqController.java:392)
```

此时设备没有发生内核重启（`boot_id`、`uptime` 不变），是 framework（zygote/system_server）反复重启。
规避方法（充电时保持屏幕常亮 + 关闭 AOD）：

```bash
adb shell "settings put global stay_on_while_plugged_in 3"
adb shell "settings put system screen_off_timeout 2147483647"
adb shell "settings put secure doze_always_on 0"
adb shell "settings put system aod_display_mode 0"
adb shell "input keyevent KEYCODE_WAKEUP"
```

上述设置会持久化到设置数据库；进入桌面并保持屏幕唤醒后，进程 PID 稳定，不再重启。
待官方修复 StepOS AOD 逻辑后可以在设置里重新打开息屏显示。

### 7.2 `finish.sh` 的 `audiofix` 不能重复执行旧版

旧版 `audiofix` 用 `mount | grep "$P on $VAI"` 判断是否已绑定，但 bind 后的 mount 行并不长这样；
第二次执行时源码 `$VAI` 已经通过 bind 指向 `$P`，awk 又重定向到 `$P` → 源文件被截断为 0 字节，
`/vendor/etc/audio/vendor_audio_interfaces.xml` 也随之变空。
修复后的 `finish.sh`：

1. 用 `/proc/1/mountinfo` 判断是否已绑定；
2. 首次执行时把原始文件备份到 `/data/local/tmp/vai_orig.xml`；
3. 始终从 `vai_orig.xml` 生成新补丁到临时文件，再 `mv` 替换 `vai_patched.xml`，并重新 bind。

如已被旧版破坏：先 `su -c "umount /vendor/etc/audio/vendor_audio_interfaces.xml"` 恢复原始文件，
再执行新版 `finish.sh`。

## 8. 软重启无声/卡 logo：根因与修复（2026-12-20 已解决）

### 8.1 现象

未打规则时在 KernelSU Next 点「软重启」（`ksud soft-reboot`）：`boot_id` 不变、`uptime` 继续增长、root 仍在，但 `sys.boot_completed=0`、`init.svc.bootanim=running`，卡开机 logo；`audiohalservice.qti` 反复崩溃；`agm`/`pal` 服务不注册。

### 8.2 根因（SELinux，不是 ADSP/AGM 状态）

Enforcing 下每次 HAL 初始化 QMI 都出现两条拒绝：

```
avc: denied { create getattr } for comm="binder:<pid>_2" scontext=u:r:hal_audio_default:s0 tcontext=u:r:hal_audio_default:s0 tclass=socket permissive=0
avc: denied { read getattr } for name="u:object_r:vendor_pd_locater_dbg_prop:s0" scontext=u:r:hal_audio_default:s0 tcontext=u:object_r:vendor_pd_locater_dbg_prop:s0 tclass=file permissive=0
```

QMI 客户端建 socket 被拒 → `ar_osal_servreg_get_domainlist("avs/audio")` 立即返回 `SR_RESULT_ERR_QMI=2`（`servreg status(2)`）→ `gsl_init` 失败（-131）→ `agmservice` mandatory 注册失败 → HAL abort → system_server 卡 `AudioService` → `boot_completed` 永不置位。

验证：同样软重启在 `setenforce 0` 下 6 秒内正常起，`agm`/`pal` 注册成功，音频正常；AVC 显示上述两条 `permissive=1`。`persist.vendor.pd_locater_debug=true` 是调试遗留，不是根因（删除后 Enforcing 下仍失败）。

### 8.3 修复

在提权完成后用 `ksud sepolicy patch` 打两条规则（**必须花括号集合语法**）：

```sh
/data/adb/ksu/bin/ksud sepolicy patch 'allow { hal_audio_default } { hal_audio_default } socket *;'
/data/adb/ksu/bin/ksud sepolicy patch 'allow { hal_audio_default } { vendor_pd_locater_dbg_prop } file { read getattr open map };'
```

注意：写成 `allow hal_audio_default self:socket create;` 或 `ksud sepolicy patch /path/file` 会返回 0 但**静默不生效**（`sepolicy check` 才会报 `Failed to parse policy statement`）。

`kit/finish.sh` 的 `if loaded` 段已自动执行这两条 patch；`extras/audio_softboot_fix` 模块（v1.1：`sepolicy.rule` + `post-fs-data.sh` + `action.sh`）用于纯手机 OneRoot 路线：OneRoot APK 每次会用自己的旧版 assets 覆写 `/data/local/tmp/oneroot/finish.sh`，所以 App 路线不能依赖 `finish.sh`，而是在管理器触发软重启时由 KernelSU 的 post-fs-data 阶段加载模块 `sepolicy.rule` 并执行 `post-fs-data.sh`（同时 `umount` 旧版 `audiofix` 的 vendor bind）。已实测该路径可生效。规则保存在内核 SELinux 内存策略里，**软重启保留，冷启动清空**，所以冷启动提权后仍需再打一次（电脑路线 `finish.sh` 自动；手机路线靠模块在软重启 stage 补）。

### 8.4 实测结果

`getenforce=Enforcing` 下 `ksud soft-reboot`：

- 约 6 秒内 `sys.boot_completed=1`、`init.svc.bootanim=stopped`；
- `vendor.qti.hardware.agm.IAGM/default`、`vendor.qti.hardware.pal.IPAL/default` 均已注册，`audiohalservice.qti` 存活，AudioFlinger `AudioOut_D` 输出线程存在；
- root 保留（`su -c id` → `u:r:ksu:s0`），`boot_id` 不变（内核未重启）。

### 8.5 已排除的旧方案（均无效，勿重复）

重启 ADSP、重载 `audio_pkt_dlkm`、unbind/rebind `soc:qcom,audio-pkt-core-platform`、重启 `vendor.pd_mapper`、只重启 zygote、`persist.vendor.pd_locater_debug=true`、ADSP reset 模块、`audiofix`（后者只会降级音频）。之前「ADSP/AGM 状态没复位」的结论作废。

> 补充：本问题只针对 StepX Neo 的 QTI 音频路径。vivo Pad5（MTK）临时 root 软重启一直正常，不要泛化。
