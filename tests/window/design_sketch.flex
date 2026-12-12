import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn consumed_pixels(name) {
    ui_key("Home");let img=ui_frame(name);
    let n=tc_count_pixels(img,254,76,image_width(img),image_height(img),0x8ad7e8,1);image_free(img);return n;
}

fn test_tree_sketch_visibility_and_part_selection() {
    let path=tc_path("Design tree.pcad");
    ui_open(path,"Click two rectangle corners",1);
    ui_clicks(64,264,3,1);
    ui_verify("Selected Sketch 1");
    ft_eq(ui_pixel("design-context-menu.png",70,266),0x596f6d,"context menu open");
    ui_key("Escape");
    ft_ok(ui_pixel(0,70,266)!=0x596f6d,"context menu dismissed");
    ui_clicks(64,264,3,1);ui_click(84,279);
    ui_verify("Editing Sketch 1");
    ui_click(400,398);
    ui_click(560,318);
    ui_clicks(64,264,3,1);ui_click(84,305);ui_click(110,290);
    ui_verify("Selected Corner rectangle");
    ui_shot("design-sketch-tree.png");
    ui_key("e");
    ui_verify("Extruded");
    ui_save();
    ui_key("Escape");
    ui_closed();
    ui_open(path,"selects a dimension",1);
    hide_reference_planes();
    ft_eq(consumed_pixels("consumed-default.png"),0,"consumed sketch hidden by default");
    ui_click(232,264);
    ui_verify("Shown Sketch 1");
    ui_key("6");
    ui_verify("Bottom view");
    ft_gt(consumed_pixels("part-consumed-sketch.png"),100,"sketch visible on bottom");
    ui_clicks(64,264,3,1);ui_click(84,331);
    ui_verify("Hidden Sketch 1");
    ft_eq(consumed_pixels("consumed-hidden.png"),0,"hide consumed sketch");
    ui_clicks(64,264,3,1);
    ui_verify("Selected Sketch 1");
    ui_verify("|  Solid");
    ui_click(84,279);
    ui_verify("Editing Sketch 1");
    ui_key("F12");
    ui_verify("Part workspace");
    ui_click(55,125);
    ui_type("extrude");
    ui_key("Return");
    ui_click(75,185);
    ui_verify("Selected Extrusion 1");
    ui_key("Return");
    ui_verify("Extrusion 1   active");
    ui_key("Escape");
    ui_verify("Feature history closed");
    ui_save();
    ui_key("Escape");
    ui_closed();

    // Two parts share local entity IDs. Editing the second leaves the first untouched.
    let twins=tc_path("Two parts.pcad");
    let doc=tc_document(path);let first=tc_row(doc,"items",0);
    let second=tc_update(tc_copy(first),"{\"id\":\"second\",\"name\":\"Cover\"}");
    let nodes=tc_get(second,"data/cad/nodes");
    cg_j_text(tc_find(nodes,"type","sketch"),"name","Cover outline");
    j_add(j_get(doc,"items"),0,second);tc_write(twins,j_encode(doc));
    ui_open(twins,"selects a dimension",1);
    ui_click(55,125);
    ui_type("outline");
    ui_key("Return");
    ui_key("Down");
    ui_verify("Selected Cover");
    ui_key("Right");
    ui_verify("Selected Cover outline");
    ui_key("Return");
    ui_verify("Editing Cover outline");
    ui_key("period");
    ui_click(490,345);
    ui_verify("Point added");
    ui_save();
    let edited=tc_document(twins);
    tc_expect(j_get(edited,"selectedPath"),tc_json("[1]"),"selected second part");
    tc_expect(tc_row(edited,"items",0),first,"original unchanged");
    ft_eq(cg_j_count(tc_get(edited,"items/1/data/cad/nodes")),cg_j_count(nodes)+1,"one point in cover");
    ui_key("Escape");
    ui_closed();
    return 0;
}
