extends "res://tools/endurance.gd"
const REQUEST="For 3 laps repeat talk to Pia, choose 1, use main_to_summit, use Beacon, use summit_to_main. Reload every 2 actions."
var checks=0
var errors=0

func expect(ok:bool,message:String):
	checks+=1
	if not ok:
		errors+=1
		push_error(message)

func _run():
	var world=_read("res://examples/signal_atlas.brief.txt").world
	var before=world.duplicate(true)
	var timed=parse_route(world,REQUEST.replace("3 laps","2 hours"))
	expect(timed.seconds==7200 and not timed.laps,"wall duration")
	for invalid in ["0 laps","25 hours","10001 laps","60 seconds"]:
		expect("error" in parse_route(world,REQUEST.replace("3 laps",invalid)),"invalid duration")
	for invalid in ["use Nowhere","choose 10","move on","use ../world.json"]:
		expect("error" in parse_route(world,REQUEST.replace("talk to Pia",invalid)),"invalid action")
	expect("error" in parse_route(world,REQUEST.replace("2 actions","0 actions")),"interval")
	var outcome=await trial(world,REQUEST)
	expect(outcome.get("passed",false),str(outcome))
	expect(outcome.get("regions")==["main","summit"],"visited both locations")
	expect(outcome.get("meters",0)>30 and outcome.get("ticks",0)>1200,"walked the course")
	expect(outcome.get("laps")==3 and outcome.get("actions")==15 and outcome.get("reloads")==7,"state survives seven reloads")
	expect(game==null and scratch=="" and not pressed and world==before,"no player data, stuck keys or world mutations")
	expect(not _matches({"gold":2},{"gold":1}),"detect different totals")
	expect(not _matches({"flags":{"active":true}},{"flags":{"other":true}}),"different flag IDs")
	expect(_matches([true,1,0.25],[true,1.0,0.25]),"JSON roundtrip")
	var failed_run=await trial(world,"For 1 lap repeat choose 1. Reload every 1 action.")
	expect(not failed_run.get("passed",true) and failed_run.reason.begins_with("No visible"),"missing choice stops trial")
	print("Endurance · %d checks, %d failures · %d reloads in %d ticks, %.2f m"%[checks,errors,outcome.reloads,outcome.ticks,outcome.meters])
	quit(int(errors>0))
