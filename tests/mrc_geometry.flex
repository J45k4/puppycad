// Exercise the installed CLI, using the same two 5 mm solids that used to
// pass a 100 mm sweep by jumping over a stop between sampled positions.
import "support/slider.flex";
import "cad/author.flex";
import "../src/sweep-poses.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn geo_fixture() {
    let doc=tc_load(tc_arm);tc_set(doc,"selectedPath",tc_json("[2]"));
    tc_set(doc,"mechanical",tc_json("{\"rules\":{\"minClearanceMm\":2},\"interfaces\":[],\"connections\":[]}"));
    let data=tc_data(doc);
    tc_update(data,"{\"instances\":[{\"id\":\"slide\",\"name\":\"Slide\",\"partId\":\"part-arm\"},{\"id\":\"stop\",\"name\":\"Stop\",\"partId\":\"part-arm\"}],\"connectors\":[],\"mates\":[],\"actuators\":[]}");
    ground_link(data,"slide","{\"x\":0,\"y\":0,\"z\":0}");
    ground_link(data,"stop","{\"x\":1,\"y\":0,\"z\":6}");
    tc_update(tc_row(data,"mates",0),"{\"type\":\"prismatic\",\"name\":\"Track\",\"limits\":[0,100]}");
    return doc;
}

fn geo_stop(doc,x,z) {
    let p=tc_get(tc_data(doc),"connectors/2/position");
    cg_j_int(p,"x",x);cg_j_int(p,"z",z);
    return doc;
}

fn geo_report(doc,opts) {
    let text=j_encode(doc);let path=tc_write(tc_path("probe.json"),text);
    let response=tc_output(tc_args(tc_project(path,"query --mrc"),opts),0);
    tc_unchanged(path,text,m_len(text));
    let report=j_get(response,"mrc");
    ft_eq(cg_j_count(j_get(report,"issues")),j_integer(report,"errorCount")+j_integer(report,"warningCount"),"diagnostic count");
    ft_eq(cg_j_count(j_get(report,"collisions")),j_integer(report,"collisionCount"),"only collisions count");
    return report;
}

fn geo_cable_box(position) {
    let path=tc_write(tc_path("route.json"),j_encode(cad_project_new("Project")));
    let ops=j_get(tc_load(tc_fixture("live/tether-obstacle.json")),"ops");
    let profile=tc_find(ops,"sketch","OBase");
    tc_fields(profile,"{\"op\":\"add_rectangle\"}");
    cg_j_int(profile,"width",2);cg_j_int(profile,"height",2);
    cg_j_int(tc_find(ops,"name","OBody"),"depth",2);
    tc_set(tc_find(ops,"name","Obs"),"translation",tc_json(position));
    tc_output(ft_vec_push(tc_project(path,"apply"),j_encode(ops)),0);
    return geo_report(tc_load(path),"");
}

fn test_cable_spans_are_closed_for_containment() {
    // The box is inside the route's bounds but 4.27 mm from the cable.
    // An open tube lets a containment ray escape through a bend.
    let clear=geo_cable_box("[38,0,8]");
    tc_fields(clear,"{\"collisionCount\":0}");
    let hit=geo_cable_box("[30,40,9]");
    tc_fields(hit,"{\"collisionCount\":1}");
    tc_fields(tc_row(hit,"collisions",0),"{\"instanceA\":\"WrapCable\",\"instanceB\":\"Obs\"}");
    return 0;
}

fn geo_issue(report,code) {
    let issue=tc_find(j_get(report,"issues"),"code",code);
    if !issue {m_print(2,j_encode(report));}
    ft_require(issue,code);return issue;
}

fn geo_checks(doc,checks) {
    tc_set(doc,"mechanical/rules/checks",tc_json(checks));return doc;
}

fn geo_check(report,id,status) {
    let r=tc_find(j_get(report,"checks"),"id",id);ft_require(r,id);
    ft_str_eq(j_string(r,"status"),status,id);return r;
}

fn geo_rule(doc,rule,status) {
    let spec=tc_json("{\"version\":1,\"assembly\":\"Arm assembly\",\"rules\":[]}");
    j_add(j_get(spec,"rules"),0,rule);
    let path=tc_write(tc_path("accepted.json"),j_encode(doc));
    let out=tc_input(tc_project(path,"check-requirements -"),j_encode(spec),status);
    if status==2 {return tc_fields(out,"{\"status\":\"invalid\"}");}
    return tc_row(out,"results",0);
}

fn test_static_clearance_tolerance_and_offline_measurement() {
    let doc=geo_fixture();let rep=geo_report(doc,"");
    tc_fields(rep,"{\"status\":\"failed\",\"checkedPairs\":1,\"collisionCount\":0,\"clearanceCount\":1}");
    tc_fields(geo_issue(rep,"insufficient_clearance"),"{\"instanceA\":\"Slide\",\"instanceB\":\"Stop\",\"gapMm\":1,\"minClearanceMm\":2,\"pose\":\"static\"}");
    let measure=tc_output(tc_project(tc_path("probe.json"),"measure Slide Stop"),0);
    tc_fields(measure,"{\"a\":\"slide\",\"b\":\"stop\",\"minClearanceMm\":1}");
    tc_output(tc_project(tc_path("probe.json"),"measure Slide Missing"),1);
    geo_stop(doc,1,7);tc_fields(geo_report(doc,""),"{\"status\":\"passed\"}");
    tc_set(doc,"mechanical/rules/toleranceMm",tc_json("0.1"));
    tc_fields(geo_issue(geo_report(doc,""),"tolerance_clearance"),"{\"gapMm\":2,\"toleranceStackMm\":0.2,\"worstCaseGapMm\":1.8}");
    tc_set(doc,"mechanical/rules/minClearanceMm",j_number(0));geo_stop(doc,1,5);
    tc_issue(geo_report(doc,""),"tolerance_clearance",1);
    tc_set(doc,"mechanical/rules/toleranceMm",j_number(0));
    tc_fields(geo_report(doc,""),"{\"status\":\"passed\"}");
    geo_stop(doc,1,4);tc_issue(geo_report(doc,""),"mesh_collision",1);
    return 0;
}

fn test_meter_scale_bounds_and_mesh_measurements() {
    let doc=geo_stop(geo_fixture(),-2000,0);
    tc_set(tc_data(doc),"mates/0/type",j_text("fasten"));
    tc_set(tc_data(doc),"connectors/0/position/x",j_number(2000));
    let path=tc_write(tc_path("wide.json"),j_encode(doc));
    let result=tc_output(tc_project(path,"query --mrc"),0);
    tc_fields(j_get(result,"bounds"),"{\"minMm\":[-2005,-20,0],\"maxMm\":[2005,20,5]}");
    tc_fields(tc_get(result,"objects/0"),"{\"minMm\":[1995,-20,0],\"sizeMm\":[10,40,5]}");
    tc_fields(tc_get(result,"objects/1"),"{\"maxMm\":[-1995,20,5],\"sizeMm\":[10,40,5]}");
    tc_fields(tc_output(tc_project(path,"measure Slide Stop"),0),"{\"minGapMm\":3990,\"minClearanceMm\":3990,\"meshOverlapping\":false}");
    return 0;
}

fn test_sliding_interval_between_endpoints_and_requested_sampling() {
    let doc=geo_fixture();let rep=geo_report(doc,"--sweep --samples 2");
    tc_fields(rep,"{\"sweepSamples\":2,\"sweepIntervals\":1,\"sweepComplete\":true,\"collisionCount\":1,\"clearanceCount\":1}");
    ft_gt(j_integer(rep,"sweepProbes"),0,"adaptive probes");
    let hit=geo_issue(rep,"mesh_collision");
    tc_fields(hit,"{\"betweenSamples\":true,\"instanceA\":\"Slide\",\"instanceB\":\"Stop\"}");
    let offset=tc_num(j_get(hit,"distanceMm"));
    ft_gt(offset,1000000,"inside collision interval");ft_lt(offset,11000000,"before it ends");
    ft_eq(tc_count(j_string(hit,"message"),"mm mm"),0,"single unit");
    tc_fields(geo_report(doc,"--sweep --samples 100"),"{\"sweepSamples\":100,\"collisionCount\":1}");
    tc_issue(geo_report(doc,"--sweep --samples 4097"),"sweep_unverified",1);
    tc_issue(geo_report(doc,"--sweep --samples 0"),"sweep_unverified",1);
    geo_stop(doc,12,17);
    tc_fields(geo_report(doc,"--sweep --samples 2"),"{\"status\":\"passed\"}");
    geo_stop(doc,11,17);rep=geo_report(doc,"--sweep --samples 2");
    tc_fields(rep,"{\"collisionCount\":0,\"clearanceCount\":1}");
    tc_fields(geo_issue(rep,"insufficient_clearance"),"{\"betweenSamples\":true,\"gapMm\":1}");
    tc_set(tc_data(doc),"instances/1/collision",j_new(5,0));
    tc_fields(geo_report(doc,"--sweep"),"{\"checkedPairs\":0,\"clearanceCount\":0}");
    tc_drop(tc_row(tc_data(doc),"mates",0),"limits");
    tc_fields(geo_report(doc,"--sweep"),"{\"sweepComplete\":false,\"sweepSamples\":0}");
    return 0;
}

fn geo_arm_stop() {
    let doc=grounded_arm();let data=tc_data(doc);
    tc_set(doc,"selectedPath",tc_json("[2]"));
    tc_set(data,"mates/1/limits",tc_json("[0,90]"));
    let obstacle=tc_copy(tc_row(doc,"items",1));
    tc_update(obstacle,"{\"id\":\"post\",\"name\":\"Post\"}");
    tc_update(tc_get(obstacle,"data/cad/nodes/4"),"{\"p0\":{\"x\":-1,\"y\":-1},\"p1\":{\"x\":1,\"y\":1}}");
    j_add(j_get(doc,"items"),0,obstacle);
    j_add(j_get(data,"instances"),0,tc_json("{\"name\":\"Post\",\"id\":\"post1\",\"partId\":\"post\"}"));
    ground_link(data,"post1","{\"x\":-22,\"y\":37,\"z\":15}");
    return doc;
}

