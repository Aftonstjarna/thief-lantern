#!/usr/bin/env python3
"""Generate a clean-room Victorian streetlamp-head handheld lantern (LGMD v4) and procedural textures.

Zero external dependencies (Python stdlib only). Outputs:
  - src/obj/aelant.bin
  - src/obj/aelanth.bin
  - src/obj/txt16/aelant_{ir,br,gl,fl,st}.png
  - src/obj/txt/aelant_{ir,br,gl,fl,st}.png
  - src/obj/txt16/aelant_{gl,fl}.mtl
  - src/mesh/aelarm.bin
  - src/mesh/aelarm.cal
  - src/mesh/txt16/aelarm.png
  - src/mesh/txt/aelarm.png
"""

from __future__ import annotations

import math
import struct
import zlib
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
OBJ_DIR = REPO_ROOT / "src" / "obj"
TXT16_DIR = OBJ_DIR / "txt16"
TXT_DIR = OBJ_DIR / "txt"
MESH_DIR = REPO_ROOT / "src" / "mesh"
MESH_TXT16_DIR = MESH_DIR / "txt16"
MESH_TXT_DIR = MESH_DIR / "txt"

MAT_IRON = 0
MAT_BRASS = 1
MAT_GLASS = 2
MAT_FLAME = 3
MAT_STRAP = 4

MATERIALS = [
    ("aelant_ir.png", 1, 0.0, 0.0),
    ("aelant_br.png", 2, 0.0, 0.0),
    ("aelant_gl.png", 3, 0.0, 1.0),
    ("aelant_fl.png", 4, 0.0, 1.0),
    ("aelant_st.png", 5, 0.0, 0.0),
]

FLAME_CENTER = (0.0, 0.0, -0.02)
STRAP_GRIP_Z = 0.78


# ---------------------------------------------------------------------------
# Minimal PNG writer (pure stdlib)
# ---------------------------------------------------------------------------

def _png_chunk(tag: bytes, payload: bytes) -> bytes:
    crc = zlib.crc32(tag + payload) & 0xFFFFFFFF
    return struct.pack(">I", len(payload)) + tag + payload + struct.pack(">I", crc)


def write_png_rgba(path: Path, width: int, height: int, pixels: bytes) -> None:
    if len(pixels) != width * height * 4:
        raise ValueError("Invalid pixel buffer size")
    raw_rows = bytearray()
    stride = width * 4
    for y in range(height):
        raw_rows.append(0)  # filter type 0 (None)
        raw_rows.extend(pixels[y * stride : (y + 1) * stride])
    ihdr = struct.pack(">IIBBBBB", width, height, 8, 6, 0, 0, 0)
    idat = zlib.compress(bytes(raw_rows), level=9)
    data = b"\x89PNG\r\n\x1a\n" + _png_chunk(b"IHDR", ihdr) + _png_chunk(b"IDAT", idat) + _png_chunk(b"IEND", b"")
    path.parent.mkdir(parents=True, exist_ok=True)
    path.write_bytes(data)


def _clamp_u8(v: float) -> int:
    return max(0, min(255, int(round(v))))


def _hash2(x: int, y: int, seed: int) -> float:
    n = (x * 374761393 + y * 668265263 + seed * 1442695041) & 0xFFFFFFFF
    n = ((n ^ (n >> 13)) * 1274126177) & 0xFFFFFFFF
    n = n ^ (n >> 16)
    return n / 4294967295.0


def _smooth_noise(x: float, y: float, period: int, seed: int) -> float:
    xi = int(math.floor(x))
    yi = int(math.floor(y))
    xf = x - xi
    yf = y - yi
    u = xf * xf * (3.0 - 2.0 * xf)
    v = yf * yf * (3.0 - 2.0 * yf)
    x0 = xi % period
    y0 = yi % period
    x1 = (x0 + 1) % period
    y1 = (y0 + 1) % period
    a = _hash2(x0, y0, seed)
    b = _hash2(x1, y0, seed)
    c = _hash2(x0, y1, seed)
    d = _hash2(x1, y1, seed)
    return (a * (1.0 - u) + b * u) * (1.0 - v) + (c * (1.0 - u) + d * u) * v


def make_iron_texture(size: int = 64) -> bytes:
    out = bytearray(size * size * 4)
    for y in range(size):
        for x in range(size):
            n1 = _smooth_noise(x / 8.0, y / 8.0, 8, 11)
            n2 = _smooth_noise(x / 4.0, y / 4.0, 16, 23)
            grain = _hash2(x, y, 37)
            hammer = n1 * 0.55 + n2 * 0.30 + grain * 0.15
            # Subtle riveted border band near top/bottom edges
            edge = 0.0
            if y in (3, 4, size - 5, size - 4):
                edge = 0.08
                if x % 10 in (4, 5):
                    edge = 0.22
            base = 0.14 + 0.16 * hammer + edge
            idx = (y * size + x) * 4
            out[idx] = _clamp_u8(base * 235)
            out[idx + 1] = _clamp_u8(base * 230)
            out[idx + 2] = _clamp_u8(base * 240)
            out[idx + 3] = 255
    return bytes(out)


def make_brass_texture(size: int = 64) -> bytes:
    out = bytearray(size * size * 4)
    for y in range(size):
        for x in range(size):
            n1 = _smooth_noise(x / 8.0, y / 8.0, 8, 41)
            n2 = _smooth_noise(x / 4.0, y / 4.0, 16, 53)
            brush = _smooth_noise(x / 2.0, y / 16.0, 32, 67)
            patina = n1 * 0.45 + n2 * 0.30 + brush * 0.25
            band = 0.10 if y in (0, 1, size - 2, size - 1) else 0.0
            r = 0.48 + 0.34 * patina + band * 0.6
            g = 0.36 + 0.28 * patina + band * 0.45
            b = 0.14 + 0.14 * patina
            idx = (y * size + x) * 4
            out[idx] = _clamp_u8(r * 255)
            out[idx + 1] = _clamp_u8(g * 255)
            out[idx + 2] = _clamp_u8(b * 255)
            out[idx + 3] = 255
    return bytes(out)


