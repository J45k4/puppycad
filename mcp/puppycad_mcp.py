#!/usr/bin/env python3
"""Minimal zero-dependency MCP server bridging AI agents to a live PuppyCAD GUI.

Speaks MCP (JSON-RPC 2.0 over stdio) and forwards commands to the running PuppyCAD
local Unix domain socket (auto-discovered via PUPPYCAD_LIVE_SOCK or /tmp/puppycad-active.json).
"""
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
            s.settimeout(15.0)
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
        "description": "Get the live PuppyCAD GUI status: open file path, format (binary/json), workspace mode, active Part/Assembly, and currently selected occurrence/face/edge.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "cad_inspect",
        "description": "Read the full live PuppyCAD document (parts, sketches, features, assemblies, occurrences, mates, materials, colors).",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "cad_query",
        "description": "Query live evaluated 3D geometry: scene bounding box, per-body/occurrence bounding boxes and sizes in mm, colors/materials, and current selection.",
        "inputSchema": {"type": "object", "properties": {}, "additionalProperties": False},
    },
    {
        "name": "cad_apply",
        "description": (
            "Apply an atomic batch of CAD operations directly to the live open PuppyCAD GUI (commits as one Ctrl+Z Undo step and updates the 3D viewport immediately). "
            "Supported ops: create_part, create_assembly, open_item, add_sketch, add_rectangle, add_circle, add_line, extrude, set_dimension, "
            "insert_occurrence, move_occurrence, set_collision, set_appearance (material: default|aluminum|steel|brass|copper|abs|pla|rubber|wood|acrylic, color: #rrggbb), "
            "rename, view (iso|top|front|right|back|left|bottom|fit), undo, redo, save."
        ),
        "inputSchema": {
            "type": "object",
            "properties": {
                "ops": {
                    "type": "array",
                    "items": {"type": "object"},
                    "description": "Ordered list of operation objects, each with an 'op' field.",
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
        "description": "Replace the full live PuppyCAD document atomically (for advanced features like splines, lofts, revolves, mates, fillets/chamfers). Updates the live 3D GUI immediately as one Undo step.",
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
        "description": "Capture a PNG screenshot directly from the live PuppyCAD 3D viewport so you can visually inspect your CAD edits.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "view": {
                    "type": "string",
                    "enum": ["current", "iso", "top", "front", "right", "back", "left", "bottom", "fit"],
                    "description": "Optional camera preset to switch to before capturing.",
                },
                "out": {
                    "type": "string",
                    "description": "Optional output PNG path (defaults to a temporary file).",
                },
            },
        },
    },
    {
        "name": "cad_export",
        "description": "Export a saved .pcad or .json file to .step, .stl, .3mf, or .pdf, or pack/unpack between binary .pcad and .json.",
        "inputSchema": {
            "type": "object",
            "properties": {
                "input": {"type": "string", "description": "Input .pcad or .json path (defaults to currently open GUI file)."},
                "output": {"type": "string", "description": "Output file path (.step, .stl, .3mf, .pdf, .pcad, or .json)."},
                "mode": {
                    "type": "string",
                    "enum": ["export", "pack", "unpack"],
                    "description": "Default 'export'. Use 'pack' to convert JSON->binary .pcad, 'unpack' for binary .pcad->.json.",
                },
            },
            "required": ["output"],
        },
    },
]


def handle_tool_call(name: str, args: dict) -> dict:
    if name == "cad_status":
        res = live_rpc({"cmd": "status"})
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_inspect":
        res = live_rpc({"cmd": "inspect"})
        return {"content": [{"type": "text", "text": json.dumps(res)}], "isError": not res.get("ok")}
    if name == "cad_query":
        res = live_rpc({"cmd": "query"})
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_apply":
        payload = {"cmd": "apply", "ops": args.get("ops", [])}
        if args.get("save"):
            payload["save"] = True
        res = live_rpc(payload)
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_set_doc":
        payload = {"cmd": "set_doc", "document": args["document"]}
        if args.get("fit"):
            payload["fit"] = True
        if args.get("save"):
            payload["save"] = True
        res = live_rpc(payload)
        return {"content": [{"type": "text", "text": json.dumps(res, indent=2)}], "isError": not res.get("ok")}
    if name == "cad_screenshot":
        out_path = args.get("out") or str(Path(tempfile.gettempdir()) / f"puppycad-mcp-{os.getpid()}.png")
        payload = {"cmd": "screenshot", "out": out_path}
        if args.get("view"):
            payload["view"] = args["view"]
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
        flag = {"export": "--export", "pack": "--pack", "unpack": "--unpack"}[mode]
        proc = subprocess.run([str(PUPPYCAD_BIN), flag, in_path, args["output"]], text=True, capture_output=True)
        if proc.returncode != 0:
            return {"content": [{"type": "text", "text": proc.stderr.strip() or proc.stdout.strip() or "Export failed"}], "isError": True}
        return {"content": [{"type": "text", "text": json.dumps({"ok": True, "output": args["output"], "detail": proc.stdout.strip()})}], "isError": False}
    return {"content": [{"type": "text", "text": f"Unknown tool: {name}"}], "isError": True}


def write_msg(msg: dict) -> None:
    sys.stdout.write(json.dumps(msg) + "\n")
    sys.stdout.flush()


def main() -> int:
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
            elif method == "tools/list":
                result = {"tools": TOOLS}
            elif method == "tools/call":
                result = handle_tool_call(params.get("name", ""), params.get("arguments") or {})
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
