extends SceneTree
## A talk goal ends at the exact instant the voice is first scheduled.
func _initialize():
	var checks=0
	var failures=0
	for i in 2:
		var log=[]
		var status=OS.execute(OS.get_executable_path(),["--headless","--no-header","--verbose",
			"--fixed-fps","60","--script","tools/walkthrough.gd","--",
			"examples/sun_archive.brief.txt","Complete Listen within 30 seconds."],log,true)
		var out="\n".join(log)
		var complete=status==0 and '"passed":true' in out and '"kind":"talk_to"' in out
		var clean=not ("Leaked instance:" in out or "leaked at exit" in out or "ERROR:" in out)
		checks+=2
		if not complete or not clean:
			printerr(out.right(1200))
			failures+=int(not complete)+int(not clean)
	print("End on a voiced line · %d checks, %d failures"%[checks,failures])
	quit(int(failures>0))
