"""
Pack a folder into an L4D2 addon VPK.

    python tools/pack_vpk.py <folder> <output.vpk> [path to L4D2's vpk.exe]

Uses Valve's own vpk.exe (from L4D2's bin folder) when it's available. That tool
fails silently on long paths, so the folder is copied to a short temp path first.
Without vpk.exe it falls back to a built-in writer for the same single-file
VPK v1 format.
"""
import os
import shutil
import struct
import subprocess
import sys
import tempfile
import zlib
from collections import defaultdict

DEFAULT_VPK_EXE = r"C:\Program Files (x86)\Steam\steamapps\common\Left 4 Dead 2\bin\vpk.exe"


def pack_with_valve(src, out, vpk_exe):
    work = tempfile.mkdtemp(prefix="vpk_")
    try:
        name = os.path.basename(os.path.normpath(src))
        staged = os.path.join(work, name)
        shutil.copytree(src, staged)
        # vpk.exe loads its DLLs from its own folder, so run it from there.
        subprocess.run([vpk_exe, staged], cwd=os.path.dirname(vpk_exe),
                       stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, check=False)
        built = staged + ".vpk"
        if not os.path.isfile(built):
            return False
        shutil.move(built, out)
        return True
    finally:
        shutil.rmtree(work, ignore_errors=True)


def pack_builtin(src, out):
    # extension -> directory -> [(name, full path)]
    tree = defaultdict(lambda: defaultdict(list))
    for root, _dirs, files in os.walk(src):
        for fn in files:
            full = os.path.join(root, fn)
            rel = os.path.relpath(full, src).replace(os.sep, "/").lower()
            folder, _, base = rel.rpartition("/")
            name, dot, ext = base.rpartition(".")
            if not dot:
                name, ext = base, ""
            tree[ext or " "][folder or " "].append((name, full))

    blobs, entries, offset = [], bytearray(), 0
    for ext in sorted(tree):
        entries += ext.encode() + b"\0"
        for folder in sorted(tree[ext]):
            entries += folder.encode() + b"\0"
            for name, full in sorted(tree[ext][folder]):
                with open(full, "rb") as f:
                    data = f.read()
                entries += name.encode() + b"\0"
                # crc, preload bytes, archive index (0x7fff = this file), offset, length, terminator
                entries += struct.pack("<IHHIIH", zlib.crc32(data) & 0xFFFFFFFF, 0, 0x7FFF, offset, len(data), 0xFFFF)
                blobs.append(data)
                offset += len(data)
            entries += b"\0"
        entries += b"\0"
    entries += b"\0"

    with open(out, "wb") as f:
        f.write(struct.pack("<III", 0x55AA1234, 1, len(entries)))
        f.write(entries)
        for data in blobs:
            f.write(data)


def main():
    src, out = sys.argv[1], os.path.abspath(sys.argv[2])
    vpk_exe = sys.argv[3] if len(sys.argv) > 3 else DEFAULT_VPK_EXE
    if os.path.isfile(vpk_exe) and pack_with_valve(src, out, vpk_exe):
        tool = "Valve's vpk.exe"
    else:
        pack_builtin(src, out)
        tool = "built-in writer (vpk.exe not found or failed)"
    print(f"packed {out} ({os.path.getsize(out) // 1024} KB) with {tool}")


main()
