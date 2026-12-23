#!/usr/bin/env python3
"""Generate a local closed-fist companion mod (ae_lantern_fist.zip) from the player's own thiefee.kpf.

Self-contained (Python 3 stdlib only, zero external dependencies). Reads mesh/bjachand.bin
read-only from the installed Thief Remastered mods/thiefee.kpf, zeroes the ND-blackjack.psd
material index_count in the Nightdive PMNM HD mesh chunk (matching the zero-count
unused-material convention in Nightdive's own armbh.bin), reposes the arm from ph212203
idle into the neutral-wrist raised Blackjack Block grip, and packages mesh/armbh.bin,
the matching clean-room mesh/armbh.cal, and the sq_scripts/ae_lantern_fist.nut marker
inside mods/ae_lantern_fist.kpf.

Zero retail or Nightdive assets are stored in this repository.
"""

from __future__ import annotations

import argparse
import io
import json
import math
import struct
import zipfile
from pathlib import Path

ADDON_MOD_NAME = "ae_lantern_fist"
ADDON_VERSION = "0.1.0-beta.1"
FIST_MARKER_NUT = 'getroottable().rawset("g_AELanternFistInstalled", true);\n'

# Global bone quaternions (w, x, y, z) under Dark Engine mp_compute_joints
# (g1 = q1, g2 = q2*g1, g3 = q3*g2*g1; Dark rotation matrix = R(conj(g))):
G_IDLE = (
    (1.0, 0.0, 0.0, 0.0),
    (0.8583, -0.420855, -0.046663, -0.28987),
    (0.832818, 0.059374, -0.237804, -0.496325),
    (0.486036, 0.375964, 0.423186, -0.665833),
    (0.486036, 0.375964, 0.423186, -0.665833),
)
# Neutral-wrist GBMID target pose: keep forearm/upper arm from GBMID block
# while setting hand joints 3/4 equal to forearm joint 2 (0 deg twist instead
# of vanilla GBMID's 153.3 deg q3 twist, preserving full bind wrist thickness).
G_BLK = (
    (1.0, 0.0, 0.0, 0.0),
    (0.617183, -0.173769, 0.052198, -0.765614),
    (0.589058, -0.072159, 0.038925, -0.803921),
    (0.589058, -0.072159, 0.038925, -0.803921),
    (0.589058, -0.072159, 0.038925, -0.803921),
)
SH_ORIG = (0.2763, -0.5833, 1.4711)
DIRS_ORIG = (
    (-0.2608, -0.9459, -0.1929),
    (0.3514, -0.9331, -0.0762),
    (0.209876, -0.973056, -0.095398),
)
SEG_LENS = (0.9575, 0.9585, 0.2621)
RAISE_Z = 0.88


def _add(a: tuple[float, float, float], b: tuple[float, float, float]) -> tuple[float, float, float]:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def _sub(a: tuple[float, float, float], b: tuple[float, float, float]) -> tuple[float, float, float]:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _scale(a: tuple[float, float, float], s: float) -> tuple[float, float, float]:
    return (a[0] * s, a[1] * s, a[2] * s)


def _norm(v: tuple[float, float, float]) -> tuple[float, float, float]:
    m = math.sqrt(v[0] * v[0] + v[1] * v[1] + v[2] * v[2])
    if m < 1e-12:
        return (0.0, 0.0, 1.0)
    return (v[0] / m, v[1] / m, v[2] / m)


def _qconj(q: tuple[float, float, float, float]) -> tuple[float, float, float, float]:
    return (q[0], -q[1], -q[2], -q[3])


def _qmul(
    a: tuple[float, float, float, float],
    b: tuple[float, float, float, float],
) -> tuple[float, float, float, float]:
    aw, ax, ay, az = a
    bw, bx, by, bz = b
    return (
        aw * bw - ax * bx - ay * by - az * bz,
        aw * bx + ax * bw + ay * bz - az * by,
        aw * by - ax * bz + ay * bw + az * bx,
        aw * bz + ax * by - ay * bx + az * bw,
    )


def _qrot(
    q: tuple[float, float, float, float],
    v: tuple[float, float, float],
) -> tuple[float, float, float]:
    w, x, y, z = q
    vx, vy, vz = v
    tx = 2.0 * (y * vz - z * vy)
    ty = 2.0 * (z * vx - x * vz)
    tz = 2.0 * (x * vy - y * vx)
    return (
        vx + w * tx + (y * tz - z * ty),
        vy + w * ty + (z * tx - x * tz),
        vz + w * tz + (x * ty - y * tx),
    )


