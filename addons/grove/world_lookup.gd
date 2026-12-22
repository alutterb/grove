@tool
extends RefCounted
## Bounded world index plus read-only find/read requests for models working on
## games too large to send whole. Keeps what a model reads across turns in the
## same request, refreshing edited records and dropping the oldest with notice.
const Production = preload("res://addons/grove/production.gd")
const Store = preload("res://addons/grove/workspace.gd")
const Decisions = preload("res://addons/grove/memory_english.gd")
const Lore = preload("res://runtime/lore.gd")

# All prompt-room budgets live here so request size stays flat as a game grows.
const WHOLE_LIMIT = 200000       # Public world JSON up to this size may go whole.
const RELEVANT_LIMIT = 40000     # Selected, named, linked and nearby records in context.
const LOOKUP_LIMIT = 200000      # Retained find + read results carried across rounds.
const FIND_PAGE_LIMIT = 100      # Max matches per find call before paginating with offset.
const INDEX_PLACES_LIMIT = 48    # Inline places in compact index (rest counted + searchable).
const INDEX_NAMES_LIMIT = 60     # Sample remaining record names in compact index.
const PROJECT_FIELD_LIMIT = 8000 # Project fields above this become readable project.<key> stubs.
const RECENT_OPS_LIMIT = 8000    # Bounded summary of records added/changed so far in builds.

const TABLES = ["zones","actors","props","dialogue","quests","items","factions","enemies","goals","scripts"]
const TABLE_ALIASES = {
	"zone":"zones", "zones":"zones", "place":"zones", "places":"zones",
	"actor":"actors", "actors":"actors", "character":"actors", "characters":"actors",
	"prop":"props", "props":"props", "object":"props", "objects":"props",
	"dialogue":"dialogue", "dialogues":"dialogue", "line":"dialogue", "lines":"dialogue",
	"quest":"quests", "quests":"quests", "item":"items", "items":"items",
	"faction":"factions", "factions":"factions", "enemy":"enemies", "enemies":"enemies",
	"goal":"goals", "goals":"goals", "script":"scripts", "scripts":"scripts",
	"decision":"decisions", "decisions":"decisions", "memory":"decisions"
}
const FIND_FIELDS = ["query","table","kind","zone","offset","limit"]
const READ_FIELDS = ["ref","offset"]

const GUIDE = 'To search the game or project decisions, include "find" beside or instead of edits: {"find":{"query":"words","table":"zones|actors|props|dialogue|quests|items|factions|enemies|goals|scripts|decisions","zone":"zone_id","kind":"sign","offset":0}} (or an array; all fields optional). To read full records, decisions or omitted project fields, include "read":["actors.id","decisions.id"] (or {"ref":"table.id","offset":0} for a long one). Grove keeps what you read across turns and replies with results so you can carry on.'

# The focused editor opens an index in which other objects are outlines.
const OUTLINE_FIELDS = "text, description, color, finish, texture and lod"
const OUTLINES = "Objects other than the selected one are outlines here. They leave out " + OUTLINE_FIELDS + ", and their mesh may be a stand-in. Use read for a full record."

static func new_state() -> Dictionary:
	return {"reads":[], "finds":[], "dropped_reads":[], "dropped_finds":[], "last_sig":"", "repeat_count":0, "last_rendered":""}

static func _collect_strings(value, out:Dictionary) -> void:
	if value is String:
		if value.length() > 0 and value.length() <= 64: out[value] = true
	elif value is Dictionary:
		for k in value:
			if k is String and k.length() > 0 and k.length() <= 64: out[k] = true
			_collect_strings(value[k], out)
	elif value is Array:
		for item in value: _collect_strings(item, out)

static func _pos_of(rec:Dictionary):
	var p = rec.get("pos")
	if p is Array and p.size() >= 2 and (p[0] is int or p[0] is float) and (p[1] is int or p[1] is float):
		return Vector2(float(p[0]), float(p[1]))
	return null

# Estimate whether the whole public world fits within WHOLE_LIMIT, stopping
# early on large worlds so we never stringify megabytes unnecessarily.
static func _try_whole(w:Dictionary, keep_rows:bool=true) -> Dictionary:
	var total = 0
	var rows = []
	for key in w:
		if key in TABLES or key in Store.MANAGED: continue
		total += JSON.stringify(w[key], "", true, true).length() + key.length() + 4
		if total > WHOLE_LIMIT: return {"fits":false}
	for t in TABLES:
		var table = w.get(t, {})
		if not table is Dictionary: continue
		for id in table:
			var row = [t, id, Production.public_record(table[id])]
			total += JSON.stringify(row, "", true, true).length() + 1
			if total > WHOLE_LIMIT: return {"fits":false}
			if keep_rows: rows.append(row)
	return {"fits":true, "rows":rows}

