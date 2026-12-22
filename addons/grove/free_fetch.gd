@tool
extends RefCounted
## Host-side HTTPS downloader and wheel-only Python tool unpacker.
## Programs inside bwrap have zero network. Grove itself fetches only public
## HTTPS addresses (port 443, GET, no cookies/auth), re-checks every redirect
## against loopback/LAN/link-local/metadata IP ranges, pins the checked IP to
## prevent DNS rebinding, records provenance + model-stated license outside
## /work in downloads.json, and unpacks Python packages from pre-built wheels
## only (never executing setup.py / sdists on the host).

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")
const MAX_REDIRECTS := 5
const MAX_URL_LEN := 2048
const CONNECT_TIMEOUT_MS := 25000
const DEFAULT_PYTHON_PACKAGES := ["numpy", "scipy"]

static func parse_https_url(raw: String) -> Dictionary:
	var url := raw.strip_edges()
	if url.is_empty() or url.length() > MAX_URL_LEN:
		return {"ok": false, "error": "URL is empty or exceeds %d characters." % MAX_URL_LEN}
	for i in url.length():
		var c := url.unicode_at(i)
		if c <= 32 or c >= 127:
			return {"ok": false, "error": "URL contains invalid whitespace or non-ASCII characters."}
	if not url.begins_with("https://"):
		return {"ok": false, "error": "Only public https:// URLs are allowed (got %s)." % url.left(32)}
	var rest := url.substr(8)
	var slash := rest.find("/")
	var authority := rest if slash < 0 else rest.substr(0, slash)
	var path := "/" if slash < 0 else rest.substr(slash)
	var hash_at := path.find("#")
	if hash_at >= 0: path = path.substr(0, hash_at)
	if path.is_empty(): path = "/"
	if "@" in authority or authority.is_empty():
		return {"ok": false, "error": "URL must not contain credentials or an empty host."}
	var host := authority
	var port := 443
	if authority.begins_with("["):
		var rb := authority.find("]")
		if rb < 0: return {"ok": false, "error": "Malformed IPv6 host in URL."}
		host = authority.substr(1, rb - 1)
		var tail := authority.substr(rb + 1)
		if tail == ":443": port = 443
		elif not tail.is_empty():
			return {"ok": false, "error": "Only default HTTPS port 443 is allowed."}
	elif ":" in authority:
		var colon := authority.rfind(":")
		host = authority.substr(0, colon)
		var pstr := authority.substr(colon + 1)
		if pstr != "443":
			return {"ok": false, "error": "Only default HTTPS port 443 is allowed."}
	if host.is_empty() or host.to_lower() == "localhost" or host.to_lower().ends_with(".localhost") or host.to_lower().ends_with(".local"):
		return {"ok": false, "error": "Refused local hostname: %s" % host}
	return {"ok": true, "url": url, "host": host.to_lower(), "port": port, "path": path}

static func _ipv4_public(ip: String) -> bool:
	var parts := ip.split(".")
	if parts.size() != 4: return false
	var oct := []
	for p in parts:
		if not p.is_valid_int(): return false
		var n := int(p)
		if n < 0 or n > 255: return false
		oct.append(n)
	var a: int = oct[0]
	var b: int = oct[1]
	var c: int = oct[2]
	if a == 0: return false                       # 0.0.0.0/8 unspecified
	if a == 10: return false                      # 10.0.0.0/8 private
	if a == 100 and b >= 64 and b <= 127: return false # 100.64.0.0/10 CGNAT
	if a == 127: return false                     # 127.0.0.0/8 loopback
	if a == 169 and b == 254: return false        # 169.254.0.0/16 link-local / metadata
	if a == 172 and b >= 16 and b <= 31: return false  # 172.16.0.0/12 private
	if a == 192 and b == 0 and c == 0: return false    # 192.0.0.0/24 IETF protocol
	if a == 192 and b == 0 and c == 2: return false    # 192.0.2.0/24 TEST-NET-1
	if a == 192 and b == 168: return false        # 192.168.0.0/16 private LAN
	if a == 198 and (b == 18 or b == 19): return false # 198.18.0.0/15 benchmark
	if a == 198 and b == 51 and c == 100: return false # TEST-NET-2
	if a == 203 and b == 0 and c == 113: return false  # TEST-NET-3
	if a >= 224: return false                     # 224.0.0.0/4 multicast + 240.0.0.0/4 reserved
	return true

