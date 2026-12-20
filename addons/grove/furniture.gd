@tool
extends RefCounted
## Each item is an editable Grove assembly. Coordinates are in metres.
## Origins sit at the centre of each footprint, with fronts toward +Z.
const Atelier=preload("res://runtime/atelier.gd")
const LOD=preload("res://runtime/lod.gd")
const SIZES={
	"table":Vector3(2,.8,1.1), "chair":Vector3(.58,1,.58),
	"bench":Vector3(1.65,.48,.48), "counter":Vector3(2.8,1.1,.8),
	"stool":Vector3(.46,.73,.46), "fireplace":Vector3(2,2.5,.8),
	"bookshelf":Vector3(1.6,2.1,.46), "bed":Vector3(1.48,1.15,2.2),
	"workbench":Vector3(2,1.5,.9), "cabinet":Vector3(1.2,1.8,.55),
	"rug":Vector3(2.8,.025,1.8), "desk":Vector3(1.6,.8,.8),
	"machine":Vector3(1.2,1.6,.8), "planter":Vector3(.62,1.1,.62),
	"sofa":Vector3(2.1,.92,.85)
}

# These helpers emit ordinary, named assembly parts. Games only need the
# existing Atelier runtime, even after editing individual parts or materials.
class Model:
	var parts=[]
	# Body, trim, accent, dark and light. Share walnut and honey oak across
	# pieces, with separate channels for hardware and upholstery.
	var palette=["a9663e","67392c","d8994f","35252a","ffd488"]

	func box(label:String,channel:String,at:Array,size:Array,bevel:=0.0,options:Dictionary={}):
		var p={"name":label,"shape":"box","channel":channel,"at":at,"size":size}
		if bevel>0:p.bevel=bevel
		p.merge(options)
		parts.append(p)

	func rod(label:String,channel:String,start:Array,end:Array,radius:float,options:Dictionary={}):
		var p={"name":label,"shape":"rod","channel":channel,"start":start,"end":end,"radius":radius}
		p.merge(options)
		parts.append(p)

	func ring(label:String,channel:String,at:Array,axis:String,radius:float,tube:float):
		parts.append({"name":label,"shape":"ring","channel":channel,"at":at,
				"axis":axis,"radius":radius,"tube":tube,"detail":1})

static func make(kind:String)->Dictionary:
	if not SIZES.has(kind):return {}
	var model=Model.new()
	match kind:
		"table":_trestle(model,false)
		"bench":_trestle(model,true)
		"chair":_chair(model)
		"counter":_counter(model)
		"stool":_stool(model)
		"fireplace":_fireplace(model)
		"bookshelf":_bookshelf(model)
		"bed":_bed(model)
		"workbench":_workbench(model)
		"cabinet":_cabinet(model)
		"rug":_rug(model)
		"desk":_desk(model)
		"machine":_machine(model)
		"planter":_planter(model)
		"sofa":_sofa(model)
	return _item(kind.capitalize(),SIZES[kind],model,kind!="rug")

## A visible starting point for a requested item without a local recipe.
## Keep its identity while replacing or extending the geometry in the editor.
static func custom(kind:String,size:Vector3=Vector3.ONE)->Dictionary:
	var title=kind.strip_edges().replace("\n"," ").replace("\r"," ").replace("\t"," ")
	if title.is_empty() or not size.is_finite() or size[size.min_axis_index()]<.1 or size[size.max_axis_index()]>12:return {}
	var model=Model.new()
	model.palette=["8da6b5","516372","eda54a","314050","e3f0f3"]
	model.box("Body","body",[0,.5,0],[1,1,1],.035)
	return _item(title.left(66)+" (placeholder)",size,model)

static func _item(title:String,dims:Vector3,model:Model,solid:=true)->Dictionary:
	var mesh=Atelier.recipe("assembly",0,"dune")
	mesh.design={"title":title,"parts":model.parts}
	mesh.inks={}
	for i in Atelier.CHANNELS.size():
		mesh.inks[Atelier.CHANNELS[i]]="#"+model.palette[i]
	var item={"kind":"box","mesh":mesh,"color":"#ffffff","lod":LOD.DEFAULT.duplicate()}
	if not solid:
		# Atelier's minimum axis is 10 cm. Keep the pile 25 mm high in world space.
		dims*=4.0
		item.scale=.25
		item.solid=false
	else:
		mesh.collision={"mode":"fitted","level":0}
	mesh.size=[dims.x,dims.y,dims.z]
	return item

