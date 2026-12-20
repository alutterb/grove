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
# Reusable motion snapshots are created by English and kept out of model edits.
const FIT_FIELDS={
	"width":"width: body width multiplier from 0.8 to 1.25. A percentage of normal width is divided by 100.",
	"leg_ratio":"leg_ratio: leg length multiplier from 0.90 to 1.10. A percentage of normal length is divided by 100.",
	"detail":"detail: simple or full. Use simple for lower triangle counts.",
	"accessory":'accessory: {"item":"lantern","socket":"left hand","color":"#f0a020"}. Use a lantern or baton on a left hand or right hand, hat on head, pack on back. Always include all three fields and a six-digit hex color.'
}
const SCHEMA={
	"expression":'mood: neutral, happy, sad, angry, surprised, worried or curious. intensity: 0 to 1. Return only requested fields. Example: happy at 75 percent -> {"mood":"happy","intensity":0.75}.',

	"mesh":"profile: vase, urn, bowl, beacon, column, spire, crystal, bell, bottle, lantern or pawn. size: [width,height,depth] in meters. sides: 3 to 64. twist: -360 to 360 degrees. flutes: 0 to 16, at most sides / 3. Use only size for imported geometry.",
	"finish":"pattern: copper, brass, marble, oak, ceramic, linen, slate or basalt. tint: hex #RRGGBB. roughness, metallic: 0 to 1. tiles: 0.1 to 16. rotation in degrees. mapping: uv or triplanar. relief: 0 to 2. seed: 0 to 65535. resolution: 64, 128 or 256.",
	"rig":"body: tall, regular or compact. style: traveler, pilot or mechanic. height: 1.45 to 2.1 meters. gait: brisk, steady or measured. gesture: reserved, relaxed or lively. stance: guarded or neutral. skin, hair: hex #RRGGBB. feet: boolean. reach: {prop: existing prop ID, hand: left or right, height: meters}. "+FIT_FIELDS.width+" "+FIT_FIELDS.leg_ratio+" "+FIT_FIELDS.detail+" "+FIT_FIELDS.accessory,
	"voice":"profile: bright, calm, deep, warm or clear. speed: 0.65 to 1.5. pitch: 0.75 to 1.35. volume: -24 to 6 dB.",
	"tactics":"style: guard, flank, cover or rush. squad: lowercase id. fov: 15 to 360 degrees. speed: 0.2 to 8. memory: 0.2 to 30 seconds. reach: 1 to 30 meters. interval: 0.2 to 10 seconds.",
	"weapon":"type: bolt, pulse or blade. magazine: 1 to 500. reserve: 0 to 100000. reload: 0.1 to 15 seconds. range: 1 to 60. cooldown: 0.06 to 5. speed: 1 to 160. gravity: 0 to 30. stun: 0 to 5. critical: 1 to 5.",
	"builds":"budget: 1 to 30. step: XP per level, 1 to 100000. profiles: dictionary keyed by lowercase ID with name, skills {speech:int,combat:int,repair:int} summing to at most budget, optional perks [{name:text,level:int,stat:speech|combat|repair|damage|armor,amount:int}]. Preserve all perks on the changed profile."
}

static func public_record(obj:Dictionary)->Dictionary:
	if not obj.get("mesh") is Dictionary or not (obj.mesh.has("data") or obj.mesh.has("surfaces") or obj.mesh.get("profile")=="scene"): return obj
	var copy=obj.duplicate()
	copy.mesh=obj.mesh.duplicate()
	copy.mesh.erase("data")
	if obj.mesh.get("profile")=="scene": copy.mesh.erase("source")
	if copy.mesh.has("surfaces"):
		copy.mesh.surfaces=copy.mesh.surfaces.duplicate(true)
		for surface in copy.mesh.surfaces.values():surface.erase("source")
	return copy

static func field(role:String,table:String)->String:
	return TARGETS.get(role,{}).get("project" if table in ["","zones"] else table,"")

static func current(w:Dictionary,focus:Dictionary,key:String)->Dictionary:
	if key=="builds": return w.get("builds",{})
	return focus.get("record",{}).get(key,{})

