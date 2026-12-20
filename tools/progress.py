"""Rebuild the human-readable tracker from the checkpoint ledger. No dependencies."""
from html import escape as e
from pathlib import Path
from datetime import date
import json
import hashlib
import base64
from history_report import checkpoint10, current_source
docs=Path(__file__).resolve().parents[1]/"docs"
data=json.loads((docs/"checkpoints.json").read_text())
report=json.loads((docs/"history/CP07/checks.json").read_text())
release=json.loads((docs/"checks.json").read_text())
assert release["passed"] and release["scale"] and not release.get("only") and not release.get("skipped")
previous10,memory=checkpoint10(docs)
assert report["engine"]==previous10["engine"]==release["engine"]
prior_report=json.loads((docs/"history/CP05J/checks.json").read_text())
assert prior_report["passed"] and prior_report["source_sha256"]=="e12f898d2d93afe63d9993b4bf4254002537b0d4a89fd2eec582e03513b27bc9"
systems=data["systems"]
results={r["test"]:r for r in report["results"]}
render=json.loads((docs/"measurements/10-render.json").read_text())
assert render["engine"]==report["engine"]
assert render["probe_sha256"]==hashlib.sha256((docs/"measurements/occlusion.gd").read_bytes()).hexdigest()
assert set(render["results"])=={"occlusion","lod","terrain"}
for name,item in render["results"].items():
    assert item["passed"] and "0 failures" in item["output"] and "OpenGL API" in item["output"]
    results["render_"+name]=item
compat=json.loads((docs/"measurements/10-compatibility.json").read_text())
assert compat["passed"] and compat["engine"]==report["engine"] and compat["source_sha256"]==previous10["source_sha256"]
for name in ["docs/measurements/compatibility.gd","docs/measurements/compatibility_player.gd","tools/partition_compatibility.py"]:
    assert hashlib.sha256((docs.parent/name).read_bytes()).hexdigest()==compat["scripts"][name]
assert len(compat["results"])==len({r["name"] for r in compat["results"]})==14
assert {r["name"] for r in compat["results"] if r.get("interaction")}=={"sky_post","ridge_house","prism_garden","signal_atlas","sun_archive","relay_arena","first_light","glaze_study","night_signal"}
descriptions=[]
for row in compat["results"]:
    boot=row["boot"]
    assert row["title"]==boot["title"] and row["capacity"]==boot["capacity"] and 0<boot["peak"]<=boot["capacity"]
    assert len(row["fingerprint"])==64
    descriptions.append(f'{row["title"]} · {row["zones"]} zones · {row["props"]} props · peak {boot["peak"]} of {boot["capacity"]} pages at startup')
    if row.get("interaction"):descriptions.append(row["interaction"])
results["partition_compatibility"]={"passed":True,"output":"14 designs converted, reopened, compared and launched from fresh packs. Nine interactive probes passed.\n"+"\n".join(descriptions)}
from focus_benchmark import phase_peak
assert memory["repetitions"]==3 and memory["platform"]=="Linux" and memory["engine"]==report["engine"]
metrics=memory["summary"]
full=metrics["full"]
focused=metrics["focused"]
assert metrics["peak_reduction_percent"]>50
assert memory["browse"]["cache"]["peak"]==4 and memory["browse"]["cache"]["reads"]==96
results["focus_memory"]={"passed":True,"output":"Three matched pairs in independent headless processes. Median times are in milliseconds, sizes in bytes.\n"+json.dumps({"summary":metrics,"browse":memory["browse"]["cache"],"peaks_MiB":[[round(phase_peak(p[k])/1048576,2) for k in ["full","focused"]] for p in memory["pairs"]]},indent=2)}
visual=json.loads((docs/"measurements/05J-focus-ui.json").read_text())
assert visual["source_sha256"]==prior_report["source_sha256"] and report["engine"] in visual["engine"]
assert visual["probe_sha256"]==hashlib.sha256((docs/"measurements/focus_walk.gd").read_bytes()).hexdigest()
ui=visual["result"]
assert ui["failures"]==0 and ui["checks"]==26 and ui["draws"]>700
assert ui["observed"]["selection"]["reads"]==1 and ui["observed"]["selection"]["bytes_read"]==55355
assert ui["observed"]["write"]["reused_payload_pages"]==384
assert ui["observed"]["write"]["payload_reads"]==385 and ui["observed"]["write"]["peak_pages"]==1
assert ui["observed"]["tour"]["resident"]<=3 and ui["observed"]["tour"]["evictions"]>=2
results["focus_render"]={"passed":True,"output":json.dumps(visual,indent=2)}
example_runs=json.loads((docs/"measurements/05J-focus-examples.json").read_text())
assert example_runs["source_sha256"]==prior_report["source_sha256"] and report["engine"] in example_runs["engine"]
assert example_runs["probe_sha256"]==hashlib.sha256((docs/"measurements/focus_examples.gd").read_bytes()).hexdigest()
sampled=example_runs["examples"]
assert len(sampled)==14 and {x["sample"] for x in sampled}=={r["name"] for r in compat["results"]}
assert all(x["initial"]!=x["saved"] and x["restored"] and x["change"]=="Color it amber." for x in sampled)
results["focus_examples"]={"passed":True,"output":"Exact agreement with full compilation, reopen, undo and redo.\n"+"\n".join(f"{x['title']} · props.{x['prop']} · {x['change']}" for x in sampled)}
motion=json.loads((docs/"measurements/05J-motion-ui.json").read_text())
assert motion["source_sha256"]==prior_report["source_sha256"] and report["engine"] in motion["engine"]
assert motion["probe_sha256"]==hashlib.sha256((docs.parent/"tests/lineup_test.gd").read_bytes()).hexdigest()
review=motion["result"]
assert review["checks"]==26 and review["failures"]==0 and review["draws"]>800
assert review["events"]["refit"]<review["events"]["transfer"]<review["events"]["undo"]
budget=review["geometry"]
assert budget["before"]>13000>budget["after"] and budget["before"]-budget["after"]==budget["full"]-budget["simple"]
assert json.loads(next(x[10:] for x in results["lineup_test"]["output"].splitlines() if x.startswith("MOTION_UI ")))["geometry"]==budget
assert "79 checks, 0 failures" in results["modeling_trial_test"]["output"]
assert "72 transfers, 10872 poses" in results["retarget_test"]["output"]
assert results["rig_specialist_test"]["output"].count("Live rigging ")==4
assert "Verified packed play First Light" in results["samples"]["output"]
results["motion_render"]={"passed":True,"output":json.dumps(motion,indent=2)}
def measurement(suffix):
    label="07" if suffix=="worker" else "05J"
    d=json.loads((docs/f"measurements/{label}-{suffix}.json").read_text())
    provenance=report if label=="07" else prior_report
    assert d["source_sha256"]==provenance["source_sha256"] and report["engine"] in d["engine"]
    return d
def digest(path):
    return hashlib.sha256(path.read_bytes()).hexdigest()
assert "Verified packed play Glaze Study" in results["samples"]["output"]
assert "42 checks, 0 failures" in results["atlas_specialist_test"]["output"]
assert "1235112 B, zstd 780870 B, 36.78% saved" in results["texture_tile_test"]["output"]
texcheck=measurement("texture-gl")["results"]
assert set(texcheck)=={"texture_atlas","texture_stream","surface_trial"}
for name,row in texcheck.items():
    assert digest(docs.parent/f"tests/{name}_test.gd")==row["probe_sha256"]
    log=row["output"]
    assert "OpenGL API" in log and "0 failures" in log and "ERROR:" not in log and "leaked at exit" not in log
    results[name+"_render"]={"passed":True,"output":log}
assert "7056/7056 unrelated pixels unchanged" in texcheck["texture_atlas"]["output"]
assert "7 levels per bank" in texcheck["texture_atlas"]["output"]
assert "218448 / 219136 bytes" in texcheck["texture_stream"]["output"]
for k in ["surface_trial_test","surface_trial_render"]:
    rec=json.loads(next(line.split(" ",1)[1] for line in results[k]["output"].splitlines() if line.startswith("SURFACE_TRIAL ")))
    assert rec["checks"]==270 and rec["failures"]==0 and rec["recipes"]==7 and rec["readbacks"]==54
    assert rec["atlas_peak_bytes"]==174752<rec["budget_bytes"]==180224 and rec["peak_frame_uploads"]==1
tour=measurement("texture-scale")
assert set(tour["scripts"])=={"texture_scale.gd","texture_tour.gd"}
for name,sha in tour["scripts"].items(): assert digest(docs/"measurements"/name)==sha
ts=tour["result"]
assert ts["failures"]==0 and ts["checks"]==866 and ts["props"]==6241 and ts["finished"]==6144 and ts["tiles"]==384
assert ts["peak_bytes"]==131064<ts["budget_bytes"]==133120 and ts["jobs_baked"]==ts["visited"]==288 and ts["deferred"]==96
assert ts["peak_uploads"]==1 and ts["page_peak"]==4
results["texture_scale"]={"passed":True,"output":json.dumps(tour,indent=2)}
glaze=measurement("texture-ui")
assert digest(docs.parent/"tests/texture_studio_test.gd")==glaze["probe_sha256"] and "OpenGL API" in glaze["backend"]
study=glaze["result"]
assert study["failures"]==0 and study["checks"]==28 and study["draws"]>600
meter=study["meter"]
assert meter["blue"]==[9,4,0,699040,1048576] and meter["brass"]==[9,5,0,873800,1048576]
assert meter["limited"]==[3,2,2,349520,393216] and meter["reduced"]==[9,4,0,174752,393216]
assert meter==json.loads(next(x.split(" ",1)[1] for x in results["texture_studio_test"]["output"].splitlines() if x.startswith("TEXTURE_UI ")))["meter"]
for name in ("blue","brass"):
    assert study["events"][name]+60==glaze["frames"][name]["frame"]<study["draws"]
for name in ("wave","salute"):
    assert digest(docs/f"measurements/05J-{name}.webp")==motion["frames"][name]["sha256"]
results["texture_render"]={"passed":True,"output":json.dumps(glaze,indent=2)}
assert "Verified packed play Night Signal" in results["samples"]["output"]
# Repeat the same four cases with the second weight file in the acting slot.
small=measurement("acting-small")
assert small["passed"] and len(small["results"])==1 and small["live_models"]==report["live_models"][::-1]
extra=small["results"][0]
assert extra["test"]=="acting_specialist_test" and extra["passed"]
acting=results["acting_specialist_test"]
for proof,group in ((report,acting),(small,extra)):
    assert group["output"].count("Live acting "+proof["live_models"][0]+" · ")==4
    assert "188 checks, 0 failures" in group["output"]
