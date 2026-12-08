#!/usr/bin/env python3
"""Stress test for PuppyCAD Electrical, Circuit, 2D/3D PCB & 3D Assembly workflows.

Builds a complete ESP32-S3 controller board featuring:
  - USB-C port with CC1/CC2 5.1k resistors & USBLC6 ESD protection (charging + USB D+/D-)
  - 1S Li-Ion battery JST-PH connector with DW01A BMS protection + TP4056 charger
  - AMS1117-3.3 LDO regulator + bypass/bulk capacitors + status LED
  - ESP32-S3-WROOM-1 module (USB D+/D-, charger STAT, EN reset, UART TX/RX/DIR, LED)
  - SN74LVC2G241 half-duplex UART transceiver + 4-pin debug header + 3-pin serial servo header
  - Backside GND copper zone, full 2-layer auto-routing, DRC=0 & unrouted=0 validation,
    .net / .net.json / .kicad_pcb exports, 3D PCB views, and 3D enclosure tray Assembly + STEP export.
"""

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


def wait_for_x11(server: subprocess.Popen, display: str, auth: Path) -> None:
    import ctypes as C

    os.environ["DISPLAY"] = display
    os.environ["XAUTHORITY"] = str(auth)
    xlib = C.CDLL("libX11.so.6")
    xlib.XOpenDisplay.restype = C.c_void_p
    xlib.XOpenDisplay.argtypes = [C.c_char_p]
    xlib.XCloseDisplay.argtypes = [C.c_void_p]
    for _ in range(100):
        dpy = xlib.XOpenDisplay(display.encode())
        if dpy:
            xlib.XCloseDisplay(dpy)
            return
        if server.poll() is not None:
            err = server.stderr.read().decode(errors="replace")
            raise RuntimeError(f"Xvfb exited early: {err}")
        time.sleep(0.05)
    raise RuntimeError("Timed out waiting for Xvfb display")


class McpClient:
    def __init__(self, cmd: list[str], env: dict[str, str]):
        self.proc = subprocess.Popen(
            cmd,
            env=env,
            stdin=subprocess.PIPE,
            stdout=subprocess.PIPE,
            stderr=subprocess.PIPE,
            text=True,
        )
        self.next_id = 1
        self.request("initialize", {"protocolVersion": "2024-11-05", "capabilities": {}, "clientInfo": {"name": "esp32-stress", "version": "1.0"}})

    def request(self, method: str, params: dict) -> dict:
        msg = {"jsonrpc": "2.0", "id": self.next_id, "method": method, "params": params}
        self.next_id += 1
        self.proc.stdin.write(json.dumps(msg) + "\n")
        self.proc.stdin.flush()
        while True:
            line = self.proc.stdout.readline()
            if not line:
                raise RuntimeError(f"MCP EOF stderr={self.proc.stderr.read()}")
            line = line.strip()
            if not line:
                continue
            resp = json.loads(line)
            if resp.get("id") == msg["id"]:
                return resp

    def call(self, name: str, arguments: dict) -> dict:
        resp = self.request("tools/call", {"name": name, "arguments": arguments})
        assert "error" not in resp, resp
        return json.loads(resp["result"]["content"][0]["text"])

    def close(self) -> None:
        if self.proc.poll() is None:
            self.proc.terminate()
            try:
                self.proc.wait(timeout=3)
            except subprocess.TimeoutExpired:
                self.proc.kill()


def pins(*specs: tuple[str, str, str]) -> list[dict]:
    return [{"number": str(n), "name": nm, "role": rl} for n, nm, rl in specs]


