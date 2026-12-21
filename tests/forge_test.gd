extends SceneTree
## Procedural geometry and a GLB assembled in memory. No external files or importer required.
const Forge=preload("res://runtime/forge.gd")
const Reader=preload("res://addons/grove/import_mesh.gd")
const Art=preload("res://runtime/art.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Nav=preload("res://runtime/navigation.gd")
const State=preload("res://runtime/state.gd")
const CREDIT="Grove test tetrahedron · created here"
var file="user://forge-%s.glb"%Time.get_ticks_usec()
var checks=0
var failed=0

func expect(ok:bool,msg:String):
	checks+=1
	if not ok:
		printerr("FAILED: ", msg)
		failed+=1

func _geometry(spec:Dictionary):
	var prop={"name":"Target","kind":"box","pos":[0,0],"zone":"main","mesh":spec}
	var root_model=Art.new().prop(prop)
	var mesh=root_model.get_node("Solid").mesh
	var box=mesh.get_aabb()
	var size=Forge.size_of(spec)
	expect(box.size.is_equal_approx(size),"size "+spec.profile)
	expect(box.position.is_equal_approx(Vector3(-size.x/2,0,-size.z/2)),"pivot "+spec.profile)
	var colliders=root_model.find_children("*","CollisionShape3D",true,false)
	expect(colliders.size()==1 and colliders[0].shape.size==size and colliders[0].position.is_equal_approx(box.get_center()),"collision "+spec.profile)
	var arr=mesh.surface_get_arrays(0)
	var valid=true
	for n in arr[Mesh.ARRAY_NORMAL]: valid=valid and n.is_finite() and absf(n.length()-1)<0.001
	for uv in arr[Mesh.ARRAY_TEX_UV]: valid=valid and uv.is_finite()
	for t in arr[Mesh.ARRAY_TANGENT]: valid=valid and is_finite(t)
	expect(valid and arr[Mesh.ARRAY_TANGENT].size()==4*arr[Mesh.ARRAY_VERTEX].size(),"normals, UVs, tangents "+spec.profile)
	var tris=mesh.get_faces()
	expect(tris.size()==Forge.triangles(spec)*3,"triangle count "+spec.profile)
	var sound=true
	for i in range(0,tris.size(),3):
		var n=(tris[i+2]-tris[i]).cross(tris[i+1]-tris[i])
		if not n.is_finite() or n.length_squared()<1e-20: sound=false
		if tris[i].y==tris[i+1].y and tris[i].y==tris[i+2].y and spec.profile!="glb":
			if n.y*(tris[i].y-size.y*0.5)<=0: sound=false
	expect(sound,"finite front-facing caps and nonzero area "+spec.profile)
	root_model.free()

func _procedural():
	for key in Forge.PROFILES:
		var spec=Forge.recipe(key)
		expect(Forge.validate(spec)=="","valid "+key)
		_geometry(spec)
		spec.sides=48
		spec.flutes=12
		spec.twist=-310
		spec.size=[2.0,2.5,0.5]
		_geometry(spec)
	var recipe=Forge.recipe("urn")
	for patch in [{"twist":361},{"flutes":12},{"sides":6.5},{"sides":100},{"size":[0,1,1]},{"points":[]},{"file":"mesh.obj"}]:
		expect(not Forge.validate(recipe.merged(patch,true)),"Custom mesh setting "+str(patch))
	for bad in [{"twist":false},{"sides":1e20},{"twist":1e24},{"size":[1,INF,2]},{"size":[1,2]},{"size":"1"},{"profile":"unknown"}]:
		var invalid=recipe.duplicate(true)
		invalid.merge(bad,true)
		expect(Forge.validate(invalid)!="","reject "+str(bad))
	for pts in [null,1,[],[[0.1,0],[NAN,1]]]:
		var invalid=recipe.duplicate(true)
		invalid.profile="custom"
		invalid.points=pts
		expect(Forge.validate(invalid)!="","reject bad profile")

func _language():
	var source="""Add a blue twisted spire named Prism at (2, -3).
Add a box named Dial at (-2, 2).
Shape Dial into a fluted vase.
Set the mesh size of Dial to (1.2, 2, 1.2).
Give Dial 32 sides.
Twist Dial by 45 degrees.
Add a goal named Align: use Dial."""
	var blank=Store.blank()
	var result=Brief.compile(source,blank)
	expect(result.has("world"),"mesh creation via brief "+result.get("error",""))
	if not result.has("world"): return
	var w=result.world
	expect(w.props.prism.mesh.profile=="spire" and w.props.prism.mesh.twist==90,"single line creation")
	expect(w.props.dial.mesh.twist==45 and w.props.dial.mesh.flutes==8 and Forge.size_of(w.props.dial.mesh)==Vector3(1.2,2,1.2),"dimensions, fluting and twist")
	var before=w.duplicate(true)
	var ref={"table":"props","id":"dial"}
	var edit="Set the profile of it to (0.5, 0), (1, 0.4), (0.2, 1)\nGive it 6 flutes\nResize it to 3 by 4 by 2 meters"
	var r=Store.apply(w,English.plan(edit,w,ref))
	expect(r.has("world"),"English profile edit "+r.get("error",""))
	if not r.has("world"): return
	var v=r.world
	expect(w==before and v.props.prism==w.props.prism and v.goals==w.goals and v.props.dial.pos==w.props.dial.pos,"scope and backlinks")
	expect(v.props.dial.mesh.profile=="custom" and v.props.dial.mesh.flutes==6 and v.props.dial.mesh.twist==45,"other tuning preserved")
	_geometry(v.props.dial.mesh)
	v.simulation={}
	var state=State.new()
	state.reset(v)
	var nav=Nav.new()
	nav.setup(state)
	expect(not nav.clear("main",Vector2(-3.3,5),Vector2(-3.3,-1)),"navigation follows changed collision")
	expect(state.interact("dial")=="" and state.data.goals.align==1,"existing interaction survives replacement")
	var reverted=Store.apply(v,English.plan("Clear the mesh of it",v,ref))
	expect(reverted.has("world") and not reverted.world.props.dial.has("mesh") and reverted.world.props.dial.kind=="box","restore original prop")
	for cmd in ["Give Dial 6 sides", "Twist Dial by 500 degrees", "Set the profile of Dial to (0.5,0),(1,0)", "Set the mesh size of Dial to (0, 1, 1)"]:
		expect(Store.apply(w,English.plan(cmd,w)).has("world"),"keep "+cmd)
	for cmd in ["Set the profile of Dial to (1,0),bad,(1,1)"]:
		expect(Store.apply(w,English.plan(cmd,w)).has("error"),"refuse "+cmd)
	var old=Store.apply(blank,English.plan("Add a lantern named Beacon at (1,2)",blank))
	expect(old.has("world") and old.world.props.beacon.kind=="lantern" and not old.world.props.beacon.has("mesh"),"preserve legacy grammar")

func _fixture()->Dictionary:
	var doc={"asset":{"version":"2.0"},"scenes":[{"nodes":[0]}],"nodes":[{"mesh":0,"scale":[-2,3,1],"translation":[3,5,-7]}],
		"meshes":[{"primitives":[{"attributes":{"POSITION":0},"indices":1}]}],"buffers":[{"byteLength":72}],
		"bufferViews":[{"buffer":0,"byteLength":48},{"buffer":0,"byteOffset":48,"byteLength":24}],
		"accessors":[{"bufferView":0,"type":"VEC3","componentType":5126,"count":4},{"bufferView":1,"type":"SCALAR","componentType":5123,"count":12}]}
	var bin=PackedByteArray()
	bin.resize(72)
	for k in 3: bin.encode_float((k+1)*12+k*4,1.0)
	var idx=[0,2,1,0,1,3,0,3,2,1,2,3]
	for i in idx.size(): bin.encode_u16(48+i*2,idx[i])
	return {"doc":doc,"bin":bin}

func _pack(data:Dictionary)->PackedByteArray:
	var j=JSON.stringify(data.doc).to_utf8_buffer()
	while j.size()%4: j.append(32)
	var b=data.bin
	var raw=PackedByteArray()
	raw.resize(20)
	for i in 5: raw.encode_u32(4*i,[0x46546c67,2,28+j.size()+b.size(),j.size(),0x4e4f534a][i])
	raw.append_array(j)
	raw.resize(28+j.size())
	raw.encode_u32(j.size()+20,b.size())
	raw.encode_u32(j.size()+24,0x004e4942)
	raw.append_array(b)
	return raw

func _read(buf:PackedByteArray,credit:=CREDIT)->Dictionary:
	var f=FileAccess.open(file,FileAccess.WRITE)
	f.store_buffer(buf)
	f.close()
	return Reader.read_glb(file,credit)

func _glb():
	var raw=_pack(_fixture())
	var result=_read(raw)
	expect(result.has("mesh"),"GLB import "+result.get("error",""))
	if not result.has("mesh"): return
	var spec=result.mesh
	expect(Forge.size_of(spec)==Vector3(2,3,1),"apply mirrored transform and recenter")
	expect(spec.credit==CREDIT and spec.source_sha256==FileAccess.get_sha256(file),"bind source bytes and attribution")
	expect(Forge.triangles(spec)==4 and Forge.validate(spec)=="","triangles and receipt")
	_geometry(spec)
	var w=Store.blank()
	w.props.keystone={"name":"Keystone","kind":"box","mesh":spec,"zone":"main","pos":[0,0]}
	var v=Store.parse(Store.encode(w))
	DirAccess.remove_absolute(file)
	expect(Store.verify(v).has("world") and v.props.keystone.mesh.digest==spec.digest,"portable serialization after source removal")
	_geometry(v.props.keystone.mesh)
	var scaled=Store.apply(v,English.plan("Resize Keystone to 3 by 1 by 2 meters",v))
	expect(scaled.has("world") and Forge.size_of(scaled.world.props.keystone.mesh)==Vector3(3,1,2) and scaled.world.props.keystone.mesh.digest==spec.digest,"resize keeps source and geometry receipt")
	for key in ["digest","source_sha256","data","credit"]:
		var tampered=spec.duplicate(true)
		tampered[key]=tampered[key].reverse()
		expect(Forge.validate(tampered)!="","reject changed "+key)
	expect(_read(raw," ").mesh.credit==" ","Preserve supplied credit")
	for n in [0,16,raw.size()-1]:
		expect(_read(raw.slice(0,n)).has("error"),"reject truncation")
	for k in 24:
		var fixture=_fixture()
		var doc=fixture.doc
		match k:
			0: doc.buffers[0].uri="external.bin"
			1: doc.images=[{"uri":"external.png"}]
			2: doc.accessors[0].count=50000
			3: doc.accessors[0].byteOffset=40
			4: doc.bufferViews[0].byteLength=3
			5: doc.bufferViews[1].byteStride=1
			6: doc.nodes[0].scale=[1,0,1]
			7: doc.nodes[0].children=[0]
			8: doc.skins=[{}]
			9: doc.meshes[0].primitives[0].mode=2
			10: doc.accessors[0].sparse={}
			11: fixture.bin.encode_float(12,NAN)
			12: fixture.bin.encode_u16(48,9)
			13: fixture.bin.encode_u16(48,2)
			14: doc.meshes[0].primitives[0].attributes.TEXCOORD_0=1
			15: doc.extensionsUsed=["unknown"]
			16: doc.asset.version=2
			17: doc.scene="0"
			18: doc.nodes[0].mesh="mesh"
			19: doc.meshes[0].primitives[0].mode="TRIANGLES"
			20: doc.accessors[0].normalized="false"
			21: doc.accessors[0].type=3
			22: doc.bufferViews[1].buffer={}
			23: doc.scenes[0].nodes=[false]
		expect(_read(_pack(fixture)).has("error"),"reject incompatible GLB "+str(k))
	if FileAccess.file_exists(file): DirAccess.remove_absolute(file)

func _sample():
	var path="res://examples/assets/Armillary.glb"
	var source=Reader.read_glb(path,"Grove · original Armillary sample for this project")
	expect(source.has("mesh"),"static Armillary sample "+source.get("error",""))
	if not source.has("mesh"): return
	var spec=source.mesh
	expect(spec.source_sha256=="922ea2977202660863e04c80d0592a9ff12ce3ba5860f8344f081c6ffdaa2431","check sample provenance")
	expect(spec.palette.size()==7 and Forge.triangles(spec)==2776,"all seven color runs and triangle budget")
	_geometry(spec)
	var design=Brief.compile("Add an armillary named Orrery at (0, 3).",Store.blank())
	expect(design.has("world"),"describe bundled armillary "+design.get("error",""))
	if not design.has("world"): return
	var w=design.world
	expect(w.props.orrery.mesh.digest==spec.digest,"same imported geometry")
	var roundtrip=Store.parse(Store.encode(w))
	expect(Store.verify(roundtrip).has("world"),"serialize full Blender asset")
	var action=English.plan("Attach the example armillary to it",w,{"table":"props","id":"orrery"})
	expect(Store.apply(w,action).get("world",{})==w,"attach to selected object")
	var altered=spec.duplicate(true)
	altered.palette[0][1]="abcdef"
	expect(Forge.validate(altered)!="","reject altered material run")

func _init():
	_procedural()
	_language()
	_glb()
	_sample()
	print("Mesh forge • %d checks, %d failures"%[checks,failed])
	quit(1 if failed else 0)
