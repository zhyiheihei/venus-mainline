{ config, inputs, options, lib, ... }:

let
  venusVaapiDriver = inputs.venus-mainline.packages.x86_64-linux.venus-vaapi-driver;
in
{
  config = lib.mkIf (options ? lantian.redroidQualcomm && config.lantian.redroidQualcomm.enable) {
    virtualisation.oci-containers.containers.redroid = {
      image = lib.mkForce "docker.io/redroid/redroid:14.0.0-latest";
      environment = {
        LIBVA_DRIVER_NAME = "venus";
        LIBVA_DRIVERS_PATH = "/vendor/lib/dri";
      };
      entrypoint = "/system/bin/init";
      tmpFs = {
        "/run" = [ "mode=0755" ];
        "/dev/socket" = [ "mode=0755" ];
      };
      volumes = [
        "/dev/video0:/dev/video0"
        "/dev/video1:/dev/video1"
        "/dev/dma_heap:/dev/dma_heap"
        "${venusVaapiDriver}/lib/dri/venus_drv_video.so:/vendor/lib/dri/venus_drv_video.so:ro"
        "${venusVaapiDriver}/lib/dri/venus_drv_video.so:/vendor/lib/dri/msm_drv_video.so:ro"
      ];
      cmd = lib.mkForce [
        "second_stage"
        "androidboot.hardware=redroid"
        "ro.setupwizard.mode=DISABLED"
        "androidboot.use_memfd=1"
        "androidboot.redroid_gpu_mode=host"
        "androidboot.redroid_gpu_node=/dev/dri/renderD128"
        "androidboot.redroid_width=720"
        "androidboot.redroid_height=1280"
        "androidboot.redroid_fps=60"
        "androidboot.redroid_adbd_bind_eth0=1"
        "ro.adb.secure=0"
        "androidboot.redroid_fake_wifi=1"
        "ro.build.characteristics=default"
        "androidboot.use_redroid_omx=1"
        "androidboot.use_redroid_vaapi=1"
        "androidboot.fake_battery=1"
        "ro.hardware.vulkan=freedreno"
      ];
    };
    systemd.services.podman-redroid = {
      after = lib.mkAfter [ "systemd-modules-load.service" ];
      requires = lib.mkAfter [ "systemd-modules-load.service" ];
    };
  };
}
