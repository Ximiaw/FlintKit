"""检查成品中的 DST 资源。只读取内存中的文件，不运行 Lua 或解压到磁盘。"""
import json
import math
import struct
from io import BytesIO
from pathlib import PurePosixPath
import xml.etree.ElementTree as ET
from zipfile import BadZipFile, ZipFile
from zlib import error as ZlibError

MANIFEST = "flint.assets.json"


def require(condition, message):
    if not condition:
        raise ValueError(message)


def unique(pairs):
    result = {}
    for key, value in pairs:
        require(key not in result, f"重复键 {key}")
        result[key] = value
    return result


def names(value, key):
    require(isinstance(value, list) and all(isinstance(x, str) and x for x in value),
            f"{key} 应为非空字符串组成的数组")
    require(len(value) == len(set(value)), f"{key} 有重复项")
    return value


def manifest(project):
    path = project / MANIFEST
    require(not path.is_symlink(), f"{path} 不能是符号链接")
    if not path.exists():
        return {}
    try:
        rules = json.loads(path.read_bytes().decode("utf-8-sig"), object_pairs_hook=unique)
        require(isinstance(rules, dict), "需要 JSON 对象")
        unknown = set(rules) - {"files", "atlases", "animations"}
        require(not unknown, f"未知字段 {sorted(unknown)}")
        names(rules.get("files", []), "files")
        for group, ext in (("atlases", ".xml"), ("animations", ".zip")):
            entries = rules.get(group, {})
            require(isinstance(entries, dict), f"{group} 应为对象")
            for name, spec in entries.items():
                require(name.endswith(ext), f"{name} 应以 {ext} 结尾")
                if group == "atlases":
                    names(spec, name)
                else:
                    require(name.startswith("anim/"), f"{name} 应位于 anim/")
                    require(isinstance(spec, dict) and set(spec) == {"bank", "build", "clips"},
                            f"{name} 应包含 bank、build 和 clips")
                    for key in ("bank", "build"):
                        require(isinstance(spec[key], str) and spec[key], f"{name} 的 {key} 应为非空字符串")
                    require(names(spec["clips"], name), f"{name} 至少指定一个动作")
        return rules
    except ValueError as exc:
        raise ValueError(f"{path}: {exc}") from exc


def texture(data, total=None):
    if total is None:
        total = len(data)
    require(len(data) >= 8 and data[:4] == b"KTEX", "KTEX 文件头无效")
    count = (struct.unpack_from("<I", data, 4)[0] >> 13) & 31
    size = 8 + 10 * count
    require(count > 0 and size <= len(data), "KTEX 贴图层表无效")
    for width, height, _, length in struct.iter_unpack("<HHHI", data[8:size]):
        require(width and height and length, "KTEX 贴图层为空")
        size += length
    require(size <= total, "KTEX 像素数据截断")


def atlas(bundle, path, required):
    root = ET.fromstring(bundle[path])
    if root.tag != "Atlas" and required is None:
        return
    require(root.tag == "Atlas", "图集根节点应为 Atlas")
    textures = root.findall("Texture")
    require(textures, "图集没有 Texture")
    for node in textures:
        filename = node.get("filename", "")
        image = (PurePosixPath(path).parent / filename).as_posix()
        require(filename.endswith(".tex") and image in bundle, f"缺少图集贴图 {image}")
    icons = set()
    for entry in root.findall("Elements/Element"):
        name = entry.get("name")
        require(name and name not in icons, f"缺少或重复的图标名 {name}")
        icons.add(name)
        for coord in ("u1", "u2", "v1", "v2"):
            value = float(entry.get(coord, "nan"))
            require(math.isfinite(value), f"{name} 的 {coord} 无效")
    for name in required or []:
        require(name in icons, f"图集缺少图标 {name}")


class Reader:
    """仅用于清单中显式指定的 BILD v6 / ANIM v4 文件。"""
    def __init__(self, data):
        self.data = data
        self.offset = 0

    def take(self, size):
        start = self.offset
        self.offset += size
        require(self.offset <= len(self.data), "二进制记录截断")
        return self.data[start:self.offset]

    def skip(self, size):
        self.offset += size
        require(self.offset <= len(self.data), "二进制记录截断")

    def number(self):
        return int.from_bytes(self.take(4), "little")

    def string(self):
        return self.take(self.number()).decode("utf-8")


