#!/usr/bin/env python3
"""Build Shepherd-150-Full-Viz.pcad combining the GPU-internal robot with the 28 mm rearward-knee Deep-Concept legs and limit-compliant AssToGrass, Walk (retargeted), Service, GPUExchange, and HeadSweep clips."""

import argparse
import copy
import hashlib
import json
import math
import pathlib
import subprocess
import sys
import tempfile

import numpy as np

PUPPYCAD_BIN = pathlib.Path("workdir/flexscript/puppycad")
BASE_PCAD = pathlib.Path("workdir/shepherd-150/puppycad-web/projects/Shepherd-150-GPU-internal.pcad")
BASE_PCAD_IR = pathlib.Path("/home/teppo/Work/my/designs/shepherd/electronics/gpu/internal/Shepherd-150-GPU-internal.pcad.ir")
DEEP_CONCEPT_IR = pathlib.Path("/home/teppo/Work/my/designs/shepherd/r34/wide-squat/Shepherd-150-Deep-Concept.pcad.ir")
A1_IR = pathlib.Path("/home/teppo/Work/my/designs/shepherd/electronics/a1/Shepherd-150-A1.pcad.ir")
POWER_DETAIL_IR = pathlib.Path("/home/teppo/Work/my/designs/shepherd/electronics/power/integrated/Shepherd-150-Power.pcad.ir")
HAND_OPT12_IR = pathlib.Path("/home/teppo/Work/my/designs/shepherd/hand/Shepherd-Hand-Optimal12.pcad.ir")
HAND_OPT12_VIZ = pathlib.Path("/home/teppo/Work/my/designs/shepherd/hand/Shepherd-Hand-Optimal12.viz.json")
OUT_PCAD = pathlib.Path("workdir/shepherd-150/puppycad-web/projects/Shepherd-150-Full-Viz.pcad")

LEG_PART_IDS = ("part-LeftThigh", "part-RightThigh", "part-LeftShin", "part-RightShin")
LEG_INST_IDS = tuple(
    f"{side}{name}"
    for side in ("Left", "Right")
    for name in (
        "KneePitchShell",
        "KneePitchNose",
        "KneePitchLiner",
        "KneePitchCollar",
        "KneePitchCrossRoller",
        "KneePitchPilotBearing",
        "KneePitchCarrier",
        "Shin",
    )
)
LEG_CONN_IDS = tuple(
    f"mate-{prefix}{side}{suffix}"
    for side in ("Left", "Right")
    for prefix, suffix in (
        ("Mount", "KneePitchShell-a"),
        ("Mount", "AnkleUpperDriveShell-a"),
        ("Mount", "AnkleLowerDriveShell-a"),
        ("Mount", "ShinGuard-a"),
        ("", "AnklePitch-a"),
    )
)
LEG_LIMIT_MATE_IDS = ("mate-LeftHipPitch", "mate-RightHipPitch", "mate-LeftKneePitch", "mate-RightKneePitch")

KEEP_UNDER_CC = {
    "ComputeCarrier",
    "ModulePost0",
    "ModulePost1",
    "ModulePost2",
    "ModulePost3",
    "RadxaCM5",
    "RK3588S",
    "ThermalPad",
    "HeatSink",
    "MemoryA",
    "MemoryB",
    "PowerIC",
    "Powerstage",
    "Undersidememory",
    "ModuleHead0",
    "ModuleHead1",
    "ModuleHead2",
    "ModuleHead3",
}


def upgrade_power_board_models(base_doc: dict, power_detail_doc: dict) -> None:
    dst_boards = {b["id"]: b for b in base_doc["electrical"]["boards"]}
    src_boards = {b["id"]: b for b in power_detail_doc["electrical"]["boards"]}
    for bid in ("board-P1", "board-B1", "board-C1", "board-R1"):
        dst_b = dst_boards[bid]
        src_b = src_boards[bid]
        dst_pl = dst_b["placements"]
        src_pl = src_b["placements"]
        assert len(dst_pl) == len(src_pl), f"{bid} placement count mismatch: {len(dst_pl)} vs {len(src_pl)}"
        for dp, sp in zip(dst_pl, src_pl):
            assert dp["component_id"] == sp["component_id"], (
                f"{bid} component mismatch: {dp['component_id']} vs {sp['component_id']}"
            )
            dp["model3d"] = copy.deepcopy(sp["model3d"])


def integrate_real_a1_pcb(base_doc: dict, a1_doc: dict) -> None:
    pfx = "A1-"
    base_e = base_doc["electrical"]
    a1_e = a1_doc["electrical"]
    bd = base_doc["items"][0]["data"]

    # 1. Merge A1 electrical records with "A1-" prefix to avoid cmp-PS1/cmp-Y1 and net/class/sheet ID collisions.
    for nc in a1_e.get("net_classes", []):
        nc_copy = copy.deepcopy(nc)
        nc_copy["id"] = pfx + nc_copy["id"]
        if nc_copy.get("name"):
            nc_copy["name"] = pfx + nc_copy["name"]
        base_e.setdefault("net_classes", []).append(nc_copy)

    for comp in a1_e.get("components", []):
        c_copy = copy.deepcopy(comp)
        c_copy["id"] = pfx + c_copy["id"]
        if c_copy.get("reference"):
            c_copy["reference"] = pfx + c_copy["reference"]
        base_e.setdefault("components", []).append(c_copy)

    for net in a1_e.get("nets", []):
        n_copy = copy.deepcopy(net)
        n_copy["id"] = pfx + n_copy["id"]
        if n_copy.get("name"):
            n_copy["name"] = pfx + n_copy["name"]
        if n_copy.get("class_id"):
            n_copy["class_id"] = pfx + n_copy["class_id"]
        for ep in n_copy.get("endpoints", []):
            if ep.get("component_id"):
                ep["component_id"] = pfx + ep["component_id"]
        base_e.setdefault("nets", []).append(n_copy)

    for sheet in a1_e.get("sheets", []):
        s_copy = copy.deepcopy(sheet)
        s_copy["id"] = pfx + s_copy["id"]
        if s_copy.get("name"):
            s_copy["name"] = "A1 " + s_copy["name"]
        for pl in s_copy.get("placements", []):
            if pl.get("id"):
                pl["id"] = pfx + pl["id"]
            if pl.get("component_id"):
                pl["component_id"] = pfx + pl["component_id"]
        for conn in s_copy.get("connections", []):
            for end in conn.get("ends", []):
                if end.get("symbol_id"):
                    end["symbol_id"] = pfx + end["symbol_id"]
        base_e.setdefault("sheets", []).append(s_copy)

    a1_board = copy.deepcopy(a1_e["boards"][0])
    assert a1_board["id"] == "pcb-shepherd-150", f"Unexpected A1 board id: {a1_board['id']!r}"
    for pl in a1_board.get("placements", []):
        if pl.get("component_id"):
            pl["component_id"] = pfx + pl["component_id"]
    for key in ("tracks", "vias", "zones"):
        for feat in a1_board.get(key, []):
            if feat.get("net_id"):
                feat["net_id"] = pfx + feat["net_id"]
    base_e.setdefault("boards", []).append(a1_board)

    for key in ("boards", "components", "nets", "net_classes", "sheets"):
        ids = [entry["id"] for entry in base_e.get(key, [])]
        assert len(ids) == len(set(ids)), f"Duplicate IDs in electrical.{key}"
    comp_ids = {c["id"] for c in base_e["components"]}
    for b in base_e["boards"]:
        for pl in b.get("placements", []):
            assert pl["component_id"] in comp_ids, (
                f"Board {b['id']} placement references missing component {pl['component_id']}"
            )

    # 2. Replace part-ComputeCarrier with the chamfered real A1 PCB substrate part.
    a1_part = copy.deepcopy(a1_doc["items"][0])
    assert a1_part["id"] == "part-ComputeCarrier", f"Unexpected A1 item id: {a1_part['id']!r}"
    assert a1_part.get("pcbBoardId") == "pcb-shepherd-150", f"Unexpected pcbBoardId: {a1_part.get('pcbBoardId')!r}"
    cc_item_idx = next(idx for idx, it in enumerate(base_doc["items"]) if it.get("id") == "part-ComputeCarrier")
    base_doc["items"][cc_item_idx] = a1_part

    # 3. Remove the 40 blocky CAD proxy instances on ComputeCarrier.
    pm_all = {i["id"] for i in bd["instances"] if i.get("group") in ("Perception", "Motion control")}
    remove_ids = pm_all - KEEP_UNDER_CC
    assert len(remove_ids) == 40, f"Expected 40 proxy instances to remove, got {len(remove_ids)}: {sorted(remove_ids)}"

    bad_mates = [
        m["id"]
        for m in bd.get("mates", [])
        if (m["a"]["instanceId"] in remove_ids and m["b"]["instanceId"] not in remove_ids)
        or (
            m["b"]["instanceId"] in remove_ids
            and m["a"]["instanceId"] not in remove_ids
            and m["a"]["instanceId"] != "ComputeCarrier"
        )
    ]
    assert not bad_mates, f"Unexpected mates crossing remove boundary: {bad_mates}"

    bd["instances"] = [i for i in bd["instances"] if i["id"] not in remove_ids]
    keep_inst_ids = {i["id"] for i in bd["instances"]}
    bd["mates"] = [
        m for m in bd.get("mates", []) if m["a"]["instanceId"] in keep_inst_ids and m["b"]["instanceId"] in keep_inst_ids
    ]
    keep_conn_ids = {m[end]["connectorId"] for m in bd["mates"] for end in ("a", "b")}
    bd["connectors"] = [c for c in bd.get("connectors", []) if c["id"] in keep_conn_ids]

    mech = base_doc.get("mechanical")
    if mech:
        mech["connections"] = [
            c
            for c in mech.get("connections", [])
            if c["a"]["instanceId"] in keep_inst_ids and c["b"]["instanceId"] in keep_inst_ids
        ]
        inst_part = {i["id"]: i["partId"] for i in bd["instances"]}
        used_if_pairs = {
            (inst_part[c[end]["instanceId"]], c[end]["interface"])
            for c in mech["connections"]
            for end in ("a", "b")
        }
        kept_ifs = [q for q in mech.get("interfaces", []) if (q["partId"], q["name"]) in used_if_pairs]
        for j, q in enumerate(kept_ifs):
            q["id"] = f"if-{j}"
        mech["interfaces"] = kept_ifs

    used_part_ids = {i["partId"] for i in bd["instances"]}
    base_doc["items"] = [base_doc["items"][0]] + [it for it in base_doc["items"][1:] if it["id"] in used_part_ids]

    # 4. Transform ComputeCarrier local frame: u = -x + 50, v = -y + 48, w = z + 0.8, rotZ += 180 deg.
    cc = next(i for i in bd["instances"] if i["id"] == "ComputeCarrier")
    rot = cc["transform"]["rotation"]
    assert rot == {"x": 0.0, "y": 0.0, "z": 0.0}, f"Unexpected ComputeCarrier rotation: {rot}"
    tr = cc["transform"]["translation"]
    tr["x"] = round(tr["x"] + 50.0, 6)
    tr["y"] = round(tr["y"] + 48.0, 6)
    tr["z"] = round(tr["z"] - 0.8, 6)
    cc["transform"]["rotation"] = {"x": 0.0, "y": 0.0, "z": 180.0}

    cc_conns = [c for c in bd["connectors"] if c.get("instanceId") == "ComputeCarrier"]
    assert len(cc_conns) == 5, f"Expected 5 ComputeCarrier connectors, got {[c['id'] for c in cc_conns]}"
    for c in cc_conns:
        cr = c["rotation"]
        assert cr["x"] == 0.0 and cr["y"] == 0.0, f"Unexpected connector rotation on {c['id']}: {cr}"
        p = c["position"]
        c["position"] = {
            "x": round(-p["x"] + 50.0, 6),
            "y": round(-p["y"] + 48.0, 6),
            "z": round(p["z"] + 0.8, 6),
        }
        cr["z"] = (cr["z"] + 180.0) % 360.0

    if mech:
        for q in mech.get("interfaces", []):
            if q.get("partId") == "part-ComputeCarrier":
                o = q["origin"]
                q["origin"] = {
                    "x": round(-o["x"] + 50.0, 6),
                    "y": round(-o["y"] + 48.0, 6),
                    "z": round(o["z"] + 0.8, 6),
                }
                for vec_key in ("axis", "uAxis"):
                    if vec_key in q and q[vec_key] is not None:
                        v = q[vec_key]
                        q[vec_key] = {
                            "x": round(-v["x"], 6) if v["x"] else 0.0,
                            "y": round(-v["y"], 6) if v["y"] else 0.0,
                            "z": v["z"],
                        }


