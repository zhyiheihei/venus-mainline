#!/usr/bin/env python3
"""解析 Android boot.img（header v2，venus 用的格式），导出 kernel/ramdisk/dtb 与元数据。

AOSP 的 unpack_bootimg.py 只用一次，放进 tools/ 当常备能力。
用法: unpack-boot-img.py <boot.img> <out-dir>
输出: <out-dir>/{kernel,ramdisk,dtb,meta.json}
"""
import json
import os
import struct
import sys

BOOT_MAGIC = b"ANDROID!"
HDR_V2 = 2


def align(n, page):
    return (n + page - 1) // page * page


def main() -> int:
    if len(sys.argv) != 3:
        print(__doc__, file=sys.stderr)
        return 1
    img_path, out_dir = sys.argv[1], sys.argv[2]

    with open(img_path, "rb") as f:
        data = f.read()

    if len(data) < 48 or data[:8] != BOOT_MAGIC:
        print("不是 Android boot.img", file=sys.stderr)
        return 1

    fields = struct.unpack_from("<10I", data, 8)
    (kernel_size, kernel_addr, ramdisk_size, ramdisk_addr,
     second_size, second_addr, tags_addr, page_size,
     header_version, os_version) = fields

    name = data[48:64].split(b"\x00", 1)[0].decode(errors="replace")
    cmdline = data[64:64 + 512].split(b"\x00", 1)[0].decode(errors="replace")
    extra_cmdline = ""

    if header_version >= 1:
        extra_cmdline = data[608:608 + 1024].split(b"\x00", 1)[0].decode(errors="replace")
        # 字段宽度参差：size 是 uint32，offset 是 uint64（不按 8 字节对齐）
        (recovery_dtbo_size,) = struct.unpack_from("<I", data, 1632)
        (recovery_dtbo_offset,) = struct.unpack_from("<Q", data, 1636)
        (header_size,) = struct.unpack_from("<I", data, 1644)
    else:
        recovery_dtbo_size, recovery_dtbo_offset, header_size = 0, 0, 0

    if header_version >= HDR_V2:
        (dtb_size,) = struct.unpack_from("<I", data, 1648)
        (dtb_addr,) = struct.unpack_from("<Q", data, 1652)
    else:
        dtb_size, dtb_addr = 0, 0

    os_ver = None
    os_patch = None
    if os_version:
        os_ver = f"{(os_version >> 25) & 0x7f}.{(os_version >> 18) & 0x7f}.{(os_version >> 11) & 0x7f}"
        y = (os_version >> 4) & 0x7f
        m = os_version & 0xf
        os_patch = f"{2000 + y}-{m:02d}"

    off = align(header_size, page_size)
    kernel = data[off:off + kernel_size]
    off += align(kernel_size, page_size)
    ramdisk = data[off:off + ramdisk_size]
    off += align(ramdisk_size, page_size)
    second = data[off:off + second_size]
    off += align(second_size, page_size)
    if recovery_dtbo_size:
        off += align(recovery_dtbo_size, page_size)
    dtb = data[off:off + dtb_size] if dtb_size else b""

    os.makedirs(out_dir, exist_ok=True)
    for fn, blob in (("kernel", kernel), ("ramdisk", ramdisk), ("dtb", dtb)):
        if blob:
            with open(os.path.join(out_dir, fn), "wb") as f:
                f.write(blob)

    meta = {
        "header_version": header_version,
        "page_size": page_size,
        "kernel_size": kernel_size,
        "ramdisk_size": ramdisk_size,
        "second_size": second_size,
        "dtb_size": dtb_size,
        "recovery_dtbo_size": recovery_dtbo_size,
        "header_size": header_size,
        "os_version": os_ver,
        "os_patch_level": os_patch,
        "name": name,
        "cmdline": cmdline,
        "extra_cmdline": extra_cmdline,
        "cmdline_len": len(cmdline),
        "extra_cmdline_len": len(extra_cmdline),
        "total_size": len(data),
    }
    with open(os.path.join(out_dir, "meta.json"), "w") as f:
        json.dump(meta, f, indent=2, ensure_ascii=False)
    print(json.dumps(meta, indent=2, ensure_ascii=False))
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
