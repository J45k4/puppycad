import "support/bridge.flex";
import "support/slider.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return live_cleanup();}

fn live_arm() {
    let path=tc_write(tc_path("arm.json"),tc_read(tc_arm));
    live_open(path);
    let doc=tc_load(tc_arm);cg_j_set(doc,"selectedPath",tc_json("[2]"));
    let args=j_object();j_add(args,"document",doc);live_call("cad_set_doc",args);
    return 0;
}

fn test_requirements_live_read_only() {
    live_arm();
    let spec=tc_load(tc_spec);
    tc_set(spec,"rules/1",tc_json("{\"id\":\"missing\",\"type\":\"present\",\"instances\":[\"MissingPart\"]}"));
    bridge_readonly(spec);
    return live_close();
}

fn test_requirements_live_pinned_edit_repair() {
    live_arm();
    bridge_pinned(tc_load(tc_spec),"Elbow",-90,1);
    return live_close();
}

fn live_slide_check() {
    let args=tc_json("{\"requirements\":{\"version\":1,\"assembly\":\"Arm assembly\",\"rules\":[]}}");
    j_add(tc_get(args,"requirements/rules"),0,slider_rule());
    return tc_get(live_call("cad_check_requirements",args),"results/0");
}

fn test_requirements_live_window_switch_and_keyframes() {
    let path=tc_write(tc_path("slider.json"),j_encode(slider_doc()));
    live_open(path);
    tc_fields(live_slide_check(),"{\"passed\":true,\"returnedHome\":true}");
    let cmd=tc_json("{\"op\":\"drive_mate\",\"mate\":\"Lift\",\"control\":\"button\",\"distanceMm\":-40}");
    let before=live_doc();
    let wrong=tc_json("{\"ops\":[]}");
    j_add(j_get(wrong,"ops"),0,tc_update(tc_copy(cmd),"{\"control\":\"loom\"}"));
    let rejected=rpc_tool(live_client,"cad_apply",wrong);
    ft_ok(j_value(j_get(rejected,"isError")),"reject wrong control");
    tc_expect(live_doc(),before,"rejected command leaves document unchanged");
    live_ok(live_op(tc_copy(cmd)));
    let lowered=tc_data(live_doc());
    tc_expect(tc_get(lowered,"mates/1/electricDrive/positionMm"),j_number(-40),"lower command persisted");
    tc_expect(tc_get(lowered,"instances/2/transform/translation/z"),j_number(30),"lowered solved pose");
    tc_fields(live_slide_check(),"{\"passed\":false,\"code\":\"wrong_home\"}");
    live_ok(live_op(tc_update(tc_copy(cmd),"{\"distanceMm\":0}")));
    tc_expect(tc_get(tc_data(live_doc()),"instances/2/transform/translation/z"),j_number(70),"back at closed position");
    live_ok(live_apply("{\"ops\":[{\"op\":\"create_animation\",\"name\":\"Slide\",\"durationMs\":2000},{\"op\":\"set_keyframe\",\"mate\":\"Lift\",\"animation\":\"Slide\",\"t\":0,\"distanceMm\":0},{\"op\":\"set_keyframe\",\"mate\":\"Lift\",\"animation\":\"Slide\",\"t\":1000,\"distanceMm\":-40},{\"op\":\"set_keyframe\",\"mate\":\"Lift\",\"animation\":\"Slide\",\"t\":2000,\"distanceMm\":0}]}"));
    live_save();live_close();
    live_open(path);
    tc_fields(live_slide_check(),"{\"passed\":true}");
    let data=tc_data(live_doc());
    tc_expect(tc_get(data,"animations/0/tracks/0/keyframes/1/distanceMm"),j_number(-40),"slide keyframe saved");
    let stop=tc_json("{\"id\":\"stop\",\"partId\":\"part-arm\",\"name\":\"Block\"}");
    j_add(j_get(data,"instances"),0,stop);ground_link(data,"stop","{\"x\":0,\"y\":30,\"z\":49}");
    let doc=live_doc();tc_set(doc,"items/2/data",data);
    let params=j_object();j_add(params,"document",doc);live_ok(live_call("cad_set_doc",params));
    let sweep=j_get(live_query("{\"include_mrc\":true,\"animation\":\"Slide\",\"samples\":5}"),"mrc");
    ft_eq(j_integer(sweep,"sweepSamples"),5,"five animation samples");
    ft_gt(j_integer(sweep,"collisionCount"),0,"mid-travel obstacle reached by interpolated keyframes");
    let strict=j_get(live_query("{\"include_mrc\":true,\"require_joint_specs\":true}"),"mrc");
    tc_fields(tc_get(strict,"jointCoverage/prismatic"),"{\"required\":true,\"missing\":[\"Lift\"]}");
    let measure=live_json("cad_measure","{\"animation\":\"Slide\",\"samples\":2}");
    tc_fields(measure,"{\"ok\":true,\"collisionCount\":1,\"sweepComplete\":true,\"sweepSamples\":3}");
    ft_eq(cg_j_count(j_get(measure,"timeline")),2,"timeline keeps requested buckets");
    let hit=j_integer(tc_get(measure,"collidingPairs/0"),"tMs");
    ft_ok(hit>0 && hit<1000,"between-key collision reports its witness time");
    live_action("{\"op\":\"open_motion\",\"animation\":\"Slide\",\"collision\":true}");
    live_shot("motion-geometry.png","{\"ui\":true}",10000);
    live_action("{\"op\":\"open_motion\",\"open\":false,\"collision\":false}");
    live_ok(live_action("{\"op\":\"set_mech_rules\",\"checks\":[{\"id\":\"window.fit\",\"type\":\"clearance\",\"a\":\"Forearm\",\"b\":\"Block\",\"minClearanceMm\":16,\"toleranceAMm\":0.1,\"toleranceBMm\":0.2}]}"));
    let gaps=j_get(live_query("{\"include_mrc\":true}"),"mrc");
    tc_fields(tc_find(j_get(gaps,"issues"),"code","tolerance_clearance"),"{\"gapMm\":16,\"worstCaseGapMm\":15.7}");
    live_action("{\"op\":\"open_mrc\",\"filter\":\"gaps\",\"select\":\"window.fit\"}");
    live_shot("mrc-clearance.png","{\"ui\":true}",10000);
    return live_close();
}

