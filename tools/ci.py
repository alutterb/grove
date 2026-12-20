"""Run the designer's checks, verify Grove, and reproduce the first failure.

The checkout supplies code. Artifacts are reports, never source files or commands.
"""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import signal
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

sys.dont_write_bytecode = True
from verify import ROOT, FAILURE, check, stage

FORMAT = "grove-ci-1"
MIB = 1024 * 1024
GAME = "game"
PAGE = re.compile(r"[0-9a-f]{64}")


def encode(value):
    return (json.dumps(value, ensure_ascii=False, indent=2, sort_keys=True, allow_nan=False) + "\n").encode()


def sha(data):
    return hashlib.sha256(data).hexdigest()


def store(path, data):
    raw = encode(data)
    path.write_bytes(raw)
    return sha(raw)


def read(path, limit=32 * MIB):
    check(not path.is_symlink() and path.is_file() and path.stat().st_size <= limit,
          f"Missing, linked or oversized file {path.name}.")
    return path.read_bytes()


def snapshot(dst):
    """Stage just the test sources, the saved game and its currently referenced pages."""
    for folder in ("tools", "addons", "runtime", "voice", "tests", "examples", "world", "docs"):
        check(not (ROOT / folder).is_symlink(), "Linked source directory.")
    engine = stage(ROOT, dst)
    # stage() supplies the engine's private example. Replace it only for game checks.
    game = ROOT / "world"
    dest = dst / "world"
    (dest / "game.json").unlink()
    manifest = {}
    def copy(name, limit):
        src = game / name
        if not src.exists() and not src.is_symlink():
            manifest[name] = None  # record a missing page so Godot can diagnose and repeat it
            return b""
        data = read(src, limit)
        manifest[name] = sha(data)
        target = dest / name
        target.parent.mkdir(exist_ok=True)
        target.write_bytes(data)
        return data
    raw = copy("game.json", 16 * MIB)
    copy("checks.txt", MIB)
    try:
        head = json.loads(raw)
    except (ValueError, UnicodeError, RecursionError):
        head = {}  # Godot will report the parse error
    if isinstance(head, dict) and head.get("format") == "grove-partitions-1":
        check(not (game / "game.json.parts").is_symlink(), "Linked game page directory.")
        remaining = 128 * MIB - len(raw)
        for table in ("catalog", "payloads"):
            entries = head.get(table)
            if not isinstance(entries, list):
                continue
            check(len(entries) <= 65536, "Page count exceeds the runtime limit.")
            for entry in entries:
                digest = entry.get("sha") if isinstance(entry, dict) else None
                if isinstance(digest, str) and PAGE.fullmatch(digest):
                    name = f"game.json.parts/{digest}.json"
                    if name not in manifest:
                        remaining -= len(copy(name, min(16 * MIB, remaining)))
    # Reject an edit during capture. No saves, history pages or credentials enter the artifact.
    for name, digest in manifest.items():
        src = game / name
        check((not src.exists() and not src.is_symlink()) if digest is None else sha(read(src)) == digest,
              "The game changed during capture. Retry on a stable revision.")
    return {"engine_source": engine, "ci": sha(read(ROOT / "tools/ci.py")),
            "world": manifest["game.json"], "checks": manifest["checks.txt"],
            "pages": len(manifest) - 2, "inputs": sha(encode(manifest))}


def version(binary):
    return subprocess.check_output([binary, "--version"], text=True, timeout=15).strip()


def invoke(directory, args, timeout):
    home = directory / "user"
    home.mkdir()
    env = dict(os.environ)
    for key in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
        env[key] = str(home)
    env["PYTHONDONTWRITEBYTECODE"] = "1"
    cmd = subprocess.Popen(args, cwd=directory / "project", env=env,
                           stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                           start_new_session=os.name == "posix")
    try:
        raw, _ = cmd.communicate(timeout=timeout)
    except subprocess.TimeoutExpired:
        if os.name == "posix":
            os.killpg(cmd.pid, signal.SIGKILL)
        else:
            cmd.kill()
        cmd.communicate()
        raise ValueError("Job exceeded its wall clock limit.")
    output = raw.decode("utf-8", errors="replace").replace(str(directory), "<isolated>")
    return cmd.returncode, output


