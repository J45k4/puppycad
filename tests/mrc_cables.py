"""Headless Xvfb end-to-end tests for MRC cable connection requirements & PuppyBot wiring."""
import ctypes as C
import json
import os
import secrets
import shutil
import subprocess
import tempfile
import time
from pathlib import Path
from PIL import Image


ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD = ROOT / "workdir/flexscript/puppycad"
PUPPYBOT_PCAD = ROOT / "workdir/puppybot.pcad"


class McpClient:
    def __init__(self, cmd: list[str], env: dict[str, str]):
        self.proc = subprocess.Popen(cmd, stdin=subprocess.PIPE, stdout=subprocess.PIPE, stderr=subprocess.PIPE, text=True, env=env)
        self.next_id = 1

    def request(self, method: str, params: dict | None = None) -> dict:
        req_id = self.next_id
        self.next_id += 1
        line = json.dumps({"jsonrpc": "2.0", "id": req_id, "method": method, "params": params or {}})
        assert self.proc.stdin is not None and self.proc.stdout is not None
        self.proc.stdin.write(line + "\n")
        self.proc.stdin.flush()
        while True:
            raw = self.proc.stdout.readline()
            if not raw:
                raise RuntimeError(f"MCP EOF: {self.proc.stderr.read() if self.proc.stderr else ''}")
            raw = raw.strip()
            if raw:
                msg = json.loads(raw)
                if msg.get("id") == req_id:
                    return msg

    def call(self, name: str, arguments: dict | None = None) -> tuple[dict, dict]:
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        result = resp["result"]
        assert not result.get("isError"), f"{name} failed: {result}"
        return json.loads(result["content"][0]["text"]), result

    def close(self) -> None:
        if self.proc.stdin:
            self.proc.stdin.close()
        self.proc.wait(timeout=5)


def wait_for_x11(server: subprocess.Popen[bytes], display: str, auth: Path) -> None:
    os.environ.update(DISPLAY=display, XAUTHORITY=str(auth))
    xlib = C.CDLL("libX11.so.6")
    xlib.XOpenDisplay.argtypes = [C.c_char_p]
    xlib.XOpenDisplay.restype = C.c_void_p
    xlib.XCloseDisplay.argtypes = [C.c_void_p]
    for _ in range(80):
        conn = xlib.XOpenDisplay(None)
        if conn:
            xlib.XCloseDisplay(conn)
            return
        if server.poll() is not None:
            raise RuntimeError("Xvfb exited early")
        time.sleep(0.05)
    raise RuntimeError("Xvfb timeout")


def launch_session(tmp: Path, pcad_path: Path, env: dict[str, str], sock_name: str):
    sock_path = str(tmp / sock_name)
    reg_path = str(tmp / f"{sock_name}.reg.json")
    s_env = env.copy()
    s_env.update(PUPPYCAD_LIVE_SOCK=sock_path, PUPPYCAD_LIVE_REGISTRY=reg_path, PUPPYCAD_BIN=str(PUPPYCAD))
    gui = subprocess.Popen(
        [str(PUPPYCAD), str(pcad_path)],
        cwd=ROOT, env=s_env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE,
    )
    for _ in range(120):
        if Path(sock_path).exists():
            probe = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "status"], env=s_env, text=True, capture_output=True)
            if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                break
        time.sleep(0.05)
    mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock_path], s_env)
    mcp.request("initialize", {"protocolVersion": "2024-11-05"})
    return gui, mcp


