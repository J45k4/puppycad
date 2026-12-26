// Headless CLI tests for strict cable validation (MRC) and 3D cable autorouting.
import "support/cli.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn ca_new_project(name,ops_json) {
    let path=tc_write(tc_path(name),tc_read(tc_arm));
    let out=tc_input(tc_project(path,"apply -"),ops_json,0);
    tc_fields(out,"{\"ok\":true,\"saved\":true}");
    return path;
}

fn ca_apply(path,ops_json) {
    let out=tc_input(tc_project(path,"apply -"),ops_json,0);
    tc_fields(out,"{\"ok\":true}");
    return out;
}

fn ca_mrc(path,opts) {
    let resp=tc_output(tc_args(tc_project(path,"query --mrc"),opts),0);
    return j_get(resp,"mrc");
}

fn ca_two_boxes_ops(port_a_json,guides_json,extra_rules_json,extra_ops_json,len_field_json) {
    let b=m_buffer();
    m_text(b,"[");
    m_text(b,"{\"op\":\"create_part\",\"name\":\"CtrlBox\"},");
    m_text(b,"{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S1\"},");
    m_text(b,"{\"op\":\"add_rectangle\",\"sketch\":\"S1\",\"cx\":0,\"cy\":0,\"width\":20,\"height\":20},");
    m_text(b,"{\"op\":\"extrude\",\"name\":\"B1\",\"sketch\":\"S1\",\"profile\":1,\"depth\":20,\"endCondition\":\"blind\"},");
    m_text(b,"{\"op\":\"create_part\",\"name\":\"ServoBox\"},");
    m_text(b,"{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S2\"},");
    m_text(b,"{\"op\":\"add_rectangle\",\"sketch\":\"S2\",\"cx\":0,\"cy\":0,\"width\":20,\"height\":20},");
    m_text(b,"{\"op\":\"extrude\",\"name\":\"B2\",\"sketch\":\"S2\",\"profile\":1,\"depth\":20,\"endCondition\":\"blind\"},");
    m_text(b,"{\"op\":\"create_assembly\",\"name\":\"CableAsm\"},");
    m_text(b,"{\"op\":\"insert_occurrence\",\"assembly\":\"CableAsm\",\"part\":\"CtrlBox\",\"name\":\"Ctrl\",\"translation\":[0,0,0]},");
    m_text(b,"{\"op\":\"ground_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"Ctrl\"},");
    m_text(b,"{\"op\":\"set_collision\",\"assembly\":\"CableAsm\",\"instance\":\"Ctrl\",\"enabled\":true},");
    m_text(b,"{\"op\":\"insert_occurrence\",\"assembly\":\"CableAsm\",\"part\":\"ServoBox\",\"name\":\"Servo\",\"translation\":[60,0,0]},");
    m_text(b,"{\"op\":\"ground_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"Servo\"},");
    m_text(b,"{\"op\":\"set_collision\",\"assembly\":\"CableAsm\",\"instance\":\"Servo\",\"enabled\":true},");
    if m_len(extra_ops_json) {m_text(b,extra_ops_json);m_text(b,",");}
    m_text(b,"{\"op\":\"set_mech_rules\",\"checkCables\":true,\"checkBom\":false,\"checkSupport\":false");
    if m_len(extra_rules_json) {m_text(b,",");m_text(b,extra_rules_json);}
    m_text(b,"},");
    m_text(b,port_a_json);m_text(b,",");
    m_text(b,"{\"op\":\"add_mount_interface\",\"part\":\"ServoBox\",\"name\":\"BusIn\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[-10,0,10],\"axis\":[-1,0,0],\"uAxis\":[0,0,1]},");
    m_text(b,"{\"op\":\"add_mech_connection\",\"assembly\":\"CableAsm\",\"name\":\"Bus\",\"kind\":\"cable\",\"a\":{\"instance\":\"Ctrl\",\"interface\":\"BusOut\"},\"b\":{\"instance\":\"Servo\",\"interface\":\"BusIn\"},\"flex\":true,\"diameterMm\":3");
    if m_len(len_field_json) {m_text(b,",");m_text(b,len_field_json);}
    if m_len(guides_json) {m_text(b,",\"guides\":");m_text(b,guides_json);}
    m_text(b,"}]");
    return m_data(b);
}

