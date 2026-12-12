import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_step_body_preview_cancel_and_replace() {
    let exchange=tc_path("sensor.step");
    geo_export(tc_fixture("sensor-unit.pcad"),exchange);
    let source=tc_read(exchange);let size=tc_file_size(exchange);
    let path=ui_suffix(exchange,".pcad");
    ui_open(exchange,"Add   Enclosure base",0);
    ui_key("Right");
    ui_verify("Add   Enclosure lid");
    ui_shot("step-body-preview.png");
    ui_key("Return");
    ui_verify("STEP body imported");
    ui_key("Control_L+z");
    ui_verify("Sketch 1");
    ui_key("Control_L+y");
    ui_save();
    let original=tc_document(path);let lid=tc_row(original,"nodes",0);
    tc_fields(j_get(lid,"import"),"{\"name\":\"Enclosure lid\"}");
    ft_eq(cg_j_count(j_get(lid,"triangles")),72,"lid triangles");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"PCAD design opened",0);
    ui_pointer(40,100);ui_sync(120);let before=ui_frame("step-initial.png");
    ui_key("Control_L+i");
    ui_verify("Enter a path");
    ui_type("sensor.step");
    ui_key("Return");
    ui_verify("Add   Enclosure base");
    ui_key("t");
    ui_verify(m_cat("Replace ",j_string(lid,"id")));
    let orbit=ui_frame(0);
    ui_drag(3,475,320,585,375);
    let view=ui_frame(0);
    ft_ok(!tc_region_equal(view,orbit,0,76,840,640),"orbit changed preview");
    image_free(view);image_free(orbit);
    ui_key("Escape");
    ui_verify("STEP import cancelled");
    tc_expect(tc_document(path),original,"cancel retained lid");
    ui_pointer(40,100);ui_sync(120);view=ui_frame("step-cancelled.png");
    ft_ok(tc_region_equal(view,before,0,76,840,640),"cancel restored view");
    image_free(view);image_free(before);
    ui_click(756,20);
    ui_verify("Enter a path");
    ui_type("sensor.step");
    ui_key("Return");
    ui_key("t");
    ui_key("Return");
    ui_verify("STEP body imported");
    ui_save();
    let replaced=tc_document(path);
    tc_expect(j_get(replaced,"parts"),j_get(original,"parts"),"part list unchanged");
    ft_eq(cg_j_count(j_get(replaced,"nodes")),1,"one replacement");
    tc_expect(tc_get(replaced,"nodes/0/id"),j_get(lid,"id"),"stable node ID");
    tc_fields(tc_get(replaced,"nodes/0/import"),"{\"name\":\"Enclosure base\"}");
    ui_key("Control_L+e");
    ui_verify("Exported");
    ft_gt(j_integer(geo_stl(ui_suffix(path,".stl")),"volume"),0,"solid replacement");
    tc_unchanged(exchange,source,size);
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_step_assembly_import_and_individual_exports() {
    let complete=tc_path("complete.step");
    geo_export(tc_fixture("sensor-unit.pcad"),complete);
    let source=tc_read(complete);let size=tc_file_size(complete);
    ui_open(complete,"Add   Enclosure base",0);
    ui_key("a");
    ui_verify("Import assembly");
    ui_shot("step-assembly-preview.png");
    ui_key("Return");
    ui_verify("STEP assembly imported");
    ui_key("Control_L+z");
    ui_verify("Sketch 1");
    ui_key("Control_L+y");
    ui_save();
    let whole=ui_suffix(complete,".pcad");
    let drawing=tc_document(whole);let uses=tc_get(drawing,"assembly/instances");
    ft_eq(cg_j_count(uses),6,"six occurrences");ft_eq(cg_j_count(j_get(drawing,"parts")),5,"five distinct parts");
    tc_expect(tc_get(uses,"4/part"),tc_get(uses,"5/part"),"shared part");
    tc_expect(tc_get(drawing,"assembly/mates/1/parent_frame"),tc_json("{\"position\":[0,0,13],\"rotation\":[45,0,0]}"),"mate frame");
    ui_key("Escape");
    ui_closed();
    ui_open(whole,"PCAD design opened",0);
    ui_key("Control_L+e");
    ui_verify("Exported");
    let files=ft_dir_entries(tc_dir);let i=0;let count=0;
    while i<ft_vec_len(files) {
        let name=ft_vec_get(files,i);
        if ft_p_starts(name,"complete-") && ft_p_ends(name,".stl") {
            ft_gt(j_integer(geo_stl(tc_path(name)),"volume"),0,name);
            count=count+1;
        }
        i=i+1;
    }
    ft_eq(count,6,"one export per occurrence");tc_unchanged(complete,source,size);
    ui_key("Escape");
    ui_closed();
    return 0;
}
