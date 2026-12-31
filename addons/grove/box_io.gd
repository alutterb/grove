@tool
extends RefCounted
## Single host-side security boundary for everything Grove reads from, writes to,
## executes around, or displays from a sandboxed free-making project.
##
## Rules enforced here:
## 1. Never invoke a shell (/bin/sh): exec_capture uses OS.execute_with_pipe directly.
## 2. Never follow symlinks and never open FIFOs/devices/sockets: every read or
##    write under a root checks every path component for symlinks and requires a
##    regular file (or atomic temp+rename on write) with a hard byte cap.
## 3. Never pass disguised files as pictures: read_verified_image decodes the
##    bytes into a real non-empty Image before returning them.
## 4. Never parse BBCode/tags on model or box text: show_plain_text always uses
##    RichTextLabel.add_text with bbcode_enabled = false (never append_text).

const DEFAULT_MAX_READ_BYTES := 64 * 1024 * 1024  # 64 MiB
const DEFAULT_MAX_IMAGE_BYTES := 32 * 1024 * 1024 # 32 MiB
const DEFAULT_MAX_JSON_BYTES := 16 * 1024 * 1024  # 16 MiB
const MAX_IMAGE_DIM := 4096
const MAX_IMAGE_PIXELS := 16777216 # 4096 x 4096 (max 64 MiB RGBA uncompressed)
const MAX_MODEL_IMAGES := 16

static var _model_images := {} # path -> {"stamp": [time, size], "mime_type", "data"}, oldest first

# Only run work on detached data here. Scene access, cancellation and
# publishing the new item list stay on the main thread.
static func in_background(host: Node, work: Callable) -> Variant:
	if not is_instance_valid(host) or not host.is_inside_tree():
		return work.call()
	var thread := Thread.new()
	if thread.start(work) != OK:
		return work.call()
	var tree := host.get_tree()
	while thread.is_alive():
		await tree.process_frame
	return thread.wait_to_finish()

static func is_safe_name_segment(seg: String) -> bool:
	if seg.is_empty() or seg == "." or seg == ".." or "/" in seg or "\\" in seg:
		return false
	for i in seg.length():
		var c := seg.unicode_at(i)
		if c < 32 or c == 127:
			return false
	return true

# The only ids Grove records in active_overlay.json (see FreeMake.open_overlay).
# That file travels with a game folder, so any other id in it is refused.
static func is_overlay_id(id: String) -> bool:
	return RegEx.create_from_string("\\Ajob-[0-9]+-[0-9a-f]{8}\\z").search(id) != null

# Run a host executable directly without invoking /bin/sh. On Linux every GDScript
# OS.execute form goes through /bin/sh, which runs $(...) and backticks inside arguments.
# Streams output with a hard memory cap so noisy processes cannot exhaust host RAM.
static func exec_capture(exe: String, args: PackedStringArray, max_bytes: int = 1048576) -> Dictionary:
	var info := OS.execute_with_pipe(exe, args, true)
	if info.is_empty() or int(info.get("pid", -1)) <= 0:
		return {"ok": false, "exit_code": -1, "output": "", "truncated": false}
	var pid: int = int(info.pid)
	var stdio: FileAccess = info.stdio
	var stderr_f: FileAccess = info.stderr
	var state := {"chunks": PackedByteArray(), "truncated": false, "mutex": Mutex.new()}
	var drain := func(fa: FileAccess):
		if fa == null: return
		while fa.is_open():
			var buf := fa.get_buffer(4096)
			if buf.is_empty(): break
			state.mutex.lock()
			var cur_sz: int = state.chunks.size()
			if cur_sz < max_bytes:
				var take := mini(buf.size(), max_bytes - cur_sz)
				if take == buf.size():
					state.chunks.append_array(buf)
				else:
					state.chunks.append_array(buf.slice(0, take))
					state.truncated = true
			else:
				state.truncated = true
			state.mutex.unlock()
	var t1 := Thread.new(); t1.start(drain.bind(stdio))
	var t2 := Thread.new(); t2.start(drain.bind(stderr_f))
	while OS.is_process_running(pid):
		OS.delay_msec(5)
	t1.wait_to_finish()
	t2.wait_to_finish()
	if stdio and stdio.is_open(): stdio.close()
	if stderr_f and stderr_f.is_open(): stderr_f.close()
	var code := OS.get_process_exit_code(pid)
	return {
		"ok": code == 0,
		"exit_code": code,
		"output": state.chunks.get_string_from_utf8(),
		"truncated": bool(state.truncated)
	}

