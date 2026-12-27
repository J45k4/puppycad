import "../support/live.flex";
import "../support/slider.flex";
import "../support/cylinder-grid.flex";

fn before_all() {return ui_setup("1920x1200x24");}
fn after_all() {return ui_cleanup();}

fn view_status() {return tc_output(live_cmd("status"),0);}
fn view_state() {
    let v=j_get(view_status(),"viewMode");ft_require(v,"View mode is active");
    ft_require(!j_get(v,"error"),m_cat("View mode failed ",j_string(v,"error")));
    return v;
}
fn view_stopped() {
    let until=ft_proc_now_ms()+6000;let v=view_state();
    while j_value(j_get(v,"running")) && ft_proc_now_ms()<until {tc_wait(120);v=view_state();}
    ft_require(!j_value(j_get(v,"running")),"motion stopped");return v;
}
fn view_clear_switch_hover() {
    ui_pointer(500,340);ui_sync(45);
    let until=ft_proc_now_ms()+6000;let v=view_state();
    while m_len(j_string(v,"hoveredInputId")) && ft_proc_now_ms()<until {
        ui_sync(40);v=view_state();
    }
    ft_require(!m_len(j_string(v,"hoveredInputId")),"switch highlight cleared");
    // Status precedes hit testing and drawing in each event loop iteration.
    ui_sync(40);view_state();return 0;
}
fn view_control(v,mid) {return tc_one(j_get(v,"controls"),"mateId",mid);}
fn view_document() {return j_get(tc_output(live_cmd("inspect"),0),"document");}
fn view_end() {
    ui_key("Escape");ui_verify("Assembly");
    ft_require(!j_get(view_status(),"viewMode"),"returned to editor");
    ui_key("Escape");return ui_closed();
}

fn test_assembly_without_controls_keeps_camera_navigation_and_restores_editor() {
    let model=tc_cylinder_grid(3,3,16);
    let path=tc_write(tc_path("plain.json"),j_encode(model));
    ui_open(path,"Assembly opened",1);ui_resize(960,640);
    let before=view_status();let camera=j_get(before,"camera");
    ui_click(546,55);ui_verify("View mode");
    ft_require(!cg_j_count(j_get(view_state(),"controls")),"plain assembly has no synthetic controls");
    ui_drag(1,430,330,490,377);ui_drag(2,450,330,480,357);ui_clicks(450,330,4,1);
    ft_require(!tc_equal(j_get(view_status(),"camera"),camera),"orbit, pan and wheel remain available");
    ui_key("Control_L+s");ui_key("Delete");ui_key("F3");ui_key("Control_L+z");
    ft_require(!j_value(j_get(view_status(),"unsaved")),"edit keys have no effect");
    ui_click(862,20);
    let after=view_status();ft_require(!j_get(after,"viewMode"),"exit button");
    tc_expect(j_get(after,"camera"),camera,"restore editor camera");
    ui_key("Escape");ui_closed();
    tc_expect(tc_load(path),model,"viewing never writes the file");return 0;
}

