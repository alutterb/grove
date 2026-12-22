@tool
extends RefCounted
## Authored facts. A source is a particular field at a particular revision.
## A use is a template binding to another text field, never executable code.
const END_DAY=999999
const TABLES=["actors","zones","props","dialogue","items","enemies","goals","quests","factions"]
const TEXT_FIELDS={"actors":["role"],"zones":["description"],"props":["text"],"dialogue":["text"],"items":["description"],"quests":["description"]}
const KEYS=["subject","field","value","source","stamp","branch","from_day","to_day","exception","uses"]
const CAP=100

static func valid_path(path:Variant,kind:String)->bool:
	if not path is String: return false
	var parts=path.split(".")
	if parts.size()!=(2 if kind=="subject" else 3) or parts[0] not in TABLES: return false
	if kind=="subject": return true
	if kind=="source" and parts[2]=="name": return parts[0]!="dialogue"
	return parts[2] in TEXT_FIELDS.get(parts[0],[])

static func read(w:Dictionary,path:String)->String:
	var parts=path.split(".")
	if parts.size()!=3: return ""
	var table=w.get(parts[0])
	if not table is Dictionary or not table.get(parts[1]) is Dictionary: return ""
	var result=table[parts[1]].get(parts[2])
	return result if result is String else ""

static func stamp(path:String,value:String)->String:
	return (path+"\n"+value).sha256_text()

static func validate(lore:Variant)->String:
	if not lore is Dictionary or not lore.get("facts") is Dictionary: return "Missing facts table."
	for f in lore.facts.values():
		if not f is Dictionary or not f.has_all(KEYS): return "Incomplete fact."
		if not valid_path(f.subject,"subject") or not valid_path(f.source,"source"): return "Unrecognized fact path."
		for key in ["field","value","stamp","branch","exception"]:
			if not f[key] is String: return "Unrecognized fact text."
		for n in [f.from_day,f.to_day]:
			if not (n is int or n is float) or not is_finite(n): return "Nonnumeric day."
		if not f.get("aliases",[]) is Array or not f.get("aliases",[]).all(func(v):return v is String): return "Unrecognized aliases."
		if not f.uses is Array: return "Unrecognized dependents."
		for use in f.uses:
			if not use is Dictionary or not valid_path(use.get("target"),"target"): return "Unrecognized dependent."
			for key in ["template","exception","stamp"]:
				if not use.get(key) is String: return "Unrecognized dependent text."
	return ""

static func edges(lore:Dictionary)->Array:
	var result=[]
	for id in lore.facts:
		var f=lore.facts[id]
		var base="lore.facts."+str(id)+"."
		for field in ["subject","source"]:
			var parts=f[field].split(".")
			result.append({"table":parts[0],"id":parts[1],"path":base+field})
		for i in f.uses.size():
			var parts=f.uses[i].target.split(".")
			result.append({"table":parts[0],"id":parts[1],"path":base+"uses[%d].target"%i})
	return result

static func _norm(s:String)->String:
	return " ".join(s.to_lower().strip_edges().split(" ",false))

static func _scope(f:Dictionary)->String:
	return "%s · %s · %s"%[f.subject,_norm(f.field),f.branch]

static func _in_branch(f:Dictionary,branch:String)->bool:
	return branch.is_empty() or f.branch=="shared" or f.branch==branch

static func _overlap(a:Dictionary,b:Dictionary)->bool:
	return (a.branch==b.branch or a.branch=="shared" or b.branch=="shared") and a.from_day<=b.to_day and b.from_day<=a.to_day

static func clashes(a:Dictionary,b:Dictionary)->bool:
	return a.subject==b.subject and _norm(a.field)==_norm(b.field) and not a.exception and not b.exception and _overlap(a,b) and _norm(a.value)!=_norm(b.value)

