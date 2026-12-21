"""Run the full offline scale suite with isolated project and home directories.

Uses the exact commands and assertions in verify.Suite. The default sequential
runner (verify.py --scale) remains the best option on smaller machines.
"""
import argparse
from concurrent.futures import ThreadPoolExecutor, as_completed
import json
import os
from pathlib import Path
import shutil
import tempfile
from verify import Suite, PLAY


def main():
    parser=argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--jobs", type=int, choices=range(1,9), default=3)
    parser.add_argument("--report", type=Path, required=True)
    parser.add_argument("--engine", default=os.environ.get("GODOT","godot"))
    args=parser.parse_args()
    args.scale, args.only, args.live, args.replay=True, None, None, None
    master=Suite(args)
    with tempfile.TemporaryDirectory(prefix="grove-scale-") as tmp:
        master.root=Path(tmp).resolve()
        names=master.prepare()
        records={}

        def run(name):
            task=Suite(args)
            task.executables=master.executables.copy()
            task.root=master.root/str(names.index(name))
            task.project=task.root/"project"
            task.current={"test":name, "commands":[]}
            task.output=[]
            task.env=dict(os.environ,GODOT=task.executables["godot"])
            home=task.root/"home"
            home.mkdir(parents=True)
            for key in ("HOME","USERPROFILE","APPDATA","LOCALAPPDATA","XDG_DATA_HOME","XDG_CONFIG_HOME","XDG_CACHE_HOME"):
                task.env[key]=str(home)
            try:
                shutil.copytree(master.root/"baseline", task.project)
                task.exercise(name)
                output="\n".join(task.output).strip()
                if name==PLAY:
                    output="Game pack loaded in a clean working directory."
                task.current.update(passed=True,output=output)
            except Exception as exc:
                task.current.update(passed=False,output="\n".join(task.output+[f"{type(exc).__name__}: {exc}"]))
            finally:
                task.record()
                shutil.rmtree(task.root)
            return task.report["results"][0]

        def record(row):
            records[row["test"]]=row
            print("PASS" if row["passed"] else "FAIL",len(records),"/",len(names),row["test"],flush=True)
            if not row["passed"]:
                print(row["output"][-1800:],flush=True)
            master.report["results"]=[records[n] for n in names if n in records]
            master.write_report()

        # The route check has a 400 ms deadline and is sensitive to CPU contention.
        solo="game_draft_size_test"
        record(run(solo))
        priority=["encounter endurance","partition_scale_test","levels_routes_test","cli","samples","graph_test"]
        with ThreadPoolExecutor(max_workers=args.jobs) as pool:
            pending=[pool.submit(run,name) for name in priority+[n for n in names if n != solo and n not in priority]]
            for done in as_completed(pending):
                record(done.result())
        assert set(records)==set(names)
        master.report["passed"]=all(row["passed"] for row in records.values())
        master.report["parallel_jobs"]=args.jobs
        master.write_report()
        return 0 if master.report["passed"] else 1


if __name__=="__main__":
    raise SystemExit(main())
