@tool
extends RefCounted
## Each generated member is an ordinary prop. Membership follows its immutable
## slot across renames, deletions, locks and object-local changes of shape.
const Atelier = preload("res://runtime/atelier.gd")
const LOD = preload("res://runtime/lod.gd")
const Settings = preload("res://runtime/settings.gd")
const FAMILIES = "(?:(?:tabletop |retro |portable )?radios?|receivers?|cabinets?|cupboards?|(?:potted )?plants?|planters?)"
const CARDINALS = ["zero","one","two","three","four","five","six","seven","eight","nine","ten","eleven","twelve"]
const CHANNELS = "(body|trim|accent|dark|light)"
const MAX_COUNT = 64
const MAX_OPS = 2048
const UNIT = "(?: *(?:met(?:er|re)s?|m))?"
const INVALID = "Try Create 4 radios named Echo in 2 columns at (-3, -3) spaced 2 meters apart with seed 40 and lagoon palette."
const RANGE_ERROR = "Choose a seed from 0 to 65535 with room for every slot. Each following slot adds one."

static func _kind(word:String)->String:
	var single=word.to_lower().get_slice(" ",word.count(" ")).trim_suffix("s")
	if single in ["radio","receiver"]: return "radios"
	if single in ["cabinet","cupboard"]: return "cabinets"
	return "plants"

static func _seed(c,token:String)->int:
	if token.length()>5 or not token.is_valid_int() or token.to_int()<0 or token.to_int()>65535:
		c._fail(RANGE_ERROR)
		return 0
	return token.to_int()

static func _palette(c,token:String)->String:
	var name=token.to_lower()
	if not Atelier.PALETTES.has(name):
		c._fail("Choose a palette from "+", ".join(Atelier.PALETTES.keys())+".")
	return name

static func _is_member(p:Dictionary,label:String)->bool:
	var mesh=p.get("mesh",{})
	return mesh.get("profile")=="atelier" and mesh.collection.to_lower()==label.to_lower()

# Consume each option once. Unknown words after a clause never silently
# become an object name, and parenthesized decimal coordinates stay intact.
static func _options(c,tail:String,options:Dictionary):
	var number="("+c.NUMBER+")"
	var patterns={
		"cols":"(?:in |into |arranged in )?([0-9]+) columns?",
		"pos":"(?:at|starting at|from) "+c.COORDS,
		"step":"(?:spaced |spacing |spacing of )?"+number+UNIT+" apart|(?:spaced |spacing |spacing of )"+number+UNIT,
		"seed":"(?:asset )?seed (?:of )?([0-9]+)",
		"palette":"(?:the )?([a-z]+) palette|palette ([a-z]+)",
		"zone":'in (?:"([^"]+)"|(.+?)(?= (?:and |with |using |at |starting at |from |spaced |spacing |in [0-9])|,|$))'
	}
	var delimit="(?:,? +(?:and +)?(?:(?:with|using) +)?)"
	while tail and not c.issue:
		var link=c._regex("^"+delimit).search(tail)
		if not link:
			c._fail(INVALID)
			return
		tail=tail.substr(link.get_end())
		var matched=false
		for field in patterns:
			var m=c._regex("^(?:"+patterns[field]+")(?= |,|$)").search(tail)
			if not m: continue
			if options.has(field):
				c._fail("Specify "+field+" only once.")
				return
			matched=true
			var value=m.get_string(1)
			if not value: value=m.get_string(2)
			match field:
				"pos": options.pos=c._xy(m,1)
				"cols": options.cols=value.to_int() if value.length()<=2 else -1
				"seed": options.seed=_seed(c,value)
				"step": options.step=value.to_float()
				"palette": options.palette=_palette(c,value)
				"zone": options.zone=c._id("zones",value)
			tail=tail.substr(m.get_end())
			break
		if not matched:
			c._fail(INVALID)
			return