fn test_cable_validation_catches_buried_and_detached_ports() {
    // 1. Buried 1.5 mm inside CtrlBox
    let pa_buried="{\"op\":\"add_mount_interface\",\"part\":\"CtrlBox\",\"name\":\"BusOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[8.5,0,10],\"axis\":[1,0,0],\"uAxis\":[0,0,1]}";
    let p=ca_new_project("port-buried.json",ca_two_boxes_ops(pa_buried,"","","","\"maxLengthMm\":90"));
    let r=ca_mrc(p,"");
    tc_issue(r,"cable_port_buried",1);

    // 2. Seated on outer face but axis points inward into CtrlBox
    let pa_inward="{\"op\":\"add_mount_interface\",\"part\":\"CtrlBox\",\"name\":\"BusOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[10,0,10],\"axis\":[-1,0,0],\"uAxis\":[0,0,1]}";
    ca_apply(p,m_cat("[",m_cat(pa_inward,"]")));
    r=ca_mrc(p,"");
    tc_issue(r,"cable_port_buried",1);

    // 3. Floating 10 mm off CtrlBox outer face -> warning by default, error with strictCableSeating
    let pa_float="{\"op\":\"add_mount_interface\",\"part\":\"CtrlBox\",\"name\":\"BusOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[20,0,10],\"axis\":[1,0,0],\"uAxis\":[0,0,1]}";
    ca_apply(p,m_cat("[",m_cat(pa_float,"]")));
    r=ca_mrc(p,"");
    tc_issue(r,"cable_port_buried",0);
    tc_issue(r,"cable_port_detached",1);
    tc_fields(r,"{\"errorCount\":0}");
    ca_apply(p,"[{\"op\":\"set_mech_rules\",\"strictCableSeating\":true}]");
    r=ca_mrc(p,"");
    tc_issue(r,"cable_port_detached",1);
    ft_gt(j_integer(r,"errorCount"),0,"strictCableSeating upgrades detached port to error");

    // 4. Clean seated outward port
    let pa_ok="{\"op\":\"add_mount_interface\",\"part\":\"CtrlBox\",\"name\":\"BusOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[10,0,10],\"axis\":[1,0,0],\"uAxis\":[0,0,1]}";
    ca_apply(p,m_cat("[",m_cat(pa_ok,"]")));
    r=ca_mrc(p,"");
    tc_issue(r,"cable_port_buried",0);
    tc_issue(r,"cable_port_detached",0);
    tc_fields(r,"{\"errorCount\":0,\"warningCount\":0}");
    return 0;
}

