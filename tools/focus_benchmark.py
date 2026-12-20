"""Compare full editing and focused editing in disposable headless Godot projects."""
import argparse
import datetime
import hashlib
import json
import os
from pathlib import Path
import platform
import re
import shutil
import statistics
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PROBE = "docs/measurements/focus_probe.gd"
DRIVER = "tools/focus_benchmark.py"
FIXTURE = "weather-trial/Weather-Archive.json"
MODES = ("full", "focused")
STAGES = {"baseline", "open", "select", "preview", "apply", "reopen"}
GDSCRIPT_DEPENDENCY = re.compile(rb'(?:preload|load)\("res://([^"]+\.(?:gd|gdshader))"\)')


def require(condition, message):
    if not condition:
        raise RuntimeError(message)


def digest(data):
    return hashlib.sha256(data).hexdigest()


def copy_code(project):
    """Copy only the two paths' shared script closure. Ignore the user's world."""
    pending = [PROBE, DRIVER, "project.godot"]
    hashes = {}
    while pending:
        name = pending.pop()
        if name in hashes:
            continue
        source = (ROOT / name).resolve()
        require(source.relative_to(ROOT).as_posix() == name, "Unexpected dependency path.")
        data = source.read_bytes()
        hashes[name] = digest(data)
        output = project / name
        output.parent.mkdir(parents=True, exist_ok=True)
        output.write_bytes(data)
        if name.endswith(".gd"):
            pending.extend(dep.decode("utf-8") for dep in GDSCRIPT_DEPENDENCY.findall(data))
    (project / ".focus-benchmark").touch()
    return hashes


def copy_fixture(project):
    """Verify the shipped manifest and every referenced blob before each trial."""
    source = ROOT / FIXTURE
    raw = source.read_bytes()
    root = json.loads(raw)
    require(root["format"] == "grove-partitions-1", "Expected a partitioned example.")
    target = project / "original" / source.name
    pages = target.with_suffix(".json.parts")
    pages.mkdir(parents=True)
    target.write_bytes(raw)
    total = len(raw)
    for entry in root["catalog"] + root["payloads"]:
        key = entry["sha"]
        require(re.fullmatch("[0-9a-f]{64}", key), "Unexpected page name.")
        data = (source.with_suffix(".json.parts") / (key + ".json")).read_bytes()
        require(len(data) == entry["bytes"] and digest(data) == key, "Corrupt example page.")
        (pages / (key + ".json")).write_bytes(data)
        total += len(data)
    shape = {"root_sha256": digest(raw), "bytes": total,
             "objects": sum(x["count"] for x in root["payloads"]),
             "zones": sum(x["count"] for x in root["catalog"] if x["table"] == "zones"),
             "payload_pages": len(root["payloads"])}
    require((shape["objects"], shape["zones"], shape["payload_pages"]) == (6241, 96, 385),
            "Use the 96-station Weather Archive included in the release.")
    return shape


def run_godot(engine, project, mode):
    with tempfile.TemporaryDirectory(dir=project.parent) as home:
        env = os.environ.copy()
        for key in ("HOME", "APPDATA", "LOCALAPPDATA", "USERPROFILE", "XDG_DATA_HOME",
                    "XDG_CONFIG_HOME", "XDG_CACHE_HOME", "TMPDIR", "TEMP", "TMP"):
            env[key] = home
        cmd = [engine, "--headless", "--no-header", "--script", PROBE, "--", mode]
        p = subprocess.run(cmd, env=env, cwd=project, stdout=subprocess.PIPE,
                           stderr=subprocess.STDOUT, encoding="utf-8", timeout=240)
        prefix = "FOCUS_MEASURE "
        lines = [line[len(prefix):] for line in p.stdout.splitlines() if line.startswith(prefix)]
        require(p.returncode == 0 and len(lines) == 1 and not re.search(
            r"SCRIPT ERROR|ERROR:|leaked at exit", p.stdout), mode + " failed\n" + p.stdout)
        result = json.loads(lines[0])
        if mode in MODES:
            require(result["mode"] == mode and set(result["phases"]) == STAGES,
                    "Incomplete measurement.")
            for row in result["phases"].values():
                require(row["ms"] >= 0 and row["peak_static_bytes"] >= row["static_bytes"] > 0,
                        "Use a Godot editor build with memory counters.")
                if platform.system() == "Linux":
                    require(row["peak_rss_bytes"] and row["rss_bytes"] and
                            row["peak_rss_bytes"] >= row["rss_bytes"] > 0,
                            "Missing or inconsistent Linux process memory counters.")
        return result


