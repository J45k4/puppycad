"""Read-only product acceptance checks against native PuppyCAD assemblies."""
from copy import deepcopy
import json
from pathlib import Path
import subprocess
import tempfile

ROOT = Path(__file__).resolve().parents[1]
CAD = ROOT / "workdir/flexscript/puppycad"
ARM = ROOT / "tests/fixtures/assembly.pcad"
SPEC = ROOT / "examples/arm.requirements.json"
PRODUCT = json.loads(SPEC.read_text())
ROTATION = PRODUCT["rules"][1]


def run(*args, expected=0, stdin=None):
    proc = subprocess.run([CAD, *args], input=stdin, text=True, capture_output=True, timeout=30)
    assert proc.returncode == expected, (args, proc.returncode, proc.stderr, proc.stdout[:900])
    return json.loads(proc.stdout)


def check(project, spec=PRODUCT, expected=0):
    before = project.read_bytes()
    result = run("--project", project, "check-requirements", "-", expected=expected, stdin=json.dumps(spec))
    assert before == project.read_bytes(), "A read-only check changed the candidate"
    assert result["passed"] == (expected == 0), result
    assert result["ok"] == (expected != 2), result
    if expected != 2:
        assert result["passedCount"] + result["failedCount"] == len(spec["rules"])
        assert [r["id"] for r in result["results"]] == [r["id"] for r in spec["rules"]]
    return result


def rules(*items):
    return {**PRODUCT, "rules": list(items)}


def test_schema():
    help_text = subprocess.check_output([CAD, "--help"], text=True, timeout=5)
    assert "--validate-requirements" in help_text and "--mcp [--requirements" in help_text
    valid = run("--validate-requirements", SPEC)
    assert valid["status"] == "valid" and valid["ruleCount"] == 2 and "passed" not in valid
    assert run("--validate-requirements", ROOT / "examples/opencar.requirements.json")["ruleCount"] == 14
    assert run("--validate-requirements", ROOT / "examples/opencar-bom.requirements.json")["ruleCount"] == 1
    for args in (["--validate-requirements"], ["--project", ARM, "check-requirements"],
                 ["--live", "--socket", "/no/socket", "check-requirements", "-"],
                 ["--live", "--server", "http://127.0.0.1:1", "check-requirements", "-"]):
        error = run(*args, expected=2, stdin="{")
        assert error["status"] == "invalid" and not error["ok"] and not error["passed"], error
    specs = [
        None, {}, [], rules(), {**PRODUCT, "version": 2}, {**PRODUCT, "assembly": ""},
        {**PRODUCT, "skip": True}, rules(ROTATION, ROTATION), rules({"id": "missing"}),
        rules({"type": "manual", "id": "unimplemented"}),
        rules({"type": "present", "id": "empty", "instances": []}),
        rules({"type": "present", "id": "duplicate", "instances": ["x", "x"]}),
        rules({"type": "mechanical", "id": "invalid", "maxWarnings": -1}),
        rules({"type": "bomUsage", "id": "invalid", "minLines": 0}),
    ]
    for field in ({"id": ""}, {"axis": "up"}, {"rangeDeg": [10, 0]}, {"rangeDeg": [0]},
                  {"rangeDeg": [0, "90"]}, {"rangeDeg": [0, 0]}, {"homeDeg": 95},
                  {"homePose": {"translationMm": [0, 0, 0]}},
                  {"homePose": {"translationMm": [0, 0, 0], "rotationDeg": [0, 0, 0], "scale": 1}},
                  {"target": False}, {"drive": 3}, {"pivotMm": [1, 2]}, {"stationary": [None]},
                  {"maxStepDeg": 0}, {"maxStepDeg": 180}, {"movesWith": []}, {"maxSteepDeg": 5},
                  {"continuous": True}, {"continuous": "yes"}):
        specs.append(rules({**ROTATION, **field}))
    for spec in specs:
        result = run("--validate-requirements", "-", expected=2, stdin=json.dumps(spec))
        assert not result["ok"] and not result["passed"] and result["status"] == "invalid", (spec, result)
    for malformed in ("{", '{"version": 1, "version": 1}', ""):
        assert not run("--validate-requirements", "-", expected=2, stdin=malformed)["ok"]
    check(ARM, rules(), 2)


