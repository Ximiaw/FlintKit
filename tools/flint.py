#!/usr/bin/env python3
"""FlintKit 本地工具。只读取项目的分发文件，绝不执行待打包的模组代码。"""
import argparse
import os
from pathlib import Path
import re
import subprocess
import tempfile
from zipfile import ZipFile, ZipInfo, ZIP_DEFLATED

if __package__:
    from . import flint_assets, flint_logs
else:
    import flint_assets
    import flint_logs

ROOT = Path(__file__).resolve().parents[1]
DEMOS = {
    "workshop": "mdst_workshop", "training": "fk_training", "expedition": "fk_expedition",
    "relics": "fk_relics", "archive": "fk_archive_trial", "beacon": "fk_beacon",
    "automation": "fk_automation", "vigil": "fk_vigil",
}
ROOT_FILES = ("modmain.lua", "modinfo.lua", "modworldgenmain.lua", "modicon.tex", "modicon.xml",
              "mod.manifest", "README.md", "LICENSE")
CONTENT = ("scripts", "anim", "images", "sound", "bigportraits", "fonts", "minimap",
           "languages", "shaders", "levels", "exported", "maps")
EXTENSIONS = {".lua", ".tex", ".xml", ".zip", ".fsb", ".fev", ".bank", ".po", ".ksh", ".json"}


def identifier(path):
    if path.name == "mdst":
        raise ValueError("mdst 是保留的目录名")
    if not re.fullmatch("[a-z][a-z0-9_]*", path.name):
        raise ValueError("目录名须以小写字母开头，只含小写字母、数字和下划线")
    return path.name


def new(project):
    slug = identifier(project)
    if project.exists() or project.is_symlink():
        raise ValueError(f"项目已存在 {project}")
    project.mkdir(parents=True, exist_ok=False)
    module = project / "scripts" / slug
    module.mkdir(parents=True)
    (project / "modinfo.lua").write_text(f'''name = "{slug}"
description = "用两根树枝和一份草制作绳索。"
author = "{slug}"
version = "0.1.0"
api_version = 10
dst_compatible = true
all_clients_require_mod = true
client_only_mod = false
configuration_options = {{
    {{
        name = "api_style", label = "API 写法", default = "table",
        options = {{ {{ description = "配置表", data = "table" }}, {{ description = "链式", data = "chain" }} }},
    }},
}}
''', encoding="utf-8")
    (project / "modmain.lua").write_text(f'''local app = require("{slug}_kit").new(env)
require("{slug}.recipes")(app, GetModConfigData("api_style") == "chain")
require("{slug}_kit.audit").check(app)
app:finish()
''', encoding="utf-8")
    (module / "recipes.lua").write_text(f'''---@param app FlintKit_{slug}_kit_App
return function(app, chain)
    local name, config = "{slug}_rope", {{ product = "rope" }}
    local desc = "把细枝和草编成绳子。"
    if chain then
        app:recipes():new():set_name(name):add_ingredient("twigs", 2):add_ingredient("cutgrass", 1)
            :set_description(desc):set_config(config):add_filter("REFINE"):finish()
    else
        app:add("recipes", {{
            name = name, config = config, description = desc, filters = {{ "REFINE" }},
            ingredients = {{ {{ type = "twigs", amount = 2 }}, {{ type = "cutgrass", amount = 1 }} }},
        }})
    end
end
''', encoding="utf-8")
    print(f"已创建 {project}，打包时注入 {slug}_kit")


def files(path, base):
    if path.is_symlink():
        raise ValueError(f"禁止将符号链接打入成品 {path}")
    if path.is_dir():
        for child in sorted(path.iterdir()):
            if not child.name.startswith("."):
                yield from files(child, base)
    elif path.is_file() and (path.suffix in EXTENSIONS or path.name in ROOT_FILES):
        if "\\" in path.name or ":" in path.name:
            raise ValueError(f"不兼容的文件名 {path}")
        yield path.relative_to(base).as_posix(), path.read_bytes()
    else:
        raise ValueError(f"不支持的分发文件 {path}")


def private_copy(data, prefix):
    # 只重定位本仓库中统一格式的 require，绝不替换作者脚本、存档键或网络字段。
    return re.sub(rb'\brequire\("mdst(?=[."])', b'require("' + prefix.encode(), data)