static func _row(n:int,step:Array,detail:=0)->Dictionary:
	var options={"copies":n,"step":step}
	if detail:options.detail=detail
	return options

static func _trestle(m:Model,bench:bool):
	var d:Vector3=SIZES["bench" if bench else "table"]
	var x=d.x*.34
	var n=2 if bench else 4
	var pitch=d.z/n
	m.box("Planks","body",[0,d.y-.045,(1-n)*pitch*.5],[d.x,.09,pitch-.004],.012,_row(n,[0,0,pitch]))
	m.box("Feet","trim",[-x,.05,0],[.19,.1,d.z*.87],.016,_row(2,[2*x,0,0]))
	m.box("Uprights","body",[-x,d.y*.5,0],[.14,d.y-.16,d.z*.31],.012,_row(2,[2*x,0,0]))
	m.box("Caps","trim",[-x,d.y-.135,0],[.2,.09,d.z*.87],.01,_row(2,[2*x,0,0]))
	m.box("Stretcher","trim",[0,d.y*.42,0],[2*x+.28,.09,.1],.009)
	m.box("Wedges","accent",[-x-.103,d.y*.42,0],[.036,.18,.06],.006,_row(2,[2*x+.206,0,0],1))
	for side in [-1,1]:
		m.box("Left pegs" if side<0 else "Right pegs","dark",[side*x,d.y,(1-n)*pitch*.5],[.03,.004,.03],0,_row(n,[0,0,pitch],2))

static func _chair(m:Model):
	m.palette=["ac6636","63352a","246865","322328","ffc867"]
	m.box("Seat","body",[0,.42,0],[.58,.08,.58],.018)
	m.box("Cushion","accent",[0,.478,.032],[.5,.064,.47],.026,{"detail":1})
	m.box("Front legs","trim",[-.215,.2,.215],[.075,.4,.075],.009,_row(2,[.43,0,0]))
	m.box("Rear posts","trim",[-.215,.5,-.23],[.075,1,.075],.009,_row(2,[.43,0,0]))
	m.box("Crest","body",[0,.907,-.23],[.56,.144,.091],.02)
	m.box("Slats","body",[-.126,.651,-.23],[.072,.39,.055],.008,_row(3,[.126,0,0]))
	m.box("Stretchers","body",[-.215,.155,0],[.04,.045,.43],.006,_row(2,[.43,0,0],1))
	m.box("Inlay","light",[0,.908,-.23],[.075,.075,.097],.004,{"rotate":[0,0,45],"detail":2})

static func _counter(m:Model):
	m.box("Carcass","trim",[0,.52,-.04],[2.59,.94,.6],.017)
	m.box("Plinth","dark",[0,.075,-.04],[2.68,.15,.66],.013)
	m.box("Raised panels","body",[-.84,.56,.269],[.75,.69,.04],.017,_row(3,[.84,0,0]))
	m.box("Panel fields","trim",[-.84,.56,.289],[.61,.55,.026],.011,_row(3,[.84,0,0],1))
	m.box("Brass lozenges","accent",[-.84,.56,.304],[.19,.19,.03],.01,
		{"rotate":[0,0,45],"detail":1,"copies":3,"step":[.84,0,0]})
	m.box("Cornice","accent",[0,.97,-.04],[2.67,.056,.68],.01)
	m.box("Bar top","body",[0,1.046,0],[2.8,.108,.8],.023)
	m.box("Rail brackets","dark",[-1.17,.174,.32],[.05,.06,.138],.006,_row(3,[1.17,0,0],1))
	m.rod("Foot rail","accent",[-1.31,.196,.37],[1.31,.196,.37],.024,{"detail":1})

static func _stool(m:Model):
	m.rod("Seat","body",[0,.635,0],[0,.73,0],.23)
	m.rod("Apron","trim",[0,.585,0],[0,.64,0],.173)
	m.rod("Legs","trim",[.141,.005,.141],[.093,.61,.093],.032,
		{"tip":.043,"copies":4,"orbit":{"axis":"y","at":[0,0,0]}})
	m.ring("Foot rail","accent",[0,.197,0],"y",.177,.017)
	m.rod("Seat inlay","accent",[0,.729,0],[0,.732,0],.17,{"detail":2})

