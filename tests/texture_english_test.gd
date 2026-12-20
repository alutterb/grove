extends SceneTree
## Author one project policy from either offline entry point. Changes to
## texture residency cannot silently change a finish or a saved game.
const Settings=preload("res://runtime/texture_settings.gd")
const Tile=preload("res://runtime/texture_tile.gd")
const Store=preload("res://addons/grove/workspace.gd")
const English=preload("res://addons/grove/english.gd")
const Brief=preload("res://addons/grove/brief.gd")
const Migration=preload("res://runtime/migration.gd")
const FIXTURE="""Disable combat, inventory, journal and progression.
Enable world partitioning.
Set partition size to 16 meters.
Enable streaming.
Set cell size to 24 meters.
Add a fluted vase named Relay at (0, 1).
Finish Relay with glazed cobalt ceramic.
Set Relay’s finish resolution to 256."""
const LINES=[
	"Enable texture streaming",
	"Set the texture budget to 86 KiB",
	"Set texture resolution to 64 pixels",
	"Use 4 layers per atlas",
	"Stream textures within 8.5 meters",
	"Upload 1 texture per frame",
	"Set texture compression to Zstd",
	"Show texture stats"
]
const EXPECTED={"size":64,"layers":4,"budget_kib":86,"radius":8.5,"uploads":1,"compression":"zstd","monitor":true}
const ALIASES=[
	["size",64,["Set maximum texture resolution to 64 px","Cap texture resolution at 64 pixels","Use 64-pixel textures","Adjust atlas tile size to 64"]],
	["layers",6,["Use 6 layers per texture atlas","Set atlas layers to 6","Set layers per atlas to 6","Pack 6 layers in each atlas","Use 6-layer atlases"]],
	["radius",21.5,["Load textures up to 21.5 metres away","Stream textures within 21.5m of the player","Set the texture streaming radius to 21.5 m","Set texture distance to 21.5"]],
	["uploads",3,["Upload up to 3 textures per frame","Load 3 textures each frame","Limit texture uploads to 3 per frame","Set texture uploads per frame to 3","Set the texture upload limit to 3"]],
	["compression","raw",["Use raw textures","Set texture compression to raw","Set texture compression to off","Disable texture compression","Use uncompressed textures"]],
	["compression","zstd",["Use Zstd texture compression","Enable texture compression","Compress textures with Zstandard","Set texture storage to zstd"]],
	["monitor",true,["Show the texture monitor","Display texture statistics during play","Switch the texture overlay on"]],
	["monitor",false,["Hide texture stats","Disable the texture monitor","Turn the texture overlay off"]],
	["budget_kib",2048,["Set the texture budget to 2 MiB","Cap texture memory at 2048 KiB","Allocate 2 mebibytes for textures","Use a 2-MiB texture budget","Set the texture streaming budget to 2048 KiB"]],
	["budget_kib",512,["Reserve 0.5 MiB for streamed textures","Limit textures to 512KiB","Set atlas memory budget to 512 kibibytes"]],
	["budget_kib",1953,["Set texture budget to 2 MB","Limit texture memory to 2000 KB"]]
]
var checks:=0
var failures:=0

func check(value:bool,detail:String)->bool:
	checks+=1
	if not value:
		printerr("FAILED ",detail)
		failures+=1
	return value

func edit(w:Dictionary,words:String,selection:Dictionary={})->Dictionary:
	return Store.apply(w,English.plan(words,w,selection))

func settings():
	var blank=Store.blank()
	check(Settings.config(blank)==Settings.DEFAULTS,"defaults")
	check(not blank.has("textures"),"no automatic opt-in")
	var copy=Settings.config(blank)
	copy.size=256
	check(Settings.DEFAULTS.size==128,"fresh copy")
	for size in Settings.SIZES:
		var minimum=Settings.minimum_kib(size)
		check(minimum*1024>=Tile.bytes(size) and (minimum-1)*1024<Tile.bytes(size),"tight layer cost %d"%size)
		var cfg={"size":size,"budget_kib":maxi(16,minimum),"layers":16}
		check(Settings.validate(cfg)=="","one layer fits even with a larger page setting")
		cfg.budget_kib-=1
		check(Settings.validate(cfg)!="","not enough room for one layer")
	for key in Settings.RANGES:
		for n in Settings.RANGES[key]:
			var cfg={"size":32}
			cfg[key]=n
			check(Settings.validate(cfg)=="","accept endpoint "+str(cfg))
			cfg[key]=n+(-1 if n==Settings.RANGES[key][0] else 1)
			check(Settings.validate(cfg)!="","reject out-of-range "+str(cfg))
	for cfg in [false,null,[],{"folder":"../"},{"budget_kib":16.9},{"size":32.1},{"monitor":1},{"monitor":"yes"},{"compression":"gzip"},{"compression":true},{"uploads":1.02},{"layers":false},{"radius":INF},{"budget_kib":NAN},{"size":64,"budget_kib":42}]:
		var w=blank.duplicate(true)
		w.textures=cfg
		check(Settings.validate(cfg)!="" and Store.verify(w).has("error"),"reject malformed "+str(cfg))
	var restored=JSON.parse_string(JSON.stringify(EXPECTED))
	check(Settings.validate(restored)=="","JSON numeric round trip")
	var effective=Settings.config({"textures":restored})
	for key in ["size","layers","budget_kib","uploads"]:
		check(effective[key] is int and effective[key]==EXPECTED[key],"normalize "+key)

