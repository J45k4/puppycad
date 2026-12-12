import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_fit_off_center_spline_and_extrude() {
    let path=tc_path("Spline fixture.pcad");
    ui_copy(tc_fixture("splines.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_capture("spline-sketch.png",1,-1,0x77a382);
    ui_key("Home");
    ui_verify("Sketch fitted");
    ui_key("l");
    ui_click(480,358);
    ui_click(500,358);
    ui_save();
    let pt=j_get(tc_last(ui_nodes(path)),"p0");
    ft_lt(cg_abs(tc_num(j_get(pt,"x"))+7500000),10,"view center on fitted X");
    ui_length(j_get(pt,"y"),0,9);
    ui_key("Control_L+z");
    ui_save();
    ui_key("e");
    ui_verify("Extruded");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    geo_volume(ui_body(ui_suffix(path,".3mf")),97590235000,9999);
    ui_key("Control_L+z");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_draw_and_extrude_arch() {
    let path=tc_path("Arched plate.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ui_click(580,20);
    ui_click(240,55);
    ui_verify("Click the arc start");
    ui_click(400,358);
    ui_click(480,278);
    ui_click(560,358);
    ui_verify("Curve added");
    ui_key("Control_L+z");
    ui_key("Control_L+y");
    ui_key("l");
    ui_click(560,358);
    ui_click(400,358);
    ui_verify("Sketch edited");
    ui_save();
    let arc=j_get(tc_one(ui_nodes(path),"type","sketchArc"),"arc");
    tc_fields(arc,"{\"center\":{\"x\":0,\"y\":0},\"radius\":20}");
    ft_lt(cg_abs(ui_radians(j_get(arc,"sweep"))+3141592653590),100,"negative half turn");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_capture("reopened-arc.png",1,-1,0x77a382);
    ui_key("e");
    ui_verify("Extruded");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let body=ui_body(ui_suffix(path,".3mf"));
    geo_bounds(body,"[-20,20,0,20,0,10]",0);
    geo_volume(body,ui_sine_volume(128000,128),4999);
    ui_save();
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_control_and_fit_spline_point_counts() {
    let path=tc_path("Drawn splines.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ui_key("b");
    ui_click(550,358);ui_click(570,300);ui_click(590,415);
    ui_key("Return");
    ui_verify("Invalid spline point count");
    ui_click(610,358);
    ui_click(561,55);
    ui_verify("Curve added");
    ui_key("s");
    ui_click(650,320);
    ui_click(670,310);
    ui_key("Escape");
    ui_key("k");
    ui_click(400,380);ui_click(440,380);ui_click(440,340);ui_click(399,338);
    ui_key("BackSpace");
    ui_click(400,340);
    ui_key("Return");
    ui_verify("Curve added");
    ui_save();
    let nodes=tc_select(ui_nodes(path),"type","sketchSpline");
    ft_eq(cg_j_count(nodes),2,"two curves");
    let a=tc_get(nodes,"0/spline");let b=tc_get(nodes,"1/spline");
    tc_fields(a,"{\"mode\":\"control\",\"closed\":false}");tc_fields(b,"{\"mode\":\"fit\",\"closed\":true}");
    ft_eq(cg_j_count(j_get(a,"points")),4,"four control points");ft_eq(cg_j_count(j_get(b,"points")),4,"four fit points");
    ui_capture("authored-splines.png",1,-1,0x77a382);
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("e");
    ui_verify("Extruded");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    ft_gt(j_integer(ui_body(ui_suffix(path,".3mf")),"volume"),1000000000,"closed spline forms a solid");
    ui_key("Control_L+z");
    ui_key("Escape");
    ui_closed();
    return 0;
}
