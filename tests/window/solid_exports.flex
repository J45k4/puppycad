import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn paired_exports(path) {
    let exported=ui_suffix(path,".stl");let actual=geo_stl(exported);
    let reference=ui_cli_stl(path);
    tc_expect(j_get(actual,"bounds"),j_get(reference,"bounds"),"matching STL bounds");
    let volume=j_integer(reference,"volume");geo_volume(actual,volume,volume/100000);
    return actual;
}

fn test_edit_reopen_and_repeat_exports() {
    let path=tc_path("trial.pcad");
    ui_copy(tc_fixture("extruded-rectangle.pcad"),path);
    ui_open(path,"selects a dimension",0);
    ui_key("Tab");ui_verify("width 160 mm");ui_key("KP_Add");ui_verify("width 161 mm");
    ui_key("Control_L+z");ui_verify("width 160 mm");ui_key("Control_L+y");ui_verify("width 161 mm");ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Tab");
    ui_verify("width 161 mm");
    ui_key("v");
    ui_verify("|  Sketch");
    ui_capture("reopened-sketch.png",1,-1,0x77a382);
    ui_key("v");
    ui_verify("|  Solid");
    ui_capture("reopened-solid.png",0,-1,0x77a382);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let exported=ui_suffix(path,".stl");ui_verify(m_cat("Exported ",exported));
    let body=paired_exports(path);geo_bounds(body,"[-80.5,80.5,-50,50,0,60]",0);
    geo_volume(body,966000000000,966);
    ui_key("Control_L+Alt_L+e");
    ui_verify("trial.3mf");
    let archive=ui_suffix(path,".3mf");let pkg=geo_package(archive);
    ft_str_eq(j_string(pkg,"title"),"Extrusion preview","package title");
    ft_eq(cg_j_count(j_get(pkg,"bodies")),1,"one block");
    let block=tc_one(j_get(pkg,"bodies"),"name","Block");
    tc_expect(j_get(block,"bounds"),j_get(body,"bounds"),"same limits as STL");
    tc_expect(j_get(block,"volume"),j_get(body,"volume"),"same volume as STL");
    ui_key("Control_L+Alt_L+e");
    ui_verify("trial-2.3mf");
    ft_ok(tc_files_same(archive,ui_suffix(path,"-2.3mf")),"byte-identical 3MF on repeated export");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_segmented_primitive_depth_and_sketch_crossings() {
    let path=tc_path("segmented.pcad");
    ui_copy(tc_fixture("segmented-primitives.pcad"),path);
    ui_open(path,"selects a dimension",0);
    ui_key("Tab");
    ui_verify("depth 40 mm");
    ui_key("KP_Add");
    ui_verify("depth 41 mm");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_verify("depth 41 mm");
    ui_key("v");
    ui_verify("|  Sketch");
    ui_capture("segmented-sketch.png",1,320,0);
    ui_key("v");
    ui_verify("|  Solid");
    ui_capture("segmented-solid.png",0,-1,0x77a382);
    ui_key("Control_L+e");
    ui_verify("Exported");
    paired_exports(path);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_pocket_depth_follows_support_face() {
    let path=tc_path("face-sketch.pcad");
    ui_copy(tc_fixture("face-sketch.pcad"),path);
    ui_open(path,"selects a dimension",0);
    ui_key("KP_Add");
    ui_verify("Block  depth 21 mm");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_verify("Block  depth 21 mm");
    ui_key("Tab");ui_verify("width 80 mm");ui_key("Tab");ui_verify("height 60 mm");
    ui_key("Tab");ui_verify("Pocket  depth 8 mm");
    ui_key("KP_Add");
    ui_verify("Pocket  depth 9 mm");
    ui_save();
    ui_capture("face-sketch-solid.png",0,-1,0x77a382);
    ui_key("Control_L+e");
    ui_verify("Exported");
    paired_exports(path);
    geo_surfaces(ui_suffix(path,".stl"),1123000,2234000,"[0,12]");
    geo_surfaces(ui_suffix(path,"-cli.stl"),1123000,2234000,"[0,12]");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_author_plate_with_round_hole() {
    let path=tc_path("Authored plate.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ft_ok(!ft_exists(path),"new drawing unsaved");
    ui_click(320,458);
    ui_verify("Click the opposite corner");
    ui_click(640,258);
    ui_verify("Sketch edited");
    ui_click(331,55);
    ui_verify("Click the centre");
    ui_click(480,358);
    ui_click(520,358);
    ui_verify("Sketch edited");
    ui_capture("authored-sketch.png",1,350,0x77a382);
    ui_save();
    let graph=ui_nodes(path);
    tc_fields(tc_at(graph,cg_j_count(graph)-2),"{\"p0\":{\"x\":-40,\"y\":-25},\"p1\":{\"x\":40,\"y\":25}}");
    ui_length(tc_get(tc_last(graph),"primitive/radius"),10,0);
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_click(539,55);
    ui_verify("Extrusion preview");
    ui_key("Return");
    ui_verify("Extrusion 1  depth 10 mm");
    ui_key("Control_L+z");
    ui_verify("|  Sketch  |  Sketch 1");
    ui_key("Control_L+y");
    ui_verify("Extrusion 1  depth 10 mm");
    ui_key("KP_Add");
    ui_verify("depth 11 mm");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_verify("depth 11 mm");
    ui_capture("authored-solid.png",0,-1,0x77a382);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let body=paired_exports(path);geo_bounds(body,"[-40,40,-25,25,0,11]",0);
    let expected=44000000000-ui_sine_volume(26400,48);
    geo_volume(body,expected,expected/100000);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn bracket_edge(x,y,x1,y1) {ui_click(x,y);ui_click(x1,y1);return ui_verify("Sketch edited");}

fn test_extrude_line_bracket() {
    let path=tc_path("Bracket.pcad");
    ui_open(path,"Click two rectangle corners",0);
    ui_click(251,55);
    ui_verify("Click the two endpoints");
    bracket_edge(400,438,600,438);bracket_edge(600,438,600,398);bracket_edge(600,398,480,398);
    bracket_edge(480,398,480,278);bracket_edge(480,278,400,278);bracket_edge(400,278,400,438);
    ui_capture("line-bracket-sketch.png",1,-1,0x77a382);
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Click two rectangle corners",0);
    ui_key("e");
    ui_verify("Extrusion 1  depth 10 mm");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_capture("line-bracket-solid.png",0,-1,0x77a382);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let body=paired_exports(path);geo_bounds(body,"[-20,30,-20,20,0,10]",0);
    geo_volume(body,11000000000,0);
    ui_key("Escape");
    ui_closed();
    return 0;
}
