// The same dynamics profile drives the complete car, rolling chassis, and
// two damper cutaways. Check physical attachment points, not just JSON keys.
import "support/vehicle.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn vo_play(path,flags) {
    let a=tc_args(ft_vec_push(tc_cmd("--simulate"),path),flags);
    let r=tc_output(a,0);
    tc_fields(r,"{\"ok\":true,\"kind\":\"vehicle\",\"massKg\":1500,\"wheelbaseMm\":2620,\"validatedAgainstVehicle\":false}");
    tc_fields(r,"{\"degreesOfFreedom\":19,\"steeringModel\":\"compliant\",\"brakeModel\":\"locking\"}");
    // The oblique rod's installed rotation is rounded to a 1 ppm matrix.
    vt_near(r,"maxAnchorErrorMm",0,300);
    ft_eq(cg_j_count(j_get(r,"joints")),23,"18 wheel, strut and knuckle readings plus one crank and four levers");
    tc_fields(tc_get(r,"joints/18"),"{\"coordinate\":\"steeringCrank\",\"axle\":\"front\"}");
    vt_near(r,"joints/18/angleDeg",vt_num(r,"state/crankDeg"),1);
    vt_near(r,"joints/21/angleDeg",vt_num(r,"state/wheels/RL/barAngleDeg"),1);
    ft_eq(cg_j_count(j_get(r,"instances")),j_integer(r,"instanceCount"),"all instances posed");
    return r;
}

// Return a coordinate in millionths of a millimetre. The point is on a
// component's local Y or Z axis. Axial positions below are in micrometres.
fn vo_point(p,axis,coord,um) {
    let field="x";if axis==1 {field="y";}if axis==2 {field="z";}
    return tc_num(j_get(j_get(p,"posMm"),field))+vt_num(p,m_cat("basis/",m_int(3*axis+coord)))*um/1000;
}

