"""Remote requirements regression. Run after ./build.sh web and ./build.sh build."""
import json
import os
from pathlib import Path
import subprocess
import tempfile

from mcp import McpClient
from requirements import ARM, CAD, PRODUCT, SPEC, run
from web_flexdb import SERVER_BIN, WEB_DIR, free_port, http_req, wait_for_health


def main():
    with tempfile.TemporaryDirectory(prefix="puppycad-requirements-") as tmp:
        port = free_port()
        base = f"http://127.0.0.1:{port}"
        args = ["--server", base, "--project", "arm"]
        proc = subprocess.Popen([SERVER_BIN, "--host", "127.0.0.1", "--port", str(port),
                                 "--db", Path(tmp) / "scratch.flexdb", "--web", WEB_DIR],
                                stdout=subprocess.DEVNULL, stderr=subprocess.PIPE)
        try:
            wait_for_health(base)
            endpoint = f"{base}/api/projects/arm"
            status, _, _ = http_req(endpoint + "?name=Arm.pcad", "PUT", ARM.read_bytes(),
                                    {"Content-Type": "application/octet-stream"})
            assert status in (200, 201)
            result = run("--live", *args, "check-requirements", SPEC)
            assert result["passed"] and result["passedCount"] == 2, result
            usage = run("--live", *args, "query", "--bom-usage", "--assembly", "Arm assembly")
            assert not usage["bomUsage"]["unused"], usage
            assert http_req(endpoint)[2] == ARM.read_bytes(), "A remote check modified the project"
            agent = McpClient([str(CAD), "--mcp", *args, "--requirements", str(SPEC)], os.environ.copy())
            try:
                report, _ = agent.call("cad_check_requirements")
                assert report.pop("spec") == PRODUCT and report == result
                # The same requirements can be read before the first part exists.
                # Build a separate project, then repair the first candidate in place.
                agent.call("cad_catalog_open", {"project": "prototype", "create": True})
                args = ["--server", base, "--project", "prototype"]
                empty, _ = agent.call("cad_check_requirements")
                assert empty["spec"] == PRODUCT and empty["failedCount"] == 2, empty
                assert all(row["code"] == "unavailable" for row in empty["results"]), empty
                doc = json.loads(ARM.read_text())
                doc["selectedPath"] = [2]
                doc["items"][-1]["data"]["mates"][1]["limits"] = [-10, 90]
                edit, _ = agent.call("cad_set_doc", {"document": doc})
                assert edit["requirements"]["results"][1]["code"] == "travel_limit", edit
                assert run("--live", *args, "check-requirements", SPEC, expected=1)["failedCount"] == 1
                fixed, _ = agent.call("cad_apply", {
                    "ops": [{"op": "set_mate_limits", "mate": "Elbow", "min": -90, "max": 90}]
                })
                assert fixed["requirements"]["passed"], fixed
                assert run("--live", *args, "check-requirements", SPEC) == fixed["requirements"]
                sweep = run("--live", *args, "query", "--mrc", "--sweep", "--samples", "3")["mrc"]
                assert sweep["sweepSamples"] == 3 and not sweep["errorCount"], sweep["issues"]
                assert http_req(endpoint)[2] == ARM.read_bytes(), "The reference design changed"
            finally:
                agent.close()
        finally:
            proc.terminate()
            proc.wait(timeout=10)
    print("Remote read-only reports, pinned edits and saved FlexDB changes passed")


if __name__ == "__main__":
    main()
