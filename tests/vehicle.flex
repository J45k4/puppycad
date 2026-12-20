// Independent full-vehicle regression cases on a synthetic 2.4 m chassis.
// The fixture has 4 x 50 kg unsprung masses, 1200 kg sprung, 1:1 motion
// ratios at trim and no rolling resistance or aero drag. No private data.
import "support/vehicle.flex";
fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn test_static_force_balance_and_coasting() {
    let r=vt_run("{\"durationMs\":1100,\"sampleMs\":100}");
    tc_fields(r,"{\"massKg\":1400,\"gravityMps2\":9.80665,\"contacts\":4,\"maxAbsRollDeg\":0,\"maxAbsPitchDeg\":0,\"maxAbsVerticalMps2\":0,\"steps\":2200,\"withinTravelLimits\":true,\"articulatedInstances\":4}");
    ft_eq(cg_j_count(j_get(r,"samples")),12,"initial and final samples included");
    let g=load64(tc_get(r,"state/wheels")+16);let n=0;
    while g {
        tc_fields(g,"{\"contact\":true,\"travelMm\":0,\"strokeMm\":0,\"springN\":2941.995,\"loadN\":3432.3275,\"damperN\":0,\"motionRatio\":1}");
        n=n+1;g=load64(g+24);
    }
    ft_eq(n,4,"four wheels at nominal trim");
    let coast=vt_run("{\"speedKmh\":36,\"durationMs\":750,\"includePoses\":true}");
    tc_fields(j_get(coast,"state"),"{\"xM\":7.5,\"speedKmh\":36,\"yM\":0,\"heaveMm\":0}");
    vt_near(coast,"state/wheels/FR/spinRadPerSec",33333333,1);
    vt_near(coast,"state/wheels/FL/angleRad",25000000,1);
    vt_near(coast,"state/wheels/RL/slip",0,1);
    // CLI pose coordinates are in road axes, even for an orbit-following viewer.
    vt_near(coast,"instances/1/posMm/x",8700000000,1);
    return 0;
}

fn test_small_signal_transient_against_linear_quarter_car() {
    // At small amplitude all four posts moving together decouple heave.
    // Reference y = [zs, zu, vs, vu], K=32000, C=2100, Kt=210000, Ct=100.
    // 300*as=K(zu-zs)+C(vu-vs), 50*au=Kt(.001-zu)-Ct*vu-300*as.
    // Independent matrix-exponential solution from zero initial conditions,
    // with poles -22.770587 +/-64.003834i and -2.729413 +/-9.467062i.
    let r=vt_run("{\"durationMs\":1000,\"sampleMs\":10,\"inputs\":[{\"timeMs\":0,\"postsMm\":[1,1,1,1]}]}");
    vt_near(r,"samples/0/wheels/FL/jounceAccelMps2",4200000,2);
    vt_near(r,"samples/1/heaveMm",4398,10);
    vt_near(r,"samples/3/wheels/FL/travelMm",844758,50);
    vt_near(r,"samples/10/heaveMm",720831,10);
    vt_near(r,"samples/10/wheels/FL/loadN",3446497780,10000);
    vt_near(r,"samples/30/heaveMm",1492695,12);
    vt_near(r,"samples/30/wheels/FL/travelMm",-434204,50);
    vt_near(r,"samples/55/heaveMm",825596,10);
    vt_near(r,"samples/100/heaveMm",1069138,10);
    return 0;
}

