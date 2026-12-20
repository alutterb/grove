@tool
extends RefCounted
## Advisory analysis in world space. A spawn high above the ground can be deliberate.
const Levels=preload("res://runtime/levels.gd")
const Terrain=preload("res://runtime/terrain.gd")
const Settings=preload("res://runtime/settings.gd")
const Altitude=preload("res://runtime/altitude.gd")
const CELL=16.0

static func _tile(p:Vector2)->Vector2i:
	return Vector2i((p/CELL).floor())

static func warnings(w:Dictionary)->PackedStringArray:
	var out=PackedStringArray()
	var cells={}
	var arrivals=[["Start",w.start,w.spawn,w.get("spawn_elevation")]]
	var active=w.has("spawn_elevation")
	for actor in w.get("actors",{}).values():
		if not Altitude.vertical(actor):continue
		active=true
		arrivals.append([actor.name+" start",actor.zone,actor.pos,actor.get("elevation")])
	for p in w.props.values():
		if p.kind=="portal":
			arrivals.append([p.name+" arrival",p.to,p.get("arrival",[0,0]),p.get("arrival_elevation")])
			active=active or p.has("arrival_elevation")
		if p.kind!="level": continue
		active=true
		if not cells.has(p.zone):cells[p.zone]={}
		var c=Vector2(p.pos[0],p.pos[1])
		var r=Vector2.ONE*(Levels.radius(p)+0.35)
		var lo=_tile(c-r)
		var hi=_tile(c+r)
		for x in range(lo.x,hi.x+1):
			for z in range(lo.y,hi.y+1):
				var key=Vector2i(x,z)
				if not cells[p.zone].has(key): cells[p.zone][key]=[]
				cells[p.zone][key].append(p)
	if not active:return out
	var extent=Settings.extent(w)
	for a in arrivals:
		var at=Vector2(a[2][0],a[2][1])
		var ground=Terrain.height(w.zones[a[1]],at,extent)
		var y=ground if a[3]==null else a[3]
		var below=ground
		var ceiling=INF
		var blocked=""
		for p in cells.get(a[1],{}).get(_tile(at),[]):
			var h=Levels.height_at(p,at)
			var spec=p.level
			if is_finite(h):
				var surfaces=[h]
				if spec.shape in Levels.ENCLOSED and spec.get("roof",true):surfaces.append(h+spec.rise)
				for top in surfaces:
					if top<=y+0.04:below=maxf(below,top)
					else:ceiling=minf(ceiling,top-Levels.SLAB)
			if spec.shape in Levels.SLOPES or y>=p.elevation+spec.rise-0.02 or y+1.82<=p.elevation: continue
			if spec.shape not in Levels.ENCLOSED and y>=p.elevation+1.15:continue
			for b in Levels.walls(p):
				var d=(at-Vector2(b.pos[0],b.pos[1])).rotated(deg_to_rad(b.yaw)).abs()
				if (d-Vector2(b.size[0],b.size[1])*0.5).max(Vector2.ZERO).length()<0.29:
					blocked=p.name
					break
		var label="%s at %.2f m"%[a[0],y]
		var tolerance=0.08 if a[0].ends_with(" start") else 0.15
		if ground>y+0.04:out.append(label+" is below terrain.")
		elif blocked:out.append(label+" intersects a wall or railing of "+blocked+".")
		elif ceiling-y<1.82:out.append(label+" lacks clear headroom.")
		elif y-below>tolerance:out.append(label+" drops %.2f m to the nearest support."%(y-below))
		if out.size()>=64:break
	return out
