"""Prove that an intentional Godot failure can be captured and replayed safely."""
import json
from pathlib import Path
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
from verify import ROOT, stage, check

PROBE = """extends SceneTree
func _init():
    var f = FileAccess.open("res://world/game.json", FileAccess.WRITE)
    f.store_string("edited only in sandbox")
    f.close()
    print("intentional failure after a disposable world edit")
    quit(1)
"""


def main():
    with tempfile.TemporaryDirectory(prefix="grove-probe-") as folder:
        root = Path(folder)
        stage(ROOT, root)
        source = root / "tests/reproduction_probe_test.gd"
        source.write_text(PROBE, encoding="utf-8")
        original = (root / "world/game.json").read_bytes()

        def fail(filename, *options):
            run = subprocess.run([sys.executable, "tools/verify.py", *options, "--report", filename],
                                 cwd=root, capture_output=True, text=True, timeout=60)
            check(run.returncode == 1, f"Expected a failure. {run.stdout} {run.stderr}")
            data = json.loads((root / filename).read_text(encoding="utf-8"))
            check(not data["passed"], "Expected a failed run.")
            check((root / "world/game.json").read_bytes() == original, "The fixture was overwritten.")
            return data["results"][-1]

        first = fail("first.json", "--only", source.stem)
        check(first["test"] == source.stem and "intentional failure" in first["output"],
              "Probe did not run. " + first["output"])
        check(first["commands"][0]["exit"] == 1, "Missing child status.")
        second = fail("second.json", "--replay", "first.json")
        check(first == second, "The failure did not reproduce.")
        source.write_text(PROBE + "# next revision\n", encoding="utf-8")
        stale = fail("mismatch.json", "--replay", "first.json")
        check("Replay mismatch in source_sha256" in stale["output"] and not stale["commands"],
              "A different project was used for replay.")
        print("PASS replay checks • failure captured twice, world intact, changed source rejected")


if __name__ == "__main__":
    main()