def run_synthetic_cable_tests(tmp: Path, env: dict[str, str]) -> None:
    synth = tmp / "cable_synth.pcad"
    gui, mcp = launch_session(tmp, synth, env, "synth.sock")
    try:
        # Build two 20x20x20 boxes and an assembly with cable_ports
        mcp.call("cad_apply", {"ops": [
            {"op": "create_part", "name": "ControllerBox"},
            {"op": "add_sketch", "plane": "Top", "name": "Base"},
            {"op": "add_rectangle", "sketch": "Base", "cx": 0.0, "cy": 0.0, "width": 20.0, "height": 20.0},
            {"op": "extrude", "name": "Body", "sketch": "Base", "profile": 1, "depth": 20.0, "endCondition": "blind"},
            {"op": "create_part", "name": "ServoBox"},
            {"op": "add_sketch", "plane": "Top", "name": "SBase"},
            {"op": "add_rectangle", "sketch": "SBase", "cx": 0.0, "cy": 0.0, "width": 20.0, "height": 20.0},
            {"op": "extrude", "name": "SBody", "sketch": "SBase", "profile": 1, "depth": 20.0, "endCondition": "blind"},
            {"op": "create_assembly", "name": "CableTestAsm"},
            {"op": "insert_occurrence", "assembly": "CableTestAsm", "part": "ControllerBox", "name": "Ctrl", "translation": [0, 0, 0]},
            {"op": "ground_occurrence", "assembly": "CableTestAsm", "instance": "Ctrl"},
            {"op": "set_collision", "assembly": "CableTestAsm", "instance": "Ctrl", "enabled": True},
            {"op": "insert_occurrence", "assembly": "CableTestAsm", "part": "ServoBox", "name": "Servo", "translation": [60, 0, 0]},
            {"op": "ground_occurrence", "assembly": "CableTestAsm", "instance": "Servo"},
            {"op": "set_collision", "assembly": "CableTestAsm", "instance": "Servo", "enabled": True},
            {"op": "set_mech_rules", "checkCables": True, "checkBom": False},
            {"op": "add_mount_interface", "part": "ControllerBox", "name": "BusOut", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [10, 0, 10], "axis": [1, 0, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
            {"op": "add_mount_interface", "part": "ServoBox", "name": "BusIn", "kind": "cable_port", "role": "port", "connectorType": "DuPont_3P", "required": True, "origin": [-10, 0, 10], "axis": [-1, 0, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
        ]})

        # 1. With checkCables=true and no cable connection -> unconnected_cable_port
        q1, _ = mcp.call("cad_query", {"include_mrc": True})
        codes1 = {i["code"] for i in q1["mrc"]["issues"]}
        assert "unconnected_cable_port" in codes1, f"Expected unconnected_cable_port, got {codes1}"

        # 2. Add cable with mismatched connectorType -> cable_connector_mismatch
        mcp.call("cad_apply", {"ops": [
            {"op": "add_mech_connection", "assembly": "CableTestAsm", "name": "ServoBus", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "maxLengthMm": 100, "flex": True, "ribbon": True}
        ]})
        q2, _ = mcp.call("cad_query", {"include_mrc": True})
        codes2 = {i["code"] for i in q2["mrc"]["issues"]}
        assert "cable_connector_mismatch" in codes2, f"Expected cable_connector_mismatch, got {codes2}"
        assert "unconnected_cable_port" not in codes2, f"Unexpected unconnected_cable_port: {codes2}"

        # 3. Fix connectorType, but set maxLengthMm too short (35mm < 40mm port distance) -> cable_overstretched
        mcp.call("cad_apply", {"ops": [
            {"op": "add_mount_interface", "part": "ServoBox", "name": "BusIn", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [-10, 0, 10], "axis": [-1, 0, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
            {"op": "add_mech_connection", "assembly": "CableTestAsm", "name": "ServoBus", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "maxLengthMm": 35, "flex": True, "ribbon": True}
        ]})
        q3, _ = mcp.call("cad_query", {"include_mrc": True})
        codes3 = {i["code"] for i in q3["mrc"]["issues"]}
        assert "cable_overstretched" in codes3, f"Expected cable_overstretched, got {codes3}"

        # 4. Fix maxLengthMm=65 -> should pass with 0 errors and 0 collisions
        mcp.call("cad_apply", {"ops": [
            {"op": "add_mech_connection", "assembly": "CableTestAsm", "name": "ServoBus", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "maxLengthMm": 65, "flex": True, "ribbon": True}
        ]})
        q4, _ = mcp.call("cad_query", {"include_mrc": True, "sweep_joints": True, "samples": 3})
        mrc4 = q4["mrc"]
        assert mrc4["errorCount"] == 0, f"Expected 0 errors on valid cable, got {mrc4['issues']}"
        assert mrc4["collisionCount"] == 0, f"Expected 0 collisions, got {mrc4['collisions']}"

        # 5. Flex cable collision check: place an obstacle directly through the BusOut->BusIn midpoint [30, 0, 10] -> cable_collision
        mcp.call("cad_apply", {"ops": [
            {"op": "create_part", "name": "CableObstacle"},
            {"op": "add_sketch", "plane": "Top", "name": "ObsBase"},
            {"op": "add_rectangle", "sketch": "ObsBase", "cx": 0.0, "cy": 0.0, "width": 10.0, "height": 10.0},
            {"op": "extrude", "name": "ObsBody", "sketch": "ObsBase", "profile": 1, "depth": 10.0, "endCondition": "blind"},
            {"op": "insert_occurrence", "assembly": "CableTestAsm", "part": "CableObstacle", "name": "Obs1", "translation": [30, 0, 5]},
            {"op": "ground_occurrence", "assembly": "CableTestAsm", "instance": "Obs1"},
            {"op": "set_collision", "assembly": "CableTestAsm", "instance": "Obs1", "enabled": True}
        ]})
        q5, _ = mcp.call("cad_query", {"include_mrc": True})
        codes5 = {i["code"] for i in q5["mrc"]["issues"]}
        assert "cable_collision" in codes5, f"Expected cable_collision, got {codes5}"

        # 6. Route around the obstacle using a guide waypoint -> 0 cable_collision
        mcp.call("cad_apply", {"ops": [
            {"op": "add_mech_connection", "assembly": "CableTestAsm", "name": "ServoBus", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "maxLengthMm": 120, "flex": True, "ribbon": True, "guides": [{"instance": "Ctrl", "point": [30, 14, 10]}]}
        ]})
        q6, _ = mcp.call("cad_query", {"include_mrc": True})
        codes6 = {i["code"] for i in q6["mrc"]["issues"]}
        assert "cable_collision" not in codes6, f"Expected guide to clear cable_collision, got {q6['mrc']['issues']}"
        assert "cable_bend_radius" not in codes6, f"Unexpected cable_bend_radius: {q6['mrc']['issues']}"

        # 7. Minimum bend radius check: set minBendRadiusMm=40 on a tighter curve -> cable_bend_radius
        mcp.call("cad_apply", {"ops": [
            {"op": "add_mech_connection", "assembly": "CableTestAsm", "name": "ServoBus", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "maxLengthMm": 120, "minBendRadiusMm": 40, "flex": True, "ribbon": True, "guides": [{"instance": "Ctrl", "point": [30, 14, 10]}]}
        ]})
        q7, _ = mcp.call("cad_query", {"include_mrc": True})
        codes7 = {i["code"] for i in q7["mrc"]["issues"]}
        assert "cable_bend_radius" in codes7, f"Expected cable_bend_radius, got {codes7}"

        # 8. Add an obstructing block in BusOut's plug approach -> plug_approach_blocked
        mcp.call("cad_apply", {"ops": [
            {"op": "create_part", "name": "Blocker"},
            {"op": "add_sketch", "plane": "Top", "name": "BBase"},
            {"op": "add_rectangle", "sketch": "BBase", "cx": 0.0, "cy": 0.0, "width": 4.0, "height": 4.0},
            {"op": "extrude", "name": "BBody", "sketch": "BBase", "profile": 1, "depth": 4.0, "endCondition": "blind"},
            {"op": "insert_occurrence", "assembly": "CableTestAsm", "part": "Blocker", "name": "Blocker1", "translation": [13, 0, 8]},
            {"op": "ground_occurrence", "assembly": "CableTestAsm", "instance": "Blocker1"},
            {"op": "set_collision", "assembly": "CableTestAsm", "instance": "Blocker1", "enabled": True}
        ]})
        q8, _ = mcp.call("cad_query", {"include_mrc": True})
        codes8 = {i["code"] for i in q8["mrc"]["issues"]}
        assert "plug_approach_blocked" in codes8, f"Expected plug_approach_blocked, got {codes8}"
        print("Synthetic cable MRC checks PASSED")
    finally:
        mcp.close()
        gui.terminate()
        try:
            gui.wait(timeout=5)
        except subprocess.TimeoutExpired:
            gui.kill()
            gui.wait()


def run_constlen_cable_tests(tmp: Path, env: dict[str, str]) -> None:
    clen = tmp / "cable_constlen.pcad"
    gui, mcp = launch_session(tmp, clen, env, "constlen.sock")
    try:
        mcp.call("cad_apply", {"ops": [
            {"op": "create_part", "name": "ControllerBox"},
            {"op": "add_sketch", "plane": "Top", "name": "Base"},
            {"op": "add_rectangle", "sketch": "Base", "cx": 0.0, "cy": 0.0, "width": 20.0, "height": 20.0},
            {"op": "extrude", "name": "Body", "sketch": "Base", "profile": 1, "depth": 20.0, "endCondition": "blind"},
            {"op": "create_part", "name": "ServoBox"},
            {"op": "add_sketch", "plane": "Top", "name": "SBase"},
            {"op": "add_rectangle", "sketch": "SBase", "cx": 0.0, "cy": 0.0, "width": 20.0, "height": 20.0},
            {"op": "extrude", "name": "SBody", "sketch": "SBase", "profile": 1, "depth": 20.0, "endCondition": "blind"},
            {"op": "create_assembly", "name": "ConstLenAsm"},
            {"op": "insert_occurrence", "assembly": "ConstLenAsm", "part": "ControllerBox", "name": "Ctrl", "translation": [0, 0, 0]},
            {"op": "ground_occurrence", "assembly": "ConstLenAsm", "instance": "Ctrl"},
            {"op": "set_collision", "assembly": "ConstLenAsm", "instance": "Ctrl", "enabled": True},
            {"op": "insert_occurrence", "assembly": "ConstLenAsm", "part": "ServoBox", "name": "Servo", "translation": [50, 0, 0]},
            {"op": "set_collision", "assembly": "ConstLenAsm", "instance": "Servo", "enabled": True},
            {"op": "set_mech_rules", "checkCables": True, "checkBom": False, "checkSupport": False},
            {"op": "add_mount_interface", "part": "ControllerBox", "name": "BusOut", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [0, 10, 10], "axis": [0, 1, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
            {"op": "add_mount_interface", "part": "ServoBox", "name": "BusIn", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [0, 10, 10], "axis": [0, 1, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
            {"op": "add_mech_connection", "assembly": "ConstLenAsm", "name": "ServoBus", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "lengthMm": 75, "minSlackMm": 10, "flex": True, "ribbon": True},
        ]})
        q1, _ = mcp.call("cad_query", {"include_mrc": True})
        c1 = q1["mrc"]["connections"][0]
        assert q1["mrc"]["errorCount"] == 0, f"Unexpected errors at 50mm: {q1['mrc']['issues']}"
        assert q1["mrc"]["warningCount"] == 0, f"Unexpected warnings at 50mm: {q1['mrc']['issues']}"
        assert abs(c1["arcLengthMm"] - 75.0) <= 1.5, f"Expected arcLengthMm ~75.0, got {c1['arcLengthMm']}"
        assert c1["tautLengthMm"] < 60.0, f"Expected tautLengthMm < 60.0, got {c1['tautLengthMm']}"

        # Move Servo closer (30mm port distance) -> arcLengthMm must still stay ~75.0mm
        mcp.call("cad_apply", {"ops": [
            {"op": "move_occurrence", "assembly": "ConstLenAsm", "instance": "Servo", "translation": [30, 0, 0]},
        ]})
        q2, _ = mcp.call("cad_query", {"include_mrc": True})
        c2 = q2["mrc"]["connections"][0]
        assert abs(c2["distanceMm"] - 30.0) < 0.5, f"Expected distanceMm=30 after move_occurrence, got {c2}"
        assert q2["mrc"]["errorCount"] == 0, f"Unexpected errors at 30mm: {q2['mrc']['issues']}"
        assert abs(c2["arcLengthMm"] - 75.0) <= 1.5, f"Constant length failed at 30mm: {c2['arcLengthMm']}"

        # Move Servo far (68mm apart, taut ~68.7mm, slack ~6.3mm < 10mm) -> cable_insufficient_slack warning, 0 errors
        mcp.call("cad_apply", {"ops": [
            {"op": "move_occurrence", "assembly": "ConstLenAsm", "instance": "Servo", "translation": [68, 0, 0]},
        ]})
        q3, _ = mcp.call("cad_query", {"include_mrc": True})
        codes3 = {i["code"] for i in q3["mrc"]["issues"]}
        assert q3["mrc"]["errorCount"] == 0, f"Expected 0 errors at low slack, got {q3['mrc']['issues']}"
        assert "cable_insufficient_slack" in codes3, f"Expected cable_insufficient_slack, got {codes3}, conn={q3['mrc']['connections']}"

        # Move Servo too far (85mm > 75mm lengthMm) -> cable_overstretched error & tautLengthMm > 75
        mcp.call("cad_apply", {"ops": [
            {"op": "move_occurrence", "assembly": "ConstLenAsm", "instance": "Servo", "translation": [85, 0, 0]},
        ]})
        q4, _ = mcp.call("cad_query", {"include_mrc": True})
        c4 = q4["mrc"]["connections"][0]
        codes4 = {i["code"] for i in q4["mrc"]["issues"]}
        assert "cable_overstretched" in codes4, f"Expected cable_overstretched, got {codes4}"
        assert c4["tautLengthMm"] > 75.0, f"Expected tautLengthMm > 75.0, got {c4['tautLengthMm']}"
        print("Constant-length & overstretch cable checks PASSED")
    finally:
        mcp.close()
        gui.terminate()
        try:
            gui.wait(timeout=5)
        except subprocess.TimeoutExpired:
            gui.kill()
            gui.wait()


def setup_xtest():
    xlib = C.CDLL("libX11.so.6")
    xtst = C.CDLL("libXtst.so.6")
    xlib.XOpenDisplay.restype = C.c_void_p
    xlib.XOpenDisplay.argtypes = [C.c_char_p]
    xlib.XFlush.argtypes = [C.c_void_p]
    xlib.XCloseDisplay.argtypes = [C.c_void_p]
    xtst.XTestFakeMotionEvent.argtypes = [C.c_void_p, C.c_int, C.c_int, C.c_int, C.c_ulong]
    xtst.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
    xlib.XDefaultRootWindow.restype = C.c_ulong
    xlib.XDefaultRootWindow.argtypes = [C.c_void_p]
    xlib.XQueryTree.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(C.c_ulong), C.POINTER(C.c_ulong), C.POINTER(C.POINTER(C.c_ulong)), C.POINTER(C.c_uint)]
    xlib.XGetGeometry.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(C.c_ulong), C.POINTER(C.c_int), C.POINTER(C.c_int), C.POINTER(C.c_uint), C.POINTER(C.c_uint), C.POINTER(C.c_uint), C.POINTER(C.c_uint)]
    xlib.XTranslateCoordinates.argtypes = [C.c_void_p, C.c_ulong, C.c_ulong, C.c_int, C.c_int, C.POINTER(C.c_int), C.POINTER(C.c_int), C.POINTER(C.c_ulong)]
    xlib.XFree.argtypes = [C.c_void_p]
    return xlib, xtst


def get_window_origin(xlib, dpy):
    root = xlib.XDefaultRootWindow(dpy)
    r_ret, p_ret = C.c_ulong(), C.c_ulong()
    children = C.POINTER(C.c_ulong)()
    n_children = C.c_uint()
    if xlib.XQueryTree(dpy, root, C.byref(r_ret), C.byref(p_ret), C.byref(children), C.byref(n_children)):
        try:
            best = None
            for i in range(n_children.value):
                w = children[i]
                gx, gy = C.c_int(), C.c_int()
                gw, gh, gbw, gdepth = C.c_uint(), C.c_uint(), C.c_uint(), C.c_uint()
                if xlib.XGetGeometry(dpy, w, C.byref(r_ret), C.byref(gx), C.byref(gy), C.byref(gw), C.byref(gh), C.byref(gbw), C.byref(gdepth)):
                    if gw.value >= 900 and gh.value >= 600:
                        rx, ry = C.c_int(), C.c_int()
                        child_ret = C.c_ulong()
                        xlib.XTranslateCoordinates(dpy, w, root, 0, 0, C.byref(rx), C.byref(ry), C.byref(child_ret))
                        best = (rx.value, ry.value, int(gw.value), int(gh.value))
            if best is not None:
                return best
        finally:
            if children:
                xlib.XFree(children)
    return (0, 0, 960, 640)


def xtest_drag(xlib, xtst, dpy, wx0, wy0, x0, y0, x1, y1, steps=8, mid_cb=None):
    xtst.XTestFakeMotionEvent(dpy, -1, wx0 + x0, wy0 + y0, 0)
    xlib.XFlush(dpy)
    time.sleep(0.08)
    xtst.XTestFakeButtonEvent(dpy, 1, 1, 0)
    xlib.XFlush(dpy)
    time.sleep(0.1)
    for i in range(1, steps + 1):
        xi = round(x0 + (x1 - x0) * i / steps)
        yi = round(y0 + (y1 - y0) * i / steps)
        xtst.XTestFakeMotionEvent(dpy, -1, wx0 + xi, wy0 + yi, 0)
        xlib.XFlush(dpy)
        time.sleep(0.09)
        if mid_cb is not None and i == steps - 1:
            mid_cb()
    xtst.XTestFakeButtonEvent(dpy, 1, 0, 0)
    xlib.XFlush(dpy)
    time.sleep(0.35)


def find_orange_centroid(png_path: Path) -> tuple[int, int]:
    with Image.open(png_path) as im:
        rgb = im.convert("RGB")
        w, h = rgb.size
        xs, ys = [], []
        for py in range(80, h - 40, 2):
            for px in range(220, w - 40, 2):
                r, g, b = rgb.getpixel((px, py))
                if r > 180 and g > 65 and g < 165 and b < 80:
                    xs.append(px)
                    ys.append(py)
        assert xs, f"Could not find orange target in {png_path}"
        return sum(xs) // len(xs), sum(ys) // len(ys)


def run_tether_drag_tests(tmp: Path, env: dict[str, str]) -> None:
    xlib, xtst = setup_xtest()
    dpy = xlib.XOpenDisplay(None)
    assert dpy, "Failed to open X11 display for XTest"
    try:
        # Test A: Translation Tether Stop + mid-drag screenshot
        tether = tmp / "tether_drag.pcad"
        gui, mcp = launch_session(tmp, tether, env, "tether.sock")
        try:
            mcp.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "ControllerBox"},
                {"op": "add_sketch", "plane": "Top", "name": "Base"},
                {"op": "add_rectangle", "sketch": "Base", "cx": 0.0, "cy": 0.0, "width": 20.0, "height": 20.0},
                {"op": "extrude", "name": "Body", "sketch": "Base", "profile": 1, "depth": 20.0, "endCondition": "blind"},
                {"op": "create_part", "name": "ServoBox"},
                {"op": "add_sketch", "plane": "Top", "name": "SBase"},
                {"op": "add_rectangle", "sketch": "SBase", "cx": 0.0, "cy": 0.0, "width": 22.0, "height": 22.0},
                {"op": "extrude", "name": "SBody", "sketch": "SBase", "profile": 1, "depth": 20.0, "endCondition": "blind"},
                {"op": "create_assembly", "name": "TetherAsm"},
                {"op": "insert_occurrence", "assembly": "TetherAsm", "part": "ControllerBox", "name": "Ctrl", "translation": [0, 0, 0]},
                {"op": "ground_occurrence", "assembly": "TetherAsm", "instance": "Ctrl"},
                {"op": "insert_occurrence", "assembly": "TetherAsm", "part": "ServoBox", "name": "Servo", "translation": [45, 0, 0], "color": "#f97316"},
                {"op": "set_mech_rules", "checkCables": True, "checkBom": False, "checkSupport": False},
                {"op": "add_mount_interface", "part": "ControllerBox", "name": "BusOut", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [0, 10, 10], "axis": [0, 1, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
                {"op": "add_mount_interface", "part": "ServoBox", "name": "BusIn", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [0, 11, 10], "axis": [0, 1, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
                {"op": "add_mech_connection", "assembly": "TetherAsm", "name": "TetherCable", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "lengthMm": 75, "minSlackMm": 8, "flex": True, "ribbon": True},
                {"op": "set_camera", "preset": "top", "pan": [45, 5, 10], "zoom": 140},
            ]})
            time.sleep(0.25)
            probe_png = tmp / "tether_probe.png"
            mcp.call("cad_screenshot", {"out": str(probe_png)})
            cx, cy = find_orange_centroid(probe_png)
            wx0, wy0, _, _ = get_window_origin(xlib, dpy)
            shot_out = ROOT / "workdir/cables-taut-stop-drag.png"

            def capture_mid():
                mcp.call("cad_screenshot", {"out": str(shot_out)})

            # Drag far right (+260px, trying to pull Servo way past 75mm lengthMm)
            xtest_drag(xlib, xtst, dpy, wx0, wy0, cx, cy, cx + 260, cy, steps=10, mid_cb=capture_mid)
            qt, _ = mcp.call("cad_query", {"include_mrc": True})
            ct = qt["mrc"]["connections"][0]
            assert ct["distanceMm"] > 58.0, f"Servo did not move right during drag: {ct}"
            assert ct["tautLengthMm"] <= 76.0, f"Cable exceeded lengthMm during drag: {ct}"
            assert ct["distanceMm"] <= 76.0, f"Servo pulled past cable length: {ct}"
            over_errs = [i for i in qt["mrc"]["issues"] if i["code"] == "cable_overstretched"]
            assert not over_errs, f"Unexpected cable_overstretched after taut stop: {over_errs}"
            print(f"Translation tether stop PASSED (dist={ct['distanceMm']:.1f}mm, taut={ct['tautLengthMm']:.1f}mm <= 75mm)")
        finally:
            mcp.close()
            gui.terminate()
            try:
                gui.wait(timeout=5)
            except subprocess.TimeoutExpired:
                gui.kill()
                gui.wait()

        # Test B: Hinge Joint Cable Stop
        hinge = tmp / "hinge_tether.pcad"
        gui2, mcp2 = launch_session(tmp, hinge, env, "hinge_tether.sock")
        try:
            mcp2.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "BasePart"},
                {"op": "add_sketch", "plane": "Top", "name": "B"},
                {"op": "add_rectangle", "sketch": "B", "cx": 0.0, "cy": 0.0, "width": 30.0, "height": 30.0},
                {"op": "extrude", "name": "BBody", "sketch": "B", "profile": 1, "depth": 10.0, "endCondition": "blind"},
                {"op": "create_part", "name": "ArmPart"},
                {"op": "add_sketch", "plane": "Top", "name": "A"},
                {"op": "add_rectangle", "sketch": "A", "cx": 30.0, "cy": 0.0, "width": 70.0, "height": 16.0},
                {"op": "extrude", "name": "ABody", "sketch": "A", "profile": 1, "depth": 10.0, "endCondition": "blind"},
                {"op": "create_assembly", "name": "HingeAsm"},
                {"op": "insert_occurrence", "assembly": "HingeAsm", "part": "BasePart", "name": "Base", "translation": [0, 0, 0]},
                {"op": "ground_occurrence", "assembly": "HingeAsm", "instance": "Base"},
                {"op": "insert_occurrence", "assembly": "HingeAsm", "part": "ArmPart", "name": "Arm", "translation": [0, 0, 12], "color": "#f97316"},
                {"op": "add_mate", "assembly": "HingeAsm", "name": "ArmPivot", "type": "revolute", "a": {"instance": "Base", "position": [0, 0, 11], "rotation": [0, 0, 0]}, "b": {"instance": "Arm", "position": [0, 0, -1], "rotation": [0, 0, 0]}, "limits": [-90, 90]},
                {"op": "set_mech_rules", "checkCables": True, "checkBom": False, "checkSupport": False},
                {"op": "add_mount_interface", "part": "BasePart", "name": "BasePort", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [0, -15, 5], "axis": [0, -1, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
                {"op": "add_mount_interface", "part": "ArmPart", "name": "ArmPort", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [55, -8, 5], "axis": [0, -1, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
                {"op": "add_mech_connection", "assembly": "HingeAsm", "name": "ArmCable", "kind": "cable", "a": {"instance": "Base", "interface": "BasePort"}, "b": {"instance": "Arm", "interface": "ArmPort"}, "lengthMm": 68, "flex": True, "ribbon": True},
                {"op": "set_camera", "preset": "top", "pan": [25, 0, 12], "zoom": 130},
            ]})
            time.sleep(0.25)
            probe2 = tmp / "hinge_probe.png"
            mcp2.call("cad_screenshot", {"out": str(probe2)})
            hx, hy = find_orange_centroid(probe2)
            wx0, wy0, _, _ = get_window_origin(xlib, dpy)

            # Drag up (-200px in screen Y) to rotate arm toward +Y, pulling port at (55, -8) away from (0, -15)
            xtest_drag(xlib, xtst, dpy, wx0, wy0, hx, hy, hx, hy - 200, steps=10)
            qh, _ = mcp2.call("cad_query", {"include_mrc": True})
            ch = qh["mrc"]["connections"][0]
            assert ch["distanceMm"] > 58.0, f"Hinge arm did not rotate away under drag: {ch}"
            assert ch["tautLengthMm"] <= 69.0, f"Hinge cable exceeded lengthMm: {ch}"
            over_errs = [i for i in qh["mrc"]["issues"] if i["code"] == "cable_overstretched"]
            assert not over_errs, f"Unexpected cable_overstretched on hinge stop: {over_errs}"
            print(f"Hinge cable stop PASSED (dist={ch['distanceMm']:.1f}mm, taut={ch['tautLengthMm']:.1f}mm <= 68mm)")
        finally:
            mcp2.close()
            gui2.terminate()
            try:
                gui2.wait(timeout=5)
            except subprocess.TimeoutExpired:
                gui2.kill()
                gui2.wait()

        # Test C: Guided soft slack loop straightens under tension instead of prematurely blocking
        guided = tmp / "guided_tether.pcad"
        gui3, mcp3 = launch_session(tmp, guided, env, "guided_tether.sock")
        try:
            mcp3.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "ControllerBox"},
                {"op": "add_sketch", "plane": "Top", "name": "Base"},
                {"op": "add_rectangle", "sketch": "Base", "cx": 0.0, "cy": 0.0, "width": 20.0, "height": 20.0},
                {"op": "extrude", "name": "Body", "sketch": "Base", "profile": 1, "depth": 20.0, "endCondition": "blind"},
                {"op": "create_part", "name": "ServoBox"},
                {"op": "add_sketch", "plane": "Top", "name": "SBase"},
                {"op": "add_rectangle", "sketch": "SBase", "cx": 0.0, "cy": 0.0, "width": 22.0, "height": 22.0},
                {"op": "extrude", "name": "SBody", "sketch": "SBase", "profile": 1, "depth": 20.0, "endCondition": "blind"},
                {"op": "create_assembly", "name": "GuidedAsm"},
                {"op": "insert_occurrence", "assembly": "GuidedAsm", "part": "ControllerBox", "name": "Ctrl", "translation": [0, 0, 0]},
                {"op": "ground_occurrence", "assembly": "GuidedAsm", "instance": "Ctrl"},
                {"op": "insert_occurrence", "assembly": "GuidedAsm", "part": "ServoBox", "name": "Servo", "translation": [45, 0, 0], "color": "#f97316"},
                {"op": "set_mech_rules", "checkCables": True, "checkBom": False, "checkSupport": False},
                {"op": "add_mount_interface", "part": "ControllerBox", "name": "BusOut", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [0, 10, 10], "axis": [0, 1, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
                {"op": "add_mount_interface", "part": "ServoBox", "name": "BusIn", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [0, 11, 10], "axis": [0, 1, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
                {"op": "add_mech_connection", "assembly": "GuidedAsm", "name": "GuidedTether", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "lengthMm": 105, "flex": True, "ribbon": True, "guides": [{"instance": "Ctrl", "point": [10, 45, 10]}, {"instance": "Ctrl", "point": [35, 45, 10]}]},
                {"op": "set_camera", "preset": "top", "pan": [45, 5, 10], "zoom": 100},
            ]})
            time.sleep(0.25)
            probe3 = tmp / "guided_probe.png"
            mcp3.call("cad_screenshot", {"out": str(probe3)})
            gx, gy = find_orange_centroid(probe3)
            wx0, wy0, _, _ = get_window_origin(xlib, dpy)

            # Drag far right in two steps: must pull the 45mm U-loop straight all the way to > 95mm, stopping at <= 105.5mm
            xtest_drag(xlib, xtst, dpy, wx0, wy0, gx, gy, gx + 280, gy, steps=8)
            probe3b = tmp / "guided_probe2.png"
            mcp3.call("cad_screenshot", {"out": str(probe3b)})
            gx2, gy2 = find_orange_centroid(probe3b)
            xtest_drag(xlib, xtst, dpy, wx0, wy0, gx2, gy2, gx2 + 280, gy2, steps=8)
            qg, _ = mcp3.call("cad_query", {"include_mrc": True})
            cg = qg["mrc"]["connections"][0]
            assert cg["distanceMm"] > 90.0, f"Guided slack loop prematurely blocked drag: {cg}"
            assert cg["tautLengthMm"] <= 105.5, f"Guided cable exceeded lengthMm: {cg}"
            over_errs = [i for i in qg["mrc"]["issues"] if i["code"] == "cable_overstretched"]
            assert not over_errs, f"Unexpected cable_overstretched on guided tether: {over_errs}"
            print(f"Guided slack-loop straightening PASSED (dist={cg['distanceMm']:.1f}mm, taut={cg['tautLengthMm']:.1f}mm <= 105mm)")
        finally:
            mcp3.close()
            gui3.terminate()
            try:
                gui3.wait(timeout=5)
            except subprocess.TimeoutExpired:
                gui3.kill()
                gui3.wait()

        # Test D: Solid obstacle wrapping (cable wraps around obstacle box instead of penetrating it)
        wrap = tmp / "wrap_obs.pcad"
        gui4, mcp4 = launch_session(tmp, wrap, env, "wrap_obs.sock")
        try:
            mcp4.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "ControllerBox"},
                {"op": "add_sketch", "plane": "Top", "name": "Base"},
                {"op": "add_rectangle", "sketch": "Base", "cx": 0.0, "cy": 0.0, "width": 20.0, "height": 20.0},
                {"op": "extrude", "name": "Body", "sketch": "Base", "profile": 1, "depth": 20.0, "endCondition": "blind"},
                {"op": "create_part", "name": "ServoBox"},
                {"op": "add_sketch", "plane": "Top", "name": "SBase"},
                {"op": "add_rectangle", "sketch": "SBase", "cx": 0.0, "cy": 0.0, "width": 20.0, "height": 20.0},
                {"op": "extrude", "name": "SBody", "sketch": "SBase", "profile": 1, "depth": 20.0, "endCondition": "blind"},
                {"op": "create_part", "name": "ObsBox"},
                {"op": "add_sketch", "plane": "Top", "name": "OBase"},
                {"op": "add_rectangle", "sketch": "OBase", "cx": 0.0, "cy": 0.0, "width": 14.0, "height": 14.0},
                {"op": "extrude", "name": "OBody", "sketch": "OBase", "profile": 1, "depth": 24.0, "endCondition": "blind"},
                {"op": "create_assembly", "name": "WrapAsm"},
                {"op": "insert_occurrence", "assembly": "WrapAsm", "part": "ControllerBox", "name": "Ctrl", "translation": [0, 0, 0]},
                {"op": "ground_occurrence", "assembly": "WrapAsm", "instance": "Ctrl"},
                {"op": "set_collision", "assembly": "WrapAsm", "instance": "Ctrl", "enabled": True},
                {"op": "insert_occurrence", "assembly": "WrapAsm", "part": "ServoBox", "name": "Servo", "translation": [60, 0, 0]},
                {"op": "ground_occurrence", "assembly": "WrapAsm", "instance": "Servo"},
                {"op": "set_collision", "assembly": "WrapAsm", "instance": "Servo", "enabled": True},
                {"op": "insert_occurrence", "assembly": "WrapAsm", "part": "ObsBox", "name": "Obs", "translation": [30, 0, -2]},
                {"op": "ground_occurrence", "assembly": "WrapAsm", "instance": "Obs"},
                {"op": "set_collision", "assembly": "WrapAsm", "instance": "Obs", "enabled": True},
                {"op": "set_mech_rules", "checkCables": True, "checkBom": False},
                {"op": "add_mount_interface", "part": "ControllerBox", "name": "BusOut", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [10, 0, 10], "axis": [1, 0, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
                {"op": "add_mount_interface", "part": "ServoBox", "name": "BusIn", "kind": "cable_port", "role": "port", "connectorType": "Molex_3P", "required": True, "origin": [-10, 0, 10], "axis": [-1, 0, 0], "uAxis": [0, 0, 1], "size": [6, 6, 8]},
                {"op": "add_mech_connection", "assembly": "WrapAsm", "name": "WrapCable", "kind": "cable", "a": {"instance": "Ctrl", "interface": "BusOut"}, "b": {"instance": "Servo", "interface": "BusIn"}, "lengthMm": 95, "flex": True, "ribbon": True, "guides": [{"instance": "Ctrl", "point": [30, 22, 10]}]},
            ]})
            time.sleep(0.2)
            qw, _ = mcp4.call("cad_query", {"include_mrc": True})
            cw = qw["mrc"]["connections"][0]
            col_errs = [i for i in qw["mrc"]["issues"] if i["code"] == "cable_collision"]
            assert not col_errs, f"Wrapped cable penetrated obstacle: {col_errs}"
            assert cw["tautLengthMm"] > 44.0, f"Geodesic taut length did not route around obstacle: {cw}"
            print(f"Obstacle collision wrapping PASSED (dist={cw['distanceMm']:.1f}mm, taut={cw['tautLengthMm']:.1f}mm, arc={cw['arcLengthMm']:.1f}mm, 0 collisions)")
        finally:
            mcp4.close()
            gui4.terminate()
            try:
                gui4.wait(timeout=5)
            except subprocess.TimeoutExpired:
                gui4.kill()
                gui4.wait()
    finally:
        xlib.XCloseDisplay(dpy)


def run_puppybot_cable_tests(tmp: Path, env: dict[str, str]) -> None:
    gui, mcp = launch_session(tmp, PUPPYBOT_PCAD, env, "puppybot.sock")
    try:
        q, _ = mcp.call("cad_query", {"include_mrc": True, "sweep_joints": True, "samples": 4})
        mrc = q["mrc"]
        assert mrc["collisionCount"] == 0, f"PuppyBot has mesh collisions: {mrc['collisions']}"
        cable_conns = [c for c in mrc["connections"] if c.get("kind") == "cable"]
        assert len(cable_conns) == 6, f"Expected 6 cable connections on PuppyBot, got {len(cable_conns)}"
        for c in cable_conns:
            assert c["status"] == "passed", f"Cable {c['name']} failed: {c}"
            if c.get("flex"):
                assert (c.get("minBendRadiusMm") or 0) >= 6.0, f"Cable {c['name']} minBendRadiusMm too small: {c}"
                assert c.get("lengthMm"), f"Flex cable {c['name']} missing lengthMm: {c}"
                assert abs(c["arcLengthMm"] - c["lengthMm"]) <= 1.5, f"Cable {c['name']} arcLengthMm != lengthMm: {c}"
                assert c["tautLengthMm"] <= c["lengthMm"], f"Cable {c['name']} taut > lengthMm: {c}"
        cable_err_codes = {
            "unconnected_cable_port", "cable_overstretched", "cable_connector_mismatch",
            "missing_cable_body", "cable_endpoint_detached", "plug_approach_blocked",
            "cable_collision", "cable_bend_radius", "cable_insufficient_slack",
        }
        bad = [i for i in mrc["issues"] if i["code"] in cable_err_codes]
        assert not bad, f"Unexpected cable/plug MRC issues on PuppyBot: {bad}"
        print(f"PuppyBot cable + sweep MRC PASSED ({len(cable_conns)}/6 cables passed, 0 collisions)")
    finally:
        mcp.close()
        gui.terminate()
        try:
            gui.wait(timeout=5)
        except subprocess.TimeoutExpired:
            gui.kill()
            gui.wait()


def main() -> None:
    assert PUPPYCAD.exists(), f"Missing binary: {PUPPYCAD}"
    assert PUPPYBOT_PCAD.exists(), f"Missing fixture: {PUPPYBOT_PCAD}"
    xvfb_bin = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(SDL_VIDEODRIVER="x11", SDL_AUDIODRIVER="dummy", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe", LP_NUM_THREADS="2")
    tmp = Path(tempfile.mkdtemp(prefix="puppycad-cables-"))
    number = next(n for n in range(95, 160) if not Path(f"/tmp/.X11-unix/X{n}").exists())
    display = f":{number}"
    auth = tmp / "Xauth"
    auth.touch()
    subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
    xvfb = subprocess.Popen(
        [xvfb_bin, display, "-screen", "0", "1280x800x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
        stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True,
    )
    try:
        wait_for_x11(xvfb, display, auth)
        env = os.environ.copy()
        run_synthetic_cable_tests(tmp, env)
        run_constlen_cable_tests(tmp, env)
        run_tether_drag_tests(tmp, env)
        run_puppybot_cable_tests(tmp, env)
    finally:
        xvfb.terminate()
        xvfb.wait(timeout=5)
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