fn vo_section(r,rodName,bodyName,coilName,top,origin,bottomSeat,upperSeat) {
    tc_fields(r,"{\"poseFrame\":\"section\"}");
    let upper=tc_instance(r,rodName);let lower=tc_instance(r,bodyName);let coil=tc_instance(r,coilName);
    tc_fields(upper,"{\"role\":\"upperDamper\"}");
    tc_fields(lower,"{\"role\":\"lowerDamper\"}");
    tc_fields(coil,"{\"role\":\"coil\"}");
    let j=0;
    while j<3 {
        let target=0;if j==2 {target=(top-origin)*1000;}
        ft_lt(cg_abs(vo_point(upper,j,2,top)-target),2000,"top attachment remains fixed in body coordinates");
        ft_lt(cg_abs(vo_point(coil,j,2,bottomSeat)-vo_point(lower,j,2,bottomSeat)),2000,"coil follows lower seat");
        ft_lt(cg_abs(vo_point(coil,j,2,upperSeat)-vo_point(upper,j,2,upperSeat)),2000,"coil follows upper seat");
        j=j+1;
    }
    return 0;
}
fn vo_tire(r,name,corner) {
    let tire=tc_instance(r,name);let j=0;
    while j<3 {
        let hub=vt_num(r,m_cat(m_cat("state/wheels/",corner),m_cat("/hubWorldM/",m_int(j))));
        ft_lt(cg_abs(vo_point(tire,j,1,102500)-hub*1000),600,"tire spins about computed hub in world frame");
        j=j+1;
    }
    return 0;
}
fn test_opencar_moving_hardpoints_match_across_projects() {
    let full=tc_opencar("OpenCar-EV1.pcad.ir");if !full {return 0;}
    let opts="--animation veh-bump --duration 1000";
    let r=vo_play(full,opts);
    let chassis=vo_play(tc_opencar("Rolling-Chassis.pcad.ir"),opts);
    let front=vo_play(tc_opencar("Front-Strut.pcad.ir"),opts);
    let rear=vo_play(tc_opencar("Rear-Spring.pcad.ir"),opts);
    tc_fields(r,"{\"poseFrame\":\"world\",\"study\":\"Speed bump\",\"timeMs\":1000,\"anchorsChecked\":71}");
    tc_fields(chassis,"{\"anchorsChecked\":71}");
    ft_ge(j_integer(r,"articulatedInstances"),390,"powertrain, brakes, fasteners and suspension follow their assemblies");
    ft_eq(j_integer(r,"articulatedInstances"),j_integer(chassis,"articulatedInstances")+15,"matching chassis plus wheel and 14 hub details");
    tc_expect(j_get(chassis,"state"),j_get(r,"state"),"same full-car dynamics on chassis");
    tc_expect(j_get(front,"state"),j_get(r,"state"),"same full-car dynamics on strut");
    tc_expect(j_get(rear,"state"),j_get(r,"state"),"same full-car dynamics on coilover");
    ft_gt(cg_abs(vt_num(r,"state/wheels/RL/strokeMm")),10000000,"rear damper moving under bump");
    vo_tire(r,"Tire_FrontLeft","FL");vo_tire(r,"Tire_FrontRight","FR");
    vo_tire(r,"Tire_RearLeft","RL");vo_tire(r,"Tire_RearRight","RR");
    vo_section(front,"PistonRod_FL","FrontStrut_Left","Coil_FL",882250,432250,532250,817250);
    vo_section(rear,"PistonRod_RL","RearCoilover_Left","Coil_RL",574000,212000,264250,542000);
    return 0;
}
fn test_opencar_rig_and_spring_geometry() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let r=vo_play(path,"--duration 555");
    tc_fields(r,"{\"study\":\"Ride rig\",\"timeMs\":555}");
    ft_gt(vt_num(r,"state/wheels/FL/roadMm"),30000000,"left post raised");
    vt_near(r,"state/wheels/FR/roadMm",0,1);
    vt_near(r,"summary/FL/trimLoadN",3497380774,2);
    vt_near(r,"summary/RL/trimLoadN",3857606726,2);
    vt_near(r,"summary/FL/geometricSpringNPerMm",63175180,10);
    vt_near(r,"summary/RL/geometricSpringNPerMm",95107640,10);
    ft_gt(vt_num(r,"summary/RL/springRateAtWheelNPerMm"),190000000,"trailing arm motion ratio squared");
    vt_near(r,"maxTieRodErrorMm",0,1);
    let payload=vt_analysis(path,"{\"study\":\"Load step\"}",0);
    tc_fields(payload,"{\"massKg\":1750,\"sprungPayloadKg\":250}");
    ft_lt(vt_num(payload,"state/heaveMm"),-3000000,"loaded car settles");
    return 0;
}
// Retain the original reduced model as an explicit control. In particular
// its rigid-link reach limit and wheel lift are different from actual
// contact of the rear lever with the subframe.
fn vo_equivalent(rear,extra) {
    let axle="{\"stabilizer\":{\"model\":\"equivalent\"},\"contactWidthMm\":0,\"transverseInertiaKgM2\":0";
    let opts=m_cat("{\"steering\":{\"model\":\"prescribed\"},\"front\":",m_cat(axle,"},\"rear\":"));
    return m_cat(opts,m_cat(axle,m_cat(rear,m_cat("},",m_cat(extra,"}")))));
}
fn test_opencar_hardware_clearance_along_bump() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let r=vt_analysis(path,vo_equivalent("","\"study\":\"Speed bump\",\"durationMs\":1500,\"sampleMs\":50,\"clearancePairs\":[[\"RearCoilover_Left\",\"PistonRod_RL\"],[\"FrontStrut_Left\",\"PistonRod_FL\"],[\"RearCoilover_Left\",\"TrailingArm_Left\"],[\"TieRod_Left\",\"OuterTiePin_FL\"],[\"Tire_FrontLeft\",\"FrontStrut_Left\"]]"),0);
    tc_fields(r,"{\"interferingPairs\":1,\"stabilizerReachable\":false}");
    vt_near(r,"sampledClearances/0/minGapMm",393000,2000);
    vt_near(r,"sampledClearances/1/minGapMm",393000,2000);
    tc_fields(tc_get(r,"sampledClearances/0"),"{\"samples\":31,\"overlapSamples\":0}");
    tc_fields(tc_get(r,"sampledClearances/1"),"{\"samples\":31,\"overlapSamples\":0}");
    ft_gt(j_integer(tc_get(r,"sampledClearances/2"),"overlapSamples"),0,"current bolted lower block needs articulation");
    tc_fields(tc_get(r,"sampledClearances/3"),"{\"samples\":31,\"overlapSamples\":0}");
    ft_gt(vt_num(r,"sampledClearances/3/minGapMm"),300000,"ball swivels inside outer tie socket");
    tc_fields(tc_get(r,"sampledClearances/4"),"{\"nominalTireEnvelope\":true,\"overlapSamples\":0}");
    ft_gt(vt_num(r,"summary/RL/maxRearFootSwivelDeg"),4000000,"rear mount articulation demand");
    ft_gt(vt_num(r,"summary/FL/maxInnerTieTiltDeg"),5000000,"inboard tie needs a swivel");
    ft_gt(vt_num(r,"summary/FL/maxOuterTieTiltDeg"),5000000,"outboard tie needs a swivel");
    ft_gt(vt_num(r,"summary/RL/maxCvAngleDeg"),3000000,"shaft angle under load");
    ft_gt(vt_num(r,"summary/RL/maxCvExtensionMm"),500000,"joint needs axial movement");
    vt_near(r,"summary/RL/stopTravelBeforeLimitMm",-15000000,1);
    // Both events are shorter than two output samples. Recover their
    // bounds from accepted steps even when a whole contact loss is missed.
    let rear=tc_get(r,"summary/RL");
    vt_near(rear,"maxDropLinkErrorMm",893000,5000);
    vt_near(rear,"maxLinkStopN",4146000000,15000000);
    vt_near(rear,"firstLinkLimitTravelMm",-9544000,100000);
    tc_fields(rear,"{\"airborneCount\":2}");
    vt_near(rear,"airborneIntervalsMs/0/0",1086000000,1000000);
    vt_near(rear,"airborneIntervalsMs/0/1",1175000000,1000000);
    vt_near(rear,"airborneIntervalsMs/1/0",1436000000,1000000);
    vt_near(rear,"airborneIntervalsMs/1/1",1474000000,1000000);
    vt_near(rear,"airborneMs",127000000,1000000);
    ft_lt(cg_abs(vt_num(r,"state/energy/balanceErrorJ")),10000,"joint stop work included in energy accounting");
    let free=vt_analysis(path,vo_equivalent(",\"linkStopNPerMm\":0,\"linkStopNsPerM\":0","\"study\":\"Speed bump\",\"durationMs\":1500"),0);
    vt_near(free,"summary/RL/maxLinkStopN",0,1);
    ft_gt(vt_num(free,"summary/RL/maxDropLinkErrorMm"),5000000,"unchecked link misses the seat");
    vt_near(free,"summary/RL/airborneMs",75000000,1000000);
    vt_error(path,"{\"clearancePairs\":[[\"Coil_FL\",\"PistonRod_FL\"]]}","rigid parts");
    return 0;
}

