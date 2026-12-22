@tool
extends RefCounted
## Author-time limits. A compact routing record has *no* reliable polygon
## count. Always account for the complete record or a validated replacement.
const Geometry=preload("res://addons/grove/geometry.gd")
const Playable=preload("res://runtime/playable.gd")
var totals={}
var high={}
var names={}
var world:Dictionary

func _init(w:Dictionary,only:=""):
	world=w
	for zone in w.zones:
		if w.zones[zone].has("triangle_limit") and (not only or zone==only):
			totals[zone]=0
			high[zone]=-1
	if totals:
		for table in ["actors","enemies"]:
			for id in w[table]: count(id,w[table][id],table)

func count(id:String,p:Dictionary,table:="props"):
	if table=="props": p=Playable.prop(world,id,p)
	if not totals.has(p.zone): return
	var cost=Geometry.triangles(table,p,world)
	totals[p.zone]+=cost
	if cost>high[p.zone]:
		names[p.zone]=table+"."+id
		high[p.zone]=cost

func issue()->String:
	for zone in totals:
		var cap=int(world.zones[zone].triangle_limit)
		if totals[zone]>cap:
			return "%s uses %d triangles. Limit %d, over by %d. Largest model is %s (%d). Reduce detail or raise the triangle budget."%[world.zones[zone].name,totals[zone],cap,totals[zone]-cap,names[zone],high[zone]]
	return ""

static func full(w:Dictionary)->String:
	var meter=new(w)
	if not meter.totals: return ""
	for id in w.props: meter.count(id,w.props[id])
	return meter.issue()

## A focused edit can increase cost only in its destination. Read at most
## one batch at a time through the bounded lens. Publication rechecks all
## zones as it streams the immutable payloads, including on undo/redo.
static func focused(lens,id:String,record:Variant)->String:
	if record==null or not lens.world.zones[record.zone].has("triangle_limit"): return ""
	var meter=new(lens.world,record.zone)
	meter.count(id,record)
	var ids=[]
	for key in lens.pages:
		if key!=id and lens.pages[key].zone==record.zone: ids.append(key)
	for i in range(0,ids.size(),128):
		var batch=lens.fetch_many(ids.slice(i,i+128))
		if batch.has("error"): return batch.error
		for other in batch.records: meter.count(other,batch.records[other])
	var stale=lens.check_revision()
	return stale if stale else meter.issue()
