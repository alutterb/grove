"""Run Grove's tests in a disposable project. Reports are data, never shell scripts."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import subprocess
import sys
import tempfile

ROOT = Path(__file__).resolve().parents[1]
FAILURE = re.compile(r"SCRIPT ERROR|(?:^|\n)ERROR:|Grove could not load|FAILED:")
LIVE_TESTS = {"plan_model_test", "planner_test", "model_test", "brief_test", "config_test", "production_test", "campaign_test", "specialists_test", "site_roles_test", "partition_language_test", "focus_english_test", "focus_plan_test", "rig_specialist_test", "atlas_specialist_test", "acting_specialist_test"}
# The sandbox groups launch multiple Godot imports, games or live views in sequence.
LONG_TESTS = {
    "partition_scale_test", "free_make_workflow_test", "free_make_finish_check_test",
    "free_make_resilience_test", "live_view_test",
}
FIXTURE = "examples/last_relay.json"
PACK = "build game pack"
PLAY = "play game pack"


def stage(source, destination):
    """Snapshot only test inputs. Keep user worlds, saves, weights and caches out."""
    paths = [source / path for path in (
        "project.godot", "LICENSE", "THIRD_PARTY_NOTICES.txt", "main.tscn", "studio.tscn", "grove.agents.json",
        "docs/measurements/05D-pages.json", "docs/history/CP05C/profile.gd.txt", "docs/measurements/avenue-llvmpipe.json", "docs/EXCHANGE.md", "docs/PHRASES.md", "docs/LIVING.md", "docs/SCRIPTS.md", "tools/verify.py", "tools/check_replay.py", "tools/semantic/build.py","tools/voice/align.py")]
    # Recovery opens an actual CP09 partitioned world, including its page store.
    legacy = source / "docs/measurements/09-demo/Lantern-Exchange.json"
    paths.append(legacy)
    paths.extend(legacy.with_suffix(".json.parts").glob("*.json"))
    for subdir in ("addons", "examples", "runtime", "tests", "tools", "voice"):
        for base, dirs, files in os.walk(source / subdir):
            dirs[:] = [d for d in dirs if d not in ("node_modules", "__pycache__", ".godot")]
            for filename in files:
                path = Path(base) / filename
                if path.suffix in {".gd", ".gdshader", ".tscn", ".tres", ".json", ".cfg", ".mjs", ".txt", ".brief", ".md", ".gvoice", ".gphones", ".glb"}:
                    paths.append(path)
    digest = hashlib.sha256()
    for path in sorted(paths):
        relative = path.relative_to(source)
        data = path.read_bytes()
        digest.update(relative.as_posix().encode() + b"\0" + hashlib.sha256(data).digest())
        target = destination / relative
        target.parent.mkdir(parents=True, exist_ok=True)
        target.write_bytes(data)
    # The ledger is display data, independent of the checks it records.
    ledger = source / "docs/checkpoints.json"
    if ledger.exists():
        shutil.copyfile(ledger, destination / "docs/checkpoints.json")
    (destination / "world").mkdir()
    shutil.copyfile(destination / FIXTURE, destination / "world/game.json")
    return digest.hexdigest()


def check(condition, reason):
    if not condition:
        raise ValueError(reason)


def script(name, flags=()):
    frames = [] if Path(name).stem in LIVE_TESTS else ["--fixed-fps", "60"]
    return ["godot", "--headless", "--no-header", *frames, "--script", name,
            *(["--", *flags] if flags else [])]


class Suite:
    def __init__(self, args):
        self.args = args
        self.report = {
            "format": 2, "engine": None, "node": None, "platform": platform.system(),
            "arch": platform.machine(), "python": platform.python_version(),
            "fixture_sha256": None, "source_sha256": None,
            "scale": args.scale, "live_models": args.live or [], "only": args.only,
            "passed": False, "results": [], "skipped": [],
        }
        self.executables = {"python": sys.executable, "godot": shutil.which(args.engine), "node": shutil.which("node")}

    def write_report(self):
        path = self.args.report
        if path:
            path.parent.mkdir(parents=True, exist_ok=True)
            with tempfile.NamedTemporaryFile("w", encoding="utf-8", dir=path.parent, delete=False) as f:
                json.dump(self.report, f, indent=2, ensure_ascii=False)
                f.write("\n")
            os.replace(f.name, path)

    def command(self, argv, *, cwd="project", timeout=90, marker=None, status=0):
        # Retain argument boundaries. Only substitute the local binary and temp folder.
        record = {"argv": argv, "cwd": cwd, "timeout": timeout, "expected_exit": status}
        self.current["commands"].append(record)
        try:
            proc = subprocess.run([self.executables[argv[0]], *argv[1:]], cwd=self.root / cwd,
                                  env=self.env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                                  timeout=timeout, encoding="utf-8", errors="replace")
        except subprocess.TimeoutExpired as exc:
            partial = exc.stdout or b""
            self.output.append(partial.decode("utf-8", errors="replace") if isinstance(partial, bytes) else partial)
            raise ValueError(f"Timed out after {timeout} seconds.") from exc
        record["exit"] = proc.returncode
        output = proc.stdout.strip()
        self.output.append(output)
        check(proc.returncode == status, f"Expected exit {status}, received {proc.returncode}.")
        check(not FAILURE.search(output), "Detected an engine or test error.")
        check(not marker or marker in output, f"Missing success marker {marker!r}.")
        return output

    def cli(self):
        target = self.project / "world/game.json"
        original = target.read_bytes()
        options = ["--select", "props.rations", "--text", "Give it a rusty metal texture"]

        def invoke(*extra, status=0):
            return json.loads(self.command(script("tools/direct.gd", options + list(extra)),
                                           status=status, timeout=45))

        result = invoke()
        check(result["saved"] is False and target.read_bytes() == original, "Preview wrote to the world.")
        check("error" in invoke("--apply", "mismatch", status=1) and target.read_bytes() == original,
              "Invalid hash was accepted or changed the world.")
        check(invoke("--apply", result["preview"])["saved"], "Approved edit did not commit.")
        updated = target.read_bytes()
        check(json.loads(updated)["props"]["rations"]["texture"] == "rust", "Texture was not changed.")
        check("error" in invoke("--apply", result["preview"], status=1) and target.read_bytes() == updated,
              "Stale replay was accepted or changed the world.")
        options = ["--select", "props.rations", "--prompt", "@texture Give it rust"]
        refused = invoke(status=1)
        check("no specialist named @texture" in refused["error"] and "prompt" not in refused, "An unknown @name became a prompt.")
        options = ["--select", "props.rations", "--prompt", "@Textures Give it rust"]
        named = invoke()
        check(named["role"] == "textures" and "@Textures" not in named["prompt"], "A capitalised @name did not call its specialist.")
        # Exercise the actual CLI with a fresh project. Use the editor's blank
        # layout, so a personal world is never read or touched.
        fresh = {"version":1, "title":"Untitled", "start":"main", "spawn":[0,7],
                 "theme":{"mood":"neutral","graphics":"standard","voice":"neutral","notes":""},
                 "zones":{"main":{"name":"Main","style":"empty"}},
                 **{k:{} for k in ("actors","props","enemies","items","factions","quests","dialogue")}}
        target.write_text(json.dumps(fresh))
        options = ["--mode","brief","--input","examples/salt_line.brief.txt"]
        preview = invoke()
        check(preview["design"]["repairs"] and "low_water.done" in preview["design"]["routes"], "Brief omitted route evidence.")
        check(invoke("--apply",preview["preview"])["saved"], "Brief not saved.")
        options = ["--text","Color Ada teal","--keep-saves","yes"]
        edit = invoke()
        check(invoke("--apply",edit["preview"])["saved"], "Upgrade was not saved.")
        check(len(json.loads(target.read_bytes())["migrations"])==1,"Approved compatibility link missing.")
        target.write_text(json.dumps(fresh))
        options = ["--mode","brief","--input","examples/tidewatch.brief.txt"]
        preview = invoke()
        check(invoke("--apply",preview["preview"])["saved"], "Streaming brief was not saved.")
        world = json.loads(target.read_bytes())
        check(world["simulation"]["streaming"]["enabled"] and not any(world["modules"].values()),
              "World lost simulation or enabled a game module.")
        options = ["--text", "Set clock rate to 4 minutes per second"]
        tuning = invoke()
        check(invoke("--apply",tuning["preview"])["saved"], "Tuning failed.")
        world["simulation"]["rate"] = 4
        check(json.loads(target.read_bytes()) == world, "A clock edit changed unrelated data.")
        self.command(script("tools/pack.gd", [str(self.root / "tidewatch.pck")]), marker="Created game pack")
        target.write_text(json.dumps(fresh))
        options = ["--mode", "plan", "--input", "examples/return_signal.plan.txt"]
        baseline = target.read_bytes()
        review = invoke()
        design = review["design"]["planning"]
        check(target.read_bytes()==baseline and not design["blocked"] and design["trials"][0]["passed"], "Plan did not rehearse a private preview.")
        check(invoke("--apply", review["preview"])["saved"], "Could not commit a tested plan.")
        written = target.read_bytes()
        options = ["--mode","plan","--text","Color Post blue. Test Return Signal within 1 second."]
        check(invoke("--apply",review["preview"],status=1)["design"]["blocked"] and target.read_bytes()==written,"Failed trial was writable.")
        self.output = ["Dry run, commit, stale rejection, three-zone brief repair, approved migration, clock tuning and playtest-gated revisions verified."]
        self.command(["godot", "--headless", "--no-header", "--main-pack", "tidewatch.pck",
                      "--quit-after", "12"], cwd=".")

    def pack(self):
        self.command(script("tools/pack.gd", [str(self.root / "test.pck")]), marker="Created game pack")
        payload = (self.root / "test.pck").read_bytes()
        check(b"grove.agents.json" not in payload and b"runtime/game.gd" in payload,
              "Pack contains editor configuration or lacks the runtime.")

    def exercise(self, name):
        if name == "rebuild":
            self.command(script("tools/rebuild.gd"), marker="operations")
        elif name == "encounter endurance":
            log = self.command(script("tests/encounter_test.gd", ["--soak"]), marker="0 failures", timeout=1200)
            check(log.count("Finished 90 exchanges · 108000 physics ticks")==2, "Both encounter runs must finish.")
        elif name == "regions":
            self.command(script("tests/scale_benchmark.gd"), marker="0 failures")
        elif name == "bridge":
            self.command(["node", "--test", "tools/bridge/bridge.test.mjs"])
        elif name == "replay":
            self.command(["python", "tools/check_replay.py"], marker="PASS replay checks")
        elif name == "disk_check":
            cfg = self.project / "addons/grove/plugin.cfg"
            cfg.write_text(cfg.read_text(encoding="utf-8").replace('script="plugin.gd"', 'script="../../tests/disk_check_probe.gd"'), encoding="utf-8")
            self.command(["godot", "--headless", "--no-header", "--editor"], marker="PASS disk_check: 1 checks")
        elif name in {"zone_view_test", "stage_delete_test"}:
            # An editor plugin test, run in the editor like disk_check.
            cfg = self.project / "addons/grove/plugin.cfg"
            cfg.write_text(cfg.read_text(encoding="utf-8").replace('script="plugin.gd"', f'script="../../tests/{name}.gd"'), encoding="utf-8")
            self.command(["godot", "--headless", "--no-header", "--editor"], marker=f"PASS {name}", timeout=180)
        elif name == "samples":
            self.command(script("tools/sample_packs.gd", [str(self.root)]), marker="Packed Relay Arena")
            for sample in ("Sun-Archive", "Relay-Arena", "Signal-Atlas", "Prism-Garden", "Ridge-House", "Sky-Post", "First-Light", "Glaze-Study", "Night-Signal"):
                log = self.command(["godot", "--headless", "--no-header", "--fixed-fps", "60",
                              "--main-pack", sample + ".pck", "--script", str(self.project / "tests/pack_probe.gd")],
                                   cwd=".", marker="Verified packed play " + sample.replace("-", " "))
                check("leaked at exit" not in log, f"{sample} did not release resources.")
        elif name == "cli":
            self.cli()
        elif name == PACK:
            self.pack()
        elif name == PLAY:
            if not (self.root / "test.pck").is_file():
                self.pack()
            self.command(["godot", "--headless", "--no-header", "--main-pack", "test.pck",
                          "--quit-after", "4"], cwd=".")
        else:
            flags = []
            if self.args.scale and name in {"graph_test", "hosted_build_test"}:
                flags = ["--large"]
            if self.args.live and name in LIVE_TESTS:
                flags = ["--live", *self.args.live]
            timeout = 1600 if flags else (300 if name in LONG_TESTS else 120)
            self.command(script(f"tests/{name}.gd", flags), marker="checks", timeout=timeout)

    def prepare(self):
        args = self.args
        report = self.report
        report["source_sha256"] = stage(ROOT, self.root / "baseline")
        report["fixture_sha256"] = hashlib.sha256((self.root / "baseline" / FIXTURE).read_bytes()).hexdigest()
        for name, binary in self.executables.items():
            if not binary or name == "python":
                continue
            self.executables[name] = str(Path(binary).absolute())
            result = subprocess.check_output([binary, "--version"], text=True, timeout=15).strip()
            report["engine" if name == "godot" else "node"] = result
        check(report["engine"], "Godot must be installed. Use --engine with its full path.")
        print("Grove", report["engine"], report["source_sha256"][:12])
        if args.replay:
            old = json.loads(args.replay.read_text(encoding="utf-8"))
            check(old.get("format") == 2, "Replay needs a Checkpoint 2 verification report.")
            rows = old["results"]
            if not args.only:
                args.only = next((row["test"] for row in rows if not row["passed"]), None)
            check(args.only and any(row["test"] == args.only for row in rows),
                  "Choose --only with a test recorded in this report.")
            for key in ["source_sha256", "engine"] + (["node"] if args.only == "bridge" else []):
                check(old[key] == report[key], f"Replay mismatch in {key}. Restore the tested version or use --only without --replay.")
            if args.only in LIVE_TESTS:
                check(old["live_models"] == report["live_models"],
                      "Repeat the original --live model names explicitly to replay a live test.")
            args.scale = report["scale"] = old["scale"] is True
            report["only"] = args.only
        tests = sorted(f.stem for f in (self.root / "baseline/tests").glob("*_test.gd"))
        groups = ["rebuild", *tests]
        if args.scale or args.only == "regions":
            groups.append("regions")
        if args.scale or args.only == "encounter endurance":
            groups.append("encounter endurance")
        if report["node"]:
            groups.append("bridge")
        else:
            report["skipped"].append("bridge")
            print("SKIP optional Node bridge")
        groups.extend(["disk_check", "samples", "cli", "replay", PACK, PLAY])
        if args.only:
            check(args.only in groups, f"Unknown or unavailable group {args.only!r}. Available groups: {', '.join(groups)}")
            return [args.only]
        return groups

    def run(self):
        self.current = {"test": "setup", "commands": []}
        self.output = []
        try:
            with tempfile.TemporaryDirectory(prefix="grove-") as tmp:
                self.root = Path(tmp).resolve()
                self.project = self.root / "project"
                groups = self.prepare()
                for name in groups:
                    self.current = {"test": name, "commands": []}
                    self.output = []
                    # Each group sees the same unedited fixture, including on a one-group replay.
                    shutil.copytree(self.root / "baseline", self.project)
                    home = self.root / "home"
                    home.mkdir()
                    self.env = dict(os.environ, GODOT=self.executables["godot"])
                    for key in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA", "XDG_DATA_HOME",
                                "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
                        self.env[key] = str(home)
                    self.exercise(name)
                    output = "\n".join(self.output).strip()
                    if name == PLAY:
                        output = "Game pack loaded in a clean working directory."
                    shutil.rmtree(self.project)
                    shutil.rmtree(home)
                    self.current.update(passed=True, output=output)
                    self.record()
                    print("PASS", name, output.splitlines()[-1][:185] if output else "", flush=True)
                self.report["passed"] = True
        except Exception as exc:
            output = "\n".join([*self.output, f"{type(exc).__name__}: {exc}"])
            self.current.update(passed=False, output=output)
            self.record()
            print("FAIL", self.current["test"], output, file=sys.stderr)
            return 1
        finally:
            self.write_report()
        print("Passed", len(self.report["results"]), "groups.")
        return 0

    def record(self):
        # Reports are portable and contain no temporary host paths.
        raw = json.dumps(self.current, ensure_ascii=False)
        if hasattr(self, "root"):
            raw = raw.replace(json.dumps(str(self.root), ensure_ascii=False)[1:-1], "<run>")
        self.report["results"].append(json.loads(raw))


def main():
    p = argparse.ArgumentParser(description=__doc__)
    p.add_argument("--engine", default=os.environ.get("GODOT", "godot"))
    p.add_argument("--scale", action="store_true", help="Include large synthetic worlds")
    p.add_argument("--report", type=Path, help="Write a JSON report even after a test failure")
    p.add_argument("--live", nargs=2, metavar=("WRITER", "ARTIST"), help="Opt in to a local GGUF bridge")
    p.add_argument("--only", help="Run one group, e.g. studio_test or 'play game pack'")
    p.add_argument("--replay", type=Path, help="Recreate one test from a previous JSON report")
    args = p.parse_args()
    if args.replay and args.report and args.report.resolve() == args.replay.resolve():
        p.error("Use a separate --report path to preserve the original replay evidence.")
    return Suite(args).run()


if __name__ == "__main__":
    sys.exit(main())
