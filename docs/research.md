> ⚠️ **历史归档：其中"串口/网络/启动"相关结论按 M3（2026-11-19）已部分过期。**
> 现状见 `docs/HANDOFF.md`。本文保留的是外部项目（postmarketOS / pdx206 / OnePlus 6 等）的
> 调研记录，仍可作为参考资料，但不要再拿它推断本机当前能力。

# 同款（SM8350 / venus）在别处的状态

目的：确认哪些能力在别的项目里已经跑通，避免重复试错。

> **2026-12-24 复勘修正**：下面原先“venus 主线移植在本仓库之外没有现成实现”的结论已过期。
> 现在有几份公开 venus/SM8350 主线工作，最完整的是 `omnipha/linux-qualcomm-sm8350`（Linux 7.3.8，
> 2026-12-14 集成 10 个子系统 PR）。本节已改写为当前清单。

## omnipha/linux-qualcomm-sm8350（最完整的现成轮子，2026-12）

- 仓库：<https://github.com/omnipha/linux-qualcomm-sm8350>（Linux 7.3.8，基于 kernel.org v7.3.8）
- venus 状态实测页：`Documentation/xiaomi-venus/STATUS.md` + `status-details.md`；构建/根文件系统
  文档 `BUILD.md` / `ROOTFS.md` / `MEASURE.md` / `BRINGUP.md` / `REFERENCES.md` / `MERGE-PLAN.md`。
- venus 相关提交（2026-12-13/14）：
  - `49ebeffb` + `01f2889a`：`sm8350-xiaomi-venus.dts` 基线、stock 匹配的 boot 头、initramfs；
  - `75d66d15`：`drivers/gpu/drm/panel/panel-xiaomi-venus-38-08-0a.c`（518 行）+ 背光；
  - `0f3fe922`：Adreno 660 + GMU；
  - `5ce4b60a`：UFS ICE/interconnect/QSEECOM；
  - `2dcbfd4b`：thermal / PMK8350 VADC / PMR735B；
  - `5c44e840`：USB3 QMP PHY、DRD/OTG、pmic-glink UCSI、fsa4480、ADSP；
  - `1ee54072`（PR #92）：合并 10 个子系统 PR：触摸 `drivers/input/touchscreen/stmfts_spi.c`、
    WCN6855/QCA6490 WLAN+BT、音频（ADSP/Bolero/SoundWire/WCD9385/双 CS35L41 + `ucm2/` 配置）、
    SLPI/aw8697 触感/Goodix FP/ir-spi、相机（camcc/PM8008/flash/OV13B10）、MPSS+IPA+RMTFS、GNSS、
    NFC（NXP SN100）、电池电量/充电（`qcom_battmgr`、PMK8350 VADC）。
- 通用工具/脚本：`build-venus.sh`、`tools/venus_hybrid_dtb.py`（从 **stock vendor_boot 的 dtb#0** 生成
  混合 DTB 并原地替换，因为 Xiaomi ABL 选 dtb#0 合 `dtbo_b[31]`）、`tools/test_venus_hybrid_dtb.py`、
  `Documentation/xiaomi-venus/venus-rootfs-sync`、`venus-remoteproc-init`、`venus-wifi-init`、
  `venus-bt-init`、`venus-adsp-usb-recover.sh`、`build-venus-rootfs.sh`。
- 实测结论（M2011K2G 一台）：Display 1440×3200 120Hz + 背光、触摸、Freedreno GL/Vulkan、CPU 调频+
  热区、WiFi（SSH/iperf3 98/48 Mbps）、蓝牙发现、扬声器/麦克风 acoustic loopback、加速度/陀螺/光/磁/气压、
  指纹设备枚举、触感、红外发送、OV13B10 超广角 5 帧 RAW、modem/IPA 启动（SIM 注册未测）、GNSS 服务起、
  NFC 响应、电池电量、USB 网卡/SSH（连接会掉）。未完成：主摄/微距/前摄/闪光灯、SIM 注册/电话数据、
  室内 GNSS 定位、蓝牙配对音频、USB 连线的稳定性、5 分钟息屏端到端等（见其 STATUS.md 的 open issues）。
