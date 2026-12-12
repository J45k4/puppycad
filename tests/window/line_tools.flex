import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_toolbar_trim_extend_and_history() {
    let line_edit_path=tc_path("Trim and extend.pcad");
    ui_copy(ui_fixture("trim-extend.pcad"),line_edit_path);
    let original=ui_line_endpoints(line_edit_path);
    let trimmed=tc_update(tc_copy(original),"{\"native-entity-1\":[[-40,0],[-20,0]],\"native-entity-4\":[[20,0],[40,0]]}");
    ui_open(line_edit_path,"Click two rectangle corners",0);
    ui_clicks(580,20,1,4);
    ui_click(235,55);
    ui_verify("Click the curve segment to trim");
    ui_click(480,358);
    ui_verify("Line trimmed");
    ui_shot("sketch-trim-toolbar.png");
    ui_save();
    tc_expect(ui_line_endpoints(line_edit_path),trimmed,"split into two lines");
    ui_key("Control_L+z");ui_save();
    tc_expect(ui_line_endpoints(line_edit_path),original,"undo trim");
    ui_key("Control_L+y");ui_save();
    tc_expect(ui_line_endpoints(line_edit_path),trimmed,"redo trim");
    ui_click(330,55);
    ui_verify("Click near the end to extend");
    ui_click(391,358);
    ui_verify("Line extended");
    ui_save();
    tc_expect(ui_line_endpoints(line_edit_path),tc_update(trimmed,"{\"native-entity-1\":[[-40,0],[20,0]]}"),"extend to next line");
    ui_key("Escape");
    ui_verify("Curve edit cancelled");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_trim_extend_against_circle() {
    let curved_line_path=tc_path("Curved sketch boundaries.pcad");
    ui_copy(ui_fixture("line-circle.pcad"),curved_line_path);
    ui_open(curved_line_path,"Click two rectangle corners",0);
    ui_key("q");
    ui_verify("Click the curve segment to trim");
    ui_click(480,310);
    ui_verify("Line trimmed");
    ui_save();
    ui_lines(curved_line_path,"{\"native-entity-1\":[[-30,12],[-16,12]],\"native-entity-3\":[[16,12],[30,12]]}");
    ui_shot("sketch-trim-circle.png");
    ui_key("Escape");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(curved_line_path,"Click two rectangle corners",0);
    ui_key("Shift_L+q");
    ui_verify("Click near the end to extend");
    ui_click(400,310);
    ui_verify("Line extended");
    ui_save();
    ui_lines(curved_line_path,"{\"native-entity-1\":[[-30,12],[16,12]],\"native-entity-3\":[[16,12],[30,12]]}");
    ui_key("Escape");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_trim_extend_against_spline() {
    let spline_line_path=tc_path("Spline sketch boundary.pcad");
    ui_copy(ui_fixture("line-spline.pcad"),spline_line_path);
    let spline=pc_find(ui_nodes(spline_line_path),"native-entity-2");
    ui_open(spline_line_path,"Click two rectangle corners",0);
    ui_key("q");
    ui_verify("Click the curve segment to trim");
    ui_click(480,322);
    ui_verify("Line trimmed");
    ui_save();
    // x = 30t - 15 and y = 48t(1-t), so y = 9 cuts at x = ±7.5.
    ui_lines(spline_line_path,"{\"native-entity-1\":[[-25,9],[-7.5,9]],\"native-entity-3\":[[7.5,9],[25,9]]}");
    ui_capture("sketch-trim-spline.png",1,-1,0x77a382);
    ui_key("Escape");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(spline_line_path,"Click two rectangle corners",0);
    ui_key("Shift_L+q");
    ui_verify("Click near the end to extend");
    ui_click(440,322);
    ui_verify("Line extended");
    ui_save();
    ui_lines(spline_line_path,"{\"native-entity-1\":[[-25,9],[7.5,9]],\"native-entity-3\":[[7.5,9],[25,9]]}");
    tc_expect(pc_find(ui_nodes(spline_line_path),"native-entity-2"),spline,"source spline preserved");
    ui_key("Escape");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_contacts_close_spline_profile() {
    let spline_profile=tc_path("Spline boundary solid.pcad");
    let doc=tc_load(ui_fixture("line-spline.pcad"));
    let target=pc_find(tc_get(doc,"items/0/data/cad/nodes"),"native-entity-1");
    tc_set(target,"p0/y",j_number(0));tc_set(target,"p1/y",j_number(0));
    tc_write(spline_profile,j_encode(doc));
    ui_open(spline_profile,"Click two rectangle corners",0);
    ui_key("q");
    ui_click(400,358);
    ui_verify("Line trimmed");
    ui_click(560,358);
    ui_verify("Line trimmed");
    ui_key("Escape");
    ui_verify("Curve edit cancelled");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    ui_lines(spline_profile,"{\"native-entity-1\":[[-15,0],[15,0]]}");
    ui_key("Escape");
    ui_closed();
    ui_open(spline_profile,"selects a dimension",0);
    ui_capture("sketch-spline-boundary-solid.png",0,-1,0x77a382);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let spline_stl=ui_suffix(spline_profile,".stl");let body=geo_stl(spline_stl);
    geo_bounds(body,"[-15,15,0,12,0,10]",0);geo_volume(body,2400000000,6000000);
    ui_copy(spline_profile,ui_output("spline-boundary-authoring.pcad"));
    ui_copy(spline_stl,ui_output("spline-boundary-authoring.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