static func _sweep(facts:Dictionary,ids:Array,out:PackedStringArray):
	# Keep the longest-lived intervals for two distinct values. This is
	# enough to find a contradicting witness without comparing every pair.
	ids.sort_custom(func(a,b):
		return facts[a].from_day<facts[b].from_day if facts[a].from_day!=facts[b].from_day else str(a)<str(b))
	var windows={}
	for id in ids:
		if out.size()>=CAP: return
		var f=facts[id]
		var witness=""
		for branch in (["*"] if f.branch=="shared" else [f.branch,"shared"]):
			for other in windows.get(branch,[]):
				if clashes(f,facts[other]):
					witness=other
					break
			if witness: break
		if witness:
			var o=facts[witness]
			out.append("Contradiction · %s (%s, %s) and %s (%s, %s) disagree on %s / %s during days %d–%d. Sources %s and %s."%
				[id,f.branch,f.value,witness,o.branch,o.value,f.subject,f.field,maxi(f.from_day,o.from_day),mini(f.to_day,o.to_day),f.source,o.source])
		for branch in ["*",f.branch]:
			var active=windows.get_or_add(branch,[])
			var same=-1
			for k in active.size():
				if _norm(facts[active[k]].value)==_norm(f.value): same=k
			if same>=0 and facts[active[same]].to_day>=f.to_day: continue
			if same>=0: active.remove_at(same)
			if active.is_empty() or facts[active[0]].to_day<f.to_day: active.push_front(id)
			elif active.size()==1 or facts[active[1]].to_day<f.to_day: active.insert(1,id)
			if active.size()>2: active.pop_back()

static func warnings(w:Dictionary)->PackedStringArray:
	var facts=w.get("lore",{}).get("facts",{})
	var out=PackedStringArray()
	var groups={}
	for id in facts:
		if out.size()>=CAP: break
		var f=facts[id]
		if not f.exception: groups.get_or_add(f.subject+"\n"+_norm(f.field),[]).append(id)
		var src=read(w,f.source)
		if src.is_empty() or f.stamp!=stamp(f.source,src):
			out.append("Stale source · %s [%s] cites %s. Review the source before confirming it."%[id,f.branch,f.source])
		for use in f.uses:
			if use.exception: continue
			var text=read(w,use.target)
			var expected=use.template.replace("{value}",f.value)
			if text!=expected:
				var message="Manual edit" if stamp(use.target,text)!=use.get("stamp","") else "Stale dependent"
				out.append("%s · %s [%s] expects %s to say “%s”."%[message,id,f.branch,use.target,expected])
	for ids in groups.values():
		if out.size()>=CAP: break
		if ids.size()>1: _sweep(facts,ids,out)
	if out.size()>=CAP:
		out.resize(CAP)
		out.append("Showing up to 100 lore issues. Check again after repairs.")
	return out

static func _paths(f:Dictionary)->Array:
	var paths=[]
	for use in f.get("uses",[]):
		paths.append(use.target+(" (protected)" if use.exception else ""))
	return paths

static func impact(before:Dictionary,after:Dictionary)->PackedStringArray:
	var a=before.get("lore",{}).get("facts",{})
	var b=after.get("lore",{}).get("facts",{})
	var all_ids=a.duplicate()
	all_ids.merge(b)
	var result=PackedStringArray()
	for id in all_ids:
		var left=a.get(id,{})
		var right=b.get(id,{})
		var f=right if right else left
		var changes=[]
		if not left or not right or left!=right: changes.append("added" if not left else ("removed" if not right else "edited"))
		if read(before,f.source)!=read(after,f.source): changes.append("source changed")
		for use in f.uses:
			if read(before,use.target)!=read(after,use.target): changes.append(use.target+" changed")
		if not changes: continue
		var affected=_paths(left)
		for path in _paths(right):
			if path not in affected: affected.append(path)
		var scope=f.branch
		if left and right and left.branch!=right.branch: scope=left.branch+" → "+right.branch
		result.append("%s [%s] · %s · %s · %s → %s"%[id,scope,", ".join(changes),f.subject,f.source,", ".join(affected) if affected else "no dependent text"])
		if result.size()>=CAP:
			result.append("Showing the first 100 affected facts.")
			break
	return result

# The semantic index is authoring data, deliberately absent in game packs.
# Sorted lines permit binary lookup without allocating 60k nested dictionaries.
const SEMANTIC_FILE="res://tools/semantic/index.txt"
static var _neighbors:=PackedStringArray()
static var _loaded:=false

