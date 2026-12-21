import "clearance.flex";
import "driver.flex";
import "steering-sweep.flex";
import "eps-report.flex";

fn veh_wheel_report(v,i) {
    let a=veh_axle(v,i);let g=veh_corner(v,i);let s=load64(v+VE_STATE);
    let o=j_object();
    veh_number(o,"roadMm",veh_mm(load64(g+VC_ROAD)));
    veh_number(o,"effectiveRoadMm",veh_mm(load64(g+VC_ROAD_PLANE)));
    veh_number(o,"footprintMm",veh_mm(load64(g+VC_PATCH_LENGTH)));
    cg_j_int(o,"footprintRegions",load64(g+VC_PATCH_COUNT));
    veh_number(o,"travelMm",veh_mm(load64(g+VC_DZ)));
    veh_number(o,"strokeMm",veh_mm(load64(g+VG_STROKE)));
    veh_number(o,"motionRatio",f64_div(load64(g+VC_MR),load64(g+VC_J+16)));
    veh_number(o,"damperSpeedMps",load64(g+VC_SPEED));
    veh_number(o,"springN",load64(g+VC_SPRING));
    veh_number(o,"springSeatGapMm",veh_mm(veh_coil_gap(a,load64(g+VG_STROKE))));
    if i<2 {
        veh_number(o,"steerRateDegPerSec",veh_deg(load64(g+VC_KNUCKLE_RATE)));
        veh_number(o,"steerStopNm",load64(g+VC_STOP_TORQUE));
        veh_number(o,"steerOvertravelDeg",veh_deg(load64(g+VC_STOP_OFFSET)));
        veh_number(o,"innerTieTiltDeg",veh_deg(load64(g+VC_TIE_INNER)));
        veh_number(o,"outerTieTiltDeg",veh_deg(load64(g+VC_TIE_OUTER)));
        veh_number(o,"ballJointTiltDeg",veh_deg(load64(g+VC_BALL_TILT)));
    }else {
        veh_number(o,"rearFootSwivelDeg",veh_deg(load64(g+VC_FOOT)));
        veh_number(o,"cvAngleDeg",veh_deg(load64(g+VC_CV_ANGLE)));
        veh_number(o,"cvExtensionMm",veh_mm(load64(g+VC_CV_PLUNGE)));
    }
    veh_number(o,"damperN",load64(g+VC_DAMPER));
    veh_number(o,"stopN",load64(g+VC_STOP));
    veh_number(o,"antiRollN",load64(g+VC_ARB));
    if load64(a+VA_HAS_BAR) {
        veh_number(o,"barAngleDeg",veh_deg(load64(g+VC_BAR_ANGLE)));
        veh_number(o,"dropLinkErrorMm",veh_mm(load64(g+VC_BAR_ERROR)));
        veh_number(o,"linkForceN",load64(g+VC_LINK_FORCE));
        if load64(a+VA_LEVER_I) {
            veh_number(o,"effectiveLeverInertiaKgM2",load64(g+VC_BAR_I));
            if load64(a+VA_DROP) {
                j_add(o,"linkCenterWorldM",puppy_mass_vec3_json(g+VC_DROP_POS));
                j_add(o,"linkVelocityMps",puppy_mass_vec3_json(g+VC_DROP_VEL));
                j_add(o,"linkAngularVelocityRadPerSec",puppy_mass_vec3_json(g+VC_DROP_W));
            }
            if load64(a+VA_WISH) {
                veh_number(o,"minLeverDeg",veh_deg(load64(g+VC_BOUND)));
                veh_number(o,"maxLeverDeg",veh_deg(load64(g+VC_UPPER)));
                veh_number(o,"wishboneForceN",load64(g+VC_PLANE_FORCE));
            }
            if load64(a+VA_MIN_LEVER) {
                veh_number(o,"subframeGapMm",veh_mm(load64(g+VC_PLANE_GAP)));
                veh_number(o,"subframeForceN",load64(g+VC_PLANE_FORCE));
            }
            veh_number(o,"linkDeflectionMm",veh_mm(load64(g+VC_LINK_STRETCH)));
            veh_number(o,"linkMomentArmMm",veh_mm(load64(g+VC_LINK_ARM)));
            veh_number(o,"barRateRadPerSec",load64(s+VS_BAR_RATE+i*8));
            veh_number(o,"barTwistDeg",veh_deg(load64(g+VC_TWIST)));
            veh_number(o,"shaftTorqueNm",load64(g+VC_TORSION));
        }else {veh_number(o,"linkStopN",load64(g+VC_LINK_FORCE));}
        veh_number(o,"linkReactionN",cad_f64_neg(f64_mul(load64(g+VC_LINK_J),load64(g+VC_LINK_FORCE))));
    }
    veh_number(o,"friction",load64(g+VC_MU));
    veh_number(o,"loadN",load64(g+VC_LOAD));
    veh_number(o,"aligningMomentNm",load64(g+VC_TIRE_MZ));
    veh_number(o,"linearTrailMm",veh_mm(load64(g+VC_TRAIL)));
    veh_number(o,"turnRateRadPerSec",load64(g+VC_TURN_RATE));
    veh_number(o,"longitudinalN",load64(g+VC_FX));
    veh_number(o,"lateralN",load64(g+VC_FY));
    veh_number(o,"deflectionMm",veh_mm(load64(g+VC_DEFL)));
    veh_number(o,"treadLongMm",veh_mm(load64(g+VC_TREAD_X)));
    veh_number(o,"treadLatMm",veh_mm(load64(g+VC_TREAD_Y)));
    veh_number(o,"slip",load64(g+VC_SLIP));
    veh_number(o,"slipAngleDeg",veh_deg(load64(g+VC_SLIP_ANGLE)));
    veh_number(o,"spinRadPerSec",load64(s+VS_SPIN+i*8));
    veh_number(o,"bearingRadPerSec",load64(g+VC_BEARING_SPEED));
    veh_number(o,"driveNm",load64(g+VC_DRIVE));
    veh_number(o,"brakeNm",load64(g+VC_BRAKE));
    veh_number(o,"brakeCapacityNm",load64(g+VC_BRAKE_CAP));
    j_add(o,"brakeHolding",j_new(5,!!(load64(v+VE_STICK)&(1<<i))));
    veh_number(o,"rollingResistanceNm",load64(g+VC_ROLLING));
    veh_number(o,"jounceAccelMps2",load64(g+VC_QACC));
    veh_number(o,"angleRad",load64(s+VS_ROT+i*8));
    veh_number(o,"steerDeg",veh_deg(veh_steer_angle(g)));
    let camber=0;
    if i<2 {
        veh_number(o,"steerGain",load64(g+VC_STEER_S));
        veh_number(o,"steeringMomentArmMm",veh_mm(load64(g+VC_STEER_ARM)));
        let axis=veh_axis(i,g);
        camber=veh_side(i,cad_f64_neg(f64_atan2(load64(axis+16),f64_sqrt(veh_norm_sq(load64(axis),load64(axis+8))))));
    }
    veh_number(o,"bodyCamberDeg",veh_deg(camber));
    veh_number(o,"armDeg",veh_deg(f64_atan2(load64(g+VG_ARM_S),load64(g+VG_ARM_C))));
    j_add(o,"hubWorldM",puppy_mass_vec3_json(g+VC_HUB_POS));
    j_add(o,"hubVelocityMps",puppy_mass_vec3_json(g+VC_HUB_V));
    j_add(o,"hubBodyMm",puppy_mass_vec3_json(veh_scale(g+VG_HUB,f64_from_i64(1000))));
    j_add(o,"contact",j_new(5,f64_gt(load64(g+VC_LOAD),0)));
    return o;
}
fn veh_drive_report(v,d) {
    let o=j_object();let mode="manual";
    if load64(d+VDR_SOURCE)==1 {mode="demo";}
    if load64(d+VDR_SOURCE)==2 {mode="recorded";}
    cg_j_text(o,"name","slalom");cg_j_text(o,"driver",mode);cg_j_text(o,"status",veh_course_status(d));
    cg_j_int(o,"gatesCleared",load64(d+VDR_GATES));cg_j_int(o,"gateCount",VDR_COUNT);
    cg_j_int(o,"hitCone",load64(d+VDR_HIT));cg_j_int(o,"stoppedMs",load64(d+VDR_STOP_US)/1000);
    veh_number(o,"minConeClearanceM",load64(d+VDR_GAP));
    veh_number(o,"distanceM",load64(d+VDR_DISTANCE));
    veh_number(o,"groundSpeedKmh",f64_mul(load64(d+VDR_SPEED),cad_f64_frac(36,10)));
    veh_number(o,"steeringWheelDeg",veh_deg(veh_handwheel(v)));
    veh_number(o,"accelerator",cad_f64_frac(load64(d+VDR_GAS),1000));
    veh_number(o,"brake",cad_f64_frac(load64(d+VDR_BRAKE),1000));
    return o;
}
fn veh_course_report(v,d) {
    let o=veh_drive_report(v,d);let gates=cg_json_array();let i=0;
    while i<VDR_COUNT {
        let g=j_object();cg_j_int(g,"xMm",veh_gate_x(i));cg_j_int(g,"yMm",veh_gate_y(i));
        if i<load64(d+VDR_GATES) {cg_j_int(g,"clearedMs",load64(d+VDR_TIMES+i*8));}
        cg_json_push(gates,g);i=i+1;
    }
    j_add(o,"gates",gates);cg_j_int(o,"stopCenterMm",VDR_END);
    cg_j_int(o,"bodyLengthMm",2*VDR_LENGTH);cg_j_int(o,"bodyWidthMm",2*VDR_WIDTH);
    veh_number(o,"peakSpeedKmh",f64_mul(load64(v+VE_MAX_BODY_SPEED),cad_f64_frac(36,10)));
    veh_number(o,"peakAccelerationMps2",load64(d+VDR_PEAK_ACCEL));
    veh_number(o,"peakDecelerationMps2",load64(d+VDR_PEAK_DECEL));
    veh_number(o,"peakLateralMps2",load64(d+VDR_PEAK_LAT));
    return o;
}
fn veh_sample(v) {
    let o=j_object();let s=load64(v+VE_STATE);
    let input=load64(v+VE_INPUT);
    cg_j_int(o,"timeMs",load64(v+VE_TIME_US)/1000);
    if load64(v+VE_DRIVER) {j_add(o,"course",veh_drive_report(v,load64(v+VE_DRIVER)));}
    veh_number(o,"xM",load64(s+VS_POS));veh_number(o,"yM",load64(s+VS_POS+8));
    veh_number(o,"heaveMm",veh_mm(load64(s+VS_POS+16)));
    veh_number(o,"rollDeg",veh_deg(load64(s+VS_EULER)));
    veh_number(o,"pitchDeg",veh_deg(load64(s+VS_EULER+8)));
    veh_number(o,"yawDeg",veh_deg(load64(s+VS_EULER+16)));
    let R=veh_rotation(load64(s+VS_EULER),load64(s+VS_EULER+8),load64(s+VS_EULER+16));
    let u=veh_unrotate(R,s+VS_VEL);let acc=veh_unrotate(R,v+VE_ACCEL);
    veh_number(o,"speedKmh",f64_mul(load64(u),cad_f64_frac(36,10)));
    veh_number(o,"sideSpeedMps",load64(u+8));
    veh_number(o,"verticalMps",load64(s+VS_VEL+16));
    veh_number(o,"longitudinalMps2",load64(acc));veh_number(o,"lateralMps2",load64(acc+8));
    veh_number(o,"verticalMps2",load64(v+VE_ACCEL+16));
    if load64(v+VE_TORQUE_INPUT) {veh_number(o,"handTorqueNm",load64(input));}
    else {veh_number(o,"steerCommandDeg",veh_deg(load64(input)));}
    veh_number(o,"steeringWheelDeg",veh_deg(veh_handwheel(v)));
    if load64(v+VE_EPS) {j_add(o,"eps",veh_eps_sample(v,s));}
    let crank=veh_crank(v,s);
    veh_number(o,"crankDeg",veh_deg(load64(crank)));
    veh_number(o,"crankRateDegPerSec",veh_deg(load64(crank+8)));
    veh_number(o,"crankAccelRadPerSec2",load64(v+VE_GEAR_ACCEL));
    veh_number(o,"steeringTorqueNm",load64(v+VE_GEAR_TORQUE));
    veh_number(o,"steeringLoadNm",load64(v+VE_GEAR_LOAD));
    veh_number(o,"driveNm",load64(input+24));veh_number(o,"brakeNm",load64(input+32));
    let i=0;let wheels=j_object();
    while i<4 {j_add(wheels,veh_id(i),veh_wheel_report(v,i));i=i+1;}
    j_add(o,"angularVelocityRadPerSec",puppy_mass_vec3_json(s+VS_ANG));
    j_add(o,"angularAccelerationRadPerSec2",puppy_mass_vec3_json(v+VE_ANG_ACCEL));
    j_add(o,"energy",veh_energy_report(v,s));
    j_add(o,"wheels",wheels);return o;
}
fn veh_interval_report(p,d,name,total) {
    let count=load64(d+VI_COUNT);let log=load64(d+VI_DATA);
    let intervals=j_array();let i=0;
    while log && i<count && i<VEH_INTERVAL_RECORDS {
        let pair=j_array();
        veh_number(pair,0,cad_f64_frac(load64(log+i*16),1000000));
        veh_number(pair,0,cad_f64_frac(load64(log+i*16+8),1000000));
        j_add(intervals,0,pair);i=i+1;
    }
    j_add(p,m_cat(name,"IntervalsMs"),intervals);cg_j_int(p,m_cat(name,"Count"),count);
    if count>VEH_INTERVAL_RECORDS {j_add(p,m_cat(name,"LogTruncated"),j_new(5,1));}
    return veh_number(p,m_cat(name,"Ms"),cad_f64_frac(total,1000000));
}
fn veh_impact_report(p,g,wish) {
    let count=load64(g+VC_HIT_COUNT);let log=load64(g+VC_HIT_LOG);
    let events=j_array();let i=0;
    while log && i<count && i<VEH_HIT_RECORDS {
        let e=j_object();let row=log+i*VEH_HIT_BYTES;
        veh_number(e,"timeMs",veh_mm(load64(row)));
        veh_number(e,"closingMps",load64(row+8));
        veh_number(e,"impulseNs",load64(row+16));
        veh_number(e,"lossJ",load64(row+24));
        if wish {
            let part="lever";if load64(row+32) {part="dropLink";}
            cg_j_text(e,"part",part);
        }
        j_add(events,0,e);i=i+1;
    }
    if wish {
        if count>VEH_HIT_RECORDS {j_add(p,"wishboneLogTruncated",j_new(5,1));}
        return j_add(p,"wishboneEvents",events);
    }
    if count>VEH_HIT_RECORDS {j_add(p,"subframeLogTruncated",j_new(5,1));}
    return j_add(p,"subframeEvents",events);
}
fn veh_results(v) {
    let o=j_object();let profile=load64(v+VE_PROFILE);
    j_add(o,"ok",j_new(5,1));cg_j_int(o,"fault",0);cg_j_text(o,"kind","vehicle");
    cg_j_text(o,"model","puppycad-vehicle-1");cg_j_text(o,"integrator","RK4");
    cg_j_int(o,"timeMs",load64(v+VE_TIME_US)/1000);cg_j_int(o,"steps",load64(v+VE_STEPS));
    cg_j_int(o,"requestedStepUs",load64(v+VE_REQUEST_US));
    cg_j_int(o,"stepUs",load64(v+VE_STEP_US));
    let dof=14;let steer="prescribed";
    if load64(v+VE_GEAR_I) {dof=dof+1;steer="compliant";}
    if load64(v+VE_EPS) {dof=dof+1+load64(v+VE_TORQUE_INPUT);}
    if load64(veh_axle(v,0)+VA_LEVER_I) {dof=dof+2;}
    if load64(veh_axle(v,2)+VA_LEVER_I) {dof=dof+2;}
    let brake="regularized";if load64(v+VE_LOCKING) {brake="locking";}
    cg_j_text(o,"brakeModel",brake);
    cg_j_text(o,"steeringModel",steer);cg_j_int(o,"degreesOfFreedom",dof);
    veh_number(o,"maxAbsSteeringTorqueNm",load64(v+VE_GEAR_PEAK));
    veh_number(o,"maxSteeringErrorDeg",veh_deg(load64(v+VE_GEAR_LAG)));
    j_add(o,"validatedAgainstVehicle",j_new(5,0));
    let contact_model="point";if load64(v+VE_ENVELOPE) {contact_model="envelope";}
    cg_j_text(o,"contactModel",contact_model);
    cg_j_int(o,"maxFootprintRegions",load64(v+VE_MAX_PATCHES));
    cg_j_text(o,"parameterSource",j_string(profile,"parameterSource"));
    let total=load64(v+VE_MASS);let i=0;let corners=j_object();let count=0;
    let warnings=j_array();
    if load64(v+VE_EPS) {j_add(o,"eps",veh_eps_report(v,warnings));}
    while i<4 {
        let a=veh_axle(v,i);let g=veh_corner(v,i);let p=j_object();
        total=f64_add(total,load64(a+VA_MASS));
        if f64_gt(load64(g+VC_LOAD),0) {count=count+1;}
        veh_number(p,"trimLoadN",load64(a+VA_REST_LOAD));
        veh_number(p,"preloadN",load64(a+VA_PRELOAD));
        veh_number(p,"springNPerMm",veh_m(load64(a+VA_SPRING)));
        veh_number(p,"trimMotionRatio",load64(a+VA_TRIM_MR));
        veh_number(p,"springRateAtWheelNPerMm",veh_m(f64_mul(load64(a+VA_SPRING),veh_sq(load64(a+VA_TRIM_MR)))));
        if f64_gt(load64(a+VA_ACTIVE),0) {
            veh_number(p,"geometricSpringNPerMm",load64(a+VA_K_GEOMETRY));
            let length=f64_sub(load64(a+VA_COIL_TOP),load64(a+VA_COIL_BOTTOM));
            veh_number(p,"coilBindMarginMm",veh_mm(f64_sub(f64_sub(length,load64(g+VC_MAX_STROKE)),load64(a+VA_SOLID))));
        }
        veh_number(p,"minLoadN",load64(g+VC_MIN_LOAD));veh_number(p,"maxLoadN",load64(g+VC_PEAK_LOAD));
        veh_number(p,"minTravelMm",veh_mm(load64(g+VC_MIN_TRAVEL)));veh_number(p,"maxTravelMm",veh_mm(load64(g+VC_MAX_TRAVEL)));
        veh_number(p,"minStrokeMm",veh_mm(load64(g+VC_MIN_STROKE)));veh_number(p,"maxStrokeMm",veh_mm(load64(g+VC_MAX_STROKE)));
        veh_number(p,"compressionMarginMm",veh_mm(f64_sub(load64(a+VA_STROKE),load64(g+VC_MAX_STROKE))));
        veh_number(p,"extensionMarginMm",veh_mm(f64_add(load64(a+VA_DROOP),load64(g+VC_MIN_STROKE))));
        if load64(v+VE_LOCKING) {
            veh_interval_report(p,g+VC_HOLD_LOG,"brakeHold",load64(g+VC_HOLD_NS));
            if load64(g+VC_HOLD_LOG+VI_COUNT) {
                veh_number(p,"firstBrakeHoldMs",cad_f64_frac(load64(load64(g+VC_HOLD_LOG+VI_DATA)),1000000));
            }
        }
        veh_number(p,"maxDamperSpeedMps",load64(g+VC_MAX_SPEED));veh_number(p,"maxStopN",load64(g+VC_MAX_STOP));
        if load64(a+VA_HAS_BAR) {
            veh_number(p,"maxDropLinkErrorMm",veh_mm(load64(g+VC_BAR_MAX)));
            veh_number(p,"maxLinkForceN",load64(g+VC_MAX_LINK_FORCE));
            if load64(a+VA_LEVER_I) {
                cg_j_text(p,"stabilizerModel","torsion");
                veh_number(p,"leverInertiaKgM2",load64(a+VA_LEVER_I));
                if load64(a+VA_DROP) {
                    veh_number(p,"dropLinkMassKg",load64(veh_link_mass(a,i)+VM_MASS));
                    veh_number(p,"linkPreloadN",f64_mul(load64(a+VA_TRIM_STRETCH),load64(a+VA_AXIAL_K)));
                }
                veh_number(p,"shaftRateNmPerRad",load64(a+VA_TORSION_K));
                veh_number(p,"geometricShaftRateNmPerRad",load64(a+VA_TORSION_REF));
                if load64(a+VA_MIN_LEVER) {
                    veh_number(p,"leverLimitDeg",veh_deg(load64(a+VA_MIN_LEVER)));
                    veh_number(p,"minSubframeGapMm",veh_mm(load64(g+VC_MIN_GAP)));
                    veh_number(p,"maxSubframeForceN",load64(g+VC_PEAK_PLANE));
                    veh_number(p,"subframeImpulseNs",load64(g+VC_IMPULSE));
                    veh_number(p,"subframeTransferredNs",load64(g+VC_TRANSFER));
                    cg_j_int(p,"subframeImpacts",load64(g+VC_HIT_COUNT));
                    veh_impact_report(p,g,0);
                    if load64(g+VC_HIT_COUNT) {veh_number(p,"firstImpactMs",veh_mm(load64(g+VC_FIRST_HIT)));}
                }
                if load64(a+VA_WISH) {
                    veh_number(p,"minLeverMarginDeg",veh_deg(load64(g+VC_BAR_MARGIN)));
                    veh_number(p,"maxWishboneForceN",load64(g+VC_PEAK_PLANE));
                    veh_number(p,"wishboneImpulseNs",load64(g+VC_IMPULSE));
                    veh_number(p,"wishboneTransferredNs",load64(g+VC_TRANSFER));
                    cg_j_int(p,"wishboneImpacts",load64(g+VC_HIT_COUNT));
                    veh_impact_report(p,g,1);
                    if load64(g+VC_HIT_COUNT) {veh_number(p,"firstImpactMs",veh_mm(load64(g+VC_FIRST_HIT)));}
                }
                veh_number(p,"maxLinkDeflectionMm",veh_mm(load64(g+VC_LINK_STRETCH_MAX)));
                if load64(g+VC_TOGGLE_FIRST) {
                    veh_number(p,"firstOverCenterMs",cad_f64_frac(load64(g+VC_TOGGLE_FIRST)-1,1000));
                }
                veh_number(p,"maxBarTwistDeg",veh_deg(load64(g+VC_MAX_TWIST)));
                veh_number(p,"maxShaftTorqueNm",load64(g+VC_MAX_TORSION));
                veh_number(p,"nominalPeakShearMPa",f64_div(f64_div(load64(g+VC_MAX_TORSION),load64(a+VA_TORSION_MODULUS)),f64_from_i64(1000000)));
            }else {
                cg_j_text(p,"stabilizerModel","equivalent");
                veh_number(p,"maxLinkStopN",load64(g+VC_MAX_LINK_FORCE));
                veh_number(p,"linkStopNPerMm",veh_m(load64(a+VA_LINK_K)));
                veh_number(p,"linkStopNsPerM",load64(a+VA_LINK_C));
            }
            if load64(g+VC_LINK_FIRST) {
                veh_number(p,"firstLinkLimitMs",cad_f64_frac(load64(g+VC_LINK_FIRST)-1,1000));
                veh_number(p,"firstLinkLimitTravelMm",veh_mm(load64(g+VC_LINK_TRAVEL)));
            }
        }
        if i<2 {
            veh_number(p,"maxAbsSteerDeg",veh_deg(load64(g+VC_ANGLE_PEAK)));
            veh_number(p,"maxSteerStopNm",load64(g+VC_STOP_PEAK));
            if load64(g+VC_STEER_FIRST) {veh_number(p,"firstSteerLimitMs",cad_f64_frac(load64(g+VC_STEER_FIRST)-1,1000));}
            veh_number(p,"maxInnerTieTiltDeg",veh_deg(load64(g+VC_MAX_INNER)));
            veh_number(p,"maxOuterTieTiltDeg",veh_deg(load64(g+VC_MAX_OUTER)));
            veh_number(p,"maxBallJointTiltDeg",veh_deg(load64(g+VC_MAX_BALL_TILT)));
        }else {
            veh_number(p,"maxRearFootSwivelDeg",veh_deg(load64(g+VC_MAX_FOOT)));
            veh_number(p,"maxCvAngleDeg",veh_deg(load64(g+VC_MAX_CV)));
            veh_number(p,"maxCvExtensionMm",veh_mm(load64(g+VC_MAX_PLUNGE)));
        }
        veh_number(p,"maxSpringSeatGapMm",veh_mm(veh_coil_gap(a,load64(g+VC_MIN_STROKE))));
        veh_number(p,"stopTravelBeforeLimitMm",veh_mm(f64_sub(load64(a+VA_STROKE),load64(a+VA_BUMP_GAP))));
        veh_number(p,"contactWidthMm",veh_mm(load64(a+VA_PATCH_WIDTH)));
        veh_number(p,"maxAbsAligningMomentNm",load64(g+VC_TIRE_MZ_PEAK));
        veh_number(p,"maxDeflectionMm",veh_mm(load64(g+VC_MAX_TIRE)));
        veh_interval_report(p,g+VC_LIFT_LOG,"airborne",load64(g+VC_LIFT_NS));
        if !(i&1) && f64_ge(load64(a+VA_BUMP_GAP),load64(a+VA_STROKE)) {
            let axle="Front";if i>=2 {axle="Rear";}
            j_add(warnings,0,j_text(m_cat(axle," bump stop does not engage before the compression limit")));
        }
        j_add(corners,veh_id(i),p);i=i+1;
    }
    cg_j_int(o,"contacts",count);
    cg_j_int(o,"instanceCount",load64(v+VE_COUNT));cg_j_int(o,"articulatedInstances",load64(v+VE_MOVING));
    cg_j_int(o,"anchorsChecked",load64(v+VE_ANCHORS));
    veh_number(o,"maxAnchorErrorMm",veh_mm(load64(v+VE_ANCHOR_ERROR)));
    veh_number(o,"massKg",total);veh_number(o,"sprungMassKg",load64(v+VE_MASS));
    veh_number(o,"sprungPayloadKg",f64_sub(load64(v+VE_MASS),load64(v+VE_BASE_MASS)));
    j_add(o,"sprungCgMm",puppy_mass_vec3_json(veh_scale(v+VE_CG,f64_from_i64(1000))));
    j_add(o,"inertiaKgM2",puppy_mass_vec3_json(v+VE_INERTIA));
    if load64(v+VE_MU_WIDTH) {
        let split=j_object();
        veh_number(split,"centerYmm",veh_mm(load64(v+VE_MU_CENTER)));
        veh_number(split,"transitionMm",veh_mm(load64(v+VE_MU_WIDTH)));
        veh_number(split,"left",load64(v+VE_MU_LEFT));veh_number(split,"right",load64(v+VE_MU_RIGHT));
        j_add(o,"splitFriction",split);
    }else {veh_number(o,"friction",load64(v+VE_MU));}
    veh_number(o,"gravityMps2",load64(v+VE_GRAVITY));
    veh_number(o,"wheelbaseMm",veh_mm(f64_sub(load64(veh_axle(v,0)+VA_X),load64(veh_axle(v,2)+VA_X))));
    veh_number(o,"maxSpeedKmh",f64_mul(load64(v+VE_MAX_BODY_SPEED),cad_f64_frac(36,10)));
    veh_number(o,"maxAbsVerticalMps2",load64(v+VE_MAX_AZ));
    veh_number(o,"maxAbsRollDeg",veh_deg(load64(v+VE_MAX_ROLL)));
    veh_number(o,"maxAbsPitchDeg",veh_deg(load64(v+VE_MAX_PITCH)));
    veh_number(o,"maxTieRodErrorMm",veh_mm(load64(v+VE_MAX_STEER_ERROR)));
    let flags=load64(v+VE_LIMITS);
    if flags&1 {j_add(warnings,0,j_text("Tire contact lost"));}
    if flags&2 {j_add(warnings,0,j_text("Damper compression limit exceeded"));}
    if flags&4 {j_add(warnings,0,j_text("Damper extension limit exceeded"));}
    if flags&8 {j_add(warnings,0,j_text("Coil unloaded, check spring retention"));}
    if flags&16 {j_add(warnings,0,j_text("Steering exceeds knuckle limit"));}
    if flags&64 {j_add(warnings,0,j_text("Spring reached estimated solid height"));}
    if flags&128 {j_add(warnings,0,j_text("Stabilizer lever hit the subframe. Review mounting and droop clearance"));}
    if flags&256 {j_add(warnings,0,j_text("Stabilizer lever went over center. Inspect the signed link moment arm"));}
    if flags&32 {j_add(warnings,0,j_text("Rigid stabilizer linkage reaches a geometric limit. Inspect dropLinkErrorMm and the assumed joint compliance"));}
    if flags&512 {j_add(warnings,0,j_text("Stabilizer hardware hit a front wishbone. Check wishboneEvents for the part and impulse"));}
    if flags&1024 {j_add(warnings,0,j_text("Front travel outside the authored wishbone contact range. Angular limits extrapolated"));}
    j_add(o,"wishboneContact",j_new(5,!!(flags&512)));
    j_add(o,"withinContactMap",j_new(5,!(flags&1024)));
    j_add(o,"subframeContact",j_new(5,!!(flags&128)));
    j_add(o,"stabilizerOverCenter",j_new(5,!!(flags&256)));
    j_add(o,"stabilizerReachable",j_new(5,!(flags&32)));
    j_add(o,"warnings",warnings);j_add(o,"withinTravelLimits",j_new(5,!(flags&86)));
    j_add(o,"summary",corners);j_add(o,"state",veh_sample(v));
    return o;
}

