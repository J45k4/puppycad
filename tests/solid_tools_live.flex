// Check the native MCP transport and undo stack against a private editor.
import "support/live.flex";
import "support/geometry.flex";

fn before_all() {
    ui_setup("990x720x24");
    return live_open(tc_copy_file(tc_fixture("extruded-rectangle.pcad"),tc_path("slot.pcad")));
}
fn after_all() {return live_cleanup();}

fn test_live_clearance_export_and_undo() {
    let result=live_apply("{\"save\":true,\"ops\":[{\"op\":\"solid_tool\",\"kind\":\"clearance\",\"margin\":0.25,\"targetId\":\"Block\"},{\"op\":\"solid_tool\",\"kind\":\"simplify\",\"tolerance\":0.001}]}");
    tc_fields(result,"{\"ok\":true,\"applied\":2}");
    let out=tc_path("wide.stl");live_ok(live_export(out,"export"));
    geo_bounds(geo_stl(out),"[-80.25,80.25,-50.25,50.25,-0.25,60.25]",20);

    // Reject the entire second batch, including the valid first edit.
    let before=j_encode(live_doc());
    let bad=tc_json("{\"ops\":[{\"op\":\"solid_tool\",\"kind\":\"hull\"},{\"op\":\"solid_tool\",\"kind\":\"refine\",\"maxEdge\":0}]}");
    let error=rpc_tool(live_client,"cad_apply",bad);
    ft_ok(j_value(j_get(error,"isError")),"bad live modifier is an MCP error");
    ft_str_eq(j_encode(live_doc()),before,"invalid batch leaves the live drawing unchanged");

    // One undo must remove both successful operations.
    live_ok(live_undo());live_ok(live_save());
    let original=tc_path("plain.stl");live_ok(live_export(original,"export"));
    geo_bounds(geo_stl(original),"[-80,80,-50,50,0,60]",20);
    return 0;
}