static func _make(c,m):
	var count_text=m.get_string(1)
	var n=1
	if count_text:
		n=CARDINALS.find(count_text.to_lower())
		if n<0 and count_text.length()<=2: n=count_text.to_int()
	if n<1 or n>MAX_COUNT:
		c._fail("Make 1–64 assets per request line.")
		return
	if n>1 and c.get("single_object")==true:
		c._fail("Switch to full editing before creating a collection.")
		return
	if c.batches.size()+n>MAX_OPS:
		c._fail("Split the request into batches of at most 2,048 edits.")
		return
	var kind=_kind(m.get_string(3))
	var tail=m.get_string(4)
	var options={}
	if m.get_string(2): options.palette=_palette(c,m.get_string(2))
	var info={}
	var label=c._regex('^ (?:named|called) ("[^"]+"(?: \\[[^\\]]+\\])?|.+?)(?=,| (?:in |into |at |starting at |from |spaced |spacing |with |using |arranged in |[0-9]+ (?:columns?|meters?|metres?)\\b)|$)').search(tail)
	if label:
		info=c._name(label.get_string(1))
		tail=tail.substr(label.get_end())
		if info.name.contains('"') or (n>1 and info.name.length()>40):
			c._fail("Use matching quotes and a collection name up to 40 characters.")
			return
	elif n>1:
		c._fail("Name this collection so it can be revised later. "+INVALID)
		return
	else:
		var title=kind.trim_suffix("s").capitalize()
		var id=kind.trim_suffix("s")
		var serial=1
		while c.draft.props.has(id):
			serial+=1
			id=kind.trim_suffix("s")+"_"+str(serial)
		info={"id":id,"name":title if serial==1 else title+" "+str(serial)}
	_options(c,tail,options)
	_grid(c,n,info,options,kind)

# Copies of a custom design get the same transactional placement checks as
# the preset families. Each receives its own deep copy of the part tree.
static func _grid(c,n:int,info:Dictionary,options:Dictionary,kind:String,source:Dictionary={}):
	if c.issue: return
	if n<1 or n>MAX_COUNT or c.batches.size()+n>MAX_OPS:
		c._fail("Choose 1–64 copies within the 2,048 edit limit.")
		return
	if n>1 and c.get("single_object")==true:
		c._fail("Switch to full editing before creating a collection.")
		return
	if n>1:
		for prop in c.draft.props.values():
			if _is_member(prop,info.name):
				c._fail("Collection “"+info.name+"” already exists. Revise it or choose a new name.")
				return
	var cols=int(options.get("cols",ceili(sqrt(n))))
	if cols<1 or cols>n:
		c._fail("Choose between 1 and %d columns."%n)
		return
	var spacing=float(options.get("step",2.5))
	if not is_finite(spacing) or spacing<=0:
		c._fail("Use positive spacing in meters.")
		return
	var first=int(options.get("seed",source.get("mesh",{}).get("seed",0)))
	if first+n-1>65535:
		c._fail(RANGE_ERROR)
		return
	var zone=options.get("zone",c.zone)
	var at=options.pos if options.has("pos") else c._free_position(zone)
	var extent=Settings.extent(c.draft)
	var entries=[]
	for i in n:
		var id=info.id+("_"+str(i+1) if n>1 else "")
		var title=info.name+(" "+str(i+1) if n>1 else "")
		var mesh=Atelier.recipe(kind,first+i,options.get("palette","lagoon"))
		if source:
			mesh=source.mesh.duplicate(true)
			mesh.collection=""
			mesh.slot=0
			mesh.seed=first+i
			mesh.locked=false
			if options.has("palette"):
				mesh.palette=options.palette
				mesh.erase("inks")
		if n>1:
			mesh.collection=info.name
			mesh.slot=i+1
		var problem=Atelier.validate(mesh)
		if problem:
			c._fail(problem)
			return
		var pos=[at[0]+(i%cols)*spacing,at[1]+floori(float(i)/cols)*spacing]
		if not is_finite(pos[0]) or not is_finite(pos[1]) or maxf(absf(pos[0]),absf(pos[1]))>extent:
			c._fail("Position of "+title+" exceeds the world extent of %d meters."%extent)
			return
		for other in entries:
			if absf(other.pos[0]-pos[0])*2<other.mesh.size[0]+mesh.size[0]-0.000001 and absf(other.pos[1]-pos[1])*2<other.mesh.size[2]+mesh.size[2]-0.000001:
				c._fail(title+" would overlap "+other.name+". Increase spacing.")
				return
		var record={"kind":"box","name":title,"zone":zone,"pos":pos,"color":"#ffffff","mesh":mesh,"lod":LOD.DEFAULT.duplicate()}
		if source:
			record.color=source.get("color","#ffffff")
			if source.has("lod"): record.lod=source.lod.duplicate()
			else: record.erase("lod")
		entries.append(record)
		c._put("props",id,record)
		if c.issue: return

