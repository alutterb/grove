@tool
extends RefCounted
## Linux bubblewrap (bwrap) sandbox for whole-game free-making and safe Play.
## Never runs model code unsandboxed: if Linux bwrap is unavailable, refuses
## cleanly. Uses --unshare-all --unshare-user --disable-userns --die-with-parent
## --new-session --clearenv, ONE shared systemd user slice (grove-sandbox.slice)
## holding the 50%-RAM ceiling across all concurrent jobs, --overlay for
## zero-copy per-job edits (handling opaque recreated dirs and dir whiteouts),
## ONLY /dev/dri/renderD128 + the GPU's own single PCI sysfs folder (never card1,
## never /sys/devices/pci0000:00), host-owned read-only /work/.grove_logs,
## streaming bounded-RAM log capture, private mutter --headless Wayland usable
## by any model program, and zero sound daemon sockets (piped Master audio via
## StreamPeerUDS for Play).

const Paths = preload("res://addons/grove/sandbox_paths.gd")
const BoxIO = preload("res://addons/grove/box_io.gd")

const BWRAP := "/usr/bin/bwrap"
const PASTA := "/usr/bin/pasta"
const NFT := "/usr/bin/nft"
const SYSTEMD_RUN := "/usr/bin/systemd-run"
const SYSTEMCTL := "/usr/bin/systemctl"
const MUTTER := "/usr/bin/mutter"
const DBUS_RUN := "/usr/bin/dbus-run-session"
const NICE := "/usr/bin/nice"
const ENV_BIN := "/usr/bin/env"
const PYTHON := "/usr/bin/python3"
const RENDER_NODE := "/dev/dri/renderD128"
const HELPERS_RES := "res://addons/grove/sandbox_helpers"
const SLICE_NAME := "grove-sandbox.slice"
const NET_PREFS := "user://grove_internet.cfg"
const IGNORED_TOP := [".godot", ".grove_logs", ".grove_ref"]

# Working folders created by model scripts/tools (hidden dot-folders such as
# .tools/, .pylibs/, .venv/, .cache/, or __pycache__/) are summarized by folder
# rather than listed one by one as game file changes or exported to players.
static func is_working_path(rel: String) -> bool:
	var parts := rel.split("/", false)
	if parts.size() < 2:
		return false
	for i in range(parts.size() - 1):
		var seg := parts[i]
		if seg.begins_with(".") or seg == "__pycache__":
			return true
	return false
const MIN_MEMORY_BYTES := 2 * 1024 * 1024 * 1024 # 2 GiB floor
const MEMORY_SHARE := 0.50
const MIN_FREE_DISK_BYTES := 2 * 1024 * 1024 * 1024 # 2 GiB free-disk floor
const HEAD_KEEP_BYTES := 4096
const TAIL_KEEP_BYTES := 12288
const MAX_LOG_FILE_BYTES := 64 * 1024 * 1024 # 64 MiB disk cap per command log
const MAX_PLAY_LOG_BYTES := 16 * 1024 * 1024 # 16 MiB disk cap for Play log

static var _avail_cache := {}
static var _net_avail_cache := {}
static var _cgroup_checked := false
static var _cgroup_ok := false
static var _gpu_sysfs := {}
static var _active_play_pids := {} # save_dir -> pid

static func load_internet_enabled(path: String = NET_PREFS) -> bool:
	var cfg := ConfigFile.new()
	return bool(cfg.get_value("sandbox", "internet", true)) if cfg.load(path) == OK else true

static func save_internet_enabled(on: bool, path: String = NET_PREFS) -> String:
	var cfg := ConfigFile.new()
	if FileAccess.file_exists(path): cfg.load(path)
	cfg.set_value("sandbox", "internet", on)
	return "" if cfg.save(path) == OK else "Could not save internet access preference."

static func is_play_active(save_dir: String) -> bool:
	var key := save_dir.simplify_path()
	if not _active_play_pids.has(key): return false
	var pid := int(_active_play_pids[key])
	if pid > 0 and OS.is_process_running(pid):
		return true
	_active_play_pids.erase(key)
	return false

# Query available bytes on the filesystem containing abs_path, or -1.
static func free_disk_bytes(abs_path: String) -> int:
	var cur := abs_path.simplify_path()
	while not cur.is_empty() and not DirAccess.dir_exists_absolute(cur):
		var parent := cur.get_base_dir()
		if parent == cur: break
		cur = parent
	if cur.is_empty(): cur = "/tmp"
	var d := DirAccess.open(cur)
	return d.get_space_left() if d != null else -1

static func helpers_dir() -> String:
	return ProjectSettings.globalize_path(HELPERS_RES).simplify_path()

static func godot_binary() -> String:
	var exe := OS.get_executable_path()
	if not exe.is_empty() and FileAccess.file_exists(exe):
		return exe.simplify_path()
	return "/usr/bin/godot"

static func _decode_output_bytes(buf: PackedByteArray) -> String:
	if buf.is_empty(): return ""
	var z := buf.find(0)
	if z < 0: return buf.get_string_from_utf8()
	var parts := PackedStringArray()
	var start := 0
	while z >= 0:
		if z > start: parts.append(buf.slice(start, z).get_string_from_utf8())
		parts.append("\ufffd")
		start = z + 1
		z = buf.find(0, start)
	if start < buf.size(): parts.append(buf.slice(start).get_string_from_utf8())
	return "".join(parts)

static func _read_proc_text(path: String, max_bytes: int = 8192) -> String:
	var f := FileAccess.open(path, FileAccess.READ)
	if f == null: return ""
	var buf := f.get_buffer(max_bytes)
	f.close()
	return buf.get_string_from_utf8()

static func memory_limit_bytes() -> int:
	var text := _read_proc_text("/proc/meminfo", 8192)
	if text.is_empty():
		return MIN_MEMORY_BYTES
	for line in text.split("\n"):
		if line.begins_with("MemTotal:"):
			var parts := line.strip_edges().split(" ", false)
			if parts.size() >= 2 and parts[1].is_valid_int():
				var total_bytes := int(parts[1]) * 1024
				return maxi(MIN_MEMORY_BYTES, int(float(total_bytes) * MEMORY_SHARE))
	return MIN_MEMORY_BYTES

static func _fmt_gib(bytes: int) -> String:
	return "%.1f GiB" % (float(bytes) / 1073741824.0)

static func available(bwrap_bin: String = BWRAP) -> Dictionary:
	if _avail_cache.has(bwrap_bin):
		return _avail_cache[bwrap_bin]
	var res := _probe_available(bwrap_bin)
	_avail_cache[bwrap_bin] = res
	return res

static func _probe_available(bwrap_bin: String) -> Dictionary:
	if OS.get_name() != "Linux":
		return {"ok": false, "error": "Cannot run model programs on %s: only Linux bubblewrap (bwrap) isolation is supported." % OS.get_name()}
	if bwrap_bin.is_empty() or not FileAccess.file_exists(bwrap_bin):
		return {"ok": false, "error": "Cannot run model programs here: bubblewrap (%s) is not installed." % bwrap_bin}
	var r := BoxIO.exec_capture(bwrap_bin, PackedStringArray([
		"--unshare-all", "--unshare-user", "--disable-userns", "--die-with-parent",
		"--new-session", "--clearenv",
		"--ro-bind", "/usr", "/usr",
		"--symlink", "usr/bin", "/bin",
		"--symlink", "usr/lib", "/lib",
		"--symlink", "usr/lib64", "/lib64",
		"--proc", "/proc", "--dev", "/dev",
		"--", "/usr/bin/true"
	]), 4096)
	if not r.ok:
		var msg := str(r.output).strip_edges() if not str(r.output).is_empty() else ("exit %d" % int(r.exit_code))
		return {"ok": false, "error": "Cannot run model programs here: bubblewrap self-test failed (%s)." % msg}
	return {"ok": true, "bwrap": bwrap_bin}

# Probe user-mode public-only networking (pasta + in-namespace nftables).
# NEVER falls back to --share-net: if pasta or nft is unavailable, boxes stay offline.
static func public_internet_available(pasta_bin: String = PASTA, nft_bin: String = NFT) -> Dictionary:
	var key := pasta_bin + "|" + nft_bin
	if _net_avail_cache.has(key):
		return _net_avail_cache[key]
	var res := _probe_public_internet(pasta_bin, nft_bin)
	_net_avail_cache[key] = res
	return res

static func _probe_public_internet(pasta_bin: String, nft_bin: String) -> Dictionary:
	if OS.get_name() != "Linux":
		return {"ok": false, "error": "User-mode sandbox networking is only supported on Linux."}
	if pasta_bin.is_empty() or not FileAccess.file_exists(pasta_bin):
		return {"ok": false, "error": "Public internet in sandbox requires pasta (%s not installed); staying offline." % pasta_bin}
	if nft_bin.is_empty() or not FileAccess.file_exists(nft_bin):
		return {"ok": false, "error": "Public internet in sandbox requires nftables (%s not installed); staying offline." % nft_bin}
	var tmp := "/tmp/gn-probe-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000]
	var st := _stage_pasta_net(tmp)
	if not st.ok:
		remove_tree(tmp)
		return {"ok": false, "error": str(st.error)}
	var p_args := _pasta_prefix_args(nft_bin, st.nft)
	p_args.append("/usr/bin/true")
	var r := BoxIO.exec_capture(pasta_bin, p_args, 4096)
	remove_tree(tmp)
	if not r.ok:
		var msg := str(r.output).strip_edges() if not str(r.output).is_empty() else ("exit %d" % int(r.exit_code))
		return {"ok": false, "error": "User-mode sandbox networking self-test failed (%s); staying offline." % msg}
	return {"ok": true, "pasta": pasta_bin, "nft": nft_bin}

static func _parse_cidr_token(raw: String, is_v6: bool) -> String:
	var clean := raw.strip_edges()
	if clean.is_empty(): return ""
	var ip_part := clean.get_slice("/", 0).get_slice("%", 0)
	if not ip_part.is_valid_ip_address(): return ""
	if is_v6 != (":" in ip_part): return ""
	var max_plen := 128 if is_v6 else 32
	var min_plen := 16 if is_v6 else 8
	if "/" in clean:
		var plen_s := clean.get_slice("/", 1)
		if not plen_s.is_valid_int(): return ""
		var plen := int(plen_s)
		if plen < min_plen or plen > max_plen: return ""
		return "%s/%d" % [ip_part, plen]
	return "%s/%d" % [ip_part, max_plen]

