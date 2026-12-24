#!/usr/bin/env bash
# 经 Windows 的 COM 口向设备发命令并读回（设备侧 serial-getty@ttyGS0）
# 用法: serial.sh "<命令>" [秒数]   |  serial.sh --read [秒数]
#   启动前抓日志（串口还没枚举时）: MI11_WAIT=120 serial.sh --read 180
#   开机瞬间才枚举出 COM，先起抓取再 reboot，否则错过 initrd 日志。
# 命令写在文件里传到 Windows 再发，避免经 cmd.exe 时被 | ; 等字符破坏
set -uo pipefail
here=$(cd "$(dirname "$0")" && pwd)
port=${MI11_COM:-COM3}
baud=${MI11_BAUD:-115200}
winuser=${MI11_WIN_USER:-molis}
cfg=${XDG_CONFIG_HOME:-$HOME/.config}/mi11
winhost=${MI11_WIN_HOST:-$(cat "$cfg/win-host" 2>/dev/null || true)}
[ -n "$winhost" ] || { echo "missing windows host: set MI11_WIN_HOST 或 ~/.config/mi11/win-host" >&2; exit 1; }
case $winhost in *@*) ;; *) winhost="$winuser@$winhost" ;; esac
waitsec=${MI11_WAIT:-0}

# 与 win.sh 一致：公钥不通时回退密码（Windows 侧常只配了密码）
scp_put() {
  scp -o BatchMode=yes -o StrictHostKeyChecking=no -o LogLevel=ERROR "$1" "$2" 2>/dev/null && return 0
  pass=${MI11_WIN_PASS:-$(cat "$cfg/win-pass" 2>/dev/null || true)}
  [ -n "$pass" ] || return 1
  nix shell nixpkgs#sshpass -c sshpass -p "$pass" scp -o StrictHostKeyChecking=no -o LogLevel=ERROR "$1" "$2"
}
if [ "${1:-}" = "--read" ]; then sec=${2:-5}; payload="";
else sec=${2:-8}; payload=${1:?'usage: serial.sh "<命令>" [秒] | serial.sh --read [秒]'}; fi

tmp=$(mktemp)
scp_put "$here/ser.ps1" "$winhost:/Users/$winuser/mi11/ser.ps1" >/dev/null || { echo "传 ser.ps1 失败" >&2; exit 1; }
if [ -n "$payload" ]; then printf '%s\n' "$payload" > "$tmp";
  scp_put "$tmp" "$winhost:/Users/$winuser/mi11/serial-cmd.txt" >/dev/null || { rm -f "$tmp"; echo "传命令文件失败" >&2; exit 1; }
fi
rm -f "$tmp"

( cd "$here/.." && timeout $((sec + waitsec + 40)) env -u SSH_AUTH_SOCK bash tools/win.sh \
  "powershell -NoProfile -ExecutionPolicy Bypass -File C:\\Users\\$winuser\\mi11\\ser.ps1 -file C:\\Users\\$winuser\\mi11\\serial-cmd.txt -sec $sec -port $port -baud $baud -waitsec $waitsec" 2>&1 | tr -d '\r' )