def dump_pcad(path: pathlib.Path) -> dict:
    out = subprocess.check_output([str(PUPPYCAD_BIN), "--dump", str(path)], text=True)
    return json.loads(out)


def downsample_clip(clip: dict, step: int, new_name: str, new_id: str, extra_ts: list[int] | None = None) -> dict:
    c = copy.deepcopy(clip)
    c["name"] = new_name
    c["id"] = new_id
    dur = int(c.get("durationMs", 0))
    must_ts = {0, dur}
    if extra_ts:
        must_ts.update(extra_ts)
    new_tracks = []
    for tr in c.get("tracks", []):
        kfs = tr.get("keyframes", [])
        if len(kfs) <= 2:
            new_tracks.append(tr)
            continue
        keep_idx = {0, len(kfs) - 1}
        for i in range(0, len(kfs), step):
            keep_idx.add(i)
        for target_t in must_ts:
            closest_i = min(range(len(kfs)), key=lambda i: abs(kfs[i]["t"] - target_t))
            keep_idx.add(closest_i)
        tr_copy = copy.deepcopy(tr)
        tr_copy["keyframes"] = [kfs[i] for i in sorted(keep_idx)]
        new_tracks.append(tr_copy)
    c["tracks"] = new_tracks
    return c


def find_anim(data: dict, name: str) -> dict:
    for a in data.get("animations", []):
        if a.get("name") == name:
            return a
    raise RuntimeError(f"Animation {name!r} not found")


def find_deepest_t(clip: dict) -> int:
    for tr in clip.get("tracks", []):
        if tr.get("mateId") == "mate-Base":
            kfs = tr.get("keyframes", [])
            if kfs:
                best = min(kfs, key=lambda k: k["position"][2])
                return int(best["t"])
    return int(clip.get("durationMs", 0)) // 2


def validate_clip_limits(bd: dict, clip: dict) -> None:
    mates = {m["id"]: m for m in bd.get("mates", [])}
    acts = {a["mateId"]: a for a in bd.get("actuators", []) if a.get("mateId") and a.get("commandRange")}
    clip_name = clip.get("name", "<unnamed>")
    for tr in clip.get("tracks", []):
        mid = tr.get("mateId")
        mate = mates.get(mid)
        if mate is None:
            raise RuntimeError(f"Clip {clip_name} references missing mate {mid!r}")
        lim = mate.get("limits")
        act_range = acts[mid]["commandRange"] if mid in acts else None
        for kf in tr.get("keyframes", []):
            for field in ("angle", "distanceMm"):
                if field in kf:
                    val = float(kf[field])
                    if lim and len(lim) == 2:
                        lo, hi = min(float(lim[0]), float(lim[1])), max(float(lim[0]), float(lim[1]))
                        if val < lo - 1e-4 or val > hi + 1e-4:
                            raise RuntimeError(
                                f"Clip {clip_name} mate {mid} {field}={val} at t={kf.get('t')}ms "
                                f"exceeds limits [{lo}, {hi}]"
                            )
                    if field == "angle" and act_range is not None:
                        rlo, rhi = float(act_range["minDeg"]), float(act_range["maxDeg"])
                        if val < rlo or val > rhi:
                            raise RuntimeError(
                                f"Clip {clip_name} mate {mid} angle={val} at t={kf.get('t')}ms "
                                f"exceeds actuator commandRange [{rlo}, {rhi}]"
                            )


def upgrade_deep_squat_legs(base_doc: dict, deep_doc: dict) -> None:
    """Apply the 28 mm rearward-knee Deep-Concept leg geometry diff onto base_doc."""
    # 1. Replace the 4 thigh/shin part definitions.
    deep_items = {it["id"]: it for it in deep_doc["items"] if it.get("id") in LEG_PART_IDS}
    assert set(deep_items) == set(LEG_PART_IDS), f"Missing leg parts in deep_doc: {set(LEG_PART_IDS) - set(deep_items)}"
    replaced_parts = 0
    for idx, it in enumerate(base_doc["items"]):
        pid = it.get("id")
        if pid in deep_items:
            base_doc["items"][idx] = copy.deepcopy(deep_items[pid])
            replaced_parts += 1
    assert replaced_parts == len(LEG_PART_IDS), f"Expected {len(LEG_PART_IDS)} replaced leg parts, got {replaced_parts}"

    bd = base_doc["items"][0]["data"]
    dd = deep_doc["items"][0]["data"]

    # 2. Update the 16 knee/shin instance standing transforms (y: 0.0 -> 28.0 mm).
    deep_insts = {i["id"]: i for i in dd["instances"] if i.get("id") in LEG_INST_IDS}
    assert set(deep_insts) == set(LEG_INST_IDS), f"Missing leg instances in deep_doc: {set(LEG_INST_IDS) - set(deep_insts)}"
    updated_insts = 0
    for inst in bd["instances"]:
        iid = inst.get("id")
        if iid in deep_insts:
            inst["transform"] = copy.deepcopy(deep_insts[iid]["transform"])
            updated_insts += 1
    assert updated_insts == len(LEG_INST_IDS), f"Expected {len(LEG_INST_IDS)} updated leg instances, got {updated_insts}"

    # 3. Update ONLY the 10 shifted leg connectors (do NOT copy unrelated connectors that differ on GPU-internal).
    deep_conns = {c["id"]: c for c in dd["connectors"] if c.get("id") in LEG_CONN_IDS}
    assert set(deep_conns) == set(LEG_CONN_IDS), f"Missing leg connectors in deep_doc: {set(LEG_CONN_IDS) - set(deep_conns)}"
    updated_conns = 0
    for conn in bd["connectors"]:
        cid = conn.get("id")
        if cid in deep_conns:
            dc = deep_conns[cid]
            conn["position"] = copy.deepcopy(dc["position"])
            conn["rotation"] = copy.deepcopy(dc["rotation"])
            updated_conns += 1
    assert updated_conns == len(LEG_CONN_IDS), f"Expected {len(LEG_CONN_IDS)} updated leg connectors, got {updated_conns}"

    # 4. Update the 4 hip/knee mate joint limits and matching actuator commandRanges.
    deep_mates = {m["id"]: m for m in dd["mates"] if m.get("id") in LEG_LIMIT_MATE_IDS}
    assert set(deep_mates) == set(LEG_LIMIT_MATE_IDS), (
        f"Missing leg mates in deep_doc: {set(LEG_LIMIT_MATE_IDS) - set(deep_mates)}"
    )
    updated_mates = 0
    for mate in bd["mates"]:
        mid = mate.get("id")
        if mid in deep_mates:
            mate["limits"] = copy.deepcopy(deep_mates[mid]["limits"])
            updated_mates += 1
    assert updated_mates == len(LEG_LIMIT_MATE_IDS), f"Expected {len(LEG_LIMIT_MATE_IDS)} updated mate limits, got {updated_mates}"

    deep_acts = {a["mateId"]: a for a in dd.get("actuators", []) if a.get("mateId") in LEG_LIMIT_MATE_IDS}
    assert set(deep_acts) == set(LEG_LIMIT_MATE_IDS), (
        f"Missing leg actuators in deep_doc: {set(LEG_LIMIT_MATE_IDS) - set(deep_acts)}"
    )
    updated_acts = 0
    for act in bd.get("actuators", []):
        mid = act.get("mateId")
        if mid in deep_acts and "commandRange" in deep_acts[mid]:
            act["commandRange"] = copy.deepcopy(deep_acts[mid]["commandRange"])
            updated_acts += 1
    assert updated_acts == len(LEG_LIMIT_MATE_IDS), f"Expected {len(LEG_LIMIT_MATE_IDS)} updated actuator ranges, got {updated_acts}"

    # 5. Update mechanical mount interfaces on the 4 leg parts so query --mrc stays aligned.
    b_mech = base_doc.get("mechanical")
    d_mech = deep_doc.get("mechanical")
    if b_mech and d_mech:
        d_if_map = {
            (q["partId"], q["name"]): q
            for q in d_mech.get("interfaces", [])
            if q.get("partId") in LEG_PART_IDS
        }
        seen_ifs = 0
        changed_ifs = 0
        for q in b_mech.get("interfaces", []):
            if q.get("partId") in LEG_PART_IDS:
                key = (q["partId"], q["name"])
                assert key in d_if_map, f"Missing mechanical interface in deep_doc: {key}"
                dq = d_if_map[key]
                if q.get("origin") != dq.get("origin") or q.get("axis") != dq.get("axis") or q.get("uAxis") != dq.get("uAxis"):
                    changed_ifs += 1
                q["origin"] = copy.deepcopy(dq["origin"])
                if "axis" in dq:
                    q["axis"] = copy.deepcopy(dq["axis"])
                if "uAxis" in dq:
                    q["uAxis"] = copy.deepcopy(dq["uAxis"])
                seen_ifs += 1
        assert seen_ifs == 16, f"Expected 16 mechanical interfaces on leg parts, got {seen_ifs}"
        assert changed_ifs >= 10, f"Expected at least 10 shifted leg mechanical interfaces, got {changed_ifs}"


def _rx(a: float) -> np.ndarray:
    c, s = math.cos(a), math.sin(a)
    return np.array([[1.0, 0.0, 0.0], [0.0, c, -s], [0.0, s, c]], dtype=float)


def _ry(a: float) -> np.ndarray:
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, 0.0, s], [0.0, 1.0, 0.0], [-s, 0.0, c]], dtype=float)


def _rz(a: float) -> np.ndarray:
    c, s = math.cos(a), math.sin(a)
    return np.array([[c, -s, 0.0], [s, c, 0.0], [0.0, 0.0, 1.0]], dtype=float)


def _rot_xyz(r: dict) -> np.ndarray:
    return _rx(math.radians(r["x"])) @ _ry(math.radians(r["y"])) @ _rz(math.radians(r["z"]))


