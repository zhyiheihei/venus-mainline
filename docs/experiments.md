# 实验登记表

纪律见 `AGENTS.md` §6（单变量）与 §7（日志）。六件套 md5 缺一项即视为无效实验。

## 当前状态

本文件是实验登记流水，最新条目在末尾；里程碑与当前设备状态见 `docs/milestones.md`（最新 M10）
与 `AGENTS.md`。下面 2026-11-13 的状态表保留作历史。

| 项 | 值 |
|---|---|
| `boot_b` | F 镜像（`19976beee118cc8e88148b5521cc2807`），跑起来后不可达 |
| 设备 state | `none`（ping / 22 / 2222 / fastboot 全无；Windows `18D1=0`、`COM=0`） |
| 回滚镜像 | `/persistent/root/*.img` 已全部改名 `*.disabled`，不会再覆盖 `boot_b` |
| 观测 | `venus.debug.enable = true`；stage-1 dump / stage-2 journal / pstore 全部落盘 |

## 基线（已知可用的参照物）

| 件 | 值 |
|---|---|
| 救援系统闭包 | `3kzw2kh75n7cgrc66xg9vp42jcbs0czj-nixos-system-venus-25.05.20260102.ac62194` |
| 救援内核 Image | `8b2924094ca196c92fcba2823c8e6868`（= `~/.cache/venus-kernel/linux-build` 的产物） |
| 救援内核 DTB | `fecd5b9962584837f834d2c118eb6ef8` |
| 救援表现 | 桌面可用、**WiFi 正常（本会话全程靠它取日志）**、Windows 侧看不到其 USB |

## 已排除（附证据）

| 假设 | 结论 | 证据 |
|---|---|---|
| kernel-config 的 13 项增量（RFKILL/ZRAM/MPTCP/NFT/WIREGUARD 等） | 排除 | 用冻结内核内嵌 config 重建仍崩；且救援 config 与我们只差这 13 行 |
| debug 内核项与 console 洪泛 | 排除 | cmdline 退回 `loglevel=7` 仍崩 |
| nix `manualConfig` 构建路径 | 排除 | 老流程纯 `make` + 交叉 gcc 重建仍崩 |
| 编译器/工具链版本 | 排除 | 三个内核 `Linux version` 行都是 GCC 15.3.0 + binutils 2.46 |
| 补丁漏打 | 排除 | 补丁自检通过；日志认到 `wcn6855 hw1.1`、chip_id、fw_version |
| 本地树有未提交改动 | 排除 | 缓存树 vs 纯净 7.2.6 全量 diff，只有补丁脚本改动 |
| 固件文件不同 | 排除 | 两闭包 `ath11k/WCN6855/hw1.1` 各文件字节数一致 |
| BT 固件缺失 | **已修** | 旧闭包有 `qca/wcnhpbtfw10.tlv`、现闭包缺；补入真实文件后日志变为 `QCA Downloading …` 成功 |
| DTB 差异 | 排除 | E2：只换救援系统 DTB（`fecd5b99`）仍失败（21:01 轮） |
| 用户态 WiFi 脚本干预 | 排除 | F：`venus-wifi-power` / `venus-wifi-check` 默认关闭仍失败（21:11 轮） |
| 回滚镜像覆盖 `boot_b` | 排除 | 三个 `*.img` 已改名，E2/F 两轮仍失败 |
| 符号级内核差异 | 排除 | 11-09 构建与复现构建 `System.map`：183234 符号、顺序一致、代码符号跨距零差异 |
| `wlan_en` pinctrl 有害 | 排除（且证明必需） | exp1：删掉后 WiFi 芯片根本不上电、无 PCIe 端点 |

## 未解决

| # | 假设 | 下一步做法 |
|---|---|---|
| H1 | **Type-C 端口在 Linux 下处于 host/source 角色**，导致 USB device 模式永不枚举（串口拿不到、`18D1=0`） | 进救援读 `/sys/class/typec/*`、`/sys/class/usb_role/*/role`、`dmesg \| grep -iE 'typec\|ucsi\|altmode\|dwc3'`；再尝试 `echo device > /sys/class/usb_role/a600000.usb-role-switch/role` |
| H2 | 自建内核与 11-09 内核在运行期不等价（尽管符号表一致） | 把 11-09 的 Image + `modinst` 模块树接进闭包，做真正的 A/B |
| H3 | ath11k 固件崩与 WCN6851 供电时序（`wlan_en`/`bt_en` 与 PCIe 上电顺序）相关 | 需要 H1 打通后用串口在设备里逐项开关验证 |

## 实验记录

| 时间 | 唯一变量 | 结果 | 结论 |
|---|---|---|---|
| 11-13 14:19 | debug 内核 + debug cmdline | `firmware crashed: MHI_CB_EE_RDDM` ×3 | 崩因不在 debug 开关 |
| 11-13 14:55 | 冻结内嵌 config 重建内核 | 同上 | config 增量排除 |
| 11-13 16:07 | 老流程 `make` + 冻结 config | 同上 | 构建路径排除 |
| 11-13 16:16 | 自建内核 + 证明版 DTB | 同上 | DTB 不是唯一原因 |
| 11-13 16:40 | exp1：删 `wlan_en` pinctrl | 系统正常到 `network.target`，但无 PCIe 端点、无 BT 固件下载 | pinctrl 必需 |
| 11-13 17:07 | 复现内核（缓存树 + 证明 config + 内嵌 initramfs） | Image 尺寸与证明版逐字节相同；initrd 阶段 `initrd-find-nixos-closure` 失败 → emergency | 内嵌 initramfs 破坏闭包发现 |
| 11-13 17:24 | 复现内核 + 加 `/bin` 预置 shim | `initrd.log` 无新内容（顺序环把 initrd 卡死） | 无效实验（自我 bug），已移除该 shim |
| 11-13 20:15 | C：补 QCA 固件 + 交叉内核 + debug 观测 | 进到 stage-2、桌面；`venus-acm: UDC=a600000.usb state=configured`；ath11k 仍崩 | 固件补齐有效；串口在设备侧起来过 |
| 11-13 20:36 | 去掉 PCIe 重训循环 + wifi-check 只记录 | 12×20s ping 全 down，无日志 | 无效实验（拿不到日志） |
| 11-13 21:01 | E2：只换 DTB 为 `fecd5b99` | 12×20s ping 全 down，`18D1=0` | **DTB 排除** |
| 11-13 21:11 | F：关掉 wifi-power / wifi-check | 12×20s ping 全 down | 用户态干预排除 |

## 资产

- `~/.cache/venus-kernel/linux-build/`：11-09 构建的完整产物 —— `vmlinux`(150MB)、
  `System.map`(7.5MB)、646 个 `.ko`、`Image`(43325952，md5 `8b292409`)、`.config`、
  逐文件的 `.cmd`。**这份 Image 就是救援系统正在跑的、WiFi 正常的那个内核。**
- `~/.cache/venus-kernel/modinst/`：由上面这棵树 `make modules_install` 出来的模块树
  （`lib/modules/7.2.6/`，646 个 `.ko` + `modules.dep`），与 `8b292409` 的 vermagic 匹配。
- `repro/`：复现构建（缓存树源码 + 指定 config + 可选内嵌 initramfs），输出
  `Image`/`venus.dtb`/`config`/`System.map`/`vmlinux`。
- `~/venus-logs/20261113-1621|1643|1709|1905|1918|2025/`：各轮完整 journal 与 `venus-debug/`。

## 下一步队列（按优先级）

1. **H1：读 Type-C / usb_role 状态**（需一次 fb，只读，不刷机）。这是解锁串口的关键，
   串口一通后续所有 WiFi 调试都能在设备里做。
2. H2：把 `linux-build` 的 Image + `modinst` 接进闭包做内核 A/B（需解决 kernelPackages
   接线；先做，不占用设备轮次）。
3. H3：WiFi 供电时序验证（依赖 1）。

## 2026-11-16 · 26.11 线：WiFi 根因定位（已解）+ 冷启动未通过（待查）