static func _named_in(short:String, key:String, label:String) -> bool:
	if not label.is_empty() and short.contains(label.to_lower()): return true
	var lower = key.to_lower()
	if lower.length() >= 3:
		if short.contains(lower): return true
		if "_" in lower and short.contains(lower.replace("_", " ")): return true
	elif lower.length() > 0:
		var re = RegEx.create_from_string("\\b" + lower + "\\b")
		if re.search(short) != null: return true
	return false

static func _build_index(w:Dictionary, zone:String, counts:Dictionary, kinds:Dictionary, zone_counts:Dictionary, omitted_total:int, other_ids_omitted:int) -> Dictionary:
	var places = []
	var zones:Dictionary = w.get("zones", {})
	var order = []
	var start_zone = str(w.get("start", ""))
	if zones.has(zone): order.append(zone)
	if start_zone and start_zone != zone and zones.has(start_zone): order.append(start_zone)
	var rest = []
	for zid in zones:
		if zid not in order: rest.append(str(zid))
	rest.sort()
	order.append_array(rest)
	for zid in order.slice(0, INDEX_PLACES_LIMIT):
		var z = zones[zid]
		var zc = zone_counts.get(zid, [0, 0, 0])
		var entry = {"id":zid, "name":str(z.get("name", zid)), "style":str(z.get("style", ""))}
		if zc[0] > 0: entry.actors = zc[0]
		if zc[1] > 0: entry.props = zc[1]
		if zc[2] > 0: entry.enemies = zc[2]
		places.append(entry)
	var idx = {"counts":counts, "places":places, "omitted_records":omitted_total}
	if not kinds.is_empty(): idx.kinds = kinds
	if order.size() > places.size(): idx.places_omitted = order.size() - places.size()
	if other_ids_omitted > 0: idx.other_ids_omitted = other_ids_omitted
	return idx

static func _brief_nearby(table:String, id:String, rec:Dictionary, big:bool, lookup:bool) -> Dictionary:
	var pub = Production.public_record(rec)
	if not big or not pub.get("mesh") is Dictionary: return pub
	var mesh:Dictionary = pub.mesh
	if JSON.stringify(mesh, "", true, true).length() <= 1500: return pub
	var outline = {"profile":mesh.get("profile", ""), "omitted":true}
	if lookup: outline.read = table + "." + id
	if mesh.has("kind"): outline.kind = mesh.kind
	var parts = mesh.get("parts")
	if parts is Dictionary:
		var names = parts.keys()
		names.sort()
		outline.parts = names.slice(0, 32)
	elif mesh.get("design") is Dictionary and mesh.design.get("parts") is Array:
		var names = []
		for p in mesh.design.parts:
			if p is Dictionary and p.get("name") is String: names.append(p.name)
		outline.parts = names.slice(0, 32)
	return pub.merged({"mesh":outline}, true)

static func _project_settings(w:Dictionary, big:bool) -> Dictionary:
	var project = {"modules":"automatic"}
	for key in w:
		if key in TABLES or key in Store.MANAGED: continue
		if key == "memory" and big and w[key] is Dictionary:
			project.memory = {"decisions":w[key].size(), "omitted":true, "find":'{"table":"decisions"}'}
			continue
		if big:
			var size = JSON.stringify(w[key], "", true, true).length()
			if size > PROJECT_FIELD_LIMIT:
				project[key] = {"omitted":true, "chars":size, "read":"project." + str(key)}
				continue
		project[key] = w[key]
	return project