results["acting_specialist_test"]={**acting,"output":acting["output"]+"\n\nSecond model · earlier 05J run of the same cases\n"+extra["output"]}
assert "305 checks, 0 failures" in results["phonemes_test"]["output"]
assert "162 checks, 0 failures" in results["expression_english_test"]["output"]
face_checks=measurement("face-gl")["results"]
assert set(face_checks)=={"face_rig","performance_trial"}
for name,rec in face_checks.items():
    assert digest(docs.parent/f"tests/{name}_test.gd")==rec["probe_sha256"]
    log=rec["output"]
    assert "OpenGL API" in log and "ERROR:" not in log and "leaked at exit" not in log
    results[name+"_render"]={"passed":True,"output":log}
assert "735 checks, 0 failures" in results["face_rig_render"]["output"]
assert "378 poses" in results["face_rig_test"]["output"]
for k in ("performance_trial_test","performance_trial_render"):
    x=json.loads(next(l.split(" ",1)[1] for l in results[k]["output"].splitlines() if l.startswith("PERFORMANCE_TRIAL ")))
    assert x["failures"]==0 and x["checks"]==96 and x["contacts"]==246
    assert x["fits"]==6 and x["poses"]==4824 and x["starts_per_fit"]==7 and x["route_m_per_fit"]>=10
    assert x["max_unsupported_frames"]==0 and max(x["peak_slide_mm"].values())<1
    assert x["peak_socket_mm"]<0.01 and x["peak_face_error"]<0.00001 and x["peak_penetration_mm"]<=1
    assert x["phones"]==147 and x["tracks"]==3 and x["live_shape_checks"]>=8 and len(x["shapes"])==9
import sys,subprocess,struct,re
for study_name,counts in (("voice_timing",(75,2025,1128)),("shipped_timing",(9,347,186))):
    path=docs/("measurements/05H-"+study_name.replace("_","-")+".json")
    subprocess.run([sys.executable,docs/f"measurements/{study_name}.py","--check",path],check=True,capture_output=True)
    record=json.loads(path.read_bytes())
    stats=record["result"]
    assert (stats["clips"],stats["events"],stats["matched"])==counts and stats["p95_ms"]<stats["nominal_p95_ms"]
    if study_name=="shipped_timing":assert stats["worst_ms"]<13 and stats["p95_ms"]<5
    results[study_name]={"passed":True,"output":"Matched landmarks only. Unmatched boundaries do not contribute to these quantiles. Measurements in docs/measurements/"+path.name+"\n"+json.dumps(stats,indent=2)}
capture=measurement("voice-ui")
assert digest(docs.parent/"tests/performance_studio_test.gd")==capture["probe_sha256"] and "OpenGL API" in capture["backend"]
v=capture["result"]
assert v["checks"]==34 and v["failures"]==0 and v["draws"]>740 and len(v["shapes"])==9
assert [c["id"] for c in v["clips"]]==["signal","signal","reply","home"]
assert "34 checks, 0 failures" in results["performance_studio_test"]["output"]
cmp=capture["comparison"]
key=cmp["key"]
assert v["clips"][0]["key"]==v["clips"][1]["key"]==key
assert len({c["key"] for c in v["clips"]})==3
pcm=(docs.parent/"voice"/(key+".gvoice")).read_bytes()[72:]
track=docs.parent/"voice"/(key+".gphones")
assert hashlib.sha256(pcm).hexdigest()==cmp["pcm_sha256"] and digest(track)==cmp["track_sha256"]
clip=docs/"measurements/05J-signal.webm"
assert digest(clip)==cmp["sha256"]
comparison="data:video/webm;base64,"+base64.b64encode(clip.read_bytes()).decode()
code=(docs.parent/"runtime/phonemes.gd").read_text()
phones=json.loads(re.search(r'const PHONES := (\[.*?\])',code,re.S)[1])
shapes=json.loads(re.search(r'const SHAPES := (\{.*?\})',code,re.S)[1])
timeline=[[end/16000,phones[idx].upper(),shapes[phones[idx]].title()] for end,idx in struct.iter_unpack("<IB",track.read_bytes()[72:-32])]
assert len(timeline)==35 and timeline[-1][0]==len(pcm)/32000
assert all(capture["frames"][mood]["frame"]==v["events"][mood]+41 for mood in ("worried","surprised"))
assert capture["frames"]["worried"]["sha256"]!=capture["frames"]["surprised"]["sha256"]
results["performance_render"]={"passed":True,"output":json.dumps(capture,indent=2)}

def still(key):
    data=(docs/f"measurements/05J-{key}.webp").read_bytes()
    assert hashlib.sha256(data).hexdigest()==(glaze if key in ("blue","brass") else capture)["frames"][key]["sha256"]
    return "data:image/webp;base64,"+base64.b64encode(data).decode()
population=json.loads((docs/"measurements/05J-cast-scale.json").read_text())
assert population["source_sha256"]==prior_report["source_sha256"] and report["engine"] in population["engine"]
assert population["probe_sha256"]==hashlib.sha256((docs/"measurements/cast_scale.gd").read_bytes()).hexdigest()
assert population["guide_sha256"]==hashlib.sha256((docs/"MOTION.md").read_bytes()).hexdigest()
actors=population["result"]
assert actors["checks"]==46 and actors["failures"]==0 and actors["actors"]==61 and actors["props"]==280 and actors["lines"]==617
assert actors["peak_resident"]==2 and actors["total_pages"]==66 and actors["triangles"]==436044 and "over by 832." in actors["error"]
assert actors["writer"]["reused_payload_pages"]==65 and actors["writer"]["peak_pages"]==1
results["cast_scale"]={"passed":True,"output":json.dumps(population,indent=2)}
def plan_evidence(key,filename,checks,source=None):
    m=measurement("plan-"+filename)
    assert digest(docs.parent/(source or "docs/measurements/plan_"+filename+".gd"))==m["probe_sha256"]
    r=m["result"]
    if checks:assert r["checks"]==checks and r["failures"]==0
    for name,frame in m.get("frames",{}).items():
        assert digest(docs/f"measurements/05J-{name}.webp")==frame["sha256"]
    results["plan_"+key]={"passed":True,"output":json.dumps(m,ensure_ascii=False,indent=2)}
    return r
def planner_marker(group,marker):
    matches=[l.split(" ",1)[1] for l in results[group]["output"].splitlines() if l.startswith(marker+" ")]
    assert len(matches)==1
    return json.loads(matches[0])
pp=planner_marker("planner_test","PLAN_SYSTEM")
assert pp["failures"]==0 and pp["delegated"]["workers"]==2 and set(pp["delegated"]["roles"])=={"writing","textures"}
assert "physical route" in planner_marker("plan_play_test","PLAN_PLAY")["blocked"]
assert results["plan_model_test"]["output"].count("Live destinations ")==3
assert "Live destination walkthrough" in results["plan_model_test"]["output"]
extended=plan_evidence("long","long",546)
assert (extended["commits"],extended["reopens"],extended["sentences"],extended["protected"],extended["rooms"])==(36,37,147,768,12)
assert extended["stale_rejected"] and extended["undos"]==extended["redos"]==24 and len(extended["rejected"])==4
assert extended["route_rechecks"]==26 and len(extended["trials"])==3
independent=plan_evidence("trials","trials",425)
assert independent["cases_sha256"]=="d540445a714cb2c20c06cdaf527be71534cc22efcb04d21e4a828c1e13d0301a"
assert independent["passed_cases"]==len(independent["rows"])==18 and independent["previous_props"]==305
assert sum(len(row["traces"]) for row in independent["rows"])==10 and sum(row["held"] for row in independent["rows"])==10
assert measurement("plan-trials")["first_evaluation"]["failures"]==34
live=plan_evidence("live","live",180)
assert live["cases_sha256"]=="f3721ebb333b6c2d92ad7d70f69cd2c1869455d468d105a58e024161fd8459f9"
assert measurement("plan-live")["fixture_sha256"]==measurement("plan-trials")["probe_sha256"]
for challenge in (live,independent):
    count=challenge["cases"]
    assert challenge["history_edits"]==28 and len(challenge["rows"])==count*2
    for row,again in zip(challenge["rows"],challenge["rows"][count:]):
        assert row["ok"] and again["ok"] and not row["issues"] and not again["issues"]
        assert all(row.get(k)==again.get(k) for k in ("case","draft","held","roles","repairs","traces"))
        assert all(t["passed"] for t in row["traces"])
for offset in (0,3):
    tour_row,job,refusal=live["rows"][offset:offset+3]
    # Reopening re-parses JSON numbers. The Godot probe compares the round-tripped
    # world to the normalized proposal. Check both fingerprints across repeats.
    assert not tour_row["held"] and not job["held"] and refusal["held"]
    assert [r["before"] for r in (tour_row,job,refusal)]==[r["before"] for r in live["rows"][:3]]
    assert [len(r["calls"]) for r in (tour_row,job,refusal)]==[1,2,0]
    assert job["roles"]==["level","gameplay","quests","writing","textures"] and "2 return passages" in job["repairs"][0]
    assert job["traces"][0]["ticks"]==1094 and job["traces"][0]["objective"]=="linen_run.done"
    assert [json.loads(call["response"]) for call in job["calls"]]==[{"text":"Follow the river to the mill."},{"texture":"wood"}]
studio=plan_evidence("render","ui",22,"tests/plan_studio_test.gd")
screen=plan_evidence("film","film",None,"docs/measurements/plan_capture.gd")
trial,timeout=studio["trial"],studio["timeout"]
assert trial["passed"] and trial["limit"]==60 and trial["legs"]==9 and trial["meters"]==36.217 and trial["ticks"]==949
assert not timeout["passed"] and timeout["limit"]==1 and timeout["ticks"]==60 and timeout["world_hash"]==trial["world_hash"]
assert screen["matched"] and screen["passed"] and all(trial[k]==screen[k] for k in ("events","world_hash","signature","ticks","meters","legs"))
assert [ev["end"]["tick"] for ev in screen["events"]]==[195,265,411,481,657,949]
assert [ev["action"]["id"] for ev in screen["events"]]==["main_to_grove","sol","grove_to_pier","pulse","pier_to_grove","grove_to_main"]
assert studio["steps"][6]["depends"]==[3,5] and len(studio["repairs"])==1
film_path=docs/"measurements/05J-return.webm"
assert digest(film_path)==measurement("plan-film")["clip_sha256"]
def embedded(name):
    path=docs/f"measurements/05J-{name}"
    return "data:"+("video/webm" if name.endswith("webm") else "image/webp")+";base64,"+base64.b64encode(path.read_bytes()).decode()
sample_request=(docs.parent/"examples/return_signal.plan.txt").read_text().strip()
delivery_request=(docs/"measurements/plan_live.gd").read_text().splitlines()[4].strip().strip(",").strip("'")

