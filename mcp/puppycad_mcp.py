#!/usr/bin/env python3
"""Minimal zero-dependency MCP server bridging AI agents to a live PuppyCAD GUI.

Speaks MCP (JSON-RPC 2.0 over stdio) and forwards commands to the running PuppyCAD
local Unix domain socket (auto-discovered via PUPPYCAD_LIVE_SOCK or /tmp/puppycad-active.json).
"""
import argparse
import base64
import json
import os
import socket
import subprocess
import sys
import tempfile
from pathlib import Path

ROOT = Path(__file__).resolve().parents[1]
PUPPYCAD_BIN = Path(os.environ.get("PUPPYCAD_BIN", ROOT / "workdir/flexscript/puppycad"))


def discover_socket() -> str:
    env_sock = os.environ.get("PUPPYCAD_LIVE_SOCK", "").strip()
    if env_sock:
        return env_sock
    reg_path = Path(os.environ.get("PUPPYCAD_LIVE_REGISTRY", "/tmp/puppycad-active.json"))
    if not reg_path.exists():
        raise RuntimeError("No running PuppyCAD GUI found. Launch PuppyCAD first or set PUPPYCAD_LIVE_SOCK.")
    reg = json.loads(reg_path.read_text())
    sock_path = reg.get("socket", "")
    if not sock_path:
        raise RuntimeError("Invalid PuppyCAD live session registry.")
    return sock_path


def live_rpc(payload: dict) -> dict:
    sock_path = discover_socket()
    try:
        with socket.socket(socket.AF_UNIX, socket.SOCK_STREAM) as s:
            mechanical = "requirements" in payload or payload.get("include_mrc") or payload.get("include_mass") or payload.get("include_fea") or payload.get("include_aero") or payload.get("include_audit") or payload.get("cmd") == "analyze" or payload.get("animation")
            s.settimeout(300.0 if mechanical else 15.0)
            s.connect(sock_path)
            s.sendall((json.dumps(payload) + "\n").encode("utf-8"))
            s.shutdown(socket.SHUT_WR)
            chunks = []
            while True:
                data = s.recv(65536)
                if not data:
                    break
                chunks.append(data)
    except OSError as exc:
        raise RuntimeError(f"Cannot communicate with live PuppyCAD GUI at {sock_path}: {exc}") from exc
    raw = b"".join(chunks).decode("utf-8", errors="replace").strip()
    if not raw:
        raise RuntimeError("Empty response from live PuppyCAD GUI.")
    return json.loads(raw)