def _t_from(pos: dict, rot: dict) -> np.ndarray:
    m = np.eye(4)
    m[:3, :3] = _rot_xyz(rot)
    m[:3, 3] = [pos["x"], pos["y"], pos["z"]]
    return m


def _t_inv(m: np.ndarray) -> np.ndarray:
    r = m[:3, :3]
    out = np.eye(4)
    out[:3, :3] = r.T
    out[:3, 3] = -r.T @ m[:3, 3]
    return out


def _rot_axis(axis: str, deg: float) -> np.ndarray:
    m = np.eye(4)
    a = math.radians(deg)
    m[:3, :3] = _rx(a) if axis == "x" else (_ry(a) if axis == "y" else _rz(a))
    return m


def _rot_log(r: np.ndarray) -> np.ndarray:
    tr = max(-1.0, min(1.0, (float(np.trace(r)) - 1.0) * 0.5))
    th = math.acos(tr)
    skew = np.array([r[2, 1] - r[1, 2], r[0, 2] - r[2, 0], r[1, 0] - r[0, 1]], dtype=float)
    if th < 1e-8:
        return 0.5 * skew
    return (th / (2.0 * math.sin(th))) * skew


def _build_leg_fk(doc_data: dict):
    conns = {c["id"]: c for c in doc_data["connectors"]}
    mates = {m["id"]: m for m in doc_data["mates"]}

    def conn_t(cid: str) -> np.ndarray:
        c = conns[cid]
        return _t_from(c["position"], c["rotation"])

    def mate_step(mid: str, val: float = 0.0) -> np.ndarray:
        m = mates[mid]
        ta = conn_t(m["a"]["connectorId"])
        tb = conn_t(m["b"]["connectorId"])
        kind = m["type"]
        if kind in ("fasten", "fastened"):
            mv = np.eye(4)
        elif kind == "revolute":
            mv = _rot_axis(m.get("axis", "z"), val)
        else:
            raise ValueError(f"Unsupported mate type {kind!r} on {mid}")
        return ta @ mv @ _t_inv(tb)

    return mates, mate_step


def _leg_foot_pose(mate_step, side: str, q: np.ndarray) -> np.ndarray:
    t = np.eye(4)
    for mid, v in (
        (f"mate-Mount{side}HipPitchShell", 0.0),
        (f"mate-{side}HipPitch", float(q[0])),
        (f"mate-Mount{side}HipYoke", 0.0),
        (f"mate-Mount{side}HipRollShell", 0.0),
        (f"mate-{side}HipRoll", float(q[1])),
        (f"mate-Mount{side}ThighTop", 0.0),
        (f"mate-Mount{side}HipYawShell", 0.0),
        (f"mate-{side}HipYaw", float(q[2])),
        (f"mate-Mount{side}Thigh", 0.0),
        (f"mate-Mount{side}KneePitchShell", 0.0),
        (f"mate-{side}KneePitch", float(q[3])),
        (f"mate-Mount{side}Shin", 0.0),
        (f"mate-{side}AnklePitch", float(q[4])),
        (f"mate-{side}AnkleRoll", float(q[5])),
    ):
        t = t @ mate_step(mid, v)
    return t


def _leg_ankle_rod_err(
    mate_step,
    side: str,
    ank_p: float,
    ank_r: float,
    u_drv: float,
    l_drv: float,
    o_pitch: float,
    o_roll: float,
    i_pitch: float,
    i_roll: float,
) -> np.ndarray:
    t_foot = mate_step(f"mate-{side}AnklePitch", ank_p) @ mate_step(f"mate-{side}AnkleRoll", ank_r)
    t_outer = (
        mate_step(f"mate-Mount{side}AnkleUpperDriveShell", 0.0)
        @ mate_step(f"mate-{side}AnkleUpperDrive", u_drv)
        @ mate_step(f"mate-Mount{side}AnkleUpperCrank", 0.0)
        @ mate_step(f"mate-Mount{side}AnkleUpperPin", 0.0)
        @ mate_step(f"mate-{side}OuterRodPitch", o_pitch)
        @ mate_step(f"mate-{side}OuterRodRoll", o_roll)
    )
    t_inner = (
        mate_step(f"mate-Mount{side}AnkleLowerDriveShell", 0.0)
        @ mate_step(f"mate-{side}AnkleLowerDrive", l_drv)
        @ mate_step(f"mate-Mount{side}AnkleLowerCrank", 0.0)
        @ mate_step(f"mate-Mount{side}AnkleLowerPin", 0.0)
        @ mate_step(f"mate-{side}InnerRodPitch", i_pitch)
        @ mate_step(f"mate-{side}InnerRodRoll", i_roll)
    )
    sgn = 1.0 if side == "Left" else -1.0
    p_or = t_outer @ np.array([-8.0 * sgn, 0.0, -254.0, 1.0])
    p_of = t_foot @ np.array([28.0 * sgn, 54.0, -22.0, 1.0])
    p_ir = t_inner @ np.array([8.0 * sgn, 0.0, -176.0, 1.0])
    p_if = t_foot @ np.array([-28.0 * sgn, 54.0, -22.0, 1.0])
    return np.concatenate([p_or[:3] - p_of[:3], p_ir[:3] - p_if[:3]])


def _solve_leg_6dof(mate_step, mates: dict, side: str, t_target: np.ndarray, q_init: np.ndarray):
    mids = [
        f"mate-{side}HipPitch",
        f"mate-{side}HipRoll",
        f"mate-{side}HipYaw",
        f"mate-{side}KneePitch",
        f"mate-{side}AnklePitch",
        f"mate-{side}AnkleRoll",
    ]
    lo = np.array([min(mates[m]["limits"]) for m in mids], dtype=float)
    hi = np.array([max(mates[m]["limits"]) for m in mids], dtype=float)
    q = np.clip(np.array(q_init, dtype=float), lo, hi)

    def res(qv: np.ndarray) -> np.ndarray:
        t = _leg_foot_pose(mate_step, side, qv)
        dp = t[:3, 3] - t_target[:3, 3]
        dr = _rot_log(t_target[:3, :3].T @ t[:3, :3]) * 200.0
        return np.concatenate([dp, dr])

    lam = 1e-3
    r = res(q)
    for _ in range(50):
        cost = float(r @ r)
        if cost < 1e-12:
            break
        jac = np.zeros((6, 6), dtype=float)
        eps = 1e-5
        for j in range(6):
            qp = q.copy()
            qp[j] += eps
            jac[:, j] = (res(qp) - r) / eps
        dq = -np.linalg.solve(jac.T @ jac + lam * np.eye(6), jac.T @ r)
        qn = np.clip(q + dq, lo, hi)
        rn = res(qn)
        if float(rn @ rn) < cost:
            q, r = qn, rn
            lam = max(1e-7, lam * 0.3)
        else:
            lam = min(1e6, lam * 5.0)
    t = _leg_foot_pose(mate_step, side, q)
    pos_err = float(np.linalg.norm(t[:3, 3] - t_target[:3, 3]))
    rot_err = math.degrees(float(np.linalg.norm(_rot_log(t_target[:3, :3].T @ t[:3, :3]))))
    return q, pos_err, rot_err


def _solve_ankle_rods(mate_step, mates: dict, side: str, ank_p: float, ank_r: float, a_init: list[float]):
    mids = [
        f"mate-{side}AnkleUpperDrive",
        f"mate-{side}AnkleLowerDrive",
        f"mate-{side}OuterRodPitch",
        f"mate-{side}OuterRodRoll",
        f"mate-{side}InnerRodPitch",
        f"mate-{side}InnerRodRoll",
    ]
    lo = np.array([min(mates[m]["limits"]) if mates[m].get("limits") else -180.0 for m in mids], dtype=float)
    hi = np.array([max(mates[m]["limits"]) if mates[m].get("limits") else 180.0 for m in mids], dtype=float)
    a = np.clip(np.array(a_init, dtype=float), lo, hi)

    def res(av: np.ndarray) -> np.ndarray:
        return _leg_ankle_rod_err(mate_step, side, ank_p, ank_r, *av)

    lam = 1e-4
    r = res(a)
    for _ in range(50):
        cost = float(r @ r)
        if cost < 1e-14:
            break
        jac = np.zeros((6, 6), dtype=float)
        eps = 1e-5
        for j in range(6):
            ap = a.copy()
            ap[j] += eps
            jac[:, j] = (res(ap) - r) / eps
        dq = -np.linalg.solve(jac.T @ jac + lam * np.eye(6), jac.T @ r)
        an = np.clip(a + dq, lo, hi)
        rn = res(an)
        if float(rn @ rn) < cost:
            a, r = an, rn
            lam = max(1e-8, lam * 0.3)
        else:
            lam = min(1e6, lam * 5.0)
    return a, float(np.linalg.norm(r))


def retarget_walk_to_deep_legs(stock_bd: dict, deep_bd: dict, walk_clip: dict) -> dict:
    """Retarget a downsampled Walk clip from stock R34 legs onto the +28 mm rearward-knee legs."""
    out = copy.deepcopy(walk_clip)
    tr_map = {tr["mateId"]: tr["keyframes"] for tr in out["tracks"]}
    base_kfs = tr_map["mate-Base"]
    n = len(base_kfs)
    _, b_step = _build_leg_fk(stock_bd)
    d_mates, d_step = _build_leg_fk(deep_bd)

    leg_names = ("HipPitch", "HipRoll", "HipYaw", "KneePitch", "AnklePitch", "AnkleRoll")
    rod_names = ("AnkleUpperDrive", "AnkleLowerDrive", "OuterRodPitch", "OuterRodRoll", "InnerRodPitch", "InnerRodRoll")

    prev_q = {"Left": np.zeros(6, dtype=float), "Right": np.zeros(6, dtype=float)}
    max_pe = 0.0
    max_re = 0.0
    max_rod = 0.0
    max_jmp = 0.0

    for k_i in range(n):
        if k_i == 0 or k_i == n - 1:
            for side in ("Left", "Right"):
                prev_q[side] = np.zeros(6, dtype=float)
            continue

        pel_pos = np.array(base_kfs[k_i]["position"], dtype=float)
        pel_rot = base_kfs[k_i]["rotation"]
        t_pel_stock = np.eye(4)
        t_pel_stock[:3, :3] = _rot_xyz({"x": pel_rot[0], "y": pel_rot[1], "z": pel_rot[2]})
        t_pel_stock[:3, 3] = pel_pos

        t_feet_world = {}
        for side in ("Left", "Right"):
            q_st = np.array([tr_map[f"mate-{side}{jn}"][k_i]["angle"] for jn in leg_names], dtype=float)
            t_feet_world[side] = t_pel_stock @ _leg_foot_pose(b_step, side, q_st)

        # Smooth transition across the -9.34 deg peak-reach alignment of the +28 mm knee offset.
        if k_i in (1, n - 2):
            dz = 2.04
        elif k_i in (2, n - 3):
            dz = 0.80
        else:
            dz = 0.0

        t_pel_new = t_pel_stock.copy()
        t_pel_new[2, 3] += dz
        base_kfs[k_i]["position"][2] = round(float(pel_pos[2] + dz), 6)
        t_pel_inv = _t_inv(t_pel_new)

        for side in ("Left", "Right"):
            sgn = -1.0 if side == "Left" else 1.0
            t_tgt = t_pel_inv @ t_feet_world[side]
            seed = prev_q[side].copy()
            if k_i == 1:
                seed[3] = sgn * 10.5
                seed[0] = sgn * 5.0
                seed[4] = -sgn * 5.0
            q_sol, pe, re = _solve_leg_6dof(d_step, d_mates, side, t_tgt, seed)
            a_seed = [float(tr_map[f"mate-{side}{rn}"][k_i]["angle"]) for rn in rod_names]
            a_sol, rerr = _solve_ankle_rods(d_step, d_mates, side, float(q_sol[4]), float(q_sol[5]), a_seed)
            jmp = float(np.max(np.abs(q_sol - prev_q[side])))

            max_pe = max(max_pe, pe)
            max_re = max(max_re, re)
            max_rod = max(max_rod, rerr)
            max_jmp = max(max_jmp, jmp)
            prev_q[side] = q_sol

            for jn, val in zip(leg_names, q_sol):
                tr_map[f"mate-{side}{jn}"][k_i]["angle"] = round(float(val), 6)
            for rn, val in zip(rod_names, a_sol):
                tr_map[f"mate-{side}{rn}"][k_i]["angle"] = round(float(val), 6)

    assert max_pe < 0.01, f"Walk IK max_pos_err={max_pe:.6f}mm >= 0.01mm"
    assert max_re < 0.01, f"Walk IK max_rot_err={max_re:.6f}deg >= 0.01deg"
    assert max_rod < 0.01, f"Walk IK max_rod_err={max_rod:.6f}mm >= 0.01mm"
    assert max_jmp < 15.0, f"Walk IK max_step_jump={max_jmp:.2f}deg >= 15.0deg"
    print(
        f"  Walk retargeted ({n} kfs): max_pos_err={max_pe:.6f}mm "
        f"max_rot_err={max_re:.6f}deg max_rod_err={max_rod:.6f}mm max_step_jump={max_jmp:.2f}deg"
    )
    return out