# Build the JSON project context block for Model._context.
# Small games (<= WHOLE_LIMIT) still go whole when unselected or continued;
# larger games and focused edits send focus, named/linked/nearest records and
# a compact index so request size stays flat at any world size.
static func context(text:String, w:Dictionary, scope:Dictionary, focus:Dictionary, omitted_note:String) -> String:
	var zone = str(w.get("start", ""))
	if not focus.is_empty():
		zone = focus.id if focus.table == "zones" else str(focus.record.get("zone", zone))
	var build = scope.has("game")
	var lookup = not scope.has("no_lookup")
	var want_whole = build and (focus.is_empty() or scope.get("game_reply", 0) > 0)
	var focus_copy = focus.duplicate()
	if focus_copy.has("record"): focus_copy.record = Production.public_record(focus_copy.record)

	if want_whole:
		var whole = _try_whole(w)
		if whole.fits:
			var ctx_whole = {"focus":focus_copy, "active_zone":zone, "relevant_records":whole.rows, "other_ids":[]}
			ctx_whole.project = _project_settings(w, false)
			if w.has("lore"): ctx_whole.facts = Lore.context(w, text, scope)
			return JSON.stringify(ctx_whole, "", true, true)

	var big = not _try_whole(w, false).fits if not want_whole else true
	var short = (text + "\n" + str(scope.get("game_note", ""))).to_lower()
	var linked_ids = {}
	if focus_copy.has("record"): _collect_strings(focus_copy.record, linked_ids)
	var anchor = _pos_of(focus_copy.get("record", {}))
	if anchor == null:
		var sp = w.get("spawn")
		anchor = Vector2(float(sp[0]), float(sp[1])) if (sp is Array and sp.size() >= 2) else Vector2.ZERO

	var counts = {}
	var kinds = {}
	var zone_counts = {}
	var explicit = []   # [t, key, pub, is_named]
	var local = []      # [dist2, t, key, r]
	var distant = []    # [t, key, label]
	var distant_zones = []
	var selected_table = str(focus_copy.get("table", ""))
	var selected_id = str(focus_copy.get("id", ""))

	for t in TABLES:
		var table = w.get(t, {})
		if not table is Dictionary or table.is_empty(): continue
		counts[t] = table.size()
		for raw_key in table:
			var key = str(raw_key)
			var r = table[raw_key]
			if not r is Dictionary: continue
			if t in ["actors","props","enemies"]:
				var rz = str(r.get("zone", ""))
				if rz:
					var zc = zone_counts.get_or_add(rz, [0, 0, 0])
					zc[0 if t == "actors" else (1 if t == "props" else 2)] += 1
			if t in ["props","items"]:
				var k = str(r.get("kind", ""))
				if k:
					var kt = kinds.get_or_add(t, {})
					kt[k] = int(kt.get(k, 0)) + 1
			var is_selected = selected_table == t and selected_id == key
			if is_selected: continue
			var label = str(r.get("name", ""))
			var named = _named_in(short, key, label)
			var linked = linked_ids.has(key)
			if named or linked:
				explicit.append([t, key, Production.public_record(r), named, label])
			elif str(r.get("zone", "")) == zone or (t == "zones" and key == zone):
				var p = _pos_of(r)
				var d2 = 0.0 if (t == "zones" and key == zone) else (anchor.distance_squared_to(p) if p != null else 1e18)
				local.append([d2, t, key, r, label])
			elif t == "zones":
				distant_zones.append([t, key, label])
			else:
				distant.append([t, key, label])

	if w.get("memory") is Dictionary and not w.memory.is_empty():
		counts.decisions = w.memory.size()

	local.sort_custom(func(a, b):
		if a[0] != b[0]: return a[0] < b[0]
		return a[2] < b[2] if a[1] == b[1] else a[1] < b[1])

	var details = []
	var overflow_nearby = []
	var used = 0
	for item in explicit:
		var row = [item[0], item[1], item[2]]
		var size = JSON.stringify(row, "", true, build).length()
		# Named records always go whole (matching Stage 1's rule) up to WHOLE_LIMIT.
		if item[3] and used + size <= WHOLE_LIMIT:
			details.append(row)
			used += size
		elif used + size <= RELEVANT_LIMIT:
			details.append(row)
			used += size
		else:
			overflow_nearby.append([item[0], item[1], item[4]])

	for item in local:
		var row = [item[1], item[2], _brief_nearby(item[1], item[2], item[3], big, lookup)]
		var size = JSON.stringify(row, "", true, build).length()
		if used + size <= RELEVANT_LIMIT:
			details.append(row)
			used += size
		else:
			overflow_nearby.append([item[1], item[2], item[4]])

	var remaining = overflow_nearby + distant + distant_zones
	var shown_other = remaining.slice(0, INDEX_NAMES_LIMIT)
	var other_omitted = maxi(0, remaining.size() - shown_other.size())
	var other_ids = []
	for row in shown_other:
		other_ids.append(row if build else [row[0], row[1]])

	var left_out = PackedStringArray()
	if not remaining.is_empty(): left_out.append("%d records (other_ids lists %d of them by ID)" % [remaining.size(), other_ids.size()])
	var shapes = details.filter(func(row): return row[2].get("mesh") is Dictionary and row[2].mesh.has("omitted")).size()
	if shapes: left_out.append("the full shapes of %d nearby objects" % shapes)

	var ctx = {
		"focus":focus_copy,
		"active_zone":zone,
		"relevant_records":details,
		"other_ids":other_ids
	}
	if not remaining.is_empty() or counts.has("decisions"):
		ctx.index = _build_index(w, zone, counts, kinds, zone_counts, remaining.size(), other_omitted)
	if build:
		ctx.project = _project_settings(w, big)
	else:
		ctx.merge({"title":w.get("title", ""), "theme":w.get("theme", {}), "start":w.get("start", ""),
			"spawn":w.get("spawn", []), "modules":w.get("modules", "automatic")})
		for key in ["saves","localization","spawn_elevation","builds","simulation"]:
			if not w.has(key): continue
			if big and JSON.stringify(w[key], "", true, true).length() > PROJECT_FIELD_LIMIT:
				ctx[key] = {"omitted":true, "read":"project." + key} if lookup else {"omitted":true}
				left_out.append("the project's %s settings" % key)
			else:
				ctx[key] = w[key]
	if w.has("lore"): ctx.facts = Lore.context(w, text, scope)

	var data = JSON.stringify(ctx, "", true, build)
	if not lookup:
		if not left_out.is_empty(): data += "\nThis request leaves out " + "; ".join(left_out) + ". You cannot look them up, so work from the data included here."
	elif not remaining.is_empty():
		if build and not big:
			data += "\n" + omitted_note
		elif big:
			var dec_part = "; %d project decisions stored" % int(counts.get("decisions", 0)) if counts.has("decisions") else ""
			data += "\nThis game is larger than one message (%d omitted records%s). Use find and read to inspect any record, decision, or omitted project field." % [remaining.size(), dec_part]
		elif other_omitted > 0:
			data += "\n%d additional records are not listed in other_ids; use find and read to inspect them." % other_omitted
	return data