fn test_cable_validation_catches_buried_and_floating_guides() {
    let obs="{\"op\":\"create_part\",\"name\":\"ObsBox\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"OS\"},{\"op\":\"add_rectangle\",\"sketch\":\"OS\",\"cx\":0,\"cy\":0,\"width\":10,\"height\":10},{\"op\":\"extrude\",\"name\":\"OB\",\"sketch\":\"OS\",\"profile\":1,\"depth\":10,\"endCondition\":\"blind\"},{\"op\":\"insert_occurrence\",\"assembly\":\"CableAsm\",\"part\":\"ObsBox\",\"name\":\"Obs1\",\"translation\":[30,0,5]},{\"op\":\"ground_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"Obs1\"},{\"op\":\"set_collision\",\"assembly\":\"CableAsm\",\"instance\":\"Obs1\",\"enabled\":true}";
    let pa_ok="{\"op\":\"add_mount_interface\",\"part\":\"CtrlBox\",\"name\":\"BusOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[10,0,10],\"axis\":[1,0,0],\"uAxis\":[0,0,1]}";

    // Guide buried inside Obs1
    let p=ca_new_project("guide-buried.json",ca_two_boxes_ops(pa_ok,"[{\"instance\":\"Ctrl\",\"point\":[30,0,10]}]","",obs,"\"maxLengthMm\":100"));
    let r=ca_mrc(p,"");
    tc_issue(r,"cable_guide_buried",1);

    // Guide floating 30 mm away: legacy (maxCableGuideOffsetMm=0) allows it
    ca_apply(p,"[{\"op\":\"add_mech_connection\",\"assembly\":\"CableAsm\",\"name\":\"Bus\",\"kind\":\"cable\",\"a\":{\"instance\":\"Ctrl\",\"interface\":\"BusOut\"},\"b\":{\"instance\":\"Servo\",\"interface\":\"BusIn\"},\"flex\":true,\"diameterMm\":3,\"maxLengthMm\":160,\"guides\":[{\"instance\":\"Ctrl\",\"point\":[30,40,10]}]}]");
    r=ca_mrc(p,"");
    tc_issue(r,"cable_guide_buried",0);
    tc_issue(r,"cable_guide_detached",0);

    // Enable maxCableGuideOffsetMm: 10 -> warning, strictCableSeating -> error
    ca_apply(p,"[{\"op\":\"set_mech_rules\",\"maxCableGuideOffsetMm\":10}]");
    r=ca_mrc(p,"");
    tc_issue(r,"cable_guide_detached",1);
    tc_fields(r,"{\"errorCount\":0}");
    ca_apply(p,"[{\"op\":\"set_mech_rules\",\"strictCableSeating\":true}]");
    r=ca_mrc(p,"");
    tc_issue(r,"cable_guide_detached",1);
    ft_gt(j_integer(r,"errorCount"),0,"strictCableSeating upgrades floating guide to error");

    // Missing guide instance
    ca_apply(p,"[{\"op\":\"add_mech_connection\",\"assembly\":\"CableAsm\",\"name\":\"Bus\",\"kind\":\"cable\",\"a\":{\"instance\":\"Ctrl\",\"interface\":\"BusOut\"},\"b\":{\"instance\":\"Servo\",\"interface\":\"BusIn\"},\"flex\":true,\"diameterMm\":3,\"maxLengthMm\":160,\"guides\":[{\"instance\":\"Ghost\",\"point\":[30,15,10]}]}]");
    r=ca_mrc(p,"");
    tc_issue(r,"cable_guide_missing_instance",1);
    return 0;
}

fn test_cable_validation_catches_close_neighbor_near_port() {
    // 1 mm thick wall seated 1.0..2.0 mm in front of CtrlBox BusOut (inside old 2.5 mm trim).
    let wall="{\"op\":\"create_part\",\"name\":\"WallPart\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"WS\"},{\"op\":\"add_rectangle\",\"sketch\":\"WS\",\"cx\":0,\"cy\":0,\"width\":1,\"height\":12},{\"op\":\"extrude\",\"name\":\"WB\",\"sketch\":\"WS\",\"profile\":1,\"depth\":12,\"endCondition\":\"blind\"},{\"op\":\"insert_occurrence\",\"assembly\":\"CableAsm\",\"part\":\"WallPart\",\"name\":\"Wall\",\"translation\":[11.5,0,4]},{\"op\":\"ground_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"Wall\"},{\"op\":\"set_collision\",\"assembly\":\"CableAsm\",\"instance\":\"Wall\",\"enabled\":true}";
    let pa_ok="{\"op\":\"add_mount_interface\",\"part\":\"CtrlBox\",\"name\":\"BusOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[10,0,10],\"axis\":[1,0,0],\"uAxis\":[0,0,1]}";
    let p=ca_new_project("stub-hit.json",ca_two_boxes_ops(pa_ok,"","",wall,"\"maxLengthMm\":90"));
    let r=ca_mrc(p,"");
    tc_issue(r,"cable_collision",1);
    return 0;
}

