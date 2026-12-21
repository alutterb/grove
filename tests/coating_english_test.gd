extends SceneTree
## Public authoring path. Proposals never touch the active game on disk.
const W=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Migration=preload("res://runtime/migration.gd")
const Coating=preload("res://runtime/coating.gd")
const FOCUS={"table":"props","id":"orbit","single_object":true}
const FORM="""Create a design named Orbit sized (2, 2, 2) at (-4, 0).
Add a trim box named Stand to Orbit at (0, 0, 0) sized (1, 0.2, 1) with bevel 0.04.
Add a body rod named Shaft to Orbit from (0,0,0) to (0, 1.5, 0) with radius 0.07.
Add a trim ball named Blades to Orbit at (0, 1.4, 0) sized (1, 0.12, 0.48) rotated (0, 35, 0) varying 10 percent.
Add a light ball named Stud to Orbit at (0, 0.15, 0.4) sized (0.12,0.12,0.12) near only."""
const LOOK="""Apply oak material to Orbit with seed 4 and resolution 128 and roughness 0.4 and metallic 0.8 and tiles 2 and rotation 45 and relief 1 and tint #6688cc.
Apply brass material to the trim of Orbit.
Apply steel material to part Blades of Orbit.
Set the material roughness of part Blades of Orbit to 0.3.
Use fitted collision for Orbit at mid detail.
Exclude part Blades from collision on Orbit."""
const COPY="Create 12 copies of Orbit named Moons at (0, 0) in 4 columns spaced 3 meters with seed 8."
var checks=0
var failures=0

