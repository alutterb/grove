"""Exercise the CI entry point as a separate process on a private, hand-built project."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import shutil
import subprocess
import sys
import tempfile
import xml.etree.ElementTree as ET

HERE = Path(__file__).resolve()
ROOT = HERE.parents[2]
sys.dont_write_bytecode = True
sys.path.insert(0, str(ROOT / "tools"))
import verify

SUITE = """Check the world.
Expect a lantern named Dawn in Hall.
Keep at most 3 props.
"""
LAMP = {"kind": "lantern", "name": "Dawn", "pos": [0, 0], "zone": "main", "color": "#d9433c"}
PRIVATE = b"grove-review-unpublished-save-7320"
PROBE = b"grove-review-never-publish-this-backup"


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def snapshot(folder):
    return {p.relative_to(folder).as_posix(): digest(p) for p in folder.rglob("*") if p.is_file()}


def write(path, data):
    path.write_text(json.dumps(data, ensure_ascii=False) + "\n", encoding="utf-8")


def load(path):
    return json.loads(path.read_text(encoding="utf-8"))


def exhibition():
    return {"version": 1, "title": "First Light Study", "start": "main", "spawn": [0, 7],
            "theme": {"mood": "neutral", "graphics": "standard", "voice": "neutral", "notes": ""},
            "zones": {"main": {"name": "Hall", "style": "empty"}},
            "actors": {}, "props": {}, "enemies": {}, "items": {},
            "factions": {}, "quests": {}, "dialogue": {}}


class Review:
    def __init__(self, root):
        self.root = root
        self.project = root / "Studio test"
        self.source = verify.stage(ROOT, self.project)
        for rel in ("tools/ci.py", ".github/workflows/verify.yml"):
            dest = self.project / rel
            dest.parent.mkdir(parents=True, exist_ok=True)
            shutil.copyfile(ROOT / rel, dest)
        self.world = self.project / "world/game.json"
        self.suite = self.project / "world/checks.txt"
        self.suite.write_text(SUITE, encoding="utf-8")
        self.world.with_suffix(".json.bak").write_bytes(PROBE)
        self.home = root / "Private data"
        self.save = self.home / "GroveGodot/save.json"
        self.save.parent.mkdir(parents=True)
        self.save.write_bytes(PRIVATE)
        self.env = dict(os.environ, PYTHONDONTWRITEBYTECODE="1")
        for var in ("HOME", "USERPROFILE", "APPDATA", "LOCALAPPDATA",
                    "XDG_DATA_HOME", "XDG_CONFIG_HOME", "XDG_CACHE_HOME"):
            self.env[var] = str(self.home)
        self.godot = str(Path(shutil.which(os.environ.get("GODOT", "godot")) or "godot").absolute())
        self.engine = subprocess.check_output([self.godot, "--version"], text=True).strip()
        self.count = 0
        self.results = []

    def expect(self, condition, description):
        self.count += 1
        if not condition:
            raise ValueError(description)

    def invoke(self, label, expected, *, replay=None, target=None):
        path = target or self.root / label
        args = [sys.executable, "tools/ci.py", "--output", str(path)]
        args.extend(["--replay", str(replay)] if replay else ["--game-only"])
        files = snapshot(self.project)
        original = snapshot(replay) if replay else None
        run = subprocess.run(args, cwd=self.project, env=self.env, text=True,
                             stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=120)
        prefix = label + " · "
        self.expect(run.returncode == expected if expected is not None else run.returncode > 0,
                    prefix + "unexpected exit " + str(run.returncode) + " " + run.stdout[-420:])
        self.expect(files == snapshot(self.project), prefix + "modified working tree")
        self.expect(self.save.read_bytes() == PRIVATE, prefix + "modified save slot")
        if replay:
            self.expect(original == snapshot(replay), prefix + "modified previous result")
        if path.exists():
            persisted = b"\n".join(f.read_bytes() for f in path.rglob("*") if f.is_file())
            self.expect(PRIVATE not in persisted and PROBE not in persisted, prefix + "private material")
            self.expect(str(self.root).encode() not in persisted, prefix + "embedded test directory")
        row = {"case": label, "exit": run.returncode}
        self.results.append(row)
        if expected is None and replay:
            rejected = load(path / "summary.json")
            row["replay"] = rejected["replay"]["status"]
            self.expect(row["replay"] == "refused" and not rejected["passed"], prefix + "did not refuse")
            self.expect(not (path / "replayed.json").exists(), prefix + "unexpected replay")
        if expected is not None:
            summary = load(path / "summary.json")
            check = ET.parse(path / "results.xml").getroot()
            cases = check.findall("testcase")
            errors = check.findall("testcase/failure")
            self.expect(len(cases) == int(check.get("tests")) and cases, prefix + "invalid JUnit count")
            self.expect(len(errors) == int(check.get("failures")) and bool(errors) is (not summary["passed"]),
                        prefix + "JUnit differs from verdict")
            self.expect({"results.xml", "game.json", "index.html"} <= set(summary["reports"]),
                        prefix + "missing machine or human report")
            self.expect(all(digest(path / name) == sha for name, sha in summary["reports"].items()),
                        prefix + "result fingerprint mismatch")
            row.update(source=summary["source_sha256"], replay=summary["replay"]["status"])
            self.expect(len(row["source"]) == 64, prefix + "no source fingerprint")
            if not replay:
                self.expect(summary["passed"] is (expected == 0), prefix + "wrong verdict")
                self.expect(summary["failed_group"] == ("game" if expected else ""),
                            prefix + "wrong failure group")
            if expected == 1 or replay:
                self.expect(row["replay"] == "matched", prefix + "could not reproduce")
                self.expect((path / "game.json").read_bytes() == (path / "replayed.json").read_bytes()
                            and digest(path / "game.json") == summary["failure_sha256"],
                            prefix + "changed failed result")
                self.expect(not summary["passed"], prefix + "a reproduced failure became a pass")
            else:
                self.expect(row["replay"] == "not_needed", prefix + "unexpected replay")
        return path

    def partition(self):
        cmd = [self.godot, "--headless", "--no-header", "--fixed-fps", "60",
               "--script", "tools/direct.gd", "--", "--mode", "brief", "--text",
               "Enable world partitioning. Set partition size to 8 meters. Set the page budget to 64 KiB."]

        def direct(*extra):
            raw = subprocess.check_output(cmd + list(extra), cwd=self.project,
                                          env=self.env, timeout=60, text=True)
            return json.loads(raw)

        approval = direct()["preview"]
        self.expect(direct("--apply", approval)["saved"], "could not commit partitioned game")
        pages = self.world.with_suffix(".json.parts")
        entries = [pages / (row["sha"] + ".json") for row in load(self.world)["payloads"]]
        self.expect(len(entries) == 1 and b"Dawn" in entries[0].read_bytes(), "missing lantern page")
        return entries[0]

    def run(self):
        world = exhibition()
        write(self.world, world)
        red = self.invoke("missing lantern", 1)
        summary = load(red / "summary.json")
        failed = load(red / "game.json")
        rows = failed["results"]
        self.expect([r["passed"] for r in rows[:2]] == [True, False], "wrong failed instruction")
        self.expect(rows[1]["request"].rstrip(".") == SUITE.splitlines()[1].rstrip(".")
                    and "Dawn" in rows[1]["reason"] and "Hall" in rows[1]["reason"],
                    "wrong mismatch diagnosis")
        self.diagnostic = rows[1]["reason"]
        original = snapshot(red)
        self.invoke("replay saved failure", 0, replay=red)
        self.invoke("refuse overwrite", None, target=red)
        self.expect(snapshot(red) == original, "earlier evidence was overwritten")

        # A positive exit on its own is insufficient. The command must be ignored.
        forged = self.root / "changed diagnosis"
        shutil.copytree(red, forged)
        marker = self.root / "unwanted command"
        rows[1]["reason"] = "Unexpected tower"
        failed["commands"] = [{"argv": [sys.executable, "-c",
                               f"from pathlib import Path; Path({str(marker)!r}).touch()"]}]
        write(forged / "game.json", failed)
        self.invoke("refuse changed report", None, replay=forged)
        self.expect(not marker.exists(), "executed instructions from a report")
        truncated = self.root / "partial"
        shutil.copytree(red, truncated)
        (truncated / "game.json").write_bytes(b"{")
        self.invoke("refuse truncated report", None, replay=truncated)
        for artifact in ("results.xml", "replayed.json", "index.html"):
            altered = self.root / ("modified " + artifact)
            shutil.copytree(red, altered)
            # A trailing space leaves the content readable, so a parser alone cannot catch it.
            with (altered / artifact).open("ab") as stream:
                stream.write(b" ")
            self.invoke("refuse modified " + artifact, None, replay=altered)
        variant = self.root / "other runtime"
        shutil.copytree(red, variant)
        changed = load(variant / "summary.json")
        changed["runtime"]["godot"] += ".other"
        write(variant / "summary.json", changed)
        self.invoke("refuse different runtime", None, replay=variant)

        # A comment changes the source but leaves the outcome unchanged.
        script = self.project / "tools/game_checks.gd"
        source = script.read_bytes()
        script.write_bytes(source + b"\n# unseen revision\n")
        self.invoke("refuse different code", None, replay=red)
        script.write_bytes(source)
        self.suite.write_text(SUITE.replace("3 props", "4 props"), encoding="utf-8")
        self.invoke("refuse different instructions", None, replay=red)
        self.suite.write_text(SUITE, encoding="utf-8")
        world["props"]["lamp"] = LAMP
        write(self.world, world)
        self.invoke("refuse changed world", None, replay=red)
        green = self.invoke("restored lantern", 0)
        self.expect(all(x["passed"] for x in load(green / "game.json")["results"])
                    and len(load(green / "game.json")["results"]) == 3,
                    "did not run all three instructions on the repaired world")
        self.expect(load(green / "summary.json")["source_sha256"] != summary["source_sha256"],
                    "world revision absent from CI fingerprint")
        self.invoke("refuse successful bundle", None, replay=green)
        # A design label containing punctuation must reach both human and machine reports as text.
        label = "Dusk & Dawn <Study>"
        self.suite.write_text(SUITE.replace("Dawn", label), encoding="utf-8")
        captions = self.invoke("literal punctuation", 1)
        html = (captions / "index.html").read_text(encoding="utf-8")
        self.expect("Dusk &amp; Dawn &lt;Study&gt;" in html and label not in html, "HTML lost label")
        xml = ET.parse(captions / "results.xml")
        self.expect(label in xml.findall("testcase")[1].get("name"), "XML lost label")
        self.suite.write_text(SUITE + "Change the world to gold.\n", encoding="utf-8")
        self.invoke("unsupported request", 1)
        self.suite.unlink()
        self.invoke("missing suite", 1)
        self.suite.write_text(SUITE, encoding="utf-8")
        write(self.world, dict(world, start="absent"))
        self.invoke("invalid starting location", 1)
        write(self.world, world)
        page = self.partition()
        partition = self.invoke("partitioned game", 0)
        self.expect(load(partition / "summary.json")["inputs"]["pages"] >= 2, "missing page metadata")
        payload = page.read_bytes()
        page.unlink()
        missing = self.invoke("missing payload", 1)
        self.expect(load(missing / "game.json").get("error"), "missing page lacks a diagnostic")
        page.write_bytes(payload)
        repaired = self.invoke("repaired partition", 0)
        self.expect(load(partition / "summary.json")["source_sha256"]
                    == load(repaired / "summary.json")["source_sha256"]
                    != load(missing / "summary.json")["source_sha256"],
                    "payload loss or recovery did not affect source identity")
        self.expect(original == snapshot(red), "a later run changed the first report")
        return {"engine": self.engine, "source_sha256": self.source, "probe_sha256": digest(HERE),
                "ci_sha256": digest(self.project / "tools/ci.py"), "checks": self.count,
                "failures": 0, "diagnostic": self.diagnostic, "cases": self.results}


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--report", type=Path, help="New file for the audited result")
    options = parser.parse_args()
    if options.report and options.report.exists():
        parser.error("Keep the old report and choose a new filename.")
    with tempfile.TemporaryDirectory(prefix="grove-review-") as base:
        result = Review(Path(base).resolve()).run()
    if options.report:
        with options.report.open("x", encoding="utf-8") as output:
            json.dump(result, output, ensure_ascii=False, indent=2)
            output.write("\n")
    print(f'CI review · {len(result["cases"])} cases, {result["checks"]} checks, 0 failures')


if __name__ == "__main__":
    main()

