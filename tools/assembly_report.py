"""Validate the eight workshop designs, their sources and release evidence."""
import gzip
import json
import re
from base64 import b64encode
from hashlib import sha256
from zipfile import ZipFile

def digest(path):
    return sha256(path.read_bytes()).hexdigest()

def assembly(docs, report, results):
    d=docs/"measurements"
    def historical(path):
        archive=docs/"history/CP05L"/(path+".txt")
        return digest(archive if archive.exists() else docs.parent/path)
    def measure(name):
        obj=json.loads((d/f"05L-{name}.json").read_bytes())
        assert obj["source_sha256"]==report["source_sha256"] and obj["engine"]==report["engine"]
        assert obj["passed"] and not obj.get("errors") and not obj.get("failures")
        for path,h in obj["scripts"].items():
            assert historical(path)==h,path
        results["assembly_"+name]={"passed":True,"output":json.dumps(obj,ensure_ascii=False,indent=2)}
        return obj
    challenge=measure("briefs")
    link=challenge["link"]
    assert link["passed"] and link["target"]=="station" and link["shape"]=="Lyra" and link["flag"] and link["triangles"]==5640
    assert challenge["frames"]==8 and len(challenge["items"])==2
    assert challenge["before_palette_fix"]["items"][1]["english_error"]
    for item,earlier in zip(challenge["items"],challenge["before_palette_fix"]["items"]):
        assert item["source"]==earlier["source"] and item["same"] and not item["english_error"] and not item["brief_error"]
    prompts={it["id"]:it["prompt"] for it in challenge["items"]}
    run=measure("scale")
    assert run["placements"]==768 and run["world_props"]==774 and run["originals"]==len(run["families"])==6
    assert sum(x["parts"] for x in run["families"].values())==207
    assert run["recipes"]==run["unique_geometry"]==run["unique_millimeter_sets"]==384
    assert run["duplicate_mesh_requests"]==run["shared_meshes"]==run["draw_meshes"]==1152
    assert run["checks"]>=11331 and run["restyled"]==63
    assert run["geometry_sha256"]==run["rebuilt_geometry_sha256"]
    assert run["reused_payload_pages"]==103 and run["selected_reused_pages"]==111 and run["payload_pages"]==112
    assert run["triangles"]==[2227456,822784,430592] and run["peak_triangles"]<=8192
    assert run["far_reduction_percent"]==round(100*(1-run["triangles"][2]/run["triangles"][0]),2)==80.67
    assert all(run[k]==0 for k in ("invalid_vertices","invalid_normals","invalid_tangents","invalid_uvs","degenerate_faces"))
    ui=measure("studio")
    assert ui["checks"]>=56 and ui["draws"]>800
    for key,img in ui["frames"].items():
        assert digest(d/f"05L-{key}.webp")==img["sha256"] and ui["events"][key]<img["frame"]<ui["draws"]
    show=measure("gallery")
    world=d/"05L-Workshop-Eight.json"
    assert digest(world)==show["world_sha256"] and digest(d/"05L-Workshop-Eight.pck")==show["pack_sha256"]
    props=json.loads(world.read_bytes())["props"]
    assert show["pack"]["passed"] and len(show["items"])==show["pack"]["instances"]==len(props)==8
    assert show["frames"]==32 and show["pack"]["totals"]==[sum(x["counts"][i] for x in show["items"]) for i in range(3)]
    test=measure("exchange")
    path=d/"05L-models.zip"
    sample=test["sample"]
    assert digest(path)==sample["sha256"] and sample["files"]==sample["blender_imports"]==test["cli"]["files"]==24
    assert sample["by_level"]==[8,8,8] and sample["triangles"]==show["pack"]["totals"]
    lines=['Call the game "Workshop Eight".','Disable combat, inventory, journal and progression.','Start in Main at (0, 7).']
    with ZipFile(path) as z:
        manifest=json.loads(z.read("manifest.json"))
        index={item["path"]:item for item in manifest["files"]}
        assert len(index)==24 and set(sample["verified_meshes"])=={f["sha256"] for f in index.values()}
        names={item["id"]:item for item in manifest["instances"]}
        for item in show["items"]:
            key=item["id"]
            record=item["record"]
            assert record==props[key]==names[key]["record"]
            if key in prompts:
                src=d/f"05L-{key}-first.txt"
                item["prompt"]=prompts[key]
                proof=next(it for it in challenge["items"] if it["id"]==key)
                assert digest(src)==proof["source"] and proof["triangles"]==item["counts"]
            else:
                src=docs.parent/f"addons/grove/patterns/{key}.txt"
                design=ui["designs"][key]
                assert sha256(src.read_bytes().strip()).hexdigest()==design["source"] and design["parts"]==len(record["mesh"]["design"]["parts"])
                assert design["triangles"]==item["counts"][0]
            text=src.read_text().strip()
            if key in prompts:
                text=text.replace("at (0, 0)","at (9, -3)" if key=="lens" else "at (9, 3)",1)
            lines.append(text)
            item["command"]=re.sub(r" at \(-?\d+, -?\d+\)"," at (0, 0)",text,count=1)
            item["models"]=[]
            for i,name in enumerate(names[key]["files"]):
                blob=z.read(name)
                assert sha256(blob).hexdigest()==index[name]["sha256"] and blob.startswith(b"glTF")
                assert index[name]["triangles"]==item["counts"][i] and index[name]["level"]==2-i
                item["models"].append(b64encode(gzip.compress(blob,compresslevel=6,mtime=0)).decode())
            for view,h in item["images"].items():
                pic=d/f"05L-art/{key}-{view}.webp"
                assert digest(pic)==h
                item["images"][view]="data:image/webp;base64,"+b64encode(pic.read_bytes()).decode()
    recipe="\n".join(lines)+"\n"
    assert sha256(recipe.encode()).hexdigest()==show["brief_sha256"]
    assert recipe==(d/"05L-Workshop-Eight.txt").read_text()
    # Model adherence is a separate observation. Failed prompts never count
    # toward the passed test groups or production acceptance.
    trial=json.loads((d/"05L-inference.json").read_text())
    assert trial["proposals"]==3 and len(trial["trials"])==4 and trial["briefs_matched"]==0
    for p,h in trial["scripts"].items():assert historical(p)==h
    return {"entries":show["items"],"workshop":recipe.strip(),"trial":trial}