func expect(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		printerr("FAILED: ",label)
		failures+=1
	return ok

func accept(w:Dictionary,request:String,focus:Dictionary={})->Dictionary:
	var result=W.apply(w,English.plan(request,w,focus))
	expect(result.has("world"),"Apply · "+result.get("error","")+" · "+request.left(80))
	return result.get("world",{})

func reject(w:Dictionary,request:String,focus:Dictionary={}):
	var before=W.encode(w)
	var result=W.apply(w,English.plan(request,w,focus))
	expect(result.has("error") and not result.get("error","").is_empty() and not result.has("world") and before==W.encode(w),"Reject without changing the world · "+request.left(130))

func create()->Dictionary:
	var blank=W.blank()
	var request=FORM+"\n"+LOOK
	var w=accept(blank,request)
	if not w:return {}
	var brief=Brief.compile(request,blank)
	expect(brief.get("world")==w,"Brief and English match · "+brief.get("error",""))
	var spec=w.props.orbit.mesh
	expect(spec.surfaces.size()==3,"Object, channel and part are independent")
	var layer=spec.surfaces.all
	expect(layer.pattern=="oak" and layer.seed==4 and layer.resolution==128 and layer.roughness==0.4 and layer.metallic==0.8 and layer.tiles==2 and layer.rotation==45 and layer.relief==1 and layer.tint=="#6688cc","All controls in one sentence")
	expect(spec.surfaces.trim.pattern=="brass" and spec.surfaces["part:blades"]=={"pattern":"steel","roughness":0.3},"Named assignments")
	expect(spec.collision.mode=="fitted" and spec.collision.level==1 and spec.collision.exclude==["blades"],"Collision detail and exclusion")
	var reloaded=W.parse(W.encode(w))
	expect(W.verify(reloaded).has("world") and Migration.fingerprint(reloaded)==Migration.fingerprint(w),"Round trip")
	expect(blank.props.is_empty(),"Blank source")
	return reloaded

func layers(w):
	var mixed=accept(w,"""Set the material roughness of part Stand of it to 0.55.
Set the material tiles of the body of it to 8.
Set the material metallic of part Shaft of it to 0.95.
Set the material rotation of part Blades of it to -55 degrees.
Set the material tint of part Blades of it to #989AAA.
Include part Blades in collision on it.
Use fitted collision for it.""",FOCUS)
	if not mixed:return
	var spec=mixed.props.orbit.mesh
	var layers=spec.surfaces
	expect(layers["part:stand"]=={"pattern":"brass","roughness":0.55} and layers.trim=={"pattern":"brass"},"Part override preserves channel")
	expect(layers.body.pattern=="oak" and layers.body.tiles==8 and layers.all.tiles==2,"Channel override preserves the base")
	expect(layers["part:shaft"].pattern=="oak" and layers["part:shaft"].tiles==8 and layers["part:shaft"].metallic==0.95,"Override nearest layer")
	expect(layers["part:blades"].rotation==-55 and layers["part:blades"].tint=="#989aaa","Material rotation and normalized tint")
	expect(spec.collision.level==2 and not spec.collision.has("exclude"),"Include and default detail")
	var clear=accept(mixed,"""Clear the material of part Blades of props.orbit.
Set the material metallic of part Shaft of Orbit to default.
Reset the material tiles of the body of Orbit.
Clear the material of Orbit.
Use box collision for Orbit.""")
	if not clear:return
	var rest=clear.props.orbit.mesh
	expect(not rest.has("collision"),"Original box fallback")
	expect(not rest.surfaces.has("all") and not rest.surfaces.has("part:blades") and not rest.surfaces.body.has("tiles") and not rest.surfaces["part:shaft"].has("metallic"),"Clear only addressed settings")
	var bare=accept(clear,"Clear all materials from Orbit.")
	if not bare:return
	expect(not bare.props.orbit.mesh.has("surfaces"),"No empty layer dictionary")
	for recipe in Coating.PALETTE:
		var fresh=accept(bare,"Apply "+recipe+" material to Orbit with resolution 512 pixels, rotation 25 degrees, seed 65535 and tiles 0.1.")
		if fresh:
			var actual=fresh.props.orbit.mesh.surfaces.all
			expect(actual.pattern==recipe and actual.resolution==512 and actual.seed==65535 and actual.tiles==0.1,"Recipe "+recipe)
	var quality=accept(bare,"Apply polished ivory marble material to Orbit with resolution 64 and metallic 0.")
	if quality:
		var surface=quality.props.orbit.mesh.surfaces.all
		expect(surface.roughness==0.19 and surface.tint=="#efe8ce","Finish vocabulary")

func related(w):
	var before=w.props.orbit.mesh
	var renamed=accept(w,"Rename part Blades of Orbit to Wings\nSet the asset seed of Orbit to 90")
	if not renamed:return
	var spec=renamed.props.orbit.mesh
	expect(spec.surfaces["part:wings"]==before.surfaces["part:blades"] and not spec.surfaces.has("part:blades"),"Rename preserves recipe")
	expect(spec.collision.exclude==["wings"] and spec.seed==90,"Rename preserves exclusion")
	var deleted=accept(renamed,"Remove part Wings from Orbit")
	if deleted:
		var after=deleted.props.orbit.mesh
		expect(not after.surfaces.has("part:wings") and after.surfaces.trim==before.surfaces.trim and not after.collision.has("exclude"),"Delete cleans up addresses")
	var batch=accept(w,COPY+"\nLock the design of Moons 2")
	if not batch:return
	for i in 12:
		var member=batch.props["moons_"+str(i+1)].mesh
		expect(member.surfaces==before.surfaces and member.collision==before.collision,"Duplicate "+str(i+1))
	var edited=accept(batch,"""Apply rough leather material to the trim of the Moons collection with seed 42 and resolution 256.
Set the material relief of part Blades of the Moons collection to 0.55.
Use fitted collision for the Moons collection at far detail.
Include part Blades in collision on the Moons collection.
Set the seed of the Moons collection to 100.""")
	if edited:
		expect(edited.props.orbit==w.props.orbit and edited.props.moons_2!=batch.props.moons_2,"Edit locked sibling and preserve source")
		for i in 12:
			if i==1:continue
			var member=edited.props["moons_"+str(i+1)].mesh
			expect(member.seed==100+i and member.surfaces.trim.pattern=="leather" and member.surfaces.trim.seed==42 and member.surfaces["part:blades"].relief==0.55 and member.collision.level==0 and not member.collision.has("exclude"),"Collection member "+str(i+1))
	accept(batch,"Apply marble material to Moons 2")
	accept(batch,"Use box collision for Moons 2")
	reject(batch,"Apply copper material to the Moons collection",FOCUS)
	reject(batch,"Use box collision for the Moons collection",FOCUS)
	reject(batch,"Use box collision for Moons 1",FOCUS)
	reject(batch,"Remove part Blades from Moons 12\nApply brass material to part Blades of the Moons collection")
	accept(batch,"Remove part Blades from Orbit\nCopy the design of Orbit to the Moons collection")
	accept(batch,"Make Moons 1 a cabinet")
	var preset=accept(w,"Create a cabinet named Desk at (1, 2)\nApply enamel material to Desk\nUse fitted collision for Desk at far detail\nSet the asset seed of Desk to 23")
	if preset:
		var desk=preset.props.desk.mesh
		expect(desk.surfaces.all.pattern=="enamel" and desk.collision.level==0 and desk.seed==23,"Preset settings survive seed change")
		reject(preset,"Apply copper material to the trim of Desk")
		reject(preset,"Apply copper material to part Drawer of Desk")
		reject(preset,"Exclude part Drawer from collision on Desk")
		var all=accept(preset,"Apply leather material to all generated assets")
		if all:expect(all.props.orbit.mesh.surfaces.all.pattern=="leather" and all.props.desk.mesh.surfaces.all.pattern=="leather","World scope")

func invalid(w):
	for phrase in ["Apply water material to Orbit", "Apply source material to Orbit", "Apply oak material to Orbit with seed 65536", "Apply steel material to Orbit with seed 3.5", "Apply brass material to Orbit with relief 2.1", "Apply steel material to Orbit with tiles 0", "Apply leather material to Orbit with resolution 1024", "Set the material rotation of Orbit to 361", "Set the material metallic of Orbit to -0.1", "Apply steel material to Orbit with seed 4 and roughness 1.1", "Exclude part Stand from collision on Orbit\nExclude part Shaft from collision on Orbit", "Finish Orbit with copper", "Clear all materials from Orbit\nFinish Orbit with copper\nApply oak material to Orbit", "Set the material tint of Orbit to #123", "Apply copper material to Orbit with roughness 0.2 and roughness 0.5"]:
		accept(w,phrase)
	for phrase in ["Apply steel material to part Missing of Orbit", "Apply brass material to Orbit with mapping triplanar", "Apply brass material to Orbit with seed NaN", "Apply steel material to Orbit with resolution 256 and unknown 1", "Use fitted collision for Orbit at invalid detail", "Exclude part Missing from collision on Orbit", "Include part Missing in collision on Orbit", "Use box collision for Orbit\nExclude part Blades from collision on Orbit", "Apply brass material to part Shaft of Orbit\nRename part Shaft of Orbit to Blades", "Add a console named Empty at (0, 4)\nUse fitted collision for Empty", "Add a console named Empty at (0, 4)\nApply steel material to Empty"]:
		reject(w,phrase)

func imported(w):
	var spec={"pattern":"source","credit":"Generated solid test swatches","resolution":64,"source":{}}
	for channel in ["albedo","normal","orm"]:
		var img=Image.create(64,64,false,Image.FORMAT_RGB8)
		img.fill({"albedo":Color.SLATE_BLUE,"normal":Color(0.5,0.5,1.0),"orm":Color(1.0,0.4,0.1)}[channel])
		spec.source[channel]=Marshalls.raw_to_base64(img.save_png_to_buffer())
	var c=English.Compiler.new()
	c.draft=w.duplicate(true)
	c.here={"table":"props","id":"orbit"}
	preload("res://addons/grove/coating_english.gd")._edit(c,"part Blades of it","apply",spec)
	if not expect(not c.issue and c.batches.size()==1,"Imported source proposal · "+c.issue):return
	var result=W.apply(w,{"ops":c.batches})
	if not expect(result.has("world"),"Imported source verification"):return
	var tuned=accept(result.world,"Set the material relief of part Blades of Orbit to 1.4\nSet the material tiles of part Blades of Orbit to 3")
	if tuned:
		var layer=tuned.props.orbit.mesh.surfaces["part:blades"]
		expect(layer.source==spec.source and layer.credit==spec.credit and layer.relief==1.4 and layer.tiles==3,"Retain imported maps and usage credit")
	for field in ["roughness","resolution","tint","seed"]:
		reject(result.world,"Set the material "+field+" of part Blades of Orbit to default")
	var quoted=accept(W.blank(),'Create a design named Gate sized (2, 2, 2) at (0, 0)\nApply enamel material to Gate\nAdd a trim box named "Road with lights to North" to Gate at (0, 0, 0) sized (2, 1, 1)\nApply oak material to part "Road with lights to North" of Gate with seed 3\nSet the material metallic of part "Road with lights to North" of Gate to 0.2')
	if quoted:
		expect(quoted.props.gate.mesh.surfaces["part:road with lights to north"].metallic==0.2,"Quoted names preserve option delimiters")

func _initialize():
	var original=FileAccess.get_sha256(W.WORLD)
	var w=create()
	if w:
		layers(w)
		related(w)
		invalid(w)
		imported(w)
	expect(FileAccess.get_sha256(W.WORLD)==original,"Unchanged game file")
	print("Coating English · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