fn test_requirements_live_install_window_drive() {
    let doc=slider_doc();
    let mate=tc_get(tc_data(doc),"mates/1");
    let op=tc_json("{\"op\":\"add_mate\",\"type\":\"prismatic\",\"name\":\"Lift\",\"a\":{\"instance\":\"arm-1\",\"position\":[0,15,60]},\"b\":{\"instance\":\"arm-2\",\"position\":[0,-15,0]}}");
    j_add(op,"limits",tc_copy(j_get(mate,"limits")));
    j_add(op,"electricDrive",tc_copy(j_get(mate,"electricDrive")));
    tc_drop(j_get(op,"electricDrive"),"positionMm");
    tc_drop(mate,"electricDrive");tc_drop(mate,"limits");cg_j_text(mate,"type","fasten");
    live_open(tc_write(tc_path("fixed.json"),j_encode(doc)));
    tc_fields(live_slide_check(),"{\"passed\":false,\"code\":\"missing_motion\"}");
    let ops=tc_json("[{\"op\":\"remove_mate\",\"mate\":\"Lift\"}]");
    j_add(ops,0,op);
    live_ok(live_ops(ops));
    tc_fields(live_slide_check(),"{\"passed\":true,\"returnedHome\":true}");
    let before=live_doc();
    let invalid=tc_json("{\"ops\":[{\"op\":\"drive_mate\",\"mate\":\"Lift\",\"control\":\"button\",\"distanceMm\":-41}]}");
    let rejected=rpc_tool(live_client,"cad_apply",invalid);
    ft_ok(j_value(j_get(rejected,"isError")),"reject travel beyond the lower stop");
    tc_expect(live_doc(),before,"overtravel leaves the installed drive unchanged");
    live_ok(live_undo());
    tc_fields(live_slide_check(),"{\"passed\":false,\"code\":\"missing_motion\"}");
    return live_close();
}
