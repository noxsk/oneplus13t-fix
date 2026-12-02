# OnePlus 13T OxygenOS 一体化修复模块

用于修复国行 **OnePlus 13T（`PKX110` / `24821`）** 刷入海外版 **OxygenOS（`CPH2723` / OnePlus 13s）** 后的**相机异常、移动信号与 5G / 5G-A（多载波聚合）、电池容量识别与快充配置**问题的一体化 Root 模块（支持 Magisk / KernelSU / APatch）。

- 项目仓库：https://github.com/noxsk/oneplus13t-fix
- 上游致谢：[kinginu/oneplus13t-fix-camera](https://github.com/kinginu/oneplus13t-fix-camera)、[kinginu/oneplus13t-esim](https://github.com/kinginu/oneplus13t-esim)、[muink/fix-signal-oneplus13t](https://github.com/muink/fix-signal-oneplus13t)、[rapperskull](https://github.com/rapperskull)、[K58](https://github.com/K58)

> [!IMPORTANT]
> **已整合信号与 eSIM 模块**：本模块现已内置 `oplusstanvbk.img` 信号修复（含 5G / 5G-A 多载波聚合 NV 策略与 SAR 区域修正）以及 `oneplus13t-esim` 原生 eSIM 管理入口。如果你此前单独安装过 `fix-signal-oneplus13t` / `oneplus13t-fix-signal` / `oneplus13t-esim`，**请在重启前禁用或卸载旧的独立模块**，避免重复冲突。

> [!CAUTION]
> **防回滚（ARB）与回锁警示**：
> - 自 `16.0.3.50x` 起一加已启用防回滚保护（ARB），升级至高版本后**切勿降级**到无 ARB 的旧版，否则会直接硬砖。
> - 本模块仅适用于**保持解锁 Bootloader** 的 Root 用户；**严禁**在保留 Root、修改过 `dtbo` 或任意非官方系统状态时回锁 Bootloader。

---

## 模块作用

1. **信号与 5G / 5G-A（多载波聚合）修复**
   - **Systemless 替换 `oplusstanvbk`**：开机极早期（`post-fs-data`）通过 loop 设备 + 块设备重命名与软链，无刷分区加载原厂 ColorOS 的 `oplusstanvbk.img`，恢复国行射频静态 NV 与多载波聚合策略：
     - `lte_feature_ca.xml`：对中国大陆（`MCC=460`）放开全部 LTE 载波聚合组合；
     - NR 5G / 5G-A 底层参数：`nr5g_3gpp_release_ver`、`cap_srs_carrier_switch_per_plmn_control_v2`（NR-CA TDD/FDD SRS 切换）、`cap_pc2_exception_control`（移动 HPUE PC2）、`cap_control_sul_band_combos`（SUL）、`cap_simul_rx_tx_inter_endc_t_plus_t`、`hpue_ulca_enable`（上行 CA）；
     - 双卡并发策略：`/policyman/device_config.xml`（Hybrid DSDA 5G+5G/5G+4G）及 `dsda_band_combo` / `dsds_band_combo`。
   - **SAR 区域修正**：通过 `system.prop` 将 `ro.vendor.oplus.radio.sar_regionmark` 置空，解除海外区域标记与国行 `oem_sar_dsi_config` 冲突。
   - **原生 5G-A / NR-CA 框架开关**：开机时无损动态修补 `/my_product/etc/extension/com.oplus.oplus-feature.xml`（保留原版全部配置，仅按需追加 `oplus.software.radio.icon_nrad_5ga` 与 `oplus.software.radio.nr_nrca_rus_control`），解锁 OxygenOS 原生 5G-A 判定与状态栏 `5GA` 图标显示。
   - **OxygenOS 15 OTA 防变砖（`action.sh`）**：仅当 OTA 后非活动槽位内核 `< 6.6.89`（OOS 15）时按需修补 `dtbo`；OxygenOS 16 / 17（内核 `>= 6.6.89`）自动跳过。
2. **相机修复**
   - 通过 `mount --bind` 覆盖 ColorOS `/odm/etc/camera`、`/odm/lib64/camera` 与 `/odm/lib64/hw/camera.oemlayer.so`，并屏蔽冲突的 `oplus_camera_algo_traversal_config.json`。
3. **电池容量与快充修复**
   - 覆盖 ColorOS `/odm/etc/power_profile`（将电池容量从 13s 的 `5850 mAh` 修正为 13T 的 `6260 mAh`）与 `/odm/firmware/fastchg`（补齐 `24821` 超快充与硅碳电池衰减/充放电配置表）。
4. **eSIM 原生管理入口与可选硬件增强（支持 WebUI 持久化开关）**
   - 配置保存于 `/data/adb/oneplus13t-fix/config.prop`（升级模块自动保留），可在内置 WebUI 随时开关，修改后重启生效：
     - **eSIM 原生管理入口（默认开启 · 模式 2）**：参考 `kinginu/oneplus13t-esim`，通过 `ro.vendor.oplus.esim.support=2`（亦支持切换模式 `1` 或关闭）开启系统原生「设置 → 移动网络 → eSIM」入口，并清理遗留的 `eid` 死文件保护原厂 `oplus.esim-1-0` HAL。注意国行 13T 主板无内置海外 eUICC 凭证，适合配合 **eSTK.me / 5ber / 9eSIM** 等实体可写卡插卡槽 2 使用。
     - **24821 温控与高温保护（默认开启）**：在通过 `Update Module` 同步 ColorOS 24821 温控配置后自动接管原厂 13s 温控；未同步时保持原厂配置不变。
     - **UFCS 融合快充（默认关闭）**：开启后无损将 `/odm/etc/devices_config/devices_config.json` 中的 `ufcs_support` 切换为 `true`，以启用系统内置的 `ufcsd` 协议栈。
     - **Wi-Fi 区域 SAR 解除 / 射频（默认关闭）**：开启后优先挂载同步的 ColorOS 24821 `wifisar.cfg` / `bdwlan.elf`，未预置时动态解除印度版 `wifisar.cfg` 的发射功率回退（始终保留原厂 `regdb.bin`，不影响 6GHz / Wi-Fi 7）。
5. **内置 WebUI 状态与开关面板（`webroot/`）**
   - 支持在 **KernelSU / APatch / MMRL / KSUWebUIStandalone** 中直接打开模块页面，实时检查全部修补项（信号/5G-A、eSIM 与原厂 HAL、电池/快充/UFCS、相机 16 项挂载、温控/Wi-Fi、引导与日志），并提供交互式功能开关与一键复制诊断报告。

## 兼容功能

安装并启用本模块后，以下功能应恢复正常：

- 移动网络信号、双卡 5G（DSDA/DSDS）及 5G / 5G-A（多载波聚合，需当地基站与运营商套餐支持）
- 主摄、长焦与前置相机（拍照与录像）
- 系统电池容量识别（`6260 mAh`）及国行 `24821` 硅碳电池快充/温控表

## 已知问题与排查

### 拍照 1 秒后照片变黑（KernelSU / APatch）

如果普通拍照刚拍完时缩略图正常，约 1 秒后渐变成纯黑——但 **专业模式（Pro）、录像和第三方相机均正常**——说明 Root 管理器对相机应用隐藏/卸载了本模块的文件。

KernelSU 和 APatch 默认对未授权 Root 的应用启用 **卸载模块（Umount modules）**，导致相机应用在进行多帧后处理时读到的是原版 OxygenOS 的 `/odm` 文件，与底层 HAL 不匹配而输出黑图。

**解决方法（无需授予 Root 权限）：**
1. 打开 KernelSU / APatch 管理器。
2. 在应用列表中找到系统相机（`com.oplus.camera`）并进入其应用配置（App Profile）。
3. 取消勾选 **卸载模块（Umount modules）** 并保存。
4. 强行停止并重新打开相机（或重启手机）。

如果相册预览出现同样现象，请对相册应用重复上述步骤。

### 设置中电池容量仍显示 5850 mAh（KernelSU / APatch）

即使模块已正常加载且系统服务（`system_server`）已读取到修补后的 `6260 mAh`，在 KernelSU / APatch 或启用 Root 隐藏模块环境下，**设置 → 关于本机**（或第三方电池检测软件）仍可能显示原版 OnePlus 13s 的 `5850 mAh`。

原因与拍照变黑相同：Oplus 框架的 `PowerProfile` 会在调用方应用进程内直接读取 `/odm/etc/power_profile/power_profile.xml`。一旦 **卸载模块（Umount modules）** 或隐藏模块卸载了设置应用的挂载，设置页面就会回退读取底层原版 OxygenOS 的文件（`5850 mAh`）。

**解决方法（无需授予 Root 权限）：**
1. 打开 KernelSU / APatch 管理器（若使用了其他隐藏模块，请同时确认未强制对设置应用执行卸载）。
2. 在应用列表中找到 **设置（`com.android.settings`）**（如需请先开启「显示系统应用」）并进入其应用配置。
3. 取消勾选 **卸载模块（Umount modules）** 并保存。
4. 强行停止并重新打开设置（或重启手机）。

如果第三方电池检测软件（如 AccuBattery、DevCheck 等）仍显示 `5850 mAh`，对该应用执行同样操作即可。

### 5G-A（多载波聚合）未点亮 `5GA` 图标说明

- **底层多载波聚合速率**由高通 X80 基带 + `oplusstanvbk.img` + 运营商 MBN + 基站实际下发的 2CC/3CC 载波决定；
- **状态栏 `5GA` 图标**由 OxygenOS 原生 `OplusServiceStateTrackerImpl` 判定：需同时满足开启 `oplus.software.radio.icon_nrad_5ga`（本模块已自动注入）且当前实际连接的 NR 载波数与总带宽达到运营商阈值（如 2CC ≥ 200 MHz 或 3CC ≥ 130 MHz）。
- 首次安装后可检查 `/data/adb/modules/oneplus13t-fix/post-fs-data.log` 确认 `OK oplusstanvbk` 与 `OK 5G-A/NR-CA` 均已生效。

## 问题反馈

无论模块在你的设备上是否正常工作，都欢迎提交兼容性反馈以帮助持续改进：

- [提交兼容性反馈（Submit a Compatibility Report）](https://github.com/noxsk/oneplus13t-fix/issues/new?template=report-template.yml)

## 注意事项

- **机型限制**：`customize.sh` 会校验 `ro.boot.prjname == 24821`，仅允许安装在国行 OnePlus 13T（`PKX110`）上。
- **前置条件**：需要已解锁 Bootloader 并获取 Root 权限（Magisk / KernelSU / APatch）。
- **关于 OxygenOS 15 OTA**：升级 OxygenOS 15 系统 OTA 完成但**尚未点击重启**前，可在管理器内点击本模块的 **Action** 按钮执行 `dtbo` 防变砖修补，随后将 Root 管理器安装到非活动槽位再重启；**OxygenOS 16 / 17 无需执行 Action**，直接安装 Root 到非活动槽位后重启即可。
