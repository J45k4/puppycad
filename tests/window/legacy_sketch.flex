import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_editable_legacy_profile() {
    let path=tc_path("Legacy editable sketch.pcad");
    let fixture=ui_legacy("editable-sketch");ui_copy(fixture,path);
    ui_copy(path,ui_output("legacy-sketch-input.pcad"));
    ui_open(path,"selects a dimension",1);
    ui_click(94,212);
    ui_verify("Editing Editable profile");
    ui_capture("legacy-sketch-open.png",1,-1,0x77a382);
    ui_key("F8");
    ui_verify("plate/sketch/0/0   20 mm   DOF");
    ui_number("4");
    ui_verify("Sketch edit changes a profile used by plate");
    ui_key("Escape");
    ft_ok(tc_files_same(path,fixture),"invalid profile edit untouched");
    ui_number("24");
    ui_verify("Edited");
    ui_key("Control_L+z");
    ui_verify("plate/sketch/0/0   20 mm   DOF");
    ui_key("Control_L+y");
    ui_verify("plate/sketch/0/0   24 mm   DOF");
    ui_save();
    let original=ui_data(fixture);let saved=ui_data(path);
    let before=tc_row(original,"features",0);let sketch=ui_legacy_sketch(original,saved);
    tc_expect(j_get(sketch,"target"),j_get(before,"target"),"profile target");
    tc_expect(ui_ids(j_get(sketch,"entities")),ui_ids(j_get(before,"entities")),"entity ids");
    let relations=tc_copy(j_get(before,"relations"));cg_j_int(pc_find(relations,"width-drive"),"value",24);
    tc_expect(j_get(sketch,"relations"),relations,"updated width");
    tc_expect(j_get(sketch,"profiles"),j_get(before,"profiles"),"profiles unchanged");
    tc_expect(j_get(sketch,"loops"),j_get(before,"loops"),"loops unchanged");
    let point=pc_first(j_get(sketch,"vertices"));let right= -1000000000;
    while point {let x=tc_num(j_get(point,"x"));if x>right {right=x;}point=load64(point+24);}
    ft_le(cg_abs(right-14000000),2,"maximum x at 14 mm");
    let part_link=0;
    ui_copy(path,ui_output("legacy-sketch-edited.pcad"));
    part_link=ui_link("legacy-sketch-edited.png",1,0);
    ui_click(part_link,20);
    ui_verify("Part workspace");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",1);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let stl=ui_suffix(path,".stl");
    ui_check_stl(stl,"[-10,14,-6,6,0,8]",2206033040,2000);
    ui_copy(stl,ui_output("legacy-sketch-edited.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn legacy_primitive(index,kind,sketch_y,fields,samples,volume) {
    let name=m_cat("legacy-direct-",kind);let doc=ui_legacy_item("direct-primitives",index);
    let path=ui_legacy_path(doc,name);
    ui_open(path,"selects a dimension",1);
    if m_eq(kind,"ellipse") {
        ui_click(91,sketch_y);
        ui_verify("Editing body");
        ui_key("F8");
        ui_verify("body/sketch/0   Width 24.5 mm");
        ui_key("Tab");
        ui_verify("body/sketch/0   Height 13.75 mm");
        ui_number("16.125 mm");
        ui_verify("Edited");
        ui_key("Control_L+z");
        ui_verify("body/sketch/0   Height 13.75 mm");
        ui_key("Control_L+y");
        ui_verify("body/sketch/0   Height 16.125 mm");
        ui_key("Escape");
    }else {
        ui_click(26,sketch_y);
        ui_click(99,(sketch_y+26));
        ui_key("Return");
        ui_verify("Set value");
        if m_eq(kind,"capsule") {ui_type("8.125");}else {ui_type("9");}
        ui_key("Return");
        ui_verify("Profile updated");
        if m_eq(kind,"polygon") {
            ui_key("F8");
            ui_verify("body/sketch/0   Radius 6.5 mm");
            ui_number("8.5 mm");
            ui_verify("Edited");
            ui_key("Tab");
            ui_verify("body/sketch/0   Rotation 13.25 deg");
            ui_number("-23.125 deg");
            ui_verify("Edited");
            ui_key("Escape");
        }
    }
    ui_key("F3");ui_shot(m_cat(name,".png"));ui_save();
    let original=tc_get(doc,"items/0/data");let old=tc_row(original,"features",0);
    let edited=ui_legacy_sketch(original,ui_data(path));
    let entities=tc_copy(j_get(old,"entities"));tc_update(pc_first(entities),fields);
    tc_expect(j_get(edited,"entities"),entities,kind);
    tc_expect(j_get(edited,"target"),j_get(old,"target"),"target preserved");
    tc_expect(j_get(edited,"profiles"),j_get(old,"profiles"),"profiles preserved");
    ft_eq(cg_j_count(j_get(edited,"vertices")),samples,"vertex samples");
    return ui_legacy_export(path,name,volume);
}

fn test_edit_direct_primitives() {
    legacy_primitive(0,"ellipse",238,"{\"height\":16.125}",31,2483290394);
    legacy_primitive(1,"capsule",212,"{\"width\":8.125}",16,1676913089);
    legacy_primitive(2,"polygon",212,"{\"sides\":9,\"radius\":8.5,\"rotation\":-23.125}",9,1671890573);
    return 0;
}

fn test_polygon_face_protection() {
    let path=tc_path("Protected polygon face.pcad");
    let initial=j_encode(ui_legacy_item("direct-primitives",4));tc_write(path,initial);
    ui_open(path,"selects a dimension",1);
    ui_click(26,238);
    ui_click(99,264);
    ui_key("Return");
    ui_verify("Set value");
    ui_type("9");
    ui_key("Return");
    ui_verify("Sketch edit changes a face used by boss/sketch");
    ui_key("Escape");
    ui_save();
    tc_unchanged(path,initial,m_len(initial));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_sketch_without_solid() {
    let path=tc_path("Legacy sketch only.pcad");
    let fixture=ui_legacy("sketch-only");ui_copy(fixture,path);
    ui_open(path,"Click two rectangle corners",0);
    ui_key("Shift_L+period");
    ui_verify("Click to place a construction point");
    ui_click(635,411);
    ui_verify("Point added");
    ui_save();
    let before=tc_row(ui_data(fixture),"features",0);let saved=ui_data(path);
    ft_ok(!j_get(saved,"cad"),"legacy sketch only");ft_eq(cg_j_count(j_get(saved,"features")),1,"one sketch");
    let sketch=tc_row(saved,"features",0);let entities=j_get(sketch,"entities");
    tc_expect(j_get(sketch,"profiles"),j_get(before,"profiles"),"same profiles");
    let added=tc_remove(entities,tc_at(entities,cg_j_count(entities)-1));
    tc_fields(added,"{\"id\":\"native-entity-1\",\"type\":\"point\",\"construction\":true}");
    tc_expect(entities,j_get(before,"entities"),"old entities unchanged");
    ui_key("Escape");
    ui_closed();
    return 0;
}
