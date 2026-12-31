import "../support/live.flex";
import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

// On software GL the first Studio frame includes prefiltering the reflection
// map. Wait for the presented canvas instead of assuming a fixed frame time.
fn preset_switch(studio,name) {
    let bg=0x141d21;let x=878;
    if studio {bg=0xeef1f5;x=928;}
    ui_click(x,210);
    let deadline=ft_proc_now_ms()+8000;
    while ft_proc_now_ms()<deadline {
        let frame=ui_frame(0);
        if tc_color_near(tc_pixel(frame,784,104),bg,5) {
            if name {tc_image_save(frame,ui_output(name));}
            return frame;
        }
        image_free(frame);tc_wait(60);
    }
    ui_shot("failed-viewport.png");ft_require(0,"lighting switch did not present a frame");
    return 0;
}

fn preset_status(preset,visible) {
    let status=tc_output(live_cmd("status"),0);
    let scene=j_get(status,"viewport");
    ft_require(j_value(j_get(scene,"retained")),"model drawn by Flexscript");
    ft_str_eq(j_string(scene,"preset"),preset,"lighting preset");
    ft_eq(j_integer(scene,"parts"),2,"one scene for both plates");
    ft_eq(j_integer(scene,"visible"),visible,"visible occurrences");
    ft_eq(j_integer(scene,"geometryBytes"),0,"view change reuses geometry");
    ft_ok(!j_value(j_get(status,"unsaved")),"lighting is outside document history");
    return status;
}

fn test_switch_lighting_preserves_camera_selection_and_isolation() {
    let path=tc_path("Lighting.pcad");
    ui_copy(ui_fixture("pair.pcad"),path);
    ui_open(path,"PCAD design opened",0);
    ui_key("3");ui_verify("Top view");
    ui_click(480,320);ui_verify("Selected Upper plate");
    let initial=preset_status("design",2);
    let selection=j_get(initial,"selection");
    ft_require(m_len(j_string(selection,"id")),"selected occurrence");
    let design=ui_frame("viewport-design.png");
    let studio=preset_switch(1,"viewport-studio.png");
    let next=preset_status("studio",2);
    ft_str_eq(j_encode(j_get(next,"selection")),j_encode(selection),"same occurrence and face");
    ft_str_eq(j_encode(j_get(next,"camera")),j_encode(j_get(initial,"camera")),"same camera");
    ft_ok(tc_region_equal(design,studio,461,300,502,340),"selection overlay keeps its exact colour");
    ft_ok(!tc_region_equal(design,studio,384,300,428,340),"exposed lower plate is relit");
    image_free(studio);
    ui_click(878,210);
    image_free(ui_await_view(design,1,800,"viewport-restored.png"));
    image_free(design);
    preset_status("design",2);
    ui_clicks(397,320,1,2);ui_verify("Isolated Lower plate");
    let isolated=preset_switch(1,"viewport-isolated-studio.png");
    preset_status("studio",1);
    ft_ok(tc_color_near(tc_pixel(isolated,646,320),0xeef1f5,5),"upper plate stays hidden");
    ft_ok(!tc_color_near(tc_pixel(isolated,480,320),0xeef1f5,5),"lower plate stays visible");
    image_free(isolated);
    // A one-shot Design capture must not overwrite interactive Studio.
    let shot=live_cmd("screenshot");
    ft_vec_push(shot,tc_path("design.png"));tc_args(shot,"--clean --design");
    tc_output(shot,0);
    let capture=tc_image_read(tc_path("design.png"));
    ft_eq(tc_pixel(capture,0,0),0x141d21,"Design capture");
    image_free(capture);
    ui_key("3");ui_verify("Top view");
    preset_status("studio",1);
    ui_key("Escape");ui_closed();
    return 0;
}

fn test_section_relights_without_undoing_an_edit() {
    let path=tc_path("Section.pcad");
    ui_copy(ui_fixture("pair.pcad"),path);
    live_open(path);
    live_ok(live_apply("{\"ops\":[{\"op\":\"set_appearance\",\"target\":\"plate\",\"color\":\"#D47040\"}]}"));
    ui_key("3");ui_verify("Top view");
    let whole=preset_switch(1,"viewport-whole.png");
    ft_ok(j_value(j_get(tc_output(live_cmd("status"),0),"unsaved")),"colour change recorded");
    live_ok(live_apply("{\"ops\":[{\"op\":\"set_section\",\"normal\":[1,0,0],\"offsetMm\":9}]}"));
    let cut=ui_await_view(whole,0,800,"viewport-section.png");
    let status=tc_output(live_cmd("status"),0);
    ft_ok(j_value(j_get(status,"unsaved")),"cut did not undo the colour change");
    tc_fields(j_get(status,"viewport"),"{\"preset\":\"studio\",\"retained\":true,\"geometryBytes\":0}");
    ft_gt(tc_changed(whole,cut,400,270,740,365),1000,"right half is clipped");
    image_free(cut);
    let design=preset_switch(0,"viewport-section-design.png");
    ft_ok(tc_color_near(tc_pixel(design,646,320),0x141d21,5),"clip persists in Design");
    image_free(design);
    image_free(preset_switch(1,0));
    live_ok(live_apply("{\"ops\":[{\"op\":\"set_section\",\"active\":false}]}"));
    image_free(ui_await_view(whole,1,800,"viewport-uncut.png"));
    image_free(whole);
    return live_close();
}