fn test_payload_settles_without_retrimming() {
    // Frictionless pads let the hubs move inward freely as the arms swing.
    let r=vt_run("{\"durationMs\":5000,\"payloadKg\":200,\"friction\":0,\"sampleMs\":500}");
    tc_fields(r,"{\"massKg\":1600,\"sprungMassKg\":1400,\"sprungPayloadKg\":200}");
    vt_near(r,"samples/0/wheels/RL/loadN",3432327500,1);
    // Each corner carries another 50 kg. The spring and tire act in series.
    let deflection=490332500/32+490332500/210;
    vt_near(r,"state/heaveMm",-deflection,30000);
    vt_near(r,"state/verticalMps",0,5);
    let total=2*(vt_num(r,"state/wheels/FL/loadN")+vt_num(r,"state/wheels/RL/loadN"));
    ft_lt(cg_abs(total-15690640000),30000,"settled loads balance added weight");
    let held=vt_run("{\"durationMs\":5000,\"payloadKg\":200}");
    vt_near(held,"state/sideSpeedMps",0,2);
    ft_gt(vt_num(held,"state/wheels/FL/lateralN"),100000000,"tread can hold lateral force at rest");
    vt_near(held,"state/wheels/FR/lateralN",-vt_num(held,"state/wheels/FL/lateralN"),5);
    ft_gt(vt_num(held,"state/heaveMm"),vt_num(r,"state/heaveMm")+100000,"tire scrub resists jounce");
    let rear=vt_run("{\"payloadKg\":200,\"payloadXmm\":-600,\"durationMs\":3500}");
    ft_gt(vt_num(rear,"state/wheels/RL/loadN"),vt_num(rear,"state/wheels/FL/loadN")+450000000,"rearward load distribution");
    vt_near(rear,"sprungCgMm/0",-85714286,1);
    vt_near(rear,"inertiaKgM2/1",1861714286,1);
    return 0;
}

fn test_free_flight_conserves_vertical_momentum_and_has_no_grip() {
    let r=vt_run("{\"durationMs\":10,\"inputs\":[{\"timeMs\":0,\"driveNm\":900,\"postsMm\":[-100,-100,-100,-100]}]}");
    tc_fields(r,"{\"contacts\":0}");
    let w=load64(tc_get(r,"state/wheels")+16);
    let momentum=1200*vt_num(r,"state/verticalMps");
    while w {
        tc_fields(w,"{\"contact\":false,\"loadN\":0,\"longitudinalN\":0,\"lateralN\":0}");
        momentum=momentum+50*vt_num(w,"hubVelocityMps/2");w=load64(w+24);
    }
    ft_lt(cg_abs(momentum+137293100),1000,"sum m*v = -1400*g*0.010, despite spring extension");
    vt_near(r,"summary/RL/airborneMs",10000000,1);
    ft_gt(vt_num(r,"state/wheels/RL/spinRadPerSec"),2000000,"unloaded powered wheel can spin");
    return 0;
}

fn test_road_delay_symmetry_and_step_convergence() {
    let run=vt_run("{\"study\":\"Bump\",\"sampleMs\":10}");
    let samples=j_get(run,"samples");
    // 10 m/s over a 2.4 m wheelbase, referenced to front-wheel trim.
    ft_eq(vt_first_road(samples,"FL"),210,"front reaches cosine strip first");
    ft_eq(vt_first_road(samples,"RL")-vt_first_road(samples,"FL"),240,"wheelbase delay");
    vt_near(run,"maxAbsRollDeg",0,2);vt_near(run,"state/yawDeg",0,2);
    vt_near(run,"maxTieRodErrorMm",0,1);
    ft_gt(vt_num(run,"summary/FL/maxTravelMm"),10000000,"actual wheel travel");
    let refined=vt_run("{\"study\":\"test-bump\",\"stepUs\":250}");
    ft_eq(j_integer(refined,"steps"),5600,"250 us step count");
    vt_near(refined,"summary/FL/maxTravelMm",vt_num(run,"summary/FL/maxTravelMm"),2000);
    vt_near(refined,"maxAbsPitchDeg",vt_num(run,"maxAbsPitchDeg"),500);
    let sparse=vt_run("{\"study\":\"Bump\",\"sampleMs\":333}");
    tc_expect(j_get(run,"state"),j_get(sparse,"state"),"sample cadence cannot change the path");
    tc_expect(j_get(run,"summary"),j_get(sparse,"summary"),"peaks are recorded at solver cadence");
    return 0;
}

