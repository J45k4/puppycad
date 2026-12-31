// Public native CLI. Completed findings are data. Only invalid inputs
// should fail the command itself.
import "support/cli.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn motor_study(kind,profile,expected) {
    let args=tc_project(tc_arm,"analyze");
    ft_vec_push(args,kind);
    if profile {ft_vec_push(args,j_encode(profile));}
    return tc_output(args,expected);
}
fn test_motor_review_and_variants() {
    let r=tc_output(tc_project(tc_arm,"analyze motor examples/motors/bench.json"),0);
    tc_fields(r,"{\"ok\":true,\"passed\":true,\"kind\":\"motor\",\"status\":\"passed\"}");
    let names=tc_json("[\"winding\",\"electromagnetics\",\"thermal_network\",\"gear_analysis\",\"tolerance_stack\",\"bearing_load\",\"power_integrity\",\"fatigue\",\"drive_cycle\"]");
    let p=pc_first(names);
    while p {
        let study=j_get(r,j_value(p));
        tc_fields(study,"{\"ok\":true,\"passed\":true,\"status\":\"passed\"}");
        ft_str_eq(j_string(study,"kind"),j_value(p),"study dispatch");
        p=load64(p+24);
    }
    tc_fields(j_get(r,"winding"),"{\"turnsPerPhase\":32}");
    tc_fields(j_get(r,"drive_cycle"),"{\"completed\":true,\"tracked\":true,\"durationS\":17.5}");
    ft_eq(cg_j_count(j_get(r,"derivedCycleInputs")),5,"winding, field and thermal data linked");
    ft_gt(tc_num(tc_get(r,"power_integrity/lossJ")),0,"DC path carries actual drive load");
    tc_fields(tc_get(r,"variants/0/winding"),"{\"turnsPerPhase\":40}");
    ft_gt(tc_num(tc_get(r,"variants/0/electromagnetics/torqueNmPerArms")),tc_num(tc_get(r,"electromagnetics/torqueNmPerArms")),"turns change coenergy torque");
    tc_fields(tc_get(r,"variants/1/drive_cycle"),"{\"status\":\"failed\",\"tracked\":false}");
    tc_fields(tc_get(r,"variants/1/fatigue"),"{\"status\":\"unverified\"}");
    tc_fields(tc_get(r,"variants/3/drive_cycle"),"{\"motorPeakRpm\":900}");
    tc_fields(tc_get(r,"variants/4/thermal_network/temperatures/2"),"{\"capacityJPerK\":104}");
    tc_fields(tc_get(r,"variants/1/power_integrity"),"{\"status\":\"unverified\"}");
    tc_fields(tc_get(r,"variants/1/thermal_network"),"{\"status\":\"unverified\"}");
    return 0;
}
fn test_motor_individual_and_invalid_studies() {
    let profile=tc_load("examples/motors/bench.json");
    let w=j_get(profile,"winding");let analysis=motor_study("winding",w,0);
    tc_fields(analysis,"{\"passed\":true,\"kind\":\"winding\"}");
    cg_j_int(w,"poles",7);
    tc_fields(motor_study("winding",w,1),"{\"ok\":false,\"status\":\"invalid\"}");
    tc_fields(motor_study("motor",0,0),"{\"ok\":true,\"passed\":false,\"status\":\"unverified\"}");
    let heat=j_get(profile,"thermal_network");j_add(heat,"steadyW",tc_json("[25,3,0]"));
    tc_fields(motor_study("thermal_network",heat,0),"{\"mode\":\"steady\",\"status\":\"passed\"}");
    let short=tc_json("{\"terms\":[{\"nominalMm\":0.2,\"minusMm\":0.01,\"plusMm\":0.02,\"sign\":1}],\"minMm\":0.5}");
    tc_fields(motor_study("tolerance_stack",short,0),"{\"passed\":false,\"status\":\"failed\",\"worstMinMm\":0.19}");
    let gear=j_get(profile,"gear_analysis");tc_drop(gear,"drivePeak");
    cg_j_int(gear,"pinionRpm",1000);cg_j_int(gear,"pinionTorqueNm",2);
    tc_fields(motor_study("gear_analysis",gear,0),"{\"status\":\"passed\"}");
    tc_fields(motor_study("bearing_load",j_get(profile,"bearing_load"),0),"{\"status\":\"passed\"}");
    let fatigue=j_get(profile,"fatigue");tc_drop(fatigue,"stressMPaPerOutputNm");
    j_add(fatigue,"stressMPa",tc_json("[-100,100,-100]"));
    tc_fields(motor_study("fatigue",fatigue,0),"{\"status\":\"passed\"}");
    tc_fields(motor_study("power_integrity",0,0),"{\"status\":\"unverified\"}");
    tc_fields(motor_study("electromagnetics",0,0),"{\"status\":\"unverified\"}");
    return 0;
}
fn test_r34_motion_without_assumed_ratings() {
    let p=tc_load("examples/motors/shepherd-knee.json");
    let r=motor_study("drive_cycle",j_get(p,"drive_cycle"),0);
    tc_fields(r,"{\"status\":\"failed\",\"continuousNm\":14,\"intervals\":330,\"blockDurationS\":11}");
    let rms=tc_num(j_get(r,"outputRmsNm"));ft_ok(rms>19084000 && rms<19085000,"R34 left knee load from 330 intervals");
    ft_eq(cg_j_count(j_get(r,"demand")),330,"demand remains available");
    ft_ok(!j_get(r,"tracked") && !j_get(r,"temperatures"),"missing ratings do not invent thermal or motion success");
    return 0;
}
fn test_h5_when_available() {
    let path=ft_getenv("PUPPYCAD_QDD85_IR");if !path || !m_len(path) {return 0;}
    let r=tc_output(tc_project(path,"analyze motor examples/motors/shepherd-knee.json"),0);
    tc_fields(r,"{\"status\":\"failed\",\"ok\":true,\"passed\":false}");
    tc_fields(tc_get(r,"geometry/probes/0"),"{\"hits\":24,\"samples\":24,\"minMm\":0.2,\"maxMm\":0.2}");
    tc_fields(j_get(r,"geometry"),"{\"activeLengthMm\":10.13,\"stackLengthMm\":10.28}");
    tc_fields(j_get(r,"tolerance_stack"),"{\"status\":\"failed\",\"lowerMarginMm\":-0.3}");
    tc_fields(j_get(r,"winding"),"{\"status\":\"unverified\",\"coilsPerPhase\":8}");
    tc_fields(j_get(r,"electromagnetics"),"{\"status\":\"unverified\"}");
    tc_fields(j_get(r,"geometry"),"{\"slots\":24}");
    let area=tc_num(tc_get(r,"geometry/windingEnvelopePerSlotMm2"));
    ft_ok(area>49075000 && area<49078000,"measured pack area");
    tc_fields(j_get(r,"gear_analysis"),"{\"ratio\":8,\"relativeSpinPerInput\":-0.75,\"status\":\"unverified\"}");
    ft_ok(tc_num(tc_get(r,"gear_analysis/ringStage/minContactRatio"))>1571000,"ring geometry measured independent of life");
    ft_eq(cg_j_count(tc_get(r,"assembly/checks")),19,"shaft bearing and 18 installation paths");
    tc_fields(tc_get(r,"assembly/checks/0"),"{\"id\":\"output.fit\",\"status\":\"passed\",\"innerClearanceMm\":[0.005,0.02]}");
    let bare=tc_output(tc_project(path,"analyze motor"),0);
    tc_fields(j_get(bare,"geometry"),"{\"activeLengthMm\":10.13}");
    tc_fields(bare,"{\"status\":\"unverified\"}");
    return 0;
}

