# venus-mainline 约定

小米 11（venus / SM8350）的 standalone NixOS，同时以 `nixosModules.venus` 供 nixos-config 的 fleet 主机使用。目标是系统跑通、WiFi 可用、串口可用、日志里不留异常。

## 当前状态（2026-12-26 定板：M33 容器 Mesa 26.3.2 + 机型伪装 + 本地直显 + 120fps scrcpy）

`fix/venus-codec2-a14` 已快进合入 `origin/main`（`0a9c311`），基于 `experiment/omnipha-upstream`：内核源
`omnipha/linux-qualcomm-sm8350`（Linux 7.3.8，rev `57cdeee3146d2d67f95f132c4e6d30f9e89a5bc7`），
本仓库只保留 NixOS 适配。fleet 部署闭包 `53xgwjfa79cp2vgv9dgql3y91plj34rk-nixos-system-venus-27.05pre1143916.23bf3288d87f`
（nixos-config `2479a8e70`，lock 指向 venus-mainline `0a9c311`），boot.img md5
`7b68412cf7b369df580aa8855192b87e`（已套 0003/0004/0005 iris non-pixel 补丁），boot_a/boot_b 已从旧的
0bc064 镜像恢复为该镜像；重启后 `booted-system=current-system=53xgwjfa79cp2vgv9dgql3y91plj34rk-nixos-system-venus-27.05pre1143916.23bf3288d87f`，7.3.8 内核，主容器逐项复验通过。
`/nix` 整盘 229G，另有 6 GiB 加密 swap `sda29`（M9）。

**定板（2026-12-26）**：本节即基线，代码 rev `61cffb9`（其后只有文档提交），真实 nixos-config lock 指向该 rev（lock 提交未推送 master）；部署闭包 `ssj7ixls9ydlmwhm1s09dlj0c87kgafy-nixos-system-venus-27.05pre1143916.23bf3288d87f`，`current-system` 即该闭包、`booted-system` 仍 `53xgwjfa…`（7.3.8 内核，kernel/initrd/boot.img 未变，未重启）。`systemctl --failed` 0 项；`podman-redroid` / `cage-tty1` / `venus-powerkey` / `venus-redroid-fps` / `venus-redroid-spoof` 全 active。容器内 `dumpsys SurfaceFlinger` = `GLES: freedreno, FD660, OpenGL ES 3.2 Mesa 26.3.2`；`getprop ro.product.model=2611FPNFAG`、`ro.soc.model=SM8975`。10 秒滑动 scrcpy 录屏：仅本地直显时 961 帧 / 98.9fps，星铁后台运行 + 本地直显同开 836 帧 / 87.4fps（帧间隔中位 8.98-9.83ms），`ffmpeg -xerror` 全片解码 rc=0。

M30：电源键开关本地直显。`venus-powerkey.service`（evdev）只认名字含 `pwrkey` 且带 `KEY_POWER` 的设备（`pmic_pwrkey` = event3；`uinput-goodix` 也有 `KEY_POWER`，必须靠名字排除），短按 `systemctl stop cage-tty1` + 背光 0，再按 `start` + 恢复亮度；状态每次从 systemd 读，不记标志位。抗抖：忽略 autorepeat/release，切换中的按键丢弃，切换完成后 0.8s 内丢弃。`/etc/venus-bl-toggle.sh` 没有 shebang，必须 `/bin/sh` 调用。
M31：机型伪装。`nixos/venus-redroid-props/{module.prop,system.prop}` 作为 Magisk props 模块只读挂到 `/data/adb/modules/venus-props/`（magiskd 在 post-fs-data 读 `system.prop`，此时 `ro.*` 未冻结），伪装成小米 18 Pro Max（`2611FPNFAG`/`madrid`/SM8975/HyperOS 4 `OS4.0.100.1.XEOCNXM`，fingerprint 全为 `...:user/release-keys`）。目录与挂载点由 `systemd.tmpfiles` 预建，内容来自 store。**不要动 `ro.hardware*` 与 cmdline `androidboot.*`**（决定 HAL 与 init rc）。换机型只改 `system.prop` 后重新部署。
M32：per-app 伪装用 MirageForge 1.4.0（Zygisk，GPL-3，zip sha256 `361c0dd3…`）：模块用 `magisk --install-module` 装一次（`magisk.db` 里 `zygisk=1`），数据面由 `nixos/venus-redroid-spoof.nix` + `madrid18pm.tpl` 管，给 `venus.redroidSpoof.packages` 里已装应用跑 `route set ... --prop-mode mount_ns --gpu-mode safe --fps 120`。模板覆盖机型 + `GL_VENDOR=Qualcomm` / `GL_RENDERER=Adreno (TM) 850` / Vulkan 同名 / 120Hz / 16GB / Adreno 风格 `GL_VERSION`（`OpenGL ES 3.2 V@0835.0 …`）。改机型或 GPU 只改模板。探针 `mirageforge_cli probe list` 能看到目标应用查了哪些属性；星铁实测读到 `GL_RENDERER=Adreno (TM) 850`、`GL_VERSION=OpenGL ES 3.2 V@0835.0 …`、`VkPhysicalDeviceProperties.deviceName=Adreno (TM) 850`、`supportedModes=120Hz`、`getMemoryInfo=16GB`、`_SC_NPROCESSORS=8`。
M34：`nixosModules.reDroid`（`venus-redroid.nix` + `venus-redroid-spoof.nix`，不含内核/DTS/面板）供其它 Adreno 板子共用，nixos-config 的 `hosts/dragon-q8b`（SC8280XP / Adreno 690）已接上并部署成功：Mesa 26.3.2、120Hz、机型伪装、MirageForge 一致；遗留是该板 scrcpy 只有 ~10fps（SF 报 120Hz，怀疑无 vblank 源）。
M33：容器的 Mesa 与宿主机同版本（26.3.2）。`nixos/venus-redroid-mesa/` 用 NDK 交叉编译，`venus-redroid.nix` 把它作为 volume 挂进 `/vendor/lib64/{egl/libEGL_mesa.so,egl/libGLESv2_mesa.so,hw/vulkan.freedreno.so,libgbm.so.1,libdrm.so.2}` 并整目录替换 `/vendor/lib64/dri`（含 `dri_gbm.so`、`*_dri.so` 符号链接、`libdrm.so.2`）；libgbm 的 backend 路径编译期写死为 `/vendor/lib64/dri`（放 `/data` 会让 gralloc 拿不到 gbm device、SF 崩溃循环）。必须 `buildtype=release` + strip（debug 构建只有 59fps）。NDK 只在 x86_64 上能跑，所以用 `import pkgs.path { system = "x86_64-linux"; }` 实例化。

