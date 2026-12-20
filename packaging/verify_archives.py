#!/usr/bin/env python3
"""Validate packaged releases against trusted source and original editor ZIPs.

Read-only. Reads ZIP entries in memory, never extracts or executes the release.
The automated result describes structure and content only.
"""
import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import plistlib
import stat
import zipfile

from studio import HOSTS, ROOT, HERE, TITLE, verified, digest, project_files


def require(condition, label):
    if not condition:
        raise ValueError(label)


def architecture(data, host):
    if host == "Linux":
        return data[:4] == b"\x7fELF" and data[4] == 2 and int.from_bytes(data[18:20], "little") == 62
    if host == "Windows":
        offset = int.from_bytes(data[60:64], "little")
        return data[:2] == b"MZ" and data[offset:offset+6] == b"PE\x00\x00\x64\x86"
    cpu = 0x100000C if host == "Mac-Apple-Silicon" else 0x1000007
    return data[:4] == b"\xcf\xfa\xed\xfe" and int.from_bytes(data[4:8], "little") == cpu


def validate(host, packages, editors):
    platform, suffix, upstream_sum, player, player_sum = HOSTS[host]
    archive = packages / f"Grove-Studio-CP10-{host}.zip"
    base = "Godot_v4.8-stable_" + suffix
    original = verified(editors / (base + ".zip"), upstream_sum)
    editor = "Engine/" + ("Godot.app/Contents/MacOS/Godot" if platform == "macOS" else base)
    template = "Templates/" + player
    ext = {"macOS": "command", "Windows": "cmd", "Linux": "sh"}[platform]
    launcher = "Open Grove Studio." + ext
    extras = {launcher, "START HERE.txt", "LICENSE", "THIRD_PARTY_NOTICES.txt",
              "Files/install.gd", "Files/manifest.json"}
    with zipfile.ZipFile(archive) as z, zipfile.ZipFile(original) as up:
        def read(path):
            return z.read(TITLE + "/" + path)

        entries = z.infolist()
        names = {e.filename for e in entries}
        require(len({n.casefold() for n in names}) == len(entries), "Duplicate entry")
        for e in entries:
            require(not stat.S_ISLNK(e.external_attr >> 16) and "\\" not in e.filename
                    and ".." not in PurePosixPath(e.filename).parts, e.filename)
        manifest = json.loads(read("Files/manifest.json"))
        require((manifest["platform"], manifest["editor"], manifest["template"]) ==
                (platform, editor, player), "Platform mismatch")
        expected = {"Project/" + p.relative_to(ROOT).as_posix(): digest(p.read_bytes())
                    for p in project_files()}
        expected["grove.png"] = digest((HERE / "grove.png").read_bytes())
        expected[template] = player_sum
        for item in up.infolist():
            if not item.is_dir():
                expected["Engine/" + item.filename] = digest(up.read(item))
        require(expected == manifest["files"], "Input manifest differs from trusted source")
        require(names == {TITLE + "/" + n for n in extras | {"Files/" + k for k in expected}},
                "Missing or unexpected ZIP entry")
        for name, sha in expected.items():
            data = read("Files/" + name)
            require(digest(data) == sha, name)
            if name in (editor, template):
                require(architecture(data, host), "Wrong CPU architecture in " + name)
        for item in ("LICENSE", "THIRD_PARTY_NOTICES.txt"):
            require(read(item) == (ROOT / item).read_bytes(), item)
        require(read("Files/install.gd") == (HERE / "install.gd").read_bytes(), "Installer mismatch")
        if platform == "Windows":
            script = (HERE / "launch.cmd").read_text().replace("\n", "\r\n")
        else:
            script = (HERE / "launch.sh").read_text().replace("@EDITOR@", editor)
            for name in (launcher, "Files/" + editor, "Files/" + template):
                require(z.getinfo(TITLE + "/" + name).external_attr >> 16 & 0o111, name)
        require(read(launcher) == script.encode(), "Launcher mismatch")
        require(launcher in read("START HERE.txt").decode(), "Missing startup instructions")
        if platform == "macOS":
            plist = plistlib.loads(read("Files/Engine/Godot.app/Contents/Info.plist"))
            require(plist["CFBundleExecutable"] == "Godot", "Invalid app metadata")
    with archive.open("rb") as f:
        final_sum = hashlib.file_digest(f, "sha256").hexdigest()
    return dict(host=host, sha256=final_sum, files=len(expected), archive=archive.name,
                structural_checks="passed", native_launch="not performed by this script")


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--packages", required=True, type=Path)
    parser.add_argument("--editors", required=True, type=Path)
    parser.add_argument("--host", action="append", choices=HOSTS)
    args = parser.parse_args()
    print(json.dumps([validate(h, args.packages, args.editors) for h in args.host or HOSTS], indent=2))