def _euler_xyz_from_rot(r: np.ndarray) -> list[float]:
    """Extract intrinsic XYZ Euler degrees matching _rot_xyz(Rx @ Ry @ Rz)."""
    sy = max(-1.0, min(1.0, float(r[0, 2])))
    ry = math.asin(sy)
    if abs(sy) < 1.0 - 1e-9:
        rx = math.atan2(-float(r[1, 2]), float(r[2, 2]))
        rz = math.atan2(-float(r[0, 1]), float(r[0, 0]))
    else:
        rx = math.atan2(float(r[2, 1]), float(r[1, 1]))
        rz = 0.0
    return [round(math.degrees(rx), 6), round(math.degrees(ry), 6), round(math.degrees(rz), 6)]


def _mirror_euler_x(rx: float, ry: float, rz: float) -> list[float]:
    """Exact S Rx(a) Ry(b) Rz(c) S = Rx(a) Ry(-b) Rz(-c) for S = diag(-1, 1, 1)."""
    return [
        round(float(rx), 6),
        round(-float(ry), 6) if float(ry) != 0.0 else 0.0,
        round(-float(rz), 6) if float(rz) != 0.0 else 0.0,
    ]


def _box_mesh(x0: float, y0: float, z0: float, x1: float, y1: float, z1: float) -> tuple[list[list[float]], list[int]]:
    verts = [
        [x0, y0, z0], [x1, y0, z0], [x1, y1, z0], [x0, y1, z0],
        [x0, y0, z1], [x1, y0, z1], [x1, y1, z1], [x0, y1, z1],
    ]
    tris = [
        0, 2, 1, 0, 3, 2,  # -Z
        4, 5, 6, 4, 6, 7,  # +Z
        0, 1, 5, 0, 5, 4,  # -Y
        2, 3, 7, 2, 7, 6,  # +Y
        0, 4, 7, 0, 7, 3,  # -X
        1, 2, 6, 1, 6, 5,  # +X
    ]
    return verts, tris


def _cyl_mesh(r: float, a0: float, a1: float, c0: float, c1: float, axis: str = "z", n: int = 24) -> tuple[list[list[float]], list[int]]:
    verts: list[list[float]] = []
    tris: list[int] = []
    def pt(a: float, u: float, v: float) -> list[float]:
        a, u, v = round(float(a), 4), round(float(u), 4), round(float(v), 4)
        if axis == "x":
            return [a, u, v]
        if axis == "y":
            return [u, a, v]
        return [u, v, a]
    verts.append(pt(a0, c0, c1))  # 0 bottom center
    verts.append(pt(a1, c0, c1))  # 1 top center
    for k in range(n):
        ang = 2.0 * math.pi * k / n
        u = c0 + r * math.cos(ang)
        v = c1 + r * math.sin(ang)
        verts.append(pt(a0, u, v))
    for k in range(n):
        ang = 2.0 * math.pi * k / n
        u = c0 + r * math.cos(ang)
        v = c1 + r * math.sin(ang)
        verts.append(pt(a1, u, v))
    for k in range(n):
        kn = (k + 1) % n
        b0, b1 = 2 + k, 2 + kn
        t0, t1 = 2 + n + k, 2 + n + kn
        tris.extend([0, b1, b0])
        tris.extend([1, t0, t1])
        tris.extend([b0, b1, t1, b0, t1, t0])
    if axis == "y":
        # Flip winding because (u,a,v)=(x,y,z) is left-handed.
        for i in range(0, len(tris), 3):
            tris[i + 1], tris[i + 2] = tris[i + 2], tris[i + 1]
    return verts, tris


def _shcs_mesh(d: float, length: float) -> tuple[list[list[float]], list[int]]:
    """Single closed 2-manifold ISO 4762 socket-head cap screw (50 verts, 96 tris).

    Seat plane at z=0; shank extends to z=-length; head extends to z=+k with recessed hex socket.
    """
    iso4762 = {
        2.0: (3.8, 2.0, 1.5, 1.0),
        3.0: (5.5, 3.0, 2.5, 1.3),
        4.0: (7.0, 4.0, 3.0, 2.0),
        5.0: (8.5, 5.0, 4.0, 2.5),
    }
    if float(d) not in iso4762:
        raise ValueError(f"Unsupported ISO 4762 diameter: {d}")
    dk, k_hd, s_hex, sock_d = iso4762[float(d)]
    r_sh = float(d) * 0.5
    r_hd = dk * 0.5
    r_hx = s_hex / math.sqrt(3.0)

    def pt(x: float, y: float, z: float) -> list[float]:
        return [round(float(x), 4), round(float(y), 4), round(float(z), 4)]

    verts: list[list[float]] = [pt(0.0, 0.0, -length)]  # 0: shank tip center
    for k in range(6):
        ang = 2.0 * math.pi * k / 6.0
        verts.append(pt(r_sh * math.cos(ang), r_sh * math.sin(ang), -length))  # 1..6: sb
    for k in range(6):
        ang = 2.0 * math.pi * k / 6.0
        verts.append(pt(r_sh * math.cos(ang), r_sh * math.sin(ang), 0.0))  # 7..12: st
    for j in range(12):
        ang = 2.0 * math.pi * j / 12.0
        verts.append(pt(r_hd * math.cos(ang), r_hd * math.sin(ang), 0.0))  # 13..24: hb
    for j in range(12):
        ang = 2.0 * math.pi * j / 12.0
        verts.append(pt(r_hd * math.cos(ang), r_hd * math.sin(ang), k_hd))  # 25..36: ht
    for k in range(6):
        ang = 2.0 * math.pi * k / 6.0
        verts.append(pt(r_hx * math.cos(ang), r_hx * math.sin(ang), k_hd))  # 37..42: xt
    for k in range(6):
        ang = 2.0 * math.pi * k / 6.0
        verts.append(pt(r_hx * math.cos(ang), r_hx * math.sin(ang), k_hd - sock_d))  # 43..48: xb
    verts.append(pt(0.0, 0.0, k_hd - sock_d))  # 49: socket floor center

    sb = [1 + k for k in range(6)]
    st = [7 + k for k in range(6)]
    hb = [13 + j for j in range(12)]
    ht = [25 + j for j in range(12)]
    xt = [37 + k for k in range(6)]
    xb = [43 + k for k in range(6)]

    tris: list[int] = []
    for k in range(6):
        kn = (k + 1) % 6
        j0, j1, j2 = 2 * k, 2 * k + 1, (2 * k + 2) % 12
        # Shank tip (-Z)
        tris.extend([0, sb[kn], sb[k]])
        # Shank wall (+r)
        tris.extend([sb[k], sb[kn], st[kn], sb[k], st[kn], st[k]])
        # Head bottom seat annulus (-Z)
        tris.extend([st[k], hb[j1], hb[j0], st[k], st[kn], hb[j1], st[kn], hb[j2], hb[j1]])
        # Head top annulus (+Z)
        tris.extend([xt[k], ht[j0], ht[j1], xt[k], ht[j1], xt[kn], xt[kn], ht[j1], ht[j2]])
        # Hex socket wall (-r inward)
        tris.extend([xt[k], xb[kn], xb[k], xt[k], xt[kn], xb[kn]])
        # Hex socket floor (+Z)
        tris.extend([49, xb[k], xb[kn]])
    for j in range(12):
        jn = (j + 1) % 12
        # Head outer wall (+r)
        tris.extend([hb[j], hb[jn], ht[jn], hb[j], ht[jn], ht[j]])
    return verts, tris


def _extrude_yz_prism(
    x0: float,
    x1: float,
    pts_yz: list[tuple[float, float]],
    cap_tris: list[tuple[int, int, int]],
) -> tuple[list[list[float]], list[int]]:
    """Single closed 2-manifold prism extruded along X=[x0..x1] from CCW polygon pts_yz in (Y,Z)."""
    n = len(pts_yz)
    verts = [[round(float(x0), 4), round(float(y), 4), round(float(z), 4)] for y, z in pts_yz]
    verts.extend([[round(float(x1), 4), round(float(y), 4), round(float(z), 4)] for y, z in pts_yz])
    tris: list[int] = []
    # -X cap (outward normal -X)
    for a, b, c in cap_tris:
        tris.extend([a, c, b])
    # +X cap (outward normal +X)
    for a, b, c in cap_tris:
        tris.extend([n + a, n + b, n + c])
    # Side quads (outward normals)
    for k in range(n):
        kn = (k + 1) % n
        tris.extend([k, kn, n + kn, k, n + kn, n + k])
    return verts, tris


def _merge_meshes(parts: list[tuple[list[list[float]], list[int]]]) -> tuple[list[list[float]], list[int]]:
    verts: list[list[float]] = []
    tris: list[int] = []
    seen: set[tuple[float, float, float]] = set()
    for pv, pt in parts:
        off = len(verts)
        for v in pv:
            key = (round(float(v[0]), 3), round(float(v[1]), 3), round(float(v[2]), 3))
            assert key not in seen, f"Duplicate vertex in merged mesh at weld tolerance: {key}"
            seen.add(key)
            verts.append([round(float(v[0]), 4), round(float(v[1]), 4), round(float(v[2]), 4)])
        tris.extend(i + off for i in pt)
    return verts, tris


def _mirror_mesh_x(verts: list[list[float]], tris: list[int]) -> tuple[list[list[float]], list[int]]:
    mv = [[-float(v[0]), float(v[1]), float(v[2])] for v in verts]
    mt: list[int] = []
    for i in range(0, len(tris), 3):
        mt.extend([tris[i], tris[i + 2], tris[i + 1]])
    return mv, mt


