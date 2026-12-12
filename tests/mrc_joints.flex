import "support/live.flex";

fn before_all() {return live_setup("990x720x24");}
fn after_all() {return live_cleanup();}

fn joint_report() {
    return j_get(live_query("{\"include_mrc\":true,\"sweep_joints\":false}"),"mrc");
}

fn joint_clean() {
    return tc_fields(joint_report(),"{\"status\":\"passed\",\"errorCount\":0,\"warningCount\":0}");
}

fn test_revolute_hardware_custom_joint_contracts_and_panel_views() {
    let setup=live_scenario("pivot-joints");
    live_step(setup,"setup");
    let bare=joint_report();
    tc_issue(bare,"unspecified_revolute_joint",1);tc_issue(bare,"unsupported_part",1);
    live_step(setup,"removeBracket");live_step(setup,"loosePivot");
    let loose=joint_report();
    tc_issue(loose,"pivot_pinch_risk",1);tc_issue(loose,"missing_axial_retention",1);
    tc_issue(loose,"bore_undersized",1);tc_issue(loose,"cantilever_pivot_wobble",1);

    live_step(setup,"twoBearings");
    let bom=tc_fields(joint_report(),"{\"errorCount\":0}");
    tc_issue(bom,"cantilever_pivot_wobble",0);tc_issue(bom,"bom_joint_hardware_shortage",1);
    live_step(setup,"stockHardware");joint_clean();
    live_step(setup,"customPivot");tc_issue(joint_report(),"unknown_joint_type",1);
    live_step(setup,"registerPivot");tc_issue(joint_report(),"unbridged_pivot_gap",1);
    live_step(setup,"closeGap");joint_clean();
    live_step(setup,"unregisterPivot");tc_issue(joint_report(),"unknown_joint_type",1);
    live_step(setup,"printInPlace");joint_clean();
    live_step(setup,"flexure");joint_clean();
    live_step(setup,"bearingPivot");
    let report=joint_report();
    ft_ok(j_get(report,"rules"),"rule definitions");ft_ge(cg_j_count(j_get(report,"jointTypes")),7,"joint types");
    ft_ge(cg_j_count(tc_get(report,"graph/nodes")),2,"joint graph vertices");
    ft_ge(cg_j_count(tc_get(report,"graph/edges")),1,"joint graph edges");
    let pivot=tc_find(j_get(report,"connections"),"pivot","bearing_pivot");
    ft_ok(j_get(pivot,"gapMm"),"gap reported at pivot");

    live_shot("mrc-joints-panel.png","{\"ui\":true}",10000);
    live_action("{\"op\":\"open_mrc\",\"open\":true,\"filter\":\"joints\",\"select\":\"clevis_pin\"}");
    live_shot("mrc-viz-joints.png","{\"ui\":true}",10000);
    live_action("{\"op\":\"open_mrc\",\"open\":true,\"filter\":\"rules\",\"select\":2}");
    live_shot("mrc-viz-rules.png","{\"ui\":true}",10000);
    return 0;
}
