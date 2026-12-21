// The same driver runs on an open test chassis and the local EV-1 assembly.
import "support/vehicle.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn test_pedals_steering_and_brake_priority() {
    let r=vt_run("{\"course\":\"slalom\",\"durationMs\":3500,\"sampleMs\":100,\"controls\":[{\"timeMs\":0,\"steering\":0.25,\"accelerator\":1},{\"timeMs\":1400,\"steering\":0},{\"timeMs\":1800,\"brake\":0.65}]}");
    tc_fields(j_get(r,"course"),"{\"driver\":\"recorded\",\"status\":\"running\",\"gatesCleared\":0}");
    let samples=j_get(r,"samples");
    vt_near(samples,"0/speedKmh",0,0);
    // 100 ms of acceleration is 30% pedal. A quarter turn request
    // takes time to reach 8 deg of crank, even with no gear compliance.
    vt_near(samples,"1/course/accelerator",300000,0);
    vt_near(samples,"1/driveNm",292500000,0);
    vt_near(samples,"1/course/steeringWheelDeg",54000000,1);
    vt_near(samples,"5/course/steeringWheelDeg",120000000,1);
    vt_near(samples,"5/driveNm",1500000000,1);
    vt_near(samples,"5/wheels/RL/driveNm",750000000,1);
    vt_near(samples,"5/wheels/FR/driveNm",0,0);
    vt_near(samples,"18/steerCommandDeg",0,1);
    ft_gt(vt_num(samples,"18/speedKmh"),18000000,"accelerates");
    // Brake overrides a still-depressed accelerator. Pressure ramps up.
    vt_near(samples,"19/course/accelerator",0,0);
    vt_near(samples,"19/driveNm",0,0);vt_near(samples,"19/brakeNm",1920000000,1);
    vt_near(samples,"24/brakeNm",2080000000,1);
    ft_gt(vt_num(samples,"24/wheels/FL/brakeCapacityNm"),vt_num(samples,"24/wheels/RL/brakeCapacityNm"),"front bias");
    ft_gt(vt_num(r,"state/yM"),1200000,"steering produces lateral motion");
    vt_near(r,"state/speedKmh",0,95000);
    ft_gt(vt_num(r,"state/energy/brakeLossJ"),20000000000,"friction brakes dissipate energy");
    vt_near(r,"state/energy/balanceErrorJ",0,500);
    let opposite=vt_run("{\"course\":\"slalom\",\"durationMs\":3500,\"controls\":[{\"timeMs\":0,\"steering\":-0.25,\"accelerator\":1},{\"timeMs\":1400,\"steering\":0},{\"timeMs\":1800,\"brake\":0.65}]}");
    vt_near(opposite,"state/yM",-vt_num(r,"state/yM"),5);
    vt_near(opposite,"state/xM",vt_num(r,"state/xM"),5);
    return 0;
}
fn test_course_failures_and_sampling_independence() {
    let r=vt_run("{\"course\":\"slalom\",\"sampleMs\":5000,\"controls\":[{\"timeMs\":0,\"accelerator\":1}]}");
    tc_fields(j_get(r,"course"),"{\"status\":\"cone\",\"gatesCleared\":0,\"hitCone\":2}");
    ft_le(vt_num(r,"course/minConeClearanceM"),0,"front corner contacted a cone base");
    ft_lt(vt_num(r,"state/xM"),23000000,"front contact occurs before the datum reaches the gate");
    ft_eq(cg_j_count(j_get(r,"samples")),2,"terminal state included between log times");
    tc_expect(tc_get(r,"samples/1"),j_get(r,"state"),"last sample matches the finish state");
    let fine=vt_run("{\"course\":\"slalom\",\"sampleMs\":100,\"controls\":[{\"timeMs\":0,\"accelerator\":1}]}");
    tc_expect(j_get(r,"course"),j_get(fine,"course"),"sampling cannot change the run");
    let miss=vt_run("{\"course\":\"slalom\",\"controls\":[{\"timeMs\":0,\"steering\":-0.24,\"accelerator\":1},{\"timeMs\":1030,\"steering\":0}]}");
    tc_fields(j_get(miss,"course"),"{\"status\":\"missed\",\"gatesCleared\":0,\"hitCone\":0}");
    let side=vt_run("{\"course\":\"slalom\",\"controls\":[{\"timeMs\":0,\"steering\":-0.7,\"accelerator\":1}]}");
    tc_fields(j_get(side,"course"),"{\"status\":\"offCourse\",\"gatesCleared\":0}");
    ft_lt(cg_abs(vt_num(side,"state/yM")),5000000,"yawed body goes off course before its centre");
    return 0;
}
fn drive_finished(r) {
    tc_fields(j_get(r,"course"),"{\"name\":\"slalom\",\"driver\":\"demo\",\"status\":\"finished\",\"hitCone\":0,\"gatesCleared\":5,\"gateCount\":5,\"stoppedMs\":500}");
    ft_gt(vt_num(r,"course/minConeClearanceM"),500000,"clears cone bases with the car envelope");
    ft_gt(vt_num(r,"course/distanceM"),152000000,"weaves further than straight-line distance");
    ft_gt(vt_num(r,"course/peakSpeedKmh"),35000000,"approach speed");
    ft_gt(vt_num(r,"course/peakAccelerationMps2"),2500000,"accelerates out of turn");
    ft_gt(vt_num(r,"course/peakDecelerationMps2"),2800000,"braking into stop box");
    vt_near(r,"state/xM",151000000,300000);vt_near(r,"state/yM",0,50000);
    vt_near(r,"course/groundSpeedKmh",0,55000);
    let gate=pc_first(tc_get(r,"course/gates"));let t=0;
    while gate {
        ft_gt(j_integer(gate,"clearedMs"),t,"ordered gate passage");
        t=j_integer(gate,"clearedMs");gate=load64(gate+24);
    }
    ft_lt(t,j_integer(r,"timeMs"),"braking distance after last gate");
    return 0;
}
fn test_automatic_driver_and_stop_box() {
    let r=vt_run("{\"course\":\"slalom\",\"sampleMs\":500}");
    drive_finished(r);
    let rows=j_get(r,"samples");
    ft_gt(vt_num(rows,"9/yM"),1800000,"first gate on the left");
    ft_lt(vt_num(rows,"15/yM"),-1800000,"second gate on the right");
    ft_gt(vt_num(rows,"10/brakeNm"),100000000,"brakes after the approach");
    ft_gt(vt_num(rows,"18/driveNm"),100000000,"accelerates again");
    let rest=vt_run("{\"course\":\"slalom\",\"durationMs\":750,\"controls\":[]}");
    vt_near(rest,"state/xM",0,0);vt_near(rest,"state/driveNm",0,0);
    tc_fields(j_get(rest,"course"),"{\"driver\":\"recorded\",\"status\":\"running\",\"stoppedMs\":0}");
    return 0;
}
fn test_opencar_drives_and_holds_all_four_brakes() {
    let path=tc_opencar("OpenCar-EV1.pcad.ir");if !path {return 0;}
    let r=vt_analysis(path,"{\"course\":\"slalom\",\"includePoses\":true}",0);
    drive_finished(r);
    tc_fields(r,"{\"degreesOfFreedom\":20,\"stepUs\":250,\"validatedAgainstVehicle\":false,\"steeringModel\":\"compliant\",\"brakeModel\":\"locking\"}");
    tc_fields(j_get(r,"eps"),"{\"status\":\"assisting\",\"input\":\"angle\",\"model\":\"column\"}");
    ft_gt(vt_num(r,"eps/energy/busJ"),30000000,"drive used the assist motor");
    ft_lt(vt_num(r,"eps/maxAbsDriverTorqueNm"),7000000,"handwheel acceleration is limited during reversals");
    vt_near(r,"eps/energy/electricalErrorJ",0,10);
    let wheel=load64(tc_get(r,"state/wheels")+16);
    while wheel {tc_fields(wheel,"{\"contact\":true,\"brakeHolding\":true}");wheel=load64(wheel+24);}
    ft_eq(cg_j_count(j_get(r,"instances")),j_integer(r,"instanceCount"),"terminal posed assembly");
    vt_near(r,"state/energy/balanceErrorJ",0,1000);
    // Check steering feedback on the real linkage at half the time step.
    // Twice the RK4 steps get twice the normal command budget. Keep
    // both complete runs and the same stop box and convergence checks.
    let cmd=ft_vec_push(tc_project(path,"analyze vehicle"),"{\"course\":\"slalom\",\"stepUs\":125}");
    let fine=tc_json(ft_proc_stdout(tc_run_with_timeout(cmd,0,120000)));
    drive_finished(fine);
    ft_eq(j_integer(r,"timeMs"),j_integer(fine,"timeMs"),"same control tick in the stop box");
    vt_near(fine,"course/minConeClearanceM",vt_num(r,"course/minConeClearanceM"),1000);
    vt_near(fine,"state/xM",vt_num(r,"state/xM"),1000);
    vt_near(fine,"state/yM",vt_num(r,"state/yM"),1000);
    vt_near(fine,"eps/energy/busJ",vt_num(r,"eps/energy/busJ"),2000);
    vt_near(fine,"eps/maxAbsDriverTorqueNm",vt_num(r,"eps/maxAbsDriverTorqueNm"),500);
    vt_near(fine,"eps/maxAbsCurrentA",vt_num(r,"eps/maxAbsCurrentA"),500);
    return 0;
}
fn test_course_input_validation() {
    let p=vt_fixture();
    vt_error(p,"{\"controls\":[]}","require a course");
    vt_error(p,"{\"course\":\"race\"}","Unknown vehicle course");
    vt_error(p,"{\"course\":\"slalom\",\"inputs\":[]}","starts from rest");
    vt_error(p,"{\"course\":\"slalom\",\"speedKmh\":30}","starts from rest");
    vt_error(p,"{\"course\":\"slalom\",\"sampleMs\":123}","multiples of 10");
    vt_error(p,"{\"course\":\"slalom\",\"controls\":false}","course controls");
    vt_error(p,"{\"course\":\"slalom\",\"controls\":[{\"timeMs\":21}]}","10 ms ticks");
    vt_error(p,"{\"course\":\"slalom\",\"controls\":[{\"timeMs\":0},{\"timeMs\":0}]}","increasing");
    vt_error(p,"{\"course\":\"slalom\",\"controls\":[{\"timeMs\":0,\"brake\":1.1}]}","range for brake");
    vt_error(p,"{\"course\":\"slalom\",\"controls\":[{\"timeMs\":0,\"accelerator\":-0.01}]}","range for accelerator");
    vt_error(p,"{\"course\":\"slalom\",\"controls\":[{\"timeMs\":0,\"steering\":-1.1}]}","range for steering");
    vt_error(p,"{\"course\":\"slalom\",\"controls\":[{\"timeMs\":0,\"acclerator\":1}]}","Unknown vehicle parameter");
    return 0;
}
