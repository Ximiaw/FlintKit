"""只读扫描 DST 日志。输出分类、计数和位置，不回显玩家、控制台或聊天文本。"""
import json
import re

TIMESTAMP = re.compile(r"^\[(\d+:\d{2}:\d{2})\]:\s*(.*)")
VERSION = re.compile(r"Version:\s*(\d+)\b")
LOADING = re.compile(r"Loading mod:\s*(\S+)")
INPUT = re.compile(r"(?:RemoteCommandInput|ConsoleCommandInput|ConsoleInput|ConsoleCommand):", re.I)
BARE_ERROR = re.compile(r"attempt to (?:call|index) a nil value\b", re.I)
MOD_PATH = re.compile(r"""(?:^|[/\s\["'@])mods/([^/\s]+)/""")
# 示例的存档与发奖回调可用 [模组目录] 前缀标记异常，不把聊天正文当作事件。
MOD_TAG = re.compile(r"^\[([a-z_][a-z_0-9]*)\]\s+")
BANK = re.compile(r"Could not find anim \[[^\]]*\] in bank \[([^\]]+)\]", re.I)
BUILD = re.compile(r"Could not find anim build\s+\[?([\w.-]+)(?:\]|\s|$)", re.I)
RESOURCE = re.compile(r"""Could not load (?:atlas|texture)\s+["'\[]?([^\s\]"']+)""", re.I)
# 只列实测中可确认的原版 bank。资源名只能提示排查方向，不能定位触发调用的代码。
BASE_BANKS = {"ghost", "wilson"}
SOURCES = {
    "target_tag": "指定模组日志前缀",
    "target_path": "指定模组路径", "mod_path": "模组路径", "other_path": "其他模组路径",
    "manifest": "项目清单资源", "base_bank": "原版动画库", "console": "控制台上下文", "unknown": "归属未知",
}
MAX_LINES = 8
# 只匹配行首。聊天消息或测试者输入的命令也可能含有 "LUA ERROR" 等字符串。
MARKERS = {
    "lua_error": (r'LUA ERROR\b|(?:\[string "[^"]+"\]|stdin):\d+:\s*(?!in )\S|' + BARE_ERROR.pattern, "Lua 错误"),
    "trace": (r"stack traceback:", "调用栈"),
    "save": (r"\[mdst\.persistence\]|\[fk_\w+\]\s+prepare_load \w+:", "存档保护提示"),
    "reward": (r"\[fk_\w+\]\s+reward delivery deferred\b", "奖励交付异常"),
    "asset": (r"Could not find anim\b|Could not load (?:atlas|texture)\b", "资源加载异常"),
    "world_retry": (r"An error occurr?ed during world gen we will retry", "世界生成重试"),
    "world_failure": (r"An error occurr?ed during world .*give up|World generation failed", "世界生成失败"),
    "migration": (r"\[Shard\] Completed migration #\d+\b", "主分片完成迁移"),
    "incoming": (r"\[Shard\] Completed incoming migration #\d+\b", "目的分片接收迁移"),
    "shutdown": (r"Shutting down\b", "关服标记"),
}
PATTERNS = [(key, re.compile(value[0], re.I)) for key, value in MARKERS.items()]
FAILURES = {"lua_error", "trace", "save", "reward", "asset", "world_failure"}


def declared_resources(rules):
    animations = rules.get("animations", {})
    return {
        "bank": {a["bank"] for a in animations.values() if "bank" in a},
        "build": {a["build"] for a in animations.values()},
        "path": set(rules.get("atlases", {})) | set(rules.get("files", [])),
    }


def context(key, message, mod, resources, after_input):
    message = message.replace("\\", "/")
    path = MOD_PATH.search(message)
    if path:
        if not mod:
            return "mod_path"
        return "target_path" if path[1] == mod else "other_path"
    tag = MOD_TAG.match(message)
    if tag and tag[1] == mod:
        return "target_tag"
    if key == "lua_error" and (after_input or message.startswith(("stdin:", '[string "console"]:'))):
        return "console"
    if key == "asset":
        for kind, pattern in (("bank", BANK), ("build", BUILD), ("path", RESOURCE)):
            match = pattern.match(message)
            if match:
                declared = match[1] in resources[kind]
                if kind == "bank" and match[1] in BASE_BANKS:
                    return "unknown" if declared else "base_bank"
                if declared:
                    return "manifest"
    return "unknown"


def scan(lines, mod=None, rules=None):
    versions, events, contexts = [], {}, {}
    resources = declared_resources(rules or {})
    after_input = False
    loads = 0
    for number, line in enumerate(lines, 1):
        match = TIMESTAMP.match(line)
        if not match:
            timestamp, message = None, line.strip()
            if message.lower() != "stack traceback:" and not BARE_ERROR.match(message) and not message.startswith("stdin:"):
                after_input = False
                continue
        else:
            timestamp, message = match.groups()
        version = VERSION.match(message)
        if version and version[1] not in versions:
            versions.append(version[1])
        loading = LOADING.match(message)
        if loading and (not mod or loading[1] == mod):
            loads += 1
        for key, pattern in PATTERNS:
            if pattern.match(message):
                event = events.setdefault(key, {"count": 0, "line": number, "time": timestamp})
                event["count"] += 1
                if key in FAILURES:
                    source = context(key, message, mod, resources, after_input)
                    group = contexts.setdefault(key, {}).setdefault(source, {"count": 0, "lines": []})
                    group["count"] += 1
                    if len(group["lines"]) < MAX_LINES:
                        group["lines"].append(number)
                break
        after_input = bool(INPUT.match(message))
    issues = [key for key in events if key in FAILURES]
    if not versions:
        issues.append("missing_version")
    if mod and not loads:
        issues.append("missing_mod")
    return {"versions": versions, "loads": loads, "events": events, "issues": issues, "contexts": contexts}


def report(paths, mod=None, as_json=False, rules=None):
    logs = []
    for index, path in enumerate(paths, 1):
        try:
            if not path.is_file():
                raise ValueError(f"日志 {index} 需要普通文件")
            with path.open(encoding="utf-8-sig", errors="replace") as stream:
                logs.append(scan(stream, mod, rules))
        except OSError as exc:
            raise ValueError(f"日志 {index} 读取失败，系统错误码 {exc.errno}") from exc
    mixed = len({v for log in logs for v in log["versions"]}) > 1
    if as_json:
        print(json.dumps({"logs": logs, "mixed_versions": mixed}, ensure_ascii=False))
    else:
        for index, log in enumerate(logs, 1):
            version = ", ".join(log["versions"]) or "未知"
            print(f"日志 {index}  DST {version}  模组加载记录 {log['loads']} 条")
            for key, entry in log["events"].items():
                print(f"  {MARKERS[key][1]} × {entry['count']}  首次在第 {entry['line']} 行  {entry['time'] or ''}")
                for source, group in log["contexts"].get(key, {}).items():
                    numbers = ", ".join(map(str, group["lines"]))
                    suffix = " …" if group["count"] > MAX_LINES else ""
                    print(f"    {SOURCES[source]} × {group['count']}  行号 {numbers}{suffix}")
            if "missing_version" in log["issues"]:
                print("  未找到游戏版本，核对日志来源和完整性")
            if "missing_mod" in log["issues"]:
                print("  未发现指定模组的加载记录")
        if mixed:
            print("发现多个 DST 构建版本，请核对测试环境")
    return int(mixed or any(log["issues"] for log in logs))
