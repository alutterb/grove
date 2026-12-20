extends SceneTree
const Terrain = preload("res://runtime/terrain.gd")
const Store = preload("res://addons/grove/workspace.gd")
const English = preload("res://addons/grove/english.gd")
const Brief = preload("res://addons/grove/brief.gd")
const DESIGN = """Set the biome of Main to meadow.
Raise a hill named Ridge in Main at (0, -9) by 4 meters with radius 14.
Dig a basin named Pond in Main at (-8, 4) by 2 meters with radius 6.
Flatten a pad named Site in Main at (0, -9) to 4 meters with radius 6.
Paint a snow patch named Cap in Main at (0, -12) with radius 9.
Set the maximum slope of Main to 32 degrees."""
var checks=0
var failures=0

func check(ok:bool,why:String):
	checks+=1
	if not ok:
		failures+=1
		push_error(why)

func edit(w:Dictionary,cmd:String,scope:Dictionary={})->Dictionary:
	var plan=English.plan(cmd,w,scope)
	if plan.has("error"): return plan
	return Store.apply(w,plan)

func _init():
	call_deferred("_run")

func _authoring()->Dictionary:
	var blank=Store.blank()
	check(not blank.zones.main.has("terrain"),"Empty sky remains the default")
	var original=blank.duplicate(true)
	var built=edit(blank,DESIGN)
	check(blank==original,"Proposal never edits source")
	check(built.has("world"),str(built.get("error","English proposal")))
	if not built.has("world"): return {}
	var w=built.world
	var zone=w.zones.main
	var spec=zone.terrain
	check(spec.biome=="meadow" and spec.features.size()==4 and spec.slope==32,"Terrain fields")
	var before=w.duplicate(true)
	var brief=Brief.compile(DESIGN,blank)
	check(brief.get("world",{})==w,"The same brief reproduces this world")
	var revised=edit(w,"Set the height of Ridge in Main to 5 meters.\nSet the radius of Site in Main to 4.5 meters.\nSet the biome of patch Cap in Main to heath.\nMove basin Pond in Main to (-15, 6).")
	check(revised.has("world"),str(revised.get("error","Revise four fields")))
	if revised.has("world"):
		var after=revised.world.zones.main
		check(after.terrain.features[0].height==5 and after.terrain.features[1].pos==[-15.,6.] and after.terrain.features[2].radius==4.5 and after.terrain.features[3].biome=="heath","Localized updates")
		check(Terrain.height(after,Vector2(2,-9))==4,"Pad stays fixed after hill edit")
	check(before==w,"No mutation on revision")
	var deleted=edit(w,"Remove terrain feature Site from Main.")
	check(deleted.has("world") and deleted.world.zones.main.terrain.features.size()==3,"Remove a named pad")
	var cleared=edit(w,"Clear terrain from Main.")
	check(cleared.get("world",{})==blank,"Remove only terrain")
	var scoped=edit(w,"Set the biome to canyon.\nRaise a hill named East at (15, 12) by 6 meters with a radius of 12 meters.",{"table":"zones","id":"main"})
	check(scoped.has("world") and scoped.world.zones.main.terrain.biome=="canyon" and scoped.world.zones.main.terrain.features.size()==5,"Selected zone")
	var revised_here=edit(w,"Set the depth of Pond to 3.5 meters.\nSet the biome of patch Cap to dune.\nMove pad Site to (2, -6).\nRemove hill Ridge.",{"table":"zones","id":"main"})
	check(revised_here.has("world"),"Revise selected zone without restating its name")
	if revised_here.has("world"):
		var pieces=revised_here.world.zones.main.terrain.features
		check(pieces.size()==3 and pieces[0].height==3.5 and pieces[1].pos==[2.,-6.] and pieces[2].biome=="dune","Selected feature edits")
	for cmd in ["Remove hill Site from Main","Move patch Ridge to (2,3)","Set the depth of Ridge to 6","Set the biome of patch Site to snow"]:
		check(edit(w,cmd).has("error"),"Refuse mismatched brush "+cmd)
	for cmd in ["Set the biome of Main to unknown","Raise a hill named Ridge in Main at (1,2) by 2 meters with radius 8","Paint a heath patch named Bog in Main at (0, 0) with radius 0","Dig a basin named Pit in Main at (60, 1) by 2 meters with radius 6","Set the maximum slope of Main to 62 degrees","Remove terrain feature Unknown from Main","Set the radius of Unknown in Main to 4","Set the height of Cap in Main to 8"]:
		check(edit(w,cmd).has("error"),"Refuse "+cmd)
	for cfg in [null,{},true,{"biome":"dune","slope":true},{"biome":"snow","features":4},{"biome":"canyon","run":"evil"},{"biome":"snow","features":[true]},{"biome":"snow","features":[{},{}]}]:
		check(Terrain.validate(cfg,45)!="","Reject malformed terrain")
	for invalid in [{"radius":INF},{"id":"1bad"},{"pos":[NAN,0]},{"height":-2},{"radius":0.5},{"kind":"mountain"},{"height":true},{"color":"red"},{"pos":"(0,0)"}]:
		var clone=spec.duplicate(true)
		clone.features[0].merge(invalid,true)
		check(Terrain.validate(clone,45)!="","Reject invalid feature "+str(invalid))
	var many=spec.duplicate(true)
	for i in 65: many.features.append({"id":"summit_"+str(i),"kind":"hill","radius":6,"height":3,"pos":[4,4]})
	check(not Terrain.validate(many,45).is_empty(),"Bound the number of features")
	check(Terrain.validate(spec,1024)!="","Grid pitch limits tiny brushes on largest map")
	var large=edit(blank,"Enable streaming.\nSet the world extent to 1024.\nSet the biome of Main to dune.\nRaise a hill named East in Main at (800, 610) by 34 meters with radius 160.")
	check(large.has("world"),str(large.get("error","Large terrain from English")))
	if large.has("world"):
		check(edit(large.world,"Set the radius of East to 4").has("error"),"Grid guard at large extent through English")
		check(edit(large.world,"Disable streaming").has("error"),"Cannot silently shrink large zone around an outlying hill")
	for biome in Terrain.BIOMES:
		check(Terrain.validate({"biome":biome},45)=="","Accept "+biome)
		check(Terrain.weights({"terrain":{"biome":biome}},Vector2.ZERO)==Terrain.PAINT[biome],"Correct weights for "+biome)
	check(Terrain.weights(zone,Vector2(0,-12))==Terrain.PAINT.snow,"Painted region")
	check(Terrain.weights(zone,Vector2(0,-3))==Terrain.PAINT.meadow,"Untouched meadow")
	check(Terrain.weights(zone,Vector2(0,-5)).x>0 and Terrain.weights(zone,Vector2(0,-5)).y>0,"Biome transition")
	check(Terrain.height(zone,Vector2(0,-9))==4 and Terrain.height(zone,Vector2(-8,4))==-2,"Signed edits")
	check(Terrain.height(zone,Vector2(4.3,-9.1))==4 and Terrain.normal(zone,Vector2(4.3,-9.1))==Vector3.UP,"Flat site")
	var lift=edit(w,"Flatten a pad named Low in Main at (15, 16) to -3.5 meters with radius 5")
	check(lift.has("world") and Terrain.height(lift.world.zones.main,Vector2(15,16))==-3.5,"Absolute pad below datum")
	return w