// A separate passive pivot supports the post. Its solved location comes
// from the grounded pivot rather than the post's default transform.
fn geo_free_post() {
    let doc=geo_arm_stop();let data=tc_data(doc);
    cg_j_text(data,"meshBudget","xl");
    cg_j_set(tc_row(data,"mates",3),"type",j_text("revolute"));
    return doc;
}

fn test_clip_with_parked_passive_branch_still_detects_between_sample_contact() {
    let doc=geo_free_post();let data=tc_data(doc);
    tc_set(data,"animations",tc_json("[{\"name\":\"Turn\",\"id\":\"turn\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"mate-elbow\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":90}]}]}]"));
    let rep=geo_report(doc,"--animation Turn --samples 2");
    tc_fields(rep,"{\"collisionCount\":1,\"sweepSamples\":2,\"sweepComplete\":true}");
    tc_fields(geo_issue(rep,"mesh_collision"),"{\"instanceA\":\"Forearm\",\"instanceB\":\"Post\",\"betweenSamples\":true}");
    return 0;
}

fn test_parked_branch_retains_the_solved_pose_and_propagates_the_drive() {
    cg_begin();
    let data=tc_data(geo_free_post());let initial=pc_assembly_poses(data);
    ft_require(initial,"parked initial assembly");
    let frame=tc_copy(data);tc_set(frame,"actuators/0/homeDeg",j_number(75));
    let rows=puppy_sweep_parked(frame,initial,0);ft_require(rows,"independent branch can stay at rest");
    let post=load64(ca_find(initial,"post1")+24);
    ft_ok(puppy_motion_pose_eq(load64(ca_find(rows,"post1")+24),post),"post retains the solved pose");
    ft_ok(!puppy_motion_pose_eq(load64(ca_find(rows,"arm-2")+24),load64(ca_find(initial,"arm-2")+24)),"drive moves");
    let plain=tc_data(grounded_arm());tc_set(plain,"actuators/0/homeDeg",j_number(75));
    let forward=pc_assembly_poses(plain);ft_require(forward,"standalone arm solves");
    ft_ok(puppy_motion_pose_eq(load64(ca_find(rows,"arm-2")+24),load64(ca_find(forward,"arm-2")+24)),"same as isolated driven arm");
    ft_ok(!puppy_sweep_parked(frame,initial,tc_json("{\"world-post1\":1}")),"edited parent connector requires full solve");
    ft_ok(!puppy_sweep_parked(frame,initial,tc_json("{\"anchor-post1\":1}")),"edited child connector requires full solve");
    ft_ok(!puppy_sweep_parked(plain,forward,0),"ordinary driven assemblies use the existing solver");
    return 0;
}

fn test_passive_pivot_on_a_moving_parent_requires_full_solve() {
    cg_begin();
    let data=tc_data(geo_free_post());
    tc_set(data,"connectors/6/instanceId",j_text("arm-2"));
    tc_set(data,"mates/3/a/instanceId",j_text("arm-2"));
    let initial=pc_assembly_poses(data);ft_require(initial,"passive tool on forearm");
    let frame=tc_copy(data);tc_set(frame,"actuators/0/homeDeg",j_number(75));
    ft_ok(!puppy_sweep_parked(frame,initial,0),"passive pivot cannot stay at its original world position");
    ft_ok(!cg_error,"full solver remains available");
    let solved=pc_assembly_poses(frame);ft_require(solved,"full solve follows moving pivot");
    ft_ok(!puppy_motion_pose_eq(load64(ca_find(solved,"post1")+24),load64(ca_find(initial,"post1")+24)),"passive tool moved");
    return 0;
}

fn test_parked_branch_rejects_an_unresolved_drive_or_a_conflicting_loop() {
    cg_begin();
    let data=tc_data(geo_free_post());
    // Turn the grounded base into a passive pivot, so the driven forearm
    // has no grounded parent. Leave the post as the fixed first instance.
    let instances=j_array();j_add(instances,0,tc_copy(tc_row(data,"instances",3)));
    let i=0;
    while i<3 {j_add(instances,0,tc_copy(tc_row(data,"instances",i)));i=i+1;}
    tc_set(data,"instances",instances);
    tc_set(data,"mates/2/type",j_text("revolute"));
    tc_set(data,"mates/3/type",j_text("fasten"));
    let initial=pc_assembly_poses(data);ft_require(initial,"arm solves from the saved poses");
    ft_ok(!puppy_sweep_parked(data,initial,0),"a drive below a passive hinge requires the free-mate solver");
    ft_ok(!cg_error,"declining to reuse a pose leaves no error");

    data=tc_data(geo_free_post());
    tc_set(data,"actuators/0/homeDeg",j_number(0));
    ground_link(data,"arm-2","{\"x\":0,\"y\":30,\"z\":15}");
    // Match the driven placement exactly before commanding the conflict.
    let plain=tc_data(grounded_arm());tc_set(plain,"actuators/0/homeDeg",j_number(0));
    let pose=load64(ca_find(pc_assembly_poses(plain),"arm-2")+24);
    tc_set(data,"connectors/8/position",pc_pose_json(load64(pose+72),load64(pose+80),load64(pose+88)));
    initial=pc_assembly_poses(data);ft_require(initial,"closed loop at zero degrees");
    let frame=tc_copy(data);tc_set(frame,"actuators/0/homeDeg",j_number(65));
    ft_ok(!puppy_sweep_parked(frame,initial,0),"conflicting drive cannot use the parked path");
    ft_ok(!cg_error,"let the general solver decide the conflict");
    ft_ok(!pc_assembly_poses(frame) && cg_error,"general solver rejects the impossible command");
    return 0;
}

fn test_rotating_path_and_unchanged_full_turn_endpoint() {
    let doc=geo_arm_stop();let data=tc_data(doc);
    tc_fields(geo_report(doc,""),"{\"collisionCount\":0}");
    let rep=geo_report(doc,"--sweep --samples 2");
    tc_fields(geo_issue(rep,"mesh_collision"),"{\"instanceA\":\"Forearm\",\"instanceB\":\"Post\",\"betweenSamples\":true,\"angleDeg\":45}");
    tc_set(data,"mates/1/limits",0);
    tc_set(data,"actuators/0/homeDeg",j_number(0));
    tc_set(data,"actuators/0/commandRange",tc_json("{\"minDeg\":-360,\"maxDeg\":360}"));
    tc_fields(geo_report(doc,"--sweep --samples 2"),"{\"collisionCount\":1,\"sweepComplete\":true}");
    tc_set(data,"connectors/6/position/y",j_number(100));
    tc_fields(geo_report(doc,"--sweep --samples 2"),"{\"status\":\"passed\",\"collisionCount\":0}");
    return 0;
}

fn test_tilted_hub_preserves_radial_and_axial_clearances() {
    let doc=geo_stop(geo_fixture(),19,0);let data=tc_data(doc);
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,180]}");
    tc_set(data,"actuators",tc_json("[{\"id\":\"drive\",\"type\":\"servo\",\"mateId\":\"ground-slide\",\"homeDeg\":0}]"));
    tc_set(data,"connectors/0/rotation",tc_json("{\"x\":45,\"y\":0,\"z\":0}"));
    tc_set(data,"connectors/2/rotation",tc_json("{\"x\":45,\"y\":0,\"z\":0}"));
    let opts="--sweep --samples 2";
    tc_fields(geo_report(doc,""),"{\"status\":\"passed\"}");
    tc_fields(geo_issue(geo_report(doc,opts),"mesh_collision"),"{\"betweenSamples\":true,\"angleDeg\":90}");
    geo_stop(doc,28,0);
    tc_fields(geo_report(doc,opts),"{\"status\":\"passed\",\"sweepComplete\":true,\"sweepProbes\":0}");
    geo_stop(doc,19,10);tc_set(data,"connectors/2/position/y",j_number(-10));
    tc_fields(geo_report(doc,opts),"{\"status\":\"passed\",\"sweepComplete\":true,\"sweepProbes\":0}");
    return 0;
}

fn test_rigid_gap_at_threshold_survives_rotation_and_animated_release() {
    let doc=geo_stop(geo_fixture(),12,0);let data=tc_data(doc);
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,65]}");
    tc_set(data,"actuators",tc_json("[{\"id\":\"drive\",\"type\":\"servo\",\"mateId\":\"ground-slide\",\"homeDeg\":0}]"));
    tc_set(data,"mates/1/a/instanceId",j_text("slide"));
    tc_set(data,"connectors/2/instanceId",j_text("slide"));
    geo_checks(doc,"[{\"id\":\"guide\",\"type\":\"clearance\",\"a\":\"Slide\",\"b\":\"Stop\",\"minClearanceMm\":2}]");
    let report=geo_report(doc,"--sweep --samples 17");
    tc_fields(report,"{\"sweepComplete\":true,\"sweepSamples\":17,\"status\":\"passed\",\"clearanceCount\":0}");
    tc_fields(geo_check(report,"guide","passed"),"{\"minObservedMm\":2}");
    // A real shortfall must remain visible, even at the last decimal.
    tc_set(data,"connectors/2/position/x",tc_json("11.999999"));
    tc_fields(geo_issue(geo_report(doc,""),"insufficient_clearance"),"{\"gapMm\":1.999999}");
    tc_set(data,"connectors/2/position/x",j_number(12));
    tc_set(data,"animations",tc_json("[{\"name\":\"Adjust\",\"id\":\"adjust\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-stop\",\"keyframes\":[{\"t\":0,\"position\":[12,0,0]},{\"t\":1000,\"position\":[10.5,0,0]}]}]}]"));
    report=geo_report(doc,"--animation Adjust --samples 2");
    tc_fields(geo_check(report,"guide","failed"),"{\"minObservedMm\":0.5}");
    tc_fields(report,"{\"sweepComplete\":true,\"clearanceCount\":2}");
    return 0;
}

