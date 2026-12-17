// Offline acceptance checks run the native CLI, including stdin and binary files.
import "support/slider.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn arm_rule() {return tc_row(tc_load(tc_spec),"rules",1);}

fn arm_rules(rule) {
    let spec=tc_json("{\"version\":1,\"assembly\":\"Arm assembly\",\"rules\":[]}");
    if rule {j_add(j_get(spec,"rules"),0,tc_copy(rule));}
    return spec;
}

fn check_candidate(path,spec,status) {
    let size=m_take(8);
    let before=ft_read_file(path,size);
    ft_require(before,"read candidate before check");
    let report=tc_input(tc_project(path,"check-requirements -"),j_encode(spec),status);
    tc_unchanged(path,before,load64(size));
    ft_eq(j_value(j_get(report,"passed")),status==0,"pass flag matches exit status");
    ft_eq(j_value(j_get(report,"ok")),status!=2,"invalid input distinguished from unmet rule");
    if status!=2 {
        let count=cg_j_count(j_get(spec,"rules"));
        ft_eq(j_integer(report,"passedCount")+j_integer(report,"failedCount"),count,"all rules counted");
        ft_require_eq(cg_j_count(j_get(report,"results")),count,"one result per rule");
        let i=0;
        while i<count {
            ft_str_eq(j_string(tc_row(report,"results",i),"id"),j_string(tc_row(spec,"rules",i),"id"),"rule order");
            i=i+1;
        }
    }
    return report;
}

fn valid_example(path,count) {
    let result=tc_output(ft_vec_push(tc_cmd("--validate-requirements"),path),0);
    ft_str_eq(j_string(result,"status"),"valid",path);
    ft_eq(j_integer(result,"ruleCount"),count,path);
    ft_ok(!j_get(result,"passed"),"validation alone cannot certify a product");
    return 0;
}

fn test_requirements_examples() {
    let help=ft_proc_stdout(tc_run(tc_cmd("--help"),0));
    ft_str_has(help,"--validate-requirements","validation command");
    ft_str_has(help,"--mcp [--requirements","pinning option");
    valid_example(tc_spec,2);
    valid_example("examples/opencar.requirements.json",18);
    valid_example("examples/opencar-geometry.requirements.json",1);
    valid_example("examples/opencar-bom.requirements.json",1);
    return 0;
}

fn test_opencar_engineering_requirements() {
    let product=tc_opencar("product.requirements.json");if !product {return 0;}
    valid_example(product,19);
    valid_example(tc_opencar("Frame.requirements.json"),1);
    valid_example(tc_opencar("Rolling-Chassis.requirements.json"),6);
    valid_example(tc_opencar("Front-Left-Wheel.assembly.requirements.json"),1);
    valid_example(tc_opencar("Rear-Left-Wheel.assembly.requirements.json"),1);
    return 0;
}

fn check_opencar_trim(assembly,rules,side,suffix) {
    let door=tc_one(rules,"id",m_cat("door.",side));
    let window=tc_one(rules,"id",m_cat("window.",side));
    let moving=j_encode(j_get(door,"movesWith"));
    let fixed=j_encode(j_get(window,"stationary"));
    let names=tc_json("[\"TrimCard_\",\"InnerPull_\",\"DoorArm_\",\"DoorBin_\",\"Speaker_\",\"WindowControls_\",\"WindowIndex0_\"]");
    let part=pc_first(names);
    while part {
        let name=m_cat(j_value(part),suffix);
        tc_instance(assembly,name);
        let quoted=ft_p_cat3("\"",name,"\"");
        ft_str_has(moving,quoted,m_cat("moves with door ",name));
        ft_str_has(fixed,quoted,m_cat("stays put during glass travel ",name));
        part=load64(part+24);
    }
    return 0;
}

fn test_opencar_cabin_in_motion_checks() {
    let car=tc_opencar("OpenCar-EV1.pcad.ir");if !car {return 0;}
    let spec=tc_load(tc_opencar("product.requirements.json"));
    let assembly=tc_get(tc_output(ft_vec_push(tc_cmd("--dump"),car),0),"items/0/data");
    let rules=j_get(spec,"rules");
    check_opencar_trim(assembly,rules,"front.left","FL");
    check_opencar_trim(assembly,rules,"front.right","FR");
    check_opencar_trim(assembly,rules,"rear.left","RL");
    check_opencar_trim(assembly,rules,"rear.right","RR");
    let checks=j_get(tc_one(rules,"id","assembly.mechanical"),"checks");
    let hood=tc_one(checks,"id","grip.ClusterPeak");
    tc_fields(hood,"{\"type\":\"clearance\",\"a\":\"SteeringWheel\",\"b\":\"ClusterPeak\",\"minClearanceMm\":32}");
    return 0;
}

