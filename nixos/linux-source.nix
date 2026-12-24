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

  # 实验分支：硬件支持全部改用 omnipha/linux-qualcomm-sm8350 上游树，
  # 本仓库只保留 NixOS 侧适配（配置、固件布局、boot.img、initrd）。
  patchedSrc = src;
in
{
  inherit version src patchedSrc rev;
}
