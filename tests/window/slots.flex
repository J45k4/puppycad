import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn slot_face(after) {
    ft_str_eq(j_value(tc_get(after,"features/2/target/face/faceId")),"slot-solid-face-18","boss remains attached");
    return 0;
}

fn test_drag_driven_slot() {
    let capsule_path=tc_path("Slot with an attached boss.pcad");
    let doc=ui_legacy_item("capsule-edit",0);tc_write(capsule_path,j_encode(doc));
    ui_copy(capsule_path,ui_output("legacy-driven-slot-input.pcad"));
    ui_open(capsule_path,"selects a dimension",1);
    ui_click(26,238);
    ui_click(94,264);
    ui_key("Return");
    ui_verify("Set value");
    ui_key("End");
    ui_type(" + 1.625 mm");
    ui_key("Return");
    ui_verify("Profile updated");
    ui_key("F3");
    ui_key("Home");
    ui_clicks(480,358,4,12);
    ui_key("j");
    ui_click(569,452);
    ui_verify("Drag a slot cap center");
    ui_cancel_drag(1,708,142,764,210,"Dragging slot cap center");
    ui_verify("Smooth drag cancelled");
    ui_drag(1,252,574,300,534);
    ui_verify("Capsule endpoint is fixed");
    ui_drag(1,708,142,764,210);
    ui_verify("Slot cap center moved");
    ui_key("Home");
    ui_shot("legacy-driven-slot.png");
    ui_key("Control_L+z");
    tc_expect(tc_get(ui_save_data(capsule_path),"features/0/entities/0/from"),tc_json("{\"x\":8.75,\"y\":4.25}"),"undo cap movement");
    ui_key("Control_L+y");
    let before=tc_get(doc,"items/0/data");let old=tc_row(before,"features",0);
    let after=ui_save_data(capsule_path);let slot=ui_legacy_sketch(before,after);
    ui_sketch_entity(slot,old,"{\"width\":8.125,\"from\":{\"x\":10.5,\"y\":2.125}}");
    let relations=tc_copy(j_get(old,"relations"));
    tc_update(tc_at(relations,0),"{\"value\":8.125,\"expression\":\"#stock + 1.625 mm\"}");
    tc_set(relations,"2/value",tc_json("19.631368"));
    tc_expect(j_get(slot,"relations"),relations,"expression and measured distance");
    slot_face(after);
    tc_expect(j_get(slot,"variables"),j_get(old,"variables"),"variables unchanged");
    ft_eq(cg_j_count(j_get(slot,"vertices")),16,"slot samples");
    ui_key("Escape");
    return ui_legacy_export(capsule_path,"legacy-driven-slot",1685042433);
}

fn test_slot_width_variable() {
    let path=tc_path("Slot width variable.pcad");
    let doc=ui_legacy_item("capsule-edit",0);tc_write(path,j_encode(doc));
    ui_copy(path,ui_output("legacy-slot-variable-input.pcad"));
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("slot/sketch/0   Width 6.5 mm   DOF 2");
    ui_key("F3");
    ui_verify("Edit name = expression");
    ui_type("stock = 8.125 mm");
    ui_key("Return");
    ui_verify("Variables updated");
    ui_key("Tab");
    ui_verify("slot/sketch/0   Width 8.125 mm   DOF 2");
    ui_key("r");
    ui_verify("Reference Width 8.125 mm");
    ui_key("F2");
    ui_verify("Reference slot width is measured");
    ui_key("Control_L+z");
    ui_verify("slot/sketch/0   Width 8.125 mm   DOF 2");
    ui_shot("legacy-slot-variable.png");
    ui_save();
    let before=tc_get(doc,"items/0/data");let old=tc_row(before,"features",0);
    let slot=ui_legacy_sketch(before,ui_data(path));
    ui_sketch_entity(slot,old,"{\"width\":8.125}");
    tc_expect(tc_row(slot,"relations",0),tc_update(tc_copy(tc_row(old,"relations",0)),"{\"value\":8.125}"),"driven width");
    tc_expect(j_get(slot,"variables"),tc_json("[{\"name\":\"stock\",\"kind\":\"length\",\"expression\":\"8.125 mm\"}]"),"variable expression");
    ui_key("Escape");
    return ui_legacy_export(path,"legacy-slot-variable",1684913089);
}

