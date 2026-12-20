"""Validate the CP10 studies against their original inputs, independently of CP11."""
from hashlib import sha256
import json
from pathlib import Path
from shutil import copyfile
from tempfile import TemporaryDirectory
from unittest.mock import patch

import focus_benchmark
from verify import stage


def checkpoint10(docs):
    root = docs.parent
    archive = docs / "history/CP10"
    manifest = archive / "evidence.sha256"
    assert sha256(manifest.read_bytes()).hexdigest() == "0b883e6a53d0647b21a9f8684c75096b8c8286eeecdde9cc07d0af3522d6cc6b"
    for entry in manifest.read_text().splitlines():
        expected, name = entry.split("  ", 1)
        assert sha256((root / name).read_bytes()).hexdigest() == expected, name
    previous = json.loads((archive / "checks.json").read_bytes())
    assert previous["scale"] and previous["passed"] and all(r["passed"] for r in previous["results"])
    memory = json.loads((docs / "measurements/10-memory.json").read_bytes())

    # Only changed files need frozen copies. Keep the original stage() order,
    # so new tests and platform-dependent path sorting cannot alter this digest.
    with TemporaryDirectory(prefix="grove-cp10-") as folder:
        snapshot = Path(folder).resolve()
        digest = sha256()
        for name in (archive / "inputs.txt").read_text().splitlines():
            frozen = archive / (name + ".txt")
            source = frozen if frozen.is_file() else root / name
            data = source.read_bytes()
            digest.update(name.encode() + b"\0" + sha256(data).digest())
            target = snapshot / name
            target.parent.mkdir(parents=True, exist_ok=True)
            target.write_bytes(data)
        assert digest.hexdigest() == previous["source_sha256"], "A CP10 input changed. Archive its original bytes."

        # Run the original dependency, page, timing and memory checks on CP10.
        # The unchanged fixture is verified by copy_fixture() without duplicating it.
        for script in (focus_benchmark.PROBE, focus_benchmark.DRIVER):
            copyfile(root / script, snapshot / script)
        fixture = root / focus_benchmark.FIXTURE
        with patch.object(focus_benchmark, "ROOT", snapshot), patch.object(focus_benchmark, "FIXTURE", fixture):
            focus_benchmark.check_report(memory)
    return previous, memory


def current_source(docs, report):
    with TemporaryDirectory(prefix="grove-tracker-") as folder:
        actual = stage(docs.parent, Path(folder))
    assert actual == report["source_sha256"], "Run the scale suite again. docs/checks.json is stale."
