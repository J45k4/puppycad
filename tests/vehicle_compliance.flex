// Physics references independent of the optional OpenCar checkout. The
// symmetric fixture has vertical kingpins through the wheel centres and
// 1:1 crank-to-knuckle motion at trim.
import "support/vehicle.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn vc_fixture(bars,stop) {
    let doc=tc_load(vt_fixture());let profile=tc_get(doc,"items/2/data/vehicleDynamics");
    tc_update(profile,"{\"steering\":{\"model\":\"compliant\",\"inertiaKgM2\":0.2,\"stiffnessNmPerRad\":1000,\"dampingNmsPerRad\":30,\"torqueLimitNm\":100,\"stopNmPerRad\":35000,\"stopNmsPerRad\":150}}");
    let wheel="{\"transverseInertiaKgM2\":0.9,\"contactWidthMm\":160,\"trailFraction\":0.15}";
    let f=tc_update(j_get(profile,"front"),wheel);let r=tc_update(j_get(profile,"rear"),wheel);
    if bars {
        let bar="{\"stabilizer\":{\"model\":\"torsion\",\"outerDiameterMm\":20,\"innerDiameterMm\":12,\"activeLengthMm\":1200,\"shearModulusMPa\":80000,\"leverInertiaKgM2\":0.01,\"linkNPerMm\":500,\"linkNsPerM\":500,\"pivotDampingNmsPerRad\":0.1,\"dampingNmsPerRad\":0.6}}";
        tc_update(f,bar);tc_update(r,bar);
        tc_update(f,"{\"barCenterMm\":[1100,0,180],\"barEyeMm\":[1200,750,180],\"linkTopMm\":[1200,750,300]}");
        tc_update(r,"{\"barCenterMm\":[-1100,0,180],\"barEyeMm\":[-1200,600,180],\"linkTopMm\":[-1200,600,300]}");
        if stop {tc_update(j_get(r,"stabilizer"),"{\"subframe\":{\"vertexXZmm\":[-100,-10],\"topZmm\":167}}");}
    }
    return tc_write(tc_path("compliant.pcad"),j_encode(doc));
}
fn test_steering_torque_and_chassis_reaction() {
    let path=vc_fixture(0,0);
    let r=vt_analysis(path,"{\"durationMs\":0,\"inputs\":[{\"timeMs\":0,\"steerDeg\":32}]}",0);
    tc_fields(r,"{\"degreesOfFreedom\":15,\"steeringModel\":\"compliant\",\"maxAbsSteeringTorqueNm\":100}");
    // 100 Nm drives 0.2 + 2*0.9 kg m² about Z. Equal opposite torque
    // accelerates the remaining body (1900 + 4*50*(1.2²+.75²) + 2*.9).
    let s=j_get(r,"state");
    tc_fields(s,"{\"crankDeg\":0,\"steerCommandDeg\":32,\"steeringTorqueNm\":100,\"steeringLoadNm\":90}");
    vt_near(s,"angularAccelerationRadPerSec2/2",-43435,1);
    vt_near(s,"crankAccelRadPerSec2",50043435,1);
    vt_near(s,"wheels/FL/aligningMomentNm",0,1);
    let copy=vt_analysis(path,"{\"durationMs\":0,\"steering\":{\"model\":\"prescribed\"},\"inputs\":[{\"timeMs\":0,\"steerDeg\":32}]}",0);
    tc_fields(copy,"{\"degreesOfFreedom\":14,\"steeringModel\":\"prescribed\"}");
    vt_near(copy,"state/crankDeg",32000000,1);
    return 0;
}
fn test_parking_scrub_and_rolling_trail() {
    let path=vc_fixture(0,0);
    let req=tc_json("{\"durationMs\":1500,\"inputs\":[{\"timeMs\":0,\"brakeNm\":2450,\"steerDeg\":32}]}");
    let r=vt_analysis(path,j_encode(req),0);
    // Zero scrub radius. The two finite contact patches alone can hold
    // 100 Nm at rest, with 50 Nm counter-torque from each.
    vt_near(r,"state/wheels/FL/aligningMomentNm",-50000000,5000);
    vt_near(r,"state/wheels/FR/aligningMomentNm",-50000000,5000);
    ft_lt(vt_num(r,"state/crankDeg"),2500000,"steering resisted by tire shear");
    ft_gt(vt_num(r,"state/energy/steeringLossJ"),0,"gear damping dissipated work");
    vt_near(r,"state/energy/balanceErrorJ",0,5);
    tc_update(req,"{\"front\":{\"contactWidthMm\":0}}");
    let point=vt_analysis(path,j_encode(req),0);
    vt_near(point,"state/wheels/FL/aligningMomentNm",0,1);
    vt_near(point,"state/crankDeg",32000000,1500);
    tc_update(req,"{\"front\":{},\"friction\":0,\"stepUs\":125}");
    let ice=vt_analysis(path,j_encode(req),0);
    vt_near(ice,"summary/FL/maxAbsAligningMomentNm",0,1);
    ft_gt(vt_num(ice,"summary/FL/maxSteerStopNm"),400000000,"wheel inertia loads compliant stop");
    ft_gt(vt_num(ice,"summary/FL/maxAbsSteerDeg"),32000000,"stop deflects");
    ft_lt(vt_num(ice,"summary/FL/maxAbsSteerDeg"),32600000,"stop arrests overshoot");
    vt_near(ice,"maxTieRodErrorMm",0,1);
    vt_near(ice,"state/energy/balanceErrorJ",0,600);
    // 0.15 of the full chord 2*sqrt((.3+3432.3275/210000)^2-.3^2).
    let forward=vt_analysis(path,"{\"durationMs\":100,\"speedKmh\":36}",0);
    let reverse=vt_analysis(path,"{\"durationMs\":100,\"speedKmh\":-36}",0);
    vt_near(forward,"state/wheels/FL/linearTrailMm",30110481,1);
    vt_near(reverse,"state/wheels/FL/linearTrailMm",-30110481,1);
    vt_near(forward,"state/wheels/FL/aligningMomentNm",0,1);
    vt_near(reverse,"state/wheels/FL/aligningMomentNm",0,1);
    return 0;
}

