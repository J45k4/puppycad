import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn projected_boundary(data,depth) {
    let nodes=tc_get(data,"cad/nodes");let sketch=pc_find(nodes,"native-sketch-2");
    let face=pc_find(nodes,j_string(sketch,"targetId"));
    tc_fields(face,"{\"sourceId\":\"extrude-1\",\"faceId\":\"extrude-1-solid-face-2\"}");
    let lines=tc_select(nodes,"sketchId","native-sketch-2");
    let relations=tc_select(j_get(sketch,"relations"),"type","projected");
    ft_eq(cg_j_count(relations),4,"four projection links");
    let row=pc_first(lines);let count=0;let links=j_object();let sides=0;
    let a=ui_point(0,0);let b=ui_point(100,0);let c=ui_point(100,depth);let d=ui_point(0,depth);
    while row {
        if ft_p_starts(j_string(row,"type"),"sketch") {
            count=count+1;
            ft_str_eq(j_string(row,"type"),"sketchLine","projected line");
            let r=tc_one(relations,"entityId",j_string(row,"id"));
            ft_str_eq(j_string(r,"sourceFaceId"),j_string(face,"faceId"),"projected from face");
            j_add(links,j_string(r,"id"),j_text(j_string(row,"id")));
            if ui_matches_line(row,a,b) {sides=sides|1;}
            if ui_matches_line(row,b,c) {sides=sides|2;}
            if ui_matches_line(row,c,d) {sides=sides|4;}
            if ui_matches_line(row,d,a) {sides=sides|8;}
        }
        row=load64(row+24);
    }
    ft_eq(count,4,"four entities");ft_eq(sides,15,"complete rectangular boundary");
    return links;
}

