@tool
extends RefCounted
## All queries are read-only, including a review of an uncommitted draft.
const Impact=preload("res://addons/grove/impact.gd")
const Audit=preload("res://addons/grove/continuity_audit.gd")
const Decisions=preload("res://addons/grove/memory_english.gd")
const HELP="Try Trace impact of props.ledger up to 5 steps. Or Review continuity."

static func query(text:String,w:Dictionary,focus:Dictionary={},before:Dictionary={})->Dictionary:
	var s=text.strip_edges().trim_suffix(".").strip_edges()
	if s.to_lower().begins_with("rehearse "):
		return preload("res://addons/grove/rehearsal.gd").run(text,w)
	if "\n" in s or "\r" in s:return {}
	var lower=s.to_lower()
	if lower.begins_with("please "):s=s.substr(7).strip_edges()
	var prefix=RegEx.create_from_string(r"(?i)^(?:review (?:pending impact|continuity|project memory)|check continuity|recall project memory|trace (?:the )?impact|what depends on)\b")
	if not prefix.search(s):return {}
	if s.length()>512:return {"error":HELP}
	var limit=100
	var depth=5
	var cap=RegEx.create_from_string(r"(?i) (?:with|showing) ([0-9]+) results?$").search(s)
	if cap:
		limit=cap.get_string(1).to_int()
		if limit<1 or limit>4096:return {"error":"Choose 1 to 4,096 results."}
		s=s.left(cap.get_start())
	var memo=RegEx.create_from_string(r"(?i)^(recall|review) project memory(?: (?:about|for) (.+))?$").search(s)
	if memo:
		var term=memo.get_string(2).strip_edges().trim_prefix('"').trim_suffix('"')
		if term.to_lower()=="it":
			if not focus.has_all(["table","id"]):return {"error":"Select the record first."}
			term=focus.table+"."+focus.id
		return Decisions.recall(w,term,limit)
	if s.to_lower() in ["review continuity","check continuity"]:
		var report=Audit.review(w,limit)
		if "error" in report:return report
		var notes=Decisions.recall(w,"",limit,true)
		if notes.total:
			report.rows=(notes.rows+report.rows).slice(0,limit)
			report.total+=notes.total
			report.truncated=report.truncated or report.total>limit
			report.summary+=" · %d design decisions need review."%notes.total
		report.title="Continuity review"
		report.kind="audit"
		return report
	var bounds=RegEx.create_from_string(r"(?i) (?:up to|for) ([0-9]+) (?:steps?|links?|levels?)$").search(s)
	if bounds:
		depth=bounds.get_string(1).to_int()
		s=s.left(bounds.get_start())
	if s.to_lower()=="review pending impact":
		if not before:return {"error":"Preview an edit before reviewing its impact."}
		var report=Impact.changes(before,w,depth,limit)
		if "error" in report:return report
		report.title="Pending impact"
		report.kind="pending"
		report.summary="%d changed · %d linked records within %d steps."%[report.changed.size(),report.total,depth]
		if report.changed:report.summary+=" Changed "+", ".join(report.changed.slice(0,4))+("…" if report.changed.size()>4 else ".")
		return report
	var m=RegEx.create_from_string(r"(?i)^(?:trace (?:the )?impact (?:of|from)|what depends on) (.+?)\??$").search(s)
	if not m:return {"error":HELP}
	var key=m.get_string(1).strip_edges().trim_prefix('"').trim_suffix('"')
	if key.to_lower() in ["it","this","the selection"]:
		if not focus.has_all(["table","id"]):return {"error":"Select a record or name a stable ID."}
		key=focus.table+"."+focus.id
	var result=Impact.trace(w,key,depth,limit)
	if "error" in result:return result
	result.title="Impact of "+result.key
	result.kind="impact"
	result.summary="%d linked records within %d steps. Each path is a reason to review."%[result.total,depth]
	return result
