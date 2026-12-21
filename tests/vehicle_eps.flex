// Public, small vehicle fixture. No external CAD or motor library is needed.
import "support/vehicle.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn eps_fixture() {
    let doc=tc_load(vt_fixture());let p=tc_get(doc,"items/2/data/vehicleDynamics");
    tc_update(p,"{\"steering\":{\"model\":\"compliant\",\"inertiaKgM2\":0.16,\"stiffnessNmPerRad\":5400,\"dampingNmsPerRad\":138,\"torqueLimitNm\":520,\"stopNmPerRad\":130000,\"stopNmsPerRad\":450},\"brakeModel\":\"locking\",\"eps\":{}}");
    let e=j_get(p,"eps");
    tc_update(e,"{\"supplyV\":13.5,\"reduction\":10,\"motorNmPerA\":0.0544,\"resistanceOhm\":0.08,\"inductanceMh\":0.32,\"currentLimitA\":55,\"currentLoopMs\":0.8,\"efficiency\":0.9}");
    tc_update(e,"{\"handwheelInertiaKgM2\":0.026,\"outputInertiaKgM2\":0.00012,\"rotorInertiaKgM2\":0.00010344,\"sensorNmPerRad\":125,\"sensorDampingNmsPerRad\":2.4,\"returnDampingNmsPerRad\":0.45}");
    tc_update(e,"{\"deadbandNm\":0.25,\"parkingGain\":4.8,\"highSpeedGain\":0.55,\"halfGainKmh\":24,\"ambientC\":25,\"heatCapacityJPerK\":350,\"coolingWPerK\":2.4,\"derateC\":90,\"cutoffC\":130}");
    let tire="{\"transverseInertiaKgM2\":0.9,\"contactWidthMm\":160,\"trailFraction\":0.15}";
    tc_update(j_get(p,"front"),tire);tc_update(j_get(p,"rear"),tire);
    return tc_write(tc_path("eps.pcad"),j_encode(doc));
}
fn eps_turn(path,options) {
    let spec=tc_json("{\"durationMs\":1100,\"sampleMs\":20,\"inputs\":[{\"timeMs\":0,\"brakeNm\":2450},{\"timeMs\":800,\"steerDeg\":12}]}");
    return vt_analysis(path,j_encode(tc_update(spec,options)),0);
}
// Close each energy path independently of the reported residual. Numbers
// are rounded to micro-units for JSON, so allow a few units per term.
fn eps_balance(r) {
    let e=tc_get(r,"eps/energy");
    let heat=vt_num(e,"copperJ");
    let motor=vt_num(e,"assistJ");
    let loss=heat+vt_num(e,"reducerJ")+vt_num(e,"inverterJ")+vt_num(e,"clampJ");
    vt_near(e,"busJ",motor+loss+vt_num(e,"magneticJ"),12);
    vt_near(e,"windingChangeJ",heat-vt_num(e,"coolingJ"),5);
    vt_near(r,"state/energy/steeringJ",motor+vt_num(e,"driverJ"),8);
    vt_near(r,"state/energy/balanceErrorJ",0,250);
    vt_near(e,"electricalErrorJ",0,10);
    vt_near(e,"thermalErrorJ",0,10);
    tc_expect(e,tc_get(r,"state/eps/energy"),"accepted-step energy");
    return 0;
}
fn test_column_torque_sensor_motor_and_energy() {
    let path=eps_fixture();let before=tc_load(path);
    let r=eps_turn(path,"{}");let m=eps_turn(path,"{\"eps\":{\"mode\":\"manual\"}}");
    tc_fields(r,"{\"degreesOfFreedom\":16,\"stepUs\":250,\"validatedAgainstVehicle\":false}");
    tc_fields(j_get(r,"eps"),"{\"status\":\"assisting\",\"input\":\"angle\",\"model\":\"column\",\"derated\":false}");
    tc_fields(j_get(m,"eps"),"{\"status\":\"manual\",\"input\":\"angle\"}");
    vt_near(m,"eps/maxAbsAssistNm",0,0);vt_near(m,"eps/energy/busJ",0,0);
    vt_near(m,"state/steeringWheelDeg",180000000,1);vt_near(r,"state/steeringWheelDeg",180000000,1);
    ft_gt(vt_num(m,"eps/maxAbsDriverTorqueNm"),4*vt_num(r,"eps/maxAbsDriverTorqueNm"),"matched ramp has lower effort with the motor");
    ft_gt(vt_num(r,"state/crankDeg"),vt_num(m,"state/crankDeg"),"added torque reaches the linkage");
    ft_gt(vt_num(r,"eps/energy/assistJ"),30000000,"loaded steering consumes work");
    let s=tc_get(r,"samples/19");let e=j_get(s,"eps");let current=vt_num(e,"currentA");
    ft_gt(current,10000000,"windings carry current");
    vt_near(e,"twistDeg",vt_num(s,"steeringWheelDeg")-vt_num(e,"columnDeg"),2);
    vt_near(e,"sensorNm",vt_num(e,"twistDeg")*218166156/100000000,4);
    vt_near(e,"motorNm",current*544/10000,2);
    vt_near(e,"motorRpm",vt_num(e,"columnRateDegPerSec")*10/6,3);
    vt_near(e,"backEmfV",vt_num(e,"motorRpm")*5696755/1000000000,4);
    vt_near(e,"busW",vt_num(e,"busA")*27/2,9);
    ft_gt(vt_num(e,"driveV"),vt_num(e,"backEmfV"),"voltage drives positive current");
    ft_gt(vt_num(e,"windingC"),25000000,"copper loss heats the winding");
    eps_balance(r);eps_balance(m);
    let fine=eps_turn(path,"{\"stepUs\":125,\"sampleMs\":550}");
    vt_near(fine,"state/crankDeg",vt_num(r,"state/crankDeg"),50);
    vt_near(fine,"eps/maxAbsDriverTorqueNm",vt_num(r,"eps/maxAbsDriverTorqueNm"),500);
    vt_near(fine,"eps/energy/busJ",vt_num(r,"eps/energy/busJ"),500);
    let right=eps_turn(path,"{\"inputs\":[{\"timeMs\":0,\"brakeNm\":2450},{\"timeMs\":800,\"steerDeg\":-12}]}");
    vt_near(right,"state/crankDeg",-vt_num(r,"state/crankDeg"),4);
    vt_near(right,"state/eps/currentA",-vt_num(r,"state/eps/currentA"),4);
    vt_near(right,"eps/energy/busJ",vt_num(r,"eps/energy/busJ"),10);
    tc_expect(tc_load(path),before,"assist and manual runs leave the profile alone");
    return 0;
}

