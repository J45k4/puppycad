"""Headless Xvfb regression test for PuppyCAD native gear and four_bar joint couplings."""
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


ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD = ROOT / "workdir/flexscript/puppycad"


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


def get_rotations(mcp: McpClient, tmp: Path) -> dict[str, float]:
    out = tmp / "dump.json"
    mcp.call("cad_export", {"output": str(out), "mode": "unpack"})
    doc = json.loads(out.read_text())
    asm = next(it["data"] for it in doc["items"] if it["type"] == "assembly")
    return {i["name"]: i["transform"]["rotation"]["z"] for i in asm["instances"]}


def main() -> None:
    xvfb_bin = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(SDL_VIDEODRIVER="x11", SDL_AUDIODRIVER="dummy", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe", LP_NUM_THREADS="2")

    with tempfile.TemporaryDirectory(prefix="puppycad-couplings-") as td:
        tmp = Path(td)
        auth = tmp / "auth"
        auth.touch()
        number = next(n for n in range(95, 500) if not Path(f"/tmp/.X{n}-lock").exists() and not Path(f"/tmp/.X11-unix/X{n}").exists())
        display = f":{number}"
        subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
        xvfb = subprocess.Popen([xvfb_bin, display, "-screen", "0", "960x640x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
                                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True)
        gui = None
        mcp = None
        try:
            wait_for_x11(xvfb, display, auth)
            sock = str(tmp / "live.sock")
            reg = str(tmp / "reg.json")
            env = os.environ.copy()
            env.update(PUPPYCAD_LIVE_SOCK=sock, PUPPYCAD_LIVE_REGISTRY=reg, PUPPYCAD_BIN=str(PUPPYCAD))
            proj = tmp / "couplings.pcad"
            gui = subprocess.Popen([str(PUPPYCAD), str(proj)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            for _ in range(200):
                if Path(sock).exists():
                    p = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock, "status"], env=env, text=True, capture_output=True)
                    if p.returncode == 0 and json.loads(p.stdout).get("ok"):
                        break
                time.sleep(0.05)
            assert Path(sock).exists()

            mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock], env=env)
            mcp.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "coup-test", "version": "1.0"}})

            # 1. Build a Base + ArmL + ArmR + LinkBar assembly and test gear + four_bar couplings
            mcp.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "Base"},
                {"op": "add_sketch", "plane": "XY"},
                {"op": "add_rectangle", "cx": 0.0, "cy": 0.0, "width": 80.0, "height": 20.0},
                {"op": "extrude", "depth": 8.0},
                {"op": "create_part", "name": "Arm"},
                {"op": "add_sketch", "plane": "XY"},
                {"op": "add_rectangle", "cx": 0.0, "cy": 15.0, "width": 8.0, "height": 36.0},
                {"op": "extrude", "depth": 5.0},
                {"op": "create_part", "name": "LinkBar"},
                {"op": "add_sketch", "plane": "XY"},
                {"op": "add_rectangle", "cx": 20.0, "cy": 0.0, "width": 44.0, "height": 6.0},
                {"op": "extrude", "depth": 4.0},
                {"op": "create_assembly", "name": "CoupAsm"},
                {"op": "insert_occurrence", "assembly": "CoupAsm", "part": "Base", "name": "BaseOcc"},
                {"op": "ground_occurrence", "assembly": "CoupAsm", "instance": "BaseOcc"},
                {"op": "insert_occurrence", "assembly": "CoupAsm", "part": "Arm", "name": "ArmA"},
                {"op": "add_mate", "assembly": "CoupAsm", "type": "revolute", "name": "JointA",
                 "a": {"instance": "BaseOcc", "position": [-20.0, 0.0, 8.0]}, "b": {"instance": "ArmA", "position": [0.0, 0.0, 0.0]}},
                {"op": "insert_occurrence", "assembly": "CoupAsm", "part": "Arm", "name": "ArmB"},
                {"op": "add_mate", "assembly": "CoupAsm", "type": "revolute", "name": "JointB",
                 "a": {"instance": "BaseOcc", "position": [20.0, 0.0, 8.0]}, "b": {"instance": "ArmB", "position": [0.0, 0.0, 0.0]}},
                {"op": "insert_occurrence", "assembly": "CoupAsm", "part": "LinkBar", "name": "CouplerOcc"},
                {"op": "add_mate", "assembly": "CoupAsm", "type": "revolute", "name": "CouplerJoint",
                 "a": {"instance": "ArmA", "position": [0.0, 30.0, 5.0]}, "b": {"instance": "CouplerOcc", "position": [0.0, 0.0, 0.0]}},
            ]})

            # Test A: gear coupling (ratio = -1.0)
            mcp.call("cad_apply", {"save": True, "ops": [
                {"op": "add_coupling", "name": "GearMesh", "type": "gear", "master": "JointA", "slave": "JointB", "ratio": -1.0, "offsetDeg": 0.0},
                {"op": "drive_mate", "mate": "JointA", "angle": 25.0},
            ]})
            r1 = get_rotations(mcp, tmp)
            assert abs(r1["ArmA"] - 25.0) < 0.05, r1
            assert abs(r1["ArmB"] + 25.0) < 0.05, r1

            # Back-drive slave JointB -> master JointA follows
            mcp.call("cad_apply", {"save": True, "ops": [{"op": "drive_mate", "mate": "JointB", "angle": -15.0}]})
            r2 = get_rotations(mcp, tmp)
            assert abs(r2["ArmA"] - 15.0) < 0.05, r2
            assert abs(r2["ArmB"] + 15.0) < 0.05, r2

            # Single-track animation drives coupled slave too (check via cad_query bounds / open_motion)
            mcp.call("cad_apply", {"ops": [
                {"op": "create_animation", "name": "GearAnim", "durationMs": 1000, "fps": 10, "loop": True},
                {"op": "set_keyframe", "animation": "GearAnim", "mate": "JointA", "t": 0, "angle": 0.0},
                {"op": "set_keyframe", "animation": "GearAnim", "mate": "JointA", "t": 1000, "angle": 30.0},
                {"op": "open_motion", "open": True, "animation": "GearAnim", "t": 500, "collision": False},
            ]})
            q_anim = mcp.call("cad_query", {})
            objs_a = {o["name"]: o for o in q_anim["objects"]}
            # At +15 deg vs -15 deg, ArmA and ArmB tips are symmetric in Y and X!
            assert abs(objs_a["ArmA"]["minMm"][0] + objs_a["ArmB"]["maxMm"][0]) < 1.0, objs_a
            assert abs(objs_a["ArmA"]["maxMm"][1] - objs_a["ArmB"]["maxMm"][1]) < 1.0, objs_a

            # Test B: remove_coupling + four_bar parallelogram linkage (A=(-20,0), B=(20,0), rIn=30, rCoup=40, rOut=30)
            mcp.call("cad_apply", {"save": True, "ops": [
                {"op": "open_motion", "open": False, "collision": False},
                {"op": "remove_coupling", "coupling": "GearMesh"},
                {"op": "add_coupling", "name": "Parallelogram", "type": "four_bar",
                 "input": "JointA", "coupler": "CouplerJoint", "output": "JointB",
                 "groundA": [-20.0, 0.0], "groundB": [20.0, 0.0],
                 "rInput": 30.0, "rCoupler": 40.0, "rOutput": 30.0,
                 "inputZeroDeg": 90.0, "outputZeroDeg": 90.0, "couplerZeroDeg": 0.0,
                 "branch": 1, "couplerRelativeToInput": True},
                {"op": "drive_mate", "mate": "JointA", "angle": -20.0},
            ]})
            r3 = get_rotations(mcp, tmp)
            assert abs(r3["ArmA"] + 20.0) < 0.05, r3
            assert abs(r3["ArmB"] + 20.0) < 0.05, r3
            assert abs(r3["CouplerOcc"] - 0.0) < 0.05, r3

            print("ALL COUPLINGS TESTS PASSED")
        finally:
            if mcp is not None:
                mcp.close()
            if gui is not None:
                gui.kill()
                gui.wait(timeout=5)
            xvfb.kill()
            xvfb.wait(timeout=5)


if __name__ == "__main__":
    main()
