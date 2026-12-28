"""Optional Linux adapter for the Creality Print Flatpak.

Read one placed binary STL on stdin. The only output is a small JSON report.
Run the slicer in a temporary directory with networking disabled and a
private configuration. Never open a printer or publish the toolpath.
"""
import json
import math
from pathlib import Path
import struct
import subprocess
import sys
import tempfile


APP = "io.github.crealityofficial.CrealityPrint"
FLATPAK = "/usr/bin/flatpak"


class CheckError(Exception):
    pass


def read_object(path):
    if path.stat().st_size > 2_000_000:
        raise CheckError("Creality Print profile or report is too large")
    obj = json.loads(path.read_text(encoding="utf-8-sig"))
    if not isinstance(obj, dict):
        raise CheckError("Expected a Creality Print settings object")
    return obj


def preset(folder, kind, name, chain=()):
    if not isinstance(name, str) or not name or Path(name).name != name or name in (".", ".."):
        raise CheckError(f"Invalid {kind} preset name")
    if len(chain) >= 12 or name in chain:
        raise CheckError(f"Cyclic or deeply nested {kind} preset")
    filename = name + ".json"
    matches = [p / kind / filename for p in (folder / "user").glob("*")
               if (p / kind / filename).is_file()]
    if len(matches) > 1:
        raise CheckError(f"Ambiguous user {kind} preset")
    path = matches[0] if matches else folder / "system" / "Creality" / kind / filename
    if not path.is_file() or not path.resolve().is_relative_to(folder.resolve()):
        raise CheckError(f"Missing Creality Print {kind} preset")
    data = read_object(path)
    parent = data.pop("inherits", "")
    if parent:
        data = {**preset(folder, kind, parent, (*chain, name)), **data}
    # The CLI consumes flattened profiles. Keep device/account settings and
    # scripts that could invoke other processes out of this offline check.
    for key in list(data):
        if key.startswith(("printhost", "print_host", "post_process", "host_type", "user_id")):
            del data[key]
    data.update(name=name, type=kind, instantiation="true", **{"from": "system"})
    return data


def single(value):
    if isinstance(value, list):
        if len(value) != 1:
            raise CheckError("Expected one extruder")
        return value[0]
    return value


def profiles(root, settings):
    configs = list(root.glob("*/Creality.conf"))
    if not configs:
        raise CheckError("Open Creality Print and select a K1 Max with a 0.4 mm nozzle first")
    config = max(configs, key=lambda p: p.stat().st_mtime_ns)
    if not config.resolve().is_relative_to(root.resolve()):
        raise CheckError("Invalid Creality Print configuration path")
    active = read_object(config)["presets"]
    if not isinstance(active["filaments"], list) or len(active["filaments"]) != 1:
        raise CheckError("Select one filament in Creality Print")
    machine = preset(config.parent, "machine", active["machine"])
    if (machine.get("printer_model") != "Creality K1 Max"
            or float(single(machine["nozzle_diameter"])) != 0.4):
        raise CheckError("Select the K1 Max 0.4 mm preset in Creality Print")
    area = machine["printable_area"]
    if isinstance(area, str):
        area = area.split(",")
    if (area != ["0x0", "300x0", "300x300", "0x300"]
            or float(machine["printable_height"]) != 300
            or single(machine.get("bed_exclude_area", "0x0")) != "0x0"):
        raise CheckError("Active Creality bed differs from the K1 Max preset")
    height = settings["layer"] / 1000
    minimum = float(single(machine["min_layer_height"]))
    maximum = float(single(machine["max_layer_height"]))
    if not minimum <= height <= maximum:
        raise CheckError("Layer height outside the active printer limits")
    process = preset(config.parent, "process", active["process"])
    filament = preset(config.parent, "filament", settings.get("filament") or active["filaments"][0])
    for profile in (process, filament):
        compatible = profile.get("compatible_printers")
        if compatible and machine["name"] not in compatible:
            raise CheckError("Process or material is incompatible with the active printer")
    # Apply only the preview controls. Leave speeds, brim,
    # material parameters, etc. to the real process and filament presets.
    process.update(layer_height=str(height), initial_layer_print_height=str(height),
                   wall_loops=str(settings["walls"]), sparse_infill_density=f'{settings["infill"]}%',
                   enable_support=str(settings["supports"]))
    if settings["supports"]:
        process["support_type"] = "normal(auto)"
        process["support_on_build_plate_only"] = str(settings.get("bedOnly", 0))
    if settings.get("gyroid"):
        process["sparse_infill_pattern"] = "gyroid"
    return machine, process, filament


