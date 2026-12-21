@tool
extends RefCounted
## A small structured adapter for one optional design pattern. Output contains
## no executable syntax. Its records use the same world, goals and player.
const PROMPT = """Plan a trail through places in travel order with an object to activate at each stop. Return a JSON object like this one.
{"title":"game name","goal":"goal name","places":[{"name":"place name","style":"oasis","object":"object name","kind":"box","color":"#277dff"}]}
Request: """

static func layout(doc:Dictionary) -> Dictionary:
	if not doc.get("places") is Array:
		return {"error":"Expected an ordered list of places."}
	var steps = []
	var zones = [{"op":"project","value":{"title":doc.get("title","Trail"),"start":"main","spawn":[0,7]}}]
	var objects = []
	for i in doc.places.size():
		var place = doc.places[i]
		if not place is Dictionary: return {"error":"Expected a place record."}
		var zone = "main" if i==0 else "stop_"+str(i+1)
		var id = "marker_"+str(i+1)
		var fields = place.duplicate()
		var marker = {"name":place.get("object",id),"zone":zone,"pos":[-1.5,1],"kind":place.get("kind","box")}
		if place.has("color"): marker.color=place.color
		for key in ["object","kind","color"]: fields.erase(key)
		zones.append({"op":"patch" if i==0 else "put","table":"zones","id":zone,"value":fields})
		objects.append({"op":"put","table":"props","id":id,"value":marker})
		steps.append({"on":"interact","target":id,"label":"Use "+str(marker.name)+" in "+str(place.get("name",zone))})
	var goal = doc.get("goal","Trail")
	var objective = {"name":goal,"description":goal,"steps":steps}
	return {"zones":zones,"objects":objects,"goal":{"op":"put","table":"goals","id":"trail","value":objective}}
