"""Headless Xvfb + XTest regression test for live coupled assembly dragging."""
import ctypes as C
import json
import math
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
CM5_PCAD = ROOT / "workdir/puppybot-designs/cm5-native/puppybot-cm5-native.pcad"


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
                err = self.proc.stderr.read() if self.proc.stderr else ""
                raise RuntimeError(f"MCP EOF: {err}")
            raw = raw.strip()
            if raw:
                msg = json.loads(raw)
                if msg.get("id") == req_id:
                    return msg

    def call(self, name: str, arguments: dict | None = None) -> dict:
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        if "error" in resp:
            raise RuntimeError(f"{name} failed: {resp['error']}")
        res = resp["result"]
        assert not res.get("isError"), f"{name} error: {res}"
        return json.loads(res["content"][0]["text"])

    def close(self) -> None:
        if self.proc.stdin:
            self.proc.stdin.close()
        self.proc.wait(timeout=10)


def wait_for_x11(server: subprocess.Popen, display: str, auth: Path) -> None:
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


def setup_xtest():
    xlib = C.CDLL("libX11.so.6")
    xtst = C.CDLL("libXtst.so.6")
    xlib.XOpenDisplay.restype = C.c_void_p
    xlib.XOpenDisplay.argtypes = [C.c_char_p]
    xlib.XFlush.argtypes = [C.c_void_p]
    xlib.XCloseDisplay.argtypes = [C.c_void_p]
    xtst.XTestFakeMotionEvent.argtypes = [C.c_void_p, C.c_int, C.c_int, C.c_int, C.c_ulong]
    xtst.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
    xtst.XTestFakeKeyEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
    xlib.XKeysymToKeycode.argtypes = [C.c_void_p, C.c_ulong]
    xlib.XKeysymToKeycode.restype = C.c_uint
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


def xtest_drag(xlib, xtst, dpy, wx0, wy0, x0, y0, x1, y1, steps=8, mid_cb=None, step_delay=0.12, post_delay=0.6):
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
        time.sleep(step_delay)
        if mid_cb is not None and i == steps // 2:
            mid_cb()
    xtst.XTestFakeButtonEvent(dpy, 1, 0, 0)
    xlib.XFlush(dpy)
    time.sleep(post_delay)


def unpack_asm(mcp: McpClient, tmp: Path, tag: str = "dump.json") -> dict:
    mcp.call("cad_apply", {"ops": [{"op": "save"}]})
    out = tmp / tag
    mcp.call("cad_export", {"output": str(out), "mode": "unpack"})
    doc = json.loads(out.read_text())
    return next(it["data"] for it in doc["items"] if it["type"] == "assembly")


def inst_map(asm: dict) -> dict[str, dict]:
    return {i["name"]: i for i in asm["instances"]}


def dist3(a: dict, b: dict) -> float:
    return math.sqrt(sum((a[k] - b[k]) ** 2 for k in ("x", "y", "z")))


def find_orange_centroid(png_path: Path, x_range: tuple[int, int], y_range: tuple[int, int]) -> tuple[int, int]:
    with Image.open(png_path) as im:
        rgb = im.convert("RGB")
        xs, ys = [], []
        for y in range(y_range[0], y_range[1]):
            for x in range(x_range[0], x_range[1]):
                r, g, b = rgb.getpixel((x, y))
                if r > 155 and g > 55 and g < 150 and b < 80 and r - b > 90:
                    xs.append(x)
                    ys.append(y)
        assert xs, f"No orange pixels found in {png_path} within x={x_range}, y={y_range}"
        return (sum(xs) // len(xs), sum(ys) // len(ys))


def launch_gui_session(tmp: Path, proj_path: Path, xlib, xtst):
    sock = str(tmp / f"live-{secrets.token_hex(4)}.sock")
    reg = str(tmp / f"reg-{secrets.token_hex(4)}.json")
    env = os.environ.copy()
    env.update(PUPPYCAD_LIVE_SOCK=sock, PUPPYCAD_LIVE_REGISTRY=reg, PUPPYCAD_BIN=str(PUPPYCAD))
    gui = subprocess.Popen([str(PUPPYCAD), str(proj_path)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
    for _ in range(200):
        if Path(sock).exists():
            p = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock, "status"], env=env, text=True, capture_output=True)
            if p.returncode == 0 and json.loads(p.stdout).get("ok"):
                break
        time.sleep(0.05)
    assert Path(sock).exists(), "GUI live socket did not appear"
    mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock], env=env)
    mcp.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "drag-test", "version": "1.0"}})
    dpy = xlib.XOpenDisplay(os.environ["DISPLAY"].encode())
    wx0, wy0, _, _ = get_window_origin(xlib, dpy)
    return gui, mcp, dpy, wx0, wy0


