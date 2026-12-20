"""Check the High Line control runs and optionally the playable source files."""
import argparse
import hashlib
import json
import math
import re
from pathlib import Path

STATIONS = (("studio", "tunnel"), ("over", "revisit"), ("sun", "atrium"),
            ("inside", "passage"), ("lodge", "arches"), ("workshop", "under"))
SHAPE = {"props": 8481, "levels": 2329, "residents": 80, "pages": 3090}


def require(condition, message):
    if not condition:
        raise ValueError(message)


def read(path):
    return json.loads(path.read_bytes())


def digest(data):
    return hashlib.sha256(data).hexdigest()


def check_sources(folder, record):
    """Compare prompt batches, build report and all immutable pages."""
    require(read(folder / "High-Line.build.json") == record, "Different build report")
    require(digest((folder / "High-Line.pck").read_bytes()) == record["pack"], "Different pack")
    for entry in record["batches"]:
        file = entry["file"]
        require(re.fullmatch(r"High-Line\.txt|Streets/\d\d-(residents|avenue)\.txt", file), file)
        data = (folder / file).read_bytes()
        require(digest(data) == entry["sha256"], f"{file} differs from build")
        require(len(data.splitlines()) == entry["instructions"], f"Line count for {file}")
    manifest = (folder / "High-Line.json").read_bytes()
    require(digest(manifest) == record["manifest"], "Manifest differs from build")
    index = json.loads(manifest)
    require(len(index["payloads"]) == SHAPE["pages"], "Unexpected number of payload pages")
    actors = {}
    props = {}
    for page in index["catalog"] + index["payloads"]:
        sha = page["sha"]
        require(re.fullmatch(r"[0-9a-f]{64}", sha), "Invalid page key")
        data = (folder / "High-Line.json.parts" / f"{sha}.json").read_bytes()
        require(digest(data) == sha and len(data) == page["bytes"], f"Changed page {sha}")
        objects = json.loads(data)
        require(len(objects) == page["count"], f"Object count for {sha}")
        if page.get("table") == "actors":
            actors.update(objects)
        if "zone" in page:
            for key, prop in objects.items():
                cell = [math.floor(n / 8) for n in prop["pos"]]
                require(cell == [page["x"], page["z"]] and prop["zone"] == page["zone"], key)
                require(key not in props, f"Duplicate object {key}")
                props[key] = prop
    require(len(props) == SHAPE["props"], "Wrong object count")
    require(sum(p["kind"] == "level" for p in props.values()) == SHAPE["levels"], "Wrong level count")
    require(len(actors) == SHAPE["residents"] and all(a["patrol"] for a in actors.values()), "Patrols")


def near(a, b, tolerance):
    return math.dist([a[k] for k in "xyz"], [b[k] for k in "xyz"]) <= tolerance