fn test_motor_solver_limits_and_metadata() {
    let study=tc_load("examples/motors/field-refinement.json");
    let r=motor_study("electromagnetics",study,0);
    tc_fields(r,"{\"status\":\"unverified\",\"nodes\":2208}");
    ft_eq(cg_j_count(j_get(r,"nonlinearPoints")),4,"BH points");
    tc_fields(j_get(r,"refinement"),"{\"status\":\"unverified\",\"coarseNodes\":864}");
    ft_gt(tc_num(tc_get(r,"refinement/coggingChangeNm")),100,"cogging changes more than accepted error");
    cg_j_int(study,"sectorsPerSlot",56);
    tc_fields(motor_study("electromagnetics",study,1),"{\"status\":\"invalid\"}");
    let doc=tc_load(tc_arm);let p=tc_json("{\"name\":\"Embedded motor\",\"drive_cycle\":{\"steps\":[{\"durationS\":1,\"outputNm\":20,\"outputRpm\":0}],\"ratio\":8,\"continuousNm\":14}}");
    j_add(j_get(tc_row(doc,"items",0),"data"),"motorAnalysis",p);
    let path=tc_write(tc_path("saved.pcad"),j_encode(doc));
    let saved=tc_output(tc_project(path,"analyze motor"),0);
    tc_fields(saved,"{\"name\":\"Embedded motor\",\"status\":\"failed\"}");
    let partial=tc_output(tc_project(tc_arm,"analyze motor examples/motors/shepherd-knee.json"),0);
    tc_fields(j_get(partial,"geometry"),"{\"status\":\"unverified\"}");
    tc_fields(j_get(partial,"drive_cycle"),"{\"status\":\"failed\"}");
    return 0;
}