fn test_post_transfer_and_damper_energy() {
    let r=vt_run("{\"study\":\"Bench\",\"sampleMs\":20,\"front\":{\"damperCurve\":[[-2,-4200],[0,0],[2,4200]]}}");
    let fixed=vt_run("{\"study\":\"Bench\"}");
    vt_near(r,"maxAbsRollDeg",vt_num(fixed,"maxAbsRollDeg"),5);
    ft_gt(vt_num(r,"maxAbsRollDeg"),400000,"single post rolls body");
    let samples=pc_first(j_get(r,"samples"));let compression=0;let rebound=0;
    while samples {
        let l=tc_get(samples,"wheels/FL");let right=tc_get(samples,"wheels/FR");
        let speed=tc_num(j_get(l,"damperSpeedMps"));let force=tc_num(j_get(l,"damperN"));
        if speed>1000 {compression=1;ft_gt(force,0,"compression resists motion");}
        if speed< -1000 {rebound=1;ft_lt(force,0,"rebound resists motion");}
        ft_le(cg_abs(force-speed*2100),1100,"linear damper table interpolation");
        ft_le(cg_abs(tc_num(j_get(l,"antiRollN"))+tc_num(j_get(right,"antiRollN"))),1,"bar action and reaction");
        samples=load64(samples+24);
    }
    ft_ok(compression && rebound,"both directions tested");
    let open=vt_run("{\"study\":\"Bench\",\"durationMs\":260,\"front\":{\"antiRollNPerMm\":0}}");
    vt_near(open,"state/wheels/FL/antiRollN",0,1);
    ft_gt(vt_num(r,"samples/13/wheels/FL/antiRollN"),100000000,"bar couples opposite side");
    return 0;
}

fn test_steering_braking_grip_and_drive() {
    let brake=vt_run("{\"speedKmh\":40,\"durationMs\":3000,\"sampleMs\":50,\"inputs\":[{\"timeMs\":350,\"brakeNm\":2100}]}");
    ft_gt(vt_num(brake,"samples/17/wheels/FL/loadN"),vt_num(brake,"samples/17/wheels/RL/loadN"),"braking moves load forward");
    ft_lt(cg_abs(vt_num(brake,"state/speedKmh")),100000,"braking approaches rest without reversing");
    ft_gt(vt_num(brake,"state/energy/brakeLossJ"),80000000000,"brakes dissipate the initial kinetic energy");
    vt_near(brake,"state/energy/balanceErrorJ",0,100);
    let drive=vt_run("{\"durationMs\":1800,\"inputs\":[{\"timeMs\":320,\"driveNm\":1200}]}");
    ft_gt(vt_num(drive,"state/speedKmh"),10000000,"rear drive accelerates the car");
    vt_near(drive,"state/wheels/FL/driveNm",0,1);vt_near(drive,"state/wheels/RL/driveNm",600000000,1);
    ft_gt(vt_num(drive,"state/wheels/FL/spinRadPerSec"),10000000,"front freewheel follows the road");
    ft_gt(vt_num(drive,"state/energy/driveJ"),1000000000,"motor does positive work");
    vt_near(drive,"state/energy/balanceErrorJ",0,100);
    let turn=vt_run("{\"speedKmh\":48,\"inputs\":[{\"timeMs\":400,\"steerDeg\":3}]}");
    ft_gt(vt_num(turn,"state/yawDeg"),5000000,"steering generates yaw");
    ft_gt(vt_num(turn,"state/wheels/FR/loadN"),vt_num(turn,"state/wheels/FL/loadN"),"left turn loads right side");
    vt_near(turn,"state/energy/balanceErrorJ",0,100);
    let slip=vt_run("{\"speedKmh\":42,\"sampleMs\":25,\"friction\":0.35,\"inputs\":[{\"timeMs\":300,\"steerDeg\":5,\"brakeNm\":2600}]}");
    let sample=pc_first(j_get(slip,"samples"));let saturated=0;
    while sample {
        let w=load64(j_get(sample,"wheels")+16);
        while w {
            let fx=tc_num(j_get(w,"longitudinalN"))/1000;let fy=tc_num(j_get(w,"lateralN"))/1000;
            let grip=tc_num(j_get(w,"loadN"))*35/100000;
            ft_le(fx*fx+fy*fy,(grip+2)*(grip+2),"combined tire force stays in the friction circle");
            if grip>100 && fx*fx+fy*fy>grip*grip*95/100 {saturated=1;}
            w=load64(w+24);
        }
        sample=load64(sample+24);
    }
    ft_ok(saturated,"combined braking and steering exercised saturation");
    return 0;
}