static func _fireplace(m:Model):
	m.palette=["9e9387","625555","fa6028","30262c","ffca49"]
	m.box("Hearth","trim",[0,.09,0],[2,.18,.8],.022)
	m.box("Firebox","dark",[0,.744,-.285],[1.53,1.146,.206])
	m.box("Piers","trim",[-.731,.745,-.079],[.315,1.15,.578],.008,_row(2,[1.462,0,0]))
	m.box("Left masonry","body",[-.734,.325,-.075],[.36,.278,.65],.02,_row(4,[0,.286,0]))
	m.box("Right masonry","body",[.734,.325,-.075],[.36,.278,.65],.02,_row(4,[0,.286,0]))
	m.box("Lintel","body",[0,1.426,-.066],[1.84,.216,.64],.024)
	m.box("Keystone","trim",[0,1.427,.24],[.263,.316,.092],.017,{"detail":1})
	m.box("Mantel","trim",[0,1.585,-.05],[2,.136,.7],.023)
	m.box("Chimney","body",[0,2.028,-.16],[1.08,.816,.477],.022)
	m.box("Courses","trim",[0,1.858,-.158],[1.088,.018,.483],0,_row(3,[0,.214,0],1))
	m.box("Flue cap","trim",[0,2.435,-.15],[1.22,.13,.5],.015)
	m.rod("Back log","trim",[-.46,.26,.088],[.37,.265,-.028],.083,{"detail":1})
	m.rod("Front log","dark",[-.36,.268,.102],[.453,.279,.23],.082,{"detail":1})
	m.rod("Blaze","accent",[-.07,.27,.033],[.055,1.027,.024],.232,{"tip":.008})
	m.rod("Left flame","accent",[-.133,.318,.017],[-.34,.778,.05],.15,{"tip":.004,"detail":1})
	m.rod("Right flame","accent",[.157,.31,.066],[.323,.714,.103],.126,{"tip":.004,"detail":1})
	m.rod("Heart","light",[.018,.31,.176],[-.085,.763,.178],.139,{"tip":.008})
	m.rod("Tongue","light",[.139,.327,.176],[.232,.596,.177],.071,{"tip":.005,"detail":1})
	m.box("Embers","light",[.148,.825,.097],[.031,.031,.031],0,{"rotate":[0,0,35],"detail":2,
		"copies":3,"step":[.08,.103,-.035]})

static func _case(m:Model,w:float,h:float,d:float):
	m.box("Backing","dark",[0,h*.5,.037-d*.5],[w-.19,h-.15,.065])
	m.box("Stiles","trim",[(.17-w)*.5,h*.5,0],[.108,h-.08,d-.055],.01,_row(2,[w-.17,0,0]))
	m.box("Base","body",[0,.076,0],[w,.152,d],.015)
	m.box("Crown","body",[0,h-.056,0],[w,.112,d],.016)

static func _bookshelf(m:Model):
	m.palette=["955431","65372a","318283","382a31","eab866"]
	_case(m,1.6,2.1,.46)
	m.box("Shelves","body",[0,.587,0],[1.333,.05,.417],.006,_row(3,[0,.46,0]))
	for tier in 4:
		var label=str(tier+1)
		var y=.152+.46*tier
		var side=1 if tier%2==0 else -1
		m.box("Volumes "+label,"accent",[side*-.598,y+.167,.027],[.102,.334,.29],0,_row(4,[side*.107,0,0],1))
		m.box("Gilding "+label,"light",[side*-.438,y+.266,.173],[.421,.016,.008],0,{"detail":2})
		m.box("Folios "+label,"body",[side*-.102,y+.193,.012],[.202,.386,.284],.008,{"detail":1})
		m.box("Bindings "+label,"light",[side*.068,y+.143,.04],[.091,.286,.253],0,_row(2,[side*.1,0,0],1))
		m.box("Stack "+label,"trim",[side*.43,y+.048,.025],[.382,.096,.264],0,_row(2+tier%2,[0,.097,0],1))
		m.box("Pages "+label,"light",[side*.43,y+.048,.158],[.36,.058,.009],0,_row(2+tier%2,[0,.097,0],2))

static func _cabinet(m:Model):
	_case(m,1.2,1.8,.55)
	m.box("Doors","body",[-.229,.92,.196],[.445,1.52,.086],.01,_row(2,[.458,0,0]))
	m.box("Raised panels","trim",[-.229,.963,.241],[.354,1.268,.047],.014,_row(2,[.458,0,0],1))
	m.box("Inserts","body",[-.229,.963,.266],[.295,1.201,.014],.007,_row(2,[.458,0,0],1))
	m.rod("Handles","accent",[-.064,.803,.263],[-.064,1.067,.263],.019,_row(2,[.128,0,0],1))
	m.box("Hinges","dark",[-.46,.355,.238],[.1,.057,.033],.006,_row(2,[.92,0,0],2))
	m.box("Top hinges","dark",[-.46,1.497,.238],[.1,.057,.033],.006,_row(2,[.92,0,0],2))

