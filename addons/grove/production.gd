@tool
extends RefCounted
## A focused specialist sees the workpiece's parameters, never raw geometry.
const Forge=preload("res://runtime/forge.gd")
const Rig=preload("res://runtime/rig.gd")
const TARGETS={
	"sculpting":{"props":"mesh"}, "surfaces":{"props":"finish"},
	"rigging":{"actors":"rig"}, "acting":{"actors":"expression","dialogue":"expression"}, "voices":{"actors":"voice"},
	"tactics":{"enemies":"tactics","items":"weapon"}, "progression":{"project":"builds"}
}
const FIT_FIELDS={
	"width":"width multiplier", "leg_ratio":"leg length multiplier",
	"detail":"detail (e.g. simple)", "accessory":'accessory, e.g. {"item":"hat","socket":"head","color":"#f0a020"}'
}
const SCHEMA={
	"expression":"mood (e.g. happy), intensity (0.75 for 75 percent)",
	"mesh":"profile (e.g. vase), size [width,height,depth] in meters, sides, twist in degrees, flutes, custom points",
	"finish":"pattern (e.g. copper), tint #RRGGBB, roughness, metallic, tiles, rotation in degrees, mapping, relief, seed, resolution in pixels",
	"rig":"body, style, height in meters, gait, gesture, stance, skin and hair #RRGGBB, feet, reach {prop:ID,hand,height}. "+FIT_FIELDS.width+", "+FIT_FIELDS.leg_ratio+", "+FIT_FIELDS.detail+", "+FIT_FIELDS.accessory,
	"voice":"profile (e.g. warm), speed, pitch, volume in dB",
	"tactics":"style (e.g. flank), squad, fov in degrees, speed in m/s, memory and interval in seconds, reach in meters",
	"weapon":"type (e.g. bolt, pulse, blade), magazine, reserve, reload in seconds, range in meters, cooldown, speed, gravity, stun, critical",
	"builds":"budget, step (XP per level), profiles keyed by ID with name, skills {speech,combat,repair}, perks [{name,level,stat,amount}]"
}