# Bounded summary of records added or changed so far during multi-reply builds.
static func recent_changes(draft:Dictionary, operations:Array) -> String:
	var seen = {}
	var rows = []
	var used = 0
	var earlier = 0
	for i in range(operations.size() - 1, -1, -1):
		var op = operations[i]
		if not op is Dictionary or op.get("op") == "project": continue
		var table = str(op.get("table", ""))
		var id = str(op.get("id", ""))
		var key = table + "." + id
		if seen.has(key) or not draft.get(table, {}).has(id): continue
		seen[key] = true
		var record = draft[table][id]
		var row = [table, id, record.get("name", record.get("text", ""))]
		if record.has("zone"): row.append_array([record.zone, record.get("pos", [])])
		var size = JSON.stringify(row).length() + 1
		if used + size > RECENT_OPS_LIMIT and not rows.is_empty():
			earlier += 1
			continue
		rows.append(row)
		used += size
	rows.reverse()
	var text = JSON.stringify(rows)
	if earlier > 0:
		text += " (+%d earlier records; use find/read to inspect them)" % earlier
	return text

# ---- find & read execution ----

static func _resolve_zone(w:Dictionary, raw:String) -> Dictionary:
	if raw.is_empty(): return {"id":""}
	var zones:Dictionary = w.get("zones", {})
	if zones.has(raw): return {"id":raw}
	var lower = raw.to_lower()
	var hits = []
	for zid in zones:
		var z = zones[zid]
		if str(zid).to_lower() == lower or (z is Dictionary and str(z.get("name", "")).to_lower() == lower):
			hits.append(str(zid))
	if hits.size() == 1: return {"id":hits[0]}
	if hits.size() > 1: return {"error":"Zone %s matches several places (%s). Use the zone ID." % [JSON.stringify(raw), ", ".join(hits)]}
	return {"error":"Unknown zone %s. Use find with table \"zones\" to list places." % JSON.stringify(raw)}

static func _parse_finds(raw_find) -> Dictionary:
	if raw_find == null: return {"specs":[], "errors":[]}
	var items = []
	if raw_find is String or raw_find is Dictionary: items = [raw_find]
	elif raw_find is Array: items = raw_find
	else: return {"specs":[], "errors":['find must be a string, an object {query, table, kind, zone, offset}, or an array of them.']}
	var specs = []
	var errors = []
	for entry in items:
		if entry is String:
			specs.append({"query":entry.strip_edges(), "table":"", "kind":"", "zone":"", "offset":0, "limit":FIND_PAGE_LIMIT})
			continue
		if not entry is Dictionary:
			errors.append("Each find entry must be a string or JSON object.")
			continue
		var unknown = entry.keys().filter(func(k): return str(k) not in FIND_FIELDS)
		if not unknown.is_empty():
			errors.append("Unknown find fields %s. Use %s." % [JSON.stringify(unknown), ", ".join(FIND_FIELDS)])
			continue
		var query = str(entry.get("query", "")).strip_edges() if entry.get("query", "") is String else ""
		var raw_table = str(entry.get("table", "")).strip_edges().to_lower() if entry.get("table", "") is String else ""
		var raw_kind = str(entry.get("kind", "")).strip_edges().to_lower() if entry.get("kind", "") is String else ""
		var raw_zone = str(entry.get("zone", "")).strip_edges() if entry.get("zone", "") is String else ""
		var table = ""
		if not raw_table.is_empty():
			if not TABLE_ALIASES.has(raw_table):
				errors.append("Unknown find table %s. Choose one of %s or decisions." % [JSON.stringify(raw_table), ", ".join(TABLES)])
				continue
			table = TABLE_ALIASES[raw_table]
		var raw_offset = entry.get("offset", 0)
		if not (raw_offset is int or raw_offset is float) or int(raw_offset) < 0:
			errors.append("find offset must be a non-negative whole number.")
			continue
		var raw_limit = entry.get("limit", FIND_PAGE_LIMIT)
		if not (raw_limit is int or raw_limit is float) or int(raw_limit) < 1:
			errors.append("find limit must be a positive whole number.")
			continue
		specs.append({"query":query, "table":table, "kind":raw_kind, "zone":raw_zone,
			"offset":int(raw_offset), "limit":clampi(int(raw_limit), 1, FIND_PAGE_LIMIT)})
	return {"specs":specs, "errors":errors}