def make_glass_texture(size: int = 64) -> bytes:
    out = bytearray(size * size * 4)
    half = (size - 1) * 0.5
    for y in range(size):
        for x in range(size):
            nx = (x - half) / half
            ny = (y - half) / half
            # Brighter warm core slightly below center (where flame sits)
            dist = math.sqrt(nx * nx * 1.15 + (ny - 0.12) * (ny - 0.12) * 0.95)
            glow = max(0.0, 1.0 - dist * 0.72)
            glow = glow * glow * (3.0 - 2.0 * glow)
            frost = (_smooth_noise(x / 5.0, y / 5.0, 13, 89) - 0.5) * 0.08
            # Dark leaded iron border + subtle diamond glazing muntin
            border = min(x, y, size - 1 - x, size - 1 - y)
            lead = 1.0 if border < 3 else (0.55 if border == 3 else 0.0)
            muntin_d = abs(abs(nx) + abs(ny) - 0.95)
            if muntin_d < 0.055 and border >= 3:
                lead = max(lead, 0.72)
            core = max(0.0, min(1.0, 0.36 + 0.64 * glow + frost))
            r = (0.86 + 0.14 * core) * (1.0 - lead * 0.80) + 0.08 * lead
            g = (0.50 + 0.44 * core) * (1.0 - lead * 0.82) + 0.07 * lead
            b = (0.14 + 0.44 * core * core) * (1.0 - lead * 0.82) + 0.07 * lead
            idx = (y * size + x) * 4
            out[idx] = _clamp_u8(r * 255)
            out[idx + 1] = _clamp_u8(g * 255)
            out[idx + 2] = _clamp_u8(b * 255)
            out[idx + 3] = 255
    return bytes(out)


def make_flame_texture(size: int = 64) -> bytes:
    out = bytearray(size * size * 4)
    half = (size - 1) * 0.5
    for y in range(size):
        for x in range(size):
            nx = (x - half) / half
            ny = (y - half) / half
            d = math.sqrt(nx * nx * 1.1 + ny * ny * 0.9)
            t = max(0.0, 1.0 - d)
            r = 1.0
            g = 0.58 + 0.42 * (t ** 0.75)
            b = 0.12 + 0.82 * (t ** 2.2)
            idx = (y * size + x) * 4
            out[idx] = _clamp_u8(r * 255)
            out[idx + 1] = _clamp_u8(g * 255)
            out[idx + 2] = _clamp_u8(b * 255)
            out[idx + 3] = 255
    return bytes(out)


def make_strap_texture(size: int = 64) -> bytes:
    """Generate oiled dark-brown leather strap texture with subtle edge stitching."""
    out = bytearray(size * size * 4)
    for y in range(size):
        for x in range(size):
            n1 = _smooth_noise(x / 6.0, y / 10.0, 12, 101)
            n2 = _smooth_noise(x / 3.0, y / 3.0, 24, 131)
            grain = _hash2(x, y, 151)
            pebble = n1 * 0.50 + n2 * 0.30 + grain * 0.20
            # Slight darkening along edges for oiled leather wear
            edge_dist = min(x, size - 1 - x)
            vignette = 0.74 if edge_dist < 4 else 1.0
            # Subtle warm tan stitching near left and right borders
            stitch = 0.0
            if x in (6, 7, size - 8, size - 7) and (y % 8 in (1, 2, 3, 4)):
                stitch = 1.0
            r = (0.20 + 0.14 * pebble) * vignette
            g = (0.11 + 0.08 * pebble) * vignette
            b = (0.055 + 0.04 * pebble) * vignette
            if stitch > 0.0:
                r = 0.58 + 0.10 * grain
                g = 0.42 + 0.08 * grain
                b = 0.22 + 0.05 * grain
            idx = (y * size + x) * 4
            out[idx] = _clamp_u8(r * 255)
            out[idx + 1] = _clamp_u8(g * 255)
            out[idx + 2] = _clamp_u8(b * 255)
            out[idx + 3] = 255
    return bytes(out)


# ---------------------------------------------------------------------------
# Minimal LGMD v4 mesh builder (outward CW winding verified on LANTERN.BIN)
# ---------------------------------------------------------------------------

Vec3 = tuple[float, float, float]
Vec2 = tuple[float, float]


def _sub(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] - b[0], a[1] - b[1], a[2] - b[2])


def _add(a: Vec3, b: Vec3) -> Vec3:
    return (a[0] + b[0], a[1] + b[1], a[2] + b[2])


def _scale(a: Vec3, s: float) -> Vec3:
    return (a[0] * s, a[1] * s, a[2] * s)


def _dot(a: Vec3, b: Vec3) -> float:
    return a[0] * b[0] + a[1] * b[1] + a[2] * b[2]


def _cross(a: Vec3, b: Vec3) -> Vec3:
    return (
        a[1] * b[2] - a[2] * b[1],
        a[2] * b[0] - a[0] * b[2],
        a[0] * b[1] - a[1] * b[0],
    )


def _norm(v: Vec3) -> Vec3:
    length = math.sqrt(_dot(v, v))
    if length < 1e-8:
        return (0.0, 0.0, 1.0)
    return (v[0] / length, v[1] / length, v[2] / length)


def pack_normal(nx: float, ny: float, nz: float) -> int:
    ix = max(-256, min(256, int(round(nx * 256.0)))) & 0x3FF
    iy = max(-256, min(256, int(round(ny * 256.0)))) & 0x3FF
    iz = max(-256, min(256, int(round(nz * 256.0)))) & 0x3FF
    return (ix << 22) | (iy << 12) | (iz << 2)


