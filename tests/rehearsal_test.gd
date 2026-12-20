extends SceneTree
const Rehearsal=preload("res://addons/grove/rehearsal.gd")
const W=preload("res://addons/grove/workspace.gd")
const E=preload("res://addons/grove/english.gd")
const CAST="""Disable combat, inventory, journal and progression.
Add an empty zone named Garden.
Add an actor named Ada in Main at (-2, 2).
Add a line named Question for Ada: "Plant the seed?"
Add a choice "Yes." to Question if bloom is false then set bloom true -> Question.
Add a choice "No." to Question then set bloom false.
Add variant Thanks to Question when bloom is true: "Spring is here."
Add a portal named Gate in Main at (0, -4) to Garden at (0, 6).
Require bloom is true for Gate.
Add a sign named Tree in Garden at (0, 2).
Set the text of Tree to "A new leaf."
Add a goal named Listen: enter Garden then use Tree.
When Listen is complete set spring true."""
const SPRING="""Rehearse Spring.
Expect locked Gate.
Talk to Ada.
Expect dialogue dialogue.question.
Expect text "Plant the seed?"
Choose "Yes."
Expect variant thanks.
Expect text "Spring is here."
Leave conversation.
Expect flag bloom is true.
Expect unlocked props.gate.
Expect zone Main.
Use Gate.
Expect zone Garden.
Expect goal Listen is incomplete.
Inspect Tree.
Expect text "A new leaf."
Expect goal goals.listen is complete.
Expect flag flags.spring is true."""
const BRANCHES="""For each number from 1 to 200:
Create an empty scene named Bay{n}.
Add an actor named Host{n} at (0, 2).
Add a line named Greeting{n} for actors.host{n}: "Welcome to {n}."
Add a choice "A" to dialogue.greeting{n} then set route{n} true.
Add a choice "B" to dialogue.greeting{n} then set route{n} false.
End repeat.
Add a portal named Launch in Main at (0, -4) to zones.bay1 at (0, 6).
For each number from 1 to 199:
Add a portal named Board{n} in zones.bay{n} at (0, -4) to zones.bay{next} at (0, 6).
Require route{n} is true for props.board{n}.
End repeat."""
const ROUTE="""Rehearse Island chain.
Use Launch.
For each number from 1 to 199:
Expect zone zones.bay{n}.
Expect locked props.board{n}.
Talk to actors.host{n}.
Choose 1.
Expect flag route{n} is true.
Use props.board{n}.
End repeat.
Expect flag route1 is true.
Expect zone Bay200."""
var checks=0
var failures=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED ",label)
	return ok

func build(text:String)->Dictionary:
	var w=W.blank()
	var result=W.apply(w,E.plan(text,w))
	check(result.has("world"),result.get("error","Compiled world"))
	return result.get("world",{})

func passed(text:String,w:Dictionary)->Dictionary:
	var old=W.encode(w)
	var result=Rehearsal.run(text,w)
	check(result.get("passed",false),text.left(36)+" · "+result.get("error",result.get("summary","")))
	check(old==W.encode(w),"Successful rehearsal left authored data untouched")
	return result

func stopped(text:String,w:Dictionary):
	var old=W.encode(w)
	var report=Rehearsal.run("Rehearse failing case.\n"+text,w,1)
	if check(not report.get("passed",true),"Rejected "+text.left(72)):
		check(report.rows.size()==1 and report.rows[0].kind=="error" and report.steps==report.rows[0].step,"Keep first failure even with one row")
		check(report.total==report.steps and report.zone==report.rows[0].zone and report.steps<=report.planned,"Preserve last valid scene")
	check(W.encode(w)==old,"Failure is isolated")

