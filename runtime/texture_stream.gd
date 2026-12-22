@tool
extends RefCounted
## One play session owns its page pool. Pixel work belongs to TextureJobs.
## Only this main-thread scheduler sees nodes, creates atlases or uploads.
const Settings=preload("res://runtime/texture_settings.gd")
const Finish=preload("res://runtime/finish.gd")
const Tile=preload("res://runtime/texture_tile.gd")
const Atlas=preload("res://runtime/texture_atlas.gd")
const Jobs=preload("res://runtime/texture_jobs.gd")

var _cfg:Dictionary
var _budget:int
var _jobs
var _closed:=false
var _dirty:=true
var _last:=Vector2.ZERO
var _flags:Dictionary={}
var _models:Dictionary={} # prop -> static position, node and two immutable variants
var _grid:Dictionary={} # radius-sized buckets of prop IDs
var _wanted:Dictionary={} # content key -> closest user, tile and all visible users
var _waiting:Dictionary={} # nearest first
var _accepted:Dictionary={}
var _failed:Dictionary={}
var _pages:Dictionary={} # serial -> atlas, size and slot keys
var _serial:=0
var _resident:Dictionary={} # content key -> page and slot
var _bound:Dictionary={} # prop -> variant
var _demand:Dictionary={}
var _allocation:Dictionary={}
var _bytes:=0
var _peak:=0
var _frame:=-1
var _frame_uploads:=0
var _peak_uploads:=0
var _uploads:=0
var _evictions:=0
var _denied:=0
var _in_range:=0
var _plans:=0
var _compactions:=0
var _errors:=0
var _last_error:=""

func _init(cfg:Dictionary,source:String=""):
	_cfg=Settings.config({"textures":cfg})
	_budget=_cfg.budget_kib*1024
	_jobs=Jobs.new(_cfg,source)

func _variant(spec:Dictionary)->Dictionary:
	var size=mini(_cfg.size,int(spec.get("resolution",128)))
	return {"key":Tile.key(spec,size),"size":size,"spec":spec}

func _cell(p:Vector2)->Vector2i:
	return Vector2i((p/float(_cfg.radius)).floor())

func mount(id:String,model:Node3D,spec:Dictionary)->void:
	if _closed:return
	if _models.has(id): unmount(id)
	if spec.is_empty():return
	var invalid=Finish.validate(spec)
	if invalid:
		_errors+=1
		_last_error=invalid
		return
	# Props are fixed in region space, unless a script moves them. Replacing a
	# prop remounts it.
	var pos=Vector2(model.position.x,model.position.z)
	var base=spec.duplicate(true)
	var condition=base.get("when",{})
	base.erase("when")
	var entry={"node":model,"pos":pos,"base":_variant(base),"when":condition}
	if condition: entry.alt=_variant(condition.finish)
	_models[id]=entry
	_grid.get_or_add(_cell(pos),{})[id]=true
	_dirty=true

func _unbind(id:String)->void:
	if not _bound.erase(id):return
	var node=_models[id].node
	if is_instance_valid(node): Atlas.unbind(node)

func unmount(id:String)->void:
	if not _models.has(id):return
	_unbind(id)
	var cell=_cell(_models[id].pos)
	_grid[cell].erase(id)
	if _grid[cell].is_empty(): _grid.erase(cell)
	_models.erase(id)
	_dirty=true

# A script moved this prop. Its surface stays bound.
func move(id:String)->void:
	if not _models.has(id):return
	var entry=_models[id]
	var cell=_cell(entry.pos)
	_grid[cell].erase(id)
	if _grid[cell].is_empty(): _grid.erase(cell)
	entry.pos=Vector2(entry.node.position.x,entry.node.position.z)
	_grid.get_or_add(_cell(entry.pos),{})[id]=true
	_dirty=true

func _resolve(entry:Dictionary)->Dictionary:
	var cond:Dictionary=entry.when
	return entry.alt if cond and _flags.get(cond.flag,false)==cond.value else entry.base