# Describe what the renderer and simulation recognize. These names have no
# part in deciding whether a model edit can be stored.
static func build_guide()->String:
	const Graph = preload("res://addons/grove/graph.gd")
	const Playable = preload("res://runtime/playable.gd")
	const English = preload("res://addons/grove/english.gd")
	const Campaign = preload("res://addons/grove/campaign.gd")
	const Assembly = preload("res://addons/grove/assembly_model.gd")
	const Tactics = preload("res://runtime/tactics.gd")
	const Levels = preload("res://runtime/levels.gd")
	var builtins = {
		"props.kind":Graph.KINDS, "props.texture":Graph.TEXTURES, "items.kind":Graph.ITEM_KINDS,
		"theme.mood":English.MOODS, "theme.graphics":English.GRAPHICS, "theme.voice":English.VOICES,
		"zones.style":English.ZONE_STYLES, "terrain.biome":Playable.Terrain.BIOMES,
		"level.shape":Levels.SHAPES, "level.doors":Levels.SIDES, "level finishes":Levels.FINISHES,
		"level and building styles":Levels.Architecture.STYLES,
		"finish.pattern":Playable.Finish.PALETTE.keys(),
		"mesh.profile":Forge.PROFILES.keys()+["custom","atelier"],
		"mesh.kind":Forge.Atelier.FAMILIES.keys()+["assembly"], "mesh.palette":Forge.Atelier.PALETTES.keys(),
		"mesh.surfaces patterns":Forge.Atelier.Coating.PALETTE.keys(),
		"part fields by shape":Forge.Atelier.Assembly.FORMS, "part.channel":Forge.Atelier.CHANNELS,
		"part.axis":Forge.Atelier.Assembly.AXES.keys(), "color names":Playable.COLORS.keys(),
		"rig":Rig.ENUM, "rig.accessory sockets by item":Rig.SLOTS, "rig.motion.clip":Rig.Retarget.CLIPS,
		"expression.mood":preload("res://runtime/expressions.gd").MOODS,
		"voice.profile":preload("res://runtime/locales.gd").VOICES.keys(),
		"tactics.style":Tactics.STYLES, "weapon.type":Tactics.TYPES,
		"goal targets by event":Graph.Goals.TARGETS, "skills":Playable.SKILLS.keys(),
		"perk.stat":preload("res://runtime/builds.gd").STATS
	}
	var guide = "Grove built-ins: "+JSON.stringify(builtins)+"\n"
	guide += """These are examples of what Grove recognizes. Other values are accepted. Unrecognized prop kinds look like boxes by default. Anything else can be built from parts.
Enemies can use the same looks: kind "actor" with optional rig and expression, or prop kind, texture, box_size, finish and mesh (profiles, custom parts, or an attached Godot scene), plus scale and yaw; without a look an enemy is a drone.
A mesh needs a profile. Grove scales it to size [width,height,depth]. Size, sides, twist and flutes have defaults. A custom profile also needs two or more points [[radius,height],...]. An atelier mesh needs a kind. Its size, seed and palette have defaults. Kind assembly also needs design.parts. Each part needs a name, shape, channel and the fields listed for its shape. Positions and sizes are [x,y,z], Y up. Rods can have a tip radius. Parts can use anchor (earlier part name), rotate [degrees,degrees,degrees], bevel, detail, vary, copies and step or orbit {axis,at}. Mesh inks map channels to colors and surfaces map channels or part:NAME to coatings. Mesh collision {mode:"fitted",level,exclude} fits the geometry.
Finish mapping can be uv or triplanar. A finish can change with when {flag,value,finish}. Rig motion needs a clip. Its hand, speed, amount and source {body,height,width,leg_ratio} have defaults.
"""
	guide += "Example prop meshes: "+JSON.stringify([Assembly.example_mesh(),Forge.recipe("vase"),
		{"profile":"custom","size":[1,2,1],"points":[[0.5,0],[1,0.4],[0.2,1]]}])+"\n"
	guide += """Walkable rooms are props with kind level, elevation in meters and level {shape:"room",width,depth,rise,style,doors,windows,roof,rails,floor_finish,wall_finish}. Furnishings can refer to the room by room_id. Props with kind building have a building object. Boxes can have box_size [width,height,depth]. Props can have elevation, solid for meshes and arrival_elevation for portals. Project spawn_elevation sets the starting height.
Shops and crafting use exchange.stations with offers, recipes and till. Dialogue variants are an array of alternative lines with requires.
Project components map IDs to definitions with numeric params and state, use and tick formulas, look shader formulas and tests. Project bindings map prop IDs to {component:ID,params}.
"""
	for role in Campaign.ROLES:
		guide += Campaign.ROLES[role]+": "+Campaign.external(role)+"\n"
	return guide

static func public_record(obj:Dictionary)->Dictionary:
	if not obj.get("mesh") is Dictionary or not (obj.mesh.has("data") or obj.mesh.has("surfaces") or obj.mesh.get("profile")=="scene"): return obj
	var copy=obj.duplicate()
	copy.mesh=obj.mesh.duplicate()
	copy.mesh.erase("data")
	if obj.mesh.get("profile")=="scene": copy.mesh.erase("source")
	if copy.mesh.get("surfaces") is Dictionary:
		copy.mesh.surfaces=copy.mesh.surfaces.duplicate(true)
		for surface in copy.mesh.surfaces.values():
			if surface is Dictionary: surface.erase("source")
	return copy

static func field(role:String,table:String)->String:
	return TARGETS.get(role,{}).get("project" if table in ["","zones"] else table,"")

static func current(w:Dictionary,focus:Dictionary,key:String)->Dictionary:
	var value=w.get("builds") if key=="builds" else focus.get("record",{}).get(key)
	return value if value is Dictionary else {}

static func acting_target(w:Dictionary,focus:Dictionary)->String:
	if focus.get("table") not in ["actors","dialogue"] or not focus.get("id","") or not w.get(focus.table,{}).has(focus.id) or focus.get("record")!=w[focus.table][focus.id]:
		return "Select the actor or line again before changing its expression."
	return ""

static func _fit_field(request:String)->String:
	var words=request.to_lower()
	if RegEx.create_from_string("\\b(?:and|also|then|height|stance|gait|gesture|hair|skin|reach|feet|foot|style|pilot|mechanic|traveler|traveller|tall|compact|regular)\\b|[,;]").search(words):
		return ""
	var matchers={
		"width":"width|wider|narrower",
		"leg_ratio":"leg length|leg ratio|leg_ratio|longer legs|shorter legs",
		"detail":"detail|triangle count|low.poly",
		"accessory":"accessory|lantern|baton|hat|pack|backpack"
	}
	var field=""
	for key in matchers:
		if RegEx.create_from_string("\\b(?:"+matchers[key]+")\\b").search(words):
			if field: return ""
			field=key
	return field

