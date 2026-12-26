{ stdenv, wayland, wayland-scanner, wayland-protocols, libdrm, pkg-config }:
stdenv.mkDerivation {
  pname = "venus-direct";
  version = "1";
  src = ./.;
  nativeBuildInputs = [ wayland-scanner pkg-config ];
  buildInputs = [ wayland libdrm ];
  buildPhase = ''
    for name in xdg-shell/xdg-shell linux-dmabuf/linux-dmabuf-v1 viewporter/viewporter; do
      xml=${wayland-protocols}/share/wayland-protocols/stable/$name.xml
      wayland-scanner client-header "$xml" "''${name##*/}.h"
      wayland-scanner private-code "$xml" "''${name##*/}.c"
    done
    $CC -O2 -Wall -Werror -o venus-direct display.c xdg-shell.c linux-dmabuf-v1.c viewporter.c \
      $(pkg-config --cflags wayland-client libdrm) $(pkg-config --libs wayland-client)
  '';
  installPhase = ''
    install -Dm755 venus-direct $out/bin/venus-direct
  '';
}