能力（实测）：WiFi、面板 + `stmfts_spi` 触摸、Adreno 660（Turnip Vulkan ICD 已暴露给 reDroid）、
5G modem（CHN-UNICOM 5gnr registered + `qmapmux0.0` 数据，M24）、ADSP/SLPI remoteproc、音频 + UCM2（`card 0 [X11]`）、蓝牙（public-addr 上电）、GNSS（qmicli standalone）、
SLPI sensors（accel stream 已验证；ALS 仍有 vendor/persist version 不匹配问题）、Goodix FP/TEE、aw8695 触感、
IR（lirc0/rc0）、NFC（nfc0）、相机（`media0` + `video2..18` + ov13b10）、qcom-battmgr/UCSI。
Venus VPU：`&iris` 已启用（`qcom/vpu/vpu20_4v.mbn`），`/dev/video0` = Iris Decoder、`/dev/video1` = Iris Encoder，
V4L2 H.264 解码 1280×720 5 帧亮度 MSE=0 已验证。`/dev/video0,1` 现为 iris（相机在 video2..18）。

reDroid（M23，主容器）：固定官方 `redroid/redroid@sha256:d9ef29d08c5e7ff6d4771a9894d4df47725d9a733dc251c47bc40782cc86359a`
（镜像 ID `7eb65a01b9ef`，关闭 autoupdate）+ host GPU + 叠加 `nixos/venus-redroid-hw/`
（Codec2 HAL 与 Android 14 同版库），透传 `/dev/video0`、`/dev/video1`、`/dev/dma_heap`，
数据卷保留 `/nix/persistent/var/lib/redroid`。测试容器 `redroid-clean` 与 `/nix/persistent/clean-overlay` 已清理。
`redroid.common.rc` 置 `debug.stagefright.ccodec=4`，**默认 scrcpy 即选 `c2.v4l2.avc.encoder`**
（设 1 会让 AOSP 把 c2.android 排 1、vendor avc encoder 排 UINT32_MAX；4 与 RK3588 一致）。
保留 `fake_battery=1`、显式 `ro.hardware.vulkan=freedreno`、`entrypoint=/system/bin/init` + `second_stage` 和 `/run`/`/dev/socket` tmpfs（podman 下必需）。
`nixos/venus-redroid-a14.patch` 基于 `dragon-waydroid/android_external_v4l2_codec2` 的 `898ef31`。
M25 新增 `DmaInput`（libEGL、libGLESv3、GL_EXT_memory_object_fd）：FD660 转 RGBA → NV12，
Iris OUTPUT 用 DMA-BUF，CAPTURE 仍用 MMAP。验证要同时看到 `FD660 RGBA -> NV12 DMA-BUF`
和 `/dev/video1` 的 OUTPUT QBUF `V4L2_MEMORY_DMABUF`，不能只看编码器名。
M26 的 `system/bin/lmkd` 用镜像同版 AOSP `android-14.0.0_r45` + 上游 `667fdbf`（Bug 352286227）。
新内核的 pidfd 退出也会收到 EPOLLHUP；未修复的 lmkd 会误关 AMS 连接，最终可能出现
`epoll_wait failed (errno=22)` 和 `LmkdConnection.write` watchdog。更新镜像前核对上游是否已修复。
M27：`gralloc.gbm.so` 同时提供 64 位与 32 位（`vendor/lib64/hw`、`vendor/lib/hw`），给 YCbCr_420_888 导出 NV12（GR88 单缓冲）；不能依赖镜像 `libc++_shared.so`（原库 `std::__1` 与镜像 `std::__ndk1` ABI 冲突，SurfaceFlinger sphal `dlopen` 失败导致解码黑屏）。`libv4l2_codec2_components.so` 合入 V4L2 decoder 三个补丁后，Gallery 播放 H.264 走 `c2.v4l2.avc.decoder`。本地显示由 `venus-redroid-display.nix` 在 tty1 起 cage kiosk + scrcpy；必须屏蔽 `getty@tty1`/`autovt@tty1` 并把 `getty.target.wants` 只留 `serial-getty@ttyGS0`，否则 `colmena apply` 拉起 getty 会把 cage 打停。Android 默认 DNS 是框架硬编码 `8.8.8.8`，宿主用 `networking.nftables.tables.venus_redroid_dns` 把 `10.88.0.0/16` 到 `8.8.8.8:53` 的 UDP/TCP DNAT 到 `192.168.0.1:53`，poststart 关 `captive_portal_mode`/`private_dns_mode`；时区由 `redroid.common.rc` 和 poststart 设 `Asia/Shanghai`。
M28：reDroid 镜像改为本地派生 `localhost/redroid:14.0.0-gapps-magisk`（ID `0853cb9a21ff`，基于官方 `14.0.0-latest` 的 digest `d9ef29d…`，用 `redroid-script -a 14.0.0 -mtg -m` 加 MindTheGapps 14 arm64 `20240226` + Magisk 31.1；`pull = "never"`）。镜像在持久化 podman storage `/nix/persistent/var/lib/containers`，丢失后需按同样方式重建并重新 `podman load`；官方基础镜像与旧镜像不要删。实测 Play Store UI 可打开、GMS/GSF/Vending 进程运行，`/sbin/su -c` 返回 `Uid: 0`、Magisk 31.1 与 manager app 已安装；`/data` 45G 与既有第三方应用（崩坏星穹铁道等）保留，`/data` 顶层仍为 `771 1000:1000`，硬件编解码与 lmkd overlay 仍生效。
本地直显（M29 随真实 nixos-config 部署，cage-tty1 active，面板/触摸待用户实机验收）：`nixos/venus-direct/` 用 Android 14 VirtualDisplay + ImageReader，通过 Podman `--preserve-fd 3` 把 GBM DMA-BUF 传给 Cage；`wl_buffer.release` 后才归还图像。`nixos/venus-redroid-display.nix` 兼容 `lantian.redroid` 与旧 `redroidQualcomm`，只读挂载 jar/so，shell UID 2000 需要从容器 init 和 ART classpath 文件取得环境。构建 `.#venus-direct-android`（x86_64 SDK 34 + NDK）和 `.#packages.aarch64-linux.venus-direct`（Wayland 客户端）。远程 scrcpy 仍独立走硬编。
M29：远程 scrcpy 120fps。reDroid cmd 改 `androidboot.redroid_fps=120`（`nixos/venus-redroid.nix` 同时对 fleet `lantian.redroid` 覆盖 cmd），`venus-redroid-fps` 启动后设 Android `settings put system min_refresh_rate/peak_refresh_rate 120`；SurfaceFlinger `activeMode=120 Hz`、`renderFrameRate=120`。Android 14 的 mirror VirtualDisplay 在 scrcpy 5.0.1 里默认请求 60Hz，`tools/scrcpy-server-120.patch` 按上游 PR #7013 用 `VirtualDisplayConfig.setRequestedRefreshRate()` 跟随源刷新率；预编译 `tools/scrcpy-server-120.jar`（sha256 `6e4b38fa…`，scrcpy v5.0.1 源码 + SDK34/JDK8），客户端用 `tools/venus-scrcpy.sh`（`SCRCPY_SERVER_PATH` 指向该 jar，`--no-audio --max-fps=120 --video-buffer=0 --video-bit-rate=8M`）。15 秒滑动录屏 1705 帧 / 115.6fps，帧间隔中位 8.33ms，ffmpeg `-xerror` 全片解码通过；内核/initrd/boot.img 未变。`0c261ef` 已推送 `origin/main`；真实 nixos-config lock 已更新到该 rev（本地 commit `3f8a5f4fe`，未推送），从真实 nixos-config 部署闭包 `mpnpwl9pw9c08jl2c6g92fixd9lfgbqi`，current-system=mpnpwl9…、booted=53xgwjfa…，含 `4220d0d` 本地直显（cage-tty1 active，venus-direct virtual display 720x1280@60 运行）。本地直显与 scrcpy 同时运行时 15 秒滑动 1579 帧 / 106.55fps（中位 8.5ms，p95 16.23ms），ffmpeg `-xerror` 全片解码 rc=0。scrcpy 客户端必须是 5.0.1 才能握手；客户端显示需 ≥120Hz 才能看到 120fps。
正式部署检查两个文件均从同一个 `venus-redroid-hw` 挂载，不能把容器内热挂当成 fleet 更新。
`/data` 顶层需保留 Android
设置的 system:system 0771；宿主 tmpfiles 的 mode/user/group 用 `:` 前缀，只在创建时应用。
不要混用 A13 框架库或加 LD_PRELOAD。更新镜像时核对 A14 ABI，实测滑动录屏、PTS、首尾帧和全片解码；
只看 `--list-encoders` 和 scrcpy 退出码不够。测试通道为本机 adb `-P 5039 -s 127.0.0.1:15558` → 设备 `127.0.0.1:5558`。
验证入口：主容器 `adb -P 5039 -s 192.168.0.68:5555`（不要干扰 `127.0.0.1:15558` 等其它会话）。
已知遗留：
- HAL 枚举设备时仍报 `Unhandled pixelformat` 和 `Unknown profile: 15/16`，不能据此断言编码失败。
- v4l2_codec2 HEVC/VP9 decoder 未实测；默认已走硬件 H.264 encoder（`ccodec=4`）。
- V4L2 流结束时 `qcom-iris ... error in etb done` 日志（解码输出仍正确）。
- ALS stream 触发 SLPI `SNS_SEE_I_*` 崩溃（vendor sensor config v4 vs persist registry v6）；
  iio-sensor-proxy claim light SEGV；压力 live stream 未稳定复验。