def test_bom(path):
    part = run("--project", ROOT / "tests/fixtures/extruded-rectangle.pcad", "query", "--bom-usage")["bomUsage"]
    assert part["assembliesChecked"] == 0 and part["unusedInProject"] == part["unused"]
    assert len(part["unusedInProject"]) == 1
    doc = json.loads(ARM.read_text())
    asm = doc["items"][-1]["data"]
    doc["bom"] = {"items": [
        {"id": "pins", "name": "Hinge pins", "quantity": 2, "references": "Base, Upper arm"},
        {"id": "links", "name": "Arm bars", "quantity": 2, "part_id": "part-arm"},
    ]}
    rule = {"type": "bomUsage", "id": "purchases"}
    spec = rules(rule)

    def usage(passed):
        path.write_text(json.dumps(doc))
        result = check(path, spec, int(not passed))["results"][0]
        return result["usage"]

    # References alone cannot fulfill a manual purchase.
    report = usage(False)
    assert report["unused"] == [{"itemId": "pins", "name": "Hinge pins", "required": 2, "allocated": 0}], report
    direct = run("--project", path, "query", "--bom-usage", "--assembly", "assembly-1")
    assert direct["bomUsage"] == report, direct
    missing = run("--project", path, "query", "--bom-usage", "--assembly", "Absent", expected=1)
    assert not missing["ok"]
    allocation = {"itemId": "pins", "quantity": 1, "method": "hardware", "role": "hinge pin", "targets": ["arm-2"]}
    asm["instances"][1]["bomUses"] = [allocation]
    assert usage(False)["mismatches"][0]["allocated"] == 1
    allocation["quantity"] = 2
    assert usage(True)["allocated"] == 6  # Base, two arms, actuator, two pins.
    # Two alternative assemblies share one BOM. Only the second uses the pins.
    other = deepcopy(doc["items"][-1])
    other["id"] = other["data"]["id"] = "assembly-2"
    other["name"] = "With pins"
    doc["items"].append(other)
    del asm["instances"][1]["bomUses"]
    doc["bom"]["items"].append({"id": "washer", "name": "Unused washer", "quantity": 1})
    path.write_text(json.dumps(doc))
    project = run("--project", path, "query", "--bom-usage")["bomUsage"]
    assert project["assembliesChecked"] == 2 and project["assemblyId"] == "assembly-1", project
    assert [row["itemId"] for row in project["unused"]] == ["pins", "washer"], project
    assert [row["itemId"] for row in project["unusedInProject"]] == ["washer"], project
    # Changing the active assembly changes the scoped result only.
    doc["selectedPath"] = [3]
    path.write_text(json.dumps(doc))
    other_report = run("--project", path, "query", "--bom-usage")["bomUsage"]
    assert other_report["unused"] == other_report["unusedInProject"] == project["unusedInProject"]
    assert other_report["assemblyId"] == "assembly-2"
    doc["selectedPath"] = [0]
    doc["items"].pop()
    doc["bom"]["items"].pop()
    asm["instances"][1]["bomUses"] = [allocation]
    allocation["targets"] = ["missing"]
    assert usage(False)["issues"][0]["instanceId"] == "arm-1"
    allocation["targets"] = ["arm-2"]
    allocation["itemId"] = "unknown"
    assert usage(False)["issues"][0]["itemId"] == "unknown"
    allocation["itemId"] = "pins"
    allocation["method"] = "unknown"
    assert usage(False)["issues"]
    allocation["method"] = "hardware"
    doc["bom"]["items"][1]["quantity"] = 1
    assert usage(False)["mismatches"][0]["allocated"] == 2
    doc["bom"]["items"][1]["quantity"] = 2

    # Both members of a grouped electrical row need a placement.
    placements = [{"component_id": "r1"}]
    doc["electrical"] = {
        "components": [{"id": ref.lower(), "reference": ref, "part_number": "10K", "footprint": "0603"}
                       for ref in ("R1", "R2")],
        "boards": [{"id": "pcb", "name": "Board", "placements": placements}],
    }
    assert usage(False)["mismatches"][0] == {"itemId": "comp/r1", "name": "10K", "required": 2, "allocated": 1}
    placements.append({"component_id": "r2"})
    report = usage(True)
    assert report["quantity"] == report["allocated"] == 9, report
    placements.append({"component_id": "r2"})
    assert usage(False)["issues"]
    placements.pop()
    usage(True)
    for field in ("minLines", "minQuantity"):
        outcome = check(path, rules({**rule, field: 50}), 1)
        assert outcome["results"][0]["code"] == "incomplete_bom"


