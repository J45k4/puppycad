import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn open_support(y) {
    ui_clicks(83,y,3,1);ui_key("Up");ui_key("Return");
    return ui_verify("Choose a sketch support");
}

fn test_sketch_support_planes_and_faces() {
    let support_path=tc_path("Sketch support.pcad");
    ui_copy(ui_fixture("sketch-support.pcad"),support_path);
    let source=ui_nodes(support_path);
    let sk="native-sketch-2";let sketch=pc_find(source,sk);
    let front=tc_update(tc_copy(sketch),"{\"targetId\":\"plane-front\"}");
    ui_copy(support_path,ui_output("sketch-support-input.pcad"));
    ui_open(support_path,"selects a dimension",1);
    open_support(264);
    ui_click(410,55);
    ui_verify("No earlier extrusion faces");
    ui_key("Escape");
    ui_verify("Sketch support edit cancelled");
    ft_ok(tc_files_same(support_path,ui_output("sketch-support-input.pcad")),"cancel preserves original");
    open_support(316);
    ui_click(180,55);
    ui_verify("Sketch support updated");
    ui_verify("  |  Sketch  |  Tab sketch");
    tc_expect(pc_find(ui_save_nodes(support_path),sk),front,"front target");
    ui_key("Control_L+z");
    tc_expect(pc_find(ui_save_nodes(support_path),sk),sketch,"undo support");
    ui_key("Control_L+y");
    tc_expect(pc_find(ui_save_nodes(support_path),sk),front,"redo support");
    ui_key("F12");
    ui_verify("Part workspace");
    open_support(316);
    ui_click(410,55);
    ui_verify("Click an earlier extrusion face");
    ui_key("3");
    ui_verify("Click an earlier extrusion face");
    ui_shot("sketch-support-picker.png");
    ui_click(480,320);
    ui_verify("Sketch support updated");
    let nodes=ui_save_nodes(support_path);
    let face="face-extrude-1-extrude-1-solid-face-6";
    cg_j_text(front,"targetId",face);
    tc_expect(pc_find(nodes,sk),front,"face target");
    tc_expect(pc_find(nodes,"support-tab"),pc_find(source,"support-tab"),"same tab rectangle");
    tc_expect(pc_find(nodes,"support-extrude"),pc_find(source,"support-extrude"),"same extrusion");
    tc_expect(pc_find(nodes,face),tc_json("{\"id\":\"face-extrude-1-extrude-1-solid-face-6\",\"type\":\"face\",\"sourceId\":\"extrude-1\",\"faceId\":\"extrude-1-solid-face-6\"}"),"support face");
    ui_key("Escape");
    ui_closed();
    ui_open(support_path,"selects a dimension",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("sketch-support-reference.3mf");
    geo_export(support_path,reference);
    geo_compare_packages(ui_suffix(support_path,".3mf"),reference);
    ui_solid(tc_row(geo_package(ui_suffix(support_path,".3mf")),"bodies",1),"[-12,12,-8,8,60,70]",3840);
    ui_copy(support_path,ui_output("sketch-support-edited.pcad"));
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_artifacts("Sketch support",".stl");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn preview_symmetric_extrusion() {
    ui_click(539,55);
    ui_verify("Extrusion preview");
    ui_key("e");
    ui_verify("Symmetric");
    ui_key("d");
    ui_key("Control_L+a");
    ui_type("12");
    ui_key("Return");
    ui_verify("Extrusion preview");
    ui_verify("12 mm");
    return 0;
}

fn saved_extrusion(path,name,count) {
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let native=ui_suffix(path,".3mf");
    let reference=geo_export(path,tc_path(m_cat(name,"-reference.3mf")));
    geo_compare_packages(native,reference);
    let bodies=j_get(geo_package(native),"bodies");
    ft_require_eq(cg_j_count(bodies),count,"exported solids");
    ui_copy(path,ui_output(m_cat(name,".pcad")));
    ui_copy(native,ui_output(m_cat(name,".3mf")));
    ft_eq(ft_rm_rf(native),0,"clear export before next comparison");
    return bodies;
}

fn test_extrusion_depth_commits_as_one_step() {
    let extrusion_path=tc_path("Extrusion options.pcad");
    ui_open(extrusion_path,"Click two rectangle corners",0);
    ui_click(440,378);
    ui_click(520,338);
    ui_verify("Sketch edited");
    let original=ui_save_graph(extrusion_path);
    preview_symmetric_extrusion();
    ui_capture("extrusion-symmetric-preview.png",0,-1,0x4ca7c0);
    ui_key("Escape");
    ui_verify("Extrusion cancelled");
    tc_expect(ui_save_graph(extrusion_path),original,"cancel depth preview");
    preview_symmetric_extrusion();
    ui_key("Return");
    ui_verify("Extruded");
    let graph=ui_save_graph(extrusion_path);
    let symmetric=tc_one(j_get(graph,"nodes"),"type","extrude");
    tc_fields(symmetric,"{\"operation\":\"newBody\",\"endCondition\":\"symmetric\",\"depth\":12}");
    ui_key("Control_L+z");
    ui_verify("|  Sketch");
    tc_expect(ui_save_graph(extrusion_path),original,"undo extrusion");
    ui_key("Control_L+y");
    ui_verify("|  Solid");
    tc_expect(ui_save_graph(extrusion_path),graph,"redo extrusion");
    ui_key("Escape");
    ui_closed();
    ui_open(extrusion_path,"selects a dimension",0);
    ui_solid(pc_first(saved_extrusion(extrusion_path,"extrusion-symmetric",1)),"[-10,10,-5,5,-6,6]",2400);
    ui_key("F4");
    ui_verify("Extrusion preview");
    ui_key("Return");
    ui_verify("Extrusion unchanged");
    ui_key("F4");
    ui_verify("Extrusion preview");
    ui_verify("Symmetric");
    ui_key("e");
    ui_verify("Blind");
    ui_key("f");
    ui_verify("Flipped");
    ui_key("Return");
    ui_verify("Extrusion edited");
    let edited=tc_one(ui_save_nodes(extrusion_path),"type","extrude");
    ft_str_eq(j_string(edited,"id"),j_string(symmetric,"id"),"same extrusion after edit");
    ft_ok(!j_get(edited,"endCondition"),"blind condition implicit");
    tc_fields(edited,"{\"flip\":true,\"depth\":12}");
    ui_solid(pc_first(saved_extrusion(extrusion_path,"extrusion-flipped",1)),"[-10,10,-5,5,-12,0]",2400);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_cut_up_to_earlier_body() {
    let extrusion_path=tc_path("Extrusion target.pcad");
    ui_copy(ui_fixture("extrusion-target.pcad"),extrusion_path);
    ui_open(extrusion_path,"selects a dimension",1);
    ui_click(80,125);
    ui_type("hole sketch");
    ui_key("Return");
    ui_click(90,186);
    ui_key("Return");
    ui_verify("Editing Hole sketch");
    ui_click(539,55);
    ui_verify("Extrusion preview");
    ui_key("o");
    ui_verify("Cut");
    ui_key("e");ui_verify("Symmetric");
    ui_key("e");ui_verify("Through all");
    ui_key("e");ui_verify("Up to body");
    ui_verify("Target Main block");
    ui_key("Tab");
    ui_verify("Target Limit block");
    ui_key("Tab");
    ui_verify("Target Main block");
    ui_key("u");
    ui_verify("Click a target body");
    ui_click(30,120);
    ui_verify("Click a valid earlier target body");
    ui_click(550,362);
    ui_verify("Target Limit block");
    ui_capture("extrusion-target-preview.png",0,-1,0x4ca7c0);
    ui_key("Return");
    ui_verify("Extruded");
    let cut=tc_one(ui_save_nodes(extrusion_path),"operation","cut");
    tc_fields(cut,"{\"type\":\"extrude\",\"sketchId\":\"native-sketch-2\",\"endCondition\":\"up-to-body\",\"targetId\":\"extrude-1\"}");
    ui_key("Escape");
    ui_closed();
    ui_open(extrusion_path,"selects a dimension",0);
    let bodies=saved_extrusion(extrusion_path,"extrusion-up-to-body",2);
    ui_solid(tc_at(bodies,0),"[100,130,-10,10,-30,30]",36000);
    ui_solid(tc_at(bodies,1),"[-80,80,-50,50,0,40]",592000);
    ui_key("Escape");
    ui_closed();
    return 0;
}
