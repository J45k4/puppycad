import "support/live.flex";
import "support/geometry.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_each() {return live_close();}
fn after_all() {return ui_cleanup();}

fn test_step_export_45_occurrences_and_import_first_body() {
    live_open(tc_path("grid.pcad"));
    let setup=tc_load(tc_fixture("live/cylinder-grid.json"));
    let i=0;
    while i<45 {
        let op=tc_json("{\"op\":\"insert_occurrence\",\"assembly\":\"BigAsm\",\"part\":\"CylPart\"}");
        cg_j_text(op,"name",m_cat("Cyl_",m_int(i)));
        let pos=j_array();j_add(pos,0,j_number(i%9*12));j_add(pos,0,j_number(i/9*12));j_add(pos,0,j_number(0));
        j_add(op,"translation",pos);j_add(j_get(setup,"ops"),0,op);i=i+1;
    }
    live_call("cad_apply",setup);
    let path=tc_path("grid.step");
    let args=tc_json("{\"mode\":\"export\",\"assembly\":\"BigAsm\"}");
    cg_j_text(args,"output",path);live_call("cad_export",args);
    ft_gt(tc_file_size(path),10000,"large assembly STEP");
    let apply=tc_json("{\"save\":true,\"ops\":[{\"op\":\"import_step\",\"name\":\"ReimportedCyl\",\"bodyIndex\":0}]}");
    cg_j_text(tc_row(apply,"ops",0),"path",path);live_call("cad_apply",apply);
    ft_ge(tc_num(tc_get(live_query("{}"),"bounds/maxMm/2")),9900000,"reimported cylinder height");
    return 0;
}

fn test_pipe_sweep_exports_and_assembly_interference() {
    live_open(tc_path("harness.pcad"));live_example("bent-cable");
    let bounds=j_get(live_query("{}"),"bounds");
    ft_le(tc_num(tc_get(bounds,"minMm/1")),-1490000,"cable lower extent");
    ft_gt(tc_num(tc_get(bounds,"maxMm/0")),21400000,"cable outer bend");
    ft_ge(tc_num(tc_get(bounds,"maxMm/2")),18000000,"cable height");
    let mesh=tc_path("cable.3mf");let step=tc_path("cable.step");
    live_export(mesh,"export");live_export(step,"export");
    ft_gt(tc_file_size(step),500,"cable STEP");
    ft_gt(j_integer(tc_row(geo_package(mesh),"bodies",0),"triangles"),20,"swept cable mesh");

    live_example("cable-block");
    ft_gt(j_integer(live_json("cad_measure","{\"mesh\":true}"),"overlapCount"),0,"block intersects cable");
    live_apply("{\"ops\":[{\"op\":\"move_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"BlockOcc\",\"translation\":[20,12,25]}],\"save\":true}");
    tc_fields(live_json("cad_measure","{\"mesh\":true}"),"{\"overlapCount\":0}");
    return 0;
}

fn test_standard_hardware_showcase_and_bom() {
    live_open(tc_path("hardware.pcad"));live_example("hardware-showcase");
    let items=tc_get(live_query("{\"include_bom\":true,\"assembly\":\"HardwareShowcase\"}"),"bom/items");
    let p=pc_first(tc_json("[\"91290A115\",\"ISO7379-8-M6-35\",\"90592A085\",\"970150365\",\"688-2RS\",\"2693\"]"));
    while p {ft_ok(tc_find(items,"part_number",j_value(p)),j_value(p));p=load64(p+24);}
    live_capture(live_output("cad-lib-showcase.png"),"{\"yaw\":35,\"pitch\":25,\"fit\":true}");
    return 0;
}

fn test_hollow_pipe_sweep_volume_and_errors() {
    live_open(tc_path("hollow_pipe.pcad"));
    let starter_id=j_string(tc_row(live_doc(),"items",0),"id");
    let del_op=tc_json("{\"op\":\"delete_item\"}");
    cg_j_text(del_op,"target",starter_id);
    let setup=tc_json("{\"ops\":[{\"op\":\"create_part\",\"name\":\"StraightTube\",\"material\":\"aluminum\"}],\"save\":true}");
    j_add(j_get(setup,"ops"),0,del_op);
    j_add(j_get(setup,"ops"),0,tc_json("{\"op\":\"open_item\",\"target\":\"StraightTube\"}"));
    j_add(j_get(setup,"ops"),0,tc_json("{\"op\":\"add_pipe_sweep\",\"part\":\"StraightTube\",\"name\":\"Tube50\",\"diameterMm\":50,\"wallMm\":2.5,\"segments\":24,\"points\":[[0,0,0],[100,0,0]]}"));
    live_ok(live_call("cad_apply",setup));
    let mp=j_get(live_query("{\"include_mass\":true}"),"massProperties");
    ft_eq(j_integer(mp,"warningCount"),0,"straight hollow tube warnings");
    let vol=tc_num(j_get(mp,"totalVolumeMm3"));
    // 24-gon annular area * 100 mm: 0.5*24*sin(pi/12)*(25^2 - 22.5^2)*100 ~= 36,881.75 mm3
    ft_gt(vol,36500000000,"straight hollow tube volume lower");
    ft_lt(vol,37400000000,"straight hollow tube volume upper");

    live_apply("{\"ops\":[{\"op\":\"create_part\",\"name\":\"BentTube\",\"material\":\"aluminum\"},{\"op\":\"open_item\",\"target\":\"BentTube\"},{\"op\":\"add_pipe_sweep\",\"part\":\"BentTube\",\"name\":\"Bend40\",\"diameterMm\":40,\"innerDiameterMm\":34,\"bendRadiusMm\":25,\"segments\":20,\"points\":[[0,0,0],[80,0,0],[80,80,0]]}],\"save\":true}");
    let bq=live_query("{\"include_mass\":true}");
    let bmp=j_get(bq,"massProperties");
    ft_eq(j_integer(bmp,"warningCount"),0,"bent hollow tube warnings");
    let bvol=tc_num(j_get(tc_one(j_get(bmp,"lines"),"name","BentTube"),"volumeMm3"));
    // Solid cylinder of dia 40 and length ~160 mm is ~201,000 mm3; hollow ID 34 is ~28% of solid (~51,274 mm3).
    ft_gt(bvol,40000000000,"bent hollow tube volume lower");
    ft_lt(bvol,60000000000,"bent hollow tube volume upper");

    let e1=rpc_tool(live_client,"cad_apply",tc_json("{\"ops\":[{\"op\":\"add_pipe_sweep\",\"part\":\"StraightTube\",\"diameterMm\":40,\"wallMm\":20,\"points\":[[0,0,0],[50,0,0]]}]}"));
    ft_ok(j_value(j_get(e1,"isError")),"wallMm >= radius fails");
    let e2=rpc_tool(live_client,"cad_apply",tc_json("{\"ops\":[{\"op\":\"add_pipe_sweep\",\"part\":\"StraightTube\",\"diameterMm\":40,\"innerDiameterMm\":40,\"points\":[[0,0,0],[50,0,0]]}]}"));
    ft_ok(j_value(j_get(e2,"isError")),"innerDiameterMm >= diameterMm fails");
    return 0;
}
