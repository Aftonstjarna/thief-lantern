#!/usr/bin/env python3
"""Generate a local closed-fist companion mod (ae_lantern_fist.zip) from the player's own thiefee.kpf.

Reads mesh/bjachand.bin read-only from the installed Thief Remastered mods/thiefee.kpf,
zeroes the ND-blackjack.psd material index_count in the Nightdive PMNM HD mesh chunk
(matching the zero-count unused-material convention in Nightdive's own armbh.bin), and
packages the result as mods/ae_lantern_fist.kpf inside a root-extract .zip archive.

Zero retail or Nightdive assets are stored in this repository.
"""

from __future__ import annotations

import argparse
import io
import json
import struct
import zipfile
from pathlib import Path

ADDON_MOD_NAME = "ae_lantern_fist"
ADDON_VERSION = "0.1.0-beta.1"


def patch_bjachand_bytes(raw: bytes) -> tuple[bytes, int]:
    """Return (patched_bytes, zeroed_index_count) with the blackjack material hidden in PMNM."""
    pidx = raw.find(b"PMNM")
    if pidx < 0 or len(raw) - pidx < 60:
        raise ValueError("Missing or truncated PMNM HD mesh chunk in mesh/bjachand.bin")

    header_fmt = "<4s14I"
    magic, flags, nmats, njoints, nverts, nidx, u0, u1, omats, ojoints, overts, oa, ob, oidx, oend = (
        struct.unpack_from(header_fmt, raw, pidx)
    )
    if magic != b"PMNM":
        raise ValueError(f"Unexpected PMNM magic: {magic!r}")
    if nmats < 2 or ojoints <= omats or (ojoints - omats) % nmats != 0:
        raise ValueError(f"Invalid PMNM material table (nmats={nmats}, omats={omats}, ojoints={ojoints})")
    mat_sz = (ojoints - omats) // nmats
    if mat_sz < 56:
        raise ValueError(f"Unexpected PMNM material entry size: {mat_sz}")
    table_end = pidx + ojoints
    if table_end > len(raw):
        raise ValueError("PMNM material table extends past end of file")

    buf = bytearray(raw)
    zeroed = 0
    matched = False
    for m in range(nmats):
        mat_off = pidx + omats + m * mat_sz
        name = bytes(buf[mat_off : mat_off + 32]).split(b"\x00", 1)[0].decode("ascii", errors="ignore")
        if "blackjack" in name.lower():
            cnt_off = mat_off + mat_sz - 4
            cnt = struct.unpack_from("<I", buf, cnt_off)[0]
            if cnt <= 0:
                raise ValueError(f"Material {name!r} already has index_count={cnt}")
            struct.pack_into("<I", buf, cnt_off, 0)
            zeroed += cnt
            matched = True

    if not matched:
        raise ValueError("No blackjack material entry found in PMNM material table")
    return bytes(buf), zeroed


def build_fist_addon(thiefee_kpf: Path, out_zip: Path) -> tuple[Path, int, int]:
    """Read thiefee.kpf read-only and write out_zip containing mods/ae_lantern_fist.kpf."""
    if not thiefee_kpf.is_file():
        raise FileNotFoundError(f"Missing thiefee.kpf at {thiefee_kpf}")

    with zipfile.ZipFile(thiefee_kpf, "r") as zf:
        target = next((n for n in zf.namelist() if n.lower() == "mesh/bjachand.bin"), None)
        if target is None:
            raise FileNotFoundError(f"mesh/bjachand.bin not found in {thiefee_kpf}")
        raw_bj = zf.read(target)

    patched, zeroed_count = patch_bjachand_bytes(raw_bj)

    modinfo = {
        "name": "Lantern Closed Fist",
        "author": "Aftonstjarna",
        "version": ADDON_VERSION,
        "description": (
            "Locally generated closed-fist PlayerArm mesh for Thief Lantern "
            "(derived from your installed thiefee.kpf)."
        ),
    }

    kpf_buf = io.BytesIO()
    with zipfile.ZipFile(kpf_buf, "w", compression=zipfile.ZIP_STORED) as kpf:
        kpf.writestr("modinfo.json", json.dumps(modinfo, indent=2) + "\n")
        kpf.writestr("mesh/armbh.bin", patched)

    out_zip.parent.mkdir(parents=True, exist_ok=True)
    tmp_zip = out_zip.with_name(out_zip.name + ".tmp")
    try:
        with zipfile.ZipFile(tmp_zip, "w", compression=zipfile.ZIP_DEFLATED) as out_zf:
            out_zf.writestr(f"mods/{ADDON_MOD_NAME}.kpf", kpf_buf.getvalue())
        tmp_zip.replace(out_zip)
    finally:
        if tmp_zip.exists():
            tmp_zip.unlink()

    return out_zip, len(raw_bj), zeroed_count


def main() -> None:
    parser = argparse.ArgumentParser(
        description="Build a local closed-fist companion mod (ae_lantern_fist.zip) from your installed thiefee.kpf."
    )
    src_group = parser.add_mutually_exclusive_group(required=True)
    src_group.add_argument(
        "--game-dir",
        type=Path,
        help="Thief Remastered install directory containing mods/thiefee.kpf",
    )
    src_group.add_argument(
        "--thiefee",
        type=Path,
        help="Direct path to mods/thiefee.kpf",
    )
    parser.add_argument(
        "--output",
        type=Path,
        default=Path(__file__).resolve().parent.parent / "dist" / f"{ADDON_MOD_NAME}.zip",
        help=f"Output release zip path (default: dist/{ADDON_MOD_NAME}.zip)",
    )
    args = parser.parse_args()

    thiefee_path = args.thiefee.resolve() if args.thiefee is not None else (args.game_dir.resolve() / "mods" / "thiefee.kpf")
    out_zip, raw_len, zeroed = build_fist_addon(thiefee_path, args.output.resolve())
    print(f"Read {thiefee_path} mesh/bjachand.bin ({raw_len} bytes)")
    print(f"Zeroed ND-blackjack.psd index_count ({zeroed} -> 0)")
    print(f"Wrote {out_zip}")


if __name__ == "__main__":
    main()