func _nearby(position:Vector2)->Dictionary:
	var candidates={}
	var center=_cell(position)
	var radius_sq:float=_cfg.radius*_cfg.radius
	_in_range=0
	for x in range(-1,2):
		for z in range(-1,2):
			for id in _grid.get(center+Vector2i(x,z),{}):
				var entry:Dictionary=_models[id]
				var distance=position.distance_squared_to(entry.pos)
				if distance>radius_sq or not is_instance_valid(entry.node):continue
				_in_range+=1
				var tile=_resolve(entry)
				var row=candidates.get_or_add(tile.key,{"first":id,"distance":distance,"tile":tile,"users":{}})
				row.users[id]=tile
				if distance<row.distance or (distance==row.distance and id<row.first):
					row.first=id
					row.distance=distance
	return candidates

func _bind(id:String,variant:Dictionary)->void:
	if _bound.has(id) or not _models.has(id):return
	var node=_models[id].node
	if not is_instance_valid(node):return
	var slot:Dictionary=_resident[variant.key]
	var atlas=_pages[slot.page].atlas
	if atlas.bind(node,variant.spec,slot.slot)!=null:
		_bound[id]=variant

func _retire(key:String)->void:
	var slot:Dictionary=_resident[key]
	var page:Dictionary=_pages[slot.page]
	page.slots[slot.slot]=""
	page.used-=1
	_resident.erase(key)
	_evictions+=1

func _release(index:int)->void:
	var page:Dictionary=_pages[index]
	for key in page.slots:
		if key!="":
			for id in _wanted[key].users: _unbind(id)
			_retire(key)
	_allocation[page.size]-=page.slots.size()
	_bytes-=page.atlas.bytes
	_pages.erase(index)

# A page's *empty* layers consume real storage too. Reserve the cost of all
# pending layers, then reclaim fragmented pages only if a change of sizes
# makes it unavoidable. Same-size replacements reuse the vacated slot.
func _reclaim()->void:
	var spare=_budget
	for size in Settings.SIZES:
		spare-=maxi(_allocation.get(size,0),_demand.get(size,0))*Tile.bytes(size)
	var partial=[]
	for index in _pages.keys():
		var page:Dictionary=_pages[index]
		if page.used==page.slots.size(): continue
		if page.used==0 and _allocation[page.size]-page.slots.size()>=_demand.get(page.size,0):
			spare+=page.atlas.bytes
			_release(index)
		else:
			partial.append(index)
	if spare>=0:return
	partial.sort_custom(func(a,b):return _pages[a].used<_pages[b].used if _pages[a].used!=_pages[b].used else a<b)
	for index in partial:
		var page:Dictionary=_pages[index]
		var extra:int=_allocation[page.size]-_demand.get(page.size,0)
		if extra<=0: continue
		spare+=mini(extra,page.slots.size())*Tile.bytes(page.size)
		if page.used:_compactions+=1
		_release(index)
		if spare>=0:break

func _plan(position:Vector2,flags:Dictionary)->void:
	_plans+=1
	_last=position
	_flags=flags.duplicate()
	_dirty=false
	var candidates=_nearby(position)
	var rows=candidates.values()
	rows.sort_custom(func(a,b):return a.distance<b.distance if a.distance!=b.distance else a.first<b.first)
	_demand.clear()
	_wanted.clear()
	var remaining=_budget
	for row in rows:
		var size:int=row.tile.size
		var price=Tile.bytes(size)
		if price>remaining:continue
		remaining-=price
		_wanted[row.tile.key]=row
		_demand[size]=_demand.get(size,0)+1
	_denied=candidates.size()-_wanted.size()
	# Old holders must be detached *before* a reused slot can be written.
	for id in _bound.keys():
		var old:Dictionary=_bound[id]
		if not _wanted.has(old.key) or not is_same(_wanted[old.key].users.get(id),old):
			_unbind(id)
	for key in _resident.keys():
		if not _wanted.has(key):_retire(key)
	_reclaim()
	for key in _failed.keys():
		if not _wanted.has(key):_failed.erase(key)
	_waiting.clear()
	for key in _wanted:
		var row:Dictionary=_wanted[key]
		if _resident.has(key):
			for id in row.users:_bind(id,row.users[id])
		elif not _failed.has(key):
			_waiting[key]=true
	for key in _accepted.keys():
		if not _waiting.has(key):_accepted.erase(key)
	_jobs.retain(_waiting)

