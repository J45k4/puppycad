import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn projected_rim(graph,radius,sketch_id,face_id) {
    let nodes=j_get(graph,"nodes");let side=pc_find(nodes,sketch_id);
    let face=pc_find(nodes,j_string(side,"targetId"));
    ft_str_eq(j_string(face,"sourceId"),"extrude-1","source body");
    ft_str_eq(j_string(face,"faceId"),face_id,"sketch face");
    let relations=j_get(side,"relations");
    ft_eq(cg_j_count(relations),5,"four sides and rim");
    let lines=0;let rim=0;let r=pc_first(relations);
    while r {
        ft_str_eq(j_string(r,"type"),"projected","projected relation");
        ft_str_eq(j_string(r,"sourceFaceId"),face_id,"same source face");
        let entity=pc_find(nodes,j_string(r,"entityId"));
        if m_eq(j_string(entity,"type"),"sketchLine") {lines=lines+1;}
        else {
            ft_str_eq(j_string(entity,"type"),"sketchPrimitive","projected rim");
            let primitive=j_get(entity,"primitive");tc_fields(primitive,"{\"type\":\"circle\",\"segments\":32}");
            ft_le(cg_abs(tc_num(j_get(primitive,"radius"))-radius*1000000),100,"circle radius");
            let center=j_get(primitive,"center");
            ft_lt(cg_abs(tc_num(j_get(center,"x"))),100,"center x");
            ft_lt(cg_abs(tc_num(j_get(center,"y"))),100,"center y");
            rim=r;
        }
        r=load64(r+24);
    }
    ft_eq(lines,4,"four straight boundaries");ft_require(rim,"one rim");
    return rim;
}

fn through_rim(graph,radius) {
    return projected_rim(graph,radius,"native-sketch-2","extrude-1-solid-face-38");
}

fn test_resize_projected_through_hole() {
    let curved_path=tc_path("Projected rim.pcad");
    ui_copy(ui_fixture("projected-rim.pcad"),curved_path);
    ui_open(curved_path,"selects a dimension",0);
    ui_key("3");
    ui_verify("Top view");
    ui_key("f");
    ui_verify("Click a face for the new sketch");
    ui_click(555,358);
    ui_verify("Sketch 2  |  Click two rectangle corners");
    let before=ui_save_graph(curved_path);
    ui_key("Shift_L+u");
    ui_verify("Projected face edges");
    let curved=ui_save_graph(curved_path);let rim=through_rim(curved,10);
    ui_key("Control_L+z");
    ui_verify("|  Sketch  |  Sketch 2");
    tc_expect(ui_save_graph(curved_path),before,"undo projected rim");
    ui_key("Control_L+y");
    ui_verify("|  Sketch  |  Sketch 2");
    tc_expect(ui_save_graph(curved_path),curved,"redo projected rim");
    ui_key("Escape");
    ui_closed();
    ui_open(curved_path,"Sketch 2  |  Click two rectangle corners",0);
    let img=ui_frame("projected-circular-rim.png");
    let blue=tc_count_pixels(img,427,305,533,411,0x70bff5,0);
    blue=blue+tc_count_pixels(img,427,305,533,411,0x5996c0,1);
    blue=blue+tc_count_pixels(img,427,305,533,411,0x426e8b,1);
    ft_gt(blue,150,"projected rim visible including antialiased edge");
    image_free(img);
    ui_key("o");
    ui_verify("|  cut");
    ui_click(539,55);
    ui_verify("Extrusion preview / Cut / Blind");
    ui_key("d");
    ui_key("Control_L+a");
    ui_type("5");
    ui_key("Return");
    ui_verify("Blind / 5 mm");
    ui_key("Return");
    ui_verify("Extruded");
    let cut=tc_one(ui_save_nodes(curved_path),"operation","cut");
    tc_fields(cut,"{\"profileId\":\"native-sketch-2-profile-1\",\"depth\":5}");
    ui_key("Escape");
    ui_closed();
    ui_open(curved_path,"selects a dimension",0);
    ui_key("F12");
    ui_verify("Editing Block sketch");
    ui_key("F8");
    ui_repeat("Tab",4);
    ui_verify("Diameter 20 mm");
    ui_key("F2");
    ui_type("26");
    ui_key("Return");
    ui_verify("Edited");
    let resized=ui_save_graph(curved_path);let nodes=j_get(resized,"nodes");
    tc_fields(j_get(pc_find(nodes,"native-entity-2"),"primitive"),"{\"radius\":13}");
    tc_expect(through_rim(resized,13),rim,"same associative rim");
    tc_expect(pc_find(nodes,j_string(cut,"id")),cut,"same cut");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    ui_open(curved_path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let curved_ref=tc_path("projected-rim-cli.stl");
    geo_export(curved_path,curved_ref);
    let native_stl=ui_suffix(curved_path,".stl");let body=geo_stl(native_stl);let other=geo_stl(curved_ref);
    geo_bounds(body,"[-40,40,-30,30,0,15]",0);geo_bounds(other,"[-40,40,-30,30,0,15]",0);
    // 15 * (80 * 60 - 16 * 13² * sin(2π / 32)), in millionths of a cubic millimeter.
    geo_volume(body,64087136539,640871);geo_volume(other,j_integer(body,"volume"),640871);
    ui_copy(curved_path,ui_output("projected-circular-rim.pcad"));
    ui_copy(native_stl,ui_output("projected-circular-rim.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_project_pocket_rim() {
    let curved_path=tc_path("Projected pocket rim.pcad");
    ui_copy(("tests/fixtures/face-sketch.pcad"),curved_path);
    ui_open(curved_path,"selects a dimension",0);
    ui_key("3");
    ui_verify("Top view");
    ui_key("f");
    ui_verify("Click a face for the new sketch");
    ui_click(555,358);
    ui_verify("Sketch 4  |  Click two rectangle corners");
    ui_key("Shift_L+u");
    ui_verify("Projected face edges");
    projected_rim(ui_save_graph(curved_path),10,"native-sketch-4","extrude-1-solid-face-6");
    ui_key("Escape");
    ui_closed();
    return 0;
}