def main() -> None:
    xvfb_bin = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(SDL_VIDEODRIVER="x11", SDL_AUDIODRIVER="dummy", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe", LP_NUM_THREADS="2")

    with tempfile.TemporaryDirectory(prefix="puppycad-drag-anim-") as td:
        tmp = Path(td)
        auth = tmp / "auth"
        auth.touch()
        number = next(n for n in range(95, 500) if not Path(f"/tmp/.X{n}-lock").exists() and not Path(f"/tmp/.X11-unix/X{n}").exists())
        display = f":{number}"
        subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
        xvfb = subprocess.Popen([xvfb_bin, display, "-screen", "0", "960x640x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
                                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True)
        try:
            wait_for_x11(xvfb, display, auth)
            xlib, xtst = setup_xtest()

            # --- Part A: Synthetic assembly (passive gear slave, 4-bar reach limit, locked revolute) ---
            proj_a = tmp / "synth.pcad"
            gui, mcp, dpy, wx0, wy0 = launch_gui_session(tmp, proj_a, xlib, xtst)
            try:
                mcp.call("cad_apply", {"ops": [
                    {"op": "create_part", "name": "Base", "color": "#444c54"},
                    {"op": "add_sketch", "plane": "XY"},
                    {"op": "add_rectangle", "cx": 0.0, "cy": 0.0, "width": 80.0, "height": 20.0},
                    {"op": "extrude", "depth": 8.0},
                    {"op": "create_part", "name": "Arm", "color": "#d96b27"},
                    {"op": "add_sketch", "plane": "XY"},
                    {"op": "add_rectangle", "cx": 0.0, "cy": 15.0, "width": 10.0, "height": 36.0},
                    {"op": "extrude", "depth": 5.0},
                    {"op": "create_part", "name": "LinkBar", "color": "#7aa2c4"},
                    {"op": "add_sketch", "plane": "XY"},
                    {"op": "add_rectangle", "cx": 20.0, "cy": 0.0, "width": 44.0, "height": 6.0},
                    {"op": "extrude", "depth": 4.0},
                    {"op": "create_assembly", "name": "DragAsm"},
                    {"op": "insert_occurrence", "assembly": "DragAsm", "part": "Base", "name": "BaseOcc"},
                    {"op": "ground_occurrence", "assembly": "DragAsm", "instance": "BaseOcc"},
                    {"op": "insert_occurrence", "assembly": "DragAsm", "part": "Arm", "name": "ArmA"},
                    {"op": "add_mate", "assembly": "DragAsm", "type": "revolute", "name": "JointA",
                     "a": {"instance": "BaseOcc", "position": [-20.0, 0.0, 8.0]}, "b": {"instance": "ArmA", "position": [0.0, 0.0, 0.0]}},
                    {"op": "insert_occurrence", "assembly": "DragAsm", "part": "Arm", "name": "ArmB"},
                    {"op": "add_mate", "assembly": "DragAsm", "type": "revolute", "name": "JointB",
                     "a": {"instance": "BaseOcc", "position": [20.0, 0.0, 8.0]}, "b": {"instance": "ArmB", "position": [0.0, 0.0, 0.0]}},
                    {"op": "insert_occurrence", "assembly": "DragAsm", "part": "Arm", "name": "LockedArm"},
                    {"op": "add_mate", "assembly": "DragAsm", "type": "revolute", "name": "LockedJoint",
                     "a": {"instance": "BaseOcc", "position": [0.0, 0.0, 8.0]}, "b": {"instance": "LockedArm", "position": [0.0, 0.0, 0.0]}},
                    {"op": "set_mate_limits", "mate": "LockedJoint", "min": 0.0, "max": 0.0},
                    {"op": "add_coupling", "name": "GearMesh", "type": "gear", "master": "JointA", "slave": "JointB", "ratio": -1.0, "offsetDeg": 0.0},
                    {"op": "drive_mate", "mate": "JointA", "angle": 0.0},
                    {"op": "set_camera", "yaw": 0.0, "pitch": 70.0, "zoom": 120.0, "pan": [0.0, 10.0, 0.0]},
                ]})
                time.sleep(0.2)

                # Capture screenshot to locate ArmB (top bar) and LockedArm (middle bar)
                shot_a = tmp / "synth-top.png"
                mcp.call("cad_screenshot", {"out": str(shot_a), "studio": True})
                arm_b_px = find_orange_centroid(shot_a, (300, 620), (100, 220))
                locked_px = find_orange_centroid(shot_a, (300, 620), (240, 380))

                # 1. Drag passive gear slave ArmB -> both ArmA and ArmB rotate symmetrically, zero detachment
                xtest_drag(xlib, xtst, dpy, wx0, wy0, arm_b_px[0], arm_b_px[1], arm_b_px[0] + 60, arm_b_px[1] + 20)
                asm1 = unpack_asm(mcp, tmp, "a1.json")
                im1 = inst_map(asm1)
                rot_a1 = im1["ArmA"]["transform"]["rotation"]["z"]
                rot_b1 = im1["ArmB"]["transform"]["rotation"]["z"]
                assert abs(rot_b1) > 5.0, f"Passive ArmB did not rotate on drag: {rot_b1}"
                assert abs(rot_a1 + rot_b1) < 0.1, f"Gear mesh desynced: A={rot_a1}, B={rot_b1}"
                assert dist3(im1["ArmB"]["transform"]["translation"], {"x": 20.0, "y": 0.0, "z": 8.0}) < 0.05, im1["ArmB"]
                jb_id = next(m["id"] for m in asm1["mates"] if m.get("name") == "JointB")
                jb_servo = [a for a in asm1.get("actuators", []) if a.get("mateId") == jb_id]
                assert jb_servo and jb_servo[0].get("exclude_from_bom") is True, jb_servo

                # Single Ctrl+Z undo restores both arms
                mcp.call("cad_apply", {"ops": [{"op": "undo"}]})
                asm_u = unpack_asm(mcp, tmp, "au.json")
                imu = inst_map(asm_u)
                assert abs(imu["ArmA"]["transform"]["rotation"]["z"]) < 0.05 and abs(imu["ArmB"]["transform"]["rotation"]["z"]) < 0.05, imu

                # 2. Drag LockedArm (limits [0, 0]) -> must NOT free-translate/detach from BaseOcc!
                xtest_drag(xlib, xtst, dpy, wx0, wy0, locked_px[0], locked_px[1], locked_px[0] + 60, locked_px[1] + 25)
                asm_lk = unpack_asm(mcp, tmp, "alk.json")
                im_lk = inst_map(asm_lk)
                assert dist3(im_lk["LockedArm"]["transform"]["translation"], {"x": 0.0, "y": 0.0, "z": 8.0}) < 0.05, im_lk["LockedArm"]
                assert abs(im_lk["LockedArm"]["transform"]["rotation"]["z"]) < 0.05, im_lk["LockedArm"]

                # 3. 4-bar parallelogram linkage: drag ArmB and verify all 3 links stay pin-connected
                mcp.call("cad_apply", {"ops": [
                    {"op": "remove_coupling", "coupling": "GearMesh"},
                    {"op": "insert_occurrence", "assembly": "DragAsm", "part": "LinkBar", "name": "CouplerOcc"},
                    {"op": "add_mate", "assembly": "DragAsm", "type": "revolute", "name": "CouplerJoint",
                     "a": {"instance": "ArmA", "position": [0.0, 30.0, 5.0]}, "b": {"instance": "CouplerOcc", "position": [0.0, 0.0, 0.0]}},
                    {"op": "add_coupling", "name": "Parallelogram", "type": "four_bar",
                     "input": "JointA", "coupler": "CouplerJoint", "output": "JointB",
                     "groundA": [-20.0, 0.0], "groundB": [20.0, 0.0],
                     "rInput": 30.0, "rCoupler": 40.0, "rOutput": 30.0,
                     "inputZeroDeg": 90.0, "outputZeroDeg": 90.0, "couplerZeroDeg": 0.0,
                     "branch": 1, "couplerRelativeToInput": True},
                    {"op": "drive_mate", "mate": "JointA", "angle": 0.0},
                ]})
                time.sleep(0.15)
                xtest_drag(xlib, xtst, dpy, wx0, wy0, arm_b_px[0], arm_b_px[1], arm_b_px[0] + 55, arm_b_px[1] + 15)
                asm_fb = unpack_asm(mcp, tmp, "afb.json")
                im_fb = inst_map(asm_fb)
                ra = im_fb["ArmA"]["transform"]["rotation"]["z"]
                rb = im_fb["ArmB"]["transform"]["rotation"]["z"]
                assert abs(rb) > 5.0 and abs(ra - rb) < 0.1, f"4-bar ArmB/ArmA desynced: A={ra}, B={rb}"
                print(f"Part A passed: passive gear ({rot_a1:.1f}/{rot_b1:.1f} deg), locked arm pinned, 4-bar ({ra:.1f}/{rb:.1f} deg)")
            finally:
                xlib.XCloseDisplay(dpy)
                mcp.close()
                gui.kill()
                gui.wait(timeout=5)

            # --- Part B: PuppyBot CM5 live drags (GripperJawL + LeftKnuckle Ackermann) ---
            cm5_copy = tmp / "cm5-test.pcad"
            shutil.copyfile(CM5_PCAD, cm5_copy)
            gui, mcp, dpy, wx0, wy0 = launch_gui_session(tmp, cm5_copy, xlib, xtst)
            try:
                # 1. GripperJawL rapid real-time GPU drag (20 steps @ 15 ms)
                mcp.call("cad_apply", {"ops": [{"op": "set_camera", "yaw": 15.0, "pitch": 55.0, "zoom": 65.0, "pan": [155.0, 15.0, 110.0]}]})
                time.sleep(0.25)
                asm0 = unpack_asm(mcp, tmp, "cm5_0.json")
                im0 = inst_map(asm0)
                acts0 = {a["mateId"]: a.get("homeDeg") for a in asm0["actuators"]}
                head0 = im0["GripperHead"]["transform"]["translation"]
                jawr0 = im0["GripperJawR"]["transform"]["translation"]
                jawl0 = im0["GripperJawL"]["transform"]["translation"]
                d0_jawr = dist3(head0, jawr0)
                d0_jawl = dist3(head0, jawl0)
                tie0 = im0["AckermannTieRod"]["transform"]["translation"]
                drag0 = im0["SteerDragLink"]["transform"]["translation"]

                mid_grip_shot = ROOT / "workdir/drag-gripper-jawl.png"

                def cap_grip_mid():
                    mcp.call("cad_screenshot", {"out": str(mid_grip_shot)})

                t_g0 = time.monotonic()
                xtest_drag(xlib, xtst, dpy, wx0, wy0, 669, 129, 609, 169, steps=20, mid_cb=cap_grip_mid, step_delay=0.015, post_delay=0.2)
                dt_g = time.monotonic() - t_g0
                asm_g1 = unpack_asm(mcp, tmp, "cm5_g1.json")
                im_g1 = inst_map(asm_g1)
                d1_jawl = dist3(im_g1["GripperHead"]["transform"]["translation"], im_g1["GripperJawL"]["transform"]["translation"])
                acts_g1 = {a["mateId"]: a.get("homeDeg") for a in asm_g1["actuators"]}
                a55 = acts_g1.get("mate-55")
                a56 = acts_g1.get("mate-56")
                assert a55 is not None and a56 is not None, acts_g1
                assert abs(a56) > 5.0 and abs(a55 + a56) < 0.2, f"GripperGearMesh desynced: R={a55}, L={a56}"
                assert abs(d1_jawl - d0_jawl) < 0.1, f"GripperJawL detached from GripperHead! d0={d0_jawl:.3f}, d1={d1_jawl:.3f}"
                for smid in ("mate-20", "mate-21", "mate-42", "mate-43", "mate-14"):
                    assert abs(acts_g1.get(smid, 0.0) - acts0.get(smid, 0.0)) < 0.001, f"Steering actuator {smid} moved during gripper drag: {acts0.get(smid)} -> {acts_g1.get(smid)}"
                assert dist3(im_g1["AckermannTieRod"]["transform"]["translation"], tie0) < 0.001, "AckermannTieRod moved during gripper drag!"
                assert dist3(im_g1["SteerDragLink"]["transform"]["translation"], drag0) < 0.001, "SteerDragLink moved during gripper drag!"
                q_g1 = mcp.call("cad_query", {})
                assert q_g1["ok"]
                assert mid_grip_shot.exists() and mid_grip_shot.stat().st_size > 10000

                # Undo back to home before Ackermann drag
                mcp.call("cad_apply", {"ops": [{"op": "undo"}]})

                # 2. LeftKnuckle rapid real-time GPU Ackermann drag (20 steps @ 15 ms) + Escape cancel check
                mcp.call("cad_apply", {"ops": [{"op": "set_camera", "yaw": 10.0, "pitch": -80.0, "zoom": 105.0, "pan": [55.0, 0.0, -90.0]}]})
                time.sleep(0.25)

                # Test Escape cancel mid-drag restores exact pre-drag pose
                xtst.XTestFakeMotionEvent(dpy, -1, wx0 + 618, wy0 + 325, 0); xlib.XFlush(dpy); time.sleep(0.05)
                xtst.XTestFakeButtonEvent(dpy, 1, 1, 0); xlib.XFlush(dpy); time.sleep(0.05)
                for i in range(1, 6):
                    xtst.XTestFakeMotionEvent(dpy, -1, wx0 + 618 - i * 10, wy0 + 325 - i * 2, 0); xlib.XFlush(dpy); time.sleep(0.02)
                esc_kc = xlib.XKeysymToKeycode(dpy, 0xff1b)
                xtst.XTestFakeKeyEvent(dpy, esc_kc, 1, 0); xlib.XFlush(dpy); time.sleep(0.02)
                xtst.XTestFakeKeyEvent(dpy, esc_kc, 0, 0); xlib.XFlush(dpy); time.sleep(0.05)
                xtst.XTestFakeButtonEvent(dpy, 1, 0, 0); xlib.XFlush(dpy); time.sleep(0.1)
                asm_esc = unpack_asm(mcp, tmp, "cm5_esc.json")
                acts_esc = {a["mateId"]: a.get("homeDeg") for a in asm_esc["actuators"]}
                assert abs(acts_esc["mate-20"] - 22.0) < 0.01, f"Escape cancel did not restore SteerLeft: {acts_esc['mate-20']}"

                mid_ack_shot = ROOT / "workdir/drag-ackermann-live.png"

                def cap_ack_mid():
                    mcp.call("cad_screenshot", {"out": str(mid_ack_shot)})

                t_k0 = time.monotonic()
                xtest_drag(xlib, xtst, dpy, wx0, wy0, 618, 325, 550, 315, steps=20, mid_cb=cap_ack_mid, step_delay=0.015, post_delay=0.2)
                dt_k = time.monotonic() - t_k0
                asm_k1 = unpack_asm(mcp, tmp, "cm5_k1.json")
                im_k1 = inst_map(asm_k1)
                acts_k1 = {a["mateId"]: a.get("homeDeg") for a in asm_k1["actuators"]}
                lk1, rk1, horn1 = acts_k1["mate-20"], acts_k1["mate-21"], acts_k1["mate-42"]
                assert abs(lk1 - 22.0) > 2.0, f"LeftKnuckle did not steer: {lk1}"
                assert abs(rk1 - 19.03) > 1.5, f"RightKnuckle did not follow Ackermann coupling: {rk1}"
                assert abs(horn1 - 20.47) > 1.5, f"SteerServoHorn did not follow Ackermann coupling: {horn1}"
                assert abs(acts_k1.get("mate-55", 0.0) - acts0.get("mate-55", 0.0)) < 0.001, f"GripperJawR actuator moved during steering drag: {acts0.get('mate-55')} -> {acts_k1.get('mate-55')}"
                assert abs(acts_k1.get("mate-56", 0.0) - acts0.get("mate-56", 0.0)) < 0.001, f"GripperJawL actuator moved during steering drag: {acts0.get('mate-56')} -> {acts_k1.get('mate-56')}"
                rod = im_k1["AckermannTieRod"]["transform"]
                bolt_l = im_k1["TiePivotBoltL"]["transform"]["translation"]
                bolt_r = im_k1["TiePivotBoltR"]["transform"]["translation"]
                rz = math.radians(rod["rotation"]["z"])
                L = 48.9809445
                lx = rod["translation"]["x"] - L * math.sin(rz)
                ly = rod["translation"]["y"] + L * math.cos(rz)
                rx = rod["translation"]["x"] + L * math.sin(rz)
                ry = rod["translation"]["y"] - L * math.cos(rz)
                dl = math.hypot(lx - bolt_l["x"], ly - bolt_l["y"])
                dr = math.hypot(rx - bolt_r["x"], ry - bolt_r["y"])
                assert dl < 0.2 and dr < 0.2, f"AckermannTieRod disconnected at steering stop! dl={dl:.3f} mm, dr={dr:.3f} mm (LK={lk1:.2f}, RK={rk1:.2f})"
                assert abs(dist3(im_k1["GripperHead"]["transform"]["translation"], im_k1["GripperJawR"]["transform"]["translation"]) - d0_jawr) < 0.1, "GripperJawR detached during steering drag!"
                assert abs(dist3(im_k1["GripperHead"]["transform"]["translation"], im_k1["GripperJawL"]["transform"]["translation"]) - d0_jawl) < 0.1, "GripperJawL detached during steering drag!"
                assert mid_ack_shot.exists() and mid_ack_shot.stat().st_size > 10000
                assert dt_g < 4.0 and dt_k < 4.0, f"Real-time drag too slow: gripper={dt_g:.2f}s, ackermann={dt_k:.2f}s"

                # 3. AckermannTieRod coupler link drag
                mcp.call("cad_apply", {"ops": [{"op": "undo"}]})
                xtest_drag(xlib, xtst, dpy, wx0, wy0, 450, 372, 515, 378, steps=12, step_delay=0.015, post_delay=0.2)
                asm_t1 = unpack_asm(mcp, tmp, "cm5_t1.json")
                acts_t1 = {a["mateId"]: a.get("homeDeg") for a in asm_t1["actuators"]}
                lt1, rt1, hornt1 = acts_t1["mate-20"], acts_t1["mate-21"], acts_t1["mate-42"]
                assert abs(lt1 - 22.0) > 2.0 and abs(rt1 - 19.03) > 1.5 and abs(hornt1 - 20.47) > 1.5, acts_t1
                print(f"Part B passed: GripperJawL 20-step={dt_g:.2f}s (dd={abs(d1_jawl - d0_jawl):.3f} mm, {a56:.1f}/{a55:.1f} deg), Ackermann LK 20-step={dt_k:.2f}s ({lk1:.1f}/{rk1:.1f}/{horn1:.1f}), TieRod ({lt1:.1f}/{rt1:.1f}/{hornt1:.1f})")
            finally:
                xlib.XCloseDisplay(dpy)
                mcp.close()
                gui.kill()
                gui.wait(timeout=5)

            print("ALL DRAG ANIMATION TESTS PASSED")
        finally:
            xvfb.kill()
            xvfb.wait(timeout=5)


if __name__ == "__main__":
    main()