func _page_for(size:int)->int:
	for index in _pages:
		var page:Dictionary=_pages[index]
		if page.size==size and page.used<page.slots.size():return index
	var count=mini(_cfg.layers,_demand[size]-_allocation.get(size,0))
	if count<=0 or _bytes+Tile.bytes(size)*count>_budget:
		_last_error="Atlas allocation exceeds the reserved texture budget."
		return -1
	var atlas=Atlas.new(size,count)
	if atlas.error:
		_last_error=atlas.error
		return -1
	var slots=[]
	slots.resize(count)
	slots.fill("")
	_serial+=1
	_pages[_serial]={"atlas":atlas,"size":size,"slots":slots,"used":0}
	_allocation[size]=_allocation.get(size,0)+count
	_bytes+=atlas.bytes
	_peak=maxi(_peak,_bytes)
	return _serial

func _publish(key:String,tile:Dictionary)->String:
	if tile.has("error"):return tile.error
	var row:Dictionary=_wanted[key]
	var size:int=row.tile.size
	var index=_page_for(size)
	if index<0:return _last_error
	var page:Dictionary=_pages[index]
	var offset:int=page.slots.find("")
	var issue:String=page.atlas.write(offset,tile)
	if issue:return issue
	page.slots[offset]=key
	page.used+=1
	_resident[key]={"page":index,"size":size,"slot":offset,"key":key}
	_frame_uploads+=1
	_peak_uploads=maxi(_peak_uploads,_frame_uploads)
	_uploads+=1
	for id in row.users:_bind(id,row.users[id])
	return ""

func _pump()->void:
	# Only poll accepted keys. This is bounded by the worker's queue capacity,
	# and includes previously submitted jobs which have since lost priority.
	for key in _accepted.keys():
		if _frame_uploads>=_cfg.uploads:break
		var tile:Dictionary=_jobs.take(key)
		if tile.is_empty():continue
		_accepted.erase(key)
		_waiting.erase(key)
		var issue=_publish(key,tile)
		if issue:
			_errors+=1
			_last_error=issue
			_failed[key]=true
	for key in _waiting:
		if _accepted.has(key):continue
		var item:Dictionary=_wanted[key].tile
		if not _jobs.request(key,item.spec,item.size):break
		_accepted[key]=true

func tick(position:Vector3,flags:Dictionary)->void:
	if _closed:return
	var frame=Engine.get_process_frames()
	if frame!=_frame:
		_frame=frame
		_frame_uploads=0
	var point=Vector2(position.x,position.z)
	if _dirty or point!=_last or flags!=_flags:_plan(point,flags)
	if _waiting:_pump()
	else:_jobs.poll() # reap cancelled work even after the last prop leaves

func status(id:String)->Dictionary:
	if not _bound.has(id):return {}
	return _resident[_bound[id].key].duplicate()

func read(id:String)->Dictionary:
	var entry=status(id)
	return _pages[entry.page].atlas.read(entry.slot) if entry else {}

func stats()->Dictionary:
	var jobs:Dictionary=_jobs.stats()
	var capacity=0
	for size in _allocation:capacity+=_allocation[size]
	return {"enabled":not _closed,"pages":_pages.size(),"capacity":capacity,
		"resident":_resident.size(),"resident_bytes":_bytes,"peak_bytes":_peak,"budget_bytes":_budget,
		"mounted":_models.size(),"bound":_bound.size(),"wanted":_wanted.size(),"in_range":_in_range,
		"pending":_waiting.size(),"denied":_denied,"uploads":_uploads,"frame_uploads":_frame_uploads,
		"peak_uploads":_peak_uploads,"evictions":_evictions,"stale":jobs.get("jobs_stale",0),
		"errors":_errors,"last_error":_last_error,"failed":_failed.size(),"plans":_plans,
		"compactions":_compactions,"jobs":jobs}

func close()->void:
	if _closed:return
	_closed=true
	_jobs.close()
	for id in _bound.keys():_unbind(id)
	for table in [_models,_grid,_wanted,_waiting,_accepted,_failed,_pages,_resident,_demand,_allocation]:
		table.clear()
	_bytes=0
	_frame_uploads=0
	_in_range=0
	_denied=0
