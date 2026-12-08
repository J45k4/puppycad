"""Headless Xvfb end-to-end test for PuppyCAD rotating-joint MRC contracts and custom joint types."""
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
SCREENSHOT_OUT = ROOT / "workdir/mrc-joints-panel.png"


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

    def call(self, name: str, arguments: dict | None = None) -> dict:
        resp = self.request("tools/call", {"name": name, "arguments": arguments or {}})
        result = resp["result"]
        assert not result.get("isError"), f"{name} failed: {result}"
        return json.loads(result["content"][0]["text"])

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
            err = server.stderr.read().decode("utf-8", "ignore") if server.stderr else ""
            raise RuntimeError(f"Xvfb exited early: {err}")
        time.sleep(0.05)
    raise RuntimeError(f"Xvfb failed to accept XOpenDisplay on {display}")


def make_plate_ops(name: str, w: float, d: float, h: float, hole_r: float | None = None) -> list[dict]:
    ops = [
        {"op": "create_part", "name": name},
        {"op": "add_sketch", "plane": "Top", "name": f"{name}_Sk"},
        {"op": "add_rectangle", "sketch": f"{name}_Sk", "cx": 0.0, "cy": 0.0, "width": w, "height": d},
        {"op": "extrude", "name": f"{name}_Pad", "sketch": f"{name}_Sk", "profile": 1, "depth": h, "endCondition": "blind"},
    ]
    if hole_r is not None:
        ops.extend([
            {"op": "add_sketch", "plane": "Top", "name": f"{name}_HoleSk"},
            {"op": "add_circle", "sketch": f"{name}_HoleSk", "cx": 0.0, "cy": 0.0, "radius": hole_r, "segments": 16},
            {
                "op": "extrude",
                "name": f"{name}_HoleCut",
                "sketch": f"{name}_HoleSk",
                "profile": 1,
                "depth": h + 2.0,
                "operation": "cut",
                "endCondition": "through-all",
            },
        ])
    return ops


def query_mrc(mcp: McpClient) -> dict:
    q = mcp.call("cad_query", {"include_mrc": True, "sweep_joints": False})
    return q["mrc"]


def diag_codes(mrc: dict) -> set[str]:
    return {d["code"] for d in mrc.get("issues", [])}


