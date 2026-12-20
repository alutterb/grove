extends SceneTree
## Run with godot --headless --script docs/measurements/atelier_census.gd
## Dry builder counts only. This measures triangle budgets, never GPU performance
## or visual uniqueness. Palette, dimensions and placement do not affect topology.
const Atelier=preload("res://runtime/atelier.gd")
const KINDS=["cabinets","radios","plants"]
const SEEDS=65536
const LIMIT=8192
var checks=0
var failures=0
var examples=[]

func _sources()->Dictionary:
	var files={"docs/measurements/atelier_census.gd":FileAccess.get_sha256(get_script().resource_path)}
	for name in DirAccess.get_files_at("res://runtime"):
		if name.begins_with("atelier") and name.ends_with(".gd"):
			files["runtime/"+name]=FileAccess.get_sha256("res://runtime/"+name)
	return files

func _check(condition:bool,key:String,index:int,reason:String)->void:
	checks+=1
	if condition:return
	failures+=1
	if examples.size()<12:examples.append({"family":key,"seed":index,"error":reason})

func _family(key:String)->Dictionary:
	var result={"seeds":0,"total":[0,0,0],"min":[2147483647,2147483647,2147483647],"max":[0,0,0],
		"min_seed":[0,0,0],"max_seed":[0,0,0],"non_monotone":0,"over_budget":0}
	for index in SEEDS:
		var recipe=Atelier.recipe(key,index,"lagoon")
		var bands=[Atelier.count(recipe,0),Atelier.count(recipe,1),Atelier.count(recipe,2)]
		var error=Atelier.validate(recipe)
		_check(error.is_empty(),key,index,error)
		var ordered=bands[0]>0 and bands[0]<bands[1] and bands[1]<bands[2]
		var within=bands.max()<=LIMIT
		_check(ordered,key,index,"Expected positive, strictly increasing detail costs")
		_check(within,key,index,"Triangle budget exceeded")
		result.non_monotone+=int(not ordered)
		result.over_budget+=int(not within)
		result.seeds+=1
		for level in 3:
			result.total[level]+=bands[level]
			if bands[level]<result.min[level]:
				result.min[level]=bands[level]
				result.min_seed[level]=index
			if bands[level]>result.max[level]:
				result.max[level]=bands[level]
				result.max_seed[level]=index
		if result.seeds%16384==0:print(key," · ",result.seeds," seeds · ",failures," failures")
	return result

func _initialize():
	var sources=_sources()
	var families={}
	var totals=[0,0,0]
	_check(Atelier.FAMILIES.size()==KINDS.size() and Atelier.FAMILIES.has_all(KINDS),"all",-1,"Unexpected family set")
	for key in KINDS:
		if not Atelier.FAMILIES.has(key):continue
		families[key]=_family(key)
		for level in 3:totals[level]+=families[key].total[level]
	_check(sources==_sources() and not sources.values().has(""),"all",-1,"Sources missing or changed during the census")
	var report={"passed":failures==0,"failures":failures,"checks":checks,"examples":examples,
		"mode":"dry","levels":["far","middle","high"],"limit":LIMIT,"seeds":SEEDS*families.size(),
		"total":totals,"families":families,"scripts":sources,"engine":Engine.get_version_info().string}
	print("ATELIER_CENSUS ",JSON.stringify(report))
	quit(int(failures!=0))