fn veh_joint(joints,i,type,value,angular) {
    let joint=j_object();
    if i>=0 {cg_j_text(joint,"corner",veh_id(i));}
    else {cg_j_text(joint,"axle","front");}
    cg_j_text(joint,"coordinate",type);
    if angular {veh_number(joint,"angleDeg",veh_deg(value));}
    else {veh_number(joint,"distanceMm",veh_mm(value));}
    cg_json_push(joints,joint);return 1;
}
fn veh_pose_report(v,rows,result) {
    let maps=veh_maps(v,0);if !maps {return 0;}
    let poses=veh_poses(v,maps);if !poses {return 0;}
    let parts=cg_json_array();let j=0;
    while j<cg_count(rows) {
        let o=j_object();let b=veh_binding(v,j);let pose=poses+j*96;
        cg_j_text(o,"id",load64(b+VB_ID));
        cg_j_text(o,"name",j_string(load64(cg_at(rows,j)+8),"name"));
        cg_j_text(o,"role",veh_role_name(load64(b+VB_ROLE)));
        if load64(b+VB_ROLE)!=VR_BODY {cg_j_text(o,"corner",veh_id(load64(b+VB_CORNER)));}
        j_add(o,"posMm",pc_pose_json(load64(pose+72),load64(pose+80),load64(pose+88)));
        let basis=cg_json_array();let k=0;
        while k<9 {cg_json_push(basis,cg_json_number(load64(pose+k*8)));k=k+1;}
        j_add(o,"basis",basis);cg_json_push(parts,o);j=j+1;
    }
    let frame="world";if load64(v+VE_SECTION) {frame="section";}
    cg_j_text(result,"poseFrame",frame);j_add(result,"instances",parts);
    let joints=cg_json_array();let i=0;
    while i<4 {
        let g=veh_corner(v,i);
        veh_joint(joints,i,"suspension",load64(g+VC_DZ),0);
        veh_joint(joints,i,"damper",load64(g+VG_STROKE),0);
        veh_joint(joints,i,"arm",f64_atan2(load64(g+VG_ARM_S),load64(g+VG_ARM_C)),1);
        if i<2 {veh_joint(joints,i,"steering",f64_atan2(load64(g+VG_STEER_S),load64(g+VG_STEER_C)),1);}
        veh_joint(joints,i,"spin",load64(load64(v+VE_STATE)+VS_ROT+i*8),1);
        i=i+1;
    }
    // Keep the 18 existing entries in their original order. Additional
    // independent coordinates describe the compliant mechanism.
    let s=load64(v+VE_STATE);
    if load64(v+VE_GEAR_I) {veh_joint(joints,-1,"steeringCrank",load64(s+VS_STEER),1);}
    i=0;
    while i<4 {
        if load64(veh_axle(v,i)+VA_LEVER_I) {veh_joint(joints,i,"stabilizerLever",load64(s+VS_BAR+i*8),1);}
        i=i+1;
    }
    if load64(v+VE_EPS) {veh_joint(joints,-1,"assistedColumn",load64(s+VS_COLUMN),1);}
    if load64(v+VE_TORQUE_INPUT) {veh_joint(joints,-1,"handwheel",load64(s+VS_HAND),1);}
    j_add(result,"joints",joints);return 1;
}

