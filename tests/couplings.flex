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

fn test_fractional_bearing_drive_and_invalid_ratio() {
    live_close();live_open(tc_path("bearing.pcad"));
    live_example("linkage");
    let before=live_doc();
    let bad=tc_json("{\"ops\":[{\"op\":\"add_coupling\",\"type\":\"gear\",\"master\":\"JointA\",\"slave\":\"JointB\",\"ratio\":\"wrong\"}]}");
    let rejected=rpc_tool(live_client,"cad_apply",bad);
    ft_ok(j_value(j_get(rejected,"isError")),"invalid gear input cannot turn into a unit ratio");
    tc_expect(live_doc(),before,"invalid coupling leaves the original assembly unchanged");

    let req=tc_json("{\"ops\":[{\"op\":\"add_coupling\",\"type\":\"gear\",\"master\":\"JointA\",\"slave\":\"JointB\",\"ratio\":0.421692282,\"offsetDeg\":0.0000008},{\"op\":\"drive_mate\",\"mate\":\"JointA\",\"angle\":100}]}");
    live_ok(live_call("cad_apply",req));
    let data=j_get(tc_one(j_get(live_doc(),"items"),"type","assembly"),"data");
    let a=tc_one(j_get(data,"mates"),"name","JointA");
    let b=tc_one(j_get(data,"mates"),"name","JointB");
    let cage=tc_one(j_get(data,"actuators"),"mateId",j_string(b,"id"));
    tc_near(j_get(cage,"homeDeg"),42169229,1,"round only after computing the bearing angle");
    tc_near(tc_rotation(data,"ArmB"),42169229,500,"cage follows the fractional ratio");
    live_ok(live_action("{\"op\":\"drive_mate\",\"mate\":\"JointB\",\"angle\":-42.169227}"));
    data=j_get(tc_one(j_get(live_doc(),"items"),"type","assembly"),"data");
    let flange=tc_one(j_get(data,"actuators"),"mateId",j_string(a,"id"));
    tc_near(j_get(flange,"homeDeg"),-100000000,3,"back-drive with the same precision");
    return 0;
}
