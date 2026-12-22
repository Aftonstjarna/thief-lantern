"""Unit tests verifying the generated LGMD v4 lantern mesh and procedural textures."""

from __future__ import annotations

import math
import struct
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
OBJ_DIR = REPO_ROOT / "src" / "obj"
MESH_DIR = REPO_ROOT / "src" / "mesh"
MODEL_PATH = OBJ_DIR / "aelant.bin"
HELD_MODEL_PATH = OBJ_DIR / "aelanth.bin"
ARM_MODEL_PATH = MESH_DIR / "aelarm.bin"
ARM_CAL_PATH = MESH_DIR / "aelarm.cal"
TEXTURE_NAMES = ("aelant_ir.png", "aelant_br.png", "aelant_gl.png", "aelant_fl.png", "aelant_st.png")


class TestLanternMesh(unittest.TestCase):
    def test_textures_and_materials_present(self) -> None:
        for tex in TEXTURE_NAMES:
            for folder in ("txt16", "txt"):
                p = OBJ_DIR / folder / tex
                self.assertTrue(p.is_file(), f"Missing texture {p}")
                data = p.read_bytes()
                self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n", f"Bad PNG signature in {p}")
                ihdr_len = struct.unpack_from(">I", data, 8)[0]
                self.assertEqual(ihdr_len, 13)
                self.assertEqual(data[12:16], b"IHDR")
                w, h, depth, ctype = struct.unpack_from(">IIBB", data, 16)
                self.assertEqual((w, h, depth, ctype), (64, 64, 8, 6))
        for stem in ("aelant_gl", "aelant_fl"):
            mtl = OBJ_DIR / "txt16" / f"{stem}.mtl"
            self.assertTrue(mtl.is_file(), f"Missing material {mtl}")
            text = mtl.read_text(encoding="utf-8")
            self.assertIn("shaded 0", text)

    def _verify_lgmd_v4(self, path: Path, max_radius: float) -> tuple[tuple[float, float, float], tuple[float, float, float]]:
        self.assertTrue(path.is_file(), f"Missing {path}")
        b = path.read_bytes()
        self.assertEqual(b[:4], b"LGMD")
        ver = struct.unpack_from("<I", b, 4)[0]
        self.assertEqual(ver, 4)

        radius, max_pgon_rad = struct.unpack_from("<ff", b, 16)
        self.assertTrue(math.isfinite(radius) and 0.3 < radius < max_radius)
        self.assertTrue(math.isfinite(max_pgon_rad) and max_pgon_rad > 0.0)

        bbox_max = struct.unpack_from("<3f", b, 24)
        bbox_min = struct.unpack_from("<3f", b, 36)
        for lo, hi in zip(bbox_min, bbox_max):
            self.assertTrue(math.isfinite(lo) and math.isfinite(hi) and lo < hi)

        n_pgons, n_verts, n_parms = struct.unpack_from("<HHH", b, 60)
        n_mats, n_calls, n_vhots, n_objs = struct.unpack_from("<BBBB", b, 66)
        self.assertEqual((n_parms, n_mats, n_calls, n_vhots, n_objs), (0, 5, 0, 1, 1))
        self.assertGreater(n_pgons, 100)
        self.assertGreater(n_verts, 60)

        offs = struct.unpack_from("<9I", b, 70)
        off_objs, off_mats, off_uv, off_vhots, off_pts, off_lights, off_norms, off_pgons, off_nodes = offs
        model_size, mat_flags, off_mat_aux, mat_aux_size = struct.unpack_from("<4I", b, 106)
        self.assertEqual(off_objs, 122)
        self.assertEqual(model_size, len(b))
        self.assertEqual(mat_flags, 2)
        self.assertEqual(mat_aux_size, 8)
        self.assertEqual(off_mat_aux, off_mats + n_mats * 26)
        self.assertEqual(off_uv, off_mat_aux + n_mats * 8)

        # Verify section sizes match counts
        self.assertEqual(off_mats - off_objs, 93)
        self.assertEqual(off_pts - off_vhots, n_vhots * 16)
        self.assertEqual(off_lights - off_pts, n_verts * 12)
        self.assertEqual((off_norms - off_lights) % 8, 0)
        self.assertEqual((off_pgons - off_norms) % 12, 0)
        self.assertEqual(off_nodes - off_pgons, n_pgons * 31)

        pts = [struct.unpack_from("<3f", b, off_pts + i * 12) for i in range(n_verts)]
        n_norms = (off_pgons - off_norms) // 12
        norms = [struct.unpack_from("<3f", b, off_norms + i * 12) for i in range(n_norms)]
        n_lights = (off_norms - off_lights) // 8
        n_uv = (off_vhots - off_uv) // 8

        # Verify all points and normals are finite and normals are unit length
        for p in pts:
            self.assertTrue(all(math.isfinite(c) for c in p))
        for n in norms:
            self.assertTrue(all(math.isfinite(c) for c in n))
            mag = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
            self.assertAlmostEqual(mag, 1.0, places=4)

        # Verify every polygon record, indices, CW winding vs normal, and plane_d
        pos = off_pgons
        expected_offsets = []
        for i in range(n_pgons):
            expected_offsets.append(pos - off_pgons)
            idx, slot, ptype, nv, ni, plane_d = struct.unpack_from("<hhBBHf", b, pos)
            self.assertEqual(idx, i)
            self.assertIn(slot, (1, 2, 3, 4, 5))
            self.assertEqual((ptype, nv), (0x1B, 3))
            self.assertLess(ni, n_norms)
            vs = struct.unpack_from("<3H", b, pos + 12)
            ls = struct.unpack_from("<3H", b, pos + 18)
            uvs = struct.unpack_from("<3H", b, pos + 24)
            mat_idx = b[pos + 30]
            self.assertEqual(mat_idx, slot - 1)
            for v in vs:
                self.assertLess(v, n_verts)
            for lt in ls:
                self.assertLess(lt, n_lights)
            for u in uvs:
                self.assertLess(u, n_uv)
            p0, p1, p2 = pts[vs[0]], pts[vs[1]], pts[vs[2]]
            n = norms[ni]
            e1 = (p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2])
            e2 = (p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2])
            # Dark Engine CW outward normal: e2 x e1
            cw_n = (
                e2[1] * e1[2] - e2[2] * e1[1],
                e2[2] * e1[0] - e2[0] * e1[2],
                e2[0] * e1[1] - e2[1] * e1[0],
            )
            dot_cw = cw_n[0] * n[0] + cw_n[1] * n[1] + cw_n[2] * n[2]
            self.assertGreater(dot_cw, 0.0, f"Polygon {i} winding does not match normal")
            expected_d = -(n[0] * p0[0] + n[1] * p0[1] + n[2] * p0[2])
            self.assertAlmostEqual(plane_d, expected_d, places=4)
            pos += 31
        self.assertEqual(pos, off_nodes)

        # Verify node tree
        self.assertEqual(b[off_nodes : off_nodes + 3], b"\x04\x00\x00")
        ntype, cx, cy, cz, srad, node_cnt = struct.unpack_from("<B3ffH", b, off_nodes + 3)
        self.assertEqual((ntype, node_cnt), (0, n_pgons))
        node_offs = list(struct.unpack_from(f"<{node_cnt}H", b, off_nodes + 3 + 19))
        self.assertEqual(node_offs, expected_offsets)
        self.assertEqual(off_nodes + 3 + 19 + node_cnt * 2, len(b))
        return bbox_min, bbox_max

    def test_lgmd_v4_structure_and_integrity(self) -> None:
        self._verify_lgmd_v4(MODEL_PATH, max_radius=1.0)
        held_min, held_max = self._verify_lgmd_v4(HELD_MODEL_PATH, max_radius=1.4)
        # Grip-anchored held mesh must straddle Z=0 at the strap loop and hang below it
        self.assertGreaterEqual(held_max[2], 0.0)
        self.assertLess(held_min[2], -0.9)

    def test_arm_texture_cal_and_lgmm_v1(self) -> None:
        # 1. Verify arm atlas textures
        for folder in ("txt16", "txt"):
            p = MESH_DIR / folder / "aelarm.png"
            self.assertTrue(p.is_file(), f"Missing arm texture {p}")
            data = p.read_bytes()
            self.assertEqual(data[:8], b"\x89PNG\r\n\x1a\n")
            ihdr_len = struct.unpack_from(">I", data, 8)[0]
            self.assertEqual(ihdr_len, 13)
            self.assertEqual(data[12:16], b"IHDR")
            w, h, depth, ctype = struct.unpack_from(">IIBB", data, 16)
            self.assertEqual((w, h, depth, ctype), (64, 64, 8, 6))

        # 2. Verify CAL v1 PlayerArm skeleton
        self.assertTrue(ARM_CAL_PATH.is_file(), f"Missing {ARM_CAL_PATH}")
        cal = ARM_CAL_PATH.read_bytes()
        self.assertEqual(len(cal), 586)
        ver, nt, nl = struct.unpack_from("<III", cal, 0)
        self.assertEqual((ver, nt, nl), (1, 1, 1))
        joint, parent, fcnt = struct.unpack_from("<IiI", cal, 12)
        self.assertEqual((joint, parent, fcnt), (0, -1, 1))
        shoulder = struct.unpack_from("<3f", cal, 12 + 12 + 64)
        self.assertTrue(all(math.isfinite(c) for c in shoulder))
        self.assertGreater(shoulder[2], 2.5)
        nseg = struct.unpack_from("<I", cal, 280 + 8)[0]
        self.assertEqual(nseg, 3)
        seg_dirs = [struct.unpack_from("<3f", cal, 280 + 46 + i * 12) for i in range(nseg)]
        seg_lens = struct.unpack_from(f"<{nseg}f", cal, 280 + 238)
        for dv in seg_dirs:
            mag = math.sqrt(dv[0] * dv[0] + dv[1] * dv[1] + dv[2] * dv[2])
            self.assertAlmostEqual(mag, 1.0, places=4)
        for ln in seg_lens:
            self.assertTrue(math.isfinite(ln) and ln > 0.0)
        cal_scale = struct.unpack_from("<f", cal, 582)[0]
        self.assertAlmostEqual(cal_scale, 1.0, places=5)

        # 3. Verify LGMM v1 mesh
        self.assertTrue(ARM_MODEL_PATH.is_file(), f"Missing {ARM_MODEL_PATH}")
        b = ARM_MODEL_PATH.read_bytes()
        magic, ver, f0, f1, f2, layout, n_segs, n_smatrs, n_sjoints, n_pgons, n_verts, n_weights = struct.unpack_from(
            "<4s4I4B2HI", b, 0
        )
        self.assertEqual((magic, ver, layout, n_segs, n_smatrs, n_sjoints, n_weights), (b"LGMM", 1, 0, 2, 1, 5, 0))
        self.assertGreater(n_pgons, 100)
        self.assertGreater(n_verts, 60)

        offs = struct.unpack_from("<10I", b, 0x20)
        off_jmap, off_segs, off_smatrs, off_smatsegs, off_pgons, off_pnorms, off_verts, off_uv_vn, off_weights, off_pad = offs
        self.assertEqual(off_jmap, 0x48)
        self.assertEqual(off_segs - off_jmap, n_sjoints * 2)
        self.assertEqual(off_smatrs - off_segs, n_segs * 20)
        self.assertEqual(off_smatsegs - off_smatrs, n_smatrs * 40)
        self.assertEqual(off_pgons - off_smatsegs, n_segs * 16)
        self.assertEqual(off_pnorms - off_pgons, n_pgons * 16)
        self.assertEqual(off_verts - off_pnorms, n_pgons * 12)
        self.assertEqual(off_uv_vn - off_verts, n_verts * 12)
        self.assertEqual(off_weights - off_uv_vn, n_verts * 12)
        self.assertEqual(off_weights, len(b))
        self.assertEqual(off_pad, 0)

        # Verify smatr and smatseg ranges
        tex_raw = b[off_smatrs : off_smatrs + 16].split(b"\x00")[0]
        self.assertEqual(tex_raw, b"aelarm.png")
        s_cnt, sm_pgons, sm_verts = struct.unpack_from("<B2xII", b, off_smatrs + 25)
        self.assertEqual((s_cnt, sm_pgons, sm_verts), (n_segs, n_pgons, n_verts))

        verts = [struct.unpack_from("<3f", b, off_verts + i * 12) for i in range(n_verts)]
        norms = [struct.unpack_from("<3f", b, off_pnorms + i * 12) for i in range(n_pgons)]
        for p in verts:
            self.assertTrue(all(math.isfinite(c) for c in p))
        for n in norms:
            mag = math.sqrt(n[0] * n[0] + n[1] * n[1] + n[2] * n[2])
            self.assertAlmostEqual(mag, 1.0, places=4)

        p_total = 0
        v_total = 0
        for s_i in range(n_segs):
            pc, ps, vc, vs, _, mat_i, seg_i = struct.unpack_from("<4HI2H", b, off_smatsegs + s_i * 16)
            self.assertEqual((ps, vs, mat_i, seg_i), (p_total, v_total, 0, s_i))
            self.assertGreater(pc, 0)
            self.assertGreater(vc, 0)
            for p_i in range(ps, ps + pc):
                v0, v1, v2, mat, plane_d, ni, pad = struct.unpack_from("<4Hf2H", b, off_pgons + p_i * 16)
                self.assertEqual((mat, ni, pad), (0, p_i, 0xFFFF))
                for v in (v0, v1, v2):
                    self.assertTrue(vs <= v < vs + vc)
                p0, p1, p2 = verts[v0], verts[v1], verts[v2]
                n = norms[ni]
                e1 = (p1[0] - p0[0], p1[1] - p0[1], p1[2] - p0[2])
                e2 = (p2[0] - p0[0], p2[1] - p0[1], p2[2] - p0[2])
                # LGMM v1 uses CCW outward winding: (e1 x e2) . n > 0
                ccw_n = (
                    e1[1] * e2[2] - e1[2] * e2[1],
                    e1[2] * e2[0] - e1[0] * e2[2],
                    e1[0] * e2[1] - e1[1] * e2[0],
                )
                self.assertGreater(ccw_n[0] * n[0] + ccw_n[1] * n[1] + ccw_n[2] * n[2], 0.0, f"Poly {p_i} bad CCW winding")
                expected_d = -(n[0] * p0[0] + n[1] * p0[1] + n[2] * p0[2])
                self.assertAlmostEqual(plane_d, expected_d, places=4)
            p_total += pc
            v_total += vc
        self.assertEqual((p_total, v_total), (n_pgons, n_verts))

        # Verify packed vertex normals are unit-length (scaled by 256 in 10-bit signed fields)
        def s10(x: int) -> float:
            x &= 0x3FF
            return (x - 1024 if x >= 512 else x) / 256.0

        for i in range(n_verts):
            u, v, pk = struct.unpack_from("<2fI", b, off_uv_vn + i * 12)
            self.assertTrue(math.isfinite(u) and math.isfinite(v))
            nx, ny, nz = s10(pk >> 22), s10(pk >> 12), s10(pk >> 2)
            mag = math.sqrt(nx * nx + ny * ny + nz * nz)
            self.assertTrue(0.9 < mag < 1.1, f"Vertex {i} bad packed normal mag={mag}")


if __name__ == "__main__":
    unittest.main()
