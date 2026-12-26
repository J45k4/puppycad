"""Machining operations on the installed Shepherd fasteners, in millimetres.

The base assembly has already been posed. Work in each screw's shoulder
frame (+Z toward the head), then transform the cuts into the part being
machined. The receiving tap drill and nominal shank both stay in the CAD.
"""

import hashlib
import json
from collections import defaultdict

import manifold3d as md
import numpy as np
from scipy.spatial.transform import Rotation


def xyz(v):
    return np.array([v[k] for k in "xyz"])


def vector(p):
    return dict(zip("xyz", (np.round(p, 6) + 0.0).tolist(), strict=True))


def pose(instance):
    t = instance["transform"]
    m = np.eye(4)
    m[:3, :3] = Rotation.from_euler("XYZ", xyz(t["rotation"]), degrees=True).as_matrix()
    m[:3, 3] = xyz(t["translation"])
    return m


def bore(radius, bottom, top, segments=20):
    return md.Manifold.cylinder(top - bottom, radius, radius, segments).translate((0, 0, bottom))


def block(lo, hi):
    return md.Manifold.cube(np.subtract(hi, lo)).translate(lo)


class MachineMounts:
    def __init__(self, doc, hardware, load_solid, validate_shell):
        self.data = doc["items"][0]["data"]
        self.mech = doc["mechanical"]
        self.parts = {x["id"]: x for x in doc["items"][1:]}
        self.inst = {x["id"]: x for x in self.data["instances"]}
        self.frames = {name: pose(i) for name, i in self.inst.items()}
        self.faces = {(x["partId"], x["name"]): x for x in self.mech["interfaces"]}
        self.hardware = hardware
        self.load_solid = load_solid
        self.validate_shell = validate_shell
        self.cuts = defaultdict(list)
        self.pads = defaultdict(list)
        self.links = []

    def pid(self, name):
        return self.inst[name]["partId"]

    def node(self, pid):
        (node,) = [n for n in self.parts[pid]["data"]["cad"]["nodes"] if n["type"] == "faceted"]
        return node

    def frame(self, target, tool):
        return np.round(np.linalg.inv(self.frames[target]) @ self.frames[tool], 10)

    def cut(self, target, bolt, tool):
        self.cuts[self.pid(target)].append(tool.transform(self.frame(target, bolt)[:3]))

    def pad(self, target, bolt, tool):
        self.pads[self.pid(target)].append(tool.transform(self.frame(target, bolt)[:3]))

    def pattern(self, target, name, role, thread, diameter, depth, origin, axis, u):
        pid = self.pid(target)
        key = pid, name
        row = {
            "id": f"if-{pid}-{name}",
            "name": name,
            "partId": pid,
            "kind": "bolt_pattern",
            "role": role,
            "thread": thread,
            "holeDiameterMm": diameter,
            "thicknessMm": depth,
            "origin": vector(origin),
            "axis": vector(axis),
            "uAxis": vector(u),
            "holes": [[0, 0]],
        }
        if key in self.faces:
            assert self.faces[key] == row, (target, key)
        else:
            self.faces[key] = row
            self.mech["interfaces"].append(row)
        return row

    def screw(self, bolt):
        spec = self.parts[self.pid(bolt)]["part_number"]
        thread, length = spec.removeprefix("ISO4762-").split("x")
        return self.pattern(
            bolt,
            "ExternalThread",
            "external_thread",
            thread,
            float(thread[1:]),
            float(length),
            np.zeros(3),
            np.array([0, 0, -1]),
            np.array([1, 0, 0]),
        )

    def engage(self, bolt, target, face):
        """Map by installed position. Array order changes on mirrored flanges."""
        screw = self.screw(bolt)
        assert face["thread"] == screw["thread"]
        t = self.frame(target, bolt)
        axis, u = xyz(face["axis"]), xyz(face["uAxis"])
        point = t[:3, 3] - xyz(face["origin"])
        offset = [point @ u, point @ np.cross(axis, u)]
        distance = np.linalg.norm(np.array(face["holes"]) - offset, axis=1)
        assert distance.min() < 0.001 and axis @ t[:3, 2] > 0.99999, (bolt, target, distance)
        grip = point @ axis
        assert 0 < screw["thicknessMm"] - grip <= face["thicknessMm"] + 0.001, (bolt, target, grip)
        self.links.append(
            {
                "id": "mc-Tap-" + bolt,
                "name": "Tap-" + bolt,
                "assemblyId": self.data["id"],
                "kind": "thread_engagement",
                "a": {"instanceId": bolt, "interface": screw["name"]},
                "b": {"instanceId": target, "interface": face["name"], "holeIndex": int(distance.argmin())},
            }
        )

    def structural(self):
        for c in self.mech["connections"]:
            if c["kind"] != "bolted":
                continue
            host, receiver = (c[k]["instanceId"] for k in ("a", "b"))
            face = self.faces[self.pid(receiver), c["b"]["interface"]]
            tag = c["id"].removeprefix("mc-")
            for idx in range(len(face["holes"])):
                bolt = self.hardware[host, tag, idx]
                self.engage(bolt, receiver, face)
                # Retain the specified 4/5/6 mm grip lands. The source drilled
                # only through those lands, leaving the rear webs unrelieved.
                if host == "ChestFrame" and tag.endswith("ShoulderPitchBase"):
                    self.cut(host, bolt, bore(3.9, 0, 5))
                elif host == "ChestFrame" and tag == "NeckYawBase":
                    self.cut(host, bolt, bore(3.1, 0, 4))
                elif host == "Pelvis" and tag == "WaistYawBase":
                    self.cut(host, bolt, bore(3.9, 0, 8))
                elif host == "Pelvis" and tag == "LeftHipPitchBase":
                    # The two opposing hip patterns share their 20 mm cavity.
                    # Open the solid central web from the adjacent side edge.
                    x, y, z = self.frame(host, bolt)[:3, 3]
                    if abs(y) > 50:
                        self.cut(host, bolt, bore(4.75, 0, 2 * x))
                        y0, y1 = sorted((y, np.sign(y) * 71))
                        self.cuts[self.pid(host)].append(block((-x, y0, z - 4.75), (x, y1, z + 4.75)))
                    elif z < -50:
                        self.cut(host, bolt, bore(4.75, 0, 2 * x))
                elif host.endswith("ThighTop") and tag.endswith("HipYawBase"):
                    if self.frame(host, bolt)[1, 3] < 0:
                        # A side opening above the M4 seat also clears the key.
                        self.cut(host, bolt, bore(3.9, 0, 18))
                elif host.endswith("Shin") and tag.endswith("AnkleLowerDriveBase"):
                    self.cut(host, bolt, bore(3.1, 0, 1))
                elif host.endswith("Forearm") and tag.endswith("WristRollBase"):
                    self.cut(host, bolt, bore(3.1, 0, 5))
                elif host.endswith("Grip") and tag.endswith("WristPitchDrive"):
                    self.cut(host, bolt, bore(1.7, -4.5, 0.5))

    def tap(self, target, bolt, name, grip, depth, through=False):
        """Form a drilled pilot, preserving a bottom allowance on blind holes."""
        screw = self.screw(bolt)
        thread = screw["thread"]
        drill = {"M2": 1.6, "M3": 2.5}[thread]
        self.cut(target, bolt, bore(drill / 2, -grip - depth - (0.2 if through else 0.5), -grip + 0.1))
        t = self.frame(target, bolt)
        face = self.pattern(
            target, name, "thru", thread, drill, depth, t[:3, 3] - grip * t[:3, 2], t[:3, 2], t[:3, 0]
        )
        self.engage(bolt, target, face)

    def palm(self):
        # The older serial wrist is the source for the full-body preset.
        # Keep the tapped material below the two diagonal thumb drives.
        for side in ("Left", "Right"):
            grip, palm = side + "Grip", side + "Hand_PalmBlock"
            bosses, pocket = [], []
            for i in range(4):
                bolt = self.hardware[grip, "HandFlange", i]
                self.cut(grip, bolt, bore(1.7, -10, 1))
                pocket.append(bore(3.25, -10, -5).transform(self.frame(grip, bolt)[:3]))
                bosses.append(bore(3, -9.6, -5).transform(self.frame(palm, bolt)[:3]))
                self.tap(palm, bolt, f"FlangeTap{i}", 5, 3.5)
            self.pads[self.pid(palm)].append(md.Manifold.batch_hull(bosses))
            # The old bench pattern has two blind bores behind the new
            # flange. Omit those drills rather than enclosing empty pockets.
            x = 9.526279 if side == "Left" else -9.526279
            for y in (-5.5, 5.5):
                self.pads[self.pid(palm)].append(bore(1.8, 46.4, 50.1).translate((x, y, 0)))
            self.cuts[self.pid(grip)].append(md.Manifold.batch_hull(pocket))
            self.cuts[self.pid(palm)].append(bore(4.2, 41, 46.7))
            self.cut(grip, palm, bore(4.2, 36, 47))

    def electronics(self):
        # The P1 and A1 mounting posts used to be clearance tubes. Convert
        # them to tapped metal posts. Match the physical post, not PCB order.
        for pcb, height in (("PowerBoard", 6), ("ComputeCarrier", 12)):
            posts = [f"{pcb}Standoff{i}" for i in range(4)]
            for i in range(4):
                bolt = self.hardware[pcb, "Standoff", i]
                post = min(posts, key=lambda p: np.linalg.norm(self.frame(p, bolt)[:2, 3]))
                assert np.linalg.norm(self.frame(post, bolt)[:2, 3]) < 0.001
                posts.remove(post)
                self.pad(post, bolt, bore(2.0, -1.6 - height, -1.6))
                self.tap(post, bolt, "MountTap", 1.6, height, through=True)
        for pcb, carrier, height, n in (("B1", "CellCradle", 4, 6), ("R1", "LinkCarrier", 3.5, 8)):
            for i in range(n):
                bolt = self.hardware[pcb, "Mount", i]
                self.pad(carrier, bolt, bore(1.45, -1.6 - height - 0.2, -1.6))
                self.tap(carrier, bolt, f"MountTap{i}", 1.6, height - 0.5)
        for i, side in enumerate("RRLLR"):
            self.tap("C1Rail" + side, self.hardware["C1", "Mount", i], f"ChargerTap{i}", 1.6, 3, through=True)

    def hatch(self):
        hatch = "FrontHatch"
        for side, fan in (("L", "LeftFanFrame"), ("R", "RightFanFrame")):
            for i in range(4):
                bolt = self.hardware[hatch, "FanMount" + side, i]
                self.pad(hatch, bolt, bore(2.7, -3.1, -2))
                self.cut(hatch, bolt, bore(1.7, -3.5, 1))
                self.tap(fan, bolt, f"FanTap{i}", 3.1, 6)
        swap = next(a for a in self.data["animations"] if a["name"] == "GPUExchange")
        (slide,) = swap["tracks"]
        keys = slide["keyframes"]
        assert slide["mateId"] == "mate-SeatFrontHatch" and len(keys) == 6
        assert keys[0]["position"] == keys[1]["position"] == keys[-2]["position"] == keys[-1]["position"]
        for level, grip in (("T", 4.4), ("B", 4.05)):
            for side in "LR":
                corner = level + side
                bolt = self.hardware[hatch, "BayMount" + corner, 0]
                lug = "FrontHatchLug" + corner
                self.pad(hatch, bolt, bore(2.85, -grip, -1))
                self.cut(hatch, bolt, bore(1.7, -grip - 0.5, 1))
                self.cut(hatch, bolt, bore(3, 0, 3))
                # Both lugs of each pair use a single part definition.
                if side == "L":
                    self.cut(lug, bolt, bore(3.15, -grip, 2))
                    self.tap(lug, bolt, "HatchTap", grip, 7)
                else:
                    self.engage(bolt, lug, self.faces[self.pid(lug), "HatchTap"])
                # Back each screw out before lifting the cover. At 0.5 mm
                # per turn, 13 turns clear even the 5.95 mm lower engagement
                # and leave the tip in the cover until it comes back.
                turns, pitch = 13, 0.5
                stroke = turns * pitch
                self.links[-1]["withdrawalMm"] = stroke
                mount = "mate-Mount" + bolt
                anchor = next(c for c in self.data["connectors"] if c["id"] == mount + "-a")
                x, y, z = xyz(anchor["position"]).tolist()
                assert xyz(anchor["rotation"]).tolist() == [90, 0, 0]
                swap["tracks"].append(
                    {
                        "mateId": mount,
                        "easing": "smooth",
                        "keyframes": [
                            {
                                "t": keys[k]["t"],
                                "position": [x, round(y - out * stroke, 4), z],
                                "rotation": [90, 0, out * 360 * turns],
                            }
                            for k, out in ((0, 0), (1, 1), (-2, 1), (-1, 0))
                        ],
                    }
                )
                if level == "T" and side == "L":
                    self.pads[self.pid(lug)].append(block((-4.5, -66.7, 248.35), (4.5, -57.7, 251.7)))
                # Both outer corners meet the curved chest. Cut the actual
                # frame profile on both ends of each common lug.
                chest = self.load_solid(self.node(self.pid("ChestFrame")))
                self.cuts[self.pid(lug)].append(chest.transform(self.frame(lug, "ChestFrame")[:3]))

    def write(self, pid):
        node = self.node(pid)
        stock = self.load_solid(node)
        raw = md.Manifold.batch_boolean([stock, *self.pads[pid]], md.OpType.Add)
        result = md.Manifold.batch_boolean([raw, *self.cuts[pid]], md.OpType.Subtract).simplify(0.0002)
        assert result.status() == md.Error.NoError and not result.is_empty(), (pid, result.status())
        mesh = result.to_mesh64()
        vertices = np.round(mesh.vert_properties[:, :3], 6).tolist()
        triangles = mesh.tri_verts.ravel().tolist()
        self.validate_shell(pid, vertices, triangles)
        assert len(vertices) <= 4096 and len(triangles) <= 8192 * 3, (pid, len(vertices), len(triangles) // 3)
        node.update(vertices=vertices, triangles=triangles)
        payload = json.dumps({"vertices": vertices, "triangles": triangles}, separators=(",", ":")).encode()
        node["import"].update(file=pid + "-mounts.generated", sha256=hashlib.sha256(payload).hexdigest())

    def build(self):
        self.structural()
        self.palm()
        self.electronics()
        self.hatch()
        for pid in sorted(set(self.cuts) | set(self.pads)):
            self.write(pid)
        self.mech["connections"].extend(self.links)
        print(f"  Thread engagements: {len(self.links)}, machined parts: {len(self.cuts)}")