// Faceting matters. The 4 mm bore has a 3.98074 mm apothem. With the
// vertices aligned the gap is 0.0199 mm, halfway to the next facet it is
// less than 0.001 mm. The shaft and race must still clear each other.
fn test_tilted_bearing_resolves_submicron_running_fit() {
    let doc=geo_stop(geo_fixture(),0,0);let data=tc_data(doc);
    tc_set(data,"instances/1/partId",j_text("part-base"));
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,11.25]}");
    tc_set(data,"actuators",tc_json("[{\"id\":\"drive\",\"type\":\"servo\",\"mateId\":\"ground-slide\",\"homeDeg\":0}]"));
    let r=tc_json("{\"x\":22,\"y\":0,\"z\":0}");
    tc_set(data,"connectors/0/rotation",r);tc_set(data,"connectors/2/rotation",tc_copy(r));
    let race=tc_get(doc,"items/1/data/cad/nodes");
    let inner=tc_json("{\"id\":\"inner\",\"type\":\"sketchPrimitive\",\"sketchId\":\"native-sketch-1\",\"primitive\":{\"id\":\"inner\",\"type\":\"circle\",\"center\":{\"x\":0,\"y\":0},\"radius\":4,\"segments\":32}}");
    let shaft=tc_copy(inner);tc_set(shaft,"primitive/radius",tc_json("3.98"));
    tc_set(doc,"items/0/data/cad/nodes",tc_copy(race));
    tc_set(doc,"items/0/data/cad/nodes/4",shaft);
    let outer=tc_copy(inner);cg_j_text(outer,"id","outer");
    tc_update(j_get(outer,"primitive"),"{\"id\":\"outer\",\"radius\":8,\"segments\":16}");
    let extrude=tc_copy(tc_at(race,5));
    tc_replace(tc_at(race,4),outer);tc_replace(tc_at(race,5),inner);j_add(race,0,extrude);
    tc_set(doc,"mechanical/rules/minClearanceMm",j_number(0));
    let opts="--sweep --samples 2";
    tc_fields(geo_report(doc,opts),"{\"status\":\"passed\",\"sweepComplete\":true,\"sweepProbes\":0}");
    tc_set(doc,"mechanical/rules/minClearanceMm",tc_json("0.01"));
    let report=geo_report(doc,opts);
    let gap=geo_issue(report,"insufficient_clearance");
    tc_fields(gap,"{\"betweenSamples\":true,\"angleDeg\":5.625}");
    ft_gt(tc_num(j_get(gap,"gapMm")),0,"no penetration");
    ft_lt(tc_num(j_get(gap,"gapMm")),1000,"gap less than one micrometre");
    ft_ok(tc_count(j_string(gap,"message"),"0.000")>0,"positive running gap stays visible");
    return 0;
}

fn test_clip_intervals_and_short_keyframe_excursion() {
    let doc=geo_arm_stop();let data=tc_data(doc);
    tc_set(data,"animations",tc_json("[{\"name\":\"Fast\",\"id\":\"fast\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"mate-elbow\",\"easing\":\"smooth\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":11,\"angle\":90},{\"t\":22,\"angle\":0},{\"t\":1000,\"angle\":0}]}]}]"));
    let rep=geo_report(doc,"--animation Fast --samples 2");
    tc_fields(rep,"{\"sweepSamples\":4,\"sweepIntervals\":3,\"collisionCount\":1}");
    tc_fields(geo_issue(rep,"mesh_collision"),"{\"betweenSamples\":true,\"ms\":5.5}");
    let path=tc_path("probe.json");
    let trace=tc_output(tc_project(path,"measure --animation Fast --samples 2"),0);
    tc_fields(trace,"{\"sweepComplete\":true,\"collisionCount\":1,\"worstTimeMs\":6}");
    tc_fields(tc_get(trace,"timeline/0"),"{\"status\":2}");
    tc_output(tc_project(path,"measure --animation Fast --samples 0"),1);
    tc_fields(tc_output(tc_project(path,"measure --mesh"),0),"{\"mesh\":true,\"overlapCount\":0}");
    tc_set(data,"animations/0/tracks/0/keyframes/1/angle",j_number(45));
    rep=geo_report(doc,"--animation Fast --samples 25");
    ft_ge(j_integer(rep,"sweepSamples"),25,"honors clip sample count and adds keys");
    tc_fields(geo_issue(rep,"mesh_collision"),"{\"pose\":\"Fast@11.000000ms\"}");
    let track=tc_get(data,"animations/0/tracks/0");
    tc_set(track,"keyframes/1/angle",j_number(91));
    tc_issue(geo_report(doc,"--animation Fast"),"sweep_unverified",1);
    tc_set(track,"keyframes/1/angle",j_number(90));
    tc_set(track,"keyframes/2/t",j_number(10));
    tc_issue(geo_report(doc,"--animation Fast"),"sweep_unverified",1);
    tc_set(track,"keyframes/2/t",j_number(22));cg_j_text(track,"mateId","absent");
    tc_fields(geo_report(doc,"--animation Fast"),"{\"sweepComplete\":false,\"sweepSamples\":0}");
    return 0;
}

fn test_object_and_array_position_tracks_check_the_same_path() {
    let doc=geo_stop(geo_fixture(),0,17);let data=tc_data(doc);
    tc_set(data,"mates/0/type",j_text("fasten"));tc_drop(tc_row(data,"mates",0),"limits");
    tc_set(data,"animations",tc_json("[{\"name\":\"Drop\",\"id\":\"drop\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-slide\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"position\":{\"x\":0,\"y\":0,\"z\":0}},{\"t\":1000,\"position\":{\"x\":0,\"y\":0,\"z\":100}}]}]}]"));
    let opts="--animation Drop --samples 2";
    let hit=geo_issue(geo_report(doc,opts),"mesh_collision");
    tc_fields(hit,"{\"betweenSamples\":true}");
    tc_set(data,"animations/0/tracks/0/keyframes/0/position",tc_json("[0,0,0]"));
    tc_set(data,"animations/0/tracks/0/keyframes/1/position",tc_json("[0,0,100]"));
    tc_expect(geo_issue(geo_report(doc,opts),"mesh_collision"),hit,"same collision pose for the two formats");
    tc_set(data,"animations/0/tracks/0/keyframes/1/position",tc_json("[0,100]"));
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    return 0;
}

fn test_clip_cannot_silently_discard_geared_commands() {
    let doc=geo_stop(geo_fixture(),0,30);let data=tc_data(doc);
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,180]}");
    tc_update(tc_row(data,"mates",1),"{\"type\":\"revolute\",\"limits\":[0,180]}");
    tc_set(data,"couplings",tc_json("[{\"type\":\"gear\",\"masterMateId\":\"ground-slide\",\"slaveMateId\":\"ground-stop\",\"ratio\":2}]"));
    tc_set(data,"animations",tc_json("[{\"name\":\"Gear\",\"id\":\"gear\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-slide\",\"easing\":\"smooth\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":45}]},{\"mateId\":\"ground-stop\",\"easing\":\"smooth\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":90}]}]}]"));
    let opts="--animation Gear --samples 2";
    tc_fields(geo_report(doc,opts),"{\"sweepComplete\":true,\"sweepIntervals\":1,\"status\":\"passed\"}");
    tc_set(data,"animations/0/mode",j_text("physics"));
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    tc_drop(tc_row(data,"animations",0),"mode");
    tc_set(data,"animations/0/tracks/1/easing",j_text("linear"));
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    tc_set(data,"animations/0/tracks/1/keyframes/1/angle",j_number(45));
    tc_issue(geo_report(doc,opts),"sweep_failed",1);
    tc_set(data,"couplings",tc_json("[{\"type\":\"four_bar\",\"inputMateId\":\"ground-slide\",\"outputMateId\":\"ground-stop\"}]"));
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    tc_set(data,"couplings",j_array());
    tc_set(data,"animations/0/tracks",j_array());
    tc_fields(geo_report(doc,opts),"{\"sweepComplete\":true,\"sweepSamples\":2}");
    tc_drop(tc_row(data,"animations",0),"tracks");
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    return 0;
}

fn test_four_bar_sweep_reconstructs_output_at_collision() {
    // At 16 degrees on the input, the output lies at 14.769906 degrees.
    // These 2 mm targets miss one another at both ends and also at the
    // midpoint of a *linear* 0..32 degree output interpolation.
    let doc=geo_fixture();let data=tc_data(doc);
    tc_set(doc,"mechanical/rules/minClearanceMm",j_number(0));
    tc_update(tc_get(doc,"items/1/data/cad/nodes/4"),"{\"p0\":{\"x\":-1,\"y\":-1},\"p1\":{\"x\":1,\"y\":1}}");
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,32]}");
    tc_update(tc_row(data,"mates",1),"{\"type\":\"revolute\",\"name\":\"Rocker\",\"limits\":[0,32]}");
    tc_set(data,"connectors/2/position",tc_json("{\"x\":0,\"y\":0,\"z\":6}"));
    tc_set(data,"connectors/3/position",tc_json("{\"x\":0,\"y\":-250,\"z\":0}"));
    j_add(j_get(data,"instances"),0,tc_json("{\"name\":\"Post\",\"id\":\"post\",\"partId\":\"part-arm\"}"));
    ground_link(data,"post","{\"x\":-64,\"y\":242,\"z\":6}");
    tc_set(data,"couplings",tc_json("[{\"type\":\"four_bar\",\"inputMateId\":\"ground-slide\",\"outputMateId\":\"ground-stop\",\"groundA\":[0,315.5],\"groundB\":[0,716],\"rInput\":96,\"rOutput\":117.248772,\"rCoupler\":356.633299,\"inputZeroDeg\":180,\"outputZeroDeg\":-157.911056,\"branch\":1}]"));
    tc_set(data,"animations",tc_json("[{\"name\":\"Steer\",\"id\":\"turn\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-slide\",\"easing\":\"smooth\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":32}]}]}]"));
    let opts="--animation Steer --samples 2";
    let report=geo_report(doc,opts);
    tc_fields(report,"{\"sweepSamples\":2,\"sweepIntervals\":1,\"sweepComplete\":true,\"collisionCount\":1}");
    tc_fields(geo_issue(report,"mesh_collision"),"{\"betweenSamples\":true,\"ms\":500}");
    let rule=tc_json("{\"id\":\"output\",\"type\":\"rotation\",\"drive\":\"Stop\",\"target\":\"Stop\",\"axis\":\"Z\",\"pivotMm\":[0,0,6],\"rangeDeg\":[0,32],\"maxStepDeg\":32}");
    let result=geo_rule(doc,rule,1);
    tc_fields(result,"{\"code\":\"collision\"}");
    tc_near(j_get(result,"failedAtDeg"),14769906,4,"collision evidence is the back-driven angle");
    tc_set(data,"connectors/4/position/x",j_number(200));
    tc_fields(geo_report(doc,opts),"{\"status\":\"passed\",\"sweepComplete\":true}");
    // An independently keyed follower or unsupported coupler convention
    // cannot be certified just because its endpoints are clear.
    tc_set(data,"animations/0/tracks/0/mateId",j_text("ground-stop"));
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    tc_set(data,"animations/0/tracks/0/mateId",j_text("ground-slide"));
    tc_set(data,"couplings/0/couplerRelativeToInput",j_new(5,0));
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    return 0;
}

