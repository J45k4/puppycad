import "support/bridge.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return live_cleanup();}

fn live_arm() {
    let path=tc_write(tc_path("arm.json"),tc_read(tc_arm));
    live_open(path);
    let doc=tc_load(tc_arm);cg_j_set(doc,"selectedPath",tc_json("[2]"));
    let args=j_object();j_add(args,"document",doc);live_call("cad_set_doc",args);
    return 0;
}

fn test_requirements_live_read_only() {
    live_arm();
    let spec=tc_load(tc_spec);
    tc_set(spec,"rules/1",tc_json("{\"id\":\"missing\",\"type\":\"present\",\"instances\":[\"MissingPart\"]}"));
    bridge_readonly(spec);
    return live_close();
}

fn test_requirements_live_pinned_edit_repair() {
    live_arm();
    bridge_pinned(tc_load(tc_spec),"Elbow",-90,1);
    return live_close();
}
