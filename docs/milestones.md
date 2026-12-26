# 里程碑

每个里程碑都以"设备上实测到的现象"为准，附证据位置。里程碑之后不再回退该能力，
也不再用旧方案（例如预编译/冻结内核产物）替代它。

## M1 · 串口攻克（2026-11-13 22:49）

**定义**：26.11 原版（standalone）系统能在本项目的构建流程下正常启动，并且
**USB 串口可用**（Windows 侧出现 `VID_18D1&PID_4EE1` + `COM<n>`，可登录拿到 shell）。
WiFi 未通，不计入本里程碑。

**证据**：

| 项 | 值 |
|---|---|
| 闭包 | `/nix/store/8nbykdyf3cyiwsb6kwjj1h7qgwkkp0h9-nixos-system-venus-26.11.20260914.efe6f07` |
| boot.img | `/tmp/boot-K.img`（43810816 字节，md5 `43ed73b9a8ceb5ed32723c1f0e7c0b34`） |
| DTB | `527c521e5fb792c27608dbfc820f864b`（`dr_mode = "peripheral"`） |
| 日志 | `~/venus-logs/20261113-2257/venus-debug/` |
| 现象 | 22:49:22 `venus-serial-start: UDC=a600000.usb state=configured`；Windows `18D1=2 / COM=1 (COM3)` 连续稳定；串口登录得 `sh-5.3#`；桌面同时起来（journal 有 plasmashell） |

**关键改动**（都是板级模块内的，不是外挂）：

1. `&usb_1_dwc3 { dr_mode = "peripheral"; }`，去掉 `usb-role-switch` 与
   `&usb_1_dwc3_hs` 的 `remote-endpoint`。此前 OTG + pmic_glink 把端口留在
   host/source（`port0: data_role=host`），gadget 永不枚举。
2. gadget 建在 initrd 与 stage-2 共用的一份脚本里，幂等（`rm -f` 后再 `ln -s`，
   configfs 的 `ln -sfn` 不会替换），服务补 `path = [ util-linux coreutils bash ]`。

**遗留**：stage-2 之后串口会掉（initrd 的 gadget 在 switch_root 后失效），
需要 stage-2 强制重建一次（已在 `venus_usb_gadget force` 中实现，待验证）。

**明确废止**：预编译/冻结内核产物不再是本项目的手段。内核一律由
`nixos/kernel.nix` 从 kernel.org 源码 + 本仓库 config/补丁/DTS 构建（交叉编译，
与 nanopi-r5c 同形）。设备上 `/persistent/root/*.img.disabled` 只是历史镜像，
改名为 `.disabled` 以免被任何回滚逻辑使用。

## M2 · 系统升级到 26.11，WiFi 可用（2026-11-18 10:16）

**定义**：设备冷启动进入 NixOS **26.11** standalone，`wlan0` 自动关联目标 AP 并拿到
静态 IPv4 `192.168.0.150`，可 SSH 登录；`ath11k` 加载 WCN6851 hw1.1 固件且无
`MHI_CB_EE_RDDM`。串口不计入本里程碑（见遗留）。

**证据**：

| 项 | 值 |
|---|---|
| 闭包 | `/nix/store/9a8mifabcqijyhz6g30s6ca2rac1h039-nixos-system-venus-26.11.20260914.efe6f07`（初版 kh69hbzs，加固后 9a8mifab） |
| boot.img | `/persistent/boot-milestone.img`（44298240 字节，md5 `70e14e69afb887b924b2f9aba02f0110`） |
| DTB | `527c521e5fb792c27608dbfc820f864b` |
| 实测 | 冷启动 2/2：41 秒 ping 通；`wlan0 UP 192.168.0.150/24`；SSID `moli-1004-backup`；rx/tx `2401.9 MBit/s 160MHz HE-MCS 11 HE-NSS 2`，signal -14 dBm；`ath11k_pci … wcn6855 hw1.1`，`fw_version 0x11008104`（WLAN.HSP.1.1.c3-00260）；`journalctl -b \| grep -c pcie` = 24；`MHI_CB_EE_RDDM` = 0；`systemctl --failed` = 0 |

**关键改动（三条，都是根因级）**：

1. **`systemd-networkd` 每个 link 只用一个 `.network` 文件**。此前 MAC 放在
   `10-wlan0.network`、静态 IPv4 放在 `20-wlan0.network`，networkd 只应用了前者：
   `wlan0: Configuring with /etc/systemd/network/10-wlan0.network.`（之后再无 20 的任何一行），
   于是只有 IPv6、没有 `192.168.0.150`，表现为"ping 不通、SSH 上不去"。而
   `wpa_supplicant` 其实早已关联成功：`wlan0: CTRL-EVENT-CONNECTED … completed`。
   修法：MAC 合进 `20-wlan0.network`，删除 `10-wlan0.network`。
2. **关掉 `venus.debug.enable`**：它往 cmdline 注入 `rd.debug` + `loglevel=8` +
   `systemd.log_level=debug` + `journald.forward_to_console` + `oops=panic` + `panic=30`，
   在唯一 115200 串口上等于把启动拖成分钟级，并把任何 oops 变成致命 panic。
3. **initrd 不再自己挂 rootfs**：为取证加的 `mount -o ro /dev/disk/by-label/nixos /mnt`
   永不 umount，是 switch-root 失败的已知来源；已删除，并给 `venus-serial` 加
   `TimeoutStartSec=25`、把等 `ttyGS0` 从 20s 压到 5s。

顺带修掉的真 bug：`venus-deadman` 因 unit-script 的 `set -e` 与
`grep -c` 零匹配返回 1，**每次都在启动同一秒失败**，所以从未能自动回滚
（这是本轮之前反复需要人工进 fastboot 的直接原因）。修法：`grep -c … || true`。

**回滚策略（单槽单系统，2026-11-18 起）**：

- 只有 26.11，不再保留 25.05 作为回退目标。`boot_a` 不再使用。
- 里程碑镜像固定为 `/persistent/boot-milestone.img`（md5 `70e14e69afb887b924b2f9aba02f0110`），
  对应闭包记在 `/persistent/boot-milestone.closure`（deadman 用它判断"当前是否已是里程碑"）。
- `venus-deadman` 连续 3 次（每 90 秒）判定「无 IPv4 且 UDC 未 configured」时，先把当前
  `boot_b` 存成 `/persistent/boot-lastbad.img`，再回写里程碑镜像并重启；最多 3 次。

**里程碑之后的两处加固（2026-11-18，均已实测）**：

1. **WiFi 钉死 BSSID**：`networking.wireless.networks = { }` + `extraConfig` 单一 network 块
   （`bssid=be:fc:e7:9e:e8:d5`、`scan_freq=5180`）。原因：nixpkgs 会为同一 SSID 生成两条块
   （一条含 SAE/FT-SAE），叠加 `pmf=1`；实测出现
   `wlan0: authenticate with …:d5`（成功）后一直黏在 `…:d4` 上认证失败，
   表现为"WiFi 时好时坏"。
2. **deadman 的 IPv4 检测修正**：原来用 `ip -4 -br addr show | grep -c 'inet '`，
   而 `-br` 输出里没有 "inet" 字样（形如 `wlan0 UP 192.168.0.150/24`），于是恒判为"无网"，
   每 4~5 分钟自动回滚重启一次 —— **这是当天反复"失联"的主因**。
   改为 `ip -4 addr show dev wlan0 | grep -c 'inet '` 后实测
   `deadman: check 1/3 ip4=1`，uptime 13 分钟仍在线。

**遗留**：

- USB ACM 串口在 switch-root 后 `UDC` 落回 `default`，主机不再配置设备；
  拔插数据线也不恢复（设备侧 `current_speed=high-speed` 说明链路正常，
  是 PVE 没把该 USB 设备直通回 `MOLI-VM`）。串口不再是主通道，不计入本里程碑。
- OTG（USB 口外接键鼠）**已放弃**（2026-11-18）：
  1. `dr_mode = "host"` 单独改是可行的 —— 实测 xHCI 正常起来（`lsusb` 有 USB2/USB3
     两个 root hub），WiFi 与启动均不受影响。
  2. 但端口要对外供 5V 必须驱动 `pm8350_gpios 8`（vendor `xiaomi-sm8350-common.dtsi`
     的 `vbus-out-gpio`）。一旦常开供电、同时接着 PC，就是两端对顶；
     实测结果是黑屏、USB 全无、需人工进 fastboot。
  3. 用户明确不接受烧机风险，因此 OTG 整项放弃，仓库与设备均回到 `dr_mode = "peripheral"`
     （里程碑镜像 70e14e69…）。不再尝试该方向。

---

# M3 — fleet 文件系统布局（tmpfs / + btrfs /nix）+ WiFi 恢复 + 串口在 stage-2 存活

**日期**：2026-11-19
**闭包**：`3rp120jslmjzwf7nr256wf19haadgjs2-nixos-system-venus-26.11.20260914.efe6f07`
**boot.img md5**：`dad167af087c9d9cc5d59e97b033e324`（45772800 字节，= `/nix/persistent/boot-milestone.img`）
**DTB md5**：`527c521e5fb792c27608dbfc820f864b`（与 M1/M2 同一份，120626 字节）
**日志**：`~/venus-logs/20261119-1600/persistent/`（rsync 自设备 `/nix/persistent`），
设备侧 `/nix/persistent/venus-debug/journal-b.log`、`venus-diag.log`、`venus-dmesg.log`

## 定义

与 fleet 其它主机（opi5p / nanopi-r5c）完全同构的文件系统布局：`/` 是 tmpfs，
`/nix` 是独立 btrfs（label `NIXOS_NIX`，`compress-force=zstd` + `autodefrag`），
持久化数据在 `/nix/persistent`；userdata 分区 224G，首次启动用 `btrfs filesystem resize max` 扩容。

## 冷启动实测（2026-11-19 15:57 起）

| 判据 | 实测 |
|---|---|
| `/run/current-system` = `/run/booted-system` | 都是 `3rp120js…` |
| `/` | `tmpfs rw,nosuid,nodev,relatime,size=9098648k,mode=755` |
| `/nix` | `/dev/sda34 btrfs rw,nosuid,nodev,relatime,compress-force=zstd:3,ssd,discard=async,space_cache=v2,autodefrag` |
| `/nix` 容量 | `225G 3.5G 221G 2%`（`btrfs filesystem usage` → Device size 224.58GiB） |
| WiFi | `wlan0 UP 192.168.0.68/24`；`iw link` → SSID `moli-1004-backup`、freq 5300.0、signal -31 dBm、rx 2401.9 MBit/s 160MHz HE-MCS11 NSS2 |
| `systemctl --failed` | 0 |
| 串口 | `/sys/class/udc/*/state` = `configured`、`/dev/ttyGS0` 存在、Windows `COM3` 可用（**stage-2 也活着**） |
| `ath11k` | `wcn6855 hw1.1`、`fw_version 0x11008104`；dmesg 里 `MHI_CB_EE_RDDM` = 0 |
| PCIe | dmesg 里 `qcom-pcie` 17 行 |

## 关键改动

1. **cmdline 必须含 `root=fstab`**（`tools/boot-img.sh` 内置）。缺它时 systemd-initrd 不知道
   root 是谁，`initrd-fstab` 里的 `/`(tmpfs)、`/nix`(btrfs) 都不会生成 sysroot 挂载单元，
   `initrd-find-nixos-closure` 失败 → `initrd.target` 的 `OnFailure=emergency.target`
   (`replace-irreversibly`) 把 `venus-serial.service` 一起取消 → 无网、无串口、零日志。
2. **WiFi 不再钉 `scan_freq`**：AP 已从 ch36(5180) 换到 ch60(5300)，钉死频率导致永远扫不到该 BSS。
   保留 `bssid=be:fc:e7:9e:e8:d5`。
3. **`psk` 更正**：仓库里原来的 25 字符值与 AP 实际密码不符（`WPA: 4-Way Handshake failed -
   pre-shared key may be incorrect` / `WRONG_KEY`），以能连上的机器上 NetworkManager 的值为准。
4. **`/persistent` → `/nix/persistent`**（全仓 39 处）：tmpfs 根上写 `/persistent` 等于写内存。
   initrd 阶段的落盘同时修掉了 `[ -d "VLOGDIR:-/nonexistent" ]` 少写 `$` 的死代码（以前从没落过盘）。
5. **`venus-grow-nix` 改用 `btrfs filesystem resize max /nix`**（原来写 `resize2fs`，对 btrfs 无效）。
6. 新增 `venus-console-diag`（timer，40s 起每 120s）：把 `ip -br addr` / `iw link` /
   `systemctl --failed` / wifi 相关 dmesg 打到 `tty0`（手机屏幕）并追加到
   `/nix/persistent/venus-diag.log` —— 这是"无网无串口"时唯一还活着的通道。

## 部署方式（不再需要 fastboot）

```sh
nix copy --to ssh://root@192.168.0.68 <closure>
scp <boot.img> root@192.168.0.68:/nix/persistent/
ssh root@192.168.0.68 'dd if=/nix/persistent/<boot.img> of=/dev/disk/by-partlabel/boot_b bs=1M conv=fsync'
ssh root@192.168.0.68 'nix-env -p /nix/var/nix/profiles/system --set <closure>'
ssh root@192.168.0.68 'systemctl reboot'
# 读回校验：head -c <boot.img 大小> /dev/disk/by-partlabel/boot_b | md5sum
```

## 里程碑之后

- deadman 的回滚目标已更新为 M3（`boot-milestone.img` = `c04066f9…`，
  `boot-milestone.closure` = `3rp120js…`），且 M3 之前的镜像 `70e14e69…` 已不是当前布局。

## M3 最终版本（2026-11-19 16:06 二次冷启动验收）

首次验收后删掉了历史遗留的坏单元覆盖（`systemd.services."wpa_supplicant-wlan0"` 只设
`ProcSubset`/`ProtectProc`，生成的单元没有 `ExecStart`，systemd 261 直接拒载：
`Service has no ExecStart=, ExecStop=, or SuccessAction=. Refusing.`），重新构建并再次冷启动验收：

- 闭包 `3rp120jslmjzwf7nr256wf19haadgjs2-…`，boot.img md5 `dad167af087c9d9cc5d59e97b033e324`
- 实测：`wlan0 UP 192.168.0.68/24`、`systemctl --failed` = 0、
  `systemctl list-unit-files | grep -c wpa_supplicant-wlan0` = 0、
  `udc=configured` + `/dev/ttyGS0` 存在、`MHI_CB_EE_RDDM` = 0、`wpa_supplicant.service` active
- `/nix/persistent/boot-milestone.img` 与该闭包 `.closure` 已同步为这一版（先验收后更新）

---

# M4 — fleet 版跑通（nixos-config 的 `nixosConfigurations.venus` 在真机上起来）

**日期**：2026-11-19（17:24 首次跑通；19:00 更新为调试/正式拆分版）
**闭包**：`zybiwskqdb06xx8my3y67700yc1c0pw8-nixos-system-venus-26.11pre1122823.04906337b6d5`
**boot.img md5**：`9f9387fdb8cc34d75cb005acf8943de8`（40116224 字节）
**DTB md5**：`527c521e5fb792c27608dbfc820f864b`
**构建命令**（在 `nixos-config` 里，用本地两个仓覆盖远端）：

```sh
nix build .#nixosConfigurations.venus.config.system.build.toplevel \
  --override-input venus-mainline path:../venus-mainline \
  --override-input secrets path:../nixos-secrets
```

## 定义

