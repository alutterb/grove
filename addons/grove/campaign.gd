@tool
extends RefCounted
## Models emit small authoring requests. The local compiler stamps sources,
## merges records and retains all unrelated settings before the permission check.
const English=preload("res://addons/grove/english.gd")
const Lore=preload("res://runtime/lore.gd")
const LOD=preload("res://runtime/lod.gd")
const SITE_ROLES=["terrain","architecture","detail"]
const ROLES={
	"partition":"partition","atlas":"textures",
	"terrain":"terrain","architecture":"building","detail":"lod",
	"continuity":"saves","translation":"localization","archivist":"lore",
	"economy":"exchange","diplomacy":"diplomacy","residents":"mind","deadlines":"timer"
}
const SELECTED={"residents":"actors","deadlines":"goals","terrain":"zones","architecture":"props","detail":"props"}
const REFERENCES={
	"terrain":[],"architecture":[],"detail":[],
	"economy":["items","props","actors"],"diplomacy":["factions"],
	"residents":["props","zones","actors","enemies"],"deadlines":["props","items","factions"]
}
const EXAMPLES={
	"atlas":["Enable texture streaming","Disable texture streaming","Use 4 layers per atlas","Set texture resolution to 128 pixels","Set the texture budget to 512 KiB","Stream textures within 50 meters","Upload 3 textures per frame","Set texture compression to Zstd","Use raw textures","Show texture stats","Hide texture stats"],
	"partition":["Enable world partitioning","Disable world partitioning","Set partition size to 32 meters","Cache 8 world pages","Prefetch 1 partition ring","Set the page budget to 512 KiB","Show partition stats","Hide partition stats"],
	"terrain":["Set the biome of it to heath","Set the maximum slope of it to 35 degrees","Raise a hill named Ridge at (2, -8) by 3 meters with radius 10","Dig a basin named Pool at (5, 4) by 2 meters with radius 5","Flatten a pad named Base at (0, 0) to 2 meters with radius 6","Paint a snow patch named Cap at (2, -8) with radius 5","Set the height of Ridge in this zone to 4 meters","Move hill Ridge to (8, -8)","Remove terrain feature Ridge","Clear terrain"],
	"architecture":["Resize it to 12 by 10 meters","Set the building style of it to gallery","Give it front and back doors","Add a left entrance to it","Remove the back door from it","Set the doorway width of it to 3 meters","Set the wall height of it to 5 meters","Add a partition across it","Remove the partition from it","Enable windows on it","Disable the roof on it","Disable occlusion for it","Paint the roof of it teal","Paint the trim of it red","Paint the floor of it gray"],
	"detail":["Give it detail distances of 8 and 24 meters","Enable LOD for it","Disable LOD for it"],
	"economy":["Use Token as the currency","Stock Desk with 4 Ore at 2 Token each","Give Desk a till of 20 Token","Let Desk buy Ore for 1 Token","At Desk craft 1 Gear from 2 Ore","Set the inventory limit for Ore to 16","Require open is true to buy Ore at Desk"],
	"diplomacy":["Propagate reputation up to 2 hops","Track relations between Tide and Sun as Coast","Set Coast’s conflict threshold to 10","Set Coast’s alliance threshold to 5","Use treaty as the ceasefire flag for Coast"],
	"residents":["Set Ada’s witness radius to 6 meters","Set Ada’s starting trust to 2","When Ada sees me use Bell remember signal and gain 1 trust","When Ada remembers signal set heard true","Give Ada a goal named Watch with priority 2 when remembering signal in Main at (2, 3) to stand guard"],
	"deadlines":["Give Signal a deadline of 30 seconds","Pause Signal at Bell","When Signal fails set late true","Restart Signal at Bell","Clear deadline for Signal"],
	"continuity": ["Keep 3 autosaves","Name save slot 1 Journey","Autosave every 120 seconds","Autosave on travel","Disable autosaves"],
	"translation": ['Translate Welcome into es as "Hola."','Translate choice "Ask" of Welcome into fr as "Demander"','Set dialogue language to es','Set dialogue audio to original','Add variant Return to Welcome when ready is true: "Welcome back."'],
	"archivist": ['Record fact home: Ada\'s home is "West" from props.sign.text','Change fact home to "East"']
}

static func site_prop_role(prop:Dictionary)->String:
	if prop.get("kind")=="building": return "architecture"
	var mesh=prop.get("mesh",{})
	if mesh.get("profile")!="glb" and mesh.get("sides",0)>=LOD.MIN_SIDES: return "detail"
	return ""

