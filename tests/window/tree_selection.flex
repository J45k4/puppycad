import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_viewport_selection_tracks_design_rows() {
    let sync_path=tc_path("Tree sync.pcad");
    ui_open(sync_path,"Click two rectangle corners",1);
    ui_click(380,260);
    ui_click(600,500);
    ui_verify("Sketch edited");
    ui_key("Escape");
    ui_verify("Click a sketch region to select");
    ui_click(280,150);
    ui_verify("Selection cleared");
    ui_click(490,380);
    ui_verify("Profile 1");
    ft_eq(ui_pixel("tree-sync-sketch.png",6,290),0x8fd9b8,"rectangle row selected");
    ui_key("e");
    ui_verify("Extruded");
    ui_click(480,310);
    ui_verify("Selected Extrusion 1   |   Face");
    ft_eq(ui_pixel("tree-sync-part.png",6,316),0x8fd9b8,"extrusion row selected");
    ui_key("Escape");
    ui_verify("Unsaved edits.");ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_design_tree_selection_highlights_solid_and_opens_sketch() {
    let t3d_path=tc_path("Tree to 3D.pcad");
    ui_open(t3d_path,"Click two rectangle corners",1);
    ui_click(360,260);
    ui_click(630,520);
    ui_verify("Sketch edited");
    ui_key("e");
    ui_verify("Extruded");
    ui_click(480,310);
    ui_verify("Selected Extrusion 1   |   Face");
    ui_key("Shift_L+s");
    ui_verify("Click two rectangle corners");
    ui_key("c");
    ui_click(495,398);
    ui_click(525,398);
    ui_verify("Sketch edited");
    ui_key("e");
    ui_verify("Extruded");
    ui_click(80,290);
    ui_verify("Selected Extrusion 1");
    let img=ui_frame("tree-to-3d-extrude1.png");
    ft_gt(tc_count_pixels(img,260,76,960,640,0xffa600,0),80,"selected extrusion highlighted");image_free(img);
    ui_click(80,342);
    ui_verify("Selected Extrusion 2");
    ui_key("F12");
    ui_verify("Editing Sketch 2");
    ui_key("Escape");
    ui_key("F12");
    ui_verify("Part workspace");
    ui_click(80,290);
    ui_verify("Selected Extrusion 1");
    ui_key("F12");
    ui_verify("Sketch 1");
    ui_key("Escape");
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_first_save_rejects_file_created_by_another_process() {
    let collision=tc_path("race.pcad");
    ui_open(collision,"Click two rectangle corners",0);
    tc_write(collision,"external content");
    ui_key("Control_L+s");
    ui_verify("File changed on disk");
    ft_str_eq(tc_read(collision),"external content","external file preserved");
    ui_key("Escape");
    ui_verify("Click a sketch region to select");
    ui_key("Escape");
    ui_closed();
    return 0;
}
