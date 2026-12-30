"""upload-rom.ps1: recibo de encendido (project.json "bootReceipt"). Todo en -DryRun contra un oyente TCP local."""
import hashlib
import json
import shutil
import socket
import subprocess
import sys
import tempfile
import unittest
from concurrent.futures import ThreadPoolExecutor
from pathlib import Path

SCRIPT = Path(__file__).resolve().parents[1] / "scripts" / "upload-rom.ps1"
COMMAND = "python tools/encendido.py --rom"
BIG = 11 * 1024 * 1024
SMALL = 1024
RECEIPT = {"command": COMMAND, "scenarios": {"default": "s/a.json", "perf": "s/b.json", "mini-demo-v10": "s/c.json"}}
# preUploadCheck de prueba: cambia la ROM y registra el sha nuevo, como una recompilacion.
REBUILD = """import hashlib, json, pathlib, sys
rom = pathlib.Path(sys.argv[-1])
rom.write_bytes(rom.read_bytes() + b"x")
info = pathlib.Path(".ds-game-dev/build/out/game.buildinfo.json")
data = json.loads(info.read_text())
data["romSha256"] = hashlib.sha256(rom.read_bytes()).hexdigest()
info.write_text(json.dumps(data))
"""


def sha(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()


@unittest.skipUnless(shutil.which("powershell"), "requiere Windows PowerShell")
class UploadReceiptTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.temp = tempfile.TemporaryDirectory()
        cls.ftp = socket.socket()
        cls.ftp.bind(("127.0.0.1", 0))
        cls.ftp.listen(64)
        jobs = cls.cases()
        with ThreadPoolExecutor(max_workers=6) as pool:
            futures = {name: pool.submit(cls.run_case, name, **kw) for name, kw in jobs.items()}
        cls.results = {name: f.result() for name, f in futures.items()}

    @classmethod
    def tearDownClass(cls):
        cls.ftp.close()
        cls.temp.cleanup()

    @staticmethod
    def cases():
        check = {"command": [sys.executable, "check.py"], "when": "always"}
        return {
            "full_ok": dict(receipt={}, args=["-FullRom"]),
            "changed": dict(receipt={}, args=["-FullRom"], change=True),
            "missing": dict(args=["-FullRom"], check=check, script="open('ran', 'w')"),
            "partial_big": dict(variant="mini-x", partial=True, args=["-SkipBootCheck"]),
            "mini_small": dict(variant="mini-x", size=SMALL, args=["-SkipBootCheck"]),
            "partial_default": dict(partial="otra-escena", args=["-SkipBootCheck"]),
            "listed_variant": dict(variant="mini-demo-v10", partial=True, args=["-SkipBootCheck"]),
            "fail": dict(receipt={"resultado": "FAIL"}, args=["-FullRom"]),
            "broken": dict(receipt="{roto", args=["-FullRom"]),
            "no_sha": dict(receipt={"romSha256": ""}, args=["-FullRom"]),
            "undeclared": dict(declared=False, args=["-FullRom"]),
            "skips": dict(args=["-FullRom", "-SkipPreUploadCheck", "-SkipBootCheck"]),
            "perf_ok": dict(variant="perf", receipt={}, args=["-FullRom"]),
            "unlisted_ok": dict(variant="grabacion", receipt={"escenario": "s/otro.json"}, args=["-FullRom"]),
            "other_scenario": dict(receipt={"escenario": "s/b.json"}, args=["-FullRom"]),
            "edited_scenario": dict(receipt={"escenarioSha256": "0" * 64}, args=["-FullRom"]),
            "rebuilt": dict(receipt={}, args=["-FullRom"], check=check, script=REBUILD),
            "renamed_demo": dict(partial="partial/mini-demo-v10.txt", info=False, args=["-SkipBootCheck"]),
            "other_contract": dict(variant="mini-x", partial="mini-x", info=False, args=["-SkipBootCheck"]),
            "broken_mark": dict(variant="mini-x", size=SMALL, mark="{roto", args=["-SkipBootCheck"]),
        }

    @classmethod
    def run_case(cls, name, args, variant="default", size=BIG, partial=False, receipt=None,
                 change=False, declared=True, check=None, script=None, info=True, mark=None):
        project = Path(cls.temp.name) / name
        out = project / ".ds-game-dev" / "build" / "out"
        out.mkdir(parents=True)
        config = {"rom": "game.nds", "buildTemplate": "tpl", "copy": []}
        if declared:
            config["bootReceipt"] = RECEIPT
        if check:
            config["preUploadCheck"] = check
            (project / "check.py").write_text(script)
        (project / ".ds-game-dev" / "project.json").write_text(json.dumps(config))
        (project / "s").mkdir()
        for scenario in RECEIPT["scenarios"].values():
            (project / scenario).write_text("{}")
        rom = project / "game.nds"
        rom.write_bytes(bytes(size))
        if receipt is not None:
            path = Path(f"{rom}.encendido.json")
            if isinstance(receipt, str):
                path.write_text(receipt)
            else:
                data = {"romSha256": sha(rom), "resultado": "PASS",
                        "escenario": RECEIPT["scenarios"].get(variant), "escenarioSha256": hashlib.sha256(b"{}").hexdigest(),
                        "buildTag": "t@1", "fecha": "2026-01-01T00:00:00", "variante": variant}
                path.write_text(json.dumps({**data, **receipt}))
        if change:
            rom.write_bytes(b"\1" + bytes(size - 1))
        if partial:
            contract = partial if isinstance(partial, str) else variant
            mark = json.dumps({"romSha256": sha(rom), "contract": contract})
        if mark:
            Path(f"{rom}.partial.json").write_text(mark)
        if info:
            (out / "game.buildinfo.json").write_text(json.dumps(
                {"variant": variant, "romSha256": sha(rom), "buildTag": "t@1",
                 "inputsNewestUtc": "2099-01-01T00:00:00Z"}))
        done = subprocess.run(
            ["powershell", "-NoProfile", "-NonInteractive", "-ExecutionPolicy", "Bypass", "-File", str(SCRIPT),
             "-ProjectPath", str(project), "-HostName", "127.0.0.1", "-Port", str(cls.ftp.getsockname()[1]),
             "-DryRun", *args],
            capture_output=True, timeout=120)
        text = (done.stdout + done.stderr).decode("utf-8", "replace")
        return done.returncode, text, project

    def assert_passes(self, name, receipt_line):
        code, text, _ = self.results[name]
        self.assertEqual(code, 0, text)
        self.assertIn("checks=OK", text)
        self.assertEqual("BOOT_RECEIPT_OK" in text, receipt_line, text)

    def assert_rejected(self, name, error):
        code, text, project = self.results[name]
        self.assertEqual(code, 1, text)
        self.assertIn(error, text)
        self.assertNotIn("checks=OK", text)
        # La consola parte las lineas largas: se compara sin saltos.
        flat = text.replace("\r", "").replace("\n", "")
        self.assertIn(COMMAND, flat)
        self.assertIn(f'{name}\\game.nds"', flat)

    def test_full_rom_with_receipt_passes(self):
        self.assert_passes("full_ok", True)

    def test_rom_changed_after_receipt(self):
        self.assert_rejected("changed", "BOOT_RECEIPT_MISMATCH")

    def test_variants_without_boot_scenario_are_covered_by_the_receipt(self):
        for name in ("perf_ok", "unlisted_ok"):
            self.assert_passes(name, True)
            self.assertIn("BOOT_CHECK_OK cubierto", self.results[name][1])

    def test_receipt_of_another_or_edited_scenario(self):
        for name in ("other_scenario", "edited_scenario"):
            self.assert_rejected(name, "BOOT_RECEIPT_OUTDATED")

    def test_missing_receipt_rejects_before_pre_upload_check(self):
        self.assert_rejected("missing", "BOOT_RECEIPT_MISSING")
        self.assertFalse((self.results["missing"][2] / "ran").exists())

    def test_unlisted_mini_roms_are_exempt_and_quiet(self):
        for name in ("partial_big", "mini_small", "partial_default"):
            self.assert_passes(name, False)
            self.assertNotIn("BOOT_RECEIPT", self.results[name][1])

    def test_listed_variant_needs_receipt_without_full_rom(self):
        self.assert_rejected("listed_variant", "BOOT_RECEIPT_MISSING")

    def test_partial_mark_contract_without_buildinfo(self):
        self.assert_rejected("renamed_demo", "BOOT_RECEIPT_MISSING")
        for name in ("other_contract", "broken_mark"):
            self.assert_passes(name, False)
            self.assertNotIn("BOOT_RECEIPT", self.results[name][1])

    def test_failed_or_unreadable_receipt(self):
        for name in ("fail", "broken", "no_sha"):
            self.assert_rejected(name, "BOOT_RECEIPT_INVALID")

    def test_project_without_boot_receipt_only_warns(self):
        self.assert_passes("undeclared", False)
        self.assertIn("NO_BOOT_RECEIPT", self.results["undeclared"][1])

    def test_skip_switches_do_not_skip_receipt(self):
        self.assert_rejected("skips", "BOOT_RECEIPT_MISSING")

    def test_rom_rebuilt_by_pre_upload_check(self):
        self.assert_rejected("rebuilt", "BOOT_RECEIPT_MISMATCH")
        self.assertIn("PRE_UPLOAD_CHECK_OK", self.results["rebuilt"][1])


if __name__ == "__main__":
    unittest.main()