def test_sweep(path):
    # Keep a part active so both kinds of sweep must select the assembly.
    doc = json.loads(ARM.read_text())
    data = doc["items"][-1]["data"]
    data["mates"][1].update(type="prismatic", name="Slide", limits=[0, 20])
    data["actuators"] = []
    data["instances"][2]["transform"] = {"translation": {"x": 0, "y": 30, "z": 15}}
    data["animations"] = [{"id": "clip1", "name": "Idle", "durationMs": 1000, "tracks": []}]
    for z in (25, 35):
        data["instances"].append({"id": f"stop-{z}", "partId": "part-arm", "name": f"Stop-{z}",
                                  "transform": {"translation": {"x": 0, "y": 30, "z": z}}})

    def sweep():
        path.write_text(json.dumps(doc))
        before = path.read_bytes()
        report = run("--project", path, "query", "--mrc", "--sweep", "--samples", "5", "--animation", "Idle")
        assert path.read_bytes() == before
        return report["mrc"]

    # Both collision reports must survive recycling the intervening poses.
    result = sweep()
    assert result["sweepSamples"] == 10 and result["collisionCount"] == 2, result
    assert [(float(c["pose"].split("@")[1]), c["instanceA"], c["instanceB"]) for c in result["collisions"]] == [
        (10, "Forearm", "Stop-25"), (20, "Forearm", "Stop-35")]
    assert [issue["code"] for issue in result["issues"]] == ["mesh_collision", "mesh_collision"]

    # Ground both ends. Only the original slider pose can now be solved.
    for part, position in (("base-1", {"x": 0, "y": 0, "z": 0}), ("arm-2", {"x": 0, "y": 30, "z": 15})):
        world, anchor = f"world-{part}", f"anchor-{part}"
        data["connectors"] += [{"id": world, "instanceId": None, "position": position},
                               {"id": anchor, "instanceId": part}]
        data["mates"].append({"id": f"ground-{part}", "type": "fasten",
                              "a": {"instanceId": None, "connectorId": world},
                              "b": {"instanceId": part, "connectorId": anchor}})
    blocked = sweep()
    assert blocked["sweepSamples"] == 6 and blocked["status"] == "failed", blocked
    assert sum(issue["code"] == "sweep_failed" for issue in blocked["issues"]) == 4, blocked


