"""Verify that the editor's physical routes also work in isolated CI."""
import json
import shutil
import subprocess
import sys
import tempfile
from pathlib import Path

HERE = Path(__file__).resolve().parent
ROOT = HERE.parents[1]
sys.path.insert(0, str(ROOT / "tools"))
from verify import stage


def main():
    with tempfile.TemporaryDirectory() as d:
        base = Path(d)
        project = base / "Grove"
        digest = stage(ROOT, project)
        shutil.copy2(ROOT / "tools/ci.py", project / "tools/ci.py")
        for title in ["Tides", "Kiln"]:
            world = project / "world"
            parts = world / "game.json.parts"
            if parts.exists():
                shutil.rmtree(parts)
            game = HERE / "08-games" / (title + ".json")
            shutil.copy2(game, world / "game.json")
            shutil.copytree(str(game) + ".parts", parts)
            key = title.lower()
            shutil.copy2(project / "examples/levels" / (key + ".checks.txt"), world / "checks.txt")
            out = base / key
            subprocess.run([sys.executable, "tools/ci.py", "--game-only", "--output", str(out)], cwd=project, check=True)
            summary = json.loads((out / "summary.json").read_bytes())
            assert summary["inputs"]["engine_source"] == digest
            report = json.loads((out / "game.json").read_bytes())
            assert report["passed"] and report["results"][-1]["kind"] == "walk"
            with (HERE / f"08-{key}-ci.json").open("x") as f:
                json.dump(dict(summary=summary, game=report), f, indent=2)


if __name__ == "__main__":
    main()