`nixos-config` 里的 fleet 角色（`hosts/venus`，index 113、`home-lan` interconnect
`192.168.0.68`、zerotier `447c5027d6`、`server` tag、`firewalled = true`）能在这台手机上
完整跑起来：LT interconnect、zerotier、powerdns/coredns、wgmesh 全部就位，WiFi 由 sops 提供口令。

## 冷启动实测（17:24 刷入后重启）

| 判据 | 实测 |
|---|---|
| booted | `i85wnar0syxm…-26.11pre1122823.04906337b6d5` |
| `/` | `tmpfs rw,nosuid,nodev,relatime,size=9098648k,mode=755` |
| `/nix` | `/dev/sda34 btrfs rw,…,compress-force=zstd:3,ssd,discard=async,space_cache=v2,autodefrag,subvolid=5`；`225G 5.2G 219G 3%` |
| WiFi | `wlan0 UP 192.168.0.68/24`；SSID `moli-1004-backup`、freq 5300.0、signal -32 dBm、2401.9 MBit/s 160MHz HE-MCS11 NSS2 |
| sops | `sops-install-secrets` **active**，`/run/secrets -> /run/secrets.d/1` |
| WiFi 单元 | `wpa_supplicant-wlan0.service` active |
| LT / zerotier | `zttalxbxtu 198.18.0.113/24`；`zerotier-cli info` → `200 info 2991e03d81 1.16.0 ONLINE` |
| ath11k | `MHI_CB_EE_RDDM` 0；`qcom-pcie` 17 行；`wmi command` 超时 0 次 |
| SSH | **端口 2222**（fleet 约定，不是 22） |
| failed units | `knot.service`、`nginx.service` —— 都因为 `/nix/sync-servers/{ltnet-zones,acme}` 不存在（fleet 侧 sync-servers 内容，非本移植问题） |
| 串口 | `udc` = `not attached`（fleet 关掉了 `venus-usb-keepalive`；initrd 里的 gadget 在这一版没绑上，见"遗留"） |

## 关键改动（三处，缺一不可）

1. **secrets 身份对齐**（`nixos-config/hosts/venus/host.nix` + `nixos-secrets/.sops.yaml`）：
   设备 host key 换成新机生成的那把（`age1wnuv9fam…`），9 个 venus 实际用到的 yaml 跑
   `sops updatekeys`。之前设备是"重装后新 key"，而 `.sops.yaml` 里还是旧的
   `age1qxazsz5…`，于是 `sops-install-secrets` 报
   `Error getting data key: 0 successful groups required, got 0`，WiFi 完全没口令。
2. **WiFi 单元必须放开 `/proc` 子集**：nixpkgs 的 wpa_supplicant 模板 + `lantian.harden`
   默认档（mkOptionDefault，优先级低于模板）叠加后 `ProcSubset=pid`，该单元起 mount
   namespace 时直接失败：
   ```
   wpa_supplicant-wlan0.service: Failed to set up mount namespacing:
     /proc/sys/net: No such file or directory
   Main process exited, code=exited, status=226/NAMESPACE
   ```
   `venus-fleet.nix` 里对该单元 `ProcSubset = mkForce "all"`、`ProtectProc = mkForce "default"`。
3. **boot.img 的 cmdline 必须带板级三条**：fleet 闭包的 `kernel-params` 里没有
   `regulator_ignore_unused pd_ignore_unused clk_ignore_unused`。缺它们时固件加载成功
   （`fw_version 0x11008104` 正常），但 40 秒后
   `ath11k_pci: wmi command 12291 timeout` / `failed to send WMI_SCAN_CHAN_LIST cmd`，
   `wlan0` 永远 DOWN。`tools/boot-img.sh --from-kernel-params` 现在以闭包自带的
   `kernel-params` 为底、去重并裁掉无关键（`vt.default_*` 等会把 512 字节主字段撑爆），
   再补回这三条。

## M4 更新（19:00）：调试/正式拆分 + 26.11 写法清理

- 正式版不再有任何常驻诊断定时器（console-diag / net-watch / usb-watch / probe 全部只在
  `venus.debug.enable = true` 时存在）；串口 getty 不再 `--autologin root`；initrd 不再起
  `setsid sh`；`venus-deadman` 在正式版只取证（存 `boot-lastbad.img`）不 dd 不改引导、不重启。
- 反过来，`venus-pstore-copy`（ramoops → 持久盘）从调试版移进正式版：生产里 pstore 有写入
  却没人搬运，崩溃现场会随内存丢失。
- 26.11 写法：`networking.wireless.userControlled`（原名带 `.enable`，26.11 已 mkRenamed）、
  `after = systemd-udevd.service`（`systemd-udev-settle.service` 已不存在）、journald/logind
  只留 `settings.*`、调试版用 `udev.log_level=debug` + `boot.initrd.systemd.emergencyAccess`
  取代 dracut 的 `rd.debug`/`boot.shell_on_fail`、`kernel-config-debug` 里
  `PSTORE_DEFLATE_COMPRESS→PSTORE_COMPRESS` 与 `MTD_MTDOOPS→MTD_OOPS`。求值 warning 归零。
- **踩坑记录（重要）**：把 `fileSystems."/run/nullfs".enable = lib.mkForce false` 当"死配置"
  删掉后，fleet 侧定义的 `nullfsvfs /run/nullfs` 进了 fstab，而本板内核没有 nullfsvfs 模块
  （`boot.extraModulePackages` 被 mkForce 成 []），18:12 那次启动直接死在 early boot：
  `/nix/persistent` 一个字都没写、无串口、无网，只能人工进 fastboot。判据：失败闭包与已验收
  闭包的 `/etc/fstab` **只差这一个 mount 条目**。已恢复并加了长注释。
- 19:00 验收（闭包 `zybiwskq…` / boot.img `9f9387fd…`）：`wlan0 UP 192.168.0.68/24`（freq 5300、
  -31 dBm）、`/nix` 225G（用 5.3G）、调试单元 0 个、`venus-pstore-copy` success、
  `MHI_CB_EE_RDDM` 0、`wmi command` 超时 0、`systemctl --failed` 只有 knot（缺 /nix/sync-servers）。

## 遗留

- **fleet 下串口不可用**：`udc = not attached`。fleet 角色故意关掉了 `venus-usb-keepalive`
  （nixos-config 的 hardening 策略要求 gadget 服务带 hardening+confinement），而 initrd 里的
  `venus-serial`（已改挂 `sysinit.target`）在这一版仍未把 gadget 绑上，日志也没有落盘
  （落盘段落以 `/dev/ttyGS0` 存在为前提）。WiFi 通道已稳定，暂不阻塞；要恢复串口需要
  在 `venus-fleet.nix` 里给 gadget 服务补 hardening 配置后重新启用 keepalive。
- `knot.service` / `nginx.service` 需要 `/nix/sync-servers/*`，属于 fleet 侧的同步内容，
  与本移植无关（同样在其它 fleet 主机上依赖同步任务）。

## M5（2026-11-19 21:50）：单槽单系统 → 234.24G 满盘 + A/B 双槽 + 内核对齐 x86 主机

**闭包** `y7qa61hf7vnizzrr1aick1lkp63mk8y0-nixos-system-venus-26.11.20260914.efe6f07`
**boot.img** `b88768186beb06eb924695ff7e9123d1`（45912064 字节，= `/nix/persistent/boot-milestone.img`）
同时写入 **boot_a 与 boot_b**（读回 md5 一致），dtbo_a/dtbo_b 均为 24MB 全零（`77377273…`）。

### 存储扩容（不再需要第二个系统）
- 删掉 Android 侧大分区：`cust`(1G)、`super`(8.5G)、`vbmeta_system_a/b`、`bk010`、`rescue`，
  把 `userdata` 从 LBA 2785280 前移到 253952，终点不变 → **224.6 GiB → 234.24 GiB**。
- 盘上 GPT 直接验证（`dd` 读 entries，绕过内核）：只剩 `exaid`/`persist`/`userdata` 等，`cust`/`super`/`rescue` 已不在。
- 原始表备份：`~/venus-backup/2026-11-19/table.dump`（`sfdisk /dev/sda < table.dump` 可整体还原）。
- 结果：`df -h /nix` = **235G 总 / 229G 可用**，`btrfs Device size 234.24GiB`。

### A/B 双槽（关键：不用 fastboot 就能冗余）
- `boot_a` = `boot_b` = 同一 boot.img，`dtbo_a` = `dtbo_b` = 全零。
- 全部通过 **SSH + dd** 完成（ABL 接受 dd 写入的 boot，deadman 一直这么干）：
  `dd if=/nix/persistent/boot-milestone.img of=/dev/disk/by-partlabel/boot_a bs=1M conv=fsync`
  然后 `head -c <size> /dev/disk/by-partlabel/boot_a | md5sum` 读回校验。
- 意义：b 槽起不来时 ABL 的失败计数会回落到 a 槽，不再需要人工按电源键进 fastboot。

### 内核：与 fleet x86 主机（cachyos/LTO）配置审计后的对齐
参考物 = x86 主机实际用的 `/nix/store/bknvzyp6j…-linux-config-7.3.4`（11409 符号）与我们的
`nixos/kernel-config`（7126 符号）逐符号对比，并且**每条都在设备 `zcat /proc/config.gz` 上确认过缺失**：
- zram 后端整组（`ZRAM_BACKEND_{842,DEFLATE,LZ4,LZ4HC,LZO,ZSTD}`、`ZRAM_DEF_COMP_ZSTD`、
  `ZRAM_WRITEBACK`、`ZRAM_MULTI_COMP`、`ZSWAP`、`ZSWAP_COMPRESSOR_DEFAULT_ZSTD`）
- LSM：`SECURITY_YAMA`、`SECURITY_LANDLOCK`、`SECURITY_LOCKDOWN_LSM`、`SECURITY_DMESG_RESTRICT`
- 加固/工具：`SLAB_FREELIST_HARDENED`、`NETLABEL`、`CGROUP_NET_PRIO`、`USERFAULTFD`
- 文件系统：`BTRFS_FS_POSIX_ACL`、`SQUASHFS_XZ`、`NFS_FS`、`CIFS`、`EXFAT_FS`、`NTFS3_FS`、`ISO9660_FS`
- 块层：`DM_CRYPT`、`DM_VERITY`、`DM_INTEGRITY`、`CRYPTO_LZ4HC`、`LZ4HC_COMPRESS`
故意不抄的：`HZ=1000`（桌面取向，手机会多 750 次/秒定时器中断）、`PREEMPT_DYNAMIC`（我们已是
full preempt）、LTO（收益 1~3%，构建代价大）、x86 专属与驱动类 7000+ 符号。
`sched_ext`（`SCHED_CLASS_EXT`）有价值但按计划延后，先拿干净基线。

**实测（本机，闭包 y7qa61hf）**：
| 判据 | 结果 |
|---|---|
| zram | `/dev/zram0 zstd 10.8G`，`comp_algorithm` = `lzo-rle lzo lz4 lz4hc [zstd] deflate 842`（之前只有 `lzo`，5.42G） |
| LSM | `/sys/kernel/security/lsm` = `capability,landlock,yama`（之前只有 `capability`）；`yama/ptrace_scope`=1 存在 |
| ACL | `/nix` 上 `setfacl` 生效（`user:venus:rw-`），btrfs 挂载含 `acl` |
| 容量 | `df -h /nix` = 235G 总 / 229G 可用 |
| WiFi / failed | `wlan0 UP 192.168.0.68/24`；`systemctl --failed` = 0 |

### 顺带修掉的两个真 bug
1. **`venus-serial` ordering cycle**：`wantedBy=[sysinit.target]` 与 `before=[sysinit.target]` 同指一个
   target → systemd 删任务 → initrd 从未建 gadget（fleet 每次 `udc=not attached` 的根因）。
   去掉 `before` 后，串口在 stage-2 可用（本次通过串口取到 `id`/`uname` 即证据）。
2. **initrd 免密 shell 改为按 cmdline 开关** `venus.shell=1`（`tools/boot-img.sh --shell`），
   不再绑定 debug 内核。

### 一条操作教训（写进流程）
大分区 `fastboot flash userdata` 成功后，**不要立刻在同一块 UFS 的另一个 LUN 上 flash**：
`Writing 'boot_b'`/`'boot_a'` 会挂死到超时，并把设备留在僵死的 `????????????` fastboot（需人工重启）。
正确顺序：小的先（boot_a/b），每步之间留 15~40 秒让 UFS flush，最后再刷大分区。

## v1.0（2026-11-19 22:20）—— 正式版定版

**闭包** `hhaprh9rsw4jdxbhfny3nkrag67czirk-nixos-system-venus-26.11.20260914.efe6f07`
**boot.img** `b9c62ecc9e0bdd2dc49e88c5504178b5`（45973504 字节）
`boot_a` 与 `boot_b` 同镜像（读回 md5 一致），`dtbo_a`/`dtbo_b` 全零。

v1.0 = M3（WiFi/串口/26.11）+ M4（fleet 布局、调试/正式拆分）+ M5（234.24G 满盘、A/B 双槽、
zram zstd）+ 本版的内存与回收调优。

**本版新增（内存）**：
| 项 | 值 | 依据 |
|---|---|---|
| `CONFIG_LRU_GEN` + `LRU_GEN_ENABLED` | 开（`/sys/kernel/mm/lru_gen/enabled` = `0x0003`） | Google 报告 Android 上 OOM kill -18%、启动更快、kswapd CPU 更低；Android 14 GKI 默认开。LSFMM 2026 也记录了它在 Android 上的副作用，故保留运行期开关 |
| `vm.swappiness` | 180 | 内核文档：内存内 swap 可远超 60；ArchWiki/Pop!\_OS 取值 |
| `vm.page-cluster` | 0 | zram 无寻道，预读只会白解压（默认 3 = 一次 8 页） |
| `vm.watermark_scale_factor` / `watermark_boost_factor` | 125 / 0 | 同上，避免突发 reclaim 抖动 |
| `kernel.dmesg_restrict` / `yama.ptrace_scope` / `kexec_load_disabled` / `nmi_watchdog` / `oom_kill_allocating_task` | 1 / 1 / 1 / 0 / 1 | 与 fleet 各主机一致 |
| THP | `always → madvise` | Android/Google 的默认；`always` 会让 khugepaged 撑大 RSS 并制造延迟尖刺 |

**物理内存结论（回答"还能不能要更多"）**：`MemTotal` = 10.84 GiB，内核看到 11.86 GiB，
差 1.04 GiB 全是 `reserved-memory`（DT 合计 697 MiB：`0x8f000000` 256M、`0xd8800000` 160M、
`0x80c00000` 70M…）+ CMA 32 MiB，都是 TZ/hyp/ADSP/modem/splash 的固件自留区。
唯一名义可回收的是 `cont_splash`/`framebuffer` 的 35 MiB（0.3%），按"早期启动不碰显示"的红线不动。
结论：物理内存没有可捡的，能提升的是"可用量"（zram 有效容量 + 回收策略）。

**实测（本机，闭包 hhaprh9r）**：`swappiness=180 page-cluster=0 wsf=125 wbf=0`、
`dmesg_restrict=1 yama=1`、`MGLRU enabled=0x0003`、`THP=always [madvise] never`、
`zram zstd 10.8G`、`wlan0 UP 192.168.0.68/24`、`systemctl --failed` = 0。

### 两个求值坑（写下来免得再踩）
1. `boot.kernel.sysctl = lib.mkDefault { … };` **整块会被吞掉**（求值后一个键都不出现），必须逐键写。
2. sysctl 每个 key 是 unique-merge，nixpkgs 已经 `mkDefault` 定义过的键（如 `kernel.kptr_restrict`）
   不能再定义一次，否则 `error: The option … is defined multiple times`。
   逐键 + 只在非 fleet 构建生效（`options ? lantian` 取反），避免与 fleet 的 kernel.nix 撞车。