fn invalid_input(args,text) {
    let error=tc_input(args,text,2);
    ft_str_eq(j_string(error,"status"),"invalid",text);
    ft_ok(!j_value(j_get(error,"ok")) && !j_value(j_get(error,"passed")),"bad input never passes");
    return 0;
}

fn invalid_spec(text) {return invalid_input(tc_cmd("--validate-requirements -"),text);}
fn invalid_rule(text) {return invalid_spec(j_encode(arm_rules(tc_json(text))));}
fn invalid_rotation(fields) {return invalid_spec(j_encode(arm_rules(tc_update(arm_rule(),fields))));}

fn test_requirements_reject_invalid_documents() {
    invalid_input(tc_cmd("--validate-requirements"),"{");
    invalid_input(tc_project(tc_arm,"check-requirements"),"{");
    invalid_input(tc_cmd("--live --socket /no/socket check-requirements -"),"{");
    invalid_input(tc_cmd("--live --server http://127.0.0.1:1 check-requirements -"),"{");
    invalid_spec("{");invalid_spec("{\"version\":1,\"version\":1}");invalid_spec("");
    invalid_spec("null");invalid_spec("{}");invalid_spec("[]");
    invalid_spec(j_encode(arm_rules(0)));
    invalid_spec(j_encode(tc_update(tc_load(tc_spec),"{\"version\":2}")));
    invalid_spec(j_encode(tc_update(tc_load(tc_spec),"{\"assembly\":\"\"}")));
    invalid_spec(j_encode(tc_update(tc_load(tc_spec),"{\"skip\":true}")));
    let repeated=arm_rules(arm_rule());
    j_add(j_get(repeated,"rules"),0,arm_rule());
    invalid_spec(j_encode(repeated));
    invalid_rule("{\"id\":\"missing\"}");
    invalid_rule("{\"type\":\"manual\",\"id\":\"unimplemented\"}");
    invalid_rule("{\"type\":\"present\",\"id\":\"empty\",\"instances\":[]}");
    invalid_rule("{\"type\":\"present\",\"id\":\"duplicate\",\"instances\":[\"x\",\"x\"]}");
    invalid_rule("{\"type\":\"mechanical\",\"id\":\"invalid\",\"maxWarnings\":-1}");
    invalid_rule("{\"type\":\"bomUsage\",\"id\":\"invalid\",\"minLines\":0}");
    check_candidate(tc_arm,arm_rules(0),2);
    return 0;
}

fn test_requirements_reject_invalid_rotation() {
    invalid_rotation("{\"id\":\"\"}");
    invalid_rotation("{\"axis\":\"up\"}");
    invalid_rotation("{\"rangeDeg\":[10,0]}");
    invalid_rotation("{\"rangeDeg\":[0]}");
    invalid_rotation("{\"rangeDeg\":[0,\"90\"]}");
    invalid_rotation("{\"rangeDeg\":[0,0]}");
    invalid_rotation("{\"homeDeg\":95}");
    invalid_rotation("{\"homePose\":{\"translationMm\":[0,0,0]}}");
    invalid_rotation("{\"homePose\":{\"translationMm\":[0,0,0],\"rotationDeg\":[0,0,0],\"scale\":1}}");
    invalid_rotation("{\"target\":false}");
    invalid_rotation("{\"drive\":3}");
    invalid_rotation("{\"pivotMm\":[1,2]}");
    invalid_rotation("{\"stationary\":[null]}");
    invalid_rotation("{\"maxStepDeg\":0}");
    invalid_rotation("{\"maxStepDeg\":180}");
    invalid_rotation("{\"movesWith\":[]}");
    invalid_rotation("{\"maxSteepDeg\":5}");
    invalid_rotation("{\"continuous\":true}");
    invalid_rotation("{\"continuous\":\"yes\"}");
    return 0;
}

fn mechanical_rule() {return tc_json("{\"type\":\"mechanical\",\"id\":\"mrc\"}");}