# Extract every on-link LAN prefix (including globally addressed IPv6/IPv4 home
# or office prefixes) plus host global IPs from `ip -4/-6 -o route show` and
# `ip -o addr show scope global`. Ignores `default` and routed `via` entries so
# public internet access stays open while local network neighbors stay blocked.
static func parse_local_prefixes(v4_routes: String, v6_routes: String, global_addrs: String) -> Dictionary:
	var v4 := []
	var v6 := []
	var skip_kw := ["default", "local", "broadcast", "anycast", "multicast", "unreachable", "blackhole", "prohibit", "throw", "nat"]
	for pair in [[v4_routes, false], [v6_routes, true]]:
		var is_v6: bool = pair[1]
		var dst_arr: Array = v6 if is_v6 else v4
		for line in str(pair[0]).split("\n", false):
			var toks := line.strip_edges().split(" ", false)
			if toks.is_empty(): continue
			if toks[0] in skip_kw or "via" in toks: continue
			var cidr := _parse_cidr_token(toks[0], is_v6)
			if not cidr.is_empty() and not (cidr in dst_arr):
				dst_arr.append(cidr)
	for line in global_addrs.split("\n", false):
		var toks := line.strip_edges().split(" ", false)
		for i in range(toks.size() - 1):
			if toks[i] == "inet":
				var raw4 := toks[i + 1]
				var cidr4 := _parse_cidr_token(raw4, false)
				if not cidr4.is_empty() and not (cidr4 in v4):
					v4.append(cidr4)
				var host4 := _parse_cidr_token(raw4.get_slice("/", 0), false)
				if not host4.is_empty() and not (host4 in v4):
					v4.append(host4)
			elif toks[i] == "inet6":
				var raw6 := toks[i + 1]
				var cidr6 := _parse_cidr_token(raw6, true)
				if not cidr6.is_empty() and not (cidr6 in v6):
					v6.append(cidr6)
				var host6 := _parse_cidr_token(raw6.get_slice("/", 0), true)
				if not host6.is_empty() and not (host6 in v6):
					v6.append(host6)
	return {"v4": v4, "v6": v6}

# Query current host on-link LAN prefixes and global IPs fresh (uncached so
# Wi-Fi / Ethernet / IPv6 prefix changes are picked up immediately on next run).
static func _host_local_prefixes() -> Dictionary:
	if not FileAccess.file_exists("/usr/bin/ip"):
		return {"v4": [], "v6": []}
	var r4 := BoxIO.exec_capture("/usr/bin/ip", PackedStringArray(["-4", "-o", "route", "show"]), 16384)
	var r6 := BoxIO.exec_capture("/usr/bin/ip", PackedStringArray(["-6", "-o", "route", "show"]), 16384)
	var ra := BoxIO.exec_capture("/usr/bin/ip", PackedStringArray(["-o", "addr", "show", "scope", "global"]), 16384)
	return parse_local_prefixes(
		str(r4.output) if r4.ok else "",
		str(r6.output) if r6.ok else "",
		str(ra.output) if ra.ok else ""
	)

# Stage resolv.conf, hosts, and nftables rules for a pasta network namespace.
# Allows ONLY sandbox-local lo, pasta's DNS forwarder (169.254.254.53:53), and
# public internet addresses; instantly rejects loopback, private & globally
# addressed on-link LAN prefixes, CGNAT/Tailscale, link-local, metadata,
# gateway, ULA, NAT64, multicast, reserved, and host IPs.
static func _stage_pasta_net(tmp_dir: String, local_prefixes: Dictionary = {}) -> Dictionary:
	if not BoxIO.safe_host_path(tmp_dir) or DirAccess.make_dir_recursive_absolute(tmp_dir) != OK:
		return {"ok": false, "error": "Could not create pasta network staging directory."}
	var resolv := tmp_dir.path_join("resolv.conf")
	var hosts := tmp_dir.path_join("hosts")
	var nft_path := tmp_dir.path_join("nft.rules")
	var v4_blocks := [
		"0.0.0.0/8", "10.0.0.0/8", "100.64.0.0/10", "127.0.0.0/8",
		"169.254.0.0/16", "172.16.0.0/12", "192.0.0.0/24", "192.0.2.0/24",
		"192.168.0.0/16", "198.18.0.0/15", "198.51.100.0/24", "203.0.113.0/24",
		"224.0.0.0/4", "240.0.0.0/4"
	]
	var v6_blocks := [
		"::/128", "::1/128", "::ffff:0:0/96", "64:ff9b::/96", "64:ff9b:1::/48",
		"100::/64", "2001:db8::/32", "fc00::/7", "fe80::/10", "ff00::/8"
	]
	var lp: Dictionary = local_prefixes if not local_prefixes.is_empty() else _host_local_prefixes()
	for c4 in lp.get("v4", []):
		if not (str(c4) in v4_blocks):
			v4_blocks.append(str(c4))
	for c6 in lp.get("v6", []):
		if not (str(c6) in v6_blocks):
			v6_blocks.append(str(c6))
	var nft_rules := "flush ruleset\n" + \
		"table inet grove_net {\n" + \
		"  chain input {\n" + \
		"    type filter hook input priority 0; policy drop;\n" + \
		"    iifname \"lo\" accept\n" + \
		"    ct state established,related accept\n" + \
		"    icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert, nd-router-advert } accept\n" + \
		"  }\n" + \
		"  chain forward {\n" + \
		"    type filter hook forward priority 0; policy drop;\n" + \
		"  }\n" + \
		"  chain output {\n" + \
		"    type filter hook output priority 0; policy drop;\n" + \
		"    oifname \"lo\" accept\n" + \
		"    ct state established,related accept\n" + \
		"    icmpv6 type { nd-neighbor-solicit, nd-neighbor-advert, nd-router-solicit } accept\n" + \
		"    ip daddr 169.254.254.53 udp dport 53 accept\n" + \
		"    ip daddr 169.254.254.53 tcp dport 53 accept\n" + \
		"    ip daddr { %s } reject with icmpx type admin-prohibited\n" % ", ".join(v4_blocks) + \
		"    ip6 daddr { %s } reject with icmpx type admin-prohibited\n" % ", ".join(v6_blocks) + \
		"    accept\n" + \
		"  }\n" + \
		"}\n"
	var w1 := BoxIO.write_host_file_safe(resolv, "nameserver 169.254.254.53\n".to_utf8_buffer())
	var w2 := BoxIO.write_host_file_safe(hosts, "127.0.0.1 localhost\n::1 localhost\n".to_utf8_buffer())
	var w3 := BoxIO.write_host_file_safe(nft_path, nft_rules.to_utf8_buffer())
	if not (w1.ok and w2.ok and w3.ok):
		return {"ok": false, "error": "Could not write pasta network configuration."}
	return {"ok": true, "dir": tmp_dir, "resolv": resolv, "hosts": hosts, "nft": nft_path}

static func _pasta_prefix_args(nft_bin: String, nft_path: String) -> PackedStringArray:
	return PackedStringArray([
		"--quiet", "--config-net",
		"-I", "eth0", "--ns-mac-addr", "02:00:00:00:00:02",
		"-a", "10.200.0.2", "-n", "24", "-g", "10.200.0.1",
		"-a", "fd00:200::2", "-g", "fd00:200::1",
		"--no-map-gw", "--map-host-loopback", "none", "--no-splice",
		"--dns-forward", "169.254.254.53",
		"-t", "none", "-u", "none", "-T", "none", "-U", "none",
		"--", "/bin/sh", "-c", "\"$1\" -f \"$2\" && shift 2 && cd / && exec /usr/bin/env -i PATH=/usr/bin:/bin \"$@\"", "_", nft_bin, nft_path
	])

# Configure ONE shared systemd user slice (grove-sandbox.slice) with the 50%-RAM
# ceiling so concurrent sandbox jobs cannot sum above half of host memory.
static func has_cgroup_memory() -> bool:
	if _cgroup_checked:
		return _cgroup_ok
	_cgroup_checked = true
	if OS.get_name() != "Linux" or not FileAccess.file_exists(SYSTEMD_RUN):
		_cgroup_ok = false
		return false
	var shared_limit := memory_limit_bytes()
	var r := BoxIO.exec_capture(SYSTEMD_RUN, PackedStringArray([
		"--user", "--scope", "--quiet",
		"--slice=" + SLICE_NAME,
		"-p", "MemoryMax=%d" % shared_limit,
		"-p", "MemorySwapMax=0",
		"--", "/usr/bin/true"
	]), 4096)
	if r.ok and FileAccess.file_exists(SYSTEMCTL):
		BoxIO.exec_capture(SYSTEMCTL, ["--user", "set-property", SLICE_NAME, "MemoryMax=%d" % shared_limit, "MemorySwapMax=0"])
	_cgroup_ok = r.ok
	return _cgroup_ok

# Resolve ONLY the graphics card's own PCI sysfs device folder and renderD*
# char symlink using direct DirAccess.read_link (no subprocesses, never caches
# an empty failure so transient issues retry cleanly).
static func _gpu_sysfs_info() -> Dictionary:
	if not _gpu_sysfs.is_empty():
		return _gpu_sysfs
	var render_name := "renderD128"
	var dev_file := "/sys/class/drm/renderD128/dev"
	if not FileAccess.file_exists(dev_file):
		var drm_d := DirAccess.open("/sys/class/drm")
		if drm_d != null:
			for nm in drm_d.get_directories():
				if nm.begins_with("renderD") and FileAccess.file_exists("/sys/class/drm/%s/dev" % nm):
					render_name = nm
					dev_file = "/sys/class/drm/%s/dev" % nm
					break
	if not FileAccess.file_exists(dev_file):
		return {}
	var majmin := _read_proc_text(dev_file, 64).strip_edges()
	if majmin.is_empty():
		return {}
	var dc := DirAccess.open("/sys/dev/char")
	if dc == null:
		return {}
	var link_tgt := dc.read_link(majmin).strip_edges()
	if link_tgt.is_empty():
		return {}
	var resolved := ("/sys/dev/char/" + link_tgt).simplify_path()
	# .../devices/pci0000:00/0000:00:02.0/drm/renderD128 -> PCI device folder
	var pci_dev := resolved.get_base_dir().get_base_dir()
	if not pci_dev.begins_with("/sys/devices/") or not DirAccess.dir_exists_absolute(pci_dev):
		return {}
	var card_dirs := []
	var pci_drm := DirAccess.open(pci_dev.path_join("drm"))
	if pci_drm != null:
		for nm in pci_drm.get_directories():
			if nm.begins_with("card"):
				card_dirs.append(nm)
	_gpu_sysfs = {
		"render_node": "/dev/dri/" + render_name,
		"majmin": majmin,
		"link_tgt": link_tgt,
		"pci_dev": pci_dev,
		"card_dirs": card_dirs
	}
	return _gpu_sysfs

