@tool
extends RefCounted
## A small structured adapter for one optional design pattern. Output contains
## no executable syntax. Its records use the same world, goals and player.
const Graph = preload("res://addons/grove/graph.gd")
const COLORS = {"blue":"#277dff","red":"#ff4943","teal":"#35e9dc","gold":"#ffb632","green":"#61bd67","violet":"#a783fb","white":"#faffff","yellow":"#ffe067","orange":"#ff8429","purple":"#923ada","pink":"#ff7fa5"}
const PROMPT = """Plan one game from the user description. Return valid JSON only. Design connected places in travel order. Give each place one distinct object to activate. Format:
{"title":"game name","goal":"goal name","places":[{"name":"place name","style":"oasis","object":"object name","kind":"box","color":"blue"}]}
Use your own names. style must be oasis, industrial, desert, or empty. kind must be lantern, sphere, console, tree, sign, tower, rock or antenna. color must be blue, red, teal, gold, violet or white.
Request: """

static func layout(doc:Dictionary,brief:String="") -> Dictionary:
	if doc.size()!=3 or not doc.get("title") is String or not doc.get("goal") is String or not doc.get("places") is Array:
		return {"error":"Trail needs a title, goal and ordered list of places."}
	if doc.places.size()<2 or doc.places.size()>8 or doc.goal.strip_edges()=="" or doc.goal.length()>500:
		return {"error":"Create a trail of two to eight places with one named objective."}
	# A small director can return a perfectly valid but unwanted shape. If
	# the author specified exactly one color + prop pair per place, preserve
	# those pairs in travel order and disclose the correction during review.
	var instructions = []
	var kinds = Graph.KINDS.duplicate()
	kinds.erase("pickup")
	kinds.erase("portal")
	var pairs = RegEx.create_from_string("(?i)\\b("+"|".join(COLORS.keys())+")\\s+("+"|".join(kinds)+")\\b").search_all(brief)
	if pairs.size()==doc.places.size() and not RegEx.create_from_string("(?i)\\b(no|not|without|avoid|instead|except|rather|never|don't)\\b").search(brief):
		instructions = pairs
	var corrections = []
	var names = {}
	var steps = []
	var zones = [{"op":"project","value":{"title":doc.title,"start":"main","spawn":[0,7]}}]
	var objects = []
	for i in doc.places.size():
		var p = doc.places[i]
		if not p is Dictionary or p.size()!=5: return {"error":"Expected five fields per place."}
		for k in ["name","style","object","kind","color"]:
			if not p.get(k) is String or p[k].strip_edges().is_empty() or p[k].length()>100:
				return {"error":"Each place needs a short "+k+"."}
		if p.name.to_lower() in names: return {"error":"Give each place a different name."}
		names[p.name.to_lower()] = true
		var color = p.color.to_lower()
		var kind = p.kind.to_lower()
		var marker = p.object
		if instructions:
			var choice = instructions[i]
			var paint = choice.get_string(1).to_lower()
			var shape = choice.get_string(2).to_lower()
			if color!=paint or kind!=shape:
				corrections.append("Restored your "+paint+" "+shape+" in "+p.name+" in place of the proposed "+color+" "+kind+".")
				marker = choice.get_string(0).capitalize()
				color = paint
				kind = shape
		if kind not in Graph.KINDS or kind in ["portal","pickup"] or not COLORS.has(color):
			return {"error":"Unsupported shape or color. Use a simple prop and a basic color."}
		var zone = "main" if i==0 else "stop_"+str(i+1)
		var id = "marker_"+str(i+1)
		zones.append({"op":"patch" if i==0 else "put","table":"zones","id":zone,"value":{"name":p.name,"style":p.style.to_lower()}})
		objects.append({"op":"put","table":"props","id":id,"value":{"name":marker,"zone":zone,"pos":[-1.5,1],"kind":kind,"color":COLORS[color]}})
		steps.append({"on":"interact","target":id,"label":"Use "+marker+" in "+p.name})
	var objective = {"name":doc.goal if doc.goal.length()<=100 else "Trail","description":doc.goal,"steps":steps}
	return {"corrections":corrections,"zones":zones,"objects":objects,"goal":{"op":"put","table":"goals","id":"trail","value":objective}}