fn test_constant_hand_effort_and_speed_dependent_assist() {
    let path=eps_fixture();
    let spec=tc_json("{\"durationMs\":600,\"inputs\":[{\"timeMs\":0,\"brakeNm\":2450},{\"timeMs\":400,\"handTorqueNm\":1.5}]}");
    let r=vt_analysis(path,j_encode(spec),0);
    let m=vt_analysis(path,j_encode(tc_update(spec,"{\"eps\":{\"mode\":\"manual\"}}")),0);
    tc_fields(r,"{\"degreesOfFreedom\":17}");
    tc_fields(j_get(r,"eps"),"{\"status\":\"assisting\",\"input\":\"torque\"}");
    vt_near(r,"state/eps/driverTorqueNm",1500000,0);vt_near(m,"state/eps/driverTorqueNm",1500000,0);
    ft_gt(vt_num(r,"state/steeringWheelDeg"),4*vt_num(m,"state/steeringWheelDeg"),"free rim angle is an output");
    ft_gt(vt_num(r,"state/wheels/FL/steerDeg"),4*vt_num(m,"state/wheels/FL/steerDeg"),"driver torque reaches tire");
    eps_balance(r);eps_balance(m);
    let start=vt_analysis(path,"{\"durationMs\":0,\"inputs\":[{\"timeMs\":0,\"steerDeg\":4}]}",0);
    vt_near(start,"state/eps/twistDeg",0,0);vt_near(start,"state/eps/columnDeg",60000000,1);
    vt_near(start,"state/eps/boostGain",4800000,1);
    let knee=vt_analysis(path,"{\"durationMs\":0,\"speedKmh\":24}",0);
    vt_near(knee,"state/eps/boostGain",2675000,1);
    let highway=vt_analysis(path,"{\"durationMs\":0,\"speedKmh\":96}",0);
    vt_near(highway,"state/eps/boostGain",800000,1);
    let rig=vt_analysis(path,"{\"durationMs\":0,\"eps\":{\"mode\":\"bypass\"}}",0);
    ft_ok(!j_get(rig,"eps") && !tc_get(rig,"state/eps"),"bypass removes the column");
    tc_fields(rig,"{\"degreesOfFreedom\":15}");
    return 0;
}

