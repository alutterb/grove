"""Exercise two real pushes to a private bare Git host and recover the old failure."""
import argparse
from hashlib import sha256
import json
from pathlib import Path
import shutil
import signal
import subprocess
import sys
import tempfile
import time

sys.dont_write_bytecode = True
ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import git_ci
import verify

BAD = "Check the world.\nComplete Return Signal within 1 second.\n"
GOOD = "Check the world.\nComplete Return Signal within 60 seconds.\n"
PLAN = "examples/return_signal.plan.txt"
SCRIPTS = ["docs/measurements/git_ci_trial.py", "tools/git_ci.py", "tools/ci.py",
           "tools/verify.py", "tools/game_checks.gd", "addons/grove/game_checks.gd", PLAN]
BLANK = {"version": 1, "title": "Untitled", "start": "main", "spawn": [0, 7],
         "theme": {"mood": "neutral", "graphics": "standard", "voice": "neutral", "notes": ""},
         "zones": {"main": {"name": "Main", "style": "empty"}},
         **{k: {} for k in ("actors", "props", "enemies", "items", "factions", "quests", "dialogue")}}


def fingerprint(path):
    return sha256(path.read_bytes()).hexdigest()


def trial(tmp):
    tests = []
    host, author, store = tmp / "host.git", tmp / "author", tmp / "results"
    home = tmp / "home"
    home.mkdir()
    env = git_ci.isolated_env(home)
    env.update(GIT_AUTHOR_DATE="2026-12-19T12:00:00Z", GIT_COMMITTER_DATE="2026-12-19T12:00:00Z")

    def check(condition, name):
        if not condition:
            raise RuntimeError(name)
        tests.append(name)

    def execute(*args, cwd=tmp, expect=0, diagnostic=None):
        p = subprocess.run(args, cwd=cwd, env=env, capture_output=True, text=True, timeout=180)
        if p.returncode != expect:
            raise RuntimeError(f"{args[0]} exited {p.returncode}\n{p.stdout[-1000:]}\n{p.stderr[-1000:]}")
        if diagnostic and diagnostic not in p.stderr:
            raise RuntimeError(f"Expected {diagnostic} in {p.stderr[-500:]}")
        return p.stdout

    def git(*args):
        return git_ci.git(author, env, *args)

    def commit(text, message):
        suite.write_text(text, encoding="utf-8")
        git("add", "world/checks.txt")
        git("commit", "--quiet", "-m", message)
        return git("rev-parse", "HEAD")

    def wait_for(predicate, description):
        deadline = time.monotonic() + 150
        while not predicate():
            if worker.poll() is not None or time.monotonic() >= deadline:
                log = worker_log.read_text()
                for p in store.glob("game/.pending-*/console.log"):
                    log += "\n" + p.read_text(errors="replace")[-1000:]
                raise RuntimeError(f"Worker failed during {description}\n{log[-2500:]}")
            time.sleep(.1)

    def published(commit):
        path = store / "game/latest.json"
        return path.exists() and json.loads(path.read_bytes())["commit"] == commit

    def evidence(commit):
        folder = store / "game" / commit
        job = git_ci.read_job(folder)
        game = json.loads((folder / "report/game.json").read_bytes())
        check(job["commit"] == commit and job["detached"], "Clean detached checkout " + commit[:10])
        check(len(game["results"]) == 2 and game["results"][0]["passed"], "World validation " + commit[:10])
        job["route"] = game["results"][1]
        job["world_hash"] = game["world_hash"]
        return job

    engine = env.get("GODOT", "godot")
    report = {"format": 1, "git": execute("git", "--version").strip(),
              "engine": execute(engine, "--version").strip(),
              "scripts": {path: fingerprint(ROOT / path) for path in SCRIPTS}}
    execute("git", "init", "--quiet", "--bare", "--initial-branch=main", str(host))
    execute("git", "clone", "--quiet", "--no-local", str(host), str(author))
    git("config", "user.name", "Grove fixture")
    git("config", "user.email", "fixture@example.invalid")
    report["source_sha256"] = verify.stage(ROOT, author)
    for name in ["tools/ci.py", "tools/git_ci.py", ".gitignore"]:
        shutil.copyfile(ROOT / name, author / name)
    world, suite = author / "world/game.json", author / "world/checks.txt"
    world.write_text(json.dumps(BLANK))
    direct = (engine, "--headless", "--no-header", "--script", "tools/direct.gd", "--",
              "--mode", "plan", "--input", PLAN)
    proposal = json.loads(execute(*direct, cwd=author))
    check(not proposal["saved"] and json.loads(world.read_bytes()) == BLANK, "Read-only English preview")
    written = json.loads(execute(*direct, "--apply", proposal["preview"], cwd=author))
    check(written["saved"] and "return_signal" in json.loads(world.read_bytes())["goals"],
          "Approved example built in private clone")
    generated = fingerprint(world)
    git("add", ".")
    red = commit(BAD, "Impossible time limit")
    args = [sys.executable, str(ROOT / "tools/git_ci.py"), "--repo", str(host),
            "--results", str(store), "--game-only", "--poll-seconds", "0.25"]
    execute(*args, "--once", expect=2)
    check(not store.exists(), "No worker without explicit trust")
    args.append("--trust-main")
    hooks = {path.name: fingerprint(path) for path in (host / "hooks").glob("*") if path.is_file()}
    git("push", "--quiet", "origin", "main:refs/heads/main/draft")
    execute(*args, "--once", expect=2, diagnostic="No main branch yet")
    check(not (store / "game" / "latest.json").exists(), "Ignored similarly named branch")
    git("push", "--quiet", "origin", "--delete", "main/draft")
    worker_log = tmp / "worker.log"
    with worker_log.open("w") as log:
        worker = subprocess.Popen(args, cwd=tmp, env=env, stdout=log, stderr=subprocess.STDOUT)
        try:
            wait_for(lambda: "Watching refs/heads/main" in worker_log.read_text(), "startup")
            execute(*args, "--once", expect=2, diagnostic="Another worker owns this profile")
            check(worker.poll() is None, "Exclusive worker lock")
            # The worker must use the pushed snapshot, never this uncommitted correction.
            suite.write_text(GOOD)
            git("push", "--quiet", "origin", "main")
            wait_for(lambda: published(red), "first push")
            report["red"] = r = evidence(red)
            check(r["exit"] == 1 and not r["passed"] and r["failed_group"] == "game",
                  "Automatic failure from committed game checks")
            check(r["replay"] == "matched" and not r["route"]["passed"] and r["route"]["ticks"] == 60,
                  "Original one-second failure reproduced")
            check(suite.read_text() == GOOD and fingerprint(world) == generated, "Uncommitted author edit intact")
            red_folder = store / "game" / red
            prior = git_ci.digest(red_folder)
            # The trusted Git backup lives separately from the non-executable CI evidence.
            archive = tmp / "failing-inputs.bundle"
            git_ci.git(host, env, "bundle", "create", str(archive), git_ci.REF)
            archived = fingerprint(archive)
            green = commit(GOOD, "Allow the complete journey")
            check(git("diff", "--name-only", red, green) == "world/checks.txt", "Only the requested deadline changed")
            git("push", "--quiet", "origin", "main")
            wait_for(lambda: published(green), "second push")
            report["green"] = g = evidence(green)
            check(g["passed"] and g["exit"] == 0 and g["route"]["passed"] and 60 < g["route"]["ticks"] <= 3600,
                  "Worker continued after failure and verified the fix")
            check(g["world_hash"] == r["world_hash"] and bool(g["world_hash"]), "Same world in both playtests")
        finally:
            if worker.poll() is None:
                worker.send_signal(signal.SIGINT)
            worker.wait(timeout=15)
    log = worker_log.read_text().splitlines()
    check([row[8:] for row in log if row.startswith("Testing ")] == [red, green], "Two pushes, two builds")
    check(hooks == {p.name: fingerprint(p) for p in (host / "hooks").glob("*") if p.is_file()},
          "Existing Git hooks untouched")
    check("Testing " not in execute(*args, "--once"), "Restart retained published results")
    check(published(green) and git_ci.digest(red_folder) == prior, "Successful fix preserved the failure archive")
    # Restore the old commit in a separate checkout. The green author clone stays untouched.
    restore = tmp / "restore"
    check(archived == fingerprint(archive), "Separate code archive intact after the fix")
    execute("git", "clone", "--quiet", "--branch", "main", "--no-checkout", str(archive), str(restore))
    git_ci.git(restore, env, "checkout", "--quiet", "--detach", red)
    check(git_ci.git(restore, env, "rev-parse", "HEAD") == red and
          git_ci.git(restore, env, "rev-list", "--all") == red, "Recovered only failing commit from Git bundle")
    recovered = tmp / "recovered"
    execute(sys.executable, "tools/ci.py", "--replay", str(red_folder / "report"),
            "--output", str(recovered), cwd=restore)
    summary = json.loads((recovered / "summary.json").read_bytes())
    check(summary["replay"]["status"] == "matched" and summary["passed"] is False,
          "Restored archive reproduced the old failure after the fix")
    check(git_ci.digest(red_folder) == prior and git("rev-parse", "HEAD") == green and
          fingerprint(world) == generated and suite.read_text() == GOOD and not git("status", "--porcelain"),
          "Artifacts and corrected author checkout intact after replay")
    report.update(passed=True, checks=len(tests), assertions=tests, worker=log,
                  recovery={"archive": "git bundle", "archive_sha256": archived,
                            "status": summary["replay"]["status"], "commit": red, "preserved": True})
    return report


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, help="Create a JSON evidence file without overwriting")
    args = parser.parse_args()
    if args.report and args.report.exists():
        parser.error("Choose a new evidence filename.")
    with tempfile.TemporaryDirectory(prefix="grove-git-trial-") as temp:
        result = trial(Path(temp).resolve())
    if args.report:
        with args.report.open("x", encoding="utf-8") as file:
            json.dump(result, file, indent=2, ensure_ascii=False)
            file.write("\n")
    print(f"Git CI · {result['checks']} checks, 0 failures · failure, fix and archived replay")


if __name__ == "__main__":
    main()