def _assert_single_manifold_shell(label: str, verts: list[list[float]], tris: list[int]) -> None:
    keys = [(round(float(v[0]), 4), round(float(v[1]), 4), round(float(v[2]), 4)) for v in verts]
    dups = len(keys) - len(set(keys))
    assert dups == 0, f"{label}: {dups} duplicate vertices"
    edges: dict[tuple[int, int], int] = {}
    nv = len(verts)
    parent = list(range(nv))

    def find(x: int) -> int:
        while parent[x] != x:
            parent[x] = parent[parent[x]]
            x = parent[x]
        return x

    vol = 0.0
    for i in range(0, len(tris), 3):
        a, b, c = tris[i], tris[i + 1], tris[i + 2]
        assert a != b and b != c and c != a, f"{label}: degenerate tri"
        edges[(a, b)] = edges.get((a, b), 0) + 1
        edges[(b, c)] = edges.get((b, c), 0) + 1
        edges[(c, a)] = edges.get((c, a), 0) + 1
        ra, rb, rc = find(a), find(b), find(c)
        parent[rb] = ra
        parent[rc] = ra
        p0, p1, p2 = verts[a], verts[b], verts[c]
        vol += (
            p0[0] * (p1[1] * p2[2] - p1[2] * p2[1])
            - p0[1] * (p1[0] * p2[2] - p1[2] * p2[0])
            + p0[2] * (p1[0] * p2[1] - p1[1] * p2[0])
        ) / 6.0
    unpaired = sum(1 for (u, v), cnt in edges.items() if cnt != 1 or edges.get((v, u), 0) != 1)
    assert unpaired == 0, f"{label}: {unpaired} unpaired edges"
    comps = len({find(i) for i in range(nv)})
    assert comps == 1, f"{label}: expected 1 connected shell, got {comps}"
    assert vol > 0.0, f"{label}: expected positive signed volume, got {vol}"


def _extrude_l_bracket_xz(y0: float, y1: float) -> tuple[list[list[float]], list[int]]:
    """Single closed 2-manifold CNC 7075 L-bracket shell in LeftGrip local frame."""
    pts_xz = [
        (-4.0,  14.0),  # 0: top-left of wrist flange
        ( 0.0,  14.0),  # 1: top-right flush on LeftWristPitchCarrier (x=0)
        ( 0.0, -33.0),  # 2: bottom of inner cheek above chamfer
        ( 4.0, -37.0),  # 3: inner CNC chamfer (7 mm clear of Ø60 drum z=-30)
        (35.5, -37.0),  # 4: outer top of hand mounting foot
        (35.5, -46.0),  # 5: outer bottom flush on PalmBlock base (z=-46)
        (-1.0, -46.0),  # 6: lower-left chamfer corner
        (-4.0, -43.0),  # 7: lower-left cheek chamfer
    ]
    n = len(pts_xz)
    verts = [[x, y0, z] for x, z in pts_xz] + [[x, y1, z] for x, z in pts_xz]
    cap_tris = [(0, 1, 2), (0, 2, 7), (2, 3, 6), (2, 6, 7), (3, 4, 5), (3, 5, 6)]
    tris: list[int] = []
    # -Y cap (outward normal -Y)
    for a, b, c in cap_tris:
        tris.extend([a, c, b])
    # +Y cap (outward normal +Y)
    for a, b, c in cap_tris:
        tris.extend([n + a, n + b, n + c])
    # 8 side quads (outward normals)
    for k in range(n):
        kn = (k + 1) % n
        a, b, c, d = k, kn, n + kn, n + k
        tris.extend([a, b, c, a, c, d])
    return verts, tris


def _replace_grip_with_cnc_adapter(base_doc: dict) -> None:
    """Replace blocky C-grips with single-shell CNC 7075 WristPitch-to-Optimal12 L-adapters."""
    left_v, left_t = _extrude_l_bracket_xz(-16.0, 16.0)
    right_v, right_t = _mirror_mesh_x(left_v, left_t)
    _assert_single_manifold_shell("part-LeftGrip", left_v, left_t)
    _assert_single_manifold_shell("part-RightGrip", right_v, right_t)
    for pid, vs, ts in (("part-LeftGrip", left_v, left_t), ("part-RightGrip", right_v, right_t)):
        it = next(x for x in base_doc["items"] if x.get("id") == pid)
        it["color"] = "#a9bac0"
        it["material"] = "aluminum 7075"
        it["description"] = "CNC 7075 WristPitch-to-Optimal12 hand flange adapter"
        fac = next(nd for nd in it["data"]["cad"]["nodes"] if nd.get("type") == "faceted")
        fac["vertices"] = vs
        fac["triangles"] = ts


def _transform_verts(verts: list[list[float]], m: np.ndarray) -> list[list[float]]:
    out = []
    for v in verts:
        p = m @ np.array([float(v[0]), float(v[1]), float(v[2]), 1.0])
        out.append([round(float(p[0]), 4), round(float(p[1]), 4), round(float(p[2]), 4)])
    return out


def _make_faceted_part(part_id: str, name: str, verts: list[list[float]], tris: list[int],
                       color: str, material: str, description: str) -> dict:
    mesh_bytes = json.dumps({"vertices": verts, "triangles": tris}, separators=(",", ":")).encode("utf-8")
    return {
        "id": part_id,
        "type": "part",
        "name": name,
        "material": material,
        "color": color,
        "procurement": "manufactured",
        "manufacturer": "",
        "part_number": "",
        "category": "Actuators",
        "description": description,
        "unit_cost": 0,
        "exclude_from_bom": False,
        "data": {
            "features": [],
            "cad": {
                "nodes": [
                    {
                        "id": "fac-1",
                        "type": "faceted",
                        "name": name,
                        "operation": "newBody",
                        "import": {
                            "format": "step-faceted-v1",
                            "file": f"{name}.generated",
                            "sha256": hashlib.sha256(mesh_bytes).hexdigest(),
                            "entity": 1,
                            "name": name,
                        },
                        "vertices": verts,
                        "triangles": tris,
                    }
                ],
                "rootNodeIds": ["fac-1"],
            },
            "tree": [],
        },
    }


def _part_bbox(part_item: dict) -> tuple[np.ndarray, np.ndarray]:
    fac = next(nd for nd in part_item["data"]["cad"]["nodes"] if nd.get("type") == "faceted")
    vs = np.asarray(fac["vertices"], dtype=float)
    return vs.min(axis=0), vs.max(axis=0)


def _is_mesh_x_symmetric(verts: list[list[float]], tol: float = 0.01) -> bool:
    vs = np.asarray(verts, dtype=float)
    if abs(float(vs[:, 0].min()) + float(vs[:, 0].max())) > tol:
        return False
    mvs = vs.copy()
    mvs[:, 0] = -mvs[:, 0]
    dists = np.min(np.linalg.norm(vs[:, None, :] - mvs[None, :, :], axis=2), axis=1)
    return float(np.max(dists)) <= tol


def _ensure_passive_home_servos(bd: dict) -> None:
    """Add homeDeg=0 servo records for the 12 free ankle revolutes so pc_solve_instances uses O(N) propagation."""
    existing_servos = {a["mateId"] for a in bd.get("actuators", []) if a.get("type") == "servo"}
    free_mates = [m for m in bd.get("mates", []) if m.get("type") == "revolute" and m["id"] not in existing_servos]
    assert len(free_mates) == 12, f"Expected 12 free ankle revolutes, got {len(free_mates)}: {[m['id'] for m in free_mates]}"
    for m in free_mates:
        mid = m["id"]
        bd.setdefault("actuators", []).append({
            "id": f"act-home-{mid}",
            "name": f"Home_{m.get('name', mid)}",
            "type": "servo",
            "mateId": mid,
            "homeDeg": 0.0,
            "exclude_from_bom": True,
        })
    print(f"  Added {len(free_mates)} passive-home servo records for free ankle revolutes")


DROP_HAND_PREFIXES = (
    "OptEncoder", "OptBearing", "OptStatorCore", "OptStatorCoils", "OptNut",
)
DROP_HAND_NAMES = {"PalmFOCDrivers", "PalmPowerStage", "PalmConnector"}