fn test_mechanical_rules_share_the_home_mesh_across_motion() {
    let spec=arm_rules(mechanical_rule());
    let rules=j_get(spec,"rules");
    j_add(rules,0,tc_copy(tc_row(tc_load(tc_spec),"rules",1)));
    j_add(rules,0,tc_json("{\"type\":\"mechanical\",\"id\":\"after\"}"));
    let report=check_candidate(tc_arm,spec,0);
    ft_ok(j_value(j_get(tc_row(report,"results",1),"returnedHome")),"elbow returns before rechecking");
    let before=tc_row(report,"results",0);let after=tc_row(report,"results",2);
    ft_eq(j_integer(before,"checkedPairs"),3,"all arm bodies evaluated");
    cg_j_text(after,"id","mrc");
    tc_expect(after,before,"mechanical observations are independent of intervening motion");
    return 0;
}

fn test_requirements_binary_and_json() {
    let product=tc_load(tc_spec);
    let passed=check_candidate(tc_arm,product,0);
    let motion=tc_row(passed,"results",1);
    ft_ok(j_value(j_get(motion,"returnedHome")),"elbow returns home");
    ft_eq(j_integer(motion,"samplesPassed"),44,"outbound and return samples");
    let report=check_candidate(tc_arm,arm_rules(mechanical_rule()),0);
    ft_eq(j_integer(tc_row(report,"results",0),"checkedPairs"),3,"every occurrence pair");

    let packed=tc_path("arm.pcad");
    tc_run(ft_vec_push(ft_vec_push(tc_cmd("--pack"),tc_arm),packed),0);
    ft_str_eq(j_encode(check_candidate(packed,product,0)),j_encode(passed),"binary parity");
    let direct=tc_output(ft_vec_push(tc_project(packed,"check-requirements"),tc_spec),0);
    ft_str_eq(j_encode(direct),j_encode(passed),"spec path and stdin agree");
    cg_j_text(product,"assembly","Later");
    let missing=check_candidate(packed,product,1);
    ft_eq(j_integer(missing,"failedCount"),2,"missing assembly fails every rule");
    let row=pc_first(j_get(missing,"results"));
    while row {
        ft_str_eq(j_string(row,"code"),"unavailable","unavailable assembly");
        row=load64(row+24);
    }
    let absent=tc_output(ft_vec_push(tc_project(tc_path("missing.pcad"),"check-requirements"),tc_spec),2);
    ft_ok(!j_value(j_get(absent,"ok")),"missing file is an input error");
    return 0;
}

fn evaluate_rule(doc,rule,code) {
    let path=tc_write(tc_path("candidate.json"),j_encode(doc));
    let report=check_candidate(path,arm_rules(rule),code!=0);
    let result=tc_row(report,"results",0);
    if code {ft_str_eq(j_string(result,"code"),code,j_encode(rule));}
    else {ft_ok(!j_get(result,"code"),"no failure code on success");}
    return result;
}

fn rotate_arm(doc,fields,code) {return evaluate_rule(doc,tc_update(arm_rule(),fields),code);}

fn test_requirements_resolve_names_and_coverage() {
    let doc=grounded_arm();let data=tc_data(doc);
    let free=tc_row(check_candidate(tc_arm,tc_load(tc_spec),0),"results",1);
    ft_str_eq(j_encode(rotate_arm(doc,"{}",0)),j_encode(free),"free and grounded motion agree");
    let alias=tc_json("{\"type\":\"present\",\"id\":\"both\",\"instances\":[\"Forearm\",\"arm-2\"]}");
    ft_str_has(j_string(evaluate_rule(doc,alias,"missing_instance"),"message"),"Repeated","duplicate id/name");
    let duplicate=rotate_arm(doc,"{\"movesWith\":[\"arm-2\"]}","member_missing");
    ft_str_has(j_string(duplicate,"message"),"Repeated","moving group cannot repeat target");
    let other=tc_copy(tc_row(doc,"items",2));
    cg_j_text(other,"id","second-assembly");cg_j_text(j_get(other,"data"),"id","second-assembly");
    j_add(j_get(doc,"items"),0,other);
    ft_str_has(j_string(rotate_arm(doc,"{}","unavailable"),"message"),"Ambiguous","duplicate assembly");
    tc_remove(j_get(doc,"items"),other);
    cg_j_set(doc,"mechanical",tc_json("{\"rules\":{\"checkSupport\":false}}"));
    evaluate_rule(doc,mechanical_rule(),"disabled_check");
    tc_drop(doc,"mechanical");
    evaluate_rule(doc,cg_j_int(mechanical_rule(),"minConnections",1),"missing_connections");
    cg_j_set(tc_row(data,"instances",2),"collision",j_new(5,0));
    evaluate_rule(doc,mechanical_rule(),"incomplete_coverage");
    tc_drop(tc_row(data,"instances",2),"collision");
    cg_j_text(tc_row(data,"instances",0),"name","Forearm");
    ft_str_has(j_string(rotate_arm(doc,"{}","target_missing"),"message"),"Ambiguous","ambiguous target");
    return 0;
}

