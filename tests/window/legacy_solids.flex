import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_partbuilder_intersection() {
    let legacy_path=tc_path("Legacy PartBuilder.pcad");
    let fixture=tc_fixture("legacy-partbuilder.pcad");ui_copy(fixture,legacy_path);
    ui_open(legacy_path,"selects a dimension",1);
    ui_click(89,212);
    ui_key("Return");
    ui_verify("2 / 2   Intersect window   active   Depth  mm  8");
    ui_shot("legacy-partbuilder-history.png");
    ui_number("6");
    ui_verify("Depth  mm  6");
    ui_key("Tab");
    ui_verify("Top scale  1");
    ui_key("Tab");
    ui_verify("Translate X  mm  8");
    ui_number("240");
    ui_verify("Legacy solid operations produced an empty part");
    ui_key("Escape");
    ft_ok(tc_files_same(legacy_path,fixture),"rejected empty intersection preserves file");
    ui_number("6");
    ui_verify("Translate X  mm  6");
    ui_key("Up");
    ui_verify("The first legacy solid operation must join");
    ui_key("Control_L+z");
    ui_verify("Translate X  mm  8");
    ui_key("Control_L+y");
    ui_verify("Translate X  mm  6");
    ui_save();
    let expected=ui_revision(tc_load(fixture));let data=tc_get(expected,"items/0/data");
    tc_set(data,"solidSteps/1/translation/x",j_number(6));
    let features=j_get(data,"features");
    cg_j_int(tc_at(features,cg_j_count(features)-1),"depth",6);
    tc_expect(tc_document(legacy_path),expected,"legacy intersection edits");
    ui_copy(legacy_path,ui_output("legacy-partbuilder-edited.pcad"));
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    ui_open(legacy_path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_solid(geo_stl(ui_suffix(legacy_path,".stl")),"[0,10,-6,6,2,8]",720);
    ui_copy(ui_suffix(legacy_path,".stl"),ui_output("legacy-partbuilder-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_legacy_loft_shell() {
    let path=tc_path("Legacy loft shell.pcad");
    let source=tc_fixture("legacy-flared-shell.pcad");ui_copy(source,path);
    ui_open(path,"selects a dimension",1);
    ui_click(89,212);
    ui_key("Return");
    ui_verify("Wall thickness  mm  2.5");
    ui_number("18");
    ui_verify("Shell thickness consumes the loft interior");
    ui_key("Escape");
    ft_ok(tc_files_same(path,source),"invalid wall thickness preserves file");
    ui_number("3.25");
    ui_verify("Wall thickness  mm  3.25");
    ui_key("Control_L+z");
    ui_verify("Wall thickness  mm  2.5");
    ui_key("Control_L+y");
    ui_verify("Wall thickness  mm  3.25");
    ui_key("Left");
    ui_verify("Bottom radius  mm  12");
    ui_key("Tab");
    ui_verify("Top radius  mm  18");
    ui_key("Tab");
    ui_verify("Height  mm  30");
    ui_number("32");
    ui_verify("Height  mm  32");
    ui_shot("legacy-loft-edited.png");
    ui_save();
    let expected=ui_revision(tc_load(source));
    let steps=tc_get(expected,"items/0/data/solidSteps");
    tc_set(steps,"0/loft/height",j_number(32));tc_set(steps,"1/thickness",tc_json("3.25"));
    tc_expect(tc_document(path),expected,"legacy loft and shell");
    ui_copy(path,ui_output("legacy-loft-edited.pcad"));
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_check_stl(ui_suffix(path,".stl"),"[-14,22,-25,11,3,35]",9638160617,3000);
    ui_copy(ui_suffix(path,".stl"),ui_output("legacy-loft-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_selected_corner_chamfer() {
    let path=tc_path("Legacy selected corner.pcad");
    let source=ui_legacy("selected-corner-chamfer");ui_copy(source,path);
    ui_open(path,"selects a dimension",1);
    ui_key("F7");
    ui_verify("Depth  mm  8");
    ui_repeat("Tab",5);
    ui_verify("Chamfer 1 distance  mm  3");
    ui_number("22");
    ui_verify("Finish radius is too large for adjacent profile edges");
    ui_key("Escape");
    ft_ok(tc_files_same(path,source),"invalid chamfer preserves source");
    ui_number("4");
    ui_verify("Chamfer 1 distance  mm  4");
    ui_key("Control_L+z");
    ui_verify("Chamfer 1 distance  mm  3");
    ui_key("Control_L+y");
    ui_verify("Chamfer 1 distance  mm  4");
    ui_shot("legacy-selected-corner.png");
    ui_save();
    let expected=ui_revision(tc_load(source));
    let finish=tc_get(expected,"items/0/data/solidSteps/0/finishes/0");
    tc_expect(j_get(finish,"vertices"),tc_json("[3]"),"selected vertex index");
    cg_j_int(finish,"radius",4);
    tc_expect(tc_document(path),expected,"selected corner chamfer");
    ui_copy(path,ui_output("legacy-selected-corner-edited.pcad"));
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    ui_check_stl(stl,"[-10,10,-6,6,0,8]",1856000000,1000);
    ft_ok(ui_has_vertex(stl,6,6,8) && ui_has_vertex(stl,10,2,8),"chamfer endpoints");
    ft_ok(!ui_has_vertex(stl,10,6,8),"original corner removed");
    ui_copy(stl,ui_output("legacy-selected-corner-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn edit_edge(kind,first_label,second_label,second_before,first,second,volume) {
    let name=m_cat("legacy-",kind);let path=tc_path(m_cat(name,".pcad"));
    let source=ui_legacy(kind);ui_copy(source,path);
    ui_copy(path,ui_output(m_cat(name,"-input.pcad")));
    ui_open(path,"selects a dimension",1);
    ui_key("F7");
    ui_verify("Depth  mm  10");
    ui_repeat("Tab",5);
    ui_verify(m_cat(first_label,"  2"));ui_number(first);
    ui_verify(ft_p_cat3(first_label,"  ",first));ui_key("Tab");
    ui_verify(ft_p_cat3(second_label,"  ",second_before));
    let fillet=m_eq(kind,"topology-fillet");
    if fillet {
        ui_number("65");ui_verify("Edge fillet segments must be between 2 and 64");ui_key("Escape");
        ft_ok(tc_files_same(path,source),"invalid segment count preserves source");
    }
    ui_number(second);ui_verify(ft_p_cat3(second_label,"  ",second));
    ui_key("Control_L+z");ui_verify(ft_p_cat3(second_label,"  ",second_before));
    ui_key("Control_L+y");ui_verify(ft_p_cat3(second_label,"  ",second));
    ui_shot(m_cat(name,".png"));ui_save();
    let expected=ui_revision(tc_load(source));let data=tc_get(expected,"items/0/data");
    if fillet {
        let finish=tc_get(data,"solidSteps/0/edgeFinishes/0");
        cg_j_set(finish,"radius",tc_json(first));cg_j_set(finish,"segments",tc_json(second));
    }else {
        let feature=tc_find(j_get(data,"features"),"type","chamfer");
        cg_j_set(feature,"d1",tc_json(first));cg_j_set(feature,"d2",tc_json(second));
    }
    tc_expect(tc_document(path),expected,kind);
    ui_copy(path,ui_output(m_cat(name,"-edited.pcad")));
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,"[-10,10,-10,10,0,10]",volume,2000);
    ui_copy(stl,ui_output(m_cat(name,"-edited.stl")));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_legacy_saved_edge_finishes() {
    edit_edge("feature-chamfer","Saved chamfer 1 d1  mm","Saved chamfer 1 d2  mm","3","3.25","1.75",3943125000);
    edit_edge("topology-fillet","Edge fillet 1 radius  mm","Edge fillet 1 segments","32","3","16",3961485339);
    return 0;
}

fn test_legacy_filled_region_attachment() {
    let path=tc_path("Legacy regions.pcad");
    let original=ui_legacy_id("filled-regions","regions-face-attachment");
    tc_write(path,j_encode(original));
    ui_copy(path,ui_output("legacy-filled-region-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_key("F7");
    ui_verify("Depth  mm  8");
    ui_number("10");
    ui_verify("Depth  mm  10");
    ui_key("Tab");
    ui_key("Tab");
    ui_verify("Region 2 center X  mm  28");
    ui_number("32");
    ui_verify("Region 2 center X  mm  32");
    ui_key("Control_L+z");
    ui_verify("Region 2 center X  mm  28");
    ui_key("Control_L+y");
    ui_verify("Region 2 center X  mm  32");
    ui_shot("legacy-filled-region.png");
    ui_save();
    let expected=ui_revision(original);let data=tc_get(expected,"items/0/data");
    tc_set(data,"features/1/depth",j_number(10));tc_set(data,"solidSteps/0/regions/0/center/x",j_number(32));
    ft_str_eq(j_value(tc_get(data,"features/2/target/face/faceId")),"base-solid-face-6","face reference");
    tc_expect(tc_document(path),expected,"filled region edit");
    ui_copy(path,ui_output("legacy-filled-region-edited.pcad"));
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_solid(geo_stl(stl),"[-8,37,-2,8,4,17]",2384);
    ui_copy(stl,ui_output("legacy-filled-region-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