delivery=measurement("plan-live")["delivery_replay"]
assert delivery["before"]==job["before"] and delivery["after"]==job["draft"]
assert len(delivery["changes"])==14 and all(c["field"]=="Add" and c["before"] is None for c in delivery["changes"])
delivery_diff=json.dumps({c["record"]:c["after"] for c in delivery["changes"]},indent=2,ensure_ascii=False)
stop_buttons=""
for event,label,caption in zip(screen["events"],["Enter Grove","Use Sol","Enter Pier","Use Pulse","Return to Grove","Return to Main"],["Main · Follow the gate into Grove.","Grove · Interact with the lantern.","Grove · Take the far gate to Pier.","Pier · Use the console.","Pier · Turn toward the first return passage.","Grove · Take the second passage home."]):
    at=event["end"]["tick"]/60
    stop_buttons+=f'<button data-end="{at}" data-caption="{e(caption)}"><span>{label}</span><small>{at:.2f} s</small></button>'
def verify_ci(group, suffix, probe=None):
    item=measurement(suffix)
    if probe:
        assert item["probe_sha256"]==digest(docs/probe)
    if "ci_sha256" in item:
        assert item["ci_sha256"]==digest(docs.parent/"tools/ci.py")
    for path,value in item.get("scripts",{}).items():
        archived=docs/"history/CP05J"/(path+".txt")
        assert digest(archived if suffix!="worker" and archived.is_file() else docs.parent/path)==value, path
    assert item.get("passed",True) and not item.get("failures",0)
    results[group]={"passed":True,"output":json.dumps(item,indent=2,ensure_ascii=False)}
    return item

checks_capture=verify_ci("checks_render","checks-ui","history/CP05J/tests/checks_studio_test.gd.txt")
for key,frame in checks_capture["frames"].items():
    assert digest(docs/f"measurements/05J-checks-{key}.webp")==frame["sha256"]
panel=checks_capture["result"]
assert panel["checks"]==42 and not panel["failures"] and panel["draws"]>600
assert "42 checks, 0 failures" in results["checks_studio_test"]["output"]
assert "59 checks, 0 failures" in results["game_checks_test"]["output"]
host=verify_ci("git_ci","git-ci")
red,green,restored=host["red"],host["green"],host["recovery"]
assert host["checks"]==len(host["assertions"])==23 and red["commit"]!=green["commit"]
assert red["detached"] and green["detached"] and red["world_hash"]==green["world_hash"]
assert restored["archive"]=="git bundle" and restored["preserved"] and restored["commit"]==red["commit"]
assert restored["status"]==red["replay"]=="matched" and red["exit"]==1 and green["exit"]==0
assert red["failed_group"]=="game" and not green["failed_group"]
for key,item,reference in (("failure",red,timeout),("success",green,trial)):
    bundle=panel[key]
    assert len(bundle["results"])==4 and all(x["passed"] for x in bundle["results"][:3])
    assert item["world_hash"]==bundle["world_hash"] and item["passed"]==bundle["passed"]==reference["passed"]
    route=item["route"]
    assert route["line"]==2 and bundle["results"][-1]["line"]==4
    assert all(bundle["results"][-1][k]==v for k,v in route.items() if k!="line")
    assert all(route[k]==reference[k] for k in ("limit","meters","ticks","signature","events","reason"))
external=verify_ci("ci_review","ci-review","measurements/ci_review.py")
assert external["checks"]==242 and len(external["cases"])==21 and "Dawn" in external["diagnostic"]
cases={r["case"]:r for r in external["cases"]}
assert sum(row.get("replay")=="refused" for row in cases.values())==10
assert sum(row.get("replay")=="matched" for row in cases.values())==7
assert cases["missing payload"]["exit"]==1 and cases["repaired partition"]["exit"]==0
assert cases["partitioned game"]["source"]==cases["repaired partition"]["source"]
bug=verify_ci("engine_replay","engine-replay","measurements/engine_replay.py")
assert bug["replayed_groups"]==bug["first_groups"][1:]==["000_boundary_test"]
assert not bug["first"]["passed"] and bug["automatic"]["status"]==bug["manual"]["status"]=="matched"
assert bug["stale"]["status"]=="refused" and "Passed 1 groups." in bug["after_fix"]
workflow=verify_ci("workflow_shell","workflow")
assert not workflow["hosted"] and "Replay · matched" in workflow["job_summary"]
assert ".github/workflows/verify.yml" in workflow["scripts"] and "Grove · Passed" in workflow["job_summary"]
def starter_library():
    example_checks=verify_ci("example_checks","examples","measurements/check_examples.gd")
    titles={r['name']:r['title'] for r in compat['results']}
    assert len(example_checks["rows"])==14 and set(titles)=={r["sample"] for r in example_checks["rows"]}
    starter_suites={}
    for trial in example_checks['rows']:
        key=trial['sample']
        fixture="examples/"+("last_relay.json" if key=="last_relay" else key+".brief.txt")
        assert trial["fixture"]==fixture and digest(docs.parent/fixture)==trial["fixture_sha256"]
        check_file=docs/"checks"/(key+".txt")
        assert digest(check_file)==trial["checks_sha256"]
        items=trial["assertions"]
        assert len(items)==4 and all(r["passed"] and r["detail"] for r in items)
        assert [r["request"] for r in items]==check_file.read_text().splitlines()
        assert "named" in trial["rename_detected"] and len(trial["world_hash"])==64
        for item in items:
            if item["kind"]=="play":
                assert 0<item["ticks"]<=item["limit"]*60 and item["events"]
        starter_suites[key]={"lines":check_file.read_text().strip(),"details":[x["detail"].replace("· 1 interactions.","· 1 interaction.") for x in items],
                             "rename":trial["rename_detected"],"fixture":fixture}
    assert sum(item['kind']=='play' for entry in example_checks['rows'] for item in entry['assertions'])==11
    suite_data=json.dumps(starter_suites,ensure_ascii=False).replace("<",r"\u003c")
    suite_options=''.join(f'<option value="{e(key)}">{e(titles[key])}</option>' for key in sorted(titles,key=titles.get))
    return suite_options,suite_data
suite_options,suite_data=starter_library()

full_job=verify_ci("worker_full","worker")
job=full_job["job"]
assert job["profile"]=="full" and job["detached"] and job["passed"] and job["exit"]==0
assert full_job["groups"]==[entry["test"] for entry in report["results"]]
assert full_job["summary"]["engine_groups"]==len(full_job["groups"])
assert full_job["game"]["passed"] and full_job["summary"]["game_checks"]==len(full_job["game"]["results"])==3
assert full_job["junit"]==3+len(full_job["groups"]) and full_job["summary"]["inputs"]["engine_source"]==report["source_sha256"]
assert full_job["scripts"][".github/workflows/verify.yml"]==workflow["scripts"][".github/workflows/verify.yml"]

from asset_report import catalog
from assembly_report import assembly
library_report=json.loads((docs/"history/CP05K/checks.json").read_text())
assert library_report["passed"] and library_report["source_sha256"]=="dc3ad306bc2733e42ca99b95e4b1929bc9d1f546b1a761c7848775d811ee1bc3"
parts_report=json.loads((docs/"history/CP05L/checks.json").read_text())
assert parts_report["passed"] and parts_report["source_sha256"]=="b0db776292bc4c6a58ec239b1d2a28b364e12a653fc096c7024871ceb5a3c794"
workshop=assembly(docs,parts_report,results)
from portable_report import surfaces
portable_prior=json.loads((docs/"history/CP05M/checks.json").read_text())
assert portable_prior["passed"] and portable_prior["source_sha256"]=="12d79e3114c9c4cef92e08560a1c9a6b0f49e7df744b806ec3870e24a2ada04a"
surface_panel=surfaces(docs,portable_prior,results)
from production_report import production
prod_prior=json.loads((docs/"history/CP06/checks.json").read_text())
assert prod_prior["passed"] and prod_prior["source_sha256"]=="4a6d35593182c19382a6e635bd501e5f50e6357225d3d18b73e005266f08a55d"
production_panel=production(docs,prod_prior,results)
from component_report import components
component_panel=components(docs,report,results)
collection_panel=catalog(docs,library_report,results,workshop)
archived07={row["test"] for row in report["results"]}|{"worker_full","component_lab","component_delivery","component_orrery","component_garden","component_gallery","component_dials"}
assert archived07<=set(results)
assert len(systems)==17 and len(set(s["id"] for s in systems))==17
def closure(row):
    if row["status"]=="Closed":
        assert not row["remaining"] and not row.get("acceptance_pending") and row.get("closure_evidence")
        assert all(results[k]["passed"] for k in row["evidence"])
        date.fromisoformat(row["closed_on"])
        assert row["closure_summary"] and all(results[k]["passed"] for k in row["closure_evidence"])
    else:
        assert not row["closed_on"] and (row["remaining"] or row.get("acceptance_pending"))
    for item in row["verified"]: date.fromisoformat(item["closed"])
    for k in row["evidence"]: assert k in results

assert report.get("passed") and report.get("scale") and report.get("live_models"), "Require complete --scale --live report"
base = data["baseline"]
prior=json.loads((docs/"history"/("CP"+base["release"])/"checkpoints.json").read_text())
assert prior["checkpoint"] == base["checkpoint"] == 10 and data["checkpoint"] == 11
assert prior["release"] == base["release"] == "10" and data["release"] == "11"
assert prior["milestones"]==data["milestones"][:-1]
def version(item):
    return item.get("release", "05A" if item["checkpoint"]==5 else "%02d"%item["checkpoint"])
def current(item):
    return item["checkpoint"]==data["checkpoint"] and version(item)==data["release"]