fn test_auto_route_cables_routes_around_obstacle_and_sizes_length() {
    let obs="{\"op\":\"create_part\",\"name\":\"ObsBox\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"OS\"},{\"op\":\"add_rectangle\",\"sketch\":\"OS\",\"cx\":0,\"cy\":0,\"width\":14,\"height\":14},{\"op\":\"extrude\",\"name\":\"OB\",\"sketch\":\"OS\",\"profile\":1,\"depth\":24,\"endCondition\":\"blind\"},{\"op\":\"insert_occurrence\",\"assembly\":\"CableAsm\",\"part\":\"ObsBox\",\"name\":\"Obs1\",\"translation\":[30,0,-2]},{\"op\":\"ground_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"Obs1\"},{\"op\":\"set_collision\",\"assembly\":\"CableAsm\",\"instance\":\"Obs1\",\"enabled\":true}";
    let pa_ok="{\"op\":\"add_mount_interface\",\"part\":\"CtrlBox\",\"name\":\"BusOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[10,0,10],\"axis\":[1,0,0],\"uAxis\":[0,0,1]}";
    let p=ca_new_project("route-obs.json",ca_two_boxes_ops(pa_ok,"","",obs,"\"maxLengthMm\":35"));
    let before=ca_mrc(p,"");
    tc_issue(before,"cable_collision",1);
    tc_issue(before,"cable_overstretched",1);

    let rep=tc_output(tc_project(p,"route-cables {\"clearanceMm\":2,\"minSlackMm\":8,\"autoLength\":true} --save"),0);
    tc_fields(rep,"{\"ok\":true,\"saved\":true,\"routed\":1,\"failed\":0}");
    let crow=tc_row(rep,"cables",0);
    ft_gt(j_integer(crow,"guides"),0,"autorouter added guide waypoints");

    let after=ca_mrc(p,"");
    tc_fields(after,"{\"errorCount\":0,\"collisionCount\":0}");
    tc_issue(after,"cable_collision",0);
    tc_issue(after,"cable_overstretched",0);
    tc_issue(after,"cable_bend_radius",0);
    return 0;
}

fn test_auto_route_cables_snaps_buried_ports_and_anchors_guides() {
    let obs="{\"op\":\"create_part\",\"name\":\"ObsBox\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"OS\"},{\"op\":\"add_rectangle\",\"sketch\":\"OS\",\"cx\":0,\"cy\":0,\"width\":14,\"height\":14},{\"op\":\"extrude\",\"name\":\"OB\",\"sketch\":\"OS\",\"profile\":1,\"depth\":24,\"endCondition\":\"blind\"},{\"op\":\"insert_occurrence\",\"assembly\":\"CableAsm\",\"part\":\"ObsBox\",\"name\":\"Obs1\",\"translation\":[30,0,-2]},{\"op\":\"ground_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"Obs1\"},{\"op\":\"set_collision\",\"assembly\":\"CableAsm\",\"instance\":\"Obs1\",\"enabled\":true}";
    // Start with buried, inward-pointing port on CtrlBox AND floating port on ServoBox.
    let ops="[{\"op\":\"create_part\",\"name\":\"CtrlBox\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S1\"},{\"op\":\"add_rectangle\",\"sketch\":\"S1\",\"cx\":0,\"cy\":0,\"width\":20,\"height\":20},{\"op\":\"extrude\",\"name\":\"B1\",\"sketch\":\"S1\",\"profile\":1,\"depth\":20,\"endCondition\":\"blind\"},{\"op\":\"create_part\",\"name\":\"ServoBox\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S2\"},{\"op\":\"add_rectangle\",\"sketch\":\"S2\",\"cx\":0,\"cy\":0,\"width\":20,\"height\":20},{\"op\":\"extrude\",\"name\":\"B2\",\"sketch\":\"S2\",\"profile\":1,\"depth\":20,\"endCondition\":\"blind\"},{\"op\":\"create_assembly\",\"name\":\"CableAsm\"},{\"op\":\"insert_occurrence\",\"assembly\":\"CableAsm\",\"part\":\"CtrlBox\",\"name\":\"Ctrl\",\"translation\":[0,0,0]},{\"op\":\"ground_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"Ctrl\"},{\"op\":\"set_collision\",\"assembly\":\"CableAsm\",\"instance\":\"Ctrl\",\"enabled\":true},{\"op\":\"insert_occurrence\",\"assembly\":\"CableAsm\",\"part\":\"ServoBox\",\"name\":\"Servo\",\"translation\":[60,0,0]},{\"op\":\"ground_occurrence\",\"assembly\":\"CableAsm\",\"instance\":\"Servo\"},{\"op\":\"set_collision\",\"assembly\":\"CableAsm\",\"instance\":\"Servo\",\"enabled\":true},";
    ops=m_cat(ops,obs);
    ops=m_cat(ops,",{\"op\":\"set_mech_rules\",\"checkCables\":true,\"checkBom\":false,\"checkSupport\":false,\"strictCableSeating\":true,\"maxCableGuideOffsetMm\":10},");
    ops=m_cat(ops,"{\"op\":\"add_mount_interface\",\"part\":\"CtrlBox\",\"name\":\"BusOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[8,0,10],\"axis\":[-1,0,0],\"uAxis\":[0,0,1]},");
    ops=m_cat(ops,"{\"op\":\"add_mount_interface\",\"part\":\"ServoBox\",\"name\":\"BusIn\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[-20,0,10],\"axis\":[-1,0,0],\"uAxis\":[0,0,1]},");
    ops=m_cat(ops,"{\"op\":\"add_mech_connection\",\"assembly\":\"CableAsm\",\"name\":\"Bus\",\"kind\":\"cable\",\"a\":{\"instance\":\"Ctrl\",\"interface\":\"BusOut\"},\"b\":{\"instance\":\"Servo\",\"interface\":\"BusIn\"},\"flex\":true,\"diameterMm\":3,\"maxLengthMm\":40}]");
    let p=ca_new_project("snap-anchor.json",ops);
    let before=ca_mrc(p,"");
    tc_issue(before,"cable_port_buried",1);
    tc_issue(before,"cable_port_detached",1);

    ca_apply(p,"[{\"op\":\"auto_route_cables\",\"assembly\":\"CableAsm\",\"snapPorts\":true,\"anchorToSurface\":true,\"maxGuideOffsetMm\":10,\"minSlackMm\":8}]");
    let after=ca_mrc(p,"");
    tc_issue(after,"cable_port_buried",0);
    tc_issue(after,"cable_port_detached",0);
    tc_issue(after,"cable_guide_buried",0);
    tc_issue(after,"cable_guide_detached",0);
    tc_fields(after,"{\"errorCount\":0,\"warningCount\":0}");
    return 0;
}