**假设**：26.11 上 wlan0 一直 `unavailable`，怀疑是 WiFi 上电链路没跑起来。

**唯一变量**：WiFi 栈实现（NetworkManager → wpa_supplicant），逐项读日志定位。

**判据（事先写死）**：L1 `PCIe Gen.3 x1 link up`；L2 `ath11k_pci ... wcn6855 hw1.1`；
L3 `/sys/class/net/wlan0` 出现并能拿到 192.168.0.150。

**结果**

1. L1/L2 一直正常，L3 不满足。NetworkManager 日志给出确切原因：
   `Couldn't initialize supplicant interface: Failed to D-Bus activate wpa_supplicant service`；
   改走 `networking.wireless`（wpa_supplicant）后，unit 启动失败于
   `Failed to set up mount namespacing: /dev/rfkill: No such file or directory`，
   `Main process exited, code=exited, status=226/NAMESPACE`。
2. 内核侧证据：`zcat /proc/config.gz | grep RFKILL` → `# CONFIG_RFKILL is not set`，
   `/dev/rfkill` 不存在；而 nixpkgs 的 `wpa_supplicant.service` 把 `/dev/rfkill`
   写死在 `BindPaths` 里。
3. 修复验证：25.05 用户态下 switch 到 26.11 闭包，手动
   `mknod /dev/rfkill c 10 242` + `systemctl restart wpa_supplicant` →
   `wlan0 UP 192.168.0.150/24`，`iw dev wlan0 link` 报 2401.9 MBit/s 160MHz
   HE-MCS11 NSS2，SSH 可用，`systemctl --failed` 空。L3 通过。
4. 另一个独立缺陷：`/etc/venus-wifi-setup` 第 24 行
   `nmcli connection up <WIFI_SSID>` 的占位符导致脚本语法错误，上电逻辑后半截不执行。已修。

**未通过的一步（本轮失败，标记为无效实验）**

把 `boot.img` 的 `init=` 从闭包绝对路径改成 `/nix/var/nix/profiles/system/init`、
profile 指向 26.11 闭包 `4n9rca37…` 后冷启动：设备黑屏，无 ping、无 COM3、
Windows 侧 fastboot 也看不到设备。**没有串口日志，无法判定死在哪一段**，
按实验纪律记为无效实验，不据此下任何结论。

**回滚**：`fastboot flash boot_b boot-1025c.img`（md5 `4A80CD35…`）+ reboot，
已验证 3 次回到 25.05 + WiFi + 串口。

**下一步**：先进 fastboot 刷回 `boot-1025c.img` 取得串口，再在 25.05 下
用同一内核/initrd 组合逐步验证 26.11 闭包的 stage-2 是否真能起、
`boot.initrd.systemd.services.venus-serial` 是否生成了 gadget。

## 2026-11-17 26.11 冷启动系列（全部失败，附原因归类）

| # | 六件套 / 做法 | 结果 | 结论 |
|---|---|---|---|
| 1 | 26.11 闭包 + fastboot boot.img（`init=` 指设备上不存在的闭包） | 全暗，无 COM | **无效实验**：stage-1 找不到闭包会自己扫盘挑一个，实际跑的是旧闭包 `fsr1cmy9` |
| 2 | 同上 ×2（boot-wifi / boot-defer） | 全暗 | 同上，仍然跑旧闭包；我的三次"修复"从未执行 |
| 3 | 26.11 旧闭包 `fsr1cmy9` 正常冷启动 | 有 COM、stage-2 起来、`wpa_supplicant active`、`0 failed units`，但 `ip addr` 只有 `lo` | 有效实验：`journalctl -b \| grep -c pcie` = **0**，`qcom-pcie` 整场未 probe → 无 wlan0 |
| 4 | 新闭包 `2zhn169g` 用 **kexec** 从 25.05 跳入 | 全暗，无 COM | 无效实验：kexec 路径下连 initrd 的 gadget 都没建起来，无法判断闭包好坏 |
| 5 | rescue6（initrd 内 root shell） | 稳定，能在 COM6 上跑命令、只读挂载 rootfs | **有效取证手段**，落盘日志链路可用 |

关键教训：
- 刷 boot.img 之前必须确认 `init=` 指的闭包 `nix-store --check-validity` 通过、确实在设备上；否则 stage-1 会静默回落到别的闭包。
- 用 kexec 做 A/B 在这台机上不可靠（本次无 COM、无任何日志），boot.img 才是唯一可靠入口。
- 26.11 的真实卡点是 PCIe 不 probe；判定证据是 `journalctl -b | grep -c pcie` 与 `cat /sys/kernel/debug/devices_deferred`。

## 2026-11-17 14:53 26.11 新闭包 si5mkkj9 冷启动（boot_b dd，全程自服务）

六件套：kernel+initrd+dtb 全部来自 si5mkkj9；cmdline `init=/nix/store/si5mkkj9…/init`，
`loglevel=8`。boot_b 由 25.05 侧 dd 写入并回读 md5 一致（f821865d…），未用 fastboot。

结果：重启后 3 分钟内 ping 全无、**COM 全无**（initrd 的 ACM gadget 都没出现）。

与之前 fsr1cmy9 那几次（有 COM、stage-2 起、只是没 wlan0）相比，这次连 initrd 都没到，
说明差异在**新构建的内核本身**（本次 config 加了 PSI/BPF_LSM/AUTOFS4/EROFS/VXLAN/
CHECKPOINT_RESTORE/APPARMOR/HARDENED_USERCOPY/FORTIFY_SOURCE），而不是用户态脚本。

下一步必须先做「变量隔离」：
1. 新内核 + 25.05 initrd + init=25.05 → 若能起 WiFi，说明新内核可用，问题在 26.11 initrd；
2. 旧内核（手编）+ 26.11 initrd + init=26.11 → 若能起 COM，说明问题在内核 config 新增项。

本次同时修复了一个真 bug：`/etc/venus-wifi-setup` 里 `$D` 从未定义（脚本 `set -u`），
导致 PCIe unbind/bind 兜底重训**从未执行过**；已补 `D=/sys/bus/platform/drivers/qcom-pcie`，
并新增 `regulator-wlan-en-ctl` 使能（exp1 已证明缺 wlan_en 时芯片完全不上电）。

## 2026-11-18 26.11 WiFi 打通（有效实验，里程碑 M2）

| 项 | 值 |
|---|---|
| 假设 | 26.11 上 `wlan0` 不出现/不通，是用户态配置问题，不是内核或 DTB |
| 唯一变量 | `20-wlan0.network` 合并 MAC 后重建闭包（其余五件同源） |
| 六件套 | kernel/initrd/dtb 全部来自 `kh69hbzs…`；`init=kh69hbzs…/init`；boot.img md5 `b27358a998499649de58f4b19cad5b34` |
| 判据 | L1 `wlan0` 目录存在；L2 有 IPv4 `192.168.0.150`；L3 SSH 可登录 |
| 结果 | L1/L2/L3 全通过，冷启动 2/2 |
| 结论 | 成立 |

关键日志原句：

```
systemd-networkd[466]: wlan0: Configuring with /etc/systemd/network/10-wlan0.network.
systemd-networkd[466]: wlan0: Connected WiFi access point: moli-1004-backup (be:fc:e7:9e:e8:d5)
wpa_supplicant[737]: wlan0: CTRL-EVENT-CONNECTED - Connection to be:fc:e7:9e:e8:d5 completed
ath11k_pci 0000:01:00.0: wcn6855 hw1.1
ath11k_pci 0000:01:00.0: fw_version 0x11008104 ... WLAN.HSP.1.1.c3-00260-...
```

反证：`ip -br addr show wlan0` 在修复前只有 IPv6（`fc00:…`、`240e:…`），
说明链路与关联都正常，缺的只是 IPv4 —— 因此此前所有"WiFi 没通"的判断都被这一条污染过。

## 2026-11-18 deadman 秒退（无效自动化，已修）

