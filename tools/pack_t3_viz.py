#!/usr/bin/env python3
"""Pack a .pcad/.pcad.ir file + PuppyCAD WASM runtime into a self-contained T3 HTML viz."""

import argparse
import base64
import gzip
import html
import json
import math
import pathlib
import re
import subprocess
import sys

REPO_ROOT = pathlib.Path(__file__).resolve().parent.parent

HEAD_OFFSETS = {
    "NeckYaw": [0, 0, 66],
    "HeadAdapter": [0, 0, 107],
    "SensorHead": [0, 0, 205],
    "HeadLid": [0, 0, 274],
    "HatBrim": [0, 0, 327],
    "HatBand": [0, 0, 379],
    "HatCrown": [0, 0, 435],
    "VisorBezel": [0, -170, 205],
    "Visor": [0, -241, 205],
    "Eye": [0, -311, 205],
    "Receiver": [236, 0, 205],
    "EarSeal": [179, 0, 205],
    "EarE1": [118, 0, 205],
    "MicFront": [80, 0, 205],
    "MicBack": [80, 0, 205],
    "EarPlug": [94, 0, 205],
    "EarLead": [51, 55, 201],
    "MicPlug": [36, 133, 203],
    "HeadH1": [0, 160, 205],
    "HeadFront": [0, 158, 236],
    "HeadBack": [0, 158, 236],
    "HeadPlug": [0, 214, 205],
    "RearGrommet": [0, 261, 205],
    "HeadUSBLink": [0, 283, 130],
    "StereoCradle": [0, -45, 205],
    "StereoCamera": [0, -85, 205],
    "StereoProcessor": [0, -88, 205],
    "StereoUSB": [0, -85, 205],
    "CameraElbow": [35, -85, 205],
    "LensBarrel": [0, -105, 205],
    "LensGlass": [0, -122, 205],
    "CameraTop": [0, -124, 205],
    "CameraBase": [0, -124, 205],
    "StereoLinkHarness": [0, 64, 200],
    "ChinSpeaker": [0, -92, 152],
    "ChinSeal": [0, -92, 121],
    "ChinFront": [0, -92, 176],
    "ChinBack": [0, -92, 176],
    "SpeakerLeadHarness": [0, 6, 141],
    "NeckN1": [0, 119, 57],
    "NeckPortFront": [0, 119, 76],
    "NeckPortBack": [0, 119, 76],
    "CableSaddle": [0, 167, 57],
    "CableKeeper": [0, 172, 78],
    "SourceHood": [0, 143, 108],
    "NeckPlug": [0, 205, 57],
    "SaddleFix": [0, 170, 57],
    "KeeperFix": [0, 170, 97],
}

TORSO_OFFSETS = {
    "WaistGuard": [0, -243, -22],
    "WaistYaw": [0, 0, -38],
    "Pelvis": [0, 0, -96],
    "ChestCollar": [0, 0, -36],
    "ChestFrame": [0, 0, 0],
    "BeaconRim": [0, -192, 0],
    "Beacon": [0, -322, 0],
    "BeaconMark": [0, -458, 0],
    "Guide": [110, 0, 0],
    "IMUPlate": [0, -44, 0],
    "TorsoIMU": [0, -78, 0],
    "IMUHeader": [0, -108, 0],
    "DockLid": [0, 655, 38],
    "FieldPackCase": [0, 794, 38],
    "PackRail": [42, 883, 38],
    "PackBed": [0, 725, 38],
    "CellCradle": [0, 794, 146],
    "TapMat": [0, 794, 238],
    "PackPads": [0, 762, 30],
    "PackFuses": [0, 794, -29],
    "B1": [0, 745, 294],
    "Spreader": [82, 415, -255],
    "R1": [-82, 415, -325],
    "LinkCarrier": [82, 415, -366],
    "RD1": [48, 415, -211],
    "RD2": [116, 415, -211],
    "BleedBank": [300, 178, 72],
    "BleedBracket": [255, 178, 40],
    "Tether": [0, 601, -108],
    "ChargeFuse": [-72, 570, -76],
    "PackMate": [0, 611, -76],
    "Catch": [48, 609, -76],
    "RightCarrier": [-260, 178, 0],
    "LeftCarrier": [260, 178, 0],
    "C1": [-338, 178, 64],
    "FuseBlock": [-336, 178, -20],
    "ControlBlock": [-336, 178, 21],
    # Forward (-Y) offsets for swappable chest GPU module & supply.
    "FrontHatch": [0, -490, 0],
    "Grille": [48, -565, 0],
    "Crest": [0, -565, 52],
    "FanFrame": [34, -505, 0],
    "Blower": [34, -460, 0],
    "FanHub": [34, -535, 0],
    "DuctSeal": [0, -420, 0],
    "GPUHeatsink": [0, -370, 0],
    "GPUCard": [0, -310, 0],
    "BridgeTray": [0, -355, -75],
    "DockPowerPort": [35, -355, -95],
    "DockUSBPort": [-35, -355, -95],
    "C1RailL": [220, 90, 85],
    "C1RailR": [-220, 90, 85],
    "GPU8PinPlug": [20, -295, 115],
    "SupplyShelf": [0, -205, 95],
    "SupplyPCB": [0, -205, 128],
    "SupplyBlock": [0, -205, 160],
    "SupplyHeatsink": [0, -205, 196],
    # Drawer & board stack.
    "PowerBoard": [82, 415, -165],
    "ServiceTray": [82, 415, -72],
    "TrayGrip": [125, 473, -72],
    "ComputeCarrier": [82, 415, 28],
    "RadxaCM5": [82, 415, 72],
    "RK3588S": [82, 415, 72],
    "MemoryA": [82, 415, 72],
    "MemoryB": [82, 415, 72],
    "PowerIC": [82, 415, 72],
    "Powerstage": [82, 415, 72],
    "Undersidememory": [82, 415, 72],
    "HeatSink": [82, 415, 98],
    "ThermalPad": [82, 415, 86],
}

ARM_OFFSETS = {
    "ShoulderPitch": [457, 0, 0],
    "ShoulderYoke": [702, 0, 0],
    "ShoulderRoll": [702, -128, 0],
    "Deltoid": [702, 120, -32],
    "UpperArmYaw": [702, 0, -66],
    "UpperArm": [702, 0, -126],
    "ElbowPitch": [831, 0, -126],
    "BicepGuard": [702, -159, -126],
    "Forearm": [702, 0, -202],
    "WristRoll": [702, 0, -260],
    "Wrist": [702, 0, -309],
    "WristPitch": [805, 0, -309],
    "Grip": [702, 0, -378],
    "Gauntlet": [702, -154, -202],
}

LEG_OFFSETS = {
    "HipPitch": [101, 0, -96],
    "HipYoke": [224, 0, -96],
    "HipRoll": [224, -130, -96],
    "ThighTop": [224, 0, -158],
    "HipYaw": [224, 0, -209],
    "Thigh": [224, 0, -268],
    "Quadriceps": [224, -163, -268],
    "KneePitch": [365, 0, -268],
    "Shin": [224, 0, -350],
    "ShinGuard": [224, -163, -350],
    "AnkleUpperDrive": [338, 0, -350],
    "AnkleLowerDrive": [110, 0, -350],
    "AnkleUpperCrank": [362, 0, -350],
    "AnkleLowerCrank": [86, 0, -350],
    "AnkleUpperPin": [375, 0, -350],
    "AnkleLowerPin": [73, 0, -350],
    "OuterRodCross": [388, 0, -350],
    "InnerRodCross": [60, 0, -350],
    "AnkleOuterRod": [397, 15, -350],
    "AnkleInnerRod": [51, 15, -350],
    "AnkleSpider": [224, 0, -405],
    "FootFrame": [224, 0, -459],
    "FootShell": [224, -128, -422],
    "Sole": [224, 0, -523],
}

ACTUATOR_SUFFIX_RE = re.compile(r"(Shell|Nose|Liner|Collar|CrossRoller|PilotBearing|Carrier)$")


def b64_gz(path: pathlib.Path, compresslevel: int = 6) -> tuple[str, int, int]:
    raw = path.read_bytes()
    # A packed page can key a native loading preview. The current wall
    # time must not change that key when neither geometry nor viewer changed.
    gz = gzip.compress(raw, compresslevel=compresslevel, mtime=0)
    return base64.b64encode(gz).decode("ascii"), len(raw), len(gz)