def run() -> None:
    if not os.access(PUPPYCAD, os.X_OK):
        raise SystemExit(f"Missing built binary: {PUPPYCAD}")
    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    if not os.access(xvfb, os.X_OK):
        raise SystemExit("Headless stress test requires Xvfb.")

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
        doc_path = ROOT / "workdir/esp32-servo-controller.pcad"
        if doc_path.exists():
            doc_path.unlink()

        app = None
        mcp = None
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
                if app.poll() is not None:
                    raise RuntimeError(f"GUI exited early: {app.stderr.read().decode()}")
                time.sleep(0.05)
            else:
                raise RuntimeError("Timed out waiting for PuppyCAD live socket")

            mcp = McpClient([str(PUPPYCAD), "--mcp", "--socket", sock_path], env)

            # 1. Net Classes + 21 Components + Signal/Power Nets
            ops: list[dict] = [
                {"op": "add_net_class", "name": "Power", "minimumWidth": 0.55, "clearance": 0.25},
                {"op": "add_net_class", "name": "USB_Diff", "minimumWidth": 0.3, "clearance": 0.25},
                {"op": "add_net_class", "name": "Signal", "minimumWidth": 0.3, "clearance": 0.25},
                # USB-C port + CC pull-downs + ESD protection
                {
                    "op": "add_component", "reference": "J1", "value": "USB-C-16P", "footprint": "USB_C",
                    "description": "USB Type-C Receptacle (Charging + USB Data)",
                    "pins": pins(
                        ("1", "GND", "power_out"), ("2", "VBUS", "power_out"),
                        ("3", "CC1", "bidirectional"), ("4", "DP", "bidirectional"),
                        ("5", "DM", "bidirectional"), ("6", "CC2", "bidirectional"),
                        ("7", "VBUS2", "power_in"), ("8", "GND2", "power_in"),
                    ),
                },
                {"op": "add_component", "reference": "R1", "value": "5.1k", "footprint": "0603", "description": "USB-C CC1 pull-down", "pins": pins(("1", "CC1", "passive"), ("2", "GND", "passive"))},
                {"op": "add_component", "reference": "R2", "value": "5.1k", "footprint": "0603", "description": "USB-C CC2 pull-down", "pins": pins(("1", "CC2", "passive"), ("2", "GND", "passive"))},
                {
                    "op": "add_component", "reference": "D1", "value": "USBLC6-2SC6", "footprint": "SOT-23-6",
                    "description": "USB 2.0 ESD transient suppressor",
                    "pins": pins(
                        ("1", "IO1_DP", "bidirectional"), ("2", "GND", "power_in"),
                        ("3", "IO2_DM", "bidirectional"), ("4", "IO2_B", "bidirectional"),
                        ("5", "VBUS", "power_in"), ("6", "IO1_B", "bidirectional"),
                    ),
                },
                # Li-Ion 1S Battery + BMS (DW01A + FS8205A Dual FET) + TP4056 Charger
                {"op": "add_component", "reference": "J2", "value": "Li-Ion 1S", "footprint": "JST_PH_2", "description": "3.7V Li-Ion battery JST-PH", "pins": pins(("1", "VBAT", "power_in"), ("2", "BATT_NEG", "passive"))},
                {
                    "op": "add_component", "reference": "Q1", "value": "FS8205A", "footprint": "SOT-23-6",
                    "description": "Dual N-Ch BMS Protection MOSFET",
                    "pins": pins(
                        ("1", "D12", "passive"), ("2", "S1_BATN", "passive"), ("3", "S2_GND", "power_in"),
                        ("4", "G1_OD", "input"), ("5", "G2_OC", "input"), ("6", "D12_B", "passive"),
                    ),
                },
                {
                    "op": "add_component", "reference": "U2", "value": "TP4056", "footprint": "SOIC-8",
                    "description": "1A Standalone Linear Li-Ion Battery Charger",
                    "pins": pins(
                        ("1", "TEMP", "input"), ("2", "PROG", "passive"), ("3", "GND", "power_in"), ("4", "VCC", "power_in"),
                        ("5", "BAT", "power_out"), ("6", "STDBY", "open_collector"), ("7", "CHRG", "open_collector"), ("8", "CE", "input"),
                    ),
                },
                {"op": "add_component", "reference": "R3", "value": "1.2k", "footprint": "0603", "description": "TP4056 1A PROG resistor", "pins": pins(("1", "PROG", "passive"), ("2", "GND", "passive"))},
                {
                    "op": "add_component", "reference": "U3", "value": "DW01A-BMS", "footprint": "SOT-23-6",
                    "description": "Li-Ion One-Cell BMS Protection IC",
                    "pins": pins(
                        ("1", "OD", "output"), ("2", "CS", "input"), ("3", "OC", "output"),
                        ("4", "TD", "input"), ("5", "VCC", "power_in"), ("6", "GND", "power_in"),
                    ),
                },
                # Power Regulation & Bulk Capacitors
                {"op": "add_component", "reference": "U4", "value": "AMS1117-3.3", "footprint": "SOT-223", "description": "3.3V 1A LDO Regulator", "pins": pins(("1", "GND", "power_in"), ("2", "VOUT", "power_out"), ("3", "VIN", "power_in"), ("4", "TAB", "power_in"))},
                {"op": "add_component", "reference": "C1", "value": "10uF", "footprint": "0805", "description": "VBUS decoupling", "pins": pins(("1", "VBUS", "passive"), ("2", "GND", "passive"))},
                {"op": "add_component", "reference": "C2", "value": "10uF", "footprint": "0805", "description": "VBAT bulk capacitor", "pins": pins(("1", "VBAT", "passive"), ("2", "GND", "passive"))},
                {"op": "add_component", "reference": "C3", "value": "10uF", "footprint": "0805", "description": "3V3 LDO output cap", "pins": pins(("1", "3V3", "passive"), ("2", "GND", "passive"))},
                {"op": "add_component", "reference": "C4", "value": "100nF", "footprint": "0603", "description": "ESP32 3V3 bypass", "pins": pins(("1", "3V3", "passive"), ("2", "GND", "passive"))},
                # ESP32-S3-WROOM-1 Wireless MCU + Reset RC + Status LED
                {
                    "op": "add_component", "reference": "U1", "value": "ESP32-S3-WROOM-1", "footprint": "ESP32-WROOM",
                    "description": "Dual-core MCU + Wi-Fi/BLE module",
                    "pins": pins(
                        ("1", "GND", "power_in"), ("2", "3V3", "power_in"), ("3", "EN", "input"),
                        ("4", "IO4_CHRG", "input"), ("5", "IO5_STDBY", "input"), ("6", "IO6_LED", "output"), ("7", "IO7_BMST", "output"),
                        ("8", "IO16_DIR", "output"), ("9", "IO17_TX", "output"), ("10", "IO18_RX", "input"),
                        ("11", "IO19_DM", "bidirectional"), ("12", "IO20_DP", "bidirectional"), ("13", "3V3_B", "power_in"), ("14", "GND_B", "power_in"),
                    ),
                },
                {"op": "add_component", "reference": "R4", "value": "10k", "footprint": "0603", "description": "ESP32 EN pull-up", "pins": pins(("1", "3V3", "passive"), ("2", "EN", "passive"))},
                {"op": "add_component", "reference": "C5", "value": "100nF", "footprint": "0603", "description": "ESP32 EN RC delay", "pins": pins(("1", "EN", "passive"), ("2", "GND", "passive"))},
                {"op": "add_component", "reference": "R5", "value": "330R", "footprint": "0603", "description": "LED current limit", "pins": pins(("1", "IN", "passive"), ("2", "OUT", "passive"))},
                {"op": "add_component", "reference": "LED1", "value": "Green", "footprint": "0603_LED", "description": "Status LED", "pins": pins(("1", "A", "passive"), ("2", "K", "passive"))},
                # UART Half-Duplex Serial Servo Driver + Headers
                {
                    "op": "add_component", "reference": "U5", "value": "SN74LVC2G241", "footprint": "SOIC-8",
                    "description": "Half-duplex UART TTL Serial Servo Transceiver",
                    "pins": pins(
                        ("1", "1OE_DIR", "input"), ("2", "1A_TX", "input"), ("3", "2Y_RX", "output"), ("4", "GND", "power_in"),
                        ("5", "2A_BUS", "input"), ("6", "1Y_BUS", "bidirectional"), ("7", "2OE_RX", "input"), ("8", "VCC", "power_in"),
                    ),
                },
                {"op": "add_component", "reference": "R6", "value": "10k", "footprint": "0603", "description": "Servo DATA pull-up", "pins": pins(("1", "3V3", "passive"), ("2", "DATA", "passive"))},
                {"op": "add_component", "reference": "J3", "value": "UART_DBG", "footprint": "PinHeader_1x04", "description": "UART Debug Header", "pins": pins(("1", "3V3", "power_in"), ("2", "GND", "power_in"), ("3", "TX", "bidirectional"), ("4", "RX", "bidirectional"))},
                {"op": "add_component", "reference": "J4", "value": "SERVO_BUS", "footprint": "PinHeader_1x03", "description": "3-Pin Serial Servo Port", "pins": pins(("1", "VBAT", "power_in"), ("2", "GND", "power_in"), ("3", "DATA", "bidirectional"))},
            ]

            nets = [
                ("GND", "Power", ["J1.1", "J1.8", "R1.2", "R2.2", "D1.2", "Q1.3", "U2.3", "U2.1", "R3.2", "U3.6", "U4.1", "C1.2", "C2.2", "C3.2", "C4.2", "U1.1", "U1.14", "C5.2", "LED1.2", "U5.4", "U5.7", "J3.2", "J4.2"]),
                ("VBUS", "Power", ["J1.2", "J1.7", "D1.5", "U2.4", "U2.8", "C1.1"]),
                ("VBAT", "Power", ["U2.5", "J2.1", "U3.5", "U4.3", "C2.1", "J4.1"]),
                ("BATT_NEG", "Power", ["J2.2", "Q1.2", "U3.2"]),
                ("BMS_DRAIN", "Signal", ["Q1.1", "Q1.6"]),
                ("3V3", "Power", ["U4.2", "U4.4", "C3.1", "C4.1", "U1.2", "U1.13", "R4.1", "U5.8", "R6.1", "J3.1"]),
                ("USB_CC1", "Signal", ["J1.3", "R1.1"]),
                ("USB_CC2", "Signal", ["J1.6", "R2.1"]),
                ("USB_DP", "USB_Diff", ["J1.4", "D1.1", "D1.6", "U1.12"]),
                ("USB_DM", "USB_Diff", ["J1.5", "D1.3", "D1.4", "U1.11"]),
                ("TP_PROG", "Signal", ["U2.2", "R3.1"]),
                ("CHRG_STAT", "Signal", ["U2.7", "U1.4"]),
                ("STDBY_STAT", "Signal", ["U2.6", "U1.5"]),
                ("BMS_CTRL", "Signal", ["U1.7", "U3.4"]),
                ("BMS_OD", "Signal", ["U3.1", "Q1.4"]),
                ("BMS_OC", "Signal", ["U3.3", "Q1.5"]),
                ("ESP_EN", "Signal", ["R4.2", "C5.1", "U1.3"]),
                ("STAT_LED_IO", "Signal", ["U1.6", "R5.1"]),
                ("STAT_LED_A", "Signal", ["R5.2", "LED1.1"]),
                ("UART_TX", "Signal", ["U1.9", "U5.2", "J3.3"]),
                ("UART_RX", "Signal", ["U1.10", "U5.3", "J3.4"]),
                ("SERVO_DIR", "Signal", ["U1.8", "U5.1"]),
                ("SERVO_DATA", "Signal", ["U5.6", "U5.5", "R6.2", "J4.3"]),
            ]
            for name, ncls, eps in nets:
                ops.append({"op": "add_net", "name": name, "class": ncls, "endpoints": eps})

            ap1 = mcp.call("cad_apply", {"ops": ops})
            assert ap1["ok"] and ap1["applied"] == len(ops), ap1

            # 2. Verify zero-error, zero-warning ERC!
            q_net = mcp.call("cad_query", {"include_netlist": True})
            erc = q_net["erc"]
            assert erc["componentCount"] == 23, erc
            assert erc["errorCount"] == 0 and erc["warningCount"] == 0, erc

            # Netlist diagram screenshot
            mcp.call("cad_apply", {"ops": [{"op": "open_netlist", "open": True, "tab": "nets"}]})
            mcp.call("cad_screenshot", {"out": str(ROOT / "workdir/esp32-netlist.png")})
            mcp.call("cad_apply", {"ops": [{"op": "open_netlist", "open": False}]})

            # 3. Circuit / Schematic auto-generation + screenshot
            ap_sch = mcp.call("cad_apply", {
                "ops": [
                    {"op": "generate_schematic", "name": "ESP32 Servo Controller"},
                    {"op": "open_schematic", "open": True, "fit": True},
                ],
            })
            assert ap_sch["ok"], ap_sch
            mcp.call("cad_screenshot", {"out": str(ROOT / "workdir/esp32-circuit.png")})
            mcp.call("cad_apply", {"ops": [{"op": "open_schematic", "open": False}]})

            # 4. 2-Layer PCB Layout (96 x 64 mm) + GND Zone + Upgraded Auto-Router
            pcb_ops = [
                {
                    "op": "generate_pcb",
                    "name": "ESP32 Servo Controller PCB",
                    "width": 96,
                    "height": 64,
                    "thickness": 1.6,
                    "clearance": 0.25,
                    "autoRoute": False,
                },
                # ESP32-S3 top-center (antenna faces top edge y=64)
                {"op": "place_footprint", "component": "U1", "at": [48, 48], "rotation": 0},
                {"op": "place_footprint", "component": "R4", "at": [30, 52], "rotation": 0},
                {"op": "place_footprint", "component": "C5", "at": [30, 47], "rotation": 0},
                {"op": "place_footprint", "component": "C4", "at": [30, 42], "rotation": 0},
                {"op": "place_footprint", "component": "R5", "at": [67, 52], "rotation": 0},
                {"op": "place_footprint", "component": "LED1", "at": [67, 47], "rotation": 0},
                # USB-C port left edge (rot=90 so opening faces -X) + ESD + CC resistors
                {"op": "place_footprint", "component": "J1", "at": [9, 34], "rotation": 90},
                {"op": "place_footprint", "component": "D1", "at": [20, 34], "rotation": 0},
                {"op": "place_footprint", "component": "R1", "at": [18, 25], "rotation": 0},
                {"op": "place_footprint", "component": "R2", "at": [23, 25], "rotation": 0},
                {"op": "place_footprint", "component": "U4", "at": [28, 34], "rotation": 0},
                {"op": "place_footprint", "component": "C3", "at": [28, 24], "rotation": 0},
                # Li-Ion BMS + TP4056 bottom-left/center
                {"op": "place_footprint", "component": "J2", "at": [14, 11], "rotation": 0},
                {"op": "place_footprint", "component": "Q1", "at": [23, 12], "rotation": 0},
                {"op": "place_footprint", "component": "U3", "at": [33, 12], "rotation": 0},
                {"op": "place_footprint", "component": "C1", "at": [38, 24], "rotation": 0},
                {"op": "place_footprint", "component": "U2", "at": [47, 17], "rotation": 0},
                {"op": "place_footprint", "component": "R3", "at": [47, 9], "rotation": 0},
                {"op": "place_footprint", "component": "C2", "at": [57, 15], "rotation": 0},
                # Serial Servo Transceiver + UART Debug + Servo Bus Headers (right edge)
                {"op": "place_footprint", "component": "U5", "at": [69, 28], "rotation": 0},
                {"op": "place_footprint", "component": "R6", "at": [69, 17], "rotation": 0},
                {"op": "place_footprint", "component": "J3", "at": [83, 44], "rotation": 0},
                {"op": "place_footprint", "component": "J4", "at": [83, 20], "rotation": 0},
                # B.Cu Ground Pour + Full Auto-Route!
                {"op": "add_copper_zone", "net": "GND", "layer": "B.Cu"},
                {"op": "auto_route_pcb"},
                {"op": "open_pcb", "open": True, "view": "2d", "layer": "F.Cu", "fit": True},
            ]
            ap_pcb = mcp.call("cad_apply", {"save": True, "ops": pcb_ops})
            assert ap_pcb["ok"] and ap_pcb["applied"] == len(pcb_ops), ap_pcb

            q_pcb = mcp.call("cad_query", {"include_pcb": True})
            drc = q_pcb["drc"]
            print("ESP32 PCB DRC:", json.dumps(drc))
            mcp.call("cad_screenshot", {"out": str(ROOT / "workdir/esp32-pcb-2d.png")})
            assert drc["placementCount"] == 23, drc
            assert drc["unroutedCount"] == 0, f"Unrouted nets remaining: {drc}"
            assert drc["errorCount"] == 0, f"DRC errors: {drc}"

            # 4b. Focus component & net in 2D PCB viewer
            q_net = mcp.call("cad_query", {"include_netlist": True})
            u1_comp = next(c for c in q_net["netlist"]["components"] if c["reference"] == "U1")
            net_3v3 = next(n for n in q_net["netlist"]["nets"] if n["name"] == "3V3")
            ap_f2d = mcp.call("cad_apply", {"ops": [{"op": "focus_pcb_item", "component": "U1"}]})
            assert ap_f2d["ok"], ap_f2d
            q_f2d = mcp.call("cad_query", {"include_pcb": True})
            assert q_f2d.get("selectedComponentId") == u1_comp["id"], q_f2d
            mcp.call("cad_screenshot", {"out": str(ROOT / "workdir/esp32-pcb-2d-focus-u1.png")})
            ap_fn2d = mcp.call("cad_apply", {"ops": [{"op": "focus_pcb_item", "net": "3V3"}]})
            assert ap_fn2d["ok"], ap_fn2d
            q_fn2d = mcp.call("cad_query", {"include_pcb": True})
            assert q_fn2d.get("selectedNetId") == net_3v3["id"], q_fn2d

            # 5. Export .net, .net.json, .kicad_pcb
            net_out = ROOT / "workdir/esp32-servo.net"
            njson_out = ROOT / "workdir/esp32-servo.net.json"
            kicad_out = ROOT / "workdir/esp32-servo.kicad_pcb"
            for out_f in (net_out, njson_out, kicad_out):
                res = mcp.call("cad_export", {"output": str(out_f), "mode": "export"})
                assert res["ok"] and out_f.exists() and out_f.stat().st_size > 200, (out_f, res)
            kicad_txt = kicad_out.read_text()
            for token in ("(kicad_pcb", "ESP32-WROOM", "USB_C", "JST_PH_2", "SOT-23-6", "(segment", "(via", "(zone"):
                assert token in kicad_txt, f"Missing {token} in KiCad export"

            # 6. 3D PCB View screenshots (iso, focused component, hovered component & bottom)
            import ctypes as C
            xlib_h = C.CDLL("libX11.so.6")
            xtst_h = C.CDLL("libXtst.so.6")
            xlib_h.XOpenDisplay.restype = C.c_void_p
            xlib_h.XOpenDisplay.argtypes = [C.c_char_p]
            xlib_h.XCloseDisplay.argtypes = [C.c_void_p]
            xlib_h.XFlush.argtypes = [C.c_void_p]
            xlib_h.XDefaultRootWindow.restype = C.c_ulong
            xlib_h.XDefaultRootWindow.argtypes = [C.c_void_p]
            xlib_h.XQueryTree.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(C.c_ulong), C.POINTER(C.c_ulong), C.POINTER(C.POINTER(C.c_ulong)), C.POINTER(C.c_uint)]
            xlib_h.XFree.argtypes = [C.c_void_p]
            xlib_h.XGetGeometry.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(C.c_ulong), C.POINTER(C.c_int), C.POINTER(C.c_int), C.POINTER(C.c_uint), C.POINTER(C.c_uint), C.POINTER(C.c_uint), C.POINTER(C.c_uint)]
            xlib_h.XTranslateCoordinates.argtypes = [C.c_void_p, C.c_ulong, C.c_ulong, C.c_int, C.c_int, C.POINTER(C.c_int), C.POINTER(C.c_int), C.POINTER(C.c_ulong)]
            xtst_h.XTestFakeMotionEvent.argtypes = [C.c_void_p, C.c_int, C.c_int, C.c_int, C.c_ulong]
            xtst_h.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
            dpy_h = xlib_h.XOpenDisplay(display.encode())

            def window_origin() -> tuple[int, int]:
                root_w = xlib_h.XDefaultRootWindow(dpy_h)
                r_ret, p_ret, ch_ptr, n_ret = C.c_ulong(), C.c_ulong(), C.POINTER(C.c_ulong)(), C.c_uint()
                if not xlib_h.XQueryTree(dpy_h, root_w, C.byref(r_ret), C.byref(p_ret), C.byref(ch_ptr), C.byref(n_ret)):
                    return (0, 0)
                best = (0, 0, 0)
                try:
                    for idx in range(n_ret.value):
                        cw = ch_ptr[idx]
                        gr, gx, gy, gw, gh, gbw, gd = C.c_ulong(), C.c_int(), C.c_int(), C.c_uint(), C.c_uint(), C.c_uint(), C.c_uint()
                        if xlib_h.XGetGeometry(dpy_h, cw, C.byref(gr), C.byref(gx), C.byref(gy), C.byref(gw), C.byref(gh), C.byref(gbw), C.byref(gd)):
                            area = gw.value * gh.value
                            if area > best[0]:
                                tx, ty, ch_ret = C.c_int(), C.c_int(), C.c_ulong()
                                if xlib_h.XTranslateCoordinates(dpy_h, cw, root_w, 0, 0, C.byref(tx), C.byref(ty), C.byref(ch_ret)):
                                    best = (area, tx.value, ty.value)
                finally:
                    if ch_ptr:
                        xlib_h.XFree(ch_ptr)
                return (best[1], best[2])

            def move_local(lx: int, ly: int) -> None:
                wx, wy = window_origin()
                xtst_h.XTestFakeMotionEvent(dpy_h, -1, wx + lx, wy + ly, 0)
                xlib_h.XFlush(dpy_h)

            def click_local(lx: int, ly: int) -> None:
                move_local(lx, ly)
                time.sleep(0.05)
                xtst_h.XTestFakeButtonEvent(dpy_h, 1, 1, 0); xlib_h.XFlush(dpy_h); time.sleep(0.05)
                xtst_h.XTestFakeButtonEvent(dpy_h, 1, 0, 0); xlib_h.XFlush(dpy_h); time.sleep(0.1)

            mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "open": True, "view": "3d", "preset": "iso"}]})
            mcp.call("cad_screenshot", {"out": str(ROOT / "workdir/esp32-pcb-3d-iso.png")})
            ap_f3d = mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "open": True, "view": "3d", "preset": "iso", "focusComponent": "U1"}]})
            assert ap_f3d["ok"], ap_f3d
            q_f3d = mcp.call("cad_query", {"include_pcb": True})
            assert q_f3d.get("selectedComponentId") == u1_comp["id"], q_f3d
            mcp.call("cad_screenshot", {"out": str(ROOT / "workdir/esp32-pcb-3d-focus-u1.png")})
            # Clear selection via background click (inside 3D canvas sky), then hover U1 at window-local center
            click_local(310, 160)
            q_clr3d = mcp.call("cad_query", {"include_pcb": True})
            assert q_clr3d.get("selectedComponentId") is None, q_clr3d
            move_local(476, 336); time.sleep(0.05)
            move_local(480, 340); time.sleep(0.15)
            hov_3d = ROOT / "workdir/esp32-pcb-3d-hover-u1.png"
            mcp.call("cad_screenshot", {"out": str(hov_3d)})
            assert hov_3d.exists() and hov_3d.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "open": True, "view": "3d", "preset": "bottom"}]})
            bot_img_path = ROOT / "workdir/esp32-pcb-3d-bottom.png"
            mcp.call("cad_screenshot", {"out": str(bot_img_path)})

            # Verify bottom-side diagonal trace hover & click-pick do not get stolen by top-side components or diagonal AABBs
            from PIL import Image
            with Image.open(bot_img_path) as bim:
                brgb = bim.convert("RGB")
                def find_bcu_pixel(x0, y0, x1, y1):
                    for sy in range(y0, y1):
                        for sx in range(x0, x1):
                            r, g, b = brgb.getpixel((sx, sy))
                            if b > 175 and r < 110 and g > 120:
                                return (sx, sy)
                    raise AssertionError(f"No B.Cu trace pixel found in {(x0, y0, x1, y1)}")

                def count_gold_highlight(path):
                    with Image.open(path) as im:
                        rgb = im.convert("RGB")
                        return sum(
                            1 for sy in range(130, 460) for sx in range(280, 660)
                            if (p := rgb.getpixel((sx, sy)))[0] > 190 and p[1] > 130 and p[2] < 100
                        )

                diag1 = find_bcu_pixel(550, 260, 600, 305)
                diag2 = find_bcu_pixel(445, 330, 480, 365)
                base_gold = count_gold_highlight(bot_img_path)

                # Empty board space inside diag1's AABB should NOT highlight any trace
                empty_pt = (diag1[0] - 12, diag1[1] - 12)
                assert brgb.getpixel(empty_pt)[2] < 150, (empty_pt, brgb.getpixel(empty_pt))
                move_local(empty_pt[0] - 2, empty_pt[1] - 2); time.sleep(0.05)
                move_local(*empty_pt); time.sleep(0.15)
                empty_shot = ROOT / "workdir/esp32-pcb-3d-bottom-hover-empty.png"
                mcp.call("cad_screenshot", {"out": str(empty_shot)})
                assert count_gold_highlight(empty_shot) <= base_gold + 5, (base_gold, count_gold_highlight(empty_shot))

                # Hover & click first diagonal B.Cu trace
                move_local(diag1[0] - 2, diag1[1] - 2); time.sleep(0.05)
                move_local(*diag1); time.sleep(0.15)
                diag1_shot = ROOT / "workdir/esp32-pcb-3d-bottom-hover-diag1.png"
                mcp.call("cad_screenshot", {"out": str(diag1_shot)})
                assert count_gold_highlight(diag1_shot) > base_gold + 40, (base_gold, count_gold_highlight(diag1_shot))
                click_local(*diag1)
                q_d1 = mcp.call("cad_query", {"include_pcb": True})
                assert q_d1.get("selectedComponentId") is None, q_d1

                # Hover & click second diagonal B.Cu trace (underneath top-side U1)
                move_local(diag2[0] - 2, diag2[1] - 2); time.sleep(0.05)
                move_local(*diag2); time.sleep(0.15)
                diag2_shot = ROOT / "workdir/esp32-pcb-3d-bottom-hover-diag2.png"
                mcp.call("cad_screenshot", {"out": str(diag2_shot)})
                assert count_gold_highlight(diag2_shot) > base_gold + 40, (base_gold, count_gold_highlight(diag2_shot))
                click_local(*diag2)
                q_d2 = mcp.call("cad_query", {"include_pcb": True})
                assert q_d2.get("selectedComponentId") is None, q_d2

                # Tilt bottom view slightly and hover a trace
                click_local(310, 160)
                wx, wy = window_origin()
                xtst_h.XTestFakeMotionEvent(dpy_h, -1, wx + 480, wy + 300, 0); xlib_h.XFlush(dpy_h); time.sleep(0.05)
                xtst_h.XTestFakeButtonEvent(dpy_h, 3, 1, 0); xlib_h.XFlush(dpy_h); time.sleep(0.05)
                xtst_h.XTestFakeMotionEvent(dpy_h, -1, wx + 510, wy + 275, 0); xlib_h.XFlush(dpy_h); time.sleep(0.05)
                xtst_h.XTestFakeButtonEvent(dpy_h, 3, 0, 0); xlib_h.XFlush(dpy_h); time.sleep(0.12)
                tilt_base = ROOT / "workdir/esp32-pcb-3d-bottom-tilted.png"
                mcp.call("cad_screenshot", {"out": str(tilt_base)})
                tilt_base_gold = count_gold_highlight(tilt_base)
                with Image.open(tilt_base) as tim:
                    trgb = tim.convert("RGB")
                    tpt = None
                    for sy in range(250, 380):
                        for sx in range(420, 600):
                            r, g, b = trgb.getpixel((sx, sy))
                            if b > 175 and r < 110 and g > 120:
                                tpt = (sx, sy)
                                break
                        if tpt:
                            break
                    assert tpt is not None
                move_local(tpt[0] - 2, tpt[1] - 2); time.sleep(0.05)
                move_local(*tpt); time.sleep(0.15)
                tilt_hov = ROOT / "workdir/esp32-pcb-3d-bottom-tilted-hover.png"
                mcp.call("cad_screenshot", {"out": str(tilt_hov)})
                assert count_gold_highlight(tilt_hov) > tilt_base_gold + 40, (tilt_base_gold, count_gold_highlight(tilt_hov))

            # 6b. PCB Silkscreen Markings (add/update/remove, 3D F.Silk/B.Silk visibility, KiCad gr_text & binary roundtrip)
            silk_add = mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "add_pcb_text", "text": "ESP32-S3", "layer": "F.SilkS", "at": [48.0, 58.0], "size": 1.6, "align": "center"},
                    {"op": "add_pcb_text", "text": "BOT REV1", "layer": "B.SilkS", "at": [48.0, 32.0], "size": 1.8, "align": "center"},
                    {"op": "add_pcb_text", "text": "TEMP", "layer": "F.SilkS", "at": [10.0, 10.0], "size": 1.0},
                ],
            })
            assert silk_add["ok"] and silk_add["applied"] == 3, silk_add
            q_silk = mcp.call("cad_query", {"include_pcb": True})
            texts = q_silk["pcb"][0]["texts"]
            assert len(texts) == 3 and q_silk["drc"]["errorCount"] == 0, (len(texts), q_silk["drc"])
            temp_id = texts[2]["id"]
            first_id = texts[0]["id"]
            silk_mod = mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "update_pcb_text", "id": first_id, "text": "ESP32-S3 CTRL", "rotation": 0},
                    {"op": "remove_pcb_text", "id": temp_id},
                ],
            })
            assert silk_mod["ok"] and silk_mod["applied"] == 2, silk_mod
            q_silk2 = mcp.call("cad_query", {"include_pcb": True})
            assert len(q_silk2["pcb"][0]["texts"]) == 2 and q_silk2["pcb"][0]["texts"][0]["text"] == "ESP32-S3 CTRL"

            silk_kicad = tmp_dir / "silk-check.kicad_pcb"
            mcp.call("cad_export", {"input": str(doc_path), "output": str(silk_kicad)})
            ktext = silk_kicad.read_text()
            assert '(gr_text "ESP32-S3 CTRL"' in ktext and '(layer "F.SilkS")' in ktext, "Missing F.SilkS gr_text"
            assert '(gr_text "BOT REV1"' in ktext and '(layer "B.SilkS")' in ktext and "(justify mirror)" in ktext, "Missing B.SilkS mirrored gr_text"

            # Verify binary .pcad --dump preserves texts
            dump_res = subprocess.run([str(PUPPYCAD), "--dump", str(doc_path)], capture_output=True, text=True, check=True)
            dump_doc = json.loads(dump_res.stdout)
            assert len(dump_doc["electrical"]["boards"][0].get("texts", [])) == 2

            # Verify 3D F.Silk toggle changes rendered bright silkscreen pixels
            mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "view": "3d", "preset": "top", "visibleLayers": ["F.Cu", "F.Silk", "Board"]}]})
            shot_silk_on = ROOT / "workdir/esp32-pcb-3d-silk-on.png"
            mcp.call("cad_screenshot", {"out": str(shot_silk_on)})
            mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "view": "3d", "preset": "top", "visibleLayers": ["F.Cu", "Board"]}]})
            shot_silk_off = ROOT / "workdir/esp32-pcb-3d-silk-off.png"
            mcp.call("cad_screenshot", {"out": str(shot_silk_off)})
            if Image is not None:
                def count_silk_white(p: Path) -> int:
                    with Image.open(p) as im:
                        rgb = im.convert("RGB")
                        w, h = rgb.size
                        return sum(1 for y in range(76, max(77, h - 30)) for x in range(int(w * 0.22), max(int(w * 0.22) + 1, w - 10)) if min(rgb.getpixel((x, y))) > 215)
                assert count_silk_white(shot_silk_on) > count_silk_white(shot_silk_off) + 80
            mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "view": "3d", "visibleLayers": "all"}]})

            mcp.call("cad_apply", {"ops": [{"op": "open_pcb", "open": False}]})

            # 7. Sync PCB into Native 3D Part + Base Tray Assembly (4 mm standoffs) + STEP Export
            ap_asm = mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "create_part", "name": "ControllerTray", "color": "#4f5b66", "material": "aluminum", "open": True},
                    {"op": "add_sketch", "plane": "Top", "name": "TrayProfile"},
                    {"op": "add_rectangle", "sketch": "TrayProfile", "cx": 48, "cy": 32, "width": 104, "height": 72},
                    {"op": "extrude", "sketch": "TrayProfile", "profile": 1, "depth": 3.0, "endCondition": "blind"},
                    {"op": "create_assembly", "name": "ControllerAssembly", "open": True},
                    {"op": "insert_occurrence", "part": "ControllerTray", "name": "TrayOcc", "translation": [0, 0, -3.0]},
                ],
            })
            assert ap_asm["ok"] and ap_asm["applied"] == 6, ap_asm
            ap_sync = mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {"op": "sync_pcb_to_3d", "name": "ESP32Board3D", "assembly": "ControllerAssembly", "translation": [0, 0, 4.0], "open": "assembly"},
                ],
            })
            assert ap_sync["ok"] and ap_sync.get("lastCreatedId"), ap_sync
            m_gap = mcp.call("cad_measure", {"a": ap_sync["lastCreatedId"], "b": "TrayOcc"})
            assert m_gap["ok"] and abs(m_gap["minGapMm"] - 4.0) < 0.05, m_gap
            mcp.call("cad_screenshot", {"view": "iso", "fit": True, "out": str(ROOT / "workdir/esp32-pcb-assembly.png")})

            # Hover the synced PCB occurrence in Assembly view and verify traces remain visible over the face highlight
            move_local(475, 325)
            time.sleep(0.05)
            move_local(480, 330)
            time.sleep(0.2)
            hover_shot = ROOT / "workdir/esp32-asm-hover-test.png"
            mcp.call("cad_screenshot", {"out": str(hover_shot)})
            assert hover_shot.exists() and hover_shot.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"

            # Focus U1 directly inside ControllerAssembly (highlights & frames U1), then click-pick U1 via XTest
            ap_fasm = mcp.call("cad_apply", {"ops": [{"op": "focus_pcb_item", "component": "U1"}]})
            assert ap_fasm["ok"], ap_fasm
            q_fasm = mcp.call("cad_query", {"include_pcb": True})
            assert q_fasm.get("selectedComponentId") == u1_comp["id"], q_fasm
            mcp.call("cad_screenshot", {"out": str(ROOT / "workdir/esp32-asm-focus-u1.png")})
            # Click background to clear, hover U1 at window-local (480, 340) to verify 3D hover highlight, then click-pick U1
            click_local(310, 160)
            q_clrasm = mcp.call("cad_query", {"include_pcb": True})
            assert q_clrasm.get("selectedComponentId") is None, q_clrasm
            move_local(476, 336); time.sleep(0.05)
            move_local(480, 340); time.sleep(0.15)
            hov_asm = ROOT / "workdir/esp32-asm-hover-u1.png"
            mcp.call("cad_screenshot", {"out": str(hov_asm)})
            assert hov_asm.exists() and hov_asm.read_bytes()[:8] == b"\x89PNG\r\n\x1a\n"
            click_local(480, 340)
            xlib_h.XCloseDisplay(dpy_h)
            q_pick = mcp.call("cad_query", {"include_pcb": True})
            assert q_pick.get("selectedComponentId") == u1_comp["id"], q_pick

            step_out = ROOT / "workdir/esp32-controller-asm.step"
            exp_step = mcp.call("cad_export", {"output": str(step_out), "assembly": "ControllerAssembly", "mode": "export"})
            assert exp_step["ok"] and step_out.exists() and step_out.stat().st_size > 400, exp_step

            # 6. Verify unified BOM generation + external servo/battery hardware & CSV export
            ap_bom = mcp.call("cad_apply", {
                "save": True,
                "ops": [
                    {
                        "op": "set_bom_meta", "component": "U1", "manufacturer": "Espressif", "mpn": "ESP32-S3-WROOM-1-N8",
                        "supplier": "DigiKey", "supplier_sku": "1965-ESP32-S3-WROOM-1-N8-ND", "unit_cost": 3.80,
                    },
                    {
                        "op": "add_bom_item", "name": "Feetech STS3215 Smart Servo", "kind": "actuator", "category": "Smart Servo",
                        "quantity": 2, "references": "BUS-ID1, BUS-ID2", "manufacturer": "Feetech", "part_number": "STS3215-C018",
                        "supplier": "Waveshare", "supplier_sku": "WS-23770", "unit_cost": 19.99,
                    },
                ],
            })
            assert ap_bom["ok"], ap_bom
            q_bom = mcp.call("cad_query", {"include_bom": True, "assembly": "ControllerAssembly"})
            assert q_bom["ok"] and q_bom["bom"]["summary"]["actuatorLines"] == 1 and q_bom["bom"]["summary"]["pcbLines"] == 1, q_bom["bom"]
            bom_csv = ROOT / "workdir/esp32-servo-bom.csv"
            exp_bom = mcp.call("cad_export", {"output": str(bom_csv), "mode": "export"})
            assert exp_bom["ok"] and bom_csv.exists() and "STS3215-C018" in bom_csv.read_text(), exp_bom

            # Verify Design tree wheel scroll reaches the bottom of the panel (no dead footer void when unselected)
            dpy_s = xlib_h.XOpenDisplay(display.encode())
            xtst_h.XTestFakeMotionEvent(dpy_s, -1, 100, 300, 0)
            xlib_h.XFlush(dpy_s)
            time.sleep(0.05)
            for _ in range(25):
                xtst_h.XTestFakeButtonEvent(dpy_s, 5, 1, 0)
                xtst_h.XTestFakeButtonEvent(dpy_s, 5, 0, 0)
                xlib_h.XFlush(dpy_s)
                time.sleep(0.01)
            xlib_h.XCloseDisplay(dpy_s)
            time.sleep(0.15)
            tree_bot_shot = ROOT / "workdir/esp32-design-tree-bottom.png"
            mcp.call("cad_screenshot", {"out": str(tree_bot_shot)})
            if Image is not None:
                with Image.open(tree_bot_shot) as tim:
                    trgb = tim.convert("RGB")
                    tw, th = trgb.size
                    bot_text_px = sum(
                        1
                        for py in range(max(80, th - 100), max(81, th - 10))
                        for px in range(12, min(240, tw))
                        if max(trgb.getpixel((px, py))) > 110
                    )
                    assert bot_text_px > 40, f"Expected bottom Design tree rows to fill bottom of panel, got {bot_text_px} bright px"

            # Verify BOM view stays responsive under rapid pointer motion + wheel scrolling and reaches bottom
            dpy_b = xlib_h.XOpenDisplay(display.encode())
            # Click BOM toolbar pill (width=990 -> Assembly toolbar BOM pill at x in [688, 742], y=55)
            xtst_h.XTestFakeMotionEvent(dpy_b, -1, 715, 55, 0)
            xtst_h.XTestFakeButtonEvent(dpy_b, 1, 1, 0)
            xtst_h.XTestFakeButtonEvent(dpy_b, 1, 0, 0)
            xlib_h.XFlush(dpy_b)
            time.sleep(0.15)
            t_bom = time.monotonic()
            for step in range(120):
                xtst_h.XTestFakeMotionEvent(dpy_b, -1, 350 + (step % 40) * 8, 180 + (step % 25) * 8, 0)
            for _ in range(25):
                xtst_h.XTestFakeButtonEvent(dpy_b, 5, 1, 0)
                xtst_h.XTestFakeButtonEvent(dpy_b, 5, 0, 0)
            xlib_h.XFlush(dpy_b)
            probe_bom = subprocess.run([str(PUPPYCAD), "--live", "--socket", sock_path, "status"], env=env, text=True, capture_output=True, timeout=5)
            assert probe_bom.returncode == 0 and json.loads(probe_bom.stdout).get("ok"), probe_bom.stdout
            bom_dt = time.monotonic() - t_bom
            assert bom_dt < 1.0, f"BOM hover+scroll burst took too long: {bom_dt:.3f}s"
            xlib_h.XCloseDisplay(dpy_b)

            print("ESP32 USB-C + Li-Ion BMS + UART Serial Servo stress test PASSED!")
            print(f"  ERC: {erc['componentCount']} components, {erc['pinCount']} pins, {erc['netCount']} nets, errors={erc['errorCount']}, warnings={erc['warningCount']}")
            print(f"  PCB DRC: {drc['trackCount']} tracks, {drc['viaCount']} vias, {drc['holeCount']} holes, {drc['zoneCount']} zones, unrouted={drc['unroutedCount']}, errors={drc['errorCount']}")
            print(f"  BOM: {q_bom['bom']['summary']['lineCount']} lines, totalQty={q_bom['bom']['summary']['totalQuantity']}, total=${q_bom['bom']['summary']['totalCostText']}")
            print(f"  Assembly standoff gap: {m_gap['minGapMm']} mm, STEP size: {step_out.stat().st_size} bytes")

        finally:
            if mcp is not None:
                mcp.close()
            if app is not None and app.poll() is None:
                app.terminate()
                try:
                    app.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    app.kill()
            if server.poll() is None:
                server.terminate()
                try:
                    server.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    server.kill()