static func is_public_ip(raw_ip: String) -> bool:
	var ip := raw_ip.strip_edges().to_lower()
	if ip.is_empty(): return false
	if "%" in ip: ip = ip.get_slice("%", 0)
	if not (":" in ip):
		return _ipv4_public(ip)
	if ip == "::" or ip == "::1": return false
	if ip.begins_with("::ffff:"):
		return _ipv4_public(ip.substr(7))
	# Expand leading hextet for prefix checks.
	var first := ip.get_slice(":", 0)
	if first.is_empty():
		return false # Leading :: other than handled above (unspecified/reserved)
	if not first.is_valid_hex_number(false): return false
	var hi := first.hex_to_int()
	if (hi & 0xfe00) == 0xfc00: return false # fc00::/7 unique local (private)
	if (hi & 0xffc0) == 0xfe80: return false # fe80::/10 link-local
	if (hi & 0xff00) == 0xff00: return false # ff00::/8 multicast
	if hi == 0x0100: return false            # discard prefix
	if hi == 0x2001 and ip.begins_with("2001:db8"): return false # documentation
	return true

static func resolve_public_ip(host: String, resolver: Callable = Callable()) -> Dictionary:
	# Literal IP addresses checked directly without DNS.
	if host.is_valid_ip_address():
		if not is_public_ip(host):
			return {"ok": false, "error": "Refused non-public IP address: %s" % host}
		return {"ok": true, "ip": host, "all": [host]}
	var addrs: Array = resolver.call(host) if resolver.is_valid() else Array(IP.resolve_hostname_addresses(host))
	if addrs.is_empty():
		return {"ok": false, "error": "Could not resolve hostname: %s" % host}
	var chosen := ""
	for raw in addrs:
		var a := str(raw).strip_edges()
		if not is_public_ip(a):
			return {"ok": false, "error": "Refused host %s: resolves to non-public address %s." % [host, a]}
		if chosen.is_empty() and not (":" in a):
			chosen = a
	if chosen.is_empty():
		chosen = str(addrs[0]).strip_edges()
	return {"ok": true, "ip": chosen, "all": addrs}

static func _resolve_redirect(base_url: Dictionary, location: String) -> String:
	var loc := location.strip_edges()
	if loc.begins_with("https://") or loc.begins_with("http://") or "://" in loc:
		return loc
	if loc.begins_with("//"):
		return "https:" + loc
	if loc.begins_with("/"):
		return "https://%s%s" % [base_url.host, loc]
	var dir_path: String = base_url.path.get_base_dir()
	if not dir_path.ends_with("/"): dir_path += "/"
	return "https://%s%s%s" % [base_url.host, dir_path, loc]