# M6 · GPU（Adreno 660）跑起来（2026-11-21）

**定义**：stage-2 载入 Adreno 固件，`/dev/dri/renderD128` 上能跑真实渲染循环并出分，
且显示/WiFi/串口不回退。

| 项 | 值 |
|---|---|
| 闭包 | `/nix/store/i92ci8lcb68pnhgwgs6928y4pmalpp9x-nixos-system-venus-26.11pre1122823.04906337b6d5` |
| boot.img | `7cc56d7dca7109948e5106f7d74a178b`（39796736 字节，boot_a 与 boot_b 同一份，读回校验通过） |
| DTB | `51c4f6dd3d4cbfc5e95e86a30464dbf2`（仅改 `&gpu_zap_shader` 的 `firmware-name`；上一份 `527c521e5fb792c27608dbfc820f864b`） |
| 回滚镜像 | `out/boot-prev.img` = 改动前设备上的 boot_b 整份，md5 `6f33dd3a3a1eb2a69fd680ba9757e33a` |
| 证据 | `dmesg`: `loaded qcom/a660_sqe.fw from new location` / `loaded qcom/a660_gmu.bin` / `[drm] Loaded GMU firmware v3.1.8`，无 `gpu hw init failed`；`/dev/dri/{card1,renderD128}`；`vulkaninfo --summary` → `deviceName = Turnip Adreno (TM) 660` / `Mesa 26.3.0`；`glmark2-es2-drm -b :duration=1` → **Score 188**（多数场景 190~230 FPS，terrain/refract 19~28） |
| 同时保持 | `card1-DSI-1` connected/enabled、背光 128/255、`wlan0 UP 192.168.0.68/24`（ch60 5300）、`systemctl --failed`=0、`/dev/ttyGS0` 与 `a600000.usb` 绑定 |

**关键改动**（三条缺一条 GPU 就起不来）：

1. 固件必须装在 `lib/firmware/qcom/`：`a660_sqe.fw`、`a660_gmu.bin`、`a660_zap.{mdt,b00,b01,b02}`。
   上游 linux-firmware 只有 sqe/gmu（还是 `.zst`），a660 的 zap 得从 vendor 分区取，
   现在随仓库进 git（约 120KB，`.gitignore` 只放行 `qcom/a660_*`）。
2. `msm` 不在 initrd 里加载。cmdline 的 `firmware_class.path=/run/current-system/firmware`
   是 stage-2 才建立的符号链接，initrd 里既没有它也没有 `/lib/firmware`，于是
   `[4.78] Direct firmware load for qcom/a660_sqe.fw failed with error -2` 且不重试；
   显示照样起来（DPU 不依赖 GPU 固件），所以过去一直以为"GPU 没驱动"。
   改到 `boot.kernelModules`，fleet 侧用 `mkForce [ "msm" "panel-xiaomi-venus-k2" ]`
   （仍是白名单，挡住 fleet 组件塞进来的整批模块）。initrd 里不再有 `msm.ko`（已核对）。
3. DTS 的 `&gpu_zap_shader` 写全路径：`firmware-name = "qcom/a660_zap.mdt"`。
   adreno 读到这个属性后直接 `request_firmware_direct()`，不走 `adreno_request_fw()` 的
   qcom/→legacy 兼容逻辑；写裸名会去 `/lib/firmware/a660_zap.mdt` 找 → `Unable to load
   a660_zap.mdt` → `gpu hw init failed: -2` → GMU OOB 超时。

**部署路径**：`tools/deploy.sh <closure> --boot-img <img>`（现在同时写 boot_b 与 boot_a 并各自
读回校验；`VENUS_PORT=2222` 走 fleet 的 sshd）。闭包只改了固件与模块加载时机，
`initrd`/`kernel` 未变以外的六件套 md5 见上表。

## M7（2026-11-22 13:46）：boot.img 进闭包 + 激活时自动写两个槽（不用再手工刷机）

**定义**：`switch-to-configuration`（fleet 的 `colmena apply`）跑完后，boot_a/boot_b 里已经是
本次闭包的镜像，内核 / initrd / DTB / cmdline 变更不再需要任何手工 dd；同一份镜像重复激活
则跳过。用户态变更（服务、包、配置、固件、文档）**完全不再触发内核重编**，也就不再触发刷机。

| 项 | 值 |
|---|---|
| 闭包 | `/nix/store/3mfcjjfp63gz46z5rqnq8298q2fmzjvf-nixos-system-venus-26.11pre1122823.04906337b6d5` |
| boot.img | `2aec00a2719c31577f2a35faa6746b4b`（39809024 字节，两个槽读回校验一致） |
| 证据 | `/nix/persistent/venus-boot-sync.log`：`writing boot_b: 39809024 bytes, was a33773d2…, want 2aec00a2…` → `boot_b verified 2aec00a2…` → `boot_a verified 2aec00a2…` → `boot partitions synced`；随后一次激活 `boot_b already 2aec00a2…` |
| 重启后 | `readlink -f /run/booted-system` = 上述闭包；GPU `loaded GMU firmware v3.1.8`、`/dev/dri/renderD128`；`wlan0 UP 192.168.0.68/24`；`/dev/ttyGS0` + `serial-getty@ttyGS0` active；`systemctl --failed` = 0 |
| 回滚 | 被覆盖前的 boot_b 整份在设备 `/nix/persistent/boot-replaced.img`；上一轮验证过的镜像在主机 `out/boot-final.img`（`73f3329e0733b62d12f08c2374bf2421`） |

**关键改动**：

1. `nixos/linux-source.nix`：内核版本/源码/patchset/patchedSrc 的唯一来源。patchset 的输入
   改成 `filterSource(kernel/venus) + writeText(补丁脚本)`，`kernel-config` 也走 `readFile +
   writeText`。此前这些是 flake 源码树里的路径，**任何一个提交都会改内核 derivation**
   （2026-11-21 实证：提交 7 个 a660 固件 → 内核重编 5 分钟 → boot.img md5 变 → 重新刷机）。
2. `nixos/boot-image.nix`：构建期组出 `$closure/venus-boot.img`。DTB 从 `patchedSrc` 里就地
   cpp+dtc 编；cmdline 由 `boot.kernelParams` 过滤/去重/补回板级三条得到。
3. `nixos/boot-sync.nix`：抄 postmarketOS `boot-deploy` 的思路（`findfs PARTLABEL` + `dd` +
   写前写后 md5）在 activation 里写两个槽，先 b 后 a，各自读回校验；一个开机 oneshot 兜底。
4. `tools/mkbootimg/`：vendor AOSP mkbootimg（`d2bb0af5ba6d3198a3e99529c97eda1be0b5a093`），
   构建期与 `tools/boot-img.sh` 共用同一份，避免两套拼装逻辑各自漂移。

**同源验证**（关键，否则"自动刷"等于把不确定性搬进 activation）：

- 同一闭包两条路径产出**字节相同**的镜像：`$closure/venus-boot.img` 与
  `tools/boot-img.sh <closure> --dtb <dtb> --init … --from-kernel-params` 都是
  `0112be1de680c681887af76b438213c7`；header 全字段、kernel/ramdisk/dtb 的 sha1、cmdline、
  extra_cmdline 逐项比对一致。
- Nix 里 cpp+dtc 编出的 DTB 与内核 kbuild 产物逐字节一致：91603 字节，
  md5 `51c4f6dd3d4cbfc5e95e86a30464dbf2`（= 上一轮实际部署验收的那份）。

**踩到的两个坑**（已修，都留了日志原句）：

- GNU `stat -c %s` 是 lstat，不跟随符号链接；闭包里的 `venus-boot.img` 是 `ln -s`，
  于是读到 58 字节 → `image too small (58 bytes), skip`。改用 `stat -L`。
- 第一次 `colmena apply` 在 "Activating system profile" 后报 `Could not acquire lock`
  （exit 11），profile 已切但激活步骤失败；同一份闭包手动
  `switch-to-configuration switch` 返回 0，再跑一次 colmena 就 `Activation successful`。
  属两次激活重叠，不是配置错误。

## M8（2026-12-01 19:32）：内核打开 v4/v6 策略路由

**症状**：12-01 15:19 fleet 部署（`colmena apply`，用户态改动 + 版本头 27.05pre）后 venus 断网
2h39m：`frp-frpc-tencent-cn`/`-zcc` 各重启 355/356 次、`podman-pterodactyl-wings` 290 次、
`panel` 卡在 `Waiting for database connection`。

**根因**：`kernel-config` 里 `# CONFIG_IP_ADVANCED_ROUTER is not set`，设备上 `ip rule` 直接返回
`Operation not supported`。`systemd-networkd` 给每个 wgmesh peer 建的 `0/0`（本应进表
10113–10134）因此全部落进 `main`，把 `default via 192.168.0.1 dev wlan0` 挤到最后：

- 互联网流量走 `default dev wgmeshNNN` 进没建链的隧道 → 全黑洞；
- WireGuard 发往 peer 公网端点的握手回包也被同一条默认路由吸进隧道，握手永远完不成，
  表现为 `latest handshake 2h39m ago`、`transfer` 只涨发送不涨接收。

同网段对比：chromebox/greencloud/opi5p 的 `main` 都只有 1 条 `default`，wgmesh 的 `0/0` 全在
`table 101xx`；venus 是唯一把 10 条 `default dev wgmeshNNN` 摊在 `main` 里的主机。

**改动**（唯一变量，commit `96243a3`）：`nixos/kernel-config`

- `CONFIG_IP_ADVANCED_ROUTER=y`
- `CONFIG_IP_MULTIPLE_TABLES=y`
- `CONFIG_IPV6_MULTIPLE_TABLES=y`（wgmesh 同时建 `::/0`，同一条道理）

与 nixpkgs common-config 的 `networking` 组对齐。

| 项 | 值 |
|---|---|
| 旧闭包 / boot.img | `a6v2ws2f…` / `c2c2fd355d5ecc84a9cf706304d590ed` |
| 新闭包 / boot.img | `dqizhvz317w37snai9a0af92gvp7xjwp-nixos-system-venus-27.05pre1131287.78cc855faf43` / `a68ebb02ca051690fd05667d4495e5f0` |
| 内核 | `j3s54jh87y1si0s2ig288dkril64m3gd-linux-venus-7.2.6`（`System.map` 有 `fib_rules_register`/`fib_nl_newrule`） |
| 槽写入 | `venus-boot-sync.log`：`writing boot_b … want a68ebb02…` → `boot_b verified` → `boot_a verified` → `boot partitions synced`；回滚镜像 `boot-replaced.img` |
| 部署 | `colmena apply --no-substitute --on venus` 返回 exit 4，仅因 activation 里 `podman-pterodactyl-wings` 起不来（panel 尚未起，属旧故障）；profile 已切到 generation 54 |
| 重启后 | `/run/booted-system` = 新闭包；`ip rule` 正常（0/32766/32767 三条）；`main` 只剩 `default via 192.168.0.1 dev wlan0`；`table 10130/10134` 有 wgmesh 默认路由；10 条 wgmesh 握手 1–29s；`www.baidu.com` 200；BGP 全部 `Established`；`systemctl --failed` 空 |

**遗留**：`podman-pterodactyl-panel` 在开机竞态里 dependency 失败一次（requires database/redis，
两者当时还在重启），手工 `systemctl start` 后 200、container 内 supervisord/cron 正常；wings 随后
`fetching list of servers` 成功。Minecraft 实例（`34954677-…`）不会自动起，需要面板里手动 Start
或另行处理。

## M9（2026-12-10 10:20）：加密磁盘 swap（sda29）+ 一次 fb 恢复

**改动**：分区表尾部加 `sda29`（6 GiB，`0657FD6D` swap），persistent userdata 从 234.2G 缩到
228.2G（`btrfs filesystem resize` 在线缩）→ `swapDevices` 用 `randomEncryption`（dm-crypt plain），
激活后 `/dev/dm-0` 6G，`zram0` 自动关闭。

| 项 | 值 |
|---|---|
| 闭包 / boot.img | `iay2vr6hpnq45p0lpvv72gaccg9zgbk9-nixos-system-venus-27.05pre1131287.78cc855faf43` / `12ed4dd5f0cf481cb09a61ec7f026723` |
| 与上一版差异 | 只有 ramdisk：25,383,377 → 26,279,526 字节（+896 KB，cryptsetup/dm-crypt）；kernel `7defb895…`、DTB `51c4f6dd…`、cmdline 逐字节相同 |
| 槽写入 | `venus-boot-sync.log`：`writing boot_b/a … want 12ed4dd5…` → `verified` → `boot partitions synced` |
| 部署异常 | `colmena apply` 在 activation 里 `mkswap-dev-sda29` 以 exit 4 失败（当次内核还没重启，`/dev/sda29` 不存在），exit 4；profile 已切 |
| 重启后 | `/run/booted-system` = 新闭包；`swapon --show` = `/dev/dm-0 6G`；`zramctl` 空；`systemctl --failed` 空 |

**故障与恢复**：09:39 那次重启后设备一直没回来，用户在控制台看到它在 fastboot。
fb 里 `getvar all` 显示 `current-slot:a`、`slot-unbootable:a:yes`、`slot-retry-count:a:0`
（a 槽重试耗尽被判不可引导），`boot_a/boot_b` 分区各 `0xC000000`。

恢复用的就是仓库里现成的路径（只走 Windows 中转，本机不碰 USB）：

1. 用上一版镜像 `venus-boot.img`（`a68ebb02ca051690fd05667d4495e5f0`）`tools/preflight-flash.sh`
   过闸（ramdisk 25,383,377 ≤ 30 MB、header `os_version` 14.0.0/2099-12 齐）
