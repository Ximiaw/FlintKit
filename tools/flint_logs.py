"""只读扫描 DST 日志。输出分类、计数和位置，不回显玩家、控制台或聊天文本。"""
import json
import re

TIMESTAMP = re.compile(r"^\[(\d+:\d{2}:\d{2})\]:\s*(.*)")
VERSION = re.compile(r"Version:\s*(\d+)\b")
LOADING = re.compile(r"Loading mod:\s*(\S+)")
# 只匹配行首。聊天消息或测试者输入的命令也可能含有 "LUA ERROR" 等字符串。
MARKERS = {
    "lua_error": (r'LUA ERROR\b|\[string "[^"]+"\]:\d+:\s*(?!in )\S', "Lua 错误"),
    "trace": (r"stack traceback:", "调用栈"),
    "save": (r"\[mdst\.persistence\]", "存档保护提示"),
    "asset": (r"Could not find anim\b|Could not load (?:atlas|texture)\b", "资源加载异常"),
    "world_retry": (r"An error occurr?ed during world gen we will retry", "世界生成重试"),
    "world_failure": (r"An error occurr?ed during world .*give up|World generation failed", "世界生成失败"),
    "migration": (r"\[Shard\] Completed migration #\d+\b", "主分片完成迁移"),
    "incoming": (r"\[Shard\] Completed incoming migration #\d+\b", "目的分片接收迁移"),
    "shutdown": (r"Shutting down\b", "关服标记"),
}
PATTERNS = [(key, re.compile(value[0], re.I)) for key, value in MARKERS.items()]
FAILURES = {"lua_error", "trace", "save", "asset", "world_failure"}


def scan(lines, mod=None):
    versions, events = [], {}
    loads = 0
    for number, line in enumerate(lines, 1):
        match = TIMESTAMP.match(line)
        if not match:
            if line.strip().lower() != "stack traceback:":
                continue
            timestamp, message = None, line.strip()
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
                break
    issues = [key for key in events if key in FAILURES]
    if not versions:
        issues.append("missing_version")
    if mod and not loads:
        issues.append("missing_mod")
    return {"versions": versions, "loads": loads, "events": events, "issues": issues}


def report(paths, mod=None, as_json=False):
    logs = []
    for path in paths:
        if not path.is_file():
            raise ValueError(f"需要日志文件 {path}")
        with path.open(encoding="utf-8-sig", errors="replace") as stream:
            logs.append(scan(stream, mod))
    mixed = len({v for log in logs for v in log["versions"]}) > 1
    if as_json:
        print(json.dumps({"logs": logs, "mixed_versions": mixed}, ensure_ascii=False))
    else:
        for index, log in enumerate(logs, 1):
            version = ", ".join(log["versions"]) or "未知"
            print(f"日志 {index}  DST {version}  模组加载记录 {log['loads']} 条")
            for key, entry in log["events"].items():
                print(f"  {MARKERS[key][1]} × {entry['count']}  首次在第 {entry['line']} 行  {entry['time'] or ''}")
            if "missing_version" in log["issues"]:
                print("  未找到游戏版本，核对日志来源和完整性")
            if "missing_mod" in log["issues"]:
                print("  未发现指定模组的加载记录")
        if mixed:
            print("发现多个 DST 构建版本，请核对测试环境")
    return int(mixed or any(log["issues"] for log in logs))