- 它的 `REFERENCES.md` 只列了下面的外部项目，不知道我们这份仓库。

## 其他 venus / SM8350 主线相关

| 项目 | 内容 | 备注 |
|---|---|---|
| <https://github.com/cunidev/linux-sm8350> 分支 `r/sm8350/bringup` | 最早的 venus 主线 DTS：`sm8350-xiaomi-venus.dts` + `.dtsi`（1414 行），6.7 时代，2024-01-02 最后提交 | 固件名用 `postmarketos/*`；可对照引脚、panel、触摸、固件路径 |
| <https://github.com/nia-e/linux-sm8350> 分支 `nia/sm8350/bringup` | OnePlus 9/9 Pro（lemonade/lemonadep）主线，无 venus | 和 `sm8350-mainline/linux` 同源，2023-12 停更 |
| <https://github.com/strongtz/linux-fun> 分支 `sm8350/next-20230719` | `sm8350-xiaomi-star.dts`（1251 行，Mi 11 Ultra） | 对应 Xilin Wu 2023-10 的 LKML v2 系列（未合入）；我们 `kernel/venus/star-reference.dts` 即此源 |
| <https://github.com/kirayamato2311-gif/mi11pro-native-linux> | Mi 11 Pro（`mars`）UEFI→原生 Linux 6.7-rc3 + Ubuntu 24.04，1440×3200 DSI/DSC 面板驱动、USB 角色切换 | 同代同屏；不是 venus，地址要核对 |
| <https://github.com/Project-Silicium/Mu-Silicium>（`Platforms/Xiaomi/venusPkg`）与 <https://github.com/MoonisReal/Mu-Qcom> | venus 的 UEFI（WoA）移植；Status.md 记录 display/clocks/UFS/buttons/ACPI/slot switch 可用 | 与我们 ABL+Android boot.img 路径不同，可查 ACPI/显示初始化 |
| <https://github.com/msm8916-mainline/linux-mdss-dsi-panel-driver-generator/pull/25> | DSC 面板驱动生成器支持，已合并（2023-10-10） | 可从下游 `dsi-panel-k2b-38-08-0a-dsc-cmd.dtsi` 生成参考驱动 |
| <https://github.com/omnipha/linux-qualcomm-sm8350> 的上游 7.3 | 2026-01 Dmitry Baryshkov `media: iris: enable SM8350 and SC8280XP support`（`sm8350.dtsi` 加 `venus@aa00000`/`videocc`），进入 7.3 | 我们 M10 的 `qcom-iris` 是自己补丁，后续可对齐上游 |
| 下游参考 | <https://github.com/LineageOS/android_kernel_xiaomi_sm8350>（`venus-sm8350.dtsi` 等）、<https://github.com/mrslezak/venus-r-oss>、<https://github.com/hushangda/android_kernel_xiaomi_sm8350_venus>（小米私有 UCSI/PD）、`MiYume0721` / `C-L-Org` 5.4 内核 | 固件、引脚、regulator、panel init 序列、UCSI 协议的真值来源 |
| <https://github.com/xhf0713/venus-xnu-build> / <https://github.com/Sulee7z/UniXNU-venus> | 真机 XNU/iOS 移植；验证过 WCN6855/ath11k、ST FTS SPI 触摸（`fts_spi` 而非 focaltech）、120Hz 屏、A660 GMU/ZAP | 非 Linux，但硬件事实可作交叉证据 |
| <https://github.com/LineageOS/android_device_xiaomi_sm8350> / `Evolution-X-Devices/device_xiaomi_venus` / `PixelExperience-Devices/device_xiaomi_venus` / `aosp-for-venus/platform_device_xiaomi_venus` | Android 设备树：fstab、sensors、audio HAL 配置、panel/firmware 路径 | 查硬件参数与固件文件名 |

