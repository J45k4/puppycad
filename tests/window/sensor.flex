import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_fitted_connector_package_exports() {
    let path=tc_path("Fitted connector package.pcad");
    let original=tc_read(ui_cad("studio-fitted-package"));tc_write(path,original);
    ui_open(path,"PCAD design opened",1);
    ui_verify("  |  Assembly");
    ui_key("3");
    ui_verify("Top view");
    ui_shot("fitted-connector-package.png");
    ui_save();
    tc_unchanged(path,original,m_len(original));
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    ui_key("Control_L+Shift_L+e");
    ui_verify("Exported");
    let bodies=j_get(geo_package(ui_suffix(path,".3mf")),"bodies");
    ft_eq(cg_j_count(bodies),7,"seven fitted bodies");
    tc_one(bodies,"name","Controller board");tc_one(bodies,"name","Sensor board");
    let pkg=tc_one(bodies,"name","U1 on PCB");
    geo_bounds(pkg,"[11,14,18,20,7.1,8.1]",0);geo_volume(pkg,6000000,10);
    let step=ui_suffix(path,".step");let text=tc_read(step);
    ft_eq(tc_count(text,"=NEXT_ASSEMBLY_USAGE_OCCURRENCE("),7,"STEP occurrences");
    ft_str_has(text,"PRODUCT('pkg-part-91207448','Sensor terminal block'","STEP package identity");
    ui_copy(path,ui_output("fitted-connector-package.pcad"));
    ui_copy(step,ui_output("fitted-connector-package.step"));
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn sensor_doc(angle) {
    return tc_set(tc_load(tc_fixture("sensor-unit.pcad")),"assembly/mates/1/value",j_number(angle));
}

fn test_sensor_hinge_projection_and_cancel() {
    let path=tc_path("Sensor unit.pcad");
    ui_copy(tc_fixture("sensor-unit.pcad"),path);
    ui_open(path,"PCAD design opened",0);
    ui_key("KP_Add");ui_verify("46 deg");ui_key("Control_L+z");ui_verify("45 deg");
    ui_key("Control_L+y");ui_verify("46 deg");ui_save();
    ui_key("Escape");
    ui_closed();
    tc_expect(tc_document(path),sensor_doc(46),"only the hinge changed");
    ui_open(path,"PCAD design opened",0);
    ui_verify("46 deg");
    ui_pointer(150,110);ui_sync(120);ui_capture("sensor-orthographic.png",0,-1,0x4c5a61);
    let original=tc_image_read(ui_output("sensor-orthographic.png"));
    ui_click(880,20);
    ui_verify("Perspective");
    image_free(ui_await_view(original,0,960,"sensor-unit.png"));
    ui_key("o");
    ui_verify("Orthographic");
    image_free(ui_await_view(original,1,960,0));
    ui_click(470,305);
    ui_verify("Selected Enclosure lid");
    ui_drag_begin(1,470,305);ui_pointer(481,283);ui_sync(130);ui_verify("Dragging hinge");ui_key("Escape");ui_drag_end(1);
    ui_verify("Drag cancelled");
    ui_click(150,110);
    image_free(ui_await_view(original,1,960,0));image_free(original);
    ui_key("3");
    ui_verify("Top view");
    ui_click(465,335);
    ui_verify("Selected Enclosure lid");
    ui_key("1");ui_verify("Front view");ui_key("2");ui_verify("Right view");
    ui_key("0");ui_verify("Isometric view");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_sensor_step_export_and_fixed_lid() {
    let path=tc_write(tc_path("Sensor export.pcad"),j_encode(sensor_doc(46)));
    ui_open(path,"PCAD design opened",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    ui_click(858,55);ui_verify("Sensor export.step");
    let step=tc_read(ui_suffix(path,".step"));
    ft_eq(tc_count(step,"=NEXT_ASSEMBLY_USAGE_OCCURRENCE("),6,"six occurrences");
    ft_eq(tc_count(step,"=FACETED_BREP("),5,"five distinct B-reps");
    ui_key("Control_L+Shift_L+e");ui_verify("Sensor export-2.step");
    ft_ok(tc_files_same(ui_suffix(path,".step"),ui_suffix(path,"-2.step")),"repeated STEP export");
    ui_shot("sensor-step-export.png");
    let parts=j_get(geo_package(ui_suffix(path,".3mf")),"bodies");
    ft_eq(cg_j_count(parts),6,"six sensor bodies");
    tc_one(parts,"name","Enclosure base");tc_one(parts,"name","Controller board");
    tc_one(parts,"name","Sensor board");tc_one(parts,"name","Controller mounting support");
    tc_one(parts,"name","Sensor mounting support");
    geo_bounds(tc_one(parts,"name","Enclosure lid"),"[0,102,-1.43868,29.175636,13,44.601596]",0);
    ui_click(470,305);
    ui_verify("Selected Enclosure lid");
    ui_drag_begin(1,470,305);ui_pointer(481,283);ui_sync(130);ui_verify("Dragging hinge");ui_key("Escape");ui_drag_end(1);
    ui_verify("Drag cancelled");
    ui_drag(1,470,305,481,283);
    ui_verify("Hinge moved");
    ui_key("Control_L+z");
    ui_verify("46 deg");
    ui_clicks(470,305,3,1);
    ui_verify("Fix Enclosure lid");
    ui_key("Escape");
    ui_verify("Menu dismissed");
    ui_clicks(470,305,3,1);
    ui_verify("Fix Enclosure lid");
    let deadline=ft_proc_now_ms()+3000;let color=0;
    while ft_proc_now_ms()<deadline && color!=0x243539 {
        color=ui_pixel(0,550,312);
        if color!=0x243539 {tc_wait(50);}
    }
    ft_eq(color,0x243539,"fix menu over the lid");ui_shot("occurrence-menu.png");
    ui_click(493,317);
    ui_verify("Edited");
    ui_key("KP_Add");
    ui_verify("47 deg");
    ui_save();
    ui_pin(tc_document(path),"lid");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"PCAD design opened",0);
    ui_verify("47 deg");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    tc_expect(j_get(geo_package(ui_suffix(path,"-2.3mf")),"bodies"),parts,"fixed lid retains its pose");
    ui_clicks(470,305,3,1);
    ui_verify("Unfix Enclosure lid");
    ui_click(493,317);
    ui_verify("Edited");
    ui_save();
    ft_ok(!tc_get(tc_document(path),"assembly/fixed_instances"),"unfixed the lid");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"PCAD design opened",0);
    ui_clicks(470,305,3,1);
    ui_verify("Fix Enclosure lid");
    ui_key("Escape");
    ui_verify("Menu dismissed");
    ui_key("Escape");
    ui_closed();
    return 0;
}