fn test_loss_of_assist_is_latched_and_preserves_mechanical_state() {
    let path=eps_fixture();
    let ref=eps_turn(path,"{}");
    let r=eps_turn(path,"{\"eps\":{\"fault\":\"power\",\"faultMs\":540}}");
    let sensor=eps_turn(path,"{\"eps\":{\"fault\":\"sensor\",\"faultMs\":547}}");
    tc_fields(j_get(r,"eps"),"{\"status\":\"powerLoss\"}");
    tc_fields(j_get(sensor,"eps"),"{\"status\":\"sensorFault\"}");
    vt_near(r,"eps/tripMs",540000000,0);vt_near(sensor,"eps/tripMs",547000000,0);
    tc_expect(tc_get(r,"samples/26"),tc_get(ref,"samples/26"),"fault cannot change the prior accepted step");
    let at=tc_get(r,"samples/27/eps");let healthy=tc_get(ref,"samples/27/eps");
    tc_fields(at,"{\"status\":\"powerLoss\",\"powered\":false}");
    vt_near(at,"assistNm",0,0);vt_near(at,"currentA",0,0);vt_near(at,"busA",0,0);
    vt_near(at,"supplyV",0,0);vt_near(at,"energy/magneticJ",0,0);
    vt_near(at,"energy/clampJ",vt_num(healthy,"energy/clampJ")+vt_num(healthy,"energy/magneticJ"),3);
    vt_near(at,"columnDeg",vt_num(healthy,"columnDeg"),1);
    vt_near(at,"columnRateDegPerSec",vt_num(healthy,"columnRateDegPerSec"),1);
    vt_near(at,"sensorNm",vt_num(healthy,"sensorNm"),1);
    vt_near(r,"eps/energy/busJ",vt_num(at,"energy/busJ"),1);
    ft_gt(vt_num(r,"state/crankDeg"),9000000,"steering remains connected");
    ft_gt(vt_num(r,"state/eps/driverTorqueNm"),4*vt_num(ref,"state/eps/driverTorqueNm"),"driver assumes the load");
    vt_near(sensor,"state/eps/assistNm",0,0);vt_near(sensor,"state/eps/supplyV",13500000,0);
    eps_balance(r);eps_balance(sensor);
    let initial=eps_turn(path,"{\"eps\":{\"supplyV\":8.9}}");
    tc_fields(j_get(initial,"eps"),"{\"status\":\"undervoltage\"}");
    vt_near(initial,"eps/tripMs",0,0);vt_near(initial,"eps/energy/busJ",0,0);
    return 0;
}
fn test_current_limit_and_hot_winding() {
    let path=eps_fixture();
    let limited=eps_turn(path,"{\"eps\":{\"currentLimitA\":5}}");
    tc_fields(j_get(limited,"eps"),"{\"currentLimited\":true,\"derated\":false}");
    vt_near(limited,"eps/maxAbsCurrentA",5000000,5);
    let warm=eps_turn(path,"{\"eps\":{\"initialC\":116}}");
    tc_fields(j_get(warm,"eps"),"{\"status\":\"thermalLimit\",\"derated\":true,\"currentLimited\":true}");
    vt_near(warm,"samples/0/eps/limitA",19250000,1);
    ft_lt(vt_num(warm,"eps/maxAbsCurrentA"),21000000,"temperature limits phase current");
    let hot=eps_turn(path,"{\"eps\":{\"initialC\":140}}");
    tc_fields(j_get(hot,"eps"),"{\"status\":\"thermalLimit\",\"derated\":true}");
    vt_near(hot,"eps/maxAbsCurrentA",0,0);vt_near(hot,"eps/energy/copperJ",0,0);
    vt_near(hot,"eps/maxBusW",3000000,1);
    ft_lt(vt_num(hot,"state/eps/windingC"),140000000,"cooling continues with zero current");
    eps_balance(limited);eps_balance(warm);eps_balance(hot);
    return 0;
}
fn test_overspeed_preserves_current_at_disconnect() {
    // Force the rim through 480 degrees in half a second on a weak
    // supply. Back EMF exceeds the rail and the 20 A regulator saturates.
    let p=eps_fixture();
    let r=eps_turn(p,"{\"durationMs\":680,\"sampleMs\":2,\"eps\":{\"supplyV\":9,\"currentLimitA\":20},\"inputs\":[{\"timeMs\":0,\"brakeNm\":2450},{\"timeMs\":500,\"steerDeg\":32}]}");
    tc_fields(j_get(r,"eps"),"{\"status\":\"overcurrent\",\"voltageLimited\":true,\"currentLimited\":true}");
    ft_gt(vt_num(r,"eps/maxAbsCurrentA"),22000000,"reported peak includes the trip current");
    ft_gt(vt_num(r,"eps/tripMs"),150000000,"energized before trip");
    ft_lt(vt_num(r,"eps/tripMs"),152000000,"disconnected by next sample");
    ft_gt(vt_num(r,"samples/75/eps/energy/magneticJ"),0,"winding energized");
    vt_near(r,"samples/76/eps/currentA",0,0);
    vt_near(r,"samples/76/eps/assistNm",0,0);
    vt_near(r,"state/eps/energy/magneticJ",0,0);
    vt_near(r,"state/eps/energy/busJ",vt_num(r,"samples/76/eps/energy/busJ"),1);
    eps_balance(r);
    return 0;
}
fn test_invalid_eps_requests() {
    let p=eps_fixture();
    vt_error(vt_fixture(),"{\"eps\":{\"mode\":\"assist\"}}","compliant steering");
    vt_error(p,"{\"inputs\":[{\"timeMs\":0,\"handTorqueNm\":2},{\"timeMs\":30,\"steerDeg\":0}]}","either handTorqueNm or steerDeg");
    vt_error(p,"{\"inputs\":[{\"timeMs\":0,\"handTorqueNm\":31}]}","handTorqueNm");
    vt_error(p,"{\"eps\":{\"mode\":\"bypass\"},\"inputs\":[{\"timeMs\":0,\"handTorqueNm\":0}]}","requires an installed");
    vt_error(p,"{\"eps\":{\"mode\":\"manual\",\"fault\":\"sensor\",\"faultMs\":20}}","EPS fault");
    vt_error(p,"{\"eps\":{\"fault\":\"power\"}}","EPS fault");
    vt_error(p,"{\"eps\":{\"mode\":\"alwaysOn\"}}","EPS mode");
    vt_error(p,"{\"eps\":{\"mode\":\"bypass\",\"currentLimitA\":5}}","Unknown vehicle parameter");
    vt_error(p,"{\"eps\":{\"parkingGain\":0.01}}","decreasing boost");
    vt_error(p,"{\"eps\":{\"cutoffC\":88}}","above derateC");
    vt_error(p,"{\"eps\":{\"inductanceMh\":0}}","positive");
    vt_error(p,"{\"eps\":{\"currentLoopMs\":0.01}}","step below");
    vt_error(p,"{\"eps\":{\"currentLimit\":20}}","Unknown vehicle parameter");
    return 0;
}