static func _base_bwrap_args(opts: Dictionary) -> PackedStringArray:
	# Recheck after async setup. Play, LiveView and WarmImport also build
	# arguments directly and must stop on an empty result.
	if not Paths.mount_error(opts).is_empty(): return PackedStringArray()
	if not BoxIO.safe_host_path(helpers_dir().path_join("empty.txt")) or not BoxIO.safe_host_path(godot_binary()):
		return PackedStringArray()
	var pasta_net: Dictionary = opts.get("pasta_net", {}) if opts.get("pasta_net") is Dictionary else {}
	var args := PackedStringArray()
	if not pasta_net.is_empty():
		# Inherit pasta's isolated network namespace (NEVER host netns / --share-net)
		# and unshare every remaining Linux namespace + drop userns capabilities.
		args.append_array([
			"--unshare-ipc", "--unshare-pid", "--unshare-uts", "--unshare-cgroup",
			"--unshare-user", "--disable-userns", "--uid", "1000", "--gid", "1000"
		])
	else:
		args.append_array(["--unshare-all", "--unshare-user", "--disable-userns"])
	args.append_array([
		"--hostname", "grove",
		"--die-with-parent", "--new-session", "--clearenv",
		"--proc", "/proc", "--dev", "/dev", "--tmpfs", "/tmp",
		"--ro-bind-try", helpers_dir().path_join("empty.txt"), "/proc/cmdline",
		"--ro-bind", "/usr", "/usr",
		"--symlink", "usr/bin", "/bin",
		"--symlink", "usr/lib", "/lib",
		"--symlink", "usr/lib64", "/lib64",
		"--ro-bind-try", "/etc/alternatives", "/etc/alternatives",
		"--ro-bind-try", "/etc/ld.so.cache", "/etc/ld.so.cache",
		"--ro-bind-try", "/etc/fonts", "/etc/fonts",
		"--ro-bind-try", "/etc/glvnd", "/etc/glvnd",
		"--ro-bind-try", "/etc/vulkan", "/etc/vulkan",
		"--ro-bind", godot_binary(), "/opt/grove/godot",
		"--ro-bind", helpers_dir(), "/opt/grove/helpers"
	])
	# Imports go to the editor that is kept open for this build (warm_import.gd).
	var import_dir := str(opts.get("import_dir", ""))
	if not import_dir.is_empty():
		args.append_array([
			"--ro-bind", godot_binary(), "/opt/grove/engine/godot",
			"--ro-bind", import_dir.path_join("godot"), "/opt/grove/godot",
			"--bind", import_dir.path_join("shared"), "/run/grove_import"
		])
	if not pasta_net.is_empty():
		args.append_array([
			"--ro-bind-try", "/etc/ssl", "/etc/ssl",
			"--ro-bind-try", "/etc/pki", "/etc/pki",
			"--ro-bind-try", "/etc/ca-certificates", "/etc/ca-certificates",
			"--ro-bind-try", "/etc/nsswitch.conf", "/etc/nsswitch.conf",
			"--ro-bind", str(pasta_net.resolv), "/etc/resolv.conf",
			"--ro-bind", str(pasta_net.hosts), "/etc/hosts"
		])
	var wayland_sock := str(opts.get("wayland_socket", ""))
	var want_gpu := bool(opts.get("gpu", false)) or not wayland_sock.is_empty()
	if want_gpu:
		# Bind ONLY renderD* and the GPU's own single PCI device folder (never card1,
		# never /sys/devices/pci0000:00, and mask pci_dev/drm/card* with an empty tmpfs
		# so monitor EDID/display descriptions stay hidden while OpenGL & Vulkan work).
		var gsys := _gpu_sysfs_info()
		var rnode := str(gsys.get("render_node", RENDER_NODE))
		args.append_array([
			"--dir", "/dev/dri",
			"--dev-bind-try", rnode, rnode
		])
		if not gsys.is_empty():
			var pci_dev := str(gsys.pci_dev)
			args.append_array([
				"--dir", "/sys/dev/char",
				"--symlink", str(gsys.link_tgt), "/sys/dev/char/" + str(gsys.majmin),
				"--ro-bind-try", pci_dev, pci_dev
			])
			for cdir in gsys.get("card_dirs", []):
				args.append_array(["--tmpfs", pci_dev.path_join("drm").path_join(str(cdir))])
	var mount_target := str(opts.get("mount_at", "/work"))
	if opts.has("base_dir") and opts.has("overlay_upper") and opts.has("overlay_work"):
		DirAccess.make_dir_recursive_absolute(str(opts.overlay_upper))
		DirAccess.make_dir_recursive_absolute(str(opts.overlay_work))
		args.append_array([
			"--overlay-src", str(opts.base_dir),
			"--overlay", str(opts.overlay_upper), str(opts.overlay_work), mount_target
		])
	elif opts.has("game_ro_dir"):
		if opts.get("godot_cache_rw", false):
			# An import rewrites .import files before it records its work. Those
			# writes go to memory and vanish with the box, so game/ never changes.
			args.append_array(["--overlay-src", str(opts.game_ro_dir), "--tmp-overlay", mount_target])
		else:
			args.append_array(["--ro-bind", str(opts.game_ro_dir), mount_target])
		var gcache := str(opts.get("godot_cache_dir", ""))
		if not gcache.is_empty():
			DirAccess.make_dir_recursive_absolute(gcache)
			var mp := str(opts.game_ro_dir).path_join(".godot")
			if DirAccess.dir_exists_absolute(mp):
				args.append_array(["--bind" if opts.get("godot_cache_rw", false) else "--ro-bind", gcache, mount_target + "/.godot"])
	elif opts.has("work_dir"):
		args.append_array(["--bind", str(opts.work_dir), mount_target])
	# Mount host-owned command logs READ-ONLY at /work/.grove_logs so sandboxed
	# code can read full logs but can never plant a symlink or alter them.
	var logs_ro := str(opts.get("logs_ro_dir", ""))
	if not logs_ro.is_empty():
		DirAccess.make_dir_recursive_absolute(logs_ro)
		var upper_mp := str(opts.get("overlay_upper", opts.get("work_dir", "")))
		if not upper_mp.is_empty():
			DirAccess.make_dir_recursive_absolute(upper_mp.path_join(".grove_logs"))
		args.append_array(["--ro-bind", logs_ro, mount_target + "/.grove_logs"])
	# Mount user reference pictures READ-ONLY at /work/.grove_ref (stored in
	# Grove's chat folder, never applied into game/ and never exported).
	var ref_ro := str(opts.get("ref_ro_dir", ""))
	if not ref_ro.is_empty() and DirAccess.dir_exists_absolute(ref_ro):
		var upper_ref := str(opts.get("overlay_upper", opts.get("work_dir", "")))
		if not upper_ref.is_empty():
			DirAccess.make_dir_recursive_absolute(upper_ref.path_join(".grove_ref"))
		args.append_array(["--ro-bind", ref_ro, mount_target + "/.grove_ref"])
	var home_mount := str(opts.get("home_mount", "/home/sandbox"))
	var home_bind := str(opts.get("home_dir", ""))
	if not home_bind.is_empty():
		DirAccess.make_dir_recursive_absolute(home_bind)
		args.append_array(["--bind", home_bind, home_mount])
	else:
		args.append_array(["--tmpfs", home_mount])
	# Compiled shaders are all a game keeps between commands. Its saves are in the
	# same user folder and still start empty each time.
	var shader_cache := str(opts.get("shader_cache_dir", ""))
	if not shader_cache.is_empty():
		DirAccess.make_dir_recursive_absolute(shader_cache)
		args.append_array(["--bind", shader_cache, home_mount.path_join(Paths.shader_path(opts))])
	if not wayland_sock.is_empty():
		args.append_array([
			"--dir", "/run/user/1000",
			"--ro-bind", wayland_sock, "/run/user/1000/wayland-0",
			"--setenv", "XDG_RUNTIME_DIR", "/run/user/1000",
			"--setenv", "WAYLAND_DISPLAY", "wayland-0"
		])
		if bool(opts.get("headless_display", false)) or bool(opts.get("private_display", false)):
			args.append_array(["--setenv", "LIBDECOR_PLUGIN_DIR", "/nonexistent"])
	var audio_sock := str(opts.get("audio_socket", ""))
	if not audio_sock.is_empty():
		args.append_array([
			"--dir", "/run/grove",
			"--bind", audio_sock, "/run/grove/audio.sock"
		])
	var chdir := str(opts.get("chdir", mount_target))
	args.append_array([
		"--chdir", chdir,
		"--setenv", "HOME", home_mount,
		"--setenv", "XDG_DATA_HOME", home_mount + "/.data",
		"--setenv", "XDG_CONFIG_HOME", home_mount + "/.config",
		"--setenv", "XDG_CACHE_HOME", home_mount + "/.cache",
		"--setenv", "PYTHONDONTWRITEBYTECODE", "1",
		"--setenv", "SDL_AUDIODRIVER", "dummy"
	])
	if mount_target == "/work":
		# Packages the model installs into /work/.pylibs live in the project overlay,
		# so later commands and reopened builds can import them.
		args.append_array([
			"--setenv", "PATH", "/work/.pylibs/bin:/opt/grove:/usr/bin:/bin",
			"--setenv", "PYTHONPATH", "/work/.pylibs",
			"--setenv", "PYTHONUSERBASE", "/work/.pylibs",
			"--setenv", "PIP_BREAK_SYSTEM_PACKAGES", "1"
		])
	else:
		args.append_array(["--setenv", "PATH", "/opt/grove:/usr/bin:/bin"])
	return args

static func _normalize_argv(raw_argv: Array, has_display: bool) -> PackedStringArray:
	var out := PackedStringArray()
	if raw_argv.is_empty(): return out
	var prog := str(raw_argv[0])
	if prog == "godot" or prog == "godot4":
		out.append("/opt/grove/godot")
		var eng := PackedStringArray()
		var user := PackedStringArray()
		var after_sep := false
		for i in range(1, raw_argv.size()):
			var tok := str(raw_argv[i])
			if not after_sep and tok == "--":
				after_sep = true
				continue
			if after_sep: user.append(tok)
			else: eng.append(tok)
		if has_display and not ("--headless" in eng):
			if not ("--display-driver" in eng): eng.append_array(["--display-driver", "wayland"])
			if not ("--accessibility-driver" in eng): eng.append_array(["--accessibility-driver", "dummy"])
		if not ("--audio-driver" in eng): eng.append_array(["--audio-driver", "Dummy"])
		out.append_array(eng)
		if after_sep:
			out.append("--")
			out.append_array(user)
		return out
	for a in raw_argv:
		out.append(str(a))
	return out

# Kill a process and all of its host descendants (e.g. nice -> pasta -> bwrap)
# deepest-first by scanning /proc directly. Killing bwrap immediately tears down
# its entire inner PID namespace (--unshare-pid --die-with-parent), including
# any detached start_new_session grandchildren.
static func _kill_proc_tree(root_pid: int) -> void:
	if root_pid <= 0: return
	var children := {} # ppid -> Array[int]
	var d := DirAccess.open("/proc")
	if d != null:
		for entry in d.get_directories():
			if not entry.is_valid_int(): continue
			var p := int(entry)
			var txt := _read_proc_text("/proc/%d/stat" % p, 1024)
			if txt.is_empty(): continue
			var rp := txt.rfind(")")
			if rp < 0: continue
			var rest := txt.substr(rp + 2).split(" ", false)
			if rest.size() >= 2 and rest[1].is_valid_int():
				var pp := int(rest[1])
				if not children.has(pp): children[pp] = []
				children[pp].append(p)
	var order := []
	var stack := [root_pid]
	while not stack.is_empty():
		var cur: int = stack.pop_back()
		order.append(cur)
		for ch in children.get(cur, []):
			stack.append(ch)
	order.reverse()
	for p in order:
		if p != root_pid:
			BoxIO.exec_capture("/usr/bin/kill", ["-9", str(p)])
	if OS.is_process_running(root_pid):
		OS.kill(root_pid)

