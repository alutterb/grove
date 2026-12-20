extends SceneTree
const State=preload("res://runtime/state.gd")
const Sim=preload("res://runtime/simulation.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Travel=preload("res://addons/grove/travel_check.gd")
var path="user://travel_audit_%d.sav"%OS.get_process_id()
var checks=0
var errors=0
func ck(ok:bool,msg:String):
	checks+=1
	if not ok:
		errors+=1
		print("FAIL ",msg)
func base():
	var w = Store.blank()
	w.simulation = {"start":0, "rate":0, "step":1.0, "navigation":true}
	w.zones.loft={"name":"Loft","style":"empty"}
	w.spawn=[0,-9]
	w.spawn_elevation=4
	w.props.ramp = {"name":"Rise", "zone":"main", "pos":[0,0], "elevation":0,
		"kind":"level", "level":{"shape":"ramp", "width":4, "depth":8, "rise":4}}
	w.props.deck = {"name":"Walk", "zone":"main", "pos":[0,-8], "elevation":4,
		"kind":"level", "level":{"shape":"deck", "width":6, "depth":8, "rise":4, "rails":false}}
	w.props.upper = w.props.deck.duplicate(true)
	w.props.upper.zone = "loft"
	w.props.upper.name = "Balcony"
	w.props.upper.elevation = 8
	w.props.gate = {"name":"Gate", "zone":"main", "pos":[0,-7], "elevation":4,
		"kind":"portal", "to":"loft", "arrival":[0,-6], "arrival_elevation":8}
	w.actors.ari = {"name":"Ari", "zone":"main", "pos":[0,6], "speed":2, "schedule":[{"at":0,"zone":"loft","pos":[0,-10],"activity":"Visit","elevation":8}]}
	for n in ["door","entry","under","below"]:
		var first=n in ["door","under"]
		var loc=[1,-7] if first else [1,-6]
		w.actors[n]={"name":n.capitalize(),"zone":"main" if first else "loft","pos":loc,"mind":{"radius":2,"witnesses":{"took":{"on":"interact","target":"gate","change":1},"arrived":{"on":"enter","target":"loft","change":2},"talked":{"on":"talk","target":"ari","change":4}}}}
		if n=="door":w.actors[n].elevation=4
		if n=="entry":w.actors[n].elevation=8
	return w
func _init():
	var w=base()
	var result=Store.verify(w)
	ck(not result.has("error"),result.get("error","Valid study"))
	var check=Travel.new()
	check.setup(w)
	var schedule=check.plan("ari","schedule")
	ck(schedule.passed and schedule.transfers==1 and schedule.path.back().zone=="loft" and schedule.path.back().v==Vector3(0,8,-10),"Route transfer")
	var snap=State.new()
	snap.reset(w)
	var sim=Sim.new()
	sim.setup(snap)
	var a=snap.data.sim.actors.ari
	for i in 100:
		sim.tick(.1,{"ari":true},Vector2(99,99))
		if a.zone=="loft":break
	ck(a.zone=="loft" and a.elevation==8,"Resident reached elevated destination")
	ck(snap.data.memories.door.trust==0 and snap.data.memories.entry.trust==0,"NPC portal has no player incident")
	ck(not snap.interact("gate"),"Player gate interaction")
	ck(snap.data.zone=="loft" and snap.data.elevation==8,"Player on elevated destination")
	ck(snap.data.memories.door.trust==1 and snap.data.memories.entry.trust==2,"Player transfer witnessed at source and destination")
	ck(not snap.talk_to("ari"),"Talk to relocated actor")
	ck(snap.data.memories.entry.trust==6,"Player conversation witnessed on upper floor")
	for id in ["under","below"]:ck(snap.data.memories[id].trust==0,"No radius spill to "+id)
	ck(not snap.save_game(path),"Save after both transfers")
	var s2=State.new()
	s2.reset(w)
	ck(not s2.load_game(path),"Load after both transfers")
	var a2=s2.data.sim.actors.ari
	ck(a2.zone=="loft" and a2.elevation==8,"Actor retained height and zone")
	ck(s2.data.zone=="loft" and s2.data.elevation==8,"Player retained height and zone")
	ck(s2.data.memories.entry.trust==6 and s2.data.memories.door.trust==1,"Memories retained")
	sim.setup(s2)
	sim.tick(3.0,{},Vector2(99,99))
	ck(a2.zone=="loft" and a2.elevation==8 and Vector2(a2.pos[0],a2.pos[1])==Vector2(0,-10),"Resident completes trip after reload")
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(path+suffix):DirAccess.remove_absolute(path+suffix)
	print("Audit ",checks," checks · ",errors," failures")
	quit(int(errors>0))