旧 USB peripheral/串口 workaround 不再保留（串口只作 WiFi 未通前渠道）；不再逐个硬件单元推进，
直接采用上游已验证配置。

**两条调试通道**：WiFi SSH `root@192.168.0.68`（fleet 2222 / standalone 22）+ 串口
`tools/serial.sh`（备用，root shell 需在 ttyGS0 上输密码；`venus` 用户可无密码 sudo）。

M7 起部署不再需要 fastboot：闭包自带 `venus-boot.img`，激活时 `venus-boot-sync` 写 `boot_b`
再 `boot_a` 并各自读回 md5，日志 `/nix/persistent/venus-boot-sync.log`；日常部署见第 3 节。

容易重踩的坑（前四条 11-18 记，后八条 11-19 至 12-24 记）：

1. `systemd-networkd` **每个 link 只用一个 `.network` 文件**（按文件名取第一个匹配）。
   把 MAC 放 `10-wlan0`、IPv4 放 `20-wlan0` 时只会应用前者 → 只有 IPv6、没有 IPv4 → 看起来
   "WiFi 没通"，实际 wpa_supplicant 早已关联成功。MAC 与地址必须写在同一个文件里。
2. `venus.debug.enable = true` 会往 cmdline 注入 `rd.debug` / `loglevel=8` / `oops=panic` /
   `panic=30`，在唯一 115200 串口上等于把启动拖成分钟级，且任何 oops 变致命。
3. systemd 的 unit-script 带 `set -e`：`x=$(... | grep -c ...)` 在零匹配时会让整个脚本立刻退出；
   且 `ip -4 -br addr` 的**简要输出不含 "inet" 字样**（形如 `wlan0 UP 192.168.0.68/24`），
   用它 grep 'inet ' 恒为 0 —— 曾让 deadman 把"WiFi 明明通着"误判成无网。
4. `moli-1004-backup` 在 AP 上有两个 BSSID（`…:d5` 可用、`…:d4` 认证不过），所以钉死
   `bssid=…:d5` 是对的。**但不要钉 `scan_freq`**：2026-11-19 AP 从 ch36(5180) 换到 ch60(5300)，
   `scan_freq=5180` 让 wpa_supplicant 永远扫不到该 BSS（症状：`wlan0 DOWN`、`Not connected`）。
5. **boot.img 只能由 `tools/boot-img.sh` 生成**。手拼 mkbootimg 命令行漏掉 `root=fstab` 时，
   systemd-initrd 拿不到 root 描述 → `/`(tmpfs) 与 `/nix`(btrfs) 的 sysroot 挂载单元都不会生成 →
   `initrd-find-nixos-closure` 失败 → `initrd.target` 的 `OnFailure=emergency.target`
   (`replace-irreversibly`) 把 `venus-serial.service` 一起取消 → **既没网也没串口，零日志**。
   2026-11-19 实证：同闭包同 DTB，仅 cmdline 有无 `root=fstab` 之差，一死一活。
