#!/usr/bin/env python3
"""Build Shepherd-150-Full-Viz.pcad combining the GPU-internal robot with the 28 mm rearward-knee Deep-Concept legs and limit-compliant AssToGrass, Walk (retargeted), Service, GPUExchange, and HeadSweep clips."""

import copy
import json
import math
import pathlib
import subprocess
import sys
import tempfile

import numpy as np

PUPPYCAD_BIN = pathlib.Path("workdir/flexscript/puppycad")
BASE_PCAD = pathlib.Path("workdir/shepherd-150/puppycad-web/projects/Shepherd-150-GPU-internal.pcad")
DEEP_CONCEPT_IR = pathlib.Path("/home/teppo/Work/my/designs/shepherd/r34/wide-squat/Shepherd-150-Deep-Concept.pcad.ir")
A1_IR = pathlib.Path("/home/teppo/Work/my/designs/shepherd/electronics/a1/Shepherd-150-A1.pcad.ir")
POWER_DETAIL_IR = pathlib.Path("/home/teppo/Work/my/designs/shepherd/electronics/power/integrated/Shepherd-150-Power.pcad.ir")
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


def main() -> int:
    for p in (PUPPYCAD_BIN, BASE_PCAD, DEEP_CONCEPT_IR, A1_IR, POWER_DETAIL_IR):
        if not p.is_file():
            sys.exit(f"Missing required file: {p}")

    base_doc = dump_pcad(BASE_PCAD)
    deep_doc = dump_pcad(DEEP_CONCEPT_IR)
    a1_doc = dump_pcad(A1_IR)
    power_detail_doc = dump_pcad(POWER_DETAIL_IR)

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

    ordered = [ass_to_grass, walk, copy.deepcopy(service), copy.deepcopy(gpu_exchange), copy.deepcopy(head_sweep)]
    for clip in ordered:
        missing = [tr["mateId"] for tr in clip.get("tracks", []) if tr["mateId"] not in mate_ids]
        if missing:
            raise RuntimeError(f"Clip {clip['name']} references missing mates: {missing}")
        validate_clip_limits(bd, clip)

    bd["animations"] = ordered
    base_doc["items"][0]["name"] = "Shepherd-150-Full-Viz"

    OUT_PCAD.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.NamedTemporaryFile("w", suffix=".json", delete=False, encoding="utf-8") as tf:
        json.dump(base_doc, tf, separators=(",", ":"))
        tmp_json = pathlib.Path(tf.name)
    try:
        subprocess.run([str(PUPPYCAD_BIN), "--pack", str(tmp_json), str(OUT_PCAD)], check=True)
    finally:
        tmp_json.unlink(missing_ok=True)

    print(f"Wrote {OUT_PCAD} ({OUT_PCAD.stat().st_size:,} bytes)")
    print(f"  instances={len(bd['instances'])} boards={len(base_doc['electrical']['boards'])}")
    print(f"  AssToGrass deepest_t={deep160_t}ms")
    for clip in ordered:
        max_kfs = max((len(t.get("keyframes", [])) for t in clip.get("tracks", [])), default=0)
        print(f"  clip {clip['name']:12s} dur={clip['durationMs']}ms tracks={len(clip['tracks'])} max_kfs={max_kfs}")
    return 0

if __name__ == "__main__":
    raise SystemExit(main())