## postmarketOS / Nura 现状（2026-12-24）

- 上游 `gitlab.com/postmarketOS/pmaports`（最后活动 2026-03）**没有** `device-xiaomi-venus`，
  也没有 `linux-postmarketos-qcom-sm8350`。Nura wiki（`wiki.nura.eco`，原 postmarketOS wiki 域名重定向）的
  `Xiaomi Mi 11 (xiaomi-venus)` 页仍标记 not booting，但链到了上面的 cunidev/nia-e/strongtz 移植。
- `sm8350-mainline/linux` 最后提交 2023-12-02（6.7-rc3），`dev` 分支没有 venus DTS；
  只有 OnePlus 9/9 Pro + Sony sagami 等。`sm8350-mainline/pmaports` 的
  `device/archived/linux-postmarketos-qcom-sm8350`、`soc-qcom-sm8350`、`device-oneplus-lemonade` 仍在
  Nura fork（`gitlab.nura.eco/nura/pmaports`）的 archived 区，可看 kconfig 片段/固件打包/udev 规则。
- `soc-qcom-sm8350` Wiki 表（2026-12）：CPU 部分、存储 Y、USB P、其余未测。

## 对我们的意义

1. 我们的缺口正好是 omnipha 已经做完的部分：**音频（CS35L41/WCD9385/UCM2）、蓝牙、sensors/FP/触感/IR、
   NFC、GNSS、电池/充电、OV13B10 相机、USB3/OTG/UCSI**；可直接拿 `sm8350-xiaomi-venus.dts` 片段、
   驱动补丁和 `Documentation/xiaomi-venus/ucm2/` 配置对照移植，不用从零逆向。
2. 显示/触摸/GPU/视频这些我们已自研的模块，omnipha 也有另一套餐线
   （panel `xiaomi,venus-38-08-0a` / `stmfts_spi` / 上游 iris），可做 A/B 参考；它走
   stock-dtb#0 混合替换 + `dtbo_b[31]`，我们走 dtbo 写零 + boot.img 自带 DTB，两条路不要混用。
3. 我们独有的：NixOS 闭包/部署链（M7）、ath11k WCN6851 hw1.1 修正、boot slot `successful` 机制、
   M10 的 Iris H.264 编码进 reDroid、以及用户态 systemd 集成；这些外部仓库都没有。
4. 还有待挖：`hushangda` 的 UCSI/PD 小米私有协议（5.4 树）和 `LineageOS` 设备树里的音频/传感器 HAL 参数。

## USB gadget 与 switch-root（查证记录）

- 内核文档 `usb/gadget_configfs.html`：gadget 一旦写入 UDC 即绑定；只要 configfs
  挂载存在、且函数目录不被删除，绑定就保持。**没有**"switch-root 会自动解绑"的说法。
- Collabora 的 "Modern USB gadget on Linux & how to integrate it with systemd"（2019, 两部分）
  讲的是用 configfs + systemd 管理 gadget 的标准做法（gadget 由 unit 建、绑定 UDC）。
- Luckfox 的 issue #296 记录了一个相关失效：configfs 重新注册 gadget 后，
  **UDC 不会被自动重新绑定**，需要显式再写一次 UDC；`no_disconnect` 只能延后断开。
  这与我们观察到的"重绑后主机不再枚举"属于同一类现象。
- 未找到覆盖"NixOS systemd initrd 里建 gadget、switch-root 后主机掉线"的公开教学；
  这条只能靠设备侧取证。我们的证据（`/persistent/venus-usb-state.log`）显示
  switch-root 后 gadget 仍是 `configured`、`ttyGS0` 仍在，但主机侧掉线，
  所以问题在主机/控制器侧的事件，而非 configfs 被销毁。