fn test_tubular_bar_symmetric_and_differential_modes() {
    let path=vc_fixture(1,0);
    let heave=vt_analysis(path,"{\"durationMs\":100,\"inputs\":[{\"timeMs\":0,\"postsMm\":[6,6,6,6]}]}",0);
    tc_fields(heave,"{\"degreesOfFreedom\":19,\"stabilizerOverCenter\":false}");
    ft_gt(vt_num(heave,"state/wheels/RL/barAngleDeg"),500000,"levers rotate in heave");
    vt_near(heave,"summary/RL/maxBarTwistDeg",0,1);
    vt_near(heave,"summary/FL/maxShaftTorqueNm",0,1);
    let req=tc_json("{\"durationMs\":100,\"inputs\":[{\"timeMs\":0,\"postsMm\":[0,0,8,-8]}]}");
    let r=vt_analysis(path,j_encode(req),0);
    let rear=tc_get(r,"summary/RL");let left=tc_get(r,"state/wheels/RL");let right=tc_get(r,"state/wheels/RR");
    // k = G pi (Do^4 - Di^4) / (32 L), shear = T Do / (2 J).
    vt_near(rear,"shaftRateNmPerRad",911480749,1);
    let twist=vt_num(left,"barAngleDeg")-vt_num(right,"barAngleDeg");
    vt_near(left,"barTwistDeg",twist,2);
    vt_near(left,"shaftTorqueNm",twist*15908340/1000000,50);
    vt_near(right,"shaftTorqueNm",-vt_num(left,"shaftTorqueNm"),1);
    vt_near(rear,"nominalPeakShearMPa",vt_num(rear,"maxShaftTorqueNm")*731410584/1000000000,3);
    ft_gt(vt_num(r,"state/energy/stabilizerLossJ"),100000,"link and shaft damping");
    vt_near(r,"state/energy/balanceErrorJ",0,10);
    tc_update(req,"{\"inputs\":[{\"timeMs\":0,\"postsMm\":[0,0,-8,8]}]}");
    let mirror=vt_analysis(path,j_encode(req),0);
    vt_near(mirror,"state/wheels/RR/barAngleDeg",vt_num(left,"barAngleDeg"),1);
    vt_near(mirror,"state/wheels/RR/linkForceN",vt_num(left,"linkForceN"),1);
    vt_near(mirror,"state/rollDeg",-vt_num(r,"state/rollDeg"),1);
    tc_update(req,"{\"rear\":{\"stabilizer\":{\"stiffnessNmPerRad\":0}}}");
    let free=vt_analysis(path,j_encode(req),0);
    vt_near(free,"summary/RL/maxShaftTorqueNm",0,1);
    vt_near(free,"summary/RL/geometricShaftRateNmPerRad",911480749,1);
    ft_gt(cg_abs(vt_num(free,"state/wheels/RL/barAngleDeg")),2000000,"removing twist stiffness releases the lever");
    return 0;
}

