"""Windows integration tests for the updater's prepare/quit/apply handshake."""

import hashlib
import os
from pathlib import Path
import subprocess
import tempfile
import unittest
import zipfile


class PortableUpdateTest(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.base = Path(temp.name)
        self.app = self.base / "Kazumi 便携 & [test]"
        (self.app / "data").mkdir(parents=True)
        self.entries = {
            "kazumi.exe": b"new runner",
            "data/app.so": b"new application",
            "flutter_windows.dll": b"new library",
            "new-dir/nested/new-file": b"new data",
            "new file": b"new",
        }
        self.old = {name: b"old" for name in list(self.entries)[:3]}
        self.old["user-data"] = b"keep"
        for name, content in self.old.items():
            (self.app / name).write_bytes(content)

    def apply(self, *, bad_hash=False, cancel=False):
        archive = self.base / "update.zip"
        with zipfile.ZipFile(archive, "w") as z:
            for name, data in self.entries.items():
                z.writestr(name, data)
        shell = Path(os.environ["SystemRoot"], "System32", "WindowsPowerShell",
                     "v1.0", "powershell.exe")
        script = Path(__file__).with_name("update_portable.ps1").read_text("utf-8")
        with subprocess.Popen(["cmd.exe", "/d", "/q"], stdin=subprocess.PIPE,
                              stdout=subprocess.DEVNULL) as parent:
            try:
                with subprocess.Popen(
                    [str(shell), "-NoProfile", "-NonInteractive", "-Command", script],
                    env=dict(os.environ, KAZUMI_UPDATE_EXE=str(self.app / "kazumi.exe"),
                             KAZUMI_UPDATE_PID=str(parent.pid), KAZUMI_UPDATE_ZIP=str(archive),
                             KAZUMI_UPDATE_SHA256="bad" if bad_hash else
                             hashlib.sha256(archive.read_bytes()).hexdigest(),
                             KAZUMI_UPDATE_NOTIFY="0"),
                    stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                ) as helper:
                    first = helper.stdout.readline().decode("utf-8").strip()
                    if first == "READY":
                        self.assert_old()
                        if not cancel:
                            helper.stdin.write(b"APPLY\n")
                            helper.stdin.flush()
                        parent.stdin.close()
                        parent.wait(timeout=10)
                    tail, _ = helper.communicate(timeout=30)
                    return helper.returncode, first, tail
            finally:
                parent.kill()

    def assert_old(self):
        for name, data in self.old.items():
            self.assertEqual((self.app / name).read_bytes(), data)

    def test_upgrade(self):
        code, first, tail = self.apply()
        self.assertEqual((code, first), (0, "READY"), tail)
        for name, data in self.entries.items():
            self.assertEqual((self.app / name).read_bytes(), data)
        self.assertEqual((self.app / "user-data").read_bytes(), b"keep")
        self.assertFalse(list(self.app.glob(".kazumi-update*")))

    def test_rollback_after_partial_install(self):
        (self.app / "new file").mkdir()
        code, first, _ = self.apply()
        self.assertEqual((code, first), (1, "READY"))
        self.assert_old()
        self.assertTrue((self.app / "new file").is_dir())
        self.assertFalse((self.app / "new-dir").exists())
        self.assertFalse(list(self.app.glob(".kazumi-update*")))

    def test_cancel_before_quit(self):
        self.assertEqual(self.apply(cancel=True)[:2], (1, "READY"))
        self.assert_old()

    def test_changed_zip(self):
        code, first, _ = self.apply(bad_hash=True)
        self.assertEqual(code, 1)
        self.assertIn("checksum mismatch", first)
        self.assert_old()

    def test_outside_path(self):
        self.entries["../outside"] = b"bad path"
        code, first, _ = self.apply()
        self.assertEqual(code, 1)
        self.assertIn("Invalid ZIP entry", first)
        self.assertFalse((self.base / "outside").exists())
        self.assert_old()


if __name__ == "__main__":
    unittest.main()