def bank_id(name):
    value = 0
    for char in name.lower().encode():
        value = (value * 65599 + char) & 0xffffffff
    return value


def verify_animation(parts, spec):
    require("build.bin" in parts and "anim.bin" in parts, "清单要求同包包含 build.bin 与 anim.bin")
    build = Reader(parts["build.bin"])
    require(build.take(4) == b"BILD" and build.number() == 6, "清单检查仅支持 BILD v6")
    symbols, frame_count = build.number(), build.number()
    actual = build.string()
    require(actual == spec["build"], f"build 为 {actual}，预期 {spec['build']}")
    for _ in range(build.number()):
        name = build.string()
        require(name.endswith(".tex") and name in parts, f"build 引用的贴图缺失 {name}")
    # v6 每个符号有两个 uint32 头字段，每个符号帧 32 字节。
    frames = 0
    for _ in range(symbols):
        build.skip(4)
        count = build.number()
        frames += count
        build.skip(count * 32)
    require(frames == frame_count, "build 符号帧数不一致")
    build.skip(build.number() * 24)  # 每个顶点 6 个浮点数


    anim = Reader(parts["anim.bin"])
    require(anim.take(4) == b"ANIM" and anim.number() == 4, "清单检查仅支持 ANIM v4")
    elements, frame_count, events = anim.number(), anim.number(), anim.number()
    found = set()
    target = bank_id(spec["bank"])
    for _ in range(anim.number()):
        clip = anim.string()
        anim.skip(1)
        bank = anim.number()
        anim.skip(4)
        frames = anim.number()
        frame_count -= frames
        if frames and bank == target:
            found.add(clip)
        for _ in range(frames):
            anim.skip(16)
            event_count = anim.number()
            events -= event_count
            anim.skip(event_count * 4)
            element_count = anim.number()
            elements -= element_count
            anim.skip(element_count * 40)
    require(frame_count == elements == events == 0, "anim 帧、元素或事件计数不一致")
    missing = sorted(set(spec["clips"]) - found)
    require(not missing, f"bank {spec['bank']} 缺少动作 {missing}")


def animation(data, spec):
    parts = {}
    with ZipFile(BytesIO(data)) as archive:
        for info in archive.infolist():
            name = info.filename
            require(name not in parts, f"重复文件 {name}")
            if name.endswith(".tex"):
                # 最大 31 级。贴图只需保留文件头，逐块读到末尾让 zipfile 校验 CRC。
                with archive.open(info) as stream:
                    texture(stream.read(8 + 31 * 10), info.file_size)
                    while stream.read(65536):
                        pass
                parts[name] = None
            elif name in ("anim.bin", "build.bin"):
                payload = archive.read(info)
                magic = b"ANIM" if name == "anim.bin" else b"BILD"
                require(len(payload) >= 8 and payload[:4] == magic, f"{name} 文件头无效")
                parts[name] = payload
    require("anim.bin" in parts or "build.bin" in parts, "缺少 anim.bin 或 build.bin")
    if spec is not None:
        verify_animation(parts, spec)


def check(bundle, rules=None):
    rules = rules or {}
    atlases, animations = rules.get("atlases", {}), rules.get("animations", {})
    for path in [*rules.get("files", []), *atlases, *animations]:
        require(path in bundle, f"{MANIFEST} 要求的文件缺失 {path}")
    for path, data in bundle.items():
        try:
            if path.endswith(".tex"):
                texture(data)
            elif path.endswith(".xml"):
                atlas(bundle, path, atlases.get(path))
            elif path.startswith("anim/") and path.endswith(".zip"):
                animation(data, animations.get(path))
        except (ValueError, ET.ParseError, LookupError, BadZipFile, RuntimeError, ZlibError, EOFError) as exc:
            raise ValueError(f"{path}: {exc}") from exc