def _q_to_mat(
    q: tuple[float, float, float, float],
) -> tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]]:
    c0 = _qrot(q, (1.0, 0.0, 0.0))
    c1 = _qrot(q, (0.0, 1.0, 0.0))
    c2 = _qrot(q, (0.0, 0.0, 1.0))
    return (
        (c0[0], c1[0], c2[0]),
        (c0[1], c1[1], c2[1]),
        (c0[2], c1[2], c2[2]),
    )


def _mat_mul_v(
    m: tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]],
    v: tuple[float, float, float],
) -> tuple[float, float, float]:
    return (
        m[0][0] * v[0] + m[0][1] * v[1] + m[0][2] * v[2],
        m[1][0] * v[0] + m[1][1] * v[1] + m[1][2] * v[2],
        m[2][0] * v[0] + m[2][1] * v[1] + m[2][2] * v[2],
    )


def _mat_inv3(
    m: list[list[float]],
) -> tuple[tuple[float, float, float], tuple[float, float, float], tuple[float, float, float]]:
    a, b, c = m[0]
    d, e, f = m[1]
    g, h, i = m[2]
    det = a * (e * i - f * h) - b * (d * i - f * g) + c * (d * h - e * g)
    if abs(det) < 1e-12:
        raise ValueError(f"Singular skinning matrix during repose (det={det})")
    inv_d = 1.0 / det
    return (
        ((e * i - f * h) * inv_d, (c * h - b * i) * inv_d, (b * f - c * e) * inv_d),
        ((f * g - d * i) * inv_d, (a * i - c * g) * inv_d, (c * d - a * f) * inv_d),
        ((d * h - e * g) * inv_d, (b * g - a * h) * inv_d, (a * e - b * d) * inv_d),
    )


def _repose_pmnm_in_place(
    buf: bytearray,
    pidx: int,
    njoints: int,
    nverts: int,
    ojoints: int,
    overts: int,
) -> None:
    """Transform PMNM bind joints and vertices so ph212203 idle renders as raised GBMID block."""
    if njoints != 5:
        raise ValueError(f"Expected 5 PlayerArm joints for repose, got {njoints}")

    r_idle = [_q_to_mat(_qconj(g)) for g in G_IDLE]
    r_blk = [_q_to_mat(_qconj(g)) for g in G_BLK]
    delta_q = [_qmul(G_IDLE[k], _qconj(G_BLK[k])) for k in range(5)]

    dirs_orig = [_norm(d) for d in DIRS_ORIG]
    sh_new = (SH_ORIG[0], SH_ORIG[1], SH_ORIG[2] + RAISE_Z)
    dirs_new = [_norm(_qrot(delta_q[k + 1], dirs_orig[k])) for k in range(3)]

    j_new = [(0.0, 0.0, 0.0), sh_new]
    for k in range(3):
        j_new.append(_add(j_new[-1], _scale(dirs_new[k], SEG_LENS[k])))

    jp_blk_orig = [(0.0, 0.0, 0.0), SH_ORIG]
    jp_idle_new = [(0.0, 0.0, 0.0), sh_new]
    for k in range(3):
        jp_blk_orig.append(_add(jp_blk_orig[-1], _mat_mul_v(r_blk[k + 1], _scale(dirs_orig[k], SEG_LENS[k]))))
        jp_idle_new.append(_add(jp_idle_new[-1], _mat_mul_v(r_idle[k + 1], _scale(dirs_new[k], SEG_LENS[k]))))

    j_pmnm_orig = [struct.unpack_from("<3f", buf, pidx + ojoints + k * 12) for k in range(5)]
    raise_vec = (0.0, 0.0, RAISE_Z)

    for vid in range(nverts):
        vo = pidx + overts + vid * 40
        v_orig = struct.unpack_from("<3f", buf, vo)
        n_orig = struct.unpack_from("<3f", buf, vo + 20)
        bi = struct.unpack_from("<4B", buf, vo + 32)
        bw = struct.unpack_from("<4B", buf, vo + 36)
        total_w = sum(bw)
        if total_w <= 0:
            continue
        ws = [w / total_w for w in bw]

        mat_a = [[0.0, 0.0, 0.0], [0.0, 0.0, 0.0], [0.0, 0.0, 0.0]]
        rhs = [0.0, 0.0, 0.0]
        nrhs = [0.0, 0.0, 0.0]
        for b_i, w in zip(bi, ws):
            if w <= 0.0:
                continue
            if b_i >= 5:
                raise ValueError(f"Vertex {vid} references out-of-range joint {b_i}")
            ri = r_idle[b_i]
            rb = r_blk[b_i]
            for r in range(3):
                mat_a[r][0] += w * ri[r][0]
                mat_a[r][1] += w * ri[r][1]
                mat_a[r][2] += w * ri[r][2]
            tp = _add(_add(jp_blk_orig[b_i], raise_vec), _mat_mul_v(rb, _sub(v_orig, j_pmnm_orig[b_i])))
            tn = _mat_mul_v(rb, n_orig)
            p_const = _sub(jp_idle_new[b_i], _mat_mul_v(ri, j_new[b_i]))
            for r in range(3):
                rhs[r] += w * (tp[r] - p_const[r])
                nrhs[r] += w * tn[r]

        a_inv = _mat_inv3(mat_a)
        v_new = _mat_mul_v(a_inv, (rhs[0], rhs[1], rhs[2]))
        n_new = _norm(_mat_mul_v(a_inv, (nrhs[0], nrhs[1], nrhs[2])))
        struct.pack_into("<3f", buf, vo, *v_new)
        struct.pack_into("<3f", buf, vo + 20, *n_new)

    for k in range(5):
        struct.pack_into("<3f", buf, pidx + ojoints + k * 12, *j_new[k])


