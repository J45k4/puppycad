// Read-only engineering view with the real local MCP / Xvfb harness.
import "support/live.flex";

fn before_all() {return ui_setup("1280x820x24");}
fn after_all() {return ui_cleanup();}

fn motor_tab(study,expected) {
    let op=tc_json("{\"op\":\"open_mrc\",\"filter\":\"motor\"}");
    cg_j_text(op,"select",study);live_ok(live_op(op));
    let state=live_call("cad_status",0);
    tc_fields(state,"{\"unsaved\":false}");
    let panel=j_get(state,"motorPanel");
    ft_str_eq(j_string(panel,"study"),study,"selected study");
    ft_str_eq(j_string(panel,"studyStatus"),expected,"study status");
    return panel;
}
fn test_motor_panel_and_mcp() {
    let doc=tc_load(tc_arm);tc_drop(doc,"selectedPath");j_add(doc,"selectedPath",tc_json("[2]"));
    let path=tc_write(tc_path("motor.pcad"),j_encode(doc));
    let profile=tc_write(m_cat(path,".motor.json"),tc_read("examples/motors/bench.json"));
    live_open(path);
    let params=tc_json("{\"kind\":\"motor\"}");j_add(params,"spec",tc_load(profile));
    let result=live_call("cad_analyze",params);
    tc_fields(result,"{\"kind\":\"motor\",\"status\":\"passed\"}");
    tc_fields(j_get(result,"drive_cycle"),"{\"tracked\":true}");
    let panel=motor_tab("drive_cycle","passed");
    ft_str_eq(j_string(panel,"name"),j_string(result,"name"),"companion profile");
    // Check the window before a screenshot request can force a redraw.
    ui_verify("MRC opened");
    let presented=ui_frame("motor-presentation.png");
    ft_gt(tc_count_pixels(presented,574,316,940,390,0x5bd1bb,2),150,"live motor graph presented");
    image_free(presented);
    live_shot("motor-review.png","{\"ui\":true}",10000);
    // Default 960 px editor. Follow the visible case selector and verify
    // both cross-study links and the direction of the current-limit change.
    ui_click(708,135);ui_click(708,135);
    tc_fields(j_get(live_call("cad_status",0),"motorPanel"),"{\"status\":\"failed\",\"name\":\"Reduced current limit\"}");
    let limited=tc_image_read(live_shot("motor-limited.png","{\"ui\":true}",10000));
    ft_gt(tc_count_pixels(limited,574,316,940,390,0x5bd1bb,2),150,"requested torque");
    ft_gt(tc_count_pixels(limited,574,316,940,390,0xff926f,2),150,"delivered torque below demand");
    image_free(limited);
    ui_click(342,300);
    tc_fields(j_get(live_call("cad_status",0),"motorPanel"),"{\"study\":\"thermal_network\",\"studyStatus\":\"unverified\"}");
    motor_tab("electromagnetics","passed");
    live_shot("motor-field.png","{\"ui\":true}",10000);
    live_action("{\"op\":\"open_mrc\",\"filter\":\"rules\"}");
    ft_ok(!j_get(live_call("cad_status",0),"motorPanel"),"regular MRC remains accessible");
    ui_click(750,95);
    tc_fields(j_get(live_call("cad_status",0),"motorPanel"),"{\"status\":\"passed\"}");
    tc_write(profile,"[0]");
    ui_click(803,135);
    tc_fields(j_get(live_call("cad_status",0),"motorPanel"),"{\"status\":\"invalid\"}");
    tc_write(profile,tc_read("examples/motors/bench.json"));
    ui_click(803,135);
    tc_fields(j_get(live_call("cad_status",0),"motorPanel"),"{\"status\":\"passed\"}");
    return live_close();
}
fn test_motor_knee_when_available() {
    let input=ft_getenv("PUPPYCAD_QDD85_IR");
    if !input || !m_len(input) {return 0;}
    let path=tc_write(tc_path("Knee.pcad.ir"),tc_read(input));
    tc_write(m_cat(path,".motor.json"),tc_read("examples/motors/shepherd-knee.json"));
    live_open(path);
    motor_tab("drive_cycle","failed");
    live_shot("motor-knee.png","{\"ui\":true}",10000);
    motor_tab("tolerance_stack","failed");
    live_shot("motor-clamp.png","{\"ui\":true}",10000);
    motor_tab("gear_analysis","unverified");
    live_shot("motor-gear.png","{\"ui\":true}",10000);
    motor_tab("assembly","passed");
    live_shot("motor-assembly.png","{\"ui\":true}",10000);
    motor_tab("winding","unverified");
    live_shot("motor-winding.png","{\"ui\":true}",10000);
    motor_tab("geometry","passed");
    live_shot("motor-geometry.png","{\"ui\":true}",10000);
    return live_close();
}
