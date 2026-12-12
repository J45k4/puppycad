import "support/live.flex";

fn before_all() {return live_setup("990x720x24");}
fn after_all() {return live_cleanup();}

fn plate_report() {
    return j_get(live_query("{\"include_mrc\":true,\"sweep_joints\":false,\"samples\":9}"),"mrc");
}

fn test_bolted_mounts_support_fastener_inventory_and_swept_collision() {
    let plates=live_scenario("bolted-plates");
    live_step(plates,"setup");
    tc_fields(plate_report(),"{\"status\":\"passed\",\"errorCount\":0}");
    live_step(plates,"threadMismatch");tc_issue(plate_report(),"thread_mismatch",1);
    live_step(plates,"restoreThread");live_step(plates,"moveTop");
    tc_issue(plate_report(),"hole_misaligned",1);
    live_step(plates,"reseatTop");live_step(plates,"thinWall");
    tc_issue(plate_report(),"insufficient_wall",1);
    live_step(plates,"removeThinPlate");live_step(plates,"missingHole");
    tc_issue(plate_report(),"missing_clearance_hole",1);
    live_step(plates,"overhang");tc_issue(plate_report(),"target_missing_material",1);
    live_step(plates,"restoreMounts");live_step(plates,"unsupported");
    let report=plate_report();
    tc_issue(report,"unsupported_part",1);tc_issue(report,"bom_fastener_shortage",1);
    live_step(plates,"removeFloater");

    // A rotating bar sweeps into the post. Moving it out of reach clears the sweep.
    live_step(plates,"pivot");let sweep=live_sweep(9);
    ft_gt(j_integer(sweep,"collisionCount"),0,"joint sweep hit");
    tc_issue(sweep,"mesh_collision",1);
    live_step(plates,"clearPost");
    tc_fields(live_sweep(9),"{\"collisionCount\":0}");
    tc_fields(live_json("cad_measure","{\"mesh\":true}"),"{\"mesh\":true,\"overlapCount\":0}");
    live_step(plates,"intersectPost");
    let m=tc_fields(live_json("cad_measure","{\"mesh\":true}"),"{\"mesh\":true}");
    ft_gt(j_integer(m,"overlapCount"),0,"mesh overlap");
    live_action("{\"op\":\"open_mrc\"}");
    live_capture(live_output("mrc-panel.png"),"{}");return 0;
}
