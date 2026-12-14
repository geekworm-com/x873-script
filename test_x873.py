"""No real GPIO, systemd, power calls or system file writes. by codex on 2026.12.14"""
from pathlib import Path
import tempfile
from types import SimpleNamespace
import unittest
from unittest.mock import Mock, MagicMock, patch, call

import manage
import x873 as x
from x873 import MS


class Signals(unittest.TestCase):
    def setUp(self):
        self.button = Mock()
        self.c = x.Controller(0, self.button)

    def test_thresholds(self):
        for width, expected in [(1, None), (200*MS, None), (200*MS+1, "reboot"),
                                (600*MS, "reboot"), (600*MS+1, "poweroff")]:
            with self.subTest(width=width):
                c = x.Controller(0, self.button)
                c.edge(True, 100)
                c.edge(False, 100+width)
                self.assertEqual(c.tick(1000*MS, 0), expected)

    def test_held(self):
        self.c.edge(True, 0)
        self.assertIsNone(self.c.tick(600*MS, 1))
        self.assertEqual(self.c.tick(601*MS, 1), "poweroff")

    def test_initial_high(self):
        c = x.Controller(1, self.button)
        self.assertIsNone(c.tick(800*MS, 1))
        self.assertEqual(c.request(0), b"busy")
        c.edge(False, 900*MS)
        self.assertTrue(c.armed)
        self.assertIsNone(c.action)

    def test_soft(self):
        self.assertEqual(self.c.request(0), b"accepted")
        self.assertEqual(self.c.request(1), b"busy")
        self.c.edge(True, 10*MS)
        self.assertIsNone(self.c.tick(1999*MS, 1))
        self.button.set_value.assert_called_once_with(1)
        self.assertEqual(self.c.tick(2000*MS, 1), "poweroff")
        self.assertEqual(self.button.set_value.call_args_list, [call(1), call(0)])

    def test_no_feedback(self):
        self.c.request(0)
        self.assertIsNone(self.c.tick(3000*MS, 0))
        self.assertEqual(self.c.request(4000*MS), b"busy")
        self.assertIsNone(self.c.action)

    def test_invalid(self):
        self.c.edge(True, 0)
        with self.assertRaises(RuntimeError):
            self.c.tick(700*MS, -1)
        self.assertIsNone(self.c.action)

    def test_loop(self):
        g = SimpleNamespace(LineEvent=SimpleNamespace(RISING_EDGE=1, FALLING_EDGE=2))
        line, dispatch = Mock(), Mock()
        line.get_value.return_value = 0
        line.event_wait.side_effect = [True, True, False]
        line.event_read.side_effect = [SimpleNamespace(type=i, sec=1, nsec=i*300*MS)
                                       for i in (1, 2)]
        x.monitor(g, line, self.button, Mock(), lambda: False, dispatch)
        dispatch.assert_called_once_with("reboot")

    def test_socket(self):
        for command, expected in [(b"", b"busy"), (b"OFF\n", b"accepted")]:
            line, server, client = Mock(), Mock(), MagicMock()
            line.event_wait.return_value = False
            line.get_value.return_value = 0
            server.accept.return_value = (client, None)
            client.__enter__.return_value = client
            client.recv.return_value = command
            x.monitor(Mock(), line, self.button, server, Mock(side_effect=[False, False, True]
                      if command else [False, True]), Mock())
            client.sendall.assert_called_once_with(expected)

    def test_io_failure(self):
        line, dispatch = Mock(), Mock()
        line.event_wait.side_effect = OSError
        with self.assertRaises(OSError):
            x.monitor(Mock(), line, self.button, Mock(), lambda: False, dispatch)
        dispatch.assert_not_called()

    @patch("x873.socket.AF_UNIX", 1, create=True)
    @patch("x873.socket.socket")
    @patch("x873.Path.unlink")
    @patch("x873.monitor", side_effect=OSError)
    def test_lifetime(self, monitor, unlink, sock):
        g = Mock()
        chip = g.Chip.return_value
        chip.label.return_value = "pinctrl-bcm2711"
        sense, button, boot = Mock(), Mock(), Mock()
        chip.get_line.side_effect = [sense, button, boot]
        with self.assertRaises(OSError):
            x.run(g)
        self.assertEqual(chip.get_line.call_args_list, [call(4), call(23), call(17)])
        boot.request.assert_called_once_with(consumer="x873", type=g.LINE_REQ_DIR_OUT,
                                             default_vals=[1])
        button.request.assert_called_once_with(consumer="x873", type=g.LINE_REQ_DIR_OUT,
                                               default_vals=[0])
        self.assertEqual(button.method_calls[-2:], [call.set_value(0), call.release()])
        boot.release.assert_called_once()
        chip.close.assert_called_once()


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
        self.assertIn("socket", self.client.read_text())
        self.deploy("uninstall")
        self.assertFalse(self.client.exists())
        self.assertEqual(self.rc.read_bytes(), b"echo shutdown button\n")
        self.assertEqual(self.ctl.call_args_list, [call("daemon-reload")]*2 +
                         [call("disable", "x873.service"), call("daemon-reload")])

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