fn test_opencar_unloaded_spring_cannot_pull_the_perch() {
    let path=tc_opencar("Rear-Spring.pcad.ir");if !path {return 0;}
    // Isolate the cartridge with the stabilizer stop released. The nominal
    // rear linkage runs out of reach long before the spring unseats.
    let r=vt_analysis(path,"{\"rear\":{\"stabilizer\":{\"model\":\"equivalent\"},\"linkStopNPerMm\":0,\"linkStopNsPerM\":0},\"inputs\":[{\"timeMs\":0,\"postsMm\":[-160,-160,-160,-160]}],\"durationMs\":95,\"includePoses\":true}",0);
    let wheel=tc_get(r,"state/wheels/RL");
    vt_near(wheel,"springN",0,1);
    let gap=vt_num(wheel,"springSeatGapMm");
    ft_gt(gap,100000,"free length reached before damper extension stop");
    let upper=tc_instance(r,"PistonRod_RL");let lower=tc_instance(r,"RearCoilover_Left");
    let coil=tc_instance(r,"Coil_RL");
    ft_lt(cg_abs(vo_point(upper,2,2,542000)-vo_point(coil,2,2,542000)-gap),2000,"visible upper gap matches unloaded length");
    ft_lt(cg_abs(vo_point(lower,2,2,264250)-vo_point(coil,2,2,264250)),2000,"resting on lower pan");
    return 0;
}

