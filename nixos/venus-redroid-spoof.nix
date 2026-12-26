{ config, lib, options, pkgs, ... }:

let
  dataDir =
    if options ? lantian.redroid && config.lantian.redroid.enable
    then config.lantian.redroid.dataDir
    else config.lantian.redroidQualcomm.dataDir;
  templateId = "madrid18pm";
in
{
  options.venus.redroidSpoof = {
    enable = lib.mkEnableOption "per-app device spoofing for reDroid games";
    packages = lib.mkOption {
      type = lib.types.listOf lib.types.str;
      default = [
        "com.miHoYo.hkrpg"
        "com.miHoYo.Yuanshen"
        "com.miHoYo.Nap"
        "com.tencent.tmgp.sgame"
        "com.tencent.tmgp.pubgmhd"
        "com.tencent.tmgp.speedmobile"
        "com.tencent.tmgp.cf"
        "com.tencent.lolm"
      ];
      description = "Packages routed to the MirageForge template when installed.";
    };
  };

  config = lib.mkIf (
    config.venus.redroidSpoof.enable
    && ((options ? lantian.redroid && config.lantian.redroid.enable)
    || (options ? lantian.redroidQualcomm && config.lantian.redroidQualcomm.enable))
  ) {
    systemd.services.venus-redroid-spoof = {
      description = "venus: apply the MirageForge device template";
      after = [ "podman-redroid.service" ];
      wants = [ "podman-redroid.service" ];
      wantedBy = [ "multi-user.target" ];
      partOf = [ "podman-redroid.service" ];
      serviceConfig = {
        Type = "oneshot";
        RemainAfterExit = true;
      };
      script = let
        podman = "${pkgs.podman}/bin/podman";
        template = pkgs.writeText "${templateId}.tpl" (builtins.readFile ./madrid18pm.tpl);
      in ''
        for _ in $(seq 1 180); do
          if [ "$(${podman} exec redroid getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then
            break
          fi
          sleep 2
        done

        # MirageForge keeps its state under /data/adb/mirage_forge; the module
        # itself is installed by magisk --install-module (see docs/milestones.md).
        if [ ! -d ${dataDir}/adb/mirage_forge/templates ]; then
          echo "mirage_forge module is not installed" >&2
          exit 0
        fi
        install -m 0600 ${template} ${dataDir}/adb/mirage_forge/templates/${templateId}.tpl
        ${podman} exec redroid /system/bin/mirageforge_cli daemon reload >/dev/null 2>&1 || true

        installed=$(${podman} exec redroid pm list packages 2>/dev/null | sed 's/^package://' | tr -d '\r')
        for pkg in ${toString config.venus.redroidSpoof.packages}; do
          if ! printf '%s\n' "$installed" | grep -qx "$pkg"; then
            continue
          fi
          ${podman} exec redroid /system/bin/mirageforge_cli route set "$pkg" ${templateId} \
            --build 1 --prop-mode mount_ns --gl 1 --gpu-mode safe \
            --cpu 1 --mem 1 --vfs-nodes 1 --mount-ns 1 --process-scope smart --fps 120 >/dev/null
          echo "spoofed $pkg"
        done
      '';
    };
  };
}
