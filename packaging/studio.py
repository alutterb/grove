#!/usr/bin/env python3
"""Build self-contained, offline Grove Studio ZIPs from verified local files.

No network access, signing keys or third-party Python packages required.
See docs/INSTALL.md for release sources and command lines.
"""
import argparse
import hashlib
import json
from pathlib import Path, PurePosixPath
import stat
import tempfile
import zipfile

HERE = Path(__file__).resolve().parent
ROOT = HERE.parent
TITLE = "Grove Studio CP10"
# Official release SHA-256 digests from the 4.8-stable GitHub release API.
# Each template digest refers to the unmodified release executable.
HOSTS = {
    "Linux": ("Linux", "linux.x86_64", "df6cc1aa1dab73ae61bfe9607a4cbcd8e9d8312f1c2792bc7234c2c3bb3b8893",
              "linux_release.x86_64", "b82e14a8372e07ac58abf333459175bbe2c156e2c66258390dcc7adb4900a535"),
    "Windows": ("Windows", "win64.exe", "a7e86c1dcbf8a1846f5f26c3d35a2bdd222459b5fc74c52f13f4422941e38001",
                "windows_release_x86_64.exe", "582330ed96d4981bc408e6db5cf2c46033c5e46c43254f229a6ab1ee1711f9eb"),
    "Mac-Apple-Silicon": ("macOS", "macos.arm64", "dfeed8673bc0795672fd895cec7ec0b0a7fe11185b1bff75cfe9883af6f1868a",
                          "godot_macos_release.arm64", "6daf29e72ac0d77c2125573208bbf5e65692dcad419b9f6293208bb897f9d782"),
    "Mac-Intel": ("macOS", "macos.x86_64", "257f25b6b488a922db01ada7bb417284d77b8655cde27bb7f52a2835db39fdde",
                  "godot_macos_release.x86_64", "ed7a129d338004cfd5e1a30ad3e062c88ed546ee59595a394d596d827362d406")
}
LINUX_BINARY = "282e94c68452b889e85f8ce42bc08ddc3bab8fce0633c567ddd4856c02e1942a"
NOTICES = ("LICENSE", "THIRD_PARTY_NOTICES.txt")


def digest(data):
    return hashlib.sha256(data).hexdigest()


def verified(path, expected):
    if digest(path.read_bytes()) != expected:
        raise ValueError(f"Unexpected SHA-256 for {path}")
    return path


def project_files():
    # Include only the authoring environment. Start from a clean release tree.
    paths = {ROOT / name for name in [
        *NOTICES, "README.md", "SUPPORT.md", "SECURITY.md", "CONTRIBUTING.md", "CODE_OF_CONDUCT.md",
        "main.tscn", "studio.tscn", "project.godot", "grove.agents.json",
        "world/game.json", "world/checks.txt", "docs/checkpoints.json",
        "docs/CP10-Guide.html", "docs/PHRASES.md", "docs/INSTALL.md",
        "imports/.gdignore", "tools/semantic/LICENSE.txt",
    ]}
    for tree in ["runtime", "addons/grove", "voice", "examples", "tools", "imports/Filigree"]:
        for file in (ROOT / tree).rglob("*"):
            if any(p in {".godot", "node_modules", "__pycache__", ".DS_Store"} for p in file.parts):
                continue
            if file.is_symlink():
                raise ValueError(f"Refusing symlink {file}")
            if file.is_file() and file.suffix not in {".import", ".bak", ".pck", ".pyc", ".gguf", ".grove-tmp"}:
                paths.add(file)
    paths.update((ROOT / "docs").glob("*.md"))
    for extra in ("PLAYTEST.html", "PLAYTEST_NOTES.txt"):
        if (ROOT / "docs" / extra).is_file():
            paths.add(ROOT / "docs" / extra)
    world = json.loads((ROOT / "world/game.json").read_bytes())
    if world["props"] or world["actors"] or world["title"] != "Untitled":
        raise ValueError("Start from the clean release tree, not a personal project")
    return sorted(paths)


def write(z, name, data, execute=False):
    if "\\" in name or PurePosixPath(name).is_absolute() or ".." in PurePosixPath(name).parts:
        raise ValueError(name)
    item = zipfile.ZipInfo(f"{TITLE}/{name}", date_time=(2026, 12, 19, 0, 0, 0))
    item.create_system = 3
    item.external_attr = (stat.S_IFREG | (0o755 if execute else 0o644)) << 16
    z.writestr(item, data, compress_type=zipfile.ZIP_DEFLATED, compresslevel=5)


