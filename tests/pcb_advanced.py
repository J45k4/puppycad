"""Headless Xvfb end-to-end test for PuppyCAD 4-layer PCB, KiCad .kicad_mod import, and fab-ready DRC."""
import ctypes as C
import json
import os
import secrets
import shutil
import subprocess
import tempfile
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD = ROOT / "workdir/flexscript/puppycad"
PRETTY = ROOT / "workdir/puppybot-designs/cm5-stack/PuppyBot.pretty"
SHOT_2D = ROOT / "workdir/pcb-4layer-2d.png"
SHOT_2D_ZOOM = ROOT / "workdir/pcb-2d-closeup-zoom.png"
SHOT_3D = ROOT / "workdir/pcb-4layer-3d.png"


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


def scroll_wheel(x: int, y: int, button: int, count: int) -> None:
    xlib = C.CDLL("libX11.so.6")
    xtest = C.CDLL("libXtst.so.6")
    xlib.XOpenDisplay.argtypes = [C.c_char_p]
    xlib.XOpenDisplay.restype = C.c_void_p
    xlib.XDefaultRootWindow.argtypes = [C.c_void_p]
    xlib.XDefaultRootWindow.restype = C.c_ulong
    xlib.XWarpPointer.argtypes = [C.c_void_p, C.c_ulong, C.c_ulong, C.c_int, C.c_int, C.c_uint, C.c_uint, C.c_int, C.c_int]
    xlib.XSync.argtypes = [C.c_void_p, C.c_int]
    xlib.XCloseDisplay.argtypes = [C.c_void_p]
    xtest.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
    conn = xlib.XOpenDisplay(None)
    assert conn, "Failed to open X11 display for wheel test"
    try:
        root = xlib.XDefaultRootWindow(conn)
        xlib.XWarpPointer(conn, 0, root, 0, 0, 0, 0, x, y)
        xlib.XSync(conn, 0)
        for _ in range(count):
            xtest.XTestFakeButtonEvent(conn, button, 1, 0)
            xtest.XTestFakeButtonEvent(conn, button, 0, 0)
            xlib.XSync(conn, 0)
            time.sleep(0.02)
        time.sleep(0.2)
    finally:
        xlib.XCloseDisplay(conn)


def drc_codes(mcp: McpClient) -> tuple[dict, set[str]]:
    q, _ = mcp.call("cad_query", {"include_pcb": True})
    drc = q["drc"]
    return drc, {i["code"] for i in drc.get("issues", [])}