TOOLS = [
    {
        "name": "cad_status",
        "description": "Get the live PuppyCAD GUI status: open file path, format (binary/json), workspace mode, itemCount, active Part/Assembly, camera orientation/zoom/pan, and currently selected occurrence/face/edge.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "cad_inspect",
        "description": "Read the live PuppyCAD document (parts, sketches, features, assemblies, occurrences, mates, materials, colors), or pass summary=true for a compact ID/name/feature/occurrence tree without full sketch/B-rep payloads.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "summary": {"type": "boolean", "description": "Optional: return a lightweight summary tree of items, features, occurrences, and mates instead of the full document JSON."},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "cad_query",
        "description": "Query live evaluated 3D geometry: scene bounding box, per-body/occurrence bounding boxes and sizes in mm, colors/materials, current selection, optional edge/face pick references, electrical netlist & ERC, PCB boards & DRC, or Bill of Materials (BOM).",
        "inputSchema": {
            "type": "object",
            "properties": {
                "include_edges": {"type": "boolean", "description": "Optional: include sharp edge references (index, a, b, length_mm) per part."},
                "include_faces": {"type": "boolean", "description": "Optional: include planar/cylindrical face references per part."},
                "include_netlist": {"type": "boolean", "description": "Optional: include the electrical netlist and live ERC diagnostic report."},
                "include_pcb": {"type": "boolean", "description": "Optional: include PCB boards and live DRC diagnostic report."},
                "include_bom": {"type": "boolean", "description": "Optional: include the structured Bill of Materials (mechanical parts, actuators/smart servos, PCBs, electrical components, hardware) annotated with mass properties."},
                "include_bom_usage": {"type": "boolean", "description": "Report unused BOM items, mismatched quantities and invalid allocations. Omit assembly for unusedInProject across all assemblies."},
                "include_mass": {"type": "boolean", "description": "Include massProperties: solid-volume mass estimates, overrides, unknown-mass warnings, center of gravity, inertia tensor, surface area, weight distribution (byKind, byCategory, balance), and per-occurrence details."},
                "include_audit": {"type": "boolean", "description": "Include shellAudit solid-slab mass-savings report."},
                "include_fea": {"type": "boolean", "description": "Include beamFea spaceframe structural analysis."},
                "include_aero": {"type": "boolean", "description": "Include aero frontal area and EV energy/range estimate."},
                "include_section_props": {"type": "boolean", "description": "Include sectionProps cross-section summary."},
                "include_mrc": {"type": "boolean", "description": "Return mechanical connections, joint coverage, mesh collisions, clearances and saved mechanical checks. Use mrc.status to determine success."},
                "require_joint_specs": {"type": "boolean", "description": "With include_mrc, require physical connections for rotating and sliding mates."},
                "sweep_joints": {"type": "boolean", "description": "With include_mrc, check travel between poses of hinges, wheels and sliders. Inspect sweepComplete and issues."},
                "board": {"type": "string", "description": "Optional PCB board ID or name for DRC."},
                "assembly": {"type": "string", "description": "Optional assembly ID or name for BOM or MRC scoping."},
                "animation": {"type": "string", "description": "With include_mrc, check all tracks together including motion between keyframes."},
                "samples": {"type": "integer", "description": "With include_mrc, request 2 to 4096 poses per joint or clip. Keyframes and adaptive probes are additional."},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "cad_analyze",
        "description": "Run native Flexscript engineering simulation & optimization: shell_audit, section_props, beam_fea, size_opt, solid_fea, topo_opt, aero (frontal area + optional 3D LBM LES CFD + EV Wh/km/range), crash (explicit dynamic elastoplastic crush-can/shell impact), vehicle (four-corner dynamics), motor (coupled drive review) or an individual motor study. Inspect status and issues separately from ok.",
        "inputSchema": {
            "type": "object",
            "required": ["kind"],
            "properties": {
                "kind": {"type": "string", "enum": ["shell_audit", "section_props", "beam_fea", "size_opt", "solid_fea", "topo_opt", "aero", "crash", "vehicle", "motor", "winding", "electromagnetics", "thermal_network", "gear_analysis", "tolerance_stack", "bearing_load", "power_integrity", "fatigue", "drive_cycle"]},
                "spec": {"type": "object", "description": "Optional analysis specification merged into the request."},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "cad_check_requirements",
        "description": "Check the current assembly against independent version 1 product rules (present, rotation, electricSlide, mechanical, bomUsage, mass). Mass rules accept maxMassKg, minMassKg, centerOfMassBoundsMm and requireLocated, and fail on unknown mass or quantity mismatches. Mechanical rules accept sweepJoints, animation, samples, requireJointSpecs, minCableConnections, minClearanceMm, toleranceMm and checks for motion, clearance, pinch, ground, insertion, removal and toolAccess. Read only. Fix failing IDs via cad_apply and rerun the same rules until passed is true. An ok response alone does not mean the design passed.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "requirements": {
                    "type": "object",
                    "required": ["version", "assembly", "rules"],
                    "properties": {
                        "version": {"type": "integer", "enum": [1]},
                        "assembly": {"type": "string"},
                        "rules": {
                            "type": "array",
                            "minItems": 1,
                            "items": {"type": "object", "required": ["id", "type"]},
                        },
                    },
                },
            },
            "required": ["requirements"],
            "additionalProperties": False,
        },
    },
    {
        "name": "cad_measure",
        "description": "Measure pairwise clearance or overlap, scan scene pairs, or check an animation for gaps and collisions between keyframes.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "a": {"type": "string", "description": "Optional ID or name of the first part or occurrence."},
                "b": {"type": "string", "description": "Optional ID or name of the second part or occurrence."},
                "animation": {"type": "string", "description": "Optional animation ID/name to collision-sweep across its duration."},
                "samples": {"type": "integer", "description": "Timeline buckets for an animation sweep, 2 to 4096, default 16."},
                "mesh": {"type": "boolean", "description": "Optional: use exact BVH triangle-mesh overlap instead of AABB bounds."},
                "clearance": {"type": "boolean", "description": "Return minClearanceMm and meshOverlapping for the two evaluated solids. minGapMm and overlapping describe their boxes."},
            },
            "additionalProperties": False,
        },
    },
    {
        "name": "cad_apply",
        "description": (
            "Apply an atomic batch of CAD operations directly to the live open PuppyCAD GUI (commits as one Ctrl+Z Undo step, returns lastCreatedId, and updates the 3D viewport immediately). "
            "Supported ops: create_part (supports massKg, densityKgM3), create_assembly, open_item, delete_item, rename, "
            "add_sketch (plane/face), add_rectangle, add_circle, add_line, add_polygon, add_arc, add_spline, add_ellipse, add_slot, add_regular_polygon, add_point, toggle_construction, set_dimension, "
            "extrude (endCondition/flip/targetId), revolve, loft, fillet, chamfer, edge_finish, suppress_feature, delete_feature, rollback, "
            "insert_occurrence (scale/color/material/massKg/densityKgM3), move_occurrence, remove_occurrence, replace_occurrence_part, ground_occurrence, add_mate (prismatic supports limits and electricDrive), remove_mate, drive_mate (angle or electric slider control and distanceMm), solve_assembly, "
            "set_mate_limits, create_animation, delete_animation, set_keyframe (electric sliders use distanceMm), open_motion, "
            "add_net_class, remove_net_class, add_component (supports massKg, densityKgM3), remove_component, add_net, remove_net, connect_pin, disconnect_pin, set_pin_no_connect, open_netlist, generate_schematic, place_symbol, wire_pins, open_schematic, "
            "generate_pcb, set_board_outline, place_footprint, add_track, remove_track, add_via, add_mounting_hole, add_copper_zone, add_pcb_text, update_pcb_text, remove_pcb_text, auto_route_pcb (preserveExisting), sync_pcb_to_3d, open_pcb (focusComponent|focusNet), focus_pcb_item, "
            "set_bom_meta (target|instance|part|actuator|board|component, manufacturer, part_number, supplier, supplier_sku, procurement, unit_cost, material, category, massKg, densityKgM3), set_mass (target|instance|part|actuator|board|component, massKg, densityKgM3, material; null clears), add_bom_item (supports massKg, densityKgM3), remove_bom_item, open_bom, "
            "set_mech_rules (minClearanceMm, toleranceMm per part, checkRevoluteJoints, checkPrismaticJoints, minCableConnections, checks), add_mount_interface, remove_mount_interface, add_mech_connection, remove_mech_connection, open_mrc (filter gaps for clearance or collisions for penetration), "
            "set_mesh_budget, import_step, add_pipe_sweep, add_hardware, "
            "import_footprint, add_land_pattern, set_board_stackup, add_keepout, add_registration_check, set_footprint_model, export_pcb_fab, export_section, "
            "set_collision, set_appearance (material|color), set_plane_visibility, set_camera, view (iso|top|front|right|back|left|bottom|fit), undo, redo, save."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "ops": {
                    "type": "array",
                    "items": {"type": "object"},
                    "description": "Ordered list of operation objects, each with an 'op' field.",
                },
                "fit": {
                    "type": "boolean",
                    "description": "Optional: fit camera to geometry after applying the batch.",
                },
                "save": {
                    "type": "boolean",
                    "description": "Optional: save to disk after applying the batch.",
                },
            },
            "required": ["ops"],
        },
    },
    {
        "name": "cad_set_doc",
        "description": "Replace the full live PuppyCAD document atomically. Updates the live 3D GUI immediately as one Undo step.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "document": {"type": "object", "description": "Full PuppyCAD v4 or studio-v1 document JSON."},
                "fit": {"type": "boolean", "description": "Optional: fit camera to updated geometry."},
                "save": {"type": "boolean", "description": "Optional: save to disk after updating."},
            },
            "required": ["document"],
        },
    },
    {
        "name": "cad_screenshot",
        "description": "Capture a PNG screenshot directly from the live PuppyCAD 3D viewport, optionally setting preset or custom camera angles/zoom/pan/projection.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "animation": {"type": "string", "description": "Vehicle study name or ID."},
                "at_ms": {"type": "integer", "description": "Vehicle or HUD simulation time in milliseconds."},
                "hud": {"type": "string", "description": "HUD spec path or inline JSON."},
                "clean": {"type": "boolean", "description": "Hide the editor controls."},
                "view": {
                    "type": "string",
                    "enum": ["current", "iso", "top", "front", "right", "back", "left", "bottom", "fit"],
                    "description": "Optional camera preset to switch to before capturing.",
                },
                "yaw": {"type": "number", "description": "Optional custom camera yaw in degrees."},
                "pitch": {"type": "number", "description": "Optional custom camera pitch in degrees."},
                "roll": {"type": "number", "description": "Optional custom camera roll in degrees."},
                "zoom": {"type": "number", "description": "Optional camera zoom (12..2000)."},
                "pan": {"type": "object", "description": "Optional camera pan {x, y} in mm."},
                "orthographic": {"type": "boolean", "description": "Optional projection toggle."},
                "fit": {"type": "boolean", "description": "Optional fit-to-scene before capturing."},
                "out": {
                    "type": "string",
                    "description": "Optional output PNG path (defaults to a temporary file).",
                },
                "studio": {"type": "boolean", "description": "Render on a light studio background."},
            },
        },
    },
    {
        "name": "cad_export",
        "description": "Export a saved .pcad, .pcad.ir or .json file to .step, .stl, .3mf, .pdf, .net (KiCad netlist), .net.json (JSON netlist + ERC), .kicad_pcb (KiCad 8 board), .bom.csv, .csv, or .bom.json (with optional assembly selector), convert between binary, JSON and Git-friendly text IR, or inspect PCAD files.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "input": {"type": "string", "description": "Input .pcad, .pcad.ir or .json path (defaults to currently open GUI file)."},
                "output": {"type": "string", "description": "Output file path (.step, .stl, .3mf, .pdf, .net, .net.json, .kicad_pcb, .bom.csv, .csv, .bom.json, .pcad, .pcad.ir, or .json). Required except for mode='inspect'."},
                "mode": {
                    "type": "string",
                    "enum": ["export", "pack", "unpack", "ir", "inspect"],
                    "description": "Default 'export'. Use 'ir' for .pcad.ir, 'pack' for binary .pcad, 'unpack' for JSON, or 'inspect' for a summary.",
                },
                "assembly": {"type": "string", "description": "Optional assembly name/ID for mode='export' (--assembly NAME)."},
            },
        },
    },
]