`venus-deadman.service` 每次在启动同一秒 `status=1/FAILURE`。原因：systemd 的 unit-script
带 `set -e`，而 `ip4=$(ip -4 … | grep -c 'inet ')` 在零匹配时 `grep` 返回 1，赋值失败即退出。
修法 `grep -c … || true`（闭包 `k6hxwm70`，已构建未部署）。
这是本轮之前反复需要人工进 fastboot 的直接原因。

## 2026-11-18 「开机几分钟就失联」的真因：deadman 误判（有效实验，已修）

| 项 | 值 |
|---|---|
| 现象 | WiFi 已连上（PING/SSH 正常、`iw link` 2401.9 MBit/s），设备仍在 4~5 分钟后自己重启 |
| 唯一变量 | 修 deadman 的 IPv4 检测方式 |
| 判据 | `/persistent/venus-deadman.log` 出现 `ip4=1`，且 10 分钟不回滚 |
| 结果 | 通过（闭包 `9a8mifab`；`ip4=1`，uptime 826s 仍在线） |

根因两条，都在 deadman 的判定里：

1. `ip -4 -br addr show` 的简要输出**没有** "inet" 字样
   （`wlan0            UP             192.168.0.150/24`），`grep -c 'inet '` 恒为 0 →
   永远判"无网" → 3 次后回滚重启。改用 `ip -4 addr show dev wlan0`。
2. `grep -c` 零匹配返回 1，配合 unit-script 的 `set -e` 会让脚本秒退；已加 `|| true`。

附：WiFi 认证抖动（同一现象的另一半）——AP 对该 SSID 广播两个 BSSID，
`…:d5` 可用、`…:d4` 认证不过；nixpkgs 为同一 SSID 生成两条 network 块
（一条含 SAE/FT-SAE）+ 全局 `pmf=1`，客户端会黏在 `…:d4` 上反复重试。
已改为单一 network 块并钉死 `bssid=be:fc:e7:9e:e8:d5` + `scan_freq=5180`，
实测 `journalctl -b | grep -c "e8:d4"` = 0。

## 2026-11-18 OTG 实验（结论：放弃，硬体风险）

| # | 假设 | 唯一变量 | 结果 | 结论 |
|---|---|---|---|---|
| 1 | dwc3 改 host 后 xHCI 能起来 | `dr_mode` peripheral→host（其余不动） | ✅ `lsusb` 出现 USB2(480M)/USB3(10000M) 两个 root hub，`dmesg` 有 xhci 7 行；WiFi 与启动均正常 | 成立 |
| 2 | 端口需 VBUS 才能枚举外设 | 加 `regulator-fixed`(pm8350 gpio8)+`regulator-always-on` | ❌ 黑屏、USB 全无、需人工进 fastboot | 无效实验（且危险） |
| 3 | VBUS 改为用户态可控（默认关） | `regulator-output` 包一层，`echo enabled` 打开 | ✅ `regulator-usb-vbus-ctl/state` 可写，`gpio8` 变 `out high`；但插 U 盘仍不枚举 | 部分成立：供电路径通了，枚举仍不通 |

关键分析：
- `dr_mode=host` 单独改是安全的，可作为将来参考（xHCI 正常）。
- 危险点在 VBUS：手机接 PC 时 PC 也在供 5V，`always-on` 造成两端对顶，
  触发端口保护 → 整机黑屏。这类实验必须断开 PC 数据线、用电池供电。
- 第 3 步即使供电开到位，插 U 盘仍无 `new high-speed USB device`，说明还缺
  vendor 侧的角色/ID 或 boost 时序（vendor 走 `extcon_usb1` + `usb2_vbus_boost`
  的 pinctrl 默认 `output-low` + 运行时切换），继续排查需要直接驱动 PMIC 供电电路。
- **用户明确不接受烧机风险，OTG 整项终止。** 仓库 DTS 与设备 boot 均回到
  `dr_mode = "peripheral"`（里程碑镜像 md5 `70e14e69afb887b924b2f9aba02f0110`）。

---

# 2026-11-19 根文件系统迁到 fleet 布局（tmpfs / + btrfs /nix）

六件套登记（三轮，闭包逐轮变化，kernel/dtb 始终同一份）：

| 轮次 | 假设 / 唯一变量 | 六件套 | 判据 | 结果 |
|---|---|---|---|---|
| A | 手拼 boot.img 的 cmdline 也能起 | 闭包 `lzwjmv8x`、kernel `7.2.6`、dtb `527c521e…`、boot.img `a3f911fe…`（cmdline **无** `root=fstab`）、dtbo_b 全零 | L1 串口 COM3 出现；L2 `wlan0`；L3 ping 192.168.0.68 | ❌ 三者全无，连 emergency shell 都没有（`venus-serial` 被 `initrd.target` 的 OnFailure 取消） |
| B | 只补 `root=fstab` 就够 | 同 A，仅 cmdline 换成 `tools/boot-img.sh` 生成的 `e714d59c…`（含 `root=fstab`） | 同上 | ✅ 15:07 启动到登录终端（证明 A 的唯一差异 = cmdline） |
| C | WiFi 失败是 AP 换信道 + psk 过期 | 闭包 `s0yms7ir`（去 `scan_freq`、`/persistent`→`/nix/persistent`、initrd 落盘修 bug）→ 再 `ikdxzx04`（grow 改 btrfs resize） | `wlan0 UP 192.168.0.68`，`iw link` 有速率 | ❌ 仍不通：`WPA: 4-Way Handshake failed - pre-shared key may be incorrect`、`WRONG_KEY` |

C 轮的决定性证据（同一台设备，串口里读到的原句）：

```
wlan0: Trying to associate with be:fc:e7:9e:e8:d5 (SSID='moli-1004-backup' freq=5300 MHz)
wlan0: Associated with be:fc:e7:9e:e8:d5
wlan0: WPA: 4-Way Handshake failed - pre-shared key may be incorrect
wlan0: CTRL-EVENT-SSID-TEMP-DISABLED id=0 ssid="moli-1004-backup" auth_failures=11 duration=120 reason=WRONG_KEY
```

- 「去掉 `scan_freq`」这条单独成立：改动后第一次就能 `Associated`（频段 5300），
  而之前是连扫都扫不到 —— 两个症状不同，是两条独立问题。
- psk 用**另一台已连上该 AP 的机器**（本机 NetworkManager 的 `moli-1004-backup.nmconnection`）
  对照：本机 8 字符，仓库里 25 字符，`DIFFERENT`。把本机那份写进 `configuration.nix` 后，
  设备上手动起 wpa_supplicant 立刻 `Connected to be:fc:e7:9e:e8:d5 … signal -32 dBm`，
  并且 `ip -4 -br addr show wlan0` 出现 `192.168.0.68/24`（networkd 静态地址自动生效）。

D 轮（最终验收）：闭包 `ikdxzx04…`、boot.img `c04066f9…`，冷启动后
`/`=tmpfs、`/nix`=btrfs+compress-force=zstd（225G）、`wlan0 UP 192.168.0.68/24`、
`systemctl --failed`=0、`udc=configured`/`ttyGS0` 存在、`MHI_CB_EE_RDDM`=0。
日志：`~/venus-logs/20261119-1600/`。

## 2026-11-21 · GPU（Adreno 660）