static func semantic_size()->int:
	if not _loaded:
		if FileAccess.file_exists(SEMANTIC_FILE):
			_neighbors=FileAccess.get_file_as_string(SEMANTIC_FILE).split("\n",false)
		_loaded=true
	return _neighbors.size()

static func _neighbor_row(term:String)->String:
	if term.length()<3 or term.length()>26 or semantic_size()==0: return ""
	var key=term+"\t"
	var pos=_neighbors.bsearch(key)
	if pos<_neighbors.size() and _neighbors[pos].begins_with(key):
		return _neighbors[pos].substr(key.length())
	return ""

# Inflections are considered only when the surface form is not indexed.
static func _meaning(term:String)->String:
	var row=_neighbor_row(term)
	if row or term.length()<4: return row
	for pair in [["ies","y"],["s",""],["ed",""],["ing",""],["ed","e"],["ing","e"],["es",""]]:
		if term.ends_with(pair[0]):
			var base=term.trim_suffix(pair[0])+pair[1]
			row=_neighbor_row(base)
			if row: return "99"+base+" "+row
	return ""

# Exact tokens, authored aliases and the original small concept set work
# independently of the broader sparse vector index.
const CONCEPTS=[
	"home hometown residence dwelling abode birthplace origin",
	"guard sentry sentinel watchman guardian warden patrol",
	"repair fix mend restore rebuild maintenance mechanic",
	"town village settlement hamlet city district",
	"harbor harbour dock port wharf marina pier",
	"leader chief head director mayor captain boss",
	"medicine cure remedy antidote treatment healing",
	"key unlock entry access permit pass clearance",
	"ally friend supporter partner alliance",
	"rival foe enemy opponent adversary",
	"storm weather rain tempest thunder",
	"light beacon lantern lamp signal",
	"shop vendor merchant trader market",
	"power electricity energy generator battery",
	"car vehicle automobile transport transit",
	"color colour hue tint shade"
]
var _facts={}
var _postings={}
var _content={}
var _world={}
var _concepts={}
var _tokenizer=RegEx.create_from_string("[\\p{L}\\p{N}]+")
var _names={}
var _ids={}

func _tokens(value:String)->Dictionary:
	var unique={}
	for token in _tokenizer.search_all(value.to_lower()):
		var term=token.get_string()
		if term not in ["a","an","and","in","of","is","to","the","what","where","who","which","does","how","from","for","did","at","on","was","are","do","with","s"]:
			unique[term]=true
	return unique

func rebuild(w:Dictionary):
	_world=w
	_facts=w.get("lore",{}).get("facts",{})
	_postings.clear()
	_content.clear()
	_names.clear()
	_ids.clear()
	for i in CONCEPTS.size():
		for word in CONCEPTS[i].split(" "): _concepts[word]="@"+str(i)
	for id in _facts:
		var k=str(id).to_lower()
		_ids[k]=id if _ids.get(k,id)==id else ""
		var f=_facts[id]
		var subject=f.subject.split(".")
		var label=w.get(subject[0],{}).get(subject[1],{}).get("name",subject[1].capitalize())
		_names[id]=label
		# Only authored fields and values are projected into semantic space.
		# Names, paths, IDs and aliases retain their literal interpretation.
		var terms=_tokens(f.field+" "+f.value)
		for term in terms: _content.get_or_add(term,[]).append(id)
		terms.merge(_tokens(" ".join([str(id),f.subject,label,f.source," ".join(f.get("aliases",[]))])))
		for term in terms.keys():
			if _concepts.has(term): terms[_concepts[term]]=true
		for term in terms: _postings.get_or_add(term,[]).append(id)

func _project(tokens:Dictionary,scores:Dictionary,evidence:Dictionary):
	# Take one best alignment per query token and fact. Several words
	# matching the same query term cannot swamp a second independent clue.
	for term in tokens.keys().slice(0,48):
		var row=_meaning(term)
		if not row: continue
		var best={}
		for entry in row.split(" ",false):
			var word=entry.substr(2)
			if tokens.has(word) or not _content.has(word): continue
			var ids=_content[word]
			var similarity=entry.left(2).to_float()/100.0
			var weight=(1.0+log((_facts.size()+1.0)/(ids.size()+1.0)))*similarity*0.75
			for id in ids:
				if best.get(id,0.0)>=weight: continue
				best[id]=weight
				if not evidence.has(id) or evidence[id][0]<weight:
					evidence[id]=[weight,term,word]
		for id in best: scores[id]=scores.get(id,0.0)+best[id]

