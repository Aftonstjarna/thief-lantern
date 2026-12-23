"""Unit tests verifying the generated LGMD v4 lantern mesh and procedural textures."""

from __future__ import annotations

import math
import shutil
import struct
import subprocess
import sys
import tempfile
import unittest
import zipfile
from pathlib import Path

REPO_ROOT = Path(__file__).resolve().parent.parent
if str(REPO_ROOT / "scripts") not in sys.path:
    sys.path.insert(0, str(REPO_ROOT / "scripts"))
from build_lantern_mesh import build_arm_cal
from patch_closed_fist import (
    DIRS_ORIG,
    FIST_MARKER_NUT,
    G_BLK,
    G_IDLE,
    RAISE_Z,
    SEG_LENS,
    SH_ORIG,
    _add,
    _mat_mul_v,
    _norm,
    _q_to_mat,
    _qconj,
    _scale,
    _sub,
    build_arm_cal as fist_build_arm_cal,
    patch_bjachand_bytes,
)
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
        self.assertLess(held_min[2], -0.95)

    def test_arm_cal_skeleton(self) -> None:
        self.assertFalse(ARM_CAL_PATH.exists(), "Standalone src/mesh/armbh.cal must not be bundled in ae_lantern.kpf")
        cal = build_arm_cal()
        self.assertEqual(len(cal), 586)
        ver, nt, nl = struct.unpack_from("<III", cal, 0)
        self.assertEqual((ver, nt, nl), (1, 1, 1))
        joint, parent, fcnt = struct.unpack_from("<IiI", cal, 12)
        self.assertEqual((joint, parent, fcnt), (0, -1, 1))
        shoulder = struct.unpack_from("<3f", cal, 12 + 12 + 64)
        self.assertTrue(all(math.isfinite(c) for c in shoulder))
        self.assertAlmostEqual(shoulder[0], 0.2763, places=3)
        self.assertAlmostEqual(shoulder[1], -0.5833, places=3)
        self.assertTrue(2.2 < shoulder[2] < 2.5)
        nseg = struct.unpack_from("<I", cal, 280 + 8)[0]
        self.assertEqual(nseg, 3)
        seg_dirs = [struct.unpack_from("<3f", cal, 280 + 46 + i * 12) for i in range(nseg)]
        seg_lens = struct.unpack_from(f"<{nseg}f", cal, 280 + 238)
        for dv in seg_dirs:
            mag = math.sqrt(dv[0] * dv[0] + dv[1] * dv[1] + dv[2] * dv[2])
            self.assertAlmostEqual(mag, 1.0, places=4)
        expected_dirs = (
            (0.714574, -0.699253, 0.020710),
            (0.824146, -0.359462, 0.437688),
            (0.286169, -0.292058, -0.912584),
        )
        for got, exp in zip(seg_dirs, expected_dirs):
            for gc, ec in zip(got, exp):
                self.assertAlmostEqual(gc, ec, places=4)
        for ln in seg_lens:
            self.assertTrue(math.isfinite(ln) and ln > 0.0)
        self.assertAlmostEqual(seg_lens[0], 0.9575, places=4)
        self.assertTrue(0.15 < seg_lens[2] < 0.30)
        cal_scale = struct.unpack_from("<f", cal, 582)[0]
        self.assertAlmostEqual(cal_scale, 1.0, places=5)
        self.assertEqual(fist_build_arm_cal(), cal)

    def test_patch_closed_fist_pmnm(self) -> None:
        # Keep hand joint 3 aligned neutrally with forearm joint 2 (zero wrist twist)
        self.assertEqual(G_BLK[3], G_BLK[2])
        self.assertIn("g_AELanternFistInstalled", FIST_MARKER_NUT)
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

        # Synthetic 2-vertex PMNM mesh verifying exact ph212203 -> GBMID + RAISE_Z repose
        orig_joints = [
            (0.0, 0.0, 0.0),
            (0.276, -0.583, 1.471),
            (0.027, -1.489, 1.286),
            (0.363, -2.383, 1.213),
            (-0.442, -4.967, 3.079),
        ]
        orig_verts = [
            ((0.400, -2.413, 1.427), (0.10, 0.20), _norm((0.23, 0.47, 0.88)), (3, 0, 0, 0), (255, 0, 0, 0)),
            ((0.233, -2.441, 1.367), (0.30, 0.40), _norm((0.16, -0.85, 0.50)), (3, 2, 0, 0), (143, 112, 0, 0)),
        ]
        overts = ojoints + 5 * 12
        oidx = overts + len(orig_verts) * 40
        hdr2 = struct.pack(
            "<4s14I",
            b"PMNM",
            0,
            2,
            5,
            len(orig_verts),
            6,
            0,
            0,
            omats,
            ojoints,
            overts,
            oidx,
            oidx,
            oidx,
            oidx + 12,
        )
        jbuf = b"".join(struct.pack("<3f", *j) for j in orig_joints)
        vbuf = b"".join(
            struct.pack("<3f2f3f4B4B", *pos, *uv, *nrm, *bi, *bw)
            for pos, uv, nrm, bi, bw in orig_verts
        )
        ibuf = struct.pack("<6H", 0, 1, 0, 0, 1, 0)
        patched2, zeroed2 = patch_bjachand_bytes(b"PRE" + hdr2 + mat0 + mat1 + jbuf + vbuf + ibuf)
        self.assertEqual(zeroed2, 18)

        p2 = patched2.find(b"PMNM")
        new_joints = [struct.unpack_from("<3f", patched2, p2 + ojoints + k * 12) for k in range(5)]
        r_idle = [_q_to_mat(_qconj(g)) for g in G_IDLE]
        r_blk = [_q_to_mat(_qconj(g)) for g in G_BLK]
        dirs_orig = [_norm(d) for d in DIRS_ORIG]
        jp_blk = [(0.0, 0.0, 0.0), SH_ORIG]
        jp_idle = [(0.0, 0.0, 0.0), (new_joints[1][0], new_joints[1][1], new_joints[1][2])]
        for k in range(3):
            jp_blk.append(_add(jp_blk[-1], _mat_mul_v(r_blk[k + 1], _scale(dirs_orig[k], SEG_LENS[k]))))
            d_new = _norm(_sub(new_joints[k + 2], new_joints[k + 1]))
            jp_idle.append(_add(jp_idle[-1], _mat_mul_v(r_idle[k + 1], _scale(d_new, SEG_LENS[k]))))

        for vid, (v_o, _, n_o, bi, bw) in enumerate(orig_verts):
            vo = p2 + overts + vid * 40
            v_n = struct.unpack_from("<3f", patched2, vo)
            n_n = struct.unpack_from("<3f", patched2, vo + 20)
            tot = sum(bw)
            tgt_p = [0.0, 0.0, 0.0]
            tgt_n = [0.0, 0.0, 0.0]
            got_p = [0.0, 0.0, 0.0]
            got_n = [0.0, 0.0, 0.0]
            for b_i, w in zip(bi, bw):
                if w == 0:
                    continue
                wf = w / tot
                tp = _add(_add(jp_blk[b_i], (0.0, 0.0, RAISE_Z)), _mat_mul_v(r_blk[b_i], _sub(v_o, orig_joints[b_i])))
                tn = _mat_mul_v(r_blk[b_i], n_o)
                gp = _add(jp_idle[b_i], _mat_mul_v(r_idle[b_i], _sub(v_n, new_joints[b_i])))
                gn = _mat_mul_v(r_idle[b_i], n_n)
                for r in range(3):
                    tgt_p[r] += wf * tp[r]
                    tgt_n[r] += wf * tn[r]
                    got_p[r] += wf * gp[r]
                    got_n[r] += wf * gn[r]
            pos_err = math.sqrt(sum((a - b) ** 2 for a, b in zip(got_p, tgt_p)))
            gn_u = _norm((got_n[0], got_n[1], got_n[2]))
            tn_u = _norm((tgt_n[0], tgt_n[1], tgt_n[2]))
            nrm_err = math.sqrt(sum((a - b) ** 2 for a, b in zip(gn_u, tn_u)))
            self.assertLess(pos_err, 1e-4)
            self.assertLess(nrm_err, 1e-4)

    def test_patch_closed_fist_runs_standalone(self) -> None:
        omats = 0x3C
        ojoints = omats + 2 * 56
        hdr = struct.pack(
            "<4s14I",
            b"PMNM", 0, 2, 5, 0, 48, 0, 0,
            omats, ojoints, ojoints, ojoints, ojoints, ojoints, ojoints,
        )
        mat0 = b"ND-playerarm.psd".ljust(32, b"\x00") + struct.pack("<6I", 0, 0, 0, 1, 0, 30)
        mat1 = b"ND-blackjack.psd".ljust(32, b"\x00") + struct.pack("<6I", 0, 0, 0, 1, 30, 18)
        synthetic = b"PREFIX" + hdr + mat0 + mat1

        with tempfile.TemporaryDirectory() as tmp:
            tmp_path = Path(tmp)
            standalone_py = tmp_path / "patch_closed_fist.py"
            shutil.copy2(REPO_ROOT / "scripts" / "patch_closed_fist.py", standalone_py)
            fake_kpf = tmp_path / "thiefee.kpf"
            with zipfile.ZipFile(fake_kpf, "w", compression=zipfile.ZIP_STORED) as zf:
                zf.writestr("mesh/bjachand.bin", synthetic)

            proc = subprocess.run(
                [sys.executable, str(standalone_py), "--thiefee", str(fake_kpf)],
                cwd=tmp_path,
                capture_output=True,
                text=True,
                check=False,
            )
            self.assertEqual(proc.returncode, 0, proc.stderr or proc.stdout)

            out_zip = tmp_path / "ae_lantern_fist.zip"
            self.assertTrue(out_zip.is_file(), "Standalone script should write ae_lantern_fist.zip in cwd")
            with zipfile.ZipFile(out_zip, "r") as ozf:
                self.assertEqual(ozf.namelist(), ["mods/ae_lantern_fist.kpf"])
                inner_bytes = ozf.read("mods/ae_lantern_fist.kpf")
            import io
            with zipfile.ZipFile(io.BytesIO(inner_bytes), "r") as ikpf:
                self.assertEqual(
                    sorted(ikpf.namelist()),
                    ["mesh/armbh.bin", "mesh/armbh.cal", "modinfo.json", "sq_scripts/ae_lantern_fist.nut"],
                )
                self.assertEqual(ikpf.read("mesh/armbh.cal"), build_arm_cal())

    def test_mode_and_drop_config_contracts(self) -> None:
        import re

        dml = (REPO_ROOT / "src" / "gamesys.dml").read_text(encoding="utf-8")
        self.assertIn('#script "Squirrel"', dml)
        self.assertIn('CreateArch "physical" "AE_LanternItem"', dml)
        self.assertIn('"CollisionType"', dml)
        self.assertIn('"PickDist"', dml)
        self.assertIn('"PickBias"', dml)
        self.assertIn('"PhysType"', dml)
        self.assertIn('"PhysDims"', dml)
        self.assertIn('"Sphere"', dml)
        self.assertIn('"Radius 1"', dml)
        self.assertIn('"PhysAttr"', dml)
        self.assertNotIn('+ObjProp "NoDrop" = TRUE', dml)
        self.assertNotIn("InvLimbModel", dml)

        mcm = (REPO_ROOT / "src" / "mcm.lua").read_text(encoding="utf-8")
        for token in (
            "ae_lantern_mode",
            "Auto on Select",
            "Use Item to Toggle",
            "ae_lantern_droppable",
            "Allow Dropping Lantern",
        ):
            self.assertIn(token, mcm)

        nut = (REPO_ROOT / "src" / "sq_scripts" / "ae_lantern.nut").read_text(encoding="utf-8")
        for token in (
            "ae_lantern_mode",
            "ae_lantern_droppable",
            "ae_lantern_use",
            "AE_LanternManualLit",
            "AE_LanternBeltLit",
            "AE_LanternWorldLit",
            "AEL_ApplyFrobAndCollisionProps",
            "AEL_UpdateBeltLight",
            "AEL_OnLanternDropped",
            "AEL_OnLanternPickedUp",
            "AEL_UpdateWorldLantern",
            "AEL_DouseWorldLantern",
            "OnWaterStimStimulus",
            "kContainRemove",
            "waterSubbedItem",
            "AE_LanternArmHost",
            "AEL_EnsureArmHost",
            "Weapon.Equip(host, 1)",
            "AEL_SetMeshExtraLight",
            "Amount (-1..1)",
            "Additive?",
            "walkLastPos",
            "walkPhase",
        ):
            self.assertIn(token, nut)

        self.assertNotIn("Physics.DeregisterModel", nut)
        self.assertNotIn("AEL_ApplyWorldPhysics", nut)
        self.assertNotIn("Weapon.Equip(g_AELantern.carried", nut)
        self.assertNotIn('Property.Set(o, "SelfLit", "", 120)', nut)
        self.assertNotIn("wantSelfLit", nut)

        held_match = re.search(r"function AEL_UpdateHeldAndLight\(player, now, height\)\s*\{(.*?)\n\}", nut, re.S)
        self.assertIsNotNone(held_match)
        self.assertNotIn('Property.Get(player, "PhysState", "Velocity")', held_match.group(1))
        self.assertNotIn("sin(tSec * 1.45)", held_match.group(1))

        rel_match = re.search(r"function AEL_ReleasePlyrArm\(player, handoffWeapon = 0\)\s*\{(.*?)\n\}", nut, re.S)
        self.assertIsNotNone(rel_match)
        self.assertNotIn("|| ourArm > 0", rel_match.group(1))

        prep_match = re.search(r"function AEL_PrepareGear\(item\)\s*\{(.*?)\n\}", nut, re.S)
        self.assertIsNotNone(prep_match)
        self.assertIn("AEL_ApplyFrobAndCollisionProps", prep_match.group(1))

        cont_match = re.search(r"function OnContainer\(\)\s*\{(.*?)\n\t\}", nut, re.S)
        self.assertIsNotNone(cont_match)
        self.assertIn("g_AELantern.pendingDrop = item;", cont_match.group(1))
        self.assertIn("g_AELantern.pendingPickup = item;", cont_match.group(1))
        self.assertNotIn("AEL_OnLanternDropped", cont_match.group(1))
        self.assertNotIn("AEL_OnLanternPickedUp", cont_match.group(1))

        models_match = re.search(r"g_AEL_Models\s*<-\s*\[(.*?)\];", nut, re.S)
        self.assertIsNotNone(models_match)
        body = models_match.group(1)
        rows = []
        depth = 0
        start = None
        for idx, ch in enumerate(body):
            if ch == "[":
                if depth == 0:
                    start = idx + 1
                depth += 1
            elif ch == "]":
                depth -= 1
                if depth == 0 and start is not None:
                    rows.append(body[start:idx])
                    start = None
        self.assertEqual(len(rows), 4)
        for row in rows:
            parts = []
            cur = []
            pdepth = 0
            for ch in row:
                if ch == "(":
                    pdepth += 1
                elif ch == ")":
                    pdepth -= 1
                if ch == "," and pdepth == 0:
                    parts.append("".join(cur).strip())
                    cur = []
                else:
                    cur.append(ch)
            parts.append("".join(cur).strip())
            self.assertEqual(len(parts), 9, f"Expected 9 elements in model row: {row}")


if __name__ == "__main__":
    unittest.main()