def handle_tool_call(name: str, args: dict, pinned: dict | None = None) -> dict:
    if name == "cad_status":
        res = live_rpc({"cmd": "status"})
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_inspect":
        payload = {"cmd": "inspect"}
        if args.get("summary"):
            payload["summary"] = True
        res = live_rpc(payload)
        return {"content": [{"type": "text", "text": json.dumps(res)}], "isError": not res.get("ok")}
    if name == "cad_analyze":
        payload = dict(args.get("spec") or {})
        payload["cmd"] = "analyze"
        payload["kind"] = args.get("kind", "shell_audit")
        res = live_rpc(payload)
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_check_requirements":
        res = live_rpc({"cmd": "check_requirements", "requirements": pinned or args.get("requirements"),
                        "includeSpec": pinned is not None})
        return {"content": [{"type": "text", "text": json.dumps(res)}], "isError": not res.get("ok")}
    if name == "cad_query":
        payload = {"cmd": "query"}
        if args.get("include_edges"):
            payload["include_edges"] = True
        if args.get("include_faces"):
            payload["include_faces"] = True
        if args.get("include_netlist"):
            payload["include_netlist"] = True
        if args.get("include_pcb"):
            payload["include_pcb"] = True
        if args.get("include_bom"):
            payload["include_bom"] = True
        if args.get("include_bom_usage"):
            payload["include_bom_usage"] = True
        if args.get("include_mass"):
            payload["include_mass"] = True
        if args.get("include_audit"):
            payload["include_audit"] = True
        if args.get("include_fea"):
            payload["include_fea"] = True
        if args.get("include_aero"):
            payload["include_aero"] = True
        if args.get("include_section_props"):
            payload["include_section_props"] = True
        if args.get("include_mrc"):
            payload["include_mrc"] = True
        if args.get("require_joint_specs"):
            payload["require_joint_specs"] = True
        if args.get("sweep_joints"):
            payload["sweep_joints"] = True
        if args.get("board"):
            payload["board"] = args["board"]
        if args.get("assembly"):
            payload["assembly"] = args["assembly"]
        if args.get("animation"):
            payload["animation"] = args["animation"]
        if args.get("samples") is not None:
            payload["samples"] = args["samples"]
        if args.get("include_pdn"):
            payload["include_pdn"] = True
        if args.get("pdn") is not None:
            payload["pdn"] = args["pdn"]
        if args.get("include_section"):
            payload["include_section"] = True
        if args.get("axis"):
            payload["axis"] = args["axis"]
        if args.get("offsetMm") is not None:
            payload["offsetMm"] = args["offsetMm"]
        res = live_rpc(payload)
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_measure":
        payload = {"cmd": "measure"}
        if args.get("a"):
            payload["a"] = args["a"]
        if args.get("b"):
            payload["b"] = args["b"]
        if args.get("animation"):
            payload["animation"] = args["animation"]
        if args.get("samples") is not None:
            payload["samples"] = args["samples"]
        if args.get("include_pdn"):
            payload["include_pdn"] = True
        if args.get("pdn") is not None:
            payload["pdn"] = args["pdn"]
        if args.get("include_section"):
            payload["include_section"] = True
        if args.get("axis"):
            payload["axis"] = args["axis"]
        if args.get("offsetMm") is not None:
            payload["offsetMm"] = args["offsetMm"]
        if args.get("mesh"):
            payload["mesh"] = True
        if args.get("clearance"):
            payload["clearance"] = True
        res = live_rpc(payload)
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_apply":
        payload = {"cmd": "apply", "ops": args.get("ops", [])}
        if pinned:
            payload["requirements"] = pinned
        if args.get("fit"):
            payload["fit"] = True
        if args.get("save"):
            payload["save"] = True
        res = live_rpc(payload)
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_set_doc":
        payload = {"cmd": "set_doc", "document": args["document"]}
        if pinned:
            payload["requirements"] = pinned
        if args.get("fit"):
            payload["fit"] = True
        if args.get("save"):
            payload["save"] = True
        res = live_rpc(payload)
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_screenshot":
        out_path = args.get("out") or str(Path(tempfile.gettempdir()) / f"puppycad-mcp-{os.getpid()}.png")
        payload = {"cmd": "screenshot", "out": out_path}
        for key in ("view", "yaw", "pitch", "roll", "zoom", "pan", "orthographic", "fit", "studio",
                    "animation", "at_ms", "hud", "clean"):
            if key in args and args[key] is not None:
                payload[key] = args[key]
        res = live_rpc(payload)
        if not res.get("ok"):
            return {"content": [{"type": "text", "text": json.dumps(res)}], "isError": True}
        png_bytes = Path(out_path).read_bytes()
        return {
            "content": [
                {"type": "text", "text": json.dumps(res)},
                {"type": "image", "data": base64.b64encode(png_bytes).decode("ascii"), "mimeType": "image/png"},
            ],
            "isError": False,
        }
    if name == "cad_export":
        in_path = args.get("input")
        if not in_path:
            st = live_rpc({"cmd": "status"})
            if not st.get("ok") or not st.get("path"):
                return {"content": [{"type": "text", "text": "No input path provided and no open GUI path found."}], "isError": True}
            in_path = st["path"]
        mode = args.get("mode", "export")
        if mode == "inspect":
            proc = subprocess.run([str(PUPPYCAD_BIN), "--inspect", in_path], text=True, capture_output=True)
            if proc.returncode != 0:
                return {"content": [{"type": "text", "text": proc.stderr.strip() or proc.stdout.strip() or "Inspect failed"}], "isError": True}
            return {
                "content": [{"type": "text", "text": json.dumps({"ok": True, "input": in_path, "summary": proc.stdout.strip()})}],
                "isError": False,
            }
        out_path = args.get("output")
        if not out_path:
            return {"content": [{"type": "text", "text": "'output' path is required unless mode='inspect'."}], "isError": True}
        flag = {"export": "--export", "pack": "--pack", "unpack": "--unpack", "ir": "--ir"}[mode]
        cmd = [str(PUPPYCAD_BIN), flag, in_path, out_path]
        if mode == "export" and args.get("assembly"):
            cmd.extend(["--assembly", str(args["assembly"])])
        proc = subprocess.run(cmd, text=True, capture_output=True)
        if proc.returncode != 0:
            return {"content": [{"type": "text", "text": proc.stderr.strip() or proc.stdout.strip() or "Export failed"}], "isError": True}
        return {"content": [{"type": "text", "text": json.dumps({"ok": True, "output": out_path, "detail": proc.stdout.strip()})}], "isError": False}
    return {"content": [{"type": "text", "text": f"Unknown tool: {name}"}], "isError": True}


