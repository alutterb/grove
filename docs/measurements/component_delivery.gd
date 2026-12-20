extends SceneTree
## Use each unchanged, recorded local-model counter reply. No live calls.
const Source=preload("res://addons/grove/component_model.gd")
const Store=preload("res://addons/grove/workspace.gd")
const Edit=preload("res://addons/grove/english.gd")
const Game=preload("res://runtime/state.gd")
const Native=preload("res://addons/grove/component_export.gd")
const Impact=preload("res://addons/grove/impact.gd")
const REPLIES="res://docs/measurements/07-models.json"
var out={"checks":0,"errors":[],"studies":[]}
var path="user://grove-probe-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
func _init():
	var samples=JSON.parse_string(FileAccess.get_file_as_string(REPLIES))
	for row in samples.trials:
		if row.task=="counter":
			replay(row)
			for suffix in ["",".bak"]:
				var p=ProjectSettings.globalize_path(path+suffix)
				if FileAccess.file_exists(p):DirAccess.remove_absolute(p)
	check(out.studies.size()==2,"Two recorded models")
	out.passed=out.errors.is_empty()
	print("DELIVERY ",JSON.stringify(out))
	quit(int(not out.passed))

func check(ok:bool,label:String)->bool:
	out.checks+=1
	if not ok:out.errors.append(label.left(148))
	return ok

func commit(store,reply):
	var x=Store.apply(store.world,reply)
	if not check(x.has("world"),x.get("error","Preview")):return false
	var issue=store.commit(x.world,store.revision)
	return check(issue=="","Commit "+issue)

func replay(row):
	var s=Store.new(path)
	if not check(Store.export_world(Store.blank(),path)=="" and s.open()=="","New private project"):return
	var lines=[]
	for i in 256:
		lines.append("Add a sphere named Pad%d in Main at (%d, %d)." % [i+1,(i%16)*3-24,floori(i/16.0)*3-24])
	if not commit(s,Edit.plan("\n".join(lines),s.world)):return
	var selected={"table":"props","id":"pad1"}
	var raw=row.attempts[-1].raw
	if not commit(s,Source.accept(raw,s.world,selected)):return
	var defn=s.world.components.counter
	var field=defn.state.keys()[0]
	var series="""Test Counter after 12 uses expect %s = 24.
For each number from 2 to 256:
Attach Counter to props.pad{n}.
End repeat."""%field
	if not commit(s,Edit.plan(series,s.world)):return
	var seen=s.revision
	var stored=FileAccess.get_sha256(path)
	var bad=Edit.plan("On use of Counter set %s = %s + 4."%[field,field],s.world)
	var denied=Store.apply(s.world,bad)
	check(denied.has("error") and "observed" in denied.error,"The twelve-use check caught an unintended edit")
	check(s.revision==seen and FileAccess.get_sha256(path)==stored,"Failed edit left original file unchanged")
	var custom='{"look":{"red":"%s / 24","green":"0.1","blue":"0.7"}}'%field
	if not commit(s,Source.accept(custom,s.world,selected)):return
	var affected=0
	for id in s.world.bindings:
		if s.world.bindings[id].component!="counter":affected+=1
	check(affected==1,"Only selected instance gets a different definition")
	var branch=s.revision
	check(s.travel(true)=="" and s.revision==seen,"Undo")
	check(s.travel(false)=="" and s.revision==branch,"Redo")
	selected.shared=true
	selected.id="pad2"
	var global=Source.accept(custom,s.world,selected)
	if not commit(s,global):return
	var fresh=Store.new(path)
	if not check(fresh.open()=="" and fresh.revision==s.revision,"Reopen"):return
	var w=fresh.world
	var trace=Impact.trace(w,"components.counter",1,4096)
	var links=0
	for r in trace.rows:
		if r.key.begins_with("props."):links+=1
	check(links==255,"All other objects use the shared definition")
	var sim=Game.new()
	sim.reset(w)
	var script=GDScript.new()
	var artifact=Native.files("counter",w.components.counter)
	if not check(artifact.has("files"),"Native export"):return
	script.source_code=artifact.files["counter.gd"]
	if not check(script.reload()==OK,"Generated script"):return
	var active=script.new()
	var actions=0
	for i in 256:
		var id="pad"+str(i+1)
		check(sim.data.components[id].values[field]==0,"Initial state "+id)
		for j in 12:
			check(sim.interact(id)=="","Interact")
			actions+=1
			if i==1:active.activate()
			check(sim.data.components[id].values[field]==2*(j+1),"Independent count "+id)
	check(active.values[field]==24,"Exported code runs outside the engine layer")
	active.free()
	out.studies.append({"model":row.model,"reply":raw.sha256_text(),"instances":w.bindings.size(),"affected":affected,"shared":links,"actions":actions,"rejected":denied.get("error",""),"native":script.source_code.sha256_text(),"series":series,"world":fresh.revision})