assert sum(len(s["remaining"]) for s in prior["systems"]) == base["unfinished"]
assert sum(len(s["verified"]) for s in prior["systems"]) == base["verified_before"]
assert len(report["live_models"])==2 and not report.get("only") and not report.get("skipped")
assert all(row["passed"] for row in results.values())
current_source(docs,release)
assert {p.stem for p in (docs.parent/"tests").glob("*_test.gd")}<={r["test"] for r in release["results"]}
assert all("--live" in results[k]["commands"][0]["argv"] for k in ["model_test","brief_test","config_test","production_test","campaign_test","specialists_test","site_roles_test","partition_language_test","focus_english_test","focus_plan_test","rig_specialist_test","atlas_specialist_test","acting_specialist_test","planner_test","plan_model_test"])
assert results["focus_english_test"]["output"].count("Live editor · ")==6 and "Live focused texture " in results["focus_plan_test"]["output"]
assert "FFmpeg Flite" in results["speech_test"]["output"] and "live Flite" in results["locale_test"]["output"]
journey = [json.loads(line) for line in (docs/"measurements/signal-atlas-120.jsonl").read_text().splitlines()]
assert len(journey)==122 and journey[0]["world"]==journey[-1]["hash"] and journey[-1]["passed"]
assert all(item["lap"]==i and item["reloads"]==i*5//2 and item["steps"]==i*5 and item["seconds"]>0 for i,item in enumerate(journey[1:-1],1))
assert journey[-1]["laps"]==120 and journey[-1]["reloads"]==300 and journey[-1]["drawn_frames"]==0
assert "8 passed, 2 missed, 1 unavailable" in results["profile_test"]["output"]
assert all("Verified packed play "+name in results["samples"]["output"] for name in ["Sun Archive","Relay Arena","Signal Atlas","Prism Garden","Ridge House","Sky Post"])
assert results["encounter endurance"]["output"].count("Finished 90 exchanges · 108000 physics ticks")==2
assert all("Authored "+k in results["walkthrough_test"]["output"] for k in ["ridge_house","sky_post"])
def read_metric(prefix):
    lines=[line[len(prefix):] for line in results["partition_scale_test"]["output"].splitlines() if line.startswith(prefix)]
    assert len(lines)==1, prefix
    return json.loads(lines[0])
scale=read_metric("PARTITION_SCALE ")
travel=read_metric("PACKED_ARCHIVE ")
assert scale["flat_compact_bytes"]>16*1024*1024
assert scale["zones"]==travel["portals"]==96 and scale["props"]==6241
assert scale["reused_payload_pages"]==384 and scale["payload_pages"]==385
assert scale["new_part_files"]==3 and scale["new_catalog_pages"]==["index","index"]
assert scale["manifest_bytes"]+scale["catalog_bytes"]+scale["boot_payload_bytes"]==scale["initial_design_bytes"]
assert scale["manifest_bytes"]+scale["catalog_bytes"]+scale["payload_bytes"]==scale["current_revision_bytes"]
startup=100*scale["initial_design_bytes"]/scale["current_revision_bytes"]
assert 0<startup<10 and scale["boot_payload_reads"]==2 and scale["cell_crossings"]>=7
assert travel["peak_pages"]<=4 and travel["failures"]==0 and travel["checks"]>=589
assert "Live @partition monitor" in results["partition_language_test"]["output"]
trace=json.loads((docs/"measurements/05D-pages.json").read_text())
assert trace["gates"]["passed"] and len(trace["gates"]["checks"])==8
assert len(trace["trace"])==100 and trace["summary"]["resident_pages"]["max"]==8
assert trace["summary"]["page_prefetch_hits"]==2 and trace["summary"]["page_evictions"]==22
assert trace["summary"]["frame_ms"]["p95"]==143.737

# Every original task remains accounted for, by its exact name and system.
assert len(prior["systems"])==17 and base["new_systems"]==[]
# Keep prior two-model and detached-worker evidence tied to its original build.
report=release
run={row["test"]:row for row in report["results"]}
assert all(r["passed"] for r in run.values()) and len(run)==len(report["results"])
prior10={row["test"]:row for row in previous10["results"]}
assert prior10.keys()<=run.keys(), "An existing test group was omitted."
for k in ["partition_compatibility","focus_memory","render_lod","render_terrain","render_occlusion"]:
    prior10[k]=results[k]
from level_report import levels
previous=json.loads((docs/"history/CP08/checks.json").read_text())
assert previous["passed"] and previous["scale"]
prior8={}
level_panel=levels(docs,previous,prior8)
results.update(prior8)
from travel_report import travelers
assert all(k in run and run[k]['passed'] for k in ['travel_'+n+'_test' for n in
        ['solver','sim','clearance','example','studio','english','integration','portal']])
prior9={}
previous9=json.loads((docs/"history/CP09/checks.json").read_text())
assert previous9["passed"] and previous9["scale"]
travel_panel=travelers(docs,previous9,prior9)
results.update(prior9)
from launch_report import launch
launch_panel=launch(docs,previous10,prior10)
current_keys=set(run)
room_tests={"stage_gizmo_test","box_size_test","room_design_test","room_model_test",
            "furniture_test","room_group_test","room_studio_test"}
assert room_tests<=current_keys
assert room_tests<=set(data["milestones"][-1]["evidence"]) and data["milestones"][-1]["id"]==11
archived_live={"07_"+k:v for k,v in results.items() if k in run and any("--live" in c.get("argv",[]) for c in v.get("commands",[]))}
archived07.update(archived_live)
results.update(prior10)
results={**run,**{k:v for k,v in results.items() if k not in run},**archived_live}
assert all(k in current_keys and results[k]["passed"] for finding in data.get("findings",[]) for k in finding["tests"])
for m in data["milestones"]:
    if m["status"]=="Closed" and m["id"]>=2:
        assert m.get("evidence") and m.get("observation")
        assert all(results[k]["passed"] for k in m["evidence"])
        date.fromisoformat(m["date"])
for row in systems: closure(row)
added={(i["system"],i["task"]) for i in base["new_tasks"]}
assert len(added)==base["added"] and all(any(s["id"]==sid and name in s["remaining"] for s in systems) for sid,name in added)
for old,s in zip(prior["systems"]+[dict(id=k,remaining=[],verified=[]) for k in base["new_systems"]],systems):
    assert old["id"]==s["id"]
    tracked=set(s["remaining"])
    marked={v["deliverable"] for v in s["verified"] if v.get("closes_prior_gap") and current(v)}
    assert not (tracked & marked)
    extra={name for sid,name in added if sid==s["id"]}
    assert not (extra & set(old["remaining"])) and marked<=set(old["remaining"])
    assert (set(old["remaining"])|extra) == tracked|marked, "A prior gap has lost its history"
    assert all(v in s["verified"] for v in old["verified"])
    for item in s["verified"]:
        if item["checkpoint"]>=2:
            assert item.get("scope") and item.get("evidence")
            if current(item):assert set(item["evidence"])<=current_keys
            assert all(results[k]["passed"] for k in item["evidence"])
latest=[(s,v) for s in systems for v in s["verified"] if current(v)]
resolved=[(s,v) for s,v in latest if v.get("closes_prior_gap")]
newly_closed=[s for old,s in zip(prior["systems"],systems) if old["status"]!="Closed" and s["status"]=="Closed"]
assert [item["id"] for item in newly_closed]==[] and any(s["id"]=="G01" and not s["remaining"] and s["acceptance_pending"] for s in systems)
assert any(s["id"]=="G10" and s["status"]=="Partial" and s["acceptance_pending"] for s in systems)
assert len(resolved)==data["baseline"]["closed_in_checkpoint"]==0
assert all(old["status"]==s["status"] for old,s in zip(prior["systems"],systems))
assert room_tests<={key for _,item in latest for key in item["evidence"]}
assert len(resolved)+sum(len(s["remaining"]) for s in systems)==data["baseline"]["unfinished"]+base["added"]
closed=sum(s["status"]=="Closed" for s in systems)
n=sum(len(s["verified"]) for s in systems)
todo=sum(len(s["remaining"]) for s in systems)
tested=sum(results[key]["passed"] for key in current_keys)
lines=["# Grove · Capability ledger", "",f"Checkpoint {data['release']} · {data['as_of']}. {n} specific capabilities verified. {closed} of {len(systems)} complete systems meet their production acceptance tests.","",
       data["summary"],"",f"{tested} automated groups passed in CP{data['release']}. Supplemental studies through CP10 are historical.",
       "",f"{len(latest)} enhancements · {todo} tracked open items · {len(resolved)} prior gaps closed","","## Verified in this checkpoint",""]
for s,x in latest:
    lines.append(f"- **{s['id']} · {x['deliverable']}**  {x['scope']} Evidence · "+", ".join(x["evidence"]))
for row in newly_closed:
    lines.extend(["",f"**Acceptance passed · {row['id']} · {row['name']}**  {row['closure_summary']} Evidence · "+", ".join(row["closure_evidence"])])
if data.get("findings"):
    lines+=["","## Verification highlights",""]
    for item in data["findings"]: lines.append(f"- **{item['title']}**  {item['detail']} Evidence · "+", ".join(item["tests"]))
lines+=["","## Outstanding work",""]
for row in systems:
    if row["status"]=="Closed": continue
    lines.append(f"**{row['id']} · {row['name']}**")
    lines.extend([""]+["- "+("Optional model benchmark · " if row["id"]=="G14" else "")+t for t in row["remaining"]]+(["- Pending qualification · "+row["acceptance_pending"]] if row.get("acceptance_pending") else [])+[""])
lines+=["","## Checkpoints",""]
for c in data["milestones"]:
    lines.append(f"- **{c['id']:02d} · {c['name']}** — {c['status']} {c.get('date') or ''}  \n  {c['test']}")
    if c.get("observation"): lines.append("  "+c["observation"])
lines+=["","## System status",""]
for s in systems:
    lines.extend([f"### {s['id']} · {s['name']} — {s['status']} {s['closed_on'] or ''}", "", s["now"],""])
    for v in s["verified"]:
        info="  "+v["scope"]+" Evidence · "+", ".join(v["evidence"]) if v.get("scope") else ""
        lines.append(f"- [x] {v['deliverable']} · CP{version(v)} · {v['closed']}"+info)
    lines.extend("- [ ] "+("Optional model benchmark · " if s["id"]=="G14" else "")+v for v in s["remaining"])
    if s.get("closure_summary"): lines.extend(["","**Acceptance evidence**  "+s["closure_summary"]])
    if s.get("acceptance_pending"): lines.extend(["","**Qualification pending**  "+s["acceptance_pending"]])
    lines.extend(["","**Next**  "+s["next"],"","**Closure test**  "+s["closure_test"],"","**Evidence**  "+", ".join("`"+t+"`" for t in s["evidence"]), ""])
lines.extend(["## Updating this ledger","","Keep verified entries and their dates. Record the test group, checkpoint and date for each newly verified outcome. Move a remaining item only after a passing check. Set a whole system to Closed with closed_on and closure_evidence only after its closure test passes. Reopen it if a regression invalidates that evidence. Regenerate this page with `python3 tools/progress.py`. See checks.json for the last verification snapshot."])
(docs/"CHECKPOINTS.md").write_text("\n".join(lines)+"\n")
page=['''<!doctype html><html lang="en"><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><title>Grove · Engine capability tracker</title>
<style>
:root{color-scheme:dark;--ink:#10181c;--paper:#19252c;--rule:#35464d;--mist:#b0c2ca;--mint:#89e2bf;--gold:#fac477}
*{box-sizing:border-box}body{margin:0;background:var(--ink);color:#ebf2ee;font:16px/1.5 system-ui,sans-serif}
main{max-width:1000px;margin:auto;padding:clamp(17px,4vw,46px)}
.brand{display:flex;justify-content:space-between;color:var(--mint);letter-spacing:.15em;font:700 12px ui-monospace,monospace;border-bottom:1px solid var(--rule);padding:0 0 1.1rem}
h1{font-size:clamp(34px,6vw,62px);line-height:1.05;letter-spacing:-.05em;margin:.6em 0 .3em}h2{font-size:23px;letter-spacing:-.03em;margin:2rem 0 .7em}
h3{font-size:13px;letter-spacing:.05em;text-transform:uppercase;color:var(--mint);margin:1.2em 0 .4em}
p{margin:.5em 0 .85em}small,.hint{color:var(--mist)}.lead{max-width:720px;font-size:17px;color:var(--mist)}
.stats{display:grid;grid-template-columns:repeat(3,1fr);gap:9px;margin:1.6em 0}
.stats div{border:1px solid var(--rule);padding:clamp(9px,2vw,21px);border-radius:10px}
.stats strong{font-size:clamp(25px,4vw,39px);color:var(--mint);display:block;font-weight:550;letter-spacing:-.04em}
.stats span{font-size:14px;color:var(--mist)}
details{background:var(--paper);border:1px solid var(--rule);margin:.55em 0;border-radius:9px;overflow:hidden}
summary{cursor:pointer;display:flex;align-items:center;gap:13px;list-style:none;padding:15px;font-weight:600}
summary::-webkit-details-marker{display:none}
summary:after{content:"+";color:var(--mist);font-size:20px}
details[open]>summary:after{content:"−"}
summary b{font:12px ui-monospace,monospace;color:var(--mint)}summary span{flex:1;min-width:0;overflow-wrap:anywhere}.cols>*{min-width:0}.stats strong{white-space:nowrap}.jump{display:flex;flex-wrap:wrap;gap:6px 18px;margin:1rem 0;font-size:14px}.jump a{text-underline-offset:4px}.panel{overflow-wrap:anywhere}h2{scroll-margin-top:12px}
em{color:var(--gold);font-size:12px;font-weight:600;font-style:normal}.done{color:var(--mint)}
.panel{padding:0 17px 18px}.cols{display:grid;grid-template-columns:1fr 1fr;gap:26px}
ul{margin:0;padding-left:20px}li{margin:.45em 0;font-size:15px}
#remaining .panel>ul>li{margin:1.05rem 0}#remaining .panel>ul>li>a{font-weight:600}#remaining .panel ul ul{color:var(--mist)}li::marker{color:var(--gold)}.verified li::marker{color:var(--mint)}
.callout{border-left:2px solid var(--gold);padding:5px 0 6px 14px;margin:.95rem 0}
input,button{font:inherit;font-size:14px;padding:11px 13px;color:#edf7f1;background:var(--paper);border:1px solid var(--rule);border-radius:7px}input{flex:1;min-width:0}button{cursor:pointer}button:hover,summary:hover{background:#24373e}nav{display:flex;gap:8px;margin:.8em 0 1em}
a{color:var(--mint);text-decoration:underline;text-underline-offset:3px;overflow-wrap:anywhere}pre{white-space:pre-wrap;overflow-wrap:anywhere;background:#0f171b;padding:15px;font:13px/1.6 ui-monospace,monospace;max-height:22em;overflow-y:auto}
footer{padding:25px 0;font-size:13px;color:var(--mist)}@media(max-width:580px){.cols{display:block}summary{font-size:15px;gap:9px;padding:13px 11px}.stats span{font-size:12px;line-height:1.15;display:block}}
@media(max-width:450px){.stats{grid-template-columns:1fr 1fr 1.2fr;gap:5px}.stats div{padding:9px 6px}.stats strong{font-size:clamp(19px,5.4vw,24px)}.brand{gap:10px;font-size:10px}.lead{font-size:16px}.jump{font-size:13px}.stats span{margin-top:4px}}
@media print{.jump{display:none}body{background:white;color:black}details{background:white;break-inside:avoid}nav{display:none}:root{--mist:#333;--mint:#286452;--gold:#8b5515}}
.gaps{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(320px,100%),1fr));gap:12px}.gaps article{background:var(--paper);padding:17px;border:1px solid var(--rule);border-radius:9px}.gaps h3{font-size:18px;text-transform:none;letter-spacing:-.02em;line-height:1.3;margin:8px 0}.gaps p{font-size:15px}.gaps small{font-size:12px}details[hidden]{display:none}
.trial{margin-top:14px;background:var(--paper);padding:18px;border-radius:10px;border:1px solid var(--rule)}.trial h3{margin:0 0 7px;text-transform:none;font:600 19px system-ui;letter-spacing:0}.trial .label{display:flex;align-items:baseline;flex-wrap:wrap;justify-content:space-between;gap:4px;font-size:14px;margin:16px 0 6px}.trial .bar{height:12px;border-radius:4px;background:var(--rule);overflow:hidden;margin-bottom:8px}.trial .bar i{display:block;height:100%;background:var(--mint)}.trial b{font-variant-numeric:tabular-nums}.trial small{display:block;line-height:1.55}
@media print{.trial,.stats div,.gaps article{background:white;color:black;break-inside:avoid}.trial .bar{print-color-adjust:exact}.stats,.trial,.gaps{break-inside:avoid}.gaps{break-inside:auto}}
.timings{max-width:600px;margin:16px 0;font-variant-numeric:tabular-nums}.timings div{display:grid;grid-template-columns:1.2fr 1fr 1fr;gap:6px;font-size:14px;padding:7px 0;border-bottom:1px solid var(--rule)}.timings div>*:nth-child(n+2){text-align:right}.timings div>*:last-child{color:var(--mint)}.trial .bar{background:var(--ink)}
.compare{margin:0 0 18px}.compare label{margin:0 10px 0 6px;cursor:pointer;font-weight:550;font-size:14px;color:var(--mist)}
.compare input{padding:0;vertical-align:middle;accent-color:var(--mint);width:15px;height:15px}
.compare input:checked+label{color:var(--mint)}
.compare figure{margin:12px 0;display:none}
.compare img{display:block;width:100%;border:1px solid var(--rule);border-radius:10px}
.compare figcaption{margin:9px 0;color:var(--mist);font-size:14px}
#blue:checked~.cast,#brass:checked~.pair{display:block}
.trial .label{font-variant-numeric:tabular-nums}
#calculator{margin-bottom:30px}.inputs{display:grid;grid-template-columns:repeat(auto-fit,minmax(min(100%,175px),1fr));gap:12px;color:var(--mist);font-size:14px}
.inputs select,.inputs input,#commands{display:block;background:var(--ink);border:1px solid var(--rule);border-radius:7px;color:inherit;padding:10px;margin-top:5px;font:inherit;width:100%;min-width:0}
#prediction{color:var(--mint);font-size:16px;font-weight:600;margin:14px 0}
#commands{font:14px/1.5 ui-monospace,monospace;color:var(--mint);min-height:8em;resize:vertical;margin:0 0 12px}
#copyStatus{font-size:14px;margin:8px;color:var(--mist)}
@media(max-width:520px){#commands{height:20.5em;font-size:13px}.inputs{grid-template-columns:1fr 1fr;gap:10px}.inputs label{font-size:13px}#calculator{padding:12px}}
@media print{#copy{display:none}}
.faces{overflow:hidden;background:#213741;border:1px solid var(--rule);border-radius:13px}
.faces video{display:block;width:100%;height:auto;background:#213741;aspect-ratio:2}
.faces .takes{display:grid;grid-template-columns:1fr 1fr;text-align:center;font-size:14px;padding:13px 0;color:var(--mint);letter-spacing:.02em;background:var(--paper)}
.compare .takes b:nth-child(2){color:#f3c799}
#watch{font-weight:650;color:var(--ink);background:var(--mint);padding-inline:20px}
#pair{display:grid;grid-template-columns:auto minmax(40px,1fr) auto;align-items:center;gap:15px;margin:13px 0}
#pair input{width:100%;height:24px;margin:0;cursor:pointer}
#sound{font:600 14px ui-monospace,monospace;color:var(--mint);min-width:16ch;text-align:right}
#beats{display:flex;align-items:center;gap:7px;flex-wrap:wrap;margin-bottom:12px}
#beats button{border:1px solid var(--rule);padding:7px 12px;font-size:14px}
#beats button:hover,#beats button[aria-pressed=true]{border-color:var(--mint);color:var(--mint)}
.transcript{text-align:center;padding:13px 12px 16px;background:var(--paper);font-size:16px}
#showcase #concern:checked~.cast,#showcase #surprise:checked~.pair{display:block}
@media(max-width:580px){#pair{grid-template-columns:auto minmax(0,1fr);gap:8px 12px}#sound{grid-column:1/-1;text-align:center}#beats{justify-content:center}.faces .takes{font-size:12px}.transcript{font-size:14px}#beats button{font-size:13px}}
.journey{background:var(--paper);border:1px solid var(--rule);border-radius:12px;padding:clamp(12px,2.2vw,24px);overflow-wrap:anywhere}
.journey img,.journey video{display:block;width:100%;height:auto;background:#101a20;border-radius:7px}
.journey video{aspect-ratio:8/5}
.eyeline,.journey b{color:var(--mint)}
.eyeline{font:600 12px system-ui,sans-serif;letter-spacing:.085em;margin:0 0 10px}
.trip-grid{display:grid;grid-template-columns:minmax(0,1fr) minmax(215px,27%);gap:18px;align-items:start;margin:20px 0 8px}
.trip-grid>div{min-width:0}
#stops{display:grid;gap:5px}#stops button{display:flex;align-items:center;justify-content:space-between;gap:5px;font-size:14px;padding:11px 10px;min-height:43px;text-align:left}
#stops button[aria-current="step"]{color:var(--mint);border-color:var(--mint);background:#163632}
#stops small{font-variant-numeric:tabular-nums;font-size:12px;white-space:nowrap}#trip-status{font-size:14px;color:var(--mist);margin:10px 0 0}
#stops button:focus-visible{outline:2px solid var(--gold);outline-offset:1px}
.trip-metrics{background:#122628;padding:9px 12px;border-radius:6px;font-size:14px;font-variant-numeric:tabular-nums}
.journey details{background:#111e24}.journey>small{display:block;margin:16px 0 0}
@media(max-width:800px){.trip-grid{grid-template-columns:100%;gap:12px}#stops{grid-template-columns:repeat(2,minmax(0,1fr))}#stops button{padding:8px;font-size:13px;flex-wrap:wrap}#stops small{font-size:11px}}
.compare-switch{display:flex;gap:9px;flex-wrap:wrap;margin:15px 0 22px}
.compare-switch button{font-weight:650;min-height:44px}
#rerun [aria-pressed=true][data-run=failure]{background:#442c29;color:#ffb399;border-color:#dc9276}
#rerun [aria-pressed=true][data-run=success]{background:#173c37;color:#99edd2;border-color:var(--mint)}
.checks-split{display:grid;grid-template-columns:minmax(0,1.26fr) minmax(0,1fr);gap:20px;align-items:stretch}
.check-preview,.check-readout{min-width:0}
.check-preview textarea{display:block;border:1px solid var(--rule);background:#0f1b20;color:#deefe9;font:14px/1.75 ui-monospace,monospace;border-radius:8px;padding:12px;width:100%;resize:vertical;min-height:145px;margin:8px 0 10px;box-sizing:border-box}
#rerun .check-readout{border-left:1px solid var(--rule);padding-left:21px}
#rerun .stamp{margin:14px 0 0;padding:10px 14px;border-radius:8px;background:#132128;font:14px/1.6 ui-monospace,monospace;color:var(--mist)}
#rerun [data-report=failure] .check-readout strong{color:#ffb399}
#rerun [data-report=success] .check-readout strong{color:var(--mint)}
#rerun .paste-suite{color:#122729;background:var(--mint);font-weight:600}
#rerun .copied{font-size:14px;color:var(--mist)}
#rerun .recorded{margin-top:20px}
#rerun textarea:focus-visible,#rerun button:focus-visible{outline:2px solid var(--gold);outline-offset:3px}
@media(max-width:820px){.checks-split{grid-template-columns:100%;gap:16px}#rerun .check-readout{padding:14px 0 0;border:0;border-top:1px solid var(--rule)}.check-preview textarea{line-height:1.5;min-height:163px}.compare-switch button{flex:auto}}
@media(max-width:400px){.check-preview textarea{min-height:207px;font-size:13px}.compare-switch{gap:6px}.compare-switch button{padding:8px 5px;font-size:13px}}

#starters select{min-width:0;max-width:100%;background:#122229;color:#eaf5f0;border:1px solid #59757b;border-radius:7px;padding:8px 10px;font:inherit}
#starters .chooser{display:flex;align-items:center;flex-wrap:wrap;gap:12px}
#starters ol{margin:6px 0 13px;padding-left:1.5em;font-size:15px;line-height:1.7}
#starters li::marker{color:var(--mint)}
#starters textarea{min-height:148px;overflow-y:hidden}
#starters .check-preview button{font-weight:650;color:#122729;background:var(--mint)}
#starters .check-preview small{display:block;margin:6px 0}
#starters .check-readout{background:var(--ink);padding:16px;border-radius:8px}
#starters .missing{color:#ffbe9c;font-size:15px;margin:6px 0 0}
#starters :focus-visible{outline:2px solid var(--gold);outline-offset:3px}
</style><main>''']
def refs(keys):
    return " · ".join(f'<a href="#test-{t.replace(" ","-")}">{e(t)}</a>' for t in keys)
highlights = ""
if data.get("findings"):
    highlights = "<h2 id=\"findings\">What the tests show</h2><section class=\"gaps\">"
    for item in data["findings"]:
        highlights += f'<article><h3>{e(item["title"])}</h3><p>{e(item["detail"])}</p><small>{refs(item["tests"])}</small></article>'
    highlights += "</section>"
remaining_links = []
for row in systems:
    if row["status"]=="Closed": continue
    needs = [("Optional model benchmark · " if row["id"]=="G14" else "")+task for task in row["remaining"]]
    if row.get("acceptance_pending"): needs.append("Pending qualification · "+row["acceptance_pending"])
    remaining_links.append(f'<li><a href="#{row["id"]}">{row["id"]} · {e(row["name"])}</a><ul>'+''.join('<li>'+e(need)+'</li>' for need in needs)+'</ul></li>')
remaining_html = '<details id="remaining"><summary><span>What still needs work</span><em>'+str(len(remaining_links))+' systems</em></summary><div class="panel"><ul>'+''.join(remaining_links)+'</ul></div></details>'
cards = "".join(f'<article><small><a href="#{s["id"]}">{s["id"]} / {e(s["name"])}</a> · {x["closed"]}</small><h3>{e(x["deliverable"])}</h3><p>{e(x["scope"])}</p><small>{refs(x["evidence"])}</small></article>' for s,x in latest)
for row in newly_closed:
    cards+=f"""<article><small><a href="#{row['id']}">{row['id']} / {e(row['name'])}</a> · {row['closed_on']}</small><h3>System acceptance passed</h3><p>{e(row['closure_summary'])}</p><small>{refs(row["closure_evidence"])}</small></article>"""
test_panels=""
for key,job_row,photo in (("failure",red,"failed"),("success",green,"passed")):
    requests=panel[key]["results"]
    request_text="\n".join(x["request"] for x in requests)
    outcome=requests[-1]
    passed=outcome["passed"]
    metrics=f'{outcome["ticks"]/60:.2f} s &nbsp; · &nbsp; {outcome["ticks"]} ticks &nbsp; · &nbsp; {outcome["meters"]:.2f} m'
    finding="The player returned to Main after six interactions." if passed else "The player ran out of time before reaching the first gate."
    verdict="Passed on the corrected commit" if passed else "Failure reproduced automatically"
    test_panels+=f"""<div data-report="{key}" {("hidden" if passed else "")}><div class="checks-split">
<div class="check-preview">
<div class="eyeline">STUDIO &nbsp; / &nbsp; {sum(bool(x["passed"]) for x in requests)} OF 4 PASSED</div>
<textarea readonly spellcheck="false" aria-label="English checks for {outcome['limit']} seconds" rows="5">{e(request_text)}</textarea>
<button class="paste-suite">Copy checks</button> <span class="copied" role="status"></span>
</div>
<div class="check-readout">
<div class="eyeline">PLAYER &nbsp; / &nbsp; {outcome['limit']} S LIMIT</div>
<p><strong>{metrics}</strong></p><p>{finding}</p>
<p class="stamp">Commit &nbsp; {job_row["commit"][:10]}<br>{verdict}</p>
</div></div>
<details class="recorded"><summary><span>See the recorded editor result</span></summary>
<div class="panel"><img width="1280" height="800" src="{embedded('checks-'+photo+'.webp')}" alt="{e(finding)}"></div></details></div>"""

room_image=""
room_path=docs/"measurements/11-room.webp"
if room_path.is_file():
    from level_report import media
    room_image=f'<div class="journey"><img src="{media(room_path)}" alt="Art classroom with an individually editable table and chairs in Grove Studio"></div>'

page.append(f'''<div class="brand"><span>GROVE &nbsp; / &nbsp; ENGINE TRACKER</span><span>CP {e(data["release"])} · {data["as_of"]}</span></div>
<h1>Place a cube and build a room</h1>
<p class="lead">{e(data["summary"])}</p>
{room_image}\n<div class="stats"><div><strong>{len(latest)}</strong><span>Enhancements</span></div><div><strong>{todo}</strong><span>Tracked open {"item" if todo==1 else "items"}</span></div><div><strong>{tested} / {len(current_keys)}</strong><span>CP{e(data["release"])} groups passed</span></div></div>
<p class="hint">{n} capabilities verified across {len(systems)} systems. {closed} passed their original acceptance tests. No earlier gaps closed. <a href="#evidence">Inspect the test results</a>.</p>
{remaining_html}
<h2>Enhancements in {e(data["release"])}</h2><section class="gaps">{cards}</section>{highlights}
<h2>Historical studies</h2>
<div class="jump"><a href="#levels">Design a tower</a><a href="#editor8">Inspect floors</a><a href="#plays8">Playthroughs 08</a><a href="#district8">Visit High Line</a><a href="#workbench">Try the sun</a><a href="#games7">Playthroughs</a><a href="#make7">Copy English</a><a href="#model7">Model results</a><a href="#production">Try six paths</a><a href="#restore">Watch the saves</a><a href="#author">Try the English</a><a href="#surfaces">Compare surfaces</a><a href="#arcade-run">Walk the gateway</a><a href="#artwork">Earlier designs</a><a href="#saved-checks">Compare checks</a><a href="#starter-checks">Try 14 examples</a><a href="#route">Watch the trip</a><a href="#review">Review the quest</a><a href="#direction">Compare performances</a><a href="#calculator">Budget calculator</a><a href="#work">All {len(systems)} systems</a><a href="#findings">Test highlights</a><a href="#roadmap">Checkpoints</a><a href="#evidence">Verification record</a></div>
<h2>10 · Desktop setup and first projects</h2>{launch_panel}
<h2>09 · Resident routes</h2>{travel_panel}\n<h2>08 · Walkable structures</h2>{level_panel}\n<h2>07 · Custom mechanics</h2>
{component_panel}
{production_panel}
{surface_panel}
{collection_panel}
<h2 id="saved-checks">Earlier trial · What changed between the two runs?</h2>
<section class="journey" id="rerun">
<div class="eyeline">RETURN SIGNAL &nbsp; / &nbsp; SAME SAVED WORLD</div>
<p>Grove tested one trip twice. The only change was the time allowed to finish it. Select a run to inspect what happened in Studio and on the private Git host.</p>
<div class="compare-switch" role="group" aria-label="Compare recorded runs">
<button data-run="failure" aria-pressed="true">1 second &nbsp; · &nbsp; Failed</button>
<button data-run="success" aria-pressed="false">60 seconds &nbsp; · &nbsp; Passed</button>
</div>
{test_panels}
<details id="recovery"><summary><span>Did the original failure survive the fix?</span></summary><div class="panel">
<p>Yes. The Git worker checked out the failed revision, ran its two checks and repeated the failed trip immediately. After the correction passed, a different checkout restored the original commit from a Git bundle. The timeout repeated at the same physics tick. The corrected project stayed intact.</p>
<p>Studio included two additional checks for a lantern and a prop limit. The world, route and deadline matched across both environments. The optional GitHub Actions workflow has only been tested locally.</p>
<small>{refs(["checks_render","git_ci","worker_full","workflow_shell"])}</small></div></details>
<p class="hint">To try this, open an empty project, apply <strong>Project → Plan &amp; test · Return Signal</strong> and open <strong>Project → Game checks</strong>. Paste the four lines above, then choose <strong>Run checks</strong>.</p>
</section>
<h2 id="starter-checks">What should stay true in your game?</h2>
<section class="journey" id="starters">
<div class="chooser"><label for="choose-game" class="eyeline">EXAMPLE PROJECT</label><select id="choose-game">{suite_options}</select></div>
<p>Open the matching example in a separate project. Copy these four lines into <strong>Project → Game checks</strong> and choose <strong>Run checks</strong>. Adapt the names and limits for your own scenes.</p>
<div class="checks-split"><div class="check-preview">
<small id="source-name"></small>
<textarea id="starter-text" rows="4" spellcheck="false" readonly aria-label="Example game checks"></textarea>
<button id="starter-copy">Copy checks</button> <span class="hint" id="starter-note" role="status"></span>
</div>
<div class="check-readout" aria-live="polite">
<div class="eyeline">RECORDED RESULTS &nbsp; / &nbsp; 4 PASSED</div><ol id="starter-results"></ol>
<div class="eyeline">AFTER RENAMING ONE OBJECT</div><p class="missing" id="starter-missing"></p>
</div></div>
<p class="hint">Across 14 projects, all 56 checks passed, including 11 player runs. Line two caught the renamed object in each private copy. <a href="#test-example_checks">Inspect the results</a></p>
</section>
<script type="application/json" id="suite-data">{suite_data}</script>

<h2 id="route">Can the player get home?</h2>
<section class="journey" aria-label="Return Signal test">
<p class="eyeline">RETURN SIGNAL &nbsp; / &nbsp; FROM THE EMPTY SKY</p>
<p>“To complete Return Signal, light Sol, activate Pulse and return to Main.”</p>
<div class="trip-grid">
<div><video id="walk" playsinline muted preload="auto" controls width="800" height="500" poster="{embedded('walk.webp')}" src="{embedded('return.webm')}" aria-label="Recorded Godot replay of the three-scene journey"></video>
<p id="trip-status">Main · Follow the gate into Grove.</p></div>
<div><div class="eyeline">JUMP TO AN INTERACTION</div><div id="stops">{stop_buttons}</div></div>
</div>
<p class="trip-metrics"><b>Passed</b> &nbsp; {trial["ticks"]/60:.2f} of 60 seconds &nbsp; · &nbsp; {trial["meters"]:.2f} m &nbsp; · &nbsp; 6 interactions &nbsp; · &nbsp; 2 return passages added</p>
<p>The first plan only went outward. Grove proposed passages from Pier to Grove and Grove to Main. It treated “light” as using the lantern. A visible flame would need a separate instruction.</p>
<details><summary><span>Read the original request and review the draft</span></summary>
<div class="panel"><p class="callout">{e(sample_request)}</p><p>Grove built the locations and objects first, then revisited sentence 1. Inspect the player test before applying the plan. You can also add “Do not add return paths.” to refuse a repair.</p><img src="{embedded('goal.webp')}" alt="Godot lists the goal after its dependencies."></div></details>
<details id="timeout"><summary><span>Change the limit to one second</span><em>Apply blocked</em></summary><div class="panel">
<p>On the same draft, the player covered {timeout["meters"]:.1f} m in {timeout["ticks"]} physics ticks. The deadline expired before the first gate. Grove kept the saved project intact. Restoring the 60-second limit and testing again enabled Apply.</p>
<img src="{embedded('blocked.webp')}" alt="The Godot draft fails the one-second deadline. Apply is unavailable."></div></details>
<small>{refs(["plan_render","plan_film","plan_play_test"])}</small>
</section>
<h2 id="review">Does the result match the request?</h2>
<section class="journey"><p class="eyeline">LINEN RUN &nbsp; / &nbsp; LOCAL MODEL TRIAL</p>
<p class="callout">{e(delivery_request)}</p>
<div class="cols"><div><h3>Requested edits</h3><p>Grove created Gallery and Mill. The writing specialist supplied the exact line “Follow the river to the mill.” The texture specialist chose wood. The player collected one Bobbin and completed Sylvie’s quest for 17 XP.</p></div>
<div><h3>Decisions to review</h3><p>Grove added two return passages to make delivery possible. It also gave Sylvie two lines, beginning with “Can you bring me something?” Every record that existed before this request stayed unchanged. Both runs produced the same draft.</p></div></div>
<p class="hint">The tested route covered 36.94 m in 18.23 seconds. Check whether the inferred route and dialogue suit the design. Human acceptance of fresh requests remains open.</p>
<details><summary><span>Inspect all 14 additions in this trial</span></summary><div class="panel"><pre>{e(delivery_diff)}</pre></div></details>
<small>{refs(["plan_live","plan_trials","plan_long"])}</small></section>

<h2 id="direction">One line, two performances</h2>
<section class="compare" id="showcase" aria-label="Review Night Signal">
<p class="hint">Try “Give Signal a surprised expression at 85 percent.” Both takes use Mira’s original voice. Choose a sound below to freeze both faces on the same frame.</p>
<div class="faces"><div class="takes"><b>Worried · 100%</b><b>Surprised · 85%</b></div>
<video preload="auto" playsinline aria-label="Two facial expressions on the same English line from Night Signal" aria-describedby="transcript" id="twins" src="{comparison}" width="960" height="480" controls></video>
<div class="transcript" id="transcript">“Wait. Did you hear that? Three bells, then a whistle.”</div></div>
<div id="pair"><button id="watch" type="button">Play line</button><input type="range" id="playhead" min="0" max="{timeline[-1][0]}" value="0" step="0.001" aria-label="Scrub both performances"><output id="sound">0.00 s · PAU / Rest</output></div>
<div id="beats"><button data-phone="W">W in wait</button><button data-phone="AE">A in that</button><button data-phone="B">B in bells</button><button data-phone="S">S in whistle</button></div>
<small id="playnote">Captured in Godot at 24 frames per second. Select a sound or drag the slider to pause. The sound label follows the recording.</small>
<details><summary><span>Inspect both takes at 1.75 seconds</span></summary><div class="panel">
<input type="radio" name="mood" id="concern" checked><label for="concern">Worried</label>
<input type="radio" name="mood" id="surprise"><label for="surprise">Surprised</label>
<figure class="cast"><img width="1280" src="{still('worried')}" alt="Mira looks worried on the TH sound in three."><figcaption>Original direction. Notice the inner eyebrows and corners of the mouth.</figcaption></figure>
<figure class="pair"><img width="1280" src="{still('surprised')}" alt="Mira looks surprised on the TH sound in three."><figcaption>Proposed direction. The eyes open wider while the cursor remains on the same sound.</figcaption></figure>
</div></details></section>
<script id="timing" type="application/json">{json.dumps(timeline)}</script>

<h2>Texture tools</h2>
<details><summary><span>Texture study · One shared finish, two outcomes</span></summary><div class="panel">
<section class="compare" aria-label="Glaze Study before and after activating Bloom">
<input type="radio" name="finish" id="blue" checked><label for="blue">Before</label>
<input type="radio" name="finish" id="brass"><label for="brass">After pressing E</label>
<figure class="cast"><img width="1280" style="height:auto" src="{still('blue')}" alt="Glaze Study in Godot. The bottle at left and the central vase both have blue and white ceramic finishes."><figcaption>Bloom and Echo share the same cobalt layer. The nine objects use four layers and 682.7 KiB. Select “After pressing E” to see what changes.</figcaption></figure>
<figure class="pair"><img width="1280" style="height:auto" src="{still('brass')}" alt="The tall vase in the center has turned to brass. The ceramic bottle to the left and the green urn to the right retain their original finishes."><figcaption>Only Bloom changes. Echo keeps its blue ceramic slot. One new brass layer brings allocation to 853.3 KiB within the 1 MiB cap.</figcaption></figure>
</section>
<section class="trial" aria-label="Observed texture demand in Glaze Study">
<h3>What fits in 384 KiB?</h3>
<small>Measured in the same scene at two resolutions. The camera looked at nine props with four active materials.</small>
<div class="label"><span>128 px · 3 of 9 props textured</span><b>341.3 KiB</b></div>
<div class="bar" aria-hidden="true"><i style="width:{100*meter['limited'][3]/meter['limited'][4]:.2f}%;background:var(--gold)"></i></div>
<div class="label"><span>64 px · 9 of 9 props textured</span><b>170.7 KiB</b></div>
<div class="bar" aria-hidden="true"><i style="width:{100*meter['reduced'][3]/meter['reduced'][4]:.2f}%"></i></div>
<p>At 128 pixels the two nearest materials fit. Distant props used their original materials. Lowering the resolution freed enough space for all four finishes.</p>
<small>Both texture arrays and their mip levels count toward this limit. The meter excludes driver overhead, working memory and other scene assets. {refs(["texture_render","texture_studio_test","texture_stream_render"])}</small>
</section>
</div></details>
<section class="trial" id="calculator" aria-label="Texture budget calculator">
<h3>Plan a texture budget</h3>
<p>Estimate how many distinct materials fit at one resolution. Copies of the same recipe can share a slot. Try these commands in Grove’s English mode.</p>
<div class="inputs"><label>Budget in KiB<input id="kib" type="number" min="16" max="65536" step="1" value="384"></label>
<label>Resolution cap in px<select id="pixels"><option>32</option><option selected>64</option><option>128</option><option>256</option></select></label>
<label>Uploads per frame<input id="rate" type="number" min="1" max="16" value="1"></label>
<label>Layers per atlas<input id="slots" type="number" min="1" max="16" value="4"></label>
<label>Radius in meters<input id="radius" type="number" min="1" max="8192" step="0.1" value="24"></label>
<label>Pack storage<select id="codec"><option selected>Zstd</option><option>Raw</option></select></label>
<label>In-game monitor<select id="monitor"><option selected>Show</option><option>Hide</option></select></label></div>
<div id="prediction" role="status">9 layers at 64 px · 43,688 bytes per layer</div>
<textarea aria-label="Commands to paste into Grove" id="commands" readonly rows="7" spellcheck="false">Set texture resolution to 64 pixels.
Set the texture budget to 384 KiB.
Upload 1 texture per frame.
Use 4 layers per atlas.
Stream textures within 24 meters.
Set texture compression to Zstd.
Show texture stats.</textarea>
<button id="copy">Copy commands</button><span id="copyStatus" role="status"></span>
<p><small>Equal-size estimate for the atlas alone. Grove allocates layers on demand. Project resolution is a cap. A smaller source stays smaller, and reserved empty layers count. Zstd reduces file size without changing this estimate.</small></p>
</section>

<h2 id="work">Work by system</h2>
<nav><input id="q" type="search" placeholder="Find textures, geometry, voices…" aria-label="Filter systems"><button id="all">Expand all</button></nav><section id="systems">''')
for s in systems:
    done=""
    for x in sorted(s["verified"],key=version,reverse=True):
        info=f'<br><small>{e(x["scope"])}<br>{refs(x["evidence"])}</small>' if x.get("scope") else ""
        done+=f'<li>{e(x["deliverable"])}<br><small>CP{version(x)} · {x["closed"]}</small>{info}</li>' 
    rest="".join(f'<li>{"Optional model benchmark · " if s["id"]=="G14" else ""}{e(x)}</li>' for x in s["remaining"])
    if s.get("acceptance_pending"): rest+=f'<li>Qualification pending · {e(s["acceptance_pending"])}</li>'
    if s.get("closure_summary"): rest+=f'<li>Passed · {e(s["closure_summary"])}</li>'
    evidence=" · ".join(f'<a href="#test-{t.replace(" ","-")}">{e(t)}</a>' for t in s["evidence"])
    page.append(f'''<details class="system" id="{s['id']}"><summary><b>{s['id']}</b><span>{e(s['name'])}</span><em class="{'done' if s['closed_on'] else ''}">{e(s['status'])} {s['closed_on'] or ''}</em></summary>
    <div class="panel"><p>{e(s["now"])}</p><small>Earlier Grove · {e(s["previous"])}</small>
    <div class="cols"><div><h3>Verified</h3><ul class="verified">{done}</ul></div><div><h3 style="color:var(--gold)">{"Acceptance evidence" if s["status"]=="Closed" else "Still open"}</h3><ul>{rest}</ul></div></div>
    <div class="callout"><strong>Closure test</strong><br>{e(s["closure_test"])}</div>
    <p><strong>Next</strong> &nbsp; {e(s["next"])}</p><small>Evidence &nbsp; {evidence}</small></div></details>''')
page.append('</section><p id="empty" hidden>No matching systems.</p><h2 id="roadmap">Checkpoints</h2>')
for c in data["milestones"]:
    page.append(f'''<details><summary><b>{c['id']:02d}</b><span>{e(c['name'])}</span><em class="{'done' if c['date'] else ''}">{e(c['status'])}</em></summary><div class="panel">{e(c['test'])}<p>{e(c.get("observation",""))}</p><small>{refs(c.get("evidence",[]))}</small><br><small>{c['date'] or ('Testing in progress. No closure date.' if c['status']=='In progress' else 'Proposed scope. No date set.')}</small></div></details>''')
page.append(f'''<h2 id="evidence">Verification record</h2><p class="hint">Godot {e(report['engine'])} · {report['platform']}. {len(report["results"])} automated groups including scale tests. CP11 room model tests use scripted replies. CP10 renderer, compatibility, memory and release studies and CP07 live model runs are historical and excluded from this total.</p>''')
for t,r in results.items():
    page.append(f'''<details id="test-{t.replace(" ","-")}"><summary><span>{e(t)}</span><em class="done">{data["release"] if t in current_keys else "10" if t in prior10 else "09" if t in prior9 else "08" if t in prior8 else "07" if t in archived07 else ("06" if t in {"long_world","long_play","long_walk","continuity_studio","production_review"} else "05M" if t in {"coating_scale","coating_studio","portable_gallery","portable_exchange","arcade_walk"} else "05K" if t.startswith("atelier_") else "05L" if t.startswith("assembly_") else "05J")} · {"Passed" if r["passed"] else "Failed"}</em></summary><div class="panel"><pre>{e(r["output"] or "Game pack loaded in a clean working directory. The process exited successfully.")}</pre></div></details>''')
page.append('''<footer>Snapshot from docs/checkpoints.json, docs/checks.json and the stored compatibility, rendering, memory and page measurements in the project. Update the ledger after each checkpoint and regenerate with python3 tools/progress.py. No live connection or automatic updates.</footer></main>
<script>
const suiteData=JSON.parse(document.querySelector('#suite-data').textContent)
const picker=document.querySelector('#choose-game'), fieldExample=document.querySelector('#starter-text')
const exampleNote=document.querySelector('#starter-note')
function sizeSuite(){
 fieldExample.style.height='auto'
 fieldExample.style.height=(fieldExample.scrollHeight+4)+'px'
}
function selectSuite(){
 const row=suiteData[picker.value]
 document.querySelector('#source-name').textContent=row.fixture
 fieldExample.value=row.lines
 exampleNote.textContent=''
 document.querySelector('#starter-results').replaceChildren(...row.details.map(s=>{
  const item=document.createElement('li')
  item.textContent=s
  return item
 }))
 document.querySelector('#starter-missing').textContent=row.rename
 sizeSuite()
}
picker.value='prism_garden'
picker.addEventListener('change',selectSuite)
window.addEventListener('resize',sizeSuite)
selectSuite()
const records=document.querySelector('#rerun')
for(const step of records.querySelectorAll('[data-run]'))step.onclick=()=>{
 for(const t of records.querySelectorAll('[data-run]'))t.setAttribute('aria-pressed',t===step?'true':'false')
 const shown=records.querySelector('[data-report]:not([hidden]) details').open
 for(const part of records.querySelectorAll('[data-report]')){
  part.hidden=part.dataset.report!==step.dataset.run
  part.querySelector('details').open=shown
  part.querySelector('.copied').textContent=''
 }
}
for(const btn of document.querySelectorAll('#rerun .paste-suite,#starter-copy'))btn.onclick=async()=>{
 const field=btn.parentElement.querySelector('textarea')
 const message=btn.nextElementSibling
 field.focus()
 field.select()
 try {await navigator.clipboard.writeText(field.value);message.textContent='Copied.'}
 catch {message.textContent='Text selected. Use Copy on your device.'}
}
const clip=document.querySelector('#twins'), timeline=JSON.parse(document.querySelector('#timing').textContent)
const play=document.querySelector('#watch'),scrub=document.querySelector('#playhead'),label=document.querySelector('#sound')
const beats=[...document.querySelectorAll('#beats button')],note=document.querySelector('#playnote')
function frame(){
 const t=clip.currentTime, i=timeline.findIndex(mark=>t<mark[0]),entry=timeline[i<0?timeline.length-1:i]
 label.textContent=t.toFixed(2)+' s · '+entry[1]+' / '+entry[2]
 scrub.value=t
 for (const button of beats)button.setAttribute('aria-pressed',String(entry[1]===button.dataset.phone))
}
function update(){
 frame()
 if(!clip.paused&&!clip.ended)requestAnimationFrame(update)
}
function hold(t){clip.pause();clip.currentTime=t;frame()}
function fallback(){
 note.textContent='If playback is unavailable, open the two Studio images below. The full performance can also be played in the Night Signal example.'
 clip.controls=true
}
clip.onerror=fallback
if(clip.error||!clip.canPlayType('video/webm'))fallback()
else{
 clip.controls=false
 play.onclick=async()=>{if(!clip.paused){clip.pause();return}try{if(clip.ended)clip.currentTime=0;await clip.play()}catch(e){fallback()}}
 clip.onclick=()=>play.click()
 clip.onplay=()=>{play.textContent='Pause';update()}
 clip.onpause=()=>{play.textContent=clip.ended?'Replay':'Play line';frame()}
 clip.onended=()=>{play.textContent='Replay';frame()}
 clip.onseeked=frame
 scrub.oninput=()=>hold(+scrub.value)
 for(const button of beats)button.onclick=()=>{
  const j=timeline.findIndex(mark=>mark[1]===button.dataset.phone)
  const middle=(timeline[j-1][0]+timeline[j][0])/2
  hold((Math.round(middle*24)+0.1)/24)
 }
 frame()
}
const walk=document.querySelector('#walk'), stops=Array.from(document.querySelectorAll('#stops button'))
function tripState(){
 const now=walk.currentTime
 let i=stops.findIndex(btn=>Number(btn.dataset.end)>now)
 if(i<0)i=stops.length-1
 stops.forEach((btn,k)=>btn.setAttribute('aria-current',k===i?'step':'false'))
 document.querySelector('#trip-status').textContent=walk.ended?'Complete · The player returned to Main.':stops[i].dataset.caption
}
stops.forEach((btn,i)=>btn.addEventListener('click',()=>{
 walk.pause()
 walk.currentTime=Math.max(i===0?0:Number(stops[i-1].dataset.end)+0.05,Number(btn.dataset.end)-0.75)
 tripState()
}))
for(const event of ['loadedmetadata','seeked','timeupdate','ended'])walk.addEventListener(event,tripState)
tripState()
const calculator=document.querySelector('#calculator')
if(calculator){
 const get=id=>document.querySelector('#'+id)
 const limit=get('kib'),side=get('pixels'),rate=get('rate'),cmd=get('commands'),copy=get('copy'),info=get('prediction'),message=get('copyStatus')
 function recalc(){
  const n=Number(side.value),b=Number(limit.value),u=Number(rate.value),bytes=8*(4*n*n-1)/3,fit=Math.floor(b*1024/bytes)
  const slots=Number(get('slots').value),radius=Number(get('radius').value),codec=get('codec').value,monitor=get('monitor').value
  cmd.value='';copy.disabled=true;message.textContent=''
  if(!Number.isInteger(b)||b<16||b>65536){info.textContent='Use a whole budget from 16 to 65,536 KiB.';return}
  if(!Number.isInteger(u)||u<1||u>16){info.textContent='Use 1 to 16 whole uploads per frame.';return}
  if(!Number.isInteger(slots)||slots<1||slots>16){info.textContent='Use 1 to 16 layers per atlas.';return}
  if(!Number.isFinite(radius)||radius<1||radius>8192||!Number.isInteger(radius*10)){info.textContent='Use a radius from 1 to 8,192 meters with at most one decimal place.';return}
  if(!fit){info.textContent='One '+n+' px layer needs at least '+Math.ceil(bytes/1024)+' KiB. Increase the budget or pick a smaller tile.';return}
  info.textContent=fit.toLocaleString('en-US')+' layer'+(fit===1?'':'s')+' at '+n+' px · '+bytes.toLocaleString('en-US')+' bytes per layer · '+Math.ceil(fit/slots).toLocaleString('en-US')+' atlas page'+(fit<=slots?'':'s')+' if all slots are used'
  const size='Set texture resolution to '+n+' pixels.',budget='Set the texture budget to '+b+' KiB.'
  const lines=b>=683?[budget,size]:[size,budget]
  cmd.value=lines.concat(['Upload '+u+' texture'+(u===1?'':'s')+' per frame.','Use '+slots+' layer'+(slots===1?'':'s')+' per atlas.','Stream textures within '+radius+' meters.','Set texture compression to '+codec+'.',monitor+' texture stats.']).join('\\n')
  copy.disabled=false
 }
 calculator.oninput=recalc
 copy.onclick=async()=>{cmd.select();try{await navigator.clipboard.writeText(cmd.value);message.textContent='Copied'}catch(e){message.textContent='Selected. Use your device’s Copy command.'}}
 recalc()
}
const rows=[...document.querySelectorAll('.system')],q=document.querySelector('#q'),toggle=document.querySelector('#all')
q.oninput=()=>{toggle.textContent="Expand all";for (const d of rows)d.hidden=!d.textContent.toLowerCase().includes(q.value.trim().toLowerCase());document.querySelector('#empty').hidden=rows.some(d=>!d.hidden);if(rows.some(d=>!d.hidden)&&rows.every(d=>d.hidden||d.open))toggle.textContent="Collapse all"}
toggle.onclick=()=>{const open=rows.some(d=>!d.hidden&&!d.open);for(const d of rows)if(!d.hidden)d.open=open;toggle.textContent=open?'Collapse all':'Expand all'}
function jump(){let item=document.getElementById(location.hash.slice(1));if(item?.tagName==='DETAILS'){if(item.hidden){q.value='';q.oninput()}item.open=true;item.scrollIntoView()}}
window.addEventListener('hashchange',jump);jump()
window.onbeforeprint=()=>document.querySelectorAll('details').forEach(d=>d.open=true)
</script></html>''')
(docs/"Grove-Progress.html").write_text("".join(page))
print(f"Checkpoint {data['release']} · {n} capabilities checked, {todo} open {'item' if todo==1 else 'items'}, {closed}/{len(systems)} complete systems.")