static func is_symlink(abs_path: String) -> bool:
	var p := abs_path.simplify_path().trim_suffix("/")
	if p.is_empty() or p == "/": return false
	var d := DirAccess.open(p.get_base_dir())
	return d != null and d.is_link(p.get_file())

static func is_regular_non_symlink(abs_path: String) -> bool:
	if abs_path.is_empty() or is_symlink(abs_path): return false
	return FileAccess.file_exists(abs_path)

static func _fs_root(path: String) -> String:
	return path.get_slice("/", 0) + "/" if OS.get_name() == "Windows" else "/"

# Resolve every link in a trusted absolute path, keeping missing components.
# Never use this on names a sandboxed game can change. Paths that are not
# normalized, or loop, come back unchanged so safe_host_path refuses them.
static func real_path(path: String) -> String:
	var clean := path.trim_suffix("/")
	var cur := _fs_root(clean)
	if clean != clean.simplify_path() or not clean.begins_with(cur): return path
	var pending := clean.trim_prefix(cur).split("/", false)
	var links := 0
	while not pending.is_empty():
		var part := pending[0]
		pending.remove_at(0)
		if part == ".": continue
		if part == "..":
			cur = cur.get_base_dir()
			continue
		var dir := DirAccess.open(cur)
		if dir == null or not dir.is_link(part):
			cur = cur.path_join(part)
			continue
		links += 1
		if links > 40: return path
		var target := dir.read_link(part)
		if target.is_absolute_path():
			cur = _fs_root(target)
			target = target.trim_prefix(cur)
		pending = target.split("/", false) + pending
	return cur

# Check the unsimplified absolute name. With no dot segments or links each
# existing component has exactly its lexical location, and a missing suffix can
# only be created under that same parent. The system's temporary folder is
# trusted, so it may itself be reached through a link; nothing below it may.
static func safe_host_path(path: String) -> bool:
	var clean := path.trim_suffix("/")
	if clean.is_empty() or not clean.is_absolute_path() or clean != clean.simplify_path():
		return false
	var temp := OS.get_temp_dir().trim_suffix("/") + "/"
	if clean.begins_with(temp):
		return safe_rel_path(real_path(temp), clean.trim_prefix(temp)).ok
	var root := _fs_root(clean)
	if not clean.begins_with(root): return false
	return safe_rel_path(root, clean.trim_prefix(root)).ok

# Strict relative path validator: rejects absolute paths, .., backslashes,
# control bytes, and any symlink in any existing path component under root_abs.
static func safe_rel_path(root_abs: String, rel: String) -> Dictionary:
	if rel.is_empty() or rel.begins_with("/") or "\\" in rel:
		return {"ok": false, "error": "Path must be relative: %s" % rel}
	for i in rel.length():
		var c := rel.unicode_at(i)
		if c < 32 or c == 127:
			return {"ok": false, "error": "Invalid control character in path."}
	var parts := rel.split("/", false)
	if parts.is_empty():
		return {"ok": false, "error": "Empty path."}
	for part in parts:
		if part == "." or part == ".." or part.is_empty():
			return {"ok": false, "error": "Path cannot traverse outside root: %s" % rel}
	var clean := "/".join(parts)
	var base := root_abs.simplify_path()
	if base.is_empty() or not DirAccess.dir_exists_absolute(base) or is_symlink(base):
		return {"ok": false, "error": "Missing or unsafe root folder."}
	var cur := base
	for part in parts:
		var d := DirAccess.open(cur)
		if d == null:
			if DirAccess.dir_exists_absolute(cur):
				return {"ok": false, "error": "Cannot inspect folder: %s" % cur}
			break
		if d.is_link(part):
			return {"ok": false, "error": "Refused symlink inside workspace: %s" % clean}
		cur = cur.path_join(part)
	return {"ok": true, "rel": clean, "abs": base.path_join(clean)}

