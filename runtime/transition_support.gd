@tool
extends RefCounted
## The ordinary idle-to-walk crossfade translates a grounded foot between two
## poses. Keep one contact on the last ground point until its partner lands.
## Targets are in skeleton space; the normal floor probes and leg IK run last.
const SETTLE := 0.17
var previous:Dictionary={}
var origin:Dictionary={}
var walking:=false
var active:=false
var timer:=0.0
var leading:="R"

func begin(moving:bool,dt:float,step:float,yaw:float)->bool:
	var start=false
	if moving!=walking:
		active=previous.size()==2
		if active:
			origin=previous.duplicate()
			# The higher foot moves first. A short restart can interrupt settling.
			leading="L" if origin.L.lift>origin.R.lift+0.001 else "R"
			timer=0.0
			start=moving
		walking=moving
	timer+=dt
	# Avoid dragging contacts across teleports or abrupt heading changes.
	if step>0.16 or absf(yaw)>0.28 or (not moving and timer>=SETTLE*2):
		active=false
		start=false
	previous.clear()
	return start

func remember(end:String,sk:Skeleton3D,foot:Transform3D,lift:float):
	previous[end]={"point":sk.to_global(foot.origin),"lift":lift,
		"frame":sk.global_basis.orthonormalized()*foot.basis}

func target(end:String,sk:Skeleton3D,foot:Transform3D,phase:float,stride:float,leg:float,ankle:float)->Transform3D:
	var first=end==leading
	var u:float
	if walking:
		# Transfer weight onto a short step before entering the normal gait.
		u=phase/0.18 if first else (phase-0.18)/0.23
		if first:
			foot.origin.z=stride*(0.5-2.0*phase)
			foot.origin.y=ankle
	else:
		# Lower the free foot first, then bring the planted foot to rest.
		u=timer/SETTLE-(0.0 if first else 1.0)
	var prior:Dictionary=origin[end]
	var start=sk.to_local(prior.point)
	start.y=ankle+prior.lift
	var basis:Basis=sk.global_basis.orthonormalized().inverse()*prior.frame
	var blend=smoothstep(0.06,0.94,u)
	var point=start.lerp(foot.origin,blend)
	var span=start.distance_to(foot.origin)
	var lift=minf(0.057*leg,span*0.52)
	point.y+=lift*sin(PI*clampf(u,0,1))
	return Transform3D(basis.slerp(foot.basis,blend),point)