static func target_error(focus:Dictionary,role:String)->String:
	if role not in ROLES: return "Choose a campaign specialist."
	if role in SELECTED:
		if focus.get("table")!=SELECTED[role] or not focus.get("id",""):
			if role=="terrain": return "Select one zone for terrain."
			if role=="architecture": return "Select one walkable building."
			if role=="detail": return "Select one procedural mesh for distance detail."
			return "Select one actor for resident behavior." if role=="residents" else "Select one goal for deadlines."
	elif role in ["economy","diplomacy","partition","atlas"] and focus.get("table","") not in ["","project","zones"]:
		return "Choose world or zone scope for "+role+"."
	return ""

static func scope(plan:Dictionary,focus:Dictionary,role:String)->String:
	var issue = target_error(focus,role)
	if issue: return issue
	if not plan.get("ops") is Array or plan.ops.size()!=1: return "Request one campaign change at a time."
	var op=plan.ops[0]
	if not op is Dictionary or not op.get("value") is Dictionary: return "Supply a patch or project change."
	if role in SELECTED:
		if op.get("op")=="patch" and op.get("table")==SELECTED[role] and op.get("id")==focus.id and op.value.keys()==[ROLES[role]]: return ""
		return "Only edit %s.%s.%s." % [focus.table,focus.id,ROLES[role]]
	if role=="translation" and focus.get("table")=="dialogue":
		if op.get("op")=="patch" and op.get("table")=="dialogue" and op.get("id")==focus.get("id"): return ""
		return "Translate only the selected dialogue record."
	if op.get("op")=="project" and focus.get("table","") in ["","project","zones"] and op.value.keys()==[ROLES[role]]: return ""
	return "Choose a world or zone for project settings, or select one dialogue record for translation."

# Only send reference names and IDs, preferring those mentioned by the author.
static func _references(table:Dictionary,text:String)->Array:
	var hits=[]
	var others=[]
	for id in table:
		var label=table[id].get("name",id)
		if text.contains(id) or text.contains(label.to_lower()):
			hits.append([id,label])
			if hits.size()>=16: break
		elif others.size()<16:
			others.append([id,label])
	return (hits+others).slice(0,16)

static func _focused_context(text:String,w:Dictionary,focus:Dictionary,role:String)->Dictionary:
	var context={}
	for table in REFERENCES[role]:
		context[table]=_references(w.get(table,{}),text.to_lower())
	if role in SELECTED:
		var record=w.get(SELECTED[role],{}).get(focus.get("id",""),{})
		context.target={"id":focus.get("id"),"name":record.get("name")}
		context.current=record.get(ROLES[role],{})
		# Keep prompts small even at the terrain feature limit. Editing goes
		# through the compiler, which always has the complete ordered list.
		if role=="terrain" and context.current.get("features",[]).size()>8:
			context.current=context.current.duplicate()
			var features=[]
			var lower=text.to_lower().replace(" ","_")
			for feature in context.current.features:
				if lower.contains(feature.id) and features.size()<8: features.append(feature)
			context.current.erase("features")
			context.current.mentioned_features=features
	elif role=="economy":
		var current=w.get("exchange",{})
		context.currency=current.get("currency")
		context.stations=[]
		for station in current.get("stations",{}):
			if context.stations.size()>=12: break
			context.stations.append(station)
	else:
		var current=w.get("diplomacy",{})
		context.hops=current.get("hops",1)
		context.pacts=current.get("pacts",{}).keys()
	return context