def run_game(base, godot):
    with tempfile.TemporaryDirectory(prefix="grove-checks-") as tmp:
        run = Path(tmp).resolve()
        shutil.copytree(base, run / "project")
        status, log = invoke(run, [godot, "--headless", "--no-header", "--script",
                                  "tools/game_checks.gd"], 600)
    marker = "GROVE_CHECKS "
    lines = [line[len(marker):] for line in log.split("\n") if line.startswith(marker)]
    diagnostic = "\n".join(line for line in log.split("\n") if not line.startswith(marker))
    if len(lines) != 1 or FAILURE.search(diagnostic) or status not in (0, 1):
        return {"passed": False, "results": [], "error": f"Game check runner exited {status}.",
                "diagnostic": log[-2500:]}
    result = json.loads(lines[0])
    rows = result.get("results", [])
    check(isinstance(rows, list) and result.get("passed") is (status == 0),
          "Runner report and process exit disagree.")
    check(status or (rows and all(row["passed"] is True for row in rows)),
          "A passing game check needs successful assertions.")
    return result


def run_engine(base, godot, replay=None):
    with tempfile.TemporaryDirectory(prefix="grove-verify-") as tmp:
        run = Path(tmp).resolve()
        shutil.copytree(base, run / "project")
        args = [sys.executable, "tools/verify.py", "--engine", godot,
                "--report", str(run / "engine.json")]
        if replay is None:
            args.append("--scale")
        else:
            # Rebuild the invocation from the checkout's own group registry.
            store(run / "old.json", replay)
            args.extend(["--replay", str(run / "old.json")])
        status, _ = invoke(run, args, 2400)
        result = json.loads(read(run / "engine.json"))
    check(status in (0, 1) and result["passed"] is (status == 0) and result["results"],
          "Engine report did not finish.")
    if result["skipped"]:
        raise ValueError("Missing required engine test groups. Install Node.js and retry.")
    return result


def failed_row(report):
    return next((r for r in report["results"] if not r["passed"]), None)


def identity(group, report):
    if group == GAME:
        # Includes every assertion, world digest and physical trace.
        return sha(encode(report))
    row = failed_row(report)
    return sha(encode(row)) if row else None


def load_failure(folder, summary):
    """Treat report bytes as untrusted. No local command or path comes from the report."""
    old = json.loads(read(folder / "summary.json"))
    check(old.get("format") == FORMAT and old.get("passed") is False and old.get("failed_group"),
          "Replay requires a failed Grove CI report.")
    for k in ("source_sha256", "runtime", "inputs"):
        check(old[k] == summary[k], "Replay refused. Different " + k + ".")
    group = old["failed_group"]
    names = ["game.json"] if group == GAME else ["game.json", "engine.json"]
    for extra in ("replayed.json", "results.xml", "index.html"):
        check(sha(read(folder / extra)) == old["reports"][extra], "Changed report " + extra)
    docs = {}
    for filename in names:
        data = read(folder / filename)
        check(sha(data) == old["reports"][filename], "Changed report " + filename)
        docs[filename] = json.loads(data)
    original = docs[names[-1]]
    check(original["passed"] is False and old.get("failure_sha256") == identity(group, original),
          "Invalid failure fingerprint.")
    if group != GAME:
        check(docs["game.json"]["passed"] and not original.get("live_models") and
              failed_row(original)["test"] == group and original.get("scale") is True,
              "Unexpected engine group or settings.")
    return group, original, docs["game.json"]


def junit(path, game, engine, issue):
    tests = ET.Element("testsuite", name="Grove")
    def emit(suite, name, passed, reason):
        node = ET.SubElement(tests, "testcase", classname=suite, name=name)
        if not passed:
            ET.SubElement(node, "failure", message=reason[:250]).text = reason
    if issue:
        emit("setup", "CI runner", False, issue)
    if game:
        for row in game.get("results", []):
            emit("world", str(row["request"]), row["passed"], str(row.get("reason", "")))
        if not game["passed"] and not failed_row(game):
            emit("world", "Read project checks", False, game.get("error", "Cannot check game."))
    if engine:
        for row in engine["results"]:
            emit("engine", row["test"], row["passed"], row["output"][-3000:])
    tests.set("tests", str(len(tests)))
    tests.set("failures", str(len(tests.findall("./testcase/failure"))))
    body = ET.tostring(tests, encoding="unicode")
    path.write_text(re.sub(r"[\x00-\x08\x0b\x0c\x0e-\x1f\ufffe\uffff]", "", body), encoding="utf-8")