def b64_gz_cached(path: pathlib.Path, compresslevel: int = 6) -> tuple[str, int, int, bool]:
    st = path.stat()
    sidecar = path.with_name(f".{path.name}.gz{compresslevel}.b64.json")
    try:
        if sidecar.is_file():
            cached = json.loads(sidecar.read_text(encoding="utf-8"))
            if (
                cached.get("size") == st.st_size
                and cached.get("gzip_mtime") == 0
                and cached.get("mtime_ns") == st.st_mtime_ns
                and cached.get("level") == compresslevel
                and isinstance(cached.get("b64"), str)
            ):
                return cached["b64"], int(cached["raw"]), int(cached["gz"]), True
    except Exception:
        pass
    b64, raw_len, gz_len = b64_gz(path, compresslevel=compresslevel)
    try:
        tmp = sidecar.with_name(f"{sidecar.name}.tmp")
        tmp.write_text(
            json.dumps(
                {
                    "size": st.st_size,
                    "gzip_mtime": 0,
                    "mtime_ns": st.st_mtime_ns,
                    "level": compresslevel,
                    "raw": raw_len,
                    "gz": gz_len,
                    "b64": b64,
                },
                separators=(",", ":"),
            ),
            encoding="utf-8",
        )
        tmp.replace(sidecar)
    except Exception:
        pass
    return b64, raw_len, gz_len, False


def inline_host_js(host_path: pathlib.Path, engine_dir: pathlib.Path) -> str:
    src = host_path.read_text(encoding="utf-8")
    # Keep the downloadable viewer offline. Bundle the exact SDK adapters
    # staged beside this Wasm build, scoped away from the editor host.
    engine_import = 'import { createEngineViewport } from "./engine/web.js";'
    if engine_import in src:
        modules = []
        for name in ("webgl.js", "webgpu.js", "web.js"):
            module = (engine_dir / name).read_text(encoding="utf-8")
            module = re.sub(r"^import .*?$|^export ", "", module, flags=re.MULTILINE)
            modules.append(module)
        bundle = "const createEngineViewport = (() => {\n" + "\n".join(modules) + "\nreturn createEngineViewport;\n})();"
        src = src.replace(engine_import, bundle, 1)
    src = re.sub(
        r'^\s*import\s*\{\s*createWebGpuBackend\s*\}\s*from\s*["\']\./webgpu-backend\.js["\'];?\s*$',
        "const createWebGpuBackend = () => null;",
        src,
        count=1,
        flags=re.MULTILINE,
    )
    if "export function createPuppyCadHost" not in src:
        raise RuntimeError(f"Expected 'export function createPuppyCadHost' in {host_path}")
    src = src.replace("export function createPuppyCadHost", "function createPuppyCadHost", 1)
    return src.replace("</script", "<\\/script")


def dump_assembly_instances(pcad_path: pathlib.Path) -> list[dict]:
    pup = REPO_ROOT / "workdir/flexscript/puppycad"
    if not pup.is_file():
        return []
    try:
        out = subprocess.check_output([str(pup), "--dump", str(pcad_path)], stderr=subprocess.DEVNULL, text=True)
        doc = json.loads(out)
    except Exception:
        return []
    items = doc.get("items") or []
    if not items:
        return []
    item = items[0]
    if item.get("type") != "assembly":
        return []
    insts = (item.get("data") or {}).get("instances") or []
    rows = []
    for inst in insts:
        tr = ((inst.get("transform") or {}).get("translation")) or {}
        rows.append({
            "id": str(inst.get("id", "")),
            "group": str(inst.get("group", "")),
            "c": [float(tr.get("x", 0.0)), float(tr.get("y", 0.0)), float(tr.get("z", 0.0))],
        })
    return rows


def classify_shepherd_sub(inst: dict) -> str:
    iid = inst["id"]
    if iid.startswith("Bolt_") and "__" in iid:
        parent_id = iid[5:].split("__", 1)[0]
        return classify_shepherd_sub({"id": parent_id, "group": inst["group"], "c": inst["c"]})
    g = inst["group"]
    if g in ("Head", "Neck USB") or iid.startswith("NeckYaw"):
        return "Head"
    if iid in ("Pelvis", "PelvisLoomGuide") or iid.startswith("WaistYaw") or iid.startswith("WaistGuard"):
        return "Hip"
    if g in ("Left hand", "Right hand") or iid in ("LeftGrip", "RightGrip"):
        return "Hands"
    if g in ("Left arm", "Right arm"):
        return "Arms"
    if g in ("Left leg", "Right leg"):
        return "Legs"
    return "Torso"


def normalize_unit(iid: str) -> tuple[str, int]:
    side = 1
    u = iid
    if u.startswith("Left"):
        side = 1
        u = u[4:]
    elif u.startswith("Right"):
        side = -1
        u = u[5:]
    u = ACTUATOR_SUFFIX_RE.sub("", u)
    return u, side


_HAND_VIZ_EXPLODE_CACHE: dict[str, list[float]] | None = None


def _hand_local_explode_map() -> dict[str, list[float]]:
    global _HAND_VIZ_EXPLODE_CACHE
    if _HAND_VIZ_EXPLODE_CACHE is not None:
        return _HAND_VIZ_EXPLODE_CACHE
    cand = pathlib.Path("/home/teppo/Work/my/designs/shepherd/hand/Shepherd-Hand-Optimal12.viz.json")
    try:
        if cand.is_file():
            data = json.loads(cand.read_text(encoding="utf-8"))
            _HAND_VIZ_EXPLODE_CACHE = dict(data.get("explode") or {})
            return _HAND_VIZ_EXPLODE_CACHE
    except Exception:
        pass
    _HAND_VIZ_EXPLODE_CACHE = {}
    return _HAND_VIZ_EXPLODE_CACHE


def _rot_hand_offset(vec: list[float], side: int) -> list[float]:
    # Right (side=-1): R_right=(180,0,90) @ [lx, ly, lz] = [-ly, -lx, -lz]
    # Left (side=+1): R_left=(180,0,-90) @ [-lx, ly, lz] = [ly, -lx, -lz]
    lx, ly, lz = float(vec[0]), float(vec[1]), float(vec[2])
    if side > 0:
        return [ly, -lx, -lz]
    return [-ly, -lx, -lz]


def shepherd_explode_offset(inst: dict) -> list[float]:
    iid = inst["id"]
    g = inst["group"]
    cx, cy, cz = inst["c"]
    base_id = iid.split("@")[0]
    # Keep each fixed cable guide on its mounting face in the exploded view.
    if base_id in ("ChestLoomGuide", "PelvisLoomGuide"):
        return list(TORSO_OFFSETS["Pelvis" if base_id == "PelvisLoomGuide" else "ChestFrame"])
    if base_id.startswith("Bolt_") and "__" in base_id:
        parent_id = base_id[5:].split("__", 1)[0]
        return shepherd_explode_offset({"id": parent_id, "group": g, "c": inst["c"]})

    if base_id.startswith("LeftHand_") or base_id.startswith("RightHand_"):
        side = 1 if base_id.startswith("LeftHand_") else -1
        sub_id = base_id.split("_", 1)[1]
        loc = _hand_local_explode_map().get(sub_id, [0.0, 0.0, 0.0])
        dx, dy, dz = _rot_hand_offset(loc, side)
        return [side * 702.0 + dx * 1.4, dy * 1.4, -378.0 + dz * 1.4]

    unit, side = normalize_unit(base_id)

    def mirror(vec: list[float]) -> list[float]:
        return [vec[0] * side, vec[1], vec[2]]

    if g.endswith(" arm"):
        vec = ARM_OFFSETS.get(unit)
        if vec is not None:
            return mirror(vec)
        return [side * 702.0, 0.0, -126.0]

    if g.endswith(" leg"):
        vec = LEG_OFFSETS.get(unit)
        if vec is not None:
            return mirror(vec)
        return [side * 224.0, 0.0, -268.0]

    if g in ("Head", "Neck USB") or base_id.startswith("NeckYaw"):
        vec = HEAD_OFFSETS.get(unit) or HEAD_OFFSETS.get(base_id)
        if vec is not None:
            return mirror(vec)
        return [0.0, 0.0, 205.0]

    if re.fullmatch(r"Cell\d+", unit):
        return [round(cx * 0.49, 1), round(794.0 + (cy - 130.5) * 0.8, 1), 194.0]

    if base_id.startswith("PowerBoardStandoff"):
        return [82.0, 415.0, -112.0]
    if base_id.startswith("ComputeCarrierStandoff"):
        return [82.0, 415.0, -29.0]
    if unit == "TrayGrip":
        return [82.0 + side * 43.0, 473.0, -72.0]
    if base_id.startswith("ModulePost"):
        return [82.0, 415.0, 50.0]
    if base_id.startswith("ModuleHead"):
        return [82.0, 415.0, 84.0]
    if g == "Perception":
        if base_id in TORSO_OFFSETS:
            return list(TORSO_OFFSETS[base_id])
        return [82.0, 415.0, 56.0]
    if g == "Motion control":
        return [82.0, 415.0, 34.0]

    key = re.sub(r"^(Tether|PackMate)\d+$", r"\1", base_id)
    if key in TORSO_OFFSETS:
        return list(TORSO_OFFSETS[key])
    if unit in TORSO_OFFSETS:
        return mirror(TORSO_OFFSETS[unit])
    if base_id in TORSO_OFFSETS:
        return list(TORSO_OFFSETS[base_id])
    return [0.0, 0.0, 0.0]