fn test_default_switch_hold_stop_reset_and_unsaved_edit_survive_preview() {
    let path=tc_write(tc_path("lift.json"),j_encode(slider_doc()));
    ui_open(path,"Assembly opened",1);ui_resize(960,640);
    let op=tc_write(tc_path("drive.json"),"{\"op\":\"drive_mate\",\"mate\":\"Lift\",\"control\":\"button\",\"distanceMm\":-10}");
    tc_output(ft_vec_push(live_cmd("apply"),op),0);
    let before=view_document();ft_require(j_value(j_get(view_status(),"unsaved")),"preexisting unsaved command");
    ui_key("F5");ui_verify("View mode");
    let v=view_state();
    tc_fields(view_control(v,"mate-elbow"),"{\"name\":\"Lift\",\"controlId\":\"button\",\"motorId\":\"motor\",\"positionMm\":-10,\"min\":-40,\"max\":0}");
    tc_fields(tc_output(live_cmd("undo"),1),"{\"ok\":false}");
    tc_fields(tc_output(live_cmd("save"),1),"{\"ok\":false}");
    tc_fields(tc_output(ft_vec_push(live_cmd("apply"),op),1),"{\"ok\":false}");
    ui_drag_begin(1,780,54);ui_sync(370);ui_pointer(500,350);ui_drag_end(1);
    let held=view_stopped();let pos=tc_num(tc_get(held,"controls/0/positionMm"));
    ft_require(pos< -10000000 && pos> -40000000,"release outside the bar stops partway");
    let moved=tc_one(j_get(held,"moved"),"id","arm-2");
    ft_require_eq(tc_num(tc_get(moved,"originMm/2")),70000000+pos,"solver moved the powered link");
    ui_click(930,55);ui_sync(120);ui_key("space");
    let stopped=view_stopped();
    ft_require(tc_num(tc_get(stopped,"controls/0/positionMm"))>pos,"Space stops the reversed movement");
    ui_key("r");
    let reset=view_state();tc_fields(view_control(reset,"mate-elbow"),"{\"positionMm\":-10}");
    ft_require(!cg_j_count(j_get(reset,"moved")),"reset restores the entry pose");
    ui_click(780,55);let down=view_stopped();
    tc_fields(view_control(down,"mate-elbow"),"{\"positionMm\":-40}");
    tc_expect(tc_get(tc_one(j_get(down,"moved"),"id","arm-2"),"originMm/2"),j_number(30),"lower stop on the installed link");
    tc_expect(view_document(),before,"motion is not a document operation");
    ui_click(930,55);ui_key("F5");
    let after=view_status();
    ft_require(!j_get(after,"viewMode") && j_value(j_get(after,"unsaved")),"exit mid-travel preserves dirty state");
    tc_expect(view_document(),before,"exit preserved all unsaved work");
    tc_output(live_cmd("undo"),0);
    ft_require(!j_value(j_get(view_status(),"unsaved")),"one undo returns to the saved document");
    ui_key("Escape");ui_closed();return 0;
}

fn test_control_obeys_command_range_and_rejects_disconnected_hardware() {
    let doc=slider_doc();let data=tc_data(doc);
    tc_set(data,"mates/1/electricDrive/commandRangeMm",tc_json("[-30,0]"));
    tc_set(data,"viewControls",tc_json("[{\"mateId\":\"mate-elbow\",\"name\":\"Glass\",\"travelMs\":350,\"inputs\":[{\"id\":\"button\"}]}]"));
    ui_open(tc_write(tc_path("limited.json"),j_encode(doc)),"Assembly opened",1);
    ui_resize(960,640);ui_key("F5");ui_click(780,55);
    tc_fields(view_control(view_stopped(),"mate-elbow"),"{\"positionMm\":-30,\"min\":-30}");
    ui_click(920,55);tc_fields(view_control(view_stopped(),"mate-elbow"),"{\"positionMm\":0}");
    view_end();
    // A plausible-looking path is not a connection. The motor has no
    // hardware link to the battery, even though both occurrences exist.
    let original=tc_copy(tc_get(data,"viewControls/0/inputs"));
    tc_set(data,"viewControls/0/inputs",tc_json("[{\"id\":\"motor\",\"signalPath\":[\"motor\",\"battery\",\"loom\",\"button\"]}]"));
    ui_open(tc_write(tc_path("unwired.json"),j_encode(doc)),"Assembly opened",1);
    ui_resize(960,640);ui_key("F5");ui_click(780,55);
    let no_signal=view_state();
    ft_str_has(j_string(view_control(no_signal,"mate-elbow"),"blocked"),"Disconnected switch","reject an unconnected remote");
    ft_require(!j_value(j_get(no_signal,"running")),"a blocked switch cannot drive the joint");
    view_end();
    tc_set(data,"viewControls/0/inputs",original);
    tc_set(data,"instances/5/bomUses/0/targets",tc_json("[\"motor\",\"button\"]"));
    ui_open(tc_write(tc_path("broken.json"),j_encode(doc)),"Assembly opened",1);
    ui_resize(960,640);ui_key("F5");ui_click(780,55);
    let broken=view_state();
    ft_str_has(j_string(view_control(broken,"mate-elbow"),"blocked"),"Disconnected power path","real supply required");
    ft_require(!j_value(j_get(broken,"running")) && !cg_j_count(j_get(broken,"moved")),"no motion without power");
    view_end();return 0;
}

