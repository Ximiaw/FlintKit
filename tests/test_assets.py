"""成品资产校验。使用仓库原创的实际动画与贴图作为基线。"""
from copy import deepcopy
from io import BytesIO
from pathlib import Path
from tempfile import TemporaryDirectory
from unittest import TestCase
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