// Resolve the local x direction in the tilted jacket's frame. Relative
// axes remove body roll, pitch and yaw before evaluating gear rotation.
fn eps_column_cosine(frame,part) {
    let i=0;let sum=0;
    while i<3 {
        let path=m_cat("basis/",m_int(i*3));
        sum=sum+vt_num(frame,path)*vt_num(part,path);i=i+1;
    }
    return sum/1000000;
}
fn test_opencar_driven_column_and_rotor_follow_different_axes() {
    let p=tc_opencar("OpenCar-EV1.pcad.ir");if !p {return 0;}
    let r=vt_analysis(p,"{\"study\":\"EPS park\",\"durationMs\":2250,\"includePoses\":true}",0);
    tc_fields(r,"{\"degreesOfFreedom\":20,\"steeringModel\":\"compliant\",\"stepUs\":250,\"study\":\"EPS park\"}");
    ft_eq(cg_j_count(j_get(r,"joints")),24,"output shaft adds one independently integrated shaft");
    tc_fields(tc_get(r,"joints/23"),"{\"coordinate\":\"assistedColumn\",\"axle\":\"front\"}");
    vt_near(r,"joints/23/angleDeg",vt_num(r,"state/eps/columnDeg"),1);
    vt_near(r,"state/steeringWheelDeg",480000000,1);
    vt_near(r,"state/eps/columnDeg",478591638,100);
    let frame=tc_instance(r,"SteeringColumn");let upper=tc_instance(r,"EPS_Input");
    let lower=tc_instance(r,"EPS_Output");let rotor=tc_instance(r,"EPS_RotorSpindle");
    tc_fields(upper,"{\"role\":\"epsInput\"}");tc_fields(lower,"{\"role\":\"epsOutput\"}");
    tc_fields(rotor,"{\"role\":\"epsRotor\"}");
    ft_le(cg_abs(eps_column_cosine(frame,upper)+500000),8,"input turns through 480 degrees");
    ft_le(cg_abs(eps_column_cosine(frame,lower)+478561),16,"gear follows output after torsion bar twist");
    ft_le(cg_abs(eps_column_cosine(frame,rotor)+274233),45,"motor rotates ten times the loaded shaft angle");
    ft_le(cg_abs(eps_column_cosine(tc_instance(r,"SteeringWheel"),upper)-1000000),8,"wheel drives sensor input");
    ft_le(cg_abs(eps_column_cosine(tc_instance(r,"EPS_Wheel30"),lower)-1000000),8,"gear follows spindle");
    ft_le(cg_abs(eps_column_cosine(tc_instance(r,"EPS_Worm3"),rotor)-1000000),8,"worm follows rotor");
    eps_balance(r);
    return 0;
}