def write_msg(msg: dict) -> None:
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def main() -> int:
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--requirements", type=Path, help="Pin product rules for each edit")
    path = parser.parse_args().requirements
    pinned = None
    if path:
        try:
            raw = path.read_bytes()
            checked = subprocess.run([PUPPYCAD_BIN, "--validate-requirements", "-"], input=raw, capture_output=True)
        except OSError as exc:
            parser.error(str(exc))
        if checked.returncode:
            parser.error((checked.stdout or checked.stderr).decode(errors="replace"))
        pinned = json.loads(raw)
        tool = next(t for t in TOOLS if t["name"] == "cad_check_requirements")
        tool["inputSchema"] = {"type": "object", "properties": {}, "additionalProperties": False}
        tool["description"] = "Read the product rules pinned at startup and check them against the current assembly. After each edit, inspect requirements.passed and resolve the remaining failures."
    for raw in sys.stdin:
        line = raw.strip()
        if not line:
            continue
        try:
            req = json.loads(line)
        except json.JSONDecodeError:
            continue
        req_id = req.get("id")
        method = req.get("method", "")
        params = req.get("params") or {}
        if method == "notifications/initialized" or req_id is None:
            continue
        try:
            if method == "initialize":
                result = {
                    "protocolVersion": params.get("protocolVersion", "2024-11-05"),
                    "capabilities": {"tools": {}},
                    "serverInfo": {"name": "puppycad-mcp", "version": "0.1.0"},
                }
                if pinned:
                    result["instructions"] = "Call cad_check_requirements before designing. Keep its rules fixed. After each batch of edits, inspect requirements.results and repair the failing IDs. Repeat until requirements.passed is true. Recheck the final design. If blocked, report unmet IDs and evidence."
            elif method == "tools/list":
                result = {"tools": TOOLS}
            elif method == "tools/call":
                name = params.get("name", "")
                args = params.get("arguments") or {}
                if pinned and name in ("cad_check_requirements", "cad_apply", "cad_set_doc") and "requirements" in args:
                    raise ValueError("This session has pinned product requirements")
                result = handle_tool_call(name, args, pinned)
            elif method == "ping":
                result = {}
            else:
                write_msg({"jsonrpc": "2.0", "id": req_id, "error": {"code": -32601, "message": f"Method not found: {method}"}})
                continue
            write_msg({"jsonrpc": "2.0", "id": req_id, "result": result})
        except Exception as exc:
            if method == "tools/call":
                write_msg({"jsonrpc": "2.0", "id": req_id, "result": {"content": [{"type": "text", "text": str(exc)}], "isError": True}})
            else:
                write_msg({"jsonrpc": "2.0", "id": req_id, "error": {"code": -32000, "message": str(exc)}})
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
