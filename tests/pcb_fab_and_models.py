"""Headless Xvfb end-to-end test for 4-layer UI toggles, per-footprint 3D models, and native Gerber/Excellon/CPL fab export."""
import ctypes as C
import json
import os
import secrets
import shutil
import struct
import subprocess
import tempfile
import time
from pathlib import Path


ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD = ROOT / "workdir/flexscript/puppycad"
CM5_PCAD = ROOT / "workdir/puppybot-designs/cm5-stack/puppybot-cm5.pcad"
SHOT_LAYERS_2D = ROOT / "workdir/pcb-layers-2d.png"
SHOT_LAYERS_3D = ROOT / "workdir/pcb-layers-3d.png"
SHOT_IN1 = ROOT / "workdir/pcb-solo-in1.png"
SHOT_IN2 = ROOT / "workdir/pcb-solo-in2.png"
SHOT_CUSTOM_3D = ROOT / "workdir/pcb-3d-custom-models.png"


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

    def call(self, name: str, arguments: dict | None = None) -> dict:
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        if "error" in resp:
            raise RuntimeError(f"{name} failed: {resp['error']}")
        result = resp["result"]
        assert not result.get("isError"), f"{name} failed: {result}"
        return json.loads(result["content"][0]["text"])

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
            err = server.stderr.read().decode("utf-8", "ignore") if server.stderr else ""
            raise RuntimeError(f"Xvfb exited early: {err}")
        time.sleep(0.05)
    raise RuntimeError("Xvfb timeout")


def make_box_tris(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float):
    v = [
        (x0, y0, z0), (x1, y0, z0), (x1, y1, z0), (x0, y1, z0),
        (x0, y0, z1), (x1, y0, z1), (x1, y1, z1), (x0, y1, z1),
    ]
    faces = [
        (0, 2, 1), (0, 3, 2),
        (4, 5, 6), (4, 6, 7),
        (0, 1, 5), (0, 5, 4),
        (1, 2, 6), (1, 6, 5),
        (2, 3, 7), (2, 7, 6),
        (3, 0, 4), (3, 4, 7),
    ]
    return [(v[a], v[b], v[c]) for a, b, c in faces]


def write_binary_stl(path: Path, tris: list):
    hdr = b"PuppyCAD Test Binary STL".ljust(80, b"\0")
    buf = bytearray(hdr)
    buf += struct.pack("<I", len(tris))
    for p0, p1, p2 in tris:
        buf += struct.pack("<3f", 0.0, 0.0, 1.0)
        for p in (p0, p1, p2):
            buf += struct.pack("<3f", *p)
        buf += struct.pack("<H", 0)
    path.write_bytes(bytes(buf))


def write_ascii_stl(path: Path, tris: list):
    lines = ["solid test_pkg"]
    for p0, p1, p2 in tris:
        lines.append("  facet normal 0 0 1")
        lines.append("    outer loop")
        for p in (p0, p1, p2):
            lines.append(f"      vertex {p[0]:.4f} {p[1]:.4f} {p[2]:.4f}")
        lines.append("    endloop")
        lines.append("  endfacet")
    lines.append("endsolid test_pkg")
    path.write_text("\n".join(lines) + "\n")


