import "../support/hardware.flex";
import "../support/drag.flex";

fn after_all() {return hw_cleanup();}

fn jaw_distance(asm,jaw) {return tc_dist(tc_translation(asm,"GripperHead"),tc_translation(asm,jaw));}

fn home_angle(asm,id) {
    let a=tc_find(j_get(asm,"actuators"),"mateId",id);
    ft_require(a,m_cat("actuator for ",id));return tc_num(j_get(a,"homeDeg"));
}

fn unchanged_actuators(before,after,ids) {
    let p=pc_first(tc_json(ids));
    while p {
        let id=j_value(p);
        // A passive joint gains an actuator override only when driven.
        let a=tc_find(j_get(before,"actuators"),"mateId",id);
        let b=tc_find(j_get(after,"actuators"),"mateId",id);
        ft_ok(pc_find(j_get(before,"mates"),id) && pc_find(j_get(after,"mates"),id),id);
        if a || b {ft_lt(cg_abs(home_angle(after,id)-home_angle(before,id)),1000,m_cat("stationary actuator ",id));}
        p=load64(p+24);
    }
    return 0;
}

fn check_steering(asm) {
    ft_gt(cg_abs(home_angle(asm,"mate-20")-22000000),2000000,"left knuckle");
    ft_gt(cg_abs(home_angle(asm,"mate-21")-19030000),1500000,"right knuckle");
    ft_gt(cg_abs(home_angle(asm,"mate-42")-20470000),1500000,"servo horn");
    return 0;
}

fn check_rod_end(asm,name,side) {
    let pos=tc_translation(asm,"AckermannTieRod");
    let angle=tc_num(tc_rotation(asm,"AckermannTieRod"))/1000;
    let bolt=tc_translation(asm,name);
    // Bolt centers are 48.9809445 mm from the rod midpoint.
    let x=tc_num(j_get(pos,"x"))-side*48980945*cg_sin(angle)/1000000-tc_num(j_get(bolt,"x"));
    let y=tc_num(j_get(pos,"y"))+side*48980945*cg_cos(angle)/1000000-tc_num(j_get(bolt,"y"));
    ft_lt(cg_sqrt(x*x+y*y),200000,m_cat("tie rod attached to ",name));
    return 0;
}

fn rapid_drag(x,y,tx,ty,name) {
    let path=live_output(name);let start=ft_proc_now_ms();
    drag_steps(x,y,tx,ty,20,15,200,path,10);
    ft_lt(ft_proc_now_ms()-start,4000,"20-step live drag under four seconds");
    ft_gt(tc_file_size(path),10000,"mid-drag screenshot");
    return 0;
}

fn test_cm5_drag_gripper_steering_and_tie_rod() {
    if !hw_setup("960x640x24") {return 0;}
    live_open(hw_project("puppybot-designs/cm5-native/puppybot-cm5-native.pcad","drag.pcad"));
    live_action("{\"op\":\"set_camera\",\"yaw\":15,\"pitch\":55,\"zoom\":65,\"pan\":[155,15,110]}");
    tc_wait(250);let base=drag_assembly("baseline.json");
    rapid_drag(669,129,609,169,"drag-gripper-jawl.png");
    let grip=drag_assembly("grip.json");
    let left=home_angle(grip,"mate-56");let right=home_angle(grip,"mate-55");
    ft_gt(cg_abs(left),5000000,"left gripper jaw moved");ft_lt(cg_abs(left+right),200000,"geared jaws");
    ft_lt(cg_abs(jaw_distance(grip,"GripperJawL")-jaw_distance(base,"GripperJawL")),100000,"jaw pivot");
    unchanged_actuators(base,grip,"[\"mate-20\",\"mate-21\",\"mate-42\",\"mate-43\",\"mate-14\"]");
    ft_lt(tc_dist(tc_translation(grip,"AckermannTieRod"),tc_translation(base,"AckermannTieRod")),1000,"tie rod stationary");
    ft_lt(tc_dist(tc_translation(grip,"SteerDragLink"),tc_translation(base,"SteerDragLink")),1000,"drag link stationary");
    tc_fields(live_query("{}"),"{\"ok\":true}");live_undo();

    live_action("{\"op\":\"set_camera\",\"yaw\":10,\"pitch\":-80,\"zoom\":105,\"pan\":[55,0,-90]}");
    tc_wait(250);ui_drag_begin(1,618,325);
    let i=1;
    while i<=5 {ui_pointer(618-i*10,325-i*2);ui_sync(20);i=i+1;}
    ui_key("Escape");ui_drag_end(1);
    let cancelled=drag_assembly("cancelled.json");
    ft_lt(cg_abs(home_angle(cancelled,"mate-20")-22000000),10000,"Escape restores steering");

    rapid_drag(618,325,550,315,"drag-ackermann-live.png");
    let steer=drag_assembly("steer.json");
    check_steering(steer);unchanged_actuators(base,steer,"[\"mate-55\",\"mate-56\"]");
    check_rod_end(steer,"TiePivotBoltL",1);check_rod_end(steer,"TiePivotBoltR",-1);
    ft_lt(cg_abs(jaw_distance(steer,"GripperJawR")-jaw_distance(base,"GripperJawR")),100000,"right jaw attached");
    ft_lt(cg_abs(jaw_distance(steer,"GripperJawL")-jaw_distance(base,"GripperJawL")),100000,"left jaw attached");
    live_undo();drag_steps(450,372,515,378,12,15,200,0,0);
    return check_steering(drag_assembly("tie-rod.json"));
}