2. `scp` 到 Windows 的 `C:\Users\molis\mi11\`，`tools/win-fastboot.sh` 依次
   `flash boot_a` / `flash boot_b`（各 `OKAY`）→ `set_active a` → `reboot`
3. 45 秒后 WiFi 起来、2222 SSH 通

**经验**：`set_active` 会把目标槽的 `unbootable` 清掉，是 fb 里恢复 A/B 的关键一步；
只 flash 不 `set_active` 仍会继续落回 fb。恢复后 `venus-boot-sync` 在下一次激活时
按闭包重写两个槽（本次写完仍是 `12ed4dd5…`，即恢复后的第一次重启就是用新镜像起的，
设备正常——说明 09:39 那次失败不是镜像本身，恢复后无法在设备日志里定位到当时的原因：
`journalctl --list-boots` 里那段时间没有任何 boot 记录，initrd 阶段就没起来）。


## M10（2026-12-24）：SM8350 Venus 硬件 H.264 编码接入 reDroid / scrcpy

**能力**：redroid 的 `OMX.redroid.h264.encoder` 走 Venus VPU 硬编，不再占用 CPU 软编；
720×1280、60fps 参数下 scrcpy 实时镜像正常结束（rc=0），`/vendor/lib/dri/venus_drv_video.so`
由闭包挂载。

**关键改动**

- 内核 `qcom-iris`：编码器 ARP/PERSIST 等内部缓冲改走 SM8350 的 `cp_nonpixel` IOMMU 上下文
  （SID `0x2104`、VMID `0xb`），由 `iris_non_pixel.c` 分配、映射并把 IOVA 交给固件；
  `arm-smmu-qcom.c` 为带 `qcom,iommu-vmid` 的客户端共享目标 VM 页表页，避免固件第一次
  编码 DMA 打穿 SMMU 导致 SoC 硬复位。
- 板级 DTS 用回上游原生 `&iris`，固件为小米签名 `qcom/vpu/vpu20_4v.mbn`（TZ PAS 可接收）。
- `nixos/venus-vaapi-driver`：采用上游 `snowf14k3/venus-vaapi-driver` 源码树，适配
  `iris_driver`/`qcom-iris` 名称、`__vaDriverInit_1_0` ABI、FFmpeg RGB→NV12 的 VideoProc
  路径与可选项容错控制。
- `nixos/venus-redroid.nix`：挂 `/dev/video0`、`/dev/video1`、`/dev/dri`、`/dev/dma_heap`，
  `venus_drv_video.so` 同时挂成 `msm_drv_video.so`；用原始 redroid 镜像 +
  entrypoint `/system/bin/init second_stage`，不改镜像内容；加 `use_redroid_omx=1`、
  `use_redroid_vaapi=1`。

**验证**

| 项 | 证据 |
|---|---|
| 固件 / 设备 | `qcom_iris` 绑定，`/dev/video0` = `qcom-iris-decoder`，`/dev/video1` = `qcom-iris-encoder` |
| 直接 V4L2 | 1280×720 NV12 编码 30/30 帧，输出 109,131 字节 H.264，`ffprobe`：`High`、`level=41`、`1280x720` |
| VAAPI | `vaInitialize` 成功，`vaEndPicture` 成功，输出首包 `00 00 00 01` |
| redroid / scrcpy | `podman-redroid.service` active；scrcpy `--no-audio --max-fps=60 --video-bit-rate=8M --time-limit=4` rc=0；logcat 显示 `OMX.redroid.h264.encoder`、无 `avcodec_send_frame failed` |
| 闭包 / boot.img | `fjhbri89kd9xcx9nq988n71xvrfn5kcm-nixos-system-venus-27.05pre1143916.23bf3288d87f` / `8e6a22c92f04e3407ea99cc778431434`（与上一版相同，未写槽） |
| 驱动 | `/nix/store/4xa2nrxmlbbi901sa2mdxq41rlqnhhsr-venus-vaapi-driver-0.12.0/lib/dri/venus_drv_video.so` md5 `126cf10d35900ccb442873fd75d76c2c` |
| 系统 | `systemctl --failed` 空；`venus-boot-sync.log` 显示 `boot_a/boot_b already 8e6a22c9…` |

**已知限制**：实时 scrcpy 镜像可用；`scrcpy --record` / `screenrecord` 写 MP4 因
`RedroidAVCEnc` 不单独输出 CSD（`The first video packet is not a config packet`）失败，
但底层 H.264 码流本身正常。

## M11（2026-12-24）：LPASS / Bolero / WCD9385 / 双 CS35L41 音频（宿主 UCM2）

**能力**：`/proc/asound/cards` 出现 `card 0: X11 [Xiaomi Mi 11]: sm8250 - Xiaomi Mi 11`；
ADSP APR 音频服务、Bolero rx/tx/va macro、SWR1/SWR2、WCD9385 与双 CS35L41 全部 probe；
UCM2 配置随闭包落到 `/etc/alsa/ucm2`，`ALSA_CONFIG_UCM2` 走会话环境。

**关键改动**

- `kernel/venus/patches/0006..0009`（取自 `omnipha/linux-qualcomm-sm8350`）：
  - `sm8350.dtsi` 增加 rxmacro/txmacro/vamacro/lpass_audiocc、swr1/swr2、
    lpass_tlmm SWR/DMIC pinctrl 与 `sound` 占位；
  - `cs35l41.c` 对复位释放时的 transient I2C 读错误用 `read_poll_timeout(regmap_read)` 重试；
  - `lpass-tx-macro.c` 为 SM8350 Bolero v2.0 打开 TX SWR_MIC divider / enable 位；
  - `sm8250.c` 为 `TERTIARY_MI2S_RX` 上的两颗 CS35L41 设置 SCLK、fmt 与 RX slot 映射。
  另外 DTS 板级节点（wcd938x、双 CS35L41、tert_mi2s、&sound、&q6afedai、lpass_tlmm/&
  macro/swr）与 `kernel-config` 的 `SND_SOC_SM8250`/LPASS macros/`SOUNDWIRE_QCOM`/`alsa-utils`
  已随 `1df9dd1` 落地，`&sound` 的 `status = "okay"` 与 UCM 环境在后续提交补齐。
- `nixos/alsa-ucm/Qualcomm/sm8250/Xiaomi-Mi-11/{Xiaomi-Mi-11.conf,HiFi.conf}`：上游 UCM2 profile。
- `nixos/venus-hardware.nix`：`environment.etc."alsa/ucm2"` 生成合并 UCM2 树（symlink 其余默认目录+本板文件），
  `environment.sessionVariables.ALSA_CONFIG_UCM2 = "/etc/alsa/ucm2"`；不通过 `nixpkgs.overlays`（fleet 强制
  `_module.args.pkgs`，overlay 不生效）。

**验证（2026-12-24，闭包 `8kzrbghrl4cvr3c6ndsngs5hk3w4sf9r-…`，boot.img md5 `0e09ba21411601b150c21c7ad8c8eee0`）**

| 项 | 证据 |
|---|---|
| 声卡 / APD | `card 0 [X11]: sm8250 - Xiaomi Mi 11`；`pcmC0D0p/1p/2p`, `pcmC0D0c/1c/2c`；ADSP `running` |
| 编解码 probe | `cs35l41 3-0040/3-0042: Cirrus Logic CS35L41 (35a40), Revision: B2`；`wcd938x_codec` 绑定 SWR1 `sdw:2:...:00:4`/SWR2 `sdw:3:...:00:3`；`Xiaomi Mi 11 Headset Jack` input |
| UCM2 | `alsaucm -c 0 list _verbs` = `HiFi`；`alsaucm -c 0 set _verb HiFi set _enadev Speaker set _enadev Mic1` rc=0 |
| 播放/录音 | `aplay -D hw:0,0 tone.wav` rc=0；`arecord -D hw:0,2 -f S16_LE -r 48000 -c 2 -d 2 rec0/1.wav` rc=0 |
| 声学回环 | 基线 rec0 ch0 1kHz amp=0（rms 5.5）；边播 1kHz 边录 rec1 ch0 1kHz amp=230.8（rms 149.9）—— 底扬→底麦实测通路成立（rec1 ch1 仍为 0，顶麦通道待排查） |
| 系统 | 设备重启后 `/run/booted-system` = 新闭包，7.3.11；`systemctl --failed` 仅历史 `venus-rtc-*` |

**已知遗留**：`wcd938x_codec` 启动时 MBHC/阻抗检测打印大量 `ASoC error (-16)` / `adc timeout` / `Impedance detect ramp error`（不影响播放/录音）；顶扬/顶麦的独立回环尚未验证。下一步在 `experiment/omnipha-upstream` 分支以 `omnipha/linux-qualcomm-sm8350` 作为上游内核源重做整机硬件接入，本分支保留作对照。

## M12（2026-12-24）：上游内核 7.3.8 的 venus 音频单元复刻

**能力**：内核换成 `omnipha/linux-qualcomm-sm8350`（Linux 7.3.8，rev `57cdeee3146d2d67f95f132c4e6d30f9e89a5bc7`）后，
第一个硬件单元（音频）在 NixOS 上复刻完成：声卡、双 CS35L41、WCD9385、UCM2、播放/录音/声学回环全部通过。

**关键改动（仅 NixOS 侧适配，硬件支持全走上游树）**

- `nixos/linux-source.nix`：`patchedSrc = fetchFromGitHub omnipha/linux-qualcomm-sm8350`。
- `nixos/boot-image.nix`：生成的 DTS 里补 `qcom,board-id = <0x10008 0>`（上游独立 DTS 写 `<0 0>`，ABL 会拒绝）、
  给 `&sound` 补 `status = "okay"`（上游板级 DTS 漏了，其混合 DTB 脚本在生成时补）、删除 `/chosen/bootargs`。
- `nixos/venus-hardware.nix`：
  - `venus-firmware-stage`：模块加载前从只读 `modem_b` 复制 `adsp.*`/`slpi.*` 及 jsn 到 `/lib/firmware/qcom/sm8350`；
  - `venus-remoteproc`：启动 ADSP/SLPI；
  - `venus-adsp-usb-recover`：复刻上游在 ADSP charger_pd 启动后重绑 dwc3 的脚本；
  - 去掉旧 CS35L41/pmic_glink 黑名单，保留上游 OTG USB 配置（旧 peripheral/串口 workaround 已弃用）。
  - 固件包内增加 `qcom/sm8350/{modem,ipa_fws}.mdt` 等软链与 `a660_zap.mbn -> ../a660_zap.mdt`，匹配上游 DTS 路径。
- `nixos/kernel-config`：补 `SND_SOC_DMIC`、`SND_SOC_QDSP6_Q6VOICE`、`SND_SOC_LPASS_WSA_MACRO`；
  面板/触摸驱动换上游名 `panel-xiaomi-venus-38-08-0a`、`stmfts_spi`。

**验证（2026-12-24，fleet 闭包 `y9vzgpm8j81wd83q8fhvpr3vcdf3vqpi-nixos-system-venus-27.05pre1143916.23bf3288d87f`，boot.img md5 `1ad73f02d1f26502f06e05d818a58bbf`，41,406,464 B）**

| 项 | 证据 |
|---|---|
| 系统/服务 | 重启后 `/run/booted-system` = `y9vzgpm…`，`uname -r`=7.3.8；`systemctl --failed` = 0；`venus-firmware-stage`/`venus-remoteproc`/`venus-adsp-usb-recover` active |
| remoteproc | `adsp running`、`modem running`、`slpi running`；`/lib/firmware/qcom/sm8350` 由 modem_b 落盘 57 个文件 |
| 声卡/编解码 | `card 0 [X11]: sm8250 - Xiaomi Mi 11`；cs35l41 2-0040/2-0042 B2；`wcd938x_codec` 绑定 SWR1/SWR2 |
| UCM2 | `alsaucm -c 0 set _verb HiFi set _enadev Speaker set _enadev Mic1` rc=0 |
| 播放/录音 | `aplay -D hw:0,0 tone.wav` rc=0；`arecord -D hw:0,2 -f S16_LE -r 48000 -c 2 -d 3 rec1f.wav` rc=0 |
| 声学回环 | 基线 rec0u ch0 1kHz amp=0.1（rms 6.2）；边播边录 rec1f ch0 amp=250.4（rms 142.1），ch1=0（顶麦通道未通） |
| WiFi/显示/触摸 | `wlan0 UP 192.168.0.68/24`、SSID `moli-1004-backup`、freq 5300；`card1`/`renderD128`、面板与 `stmfts_spi` 触摸 probe（见上一轮 `ps617yvic…` 启动与 `~/.cache/ai-agent/k329` 记录） |

**已知遗留**：与上游一致 —— `wcd938x_codec` MBHC 启动期 `ASoC error (-16)`/`adc timeout`/`Impedance detect ramp error`；
顶麦 ch1 无回环；上游 OTG USB 下 UDC 状态 addressed（按用户决定不再维护旧 peripheral 串口路径，串口仅作 WiFi 未通前的渠道）；
`/sys/module/firmware_class/parameters/path` 仍是 `/run/current-system/firmware`，ADSP 固件靠 `/lib/firmware` 兜底搜索路径。
日志位置：`~/.cache/ai-agent/final-verify.txt`、`audio-up-loop.txt`、`audio-test/rec1f.wav`、`deploy-branch3.log`。

## M13（2026-12-25）：一次接入上游 omnipha 已验证的其余硬件配置

**能力**：按用户要求不再逐个硬件单元，直接采用 omnipha 7.3.8 已验证配置批量接入：
蓝牙、GNSS、SLPI sensors（含 hexagonrpcd + libssc/iio-sensor-proxy）、Goodix 指纹/TEE、
触感、红外、NFC、相机节点、电源/充电、USB-C/UCSI、modem/SLPI。

**关键改动**

- `nixos/kernel-config`：对齐 omnipha defconfig 中缺失项 —— `BT_RFCOMM/BNEP/HIDP`、`UHID`、`INPUT_UINPUT`、
  `INPUT_GOODIX_FP_SPI`、`INPUT_QCOM_HV_HAPTICS`、`RC_DEVICES`/`IR_SPI`、
  `MEDIA_CONTROLLER`/`V4L_PLATFORM_DRIVERS`/`VIDEO_QCOM_CAMSS`/`SM_CAMCC_8350`、
  `VIDEO_IMX*/GC02M1/OV08A10/OV13B10/AK7375/LC898229`、`TEE_QSEECOM`/`QCOM_TZMEM_MODE_GENERIC`、
  `UCSI_PMIC_GLINK`/`TYPEC_DP_ALTMODE`、`QCOM_BAM_DMUX`、`QCOM_OPLUS_SENSOR_DEVINFO`/`IST8801`。
- `nixos/venus-hardware.nix`：
  - 默认打开 `venus.bluetooth`，新增 `venus-bt-init`：由 SoC serial 生成 `02:01:xx:xx:xx:xx` public-addr，
    `btmgmt --index` 配置并上电（对齐 `venus-bt-init`）；
  - `venus-firmware-stage` 同时从只读 `bluetooth_b` 拷贝 `hpbtfw*`/`hpnv*` 到 `/lib/firmware/qca`，
    并在 `venus-remoteproc` 里加载 `fsa4480`/`rmtfs`/`qrtr`/`ipa`/`gnss`/`pmic_glink`/`battmgr`/`ucsi`/`altmode`；
  - 新增 `venus-sensor-stage`（从 persist 扁平化 registry + `sns_reg_version` 到 `/nix/persistent/venus/sensors/sensors`，
    并生成 `socinfo/{soc_id,revision,hw_platform,platform_subtype*,platform_version}`）；
  - `hexagonrpcd`（`-f /dev/fastrpc-sdsp -d sdsp -s -R /nix/persistent/venus/sensors/`）、
    `hardware.sensor.iio.enable`、`services.udev.extraRules` `fastrpc-sdsp* -> ssc-accel`、
    `iio-sensor-proxy` drop-in 加 `AF_QIPCRTR` 与 `After=hexagonrpcd`；
  - `environment.systemPackages` 加 `bluez`/`v4l-utils`/`libqmi`/`venus-ssc-probe`。
- `tools/venus-ssc-probe.c`：取自 PR #117 head `23a8f1ca6`（修复 bind EINVAL、msg_id fixed32、
  指示 TLV 0x02、vendor/type attr id 交换），Nix 里编译安装为 `venus-ssc-probe`。

**验证（2026-12-25，闭包 `91s6cmrspzv58d8lk2znhymk4kis3w4s-nixos-system-venus-27.05pre1143916.23bf3288d87f`，
`boot.img` md5 `be265b98ef826297d98f42485e105759`，7.3.8）**

| 硬件 | 证据 |
|---|---|
| 蓝牙 | `bluetoothctl show`: Controller `02:01:8D:FE:A3:C6 (public)`，Powered yes，PowerState on；`hci0` Primary，wide-band-speech 开启 |
| GNSS | `/dev/qrtr-tun` 存在；`qmicli -d qrtr://0 --loc-get-operation-mode` 返回 `standalone` |
| 传感器 | `venus-ssc-probe --list` 枚举 accel/gyro/mag/ambient_light/pressure SUID（lsm6dso、ak0991x、TMD3719ALSPRX、bosch_bmp285）；`--stream accel --rate 10 --count 5` 实测 5 帧（z≈-9.9 m/s²）；SLPI 无崩溃（ALS 请求除外，见遗留） |
| 指纹/TEE | `/dev/goodix_fp`、`/dev/tee0`、`/dev/teepriv0`；`uinput-goodix`；dmesg `goodix_fp fingerprint: probed` |
| 触感/输入 | input `aw8695-haptics`、`stmfts_spi`、`Xiaomi Mi 11 Headset Jack`、`gpio-keys`、`pmic_pwrkey/resin` |
| 红外 | `/dev/lirc0`、`rc0`；`ir-ctl --features` 可发 raw IR，`ir-ctl -S nec:0x10ef00ff` rc=0 |
| NFC | `/sys/class/nfc/nfc0`，driver `nxp-nci-i2c` |
| 相机 | `/dev/media0`、`/dev/video0..16`（msm_vfe*_video*）、29 个 v4l-subdev；i2c `7-0036 ov13b10` 绑定，`qcom_camss`/`camcc_sm8350` 加载；原始抓帧未跑 |
| 电源/充电 | `qcom-battmgr-bat` cap=100 status=Charging；`qcom-battmgr-usb online=1`、`ucsi-source-psy-pmic_glink` online=1 |
| 音频回归 | `card 0 [X11]`；UCM HiFi + Speaker/Mic1 rc=0；`aplay -D hw:0,0` rc=0 |
| WiFi/remoteproc | `wlan0` `192.168.0.68/24` ch60 5300MHz；adsp/modem/slpi all running |

