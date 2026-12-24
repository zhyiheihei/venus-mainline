{ pkgs, lib }:

pkgs.stdenvNoCC.mkDerivation {
  pname = "venus-vaapi-driver";
  version = "0.12.0";

  src = ./venus-vaapi-driver;

  nativeBuildInputs = [
    pkgs.androidenv.androidPkgs.ndk-bundle
    pkgs.patchelf
    pkgs.libva.dev
  ];

  dontConfigure = true;
  dontInstall = true;

  buildPhase = ''
    runHook preBuild
    mkdir -p build $out/lib/dri
    NDK_BIN="${pkgs.androidenv.androidPkgs.ndk-bundle}/libexec/android-sdk/ndk-bundle/toolchains/llvm/prebuilt/linux-x86_64/bin"

    for f in capabilities v4l2_probe bit_writer h264_annexb v4l2_decoder v4l2_encoder backend decode encode driver objects va_stubs; do
      "$NDK_BIN/clang" --target=armv7a-linux-androideabi28 \
        -D_GNU_SOURCE -DVA_MAJOR_VERSION=1 -DVA_MINOR_VERSION=0 -DVENUS_VAAPI_PROBE_LIMIT=64 \
        -fPIC -O2 -I . -I src -I ${pkgs.libdrm.dev}/include/libdrm -I ${pkgs.libdrm.dev}/include \
        -I ${pkgs.libva.dev}/include \
        -c "src/$f.c" -o "build/$f.o"
    done
    "$NDK_BIN/clang++" --target=armv7a-linux-androideabi28 \
      -std=c++17 -D_GNU_SOURCE -fPIC -O2 -I . -I src \
      -I ${pkgs.libdrm.dev}/include/libdrm -I ${pkgs.libdrm.dev}/include \
      -I ${pkgs.libva.dev}/include \
      -c src/hevc_annexb.cpp -o build/hevc_annexb.o

    "$NDK_BIN/clang++" --target=armv7a-linux-androideabi28 \
      -shared -Wl,-soname,venus_drv_video.so \
      -o build/venus_drv_video.so build/*.o
    patchelf --add-needed libva.so.2 --add-needed libdrm.so.2 build/venus_drv_video.so
    install -Dm755 build/venus_drv_video.so $out/lib/dri/venus_drv_video.so
    runHook postBuild
  '';
}