def auto_viz_meta_path(input_path: pathlib.Path) -> pathlib.Path | None:
    name = input_path.name
    for suffix in (".pcad.ir", ".pcad"):
        if name.endswith(suffix):
            cand = input_path.with_name(name[: -len(suffix)] + ".viz.json")
            if cand.is_file():
                return cand
    cand = input_path.with_suffix(".viz.json")
    return cand if cand.is_file() else None


def build_viz_meta(insts: list[dict], meta_path: pathlib.Path | None = None) -> dict:
    if meta_path is not None:
        raw = json.loads(meta_path.read_text(encoding="utf-8"))
        return {
            "isShepherd": bool(raw.get("isShepherd", False)),
            "subNames": list(raw.get("subNames") or []),
            "subs": dict(raw.get("subs") or {}),
            "explode": dict(raw.get("explode") or {}),
            "actions": list(raw.get("actions") or []),
            "resetLabel": str(raw.get("resetLabel") or "Stand"),
            "heroZoom": raw.get("heroZoom", raw.get("isShepherd", False)),
            "fitExplode": bool(raw.get("fitExplode", False)),
        }

    if not insts:
        return {"isShepherd": False, "subs": {}, "explode": {}}

    is_shepherd = any(i["id"] == "Pelvis" for i in insts) and any(i["group"] == "Left leg" for i in insts)
    subs: dict[str, str] = {}
    explode: dict[str, list[float]] = {}

    if is_shepherd:
        seen_subs = set()
        for inst in insts:
            s = classify_shepherd_sub(inst)
            subs[inst["id"]] = s
            seen_subs.add(s)
            off = shepherd_explode_offset(inst)
            if any(abs(v) > 0.01 for v in off):
                explode[inst["id"]] = [round(v, 1) for v in off]
        if len(seen_subs) < 2:
            subs = {}
            sub_names: list[str] = []
        else:
            sub_names = [s for s in ("Head", "Torso", "Hip", "Arms", "Hands", "Legs") if s in seen_subs]
        return {"isShepherd": is_shepherd, "subNames": sub_names, "subs": subs, "explode": explode}
    elif len(insts) >= 2:
        # Radial fallback for non-Shepherd assemblies.
        mx = sum(i["c"][0] for i in insts) / len(insts)
        my = sum(i["c"][1] for i in insts) / len(insts)
        mz = sum(i["c"][2] for i in insts) / len(insts)
        for inst in insts:
            dx, dy, dz = inst["c"][0] - mx, inst["c"][1] - my, inst["c"][2] - mz
            d = math.sqrt(dx * dx + dy * dy + dz * dz)
            if d > 1e-3:
                explode[inst["id"]] = [round(dx * 0.65, 1), round(dy * 0.65, 1), round(dz * 0.65, 1)]

    return {"isShepherd": is_shepherd, "subs": subs, "explode": explode}