fn test_requirements_pose_axis_and_followers() {
    let doc=grounded_arm();
    rotate_arm(doc,"{\"target\":\"arm-2\",\"pivotMm\":[0,15,15]}",0);
    rotate_arm(doc,"{\"homePose\":{\"translationMm\":[-7.5,27.990381,15],\"rotationDeg\":[0,0,30]}}",0);
    let result=rotate_arm(doc,"{\"homePose\":{\"translationMm\":[-7.5,27.990381,15],\"rotationDeg\":[0,0,35]}}","wrong_home_pose");
    ft_lt(cg_abs(cg_number(tc_row(j_get(result,"actualPose"),"rotationDeg",2))-30000000),1000,"actual angle");
    ft_lt(cg_abs(cg_number(tc_row(j_get(result,"expectedPose"),"rotationDeg",2))-35000000),1000,"expected angle");
    let bad=rotate_arm(doc,"{\"axis\":\"X\"}","wrong_motion");
    ft_str_ne(j_encode(j_get(bad,"actualPose")),j_encode(j_get(bad,"expectedPose")),"report divergent poses");
    rotate_arm(doc,"{\"pivotMm\":[5,15,15]}","wrong_motion");
    rotate_arm(doc,"{\"stationary\":[\"arm-2\"]}","unexpected_motion");
    rotate_arm(doc,"{\"movesWith\":[\"Upper arm\"]}","wrong_motion");
    rotate_arm(doc,"{\"target\":\"Absent\"}","target_missing");
    rotate_arm(doc,"{\"homeDeg\":0}","wrong_home");
    return 0;
}

fn test_requirements_travel_and_continuous_rotation() {
    let doc=grounded_arm();let data=tc_data(doc);
    let mate=tc_row(data,"mates",1);
    cg_j_set(mate,"locked",j_new(5,1));rotate_arm(doc,"{}","missing_motion");tc_drop(mate,"locked");
    cg_j_set(mate,"suppressed",j_new(5,1));rotate_arm(doc,"{}","missing_motion");tc_drop(mate,"suppressed");
    cg_j_text(mate,"type","fasten");rotate_arm(doc,"{}","missing_motion");
    cg_j_text(mate,"type","revolute");
    cg_j_set(mate,"limits",tc_json("[-89,90]"));rotate_arm(doc,"{}","travel_limit");
    cg_j_set(mate,"limits",tc_json("[-90,90]"));rotate_arm(doc,"{}",0);tc_drop(mate,"limits");
    let servo=tc_row(data,"actuators",0);
    cg_j_int(j_get(servo,"commandRange"),"minDeg",-89);
    rotate_arm(doc,"{}","command_limit");
    let roll=tc_update(arm_rule(),"{\"continuous\":true,\"homeDeg\":0,\"rangeDeg\":[0,360],\"maxStepDeg\":90}");
    tc_update(servo,"{\"homeDeg\":0,\"commandRange\":{\"minDeg\":-360,\"maxDeg\":360}}");
    cg_j_set(mate,"limits",tc_json("[0,360]"));evaluate_rule(doc,roll,"hard_stop");tc_drop(mate,"limits");
    ft_ge(j_integer(evaluate_rule(doc,roll,0),"samplesPassed"),8,"distinct intermediate poses for full turn");
    evaluate_rule(doc,tc_update(tc_copy(roll),"{\"drive\":\"Forearm\",\"target\":\"Upper arm\"}"),"wrong_motion");
    tc_remove(j_get(data,"mates"),mate);cg_j_set(data,"actuators",j_array());
    evaluate_rule(doc,roll,"missing_motion");
    return 0;
}

