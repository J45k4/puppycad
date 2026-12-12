import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn spline_piece(nodes,id,coordinates) {
    let curve=tc_json("{\"type\":\"spline\",\"mode\":\"control\",\"closed\":false,\"construction\":true}");
    cg_j_text(curve,"id",id);
    let points=j_array();let pt=pc_first(tc_json(coordinates));
    while pt {
        let p=j_object();j_add(p,"x",tc_copy(tc_at(pt,0)));j_add(p,"y",tc_copy(tc_at(pt,1)));j_add(points,0,p);
        pt=load64(pt+24);
    }
    j_add(curve,"points",points);
    return tc_expect(j_get(pc_find(nodes,id),"spline"),curve,id);
}

fn dependent_spline(trim,name,left,right) {
    let fixture=ui_cad("spline-dependent-edit");
    let path=ui_copy(fixture,tc_path(m_cat(name,".pcad")));
    ui_copy(path,ui_output(m_cat(name,"-input.pcad")));let baseline=ui_baseline(path);
    ui_open(path,"selects a dimension",0);
    ui_key("F12");
    ui_verify("Editing Spline normals");
    ui_key("Home");
    ui_clicks(480,358,4,20);
    ui_clicks(480,358,5,14);
    if trim {ui_key("q");ui_click(255,315);ui_verify("Spline trimmed");}
    else {ui_key("Shift_L+x");ui_click(309,304);ui_verify("Spline split");}
    ui_key("Control_L+z");
    ui_save();
    ft_ok(tc_files_same(path,fixture),"undo restored input bytes");
    ui_key("Control_L+y");
    ui_save();
    ui_shot(m_cat(name,".png"));
    let before=ui_nodes(fixture);let after=ui_nodes(path);
    spline_piece(after,"spline-guide",left);spline_piece(after,"native-entity-1",right);
    let old=ui_relations(before);let current=ui_relations(after);
    let id=pc_first(tc_json("[\"normal-from-web\",\"contact-right\"]"));
    while id {
        let relation=tc_copy(pc_find(old,j_value(id)));cg_j_text(relation,"b","native-entity-1");
        tc_expect(pc_find(current,j_value(id)),relation,"relation reattached to second spline");
        id=load64(id+24);
    }
    tc_expect(j_get(pc_find(current,"fixed-source-last"),"anchor"),tc_json("{\"entityId\":\"native-entity-1\",\"point\":\"point3\"}"),"last point anchor");
    ui_same_nodes(before,after,"[\"follower-between\",\"follower-at-split\",\"follower-right\",\"normal-line\",\"normal-solid\"]");
    if trim {
        let removed=j_object();let r=pc_first(old);
        while r {
            if !pc_find(current,j_string(r,"id")) {cg_j_int(removed,j_string(r,"id"),1);}
            r=load64(r+24);
        }
        tc_expect(removed,tc_json("{\"contact-at-split\":1,\"contact-between\":1}"),"only trimmed contacts removed");
    }else {
        ui_same_nodes(old,current,"[\"contact-at-split\",\"contact-between\"]");
        tc_expect(pc_find(current,"native-spline-coincident-1"),tc_json("{\"id\":\"native-spline-coincident-1\",\"type\":\"coincident\",\"a\":{\"entityId\":\"spline-guide\",\"point\":\"point3\"},\"b\":{\"entityId\":\"native-entity-1\",\"point\":\"point0\"}}"),"split coincident endpoints");
    }
    ui_copy(path,ui_output(m_cat(name,"-cut.pcad")));
    if trim {ui_key("Escape");ui_verify("Curve edit cancelled");}
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("normal-line   5 mm");
    ui_number("8 mm");
    ui_verify("Edited");
    ui_save();
    let edited=ui_nodes(path);
    ui_same_nodes(after,edited,"[\"spline-guide\",\"native-entity-1\"]");
    ui_tweak_relation(after,edited,"normal-length","{\"value\":8,\"expression\":\"8 mm\"}");
    let line=pc_find(edited,"normal-line");let foot=j_get(line,"p0");
    ui_near(foot,24000000,9600000,40);ui_distance(foot,j_get(line,"p1"),8000000,40);
    ui_edited(path,name);
    ui_key("Escape");
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_same_stl(path,name,baseline);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_dependent_spline_split_and_trim() {
    dependent_spline(0,"dependent-spline-split","[[0,0],[5,10],[10,15],[15,15]]","[[15,15],[20,15],[25,10],[30,0]]");
    dependent_spline(1,"dependent-spline-trim","[[0,0],[2,4],[4,7.2],[6,9.6]]","[[18,14.4],[22,12.8],[26,8],[30,0]]");
    return 0;
}

fn spline_pair(index,name) {
    let doc=ui_cad_doc("spline-pair-contact",index);let initial=j_encode(doc);
    let path=ui_legacy_path(doc,name);let baseline=ui_baseline(path);
    ui_open(path,"selects a dimension",0);
    ui_key("F12");
    ui_verify("Editing Spline normals");
    if index {ui_key("F8");ui_verify("body-profile   Diameter 10 mm");}
    ui_key("Home");
    ui_clicks(480,358,4,24);
    ui_clicks(480,358,5,22);
    if !index {
        ui_key("j");
        ui_click(900,529);
        ui_verify("drag a source point");
        ui_drag(1,955,529,955,579);
        ui_verify("Conflicting or unsolved sketch constraint");
        ui_key("Control_L+s");
        ui_verify("Saved");
        tc_unchanged(path,initial,m_len(initial));
        ui_drag(1,955,529,955,526);ui_verify("Smooth point moved");
    }else {
        ui_cancel_drag(1,245,531,855,523,"Dragging sketch point");ui_verify("Drag cancelled");
        ui_drag(1,245,531,855,523);ui_verify("body-profile   Diameter 10 mm");
    }
    ui_key("Control_L+z");
    ui_save();
    tc_unchanged(path,initial,m_len(initial));
    ui_key("Control_L+y");
    ui_key("Home");
    ui_shot(m_cat(name,".png"));ui_save();
    let before=ui_item_nodes(doc,index);let after=ui_unchanged_items(doc,tc_document(path),index);
    tc_expect(ui_relations(after),ui_relations(before),"contacts preserved");
    ui_same_nodes(before,after,"[\"control-crossing\",\"normal-solid\"]");
    let center=ui_center(after,"crossing-marker");
    if !index {
        tc_expect(tc_get(pc_find(after,"fit-crossing"),"spline/points"),tc_json("[{\"x\":0,\"y\":0},{\"x\":90,\"y\":0.3}]"),"refitted source");
        ui_near(center,38571429,128571,2);
    }else {
        ui_same_nodes(before,after,"[\"fit-crossing\"]");
        ui_near(center,70980762,0,2);
    }
    ui_edited(path,name);if index {ui_key("Escape");}
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_same_stl(path,name,baseline);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_refit_and_choose_intersection_branch() {
    spline_pair(0,"spline-pair-refit");spline_pair(1,"spline-pair-branch");
    return 0;
}
