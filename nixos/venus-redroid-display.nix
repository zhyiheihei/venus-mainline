{ config, lib, options, pkgs, ... }:

let
  adb = pkgs.android-tools;
  displayProgram = pkgs.writeShellScript "venus-redroid-display" ''
    set -eu
    export PATH=${lib.makeBinPath [ adb pkgs.scrcpy pkgs.coreutils ]}:$PATH
    DEVICE=192.168.0.68:5555
    for _ in $(seq 1 180); do
      adb connect "$DEVICE" >/dev/null 2>&1 || true
      if [ "$(adb -s "$DEVICE" shell getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then
        break
      fi
      sleep 2
    done
    exec ${pkgs.scrcpy}/bin/scrcpy \
      -s "$DEVICE" \
      --no-audio \
      --fullscreen \
      --stay-awake \
      --window-borderless \
      --mouse=sdk \
      --keyboard=sdk \
      --video-codec=h264 \
      --hwdec=disabled \
      --max-fps=60
  '';
in
{
  config = lib.mkIf (options ? lantian.redroidQualcomm && config.lantian.redroidQualcomm.enable) {
    services.cage = {
      enable = true;
      restartIfChanged = true;
      user = "root";
      program = displayProgram;
      environment = {
        SDL_VIDEODRIVER = "wayland";
      };
    };

    systemd.defaultUnit = lib.mkForce "multi-user.target";
    systemd.targets.getty.wants = lib.mkForce [ "serial-getty@ttyGS0.service" ];
    systemd.services."getty@tty1".enable = lib.mkForce false;
    systemd.services."autovt@tty1".enable = lib.mkForce false;
    systemd.services.cage-tty1 = {
      wantedBy = lib.mkForce [ "multi-user.target" ];
      after = lib.mkAfter [ "podman-redroid.service" ];
      wants = lib.mkAfter [ "podman-redroid.service" ];
      serviceConfig = {
        PrivateDevices = lib.mkForce false;
        PrivateMounts = lib.mkForce false;
        PrivateTmp = lib.mkForce false;
        NoNewPrivileges = lib.mkForce false;
        ProtectSystem = lib.mkForce "full";
        ProtectHome = lib.mkForce false;
        ProtectKernelTunables = lib.mkForce false;
        ProtectKernelModules = lib.mkForce false;
        ProtectKernelLogs = lib.mkForce false;
        ProtectControlGroups = lib.mkForce false;
        ProtectClock = lib.mkForce false;
        ProtectHostname = lib.mkForce false;
        ProcSubset = lib.mkForce "all";
        ProtectProc = lib.mkForce "default";
        RestrictAddressFamilies = lib.mkForce [ "AF_UNIX" "AF_INET" "AF_INET6" "AF_NETLINK" ];
        RestrictNamespaces = lib.mkForce false;
        RestrictRealtime = lib.mkForce false;
        RestrictSUIDSGID = lib.mkForce false;
        LockPersonality = lib.mkForce false;
        MemoryDenyWriteExecute = lib.mkForce false;
        RemoveIPC = lib.mkForce false;
        SystemCallArchitectures = lib.mkForce "native";
        SystemCallErrorNumber = lib.mkForce "EPERM";
        SystemCallFilter = lib.mkForce [ ];
        AmbientCapabilities = lib.mkForce [ ];
        CapabilityBoundingSet = lib.mkForce [ ];
        Restart = "always";
        RestartSec = 5;
      };
    };

    lantian.harden.cage-tty1 = {
      enable = "network";
      enableConfinement = false;
    };
  };
}