fn test_lever_impact_release_and_nonpenetration() {
    let path=vc_fixture(1,1);
    let req=tc_json("{\"durationMs\":600,\"sampleMs\":5,\"inputs\":[{\"timeMs\":0,\"postsMm\":[0,0,-28,-28]}]}");
    let r=vt_analysis(path,j_encode(req),0);
    tc_fields(r,"{\"subframeContact\":true,\"stabilizerOverCenter\":false}");
    let left=tc_get(r,"summary/RL");let right=tc_get(r,"summary/RR");
    // Contact root 13 - 10 cos(theta) + 100 sin(theta) = 0 (mm).
    vt_near(left,"leverLimitDeg",-1721719,1);
    vt_near(left,"minSubframeGapMm",0,1);
    vt_near(left,"firstImpactMs",10424000,50);
    vt_near(right,"firstImpactMs",vt_num(left,"firstImpactMs"),1);
    vt_near(right,"subframeImpulseNs",vt_num(left,"subframeImpulseNs"),1);
    tc_fields(left,"{\"subframeImpacts\":2}");
    ft_gt(vt_num(left,"subframeImpulseNs"),700000,"nonzero compressive impulse");
    ft_gt(vt_num(r,"state/energy/impactLossJ"),300000,"inelastic loss included");
    vt_near(r,"state/energy/balanceErrorJ",0,400);
    let sample=pc_first(j_get(r,"samples"));let held=0;let opened=0;
    while sample {
        let w=tc_get(sample,"wheels/RL");
        let force=vt_num(w,"subframeForceN");let gap=vt_num(w,"subframeGapMm");
        ft_ge(gap,0,"arm stays above support");
        ft_ge(force,0,"no adhesion");
        if force {
            ft_eq(gap,0,"only closed contact transmits force");
            vt_near(w,"barAngleDeg",-1721719,1);vt_near(w,"barRateRadPerSec",0,1);
            held=1;
        }else if held && gap>1000000 {opened=1;}
        sample=load64(sample+24);
    }
    ft_ok(held && opened,"lever held and then separated");
    tc_update(req,"{\"stepUs\":125,\"sampleMs\":0}");
    let fine=vt_analysis(path,j_encode(req),0);
    vt_near(fine,"summary/RL/firstImpactMs",vt_num(left,"firstImpactMs"),50);
    vt_near(fine,"summary/RL/subframeImpulseNs",vt_num(left,"subframeImpulseNs"),20);
    vt_near(fine,"state/energy/impactLossJ",vt_num(r,"state/energy/impactLossJ"),20);
    vt_near(fine,"state/energy/balanceErrorJ",0,40);
    tc_update(req,"{\"stepUs\":500,\"inputs\":[{\"timeMs\":0,\"postsMm\":[0,0,-28,0]}]}");
    let one=vt_analysis(path,j_encode(req),0);
    tc_fields(tc_get(one,"summary/RL"),"{\"subframeImpacts\":2}");
    tc_fields(tc_get(one,"summary/RR"),"{\"subframeImpacts\":0,\"subframeImpulseNs\":0}");
    vt_near(one,"state/energy/balanceErrorJ",0,100);
    return 0;
}

