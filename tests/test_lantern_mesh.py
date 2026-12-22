"""Unit tests verifying the generated LGMD v4 lantern mesh and procedural textures."""

from __future__ import annotations

import math
import struct
import sys
import unittest
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT / "scripts") not in sys.path:
    sys.path.insert(0, str(REPO_ROOT / "scripts"))
from patch_closed_fist import patch_bjachand_bytes
OBJ_DIR = REPO_ROOT / "src" / "obj"
MESH_DIR = REPO_ROOT / "src" / "mesh"
MODEL_PATH = OBJ_DIR / "aelant.bin"
HELD_MODEL_PATH = OBJ_DIR / "aelanth.bin"
ARM_CAL_PATH = MESH_DIR / "armbh.cal"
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
        self._verify_lgmd_v4(MODEL_PATH, max_radius=1.15)
        held_min, held_max = self._verify_lgmd_v4(HELD_MODEL_PATH, max_radius=1.5)
        # Grip-anchored held mesh seats the top strap pad flush on Garrett's fingers
        self.assertTrue(0.0 <= held_max[2] <= 0.05)
        self.assertLess(held_min[2], -1.1)

    def test_arm_cal_skeleton(self) -> None:
        self.assertTrue(ARM_CAL_PATH.is_file(), f"Missing {ARM_CAL_PATH}")
        cal = ARM_CAL_PATH.read_bytes()
        self.assertEqual(len(cal), 586)
        ver, nt, nl = struct.unpack_from("<III", cal, 0)
        self.assertEqual((ver, nt, nl), (1, 1, 1))
        joint, parent, fcnt = struct.unpack_from("<IiI", cal, 12)
        self.assertEqual((joint, parent, fcnt), (0, -1, 1))
        shoulder = struct.unpack_from("<3f", cal, 12 + 12 + 64)
        self.assertTrue(all(math.isfinite(c) for c in shoulder))
        self.assertAlmostEqual(shoulder[0], 0.276, places=3)
        self.assertAlmostEqual(shoulder[1], -0.583, places=3)
        self.assertTrue(1.8 < shoulder[2] < 2.2)
        nseg = struct.unpack_from("<I", cal, 280 + 8)[0]
        self.assertEqual(nseg, 3)
        seg_dirs = [struct.unpack_from("<3f", cal, 280 + 46 + i * 12) for i in range(nseg)]
        seg_lens = struct.unpack_from(f"<{nseg}f", cal, 280 + 238)
        for dv in seg_dirs:
            mag = math.sqrt(dv[0] * dv[0] + dv[1] * dv[1] + dv[2] * dv[2])
            self.assertAlmostEqual(mag, 1.0, places=4)
        for ln in seg_lens:
            self.assertTrue(math.isfinite(ln) and ln > 0.0)
        self.assertAlmostEqual(seg_lens[0], 0.9575, places=4)
        self.assertTrue(0.15 < seg_lens[2] < 0.30)
        cal_scale = struct.unpack_from("<f", cal, 582)[0]
        self.assertAlmostEqual(cal_scale, 1.0, places=5)

    def test_patch_closed_fist_pmnm(self) -> None:
        # Synthetic minimal PMNM container with 2 x 56-byte material entries
        omats = 0x3C
        mat_sz = 56
        ojoints = omats + 2 * mat_sz
        hdr = struct.pack(
            "<4s14I",
            b"PMNM",
            0,
            2,   # nmats
            5,   # njoints
            0,   # nverts
            48,  # nidx
            0,
            0,
            omats,
            ojoints,
            ojoints,
            ojoints,
            ojoints,
            ojoints,
            ojoints,
        )
        mat0 = b"ND-playerarm.psd".ljust(32, b"\x00") + struct.pack("<6I", 0, 0, 0, 1, 0, 30)
        mat1 = b"ND-blackjack.psd".ljust(32, b"\x00") + struct.pack("<6I", 0, 0, 0, 1, 30, 18)
        synthetic = b"PREFIX" + hdr + mat0 + mat1

        patched, zeroed = patch_bjachand_bytes(synthetic)
        self.assertEqual(len(patched), len(synthetic))
        self.assertEqual(zeroed, 18)
        pidx = patched.find(b"PMNM")
        arm_cnt = struct.unpack_from("<I", patched, pidx + omats + 52)[0]
        bj_cnt = struct.unpack_from("<I", patched, pidx + omats + mat_sz + 52)[0]
        self.assertEqual(arm_cnt, 30)
        self.assertEqual(bj_cnt, 0)

        with self.assertRaises(ValueError):
            patch_bjachand_bytes(b"NO_HD_CHUNK")

        mat1_other = b"ND-plsword.psd".ljust(32, b"\x00") + struct.pack("<6I", 0, 0, 0, 1, 30, 18)
        with self.assertRaises(ValueError):
            patch_bjachand_bytes(b"PREFIX" + hdr + mat0 + mat1_other)


if __name__ == "__main__":
    unittest.main()