static func _parse_reads(raw_read) -> Dictionary:
	if raw_read == null: return {"specs":[], "errors":[]}
	var items = []
	if raw_read is String or raw_read is Dictionary: items = [raw_read]
	elif raw_read is Array: items = raw_read
	else: return {"specs":[], "errors":['read must be a ref string like "actors.id", an object {ref, offset}, or an array of them.']}
	var specs = []
	var errors = []
	for entry in items:
		if entry is String:
			var r = entry.strip_edges()
			if r.is_empty(): errors.append("Empty ref in read.")
			else: specs.append({"ref":r, "offset":0})
			continue
		if not entry is Dictionary:
			errors.append("Each read entry must be a ref string or {ref, offset} object.")
			continue
		var unknown = entry.keys().filter(func(k): return str(k) not in READ_FIELDS)
		if not unknown.is_empty():
			errors.append("Unknown read fields %s. Use ref and optional offset." % JSON.stringify(unknown))
			continue
		var ref = str(entry.get("ref", "")).strip_edges() if entry.get("ref") is String else ""
		if ref.is_empty():
			errors.append("Each read object needs a non-empty ref string.")
			continue
		var raw_offset = entry.get("offset", 0)
		if not (raw_offset is int or raw_offset is float) or int(raw_offset) < 0:
			errors.append("read offset for %s must be a non-negative whole number." % ref)
			continue
		specs.append({"ref":ref, "offset":int(raw_offset)})
	return {"specs":specs, "errors":errors}

static func _tokens(query:String) -> PackedStringArray:
	return query.to_lower().replace("_", " ").replace(".", " ").replace("-", " ").split(" ", false)

static func _score_text(tokens:PackedStringArray, needle:String, ref:String, id:String, title:String, body:String) -> int:
	if tokens.is_empty(): return 1
	var lid = id.to_lower()
	var ltitle = title.to_lower()
	var score = 0
	for tok in tokens:
		if tok == lid or tok == ltitle: score += 50
		elif tok in lid or tok in ltitle: score += 20
		elif tok in ref: score += 8
		elif tok in body: score += 4
		else: return -1
	if needle == ref: score += 2000
	elif needle == lid or needle == ltitle: score += 500
	elif ltitle.begins_with(needle) or lid.begins_with(needle): score += 100
	return score

static func _clean_find_spec(spec:Dictionary) -> Dictionary:
	var out = {}
	for k in ["query","table","kind","zone"]:
		if spec.get(k, "") != "": out[k] = spec[k]
	if int(spec.get("offset", 0)) > 0: out.offset = int(spec.offset)
	if int(spec.get("limit", FIND_PAGE_LIMIT)) != FIND_PAGE_LIMIT: out.limit = int(spec.limit)
	return out

static func _decision_in_zone(w:Dictionary, watch:Dictionary, zone_id:String) -> bool:
	if watch.has("zones." + zone_id): return true
	for target in watch:
		var t = str(target).get_slice(".", 0)
		var tid = str(target).get_slice(".", 1)
		var rec = w.get(t, {}).get(tid)
		if rec is Dictionary and str(rec.get("zone", "")) == zone_id: return true
	return false

# The stretch of these texts that shows the most query words, or the start.
static func _snippet(texts:Array, tokens:PackedStringArray, limit:int) -> String:
	var best = ""
	var best_hits = -1
	for raw in texts:
		if not raw is String or raw.is_empty(): continue
		var flat = raw.replace("\n", " ")
		var lower = flat.to_lower()
		var starts = [0]
		for tok in tokens:
			var at = lower.find(tok)
			if at >= 0: starts.append(clampi(at - limit / 3, 0, maxi(0, flat.length() - limit)))
		for start in starts:
			var part = lower.substr(start, limit)
			var hits = Array(tokens).filter(func(tok): return tok in part).size()
			if hits > best_hits:
				best_hits = hits
				best = ("…" if start > 0 else "") + flat.substr(start, limit)
	return best

static func _record_summary(table:String, id:String, rec:Dictionary, tokens:PackedStringArray) -> Dictionary:
	var row = {"ref":table + "." + id}
	if rec.get("name") is String and not rec.name.is_empty(): row.name = rec.name
	if rec.get("zone") is String and not rec.zone.is_empty(): row.zone = rec.zone
	if rec.get("pos") is Array and rec.pos.size() >= 2: row.pos = rec.pos
	for f in ["kind","role","style","speaker"]:
		if rec.get(f) is String and not rec[f].is_empty(): row[f] = rec[f]
	var texts = [rec.get("text"), rec.get("description")]
	if table == "scripts": texts.push_front(rec.get("source"))
	var snippet = _snippet(texts, tokens, 140)
	if snippet: row.snippet = snippet
	return row