# Read an ordinary regular file under root_abs. Refuses symlinks, FIFOs,
# devices, directories, and oversized files.
static func read_regular_bytes(root_abs: String, rel: String, max_bytes: int = DEFAULT_MAX_READ_BYTES) -> Dictionary:
	var checked := safe_rel_path(root_abs, rel)
	if not checked.ok: return checked
	var abs_p: String = checked.abs
	if is_symlink(abs_p):
		return {"ok": false, "error": "Refused symlink: %s" % checked.rel}
	if not is_regular_non_symlink(abs_p):
		return {"ok": false, "error": "Not a regular file: %s" % checked.rel}
	var f := FileAccess.open(abs_p, FileAccess.READ)
	if f == null:
		return {"ok": false, "error": "Could not open %s." % checked.rel}
	var sz := f.get_length()
	if sz > max_bytes:
		f.close()
		return {"ok": false, "error": "File exceeds size limit (%d bytes): %s" % [max_bytes, checked.rel]}
	var data := f.get_buffer(sz)
	f.close()
	return {"ok": true, "rel": checked.rel, "abs": abs_p, "bytes": data}

static func read_regular_text(root_abs: String, rel: String, max_bytes: int = DEFAULT_MAX_READ_BYTES) -> Dictionary:
	var r := read_regular_bytes(root_abs, rel, max_bytes)
	if not r.ok: return r
	return {"ok": true, "rel": r.rel, "abs": r.abs, "text": r.bytes.get_string_from_utf8()}

static func _be16(b: PackedByteArray, off: int) -> int:
	return (int(b[off]) << 8) | int(b[off + 1])

static func _be32(b: PackedByteArray, off: int) -> int:
	return (int(b[off]) << 24) | (int(b[off + 1]) << 16) | (int(b[off + 2]) << 8) | int(b[off + 3])

# Inspect raw image header magic + dimensions BEFORE calling Godot's decoder so
# disguised non-images and 16384x16384 pixel bombs are rejected with zero RAM spike.
static func probe_image_header(bytes: PackedByteArray, ext: String) -> Dictionary:
	var n := bytes.size()
	if ext == "png":
		if n < 24: return {"ok": false, "error": "Truncated PNG header."}
		if bytes[0] != 0x89 or bytes[1] != 0x50 or bytes[2] != 0x4E or bytes[3] != 0x47 or bytes[4] != 0x0D or bytes[5] != 0x0A or bytes[6] != 0x1A or bytes[7] != 0x0A:
			return {"ok": false, "error": "Invalid PNG signature."}
		if bytes[12] != 0x49 or bytes[13] != 0x48 or bytes[14] != 0x44 or bytes[15] != 0x52:
			return {"ok": false, "error": "Missing PNG IHDR chunk."}
		return {"ok": true, "width": _be32(bytes, 16), "height": _be32(bytes, 20)}
	if ext == "jpg" or ext == "jpeg":
		if n < 4 or bytes[0] != 0xFF or bytes[1] != 0xD8:
			return {"ok": false, "error": "Invalid JPEG signature."}
		var pos := 2
		while pos + 4 <= n:
			if bytes[pos] != 0xFF:
				pos += 1; continue
			while pos < n and bytes[pos] == 0xFF: pos += 1
			if pos >= n: break
			var marker := int(bytes[pos]); pos += 1
			if marker == 0xD9 or marker == 0xDA: break # EOI / SOS
			if marker == 0x00 or marker == 0x01 or (marker >= 0xD0 and marker <= 0xD8): continue # stuffed / TEM / RST / SOI
			if pos + 2 > n: break
			var seg_len := _be16(bytes, pos)
			if seg_len < 2 or pos + seg_len > n: break
			if marker in [0xC0, 0xC1, 0xC2, 0xC3, 0xC5, 0xC6, 0xC7, 0xC9, 0xCA, 0xCB, 0xCD, 0xCE, 0xCF]:
				if seg_len >= 7:
					return {"ok": true, "height": _be16(bytes, pos + 3), "width": _be16(bytes, pos + 5)}
			pos += seg_len
		return {"ok": false, "error": "JPEG header missing SOF dimensions."}
	if ext == "webp":
		if n < 30: return {"ok": false, "error": "Truncated WebP header."}
		if bytes.slice(0, 4).get_string_from_ascii() != "RIFF" or bytes.slice(8, 12).get_string_from_ascii() != "WEBP":
			return {"ok": false, "error": "Invalid WebP signature."}
		var chunk := bytes.slice(12, 16).get_string_from_ascii()
		if chunk == "VP8 " and n >= 30:
			var w := (int(bytes[26]) | (int(bytes[27]) << 8)) & 0x3FFF
			var h := (int(bytes[28]) | (int(bytes[29]) << 8)) & 0x3FFF
			return {"ok": true, "width": w, "height": h}
		if chunk == "VP8L" and n >= 25:
			var bits := int(bytes[21]) | (int(bytes[22]) << 8) | (int(bytes[23]) << 16) | (int(bytes[24]) << 24)
			return {"ok": true, "width": (bits & 0x3FFF) + 1, "height": ((bits >> 14) & 0x3FFF) + 1}
		if chunk == "VP8X" and n >= 30:
			var w := (int(bytes[24]) | (int(bytes[25]) << 8) | (int(bytes[26]) << 16)) + 1
			var h := (int(bytes[27]) | (int(bytes[28]) << 8) | (int(bytes[29]) << 16)) + 1
			return {"ok": true, "width": w, "height": h}
		return {"ok": false, "error": "Unsupported WebP chunk header."}
	return {"ok": false, "error": "Unsupported picture format."}

