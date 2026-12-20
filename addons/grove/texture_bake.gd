@tool
extends RefCounted
## Editor-side index of derived tiles. Each content key maps to a single
## recipe and its authored users, including props in other zones and tiles
## activated by flags. No decoded pixels are retained in the inventory.
const Settings=preload("res://runtime/texture_settings.gd")
const Finish=preload("res://runtime/finish.gd")
const Tile=preload("res://runtime/texture_tile.gd")
const Jobs=preload("res://runtime/texture_jobs.gd")
const DIRECTORY="res://grove-tiles"

static func inventory(w:Dictionary)->Dictionary:
	var tiles={}
	if _collect(w,tiles): return {}
	return tiles

static func _collect(w:Dictionary,tiles:Dictionary)->String:
	var issue=Settings.validate(w.get("textures",{}))
	if issue: return issue
	var cfg=Settings.config(w)
	if not w.get("props") is Dictionary: return "Missing object table."
	for id in w.props:
		var prop=w.props[id]
		if not prop is Dictionary: return "Invalid object "+str(id)+"."
		if not prop.has("finish"): continue
		issue=Finish.validate(prop.finish)
		if issue: return "props."+str(id)+".finish "+issue
		var variants=[prop.finish]
		if prop.finish.has("when"): variants.append(prop.finish.when.finish)
		for recipe in variants:
			var size=mini(cfg.size,int(recipe.get("resolution",128)))
			var key=Tile.key(recipe,size)
			if key.is_empty(): return "Could not identify the finish on "+str(id)+"."
			if not tiles.has(key):
				var spec=recipe.duplicate()
				spec.erase("when")
				tiles[key]={"spec":spec,"size":size,"users":[]}
			var users:Array=tiles[key].users
			# Variants of one object are consecutive, so deduplication stays
			# constant-time even for thousands of identical placements.
			if users.is_empty() or users.back()!=id: users.append(id)
	return ""

static func _write(pack:PCKPacker,key:String,row:Dictionary,codec:String)->String:
	var path=Jobs.path(DIRECTORY,key,codec)
	if path.is_empty(): return "Invalid derived texture path."
	var payload=Tile.encode(row.spec,row.size,codec)
	if payload.is_empty() or payload.size()>Tile.max_encoded_bytes(row.size):
		return "Could not synthesize the finish on "+str(row.users.front())+"."
	if pack.add_file_from_buffer(path,payload)!=OK:
		return "Could not pack the finish on "+str(row.users.front())+"."
	return ""

static func add_to_pack(w:Dictionary,pack:PCKPacker)->String:
	if not w.has("textures"): return ""
	if pack==null: return "Missing texture pack destination."
	var tiles={}
	var issue=_collect(w,tiles)
	if issue: return issue
	var codec:String=Settings.config(w).compression
	var keys=tiles.keys()
	keys.sort()
	# Only the current tile's intermediate image data is live here. Godot
	# owns the packed output buffers until PCKPacker.flush().
	for key in keys:
		issue=_write(pack,key,tiles[key],codec)
		if issue: return issue
	return ""