func commands():
	var blank=Store.blank()
	var one=Brief.compile("Enable texture streaming.",blank)
	if not check(one.has("world"),one.get("error","opt in")):return
	check(one.world.textures=={} and Settings.config(one.world)==Settings.DEFAULTS,"empty means defaults")
	check(not Brief.is_blank(one.world),"settings count as an edit")
	check(one.tasks.size()==1 and one.tasks[0].role=="atlas","separate texture policy role")
	check(edit(blank,"Hide texture stats.").has("error"),"hiding cannot enable streaming")
	var setup=edit(blank,FIXTURE)
	if not check(setup.has("world"),setup.get("error","fixture")):return
	var w=setup.world
	var before=w.duplicate(true)
	var scope={"table":"props","id":"relay"}
	var target=w.duplicate(true)
	target.textures=EXPECTED
	var english=edit(w,"\n".join(LINES),scope)
	var brief=Brief.compile(". ".join(LINES)+".",w,scope)
	if not check(english.get("world")==target,english.get("error","English batch")):return
	check(brief.get("world")==target,brief.get("error","Brief batch"))
	check(w==before and not w.has("textures"),"proposals leave the original intact")
	check(Migration.fingerprint(w)==Migration.fingerprint(target),"texture residency preserves saves")
	check(edit(target,"Disable texture streaming").get("world")==w,"opt out without changing geometry, finish, storage or cells")
	check(Brief.compile("Stop streaming textures.",target).get("world")==w,"opt out through Brief")
	check(edit(target,"Disable texture streaming.\nUse raw textures.").get("world",{}).get("textures")=={"compression":"raw"},"reset before re-enabling")
	check(edit(target,"Turn texture streaming on").get("world")==target,"preserve enabled settings")
	check(edit(target,"Set texture resolution to 256 px\nSet texture budget to 1 MiB").has("world"),"increase resolution before budget")
	check(edit(target,"Set texture resolution to 256 px").has("error"),"reject incomplete batch")
	for group in ALIASES:
		var expected=one.world.duplicate(true)
		expected.textures[group[0]]=group[1]
		for phrase in group[2]:
			var a=edit(one.world,phrase)
			var b=Brief.compile(phrase+".",one.world)
			check(a.get("world")==expected,"English "+phrase+" "+a.get("error",""))
			check(b.get("world")==expected,"Brief "+phrase+" "+b.get("error",""))
	for invalid in ["Set texture budget to 0.1 MiB","Set texture budget to 500","Use 3.5 layers per atlas","Set texture budget to 72 MiB","Set texture resolution to 1024","Upload -2 textures per frame","Upload 0 textures per frame","Use 17 layers per atlas","Set texture compression to /tmp","Stream textures within 3 feet","Set texture radius to -1m","Set texture budget to 7 KiB","Use 000000000000000000001 layers per atlas"]:
		check(edit(w,invalid).has("error"),"reject "+invalid)
	var mixed=edit(target,"Set its finish resolution to 128.\nUse raw textures.",scope)
	check(mixed.has("world") and mixed.world.props.relay.finish.resolution==128 and mixed.world.textures.size==64,"appearance and residency controls are independent")
	var quoted=edit(blank,'Add an actor named Ana at (2, 2).\nMake Ana say "Turn off texture streaming."')
	check(quoted.has("world") and not quoted.world.has("textures"),"quoted dialogue stays dialogue")
	history(target)

func history(target:Dictionary):
	var w=target.duplicate(true)
	w.erase("partition")
	var path="user://texture-authoring-%d-%d.json"%[OS.get_process_id(),Time.get_ticks_usec()]
	var db=Store.new(path)
	if not check(Store.export_world(w,path)=="" and db.open()=="","commit initial scene"):return
	var original=db.world.duplicate(true)
	var proposed=edit(original,"Please turn off texture streaming.")
	if check(proposed.has("world"),proposed.get("error","preview")):
		check(db.commit(proposed.world,db.revision)=="" and not db.world.has("textures"),"apply")
		check(db.travel(true)=="" and db.world==original,"undo")
		check(db.travel(false)=="" and not db.world.has("textures"),"redo")
		check(db.open()=="" and not db.world.has("textures"),"reopen")
	for suffix in ["",".bak"]:
		if FileAccess.file_exists(path+suffix):DirAccess.remove_absolute(path+suffix)

func _init():
	settings()
	commands()
	print("Texture English · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
