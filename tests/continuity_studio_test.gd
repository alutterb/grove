extends SceneTree
## Continuity board regression and optional recording against a private project.
const Studio=preload("res://addons/grove/studio.gd")
const Store=preload("res://addons/grove/workspace.gd")
const STORY="""Call the game "The Last Ferry".
Disable combat, inventory, journal and progression.
Set the style of Main to oasis.
Add an industrial zone named Jetty.
Add an oasis zone named Sound.
Start in Main at (0, 7).
Add a blue portal named Dock in Main at (0, -4) to Jetty at (0, 7).
Add a portal named Ship in Jetty at (0, -4) to Sound at (0, 7).
Add a portal named Landing in Sound at (0, -4) to Main at (0, 7).
Add an amber lantern named Port in Main at (-1.7, -3.5).
Add an amber lantern named Starboard in Main at (1.7, -3.5).
Add a sign named Ledger in Main at (0, 1).
Set the text of Ledger to "Ada grew up in Eastport.".
Add an actor named Ada in Main at (-2.3, 0).
Color Ada teal.
Add a line named Greeting for Ada: "Hello."
Add a choice "I need passage." to Greeting then set sailing true.
Require sailing is true for Dock.
Add a sign named Rumor in Jetty at (3.2, 1).
Add a sign named Marker in Jetty at (-2.1, 1).
Add a sign named Return in Sound at (1.4, 1).
Record fact birth: Ada's home is "Eastport" from props.ledger.text on branch dawn from day 1 to day 20.
Use fact birth in dialogue.greeting.text as "I still remember the spring tides in {value}.".
Use fact birth in props.marker.text as "Last ferry to {value}.".
Use fact birth in props.return.text as "Welcome to {value}.".
Use fact birth in props.rumor.text as "She came from {value}.".
Protect props.rumor.text for fact birth because "A false lead in the shipping log.".
Set the text of Rumor to "I saw her arrive from the moon.".
Remember decision ferries about props.ledger, dialogue.greeting: "Keep the tide references after a name change.".
Remember decision tone: "Use quiet, tentative voices."."""
const ONE='Set the text of Ledger to "Ada grew up in Westport.".'
const FIX=ONE+"""
Change fact birth to "Westport".
Confirm source for fact birth.
Repair fact birth.
Confirm decision ferries."""
const CROSSING="""Rehearse the last ferry.
Expect locked Dock.
Talk to Ada.
Expect text "I still remember the spring tides in Westport."
Choose 1.
Expect flag sailing is true.
Use Dock.
Expect scene Jetty.
Use Ship.
Expect scene Sound."""
var screen
var folder="user://continuity-%d-%d"%[OS.get_process_id(),Time.get_ticks_usec()]
var file=folder+"/game.json"
var checks=0
var failures=0
var capture="--capture" in OS.get_cmdline_user_args()
var events={}
var data={}

func _init():run.call_deferred()

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		push_error(label)
	return ok

func hold(label:String,n:int=36):
	events[label]=Engine.get_frames_drawn()
	if capture:print(label," at ",events[label])
	for i in n if capture else 2:await process_frame
	if screen.continuity_board:
		var panel=screen.continuity_board
		check(panel.size.x<=screen.size.x+1 and panel.size.y<=screen.size.y+1,"Fits window "+label)

