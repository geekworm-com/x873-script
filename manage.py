"""Keep deployment rollback separate from GPIO control. by codex on 2026.12.21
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
# Install byte-identical shared scripts privately. by codex on 2026.12.21
SHARED = ("xPWR.sh", "xSoft.sh")
FILES = {**{name: "usr/local/lib/x873/" + name for name in SHARED},
         "x873-power.sh": "usr/local/lib/x873/x873-power.sh",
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
    legacy = root / "usr/local/lib/x873/x873.py"
    previous = paths.copy()
    if operation != "install" and manifest.is_file() and not manifest.is_symlink():
        hashes = json.loads(manifest.read_text())
        if not set(hashes).intersection(SHARED):
            for name in SHARED:
                previous.pop(name)
        if "x873.py" in hashes:
            previous.pop("x873-power.sh")
            previous["x873.py"] = legacy
        # Migrate only the two manifest-owned v0.2.1 copies. by codex on 2026.12.21
        if "bookworm/xPWR.sh" in hashes:
            for name in ("bookworm/xPWR.sh", "bookworm/xSoft.sh"):
                previous[name] = manifest.parent / name
        # Retire the old notice only if tracked and unchanged. by codex on 2026.12.22
        if "LICENSE.shared" in hashes:
            previous["LICENSE.shared"] = manifest.parent / "LICENSE.shared"
        if set(previous) != set(hashes):
            raise RuntimeError("Unknown installation manifest")
    targets = set(paths.values()) | set(previous.values())
    for path in targets:
        if path not in previous.values() and path.exists():
            raise RuntimeError(f"Unmanaged file: {path}")
    if any(p.is_symlink() or p.parent.is_symlink() for p in [*targets, manifest]):
        raise RuntimeError("Refusing symlink destination")
    if operation == "install":
        if manifest.exists() or any(p.exists() for p in paths.values()):
            raise RuntimeError("Existing files. Review them before upgrading.")
    else:
        if not manifest.is_file():
            raise RuntimeError("Missing installation manifest")
        for name, path in previous.items():
            if hashlib.sha256(path.read_bytes()).hexdigest() != hashes[name]:
                raise RuntimeError(f"Local change, refusing to overwrite {path}")
    if not remove:
        rc = root / "etc/rc.local"
        if rc.exists() and any("x873" in row.lower() and not row.lstrip().startswith("#")
                               for row in rc.read_text(errors="replace").splitlines()):
            raise RuntimeError("Review legacy X873 entries in rc.local first")
    before = {p: p.read_bytes() if p.exists() else None for p in [*targets, manifest]}
    data = {} if remove else {p: (SOURCE / n).read_bytes() for n, p in paths.items()}
    if not remove:
        for obsolete in targets.difference(paths.values()):
            data[obsolete] = None
        data[manifest] = json.dumps({n: hashlib.sha256(data[p]).hexdigest()
                                     for n, p in paths.items()}).encode()

    def apply(values):
        for path, value in values.items():
            if value is None:
                path.unlink(missing_ok=True)
            else:
                put(path, value, 0o755 if path.name == "x873off" else 0o644)

    enabled = ctl("is-enabled", UNIT) if remove else False
    try:
        if remove:
            ctl("disable", UNIT)
        apply(dict.fromkeys(before) if remove else data)
        ctl("daemon-reload")
    except Exception:
        apply(before)
        ctl("daemon-reload")
        if enabled:
            ctl("enable", UNIT)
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
    def control(*args):
        if args[0] == "is-enabled":
            return subprocess.run([systemctl, *args], capture_output=True).returncode == 0
        subprocess.run([systemctl, *args], check=True)

    if operation != "uninstall":
        subprocess.run(["/bin/bash", str(SOURCE / "x873-power.sh"), "check"], check=True)
    deploy(Path("/"), operation, control)
    print(operation, "complete.")
