"""Build the self-contained visual and collision comparison from measured output."""
from base64 import b64encode
from hashlib import sha256
import json
from zipfile import ZipFile

def digest(path):
    return sha256(path.read_bytes()).hexdigest()

def embedded(path,kind="image/webp"):
    return "data:"+kind+";base64,"+b64encode(path.read_bytes()).decode()

def surfaces(docs,report,results):
    d=docs/"measurements"
    def study(label,key):
        obj=json.loads((d/("05M-"+label+".json")).read_bytes())
        assert obj["source_sha256"]==report["source_sha256"] and obj["engine"]==report["engine"]
        assert obj["passed"] and not obj.get("errors") and not obj.get("failures")
        for path,h in obj["scripts"].items():
            archive=docs/"history/CP05M"/(path+".txt")
            assert digest(archive if archive.exists() else docs.parent/path)==h,path
        results[key]={"passed":True,"output":json.dumps(obj,indent=2,ensure_ascii=False)}
        return obj
    scale=study("scale","coating_scale")
    assert scale["checks"]>=46578 and scale["recipes"]==scale["unique_geometry"]==scale["shared_shapes"]==384
    assert scale["shared_meshes"]==scale["draw_meshes"]==1152
    assert scale["surfaces"]==scale["reopened_bindings"]==scale["twin_materials"]==3456
    assert scale["collision_levels"]==[128]*3 and scale["collision_triangles"]==[746496,239104,133376]
    assert scale["excluded_shapes"]==192 and scale["excluded_triangles"]==50176
    assert len(scale["patterns"])==12 and scale["unique_textures"]==36
    assert scale["placements"]==768 and scale["restyled"]==63
    assert scale["geometry_sha256"]==scale["rebuilt_geometry_sha256"]
    assert all(scale[k]==0 for k in ('invalid_vertices','invalid_normals','invalid_signs','projection_errors','degenerate_uvs','degenerate_faces','invalid_tangents','invalid_uvs'))
    ui=study("studio","coating_studio")
    assert ui["checks"]>=73 and ui["draws"]>770 and ui["collision"]=={"near":6564,"far":1384,"excluded":5892}
    assert ui["transfer"]["checks"]==99 and not ui["transfer"]["failures"]
    assert len((d/"05M-commands.txt").read_text().strip().splitlines())==42
    for key,row in ui["frames"].items():
        assert digest(d/("05M-"+key+".webp"))==row["sha256"] and ui["events"][key]<row["frame"]<ui["draws"]
    gallery=study("gallery","portable_gallery")
    world=d/"05M-Arcade.json"
    assert gallery["pack_sha256"]==digest(d/"05M-Arcade.pck") and gallery["world_sha256"]==digest(world)
    props=json.loads(world.read_bytes())["props"]
    assert gallery["frames"]==24 and len(gallery["items"])==len(props)==gallery["imported"]==6
    walk=study("walk","arcade_walk")
    assert walk["pack_sha256"]==gallery["pack_sha256"] and walk["checks"]>=25 and not walk["airborne_ticks"]
    assert walk["center_end_z"]<-2.9 and walk["return_end_z"]>3 and walk["collision_triangles"]==3488
    assert walk["nav"]["fitted_steps"]==1 and walk["nav"]["box_steps"]==3
    assert [row["stopped_ticks"] for row in walk["segments"] if row["stopped_ticks"]]==[40,40]
    assert walk["video_sha256"]==digest(d/"05M-walk.webm")
    export=study("exchange","portable_exchange")
    b=export["blender"]
    archive=docs.parent/"imports/Studio.zip"
    assert b["passed"] and b["probe_sha256"]==digest(d/"portable_blender.py")
    assert b["source_sha256"]==export["archive_sha256"]==gallery["archive_sha256"]==digest(archive)
    assert gallery["matched_entries"] and len(b["files"])==b["count"]==gallery["files"]==18
    assert b["total_surfaces"]==b["total_textured"]==90 and b["total_images"]==267
    assert b["total_tangent_corners"]==3*b["total_triangles"]==155208
    assert b["total_collision_triangles"]==3*sum(row["faces"] for row in gallery["items"])
    entries=[]
    with ZipFile(archive) as z:
        manifest=json.loads(z.read("manifest.json"))
        by_path={f['path']:f for f in manifest["files"]}
        by_id={f['id']:f for f in manifest["instances"]}
        imported={f['path']:f for f in b["results"]}
        assert set(by_path)==set(imported) and manifest["levels"]==[2,1,0]
        for row in gallery["items"]:
            k=row["id"]
            source=props[k]
            assert by_id[k]["record"]==source
            mesh=source["mesh"]
            for i,path in enumerate(by_id[k]["files"]):
                observed=imported[path]
                blob=z.read(path)
                assert blob.startswith(b"glTF") and sha256(blob).hexdigest()==observed["sha256"]==by_path[path]["sha256"]
                assert observed["triangles"]==row["counts"][i] and observed["surfaces"]==row["surfaces"][i]
                assert observed["collision_triangles"]==row["faces"]
            item={**row,"name":source["name"],"images":{},"bindings":{},"exclude":mesh["collision"].get("exclude",[])}
            for name,spec in mesh["surfaces"].items():
                item["bindings"][name]=spec["pattern"] if spec["pattern"]!="source" else "Filigree"
            item['parts']=[p['name'] for p in mesh["design"]["parts"]]
            for view,expected in row["images"].items():
                photo=d/"05M-art"/(k+"-"+view+".webp")
                assert digest(photo)==expected
                item["images"][view]=embedded(photo)
            entries.append(item)
    panel=(d/"portable_inspector.html").read_text()
    config=dict(entries=entries,patterns=scale["patterns"],walk=walk["segments"])
    for key in ("albedo","normal","orm"):
        panel=panel.replace("<!--"+key+"-->",embedded(docs.parent/"imports/Filigree"/(key+".png"),"image/png"))
    return panel.replace("<!--scene-data-->",json.dumps(config,separators=(",",":")).replace("<","\\u003c")).replace("<!--movie-->",embedded(d/"05M-walk.webm","video/webm"))