# Fetch a public HTTPS URL directly to its pinned IP, checking every redirect.
# Optional opts.transport callable allows offline unit tests to simulate
# redirects and responses without touching the network.
static func fetch_bytes(host_node: Node, url: String, opts: Dictionary = {}) -> Dictionary:
	var current_url := url
	var resolver: Callable = opts.get("resolver", Callable())
	var transport: Callable = opts.get("transport", Callable())
	var cancelled: Callable = opts.get("cancelled", Callable())
	for hop in MAX_REDIRECTS + 1:
		var parsed := parse_https_url(current_url)
		if not parsed.ok: return parsed
		var dns := resolve_public_ip(parsed.host, resolver)
		if not dns.ok: return dns
		var resp: Dictionary
		if transport.is_valid():
			resp = transport.call(parsed, dns.ip)
		else:
			resp = await _http_get_pinned(host_node, parsed, dns.ip, cancelled)
		if not resp.get("ok", false):
			return resp
		var status: int = int(resp.get("status", 0))
		if status in [301, 302, 303, 307, 308]:
			if hop >= MAX_REDIRECTS:
				return {"ok": false, "error": "Too many redirects fetching %s." % url}
			var loc := str(resp.get("location", "")).strip_edges()
			if loc.is_empty():
				return {"ok": false, "error": "Redirect response missing Location header."}
			current_url = _resolve_redirect(parsed, loc)
			continue
		if status < 200 or status >= 300:
			return {"ok": false, "error": "HTTP %d fetching %s." % [status, current_url]}
		var bytes: PackedByteArray = resp.get("bytes", PackedByteArray())
		var h := HashingContext.new()
		h.start(HashingContext.HASH_SHA256)
		h.update(bytes)
		return {
			"ok": true,
			"url": url,
			"final_url": current_url,
			"status": status,
			"content_type": str(resp.get("content_type", "")),
			"bytes": bytes,
			"sha256": h.finish().hex_encode()
		}
	return {"ok": false, "error": "Too many redirects."}

static func _http_get_pinned(host_node: Node, parsed: Dictionary, ip: String, cancelled: Callable) -> Dictionary:
	var client := HTTPClient.new()
	var tls := TLSOptions.client(null, parsed.host)
	var err := client.connect_to_host(ip, parsed.port, tls)
	if err != OK:
		return {"ok": false, "error": "Could not connect to %s (%s)." % [parsed.host, ip]}
	var deadline := Time.get_ticks_msec() + CONNECT_TIMEOUT_MS
	while client.get_status() in [HTTPClient.STATUS_CONNECTING, HTTPClient.STATUS_RESOLVING]:
		client.poll()
		if cancelled.is_valid() and cancelled.call():
			client.close(); return {"ok": false, "error": "Cancelled."}
		if Time.get_ticks_msec() > deadline:
			client.close(); return {"ok": false, "error": "Timed out connecting to %s." % parsed.host}
		if host_node and host_node.is_inside_tree(): await host_node.get_tree().process_frame
		else: OS.delay_msec(10)
	if client.get_status() != HTTPClient.STATUS_CONNECTED:
		client.close()
		return {"ok": false, "error": "TLS connection failed for %s." % parsed.host}
	var headers := PackedStringArray([
		"Host: " + parsed.host,
		"User-Agent: Grove/1.0",
		"Accept: */*",
		"Connection: close"
	])
	err = client.request(HTTPClient.METHOD_GET, parsed.path, headers)
	if err != OK:
		client.close()
		return {"ok": false, "error": "HTTP request failed for %s." % parsed.url}
	while client.get_status() == HTTPClient.STATUS_REQUESTING:
		client.poll()
		if cancelled.is_valid() and cancelled.call():
			client.close(); return {"ok": false, "error": "Cancelled."}
		if host_node and host_node.is_inside_tree(): await host_node.get_tree().process_frame
		else: OS.delay_msec(10)
	if client.get_status() not in [HTTPClient.STATUS_BODY, HTTPClient.STATUS_CONNECTED]:
		client.close()
		return {"ok": false, "error": "Connection closed before response from %s." % parsed.host}
	var status := client.get_response_code()
	var rh := client.get_response_headers_as_dictionary()
	var location := ""
	var content_type := ""
	for k in rh:
		var lk := str(k).to_lower()
		if lk == "location": location = str(rh[k])
		elif lk == "content-type": content_type = str(rh[k])
	var body := PackedByteArray()
	if status not in [301, 302, 303, 307, 308]:
		client.read_chunk_size = 262144
		var last_yield := Time.get_ticks_msec()
		while client.get_status() == HTTPClient.STATUS_BODY:
			client.poll()
			var chunk := client.read_response_body_chunk()
			if not chunk.is_empty(): body.append_array(chunk)
			if cancelled.is_valid() and cancelled.call():
				client.close(); return {"ok": false, "error": "Cancelled."}
			if chunk.is_empty() or Time.get_ticks_msec() - last_yield >= 16:
				last_yield = Time.get_ticks_msec()
				if host_node and host_node.is_inside_tree(): await host_node.get_tree().process_frame
				else: OS.delay_msec(5)
	client.close()
	return {"ok": true, "status": status, "location": location, "content_type": content_type, "bytes": body}