6. WiFi `psk` 会与 AP 实际密码不一致（11-19 时仓库里是 25 字符的旧值，4-way handshake 报
   `WRONG_KEY`）。以一台能连上的机器上 NetworkManager 的 psk 为准，别凭记忆。
7. `/persistent` 已全部改成 `/nix/persistent`（fleet 约定）。tmpfs 根上写 `/persistent`
   等于写内存，重启即失——取证、deadman 计数、里程碑镜像都必须落 `/nix/persistent`。
8. `venus-grow-nix` 必须用 `btrfs filesystem resize max /nix`；原来写 `resize2fs` 对 btrfs 无效，
   镜像永远停在 8G。另外 `systemd.services."wpa_supplicant-wlan0"` 这个覆盖块（只设
   `ProcSubset`/`ProtectProc`）会造出一个没有 `ExecStart` 的坏单元，systemd 261 直接拒载
   —— 已于 2026-11-19 删除，别再写回去。
9. **`msm`（含 Adreno/DPU/DSI/面板）不能放 initrd**。cmdline 的
   `firmware_class.path=/run/current-system/firmware` 是 stage-2 才建的符号链接，initrd 里
   连 `/lib/firmware` 都没有，4.8s 的 `adreno_request_fw` 必然 `failed with error -2` 且永不重试
   —— 实测症状是显示正常、GPU 永远 `renderD128` 空转。2026-11-21 把它移到 `boot.kernelModules`
   （fleet 用 `mkForce [ "msm" "panel-xiaomi-venus-k2" ]`）后，同一内核立刻载入固件。
10. **zap shader 的 DT 属性必须写全路径**：`&gpu_zap_shader { firmware-name = "qcom/a660_zap.mdt"; }`。
    adreno 读到 `firmware-name` 后直接 `request_firmware_direct()`，**不再**走
   `adreno_request_fw()` 的"先 qcom/ 再 legacy"兼容；写裸名就去 `/lib/firmware/a660_zap.mdt` 找，
   结果是 `Unable to load a660_zap.mdt` + `gpu hw init failed: -2`。上游同机型同样带前缀
   （`sm8250-xiaomi-elish`: `qcom/sm8250/xiaomi/elish/a650_zap.mbn`）。
11. **GNU `stat -c %s` 是 lstat**，不跟随符号链接；闭包里的 `venus-boot.img` 是 `ln -s`，
    用 `stat -c %s` 只会拿到 58（链接路径长度）→ `venus-boot-sync` 判 "image too small" 跳过。
    必须 `stat -L -c %s`。任何对闭包内文件求 `%s` 的地方同理。
12. **内核 derivation 的输入必须内容寻址**：`${../kernel/venus}`、`${../tools/apply-kernel-patches.sh}`、
    `${./kernel-config}` 这类路径会把整棵 flake 源码树的哈希带进内核，于是任何提交都重编内核、
    boot.img 跟着变、又得刷机（2026-11-21 实证）。现在统一走 `nixos/linux-source.nix`
    （filterSource + writeText）。新增内核输入时照此办理。
13. **用上游 omnipha DTS 直接做 boot.img 内嵌 DTB 时有三处必要 NixOS 适配**（见 `nixos/boot-image.nix`）：
    - `qcom,board-id` 必须改 `<0x10008 0>`（上游写 `<0 0>` 是给 stock vendor_boot dtb#0 混合路径用的，ABL 会落回 fastboot）；
    - `&sound` 要显式补 `status = "okay"`（`sm8350.dtsi` 默认 disabled，上游混合脚本生成时才补）；
    - 删 `/chosen/bootargs`，否则上游带的 `oops=panic` 等会覆盖 boot.img 头的 cmdline。
14. **ADSP/SLPI 固件不在闭包里**（`.gitignore` 排除，11MB）：`venus-firmware-stage` 在模块加载前
    从只读 `modem_b` 分区复制 `adsp.*`/`slpi.*` 与 jsn 到 `/lib/firmware/qcom/sm8350`；
    `venus-remoteproc` 启动它们。只靠 `firmware_class.path` 找不到 ADSP 固件时，pinctrl/LPASS 全部 deferred、
    无 soundcard。另：上游 USB 是 OTG + pmic_glink role-switch，ADSP charger_pd 启动后会断 USB，
    上游脚本用重绑 dwc3 恢复（本仓库同样的 `venus-adsp-usb-recover`）；但**串口不是需求**，不要为此回退到旧 peripheral DTS。
15. **上游 7.3.8 DTS 的 `&iris` 默认 disabled**（`sm8350.dtsi`），必须在 `nixos/boot-image.nix`
    生成 DTS 时补 `&iris { firmware-name = "qcom/vpu/vpu20_4v.mbn"; status = "okay"; };`。
    启用后 `/dev/video0` = Iris Decoder、`/dev/video1` = Iris Encoder，相机节点顺延到 `video2..18`；
    因此 reDroid 卷里的 `/dev/video0,1` 现在是 iris 而非相机。
16. **reDroid 官方镜像的硬件编解码**：32 位 `media.codec` 加载的 `libOmxCore.so` 只导出
    `OMX.redroid.h264.encoder`（无任何 decoder 组件，而且该库闭源）；`/vendor/etc/media_codecs.xml`
    只声明该 encoder。想给 reDroid 加硬件解码不能只改 XML，必须实现 OMX 或 Codec2 硬解组件。
17. **venus 上 reDroid 的 podman 启动保留项**：官方镜像默认 `/init qemu=1 androidboot.hardware=redroid`
    在 podman 下第一阶会因 `/run/.containerenv` 移动失败（exit 129）；必须保留
    `entrypoint=/system/bin/init` + cmd 首项 `second_stage`，并给 `/run` 与 `/dev/socket` 挂 tmpfs
    （缺 `/dev/socket` 时 property_service bind 失败）。容器内看不到 `/sys/kernel/debug/dri`，
    `gpu_config.sh` 探测不到 msm_drm/freedreno，需显式 `ro.hardware.vulkan=freedreno`。
    `fake_battery=1` 也是 venus 必需（宿主机 qcom-battmgr 温度被 healthd 误判）。
