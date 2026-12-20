"""Watch main in one trusted, local bare Grove repository. See docs/GIT_CI.md."""
import argparse
import fcntl
import hashlib
import json
import math
import os
from pathlib import Path
import signal
import subprocess
import sys
import tempfile
import time

REF = "refs/heads/main"


def isolated_env(home):
    """Avoid forwarding the operator's Git settings, account tokens or game saves."""
    env = {k: os.environ[k] for k in ("PATH", "LANG", "LC_ALL", "GODOT") if k in os.environ}
    for key in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "TMPDIR"):
        env[key] = str(home)
    env.update(GIT_CONFIG_NOSYSTEM="1", GIT_ALLOW_PROTOCOL="file", GIT_TERMINAL_PROMPT="0",
               PYTHONDONTWRITEBYTECODE="1", PYTHONUTF8="1")
    return env


def git(where, env, *args):
    result = subprocess.run(["git", "-c", "core.hooksPath=/dev/null", *args], cwd=where,
                            env=env, stdout=subprocess.PIPE, text=True, check=True, timeout=120)
    return result.stdout.strip()


def digest(folder):
    """Fingerprint the published evidence without capturing the checkout."""
    h = hashlib.sha256()
    for path in sorted(folder.rglob("*")):
        if path.is_symlink():
            raise ValueError("The result contains a symbolic link.")
        if path.is_file() and path != folder / "job.json":
            h.update(path.relative_to(folder).as_posix().encode() + b"\0")
            h.update(hashlib.sha256(path.read_bytes()).digest())
    return h.hexdigest()


def read_job(folder):
    record = json.loads((folder / "job.json").read_bytes())
    if record["commit"] != folder.name or record["evidence_sha256"] != digest(folder):
        raise ValueError(f"Result changed for {folder.name}. Keep the original and inspect it.")
    return record


def run_ci(checkout, env, output, quick):
    script = checkout / "tools/ci.py"
    if not script.is_file() or script.resolve() != script:
        raise ValueError("Expected a tracked tools/ci.py in the trusted revision.")
    cmd = [sys.executable, "tools/ci.py", "--output", str(output / "report")]
    if quick:
        cmd.append("--game-only")
    with (output / "console.log").open("xb") as log:
        with subprocess.Popen(cmd, cwd=checkout, env=env, stdout=log, stderr=subprocess.STDOUT,
                              stdin=subprocess.DEVNULL, start_new_session=True) as child:
            try:
                code = child.wait(timeout=3600)
            except BaseException:
                if child.poll() is None:
                    os.killpg(child.pid, signal.SIGKILL)
                raise
    summary = json.loads((output / "report/summary.json").read_bytes())
    if code not in (0, 1) or summary["passed"] is not (code == 0):
        raise ValueError("The CI exit code and summary disagree.")
    return {"passed": summary["passed"], "exit": code, "failed_group": summary["failed_group"],
            "replay": summary["replay"]["status"], "source_sha256": summary["source_sha256"]}


def evaluate(repo, jobs, commit, quick):
    target = jobs / commit
    if target.is_symlink():
        raise ValueError("A job directory cannot be a symbolic link.")
    if target.exists():
        return read_job(target)
    print(f"Testing {commit}", flush=True)
    start = time.monotonic()
    # Temporary worktrees use neither the author's checkout nor the bare host as a working directory.
    with tempfile.TemporaryDirectory(prefix="grove-worker-") as tmp:
        base = Path(tmp).resolve()
        checkout = base / "project"
        home = base / "home"
        home.mkdir()
        env = isolated_env(home)
        fmt = git(repo, env, "rev-parse", "--show-object-format")
        git(base, env, "init", "--quiet", "--object-format=" + fmt, "project")
        git(checkout, env, "fetch", "--quiet", "--no-tags", "--depth=1", str(repo), commit)
        git(checkout, env, "checkout", "--quiet", "--detach", commit)
        if (git(checkout, env, "rev-parse", "HEAD") != commit or
                git(checkout, env, "rev-parse", "--abbrev-ref", "HEAD") != "HEAD" or
                git(checkout, env, "status", "--porcelain")):
            raise ValueError("Expected a clean detached checkout of the requested commit.")
        # Publish all evidence in one rename. A killed job leaves the prior completed result intact.
        pending = Path(tempfile.mkdtemp(prefix=".pending-", dir=jobs))
        try:
            record = run_ci(checkout, env, pending, quick)
            record.update(commit=commit, profile=jobs.name, detached=True,
                          elapsed_ms=round((time.monotonic() - start) * 1000),
                          evidence_sha256=digest(pending))
            (pending / "job.json").write_text(json.dumps(record, indent=2) + "\n")
            pending.rename(target)
        except BaseException:
            print(f"Unpublished job retained for diagnosis at {pending}", file=sys.stderr)
            raise
    return record


