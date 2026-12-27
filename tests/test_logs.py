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