class Lgmv4Builder:
    """Builds a single-subobject Dark Engine LGMD v4 binary mesh."""

    def __init__(self, name: str = "aelant") -> None:
        self.name = name
        self.pts: list[Vec3] = []
        self._pt_map: dict[tuple[int, int, int], int] = {}
        self.uvs: list[Vec2] = []
        self._uv_map: dict[tuple[int, int], int] = {}
        self.norms: list[Vec3] = []
        self._norm_map: dict[tuple[int, int, int], int] = {}
        self.lights: list[tuple[int, int]] = []  # (vert_idx, packed_norm)
        self._light_map: dict[tuple[int, int], int] = {}
        self.tris: list[tuple[int, tuple[int, int, int], tuple[int, int, int], tuple[int, int, int], int]] = []
        self.vhots: list[tuple[int, Vec3]] = []

    def add_vert(self, p: Vec3) -> int:
        key = (round(p[0] * 10000), round(p[1] * 10000), round(p[2] * 10000))
        if key not in self._pt_map:
            self._pt_map[key] = len(self.pts)
            self.pts.append((float(p[0]), float(p[1]), float(p[2])))
        return self._pt_map[key]

    def add_uv(self, uv: Vec2) -> int:
        key = (round(uv[0] * 10000), round(uv[1] * 10000))
        if key not in self._uv_map:
            self._uv_map[key] = len(self.uvs)
            self.uvs.append((float(uv[0]), float(uv[1])))
        return self._uv_map[key]

    def add_norm(self, n: Vec3) -> int:
        nn = _norm(n)
        key = (round(nn[0] * 10000), round(nn[1] * 10000), round(nn[2] * 10000))
        if key not in self._norm_map:
            self._norm_map[key] = len(self.norms)
            self.norms.append(nn)
        return self._norm_map[key]

    def add_light(self, v_idx: int, n: Vec3) -> int:
        pk = pack_normal(n[0], n[1], n[2])
        key = (v_idx, pk)
        if key not in self._light_map:
            self._light_map[key] = len(self.lights)
            self.lights.append(key)
        return self._light_map[key]

    def add_tri(self, p0: Vec3, p1: Vec3, p2: Vec3, uv0: Vec2, uv1: Vec2, uv2: Vec2, mat_idx: int, outward: Vec3) -> None:
        """Add a triangle oriented so Dark Engine outward normal ((p2-p0)x(p1-p0)) aligns with `outward`."""
        e1 = _sub(p1, p0)
        e2 = _sub(p2, p0)
        cw_n = _cross(e2, e1)  # Dark Engine uses CW outward winding
        if _dot(cw_n, cw_n) < 1e-12:
            return
        if _dot(cw_n, outward) < 0.0:
            p1, p2 = p2, p1
            uv1, uv2 = uv2, uv1
            cw_n = _scale(cw_n, -1.0)
        n = _norm(cw_n)
        v0, v1, v2 = self.add_vert(p0), self.add_vert(p1), self.add_vert(p2)
        u0, u1, u2 = self.add_uv(uv0), self.add_uv(uv1), self.add_uv(uv2)
        ni = self.add_norm(n)
        l0, l1, l2 = self.add_light(v0, n), self.add_light(v1, n), self.add_light(v2, n)
        self.tris.append((mat_idx, (v0, v1, v2), (l0, l1, l2), (u0, u1, u2), ni))

    def add_quad(self, p0: Vec3, p1: Vec3, p2: Vec3, p3: Vec3, mat_idx: int, outward: Vec3, uv_scale: float = 1.0) -> None:
        uv0, uv1, uv2, uv3 = (0.0, uv_scale), (uv_scale, uv_scale), (uv_scale, 0.0), (0.0, 0.0)
        self.add_tri(p0, p1, p2, uv0, uv1, uv2, mat_idx, outward)
        self.add_tri(p0, p2, p3, uv0, uv2, uv3, mat_idx, outward)

    def add_frustum(
        self,
        ring_bot: list[Vec3],
        ring_top: list[Vec3],
        mat_idx: int,
        cap_bot: bool = False,
        cap_top: bool = False,
        uv_scale: float = 1.0,
    ) -> None:
        n = len(ring_bot)
        c_bot = _scale((sum(p[0] for p in ring_bot), sum(p[1] for p in ring_bot), sum(p[2] for p in ring_bot)), 1.0 / n)
        c_top = _scale((sum(p[0] for p in ring_top), sum(p[1] for p in ring_top), sum(p[2] for p in ring_top)), 1.0 / n)
        for i in range(n):
            j = (i + 1) % n
            mid = _scale(_add(_add(ring_bot[i], ring_bot[j]), _add(ring_top[i], ring_top[j])), 0.25)
            axis_mid = _scale(_add(c_bot, c_top), 0.5)
            outward = _sub(mid, axis_mid)
            self.add_quad(ring_bot[i], ring_bot[j], ring_top[j], ring_top[i], mat_idx, outward, uv_scale)
        if cap_bot:
            for i in range(n):
                j = (i + 1) % n
                self.add_tri(c_bot, ring_bot[j], ring_bot[i], (0.5, 0.5), (0.0, 1.0), (1.0, 1.0), mat_idx, (0.0, 0.0, -1.0))
        if cap_top:
            for i in range(n):
                j = (i + 1) % n
                self.add_tri(c_top, ring_top[i], ring_top[j], (0.5, 0.5), (0.0, 0.0), (1.0, 0.0), mat_idx, (0.0, 0.0, 1.0))

    def add_prism_between(self, a: Vec3, b: Vec3, radius: float, mat_idx: int, sides: int = 4) -> None:
        axis = _sub(b, a)
        dir_v = _norm(axis)
        ref = (0.0, 0.0, 1.0) if abs(dir_v[2]) < 0.9 else (1.0, 0.0, 0.0)
        u = _norm(_cross(dir_v, ref))
        v = _norm(_cross(dir_v, u))
        ring_a: list[Vec3] = []
        ring_b: list[Vec3] = []
        for i in range(sides):
            ang = (i + 0.5) * (2.0 * math.pi / sides)
            off = _add(_scale(u, math.cos(ang) * radius), _scale(v, math.sin(ang) * radius))
            ring_a.append(_add(a, off))
            ring_b.append(_add(b, off))
        self.add_frustum(ring_a, ring_b, mat_idx, cap_bot=True, cap_top=True, uv_scale=1.0)

    def build(self) -> bytes:
        n_pgons = len(self.tris)
        n_verts = len(self.pts)
        n_mats = len(MATERIALS)
        n_vhots = len(self.vhots)
        n_objs = 1
        n_lights = len(self.lights)
        n_norms = len(self.norms)
        n_uv = len(self.uvs)

        if n_pgons * 31 > 65535:
            raise ValueError(f"Polygon byte offsets exceed uint16 ({n_pgons * 31} bytes)")

        xs = [p[0] for p in self.pts]
        ys = [p[1] for p in self.pts]
        zs = [p[2] for p in self.pts]
        bbox_min = (min(xs), min(ys), min(zs))
        bbox_max = (max(xs), max(ys), max(zs))
        radius = max(math.sqrt(_dot(p, p)) for p in self.pts)
        max_pgon_rad = 0.0
        for _, vs, _, _, _ in self.tris:
            p0, p1, p2 = self.pts[vs[0]], self.pts[vs[1]], self.pts[vs[2]]
            c = _scale(_add(_add(p0, p1), p2), 1.0 / 3.0)
            r = max(math.sqrt(_dot(_sub(p, c), _sub(p, c))) for p in (p0, p1, p2))
            if r > max_pgon_rad:
                max_pgon_rad = r

        # Build sections
        subobj = bytearray(93)
        subobj[0:8] = b"head".ljust(8, b"\x00")
        struct.pack_into("<B", subobj, 8, 0)
        struct.pack_into("<i", subobj, 9, -1)
        struct.pack_into("<12h", subobj, 69, -1, -1, 0, n_vhots, 0, n_verts, 0, n_lights, 0, n_norms, 0, 1)

        mats_buf = bytearray()
        mat_aux_buf = bytearray()
        for mname, slot, trans, illum in MATERIALS:
            mats_buf += mname.encode("ascii").ljust(16, b"\x00")
            mats_buf += struct.pack("<BB8x", 0, slot)
            mat_aux_buf += struct.pack("<ff", trans, illum)

        uv_buf = bytearray()
        for u, v in self.uvs:
            uv_buf += struct.pack("<ff", u, v)

        vhot_buf = bytearray()
        for vid, vp in self.vhots:
            vhot_buf += struct.pack("<I3f", vid, vp[0], vp[1], vp[2])

        pts_buf = bytearray()
        for p in self.pts:
            pts_buf += struct.pack("<3f", p[0], p[1], p[2])

        lights_buf = bytearray()
        for v_idx, pk_norm in self.lights:
            lights_buf += struct.pack("<HHI", 0, v_idx, pk_norm)

        norms_buf = bytearray()
        for n in self.norms:
            norms_buf += struct.pack("<3f", n[0], n[1], n[2])

        pgons_buf = bytearray()
        pgon_offsets: list[int] = []
        for idx, (mat_idx, vs, ls, uvs, ni) in enumerate(self.tris):
            pgon_offsets.append(len(pgons_buf))
            n = self.norms[ni]
            p0 = self.pts[vs[0]]
            plane_d = -_dot(n, p0)
            slot = MATERIALS[mat_idx][1]
            pgons_buf += struct.pack("<hhBBHf", idx, slot, 0x1B, 3, ni, plane_d)
            pgons_buf += struct.pack("<3H", *vs)
            pgons_buf += struct.pack("<3H", *ls)
            pgons_buf += struct.pack("<3H", *uvs)
            pgons_buf += struct.pack("<B", mat_idx)

        center = (
            (bbox_min[0] + bbox_max[0]) * 0.5,
            (bbox_min[1] + bbox_max[1]) * 0.5,
            (bbox_min[2] + bbox_max[2]) * 0.5,
        )
        nodes_buf = bytearray()
        # MD_NODE_HEADER (type=4, subobj=0, obj_num=0)
        nodes_buf += struct.pack("<BBB", 4, 0, 0)
        # MD_NODE_RAW (type=0, sphere center, sphere radius, count, offsets[])
        nodes_buf += struct.pack("<B3ffH", 0, center[0], center[1], center[2], radius, n_pgons)
        for off in pgon_offsets:
            nodes_buf += struct.pack("<H", off)

        # Compute file offsets (header is 122 bytes in LGMD v4)
        off_objs = 122
        off_mats = off_objs + len(subobj)
        off_mat_aux = off_mats + len(mats_buf)
        off_uv = off_mat_aux + len(mat_aux_buf)
        off_vhots = off_uv + len(uv_buf)
        off_pts = off_vhots + len(vhot_buf)
        off_lights = off_pts + len(pts_buf)
        off_norms = off_lights + len(lights_buf)
        off_pgons = off_norms + len(norms_buf)
        off_nodes = off_pgons + len(pgons_buf)
        model_size = off_nodes + len(nodes_buf)

        header = bytearray()
        header += b"LGMD"
        header += struct.pack("<I", 4)
        header += self.name.encode("ascii").ljust(8, b"\x00")[:8]
        header += struct.pack("<ff", radius, max_pgon_rad)
        header += struct.pack("<3f", *bbox_max)
        header += struct.pack("<3f", *bbox_min)
        header += struct.pack("<3f", 0.0, 0.0, 0.0)
        header += struct.pack("<HHH", n_pgons, n_verts, 0)
        header += struct.pack("<BBBB", n_mats, 0, n_vhots, n_objs)
        header += struct.pack(
            "<9I",
            off_objs,
            off_mats,
            off_uv,
            off_vhots,
            off_pts,
            off_lights,
            off_norms,
            off_pgons,
            off_nodes,
        )
        header += struct.pack("<IIII", model_size, 2, off_mat_aux, 8)
        assert len(header) == 122

        return bytes(
            header
            + subobj
            + mats_buf
            + mat_aux_buf
            + uv_buf
            + vhot_buf
            + pts_buf
            + lights_buf
            + norms_buf
            + pgons_buf
            + nodes_buf
        )


