# StepX Neo 临时 Root 复现指南（CVE-2026-99491）

> 设备：**StepX Neo（PZ261A / pandora，SM8845）**，Android 16，内核 `6.12.58-android16-6-g6eb1fd3c6de8-ab36-4k`，**未解锁 Bootloader**，不修改任何分区，取得**临时 root** 并 late-load **KernelSU-Next**。
> 真机实测通过：`RESULT=OK`、`su -c id` 返回 `uid=0(root) context=u:r:ksu:s0`、`kernelsu` 模块 live。

本仓库是一份**踩完坑后的完整复刻包**：把需要的二进制、脚本、适配参数都放好了，按下面步骤复制粘贴即可。小白也能跑通。

---

## 0. 实测环境（对号入座）

| 项 | 值 |
|---|---|
| 手机型号 | StepX Neo（`PZ261A` / 代号 `pandora`） |
| SoC | 高通 SM8845 |
| 系统 | Android 16 / StepAOS 1.1.0.1（`ro.build.display.id` = `BQ2A.260122.002-BP2A.250705.008`） |
| 内核版本 | `6.12.58-android16-6-g6eb1fd3c6de8-ab36-4k`（增量 ab36） |
| Bootloader | **未解锁**（全程不改分区） |
| 管理器 | **KernelSU-Next** v3.4.2，包名 `com.rifsxd.ksunext` |
| 其他 App | Shizuku v13.6.0（仅 App 一键路线需要） |
| 电脑侧 | 任意装了 `adb` 的 Windows / macOS / Linux / Ubuntu（proot 也可以） |
| 结果 | `uid=0(root) gid=0(root) context=u:r:ksu:s0`，`kernelsu` LKM 已加载，`su` 可用 |

> **只适用于内核 `6.12.58-android16-6-g6eb1fd3c6de8-ab36-4k`**。
> 其它版本（ab26 / ab29 / ab33 / 未来版本）的 profile 和符号表不同，不能直接套用；本仓库 `kit/` 里的参数是 ab36 专用的。

---

## 1. 一句话原理

**CVE-2026-99491**：wacom HID 驱动的 `touch_input` 兄弟设备释放后存在 UAF（上游 6.12.117 修复）。

```
shell 创建一对 uhid wacom 设备
  → 销毁 touch 兄弟设备，打开 UAF 窗口
  → skb 喷射回收被释放的 input_dev 内存
  → 伪造 input_dev / input_handle 链
  → 借 uinput 把当前进程的 cred 换成 init_cred 派生凭证（uid=0 + 全 caps）
  → SELinux 短暂 permissive
  → finit_module 加载 kernelsu.ko（late-load）
  → ksud 安装到 /data/adb，su 可用
```

全程只写 `/data/adb` 和 `/data/local/tmp`，**不改任何系统分区**，冷重启后完全还原（临时 root）。

---

## 2. 为什么上次会失败？本仓库修了什么

这是一份“能跑通”的版本，和原始工具包相比有两处**关键修复**，必须用本仓库的文件：

### 修复 1：`ksu_ksud_path` 改成 `/data/adb/ksud_stage`（最关键）

原始 `exp` 的收尾流程是：

```
cp libksud.so /data/adb/ksud
chmod 755 /data/adb/ksud
/data/adb/ksud install
```

而 KernelSU-Next 的 `ksud install` 内部会先 **删除** `/data/adb/ksud`，再从 `current_exe()` 复制到 `/data/adb/ksud`。
当 `current_exe()` 恰好就是 `/data/adb/ksud` 时，等于**删掉自己再复制**，直接报：

```
Error: No such file or directory (os error 2)
```

之后 `ln -sf`、`feature set su_compat` 全部失败，`[-] ksu failed`，root 拿不到。

**解决办法**：把 `profile.json` 里的 `ksu_ksud_path` 从 `/data/adb/ksud` 改成 `/data/adb/ksud_stage`。

这样流程变成：

```
cp libksud.so /data/adb/ksud_stage
/data/adb/ksud_stage install
  ├─ 删除 /data/adb/ksud（旧文件，删了没关系）
  ├─ 从 /data/adb/ksud_stage 复制到 /data/adb/ksud  ✅
  └─ 创建 /data/adb/ksu/bin/ksud 链接
```

`/data/adb/ksud` 会正常生成，`su` 可用。本仓库的 `kit/profile.json` 已改好。

