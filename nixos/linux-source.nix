{
  pkgs,
  lib,
}:
let
  version = "7.3.8";
  rev = "57cdeee3146d2d67f95f132c4e6d30f9e89a5bc7";

  buildPkgs = pkgs.buildPackages;

  src = buildPkgs.fetchFromGitHub {
    owner = "omnipha";
    repo = "linux-qualcomm-sm8350";
    inherit rev;
    hash = "sha256-TmBqDdeXbaJm2ov0bin1VTnuxF258bQknUGazUTBNw8=";
  };

  # SM8350 iris 编码器在上游 7.3.8 还缺两条前置：secure non-pixel 上下文
  # （VMID 0xb / SID 0x2104）和 gen1 encoder 的窗口/控制修补。缺它时
  # STREAMON 会把 persist 缓冲放错上下文，TrustZone/CP watchdog 直接把
  # 整机打进硬复位。下面三份旧 main 在 7.3.11 上已验证过的补丁原样
  # 应用到 omnipha 7.3.8 树上（apply 已验证零 fuzz）。
  patchFiles = map
    (name: buildPkgs.writeText "venus-${name}.patch"
      (builtins.readFile (../kernel/venus/patches + "/${name}")))
    [
      "0003-arm-smmu-vmid-sharing.patch"
      "0004-iris-sm8350-venc.patch"
      "0005-sm8350-dtsi-iris-nonpixel.patch"
    ];

  patchedSrc = buildPkgs.runCommand "linux-venus-${version}-patched" {
    nativeBuildInputs = [ buildPkgs.patch ];
  } ''
    mkdir -p source
    cp -a ${src}/. source/
    chmod -R u+w source
    cd source
    ${lib.concatMapStringsSep "\n" (p: "patch -p1 -N --fuzz=0 < ${p}") patchFiles}
    cd ..
    mv source $out
  '';
in
{
  inherit version src patchedSrc rev;
}