static func _wrap_exec(bwrap_bin: String, bwrap_args: PackedStringArray, mem_bytes: int, use_cgroup: bool, unit_name: String = "", nice_level: int = 10) -> Dictionary:
	var exe := bwrap_bin
	var args := bwrap_args
	if FileAccess.file_exists(NICE):
		var nl := clampi(nice_level, 10, 19)
		var n_args := PackedStringArray(["-n", str(nl), exe])
		n_args.append_array(args)
		exe = NICE
		args = n_args
	# Launch pasta/bwrap under a scrubbed environment (`env -i PATH=/usr/bin:/bin`)
	# so /proc/1/environ inside the box contains nothing of the person (no USER,
	# HOME, paths, or exported tokens), while systemd-run outside keeps its own D-Bus env.
	if FileAccess.file_exists(ENV_BIN):
		var e_args := PackedStringArray(["-i", "PATH=/usr/bin:/bin", exe])
		e_args.append_array(args)
		exe = ENV_BIN
		args = e_args
	var scope_unit := ""
	if use_cgroup and mem_bytes > 0 and has_cgroup_memory():
		scope_unit = unit_name if not unit_name.is_empty() else ("grove-sb-%d-%d.scope" % [OS.get_process_id(), Time.get_ticks_usec()])
		var s_args := PackedStringArray([
			"--user", "--scope", "--quiet",
			"--slice=" + SLICE_NAME,
			"--unit=" + scope_unit,
			"-p", "MemoryMax=%d" % mem_bytes,
			"-p", "MemorySwapMax=0",
			"--", exe
		])
		s_args.append_array(args)
		exe = SYSTEMD_RUN
		args = s_args
	return {"exe": exe, "args": args, "scope_unit": scope_unit}

static func _prepare_private_display(tmp_dir: String) -> Dictionary:
	for child in ["rt", "mh", "md", "mc", "mk", "leader.pid"]:
		if not BoxIO.safe_host_path(tmp_dir.path_join(child)): return {"error": Paths.REFUSAL + tmp_dir}
	var rt := tmp_dir.path_join("rt")
	var mh := tmp_dir.path_join("mh")
	for d in [rt, mh, tmp_dir.path_join("md"), tmp_dir.path_join("mc"), tmp_dir.path_join("mk")]:
		DirAccess.make_dir_recursive_absolute(d)
	var wd := "w-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 100000]
	var bus := tmp_dir.path_join("bus.conf")
	var bus_xml := "<!DOCTYPE busconfig PUBLIC \"-//freedesktop//DTD D-Bus Bus Configuration 1.0//EN\"\n" + \
		" \"http://www.freedesktop.org/standards/dbus/1.0/busconfig.dtd\">\n" + \
		"<busconfig>\n  <type>session</type>\n  <listen>unix:tmpdir=/tmp</listen>\n" + \
		"  <policy context=\"default\">\n    <allow send_destination=\"*\" eavesdrop=\"true\"/>\n" + \
		"    <allow eavesdrop=\"true\"/>\n    <allow own=\"*\"/>\n  </policy>\n</busconfig>\n"
	var bf := BoxIO.write_host_file_safe(bus, bus_xml.to_utf8_buffer())
	if not bf.ok:
		return {"error": "Could not write private D-Bus config."}
	var launcher := tmp_dir.path_join("run_display.sh")
	var script := "#!/usr/bin/env bash\n" + \
		"set -u\n" + \
		"base=\"$1\"; wd=\"$2\"; bus=\"$3\"; shift 3\n" + \
		"chmod 700 \"$base/rt\"\n" + \
		"printf '%s\\n' \"$$\" > \"$base/leader.pid\"\n" + \
		"exec env -i PATH=\"/usr/bin:/bin\" HOME=\"$base/mh\" XDG_DATA_HOME=\"$base/md\" " + \
		"XDG_CONFIG_HOME=\"$base/mc\" XDG_CACHE_HOME=\"$base/mk\" XDG_RUNTIME_DIR=\"$base/rt\" " + \
		"GSETTINGS_BACKEND=memory " + \
		"dbus-run-session --config-file=\"$bus\" -- " + \
		"mutter --headless --wayland --no-x11 --virtual-monitor 1280x720@60 --wayland-display=\"$wd\" -- \"$@\"\n"
	var lf := BoxIO.write_host_file_safe(launcher, script.to_utf8_buffer())
	if not lf.ok:
		return {"error": "Could not stage private display launcher."}
	BoxIO.exec_capture("/usr/bin/chmod", ["+x", launcher])
	return {"launcher": launcher, "wd": wd, "bus": bus, "wayland_socket": rt.path_join(wd), "tmp_dir": tmp_dir}

# Start a reusable private headless Wayland display inside its own systemd scope
# in grove-sandbox.slice (and bound to Grove's PID via `tail --pid=<PID>` so a
# sudden death of Grove exits mutter and dbus-daemon automatically).
static func start_private_display(host: Node = null, watch_pid: int = 0, cancelled: Callable = Callable()) -> Dictionary:
	if cancelled.is_valid() and cancelled.call():
		return {"ok": false, "cancelled": true, "error": "Stopped by user."}
	if not FileAccess.file_exists(MUTTER) or not FileAccess.file_exists(DBUS_RUN):
		return {"ok": false, "error": "Private headless display requires mutter and dbus-run-session."}
	var tmp_disp := "/tmp/gd-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000]
	if DirAccess.make_dir_absolute(tmp_disp) != OK:
		return {"ok": false, "error": "Could not create private display folder."}
	var disp := _prepare_private_display(tmp_disp)
	if disp.has("error"):
		remove_tree(tmp_disp)
		return {"ok": false, "error": disp.error}
	var host_pid := str(watch_pid if watch_pid > 0 else OS.get_process_id())
	var hold_cmd := PackedStringArray(["/usr/bin/tail", "--pid=" + host_pid, "-f", "/dev/null"])
	var scope_unit := ""
	var spawn_exe := "/usr/bin/bash"
	var spawn_args := PackedStringArray()
	if has_cgroup_memory():
		scope_unit = "grove-disp-%d-%d.scope" % [OS.get_process_id(), Time.get_ticks_usec()]
		spawn_exe = SYSTEMD_RUN
		spawn_args.append_array([
			"--user", "--scope", "--quiet",
			"--slice=" + SLICE_NAME,
			"--unit=" + scope_unit,
			"--"
		])
		if FileAccess.file_exists(ENV_BIN):
			spawn_args.append_array([ENV_BIN, "-i", "PATH=/usr/bin:/bin"])
		spawn_args.append("/usr/bin/bash")
	elif FileAccess.file_exists(ENV_BIN):
		spawn_exe = ENV_BIN
		spawn_args.append_array(["-i", "PATH=/usr/bin:/bin", "/usr/bin/bash"])
	spawn_args.append_array([disp.launcher, tmp_disp, disp.wd, disp.bus])
	spawn_args.append_array(hold_cmd)
	var proc := OS.execute_with_pipe(spawn_exe, spawn_args, false)
	if proc.is_empty() or int(proc.get("pid", -1)) <= 0:
		remove_tree(tmp_disp)
		return {"ok": false, "error": "Could not start private headless Wayland display."}
	var pid := int(proc.pid)
	var deadline := Time.get_ticks_msec() + 5000
	while Time.get_ticks_msec() < deadline:
		if cancelled.is_valid() and cancelled.call():
			stop_private_display({"pid": pid, "scope_unit": scope_unit, "stdio": proc.stdio, "stderr": proc.stderr, "tmp_dir": tmp_disp})
			return {"ok": false, "cancelled": true, "error": "Stopped by user."}
		if BoxIO.exec_capture("/usr/bin/test", ["-S", disp.wayland_socket]).ok:
			break
		if not OS.is_process_running(pid):
			break
		if host and host.is_inside_tree():
			if DisplayServer.get_name() == "headless": OS.delay_msec(10)
			await host.get_tree().process_frame
		else:
			OS.delay_msec(10)
	if not BoxIO.exec_capture("/usr/bin/test", ["-S", disp.wayland_socket]).ok:
		stop_private_display({"pid": pid, "scope_unit": scope_unit, "stdio": proc.stdio, "stderr": proc.stderr, "tmp_dir": tmp_disp})
		return {"ok": false, "error": "Private headless Wayland display socket did not appear."}
	var wl_proxy := _start_wayland_proxy(disp.wayland_socket, tmp_disp)
	if not wl_proxy.ok:
		stop_private_display({"pid": pid, "scope_unit": scope_unit, "stdio": proc.stdio, "stderr": proc.stderr, "tmp_dir": tmp_disp})
		return {"ok": false, "error": str(wl_proxy.error)}
	return {
		"ok": true,
		"pid": pid,
		"scope_unit": scope_unit,
		"stdio": proc.stdio,
		"stderr": proc.stderr,
		"wayland_proxy": wl_proxy,
		"raw_wayland_socket": disp.wayland_socket,
		"wayland_socket": str(wl_proxy.socket),
		"tmp_dir": tmp_disp
	}

static func is_display_alive(disp: Dictionary) -> bool:
	if disp.is_empty() or not bool(disp.get("ok", false)): return false
	var pid := int(disp.get("pid", -1))
	if pid <= 0 or not OS.is_process_running(pid): return false
	var wp = disp.get("wayland_proxy", {})
	if wp is Dictionary:
		var wpid := int(wp.get("pid", -1))
		if wpid > 0 and not OS.is_process_running(wpid): return false
	var raw_sock := str(disp.get("raw_wayland_socket", disp.get("wayland_socket", "")))
	if raw_sock.is_empty(): return false
	var probe := StreamPeerUDS.new()
	var ok := probe.connect_to_host(raw_sock) == OK
	if ok: probe.disconnect_from_host()
	return ok

