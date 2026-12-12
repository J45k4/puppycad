import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn chamfer_doc(fixture,id,note) {
    let doc=tc_load(ui_cad(fixture));
    if id {ui_only_item(doc,pc_find(j_get(doc,"items"),id));}
    let bevel=tc_find(ui_item_nodes(doc,0),"type","chamfer");
    if note {tc_set(bevel,"notes",cg_j_text(j_object(),"keep",note));}
    return doc;
}

fn chamfer_change(path,doc,values) {
    let nodes=ui_item_nodes(doc,0);
    tc_update(tc_find(nodes,"type","chamfer"),values);
    tc_expect(ui_nodes(path),nodes,"only bevel dimensions changed");
    return 0;
}

fn test_legacy_chamfer_inherited_distance_and_invalid_input() {
    let path=tc_path("Legacy bevel.pcad");
    let doc=chamfer_doc("typescript-chamfer",0,0);
    let bevel=tc_find(ui_item_nodes(doc,0),"type","chamfer");
    tc_set(bevel,"labelData",tc_json("{\"note\":\"Preserve the original selector\"}"));
    tc_write(path,j_encode(doc));
    ui_copy(path,ui_output("legacy-chamfer-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_click(101,316);
    ui_verify("Unequal chamfer  d1 2 mm");
    ui_key("F2");
    ui_verify("Set value");
    ui_type("4");
    ui_key("Return");
    ui_verify("Unequal chamfer  d1 4 mm");
    ui_key("Tab");
    ui_verify("Unequal chamfer  d2 3 mm");
    ui_key("F2");
    ui_type("1");
    ui_key("Return");
    ui_verify("Unequal chamfer  d2 1 mm");
    ui_key("Control_L+z");
    ui_verify("Unequal chamfer  d2 3 mm");
    ui_key("Control_L+y");
    ui_verify("Unequal chamfer  d2 1 mm");
    ui_key("F2");
    ui_type("-1");
    ui_key("Return");
    ui_verify("Chamfer distances must be positive");
    ui_key("Escape");
    ui_verify("Edit cancelled");
    ui_key("F2");
    ui_type("0");
    ui_key("Return");
    ui_verify("Unequal chamfer  d2 4 mm");
    ui_save();
    ft_ok(!j_get(pc_find(ui_nodes(path),j_string(bevel,"id")),"d2"),"zero removes inherited second dimension");
    ui_key("F2");
    ui_type("0");
    ui_key("Return");
    ui_verify("Value unchanged");
    ui_key("Control_L+z");
    ui_verify("Unequal chamfer  d2 1 mm");
    ui_save();
    chamfer_change(path,doc,"{\"d1\":4,\"d2\":1}");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",1);
    ui_click(101,316);
    ui_verify("Unequal chamfer  d1 4 mm");
    ui_shot("legacy-chamfer.png");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    ui_check_stl(stl,"[0,20,0,10,-20,0]",3960000000,10000);
    ui_vertices(stl,"[[0,6,0],[0,10,-1],[20,6,0],[20,10,-1]]",100);
    ui_copy(path,ui_output("legacy-chamfer-edited.pcad"));
    ui_copy(stl,ui_output("legacy-chamfer.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_rotated_chamfer_preserves_edge_reference() {
    let path=tc_path("Rotated chamfer.pcad");
    let doc=chamfer_doc("typescript-convex-chamfers","rotated-rectangle","original TS edge reference");
    tc_write(path,j_encode(doc));
    ui_copy(path,ui_output("rotated-chamfer-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_click(101,316);
    ui_verify("Unequal chamfer  d1 2 mm");
    ui_key("F2");
    ui_type("4");
    ui_key("Return");
    ui_verify("Unequal chamfer  d1 4 mm");
    ui_key("Tab");
    ui_verify("Unequal chamfer  d2 3 mm");
    ui_key("F2");
    ui_type("1");
    ui_key("Return");
    ui_verify("Unequal chamfer  d2 1 mm");
    ui_key("Control_L+z");
    ui_verify("Unequal chamfer  d2 3 mm");
    ui_key("Control_L+y");
    ui_verify("Unequal chamfer  d2 1 mm");
    ui_save();
    chamfer_change(path,doc,"{\"d1\":4,\"d2\":1}");
    ui_copy(path,ui_output("rotated-chamfer-edited.pcad"));
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",1);
    ui_click(101,316);
    ui_verify("Unequal chamfer  d1 4 mm");
    ui_click(735,451);
    ui_key("4");
    ui_verify("Back view");
    ui_key("Up");
    ui_key("Up");
    ui_shot("rotated-chamfer.png");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    ui_check_stl(stl,0,3312000000,1000);
    ui_vertices(stl,"[[-7.892305,-1.937822,6],[12.892305,10.062178,6],[-7.392305,-2.803848,10],[13.392305,9.196152,10]]",10);
    ui_copy(stl,ui_output("rotated-chamfer.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_attached_face_chamfer_preserves_ids() {
    let path=tc_path("Face chamfer.pcad");
    let doc=chamfer_doc("typescript-face-chamfers","top-cap","original face and edge IDs");
    tc_write(path,j_encode(doc));
    ui_copy(path,ui_output("face-chamfer-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_click(101,368);
    ui_verify("Attached bevel  d1 2 mm");
    ui_key("F2");
    ui_type("4");
    ui_key("Return");
    ui_verify("Attached bevel  d1 4 mm");
    ui_key("Tab");
    ui_verify("Attached bevel  d2 3 mm");
    ui_key("F2");
    ui_type("1");
    ui_key("Return");
    ui_verify("Attached bevel  d2 1 mm");
    ui_save();
    chamfer_change(path,doc,"{\"d1\":4,\"d2\":1}");
    ui_copy(path,ui_output("face-chamfer-edited.pcad"));
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",1);
    ui_click(101,368);
    ui_verify("Attached bevel  d1 4 mm");
    ui_shot("face-chamfer.png");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    ui_check_stl(stl,"[0,20,0,20,0,14]",3240000000,1000);
    ui_vertices(stl,"[[4,5,10],[16,5,10],[4,6,14],[16,6,14]]",10);
    ui_copy(stl,ui_output("face-chamfer.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn check_sampled_change(path,initial,patch) {
    let source=tc_load(initial);let saved=tc_document(path);
    tc_set(source,"revision",tc_copy(j_get(saved,"revision")));
    tc_update(pc_find(ui_item_nodes(source,0),"bevel"),patch);
    tc_expect(saved,source,"preserved sampled geometry and metadata");return 0;
}

fn test_sampled_aperture_chamfer() {
    let path=tc_path("Sampled aperture chamfer.pcad");
    let initial=ui_cad("typescript-sampled-aperture-chamfer");ui_copy(initial,path);
    ui_copy(path,ui_output("sampled-aperture-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_click(101,316);
    ui_verify("Saved outer edge bevel  d1 0.5 mm");
    ui_number("0.75");
    ui_verify("Saved outer edge bevel  d1 0.75 mm");
    ui_key("Tab");
    ui_verify("Saved outer edge bevel  d2 0.75 mm");
    ui_number("1.25");
    ui_verify("Saved outer edge bevel  d2 1.25 mm");
    ui_key("Control_L+z");
    ui_verify("Saved outer edge bevel  d2 0.75 mm");
    ui_key("Control_L+y");
    ui_verify("Saved outer edge bevel  d2 1.25 mm");
    ui_save();
    check_sampled_change(path,initial,"{\"d1\":0.75,\"d2\":1.25}");
    ui_copy(path,ui_output("sampled-aperture-edited.pcad"));
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",1);
    ui_click(101,316);
    ui_verify("Saved outer edge bevel  d1 0.75 mm");
    ui_shot("sampled-aperture.png");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,"[0,24,0,8,-16,0]",2985661458,100);
    ui_copy(stl,ui_output("sampled-aperture-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_sampled_inner_rim_chamfer() {
    let path=tc_path("Sampled inner chamfer.pcad");
    let initial=ui_cad("typescript-sampled-inner-chamfer");ui_copy(initial,path);
    ui_copy(path,ui_output("sampled-inner-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_click(101,316);
    ui_verify("Saved inner rim bevel  d1 0.15 mm");
    ui_number("0.2");
    ui_verify("Saved inner rim bevel  d1 0.2 mm");
    ui_key("Tab");
    ui_verify("Saved inner rim bevel  d2 0.25 mm");
    ui_number("0.3");
    ui_verify("Saved inner rim bevel  d2 0.3 mm");
    ui_key("Control_L+z");
    ui_verify("Saved inner rim bevel  d2 0.25 mm");
    ui_key("Control_L+y");
    ui_verify("Saved inner rim bevel  d2 0.3 mm");
    ui_save();
    check_sampled_change(path,initial,"{\"d1\":0.2,\"d2\":0.3}");
    ui_copy(path,ui_output("sampled-inner-edited.pcad"));
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",1);
    ui_click(101,316);
    ui_verify("Saved inner rim bevel  d1 0.2 mm");
    ui_shot("sampled-inner.png");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,0,1477697502,100);
    ui_copy(stl,ui_output("sampled-inner-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn edit_line_chamfer(path,doc) {
    ui_open(path,"selects a dimension",1);ui_click(101,316);
    ui_verify("Line bevel  d1 2 mm");
    ui_key("F2");
    ui_type("4");
    ui_key("Return");
    ui_verify("Line bevel  d1 4 mm");
    ui_key("Tab");
    ui_verify("Line bevel  d2 3 mm");
    ui_key("F2");
    ui_type("1");
    ui_key("Return");
    ui_verify("Line bevel  d2 1 mm");
    ui_key("Control_L+z");
    ui_verify("Line bevel  d2 3 mm");
    ui_key("Control_L+y");
    ui_verify("Line bevel  d2 1 mm");
    ui_save();
    chamfer_change(path,doc,"{\"d1\":4,\"d2\":1}");
    ui_key("Escape");ui_closed();
    ui_open(path,"selects a dimension",1);ui_click(101,316);return ui_verify("Line bevel  d1 4 mm");
}

fn test_ordered_line_chamfer() {
    let doc=chamfer_doc("typescript-line-chamfers","ordered-square","original line and edge order");
    let path=ui_legacy_path(doc,"line-chamfer");
    edit_line_chamfer(path,doc);ui_edited(path,"line-chamfer");
    ui_key("1");
    ui_verify("Front view");
    ui_shot("line-chamfer.png");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    ui_check_stl(stl,"[0,20,0,20,0,10]",3960000000,1000);
    ui_vertices(stl,"[[20,0,6],[20,20,6],[19,0,10],[19,20,10]]",10);
    ui_copy(stl,ui_output("line-chamfer.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_concave_chamfer_preserves_notch() {
    let doc=chamfer_doc("typescript-concave-chamfers","outer-top-rim","saved L-profile selector");
    let path=ui_legacy_path(doc,"concave-chamfer");
    edit_line_chamfer(path,doc);ui_edited(path,"concave-chamfer");
    ui_key("5");
    ui_verify("Left view");
    ui_click(735,451);
    ui_key("Up"); ui_key("Up"); ui_key("Left"); ui_key("Left");
    ui_shot("concave-chamfer.png");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    ui_check_stl(stl,"[0,20,0,20,0,10]",2750000000,1000);
    ui_vertices(stl,"[[0,0,6],[0,20,6],[1,0,10],[1,20,10],[9,9,0],[9,9,10]]",10);
    ui_copy(stl,ui_output("concave-chamfer.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn aperture(fixture,item,artifact,y,bounds,volume,vertices) {
    let doc=chamfer_doc(fixture,item,"saved clockwise aperture selector");
    let bevel=tc_find(ui_item_nodes(doc,0),"type","chamfer");
    let name=j_string(bevel,"name");let path=ui_legacy_path(doc,artifact);
    ui_open(path,"selects a dimension",1);ui_click(101,y);
    ui_verify(m_cat(name,"  d1 0.5 mm"));ui_number("0.75");ui_verify(m_cat(name,"  d1 0.75 mm"));
    ui_key("Tab");ui_verify(m_cat(name,"  d2 1.25 mm"));ui_number("1.1");ui_verify(m_cat(name,"  d2 1.1 mm"));
    ui_key("Control_L+z");ui_verify(m_cat(name,"  d2 1.25 mm"));
    ui_key("Control_L+y");ui_verify(m_cat(name,"  d2 1.1 mm"));ui_save();
    chamfer_change(path,doc,"{\"d1\":0.75,\"d2\":1.1}");ui_edited(path,artifact);
    ui_key("Escape");ui_closed();
    ui_open(path,"selects a dimension",1);ui_click(101,y);ui_verify(m_cat(name,"  d1 0.75 mm"));
    ui_key("3");ui_verify("Top view");ui_click(735,451);ui_repeat("Down",3);ui_repeat("Left",2);
    ui_shot(m_cat(artifact,".png"));ui_key("Control_L+e");ui_verify("Exported");
    let stl=ui_suffix(path,".stl");ui_check_stl(stl,bounds,volume,3000);ui_vertices(stl,vertices,100);
    ui_copy(stl,ui_output(m_cat(artifact,".stl")));ui_key("Escape");return ui_closed();
}

fn test_hole_chamfer() {
    return aperture("typescript-hole-chamfers","circular-aperture-rim","hole-chamfer",316,"[0,20,0,20,0,10]",3484173166,
        "[[5.847759,9.234633,9.25],[5.414214,8.585786,9.25],[14.363906,20,10],[0,20,1.856942]]");
}

fn test_multiple_aperture_chamfer() {
    return aperture("typescript-multiple-apertures","mixed-direct-apertures","multiple-aperture-chamfer",316,"[0,20,0,20,0,10]",3437651029,
        "[[10.427106,14.400705,9.25],[6.745087,12.83778,9.25],[20,17.269161,10],[20,20,8.286079]]");
}

fn test_traced_aperture_chamfer() {
    return aperture("typescript-traced-apertures","mixed-traced-apertures","traced-aperture-chamfer",316,"[0,20,0,20,0,10]",2169047976,
        "[[6.5,14.1,9.25],[7.25,17.6,9.25],[6.639314,20,10],[20,20,1.092652]]");
}

fn test_pierced_support_chamfer() {
    return aperture("typescript-pierced-support-chamfers","pierced-aperture-side","pierced-support-chamfer",368,"[0,30,0,24,0,6]",3889030757,
        "[[22,13.25,1],[22,12.5,2.1],[18,12.5,2.1],[18,13.25,1]]");
}
