extends SceneTree
const Studio=preload("res://addons/grove/studio.gd")
const Store=Studio.Store
const Plan=preload("res://addons/grove/chatgpt_plan.gd")
const P=preload("res://addons/grove/plan_protocol.gd")

class LocalStub:
	extends Studio.Model
	var gemini_key=false
	var venice_key=false
	func _http(url:String,_data:Dictionary={})->Dictionary:
		if url==OLLAMA+"/api/tags":return {"models":[{"name":"offline"},{"name":"remote","remote_host":"r"},{"name":"cloud:latest"},{"name":"switch"},{"name":"oss"}]}
		if url==OLLAMA+"/api/show" and _data.model=="switch":return {"thinking":{"values":[true,false],"default":true}}
		if url==OLLAMA+"/api/show" and _data.model=="oss":return {"thinking":{"values":["low","medium","high"],"default":"medium"}}
		if url==OLLAMA+"/api/show":return {"capabilities":["completion"]}
		if url==BRIDGE+"/api/models":return {"models":["one.gguf","bad.txt"]}
		if url==BRIDGE+"/api/claude/models":return {"models":[
			{"id":"claude-sonnet-5-5","efforts":["low","medium","high","xhigh","max"],"effort":"high"},
			{"id":"claude-opus-5-5","efforts":["low","medium","high","xhigh","max"],"effort":"medium"},
			{"id":"claude-haiku-4-5","efforts":[],"effort":"high"}]}
		if url==BRIDGE+"/api/gemini/models" and not gemini_key:return {"error":"Set GEMINI_API_KEY to a key from Google AI Studio, then restart the bridge."}
		if url==BRIDGE+"/api/gemini/models":return {"models":[
			{"id":"gemini-4-carbon","efforts":["low","medium","high"],"effort":"medium"},
			{"id":"gemini-helium","efforts":["minimal","low","medium","high","xhigh"],"effort":"high"}]}
		if url==BRIDGE+"/api/venice/models" and not venice_key:return {"error":"Set VENICE_API_KEY to a key from venice.ai/settings/api, then restart the bridge."}
		if url==BRIDGE+"/api/venice/models":return {"models":[
			{"id":"deepseek-v4-1-flash-uncensored","label":"DeepSeek V4.1 Flash Uncensored — $0.165 / $0.66 per 1M","efforts":["none","low","high","max"],"effort":"high","vision":true,"context_limit":1000000,"pricing":{"input":0.165,"output":0.66,"cache_input":0.004125}},
			{"id":"z-ai-glm-5-3","label":"GLM 5.3 — $1.75 / $5.50 per 1M","efforts":[],"effort":"","vision":false,"context_limit":200000,"pricing":{"input":1.75,"output":5.5}}]}
		return {"error":"Unexpected request"}

var checks=0
var failures=0
var capture=""
var screen

func levels(board)->Array:
	var out=[]
	for i in board.effort_picker.item_count:out.append(board.effort_picker.get_item_metadata(i))
	return out

func level(board)->String:
	return board.effort_picker.get_item_metadata(board.effort_picker.selected)

func pick(option:OptionButton,value:String):
	for i in option.item_count:
		if option.get_item_metadata(i)==value:
			option.select(i)
			option.item_selected.emit(i)

func _init():run.call_deferred()
func check(ok:bool,name:String):
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",name)
func photo(name:String):
	if capture:
		for i in 5:await process_frame
		await RenderingServer.frame_post_draw
		check(root.get_texture().get_image().save_png(capture.path_join(name+".png"))==OK,"Photo "+name)
func listener():
	var plan=Plan.new()
	var server=TCPServer.new()
	if not check_port(server):return
	var attempt=P.begin(server.get_local_port(),P.host_id())
	var peer=StreamPeerTCP.new()
	var result=peer.connect_to_host("127.0.0.1",attempt.port)
	if result!=OK:
		check(false,"Loopback connection")
		server.stop()
		return
	for i in 80:
		await process_frame
		peer.poll()
		if peer.get_status()==StreamPeerTCP.STATUS_CONNECTED:break
	if peer.get_status()!=StreamPeerTCP.STATUS_CONNECTED:
		check(false,"Loopback listener unavailable")
		server.stop()
		return
	var request="GET /auth/callback?code=unit&client_id=unit_client&state="+attempt.state+" HTTP/1.1\r\nHost: 127.0.0.1:"+str(attempt.port)+"\r\n\r\n"
	peer.put_data(request.to_utf8_buffer())
	var out=await plan._listen(root,server,attempt)
	check(out.get("code")=="unit","Browser loopback receives authorization")
	server.stop()
	peer.disconnect_from_host()
func check_port(server):
	var ok=server.listen(0,"127.0.0.1")==OK and server.get_local_port()>0
	check(ok,"Random callback port")
	return ok

