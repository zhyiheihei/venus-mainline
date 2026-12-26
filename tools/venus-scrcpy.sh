#!/usr/bin/env bash
set -euo pipefail

host="${VENUS_HOST:-${VENUS_IP:-192.168.0.68}}"
port="${VENUS_ADB_PORT:-5555}"
bitrate="${VENUS_VIDEO_BITRATE:-8M}"
script_dir=$(cd "$(dirname "$0")" && pwd)
server="${VENUS_SCRCPY_SERVER:-$script_dir/scrcpy-server-120.jar}"

if ! command -v scrcpy >/dev/null 2>&1; then
  echo "scrcpy is not installed" >&2
  exit 1
fi

if [ ! -f "$server" ]; then
  echo "missing patched scrcpy server: $server" >&2
  exit 1
fi

if [ -z "${VENUS_SCRCPY_SERVER:-}" ]; then
  version=$(scrcpy --version 2>/dev/null | awk 'NR==1 {print $2}')
  if [ "$version" != "5.0.1" ]; then
    echo "patched server expects scrcpy 5.0.1, found ${version:-unknown}" >&2
    exit 1
  fi
fi

export SCRCPY_SERVER_PATH="$server"

exec scrcpy --tcpip="${host}:${port}" \
  --no-audio \
  --video-codec=h264 \
  --video-encoder=c2.v4l2.avc.encoder \
  --max-fps=120 \
  --video-codec-options=frame-rate=120 \
  --video-bit-rate="$bitrate" \
  --video-buffer=0 \
  --print-fps \
  "$@"