static func stop_private_display(disp: Dictionary) -> void:
	if disp.is_empty(): return
	if disp.get("wayland_proxy") is Dictionary:
		_stop_wayland_proxy(disp.wayland_proxy)
	var scope_unit := str(disp.get("scope_unit", ""))
	if not scope_unit.is_empty() and FileAccess.file_exists(SYSTEMCTL):
		BoxIO.exec_capture(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
	var tmp_dir := str(disp.get("tmp_dir", ""))
	if not tmp_dir.is_empty():
		var lp_file := tmp_dir.path_join("leader.pid")
		if FileAccess.file_exists(lp_file):
			var lpid := _read_proc_text(lp_file, 64).strip_edges()
			if lpid.is_valid_int() and int(lpid) > 0:
				BoxIO.exec_capture("/usr/bin/kill", ["-9", "--", "-" + lpid])
				BoxIO.exec_capture("/usr/bin/kill", ["-9", lpid])
	var pid := int(disp.get("pid", -1))
	if pid > 0:
		if OS.is_process_running(pid):
			OS.kill(pid)
	if not scope_unit.is_empty() and FileAccess.file_exists(SYSTEMCTL):
		BoxIO.exec_capture(SYSTEMCTL, ["--user", "reset-failed", scope_unit])
	if disp.get("stdio") is FileAccess and disp.stdio.is_open(): disp.stdio.close()
	if disp.get("stderr") is FileAccess and disp.stderr.is_open(): disp.stderr.close()
	if not tmp_dir.is_empty():
		remove_tree(tmp_dir)

# Non-blocking sandbox command runner. Streams stdout+stderr straight to a host
# log file outside /work (bounded ~16 KiB RAM even under /usr/bin/yes), polls
# cancelled() every frame, and kills the entire PID namespace / cgroup on Stop.
static func run_command(host: Node, opts: Dictionary) -> Dictionary:
	var error := Paths.mount_error(opts)
	if not error.is_empty():
		return {"ok": false, "exit_code": -1, "error": error, "output": "", "truncated": false, "log_path": ""}
	var bwrap_bin := str(opts.get("bwrap_bin", BWRAP))
	var av := available(bwrap_bin)
	if not av.ok:
		return {"ok": false, "exit_code": -1, "error": av.error, "output": "", "truncated": false, "log_path": ""}
	var raw_argv: Array = opts.get("argv", [])
	if raw_argv.is_empty():
		return {"ok": false, "exit_code": -1, "error": "Empty command.", "output": "", "truncated": false, "log_path": ""}

	# Refuse writing logs into a box-writable folder or through a symlink!
	var log_path := str(opts.get("log_path", "")).simplify_path()
	if not log_path.is_empty():
		for box_rw in [str(opts.get("overlay_upper", "")), str(opts.get("work_dir", "")), str(opts.get("home_dir", ""))]:
			var rw_s := str(box_rw)
			if not rw_s.is_empty():
				var root_s: String = rw_s.simplify_path()
				if log_path == root_s or log_path.begins_with(root_s + "/"):
					return {"ok": false, "exit_code": -1, "error": "Refused writing host log inside sandbox-writable folder.", "output": "", "truncated": false, "log_path": ""}

	var cancelled_cb: Callable = opts.get("cancelled", Callable())
	if cancelled_cb.is_valid() and cancelled_cb.call():
		return {"ok": false, "exit_code": -1, "cancelled": true, "error": "Stopped by user.", "output": "", "truncated": false, "log_path": ""}
	var own_disp := {}
	var run_opts := opts.duplicate()
	var tmp_net_dir := ""
	var pasta_bin := str(opts.get("pasta_bin", PASTA))
	var nft_bin := str(opts.get("nft_bin", NFT))
	var use_pasta := false
	if bool(opts.get("internet", false)):
		var net_av := public_internet_available(pasta_bin, nft_bin)
		if net_av.ok:
			tmp_net_dir = "/tmp/gn-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000]
			var st: Dictionary = await BoxIO.in_background(host, _stage_pasta_net.bind(tmp_net_dir))
			if st.ok:
				run_opts.pasta_net = st
				use_pasta = true
			else:
				remove_tree(tmp_net_dir)
				tmp_net_dir = ""
	var has_display := not str(opts.get("wayland_socket", "")).is_empty()
	if bool(opts.get("private_display", false)) and not has_display:
		own_disp = await start_private_display(host, 0, cancelled_cb)
		if cancelled_cb.is_valid() and cancelled_cb.call():
			if not own_disp.is_empty(): stop_private_display(own_disp)
			if not tmp_net_dir.is_empty(): remove_tree(tmp_net_dir)
			return {"ok": false, "exit_code": -1, "cancelled": true, "error": "Stopped by user.", "output": "", "truncated": false, "log_path": ""}
		if not own_disp.ok:
			if not tmp_net_dir.is_empty(): remove_tree(tmp_net_dir)
			return {"ok": false, "exit_code": -1, "error": own_disp.error, "output": "", "truncated": false, "log_path": ""}
		run_opts.wayland_socket = own_disp.wayland_socket
		run_opts.headless_display = true
		run_opts.gpu = true
		has_display = true
	elif has_display:
		run_opts.headless_display = true
		run_opts.gpu = true

	var b_args := _base_bwrap_args(run_opts)
	if b_args.is_empty():
		if not own_disp.is_empty(): stop_private_display(own_disp)
		if not tmp_net_dir.is_empty(): remove_tree(tmp_net_dir)
		return {"ok": false, "exit_code": -1, "error": "Unsafe sandbox mount path.", "output": "", "truncated": false, "log_path": ""}
	b_args.append("--")
	b_args.append_array(_normalize_argv(raw_argv, has_display))
	var outer_exe := bwrap_bin
	var outer_args := b_args
	if use_pasta:
		outer_exe = pasta_bin
		outer_args = _pasta_prefix_args(nft_bin, str(run_opts.pasta_net.nft))
		outer_args.append(bwrap_bin)
		outer_args.append_array(b_args)
	var mem_bytes := int(opts.get("memory_bytes", memory_limit_bytes()))
	var wrapped := _wrap_exec(outer_exe, outer_args, mem_bytes, bool(opts.get("use_cgroup", true)), "", int(opts.get("nice_level", 10)))
	var kopts := run_opts.duplicate()
	if not wrapped.scope_unit.is_empty():
		kopts.scope_unit = wrapped.scope_unit
	var res := await _spawn_and_drain(host, wrapped.exe, wrapped.args, kopts, mem_bytes)
	if not own_disp.is_empty():
		stop_private_display(own_disp)
	if not tmp_net_dir.is_empty():
		remove_tree(tmp_net_dir)
	res.internet_active = use_pasta
	return res

# A Vulkan game can wait for good in the private display: its main thread sits in
# the graphics driver and neither it nor the GPU does any more work.
const FREEZE_MS := 30000
const FREEZE_ERROR := "froze: no processor time for 30 s; stopped"
const FREEZE_NOTE := "In this private display a Vulkan game can freeze in the graphics driver; --rendering-method gl_compatibility avoids this freeze."

# "" unless this is a Godot with a window whose main thread waits in the graphics
# driver. Otherwise its processor and GPU time so far. Sleeping or waiting on
# purpose is not a driver wait, so such a program never counts.
static func _driver_wait_mark(pid: String) -> String:
	var cf := FileAccess.open("/proc/%s/cmdline" % pid, FileAccess.READ)
	if cf == null: return ""
	var raw := cf.get_buffer(8192)
	for i in raw.size():
		if raw[i] == 0: raw[i] = 32
	var args := raw.get_string_from_utf8().split(" ")
	if _read_proc_text("/proc/%s/comm" % pid, 64).strip_edges() not in ["godot", "godot4"] or "--headless" in args: return ""
	var wchan := _read_proc_text("/proc/%s/task/%s/wchan" % [pid, pid], 128)
	if not (wchan.begins_with("drm_") or wchan.begins_with("dma_fence")): return ""
	var stat := _read_proc_text("/proc/%s/task/%s/stat" % [pid, pid], 1024)
	var rp := stat.rfind(")")
	if rp < 0: return ""
	var f := stat.substr(rp + 2).split(" ")
	if f.size() < 13: return ""
	var mark := f[11] + " " + f[12]
	for fd in DirAccess.get_files_at("/proc/%s/fdinfo" % pid):
		for ln in _read_proc_text("/proc/%s/fdinfo/%s" % [pid, fd], 4096).split("\n"):
			if ln.begins_with("drm-engine-"): mark += " " + ln
	return mark

static func _spawn_and_drain(host: Node, exe: String, args: PackedStringArray, opts: Dictionary, mem_bytes: int) -> Dictionary:
	var log_path := str(opts.get("log_path", "")).simplify_path()
	var log_file: FileAccess = null
	if not log_path.is_empty() and BoxIO.safe_host_path(log_path):
		DirAccess.make_dir_recursive_absolute(log_path.get_base_dir())
		if not BoxIO.is_symlink(log_path):
			log_file = FileAccess.open(log_path, FileAccess.WRITE)

	var info := OS.execute_with_pipe(exe, args, true)
	if info.is_empty() or int(info.get("pid", -1)) <= 0:
		if log_file: log_file.close()
		return {"ok": false, "exit_code": -1, "error": "Could not launch sandboxed process.", "output": "", "truncated": false, "log_path": log_path}
	var pid: int = int(info.pid)
	var stdio: FileAccess = info.stdio
	var stderr_f: FileAccess = info.stderr

	# Bounded memory capture: stream straight to disk (capped at MAX_LOG_FILE_BYTES)
	# and keep only HEAD_KEEP_BYTES + rolling TAIL_KEEP_BYTES in RAM.
	var max_inline := int(opts.get("max_inline_chars", HEAD_KEEP_BYTES + TAIL_KEEP_BYTES))
	var head_cap := mini(HEAD_KEEP_BYTES, max_inline) if max_inline > 0 else HEAD_KEEP_BYTES
	var tail_cap := maxi(4096, max_inline - head_cap) if max_inline > 0 else TAIL_KEEP_BYTES
	var state := {
		"head": PackedByteArray(),
		"tail": PackedByteArray(),
		"total_bytes": 0,
		"disk_bytes": 0,
		"disk_capped": false,
		"mutex": Mutex.new()
	}
	var drain_fn := func(fa: FileAccess):
		if fa == null: return
		while fa.is_open():
			var buf := fa.get_buffer(4096)
			if buf.is_empty(): break
			state.mutex.lock()
			var n := buf.size()
			state.total_bytes = int(state.total_bytes) + n
			if log_file != null and not bool(state.disk_capped):
				var rem: int = MAX_LOG_FILE_BYTES - int(state.disk_bytes)
				if rem > 0:
					if n <= rem:
						log_file.store_buffer(buf)
						state.disk_bytes = int(state.disk_bytes) + n
					else:
						log_file.store_buffer(buf.slice(0, rem))
						state.disk_bytes = MAX_LOG_FILE_BYTES
						state.disk_capped = true
				else:
					state.disk_capped = true
			var head_sz: int = state.head.size()
			if head_sz < head_cap:
				var take_h := mini(n, head_cap - head_sz)
				if take_h == n:
					state.head.append_array(buf)
				else:
					state.head.append_array(buf.slice(0, take_h))
					var rest := buf.slice(take_h)
					state.tail.append_array(rest)
					if state.tail.size() > tail_cap:
						state.tail = state.tail.slice(state.tail.size() - tail_cap)
			else:
				if n >= tail_cap:
					state.tail = buf.slice(n - tail_cap)
				else:
					state.tail.append_array(buf)
					if state.tail.size() > tail_cap:
						state.tail = state.tail.slice(state.tail.size() - tail_cap)
			state.mutex.unlock()

	var t_out := Thread.new()
	var t_err := Thread.new()
	t_out.start(drain_fn.bind(stdio))
	t_err.start(drain_fn.bind(stderr_f))
	var cancelled: Callable = opts.get("cancelled", Callable())
	var timeout_ms := int(opts.get("timeout_ms", 0)) # 0 = no timeout (Stop is the limit!)
	var started_ms := Time.get_ticks_msec()
	var was_cancelled := false
	var timed_out := false
	var disk_full := false
	var scope_unit := str(opts.get("scope_unit", ""))
	var min_free_disk := int(opts.get("min_free_disk_bytes", MIN_FREE_DISK_BYTES))
	var disk_check_dir := str(opts.get("overlay_upper", opts.get("work_dir", opts.get("home_dir", "/tmp"))))
	var last_disk_check := 0
	var froze := false
	var waits := {} # pid -> [mark, since ms]
	var last_freeze_check := started_ms
	var procs_file := ""
	while OS.is_process_running(pid):
		if cancelled.is_valid() and cancelled.call():
			was_cancelled = true
			if not scope_unit.is_empty(): BoxIO.exec_capture(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
			_kill_proc_tree(pid)
			break
		if timeout_ms > 0 and Time.get_ticks_msec() - started_ms >= timeout_ms:
			timed_out = true
			if not scope_unit.is_empty(): BoxIO.exec_capture(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
			_kill_proc_tree(pid)
			break
		var now_ms := Time.get_ticks_msec()
		if min_free_disk > 0 and (last_disk_check == 0 or now_ms - last_disk_check >= 250):
			last_disk_check = now_ms
			var avail_b := free_disk_bytes(disk_check_dir)
			if avail_b >= 0 and avail_b < min_free_disk:
				disk_full = true
				if not scope_unit.is_empty(): BoxIO.exec_capture(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
				_kill_proc_tree(pid)
				break
		if not scope_unit.is_empty() and bool(opts.get("gpu", false)) and now_ms - last_freeze_check >= 2000:
			last_freeze_check = now_ms
			if procs_file.is_empty():
				var cg := BoxIO.exec_capture(SYSTEMCTL, PackedStringArray(["--user", "show", scope_unit, "-p", "ControlGroup", "--value"]), 1024)
				if cg.ok and str(cg.output).strip_edges().begins_with("/"): procs_file = "/sys/fs/cgroup" + str(cg.output).strip_edges() + "/cgroup.procs"
			var still := {}
			for p in _read_proc_text(procs_file, 65536).split("\n", false) if not procs_file.is_empty() else PackedStringArray():
				var mark := _driver_wait_mark(p)
				if mark.is_empty(): continue
				still[p] = waits[p] if waits.has(p) and waits[p][0] == mark else [mark, now_ms]
				if now_ms - int(still[p][1]) >= FREEZE_MS:
					# Only the frozen game: the rest of the command still prints what it has.
					froze = true
					OS.kill(int(p))
					still.erase(p)
			waits = still
		if host and host.is_inside_tree():
			if DisplayServer.get_name() == "headless":
				OS.delay_msec(10)
			await host.get_tree().process_frame
		else:
			OS.delay_msec(10)
	t_out.wait_to_finish()
	t_err.wait_to_finish()
	if stdio and stdio.is_open(): stdio.close()
	if stderr_f and stderr_f.is_open(): stderr_f.close()
	if log_file != null:
		if bool(state.disk_capped):
			log_file.store_string("\n[Log capped on disk at %d MiB; total output was %d bytes.]\n" % [MAX_LOG_FILE_BYTES / 1048576, int(state.total_bytes)])
		log_file.flush()
		log_file.close()
	var exit_code := -1 if (was_cancelled or timed_out or disk_full) else OS.get_process_exit_code(pid)

	var head_str: String = _decode_output_bytes(state.head)
	var tail_str: String = _decode_output_bytes(state.tail)
	var total_bytes: int = int(state.total_bytes)
	var truncated: bool = total_bytes > (state.head.size() + state.tail.size())
	var shown := ""
	if not truncated:
		shown = head_str + tail_str
	else:
		var note := "\n... [Output truncated: showing first %d + last %d of %d bytes." % [state.head.size(), state.tail.size(), total_bytes]
		if not log_path.is_empty():
			note += " Full log saved at %s.] ...\n" % str(opts.get("log_rel", log_path))
		else:
			note += "] ...\n"
		shown = head_str + note + tail_str
	if froze: shown = shown.strip_edges(false, true) + "\n[%s. %s]" % [FREEZE_ERROR, FREEZE_NOTE]

	var oom := false
	if not was_cancelled and not timed_out and not disk_full and not froze and exit_code != 0:
		if exit_code == 137 or exit_code == 9 or "MemoryError" in shown or "Cannot allocate memory" in shown:
			oom = true
		if not scope_unit.is_empty() and FileAccess.file_exists(SYSTEMCTL):
			var sh := BoxIO.exec_capture(SYSTEMCTL, PackedStringArray(["--user", "show", scope_unit, "-p", "Result", "-p", "MemoryPeak"]), 512)
			if sh.ok:
				if "Result=oom-kill" in sh.output:
					oom = true
				elif exit_code == 143:
					for ln in str(sh.output).split("\n"):
						if ln.begins_with("MemoryPeak="):
							var pk := int(ln.substr(11).strip_edges())
							if pk > 0 and mem_bytes > 0 and pk >= int(float(mem_bytes) * 0.90):
								oom = true
			BoxIO.exec_capture(SYSTEMCTL, ["--user", "reset-failed", scope_unit])
	var err_msg := ""
	if was_cancelled: err_msg = "Stopped by user."
	elif disk_full: err_msg = "Process stopped: free disk space fell below the %s safety floor." % _fmt_gib(min_free_disk)
	elif timed_out: err_msg = "Command timed out after %d s." % maxi(1, roundi(float(timeout_ms) / 1000.0))
	elif froze: err_msg = FREEZE_ERROR
	elif oom: err_msg = "Process stopped: hit the sandbox memory ceiling (%s)." % _fmt_gib(mem_bytes)
	elif exit_code != 0: err_msg = "Exited with code %d." % exit_code
	return {
		"ok": exit_code == 0 and not was_cancelled and not timed_out and not disk_full and not froze,
		"exit_code": exit_code,
		"cancelled": was_cancelled,
		"froze": froze,
		"disk_full": disk_full,
		"oom": oom,
		"error": err_msg,
		"output": shown,
		"full_length": total_bytes,
		"truncated": truncated,
		"log_path": log_path
	}

static var _probed_tools := {}

# Probe what tools and Python packages actually work inside the closed box.
# A complete answer holds until Grove closes.
static func probe_tools(host: Node, internet_enabled: bool = true, pasta_bin: String = PASTA, nft_bin: String = NFT, cancelled: Callable = Callable()) -> Dictionary:
	var av := available()
	if not av.ok:
		return {"ok": false, "error": av.error, "summary": av.error}
	if cancelled.is_valid() and cancelled.call():
		return {"ok": false, "cancelled": true, "error": "Stopped by user.", "summary": ""}
	var probe_key := [internet_enabled, pasta_bin, nft_bin]
	if _probed_tools.has(probe_key): return _probed_tools[probe_key]
	var tmp := OS.get_temp_dir().path_join("grove-probe-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	if not BoxIO.safe_host_path(tmp) or DirAccess.make_dir_absolute(tmp) != OK:
		return {"ok": false, "error": "Could not create sandbox probe folder.", "summary": ""}
	var py_code := "import importlib.util, json, shutil, sys\n" + \
		"mods = [m for m in ['numpy','scipy','PIL','cairo','trimesh','pygltflib','matplotlib','pip'] if importlib.util.find_spec(m)]\n" + \
		"bins = [b for b in ['curl','git','ffmpeg','magick','convert','blender','gcc'] if shutil.which(b)]\n" + \
		"print(json.dumps({'python': sys.version.split()[0], 'modules': mods, 'bins': bins}))\n"
	var py_res := await run_command(host, {
		"argv": [PYTHON, "-c", py_code],
		"work_dir": tmp,
		"use_cgroup": false,
		"timeout_ms": 15000,
		"cancelled": cancelled
	})
	if py_res.get("cancelled", false) or (cancelled.is_valid() and cancelled.call()):
		remove_tree(tmp)
		return {"ok": false, "cancelled": true, "error": "Stopped by user.", "summary": ""}
	var gd_res := await run_command(host, {
		"argv": ["godot", "--headless", "--version"],
		"work_dir": tmp,
		"use_cgroup": false,
		"timeout_ms": 15000,
		"cancelled": cancelled
	})
	remove_tree(tmp)
	if gd_res.get("cancelled", false) or (cancelled.is_valid() and cancelled.call()):
		return {"ok": false, "cancelled": true, "error": "Stopped by user.", "summary": ""}
	var py_out := str(py_res.get("output", "")).strip_edges()
	var parsed = JSON.parse_string(py_out) if not py_out.is_empty() else null
	var py_info: Dictionary = parsed if parsed is Dictionary else {}
	var godot_ver := str(gd_res.get("output", "")).strip_edges().get_slice("\n", 0)
	var parts := PackedStringArray(["godot (%s, headless or GPU Wayland display)" % (godot_ver if godot_ver else "4.8")])
	if py_info.has("python"):
		var mods: Array = py_info.get("modules", [])
		var mod_str := "stdlib" + ((", " + ", ".join(mods)) if not mods.is_empty() else "")
		parts.append("python3 %s (%s)" % [str(py_info.python), mod_str])
	for b in py_info.get("bins", []):
		parts.append(str(b))
	var net_ok := false
	var net_summary := "no network (Internet access is turned off in AI setup)"
	if internet_enabled:
		var nav := public_internet_available(pasta_bin, nft_bin)
		if nav.ok:
			net_ok = true
			net_summary = "public internet (pip, git, curl, web downloads, Godot HTTP; host & local network blocked)"
		else:
			net_summary = "no network (install pasta and nftables for public internet)"
	var found := {
		"ok": true,
		"godot": godot_ver,
		"python": str(py_info.get("python", "")),
		"modules": py_info.get("modules", []),
		"bins": py_info.get("bins", []),
		"internet": net_ok,
		"internet_summary": net_summary,
		"summary": ", ".join(parts)
	}
	if py_res.ok and gd_res.ok and net_ok == internet_enabled: _probed_tools[probe_key] = found
	return found

# Start default-deny Wayland protocol allowlist proxy so Play never sees
# wl_data_device_manager (clipboard), primary selection, gtk_shell1, screencopy,
# or any non-allowlisted compositor global.
static func _start_wayland_proxy(upstream_sock: String, sock_dir: String, blocking_pipes := false) -> Dictionary:
	var filter_script := helpers_dir().path_join("wayland_filter.txt")
	if not FileAccess.file_exists(PYTHON) or not FileAccess.file_exists(filter_script):
		return {"ok": false, "error": "Play Wayland clipboard filter is missing (%s)." % filter_script}
	var filtered_sock := sock_dir.path_join("wl.sock")
	var proc: Dictionary
	if FileAccess.file_exists(ENV_BIN):
		proc = OS.execute_with_pipe(ENV_BIN, PackedStringArray(["-i", "PATH=/usr/bin:/bin", PYTHON, "-I", filter_script, filtered_sock, upstream_sock]), blocking_pipes)
	else:
		proc = OS.execute_with_pipe(PYTHON, PackedStringArray(["-I", filter_script, filtered_sock, upstream_sock]), blocking_pipes)
	if proc.is_empty() or int(proc.get("pid", -1)) <= 0:
		return {"ok": false, "error": "Could not launch Play Wayland clipboard filter."}
	var pid := int(proc.pid)
	var deadline := Time.get_ticks_msec() + 3000
	while Time.get_ticks_msec() < deadline:
		if BoxIO.exec_capture("/usr/bin/test", ["-S", filtered_sock]).ok:
			break
		if not OS.is_process_running(pid):
			break
		OS.delay_msec(10)
	if not BoxIO.exec_capture("/usr/bin/test", ["-S", filtered_sock]).ok:
		if OS.is_process_running(pid):
			OS.kill(pid)
		if proc.get("stdio") is FileAccess and proc.stdio.is_open(): proc.stdio.close()
		if proc.get("stderr") is FileAccess and proc.stderr.is_open(): proc.stderr.close()
		return {"ok": false, "error": "Play Wayland clipboard filter socket did not appear."}
	return {"ok": true, "pid": pid, "socket": filtered_sock, "stdio": proc.stdio, "stderr": proc.stderr}

static func _stop_wayland_proxy(proxy: Dictionary) -> void:
	if proxy.is_empty(): return
	var pid := int(proxy.get("pid", -1))
	if pid > 0 and OS.is_process_running(pid):
		BoxIO.exec_capture("/usr/bin/kill", ["-TERM", str(pid)])
		var dl := Time.get_ticks_msec() + 300
		while OS.is_process_running(pid) and Time.get_ticks_msec() < dl:
			OS.delay_msec(10)
		if OS.is_process_running(pid):
			OS.kill(pid)
	if proxy.get("stdio") is FileAccess and proxy.stdio.is_open(): proxy.stdio.close()
	if proxy.get("stderr") is FileAccess and proxy.stderr.is_open(): proxy.stderr.close()

# Start Play inside the closed box with ONLY the captain-approved openings:
# - game_dir bound read-only at /game
# - private save_dir bound at /home/player
# - /dev/dri/renderD128 + GPU's own single PCI folder only (never card1)
# - filtered Wayland socket ONLY (refuses X11; default-deny proxy strips host clipboard/primary selection)
# - public internet via pasta + nft when enabled & available (NEVER --share-net; host & LAN closed)
# - zero host sound socket: Master audio piped over private StreamPeerUDS
# - Play log lives strictly OUTSIDE save_dir so the game cannot symlink-overwrite host files
# - Uses whatever renderer and frame rate the game itself asks for (no hardcoded OpenGL3/30 FPS)
static func start_play(opts: Dictionary) -> Dictionary:
	var error := Paths.mount_error(opts)
	if not error.is_empty(): return {"ok": false, "error": error}
	var bwrap_bin := str(opts.get("bwrap_bin", BWRAP))
	var game_dir := str(opts.get("game_dir", "")).simplify_path()
	var save_dir := str(opts.get("save_dir", "")).simplify_path()
	if game_dir.is_empty() or not DirAccess.dir_exists_absolute(game_dir):
		return {"ok": false, "error": "Missing game folder for Play."}
	if save_dir.is_empty():
		return {"ok": false, "error": "Missing private save folder for Play."}
	var log_path := str(opts.get("log_path", "")).simplify_path()
	if log_path.is_empty():
		log_path = save_dir.get_base_dir().path_join("logs/play.log")
	if log_path == save_dir or log_path.begins_with(save_dir + "/") or not BoxIO.safe_host_path(log_path):
		return {"ok": false, "error": "Play log must live outside the sandbox-writable save folder and never be a symlink."}

	var wayland_sock := str(opts.get("wayland_socket", ""))
	if wayland_sock.is_empty():
		var wd := OS.get_environment("WAYLAND_DISPLAY")
		var rt := OS.get_environment("XDG_RUNTIME_DIR")
		if wd.is_empty() or rt.is_empty():
			return {"ok": false, "error": "Sandboxed Play requires a Wayland session (X11 is refused because X11 windows can read keystrokes from other apps)."}
		wayland_sock = wd if wd.begins_with("/") else rt.path_join(wd)
	if not BoxIO.safe_host_path(wayland_sock): return {"ok": false, "error": Paths.REFUSAL + wayland_sock}
	if not FileAccess.file_exists(wayland_sock) and not BoxIO.exec_capture("/usr/bin/test", ["-S", wayland_sock]).ok:
		return {"ok": false, "error": "Wayland socket not found: %s" % wayland_sock}
	var av := available(bwrap_bin)
	if not av.ok: return {"ok": false, "error": av.error}
	var sock_dir := "/tmp/gp-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec() % 1000000]
	if DirAccess.make_dir_absolute(sock_dir) != OK:
		return {"ok": false, "error": "Could not create Play socket folder."}
	var wl_proxy := _start_wayland_proxy(wayland_sock, sock_dir, true)
	if not wl_proxy.ok:
		remove_tree(sock_dir)
		return {"ok": false, "error": str(wl_proxy.error)}
	var audio_sock := sock_dir.path_join("audio.sock")
	var uds := UDSServer.new()
	var listen_err := uds.listen(audio_sock)
	if listen_err != OK:
		_stop_wayland_proxy(wl_proxy)
		remove_tree(sock_dir)
		return {"ok": false, "error": "Could not open private Play audio pipe (err %d)." % listen_err}

	var pasta_bin := str(opts.get("pasta_bin", PASTA))
	var nft_bin := str(opts.get("nft_bin", NFT))
	var pasta_net := {}
	var net_active := false
	if bool(opts.get("internet", true)):
		var nav := public_internet_available(pasta_bin, nft_bin)
		if nav.ok:
			var st := _stage_pasta_net(sock_dir.path_join("net"))
			if st.ok:
				pasta_net = st
				net_active = true

	var b_args := _base_bwrap_args({
		"game_ro_dir": game_dir,
		"godot_cache_dir": str(opts.get("godot_cache_dir", "")),
		"mount_at": "/game",
		"chdir": "/game",
		"home_dir": save_dir,
		"home_mount": "/home/player",
		"gpu": true,
		"wayland_socket": str(wl_proxy.socket),
		"headless_display": bool(opts.get("headless_display", false)),
		"audio_socket": audio_sock,
		"pasta_net": pasta_net
	})
	if b_args.is_empty():
		uds.stop()
		_stop_wayland_proxy(wl_proxy)
		remove_tree(sock_dir)
		return {"ok": false, "error": "Unsafe sandbox mount path."}
	var godot_args := PackedStringArray([
		"/opt/grove/godot", "--path", "/game",
		"--display-driver", "wayland",
		"--accessibility-driver", "dummy",
		"--audio-driver", "Dummy",
		"--script", "/opt/grove/helpers/play_boot.gd"
	])
	# Respect whatever renderer and FPS the game asks for; apply overrides only when explicitly requested.
	var rdrv := str(opts.get("rendering_driver", "")).strip_edges()
	if not rdrv.is_empty():
		godot_args.append_array(["--rendering-driver", rdrv])
	if int(opts.get("max_fps", 0)) > 0:
		godot_args.append_array(["--max-fps", str(int(opts.max_fps))])
	if int(opts.get("quit_after", 0)) > 0:
		godot_args.append_array(["--quit-after", str(int(opts.quit_after))])
	var extra_user: Array = opts.get("user_args", [])
	if not extra_user.is_empty():
		godot_args.append("--")
		for u in extra_user: godot_args.append(str(u))
	b_args.append("--")
	b_args.append_array(godot_args)
	var outer_exe := bwrap_bin
	var outer_args := b_args
	if net_active:
		outer_exe = pasta_bin
		outer_args = _pasta_prefix_args(nft_bin, str(pasta_net.nft))
		outer_args.append(bwrap_bin)
		outer_args.append_array(b_args)
	var mem_bytes := int(opts.get("memory_bytes", memory_limit_bytes()))
	var wrapped := _wrap_exec(outer_exe, outer_args, mem_bytes, bool(opts.get("use_cgroup", true)))

	DirAccess.make_dir_recursive_absolute(log_path.get_base_dir())
	var log_file := FileAccess.open(log_path, FileAccess.WRITE)
	var proc := OS.execute_with_pipe(wrapped.exe, wrapped.args, true)
	if proc.is_empty() or int(proc.get("pid", -1)) <= 0:
		if log_file: log_file.close()
		uds.stop()
		_stop_wayland_proxy(wl_proxy)
		remove_tree(sock_dir)
		return {"ok": false, "error": "Could not launch sandboxed Play."}
	var pid: int = int(proc.pid)
	var state := {"tail": PackedByteArray(), "disk_bytes": 0, "mutex": Mutex.new()}
	var drain := func(fa: FileAccess):
		if fa == null: return
		while fa.is_open():
			var buf := fa.get_buffer(4096)
			if buf.is_empty(): break
			state.mutex.lock()
			if log_file != null and int(state.disk_bytes) < MAX_PLAY_LOG_BYTES:
				var take := mini(buf.size(), MAX_PLAY_LOG_BYTES - int(state.disk_bytes))
				log_file.store_buffer(buf if take == buf.size() else buf.slice(0, take))
				state.disk_bytes = int(state.disk_bytes) + take
			state.tail.append_array(buf)
			if state.tail.size() > 16384:
				state.tail = state.tail.slice(state.tail.size() - 16384)
			state.mutex.unlock()
	var t1 := Thread.new(); t1.start(drain.bind(proc.stdio))
	var t2 := Thread.new(); t2.start(drain.bind(proc.stderr))
	var t3 := Thread.new(); t3.start(drain.bind(wl_proxy.stderr))  # why the filter closed a connection
	_active_play_pids[save_dir] = pid
	return {
		"ok": true,
		"pid": pid,
		"scope_unit": wrapped.scope_unit,
		"internet_active": net_active,
		"wayland_proxy": wl_proxy,
		"filtered_wayland_socket": str(wl_proxy.socket),
		"stdio": proc.stdio,
		"stderr": proc.stderr,
		"threads": [t1, t2, t3],
		"log_file": log_file,
		"log_state": state,
		"log_path": log_path,
		"save_dir": save_dir,
		"sock_dir": sock_dir,
		"audio_server": uds,
		"audio_peer": null,
		"audio_header_read": false,
		"audio_mix_rate": 44100,
		"audio_rx_bytes": 0,
		"audio_peak": 0.0
	}

# Pump piped PCM frames from the sandboxed Play process into a host
# AudioStreamGeneratorPlayback (or measure/count them if playback is null).
static func poll_play_audio(handle: Dictionary, playback: AudioStreamGeneratorPlayback = null) -> int:
	# Guard free disk floor while Play is running so a save loop cannot fill host disk.
	var now_ms := Time.get_ticks_msec()
	if now_ms - int(handle.get("last_disk_check", 0)) >= 500:
		handle.last_disk_check = now_ms
		var sdir := str(handle.get("save_dir", ""))
		var min_d := int(handle.get("min_free_disk_bytes", MIN_FREE_DISK_BYTES))
		if not sdir.is_empty() and min_d > 0:
			var av_b := free_disk_bytes(sdir)
			if av_b >= 0 and av_b < min_d:
				handle.disk_full = true
				var p := int(handle.get("pid", -1))
				if p > 0 and OS.is_process_running(p):
					var su := str(handle.get("scope_unit", ""))
					if not su.is_empty(): BoxIO.exec_capture(SYSTEMCTL, ["--user", "kill", "-s", "KILL", su])
					_kill_proc_tree(p)
				return 0
	var uds: UDSServer = handle.get("audio_server")
	if uds == null: return 0
	if handle.audio_peer == null and uds.is_connection_available():
		handle.audio_peer = uds.take_connection()
	var peer: StreamPeerUDS = handle.audio_peer
	if peer == null: return 0
	peer.poll()
	if peer.get_status() != StreamPeerSocket.STATUS_CONNECTED: return 0
	var avail := peer.get_available_bytes()
	if not handle.audio_header_read:
		if avail < 8: return 0
		var h := peer.get_data(8)
		if h[0] == OK and h[1].size() == 8 and h[1].decode_u32(0) == 0x47525641:
			handle.audio_mix_rate = int(h[1].decode_u32(4))
			handle.audio_header_read = true
			avail -= 8
		else:
			return 0
	var frame_bytes := int(avail / 8) * 8
	if frame_bytes <= 0: return 0
	var got := peer.get_data(frame_bytes)
	if got[0] != OK: return 0
	var raw: PackedByteArray = got[1]
	handle.audio_rx_bytes = int(handle.audio_rx_bytes) + raw.size()
	var frames := int(raw.size() / 8)
	var peak := float(handle.get("audio_peak", 0.0))
	for i in mini(frames, 128):
		var off := i * 8
		peak = maxf(peak, maxf(absf(raw.decode_float(off)), absf(raw.decode_float(off + 4))))
	handle.audio_peak = peak
	if playback != null and frames > 0:
		var push_n := mini(frames, playback.get_frames_available())
		if push_n > 0:
			var vecs := PackedVector2Array()
			vecs.resize(push_n)
			for i in push_n:
				var off := i * 8
				vecs[i] = Vector2(raw.decode_float(off), raw.decode_float(off + 4))
			playback.push_buffer(vecs)
	return frames

static func stop_play(handle: Dictionary) -> Dictionary:
	if handle.is_empty(): return {}
	var pid: int = int(handle.get("pid", -1))
	var scope_unit := str(handle.get("scope_unit", ""))
	var killed := false
	if pid > 0 and OS.is_process_running(pid):
		if not scope_unit.is_empty():
			BoxIO.exec_capture(SYSTEMCTL, ["--user", "kill", "-s", "KILL", scope_unit])
		_kill_proc_tree(pid)
		killed = true
	if not scope_unit.is_empty() and FileAccess.file_exists(SYSTEMCTL):
		BoxIO.exec_capture(SYSTEMCTL, ["--user", "reset-failed", scope_unit])
	var wl_pid := int(handle.get("wayland_proxy", {}).get("pid", -1))
	if wl_pid > 0 and OS.is_process_running(wl_pid):
		BoxIO.exec_capture("/usr/bin/kill", ["-TERM", str(wl_pid)])  # ends its log pipe, so its thread can finish
	for t in handle.get("threads", []):
		if t is Thread and t.is_started(): t.wait_to_finish()
	if handle.get("stdio") is FileAccess and handle.stdio.is_open(): handle.stdio.close()
	if handle.get("stderr") is FileAccess and handle.stderr.is_open(): handle.stderr.close()
	if handle.get("log_file") is FileAccess and handle.log_file.is_open():
		handle.log_file.flush()
		handle.log_file.close()
	if handle.get("audio_peer") is StreamPeerUDS: handle.audio_peer.disconnect_from_host()
	if handle.get("audio_server") is UDSServer: handle.audio_server.stop()
	if handle.get("wayland_proxy") is Dictionary: _stop_wayland_proxy(handle.wayland_proxy)
	var sock_dir := str(handle.get("sock_dir", ""))
	if not sock_dir.is_empty(): remove_tree(sock_dir)
	var text := ""
	var lp := str(handle.get("log_path", "")).simplify_path()
	var save_dir := str(handle.get("save_dir", "")).simplify_path()
	if not save_dir.is_empty():
		_active_play_pids.erase(save_dir)
	if handle.has("log_state"):
		var raw_bytes: PackedByteArray = handle.log_state.get("tail", PackedByteArray())
		text = _decode_output_bytes(raw_bytes)
		# Never write to a log_path inside save_dir or through any symlink!
		var unsafe_lp := not BoxIO.safe_host_path(lp) or (not save_dir.is_empty() and (lp == save_dir or lp.begins_with(save_dir + "/")))
		if not unsafe_lp and handle.get("log_file") == null:
			BoxIO.write_host_file_safe(lp, raw_bytes)
	return {
		"exit_code": -1 if killed else (OS.get_process_exit_code(pid) if pid > 0 else 0),
		"log": text,
		"log_path": lp,
		"audio_rx_bytes": int(handle.get("audio_rx_bytes", 0)),
		"audio_peak": float(handle.get("audio_peak", 0.0)),
		"audio_mix_rate": int(handle.get("audio_mix_rate", 44100))
	}

# Inspect an overlay upper directory accurately without invoking /bin/sh:
# - Handles overlayfs 0,0 char whiteouts (both files AND deleted directories!)
# - Handles opaque directories (user.overlay.opaque / trusted.overlay.opaque = "y")
#   created when a folder is deleted and recreated inside the box!
# - Ignores .godot/, .grove_logs/, *.uid, and untouched *.import cache churn
#   (changed_import_settings lists those *.import files whose contents differ)
# - Flags any symlink or non-regular special file (FIFO/socket/device) as refused.
static func overlay_changes(base_dir: String, upper_dir: String) -> Dictionary:
	if not DirAccess.dir_exists_absolute(upper_dir):
		return {"ok": true, "added": [], "modified": [], "deleted": [], "symlinks": [], "unsafe_names": [], "oversized": [], "total_bytes": 0}
	var py := """
import filecmp, json, os, stat, sys
base, upper = sys.argv[1], sys.argv[2]
max_file = int(sys.argv[3])
ignored = {'.godot', '.grove_logs', '.grove_ref'}
added, modified, deleted_set, symlinks, unsafe_names, oversized = [], [], set(), [], [], []
upper_files = set()
total_bytes = 0

def bad_name(rel_p):
    if '\\\\' in rel_p:
        return True
    for ch in rel_p:
        o = ord(ch)
        if o < 32 or o == 127:
            return True
    for seg in rel_p.split('/'):
        if seg in ('', '.', '..'):
            return True
    return False

def walk_base_files(rel_dir):
    out = []
    bdir = os.path.join(base, rel_dir) if rel_dir else base
    if not os.path.isdir(bdir) or os.path.islink(bdir):
        return out
    for r, ds, fs in os.walk(bdir):
        rr = os.path.relpath(r, base)
        if rr == '.':
            ds[:] = [d for d in ds if d not in ignored]
        for fn in fs:
            rel = fn if rr == '.' else os.path.join(rr, fn)
            rel_p = rel.replace(os.sep, '/')
            top = rel_p.split('/')[0]
            if top in ignored or rel_p.endswith('.uid'):
                continue
            out.append(rel_p)
    return out

def is_opaque_dir(path):
    try:
        for attr in os.listxattr(path):
            if attr in ('user.overlay.opaque', 'trusted.overlay.opaque'):
                if os.getxattr(path, attr) == b'y':
                    return True
    except OSError:
        pass
    return False

opaque_dirs = []
for root, dirs, files in os.walk(upper):
    rel_root = os.path.relpath(root, upper)
    if rel_root == '.':
        dirs[:] = [d for d in dirs if d not in ignored]
    else:
        rr_posix = rel_root.replace(os.sep, '/')
        if bad_name(rr_posix):
            unsafe_names.append(rr_posix)
        if is_opaque_dir(root):
            opaque_dirs.append(rr_posix)
        # If a regular file in base was replaced by a directory in upper, mark that base file deleted.
        bp_dir = os.path.join(base, rel_root)
        if os.path.isfile(bp_dir) and not os.path.islink(bp_dir):
            deleted_set.add(rr_posix)
    for name in sorted(files + dirs):
        p = os.path.join(root, name)
        rel = name if rel_root == '.' else os.path.join(rel_root, name)
        rel_posix = rel.replace(os.sep, '/')
        top = rel_posix.split('/')[0]
        if top in ignored or rel_posix.endswith('.uid'):
            continue
        if bad_name(rel_posix):
            unsafe_names.append(rel_posix)
            continue
        st = os.lstat(p)
        if stat.S_ISLNK(st.st_mode):
            symlinks.append(rel_posix)
        elif stat.S_ISCHR(st.st_mode) and st.st_rdev == 0:
            bp = os.path.join(base, rel)
            if os.path.isdir(bp) and not os.path.islink(bp):
                for bf in walk_base_files(rel):
                    deleted_set.add(bf)
            else:
                deleted_set.add(rel_posix)
        elif stat.S_ISREG(st.st_mode):
            upper_files.add(rel_posix)
            total_bytes += st.st_size
            if st.st_size > max_file:
                oversized.append({'rel': rel_posix, 'bytes': st.st_size})
            bp = os.path.join(base, rel)
            if os.path.isdir(bp) and not os.path.islink(bp):
                # Directory in base was replaced by a regular file in upper:
                # delete all old files inside that folder first, then add this file.
                for bf in walk_base_files(rel):
                    deleted_set.add(bf)
                added.append(rel_posix)
            elif os.path.exists(bp):
                modified.append(rel_posix)
            else:
                added.append(rel_posix)
        elif not stat.S_ISDIR(st.st_mode):
            symlinks.append(rel_posix)

for odir in opaque_dirs:
    for bf in walk_base_files(odir):
        if bf not in upper_files:
            deleted_set.add(bf)

touched_assets = set(added) | set(modified)
skipped_imports = [r for r in modified if r.endswith('.import') and r[:-7] not in touched_assets]
modified = [r for r in modified if r not in skipped_imports]
print(json.dumps({
    'ok': True,
    'added': sorted(added),
    'modified': sorted(modified),
    'deleted': sorted(deleted_set),
    'symlinks': sorted(symlinks),
    'unsafe_names': sorted(set(unsafe_names)),
    'oversized': oversized,
    'total_bytes': total_bytes,
    'changed_import_settings': [r for r in skipped_imports if not filecmp.cmp(os.path.join(base, r), os.path.join(upper, r), shallow=False)]
}))
"""
	var r := BoxIO.exec_capture(PYTHON, PackedStringArray(["-c", py, base_dir, upper_dir, str(BoxIO.DEFAULT_MAX_READ_BYTES)]), 8 * 1024 * 1024)
	if not r.ok or str(r.output).strip_edges().is_empty():
		return {"ok": false, "error": "Could not scan overlay changes."}
	var parsed = JSON.parse_string(str(r.output).strip_edges())
	if not parsed is Dictionary:
		return {"ok": false, "error": "Invalid overlay scan output."}
	return parsed

# Remove a directory tree cleanly, fixing overlayfs mode-000 work/work dirs first.
static func remove_tree(abs_dir: String) -> void:
	if not BoxIO.safe_host_path(abs_dir) or not DirAccess.dir_exists_absolute(abs_dir):
		return
	BoxIO.exec_capture("/usr/bin/chmod", ["-R", "u+rwx", "--", abs_dir])
	BoxIO.exec_capture("/usr/bin/rm", ["-rf", "--", abs_dir])