def _square_ring(half: float, z: float) -> list[Vec3]:
    return [(-half, -half, z), (half, -half, z), (half, half, z), (-half, half, z)]


def _oct_ring(radius: float, z: float) -> list[Vec3]:
    pts: list[Vec3] = []
    for i in range(8):
        ang = (i + 0.5) * (2.0 * math.pi / 8.0)
        pts.append((math.cos(ang) * radius, math.sin(ang) * radius, z))
    return pts


def _rect_ring(hx: float, hy: float, z: float, cx: float = 0.0, cy: float = 0.0) -> list[Vec3]:
    return [
        (cx - hx, cy - hy, z),
        (cx + hx, cy - hy, z),
        (cx + hx, cy + hy, z),
        (cx - hx, cy + hy, z),
    ]


def build_streetlamp_lantern(model_name: str = "aelant", z_offset: float = 0.0) -> bytes:
    """Build a Victorian four-sided streetlamp head chopped off at the neck collar with a leather strap."""
    m = Lgmv4Builder(model_name)
    m.vhots.append((1, FLAME_CENTER))

    # 1. Chopped neck collar (octagonal brass socket + iron lip at base)
    m.add_frustum(_oct_ring(0.068, -0.36), _oct_ring(0.088, -0.28), MAT_BRASS, cap_bot=True, cap_top=False)
    m.add_frustum(_oct_ring(0.098, -0.28), _oct_ring(0.118, -0.24), MAT_IRON, cap_bot=True, cap_top=False)

    # 2. Lower iron pan / sill supporting the four glass panes
    m.add_frustum(_square_ring(0.130, -0.24), _square_ring(0.145, -0.21), MAT_IRON, cap_bot=True, cap_top=True)

    # 3. Recessed four-sided tapered frosted glass panes (bright warm glow)
    g_bot = _square_ring(0.116, -0.21)
    g_top = _square_ring(0.172, 0.16)
    for i in range(4):
        j = (i + 1) % 4
        mid = _scale(_add(_add(g_bot[i], g_bot[j]), _add(g_top[i], g_top[j])), 0.25)
        outward = (mid[0], mid[1], 0.0)
        m.add_quad(g_bot[i], g_bot[j], g_top[j], g_top[i], MAT_GLASS, outward, uv_scale=1.0)

    # 4. Inner flame diamond visible inside the lantern
    fcx, fcy, fcz = FLAME_CENTER
    fl_mid = [(fcx - 0.042, fcy, fcz), (fcx, fcy - 0.042, fcz), (fcx + 0.042, fcy, fcz), (fcx, fcy + 0.042, fcz)]
    fl_bot = (fcx, fcy, fcz - 0.060)
    fl_top = (fcx, fcy, fcz + 0.095)
    for i in range(4):
        j = (i + 1) % 4
        m.add_tri(fl_bot, fl_mid[j], fl_mid[i], (0.5, 1.0), (0.0, 0.5), (1.0, 0.5), MAT_FLAME, _sub(_add(fl_mid[i], fl_mid[j]), _scale(FLAME_CENTER, 2.0)))
        m.add_tri(fl_top, fl_mid[i], fl_mid[j], (0.5, 0.0), (1.0, 0.5), (0.0, 0.5), MAT_FLAME, _sub(_add(fl_mid[i], fl_mid[j]), _scale(FLAME_CENTER, 2.0)))

    # 5. Four solid wrought-iron corner struts flaring outward like a classic streetlamp head
    s_bot = _square_ring(0.128, -0.21)
    s_top = _square_ring(0.184, 0.16)
    for i in range(4):
        m.add_prism_between(s_bot[i], s_top[i], radius=0.017, mat_idx=MAT_IRON, sides=4)

    # 6. Top iron rim cornice / eave overhang
    m.add_frustum(_square_ring(0.185, 0.16), _square_ring(0.212, 0.195), MAT_IRON, cap_bot=True, cap_top=True)

    # 7. Stepped Victorian pyramid hood
    m.add_frustum(_square_ring(0.205, 0.195), _square_ring(0.125, 0.285), MAT_IRON, cap_bot=False, cap_top=True)
    m.add_frustum(_square_ring(0.130, 0.285), _square_ring(0.068, 0.345), MAT_BRASS, cap_bot=False, cap_top=True)

    # 8. Vent chimney & brass finial cap
    m.add_frustum(_oct_ring(0.056, 0.345), _oct_ring(0.064, 0.395), MAT_IRON, cap_bot=False, cap_top=True)
    m.add_frustum(_oct_ring(0.078, 0.395), _oct_ring(0.022, 0.430), MAT_BRASS, cap_bot=True, cap_top=True)

    # 9. Small brass carry ring / bail at the apex
    ring_pts = [
        (0.0, -0.042, 0.430),
        (0.0, -0.048, 0.468),
        (0.0, 0.0, 0.490),
        (0.0, 0.048, 0.468),
        (0.0, 0.042, 0.430),
    ]
    for i in range(len(ring_pts) - 1):
        m.add_prism_between(ring_pts[i], ring_pts[i + 1], radius=0.011, mat_idx=MAT_BRASS, sides=4)

    # 10. Brass clasp / buckle collar + twin rivets linking the apex ring to the leather strap
    m.add_frustum(_rect_ring(0.026, 0.026, 0.485), _rect_ring(0.028, 0.028, 0.535), MAT_BRASS, cap_bot=True, cap_top=True)
    for sx in (-1.0, 1.0):
        m.add_prism_between((sx * 0.026, 0.0, 0.510), (sx * 0.036, 0.0, 0.510), radius=0.008, mat_idx=MAT_IRON, sides=4)

    # 11. Twin vertical leather strap bands rising from buckle collar to the grip loop
    for sx in (-1.0, 1.0):
        cx = sx * 0.018
        m.add_frustum(
            _rect_ring(0.006, 0.018, 0.520, cx=cx),
            _rect_ring(0.006, 0.018, 0.720, cx=cx),
            MAT_STRAP,
            cap_bot=True,
            cap_top=True,
        )

    # 12. Curved leather hand-grip loop centered around STRAP_GRIP_Z (0.78)
    loop_pts: list[Vec3] = []
    n_seg = 12
    for i in range(n_seg + 1):
        ang = -math.pi * 0.5 + (2.0 * math.pi * i) / n_seg
        ly = math.cos(ang) * 0.055
        lz = STRAP_GRIP_Z + math.sin(ang) * 0.060
        loop_pts.append((0.0, ly, lz))
    for i in range(n_seg):
        m.add_prism_between(loop_pts[i], loop_pts[i + 1], radius=0.014, mat_idx=MAT_STRAP, sides=4)

    # 13. Small brass keeper ring where the strap bands meet the bottom of the grip loop
    m.add_frustum(_rect_ring(0.028, 0.024, 0.710), _rect_ring(0.028, 0.024, 0.736), MAT_BRASS, cap_bot=True, cap_top=True)

    if z_offset != 0.0:
        m.pts = [(p[0], p[1], p[2] + z_offset) for p in m.pts]
        m.vhots = [(vid, (vp[0], vp[1], vp[2] + z_offset)) for vid, vp in m.vhots]

    return m.build()