func _surface(zone:Dictionary,extent:float,points:Array):
	var region=Node3D.new()
	root.add_child(region)
	var start=Time.get_ticks_usec()
	Terrain.build(region,zone,extent,[Vector3(22,14,11)])
	var ms=(Time.get_ticks_usec()-start)/1000.0
	var field=region.get_node("Terrain")
	var tiles=field.get_children().filter(func(t): return t.name.begins_with("Tile_")).size()
	var count=field.get_meta("triangles")
	check(tiles>0 and tiles<=81 and count<=133128,"Geometry budget")
	check(Terrain._cleared(Vector2(22,25.25),[Vector3(22,14,11)]) and not Terrain._cleared(Vector2(22,25.5),[Vector3(22,14,11)]),"Building disk plus vegetation margin")
	var foliage=0
	var cleared=true
	for batch in field.get_children():
		if not batch is MultiMeshInstance3D: continue
		foliage+=batch.multimesh.instance_count
		# Godot's dummy rendering server has no GPU transform buffer.
		if DisplayServer.get_name()=="headless": continue
		for i in batch.multimesh.instance_count:
			var anchor=batch.multimesh.get_instance_transform(i).origin
			var p=Vector2(anchor.x,anchor.z)
			if p.distance_to(Vector2(0,-9))<6.4 or p.distance_to(Vector2(22,14))<11.4 or absf(Terrain.height(zone,p,extent)-anchor.y)>.0001: cleared=false
	if DisplayServer.get_name()!="headless":
		check(cleared,"Flowers anchored to ground and outside pad and building footprints")
	check(foliage<=760,"Foliage budget")
	check((foliage>0)==(zone.terrain.biome=="meadow"),"Biome specific foliage")
	var samples={}
	var seam=true
	var matches=0
	for tile in field.get_children():
		if not tile.name.begins_with("Tile_"): continue
		var arrays=tile.mesh.surface_get_arrays(0)
		for i in arrays[Mesh.ARRAY_VERTEX].size():
			var v=arrays[Mesh.ARRAY_VERTEX][i]
			var key=Vector2(v.x,v.z)
			var value=[v.y,arrays[Mesh.ARRAY_NORMAL][i],arrays[Mesh.ARRAY_TEX_UV][i],arrays[Mesh.ARRAY_TEX_UV2][i]]
			if samples.has(key):
				matches+=1
				if samples[key]!=value: seam=false
			elif abs(v.y-Terrain.height(zone,key,extent))>0.0001:
				seam=false
			samples[key]=value
	check(seam and matches>0,"Shared edges agree on heights, normals and paint")
	await physics_frame
	await physics_frame
	var max_gap=0.
	var space=root.world_3d.direct_space_state
	for point in points:
		var query=PhysicsRayQueryParameters3D.create(Vector3(point.x,68,point.y),Vector3(point.x,-68,point.y))
		var hit=space.intersect_ray(query)
		check(not hit.is_empty(),"Terrain collider at "+str(point))
		if not hit: continue
		var gap=absf(hit.position.y-Terrain.height(zone,point,extent))
		max_gap=maxf(max_gap,gap)
		check(gap<0.0001,"Height and collision match "+str(point))
		var local=Vector2(point)/Terrain.spacing(zone,extent)
		local-=local.floor()
		if minf(local.x,local.y)>.01 and maxf(local.x,local.y)<.99 and absf(local.x-local.y)>.01:
			check(hit.normal.dot(Terrain.normal(zone,point,extent))>.9999,"Triangle normal matches")
	print("Extent %d · %d tiles · %d triangles · %d shared samples · %d rays · max vertical error %.5f m · %.1f ms build"%[extent,tiles,count,matches,points.size(),max_gap,ms])
	region.free()
	await physics_frame

func _run():
	var w=_authoring()
	if w:
		var probes=[Vector2(0,-9),Vector2(44.9,-44.9),Vector2(-8,4),Vector2(18,-14)]
		var rng=RandomNumberGenerator.new()
		rng.seed=142359
		for i in 90:
			probes.append(Vector2(rng.randf_range(-15,15),rng.randf_range(-23,14)))
		await _surface(w.zones.main,45,probes)
		var broad={"terrain":{"biome":"snow","features":[{"kind":"hill","height":45,"radius":102,"pos":[73.5,-12.5],"id":"north"}]}}
		await _surface(broad,1024,[Vector2(63.1,-20.2),Vector2(-1023,1022),Vector2(1024,1024),Vector2(97.7,33.8)])
	print("Terrain · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

