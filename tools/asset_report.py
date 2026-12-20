"""Verify the preserved collection evidence and prepare the offline catalog."""
from base64 import b64encode
from hashlib import sha256
from pathlib import Path
from zipfile import ZipFile
import gzip
import json

def digest(path):
    return sha256(path.read_bytes()).hexdigest()

def canonical(value):
    # The console JSON uses Godot's standard float precision. The disk files
    # use full precision, including sub-picometer drift in decimal grid steps.
    return json.loads(json.dumps(value),parse_float=lambda value:round(float(value),10))

def catalog(docs, report, results, workshop):
    d=docs/"measurements"
    def measure(key, name):
        obj=json.loads((d/("05K-"+name+".json")).read_bytes())
        assert obj["source_sha256"]==report["source_sha256"] and obj["engine"]==report["engine"]
        assert obj["passed"] and not obj.get("failures") and not obj.get("errors")
        for file,h in obj["scripts"].items():
            archive=docs/"history/CP05K"/(file+".txt")
            assert digest(archive if archive.exists() else docs.parent/file)==h,file
        results["atelier_"+key]={"passed":True,"output":json.dumps(obj,ensure_ascii=False,indent=2)}
        return obj
    census=measure("census","census")
    assert census["seeds"]==196608 and census["checks"]==589826
    assert set(census["families"])=={"plants","cabinets","radios"}
    for stats in census["families"].values():
        assert stats["seeds"]==65536 and not stats["non_monotone"] and not stats["over_budget"]
        assert stats["max"][2]<=census["limit"]==8192
    scale=measure("scale","scale")
    assert scale["placements"]==1536 and scale["collections"]==24 and scale["recipes"]==scale["unique_geometry"]==384
    assert scale["shared_meshes"]==scale["duplicate_mesh_requests"]==3456
    assert scale["geometry_sha256"]==scale["rebuilt_geometry_sha256"] and scale["draw_meshes"]==1152
    assert scale["restyled"]==63 and scale["selected_reused_pages"]==215 and scale["reused_payload_pages"]==207
    assert scale["checks"]>=12717 and scale["triangles"][0]*4==scale["total_triangles"]
    assert all(scale[k]==0 for k in ("degenerate_faces","invalid_normals","invalid_vertices","invalid_tangents","invalid_uvs"))
    assert round(100*(1-scale["triangles"][2]/scale["triangles"][0]),2)==scale["far_reduction_percent"]==83.24
    ui=measure("render","studio")
    assert ui["checks"]>=43 and ui["draws"]>700
    for key,pic in ui["frames"].items():
        assert ui['events'][key]<pic['frame']<ui['draws'] and digest(d/f'05K-{key}.webp')==pic["sha256"]
    show=measure("gallery","gallery")
    assert digest(d/"05K-Studio-Twelve.pck")==show["pack_sha256"]
    assert digest(d/"05K-Studio-Twelve.json")==show["world_sha256"]
    props=json.loads((d/"05K-Studio-Twelve.json").read_text())["props"]
    assert show["pack"]["passed"] and show["pack"]["instances"]==len(props)==len(show["items"])==12 and show["frames"]==48
    assert show["pack"]["totals"]==[sum(item['counts'][i] for item in show['items']) for i in range(3)]
    assert list(ui["detail"][i] for i in ["near","mid","far"])==show["items"][0]["counts"]
    exchange=measure("exchange","exchange")
    assert exchange["godot"]["passed"] and exchange["scale"]["files"]==exchange["godot"]["files"]==754
    assert exchange["cli"]["files"]==exchange["sample"]["files"]==36
    for mode,amount,counts in [("sample",12,[12,12,12]),("scale",256,[256,256,242])]:
        run=exchange[mode]
        assert run["instances"]==amount and run["by_level"]==counts
        assert run["files"]==run["blender_imports"]==len(set(run["verified_meshes"]))==sum(counts)
    path=d/"05K-models.zip"
    assert digest(path)==exchange["sample"]["sha256"]
    with ZipFile(path) as z:
        manifest=json.loads(z.read("manifest.json"))
        names={x["id"]:x for x in manifest["instances"]}
        index={x["path"]:x for x in manifest["files"]}
        assert len(names)==12 and len(index)==36
        assert set(exchange["sample"]["verified_meshes"])=={f["sha256"] for f in index.values()}
        for item in show["items"]:
            obj=item["record"]
            key=item["id"]
            assert canonical(obj)==canonical(props[key])==canonical(names[key]["record"])
            item["models"]=[]
            for i,name in enumerate(names[key]["files"]):
                file=index[name]
                blob=z.read(name)
                assert sha256(blob).hexdigest()==file["sha256"] and blob.startswith(b"glTF")
                assert file["triangles"]==item["counts"][i] and file["level"]==2-i
                item["models"].append(b64encode(gzip.compress(blob,compresslevel=6,mtime=0)).decode())
            for view,h in item["images"].items():
                src=d/f"05K-art/{key}-{view}.webp"
                assert digest(src)==h
                item["images"][view]="data:image/webp;base64,"+b64encode(src.read_bytes()).decode()
            mesh=obj["mesh"]
            noun={"plants":"potted plant","radios":"radio","cabinets":"cabinet"}[mesh["kind"]]
            prompt=f'Create a {noun} named "{obj["name"]}" at (0, 0) with seed {int(mesh["seed"])} and {mesh["palette"]} palette.'
            for channel,color in mesh.get("inks",{}).items():
                prompt+=f'\nSet the {channel} color of {obj["name"]} to {color}.'
            if mesh["locked"]:prompt+=f'\nLock the design of {obj["name"]}.'
            item["command"]=prompt
    content={**workshop,"entries":workshop["entries"]+show["items"],"brief":(d/"atelier.brief.txt").read_text().strip()}
    return (d/"atelier_inspector.html").read_text().replace("<!--HIGHLIGHT-->","data:image/webp;base64,"+b64encode((d/"05L-highlight.webp").read_bytes()).decode()).replace("<!--PROTECTED-->","data:image/webp;base64,"+b64encode((d/"05K-protected.webp").read_bytes()).decode()).replace("<!--CATALOG-->",json.dumps(content,ensure_ascii=False,separators=(",",":")).replace("<",r"\u003c"))

