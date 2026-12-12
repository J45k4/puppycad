import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn wait_pixel(name,x,y,wanted) {
    let deadline=ft_proc_now_ms()+2500;
    let img=ui_frame(0);
    while tc_pixel(img,x,y)!=wanted && ft_proc_now_ms()<deadline {
        image_free(img);ui_sync(50);img=ui_frame(0);
    }
    tc_image_save(img,ui_output(name));ft_eq(tc_pixel(img,x,y),wanted,name);
    return img;
}

fn test_close_button_hover_and_unsaved_edits() {
    let close_part=tc_path("close-part.pcad");
    ui_copy(tc_fixture("extruded-rectangle.pcad"),close_part);
    ui_open(close_part,"selects a dimension",1);
    ft_eq(ui_pixel("close-button-part.png",931,8),0x2d4043,"close button");
    ui_pointer(931,20);
    ui_sync(0);
    image_free(wait_pixel("close-button-hover.png",931,8,0x743034));
    ui_click(931,20);
    ui_closed();
    let close_sketch=tc_path("close-sketch.pcad");
    ui_open(close_sketch,"Click two rectangle corners",0);
    ui_shot("close-button-sketch.png");
    ui_click(440,398);
    ui_click(520,318);
    ui_verify("Sketch edited");
    ui_click(931,20);
    ui_verify("Unsaved edits. Save or close again to discard.");
    ft_eq(tc_reap(ui_pid,0),-1,"unsaved sketch stayed open");
    ui_click(931,20);
    ui_closed();ft_ok(!ft_exists(close_sketch),"discard left no file");
    let ro_close=tc_path("ro-close.pcad");
    tc_write(ro_close,"{\"format\":\"puppycorp.pcad\",\"schema_version\":2,\"units\":\"mm\",\"nodes\":[]}");
    ui_open(ro_close,"Read-only  |  File source",0);
    ui_click(931,20);
    return ui_closed();
}

fn panel_border(name,x) {return wait_pixel(m_cat("left-panel-",name),x,300,0x4a605f);}

fn test_resize_design_and_objects_sidebars() {
    let resize_part=tc_path("resize-part.pcad");
    ui_copy(tc_fixture("extruded-rectangle.pcad"),resize_part);
    ui_open(resize_part,"selects a dimension",1);
    ui_pointer(500,300);
    ui_sync(0);
    let img=panel_border("resize-default.png",253);
    ft_eq(tc_pixel(img,250,300),0x1e2b2f,"default sidebar");image_free(img);
    ui_pointer(254,300);
    ui_sync(0);
    img=wait_pixel("left-panel-resize-hover.png",253,300,0x72ae9e);
    ft_eq(tc_pixel(img,252,300),0x72ae9e,"resize hover");image_free(img);
    ui_drag_begin(1,254,300);ui_pointer(394,300);ui_sync(0);
    img=wait_pixel("left-panel-resize-active.png",393,300,0x8fd9b8);
    ft_eq(tc_pixel(img,391,300),0x8fd9b8,"drag indicator");image_free(img);ui_drag_end(1);
    ui_pointer(500,300);
    ui_sync(0);
    img=panel_border("resize-wide.png",393);
    ft_eq(tc_pixel(img,390,300),0x1e2b2f,"wider design panel");image_free(img);
    ui_click((394-24),92);
    img=wait_pixel("left-panel-resize-collapsed.png",10,92,0x2a3d40);
    ft_ok(tc_pixel(img,390,300)!=0x1e2b2f,"collapsed sidebar");image_free(img);
    ui_key("F3");
    image_free(panel_border("resize-reopened.png",393));
    ui_click(60,160);
    ui_verify("Opened ");
    ui_click(60,588);
    ui_verify("Properties:");
    img=wait_pixel("left-panel-resize-props.png",406,88,0x596f6d);
    ft_ok(tc_pixel(img,405,88)!=0x596f6d,"properties moved with border");image_free(img);
    ui_key("Escape");
    ui_verify("Properties closed");
    ui_drag_begin(1,394,300);ui_pointer(480,300);ui_sync(0);
    image_free(wait_pixel("left-panel-resize-esc-preview.png",479,300,0x8fd9b8));
    ui_key("Escape");
    ui_button(1,0);
    ui_sync(100);
    ui_pointer(500,300);
    ui_sync(0);
    image_free(panel_border("resize-esc-restored.png",393));
    ui_drag(1,394,300,40,300);
    ui_pointer(500,300);
    ui_sync(0);
    img=panel_border("resize-narrow.png",149);
    ft_eq(tc_pixel(img,146,300),0x1e2b2f,"minimum width");image_free(img);
    ui_drag(1,150,300,900,300);
    ui_pointer(750,300);
    ui_sync(0);
    image_free(panel_border("resize-max.png",639));
    ui_clicks(640,300,1,2);
    ui_pointer(500,300);
    ui_sync(0);
    image_free(panel_border("resize-reset.png",253));
    ui_key("t");
    ui_pointer(500,300);
    ui_sync(0);
    image_free(panel_border("objects-default.png",287));
    ui_drag(1,288,300,360,300);
    ui_pointer(500,300);
    ui_sync(0);
    image_free(panel_border("objects-wide.png",359));
    ui_key("Escape");
    return ui_stop();
}