fn test_engagement_limits_and_malformed_inputs() {
    let r=vt_run("{\"durationMs\":900,\"inputs\":[{\"timeMs\":120,\"postsMm\":[90,0,0,0]}],\"front\":{\"compressionLimitMm\":25,\"bumpGapMm\":12}}");
    tc_fields(r,"{\"withinTravelLimits\":false}");
    ft_gt(vt_num(r,"summary/FL/maxStopN"),1000000000,"stop generates force");
    ft_lt(vt_num(r,"summary/FL/compressionMarginMm"),0,"limit violation is reported even after rebound");
    vt_error(tc_arm,"{}","requires an assembly");
    let no_profile=tc_load(vt_fixture());tc_drop(tc_get(no_profile,"items/2/data"),"vehicleDynamics");
    vt_error(tc_write(tc_path("unprofiled.pcad"),j_encode(no_profile)),"{}","vehicleDynamics");
    vt_error(vt_fixture(),"{\"study\":\"absent\"}","Unknown vehicle study");
    vt_error(vt_fixture(),"{\"stepUs\":200}","stepUs");
    vt_error(vt_fixture(),"{\"durationMs\":601,\"sampleMs\":1}","601");
    vt_error(vt_fixture(),"{\"front\":{\"springNPerMm\":-10}}","springNPerMm");
    vt_error(vt_fixture(),"{\"rear\":{\"damperCurve\":[[-1,300],[0,0],[1,200]]}}","dissipate");
    vt_error(vt_fixture(),"{\"inputs\":[{\"timeMs\":100},{\"timeMs\":90}]}","increasing");
    vt_error(vt_fixture(),"{\"inputs\":[{\"timeMs\":0,\"postsMm\":[10,20]}]}","vector length");
    vt_error(vt_fixture(),"{\"inputs\":[{\"timeMs\":0,\"steerDeg\":70}]}","Steering input");
    vt_error(vt_fixture(),"{\"road\":[{\"startM\":1,\"lengthM\":1,\"heightMm\":10,\"wheels\":[\"FR\",\"FR\"]}]}","unique");
    let changed=tc_load(vt_fixture());
    tc_update(tc_get(changed,"items/2/data/instances/1/transform/translation"),"{\"z\":320}");
    vt_error(tc_write(tc_path("moved.pcad"),j_encode(changed)),"{}","hardpoint");
    tc_update(tc_get(changed,"items/2/data/vehicleDynamics/bindings/FL"),"{\"tire\":[\"bad-id\"]}");
    vt_error(tc_write(tc_path("missing.pcad"),j_encode(changed)),"{}","Missing vehicle instance");
    return 0;
}

fn test_override_validation_and_mesh_pairs() {
    vt_error(vt_fixture(),"{\"speedKph\":55}","speedKph");
    vt_error(vt_fixture(),"{\"front\":{\"tireNperMm\":212}}","tireNperMm");
    vt_error(vt_fixture(),"{\"includePoses\":\"false\"}","boolean");
    vt_error(vt_fixture(),"{\"inertiaKgM2\":[300,200,600]}","triangle");
    vt_error(vt_fixture(),"{\"contactModel\":\"stiff\"}","contactModel");
    vt_error(vt_fixture(),"{\"front\":{\"treadDampingNsPerM\":1}}","stepUs");
    vt_error(vt_fixture(),"{\"inputs\":[{\"timeMs\":0,\"steer\":12}]}","steer");
    vt_error(vt_fixture(),"{\"road\":[{\"wheel\":\"FL\"}]}","wheel");
    vt_error(vt_fixture(),"{\"front\":{\"damperCurve\":[[-1,-200],[0,0],[1,200]],\"compressionNsPerM\":500}}","replaces");
    vt_error(vt_fixture(),"{\"clearancePairs\":[[\"FL\",\"missing\"]]}","Unknown clearance");
    vt_error(vt_fixture(),"{\"clearancePairs\":[[\"FL\",\"wheel-FL\"]]}","different clearance");
    let r=vt_run("{\"clearancePairs\":[[\"FL\",\"wheel-FR\"]],\"durationMs\":600}");
    tc_fields(tc_get(r,"sampledClearances/0"),"{\"nominalTireEnvelope\":true,\"samples\":1,\"overlapSamples\":0,\"minGapTimeMs\":600}");
    tc_fields(tc_get(r,"state/clearances/0"),"{\"overlap\":false}");
    vt_near(r,"state/clearances/0/gapMm",vt_num(r,"sampledClearances/0/minGapMm"),0);
    ft_ok(!j_get(r,"samples"),"end-only mesh query has no history");
    ft_ok(!tc_get(vt_run("{\"durationMs\":0}"),"state/clearances"),"no invented gap without mesh query");
    return 0;
}