def integrate_optimal12_hands(base_doc: dict, hand_doc: dict) -> dict[str, dict[str, str]]:
    """Mount full-detail mirrored Left & Right 9-DOF Shepherd-Hand-Optimal12 hands onto LeftGrip/RightGrip."""
    _replace_grip_with_cnc_adapter(base_doc)
    bd = base_doc["items"][0]["data"]
    hd = hand_doc["items"][0]["data"]

    raw_parts_by_id = {it["id"]: it for it in hand_doc["items"][1:]}

    def _keep_inst(i: dict) -> bool:
        if i.get("group") == "Wrist":
            return False
        iid = i["id"]
        if iid in DROP_HAND_NAMES or iid.startswith(DROP_HAND_PREFIXES):
            return False
        return True

    hand_insts = [i for i in hd["instances"] if _keep_inst(i)]
    keep_hand_ids = {i["id"] for i in hand_insts}
    hand_part_ids = {i["partId"] for i in hand_insts}

    # Keep 100% unmodified real Shepherd-Hand-Optimal12 CAD meshes; share only exact X-symmetric parts.
    hand_parts_by_id: dict[str, dict] = {}
    shared_hand_pids: set[str] = set()
    for pid in hand_part_ids:
        pc = copy.deepcopy(raw_parts_by_id[pid])
        facs = [nd for nd in pc.get("data", {}).get("cad", {}).get("nodes", []) if nd.get("type") == "faceted"]
        if facs and all(_is_mesh_x_symmetric(nd["vertices"]) for nd in facs):
            shared_hand_pids.add(pid)
        hand_parts_by_id[pid] = pc

    hand_mates = [
        copy.deepcopy(m) for m in hd["mates"]
        if m["a"].get("instanceId") in keep_hand_ids and m["b"].get("instanceId") in keep_hand_ids
    ]
    hand_mate_ids = {m["id"] for m in hand_mates}
    hand_conn_ids = {m[end]["connectorId"] for m in hand_mates for end in ("a", "b")}
    hand_conns = [copy.deepcopy(c) for c in hd["connectors"] if c["id"] in hand_conn_ids]
    hand_acts = [act for act in hd.get("actuators", []) if act.get("mateId") in hand_mate_ids]

    s_mat = np.diag([-1.0, 1.0, 1.0, 1.0])
    mate_maps: dict[str, dict[str, str]] = {}
    shared_part_map: dict[str, str] = {}

    side_specs = [
        ("Right", False, "RightHand_", "RHand-", "Right hand", "RightGrip", (-23.0, 0.0, 0.0), (180.0, 0.0, 90.0), (-241.0, 0.0, 660.0)),
        ("Left", True, "LeftHand_", "LHand-", "Left hand", "LeftGrip", (23.0, 0.0, 0.0), (180.0, 0.0, -90.0), (241.0, 0.0, 660.0)),
    ]
    for side, mirror, inst_pfx, part_pfx, group, parent_id, mpos, mrot, wpos in side_specs:
        t_mount_world = _t_from(
            {"x": wpos[0], "y": wpos[1], "z": wpos[2]},
            {"x": mrot[0], "y": mrot[1], "z": mrot[2]},
        )
        part_map: dict[str, str] = {}
        for orig_pid, orig_it in hand_parts_by_id.items():
            if mirror and orig_pid in shared_hand_pids:
                part_map[orig_pid] = shared_part_map[orig_pid]
                continue
            it_copy = copy.deepcopy(orig_it)
            new_pid = f"part-{part_pfx}{orig_pid[5:] if orig_pid.startswith('part-') else orig_pid}"
            part_map[orig_pid] = new_pid
            if not mirror and orig_pid in shared_hand_pids:
                shared_part_map[orig_pid] = new_pid
            it_copy["id"] = new_pid
            it_copy["name"] = f"{part_pfx}{orig_it.get('name', orig_pid)}"
            for nd in it_copy.get("data", {}).get("cad", {}).get("nodes", []):
                if nd.get("type") == "faceted":
                    if mirror:
                        mv, mt = _mirror_mesh_x(nd["vertices"], nd["triangles"])
                        nd["vertices"] = mv
                        nd["triangles"] = mt
                    _assert_single_manifold_shell(new_pid, nd["vertices"], nd["triangles"])
            base_doc["items"].append(it_copy)

        for orig_i in hand_insts:
            ic = copy.deepcopy(orig_i)
            new_iid = f"{inst_pfx}{orig_i['id']}"
            ic["id"] = new_iid
            ic["name"] = new_iid
            ic["partId"] = part_map[orig_i["partId"]]
            ic["group"] = group
            t_loc = _t_from(orig_i["transform"]["translation"], orig_i["transform"]["rotation"])
            if mirror:
                t_loc = s_mat @ t_loc @ s_mat
            t_w = t_mount_world @ t_loc
            ex, ey, ez = _euler_xyz_from_rot(t_w[:3, :3])
            ic["transform"] = {
                "translation": {"x": round(float(t_w[0, 3]), 4), "y": round(float(t_w[1, 3]), 4), "z": round(float(t_w[2, 3]), 4)},
                "rotation": {"x": ex, "y": ey, "z": ez},
            }
            bd["instances"].append(ic)

        conn_map: dict[str, str] = {}
        for orig_c in hand_conns:
            cc = copy.deepcopy(orig_c)
            new_cid = f"{inst_pfx}{orig_c['id']}"
            conn_map[orig_c["id"]] = new_cid
            cc["id"] = new_cid
            cc["instanceId"] = f"{inst_pfx}{orig_c['instanceId']}"
            if mirror:
                p = cc["position"]
                r = cc["rotation"]
                cc["position"] = {"x": round(-float(p["x"]), 6) if float(p["x"]) != 0.0 else 0.0, "y": p["y"], "z": p["z"]}
                rx, ry, rz = _mirror_euler_x(r["x"], r["y"], r["z"])
                cc["rotation"] = {"x": rx, "y": ry, "z": rz}
            bd["connectors"].append(cc)

        mate_map: dict[str, str] = {}
        for orig_m in hand_mates:
            mc = copy.deepcopy(orig_m)
            raw = orig_m["id"][5:] if orig_m["id"].startswith("mate-") else orig_m["id"]
            new_mid = f"mate-{inst_pfx}{raw}"
            mate_map[orig_m["id"]] = new_mid
            mc["id"] = new_mid
            mc["name"] = f"{inst_pfx}{orig_m.get('name', raw)}"
            mc["a"] = {"instanceId": f"{inst_pfx}{orig_m['a']['instanceId']}", "connectorId": conn_map[orig_m["a"]["connectorId"]]}
            mc["b"] = {"instanceId": f"{inst_pfx}{orig_m['b']['instanceId']}", "connectorId": conn_map[orig_m["b"]["connectorId"]]}
            if mirror and mc.get("type") == "revolute" and mc.get("limits"):
                lo, hi = float(mc["limits"][0]), float(mc["limits"][1])
                mc["limits"] = [round(-hi, 4), round(-lo, 4)]
            bd["mates"].append(mc)

        for orig_act in hand_acts:
            ac = copy.deepcopy(orig_act)
            new_mid = mate_map[orig_act["mateId"]]
            ac["id"] = f"act-{inst_pfx}{orig_act['name']}"
            ac["name"] = f"{inst_pfx}{orig_act['name']}"
            ac["mateId"] = new_mid
            if mirror and "commandRange" in ac:
                rlo, rhi = float(ac["commandRange"]["minDeg"]), float(ac["commandRange"]["maxDeg"])
                ac["commandRange"] = {"minDeg": round(-rhi, 4), "maxDeg": round(-rlo, 4)}
            bd.setdefault("actuators", []).append(ac)

        # Fasten PalmBlock base onto LeftGrip/RightGrip CNC output flange
        rc_a = f"mate-Mount{side}Hand-a"
        rc_b = f"mate-Mount{side}Hand-b"
        bd["connectors"].append({
            "id": rc_a,
            "instanceId": parent_id,
            "position": {"x": float(mpos[0]), "y": float(mpos[1]), "z": float(mpos[2])},
            "rotation": {"x": float(mrot[0]), "y": float(mrot[1]), "z": float(mrot[2])},
        })
        bd["connectors"].append({
            "id": rc_b,
            "instanceId": f"{inst_pfx}PalmBlock",
            "position": {"x": 0.0, "y": 0.0, "z": 0.0},
            "rotation": {"x": 0.0, "y": 0.0, "z": 0.0},
        })
        bd["mates"].append({
            "id": f"mate-Mount{side}Hand",
            "name": f"Mount{side}Hand",
            "type": "fasten",
            "a": {"instanceId": parent_id, "connectorId": rc_a},
            "b": {"instanceId": f"{inst_pfx}PalmBlock", "connectorId": rc_b},
        })
        mate_maps[side] = mate_map

    items_by_id = {it["id"]: it for it in base_doc["items"][1:]}
    hand_inst_tris = 0
    total_robot_tris = 0
    hand_part_v2 = 0
    hand_used_pids: set[str] = set()
    for inst in bd["instances"]:
        pid = inst["partId"]
        it_tris = sum(
            len(nd["triangles"]) // 3
            for nd in items_by_id[pid].get("data", {}).get("cad", {}).get("nodes", [])
            if nd.get("type") == "faceted"
        )
        total_robot_tris += it_tris
        if inst.get("group") in ("Left hand", "Right hand"):
            hand_used_pids.add(pid)
            hand_inst_tris += it_tris
    for pid in hand_used_pids:
        for nd in items_by_id[pid].get("data", {}).get("cad", {}).get("nodes", []):
            if nd.get("type") == "faceted":
                nv = len(nd["vertices"])
                hand_part_v2 += nv * (nv - 1) // 2
    per_hand = len(hand_insts)
    print(
        f"  Mounted real sculpted mirrored 9-DOF Optimal-12 hands: +{per_hand * 2} instances ({per_hand}/hand), "
        f"+{len(hand_mates) * 2 + 2} mates, unique_hand_parts={len(hand_used_pids)}, "
        f"hand_inst_T={hand_inst_tris:,}, total_robot_T={total_robot_tris:,}, hand_v2={hand_part_v2:,}"
    )
    assert total_robot_tris <= 480000, f"total_robot_T={total_robot_tris} exceeds 480000 budget"
    return mate_maps


