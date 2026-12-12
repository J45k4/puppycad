import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn history_frame(name) {return ui_frame(ft_p_cat3("standalone-history-",name,".png"));}

fn history_same(active,name) {
    let other=history_frame(name);
    let same=tc_region_equal(active,other,289,80,image_width(active),image_height(active));
    image_free(other);return same;
}

fn history_export(path,name,volume) {
    ui_key("Control_L+e");ui_verify("Exported");
    let mesh=ui_suffix(path,".stl");ui_solid(geo_stl(mesh),"[2,22,0,10,0,6]",volume);
    let prefix=m_cat("standalone-history-",name);
    ui_copy(path,ui_output(m_cat(prefix,".pcad")));ui_copy(mesh,ui_output(m_cat(prefix,".stl")));
    ft_eq(ft_rm_rf(mesh),0,"clear previous export");
    return 0;
}

fn test_standalone_history_preview_suppression_and_reorder() {
    let history_path=tc_path("Standalone feature history.pcad");
    let original=ui_fixture("cut-plate.pcad");ui_copy(original,history_path);
    ui_open(history_path,"PCAD design opened",1);
    ui_click(645,21);
    ui_verify("finish   active");
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_click(19,212);
    ui_clicks(96,290,3,1);
    ui_verify("Selected cut");
    ui_click(120,306);
    ui_verify("cut   active");
    let active=history_frame("active");history_export(history_path,"authored",1146);
    ui_key("s");
    ui_verify("Suppress preview / cut");
    ft_ok(!history_same(active,"suppress-preview"),"suppress preview changes visible mesh");
    ui_save();
    ft_ok(tc_files_same(history_path,original),"preview was not committed");
    history_export(history_path,"while-previewing",1146);
    ui_click(170,54);
    ui_verify("Feature preview cancelled");
    ft_ok(history_same(active,"cancelled"),"cancel restored mesh");
    ui_key("s");
    ui_verify("Suppress preview / cut");
    ui_click(78,54);
    ui_verify("cut   suppressed");
    ui_save();
    let suppressed=tc_load(original);tc_set(suppressed,"nodes/2/suppressed",tc_json("true"));
    tc_expect(tc_document(history_path),suppressed,"committed suppression");
    history_export(history_path,"suppressed",1200);
    ui_key("Control_L+z");
    ui_verify("cut   active");
    ui_key("Control_L+y");
    ui_verify("cut   suppressed");
    ui_key("s");
    ui_verify("Restore preview / cut");
    ui_key("Return");
    ui_verify("cut   active");
    ui_key("Up");
    ui_verify("Node references must name an earlier node in the design: punch");
    ui_key("Left");
    ui_verify("punch   active");
    ui_key("Up");
    ui_verify("Move earlier preview / punch");
    ui_key("Return");
    ui_verify("1 / 4   punch   active");
    ui_save();
    let reordered=tc_load(original);tc_set(reordered,"feature_order",tc_json("[\"punch\",\"stock\",\"cut\",\"finish\"]"));
    tc_expect(tc_document(history_path),reordered,"committed feature order");
    history_export(history_path,"reordered",1146);
    ui_key("Right");
    ui_verify("stock   active");
    ui_key("a");
    ui_verify("Earlier preview / stock");
    ft_ok(!history_same(active,"earlier-preview"),"earlier preview changed mesh");image_free(active);
    ui_key("Return");
    ui_verify("Earlier preview / stock");
    ui_save();
    tc_expect(tc_document(history_path),reordered,"earlier state preview cannot be applied");
    ui_key("Escape");
    ui_verify("Feature preview cancelled");
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    ui_open(history_path,"PCAD design opened",0);
    ui_key("F7");
    ui_verify("4 / 4   finish   active");
    history_export(history_path,"reopened",1146);
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_resize(420,460);
    ui_click(20,55);
    ui_shot("standalone-history-compact.png");
    ui_click(206,55);
    ui_verify("4 / 4   finish   active");
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_history_scoped_to_part() {
    let multi=tc_path("Standalone history with two parts.pcad");
    let doc=tc_load(ui_fixture("cut-plate.pcad"));
    j_add(j_get(doc,"nodes"),0,tc_json("{\"id\":\"spacer-stock\",\"type\":\"box\",\"size\":[2,4,6],\"position\":[26,0,0]}"));
    j_add(j_get(doc,"parts"),0,tc_json("{\"id\":\"spacer\",\"name\":\"Spacer\",\"node\":\"spacer-stock\"}"));
    tc_write(multi,j_encode(doc));
    ui_open(multi,"PCAD design opened",1);
    ui_clicks(88,186,3,1);
    ui_verify("Selected Cut plate");
    ui_key("Down");
    ui_key("Return");
    ui_verify("4 / 5   finish   active");
    ui_key("Left");
    ui_verify("cut   active");
    ui_key("a");
    ui_verify("Earlier preview / cut");
    ui_key("Escape");
    ui_verify("Feature preview cancelled");
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn damaged_plate() {
    let doc=tc_load(ui_fixture("cut-plate.pcad"));
    tc_set(doc,"nodes/3/position",tc_json("[5001,0,0]"));return doc;
}

fn test_repair_standalone_feature_before_export() {
    let damaged=tc_path("Recover standalone feature.pcad");
    let broken=damaged_plate();let source=m_cat(j_encode(broken),"\n");tc_write(damaged,source);
    ui_open(damaged,"finish   error",1);
    ui_verify("CAD dimensions and coordinates must be within +/-5000 mm");
    ui_key("Control_L+s");
    ui_verify("Apply a repair before saving or exporting");
    ui_key("Control_L+e");
    ui_verify("Apply a repair before saving or exporting");
    let mesh=ui_suffix(damaged,".stl");
    tc_unchanged(damaged,source,m_len(source));ft_ok(!ft_exists(mesh),"blocked STL export");
    ui_click(650,54);
    ui_verify("Earlier preview / cut");
    ui_capture("standalone-history-recovery-earlier.png",0,-1,0x7ca388);
    ui_key("Return");
    ui_verify("Earlier preview / cut");
    ui_key("Control_L+Alt_L+e");
    ui_verify("Apply a repair before saving or exporting");
    tc_unchanged(damaged,source,m_len(source));ft_ok(!ft_exists(ui_suffix(damaged,".3mf")),"blocked 3MF export");
    ui_key("Escape");
    ui_verify("Feature preview cancelled");
    ui_click(75,180);
    ui_verify("finish   error");
    ui_key("s");
    ui_verify("Suppress preview / finish");
    ui_key("Control_L+s");
    ui_verify("Apply a repair before saving or exporting");
    tc_unchanged(damaged,source,m_len(source));
    ui_key("Escape");
    ui_verify("Feature preview cancelled");
    ui_key("s");
    ui_verify("Suppress preview / finish");
    ui_key("Return");
    ui_verify("finish   suppressed");
    ui_key("Control_L+z");
    ui_verify("finish   error");
    ui_key("Control_L+s");
    ui_verify("Apply a repair before saving or exporting");
    tc_unchanged(damaged,source,m_len(source));
    ui_key("Control_L+y");
    ui_verify("finish   suppressed");
    ui_save();
    tc_set(broken,"nodes/3/suppressed",tc_json("true"));
    tc_expect(tc_document(damaged),broken,"repaired transform suppressed");
    ui_key("Control_L+e");
    ui_verify("Exported");
    ui_solid(geo_stl(mesh),"[0,20,0,10,0,6]",1146);
    ui_copy(damaged,ui_output("standalone-history-repaired.pcad"));
    ui_copy(mesh,ui_output("standalone-history-repaired.stl"));
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_key("Escape");
    ui_closed();
    ui_open(damaged,"PCAD design opened",1);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn read_only_plate(name,doc,reason) {
    let original=m_cat(j_encode(doc),"\n");
    let path=tc_write(tc_path(name),original);
    ui_open(path,"Read-only  |  File source",1);
    ui_verify(reason);
    ui_key("F7");
    ui_key("s");
    ui_key("Control_L+s");
    ui_key("Control_L+e");
    ui_verify("Read-only  |  File source");
    tc_unchanged(path,original,m_len(original));ft_ok(!ft_exists(ui_suffix(path,".stl")),"no read-only export");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_unrepairable_and_unknown_records_read_only() {
    let missing=damaged_plate();tc_set(missing,"nodes/3/source",j_text("missing-stock"));
    read_only_plate("Missing input.pcad",missing,"missing-stock");
    let future=damaged_plate();j_add(j_get(future,"nodes"),0,tc_json("{\"id\":\"future\",\"type\":\"futureBlend\"}"));
    read_only_plate("Future feature.pcad",future,"Unsupported standalone feature: futureBlend");
    return 0;
}