fn projected_divider_cut(source,divider,profile,volume) {
    let id=m_int(profile);let stem=m_cat("projected-divider-profile-",id);
    let cut_path=ui_copy(source,tc_path(m_cat(stem,".pcad")));
    ui_open(cut_path,"Sketch 2  |  Click two rectangle corners",0);
    ui_key("p");
    ui_verify("Profile 2");
    if profile==1 {ui_key("p");ui_verify("Profile 1");}
    let img=ui_frame(ft_p_cat3("projected-divider-outline-",id,".png"));
    // Orange outline resolved at half coverage over the dark canvas.
    let left=tc_count_pixels(img,470,77,617,362,0x8a6733,1);
    let right=tc_count_pixels(img,623,77,884,362,0x8a6733,1);
    image_free(img);
    if profile==1 {ft_gt(right,300,"right outline");ft_eq(left,0,"left not selected");}
    else {ft_gt(left,300,"left outline");ft_eq(right,0,"right not selected");}
    ui_key("o");
    ui_verify("|  cut");
    ui_click(539,55);
    ui_verify("Extrusion preview / Cut / Blind");
    ui_capture(ft_p_cat3("projected-divider-preview-",id,".png"),0,-1,0x4ca7c0);
    ui_key("Return");
    ui_verify("Extruded");
    ui_save();
    let nodes=ui_nodes(cut_path);let cut=tc_one(nodes,"operation","cut");
    ft_str_eq(j_string(cut,"profileId"),m_cat("native-sketch-2-profile-",id),"selected cut profile");
    tc_fields(cut,"{\"depth\":10}");
    tc_expect(pc_find(nodes,j_string(divider,"id")),divider,"divider after extrusion");
    ui_key("Escape");
    ui_closed();
    ui_open(cut_path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let ref=geo_export(cut_path,tc_path(m_cat(stem,"-reference.stl")));
    ui_stl_pair(cut_path,ref,"[-80,80,-50,50,0,60]",volume);
    ui_copy(cut_path,ui_output(m_cat(stem,".pcad")));
    ui_copy(ui_suffix(cut_path,".stl"),ui_output(m_cat(stem,".stl")));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_projected_edge_face_and_snap_divider() {
    let projected_path=tc_path("Projected side outline.pcad");
    ui_copy(("tests/fixtures/extruded-rectangle.pcad"),projected_path);
    ui_open(projected_path,"selects a dimension",0);
    ui_key("2");
    ui_verify("Right view");
    ui_key("f");
    ui_verify("Click a face for the new sketch");
    ui_click(480,358);
    ui_verify("Sketch 2  |  Click two rectangle corners");
    let before=ui_save_data(projected_path);
    ui_key("u");
    ui_verify("Click a body edge guide to project it");
    ui_shot("projected-edge-guides.png");
    ui_click(680,358);
    ui_verify("Projected body edge");
    ui_key("Escape");
    ui_verify("Edge projection cancelled");
    let single=ui_save_data(projected_path);let nodes=tc_get(single,"cad/nodes");
    ft_eq(cg_j_count(nodes),cg_j_count(tc_get(before,"cad/nodes"))+1,"single edge added");
    let side=pc_find(nodes,"native-sketch-2");
    let link=tc_one(j_get(side,"relations"),"type","projected");
    ft_eq(cg_j_count(j_get(side,"relations")),1,"one relation");
    ft_ok(!j_get(link,"sourceFaceId"),"edge projection without full face");
    let line=pc_find(nodes,j_string(link,"entityId"));
    tc_fields(line,"{\"type\":\"sketchLine\",\"sketchId\":\"native-sketch-2\"}");
    ft_ok(ui_matches_line(line,ui_point(0,0),ui_point(100,0)),"projected endpoints");
    let edge=j_get(link,"sourceEdge");
    ft_ok(tc_pair_matches(j_get(edge,"a"),j_get(edge,"b"),tc_json("[80,-50,0]"),tc_json("[80,50,0]")),"source edge endpoints");
    tc_expect(j_get(edge,"via"),tc_json("[80,0,0]"),"edge midpoint");
    ft_ok(tc_pair_matches(tc_row(edge,"normals",0),tc_row(edge,"normals",1),tc_json("[1,0,0]"),tc_json("[0,0,-1]")),"face normals");
    ui_key("Control_L+z");
    ui_verify("|  Sketch  |  Sketch 2");
    tc_expect(ui_save_data(projected_path),before,"undo single projection");
    ui_key("Shift_L+u");
    ui_verify("Projected face edges");
    let created=ui_save_data(projected_path);let links=projected_boundary(created,60);
    ui_capture("projected-side-sketch.png",0,-1,0x6eada7);
    ui_click(576,20);
    ui_click(576,20);
    ui_click(715,55);
    ui_verify("Face edges already projected");
    tc_expect(ui_save_data(projected_path),created,"duplicate projection has no effect");
    let divider_path=tc_path("Projected divider.pcad");
    ui_copy(projected_path,divider_path);
    ui_key("o");
    ui_verify("|  cut");
    ui_key("e");
    ui_verify("Extruded");
    let original=ui_save_data(projected_path);
    tc_expect(projected_boundary(original,60),links,"boundary links after cut");
    let cut=tc_one(tc_get(original,"cad/nodes"),"operation","cut");
    tc_fields(cut,"{\"type\":\"extrude\",\"sketchId\":\"native-sketch-2\",\"profileId\":\"native-sketch-2-profile-1\",\"depth\":10}");
    ui_key("Escape");
    ui_closed();
    ui_open(projected_path,"selects a dimension",0);
    ui_key("F2");
    ui_verify("Set value");
    ui_type("74");
    ui_key("Return");
    ui_verify("Block  depth 74 mm");
    let reshaped=ui_save_data(projected_path);
    tc_expect(projected_boundary(reshaped,74),links,"boundary links after depth edit");
    tc_expect(pc_find(tc_get(reshaped,"cad/nodes"),j_string(cut,"id")),cut,"cut unchanged");
    ui_key("Control_L+z");
    ui_verify("Block  depth 60 mm");
    tc_expect(ui_save_data(projected_path),original,"undo resize");
    ui_key("Control_L+y");
    ui_verify("Block  depth 74 mm");
    tc_expect(ui_save_data(projected_path),reshaped,"redo resize");
    ui_key("Escape");
    ui_closed();
    ui_open(projected_path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let reference=tc_path("projected-side-cli.stl");
    geo_export(projected_path,reference);
    ui_stl_pair(projected_path,reference,"[-80,70,-50,50,0,74]",1110000);
    ui_copy(projected_path,ui_output("projected-side-outline.pcad"));
    ui_key("Escape");
    ui_closed();
    // Reopen a document with stale cached projection coordinates.
    let stale=tc_document(projected_path);
    let n=pc_first(tc_get(stale,"items/0/data/cad/nodes"));
    while n {
        if m_eq(j_string(n,"type"),"sketchLine") && m_eq(j_string(n,"sketchId"),"native-sketch-2") {
            if j_integer(j_get(n,"p0"),"y")==74 {tc_set(n,"p0/y",j_number(60));}
            if j_integer(j_get(n,"p1"),"y")==74 {tc_set(n,"p1/y",j_number(60));}
        }
        n=load64(n+24);
    }
    let cached=j_encode(stale);projected_path=tc_write(tc_path("Stale projected outline.pcad"),cached);
    ui_open(projected_path,"selects a dimension",0);
    tc_unchanged(projected_path,cached,m_len(cached));
    tc_expect(projected_boundary(ui_save_data(projected_path),74),links,"refresh stale edges on save");
    ui_key("Escape");
    ui_closed();

    // Both endpoints are three pixels off the edges and must snap.
    ui_open(divider_path,"Sketch 2  |  Click two rectangle corners",0);
    ui_key("l");
    ui_verify("Click the two endpoints");
    ui_click(620,355);
    ui_verify("Click the line endpoint");
    ui_click(620,121);
    ui_verify("Sketch edited");
    ui_save();
    let divider=ui_new_node(tc_get(created,"cad/nodes"),ui_nodes(divider_path));
    tc_fields(divider,"{\"type\":\"sketchLine\",\"sketchId\":\"native-sketch-2\",\"p0\":{\"x\":35,\"y\":0},\"p1\":{\"x\":35,\"y\":60}}");
    ui_key("Escape");
    ui_closed();
    projected_divider_cut(divider_path,divider,1,921000);
    projected_divider_cut(divider_path,divider,2,939000);
    return 0;
}