def add_missing_bolts(base_doc: dict) -> None:
    """Install all missing ISO 4762 SHCS bolts across structural joints, wrist adapters, and internal PCBs."""
    bd = base_doc["items"][0]["data"]
    items_by_id = {it["id"]: it for it in base_doc["items"][1:]}
    insts_by_id = {i["id"]: i for i in bd["instances"]}

    def ensure_bolt_part(spec: str) -> str:
        pid = f"part-{spec}"
        if pid in items_by_id:
            return pid
        assert spec.startswith("ISO4762-M") and "x" in spec, f"Unsupported fastener spec: {spec!r}"
        dim_s, len_s = spec[len("ISO4762-M"):].split("x", 1)
        verts, tris = _shcs_mesh(float(dim_s), float(len_s))
        _assert_single_manifold_shell(pid, verts, tris)
        part = _make_faceted_part(
            pid,
            spec,
            verts,
            tris,
            color="#353f49",
            material="steel",
            description=f"ISO 4762 {spec} socket-head cap screw (12.9 black oxide)",
        )
        part["procurement"] = "purchased"
        part["part_number"] = spec
        part["category"] = "Fasteners"
        part["exclude_from_bom"] = False
        base_doc["items"].append(part)
        items_by_id[pid] = part
        return pid

    def place_bolt(
        parent_id: str,
        tag: str,
        idx: int,
        spec: str,
        p_loc: np.ndarray,
        head_dir_loc: np.ndarray,
        u_hint_loc: np.ndarray,
    ) -> None:
        parent_inst = insts_by_id[parent_id]
        part_id = ensure_bolt_part(spec)

        z_b = np.asarray(head_dir_loc, dtype=float)
        z_b = z_b / float(np.linalg.norm(z_b))
        u_h = np.asarray(u_hint_loc, dtype=float)
        x_b = u_h - float(np.dot(u_h, z_b)) * z_b
        if float(np.linalg.norm(x_b)) < 1e-6:
            alt = np.array([1.0, 0.0, 0.0]) if abs(z_b[0]) < 0.9 else np.array([0.0, 1.0, 0.0])
            x_b = alt - float(np.dot(alt, z_b)) * z_b
        x_b = x_b / float(np.linalg.norm(x_b))
        y_b = np.cross(z_b, x_b)
        r_loc = np.column_stack([x_b, y_b, z_b])
        ex_l, ey_l, ez_l = _euler_xyz_from_rot(r_loc)

        t_loc = np.eye(4)
        t_loc[:3, :3] = r_loc
        t_loc[:3, 3] = p_loc
        t_parent = _t_from(parent_inst["transform"]["translation"], parent_inst["transform"]["rotation"])
        t_world = t_parent @ t_loc
        ex_w, ey_w, ez_w = _euler_xyz_from_rot(t_world[:3, :3])

        bolt_id = f"Bolt_{parent_id}__{tag}_{idx}"
        assert bolt_id not in insts_by_id, f"Duplicate bolt instance ID: {bolt_id}"
        bolt_inst = {
            "id": bolt_id,
            "name": bolt_id,
            "partId": part_id,
            "group": parent_inst.get("group", ""),
            "grounded": False,
            "transform": {
                "translation": {
                    "x": round(float(t_world[0, 3]), 4),
                    "y": round(float(t_world[1, 3]), 4),
                    "z": round(float(t_world[2, 3]), 4),
                },
                "rotation": {"x": ex_w, "y": ey_w, "z": ez_w},
            },
        }
        bd["instances"].append(bolt_inst)
        insts_by_id[bolt_id] = bolt_inst

        rc_a = f"mate-Mount{bolt_id}-a"
        rc_b = f"mate-Mount{bolt_id}-b"
        bd["connectors"].append({
            "id": rc_a,
            "instanceId": parent_id,
            "position": {
                "x": round(float(p_loc[0]), 4),
                "y": round(float(p_loc[1]), 4),
                "z": round(float(p_loc[2]), 4),
            },
            "rotation": {"x": ex_l, "y": ey_l, "z": ez_l},
        })
        bd["connectors"].append({
            "id": rc_b,
            "instanceId": bolt_id,
            "position": {"x": 0.0, "y": 0.0, "z": 0.0},
            "rotation": {"x": 0.0, "y": 0.0, "z": 0.0},
        })
        bd["mates"].append({
            "id": f"mate-Mount{bolt_id}",
            "name": f"Mount{bolt_id}",
            "type": "fasten",
            "a": {"instanceId": parent_id, "connectorId": rc_a},
            "b": {"instanceId": bolt_id, "connectorId": rc_b},
        })

    # 1. All 53 mechanical.connections with kind == "bolted" (316 bolts).
    mech = base_doc.get("mechanical") or {}
    ifaces = {(it["partId"], it["name"]): it for it in mech.get("interfaces", [])}
    n_bolted = 0
    for c in mech.get("connections", []):
        if c.get("kind") != "bolted":
            continue
        a_id = c["a"]["instanceId"]
        ia = ifaces[(insts_by_id[a_id]["partId"], c["a"]["interface"])]
        orig = np.array([ia["origin"]["x"], ia["origin"]["y"], ia["origin"]["z"]], dtype=float)
        ax = np.array([ia["axis"]["x"], ia["axis"]["y"], ia["axis"]["z"]], dtype=float)
        ax = ax / float(np.linalg.norm(ax))
        u = np.array([ia["uAxis"]["x"], ia["uAxis"]["y"], ia["uAxis"]["z"]], dtype=float)
        u = u / float(np.linalg.norm(u))
        v = np.cross(ax, u)
        if c["id"] in ("mc-LeftShoulderPitchBase", "mc-RightShoulderPitchBase"):
            seat_depth = 8.0
            spec = "ISO4762-M4x14"
        elif c["id"] == "mc-NeckYawBase":
            seat_depth = 7.0
            spec = "ISO4762-M3x14"
        else:
            seat_depth = float(ia["thicknessMm"])
            spec = c["fastener"]
        tag = c["id"][3:] if c["id"].startswith("mc-") else c["id"]
        for idx, (hu, hv) in enumerate(ia["holes"]):
            p_loc = orig + float(hu) * u + float(hv) * v - seat_depth * ax
            place_bolt(a_id, tag, idx, spec, p_loc, -ax, u)
            n_bolted += 1

    # 2. Wrist CNC L-adapter to PalmBlock (8 bolts, 4 per hand).
    n_wrist = 0
    for parent_id, xs in (("LeftGrip", (17.0, 29.0)), ("RightGrip", (-17.0, -29.0))):
        for idx, (bx, by) in enumerate((x, y) for x in xs for y in (-10.0, 10.0)):
            place_bolt(
                parent_id,
                "HandFlange",
                idx,
                "ISO4762-M3x14",
                np.array([bx, by, -37.0]),
                np.array([0.0, 0.0, 1.0]),
                np.array([1.0, 0.0, 0.0]),
            )
            n_wrist += 1

    # 3. Internal PCB mounting screws (27 bolts).
    boards_by_id = {b["id"]: b for b in base_doc.get("electrical", {}).get("boards", [])}
    pcb_specs = (
        ("PowerBoard", "board-P1", "ISO4762-M3x8", None, "Standoff"),
        ("ComputeCarrier", "pcb-shepherd-150", "ISO4762-M3x8", {"hole-1", "hole-2", "hole-3", "hole-4"}, "Standoff"),
        ("R1", "board-R1", "ISO4762-M2x6", None, "Mount"),
        ("B1", "board-B1", "ISO4762-M2x6", None, "Mount"),
        ("C1", "board-C1", "ISO4762-M2x6", {"hole-1", "hole-2", "hole-3", "hole-4", "hole-5"}, "Mount"),
    )
    n_pcb = 0
    for board_inst_id, elec_id, spec, allow_ids, tag in pcb_specs:
        eb = boards_by_id[elec_id]
        idx = 0
        for h in eb.get("holes", []):
            if allow_ids is not None and h.get("id") not in allow_ids:
                continue
            p_loc = np.array([float(h["at"][0]), float(h["at"][1]), 1.6])
            place_bolt(
                board_inst_id,
                tag,
                idx,
                spec,
                p_loc,
                np.array([0.0, 0.0, 1.0]),
                np.array([1.0, 0.0, 0.0]),
            )
            idx += 1
            n_pcb += 1

    # 4. Front GPU hatch chassis mounting lugs (on ChestFrame) and 12 front-access screws (on FrontHatch).
    def ensure_gpu_lug_part(
        pid: str,
        name: str,
        x0: float,
        x1: float,
        pts_yz: list[tuple[float, float]],
        cap_tris: list[tuple[int, int, int]],
        desc: str,
    ) -> str:
        if pid in items_by_id:
            return pid
        verts, tris = _extrude_yz_prism(x0, x1, pts_yz, cap_tris)
        _assert_single_manifold_shell(pid, verts, tris)
        part = _make_faceted_part(
            pid,
            name,
            verts,
            tris,
            color="#a9bac0",
            material="aluminum 7075",
            description=desc,
        )
        part["category"] = "GPU mount"
        base_doc["items"].append(part)
        items_by_id[pid] = part
        return pid

    def mount_gpu_lug(inst_id: str, part_id: str, x_cf: float) -> None:
        assert inst_id not in insts_by_id, f"Duplicate lug instance ID: {inst_id}"
        cf = insts_by_id["ChestFrame"]
        t_cf = _t_from(cf["transform"]["translation"], cf["transform"]["rotation"])
        t_loc = np.eye(4)
        t_loc[:3, 3] = [x_cf, 0.0, 0.0]
        t_w = t_cf @ t_loc
        ex_w, ey_w, ez_w = _euler_xyz_from_rot(t_w[:3, :3])
        lug_inst = {
            "id": inst_id,
            "name": inst_id,
            "partId": part_id,
            "group": "GPU mount",
            "grounded": False,
            "transform": {
                "translation": {
                    "x": round(float(t_w[0, 3]), 4),
                    "y": round(float(t_w[1, 3]), 4),
                    "z": round(float(t_w[2, 3]), 4),
                },
                "rotation": {"x": ex_w, "y": ey_w, "z": ez_w},
            },
        }
        bd["instances"].append(lug_inst)
        insts_by_id[inst_id] = lug_inst
        rc_a = f"mate-Mount{inst_id}-a"
        rc_b = f"mate-Mount{inst_id}-b"
        bd["connectors"].append({
            "id": rc_a,
            "instanceId": "ChestFrame",
            "position": {"x": round(float(x_cf), 4), "y": 0.0, "z": 0.0},
            "rotation": {"x": 0.0, "y": 0.0, "z": 0.0},
        })
        bd["connectors"].append({
            "id": rc_b,
            "instanceId": inst_id,
            "position": {"x": 0.0, "y": 0.0, "z": 0.0},
            "rotation": {"x": 0.0, "y": 0.0, "z": 0.0},
        })
        bd["mates"].append({
            "id": f"mate-Mount{inst_id}",
            "name": f"Mount{inst_id}",
            "type": "fasten",
            "a": {"instanceId": "ChestFrame", "connectorId": rc_a},
            "b": {"instanceId": inst_id, "connectorId": rc_b},
        })

    lug_top_pid = ensure_gpu_lug_part(
        "part-FrontHatchLugTop",
        "FrontHatchLugTop",
        -5.0,
        5.0,
        [(-68.9, 239.8), (-55.5, 239.8), (-55.5, 252.5), (-59.5, 252.5), (-65.4, 248.0), (-68.9, 242.0)],
        [(0, 1, 5), (1, 4, 5), (1, 2, 4), (2, 3, 4)],
        "CNC 7075 upper threaded GPU hatch mounting lug",
    )
    lug_bot_pid = ensure_gpu_lug_part(
        "part-FrontHatchLugBot",
        "FrontHatchLugBot",
        -4.3,
        4.3,
        [(-63.8, 97.0), (-55.5, 97.0), (-55.5, 120.0), (-66.9, 120.0), (-64.6, 103.0)],
        [(0, 1, 4), (1, 2, 4), (2, 3, 4)],
        "CNC 7075 lower threaded GPU hatch mounting lug",
    )
    for lid, lpid, x_cf in (
        ("FrontHatchLugTL", lug_top_pid, 83.5),
        ("FrontHatchLugTR", lug_top_pid, -83.5),
        ("FrontHatchLugBL", lug_bot_pid, 80.5),
        ("FrontHatchLugBR", lug_bot_pid, -80.5),
    ):
        mount_gpu_lug(lid, lpid, x_cf)

    n_gpu = 0
    for tag, pos_loc, dir_loc in (
        ("BayMountTL", (83.5, -8.5, 65.7), (0.0, -1.0, 0.0)),
        ("BayMountTR", (-83.5, -8.5, 65.7), (0.0, -1.0, 0.0)),
        ("BayMountBL", (80.5, -6.358, -61.0), (0.0, -0.99238, -0.12319)),
        ("BayMountBR", (-80.5, -6.358, -61.0), (0.0, -0.99238, -0.12319)),
    ):
        place_bolt(
            "FrontHatch",
            tag,
            0,
            "ISO4762-M3x12",
            np.array(pos_loc),
            np.array(dir_loc),
            np.array([1.0, 0.0, 0.0]),
        )
        n_gpu += 1
    for tag, xs in (("FanMountL", (7.0, 87.0)), ("FanMountR", (-87.0, -7.0))):
        idx = 0
        for fx in xs:
            for fz in (-34.5, 45.5):
                place_bolt(
                    "FrontHatch",
                    tag,
                    idx,
                    "ISO4762-M3x8",
                    np.array([fx, -8.5, fz]),
                    np.array([0.0, -1.0, 0.0]),
                    np.array([1.0, 0.0, 0.0]),
                )
                idx += 1
                n_gpu += 1

    # Remove the 4 now-instantiated BOM-only fastener rows to avoid double-counting.
    instantiated_bom_ids = {"ISO4762-M5x14", "ISO4762-M4x10", "ISO4762-M3x8", "ISO4762-M3x10"}
    if base_doc.get("bom") and isinstance(base_doc["bom"].get("items"), list):
        base_doc["bom"]["items"] = [
            it for it in base_doc["bom"]["items"] if it.get("id") not in instantiated_bom_ids
        ]

    # Final triangle/vertex budget verification against xl limits (524,288 tris / 262,144 verts).
    total_robot_tris = 0
    total_robot_verts = 0
    for inst in bd["instances"]:
        for nd in items_by_id[inst["partId"]].get("data", {}).get("cad", {}).get("nodes", []):
            if nd.get("type") == "faceted":
                total_robot_tris += len(nd["triangles"]) // 3
                total_robot_verts += len(nd["vertices"])
    print(
        f"  Added ISO 4762 bolts: bolted_joints={n_bolted} wrist_flange={n_wrist} pcb={n_pcb} gpu_hatch={n_gpu} "
        f"(total_added={n_bolted + n_wrist + n_pcb + n_gpu}), total_instances={len(bd['instances'])}, "
        f"total_robot_T={total_robot_tris:,}, total_robot_V={total_robot_verts:,}"
    )
    assert n_bolted == 316, f"Expected 316 bolted-joint bolts, got {n_bolted}"
    assert n_wrist == 8, f"Expected 8 wrist-flange bolts, got {n_wrist}"
    assert n_pcb == 27, f"Expected 27 PCB bolts, got {n_pcb}"
    assert n_gpu == 12, f"Expected 12 GPU hatch bolts, got {n_gpu}"
    assert total_robot_tris <= 500000, f"total_robot_T={total_robot_tris} exceeds 500000 budget"
    assert total_robot_verts <= 250000, f"total_robot_V={total_robot_verts} exceeds 250000 budget"


