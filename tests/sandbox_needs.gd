extends RefCounted
## Linux tools and graphics device the free_make tests need. A host without them
## skips those groups; a tool that is present but broken still fails them.

const Sandbox = preload("res://addons/grove/sandbox.gd")

static func skip(test: String, network := false) -> bool:
	var needs := [Sandbox.BWRAP, Sandbox.MUTTER, Sandbox.DBUS_RUN]
	if network: needs += [Sandbox.PASTA, Sandbox.NFT]
	var missing := needs.filter(func(path): return not FileAccess.file_exists(path))
	# FileAccess.file_exists is false for device nodes.
	if OS.get_name() != "Linux" or OS.execute("/usr/bin/test", ["-e", Sandbox.RENDER_NODE]) != 0:
		missing.append(Sandbox.RENDER_NODE)
	if missing.is_empty(): return false
	print("SKIPPED %s: 0 checks, missing %s" % [test, ", ".join(missing)])
	return true
