extends SceneTree
const FocusEnglish=preload("res://addons/grove/focus_english.gd")
const Model=preload("res://addons/grove/model.gd")
const English=preload("res://addons/grove/english.gd")
const Store=preload("res://addons/grove/workspace.gd")
const LIVE=[
	["Please let the editor retain just 7 pages in its cache.","cache",7],
	["I only need to see objects within a distance of 46 meters.","radius",46],
	["The number of visible objects in my preview should be capped at 19.","limit",19],
	["Can I see the editor counters while working?","stats",true],
	["Please locate and select props.gauge_047_00 in the editor.","focus","props.gauge_047_00"],
	["Search the object index for lanterns.","find","lanterns"]
]
var errors=0
var checks=0

class Mock:
	extends "res://addons/grove/model.gd"
	var raw=""
	var calls=[]
	func _http(url:String,body:Dictionary={}) -> Dictionary:
		if url.ends_with("/api/tags"):return {"models":[{"name":"mock:latest"}]}
		calls.append(body)
		if "problems" in str(body):raw='{"cache":4}'
		if url.ends_with("/api/chat"):return {"message":{"content":raw}}
		return {"raw":raw}

func _init():
	_run.call_deferred()

func expect(ok:bool,label:String):
	checks+=1
	if not ok:
		printerr("FAILED: "+label)
		errors+=1

func single(command:String,kind:String,value:Variant=null):
	var op={"kind":kind}
	if value!=null:op.value=value
	var result=FocusEnglish.parse(command)
	expect(result=={"ops":[op]},command+" returned "+str(result))

