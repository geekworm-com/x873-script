"""Exercise deployment only in temporary directories. by codex on 2026.12.21"""
from pathlib import Path
import tempfile
import unittest
from unittest.mock import Mock, call

import manage


class Deployment(unittest.TestCase):
    def setUp(self):
        temp = tempfile.TemporaryDirectory()
        self.addCleanup(temp.cleanup)
        self.root = Path(temp.name)
        self.ctl = Mock()
        self.rc = self.root / "etc/rc.local"
        self.rc.parent.mkdir()
        self.rc.write_bytes(b"echo shutdown button\n")
        self.client = self.root / manage.FILES["x873off"]

    def deploy(self, op):
        manage.deploy(self.root, op, self.ctl)

    def test_cycle(self):
        self.deploy("install")
        self.deploy("upgrade")
        self.assertIn("x873-power.sh off", self.client.read_text())
        self.deploy("uninstall")
        self.assertFalse(self.client.exists())
        self.assertEqual(self.rc.read_bytes(), b"echo shutdown button\n")
        self.assertEqual(self.ctl.call_args_list, [call("daemon-reload")]*2 +
                         [call("is-enabled", "x873.service"), call("disable", "x873.service"), call("daemon-reload")])

    def test_upgrade_legacy(self):
        import json
        self.deploy("install")
        current = self.root / manage.FILES["x873-power.sh"]
        original = current.with_name("x873.py")
        current.rename(original)
        manifest = current.with_name("installed.json")
        hashes = json.loads(manifest.read_text())
        for name in manage.SHARED:
            hashes.pop(name)
            (self.root / manage.FILES[name]).unlink()
        hashes["x873.py"] = hashes.pop("x873-power.sh")
        manifest.write_text(json.dumps(hashes))
        self.deploy("upgrade")
        self.assertFalse(original.exists())
        self.assertTrue(current.is_file())

    def test_shared_files(self):
        self.deploy("install")
        for name in manage.SHARED:
            self.assertEqual((self.root / manage.FILES[name]).read_bytes(),
                             (manage.SOURCE / name).read_bytes())
        self.deploy("uninstall")
        for name in manage.SHARED:
            self.assertFalse((self.root / manage.FILES[name]).exists())

    def test_enablement_restored(self):
        self.deploy("install")
        self.ctl.side_effect = [True, None, OSError, None, None]
        with self.assertRaises(OSError):
            self.deploy("uninstall")
        self.ctl.assert_called_with("enable", "x873.service")
        self.assertTrue(self.client.is_file())

    def test_conflict(self):
        self.deploy("install")
        self.client.write_bytes(b"custom")
        for op in ("install", "upgrade", "uninstall"):
            with self.assertRaises(RuntimeError):
                self.deploy(op)
        self.assertEqual(self.client.read_bytes(), b"custom")

    def test_legacy(self):
        self.rc.write_bytes(b"/etc/x873pwr.sh &\n")
        with self.assertRaises(RuntimeError):
            self.deploy("install")
        self.assertFalse(self.client.exists())

    def test_rollback(self):
        self.ctl.side_effect = [OSError, None]
        with self.assertRaises(OSError):
            self.deploy("install")
        self.assertFalse(self.client.exists())


if __name__ == "__main__":
    unittest.main()