# Don't request a model turn for targets with no face to animate.
static func acting_target(w:Dictionary,focus:Dictionary)->String:
	if focus.get("table") not in ["actors","dialogue"] or not focus.get("id","") or not w.get(focus.table,{}).has(focus.id) or focus.get("record")!=w[focus.table][focus.id]:
		return "Select the actor or line again before changing its expression."
	if focus.table=="actors":
		return "" if focus.record.has("rig") else "Rig this actor before directing its expression."
	if not w.actors.get(focus.record.get("speaker",""),{}).has("rig"):
		return "Select a line spoken by a rigged actor."
	for alt in focus.record.get("variants",[]):
		if alt.has("speaker") and not w.actors.get(alt.speaker,{}).has("rig"):
			return "Rig all alternate speakers before directing this line."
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
			schema='Only intensity. Use a number from 0 to 1. Divide a percentage by 100. Example: 50 percent -> {"intensity":0.5}.'
		elif part=="mood":
			old={"mood":old.get("mood","neutral")}
			schema='Only mood. Choose neutral, happy, sad, angry, surprised, worried or curious. Example: a smile -> {"mood":"happy"}.'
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
			schema="Edit only "+field+". "+FIT_FIELDS[field]+" Example output: "+forms[field]
	# Numeric changes use smaller schemas to help local models stay in scope.
	if key=="finish" and "roughness" in lower and not "metallic" in lower and not " and " in lower:
		schema='Only roughness, a number from 0 to 1. Example: roughness of one half -> {"roughness":0.5}.'
		old={"roughness":old.get("roughness",0.5)}
	if key=="voice" and "pitch" in lower and not " and " in lower:
		schema='Only pitch, a number between 0.75 and 1.35. Example: pitch of one -> {"pitch":1}.'
		old={"pitch":old.get("pitch",1)}
	return "Return a JSON dictionary with ONLY requested changes. No wrapper, extra fields or explanations. "+schema+"\nCurrent values: "+JSON.stringify(old)+"\nRequest: "+text

static func plan(changes:Dictionary,w:Dictionary,focus:Dictionary,key:String,text:String="")->Dictionary:
	if changes.is_empty(): return {"error":"The model returned no changes."}
	var value=current(w,focus,key).duplicate(true)
	if key=="expression":
		var target_issue=acting_target(w,focus)
		if target_issue:return {"error":target_issue}
		var part=_acting_field(text)
		if part and changes.keys()!=[part]:return {"error":"Change only the requested "+part+"."}
		if not value.has("mood") and not changes.has("mood"):return {"error":"Choose a mood before changing its intensity."}
		var issue=preload("res://runtime/expressions.gd").validate(value.merged(changes,true))
		if issue:return {"error":issue}
	if key=="rig":
		if focus.get("table")!="actors" or not w.get("actors",{}).has(focus.get("id","")):
			return {"error":"Select an actor for rigging."}
		if focus.get("record")!=w.actors[focus.id]:
			return {"error":"Select the actor again before applying a rig change."}
		if changes.has("motion"):
			return {"error":"Use English to create or retarget a motion."}
		var field=_fit_field(text)
		if field and changes.keys()!=[field]:
			return {"error":"Expected only "+field+". Preview one rig change at a time."}
		var issue=Rig.validate(value.merged(changes,true))
		if issue: return {"error":issue}
	if key=="voice" and value.is_empty(): value.profile="warm"
	if key=="mesh":
		if value.get("profile") in ["glb","scene"]:
			if changes.keys()!=["size"]: return {"error":"Only size may be changed on an imported model. Use the import tool to replace the source." if value.profile=="glb" else "Grove can change the size of a Godot scene. Change its art in Godot."}
		elif changes.get("profile")=="glb":
			return {"error":"Use Import GLB to attach an external file."}
		elif value.is_empty() or (changes.has("profile") and value.get("profile")!=changes.profile):
			if not changes.get("profile") in Forge.PROFILES: return {"error":"Choose an available mesh profile."}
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