HTML_TEMPLATE = r"""<!doctype html>
<html lang="en">
<head>
<meta charset="utf-8">
<meta name="viewport" content="width=device-width,initial-scale=1">
<title>__TITLE__</title>
<style>
*{box-sizing:border-box}
:root{color-scheme:light dark}
body{margin:0;color:var(--foreground,#1e293b);font:13px/1.4 var(--font-sans,system-ui,-apple-system,sans-serif)}
@media(prefers-color-scheme:dark){
  body{color:var(--foreground,#e6edf0)}
  .stage{background:var(--secondary,#182226)}
  .status-pill,#picked,.zoom button{background:var(--background,rgba(20,29,33,.86))}
}
#puppy-viz{width:100%;margin:0;padding:0}
#sub-bar{padding-right:40px}
.bar{display:flex;align-items:center;justify-content:space-between;gap:4px;flex-wrap:wrap;margin-bottom:5px;min-height:26px}
.grp{display:flex;align-items:center;gap:3px;flex-wrap:wrap}
button{
  font:inherit;font-size:11.5px;font-weight:550;white-space:nowrap;cursor:pointer;
  color:var(--foreground,inherit);background:transparent;
  border:1px solid var(--border,rgba(100,116,139,.35));border-radius:calc(var(--radius,10px) - 2px);
  min-height:26px;padding:2px 7px;display:inline-flex;align-items:center;justify-content:center;gap:4px;
  transition:background .12s,border-color .12s,color .12s;
}
button:hover{background:var(--secondary,rgba(100,116,139,.14))}
button[aria-pressed="true"]{
  color:var(--primary-foreground,#fff);background:var(--primary,#18795a);border-color:transparent;
}
button[aria-pressed="true"]:hover{background:var(--primary,#18795a);opacity:.92}
button:focus-visible{outline:2px solid var(--ring,var(--primary,#18795a));outline-offset:1px}
button:disabled{opacity:.45;cursor:default}
.sep{width:1px;height:18px;background:var(--border,rgba(100,116,139,.3));margin:0 2px}
svg{width:14px;height:14px;fill:none;stroke:currentColor;stroke-width:1.8;stroke-linecap:round;stroke-linejoin:round}
.stage{
  position:relative;width:100%;height:__HEIGHT__px;overflow:hidden;
  border-radius:var(--radius,12px);
  background:var(--secondary,#eef1f5);
  border:1px solid var(--border,rgba(100,116,139,.25));
}
canvas{display:block;width:100%;height:100%;cursor:grab;touch-action:none;outline:none}
canvas:active{cursor:grabbing}
.status-pill{
  position:absolute;left:50%;top:50%;transform:translate(-50%,-50%);
  padding:8px 14px;border-radius:999px;font-size:12px;
  color:var(--foreground,inherit);background:var(--background,rgba(255,255,255,.92));
  border:1px solid var(--border,rgba(100,116,139,.3));pointer-events:none;
  white-space:nowrap;max-width:calc(100% - 24px);overflow:hidden;text-overflow:ellipsis;
}
.status-pill.error{color:var(--destructive,#ef4444);white-space:normal;border-radius:var(--radius,10px);text-align:center}
.status-pill[hidden]{display:none}
#picked{
  position:absolute;left:10px;bottom:10px;padding:3px 9px;border-radius:8px;font-size:12px;
  font-family:var(--font-mono,ui-monospace,monospace);
  color:var(--foreground,inherit);background:var(--background,rgba(255,255,255,.88));
  border:1px solid var(--border,rgba(100,116,139,.28));
  max-width:calc(100% - 130px);overflow:hidden;text-overflow:ellipsis;white-space:nowrap;pointer-events:none;
}
#picked:empty{display:none}
.zoom{position:absolute;right:10px;bottom:10px;display:flex;gap:4px}
.zoom button{
  width:29px;height:29px;padding:0;
  background:var(--background,rgba(255,255,255,.88));
}
.zoom button:hover{background:var(--secondary,rgba(100,116,139,.22))}
.anim-bar{
  display:flex;align-items:center;gap:8px;margin-top:6px;flex-wrap:nowrap;
  padding:5px 10px;border-radius:var(--radius,10px);
  background:var(--secondary,rgba(100,116,139,.12));
  border:1px solid var(--border,rgba(100,116,139,.22));
}
.anim-bar[hidden]{display:none}
.anim-bar input[type="range"]{flex:1;min-width:80px;accent-color:var(--primary,#18795a);cursor:pointer}
.anim-time{
  font-family:var(--font-mono,ui-monospace,monospace);font-size:11.5px;
  color:var(--muted-foreground,#64748b);white-space:nowrap;min-width:78px;text-align:right;
}
.foot{
  margin-top:5px;font-size:11.5px;color:var(--muted-foreground,#64748b);
  display:flex;justify-content:space-between;gap:8px;flex-wrap:wrap;
}
.foot strong{color:var(--foreground,inherit);font-weight:550}
[hidden]{display:none!important}
@media(max-width:480px){
  .stage{height:340px}
  button{font-size:11px;padding:2px 6px;min-height:26px}
  .bar{gap:4px}
  .sep{display:none}
  .anim-time{min-width:68px;font-size:11px}
}
</style>
</head>
<body>
<div id="puppy-viz">
  <div class="bar" id="sub-bar"__SUB_BAR_ATTR__>
    <div class="grp" id="explode-group" aria-label="Assembly view">
      <button type="button" id="btn-normal" aria-pressed="true">Normal</button>
      <button type="button" id="btn-explode" aria-pressed="false">Explode</button>
    </div>
    <div class="grp" id="sub-group" aria-label="Subsystem visibility"__SUB_GROUP_ATTR__>
      <button type="button" data-sub="All" aria-pressed="true">All</button>
      <button type="button" data-sub="Head" aria-pressed="false">Head</button>
      <button type="button" data-sub="Torso" aria-pressed="false">Torso</button>
      <button type="button" data-sub="Hip" aria-pressed="false">Hip</button>
      <button type="button" data-sub="Arms" aria-pressed="false">Arms</button>
      <button type="button" data-sub="Legs" aria-pressed="false">Legs</button>
    </div>
  </div>

  <div class="bar">
    <div class="grp" id="anim-group" aria-label="Motion actions"></div>
    <div class="grp" id="view-group" aria-label="Camera views">
      <button type="button" data-view="home" aria-pressed="true">3/4</button>
      <button type="button" data-view="0" aria-pressed="false">Front</button>
      <button type="button" data-view="1" aria-pressed="false">Side</button>
      <button type="button" data-view="2" aria-pressed="false">Top</button>
      <button type="button" id="btn-ortho" aria-pressed="false">Ortho</button>
      <button type="button" id="btn-grid" aria-pressed="false">Grid</button>
      <button type="button" id="btn-studio" aria-pressed="false" title="Switch between Design and Studio lighting">Studio</button>
    </div>
  </div>

  <div class="stage" id="stage">
    <canvas id="puppycad-canvas" tabindex="0" aria-label="Interactive 3D CAD viewport powered by PuppyCAD WebAssembly"></canvas>
    <div id="status" class="status-pill">Loading PuppyCAD WASM…</div>
    <output id="picked" aria-live="polite"></output>
    <div class="zoom" aria-label="Zoom controls">
      <button type="button" id="btn-zoom-out" aria-label="Zoom out"><svg viewBox="0 0 20 20"><path d="M4 10h12"/></svg></button>
      <button type="button" id="btn-zoom-in" aria-label="Zoom in"><svg viewBox="0 0 20 20"><path d="M4 10h12M10 4v12"/></svg></button>
      <button type="button" id="btn-fit" aria-label="Fit view"><svg viewBox="0 0 20 20"><path d="M3 7V3h4m6 0h4v4m0 6v4h-4m-6 0H3v-4"/></svg></button>
    </div>
  </div>

  <div class="anim-bar" id="anim-bar" hidden>
    <button type="button" id="btn-play" aria-pressed="false">Play</button>
    <input type="range" id="anim-scrub" min="0" max="1000" step="10" value="0" aria-label="Animation timeline">
    <span class="anim-time" id="anim-time">0.00 / 0.00s</span>
    <button type="button" id="btn-anim-reset">Stand</button>
  </div>

  <div class="foot">
    <span><strong>PuppyCAD WASM</strong> · Flexscript orbit &amp; WebGL2</span>
    <span>Drag to orbit · Shift/Right-drag to pan · Scroll to zoom · Click part to inspect</span>
  </div>
</div>

<script>
__HOST_JS__
</script>
<script>
(function(){
  "use strict";
  const CFG = __CONFIG_JSON__;
  const WASM_B64 = "__WASM_B64__";
  const PCAD_B64 = "__PCAD_B64__";

  const SUB_NAMES = (CFG.subNames && CFG.subNames.length) ? CFG.subNames : ["Head", "Torso", "Hip", "Arms", "Legs"];

  const stage = document.getElementById("stage");
  const canvas = document.getElementById("puppycad-canvas");
  const statusEl = document.getElementById("status");
  const viewer = document.getElementById("puppy-viz");
  const preview = document.querySelector("[data-puppycad-preview]");
  const launch = preview?.querySelector("[data-open-3d]");
  // iPads requesting the desktop site can advertise themselves as Macs.
  const mobile = /iPhone|iPad|iPod|Android/i.test(navigator.userAgent) ||
    (navigator.maxTouchPoints > 0 && (/Mac/.test(navigator.platform) || matchMedia("(pointer: coarse)").matches));
  const pickedEl = document.getElementById("picked");
  const subBar = document.getElementById("sub-bar");
  const btnNormal = document.getElementById("btn-normal");
  const btnExplode = document.getElementById("btn-explode");
  const subGroup = document.getElementById("sub-group");
  const viewGroup = document.getElementById("view-group");
  const animGroup = document.getElementById("anim-group");
  const animBar = document.getElementById("anim-bar");
  const btnPlay = document.getElementById("btn-play");
  const btnAnimReset = document.getElementById("btn-anim-reset");
  const animScrub = document.getElementById("anim-scrub");
  const animTimeEl = document.getElementById("anim-time");
  const btnOrtho = document.getElementById("btn-ortho");
  const btnGrid = document.getElementById("btn-grid");
  const btnStudio = document.getElementById("btn-studio");
  const btnZoomIn = document.getElementById("btn-zoom-in");
  const btnZoomOut = document.getElementById("btn-zoom-out");
  const btnFit = document.getElementById("btn-fit");

  const state = {
    ready: false,
    grid: false,
    ortho: false,
    exploded: false,
    explodeScale: 0,
    explodeStart: 0,
    explodeTarget: 0,
    explodeT0: 0,
    activeSubs: new Set(SUB_NAMES),
    activeAnim: -1,
    activeAction: "",
    activeActionStopAt: -1,
    stopAtMs: -1,
    resetOnStop: false,
    anims: [],
    animByName: {},
    partCount: 0,
    partNames: [],
    partSubs: [],
    lastPicked: "",
    lastTimeMs: -1,
    lastPlaying: -1,
    scrubbing: false,
    rafId: 0,
    inView: true,
    wakeUntil: 0,
    contextLost: false,
    fatal: false,
  };

  let host = null;
  let ex = null;

  function showError(msg) {
    statusEl.classList.add("error");
    statusEl.textContent = msg;
    statusEl.hidden = false;
    if (preview && launch) {
      viewer.hidden = true;
      preview.hidden = false;
      launch.hidden = true;
      const notice = preview.querySelector("[data-preview-error]");
      if (notice) {
        notice.hidden = false;
        notice.textContent = "Full 3D unavailable. " + msg;
      }
    }
  }

  function handleFatal(label, err) {
    state.fatal = true;
    if (state.rafId) {
      cancelAnimationFrame(state.rafId);
      state.rafId = 0;
    }
    console.error(`[PuppyCAD Viz ${label}]`, err);
    showError("Renderer error: " + String(err && err.message ? err.message : err));
  }

  function runGuarded(label, fn) {
    if (!ex || state.fatal || state.contextLost) return false;
    try {
      fn();
      return true;
    } catch (err) {
      handleFatal(label, err);
      return false;
    }
  }

  function wake(ms = 320) {
    if (!ex || state.fatal || state.contextLost || !state.inView || document.hidden) return;
    state.wakeUntil = Math.max(state.wakeUntil, performance.now() + ms);
    if (!state.rafId) {
      state.rafId = requestAnimationFrame(tick);
    }
  }

  async function gunzipB64(b64) {
    // Keep atob's intermediate strings small even for multi-megabyte assemblies.
    const bytes = new Uint8Array(b64.length / 4 * 3);
    let length = 0;
    for (let start = 0; start < b64.length; start += 65536) {
      const bin = atob(b64.slice(start, start + 65536));
      for (let i = 0; i < bin.length; i++) bytes[length++] = bin.charCodeAt(i);
    }
    if (typeof DecompressionStream === "function") {
      const ds = new DecompressionStream("gzip");
      const stream = new Blob([bytes.subarray(0, length)]).stream().pipeThrough(ds);
      return new Uint8Array(await new Response(stream).arrayBuffer());
    }
    throw new Error("DecompressionStream('gzip') is required");
  }

  function parseCssBgRgb(el) {
    try {
      const raw = getComputedStyle(el).backgroundColor;
      const tmp = document.createElement("canvas");
      tmp.width = 1;
      tmp.height = 1;
      const ctx = tmp.getContext("2d");
      ctx.clearRect(0, 0, 1, 1);
      ctx.fillStyle = raw;
      ctx.fillRect(0, 0, 1, 1);
      const d = ctx.getImageData(0, 0, 1, 1).data;
      if (d[3] > 0) {
        const lum = (0.299 * d[0] + 0.587 * d[1] + 0.114 * d[2]) / 255;
        return { r: d[0], g: d[1], b: d[2], isLight: lum > 0.5 ? 1 : 0 };
      }
    } catch {}
    const dark = matchMedia("(prefers-color-scheme: dark)").matches;
    return dark ? { r: 24, g: 34, b: 38, isLight: 0 } : { r: 238, g: 241, b: 245, isLight: 1 };
  }

  function applyThemeBg() {
    if (!ex || !ex.puppy_web_set_bg_rgb) return;
    runGuarded("theme", () => {
      const c = parseCssBgRgb(stage);
      ex.puppy_web_set_bg_rgb(BigInt(c.r), BigInt(c.g), BigInt(c.b), BigInt(c.isLight));
      ex.puppy_web_mark_dirty();
      wake();
    });
  }

  function fmtSec(ms) {
    return (Math.max(0, ms) / 1000).toFixed(2);
  }

  function setActiveViewBtn(key) {
    viewGroup.querySelectorAll("button[data-view]").forEach((b) => {
      b.setAttribute("aria-pressed", String(b.dataset.view === key));
    });
  }

  function applyHeroZoom() {
    if (!ex || !(CFG.heroZoom || CFG.isShepherd)) return;
    if ((!state.exploded || CFG.fitExplode) && state.activeSubs.size === SUB_NAMES.length) {
      const z = (typeof CFG.heroZoom === "number" && CFG.heroZoom > 0) ? Math.round(CFG.heroZoom) : 4;
      ex.puppy_web_zoom(BigInt(z));
    }
  }

  function fitVisible() {
    if (ex.puppy_web_vis_fit) ex.puppy_web_vis_fit();
    else ex.puppy_web_fit();
    applyHeroZoom();
  }

  function selectView(key) {
    runGuarded("view", () => {
      if (key === "home") {
        ex.puppy_web_set_camera_angles(
          BigInt(Math.round(CFG.yaw * 1000)),
          BigInt(Math.round(CFG.pitch * 1000)),
          0n
        );
      } else {
        ex.puppy_web_standard_view(BigInt(Number(key)));
      }
      fitVisible();
      ex.puppy_web_draw_now();
      setActiveViewBtn(key);
      wake();
    });
  }

  function buildSubButtons() {
    if (!(CFG.subNames && CFG.subNames.length >= 2)) return;
    subGroup.innerHTML = "";
    for (const nm of ["All", ...SUB_NAMES]) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.dataset.sub = nm;
      btn.setAttribute("aria-pressed", String(nm === "All"));
      btn.textContent = nm;
      subGroup.appendChild(btn);
    }
  }

  function syncSubUi() {
    const isAll = state.activeSubs.size === SUB_NAMES.length;
    subGroup.querySelectorAll("button[data-sub]").forEach((b) => {
      const s = b.dataset.sub;
      b.setAttribute("aria-pressed", String(s === "All" ? isAll : (!isAll && state.activeSubs.has(s))));
    });
  }

  function applySubVisibility() {
    if (!ex || !ex.puppy_web_part_set_vis || state.partCount <= 0) return;
    const isAll = state.activeSubs.size === SUB_NAMES.length;
    runGuarded("sub", () => {
      if (isAll) {
        ex.puppy_web_vis_reset();
      } else if (ex.puppy_web_part_set_vis_raw && ex.puppy_web_vis_commit) {
        for (let i = 0; i < state.partCount; i++) {
          const sub = state.partSubs[i] || "Torso";
          ex.puppy_web_part_set_vis_raw(BigInt(i), state.activeSubs.has(sub) ? 1n : 0n);
        }
        ex.puppy_web_vis_commit();
      } else {
        for (let i = 0; i < state.partCount; i++) {
          const sub = state.partSubs[i] || "Torso";
          ex.puppy_web_part_set_vis(BigInt(i), state.activeSubs.has(sub) ? 1n : 0n);
        }
      }
      fitVisible();
      ex.puppy_web_draw_now();
      syncSubUi();
      wake();
    });
  }

  function toggleSub(name) {
    if (!ex || state.fatal || state.contextLost) return;
    const prev = state.activeSubs;
    const next = new Set(prev);
    if (name === "All") {
      state.activeSubs = new Set(SUB_NAMES);
    } else if (next.size === SUB_NAMES.length) {
      // 1-click solo from All.
      state.activeSubs = new Set([name]);
    } else if (next.has(name)) {
      next.delete(name);
      state.activeSubs = next.size === 0 ? new Set(SUB_NAMES) : next;
    } else {
      next.add(name);
      state.activeSubs = next;
    }
    applySubVisibility();
    if (state.fatal || state.contextLost) {
      state.activeSubs = prev;
    }
  }

  function setExplode(on, instant) {
    if (!ex || !ex.puppy_web_set_explode || state.fatal || state.contextLost) return;
    if (!instant && state.exploded === !!on && state.explodeT0 === 0) return;
    const prev = state.exploded;
    state.exploded = !!on;
    const target = state.exploded ? 1 : 0;
    const ok = runGuarded("explode", () => {
      if (instant) {
        state.explodeStart = target;
        state.explodeTarget = target;
        state.explodeScale = target;
        state.explodeT0 = 0;
        ex.puppy_web_set_explode(BigInt(Math.round(target * 1000000)));
        fitVisible();
        ex.puppy_web_draw_now();
      } else {
        state.explodeStart = state.explodeScale;
        state.explodeTarget = target;
        state.explodeT0 = performance.now();
      }
      btnNormal.setAttribute("aria-pressed", String(!state.exploded));
      btnExplode.setAttribute("aria-pressed", String(state.exploded));
      wake(instant ? 320 : 420);
    });
    if (!ok) {
      state.exploded = prev;
      state.explodeT0 = 0;
    }
  }

  function syncActionUi() {
    animGroup.querySelectorAll("button[data-action]").forEach((b) => {
      b.setAttribute("aria-pressed", String(b.dataset.action === state.activeAction));
    });
    animGroup.querySelectorAll("button[data-anim]").forEach((b) => {
      b.setAttribute("aria-pressed", String(Number(b.dataset.anim) === state.activeAnim && !state.activeAction));
    });
  }

  function syncAnimUi() {
    if (!ex || state.activeAnim < 0) return;
    const clip = state.anims[state.activeAnim];
    if (!clip) return;
    const t = Number(ex.puppy_web_anim_time_ms());
    const p = Number(ex.puppy_web_anim_playing());
    if (!state.scrubbing && t !== state.lastTimeMs) {
      state.lastTimeMs = t;
      animScrub.value = String(t);
      animTimeEl.textContent = `${fmtSec(t)} / ${fmtSec(clip.dur)}s`;
    }
    if (p !== state.lastPlaying) {
      state.lastPlaying = p;
      btnPlay.textContent = p ? "Pause" : "Play";
      btnPlay.setAttribute("aria-pressed", String(!!p));
    }
  }

  function stopAnim() {
    runGuarded("stop", () => {
      state.activeAnim = -1;
      state.activeAction = "";
      state.activeActionStopAt = -1;
      state.stopAtMs = -1;
      state.resetOnStop = false;
      ex.puppy_web_anim_stop();
      animBar.hidden = true;
      state.lastTimeMs = -1;
      state.lastPlaying = -1;
      syncActionUi();
      ex.puppy_web_draw_now();
      wake();
    });
  }

  function showAnimBar(clip, t) {
    animScrub.max = String(Math.max(100, clip.dur));
    animScrub.value = String(t);
    animTimeEl.textContent = `${fmtSec(t)} / ${fmtSec(clip.dur)}s`;
    animBar.hidden = false;
    state.lastTimeMs = -1;
    state.lastPlaying = -1;
  }

  function selectAnim(idx) {
    if (!ex || state.fatal || state.contextLost) return;
    if (idx === state.activeAnim && idx >= 0 && !state.activeAction) {
      stopAnim();
      return;
    }
    if (idx < 0 || idx >= state.anims.length) return;
    runGuarded("anim", () => {
      state.activeAnim = idx;
      state.activeAction = "";
      state.activeActionStopAt = -1;
      state.stopAtMs = -1;
      state.resetOnStop = false;
      const clip = state.anims[idx];
      if (ex.puppy_web_set_motion_limits) ex.puppy_web_set_motion_limits(1n);
      showAnimBar(clip, 0);
      ex.puppy_web_anim_set(BigInt(idx), 0n, 0n);
      syncActionUi();
      syncAnimUi();
      ex.puppy_web_draw_now();
      wake();
    });
  }

  function findAnimIdx(candidates) {
    for (const cname of candidates) {
      if (state.animByName[cname] !== undefined) return state.animByName[cname];
    }
    return undefined;
  }

  const SQUAT_CLIP_NAMES = ["Squat110", "Open110", "Open160", "DeepSquat", "AssToGrass"];

  function runAction(actionId, seekMs) {
    if (!ex || state.fatal || state.contextLost) return;
    const hasSeek = typeof seekMs === "number";

    if (CFG.actions && CFG.actions.length > 0) {
      const act = CFG.actions.find((a) => a.id === actionId);
      if (!act) return;
      if (act.reset) {
        runGuarded("reset", () => {
          if (state.activeAnim >= 0 && state.activeActionStopAt > 0) {
            const curT = Number(ex.puppy_web_anim_time_ms());
            const dur = state.anims[state.activeAnim].dur;
            if (curT > 0 && curT < dur) {
              state.activeAction = actionId;
              state.stopAtMs = dur;
              state.resetOnStop = true;
              const t = hasSeek ? seekMs : curT;
              if (ex.puppy_web_set_motion_limits) ex.puppy_web_set_motion_limits(1n);
              ex.puppy_web_anim_set(BigInt(state.activeAnim), BigInt(Math.round(t)), hasSeek ? 0n : 1n);
              syncActionUi();
              syncAnimUi();
              ex.puppy_web_draw_now();
              wake();
              return;
            }
          }
          stopAnim();
        });
        return;
      }
      const idx = findAnimIdx(act.clips || []);
      if (idx === undefined) return;
      const clip = state.anims[idx];
      runGuarded("action", () => {
        if (ex.puppy_web_set_motion_limits) ex.puppy_web_set_motion_limits(1n);
        const stopAt = (typeof act.stopAt === "number") ? act.stopAt : -1;
        state.activeAnim = idx;
        state.activeAction = actionId;
        state.activeActionStopAt = stopAt;
        state.resetOnStop = false;
        state.stopAtMs = hasSeek ? -1 : stopAt;
        const t = hasSeek ? seekMs : (typeof act.startMs === "number" ? act.startMs : 0);
        const playFlag = hasSeek ? 0n : (act.playing === false ? 0n : 1n);
        showAnimBar(clip, t);
        ex.puppy_web_anim_set(BigInt(idx), BigInt(Math.round(t)), playFlag);
        syncActionUi();
        syncAnimUi();
        ex.puppy_web_draw_now();
        wake();
      });
      return;
    }

    if (actionId === "raise") {
      runGuarded("raise", () => {
        if (state.activeAnim >= 0) {
          const curName = state.anims[state.activeAnim].name;
          const curT = Number(ex.puppy_web_anim_time_ms());
          const dur = state.anims[state.activeAnim].dur;
          if (SQUAT_CLIP_NAMES.includes(curName) && curT > 0 && curT < dur) {
            state.activeAction = "raise";
            state.stopAtMs = dur;
            state.resetOnStop = true;
            const t = hasSeek ? seekMs : curT;
            if (ex.puppy_web_set_motion_limits) ex.puppy_web_set_motion_limits(1n);
            ex.puppy_web_anim_set(BigInt(state.activeAnim), BigInt(t), hasSeek ? 0n : 1n);
            syncActionUi();
            syncAnimUi();
            ex.puppy_web_draw_now();
            wake();
            return;
          }
        }
        stopAnim();
      });
      return;
    }

    const specs = {
      sq110: { clips: ["Squat110", "Open110"], startMs: 0, stopAt: 3300, playing: true },
      atg: { clips: ["Open160", "AssToGrass"], startMs: 0, stopAt: 3300, playing: true },
      walk: { clips: ["Walk", "RetimedStep"], startMs: 0, stopAt: -1, playing: true },
      hands: { clips: ["HandDemo"], startMs: 0, stopAt: -1, playing: true },
      service: { clips: ["Service"], startMs: 0, stopAt: -1, playing: true },
      gpu: { clips: ["GPUExchange"], startMs: 0, stopAt: -1, playing: true },
    };
    const spec = specs[actionId];
    if (!spec) return;
    const idx = findAnimIdx(spec.clips);
    if (idx === undefined) return;
    const clip = state.anims[idx];
    runGuarded("action", () => {
      if (ex.puppy_web_set_motion_limits) ex.puppy_web_set_motion_limits(1n);
      state.activeAnim = idx;
      state.activeAction = actionId;
      state.resetOnStop = false;
      state.stopAtMs = hasSeek ? -1 : spec.stopAt;
      const t = hasSeek ? seekMs : spec.startMs;
      const playFlag = hasSeek ? 0n : (spec.playing ? 1n : 0n);
      showAnimBar(clip, t);
      ex.puppy_web_anim_set(BigInt(idx), BigInt(Math.round(t)), playFlag);
      syncActionUi();
      syncAnimUi();
      ex.puppy_web_draw_now();
      wake();
    });
  }

  function buildActionButtons() {
    animGroup.innerHTML = "";
    if (CFG.actions && CFG.actions.length > 0) {
      for (const act of CFG.actions) {
        if (!act.reset && findAnimIdx(act.clips || []) === undefined) continue;
        const btn = document.createElement("button");
        btn.type = "button";
        btn.dataset.action = act.id;
        btn.setAttribute("aria-pressed", "false");
        btn.textContent = act.label;
        btn.addEventListener("click", () => runAction(act.id));
        animGroup.appendChild(btn);
      }
      return;
    }
    const cur = [
      ["sq110", "Squat 110°", ["Squat110", "Open110"]],
      ["atg", "Ass-to-Grass", ["Open160", "AssToGrass"]],
      ["raise", "Raise Up", SQUAT_CLIP_NAMES],
      ["walk", "Walk", ["Walk", "RetimedStep"]],
      ["hands", "Hand Demo", ["HandDemo"]],
      ["service", "Service", ["Service"]],
      ["gpu", "GPU Swap", ["GPUExchange"]],
    ];
    if (CFG.isShepherd && cur.some(([, , cnames]) => findAnimIdx(cnames) !== undefined)) {
      for (const [aid, label, cnames] of cur) {
        if (findAnimIdx(cnames) === undefined) continue;
        const btn = document.createElement("button");
        btn.type = "button";
        btn.dataset.action = aid;
        btn.setAttribute("aria-pressed", "false");
        btn.textContent = label;
        btn.addEventListener("click", () => runAction(aid));
        animGroup.appendChild(btn);
      }
      return;
    }
    for (let i = 0; i < state.anims.length; i++) {
      const btn = document.createElement("button");
      btn.type = "button";
      btn.dataset.anim = String(i);
      btn.setAttribute("aria-pressed", "false");
      btn.textContent = state.anims[i].name;
      btn.addEventListener("click", () => selectAnim(i));
      animGroup.appendChild(btn);
    }
  }

  function bindControls() {
    btnNormal.addEventListener("click", () => setExplode(false, false));
    btnExplode.addEventListener("click", () => setExplode(true, false));
    subGroup.addEventListener("click", (e) => {
      const btn = e.target.closest("button[data-sub]");
      if (btn) toggleSub(btn.dataset.sub);
    });
    viewGroup.addEventListener("click", (e) => {
      const btn = e.target.closest("button[data-view]");
      if (btn) selectView(btn.dataset.view);
    });
    btnOrtho.addEventListener("click", () => {
      runGuarded("ortho", () => {
        const next = !state.ortho;
        ex.puppy_web_set_ortho(next ? 1n : 0n);
        ex.puppy_web_draw_now();
        state.ortho = next;
        btnOrtho.setAttribute("aria-pressed", String(state.ortho));
        wake();
      });
    });
    btnStudio.addEventListener("click", () => {
      runGuarded("studio", () => {
        ex.puppy_web_set_studio(ex.puppy_web_viewport_mode() === 2n ? 0n : 1n);
        ex.puppy_web_draw_now();
        btnStudio.setAttribute("aria-pressed", String(ex.puppy_web_viewport_mode() === 2n));
        wake();
      });
    });
    btnGrid.addEventListener("click", () => {
      runGuarded("grid", () => {
        const next = !state.grid;
        ex.puppy_web_set_grid(next ? 1n : 0n);
        ex.puppy_web_draw_now();
        state.grid = next;
        btnGrid.setAttribute("aria-pressed", String(state.grid));
        wake();
      });
    });
    btnZoomIn.addEventListener("click", () => {
      runGuarded("zoom-in", () => {
        ex.puppy_web_zoom(2n);
        ex.puppy_web_draw_now();
        wake();
      });
    });
    btnZoomOut.addEventListener("click", () => {
      runGuarded("zoom-out", () => {
        ex.puppy_web_zoom(-2n);
        ex.puppy_web_draw_now();
        wake();
      });
    });
    btnFit.addEventListener("click", () => {
      runGuarded("fit", () => {
        fitVisible();
        ex.puppy_web_draw_now();
        wake();
      });
    });
    btnPlay.addEventListener("click", () => {
      if (state.activeAnim < 0) return;
      runGuarded("play", () => {
        state.stopAtMs = -1;
        state.resetOnStop = false;
        const curP = Number(ex.puppy_web_anim_playing());
        const curT = Number(ex.puppy_web_anim_time_ms());
        const clip = state.anims[state.activeAnim];
        const nextT = (!curP && curT >= clip.dur) ? 0 : curT;
        ex.puppy_web_anim_set(BigInt(state.activeAnim), BigInt(nextT), curP ? 0n : 1n);
        syncAnimUi();
        ex.puppy_web_draw_now();
        wake();
      });
    });
    btnAnimReset.addEventListener("click", () => stopAnim());
    animScrub.addEventListener("pointerdown", () => { state.scrubbing = true; });
    animScrub.addEventListener("pointerup", () => { state.scrubbing = false; });
    animScrub.addEventListener("change", () => { state.scrubbing = false; });
    animScrub.addEventListener("input", () => {
      if (state.activeAnim < 0) return;
      runGuarded("scrub", () => {
        state.stopAtMs = -1;
        state.resetOnStop = false;
        const t = Number(animScrub.value);
        const clip = state.anims[state.activeAnim];
        animTimeEl.textContent = `${fmtSec(t)} / ${fmtSec(clip.dur)}s`;
        state.lastTimeMs = t;
        ex.puppy_web_anim_set(BigInt(state.activeAnim), BigInt(Math.round(t)), 0n);
        syncAnimUi();
        ex.puppy_web_draw_now();
        wake();
      });
    });
  }

  function tick() {
    state.rafId = 0;
    if (!ex || state.fatal || state.contextLost || !state.inView || document.hidden) return;
    let keepRunning = false;
    try {
      if (state.explodeT0 > 0) {
        const p = Math.min(1, (performance.now() - state.explodeT0) / 320);
        const eased = 1 - Math.pow(1 - p, 3);
        state.explodeScale = state.explodeStart + (state.explodeTarget - state.explodeStart) * eased;
        if (ex.puppy_web_set_explode) {
          ex.puppy_web_set_explode(BigInt(Math.round(state.explodeScale * 1000000)));
          // Long axial stacks can extend far beyond the assembled bounds.
          // Follow the moving bounds only when the model requests it.
          if (CFG.fitExplode) fitVisible();
        }
        if (p >= 1) {
          state.explodeT0 = 0;
          state.explodeScale = state.explodeTarget;
        }
      }
      ex.puppy_web_step();
      if (state.stopAtMs >= 0 && state.activeAnim >= 0) {
        const t = Number(ex.puppy_web_anim_time_ms());
        const p = Number(ex.puppy_web_anim_playing());
        if (state.resetOnStop) {
          if (t >= state.stopAtMs - 40 || (state.lastTimeMs > 500 && t < state.lastTimeMs) || !p) {
            stopAnim();
          }
        } else if (t >= state.stopAtMs) {
          const target = state.stopAtMs;
          state.stopAtMs = -1;
          ex.puppy_web_anim_set(BigInt(state.activeAnim), BigInt(target), 0n);
          ex.puppy_web_draw_now();
        }
      }
      const pPtr = ex.puppy_web_picked_label();
      const picked = pPtr ? host.readCString(pPtr) : "";
      if (picked !== state.lastPicked) {
        state.lastPicked = picked;
        pickedEl.textContent = picked;
      }
      syncAnimUi();
      const animPlaying = state.activeAnim >= 0 && Number(ex.puppy_web_anim_playing()) !== 0;
      keepRunning = state.explodeT0 > 0
        || animPlaying
        || !!(host && (host.hasQueuedEvents || host.isPointerDown))
        || performance.now() < state.wakeUntil;
    } catch (err) {
      handleFatal("tick", err);
      return;
    }
    if (keepRunning && !state.rafId && !state.fatal && !state.contextLost && state.inView && !document.hidden) {
      state.rafId = requestAnimationFrame(tick);
    }
  }

  window.__puppyVizReady = (async () => {
    try {
      // Start from the inexpensive preview on every phone navigation. A tab
      // killed by the OS can't catch an exception or reliably save a flag.
      if (mobile && launch) {
        viewer.hidden = true;
        preview.hidden = false;
        await new Promise(resolve => launch.addEventListener("click", resolve, {once: true}));
        preview.hidden = true;
        viewer.hidden = false;
        await new Promise(resolve => requestAnimationFrame(resolve));
      }
      bindControls();
      host = createPuppyCadHost({
        canvas,
        lowMemory: mobile,
        webgpu: null,
        onTitle() {},
        onLog(fd, text) {
          if (fd === 2) console.warn("[PuppyCAD]", text.trimEnd());
        },
        onEvent() { wake(); },
        onContextLost() {
          state.contextLost = true;
          if (state.rafId) {
            cancelAnimationFrame(state.rafId);
            state.rafId = 0;
          }
          showError("WebGL context lost — reload view to restore");
        },
        shouldIgnoreKey(e) {
          const el = document.activeElement;
          if (!el) return false;
          if (el.tagName === "INPUT" || el.tagName === "TEXTAREA" || el.tagName === "SELECT") return true;
          if (el.tagName === "BUTTON" && (e.code === "Space" || e.code === "Enter")) return true;
          return false;
        },
      });
      const mod = await WebAssembly.compile(await gunzipB64(WASM_B64));
      const inst = await WebAssembly.instantiate(mod, host.imports);
      host.attachInstance(inst);
      ex = inst.exports;
      host.vfs.writeFile("/design.pcad", await gunzipB64(PCAD_B64));
      ex.puppy_web_set_embed_mode(1n);
      applyThemeBg();
      const pathPtr = host.allocCString("/design.pcad");
      let ok = 0;
      if (typeof ex.puppy_web_open_stage === "function") {
        const yieldFrame = () => new Promise((r) => setTimeout(r, 0));
        const stages = [
          [0, "Decoding CAD…"],
          [1, "Solving assembly…"],
          [2, "Building 3D mesh…"],
          [3, "Uploading scene…"],
        ];
        ok = 1;
        for (const [st, label] of stages) {
          let r = 2n;
          while (r === 2n) {
            let txt = label;
            if (st === 2 && typeof ex.puppy_web_open_progress === "function") {
              const pct = Number(ex.puppy_web_open_progress());
              if (pct > 0 && pct < 100) txt = `${label} ${pct}%`;
            }
            statusEl.textContent = txt;
            await yieldFrame();
            if (state.contextLost) return false;
            r = ex.puppy_web_open_stage(BigInt(st), pathPtr);
            if (!r) {
              ok = 0;
              break;
            }
          }
          if (st === 0) host.vfs.deleteFile("/design.pcad");
          if (!ok) break;
        }
      } else {
        ok = ex.puppy_web_open(pathPtr);
        host.vfs.deleteFile("/design.pcad");
      }
      if (!ok) {
        const errPtr = ex.puppy_web_last_error ? ex.puppy_web_last_error() : 0n;
        throw new Error((errPtr && host.readCString(errPtr)) || "Failed to open embedded PCAD file");
      }

      // Register subsystem mapping and explode vectors by canonical catalog part index.
      if (ex.puppy_web_part_count) {
        state.partCount = Number(ex.puppy_web_part_count());
        state.partNames = [];
        state.partSubs = [];
        const hasSubs = CFG.subs && Object.keys(CFG.subs).length > 0;
        const hasExp = CFG.explode && Object.keys(CFG.explode).length > 0;
        const subSet = new Set();
        let catalogIds = null;
        if (ex.puppy_web_part_catalog_json) {
          try {
            const cp = ex.puppy_web_part_catalog_json();
            const raw = cp ? host.readCString(cp) : "";
            if (raw) {
              const parsed = JSON.parse(raw);
              if (Array.isArray(parsed) && parsed.length === state.partCount) {
                catalogIds = parsed.map((e) => (e && e.id ? String(e.id) : ""));
              }
            }
          } catch (_) {}
        }
        for (let i = 0; i < state.partCount; i++) {
          const nm = catalogIds
            ? catalogIds[i]
            : (() => {
                const np = ex.puppy_web_part_name(BigInt(i));
                return np ? host.readCString(np) : "";
              })();
          state.partNames.push(nm);
          const sub = (hasSubs && CFG.subs[nm]) ? CFG.subs[nm] : "Torso";
          state.partSubs.push(sub);
          if (hasSubs) subSet.add(sub);
          if (hasExp && ex.puppy_web_set_explode_offset && CFG.explode[nm]) {
            const v = CFG.explode[nm];
            ex.puppy_web_set_explode_offset(
              BigInt(i),
              BigInt(Math.round(v[0] * 1000000)),
              BigInt(Math.round(v[1] * 1000000)),
              BigInt(Math.round(v[2] * 1000000))
            );
          }
        }
        if (subSet.size >= 2) {
          subBar.hidden = false;
        } else if (hasExp) {
          subBar.hidden = false;
          subGroup.hidden = true;
        }
      }

      ex.puppy_web_set_camera_angles(
        BigInt(Math.round(CFG.yaw * 1000)),
        BigInt(Math.round(CFG.pitch * 1000)),
        0n
      );
      host.enqueueResize();
      applyHeroZoom();
      ex.puppy_web_draw_now();

      const n = Number(ex.puppy_web_anim_count());
      state.anims = [];
      state.animByName = {};
      for (let i = 0; i < n; i++) {
        const namePtr = ex.puppy_web_anim_name(BigInt(i));
        const name = namePtr ? host.readCString(namePtr) : `Anim ${i + 1}`;
        const dur = Number(ex.puppy_web_anim_duration_ms(BigInt(i)));
        state.anims.push({ name, dur });
        state.animByName[name] = i;
      }
      buildSubButtons();
      btnAnimReset.textContent = CFG.resetLabel || "Stand";
      buildActionButtons();

      if (CFG.focus && SUB_NAMES.includes(CFG.focus) && state.partCount > 0) {
        toggleSub(CFG.focus);
      }
      if (CFG.explodeOn) {
        setExplode(true, true);
      }
      if (CFG.action) {
        let seekMs = typeof CFG.seekMs === "number" ? CFG.seekMs : undefined;
        if (seekMs === undefined) {
          if (CFG.actions && CFG.actions.length > 0) {
            const act = CFG.actions.find((a) => a.id === CFG.action);
            if (act && typeof act.stopAt === "number" && act.stopAt >= 0) seekMs = act.stopAt;
          } else if (CFG.action === "atg" || CFG.action === "sq110") {
            seekMs = 3300;
          }
        }
        runAction(CFG.action, seekMs);
      }

      statusEl.hidden = true;
      btnStudio.hidden = !ex.puppy_web_viewport_mode?.();
      state.ready = true;
      window.__puppyViz = {
        state,
        get exports() { return ex; },
        get host() { return host; },
        selectView,
        selectAnim,
        setExplode,
        toggleSub,
        runAction,
        applyThemeBg,
        wake,
      };

      matchMedia("(prefers-color-scheme: dark)").addEventListener("change", applyThemeBg);
      new MutationObserver(applyThemeBg).observe(document.documentElement, {
        attributes: true,
        attributeFilter: ["class", "style", "data-theme"],
      });

      if (typeof IntersectionObserver === "function") {
        const rootEl = document.getElementById("puppy-viz") || stage;
        new IntersectionObserver((entries) => {
          for (const entry of entries) {
            state.inView = entry.isIntersecting;
            if (state.inView) {
              wake();
            } else if (state.rafId) {
              cancelAnimationFrame(state.rafId);
              state.rafId = 0;
            }
          }
        }, { threshold: 0.01 }).observe(rootEl);
      }
      document.addEventListener("visibilitychange", () => {
        if (!document.hidden && state.inView) {
          wake();
        } else if (document.hidden && state.rafId) {
          cancelAnimationFrame(state.rafId);
          state.rafId = 0;
        }
      });

      wake(120);
      return true;
    } catch (err) {
      console.error("[PuppyCAD Viz init]", err);
      showError(String(err && err.message ? err.message : err));
      if (preview && launch) return false;
      throw err;
    }
  })();
})();
</script>
</body>
</html>
"""