static func _bed(m:Model):
	m.palette=["3a7b79","76452f","d79c51","423037","f7e5c9"]
	m.box("Rails","trim",[0,.282,0],[1.39,.202,2.095],.026)
	m.box("Headboard","trim",[0,.655,-1.02],[1.366,.774,.118],.023)
	m.box("Headboard inset","body",[0,.808,-.952],[1.17,.316,.02],.008,{"detail":1})
	m.box("Head posts","trim",[-.664,.552,-1.025],[.144,1.104,.15],.015,_row(2,[1.328,0,0]))
	m.box("Post caps","accent",[-.664,1.11,-1.025],[.15,.08,.162],.009,_row(2,[1.328,0,0]))
	m.box("Foot posts","trim",[-.664,.258,1.023],[.144,.516,.15],.014,_row(2,[1.328,0,0]))
	m.box("Mattress","light",[0,.46,-.012],[1.293,.196,1.924],.058)
	m.box("Pillows","light",[-.316,.619,-.717],[.592,.178,.4],.078,_row(2,[.632,0,0]))
	m.box("Quilt","body",[0,.519,.269],[1.347,.177,1.42],.053)
	m.box("Cuff","light",[0,.579,-.36],[1.373,.112,.187],.03,{"detail":1})
	m.box("Bands","accent",[0,.594,.707],[1.34,.05,.049],.008,_row(2,[0,0,.081],1))
	m.box("Motifs","accent",[-.46,.607,.224],[.125,.008,.125],0,
		{"rotate":[0,45,0],"detail":2,"copies":5,"step":[.23,0,0]})

static func _workbench(m:Model):
	m.palette=["c98849","334856","ee6031","232931","d3d9cd"]
	m.box("Legs","trim",[-.83,.416,0],[.124,.832,.754],.018,_row(2,[1.66,0,0]))
	m.box("Shelf","trim",[0,.193,-.026],[1.744,.06,.666],.01)
	m.box("Top","body",[0,.847,0],[2,.106,.9],.016)
	m.box("Backboard","trim",[0,1.196,-.389],[1.87,.608,.067],.016)
	m.box("Rail","light",[0,1.339,-.331],[1.74,.041,.056],.006,{"detail":1})
	m.box("Tool handles","accent",[-.637,1.136,-.288],[.051,.297,.043],.01,_row(4,[.163,0,0],1))
	m.box("Tool heads","light",[-.637,1.29,-.293],[.11,.122,.064],.009,_row(4,[.163,0,0],1))
	m.box("Parts bins","dark",[.191,1.136,-.271],[.207,.165,.196],.018,_row(3,[.249,0,0],1))
	m.box("Labels","light",[.191,1.16,-.17],[.08,.042,.012],0,_row(3,[.249,0,0],2))
	m.box("Vise","accent",[-.703,.943,.183],[.24,.118,.308],.012,{"detail":1})
	m.box("Jaws","trim",[-.703,1.032,.085],[.239,.084,.052],.007,_row(2,[0,0,.154],1))

static func _desk(m:Model):
	m.box("Desktop","body",[0,.763,0],[1.6,.074,.8],.016)
	m.box("Back apron","trim",[0,.612,-.301],[1.395,.255,.076],.008)
	m.box("Legs","trim",[-.69,.369,-.294],[.081,.738,.077],.008,_row(2,[0,0,.588]))
	m.box("Pedestal","trim",[.487,.369,0],[.501,.738,.682],.014)
	m.box("Drawers","body",[.487,.178,.356],[.446,.188,.059],.012,_row(3,[0,.21,0]))
	m.box("Pulls","accent",[.487,.199,.39],[.159,.035,.039],.008,_row(3,[0,.21,0],1))
	m.box("Writing pad","dark",[-.248,.803,.058],[.757,.01,.481],.004,{"detail":1})
	m.box("Pad corners","accent",[-.591,.81,.28],[.068,.004,.031],0,_row(2,[.686,0,0],2))