17. **fleet 的 `nixpkgs.overlays` 在板级模块里不生效**：nixos-config 的 `nixosConfigurations` 用
    `_module.args.pkgs = lib.mkForce pkgs` 直接固定 pkgs，不走 nixpkgs overlay 求值。给 venus
    加 UCM2 这类需要补包内容的配置，用 `environment.etc."alsa/ucm2"` 构造合并树 +
    `environment.sessionVariables.ALSA_CONFIG_UCM2 = "/etc/alsa/ucm2"`，不要再写 `nixpkgs.overlays`。
    另：`alsaucm` 的选 verb/设备状态只在单次进程内有效，必须
    `alsaucm -c 0 reset` 后在**同一条命令**里 `set _verb HiFi set _enadev Speaker set _enadev Mic1`；
    分多次进程调用会丢掉前面的 verb/设备选择。

## 0. 范围

- 只做 standalone（本仓库 `nixosConfigurations.venus`）。
- `nixos-config` 里 `hosts/venus` 与 fleet 相关配置一行不改。
- 不通过替换内核之外的系统组件来"绕过"硬件问题。

## 1. 工具是唯一入口

| 目的 | 命令 |
|---|---|
| 设备状态（state + 身份 + Windows 串口） | `tools/venus-state.sh` |
| Windows 侧 USB（fastboot / 18D1 / COM） | `tools/win-probe.sh` |
| fastboot（内置超时，无设备返回 3） | `tools/win-fastboot.sh devices` / `"flash boot_b C:/…"` |
| 从闭包组装 boot.img（cmdline 唯一来源） | `tools/boot-img.sh <closure> <out.img> [--dtb <dtb>]` |
| 解析 boot.img（内核/DTB/ramdisk/cmdline/md5 对比，替换 AOSP unpack_bootimg） | `tools/unpack-boot-img.py <img> <out-dir>` |
| 部署（推闭包 + 可选 dd 写 boot_b/boot_a 并逐个读回校验 + 切 profile/GC 根 + 重启，全程 SSH 不碰 fastboot） | `tools/deploy.sh <closure> [--boot-img <img>\|--build-boot-img] [--no-reboot]`（`VENUS_PORT=2222` 用于 fleet） |
| 日常部署（fleet）：激活时由 `venus-boot-sync` 自己写两个槽 | `make` / `nix run .#colmena -- apply --no-substitute --on venus`（在 `nixos-config`） |
| 取回完整日志（rsync 设备 `/nix/persistent`，含 initrd/stage-2/diag 三份） | `tools/fetch-logs.sh [目录]` |
| 经 Windows COM 口给设备发命令（`MI11_WAIT=秒` 可等端口枚举） | `tools/serial.sh "<命令>" [秒]` / `--read` |
| 从闭包做 btrfs userdata 镜像（sparse，可直接 flash） | `tools/mkbtrfs-img.sh <closure> <out.simg> [--hostkey <file>]` |
| 远程 scrcpy 连接 reDroid（120fps 硬编，需 scrcpy 5.0.1） | `tools/venus-scrcpy.sh [scrcpy 参数]` |

规则：

- 以上动作只能用这些脚本。禁止在 `/tmp` 或 `$HOME` 里另起一次性脚本，禁止手拼
  `mkbootimg` / `dd` / `nix copy` 序列；缺能力就往 `tools/` 加脚本，并更新本节。
- 禁止直接 `tools/win.sh "fastboot …"`：`fastboot` 找不到设备会无限等待，必须走
  `win-fastboot.sh`。该脚本做三件事：调前 `taskkill /IM fastboot.exe /F` 清残留、
  20 秒本地超时、调后再清一次。**必须前后都清**：超时只杀掉本地 ssh，Windows 上的
  `fastboot.exe` 会继续等设备，用户一插线就把旧命令跑掉——已经踩过一次，造成
  "重插后莫名执行了上一条 flash"。
- 只探测设备配置里的地址（`VENUS_IP`，默认 192.168.0.150）。禁止扫描网段内其它主机。

## 2. 单一 boot

`boot_b` 里只有一个 boot.img，是唯一引导入口，不为实验来回切换。

- 回滚镜像（`/persistent/root/*.img`）已全部改名为 `*.disabled`，不要再恢复。
- 换内核/DTB/initrd 属于单独一次需要明确批准的动作；换前记录当前 md5，换后不回切，
  除非该轮实验被判定失败并结案。

## 3. 部署优先（尽量不刷机）

**2026-11-22（M7）起，"刷机"这一步在正常情况下已经不存在**：boot.img 在构建期就放进闭包
（`$closure/venus-boot.img`），`venus-boot-sync` 在 activation 里把它 dd 进 `boot_b` 再
`boot_a`，各自读回校验，内容相同则跳过；日志 `/nix/persistent/venus-boot-sync.log`。
内核输入也改成了内容寻址（见第 0 节第 12 条）。

| 改了什么 | 结果 |
|---|---|
| 文档 / 固件 / 服务 / 配置（用户态） | 闭包换新，kernel / initrd / boot.img **不变** → 不写槽、不需要重启 |
| 内核 config / DTS / initrd 模块 / `venus-hardware.nix` / `linux-source.nix` | 内核或 initrd 变 → 激活时自动重写两个槽，之后需要一次 `reboot` |

- 日常部署就是 `nixos-config` 里 `make`（colmena）。CN 组走 `--no-substitute`：
  `nix run .#colmena -- apply --no-substitute --on venus`。
- **重启要单独做，并且先问一句**：设备常常正在被人使用。`colmena apply` 本身不重启。
- 判断"这次要不要写槽 / 要不要重启"：比对新旧闭包的 `kernel`、`initrd`、`venus-boot.img`
  三个 store 路径，相同就不动分区。
- 手工工具仍可用：`tools/deploy.sh <closure> [--boot-img <img>]`（fleet 用 `VENUS_PORT=2222`）。
  闭包自带 `venus-boot.img` 时 `tools/boot-img.sh` 直接用它，不再手拼 cmdline。
- 两条路必须字节相同（已实测 `0112be1d…`）：`$closure/venus-boot.img` vs
  `tools/boot-img.sh <closure> --dtb <dtb> --init <init> --from-kernel-params`。

## 4. 设备操作状态机

| state | 含义 | 下一步 |
|---|---|---|
| `venus`（ssh 22） | standalone 系统（M3 起） | 可 SSH，走第 3 节 |
| `fleet`（ssh 2222） | fleet 系统（当前设备即此） | 同上 |
| `fastboot` | Windows `fastboot devices` 有序列号 | 只能做第 2 节允许的动作 |
| `booting` | 有 ping 无 ssh | 等满 2 分钟再判 |
| `none` | ping/ssh/fastboot 全无 | 先 `win-probe.sh`；要动手才请用户进 fb |

