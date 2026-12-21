@tool
extends RefCounted
## Explicit, offline Studio and direct commands. Models never select filesystem
## paths. Only read fixed filenames in a direct child of the imports directory.
const English=preload("res://addons/grove/english.gd")
const Surface=preload("res://addons/grove/coating_english.gd")
const Coating=preload("res://runtime/coating.gd")
const Export=preload("res://addons/grove/asset_export.gd")
const Store=preload("res://addons/grove/workspace.gd")
const HELP="Try Import designs from Studio.zip. Or Import material from Filigree onto the trim of Orbit."

static func plan(text:String,world:Dictionary,scope:Dictionary={},folder:String="res://imports")->Dictionary:
	var s=text.strip_edges().trim_suffix(".").strip_edges()
	if not RegEx.create_from_string("(?i)^import +(?:designs|material) +").search(s):return {}
	var group=RegEx.create_from_string(r"(?i)^import +designs +from +([a-z0-9_-]{1,80}\.zip)$").search(s)
	var look=RegEx.create_from_string(r"(?i)^import +material +from +([a-z0-9_-]{1,80}) +onto +(.+)$").search(s)
	if not group and not look:return {"error":HELP}
	var name=(group if group else look).get_string(1)
	var root=DirAccess.open(folder)
	var base=DirAccess.open(folder.get_base_dir())
	if not root or not base or base.is_link(folder.get_file()) or root.is_link(name):
		return {"error":"Use a local file or folder directly in imports."}
	var path=folder.path_join(name)
	var c=English.Compiler.new()
	c.run("",world,scope)
	if group:
		if c.single_object:return {"error":"Use full editing to import a set of designs."}
		var issue=_read(c,path)
		if issue:return {"error":issue}
	else:
		var spec=_maps(path)
		if spec.has("error"):return spec
		Surface._edit(c,look.get_string(2),"apply",spec)
	if c.issue:return {"error":c.issue}
	return {"ops":c.batches}

static func _maps(path:String)->Dictionary:
	var dir=DirAccess.open(path)
	if not dir:return {"error":"Expected a material folder in imports."}
	var spec={"pattern":"source","source":{}}
	for key in ["credit","albedo","normal","orm"]:
		var file=key+(".txt" if key=="credit" else ".png")
		if key=="credit" and not dir.file_exists(file): continue
		if not dir.file_exists(file) or dir.is_link(file):return {"error":"Provide a local "+file+"."}
		var handle=FileAccess.open(path.path_join(file),FileAccess.READ)
		var limit=1024 if key=="credit" else Coating._cap(512)
		if not handle or handle.get_length()>limit:return {"error":"Cannot read "+file+" within the size limit."}
		if key=="credit":
			spec.credit=handle.get_as_text()
			continue
		var bytes=handle.get_buffer(handle.get_length())
		if bytes.size()<33:return {"error":"Incomplete PNG in "+file+"."}
		if key=="albedo":spec.resolution=Coating._u32(bytes,16)
		spec.source[key]=Marshalls.raw_to_base64(bytes)
	var issue=Coating.validate(spec)
	if issue:return {"error":issue}
	var maps=Coating.images(spec)
	for key in Coating.MAPS:
		maps[key].convert(Image.FORMAT_RGB8)
		spec.source[key]=Marshalls.raw_to_base64(maps[key].save_png_to_buffer())
	return spec