fn veh_is_clip(clip) {return clip && j_get(clip,"vehicle")!=0;}
fn veh_run(project,req,clip,ms) {
    if !project || cad_project_is_studio(project) || !m_eq(j_string(cad_project_item(project),"type"),"assembly") {
        return puppy_live_err("Vehicle dynamics requires an assembly");
    }
    // Resolving every installed hardpoint uses the same pose graph as
    // the other assembly reports, including the selected mesh budget.
    puppy_assembly_report_begin(cad_project_item(project));
    let data=j_get(cad_project_item(project),"data");
    let sweep=j_get(req,"steeringSweep");
    if sweep && j_kind(sweep)!=5 {return puppy_live_err("steeringSweep must be a boolean");}
    let course=j_get(req,"course");let controls=j_get(req,"controls");
    if controls && !course {return puppy_live_err("controls require a course");}
    if course {
        if !m_eq(j_string(req,"course"),"slalom") {return puppy_live_err("Unknown vehicle course, expected slalom");}
        if clip || j_get(req,"study") || j_get(req,"inputs") || j_get(req,"road") || j_get(req,"speedKmh") {
            return puppy_live_err("A course starts from rest on a flat road and uses controls instead of a study or inputs");
        }
    }
    if j_get(req,"study") {
        let name=j_string(req,"study");clip=puppy_motion_find_clip(data,name);
        if !m_len(name) || !veh_is_clip(clip) {return puppy_live_err("Unknown vehicle study");}
    }
    if ms<0 {
        let dur=1000;
        if course {dur=60000;}
        if clip {
            dur=veh_size(clip,0,"durationMs",-1,1,60000);
            if dur<1 {return puppy_live_err("Vehicle study must last 1..60000 ms");}
        }
        ms=veh_size(req,0,"durationMs",dur,0,60000);
    }
    let interval=veh_size(req,0,"sampleMs",0,0,60000);
    if cg_error {return puppy_live_err(cg_error);}
    if ms<0 || ms>60000 {return puppy_live_err("Expected vehicle duration in 0..60000 ms");}
    if course && (ms%VDR_PERIOD || interval%VDR_PERIOD) {return puppy_live_err("Course durationMs and sampleMs must be multiples of 10 ms");}
    if interval && ms>interval*600 {return puppy_live_err("At most 601 vehicle samples per request, increase sampleMs");}
    let v=veh_create(data,j_get(clip,"vehicle"),req);
    if !v {return puppy_live_err(cg_error);}
    let rows=pc_assembly_poses(data);
    if !veh_bind(v,data,rows) {return puppy_live_err(cg_error);}
    let driver=0;
    if course {
        let source=1;if controls {source=2;}
        driver=veh_drive_new(v,source,controls);
        if !driver {return puppy_live_err(cg_error);}
    }
    let pairs=0;let bodies=0;
    if j_get(req,"clearancePairs") {
        pairs=veh_pairs(v,rows,j_get(req,"clearancePairs"));if !pairs {return puppy_live_err(cg_error);}
        bodies=veh_pair_meshes(project,pairs);if !bodies {return puppy_live_err(cg_error);}
    }
    veh_init_logs(v);
    let samples=cg_json_array();let t=0;if !interval {t=ms;}
    let done=0;
    while !done {
        let advanced=0;
        if driver {advanced=veh_drive_advance(v,t);}
        else {advanced=veh_advance(v,t);}
        if !advanced || (pairs && !veh_pair_sample(v,pairs,load64(v+VE_TIME_US)/1000)) {
            puppy_mrc_free_bodies(bodies);return puppy_live_err(cg_error);
        }
        if interval {
            let state=veh_sample(v);
            if pairs {veh_pair_state(state,pairs);}
            cg_json_push(samples,state);
        }
        done=t==ms || (driver && load64(driver+VDR_STATUS));
        t=t+interval;if t>ms {t=ms;}
    }
    puppy_mrc_free_bodies(bodies);
    let result=veh_results(v);
    if j_value(sweep) && !veh_steering_sweep(v,result) {return puppy_live_err(cg_error);}
    if driver {j_add(result,"course",veh_course_report(v,driver));}
    if pairs {
        veh_pair_state(j_get(result,"state"),pairs);
        veh_pair_report(result,pairs);
    }
    if clip {cg_j_text(result,"study",j_string(clip,"name"));}
    if j_value(j_get(req,"includePoses")) && !veh_pose_report(v,rows,result) {return puppy_live_err(cg_error);}
    if interval {j_add(result,"samples",samples);}
    return result;
}