def ultrawide_2d_pcb() -> None:
    """Regression: a 3440x1440 window must draw the 2D PCB (RGBA canvas > 16 MB) and keep responding."""
    import ctypes as C
    import socket

    doc_path = ROOT / "workdir/esp32-servo-controller.pcad"
    if not doc_path.exists():
        return
    xvfb = shutil.which("Xvfb") or str(ROOT / "workdir/flexscript/headless/Xvfb")
    with tempfile.TemporaryDirectory() as tmp:
        tmp_dir = Path(tmp)
        auth = tmp_dir / "auth"
        auth.touch()
        number = next(n for n in range(160, 230) if not Path(f"/tmp/.X11-unix/X{n}").exists())
        display = f":{number}"
        subprocess.run(["xauth", "-f", str(auth), "add", display, ".", secrets.token_hex(16)], check=True)
        server = subprocess.Popen(
            [xvfb, display, "-screen", "0", "3600x1600x24", "-noreset", "-nolisten", "tcp", "-auth", str(auth)],
            stdout=subprocess.DEVNULL, stderr=subprocess.PIPE, start_new_session=True,
        )
        sock_path = str(tmp_dir / "live.sock")
        app = None
        try:
            wait_for_x11(server, display, auth)
            env = os.environ.copy()
            env.update(PUPPYCAD_LIVE_SOCK=sock_path, PUPPYCAD_LIVE_REGISTRY=str(tmp_dir / "reg.json"))
            app = subprocess.Popen([str(PUPPYCAD), str(doc_path)], env=env, stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
            for _ in range(200):
                if Path(sock_path).exists():
                    break
                time.sleep(0.05)

            def req(msg: dict) -> dict:
                s = socket.socket(socket.AF_UNIX, socket.SOCK_STREAM)
                s.settimeout(5)
                s.connect(sock_path)
                s.sendall((json.dumps(msg) + "\n").encode())
                s.shutdown(socket.SHUT_WR)
                buf = b""
                while True:
                    chunk = s.recv(65536)
                    if not chunk:
                        break
                    buf += chunk
                s.close()
                return json.loads(buf)

            assert req({"cmd": "apply", "ops": [{"op": "open_pcb", "open": True, "view": "2d"}]})["ok"]
            xlib = C.CDLL("libX11.so.6")
            xtst = C.CDLL("libXtst.so.6")
            xlib.XOpenDisplay.restype = C.c_void_p
            xlib.XOpenDisplay.argtypes = [C.c_char_p]
            xlib.XDefaultRootWindow.restype = C.c_ulong
            xlib.XDefaultRootWindow.argtypes = [C.c_void_p]
            xlib.XQueryTree.argtypes = [C.c_void_p, C.c_ulong, C.POINTER(C.c_ulong), C.POINTER(C.c_ulong), C.POINTER(C.POINTER(C.c_ulong)), C.POINTER(C.c_uint)]
            xlib.XResizeWindow.argtypes = [C.c_void_p, C.c_ulong, C.c_uint, C.c_uint]
            xlib.XMoveWindow.argtypes = [C.c_void_p, C.c_ulong, C.c_int, C.c_int]
            xlib.XFlush.argtypes = [C.c_void_p]
            xlib.XCloseDisplay.argtypes = [C.c_void_p]
            xtst.XTestFakeMotionEvent.argtypes = [C.c_void_p, C.c_int, C.c_int, C.c_int, C.c_ulong]
            xtst.XTestFakeButtonEvent.argtypes = [C.c_void_p, C.c_uint, C.c_int, C.c_ulong]
            dpy = xlib.XOpenDisplay(display.encode())
            root = xlib.XDefaultRootWindow(dpy)
            r_r, p_r, ch, n = C.c_ulong(), C.c_ulong(), C.POINTER(C.c_ulong)(), C.c_uint()
            xlib.XQueryTree(dpy, root, C.byref(r_r), C.byref(p_r), C.byref(ch), C.byref(n))
            for i in range(n.value):
                xlib.XMoveWindow(dpy, ch[i], 0, 0)
                xlib.XResizeWindow(dpy, ch[i], 3440, 1440)
            xlib.XFlush(dpy)
            time.sleep(0.5)
            shot = ROOT / "workdir/esp32-pcb-2d-ultrawide.png"
            assert req({"cmd": "screenshot", "out": str(shot)})["ok"] and shot.exists()
            # Hover sweep, middle-drag pan and a left-drag move must all keep the app responsive.
            for step in range(40):
                xtst.XTestFakeMotionEvent(dpy, -1, 600 + step * 20, 500 + (step % 5) * 10, 0)
                xlib.XFlush(dpy)
                time.sleep(0.005)
            xtst.XTestFakeButtonEvent(dpy, 2, 1, 0)
            for step in range(30):
                xtst.XTestFakeMotionEvent(dpy, -1, 1600 + step * 6, 700 + step * 3, 0)
                xlib.XFlush(dpy)
                time.sleep(0.005)
            xtst.XTestFakeButtonEvent(dpy, 2, 0, 0)
            xlib.XFlush(dpy)
            t0 = time.time()
            assert req({"cmd": "status"})["ok"]
            assert time.time() - t0 < 2.0
            assert app.poll() is None, app.stderr.read().decode(errors="replace")
            xlib.XCloseDisplay(dpy)
            print("  Ultrawide 3440x1440 2D PCB: OK")
        finally:
            if app is not None and app.poll() is None:
                app.kill()
                app.wait(timeout=3)
            if server.poll() is None:
                server.terminate()
                try:
                    server.wait(timeout=3)
                except subprocess.TimeoutExpired:
                    server.kill()


if __name__ == "__main__":
    run()
    ultrawide_2d_pcb()