def write_materials() -> None:
    self_lit_mtl = (
        "render_material_only 1\n"
        "render_pass\n"
        "{\n"
        "   texture $TEXTURE\n"
        "   shaded 0\n"
        "}\n"
    )
    TXT16_DIR.mkdir(parents=True, exist_ok=True)
    TXT_DIR.mkdir(parents=True, exist_ok=True)
    for stem in ("aelant_gl", "aelant_fl"):
        (TXT16_DIR / f"{stem}.mtl").write_text(self_lit_mtl, encoding="utf-8")


def make_arm_texture(size: int = 64) -> bytes:
    """Atlas texture: top half (V 0..0.5) dark woven thief sleeve, bottom half (V 0.5..1.0) worn leather glove/bracer."""
    out = bytearray(size * size * 4)
    half = size // 2
    for y in range(size):
        for x in range(size):
            idx = (y * size + x) * 4
            if y < half:
                # Top half: dark charcoal-slate woven cloth sleeve
                weave = 0.5 + 0.5 * math.sin((x + y) * 1.1) * math.cos((x - y) * 0.9)
                n1 = _smooth_noise(x / 6.0, y / 6.0, 10, 101)
                grain = _hash2(x, y, 113)
                shade = 0.13 + 0.07 * n1 + 0.04 * weave + 0.03 * grain
                # Subtle cuff edge darkening near seam
                if y >= half - 2:
                    shade *= 0.72
                out[idx] = _clamp_u8(shade * 210)
                out[idx + 1] = _clamp_u8(shade * 218)
                out[idx + 2] = _clamp_u8(shade * 238)
                out[idx + 3] = 255
            else:
                # Bottom half: dark warm-brown worn leather glove & stitched bracer cuff
                ly = y - half
                n1 = _smooth_noise(x / 5.0, ly / 5.0, 12, 131)
                n2 = _smooth_noise(x / 2.5, ly / 2.5, 24, 149)
                grain = _hash2(x, y, 163)
                leather = 0.16 + 0.10 * n1 + 0.05 * n2 + 0.04 * grain
                # Stitched seam border lines near y = half + 3 and size - 4
                if ly in (3, half - 4) and (x % 4 in (0, 1)):
                    leather += 0.13
                elif ly in (0, 1):
                    leather *= 0.65
                out[idx] = _clamp_u8(leather * 255)
                out[idx + 1] = _clamp_u8(leather * 182)
                out[idx + 2] = _clamp_u8(leather * 124)
                out[idx + 3] = 255
    return bytes(out)