static func _revise(c,label:String,field:String,value):
	if c.issue: return
	var collection=c._match("(?:the )?(.+?) (?:collection|family)",label)
	var every=label.to_lower()=="all generated assets"
	var group=every or collection!=null
	var refs=[]
	if group:
		if c.get("single_object")==true:
			c._fail("Switch to full editing to revise the entire collection.")
			return
		var name=c._text(collection.get_string(1)) if collection else ""
		var ids=c.draft.props.keys()
		if every: ids.sort()
		for id in ids:
			var p=c.draft.props[id]
			if p.get("mesh",{}).get("profile")=="atelier" and (every or _is_member(p,name)):
				refs.append({"table":"props","id":id})
		if refs.is_empty():
			c._fail("No generated assets found." if every else "No asset collection named “"+name+"”.")
			return
	else:
		refs.append(c._find(["props"],label))
		if c.issue: return
	var changed=0
	var locked=0
	for index in refs.size():
		var ref=refs[index]
		var prop=c._get_record(ref)
		var old=prop.get("mesh",{})
		var existing=old.get("profile")=="atelier"
		if not existing and field!="kind":
			c._fail("Choose a generated asset or a custom design first.")
			return
		if prop.kind in ["portal","pickup","bridge","building"]:
			c._fail("Choose a solid prop with ordinary collision.")
			return
		if existing and old.locked and field!="locked":
			if group:
				locked+=1
				continue
			c._fail("Unlock the design of "+prop.name+" before revising it.")
			return
		var patch={}
		var mesh=old.duplicate(true)
		match field:
			"lod":
				if prop.get("lod")==value: continue
				var issue=LOD.validate(prop.merged({"lod":value},true))
				if issue:
					c._fail(issue)
					return
				patch.lod=value.duplicate()
			"palette":
				mesh.palette=value
				mesh.erase("inks")
			"locked": mesh.locked=value
			"ink":
				var inks=mesh.get("inks",{}).duplicate()
				if value.color: inks[value.channel]=value.color
				else: inks.erase(value.channel)
				if inks: mesh.inks=inks
				else: mesh.erase("inks")
			"kind","seed":
				var kind=value if field=="kind" else old.kind
				var offset=index if every else (int(old.slot)-1 if group else 0)
				var number=value+offset if field=="seed" else int(old.get("seed",0))
				if number>65535:
					c._fail(RANGE_ERROR)
					return
				if existing and old.kind==kind and old.seed==number: continue
				mesh=Atelier.recipe(kind,number,old.palette if existing else "lagoon")
				if kind=="assembly" and existing:
					mesh.design=old.design.duplicate(true)
					mesh.size=old.size.duplicate()
				if existing:
					mesh.collection=old.collection
					mesh.slot=old.slot
					# Surface and collision edits are independent of the seed.
					# Retain them on a family change too. Validation will reject
					# any dangling part override rather than discarding it.
					for key in ["inks","surfaces","collision"]:
						if old.has(key): mesh[key]=old[key].duplicate(true)
					var original=Atelier.recipe(old.kind,int(old.seed),old.palette)
					if old.size!=original.size: mesh.size=old.size.duplicate()
				elif not prop.has("lod"):
					patch.lod=LOD.DEFAULT.duplicate()
		# An artist can define the palette before adding the first solid.
		# The final transaction still validates every field and requires geometry.
		var preparing=field in ["ink","palette","seed"] and mesh.kind=="assembly" and mesh.design.parts.is_empty()
		var problem="" if preparing else Atelier.validate(mesh)
		if problem:
			c._fail(problem)
			return
		if old==mesh and patch.is_empty(): continue
		if c.batches.size()>=MAX_OPS:
			c._fail("Split the request into batches of at most 2,048 edits.")
			return
		if field!="lod": patch.mesh=mesh
		c._patch(ref,patch)
		changed+=1
	if changed==0:
		c._fail("All designs are locked. Unlock a design before revising it." if locked==refs.size() else "The selected designs already match that request.")