fn test_tire_envelope_across_disjoint_contacts() {
    // At trim the unloaded radius is 0.3 + 3432.3275/210000 m. Centre a
    // 40 mm deep, 80 mm wide raised-cosine depression under the front wheel.
    // Reference from 4 million uniform midpoints over [-R,R] integrating
    // max(0, road(x) - .3 + sqrt(R*R-x*x)), then inverting the circular
    // segment area by bisection. The two edges still support the tread.
    let spec=tc_json("{\"durationMs\":0,\"road\":[{\"startM\":-0.04,\"lengthM\":0.08,\"heightMm\":-40,\"wheels\":[\"FL\"]}]}");
    let r=vt_run(j_encode(spec));
    tc_fields(r,"{\"contactModel\":\"envelope\",\"maxFootprintRegions\":2,\"contacts\":4}");
    let w=tc_get(r,"state/wheels/FL");
    tc_fields(w,"{\"roadMm\":-40,\"footprintRegions\":2}");
    vt_near(w,"footprintMm",154978395,300);
    vt_near(w,"deflectionMm",11347515,2);
    vt_near(w,"loadN",2199103780,4000);
    vt_near(r,"state/wheels/FR/loadN",3432327500,1);
    tc_update(spec,"{\"contactModel\":\"point\"}");
    let point=vt_run(j_encode(spec));
    tc_fields(point,"{\"contacts\":3,\"contactModel\":\"point\"}");
    vt_near(point,"state/wheels/FL/loadN",0,1);
    // Off-centre positive strip exercises both a nonzero normal tilt and
    // the integral truncated by the boundary of the footprint.
    let lip=vt_run("{\"durationMs\":0,\"road\":[{\"startM\":-0.016,\"lengthM\":0.13,\"heightMm\":25}]}");
    vt_near(lip,"state/wheels/FL/footprintMm",204680059,300);
    vt_near(lip,"state/wheels/FL/deflectionMm",23662895,2);
    vt_near(lip,"state/wheels/FL/loadN",4236243161,4000);
    // A long shallow strip has a provably single patch. Represent it as
    // two overlapping strips to force the general multi-patch search.
    let smooth=vt_run("{\"durationMs\":0,\"road\":[{\"startM\":-0.215,\"lengthM\":0.6,\"heightMm\":25}]}");
    let summed=vt_run("{\"durationMs\":0,\"road\":[{\"startM\":-0.215,\"lengthM\":0.6,\"heightMm\":15},{\"startM\":-0.215,\"lengthM\":0.6,\"heightMm\":10}]}");
    vt_near(smooth,"state/wheels/FL/deflectionMm",34794214,2);
    vt_near(smooth,"state/wheels/FL/loadN",6801960444,4000);
    vt_near(summed,"state/wheels/FL/loadN",vt_num(smooth,"state/wheels/FL/loadN"),5);
    return 0;
}

fn test_energy_conservation_and_dissipation() {
    // No friction or damping. Give all tires a 4 mm step at t=0, then hold
    // the posts still. Compare the independent kinetic and potential energy
    // calculation at every reported instant over several oscillations.
    let free=vt_run("{\"durationMs\":4000,\"sampleMs\":20,\"front\":{\"tireNsPerM\":0,\"compressionNsPerM\":0,\"reboundNsPerM\":0},\"rear\":{\"tireNsPerM\":0,\"compressionNsPerM\":0,\"reboundNsPerM\":0},\"friction\":0,\"inputs\":[{\"timeMs\":0,\"postsMm\":[4,4,4,4]}]}");
    let sample=pc_first(j_get(free,"samples"));let peak=0;
    while sample {
        let e=j_get(sample,"energy");
        ft_lt(cg_abs(tc_num(j_get(e,"mechanicalJ"))-tc_num(j_get(e,"initialJ"))),5,"mechanical energy conserved");
        let value=tc_num(j_get(e,"kineticJ"));if value>peak {peak=value;}
        sample=load64(sample+24);
    }
    ft_gt(peak,1000000,"nontrivial energy transfer");
    let held=vt_run("{\"durationMs\":4000,\"sampleMs\":50,\"inputs\":[{\"timeMs\":0,\"postsMm\":[4,4,4,4]}]}");
    let expected=4*210000*4*4/2;
    let e=tc_get(held,"state/energy");
    ft_lt(cg_abs(tc_num(j_get(e,"damperAndStopLossJ"))+tc_num(j_get(e,"tireLossJ"))-expected),25,"4 x 1/2 k dx squared lost");
    sample=pc_first(j_get(held,"samples"));let last=vt_num(held,"state/energy/initialJ");
    while sample {
        let next=tc_num(j_get(j_get(sample,"energy"),"mechanicalJ"));
        ft_le(next,last+2,"passive response never creates energy");
        last=next;sample=load64(sample+24);
    }
    let post=vt_run("{\"study\":\"Bench\"}");
    ft_gt(vt_num(post,"state/energy/postJ"),40000000,"moving posts supply work");
    vt_near(post,"state/energy/balanceErrorJ",0,10);
    let bump=vt_run("{\"study\":\"Bump\"}");
    vt_near(bump,"state/energy/balanceErrorJ",0,100);
    return 0;
}