def main() -> int:
    ap = argparse.ArgumentParser(description="Pack a .pcad file and PuppyCAD WASM into a single-file T3 viz HTML.")
    ap.add_argument("input", type=pathlib.Path, help="Input .pcad or .pcad.ir file")
    ap.add_argument("output", type=pathlib.Path, help="Output self-contained .html path")
    ap.add_argument("--title", default=None, help="HTML title")
    ap.add_argument("--wasm", type=pathlib.Path, default=REPO_ROOT / "workdir/flexscript/web/puppycad.wasm")
    ap.add_argument("--host", type=pathlib.Path, default=REPO_ROOT / "web/puppycad-host.js")
    ap.add_argument("--yaw", type=float, default=-35.0, help="Initial camera yaw in degrees")
    ap.add_argument("--pitch", type=float, default=22.0, help="Initial camera pitch in degrees")
    ap.add_argument("--height", type=int, default=440, help="Desktop stage height in CSS pixels")
    ap.add_argument("--meta", type=pathlib.Path, default=None, help="Optional .viz.json sidecar metadata (auto-detected next to input)")
    ap.add_argument("--focus", default=None, help="Initial subsystem solo focus")
    ap.add_argument("--explode", action="store_true", help="Start in exploded view")
    ap.add_argument("--action", default=None, help="Initial motion action id")
    ap.add_argument("--seek-ms", type=int, default=None, help="Optional initial timestamp in ms for --action")
    ap.add_argument("--compresslevel", type=int, default=6, choices=range(1, 10), help="gzip compression level (default 6)")
    args = ap.parse_args()

    if not args.input.is_file():
        sys.exit(f"Input file not found: {args.input}")
    if not args.wasm.is_file():
        sys.exit(f"WASM file not found: {args.wasm} (run flexscript build --target wasm32 first)")
    if not args.host.is_file():
        sys.exit(f"Host JS not found: {args.host}")

    title = args.title or f"{args.input.stem} · PuppyCAD WASM"
    wasm_b64, wasm_raw, wasm_gz, wasm_cached = b64_gz_cached(args.wasm, compresslevel=args.compresslevel)
    pcad_b64, pcad_raw, pcad_gz = b64_gz(args.input, compresslevel=args.compresslevel)
    host_js = inline_host_js(args.host, args.wasm.parent / "engine")
    meta_path = args.meta if args.meta is not None else auto_viz_meta_path(args.input)
    if meta_path is not None and not meta_path.is_file():
        sys.exit(f"Metadata file not found: {meta_path}")
    meta = build_viz_meta(dump_assembly_instances(args.input), meta_path=meta_path)
    cfg_json = json.dumps({
        "yaw": args.yaw,
        "pitch": args.pitch,
        "height": args.height,
        "isShepherd": meta["isShepherd"],
        "heroZoom": meta.get("heroZoom", meta["isShepherd"]),
        "fitExplode": meta.get("fitExplode", False),
        "subNames": meta.get("subNames", []),
        "subs": meta["subs"],
        "explode": meta["explode"],
        "actions": meta.get("actions", []),
        "resetLabel": meta.get("resetLabel", "Stand"),
        "focus": args.focus,
        "explodeOn": bool(args.explode),
        "action": args.action,
        "seekMs": args.seek_ms,
    }, separators=(",", ":"))

    sub_kinds = len(set(meta["subs"].values()))
    sub_bar_attr = "" if (sub_kinds >= 2 or meta["explode"]) else " hidden"
    sub_group_attr = "" if sub_kinds >= 2 else " hidden"

    doc = (
        HTML_TEMPLATE.replace("__TITLE__", html.escape(title))
        .replace("__HEIGHT__", str(int(args.height)))
        .replace("__SUB_BAR_ATTR__", sub_bar_attr)
        .replace("__SUB_GROUP_ATTR__", sub_group_attr)
        .replace("__HOST_JS__", host_js)
        .replace("__CONFIG_JSON__", cfg_json)
        .replace("__WASM_B64__", wasm_b64)
        .replace("__PCAD_B64__", pcad_b64)
    )
    args.output.parent.mkdir(parents=True, exist_ok=True)
    args.output.write_text(doc, encoding="utf-8")
    cache_tag = "cached" if wasm_cached else "fresh"
    print(
        f"Wrote {args.output} ({len(doc):,} bytes) | "
        f"wasm {wasm_raw:,}->{wasm_gz:,}B gz ({cache_tag}) | pcad {pcad_raw:,}->{pcad_gz:,}B gz | "
        f"subs={len(meta['subs'])} explode={len(meta['explode'])}"
    )
    return 0


if __name__ == "__main__":
    raise SystemExit(main())