def run() -> None:
    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(SDL_VIDEODRIVER="x11", SDL_AUDIODRIVER="dummy", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe", LP_NUM_THREADS="2")

    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        auth = tmp_dir / "auth"
        auth.touch()
        number = next(n for n in range(95, 350) if not Path(f"/tmp/.X11-unix/X{n}").exists() and not Path(f"/tmp/.X{n}-lock").exists())
        display = f":{number}"
        subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
        server = subprocess.Popen([xvfb, display, "-screen", "0", "990x720x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
                                  stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True)
        sock_path = str(tmp_dir / "live.sock")
        reg_path = str(tmp_dir / "live-active.json")
        doc_path = tmp_dir / "pcb-adv.pcad"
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

            # 1. Build schematic + components + import real KiCad .kicad_mod footprints + custom mezzanine rowPair
            usbc_mod = PRETTY / "USB_C_Receptacle_HRO_TYPE-C-31-M-12_Edge.kicad_mod"
            esp_mod = PRETTY / "ESP32-S3-WROOM-1_Edge.kicad_mod"
            assert usbc_mod.exists() and esp_mod.exists(), "Missing PuppyBot.pretty test footprints"

            mcp.call("cad_apply", {"ops": [
                {"op": "add_component", "reference": "J1", "value": "USB-C", "footprint": "USB_C",
                 "pins": [{"number": "1", "name": "GND"}, {"number": "2", "name": "USB_DP"}, {"number": "3", "name": "USB_DM"}]},
                {"op": "add_component", "reference": "U1", "value": "ESP32-S3", "footprint": "ESP32",
                 "pins": [{"number": "1", "name": "GND"}, {"number": "2", "name": "USB_DP"}, {"number": "3", "name": "USB_DM"}]},
                {"op": "add_component", "reference": "M1", "value": "DF40-20", "footprint": "DF40-20",
                 "pins": [{"number": str(i + 1), "name": f"P{i+1}"} for i in range(20)]},
                {"op": "add_component", "reference": "R1", "value": "10k", "footprint": "0603",
                 "pins": [{"number": "1", "name": "A"}, {"number": "2", "name": "B"}]},
                {"op": "add_net", "name": "GND"},
                {"op": "add_net", "name": "USB_DP"},
                {"op": "add_net", "name": "USB_DM"},
                {"op": "add_net", "name": "SIG1"},
                {"op": "connect_pin", "net": "GND", "component": "J1", "pin": "1"},
                {"op": "connect_pin", "net": "GND", "component": "U1", "pin": "1"},
                {"op": "connect_pin", "net": "GND", "component": "M1", "pin": "1"},
                {"op": "connect_pin", "net": "USB_DP", "component": "J1", "pin": "2"},
                {"op": "connect_pin", "net": "USB_DP", "component": "U1", "pin": "2"},
                {"op": "connect_pin", "net": "USB_DM", "component": "J1", "pin": "3"},
                {"op": "connect_pin", "net": "USB_DM", "component": "U1", "pin": "3"},
                {"op": "import_footprint", "component": "J1", "path": str(usbc_mod)},
                {"op": "import_footprint", "component": "U1", "path": str(esp_mod)},
                {"op": "add_land_pattern", "component": "M1", "footprint": "DF40-20",
                 "min": [-3.0, -2.0], "max": [3.0, 2.0],
                 "courtyard": {"min": [-3.5, -2.5], "max": [3.5, 2.5]},
                 "rowPair": {"pinsPerRow": 10, "pitchMm": 0.4, "rowGapMm": 2.0, "padW": 0.25, "padH": 0.9}},
            ]})
            insp, _ = mcp.call("cad_inspect", {})
            comps = {c["reference"]: c for c in insp["document"]["electrical"]["components"]}
            assert len(comps["J1"]["landPattern"]["pads"]) >= 12, comps["J1"]["landPattern"]
            assert "courtyard" in comps["U1"]["landPattern"], comps["U1"]["landPattern"]
            assert len(comps["M1"]["landPattern"]["pads"]) == 20, len(comps["M1"]["landPattern"]["pads"])

            # 2. Generate 4-layer board, place components, test crossing tracks on F.Cu vs In1.Cu + In1.Cu GND zone
            mcp.call("cad_apply", {"ops": [
                {"op": "generate_pcb"},
                {"op": "set_board_outline", "width": 100.0, "height": 80.0},
                {"op": "set_board_stackup", "copperLayerCount": 4, "impedanceControlled": True, "minDrillMm": 0.20, "maxDiffSkewMm": 0.5},
                {"op": "place_footprint", "component": "J1", "x": 20.0, "y": 20.0, "rotation": 0},
                {"op": "place_footprint", "component": "U1", "x": 75.0, "y": 50.0, "rotation": 0},
                {"op": "place_footprint", "component": "M1", "x": 50.0, "y": 40.0, "rotation": 0},
                {"op": "place_footprint", "component": "R1", "x": 15.0, "y": 60.0, "rotation": 0},
                # Connect GND via THT/vias to In1.Cu GND zone
                {"op": "add_copper_zone", "net": "GND", "layer": "In1.Cu"},
                {"op": "add_track", "net": "GND", "layer": "F.Cu", "start": [16.8, 17.5], "end": [16.8, 14.0], "width": 0.3},
                {"op": "add_via", "net": "GND", "at": [16.8, 14.0], "diameter": 0.8, "drill": 0.4},
                # Crossing tracks: SIG1 on In1.Cu crosses USB_DP & USB_DM on F.Cu (no short!)
                {"op": "add_track", "net": "SIG1", "layer": "In1.Cu", "start": [30.0, 20.0], "end": [30.0, 40.0], "width": 0.3},
                # Differential pair USB_DP & USB_DM: USB_DM has extra 10mm on B.Cu -> triggers diff_pair_skew
                {"op": "add_track", "net": "USB_DP", "layer": "F.Cu", "start": [20.0, 25.0], "end": [40.0, 25.0], "width": 0.2},
                {"op": "add_track", "net": "USB_DM", "layer": "F.Cu", "start": [20.0, 26.0], "end": [40.0, 26.0], "width": 0.2},
                {"op": "add_track", "net": "USB_DM", "layer": "B.Cu", "start": [25.0, 30.0], "end": [35.0, 30.0], "width": 0.25},
            ]})
            # Check crossing tracks on In1.Cu vs F.Cu don't short, while diff_pair_skew fires on USB_DM extra 10mm
            drc, codes = drc_codes(mcp)
            assert "copper_clearance" not in codes, f"False short across F.Cu/In1.Cu: {drc}"
            assert "diff_pair_skew" in codes, f"Expected diff_pair_skew, got: {codes}"

            # Remove extra In1.Cu track, test colliding tracks on In1.Cu
            tr_id = drc["trackCount"]
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_track", "track": f"trk-{tr_id}"},
                {"op": "add_track", "net": "SIG1", "layer": "In1.Cu", "start": [10.0, 70.0], "end": [30.0, 70.0], "width": 0.4},
                {"op": "add_track", "net": "USB_DP", "layer": "In1.Cu", "start": [20.0, 68.0], "end": [20.0, 72.0], "width": 0.4},
            ]})
            _, codes = drc_codes(mcp)
            assert "copper_clearance" in codes, f"Expected In1.Cu copper_clearance, got: {codes}"

            # Remove colliding In1.Cu tracks, test keepout_violation & min_drill_violation
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_track", "track": f"trk-{tr_id}"},
                {"op": "remove_track", "track": f"trk-{tr_id + 1}"},
                {"op": "add_keepout", "name": "ModuleZone", "kind": "module", "layer": "F.CrtYd",
                 "min": [40.0, 30.0], "max": [60.0, 50.0], "excludeRef": "M1"},
                {"op": "place_footprint", "component": "R1", "x": 45.0, "y": 40.0, "rotation": 0},
                {"op": "add_via", "net": "SIG1", "at": [30.0, 20.0], "diameter": 0.5, "drill": 0.10},
            ]})
            _, codes = drc_codes(mcp)
            assert "keepout_violation" in codes, f"Expected keepout_violation, got: {codes}"
            assert "min_drill_violation" in codes, f"Expected min_drill_violation, got: {codes}"

            # Move R1 outside keepout and capture 2D & 3D 4-layer screenshots
            mcp.call("cad_apply", {"ops": [
                {"op": "place_footprint", "component": "R1", "x": 15.0, "y": 60.0, "rotation": 0},
                {"op": "open_pcb", "open": True, "view": "2d", "fit": True},
            ]})
            mcp.call("cad_screenshot", {"out": str(SHOT_2D)})

            # Verify 2D PCB wheel scroll-in goes well past the old 355% cap (up to 5000%) and zooms back out cleanly
            st_2d_0, _ = mcp.call("cad_status", {})
            z0 = st_2d_0.get("pcb2d", {}).get("zoomPercent", 0)
            assert 10 <= z0 <= 1333, f"Expected initial fitted 2D PCB zoomPercent, got: {st_2d_0}"
            scroll_wheel(625, 410, 4, 28)
            st_2d_1, _ = mcp.call("cad_status", {})
            z1 = st_2d_1.get("pcb2d", {}).get("zoomPercent", 0)
            assert z1 > 1500 and z1 <= 5000, f"Expected deep 2D PCB scroll-in zoom >1500%..5000%, got: {st_2d_1}"
            mcp.call("cad_screenshot", {"out": str(SHOT_2D_ZOOM)})
            assert SHOT_2D_ZOOM.exists() and SHOT_2D_ZOOM.stat().st_size > 0
            scroll_wheel(625, 410, 5, 10)
            st_2d_2, _ = mcp.call("cad_status", {})
            z2 = st_2d_2.get("pcb2d", {}).get("zoomPercent", 0)
            assert z2 < z1, f"Expected 2D PCB scroll-out to decrease zoom ({z1} -> {z2})"

            mcp.call("cad_apply", {"ops": [
                {"op": "open_pcb", "open": True, "view": "3d", "preset": "iso"},
            ]})
            mcp.call("cad_screenshot", {"out": str(SHOT_3D)})
            assert SHOT_2D.exists() and SHOT_3D.exists()

            # 3. Verify seeded multi-start autorouting and 3x2 autoroute race ops
            mcp.call("cad_apply", {"ops": [
                {"op": "add_component", "reference": "R2", "value": "10k", "footprint": "0603",
                 "pins": [{"number": "1", "name": "A"}, {"number": "2", "name": "B"}]},
                {"op": "connect_pin", "net": "SIG1", "component": "R1", "pin": "1"},
                {"op": "connect_pin", "net": "SIG1", "component": "R2", "pin": "1"},
                {"op": "place_footprint", "component": "R2", "x": 30.0, "y": 60.0, "rotation": 0},
                {"op": "auto_route_pcb", "seed": 2, "seeds": 2},
            ]})
            drc_seeded, _ = drc_codes(mcp)
            assert drc_seeded["trackCount"] > 0, f"Expected tracks from seeded auto_route_pcb: {drc_seeded}"

            mcp.call("cad_apply", {"ops": [
                {"op": "start_autoroute_race", "baseSeed": 0, "paused": True, "hideSidebar": True},
            ]})
            st, _ = mcp.call("cad_status", {})
            race = st.get("autorouteRace", {})
            assert race.get("active") is True, f"Expected active autorouteRace: {st}"
            assert len(race.get("seeds", [])) == 6, f"Expected 6 race seeds: {race}"

            mcp.call("cad_apply", {"ops": [
                {"op": "step_autoroute_race", "steps": 3},
            ]})
            st, _ = mcp.call("cad_status", {})
            race = st.get("autorouteRace", {})
            assert race.get("active") is True, f"Expected active autorouteRace after steps: {st}"
            assert any(s.get("stage", 0) >= 1 for s in race.get("seeds", [])), f"Expected stage >= 1 after 3 steps: {race}"

            mcp.call("cad_apply", {"ops": [
                {"op": "step_autoroute_race", "finish": True},
            ]})
            st, _ = mcp.call("cad_status", {})
            race = st.get("autorouteRace", {})
            assert race.get("done") is True, f"Expected done autorouteRace: {st}"
            winner = race.get("winner", -1)
            assert 0 <= winner < 6, f"Expected valid winner index: {race}"
            assert all(s.get("stage") == 6 and s.get("routed", 0) > 0 for s in race.get("seeds", [])), f"Expected all 6 seeds finished with routed > 0: {race}"

            mcp.call("cad_apply", {"ops": [
                {"op": "apply_autoroute_race"},
            ]})
            st, _ = mcp.call("cad_status", {})
            assert not st.get("autorouteRace", {}).get("active"), f"Expected autorouteRace cleared after apply: {st}"
            drc_race, _ = drc_codes(mcp)
            assert drc_race["trackCount"] > 0, f"Expected tracks after apply_autoroute_race: {drc_race}"

            mcp.call("cad_apply", {"ops": [
                {"op": "start_autoroute_race", "baseSeed": 10, "paused": True},
            ]})
            mcp.call("cad_apply", {"ops": [
                {"op": "cancel_autoroute_race"},
            ]})
            st, _ = mcp.call("cad_status", {})
            assert not st.get("autorouteRace", {}).get("active"), f"Expected autorouteRace cleared after cancel: {st}"

            # 6. Verify 4-layer fine-pitch (0.40mm pitch) autorouting reaches 100% routed with 0 copper/width/edge/drill DRC errors
            fp_pads = []
            for i in range(6):
                fp_pads.append({"number": str(i + 1), "at": [-1.2, -1.0 + i * 0.4], "size": [0.55, 0.2], "shape": "rect"})
                fp_pads.append({"number": str(i + 7), "at": [1.2, -1.0 + i * 0.4], "size": [0.55, 0.2], "shape": "rect"})
            mcp.call("cad_apply", {"ops": [
                {"op": "add_component", "reference": "U_FP", "value": "FinePitch12", "footprint": "FP_040_12",
                 "pins": [{"number": str(i + 1), "name": f"P{i+1}"} for i in range(12)]},
                {"op": "add_land_pattern", "component": "U_FP", "footprint": "FP_040_12", "min": [-1.6, -1.4], "max": [1.6, 1.4], "pads": fp_pads},
                {"op": "add_component", "reference": "R_FP1", "value": "10k", "footprint": "0603",
                 "pins": [{"number": "1", "name": "A"}, {"number": "2", "name": "B"}]},
                {"op": "add_component", "reference": "R_FP2", "value": "10k", "footprint": "0603",
                 "pins": [{"number": "1", "name": "A"}, {"number": "2", "name": "B"}]},
                {"op": "add_net", "name": "FP_SIG1"},
                {"op": "add_net", "name": "FP_SIG2"},
                {"op": "connect_pin", "net": "FP_SIG1", "component": "U_FP", "pin": "1"},
                {"op": "connect_pin", "net": "FP_SIG1", "component": "R_FP1", "pin": "1"},
                {"op": "connect_pin", "net": "FP_SIG2", "component": "U_FP", "pin": "2"},
                {"op": "connect_pin", "net": "FP_SIG2", "component": "R_FP2", "pin": "1"},
                {"op": "connect_pin", "net": "GND", "component": "U_FP", "pin": "3"},
                {"op": "connect_pin", "net": "GND", "component": "R_FP1", "pin": "2"},
                {"op": "connect_pin", "net": "GND", "component": "R_FP2", "pin": "2"},
                {"op": "place_footprint", "component": "U_FP", "at": [22.0, 22.0], "rotation": 0, "side": "front"},
                {"op": "place_footprint", "component": "R_FP1", "at": [15.0, 20.0], "rotation": 0, "side": "front"},
                {"op": "place_footprint", "component": "R_FP2", "at": [29.0, 24.0], "rotation": 0, "side": "front"},
                {"op": "auto_route_pcb", "seed": 1, "seeds": 2},
            ]})
            drc_fp, fp_codes = drc_codes(mcp)
            for forbidden in ("copper_clearance", "minimum_track_width", "copper_edge_clearance", "min_drill_violation"):
                assert forbidden not in fp_codes, f"Unexpected 4-layer fine-pitch DRC issue {forbidden}: {drc_fp['issues']}"
            q_fp, _ = mcp.call("cad_query", {"include_pcb": True, "include_netlist": True})
            fp_net_ids = {n["id"] for n in q_fp["netlist"]["nets"] if n["name"] in ("FP_SIG1", "FP_SIG2")}
            for iss in drc_fp["issues"]:
                if iss.get("code") == "unrouted_net":
                    assert iss.get("netId") not in fp_net_ids, f"Fine-pitch net remained unrouted: {iss}"
            assert drc_fp["trackCount"] > 0, f"Expected tracks after 4-layer fine-pitch autoroute: {drc_fp}"

            # 7. Verify configurable NxM Race View (4x4 = 16 seeds, and auto-grid seeds=9 -> 3x3)
            mcp.call("cad_apply", {"ops": [
                {"op": "start_autoroute_race", "baseSeed": 0, "cols": 4, "rows": 4, "paused": True, "hideSidebar": True},
            ]})
            st4, _ = mcp.call("cad_status", {})
            r4 = st4.get("autorouteRace", {})
            assert r4.get("active") is True and r4.get("count") == 16 and r4.get("cols") == 4 and r4.get("rows") == 4, r4
            assert len(r4.get("seeds", [])) == 16, r4
            mcp.call("cad_apply", {"ops": [
                {"op": "step_autoroute_race", "finish": True},
                {"op": "apply_autoroute_race", "index": 15},
            ]})
            st_after, _ = mcp.call("cad_status", {})
            assert not st_after.get("autorouteRace", {}).get("active"), st_after

            mcp.call("cad_apply", {"ops": [
                {"op": "start_autoroute_race", "baseSeed": 5, "seeds": 9, "paused": True},
            ]})
            st9, _ = mcp.call("cad_status", {})
            r9 = st9.get("autorouteRace", {})
            assert r9.get("count") == 9 and r9.get("cols") == 3 and r9.get("rows") == 3, r9
            mcp.call("cad_apply", {"ops": [{"op": "cancel_autoroute_race"}]})

            mcp.call("cad_apply", {"ops": [
                {"op": "start_autoroute_race", "baseSeed": 0, "cols": 12, "rows": 12, "paused": True, "hideSidebar": True},
            ]})
            st12, _ = mcp.call("cad_status", {})
            r12 = st12.get("autorouteRace", {})
            assert r12.get("count") == 144 and r12.get("cols") == 12 and r12.get("rows") == 12, r12
            assert len(r12.get("seeds", [])) == 144, len(r12.get("seeds", []))
            mcp.call("cad_apply", {"ops": [{"op": "cancel_autoroute_race"}]})

            # 8. Verify parallel fork() + MAP_SHARED race (paused=False, 4x4=16 seeds)
            mcp.call("cad_apply", {"ops": [
                {"op": "start_autoroute_race", "baseSeed": 0, "cols": 4, "rows": 4, "paused": False, "hideSidebar": True},
                {"op": "step_autoroute_race", "finish": True},
                {"op": "apply_autoroute_race"},
            ]})
            st_par, _ = mcp.call("cad_status", {})
            assert not st_par.get("autorouteRace", {}).get("active"), st_par
            drc_par, par_codes = drc_codes(mcp)
            for forbidden in ("copper_clearance", "minimum_track_width", "copper_edge_clearance", "min_drill_violation"):
                assert forbidden not in par_codes, f"Unexpected parallel race DRC issue {forbidden}: {drc_par['issues']}"
            assert drc_par["trackCount"] > 0, drc_par

            # 9. Verify constraint-driven PCB auto_place_pcb + Placement+Autoroute Race + 3D keepOpen preview
            mcp.call("cad_apply", {"ops": [
                {"op": "auto_place_pcb", "seed": 0, "seeds": 3},
                {"op": "start_autoroute_race", "baseSeed": 0, "cols": 2, "rows": 1, "optimizePlacement": True, "paused": True, "hideSidebar": True},
                {"op": "step_autoroute_race", "finish": True},
            ]})
            st_pr, _ = mcp.call("cad_status", {})
            pr = st_pr.get("autorouteRace", {})
            assert pr.get("active") is True and pr.get("done") is True and pr.get("optimizePlacement") is True, pr
            for ps in pr.get("seeds", []):
                assert ps.get("placeViolations", -1) == 0, ps
            mcp.call("cad_apply", {"ops": [
                {"op": "apply_autoroute_race", "index": 0, "keepOpen": True},
                {"op": "open_pcb", "view": "3d", "preset": "iso"},
            ]})
            st_keep, _ = mcp.call("cad_status", {})
            assert st_keep.get("autorouteRace", {}).get("active") is True, st_keep
            mcp.call("cad_apply", {"ops": [
                {"op": "apply_autoroute_race", "keepOpen": False},
            ]})
            drc_pr, pr_codes = drc_codes(mcp)
            for forbidden in ("copper_clearance", "minimum_track_width", "copper_edge_clearance", "min_drill_violation", "courtyard_overlap", "keepout_violation"):
                assert forbidden not in pr_codes, f"Unexpected Place+Route DRC issue {forbidden}: {drc_pr['issues']}"
            print("ALL ADVANCED PCB TESTS PASSED")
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
