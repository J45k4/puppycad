"""Headless Xvfb end-to-end test for PDN DC solver, exact BVH clearance, plug_approach MRC, registration, 2D SVG section, and studio render."""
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
SECTION_SVG = ROOT / "workdir/section-test.svg"
STUDIO_PNG = ROOT / "workdir/studio-test.png"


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


def run() -> None:
    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(SDL_VIDEODRIVER="x11", SDL_AUDIODRIVER="dummy", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe", LP_NUM_THREADS="2")

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        auth = tmp_dir / "auth"
        auth.touch()
        number = next(n for n in range(95, 160) if not Path(f"/tmp/.X11-unix/X{n}").exists())
        display = f":{number}"
        subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
        server = subprocess.Popen([xvfb, display, "-screen", "0", "990x720x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True)
        sock_path = str(tmp_dir / "live.sock")
        reg_path = str(tmp_dir / "live-active.json")
        doc_path = tmp_dir / "phase3.pcad"
        app = mcp = None
        try:
            wait_for_x11(server, display, auth)
            env = os.environ.copy()
            env.update(PUPPYCAD_LIVE_SOCK=sock_path, PUPPYCAD_LIVE_REGISTRY=reg_path, PUPPYCAD_BIN=str(PUPPYCAD))
            app = subprocess.Popen([str(PUPPYCAD), str(doc_path)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            for _ in range(100):
                if Path(sock_path).exists():
                    probe = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "status"], env=env, text=True, capture_output=True)
                    if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                        break
                time.sleep(0.05)
            mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock_path], env)
            mcp.request("initialize", {"protocolVersion": "2024-11-05"})

            # 1. PDN copper resistance solver + Mezzanine registration check
            mcp.call("cad_apply", {"ops": [
                {"op": "add_component", "reference": "J1", "value": "IN", "footprint": "0603", "pins": [{"number": "1", "name": "PWR"}]},
                {"op": "add_component", "reference": "J2", "value": "OUT", "footprint": "0603", "pins": [{"number": "1", "name": "PWR"}]},
                {"op": "add_net", "name": "PWR"},
                {"op": "connect_pin", "net": "PWR", "component": "J1", "pin": "1"},
                {"op": "connect_pin", "net": "PWR", "component": "J2", "pin": "1"},
                {"op": "generate_pcb"},
                {"op": "set_board_outline", "width": 50.0, "height": 30.0},
                {"op": "set_board_stackup", "copperLayerCount": 4},
                {"op": "place_footprint", "component": "J1", "x": 10.0, "y": 15.0, "rotation": 0},
                {"op": "place_footprint", "component": "J2", "x": 30.0, "y": 15.0, "rotation": 0},
                # 20mm long, 2.0mm wide F.Cu strip (10 squares * 0.4794 mOhm/sq = 4.79 mOhm)
                {"op": "add_track", "net": "PWR", "layer": "F.Cu", "start": [9.0, 15.0], "end": [31.0, 15.0], "width": 2.0},
                {"op": "add_registration_check", "name": "MezzAlign", "refA": "J1", "refB": "J2", "expectedDeltaMm": [20.0, 0.0], "toleranceMm": 0.05},
            ]})
            q1, _ = mcp.call("cad_query", {
                "include_pcb": True,
                "include_pdn": True,
                "pdn": {"net": "PWR", "fromRef": "J1", "toRef": "J2", "gridMm": 0.5},
            })
            assert "mezzanine_misaligned" not in {i["code"] for i in q1["drc"]["issues"]}, q1["drc"]
            pdn1 = q1["pdn"]
            assert pdn1["status"] == "ok" and 3.0 <= pdn1["resistanceMohm"] <= 6.5, f"Unexpected PDN1: {pdn1}"

            # Add parallel In1.Cu strip + vias -> lower resistance; also shift J2 by 0.2mm -> mezzanine_misaligned
            mcp.call("cad_apply", {"ops": [
                {"op": "add_via", "net": "PWR", "at": [10.0, 15.0], "diameter": 0.8, "drill": 0.4},
                {"op": "add_via", "net": "PWR", "at": [30.0, 15.0], "diameter": 0.8, "drill": 0.4},
                {"op": "add_track", "net": "PWR", "layer": "In1.Cu", "start": [10.0, 15.0], "end": [30.0, 15.0], "width": 2.0},
                {"op": "place_footprint", "component": "J2", "x": 30.2, "y": 15.0, "rotation": 0},
            ]})
            q2, _ = mcp.call("cad_query", {
                "include_pcb": True,
                "include_pdn": True,
                "pdn": {"net": "PWR", "fromRef": "J1", "toRef": "J2", "gridMm": 0.5},
            })
            assert "mezzanine_misaligned" in {i["code"] for i in q2["drc"]["issues"]}, q2["drc"]
            pdn2 = q2["pdn"]
            assert pdn2["status"] == "ok" and pdn2["resistanceMohm"] < pdn1["resistanceMohm"], f"Expected lower 2-layer R: {pdn1} vs {pdn2}"

            # 2. Exact BVH clearance + plug_approach_blocked + 2D SVG cross-section + studio screenshot
            mcp.call("cad_apply", {"ops": [
                {"op": "create_part", "name": "BoxA", "color": "#2f6b99"},
                {"op": "add_sketch", "plane": "Top", "name": "SkA"},
                {"op": "add_rectangle", "sketch": "SkA", "cx": 0, "cy": 0, "width": 10.0, "height": 10.0},
                {"op": "extrude", "sketch": "SkA", "profile": 1, "depth": 10.0},
                {"op": "create_part", "name": "BoxB", "color": "#d66326"},
                {"op": "add_sketch", "plane": "Top", "name": "SkB"},
                {"op": "add_rectangle", "sketch": "SkB", "cx": 0, "cy": 0, "width": 10.0, "height": 10.0},
                {"op": "extrude", "sketch": "SkB", "profile": 1, "depth": 10.0},
                {"op": "add_mount_interface", "part": "BoxA", "name": "USBC_Plug", "kind": "plug_approach",
                 "origin": [5.0, 0, 5.0], "axis": [1, 0, 0], "uAxis": [0, 1, 0], "size": [12.0, 8.0, 25.0]},
                {"op": "create_assembly", "name": "ClearAsm"},
                {"op": "insert_occurrence", "assembly": "ClearAsm", "part": "BoxA", "name": "BoxA", "translation": [0, 0, 0]},
                {"op": "ground_occurrence", "assembly": "ClearAsm", "instance": "BoxA"},
                {"op": "set_collision", "assembly": "ClearAsm", "instance": "BoxA", "enabled": True},
                {"op": "insert_occurrence", "assembly": "ClearAsm", "part": "BoxB", "name": "BoxB", "translation": [15.0, 0, 0]},
                {"op": "set_collision", "assembly": "ClearAsm", "instance": "BoxB", "enabled": True},
            ]})
            m1, _ = mcp.call("cad_measure", {"a": "BoxA", "b": "BoxB", "clearance": True})
            assert abs(m1["minClearanceMm"] - 5.0) <= 0.05, f"Expected 5.0mm clearance, got {m1}"
            mrc1, _ = mcp.call("cad_query", {"include_mrc": True})
            assert "plug_approach_blocked" in {i["code"] for i in mrc1["mrc"]["issues"]}, mrc1["mrc"]

            # Rotate BoxB by 45 deg at X=15 -> corner reaches 15 - 5*sqrt(2) = 7.929 -> clearance = 2.929 mm
            mcp.call("cad_apply", {"ops": [
                {"op": "move_occurrence", "assembly": "ClearAsm", "instance": "BoxB", "translation": [15.0, 0, 0], "rotation": [0, 0, 45.0]},
            ]})
            m2, _ = mcp.call("cad_measure", {"a": "BoxA", "b": "BoxB", "clearance": True})
            expected_rot = 15.0 - 5.0 - 5.0 * math.sqrt(2.0)
            assert abs(m2["minClearanceMm"] - expected_rot) <= 0.15, f"Expected {expected_rot:.2f}mm, got {m2}"

            # Move BoxB outside 25mm plug approach prism -> plug_approach_blocked clears
            mcp.call("cad_apply", {"ops": [
                {"op": "move_occurrence", "assembly": "ClearAsm", "instance": "BoxB", "translation": [40.0, 0, 0], "rotation": [0, 0, 45.0]},
            ]})
            mrc2, _ = mcp.call("cad_query", {"include_mrc": True})
            assert "plug_approach_blocked" not in {i["code"] for i in mrc2["mrc"]["issues"]}, mrc2["mrc"]

            # 3. 2D Cross-section SVG + query summary + studio screenshot
            mcp.call("cad_apply", {"ops": [
                {"op": "export_section", "axis": "Z", "offsetMm": 5.0, "out": str(SECTION_SVG), "title": "BoxA & BoxB Z=5mm"},
            ]})
            sec_q, _ = mcp.call("cad_query", {"include_section": True, "axis": "Z", "offsetMm": 5.0})
            assert sec_q["section"]["partCount"] == 2 and sec_q["section"]["segmentCount"] >= 8, sec_q["section"]
            svg_txt = SECTION_SVG.read_text()
            assert "<svg" in svg_txt and "<line" in svg_txt and "BoxA" in svg_txt and "BoxB" in svg_txt

            mcp.call("cad_screenshot", {"out": str(STUDIO_PNG), "yaw": 35, "pitch": 25, "fit": True, "studio": True})
            assert STUDIO_PNG.exists() and STUDIO_PNG.stat().st_size > 1000
            print("ALL PHASE 3 ANALYSIS & SECTION TESTS PASSED", pdn1["resistanceMohm"], pdn2["resistanceMohm"], m1["minClearanceMm"], m2["minClearanceMm"])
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
