import "support/drag.flex";

fn before_all() {return ui_setup("1280x800x24");}
fn after_each() {return live_close();}
fn after_all() {return ui_cleanup();}

fn test_ports_connectors_guides_and_plug_clearance() {
    live_open(tc_path("ports.pcad"));
    let steps=live_scenario("cable-ports");
    live_step(steps,"unconnected");
    tc_issue(live_mrc(),"unconnected_cable_port",1);
    live_step(steps,"mismatched");
    let report=live_mrc();
    tc_issue(report,"cable_connector_mismatch",1);
    tc_issue(report,"unconnected_cable_port",0);
    live_step(steps,"short");
    tc_issue(live_mrc(),"cable_overstretched",1);
    live_step(steps,"valid");
    tc_fields(live_sweep(3),"{\"errorCount\":0,\"collisionCount\":0}");
    live_step(steps,"obstacle");
    tc_issue(live_mrc(),"cable_collision",1);
    live_step(steps,"guide");
    report=live_mrc();
    tc_issue(report,"cable_collision",0);
    tc_issue(report,"cable_bend_radius",0);
    live_step(steps,"bendLimit");
    tc_issue(live_mrc(),"cable_bend_radius",1);
    live_step(steps,"blockedPlug");
    tc_issue(live_mrc(),"plug_approach_blocked",1);
    return 0;
}

fn servo_at(x) {
    let move=tc_json("{\"op\":\"move_occurrence\",\"assembly\":\"ConstLenAsm\",\"instance\":\"Servo\",\"translation\":[0,0,0]}");
    tc_set(move,"translation/0",j_number(x));live_op(move);
    return live_mrc();
}

fn test_fixed_length_slack_warning_and_overstretch() {
    live_open(tc_path("fixed.pcad"));live_example("fixed-length");
    let report=live_mrc();let cable=tc_row(report,"connections",0);
    tc_fields(report,"{\"errorCount\":0,\"warningCount\":0}");
    tc_near(j_get(cable,"arcLengthMm"),75000000,1500000,"75 mm cable at 50 mm");
    ft_lt(tc_num(j_get(cable,"tautLengthMm")),60000000,"available slack at 50 mm");
    report=servo_at(30);cable=tc_row(report,"connections",0);
    tc_near(j_get(cable,"distanceMm"),30000000,499999,"moved to 30 mm");
    tc_fields(report,"{\"errorCount\":0}");
    tc_near(j_get(cable,"arcLengthMm"),75000000,1500000,"75 mm cable at 30 mm");
    report=servo_at(68);
    tc_fields(report,"{\"errorCount\":0}");
    tc_issue(report,"cable_insufficient_slack",1);
    report=servo_at(85);
    tc_issue(report,"cable_overstretched",1);
    ft_gt(tc_num(tc_get(report,"connections/0/tautLengthMm")),75000000,"beyond the cable length");
    return 0;
}

fn tether_orange(c) {
    let r=c>>16;let g=(c>>8)&255;let b=c&255;
    return r>180 && g>65 && g<165 && b<80;
}

fn tether_drag(dx,dy,steps,shot) {
    // The first drag leaves the servo selected. Probe its authored colour
    // without the amber selection tint, and exclude the thin orange cable.
    let probe=tc_path("probe.png");live_capture(probe,"{\"clean\":true}");
    let img=tc_image_read(probe);
    let sx=0;let sy=0;let n=0;
    let y=80;
    while y<image_height(img)-40 {
        let x=220;
        while x<image_width(img)-40 {
            if tether_orange(tc_pixel(img,x,y)) && tether_orange(tc_pixel(img,x-10,y))
                && tether_orange(tc_pixel(img,x+10,y)) && tether_orange(tc_pixel(img,x,y-10))
                && tether_orange(tc_pixel(img,x,y+10)) {sx=sx+x;sy=sy+y;n=n+1;}
            x=x+2;
        }
        y=y+2;
    }
    image_free(img);ft_require(n,"orange tether target visible");
    let cx=sx/n;let cy=sy/n;
    return drag_steps(cx,cy,cx+dx,cy+dy,steps,90,350,shot,steps-1);
}

fn tether_stop(minimum,maximum) {
    let report=live_mrc();let cable=tc_row(report,"connections",0);
    tc_issue(report,"cable_overstretched",0);
    ft_gt(tc_num(j_get(cable,"distanceMm")),minimum,"tether allowed motion");
    ft_le(tc_num(j_get(cable,"tautLengthMm")),maximum,"taut cable stopped drag");
    return cable;
}

fn test_translation_stops_at_taut_cable() {
    live_open(tc_path("slide.pcad"));live_example("tether-slide");tc_wait(250);
    tether_drag(260,0,10,live_output("cables-taut-stop-drag.png"));
    let cable=tether_stop(58000000,76000000);
    ft_le(tc_num(j_get(cable,"distanceMm")),76000000,"translation stayed within cable length");
    return 0;
}

fn test_hinge_stops_at_taut_cable() {
    live_open(tc_path("hinge.pcad"));live_example("tether-hinge");tc_wait(250);
    tether_drag(0,-200,10,0);
    tether_stop(58000000,69000000);
    return 0;
}

fn test_guided_slack_loop_straightens() {
    live_open(tc_path("loop.pcad"));live_example("tether-loop");tc_wait(250);
    tether_drag(280,0,8,0);
    tether_drag(280,0,8,0);
    tether_stop(90000000,105500000);
    return 0;
}

fn test_guide_routes_taut_cable_around_solid_obstacle() {
    live_open(tc_path("obstacle.pcad"));live_example("tether-obstacle");tc_wait(200);
    let report=live_mrc();
    tc_issue(report,"cable_collision",0);
    ft_gt(tc_num(tc_get(report,"connections/0/tautLengthMm")),44000000,"obstacle increased taut length");
    return 0;
}
