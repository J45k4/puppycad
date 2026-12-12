import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn spline_pieces(path) {
    let rows=tc_select(ui_nodes(path),"type","sketchSpline");
    let row=pc_first(rows);let result=j_object();
    while row {
        let id=j_string(row,"id");let curve=j_get(row,"spline");
        ft_str_eq(j_string(curve,"id"),id,"spline id");
        tc_fields(curve,"{\"mode\":\"control\",\"closed\":false}");
        let points=j_array();let pt=pc_first(j_get(curve,"points"));
        while pt {j_add(points,0,ui_xy(pt));pt=load64(pt+24);}
        j_add(result,id,points);
        row=load64(row+24);
    }
    return result;
}

fn test_extend_line_sharing_spline_tangent() {
    let tied_path=tc_path("Line on spline tangent.pcad");
    let doc=tc_load(ui_fixture("trim-spline.pcad"));
    let nodes=tc_get(doc,"items/0/data/cad/nodes");
    tc_update(pc_find(nodes,"native-entity-2"),"{\"p0\":{\"x\":15,\"y\":15},\"p1\":{\"x\":20,\"y\":15}}");
    tc_update(pc_find(nodes,"native-entity-3"),"{\"p0\":{\"x\":8,\"y\":13},\"p1\":{\"x\":8,\"y\":17}}");
    tc_write(tied_path,j_encode(doc));
    ui_open(tied_path,"Click two rectangle corners",0);
    ui_key("Shift_L+q");
    ui_click(540,298);
    ui_verify("Line extended");
    ui_save();
    tc_expect(j_get(ui_line_endpoints(tied_path),"native-entity-2"),tc_json("[[8,15],[20,15]]"),"extended line");
    tc_expect(pc_find(ui_nodes(tied_path),"native-entity-1"),pc_find(nodes,"native-entity-1"),"spline preserved");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_trim_control_spline() {
    let spline_target=tc_path("Spline target trimming.pcad");
    ui_copy(ui_fixture("trim-spline.pcad"),spline_target);
    ui_open(spline_target,"Click two rectangle corners",0);
    ui_key("q");
    ui_click(540,298);
    ui_verify("Spline trimmed");
    ui_save();
    tc_expect(spline_pieces(spline_target),tc_json("{\"native-entity-1\":[[0,0],[2,4],[4,7.2],[6,9.6]],\"native-entity-4\":[[24,9.6],[26,7.2],[28,4],[30,0]]}"),"trimmed spline segments");
    ui_lines(spline_target,"{\"native-entity-2\":[[6,8],[6,12]],\"native-entity-3\":[[24,8],[24,12]]}");
    ui_capture("sketch-trim-spline-target.png",1,-1,0x77a382);
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_split_periodic_spline() {
    let periodic_path=tc_path("Opened periodic spline.pcad");
    ui_copy(ui_fixture("periodic.pcad"),periodic_path);
    ui_open(periodic_path,"Click two rectangle corners",0);
    ui_key("Shift_L+x");
    ui_click(400,358);
    ui_verify("Spline split");
    ui_save();
    let pieces=spline_pieces(periodic_path);
    ft_eq(cg_j_count(pieces),1,"one open piece");
    let points=j_get(pieces,"native-entity-1");
    ft_eq(cg_j_count(points),13,"thirteen control points");
    let through=j_array();let i=0;
    while i<13 {j_add(through,0,tc_copy(tc_at(points,i)));i=i+3;}
    tc_expect(through,tc_json("[[-20,0],[0,20],[20,0],[0,-20],[-20,0]]"),"shared endpoints and fit points");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_split_undo_redo_and_extrude() {
    let split_profile=tc_path("Split spline profile.pcad");
    ui_copy(ui_fixture("split-spline.pcad"),split_profile);
    ui_open(split_profile,"Click two rectangle corners",0);
    ui_key("Shift_L+x");
    ui_click(540,298);
    ui_verify("Spline split");
    ui_save();
    let divided=tc_json("{\"native-entity-1\":[[0,0],[5,10],[10,15],[15,15]],\"native-entity-3\":[[15,15],[20,15],[25,10],[30,0]]}");
    tc_expect(spline_pieces(split_profile),divided,"two spline pieces");
    ui_key("Control_L+z");
    ui_save();
    tc_expect(spline_pieces(split_profile),tc_json("{\"native-entity-1\":[[0,0],[10,20],[20,20],[30,0]]}"),"undo split");
    ui_key("Control_L+y");
    ui_save();
    tc_expect(spline_pieces(split_profile),divided,"redo split");
    ui_capture("sketch-split-spline-target.png",1,-1,0x77a382);
    ui_key("Escape");
    ui_closed();
    ui_open(split_profile,"Click two rectangle corners",0);
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(split_profile,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let exported=ui_suffix(split_profile,".stl");let body=geo_stl(exported);
    geo_bounds(body,"[0,30,0,15,0,10]",0);geo_volume(body,3000000000,6000000);
    let reference=ui_cli_stl(split_profile);
    tc_expect(j_get(reference,"bounds"),j_get(body,"bounds"),"same bounds after export");
    geo_volume(reference,j_integer(body,"volume"),20000);
    ui_copy(split_profile,ui_output("spline-split-authoring.pcad"));
    ui_copy(exported,ui_output("spline-split-authoring.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
