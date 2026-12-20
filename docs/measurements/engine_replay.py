"""Introduce an off-by-one object budget defect in a disposable engine and reproduce it."""
from hashlib import sha256
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
from verify import stage, check

TEST = """extends SceneTree
const Checks = preload("res://addons/grove/game_checks.gd")
const Store = preload("res://addons/grove/workspace.gd")

func _initialize():
    call_deferred("run")

func run():
    var report = await Checks.run(root, Store.blank(), "Keep at most 0 props.")
    if not report.passed:
        printerr("Budget regression · an empty sky must fit a zero-prop budget.")
        quit(1)
        return
    print("Boundary · 1 checks, 0 failures")
    quit(0)
"""
GROUP = "000_boundary_test"


def fingerprint(file):
    return sha256(file.read_bytes()).hexdigest()


def trial(folder):
    project = folder / "project"
    source = stage(ROOT, project)
    shutil.copyfile(ROOT / "tools/ci.py", project / "tools/ci.py")
    (project / "world/checks.txt").write_text("Check the world.\n")
    (project / "tests" / (GROUP + ".gd")).write_text(TEST, encoding="utf-8")
    rules = project / "addons/grove/game_checks.gd"
    clean = rules.read_text(encoding="utf-8")
    check(clean.count("amount>c.limit") == 1, "Update the probe for changed budget syntax.")
    rules.write_text(clean.replace("amount>c.limit", "amount>=c.limit"), encoding="utf-8")

    def invoke(name, expected_exit, *extra):
        dest = folder / name
        r = subprocess.run([sys.executable, "tools/ci.py", "--output", str(dest), *extra],
                           cwd=project, capture_output=True, text=True, timeout=120)
        check(r.returncode == expected_exit, r.stdout[-600:] + r.stderr[-600:])
        return json.loads((dest / "summary.json").read_bytes())

    red = invoke("red", 1)
    check(red["failed_group"] == GROUP and red["replay"]["status"] == "matched",
          "Failed engine group was not isolated.")
    first = json.loads((folder / "red/engine.json").read_bytes())
    second = json.loads((folder / "red/replayed.json").read_bytes())
    row = first["results"][-1]
    check(row["test"] == GROUP and "Budget regression" in row["output"], "Unexpected diagnostic.")
    check(len(first["results"]) == 2 and second["results"] == [row], "Did not isolate one group.")
    replay = ("--replay", str(folder / "red"))
    later = invoke("again", 0, *replay)
    check(later["failure_sha256"] == red["failure_sha256"], "Wrong failure during manual replay.")
    rules.write_text(clean, encoding="utf-8")
    stale = invoke("changed", 2, *replay)
    check(stale["replay"]["status"] == "refused" and "source_sha256" in stale["error"],
          "Changed code allowed replay.")
    corrected = subprocess.run([sys.executable, "tools/verify.py", "--only", GROUP],
                               cwd=project, capture_output=True, text=True, timeout=120)
    check(corrected.returncode == 0 and "0 failures" in corrected.stdout, "Boundary fix failed.")
    return {"passed": True, "engine": first["engine"], "source_sha256": source,
            "probe_sha256": fingerprint(Path(__file__)), "ci_sha256": fingerprint(ROOT / "tools/ci.py"),
            "first": row, "first_groups": [r["test"] for r in first["results"]],
            "replayed_groups": [r["test"] for r in second["results"]],
            "automatic": red["replay"], "manual": later["replay"], "failure_sha256": red["failure_sha256"],
            "stale": stale["replay"], "after_fix": corrected.stdout.strip().splitlines()[-2:]}


if __name__ == "__main__":
    with tempfile.TemporaryDirectory(prefix="grove-boundary-") as path:
        print(json.dumps(trial(Path(path)), indent=2, ensure_ascii=False))