fn test_opencar_subframe_contact_prevents_link_inversion() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let req=tc_json("{\"study\":\"Speed bump\",\"durationMs\":2700,\"sampleMs\":10,\"clearancePairs\":[[\"RearAntiRollBar\",\"RearSubframe\"],[\"DropLink_RL\",\"RearSubframe\"],[\"SwayPin_RL\",\"RearSubframe\"]]}");
    let r=vt_analysis(path,j_encode(req),0);
    tc_fields(r,"{\"degreesOfFreedom\":19,\"subframeContact\":true,\"stabilizerReachable\":true,\"stabilizerOverCenter\":false,\"interferingPairs\":0}");
    let rear=tc_get(r,"summary/RL");
    // Contact comes before the ideal linkage reaches its toggle. Check the
    // actual transformed meshes independently of the angle constraint.
    tc_fields(rear,"{\"stabilizerModel\":\"torsion\",\"subframeImpacts\":3,\"airborneCount\":2}");
    tc_fields(r,"{\"stepUs\":250,\"requestedStepUs\":500,\"massKg\":1500}");
    vt_near(rear,"dropLinkMassKg",151381,1);
    vt_near(rear,"leverInertiaKgM2",378,1);
    vt_near(r,"summary/FL/dropLinkMassKg",605983,1);
    vt_near(r,"samples/0/wheels/FL/effectiveLeverInertiaKgM2",1730,1);
    vt_near(r,"samples/0/wheels/RL/effectiveLeverInertiaKgM2",636,1);
    vt_near(rear,"leverLimitDeg",-14646592,1);
    vt_near(rear,"minSubframeGapMm",0,1);
    vt_near(r,"sampledClearances/0/minGapMm",0,30);
    vt_near(r,"sampledClearances/1/minGapMm",1118900,100);
    vt_near(r,"sampledClearances/2/minGapMm",3207800,100);
    vt_near(rear,"firstImpactMs",1073672000,1000);
    vt_near(rear,"subframeImpulseNs",584756,300);
    let impact=pc_first(j_get(rear,"subframeEvents"));let last=0;let total=0;let lost=0;
    ft_eq(cg_j_count(j_get(rear,"subframeEvents")),3,"two strikes during lift cycles and one on settling");
    while impact {
        let t=vt_num(impact,"timeMs");ft_gt(t,last,"ordered strike times");last=t;
        let impulse=vt_num(impact,"impulseNs");total=total+impulse;
        let approach=vt_num(impact,"closingMps");ft_gt(approach,0,"closing speed positive");
        vt_near(impact,"lossJ",impulse*approach/2000000,2);
        lost=lost+vt_num(impact,"lossJ");impact=load64(impact+24);
    }
    vt_near(rear,"subframeImpulseNs",total,2);
    vt_near(r,"state/energy/impactLossJ",2*lost,4);
    vt_near(rear,"maxSubframeForceN",1201036000,1500000);
    vt_near(rear,"maxLinkForceN",4742450000,1700000);
    vt_near(rear,"maxLinkDeflectionMm",1184575,500);
    vt_near(rear,"shaftRateNmPerRad",2552334178,5);
    vt_near(rear,"maxBarTwistDeg",0,1);
    vt_near(rear,"airborneMs",156895318,500);
    vt_near(rear,"airborneIntervalsMs/0/0",1081881407,500);
    vt_near(rear,"airborneIntervalsMs/1/1",1483853077,500);
    vt_near(r,"summary/RR/airborneMs",vt_num(rear,"airborneMs"),1);
    vt_near(r,"state/energy/impactLossJ",411965,500);
    vt_near(r,"state/energy/balanceErrorJ",0,400);
    ft_gt(vt_num(r,"samples/109/wheels/RL/subframeForceN"),800000000,"frame supports the lever while tire lifts");
    vt_near(r,"samples/109/wheels/RL/loadN",0,1);
    let fine=vt_analysis(path,"{\"study\":\"Speed bump\",\"durationMs\":2700,\"stepUs\":125}",0);
    vt_near(fine,"summary/RL/firstImpactMs",vt_num(rear,"firstImpactMs"),50);
    vt_near(fine,"summary/RL/subframeImpulseNs",vt_num(rear,"subframeImpulseNs"),100);
    vt_near(fine,"summary/RL/airborneMs",vt_num(rear,"airborneMs"),1000);
    tc_update(req,"{\"durationMs\":1500,\"rear\":{\"stabilizer\":{\"subframe\":false}}}");
    let free=vt_analysis(path,j_encode(req),0);
    tc_fields(free,"{\"subframeContact\":false,\"stabilizerOverCenter\":true,\"interferingPairs\":3}");
    vt_near(free,"summary/RL/firstOverCenterMs",1089500000,250000);
    ft_lt(vt_num(free,"samples/144/wheels/RL/linkMomentArmMm"),-1000000,"inverted link on the other assembly branch");
    ft_gt(j_integer(tc_get(free,"sampledClearances/0"),"overlapSamples"),20,"rotating lever penetrates frame without support");
    return 0;
}