static func load_ledger(ledger_path: String) -> Array:
	if ledger_path.is_empty(): return []
	var r := BoxIO.read_plain_json(ledger_path.get_base_dir(), ledger_path.get_file())
	return r.data if (r.ok and r.data is Array) else []

static func record_download(ledger_path: String, entry: Dictionary) -> void:
	if ledger_path.is_empty(): return
	var rows := load_ledger(ledger_path)
	rows = rows.filter(func(r): return not (r is Dictionary and str(r.get("as", "")) == str(entry.get("as", "")) and str(r.get("kind", "asset")) == str(entry.get("kind", "asset"))))
	rows.append(entry)
	BoxIO.write_host_file_safe(ledger_path, (JSON.stringify(rows, "  ") + "\n").to_utf8_buffer())

# Fetch one model-requested file into dest_root/<rel_as> and record provenance
# outside /work in ledger_path.
static func fetch_to_work(host_node: Node, dest_root: String, spec: Dictionary, ledger_path: String, opts: Dictionary = {}) -> Dictionary:
	var url := str(spec.get("url", "")).strip_edges()
	var rel_as := str(spec.get("as", "")).strip_edges()
	if rel_as.is_empty():
		return {"ok": false, "error": "Each fetch entry needs an 'as' relative path (e.g. downloads/file.glb)."}
	if not rel_as.begins_with("downloads/"):
		rel_as = "downloads/" + rel_as
	var safe := BoxIO.safe_rel_path(dest_root, rel_as)
	if not safe.ok: return safe
	var res := await fetch_bytes(host_node, url, opts)
	if not res.ok: return res
	var wr := BoxIO.write_regular_bytes(dest_root, rel_as, res.bytes)
	if not wr.ok:
		return {"ok": false, "error": "Could not save downloaded file to %s: %s" % [safe.rel, wr.error]}
	var license_str := str(spec.get("license", "")).strip_edges()
	if license_str.is_empty(): license_str = "Unknown (not stated by model)"
	var entry := {
		"kind": "asset",
		"as": safe.rel,
		"url": res.url,
		"final_url": res.final_url,
		"sha256": res.sha256,
		"bytes": res.bytes.size(),
		"content_type": res.content_type,
		"license": license_str,
		"license_verified": false,
		"note": str(spec.get("note", "")).strip_edges(),
		"fetched_at": Time.get_datetime_string_from_system(true, true) + "Z"
	}
	record_download(ledger_path, entry)
	return {"ok": true, "entry": entry}

# Unpack a pre-built Python wheel (.whl zip) into tools_py_dir with strict
# zip-slip and symlink protection. Never executes any code on the host.
static func unpack_wheel_bytes(whl_bytes: PackedByteArray, tools_py_dir: String) -> Dictionary:
	DirAccess.make_dir_recursive_absolute(tools_py_dir)
	var tmp := OS.get_temp_dir().path_join("grove-whl-%d-%d.whl" % [OS.get_process_id(), Time.get_ticks_usec()])
	var wf := FileAccess.open(tmp, FileAccess.WRITE)
	if wf == null: return {"ok": false, "error": "Could not stage wheel archive."}
	wf.store_buffer(whl_bytes)
	wf.close()
	var zr := ZIPReader.new()
	if zr.open(tmp) != OK:
		DirAccess.remove_absolute(tmp)
		return {"ok": false, "error": "Not a valid wheel (.whl) archive."}
	var unpacked := 0
	var err_msg := ""
	for raw_name in zr.get_files():
		var name := str(raw_name)
		if name.ends_with("/"): continue
		var data := zr.read_file(name)
		var wr := BoxIO.write_regular_bytes(tools_py_dir, name, data)
		if not wr.ok:
			err_msg = "Refused unsafe wheel entry: %s (%s)" % [name, wr.error]
			break
		unpacked += 1
	zr.close()
	DirAccess.remove_absolute(tmp)
	if not err_msg.is_empty():
		return {"ok": false, "error": err_msg}
	return {"ok": true, "files": unpacked}