func _run():
	for cmd in ["Use focused editing","Open focused editor.","Switch to the focus workspace","Open the paged editor"]:
		single(cmd,"mode","focused")
	for cmd in ["Use full editing","Use full editor.","Switch to the standard editor","Exit focused mode"]:
		single(cmd,"mode","full")
	for cmd in ["Focus on Gauge 047 00","Select Gauge 047 00","Frame \"Gauge 047 00\".","Could you please zoom in on Gauge 047 00?"]:
		single(cmd,"focus","Gauge 047 00")
	single("Focus on props.gauge_047_00.","focus","props.gauge_047_00")
	single('Select “A. T. Booth; Upper Deck”.',"focus","A. T. Booth; Upper Deck")
	single("Find lanterns","find","lanterns")
	single("Search the world for beacon","find","beacon")
	single("Clear selection.","clear")
	single("Deselect all","clear")
	single("Clear editor cache.","clear_cache")
	single("Flush the editor page cache.","clear_cache")
	single("Undo the last change.","undo")
	single("Redo.","redo")
	single("Show editor stats.","stats",true)
	single("Turn on the editor page counters.","stats",true)
	single("Hide editor stats.","stats",false)
	single("Turn the editor monitor off.","stats",false)
	single("Use an 8-page editor cache.","cache",8)
	single("Keep 4 editor pages in memory","cache",4)
	single("Set the editor cache to 3 pages.","cache",3)
	single("Use a 17-metre preview radius.","radius",17)
	single("Show props within 50 m.","radius",50)
	single("Limit the preview to 28 models.","limit",28)
	single("Preview up to 32 objects.","limit",32)
	for trio in [["Cache %d editor pages","cache",64],["Set preview radius to %d meters","radius",2048],["Preview at most %d objects","limit",256]]:
		for n in [1,trio[2]]:single(trio[0]%n,trio[1],n)
		for n in [-1,0,trio[2]+1,99999999]:
			expect(FocusEnglish.parse(trio[0]%n).has("error"),"range rejected "+str(trio)+" "+str(n))
	for bad in ["","   # just notes","Focus on",'Select ""','Focus on "unfinished','Select “hello"', "Cache 1.5 editor pages","Preview up to 1.2 objects","Set preview radius to 1.5 m", "Set preview radius to five miles", "Select A. Undo.", "Undo. Redo.","Use full editing. Color it teal.","Focus on a.\nCache 12 editor pages.\nPreview up to 300 objects.", "x".repeat(65537),"Clear selection.".repeat(1)+" Clear selection.".repeat(256)]:
		expect(FocusEnglish.parse(bad).has("error"),"invalid instruction "+bad.left(64))
	for raw in ["Paint it red.","Scale it to 1.75.","Add a tower named Point at (0.5, -3.7).","Cache 4 world pages.","Show partition stats.","Set active radius to 2 cells.","Set the text of Bell to “Hide editor stats. Focus on me; Keep 5 editor pages.”",'Set the text of props.bell to "Use full editor. Undo."']:
		single(raw,"edit",raw)
	var parsed=FocusEnglish.parse('# "example\r\n'+'Cache 4 editor pages. Focus on props.bell; Set preview radius to 24 meters.\nColor it red. Set the text of Bell to "Go. Wait; Undo."')
	var ops=[{"kind":"cache","value":4},{"kind":"focus","value":"props.bell"},{"kind":"radius","value":24},{"kind":"edit","value":"Color it red."},{"kind":"edit","value":'Set the text of Bell to "Go. Wait; Undo."'}]
	expect(parsed=={"ops":ops},"combined brief "+str(parsed))
	var joined=FocusEnglish.parse("Cache 4 editor pages, preview up to 16 objects and focus on props.bell then color it red.")
	expect(joined=={"ops":[{"kind":"cache","value":4},{"kind":"limit","value":16},{"kind":"focus","value":"props.bell"},{"kind":"edit","value":"color it red."}]},"joined controls and edit "+str(joined))
	single('Focus on "Paint and Hide"',"focus","Paint and Hide")
	single('Make it say "Focus on Wisp and hide editor stats."',"edit",'Make it say "Focus on Wisp and hide editor stats."')
	single("Search the object index for lanterns.","find","lanterns")
	single("Set the text of Bell to Show editor stats.","edit","Set the text of Bell to Show editor stats.")
	var world=Store.blank()
	world.props["bell"]={"name":"Bell","kind":"sign","zone":"main","pos":[0,0]}
	var plan=English.plan(ops[3].value+"\n"+ops[4].value,world,{"table":"props","id":"bell"})
	var result=Store.apply(world,plan)
	expect(result.get("world",{}).get("props",{}).get("bell",{}).get("text")=="Go. Wait; Undo.","verbatim game edits compile in English")
	expect(not world.props.bell.has("text"),"input remains unchanged")
	expect(not Model.focus_config().has("error") and Model.focus_config().permissions==["editor_view"],"editor profile")
	expect("focus" not in Model.roles(),"no scene authoring authority")
	for op in [{"op":"remove","table":"props","id":"bell"},{"op":"patch","table":"props","id":"bell","value":{"color":"#ffffff"}},{"op":"project","value":{"partition":{}}}]:
		expect(Model.authorize({"ops":[op]},"focus")!="","no project authority")
	var mock=Mock.new()
	root.add_child(mock)
	for entry in LIVE:
		mock.raw=JSON.stringify({entry[1]:entry[2]})
		var reply=await FocusEnglish.translate(mock,entry[0],"test.gguf")
		expect(reply=={"ops":[{"kind":entry[1],"value":entry[2]}]},"control decoded "+entry[0])
		expect("editor view" in mock.calls[-1].system and not "theme" in mock.calls[-1].prompt and entry[0] in mock.calls[-1].prompt,"scoped prompt")
	for bad in ['{"project":{}}','{"cache":32}','{"cache":4.5}','{"cache":"4"}','{"cache":true}','{"cache":4,"stats":true}','{"stats":1}','{"find":"nonexistent"}','{"focus":"unrelated"}','{"edit":"Delete it"}','{"mode":"full"}','{"undo":true}','{"clear_cache":true}','[4]','something',null]:
		mock.raw=bad
		expect((await FocusEnglish.translate(mock,"I want 4 pages.","test.gguf")).get("ops")==[{"kind":"cache","value":4}] and "problems" in mock.calls[-1].prompt,"correct unexpected output "+str(bad))
	for finished in ['{}','{"ops":[]}']:
		mock.raw=finished
		var calls=mock.calls.size()
		expect((await FocusEnglish.translate(mock,"I want 4 pages.","test.gguf")).has("error") and mock.calls.size()==calls+1,"a reply with no control ends the run")
	mock.raw='{"cache":4}'
	expect(FocusEnglish._control(mock.raw,"Keep 4 editor pages and display 16 objects.").has("error"),"one requested number only")
	mock.raw='{"stats":false}'
	expect((await FocusEnglish.translate(mock,"Conceal the editor counters.")).get("ops",[])==[{"kind":"stats","value":false}],"Ollama response")
	expect("editor view" in mock.calls[-1].messages[0].content,"Ollama configured system prompt")
	expect(FocusEnglish._control(mock.raw,"Show editor stats.").has("error"),"detect reversed explicit control")
	mock.raw='{"radius":7}'
	expect(FocusEnglish._control(mock.raw,"Cache 7 editor pages.").has("error"),"detect wrong setting")
	expect(FocusEnglish._control(mock.raw,"Preview things within 7 feet.").has("error"),"distance unit rejection")
	var before=mock.calls.size()
	for invalid in ["", "x".repeat(1025),"one\ntwo"]:expect((await FocusEnglish.translate(mock,invalid)).has("error"),"invalid prompt")
	expect(mock.calls.size()==before,"invalid requests never leave the editor")
	mock.queue_free()
	var args=OS.get_cmdline_user_args()
	if args.size()>=2 and args[0]=="--live":
		var model=Model.new()
		root.add_child(model)
		for entry in LIVE:
			var reply=await FocusEnglish.translate(model,entry[0],args[1])
			print("Live editor · ",entry[0]," → ",reply)
			expect(reply=={"ops":[{"kind":entry[1],"value":entry[2]}]},"live request "+entry[0])
		model.queue_free()
	await process_frame
	print("Editor controls · %d checks, %d failures"%[checks,errors])
	quit(int(errors>0))