fn test_opencar_steering_feedback_stops_and_mirror_symmetry() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let parked=vo_play(path,"--animation veh-park --duration 1200");
    tc_fields(tc_get(parked,"state"),"{\"brakeNm\":2450,\"steerCommandDeg\":32}");
    vt_near(parked,"state/crankDeg",29371821,3000);
    vt_near(parked,"state/steeringTorqueNm",247700048,50000);
    ft_lt(vt_num(parked,"state/wheels/FL/aligningMomentNm"),-107000000,"parked tire resists turn");
    vt_near(parked,"state/energy/brakeLossJ",0,1);
    let at_rest=pc_first(tc_get(parked,"state/wheels"));
    while at_rest {
        tc_fields(at_rest,"{\"bearingRadPerSec\":0,\"brakeHolding\":true}");
        at_rest=load64(at_rest+24);
    }
    vt_near(parked,"summary/FL/brakeHoldMs",1200000000,1);
    let creep=vt_analysis(path,"{\"study\":\"Parking\",\"durationMs\":1200,\"brakeModel\":\"regularized\"}",0);
    vt_near(creep,"state/crankDeg",29636556,3000);
    ft_gt(vt_num(creep,"state/energy/brakeLossJ"),0,"regularized brake allows creep");
    let r=vt_analysis(path,"{\"study\":\"Full lock\",\"sampleMs\":10}",0);
    tc_fields(r,"{\"withinTravelLimits\":true,\"subframeContact\":true,\"maxAbsSteeringTorqueNm\":520}");
    vt_near(r,"summary/FL/maxAbsSteerDeg",31782272,1000);
    vt_near(r,"summary/FR/maxAbsSteerDeg",24535208,1000);
    vt_near(r,"summary/FL/maxSteerStopNm",0,1);
    // Without dry scrub resistance, the same steering demand reaches
    // the inboard knuckle stop. Its mate stays well clear.
    let ice=vt_analysis(path,"{\"study\":\"Full lock\",\"friction\":0.01}",0);
    tc_fields(ice,"{\"withinTravelLimits\":false}");
    vt_near(ice,"summary/FL/maxSteerStopNm",91692973,1000);
    vt_near(ice,"summary/FR/maxSteerStopNm",0,1);
    vt_near(ice,"state/energy/balanceErrorJ",0,500);
    ft_gt(vt_num(r,"summary/RL/maxShaftTorqueNm"),200000000,"diagonal posts twist the rear shaft");
    vt_near(r,"maxTieRodErrorMm",0,1);
    vt_near(r,"state/energy/balanceErrorJ",0,500);
    let sample=pc_first(j_get(r,"samples"));let held=0;
    while sample {
        // Output load = bounded input - bearing drag - I*(yaw'' + crank'').
        // Check the coupled reaction while the frame carries a support force.
        if vt_num(sample,"wheels/RL/subframeForceN") {
            let torque=vt_num(sample,"steeringTorqueNm");
            let drag=vt_num(sample,"crankRateDegPerSec")*2408554368/1000000000;
            let angular=vt_num(sample,"crankAccelRadPerSec2")+vt_num(sample,"angularAccelerationRadPerSec2/2");
            vt_near(sample,"steeringLoadNm",torque-drag-angular*16/100,5);
            held=held+1;
        }
        sample=load64(sample+24);
    }
    ft_gt(held,5,"sustained unilateral contact checked");
    let opposite=vt_analysis(path,"{\"study\":\"Full lock\",\"inputs\":[{\"timeMs\":0},{\"timeMs\":300,\"steerDeg\":-32},{\"timeMs\":600,\"postsMm\":[0,60,60,0]},{\"timeMs\":900,\"postsMm\":[60,0,0,60]},{\"timeMs\":1200,\"steerDeg\":0,\"postsMm\":[0,0,0,0]}]}",0);
    vt_near(opposite,"summary/FR/maxAbsSteerDeg",vt_num(r,"summary/FL/maxAbsSteerDeg"),5);
    vt_near(opposite,"summary/RR/firstImpactMs",vt_num(r,"summary/RL/firstImpactMs"),5);
    vt_near(opposite,"state/crankDeg",-vt_num(r,"state/crankDeg"),5);
    let forced=vt_analysis(path,"{\"study\":\"Full lock\",\"steering\":{\"model\":\"prescribed\"}}",0);
    ft_gt(vt_num(forced,"summary/FL/maxAbsSteerDeg"),32000000,"prescribed drive overruns knuckle limit");
    ft_lt(vt_num(forced,"summary/FL/maxAbsSteerDeg"),32050000,"small post-induced toe change at lock");
    vt_near(forced,"state/energy/balanceErrorJ",0,1200);
    return 0;
}

fn vo_link_coordinate(part,j,x,y,z) {
    return vo_point(part,j,0,x)+vt_num(part,m_cat("basis/",m_int(3*j+1)))*y/1000
        +vt_num(part,m_cat("basis/",m_int(3*j+2)))*z/1000;
}
// Compare the tilt to the chord between the local Z axes of the two
// actual components in world coordinates, including body roll and pitch.
fn vo_ball_axis(r,side,suffix,id) {
    let arm=tc_instance(r,m_cat("Wishbone_",side));
    let stud=tc_instance(r,m_cat("BallJoint_",suffix));
    let j=0;let chord2=0;
    while j<3 {
        let key=m_cat("basis/",m_int(3*j+2));
        let delta=vt_num(arm,key)-vt_num(stud,key);
        chord2=chord2+delta*delta;j=j+1;
    }
    let tilt=vt_num(tc_get(r,m_cat("state/wheels/",id)),"ballJointTiltDeg");
    let half=f64_div(f64_mul(f64_from_i64(tilt),0x400921fb54442d18),f64_from_i64(360000000));
    let chord=f64_to_i64_round(f64_mul(f64_sin(half),f64_from_i64(2000000)));
    ft_lt(cg_abs(f64_to_i64_round(f64_sqrt(f64_from_i64(chord2)))-chord),4,"ball stud relative to socket");
    return 1;
}
fn test_opencar_follows_solved_pins_through_steering_and_roll() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let r=vo_play(path,"--animation veh-lock --duration 850");
    vo_ball_axis(r,"Left","L","FL");vo_ball_axis(r,"Right","R","FR");
    let i=0;
    while i<4 {
        let id="FL";if i==1 {id="FR";}if i==2 {id="RL";}if i==3 {id="RR";}
        let pin=tc_instance(r,m_cat("SwayPin_",id));
        let link=tc_instance(r,m_cat("DropLink_",id));
        let x=1457000;let y=6000;let z=167000;
        if i>=2 {x=-122000;y=15000;z=181000;}
        let j=0;
        while j<3 {
            let at=vo_link_coordinate(link,j,x,y,z);
            ft_lt(cg_abs(vo_point(pin,j,1,520000)-at),3000,"link rotates about the moving stabilizer eye");
            j=j+1;
        }
        if i<2 {
            let side="Left";if i {side="Right";}
            let rod=tc_instance(r,m_cat("TieRod_",side));
            let inner=tc_instance(r,m_cat("InnerTiePin_",id));let outer=tc_instance(r,m_cat("OuterTiePin_",id));
            j=0;
            while j<3 {
                ft_lt(cg_abs(vo_point(inner,j,2,-55000)-vo_link_coordinate(rod,j,0,0,0)),3000,"inner eye follows actual gear");
                ft_lt(cg_abs(vo_point(outer,j,2,-55000)-vo_link_coordinate(rod,j,0,356633,10500)),3000,"outer eye on steered knuckle");
                j=j+1;
            }
        }
        i=i+1;
    }
    return 0;
}