// Use the authored camera and verify the picked occurrence before every
// click. Screen positions here are for a 1440 x 900 rendered viewport.
fn view_hover_at(x,y,id,label) {
    // XSync confirms that X11 received the pointer event. The renderer
    // can still be presenting the previous frame on a busy or capped host.
    ui_pointer(x,y);ui_sync(45);
    let until=ft_proc_now_ms()+6000;let v=view_state();
    while !m_eq(j_string(v,"hoveredInputId"),id) && ft_proc_now_ms()<until {
        ui_sync(40);v=view_state();
    }
    ft_str_eq(j_string(v,"hoveredInputId"),id,label);
    return 0;
}

fn view_press(x,y,id,mid) {
    view_hover_at(x,y,id,ft_p_cat3("modeled control at ",m_int(x),m_cat(", ",m_int(y))));
    ui_click(x,y);
    let v=view_state();
    ft_str_eq(j_string(v,"lastInputId"),id,"input occurrence");
    ft_str_eq(j_string(v,"selected"),mid,"the control drives its own joint");
    ft_require(j_value(j_get(v,"running")),"a tap starts the drive");
    return v;
}

fn view_moved_z(v,id) {
    let inst=tc_one(j_get(v,"moved"),"id",id);
    return tc_num(tc_get(inst,"originMm/2"));
}

fn view_local_switch(name,row,x,id,mid,travel) {
    ui_click(1382,181);ui_click(1382,row);ui_verify(m_cat(name," view"));
    view_press(x,741,id,mid);
    let v=view_stopped();
    ft_require_eq(tc_num(j_get(view_control(v,mid),"positionMm")),-travel*1000000,"passenger switch moves its own glass");
    return 0;
}

