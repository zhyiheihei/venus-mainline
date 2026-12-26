{ config, lib, options, pkgs, venusDirectAndroid, ... }:

let
  client = pkgs.callPackage ./venus-direct { };
  displayProgram = pkgs.writeShellScript "venus-redroid-display" ''
    set -eu
    export PATH=${lib.makeBinPath [ pkgs.podman pkgs.coreutils ]}:$PATH
    for _ in $(seq 1 180); do
      if [ "$(podman exec redroid getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = 1 ]; then
        break
      fi
      sleep 2
    done
    envfile="$RUNTIME_DIRECTORY/android.env"
    podman exec redroid awk '
      $1 == "export" && $2 ~ /^(ANDROID_.*ROOT|ANDROID_DATA|BOOTCLASSPATH|DEX2OATBOOTCLASSPATH)$/ {
        print $2 "=" $3
      }
    ' /init.environ.rc /data/system/environ/classpath > "$envfile"
    exec ${client}/bin/venus-direct podman exec --user 2000:2000 --preserve-fd 3 \
      --env-file "$envfile" -e CLASSPATH=/system/framework/venus-direct.jar redroid \
      /system/bin/app_process /system/bin VenusDisplay /system/lib64/libvenus-direct.so
  '';
in
{
  config = lib.mkIf (
    (options ? lantian.redroid && config.lantian.redroid.enable)
    || (options ? lantian.redroidQualcomm && config.lantian.redroidQualcomm.enable)
  ) {
    virtualisation.oci-containers.containers.redroid.volumes = [
      "${venusDirectAndroid}/display.jar:/system/framework/venus-direct.jar:ro"
      "${venusDirectAndroid}/libdisplay.so:/system/lib64/libvenus-direct.so:ro"
    ];
    services.cage = {
      enable = true;
      restartIfChanged = true;
      user = "root";
      program = displayProgram;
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
        RuntimeDirectory = "venus-direct";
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