def phase_peak(row, field="peak_rss_bytes"):
    # A later VmHWM sample can be lower than an earlier one on some hosts.
    # Keep the largest observed value for each process before taking medians.
    samples = [phase[field] for phase in row["phases"].values()]
    return None if None in samples else max(samples)


def summarize(pairs):
    summary = {}
    for mode in MODES:
        def mid(phase, field):
            values = [phase_peak(r[mode], field) if phase is None else r[mode]["phases"][phase][field]
                      for r in pairs]
            return None if None in values else statistics.median(values)
        summary[mode] = {"peak_rss_bytes": mid(None, "peak_rss_bytes"),
                         "peak_static_bytes": mid(None, "peak_static_bytes"),
                         "baseline_rss_bytes": mid("baseline", "rss_bytes"),
                         "open_rss_bytes": mid("open", "rss_bytes"),
                         **{name + "_ms": mid(name, "ms") for name in sorted(STAGES - {"baseline"})}}
    full, focused = (summary[mode]["peak_rss_bytes"] for mode in MODES)
    summary["peak_reduction_percent"] = (round(100 * (1 - focused / full), 2)
                                          if full and focused else None)
    return summary


def check_report(report):
    """Validate measured evidence and its current source, without launching Godot."""
    require(report.get("passed") and report.get("format") == "grove-focus-memory-1",
            "Incomplete or unsupported memory report.")
    with tempfile.TemporaryDirectory(prefix="grove-check-memory-") as temp:
        project = Path(temp)
        require(copy_code(project) == report["scripts"], "The probe or an editor dependency changed.")
        require(copy_fixture(project) == report["fixture"], "The example changed.")
    require(len(report["pairs"]) == report["repetitions"] > 0, "Invalid number of pairs.")
    for n, pair in enumerate(report["pairs"]):
        require(pair["verified"] and pair["order"] == list(MODES if n % 2 == 0 else MODES[::-1]),
                "Unverified or misordered pair.")
        for mode in MODES:
            row = pair[mode]
            require(row["mode"] == mode and row["source_revision"] == report["fixture"]["root_sha256"]
                    and row["source_revision"] != row["revision"] and row["target"] == "gauge_047_00"
                    and row["request"] == "Color it red." and set(row["phases"]) == STAGES,
                    "Inconsistent workload.")
            for phase in row["phases"].values():
                require(phase["ms"] >= 0 and phase["peak_static_bytes"] >= phase["static_bytes"] > 0,
                        "Invalid phase measurement.")
                if report["platform"] == "Linux":
                    require(phase["peak_rss_bytes"] >= phase["rss_bytes"] > 0, "Invalid RSS measurement.")
        require(pair["full"]["fingerprint"] == pair["focused"]["fingerprint"],
                "Fingerprints differ.")
        phases, write = pair["focused"]["phases"], pair["focused"]["write"]
        require(phases["open"]["cache"]["reads"] == 0 and
                phases["select"]["cache"]["reads"] == phases["preview"]["cache"]["reads"] == 1
                and write["payload_reads"] == report["fixture"]["payload_pages"]
                and write["written_payload_pages"] == write["peak_pages"] == 1
                and write["reused_payload_pages"] + 1 == write["payload_reads"],
                "Unexpected object reads or writes.")
    b = report["browse"]
    require(b["visits"] == b["cache"]["reads"] == b["cache"]["hits"] == 96 and
            b["cache"]["evictions"] == 92 and b["cache"]["capacity"] == b["cache"]["peak"] == 4
            and b["phases"]["search"]["cache"]["reads"] == 0, "Invalid browsing counters.")
    require(report["summary"] == summarize(report["pairs"]), "Invalid report summary.")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--engine", default=os.environ.get("GODOT", "godot"))
    parser.add_argument("--repetitions", type=int, choices=range(1, 10), default=3)
    destination = parser.add_mutually_exclusive_group()
    destination.add_argument("--check", type=Path, help="Recompute a saved summary and check its inputs offline.")
    destination.add_argument("--report", type=Path, help="Optional new output file. Existing files are never replaced.")
    args = parser.parse_args()
    if args.check:
        report = json.loads(args.check.read_text(encoding="utf-8"))
        check_report(report)
        print("Verified source, fixture, workload, counters and medians.")
        return
    if args.report and (args.report.exists() or not args.report.parent.is_dir()):
        parser.error("Choose a new filename in an existing folder.")
    engine = str(Path(shutil.which(args.engine) or args.engine).resolve())
    report = {"format": "grove-focus-memory-1",
              "engine": subprocess.check_output([engine, "--version"], text=True).strip(),
              "platform": platform.system(), "architecture": platform.machine(),
              "start_utc": datetime.datetime.now(datetime.timezone.utc).isoformat(),
              "repetitions": args.repetitions, "pairs": []}
    with tempfile.TemporaryDirectory(prefix="grove-memory-") as temp:
        project = Path(temp) / "project"
        report["scripts"] = copy_code(project)
        report["fixture"] = copy_fixture(project)
        for n in range(args.repetitions):
            # Alternating order mitigates warm-cache bias. Copies use no hard links.
            order = MODES if n % 2 == 0 else MODES[::-1]
            pair = {"order": list(order)}
            for mode in order:
                shutil.copytree(project / "original", project / mode)
                row = pair[mode] = run_godot(engine, project, mode)
                require(row["source_revision"] == report["fixture"]["root_sha256"],
                        "New process did not start from the original revision.")
                peak = phase_peak(row)
                message = f"{peak / 2**20:.2f} MiB" if peak else "unavailable"
                print(f"Pair {n+1} · {mode} · peak RSS {message}", flush=True)
            check = run_godot(engine, project, "verify")
            require(check["verified"] and all(pair[mode]["fingerprint"] == check["fingerprint"]
                                               for mode in MODES), "Reopened world differs.")
            write = pair["focused"]["write"]
            require(write["payload_reads"] == report["fixture"]["payload_pages"] and
                    write["peak_pages"] == write["written_payload_pages"] == 1 and
                    write["reused_payload_pages"] == report["fixture"]["payload_pages"] - 1,
                    "Expected a complete serial payload check and one changed page.")
            pair["verified"] = True
            report["pairs"].append(pair)
            for mode in MODES:
                shutil.rmtree(project / mode)
        report["browse"] = run_godot(engine, project, "browse")
        require(all(digest((ROOT / name).read_bytes()) == value for name, value in report["scripts"].items()),
                "Benchmark inputs changed during the run. Repeat after edits finish.")
        require(digest((ROOT / FIXTURE).read_bytes()) == report["fixture"]["root_sha256"],
                "Example manifest changed. Rerun the benchmark.")
    report.update(passed=True, summary=summarize(report["pairs"]))
    check_report(report)
    print(json.dumps(report["summary"], indent=2))
    if args.report:
        with args.report.open("x", encoding="utf-8") as f:
            json.dump(report, f, indent=2, sort_keys=True)
            f.write("\n")


if __name__ == "__main__":
    main()