fn test_four_bar_rejects_disconnected_or_reversing_travel() {
    let doc=geo_stop(geo_fixture(),0,30);let data=tc_data(doc);
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,32]}");
    tc_update(tc_row(data,"mates",1),"{\"type\":\"revolute\",\"limits\":[-180,180]}");
    tc_set(data,"animations",tc_json("[{\"name\":\"Steer\",\"id\":\"turn\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-slide\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":32}]}]}]"));
    let opts="--animation Steer --samples 2";
    // At -10 and +22 degrees the two pin circles intersect. At 0 their
    // centres are 150 mm apart, less than the 150.5 mm radius difference.
    tc_set(data,"couplings",tc_json("[{\"type\":\"four_bar\",\"inputMateId\":\"ground-slide\",\"outputMateId\":\"ground-stop\",\"groundA\":[0,0],\"groundB\":[200,0],\"rInput\":50,\"rOutput\":50,\"rCoupler\":200.5,\"inputZeroDeg\":-10,\"branch\":1}]"));
    let report=geo_report(doc,opts);
    tc_fields(report,"{\"sweepSamples\":2,\"sweepComplete\":false}");
    tc_issue(report,"sweep_unverified",1);
    // Equal radius difference gives a toggle exactly between the anchors.
    tc_set(data,"couplings/0/rCoupler",j_number(200));
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    // This linkage closes throughout, but the rocker reverses when the
    // crank and tie align at acos((225²+200²-85²)/(2*225*200)).
    tc_update(tc_row(data,"couplings",0),"{\"rInput\":25,\"rOutput\":85,\"inputZeroDeg\":6}");
    tc_issue(geo_report(doc,opts),"sweep_unverified",1);
    // A monotone sector of the same mechanism can be bounded.
    tc_set(data,"couplings/0/inputZeroDeg",j_number(65));
    tc_fields(geo_report(doc,opts),"{\"status\":\"passed\",\"sweepComplete\":true}");
    return 0;
}

fn test_drive_coverage_and_strict_requirements() {
    let doc=geo_stop(geo_fixture(),30,6);
    let report=geo_report(doc,"");tc_fields(report,"{\"status\":\"passed\",\"cableConnections\":0}");
    tc_fields(tc_get(report,"jointCoverage/prismatic"),"{\"total\":1,\"specified\":0,\"missing\":[\"Track\"]}");
    tc_issue(geo_report(doc,"--require-joint-specs"),"unspecified_prismatic_joint",1);
    let rule=tc_json("{\"id\":\"fit\",\"type\":\"mechanical\",\"sweepJoints\":true,\"samples\":2,\"requireJointSpecs\":true,\"minCableConnections\":1}");
    let result=geo_rule(doc,rule,1);
    tc_issue(result,"unspecified_prismatic_joint",1);tc_issue(result,"missing_cable_connections",1);
    tc_fields(result,"{\"sweepSamples\":2,\"sweepComplete\":true}");
    let arm=grounded_arm();
    tc_issue(geo_report(arm,"--require-joint-specs"),"unspecified_revolute_joint",1);
    tc_set(arm,"mechanical",tc_json("{\"connections\":[{\"kind\":\"revolute_joint\",\"mateId\":\"mate-elbow\",\"a\":{\"instanceId\":\"base-1\"},\"b\":{\"instanceId\":\"arm-2\"}}]}"));
    tc_issue(geo_report(arm,"--require-joint-specs"),"unspecified_revolute_joint",1);
    tc_set(arm,"mechanical/connections/0/a/instanceId",j_text("arm-1"));
    tc_issue(geo_report(arm,"--require-joint-specs"),"unspecified_revolute_joint",0);
    return 0;
}

fn test_saved_slider_guide_alignment_and_contact_policy() {
    let doc=slider_doc();
    let path=tc_write(tc_path("guide.json"),j_encode(doc));
    let report=geo_report(doc,"--require-joint-specs");
    tc_fields(tc_find(tc_get(report,"graph/edges"),"kind","bare_prismatic"),"{\"status\":\"failed\"}");
    let ops=tc_json("[{\"op\":\"set_mech_rules\",\"checkPrismaticJoints\":true,\"toleranceMm\":0.1,\"checks\":[{\"id\":\"floor\",\"type\":\"ground\",\"targets\":[\"Forearm\"],\"minClearanceMm\":25}]}]");
    j_add(ops,0,tc_json("{\"op\":\"add_mount_interface\",\"part\":\"Arm\",\"name\":\"Guide\",\"origin\":[0,15,0],\"axis\":[0,0,1]}"));
    j_add(ops,0,tc_json("{\"op\":\"add_mount_interface\",\"part\":\"Arm\",\"name\":\"Carriage\",\"origin\":[0,-15,0],\"axis\":[0,0,-1]}"));
    j_add(ops,0,tc_json("{\"op\":\"add_mech_connection\",\"assembly\":\"Arm assembly\",\"name\":\"Rail\",\"kind\":\"prismatic_joint\",\"mate\":\"Lift\",\"a\":{\"instance\":\"Upper arm\",\"interface\":\"Guide\"},\"b\":{\"instance\":\"Forearm\",\"interface\":\"Carriage\"}}"));
    tc_run(ft_vec_push(tc_project(path,"apply"),j_encode(ops)),0);
    doc=tc_load(path);let opts="--sweep --samples 2";report=geo_report(doc,opts);
    tc_fields(tc_get(report,"jointCoverage/prismatic"),"{\"total\":1,\"specified\":1,\"required\":true}");
    tc_fields(tc_get(report,"connections/0"),"{\"status\":\"passed\"}");
    tc_fields(geo_check(report,"floor","passed"),"{\"minObservedMm\":30}");
    tc_set(doc,"mechanical/interfaces/0/origin/x",j_number(4));
    tc_fields(geo_issue(geo_report(doc,""),"guide_misaligned"),"{\"transverseOffsetMm\":4}");
    tc_set(doc,"mechanical/connections/0/mateId",j_text("invalid"));
    report=geo_report(doc,"");tc_issue(report,"missing_prismatic_mate",1);tc_issue(report,"unspecified_prismatic_joint",1);
    doc=geo_stop(geo_fixture(),0,4);
    tc_set(doc,"mechanical/connections",tc_json("[{\"kind\":\"bolted\",\"allowContact\":true,\"a\":{\"instanceId\":\"slide\"},\"b\":{\"instanceId\":\"stop\"}}]"));
    tc_issue(geo_report(doc,""),"mesh_collision",1);
    return 0;
}

fn test_combined_motion_and_closing_gap() {
    let doc=geo_stop(geo_fixture(),1,20);let data=tc_data(doc);
    tc_set(data,"instances/1/transform",tc_json("{\"translation\":{\"x\":1,\"y\":0,\"z\":20}}"));
    tc_set(data,"mates/0/limits",tc_json("[0,10]"));
    tc_update(tc_row(data,"mates",1),"{\"type\":\"prismatic\",\"name\":\"Return\",\"limits\":[-10,0]}");
    tc_fields(geo_report(doc,"--sweep --samples 2"),"{\"status\":\"passed\",\"sweepIntervals\":2}");
    geo_checks(doc,"[{\"id\":\"together\",\"type\":\"motion\",\"drives\":[{\"mate\":\"Track\",\"from\":0,\"to\":10},{\"mate\":\"Return\",\"from\":0,\"to\":-10}],\"samples\":2},{\"id\":\"guard\",\"type\":\"pinch\",\"a\":\"Slide\",\"b\":\"Stop\",\"minGapMm\":4}]");
    let report=geo_report(doc,"");
    geo_check(report,"together","failed");tc_issue(report,"mesh_collision",1);
    tc_fields(geo_issue(report,"pinch_risk"),"{\"minGapMm\":4,\"openGapMm\":15,\"gapMm\":0}");
    let first=tc_copy(tc_get(doc,"mechanical/rules/checks"));
    let repeat=tc_copy(tc_get(doc,"mechanical/rules/checks/0"));
    cg_j_text(repeat,"id","again");j_add(tc_get(doc,"mechanical/rules/checks"),0,repeat);
    report=geo_report(doc,"");geo_check(report,"again","failed");
    tc_fields(tc_get(report,"collisions/1"),"{\"motionId\":\"again\"}");
    tc_set(doc,"mechanical/rules/checks",first);
    tc_set(doc,"mechanical/rules/checks/0/drives/1/to",j_number(-3));
    report=geo_report(doc,"");tc_issue(report,"mesh_collision",0);tc_issue(report,"pinch_risk",1);
    tc_set(doc,"mechanical/rules/checks/0/drives/1/to",j_number(-1));
    report=geo_report(doc,"");geo_check(report,"guard","passed");
    tc_fields(report,"{\"status\":\"passed\"}");
    tc_set(doc,"mechanical/rules/checks/0/drives/1/to",j_number(-11));
    report=geo_report(doc,"");tc_issue(report,"invalid_geometry_rule",1);tc_issue(report,"pinch_unverified",1);
    tc_fields(report,"{\"sweepComplete\":false}");
    tc_set(data,"mates/1/limits",tc_json("[0,10]"));
    tc_set(doc,"mechanical/rules/checks/0/drives/1/to",j_number(10));
    report=geo_report(doc,"");geo_check(report,"together","passed");
    tc_issue(report,"pinch_unverified",1);
    return 0;
}

