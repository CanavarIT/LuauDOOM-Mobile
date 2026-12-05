#!/usr/bin/env python3
"""Pack the sound effects of your WAD into one WAV file plus a Luau range table.

Usage:
    python3 tools/sfx_atlas.py --engine LuauDOOM-main.zip --wad Doom1.wad

Outputs (in --out-dir, default ./dist):
    sfx_atlas.wav   upload this to Roblox (Creator Hub -> Audio)
    sfx_table.lua   used by build.py when you pass --sfx-id

Pure Python, no third-party dependencies.
"""

import argparse
import array
import os
import re
import struct
import sys
import wave
import zipfile

OUT_RATE = 22050
GAP_SECONDS = 0.20  # silence between sounds


def read_sounds_luau(engine):
    if os.path.isfile(engine) and zipfile.is_zipfile(engine):
        with zipfile.ZipFile(engine) as z:
            for name in z.namelist():
                if re.match(r"^[^/]+/LuauDOOM/Doom/Sounds\.luau$", name):
                    return z.read(name).decode("utf-8")
    else:
        for base in (os.path.join(engine, "LuauDOOM"), engine):
            path = os.path.join(base, "Doom", "Sounds.luau")
            if os.path.isfile(path):
                return open(path, encoding="utf-8").read()
    sys.exit("error: Doom/Sounds.luau not found in --engine")


def read_lumps(wad_path):
    d = open(wad_path, "rb").read()
    if d[:4] not in (b"IWAD", b"PWAD"):
        sys.exit("error: not a WAD file")
    n, off = struct.unpack("<ii", d[4:12])
    lumps = {}
    for i in range(n):
        pos, size, name = struct.unpack("<ii8s", d[off + i * 16: off + i * 16 + 16])
        lumps[name.rstrip(b"\0").decode("latin-1").upper()] = d[pos:pos + size]
    return lumps


def decode_dmx(lump):
    """DMX sound lump -> list of floats in [-1, 1], resampled to OUT_RATE."""
    fmt, rate, count = struct.unpack("<HHI", lump[:8])
    if fmt != 3:
        return None
    raw = lump[8:8 + count]
    if len(raw) > 32:
        raw = raw[16:len(raw) - 16]  # DMX pads 16 bytes on both ends
    x = [(b - 128) / 128.0 for b in raw]
    if rate != OUT_RATE and len(x) > 1:
        step = rate / OUT_RATE
        n_new = int(len(x) * OUT_RATE / rate)
        y = []
        for i in range(n_new):
            t = i * step
            j = int(t)
            f = t - j
            a = x[j]
            b = x[j + 1] if j + 1 < len(x) else a
            y.append(a + (b - a) * f)
        x = y
    return x


def main():
    ap = argparse.ArgumentParser(description=__doc__, formatter_class=argparse.RawDescriptionHelpFormatter)
    ap.add_argument("--engine", required=True, help="LuauDOOM zip archive or repository folder")
    ap.add_argument("--wad", required=True)
    ap.add_argument("--out-dir", default="dist")
    args = ap.parse_args()

    sfx = {}
    for m in re.finditer(r"Sounds\.sfx_(\w+) = (\d+)", read_sounds_luau(args.engine)):
        sfx[int(m.group(2))] = m.group(1)
    lumps = read_lumps(args.wad)

    pcm = array.array("h")
    gap = [0.0] * int(GAP_SECONDS * OUT_RATE)
    table, cursor = {}, 0.0
    for sid in sorted(sfx):
        lump = lumps.get("DS" + sfx[sid].upper())
        if lump is None:
            continue
        x = decode_dmx(lump)
        if not x:
            continue
        dur = len(x) / OUT_RATE
        table[sid] = (sfx[sid], round(cursor, 4), round(cursor + dur, 4))
        for v in x + gap:
            pcm.append(max(-32768, min(32767, int(v * 32767))))
        cursor += dur + GAP_SECONDS

    os.makedirs(args.out_dir, exist_ok=True)
    wav_path = os.path.join(args.out_dir, "sfx_atlas.wav")
    with wave.open(wav_path, "wb") as w:
        w.setnchannels(1)
        w.setsampwidth(2)
        w.setframerate(OUT_RATE)
        if sys.byteorder == "big":
            pcm.byteswap()
        w.writeframes(pcm.tobytes())

    lines = [f'\t[{sid}] = {{ name = "{n}", range = {{ {a}, {b} }} }},' for sid, (n, a, b) in sorted(table.items())]
    ids = {v: k for k, v in sfx.items()}
    if "chgun" in ids and "pistol" in ids and ids["chgun"] not in table:
        lines.append(f'\t[{ids["chgun"]}] = {{ name = "chgun", link = {ids["pistol"]}, priority = 64, volume = 0 }},')
    with open(os.path.join(args.out_dir, "sfx_table.lua"), "w", encoding="utf-8") as f:
        f.write("\n".join(lines) + "\n")

    print(f"{len(table)} sounds, {cursor:.1f} s -> {wav_path}")
    print("Upload the WAV to Roblox, then rebuild with --sfx-id <asset id>.")


if __name__ == "__main__":
    main()