**已知遗留**（未解决）

- 直接 `--stream ambient_light` / 光照 claim 触发 SLPI 崩溃 `SNS_SEE_I_0/1:0x1000000e`（PC 0xb20f），
  hexagonrpcd 日志报缺 `/sys/class/backlight/panel0-backlight/brightness`、
  `/sys/class/mi_display/disp-DSI-0/dynamic_fps`（我方 vendor.img 的 sensor config 为 version=4，
  而设备 persist registry 为 version=6，怀疑传感器 blob 版本不匹配；需要匹配版本的 vendor sensor 配置再复测）。
- `iio-sensor-proxy` 在 claim light 时 SEGV（libssc `sensor_open_ready` 日志路径）；PR #117 的
  iio-sensor-proxy early-claim 补丁尚未接入，且 ALS 崩溃是前置问题。
- 压力传感器 SUID 已枚举，但未在稳定窗口内完成 live stream 验证（ALS 崩溃后 hexagonrpcd 连接被重置）。
- **并发干扰**：验证中途另有一条全局 `colmena apply` 把 `/run/current-system` 从 `91s6…` 切到
  `897fvvdwwsjlj7k5yp1cgar3g2ba55z5-…`，并替换了 `/etc/systemd/system` 里的单元链接；
  当时 `/run/booted-system` 仍是 `91s6…`（7.3.8）。后续需在并发 apply 结束后重新部署本分支闭包再复验。

日志位置：`~/.cache/ai-agent/batch-verify1.txt`、`batch-verify2.txt`、`sensor-verify2.txt`、
`sensor-test2.txt`、`cam-topo2.txt`、`sensor-diag.txt`。

## M14（2026-12-25）：GPU/Vulkan 修复与 reDroid 恢复

**GPU/Vulkan**：`1d119e9` 把 `qcom/sm8350/a660_zap.mbn` 从 `.mdt` 软链改为复制真实 `a660_zap.elf`（14264 B），
与上游 `venus-rootfs-sync` 一致。部署闭包
`lj07axw68wvwj2m1614damyvdwcn1awi-nixos-system-venus-27.05pre1143916.23bf3288d87f`
（boot.img md5 `ee10925ae5f3611aa82320b6294cb334`）后：dmesg `Loaded GMU firmware v3.1.8` 无报错，
`/sys/kernel/debug/dri/1/gpu` `gpu-initialized: 1`、`revision: 660`；
`vulkaninfo --summary` → `deviceName = Turnip Adreno (TM) 660`、`driverName = turnip`、`Mesa 26.3.2`。
**reDroid**：本机 `~/.cache/ai-agent/rd-docker-archive2.tar.gz` 推上设备 `podman load` 为
`docker.io/nvt1904/redroid-a14-gapps-nosecure-arm64:4bf9237`（scp 18s + load 88s）；archive 是单层扁平化产物，
缺顶层空目录/符号链接与 `/init.environ.rc`；在镜像内补 `/linkerconfig`、`/second_stage_resources`、
`/bin -> /system/bin`、`/init -> /system/bin/init`、`/etc -> /system/etc`、`/init.environ.rc`，
并在 `system/build.prop`+`vendor/build.prop` 加 `ro.boot.fake_battery=1`（host `qcom-battmgr-bat/temp=300000`
被 Android health HAL 判为电池过热，system_server 发 `shutdown,thermal,battery`）。
修复后镜像 ID `1ee0f510fc0d`，`podman-redroid` active/running，`sys.boot_completed=1`，
`adb -s 192.168.0.68:5555 shell getprop sys.boot_completed` = 1；设备残留临时文件已清理。

## M15（2026-12-25）：reDroid 切官方 redroid Android 14 镜像

旧 `nvt1904` 自定义镜像下，崩铁（`com.miHoYo.hkrpg`）触发 Adreno GPU fault
（`gpu fault ring 0 fence ... status 00800005`、`hangcheck recover!`、offending task
`UnityGfxDeviceW`/`surfaceflinger`），应用停在黑屏。改为官方镜像
`docker.io/redroid/redroid:14.0.0-latest`（digest `7eb65a01b9efbd8379e24ef57305fd750d602cc01c1687805b8fabb13edebfb8`），
并用 `androidboot.fake_battery=1` 避免宿主 `qcom-battmgr-bat/temp=300000` 被健康 HAL 误判为过热。

分支 `experiment/omnipha-upstream` 提交 `8ba0dd1`；闭包
`i0jw2ymdfycp98yv1w4p4izgxyg6s7hl-nixos-system-venus-27.05pre1143916.23bf3288d87f`
（boot.img 未变 `ee10925ae5f3611aa82320b6294cb334`，仅 `--no-reboot` 切换 userspace）。
验证：`sys.boot_completed=1`、`ro.build.version.release=14`、fingerprint
`redroid/redroid_arm64/redroid_arm64:14/UD2A.240505.001.W1/...`；崩铁启动通过警告页到
标题/载入画面（`~/.cache/ai-agent/official-hkrpg2.png`），切换后内核无新的 GPU fault/
hangcheck。设备旧 `nvt1904` 镜像与本机构建缓存已清理。

## M16（2026-12-25）：reDroid Vulkan ICD 暴露与 HWUI Vulkan 验证

- `nixos/venus-redroid.nix` 增加 `ro.hardware.vulkan=freedreno`（`8ba0dd1` 之后的提交），
  闭包 `zrzpcj2chwvfd8wqfg52bngw809c4k1a-nixos-system-venus-27.05pre1143916.23bf3288d87f`
  部署后 `getprop ro.hardware.vulkan` = `freedreno`，`/vendor/lib64/hw/vulkan.freedreno.so` 可用，
  HSR 仍以 GLES 启动且无 GPU fault。
- 临时加 `ro.hwui.use_vulkan=true` 做验证：Vulkan loader 成功载入
  （`vkLoadingCount` 递增、`vkLoadingFailureCount=0`、`vkDriverLoadingTime` 非零），
  但 HWUI Vulkan 初始化断言失败：
  `VulkanManager: Assertion failed: queueProps[i].queueCount < kRequestedQueueCount`
  （官方镜像 Mesa 24.0.8 freedreno Vulkan，SystemUI/Launcher 崩溃）；该属性已撤回，
  保持 HWUI 走 GLES，仅向应用暴露 Vulkan ICD。
- 硬件解码现状：`qcom_iris` 模块已载入，但上游 `sm8350.dtsi` 的
  `video-codec@aa00000`（`qcom,sm8350-iris` + `qcom,sm8250-venus`）`status = "disabled"`，
  设备无 `/dev/video` 解码节点；开启它需改 DTB 并重启（按项目规矩需单独批准）。
  上游 iris 只有解码（VPU2 gen1，`vpu20_p4.mbn`，DTS 可覆盖 `firmware-name` 指向小米签名
  `qcom/vpu/vpu20_4v.mbn`），reDroid 侧 `venus-vaapi-driver` 已有 decode/encode 路径，
  但官方镜像 `media_codecs.xml` 目前只声明 `OMX.redroid.h264.encoder`，没有硬件解码器条目。

## M17（2026-12-25）：启用 DTB `&iris` 并验证 V4L2 硬件解码

- `nixos/boot-image.nix` 生成的 `venus.dts` 追加 `&iris { firmware-name = "qcom/vpu/vpu20_4v.mbn"; status = "okay"; };`
  （上游 `sm8350.dtsi` 的 `video-codec@aa00000` 默认 disabled）。
- 新闭包 `7fjpkw14qd7aw90qqskqmvvvww3aap98-nixos-system-venus-27.05pre1143916.23bf3288d87f`，
  boot.img md5 `ec6405a8ee630030172775d567d88820`（41,431,040 B，`boot_b`/`boot_a` 均写并读回校验），
  部署后重启到 7.3.8，`systemctl --failed` = 0。
- 驱动/节点：`aa00000.video-codec` 绑定 `qcom-iris`，出现 `Iris Decoder` `/dev/video0` 与 `Iris Encoder` `/dev/video1`，
  相机节点顺延为 `video2..video18`；`v4l2-ctl --list-formats-out` 为 H264/HEVC/VP90，CAPTURE 为 NV12/Q08C/P010/Q10C。
- 解码验证（`/run/current-system/sw/bin/v4l2-ctl -d /dev/video0 --stream-mmap=4 --stream-out-mmap=4
  --stream-from=testsrc.h264 --stream-to=iris-out5.nv12 --stream-count=5`，ffmpeg 生成 1280×720@30 H.264 main 2s）：
  rc=0，输出 `6,912,000 B`（5 帧 NV12），亮度平面与 ffmpeg 解码参考逐像素 `MSE=0`（PSNR 99），全部 5 帧一致。
  残留：流结束阶段出现 `qcom-iris aa00000.video-codec: error in etb done`（`iris_hfi_gen1_response.c` 中
  ETB done 找不到已出队 src buffer，不影响解码结果；需后续按真实应用流复测/清理）。
- reDroid 硬件解码阻塞：官方 `redroid/redroid:14.0.0-latest` 的 `media.codec`（32 位）只加载由红色
  `libOmxCore.so` 提供的 `OMX.redroid.h264.encoder`；`libOmxCore.so` 由厂商预编译闭源，不含任何解码组件，
  因此不能仅靠向 `media_codecs.xml` 增加一条 decoder 条目来启用硬件解码。需要实现独立的
  OMX 或 Codec2 硬件解码组件（如用 `venus_drv_video.so`/V4L2 封装，参考社区 `redroid-hwenc`
  的 Codec2 方案），属于单独的组件开发工作。当前 `venus-vaapi-driver` 仍仅编 32 位 armv7a（供 32 位
  OMX 服务使用），64 位 Codec2 路径还需要 64 位驱动构建。
- 日志位置：`~/.cache/ai-agent/iris-verify1.txt`、`iris-dec5.txt`、`iris-test/`、`deploy-iris.log`。

## M18（2026-12-25）：reDroid 精简到社区已验证基线

按网上/我们 dragon-q8b 已验证范围（官方镜像 + host GPU + 软件编解码）精简 `nixos/venus-redroid.nix`：
移除 `use_redroid_omx=1`、`use_redroid_vaapi=1`、`LIBVA_*` 环境、`venus_drv_video.so` 双挂载、
`/dev/video0`/`/dev/video1`/`/dev/dma_heap` 挂载；容器只保留 `/data` 与 `/dev/dri`。
保留 `fake_battery=1`（venus 电池驱动必需）、`ro.hardware.vulkan=freedreno`
（容器内看不到 `/sys/kernel/debug/dri/128/name`，redroid `gpu_config.sh` 自动探测失败，必须显式给）。
保留 `entrypoint=/system/bin/init` + cmd 首项 `second_stage` 和 `/run`、`/dev/socket` tmpfs：
官方镜像默认 `/init qemu=1 androidboot.hardware=redroid` 在 podman 下第一阶会因
`/run/.containerenv` 移动失败（`Move mount ... No such file or directory`），第二阶缺 `/dev/socket`
又会使 property_service bind 失败（exit 129）。

**验证（2026-12-25，闭包 `bvhizqbrm49qr16i4n1l0b51cf8hnhgg-nixos-system-venus-27.05pre1143916.23bf3288d87f`，
`--no-reboot` 切换；boot.img/kernel 与 `7fjpkw14…` 相同 `ec6405a8ee630030172775d567d88820`，仍 7.3.8）**

| 项 | 证据 |
|---|---|
| 容器 | `podman-redroid` active/running，NRestarts=0；`podman inspect redroid`：Entrypoint `/system/bin/init`，Cmd 含 `second_stage`/标准参数/`fake_battery=1`/`ro.hardware.vulkan=freedreno`，无 OMX/VAAPI 参数；Mounts 仅 `/data` 与 `/dev/dri` |
| 启动 | `sys.boot_completed=1`；`ro.hardware.egl=mesa`、`ro.hardware.gralloc=gbm`、`ro.hardware.vulkan=freedreno`、`ro.boot.use_redroid_omx=`/`vaapi=` 空 |
| GPU | `dumpsys SurfaceFlinger` → `GLES: freedreno, FD660, OpenGL ES 3.2 Mesa 24.0.8` |
| 应用 | 崩铁 `am start ... ComboSDKActivity` 启动，`mCurrentFocus=com.miHoYo.hkrpg/com.mihoyo.combosdk.ComboSDKActivity`，切换后无 GPU fault/hangcheck |
| 硬件编解码 | 按社区基线走软件编解码；宿主 `/dev/video0/1` 为 iris 但不再透传给 reDroid |

日志：`~/.cache/ai-agent/deploy-simplified3.log`、`simplify-final-verify.txt`、`gpu-config-debug.txt`。

## M19（2026-12-25）：SM8350 iris encoder 硬化修复 + 宿主 V4L2 硬编验证

根因：上游 7.3.8 的 iris 缺 SM8350 secure non-pixel 上下文（VMID `0x0b`/SID `0x2104`）和 gen1 encoder 修补，
直接 STREAMON 会让 persist 缓冲落错 IOMMU 上下文，TrustZone/CP watchdog 把整机硬复位（无 panic/pstore）。
`nixos/linux-source.nix` 应用旧 main 已验证的三份补丁
（`0003-arm-smmu-vmid-sharing.patch`、`0004-iris-sm8350-venc.patch`、`0005-sm8350-dtsi-iris-nonpixel.patch`），
`patch -p1 --fuzz=0` 全通过；新闭包 `9ik29swx8kf7m8gna59ab0lvc78kzfv4-nixos-system-venus-27.05pre1143916.23bf3288d87f`，
boot.img md5 `7b68412cf7b369df580aa8855192b87e`（41,431,040 B），双槽写入并重启。

验证：`qcom-iris.ko` 含 `iris_non_pixel_init/alloc/free`；重启后 `journalctl` 出现 non-pixel context ready；
`v4l2-ctl -d /dev/video1 --set-fmt-video-out=width=1280,height=720,pixelformat=NV12
--set-selection-output target=crop,top=0,left=0,width=1280,height=720 --set-fmt-video=pixelformat=H264
--stream-mmap --stream-out-mmap --stream-from=in5.nv12 --stream-to=out5.h264` rc=0，输出 5 帧/27,072 B，
ffmpeg 解码出正确彩条，设备 uptime/boot_id 不变（无硬复位）。

日志：`~/.cache/ai-agent/new-enc-closure-check.txt`、`enc-host-test3.txt`、`out5.h264`、`deploy-iris-enc.log`。