def run() -> None:
    if not os.access(PUPPYCAD, os.X_OK):
        raise SystemExit(f"Missing built binary: {PUPPYCAD}")
    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    if not os.access(xvfb, os.X_OK):
        raise SystemExit("Headless MRC joints test requires Xvfb.")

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
        number = next(
            n for n in range(95, 500)
            if not Path(f"/tmp/.X{n}-lock").exists() and not Path(f"/tmp/.X11-unix/X{n}").exists()
        )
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
        doc_path = tmp_dir / "mrc-joints.pcad"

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

            # 1. Base setup: BaseFrame (Z=[0,4], thru Ø3.2mm), ArmLink (Z=[4.3,8.3], bore Ø8.0mm), Bracket (held by bare fasten)
            mcp.call("cad_apply", {"ops": [
                {"op": "set_mech_rules", "minClearanceMm": 0.2, "seatingToleranceMm": 0.5, "alignmentToleranceMm": 0.5,
                 "minWallMm": 2.0, "checkSupport": True, "checkBom": False,
                 "checkRevoluteJoints": True, "requirePhysicalConnections": True},
                *make_plate_ops("BaseFrame", 30.0, 30.0, 4.0, 1.6),
                *make_plate_ops("ArmLink", 30.0, 30.0, 4.0, 4.0),
                *make_plate_ops("BareBracket", 14.0, 14.0, 4.0, None),
                {"op": "add_mount_interface", "part": "BaseFrame", "name": "PivotBase", "kind": "bore", "role": "thru",
                 "holeDiameterMm": 3.2, "thicknessMm": 4.0, "origin": [0, 0, 4.0], "axis": [0, 0, 1], "uAxis": [1, 0, 0]},
                {"op": "add_mount_interface", "part": "ArmLink", "name": "PivotArm", "kind": "bore", "role": "bore",
                 "holeDiameterMm": 8.0, "thicknessMm": 4.0, "origin": [0, 0, 0.0], "axis": [0, 0, -1], "uAxis": [1, 0, 0]},
                {"op": "create_assembly", "name": "JointAsm"},
                {"op": "insert_occurrence", "assembly": "JointAsm", "part": "BaseFrame", "name": "BaseInst", "translation": [0, 0, 0]},
                {"op": "ground_occurrence", "assembly": "JointAsm", "instance": "BaseInst"},
                {"op": "set_collision", "assembly": "JointAsm", "instance": "BaseInst", "enabled": True},
                {"op": "insert_occurrence", "assembly": "JointAsm", "part": "ArmLink", "name": "ArmInst", "translation": [0, 0, 4.3]},
                {"op": "set_collision", "assembly": "JointAsm", "instance": "ArmInst", "enabled": True},
                {"op": "insert_occurrence", "assembly": "JointAsm", "part": "BareBracket", "name": "BracketInst", "translation": [20.0, 0, 4.0]},
                {"op": "set_collision", "assembly": "JointAsm", "instance": "BracketInst", "enabled": True},
                {"op": "add_mate", "assembly": "JointAsm", "name": "ArmRev", "type": "revolute",
                 "a": {"instance": "BaseInst", "position": [0, 0, 4.3]},
                 "b": {"instance": "ArmInst", "position": [0, 0, 0.0]}},
                {"op": "add_mate", "assembly": "JointAsm", "name": "FastenBracket", "type": "fasten",
                 "a": {"instance": "BaseInst", "position": [20.0, 0, 4.0]},
                 "b": {"instance": "BracketInst", "position": [0, 0, 0.0]}},
            ]})

            # Bare revolute mate -> unspecified_revolute_joint; bare fasten -> unsupported_part
            codes = diag_codes(query_mrc(mcp))
            assert "unspecified_revolute_joint" in codes, f"Expected unspecified_revolute_joint, got: {codes}"
            assert "unsupported_part" in codes, f"Expected unsupported_part for bare fasten, got: {codes}"
            print("1. Strict revolute & physical-connection rules caught unspecified_revolute_joint + unsupported_part.")

            # Remove bare bracket so we can test rotating-joint contract checks cleanly
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_occurrence", "assembly": "JointAsm", "instance": "BracketInst"},
            ]})

            # 2a. Missing retention + pinch risk (0 mm gap) + undersized bore + cantilever wobble
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_mate", "assembly": "JointAsm", "mate": "ArmRev"},
                {"op": "add_mate", "assembly": "JointAsm", "name": "ArmRev", "type": "revolute",
                 "a": {"instance": "BaseInst", "position": [0, 0, 4.0]},
                 "b": {"instance": "ArmInst", "position": [0, 0, 0.0]}},
                {"op": "add_mech_connection", "assembly": "JointAsm", "name": "ArmJoint", "kind": "revolute_joint",
                 "mate": "ArmRev", "pivot": "bearing_pivot", "bearingMpn": "F693ZZ", "bearingCount": 1,
                 "boreDiaMm": 10.0, "drive": "passive",
                 "a": {"instance": "BaseInst", "interface": "PivotBase"},
                 "b": {"instance": "ArmInst", "interface": "PivotArm"}},
            ]})
            codes = diag_codes(query_mrc(mcp))
            assert "pivot_pinch_risk" in codes, f"Expected pivot_pinch_risk, got: {codes}"
            assert "missing_axial_retention" in codes, f"Expected missing_axial_retention, got: {codes}"
            assert "bore_undersized" in codes, f"Expected bore_undersized, got: {codes}"
            assert "cantilever_pivot_wobble" in codes, f"Expected cantilever_pivot_wobble, got: {codes}"
            print("2a. Bearing pivot checks caught pinch, missing retention, undersized bore, and cantilever wobble.")

            # 2b. Fix gap (0.3mm), Ø8.0 bore, retention, bearingCount=2, and enable checkBom -> bom_joint_hardware_shortage
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_mate", "assembly": "JointAsm", "mate": "ArmRev"},
                {"op": "add_mate", "assembly": "JointAsm", "name": "ArmRev", "type": "revolute",
                 "a": {"instance": "BaseInst", "position": [0, 0, 4.3]},
                 "b": {"instance": "ArmInst", "position": [0, 0, 0.0]}},
                {"op": "add_mech_connection", "assembly": "JointAsm", "name": "ArmJoint", "kind": "revolute_joint",
                 "mate": "ArmRev", "pivot": "bearing_pivot", "bearingMpn": "F693ZZ", "bearingCount": 2,
                 "boreDiaMm": 8.0, "retention": "nyloc_nut", "drive": "passive",
                 "a": {"instance": "BaseInst", "interface": "PivotBase"},
                 "b": {"instance": "ArmInst", "interface": "PivotArm"}},
                {"op": "set_mech_rules", "checkBom": True},
            ]})
            mrc_bom = query_mrc(mcp)
            codes = diag_codes(mrc_bom)
            assert mrc_bom["errorCount"] == 0, f"Expected 0 errors, got: {mrc_bom['issues']}"
            assert "cantilever_pivot_wobble" not in codes, f"Expected wobble cleared with 2 bearings: {codes}"
            assert "bom_joint_hardware_shortage" in codes, f"Expected bom_joint_hardware_shortage, got: {codes}"

            # Add BOM items -> clean pass
            mcp.call("cad_apply", {"ops": [
                {"op": "add_bom_item", "name": "F693ZZ Flanged Bearing", "part_number": "F693ZZ", "quantity": 2, "category": "Hardware"},
                {"op": "add_bom_item", "name": "M3 Nyloc Nut", "part_number": "DIN-985-M3", "quantity": 1, "category": "Hardware"},
            ]})
            mrc_clean = query_mrc(mcp)
            assert mrc_clean["status"] == "passed" and mrc_clean["errorCount"] == 0 and mrc_clean["warningCount"] == 0, (
                f"Expected clean pass with BOM hardware, got: {mrc_clean['issues']}"
            )
            print("2b. Bearing pivot + BOM cross-check passed cleanly (0 errors, 0 warnings).")

            # 3. Custom reusable joint type via add_joint_type / remove_joint_type
            mcp.call("cad_apply", {"ops": [
                {"op": "add_mech_connection", "assembly": "JointAsm", "name": "ArmJoint", "kind": "revolute_joint",
                 "mate": "ArmRev", "pivot": "PrintedBossPivot", "drive": "passive",
                 "a": {"instance": "BaseInst", "interface": "PivotBase"},
                 "b": {"instance": "ArmInst", "interface": "PivotArm"}},
            ]})
            assert "unknown_joint_type" in diag_codes(query_mrc(mcp))

            # Register PrintedBossPivot (zero-hardware custom type) and test gap > maxGapMm
            mcp.call("cad_apply", {"ops": [
                {"op": "add_joint_type", "name": "PrintedBossPivot", "radial": "integrated_boss",
                 "minClearanceMm": 0.2, "maxGapMm": 0.5, "retention": "washer_screw",
                 "shear": "exempt", "bomHardware": []},
                {"op": "remove_mate", "assembly": "JointAsm", "mate": "ArmRev"},
                {"op": "add_mate", "assembly": "JointAsm", "name": "ArmRev", "type": "revolute",
                 "a": {"instance": "BaseInst", "position": [0, 0, 4.8]},
                 "b": {"instance": "ArmInst", "position": [0, 0, 0.0]}},
            ]})
            assert "unbridged_pivot_gap" in diag_codes(query_mrc(mcp))

            # Move back to 0.3 mm gap -> passes with 0 errors and 0 warnings even with checkBom=True
            mcp.call("cad_apply", {"ops": [
                {"op": "remove_mate", "assembly": "JointAsm", "mate": "ArmRev"},
                {"op": "add_mate", "assembly": "JointAsm", "name": "ArmRev", "type": "revolute",
                 "a": {"instance": "BaseInst", "position": [0, 0, 4.3]},
                 "b": {"instance": "ArmInst", "position": [0, 0, 0.0]}},
            ]})
            mrc_cust = query_mrc(mcp)
            assert mrc_cust["status"] == "passed" and mrc_cust["errorCount"] == 0 and mrc_cust["warningCount"] == 0, (
                f"Expected PrintedBossPivot clean pass, got: {mrc_cust['issues']}"
            )

            # remove_joint_type makes PrintedBossPivot unknown again
            mcp.call("cad_apply", {"ops": [{"op": "remove_joint_type", "name": "PrintedBossPivot"}]})
            assert "unknown_joint_type" in diag_codes(query_mrc(mcp))
            print("3. Custom reusable jointType (add_joint_type / remove_joint_type) verified.")

            # 4. Built-in print_in_place & inline custom flexure pivot
            mcp.call("cad_apply", {"ops": [
                {"op": "add_mech_connection", "assembly": "JointAsm", "name": "ArmJoint", "kind": "revolute_joint",
                 "mate": "ArmRev", "pivot": "print_in_place", "drive": "passive",
                 "a": {"instance": "BaseInst", "interface": "PivotBase"},
                 "b": {"instance": "ArmInst", "interface": "PivotArm"}},
            ]})
            mrc_pip = query_mrc(mcp)
            assert mrc_pip["status"] == "passed" and mrc_pip["errorCount"] == 0 and mrc_pip["warningCount"] == 0, mrc_pip["issues"]

            mcp.call("cad_apply", {"ops": [
                {"op": "add_mech_connection", "assembly": "JointAsm", "name": "ArmJoint", "kind": "revolute_joint",
                 "mate": "ArmRev", "pivot": "custom", "radial": "flexure", "allowZeroGap": True,
                 "retention": "flexure", "shear": "exempt", "drive": "passive", "bomHardware": [],
                 "a": {"instance": "BaseInst", "interface": "PivotBase"},
                 "b": {"instance": "ArmInst", "interface": "PivotArm"}},
            ]})
            mrc_flex = query_mrc(mcp)
            assert mrc_flex["status"] == "passed" and mrc_flex["errorCount"] == 0 and mrc_flex["warningCount"] == 0, mrc_flex["issues"]
            print("4. Built-in print_in_place and inline custom flexure pivot verified.")

            # 5. Restore bearing_pivot, verify enriched MRC report fields, & capture visual MRC panel screenshots
            mcp.call("cad_apply", {"ops": [
                {"op": "add_mech_connection", "assembly": "JointAsm", "name": "ArmJoint", "kind": "revolute_joint",
                 "mate": "ArmRev", "pivot": "bearing_pivot", "bearingMpn": "F693ZZ", "bearingCount": 2,
                 "boreDiaMm": 8.0, "retention": "nyloc_nut", "drive": "passive",
                 "a": {"instance": "BaseInst", "interface": "PivotBase"},
                 "b": {"instance": "ArmInst", "interface": "PivotArm"}},
                {"op": "open_mrc", "open": True, "filter": "connections", "select": "ArmJoint"},
            ]})
            mrc_full = query_mrc(mcp)
            assert "rules" in mrc_full and "jointTypes" in mrc_full and "graph" in mrc_full, mrc_full.keys()
            assert len(mrc_full["jointTypes"]) >= 7, len(mrc_full["jointTypes"])
            assert len(mrc_full["graph"]["nodes"]) >= 2 and len(mrc_full["graph"]["edges"]) >= 1, mrc_full["graph"]
            assert any("gapMm" in c and c.get("pivot") == "bearing_pivot" for c in mrc_full["connections"]), mrc_full["connections"]
            mcp.call("cad_screenshot", {"out": str(SCREENSHOT_OUT), "ui": True})
            assert SCREENSHOT_OUT.exists() and SCREENSHOT_OUT.stat().st_size > 10000

            joints_shot = ROOT / "workdir/mrc-viz-joints.png"
            mcp.call("cad_apply", {"ops": [{"op": "open_mrc", "open": True, "filter": "joints", "select": "clevis_pin"}]})
            mcp.call("cad_screenshot", {"out": str(joints_shot), "ui": True})
            assert joints_shot.exists() and joints_shot.stat().st_size > 10000

            rules_shot = ROOT / "workdir/mrc-viz-rules.png"
            mcp.call("cad_apply", {"ops": [{"op": "open_mrc", "open": True, "filter": "rules", "select": 2}]})
            mcp.call("cad_screenshot", {"out": str(rules_shot), "ui": True})
            assert rules_shot.exists() and rules_shot.stat().st_size > 10000

            print(f"5. Visual MRC panel screenshots captured: {SCREENSHOT_OUT}, {joints_shot}, {rules_shot}")
            print("ALL ROTATING-JOINT MRC TESTS PASSED")
        finally:
            if mcp is not None:
                mcp.close()
            if app is not None:
                app.kill()
                app.wait(timeout=5)
            server.kill()
            server.wait(timeout=5)


if __name__ == "__main__":
    run()
