"""Run the three Studio exercises and play their exports in fresh Godot processes."""
import argparse
from hashlib import sha256
import json
import os
from pathlib import Path
import platform
import shutil
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
PILOT = ROOT / "docs/measurements/first_games_pilot.gd"
SCENARIOS = {
    "tin_orchard": ["singing"],
    "paper_moon": ["home", "sky"],
    "bell_sprint": ["winner"],
}


def check(condition, message):
    if not condition:
        raise SystemExit(message)


def load(path):
    report = json.loads(path.read_text(encoding="utf-8"))
    check(report.get("passed"), f"Inspect the failing run in {path}")
    return report


def digest(path):
    return sha256(path.read_bytes()).hexdigest()


def verify(opts, env):
    destination = opts.output.resolve()
    check(not destination.exists(), "Choose a new directory to keep existing files intact.")
    destination.parent.mkdir(parents=True, exist_ok=True)
    godot = shutil.which(opts.godot)
    check(godot, "Point --godot at the Godot 4.8 executable.")

    def launch(*args):
        proc = subprocess.run([godot, *args], cwd=ROOT, env=env, timeout=480,
                              stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                              text=True, errors="replace")
        print(proc.stdout, end="", flush=True)
        check(not proc.returncode and "SCRIPT ERROR" not in proc.stdout
              and "\nERROR:" not in proc.stdout, "Godot reported an error.")

    launch("--headless", "--fixed-fps", "60", "--script", "tests/first_games_test.gd",
           "--", "--first-games-out", str(destination))
    studio = load(destination / "studio.json")
    report = {"os": platform.system(), "studio": studio, "keyboard": [], "frames": [],
              "script_sha256": digest(PILOT)}
    check([game["id"] for game in studio["games"]] == list(SCENARIOS), "Missing game.")
    for game in studio["games"]:
        stem = game["id"]
        folder = destination / stem
        pack = folder / f"{stem}.pck"
        check(digest(pack) == game["pack_sha256"], f"{stem} changed after export.")
        play = ["--main-pack", str(pack), "--script", str(PILOT), "--"]
        for branch in SCENARIOS[stem]:
            output = folder / f"{branch}.json"
            launch("--headless", "--fixed-fps", "60", *play, str(output),
                   *(["--sky"] if branch == "sky" else []))
            trial = load(output)
            check(trial["game"] == game["title"] and trial["result"] == branch,
                  f"Unexpected outcome for {stem}.")
            report["keyboard"].append(trial)
        if opts.render:
            output = folder / "frames.json"
            launch("--audio-driver", "Dummy", "--resolution", "960x600",
                   *play, str(output), "--render", "--capture")
            profile = load(output)
            check(profile["game"] == game["title"] and profile["result"] == "sampled"
                  and profile["samples"] == len(profile["frame_us"]), "Incomplete frames.")
            report["frames"].append(profile)
    report["passed"] = True
    path = destination / "pilot.json"
    with path.open("x", encoding="utf-8") as file:
        json.dump(report, file, ensure_ascii=False, indent=2)
        file.write("\n")
    print(f"Passed 3 Studio runs, 4 keyboard runs and {len(report['frames'])} frame samples. See {path}")


def main():
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("output", type=Path, help="new folder for games, packs and evidence")
    parser.add_argument("--godot", default="godot", help="Godot 4.8 command or absolute path")
    parser.add_argument("--render", action="store_true", help="also test a live desktop display")
    opts = parser.parse_args()
    with tempfile.TemporaryDirectory(prefix="grove-first-games-") as folder:
        env = dict(os.environ)
        # Keep application settings and player logs out of normal home folders.
        if "XAUTHORITY" not in env and (Path.home() / ".Xauthority").is_file():
            env["XAUTHORITY"] = str(Path.home() / ".Xauthority")
        env.update(HOME=folder, XDG_DATA_HOME=folder, XDG_CONFIG_HOME=folder,
                   XDG_CACHE_HOME=folder, APPDATA=folder, LOCALAPPDATA=folder)
        verify(opts, env)


if __name__ == "__main__":
    main()