## M20（2026-12-25）：reDroid 硬件 H.264 编码（Codec2 v4l2_codec2）

按 Waydroid/dragon-waydroid 路线，在官方 redroid 14 镜像上叠加 `v4l2_codec2` Codec2 HAL 与兼容库
（`nixos/venus-redroid-hw/`，来自 Steam Frame `wgapps-hwdec` + dragon-waydroid 补丁思路；
含 `android.hardware.media.c2@1.0-service-v4l2-64`、`libv4l2_codec2_components/common`、
`libc2plugin_store`、`libvenus_c2_compat`、`libvenus_encodehelper`、`libvenus_fmtconv`、
init/vintf/seccomp/media_codecs_c2；并覆盖 `redroid.common.rc` 置 `debug.stagefright.ccodec=1` 与
`ro.vendor.v4l2_codec2.*`）。

修复的关键点：
- `libvenus_fmtconv.so`：替换 `FormatConverter::convertBlock`（BSymbolic）让 RGBX（内存字节 R,G,B,A）
  输入正确转 NV12；输出目标是 minigbm YV12 planar 时把 UV 写到 chroma 起始（min(U,V)）并按 2×stride 交错，
  而非写进 U/V 单平面（否则解码得到绿色/彩色通道错位）。
- `libvenus_encodehelper.so`：`getGraphicBlockInfo` 从 `C2GraphicView` 映射取 offsets/strides，绕过
  `GraphicBuffer::lockYCbCr` 返回 `-EINVAL` 的问题。
- `libvenus_c2_compat.so`：补 `isHostHwBinder`、`ProcessState::self(bool)`、`Parcel(bool)` 等 A14 符号差异。
- 线程/库：`nixos/venus-redroid.nix` 增加 `/dev/video0`、`/dev/video1`、`/dev/dma_heap`、overlay 文件挂载。

验证（闭包 `s87zrf580q3p9nz6k44n17yc1nxc49bb-nixos-system-venus-27.05pre1143916.23bf3288d87f`，
`--no-reboot` 切换；booted `9ik29…` 内核/boot.img 不变，仍 7.3.8）：
- `podman-redroid` active/running；`sys.boot_completed=1`；
  `init.svc.android-hardware-media-c2-v4l2-hal-1-0=running`；`media.codec` 同时存在；
- `scrcpy -s 192.168.0.68:5555 --list-encoders` 列出
  `--video-codec=h264 --video-encoder=c2.v4l2.avc.encoder (hw) [vendor]`；
- 显式硬件编码 `scrcpy ... --video-encoder=c2.v4l2.avc.encoder --record=...` rc=0，
  720×1280 H.264 输出，ffmpeg 解码 0 error，颜色正确（对照 `screencap` 像素）；
  `logcat` 有 `CCodec: Created component [c2.v4l2.avc.encoder]`，无 GPU fault/硬复位；
- 默认 scrcpy 仍选 `c2.android.avc.encoder`（软件）除非显式指定 `--video-encoder=c2.v4l2.avc.encoder`。
  曾尝试在 overlay 里删软件 encoder（`vendor/etc/media_codecs_google_video.xml` 与 APEX swcodec XML），
  但 `/apex` 目标被 init 覆盖挂载导致 APEX XML 覆盖不生效；已回退这两份无效覆盖，保持 overlay 最小。

遗留：宿主 V4L2 流结束仍有 `error in etb done`；v4l2_codec2 的 HEVC/VP9 decoder 只声明未实测；
硬件编码只验证 H.264 encoder；软件 encoder 隐藏尚未完成，使用 scrcpy 需加 `--video-encoder=c2.v4l2.avc.encoder`。
日志：`~/.cache/ai-agent/deploy-final-hwcodec.log`、`final-clean-state.txt`、`final-hw.mp4`、`main-encoders.txt`。

## M21（2026-12-25）：scrcpy 默认选硬件编码

根因：`redroid.common.rc` 里 `debug.stagefright.ccodec=1`。AOSP `Codec2InfoBuilder.cpp` 对该选项的行为是
`c2.android.avc.encoder` rank=1、所有以 `.avc.encoder` 结尾的 vendor Codec2 组件 rank=`UINT32_MAX`，
因此 `MediaCodec.createEncoderByType("video/avc")` 默认选软件编码器。改为 `debug.stagefright.ccodec=4`
（所有组件用正常 rank；不删任何软件编码器，保留回退），recreate/restart 后 `c2.v4l2.avc.encoder`
排在 h264 列表第一位。

验证（闭包 `gz0vfp43y6ns04436dsp9f41ay754mvr-nixos-system-venus-27.05pre1143916.23bf3288d87f`，
`--no-reboot` 切换；booted `9ik29…`，boot_id 不变，7.3.8）：
- `getprop debug.stagefright.ccodec` = `4`；`sys.boot_completed=1`；Codec2 服务 running；
- `scrcpy -s 192.168.0.68:5555 --list-encoders` 首项为
  `--video-codec=h264 --video-encoder=c2.v4l2.avc.encoder (hw) [vendor]`；
- **不带 `--video-encoder` 的默认 scrcpy** 录制 rc=0，logcat `Created component [c2.v4l2.avc.encoder]`
  （不再出现 `c2.android.avc.encoder`），画质/颜色正常，无硬复位；
- 与 RK3588 redroid 一致：RK 的 `debug.stagefright.ccodec` 也是 `4`。

日志：`~/.cache/ai-agent/deploy-ccodec4.log`、`main-ccodec4-encoders.txt`、`main-default-cc4-enc.txt`。

## M22（2026-12-25）：Android 14 硬编连续滑动录屏

M21 的默认排序保留，但选中编码器不足以验收。此次只验证独立容器 `redroid-clean`（官方 A14，镜像 ID `7eb65a01b9ef`），不代表主容器已切换。
宿主 booted `9ik29swx8kf7m8gna59ab0lvc78kzfv4`，current `nh5j4mhdq8ygx7hx7zzcw241i22slqlw`；
boot.img md5 `7b68412cf7b369df580aa8855192b87e`，运行中 FDT md5 `f56f0e7e708b2b4be7ae7edf7a6d543a`。无新系统闭包。

- `nixos/venus-redroid-a14.patch` 对应 dragon-waydroid/android_external_v4l2_codec2 的 `898ef31dbd70f37e2b6b233d57d0312228975225`。A14 头文件及容器系统库链接 common、components、plugin_store。补丁回放后源码与实测源树相同。板包仍分发编好的 Android 库，非 Nix 源码重建。
- CPU 读 GBM、libyuv 转 NV12，按协商 stride 填入 MMAP；压缩输出经 MMAP 复制给 C2；帧率遵循 C2 设置。components md5 `d85502b175f858f5ff27b1fcc30bea20`。Nix 产物 `zawjmc2mdxfi7g6wzqd00ln4zrw98dp7-venus-redroid-hw` 的 25 个文件与设备 overlay 逐个 SHA-256 相同。
- `~/.cache/ai-agent/venus-c2-1225/release/`：`logcat.txt` 08:14:29.202 `Created component [c2.v4l2.avc.encoder]`；`hal` 记录库映射与设备 fd。scrcpy 5.0.1 无窗口、无音频、未指定编码器，`swipe.mp4` 720×1280，2019 帧 / 59.394 秒，首帧对截屏 RGB SSIM 0.984。`moving/sr.mp4` 450 帧；另见同级 `repeat/` 重连 667 帧。三片均通过 ffmpeg -xerror 全片解码，未测 GUI 端延迟和音频。

## M23（2026-12-25）：主容器切官方 A14 + 硬编落地

- venus-mainline `0a9c311` 已推送 `origin/main`（快进，包含 7.3.8 内核、iris 补丁、A14 硬编与固定官方镜像）；nixos-config `2479a8e70` 仅更新 flake.lock 的 venus-mainline 到该 rev。
- fleet 部署闭包 `53xgwjfa79cp2vgv9dgql3y91plj34rk-nixos-system-venus-27.05pre1143916.23bf3288d87f`；六件套 md5：kernel `b0f91c0b12216052d47c21c81c3dfef2`、运行中 FDT `f56f0e7e708b2b4be7ae7edf7a6d543a`、initrd `a8bb34095e4ceb930767aeb5c749bd34`、init `30e41e36c26d02b60573cb01b643cb50`、profile `cb70054c71025649fe125e301cf32344`、cmdline `09d7ea729bad22896ba8ef1be875ad94`。
- 激活时 `venus-boot-sync` 把 boot_b/boot_a 从旧 0bc064 镜像恢复为 `7b68412cf7b369df580aa8855192b87e` 并逐个读回校验；`current-system` 切到 53xgw，`booted-system` 重启前仍为 9ik29（同 7.3.8 内核）。colmena 激活末尾因 `serial-getty@ttyGS0` 重启瞬间 SIGHUP 返回 4，但系统 `running`、serial getty 随后 active，profile 已切换。
- 主容器 `redroid` 使用固定 digest `docker.io/redroid/redroid@sha256:d9ef29d08c5e7ff6d4771a9894d4df47725d9a733dc251c47bc40782cc86359a`（镜像 7eb65a01b9ef，autoupdate disabled），保留数据卷 `/nix/persistent/var/lib/redroid`；overlay 25 文件挂载自 `fyhsfkpdnwx7dqql06if8j23mqqjfxkv-venus-redroid-hw`，抽查 components/common/media_codecs_c2/plugin_store SHA-256 与仓库一致。
- 主容器 `192.168.0.68:5555` 验证（`~/.cache/ai-agent/venus-main-verify/`）：`sys.boot_completed=1`、fingerprint 为官方 A14 arm64、`debug.stagefright.ccodec=4`、`ro.hardware.vulkan=freedreno`；默认 scrcpy 60 秒连续滑动 2027 帧 / 59.684 秒、重连 20 秒 737 帧、screenrecord 15 秒 548 帧；PTS 严格递增、最大间隔 250 ms、ffmpeg -xerror 全片解码 rc=0；首帧对 Settings 截屏 SSIM All `0.997991`（R/G/B 0.997985/0.998072/0.997915）；logcat `Created component [c2.v4l2.avc.encoder]`，无 503 framerate 错误。
- 清理测试现场：删除 `redroid-clean` 容器、`/nix/persistent/clean-overlay` 与 `/nix/persistent/var/lib/redroid-clean-test`；主容器保持运行。
- 重启后复验：`booted-system=current-system=53xgw`（7.3.8），boot_a/boot_b 均为 `7b68412c…`；`podman-redroid` active，主容器 `boot_completed=1`、官方 A14 fingerprint、`ccodec=4`、freedreno；默认 scrcpy 20 秒 686 帧，PTS 严格递增、ffmpeg -xerror 全片解码 rc=0，logcat `Created component [c2.v4l2.avc.encoder]`。证据 `~/.cache/ai-agent/venus-main-verify/postreboot*.log`。

## M24（2026-12-25）：5G 数据联通（qcom/sm8350/modem_pr 符号链）

- 现象：modem remoteproc 与 IPA 均正常，`qmicli --dms-set-operating-mode=online` 持续 `QMI protocol error (52): DeviceNotReady`；`qmicli --nas-get-serving-system` 停 `not-registered`。
- 根因：tqftpserv 在 `translate_readonly` 按 `/sys/class/remoteproc/remoteprocN/firmware` 的目录 `qcom/sm8350` 搜索 `/lib/firmware/qcom/sm8350/modem_pr/so/614_0_0.mbn`（以及 `/run/current-system/firmware/...`）；`venus-modem-fw` 只把 `modem_pr` 链到 `/lib/firmware/qcom/sm8350/xiaomi/venus/modem_pr`，导致每次 RRQ 被拒（日志 `[TQFTP] unable to open /readonly/firmware/image/modem_pr/so/614_0_0.mbn (2), reject`），modem 拿不到 MCFG/SO 配置而无法上线。
- 修复：`nixos/modem.nix` 的 `venus-modem-fw` 增加 `ln -sfn /run/modem-fw/image/modem_pr /lib/firmware/qcom/sm8350/modem_pr`（commit `1c5b5f1`，nixos-config lock `60d799c16`，闭包 `184jgdap5mfvz338340x64krhjyhln9c`，仅用户态变动、boot.img 不变）。
- 验证（`~/.cache/ai-agent/5g-*.log`）：`qmicli --dms-set-operating-mode=online` 成功；`nas-get-serving-system` = `registered` / `PS attached` / `Radio interfaces: 5gnr` / PLMN `460-01`（CHN-UNICOM，信号 38%）；ModemManager `connected`，bearer 走 `rmnet_ipa0` 的 `qmapmux0.0`（mux id 1），拿到 IPv4/IPv6 地址；`ping -I qmapmux0.0 223.5.5.5` 0% 丢包，`curl --interface qmapmux0.0 https://www.baidu.com` HTTP 200；IPv6 表 6000 策略路由正确指向 5G 网关；wi‑Fi 默认路由仍为主，5G 为 metric 600 备份。
- 遗留：`tqftpserv` 启动仍打印 `ota_firewall/ruleset` / `mcfg.tmp` 缺失警告（不影响注册和上网）；ModemManager 仍显示 `lock: sim-pin2`（SIM 的 PIN2 enabled-not-verified，不阻断上网）；未单独验证 5G 主路由切换（当前 Wi‑Fi 主路由 + 5G metric 600）。

## M25（2026-12-25）：scrcpy 的 RGBA 输入经 Adreno 写 DMA-BUF 供 Iris 编码

- `nixos/venus-redroid-a14.patch` 的 DmaInput 用 EGLImage 导入 gralloc，GLES 3.1 计算着色器在 FD660 上按 Iris 的 stride 和 UV 偏移写 NV12，按 V4L2 槽复用 DMA-BUF。压缩码流 CAPTURE 仍走 M22 验证过的 MMAP；非 RGB 输入仍走 libyuv。
- fleet current `fm1cnrfkrnzfg10qr5054ym72wijl04r`、booted `53xgwjfa79cp2vgv9dgql3y91plj34rk`，boot.img md5 `7b68412cf7b369df580aa8855192b87e`，运行中 FDT md5 `80041f790a8b59dd0dfbfd08a01c1cdb`。主容器热挂的 components.so 与板包及 Nix 产物 `nhq1apzgxrhmgnxjszivi8kphygcqi5p-venus-redroid-hw` 一致，SHA-256 `d04a5ef03ae56fd743f9414d3574b7e8af63f8bfc985ac4a3900881e438ec78f`。尚未更新 fleet lock，重建容器会回到旧库。
- `~/.cache/ai-agent/venus-dma/`：相同滑动下 HAL CPU 11.27 → 2.18 ms/帧，帧时间戳至 CAPTURE 出队调用中位数 12.63 → 5.28 ms。横竖屏、长录和重连验证见 `docs/experiments.md` M25。另有新旧库均触发的 lmkd 写阻塞，未解决。

## M27（2026-12-25）：reDroid 硬件解码 + 本地屏幕 + 时区/DNS