# For single-property acting requests, do not show or let the model
# supply the other value. A repair note is not a new request.
static func _acting_field(text:String)->String:
	var words=text.get_slice("\n",0).to_lower()
	var intensity=RegEx.create_from_string(r"\b(?:intensity|strength|amount|percent)\b|%|\b(?:at|to) +[0-9.]+").search(words)
	if not intensity:return "mood" if words.strip_edges() else ""
	var moods=preload("res://runtime/expressions.gd").MOODS+preload("res://addons/grove/expression_english.gd").ALIASES.keys()
	if RegEx.create_from_string(r"\b("+"|".join(moods)+r"|mood)\b").search(words):return ""
	return "intensity"

static func query(text:String,w:Dictionary,focus:Dictionary,key:String)->String:
	var old=current(w,focus,key).duplicate()
	old.erase("data")
	if key=="mesh": old=public_record({"mesh":old}).mesh
	var schema=SCHEMA[key]
	var lower=text.to_lower()
	if key=="expression":
		var part=_acting_field(text)
		if part=="intensity":
			old={"intensity":old.get("intensity",1.0)}
			schema='Intensity. Divide a percentage by 100. Example: 50 percent -> {"intensity":0.5}.'
		elif part=="mood":
			old={"mood":old.get("mood","neutral")}
			schema='Mood. Example: a smile -> {"mood":"happy"}.'
	if key=="rig":
		old.erase("motion")
		var field=_fit_field(lower)
		if field:
			var defaults={"width":1.0,"leg_ratio":1.0,"detail":"full","accessory":null}
			old={field:old.get(field,defaults[field])}
			var forms={
				"width":'{"width":1.03}',
				"leg_ratio":'{"leg_ratio":1.02}',
				"detail":'{"detail":"full"}',
				"accessory":'{"accessory":{"item":"hat","socket":"head","color":"#348fb3"}}'
			}
			schema="Edit "+field+". "+FIT_FIELDS[field]+" Example output: "+forms[field]
	# Numeric changes use smaller schemas to help local models stay in scope.
	if key=="finish" and "roughness" in lower and not "metallic" in lower and not " and " in lower:
		schema='Roughness. Example: roughness of one half -> {"roughness":0.5}.'
		old={"roughness":old.get("roughness",0.5)}
	if key=="voice" and "pitch" in lower and not " and " in lower:
		schema='Pitch. Example: pitch of one -> {"pitch":1}.'
		old={"pitch":old.get("pitch",1)}
	return "Return a JSON dictionary with the changes. "+schema+"\nCurrent values: "+JSON.stringify(old)+"\nRequest: "+text

static func plan(changes:Dictionary,w:Dictionary,focus:Dictionary,key:String,text:String="")->Dictionary:
	if changes.is_empty(): return {"error":"The model returned no changes."}
	var value=current(w,focus,key).duplicate(true)
	if key=="expression":
		var target_issue=acting_target(w,focus)
		if target_issue:return {"error":target_issue}
	if key=="rig":
		if focus.get("table")!="actors" or not w.get("actors",{}).has(focus.get("id","")):
			return {"error":"Select an actor for rigging."}
		if focus.get("record")!=w.actors[focus.id]:
			return {"error":"Select the actor again before applying a rig change."}
	if key=="voice" and value.is_empty(): value.profile="warm"
	if key=="mesh" and value.is_empty() and changes.get("profile") in Forge.PROFILES:
		value=Forge.recipe(changes.profile)
	if key=="builds" and changes.get("profiles") is Dictionary:
		var profiles=value.get("profiles",{}).duplicate(true)
		profiles.merge(changes.profiles,true)
		changes=changes.duplicate()
		changes.profiles=profiles
	value.merge(changes,true)
	var patch={}
	patch[key]=value
	if key=="builds": return {"ops":[{"op":"project","value":patch}]}
	return {"ops":[{"op":"patch","table":focus.table,"id":focus.id,"value":patch}]}