static func query(text:String,w:Dictionary,focus:Dictionary,role:String)->String:
	var context={}
	if role=="atlas":
		var words=text.to_lower()
		var values=RegEx.create_from_string(r"\b[0-9]+(?:\.[0-9]+)?\b").search_all(text)
		var command=""
		if values.size()==1:
			var unit=RegEx.create_from_string(r"(?i)\b(kib|mib|kb|mb)\b").search(text)
			if unit:command="Set the texture budget to N "+unit.get_string(1)
			elif "layer" in words:command="Use N layers per atlas"
			elif "upload" in words or "frame" in words:command="Upload N textures per frame"
			elif "radius" in words or "meter" in words or "metre" in words:command="Stream textures within N meters"
			elif "resolution" in words or "pixel" in words:command="Set texture resolution to N pixels"
		if command:
			return 'Return JSON only '+JSON.stringify({"command":command})+'. Replace N with the requested number. Keep all other words unchanged. Request: '+text
		if values.is_empty():
			var options=[]
			if "monitor" in words or "stat" in words or "overlay" in words: options=["Show texture stats","Hide texture stats"]
			elif "compress" in words or "raw" in words or "zstd" in words: options=["Set texture compression to Zstd","Use raw textures"]
			else:options=["Enable texture streaming","Disable texture streaming"]
			return 'Choose one answer and copy it unchanged. Return JSON only.\n'+JSON.stringify({"command":options[0]})+"\n"+JSON.stringify({"command":options[1]})+"\nRequest: "+text
		return 'Return one JSON object {"command":"..."} for ONE texture control using '+JSON.stringify(EXAMPLES.atlas)+"\nRequest: "+text
	if role=="partition":
		# Keep numerical commands unambiguous for small local models. The
		# compiler merges the result with the full current configuration.
		var lower=text.to_lower()
		var numbers=RegEx.create_from_string(r"\b[0-9]+(?:\.[0-9]+)?\b").search_all(text)
		var command=""
		if numbers.size()==1:
			if "kib" in lower: command="Set the page budget to N KiB"
			elif "prefetch" in lower or "ring" in lower: command="Prefetch N partition rings"
			elif "cache" in lower or "memory" in lower or "pages" in lower: command="Cache N world pages"
			elif "wide" in lower or "size" in lower or "meter" in lower or "metre" in lower: command="Set partition size to N meters"
		if command:
			return 'Return only JSON '+JSON.stringify({"command":command})+'. Replace N with the requested whole number. Keep every other word. Request: '+text
		if numbers.is_empty() and RegEx.create_from_string(r"\b(stats|statistics|monitor|overlay)\b").search(lower):
			return 'Choose one answer for the visibility of the partition monitor. Copy it unchanged. Return JSON only.\n{"command":"Show partition stats"}\n{"command":"Hide partition stats"}\nRequest: '+text
		if numbers.is_empty() and ("turn " in lower or "enable" in lower or "disable" in lower or "single file" in lower):
			if not ("cache" in lower or "prefetch" in lower):
				return 'Choose one answer. Copy it unchanged. Return JSON only.\n{"command":"Enable world partitioning"}\n{"command":"Disable world partitioning"}\nRequest: '+text
	if role in SITE_ROLES:
		context=_focused_context(text,w,focus,role)
		var lower=text.to_lower()
		var numbers=RegEx.create_from_string(r"\b[0-9]+(?:\.[0-9]+)?\b").search_all(text)
		var instruction="Translate to ONE Grove English sentence. Return only JSON {\"command\":\"...\"}. The word it means the selected target. Examples: "+JSON.stringify(EXAMPLES[role])
		# Constrain single-parameter requests without substituting values for
		# the model. Each response must still pass English and scope checks.
		if role=="terrain" and RegEx.create_from_string(r"\b(biome|snowy?|meadow|canyon|heath|dune)\b").search(lower) and not RegEx.create_from_string(r"\b(patch|feature|paint|hill|pad|basin)\b").search(lower):
			instruction="Choose the closest biome for the request. Copy exactly one of these JSON answers unchanged."
			for biome in preload("res://runtime/terrain.gd").BIOMES:
				instruction+='\n{"command":"Set the biome of it to '+biome+'"}'
		elif role=="architecture" and numbers.size()==1 and RegEx.create_from_string(r"\b(doorways?|doors?|entrances?)\b").search(lower) and ("wid" in lower or "across" in lower):
			instruction='Return only JSON {"command":"Set the doorway width of it to N meters"}. Replace N with the requested width.'
		elif role=="detail" and numbers.size()==2:
			instruction='Return only JSON {"command":"Give it detail distances of N and F meters"}. Replace N with the near distance and F with the far distance. Keep both requested numbers.'
		return instruction+"\nReference data: "+JSON.stringify(context)+"\nRequest: "+text
	if role=="economy" and " and " not in text.to_lower():
		# Stock quantity and unit price are different arguments. A generic list
		# of buyback and sales examples can make small models drop the quantity.
		var selling = RegEx.create_from_string(r"(?i)\b(stock|sell|selling|offer|sells)\b")
		var amounts = RegEx.create_from_string(r"\b[0-9]+\b").search_all(text)
		if selling.search(text) and amounts.size()==2:
			return 'Return only JSON {"command":"Stock STATION with N ITEM at P CURRENCY each"}. N is the quantity for sale. P is the price per unit. Keep both numbers. Use the exact names in the request.\nReference data: '+JSON.stringify(_focused_context(text,w,focus,role))+"\nRequest: "+text
	if role=="diplomacy" and "hop" in text.to_lower() and " and " not in text.to_lower():
		return 'Return only JSON {"command":"Propagate reputation up to N hops"}. Replace N with the requested whole number. Request: '+text
	if role in REFERENCES:
		context=_focused_context(text,w,focus,role)
	elif role=="archivist":
		context.facts=Lore.context(w,text,focus)
		context.subjects=[]
		for table in ["zones","actors","props","dialogue","quests","items"]:
			for key in w[table]:
				if context.subjects.size()>=48: break
				context.subjects.append(table+"."+key)
	else:
		context.current=w.get(ROLES[role],{})
	if role=="translation" and focus.get("table")=="dialogue":
		context.target=focus
	if role=="continuity":
		var lower=text.to_lower()
		if "autosave" in lower and ("every" in lower or "interval" in lower) and " and " not in lower:
			return 'Return only JSON {"command":"Autosave every N seconds"}. Replace N with the requested number of seconds. Request: '+text
	return 'Translate this request to ONE Grove English sentence. Respond only as {"command":"..."}. Use these patterns: '+JSON.stringify(EXAMPLES[role])+"\nReference data: "+JSON.stringify(context)+"\nRequest: "+text

