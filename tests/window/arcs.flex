import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

// Arc angles are saved in radians. Compare in picoradians within 2e-8 rad.
fn check_arc(path,elliptic,start,sweep) {
    let n=pc_find(ui_nodes(path),"native-entity-1");
    ft_str_eq(j_string(n,"sketchId"),"native-sketch-1","original owner");
    let arc=j_get(n,"arc");
    if elliptic {
        ft_str_eq(j_string(n,"type"),"sketchPrimitive","ellipse primitive");
        arc=j_get(n,"primitive");
        tc_fields(arc,"{\"type\":\"ellipticArc\",\"width\":40,\"height\":20,\"rotation\":0,\"segments\":128}");
    }else {
        ft_str_eq(j_string(n,"type"),"sketchArc","circular arc");
        tc_fields(arc,"{\"id\":\"native-entity-1\",\"radius\":20}");
    }
    tc_expect(j_get(arc,"center"),ui_point(0,0),"arc center");
    ft_le(cg_abs(pc_serial_number(j_get(arc,"startAngle"),12,1000000000000,8)-start),20000,"arc start");
    ft_le(cg_abs(pc_serial_number(j_get(arc,"sweep"),12,1000000000000,8)-sweep),20000,"arc sweep");
    return arc;
}

fn test_extend_and_trim_circular_arc() {
    let arc_path=tc_path("Circular arc editing.pcad");
    ui_copy(ui_fixture("arc.pcad"),arc_path);
    ui_open(arc_path,"Click two rectangle corners",0);
    ui_key("Shift_L+q");
    ui_click(501,281);
    ui_verify("Arc extended");
    ui_save();
    check_arc(arc_path,0,0,2094395102393);
    ui_capture("sketch-extend-arc.png",1,-1,0x77a382);
    ui_key("Escape");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(arc_path,"Click two rectangle corners",0);
    ui_key("q");
    ui_click(466,279);
    ui_verify("Arc trimmed");
    ui_save();
    check_arc(arc_path,0,0,1047197551197);
    ui_lines(arc_path,"{\"native-entity-2\":[[-10,14],[-10,20]],\"native-entity-3\":[[10,14],[10,20]]}");
    ui_key("Escape");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_extrude_trimmed_circle() {
    let circle_profile=tc_path("Trimmed circle profile.pcad");
    ui_copy(ui_fixture("trim-circle.pcad"),circle_profile);
    ui_open(circle_profile,"Click two rectangle corners",0);
    ui_key("q");
    ui_click(480,278);
    ui_verify("Circle trimmed");
    ui_capture("sketch-trim-circle-target.png",1,-1,0x77a382);
    ui_key("Escape");
    ui_verify("Curve edit cancelled");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    let arc=check_arc(circle_profile,0,3141592653590,3141592653590);
    ft_eq(j_integer(arc,"segments"),128,"full circle segments");
    ui_key("Escape");
    ui_closed();
    ui_open(circle_profile,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let exported=ui_suffix(circle_profile,".stl");let body=geo_stl(exported);
    // 64 * 2000 * sin(π / 64) mm³.
    geo_bounds(body,"[-20,20,-20,0,0,10]",0);geo_volume(body,6280662314,20000);
    let reference=ui_cli_stl(circle_profile);
    geo_bounds(reference,"[-20,20,-20,0,0,10]",10000);
    geo_volume(reference,6280662314,20000);
    ui_copy(circle_profile,ui_output("circle-trim-authoring.pcad"));
    ui_copy(exported,ui_output("circle-trim-authoring.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_extend_and_trim_elliptic_arc() {
    let ellipse_path=tc_path("Elliptic curve editing.pcad");
    ui_copy(ui_fixture("elliptic-arc.pcad"),ellipse_path);
    ui_open(ellipse_path,"Click two rectangle corners",0);
    ui_key("Shift_L+q");
    ui_click(501,319);
    ui_verify("Elliptic arc extended");
    ui_save();
    check_arc(ellipse_path,1,0,2094395102393);
    ui_capture("sketch-extend-elliptic-arc.png",1,-1,0x77a382);
    ui_key("Escape");
    ui_verify("Curve edit cancelled");
    ui_key("Escape");
    ui_closed();
    ui_open(ellipse_path,"Click two rectangle corners",0);
    ui_key("q");
    ui_click(480,318);
    ui_verify("Elliptic arc trimmed");
    ui_save();
    check_arc(ellipse_path,1,0,1047197551197);
    ui_lines(ellipse_path,"{\"native-entity-2\":[[-10,7],[-10,10]],\"native-entity-3\":[[10,7],[10,10]]}");
    ui_key("Escape");
    ui_verify("Curve edit cancelled");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_extrude_trimmed_ellipse() {
    let ellipse_profile=tc_path("Trimmed ellipse profile.pcad");
    ui_copy(ui_fixture("trim-ellipse.pcad"),ellipse_profile);
    ui_open(ellipse_profile,"Click two rectangle corners",0);
    ui_key("q");
    ui_click(480,318);
    ui_verify("Ellipse trimmed");
    ui_capture("sketch-trim-ellipse-target.png",1,-1,0x77a382);
    ui_key("Escape");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    check_arc(ellipse_profile,1,3141592653590,3141592653590);
    ui_key("Escape");
    ui_closed();
    ui_open(ellipse_profile,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let exported=ui_suffix(ellipse_profile,".stl");let body=geo_stl(exported);
    geo_bounds(body,"[-20,20,-10,0,0,10]",0);geo_volume(body,3140331157,20000);
    let reference=ui_cli_stl(ellipse_profile);
    geo_bounds(reference,"[-20,20,-10,0,0,10]",10000);geo_volume(reference,j_integer(body,"volume"),50000);
    ui_copy(ellipse_profile,ui_output("ellipse-trim-authoring.pcad"));
    ui_copy(exported,ui_output("ellipse-trim-authoring.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