def main() -> None:
    xvfb_bin = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    for var in ("DISPLAY", "WAYLAND_DISPLAY", "WAYLAND_SOCKET", "XAUTHORITY"):
        os.environ.pop(var, None)
    os.environ.update(SDL_VIDEODRIVER="x11", SDL_AUDIODRIVER="dummy", LIBGL_ALWAYS_SOFTWARE="1", GALLIUM_DRIVER="llvmpipe", LP_NUM_THREADS="2")

    tmp = Path(tempfile.mkdtemp(prefix="puppycad-pcb-fab-"))
    auth = tmp / "auth"
    auth.touch()
    number = next(n for n in range(95, 400) if not Path(f"/tmp/.X{n}-lock").exists() and not Path(f"/tmp/.X11-unix/X{n}").exists())
    display = f":{number}"
    subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
    xvfb = subprocess.Popen([xvfb_bin, display, "-screen", "0", "990x720x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
                            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True)
    gui = None
    mcp = None
    try:
        wait_for_x11(xvfb, display, auth)
        sock = str(tmp / "live.sock")
        reg = str(tmp / "live-active.json")
        pcad = tmp / "fab-test.pcad"
        bin_stl = tmp / "stepped_conn.stl"
        asc_stl = tmp / "tall_cap.stl"
        step_pkg = tmp / "pkg.step"
        fab_dir = tmp / "fab-out"
        kicad_out = tmp / "board.kicad_pcb"

        # 1. Generate a stepped connector binary STL and an ASCII STL cap
        tris_bin = make_box_tris(-6.0, -3.0, 0.0, 6.0, 3.0, 2.5) + make_box_tris(-4.0, -1.5, 2.5, 4.0, 1.5, 5.5)
        write_binary_stl(bin_stl, tris_bin)
        tris_asc = make_box_tris(-2.5, -2.5, 0.0, 2.5, 2.5, 4.5)
        write_ascii_stl(asc_stl, tris_asc)

        # 2. Export a simple STEP solid from PuppyCAD to test stepPath footprint model
        step_src = tmp / "src_part.pcad"
        env = os.environ.copy()
        env.update(PUPPYCAD_LIVE_SOCK=sock, PUPPYCAD_LIVE_REGISTRY=reg, PUPPYCAD_BIN=str(PUPPYCAD))
        gui = subprocess.Popen([str(PUPPYCAD), str(pcad)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        for _ in range(100):
            if Path(sock).exists():
                probe = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock, "status"], env=env, text=True, capture_output=True)
                if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                    break
            time.sleep(0.05)
        assert Path(sock).exists(), "GUI live socket did not appear"

        mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock], env=env)
        mcp.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "test", "version": "1.0"}})

        # Create a 3D part in the project for both STEP export and partId footprint model
        res_part = mcp.call("cad_apply", {"ops": [
            {"op": "create_part", "name": "ShieldCan"},
        ]})
        part_id = res_part["lastCreatedId"]
        mcp.call("cad_apply", {"ops": [
            {"op": "add_sketch", "plane": "XY"},
            {"op": "add_rectangle", "cx": 0.0, "cy": 0.0, "width": 10.0, "height": 8.0},
            {"op": "extrude", "depth": 3.0},
        ], "save": True})
        # Export that part as STEP for stepPath test using --export on saved pcad
        subprocess.run([str(PUPPYCAD), "--live", "--socket", sock, "save"], env=env, check=True)
        assert pcad.exists(), f"Expected saved pcad at {pcad}"
        shutil.copy2(pcad, step_src)
        subprocess.run([str(PUPPYCAD), "--export", str(step_src), str(step_pkg)], check=True)
        assert step_pkg.exists() and step_pkg.stat().st_size > 200

        # Build a 4-layer PCB with components, pads, zones, tracks on all 4 layers, vias, holes, silk text
        mcp.call("cad_apply", {"ops": [
            {"op": "add_component", "reference": "J1", "value": "CONN_10P", "footprint": "PinHeader_1x04"},
            {"op": "add_component", "reference": "C1", "value": "100uF", "footprint": "1206"},
            {"op": "add_component", "reference": "U1", "value": "MCU_QFP", "footprint": "SOIC-8"},
            {"op": "add_component", "reference": "U2", "value": "RF_MOD", "footprint": "SOIC-8"},
            {"op": "add_net", "name": "VCC"},
            {"op": "add_net", "name": "GND"},
            {"op": "add_net", "name": "SIG_IN1"},
            {"op": "add_net", "name": "SIG_IN2"},
            {"op": "connect_pin", "component": "J1", "pin": "1", "net": "VCC"},
            {"op": "connect_pin", "component": "J1", "pin": "2", "net": "GND"},
            {"op": "connect_pin", "component": "C1", "pin": "1", "net": "VCC"},
            {"op": "connect_pin", "component": "C1", "pin": "2", "net": "GND"},
            {"op": "connect_pin", "component": "U1", "pin": "1", "net": "SIG_IN1"},
            {"op": "connect_pin", "component": "U2", "pin": "1", "net": "SIG_IN2"},
            {"op": "generate_pcb", "width": 70.0, "height": 50.0, "autoRoute": False},
            {"op": "set_board_stackup", "copperLayerCount": 4},
            {"op": "place_footprint", "component": "J1", "at": [15.0, 25.0], "rotation": 0, "side": "front"},
            {"op": "place_footprint", "component": "C1", "at": [30.0, 25.0], "rotation": 45, "side": "front"},
            {"op": "place_footprint", "component": "U1", "at": [45.0, 25.0], "rotation": 0, "side": "front"},
            {"op": "place_footprint", "component": "U2", "at": [55.0, 25.0], "rotation": 0, "side": "back"},
            {"op": "add_mounting_hole", "at": [4.0, 4.0], "diameter": 3.2},
            {"op": "add_mounting_hole", "at": [66.0, 46.0], "diameter": 3.2},
            {"op": "add_copper_zone", "net": "GND", "layer": "In1.Cu"},
            {"op": "add_copper_zone", "net": "VCC", "layer": "In2.Cu"},
            {"op": "add_track", "net": "VCC", "layer": "F.Cu", "start": [15.0, 25.0], "end": [30.0, 25.0], "width": 0.5},
            {"op": "add_track", "net": "SIG_IN1", "layer": "In1.Cu", "start": [20.0, 12.0], "end": [50.0, 12.0], "width": 0.35},
            {"op": "add_track", "net": "SIG_IN2", "layer": "In2.Cu", "start": [20.0, 38.0], "end": [50.0, 38.0], "width": 0.35},
            {"op": "add_track", "net": "GND", "layer": "B.Cu", "start": [15.0, 20.0], "end": [55.0, 20.0], "width": 0.4},
            {"op": "add_via", "net": "SIG_IN1", "at": [20.0, 12.0], "diameter": 0.8, "drill": 0.4},
            {"op": "add_via", "net": "SIG_IN2", "at": [50.0, 38.0], "diameter": 0.8, "drill": 0.4},
            {"op": "add_pcb_text", "text": "PUPPY-FAB-TEST", "at": [35.0, 44.0], "layer": "F.SilkS", "size": 1.6, "thickness": 0.2},
        ]})

        # Test 1: 4-layer UI toggles & Layers popover in 2D and 3D
        mcp.call("cad_apply", {"ops": [
            {"op": "open_pcb", "open": True, "view": "2d", "layer": "In1.Cu", "visibleLayers": "all", "showLayers": True, "fit": True},
        ]})
        mcp.call("cad_screenshot", {"out": str(SHOT_LAYERS_2D)})
        assert SHOT_LAYERS_2D.exists() and SHOT_LAYERS_2D.stat().st_size > 10000

        mcp.call("cad_apply", {"ops": [
            {"op": "open_pcb", "open": True, "view": "2d", "layer": "In1.Cu", "visibleLayers": "In1.Cu", "showLayers": False},
        ]})
        mcp.call("cad_screenshot", {"out": str(SHOT_IN1)})
        mcp.call("cad_apply", {"ops": [
            {"op": "open_pcb", "open": True, "view": "2d", "layer": "In2.Cu", "visibleLayers": "In2.Cu", "showLayers": False},
        ]})
        mcp.call("cad_screenshot", {"out": str(SHOT_IN2)})
        assert SHOT_IN1.read_bytes() != SHOT_IN2.read_bytes(), "Solo In1.Cu and In2.Cu screenshots must differ"

        # Test 2: Per-footprint 3D models (binary STL, ASCII STL, STEP, project partId, multi-part)
        multi_parts = [
            {
                "color": "#2b3038",
                "material": "plastic",
                "vertices": [[-2.0, -2.0, 0.0], [2.0, -2.0, 0.0], [2.0, 2.0, 0.0], [-2.0, 2.0, 0.0], [-2.0, -2.0, 1.5], [2.0, -2.0, 1.5], [2.0, 2.0, 1.5], [-2.0, 2.0, 1.5]],
                "triangles": [0, 2, 1, 0, 3, 2, 4, 5, 6, 4, 6, 7, 0, 1, 5, 0, 5, 4, 1, 2, 6, 1, 6, 5, 2, 3, 7, 2, 7, 6, 3, 0, 4, 3, 4, 7],
            },
            {
                "color": "#e2b856",
                "material": "gold",
                "vertices": [[-0.5, -0.5, 1.5], [0.5, -0.5, 1.5], [0.5, 0.5, 1.5], [-0.5, 0.5, 1.5], [-0.5, -0.5, 3.0], [0.5, -0.5, 3.0], [0.5, 0.5, 3.0], [-0.5, 0.5, 3.0]],
                "triangles": [0, 2, 1, 0, 3, 2, 4, 5, 6, 4, 6, 7, 0, 1, 5, 0, 5, 4, 1, 2, 6, 1, 6, 5, 2, 3, 7, 2, 7, 6, 3, 0, 4, 3, 4, 7],
            },
        ]
        mcp.call("cad_apply", {"ops": [
            {"op": "set_footprint_model", "component": "J1", "stlPath": str(bin_stl), "color": "#2b3038", "material": "plastic", "offsetMm": [0.0, 0.0, 0.1]},
            {"op": "set_footprint_model", "component": "C1", "stlPath": str(asc_stl), "color": "#c9964c", "material": "copper"},
            {"op": "set_footprint_model", "component": "U1", "stepPath": str(step_pkg), "color": "#9ca6b0", "material": "aluminum", "rotationDeg": [0.0, 0.0, 15.0]},
            {"op": "set_footprint_model", "component": "U2", "partId": part_id, "color": "#556878", "material": "steel"},
            {"op": "set_footprint_model", "component": "U2", "parts": multi_parts, "path": "test-multi.step"},
            {"op": "open_pcb", "open": True, "view": "3d", "preset": "iso", "visibleLayers": "all", "showLayers": True},
        ]})
        mcp.call("cad_screenshot", {"out": str(SHOT_LAYERS_3D)})
        assert SHOT_LAYERS_3D.exists() and SHOT_LAYERS_3D.stat().st_size > 10000

        mcp.call("cad_apply", {"ops": [
            {"op": "open_pcb", "open": True, "view": "3d", "preset": "iso", "visibleLayers": "all", "showLayers": False},
        ]})
        mcp.call("cad_screenshot", {"out": str(SHOT_CUSTOM_3D)})
        assert SHOT_CUSTOM_3D.exists() and SHOT_CUSTOM_3D.stat().st_size > 10000

        # Test 3: Native Gerber + Excellon + CPL + BOM export via cad_apply
        fab_res = mcp.call("cad_apply", {"ops": [
            {"op": "export_pcb_fab", "dir": str(fab_dir), "prefix": "unit"},
        ], "save": True})
        man_path = Path(fab_res["lastCreatedId"])
        assert man_path.exists(), f"Missing manifest: {man_path}"
        manifest = json.loads(man_path.read_text())
        assert manifest["copperLayerCount"] == 4, manifest
        assert manifest["viaCount"] == 2, manifest
        assert manifest["npthCount"] >= 2, manifest
        assert manifest["pthCount"] == 6, manifest  # 2 vias + 4 THT pads on J1 (PinHeader_1x04)

        expected_files = [
            "unit-F_Cu.gtl", "unit-B_Cu.gbl", "unit-In1_Cu.g1", "unit-In2_Cu.g2",
            "unit-F_Mask.gts", "unit-B_Mask.gbs", "unit-F_Paste.gtp", "unit-B_Paste.gbp",
            "unit-F_SilkS.gto", "unit-B_SilkS.gbo", "unit-Edge_Cuts.gm1",
            "unit-PTH.drl", "unit-NPTH.drl", "unit-cpl.csv", "unit-bom.csv",
        ]
        for fn in expected_files:
            fp = fab_dir / fn
            assert fp.exists() and fp.stat().st_size > 0, f"Missing or empty fab file: {fp}"

        # Validate Gerber syntax
        in1_gbr = (fab_dir / "unit-In1_Cu.g1").read_text()
        assert "%FSLAX46Y46*%" in in1_gbr and "%MOMM*%" in in1_gbr and "G36*" in in1_gbr and "G37*" in in1_gbr and "M02*" in in1_gbr
        assert "%ADD10" in in1_gbr

        # Validate Excellon syntax
        pth_drl = (fab_dir / "unit-PTH.drl").read_text()
        assert pth_drl.startswith("M48\nFMAT,2\nMETRIC,TZ\n")
        assert "T1C" in pth_drl and pth_drl.endswith("T0\nM30\n")
        npth_drl = (fab_dir / "unit-NPTH.drl").read_text()
        assert "T1C3.200" in npth_drl

        # Validate CPL CSV
        cpl_lines = (fab_dir / "unit-cpl.csv").read_text().strip().splitlines()
        assert cpl_lines[0] == "Designator,Val,Package,Mid X,Mid Y,Rotation,Layer"
        assert len(cpl_lines) == 5  # header + 4 placements
        assert any(line.startswith("C1,100uF,1206,30.0000,25.0000,") and line.endswith(",top") for line in cpl_lines), cpl_lines
        assert any(line.startswith("U2,RF_MOD,SOIC-8,55.0000,25.0000,0,bottom") for line in cpl_lines), cpl_lines

        # Validate .kicad_pcb model export
        subprocess.run([str(PUPPYCAD), "--export", str(pcad), str(kicad_out)], check=True)
        ktxt = kicad_out.read_text()
        assert str(bin_stl) in ktxt and "(model " in ktxt

        # Test 4: CLI --export-fab on the real PuppyBot CM5 project
        cm5_fab_dir = ROOT / "workdir/cm5-fab-out"
        if cm5_fab_dir.exists():
            shutil.rmtree(cm5_fab_dir)
        out = subprocess.check_output([str(PUPPYCAD), "--export-fab", str(CM5_PCAD), str(cm5_fab_dir)], text=True)
        cm5_man = json.loads(out.strip())
        assert cm5_man["status"] == "ok" and cm5_man["copperLayerCount"] == 4
        assert cm5_man["viaCount"] >= 400
        assert (cm5_fab_dir / "pcb-In1_Cu.g1").exists() and (cm5_fab_dir / "pcb-In2_Cu.g2").exists()
        assert (cm5_fab_dir / "pcb-PTH.drl").exists() and (cm5_fab_dir / "pcb-cpl.csv").exists()
        print("CM5 CLI --export-fab:", cm5_man["copperLayerCount"], "layers,", cm5_man["pthCount"], "PTH,", cm5_man["npthCount"], "NPTH,", cm5_man["placementCount"], "placements")
        # Test 5: Dense 4-layer board 3D PCB view & synced 3D part (regression for >8 MiB vertex buffer freeze)
        mcp.close()
        mcp = None
        gui.kill()
        gui.wait(timeout=5)
        gui = None
        sock2 = str(tmp / "live2.sock")
        env2 = env.copy()
        env2.update(PUPPYCAD_LIVE_SOCK=sock2)
        cm5_copy = tmp / "cm5-native-copy.pcad"
        shutil.copy2(CM5_PCAD, cm5_copy)
        gui = subprocess.Popen([str(PUPPYCAD), str(cm5_copy)], env=env2, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        for _ in range(120):
            if Path(sock2).exists():
                probe = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock2, "status"], env=env2, text=True, capture_output=True)
                if probe.returncode == 0 and json.loads(probe.stdout).get("ok"):
                    break
            time.sleep(0.05)
        assert Path(sock2).exists(), "CM5 GUI live socket did not appear"
        mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock2], env=env2)
        mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "open": True, "view": "3d", "preset": "iso"}]})
        cm5_3d_shot = ROOT / "workdir/cm5-native-pcb-3d-check.png"
        mcp.call("cad_screenshot", {"out": str(cm5_3d_shot)})
        assert cm5_3d_shot.exists() and cm5_3d_shot.stat().st_size > 10000
        mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "open": False}, {"op": "open_item", "target": "PuppyBot CM5 carrier"}]})
        cm5_part_shot = ROOT / "workdir/cm5-native-part-3d-check.png"
        mcp.call("cad_screenshot", {"out": str(cm5_part_shot)})
        assert cm5_part_shot.exists() and cm5_part_shot.stat().st_size > 10000
        print("ALL PCB FAB & 3D MODEL TESTS PASSED")
    finally:
        if mcp is not None:
            mcp.close()
        if gui is not None:
            gui.kill()
            gui.wait(timeout=5)
        xvfb.kill()
        xvfb.wait(timeout=5)
        shutil.rmtree(tmp, ignore_errors=True)


if __name__ == "__main__":
    main()