def stats(gcode, machine, process, filament):
    fields = {}
    support = False
    expected = {
        "printer_settings_id": machine["name"],
        "print_settings_id": process["name"],
        "filament_settings_id": filament["name"],
        "wall_loops": process["wall_loops"],
        "sparse_infill_density": process["sparse_infill_density"],
        "enable_support": process["enable_support"],
    }
    if process["enable_support"] == "1":
        expected["support_type"] = process["support_type"]
        expected["support_on_build_plate_only"] = process["support_on_build_plate_only"]
    if process.get("sparse_infill_pattern"):
        expected["sparse_infill_pattern"] = process["sparse_infill_pattern"]
    with gcode.open(encoding="utf-8", errors="replace") as stream:
        for line in stream:
            if line.startswith(";TYPE:Support"):
                support = True
            if line.startswith("; ") and " = " in line:
                key, value = line[2:].rstrip("\r\n").split(" = ", 1)
                # Filament IDs are a list, even for one extruder. Creality
                # quotes names containing spaces in this field.
                if key == "filament_settings_id" and value.startswith('"'):
                    value = json.loads(value)
                fields[key] = value
    if (any(fields.get(key) != value for key, value in expected.items())
            or float(fields["nozzle_diameter"]) != 0.4
            or float(fields["layer_height"]) != float(process["layer_height"])
            or float(fields["initial_layer_print_height"]) != float(process["initial_layer_print_height"])):
        raise CheckError("Creality Print used different settings. Check the active presets")
    layers = int(fields["total layers count"])
    grams = float(fields["filament used [g]"])
    length = float(fields["filament used [mm]"])
    if layers < 1 or not all(math.isfinite(x) and x > 0 for x in (grams, length)):
        raise CheckError("Creality Print found no printable material")
    mode = "off"
    if process["enable_support"] == "1":
        mode = "bed-only" if process["support_on_build_plate_only"] == "1" else "everywhere"
    return dict(machine=machine["name"], process=process["name"], filament=filament["name"],
                material=fields["filament_type"], layers=layers, filamentGrams=grams, filamentMm=length,
                estimatedTime=fields["estimated printing time (normal mode)"],
                infillPattern=fields["sparse_infill_pattern"],
                supports=mode != "off", supportMode=mode, supportPaths=support)


def check(settings, stl):
    if settings.get("printer") != "k1-max":
        raise CheckError("Select the K1 Max printer")
    if not Path(FLATPAK).is_file():
        raise CheckError("Creality Print Flatpak is unavailable")
    if len(stl) < 134 or len(stl) != 84 + 50 * struct.unpack_from("<I", stl, 80)[0]:
        raise CheckError("Invalid binary STL")
    root = Path.home() / ".var/app" / APP / "config/Creality/Creality Print"
    machine, process, filament = profiles(root, settings)
    # Flatpak's own /tmp is private. Share only this disposable directory.
    cache = Path.home() / ".cache"
    cache.mkdir(exist_ok=True)
    with tempfile.TemporaryDirectory(prefix="puppycad-check-", dir=cache) as tmp:
        if ";" in tmp or ":" in tmp:
            raise CheckError("Creality Print cannot use this cache path")
        work = Path(tmp)
        for data in (machine, process, filament):
            (work / (data["type"] + ".json")).write_text(json.dumps(data), encoding="utf-8")
        (work / "part.stl").write_bytes(stl)
        args = [FLATPAK, "run", "--unshare=network", "--nofilesystem=host:reset",
                "--filesystem=" + tmp, "--env=DISPLAY=", "--env=WAYLAND_DISPLAY=",
                "--env=XDG_CONFIG_HOME=/tmp/config", "--env=XDG_DATA_HOME=/tmp/data",
                "--env=XDG_CACHE_HOME=/tmp/cache", APP, "--datadir", "/tmp/puppycad",
                "--load-settings", f"{work}/machine.json;{work}/process.json",
                "--load-filaments", f"{work}/filament.json", "--arrange", "1",
                "--orient", "0", "--ensure-on-bed", "--outputdir", tmp,
                "--slice", "0", f"{work}/part.stl"]
        result = subprocess.run(args, cwd=work, stdin=subprocess.DEVNULL,
                                stdout=subprocess.DEVNULL, stderr=subprocess.DEVNULL, timeout=120)
        if not (work / "result.json").is_file():
            raise CheckError("No Creality Print report. Check the Flatpak installation")
        report = read_object(work / "result.json")
        if result.returncode or report.get("return_code") != 0:
            raise CheckError(report.get("error_string") or "Creality Print rejected the part")
        plates = report.get("sliced_plates", [])
        if len(plates) != 1 or not (work / "plate_1.gcode").is_file():
            raise CheckError("Creality Print did not slice a single plate")
        warning = plates[0].get("warning_message", "")
        if not isinstance(warning, str):
            raise CheckError("Unexpected Creality Print warning format")
        return dict(ok=True, warning=warning[:1024],
                    **stats(work / "plate_1.gcode", machine, process, filament))


if __name__ == "__main__":
    try:
        output = check(json.loads(sys.argv[1]), sys.stdin.buffer.read(20_000_001))
    except CheckError as error:
        output = dict(ok=False, error=str(error)[:512])
    except subprocess.TimeoutExpired:
        output = dict(ok=False, error="Creality Print timed out after 120 seconds")
    except (OSError, KeyError, TypeError, ValueError, IndexError, AttributeError):
        output = dict(ok=False, error="Cannot read Creality Print presets or slice report")
    print(json.dumps(output))
