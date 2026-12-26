{ pkgs }:
let
  sdk = pkgs.androidenv.composeAndroidPackages {
    platformVersions = [ "34" ];
    buildToolsVersions = [ "34.0.0" ];
  };
  android = "${builtins.head sdk.platforms}/libexec/android-sdk/platforms/android-34/android.jar";
  d8 = "${builtins.head sdk.build-tools}/libexec/android-sdk/build-tools/34.0.0/lib/d8.jar";
  ndk = "${pkgs.androidenv.androidPkgs.ndk-bundle}/libexec/android-sdk/ndk-bundle/toolchains/llvm/prebuilt/linux-x86_64/bin";
in
pkgs.runCommand "venus-direct-android" { nativeBuildInputs = [ pkgs.jdk21_headless ]; } ''
  mkdir -p classes $out
  cp ${./VenusDisplay.java} VenusDisplay.java
  javac --release 11 -cp ${android} -d classes VenusDisplay.java
  java -cp ${d8} com.android.tools.r8.D8 --min-api 34 --lib ${android} --output $out/display.jar classes/*.class
  cp ${./protocol.h} protocol.h
  ${ndk}/aarch64-linux-android34-clang -fPIC -shared -O2 -Wall -Werror -Wl,-z,defs \
    -I. ${./bridge.c} -landroid -o $out/libdisplay.so
''