fn test_pinch_gap_opens_and_closes_inside_one_interval() {
    let doc=geo_stop(geo_fixture(),0,0);let data=tc_data(doc);
    tc_set(data,"connectors/2/position/y",j_number(44));
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,180]}");
    geo_checks(doc,"[{\"id\":\"gap\",\"type\":\"pinch\",\"a\":\"Slide\",\"b\":\"Stop\",\"minGapMm\":8}]");
    tc_issue(geo_report(doc,""),"pinch_unverified",1);
    let report=geo_report(doc,"--sweep --samples 2");
    tc_fields(geo_issue(report,"pinch_risk"),"{\"gapMm\":4,\"openGapMm\":19}");
    tc_set(doc,"mechanical/rules/checks/0/minGapMm",j_number(22));
    geo_check(geo_report(doc,"--sweep --samples 2"),"gap","passed");
    return 0;
}

fn test_assembly_paths_compute_travel_and_accept_the_clear_end_only() {
    let doc=geo_stop(geo_fixture(),0,20);
    geo_checks(doc,"[{\"id\":\"fromEnd\",\"type\":\"assemblyPath\",\"axis\":\"z\",\"target\":\"Slide\"}]");
    let rep=geo_report(doc,"");
    let r=geo_check(rep,"fromEnd","passed");
    tc_fields(r,"{\"approach\":\"negative\",\"checkedPairs\":2}");
    tc_fields(j_get(r,"positive"),"{\"status\":\"blocked\",\"offsetMm\":[0,0,26]}");
    tc_fields(j_get(r,"negative"),"{\"status\":\"clear\"}");
    tc_fields(tc_get(r,"positive/issues/0"),"{\"instanceB\":\"Stop\",\"code\":\"insertion_blocked\"}");
    ft_eq(j_integer(rep,"errorCount"),0,"an alternative is not an error");
    let check=tc_get(doc,"mechanical/rules/checks/0");
    cg_j_text(check,"side","positive");
    tc_fields(geo_issue(geo_report(doc,""),"assembly_blocked"),"{\"instanceB\":\"Stop\"}");
    cg_j_set(check,"axis",j_text("x"));
    geo_check(geo_report(doc,""),"fromEnd","passed");
    cg_j_set(check,"against",tc_json("[\"Stop\",\"stop\"]"));
    geo_issue(geo_report(doc,""),"invalid_geometry_rule");
    cg_j_set(check,"against",tc_json("[\"Slide\"]"));
    geo_issue(geo_report(doc,""),"invalid_geometry_rule");
    return 0;
}

fn test_axial_subassembly_uses_one_stroke_and_checks_companion_parts() {
    let doc=geo_stop(geo_fixture(),70,-10);let data=tc_data(doc);
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"wall\",\"name\":\"Wall\",\"partId\":\"part-arm\"}"));
    ground_link(data,"wall","{\"x\":70,\"y\":0,\"z\":12}");
    geo_checks(doc,"[{\"id\":\"group\",\"type\":\"assemblyPath\",\"target\":\"Slide\",\"movesWith\":[\"Stop\"],\"axis\":\"z\"}]");
    let r=geo_check(geo_report(doc,""),"group","passed");
    tc_fields(r,"{\"approach\":\"negative\",\"checkedPairs\":4}");
    tc_fields(j_get(r,"positive"),"{\"status\":\"blocked\",\"offsetMm\":[0,0,28]}");
    tc_fields(tc_get(r,"positive/issues/0"),"{\"instanceA\":\"Stop\",\"instanceB\":\"Wall\"}");
    let c=tc_get(doc,"mechanical/rules/checks/0");
    cg_j_text(c,"side","positive");
    geo_issue(geo_report(doc,""),"assembly_blocked");
    cg_j_set(c,"against",tc_json("[\"Stop\",\"Wall\"]"));
    geo_issue(geo_report(doc,""),"invalid_geometry_rule");
    cg_j_set(c,"against",tc_json("[\"Wall\"]"));
    cg_j_set(c,"movesWith",tc_json("[\"Slide\"]"));
    geo_issue(geo_report(doc,""),"invalid_geometry_rule");
    return 0;
}

fn test_pinned_assembly_path_matches_saved_rule_without_overriding_it() {
    let doc=geo_stop(geo_fixture(),0,20);
    geo_checks(doc,"[{\"id\":\"entry\",\"type\":\"assemblyPath\",\"axis\":\"z\",\"target\":\"Slide\"}]");
    let rule=tc_json("{\"id\":\"combined\",\"type\":\"mechanical\"}");
    j_add(rule,"checks",tc_copy(tc_get(doc,"mechanical/rules/checks")));
    let rep=geo_rule(doc,rule,0);
    ft_eq(cg_j_count(j_get(rep,"checks")),1,"one copy of exact match");
    tc_fields(geo_check(rep,"entry","passed"),"{\"approach\":\"negative\"}");
    tc_set(rule,"checks/0/axis",j_text("y"));
    geo_issue(geo_rule(doc,rule,1),"invalid_geometry_rule");
    return 0;
}

fn geo_bearing_ring(nodes,inner,outer) {
    let part=tc_copy(nodes);
    let circle=tc_json("{\"id\":\"outer\",\"type\":\"sketchPrimitive\",\"sketchId\":\"native-sketch-1\",\"primitive\":{\"id\":\"outer\",\"type\":\"circle\",\"center\":{\"x\":0,\"y\":0},\"radius\":4,\"segments\":32}}");
    cg_j_set(j_get(circle,"primitive"),"radius",tc_json(outer));tc_replace(tc_at(part,4),circle);
    if inner {
        let hole=tc_copy(circle);let extrude=tc_copy(tc_at(part,5));
        cg_j_set(hole,"id",j_text("inner"));cg_j_set(j_get(hole,"primitive"),"id",j_text("inner"));
        cg_j_set(j_get(hole,"primitive"),"radius",tc_json(inner));
        tc_replace(tc_at(part,5),hole);j_add(part,0,extrude);
    }
    return part;
}

// Two eccentric annuli 0.06 mm apart. Their centres translate together
// when the timing matches. A change to either speed or timing causes a
// real collision hidden between the two nominal endpoint samples.
fn test_planar_rotation_bound_respects_phase_and_different_easing() {
    let doc=geo_stop(geo_fixture(),0,0);let data=tc_data(doc);
    tc_set(doc,"mechanical/rules/minClearanceMm",j_number(0));
    tc_set(doc,"mechanical/rules/checkPhysicalContact",j_new(5,0));
    let nodes=geo_bearing_ring(tc_get(doc,"items/1/data/cad/nodes"),"1","4");
    tc_set(nodes,"4/primitive/center/x",j_number(10));
    tc_set(nodes,"5/primitive/center/x",j_number(10));
    tc_set(doc,"items/1/data/cad/nodes",nodes);
    tc_set(data,"connectors/2/position/x",tc_json("8.06"));
    let i=0;
    while i<2 {
        tc_update(tc_row(data,"mates",i),"{\"type\":\"revolute\",\"limits\":[0,720]}");
        i=i+1;
    }
    let clip=tc_json("{\"name\":\"Orbit\",\"id\":\"orbit\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-slide\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":180}]}]}");
    let second=tc_copy(tc_get(clip,"tracks/0"));cg_j_set(second,"mateId",j_text("ground-stop"));
    j_add(j_get(clip,"tracks"),0,second);
    let clips=j_array();j_add(clips,0,clip);tc_set(data,"animations",clips);
    let opts="--animation Orbit --samples 2";
    let r=geo_report(doc,opts);
    tc_fields(r,"{\"sweepComplete\":true,\"collisionCount\":0,\"sweepSamples\":2}");
    ft_gt(j_integer(r,"sweepProbes"),0,"real intervals are checked");
    ft_lt(j_integer(r,"sweepProbes"),80,"chord bound handles the close-running pair");
    // Two full turns have identical end poses. The entire interval matters.
    tc_set(clip,"tracks/0/keyframes/1/angle",j_number(720));
    tc_set(second,"keyframes/1/angle",j_number(720));
    let turns=geo_report(doc,opts);
    tc_fields(turns,"{\"sweepComplete\":true,\"collisionCount\":0,\"sweepSamples\":2}");
    ft_gt(j_integer(turns,"sweepProbes"),j_integer(r,"sweepProbes"),"multiple turns retain their travel");
    ft_lt(j_integer(turns,"sweepProbes"),240,"multi-turn motion stays within the planar bound");
    tc_set(clip,"tracks/0/keyframes/1/angle",j_number(180));
    tc_set(second,"keyframes/1/angle",j_number(360));
    tc_fields(geo_issue(geo_report(doc,opts),"mesh_collision"),"{\"betweenSamples\":true}");
    tc_set(second,"keyframes/1/angle",j_number(180));
    tc_set(second,"easing",j_text("smooth"));
    tc_fields(geo_issue(geo_report(doc,opts),"mesh_collision"),"{\"betweenSamples\":true}");
    return 0;
}