| 轮 | 假设 | 唯一变量 | 六件套 md5 | 判据 | 结果 |
|---|---|---|---|---|---|
| G1 | GPU 起不来是"固件找不到/加载时机"问题 | 固件落到 `qcom/`（含 zap）+ `msm` 从 initrd 移到 stage-2（同一件事的两半：`firmware_class.path=/run/current-system/firmware` 只在 stage-2 存在，拆开做没有意义） | 闭包 `i92ci8lcb…`、kernel 7.2.6（fleet 预编译 v0.1.0）、initrd 新（无 `msm.ko`）、dtb `527c521e…`、boot.img `6bc9157c…` | dmesg 出现 `loaded qcom/a660_sqe.fw` / `a660_gmu.bin`，且无 `gpu hw init failed` | 🔶 部分成立：sqe/gmu 载入、`Loaded GMU firmware v3.1.8`，但 `Unable to load a660_zap.mdt` → `gpu hw init failed: -2` |
| G2 | zap 找不到是因为 DT 的 `firmware-name` 少了 `qcom/`（adreno 读到该属性后直接 `request_firmware_direct()`，不走 qcom/→legacy 兼容） | 只改 DTS 一行：`&gpu_zap_shader { firmware-name = "qcom/a660_zap.mdt" }` | 同 G1，仅 dtb `51c4f6dd…`、boot.img `7cc56d7d…` | zap 载入且 glmark2 出分 | ✅ `vulkaninfo` = `Turnip Adreno (TM) 660`；`glmark2-es2-drm -b :duration=1` Score **188**，多数场景 190~230 FPS |

G2 的决定性日志（`dmesg`，同一台设备）：

```
[   11.955828] msm_dpu ae01000.display-controller: [drm:adreno_request_fw [msm]] loaded qcom/a660_sqe.fw from new location
[   11.957905] [drm] Loaded GMU firmware v3.1.8
[   12.219523] msm_dpu ae01000.display-controller: [drm] fb0: msmdrmfb frame buffer device
```

- G1 的失败句：`adreno_zap_shader_load: Unable to load a660_zap.mdt` 紧接
  `adreno_load_gpu: gpu hw init failed: -2` 与 `a6xx_gmu_set_oob: Timeout waiting for GMU OOB`。
- 显示在 G1/G2 都正常（DPU/DSI 与 GPU 固件无关），所以"屏幕上没花屏"不能当作 GPU 成功的判据。
- 回滚镜像：改动前设备 boot_b 整份留在 `out/boot-prev.img`（md5 `6f33dd3a…`）。

## E7（2026-11-22）：boot.img 由闭包自带、激活时自动写槽（单变量：部署路径）

假设：把 boot.img 的组装从"部署前手工"挪到"构建期 + 激活时 dd"，配合内核输入内容寻址，
则（a）用户态提交不再引起内核/initrd/boot.img 变化，（b）内核变更不再需要手工刷机。

唯一变量：部署方式（`tools/deploy.sh --boot-img` → `colmena apply`）。

判据（事先写死）：
- L1 `$closure/venus-boot.img` 与 `tools/boot-img.sh` 手工路径产出字节相同；
- L2 activation 日志里两个槽都 `verified`，且重复激活为 `already`；
- L3 重启后 `/run/booted-system` = 新闭包，GPU/WiFi/串口不回退。

结果：L1 成立（`0112be1de680c681887af76b438213c7`，39804928 字节，逐段 sha1 相同）；
L2 成立（见 `/nix/persistent/venus-boot-sync.log` 05:46:38~05:46:56）；
L3 成立（闭包 `3mfcjjfp…`，`Loaded GMU firmware v3.1.8`、`wlan0 UP 192.168.0.68/24`、
`serial-getty@ttyGS0` active、`systemctl --failed`=0）。

失败留档：
- G1 `stat -c %s` 对符号链接返回 58 → `image too small (58 bytes), skip`，未写槽（fail-safe 正确）。
- G2 首次 colmena apply 在激活阶段 `Could not acquire lock`（exit 11），手动 `switch-to-configuration
  switch` 返回 0，重跑成功。结论：两次激活重叠，与配置无关。

## M9（2026-12-10）：加密 swap（sda29）+ fastboot 恢复

| 项 | 值 |
|---|---|
| 改动 | 分区表尾部加 6 GiB swap `sda29`；persistent userdata 缩到 228.2G；swap 用 `randomEncryption`（dm-crypt plain），激活后 `/dev/dm-0` 6G，`zram0` 关闭 |
| 六件套 | 闭包 `iay2vr6hpnq45p0lpvv72gaccg9zgbk9-nixos-system-venus-27.05pre1131287.78cc855faf43`；boot.img `12ed4dd5f0cf481cb09a61ec7f026723`；与上一版仅 ramdisk +896KB |
| 结果 | `venus-boot-sync.log` 写两槽并 verified；重启后 `/run/booted-system` 为新闭包，`swapon --show` = `/dev/dm-0 6G`，`zramctl` 空 |
| 故障 | 09:39 重启进 fastboot（`current-slot:a`、`slot-unbootable:a:yes`、`slot-retry-count:a:0`）；用上一版镜像 `a68ebb02…` fastboot flash boot_a/b + `set_active a` 恢复；步骤见 `docs/milestones.md` M9 |

## M10（2026-12-24）：SM8350 Venus 硬件 H.264 编码接入 reDroid / scrcpy

| 项 | 值 |
|---|---|
| 唯一变量 | 内核/板级接入 `qcom-iris`（CP_NON_PIXEL IOMMU VMID 共享 + 编码器参数适配）+ 32 位 VAAPI 驱动挂载 |
| 固件/设备 | `qcom/vpu/vpu20_4v.mbn`；`/dev/video0` = `qcom-iris-decoder`，`/dev/video1` = `qcom-iris-encoder` |
| 验证 | 直接 V4L2 1280×720 NV12 编码 30/30 帧，109,131 字节 H.264（ffprobe High/level 41）；`vaInitialize`/`vaEndPicture` 成功；scrcpy 720×1280@60 `--no-audio` rc=0，logcat 走 `OMX.redroid.h264.encoder` |
| 闭包 / 镜像 | `fjhbri89kd9xcx9nq988n71xvrfn5kcm-nixos-system-venus-27.05pre1143916.23bf3288d87f` / boot.img `8e6a22c92f04e3407ea99cc778431434`（与上一版相同，未写槽） |
| 已知限制 | `scrcpy --record` / `screenrecord` 写 MP4 缺独立 CSD 失败；VAAPI 仅 32 位；解码/HEVC 未验证 |

证据与完整表格见 `docs/milestones.md` M10 与提交 `0252569`。

## M11（2026-12-24）：LPASS/Bolero/WCD9385/双 CS35L41 音频

| 项 | 值 |
|---|---|
| 唯一变量 | 内核补丁 0006-0009（lpass macros/swr、cs35l41 重试、tx-macro SWR_MIC、sm8250 双 amp）+ 板级 DTS 音频节点 + UCM2 |
| 闭包 / 镜像 | `8kzrbghrl4cvr3c6ndsngs5hk3w4sf9r-nixos-system-venus-27.05pre1143916.23bf3288d87f` / boot.img `0e09ba21411601b150c21c7ad8c8eee0`（41,410,560 B，两槽均写并读回校验） |
| 验证 | `card 0 [X11]: sm8250 - Xiaomi Mi 11`；双 CS35L41 与 WCD9385 probe；UCM `HiFi` + `Speaker`/`Mic1`；`aplay -D hw:0,0` rc=0；声学回环 rec1 ch0 1kHz amp 230.8 vs 基线 0（rms 149.9 vs 5.5） |
| 日志位置 | `~/.cache/ai-agent/audio-verify1.log`、`audio-play2.log`、`audio-loop2.log`；设备 `/nix/persistent/audio-test/` |
| 已知遗留 | 启动期 `wcd938x_codec` MBHC `ASoC error (-16)`/`adc timeout`/阻抗检测报错；顶麦通道 rec1 ch1 为 0；下一步转 `experiment/omnipha-upstream` 上游树 |

## M12（2026-12-24）：上游 omnipha 7.3.8 的音频单元复刻