static func _pick_wheel(urls: Array, py_tag: String, abi_tag: String, arch: String) -> Dictionary:
	# Accept only Linux bdist_wheel or pure-Python wheels (never sdist/setup.py,
	# never macOS/Windows/musllinux wheels, and never free-threaded cp314t on
	# standard GIL Python).
	var exact := {}
	var abi3 := {}
	var pure := {}
	var exact_mid := "-%s-%s-" % [py_tag.to_lower(), abi_tag.to_lower()]
	var abi3_mid := "-abi3-"
	for u in urls:
		if not u is Dictionary or str(u.get("packagetype", "")) != "bdist_wheel": continue
		var fn := str(u.get("filename", ""))
		if not fn.ends_with(".whl"): continue
		var lfn := fn.to_lower()
		if lfn.ends_with("-none-any.whl"):
			pure = u
			continue
		var is_linux := ("manylinux" in lfn or "linux_" in lfn) and not ("musllinux" in lfn or "macosx" in lfn or "win32" in lfn or "win_amd64" in lfn)
		if not is_linux or not (arch.to_lower() in lfn):
			continue
		if exact_mid in lfn:
			exact = u
		elif abi3_mid in lfn and not (py_tag.to_lower() + "t") in lfn:
			abi3 = u
	if not exact.is_empty(): return exact
	if not abi3.is_empty(): return abi3
	return pure