fn test_requirements_obstacle_ignores_display_flags() {
    let doc=grounded_arm();
    let stop=tc_json("{\"id\":\"stop\",\"partId\":\"part-arm\",\"name\":\"Stop\",\"collision\":false,\"transform\":{\"translation\":{\"x\":0,\"y\":57,\"z\":15}}}");
    j_add(j_get(tc_data(doc),"instances"),0,stop);
    let hit=rotate_arm(doc,"{}","collision");
    ft_ok(m_eq(j_string(hit,"instanceA"),"Stop") || m_eq(j_string(hit,"instanceB"),"Stop"),"identify obstacle");
    let angle=cg_number(j_get(hit,"failedAtDeg"));
    ft_ok(angle> -90000000 && angle<30000000,"collision occurs between endpoints");
    let pos=j_get(j_get(stop,"transform"),"translation");
    cg_j_int(pos,"y",100);rotate_arm(doc,"{}",0);
    tc_update(pos,"{\"x\":-12,\"y\":42}");rotate_arm(doc,"{}","home_collision");
    return 0;
}

fn bom_rule() {return tc_json("{\"type\":\"bomUsage\",\"id\":\"purchases\"}");}

fn bom_usage(doc,passed) {
    let path=tc_write(tc_path("bom.json"),j_encode(doc));
    let report=check_candidate(path,arm_rules(bom_rule()),!passed);
    return j_get(tc_row(report,"results",0),"usage");
}

fn purchased_arm() {
    let doc=tc_load(tc_arm);
    cg_j_set(doc,"bom",tc_json("{\"items\":[{\"id\":\"pins\",\"name\":\"Hinge pins\",\"quantity\":2,\"references\":\"Base, Upper arm\"},{\"id\":\"links\",\"name\":\"Arm bars\",\"quantity\":2,\"part_id\":\"part-arm\"}]}"));
    return doc;
}

fn install_pins(doc) {
    let allocation=tc_json("{\"itemId\":\"pins\",\"quantity\":2,\"method\":\"hardware\",\"role\":\"hinge pin\",\"targets\":[\"arm-2\"]}");
    let uses=j_array();j_add(uses,0,allocation);
    cg_j_set(tc_row(tc_data(doc),"instances",1),"bomUses",uses);
    return allocation;
}

fn test_bom_quantity_and_manual_allocations() {
    let part=j_get(tc_output(tc_project("tests/fixtures/extruded-rectangle.pcad","query --bom-usage"),0),"bomUsage");
    tc_expect(j_get(part,"assembliesChecked"),j_number(0),"part-only project");
    ft_eq(cg_j_count(j_get(part,"unusedInProject")),1,"unplaced part");
    ft_str_eq(j_encode(j_get(part,"unused")),j_encode(j_get(part,"unusedInProject")),"identical scope without assembly");
    let doc=purchased_arm();
    let usage=bom_usage(doc,0);
    ft_str_eq(j_encode(j_get(usage,"unused")),"[{\"itemId\":\"pins\",\"name\":\"Hinge pins\",\"required\":2,\"allocated\":0}]","references do not install purchases");
    let path=tc_path("bom.json");
    let direct=tc_output(tc_project(path,"query --bom-usage --assembly assembly-1"),0);
    ft_str_eq(j_encode(j_get(direct,"bomUsage")),j_encode(usage),"rule and direct query agree");
    let missing=tc_output(tc_project(path,"query --bom-usage --assembly Absent"),1);
    ft_ok(!j_value(j_get(missing,"ok")),"unknown assembly");
    let allocation=install_pins(doc);
    cg_j_int(allocation,"quantity",1);
    ft_eq(j_integer(tc_row(bom_usage(doc,0),"mismatches",0),"allocated"),1,"partial installation");
    cg_j_int(allocation,"quantity",2);
    ft_eq(j_integer(bom_usage(doc,1),"allocated"),6,"base, two arms, actuator, two pins");
    cg_j_set(allocation,"targets",tc_json("[\"missing\"]"));
    ft_str_eq(j_string(tc_row(bom_usage(doc,0),"issues",0),"instanceId"),"arm-1","bad target");
    cg_j_set(allocation,"targets",tc_json("[\"arm-2\"]"));
    cg_j_text(allocation,"itemId","unknown");
    ft_str_eq(j_string(tc_row(bom_usage(doc,0),"issues",0),"itemId"),"unknown","unknown purchase");
    cg_j_text(allocation,"itemId","pins");cg_j_text(allocation,"method","unknown");
    ft_gt(cg_j_count(j_get(bom_usage(doc,0),"issues")),0,"unknown allocation method");
    cg_j_text(allocation,"method","hardware");
    cg_j_int(tc_row(j_get(doc,"bom"),"items",1),"quantity",1);
    ft_eq(j_integer(tc_row(bom_usage(doc,0),"mismatches",0),"allocated"),2,"too many arms");
    return 0;
}