fn test_bearing_fit_checks_the_solid_and_the_worst_case_independently() {
    let doc=geo_stop(geo_fixture(),0,0);let data=tc_data(doc);
    tc_set(data,"instances/0/partId",j_text("part-base"));
    let nodes=tc_get(doc,"items/1/data/cad/nodes");
    let shell=tc_copy(tc_row(doc,"items",1));
    tc_update(shell,"{\"name\":\"Case\",\"id\":\"part-case\"}");
    tc_set(shell,"data/cad/nodes",geo_bearing_ring(nodes,"8.01","12"));
    j_add(j_get(doc,"items"),0,shell);
    tc_set(doc,"items/0/data/cad/nodes",geo_bearing_ring(nodes,0,"3.99"));
    tc_set(doc,"items/1/data/cad/nodes",geo_bearing_ring(nodes,"4","8"));
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"case\",\"name\":\"Case\",\"partId\":\"part-case\"}"));
    ground_link(data,"case","{\"x\":0,\"y\":0,\"z\":0}");
    tc_set(doc,"mechanical/rules/minClearanceMm",j_number(0));
    geo_checks(doc,"[{\"id\":\"seat\",\"type\":\"bearingFit\",\"axis\":\"z\",\"centerMm\":[0,0,2.5],\"widthMm\":5,\"shaft\":\"Slide\",\"bearing\":\"Stop\",\"housing\":\"Case\",\"shaftMm\":[7.975,7.985],\"boreMm\":[7.999,8.001],\"outsideMm\":[15.999,16.001],\"housingMm\":[16.01,16.025],\"innerClearanceMm\":[0.014,0.026],\"outerClearanceMm\":[0.009,0.026]}]");
    let report=geo_report(doc,"");
    if j_integer(report,"errorCount") {m_print(2,j_encode(report));}
    tc_fields(geo_check(report,"seat","passed"),"{\"innerClearanceMm\":[0.014,0.026],\"outerClearanceMm\":[0.009,0.026]}");
    let rule=tc_get(doc,"mechanical/rules/checks/0");
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"clamp\",\"name\":\"Clamp\",\"partId\":\"part-arm\"}"));
    ground_link(data,"clamp","{\"x\":0,\"y\":0,\"z\":5}");
    cg_j_set(rule,"stops",tc_json("[{\"part\":\"Clamp\",\"side\":\"positive\",\"radiusMm\":6,\"maxGapMm\":0.001}]"));
    let stop=geo_check(geo_report(doc,""),"seat","passed");
    tc_fields(tc_get(stop,"stops/0"),"{\"samples\":16,\"worstGapMm\":0,\"passed\":true}");
    tc_set(data,"connectors/6/position/z",tc_json("5.25"));
    tc_fields(geo_issue(geo_report(doc,""),"bearing_stop"),"{\"instanceB\":\"Clamp\",\"worstGapMm\":0.25}");
    tc_set(rule,"stops/0/radiusMm",j_number(9));
    geo_issue(geo_report(doc,""),"invalid_geometry_rule");
    tc_set(rule,"stops/0/radiusMm",j_number(6));
    tc_set(data,"connectors/6/position/z",j_number(5));
    cg_j_set(rule,"shaftMm",tc_json("[7.975,7.985001]"));
    tc_fields(geo_issue(geo_report(doc,""),"bearing_fit"),"{\"minMm\":0.013999,\"dimension\":\"innerClearanceMm\"}");
    cg_j_set(rule,"shaftMm",tc_json("[7.975,7.985]"));
    cg_j_set(rule,"centerMm",tc_json("[0.003,0,2.5]"));
    geo_issue(geo_report(doc,""),"bearing_land");
    cg_j_set(rule,"centerMm",tc_json("[0,0,2.5]"));cg_j_set(rule,"widthMm",j_number(4));
    tc_fields(geo_issue(geo_report(doc,""),"bearing_land"),"{\"dimension\":\"widthMm\"}");
    cg_j_set(rule,"boreMm",tc_json("[8.01,8]"));
    geo_issue(geo_report(doc,""),"invalid_geometry_rule");
    return 0;
}

fn test_assembly_and_maintenance_paths_use_real_meshes() {
    let doc=geo_stop(geo_fixture(),1,20);
    geo_checks(doc,"[{\"id\":\"install\",\"type\":\"insertion\",\"target\":\"Slide\",\"offsetMm\":[0,0,100]},{\"id\":\"service\",\"type\":\"removal\",\"target\":\"Slide\",\"offsetMm\":[0,0,100]}]");
    let report=geo_report(doc,"");tc_fields(report,"{\"collisionCount\":0,\"errorCount\":2}");
    let insert=geo_issue(report,"insertion_blocked");let remove=geo_issue(report,"removal_blocked");
    ft_eq(tc_num(j_get(insert,"progress"))+tc_num(j_get(remove,"progress")),1000000,"opposite directions");
    tc_set(doc,"mechanical/rules/checks/0/exclude",tc_json("[\"stop\"]"));
    tc_set(doc,"mechanical/rules/checks/1/offsetMm",tc_json("[20,0,0]"));
    report=geo_report(doc,"");tc_fields(report,"{\"status\":\"passed\"}");
    tc_set(doc,"mechanical/rules/checks/1/offsetMm",tc_json("[0,0,100]"));
    tc_set(doc,"mechanical/rules/checks/1/movesWith",tc_json("[\"Stop\"]"));
    tc_fields(geo_report(doc,""),"{\"status\":\"passed\"}");
    tc_set(doc,"mechanical/rules/checks/0/exclude",tc_json("[\"absent\"]"));
    tc_issue(geo_report(doc,""),"invalid_geometry_rule",1);
    return 0;
}

fn test_access_waypoints_clear_a_stop_and_report_intermediate_obstructions() {
    let doc=geo_stop(geo_fixture(),1,20);
    geo_checks(doc,"[{\"id\":\"fit\",\"type\":\"insertion\",\"target\":\"Slide\",\"offsetMm\":[0,0,100],\"waypointsMm\":[[200,0,100],[200,0,0]]},{\"id\":\"out\",\"type\":\"removal\",\"target\":\"Slide\",\"offsetMm\":[0,0,100],\"waypointsMm\":[[200,0,0],[200,0,100]]}]");
    let report=geo_report(doc,"");
    tc_fields(geo_check(report,"fit","passed"),"{\"segmentsChecked\":3,\"checkedPairs\":1}");
    tc_fields(geo_check(report,"out","passed"),"{\"segmentsChecked\":3,\"checkedPairs\":1}");
    // Both endpoints and both corners are clear. A stop partway up the
    // displaced vertical leg catches implementations checking only corners.
    geo_stop(doc,201,20);
    report=geo_report(doc,"");
    let fit=geo_issue(report,"insertion_blocked");let out=geo_issue(report,"removal_blocked");
    tc_fields(fit,"{\"segmentIndex\":1,\"checkId\":\"fit\"}");
    tc_fields(out,"{\"segmentIndex\":1,\"checkId\":\"out\"}");
    ft_ok(tc_num(j_get(fit,"segmentProgress"))>500000,"insertion traverses the middle segment downwards");
    ft_eq(tc_num(j_get(fit,"segmentProgress"))+tc_num(j_get(out,"segmentProgress")),1000000,"opposite segment directions");
    let sum=tc_num(j_get(fit,"progress"))+tc_num(j_get(out,"progress"));
    ft_ok(sum>=999999 && sum<=1000000,"complementary progress with rounding to six decimals");
    // At a one millimetre gap only the check with a two millimetre
    // handling allowance should fail. All corners are still clear.
    geo_stop(doc,211,20);
    tc_set(doc,"mechanical/rules/checks/0/minClearanceMm",j_number(2));
    report=geo_report(doc,"");
    tc_fields(geo_issue(report,"insertion_blocked"),"{\"segmentIndex\":1}");
    geo_check(report,"out","passed");
    tc_set(doc,"mechanical/rules/checks/0/minClearanceMm",j_number(0));
    // An obstacle in the horizontal departure segment belongs to the
    // last insertion segment and the first removal segment.
    geo_stop(doc,100,0);
    report=geo_report(doc,"");
    tc_fields(geo_issue(report,"insertion_blocked"),"{\"segmentIndex\":2}");
    tc_fields(geo_issue(report,"removal_blocked"),"{\"segmentIndex\":0}");
    tc_set(doc,"mechanical/rules/checks/0/movesWith",tc_json("[\"Stop\"]"));
    tc_set(doc,"mechanical/rules/checks/1/exclude",tc_json("[\"Stop\"]"));
    tc_fields(geo_report(doc,""),"{\"status\":\"passed\"}");
    return 0;
}

fn test_waypoint_schema_rejects_bad_vectors_and_zero_length_legs() {
    let doc=geo_fixture();
    let rule=tc_json("{\"id\":\"assembly\",\"type\":\"mechanical\",\"checks\":[{\"id\":\"fit\",\"type\":\"insertion\",\"target\":\"Slide\",\"offsetMm\":[0,0,100]}]}");
    let bad=tc_json("[[],{},true,[[1,2]],[[0,0,0]],[[0,0,100]],[[1,0,0],[1,0,0]],[[1,0,2],[0,0,0]]]");
    let many=j_array();let i=0;
    while i<33 {j_add(many,0,tc_json(ft_p_cat3("[",m_int(i+1),",0,0]")));i=i+1;}
    j_add(bad,0,many);
    let p=pc_first(bad);
    while p {
        cg_j_set(tc_row(rule,"checks",0),"waypointsMm",tc_copy(p));
        geo_rule(doc,rule,2);p=load64(p+24);
    }
    return 0;
}

fn test_static_and_mid_swing_ground_clearance() {
    let doc=geo_stop(geo_fixture(),100,0);let data=tc_data(doc);
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[-90,90]}");
    tc_set(data,"actuators",tc_json("[{\"id\":\"drive\",\"type\":\"servo\",\"mateId\":\"ground-slide\",\"homeDeg\":-90}]"));
    tc_update(tc_row(data,"connectors",0),"{\"position\":{\"x\":0,\"y\":0,\"z\":35},\"rotation\":{\"x\":90,\"y\":0,\"z\":0}}");
    tc_set(data,"connectors/1/position",tc_json("{\"x\":0,\"y\":20,\"z\":0}"));
    geo_checks(doc,"[{\"id\":\"floor\",\"type\":\"ground\",\"minClearanceMm\":3,\"exclude\":[\"stop\"]}]");
    tc_fields(geo_report(doc,""),"{\"status\":\"passed\"}");
    let report=geo_report(doc,"--sweep --samples 2");
    tc_fields(geo_issue(report,"ground_clearance"),"{\"instanceA\":\"Slide\",\"gapMm\":-5,\"minClearanceMm\":3}");
    geo_check(report,"floor","failed");
    tc_set(doc,"mechanical/rules/checks/0/groundZMm",j_number(-10));
    tc_fields(geo_report(doc,"--sweep --samples 2"),"{\"status\":\"passed\"}");
    return 0;
}

