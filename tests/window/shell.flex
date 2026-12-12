import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn shell_menu(y) {
    ui_clicks(85,y,3,1);return ui_click(109,y+15);
}

fn test_author_and_edit_shell() {
    let shell_path=tc_path("Shell authoring.pcad");
    let stock=tc_json("{\"format\":\"puppycorp.pcad\",\"schema_version\":1,\"units\":\"mm\",\"nodes\":[{\"id\":\"stock\",\"type\":\"box\",\"size\":[24,16,9]}],\"parts\":[{\"id\":\"enclosure\",\"name\":\"Enclosure\",\"node\":\"stock\"}],\"feature_order\":[\"stock\"]}");
    tc_write(shell_path,j_encode(stock));
    ui_open(shell_path,"PCAD design opened",1);
    shell_menu(186);
    ui_verify("Shell part / Enclosure / +Z / 2 mm");
    ui_key("t");
    ui_verify("Wall thickness");
    ui_type("32");
    ui_key("Return");
    ui_key("e");
    ui_verify("Shell thickness leaves no cavity");
    tc_expect(tc_document(shell_path),stock,"invalid thickness leaves stock unchanged");
    ui_key("Escape");
    ui_verify("Shell cancelled");
    shell_menu(186);
    ui_verify("Shell part / Enclosure / +Z / 2 mm");
    ui_key("e");
    ui_verify("Shell preview ready / +Z / 2 mm");
    ui_capture("shell-part-preview.png",0,-1,0x4ca7c0);
    tc_expect(tc_document(shell_path),stock,"preview leaves stock unchanged");
    ui_key("Return");
    ui_verify("Shell applied");
    ui_key("Control_L+z");ui_save();
    tc_expect(tc_document(shell_path),stock,"undo shell");
    ui_key("Control_L+y");ui_save();
    let saved=tc_document(shell_path);
    let shell=tc_json("{\"id\":\"shell-1\",\"type\":\"shell\",\"source\":\"stock\",\"open_side\":\"z\",\"thickness\":2}");
    tc_expect(tc_row(saved,"nodes",1),shell,"applied shell");
    let parts=tc_copy(j_get(stock,"parts"));cg_j_text(pc_first(parts),"node","shell-1");
    tc_expect(j_get(saved,"parts"),parts,"part references shell");
    tc_expect(j_get(saved,"feature_order"),tc_json("[\"stock\",\"shell-1\"]"),"feature order");
    ui_key("F2");
    ui_verify("Set value");
    ui_type("30");
    ui_key("Return");
    ui_verify("stock / x");
    ui_click(26,186);
    shell_menu(212);
    ui_verify("Edit shell / shell-1 / +Z / 2 mm");
    ui_key("4");
    ui_key("t");
    ui_verify("Wall thickness");
    ui_type("1.5");
    ui_key("Return");
    ui_key("e");
    ui_verify("Shell preview ready / −X / 1.5 mm");
    ui_key("Return");
    ui_verify("Shell updated");
    ui_save();
    let final=tc_document(shell_path);let expected=tc_copy(j_get(stock,"nodes"));
    tc_set(expected,"0/size",tc_json("[30,16,9]"));
    j_add(expected,0,tc_update(shell,"{\"open_side\":\"-x\",\"thickness\":1.5}"));
    tc_expect(j_get(final,"nodes"),expected,"changed width, open side and thickness");
    tc_expect(j_get(final,"parts"),parts,"parts stable");
    tc_expect(j_get(final,"feature_order"),j_get(saved,"feature_order"),"history stable");
    ui_key("Escape");
    ui_closed();
    ui_open(shell_path,"PCAD design opened",0);
    ui_key("5");
    ui_verify("Left view");
    ui_shot("shell-part-reopened.png");
    ui_key("Control_L+e");
    ui_verify("Exported");
    let shell_stl=ui_suffix(shell_path,".stl");let body=geo_stl(shell_stl);
    geo_bounds(body,"[0,30,0,16,0,9]",0);geo_volume(body,2097000000,20000);
    ui_copy(shell_path,ui_output("shell-authoring.pcad"));
    ui_copy(shell_stl,ui_output("shell-authoring.stl"));
    ui_key("Escape");
    ui_closed();
    return 0;
}
