"""Observe two local models using two different notes and one unchanged request.

Example with a running Grove GGUF bridge:
    python3 docs/measurements/decision_models.py qwen15.gguf qwen.gguf
The study records every proposal, including omissions. It never applies model output.
"""
import json
from pathlib import Path
import subprocess
import sys
import tempfile
from hashlib import sha256

ROOT = Path(__file__).resolve().parents[2]
sys.path.insert(0, str(ROOT / "tools"))
import verify


def run(models):
    with tempfile.TemporaryDirectory() as tmp:
        root = Path(tmp)
        source = verify.stage(ROOT, root)
        game = root / "world/game.json"
        game.write_bytes((root / "examples/production/rain_organ.json").read_bytes())

        def direct(*args):
            result = subprocess.run(["godot", "--headless", "--no-header", "--script",
                                     "tools/direct.gd", "--", *args], cwd=tmp, capture_output=True,
                                    text=True, timeout=240)
            if result.stderr:
                print(result.stderr, file=sys.stderr)
            return json.loads(result.stdout)

        query = "Paint this lamp in our signal color."
        target = "props.pilot1"
        notes = []
        for verb, color, rgb in [("Remember","violet","#9944cc"),("Revise","orange","#ee7722")]:
            instruction = (f'{verb} decision pilot_color about {target}: "Our signal color is {color}, {rgb}. '
                           'Use this color whenever I ask for the signal color."')
            preview = direct("--text", instruction)
            applied = direct("--text", instruction, "--apply", preview["preview"])
            assert applied["saved"]
            original = game.read_bytes()
            context = direct("--select", target, "--prompt", query)
            assert rgb in context["prompt"]
            trials = []
            for name in models:
                plan = direct("--select", target, "--text", query, "--local", name)
                assert game.read_bytes() == original
                changes = plan.get("changes", [])
                trials.append(dict(model=name, error=plan.get("error"), changes=changes,
                                   matched=any(c.get("record")==target and c.get("field")=="color"
                                               and c.get("after")==rgb for c in changes)))
            notes.append(dict(instruction=instruction, requested=rgb, trials=trials))
        return dict(source_sha256=source, script_sha256=sha256(Path(__file__).read_bytes()).hexdigest(),
                    query=query, target=target, notes=notes)


if __name__ == "__main__":
    if len(sys.argv) < 2:
        raise SystemExit("Supply at least one installed local model name.")
    print(json.dumps(run(sys.argv[1:]), ensure_ascii=False, indent=2))
