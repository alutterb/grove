extends SceneTree
## Compile actual scripts, test their output and check spatial shader code.
const Formula=preload("res://runtime/component_formula.gd")
var checks=0
var failures=0

func check(ok:bool,label:String)->bool:
	checks+=1
	if not ok:
		failures+=1
		printerr("FAILED: ",label)
	return ok

const EXAMPLES={
	"0":0.0,".5 + 1.":1.5,"1.2e-2":0.012,"-3E+2":-300.0,"3e-12":0.000000000003,
	"x * y + x":8.0," ( x + y ) * - x ": -10.0, "x - -y":5.0, "x / -y":-2.0/3.0,
	"10-5-1":4.0,"16/2/2":4.0,"y % x * 8":8.0,"x*3+1<y":0.0,"x>=y-1":1.0,
	"x>y or y<=x":0.0,"(x < y) && (x!=0)":1.0,"true or false and false":1.0,
	"not (false || true)":0.0,"!1":0.0,"not false":1.0,"x==2":1.0,"2 == x and -1":1.0,
	"x+!x":2.0,"(x and y) + (x or y)":2.0, "choose(x<y,1,0)":1.0,
	"choose(false,1/0,choose(y-x,4,99))":4.0,"choose(0,1,0)-2":-2.0,
	"min(12,18)":12.0,"max(x,y)":3.0,"abs(x-y)":1.0,"sign(x-y)":-1.0,
	"floor(-.5)":-1.0,"ceil(-.5)":0.0,"round(1.5)":2.0,"round(-1.5)":-2.0,
	"sin(pi/2)":1.0,"cos(TAU)":1.0,"sin(PI) + sin(tau)":0.0,
	"clamp(8,2,4)":4.0,"clamp(-2,4,2)":2.0,"saturate(4)":1.0,
	"sqrt(4)":2.0,"sqrt(-x)":0.0,"length2(3,4)":5.0,
	"step(2,x)":1.0,"step(2,x-1)":0.0,"smoothstep(0,8,x)":0.15625,
	"smoothstep(1,0,.25)":0.84375,"smoothstep(x,x,x)":1.0,
	"fract(-.75)":0.25,"mix(0,10,.5)":5.0,"mix(x,y,2)":4.0,
	"-1 % 3":2.0,"mod(1,-3)":-2.0,"-1 % -3":-1.0,"pow(2,10)":1024.0,
	"pow(-2,3)":-8.0,"pow(-2,2)":4.0,"pow(-x,-3)":-0.125,"pow(-2,.5)":0.0,
	"pow(0,0)":1.0,"pow(0,-2)":0.0,"1e9*1e9":1.0e9,"pow(1e9,100)":1.0e9,
	"1/0":0.0,"1%0":0.0,"1/1e-9":0.0,"x / (y - 3)":0.0,"0/0":0.0,
	"clamp( x + \n y\t, 1, 6 )":5.0
}

func _init():
	var formula_script=""
	var shader_script=""
	var index=0
	var examples=EXAMPLES.duplicate()
	examples["x+".repeat(95)+"x"]=192.0
	examples["x==".repeat(95)+"x"]=0.0
	examples["abs(".repeat(32)+"x"+")".repeat(32)]=2.0
	examples["-.03125e+002"]=-3.125
	examples["00000.000000000001"]=1e-12
	examples["1.0000000000e+009"]=1e9
	examples[".1e-0000000000000000000000000001"]=0.01
	var accepted=[]
	for expr in examples:
		var result=Formula.compile_formula(expr, {"x":"env[0]","y":"env[1]"})
		var other=Formula.compile_formula(expr, {"x":"testx","y":"testy"},true)
		if not check(result.has("code") and other.has("code"),expr+" "+str(result)):continue
		check(result.used==other.used,expr+" dependency agreement")
		formula_script+="static func sample%d(env:Array)->float:\n\treturn %s\n"%[index,result.code]
		shader_script+="\tfloat value%d = %s;\n\tv += value%d;\n"%[index,other.code,index]
		index+=1
		accepted.append(expr)
	var script=GDScript.new()
	script.source_code="extends RefCounted\n"+Formula.helpers()+formula_script
	if check(script.reload()==OK,"Compiled all GDScript examples"):
		index=0
		for expr in accepted:
			var got=script.call("sample%d"%index,[2,3])
			check(got is float and absf(got-examples[expr])<1e-12,expr+" expected "+str(examples[expr])+" got "+str(got))
			index+=1
	var shader=Shader.new()
	shader.code="shader_type spatial;\nuniform float testx;\nuniform float testy;\n"+Formula.helpers(true)+"void fragment(){\n\tfloat v=0.0;\n"+shader_script+"\tALBEDO=vec3(v);\n}"
	var uniforms=shader.get_shader_uniform_list()
	if DisplayServer.get_name()!="headless":check(uniforms.size()>=2,"Real renderer compiled shader examples")
	check(Formula.compile_formula("x + y + y + x",{"x":"1.0","y":"2.0"}).used==["x","y"],"Unique inputs in evaluation order")
	for shader_mode in [false,true]:
		for expr in [""," ","(","()",")","$Other","[2]","x[0]","x.y","foo","x(1)","sin","sin()","sin(1,2)",
			"1 2","2x","1,,3","sin(1,2","max(1)","max(1,)","max(,1)","pow(2","min(1,2,3)","1;2","1\n2",
			"1; pass","0.0\nfunc f(): pass","1 // 2","'x'","\"hello\"","1.0 #","x=1","x == 3 &&","1 xor 2",
			"and","or","not","a if b else c","x?1:0","1+","++","NaN","INF","1e309","1e-1000","1e-13","1000000001",
			"1e-","1e","1.2.3","1..2","..","0xAB","0b11","1_2","1/**/2","2**3","1<<2","1$","^1",
			"1 + ä","１２３","1\t+2\\","x\u200b","1\u2028","x & y", "x | y",
			"1"+" ".repeat(1024), "(".repeat(33)+"1"+")".repeat(33),"-".repeat(40)+"1","1+".repeat(96)+"1",
			"floor(".repeat(40)+"x"+")".repeat(40),"1".repeat(37)]:
			var r=Formula.compile_formula(expr,{"x":"env[0]","y":"env[1]"},shader_mode)
			check(r.has("error") and not r.has("code"),"Rejected unsupported input "+expr.left(50))
		for value in ["",false,null,1,[],{}, "a\nb","a".repeat(257)]:
			check(Formula.compile_formula("x",{"x":value},shader_mode).has("error"),"Binding must be a short single-line scalar")
		check(Formula.compile_formula("x+".repeat(65)+"x",{"x":"a".repeat(250)},shader_mode).has("error"),"Bound generated size")
		var untrusted="bad_identifier"
		var mapped=Formula.compile_formula(untrusted,{untrusted:"1.0"},shader_mode)
		check(not mapped.code.contains(untrusted),"Input spelling never emitted")
		var nested=Formula.compile_formula("(".repeat(32)+"1"+")".repeat(32),{},shader_mode)
		check(nested.get("code","")=="1.0","Redundant parentheses removed")
	print("Component formulas · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))