def build_arm_cal() -> bytes:
    """Build a 586-byte CAL v1 PlayerArm skeleton raised into the right-hand lantern-holding position."""
    # Baseline vanilla shoulder (+0.276, -0.583, +1.471) raised by (-0.80, +1.12, +1.95)
    # so the hanging lantern sits cleanly inside the lower-right 16:9 viewport.
    shoulder = (-0.524, 0.537, 3.421)
    seg_dirs = [
        _norm((-0.261, -0.946, -0.193)),
        _norm((0.351, -0.933, -0.076)),
        _norm((0.377, -0.925, -0.047)),
    ]
    seg_lens = [0.9575, 0.9585, 0.7416]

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


class LgmmV1Builder:
    """Builds a clean-room multi-segment rigid Dark Engine LGMM v1 mesh."""

    def __init__(self, tex_name: str = "aelarm.png", sjoints: int = 5) -> None:
        self.tex_name = tex_name
        self.sjoints = sjoints
        # Each segment: (joint_id, verts, uvs, tris_ccw)
        # where each tri is (v0, v1, v2, norm) in segment-local coordinates with CCW outward winding.
        self.segments: list[tuple[int, list[Vec3], list[Vec2], list[tuple[int, int, int, Vec3]]]] = []

    def add_segment(self, joint_id: int) -> int:
        idx = len(self.segments)
        self.segments.append((joint_id, [], [], []))
        return idx

    def _add_vert(self, seg_idx: int, p: Vec3, uv: Vec2) -> int:
        _, verts, uvs, _ = self.segments[seg_idx]
        vi = len(verts)
        verts.append((float(p[0]), float(p[1]), float(p[2])))
        uvs.append((float(uv[0]), float(uv[1])))
        return vi

    def add_tri(
        self,
        seg_idx: int,
        p0: Vec3,
        p1: Vec3,
        p2: Vec3,
        uv0: Vec2,
        uv1: Vec2,
        uv2: Vec2,
        outward: Vec3,
    ) -> None:
        """Add a CCW-wound triangle matching outward normal ((p1-p0)x(p2-p0) . outward > 0)."""
        e1 = _sub(p1, p0)
        e2 = _sub(p2, p0)
        ccw_n = _cross(e1, e2)
        if _dot(ccw_n, ccw_n) < 1e-12:
            return
        if _dot(ccw_n, outward) < 0.0:
            p1, p2 = p2, p1
            uv1, uv2 = uv2, uv1
            ccw_n = _scale(ccw_n, -1.0)
        n = _norm(ccw_n)
        v0 = self._add_vert(seg_idx, p0, uv0)
        v1 = self._add_vert(seg_idx, p1, uv1)
        v2 = self._add_vert(seg_idx, p2, uv2)
        self.segments[seg_idx][3].append((v0, v1, v2, n))

    def add_tube_chain(
        self,
        seg_idx: int,
        rings: list[list[Vec3]],
        v_coords: list[float],
        cap_start: bool = False,
        cap_end: bool = False,
        u_wrap: float = 1.0,
    ) -> None:
        """Connect a sequence of equal-length point rings into a closed tube with smooth CCW winding."""
        n_sides = len(rings[0])
        centers = [
            _scale(
                (sum(p[0] for p in r) / n_sides, sum(p[1] for p in r) / n_sides, sum(p[2] for p in r) / n_sides),
                1.0,
            )
            for r in rings
        ]
        # Reuse vertices along the tube so averaged vertex normals are smooth
        _, verts, uvs, tris = self.segments[seg_idx]
        ring_vidx: list[list[int]] = []
        for r_i, ring in enumerate(rings):
            row: list[int] = []
            vv = v_coords[r_i]
            for s_i in range(n_sides + 1):
                p = ring[s_i % n_sides]
                uu = (s_i / n_sides) * u_wrap
                row.append(self._add_vert(seg_idx, p, (uu, vv)))
            ring_vidx.append(row)

        def _emit_ccw_idx(i0: int, i1: int, i2: int, outward: Vec3) -> None:
            p0, p1, p2 = verts[i0], verts[i1], verts[i2]
            ccw_n = _cross(_sub(p1, p0), _sub(p2, p0))
            if _dot(ccw_n, ccw_n) < 1e-12:
                return
            if _dot(ccw_n, outward) < 0.0:
                i1, i2 = i2, i1
                ccw_n = _scale(ccw_n, -1.0)
            tris.append((i0, i1, i2, _norm(ccw_n)))

        for r_i in range(len(rings) - 1):
            c_mid = _scale(_add(centers[r_i], centers[r_i + 1]), 0.5)
            for s_i in range(n_sides):
                i00 = ring_vidx[r_i][s_i]
                i01 = ring_vidx[r_i][s_i + 1]
                i11 = ring_vidx[r_i + 1][s_i + 1]
                i10 = ring_vidx[r_i + 1][s_i]
                q_mid = _scale(_add(_add(verts[i00], verts[i01]), _add(verts[i11], verts[i10])), 0.25)
                outward = _sub(q_mid, c_mid)
                _emit_ccw_idx(i00, i01, i11, outward)
                _emit_ccw_idx(i00, i11, i10, outward)

        if cap_start:
            c0 = centers[0]
            out_dir = _norm(_sub(c0, centers[1]))
            ci = self._add_vert(seg_idx, c0, (0.5, v_coords[0]))
            for s_i in range(n_sides):
                _emit_ccw_idx(ci, ring_vidx[0][s_i + 1], ring_vidx[0][s_i], out_dir)
        if cap_end:
            c_last = centers[-1]
            out_dir = _norm(_sub(c_last, centers[-2]))
            ci = self._add_vert(seg_idx, c_last, (0.5, v_coords[-1]))
            for s_i in range(n_sides):
                _emit_ccw_idx(ci, ring_vidx[-1][s_i], ring_vidx[-1][s_i + 1], out_dir)

    def build(self) -> bytes:
        n_segs = len(self.segments)
        n_smatrs = 1
        smatseg_entries: list[tuple[int, int, int, int, int, int, int]] = []
        pgon_bytes = bytearray()
        pnorm_bytes = bytearray()
        vert_bytes = bytearray()
        uv_vn_bytes = bytearray()

        pgon_cursor = 0
        vert_cursor = 0
        for seg_idx, (_, verts, uvs, tris) in enumerate(self.segments):
            v_start = vert_cursor
            p_start = pgon_cursor
            v_cnt = len(verts)
            p_cnt = len(tris)

            # Accumulate smooth per-vertex normals inside this segment
            vn_acc = [[0.0, 0.0, 0.0] for _ in range(v_cnt)]
            for lv0, lv1, lv2, n in tris:
                gv0, gv1, gv2 = v_start + lv0, v_start + lv1, v_start + lv2
                p0 = verts[lv0]
                plane_d = -_dot(n, p0)
                pgon_bytes += struct.pack("<4Hf2H", gv0, gv1, gv2, 0, plane_d, pgon_cursor, 0xFFFF)
                pnorm_bytes += struct.pack("<3f", n[0], n[1], n[2])
                for lv in (lv0, lv1, lv2):
                    vn_acc[lv][0] += n[0]
                    vn_acc[lv][1] += n[1]
                    vn_acc[lv][2] += n[2]
                pgon_cursor += 1

            for lv in range(v_cnt):
                px, py, pz = verts[lv]
                vert_bytes += struct.pack("<3f", px, py, pz)
                nx, ny, nz = _norm((vn_acc[lv][0], vn_acc[lv][1], vn_acc[lv][2]))
                uu, vv = uvs[lv]
                uv_vn_bytes += struct.pack("<2fI", uu, vv, pack_normal(nx, ny, nz))

            smatseg_entries.append((p_cnt, p_start, v_cnt, v_start, 0, 0, seg_idx))
            vert_cursor += v_cnt

        total_pgons = pgon_cursor
        total_verts = vert_cursor

        joint_map = bytes(list(range(self.sjoints)) + list(range(self.sjoints)))
        seg_bytes = bytearray()
        for seg_idx, (joint_id, _, _, _) in enumerate(self.segments):
            # rigid=0, smatseg_cnt=1, smatseg_map = self.sjoints + seg_idx (matches retail armbh.bin)
            seg_bytes += struct.pack("<I4B12s", 0, joint_id, 1, self.sjoints + seg_idx, 0, b"\x00" * 12)

        tex_raw = self.tex_name.encode("ascii")[:15].ljust(16, b"\x00")
        smatr_bytes = tex_raw + struct.pack("<2IBBH3I", 0, 0, 0, n_segs, 0, total_pgons, total_verts, 0)

        smatseg_bytes = bytearray()
        for ent in smatseg_entries:
            smatseg_bytes += struct.pack("<4HI2H", *ent)

        off_jmap = 0x48
        off_segs = off_jmap + len(joint_map)
        off_smatrs = off_segs + len(seg_bytes)
        off_smatsegs = off_smatrs + len(smatr_bytes)
        off_pgons = off_smatsegs + len(smatseg_bytes)
        off_pnorms = off_pgons + len(pgon_bytes)
        off_verts = off_pnorms + len(pnorm_bytes)
        off_uv_vn = off_verts + len(vert_bytes)
        off_weights = off_uv_vn + len(uv_vn_bytes)

        hdr = struct.pack(
            "<4s4I4B2HI10I",
            b"LGMM",
            1,
            0,
            0,
            0,
            0,
            n_segs,
            n_smatrs,
            self.sjoints,
            total_pgons,
            total_verts,
            0,  # weights = 0 (rigid segments)
            off_jmap,
            off_segs,
            off_smatrs,
            off_smatsegs,
            off_pgons,
            off_pnorms,
            off_verts,
            off_uv_vn,
            off_weights,
            0,
        )
        return bytes(hdr + joint_map + seg_bytes + smatr_bytes + smatseg_bytes + pgon_bytes + pnorm_bytes + vert_bytes + uv_vn_bytes)