static func parse(c,s:String)->bool:
	var m=c._match("(?:"+c.ADD+"|generate (?:(?:a|an) )?)(?:(?:family|collection|set) of )?(?:([0-9]+|"+"|".join(CARDINALS)+") )?(?:("+"|".join(Atelier.PALETTES.keys())+") )?("+FAMILIES+")( .*)?",s)
	if m:
		_make(c,m)
		return true
	var line=s.to_lower()
	if "lod" in line or "detail" in line:
		var target="(all generated assets|.+? (?:collection|family))"
		var pair="("+c.NUMBER+")"+UNIT+"(?: and |, ?| then )("+c.NUMBER+")"+UNIT
		m=c._match("give "+target+" (?:lod|detail) distances? of "+pair,s)
		if not m: m=c._match("set (?:the )?(?:lod|detail) distances? (?:for|of) "+target+" to "+pair,s)
		if m:
			_revise(c,m.get_string(1),"lod",{"near":float(m.get_string(2)),"far":float(m.get_string(3))})
			return true
	if "color" in line or "colour" in line:
		m=c._match("(?:set|change) (?:the )?"+CHANNELS+" colou?r (?:of|for) (.+?) to (\\S+)",s)
		if m:
			var tint=c._color(m.get_string(3))
			_revise(c,m.get_string(2),"ink",{"channel":m.get_string(1).to_lower(),"color":tint})
			return true
		m=c._match("(?:reset|clear|remove) (?:the )?"+CHANNELS+" colou?r (?:of|for|from) (.+)",s)
		if m:
			_revise(c,m.get_string(2),"ink",{"channel":m.get_string(1).to_lower(),"color":""})
			return true
	if "palette" in line:
		m=c._match("give (.+?) (?:the |a |an )?([a-z]+) palette",s)
		if not m: m=c._match("(?:set|change) (?:the )?(?:asset )?palette (?:of|for) (.+?) to ([a-z]+)",s)
		if m:
			_revise(c,m.get_string(1),"palette",_palette(c,m.get_string(2)))
			return true
	if "seed" in line:
		m=c._match("(?:set|change) (?:the )?(?:asset |design )?seed (?:of|for) (.+?) to ([+-]?[0-9]+)",s)
		if not m: m=c._match("give (.+?) (?:an? )?(?:asset |design )?seed (?:of )?([+-]?[0-9]+)",s)
		if m:
			_revise(c,m.get_string(1),"seed",_seed(c,m.get_string(2)))
			return true
	m=c._match("(lock|unlock) (?:the )?designs? (?:of|for) (.+)",s)
	if m:
		_revise(c,m.get_string(2),"locked",m.get_string(1).to_lower()=="lock")
		return true
	m=c._match("(?:make|change|shape|turn|transform) (.+?) (?:into |as )?(?:(?:a|an) )?("+FAMILIES+")",s)
	if m and not c._match(".+ (?:named|called)",m.get_string(1)):
		_revise(c,m.get_string(1),"kind",_kind(m.get_string(2)))
		return true
	return false
