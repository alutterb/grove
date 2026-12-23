extends SceneTree
## The filter never lets a connection nobody reads fill up and block every other
## one, still wakes an idle one, and says why it closed a connection.

const BoxIO = preload("res://addons/grove/box_io.gd")
const Sandbox = preload("res://addons/grove/sandbox.gd")

const UNIT := """
import os, socket, struct, subprocess, sys, tempfile, time
def msg(oid, op, body): return struct.pack('<II', oid, ((8 + len(body)) << 16) | op) + body
def wls(s): b = s.encode() + b'\\0'; return struct.pack('<I', len(b)) + b + b'\\0' * (-len(b) % 4)
td = tempfile.mkdtemp(); up, li = td + '/up', td + '/li'
srv = socket.socket(socket.AF_UNIX); srv.bind(up); srv.listen(2)
p = subprocess.Popen([sys.executable, '-I', sys.argv[1], li, up], stderr=subprocess.PIPE)
for _ in range(100):
    if os.path.exists(li): break
    time.sleep(0.02)
def connect():
    c = socket.socket(socket.AF_UNIX); c.connect(li); u, _ = srv.accept()
    c.settimeout(3); u.settimeout(3)
    c.sendall(msg(1, 1, struct.pack('<I', 2))); u.recv(4096)
    u.sendall(msg(2, 0, struct.pack('<I', 1) + wls('wl_output') + struct.pack('<I', 4))); c.recv(4096)
    c.sendall(msg(2, 0, struct.pack('<I', 1) + wls('wl_output') + struct.pack('<II', 4, 3))); u.recv(4096)
    return c, u
try:
    a, _ua = connect()      # bound an output and never reads again
    time.sleep(2.0)
    waiting = len(a.recv(4096))
    print('UNREAD', waiting)
    print('WOKEN_AGAIN', len(a.recv(4096)))
    b, _ub = connect()
    _ub.sendall(msg(2, 0, struct.pack('<I', 7) + wls('wp_commit_timing_manager_v1') + struct.pack('<I', 1)) + msg(2, 0, struct.pack('<I', 8) + wls('wp_fifo_manager_v1') + struct.pack('<I', 1)))
    offered = b.recv(4096)
    print('TIMING_HIDDEN', (b'wp_commit_timing_manager_v1' not in offered) and (b'wp_fifo_manager_v1' in offered))
    b.sendall(msg(2, 0, struct.pack('<I', 9) + wls('wl_data_device_manager') + struct.pack('<II', 1, 5)))
    print('CLOSED', b.recv(4096)[-8:] in (b'', msg(3, 2, b'')))
finally:
    p.terminate(); print('NOTE', p.communicate(timeout=3)[1].decode()); srv.close()
    for f in (up, li):
        if os.path.exists(f): os.unlink(f)
    os.rmdir(td)
"""

func _initialize() -> void:
	var r := BoxIO.exec_capture(Sandbox.PYTHON, PackedStringArray(["-c", UNIT, Sandbox.helpers_dir().path_join("wayland_filter.txt")]), 8192)
	var out := str(r.output)
	var failures := 0
	for want in ["UNREAD 8\n", "WOKEN_AGAIN 8\n", "TIMING_HIDDEN True\n", "CLOSED True\n", "bind of 'wl_data_device_manager' (name 9) is not allowed"]:
		if not want in out:
			failures += 1
			printerr("FAILED: expected ", want.strip_edges(), " in:\n", out)
	print("%s wayland_filter_test: 5 checks, %d failures" % ["PASS" if failures == 0 else "FAILED", failures])
	quit(int(failures > 0))