| 项 | 值 |
|---|---|
| 唯一变量 | 内核源换为 `omnipha/linux-qualcomm-sm8350` 7.3.8（rev `57cdeee`）+ 上游 DTS/config；NixOS 侧适配 board-id/sound/固件 stage/remoteproc |
| 闭包 / 镜像 | `y9vzgpm8j81wd83q8fhvpr3vcdf3vqpi-nixos-system-venus-27.05pre1143916.23bf3288d87f` / boot.img `1ad73f02d1f26502f06e05d818a58bbf`（41,406,464 B，两槽读回校验一致） |
| 验证 | 重启后 7.3.8，`systemctl --failed`=0；adsp/modem/slpi running；`card 0 [X11]`；UCM HiFi rc=0；aplay/arecord rc=0；回环 rec1f ch0 1kHz amp=250.4 vs 基线 0.1；WiFi 5300/SSID `moli-1004-backup` |
| 日志位置 | `~/.cache/ai-agent/final-verify.txt`、`audio-up-loop.txt`、`deploy-branch3.log`、`audio-test/rec1f.wav` |
| 结论 | 上游 7.3.8 + NixOS 适配可启动并复刻音频单元；MBHC 启动报错、顶麦 ch1 为 0 与上游一致；旧 peripheral 串口 workaround 按用户决定不保留 |

## M13（2026-12-25）：批量接入上游 omnipha 已验证配置

| 项 | 值 |
|---|---|
| 唯一变量 | 不再逐硬件推进，直接启用 omnipha defconfig/rootfs 对应配置（蓝牙、GNSS、SLPI sensors、FP/TEE、触感、IR、NFC、相机、电源/UCSI） |
| 闭包 / 镜像 | `91s6cmrspzv58d8lk2znhymk4kis3w4s-nixos-system-venus-27.05pre1143916.23bf3288d87f` / `boot.img` `be265b98ef826297d98f42485e105759`（与 1b9m 相同，两槽读回校验） |
| 验证 | BT public-addr Powered yes；GNSS qmicli standalone；sensors 枚举 accel/gyro/mag/ALS/pressure，accel stream 5 帧；Goodix/TEE/触感/IR/NFC/相机 video0-16+/battmgr/UCSI 节点均在；音频/WiFi/三 remoteproc 回归通过 |
| 已知遗留 | ALS stream 触发 SLPI `SNS_SEE_I_*` 崩溃（疑 vendor sensor config v4 与 persist registry v6 不匹配）；iio-sensor-proxy claim light SEGV；压力 live stream 未在稳定窗口验证；并发 colmena 把 /run/current-system 切到 897f（booted 仍 91s6） |
| 日志位置 | `~/.cache/ai-agent/batch-verify1.txt`、`batch-verify2.txt`、`sensor-verify2.txt`、`sensor-test2.txt`、`cam-topo2.txt` |

## M17（2026-12-25）：启用 `&iris` DTB 并验证 V4L2 硬件解码

| 项 | 值 |
|---|---|
| 唯一变量 | DTB 补 `&iris { firmware-name = "qcom/vpu/vpu20_4v.mbn"; status = "okay"; }`，然后重启 |
| 闭包 / 镜像 | `7fjpkw14qd7aw90qqskqmvvvww3aap98-nixos-system-venus-27.05pre1143916.23bf3288d87f` / boot.img `ec6405a8ee630030172775d567d88820`（41,431,040 B，双槽读回校验） |
| 验证 | 重启后 `Iris Decoder` `/dev/video0`、`Iris Encoder` `/dev/video1`；`v4l2-ctl -d /dev/video0 --stream-mmap=4 --stream-out-mmap=4 --stream-from=testsrc.h264 --stream-to=out.nv12 --stream-count=5` rc=0，5 帧 6,912,000 B，亮度 MSE=0；相机节点变 `video2..18` |
| 结论 | 宿主 V4L2 硬件解码可用；reDroid 官方镜像 `libOmxCore.so` 只含 `OMX.redroid.h264.encoder`，无解码组件且闭源，无法只加 `media_codecs.xml` 解码条目；需单独实现 OMX/Codec2 硬解组件 |
| 遗留 | 流结束时 `error in etb done` 日志；reDroid 硬件解码组件未实现（需 Codec2/OMX 开发，或参考 `fogelmanjg/redroid-hwenc`） |

## M18（2026-12-25）：reDroid 精简到社区基线

| 项 | 值 |
|---|---|
| 唯一变量 | `nixos/venus-redroid.nix` 删除 OMX/VAAPI 参数与 `/dev/video0,1`、`/dev/dma_heap`、vaapi 驱动挂载、`LIBVA_*`；保留 podman 必需的 `second_stage`+`/run`/`/dev/socket`、`fake_battery=1`、`ro.hardware.vulkan=freedreno` |
| 闭包 / 镜像 | `bvhizqbrm49qr16i4n1l0b51cf8hnhgg-nixos-system-venus-27.05pre1143916.23bf3288d87f`（`--no-reboot` 切到 current-system；booted 仍 `7fjpkw14…`，同 boot.img `ec6405a8ee630030172775d567d88820`） |
| 验证 | `podman-redroid` active/running；`sys.boot_completed=1`；Mounts 仅 `/data`、`/dev/dri`；`dumpsys SurfaceFlinger` GLES freedreno FD660；崩铁启动到 `ComboSDKActivity` 前台；无 GPU fault |
| 结论 | venus reDroid 回到社区已验证的“官方镜像 + host GPU + 软件编解码”路径；V4L2 硬解仍留在宿主，不再透传/启用实验性 OMX/VAAPI |
| 附带发现 | 官方镜像默认 `/init qemu=1 ...` 在 podman 下第一阶因 `/run/.containerenv` 移动失败、第二阶缺 `/dev/socket`，必须保留 `entrypoint=/system/bin/init` + `second_stage` + `/run`、`/dev/socket` tmpfs；容器内无 `/sys/kernel/debug/dri`，`gpu_config.sh` 探测不到 freedreno，需显式 `ro.hardware.vulkan=freedreno` |

## M19（2026-12-25）：iris encoder non-pixel 修复

| 项 | 值 |
|---|---|
| 唯一变量 | `nixos/linux-source.nix` 套三份旧 main 补丁（0003/0004/0005），重编内核/DTB 并重启 |
| 闭包 / 镜像 | `9ik29swx8kf7m8gna59ab0lvc78kzfv4-nixos-system-venus-27.05pre1143916.23bf3288d87f` / boot.img md5 `7b68412cf7b369df580aa8855192b87e`（41,431,040 B） |
| 验证 | `qcom-iris.ko` 含 non-pixel；`/dev/video1` H.264 encode 5 帧 rc=0、27,072 B，ffmpeg 彩条正确；uptime/boot_id 不变 |
| 结论 | SM8350 iris encoder 可用；之前硬复位是缺 secure non-pixel 上下文 |

## M20（2026-12-25）：reDroid 硬件 H.264 编码

| 项 | 值 |
|---|---|
| 唯一变量 | 增加 `nixos/venus-redroid-hw/` Codec2 v4l2 服务与兼容库，挂载 `/dev/video0,1`、`/dev/dma_heap` 及 overlay 文件 |
| 闭包 / 镜像 | `s87zrf580q3p9nz6k44n17yc1nxc49bb-nixos-system-venus-27.05pre1143916.23bf3288d87f`（`--no-reboot`，booted `9ik29…` 不变，boot.img `7b68412c…`） |
| 验证 | `c2.v4l2.avc.encoder (hw) [vendor]` 出现；显式 `--video-encoder=c2.v4l2.avc.encoder` scrcpy rc=0、720×1280 H.264、ffmpeg 0 error、色彩正确（对照 screencap）；logcat `Created component [c2.v4l2.avc.encoder]`；无 GPU fault、无硬复位 |
| 结论 | reDroid 硬编可用；默认 scrcpy 仍选 `c2.android.avc.encoder`，需显式加 `--video-encoder=c2.v4l2.avc.encoder`；`/apex` 内 XML 覆盖被 init 覆盖挂载，隐藏软件 encoder 未解决 |
| 遗留 | v4l2_codec2 HEVC/VP9 decoder 未实测；宿主 V4L2 `error in etb done` |

## M21（2026-12-25）：scrcpy 默认硬件编码