def main():
    test_schema()
    passed = check(ARM)
    motion = passed["results"][1]
    assert motion["returnedHome"] and motion["samplesPassed"] == 44, motion
    assert check(ARM, rules({"type": "mechanical", "id": "mrc"}))["results"][0]["checkedPairs"] == 3
    with tempfile.TemporaryDirectory() as tmp:
        folder = Path(tmp)
        test_bom(folder / "bom.json")
        test_sweep(folder / "slider.json")
        binary = folder / "binary.pcad"
        subprocess.run([CAD, "--pack", ARM, binary], check=True, capture_output=True)
        assert check(binary) == passed
        assert run("--project", binary, "check-requirements", SPEC) == passed
        no_assembly = check(binary, {**PRODUCT, "assembly": "Later"}, 1)
        assert no_assembly["failedCount"] == 2 and all(r["code"] == "unavailable" for r in no_assembly["results"])
        assert not run("--project", folder / "missing.pcad", "check-requirements", SPEC, expected=2)["ok"]

        path = folder / "candidate.json"
        doc = json.loads(ARM.read_text())
        data = doc["items"][-1]["data"]
        # Also exercise a fully grounded assembly, which can reuse solved links.
        data["connectors"] += [{"id": "world", "instanceId": None}, {"id": "bottom", "instanceId": "base-1"}]
        data["mates"].append({"id": "ground", "type": "fasten",
                              "a": {"instanceId": None, "connectorId": "world"},
                              "b": {"instanceId": "base-1", "connectorId": "bottom"}})
        original = deepcopy(doc)

        def evaluate(rule=ROTATION, code=None):
            path.write_text(json.dumps(doc))
            out = check(path, rules(rule), int(code is not None))["results"][0]
            assert out.get("code") == code, (rule, code, out)
            return out

        assert evaluate() == motion
        aliased = {"type": "present", "id": "both", "instances": ["Forearm", "arm-2"]}
        assert "Repeated" in evaluate(aliased, "missing_instance")["message"]
        assert "Repeated" in evaluate({**ROTATION, "movesWith": ["arm-2"]}, "member_missing")["message"]
        duplicate = deepcopy(doc["items"][-1])
        duplicate["id"] = duplicate["data"]["id"] = "second-assembly"
        doc["items"].append(duplicate)
        assert "Ambiguous" in evaluate(code="unavailable")["message"]
        doc["items"].pop()
        doc["mechanical"] = {"rules": {"checkSupport": False}}
        evaluate({"type": "mechanical", "id": "mrc"}, "disabled_check")
        del doc["mechanical"]
        evaluate({**ROTATION, "target": "arm-2", "pivotMm": [0, 15, 15]})
        home = {"translationMm": [-7.5, 27.990381, 15], "rotationDeg": [0, 0, 30]}
        evaluate({**ROTATION, "homePose": home})
        wrong_home = {**home, "rotationDeg": [0, 0, 35]}
        result = evaluate({**ROTATION, "homePose": wrong_home}, "wrong_home_pose")
        assert abs(result["actualPose"]["rotationDeg"][2] - 30) < 0.001, result
        assert abs(result["expectedPose"]["rotationDeg"][2] - 35) < 0.001, result
        mismatch = evaluate({**ROTATION, "axis": "X"}, "wrong_motion")
        assert mismatch["expectedPose"] != mismatch["actualPose"]
        evaluate({**ROTATION, "pivotMm": [5, 15, 15]}, "wrong_motion")
        evaluate({**ROTATION, "stationary": ["arm-2"]}, "unexpected_motion")
        evaluate({**ROTATION, "movesWith": ["Upper arm"]}, "wrong_motion")
        evaluate({**ROTATION, "target": "Absent"}, "target_missing")
        evaluate({**ROTATION, "homeDeg": 0}, "wrong_home")
        evaluate({"type": "mechanical", "id": "mrc", "minConnections": 1}, "missing_connections")
        data["instances"][2]["collision"] = False
        evaluate({"type": "mechanical", "id": "mrc"}, "incomplete_coverage")
        del data["instances"][2]["collision"]
        data["instances"][0]["name"] = "Forearm"
        assert "Ambiguous" in evaluate(code="target_missing")["message"]
        data["instances"][0]["name"] = "Base"

        mate = data["mates"][1]
        for field in ("locked", "suppressed"):
            mate[field] = True
            evaluate(code="missing_motion")
            del mate[field]
        mate["type"] = "fasten"
        evaluate(code="missing_motion")
        mate["type"] = "revolute"
        mate["limits"] = [-89, 90]
        evaluate(code="travel_limit")
        mate["limits"] = [-90, 90]
        evaluate()
        del mate["limits"]
        servo = data["actuators"][0]
        servo["commandRange"]["minDeg"] = -89
        evaluate(code="command_limit")
        # A full revolution requires intermediate, distinct solved positions.
        roll = {**ROTATION, "continuous": True, "homeDeg": 0, "rangeDeg": [0, 360], "maxStepDeg": 90}
        servo.update(homeDeg=0, commandRange={"minDeg": -360, "maxDeg": 360})
        mate["limits"] = [0, 360]
        evaluate(roll, "hard_stop")
        del mate["limits"]
        assert evaluate(roll)["samplesPassed"] >= 8
        evaluate({**roll, "drive": "Forearm", "target": "Upper arm"}, "wrong_motion")
        data["mates"].remove(mate)
        data["actuators"].clear()
        evaluate(roll, "missing_motion")

        # An obstacle only intersects at intermediate positions. Its collision
        # display flag must not disable the independent acceptance test.
        doc = deepcopy(original)
        data = doc["items"][-1]["data"]
        data["instances"].append({"id": "stop", "partId": "part-arm", "name": "Stop", "collision": False,
                                  "transform": {"translation": {"x": 0, "y": 57, "z": 15}}})
        hit = evaluate(code="collision")
        assert "Stop" in (hit["instanceA"], hit["instanceB"]) and -90 < hit["failedAtDeg"] < 30, hit
        data["instances"][-1]["transform"]["translation"]["y"] = 100
        evaluate()
        data["instances"][-1]["transform"]["translation"].update(x=-12, y=42)
        evaluate(code="home_collision")
    print("Product schema, BOM allocation, missing requirements, grounded and free motion, collision, limits and round trips passed")


if __name__ == "__main__":
    main()
