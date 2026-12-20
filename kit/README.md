# kit/ 文件说明

本目录是复现 StepX Neo 临时 Root 所需的一整套文件，已按实测环境（内核 ab36-4k + KernelSU-Next v3.4.2）配好。

| 文件 | 作用 | 是否必须 |
|---|---|---|
| `exp` | CVE-2026-99491 利用程序（上游 woshigenm 编译产物，arm64） | 必须 |
| `profile.json` | ab36-4k 内核适配参数（105 键），`ksu_ksud_path` 已改为 `/data/adb/ksud_stage` | 必须 |
| `ko-syms-kernelsu.txt` | ab36-4k 内核符号表（271 个符号） | 必须 |
| `one.sh` | 一键提权脚本：自动从管理器 APK 取 ksud/ko → exp → su 收尾；默认管理器已改为 `com.rifsxd.ksunext` | 必须 |
| `prepko.sh` | 从 KernelSU-Next APK 解出 `libksud.so` 和内核模块，并生成当前管理器的 profile | 必须 |
| `finish.sh` | root 成功后的收尾：补装 ksud、补 features、打 SELinux 规则修复软重启无声/卡 logo | 必须 |
| `fix.sh` | 模块已加载但版本不匹配时的修复脚本（一般用不到） | 可选 |
| `KernelSU-Next-v3.4.2.apk` | KernelSU-Next 管理器 APK，需先装到手机上 | 必须 |
| `StepXOneRoot-v1.9.3.apk` | 社区版一键提权 App（可选，配合下面的 JSON 使用） | 可选 |
| `stepx-adapt-ab36-fixed.json` | 给 OneRoot App 导入的修好版适配数据（ab36 的 `ksu_ksud_path` 已改） | 可选 |

> `kernelsu.ko` 不需要单独放：`prepko.sh` 会用 `ksud debug extract-binary android16-6.12_kernelsu.ko` 从已安装的 KernelSU-Next APK 里自动解出。

SHA256 见仓库根目录 `README.md` §7。