func tiny():
	var w=build(CAST)
	if not w:return
	var spring=passed(SPRING,w)
	if spring.get("passed"):
		check(spring.total==18 and spring.steps==18 and not spring.truncated and spring.zone=="garden","Final scene and coverage")
		check(spring.rows[2].key=="dialogue.question" and spring.rows[-1].key=="flags.spring","Stable row destinations")
		check(spring.rows[9].zone=="main","Unlock check kept the player outside")
	passed("Rehearse Winter.\nTalk to actors.ada.\nChoose 2.\nExpect flag bloom is false.\nExpect locked Gate.",w)
	for task in ["Talk to Ada.\nUse Gate.","Talk to Ada.\nChoose 1.\nChoose 1.","Use Gate.","Expect unlocked Gate.","Talk to Ada.\nChoose 1.\nLeave conversation.\nExpect locked Gate.","Expect locked Tree.","Expect unlocked Tree.","Expect locked Unknown.","Talk to Ada.\nChoose 5.",'Talk to Ada.\nChoose "Never."',"Choose 1.","Leave conversation.","Expect flag bloom is false.","Expect variant thanks.",'Expect text "Plant the seed?"',"Expect dialogue Question.","Expect goal Listen is complete.","Expect zone Garden.","Talk to Ada.\nExpect dialogue Other.","Talk to Ada.\nExpect variant thanks."]:
		stopped(task,w)
	var old=W.encode(w)
	for bad in ["Talk to Ada.","Rehearse Test.","Rehearse Test.\nTeleport to Garden.","Rehearse Test.\nChoose 0.","Rehearse Test.\nExpect flag bloom is active.","Rehearse Test.\nEnd repeat.","Rehearse Test.\nUse Gate.\nRemove Garden.","Rehearse Test.\nFor each number from 1 to 999999:\nUse Gate.\nEnd repeat."]:
		check(Rehearsal.run(bad,w).has("error") and old==W.encode(w),"Reject invalid syntax without action")
	check(Rehearsal.run(SPRING,w,0).has("error") and Rehearsal.run(SPRING,w,4097).has("error"),"Bound results")
	var translated=build(CAST+"""
Set source language to en.
Set dialogue language to es.
Translate Question into es as "¿Plantamos?"
Translate choice "Yes." of Question into es as "Sí."
Translate variant Thanks of Question into es as "Llegó la primavera." """)
	if translated:
		passed('Rehearse Jardín.\nTalk to Ada.\nExpect text "¿Plantamos?"\nChoose "Sí."\nExpect text "Llegó la primavera."\nExpect flag bloom is true.',translated)
		stopped('Talk to Ada.\nChoose "Yes."',translated)
	var same=build(CAST+"\nAdd an actor named Ada [other] in Main at (3, 3).")
	if same:
		stopped("Talk to Ada.",same)
		passed("Rehearse Unique.\nTalk to actors.ada.\nExpect dialogue Question.",same)

func progress():
	var w=build("""Set the build budget to 4 points.
Add a build named Guide with 2 speech and 2 repair.
Add a key named Pass.
Add a pickup named Ticket at (1, 3) for Pass.
Add a quest named Trip.
Add stage ready to Trip: "Fly away."
Add an actor named Pilot at (-1, 3).
Add a line named Greeting for Pilot: "Pass?"
Add a choice "Fly" to Greeting if have 1 Pass then take 1 Pass and set Trip to ready.""")
	if not w:return
	passed("Rehearse Fly.\nChoose build guide.\nExpect unlocked Ticket.\nCollect Ticket.\nExpect item Pass is 1.\nTalk to Pilot.\nChoose 1.\nExpect item items.pass is 0.\nExpect quest quests.trip is ready.",w)
	stopped("Use Ticket.",w)
	stopped("Choose build guide.\nUse Ticket.\nExpect unlocked Ticket.",w)
	stopped("Choose build guide.\nUse Ticket.\nExpect locked Ticket.",w)
	stopped("Choose build guide.\nTalk to Pilot.\nChoose 1.",w)
	stopped("Choose build guide.\nExpect quest Trip is ready.",w)
	stopped("Choose build guide.\nExpect item Pass is 1.",w)

func chain():
	var w=build(BRANCHES)
	if not w:return
	var result=passed(ROUTE,w)
	if not result.get("passed"):return
	check(result.zone=="bay200" and result.steps==1197 and result.assertions==599,"Full branch coverage")
	check(result.truncated and result.rows.size()==100 and result.rows[0].step==1098 and result.rows[-1].step==1197,"Last visible page")
	var regression=ROUTE.replace("Expect zone Bay200.","Expect zone Bay199.\nUse Launch.")
	var fail=Rehearsal.run(regression,w,3)
	check(not fail.passed and fail.truncated and fail.planned==1198 and fail.steps==1197,"Detect a late failure before a subsequent step")
	check(fail.rows.size()==3 and fail.rows[0].kind=="error" and fail.rows[0].step==1197 and fail.rows[1].step==1195 and fail.rows[2].step==1196,"Retain local context around failure")
	var again=Rehearsal.run(ROUTE,w)
	check(again==result,"Independent runs reproduce the entire result")

func _initialize():
	tiny()
	progress()
	chain()
	print("Rehearsal · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