def patch_bjachand_bytes(raw: bytes) -> tuple[bytes, int]:
    """Return (patched_bytes, zeroed_index_count) with blackjack hidden and arm reposed to raised GBMID."""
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

    if (
        njoints == 5
        and nverts > 0
        and pidx + ojoints + 60 <= pidx + overts
        and pidx + overts + nverts * 40 <= len(buf)
    ):
        _repose_pmnm_in_place(buf, pidx, njoints, nverts, ojoints, overts)

    return bytes(buf), zeroed


def build_arm_cal() -> bytes:
    """Build a 586-byte CAL v1 PlayerArm skeleton pre-aligned from ph212203 idle to neutral-wrist GBMID."""
    shoulder = (0.2763, -0.5833, 2.3511)
    seg_dirs = [
        _norm((0.714574, -0.699253, 0.020710)),
        _norm((0.824146, -0.359462, 0.437688)),
        _norm((0.286169, -0.292058, -0.912584)),
    ]
    seg_lens = [0.9575, 0.9585, 0.2621]

    out = bytearray()
    # Header: ver=1, num_torsos=1, num_limbs=1
    out += struct.pack("<III", 1, 1, 1)
    # Torso 0 (268 bytes): joint=0, parent=-1, fcnt=1, fjoints[16], fpts[16]
    out += struct.pack("<IiI", 0, -1, 1)
    fjoints = [1] + [0] * 15
    out += struct.pack("<16I", *fjoints)
    fpts = [shoulder] + [(0.0, 0.0, 0.0)] * 15
    for pt in fpts:
        out += struct.pack("<3f", *pt)
    # Limb 0 (306 bytes): torso_id=0, bend=0, nseg=3, joints[17], seg_dirs[16], seg_lens[16], pad(u32)
    out += struct.pack("<III", 0, 0, 3)
    joints = [1, 2, 3, 4] + [0] * 13
    out += struct.pack("<17H", *joints)
    padded_dirs = seg_dirs + [(0.0, 0.0, 0.0)] * (16 - len(seg_dirs))
    for dv in padded_dirs:
        out += struct.pack("<3f", *dv)
    padded_lens = seg_lens + [0.0] * (16 - len(seg_lens))
    out += struct.pack("<16f", *padded_lens)
    # Trailing CAL v1 float m_MotionScale (1.0f = 0x3f800000; 0.0f breaks PlayerArm positioning)
    out += struct.pack("<f", 1.0)
    assert len(out) == 586
    return bytes(out)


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
        "title": "Lantern Closed Fist",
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
        kpf.writestr("mesh/armbh.cal", build_arm_cal())
        kpf.writestr("sq_scripts/ae_lantern_fist.nut", FIST_MARKER_NUT)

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
    script_dir = Path(__file__).resolve().parent
    if script_dir.name == "scripts" and (script_dir.parent / "pack.py").is_file():
        default_output = script_dir.parent / "dist" / f"{ADDON_MOD_NAME}.zip"
    else:
        default_output = Path.cwd() / f"{ADDON_MOD_NAME}.zip"
    parser.add_argument(
        "--output",
        type=Path,
        default=default_output,
        help=f"Output release zip path (default: {default_output})",
    )
    args = parser.parse_args()

    thiefee_path = args.thiefee.resolve() if args.thiefee is not None else (args.game_dir.resolve() / "mods" / "thiefee.kpf")
    out_zip, raw_len, zeroed = build_fist_addon(thiefee_path, args.output.resolve())
    print(f"Read {thiefee_path} mesh/bjachand.bin ({raw_len} bytes)")
    print(f"Zeroed ND-blackjack.psd index_count ({zeroed} -> 0)")
    print(f"Wrote {out_zip}")


if __name__ == "__main__":
    main()