| 项 | 值 |
|---|---|
| 唯一变量 | `redroid.common.rc`：`debug.stagefright.ccodec` `1` → `4` |
| 闭包 | `gz0vfp43y6ns04436dsp9f41ay754mvr-nixos-system-venus-27.05pre1143916.23bf3288d87f`（`--no-reboot`，booted `9ik29…` 不变） |
| 验证 | `getprop debug.stagefright.ccodec=4`；`--list-encoders` 首项 `c2.v4l2.avc.encoder (hw) [vendor]`；**默认不带 `--video-encoder` 的 scrcpy** 录制 rc=0，logcat `Created component [c2.v4l2.avc.encoder]`，无硬复位 |
| 结论 | `ccodec=1` 在 AOSP `Codec2InfoBuilder` 里把软件 c2.android rank=1、vendor `.avc.encoder` rank=UINT32_MAX；改成 4 后硬件排第一，与 RK3588 的 `ccodec=4` 一致 |

## M22（2026-12-25）：redroid-clean，Android 14 硬编画面与持续出帧

仅重启测试容器，未部署宿主。以下各轮共享 booted `9ik29swx8kf7m8gna59ab0lvc78kzfv4`，boot.img `7b68412cf7b369df580aa8855192b87e`。
六件套 md5：kernel `b0f91c0b12216052d47c21c81c3dfef2`、运行中 FDT `f56f0e7e708b2b4be7ae7edf7a6d543a`、
initrd `a8bb34095e4ceb930767aeb5c749bd34`、booted init `30e41e36c26d02b60573cb01b643cb50`、
profile（readlink -f 含换行）`99778d4a878c56101ecf37c85377e690`、/proc/cmdline `09d7ea729bad22896ba8ef1be875ad94`。
证据目录 `~/.cache/ai-agent/venus-c2-1225/`，各行目录下有 logcat、MP4、逐包 PTS 或源码快照。

| 轮次 | 变量与判据 | 结果 / 结论 |
|---|---|---|
| uv / motion | 紧凑 NV12 的 UV 源偏移从 wh/2 改为 wh，对比截屏 | 不再取 Y 下半区作色度。仍有坏帧和中断，不能算修完 |
| trace | 加逐帧队列日志 | 有出队和完成回调；12 秒仅 31 帧，末 PTS 6.30 s，不能凭帧少认定死锁 |
| yuv | 标量 RGBA 转换换 libyuv | 131 帧，fferr 仍有 `Invalid level prefix`，单改输入不够 |
| capture | CAPTURE 改 MMAP，按 offset、bytesused 拷入 C2，严格解码 | 146 帧，无上述 H.264 错误；未证明原 DMABUF 路径具体哪一步破坏数据 |
| cost / plane | 同次编码交替测直读与先复制，再换 CopyPlane | 直读转换中位 154.6 ms；先 memcpy 33.1 + 转换 3.0 ms；CopyPlane 约 22.5 + 2.7 ms。plane 16 秒 529 帧 |
| usage | 声明 CPU_READ，检查录屏中断 | 复制仍约 22.6 ms。独立发现 logcat.txt:32456–32470 相邻 PTS 相差 1989 µs，`Setting framerate to 503 failed`，随后 `Pending dequeue output buffer request cancelled`。不能反推所有旧录屏都是这个原因 |
| fps | 去掉相邻时间戳倒数调帧率，保留接口请求 | 32 秒 976 帧，末 PTS 31.299 s，无 503 错误 |
| release / repeat | 去诊断后的整体验收，非单变量归因 | scrcpy 60 秒 2019 帧、重连 20 秒 667 帧；两次时间戳严格递增，最大间隔 233 / 250 ms。首次退出有 Killing the server 警告，第二次正常清理 |
| release/moving | Android screenrecord 录真实滑动，核对首尾与全片 | 15 秒 450 帧，末 PTS 14.4125 s，首尾桌面正确，严格解码通过。纯静态桌面另一次 10 秒只出 2 帧，不用静态画面判断吞吐 |

## M23（2026-12-25）：主容器官方 A14 + 硬编落地

| 项 | 值 |
|---|---|
| 假设 / 变量 | 把已验证分支合入 `origin/main` 并让 nixos-config lock 指向它，fleet 部署后主容器即可用固定官方 A14 + 硬编，且 boot 槽恢复 7.3.8 |
| 闭包 / 镜像 | `53xgwjfa79cp2vgv9dgql3y91plj34rk-nixos-system-venus-27.05pre1143916.23bf3288d87f`；boot.img `7b68412c…`（与 booted 同源） |
| 验证 | boot_a/boot_b 均读回 `7b68412c…`；current-system=53xgw；主容器 props `boot_completed=1`、fingerprint 官方 A14、`ccodec=4`、freedreno；默认 scrcpy 60s 2027 帧严格递增全解码，首帧 SSIM 0.997991；重连 20s 737 帧；screenrecord 15s 548 帧；logcat `Created component [c2.v4l2.avc.encoder]` |
| 结论 | 主容器已落地；`serial-getty@ttyGS0` 激活瞬间 SIGHUP 使 colmena 返 4，但系统 running；重启后 booted=current=53xgw，主容器 20 秒 686 帧复验通过 |
| 证据 | `~/.cache/ai-agent/venus-main-verify/`、`~/.cache/ai-agent/colmena-apply.log`、`~/.cache/ai-agent/cleanup-test.log` |

## M24（2026-12-25）：5G 数据联通

| 项 | 值 |
|---|---|
| 假设 / 变量 | modem online 失败因 tqftpserv 读不到 `/lib/firmware/qcom/sm8350/modem_pr`（未按 remoteproc firmware 目录布局放置） |
| 闭包 | `184jgdap5mfvz338340x64krhjyhln9c-nixos-system-venus-27.05pre1143916.23bf3288d87f`（commit `1c5b5f1`） |
| 验证 | online 成功；`nas-get-serving-system` registered/PS attached/5gnr/46001；ModemManager connected；`qmapmux0.0` IPv4+IPv6，ping 223.5.5.5 0% 丢包，curl HTTP 200；IPv6 table 6000 策略路由正确；systemd 无 failed |
| 结论 | 5G 数据链路可用；Wi‑Fi 保持主默认路由，5G 为 metric 600 备份；文档警告不影响联网 |
| 证据 | `~/.cache/ai-agent/5g-final-verify.log`、`5g-clean-restart2.log`、`modem-mcfg-fix3.log`、`colmena-apply2.log` |

## M25（2026-12-25）：主容器 scrcpy 原始帧改用 DMA-BUF

