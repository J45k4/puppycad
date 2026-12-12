import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn arm_package(path,reference) {
    let gui=ui_suffix(path,".3mf");geo_compare_packages(gui,reference);
    let pkg=geo_package(gui);ft_str_eq(j_string(pkg,"title"),"Arm assembly","assembly title");
    let parts=j_get(pkg,"bodies");ft_eq(cg_j_count(parts),3,"three bodies");
    tc_fields(tc_at(parts,0),"{\"name\":\"Base\"}");
    tc_fields(tc_at(parts,1),"{\"name\":\"Upper arm\"}");
    tc_fields(tc_at(parts,2),"{\"name\":\"Forearm\"}");return 0;
}

fn test_edit_and_reopen_assembly_actuator() {
    let path=tc_path("Robot arm.pcad");
    ui_copy(tc_arm,path);
    ui_open(path,"selects a dimension",0);
    ui_key("F6");
    ui_verify("Arm bar  depth 5 mm");
    ui_key("F6");
    ui_verify("Arm assembly  |  Assembly");
    ui_key("KP_Add");ui_verify("Elbow  31 deg");ui_key("Control_L+z");ui_verify("Elbow  30 deg");
    ui_key("Control_L+y");ui_verify("Elbow  31 deg");ui_save();
    ui_key("Escape");
    ui_closed();
    let saved=tc_document(path);let original=tc_load(tc_arm);
    tc_expect(j_get(saved,"selectedPath"),tc_json("[2]"),"assembly still selected");
    tc_expect(tc_row(saved,"items",0),tc_row(original,"items",0),"base unchanged");
    tc_expect(tc_row(saved,"items",1),tc_row(original,"items",1),"arm unchanged");
    let data=tc_data(saved);let pose=tc_get(data,"instances/2/transform");
    ui_length(tc_get(data,"actuators/0/homeDeg"),31,0);
    ui_length(tc_get(pose,"rotation/z"),31,999);
    ft_lt(cg_abs(tc_num(tc_get(pose,"translation/x"))+15*cg_sin(31000)),100,"arm translation from 31 degree angle");
    ui_open(path,"Assembly opened",0);
    ui_verify("Elbow  31 deg");
    ui_capture("reopened-assembly.png",0,-1,0x77a382);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref_file=tc_path("ref-assembly.3mf");
    geo_export(path,ref_file);
    arm_package(path,ref_file);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_camera_pan_orbit_roll_and_hinge_drag() {
    let path=tc_path("Drag arm.pcad");
    let original=j_encode(ui_arm());tc_write(path,original);
    ui_open(path,"Assembly opened",0);
    ui_pointer(200,160);ui_sync(120);
    ui_capture("initial-arm.png",0,-1,0x77a382);
    let before=ui_frame(0);
    ui_drag(2,200,160,265,193);
    let panned=ui_await_view(before,0,960,0);
    ft_ok(!tc_region_equal(panned,before,200,176,740,576),"pan moved the geometry");
    ft_ok(tc_region_equal(panned,before,856,80,952,169),"pan kept view cube fixed");
    image_free(panned);
    ui_key("Home");
    ui_verify("View fitted");
    image_free(ui_await_view(before,1,960,0));
    ui_drag(3,511,255,608,286);
    ui_click(511,255);
    ui_verify("Selected Forearm");
    ui_click(150,110);
    ui_drag(3,200,160,260,195);
    let rotated=ui_await_view(before,0,960,0);
    ui_drag(3,934,320,924,415);
    let rolled=ui_frame(0);
    ft_ok(!tc_region_equal(rolled,rotated,856,80,952,169),"roll rotates view cube");
    ft_ok(!tc_region_equal(rolled,rotated,200,176,740,576),"roll rotates arm");
    image_free(rotated);image_free(rolled);
    ui_key("Escape");
    ui_closed();
    tc_unchanged(path,original,m_len(original));
    ui_open(path,"Assembly opened",0);
    ui_click(511,255);
    ui_verify("Selected Forearm");
    ui_pointer(200,160);ui_sync(120);
    let selected=ui_await_view(before,0,960,"selected-arm.png");image_free(before);
    // Project the same forearm point at 30 and 50 degrees.
    ui_drag_begin(1,511,255);ui_pointer(483,254);ui_sync(130);ui_verify("Dragging hinge");
    let preview=ui_await_view(selected,0,960,0);
    ft_ok(tc_region_equal(preview,selected,365,338,540,417),"lower part of the base stayed fixed");
    image_free(preview);ui_key("Escape");ui_drag_end(1);
    ui_verify("Drag cancelled");
    ui_pointer(200,160);ui_sync(120);
    image_free(ui_await_view(selected,1,960,0));image_free(selected);
    ui_save();
    tc_unchanged(path,original,m_len(original));
    ui_drag(1,511,255,483,254);
    ui_verify("Hinge moved");
    ui_capture("dragged-hinge.png",0,-1,0x77a382);
    ui_key("Control_L+z");
    ui_verify("Elbow  30 deg");
    ui_key("Control_L+y");
    ui_verify("|  Elbow");
    ui_save();
    let assembly=ui_assembly(path);let elbow=tc_row(assembly,"actuators",0);
    tc_fields(elbow,"{\"commandRange\":{\"minDeg\":-90,\"maxDeg\":90}}");
    let angle=tc_num(j_get(elbow,"homeDeg"));ft_gt(angle,48000000,"hinge angle lower bound");ft_lt(angle,52000000,"hinge angle upper bound");
    ft_lt(cg_abs(tc_num(tc_get(assembly,"instances/2/transform/rotation/z"))-angle),1000,"forearm follows actuator");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Assembly opened",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("dragged-arm-ref.3mf");
    geo_export(path,reference);
    arm_package(path,reference);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_solve_free_hinge_without_actuator() {
    let path=tc_path("Free hinge.pcad");
    let fixture=ui_fixture("free-hinge.pcad");let original=tc_load(fixture);ui_copy(fixture,path);
    ui_open(path,"Assembly opened",0);
    ui_key("v");
    ui_verify("Solved placements");
    ui_key("Control_L+z");
    ui_save();
    tc_expect(j_get(tc_document(path),"items"),j_get(original,"items"),"undo free hinge solve");
    ui_key("Control_L+y");
    ui_verify("|  Assembly");
    ui_save();
    let item=ui_assembly(path);
    tc_expect(j_get(item,"actuators"),j_array(),"no actuator added");
    tc_expect(j_get(item,"mates"),j_get(tc_data(original),"mates"),"mates unchanged");
    let pose=tc_get(item,"instances/1/transform");let r=j_get(pose,"rotation");let t=j_get(pose,"translation");
    ui_length(j_get(r,"x"),0,999);ui_length(j_get(r,"y"),0,999);
    // Connector B lies 10 mm down local Y and must meet (0,10,5) on A.
    let yaw=f64_mul(f64_from_i64(tc_num(j_get(r,"z"))),f64_div(f64_from_i64(31415926536),f64_from_i64(1800000000000000000)));
    ft_lt(cg_abs(tc_num(j_get(t,"x"))+f64_to_i64_round(f64_mul(f64_from_i64(10000000),f64_sin(yaw)))),100,"coincident X");
    ft_lt(cg_abs(tc_num(j_get(t,"y"))-10000000-f64_to_i64_round(f64_mul(f64_from_i64(10000000),f64_cos(yaw)))),100,"coincident Y");
    ui_length(j_get(t,"z"),5,99);
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Assembly opened",0);
    ui_capture("reopened-free-hinge.png",0,-1,0x77a382);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let parts=j_get(geo_package(ui_suffix(path,".3mf")),"bodies");
    ft_eq(cg_j_count(parts),2,"two parts");
    tc_fields(tc_at(parts,0),"{\"name\":\"Upper arm\"}");tc_fields(tc_at(parts,1),"{\"name\":\"Forearm\"}");
    ui_key("Escape");
    ui_closed();
    return 0;
}