fn test_bom_across_alternative_assemblies() {
    let doc=purchased_arm();install_pins(doc);
    let other=tc_copy(tc_row(doc,"items",2));
    cg_j_text(other,"id","assembly-2");cg_j_text(j_get(other,"data"),"id","assembly-2");
    cg_j_text(other,"name","With pins");j_add(j_get(doc,"items"),0,other);
    tc_drop(tc_row(tc_data(doc),"instances",1),"bomUses");
    j_add(j_get(j_get(doc,"bom"),"items"),0,tc_json("{\"id\":\"washer\",\"name\":\"Unused washer\",\"quantity\":1}"));
    let path=tc_write(tc_path("alternates.json"),j_encode(doc));
    let usage=j_get(tc_output(tc_project(path,"query --bom-usage"),0),"bomUsage");
    ft_eq(j_integer(usage,"assembliesChecked"),2,"both candidates checked");
    ft_str_eq(j_string(usage,"assemblyId"),"assembly-1","default scope");
    ft_eq(cg_j_count(j_get(usage,"unused")),2,"two unused items in first assembly");
    ft_str_eq(j_string(tc_row(usage,"unused",0),"itemId"),"pins","pins missing here");
    ft_str_eq(j_string(tc_row(usage,"unused",1),"itemId"),"washer","washer missing here");
    let unused=j_get(usage,"unusedInProject");
    ft_eq(cg_j_count(unused),1,"only the washer is missing everywhere");
    ft_str_eq(j_string(tc_at(unused,0),"itemId"),"washer","project scope");
    cg_j_set(doc,"selectedPath",tc_json("[3]"));tc_write(path,j_encode(doc));
    let active=j_get(tc_output(tc_project(path,"query --bom-usage"),0),"bomUsage");
    ft_str_eq(j_string(active,"assemblyId"),"assembly-2","active assembly determines scope");
    ft_str_eq(j_encode(j_get(active,"unused")),j_encode(unused),"pin allocation found here");
    ft_str_eq(j_encode(j_get(active,"unusedInProject")),j_encode(unused),"stable project scope");
    return 0;
}

fn test_bom_grouped_electronics_placements() {
    let doc=purchased_arm();install_pins(doc);
    let circuit=tc_json("{\"components\":[{\"id\":\"r1\",\"reference\":\"R1\",\"part_number\":\"10K\",\"footprint\":\"0603\"},{\"id\":\"r2\",\"reference\":\"R2\",\"part_number\":\"10K\",\"footprint\":\"0603\"}],\"boards\":[{\"id\":\"pcb\",\"name\":\"Board\",\"placements\":[{\"component_id\":\"r1\"}]}]}");
    cg_j_set(doc,"electrical",circuit);
    let placements=j_get(tc_row(circuit,"boards",0),"placements");
    let partial=tc_row(bom_usage(doc,0),"mismatches",0);
    ft_str_eq(j_encode(partial),"{\"itemId\":\"comp/r1\",\"name\":\"10K\",\"required\":2,\"allocated\":1}","both grouped resistors require placement");
    j_add(placements,0,tc_json("{\"component_id\":\"r2\"}"));
    let report=bom_usage(doc,1);
    ft_eq(j_integer(report,"quantity"),9,"full BOM");
    ft_eq(j_integer(report,"allocated"),9,"all installed");
    let duplicate=j_add(placements,0,tc_json("{\"component_id\":\"r2\"}"));
    ft_gt(cg_j_count(j_get(bom_usage(doc,0),"issues")),0,"duplicate placement");
    tc_remove(placements,duplicate);bom_usage(doc,1);
    evaluate_rule(doc,cg_j_int(bom_rule(),"minLines",50),"incomplete_bom");
    evaluate_rule(doc,cg_j_int(bom_rule(),"minQuantity",50),"incomplete_bom");
    return 0;
}