static func _run_find(w:Dictionary, spec:Dictionary, char_budget:int) -> Dictionary:
	var clean = _clean_find_spec(spec)
	var zres = _resolve_zone(w, spec.zone)
	if zres.has("error"):
		return {"query":clean, "total":0, "offset":spec.offset, "shown":0, "remaining":0, "matches":[], "error":zres.error}
	var zone_id:String = zres.id
	if zone_id and spec.table in ["quests","items","factions","goals","scripts"]:
		return {"query":clean, "total":0, "offset":spec.offset, "shown":0, "remaining":0, "matches":[],
			"error":"Records in %s do not belong to a zone; omit zone to search them." % spec.table}
	var tables = [spec.table] if not spec.table.is_empty() else (TABLES + ["decisions"])
	var tokens = _tokens(spec.query)
	var needle = spec.query.to_lower()
	var scored = [] # [score, ref, summary]
	var hashes = {}

	for t in tables:
		if t == "decisions":
			var notes = w.get("memory", {})
			if not notes is Dictionary: continue
			var ids = notes.keys()
			ids.sort()
			for raw_id in ids:
				var id = str(raw_id)
				var note = notes[raw_id]
				if not note is Dictionary: continue
				var watch:Dictionary = note.get("watch", {}) if note.get("watch") is Dictionary else {}
				if zone_id and not _decision_in_zone(w, watch, zone_id): continue
				var st = Decisions._status(w, watch, hashes)
				if spec.kind and st.kind != spec.kind: continue
				var text = str(note.get("text", ""))
				var ref = "decisions." + id
				var body = (text + " " + " ".join(st.keys) + " " + st.kind).to_lower()
				var sc = _score_text(tokens, needle, ref, id, id, body)
				if sc < 0: continue
				var row = {"ref":ref, "status":st.kind, "watches":st.keys.slice(0, 6), "snippet":_snippet([text], tokens, 160)}
				if text.length() > 160: row.total_chars = text.length()
				scored.append([sc, ref, row])
			continue

		var tbl = w.get(t, {})
		if not tbl is Dictionary: continue
		var ids = tbl.keys()
		ids.sort()
		for raw_id in ids:
			var id = str(raw_id)
			var rec = tbl[raw_id]
			if not rec is Dictionary: continue
			if zone_id:
				if t == "zones":
					if id != zone_id: continue
				elif t in ["actors","props","enemies"]:
					if str(rec.get("zone", "")) != zone_id: continue
				elif t == "dialogue":
					var sp = str(rec.get("speaker", ""))
					var owner = w.get("actors", {}).get(sp, w.get("props", {}).get(sp, {}))
					if not (owner is Dictionary and str(owner.get("zone", "")) == zone_id): continue
				else:
					continue
			if spec.kind:
				var match_kind = false
				for kf in ["kind","style","role"]:
					var kv = str(rec.get(kf, "")).to_lower()
					if not kv.is_empty() and (kv == spec.kind or (kf == "role" and spec.kind in kv)):
						match_kind = true
						break
				if not match_kind: continue
			var ref = t + "." + id
			var title = str(rec.get("name", id))
			var sc = 1
			if not tokens.is_empty():
				var body = JSON.stringify(Production.public_record(rec), "", false).to_lower()
				sc = _score_text(tokens, needle, ref, id, title, body)
				if sc < 0: continue
			scored.append([sc, ref, _record_summary(t, id, rec, tokens)])

	scored.sort_custom(func(a, b): return a[0] > b[0] if a[0] != b[0] else a[1] < b[1])
	var total = scored.size()
	var shown = []
	var used = 128
	var budget = maxi(1024, char_budget)
	for i in range(spec.offset, mini(total, spec.offset + spec.limit)):
		var row = scored[i][2]
		var sz = JSON.stringify(row).length() + 1
		if used + sz > budget and not shown.is_empty(): break
		shown.append(row)
		used += sz
	var remaining = maxi(0, total - spec.offset - shown.size())
	var out = {"query":clean, "total":total, "offset":spec.offset, "shown":shown.size(), "remaining":remaining, "matches":shown}
	if remaining > 0: out.next_offset = spec.offset + shown.size()
	return out

