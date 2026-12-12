import "../support/hardware.flex";

fn after_all() {return hw_cleanup();}

fn test_puppybot_six_cables_and_collision_free_joint_sweep() {
    if !hw_setup("1280x800x24") {return 0;}
    live_open(hw_robot());
    let report=live_sweep(4);
    tc_expect(j_get(report,"collisionCount"),j_number(0),"PuppyBot mesh collisions across four samples");
    let cables=tc_select(j_get(report,"connections"),"kind","cable");
    ft_eq(cg_j_count(cables),6,"six cable connections");
    let c=pc_first(cables);
    while c {
        let name=j_string(c,"name");
        ft_str_eq(j_string(c,"status"),"passed",name);
        if j_value(j_get(c,"flex")) {
            ft_ge(tc_num(j_get(c,"minBendRadiusMm")),6000000,m_cat(name," bend radius"));
            let length=tc_num(j_get(c,"lengthMm"));ft_gt(length,0,m_cat(name," length"));
            tc_near(j_get(c,"arcLengthMm"),length,1500000,m_cat(name," arc length"));
            ft_le(tc_num(j_get(c,"tautLengthMm")),length,m_cat(name," taut length"));
        }
        c=load64(c+24);
    }
    let codes=tc_json("[\"unconnected_cable_port\",\"cable_overstretched\",\"cable_connector_mismatch\",\"missing_cable_body\",\"cable_endpoint_detached\",\"plug_approach_blocked\",\"cable_collision\",\"cable_bend_radius\",\"cable_insufficient_slack\"]");
    let code=pc_first(codes);
    while code {
        ft_ok(!tc_has_issue(report,j_value(code)),j_value(code));code=load64(code+24);
    }
    return 0;
}