# Read and decode a real image file (PNG/JPEG/WebP) under root_abs. Refuses
# symlinks, non-regular files, disguised non-images, and oversized pixel bombs.
static func read_verified_image(root_abs: String, rel: String, max_bytes: int = DEFAULT_MAX_IMAGE_BYTES) -> Dictionary:
	var ext := rel.get_extension().to_lower()
	if ext not in ["png", "jpg", "jpeg", "webp"]:
		return {"ok": false, "error": "Unsupported picture format: %s" % rel}
	var r := read_regular_bytes(root_abs, rel, max_bytes)
	if not r.ok: return r
	var bytes: PackedByteArray = r.bytes
	if bytes.is_empty():
		return {"ok": false, "error": "Empty picture file: %s" % r.rel}
	var hdr := probe_image_header(bytes, ext)
	if not hdr.ok:
		return {"ok": false, "error": "Rejected picture %s: %s" % [r.rel, str(hdr.error)]}
	var hw := int(hdr.width)
	var hh := int(hdr.height)
	if hw <= 0 or hh <= 0 or hw > MAX_IMAGE_DIM or hh > MAX_IMAGE_DIM or hw * hh > MAX_IMAGE_PIXELS:
		return {"ok": false, "error": "Picture dimensions %dx%d exceed safe limit (%dx%d): %s" % [hw, hh, MAX_IMAGE_DIM, MAX_IMAGE_DIM, r.rel]}
	var img := Image.new()
	var err := ERR_FILE_CORRUPT
	if ext == "png":
		err = img.load_png_from_buffer(bytes)
	elif ext == "webp":
		err = img.load_webp_from_buffer(bytes)
	else:
		err = img.load_jpg_from_buffer(bytes)
	if err != OK or img.is_empty() or img.get_width() <= 0 or img.get_height() <= 0:
		return {"ok": false, "error": "File is not a valid %s image: %s" % [ext.to_upper(), r.rel]}
	var mime := "image/png" if ext == "png" else ("image/webp" if ext == "webp" else "image/jpeg")
	return {
		"ok": true,
		"rel": r.rel,
		"abs": r.abs,
		"mime_type": mime,
		"bytes": bytes,
		"image": img,
		"width": img.get_width(),
		"height": img.get_height()
	}

# A picture as it is sent to a model: PNGs without transparency as JPEG, about a
# fifth of the size. Every step sends the newest pictures again, so keep them encoded.
static func read_model_image(root_abs: String, rel: String) -> Dictionary:
	var checked := safe_rel_path(root_abs, rel)
	if not checked.ok: return checked
	var path: String = checked.abs
	var stamp := [FileAccess.get_modified_time(path), FileAccess.get_size(path)]
	if not _model_images.has(path) or _model_images[path].stamp != stamp:
		var r := read_verified_image(root_abs, rel)
		if not r.ok: return r
		var bytes: PackedByteArray = r.bytes
		if r.mime_type == "image/png" and r.image.detect_alpha() == Image.ALPHA_NONE:
			r.mime_type = "image/jpeg"
			bytes = r.image.save_jpg_to_buffer(0.9)
		_model_images.erase(path)
		_model_images[path] = {"stamp": stamp, "mime_type": r.mime_type, "data": Marshalls.raw_to_base64(bytes)}
		if _model_images.size() > MAX_MODEL_IMAGES: _model_images.erase(_model_images.keys()[0])
	return {"ok": true, "mime_type": _model_images[path].mime_type, "data": _model_images[path].data}

