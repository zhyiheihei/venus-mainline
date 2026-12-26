{ pkgs }:

# pkgs is the target (aarch64) set. The NDK toolchain only runs on x86_64, so
# the build itself is instantiated from a native nixpkgs; the outputs are
# aarch64 Android libraries that get bind-mounted into the container.
let
  buildPkgs = import pkgs.path { system = "x86_64-linux"; config = pkgs.config; overlays = [ ]; };

  ndkBundle = buildPkgs.androidenv.androidPkgs.ndk-bundle;
  ndk = "${ndkBundle}/libexec/android-sdk/ndk-bundle";
  tc = "${ndk}/toolchains/llvm/prebuilt/linux-x86_64/bin";
  api = "34";
  cross = buildPkgs.writeText "android-aarch64-cross.txt" ''
    [binaries]
    c = '${tc}/aarch64-linux-android${api}-clang'
    cpp = '${tc}/aarch64-linux-android${api}-clang++'
    ar = '${tc}/llvm-ar'
    strip = '${tc}/llvm-strip'
    ranlib = '${tc}/llvm-ranlib'
    [host_machine]
    system = 'android'
    cpu_family = 'aarch64'
    cpu = 'aarch64'
    endian = 'little'
    [properties]
    needs_exe_wrapper = true
    [built-in options]
    c_link_args = ['-Wl,-rpath,$ORIGIN', '-Wl,-rpath,$ORIGIN/../dri', '-Wl,-rpath,$ORIGIN/../egl']
    cpp_link_args = ['-Wl,-rpath,$ORIGIN', '-Wl,-rpath,$ORIGIN/../dri', '-Wl,-rpath,$ORIGIN/../egl']
  '';

  libdrm = buildPkgs.stdenvNoCC.mkDerivation {
    pname = "libdrm-android-aarch64";
    version = buildPkgs.libdrm.version;
    src = buildPkgs.libdrm.src;
    nativeBuildInputs = [
      buildPkgs.meson
      buildPkgs.ninja
      buildPkgs.python3
      buildPkgs.pkg-config
      buildPkgs.binutils
      buildPkgs.patchelf
    ];
    dontUseMesonConfigure = true;
    configurePhase = ''
      runHook preConfigure
      meson setup build --prefix=$out --buildtype=release --cross-file ${cross} \
        -Dtests=false -Dman-pages=disabled -Dvalgrind=disabled -Dudev=false \
        -Dintel=disabled -Dradeon=disabled -Damdgpu=disabled -Dnouveau=disabled \
        -Dvmwgfx=disabled -Domap=enabled -Dexynos=disabled -Dfreedreno=enabled \
        -Dtegra=disabled -Dvc4=disabled -Detnaviv=disabled -Dcairo-tests=disabled \
        -Dinstall-test-programs=false
      runHook postConfigure
    '';
    buildPhase = "ninja -C build";
    installPhase = ''
      meson install -C build
      mv $out/lib/libdrm.so $out/lib/libdrm.so.2
      patchelf --set-soname libdrm.so.2 $out/lib/libdrm.so.2
      ln -s libdrm.so.2 $out/lib/libdrm.so
    '';
  };

  mesa = buildPkgs.stdenvNoCC.mkDerivation {
    pname = "mesa-android-aarch64";
    version = buildPkgs.mesa.version;
    src = buildPkgs.mesa.src;
    nativeBuildInputs = [
      buildPkgs.meson
      buildPkgs.ninja
      buildPkgs.pkg-config
      buildPkgs.glslang
      buildPkgs.bison
      buildPkgs.flex
      buildPkgs.binutils
      buildPkgs.patchelf
      (buildPkgs.python3.withPackages (p: [ p.mako p.pyyaml p.setuptools ]))
    ];
    buildInputs = [ libdrm ];
    postPatch = ''
      patchShebangs .
    '';
    dontUseMesonConfigure = true;
    configurePhase = ''
      runHook preConfigure
      meson setup build --prefix=$out --buildtype=release -Db_ndebug=true --cross-file ${cross} \
        -Dplatforms=android \
        -Dplatform-sdk-version=${api} \
        -Dgallium-drivers=freedreno \
        -Dvulkan-drivers=freedreno \
        -Dvulkan-layers= \
        -Dglx=disabled -Dgbm=enabled -Dopengl=true -Degl=enabled -Dgles2=enabled -Dgles1=disabled \
        -Dllvm=disabled -Dshared-glapi=enabled \
        -Dandroid-stub=true -Dandroid-libbacktrace=disabled -Dandroid-libperfetto=disabled \
        -Dandroid-strict=false -Dtools= \
        -Dvideo-codecs= -Dgallium-va=disabled -Dspirv-tools=disabled \
        -Dgbm-backends-path=/vendor/lib64/dri
      runHook postConfigure
    '';
    buildPhase = "ninja -C build";
    installPhase = ''
      mkdir -p $out
      find build -name '*.so*' ! -name '*.symbols' -type f -exec sh -c 'for f; do cp -a "$f" "$out/"; done' sh {} +
      mv $out/libgbm_mesa.so $out/libgbm.so.1
      patchelf --set-soname libgbm.so.1 $out/libgbm.so.1
      find $out -name '*.so*' ! -name '*.symbols' -type f -exec ${tc}/llvm-strip --strip-unneeded {} +
    '';
  };

  # Mesa resolves the DRI driver and the libgbm backend through
  # /vendor/lib64/dri, a read-only image directory, so this directory replaces
  # it wholesale: our drivers, the backend module and the libdrm they link.
  dri = buildPkgs.runCommand "mesa-dri-android-aarch64-${buildPkgs.mesa.version}" { } ''
    mkdir -p $out
    cp ${mesa}/libgallium_dri.so ${mesa}/dri_gbm.so $out/
    cp ${libdrm}/lib/libdrm.so.2 $out/
    for name in msm kgsl freedreno msm_dpu swrast kms_swrast zink virtio_gpu; do
      ln -s libgallium_dri.so $out/''${name}_dri.so
    done
  '';
in
{ inherit dri libdrm mesa; }