static func _rug(m:Model):
	m.palette=["a04537","542938","eda54a","352636","ffdfac"]
	m.box("Backing","trim",[0,.008,0],[2.679,.016,1.8])
	m.box("Field","body",[0,.016,0],[2.421,.006,1.55])
	m.box("Medallion","accent",[0,.02,0],[.943,.002,.943],0,{"rotate":[0,45,0]})
	m.box("Centre","trim",[0,.022,0],[.773,.002,.773],0,{"rotate":[0,45,0],"detail":1})
	m.box("Diamonds","light",[-.859,.024,0],[.316,.002,.316],0,
		{"rotate":[0,45,0],"detail":1,"copies":3,"step":[.859,0,0]})
	for side in [-1,1]:
		var border="Left" if side<0 else "Right"
		m.box(border+" fringe","light",[side*1.362,.008,-.816],[.076,.009,.048],0,_row(17,[0,0,.102],2))
		m.box("Top border" if side<0 else "Bottom border","accent",[0,.017,side*.838],[2.479,.004,.023],0,{"detail":1})
		m.box("Top dots" if side<0 else "Bottom dots","light",[-.99,.02,side*.63],[.058,.003,.058],0,_row(11,[.198,0,0],2))

static func _machine(m:Model):
	m.palette=["548092","294458","f6943d","182935","89f4db"]
	m.box("Housing","body",[0,.846,-.043],[1.127,1.508,.694],.047)
	m.box("Base","trim",[0,.093,-.037],[1.197,.186,.726],.021)
	m.box("Panel","trim",[0,1.241,.309],[.957,.54,.071],.019)
	m.box("Display","dark",[-.142,1.273,.346],[.549,.332,.03],.011,{"detail":1})
	m.box("Gauges","light",[-.318,1.29,.363],[.03,.147,.01],0,_row(6,[.066,0,0],2))
	m.rod("Dial","accent",[.281,1.3,.343],[.281,1.3,.4],.105,{"detail":1})
	m.box("Indicators","light",[.217,1.095,.346],[.039,.039,.028],.006,_row(3,[.065,0,0],1))
	m.box("Lower hatch","dark",[0,.564,.311],[.827,.643,.045],.029)
	m.box("Louvers","trim",[0,.375,.35],[.734,.057,.048],.009,_row(5,[0,.099,0],1))
	m.box("Safety markings","accent",[-.454,.915,.314],[.09,.039,.026],0,_row(8,[.13,0,0],2))
	m.box("Side fins","trim",[-.565,.647,-.264],[.061,.755,.053],.007,_row(5,[0,0,.108],1))
	m.box("Cooling fins","trim",[.565,.647,-.264],[.061,.755,.053],.007,_row(5,[0,0,.108],1))

static func _planter(m:Model):
	m.palette=["438458","c96f48","83b45d","503b37","f5d090"]
	m.rod("Pot","trim",[0,0,0],[0,.391,0],.133,{"tip":.212})
	m.rod("Lip","light",[0,.327,0],[0,.393,0],.226,{"detail":1})
	m.rod("Soil","dark",[0,.388,0],[0,.411,0],.189)
	m.rod("Stems","body",[0,.4,0],[.151,.749,.13],.019,{"copies":4,"orbit":{"axis":"y","at":[0,0,0]}})
	m.rod("Crown","body",[0,.397,0],[0,1.1,0],.078,{"tip":.009})
	m.rod("Outer leaves","body",[.09,.571,.086],[.298,.835,.211],.109,
		{"tip":.004,"copies":4,"orbit":{"axis":"y","at":[0,0,0]}})
	m.rod("Inner leaves","accent",[.041,.569,0],[.195,1.044,0],.085,
		{"tip":.005,"copies":5,"orbit":{"axis":"y","at":[0,0,0]},"detail":1})

static func _sofa(m:Model):
	m.palette=["457d84","25525a","e9a249","3c2a2c","efd7b5"]
	m.box("Front feet","dark",[-.884,.083,.301],[.091,.166,.089],.011,_row(2,[1.768,0,0]))
	m.box("Rear feet","dark",[-.884,.083,-.301],[.091,.166,.089],.011,_row(2,[1.768,0,0]))
	m.box("Base","trim",[0,.237,0],[1.975,.23,.814],.05)
	m.box("Arms","body",[-.918,.441,0],[.264,.451,.85],.06,_row(2,[1.836,0,0]))
	m.box("Seat cushions","body",[-.395,.401,.088],[.779,.215,.669],.05,_row(2,[.79,0,0]))
	m.box("Back","trim",[0,.583,-.297],[1.96,.674,.252],.069)
	m.box("Back cushions","body",[-.392,.687,-.165],[.776,.442,.203],.063,_row(2,[.784,0,0]))
	m.box("Pillow","accent",[-.582,.678,.04],[.341,.329,.164],.048,{"detail":1,"rotate":[-13,0,17]})
	m.box("Bolster","light",[.566,.661,.038],[.343,.329,.152],.049,{"detail":1,"rotate":[-17,0,-21]})