# Read and parse a regular UTF-8 JSON file without logging engine parse errors.
static func read_plain_json(root_abs: String, rel: String, max_bytes: int = DEFAULT_MAX_JSON_BYTES) -> Dictionary:
	var r := read_regular_text(root_abs, rel, max_bytes)
	if not r.ok: return r
	var j := JSON.new()
	if j.parse(r.text) != OK:
		return {"ok": false, "error": "Invalid JSON in %s at line %d: %s" % [r.rel, j.get_error_line(), j.get_error_message()]}
	return {"ok": true, "rel": r.rel, "abs": r.abs, "data": j.data}

# Atomically write a regular file under root_abs via sibling temp file + rename
# so an existing symlink at the target can never be followed or overwritten.
static func write_regular_bytes(root_abs: String, rel: String, data: PackedByteArray) -> Dictionary:
	var checked := safe_rel_path(root_abs, rel)
	if not checked.ok: return checked
	var parent: String = str(checked.abs).get_base_dir()
	if DirAccess.make_dir_recursive_absolute(parent) != OK:
		return {"ok": false, "error": "Could not create folder for %s." % checked.rel}
	checked = safe_rel_path(root_abs, rel)
	if not checked.ok: return checked
	var wr := write_host_file_safe(checked.abs, data)
	if not wr.ok: return wr
	return {"ok": true, "rel": checked.rel, "abs": checked.abs, "bytes": data.size()}

static func write_regular_text(root_abs: String, rel: String, text: String) -> Dictionary:
	return write_regular_bytes(root_abs, rel, text.to_utf8_buffer())