fn test_stabilizer_stop_virtual_work_and_contact_intervals() {
    // At trim the link is sqrt(100² + 10²) mm long. Its eye can reach
    // 10 mm from a centre 100 mm below the arm seat. The linkage toggles
    // after 9.501 mm droop. Beyond it the seat cannot reach the rigid link.
    let doc=tc_load(vt_fixture());
    tc_update(tc_get(doc,"items/2/data/vehicleDynamics/rear"),"{\"barCenterMm\":[-1200,0,200],\"barEyeMm\":[-1190,600,200],\"linkTopMm\":[-1200,600,300],\"linkStopNPerMm\":4000,\"linkStopNsPerM\":0}");
    let file=tc_write(tc_path("link-stop.pcad"),j_encode(doc));
    let req=tc_json("{\"durationMs\":85,\"stepUs\":125,\"sampleMs\":1,\"friction\":0,\"inputs\":[{\"timeMs\":0,\"postsMm\":[-160,-160,-160,-160]}]}");
    let r=vt_analysis(file,j_encode(req),0);
    tc_fields(r,"{\"contacts\":0,\"stabilizerReachable\":false}");
    tc_fields(tc_get(r,"summary/RL"),"{\"airborneCount\":1,\"airborneMs\":85,\"airborneIntervalsMs\":[[0,85]]}");
    vt_near(r,"summary/RL/firstLinkLimitTravelMm",-9501000,110000);
    vt_near(r,"samples/19/wheels/RL/linkStopN",0,1);
    let wheel=tc_get(r,"samples/25/wheels/RL");
    // Distance from the seat to the bar axis as the arm rotates.
    let q=f64_div(f64_from_i64(vt_num(wheel,"travelMm")),f64_from_i64(1000000));
    let radius=f64_from_i64(300);
    let along=f64_sqrt(f64_sub(f64_from_i64(90000),f64_mul(q,q)));
    let x=f64_sub(radius,along);let z=f64_add(f64_from_i64(100),q);
    let distance=f64_sqrt(f64_add(f64_mul(x,x),f64_mul(z,z)));
    let gap=f64_sub(f64_add(distance,f64_from_i64(10)),f64_sqrt(f64_from_i64(10100)));
    let derivative=f64_div(f64_add(f64_div(f64_mul(x,q),along),z),distance);
    let axial=f64_mul(gap,f64_from_i64(4000000000));
    vt_near(wheel,"dropLinkErrorMm",f64_to_i64_round(f64_mul(gap,f64_from_i64(1000000))),2);
    vt_near(wheel,"linkStopN",f64_to_i64_round(axial),3000);
    vt_near(wheel,"linkReactionN",-f64_to_i64_round(f64_mul(axial,derivative)),3000);
    vt_near(r,"state/energy/balanceErrorJ",0,2000);
    ft_gt(vt_num(r,"summary/RL/minTravelMm"),-13000000,"stop opposes droop");
    tc_update(req,"{\"sampleMs\":0,\"rear\":{\"linkStopNPerMm\":0}}");
    let free=vt_analysis(file,j_encode(req),0);
    ft_lt(vt_num(free,"summary/RL/minTravelMm"),-60000000,"free arm falls farther");
    tc_expect(tc_get(free,"summary/RL/airborneIntervalsMs"),tc_get(r,"summary/RL/airborneIntervalsMs"),"contact log independent of cadence");
    vt_error(vt_fixture(),"{\"front\":{\"linkStopNPerMm\":800}}","stabilizer geometry");
    return 0;
}