static func _read_one(w:Dictionary, ref:String, offset:int, max_chars:int, fetch:Callable) -> Dictionary:
	var target = ref.strip_edges()
	var table = ""
	var id = ""
	if "." in target:
		var dot = target.find(".")
		table = target.substr(0, dot).to_lower()
		id = target.substr(dot + 1)
	else:
		var hits = []
		for t in TABLES:
			if w.get(t, {}).has(target): hits.append(t)
		if w.get("memory", {}).has(target): hits.append("decisions")
		if hits.size() == 1:
			table = hits[0]
			id = target
		elif hits.size() > 1:
			return {"ref":target, "error":"Ref %s is ambiguous (%s). Prefix with table name." % [target, ", ".join(hits.map(func(t): return t + "." + target))]}
		else:
			return {"ref":target, "error":"Unknown ref %s. Use table.id (e.g. actors.id, props.id, decisions.id)." % target}

	var canonical_ref = ""
	var payload = null
	var notice = ""
	if table in ["decisions","memory"]:
		canonical_ref = "decisions." + id
		var notes = w.get("memory", {})
		if not notes is Dictionary or not notes.has(id) or not notes[id] is Dictionary:
			return {"ref":canonical_ref, "error":"No project decision named %s." % id}
		var note:Dictionary = notes[id]
		var watch:Dictionary = note.get("watch", {}) if note.get("watch") is Dictionary else {}
		var st = Decisions._status(w, watch, {})
		payload = {"decision":id, "text":str(note.get("text", "")), "status":st.kind, "watches":st.keys}
		if not st.changed.is_empty(): payload.changed = st.changed
		if not st.missing.is_empty(): payload.missing = st.missing
	elif table == "project":
		canonical_ref = "project." + id
		if id in TABLES or id in Store.MANAGED:
			return {"ref":canonical_ref, "error":"Use find/read on %s records directly instead of project.%s." % [id, id]}
		if id == "memory":
			return {"ref":canonical_ref, "error":'Use find with {"table":"decisions"} and read "decisions.<id>" for project decisions.'}
		if not w.has(id):
			return {"ref":canonical_ref, "error":"Project has no setting %s." % id}
		payload = w[id]
	else:
		if TABLE_ALIASES.has(table): table = TABLE_ALIASES[table]
		if table not in TABLES:
			return {"ref":target, "error":"Unknown table %s. Use one of %s, decisions, or project." % [table, ", ".join(TABLES)]}
		canonical_ref = table + "." + id
		var tbl = w.get(table, {})
		var record = tbl.get(id) if tbl is Dictionary else null
		if fetch.is_valid():
			var full:Dictionary = fetch.call(table, id)
			if full.has("record"): record = full.record
			else: notice = "Grove could not load the full record. %s This is an outline without %s, and its mesh may be a stand-in." % [full.get("error", ""), OUTLINE_FIELDS]
		if not record is Dictionary:
			return {"ref":canonical_ref, "error":"No record %s." % canonical_ref}
		payload = Production.public_record(record)

	var serialized = JSON.stringify(payload, "", true, true)
	var chunk_cap = maxi(1024, max_chars - 240)
	if offset > 0 or serialized.length() > chunk_cap:
		var start = clampi(offset, 0, serialized.length())
		var chunk = serialized.substr(start, chunk_cap)
		var rem = serialized.length() - (start + chunk.length())
		var out = {"ref":canonical_ref, "offset":start, "length":chunk.length(), "total_chars":serialized.length(), "remaining_chars":rem, "chunk":chunk}
		if rem > 0: out.next_offset = start + chunk.length()
		if notice: out.notice = notice
		return out
	if notice: return {"ref":canonical_ref, "outline":payload, "notice":notice}
	return {"ref":canonical_ref, "record":payload}

static func _same_read(a:Dictionary, b:Dictionary) -> bool:
	return str(a.get("ref", "")) == str(b.get("ref", "")) and int(a.get("offset", 0)) == int(b.get("offset", 0))

static func _find_key(spec:Dictionary) -> String:
	return JSON.stringify(_clean_find_spec(spec), "", true, true)

static func _record_dropped(list:Array, item) -> void:
	if item not in list: list.append(item)

# Apply one model turn's find/read requests into state, retain earlier reads/finds
# up to LOOKUP_LIMIT (dropping oldest with notice), refresh every retained read
# from current w, and return {"prompt":String, "repeated":bool}.
static func apply_turn(state:Dictionary, w:Dictionary, raw_find, raw_read, had_edits:bool, fetch:=Callable()) -> Dictionary:
	var parsed_f = _parse_finds(raw_find)
	var parsed_r = _parse_reads(raw_read)
	var turn_errors = parsed_f.errors + parsed_r.errors

	var sig = JSON.stringify({"find":raw_find, "read":raw_read}, "", true, true)
	var all_already_present = true
	if parsed_r.specs.is_empty() and parsed_f.specs.is_empty():
		all_already_present = false
	for rspec in parsed_r.specs:
		if not state.reads.any(func(e): return _same_read(e, rspec)):
			all_already_present = false
			break
	if all_already_present:
		for fspec in parsed_f.specs:
			var fk = _find_key(fspec)
			if not state.finds.any(func(e): return e.key == fk):
				all_already_present = false
				break

	var repeated = false
	if not had_edits and sig == state.last_sig and all_already_present and turn_errors.is_empty():
		state.repeat_count = int(state.repeat_count) + 1
		repeated = true
	else:
		state.repeat_count = 0
		state.last_sig = sig

	# Record new reads at newest position (preserving order within this turn).
	var new_read_keys = {}
	for rspec in parsed_r.specs:
		var rk = str(rspec.ref) + "#" + str(rspec.offset)
		new_read_keys[rk] = true
		state.reads = state.reads.filter(func(e): return not _same_read(e, rspec))
		state.reads.append(rspec)
		state.dropped_reads.erase(rspec.ref)

	# Run new finds against current w and place at newest position.
	var find_budget = LOOKUP_LIMIT / maxi(1, parsed_f.specs.size() + int(not parsed_r.specs.is_empty()))
	for fspec in parsed_f.specs:
		var fk = _find_key(fspec)
		var res = _run_find(w, fspec, find_budget)
		if fetch.is_valid() and fspec.table in ["", "props"]:
			res.notice = "This search covered outlines of the objects, without %s." % OUTLINE_FIELDS
		state.finds = state.finds.filter(func(e): return e.key != fk)
		state.finds.append({"key":fk, "query":res.query, "result":res})
		state.dropped_finds.erase(res.query)

	return {"prompt":render(state, w, turn_errors, repeated, new_read_keys, fetch), "repeated":repeated}