- 失联判定 2 分钟，不提前宣布失败。
- 串口只在 Windows 端查；设备从不连接本机，本机 `/dev/ttyACM*` 永远为空。
- 刷写一律经 Windows 主机（`tools/win-fastboot.sh`）；本机 fastboot 不可靠。
- ABL 不认 misc 分区 BCB（`boot-fastboot` / `bootonce-bootloader` 实测无效）。

### USB / 串口（已打通）

- 关键改动：DTS 里把 `&usb_1_dwc3` 从 `dr_mode = "otg"` + `usb-role-switch` 改成
  `dr_mode = "peripheral"`，并 `&usb_1_dwc3_hs { status = "disabled"; }`。
  之前 OTG + pmic_glink 角色切换会把端口留在 host/source（`port0: data_role=host`），
  导致 gadget 永不枚举、USB 串口与 USB 网卡都不可用。
- 改完后 Windows 出现 `VID_18D1&PID_4EE1` 与 `COM3`，`tools/serial.sh` 可直接跑命令。
- ABL/fastboot 下 Windows 能看到 `18D1:D00D`；从 fastboot 切到 Linux 或反向切换时，
  Windows 可能不重新枚举，需要重插一次数据线（已知限制）。
- 因此：设备在 gadget 之间切换后（ACM ↔ fastboot），Windows 可能不重新枚举，
  需要**重新插拔一次数据线**。这是已知限制，不是脚本 bug。

## 5. 六件套一致性

一次启动由六件决定，必须同源并登记 md5：kernel / dtb / initrd / `init=` / profile / cmdline。

- 禁止混用不同闭包的内核与 initrd（vermagic 不匹配 → 花屏、无日志）。
- 改 `init=` 前必须先把闭包 `nix copy` 到设备（switch_root 失败时 stage-2 零日志）。
- `tools/boot-img.sh` 已保证 kernel/dtb/initrd/`init=`/cmdline 同源，禁止绕过。

## 6. 实验协议（单变量）

每轮在 `docs/experiments.md` 记一行：假设 / 唯一变量 / 六件套 md5 / 判据 / 结果 / 结论。

- 一轮只改一个变量，其余 md5 必须与上轮相同，否则本轮作废、不写结论。
- 判据事先写死，三级：L1 `ath11k` 有无 `firmware crashed: MHI_CB_EE_RDDM`；
  L2 `/sys/class/net/wlan0` 是否出现；L3 能否拿到 IP。
- 假设被证伪要留档，不再重试同一组合。
- 拿不到日志的轮次标记为"无效实验"，不得据此下结论。

## 7. 日志纪律

默认动作是把**完整**日志拉回本机，而不是 grep 几行（此前因只看局部导致结论偏差）。

1. 失败后进 rescue，`tools/fetch-logs.sh` 取回 `~/venus-logs/<时间戳>/`：
   `/persistent/var/log/journal` 整目录 + `/persistent/venus-debug/` 全部文件。
2. 在本机用 `journalctl -D` 与 `diff` 做完整对比，产出差异清单后再决定下一步。
3. 需要 grep 时说明取自完整日志的哪一段。

| 阶段 | 位置 |
|---|---|
| initrd（switch_root 之前） | `/persistent/venus-debug/initrd.log` |
| stage-2 之后 | `/persistent/var/log/journal`、`/persistent/venus-debug/journal.log` |
| 内核崩溃 | `/sys/fs/pstore` |

## 8. 诊断判据

- 结论必须落在日志原句上，给出文件与原句。
- "ping 不通"不是判据：区分不了内核崩、用户态没起、WiFi 没连。
- 固件 RDDM（`MHI_CB_EE_RDDM`）是固件自复位，与内核 oops 是两回事。
- 涉及版本/实现差异的结论必须给产物级证据（大小、md5、反编译、符号表），
  不能只凭名字或版本号推断。
- 同一结论至少两条独立证据。

## 9. 构建

- 优先 ml-builder 全速（客户端 `cores = 28`）；aarch64 原生打包步骤才派 opi5p，压到 4 jobs。
- fleet 闭包用的是预编译内核（`nixos/kernel-prebuilt.nix`），**不带 `dtbs/`**，所以给 fleet 打
  boot.img 必须显式 `--dtb <file>`。DTB 可以从本仓库 DTS 单独复现，与内核 kbuild 产物逐字节一致：
  `gcc -E -nostdinc -I kernel/linux-7.3.11/include -I kernel/linux-7.3.11/arch/arm64/boot/dts -I kernel/linux-7.3.11/arch/arm64/boot/dts/qcom -undef -D__DTS__ -x assembler-with-cpp -o /tmp/x.dts kernel/venus/sm8350-xiaomi-venus.dts && dtc -I dts -O dtb -o out/dtb /tmp/x.dts`
  （`kernel/linux-<版本>` 是本地解出的内核源码树，不进 git）
- 缓存只用 ncps；`builders-use-substitutions = false`。
- 构建失败先读完整 `nix log`，不做无诊断重试。
- 长构建主动报进度（在编什么、负载、剩余大件）。
- flake 源按 git 索引打包：新增文件必须 `git add` 才会进闭包（踩过：两次构建同一哈希）。

## 10. 内核 config 红线

- 不设 `CONFIG_INITRAMFS_SOURCE`：内嵌 initramfs 会建出真实 `/bin` 目录，遮住
  nixpkgs initrd 的 `/bin` 链接 → `initrd-find-nixos-closure` 报 `dirname: command not found`
  → `initrd.target` 依赖失败 → emergency。
- 改 config 后必须核对生成物里目标符号的实际取值。

## 11. 刷写红线

绝不 flash：`xbl*`、`xbl_config*`、`abl`、`tz`、`hyp`、`keymaster`、`devcfg`、`cmnlib*`、
`qupfw`、`imagefv`、`persist`、`modemst1/2` 与分区表。
可写：`boot_b`、`dtbo_b`、`userdata`。（`boot_a`/`dtbo_a` 不再使用，见"单槽单系统"）

## 12. 代码与提交（留档是硬要求）

- 代码内不写注释，说明写提交信息。
- **每次实质改动（内核构建链、启动链、DTS、板级模块、工具）在当轮验证后必须立刻
  提交**，提交信息写明：改了什么、为什么、怎么验证的、证据在哪（日志目录/闭包/镜像 md5）。
  不允许把改动攒在工作区跨越多轮，也不允许只留在 `/tmp` 脚本里。