# Godot ZIPReader has no bounded read. Check the plain ZIP central directory
# before opening it. Reject ZIP64, split/duplicate entries and extraneous files.
static func _directory(path:String)->Dictionary:
	var f=FileAccess.open(path,FileAccess.READ)
	if not f or f.get_length()<22 or f.get_length()>Export.MAX_ARCHIVE+1048576:return {}
	f.seek_end(-22)
	var end=f.get_buffer(22)
	var count=end.decode_u16(10)
	var offset=end.decode_u32(16)
	if end.decode_u32(0)!=0x06054b50 or end.decode_u32(4) or end.decode_u16(20) or count!=end.decode_u16(8) or count<2 or count>770:return {}
	if offset+end.decode_u32(12)!=f.get_length()-22:return {}
	f.seek(offset)
	var names={}
	var total=0
	var mesh=RegEx.create_from_string(r"^meshes/[A-Za-z0-9_-]{1,128}\.glb$")
	for index in count:
		var d=f.get_buffer(46)
		if d.size()!=46 or d.decode_u32(0)!=0x02014b50 or d.decode_u16(8)&1 or d.decode_u16(10) not in [0,8] or d.decode_u16(34):return {}
		var n=d.decode_u16(28)
		if n<1 or n>150:return {}
		var name=f.get_buffer(n).get_string_from_ascii()
		var size=d.decode_u32(24)
		total+=size
		if names.has(name) or (size==0 and name!="meshes/") or size>Export.MAX_GLB or total>Export.MAX_ARCHIVE or name.length()!=n:return {}
		if name=="meshes/" and size!=0:return {}
		if name not in ["manifest.json","meshes/"] and not mesh.search(name):return {}
		names[name]=size
		var next=f.get_position()+d.decode_u16(30)+d.decode_u16(32)
		if next>f.get_length()-22 or d.decode_u32(42)+30+d.decode_u32(20)>offset:return {}
		f.seek(next)
	return names if names.has("manifest.json") and f.get_position()==f.get_length()-22 else {}

static func _read(c,path:String)->String:
	var names=_directory(path)
	var reader=ZIPReader.new()
	if not names or reader.open(path)!=OK:return "Choose an intact Grove Atelier ZIP under imports."
	var error=_restore(c,names,reader)
	reader.close()
	return error

static func _restore(c,names:Dictionary,reader:ZIPReader)->String:
	if reader.get_files()!=PackedStringArray(names.keys()):return "Inconsistent file list."
	names.erase("meshes/")
	var bytes=reader.read_file("manifest.json")
	if bytes.size()!=names["manifest.json"]:return "Incomplete manifest."
	var m=Store.parse(bytes.get_string_from_utf8())
	if m.get("format")!=Export.FORMAT or m.get("levels") not in [[2.0],[2.0,1.0,0.0]] or m.get("units")!="meters" or m.get("up")!="Y":
		return "Expected Grove Atelier assets in meters, Y up."
	if not m.get("instances") is Array or m.instances.is_empty() or m.instances.size()>Export.MAX_INSTANCES or not m.get("files") is Array or m.files.size()!=names.size()-1:
		return "Check the number of instances and meshes."
	var files={}
	for entry in m.files:
		if not entry is Dictionary or not entry.get("path") is String or entry.path=="manifest.json" or files.has(entry.path) or not names.has(entry.path):return "Invalid mesh entry."
		var data=reader.read_file(entry.path)
		if data.size()!=names[entry.path] or data.size()!=entry.get("bytes") or Export._digest(data)!=entry.get("sha256"):return "Mesh checksum mismatch for "+entry.path+"."
		files[entry.path]=entry.sha256
	var checked={}
	var used={}
	for row in m.instances:
		if not row is Dictionary or not row.get("id") is String or not row.get("record") is Dictionary or not row.get("files") is Array or row.files.size()!=m.levels.size():
			return "Incomplete design record."
		var p=row.record
		if not p.get("mesh") is Dictionary or not p.has_all(["name","pos"]) or not p.get("color","#ffffff") is String or not p.get("color","#ffffff").is_valid_html_color():return "Invalid design or color."
		var issue=Export.Atelier.validate(p.mesh)
		if issue:return issue
		var tint=Color.from_string(p.get("color",""),Color.WHITE)
		for i in row.files.size():
			var name=row.files[i]
			if not name is String or not files.has(name):return "Missing model for "+row.id+"."
			var key=JSON.stringify([p.mesh,tint.to_html(),m.levels[i]],"",true,true).sha256_text()
			if not checked.has(key):
				var encoded=Export.encode_asset(p.mesh,int(m.levels[i]),tint)
				if encoded.is_empty():return "Could not reproduce the exported geometry."
				checked[key]=Export._digest(encoded)
			if checked[key]!=files[name]:return "The design no longer matches "+name+". Use a matching Grove version."
			used[name]=true
		# Only visual/physical properties travel. Never copy gameplay links.
		var value={"kind":"box","zone":c.zone,"name":p.name,"pos":p.pos,"mesh":p.mesh}
		for field in ["scale","yaw","color","lod"]:
			if p.has(field):value[field]=p[field]
		c._put("props",row.id,value)
		if c.issue:return c.issue
	if used.size()!=files.size():return "Unexpected extra models."
	return ""