func run():
	var original=FileAccess.get_sha256(Store.WORLD)
	if not check(DirAccess.make_dir_absolute(folder)==OK,"Private project"):
		quit(1)
		return
	if check(Store.export_world(Store.blank(),file)=="","Start empty"):
		screen=Studio.new()
		screen.db=Store.new(file)
		root.add_child(screen)
		screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
		await exercise()
		screen.free()
		for i in 8:await process_frame
	for suffix in ["",".bak",".tmp"]:
		if FileAccess.file_exists(file+suffix):DirAccess.remove_absolute(file+suffix)
	preload("res://tests/recovery_cleanup.gd").remove(file)
	check(DirAccess.remove_absolute(folder)==OK,"Cleaned project")
	check(original==FileAccess.get_sha256(Store.WORLD),"Original project unchanged")
	data.merge({"checks":checks,"failures":failures,"events":events,"draws":Engine.get_frames_drawn(),"passed":failures==0})
	print("CONTINUITY_UI ",JSON.stringify(data))
	print("Continuity Studio · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

func send(text):
	screen.input.text=text
	await screen._submit()
	return screen.continuity_board

func pick(board,key):
	for i in board.report.get("rows",[]).size():
		if board.report.rows[i].key==key:
			board.buttons_by_id[i].emit_signal("pressed")
			return check(board.selected==i,"Selected "+key)
	return check(false,"Missing "+key+" in "+str(board.report).left(180))

func exercise():
	await hold("blank",25)
	screen._file_command(44)
	if not check(screen.continuity_board and not screen.full_screen.visible,"Open Project menu"):return
	var board=screen.continuity_board
	check(board.buttons.impact.disabled and board.buttons.pending.disabled,"No focus or draft")
	board.run("Rename the project.")
	check(board.report.has("error") and screen.pending.is_empty(),"No edits from review")
	board.dismiss()
	await send(STORY)
	if not check(not screen.pending.is_empty(),"English proposal"):return
	await hold("build")
	screen._accept()
	if not check(screen.db.world.has("memory") and screen.db.world.props.has("ledger"),"Committed story"):return
	var saved=screen.db.revision
	screen._select("props","ledger")
	await hold("harbor")
	board=await send("Recall project memory.")
	if not check(board and board.report.get("total")==2,"Read saved decisions"):return
	check(board.report.rows[0].kind=="current" and board.report.rows[1].kind=="global","Watched and global")
	check(board.jump.disabled,"No invalid memory jump")
	check("ferries" in screen.db.world.memory and screen.db.world.memory.ferries.watch.size()==2,"Both records watched")
	await hold("memory",48)
	board.buttons.impact.emit_signal("pressed")
	if not check(board.report.get("kind")=="impact" and board.indexed.has("props.dock"),"Trace selected object"):return
	data.impact=board.report.total
	await hold("trace",45)
	if not pick(board,"dialogue.greeting"):return
	check(board.path==["props.ledger","facts.birth","dialogue.greeting"],"Trace binding path")
	data.greeting=board.path.duplicate()
	await hold("greeting",45)
	board.trace.emit_signal("pressed")
	check(board.command.text.contains("dialogue.greeting"),"Trace selected result")
	board.go_back.emit_signal("pressed")
	check(board.command.text=="Trace impact of it.","Return to earlier trace")
	if not pick(board,"props.rumor"):return
	check(board.indexed["props.rumor"].protected,"Distinguish protected target")
	await hold("rumor",48)
	board.jump.emit_signal("pressed")
	check(not screen.continuity_board and screen.focus.id=="rumor" and screen.zone=="jetty","Go to record in another zone")
	check(screen.db.revision==saved and not screen.pending,"Read-only inspection")
	screen._select("props","ledger")
	await send(ONE)
	if not check(screen.pending and screen.pending.diff.size()==1,"Change the source"):return
	await hold("pending",38)
	screen._follow("impact")
	board=screen.continuity_board
	if not check(board and board.report.get("kind")=="pending","Inspect before Apply"):return
	if not pick(board,"dialogue.greeting"):return
	check(board.status.text=="DRAFT" and screen.pending.world.dialogue.greeting.text.contains("Eastport"),"No automatic repair")
	await hold("impact",45)
	board.buttons.audit.emit_signal("pressed")
	check(board.report.get("kind")=="audit" and board.report.get("total",0)>0,"Check stale source")
	data.stale=board.report.get("total",0)
	if board.indexed.has("facts.birth"):pick(board,"facts.birth")
	await hold("stale",51)
	board.buttons.memory.emit_signal("pressed")
	check(board.report.rows[0].kind=="changed","Preview shows watched decision change")
	board.dismiss()
	check(screen.pending and screen.db.revision==saved,"Leaving review preserves draft")
	screen._discard()
	check(screen.db.world.props.ledger.text.contains("Eastport"),"Discarded source change")
	screen.input.text=FIX
	await hold("repair",54)
	await screen._submit()
	if not check(screen.pending and screen.pending.world.dialogue.greeting.text.contains("Westport"),"Proposed repair"):return
	screen._follow("impact")
	board=screen.continuity_board
	if not check(board and board.report.get("kind")=="pending","See revised impact"):return
	board.run("Trace impact of props.ledger up to 5 steps.")
	if not pick(board,"dialogue.greeting"):return
	check(screen.db.world.dialogue.greeting.text.contains("Eastport"),"Original remains intact")
	check(screen.pending.world.props.rumor.text==screen.db.world.props.rumor.text,"Rumor preserved")
	await hold("repaired",54)
	board.buttons.memory.emit_signal("pressed")
	check(board.report.rows[0].kind=="current","Explicit confirmation")
	board.buttons.audit.emit_signal("pressed")
	data.review=board.report.total
	check(data.review<data.stale,"Reduced open issues")
	await hold("review",36)
	board.dismiss()
	screen._accept()
	check(screen.db.revision!=saved and not screen.pending,"Accept repaired version")
	screen._select("dialogue","greeting")
	await hold("saved",37)
	screen._history(true)
	check(screen.db.world.dialogue.greeting.text.contains("Eastport"),"Undo entire revision")
	await hold("undo",32)
	screen._history(false)
	check(screen.db.world.dialogue.greeting.text.contains("Westport"),"Redo entire revision")
	await hold("redo",32)
	board=await send(CROSSING)
	if not check(board and board.report.get("kind")=="rehearsal" and board.report.get("passed",false),"Check the revised crossing"):return
	data.steps=board.report.total
	check(board.report.total==9 and not screen.pending,"Rehearsal leaves the editor untouched")
	board.select(5)
	await hold("crossing",56)
	board.dismiss()
	screen._file_command(4)
	screen._input_mode="brief"
	board=await send("Recall project memory.")
	if not check(board and board.report.total==2 and board.report.rows[0].kind=="current","Decision retained after reopen"):return
	await hold("reopen",35)
	board.run("Trace impact of props.ledger up to 5 steps.")
	if not pick(board,"props.dock"):return
	data.dock=board.path.duplicate()
	check(board.path==["props.ledger","facts.birth","dialogue.greeting","flags.sailing","props.dock"],"Flag path")
	await hold("finish",46)
	if capture:return
	var many=[]
	for i in 81:many.append({"key":"flags.signal"+str(i),"depth":1,"via":"props.ledger","reason":"Example"})
	board.run("Paging",{"kind":"impact","rows":many,"title":"Paging","summary":"Page test","total":90,"truncated":true})
	check(board.next.visible and board.prev.disabled and board.buttons_by_id.size()==40,"Paged review")
	board.next.emit_signal("pressed")
	check(board.selected==40 and board.buttons_by_id.size()==40,"Second page")
	board.next.emit_signal("pressed")
	check(board.selected==80 and board.buttons_by_id.size()==1 and board.next.disabled and board.count.text.contains("PARTIAL"),"Tail and clipping")
	board.prev.emit_signal("pressed")
	check(board.selected==40 and not board.prev.disabled,"Back one page")
	board.dismiss()