def check_run(report, name, folder):
    def test(condition, label):
        require(condition, f"{name} · {label}")

    test(report["passed"] and not report["errors"] and report["checks"] >= 43, "checks")
    test(all(report["world"][k] == count for k, count in SHAPE.items()), "different workload")
    test(309 < report["meters"] < 311 and report["ticks"] > 6000, "distance and duration")
    test((report["draws"] > 0) == (name != "headless"), "rendering mode")
    run = report["stream"]
    test(run["distinct_cells"] == 23 and run["cell_changes"] == 38, "route")
    test(run["peak_mounts"] <= 8 and run["peak_mounted"] < 100, "mount budget")
    test(len(run["sessions"]) == 2, "stream restarted on load")
    test(all(s["stalls"] == 0 and s["evictions"] > 0 for s in run["sessions"]), "stream progress")
    pages = report["pages"]
    test(pages["peak"] <= 12 and pages["evictions"] > 0 and not pages["error"], "cache")
    support = report["support"]
    test(support["airborne_ticks"] == 0 and support["max_drift_m"] < 0.09, "continuous support")
    test(support["max_step_m"] < 0.09, "unexpected displacement")
    test(report["timings"]["cell_transition_ms"]["count"] == run["cell_changes"], "crossing samples")
    test([p["tick"] for p in report["trace"]] == list(range(0, report["ticks"] + 1, 60)), "sampling")
    actor = report["actor"]
    test(actor["remounted"] and actor["evicted"] != actor["returned"], "resident return")
    events = report["events"]
    test(len(events) == 29 and "end" in events, "missing station")
    for top, low in STATIONS:
        upper, lower = events[top], events[low]
        test(upper["tick"] < lower["tick"] and abs(upper["y"] - 4) < 0.05, top)
        test(abs(lower["y"]) < 0.05 and near(dict(upper, y=0), lower, 0.2), low)
    test(5.4 < report["rail_x"] < 5.88 and report["restore_jump_m"] > 5, "rail and reload")
    test(near(events["saved"], events["restored"], 0.07), "restored position")
    if name != "photos":
        test(not report["photos"], "capture overhead in timing pass")
        return
    frames = report["photos"]
    test(len(frames) == len(events) and {f["event"] for f in frames} == set(events), "photo set")
    for i, frame in enumerate(frames):
        tag = frame["event"]
        file = frame["file"]
        test(re.fullmatch(r"[a-z]+", tag) and file == f"{i:02d}-{tag}.webp", file)
        # Each mark starts from rest before physics. A ten-Hz frame may finish
        # up to six steps later. Bound the shift by the controller's 31 m/s²
        # acceleration, a 1:2 slope and 3 mm of rounding/contact tolerance.
        steps = 1 + frame["tick"] - events[tag]["tick"]
        test(1 <= steps <= 6 and frame["draw"] == events[tag]["draw"], f"frame time at {tag}")
        bound = 31 * steps * (steps + 1) / (2 * 60**2) * math.sqrt(1.25) + 0.003
        test(near(frame, events[tag], bound), f"frame position at {tag}")
        data = (folder / file).read_bytes()
        test(data[:4] == b"RIFF" and data[8:12] == b"WEBP" and len(data) > 1024, file)
        test(int.from_bytes(data[4:8], "little") + 8 == len(data), f"truncated {file}")


def main():
    cli = argparse.ArgumentParser(description=__doc__)
    cli.add_argument("--reports", type=Path, default=Path(__file__).with_name("08-district"))
    cli.add_argument("--sample", type=Path, help="Folder containing High-Line.pck and source")
    cli.add_argument("--headless-only", action="store_true")
    args = cli.parse_args()
    build = read(args.reports / "build.json")
    require(len(build["batches"]) == 14 and build["reopened"], "Missing build step")
    require(build["instructions"] == sum(b["instructions"] for b in build["batches"]) == 12517,
            "Wrong instruction count")
    trial = read(args.reports / "edit.json")
    require(trial["passed"] and trial["source"] == build["manifest"], "Wrong edit source")
    require(trial["checked_props"] == SHAPE["props"], "Incomplete world comparison")
    edits = trial["edits"]
    require([e["id"] for e in edits] == ["salon0", "sconce0"], "Unexpected edit targets")
    for edit in edits:
        writer = edit["writer"]
        require(edit["lens"]["reads"] == 1 and writer["affected_cells"] == 1, "Edit scope")
        require(writer["written_payload_pages"] == 1 and writer["reused_payload_pages"] == 3089,
                "Edit page counts")
    revisions = [e["revision"] for e in edits]
    require(len(set(revisions + [trial["source"]])) == 3, "Missing edit revision")
    require(trial["undo"] == [revisions[0], trial["source"]] and trial["redo"] == revisions,
            "History diverged")
    if args.sample:
        check_sources(args.sample, build)
    first = None
    for mode in (["headless"] if args.headless_only else ["headless", "rendered", "photos"]):
        report = read(args.reports / (mode + ".json"))
        check_run(report, mode, args.reports)
        if first:
            require(report["world"] == first["world"], f"{mode} used a different world")
            for event, expected in first["events"].items():
                require(near(expected, report["events"][event], 0.1), f"{mode} drift at {event}")
        else:
            first = report
        print(mode, "·", report["meters"], "m ·", report["checks"], "checks · OK")


if __name__ == "__main__":
    main()
