"""在项目构建目录中验证脚手架、隔离包与拒绝路径。"""
from io import BytesIO
from pathlib import Path
from shutil import copyfile, copytree
from struct import unpack_from
import xml.etree.ElementTree as ET
import os
import re
import subprocess
import sys
import tempfile
from zipfile import ZipFile

LUA = os.environ.get("LUA", "lua5.1")
SUITES = {
    "fk_beacon": ["beacon"], "fk_expedition": ["worldgen", "expedition"],
    "fk_automation": ["automation"], "fk_vigil": ["vigil"],
    "fk_training": ["training"], "mdst_workshop": ["example"], "fk_relics": ["relics"],
    "fk_archive_trial": ["archive", "chain", "relic_boss"],
}


def cli(*args, error=None):
    call = subprocess.run([sys.executable, "-B", "tools/flint.py", *args], capture_output=True, text=True)
    if error is None:
        assert not call.returncode, call.stderr
    else:
        assert call.returncode and error in call.stderr, call.stderr


def lookup():
    def run(*args):
        return subprocess.run([LUA, "tools/api.lua", *args], capture_output=True, text=True)

    listing = run()
    listing.check_returncode()
    rows = [line.split("\t") for line in listing.stdout.splitlines()[1:]]
    assert len(rows) == len({row[0] for row in rows}) == 34
    for name, group, guide in rows:
        detail = run(name)
        detail.check_returncode()
        assert guide in detail.stdout and f"scripts/mdst/{name}.lua" in detail.stdout
        if group != "builtin":
            assert group in detail.stdout
    action = run("action").stdout.split()
    assert "invalid_hold_action" in action and "set_invalid_hold_action" in action
    result = run("--find", "invalid_HOLD_action")
    result.check_returncode()
    assert result.stdout.split() == ["action", "invalid_hold_action", "set_invalid_hold_action",
                                    "docs/interaction.md", "tests/interaction.lua"]
    assert run("--find", ".*").returncode != 0
    assert run("--find", "add_ingredient").stdout.startswith("recipes")
    for args in [("--find",), ("--find", " "), ("--find", "a", "b"), ("unknown",),
                 ("../scripts/mdst",), ("skill", "boss")]:
        error = run(*args)
        assert error.returncode and not error.stdout and "tools/api.lua" in error.stderr
    print("API lookup: 34 modules and invalid inputs OK")


def automation_art(package, slug):
    atlas = ET.fromstring(package.read(f"{slug}/images/fk_steam.xml"))
    assert package.read(f"{slug}/images/" + atlas.find("Texture").attrib["filename"]).startswith(b"KTEX")
    assert package.read(f"{slug}/modicon.tex").startswith(b"KTEX")
    icons = [item.attrib["name"] for item in atlas.find("Elements")]
    assert len(set(icons)) == len(icons) == 7
    for key in ("boiler", "reaper", "mill", "drill", "kiln", "lathe", "wind"):
        name = "fk_steam_" + key
        assert name + ".tex" in icons
        with ZipFile(BytesIO(package.read(f"{slug}/anim/{name}.zip"))) as anim:
            assert anim.read("build.bin").startswith(b"BILD") and anim.read("atlas-0.tex").startswith(b"KTEX")
            data = anim.read("anim.bin")
            assert data.startswith(b"ANIM") and name.encode() in data and b"idle" in data and b"work" in data


def vigil_art(package, slug):
    atlas = ET.fromstring(package.read(f"{slug}/images/fkv.xml"))
    tex = package.read(f"{slug}/images/" + atlas.find("Texture").attrib["filename"])
    assert tex.startswith(b"KTEX")
    width, height = unpack_from("<HH", tex, 8)
    icons = atlas.find("Elements")
    assert len({icon.get("name") for icon in icons}) == len(icons) == 14
    for icon in icons:
        for axis, size in (("u", width), ("v", height)):
            lo, hi = (float(icon.get(axis + i)) for i in ("1", "2"))
            assert 0 <= lo < hi <= 1 and (hi - lo) * size == 64, icon.attrib


def extract(archive, work, slug):
    with ZipFile(archive) as package:
        names = package.namelist()
        assert len(names) == len(set(names)) and all(name.startswith(slug + "/") for name in names)
        assert f"{slug}/scripts/{slug}_kit.lua" in names
        assert f"{slug}/LICENSE" in names
        assert all("/scripts/mdst." not in name and "/scripts/mdst/" not in name for name in names)
        assert all(not name.endswith(".env") for name in names)
        for path in names:
            if path.endswith(".lua"):
                assert not re.search(rb'require[(]"mdst[."]', package.read(path)), path
        if slug == "fk_automation":
            automation_art(package, slug)
        elif slug == "fk_vigil":
            # 空服自检和联机故障注入脚本只允许放在隔离副本中。
            for helper in ("probe.lua", "duolab.lua"):
                assert f"{slug}/scripts/fk_vigil/{helper}" not in names, helper
            vigil_art(package, slug)
        package.extractall(work)


def starter(work):
    for slug in ("alpha", "bravo"):
        src = work / "src" / slug
        cli("new", src)
        cli("new", src, error="已存在")
        (src / ".env").write_text("skip")
        cli("check", src)
        cli("pack", src, "--out", work)
        archive = work / (slug + ".zip")
        expected = archive.read_bytes()
        cli("pack", src, "--out", work)
        assert archive.read_bytes() == expected
        extract(archive, work, slug)
        (src / "scripts/invalid.lua").symlink_to(src.absolute() / "modmain.lua")
        cli("pack", src, "--out", work, error="符号链接")
        (src / "scripts/invalid.lua").unlink()
        (src / "modmain.lua").write_text("syntax ???")
        cli("pack", src, "--out", work, error="modmain.lua")
        assert archive.read_bytes() == expected
    cli("new", work / "Bad-Name", error="目录名")
    cli("new", work / "mdst", error="保留")
    subprocess.run([LUA, "tests/starter.lua", work], check=True)


def check_assets(work):
    # 实际经过 check 与 pack，确保失败不会替换上一个有效包。
    src = work / "steam"
    cli("new", src)
    example = Path("examples/automation")
    for name in ("images", "anim"):
        copytree(example / name, src / name)
    for name in ("modicon.tex", "modicon.xml", "flint.assets.json"):
        copyfile(example / name, src / name)
    cli("check", src)
    cli("pack", src, "--out", work)
    output = work / "steam.zip"
    expected = output.read_bytes()
    with ZipFile(output) as z:
        assert "steam/flint.assets.json" not in z.namelist()
    for path in ("anim/fk_steam_mill.zip", "images/fk_steam.tex", "modicon.xml"):
        before = (src / path).read_bytes()
        (src / path).unlink()
        cli("check", src, error=path)
        cli("pack", src, "--out", work, error=path)
        assert output.read_bytes() == expected
        (src / path).write_bytes(before)
    print("asset errors preserve the previous ZIP: OK")


def release(work):
    for slug, suites in SUITES.items():
        extract(Path("dist/release") / (slug + ".zip"), work, slug)
        for style in ("table", "chain"):
            env = dict(os.environ, MDST_EXAMPLE=str(work / slug), MDST_API_STYLE=style, MDST_KIT=slug + "_kit")
            subprocess.run([LUA, "tests/run.lua", *suites], env=env, check=True)
    print("eight isolated packages x two API styles: OK")


if __name__ == "__main__":
    lookup()
    with tempfile.TemporaryDirectory(dir="dist") as directory:
        starter(Path(directory))
        check_assets(Path(directory))
        release(Path(directory))
