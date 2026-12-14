"""Offline deployment only, never start the controller implicitly.
by codex on 2026.12.14
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import subprocess
import tempfile

SOURCE = Path(__file__).resolve().parent
UNIT = "x873.service"
FILES = {"x873.py": "usr/local/lib/x873/x873.py",
         "x873off": "usr/local/bin/x873off",
         UNIT: "etc/systemd/system/x873.service"}


def put(path, data, mode):
    path.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile(dir=path.parent, delete=False) as f:
        f.write(data)
    try:
        os.chmod(f.name, mode)
        os.replace(f.name, path)
    finally:
        Path(f.name).unlink(missing_ok=True)


def deploy(root, operation, ctl):
    paths = {name: root / dest for name, dest in FILES.items()}
    manifest = root / "usr/local/lib/x873/installed.json"
    remove = operation == "uninstall"
    if any(p.is_symlink() for p in [*paths.values(), manifest]):
        raise RuntimeError("Refusing symlink destination")
    if operation == "install":
        if manifest.exists() or any(p.exists() for p in paths.values()):
            raise RuntimeError("Existing files. Review them before upgrading.")
    else:
        hashes = json.loads(manifest.read_text())
        for name, path in paths.items():
            if hashlib.sha256(path.read_bytes()).hexdigest() != hashes[name]:
                raise RuntimeError(f"Local change, refusing to overwrite {path}")
    if not remove:
        rc = root / "etc/rc.local"
        if rc.exists() and any("x873" in row.lower() and not row.lstrip().startswith("#")
                               for row in rc.read_text(errors="replace").splitlines()):
            raise RuntimeError("Review legacy X873 entries in rc.local first")
    before = {p: p.read_bytes() if p.exists() else None for p in [*paths.values(), manifest]}
    data = {} if remove else {p: (SOURCE / n).read_bytes() for n, p in paths.items()}
    if not remove:
        data[manifest] = json.dumps({n: hashlib.sha256(data[p]).hexdigest()
                                     for n, p in paths.items()}).encode()

    def apply(values):
        for path, value in values.items():
            if value is None:
                path.unlink(missing_ok=True)
            else:
                put(path, value, 0o755 if path.name == "x873off" else 0o644)

    if remove:
        ctl("disable", UNIT)
    try:
        apply(dict.fromkeys(before) if remove else data)
        ctl("daemon-reload")
    except Exception:
        apply(before)
        ctl("daemon-reload")
        raise


if __name__ == "__main__":
    parser = argparse.ArgumentParser()
    parser.add_argument("operation", choices=["install", "upgrade", "uninstall"])
    operation = parser.parse_args().operation
    if os.geteuid() != 0:
        raise SystemExit("Run with sudo")
    systemctl = "/usr/bin/systemctl"
    result = subprocess.run([systemctl, "is-active", UNIT], capture_output=True, text=True)
    if result.stdout.strip() not in ("inactive", "failed", "unknown"):
        raise SystemExit("Check systemd and stop x873.service first")
    if operation != "uninstall":
        from x873 import check_host
        check_host()
    deploy(Path("/"), operation,
           lambda *args: subprocess.run([systemctl, *args], check=True))
    print(operation, "complete. No service started.")
