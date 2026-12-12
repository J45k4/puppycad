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
                "cad_check_requirements",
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
                expected = expected_tools | ({"cad_record", "cad_catalog_list", "cad_catalog_open"} if label == "native" else set())
                assert names == expected and len(tools_resp["result"]["tools"]) == len(expected), (label, names)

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

            # Product requirements inspect unsaved geometry without changing the open assembly.
            spec = {"version": 1, "assembly": "MainAssembly", "rules": [
                {"id": "installed", "type": "present", "instances": ["BaseOcc", "PinOcc", "SpareOcc"]},
                {"id": "unmet", "type": "present", "instances": ["MissingPart"]},
            ]}
            before, _ = native_mcp.call("cad_inspect")
            for client in (native_mcp, py_mcp):
                all_usage, _ = client.call("cad_query", {"include_bom_usage": True})
                assert all_usage["bomUsage"]["assembliesChecked"] == 1
                assert all_usage["bomUsage"]["unusedInProject"] == []
                usage, _ = client.call("cad_query", {"include_bom_usage": True, "assembly": "MainAssembly"})
                assert not usage["bomUsage"]["unused"] and usage["bomUsage"]["lines"] > 0, usage
                report, _ = client.call("cad_check_requirements", {"requirements": spec})
                assert report["ok"] and not report["passed"] and report["passedCount"] == report["failedCount"] == 1, report
                assert report["results"][1]["code"] == "missing_instance", report
            check = subprocess.run([PUPPYCAD, "--live", "--socket", sock_path, "check-requirements", "-"],
                                   env=env, input=json.dumps(spec), capture_output=True, text=True)
            assert check.returncode == 1 and json.loads(check.stdout) == report, check
            after, _ = native_mcp.call("cad_inspect")
            assert before == after, "read-only product check changed live state"

            # Start a product session, then change the source file to prove the
            # targets are held independently. Recover a failing limit via cad_apply.
            spec = {"version": 1, "assembly": "MainAssembly", "rules": [
                {"id": "pin.turn", "type": "rotation", "target": "PinOcc", "axis": "Z",
                 "homeDeg": 35, "rangeDeg": [0, 60], "stationary": ["BaseOcc"]},
            ]}
            criteria = tmp_dir / "product.requirements.json"
            for cmd in ([str(PUPPYCAD), "--mcp", "--socket", sock_path], [sys.executable, str(MCP_PY)]):
                for bad in (None, "{}"):
                    if bad is None:
                        criteria.unlink(missing_ok=True)
                    else:
                        criteria.write_text(bad)
                    rejected = subprocess.run([*cmd, "--requirements", criteria], env=env, input=b"",
                                              capture_output=True, timeout=10)
                    assert rejected.returncode and rejected.stderr and b"Traceback" not in rejected.stderr, rejected
                criteria.write_text(json.dumps(spec))
                pinned = McpClient([*cmd, "--requirements", str(criteria)], env)
                try:
                    info = pinned.request("initialize")["result"]
                    assert "cad_check_requirements" in info["instructions"]
                    criteria.write_text("{}")
                    tool = next(t for t in pinned.request("tools/list")["result"]["tools"] if t["name"] == "cad_check_requirements")
                    assert not tool["inputSchema"].get("required"), tool
                    report, _ = pinned.call("cad_check_requirements")
                    assert report["spec"] == spec
                    for name in ("cad_check_requirements", "cad_apply", "cad_set_doc"):
                        attempt = pinned.request("tools/call", {"name": name, "arguments": {"requirements": {}}})
                        assert attempt["result"]["isError"] and "pinned" in attempt["result"]["content"][0]["text"]
                    for limit, passed in ((45, False), (90, True)):
                        edit, _ = pinned.call("cad_apply", {"ops": [
                            {"op": "set_mate_limits", "mate": "PinHinge", "min": -45, "max": limit}
                        ]})
                        outcome = edit["requirements"]
                        assert outcome["passed"] is passed, outcome
                        if not passed:
                            assert outcome["results"][0]["code"] == "travel_limit", outcome
                    report, _ = pinned.call("cad_check_requirements")
                    assert report["passed"] and report["spec"] == spec, report
                finally:
                    pinned.close()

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

            # Shared X11 / XTest display helpers for GUI drag & context-menu tests
            xlib_sch = C.CDLL("libX11.so.6")
            xtst_sch = C.CDLL("libXtst.so.6")
            xlib_sch.XOpenDisplay.restype = C.c_void_p
            xlib_sch.XOpenDisplay.argtypes = [C.c_char_p]
            xlib_sch.XFlush.argtypes = [C.c_void_p]
            xlib_sch.XCloseDisplay.argtypes = [C.c_void_p]
            xtst_sch.XTestFakeMotionEvent.argtypes = [C.c_void_p, C.c_int, C.c_int, C.c_int, C.c_ulong]
            xtst_sch.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
            xlib_sch.XDefaultRootWindow.restype = C.c_ulong
            xlib_sch.XDefaultRootWindow.argtypes = [C.c_void_p]
            xlib_sch.XQueryTree.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(C.c_ulong), C.POINTER(C.c_ulong), C.POINTER(C.POINTER(C.c_ulong)), C.POINTER(C.c_uint)]
            xlib_sch.XGetGeometry.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(C.c_ulong), C.POINTER(C.c_int), C.POINTER(C.c_int), C.POINTER(C.c_uint), C.POINTER(C.c_uint), C.POINTER(C.c_uint), C.POINTER(C.c_uint)]
            xlib_sch.XTranslateCoordinates.argtypes = [C.c_void_p, C.c_ulong, C.c_ulong, C.c_int, C.c_int, C.POINTER(C.c_int), C.POINTER(C.c_int), C.POINTER(C.c_ulong)]
            xlib_sch.XFree.argtypes = [C.c_void_p]

            def get_window_origin(dpy):
                root = xlib_sch.XDefaultRootWindow(dpy)
                r_ret, p_ret = C.c_ulong(), C.c_ulong()
                children = C.POINTER(C.c_ulong)()
                n_children = C.c_uint()
                if xlib_sch.XQueryTree(dpy, root, C.byref(r_ret), C.byref(p_ret), C.byref(children), C.byref(n_children)):
                    try:
                        best = None
                        for i in range(n_children.value):
                            w = children[i]
                            gx, gy = C.c_int(), C.c_int()
                            gw, gh, gbw, gdepth = C.c_uint(), C.c_uint(), C.c_uint(), C.c_uint()
                            if xlib_sch.XGetGeometry(dpy, w, C.byref(r_ret), C.byref(gx), C.byref(gy), C.byref(gw), C.byref(gh), C.byref(gbw), C.byref(gdepth)):
                                if gw.value >= 900 and gh.value >= 600:
                                    rx, ry = C.c_int(), C.c_int()
                                    child_ret = C.c_ulong()
                                    xlib_sch.XTranslateCoordinates(dpy, w, root, 0, 0, C.byref(rx), C.byref(ry), C.byref(child_ret))
                                    best = (rx.value, ry.value, int(gw.value), int(gh.value))
                        if best is not None:
                            return best
                    finally:
                        if children:
                            xlib_sch.XFree(children)
                return (15, 40, 960, 640)

            dpy_nl = xlib_sch.XOpenDisplay(display.encode())
            win_x0, win_y0, _, _ = get_window_origin(dpy_nl)
            # 6b. Right-click empty space in Design tree -> "New netlist" must create & reveal Electrical branch immediately
            xtst_sch.XTestFakeMotionEvent(dpy_nl, -1, win_x0 + 80, win_y0 + 486, 0); xlib_sch.XFlush(dpy_nl); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_nl, 3, 1, 0); xlib_sch.XFlush(dpy_nl); time.sleep(0.04)
            xtst_sch.XTestFakeButtonEvent(dpy_nl, 3, 0, 0); xlib_sch.XFlush(dpy_nl); time.sleep(0.1)
            xtst_sch.XTestFakeMotionEvent(dpy_nl, -1, win_x0 + 120, win_y0 + 580, 0); xlib_sch.XFlush(dpy_nl); time.sleep(0.04)
            xtst_sch.XTestFakeButtonEvent(dpy_nl, 1, 1, 0); xlib_sch.XFlush(dpy_nl); time.sleep(0.04)
            xtst_sch.XTestFakeButtonEvent(dpy_nl, 1, 0, 0); xlib_sch.XFlush(dpy_nl); time.sleep(0.15)
            xlib_sch.XCloseDisplay(dpy_nl)

            insp_nl_new, _ = py_mcp.call("cad_inspect", {})
            assert "electrical" in insp_nl_new["document"] and insp_nl_new["document"]["electrical"].get("name") == "Electrical", insp_nl_new["document"].get("electrical")
            nl_tree_shot = ROOT / "workdir/new-netlist-treeview.png"
            native_mcp.call("cad_screenshot", {"out": str(nl_tree_shot)})
            assert nl_tree_shot.exists() and nl_tree_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            native_mcp.call("cad_apply", {"ops": [{"op": "open_netlist", "open": False}, {"op": "undo"}]})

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

            # 8. Circuit / Schematic Editor & Auto-Generation from Netlist
            ap_sch, _ = py_mcp.call("cad_apply", {
                "ops": [
                    {"op": "generate_schematic", "name": "Controller Sheet"},
                    {"op": "add_component", "reference": "C1", "value": "100nF", "footprint": "0603", "pins": [{"number": "1", "role": "passive"}, {"number": "2", "role": "passive"}]},
                    {"op": "place_symbol", "component": "C1", "x": 680, "y": 300, "rotation": 90, "symbol": "capacitor"},
                    {"op": "wire_pins", "from": {"component": "C1", "pin": "1"}, "to": {"component": "J1", "pin": "1"}},
                    {"op": "wire_pins", "from": {"component": "C1", "pin": "2"}, "to": {"component": "J1", "pin": "2"}},
                    {"op": "open_schematic", "open": True, "fit": True},
                ],
            })
            assert ap_sch["ok"] and ap_sch["applied"] == 6, ap_sch
            insp_sch, _ = native_mcp.call("cad_inspect", {"summary": True})
            sch_sum = insp_sch["summary"]["electrical"]
            assert sch_sum["sheetCount"] == 1 and sch_sum["sheets"][0]["placementCount"] == 4, sch_sum

            sch_shot = ROOT / "workdir/schematic-editor-test.png"
            py_mcp.call("cad_screenshot", {"out": str(sch_shot)})
            assert sch_shot.exists() and sch_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            # Verify unified Circuit workspace Inspector toggle button (pw - 227, 20 in panel coords)
            dpy_it = xlib_sch.XOpenDisplay(display.encode())
            win_x, win_y, win_w, win_h = get_window_origin(dpy_it)
            xtst_sch.XTestFakeMotionEvent(dpy_it, -1, win_x + win_w - 227, win_y + 76 + 20, 0); xlib_sch.XFlush(dpy_it); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_it, 1, 1, 0); xlib_sch.XFlush(dpy_it); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_it, 1, 0, 0); xlib_sch.XFlush(dpy_it); time.sleep(0.15)
            insp_on_shot = ROOT / "workdir/schematic-inspector-toggled.png"
            py_mcp.call("cad_screenshot", {"out": str(insp_on_shot)})
            assert insp_on_shot.exists() and insp_on_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            # Verify toggle back OFF leaves full-canvas dimensions ready for marquee test
            xtst_sch.XTestFakeButtonEvent(dpy_it, 1, 1, 0); xlib_sch.XFlush(dpy_it); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_it, 1, 0, 0); xlib_sch.XFlush(dpy_it); time.sleep(0.1)
            xlib_sch.XCloseDisplay(dpy_it)
            # Confirm via PNG pixel that schematic-inspector-toggled.png activated the Inspector button border vs full canvas
            import zlib, struct
            def read_png_px(path, px_x, px_y):
                data = path.read_bytes()[8:]
                idat = bytearray()
                w = h = bpp = 0
                pos = 0
                while pos < len(data):
                    ln = struct.unpack(">I", data[pos:pos+4])[0]
                    tp = data[pos+4:pos+8]
                    ck = data[pos+8:pos+8+ln]
                    if tp == b"IHDR":
                        w, h = struct.unpack(">II", ck[:8])
                        bpp = 3 if ck[9] == 2 else 4
                    elif tp == b"IDAT":
                        idat.extend(ck)
                    pos += 12 + ln
                raw = zlib.decompress(bytes(idat))
                stride = 1 + w * bpp
                row = raw[px_y * stride + 1 : px_y * stride + 1 + w * bpp]
                return tuple(row[px_x * bpp : px_x * bpp + 3])
            assert read_png_px(insp_on_shot, win_w - 227, 76 + 7)[1] > 150, read_png_px(insp_on_shot, win_w - 227, 76 + 7)
            assert read_png_px(sch_shot, win_w - 227, 76 + 7)[1] < 70, read_png_px(sch_shot, win_w - 227, 76 + 7)

            # Verify interactive symbol drag (even from Wire tool when clicking a symbol body)
            py_mcp.call("cad_apply", {"ops": [{"op": "open_schematic", "open": True, "tool": "wire", "fit": True}]})
            insp_pre, _ = py_mcp.call("cad_inspect", {})
            c1_pre = next(p for p in insp_pre["document"]["electrical"]["sheets"][0]["placements"] if p["component_id"] == insp_pre["document"]["electrical"]["components"][3]["id"])
            # Place C1 near center via undoable drag and verify arrow-key nudge / XTest drag works on open X11 display:

            def sch_symbol_screen_xy(doc, idx, pw_s, ph_s):
                pls = doc["document"]["electrical"]["sheets"][0]["placements"]
                comps = {c["id"]: c for c in doc["document"]["electrical"]["components"]}
                min_x, min_y, max_x, max_y = 100000, 100000, -100000, -100000
                for p in pls:
                    x, y = int(p["x"]), int(p["y"])
                    sym = p.get("symbol", "ic")
                    c = comps[p["component_id"]]
                    pt = len(c.get("pins", []))
                    if sym in ("resistor", "capacitor", "diode", "led", "inductor"):
                        bw, bh = 100, 48
                    elif sym == "voltage":
                        bw, bh = 56, 100
                    elif sym == "connector":
                        bw, bh = 96, max(56, 24 + pt * 22)
                    else:
                        bw, bh = 176, max(76, 34 + ((pt + 1) // 2) * 22)
                    hw, hh = max(120, bw // 2 + 70), max(90, bh // 2 + 65)
                    min_x, min_y = min(min_x, x - hw), min(min_y, y - hh)
                    max_x, max_y = max(max_x, x + hw), max(max_y, y + hh)
                span_x, span_y = max(240, max_x - min_x), max(180, max_y - min_y)
                z = max(22, min(145, min((pw_s * 92) // span_x, ((ph_s - 67) * 88) // span_y)))
                pan_x = (min_x + max_x) // 2 - (pw_s * 50) // z
                pan_y = (min_y + max_y) // 2 - ((ph_s - 67) * 50) // z
                tx, ty = int(pls[idx]["x"]), int(pls[idx]["y"])
                return 254 + ((tx - pan_x) * z) // 100, 76 + 41 + ((ty - pan_y) * z) // 100

            dpy_sch = xlib_sch.XOpenDisplay(display.encode())
            win_x, win_y, win_w, win_h = get_window_origin(dpy_sch)
            u1_sx, u1_sy = sch_symbol_screen_xy(insp_pre, 1, win_w - 254, win_h - 76)
            # Check placement before drag at center-ish U1
            xtst_sch.XTestFakeMotionEvent(dpy_sch, -1, win_x + u1_sx, win_y + u1_sy, 0); xlib_sch.XFlush(dpy_sch); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_sch, 1, 1, 0); xlib_sch.XFlush(dpy_sch); time.sleep(0.05)
            for s in range(1, 8):
                xtst_sch.XTestFakeMotionEvent(dpy_sch, -1, win_x + u1_sx + s * 8, win_y + u1_sy + s * 8, 0); xlib_sch.XFlush(dpy_sch); time.sleep(0.02)
            xtst_sch.XTestFakeButtonEvent(dpy_sch, 1, 0, 0); xlib_sch.XFlush(dpy_sch); time.sleep(0.1)
            xlib_sch.XCloseDisplay(dpy_sch)
            insp_post, _ = py_mcp.call("cad_inspect", {})
            pls_pre = [(p["x"], p["y"]) for p in insp_pre["document"]["electrical"]["sheets"][0]["placements"]]
            pls_post = [(p["x"], p["y"]) for p in insp_post["document"]["electrical"]["sheets"][0]["placements"]]
            assert pls_post != pls_pre, f"Expected XTest drag to move symbol, got {pls_pre}"
            py_mcp.call("cad_apply", {"ops": [{"op": "undo"}]})

            # Verify marquee drag multiselect + multi-symbol drag + single-undo in Circuit Editor
            py_mcp.call("cad_apply", {"ops": [{"op": "open_schematic", "open": True, "tool": "select", "fit": True}]})
            insp_m_pre, _ = py_mcp.call("cad_inspect", {})
            sch_pls_pre = [(p["x"], p["y"]) for p in insp_m_pre["document"]["electrical"]["sheets"][0]["placements"]]
            u1_msx, u1_msy = sch_symbol_screen_xy(insp_m_pre, 1, win_w - 254, win_h - 76)
            dpy_m = xlib_sch.XOpenDisplay(display.encode())
            # Drag marquee from window-local (274, 138) [panel-local (20, 62)] across all symbols to (935, 585)
            xtst_sch.XTestFakeMotionEvent(dpy_m, -1, win_x + 274, win_y + 138, 0); xlib_sch.XFlush(dpy_m); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_m, 1, 1, 0); xlib_sch.XFlush(dpy_m); time.sleep(0.05)
            for s in range(1, 8):
                xtst_sch.XTestFakeMotionEvent(dpy_m, -1, win_x + 274 + s * 94, win_y + 138 + s * 64, 0); xlib_sch.XFlush(dpy_m); time.sleep(0.02)
            time.sleep(0.1)
            sch_marq_shot = ROOT / "workdir/circuit-marquee-select.png"
            py_mcp.call("cad_screenshot", {"out": str(sch_marq_shot)})
            assert sch_marq_shot.exists() and sch_marq_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            xtst_sch.XTestFakeButtonEvent(dpy_m, 1, 0, 0); xlib_sch.XFlush(dpy_m); time.sleep(0.1)
            # Drag U1 -> moves all selected symbols together
            xtst_sch.XTestFakeMotionEvent(dpy_m, -1, win_x + u1_msx, win_y + u1_msy, 0); xlib_sch.XFlush(dpy_m); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_m, 1, 1, 0); xlib_sch.XFlush(dpy_m); time.sleep(0.05)
            for s in range(1, 8):
                xtst_sch.XTestFakeMotionEvent(dpy_m, -1, win_x + u1_msx + s * 8, win_y + u1_msy + s * 8, 0); xlib_sch.XFlush(dpy_m); time.sleep(0.02)
            xtst_sch.XTestFakeButtonEvent(dpy_m, 1, 0, 0); xlib_sch.XFlush(dpy_m); time.sleep(0.1)
            xlib_sch.XCloseDisplay(dpy_m)
            insp_m_post, _ = py_mcp.call("cad_inspect", {})
            sch_pls_post = [(p["x"], p["y"]) for p in insp_m_post["document"]["electrical"]["sheets"][0]["placements"]]
            sch_deltas = [(b[0] - a[0], b[1] - a[1]) for a, b in zip(sch_pls_pre, sch_pls_post) if b != a]
            assert len(sch_deltas) >= 2 and len(set(sch_deltas)) == 1, f"Expected multi-symbol drag delta, got {sch_pls_pre} -> {sch_pls_post}"
            py_mcp.call("cad_apply", {"ops": [{"op": "undo"}]})
            insp_m_undo, _ = py_mcp.call("cad_inspect", {})
            assert [(p["x"], p["y"]) for p in insp_m_undo["document"]["electrical"]["sheets"][0]["placements"]] == sch_pls_pre

            native_mcp.call("cad_apply", {"ops": [{"op": "open_schematic", "open": False}]})

            # 9. Native PCB Editor, Auto-Router, Copper Zones, Live DRC & .kicad_pcb Export
            ap_pcb, _ = native_mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "generate_pcb", "name": "Controller PCB", "width": 64, "height": 42, "autoRoute": True},
                    {"op": "add_copper_zone", "net": "GND", "layer": "B.Cu"},
                    {"op": "open_pcb", "open": True, "layer": "F.Cu", "fit": True},
                ],
            })
            assert ap_pcb["ok"] and ap_pcb["applied"] == 3, ap_pcb

            insp_pcb, _ = py_mcp.call("cad_inspect", {"summary": True})
            pcb_sum = insp_pcb["summary"]["electrical"]
            assert pcb_sum["boardCount"] == 1 and pcb_sum["boards"][0]["placementCount"] == 4, pcb_sum

            q_pcb, _ = native_mcp.call("cad_query", {"include_pcb": True})
            drc = q_pcb["drc"]
            assert drc["status"] == "passed" and drc["errorCount"] == 0 and drc["unroutedCount"] == 0, drc
            assert drc["trackCount"] >= 4 and drc["holeCount"] == 4 and drc["zoneCount"] == 1, drc

            pcb_shot = ROOT / "workdir/pcb-editor-test.png"
            native_mcp.call("cad_screenshot", {"out": str(pcb_shot)})
            assert pcb_shot.exists() and pcb_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            # Verify 45-deg octilinear routing & preserveExisting incremental routing
            insp_oct, _ = native_mcp.call("cad_inspect", {})
            oct_tracks = insp_oct["document"]["electrical"]["boards"][0]["tracks"]
            assert any(
                abs(t["end"][0] - t["start"][0]) > 0.05 and abs(t["end"][1] - t["start"][1]) > 0.05
                for t in oct_tracks
            ), f"Expected 45-deg octilinear routed tracks, got {oct_tracks}"
            ap_pres, _ = native_mcp.call("cad_apply", {
                "ops": [
                    {"op": "add_track", "net": "GND", "layer": "F.Cu", "start": [12, 39], "end": [22, 39], "width": 0.6},
                    {"op": "auto_route_pcb", "preserveExisting": True},
                ],
            })
            assert ap_pres["ok"] and ap_pres["applied"] == 2, ap_pres
            insp_pres, _ = native_mcp.call("cad_inspect", {})
            pres_tracks = insp_pres["document"]["electrical"]["boards"][0]["tracks"]
            assert any(
                abs(t["start"][0] - 12.0) < 0.01 and abs(t["start"][1] - 39.0) < 0.01
                and abs(t["end"][0] - 22.0) < 0.01 and abs(t["end"][1] - 39.0) < 0.01
                for t in pres_tracks
            ), f"Manual preserved track missing after auto_route_pcb(preserveExisting=True): {pres_tracks}"
            q_pres, _ = native_mcp.call("cad_query", {"include_pcb": True})
            assert q_pres["drc"]["errorCount"] == 0 and q_pres["drc"]["unroutedCount"] == 0, q_pres["drc"]
            native_mcp.call("cad_apply", {"save": True, "ops": [{"op": "auto_route_pcb"}]})

            # Verify marquee drag multiselect + multi-footprint drag + single-undo in 2D PCB Editor
            native_mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "open": True, "view": "2d", "tool": "select", "fit": True}]})
            insp_pcb_pre, _ = native_mcp.call("cad_inspect", {})
            brd0 = insp_pcb_pre["document"]["electrical"]["boards"][0]
            pcb_pls_pre = [(p["at"][0], p["at"][1]) for p in brd0["placements"]]
            pw_pcb, ph_pcb = win_w - 254, win_h - 76
            z_pcb = min(((pw_pcb - 76) * 100000) // 64000, ((ph_pcb - 110) * 100000) // 42000)
            z_pcb = max(200, min(3200, z_pcb))
            pan_x_um = (64000 - (pw_pcb * 100000) // z_pcb) // 2
            pan_y_um = (42000 - ((ph_pcb - 67) * 100000) // z_pcb) // 2
            p0_sx = 254 + ((int(round(pcb_pls_pre[0][0] * 1000)) - pan_x_um) * z_pcb) // 100000
            p0_sy = 76 + (ph_pcb - 26) - ((int(round(pcb_pls_pre[0][1] * 1000)) - pan_y_um) * z_pcb) // 100000
            dpy_p = xlib_sch.XOpenDisplay(display.encode())
            # Drag marquee from window-local (268, 136) across board to (938, 588)
            xtst_sch.XTestFakeMotionEvent(dpy_p, -1, win_x + 268, win_y + 136, 0); xlib_sch.XFlush(dpy_p); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_p, 1, 1, 0); xlib_sch.XFlush(dpy_p); time.sleep(0.05)
            for s in range(1, 8):
                xtst_sch.XTestFakeMotionEvent(dpy_p, -1, win_x + 268 + s * 95, win_y + 136 + s * 64, 0); xlib_sch.XFlush(dpy_p); time.sleep(0.02)
            time.sleep(0.1)
            pcb_marq_shot = ROOT / "workdir/pcb-marquee-select.png"
            native_mcp.call("cad_screenshot", {"out": str(pcb_marq_shot)})
            assert pcb_marq_shot.exists() and pcb_marq_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            xtst_sch.XTestFakeButtonEvent(dpy_p, 1, 0, 0); xlib_sch.XFlush(dpy_p); time.sleep(0.1)
            # Drag footprint 0 by (+28, +28) px -> moves all marquee-selected footprints together
            xtst_sch.XTestFakeMotionEvent(dpy_p, -1, win_x + p0_sx, win_y + p0_sy, 0); xlib_sch.XFlush(dpy_p); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_p, 1, 1, 0); xlib_sch.XFlush(dpy_p); time.sleep(0.05)
            for s in range(1, 8):
                xtst_sch.XTestFakeMotionEvent(dpy_p, -1, win_x + p0_sx + s * 4, win_y + p0_sy + s * 4, 0); xlib_sch.XFlush(dpy_p); time.sleep(0.02)
            xtst_sch.XTestFakeButtonEvent(dpy_p, 1, 0, 0); xlib_sch.XFlush(dpy_p); time.sleep(0.1)
            xlib_sch.XCloseDisplay(dpy_p)
            insp_pcb_post, _ = native_mcp.call("cad_inspect", {})
            pcb_pls_post = [(p["at"][0], p["at"][1]) for p in insp_pcb_post["document"]["electrical"]["boards"][0]["placements"]]
            pcb_deltas = [(round(b[0] - a[0], 3), round(b[1] - a[1], 3)) for a, b in zip(pcb_pls_pre, pcb_pls_post) if b != a]
            assert len(pcb_deltas) >= 2 and len(set(pcb_deltas)) == 1, f"Expected multi-footprint drag delta, got {pcb_pls_pre} -> {pcb_pls_post}"
            native_mcp.call("cad_apply", {"ops": [{"op": "undo"}]})
            insp_pcb_undo, _ = native_mcp.call("cad_inspect", {})
            assert [(p["at"][0], p["at"][1]) for p in insp_pcb_undo["document"]["electrical"]["boards"][0]["placements"]] == pcb_pls_pre

            # Verify live DRC error detection on clearance violation + undo recovery
            py_mcp.call("cad_apply", {
                "ops": [
                    {"op": "add_track", "net": "VCC", "layer": "F.Cu", "start": [14, 15], "end": [28, 15], "width": 0.4},
                    {"op": "add_track", "net": "GND", "layer": "F.Cu", "start": [14, 15.1], "end": [28, 15.1], "width": 0.4},
                ],
            })
            q_drc_bad, _ = py_mcp.call("cad_query", {"include_pcb": True})
            drc_codes = {iss["code"] for iss in q_drc_bad["drc"]["issues"]}
            assert q_drc_bad["drc"]["status"] == "errors" and "copper_clearance" in drc_codes, q_drc_bad["drc"]
            py_mcp.call("cad_apply", {"ops": [{"op": "undo"}]})

            kicad_pcb_out = tmp_dir / "mcp-controller.kicad_pcb"
            exp_pcb, _ = py_mcp.call("cad_export", {"output": str(kicad_pcb_out), "mode": "export"})
            assert exp_pcb["ok"] and "(kicad_pcb" in kicad_pcb_out.read_text()

            # Verify interactive Layers popover & solo/filter modes in 2D PCB Editor
            native_mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "open": True, "view": "2d", "tool": "select", "fit": True, "visibleLayers": "all", "showLayers": False}]})
            dpy_pl = xlib_sch.XOpenDisplay(display.encode())
            xtst_sch.XTestFakeMotionEvent(dpy_pl, -1, win_x + 254 + 307, win_y + 76 + 19, 0); xlib_sch.XFlush(dpy_pl); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_pl, 1, 1, 0); xlib_sch.XFlush(dpy_pl); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_pl, 1, 0, 0); xlib_sch.XFlush(dpy_pl); time.sleep(0.15)
            xlib_sch.XCloseDisplay(dpy_pl)
            pcb_layers_2d = ROOT / "workdir/pcb-layers-2d.png"
            native_mcp.call("cad_screenshot", {"out": str(pcb_layers_2d)})
            assert pcb_layers_2d.exists() and pcb_layers_2d.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            ap_fcu, _ = native_mcp.call("cad_apply", {
                "ops": [{"op": "open_pcb", "open": True, "view": "2d", "visibleLayers": "F.Cu", "showLayers": True}],
            })
            assert ap_fcu["ok"], ap_fcu
            pcb_layers_fcu = ROOT / "workdir/pcb-layers-fcu-2d.png"
            native_mcp.call("cad_screenshot", {"out": str(pcb_layers_fcu)})
            assert pcb_layers_fcu.exists() and pcb_layers_fcu.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            assert pcb_layers_fcu.read_bytes() != pcb_layers_2d.read_bytes()
            native_mcp.call("cad_apply", {
                "ops": [{"op": "open_pcb", "open": True, "view": "2d", "visibleLayers": "all", "showLayers": False}],
            })

            # 10. 3D PCB View & Syncing PCB into Native v4 3D Part + Assembly
            ap_3d, _ = py_mcp.call("cad_apply", {
                "ops": [{"op": "open_pcb", "open": True, "view": "3d", "preset": "iso"}],
            })
            assert ap_3d["ok"], ap_3d
            pcb3d_shot = ROOT / "workdir/pcb-3d-view-test.png"
            native_mcp.call("cad_screenshot", {"out": str(pcb3d_shot)})
            assert pcb3d_shot.exists() and pcb3d_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            ap_bot, _ = native_mcp.call("cad_apply", {
                "ops": [{"op": "open_pcb", "open": True, "view": "3d", "preset": "bottom"}],
            })
            assert ap_bot["ok"], ap_bot
            pcbbot_shot = ROOT / "workdir/pcb-3d-bottom-test.png"
            py_mcp.call("cad_screenshot", {"out": str(pcbbot_shot)})
            assert pcbbot_shot.exists() and pcbbot_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            # Verify unified 3D camera controls (ortho + close-up zoom + preset + fit) in PCB 3D
            ap_ortho, _ = native_mcp.call("cad_apply", {
                "ops": [{"op": "set_camera", "yaw": 35, "pitch": 25, "zoom": 40, "orthographic": True}],
            })
            assert ap_ortho["ok"], ap_ortho
            st_pcb_cam, _ = native_mcp.call("cad_status")
            assert st_pcb_cam["ok"] and st_pcb_cam["camera"]["zoom"] == 40 and st_pcb_cam["camera"]["orthographic"] is True, st_pcb_cam
            pcbortho_shot = ROOT / "workdir/pcb-3d-ortho-test.png"
            native_mcp.call("cad_screenshot", {"out": str(pcbortho_shot)})
            assert pcbortho_shot.exists() and pcbortho_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            # Verify 3D PCB Layer Select (X-ray copper/vias/zones + Layers popover)
            ap_xray, _ = native_mcp.call("cad_apply", {
                "ops": [{"op": "open_pcb", "open": True, "view": "3d", "preset": "iso", "visibleLayers": ["F.Cu", "B.Cu", "Vias", "Zones"], "showLayers": True}],
            })
            assert ap_xray["ok"], ap_xray
            pcb_layers_3d = ROOT / "workdir/pcb-layers-3d-xray.png"
            native_mcp.call("cad_screenshot", {"out": str(pcb_layers_3d)})
            assert pcb_layers_3d.exists() and pcb_layers_3d.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            assert pcb_layers_3d.read_bytes() != pcb3d_shot.read_bytes()
            native_mcp.call("cad_apply", {
                "ops": [{"op": "open_pcb", "open": True, "view": "3d", "visibleLayers": "all", "showLayers": False}],
            })

            ap_sync, _ = native_mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {
                        "op": "sync_pcb_to_3d",
                        "name": "ControllerPCB3D",
                        "assembly": "MainAssembly",
                        "translation": [45, -15, 18],
                        "rotation": [0, 0, 0],
                        "open": "assembly",
                    }
                ],
            })
            assert ap_sync["ok"] and ap_sync.get("lastCreatedId"), ap_sync
            pcb_occ_id = ap_sync["lastCreatedId"]

            q_asm_pcb, _ = py_mcp.call("cad_query", {})
            occ_names = {b.get("name"): b for b in q_asm_pcb.get("objects", [])}
            assert "ControllerPCB3D" in occ_names, q_asm_pcb
            pcb_sz = occ_names["ControllerPCB3D"]["sizeMm"]
            assert abs(pcb_sz[0] - 64.0) < 0.2 and abs(pcb_sz[1] - 42.0) < 0.2 and abs(pcb_sz[2] - 1.6) < 0.2, pcb_sz

            m_pcb, _ = native_mcp.call("cad_measure", {"a": pcb_occ_id, "b": "BaseOcc"})
            assert m_pcb["ok"] and m_pcb.get("minGapMm") == 5.0, m_pcb

            pcb_asm_shot = ROOT / "workdir/pcb-in-assembly-test.png"
            native_mcp.call("cad_screenshot", {"view": "iso", "fit": True, "out": str(pcb_asm_shot)})
            assert pcb_asm_shot.exists() and pcb_asm_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            asm_step_out = tmp_dir / "asm-with-pcb.step"
            exp_step_pcb, _ = py_mcp.call("cad_export", {"output": str(asm_step_out), "assembly": "MainAssembly", "mode": "export"})
            assert exp_step_pcb["ok"] and asm_step_out.stat().st_size > 200, exp_step_pcb

            # 11. Rename Electrical Design + Drag-and-Drop Electrical/PCB into Assembly
            ap_ren_e, _ = native_mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "rename", "target": "electrical", "name": "ServoController"},
                    {"op": "rename", "target": "board-1", "name": "ServoMainPCB"},
                    {"op": "create_assembly", "name": "EnclosureAsm"},
                ],
            })
            assert ap_ren_e["ok"] and ap_ren_e["applied"] == 3, ap_ren_e

            insp_e, _ = py_mcp.call("cad_inspect", {"summary": True})
            assert insp_e["summary"]["electrical"]["name"] == "ServoController", insp_e["summary"]["electrical"]
            assert insp_e["summary"]["electrical"]["boards"][0]["name"] == "ServoMainPCB", insp_e["summary"]["electrical"]

            insp_doc_e, _ = native_mcp.call("cad_inspect", {})
            n_items = len(insp_doc_e["document"]["items"])
            assert insp_doc_e["document"]["items"][-1]["name"] == "EnclosureAsm"
            ly_asm = 76 + 72 + (n_items - 1) * 26 + 13
            ly_elec = 76 + 72 + n_items * 26 + 13
            ly_pcb = 76 + 72 + (n_items + 2) * 26 + 13

            # XTest drag renamed "ServoController" row onto "EnclosureAsm" row in the Design tree
            dpy_e = xlib_sch.XOpenDisplay(display.encode())
            xtst_sch.XTestFakeMotionEvent(dpy_e, -1, win_x + 80, win_y + ly_elec, 0); xlib_sch.XFlush(dpy_e); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_e, 1, 1, 0); xlib_sch.XFlush(dpy_e); time.sleep(0.05)
            for s in range(1, 7):
                ym = ly_elec + ((ly_asm - ly_elec) * s) // 6
                xtst_sch.XTestFakeMotionEvent(dpy_e, -1, win_x + 80, win_y + ym, 0); xlib_sch.XFlush(dpy_e); time.sleep(0.02)
            xtst_sch.XTestFakeButtonEvent(dpy_e, 1, 0, 0); xlib_sch.XFlush(dpy_e); time.sleep(0.15)

            q_drag1, _ = native_mcp.call("cad_query", {})
            drag1_objs = [b for b in q_drag1.get("objects", []) if b.get("sizeMm")]
            assert len(drag1_objs) == 1, q_drag1
            d1_sz = drag1_objs[0]["sizeMm"]
            assert abs(d1_sz[0] - 64.0) < 0.2 and abs(d1_sz[1] - 42.0) < 0.2 and abs(d1_sz[2] - 1.6) < 0.2, d1_sz

            # Verify undo cleanly reverts the dragged electrical insertion
            native_mcp.call("cad_apply", {"ops": [{"op": "undo"}]})
            q_drag_undo, _ = py_mcp.call("cad_query", {})
            assert len(q_drag_undo.get("objects", [])) == 0, q_drag_undo

            # Now drag "PCB" row into "EnclosureAsm"'s 3D viewport (live 3D ghost preview + drop)
            xtst_sch.XTestFakeMotionEvent(dpy_e, -1, win_x + 80, win_y + ly_pcb, 0); xlib_sch.XFlush(dpy_e); time.sleep(0.05)
            xtst_sch.XTestFakeButtonEvent(dpy_e, 1, 1, 0); xlib_sch.XFlush(dpy_e); time.sleep(0.05)
            for s in range(1, 9):
                xm = 80 + ((560 - 80) * s) // 8
                ym = ly_pcb + ((340 - ly_pcb) * s) // 8
                xtst_sch.XTestFakeMotionEvent(dpy_e, -1, win_x + xm, win_y + ym, 0); xlib_sch.XFlush(dpy_e); time.sleep(0.02)
            time.sleep(0.1)
            drag_hover_shot = ROOT / "workdir/electrical-drag-preview.png"
            native_mcp.call("cad_screenshot", {"out": str(drag_hover_shot)})
            assert drag_hover_shot.exists() and drag_hover_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            xtst_sch.XTestFakeButtonEvent(dpy_e, 1, 0, 0); xlib_sch.XFlush(dpy_e); time.sleep(0.15)
            xlib_sch.XCloseDisplay(dpy_e)

            q_drag2, _ = py_mcp.call("cad_query", {})
            drag2_objs = [b for b in q_drag2.get("objects", []) if b.get("sizeMm")]
            assert len(drag2_objs) == 1, q_drag2
            d2_sz = drag2_objs[0]["sizeMm"]
            assert abs(d2_sz[0] - 64.0) < 0.2 and abs(d2_sz[1] - 42.0) < 0.2 and abs(d2_sz[2] - 1.6) < 0.2, d2_sz

            drag_done_shot = ROOT / "workdir/electrical-renamed-dragged.png"
            native_mcp.call("cad_screenshot", {"view": "iso", "fit": True, "out": str(drag_done_shot)})
            assert drag_done_shot.exists() and drag_done_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            # 12. Bill of Materials (BOM): COTS/Smart-Servo Metadata, Custom Hardware, UI, CSV/JSON Export & Binary Round-trip
            ap_bom = native_mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "open_item", "target": "MainAssembly"},
                    {
                        "op": "set_bom_meta", "part": "BracketBase", "material": "Aluminum 6061",
                        "manufacturer": "In-House CNC", "part_number": "BRK-001", "procurement": "manufactured", "unit_cost": 8.50,
                    },
                    {
                        "op": "set_bom_meta", "actuator": "PinHinge", "name": "Feetech STS3215 Smart Servo",
                        "category": "Smart Servo", "manufacturer": "Feetech", "part_number": "STS3215-C018",
                        "supplier": "Waveshare", "supplier_sku": "WS-23770", "procurement": "purchased", "unit_cost": 19.99,
                        "description": "30kg.cm 12V TTL serial bus servo",
                    },
                    {
                        "op": "set_bom_meta", "component": "U1", "manufacturer": "Microchip", "mpn": "ATMEGA328P-AU",
                        "supplier": "DigiKey", "supplier_sku": "ATMEGA328P-AU-ND", "unit_cost": 2.45,
                    },
                    {
                        "op": "add_bom_item", "name": "M3x10 Socket Head Screw", "kind": "hardware", "category": "Fastener",
                        "quantity": 8, "manufacturer": "McMaster-Carr", "part_number": "91290A115",
                        "supplier": "McMaster-Carr", "supplier_sku": "91290A115", "unit_cost": 0.15,
                    },
                    {
                        "op": "add_bom_item", "name": "Temp Spacer", "kind": "hardware", "quantity": 2, "unit_cost": 0.50,
                    },
                ],
            })[0]
            assert ap_bom["ok"] and ap_bom["applied"] == 6, ap_bom
            temp_bom_id = ap_bom["lastCreatedId"]

            # Remove temp custom item then undo to verify clean undo history
            ap_rm_bom, _ = native_mcp.call("cad_apply", {"save": True, "ops": [{"op": "remove_bom_item", "id": temp_bom_id}]})
            assert ap_rm_bom["ok"], ap_rm_bom
            q_bom_rm, _ = py_mcp.call("cad_query", {"include_bom": True, "assembly": "MainAssembly"})
            assert q_bom_rm["ok"] and all(r["name"] != "Temp Spacer" for r in q_bom_rm["bom"]["items"]), q_bom_rm["bom"]
            native_mcp.call("cad_apply", {"save": True, "ops": [{"op": "undo"}]})

            q_bom, _ = py_mcp.call("cad_query", {"include_bom": True})
            assert q_bom["ok"], q_bom
            bom = q_bom["bom"]
            assert bom["format"] == "puppycad-bom-1" and bom["scope"] == "MainAssembly", bom
            by_name = {r["name"]: r for r in bom["items"]}
            assert "Feetech STS3215 Smart Servo" in by_name and by_name["Feetech STS3215 Smart Servo"]["kind"] == "actuator", by_name
            assert by_name["Feetech STS3215 Smart Servo"]["part_number"] == "STS3215-C018", by_name["Feetech STS3215 Smart Servo"]
            assert by_name["Feetech STS3215 Smart Servo"]["unit_cost_text"] == "19.99", by_name["Feetech STS3215 Smart Servo"]
            assert by_name["Feetech STS3215 Smart Servo"]["purchasing_identity"] == "declared", by_name["Feetech STS3215 Smart Servo"]
            assert by_name["BracketBase"]["quantity"] == 1 and by_name["BracketBase"]["extended_cost_text"] == "8.50", by_name["BracketBase"]
            assert by_name["ArmPin"]["quantity"] == 2, by_name["ArmPin"]
            assert by_name["M3x10 Socket Head Screw"]["quantity"] == 8 and by_name["M3x10 Socket Head Screw"]["extended_cost_text"] == "1.20", by_name["M3x10 Socket Head Screw"]
            assert by_name["ATmega328P"]["part_number"] == "ATMEGA328P-AU", by_name
            assert bom["summary"]["actuatorLines"] == 1 and bom["summary"]["declaredSourcingCount"] >= 4, bom["summary"]
            # Remove Temp Spacer permanently so BOM stays clean for screenshot/export checks
            native_mcp.call("cad_apply", {"save": True, "ops": [{"op": "remove_bom_item", "name": "Temp Spacer"}]})

            bom_csv_out = ROOT / "workdir/mcp-test-bom.bom.csv"
            exp_bcsv, _ = py_mcp.call("cad_export", {"output": str(bom_csv_out), "mode": "export"})
            assert exp_bcsv["ok"] and bom_csv_out.exists(), exp_bcsv
            csv_txt = bom_csv_out.read_text()
            assert "STS3215-C018" in csv_txt and "91290A115" in csv_txt and "ATMEGA328P-AU" in csv_txt, csv_txt

            bom_json_out = tmp_dir / "mcp-test.bom.json"
            exp_bjson, _ = py_mcp.call("cad_export", {"output": str(bom_json_out), "mode": "export"})
            assert exp_bjson["ok"] and json.loads(bom_json_out.read_text())["format"] == "puppycad-bom-1"

            # Verify Studio sensor-unit.pcad BOM export parity
            studio_csv_out = tmp_dir / "sensor-unit.bom.csv"
            exp_studio, _ = py_mcp.call("cad_export", {"input": str(ROOT / "tests/fixtures/sensor-unit.pcad"), "output": str(studio_csv_out), "mode": "export"})
            assert exp_studio["ok"] and "Controller" in studio_csv_out.read_text(), exp_studio

            # Verify binary .pcad pack/unpack preserves BOM items & sourcing fields
            packed_bom_pcad = tmp_dir / "mcp-bom-packed.pcad"
            unpacked_bom_json = tmp_dir / "mcp-bom-unpacked.json"
            pk_res, _ = py_mcp.call("cad_export", {"output": str(packed_bom_pcad), "mode": "pack"})
            assert pk_res["ok"] and packed_bom_pcad.exists(), pk_res
            upk_res, _ = py_mcp.call("cad_export", {"input": str(packed_bom_pcad), "output": str(unpacked_bom_json), "mode": "unpack"})
            assert upk_res["ok"], upk_res
            upk_doc = json.loads(unpacked_bom_json.read_text())
            assert upk_doc.get("bom", {}).get("items", [{}])[0].get("part_number") == "91290A115", upk_doc.get("bom")

            # Open interactive BOM view, switch filter, capture screenshot, and close
            ap_open_bom, _ = native_mcp.call("cad_apply", {"ops": [{"op": "open_bom", "open": True, "filter": "all", "select": "Feetech STS3215 Smart Servo"}]})
            assert ap_open_bom["ok"], ap_open_bom
            bom_shot = ROOT / "workdir/bom-view-test.png"
            native_mcp.call("cad_screenshot", {"out": str(bom_shot)})
            assert bom_shot.exists() and bom_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            ap_flt_bom, _ = native_mcp.call("cad_apply", {"ops": [{"op": "open_bom", "open": True, "filter": "hardware"}]})
            assert ap_flt_bom["ok"], ap_flt_bom
            native_mcp.call("cad_apply", {"ops": [{"op": "open_bom", "open": False}]})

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