fn slider_sweep(doc) {
    let text=j_encode(doc);
    let path=tc_write(tc_path("slider.json"),text);
    let result=tc_output(tc_project(path,"query --mrc --sweep --samples 5 --animation Idle"),0);
    tc_unchanged(path,text,m_len(text));
    return j_get(result,"mrc");
}

fn test_sweep_preserves_contacts_and_reports_failed_poses() {
    let doc=tc_load(tc_arm);let data=tc_data(doc);
    tc_update(tc_row(data,"mates",1),"{\"type\":\"prismatic\",\"name\":\"Slide\",\"limits\":[0,20]}");
    cg_j_set(data,"actuators",j_array());
    cg_j_set(tc_row(data,"instances",2),"transform",tc_json("{\"translation\":{\"x\":0,\"y\":30,\"z\":15}}"));
    cg_j_set(data,"animations",tc_json("[{\"id\":\"clip1\",\"name\":\"Idle\",\"durationMs\":1000,\"tracks\":[]}]"));
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"stop-25\",\"partId\":\"part-arm\",\"name\":\"Stop-25\",\"transform\":{\"translation\":{\"x\":0,\"y\":30,\"z\":25}}}"));
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"stop-35\",\"partId\":\"part-arm\",\"name\":\"Stop-35\",\"transform\":{\"translation\":{\"x\":0,\"y\":30,\"z\":35}}}"));
    let report=slider_sweep(doc);
    ft_eq(j_integer(report,"sweepSamples"),10,"joint and clip samples");
    ft_eq(j_integer(report,"collisionCount"),2,"both reports survive arena recycling");
    ft_eq(cg_j_count(j_get(report,"issues")),2,"one issue per contact");
    let i=0;
    while i<2 {
        let row=tc_row(report,"collisions",i);
        ft_str_eq(j_string(row,"instanceA"),"Forearm","moving part");
        ft_str_eq(j_string(row,"instanceB"),m_cat("Stop-",m_int(25+10*i)),"fixed stop");
        let pose=j_string(row,"pose");let k=0;
        while load8(pose+k) && load8(pose+k)!=64 {k=k+1;}
        ft_require(load8(pose+k)==64,"joint pose includes sampled position");
        ft_eq(cg_number(tc_json(pose+k+1)),10000000*(i+1),"position of contact");
        ft_str_eq(j_string(tc_row(report,"issues",i),"code"),"mesh_collision","collision issue");
        i=i+1;
    }
    ground_link(data,"base-1","{\"x\":0,\"y\":0,\"z\":0}");
    ground_link(data,"arm-2","{\"x\":0,\"y\":30,\"z\":15}");
    let blocked=slider_sweep(doc);
    ft_eq(j_integer(blocked,"sweepSamples"),6,"unsolvable poses do not count as checked");
    ft_str_eq(j_string(blocked,"status"),"failed","overconstrained slider fails");
    let failed=0;let issue=pc_first(j_get(blocked,"issues"));
    while issue {
        if m_eq(j_string(issue,"code"),"sweep_failed") {failed=failed+1;}
        issue=load64(issue+24);
    }
    ft_eq(failed,4,"four rejected slider positions");
    return 0;
}

fn test_requirements_power_window_schema() {
    let spec=tc_load("examples/opencar.requirements.json");
    let rules=tc_select(j_get(spec,"rules"),"type","electricSlide");
    ft_eq(cg_j_count(rules),4,"four power window rules");
    let panes=tc_json("[\"FrontDoorGlass_Left\",\"FrontDoorGlass_Right\",\"RearDoorGlass_Left\",\"RearDoorGlass_Right\"]");
    let pane=pc_first(panes);
    while pane {
        let rule=tc_one(rules,"target",j_value(pane));
        let other=pc_first(panes);
        while other {
            if other!=pane {ft_str_has(j_encode(j_get(rule,"stationary")),j_value(other),"other windows stay closed");}
            other=load64(other+24);
        }
        let travel=tc_at(j_get(rule,"rangeMm"),0);
        ft_le(j_value(travel),-460,"full window travel");
        pane=load64(pane+24);
    }
    let missing=pc_first(tc_json("[\"control\",\"motor\",\"motorPartNumber\",\"powerPath\",\"rangeMm\",\"axis\"]"));
    while missing {
        let rule=slider_rule();tc_drop(rule,j_value(missing));
        invalid_rule(j_encode(rule));missing=load64(missing+24);
    }
    let bad=tc_json("[{\"rangeMm\":[0,0]},{\"rangeMm\":[0,-40]},{\"rangeMm\":[-40,-1]},{\"rangeMm\":[\"-40\",0]},{\"rangeMm\":[0]},{\"powerPath\":[\"loom\"]},{\"powerPath\":[\"loom\",\"loom\"]},{\"maxStepMm\":0},{\"maxStepMm\":1.5},{\"rangeDeg\":[-40,0]},{\"maxStepDeg\":1}]");
    let row=pc_first(bad);
    while row {invalid_rule(j_encode(tc_update(slider_rule(),j_encode(row))));row=load64(row+24);}
    return 0;
}

