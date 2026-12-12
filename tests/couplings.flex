import "support/live.flex";

fn before_all() {return live_setup("990x720x24");}
fn after_all() {return live_cleanup();}

fn check_arms(deg_a,deg_b) {
    let asm=live_assembly("rotation.json");
    tc_near(tc_rotation(asm,"ArmA"),deg_a*1000000,49999,"Arm A angle");
    tc_near(tc_rotation(asm,"ArmB"),deg_b*1000000,49999,"Arm B angle");
    return asm;
}

fn test_gear_drive_back_drive_animation_and_four_bar_replacement() {
    live_example("linkage");live_example("gear-pair");
    check_arms(25,-25);
    live_apply("{\"save\":true,\"ops\":[{\"op\":\"drive_mate\",\"mate\":\"JointB\",\"angle\":-15}]}");
    check_arms(15,-15);
    live_example("gear-animation");
    let objects=j_get(live_query("{}"),"objects");
    let a=tc_named(objects,"ArmA");let b=tc_named(objects,"ArmB");
    ft_lt(cg_abs(tc_num(tc_get(a,"minMm/0"))+tc_num(tc_get(b,"maxMm/0"))),1000000,"symmetric gear tips in X");
    ft_lt(cg_abs(tc_num(tc_get(a,"maxMm/1"))-tc_num(tc_get(b,"maxMm/1"))),1000000,"equal reach in Y");
    live_example("four-bar");
    let asm=check_arms(-20,-20);
    tc_near(tc_rotation(asm,"CouplerOcc"),0,49999,"parallelogram keeps link level");
    return 0;
}
