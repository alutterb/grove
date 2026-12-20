"""Exercise local shell steps of the optional workflow. No account or network.
Requires PyYAML for this structural test, not to use the worker or Studio.
"""
import json
import os
from pathlib import Path
import subprocess
import sys
from tempfile import TemporaryDirectory
import yaml

sys.dont_write_bytecode = True
from ci_review import Review, ROOT, digest, exhibition, write, LAMP, load
from verify import check


def probe(tmp):
    workflow = ROOT / ".github/workflows/verify.yml"
    doc = yaml.load(workflow.read_text(), Loader=yaml.BaseLoader)
    job = doc["jobs"]["headless"]
    steps = job["steps"]
    check(set(doc["on"]) == {"push", "workflow_dispatch"} and
          doc["on"]["push"]["branches"] == ["main"] and "GROVE_ENABLE_CI" in job["if"] and
          "github.repository_owner" in job["if"], "Unexpected push permissions.")
    check(doc["permissions"] == {"contents": "read"} and
          steps[0]["with"]["persist-credentials"] == "false", "Unexpected repository access.")
    upload = steps[-1]
    check(upload["if"] == "always()" and upload["with"]["if-no-files-found"] == "error"
          and upload["with"]["path"] == "$" + "{{ runner.temp }}/grove-results/", "Lost artifact retention.")
    for step in steps:
        if "run" in step:
            subprocess.run(["bash", "-n"], input=step["run"], text=True, check=True)
    review = Review(tmp)
    summary_path = tmp / "job.md"
    env = dict(review.env, RUNNER_TEMP=str(tmp), GITHUB_STEP_SUMMARY=str(summary_path))
    check(digest(Path(review.godot)) in steps[1]["run"], "Tested engine changed.")
    def run(text, expected):
        cmd = subprocess.run(["bash", "-e", "-c", text], cwd=review.project, env=env,
                             text=True, stdout=subprocess.PIPE, stderr=subprocess.STDOUT, timeout=90)
        check(cmd.returncode == expected, cmd.stdout[-350:])
    post = steps[-2]["run"]
    run(post, 0)
    check("could not produce" in summary_path.read_text(), "Missing setup diagnostic.")
    world = exhibition()
    write(review.world, world)
    run(steps[-3]["run"], 1)
    run(post, 0)
    folder = tmp / "grove-results"
    summary = load(folder / "summary.json")
    check(summary["mode"] == "full" and summary["failed_group"] == "game"
          and summary["replay"]["status"] == "matched", "Failed game should stop the build.")
    check("Grove · Failed" in summary_path.read_text() and "Replay · matched" in summary_path.read_text(),
          "Missing failure summary.")
    check(all(digest(folder / name) == h for name, h in summary["reports"].items()), "Artifact mismatch.")
    folder.rename(tmp / "failed")
    world["props"]["lamp"] = LAMP
    write(review.world, world)
    review.invoke("grove-results", 0)
    run(post, 0)
    check("Grove · Passed" in summary_path.read_text(), "Missing passing status.")
    return dict(passed=True, source_sha256=review.source, engine=review.engine,
                scripts={key: digest(ROOT / key) for key in [".github/workflows/verify.yml", "tools/ci.py",
                         "docs/measurements/workflow_trial.py", "docs/measurements/ci_review.py"]},
                scope="Local shell only. Checkout, installation, remote scheduling and upload untested.",
                hosted=False, failure=summary["failure_sha256"], job_summary=summary_path.read_text())


if __name__ == "__main__":
    with TemporaryDirectory(prefix="grove-workflow-") as directory:
        print(json.dumps(probe(Path(directory)), ensure_ascii=False, indent=2))