fn test_auto_route_cables_sizes_across_animation_sweep() {
    let ops="[";
    ops=m_cat(ops,"{\"op\":\"create_part\",\"name\":\"BasePart\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"BS\"},{\"op\":\"add_rectangle\",\"sketch\":\"BS\",\"cx\":0,\"cy\":0,\"width\":30,\"height\":30},{\"op\":\"extrude\",\"name\":\"BB\",\"sketch\":\"BS\",\"profile\":1,\"depth\":10,\"endCondition\":\"blind\"},");
    ops=m_cat(ops,"{\"op\":\"create_part\",\"name\":\"ArmPart\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"AS\"},{\"op\":\"add_rectangle\",\"sketch\":\"AS\",\"cx\":30,\"cy\":0,\"width\":70,\"height\":16},{\"op\":\"extrude\",\"name\":\"AB\",\"sketch\":\"AS\",\"profile\":1,\"depth\":10,\"endCondition\":\"blind\"},");
    ops=m_cat(ops,"{\"op\":\"create_assembly\",\"name\":\"HingeAsm\"},");
    ops=m_cat(ops,"{\"op\":\"insert_occurrence\",\"assembly\":\"HingeAsm\",\"part\":\"BasePart\",\"name\":\"Base\",\"translation\":[0,0,0]},");
    ops=m_cat(ops,"{\"op\":\"ground_occurrence\",\"assembly\":\"HingeAsm\",\"instance\":\"Base\"},");
    ops=m_cat(ops,"{\"op\":\"insert_occurrence\",\"assembly\":\"HingeAsm\",\"part\":\"ArmPart\",\"name\":\"Arm\",\"translation\":[0,0,12]},");
    ops=m_cat(ops,"{\"op\":\"add_mate\",\"assembly\":\"HingeAsm\",\"name\":\"ArmPivot\",\"type\":\"revolute\",\"a\":{\"instance\":\"Base\",\"position\":[0,0,11],\"rotation\":[0,0,0]},\"b\":{\"instance\":\"Arm\",\"position\":[0,0,-1],\"rotation\":[0,0,0]},\"limits\":[-90,90]},");
    ops=m_cat(ops,"{\"op\":\"create_animation\",\"assembly\":\"HingeAsm\",\"name\":\"OpenArm\",\"durationMs\":1000},");
    ops=m_cat(ops,"{\"op\":\"set_keyframe\",\"assembly\":\"HingeAsm\",\"animation\":\"OpenArm\",\"mate\":\"ArmPivot\",\"t\":0,\"angle\":0},");
    ops=m_cat(ops,"{\"op\":\"set_keyframe\",\"assembly\":\"HingeAsm\",\"animation\":\"OpenArm\",\"mate\":\"ArmPivot\",\"t\":1000,\"angle\":90},");
    ops=m_cat(ops,"{\"op\":\"set_mech_rules\",\"checkCables\":true,\"checkBom\":false,\"checkSupport\":false,\"minClearanceMm\":0},");
    ops=m_cat(ops,"{\"op\":\"add_mount_interface\",\"part\":\"BasePart\",\"name\":\"BasePort\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[0,-15,5],\"axis\":[0,-1,0],\"uAxis\":[0,0,1]},");
    ops=m_cat(ops,"{\"op\":\"add_mount_interface\",\"part\":\"ArmPart\",\"name\":\"ArmPort\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[55,-8,5],\"axis\":[0,-1,0],\"uAxis\":[0,0,1]},");
    ops=m_cat(ops,"{\"op\":\"add_mech_connection\",\"assembly\":\"HingeAsm\",\"name\":\"ArmCable\",\"kind\":\"cable\",\"a\":{\"instance\":\"Base\",\"interface\":\"BasePort\"},\"b\":{\"instance\":\"Arm\",\"interface\":\"ArmPort\"},\"lengthMm\":45,\"flex\":true,\"diameterMm\":3}]");
    let p=ca_new_project("route-anim.json",ops);
    let rep=tc_output(tc_project(p,"route-cables {\"animations\":[\"OpenArm\"],\"sweepSamples\":7,\"minSlackMm\":8,\"autoLength\":true} --save"),0);
    tc_fields(rep,"{\"ok\":true,\"saved\":true,\"routed\":1,\"failed\":0}");
    let len_nm=tc_num(tc_get(rep,"cables/0/lengthMm"));
    let worst_taut_nm=tc_num(tc_get(rep,"cables/0/worstTautMm"));
    ft_gt(len_nm,worst_taut_nm,"sized lengthMm exceeds worst swept taut length");
    ft_gt(len_nm,75000000,"sized lengthMm covers 90 deg stretched arm plus slack");

    let swept=ca_mrc(p,"--animation OpenArm --samples 7");
    tc_fields(swept,"{\"errorCount\":0}");
    tc_issue(swept,"cable_overstretched",0);
    tc_issue(swept,"cable_collision",0);
    return 0;
}