# Stream-copy a regular file safely in 1 MiB chunks via atomic sibling temp+rename
# so even user-confirmed >64 MiB assets copy without following symlinks or spiking RAM.
static func copy_regular_file(src_root: String, src_rel: String, dst_root: String, dst_rel: String) -> Dictionary:
	var sc := safe_rel_path(src_root, src_rel)
	if not sc.ok: return sc
	if not is_regular_non_symlink(str(sc.abs)):
		return {"ok": false, "error": "Not a regular file: %s" % str(sc.rel)}
	var dc := safe_rel_path(dst_root, dst_rel)
	if not dc.ok: return dc
	var parent: String = str(dc.abs).get_base_dir()
	if DirAccess.make_dir_recursive_absolute(parent) != OK:
		return {"ok": false, "error": "Could not create folder for %s." % str(dc.rel)}
	dc = safe_rel_path(dst_root, dst_rel)
	if not dc.ok: return dc
	var target: String = str(dc.abs)
	if is_symlink(parent) or is_symlink(target):
		return {"ok": false, "error": "Refused to write through symlink: %s" % str(dc.rel)}
	var rf := FileAccess.open(str(sc.abs), FileAccess.READ)
	if rf == null:
		return {"ok": false, "error": "Could not open %s." % str(sc.rel)}
	var tmp := parent.path_join(".grove_tmp_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var wf := FileAccess.open(tmp, FileAccess.WRITE)
	if wf == null:
		rf.close()
		return {"ok": false, "error": "Could not open temporary file for %s." % str(dc.rel)}
	var total := 0
	var write_err := OK
	while not rf.eof_reached():
		var chunk := rf.get_buffer(1048576)
		if chunk.is_empty(): break
		wf.store_buffer(chunk)
		write_err = wf.get_error()
		if write_err != OK: break
		total += chunk.size()
	var read_err := rf.get_error()
	rf.close()
	wf.flush()
	if write_err == OK: write_err = wf.get_error()
	var written_pos := wf.get_position()
	wf.close()
	var vf := FileAccess.open(tmp, FileAccess.READ)
	var actual_sz := vf.get_length() if vf != null else -1
	if vf != null: vf.close()
	if write_err != OK or (read_err != OK and read_err != ERR_FILE_EOF) or written_pos != total or actual_sz != total:
		DirAccess.remove_absolute(tmp)
		return {"ok": false, "error": "Write failed (disk full or I/O error) copying %s: wrote %d of %d bytes." % [str(dc.rel), actual_sz, total]}
	if is_symlink(target):
		DirAccess.remove_absolute(tmp)
		return {"ok": false, "error": "Refused to overwrite symlink: %s" % str(dc.rel)}
	if DirAccess.rename_absolute(tmp, target) != OK:
		DirAccess.remove_absolute(tmp)
		return {"ok": false, "error": "Could not commit file %s." % str(dc.rel)}
	return {"ok": true, "rel": str(dc.rel), "abs": target, "bytes": total}

# Write a host-owned file safely: refuses if target or parent is a symlink,
# verifies full write + flush (never renaming a half-written temp file on full disk),
# and commits via sibling temp file + atomic rename.
static func write_host_file_safe(abs_path: String, data: PackedByteArray) -> Dictionary:
	var target := abs_path.simplify_path()
	if target.is_empty():
		return {"ok": false, "error": "Empty target path."}
	var parent := target.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(parent) != OK:
		return {"ok": false, "error": "Could not create directory %s." % parent}
	if is_symlink(parent) or is_symlink(target):
		return {"ok": false, "error": "Refused to write through symlink: %s" % target}
	var tmp := parent.path_join(".grove_tmp_%d_%d" % [OS.get_process_id(), Time.get_ticks_usec()])
	var f := FileAccess.open(tmp, FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Could not open temporary file for %s." % target}
	f.store_buffer(data)
	var err1 := f.get_error()
	f.flush()
	var err2 := f.get_error()
	var pos := f.get_position()
	f.close()
	var vf := FileAccess.open(tmp, FileAccess.READ)
	var actual_sz := vf.get_length() if vf != null else -1
	if vf != null: vf.close()
	if err1 != OK or err2 != OK or pos != data.size() or actual_sz != data.size():
		DirAccess.remove_absolute(tmp)
		return {"ok": false, "error": "Write failed (disk full or I/O error) for %s: wrote %d of %d bytes." % [target.get_file(), actual_sz, data.size()]}
	if is_symlink(target):
		DirAccess.remove_absolute(tmp)
		return {"ok": false, "error": "Refused to overwrite symlink: %s" % target}
	if DirAccess.rename_absolute(tmp, target) != OK:
		DirAccess.remove_absolute(tmp)
		return {"ok": false, "error": "Could not commit file %s." % target}
	return {"ok": true, "abs": target, "bytes": data.size()}

# Append one complete line atomically-sized to a host-owned append-only log (e.g. JSONL).
# Refuses symlinks and verifies flush + byte count so disk-full failures are reported cleanly.
static func append_host_line_safe(abs_path: String, line_bytes: PackedByteArray) -> Dictionary:
	var target := abs_path.simplify_path()
	if target.is_empty():
		return {"ok": false, "error": "Empty target path."}
	var parent := target.get_base_dir()
	if DirAccess.make_dir_recursive_absolute(parent) != OK:
		return {"ok": false, "error": "Could not create directory %s." % parent}
	if is_symlink(parent) or is_symlink(target):
		return {"ok": false, "error": "Refused to append through symlink: %s" % target}
	var existed := FileAccess.file_exists(target)
	var f := FileAccess.open(target, FileAccess.READ_WRITE if existed else FileAccess.WRITE)
	if f == null:
		return {"ok": false, "error": "Could not open %s for append." % target}
	var orig_len := f.get_length() if existed else 0
	var payload := line_bytes
	if existed and orig_len > 0:
		f.seek(orig_len - 1)
		if f.get_8() != 10:
			payload = PackedByteArray([10]) + line_bytes
	if existed: f.seek_end(0)
	f.store_buffer(payload)
	var err1 := f.get_error()
	f.flush()
	var err2 := f.get_error()
	var end_pos := f.get_position()
	f.close()
	var vf := FileAccess.open(target, FileAccess.READ)
	var actual_sz := vf.get_length() if vf != null else -1
	if vf != null: vf.close()
	if err1 != OK or err2 != OK or end_pos != orig_len + payload.size() or actual_sz != orig_len + payload.size():
		return {"ok": false, "error": "Append failed (disk full or I/O error) for %s." % target.get_file()}
	return {"ok": true, "abs": target, "bytes": payload.size()}

# Display untrusted text from a model or sandboxed program in a RichTextLabel
# without ever evaluating BBCode / [img] tags (Godot's append_text parses [img]
# even when bbcode_enabled is false, so always use add_text!).
static func show_plain_text(label: RichTextLabel, text: String) -> void:
	if label == null: return
	label.bbcode_enabled = false
	label.clear()
	label.add_text(text)
