{ config, pkgs, options, lib, ... }:

let
  overlay = ./venus-redroid-hw;
  overlayStore = pkgs.runCommand "venus-redroid-hw" { } ''
    cp -a ${overlay} $out
  '';
  walk = prefix: dir:
    lib.concatMap
      (name:
        let
          type = (builtins.readDir dir).${name};
          rel = if prefix == "" then name else "${prefix}/${name}";
        in
        if type == "directory"
        then walk rel (dir + "/${name}")
        else [ rel ])
      (builtins.attrNames (builtins.readDir dir));
  overlayVolumes = map
    (rel: "${overlayStore}/${rel}:/${rel}:ro")
    (walk "" overlay);
  redroidCmd = [
    "second_stage"
    "androidboot.hardware=redroid"
    "ro.setupwizard.mode=DISABLED"
    "androidboot.use_memfd=1"
    "androidboot.redroid_gpu_mode=host"
    "androidboot.redroid_gpu_node=/dev/dri/renderD128"
    "androidboot.redroid_width=720"
    "androidboot.redroid_height=1280"
    "androidboot.redroid_fps=120"
    "androidboot.redroid_adbd_bind_eth0=1"
    "ro.adb.secure=0"
    "androidboot.redroid_fake_wifi=1"
    "ro.build.characteristics=default"
    "androidboot.fake_battery=1"
    "ro.hardware.vulkan=freedreno"
  ];
  refreshScript = ''
    for _ in $(seq 1 120); do
      if [ "$(${pkgs.podman}/bin/podman exec redroid getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then
        ${pkgs.podman}/bin/podman exec redroid settings put system min_refresh_rate 120 || true
        ${pkgs.podman}/bin/podman exec redroid settings put system peak_refresh_rate 120 || true
        break
      fi
      sleep 2
    done
  '';
  mesaAndroid = import ./venus-redroid-mesa { inherit pkgs; };
  mesaVolumes = [
    "${mesaAndroid.mesa}/libEGL.so:/vendor/lib64/egl/libEGL_mesa.so"
    "${mesaAndroid.mesa}/libGLESv2.so:/vendor/lib64/egl/libGLESv2_mesa.so"
    "${mesaAndroid.mesa}/libvulkan_freedreno.so:/vendor/lib64/hw/vulkan.freedreno.so"
    "${mesaAndroid.mesa}/libgbm.so.1:/vendor/lib64/libgbm.so.1"
    "${mesaAndroid.mesa}/libgallium_dri.so:/vendor/lib64/dri/libgallium_dri.so"
    "${mesaAndroid.libdrm}/lib/libdrm.so.2:/vendor/lib64/libdrm.so.2"
    "${mesaAndroid.gbmBackend}:/data/gbm"
  ];
  propsDir = ./venus-redroid-props;
  propsVolumes = [
    "${propsDir}/module.prop:/data/adb/modules/venus-props/module.prop:ro"
    "${propsDir}/system.prop:/data/adb/modules/venus-props/system.prop:ro"
    "${propsDir}/adb_keys:/data/misc/adb/adb_keys:ro"
  ];
  propsTmpfiles = dataDir: {
    "${dataDir}/adb".d = {
      mode = "0700";
      user = "root";
      group = "root";
    };
    "${dataDir}/adb/modules".d = {
      mode = "0755";
      user = "root";
      group = "root";
    };
    "${dataDir}/adb/modules/venus-props".d = {
      mode = "0755";
      user = "root";
      group = "root";
    };
    "${dataDir}/adb/modules/venus-props/module.prop".f = {
      mode = "0644";
      user = "root";
      group = "root";
    };
    "${dataDir}/adb/modules/venus-props/system.prop".f = {
      mode = "0644";
      user = "root";
      group = "root";
    };
    "${dataDir}/misc".d = {
      mode = "0771";
      user = ":1000";
      group = ":1000";
    };
    "${dataDir}/misc/adb".d = {
      mode = "0770";
      user = ":1000";
      group = ":2000";
    };
    "${dataDir}/misc/adb/adb_keys".f = {
      mode = "0640";
      user = ":2000";
      group = ":2000";
    };
  };
in
{
  config = lib.mkMerge [
    (lib.mkIf (options ? lantian.redroidQualcomm && config.lantian.redroidQualcomm.enable) {
      systemd.tmpfiles.settings.redroid.${config.lantian.redroidQualcomm.dataDir}.d = {
        mode = lib.mkForce ":0700";
        user = lib.mkForce ":root";
        group = lib.mkForce ":root";
      };
      systemd.tmpfiles.settings.venus-redroid-props = propsTmpfiles config.lantian.redroidQualcomm.dataDir;
      virtualisation.oci-containers.containers.redroid = {
        image = lib.mkForce "localhost/redroid:14.0.0-gapps-magisk";
        pull = lib.mkForce "never";
        labels."io.containers.autoupdate" = lib.mkForce "disabled";
        entrypoint = "/system/bin/init";
        tmpFs = {
          "/run" = [ "mode=0755" ];
          "/dev/socket" = [ "mode=0755" ];
        };
        volumes = [
          "/dev/video0:/dev/video0"
          "/dev/video1:/dev/video1"
          "/dev/dma_heap:/dev/dma_heap"
        ] ++ overlayVolumes ++ propsVolumes ++ mesaVolumes;
        cmd = lib.mkForce redroidCmd;
      };
      systemd.services.podman-redroid = {
        after = lib.mkAfter [ "systemd-modules-load.service" ];
        requires = lib.mkAfter [ "systemd-modules-load.service" ];
      };
      networking.nftables.tables.venus_redroid_dns = {
        family = "ip";
        content = ''
          chain prerouting {
            type nat hook prerouting priority dstnat; policy accept;
            ip saddr 10.88.0.0/16 ip daddr 8.8.8.8 udp dport 53 dnat to 192.168.0.1:53
            ip saddr 10.88.0.0/16 ip daddr 8.8.8.8 tcp dport 53 dnat to 192.168.0.1:53
          }
        '';
      };
      systemd.services.venus-redroid-poststart = {
        after = [ "podman-redroid.service" ];
        wants = [ "podman-redroid.service" ];
        wantedBy = [ "multi-user.target" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = ''
          for _ in $(seq 1 120); do
            if [ "$(${pkgs.podman}/bin/podman exec redroid getprop sys.boot_completed 2>/dev/null | tr -d '\r')" = "1" ]; then
              ${pkgs.podman}/bin/podman exec redroid settings put global auto_time_zone 0 || true
              ${pkgs.podman}/bin/podman exec redroid settings put global captive_portal_mode 0 || true
              ${pkgs.podman}/bin/podman exec redroid settings put global private_dns_mode off || true
              ${pkgs.podman}/bin/podman exec redroid setprop persist.sys.timezone ${config.time.timeZone} || true
              break
            fi
            sleep 2
          done
        '';
      };
    })
    (lib.mkIf (options ? lantian.redroid && config.lantian.redroid.enable) {
      virtualisation.oci-containers.containers.redroid.cmd = lib.mkForce redroidCmd;
      virtualisation.oci-containers.containers.redroid.volumes = lib.mkAfter (propsVolumes ++ mesaVolumes);
      systemd.tmpfiles.settings.venus-redroid-props = propsTmpfiles config.lantian.redroid.dataDir;
      systemd.services.venus-redroid-fps = {
        after = [ "podman-redroid.service" ];
        wants = [ "podman-redroid.service" ];
        wantedBy = [ "multi-user.target" ];
        partOf = [ "podman-redroid.service" ];
        serviceConfig = {
          Type = "oneshot";
          RemainAfterExit = true;
        };
        script = refreshScript;
      };
    })
  ];
}