def build_hand_demo_clip(hand_doc: dict, hand_mate_maps: dict[str, dict[str, str]]) -> dict:
    """Build synchronized full-body HandDemo clip (arms raised, twin 9-DOF hands cycling 4 gestures)."""
    hd = hand_doc["items"][0]["data"]
    schedule = [
        ("CloseHand", 900, 1650, 2050, 2500),
        ("Pinch",     2500, 3250, 3650, 4100),
        ("KeyGrip",   4100, 4850, 5250, 5700),
        ("Peace",     5700, 6400, 6800, 7200),
    ]
    dur_ms = 8200

    tracks: list[dict] = []
    arm_specs = [
        ("mate-LeftShoulderPitch",  -38.0),
        ("mate-RightShoulderPitch",  38.0),
        ("mate-LeftShoulderRoll",    14.0),
        ("mate-RightShoulderRoll",  -14.0),
        ("mate-LeftElbowPitch",     -72.0),
        ("mate-RightElbowPitch",     72.0),
        ("mate-LeftWristRoll",      -52.0),
        ("mate-RightWristRoll",      52.0),
        ("mate-LeftWristPitch",     -10.0),
        ("mate-RightWristPitch",     10.0),
    ]
    for mid, hold_val in arm_specs:
        tracks.append({
            "mateId": mid,
            "easing": "smooth",
            "keyframes": [
                {"t": 0, "angle": 0.0},
                {"t": 900, "angle": hold_val},
                {"t": 7200, "angle": hold_val},
                {"t": dur_ms, "angle": 0.0},
            ],
        })

    def map_time(t_orig: float, t0: int, t1: int, t2: int, t3: int) -> int:
        if t_orig <= 1000.0:
            return round(t0 + (t_orig / 1000.0) * (t1 - t0))
        if t_orig <= 1400.0:
            return round(t1 + ((t_orig - 1000.0) / 400.0) * (t2 - t1))
        return round(t2 + ((t_orig - 1400.0) / 1000.0) * (t3 - t2))

    # Collect union of valid hand mateIds and each mate's open-hand (t=0) keyframe.
    valid_mids = set(hand_mate_maps["Right"].keys())
    clip_map = {cl["name"]: {tr["mateId"]: tr["keyframes"] for tr in cl["tracks"]} for cl in hd["animations"]}
    open_kf: dict[str, dict] = {}
    all_hand_mids: list[str] = []
    seen_mids: set[str] = set()
    for cname, *_ in schedule:
        for mid, kfs in clip_map[cname].items():
            if mid not in valid_mids or not kfs:
                continue
            if mid not in seen_mids:
                seen_mids.add(mid)
                all_hand_mids.append(mid)
            if mid not in open_kf:
                open_kf[mid] = copy.deepcopy(kfs[0])

    def _emit_kf(kf: dict, t_new: int, mirror: bool) -> dict:
        out = {"t": int(t_new)}
        if "angle" in kf:
            val = float(kf["angle"])
            out["angle"] = round(-val if (mirror and val != 0.0) else val, 4)
        else:
            p = kf["position"]
            r = kf["rotation"]
            if mirror:
                out["position"] = [round(-float(p[0]), 4) if float(p[0]) != 0.0 else 0.0, round(float(p[1]), 4), round(float(p[2]), 4)]
                out["rotation"] = _mirror_euler_x(r[0], r[1], r[2])
            else:
                out["position"] = [round(float(x), 4) for x in p]
                out["rotation"] = [round(float(x), 4) for x in r]
        return out

    for orig_mid in all_hand_mids:
        neutral = open_kf[orig_mid]
        pts_raw: dict[int, dict] = {0: neutral, 900: neutral, 7200: neutral, dur_ms: neutral}
        for cname, t0, t1, t2, t3 in schedule:
            kfs = clip_map[cname].get(orig_mid)
            if kfs:
                keep_idxs = {i for i in range(0, len(kfs), 2)} | {0, len(kfs) - 1}
                for i, kf in enumerate(kfs):
                    if i not in keep_idxs and int(round(float(kf["t"]))) not in (1000, 1400):
                        continue
                    tn = map_time(float(kf["t"]), t0, t1, t2, t3)
                    if tn not in pts_raw or tn in (t0, t3):
                        pts_raw[tn] = kf
            else:
                pts_raw.setdefault(t0, neutral)
                pts_raw.setdefault(t3, neutral)
        ts_sorted = sorted(pts_raw.keys())
        for side, mirror in (("Right", False), ("Left", True)):
            tracks.append({
                "mateId": hand_mate_maps[side][orig_mid],
                "easing": "linear",
                "keyframes": [_emit_kf(pts_raw[t], t, mirror) for t in ts_sorted],
            })

    return {
        "id": "anim-hand-demo",
        "name": "HandDemo",
        "durationMs": dur_ms,
        "tracks": tracks,
    }


def main() -> int:
    ap = argparse.ArgumentParser(description=__doc__)
    ap.add_argument("--ir-out", type=pathlib.Path, default=None, help="Export canonical text IR instead of OUT_PCAD")
    ap.add_argument("--asm-name", default="Shepherd-150-Full-Viz", help="Root assembly display name")
    ap.add_argument("--requirements-out", type=pathlib.Path, default=None, help="Optional present-rule requirements JSON path")
    args = ap.parse_args()

    base_src = BASE_PCAD if BASE_PCAD.is_file() else BASE_PCAD_IR
    for p in (PUPPYCAD_BIN, base_src, DEEP_CONCEPT_IR, A1_IR, POWER_DETAIL_IR, HAND_OPT12_IR):
        if not p.is_file():
            sys.exit(f"Missing required file: {p}")

    base_doc = dump_pcad(base_src)
    deep_doc = dump_pcad(DEEP_CONCEPT_IR)
    a1_doc = dump_pcad(A1_IR)
    power_detail_doc = dump_pcad(POWER_DETAIL_IR)
    hand_doc = dump_pcad(HAND_OPT12_IR)

    upgrade_power_board_models(base_doc, power_detail_doc)
    integrate_real_a1_pcb(base_doc, a1_doc)

    bd = base_doc["items"][0]["data"]
    dd = deep_doc["items"][0]["data"]

    # Snapshot stock leg connectors/mates before applying the 28 mm rearward-knee upgrade.
    stock_leg_bd = {
        "connectors": copy.deepcopy(bd["connectors"]),
        "mates": copy.deepcopy(bd["mates"]),
    }

    upgrade_deep_squat_legs(base_doc, deep_doc)

    # Convert Pelvis from grounded=true to world-fastened via mate-Base so Walk/AssToGrass pelvis tracks execute.
    pelvis = next((inst for inst in bd["instances"] if inst.get("id") == "Pelvis"), None)
    if pelvis is None:
        raise RuntimeError("Pelvis instance not found in base PCAD")
    pelvis["grounded"] = False

    existing_conns = {c["id"] for c in bd.get("connectors", [])}
    for cid in ("mate-Base-a", "mate-Base-b"):
        if cid not in existing_conns:
            src_c = next((c for c in dd.get("connectors", []) if c.get("id") == cid), None)
            if src_c is None:
                raise RuntimeError(f"Connector {cid} missing from {DEEP_CONCEPT_IR}")
            bd["connectors"].append(copy.deepcopy(src_c))

    existing_mates = {m["id"] for m in bd.get("mates", [])}
    if "mate-Base" not in existing_mates:
        src_m = next((m for m in dd.get("mates", []) if m.get("id") == "mate-Base"), None)
        if src_m is None:
            raise RuntimeError(f"mate-Base missing from {DEEP_CONCEPT_IR}")
        bd["mates"].insert(0, copy.deepcopy(src_m))

    mate_ids = {m["id"] for m in bd["mates"]}

    open160 = find_anim(dd, "Open160")
    retimed_step = find_anim(bd, "RetimedStep")
    service = find_anim(bd, "Service")
    gpu_exchange = find_anim(bd, "GPUExchange")
    head_sweep = find_anim(bd, "HeadSweep")

    deep160_t = find_deepest_t(open160)

    ass_to_grass = downsample_clip(open160, 4, "AssToGrass", "anim-ass-to-grass", [3300, deep160_t])
    walk = retarget_walk_to_deep_legs(
        stock_leg_bd,
        bd,
        downsample_clip(retimed_step, 5, "Walk", "anim-walk", [2000]),
    )
    _ensure_passive_home_servos(bd)
    hand_mate_maps = integrate_optimal12_hands(base_doc, hand_doc)
    add_missing_bolts(base_doc)
    mate_ids = {m["id"] for m in bd["mates"]}
    hand_demo = build_hand_demo_clip(hand_doc, hand_mate_maps)

    ordered = [ass_to_grass, walk, hand_demo, copy.deepcopy(service), copy.deepcopy(gpu_exchange), copy.deepcopy(head_sweep)]
    for clip in ordered:
        missing = [tr["mateId"] for tr in clip.get("tracks", []) if tr["mateId"] not in mate_ids]
        if missing:
            raise RuntimeError(f"Clip {clip['name']} references missing mates: {missing}")
        validate_clip_limits(bd, clip)

    bd["animations"] = ordered
    base_doc["items"][0]["name"] = args.asm_name
    bd["name"] = args.asm_name

    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as tf:
        json.dump(base_doc, tf, separators=(",", ":"))
        tmp_json = pathlib.Path(tf.name)
    try:
        if args.ir_out is not None:
            args.ir_out.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run([str(PUPPYCAD_BIN), "--ir", str(tmp_json), str(args.ir_out)], check=True)
            out_path = args.ir_out
        else:
            OUT_PCAD.parent.mkdir(parents=True, exist_ok=True)
            subprocess.run([str(PUPPYCAD_BIN), "--pack", str(tmp_json), str(OUT_PCAD)], check=True)
            out_path = OUT_PCAD
    finally:
        tmp_json.unlink(missing_ok=True)

    if args.requirements_out is not None:
        args.requirements_out.parent.mkdir(parents=True, exist_ok=True)
        req = {
            "version": 1,
            "assembly": args.asm_name,
            "rules": [
                {
                    "id": "installed",
                    "type": "present",
                    "instances": [inst["id"] for inst in bd["instances"]],
                }
            ],
        }
        args.requirements_out.write_text(json.dumps(req, indent=2) + "\n", encoding="utf-8")
        print(f"Wrote {args.requirements_out} ({len(bd['instances'])} instances)")

    print(f"Wrote {out_path} ({out_path.stat().st_size:,} bytes)")
    print(f"  instances={len(bd['instances'])} boards={len(base_doc['electrical']['boards'])}")
    print(f"  AssToGrass deepest_t={deep160_t}ms")
    for clip in ordered:
        max_kfs = max((len(t.get("keyframes", [])) for t in clip.get("tracks", [])), default=0)
        print(f"  clip {clip['name']:12s} dur={clip['durationMs']}ms tracks={len(clip['tracks'])} max_kfs={max_kfs}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