static func compile(reply:Dictionary,w:Dictionary,focus:Dictionary,role:String)->Dictionary:
	if reply.size()!=1 or not reply.get("command") is String or "\n" in reply.command or reply.command.length()>4096:
		return {"error":"The specialist must supply one English command."}
	var plan=model_commands([reply.command],w,focus)
	if plan.has("error"): return plan
	# English may auto-enable simulation. A specialist cannot authorize that
	# additional project change on behalf of the simulation specialist.
	if plan.ops.size()>1 and role in ["diplomacy","residents"] and plan.ops[0].get("value",{}).has("simulation"):
		return {"error":"Use Enable factions in English first." if role=="diplomacy" else "Use Enable simulation in English first."}
	var error=scope(plan,focus,role)
	return {"error":error} if error else plan

# Commands from a model are its reply, not the author's lines. Show a question
# instead of compiling it, and say who wrote a line Grove can't use.
static func model_commands(lines:Array,w:Dictionary,focus:Dictionary)->Dictionary:
	for line in lines:
		if line.strip_edges().ends_with("?"):
			return {"error":"The model asked: “%s” Add the answer to your request and preview again. Nothing changed."%line.strip_edges()}
	var plan=English.plan("\n".join(lines),w,focus)
	if plan.has("error"): return {"error":"Grove couldn't use the model's reply as commands. Nothing changed.\n"+plan.error}
	return plan

static func external(role:String)->String:
	match role:
		"atlas": return "One project op for textures {size:32|64|128|256, layers:1..16, budget_kib:16..65536, radius:1..8192 meters, uploads:1..16, compression:zstd|raw, monitor:boolean}. Keep unrelated settings. Null disables texture streaming."
		"partition": return "One project op for partition {size:8..256 meters, cache:1..64 pages, prefetch:0..4 partition rings, page_kib:64..4096 KiB, monitor:boolean}. Use integers for numeric settings. Show the monitor only if requested. Preserve all other settings. Set partition to null only to disable world partitioning."
		"terrain": return "Patch only terrain on the selected zone. Preserve all unrelated settings and ordered features. Use biome meadow|snow|canyon|heath|dune, optional slope 5..45 degrees and features [{id,kind:hill|basin|pad|paint,pos:[x,z],radius,height}]. A paint feature uses biome instead of height."
		"architecture": return "Patch only building on the selected walkable building. Preserve unrelated fields. Use width and depth 6..30, height 3..8, style studio|gallery|lodge|workshop, doors [front|back|left|right], door_width 1.6..5, partition none|across|along, windows, roof, occlusion booleans, and trim_color, roof_color, floor_color as #RRGGBB."
		"detail": return "Patch only lod on the selected procedural mesh with 12 or more sides. Use {near:meters, far:meters} from 1 to 2048 with far at least 0.01 above near, or null to disable."
		"economy": return "Edit project.exchange only. Keep currency, caps and other stations. Station keys are actors.ID or props.ID. Offers by item have stock, price and optional buyback. Recipes by item have count and ingredients by item ID."
		"diplomacy": return "Edit project.diplomacy only. Use hops 1..6 and pacts by ID with distinct faction IDs a and b, integer conflict and alliance thresholds, and an optional truce flag. Preserve existing pacts."
		"residents": return "Patch only mind on the selected actor. Preserve unrelated radius, trust, witnesses, bond and goals."
		"deadlines": return "Patch only timer on the selected goal. Use seconds, optional prop IDs start, pause, resume, restart and fail, and optional failure and retry effects. Preserve other controls."
		"continuity": return "One project op for saves {slots:[names],autosaves:0..6,interval:0 or 5..3600 seconds,travel:bool}. Preserve unrelated keys."
		"translation": return "One project op for localization {source:'en',locale:'es',audio:'original' or 'silent'}, or one patch on selected dialogue.translations, mapping language code to {text, name, choices:{source label:translated label}}. Keep existing locales."
	return "Lore uses source digests. Prefer the English Record fact and Repair fact commands to edit it. Do not invent digests."