fn test_compliance_parameter_validation_and_resolution() {
    let path=vc_fixture(1,1);
    let r=vt_analysis(path,"{\"durationMs\":10,\"stepUs\":1000,\"rear\":{\"stabilizer\":{\"leverInertiaKgM2\":0.001}}}",0);
    tc_fields(r,"{\"requestedStepUs\":1000,\"stepUs\":250,\"steps\":40}");
    vt_error(path,"{\"rear\":{\"stabilizer\":{\"leverInertiaKgM2\":0.00001}}}","below 125");
    vt_error(path,"{\"rear\":{\"stabilizer\":{\"subframe\":{\"vertexXZmm\":[-100,-10],\"topZmm\":175}}}}","intercept");
    vt_error(path,"{\"rear\":{\"stabilizer\":{\"innerDiameterMm\":20}}}","exceed bore");
    vt_error(path,"{\"front\":{\"antiRollNPerMm\":120}}","equivalent");
    vt_error(path,"{\"steering\":{\"inertiaKgM2\":0}}","inertia");
    vt_error(path,"{\"steering\":{\"model\":\"rack\"}}","prescribed");
    vt_error(path,"{\"front\":{\"transverseInertiaKgM2\":0.6}}","half");
    vt_error(path,"{\"front\":{\"contactWidthMm\":0,\"trailFraction\":0.12}}","contactWidthMm");
    vt_error(path,"{\"rear\":{\"trailFraction\":0.3}}","trailFraction");
    vt_error(path,"{\"front\":{\"stabilizer\":{\"wishbone\":{}}}}","two edge endpoints");
    vt_error(path,"{\"rear\":{\"stabilizer\":{\"wishbone\":{}}}}","front axle");
    vt_error(vt_fixture(),"{\"front\":{\"stabilizer\":{\"model\":\"torsion\"}}}","stabilizer geometry");
    return 0;
}

fn test_touchdown_inside_a_single_integration_step() {
    // Drop every post 16.36 mm. Free gap = .01636 - 350*g/210000 m.
    // After leaving the road the wheel falls by g*t²/2 plus the spring
    // release term (300/350)*(300*g/32000)*(1-cos(w*t)), where
    // w² = 32000*(1/300+1/50). Solve for the gap at t = 0.673815626 ms.
    // At 16 micrometres of motion the arm curvature is negligible.
    let req=tc_json("{\"durationMs\":20,\"stepUs\":1000,\"sampleMs\":20,\"inputs\":[{\"timeMs\":0,\"postsMm\":[-16.36,-16.36,-16.36,-16.36]}],\"front\":{\"compressionNsPerM\":0,\"reboundNsPerM\":0},\"rear\":{\"compressionNsPerM\":0,\"reboundNsPerM\":0},\"friction\":0}");
    let r=vt_run(j_encode(req));
    tc_fields(r,"{\"contacts\":4,\"steps\":20}");
    vt_near(r,"summary/FL/airborneIntervalsMs/0/0",0,1);
    vt_near(r,"summary/FL/airborneIntervalsMs/0/1",673816,1);
    vt_near(r,"summary/RR/airborneMs",673816,1);
    vt_near(r,"state/energy/balanceErrorJ",0,3);
    tc_update(req,"{\"stepUs\":125,\"sampleMs\":0}");
    let fine=vt_run(j_encode(req));
    vt_near(fine,"summary/FL/airborneMs",vt_num(r,"summary/FL/airborneMs"),1);
    return 0;
}

fn test_frame_datum_is_body_fixed_and_follows_the_assembly() {
    let path=vc_fixture(1,1);
    let req="{\"durationMs\":0,\"rear\":{\"stabilizer\":{\"subframe\":{\"frameId\":\"inst-chassis\",\"frameTopLocalMm\":[-1100,0,-333],\"vertexXZmm\":[-100,-10],\"topZmm\":167}}}}";
    tc_fields(vt_analysis(path,req,0),"{\"anchorsChecked\":5,\"maxAnchorErrorMm\":0}");
    let doc=tc_load(path);
    tc_update(tc_get(doc,"items/2/data/instances/0/transform/translation"),"{\"z\":501}");
    vt_error(tc_write(tc_path("shifted-frame.pcad"),j_encode(doc)),req,"hardpoint");
    vt_error(path,"{\"rear\":{\"stabilizer\":{\"subframe\":{\"frameId\":\"wheel-RL\",\"frameTopLocalMm\":[100,-750,-133],\"vertexXZmm\":[-100,-10],\"topZmm\":167}}}}","body-fixed");
    return 0;
}