def present(folder, summary, game, engine):
    """A portable human report, no scripts, CDN or raw HTML from the game."""
    from html import escape
    def e(value):
        return escape(str(value))
    ok = summary["passed"]
    state = summary["replay"]["status"]
    label = {"matched": "The failure repeated exactly.", "different": "The second result differed.",
             "not_needed": "Checks passed.", "refused": "Replay refused.",
             "unavailable": "The run could not finish."}[state]
    if state == "matched" and summary["mode"] == "replay":
        label = "Reproduced the original failure."
    rows = []
    def add(name, passed, detail):
        rows.append(f'<section><b class="{"ok" if passed else "bad"}">{"PASS" if passed else "FAIL"}</b>'
                    f'<div><strong>{e(name)}</strong><div class="note">{e(detail)}</div></div></section>')
    if summary.get("error"):
        add("Setup", False, summary["error"])
    if game:
        if game.get("error"):
            add("Read the game checks", False, game["error"])
        for row in game.get("results", []):
            message = row.get("reason") or row.get("detail", "")
            if not row["passed"] and "ticks" in row:
                message += f' · {row["ticks"]} physics ticks · {row.get("meters", 0)} m'
            add(f'Line {row["line"]} · {row["request"]}', row["passed"], message)
    if engine:
        count = len(engine["results"])
        row = failed_row(engine)
        add(f'{count} engine groups run', engine["passed"],
            row["test"] + " · " + row["output"][-900:] if row else "All passed.")
    links = " &nbsp; ".join(f'<a href="{name}">{name}</a>' for name in summary["reports"])
    markup = """<!doctype html><html lang="en"><meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>Grove · Verification</title><style>
body{margin:0;background:#0d171d;color:#edf5f3;font:16px/1.55 system-ui,sans-serif}
main{max-width:780px;margin:auto;padding:clamp(16px,4vw,42px);overflow-wrap:anywhere}
header{display:flex;justify-content:space-between;gap:16px;color:#a2b9bb;font-size:12px;letter-spacing:.1em;border-bottom:1px solid #345054;padding-bottom:15px}
h1{font-size:clamp(25px,4vw,42px);line-height:1.16;letter-spacing:-.025em}
article{background:#14252c;border:1px solid #2d484e;border-radius:12px;margin:24px 0;overflow:hidden}
section{display:flex;gap:18px;padding:18px;border-bottom:1px solid #2d484e}
section:last-child{border:0}section>div{min-width:0}
b{font:600 13px/1.85 monospace}.ok,a{color:#89e3be}.bad{color:#ffb48b}
.note{color:#a6bec3;white-space:pre-wrap;margin-top:5px;font-size:14px}
footer{font-size:14px}code{font-size:13px}a{display:inline-block;padding:6px 0}
</style><main>"""
    guide = ""
    if state in ("matched", "different"):
        guide = """<p>To investigate, restore this revision and run the following from its project root.
Replace REPORT with this report directory and REPEAT with a new output directory.</p>
<code>python3 tools/ci.py --replay REPORT --output REPEAT</code>"""
    markup += f"""<header><b>GROVE &nbsp; / &nbsp; VERIFICATION</b><b>{e(summary["mode"].upper())}</b></header>
<h1>{label}</h1><p>Original verdict &nbsp; <b class="{'ok' if ok else 'bad'}">{'PASS' if ok else 'FAIL'}</b></p>
<article>{''.join(rows)}</article>{guide}
<footer><p class="note">Input fingerprint &nbsp; <code>{e(summary.get('source_sha256','unavailable'))}</code></p>
{links} &nbsp; <a href="summary.json">summary.json</a></footer></main></html>"""
    (folder / "index.html").write_text(markup, encoding="utf-8")



