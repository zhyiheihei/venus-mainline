{
  config,
  lib,
  pkgs,
  ...
}:
let
  storeFirmware = "/run/current-system/firmware/qcom/sm8350/xiaomi/venus";
  runtimeFirmware = "/lib/firmware/qcom/sm8350/xiaomi/venus";
  tqftpserv = pkgs.tqftpserv.overrideAttrs (_: {
    postPatch = "";
  });
in
{
  boot.kernelModules = [
    "ipa"
    "qcom_rmtfs_mem"
    "qrtr_smd"
    "rmnet"
  ];

  networking.modemmanager.enable = true;
  systemd.services.ModemManager = {
    wantedBy = [ "multi-user.target" ];
    after = [ "venus-modem.service" ];
    wants = [ "venus-modem.service" ];
  };

  systemd.tmpfiles.rules = [
    "d /run/rmtfs 0700 root root -"
    "d /data/vendor/tmp/tqftpserv 0700 root root -"
  ];

  systemd.services.venus-modem-fw = {
    description = "venus: expose remoteproc firmware to tqftpserv";
    wantedBy = [ "multi-user.target" ];
    before = [
      "tqftpserv.service"
      "venus-modem.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      mkdir -p ${runtimeFirmware}
      for f in ${storeFirmware}/*; do
        ln -sfn "$f" "${runtimeFirmware}/$(basename "$f")"
      done
      mkdir -p /run/modem-fw
      ${pkgs.util-linux}/bin/mountpoint -q /run/modem-fw || \
        ${pkgs.util-linux}/bin/mount -t vfat -o ro,utf8,nosuid,nodev \
          /dev/disk/by-partlabel/modem_a /run/modem-fw
      ln -sfn /run/modem-fw/image/modem_pr ${runtimeFirmware}/modem_pr
    '';
  };

  systemd.services.rmtfs = {
    description = "Qualcomm remote filesystem service";
    wantedBy = [ "multi-user.target" ];
    after = [ "systemd-modules-load.service" ];
    serviceConfig = {
      Type = "simple";
      Restart = "always";
      RestartSec = 5;
    };
    script = ''
      for pair in modemst1:modem_fs1 modemst2:modem_fs2 fsg:modem_fsg fsc:modem_fsc; do
        src="/dev/disk/by-partlabel/''${pair%%:*}"
        dst="/run/rmtfs/''${pair#*:}"
        [ -b "$src" ] || continue
        [ -s "$dst" ] || cp "$src" "$dst"
        chmod 0400 "$dst"
      done
      exec ${pkgs.rmtfs}/bin/rmtfs -r -o /run/rmtfs
    '';
  };

  systemd.services.tqftpserv = {
    description = "QRTR TFTP service";
    wantedBy = [ "multi-user.target" ];
    after = [ "venus-modem-fw.service" ];
    serviceConfig = {
      ExecStart = "${tqftpserv}/bin/tqftpserv";
      Restart = "always";
      RestartSec = 5;
      StateDirectory = "tqftpserv";
      # tqftpserv 的只读路径扫 remoteproc firmware 的目录，写路径是硬编码 /data/vendor/tmp/tqftpserv
      UMask = "0077";
    };
  };

  systemd.services.venus-modem = {
    description = "venus: boot the MPSS remoteproc";
    wantedBy = [ "multi-user.target" ];
    after = [
      "venus-modem-fw.service"
      "rmtfs.service"
      "tqftpserv.service"
    ];
    wants = [
      "rmtfs.service"
      "tqftpserv.service"
    ];
    serviceConfig = {
      Type = "oneshot";
      RemainAfterExit = true;
    };
    script = ''
      ${pkgs.kmod}/bin/modprobe ipa || true
      ${pkgs.kmod}/bin/modprobe qcom_q6v5_pas || true
      i=0
      while [ "$i" -lt 60 ]; do
        for r in /sys/class/remoteproc/remoteproc*; do
          [ -r "$r/name" ] || continue
          [ "$(cat "$r/name")" = modem ] || continue
          if [ "$(cat "$r/state")" != running ]; then
            echo start > "$r/state" || true
          fi
        done
        for r in /sys/class/remoteproc/remoteproc*; do
          [ -r "$r/name" ] || continue
          [ "$(cat "$r/name")" = modem ] || continue
          [ "$(cat "$r/state")" = running ] && exit 0
        done
        sleep 1
        i=$((i + 1))
      done
      exit 1
    '';
  };
}
