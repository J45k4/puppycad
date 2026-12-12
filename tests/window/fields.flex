import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_filter_feature_fields_and_edit_height() {
    let path=tc_path("Feature fields.pcad");
    let fixture=tc_fixture("feature-tree.pcad");ui_copy(fixture,path);
    ui_open(path,"selects a dimension",0);
    ui_key("t");
    ui_search(75,0);
    ui_type("height");
    ui_click(90,193);
    ui_verify("Extrusion 2  height 50 mm");
    ui_key("F2");
    ui_verify("Set value");
    ui_type("51.75");
    ui_key("Home");
    ui_key("Right");
    ui_key("Delete");
    ui_key("2");
    ui_key("Return");
    ui_verify("height 52.75 mm");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let original=ui_nodes(fixture);let after=ui_nodes(path);let node=pc_first(original);
    ft_eq(cg_j_count(after),cg_j_count(original),"same node count");
    while node {
        let id=j_string(node,"id");
        let edited=m_eq(id,"native-sketch-2") || m_eq(id,"native-entity-1-2");
        ft_eq(!tc_equal(node,pc_find(after,id)),edited,id);node=load64(node+24);
    }
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref=tc_path("height-reference.3mf");
    geo_export(path,ref);
    tc_expect(geo_package(ui_suffix(path,".3mf")),geo_package(ref),"exact height export");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_edit_exact_hinge_angle() {
    let path=tc_path("Exact hinge.pcad");
    let fixture=tc_fixture("sensor-unit.pcad");ui_copy(fixture,path);
    ui_open(path,"PCAD design opened",0);
    ui_key("F2");
    ui_verify("Set value");
    ui_type("91");
    ui_key("Return");
    ui_verify("travel limits");
    ui_key("Control_L+a");
    ui_type("41.375");
    ui_key("Return");
    ui_verify("41.375 deg");
    ui_key("Control_L+z");
    ui_verify("45 deg");
    ui_key("Control_L+y");
    ui_verify("41.375 deg");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let expected=tc_set(tc_load(fixture),"assembly/mates/1/value",tc_json("41.375"));
    tc_expect(tc_document(path),expected,"only hinge angle changed");
    ui_open(path,"PCAD design opened",0);
    ui_verify("41.375 deg");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    ft_eq(cg_j_count(j_get(geo_package(ui_suffix(path,".3mf")),"bodies")),6,"six sensor bodies");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_edit_exact_elbow_angle() {
    let path=tc_path("Exact elbow.pcad");
    tc_write(path,j_encode(ui_arm()));
    ui_open(path,"Assembly opened",0);
    ui_key("F2");
    ui_verify("Set value");
    ui_type("-15.125");
    ui_key("Return");
    ui_verify("-15.125 deg");
    ui_save();
    ui_key("Escape");
    ui_closed();
    tc_expect(tc_get(ui_assembly(path),"actuators/0/homeDeg"),tc_json("-15.125"),"negative home angle");
    ui_open(path,"Assembly opened",0);
    ui_verify("-15.125 deg");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref=tc_path("elbow-reference.3mf");
    geo_export(path,ref);
    geo_compare_packages(ui_suffix(path,".3mf"),ref);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_support_occurrence_fix_and_unfix() {
    let path=tc_path("Support chooser.pcad");
    let sensor=tc_fixture("sensor-unit.pcad");ui_copy(sensor,path);
    ui_open(path,"PCAD design opened",0);
    ui_clicks(150,110,3,1);
    ui_verify("Fit view");
    ui_key("Return");
    ui_verify("View fitted");
    ui_key("t");
    ui_search(75,0);
    ui_type("post");
    ui_clicks(75,249,1,2);
    ui_verify("Occurrence post-a");
    ui_key("Right");
    ui_verify("Occurrence post-b");
    ui_shot("part-occurrence-chooser.png");
    ui_key("Return");
    ui_verify("Isolated Sensor mounting support");
    ui_key("Shift_L+F10");
    ui_verify("Fix Sensor mounting support");
    ui_key("End");
    ui_key("Return");
    ui_verify("View fitted");
    ui_key("Menu");
    ui_verify("Fix Sensor mounting support");
    ui_key("Down");
    ui_key("Home");
    ui_key("space");
    ui_verify("Edited");
    ui_save();
    let expected=tc_load(sensor);let saved=tc_document(path);
    let pins=tc_drop(j_get(saved,"assembly"),"fixed_instances");
    ft_eq(cg_j_count(pins),1,"only the second occurrence pinned");
    ft_ok(j_get(pins,"post-b"),"post-b pinned");tc_expect(saved,expected,"only fixed instances changed");
    ui_key("Shift_L+F10");
    ui_verify("Unfix Sensor mounting support");
    ui_key("Tab");
    ui_verify("Menu dismissed");
    ui_key("Shift_L+F10");
    ui_verify("Unfix Sensor mounting support");
    ui_key("Return");
    ui_verify("Edited");
    ui_save();
    tc_expect(tc_document(path),expected,"unfix restored original assembly");
    ui_key("F11");
    ui_verify("Showing all parts");
    ui_search(260,0);
    ui_type("controller-pcb");
    ui_clicks(75,165,1,2);
    ui_verify("Isolated Controller board");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_arm_chooser_does_not_change_file() {
    let path=tc_path("Arm chooser.pcad");
    let original=j_encode(ui_arm());tc_write(path,original);
    ui_open(path,"Assembly opened",0);
    ui_key("t");
    ui_search(75,0);
    ui_type("part-arm");
    ui_click(75,165);
    ui_verify("Occurrence arm-1");
    ui_click(157,617);
    ui_verify("Occurrence arm-2");
    ui_click(55,617);
    ui_verify("Isolated Forearm");
    ui_key("F11");
    ui_verify("Showing all parts");
    ui_key("Escape");
    ui_closed();
    tc_unchanged(path,original,m_len(original));return 0;
}
