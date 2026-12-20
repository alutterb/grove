#!/usr/bin/env python3
"""Run an offline Linux bundle in a temporary, isolated user profile."""
import argparse
import hashlib
import json
import os
from pathlib import Path
import shutil
import subprocess
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent


def require(ok, reason):
    if not ok:
        raise RuntimeError(reason)


def profile(base):
    home = base / "René 海 • Profile"
    (home / "Desktop").mkdir(parents=True)
    env = dict(os.environ)
    env.pop("GROVE_TEMPLATES", None)
    for key, path in [("HOME", home), ("XDG_DATA_HOME", home / "data"),
                      ("XDG_CONFIG_HOME", home / "config"), ("XDG_CACHE_HOME", home / "cache")]:
        path.mkdir(exist_ok=True)
        env[key] = str(path)
    (home / "config/user-dirs.dirs").write_text('XDG_DESKTOP_DIR="$HOME/Desktop"\n')
    return env, home


def execute(command, env, fail=False):
    result = subprocess.run(command, env=env, stdout=subprocess.PIPE, stderr=subprocess.STDOUT,
                            text=True, timeout=180)
    if (result.returncode != 0) != fail or "SCRIPT ERROR:" in result.stdout:
        raise RuntimeError(result.stdout)
    return result.stdout


def check(archive, work):
    env, home = profile(work)
    with zipfile.ZipFile(archive) as z:
        for item in z.infolist():
            path = Path(z.extract(item, work))
            if item.external_attr >> 16 & 0o111:
                path.chmod(0o755)
    source = work / "Grove Studio CP10"
    launch = [source / "Open Grove Studio.sh", "--install-only"]
    require("Preparing your personal copy" in execute(launch, env), "First installation failed")
    manifest = json.loads((source / "Files/manifest.json").read_text())
    folder = home / "data/Grove Studio/CP10"
    project = folder / "Project"
    for name, sha in manifest["files"].items():
        require(hashlib.sha256((folder / name).read_bytes()).hexdigest() == sha, name)
    require((home / "data/applications/grove-studio-cp10.desktop").is_file(), "Missing application entry")
    desktop = home / "Desktop/Grove Studio CP10.desktop"
    require(desktop.is_file() and os.access(desktop, os.X_OK), "Missing executable desktop shortcut")
    if shutil.which("desktop-file-validate"):
        execute(["desktop-file-validate", desktop], env)

    world = project / "world/game.json"
    revised = world.read_bytes() + b"\n"
    world.write_bytes(revised)
    desktop.write_text("Existing shortcut\n")
    require("Existing project preserved" in execute(launch, env), "Repeat install failed")
    require(world.read_bytes() == revised, "Relaunch replaced the edited world")
    require(desktop.read_text() == "Existing shortcut\n", "Relaunch replaced the shortcut")

    conflict, other = profile(work / "Other")
    folder2 = other / "data/Grove Studio/CP10"
    folder2.mkdir(parents=True)
    require("left untouched" in execute(launch, conflict, True), "Unrecognized directory accepted")
    require(not list(folder2.iterdir()), "Conflicting directory changed")
    folder2.rmdir()
    # Corrupt only the temporary test copy of a small file.
    (source / "Files/Project/LICENSE").write_text("invalid")
    require("checksum failed" in execute(launch, conflict, True), "Corrupt install accepted")
    require(not folder2.exists(), "Corrupt installation published")

    # The editor, the template and the final game must operate without the installer.
    shutil.rmtree(source)
    builds = work / "Game builds"
    builds.mkdir()
    editor = folder / manifest["editor"]
    report = execute([editor, "--headless", "--path", project, "--script",
                      HERE / "studio_smoke.gd", "--", builds], env)
    marker = "INSTALLED_EDITOR "
    info = json.loads(next(line[len(marker):] for line in report.splitlines() if line.startswith(marker)))
    require(Path(info["pack"]).is_file(), "Missing game pack")
    require(Path(info["launcher"]).is_file(), "Missing standalone binary")
    playback = execute([info["launcher"], "--headless", "--fixed-fps", "60", "--quit-after", "30"], env)
    require("ERROR:" not in playback and "Godot Engine v4.8.stable" in playback, playback)
    print(json.dumps({"archive": archive.name, "passed": True, "verified_installed_files": len(manifest["files"]),
                      "desktop": True, "application_menu": True, "unicode_profile": True,
                      "preserved_existing_project": True,
                      "preserved_existing_shortcut": True, "refused_unknown_folder": True,
                      "refused_modified_file": True, "editor_scene": "studio.tscn",
                      "exported": "Light Trial", "native_player_frames": 30}, indent=2))


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("archive", type=Path)
    args = parser.parse_args()
    with tempfile.TemporaryDirectory() as root:
        check(args.archive.resolve(), Path(root))
