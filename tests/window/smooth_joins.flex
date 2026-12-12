import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_edit_elliptic_smooth_join() {
    let path=tc_path("Elliptic arc smooth join.pcad");
    let fixture=ui_cad("elliptic-smooth-join");ui_copy(fixture,path);
    ui_copy(path,ui_output("elliptic-join-input.pcad"));
    let baseline=ui_baseline(path);
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("tangent-line   12 mm");
    ui_repeat("Tab",3);
    ui_verify("arc-guide   Height 10 mm");
    ui_number("18 mm");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("arc-guide   Height 10 mm");
    ui_key("Control_L+y");
    ui_verify("arc-guide   Height 18 mm");
    ui_key("Home");
    ui_shot("elliptic-join.png");
    ui_save();
    let source=tc_load(fixture);let before=ui_item_nodes(source,0);let after=ui_unchanged_items(source,tc_document(path),0);
    let arc=pc_find(before,"arc-guide");tc_set(arc,"arc/height",j_number(18));
    tc_expect(pc_find(after,"arc-guide"),arc,"height changed");
    let tangent=pc_find(after,"tangent-line");let a=j_get(tangent,"p0");let b=j_get(tangent,"p1");
    ui_near(a,11398348,-2837787,4);ui_near(b,2459747,-10844123,4);
    ui_distance(a,b,12000000,2);
    ui_tweak_relation(before,after,"arc-height","{\"value\":18,\"expression\":\"18 mm\"}");
    ui_copy(path,ui_output("elliptic-join-edited.pcad"));
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,"[40,50,-1,9,0,10]",780362060,1000);
    ft_ok(tc_files_same(stl,baseline),"same extrusion");
    ui_copy(stl,ui_output("elliptic-join-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_author_elliptic_smooth_join() {
    let path=tc_path("Author elliptic smooth join.pcad");
    let source=tc_load(ui_cad("elliptic-smooth-join"));let before=ui_item_nodes(source,0);
    let relations=ui_relations(before);tc_remove(relations,pc_find(relations,"smooth-from-web"));
    let line=pc_find(before,"tangent-line");
    tc_set(line,"p0/y",cg_json_number(tc_num(tc_get(line,"p0/y"))-3000000));
    tc_set(line,"p1/y",cg_json_number(tc_num(tc_get(line,"p1/y"))-3000000));
    tc_write(path,j_encode(source));
    ui_open(path,"selects a dimension",0);
    ui_key("F12");
    ui_verify("Editing Tangent guide");
    ui_key("Home");
    ui_key("j");
    ui_verify("Pick the source curve for Smooth");
    // Pick 40% along the fitted arc, then the midpoint of the offset line.
    ui_click(340,184);ui_verify("Pick the curve that should follow");ui_click(112,482);
    ui_verify("Smooth join updated");
    ui_save();
    let edited=ui_nodes(path);let join=tc_one(ui_relations(edited),"type","smoothJoin");
    tc_fields(join,"{\"a\":{\"entityId\":\"arc-guide\",\"point\":\"p1\"},\"b\":{\"entityId\":\"tangent-line\",\"point\":\"p0\"}}");
    ui_same_nodes(before,edited,"[\"arc-guide\"]");line=pc_find(edited,"tangent-line");
    ui_near(j_get(line,"p0"),9585732,301755,3);ui_near(j_get(line,"p1"),-41911,-6861239,3);
    ui_key("F12");
    ui_verify("Part workspace");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn check_web_arc(node,id) {
    ft_str_eq(j_string(node,"type"),"sketchArc","web arc storage");
    ft_ok(!j_get(node,"primitive"),"single wrapper");
    let arc=j_get(node,"arc");ft_str_eq(j_string(arc,"id"),id,"matching id");
    ft_str_eq(j_string(arc,"type"),"ellipticArc","arc kind");
    return arc;
}

fn check_web_body(body) {
    geo_bounds(body,"[-17.575858,17.320508,-10,11.266332,0,10]",3);
    return geo_volume(body,1883715586,100);
}

fn test_web_elliptic_arc_and_alias() {
    let path=tc_path("Web elliptic arc.pcad");
    ui_copy(ui_cad("web-elliptic-arc"),path);
    ui_copy(path,ui_output("web-elliptic-arc-input.pcad"));
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("closing-chord   40 mm   DOF 2");
    ui_repeat("Tab",3);
    ui_verify("web-profile-arc   Height 10 mm   DOF 2");
    ui_number("12 mm");
    ui_verify("Edited");
    ui_key("Tab");
    ui_key("Tab");
    ui_verify("web-guide-arc   Sweep -90 deg   DOF 2");
    ui_number("-60 deg");
    ui_verify("Edited");
    ui_key("Tab");
    ui_verify("web-guide-arc   Width 20 mm   DOF 2");
    ui_number("24 mm");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("web-guide-arc   Width 20 mm   DOF 2");
    ui_key("Control_L+y");
    ui_verify("web-guide-arc   Width 24 mm   DOF 2");
    ui_save();
    let saved=tc_document(path);let nodes=ui_item_nodes(saved,0);
    let profile=pc_find(nodes,"web-profile-arc");let guide=pc_find(nodes,"web-guide-arc");
    tc_fields(check_web_arc(profile,"web-profile-arc"),"{\"height\":12}");
    let arc=check_web_arc(guide,"web-guide-arc");
    tc_fields(arc,"{\"width\":24,\"height\":10,\"rotation\":-20,\"construction\":true}");
    ft_le(cg_abs(pc_serial_number(j_get(arc,"sweep"),12,1000000000000,8)+1047197551197),1,"-π/3 sweep");
    ui_copy(path,ui_output("web-elliptic-arc-edited.pcad"));
    ui_key("Home");
    ui_shot("web-elliptic-arc.png");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("closing-chord   40 mm   DOF 2");
    ui_repeat("Tab",5);
    ui_verify("web-guide-arc   Sweep -60 deg   DOF 2");
    ui_key("Tab");
    ui_verify("web-guide-arc   Width 24 mm   DOF 2");
    ui_key("Escape");
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");let package=ui_suffix(path,".3mf");
    let bodies=j_get(geo_package(package),"bodies");
    ft_eq(cg_j_count(bodies),1,"one solid");
    check_web_body(geo_stl(stl));check_web_body(tc_at(bodies,0));
    ui_copy(stl,ui_output("web-elliptic-arc-edited.stl"));
    ui_copy(package,ui_output("web-elliptic-arc-edited.3mf"));
    cg_j_text(profile,"type","sketchPrimitive");j_add(profile,"primitive",tc_drop(profile,"arc"));
    cg_j_text(guide,"type","sketchPrimitive");j_add(guide,"primitive",tc_drop(guide,"arc"));
    let alias=tc_write(tc_path("Elliptic arc wrapper.pcad"),j_encode(saved));
    let reference=ui_suffix(alias,".3mf");
    let native_alias=tc_path("Alternate elliptic arc wrapper.3mf");
    geo_export(alias,native_alias);
    geo_export(alias,reference);
    geo_compare_packages(native_alias,reference);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_tangent_arc_and_damaged_join() {
    let path=tc_path("Tangent join.pcad");
    ui_copy(tc_fixture("tangent-arc.pcad"),path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("j");
    ui_click(560,358);
    ui_verify("Pick the curve that should follow");
    ui_drag_begin(1,640,358);ui_pointer(680,358);ui_sync(130);ui_verify("Dragging joined curve");ui_key("Escape");ui_drag_end(1);
    ui_verify("Smooth drag cancelled");
    ui_drag(1,640,358,680,358);
    ui_verify("Smooth point moved");
    let moved=ui_save_nodes(path);
    tc_expect(j_get(pc_find(moved,"native-entity-1"),"p1"),ui_point(50,0),"line end");
    tc_expect(tc_get(pc_find(moved,"native-entity-2"),"arc/center"),ui_point(50,20),"arc center");
    tc_expect(tc_get(pc_find(moved,"native-entity-3"),"spline/points/0"),ui_point(70,20),"spline start");
    ui_key("Control_L+z");
    tc_expect(j_get(pc_find(ui_save_nodes(path),"native-entity-1"),"p1"),ui_point(40,0),"undo tangent drag");
    ui_key("j");
    ui_click(560,358);
    ui_click(697,335);
    ui_verify("Smooth join updated");
    ft_eq(cg_j_count(ui_relations(ui_save_nodes(path))),1,"join toggled off");
    ui_key("Control_L+z");
    ft_eq(cg_j_count(ui_relations(ui_save_nodes(path))),2,"undo toggle");
    ui_key("Control_L+y");
    ft_eq(cg_j_count(ui_relations(ui_save_nodes(path))),1,"redo toggle");
    ui_key("j");
    ui_click(560,358);
    ui_click(697,335);
    ui_verify("Smooth join updated");
    ft_eq(cg_j_count(ui_relations(ui_save_nodes(path))),2,"join toggled on");
    ui_key("Shift_L+j");
    ui_verify("Pick a curve endpoint");
    ui_click(688,118);
    ui_verify("Click the new tangent arc endpoint");
    ui_clicks(480,358,5,1);
    ui_shot("tangent-arc-preview.png");
    ui_click(480,358);
    ui_verify("Tangent arc added");
    let nodes=ui_save_nodes(path);let joins=ui_relations(nodes);
    tc_fields(tc_last(joins),"{\"a\":{\"entityId\":\"native-entity-3\",\"point\":\"point2\"},\"b\":{\"entityId\":\"native-entity-4\",\"point\":\"p0\"}}");
    ft_eq(j_integer(j_get(pc_find(nodes,"native-entity-4"),"arc"),"segments"),128,"tangent arc tessellation");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref=tc_path("tangent-cli.3mf");
    geo_export(path,ref);
    geo_compare_packages(ui_suffix(path,".3mf"),ref);
    let damaged=tc_document(path);let spline=tc_find(ui_item_nodes(damaged,0),"type","sketchSpline");
    let x=tc_num(tc_get(spline,"spline/points/1/x"));tc_set(spline,"spline/points/1/x",cg_json_number(x+1000000));
    let invalid=tc_path("damaged-tangent.pcad");
    tc_write(invalid,j_encode(damaged));
    let exported=ui_suffix(path,".3mf");let original=tc_read(exported);let size=tc_file_size(exported);
    let rejected=tc_run(tc_pair("--export",invalid,exported),1);
    ft_str_has(ft_proc_stderr(rejected),"smooth join","invalid join rejected");tc_unchanged(exported,original,size);
    ui_key("Escape");
    ui_closed();
    return 0;
}