fn test_opencar_unpowered_column_jaws() {
    let p=tc_opencar("OpenCar-EV1.pcad.ir");if !p {return 0;}
    // Near peak manual effort, the input has passed the soft buffer
    // threshold. The two sets of steel shoulders still have clearance.
    let r=vt_analysis(p,"{\"study\":\"EPS off\",\"durationMs\":1180,\"sampleMs\":590,\"clearancePairs\":[[\"EPS_Input\",\"EPS_Output\"],[\"EPS_TorsionBar\",\"EPS_Input\"],[\"EPS_TorsionBar\",\"EPS_Output\"]]}",0);
    tc_fields(r,"{\"interferingPairs\":0}");
    tc_fields(j_get(r,"eps"),"{\"status\":\"manual\"}");
    ft_gt(vt_num(r,"state/eps/twistDeg"),5900000,"manual steering loads the protective stop");
    vt_near(r,"sampledClearances/0/firstGapMm",300000,1000);
    vt_near(r,"sampledClearances/0/minGapMm",119500,1000);
    tc_fields(tc_get(r,"sampledClearances/0"),"{\"samples\":3,\"minGapTimeMs\":1180,\"overlapSamples\":0}");
    ft_gt(vt_num(r,"sampledClearances/1/minGapMm"),100000,"upper seat clears the bar");
    ft_gt(vt_num(r,"sampledClearances/2/minGapMm"),100000,"lower seat clears the bar");
    return 0;
}