- `nixos/venus-redroid-a14.patch` 增加 V4L2 decoder 三个适配（非零 coded size、设备最小输入缓冲、默认 4 个 capture 缓冲）；`libv4l2_codec2_components.so` 重编。`gralloc.gbm.so` 增加 YCbCr_420_888（NV12/GR88）支持并去掉 libc++/STL 依赖，32/64 位均放进 `venus-redroid-hw`；此前 SurfaceFlinger sphal `dlopen` 失败导致解码黑屏，修后 Gallery 播放 H.264 走 `c2.v4l2.avc.decoder`，V4L2Decoder 建立 25 个输出缓冲，截图见视频帧。
- `venus-redroid-display.nix`：tty1 cage kiosk 运行 scrcpy；DSI-1 `1440x3200@120Hz`、FD660 GLES；`stmfts_spi` 触摸由 libinput 接管。屏蔽 `getty@tty1`/`autovt@tty1` 并限制 `getty.target.wants` 为串口 getty，避免 `colmena apply` 拉起 getty 打停 cage。
- 时区设 `Asia/Shanghai`（`redroid.common.rc` + `venus-redroid-poststart`）；Android 默认 DNS `8.8.8.8` 在国内超时，`networking.nftables.tables.venus_redroid_dns` 将 `10.88.0.0/16` 的 53 端口 DNAT 到 `192.168.0.1`，并关闭 captive portal/private DNS。实测 Android `ping www.baidu.com` 解析并连通；本地屏幕/触摸由用户实机确认可用。

## M28（2026-12-26）：reDroid 加 MindTheGapps + Magisk

- 用 `redroid-script` 的 `14.0.0`、`-mtg`、`-m` 从官方 `redroid/redroid:14.0.0-latest`（digest `d9ef29d…`）派生本地镜像 `localhost/redroid:14.0.0-gapps-magisk`（ID `0853cb9a21ff`，arm64，2.96GB）；`nixos/venus-redroid.nix` 改为该本地 tag 且 `pull = "never"`，镜像位于持久化 `/nix/persistent/var/lib/containers`。
- 保留原数据卷 `/nix/persistent/var/lib/redroid`（切换前 reflink 备份，验证后删除）；实测 `/data` 45G、第三方应用保留，`/data` 顶层 `771 1000:1000`；Play Store 显示登录界面（`com.android.vending`），GMS/GSF/Vending 进程在跑；`com.topjohnwu.magisk` 已安装、`magisk -v` = `31.1:MAGISK:R`、`/sbin/su -c "grep Uid /proc/self/status"` = `Uid: 0`，lmkd 稳定在 `SL`、采样 utime/stime 不增长。
- 硬件路径未回退：scrcpy/录屏日志有 `Created component [c2.v4l2.avc.encoder]`、`DmaInput: NV12`、`FD660 RGBA -> NV12 DMA-BUF`；`venus-redroid-hw` 28 个挂载来自同一 store 路径，`getprop debug.stagefright.ccodec=4`，时区 `Asia/Shanghai`，Android `ping www.baidu.com` 通。boot kernel/initrd/venus-boot.img 未变，无宿主机重启。
- 证据：`~/.cache/ai-agent/venus-deploy/gapps-*.log|txt`、`gapps-playstore2.png`、`gapps-apply.log`。

## M29（2026-12-26）：远程 scrcpy 120fps（硬编 + 刷新率全链路）

- 根因有两层：一是 redroid 物理虚拟屏 cmd `androidboot.redroid_fps=60`，且 Android DisplayModeDirector 的 `config_defaultRefreshRate=60` vote 把渲染上限锁在 60Hz；二是 scrcpy 5.0.1 在 Android 14 上用 `DisplayManager.createVirtualDisplay()` 创建 mirror virtual display，请求刷新率为 0，`VirtualDisplayAdapter` 落回硬编码 60Hz，即使源屏 120Hz 录屏也只有 60fps。
- 修复：`nixos/venus-redroid.nix` 将 `androidboot.redroid_fps` 改 120，并覆盖 fleet `lantian.redroid` 的容器 cmd；新增 `venus-redroid-fps` oneshot 在 `sys.boot_completed=1` 后设置 `settings put system min_refresh_rate 120` / `peak_refresh_rate 120`，使 default 60 vote 被丢弃，SurfaceFlinger 固定 120Hz 渲染。`tools/scrcpy-server-120.patch` 移植上游 PR #7013：读取源 display refresh rate，在 Android 14+ 用 `VirtualDisplayConfig.Builder.setRequestedRefreshRate()` 创建 mirror virtual display；按 SDK34/JDK8 编译出 `tools/scrcpy-server-120.jar`（SHA-256 `6e4b38fa9b92f61f8af5985adc25bf34b7d6e1eb79fe3ef713ae4cf64f9d7d60`，源 scrcpy v5.0.1 tarball SHA-256 `a24b996ac23d0f674d3237c00b39a97829d8acbe9e1657a6c216fd51ea488ee5`）。`tools/venus-scrcpy.sh` 固定使用该 server，`--no-audio --max-fps=120 --video-codec-options=frame-rate=120 --video-buffer=0 --video-bit-rate=8M`。
- 部署：临时 fleet2（真实 nixos-config `29be484e3` 副本，只覆盖 venus-mainline 到基于 `f3101e8` + 本改动的路径）colmena `--no-substitute --on venus`，闭包 `yxhcibcjf41f20f1y6105d9pzrrq76d6-nixos-system-venus-27.05pre1143916.23bf3288d87f`；kernel `7zz0w1wh…`、initrd `jf4xrsqp…`、venus-boot.img `15hwvp4m…` 与上一闭包相同，无重启。booted 仍 `53xgwjfa…`（7.3.8）。
- 验证（`~/.cache/ai-agent/venus-remote/120run/`）：`ro.boot.redroid_fps=120`、`min/peak_refresh_rate=120`、`dumpsys SurfaceFlinger` `activeMode=120.00 Hz`、`dumpsys display` `renderFrameRate 120.00001` / `mDisplayModeSpecs render (120.0 120.0)`；scrcpy 运行中 mirror virtual display `supportedModes [{... fps=120.00001}]`。同一 Settings 滑动：旧 stock server 884 帧/14.75s = 59.86fps（中位 16.60ms，p95 21.08ms），新 server `p120.mp4` 1705 帧/14.74s = 115.6fps（中位 8.33ms，p95 9.34ms，p99 11.86ms），ffmpeg `-xerror -err_detect explode` 全片 rc=0；wrapper 自测 `wrapper.mp4` rc=0。码率请求 2M/8M/16M 实测约 9.2/19.3/31.4Mbps，wrapper 默认 8M。
- 最终部署（2026-12-26 15:00）：`0c261ef` 已推送 `origin/main`，真实 nixos-config `flake.lock` 更新到 `0c261ef`（本地 commit `3f8a5f4fe`，未推送 master），并执行 `nix run .#colmena -- apply --no-substitute --on venus`。部署闭包 `mpnpwl9pw9c08jl2c6g92fixd9lfgbqi-nixos-system-venus-27.05pre1143916.23bf3288d87f`，同时启用 `4220d0d` 本地直显；kernel/initrd/venus-boot.img 与上闭包相同，未重启，current=mpnpwl9…、booted=53xgwjfa…（7.3.8）。`systemctl --failed` 0 项，`podman-redroid`、`cage-tty1`、`venus-redroid-fps`、`redroid-poststart` 全 active；容器 logcat `Calling main entry VenusDisplay`、`DisplayDeviceRepository: Display device added: venus-direct 720x1280 renderFrameRate 60.0`，宿主 cage 日志 `venus-direct: Wayland DMA-BUF v3, touch=1`、`stride=3072 format=AB24`。
- 同时运行本地直显时远程 scrcpy 15 秒滑动（`~/.cache/ai-agent/venus-remote/realrun/real120.mp4`）：1579 帧 / 14.81s = 106.55fps，中位 8.50ms，p95 16.23ms，p99 17.13ms，ffmpeg `-xerror -err_detect explode` rc=0；scrcpy virtual display `fps=120.00001`，display 0 `renderFrameRate=120.00001` / `activeMode=120.00 Hz`。默认 adb 5037 出现 stale offline，验证改用独立 adb server 5041。
- 遗留：客户端 scrcpy 版本必须 5.0.1（server 版本握手）；客户端显示刷新率需 ≥120Hz 才看得到 120fps；未做 GUI 端真实延迟测量（仅录屏时间戳/帧间隔）；本地直显面板显示与触摸需用户实机确认；nixos-config `3f8a5f4fe` 未推送。

## M30（2026-12-26）：电源键开关本地直显

- 需求：短按电源键等同熄屏 —— 关掉本地直显（cage + venus-direct），再按恢复；要能抗抖，快速连按不能把状态搞乱。
- 实现：`nixos/venus-powerkey.py`（`writers.writePython3Bin` + evdev）+ `nixos/venus-powerkey.nix`（`venus-powerkey.service`，fleet 用 `lantian.harden` 的 network preset、`enableConfinement = false`）。只抓名字含 `pwrkey` / `power button` 且带 `KEY_POWER` 的设备（`pmic_pwrkey` = `/dev/input/event3`）；`uinput-goodix` 也声明 `KEY_POWER`，必须靠名字排除，否则会抢指纹手势设备。开关状态每次从 `systemctl is-active cage-tty1` 读，不记标志位，daemon 重启也不会漂。关：`systemctl stop cage-tty1`（连同 venus-direct 客户端一起收掉，Android 侧 `VenusDisplay` 进程同时退出）→ `/etc/venus-bl-toggle.sh off`（brightness 0）。开：`start` → `... on`（恢复保存的 128）。
- 抗抖：只认 `value == 1`（忽略 autorepeat 2 与 release 0）；切换进行中的按键直接丢弃；一次切换完成后 0.8s 内的按键丢弃。切换在独立线程里跑，事件循环一直在读，按键不会因为 `systemctl` 阻塞而堆积。`_worker` 用 try/finally 清 busy，单次失败不会把按键永久锁死。
- 两个实测踩到的坑：①`/etc/venus-bl-toggle.sh` 由 `environment.etc` 生成、没有 shebang，直接 exec 报 `OSError: [Errno 8] Exec format error`，结果是 cage 停了、背光没关、busy 永久置位（所有后续按键都回 "switch in progress"）——改成 `/bin/sh <script>` 并用 finally 清标志；②按 `KEY_POWER` 位图选设备会把 `uinput-goodix` 一起抓走。
- 部署：venus-mainline `a657e12`，真实 nixos-config lock 指向它（本地 commit 未推送），`colmena apply --no-substitute --on venus` → 闭包 `zai21nahgnglmz1spq9yckxz80gd175p-nixos-system-venus-27.05pre1143916.23bf3288d87f`；kernel `7zz0w1wh…`、initrd `jf4xrsqp…`、venus-boot.img `15hwvp4m…` 与上一闭包相同，未重启，booted 仍 `53xgwjfa…`；`systemctl --failed` 0，`podman-redroid` / `cage-tty1` / `venus-powerkey` / `venus-redroid-fps` / `redroid-poststart` 全 active。
- 验证（`~/.cache/ai-agent/venus-remote/pkoff/`）：设备端 `modprobe uinput` 后用 evdev 建 `venus-test-pwrkey` 合成设备注入按键（daemon 2s 扫描会认领）：按 1 次 → `cage=inactive brightness=0 app_process=0`；再按 → `cage=active brightness=128 app_process=1`；连按 3 次 → 只切换 1 次，另两次分别记 `switch in progress` 与 `debounce`；第 4 次按回亮。背光 0 时面板全黑，但远程 scrcpy 不受影响：本地直显关闭期间 10s 滑动录屏 1149 帧、`ffmpeg -xerror` 解码 rc=0。
- 现场备注：设备上有一个 12-25 23:06 手工起的 `adb -L tcp:5037 fork-server server`，把 udp/5353 绑在 wildcard 上，触发 fleet 的 `port-audit` 违规，使 `colmena apply` 以 exit 4 报失败（激活其实已生效）。已 kill 该进程（非 systemd 单元，需要时 `adb start-server` 可重建），之后两次 apply 干净返回 0。

## M31（2026-12-26）：机型伪装为骁龙 8 Gen 3 旗舰

- 需求：让 app 把 venus 上的 reDroid 识别成骁龙旗舰，从而解锁其最高帧率档位。
- 现状问题：镜像自带身份是 `redroid / redroid_arm64`，`ro.build.flavor=redroid_arm64-userdebug`、`ro.build.tags=test-keys`、没有任何 `ro.soc.*`；游戏/引擎通常按 `Build.MANUFACTURER/MODEL/DEVICE` 查白名单，并用 fingerprint 里的 `userdebug`/`test-keys` 判定为模拟器，直接落到最低档。
- 做法：镜像本身不动，加一个 Magisk props 模块 `nixos/venus-redroid-props/{module.prop,system.prop}`，只读挂到 `/data/adb/modules/venus-props/`；magiskd 在 post-fs-data 阶段读 `system.prop`，此时 property service 还没冻结 `ro.*`。目录与占位文件由 `systemd.tmpfiles` 在 `/data` 这个 bind mount 里预建（挂载点必须存在），实际内容来自 store，`/data` 本体仍是持久卷。
- 伪装目标（两次迭代）：先做小米 14（`23127PN0CC` / `houji` / SM8650 / `OS1.0.7.0.UNCCNXM`），再按用户要求换成小米 18 Pro Max（`2611FPNFAG` / `madrid` / **SM8975** Snapdragon 8 Elite Extreme Gen 6 / HyperOS 4 `OS4.0.100.1.XEOCNXM`，真机 1208×2624@480）。写入 `ro.product.{brand,manufacturer,model,device,name}` 的全分区版本（system/vendor/odm/product/system_ext/vendor_dlkm）、`ro.product.marketname`、`ro.soc.manufacturer=Qualcomm`、`ro.soc.model=SM8975`、一致的 `Xiaomi/madrid/madrid:17/CP1A.260105.001/OS4.0.100.1.XEOCNXM:user/release-keys` fingerprint（`ro.build`/`ro.product.build`/`ro.vendor.build`/`ro.odm.build`/`ro.system.build`/`ro.system_ext.build`/`ro.bootimage.build` 全同），以及配套的 `ro.build.description/flavor/type=user/tags=release-keys/id/version.incremental`。
- 数据来源（都在网上核实，不靠记忆）：`xmfirmwareupdater.com/firmware/<codename>` 给出 madrid = Xiaomi 18 Pro Max、SM8975、HyperOS 4 `OS4.0.x`（Android 17）；`FlyRenxing/xiaomi-market-spoof` 的 `DeviceIdentity.java` 给出真机 `device/product=madrid`、`model=2611FPNFAG`；`miyangyang/Skyward-madrid` 的 `devices/madrid.toml` 写明「the phone reports ro.soc.model SM8975」并给出 `wm size 1208x2624`、density 480。**两处仍是推断**：fingerprint 里的 `ro.build.id`（`CP1A.260105.001`）拿不到真机 dump；`ro.board.platform`/`ro.product.board` 没有可靠来源，故意留空而不是写 SM8650 的 `pineapple`。`ro.build.version.release/sdk` 保持 14/34（容器确实是 Android 14，app 读的是 SDK_INT），所以 fingerprint 里写 `:17/` 但平台仍是 14 —— 这是自洽性上无法同时满足的取舍，写进文档免得以后重复困惑。
- 刻意不动：`ro.hardware*=redroid`、`ro.hardware.egl=mesa`、`ro.hardware.vulkan=freedreno`、`ro.hardware.gralloc=gbm` 与 cmdline 的 `androidboot.*` —— 它们决定 HAL 与 init rc 的选择，改了会掉 HAL。代价：`ro.hardware=redroid` 本身仍是可被专项检测的特征。
- 验证：先手工在 `/data/adb/modules` 建同一模块并 `systemctl restart podman-redroid` 试通，再改成声明式部署。部署后闭包 `njn8sraad043wais66n3cm2n92x28pi3-nixos-system-venus-27.05pre1143916.23bf3288d87f`（venus-mainline `bc35162`），kernel/initrd/boot.img 未变、无重启、booted 仍 `53xgwjfa…`、`systemctl --failed` 0。`getprop` 实测 manufacturer=Xiaomi、model=23127PN0CC、device/name=houji、fingerprint 为 houji user/release-keys、soc=Qualcomm/SM8650、board.platform=pineapple、build.type=user、tags=release-keys；`podman inspect` 确认两条 Mounts 指向 `lmshf8wa…-venus-redroid-props`（只读）；SurfaceFlinger 仍 `activeMode=120.00 Hz`、`peak_refresh_rate=120`、`debug.stagefright.ccodec=4`；cage/venus-powerkey/venus-redroid-fps 全 active，GMS/Vending/venus-direct 共 5 个进程存活；scrcpy 8 秒滑动 901 帧（~114fps），`ffmpeg -xerror` 解码 rc=0。
- 遗留/风险：Play Integrity/设备认证可能因换掉 fingerprint 进一步受限（本来就未认证）；游戏最终是否给出高帧档要看它自己的白名单，需要用户实机确认。换目标机型只改 `nixos/venus-redroid-props/system.prop` 一处（改完重新部署），不需要重建镜像。

