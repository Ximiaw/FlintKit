"""成品资产校验。使用仓库原创的实际动画与贴图作为基线。"""
from copy import deepcopy
from io import BytesIO
import json
from pathlib import Path
from struct import pack
from tempfile import TemporaryDirectory
from unittest import TestCase
import xml.etree.ElementTree as ET
from zipfile import ZipFile

from tools import flint, flint_assets as assets

PROJECT = Path("examples/automation")
ANIM = "anim/fk_steam_mill.zip"
IMAGE = "images/fk_steam.tex"
ATLAS = "images/fk_steam.xml"


class AssetChecks(TestCase):
    @classmethod
    def setUpClass(cls):
        _, cls.base = flint.collect(PROJECT, "automation")
        cls.spec = assets.manifest(PROJECT)

    def setUp(self):
        self.rules = deepcopy(self.spec)
        self.bundle = self.base.copy()

    def invalid(self, message):
        with self.assertRaisesRegex(ValueError, message):
            assets.check(self.bundle, self.rules)

    def change_archive(self, transform):
        with ZipFile(BytesIO(self.base[ANIM])) as z:
            parts = {key: z.read(key) for key in z.namelist()}
        transform(parts)
        out = BytesIO()
        with ZipFile(out, "w") as z:
            for name, data in parts.items():
                z.writestr(name, data)
        self.bundle[ANIM] = out.getvalue()

    def test_seven_machines(self):
        self.assertEqual(len(self.rules["animations"]), 7)
        self.assertNotIn(assets.MANIFEST, self.bundle)
        assets.check(self.bundle, self.rules)

    def test_deleted_texture_without_manifest(self):
        self.rules = {}
        del self.bundle[IMAGE]
        self.invalid(IMAGE)

    def test_missing_dynamic_zip(self):
        del self.bundle[ANIM]
        self.invalid(ANIM)

    def test_invalid_texture(self):
        for bad in (b"", b"KTEX", self.base[IMAGE][:10], self.base[IMAGE][:-1]):
            self.bundle[IMAGE] = bad
            self.invalid(IMAGE)

    def test_missing_icon(self):
        self.rules["atlases"][ATLAS].append("missing.tex")
        self.invalid("missing.tex")

    def test_invalid_atlas(self):
        for bad in (b"<Atlas>", b"<Atlas/>", self.base[ATLAS].replace(b"u1=", b"u3="),
                    self.base[ATLAS].replace(b"boiler.tex", b"mill.tex")):
            self.bundle[ATLAS] = bad
            self.invalid(ATLAS)

    def test_uv_must_be_ordered_and_normalized_even_without_manifest(self):
        self.rules = {}
        for axis in ("u", "v"):
            for low, high in ((-1, .25), (.25, .25), (.5, .25), (0, 1.1), (0, "inf"), ("nan", 1), ("bad", 1)):
                with self.subTest(axis=axis, low=low, high=high):
                    root = ET.fromstring(self.base[ATLAS])
                    root.find("Elements/Element").attrib.update({axis + "1": str(low), axis + "2": str(high)})
                    self.bundle[ATLAS] = ET.tostring(root)
                    self.invalid("fk_steam_boiler.tex")

    def test_vigil_manifest_enforces_distinct_icon_and_cover_sizes_and_swap(self):
        project = Path("examples/vigil")
        _, self.bundle = flint.collect(project, "vigil")
        self.rules = assets.manifest(project)
        assets.check(self.bundle, self.rules)
        icons = self.rules["atlases"]["images/fkv.xml"]
        self.assertEqual(len(icons["icons"]), 14)
        self.assertEqual(icons["size"], [64, 64])
        self.assertEqual(self.rules["atlases"]["modicon.xml"]["size"], [128, 128])
        staff = self.rules["animations"]["anim/fkv_staff.zip"]
        self.assertEqual(staff["symbols"], {"swap_object": [0, 32]})
        staff["symbols"]["swap_object"] = [0, 33]
        self.invalid("swap_object 未覆盖第 32 帧")
        staff["symbols"] = {"absent": [0, 1]}
        self.invalid("缺少符号 absent")
        staff["symbols"] = {"swap_object": [2, 32]}
        root = ET.fromstring(self.bundle["images/fkv.xml"])
        root.find("Elements/Element").set("u2", "0.5")
        self.bundle["images/fkv.xml"] = ET.tostring(root)
        self.invalid("fkv_tower.tex 切片尺寸为 128×64")
        icons["icons"].remove("fkv_tower.tex")
        assets.check(self.bundle, self.rules)

    def test_split_build_symbol_requires_contiguous_visible_frames(self):
        self.rules["animations"][ANIM] = {"build": "fk_steam_mill", "symbols": {"case": [0, 4]}}
        # 保留真实的 build 贴图、顶点与名称表，拆为两个符号帧，第二帧可模拟中间空洞。
        def split(parts, start, duration, length):
            del parts["anim.bin"]
            data = parts["build.bin"]
            old = pack("<4I", assets.bank_id("case"), 1, 0, 1)
            index = data.index(old)
            frame = data[index+8:index+40]
            second = pack("<2I", start, duration) + frame[8:28] + pack("<I", length)
            parts["build.bin"] = (data[:12] + pack("<I", 3) + data[16:index+4] + pack("<I", 2)
                                  + pack("<2I", 0, 2) + frame[8:] + second + data[index+40:])
        self.change_archive(lambda parts: split(parts, 2, 2, 6))
        assets.check(self.bundle, self.rules)
        for start, duration, length, message in ((3, 2, 6, "未覆盖第 2 帧"), (2, 1, 6, "未覆盖第 3 帧"),
                                                  (2, 2, 0, "未覆盖第 2 帧"), (2, 2, 13, "顶点范围越界"),
                                                  (2, 0, 6, "帧时长无效")):
            self.change_archive(lambda parts: split(parts, start, duration, length))
            self.invalid(message)

    def test_missing_required_files(self):
        self.rules["files"] = ["modinfo.lua", "scripts/missing.lua"]
        self.invalid("scripts/missing.lua")

    def test_bad_zip(self):
        self.bundle[ANIM] = b"bad"
        self.invalid(ANIM)

    def test_split_archive_allowed_without_explicit_pair(self):
        self.change_archive(lambda files: files.pop("anim.bin"))
        assets.check(self.bundle)
        self.invalid("anim.bin")

    def test_clip_name_is_not_a_substring(self):
        for key, value in (("bank", "fk_steam"), ("build", "fk_steam"), ("clips", ["wor"])):
            self.rules = deepcopy(self.spec)
            self.rules["animations"][ANIM][key] = value
            self.invalid(ANIM)

    def test_missing_linked_texture(self):
        self.change_archive(lambda files: files.pop("atlas-0.tex"))
        self.invalid("atlas-0.tex")

    def test_corrupt_animation(self):
        for name in ("anim.bin", "build.bin", "atlas-0.tex"):
            self.change_archive(lambda files: files.update({name: files[name][:12]}))
            self.invalid(ANIM)

    def test_mismatch_after_valid_headers(self):
        for name, cut in (("anim.bin", 8), ("build.bin", 12)):
            def corrupt(parts):
                original = parts[name]
                parts[name] = original[:cut] + bytes(4) + original[cut + 4:]
            self.change_archive(corrupt)
            self.invalid("不一致")

    def test_only_explicit_archives_require_known_versions(self):
        def newer(parts):
            parts["anim.bin"] = b"ANIM" + bytes([9, 0, 0, 0]) + parts["anim.bin"][8:]
        self.change_archive(newer)
        assets.check(self.bundle)
        self.invalid("ANIM v4")

    def test_bad_manifest(self):
        Path("dist").mkdir(exist_ok=True)
        with TemporaryDirectory(dir="dist") as tmp:
            folder = Path(tmp)
            self.assertEqual(assets.manifest(folder), {})
            for record in ('{', '[]', '{"files":[],"files":[]}', '{"files":[4]}', '{"typo":true}',
                           '{"animations":{"anim/x.zip":{}}}', '{"atlases":{"a.xml":["x","x"]}}'):
                (folder / assets.MANIFEST).write_text(record)
                with self.assertRaisesRegex(ValueError, assets.MANIFEST):
                    assets.manifest(folder)

    def test_bad_size_and_symbol_constraints(self):
        Path("dist").mkdir(exist_ok=True)
        with TemporaryDirectory(dir="dist") as tmp:
            folder = Path(tmp)
            invalid = [{"atlases": {ATLAS: {"icons": ["a.tex"], "size": size}}}
                       for size in (True, [0, 32], [True, 8], [64], ["64", 8])]
            invalid.extend({"animations": {ANIM: {"build": "mill", "symbols": symbols}}}
                           for symbols in ([], {}, {"": [0, 1]}, {"a": [2, 2]}, {"a": [-1, 1]}, {"a": [0, 1.1]},
                                           {"a": [True, 2]}, {"a": [0, 2**32+1]}, {"a": [0, 1], "A": [1, 3]}))
            for record in invalid:
                (folder / assets.MANIFEST).write_text(json.dumps(record))
                with self.assertRaisesRegex(ValueError, assets.MANIFEST):
                    assets.manifest(folder)
