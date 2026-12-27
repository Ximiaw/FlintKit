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


def atlas_rule(path, spec):
    if isinstance(spec, list):
        names(spec, path)
        return
    require(isinstance(spec, dict) and set(spec) == {"icons", "size"},
            f"{path} 应为图标数组或包含 icons 和 size 的对象")
    require(names(spec["icons"], path), f"{path} 至少指定一个图标")
    size = spec["size"]
    require(isinstance(size, list) and len(size) == 2 and all(type(n) is int and 0 < n <= 65535 for n in size),
            f"{path} 的 size 应为 [像素宽度, 像素高度]")


def animation_rule(path, spec):
    require(path.startswith("anim/"), f"{path} 应位于 anim/")
    require(isinstance(spec, dict) and set(spec) - {"symbols"} in ({"bank", "build", "clips"}, {"build"}),
            f"{path} 应包含 bank、build 和 clips，或仅指定 build 与 symbols")
    require(isinstance(spec["build"], str) and spec["build"], f"{path} 的 build 应为非空字符串")
    if "bank" in spec:
        require(isinstance(spec["bank"], str) and spec["bank"], f"{path} 的 bank 应为非空字符串")
        require(names(spec["clips"], path), f"{path} 至少指定一个动作")
    else:
        require("symbols" in spec, f"{path} 未指定 bank 和 clips 时须指定 symbols")
    if "symbols" in spec:
        symbols = spec["symbols"]
        require(isinstance(symbols, dict) and symbols, f"{path} 的 symbols 应为非空对象")
        for name, span in symbols.items():
            require(name and isinstance(span, list) and len(span) == 2
                    and all(type(n) is int for n in span) and 0 <= span[0] < span[1] <= 2**32,
                    f"{path} 的 symbols.{name} 应为 [起始帧, 结束帧（不含）]")
        require(len({bank_id(name) for name in symbols}) == len(symbols), f"{path} 的符号标识重复")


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
        for group, ext, validate in (("atlases", ".xml", atlas_rule), ("animations", ".zip", animation_rule)):
            entries = rules.get(group, {})
            require(isinstance(entries, dict), f"{group} 应为对象")
            for name, spec in entries.items():
                require(name.endswith(ext), f"{name} 应以 {ext} 结尾")
                validate(name, spec)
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
    return struct.unpack_from("<HH", data, 8)


def extent(entry, name, axis):
    try:
        low, high = (float(entry.get(axis + i, "nan")) for i in ("1", "2"))
    except ValueError as exc:
        raise ValueError(f"{name} 的 {axis} 坐标应为数值") from exc
    require(0 <= low < high <= 1, f"{name} 需要 0 <= {axis}1 < {axis}2 <= 1")
    return high - low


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
    size = None
    if isinstance(required, dict):
        require(len(textures) == 1, "指定切片尺寸时图集应只引用一张贴图")
        width, height = texture(bundle[image])
        size, required = required["size"], required["icons"]
    required = set(required or [])
    icons = set()
    for entry in root.findall("Elements/Element"):
        name = entry.get("name")
        require(name and name not in icons, f"缺少或重复的图标名 {name}")
        icons.add(name)
        u, v = extent(entry, name, "u"), extent(entry, name, "v")
        if size and name in required:
            actual = (u * width, v * height)
            require(all(math.isclose(a, b, abs_tol=0.001) for a, b in zip(actual, size)),
                    f"{name} 切片尺寸为 {actual[0]:g}×{actual[1]:g}，预期 {size[0]}×{size[1]}")
    for name in sorted(required):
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


def verify_symbols(build, symbols, frame_count, required):
    # BILD v6 按符号标识索引。每条记录可持续多帧，不能用记录条数推断覆盖范围。
    wanted = {bank_id(name): name for name in required}
    found = {}
    for _ in range(symbols):
        symbol, count = build.number(), build.number()
        frame_count -= count
        if symbol not in wanted:
            build.skip(count * 32)
            continue
        name = wanted[symbol]
        require(name not in found, f"build 重复符号 {name}")
        spans = found[name] = []
        for start, duration, vertex, length in struct.iter_unpack("<II16xII", build.take(count * 32)):
            require(duration and start + duration <= 2**32, f"符号 {name} 的帧时长无效")
            if length:
                spans.append((start, start + duration, vertex + length))
    require(frame_count == 0, "build 符号帧数不一致")
    vertices = build.number()
    build.skip(vertices * 24)
    for name, (cursor, end) in required.items():
        require(name in found, f"build 缺少符号 {name}")
        for start, stop, limit in sorted(found[name]):
            require(limit <= vertices, f"符号 {name} 的顶点范围越界")
            if start <= cursor:
                cursor = max(cursor, stop)
        require(cursor >= end, f"符号 {name} 未覆盖第 {cursor} 帧")


def verify_animation(parts, spec):
    require("build.bin" in parts, "清单要求包含 build.bin")
    build = Reader(parts["build.bin"])
    require(build.take(4) == b"BILD" and build.number() == 6, "清单检查仅支持 BILD v6")
    symbols, frame_count = build.number(), build.number()
    actual = build.string()
    require(actual == spec["build"], f"build 为 {actual}，预期 {spec['build']}")
    for _ in range(build.number()):
        name = build.string()
        require(name.endswith(".tex") and name in parts, f"build 引用的贴图缺失 {name}")
    verify_symbols(build, symbols, frame_count, spec.get("symbols", {}))
    if "clips" not in spec:
        return

    require("anim.bin" in parts, "清单要求同包包含 anim.bin")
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