| 项 | 值 |
|---|---|
| 假设 / 唯一变量 | Settings 同样滑动，固定 A14、720×1280、默认 H.264，切换 components.so（md5 `d85502b175f858f5ff27b1fcc30bea20` → `72b195fa4d91d026f85fcffa99c3febc`），检查 CPU、出队延迟、画面与 PTS。首次因 /data 权限、watchdog 失败的 base、baseline 不计入对照 |
| 六件套 md5 | kernel `b0f91c0b12216052d47c21c81c3dfef2`、运行中 FDT `80041f790a8b59dd0dfbfd08a01c1cdb`、initrd `a8bb34095e4ceb930767aeb5c749bd34`、init `30e41e36c26d02b60573cb01b643cb50`、profile `930cb3949364d9af910ba027f55914a8`、cmdline `0662907b2096bdc84f5ca792317dcdf2` |
| 路径 | `a/logcat`：`Created component [c2.v4l2.avc.encoder]`、`FD660 RGBA -> NV12 DMA-BUF`；`trace-a/trace`：DMA_HEAP_IOCTL_ALLOC、DRM_IOCTL_PRIME_FD_TO_HANDLE、MSM_GEM_SUBMIT 与 video1 OUTPUT QBUF memory=V4L2_MEMORY_DMABUF 成功；CAPTURE 仍 MMAP |
| 开销 | 不挂 strace，old/new 各 15 秒、8 次往返；HAL 进程 /proc/PID/stat 的 utime+stime（100 Hz）增量 641/125 tick，569/573 帧，11.27 → 2.18 ms CPU/帧。非整机 CPU |
| 延迟 | lat-old/lat-a 各 6 次往返，strace -ttt 只跟踪 /dev/video1。成功 CAPTURE DQBUF 的调用时刻减 /proc/timer_list 实时钟偏移，再减帧 timestamp；476/496 帧，中位数 12.63 → 5.28 ms，P95 40.90 → 9.15 ms。不是客户端端到端时延 |
| 验收 | long 60 秒录制 2790 帧（末 PTS 50.028 s，静止时不持续出帧），land 横屏 329 帧，reconnect 间隔两小时后 854 帧。PTS 严格递增，ffmpeg -xerror -err_detect explode -fps_mode passthrough -enc_time_base demux 全片通过；首尾帧对截屏 SSIM 分别 0.998005/0.999975、0.998122/0.999978、0.997582/0.999974。game/actions 实际是 Settings，不算游戏验证 |
| 旁证 | base/scrcpy.log：`adb: error: stat failed when trying to push to /data/local/tmp/scrcpy-server.jar: Permission denied`。恢复 /data 顶层 system:system 0771 后 push 正常。fleet 原规则 root:root 0700，改为仅创建时应用；隔离 tmpfiles 测试保留 0771，新建 0700 |
| 未解决 | watchdog 中 09:38、09:57、11:09 三次 system_server_watchdog（旧库一次、新库两次），AMS 持锁线程均阻塞于 LmkdConnection.write → __sendmsg；baseline/logcat 和 resume.log 都有 `lowmemorykiller: epoll_wait failed (errno=22)`，未改 lmkd |
| 结论 / 证据 | 主容器只读热挂新库，不是 fleet 闭包升级。证据 `~/.cache/ai-agent/venus-dma/` 下上述文件及各目录的 video.mp4、pts、cpu、fferr、ssim、endssim |

## M26（2026-12-25）：A14 lmkd 区分 pidfd 退出和客户端断开