- 攻克一项能力时在 `docs/milestones.md` 记里程碑（定义 + 闭包/boot.img/DTB 的 md5 +
  日志位置 + 关键改动），里程碑之后不得回退该能力。
- **仓库里永远不得出现预编译内核产物**（`Image`、`*.dtb`、`modules/`、`modinst/`）。
  内核只能由 `nixos/kernel.nix` 从源码构建。历史上把手工编好的内核塞进仓库导致
  "冻结内核"与源码构建长期并存、结论互相打架；这条红线就是为了根除它。
  需要做 A/B 时，产物放在仓库外（如 `repro/`，已 gitignore），并在 `docs/experiments.md`
  记录它的来源与 md5。
- 提交与推送：提交可随时做；推送前说明会触发什么（`nixos-config` 的 master 推送会跑
  CI 的 dnscontrol，可能动线上 DNS）。部署仍需单独授权。
- 每轮设备实验结束后必须回写 `docs/experiments.md`；工具或规矩有变化同步更新本文件。
- 内核板级差异统一放 `kernel/venus/patches/*.patch`（上游 7.3.11 基线），`nixos/linux-source.nix`
  在通用补丁脚本之后用 `patch -p1` 应用；不要再把整文件拷进 `kernel/venus/src`。
## 13. 历史遗留事实（旧文档里仍然有效的部分）

- 设备是新机 **12GB 内存**（旧 8GB 机已报废）。槽位 a=Android(EvoX)、b=NixOS，本项目只用 b。
- 本项目独立于 `nixos-config` 主仓；`nixos-config` 里 `hosts/venus` 与 fleet 配置一行不改。
- 刷机红线同上（见第 11 节）。ROM 包与官方镜像常备 `~/mi11-work/`。
- **venus 的 ABL 不支持 `fastboot boot` 内存引导**（静默不执行）：验证只能写 `boot_b` 后 `reboot`。
- **三条硬前提，缺一条 WiFi 就死**：
  1. 内核必须有 `userspace-consumer` 补丁（`tools/apply-kernel-patches.sh`）。缺它时五路 WiFi
     regulator probe 报 `reg-userspace-consumer regulator-wifi_aon: error -EBUSY: Failed to get
     supply 'vout'`，`/sys/bus/platform/devices/regulator-wifi_*/state` 不存在，
     `venus-wifi-power` 的 `echo enabled` 全部落空，PCIe 永远 `Device not found`。
  2. WCN6851(hw1.1) 的 `.num_vdevs` 必须是 **3**（不是 hw2.0 的 4），否则固件自复位
     `firmware crashed: MHI_CB_EE_RDDM` + `failed to receive wmi unified ready event: -110`。
  3. `dtbo_b` 必须写零（24MB 全零镜像），否则 ABL 用 dtbo 的 DTB，自建 DTB 完全不生效。
- DTS 里"为硬件而改"的只有内存布局（12GB 机型）：`memory {}` 交给 ABL 注入、`removed_mem`
  0xa000000、`cont_splash`/`framebuffer` 0xea600000、`dfps_data_mem` @0xec900000、
  `xbl_aop_mem` 0x80600000+0x260000。
- 厂商固件默认不进 git；例外三个：`nixos/firmware/ath11k/WCN6855/hw1.1/`（4MB，上游
  linux-firmware 只有 hw2.0/hw2.1）、`nixos/firmware/qcom/a660_*`（约 120KB，上游只有 sqe/gmu，
  没有 a660 的 zap）与 `nixos/firmware/qcom/vpu/vpu20_4v.mbn`（2MB，小米签名 VPU 固件）。
  其余（qca 蓝牙、ADSP）只在本机工作区，`tools/extract-firmware.sh` 负责重取。内核产物一律不进 git。
- `nixos/configuration.nix` 的 WiFi `psk` 只提交占位符，明文留在工作区。
- 内核红线：不设 `CONFIG_INITRAMFS_SOURCE`（内嵌 initramfs 会遮住 nixpkgs 的 `/bin`）。

## 14. 调试版 / 正式版（2026-11-19 起）

只有一个开关：`venus.debug.enable`（`lib.mkDefault false`）。`nixosConfigurations.venus-debug`
用 `mkForce` 打开它，并换 `debug = true` 的内核。

| 只在调试版 | 两版都要 | 只在调试版（续） |
|---|---|---|
| `venus-console-diag` + timer（周期打 tty0、追加 `/nix/persistent/venus-diag.log`） | `venus-wifi-power` / `venus-wifi-retry` | `loglevel=8` / `ignore_loglevel` / `oops=panic` / `panic=30` / `sysrq_always_enabled` |
| `venus-net-watch`（30s 写盘） | `venus-serial`（initrd gadget，挂 `sysinit.target`） | `systemd.log_level=debug` / `udev.log_level=debug` |
| `venus-usb-watch` + timer（60s 写盘） | `serial-getty@ttyGS0`（正式版不带 `--autologin root`） | initrd `setsid sh` + `boot.initrd.systemd.emergencyAccess` |
| `venus-probe`（盘上放 probe.sh 就执行） | `venus-pstore-copy`（ramoops → 持久盘，**生产必需**） | `venus-deadman` 自动 dd 回滚 + 重启 |
| `venus-debug-dump` / `venus-debug-journal`(+timer) | `venus-bootdump`（正式版只写概要）、`venus-grow-nix`、`venus-rtc-*` | debug 内核（KGDB / NETCONSOLE / FTRACE / HARDLOCKUP / HUNG_TASK） |

判据：正式版像一个普通 Linux 设备 —— 没有周期诊断、不写无界日志、不改自己的引导分区、
串口要密码。需要"无网无串口也能拿证据"时切调试版。

**红线（2026-11-19 实证）**：`fileSystems."/run/nullfs".enable = lib.mkForce false` 不能删。
fleet 侧（nixos-config）定义了 `nullfsvfs /run/nullfs`，而本板 `boot.extraModulePackages` 被
`mkForce []`，没有 nullfsvfs 模块；删掉这一行，fstab 多一个挂不上的 mount，启动直接死在
early boot（`/nix/persistent` 零写入、无串口、无网，只能人工进 fastboot）。
"本仓库搜不到谁定义它"不等于死配置 —— 它是 fleet 侧定义的。

同类红线：`boot.initrd.availableKernelModules = lib.mkForce [ ]` 也不能删 —— 它挡的是 fleet
塞进来的全量模块集，删掉后 initrd 触发 `modules-shrunk` 构建，在 opi5p 上以
`root module: ahci` 失败，闭包直接产不出来。

