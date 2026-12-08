"""Headless Xvfb end-to-end test for PuppyCAD scale/STEP uncapping, 3D pipeSweep, and standard hardware library."""
import ctypes as C
import json
import os
import secrets
import shutil
import subprocess
import sys
import tempfile
import time
from pathlib import Path
from zipfile import ZipFile
from xml.etree import ElementTree as ET


ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD = ROOT / "workdir/flexscript/puppycad"
SCREENSHOT_OUT = ROOT / "workdir/cad-lib-showcase.png"


class McpClient:
    """Persistent line-delimited JSON-RPC 2.0 MCP client over stdio."""

    def __init__(self, cmd: list[str], env: dict[str, str]):
        self.proc = subprocess.Popen(
            cmd,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
            env=env,
        )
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
                raise RuntimeError(f"MCP server closed unexpectedly (stderr={err!r})")
            raw = raw.strip()
            if raw:
                msg = json.loads(raw)
                if msg.get("id") == req_id:
                    return msg

    def call(self, name: str, arguments: dict | None = None) -> tuple[dict, dict]:
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        result = resp["result"]
        assert not result.get("isError"), f"{name} failed: {result}"
        payload = json.loads(result["content"][0]["text"])
        return payload, result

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
            err = server.stderr.read().decode() if server.stderr else ""
            raise RuntimeError(f"Xvfb exited early: {err}")
        time.sleep(0.05)
    raise RuntimeError(f"Xvfb failed to accept XOpenDisplay on {display}")