### 修复 2：`one.sh` 默认管理器改为 KernelSU-Next

原版默认 `MGR=com.sukisu.nova`（SukiSU Nova），本机没装它，不显式传 `MGR` 会报 `no_manager_module`。
本仓库 `kit/one.sh` 已把默认值改成 `com.rifsxd.ksunext`，并且仍然支持用环境变量覆盖。

### 修复 3：`finish.sh` 日志目录自动创建

原版写死 `/sdcard/Download/DSH-Go/finish.log`，目录不存在时会静默失败。已加上 `mkdir -p` 和回退路径。

---

## 3. 准备工作

### 3.1 手机上

1. **安装 KernelSU-Next 管理器**：`kit/KernelSU-Next-v3.4.2.apk`（或去 [KernelSU-Next Releases](https://github.com/KernelSU-Next/KernelSU-Next/releases) 下载 v3.4.2）。
   - 只要装上即可，**不需要**在里面操作。
2. **打开开发者选项 → USB 调试**（设置 → 关于手机 → 连点版本号；再进开发者选项打开「USB 调试」）。
3. 手机电量建议 **30% 以上**并插着充电线（利用过程有极小概率 kernel panic 重启）。
4. 解锁屏幕，不要锁屏（防止 USB 授权弹窗被挡住）。

### 3.2 电脑上

1. 安装 adb：
   - Windows：下载 [platform-tools](https://developer.android.com/tools/releases/platform-tools) 解压
   - macOS：`brew install android-platform-tools`
   - Ubuntu / Debian：`sudo apt install adb`
2. 用数据线连手机，手机弹出「允许 USB 调试吗？」→ 勾选「始终允许」→ 允许。
3. 验证连接：

```bash
adb devices
# 输出应包含：
# ZYPZ261A01M6AJ000R4    device
```

> 序列号每台不同，以你电脑上显示的为准；下面命令里用 `<序列号>` 代替，或者只连一台时省略 `-s <序列号>`。

---

## 4. 开始提权（推荐：电脑 adb 路线）

以下命令**复制整段**在电脑终端执行。

### 第 1 步：把 `kit/` 推送到手机

```bash
# 进入本仓库目录后执行
adb shell "mkdir -p /data/local/tmp/oneroot"
adb push kit/exp kit/one.sh kit/prepko.sh kit/finish.sh kit/fix.sh \
         kit/profile.json kit/ko-syms-kernelsu.txt \
         /data/local/tmp/oneroot/
adb shell "chmod 755 /data/local/tmp/oneroot/exp /data/local/tmp/oneroot/*.sh"
```

> 如果你前面用 `StepXOneRoot` App 部署过旧文件，**必须**用上面的 `adb push` 覆盖，尤其是 `profile.json`。

### 第 2 步：确认内核版本匹配（可选但建议）

```bash
adb shell "uname -r"
# 必须输出：6.12.58-android16-6-g6eb1fd3c6de8-ab36-4k
```

如果不是这个内核，请停止：本包参数不匹配。

### 第 3 步：点火

```bash
adb shell "cd /data/local/tmp/oneroot && \
  MGR=com.rifsxd.ksunext \
  CVE99491_KSU_KSKUD=/data/adb/ksud_stage \
  timeout 240 sh one.sh"
```

> **`CVE99491_KSU_KSKUD=/data/adb/ksud_stage` 不要漏**。虽然 `profile.json` 已改好，但显式写上更保险（二者一致）。
> 也可以不写，只要 `profile.json` 里 `ksu_ksud_path` 是 `/data/adb/ksud_stage`。

**等待 30~120 秒**。成功时最后几行是：

```
[ksu] stage: '/data/adb/ksud_stage' install
[ksu] stage: ln -sf '/data/adb/ksud_stage' '/data/adb/ksu/bin'/su
[ksu] stage: ln -sf '/data/adb/ksud_stage' '/data/adb/ksu/bin'/ksud
[ksu] stage: '/data/adb/ksud_stage' feature set su_compat 1
[ksu] module live, userspace failures=0 enforce=1
[+] ksu ready
RESULT=OK
VERSION=33355
UAPI=5
```

看到 **`RESULT=OK`** 即成功。

### 第 4 步：收尾（音频 HAL 修复）

```bash
adb shell "su -c 'sh /data/local/tmp/oneroot/finish.sh'"
```

这会补装 ksud、设置 feature；软重启卡 logo 的修复见 §6.3（安装 ADSP 复位模块）。

### 第 5 步：验证

```bash
adb shell "su -c id"
# 期望：uid=0(root) gid=0(root) groups=0(root) context=u:r:ksu:s0

adb shell "su -c 'grep kernelsu /proc/modules'"
# 期望：kernelsu 471040 0 - Live 0x0000000000000000 (O)

adb shell "su -c 'ls -la /data/adb/ksud /system/bin/su'"
# 两个文件都存在且可执行
```

打开 KernelSU-Next App，应该能看到「工作中」。

---

## 5. 备用路线：用 App 一键提权（可选）

如果你不想敲命令，可以用 `kit/StepXOneRoot-v1.9.3.apk`（社区版 v1.9.3）：

1. 手机安装 `StepXOneRoot-v1.9.3.apk` 和 `KernelSU-Next-v3.4.2.apk`。
2. 安装并启动 Shizuku（按 Shizuku 提示，用无线调试启动），在 Shizuku 里授权 OneRoot。
3. **关键**：把本仓库的 `kit/stepx-adapt-ab36-fixed.json` 传到手机，用 OneRoot 的「导入本地适配数据」导入它（这个文件已把 `ksu_ksud_path` 改成 `/data/adb/ksud_stage`）。
   - 如果直接点「导入 GitHub 适配数据」，会拉到上游未修复的 profile（`/data/adb/ksud`），**会复现自删失败**。
4. 在 OneRoot 里选择管理器 `com.rifsxd.ksunext`，点「一键提权」。
5. 显示 `RESULT=OK` 后，在 adb 或终端执行 `su -c 'sh /data/local/tmp/oneroot/finish.sh'` 收尾。

> App 的 `deployKit()` 会先用内置 assets 覆盖 `/data/local/tmp/oneroot/`，再用适配数据覆盖 `profile.json` 和 `ko-syms-*.txt`。所以必须导入修好的 JSON，否则 profile 会被换回旧路径。

---

## 6. 重要注意事项（血泪教训）

### 6.1 临时 root：重启即失效

- **冷重启后 root 消失**，需要重新执行 §4 第 3 步。
- 不是永久 root，BL 未解锁也无法持久化。
- 重启后 `/data/local/tmp/oneroot/` 里的文件还在，不用重新 push（除非清了数据）。

### 6.2 每次开机只有一次点火机会（PARKED 闸门）

- `one.sh` 会在 `/data/local/tmp/oneroot/PARKED` 记录本次开机 boot_id。
- 同一次开机内第二次运行会直接输出 `RESULT=NEED_REBOOT`，不会再次尝试。
- **点火失败请冷重启手机后再试**，不要在同一次开机内反复运行。

### 6.3 软重启：安装 ADSP 复位模块后可用

StepX 的 QTI 音频 HAL（`audiohalservice.qti`）在框架重启后会因为 ADSP/AGM 状态没有复位而注册失败（`gsl_init failed error -131`），随后崩溃循环，系统卡在开机动画。此时开关机键也会失灵，只能通过 adb 冷重启恢复。

本仓库的 `kit/adsp-reset-softreboot.zip` 是 KernelSU 模块，解决这个问题：

- `emulated-soft-reboot.sh`：软重启前打一个标记；
- `post-fs-data.sh`：在 `stop` 之后、`start` 之前 stop/start ADSP（`/sys/class/remoteproc/remoteproc1`）；
- 冷启动不会触发（没有标记），不会影响正常开机。

安装：KernelSU Next 管理器 → 模块 → 从本地安装 `adsp-reset-softreboot.zip`；或用 `su -c` 把 `kit/modules/adsp-reset-softreboot/` 复制到 `/data/adb/modules/`。

实测（ab36-4k，KernelSU-Next v3.4.2）连续两次软重启：`sys.boot_completed=1`、`bootanim=stopped`、`su -c id` 仍是 root、`audiohalservice.qti` 正常运行、120Hz 正常，不再卡 logo。

> 旧版 `finish.sh` 里的 `audiofix`（把 agmservice/palservice 改成非 mandatory）只是让系统能起，但音频会降级（无声/无麦克风），现在默认关闭；只有在没有安装本模块、软重启确实卡死时才用 `CVE99491_AUDIOFIX=1` 作为兜底。
>
> 如果仍然卡在开机动画：用 `adb reboot` 冷重启（开关机键可能失灵，不要依赖它）。

### 6.4 电量与温度

- 电量低于 20% 不建议点火；低电量可能触发降频或关机，干扰利用时序。
- 本机低电量时充电很慢（实测 9%→13% 用了约 15 分钟），建议先充到 30%+。
- 利用过程 CPU 会发热，属正常现象。

### 6.5 风险

- 利用涉及内核内存写入，**极小概率 kernel panic / 重启**；重启不会变砖（不改分区），但请确保电量充足。
- 仅供**你本人拥有并授权的设备**做安全研究与学习；请遵守当地法律法规。

---

## 7. 文件清单

```
kit/
├── exp                          # CVE-2026-99491 利用程序（arm64）
├── profile.json                 # ab36-4k 适配参数（已改 ksu_ksud_path）
├── ko-syms-kernelsu.txt         # ab36-4k 符号表（271 个符号）
├── one.sh                       # 一键提权脚本（默认管理器已改 KernelSU-Next）
├── prepko.sh                    # 从管理器 APK 解出 ksud 和内核模块
├── finish.sh                    # root 成功后收尾 + 音频 HAL 修复
├── fix.sh                       # 模块版本不匹配时的修复（一般用不到）
├── KernelSU-Next-v3.4.2.apk     # 管理器 APK
├── StepXOneRoot-v1.9.3.apk      # 可选：App 一键提权壳
├── stepx-adapt-ab36-fixed.json  # 可选：给 App 导入的修好版适配数据
├── adsp-reset-softreboot.zip    # 可选：KernelSU 模块，修复软重启卡 logo
├── modules/
│   └── adsp-reset-softreboot/   # 上面 zip 的源码
├── extras/
│   └── adblock_hosts/           # 可选：去广告 KernelSU 模块源码
├── extras/adblock_hosts.zip     # 可选：去广告模块安装包
└── README.md                    # kit 内文件说明
```

SHA256 校验和：

| 文件 | SHA256 |
|---|---|
| `exp` | `d1109c7223060d87e4ddd8ffcea5f66d3e4426d42743218f812ff371064bdaab` |
| `profile.json` | `d250509f78bca02a8b720caf89217d5cc7c1e24b38c7d76bef335acc16d4da64` |
| `ko-syms-kernelsu.txt` | `21171b4cdfe11d5035b2ddd3ff1dcab13082e7b0edb591ab9492d39391138832` |
| `one.sh` | `214135af5668117e974fff8cebb3c55de667e755a05a561ccbcb046d042ed475` |
| `prepko.sh` | `f5ad87cb7e6ec0e067ab0e07c0430874afa54ecee856122ea9ec2298a52fe106` |
| `finish.sh` | `966f1e51f21a3dbf49f52c5a6c1378774e588d42ec7bfb91496a6a6ea016084d` |
| `fix.sh` | `aeb78c78aad3b9febf3328b1df7410438388b59f7dd58a3cd9c4e6074b29df90` |
| `KernelSU-Next-v3.4.2.apk` | `774a5511f7034a4930e881114e202319cbdc34c5aaaa5c7c6b6d2902364e4c58` |
| `StepXOneRoot-v1.9.3.apk` | `55e2c1ad747bf7737b26b7c01da64d516765dce52a8835b44fc1647eb9b66e0b` |
| `stepx-adapt-ab36-fixed.json` | `6c128e90ee60f171b488912271664fc30e3ba3f3a0b7423877d3840e4ad5b713` |
| `adsp-reset-softreboot.zip` | `f71f4403ebefac3bfb6638207f2f55e21097b5f470ea4b3ff750e52a6a0a4654` |

---

## 8. 故障排查

| 现象 | 原因 / 解决 |
|---|---|
| `RESULT=FAIL` + `ERR=kernel_mismatch` | `profile.json` 的 release 和 `uname -r` 不一致。确认手机是 ab36-4k，且用的是本仓库 `profile.json` |
| `RESULT=FAIL` + `ERR=no_manager_module` | KernelSU-Next 没装，或装的是别的包名。确认 `pm path com.rifsxd.ksunext` 有输出 |
| `RESULT=NEED_REBOOT` | 本次开机已经点过火。冷重启（`adb reboot`）后再试 |
| `ksud install` 报 `No such file or directory` | `ksu_ksud_path` 还是 `/data/adb/ksud`。确认 profile 和 `CVE99491_KSU_KSKUD` 都是 `/data/adb/ksud_stage` |
| `su: not found` / `su -c id` 失败 | 模块可能已加载但 su_compat 未开，或没执行 `finish.sh`。执行 `su -c 'sh /data/local/tmp/oneroot/finish.sh'`，或检查 `/system/bin/su` |
| 卡在开机动画（软重启后） | ADSP/AGM 状态未复位导致音频 HAL 崩溃循环；开关机键可能失灵。用 `adb reboot` 冷重启，并安装 §6.3 的 ADSP 复位模块 |
| 系统界面每隔约 15 秒重启一次（`system_server` 崩溃循环，屏幕反复亮灭/黑屏） | StepOS 的息屏显示（AOD）频率控制器 bug：`StepOSAodFreqController.applySfRenderRate` 调 SurfaceFlinger 抛 `UnsupportedOperationException`。执行下面的命令关闭 AOD 并让充电时屏幕保持常亮即可停止循环：`settings put secure doze_always_on 0`、`settings put system aod_display_mode 0`、`settings put global stay_on_while_plugged_in 3`、`settings put system screen_off_timeout 2147483647`，再按电源键唤醒屏幕 |
| 音频修复 `finish.sh` 第二次运行时把 `vai_patched.xml` 截断成 0 字节 | 旧版 `audiofix` 在 bind 后把 `$VAI`（已指向 `$P`）当输入、重定向到 `$P` 导致自截断。更新后的 `finish.sh` 会先保存 `/data/local/tmp/vai_orig.xml` 并从它生成补丁；若已损坏，先 `umount /vendor/etc/audio/vendor_audio_interfaces.xml` 恢复原始文件再重跑 `finish.sh` |
| `adb devices` 显示 `unauthorized` | 手机上点「允许 USB 调试」；仍不行就 `adb kill-server && adb start-server` 并重新插拔 |
| `adb devices` 为空 | 换数据线/接口；确认手机「USB 调试」已开；Windows 需装驱动 |

更多技术细节（漏洞利用阶段日志、符号表说明、profile 105 键）见 [`docs/TECHNICAL-NOTES.md`](docs/TECHNICAL-NOTES.md)。

---

## 9. 来源与许可

本仓库是复刻笔记 + 实测修复，**不是新漏洞**。利用程序与原始工具来自：

- 漏洞利用上游：[woshigenm/CVE-2026-99491-FANXIAOCHAO](https://github.com/woshigenm/CVE-2026-99491-FANXIAOCHAO)（GPL-2.0）
- StepX Neo 适配与一键 App：[guoshibu/StepX-Neo-CVE-2026-99491](https://github.com/guoshibu/StepX-Neo-CVE-2026-99491)（GPL-2.0）
- 更早的 StepX 适配：[wsztdd-ui/StepX-Neo-CVE-2026-99491](https://github.com/wsztdd-ui/StepX-Neo-CVE-2026-99491)
- KernelSU-Next：[KernelSU-Next/KernelSU-Next](https://github.com/KernelSU-Next/KernelSU-Next)（GPL-2.0）

本仓库同样以 **GPL-2.0** 发布（见 [`LICENSE`](LICENSE)）。二进制文件版权归各自作者所有。

> ⚠️ **仅用于你本人拥有并授权的设备的安全研究与学习。** 请遵守当地法律法规。

---

## 10. 可选：AdBlock Hosts（去广告）模块

这是本仓库附带的一个独立 KernelSU 模块（作者 `cv-superding`，不是 root 利用的一部分），用于在系统层去广告：

- `extras/adblock_hosts/hosts`：合并 anti-AD + AdAway 的 hosts，约 11.5 万条 `0.0.0.0` 规则；
- `service.sh` / `action.sh`：把 `hosts` bind-mount 到 `/system/etc/hosts`，并对每个进程的 mount namespace 都 bind 一次；
- `uninstall.sh`：卸载时解除所有 namespace 的 bind。

安装与使用：

1. KernelSU Next 管理器 → 模块 → 从本地安装 `extras/adblock_hosts.zip`；
2. 每次「一键提权」/晚加载后，点模块的 **Action** 按钮（或执行 `su -c 'sh /data/adb/modules/adblock_hosts/action.sh'`）重新应用；
3. 软重启/重启后由 `service.sh` 自动应用；无需重启。

注意：hosts 去广告会拦截部分域名，极少数 App 可能异常；不想要时在 KernelSU 里卸载模块即可，`uninstall.sh` 会清理 bind。