def _ortho_frame(axis: Vec3) -> tuple[Vec3, Vec3, Vec3]:
    fwd = _norm(axis)
    world_up = (0.0, 0.0, 1.0) if abs(fwd[2]) < 0.9 else (1.0, 0.0, 0.0)
    side = _norm(_cross(fwd, world_up))
    up = _norm(_cross(side, fwd))
    return fwd, side, up


def _ellipse_ring(center: Vec3, side: Vec3, up: Vec3, r_side: float, r_up: float, sides: int = 8) -> list[Vec3]:
    ring: list[Vec3] = []
    for i in range(sides):
        ang = (2.0 * math.pi * i) / sides
        off = _add(_scale(side, math.cos(ang) * r_side), _scale(up, math.sin(ang) * r_up))
        ring.append(_add(center, off))
    return ring


def build_lantern_arm() -> bytes:
    """Build a clean-room rigid two-segment LGMM v1 sleeved forearm + gloved hand gripping the lantern strap."""
    b = LgmmV1Builder(tex_name="aelarm.png", sjoints=5)

    # Segment 0 (joint 2: elbow -> wrist) along seg1
    seg1_vec = (0.351 * 0.9585, -0.933 * 0.9585, -0.076 * 0.9585)
    _, s1_side, s1_up = _ortho_frame(seg1_vec)
    forearm = b.add_segment(joint_id=2)

    # Dark cloth thief sleeve (t = 0.0 -> 0.72), V in [0.04..0.46]
    sleeve_ts = [0.0, 0.36, 0.72]
    sleeve_rs = [(0.145, 0.140), (0.130, 0.125), (0.115, 0.110)]
    sleeve_rings = [_ellipse_ring(_scale(seg1_vec, t), s1_side, s1_up, rs, ru, sides=8) for t, (rs, ru) in zip(sleeve_ts, sleeve_rs)]
    b.add_tube_chain(forearm, sleeve_rings, [0.04, 0.25, 0.46], cap_start=True, cap_end=False)

    # Slightly flared stitched leather bracer/cuff overlapping past the wrist (t = 0.70 -> 1.04), V in [0.54..0.96]
    cuff_ts = [0.70, 0.88, 1.04]
    cuff_rs = [(0.128, 0.122), (0.120, 0.114), (0.108, 0.100)]
    cuff_rings = [_ellipse_ring(_scale(seg1_vec, t), s1_side, s1_up, rs, ru, sides=8) for t, (rs, ru) in zip(cuff_ts, cuff_rs)]
    b.add_tube_chain(forearm, cuff_rings, [0.54, 0.76, 0.96], cap_start=True, cap_end=True)

    # Segment 1 (joint 3: wrist -> fingers) along seg2
    seg2_vec = (0.377 * 0.7416, -0.925 * 0.7416, -0.047 * 0.7416)
    f_fwd, f_side, f_up = _ortho_frame(seg2_vec)
    seg2_len = math.sqrt(_dot(seg2_vec, seg2_vec))
    hand = b.add_segment(joint_id=3)

    # Gloved wrist collar + flattened palm (t = -0.04 -> 0.72), V in [0.54..0.96]
    palm_specs = [
        (-0.04, 0.092, 0.072, 0.0),
        (0.24, 0.105, 0.074, 0.0),
        (0.52, 0.110, 0.068, 0.0),
        (0.72, 0.102, 0.060, -0.008),
    ]
    palm_rings = [
        _ellipse_ring(_add(_scale(seg2_vec, t), _scale(f_up, zoff)), f_side, f_up, rs, ru, sides=8)
        for t, rs, ru, zoff in palm_specs
    ]
    b.add_tube_chain(hand, palm_rings, [0.54, 0.68, 0.82, 0.96], cap_start=True, cap_end=True)

    # Four curled gloved fingers arching from palm (t = 0.70) around the grip loop at seg2_len (t = 1.00)
    finger_offsets = [-0.072, -0.024, 0.024, 0.070]
    finger_radii = [0.021, 0.022, 0.021, 0.018]
    for f_off, f_rad in zip(finger_offsets, finger_radii):
        ctrl = [
            (0.68 * seg2_len, f_off, 0.012),
            (0.88 * seg2_len, f_off, 0.056),
            (1.06 * seg2_len, f_off, 0.042),
            (1.08 * seg2_len, f_off, -0.022),
            (0.94 * seg2_len, f_off, -0.054),
        ]
        rings: list[list[Vec3]] = []
        for idx, (c_f, c_s, c_u) in enumerate(ctrl):
            center = _add(_add(_scale(f_fwd, c_f), _scale(f_side, c_s)), _scale(f_up, c_u))
            if idx == 0:
                tang = (ctrl[1][0] - c_f, ctrl[1][1] - c_s, ctrl[1][2] - c_u)
            elif idx == len(ctrl) - 1:
                tang = (c_f - ctrl[-2][0], c_s - ctrl[-2][1], c_u - ctrl[-2][2])
            else:
                tang = (ctrl[idx + 1][0] - ctrl[idx - 1][0], ctrl[idx + 1][1] - ctrl[idx - 1][1], ctrl[idx + 1][2] - ctrl[idx - 1][2])
            t_vec = _norm(_add(_add(_scale(f_fwd, tang[0]), _scale(f_side, tang[1])), _scale(f_up, tang[2])))
            _, r_u, r_v = _ortho_frame(t_vec)
            rad = f_rad * (1.0 - 0.12 * (idx / (len(ctrl) - 1)))
            rings.append(_ellipse_ring(center, r_u, r_v, rad, rad * 0.92, sides=6))
        b.add_tube_chain(hand, rings, [0.56, 0.66, 0.76, 0.86, 0.95], cap_start=True, cap_end=True)

    # Curled gloved thumb arching from inner palm (t = 0.35) to meet forefinger near t = 0.88
    thumb_ctrl = [
        (0.35 * seg2_len, -0.088, -0.015),
        (0.56 * seg2_len, -0.118, -0.036),
        (0.76 * seg2_len, -0.104, -0.062),
        (0.88 * seg2_len, -0.066, -0.068),
    ]
    thumb_rings: list[list[Vec3]] = []
    for idx, (c_f, c_s, c_u) in enumerate(thumb_ctrl):
        center = _add(_add(_scale(f_fwd, c_f), _scale(f_side, c_s)), _scale(f_up, c_u))
        if idx == 0:
            tang = (thumb_ctrl[1][0] - c_f, thumb_ctrl[1][1] - c_s, thumb_ctrl[1][2] - c_u)
        elif idx == len(thumb_ctrl) - 1:
            tang = (c_f - thumb_ctrl[-2][0], c_s - thumb_ctrl[-2][1], c_u - thumb_ctrl[-2][2])
        else:
            tang = (
                thumb_ctrl[idx + 1][0] - thumb_ctrl[idx - 1][0],
                thumb_ctrl[idx + 1][1] - thumb_ctrl[idx - 1][1],
                thumb_ctrl[idx + 1][2] - thumb_ctrl[idx - 1][2],
            )
        t_vec = _norm(_add(_add(_scale(f_fwd, tang[0]), _scale(f_side, tang[1])), _scale(f_up, tang[2])))
        _, r_u, r_v = _ortho_frame(t_vec)
        rad = 0.025 * (1.0 - 0.16 * (idx / (len(thumb_ctrl) - 1)))
        thumb_rings.append(_ellipse_ring(center, r_u, r_v, rad, rad * 0.9, sides=6))
    b.add_tube_chain(hand, thumb_rings, [0.58, 0.70, 0.82, 0.94], cap_start=True, cap_end=True)

    return b.build()


