import "../support/live.flex";
import "../support/slider.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return live_cleanup();}

fn ir_status() {return tc_output(live_cmd("status"),0);}
fn ir_close_view() {
    // The title contains "Assembly" even while View mode is active.
    ui_key("Escape");
    let until=ft_proc_now_ms()+15000;
    let state=ir_status();
    while j_get(state,"viewMode") && ft_proc_now_ms()<until {
        tc_wait(40);state=ir_status();
    }
    ft_require(!j_get(state,"viewMode"),"left View mode before closing the assembly");
    ui_verify("Assembly");ui_key("Escape");return ui_closed();
}
fn ir_file(path) {return tc_output(ft_vec_push(tc_cmd("--dump"),path),0);}

fn test_save_as_ir_rename_and_new_project() {
    let source=tc_convert("--pack",tc_arm,tc_path("assembly.pcad"));
    let size=tc_file_size(source);let bytes=tc_read(source);
    live_open(source);
    live_ok(live_action("{\"op\":\"create_checkpoint\",\"name\":\"Original arm\"}"));
    ui_click(172,55);ui_sync(120);
    image_free(ui_frame("save-as-pcad-ir.png"));
    ui_click(200,173);ui_verify("Save as text IR");ui_key("Return");
    ui_verify("Saved text IR: assembly.pcad.ir");
    let path=tc_path("assembly.pcad.ir");
    tc_unchanged(source,bytes,size);
    tc_fields(ir_status(),"{\"format\":\"pcad-ir\",\"binary\":false,\"unsaved\":false}");
    ft_str_starts(tc_read(path),"pcad-ir 1 {\n","text header");
    tc_fields(tc_get(ir_file(path),"editHistory/checkpoints/0"),"{\"name\":\"Original arm\"}");
    ui_key("Control_L+Shift_L+s");ui_verify("Rename file");ui_type("moved-arm");ui_key("Return");
    ui_verify("Renamed to moved-arm.pcad.ir");
    let moved=tc_path("moved-arm.pcad.ir");
    ft_ok(!ft_exists(path) && ft_exists(moved),"renamed with the full IR suffix");
    tc_fields(tc_get(ir_file(moved),"editHistory/checkpoints/0"),"{\"name\":\"Original arm\"}");
    ui_key("Control_L+n");ui_verify("New project");ui_type("fresh.pcad.ir");ui_key("Return");
    ui_verify("New project: fresh.pcad.ir");
    ui_key("Control_L+s");ui_verify("Saved");
    let fresh=ir_file(tc_path("fresh.pcad.ir"));
    tc_fields(tc_row(fresh,"items",0),"{\"name\":\"fresh\"}");
    ft_ok(!j_get(fresh,"editHistory"),"a new design does not inherit the previous assembly's checkpoints");
    return live_close();
}

fn test_open_ir_save_and_detect_external_edits() {
    let crlf=tc_substitute(tc_read("examples/arm.pcad.ir"),"pcad-ir 1 {\n","pcad-ir 1 {\r\n");
    let path=tc_write(tc_path("editable.pcad.ir"),crlf);
    live_open(path);
    tc_fields(ir_status(),"{\"format\":\"pcad-ir\",\"binary\":false,\"unsaved\":false}");
    live_ok(live_action("{\"op\":\"set_appearance\",\"target\":\"Base\",\"material\":\"aluminum\"}"));
    ui_key("Control_L+s");ui_verify("Saved");
    let after=tc_read(path);
    ft_str_starts(after,"pcad-ir 1 {\n","native editor saved canonical LF text");
    tc_fields(tc_row(ir_file(path),"items",0),"{\"name\":\"Base\",\"material\":\"aluminum\"}");
    let external=tc_substitute(after,"homeDeg = 30","homeDeg = 42");
    tc_write(path,external);
    live_ok(live_action("{\"op\":\"set_appearance\",\"target\":\"Base\",\"material\":\"steel\"}"));
    ui_key("Control_L+s");ui_verify("File changed on disk");
    tc_fields(ir_status(),"{\"unsaved\":true}");
    tc_unchanged(path,external,m_len(external));
    live_close();
    live_open(path);
    tc_fields(tc_get(live_doc(),"items/2/data/actuators/0"),"{\"homeDeg\":42}");
    return live_close();
}

fn test_powered_slide_ir_opens_in_view_mode() {
    let doc=tc_write(tc_path("lift.json"),j_encode(slider_doc()));
    let path=tc_convert("--ir",doc,tc_path("lift.pcad.ir"));
    ui_open_args(ft_vec_push(tc_cmd("--view-mode"),path),"View mode",1);
    let status=ir_status();
    tc_fields(status,"{\"format\":\"pcad-ir\",\"binary\":false}");
    let controls=tc_get(status,"viewMode/controls");
    ft_eq(cg_j_count(controls),1,"one powered slide");
    tc_fields(tc_one(controls,"mateId","mate-elbow"),"{\"motorId\":\"motor\",\"positionMm\":0}");
    return ir_close_view();
}

fn test_opencar_ir_opens_in_view_mode() {
    let source=tc_opencar("OpenCar-EV1.pcad.ir");if !source {return 0;}
    let path=tc_copy_file(source,tc_path("OpenCar.pcad.ir"));
    ui_open_args(ft_vec_push(tc_cmd("--view-mode"),path),"View mode",1);
    let status=ir_status();
    tc_fields(status,"{\"format\":\"pcad-ir\",\"binary\":false}");
    let controls=tc_get(status,"viewMode/controls");
    ft_eq(cg_j_count(controls),8,"four windows and four doors");
    tc_fields(tc_one(controls,"mateId","mate-124"),"{\"motorId\":\"inst-572\",\"positionMm\":0}");
    image_free(ui_frame("open-car-ir-view-mode.png"));
    return ir_close_view();
}