fn test_pinned_pair_clearance_and_between_sample_window_interference() {
    let doc=geo_stop(geo_fixture(),1,7);
    let rule=tc_json("{\"type\":\"mechanical\",\"id\":\"mechanical\",\"checks\":[{\"type\":\"clearance\",\"id\":\"fit\",\"a\":\"Slide\",\"b\":\"Stop\",\"minClearanceMm\":1.8,\"toleranceAMm\":0.05,\"toleranceBMm\":0.2}]}");
    let failed=geo_rule(doc,rule,1);
    tc_fields(geo_issue(failed,"tolerance_clearance"),"{\"gapMm\":2,\"worstCaseGapMm\":1.75,\"checkId\":\"fit\"}");
    tc_fields(geo_check(failed,"fit","failed"),"{\"minObservedMm\":2,\"worstCaseGapMm\":1.75}");
    tc_set(rule,"checks/0/toleranceBMm",tc_json("0.15"));geo_rule(doc,rule,0);
    tc_set(rule,"checks/0/toleranceBm",j_number(1));geo_rule(doc,rule,2);
    doc=slider_doc();let data=tc_data(doc);
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"stop\",\"partId\":\"part-arm\",\"name\":\"Stop\",\"collision\":false}"));
    ground_link(data,"stop","{\"x\":1,\"y\":30,\"z\":55}");
    let blocked=geo_rule(doc,slider_rule(),1);
    tc_fields(blocked,"{\"code\":\"collision\"}");tc_fields(j_get(blocked,"evidence"),"{\"betweenSamples\":true}");
    let v=tc_num(j_get(blocked,"failedAtMm"));
    ft_gt(v,-20000000,"inside missed interval");ft_lt(v,-10000000,"before next nominal sample");
    return 0;
}

fn test_bolt_pattern_tool_cylinder_and_contact_policy() {
    // Use the live bolted-plates fixture through offline apply. Each plate
    // has four through holes, with their seating planes at Z = 4 mm.
    let path=tc_write(tc_path("plates.json"),tc_read(tc_arm));
    let ops=j_get(tc_load(tc_fixture("live/bolted-plates.json")),"setup");
    let tool=tc_json("{\"op\":\"set_mech_rules\",\"checks\":[{\"id\":\"driver\",\"type\":\"toolAccess\",\"connection\":\"BaseToTop\",\"side\":\"a\",\"diameterMm\":2,\"lengthMm\":20}]}");
    j_add(ops,0,tool);tc_output(ft_vec_push(tc_project(path,"apply"),j_encode(ops)),0);
    let doc=tc_document(path);let opts="--assembly TestAsm";
    let report=geo_report(doc,opts);
    tc_fields(geo_check(report,"driver","passed"),"{\"holesChecked\":4}");
    tc_fields(report,"{\"status\":\"passed\",\"clearanceCount\":0}");
    let rule=tc_get(doc,"mechanical/rules/checks/0");
    tc_set(rule,"diameterMm",j_number(6));
    report=geo_report(doc,opts);
    tc_fields(geo_issue(report,"tool_access_blocked"),"{\"instanceB\":\"TopInst\",\"checkId\":\"driver\",\"holeIndex\":0}");
    ft_eq(cg_j_count(tc_select(j_get(report,"issues"),"code","tool_access_blocked")),4,"all blocked holes");
    tc_set(rule,"offsetMm",j_number(4));report=geo_report(doc,opts);
    geo_check(report,"driver","passed");
    tc_set(doc,"mechanical/connections/0/allowContact",j_new(5,0));
    tc_issue(geo_report(doc,opts),"insufficient_clearance",1);
    tc_set(doc,"mechanical/connections/0/allowContact",j_new(5,1));
    tc_issue(geo_report(doc,opts),"insufficient_clearance",0);
    tc_set(rule,"connection",j_text("Missing"));tc_issue(geo_report(doc,opts),"invalid_geometry_rule",1);
    return 0;
}

fn test_geometry_rule_validation_and_saved_input() {
    let docs=tc_json("[{\"type\":\"removal\",\"target\":\"Slide\",\"offsetMm\":[0,0,0]},{\"type\":\"ground\",\"minClearanceMm\":-1},{\"type\":\"pinch\",\"a\":\"Slide\",\"b\":\"Slide\",\"minGapMm\":4},{\"type\":\"motion\",\"drives\":[{\"mate\":\"a\",\"from\":0,\"to\":1}]},{\"type\":\"toolAccess\",\"diameterMm\":0,\"lengthMm\":1},{\"type\":\"unknown\"}]");
    let doc=geo_fixture();let p=pc_first(docs);
    while p {
        let rule=tc_json("{\"id\":\"m\",\"type\":\"mechanical\",\"checks\":[]}");
        cg_j_text(p,"id","case");j_add(j_get(rule,"checks"),0,tc_copy(p));
        geo_rule(doc,rule,2);p=load64(p+24);
    }
    let path=tc_write(tc_path("invalid.json"),j_encode(doc));
    let raw=tc_read(path);
    tc_run(ft_vec_push(tc_project(path,"apply"),"[{\"op\":\"set_mech_rules\",\"checks\":[{\"id\":\"x\",\"type\":\"typo\"}]}]"),1);
    tc_unchanged(path,raw,m_len(raw));
    geo_checks(doc,"[{\"id\":\"wrong\",\"type\":\"pinch\",\"a\":\"Slide\",\"b\":\"Stop\",\"minGapMM\":4}]");
    tc_issue(geo_report(doc,""),"invalid_geometry_rule",1);
    return 0;
}

fn test_spinning_rotor_on_a_swinging_carrier() {
    // At halfway the carrier aims diagonally at the stop and the rotor
    // sweeps through it. Neither endpoint, nor either drive alone, hits.
    let doc=geo_stop(geo_fixture(),58,10);let data=tc_data(doc);
    tc_set(doc,"mechanical/rules/checkPhysicalContact",j_new(5,0));
    tc_set(data,"connectors/2/position/y",j_number(63));
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"name\":\"Swing\",\"limits\":[0,90]}");
    j_add(j_get(data,"instances"),0,tc_json("{\"name\":\"Rotor\",\"id\":\"rotor\",\"partId\":\"part-arm\"}"));
    ground_link(data,"rotor","{\"x\":60,\"y\":0,\"z\":10}");
    tc_set(data,"mates/2/a/instanceId",j_text("slide"));
    tc_update(tc_row(data,"connectors",4),"{\"instanceId\":\"slide\",\"rotation\":{\"x\":90,\"y\":0,\"z\":0}}");
    tc_update(tc_row(data,"mates",2),"{\"type\":\"revolute\",\"name\":\"Spin\",\"limits\":[0,180]}");
    tc_set(data,"actuators",tc_json("[{\"id\":\"swing\",\"type\":\"servo\",\"mateId\":\"ground-slide\",\"homeDeg\":0},{\"id\":\"spin\",\"type\":\"servo\",\"mateId\":\"ground-rotor\",\"homeDeg\":0}]"));
    tc_fields(geo_report(doc,"--sweep --samples 2"),"{\"status\":\"passed\",\"sweepComplete\":true}");
    geo_checks(doc,"[{\"id\":\"turn\",\"type\":\"motion\",\"samples\":2,\"drives\":[{\"mate\":\"Swing\",\"from\":0,\"to\":90},{\"mate\":\"Spin\",\"from\":0,\"to\":180}]}]");
    let report=geo_report(doc,"");
    tc_fields(geo_issue(report,"mesh_collision"),"{\"motionId\":\"turn\",\"betweenSamples\":true,\"progress\":0.5}");
    geo_stop(doc,28,30);tc_set(data,"connectors/2/position/y",j_number(0));
    tc_fields(geo_report(doc,""),"{\"status\":\"passed\",\"sweepComplete\":true,\"sweepProbes\":0}");
    return 0;
}

// A trim panel remains seated when the hatch carrying it rotates. Rounding
// independently transformed vertices to nanometres must not create a clash.
fn test_rotated_flush_mount_preserves_contact() {
    let doc=geo_fixture();let data=tc_data(doc);
    tc_set(doc,"items/1/data/cad/nodes/4/p0/x",tc_json("-5.246395"));
    tc_set(doc,"items/1/data/cad/nodes/4/p1/x",tc_json("5.387931"));
    tc_update(tc_row(data,"mates",0),"{\"type\":\"fasten\"}");
    tc_update(tc_row(data,"connectors",0),"{\"rotation\":{\"x\":0,\"y\":70,\"z\":0}}");
    tc_update(tc_row(data,"connectors",2),"{\"instanceId\":\"slide\",\"position\":{\"x\":2.357,\"y\":3.9,\"z\":5}}");
    tc_update(tc_get(data,"mates/1/a"),"{\"instanceId\":\"slide\"}");
    let report=geo_report(doc,"");
    tc_fields(report,"{\"checkedPairs\":1,\"collisionCount\":0,\"clearanceCount\":0}");
    tc_fields(tc_output(tc_project(tc_path("probe.json"),"measure Slide Stop"),0),"{\"meshOverlapping\":false}");
    tc_set(data,"connectors/2/position/z",tc_json("5.01"));
    let gap=geo_report(doc,"");
    tc_fields(gap,"{\"collisionCount\":0,\"clearanceCount\":1}");
    tc_issue(gap,"insufficient_clearance",1);
    tc_set(data,"connectors/2/position/z",tc_json("4.99"));
    tc_issue(geo_report(doc,""),"mesh_collision",1);
    tc_fields(tc_output(tc_project(tc_path("probe.json"),"measure Slide Stop"),0),"{\"meshOverlapping\":true}");
    return 0;
}

