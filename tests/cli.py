"""在项目构建目录中验证脚手架、隔离包与拒绝路径。"""
from pathlib import Path
import os
import re
import subprocess
import sys
import tempfile
from zipfile import ZipFile

LUA = os.environ.get("LUA", "lua5.1")
SUITES = {
    "fk_beacon": ["beacon"], "fk_expedition": ["worldgen", "expedition"],
    "fk_training": ["training"], "mdst_workshop": ["example"], "fk_relics": ["relics"],
    "fk_archive_trial": ["archive", "chain", "relic_boss"],
}


def cli(*args, error=None):
    call = subprocess.run([sys.executable, "-B", "tools/flint.py", *args], capture_output=True, text=True)
    if error is None:
        assert not call.returncode, call.stderr
    else:
        assert call.returncode and error in call.stderr, call.stderr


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


def release(work):
    for slug, suites in SUITES.items():
        extract(Path("dist/release") / (slug + ".zip"), work, slug)
        for style in ("table", "chain"):
            env = dict(os.environ, MDST_EXAMPLE=str(work / slug), MDST_API_STYLE=style, MDST_KIT=slug + "_kit")
            subprocess.run([LUA, "tests/run.lua", *suites], env=env, check=True)
    print("six isolated packages x two API styles: OK")


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(dir="dist") as directory:
        starter(Path(directory))
        release(Path(directory))
