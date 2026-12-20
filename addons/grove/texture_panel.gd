@tool
extends VBoxContainer
## The live meter follows the stage camera. The static inventory includes
## off-screen zones and alternate states, and doesn't allocate atlas layers.
const Bake=preload("res://addons/grove/texture_bake.gd")
const PAGE=8
var bar=ProgressBar.new()
var usage:Label
var counts:Label
var pressure:Label
var stage
var elapsed=0.0

func setup(desk):
	hide()
	stage=desk.stage
	add_theme_constant_override("separation",5)
	usage=desk._label(self,"",desk.TEXT,17,true)
	bar.show_percentage=false
	bar.custom_minimum_size.y=7
	bar.add_theme_stylebox_override("background",desk._skin(desk.LINE,3,0,0))
	bar.add_theme_stylebox_override("fill",desk._skin(desk.MINT,3,0,0))
	add_child(bar)
	counts=desk._label(self,"",desk.MINT,12,true)
	pressure=desk._label(self,"",desk.AMBER,12,true)

func _process(delta):
	if not is_visible_in_tree(): return
	elapsed+=delta
	if elapsed>=0.10: refresh()

func refresh():
	elapsed=0.0
	if not stage.textures:
		hide()
		return
	var stat=stage.textures.stats()
	bar.max_value=stat.budget_bytes
	bar.value=stat.resident_bytes
	usage.text="%.1f / %d KiB"%[stat.resident_bytes/1024.0,stat.budget_bytes/1024]
	counts.text="%d props   ·   %d / %d slots   ·   %d waiting"%[stat.bound,stat.resident,stat.capacity,stat.pending]
	pressure.visible=stat.denied>0 or stat.errors>0
	pressure.text=("%d over budget   ·   %d errors"%[stat.denied,stat.errors])
	pressure.tooltip_text=stat.last_error

func display(desk,w:Dictionary,offset:int):
	if desk.pending: desk._link("Back to changes","changes")
	var tiles=Bake.inventory(w)
	var cfg=Bake.Settings.config(w)
	var refs=0
	var all_bytes=0
	for row in tiles.values():
		refs+=row.users.size()
		all_bytes+=Bake.Tile.bytes(row.size)
	if w.has("textures"):
		show()
		refresh()
		desk._text("Camera radius   %s m"%cfg.radius,desk.SOFT,13)
		desk._text("%d px cap   ·   %d layers per atlas"%[cfg.size,cfg.layers],desk.TEXT,13)
		desk._text("%s   ·   %d upload%s per frame"%[cfg.compression.to_upper(),cfg.uploads,"" if cfg.uploads==1 else "s"],desk.TEXT,13,2)
	else:
		desk._text("Streaming off",desk.AMBER,17)
		desk._text("Enter “Enable texture streaming.” to share layers across objects. Estimates below use the default settings.",desk.SOFT,13,2)
	desk._text("PROJECT   /   ALL STATES",desk.MINT,12)
	desk._text("%d unique tiles   ·   %d uses"%[tiles.size(),refs],desk.TEXT,16)
	desk._text("%s if all tiles were loaded"%desk._page_size(all_bytes),desk.SOFT,12,2)
	var keys=tiles.keys()
	keys.sort()
	var end=mini(offset+PAGE,keys.size())
	if offset>0: desk._link("Previous tiles",{"texture_offset":offset-PAGE})
	for key in keys.slice(offset,end):
		var row=tiles[key]
		# Independent small swatches, never read VRAM on the editor thread.
		var swatch=Bake.Finish.images(row.spec,32).albedo
		desk.info.add_image(ImageTexture.create_from_image(swatch),32,32,Color.WHITE,INLINE_ALIGNMENT_CENTER,Rect2(),null,false,row.spec.pattern.capitalize())
		desk._text("   %s   ·   %d px   × %d"%[row.spec.pattern.capitalize(),row.size,row.users.size()],desk.TEXT,13)
		for id in row.users.slice(0,3):
			desk._link("    "+w.props[id].name,{"table":"props","id":id})
		if row.users.size()>3: desk._text("    + %d more"%(row.users.size()-3),desk.SOFT,12)
	if end<tiles.size(): desk._link("More tiles",{"texture_offset":end})
	desk._text("\nThe meter counts both atlas banks, including mipmaps and empty slots. Driver memory and other assets are separate.",desk.SOFT,12,2)
	desk._text("Try “Set the texture budget to 2 MiB.” or “Show texture stats.”",desk.TEXT,13,2)
	desk._link("Back to details","details")
