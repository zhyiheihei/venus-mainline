{ config, lib, options, pkgs, ... }:

let
  package = pkgs.writers.writePython3Bin "venus-powerkey" {
    libraries = [ pkgs.python3Packages.evdev ];
  } (builtins.readFile ./venus-powerkey.py);
in
{
  config = lib.mkIf (
    (options ? lantian.redroid && config.lantian.redroid.enable)
    || (options ? lantian.redroidQualcomm && config.lantian.redroidQualcomm.enable)
  ) {
    lantian.harden = lib.mkIf (options ? lantian.harden) {
      venus-powerkey = {
        enable = "network";
        enableConfinement = false;
      };
    };
    systemd.services.venus-powerkey = {
      description = "venus: power key toggles the local display";
      wantedBy = [ "multi-user.target" ];
      after = [ "cage-tty1.service" ];
      serviceConfig = {
        ExecStart = "${package}/bin/venus-powerkey";
        Restart = "always";
        RestartSec = 5;
        PrivateDevices = lib.mkForce false;
        ProtectProc = lib.mkForce "default";
        ProcSubset = lib.mkForce "all";
        ProtectSystem = lib.mkForce "full";
        ProtectKernelTunables = lib.mkForce false;
        ProtectHome = lib.mkForce false;
        SystemCallFilter = lib.mkForce [ ];
        RestrictAddressFamilies = lib.mkForce [
          "AF_UNIX"
          "AF_INET"
          "AF_INET6"
          "AF_NETLINK"
        ];
      };
    };
  };
}