fn test_opencar_mesh_history_distinguishes_touching_from_overlap() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let r=vt_analysis(path,"{\"study\":\"Speed bump\",\"durationMs\":1500,\"sampleMs\":50,\"clearancePairs\":[[\"Wishbone_Left\",\"BallJoint_L\"],[\"TieRod_Left\",\"OuterTiePin_FL\"],[\"BallJoint_L\",\"LowerBallCup_FL\"],[\"RearCoilover_Left\",\"TrailingArm_Left\"],[\"Wishbone_Left\",\"LowerBallCup_FL\"]]}",0);
    ft_gt(vt_num(r,"sampledClearances/0/minGapMm"),4000000,"clearance under the relieved spindle");
    ft_gt(vt_num(r,"sampledClearances/1/minGapMm"),300000,"steering socket at full tilt");
    ft_gt(vt_num(r,"sampledClearances/2/minGapMm"),350000,"lower ball stays inside the cup");
    tc_fields(tc_get(r,"samples/0/clearances/3"),"{\"overlap\":false,\"gapMm\":0}");
    tc_fields(tc_get(r,"samples/13/clearances/3"),"{\"overlap\":true,\"gapMm\":0}");
    tc_fields(tc_get(r,"sampledClearances/4"),"{\"overlapSamples\":0,\"minGapMm\":0}");
    let p=0;
    while p<5 {
        let summary=tc_get(r,m_cat("sampledClearances/",m_int(p)));
        let sample=pc_first(j_get(r,"samples"));let hits=0;let n=0;
        while sample {
            let row=tc_get(sample,m_cat("clearances/",m_int(p)));
            if j_value(j_get(row,"overlap")) {
                if !hits {ft_eq(j_integer(sample,"timeMs"),j_integer(summary,"firstOverlapMs"),"first overlapping sample");}
                vt_near(row,"gapMm",0,0);hits=hits+1;
            }
            n=n+1;sample=load64(sample+24);
        }
        ft_eq(n,j_integer(summary,"samples"),"all sampled poses");
        ft_eq(hits,j_integer(summary,"overlapSamples"),"same mesh check in summary and pose");
        p=p+1;
    }
    tc_expect(tc_get(r,"samples/30"),j_get(r,"state"),"last sample includes the final gaps");
    vt_near(r,"samples/0/wheels/FL/ballJointTiltDeg",0,0);
    vt_near(r,"summary/FL/maxBallJointTiltDeg",5576948,20);
    vt_near(r,"summary/FR/maxBallJointTiltDeg",vt_num(r,"summary/FL/maxBallJointTiltDeg"),1);
    return 0;
}