# Render current retained reads (fresh from w!) and finds within LOOKUP_LIMIT,
# evicting oldest entries with explicit notice if the combined size exceeds budget.
static func render(state:Dictionary, w:Dictionary, turn_errors:Array=[], repeated:bool=false, new_read_keys:Dictionary={}, fetch:=Callable()) -> String:
	var has_content = not state.reads.is_empty() or not state.finds.is_empty() or not turn_errors.is_empty() or not state.dropped_reads.is_empty() or not state.dropped_finds.is_empty()
	if not has_content:
		state.last_rendered = ""
		return ""

	var overhead = 512
	if not turn_errors.is_empty(): overhead += JSON.stringify(turn_errors).length() + 32
	var budget = maxi(2048, LOOKUP_LIMIT - overhead)
	var used = 0

	# Pack newest turn's reads first (in requested order), then older retained reads newest-first.
	var turn_reads = []
	var older_reads = []
	for spec in state.reads:
		var rk = str(spec.ref) + "#" + str(spec.offset)
		if new_read_keys.has(rk): turn_reads.append(spec)
		else: older_reads.append(spec)

	var kept_reads = []       # ordered oldest -> newest at the end
	var rendered_reads = []
	var remaining_refs = []

	for spec in turn_reads:
		var room = budget - used
		if room < 1200 and not rendered_reads.is_empty():
			remaining_refs.append(spec.ref if int(spec.offset) == 0 else spec)
			continue
		var entry = _read_one(w, spec.ref, int(spec.offset), room, fetch)
		var sz = JSON.stringify(entry, "", true, true).length() + 1
		if used + sz > budget and not rendered_reads.is_empty():
			remaining_refs.append(spec.ref if int(spec.offset) == 0 else spec)
			continue
		used += sz
		if not entry.has("error"): kept_reads.append(spec)
		rendered_reads.append(entry)

	# Keep newest finds while room allows.
	var kept_finds = []
	var rendered_finds = []
	for i in range(state.finds.size() - 1, -1, -1):
		var item = state.finds[i]
		var sz = JSON.stringify(item.result, "", true, true).length() + 1
		if used + sz <= budget or (rendered_finds.is_empty() and rendered_reads.is_empty()):
			used += sz
			kept_finds.push_front(item)
			rendered_finds.push_front(item.result)
		else:
			_record_dropped(state.dropped_finds, item.query)

	# Fill remaining budget with older retained reads (newest first), dropping oldest with notice.
	var kept_older_specs = []
	var kept_older_rendered = []
	for i in range(older_reads.size() - 1, -1, -1):
		var spec = older_reads[i]
		var room = budget - used
		if room < 1200:
			_record_dropped(state.dropped_reads, spec.ref)
			continue
		var entry = _read_one(w, spec.ref, int(spec.offset), room, fetch)
		var sz = JSON.stringify(entry, "", true, true).length() + 1
		if used + sz <= budget:
			used += sz
			if not entry.has("error"): kept_older_specs.push_front(spec)
			kept_older_rendered.push_front(entry)
		else:
			_record_dropped(state.dropped_reads, spec.ref)

	state.reads = kept_older_specs + kept_reads
	state.finds = kept_finds
	var final_reads = kept_older_rendered + rendered_reads

	var out = {}
	if not rendered_finds.is_empty(): out.find = rendered_finds
	if not final_reads.is_empty(): out.read = final_reads
	if not remaining_refs.is_empty(): out.remaining_refs = remaining_refs
	if not state.dropped_reads.is_empty(): out.dropped_reads = state.dropped_reads
	if not state.dropped_finds.is_empty(): out.dropped_finds = state.dropped_finds
	if not turn_errors.is_empty(): out.errors = turn_errors

	var lines = PackedStringArray(["Lookup results (retained for this request; read entries show latest state, find snapshots reflect when they ran):"])
	if repeated:
		lines.append("You already have this exact lookup result below and nothing changed since. Make edits, ask for a different ref or offset, or finish.")
	if not remaining_refs.is_empty():
		lines.append("%d requested read refs did not fit in this message (listed in remaining_refs); ask for them with read next turn." % remaining_refs.size())
	if not state.dropped_reads.is_empty() or not state.dropped_finds.is_empty():
		lines.append("Dropped oldest earlier lookups to stay within the budget (listed in dropped_reads/dropped_finds); ask for any again if still needed.")
	lines.append(JSON.stringify(out, "", true, true))
	state.last_rendered = "\n".join(lines)
	return state.last_rendered
