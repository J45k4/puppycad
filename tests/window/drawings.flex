import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn open_sheet(query,name) {
    ui_search(229,1);ui_type(query);ui_key("Return");
    ui_click(80,185);ui_verify(m_cat("Selected ",name));
    ui_click(72,615);return ui_verify(m_cat("Drawing sheet  ",name));
}

fn test_preview_switch_resize_and_export_sheets() {
    let sheets=tc_path("Sensor sheets.pcad");
    let sensor=tc_fixture("sensor-unit.pcad");ui_copy(sensor,sheets);
    ui_open(sheets,"PCAD design opened",1);
    ui_click(26,185);
    let before=ui_frame("design-tree.png");
    open_sheet("enclosure-plan","Sensor enclosure base");
    let plan=ui_frame("drawing-sheet-plan.png");
    ft_gt(tc_count_pixels(plan,260,76,960,550,0xf6f7f5,0),100000,"paper");
    ft_gt(tc_count_pixels(plan,260,76,960,550,0x31393d,0),200,"ink");
    image_free(plan);
    ui_click(177,54);
    ui_verify("Exported");
    tc_file_has(ui_suffix(sheets,".pdf"),"/Count 4");
    open_sheet("enclosure-section","Sensor enclosure section");
    ui_shot("drawing-sheet-section.png");
    open_sheet("hinge-detail","Base hinge detail");
    ui_shot("drawing-sheet-detail.png");
    open_sheet("exploded","Sensor unit exploded assembly");
    let exploded=ui_frame("drawing-sheet-exploded.png");
    ft_gt(tc_count_pixels(exploded,0,0,image_width(exploded),image_height(exploded),0x435a6b,0),800,"exploded view geometry");
    image_free(exploded);
    ui_key("F3");
    ui_resize(420,460);
    let compact=ui_frame("drawing-sheet-compact.png");
    ft_eq(image_width(compact),420,"compact width");ft_eq(image_height(compact),460,"compact height");
    ft_eq(tc_pixel(compact,102,118),0xf6f7f5,"paper remains visible");image_free(compact);
    ui_resize(960,640);
    ui_key("Escape");
    ui_verify("Model view");
    let returned=ui_frame("returned-model.png");
    ft_ok(tc_region_equal(before,returned,270,76,960,640),"returned to unchanged model view");
    image_free(before);image_free(returned);
    ft_ok(tc_files_same(sheets,sensor),"opening drawing sheets does not rewrite drawing");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_create_sheet_and_export_section() {
    let authored=tc_path("Authored sheet.pcad");
    let model=tc_load(ui_fixture("sheet-block.pcad"));tc_write(authored,j_encode(model));
    ui_open(authored,"PCAD design opened",1);
    ui_click(80,124);
    ui_type("new sheet");
    ui_key("Return");
    ui_click(80,185);
    ui_verify("Selected New sheet");
    ui_key("Return");
    ui_verify("Added drawing sheet  Sheet 1");
    ui_key("F2");
    ui_verify("Sheet name");
    ui_key("Return");
    ui_key("Shift_L+i");
    ui_type("nspection");
    ui_key("Return");
    ui_verify("Updated drawing sheet  Inspection");
    ui_key("Right");
    ui_verify("Orientation");
    ui_key("Return");
    ui_type("front");
    ui_key("Return");
    ui_verify("Updated drawing sheet  Inspection");
    ui_key("Right");
    ui_verify("Scale denominator");
    ui_key("Return");
    ui_type("3");
    ui_key("Return");
    ui_verify("Drawing scale must be Auto");
    ui_key("Control_L+a");
    ui_type("2");
    ui_key("Return");
    ui_verify("Updated drawing sheet  Inspection");
    ui_key("Right");
    ui_verify("Occurrence ID");
    ui_key("Right");
    ui_verify("Section depth");
    ui_key("Return");
    ui_type("-6");
    ui_key("Return");
    ui_verify("Updated drawing sheet  Inspection");
    ui_key("Control_L+z");
    ui_verify("Drawing sheet  Inspection");
    ui_save();
    ft_ok(!tc_get(tc_document(authored),"drawings/0/section_mm"),"undo section");
    ui_key("Control_L+y");
    ui_verify("Drawing sheet  Inspection");
    ui_save();
    let saved=tc_document(authored);
    tc_expect(tc_drop(saved,"drawings"),tc_json("[{\"id\":\"sheet-1\",\"name\":\"Inspection\",\"axis\":\"front\",\"target\":\"\",\"scale\":2,\"visibility\":\"visible\",\"dimensions\":[],\"section_mm\":-6}]"),"new sheet");
    tc_expect(saved,model,"model preserved");
    ui_key("Escape");
    ui_verify("Model view");
    ui_key("Escape");
    ui_closed();
    ui_open(authored,"PCAD design opened",1);
    open_sheet("sheet-1","Inspection");
    ui_shot("drawing-sheet-authored.png");
    ui_key("Control_L+p");
    ui_verify("Exported");
    let pdf=ui_suffix(authored,".pdf");
    tc_file_has(pdf,"(Inspection)");tc_file_has(pdf,"Scale 1:2");tc_file_has(pdf,"-6.000000 mm");
    ui_copy(authored,ui_output("drawing-sheet-authored.pcad"));
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_launcher_untitled_document() {
    ui_open(0,"Click two rectangle corners",0);
    ui_save();
    ft_eq(j_integer(tc_document(tc_path("untitled.pcad")),"version"),4,"new untitled document");
    ui_key("Escape");
    ui_closed();
    return 0;
}