fn test_brake_lock_is_relative_to_the_caliper_and_passive() {
    // At 3 m/s each wheel starts at 10 rad/s. With no traction, equal
    // and opposite shaft torques cancel the chassis pitch reaction.
    // 150 Nm / 1.5 kg m² gives an exact stop after 0.1 s and 0.5 rad.
    let req=tc_json("{\"speedKmh\":10.8,\"durationMs\":140,\"brakeModel\":\"locking\",\"brakeFrontFraction\":1,\"friction\":0,\"sampleMs\":1,\"inputs\":[{\"timeMs\":0,\"driveNm\":300,\"brakeNm\":300}]}");
    let r=vt_run(j_encode(req));
    tc_fields(r,"{\"brakeModel\":\"locking\"}");
    tc_fields(tc_get(r,"samples/99/wheels/FL"),"{\"brakeHolding\":false,\"brakeNm\":150,\"brakeCapacityNm\":150}");
    vt_near(r,"samples/99/wheels/FL/bearingRadPerSec",100000,1);
    tc_fields(tc_get(r,"samples/100/wheels/FL"),"{\"brakeHolding\":true,\"angleRad\":0.5,\"bearingRadPerSec\":0}");
    vt_near(r,"samples/100/wheels/RR/spinRadPerSec",20000000,1);
    vt_near(r,"samples/100/energy/driveJ",450000000,1);
    vt_near(r,"samples/100/energy/brakeLossJ",150000000,1);
    vt_near(r,"summary/FR/firstBrakeHoldMs",100000000,1);
    vt_near(r,"summary/FL/brakeHoldMs",40000000,1);
    // Motor torque now pitches the body. The locked disc follows the
    // caliper and retains its bearing angle despite nonzero absolute spin.
    tc_fields(tc_get(r,"state/wheels/FL"),"{\"brakeHolding\":true,\"bearingRadPerSec\":0,\"angleRad\":0.5}");
    ft_lt(vt_num(r,"state/wheels/FL/spinRadPerSec"),-5000,"rotor follows pitch");
    vt_near(r,"state/energy/brakeLossJ",150000000,1);
    vt_near(r,"state/energy/balanceErrorJ",0,3);
    tc_update(req,"{\"speedKmh\":-10.83,\"inputs\":[{\"timeMs\":0,\"driveNm\":-300,\"brakeNm\":300}]}");
    let reverse=vt_run(j_encode(req));
    vt_near(reverse,"samples/99/wheels/FR/brakeNm",-150000000,1);
    vt_near(reverse,"summary/FR/firstBrakeHoldMs",100277778,1);
    vt_near(reverse,"state/wheels/FR/angleRad",-502782,1);
    vt_near(reverse,"state/energy/brakeLossJ",150834491,2);
    vt_near(reverse,"state/energy/balanceErrorJ",0,3);
    return 0;
}
fn test_split_friction_is_sampled_across_each_contact_patch() {
    let path=vc_fixture(0,0);
    // The boundary cuts the two left tires at their centreline. Two of
    // the four Gauss points on each are dry, two on the slick side.
    let req=tc_json("{\"durationMs\":0,\"splitFriction\":{\"left\":0.1,\"right\":0.9,\"centerYmm\":750,\"transitionMm\":20}}");
    let r=vt_analysis(path,j_encode(req),0);
    vt_near(r,"state/wheels/FL/friction",500000,1);
    vt_near(r,"state/wheels/RL/friction",500000,1);
    vt_near(r,"state/wheels/FR/friction",900000,1);
    tc_update(req,"{\"friction\":0.45}");
    vt_error(path,j_encode(req),"splitFriction");
    tc_update(req,"{\"splitFriction\":false}");
    let flat=vt_analysis(path,j_encode(req),0);
    vt_near(flat,"state/wheels/FL/friction",450000,1);
    vt_near(flat,"state/wheels/RR/friction",450000,1);
    vt_error(path,"{\"splitFriction\":{\"left\":0.3,\"right\":0.9,\"centerYmm\":0,\"transitionMm\":0}}","transitionMm");
    vt_error(path,"{\"brakeModel\":\"stuck\"}","brakeModel");
    return 0;
}

fn vc_moving_links() {
    let source=tc_load(vc_fixture(1,1));
    let def="{\"dropLink\":{\"massKg\":1,\"centerFromEyeMm\":[0,0,60],\"inertiaTensorKgM2\":[0.0013,0.0013,0.0002,0,0,0]}}";
    tc_update(tc_get(source,"items/2/data/vehicleDynamics/front/stabilizer"),def);
    tc_update(tc_get(source,"items/2/data/vehicleDynamics/rear/stabilizer"),def);
    return tc_write(tc_path("moving-links.pcad"),j_encode(source));
}