fn drag_span(fixed,sketch_y,variant,to,x_reference,volume) {
    let name=m_cat("legacy-slot-span-",variant);
    let doc=ui_legacy_item("capsule-span",fixed);let initial=j_encode(doc);
    let path=ui_legacy_path(doc,name);
    ui_open(path,"selects a dimension",1);
    ui_click(94,sketch_y);
    ui_verify("Editing slot");
    ui_key("F3");
    ui_key("F8");
    if fixed {ui_verify("slot/sketch/0   Width 4 mm   DOF 1");}
    else {ui_verify("slot/sketch/0   Width 4 mm   DOF 3");}
    ui_key("Escape");
    ui_key("Home");
    ui_key("j");
    ui_click(480,294);
    ui_verify("Drag a slot cap center");
    if fixed {
        ui_drag(1,640,358,515,102);
        ui_verify("Capsule endpoint conflicts with the driving center distance");
        ui_key("Control_L+s");
        ui_verify("Saved");
        tc_unchanged(path,initial,m_len(initial));
    }else {
        ui_cancel_drag(1,640,358,512,102,"Dragging slot cap center");ui_verify("Smooth drag cancelled");
    }
    // Move (10,0) to (6,8) at 32 pixels per mm.
    ui_drag(1,640,358,512,102);
    ui_verify("Slot cap center moved");
    ui_key("Control_L+z");
    ui_save();
    tc_unchanged(path,initial,m_len(initial));
    ui_key("Control_L+y");
    ui_key("Home");
    ui_shot(m_cat(name,".png"));
    let after=ui_save_data(path);let before=tc_get(doc,"items/0/data");let old=tc_row(before,"features",0);
    let slot=ui_legacy_sketch(before,after);
    ui_sketch_entity(slot,old,ft_p_cat3("{\"from\":{\"x\":6,\"y\":8},\"to\":",to,"}"));
    let relations=tc_copy(j_get(old,"relations"));let ref=pc_find(relations,"slot-x-reference");
    if ref {cg_j_set(ref,"value",tc_json(x_reference));}
    tc_expect(j_get(slot,"relations"),relations,"reference x distance");
    tc_expect(j_get(slot,"profiles"),j_get(old,"profiles"),"profiles unchanged");
    ft_eq(cg_j_count(j_get(slot,"vertices")),16,"slot samples");
    if fixed {slot_face(after);}
    return ui_legacy_export(path,name,volume);
}

fn test_drag_slot_preserves_driving_distance() {
    drag_span(0,212,"free","{\"x\":-1.808169,\"y\":1.752400}","-7.808169",417190003);
    drag_span(1,238,"fixed","{\"x\":0,\"y\":0}","-6",418689945);
    return 0;
}

fn edit_span(fixed,name,from_x,to_x,volume) {
    let doc=ui_legacy_item("capsule-span",fixed);let path=ui_legacy_path(doc,name);
    ui_open(path,"selects a dimension",0);
    ui_key("F8");
    ui_verify("slot/sketch/0   Width 4 mm");
    ui_key("d");
    ui_verify("slot-span   Distance   10 mm");
    ui_number("#stock * 3 + 2 mm");
    ui_verify("Edited");
    ui_key("r");
    ui_verify("Reference Distance   14 mm");
    ui_key("F2");
    ui_verify("Reference distance is measured");
    ui_key("Control_L+z");
    ui_verify("slot-span   Distance   14 mm");
    ui_shot(m_cat(name,".png"));
    let before=tc_get(doc,"items/0/data");let old=tc_row(before,"features",0);
    let slot=ui_legacy_sketch(before,ui_save_data(path));
    let entities=tc_copy(j_get(old,"entities"));
    tc_set(entities,"0/from",ui_point(from_x,0));tc_set(entities,"0/to",ui_point(to_x,0));
    tc_expect(j_get(slot,"entities"),entities,"slot span endpoints");
    let drive=tc_update(tc_copy(tc_row(old,"relations",0)),"{\"value\":14,\"expression\":\"#stock * 3 + 2 mm\"}");
    tc_expect(tc_row(slot,"relations",0),drive,"driving expression");
    ui_key("Escape");
    return ui_legacy_export(path,name,volume);
}

fn test_edit_slot_span_expression() {
    edit_span(0,"slot-span-value-free",12,-2,545189960);
    edit_span(1,"slot-span-value-fixed",14,0,546689960);
    return 0;
}
