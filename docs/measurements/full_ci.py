"""Exercise a trusted, detached full CI job from a fresh local main branch."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import git_ci
from verify import stage, check


def digest(p):
    return hashlib.sha256(p.read_bytes()).hexdigest()


def run(path):
    host = path / "host.git"
    author = path / "author"
    results = path / "results"
    home = path / "private"
    home.mkdir()
    env = git_ci.isolated_env(home)
    env.update(GIT_AUTHOR_DATE="2026-12-19T13:00:00Z", GIT_COMMITTER_DATE="2026-12-19T13:00:00Z")
    engine_source = stage(ROOT, author)
    # Never copy a designer's world. This fixture tests the shipped blank starting state.
    blank = {"version": 1, "title": "Untitled", "start": "main", "spawn": [0, 7],
             "theme": {"mood": "neutral", "graphics": "standard", "voice": "neutral", "notes": ""},
             "zones": {"main": {"name": "Main", "style": "empty"}},
             **{k: {} for k in ("actors", "props", "enemies", "items", "factions", "quests", "dialogue")}}
    (author / "world/game.json").write_text(json.dumps(blank))
    (author / "world/checks.txt").write_text("Check the world.\nKeep exactly 1 zone.\nKeep exactly 0 props.\n")
    scripts = ["tools/ci.py", "tools/git_ci.py", ".github/workflows/verify.yml"]
    for name in scripts:
        (author / name).parent.mkdir(parents=True, exist_ok=True)
        shutil.copyfile(ROOT / name, author / name)
    def git(*args):
        return git_ci.git(author, env, *args)
    git("init", "-q", "-b", "main")
    git("config", "user.name", "Grove fixture")
    git("config", "user.email", "fixture@example.invalid")
    git("add", ".")
    git("commit", "-qm", "Verify the blank project")
    commit = git("rev-parse", "HEAD")
    git("init", "-q", "--bare", "-b", "main", str(host))
    git("push", "-q", str(host), "main")
    status = subprocess.run([sys.executable, "tools/git_ci.py", "--repo", str(host), "--results", str(results),
                             "--trust-main", "--once"], env=env, cwd=author, timeout=3700)
    folder = results / "full" / commit
    if status.returncode:
        for p in results.glob("full/*/console.log"):
            print(p.read_text()[-1600:], file=sys.stderr)
        raise ValueError("Full job failed.")
    job = git_ci.read_job(folder)
    report = folder / "report"
    summary = json.loads((report / "summary.json").read_bytes())
    for name, expected in summary["reports"].items():
        check(digest(report / name) == expected, "Report bytes changed.")
    game = json.loads((report / "game.json").read_bytes())
    engine = json.loads((report / "engine.json").read_bytes())
    xml = ET.parse(report / "results.xml").getroot()
    check(summary["mode"] == "full" and summary["passed"] and job["passed"] and job["detached"], "Full job required.")
    check(engine["source_sha256"] == engine_source == summary["inputs"]["engine_source"], "Wrong source.")
    check(len(game["results"]) == 3 and game["passed"] and not engine["live_models"] and engine["scale"]
          and not engine["skipped"] and engine["passed"], "Incomplete result.")
    check(len(xml) == 3 + len(engine["results"]) and xml.get("failures") == "0", "Bad JUnit counts.")
    check(git("status", "--porcelain") == "", "Author files changed.")
    return dict(passed=True, engine=engine["engine"], source_sha256=engine_source, job=job, summary=summary,
                scripts={n: digest(ROOT / n) for n in scripts + ["docs/measurements/full_ci.py"]},
                game=game, groups=[g["test"] for g in engine["results"]], junit=len(xml))


if __name__ == "__main__":
    args = argparse.ArgumentParser(description=__doc__)
    args.add_argument("--report", required=True, type=Path)
    dest = args.parse_args().report
    check(not dest.exists(), "Select a new report file.")
    with tempfile.TemporaryDirectory(prefix="grove-main-") as temp:
        result = run(Path(temp).resolve())
    with dest.open("x", encoding="utf-8") as handle:
        json.dump(result, handle, indent=2, ensure_ascii=False)
        handle.write("\n")
    print("Passed", len(result["groups"]), "engine groups and", len(result["game"]["results"]), "game checks.")