- 主容器与 M25 六件套相同，唯一变量为 /system/bin/lmkd。证据在 `~/.cache/ai-agent/venus-dma/drop/`。旧进程的 `epoll`：`epoll_pwait(3, 0xffffeb143b70, -1, -1, NULL, 8) = -1 EINVAL`。第四份 watchdog（`dropwatch`）记录 AMS 阻塞 67 秒，持锁线程 `LmkdConnection.write(LmkdConnection.java:267)` → `__sendmsg`。只重启旧 lmkd 便恢复 AMS 通信，但不修正退出事件处理。
- 镜像 UD2A.240505.001.W1 对应 AOSP android-14.0.0_r45。用 platform/system/memory/lmkd 的 `1b1b088c40eb66622b16b0453a91aae7dbe467cf`，原样回移 [667fdbf](https://android.googlesource.com/platform/system/memory/lmkd/+/667fdbfe923e5908de0ff9592db47cf768e3d6a8)，只改 lmkd.cpp 的 HUP 分派。按 Android.bp 的 lmkd、libstatslogc、liblmkd_utils 源文件和宏，clang/lld 21.1.8，arm64 API 34，链接同镜像系统库。产物 `nixos/venus-redroid-hw/system/bin/lmkd` SHA-256 `2aecdc15f09fec017842aa71a8645baaceb65b8450709203dba8716e20705882`，原版 `1ae7aea95dfebc4bbb258b6abf74d8b40f64c0e12dcdaa15d99ec27b5a5fe3f9`。
- 同内核独立进程调用两版真实 mainloop（`regression.cpp`），子进程退出并 waitpid 后 pidfd 收到 0x11。判据是清除 pending、保留模拟控制连接；`result-stock` 为 `pending=6 connection=-1`，`result-fixed` 为 `pending=-1 connection=4`。没有在主 lmkd 上制造内存压力。
- 主容器热挂后 `fixed-start` 中 `lmkd updated properties successfully`；epoll 等待上限 5 与注册数 5 一致。system_server PID 28671 保持不变。热测 `hot/video.mp4` 100 秒，5231 帧，PTS 严格递增，严格解码无错误。发生第二路投屏，首帧与操作前截屏 SSIM 0.851，不能据此判定首帧一致。

## M27（2026-12-25）：硬件解码、本地屏幕、时区与 DNS

| 项 | 值 |
|---|---|
| 假设 / 变量 | 视频黑屏因 gralloc 不支持 YCbCr_420_888 且 libc++ ABI 与镜像不兼容；SurfaceFlinger 无法导入解码输出 EGLImage |
| 修复 | gralloc 增加 NV12/GR88 并脱离 STL；components.so 加 decoder 补丁；cage+scrcpy 本地显示；Android DNS NAT 到 192.168.0.1 |
| 验证 | Gallery 播放 H.264 出现 `c2.v4l2.avc.decoder` 与 25 个输出缓冲；截图为视频帧；用户实测本地面板/触摸可用；`ping www.baidu.com` 成功；时区 CST；`getty@tty1`/`autovt@tty1` inactive，cage-tty1 active，串口 getty active |
| 证据 | `~/.cache/ai-agent/venus-deploy/`、`~/.cache/ai-agent/gbm_gralloc-src/`、`~/.cache/ai-agent/venus-dma/src` |

## M28（2026-12-26）：reDroid GApps + Magisk（保留 /data）

| 项 | 值 |
|---|---|
| 变量 | 镜像由官方 `redroid/redroid:14.0.0-latest` 换成 redroid-script 派生的 `localhost/redroid:14.0.0-gapps-magisk`（MindTheGapps 14 arm64 20240226 + Magisk 31.1），数据卷不变 |
| 验证 | `/data` 45G 且既有第三方应用保留、顶层 771 1000:1000；Play Store 登录界面截图、GMS/GSF/Vending 进程运行；Magisk 31.1 `/sbin/su -c` -> `Uid: 0`、manager app 已装；lmkd `SL` 且 CPU 计数稳定；logcat `Created component [c2.v4l2.avc.encoder]`/`FD660 RGBA -> NV12 DMA-BUF`；overlay 28 个挂载；时区与 DNS 正常 |
| 证据 | `~/.cache/ai-agent/venus-deploy/gapps-*`；闭包 `j8qz98d8wzar27pjjgifn7c7npm1fgl2`；镜像 ID `0853cb9a21ff`（本地，pull=never） |

## 2026-12-26：venus-direct 本地旁路验证（未部署）

- 同一轮开机，booted `53xgwjfa`、current/profile `j8qz98d8`。md5：kernel `b0f91c0b12216052d47c21c81c3dfef2`、运行时 FDT `80041f790a8b59dd0dfbfd08a01c1cdb`、initrd `a8bb34095e4ceb930767aeb5c749bd34`、booted init `30e41e36c26d02b60573cb01b643cb50`、profile 路径含换行 `c67ed993d8c40a17e7d860e5250b08be`、cmdline `0662907b2096bdc84f5ca792317dcdf2`；boot.img `7b68412cf7b369df580aa8855192b87e`。
- 假设：不经编解码也能在现有 Cage 显示 Android 并回传触摸。只增加临时客户端，不停止常驻 scrcpy。日志、截图和校验值在 `~/.cache/ai-agent/venus-direct/`：a 目录不可执行、b 缺 ART 环境时断连，c 注入环境后 `DMA-BUF import OK (not mapped)`。
- e/f：AB24、stride 3072，滑动 243 次导入，242 次视频缓冲释放，最后一帧仍在显示；Cage 截图裁边缩放后相对 Android 截图 SSIM 0.9950。g：evemu 向 stmfts_spi 回放下滑，Wayland 收到 down、32 次 motion、up，焦点变为 NotificationShade。h：旋转 1/3 后逆旋转比对 SSIM 0.9941/0.9941，恢复 lock 0、fixed-to-user-rotation default。定时结束测试进程并清理设备临时文件；未切换常驻服务。
- fleet 本地覆盖求值并构建启动器 `07id0r0w`，客户端 `2fr38i0d` 与旁路 `9p977m2v` 的二进制 SHA256 相同，Android 包 `ybs8307d`。未验证正式挂载和服务启动。

## M29（2026-12-26）：远程 scrcpy 120fps

| 项 | 值 |
|---|---|
| 假设 / 变量 | redroid 源屏 120Hz + SurfaceFlinger 强制 120 渲染 + scrcpy server 以 `VirtualDisplayConfig.setRequestedRefreshRate` 创建 120Hz mirror virtual display，可把远程 scrcpy 从 60fps 提到 120fps |
| 六件套 | kernel `7zz0w1whi2w9sz2acqfv9h4qsija2msp-linux-venus-aarch64-unknown-linux-gnu-7.3.8`、initrd `jf4xrsqpmk05f1m2d4agsw4i5pcvkis3-initrd-linux-venus-aarch64-unknown-linux-gnu-7.3.8`、venus-boot.img `15hwvp4mxccfwgdihvwk7yxaymxxvdq3-venus-boot.img`（均未变） |
| 部署 | 临时 fleet2（基于 nixos-config `29be484e3` 副本，venus-mainline 覆盖为 `f3101e8` + 本改动）colmena apply；闭包 `yxhcibcjf41f20f1y6105d9pzrrq76d6-nixos-system-venus-27.05pre1143916.23bf3288d87f`，booted `53xgwjfa79cp2vgv9dgql3y91plj34rk`（无重启） |
| 设备状态 | `ro.boot.redroid_fps=120`；`settings get system min_refresh_rate/peak_refresh_rate = 120`；`dumpsys SurfaceFlinger` `activeMode=120.00 Hz (120.00 Hz)`；`dumpsys display` `renderFrameRate 120.00001`、`mDisplayModeSpecs primary render (120.0 120.0)`；`venus-redroid-fps` active |
| 对照 | stock scrcpy-server（mirror virtual display 60Hz）15 秒滑动 884 帧 = 59.86fps，中位帧间隔 16.60ms，p95 21.08ms；`p120.mp4` 用 `tools/scrcpy-server-120.jar` 1705 帧 / 14.74s = 115.6fps，中位 8.33ms，p95 9.34ms，p99 11.86ms，ffmpeg `-xerror -err_detect explode` rc=0 |
| 最终部署（真实 nixos-config） | `0c261ef` 推送 `origin/main`；真实 nixos-config lock 更新到 `0c261ef`（本地 commit `3f8a5f4fe`，未推送），`colmena apply --no-substitute --on venus` 部署闭包 `mpnpwl9pw9c08jl2c6g92fixd9lfgbqi-nixos-system-venus-27.05pre1143916.23bf3288d87f`（含 `4220d0d` 本地直显）；kernel/initrd/venus-boot.img 未变，current=mpnpwl9…、booted=53xgwjfa…（无重启）；`systemctl --failed` 0，`podman-redroid`/`cage-tty1`/`venus-redroid-fps`/`redroid-poststart` active；logcat `Calling main entry VenusDisplay`、`venus-direct 720x1280 renderFrameRate 60.0`；cage 日志 `Wayland DMA-BUF v3, touch=1`、`stride=3072 format=AB24` |
| 本地直显并存对照 | 同一 15 秒滑动在 `venus-direct` 本地直显同时运行下：`real120.mp4` 1579 帧 / 14.81s = 106.55fps，中位 8.50ms，p95 16.23ms，p99 17.13ms，ffmpeg `-xerror -err_detect explode` rc=0；scrcpy virtual display `fps=120.00001`，display 0 `renderFrameRate=120.00001` / `activeMode=120.00 Hz` |
| 结论 | 端到端编码帧率从 60fps 提升到约 105-116fps（120Hz 节拍，取决于本地直显是否同时运行）；server 需 scrcpy 5.0.1 匹配；客户端显示需 ≥120Hz；无法在此环境测 GUI 端到端延迟；本地直显面板/触摸待用户实机确认 |
| 证据 | `~/.cache/ai-agent/venus-remote/120run/`（`video.mp4`、`p120.mp4`、`wrapper.mp4`、`pts.csv`、`p120-pts.csv`、`p120.log`、`wrapper.log`、`br-*.mp4`）、`~/.cache/ai-agent/venus-remote/realrun/`（`real120.mp4`、`real120-pts.csv`、`real120.log`、`dumpsys-during2.txt`）、`~/.cache/ai-agent/venus-remote/fleet2-build.log`、`apply-120.log`、`apply-real-0c261ef.log` |

## M30 前置（2026-12-26）：reDroid 编码链路分段计时

| 项 | 值 |
|---|---|
| 假设 / 变量 | `DmaInput` 的 RGBA→NV12 GPU 转换或 V4L2 队列深度是 120fps 下的延迟/吞吐瓶颈；在 `libv4l2_codec2_components.so` 里插桩计时即可定位 |
| 方法 | 在 `~/.cache/ai-agent/venus-dma/p2src` 复制 components 源码，加 `P2Timing.h`（`CLOCK_MONOTONIC` 打点 + 完成时一行 `ALOGI("P2T ...")`），对 `queueTask`、`DmaInput::convert`（进/提交/GPU 完成）、`queueDMABuf`、`onInputBufferDone`、`onOutputBufferDone`、`reportWork` 打点。按 `compile-components14-ndebug.sh` 派生编译脚本（补 `-I libglvnd/EGL+GLES3`、`-I sylogging14/liblog`、`-I p2src/include`、`-I aosp14-extra/aosp14-shim`），用 `link-v4l2-a14.py` 同款链接（`--as-needed` + EGL/GLESv3 no-as-needed，NEEDED 与板包一致；**不能**链 `libcodec2_soft_common.so`，镜像无此库会 CANNOT LINK）。产物 sha256 `adac0256c67219a9de7a3eef18c94a68a9a4f8ce096e4c88ed5490d8ecf47ae8`；经 `nsenter -t <pid> -m -- mount --bind /data/local/tmp/p2/... /vendor/lib64/...` 热挂，`setprop ctl.restart android-hardware-media-c2-v4l2-hal-1-0` 重载。测完 `ctl.stop` → `umount` → `ctl.start`，读回 sha256 恢复为板包 `05dc4c2b…`，无 CANNOT LINK，编码正常 |
| 单帧分段（1481 帧，本地直显同开） | `queue→conv 起` med 0.21ms；**GPU 转换 0.83ms**（其中 `glDispatchCompute`→`glFinish` 完成 0.75ms，提交前准备 0.07ms）；`conv→QBUF` 0.10ms；`QBUF→inputDone` 1.24ms；`inputDone→outputDone` 0.24ms；`outputDone→report` 0.005ms；**HAL 合计 q→rp 3.34ms**（p95 7.13，p99 10.51） |
| 与帧节拍对比 | 帧时间戳间隔 med 8.55ms（117Hz）；`latch→queue` med 1.72ms（mean 4.87，p95 11.19）；`latch→report` med 7.30ms。即 HAL 只占一帧预算的 ~40%，且总延迟不到一帧 |
| 占用 | 转换累计 110ms/s、HAL 合计 391ms/s（单 task runner 线程，约 39% 占用），未饱和。同轮 scrcpy `p2.mp4` 1481 帧 / 14.71s = 100.6fps，帧间隔中位 8.55ms，ffmpeg `-xerror` 解码 rc=0（插桩日志有少量开销，基线 106.55fps） |
| 结论 | 瓶颈不在 HAL：GPU 转换仅 0.83ms、整条编码路径 3.3ms，继续压 P2 最多回收约 1ms（约 1/8 帧）；真正的抖动来自上游（SurfaceFlinger 虚拟显示 + scrcpy ImageReader 投递，49% 的帧间隔 >11ms）与网络/客户端。要再降延迟应改投递路径或客户端，而不是继续优化转换 |
| 证据 | `~/.cache/ai-agent/venus-remote/p2meas/`（`p2t.log`、`p2.mp4`、`p2-pts.csv`、`p2-scrcpy.log`、`post.mp4`）、`~/.cache/ai-agent/venus-dma/p2src/`、`p2compile3.sh`、`p2lib/` |