fn test_opencar_moving_wishbone_stops_and_timestep_convergence() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let req=tc_json("{\"study\":\"Short hump\",\"speedKmh\":42,\"sampleMs\":5,\"clearancePairs\":[[\"FrontAntiRollBar\",\"Wishbone_Left\"],[\"DropLink_FL\",\"Wishbone_Left\"],[\"SwayLock_FR\",\"Wishbone_Right\"],[\"SwayPin_FR\",\"Wishbone_Right\"]]}");
    let r=vt_analysis(path,j_encode(req),0);
    tc_fields(r,"{\"wishboneContact\":true,\"withinContactMap\":true,\"stabilizerOverCenter\":true,\"interferingPairs\":0}");
    let front=tc_get(r,"summary/FL");
    tc_fields(front,"{\"wishboneImpacts\":5,\"minLeverMarginDeg\":0}");
    tc_fields(tc_get(front,"wishboneEvents/0"),"{\"part\":\"lever\"}");
    tc_fields(tc_get(front,"wishboneEvents/1"),"{\"part\":\"dropLink\"}");
    // Two light recontacts precede a return to the lever edge.
    tc_fields(tc_get(front,"wishboneEvents/4"),"{\"part\":\"lever\"}");
    ft_lt(vt_num(front,"wishboneEvents/2/impulseNs"),50,"first light recontact");
    ft_lt(vt_num(front,"wishboneEvents/3/impulseNs"),10,"second light recontact");
    vt_near(front,"firstImpactMs",315538167,1000);
    vt_near(front,"wishboneEvents/1/timeMs",590173517,1000);
    vt_near(front,"maxWishboneForceN",9911783168,3000000);
    vt_near(r,"summary/FR/wishboneImpulseNs",vt_num(front,"wishboneImpulseNs"),1);
    // Compare the independently transformed triangles to the 2 um
    // contact allowance, including when the drop link is inverted.
    vt_near(r,"sampledClearances/0/minGapMm",2000,110);
    vt_near(r,"sampledClearances/1/minGapMm",2000,110);
    let sample=pc_first(j_get(r,"samples"));let count=0;
    while sample {
        let w=tc_get(sample,"wheels/FL");
        let angle=vt_num(w,"barAngleDeg");let force=vt_num(w,"wishboneForceN");
        let lo=vt_num(w,"minLeverDeg");let hi=vt_num(w,"maxLeverDeg");
        ft_ok(angle>=lo && angle<=hi && force>=0,"admissible lever position and reaction");
        if force {
            ft_ok(angle==lo || angle==hi,"normal force only at a closed edge");
            count=count+1;
        }
        sample=load64(sample+24);
    }
    ft_gt(count,20,"moving support persists after impact");
    let a=tc_get(r,"samples/64/wheels/FL");let b=tc_get(r,"samples/119/wheels/FL");
    vt_near(a,"barAngleDeg",vt_num(a,"minLeverDeg"),1);
    vt_near(b,"barAngleDeg",vt_num(b,"maxLeverDeg"),1);
    ft_gt(vt_num(b,"wishboneForceN"),9000000000,"inverted link on the other edge");
    vt_near(r,"state/energy/balanceErrorJ",0,5000);
    let fine=vt_analysis(path,"{\"study\":\"Short hump\",\"speedKmh\":42,\"stepUs\":125}",0);
    vt_near(fine,"summary/FL/firstImpactMs",vt_num(front,"firstImpactMs"),200);
    vt_near(fine,"summary/FL/wishboneEvents/1/timeMs",vt_num(front,"wishboneEvents/1/timeMs"),1100);
    vt_near(fine,"summary/FL/wishboneImpulseNs",vt_num(front,"wishboneImpulseNs"),2500);
    vt_near(fine,"state/energy/balanceErrorJ",0,750);
    // The rebound branch is sensitive to speed. The same geometry
    // returns over centre without a link strike in the slower case.
    let nominal=vt_analysis(path,"{\"study\":\"Short hump\"}",0);
    tc_fields(tc_get(nominal,"summary/FL"),"{\"wishboneImpacts\":1}");
    vt_near(nominal,"summary/FL/firstImpactMs",330904463,1000);
    let slow=vt_analysis(path,"{\"study\":\"Short hump\",\"speedKmh\":39,\"durationMs\":900}",0);
    tc_fields(tc_get(slow,"summary/FL"),"{\"wishboneImpacts\":1}");
    tc_fields(tc_get(slow,"summary/FL/wishboneEvents/0"),"{\"part\":\"lever\"}");
    tc_update(req,"{\"front\":{\"stabilizer\":{\"wishbone\":false}},\"durationMs\":850}");
    let free=vt_analysis(path,j_encode(req),0);
    tc_fields(free,"{\"wishboneContact\":false,\"interferingPairs\":4}");
    return 0;
}

fn test_opencar_simultaneous_stops_remain_symmetric() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    // At 647.84 ms a rear strike briefly lifts both front links off their
    // upper stops. Their simultaneous return needs one coupled impulse.
    let r=vt_analysis(path,"{\"study\":\"Short hump\",\"speedKmh\":41,\"stepUs\":250}",0);
    let fine=vt_analysis(path,"{\"study\":\"Short hump\",\"speedKmh\":41,\"stepUs\":125}",0);
    tc_fields(tc_get(r,"summary/FL"),"{\"wishboneImpacts\":5}");
    tc_fields(tc_get(r,"summary/FR"),"{\"wishboneImpacts\":5}");
    vt_near(r,"summary/FL/wishboneImpulseNs",vt_num(r,"summary/FR/wishboneImpulseNs"),1);
    vt_near(r,"summary/RL/subframeImpulseNs",vt_num(r,"summary/RR/subframeImpulseNs"),1);
    vt_near(r,"summary/FL/wishboneImpulseNs",vt_num(fine,"summary/FL/wishboneImpulseNs"),100);
    vt_near(r,"summary/RL/subframeImpulseNs",vt_num(fine,"summary/RL/subframeImpulseNs"),100);
    vt_near(r,"state/energy/balanceErrorJ",0,2500);
    return 0;
}