## 15. 26.11 写法（已清理）

- `networking.wireless.userControlled`（旧的 `.enable` 后缀 26.11 已 `mkRenamedOptionModule`）。
- 单元排序用 `systemd-udevd.service`；`systemd-udev-settle.service` 在 26.11 不存在。
- `useNetworkd = true` 时不存在 `network-addresses-*` / `network-setup` 单元，别写它们的 enable。
- `services.journald` / `services.logind` 只有 `settings.*` 一种写法（那套 `options ? …` 双分支
  已删）；journald 的值用 `mkDefault`，让 fleet 的 1G/100M 生效。
- initrd 是 systemd-initrd：用 `udev.log_level=debug`、`boot.initrd.systemd.emergencyAccess`，
  不要用 dracut 的 `rd.debug` / `rd.udev.log_level` / `boot.shell_on_fail`。
- `kernel-config-debug` 的符号：`CONFIG_PSTORE_COMPRESS`（不是 `..._DEFLATE_COMPRESS`）、
  `CONFIG_MTD_OOPS`（不是 `MTD_MTDOOPS`）。
- 求值必须零 warning：`nix eval .#nixosConfigurations.venus.config.system.build.toplevel.drvPath`
  不该出现 `evaluation warning: Obsolete option`。

## 16. 存储与槽位（M5 之后）

- **只有一个系统，但有两个可引导槽**：`boot_a` 与 `boot_b` 都写同一份 boot.img，
  `dtbo_a`/`dtbo_b` 都是 24MB 全零。b 槽起不来时 ABL 的失败计数会回落到 a 槽 —— 不必人工按键。
- 写槽位**不需要 fastboot**：`dd if=/nix/persistent/boot-milestone.img of=/dev/disk/by-partlabel/boot_a bs=1M conv=fsync`
  后必须 `head -c <size> /dev/disk/by-partlabel/boot_a | md5sum` 读回校验（ABL 接受 dd 写入的 boot）。
- 分区表：Android 侧 `cust`/`super`/`vbmeta_system_a,b`/`bk010`/`rescue` 已删除，M9 又加了 6 GiB
  加密 swap 分区 `sda29`，`userdata` 为 228.2 GiB。原始表备份在 `~/venus-backup/2026-11-19/table.dump`，可 `sfdisk /dev/sda <` 整体还原。
  **不要再动分区表**；真要动，先备份 `sfdisk -d /dev/sda` 并确认 `getvar partition-size:userdata` 已生效。
- 刷写顺序：**小的先**（boot_a/boot_b），每步之间留 15~40 秒让 UFS flush，最后才刷大分区（userdata）。
  反过来会让 `Writing 'boot_*'` 挂死并把设备留在僵死的 `????????????` fastboot。

## 17. 内核 config 与 x86 主机的对齐原则

## 16.1 iris encoder non-pixel（M19）

上游 7.3.8 的 SM8350 iris 必须套旧 main 的 `0003-arm-smmu-vmid-sharing.patch`、
`0004-iris-sm8350-venc.patch`、`0005-sm8350-dtsi-iris-nonpixel.patch`（`nixos/linux-source.nix`），
否则 `/dev/video1` STREAMON 会因缺 secure non-pixel 上下文（VMID 0x0b/SID 0x2104）触发
TrustZone/CP watchdog 整机硬复位（无 panic/pstore）。已验证补丁后 H.264 编码正常。

- 参考物是 x86 主机实际生效的 config：从 nixos-config 求 `.#nixosConfigurations.<x86 host>.config.boot.kernelPackages.kernel.configfile`
  拿到，或用 `nix build --impure --expr 'with import <nixpkgs> {}; linux_latest.configfile'`。
- **对齐前先在设备上 `zcat /proc/config.gz` 确认真的缺失**，不要只比 config 文件；
  改完也要在设备上核对生成物，而不是只看源码。
- 已知不要照抄的项：`HZ=1000`（桌面取向，手机功耗差）、`PREEMPT_DYNAMIC`（我们已是 full preempt）、
  LTO（1~3% 收益、构建代价大）、`MODULE_SIG`（要配套密钥链）、以及 7000+ 驱动符号。
- zram 在 7.x 需要 `CONFIG_ZRAM_BACKEND_ZSTD` 才算真开；`zramSwap.enable` 在 standalone 是默认 false，
  要显式 `lib.mkDefault (config.swapDevices == [ ])`（与 fleet 的 hardening 组件一致）。

## 18. 远程诊断通道（M5 之后）

- standalone（`nixosConfigurations.venus`）：sshd 在 **22**；fleet（nixos-config）在 **2222**。
  判断当前跑的是哪一个最省事的办法：`ssh -o ConnectTimeout=3 root@192.168.0.68 'readlink -f /run/booted-system'`。
- 串口（Windows COM3）在 stage-2 也活着：`tools/serial.sh "<命令>"`。如果 `Open()` 报"拒绝访问"，
  先 `taskkill /IM powershell.exe /F`（残留的 ser.ps1 会占着端口），再 `Get-CimInstance Win32_Process`
  确认没有 `ser.ps1` 进程；实在不行拔插数据线。
- 注意：**boot.img 里的 `init=` 是写死的**。切了 profile 但没重做 boot.img，设备仍会启动旧闭包
  （实测：profile 指 y7qa61hf、booted 仍是 xi43x42l）。换闭包必须重生成 boot.img 并 dd 两个槽。

## 19. GitHub 访问（超时就走代理）

本网到 GitHub 经常超时（`OpenSSL ... unexpected eof`、`Repository not found` 之类）。可用代理是
V2Ray（`helpers/proxy.nix` 里的 `outboundProxy`）：`socks5h://192.168.0.62:1080`（opi5p），
HTTP 端口 `192.168.0.62:1081`。给 git / nix 用的写法：

```sh
export ALL_PROXY=socks5h://192.168.0.62:1080 https_proxy=socks5h://192.168.0.62:1080 \
       http_proxy=socks5h://192.168.0.62:1080 \
       no_proxy=localhost,127.0.0.1,192.168.0.0/16,198.18.0.0/15
```

`nix flake lock` / `nix eval` 拉 flake input 时同样吃这两个环境变量。私有仓还需要
`~/.config/nix/netrc`（`machine github.com` + token），否则 nix 报
`Failed to fetch git repository`，而同一时刻 `git ls-remote` 用 credential helper 是好的。