def main() -> None:
    OBJ_DIR.mkdir(parents=True, exist_ok=True)
    MESH_DIR.mkdir(parents=True, exist_ok=True)
    textures = {
        "aelant_ir.png": make_iron_texture(64),
        "aelant_br.png": make_brass_texture(64),
        "aelant_gl.png": make_glass_texture(64),
        "aelant_fl.png": make_flame_texture(64),
        "aelant_st.png": make_strap_texture(64),
    }
    for fname, rgba in textures.items():
        write_png_rgba(TXT16_DIR / fname, 64, 64, rgba)
        write_png_rgba(TXT_DIR / fname, 64, 64, rgba)
    write_materials()
    model_bytes = build_streetlamp_lantern("aelant", z_offset=0.0)
    out_path = OBJ_DIR / "aelant.bin"
    out_path.write_bytes(model_bytes)
    held_bytes = build_streetlamp_lantern("aelanth", z_offset=-STRAP_GRIP_Z)
    held_path = OBJ_DIR / "aelanth.bin"
    held_path.write_bytes(held_bytes)

    arm_rgba = make_arm_texture(64)
    write_png_rgba(MESH_TXT16_DIR / "aelarm.png", 64, 64, arm_rgba)
    write_png_rgba(MESH_TXT_DIR / "aelarm.png", 64, 64, arm_rgba)
    arm_cal_bytes = build_arm_cal()
    arm_cal_path = MESH_DIR / "aelarm.cal"
    arm_cal_path.write_bytes(arm_cal_bytes)
    arm_bin_bytes = build_lantern_arm()
    arm_bin_path = MESH_DIR / "aelarm.bin"
    arm_bin_path.write_bytes(arm_bin_bytes)

    print(
        f"Built {out_path} ({len(model_bytes)} bytes), "
        f"{held_path} ({len(held_bytes)} bytes), "
        f"{arm_bin_path} ({len(arm_bin_bytes)} bytes), "
        f"{arm_cal_path} ({len(arm_cal_bytes)} bytes), "
        f"and {len(textures) + 1} textures."
    )


if __name__ == "__main__":
    main()