fn test_opencar_split_braking_and_mirrored_grip_boundary() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let r=vt_analysis(path,"{\"study\":\"Split grip\",\"sampleMs\":10}",0);
    tc_fields(tc_get(r,"samples/100/wheels/FL"),"{\"friction\":0.18,\"brakeHolding\":true,\"bearingRadPerSec\":0}");
    tc_fields(tc_get(r,"samples/100/wheels/FR"),"{\"friction\":0.9,\"brakeHolding\":false}");
    // The front crosses the fixed Y boundary first. A locked wheel
    // releases without a reduction in pedal input once grip recovers.
    tc_fields(tc_get(r,"samples/180/wheels/FL"),"{\"friction\":0.9,\"brakeHolding\":false,\"brakeCapacityNm\":784}");
    tc_fields(tc_get(r,"samples/180/wheels/RL"),"{\"friction\":0.18,\"brakeHolding\":true}");
    vt_near(r,"summary/FL/firstBrakeHoldMs",700981103,100);
    ft_eq(j_integer(tc_get(r,"summary/FL"),"brakeHoldCount"),2,"initial lock, roll and final stop");
    vt_near(r,"summary/FL/brakeHoldIntervalsMs/0/1",1647960497,100);
    vt_near(r,"summary/FL/brakeHoldIntervalsMs/1/1",4000000000,1);
    vt_near(r,"summary/FL/brakeHoldMs",1613388726,100);
    vt_near(r,"state/energy/balanceErrorJ",0,5);
    ft_lt(vt_num(r,"state/yM"),-2000000,"car turns toward high grip");
    let other=vt_analysis(path,"{\"study\":\"Split grip\",\"stepUs\":250,\"splitFriction\":{\"left\":0.9,\"right\":0.18,\"centerYmm\":0,\"transitionMm\":100}}",0);
    vt_near(other,"state/yawDeg",-vt_num(r,"state/yawDeg"),4);
    vt_near(other,"state/yM",-vt_num(r,"state/yM"),2);
    vt_near(other,"summary/FR/firstBrakeHoldMs",vt_num(r,"summary/FL/firstBrakeHoldMs"),30);
    vt_near(other,"summary/RR/brakeHoldMs",vt_num(r,"summary/RL/brakeHoldMs"),50);
    let even=vt_analysis(path,"{\"study\":\"Split grip\",\"splitFriction\":false,\"friction\":0.9}",0);
    vt_near(even,"state/yawDeg",0,1);
    vt_near(even,"state/yM",0,1);
    return 0;
}

// Purchased hardware has no measured unit weights in the product BOM.
// Apply the study's steel density only to a temporary assembly, leaving
// the design and its unknown-mass warnings untouched.
fn vo_assume_steel(source,name) {
    let key=ft_p_cat3("\"name\":\"",name,"\"");
    return tc_substitute(source,key,m_cat(key,",\"densityKgM3\":7850"));
}
fn vo_axis_moment(rows,name,bar) {
    let solid=tc_find(rows,"instanceName",name);
    ft_require(solid,m_cat("installed ",name));
    // Parallel axis theorem. Displacements in micrometres, mass and
    // inertia in millionths of kg and kg m², respectively.
    let x=(vt_num(solid,"centroidMm/0")-tc_num(tc_at(bar,0)))/1000;
    let z=(vt_num(solid,"centroidMm/2")-tc_num(tc_at(bar,2)))/1000;
    let shift=(vt_num(solid,"massKg")*(x*x+z*z)+500000000000)/1000000000000;
    return vt_num(solid,"inertiaTensorKgM2/1")+shift;
}
fn vo_check_link_properties(rows,axle,side,shaft) {
    let tag=m_cat("DropLink_",side);
    let solid=tc_find(rows,"instanceName",tag);ft_require(solid,tag);
    let spec=tc_get(axle,"stabilizer/dropLink");
    tc_expect(j_get(spec,"massKg"),j_get(solid,"massKg"),m_cat(tag," mass"));
    tc_expect(j_get(spec,"inertiaTensorKgM2"),j_get(solid,"inertiaTensorKgM2"),m_cat(tag," centroidal inertia"));
    let i=0;
    while i<3 {
        let c=tc_num(tc_at(j_get(solid,"centroidMm"),i));
        let e=tc_num(tc_at(j_get(axle,"barEyeMm"),i));
        tc_near(tc_at(j_get(spec,"centerFromEyeMm"),i),c-e,2,m_cat(tag," offset from eye"));
        i=i+1;
    }
    let bar=j_get(axle,"barCenterMm");
    let bare=vo_axis_moment(rows,shaft,bar)/2
        +vo_axis_moment(rows,m_cat("SwayPin_",side),bar)
        +vo_axis_moment(rows,m_cat("SwayLock_",side),bar);
    vt_near(axle,"stabilizer/leverInertiaKgM2",bare,2);
    return 0;
}
fn test_opencar_drop_link_properties_follow_installed_solids() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let source=ft_proc_stdout(tc_run(ft_vec_push(tc_cmd("--dump"),path),0));
    let profile=tc_get(tc_json(source),"items/0/data/vehicleDynamics");
    source=vo_assume_steel(vo_assume_steel(source,"DropLink_FL"),"DropLink_RL");
    source=vo_assume_steel(vo_assume_steel(source,"SwayPin_FL"),"SwayLock_FL");
    source=vo_assume_steel(vo_assume_steel(source,"SwayPin_RL"),"SwayLock_RL");
    let temp=tc_write(tc_path("stabilizer-steel.pcad"),source);
    let rows=tc_get(tc_output(tc_project(temp,"query --mass"),0),"massProperties/occurrences");
    vo_check_link_properties(rows,j_get(profile,"front"),"FL","FrontAntiRollBar");
    vo_check_link_properties(rows,j_get(profile,"rear"),"RL","RearAntiRollBar");
    return 0;
}
