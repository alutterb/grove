"""Independent Blender check. Run from the directory containing manifest.json."""
import bpy
import json
from pathlib import Path
import hashlib
import math

manifest=json.loads(Path("manifest.json").read_text())
verified=[]
for entry in manifest["files"]:
    bpy.ops.wm.read_factory_settings(use_empty=True)
    src=Path(entry["path"]).resolve()
    assert src.is_relative_to(Path("meshes").resolve()) and src.suffix==".glb"
    assert hashlib.sha256(src.read_bytes()).hexdigest()==entry["sha256"]
    ok=bpy.ops.import_scene.gltf(filepath=str(src))
    assert ok=={"FINISHED"} and len(bpy.context.scene.objects)==1
    obj=next(iter(bpy.context.scene.objects))
    assert obj.type=="MESH" and len(obj.data.polygons)==entry["triangles"]
    assert len(obj.data.uv_layers)==len(obj.data.color_attributes)==1
    assert all(math.isfinite(t) for x in obj.data.uv_layers[0].data for t in x.uv)
    assert all(math.isfinite(t) and 0<=t<=1.00001 for x in obj.data.color_attributes[0].data for t in x.color)
    obj.data.calc_loop_triangles()
    assert all(t.area>0 and all(math.isfinite(x) for x in t.normal) for t in obj.data.loop_triangles)
    x,y,z=entry["recipe"]["size"]
    assert all(abs(a-b)<1e-4 for a,b in zip(obj.dimensions,(x,z,y)))
    verified.append(entry["sha256"])
print("ATELIER_BLENDER",json.dumps(dict(passed=True,version=bpy.app.version_string,files=verified)))