## M31 续（2026-12-26）：用真实游戏遥测校准伪装

- 手段：直接看游戏自己上报什么。设备里装着崩坏：星穹铁道（`com.miHoYo.hkrpg` 4.8.0），启动后 `logcat` 里米哈游 SDK 的 `ComboTraceProxy` 把 `deviceInfo` 整串打出来，这就是米哈游（以及同类 Unity 游戏）实际采集的字段。
- 首轮实测（伪装成小米 14 那版之后、改成 madrid 之后）：`{"processorCount":8,"ramCapacity":11125,"processorType":"|SM8975|redroid","deviceName":"redroid14_arm64","deviceModel":"2611FPNFAG","systemInfo":"34","deviceSciX":"1184","deviceSciY":"720"}`。结论：`deviceModel` 已经是我们写的 `2611FPNFAG`（伪装生效），但仍有两个泄漏——`processorType` 第三段是 `ro.hardware`（`redroid`），`deviceName` 是镜像原来的 model 名（后来随 `ro.build.product` 修正变成 `unknown`）。
- 据此补的 props（已部署）：`ro.build.product=madrid`、`ro.build.host=c3-miui-ota-bd045.bj`、`ro.build.user=builder`、`ro.debuggable=0`。`ro.hardware` **不能动**：`/vendor/lib64/hw` 里是 `gralloc.redroid.so` 与 `hwcomposer.redroid.so`，`hw_get_module` 按 `ro.hardware` 拼模块名，改了会掉 gralloc/HWC。
- `ro.debuggable=0` 的副作用：adbd 不再认 `ro.adb.secure=0`，adb 变成未授权。解决办法是把主机公钥做成只读挂载 `/data/misc/adb/adb_keys`（`nixos/venus-redroid-props/adb_keys`，0640 shell:shell，父目录由 tmpfiles 建）。加新客户端就追加它的 `~/.android/adbkey.pub`。验证：`adb -P 5041 -s 192.168.0.68:5555 shell id` 仍是 `uid=2000(shell)`、`getprop ro.debuggable=0`。
- 仍然对不上的：GL 侧是 `freedreno / FD660 / OpenGL ES 3.2 Mesa 24.0.8`（`dumpsys SurfaceFlinger` 原句），真机是 `Qualcomm / Adreno (TM) ...`；Vulkan 侧 `Turnip Adreno (TM) 660`。腾讯系（王者荣耀/和平精英）按 GPU 档位决定画质与帧率上限、按 `Build.MODEL` 查高帧白名单；米哈游的帧率上限是游戏自己的设置项（`IRedDragonICY/hsrgraphicdroid` 就是 root 改星铁设置 JSON 里的 `FPS` 键来解 120），不是机型白名单。所以「改机型」只对腾讯系这类白名单有效，米哈游还得改游戏设置。

## M32（2026-12-26）：per-app 伪装换成 MirageForge（Zygisk）

- 动机：全局 props 只能骗 `getprop`；崩坏：星穹铁道的 Unity 直接在 `libunity.so` 里读 `GL_RENDERER`/`GL_VENDOR`/`GL_VERSION`，还从 binder 拿 `ActivityManager.getMemoryInfo`、`DisplayInfo.supportedModes`，这些只改 `ro.*` 碰不到。
- 选型：`jjh138792/MirageForge` 1.4.0（Zygisk 模块，GPL-3）。它给每个应用单独做机型/GPU/内存/刷新率伪装，属性引擎有 `hook`/`cow`/`mount_ns` 三种，GPU 支持 GLES/Vulkan/OpenCL 三段独立覆盖，还有探针能把"目标应用到底查了哪些属性和文件"打出来。ZIP sha256 `361c0dd37fcd051a4df8d3d59494039b7ad650a6e3fc4bec389b41ded980e69b`。
- 安装（一次性，记录在案）：`magisk --sqlite 'insert or replace into settings(key,value) values("zygisk",1)'` 打开内置 Zygisk，重启容器后 `magisk --install-module /sdcard/Download/MirageForge-1.4.0.zip`。容器是 privileged（`CapEff=0x1ffffffffff`、`unmask=all`），Zygisk 能注入；启动日志里 zygote 仍会打印 `Unsupported native bridge API in libzygisk.so`，但注入实际生效（见下）。
- 数据面是本仓库管的：`nixos/venus-redroid-spoof.nix` + `madrid18pm.tpl`。模板由本机 `clone-device` 得到我们的 madrid 身份，再覆盖 `GL_VENDOR=Qualcomm`、`GL_RENDERER=Adreno (TM) 660`、`VK_DEVICE_NAME=Adreno (TM) 660`、`MAX_REFRESH_RATE=120`、`RAM_GB=16`、清空 `CUSTOM_PROPS`。`venus-redroid-spoof.service` 在开机后写入模板并给 `venus.redroidSpoof.packages` 里已安装的应用跑 `route set ... --prop-mode mount_ns --gpu-mode safe --fps 120`；2026-12-26 实跑输出 `spoofed com.miHoYo.hkrpg`。
- 验证（星铁 4.8.0）：`runtime_status.json` 里 `propEff=mount_ns`、`propVerified=84`、`vfsMounted=44/44`；`launch_history.log` 记录 `com.miHoYo.hkrpg|2611FPNFAG|Adreno (TM) 660|16GB`；探针 `probe_events.log` 里 Unity 的读取被逐条捕获：`[GLES] GL_RENDERER => Adreno (TM) 660`、`GL_VENDOR => Qualcomm`、`[AM_MEMINFO] 16GB`、`[DISPLAY_FPS] supportedModes => 120Hz`；`mirageforge_cli audit com.miHoYo.hkrpg` 六项硬指标全 PASS（私有挂载命名空间、0 属性脏页、DLCLOSE 零驻留、宿主 0 污染）。
- 顺带得到的"这两家到底读什么"的实测清单（星铁进程）：`ro.kernel.qemu`、`ro.hardware.gralloc`、`ro.gfx.driver.0/1`、`ro.gfx.driver_build_time`、`ro.product.vndk.version`、`ro.mediacodec.{min,max}_sample_rate`、`gsm.version.baseband`、`gsm.sim.operator.numeric`、`persist.sys.timezone`、`ro.input.resampling`、`ro.dalvik.vm.isa.arm64`、`dalvik.vm.dexopt.secondary`；native 侧 `_SC_NPROCESSORS=8`、`ActivityManager.getMemoryInfo`、`DisplayInfo.supportedModes`。腾讯系没有装到机器上，只能按同样机制（机型白名单 + GPU 档位）处理，尚未实测。

## M33（2026-12-26）：容器的 Mesa 升到宿主机同版本（26.3.2）

- 背景：reDroid 镜像自带 Mesa 24.0.8（2024-05，`dumpsys SurfaceFlinger` 的 `GLES: freedreno, FD660, OpenGL ES 3.2 Mesa 24.0.8`），之后一年半的 freedreno/a6xx 改动都不在里面。
- 做法：`nixos/venus-redroid-mesa/` 用 NDK 交叉编出同版本 Mesa（`pkgs.mesa.version`）与 libdrm，模块 `venus-redroid.nix` 把它们作为容器 volume 挂进去：`/vendor/lib64/egl/libEGL_mesa.so`、`libGLESv2_mesa.so`、`/vendor/lib64/hw/vulkan.freedreno.so`、`/vendor/lib64/libgbm.so.1`、`/vendor/lib64/libdrm.so.2`，以及整目录替换 `/vendor/lib64/dri`（我们的 `libgallium_dri.so` + `msm/kgsl/..._dri.so` 符号链接 + `dri_gbm.so` + `libdrm.so.2`）。产物 33MiB（release + strip）。
- 实测踩到的六个坑（每个都让容器起不来或掉帧）：
  1. 镜像里的 `libEGL_mesa.so`/`libgbm` 链 `libdrm.so.2`，一开始链的是不带版本号 `libdrm.so` → 用 patchelf 改 SONAME 为 `libdrm.so.2`。
  2. `libEGL_mesa.so` 需要 `libgallium_dri.so`，但它不在 `/vendor/lib64/egl`；cross file 里加 `-Wl,-rpath,$ORIGIN,$ORIGIN/../dri,$ORIGIN/../egl`。
  3. `libgbm` 的 backend 目录是编译期写死的，默认写成了 Nix store 路径 → `-Dgbm-backends-path=/vendor/lib64/dri`，并把 `dri_gbm.so` 放进那个目录。
  4. 曾经把 backend 目录放到 `/data/gbm`（想避开只读的 /vendor）：`gralloc.gbm.so` 立刻 `failed to create gbm device`，SurfaceFlinger 崩溃循环、`sys.boot_completed` 永不为 1，`redroid-poststart` 4 分钟超时、colmena 以 exit 4 报失败。只能整目录替换 `/vendor/lib64/dri`。
  5. Android 里这库叫 `libgbm.so.1`，Mesa 产出的名字是 `libgbm_mesa.so` → 改名 + `patchelf --set-soname libgbm.so.1`。
  6. `.so.symbols` 空标记文件会被 `*.so*` 匹配到，`llvm-strip` 直接报 not a valid object file → 排除。
- 另外两个纯工程坑：meson 默认 `buildtype=debug`（-O0），libgallium 180MB、滑动只有 59.4fps；改 `--buildtype=release -Db_ndebug=true` + strip 后 33MB、104.4fps（Mesa 24 基线 106.55fps）。NDK 工具链是 x86_64 二进制，`meta.platforms` 会让 aarch64 主机拒绝求值、不加则被派到 opi5p 上跑失败 → 改成用 `import pkgs.path { system = "x86_64-linux"; config = pkgs.config; }` 实例化，产物照样进 aarch64 闭包。
- 验证：部署闭包（含本模块）后 `dumpsys SurfaceFlinger` = `GLES: freedreno, FD660, OpenGL ES 3.2 Mesa 26.3.2`；`screencap` 687KB；星铁 4.8.0 能起（3 个进程）；10 秒滑动 scrcpy 录屏 961 帧 / 98.9fps（中位 8.98ms），星铁后台运行 + 本地直显同开时 836 帧 / 87.4fps，`ffmpeg -xerror` 全片解码 rc=0；`systemctl --failed` 0 项。
- 证据：`~/.cache/ai-agent/venus-remote/mesa26/`（`m28b.mp4`、`m29.mp4`、`v26.mp4`、`final.mp4` 及 pts）、`apply9/10/11.log`、`/nix/store/5zs4hmgyw27zah1bhg3mq3j3kwx91r3a-mesa-android-aarch64-26.3.2`（手工验证用）。

## 定板（2026-12-26）：以 M33 这版为基线

- 基线：代码 rev `61cffb9`（其后只有文档提交）；nixos-config lock 指向该 rev（lock 提交未推送 master）；部署闭包 `ssj7ixls9ydlmwhm1s09dlj0c87kgafy-nixos-system-venus-27.05pre1143916.23bf3288d87f`，`current-system` = 该闭包，`booted-system` 仍 `53xgwjfa…`（内核/initrd/boot.img 未变，没有重启）。
- 单元：`systemctl --failed` 0；`podman-redroid`、`cage-tty1`、`venus-powerkey`、`venus-redroid-fps`、`venus-redroid-spoof`、`redroid-poststart` 全 active。
- 容器：`GLES: freedreno, FD660, OpenGL ES 3.2 Mesa 26.3.2`；`ro.product.model=2611FPNFAG`、`ro.soc.model=SM8975`；MirageForge 路由 `com.miHoYo.hkrpg → madrid18pm`（Adreno (TM) 850 / 120Hz / 16GB / Adreno 风格 GL_VERSION）。
- 性能：10 秒滑动 scrcpy 录屏 961 帧 / 98.9fps（中位 8.98ms，仅本地直显）；星铁后台 + 本地直显同开 836 帧 / 87.4fps（中位 9.83ms）；`ffmpeg -xerror` 全片解码 rc=0。
- 清理：设备上 `/nix/persistent/var/lib/redroid/local/tmp` 的实验残渣（`mesa26..29`、`shot*.png`、`s24/s29/s30`、`v.png`）已删，776M → 2.5M；MirageForge 探针已关（`META:ENABLE_PROBE=0`）。
- 后续改动要动内核/DTB/initrd 或换机型时，以本节作为回退参照。

## M34（2026-12-27）：dragon-q8b 共用同一套 reDroid 配置

- 新增 `nixosModules.reDroid`（= `venus-redroid.nix` + `venus-redroid-spoof.nix`，不含内核/DTS/面板），只依赖 `lantian.redroid`，任何 Adreno 板子都能用；`nixosModules.venus` 仍然包含全部 venus 硬件。
- nixos-config 的 `hosts/dragon-q8b`（Radxa Dragon Q8B，SC8280XP，Adreno 690）：加 `inputs.venus-mainline.nixosModules.reDroid` 与 `lantian.redroid.hardwareDir = inputs.venus-mainline + "/nixos/venus-redroid-hw"`，于是容器 cmd（720×1280@120）、Mesa 26.3.2 挂载、机型伪装 props、MirageForge 模板/路由都与 venus 相同。
- 部署：`colmena apply --on dragon-q8b` 成功（闭包 `0s7r8xx9z0dfc2745lc3d4nmpxx927by`）。设备上 `/dev/video0`、`/dev/video1`、`/dev/dma_heap` 本来就存在，卷挂载不需要改。MirageForge 1.4.0 用同样的 `magisk --install-module` 装好（`zygisk=1`），`venus-redroid-spoof` 写入 `madrid18pm.tpl` 并 active；该机没装游戏，`routes.db` 为空。
- 验证（dragon-q8b）：`GLES: freedreno, FD690, OpenGL ES 3.2 Mesa 26.3.2`（原为 Mesa 24.0.8）、`activeMode=120.00 Hz`、`ro.product.model=2611FPNFAG`、`ro.soc.model=SM8975`、`ro.boot.redroid_fps=120`、`screencap` 正常（61-101KB）、adb 经 `adb_keys` 授权可用、`systemctl --failed` 0；venus 同 rev 重新部署（闭包 `xmbk8fv0blcdijlnzmall4lhfrw23wmz`），Mesa 26.3.2 保持。
- 未解决：q8b 上 scrcpy 流只有 ~10fps（帧间隔恒 100ms，SF 自己报 `refresh-rate 120.00 Hz`），venus 同配置是 ~99fps。q8b 没有本地显示消费者，怀疑是该板 SF 没有 vblank 源、按 100ms 定时器出帧；未继续深挖，记为遗留。另注：该板 system_server 每次启动会 `fs_prepare_dir failed on /mnt/user/0: Read-only file system` 崩一次再自愈（镜像里 `/data/mnt` 不存在），与本次改动无关。
