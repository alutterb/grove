extends SceneTree
## Exercise the same parser, proposal, graph, lock and serialization paths as Studio.
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Migration=preload("res://runtime/migration.gd")
const Atelier=preload("res://runtime/atelier.gd")
const CREATE="Create 12 radios named Echo in 4 columns at (-5, -4) spaced 2 meters apart with seed 40 and lagoon palette"
const REF={"table":"props","id":"echo_2"}
var checks=0
var failures=0

func expect(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		printerr("FAILED: ",label)
		failures+=1
	return ok

func change(w:Dictionary,text:String,scope:Dictionary={})->Dictionary:
	return Store.apply(w,English.plan(text,w,scope))

func reject(w:Dictionary,text:String,scope:Dictionary={}):
	var before=Store.encode(w)
	var result=change(w,text,scope)
	expect(result.has("error") and not result.has("world") and not result.get("error","").is_empty() and Store.encode(w)==before,"Reject without modifying the source · "+text)

func creation():
	var blank=Store.blank()
	var proposal=English.plan(CREATE,blank)
	if not expect(proposal.get("ops",[]).size()==12,"One ordinary prop per generated radio"):return {}
	var result=Store.apply(blank,proposal)
	if not expect(result.has("world"),"Generate Echo · "+result.get("error","")):return {}
	var w=result.world
	expect(w.props.size()==12 and blank.props.is_empty(),"No writes before acceptance")
	for i in 12:
		var p=w.props["echo_"+str(i+1)]
		var record=Atelier.recipe("radios",40+i,"lagoon")
		record.merge({"slot":i+1,"collection":"Echo"},true)
		expect(p.mesh==record and p.name=="Echo "+str(i+1) and p.zone=="main","Slot "+str(i+1))
		expect(p.pos==[-5.0+2*(i%4),-4.0+2*floori(i/4.0)] and p.color=="#ffffff" and p.lod=={"near":10.0,"far":30.0},"Position and defaults "+str(i+1))
	var spelled=change(blank,"Generate a collection of twelve radios called Echo in 4 columns at (-5, -4) spaced 2 meters apart with seed 40 and lagoon palette")
	expect(spelled.get("world")==w,"Spelled count and collection shorthand")
	var via_brief=Brief.compile(CREATE+".",blank)
	expect(via_brief.get("world")==w,"Brief and English agree · "+via_brief.get("error",""))
	var reload=Store.parse(Store.encode(w))
	expect(Store.verify(reload).has("world") and Migration.fingerprint(reload)==Migration.fingerprint(w),"Reload preserves collection, dimensions and slots")
	var maximum=change(blank,"Place 64 cabinets called Order at (-16, -15) with seed 65472 in 8 columns spaced 2.25 metres apart and dune palette")
	if expect(maximum.has("world"),"Maximum batch · "+maximum.get("error","")):
		var end=maximum.world.props.order_64
		expect(maximum.world.props.size()==64 and end.mesh.seed==65535 and end.mesh.slot==64 and end.pos==[-0.25,0.75],"8 by 8 layout with upper seed boundary")
	var solo=change(blank,'Create a cabinet named Linden at (-2, 0)\nAdd a potted plant named "Moon in May" with seed 0 and forest palette at (0, 1.5)\nGenerate a glacier receiver')
	if expect(solo.has("world"),"Mixed single assets · "+solo.get("error","")):
		var props=solo.world.props
		expect(props.linden.mesh==Atelier.recipe("cabinets",0,"lagoon"),"Single asset defaults")
		expect(props.moon_in_may.mesh==Atelier.recipe("plants",0,"forest") and props.moon_in_may.pos==[0.0,1.5],"Quoted display name and decimal coordinate")
		expect(props.radio.mesh.palette=="glacier" and props.radio.mesh.kind=="radios","Prefix palette and alias")
	var zoned=change(blank,"Add a zone named Glass House\nCreate 4 planters named Petal in Glass House at (1, 2) with seed 8 and orchid palette")
	if expect(zoned.has("world"),"Zone placement · "+zoned.get("error","")):
		expect(zoned.world.props.petal_4.zone=="glass_house" and zoned.world.props.petal_4.pos==[3.5,4.5],"Default square grid and zone")
	return reload

func revisions(w):
	var before=Store.encode(w)
	var mixed=change(w,"Give it the ember palette\nSet the asset seed of it to 99\nResize it to 1 by 1.2 by 0.5 meters\nSet the trim color of it to #ABCDEF\nLock the design of it",REF)
	if not expect(mixed.has("world"),"Edit selected design · "+mixed.get("error","")):return
	var prior=mixed.world.props.echo_2
	expect(prior.mesh.palette=="ember" and prior.mesh.seed==99 and prior.mesh.inks.trim=="#abcdef" and prior.mesh.locked,"Selected design settings")
	expect(Store.compare(w,mixed.world).size()==1 and Store.encode(w)==before,"Only the chosen prop changes")
	for phrase in ["Set the asset seed of Echo 2 to 1","Give Echo 2 the forest palette","Set the accent color of Echo 2 to pink","Reset the trim color of Echo 2","Resize Echo 2 to 3 by 2 by 1 meters","Make Echo 2 a potted plant"]:
		reject(mixed.world,phrase)
	var grouped=change(mixed.world,"Rename Echo 3 to Sentinel\nGive the Echo collection the dune palette\nSet the seed of the Echo collection to 8\nSet the body color of the Echo family to #803545")
	if not expect(grouped.has("world"),"Collection edits · "+grouped.get("error","")):return
	expect(grouped.world.props.echo_2==prior,"A lock protects the full recipe")
	for i in 12:
		if i==1: continue
		var e=grouped.world.props["echo_"+str(i+1)].mesh
		expect(e.seed==8+i and e.palette=="dune" and e.inks=={"body":"#803545"},"Original slot is stable · "+str(i+1))
	var revised=change(grouped.world,"Unlock the design of props.echo_2\nMake Echo 2 a potted plant\nSet the asset seed of Echo 2 to 19")
	if not expect(revised.has("world"),"Revision after unlock · "+revised.get("error","")):return
	var p=revised.world.props.echo_2
	expect(p.pos==prior.pos and p.lod==prior.lod and p.mesh.size==[1.0,1.2,0.5],"Position, LOD and explicit size preserved")
	expect(p.mesh.kind=="plants" and p.mesh.slot==2 and p.mesh.collection=="Echo" and p.mesh.seed==19 and p.mesh.inks==prior.mesh.inks,"Membership, seed and custom colors survive replacement")
	var recolor=change(revised.world,"Give the Echo collection the forest palette")
	if expect(recolor.has("world"),"Replace all custom inks"):
		expect(recolor.world.props.values().all(func(obj):return not obj.mesh.has("inks") and obj.mesh.palette=="forest"),"Palette replaces previous overrides")
	var shaped=change(Store.blank(),"Create a design named Orbit sized (2, 2, 2) at (-6, 0)\nAdd a trim box named Stand to Orbit at (0, 0, 0) sized (1, 0.2, 1)\nSet the trim color of Orbit to #abcdef\nCreate a copy of Orbit named Same at (0, 4)\nCreate a copy of Orbit named Fresh at (4, 4) with Dune palette")
	if expect(shaped.has("world"),"Copy a colored design · "+shaped.get("error","")):
		var made=shaped.world.props
		expect(made.same.mesh.inks=={"trim":"#abcdef"} and made.same.mesh.palette==made.orbit.mesh.palette,"A plain copy keeps its custom colors")
		expect(not made.fresh.mesh.has("inks") and made.fresh.mesh.palette=="dune" and made.orbit.mesh.inks=={"trim":"#abcdef"},"A copy with a new palette drops the custom colors")
	var clear=change(revised.world,"Reset the trim colour of it",REF)
	if expect(clear.has("world"),"Reset a single channel"):
		expect(not clear.world.props.echo_2.mesh.has("inks"),"Last cleared channel leaves a clean recipe")
	var all_hues=change(w,"Set the body color of Echo 1 to #102030\nSet the trim color of Echo 1 to green\nSet the accent color of Echo 1 to blue\nSet the dark color of Echo 1 to #020202\nSet the light color of Echo 1 to #ffefff")
	if expect(all_hues.has("world"),"All channels available · "+all_hues.get("error","")):
		expect(all_hues.world.props.echo_1.mesh.inks.size()==5 and all_hues.world.props.echo_1.mesh.inks.dark=="#020202","Five independent colors")
	var broad=change(mixed.world,"Create a plant named Bloom\nCreate a lantern named Away\nGive all generated assets the forest palette\nSet the trim color of all generated assets to #b52d44\nGive all generated assets LOD distances of 5 and 15 meters\nSet the LOD distances of the Echo collection to 6 and 20 meters")
	if expect(broad.has("world"),"World and collection overrides · "+broad.get("error","")):
		var props=broad.world.props
		expect(props.echo_2==prior and not props.away.has("mesh"),"World changes skip locked members and ordinary props")
		expect(props.bloom.mesh.palette=="forest" and props.bloom.mesh.inks.trim=="#b52d44" and props.echo_1.mesh.inks==props.bloom.mesh.inks,"World changes include standalone assets and collection members")
		expect(props.bloom.lod.near==5 and props.bloom.lod.far==15 and props.echo_1.lod.near==6 and props.echo_1.lod.far==20,"Distance targets respect collection scope")
	expect(change(w,"Set the LOD distances of the Echo collection to 10 and 2 meters").has("world"),"Keep reversed distances")
	reject(w,"Give all generated assets the forest palette",REF.merged({"single_object":true}))
	var path=change(w,"Give props.echo_2 the forest palette",REF.merged({"single_object":true}))
	expect(path.has("world") and Store.compare(w,path.world).size()==1,"Single-object path")
	reject(w,"Give the Echo collection the forest palette",REF.merged({"single_object":true}))
	reject(w,"Create 6 radios named Hidden",REF.merged({"single_object":true}))

func conversion():
	var original=change(Store.blank(),"Add a console named Click at (1, 0)\nAdd a goal named Reboot: use Click\nRotate Click by 35 degrees\nAdd an armillary named Arc at (-2, 3)")
	if not expect(original.has("world"),"Reference project · "+original.get("error","")):return
	var replace=change(original.world,"Make Click a radio\nShape Arc into a cabinet")
	if not expect(replace.has("world"),"Replace stock and imported meshes · "+replace.get("error","")):return
	var now=replace.world
	expect(now.goals==original.world.goals and now.props.click.kind=="console" and now.props.click.yaw==35 and now.props.click.pos==[1.0,0.0],"Goal, gameplay type, position and orientation preserved")
	expect(now.props.arc.mesh.kind=="cabinets" and now.props.arc.mesh.palette=="lagoon","GLB color runs never become palette names")

func safeguards(w):
	for text in ["Create 65 cabinets named Big", "Create 4 plants", "Add 3 radios named Odd in 4 columns", "Create 3 radios named Gap in 0 columns", "Create 6 plants named Leaf with seed 65535", "Create 8 cabinets named Late with indigo palette", "Add 4 plants named Far at (45, 45) spaced 3 meters apart", "Create 4 radios named Too Close in 4 columns at (-2, -4) spaced 0.1 meters apart", "Set the seed of the Echo collection to 65530", "Set the asset seed of Echo 4 to 999999999999999999999", "Give Echo 2 the alien palette", "Set the triangle limit of Main to 1\nCreate a plant named Herb", "Set the body color of Echo 2 to #xx00xx", "Add 2 cabinets named Error with seed 4 and seed 5"]:
		expect(change(w,text).has("world"),"Apply "+text)
	for text in ["Place 0 radios named None", "Create a radio named Blue with seed -1", "Create 2 radios named ECHO", "Add a radio named Echo 1", "Give the Missing collection the forest palette", "Create a radio named Orphan\nAdd a cabinet named Echo 2"]:
		reject(w,text)
	var copy=w.duplicate(true)
	copy.props.echo_2.mesh.slot=65
	expect(Store.verify(copy).has("world"),"Keep custom metadata")
	var all_locked=change(w,"Lock the designs of the Echo collection")
	if expect(all_locked.has("world"),"Lock a group"): reject(all_locked.world,"Give the Echo collection the ember palette")

func _initialize():
	var checksum=FileAccess.get_sha256(Store.WORLD)
	var w=creation()
	if not w.is_empty():
		revisions(w)
		safeguards(w)
	conversion()
	expect(FileAccess.get_sha256(Store.WORLD)==checksum,"Active project remains intact")
	print("Atelier English · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