fn test_opencar_switches_handles_and_window_on_open_door() {
    let source=tc_opencar("OpenCar-EV1.pcad.ir");if !source {return 0;}
    let path=tc_convert("--pack",source,tc_path("OpenCar-EV1.pcad"));
    ui_open_args(ft_vec_push(tc_cmd("--view-mode"),path),"View mode",1);
    ffi_call(ui_x("XMoveWindow"),ui_dpy,ui_win,0,0,0,0);ui_resize(1440,900);
    let start=view_state();
    ft_require_eq(cg_j_count(j_get(start,"controls")),8,"four windows and four doors");
    ui_click(1075,20);ui_verify("Switches view");view_clear_switch_hover();
    let up=ui_frame(0);
    view_press(817,720,"inst-1726","mate-124");
    let down=view_stopped();
    ft_str_eq(j_string(down,"hoveredInputId"),"inst-1726","stationary pointer still identifies the switch after travel");
    view_clear_switch_hover();
    tc_fields(view_control(down,"mate-124"),"{\"positionMm\":-475,\"motorId\":\"inst-572\"}");
    ft_require_eq(view_moved_z(down,"inst-124"),-475000000,"the front door glass reached its stop");
    ft_require_eq(view_moved_z(down,"inst-870"),493500000,"its attached saddle followed the pane by 475 mm");
    let lowered=ui_frame(0);
    ft_gt(tc_changed(up,lowered,190,115,920,300),50000,"window opening is visible in the rendered model");
    ft_require(tc_region_equal(up,lowered,650,510,970,790),"lowering the pane leaves the trim and switches fixed");
    image_free(up);image_free(lowered);
    view_press(817,720,"inst-1726","mate-124");
    tc_fields(view_control(view_stopped(),"mate-124"),"{\"positionMm\":0}");
    // All three remote switches reach distinct motors through the cabin loom.
    view_press(837,737,"inst-1724","mate-128");
    tc_fields(view_control(view_stopped(),"mate-128"),"{\"positionMm\":-475,\"motorId\":\"inst-586\"}");
    view_press(778,743,"inst-1722","mate-105");
    tc_fields(view_control(view_stopped(),"mate-105"),"{\"positionMm\":-465,\"motorId\":\"inst-600\"}");
    view_press(797,763,"inst-1720","mate-111");
    tc_fields(view_control(view_stopped(),"mate-111"),"{\"positionMm\":-465,\"motorId\":\"inst-614\"}");
    ui_click(1167,19);let reset=view_state();
    tc_expect(j_get(reset,"controls"),j_get(start,"controls"),"all controls reset to entry positions");
    view_press(865,586,"inst-577","mate-123");
    let open=view_stopped();
    tc_fields(view_control(open,"mate-123"),"{\"angleDeg\":-65}");
    view_press(628,417,"inst-1726","mate-124");
    let open_down=view_stopped();
    ft_require_eq(view_moved_z(open,"inst-124")-view_moved_z(open_down,"inst-124"),475000000,"glass slides on the rotated door");
    ft_require_eq(view_moved_z(open,"inst-870")-view_moved_z(open_down,"inst-870"),475000000,"saddle follows on the rotated door");
    ui_key("s");ui_verify("Suspension");
    ui_click(185,55);ui_verify("Speed bump");ui_click(536,735);
    let ride=view_state();
    tc_fields(ride,"{\"study\":\"Speed bump\",\"running\":false}");
    ft_gt(tc_num(tc_get(ride,"vehicle/wheels/FL/strokeMm")),20000000,"car follows suspension study");
    // Status is served just before presentation. Let the software renderer
    // complete that frame before taking the X11 screenshot.
    ui_sync(60);view_state();image_free(ui_frame("vehicle-ev1.png"));
    ui_key("Escape");ui_verify("View mode");
    let restored=view_state();
    tc_expect(j_get(restored,"controls"),j_get(open_down,"controls"),"preserve door and window commands across suspension study");
    ft_eq(view_moved_z(restored,"inst-124"),view_moved_z(open_down,"inst-124"),"glass returns to pose on rotated door");
    // Reselecting the authored view uses the door's new transform. The
    // original screen positions now line up with the controls again.
    ui_click(1075,20);ui_verify("Switches view");
    view_hover_at(817,720,"inst-1726","control camera follows the moved switch bank");
    view_press(865,586,"inst-577","mate-123");
    let closed=view_stopped();
    tc_fields(view_control(closed,"mate-123"),"{\"angleDeg\":0}");
    tc_fields(view_control(closed,"mate-124"),"{\"positionMm\":-475}");
    ui_key("r");
    view_local_switch("Front right",542,628,"inst-1752","mate-128",475);
    view_local_switch("Rear left",566,810,"inst-1778","mate-105",465);
    view_local_switch("Rear right",590,628,"inst-1804","mate-111",465);
    // Even in a very narrow window all controls and Reset remain reachable.
    ui_resize(320,640);ui_click(60,55);
    ft_str_eq(j_string(view_state(),"selected"),"mate-123","cycle from rear right window to first door");
    ui_click(140,55);tc_fields(view_control(view_stopped(),"mate-123"),"{\"angleDeg\":-65}");
    ui_click(146,20);tc_expect(j_get(view_state(),"controls"),j_get(start,"controls"),"compact reset");
    ft_require(!j_value(j_get(view_status(),"unsaved")),"the car remains clean");
    return view_end();
}
