import "../support/hardware.flex";

fn after_all() {return hw_cleanup();}

fn test_cm5_robot_step_board_analysis_clearances_and_front_axle_section() {
    if !hw_setup("990x720x24") {return 0;}
    let robot=hw_cm5();
    let stack=hw_project("puppybot-designs/cm5-stack/cm5-stack.pcad","cm5-stack.pcad");
    ft_ok(tc_get(tc_document(stack),"items"),"CM5 stack opens");
    let step=tc_convert("--export",robot,tc_path("cm5-native-full.step"));
    ft_gt(tc_file_size(step),2*1024*1024,"full robot STEP over 2 MiB");
    tc_file_has(step,"END-ISO-10303-21;");

    live_open(robot);
    let nets=tc_get(live_doc(),"electrical/nets");
    let drc=j_get(live_board(),"drc");
    ft_require(j_get(drc,"status"),"native PCB DRC status");
    ft_gt(j_integer(drc,"trackCount"),0,"routed PCB");ft_gt(j_integer(drc,"viaCount"),0,"vias");
    ft_ok(j_get(drc,"unroutedCount") && j_get(drc,"errorCount"),"DRC counts available");
    let net=pc_first(tc_json("[\"5V\",\"+5V\",\"VCC_SYSIN\",\"5V_CM5\",\"V5_CM5\"]"));
    while net && !tc_find(nets,"name",j_value(net)) {net=load64(net+24);}
    if net {
        let q=tc_json("{\"include_pdn\":true,\"pdn\":{\"fromRef\":\"L2\",\"toRef\":\"M1\",\"gridMm\":0.5}}");
        cg_j_text(j_get(q,"pdn"),"net",j_value(net));
        ft_ok(tc_get(live_call("cad_query",q),"pdn/status"),"native power analysis");
    }else {ft_gt(cg_j_count(nets),0,"CM5 power net inventory");}

    let target=pc_first(tc_json("[\"SteerServoBody\",\"UpperDeck\",\"Battery3S\"]"));
    while target {
        let args=tc_json("{\"a\":\"PuppyBotCM5Carrier\",\"clearance\":true}");
        cg_j_text(args,"b",j_value(target));
        let m=live_call("cad_measure",args);
        ft_ge(tc_num(j_get(m,"minClearanceMm")),0,j_value(target));target=load64(target+24);
    }
    let svg=live_output("cm5-wheel-section.svg");
    let op=tc_json("{\"op\":\"export_section\",\"axis\":\"X\",\"offsetMm\":92,\"title\":\"PuppyBot CM5 Front Axle & Wheels (X = 92 mm)\"}");
    cg_j_text(op,"out",svg);live_op(op);
    let section=j_get(live_query("{\"include_section\":true,\"axis\":\"X\",\"offsetMm\":92}"),"section");
    ft_gt(j_integer(section,"segmentCount"),10,"front axle cross section");
    ft_str_has(tc_read(svg),"<svg","section SVG");
    let png=live_output("cm5-studio.png");
    live_capture(png,"{\"yaw\":36,\"pitch\":22,\"zoom\":145,\"pan\":[10,0,45],\"studio\":true}");
    image_free(tc_image_read(png));return 0;
}
