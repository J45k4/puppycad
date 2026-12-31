import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

// Each edit here follows a save. Wait for the history command to clear
// the previous "Saved" title before ui_save can match it again.
fn placement_history_save(chord) {
    ui_key(chord);
    let deadline=ft_proc_now_ms()+4500;
    while ft_p_has(ui_title(),"  |  Saved") && ft_proc_now_ms()<deadline {tc_wait(25);}
    ft_require(!ft_p_has(ui_title(),"  |  Saved"),m_cat("history command processed: ",chord));
    return ui_save();
}

fn placement_value(x,y,value) {
    ui_click(x,y);ui_verify("Set value");ui_type(value);ui_key("Return");
    if m_eq(value,"0") {
        ui_verify("scale must be nonzero");
        ui_key("Control_L+a");
        ui_type("-1.5");
        ui_key("Return");
    }
    return ui_verify("Edited");
}

fn test_translate_rotate_scale_and_export() {
    let path=tc_path("placed-plates.pcad");
    let fixture=ui_fixture("placed-plates.pcad");ui_copy(fixture,path);
    ui_open(path,"Assembly opened",0);
    ui_key("t");
    ui_click(70,193);
    ui_verify("Selected Tray");
    ui_click(235,543);
    placement_value(112,563,"-87.5");placement_value(244,592,"90");placement_value(178,621,"0");
    ui_save();
    let instances=j_get(ui_assembly(path),"instances");
    let expected=tc_json("{\"translation\":{\"x\":-87.5,\"y\":0,\"z\":0},\"rotation\":{\"x\":0,\"y\":0,\"z\":90},\"scale\":{\"x\":1,\"y\":-1.5,\"z\":1}}");
    tc_expect(tc_at(instances,0),tc_get(ui_assembly(fixture),"instances/0"),"stand unchanged");
    tc_expect(tc_get(instances,"1/transform"),expected,"tray placement");
    ui_shot("assembly-placement.png");
    placement_history_save("Control_L+z");
    tc_drop(expected,"scale");
    tc_expect(tc_get(ui_assembly(path),"instances/1/transform"),expected,"undo scale");
    placement_history_save("Control_L+y");
    tc_expect(j_get(ui_assembly(path),"instances"),instances,"redo scale");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Assembly opened",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref=tc_path("placed-cli.3mf");
    geo_export(path,ref);
    let actual=geo_package(ui_suffix(path,".3mf"));let reference=geo_package(ref);
    tc_expect(j_get(actual,"title"),j_get(reference,"title"),"assembly title");
    let bodies=j_get(actual,"bodies");let other=j_get(reference,"bodies");
    ft_require_eq(cg_j_count(bodies),2,"two exported instances");ft_require_eq(cg_j_count(other),2,"two reference instances");
    let i=0;
    while i<2 {
        let a=tc_at(bodies,i);let b=tc_at(other,i);
        tc_expect(j_get(a,"name"),j_get(b,"name"),"exported object name");
        tc_expect(j_get(a,"bounds"),j_get(b,"bounds"),"exported placement bounds");
        ft_eq(j_integer(a,"volume"),cg_abs(j_integer(b,"volume")),"export volume after reflection");
        i=i+1;
    }
    tc_fields(tc_at(bodies,0),"{\"name\":\"Stand\",\"volume\":16000000000}");
    tc_fields(tc_at(bodies,1),"{\"name\":\"Tray\",\"volume\":24000000000}");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_fastened_placement_moves_connected_parts() {
    let path=tc_path("fastened-placement.pcad");
    tc_write(path,j_encode(ui_arm()));
    ui_open(path,"Assembly opened",0);
    ui_key("t");
    ui_click(70,193);
    ui_verify("Selected Upper arm");
    ui_click(235,543);
    ui_click(112,563);
    ui_verify("Set value");
    ui_type("8");
    ui_key("Return");
    ui_verify("Mate solved to 0");
    ui_save();
    let fixed=ui_assembly(path);
    tc_expect(tc_get(fixed,"instances/1/transform/translation"),tc_json("{\"x\":0,\"y\":0,\"z\":10}"),"mate solved");
    ui_click(70,165);
    ui_verify("Selected Base");
    ui_click(235,543);
    ui_click(112,563);
    ui_verify("Set value");
    ui_type("12");
    ui_key("Return");
    ui_verify("Edited");
    ui_save();
    let shifted=ui_assembly(path);
    tc_expect(j_get(shifted,"mates"),j_get(fixed,"mates"),"mates preserved");
    tc_expect(j_get(shifted,"actuators"),j_get(fixed,"actuators"),"actuators preserved");
    let n=cg_j_count(j_get(fixed,"instances"));ft_eq(cg_j_count(j_get(shifted,"instances")),n,"same instances");
    let i=0;
    while i<n {
        let a=tc_get(tc_row(fixed,"instances",i),"transform/translation");
        let b=tc_get(tc_row(shifted,"instances",i),"transform/translation");
        ft_eq(tc_num(j_get(b,"x")),tc_num(j_get(a,"x"))+12000000,"X follows base");
        tc_expect(j_get(b,"y"),j_get(a,"y"),"Y unchanged");
        tc_expect(j_get(b,"z"),j_get(a,"z"),"Z unchanged");
        i=i+1;
    }
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn remove_occurrence(y,name) {
    ui_click(75,y);ui_verify(m_cat("Selected ",name));ui_key("Delete");return ui_verify("Removed instance");
}

fn test_drive_and_detach_elbow_then_rebuild() {
    let path=tc_path("inspected-elbow.pcad");
    let arm=ui_arm();let source=tc_data(arm);tc_drop(source,"actuators");tc_write(path,j_encode(arm));
    ui_open(path,"Assembly opened",0);
    ui_key("t");
    ui_click(72,221);
    ui_verify("Selected Forearm");
    ui_click(75,277);
    ui_verify("Selected mate   Elbow");
    ui_click(172,615);
    ui_verify("Set value");
    ui_type("0");
    ui_key("Return");
    ui_verify("Edited");
    ui_save();
    tc_expect(j_get(ui_assembly(path),"actuators"),tc_json("[{\"id\":\"servo-1\",\"type\":\"servo\",\"mateId\":\"mate-elbow\",\"exclude_from_bom\":true,\"homeDeg\":0,\"commandRange\":{\"minDeg\":-180,\"maxDeg\":180}}]"),"servo command range");
    ui_key("F2");
    ui_type("42");
    ui_key("Return");
    ui_verify("Edited");
    ui_save();
    let driven=ui_assembly(path);
    ui_length(tc_get(driven,"actuators/0/homeDeg"),42,0);
    ui_shot("assembly-mate-inspector.png");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Assembly opened",0);
    ui_key("t");
    ui_click(72,221);
    ui_verify("Selected Forearm");
    ui_click(75,277);
    ui_verify("Selected mate   Elbow");
    ui_key("Delete");
    ui_verify("Removed mate   mate-elbow");
    ui_save();
    let detached=ui_assembly(path);
    tc_expect(j_get(detached,"actuators"),j_array(),"dependent servo removed");
    ft_eq(cg_j_count(j_get(detached,"mates")),1,"one mate remains");
    tc_expect(tc_get(detached,"mates/0"),tc_get(source,"mates/0"),"fasten retained");
    ft_eq(cg_j_count(j_get(detached,"connectors")),2,"only fasten connectors remain");
    tc_expect(tc_get(detached,"connectors/0"),tc_get(source,"connectors/0"),"first connector");
    tc_expect(tc_get(detached,"connectors/1"),tc_get(source,"connectors/1"),"second connector");
    tc_expect(j_get(detached,"instances"),j_get(driven,"instances"),"instances preserved");
    placement_history_save("Control_L+z");
    tc_expect(ui_assembly(path),driven,"undo detach");
    placement_history_save("Control_L+y");
    tc_expect(ui_assembly(path),detached,"redo detach");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Assembly opened",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let ref=tc_path("detached-cli.3mf");
    geo_export(path,ref);
    geo_compare_packages(ui_suffix(path,".3mf"),ref);
    ui_key("t");
    remove_occurrence(193,"Upper arm");remove_occurrence(193,"Forearm");remove_occurrence(165,"Base");
    ui_save();
    let empty=tc_document(path);
    tc_expect(tc_row(empty,"items",0),tc_row(arm,"items",0),"base part preserved");
    tc_expect(tc_row(empty,"items",1),tc_row(arm,"items",1),"arm part preserved");
    tc_fields(tc_data(empty),"{\"instances\":[],\"mates\":[],\"actuators\":[]}");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Assembly opened",0);
    ui_key("i");
    ui_verify("Inserted Base");
    ui_save();
    ui_key("Escape");
    ui_closed();
    return 0;
}