fn test_auto_route_cables_unburies_neighbor_blocked_port_without_regressing_clean_cables() {
    let ops="[";
    ops=m_cat(ops,"{\"op\":\"create_part\",\"name\":\"InnerBox\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"IS\"},{\"op\":\"add_rectangle\",\"sketch\":\"IS\",\"cx\":0,\"cy\":0,\"width\":20,\"height\":20},{\"op\":\"extrude\",\"name\":\"IB\",\"sketch\":\"IS\",\"profile\":1,\"depth\":20,\"endCondition\":\"blind\"},");
    ops=m_cat(ops,"{\"op\":\"create_part\",\"name\":\"ShieldBox\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"SS\"},{\"op\":\"add_rectangle\",\"sketch\":\"SS\",\"cx\":0,\"cy\":0,\"width\":10,\"height\":20},{\"op\":\"extrude\",\"name\":\"SB\",\"sketch\":\"SS\",\"profile\":1,\"depth\":20,\"endCondition\":\"blind\"},");
    ops=m_cat(ops,"{\"op\":\"create_part\",\"name\":\"TargetBox\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"TS\"},{\"op\":\"add_rectangle\",\"sketch\":\"TS\",\"cx\":0,\"cy\":0,\"width\":20,\"height\":20},{\"op\":\"extrude\",\"name\":\"TB\",\"sketch\":\"TS\",\"profile\":1,\"depth\":20,\"endCondition\":\"blind\"},");
    ops=m_cat(ops,"{\"op\":\"create_assembly\",\"name\":\"NbAsm\"},");
    ops=m_cat(ops,"{\"op\":\"insert_occurrence\",\"assembly\":\"NbAsm\",\"part\":\"InnerBox\",\"name\":\"Inner\",\"translation\":[0,0,0]},{\"op\":\"ground_occurrence\",\"assembly\":\"NbAsm\",\"instance\":\"Inner\"},{\"op\":\"set_collision\",\"assembly\":\"NbAsm\",\"instance\":\"Inner\",\"enabled\":true},");
    ops=m_cat(ops,"{\"op\":\"insert_occurrence\",\"assembly\":\"NbAsm\",\"part\":\"ShieldBox\",\"name\":\"Shield\",\"translation\":[15,0,0]},{\"op\":\"ground_occurrence\",\"assembly\":\"NbAsm\",\"instance\":\"Shield\"},{\"op\":\"set_collision\",\"assembly\":\"NbAsm\",\"instance\":\"Shield\",\"enabled\":true},");
    ops=m_cat(ops,"{\"op\":\"insert_occurrence\",\"assembly\":\"NbAsm\",\"part\":\"TargetBox\",\"name\":\"Target\",\"translation\":[70,0,0]},{\"op\":\"ground_occurrence\",\"assembly\":\"NbAsm\",\"instance\":\"Target\"},{\"op\":\"set_collision\",\"assembly\":\"NbAsm\",\"instance\":\"Target\",\"enabled\":true},");
    ops=m_cat(ops,"{\"op\":\"set_mech_rules\",\"checkCables\":true,\"checkBom\":false,\"checkSupport\":false,\"minClearanceMm\":0},");
    ops=m_cat(ops,"{\"op\":\"add_mount_interface\",\"part\":\"InnerBox\",\"name\":\"BuriedOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[10,0,10],\"axis\":[1,0,0],\"uAxis\":[0,0,1]},");
    ops=m_cat(ops,"{\"op\":\"add_mount_interface\",\"part\":\"TargetBox\",\"name\":\"TargetIn\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[-10,0,10],\"axis\":[-1,0,0],\"uAxis\":[0,0,1]},");
    ops=m_cat(ops,"{\"op\":\"add_mount_interface\",\"part\":\"InnerBox\",\"name\":\"CleanOut\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[0,14,10],\"axis\":[0,1,0],\"uAxis\":[0,0,1]},");
    ops=m_cat(ops,"{\"op\":\"add_mount_interface\",\"part\":\"TargetBox\",\"name\":\"CleanIn\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"Molex_3P\",\"required\":true,\"origin\":[0,10,10],\"axis\":[0,1,0],\"uAxis\":[0,0,1]},");
    ops=m_cat(ops,"{\"op\":\"add_mech_connection\",\"assembly\":\"NbAsm\",\"name\":\"BuriedLink\",\"kind\":\"cable\",\"a\":{\"instance\":\"Inner\",\"interface\":\"BuriedOut\"},\"b\":{\"instance\":\"Target\",\"interface\":\"TargetIn\"},\"flex\":true,\"diameterMm\":3,\"maxLengthMm\":140},");
    ops=m_cat(ops,"{\"op\":\"add_mech_connection\",\"assembly\":\"NbAsm\",\"name\":\"CleanLink\",\"kind\":\"cable\",\"a\":{\"instance\":\"Inner\",\"interface\":\"CleanOut\"},\"b\":{\"instance\":\"Target\",\"interface\":\"CleanIn\"},\"flex\":true,\"diameterMm\":3,\"lengthMm\":120}]");
    let p=ca_new_project("route-nb-port.json",ops);
    let before=ca_mrc(p,"");
    tc_issue(before,"cable_port_buried",1);
    tc_issue(before,"cable_collision",1);
    tc_issue(before,"cable_port_detached",1);

    let rep=tc_output(tc_project(p,"route-cables {\"fixBadPorts\":true,\"clearanceMm\":2,\"minSlackMm\":8,\"autoLength\":true} --save"),0);
    tc_fields(rep,"{\"ok\":true,\"saved\":true,\"routed\":2,\"failed\":0}");
    let clean_len=tc_num(tc_get(rep,"cables/1/lengthMm"));
    ft_ge(clean_len,120000000,"CleanLink keeps generous lengthMm >= 120 mm");

    let after=ca_mrc(p,"");
    tc_fields(after,"{\"errorCount\":0}");
    tc_issue(after,"cable_port_buried",0);
    tc_issue(after,"cable_collision",0);
    tc_issue(after,"cable_bend_radius",0);
    tc_issue(after,"cable_port_detached",1);
    return 0;
}