// A 2 mm cube spins on a 30 mm arm while the arm turns half a revolution.
// The cube reaches the fixed stop halfway through its turn and the
// counter-rotating one a quarter of the way through. Both endpoints clear.
fn geo_orbit(turn) {
    let doc=geo_fixture();let data=tc_data(doc);
    tc_set(doc,"mechanical/rules/checkPhysicalContact",j_new(5,0));
    tc_update(tc_get(doc,"items/1/data/cad/nodes/4"),"{\"p0\":{\"x\":-1,\"y\":-1},\"p1\":{\"x\":1,\"y\":1}}");
    tc_set(doc,"items/1/data/cad/nodes/5/depth",j_number(2));
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,180]}");
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"ball\",\"name\":\"Ball\",\"partId\":\"part-arm\"}"));
    ground_link(data,"ball","{\"x\":30,\"y\":0,\"z\":0}");
    tc_set(data,"connectors/4/instanceId",j_text("slide"));
    tc_set(data,"mates/2/a/instanceId",j_text("slide"));
    tc_set(data,"mates/2/type",j_text("revolute"));
    tc_set(data,"connectors/2/position",tc_json("{\"x\":0,\"y\":30,\"z\":0}"));
    let clip=tc_json("{\"id\":\"orbit\",\"name\":\"Orbit\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-slide\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":180}]},{\"mateId\":\"ground-ball\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":360}]}]}");
    if turn {
        tc_set(data,"connectors/2/position/y",j_number(0));
        tc_set(data,"connectors/3/position",tc_json("{\"x\":0,\"y\":-30,\"z\":0}"));
        tc_set(data,"mates/1/type",j_text("revolute"));
        j_add(j_get(clip,"tracks"),0,tc_json("{\"mateId\":\"ground-stop\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":-180}]}"));
    }
    let clips=j_array();j_add(clips,0,clip);tc_set(data,"animations",clips);
    return doc;
}

fn test_nested_rotation_preserves_between_sample_collision_and_gap() {
    let turn=0;let opts="--animation Orbit --samples 2";
    while turn<=1 {
        let doc=geo_orbit(turn);
        let report=geo_report(doc,opts);
        tc_fields(report,"{\"sweepSamples\":2,\"sweepComplete\":true,\"collisionCount\":1}");
        tc_fields(geo_issue(report,"mesh_collision"),"{\"betweenSamples\":true}");
        geo_stop(doc,0,3);report=geo_report(doc,opts);
        tc_fields(report,"{\"sweepComplete\":true,\"collisionCount\":0,\"clearanceCount\":1}");
        // The finder reports a violating pose, which can precede closest
        // approach when the two tracks move in opposite directions.
        let gap=geo_issue(report,"insufficient_clearance");
        tc_fields(gap,"{\"betweenSamples\":true}");
        ft_ge(tc_num(j_get(gap,"gapMm")),1000000,"axial separation");
        ft_lt(tc_num(j_get(gap,"gapMm")),2000000,"a real gap violation");
        if !turn {tc_fields(gap,"{\"gapMm\":1,\"ms\":500}");}
        geo_stop(doc,0,7);report=geo_report(doc,opts);
        tc_fields(report,"{\"status\":\"passed\",\"sweepComplete\":true,\"sweepProbes\":0}");
        turn=turn+1;
    }
    return 0;
}

fn test_independently_driven_bearing_rows_clear_both_revolutions() {
    let file=tc_opencar("Bearing-Motion.pcad.ir");if !file {return 0;}
    let args=tc_project(file,"query --mrc --animation BearingMotion --samples 3");
    let report=j_get(tc_output(args,0),"mrc");
    tc_fields(report,"{\"status\":\"passed\",\"checkedPairs\":595,\"sweepSamples\":3,\"sweepIntervals\":2,\"sweepComplete\":true,\"sweepProbes\":0}");
    return 0;
}

fn test_flush_face_rotation_completes_without_probe_exhaustion() {
    let doc=geo_fixture();let data=tc_data(doc);
    tc_set(doc,"mechanical/rules/minClearanceMm",j_number(0));
    tc_set(doc,"mechanical/rules/checkPhysicalContact",j_new(5,0));
    // Slide occupies Z in [0,5]; Stop sits flush at Z in [5,10].
    geo_stop(doc,0,5);
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"name\":\"Spin\",\"limits\":[0,720]}");
    let clip=tc_json("{\"id\":\"spin\",\"name\":\"FullTurn\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-slide\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":720}]}]}");
    let clips=j_array();j_add(clips,0,clip);tc_set(data,"animations",clips);
    let report=geo_report(doc,"--animation FullTurn --samples 3");
    tc_fields(report,"{\"status\":\"passed\",\"collisionCount\":0,\"sweepComplete\":true}");
    ft_lt(j_integer(report,"sweepProbes"),100,"flush face XY rotation avoids probe exhaustion");
    return 0;
}

fn test_requirements_cache_respects_stricter_clearance_rules() {
    let doc=geo_fixture();
    // Gap between Slide (Z<=5) and Stop (Z>=7) is exactly 2 mm; rotating about Z keeps it 2 mm.
    geo_stop(doc,1,7);
    tc_update(tc_row(tc_data(doc),"mates",0),"{\"type\":\"revolute\",\"name\":\"Spin\",\"limits\":[0,90]}");
    let spec=tc_json("{\"version\":1,\"assembly\":\"Arm assembly\",\"rules\":[{\"id\":\"loose\",\"type\":\"mechanical\",\"minClearanceMm\":1},{\"id\":\"strict\",\"type\":\"mechanical\",\"minClearanceMm\":3},{\"id\":\"sweep\",\"type\":\"mechanical\",\"sweepJoints\":true,\"samples\":2,\"minClearanceMm\":1}]}");
    let path=tc_write(tc_path("cache_rules.json"),j_encode(doc));
    let out=tc_input(tc_project(path,"check-requirements -"),j_encode(spec),1);
    tc_fields(tc_row(out,"results",0),"{\"id\":\"loose\",\"passed\":true,\"clearanceCount\":0,\"collisionCount\":0}");
    tc_fields(tc_row(out,"results",1),"{\"id\":\"strict\",\"passed\":false,\"clearanceCount\":1,\"collisionCount\":0}");
    tc_fields(tc_row(out,"results",2),"{\"id\":\"sweep\",\"passed\":true,\"sweepComplete\":true,\"clearanceCount\":0,\"collisionCount\":0}");
    return 0;
}

fn test_nested_and_multi_shell_containment_detected() {
    let doc=geo_fixture();let data=tc_data(doc);
    tc_set(doc,"mechanical/rules/minClearanceMm",j_number(0));
    tc_set(doc,"mechanical/rules/checkPhysicalContact",j_new(5,0));
    tc_set(data,"mates/0/type",j_text("fasten"));
    let inner=tc_copy(tc_row(doc,"items",1));
    tc_update(inner,"{\"id\":\"part-inner\",\"name\":\"Inner\"}");
    tc_update(tc_get(inner,"data/cad/nodes/4"),"{\"p0\":{\"x\":2,\"y\":-2},\"p1\":{\"x\":8,\"y\":2}}");
    tc_set(inner,"data/cad/nodes/5/depth",j_number(3));
    j_add(j_get(doc,"items"),0,inner);
    tc_set(data,"instances/1/partId",j_text("part-inner"));
    // Inner sits strictly inside Slide ([0,10]x[-20,20]x[0,5]) with no boundary contact.
    geo_stop(doc,0,1);
    tc_issue(geo_report(doc,""),"mesh_collision",1);
    // Also detect containment when the inner body is rotated around Z.
    tc_update(tc_row(data,"connectors",2),"{\"position\":{\"x\":0,\"y\":0,\"z\":1},\"rotation\":{\"x\":0,\"y\":0,\"z\":35}}");
    tc_update(tc_get(inner,"data/cad/nodes/4"),"{\"p0\":{\"x\":4,\"y\":-1},\"p1\":{\"x\":6,\"y\":1}}");
    tc_set(data,"connectors/2/position/x",j_number(0));
    tc_issue(geo_report(doc,""),"mesh_collision",1);
    // Moving inner outside clears the collision.
    geo_stop(doc,0,10);
    tc_fields(geo_report(doc,""),"{\"status\":\"passed\",\"collisionCount\":0}");
    return 0;
}

// The fast shaft makes eight turns while the other moves through 90°.
// Even at its maximum radius the fast bar cannot reach the other in the
// first half. An impact during a later turn must keep its original time.
fn test_multi_turn_geared_sweep_preserves_late_witness() {
    let doc=geo_stop(geo_fixture(),40,0);let data=tc_data(doc);
    tc_set(doc,"mechanical/rules/minClearanceMm",j_number(0));
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"limits\":[0,90]}");
    tc_update(tc_row(data,"mates",1),"{\"type\":\"revolute\",\"limits\":[0,2880]}");
    tc_set(data,"couplings",tc_json("[{\"type\":\"gear\",\"masterMateId\":\"ground-slide\",\"slaveMateId\":\"ground-stop\",\"ratio\":32}]"));
    tc_set(data,"animations",tc_json("[{\"name\":\"Reduction\",\"id\":\"reduction\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-slide\",\"easing\":\"smooth\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":90}]}]}]"));
    let opts="--animation Reduction --samples 2";
    let r=geo_report(doc,opts);
    tc_fields(r,"{\"sweepSamples\":2,\"sweepIntervals\":1,\"sweepComplete\":true,\"collisionCount\":1}");
    let hit=geo_issue(r,"mesh_collision");
    tc_fields(hit,"{\"betweenSamples\":true}");
    ft_gt(tc_num(j_get(hit,"ms")),500000000,"second half of the same continuous interval");
    geo_stop(doc,42,0);
    tc_fields(geo_report(doc,opts),"{\"sweepComplete\":true,\"collisionCount\":0,\"status\":\"passed\"}");
    return 0;
}