# Ensure default scientific Python tools (e.g. numpy, scipy) are available in
# Grove's read-only wheel folder before the model's first turn, without ever
# binding $HOME or running setup.py.
static func ensure_python_packages(host_node: Node, packages: Array, tools_py_dir: String, ledger_path: String, opts: Dictionary = {}) -> Dictionary:
	if packages.is_empty():
		return {"ok": true, "installed": [], "errors": []}
	var tmp := OS.get_temp_dir().path_join("grove-pychk-%d-%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	DirAccess.make_dir_recursive_absolute(tmp)
	var check_code := "import importlib.util, json, sys\nprint(json.dumps([m for m in sys.argv[1:] if not importlib.util.find_spec(m)]))\n"
	var argv := [Sandbox.PYTHON, "-c", check_code]
	for p in packages: argv.append(str(p))
	var chk := await Sandbox.run_command(host_node, {
		"argv": argv,
		"work_dir": tmp,
		"tools_py_dir": tools_py_dir,
		"use_cgroup": false,
		"timeout_ms": 15000
	})
	Sandbox.remove_tree(tmp)
	var out_s := str(chk.get("output", "")).strip_edges()
	var parsed = JSON.parse_string(out_s) if not out_s.is_empty() else null
	var missing: Array = parsed if parsed is Array else packages
	var installed := []
	var errors := []
	for pkg in missing:
		var r := await install_python_wheel(host_node, str(pkg), tools_py_dir, ledger_path, opts)
		if r.ok: installed.append(str(pkg))
		else: errors.append("%s: %s" % [str(pkg), r.error])
	return {"ok": errors.is_empty(), "installed": installed, "missing_before": missing, "errors": errors}

static func install_python_wheel(host_node: Node, package_name: String, tools_py_dir: String, ledger_path: String, opts: Dictionary = {}) -> Dictionary:
	var pkg := package_name.strip_edges().to_lower()
	if not RegEx.create_from_string("^[a-z0-9][a-z0-9._-]{0,80}$").search(pkg):
		return {"ok": false, "error": "Invalid Python package name: %s" % package_name}
	var meta_url := "https://pypi.org/pypi/%s/json" % pkg
	var meta_res := await fetch_bytes(host_node, meta_url, opts)
	if not meta_res.ok: return meta_res
	var doc = JSON.parse_string(meta_res.bytes.get_string_from_utf8())
	if not doc is Dictionary or not doc.get("urls") is Array:
		return {"ok": false, "error": "Unexpected PyPI metadata for %s." % pkg}
	var py_ver := str(opts.get("py_tag", ""))
	var abi_tag := str(opts.get("abi_tag", ""))
	if py_ver.is_empty() or abi_tag.is_empty():
		var py_q := "import sys; t=f'cp{sys.version_info[0]}{sys.version_info[1]}'; ft=(hasattr(sys,'_is_gil_enabled') and not sys._is_gil_enabled()); print(t, t+('t' if ft else ''))"
		var pr := BoxIO.exec_capture(Sandbox.PYTHON, PackedStringArray(["-c", py_q]), 256)
		if pr.ok and not str(pr.output).strip_edges().is_empty():
			var parts := str(pr.output).strip_edges().split(" ", false)
			if parts.size() >= 2:
				if py_ver.is_empty(): py_ver = parts[0]
				if abi_tag.is_empty(): abi_tag = parts[1]
	if abi_tag.is_empty(): abi_tag = py_ver
	var arch := "x86_64" if Engine.get_architecture_name() == "x86_64" else Engine.get_architecture_name()
	var chosen := _pick_wheel(doc.urls, py_ver, abi_tag, arch)
	if chosen.is_empty():
		return {"ok": false, "error": "No pre-built Linux wheel (.whl) found for %s (%s %s); source packages are refused for safety." % [pkg, py_ver, arch]}
	var whl_url := str(chosen.get("url", ""))
	var expected_sha := str(chosen.get("digests", {}).get("sha256", "")).to_lower()
	var whl_res := await fetch_bytes(host_node, whl_url, opts)
	if not whl_res.ok: return whl_res
	if not expected_sha.is_empty() and whl_res.sha256 != expected_sha:
		return {"ok": false, "error": "SHA-256 mismatch for wheel %s." % str(chosen.get("filename", pkg))}
	var unpacked := unpack_wheel_bytes(whl_res.bytes, tools_py_dir)
	if not unpacked.ok: return unpacked
	var lic := str(doc.get("info", {}).get("license", "")).strip_edges()
	if lic.is_empty(): lic = "See PyPI package metadata (unverified)"
	var entry := {
		"kind": "python_wheel",
		"as": "tools/py/" + str(chosen.get("filename", pkg + ".whl")),
		"url": whl_res.url,
		"final_url": whl_res.final_url,
		"sha256": whl_res.sha256,
		"bytes": whl_res.bytes.size(),
		"license": lic.left(160),
		"license_verified": false,
		"note": "Python wheel %s unpacked read-only for sandbox" % pkg,
		"fetched_at": Time.get_datetime_string_from_system(true, true) + "Z"
	}
	record_download(ledger_path, entry)
	return {"ok": true, "entry": entry, "files": unpacked.files}

static func credits_text(ledger_path: String) -> String:
	var rows := load_ledger(ledger_path)
	var lines := PackedStringArray([
		"Downloaded files and packages (licenses are model-stated / unverified; check before distributing)",
		""
	])
	if rows.is_empty():
		lines.append("No external files downloaded.")
		return "\n".join(lines) + "\n"
	for r in rows:
		if not r is Dictionary: continue
		lines.append("%s" % str(r.get("as", "")))
		lines.append("  URL:     %s" % str(r.get("final_url", r.get("url", ""))))
		lines.append("  SHA-256: %s (%d bytes)" % [str(r.get("sha256", "")), int(r.get("bytes", 0))])
		lines.append("  License: %s [unverified]" % str(r.get("license", "Unknown")))
		if not str(r.get("note", "")).is_empty():
			lines.append("  Note:    %s" % str(r.note))
		lines.append("")
	return "\n".join(lines) + "\n"