func find(query:String,limit:int=8,branch:String="",day:int=-1,focus:Dictionary={},semantic:bool=true)->Array:
	if limit<=0 or day>END_DAY: return []
	var scores={}
	var raw=query.left(4096).strip_edges()
	var requested=raw.to_lower()
	var tokens=_tokens(requested)
	if _facts.has(raw): scores[raw]=100.0
	elif _ids.get(requested,""): scores[_ids[requested]]=100.0
	var concepts={}
	for term in tokens:
		if _concepts.has(term): concepts[_concepts[term]]=true
	for term in tokens.keys()+concepts.keys():
		var ids=_postings.get(term,[])
		if ids.is_empty(): continue
		var weight=(1.0+log((_facts.size()+1.0)/(ids.size()+1.0)))*(0.38 if term.begins_with("@") else 1.0)
		for id in ids: scores[id]=scores.get(id,0.0)+weight
	var evidence={}
	if semantic and tokens and _content: _project(tokens,scores,evidence)
	var selected=focus.get("table","")+"."+focus.get("id","")
	if selected!="." or requested.is_empty():
		for id in _facts:
			var f=_facts[id]
			if selected==f.subject or f.source.begins_with(selected+"."):
				scores[id]=scores.get(id,0.0)+20.0
			elif requested.is_empty(): scores.get_or_add(id,0.0)
			else:
				for use in f.uses:
					if use.target.begins_with(selected+"."):
						scores[id]=scores.get(id,0.0)+20.0
						break
	var hits=[]
	for id in scores:
		var f=_facts[id]
		if not _in_branch(f,branch.to_lower()) or (day>=0 and (day<f.from_day or day>f.to_day)): continue
		if f.exception: scores[id]*=0.9
		hits.append(id)
	hits.sort_custom(func(a,b):
		if scores[a]!=scores[b]: return scores[a]>scores[b]
		if _facts[a].from_day!=_facts[b].from_day: return _facts[a].from_day<_facts[b].from_day
		return str(a)<str(b))
	var rows=[]
	for id in hits.slice(0,clampi(limit,1,100)):
		var f=_facts[id]
		var source=read(_world,f.source)
		var reason="timeline" if requested.is_empty() else "term or concept"
		if id==requested: reason="exact ID"
		elif evidence.has(id):
			reason="meaning · %s → %s"%[evidence[id][1],evidence[id][2]]
		elif selected==f.subject or f.source.begins_with(selected+".") or (selected!="." and _paths(f).any(func(path): return path.begins_with(selected+"."))):
			reason="selected record"
		rows.append({"id":id,"subject":f.subject,"name":_names[id],"field":f.field,"value":f.value,"source":f.source,"branch":f.branch,
			"match":reason,"stale":source.is_empty() or f.stamp!=stamp(f.source,source),
			"from_day":int(f.from_day),"to_day":int(f.to_day),"exception":f.exception,"targets":_paths(f),"aliases":f.get("aliases",[]).duplicate()})
	return rows

static func search(w:Dictionary,query:String,limit:int=8,branch:String="",day:int=-1,semantic:bool=true)->Array:
	if not w.has("lore"): return []
	var idx=new()
	idx.rebuild(w)
	return idx.find(query,limit,branch,day,{},semantic)

static func context(w:Dictionary,query:String,focus:Dictionary={},limit:int=6,branch:String="",day:int=-1)->Array:
	if not w.has("lore"): return []
	var idx=new()
	idx.rebuild(w)
	var rows=idx.find(query,mini(12,limit),branch,day,focus)
	var result=[]
	var budget=2198
	for hit in rows:
		hit.erase("aliases")
		hit.erase("targets")
		budget-=JSON.stringify(hit).length()+int(not result.is_empty())
		if budget<0: break
		result.append(hit)
	return result
