extends SceneTree
## Compare authoring through both editor modes with explicitly written edits.
const W=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Series=preload("res://addons/grove/series.gd")
const Brief=preload("res://addons/grove/brief.gd")
const LIST="""For each name in Aspen, Willow, Orchid:
    Add an actor named {name} at ({n}, 2).
    Add a line named Greeting{n} for {name}: "Welcome, {name}. Room {n} is open."
    Add a choice "Go on." to dialogue.greeting{n} then set visited{n} true.
End repeat."""
const LINE="""For each number from 1 to 4:
    Create an empty scene named Room{n}.
    Add a sign named Marker{n} at (-2, 3).
    Set the text of props.marker{n} to "Room {n}."
End repeat.
Add a portal named Begin in Main at (0, 0) to zones.room1 at (0, 7).
For each number from 2 to 4:
    Add a portal named Door{n} in zones.room{previous} at (0, 0) to zones.room{n} at (0, 7).
    Add a portal named Back{n} in zones.room{n} at (0, 10) to zones.room{previous} at (0, -3).
End repeat."""
var checks=0
var failures=0
func check(ok:bool,why:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED ",why)
	return ok

func reject(text:String):
	var source=W.blank()
	var literal=W.encode(source)
	var result=English.plan(text,source)
	check(result.has("error") and not result.has("ops") and W.encode(source)==literal,"English rejects "+text.left(66))
	var brief=Brief.compile(text,source)
	check(brief.has("error") and not brief.has("world") and not brief.has("plan") and W.encode(source)==literal,"Brief rejects "+text.left(66))

func build(text:String)->Dictionary:
	var base=W.blank()
	var plan=English.plan(text,base)
	var result=W.apply(base,plan)
	if not check(result.has("world"),"Compiled "+result.get("error","")):return {}
	var brief=Brief.compile(text,base)
	check(brief.get("world")==result.world,"Independent Brief result "+brief.get("error",""))
	check(W.verify(W.parse(W.encode(result.world))).has("world"),"Serializable result")
	check(W.encode(base)==W.encode(W.blank()),"Preview leaves original alone")
	return result.world

func _initialize():
	var ordinary="Set the text of Check to \"For each number from 1 to 2: End repeat. {n}\"."
	check(Series.expand(ordinary)=={"text":ordinary},"Leave ordinary text alone")
	var names=build(LIST)
	if names:
		var i=0
		for name in ["Aspen","Willow","Orchid"]:
			i+=1
			var greeting=names.dialogue["greeting"+str(i)]
			check(greeting.text=="Welcome, %s. Room %d is open."%[name,i],"Quoted punctuation")
			check(greeting.speaker==name.to_lower(),"Speaker identity")
			check(greeting.choices[0].effects.flags["visited"+str(i)],"Distinct consequences")
	var routes=build(LINE)
	if routes:
		check(routes.zones.size()==5 and routes.props.size()==11,"Multiple blocks, one proposal")
		for i in range(2,5):
			var last="room"+str(i-1)
			var next="room"+str(i)
			var door=routes.props["door"+str(i)]
			var back=routes.props["back"+str(i)]
			check(door.zone==last and door.to==next,"Forward route")
			check(back.zone==next and back.to==last,"Return route")
	var quoted=build("""For each name in "Red Peak", “Blue Sea”, O'Neil:
    Add a sign named "{name}" [entry_{index}] at ({n}, 1).
    Set the text of props.entry_{n} to "Gallery of {name}."
End repeat""")
	if quoted:
		check(quoted.props.entry_1.name=="Red Peak" and quoted.props.entry_2.name=="Blue Sea" and quoted.props.entry_3.name=="O'Neil","Preserve display names")
		check(quoted.props.entry_3.text=="Gallery of O'Neil.","Name in quoted line")
	var facts=build("""For each number from 1 to 2:
    Add a sign named Source{n} at ({n}, 2).
    Set the text of props.source{n} to "Harbor {n}".
    Add a sign named Display{n} at ({n}, 4).
    Record fact site{n}: props.source{n}'s place is "Harbor {n}" from props.source{n}.text.
    Use fact site{n} in props.display{n}.text as "Entry {n} at {value}."
End repeat.""")
	if facts:
		check(facts.props.display2.text=="Entry 2 at Harbor 2.","Lore substitution survives")
		check(facts.lore.facts.site1.uses[0].template=="Entry 1 at {value}.","Bindings retain their own placeholders")
	var stepping=Series.expand("For each number from 5 to -1 by 3:\n{index}: {previous} → {n} → {next}\nEnd repeat.").get("text")
	check(stepping=="1: 8 → 5 → 2\n2: 5 → 2 → -1\n3: 2 → -1 → -4","Descending sequence")
	var comments=Series.expand("FoR EACH Number from -2 to 3 BY 2:\r\n# skip me\r\n// skip this too\r\nAdd a rock at ({n}, 0).\r\nend repeat.")
	check(comments.get("text")=="Add a rock at (-2, 0).\nAdd a rock at (0, 0).\nAdd a rock at (2, 0).","Signed range and CRLF")
	for head in ["For each number from 1 to 5 by 0:","For each number from 1 to 5 by -1:","For each number from 1 to 2049:","For each number from 1 to 999999999999999999999:","For each number from 1 to 2", "For each name in A,,C:","For each name in A, B; Disable combat:","For each name in Bad\":","For each name in {n}:","For each name in A. Add a rock:"]:
		reject(head+"\nAdd a lantern named Sun{n}.\nEnd repeat.")
	for bad in ["End repeat.","For each number from 1 to 2:\nAdd a sign named Wall{n}.","For each number from 1 to 2:\n# No instructions\nEnd repeat.", "For each number from 1 to 2:\n"+LIST+"\nEnd repeat.","For each number from 1 to 2:\nAdd a sign named {name}.\nEnd repeat.","For each number from 1 to 1025:\nAdd a sign named Wall{n}.\nColor it blue.\nEnd repeat.","For each number from 1 to 1000:\nSet the theme notes to \""+"x".repeat(180)+"\".\nEnd repeat."]:
		reject(bad)
	var duplicate="Add a sign named Wall2.\nFor each number from 1 to 3:\nAdd a sign named Wall{n}.\nEnd repeat."
	reject(duplicate)
	check("Line 3 · repeat 2" in English.plan(duplicate,W.blank()).get("error",""),"Source line and iteration")
	var short="For each number from 1 to 129:\nAdd a sign named Wall{n}.\nEnd repeat."
	check(Brief.compile(short,W.blank()).has("error"),"Brief sentence limit still applies")
	check(Series.expand("For each name in Red, RED:\n{name}\nEnd repeat.").text=="Red\nRED","Names may repeat")
	check(English.plan(short,W.blank()).get("ops",[]).size()==129,"Longer batch in English")
	var over="For each number from 1 to 700:\nAdd an actor named A{n} at (0, 0).\nAdd a line named B{n} for actors.a{n}: \"Yes.\".\nEnd repeat."
	var failure=English.plan(over,W.blank())
	check(failure.get("ops",[]).size()>2048,"Keep every edit from the series")
	var edge="For each number from 1 to 2048:\nSet the theme notes to \"Season {n}.\".\nEnd repeat."
	check(English.plan(edge,W.blank()).get("ops",[]).size()==2048,"Exact operation limit")
	var source=W.blank()
	var batch="For each number from 1 to 200:\nAdd an empty scene named Pod{n}.\nAdd an actor named Guest{n} at (0,0).\nAdd a line named Coffee{n} for actors.guest{n}: \"Coffee? {n}\".\nAdd a choice \"Yes.\" to dialogue.coffee{n} then set awake{n} true.\nAdd a sign named Ground{n} at (-4,0).\nEnd repeat."
	var draft=English.plan(batch,source)
	check(draft.get("ops",[]).size()==1200,"1,000 instructions produce 1,200 operations")
	var game=W.apply(source,draft)
	if check(game.has("world"),"Full-scale plan applies"):
		for i in range(1,201):
			var id=str(i)
			var w=game.world
			check(w.actors["guest"+id].zone=="pod"+id and w.props["ground"+id].zone=="pod"+id,"Local placement "+id)
			check(w.dialogue["coffee"+id].speaker=="guest"+id and w.dialogue["coffee"+id].choices[0].effects.flags["awake"+id],"Dialogue and flags "+id)
	print("Series · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
