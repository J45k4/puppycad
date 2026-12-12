import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn saved_midpoint(path,length) {
    let nodes=ui_save_nodes(path);let guide=pc_find(nodes,"layout-guide");
    ui_anchor_relation(nodes,"native-midpoint-center-mark-layout-guide","midpoint","center-mark","layout-guide");
    ui_length(j_get(pc_find(ui_relations(nodes),"guide-span"),"value"),length,0);
    tc_expect(j_get(guide,"p0"),ui_point(0,0),"guide start");
    tc_expect(j_get(guide,"p1"),ui_point(length,0),"guide end");
    tc_expect(ui_center(nodes,"center-mark"),ui_point(length/2,0),"midpoint");
    return 0;
}

fn test_midpoint_follows_construction_line() {
    let path=tc_path("Midpoint guide.pcad");
    ui_copy(ui_fixture("midpoint.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("layout-guide   20 mm   DOF 7");
    ui_click(890,20);
    ui_verify("Choose a relation");
    ui_click(46,54);
    ui_verify("Pick the source line or arc for Midpoint");
    ui_click(190,358);
    ui_verify("Pick the follower anchor for Midpoint");
    ui_click(138,244);
    ui_verify("Midpoint updated");
    saved_midpoint(path,20);
    ui_key("F2");
    ui_verify("Set value");
    ui_key("Control_L+a");
    ui_type("30 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("layout-guide   20 mm   DOF 5");
    ui_key("Control_L+y");
    ui_verify("layout-guide   30 mm   DOF 5");
    saved_midpoint(path,30);
    ui_key("Home");
    ui_shot("midpoint-guide.png");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("layout-guide   30 mm   DOF 5");
    ui_key("Escape");
    ui_key("e");
    ui_verify("Extruded");
    saved_midpoint(path,30);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("midpoint-guide-reference.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    let body=ui_body(ui_suffix(path,".3mf"));geo_bounds(body,"[30,40,-5,5,0,10]",0);geo_volume(body,1000000000,10);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_point_on_shortened_guide() {
    let path=tc_path("Point on guide.pcad");
    ui_copy(ui_fixture("midpoint.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("layout-guide   20 mm   DOF 7");
    ui_click(890,20);
    ui_verify("Choose a relation");
    ui_click(185,54);
    ui_verify("Pick the source curve for Point on curve");
    ui_click(190,358);
    ui_verify("Pick the follower anchor for Point on curve");
    ui_click(138,244);
    ui_verify("Point on curve updated");
    ui_key("F2");
    ui_verify("Set value");
    ui_type("4 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_save();
    let nodes=ui_nodes(path);
    ui_anchor_relation(nodes,"native-point-on-curve-center-mark-layout-guide","pointOnCurve","center-mark","layout-guide");
    ui_near(ui_center(nodes,"center-mark"),4000000,0,2);
    ui_near(j_get(pc_find(nodes,"layout-guide"),"p1"),4000000,0,2);
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_saved_point_on_circle() {
    let path=tc_path("Point on circle.pcad");
    ui_copy(ui_cad("point-on-circle"),path);
    ui_copy(path,ui_output("point-on-circle-input.pcad"));
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("rim   Diameter 40 mm   DOF 1");
    ui_key("F2");
    ui_verify("Set value");
    ui_type("50 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("rim   Diameter 40 mm   DOF 1");
    ui_key("Control_L+y");
    ui_verify("rim   Diameter 50 mm   DOF 1");
    ui_key("Home");
    ui_shot("point-on-circle.png");
    ui_key("Escape");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    let nodes=ui_nodes(path);
    ui_anchor_relation(nodes,"ring-contact-from-web","pointOnCurve","probe","rim");
    tc_expect(ui_center(nodes,"probe"),ui_point(25,0),"point follows rim");
    ui_copy(path,ui_output("point-on-circle-edited.pcad"));
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_check_stl(ui_suffix(path,".stl"),"[-25,25,-25,25,0,10]",ui_sine_volume(200000,64),8000);
    ui_copy(ui_suffix(path,".stl"),ui_output("point-on-circle-edited.stl"));
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("Point on circle reference.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_saved_point_on_arc() {
    let path=tc_path("Point on arc.pcad");
    ui_copy(ui_cad("point-on-arc"),path);
    ui_copy(path,ui_output("point-on-arc-input.pcad"));
    ui_open(path,"Click two rectangle corners",0);
    ui_key("F8");
    ui_verify("sweep-guide   Radius 20 mm");
    ui_key("F2");
    ui_verify("Set value");
    ui_type("25 mm");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Tab");
    ui_verify("sweep-guide   Sweep -90 deg");
    ui_key("F2");
    ui_verify("Set value");
    ui_type("-30 deg");
    ui_key("Return");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("sweep-guide   Sweep -90 deg");
    ui_key("Control_L+y");
    ui_verify("sweep-guide   Sweep -30 deg");
    ui_key("Home");
    ui_shot("point-on-arc.png");
    ui_key("Escape");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    let nodes=ui_nodes(path);
    ui_anchor_relation(nodes,"probe-on-sweep-from-web","pointOnCurve","probe","sweep-guide");
    tc_expect(ui_center(nodes,"probe"),tc_json("{\"x\":21.650635,\"y\":-12.5}"),"point on finite arc");
    ui_copy(path,ui_output("point-on-arc-edited.pcad"));
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,"[40,50,-5,5,0,10]",784137262,8000);
    ui_copy(stl,ui_output("point-on-arc-edited.stl"));
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("Point on arc reference.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    ui_key("Escape");
    ui_closed();
    return 0;
}