func run():
	var args=OS.get_cmdline_user_args()
	if "--capture" in args:capture=args[args.find("--capture")+1]
	await listener()
	var folder="user://setup-%s-%s"%[OS.get_process_id(),Time.get_ticks_usec()]
	DirAccess.make_dir_recursive_absolute(folder)
	var path=folder+"/game.json"
	check(not Store.export_world(Store.blank(),path),"Blank sky")
	var initial=FileAccess.get_sha256(path)
	screen=Studio.new()
	screen.model.free()
	screen.model=LocalStub.new()
	screen.model.plan_account.registration_path=folder+"/reg.cfg"
	screen.db=Store.new(path)
	root.add_child(screen)
	screen.set_anchors_and_offsets_preset(Control.PRESET_FULL_RECT)
	await process_frame
	screen.input.text="Connect ChatGPT."
	screen._submit()
	var board=screen.get_node("LaunchTools")
	check(board.kind==0 and not board.account.enabled and board.apply_btn.disabled,"No connection by default")
	check(board.leave_btn.text=="Back to editor","AI setup matches the guide exit")
	await photo("connect")
	var entry=board.account.registration()
	board.account._register(entry.host,"unit_a","a".sha256_text())
	board.account._register(entry.host,"unit_b","b".sha256_text())
	board._switch(0)
	check(board.accounts.item_count==3 and board.accounts.get_item_metadata(board.accounts.selected)=="unit_b" and board.accounts.get_item_metadata(2)=="","Choose a stored registration or add another")

	check(board.tabs.slice(0,6).map(func(t):return t.text)==["ChatGPT","Claude","Gemini","Venice","Ollama","GGUF bridge"],"Hosted providers before local models")
	board._switch(1)
	check(board.picker.disabled and board.apply_btn.disabled and not board.effort_picker.visible,"Claude waits for Test connection")
	await board._test()
	check(board.picker.item_count==3 and board.picker.get_item_metadata(board.picker.selected)=="claude-opus-5-5","Claude preselects Opus 5.5")
	check(board.effort_picker.visible and levels(board)==["low","medium","high","xhigh","max"] and level(board)=="medium","Opus 5.5 lists its levels at its default")
	check(board.effort_picker.get_item_text(0)=="Effort: low" and board.effort_picker.tooltip_text,"Effort picker text")
	pick(board.picker,"claude-sonnet-5-5")
	check(board.effort_picker.visible and level(board)=="high","Another model shows its own default")
	pick(board.picker,"claude-haiku-4-5")
	check(not board.effort_picker.visible,"No effort picker for a model without effort control")
	pick(board.picker,"claude-opus-5-5")
	pick(board.effort_picker,"xhigh")
	board._use()
	check(screen._configured_provider()=="claude" and screen.model.api_provider=="claude" and screen.ai_model=="claude-opus-5-5" and not screen._cloud(),"Claude choice")
	check(screen.model.effort=="xhigh" and screen.note.tooltip_text=="AI set to claude-opus-5-5, xhigh effort.","Claude saves the effort with the model")
	check(screen.ai_label.text=="Claude · claude-opus-5-5" and not screen.manage_usage.visible,"Claude label")
	await process_frame
	screen._file_command(55)
	board=screen.get_node("LaunchTools")
	board._switch(1)
	await board._test()
	check(board.picker.get_item_metadata(board.picker.selected)=="claude-opus-5-5" and level(board)=="xhigh","Reopening AI setup keeps the saved effort")
	pick(board.picker,"claude-sonnet-5-5")
	check(level(board)=="high","The saved effort stays with its own model")
	board.close()
	await process_frame
	screen._file_command(55)
	board=screen.get_node("LaunchTools")
	board._switch(2)
	await board._test()
	check(board.apply_btn.disabled and "GEMINI_API_KEY" in board.message.text,"Gemini without a key names the fix")
	screen.model.gemini_key=true
	await board._test()
	check(board.picker.get_item_metadata(board.picker.selected)=="gemini-helium","Gemini preselects its default model")
	check(levels(board)==["minimal","low","medium","high","xhigh"] and level(board)=="high","Gemini Helium lists its thinking levels at high")
	board._use()
	check(screen._configured_provider()=="gemini" and screen.model.api_provider=="gemini" and screen.ai_label.text=="Gemini · gemini-helium","Gemini choice")
	check(screen.model.effort=="high","Gemini saves the default level")
	await process_frame
	screen._file_command(55)
	board=screen.get_node("LaunchTools")
	board._switch(3)
	await board._test()
	check(board.apply_btn.disabled and "VENICE_API_KEY" in board.message.text,"Venice without a key names the fix")
	screen.model.venice_key=true
	await board._test()
	check(board.picker.get_item_metadata(board.picker.selected)=="deepseek-v4-1-flash-uncensored","Venice preselects deepseek-v4-1-flash-uncensored first")
	check("$0.165 / $0.66 per 1M" in board.picker.get_item_text(0),"Venice shows price per million tokens next to the name")
	check(levels(board)==["none","low","high","max"] and level(board)=="high","Venice model lists its effort levels at high")
	pick(board.effort_picker,"low")
	board._use()
	check(screen._configured_provider()=="venice" and screen.model.api_provider=="venice" and screen.ai_model=="deepseek-v4-1-flash-uncensored","Venice choice")
	check(screen.ai_label.text=="Venice · deepseek-v4-1-flash-uncensored" and screen.model.effort=="low" and screen.model.context_limit==1000000,"Venice label, effort and context metadata")
	check(screen.model.supports_free_tools(),"Venice supports native free-making tools")
	await process_frame
	screen._file_command(55)
	board=screen.get_node("LaunchTools")
	board._switch(4)
	await board._test()
	check(board.picker.item_count==3 and board.picker.get_item_text(0)=="offline","Local catalog excludes hosted")
	check(not board.effort_picker.visible,"No effort picker without thinking levels")
	pick(board.picker,"switch")
	check(not board.effort_picker.visible,"On and off thinking is not an effort level")
	pick(board.picker,"oss")
	check(board.effort_picker.visible and levels(board)==["low","medium","high"] and level(board)=="medium","Ollama lists the model's named levels at its default")
	pick(board.effort_picker,"high")
	board._use()
	check(screen._configured_provider()=="ollama" and screen.ai_model=="oss" and not screen._cloud() and screen.ai_label.text=="Ollama · oss","Local choice")
	check(screen.model.api_provider=="" and screen.model.effort=="high","A local choice stops hosted routing and keeps its effort")
	await process_frame
	screen._file_command(55)
	board=screen.get_node("LaunchTools")
	board._switch(4)
	await board._test()
	pick(board.picker,"offline")
	board._use()
	check(screen.ai_model=="offline" and screen.model.effort=="","A model without levels clears the effort")
	await process_frame
	screen._file_command(55)
	board=screen.get_node("LaunchTools")
	board._switch(5)
	await board._test()
	check(board.picker.get_item_text(0)=="one.gguf" and not board.effort_picker.visible,"GGUF picker has no effort control")
	board._use()
	check(screen._configured_provider()=="gguf" and screen.ai_model=="one.gguf","GGUF model selected")
	await process_frame
	var plan=screen.model.plan_account
	plan._client="fixture"
	plan.identity="Test identity"
	plan._scope=P.SCOPES
	plan._access="dummy-value"
	plan.catalog=P.models({"models":[{"slug":"choice","display_name":"Mock model","visibility":"list"},
		{"slug":"gpt-6.1-sol","display_name":"GPT-6.1 Sol","visibility":"list"}]})
	screen._ai_setup()
	board=screen.get_node("LaunchTools")
	check(board.picker.get_item_metadata(board.picker.selected)=="choice" and not board.effort_picker.visible,"No effort picker for an undocumented ChatGPT model")
	board._use()
	check(screen._cloud() and plan.selected=="choice" and screen.ai_label.text=="ChatGPT · choice" and screen.model.effort=="","Explicit plan selection")
	screen._ai_setup()
	board=screen.get_node("LaunchTools")
	pick(board.picker,"gpt-6.1-sol")
	check(levels(board)==["low","medium","high","xhigh","max"] and level(board)=="medium","GPT-6.1 Sol lists its documented levels at medium")
	pick(board.effort_picker,"max")
	board._use()
	check(plan.selected=="gpt-6.1-sol" and screen.model.effort=="max","ChatGPT saves the effort with the model")
	screen._ai_setup()
	board=screen.get_node("LaunchTools")
	check(board.picker.get_item_metadata(board.picker.selected)=="gpt-6.1-sol" and level(board)=="max","Reopening ChatGPT setup keeps the saved effort")
	board.close()
	check(screen.manage_usage.is_visible_in_tree(),"Usage visible for ChatGPT plan")
	screen._ai_setup()
	board=screen.get_node("LaunchTools")
	board._offline()
	check(not plan.enabled and screen._configured_provider()=="" and not screen.manage_usage.visible,"Offline without model use")
	await process_frame
	screen.input.text="Report a bug."
	screen._submit()
	board=screen.get_node("LaunchTools")
	check(not board.include_device.button_pressed and not "System ·" in board.report_text.text,"Minimal by default")
	board.notes.text="I moved a bridge."
	board.include_device.button_pressed=true
	check("System ·" in board.report_text.text and "I moved a bridge" in board.report_text.text,"Optional device report")
	check("dummy-value" not in board.report_text.text and path not in board.report_text.text and "fixture" not in board.report_text.text,"No project or registration in report")
	await photo("report")
	board.close()
	check(FileAccess.get_sha256(path)==initial and screen.pending.is_empty(),"Settings do not change the project")
	screen.free()
	Studio.Finish._cache.clear()
	Studio.Finish._pixels=0
	for i in 4:await process_frame
	preload("res://tests/recovery_cleanup.gd").remove(path)
	for file in DirAccess.get_files_at(folder):DirAccess.remove_absolute(folder.path_join(file))
	DirAccess.remove_absolute(folder)
	print("Creator setup · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