fn test_drop_link_weight_trim_and_reflected_inertia() {
    let path=vc_moving_links();
    let r=vt_analysis(path,"{\"durationMs\":600,\"friction\":0}",0);
    // Each 1 kg vertical link hangs on a 100 mm lever. At trim its
    // motion for a unit lever rate is pure translation at 0.1 m/s.
    // 0.01 kg m² bare inertia + m r² = 0.02 kg m². Its weight is
    // carried through the seat, reducing the spring preload by 1 g.
    tc_fields(r,"{\"degreesOfFreedom\":19,\"massKg\":1400}");
    let w=pc_first(tc_get(r,"state/wheels"));
    while w {
        vt_near(w,"effectiveLeverInertiaKgM2",20000,1);
        vt_near(w,"linkForceN",9806650,1);
        vt_near(w,"linkDeflectionMm",19613,1);
        vt_near(w,"linkCenterWorldM/2",240000,1);
        vt_near(w,"linkVelocityMps/2",0,1);
        vt_near(w,"barAngleDeg",0,1);
        vt_near(w,"springN",2932188350,1);
        vt_near(w,"loadN",3432327500,1);
        w=load64(w+24);
    }
    vt_near(r,"state/energy/balanceErrorJ",0,1);
    let load=vt_analysis(path,"{\"durationMs\":450,\"payloadKg\":250,\"payloadXmm\":-380,\"friction\":0}",0);
    tc_fields(load,"{\"massKg\":1650}");
    vt_near(load,"state/energy/balanceErrorJ",0,3);
    ft_lt(vt_num(load,"state/wheels/RL/effectiveLeverInertiaKgM2"),19900,"link rotation changes the inertia seen at the pivot");
    let bare=vt_analysis(path,"{\"durationMs\":1,\"front\":{\"stabilizer\":{\"dropLink\":false}}}",0);
    vt_near(bare,"state/wheels/FL/effectiveLeverInertiaKgM2",10000,1);
    vt_near(bare,"state/wheels/FL/linkForceN",0,1);
    vt_near(bare,"state/wheels/RL/linkForceN",9806650,1);
    return 0;
}

fn test_drop_link_moving_impact_energy_and_velocity() {
    let path=vc_moving_links();
    let req=tc_json("{\"durationMs\":350,\"friction\":0,\"sampleMs\":1,\"inputs\":[{\"timeMs\":0,\"postsMm\":[13,-5,-28,0]}]}");
    let r=vt_analysis(path,j_encode(req),0);
    let rear=tc_get(r,"summary/RL");
    tc_fields(rear,"{\"subframeImpacts\":1}");
    vt_near(rear,"firstImpactMs",11338500,200);
    vt_near(rear,"subframeImpulseNs",1013000,500);
    let hit=tc_get(rear,"subframeEvents/0");
    vt_near(r,"state/energy/impactLossJ",vt_num(hit,"closingMps")*vt_num(hit,"impulseNs")/2000000,2);
    vt_near(r,"state/energy/balanceErrorJ",0,20);
    // Independent central difference of centre position, away from
    // impacts. Output precision is one micrometre for position.
    let x0=vt_num(r,"samples/249/wheels/FL/linkCenterWorldM/2");
    let x1=vt_num(r,"samples/251/wheels/FL/linkCenterWorldM/2");
    vt_near(r,"samples/250/wheels/FL/linkVelocityMps/2",(x1-x0)*500,550);
    tc_update(req,"{\"stepUs\":125,\"sampleMs\":0}");
    let fine=vt_analysis(path,j_encode(req),0);
    vt_near(fine,"summary/RL/firstImpactMs",vt_num(rear,"firstImpactMs"),50);
    vt_near(fine,"summary/RL/subframeImpulseNs",vt_num(rear,"subframeImpulseNs"),10);
    vt_near(fine,"state/energy/balanceErrorJ",0,2);
    return 0;
}

fn test_drop_link_requires_physical_inertias() {
    let path=vc_moving_links();
    vt_error(path,"{\"front\":{\"stabilizer\":{\"dropLink\":{\"massKg\":0}}}}","massKg");
    vt_error(path,"{\"rear\":{\"stabilizer\":{\"dropLink\":{\"massKg\":1,\"centerFromEyeMm\":[0,0,60],\"inertiaTensorKgM2\":[1,1,1,0.6,0,0]}}}}","inertiaTensor");
    vt_error(path,"{\"front\":{\"stabilizer\":{\"dropLink\":{\"massKg\":1,\"centerFromEyeMm\":[0,0,60],\"inertiaTensorKgM2\":[1,2,4,0,0,0]}}}}","inertiaTensor");
    vt_error(path,"{\"inertiaKgM2\":[1,1,1]}","sprung inertia");
    return 0;
}
