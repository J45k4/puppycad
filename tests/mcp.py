"""Headless Xvfb end-to-end test for PuppyCAD's native MCP server, Python MCP bridge, and --live CLI."""
import base64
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


ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD = ROOT / "workdir/flexscript/puppycad"
MCP_PY = ROOT / "mcp/puppycad_mcp.py"
SCREENSHOT_OUT = ROOT / "workdir/mcp-test-assembly.png"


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
    """Wait until Xvfb accepts X11 connections via abstract or Unix socket."""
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
        raise SystemExit("Headless MCP test requires Xvfb.")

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
        doc_path = tmp_dir / "mcp-suite.pcad"

        app = None
        native_mcp = None
        py_mcp = None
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

            native_mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock_path], env)
            py_mcp = McpClient([sys.executable, str(MCP_PY)], env)

            expected_tools = {
                "cad_status",
                "cad_inspect",
                "cad_query",
                "cad_measure",
                "cad_apply",
                "cad_set_doc",
                "cad_screenshot",
                "cad_export",
            }
            for label, client in (("native", native_mcp), ("python", py_mcp)):
                init = client.request("initialize", {"protocolVersion": "2024-11-05"})
                assert init["result"]["serverInfo"]["name"] == "puppycad-mcp", (label, init)
                tools_resp = client.request("tools/list")
                names = {t["name"] for t in tools_resp["result"]["tools"]}
                assert names == expected_tools and len(tools_resp["result"]["tools"]) == 8, (label, names)

            # 1. Initial status
            st, _ = native_mcp.call("cad_status")
            assert st["ok"] and "camera" in st and st["itemCount"] >= 1, st

            # 2. Build machined bracket Part cleanly: base rectangle + construction point -> extrude -> top face hole + slot boss -> chamfer
            ap1, _ = native_mcp.call("cad_apply", {
                "fit": True,
                "ops": [
                    {"op": "rename", "target": st["activeItem"]["id"], "name": "BracketBase"},
                    {"op": "set_appearance", "target": "BracketBase", "material": "aluminum"},
                    {"op": "set_plane_visibility", "plane": "Front", "visible": True},
                    {"op": "add_sketch", "plane": "Top", "name": "BaseSketch"},
                    {"op": "add_rectangle", "sketch": "BaseSketch", "cx": 0, "cy": 0, "width": 80, "height": 50},
                    {"op": "add_point", "sketch": "BaseSketch", "x": 0, "y": 0, "construction": True},
                    {"op": "extrude", "sketch": "BaseSketch", "profile": 1, "depth": 12, "endCondition": "blind", "name": "BasePlate"},
                ],
            })
            assert ap1["ok"] and ap1["applied"] == 7 and ap1.get("lastCreatedId"), ap1

            q1, _ = py_mcp.call("cad_query", {"include_edges": True, "include_faces": True})
            assert len(q1.get("edges", [])) >= 4 and len(q1.get("faces", [])) >= 4, q1
            top_face = max(q1["faces"], key=lambda f: f.get("origin", [0, 0, -1e9])[2] if f.get("normal", [0, 0, 0])[2] > 0.9 else -1e9)

            ap2, _ = native_mcp.call("cad_apply", {
                "ops": [
                    {"op": "add_sketch", "face": {"sourceId": top_face["sourceId"], "faceId": top_face["faceId"]}, "name": "HoleSketch"},
                    {"op": "add_circle", "sketch": "HoleSketch", "cx": 24, "cy": 0, "radius": 6, "segments": 24},
                    {"op": "extrude", "sketch": "HoleSketch", "profile": 1, "depth": 12, "operation": "cut", "endCondition": "through-all", "name": "MountHole"},
                    {"op": "add_sketch", "face": {"sourceId": top_face["sourceId"], "faceId": top_face["faceId"]}, "name": "BossSketch"},
                    {"op": "add_slot", "sketch": "BossSketch", "x0": -20, "y0": 0, "x1": -4, "y1": 0, "width": 14},
                    {"op": "extrude", "sketch": "BossSketch", "profile": 1, "depth": 10, "operation": "join", "name": "SlotBoss"},
                ],
            })
            assert ap2["ok"] and ap2["applied"] == 6, ap2

            q2, _ = py_mcp.call("cad_query", {"include_edges": True})
            long_edges = [e["index"] for e in q2["edges"] if e.get("lengthMm", 0) >= 20]
            assert len(long_edges) >= 2, q2["edges"]
            ap_chamfer, _ = native_mcp.call("cad_apply", {
                "ops": [{"op": "chamfer", "size": 1.5, "edgeIndices": long_edges[:2], "name": "TopChamfer"}],
            })
            assert ap_chamfer["ok"] and ap_chamfer["applied"] == 1, ap_chamfer

            # 3. Exercise remaining sketch primitives, revolve, loft, toggle_construction, suppress, rollback, delete_feature, delete_item
            ap3, _ = py_mcp.call("cad_apply", {
                "ops": [
                    {"op": "create_part", "name": "SketchLab", "color": "#4f86c6", "material": "brass"},
                    {"op": "add_sketch", "plane": "Front", "name": "LabSk1"},
                    {"op": "add_polygon", "sketch": "LabSk1", "points": [[10, 0], [22, 0], [22, 16], [10, 16]]},
                    {"op": "add_ellipse", "sketch": "LabSk1", "cx": 45, "cy": 8, "width": 12, "height": 8},
                    {"op": "add_regular_polygon", "sketch": "LabSk1", "cx": 70, "cy": 8, "radius": 7, "sides": 6},
                    {"op": "add_arc", "sketch": "LabSk1", "p0": [0, 25], "through": [10, 32], "p1": [20, 25]},
                    {"op": "add_spline", "sketch": "LabSk1", "points": [[0, -15], [10, -20], [20, -15]]},
                    {"op": "revolve", "sketch": "LabSk1", "profile": 1, "axis": [[0, 0], [0, 20]], "angle": 180, "name": "HalfRing"},
                    {"op": "suppress_feature", "feature": "HalfRing", "suppressed": True},
                    {"op": "suppress_feature", "feature": "HalfRing", "suppressed": False},
                    {"op": "rollback", "count": 1},
                    {"op": "rollback"},
                ],
            })
            assert ap3["ok"] and ap3["applied"] == 12, ap3

            # ArmPin + LoftTemp (keeping GuideBlock alive while lofting between LoftSk1 and face-attached LoftSk2)
            ap_loft, _ = native_mcp.call("cad_apply", {
                "ops": [
                    {"op": "create_part", "name": "ArmPin", "material": "steel"},
                    {"op": "add_sketch", "plane": "Top", "name": "PinSk"},
                    {"op": "add_circle", "sketch": "PinSk", "cx": 0, "cy": 0, "radius": 6, "segments": 24},
                    {"op": "extrude", "sketch": "PinSk", "profile": 1, "depth": 35, "name": "PinBody"},
                    {"op": "create_part", "name": "LoftTemp"},
                    {"op": "add_sketch", "plane": "Top", "name": "LoftSk1"},
                    {"op": "add_rectangle", "sketch": "LoftSk1", "cx": 0, "cy": 0, "width": 20, "height": 20},
                    {"op": "extrude", "sketch": "LoftSk1", "profile": 1, "depth": 15, "name": "GuideBlock"},
                ],
            })
            assert ap_loft["ok"], ap_loft
            q_loft, _ = native_mcp.call("cad_query", {"include_faces": True})
            guide_top = max(q_loft["faces"], key=lambda f: f.get("origin", [0, 0, -1e9])[2] if f.get("normal", [0, 0, 0])[2] > 0.9 else -1e9)
            ap_line, _ = native_mcp.call("cad_apply", {
                "ops": [
                    {"op": "add_sketch", "face": {"sourceId": guide_top["sourceId"], "faceId": guide_top["faceId"]}, "name": "LoftSk2"},
                    {"op": "add_circle", "sketch": "LoftSk2", "cx": 0, "cy": 0, "radius": 6},
                    {"op": "add_line", "sketch": "LoftSk2", "x0": -10, "y0": -10, "x1": 10, "y1": -10},
                ],
            })
            line_id = ap_line["lastCreatedId"]
            assert ap_line["ok"] and line_id, ap_line
            ap_loft2, _ = native_mcp.call("cad_apply", {
                "ops": [
                    {"op": "toggle_construction", "sketch": "LoftSk2", "ids": [line_id]},
                    {"op": "loft", "firstSketch": "LoftSk1", "secondSketch": "LoftSk2", "operation": "newBody", "name": "LoftCollar"},
                    {"op": "delete_feature", "feature": "LoftCollar"},
                    {"op": "delete_item", "target": "SketchLab"},
                    {"op": "delete_item", "target": "LoftTemp"},
                ],
            })
            assert ap_loft2["ok"] and ap_loft2["applied"] == 5, ap_loft2

            # 4. Build an assembly, mate, drive_mate, solve_assembly, scale/color, measure gap & overlap
            ap_asm, _ = native_mcp.call("cad_apply", {
                "fit": True,
                "ops": [
                    {"op": "create_assembly", "name": "MainAssembly"},
                    {"op": "insert_occurrence", "part": "BracketBase", "name": "BaseOcc", "translation": [0, 0, 0]},
                    {"op": "ground_occurrence", "instance": "BaseOcc"},
                    {"op": "insert_occurrence", "part": "ArmPin", "name": "PinOcc", "translation": [24, 0, 12], "scale": [1, 1, 1], "color": "#d96b27"},
                    {"op": "add_mate", "type": "revolute", "name": "PinHinge", "a": {"instance": "BaseOcc", "position": [24, 0, 12]}, "b": {"instance": "PinOcc", "position": [0, 0, 0]}},
                    {"op": "drive_mate", "mate": "PinHinge", "angle": 35},
                    {"op": "solve_assembly"},
                    {"op": "insert_occurrence", "part": "ArmPin", "name": "SpareOcc", "translation": [120, 0, 0], "material": "copper"},
                    {"op": "set_collision", "instance": "SpareOcc", "enabled": True},
                ],
            })
            assert ap_asm["ok"] and ap_asm["applied"] == 9, ap_asm

            # Verify camera set + status reporting
            native_mcp.call("cad_apply", {"ops": [{"op": "set_camera", "yaw": 35, "pitch": 25, "zoom": 100, "pan": [0, 0, 0], "orthographic": False}]})
            st_cam, _ = native_mcp.call("cad_status")
            assert st_cam["ok"] and st_cam["camera"]["zoom"] == 100 and st_cam["camera"]["orthographic"] is False, st_cam

            # Inspect summary tree
            insp_sum, _ = py_mcp.call("cad_inspect", {"summary": True})
            assert insp_sum["ok"] and len(insp_sum["summary"]["items"]) == 3, insp_sum

            # Measure separated pair vs full scan
            m_sep, _ = native_mcp.call("cad_measure", {"a": "BaseOcc", "b": "SpareOcc"})
            assert m_sep["ok"] and not m_sep["overlapping"] and m_sep["minGapMm"] > 10, m_sep

            m_all, _ = py_mcp.call("cad_measure")
            assert m_all["ok"] and m_all["objectCount"] >= 3, m_all

            # CLI --live measure & --live camera smoke test
            cli_m = json.loads(subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "measure", "BaseOcc", "SpareOcc"], env=env, text=True, capture_output=True, check=True).stdout)
            assert cli_m["ok"] and cli_m["minGapMm"] > 10, cli_m
            cli_cam = json.loads(subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "camera", '{"yaw":38,"pitch":28,"zoom":110}'], env=env, text=True, capture_output=True, check=True).stdout)
            assert cli_cam["ok"], cli_cam

            # Motion & Animation API: mate limits, keyframe clips, collision sweep, live Motion dock, & .pcad persistence
            ap_anim, _ = native_mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "set_mate_limits", "mate": "PinHinge", "min": -45, "max": 90},
                    {"op": "create_animation", "name": "HingeSweep", "durationMs": 1000, "fps": 10, "loop": True},
                    {"op": "set_keyframe", "animation": "HingeSweep", "mate": "PinHinge", "t": 0, "angle": 0, "easing": "smooth"},
                    {"op": "set_keyframe", "animation": "HingeSweep", "mate": "PinHinge", "t": 500, "angle": 60, "easing": "smooth"},
                    {"op": "set_keyframe", "animation": "HingeSweep", "mate": "PinHinge", "t": 1000, "angle": 0, "easing": "smooth"},
                    {"op": "open_motion", "open": True, "animation": "HingeSweep", "t": 500, "limits": True, "collision": True},
                ],
            })
            assert ap_anim["ok"] and ap_anim["applied"] == 6, ap_anim

            insp_anim, _ = py_mcp.call("cad_inspect", {"summary": True})
            asm_sum = next(it for it in insp_anim["summary"]["items"] if it["name"] == "MainAssembly")
            assert len(asm_sum.get("animations", [])) == 1 and asm_sum["animations"][0]["name"] == "HingeSweep", asm_sum

            sweep_res, _ = py_mcp.call("cad_measure", {"animation": "HingeSweep", "samples": 8})
            assert sweep_res["ok"] and sweep_res["samples"] == 8 and len(sweep_res["timeline"]) == 8, sweep_res

            # 5. Screenshot with custom camera + fit + save project (Motion dock visible)
            native_mcp.call("cad_apply", {"ops": [], "fit": True, "save": True})
            sc, sc_res = py_mcp.call("cad_screenshot", {
                "out": str(SCREENSHOT_OUT),
                "yaw": 35,
                "pitch": 25,
                "fit": True,
                "orthographic": False,
            })
            assert sc["ok"] and SCREENSHOT_OUT.exists() and SCREENSHOT_OUT.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n", sc
            assert sc_res["content"][1]["type"] == "image" and len(base64.b64decode(sc_res["content"][1]["data"])) > 1000

            # 6. Export assembly to STEP + inspect container + unpack/pack round-trip (preserving animations & limits)
            step_out = tmp_dir / "main-assembly.step"
            exp_step, _ = native_mcp.call("cad_export", {"output": str(step_out), "mode": "export", "assembly": "MainAssembly"})
            assert exp_step["ok"] and step_out.exists() and "ISO-10303-21" in step_out.read_text(), exp_step

            insp_out, _ = py_mcp.call("cad_export", {"mode": "inspect"})
            assert insp_out["ok"] and "[META v1]" in insp_out["summary"], insp_out

            unpacked_out = tmp_dir / "unpacked.json"
            repacked_out = tmp_dir / "repacked.pcad"
            native_mcp.call("cad_export", {"output": str(unpacked_out), "mode": "unpack"})
            unpacked_doc = json.loads(unpacked_out.read_text())
            assert len(unpacked_doc["items"]) == 3
            unpacked_asm = next(it["data"] for it in unpacked_doc["items"] if it["name"] == "MainAssembly")
            pin_mate = next(m for m in unpacked_asm["mates"] if m.get("name") == "PinHinge")
            assert unpacked_asm["animations"][0]["name"] == "HingeSweep" and pin_mate["limits"] == [-45, 90], unpacked_asm
            py_mcp.call("cad_export", {"input": str(unpacked_out), "output": str(repacked_out), "mode": "pack"})
            assert repacked_out.exists() and repacked_out.read_bytes()[:4] == b"PCAD"

            # Delete animation + Undo / replace_occurrence_part / remove_mate / remove_occurrence test
            ap_cleanup_asm, _ = native_mcp.call("cad_apply", {
                "ops": [
                    {"op": "open_motion", "open": False},
                    {"op": "delete_animation", "animation": "HingeSweep"},
                    {"op": "remove_mate", "mate": "PinHinge"},
                    {"op": "replace_occurrence_part", "instance": "SpareOcc", "part": "BracketBase"},
                    {"op": "remove_occurrence", "instance": "SpareOcc"},
                ],
            })
            assert ap_cleanup_asm["ok"], ap_cleanup_asm
            ap_undo, _ = native_mcp.call("cad_apply", {"ops": [{"op": "undo"}]})
            assert ap_undo["ok"], ap_undo

            # 7. Native Netlist authoring, ERC verification, .net / .net.json export, & live Netlist dock
            ap_net, _ = native_mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "add_net_class", "name": "Power", "minimum_width": 0.5, "clearance": 0.25},
                    {
                        "op": "add_component",
                        "reference": "U1",
                        "value": "ATmega328P",
                        "footprint": "TQFP-32",
                        "part": "BracketBase",
                        "pins": [
                            {"number": "1", "name": "VCC", "role": "power_in"},
                            {"number": "2", "name": "GND", "role": "power_in"},
                            {"number": "3", "name": "PB0", "role": "output"},
                            {"number": "4", "name": "PD7", "role": "input"},
                        ],
                    },
                    {
                        "op": "add_component",
                        "reference": "J1",
                        "value": "PWR_5V",
                        "footprint": "Header_1x02",
                        "pins": [
                            {"number": "1", "name": "5V", "role": "power_out"},
                            {"number": "2", "name": "GND", "role": "power_out"},
                        ],
                    },
                    {
                        "op": "add_component",
                        "reference": "R1",
                        "value": "330R",
                        "footprint": "0603",
                        "pins": [
                            {"number": "1", "role": "passive"},
                            {"number": "2", "role": "passive"},
                        ],
                    },
                    {"op": "add_net", "name": "VCC", "class": "Power", "endpoints": ["U1.1", "J1.1"]},
                    {"op": "add_net", "name": "GND", "class": "Power", "endpoints": ["U1.2", "J1.2", "R1.2"]},
                    {"op": "add_net", "name": "LED_DRV", "endpoints": ["U1.3", "R1.1"]},
                    {"op": "set_pin_no_connect", "component": "U1", "pin": "4", "no_connect": True},
                    {"op": "open_netlist", "open": True, "tab": "components", "select": "U1"},
                ],
            })
            assert ap_net["ok"] and ap_net["applied"] == 9, ap_net

            insp_elec, _ = py_mcp.call("cad_inspect", {"summary": True})
            esum = insp_elec["summary"].get("electrical", {})
            assert esum.get("componentCount") == 3 and esum.get("netCount") == 3 and esum.get("netClassCount") == 1, esum

            q_net, _ = py_mcp.call("cad_query", {"include_netlist": True})
            assert q_net["erc"]["status"] == "passed" and q_net["erc"]["errorCount"] == 0 and q_net["erc"]["warningCount"] == 0, q_net["erc"]

            # Screenshot with the docked Netlist panel visible (Components tab)
            net_shot = ROOT / "workdir/netlist-panel-test.png"
            py_mcp.call("cad_screenshot", {"out": str(net_shot), "fit": True})
            assert net_shot.exists() and net_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            # Verify ERC warning + error detection, then undo back to clean state
            py_mcp.call("cad_apply", {
                "ops": [
                    {"op": "disconnect_pin", "component": "R1", "pin": "1"},
                    {"op": "add_component", "reference": "U2", "value": "DRV", "pins": [{"number": "1", "role": "output"}]},
                    {"op": "connect_pin", "net": "LED_DRV", "component": "U2", "pin": "1"},
                    {"op": "open_netlist", "open": True, "tab": "erc"},
                ],
            })
            q_bad, _ = native_mcp.call("cad_query", {"include_netlist": True})
            codes = {iss["code"] for iss in q_bad["erc"]["issues"]}
            assert q_bad["erc"]["status"] == "errors" and "driver_conflict" in codes and "unconnected_pin" in codes, q_bad["erc"]
            py_mcp.call("cad_apply", {"ops": [{"op": "undo"}]})
            q_restored, _ = native_mcp.call("cad_query", {"include_netlist": True})
            assert q_restored["erc"]["status"] == "passed", q_restored["erc"]

            # Export .net and .net.json via cad_export
            kicad_out = tmp_dir / "mcp-board.net"
            netjson_out = tmp_dir / "mcp-board.net.json"
            exp_net, _ = py_mcp.call("cad_export", {"output": str(kicad_out), "mode": "export"})
            exp_nj, _ = native_mcp.call("cad_export", {"output": str(netjson_out), "mode": "export"})
            assert exp_net["ok"] and '(comp (ref "U1")' in kicad_out.read_text()
            assert exp_nj["ok"] and json.loads(netjson_out.read_text())["erc"]["status"] == "passed"
            native_mcp.call("cad_apply", {"ops": [{"op": "open_netlist", "open": False}]})

            print("Full MCP & live bridge regression passed", flush=True)
        finally:
            for client in (native_mcp, py_mcp):
                if client:
                    try:
                        client.close()
                    except Exception:
                        pass
            if app and app.poll() is None:
                app.terminate()
                try:
                    app.wait(3)
                except subprocess.TimeoutExpired:
                    app.kill()
                    app.wait()
            server.terminate()
            server.wait()


if __name__ == "__main__":
    run()