fn test_requirements_powered_slide_and_return() {
    let doc=slider_doc();
    let result=evaluate_rule(doc,slider_rule(),0);
    tc_fields(result,"{\"returnedHome\":true,\"samplesPassed\":12,\"control\":\"button\",\"motor\":\"motor\",\"powerPath\":[\"loom\",\"battery\"]}");
    evaluate_rule(doc,tc_update(slider_rule(),"{\"axis\":\"X\"}"),"wrong_motion");
    evaluate_rule(doc,tc_update(slider_rule(),"{\"homePose\":{\"translationMm\":[0,30,68],\"rotationDeg\":[0,0,0]}}"),"wrong_home_pose");
    let joint=tc_get(tc_data(doc),"mates/1");
    tc_set(joint,"electricDrive/positionMm",j_number(-5));evaluate_rule(doc,slider_rule(),"wrong_home");
    tc_set(joint,"electricDrive/positionMm",j_number(0));
    tc_set(joint,"limits",tc_json("[-39,0]"));evaluate_rule(doc,slider_rule(),"travel_limit");
    tc_set(joint,"limits",tc_json("[-40,0]"));
    tc_set(joint,"electricDrive/commandRangeMm",tc_json("[-30,0]"));evaluate_rule(doc,slider_rule(),"command_limit");
    tc_drop(joint,"electricDrive");evaluate_rule(doc,slider_rule(),"missing_drive");
    cg_j_text(joint,"type","fasten");evaluate_rule(doc,slider_rule(),"missing_motion");
    return 0;
}

fn test_requirements_power_window_wiring() {
    let doc=slider_doc();
    evaluate_rule(doc,tc_update(slider_rule(),"{\"motorPartNumber\":\"manual\"}"),"disconnected_drive");
    evaluate_rule(doc,tc_update(slider_rule(),"{\"control\":\"missing\"}"),"hardware_missing");
    evaluate_rule(doc,tc_update(slider_rule(),"{\"powerPath\":[\"battery\",\"loom\"]}"),"wrong_drive");
    let cuts=pc_first(tc_json("[\"instances/3/bomUses/0/targets/0\",\"instances/4/bomUses/0/targets/0\",\"instances/5/bomUses/0/targets/0\",\"instances/5/bomUses/0/targets/1\",\"instances/5/bomUses/0/targets/2\"]"));
    while cuts {
        let copy=tc_copy(doc);tc_set(tc_data(copy),j_value(cuts),j_text("base-1"));
        evaluate_rule(copy,slider_rule(),"disconnected_drive");cuts=load64(cuts+24);
    }
    tc_set(tc_data(doc),"mates/1/electricDrive/controlId",j_text("loom"));
    evaluate_rule(doc,slider_rule(),"wrong_drive");
    return 0;
}

fn test_requirements_power_window_intermediate_collision() {
    let doc=slider_doc();let data=tc_data(doc);
    let obstacle=tc_json("{\"id\":\"stop\",\"partId\":\"part-arm\",\"name\":\"Obstruction\",\"collision\":false}");
    j_add(j_get(data,"instances"),0,obstacle);ground_link(data,"stop","{\"x\":0,\"y\":30,\"z\":49}");
    let hit=evaluate_rule(doc,slider_rule(),"collision");
    tc_expect(j_get(hit,"failedAtMm"),j_number(-20),"first blocked intermediate position");
    ft_ok(m_eq(j_string(hit,"instanceA"),"Obstruction") || m_eq(j_string(hit,"instanceB"),"Obstruction"),"blocked window identifies obstruction");
    return 0;
}