def build(args, host):
    platform, slug, checksum, template, template_sum = HOSTS[host]
    base = "Godot_v4.8-stable_" + slug
    player = verified(args.templates / template, template_sum)
    binary = "Godot.app/Contents/MacOS/Godot" if platform == "macOS" else base
    editor = "Engine/" + binary
    files = {}
    launch = "Open Grove Studio." + {"Linux":"sh", "Windows":"cmd", "macOS":"command"}[platform]
    out = args.output / f"Grove-Studio-CP10-{host}.zip"
    if out.exists():
        raise FileExistsError(f"Choose a fresh directory, {out} already exists")
    with tempfile.TemporaryDirectory(dir=args.output) as stage:
        temp = Path(stage) / out.name
        with zipfile.ZipFile(temp, "w") as z:
            def include(name, data, execute=False):
                if name in files:
                    raise ValueError(f"Duplicate entry {name}")
                files[name] = digest(data)
                write(z, "Files/" + name, data, execute)
            if platform == "Windows":
                script = (HERE / "launch.cmd").read_text().replace("\n", "\r\n")
            else:
                script = (HERE / "launch.sh").read_text().replace("@EDITOR@", editor)
            write(z, launch, script.encode(), True)
            if platform == "Linux":
                first = """Describe a game under "Make a game". For the sample, open
   Project > Built-in world and tools, then
   Project > Help > Welcome guide."""
            else:
                first = """Choose Preview scene in the Studio guide. Apply & save to keep the
   design, or choose Open empty sky before previewing to start fresh."""
            guide = f"""{TITLE}   /   {host}

1. Extract this complete folder to a local drive.
2. Open "{launch}". Keep the Files folder beside it.
3. {first}
   In English, try this request and choose Preview, then Apply.

   Add a gold lantern named Beacon at (0, 0).

Use the desktop shortcut to reopen your project. The original launcher
opens that same project. Never edit the installation template in Files.

The Godot 4.8 editor and a matching game export template are included.
No account or administrator access needed. No model weights included.

Read Files/Project/docs/INSTALL.md for installation and backup details.
Open Files/Project/README.md in a text viewer or browser for a walkthrough.
"""
            write(z, "START HERE.txt", guide.encode())
            for notice in NOTICES:
                write(z, notice, (ROOT / notice).read_bytes())
            if platform == "Linux" and args.linux_editor:
                include(editor, verified(args.linux_editor, LINUX_BINARY).read_bytes(), True)
            else:
                archive = verified(args.editors / (base + ".zip"), checksum)
                with zipfile.ZipFile(archive) as upstream:
                    for item in upstream.infolist():
                        if item.is_dir():
                            continue
                        if stat.S_ISLNK(item.external_attr >> 16):
                            raise ValueError(f"Unexpected symlink in {archive}")
                        include("Engine/" + item.filename, upstream.read(item), bool(item.external_attr >> 16 & 0o111))
            if editor not in files:
                raise ValueError("Missing official Godot binary")
            include("Templates/" + template, player.read_bytes(), True)
            for path in project_files():
                include("Project/" + path.relative_to(ROOT).as_posix(), path.read_bytes(), bool(path.stat().st_mode & 0o111))
            include("grove.png", (HERE / "grove.png").read_bytes())
            write(z, "Files/install.gd", (HERE / "install.gd").read_bytes())
            manifest = {"platform":platform, "editor":editor, "template":template, "files":files}
            write(z, "Files/manifest.json", (json.dumps(manifest, indent=2, sort_keys=True) + "\n").encode())
        with zipfile.ZipFile(temp) as z:
            if z.testzip() is not None or len(set(z.namelist())) != len(z.namelist()):
                raise ValueError(f"Archive verification failed for {out.name}")
        temp.rename(out)
    print(json.dumps({"file":out.name, "bytes":out.stat().st_size, "sha256":digest(out.read_bytes()),
                      "editor":files[editor], "template":template_sum, "files":len(files)}), flush=True)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--editors", type=Path, required=True)
    parser.add_argument("--templates", type=Path, required=True)
    parser.add_argument("--output", type=Path, required=True)
    parser.add_argument("--linux-editor", type=Path, help="Use the exact extracted official Linux editor")
    parser.add_argument("--host", choices=HOSTS, action="append", help="Repeat for specific targets, default all four")
    args = parser.parse_args()
    args.output.mkdir(exist_ok=True, parents=True)
    for host in args.host or HOSTS:
        build(args, host)