def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--output", type=Path, required=True, help="New directory for this run")
    p.add_argument("--engine", default=os.environ.get("GODOT", "godot"))
    mode = p.add_mutually_exclusive_group()
    mode.add_argument("--replay", type=Path, help="Read a previous failed report directory")
    mode.add_argument("--game-only", action="store_true", help="Run saved game checks without engine tests")
    args = p.parse_args()
    dest = args.output.resolve()
    if dest.exists() or args.output.is_symlink():
        p.error("Choose a new output directory. Existing results cannot be overwritten.")
    if any((ROOT / f) in dest.parents for f in ("world", "tests", "tools", "examples", "addons", "voice", "runtime")):
        p.error("Keep reports outside project input folders.")
    if args.replay and (args.replay.resolve() in dest.parents):
        p.error("Do not write inside a replay bundle.")
    dest.mkdir(parents=True, mode=0o700)
    summary = {"format": FORMAT, "passed": False, "failed_group": "", "reports": {},
               "mode": "replay" if args.replay else ("game" if args.game_only else "full"),
               "replay": {"status": "not_needed"}}
    game = engine = None
    try:
        godot = shutil.which(args.engine)
        check(godot, "Godot must be available. Set GODOT or use --engine.")
        godot = str(Path(godot).absolute())
        with tempfile.TemporaryDirectory(prefix="grove-ci-") as tmp:
            base = Path(tmp)
            summary["inputs"] = snapshot(base)
            summary["source_sha256"] = sha(encode(summary["inputs"]))
            node = shutil.which("node")
            summary["runtime"] = {"godot": version(godot), "node": version(node) if node else None,
                                  "system": platform.system(), "machine": platform.machine(),
                                  "python": platform.python_version()}
            reports = summary["reports"]
            if args.replay:
                group, original, game = load_failure(args.replay, summary)
                if group != GAME:
                    engine = original
            else:
                game = run_game(base, godot)
                if game["passed"] and not args.game_only:
                    check(node, "Full verification needs Node.js.")
                    print("Game checks passed. Running engine tests.", flush=True)
                    engine = run_engine(base, godot)
                group = GAME if not game["passed"] else (failed_row(engine)["test"]
                         if engine and not engine["passed"] else "")
                original = engine or game
            reports["game.json"] = store(dest / "game.json", game)
            if engine:
                reports["engine.json"] = store(dest / "engine.json", engine)
            summary["failed_group"] = group
            summary["game_checks"] = len(game.get("results", []))
            summary["engine_groups"] = len(engine["results"]) if engine else 0
            if not group:
                summary["passed"] = True
                return 0
            summary["failure_sha256"] = identity(group, original)
            repeated = run_game(base, godot) if group == GAME else run_engine(base, godot, original)
            reports["replayed.json"] = store(dest / "replayed.json", repeated)
            same = repeated["passed"] is False and identity(group, repeated) == summary["failure_sha256"]
            summary["replay"] = {"status": "matched" if same else "different",
                                 "passed_on_repeat": repeated["passed"]}
            return 0 if args.replay and same else 1
    except Exception as exc:
        summary["failed_group"] = "setup"
        summary["replay"] = {"status": "refused" if args.replay else "unavailable"}
        summary["error"] = str(exc).replace(str(ROOT), "<checkout>")[:600]
        return 2
    finally:
        junit(dest / "results.xml", game, engine, summary.get("error"))
        summary["reports"]["results.xml"] = sha(read(dest / "results.xml"))
        present(dest, summary, game, engine)
        summary["reports"]["index.html"] = sha(read(dest / "index.html"))
        store(dest / "summary.json", summary)
        print("Grove ·", "passed" if summary["passed"] else "failed", summary["failed_group"],
              "· replay", summary["replay"]["status"], summary.get("error", ""))
        if game and not summary.get("error"):
            for row in game.get("results", []):
                if not row["passed"]:
                    print("Check", row.get("line", "?"), str(row.get("reason", "")).replace("\n", " ")[:240])
            if game.get("error"):
                print("Game check:", str(game["error"]).replace("\n", " ")[:240])


if __name__ == "__main__":
    sys.exit(main())