def watch(args, env):
    repo = args.repo.resolve(strict=True)
    results = args.results.resolve()
    if (not repo.is_dir() or not (repo / "HEAD").is_file() or
            git(repo, env, "rev-parse", "--is-bare-repository") != "true" or
            Path(git(repo, env, "rev-parse", "--absolute-git-dir")).resolve() != repo):
        raise ValueError("Choose the root of a local bare repository.")
    if repo == results or repo in results.parents or results in repo.parents:
        raise ValueError("Choose a separate output directory outside the repository.")
    jobs = results / ("game" if args.game_only else "full")
    jobs.mkdir(parents=True, exist_ok=True, mode=0o700)
    if jobs != jobs.resolve():
        raise ValueError("Choose an output profile directory without a symbolic link.")
    key = hashlib.sha256(os.fsencode(repo)).hexdigest()
    latest = jobs / "latest.json"
    with (jobs / ".worker.lock").open("a") as lock:
        try:
            fcntl.flock(lock, fcntl.LOCK_EX | fcntl.LOCK_NB)
        except BlockingIOError as exc:
            raise ValueError("Another worker owns this profile.") from exc
        owner = jobs / ".repository"
        if not owner.exists():
            owner.write_text(key)
        if owner.read_text() != key:
            raise ValueError("This results profile already belongs to another repository.")
        last = None
        if latest.exists():
            saved = json.loads(latest.read_bytes())
            last = saved["commit"]
            if len(last) not in (40, 64) or set(last) - set("0123456789abcdef"):
                raise ValueError("Invalid saved commit.")
            record = read_job(jobs / last)
            if record != saved:
                raise ValueError("The latest pointer does not match its stored result.")
        print(f"Watching {REF} · {jobs.name}", flush=True)
        while True:
            # A ref prefix can also match main/draft. Only the exact ref is trusted.
            refs = git(repo, env, "for-each-ref", "--format=%(refname) %(objectname)", REF)
            tip = dict(row.split(" ", 1) for row in refs.splitlines()).get(REF)
            if not tip:
                if args.once:
                    raise ValueError("No main branch yet.")
            elif tip != last:
                # Initial activation checks the tip. Later pushes also test intervening
                # first-parent commits, even if the worker was busy or restarted.
                if last is None:
                    queue = [tip]
                else:
                    queue = git(repo, env, "rev-list", "--reverse", "--first-parent",
                                tip, "^" + last).splitlines() or [tip]
                for commit in queue:
                    record = evaluate(repo, jobs, commit, args.game_only)
                    pointer = jobs / ".next"
                    pointer.write_text(json.dumps(record, indent=2) + "\n")
                    os.replace(pointer, latest)
                    last = commit
                    print(("PASS " if record["passed"] else "FAIL ") + commit, flush=True)
            if args.once:
                return int(not record["passed"])
            time.sleep(args.poll_seconds)


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--repo", required=True, type=Path, help="Local bare repository path")
    parser.add_argument("--results", required=True, type=Path, help="Separate directory for completed runs")
    parser.add_argument("--trust-main", action="store_true", required=True,
                        help="Allow every new main commit to execute as this operating-system user")
    parser.add_argument("--game-only", action="store_true", help="Only run the saved game checks")
    parser.add_argument("--once", action="store_true", help="Drain queued commits, then exit with the tip status")
    parser.add_argument("--poll-seconds", type=float, default=3.0)
    args = parser.parse_args()
    if not math.isfinite(args.poll_seconds) or not 0.1 <= args.poll_seconds <= 3600:
        parser.error("Poll every 0.1 to 3600 seconds.")
    os.umask(0o077)
    try:
        with tempfile.TemporaryDirectory(prefix="grove-monitor-") as home:
            return watch(args, isolated_env(home))
    except KeyboardInterrupt:
        return 130
    except (OSError, ValueError, subprocess.SubprocessError, KeyError, TypeError) as exc:
        print(f"Worker stopped · {exc}", file=sys.stderr)
        return 2


if __name__ == "__main__":
    sys.exit(main())

