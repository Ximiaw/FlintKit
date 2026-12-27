"""日志检测仅依赖合成样本，仓库不携带玩家日志。"""
import json
from pathlib import Path
from subprocess import run
import sys
from tempfile import TemporaryDirectory
from unittest import TestCase

from tools.flint_logs import scan

VERSION = "[00:00:00]: Version: 768999"
LOAD = "[00:00:07]: Loading mod: fk_automation (demo) Version:1.0.0"


class LogChecks(TestCase):
    def test_first_occurrence_and_silent_commands(self):
        result = scan([VERSION, LOAD, '[00:00:13]: RemoteCommandInput: "LUA ERROR"',
                       '[00:00:14]: [Say] Player: stack traceback:',
                       '[00:00:15]: [string "scripts/a.lua"]:12: attempt to index',
                       '[00:00:17]: LUA ERROR stack traceback:', 'stack traceback:'])
        self.assertEqual(result["events"]["lua_error"], {"count": 2, "line": 5, "time": "00:00:15"})
        self.assertEqual(result["events"]["trace"]["line"], 7)
        self.assertEqual(result["issues"], ["lua_error", "trace"])

    def test_do_not_credit_similarly_named_mod(self):
        self.assertEqual(scan([VERSION, LOAD], "fk_auto")["issues"], ["missing_mod"])
        self.assertEqual(scan([VERSION, LOAD, LOAD], "fk_automation")["loads"], 2)

    def test_assets_use_exact_paths_or_manifest_evidence_and_keep_total(self):
        rules = {"animations": {"anim/a.zip": {"bank": "fkv_staff", "build": "staff_build"},
                                "anim/b.zip": {"build": "swap_staff"}}, "atlases": {"images/fkv.xml": []}}
        rows = ["Could not find anim [death] in bank [ghost]",
                "Could not find anim [transform] in bank [wilson]",
                "Could not find anim [idle] in bank [fkv_staff]",
                "Could not find anim build staff_build",
                "Could not find anim build [swap_staff]",
                "Could not load atlas images/fkv.xml",
                "Could not find anim [idle] in bank [fkv_staff_extra]",
                "Could not find anim build fkv_staff",
                "Could not load texture ../mods/fk_vigil/images/fkv.tex",
                r"Could not load texture ..\mods\fk_vigil_other\images\fkv.tex"]
        result = scan([VERSION, "[00:00:02]: Loading mod: fk_vigil"] +
                      ["[00:00:03]: " + row for row in rows], "fk_vigil", rules)
        self.assertEqual(result["issues"], ["asset"])
        self.assertEqual(result["events"]["asset"]["count"], len(rows))
        self.assertEqual({source: group["lines"] for source, group in result["contexts"]["asset"].items()},
                         {"base_bank": [3, 4], "manifest": [5, 6, 7, 8], "unknown": [9, 10],
                          "target_path": [11], "other_path": [12]})
        rules["animations"]["anim/a.zip"]["bank"] = "ghost"
        conflict = scan([VERSION, "[00:00:03]: " + rows[0]], rules=rules)
        self.assertIn("unknown", conflict["contexts"]["asset"])

    def test_console_context_is_local_and_never_echoes_input(self):
        result = scan([VERSION, LOAD,
                       "[00:00:11]: RemoteCommandInput: private_cmd() LUA ERROR",
                       "[00:00:11]: attempt to call a nil value",
                       "attempt to call a nil value",
                       "[00:00:12]: ConsoleInput: second_secret()",
                       "[00:00:13]: [Say] user: attempt to call a nil value",
                       '[00:00:15]: [string "scripts/a.lua"]:12: attempt to index',
                       '[00:00:15]: [string "mods/fk_automation/scripts/a.lua"]:12: attempt to index',
                       'stdin:1: attempt to call a nil value'], "fk_automation")
        self.assertEqual(result["events"]["lua_error"]["count"], 5)
        self.assertEqual(result["issues"], ["lua_error"])
        self.assertEqual(result["contexts"]["lua_error"]["console"]["lines"], [4, 10])
        self.assertEqual(result["contexts"]["lua_error"]["unknown"]["lines"], [5, 8])
        self.assertEqual(result["contexts"]["lua_error"]["target_path"]["lines"], [9])
        for secret in ("private_cmd", "second_secret", "user", "a.lua"):
            self.assertNotIn(secret, json.dumps(result))

    def test_recoverable_failures_are_visible_without_exposing_details(self):
        rows = [VERSION, LOAD, "[00:00:08]: [fk_automation] prepare_load shop: private_text",
                "[00:00:09]: [fk_automation] reward delivery deferred",
                "[00:00:10]: [Say] name: [fk_automation] reward delivery deferred",
                "[00:00:11]: [fk_other] reward delivery deferred"]
        result = scan(rows, "fk_automation")
        self.assertEqual(result["issues"], ["save", "reward"])
        self.assertEqual(result["contexts"]["save"]["target_tag"]["lines"], [3])
        self.assertEqual(result["contexts"]["reward"]["target_tag"]["lines"], [4])
        self.assertEqual(result["contexts"]["reward"]["unknown"]["lines"], [6])
        self.assertNotIn("private_text", json.dumps(result))

    def test_limit_line_samples_without_truncating_counts(self):
        result = scan([VERSION] + ["[00:00:11]: Could not load texture missing.tex"] * 40)
        group = result["contexts"]["asset"]["unknown"]
        self.assertEqual(group, {"count": 40, "lines": list(range(2, 10))})

    def test_cli_project_context_and_redacted_text(self):
        Path("dist").mkdir(exist_ok=True)
        with TemporaryDirectory(dir="dist") as tmp:
            path = Path(tmp) / "private.log"
            path.write_text(VERSION + "\n[00:00:02]: Could not find anim [secret_clip] in bank [fkv_staff]"
                            "\n[00:00:03]: ConsoleInput: secret_cmd()\n[00:00:03]: attempt to call a nil value")
            cmd = [sys.executable, "-B", "tools/flint.py", "logs", path, "--project"]
            for flags in (["examples/vigil"], ["examples/vigil", "--json"]):
                result = run([*cmd, *flags], text=True, capture_output=True)
                self.assertEqual(result.returncode, 1, result.stderr)
                for secret in ("private", "secret_clip", "secret_cmd", "fkv_staff", tmp):
                    self.assertNotIn(secret, result.stdout)
                if "--json" in flags:
                    self.assertEqual(json.loads(result.stdout)["logs"][0]["contexts"]["asset"]["manifest"]["lines"], [2])
                else:
                    self.assertIn("项目清单资源", result.stdout)
                    self.assertIn("控制台上下文", result.stdout)
            self.assertEqual(run([*cmd, tmp], capture_output=True).returncode, 2)

    def test_retries_and_migrations_are_not_failure_counts(self):
        result = scan([VERSION, "[00:00:02]: An error occured during world gen we will retry!",
                       "[00:00:08]: [Shard] Completed migration #1 for player (OU_123)",
                       "[00:00:11]: [Shard] Completed incoming migration #2 for (OU_123)",
                       "[00:00:30]: Shutting down"])
        self.assertEqual(set(result["events"]), {"migration", "incoming", "shutdown", "world_retry"})
        self.assertEqual(result["issues"], [])

    def test_failure_signals(self):
        for key, text in [("asset", "Could not find anim build my_mod"),
                          ("world_failure", "An error occured during world and we give up!"),
                          ("save", "[mdst.persistence] meter: newer version")]:
            self.assertEqual(scan([VERSION, "[00:00:07]: " + text])["issues"], [key])

    def test_empty_or_unrelated(self):
        self.assertEqual(scan([])["issues"], ["missing_version"])
        self.assertEqual(scan(["[chat] Version: 42"])["versions"], [])

    def test_cli_json_and_exit_codes(self):
        Path("dist").mkdir(exist_ok=True)
        with TemporaryDirectory(dir="dist") as tmp:
            a = Path(tmp) / "private_name.log"
            b = Path(tmp) / "server.log"
            a.write_bytes(b"\xef\xbb\xbf" + (VERSION + "\n" + LOAD + "\n").encode() + b"\xff\n")
            b.write_text(VERSION + "\n" + LOAD + "\n[00:00:11]: [Say] OU_123: private_message")
            cmd = [sys.executable, "-B", "tools/flint.py", "logs", "--mod", "fk_automation", "--json", a, b]
            def invoke():
                return run(cmd, text=True, capture_output=True)
            result = invoke()
            self.assertEqual(result.returncode, 0, result.stderr)
            self.assertEqual(len(json.loads(result.stdout)["logs"]), 2)
            for secret in ("private_name", "OU_123", "private_message", str(tmp)):
                self.assertNotIn(secret, result.stdout)
            b.write_text(VERSION.replace("768999", "100") + "\n" + LOAD)
            result = invoke()
            self.assertEqual(result.returncode, 1)
            self.assertTrue(json.loads(result.stdout)["mixed_versions"])
            b.unlink()
            self.assertEqual(invoke().returncode, 2)