def run() -> None:
    if not os.access(PUPPYCAD, os.X_OK):
        raise SystemExit(f"Missing built binary: {PUPPYCAD}")
    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    if not os.access(xvfb, os.X_OK):
        raise SystemExit("Headless test requires Xvfb.")

    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(
        SDL_VIDEODRIVER="x11",
        SDL_AUDIODRIVER="dummy",
        LIBGL_ALWAYS_SOFTWARE="1",
        GALLIUM_DRIVER="llvmpipe",
        LP_NUM_THREADS="2",
    )

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        auth = tmp_dir / "auth"
        auth.touch()
        number = next(n for n in range(95, 160) if not Path(f"/tmp/.X11-unix/X{n}").exists())
        display = f":{number}"
        subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
        server = subprocess.Popen(
            [xvfb, display, "-screen", "0", "990x720x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
            stdout=subprocess.DEVNULL,
            stderr=subprocess.PIPE,
            start_new_session=True,
        )
        sock_path = str(tmp_dir / "live.sock")
        reg_path = str(tmp_dir / "live-active.json")
        doc_path = tmp_dir / "cad-lib.pcad"

        app = None
        mcp = None
        try:
            wait_for_x11(server, display, auth)
            env = os.environ.copy()
            env.update(
                PUPPYCAD_LIVE_SOCK=sock_path,
                PUPPYCAD_LIVE_REGISTRY=reg_path,
                PUPPYCAD_BIN=str(PUPPYCAD),
            )
            app = subprocess.Popen([str(PUPPYCAD), str(doc_path)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            for _ in range(100):
                if Path(sock_path).exists():
                    probe = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "status"], env=env, text=True, capture_output=True)
                    if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                        break
                if app.poll() is not None:
                    raise RuntimeError(f"GUI exited early: {app.stderr.read().decode()}")
                time.sleep(0.05)
            else:
                raise RuntimeError("Timed out waiting for PuppyCAD live socket")

            mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock_path], env)
            mcp.request("initialize", {"protocolVersion": "2024-11-05"})

            # 1. Test set_mesh_budget("large") + 45 occurrences STEP export (> 16/32 limit) + import_step
            ops = [
                {"op": "create_part", "name": "CylPart"},
                {"op": "add_sketch", "plane": "Top", "name": "CylSk"},
                {"op": "add_circle", "sketch": "CylSk", "cx": 0, "cy": 0, "radius": 4.0, "segments": 16},
                {"op": "extrude", "sketch": "CylSk", "profile": 1, "depth": 10.0, "name": "CylPad"},
                {"op": "create_assembly", "name": "BigAsm"},
                {"op": "set_mesh_budget", "assembly": "BigAsm", "budget": "large"},
            ]
            for i in range(45):
                ops.append({
                    "op": "insert_occurrence",
                    "assembly": "BigAsm",
                    "part": "CylPart",
                    "name": f"Cyl_{i}",
                    "translation": [(i % 9) * 12.0, (i // 9) * 12.0, 0.0],
                })
            mcp.call("cad_apply", {"ops": ops, "save": True})
            big_step = tmp_dir / "big_asm.step"
            mcp.call("cad_export", {"output": str(big_step), "mode": "export", "assembly": "BigAsm"})
            assert big_step.exists() and big_step.stat().st_size > 10000, f"Expected big STEP, got {big_step}"

            # Re-import first body from STEP via import_step
            mcp.call("cad_apply", {"ops": [
                {"op": "import_step", "path": str(big_step), "name": "ReimportedCyl", "bodyIndex": 0}
            ], "save": True})
            q_imp, _ = mcp.call("cad_query", {})
            assert q_imp["bounds"]["maxMm"][2] >= 9.9, f"Unexpected reimported STEP bounds: {q_imp['bounds']}"

            # 2. Test add_pipe_sweep: 3D multi-bend cable with bendRadiusMm
            mcp.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "CableHarness", "color": "#cc3322", "material": "pvc"},
                {
                    "op": "add_pipe_sweep",
                    "part": "CableHarness",
                    "name": "BatteryLead",
                    "points": [[0, 0, 0], [20, 0, 0], [20, 25, 0], [20, 25, 18]],
                    "diameterMm": 3.0,
                    "bendRadiusMm": 4.0,
                    "segments": 12,
                },
            ], "save": True})
            q_cable, _ = mcp.call("cad_query", {})
            b_cable = q_cable["bounds"]
            assert b_cable["minMm"][1] <= -1.49 and b_cable["maxMm"][0] > 21.4 and b_cable["maxMm"][2] >= 18.0, b_cable
            cable_3mf = tmp_dir / "cable.3mf"
            cable_step = tmp_dir / "cable.step"
            mcp.call("cad_export", {"output": str(cable_3mf), "mode": "export"})
            mcp.call("cad_export", {"output": str(cable_step), "mode": "export"})
            assert cable_step.exists() and cable_step.stat().st_size > 500
            with ZipFile(cable_3mf) as zf:
                model = ET.fromstring(zf.read("3D/3dmodel.model"))
                assert len(model.findall(".//{*}triangle")) > 20

            # BVH collision check on pipeSweep inside an assembly
            mcp.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "TestBlock"},
                {"op": "add_sketch", "plane": "Top", "name": "BlkSk"},
                {"op": "add_rectangle", "sketch": "BlkSk", "cx": 0, "cy": 0, "width": 6.0, "height": 6.0},
                {"op": "extrude", "sketch": "BlkSk", "profile": 1, "depth": 6.0},
                {"op": "create_assembly", "name": "CableAsm"},
                {"op": "insert_occurrence", "assembly": "CableAsm", "part": "CableHarness", "name": "CableOcc", "translation": [0, 0, 0]},
                {"op": "set_collision", "assembly": "CableAsm", "instance": "CableOcc", "enabled": True},
                {"op": "insert_occurrence", "assembly": "CableAsm", "part": "TestBlock", "name": "BlockOcc", "translation": [20, 12, -2]},
                {"op": "set_collision", "assembly": "CableAsm", "instance": "BlockOcc", "enabled": True},
            ], "save": True})
            m_hit, _ = mcp.call("cad_measure", {"mesh": True})
            assert m_hit["overlapCount"] > 0, f"Expected BVH hit on cable sweep, got {m_hit}"
            mcp.call("cad_apply", {"ops": [
                {"op": "move_occurrence", "assembly": "CableAsm", "instance": "BlockOcc", "translation": [20, 12, 25]},
            ], "save": True})
            m_clr, _ = mcp.call("cad_measure", {"mesh": True})
            assert m_clr["overlapCount"] == 0, f"Expected 0 BVH overlap after moving block, got {m_clr}"

            # 3. Test add_hardware (all 6 kinds) + showcase assembly + BOM + screenshot
            mcp.call("cad_apply", {"ops": [
                {"op": "create_assembly", "name": "HardwareShowcase"},
                {"op": "add_hardware", "kind": "screw", "thread": "M3", "lengthMm": 10.0, "name": "M3x10_SHCS",
                 "manufacturer": "McMaster", "part_number": "91290A115",
                 "assembly": "HardwareShowcase", "instanceName": "Screw", "translation": [0, 0, 10]},
                {"op": "add_hardware", "kind": "shoulder_screw", "headDiaMm": 13.0, "headHeightMm": 5.5,
                 "shoulderDiaMm": 8.0, "shoulderLengthMm": 35.0, "threadDiaMm": 6.0, "threadLengthMm": 10.0,
                 "name": "ISO7379_M6", "manufacturer": "Elesa+Ganter", "part_number": "ISO7379-8-M6-35",
                 "assembly": "HardwareShowcase", "instanceName": "ShoulderScrew", "translation": [25, 0, 45]},
                {"op": "add_hardware", "kind": "nut", "thread": "M3", "name": "M3_HexNut",
                 "manufacturer": "McMaster", "part_number": "90592A085",
                 "assembly": "HardwareShowcase", "instanceName": "Nut", "translation": [50, 0, 0]},
                {"op": "add_hardware", "kind": "spacer", "odMm": 6.0, "idMm": 3.2, "lengthMm": 15.0, "hex": True,
                 "name": "M3_15mm_Standoff", "manufacturer": "Wurth", "part_number": "970150365",
                 "assembly": "HardwareShowcase", "instanceName": "Standoff", "translation": [75, 0, 0]},
                {"op": "add_hardware", "kind": "bearing", "preset": "688-2RS",
                 "manufacturer": "EZO", "part_number": "688-2RS",
                 "assembly": "HardwareShowcase", "instanceName": "Bearing", "translation": [100, 0, 0]},
                {"op": "add_hardware", "kind": "hub", "preset": "Pololu2693",
                 "assembly": "HardwareShowcase", "instanceName": "Hub", "translation": [132, 0, 0]},
            ], "fit": True})
            bom_q, _ = mcp.call("cad_query", {"include_bom": True, "assembly": "HardwareShowcase"})
            mpns = {it.get("part_number") for it in bom_q["bom"]["items"]}
            assert {"91290A115", "ISO7379-8-M6-35", "90592A085", "970150365", "688-2RS", "2693"}.issubset(mpns), mpns
            mcp.call("cad_screenshot", {"out": str(SCREENSHOT_OUT), "yaw": 35, "pitch": 25, "fit": True})
            assert SCREENSHOT_OUT.exists() and SCREENSHOT_OUT.stat().st_size > 1000
            print("ALL SCALE & CAD LIBRARY TESTS PASSED")
        finally:
            if mcp is not None:
                mcp.close()
            if app is not None:
                app.terminate()
                try:
                    app.wait(timeout=5)
                except subprocess.TimeoutExpired:
                    app.kill()
            server.terminate()
            server.wait(timeout=5)


if __name__ == "__main__":
    run()