def collect(project, demo=None):
    if project.is_symlink() or not project.is_dir():
        raise ValueError(f"需要模组源码目录 {project}")
    slug = DEMOS[demo] if demo else identifier(project)
    prefix = slug + "_kit"
    bundle, seen = {}, set()

    def put(name, data, internal=False):
        key = name.casefold()
        if key in seen:
            raise ValueError(f"包内路径冲突 {name}")
        seen.add(key)
        if internal and name.endswith(".lua"):
            data = private_copy(data, prefix)
        bundle[name] = data

    for name in ROOT_FILES + CONTENT:
        entry = project / name
        if not entry.exists() and not entry.is_symlink():
            continue
        if name in ROOT_FILES and not entry.is_file():
            raise ValueError(f"需要文件 {entry}")
        for path, data in files(entry, project):
            if path == "scripts/mdst.lua" or path.startswith("scripts/mdst/"):
                raise ValueError("请使用不含 mdst 副本的源码目录")
            put(path, data, demo is not None)
    for required in ("modinfo.lua", "modmain.lua"):
        if required not in bundle:
            raise ValueError(f"缺少 {required}")
    if demo == "archive":
        relics = ROOT / "examples/relics"
        for name in ("boss.lua", "boss"):
            for path, data in files(relics / "scripts/fk_relics" / name, relics):
                put(path, data, True)

    for name in ("mdst.lua", "mdst"):
        for path, data in files(ROOT / "scripts" / name, ROOT):
            put(path.replace("scripts/mdst", "scripts/" + prefix, 1), data, True)
    put("FlintKit-LICENSE" if "LICENSE" in bundle else "LICENSE", (ROOT / "LICENSE").read_bytes())
    return slug, bundle


def check(bundle, luac, rules=None):
    flint_assets.check(bundle, rules)
    for name, data in bundle.items():
        if not name.endswith(".lua"):
            continue
        if data.startswith(b"\x1b"):
            raise ValueError(f"需要 Lua 源文件 {name}")
        data.decode("utf-8")
        result = subprocess.run([luac, "-p", "-"], input=data, capture_output=True)
        if result.returncode:
            raise ValueError(f"{name} {result.stderr.decode(errors='replace').strip()}")


def write_zip(out, slug, bundle):
    out.mkdir(parents=True, exist_ok=True)
    target = out / (slug + ".zip")
    with tempfile.TemporaryDirectory(dir=out) as work:
        temp = Path(work) / target.name
        with ZipFile(temp, "w") as archive:
            for name, data in sorted(bundle.items()):
                info = ZipInfo(f"{slug}/{name}")
                info.create_system = 3
                info.external_attr = 0o100644 << 16
                archive.writestr(info, data, compress_type=ZIP_DEFLATED)
        os.replace(temp, target)
    print(f"{target}  {len(bundle)} 个文件")
    return target


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    commands = parser.add_subparsers(dest="command", required=True)
    for cmd, desc in (("new", "新建双 API 项目"), ("check", "检查语法、资源与文件结构"),
                      ("pack", "生成独立 ZIP"), ("release", "生成隔离命名的示例 ZIP")):
        sub = commands.add_parser(cmd, help=desc)
        if cmd != "release":
            sub.add_argument("project", type=Path, help="模组目录")
        if cmd != "new":
            sub.add_argument("--luac", default=os.environ.get("LUAC", "luac5.1"))
        if cmd in ("pack", "release"):
            sub.add_argument("--out", type=Path, default=Path("dist/release"))
    logs = commands.add_parser("logs", help="对照 DST 构建、模组加载和联机日志")
    logs.add_argument("paths", type=Path, nargs="+", help="依次指定一个或多个客户端和专服日志文件")
    logs.add_argument("--mod", help="要求每份日志均包含指定模组目录名的加载记录")
    logs.add_argument("--project", type=Path, help="用项目根目录的 flint.assets.json 对照资源名称")
    logs.add_argument("--json", action="store_true", help="输出不含原始日志的 JSON 摘要")
    args = parser.parse_args()
    try:
        if args.command == "logs":
            rules = None
            if args.project:
                if not (args.project / flint_assets.MANIFEST).is_file():
                    raise ValueError(f"项目缺少 {flint_assets.MANIFEST}")
                rules = flint_assets.manifest(args.project)
            return flint_logs.report(args.paths, args.mod, args.json, rules)
        if args.command == "new":
            new(args.project)
            return
        for demo in (DEMOS if args.command == "release" else [None]):
            project = ROOT / "examples" / demo if demo else args.project
            slug, bundle = collect(project, demo)
            check(bundle, args.luac, flint_assets.manifest(project))
            if args.command == "check":
                print(f"{slug} 的 {len(bundle)} 个文件通过结构、资源与语法检查")
            else:
                write_zip(args.out, slug, bundle)
    except (ValueError, OSError) as exc:
        parser.error(str(exc))


if __name__ == "__main__":
    raise SystemExit(main())
