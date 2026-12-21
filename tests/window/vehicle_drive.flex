import "../support/live.flex";
import "../support/vehicle.flex";

fn before_all() {return ui_setup("1920x1200x24");}
fn after_all() {return ui_cleanup();}
fn drive_window() {
    let v=j_get(tc_output(live_cmd("status"),0),"viewMode");
    ft_require(v,"View mode is active");
    ft_require(!j_get(v,"error"),m_cat("Drive preview failed ",j_string(v,"error")));
    return v;
}
fn drive_until(ms) {
    let until=ft_proc_now_ms()+34000;let v=drive_window();
    while j_integer(j_get(v,"vehicle"),"timeMs")<ms && ft_proc_now_ms()<until {
        ui_sync(60);v=drive_window();
    }
    if j_integer(j_get(v,"vehicle"),"timeMs")<ms {
        image_free(ui_frame("drive-timeout.png"));
        m_print(2,m_cat("Reached ms ",m_int(j_integer(j_get(v,"vehicle"),"timeMs"))));
    }
    ft_require(j_integer(j_get(v,"vehicle"),"timeMs")>=ms,"driver simulation advanced");
    return v;
}
fn drive_open(path) {
    ui_open_args(ft_vec_push(tc_cmd("--view-mode"),path),"View mode",1);
    ffi_call(ui_x("XMoveWindow"),ui_dpy,ui_win,0,0,0,0);
    ui_resize(1280,800);ui_key("d");ui_verify("Drive  |  Slalom");
    let v=drive_window();ft_str_eq(j_string(v,"study"),"Slalom","new driving session");
    vt_near(v,"vehicle/timeMs",0,0);
    return 0;
}
fn drive_close() {
    ui_key("Escape");ui_verify("View mode");ft_ok(!j_get(drive_window(),"vehicle"),"Drive releases the solver");
    ui_key("Escape");ui_verify("Assembly");ui_key("Escape");return ui_closed();
}
fn test_opencar_drive_chase_and_manual_override() {
    let path=tc_opencar("OpenCar-EV1.pcad.ir");if !path {return 0;}
    drive_open(path);
    let atRest=ui_frame("drive-start.png");
    ui_key("g");let run=drive_until(1100);
    ft_str_eq(j_string(tc_get(run,"vehicle/course"),"driver"),"demo","demo driver in control");
    ft_gt(vt_num(run,"vehicle/speedKmh"),8000000,"accelerates from rest");
    ui_key("space");ui_sync(200);
    let paused=drive_window();
    let moving=ui_frame("drive-chase.png");
    ft_gt(tc_changed(atRest,moving,80,120,1120,636),500,"road and steering move");
    image_free(atRest);image_free(moving);
    ui_key("c");ui_sync(220);image_free(ui_frame("drive-overhead.png"));
    tc_expect(j_get(drive_window(),"vehicle"),j_get(paused,"vehicle"),"changing camera leaves the paused simulation intact");
    tc_fields(tc_get(paused,"vehicle/eps"),"{\"status\":\"assisting\",\"powered\":true}");
    ui_key("e");ui_sync(120);
    let trip=j_get(drive_window(),"vehicle");
    tc_fields(j_get(trip,"eps"),"{\"status\":\"powerLoss\",\"powered\":false,\"currentA\":0,\"assistNm\":0,\"busW\":0}");
    vt_near(trip,"crankDeg",vt_num(paused,"vehicle/crankDeg"),0);
    vt_near(trip,"eps/energy/electricalErrorJ",0,10);
    image_free(ui_frame("drive-eps-cut.png"));
    ui_hold("s",1);
    let manual=drive_until(j_integer(j_get(paused,"vehicle"),"timeMs")+210);
    ft_str_eq(j_string(tc_get(manual,"vehicle/course"),"driver"),"manual","brake takes over");
    ft_gt(vt_num(manual,"vehicle/brakeNm"),2500000000,"applied brake");
    tc_fields(tc_get(manual,"vehicle/eps"),"{\"status\":\"powerLoss\",\"assistNm\":0}");
    vt_near(manual,"vehicle/driveNm",0,0);
    ui_hold("s",0);ui_key("r");ui_sync(200);
    vt_near(drive_window(),"vehicle/timeMs",0,0);
    tc_fields(tc_get(drive_window(),"vehicle/eps"),"{\"status\":\"assisting\",\"powered\":true}");
    return drive_close();
}

fn drive_after(ms) {
    return drive_until(j_integer(j_get(drive_window(),"vehicle"),"timeMs")+ms);
}
fn test_drive_key_release_drag_focus_loss_and_restart() {
    let path=tc_copy_file(vt_fixture(),tc_path("manual.pcad"));
    ui_open_args(ft_vec_push(tc_cmd("--view-mode"),path),"View mode",1);
    ffi_call(ui_x("XMoveWindow"),ui_dpy,ui_win,0,0,0,0);
    ui_resize(1280,800);ui_click(932,20);ui_verify("Drive  |  Slalom");
    ui_hold("w",1);ui_hold("a",1);
    let turning=drive_until(440);
    ft_gt(vt_num(turning,"vehicle/steerCommandDeg"),11000000,"hold A to steer left");
    vt_near(turning,"vehicle/driveNm",1500000000,1);
    // Equivalent key bindings remain independently held.
    ui_hold("Up",1);ui_hold("w",0);ui_hold("a",0);
    let forward=drive_after(780);
    vt_near(forward,"vehicle/steerCommandDeg",0,1);
    vt_near(forward,"vehicle/driveNm",1500000000,1);
    ui_hold("Right",1);let right=drive_after(280);ui_hold("Right",0);
    ft_lt(vt_num(right,"vehicle/steerCommandDeg"),-6000000,"arrow key steers right");
    ui_drag_begin(1,710,765);
    let drag=drive_after(180);
    ft_gt(vt_num(drag,"vehicle/course/brake"),450000,"drag applies partial braking");
    ft_lt(vt_num(drag,"vehicle/course/brake"),550000,"pointer pressure is proportional");
    vt_near(drag,"vehicle/driveNm",0,0);
    ui_pointer(784,490);ui_drag_end(1);
    let released=drive_after(350);
    vt_near(released,"vehicle/brakeNm",0,0);
    ft_gt(vt_num(released,"vehicle/driveNm"),800000000,"release outside the control returns to the held key");
    ffi_call(ui_x("XSetInputFocus"),ui_dpy,0,2,0,0,0);ui_sync(250);
    let stopped=drive_window();
    tc_fields(stopped,"{\"running\":false}");
    ui_hold("Up",0);ffi_call(ui_x("XSetInputFocus"),ui_dpy,ui_win,2,0,0,0);ui_sync(150);
    tc_expect(j_get(drive_window(),"vehicle"),j_get(stopped,"vehicle"),"focus loss paused all motion");
    ui_key("space");let coast=drive_after(250);
    vt_near(coast,"vehicle/driveNm",0,0);
    ui_key("r");let start=drive_window();vt_near(start,"vehicle/timeMs",0,0);
    ui_drag_begin(1,460,765);
    let steer=drive_after(660);
    ft_lt(vt_num(steer,"vehicle/course/steeringWheelDeg"),-180000000,"steering slider");
    ui_drag_end(1);ui_key("r");ui_resize(650,520);image_free(ui_frame("drive-small.png"));
    ui_resize(1280,800);ui_click(770,20);
    ft_str_eq(j_string(tc_get(drive_until(60),"vehicle/course"),"driver"),"demo","toolbar starts demo");
    ft_ok(tc_files_same(path,vt_fixture()),"live driving did not edit the project");
    return drive_close();
}
