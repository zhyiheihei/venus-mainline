# venus-mainline

小米 11（venus，SM8350）的主线 Linux / NixOS 支持。

## 给外部仓库用

```nix
inputs.venus-mainline.url = "github:<owner>/venus-mainline";

nixosConfigurations.<host>.modules = [ inputs.venus-mainline.nixosModules.venus ];
```

模块自带板级默认值：内核 recipe、固件、WiFi（systemd-networkd + wpa_supplicant）、
USB ACM 串口控制台、RTC 同步、显示链路模块。fleet 侧不需要再写板级配置。

内核单独取用：

```nix
lantian.kernel = lib.mkForce (
  pkgsCross.aarch64-multiplatform.callPackage (inputs.venus-mainline + "/nixos/kernel.nix") { }
);
```

交叉使用时编译器进程在 x86_64 上原生执行，产物 hostPlatform 仍是 aarch64-linux。

## 部署与启机

M7 起 `boot.img` 在构建期由 `nixos/boot-image.nix` 生成并放进闭包
（`$closure/venus-boot.img`），激活时 `venus-boot-sync` 自动写 `boot_a/boot_b` 并读回校验。
日常部署在 `nixos-config` 里走 colmena：

```sh
nix run .#colmena -- apply --no-substitute --on venus
```

手工工具见 `AGENTS.md` 第 1 节；闭包自带镜像时 `tools/boot-img.sh <closure> <out.img>`
直接使用它。内核输入的内容寻址见 `nixos/linux-source.nix`，板级补丁在
`kernel/venus/patches/`。

`tools/make-bootimg.sh` 与 `tools/preflight-flash.sh` 是 25.05 时代的历史脚本，已标注废弃，
仅保留作参考，不要用它们生成要刷写的镜像。

## 红线

绝不 flash：`xbl*`、`xbl_config*`、`abl`、`tz`、`hyp`、`keymaster`、`devcfg`、
`cmnlib*`、`qupfw`、`imagefv`、`persist`、`modemst1/2`、GPT 分区表。
可写：`boot_a/b`、`dtbo_a/b`、`vendor_boot_a/b`、`vbmeta_a/b`、`userdata`。
