import "eps.flex";

// Like the road and control table, a request's EPS block replaces the
// study override. Physical data still come from the installed profile.
fn veh_read_eps(v,base,p) {
    if !base && !p {return 1;}
    let hardware="supplyV reduction motorNmPerA resistanceOhm inductanceMh currentLimitA currentLoopMs efficiency handwheelInertiaKgM2 outputInertiaKgM2 rotorInertiaKgM2 sensorNmPerRad sensorDampingNmsPerRad deadbandNm parkingGain highSpeedGain halfGainKmh returnDampingNmsPerRad ambientC heatCapacityJPerK coolingWPerK derateC cutoffC";
    if !veh_options(base,hardware) || !veh_options(p,m_cat(hardware," mode initialC fault faultMs")) {return 0;}
    let mode=j_get(p,"mode");
    if mode && j_kind(mode)!=2 {return cg_fail("EPS mode must be assist, manual or bypass");}
    if base {
        // The rotor must turn with the shaft in kinematic studies as well.
        store64(v+VE_EPS_RATIO,veh_param(base,0,"reduction",1,60));
        if cg_error {return 0;}
    }
    if mode && m_eq(j_value(mode),"bypass") {return veh_options(p,"mode");}
    if !load64(v+VE_GEAR_I) {
        if p {return cg_fail("Column EPS requires compliant steering");}
        return 1;
    }
    if !base {return cg_fail("Column EPS needs an installed eps profile");}
    let manual=mode && m_eq(j_value(mode),"manual");
    if mode && !manual && !m_eq(j_value(mode),"assist") {return cg_fail("EPS mode must be assist, manual or bypass");}
    let e=veh_zero(EP_BYTES);store64(v+VE_EPS,e);
    store64(e+EP_SUPPLY,veh_param(p,base,"supplyV",0,16));
    store64(e+EP_N,veh_param(p,base,"reduction",1,60));
    store64(e+EP_KT,veh_param(p,base,"motorNmPerA",0,1));
    store64(e+EP_R,veh_param(p,base,"resistanceOhm",0,5));
    store64(e+EP_L,veh_m(veh_param(p,base,"inductanceMh",0,30)));
    store64(e+EP_MAX_A,veh_param(p,base,"currentLimitA",1,250));
    let tau=veh_m(veh_param(p,base,"currentLoopMs",0,50));
    store64(e+EP_EFF,veh_param(p,base,"efficiency",0,1));
    store64(e+EP_HAND_I,veh_param(p,base,"handwheelInertiaKgM2",0,1));
    let rotor=veh_param(p,base,"rotorInertiaKgM2",0,1);
    let output=veh_param(p,base,"outputInertiaKgM2",0,1);
    store64(e+EP_SHAFT_I,veh_muladd(veh_sq(load64(e+EP_N)),rotor,output));
    store64(e+EP_BAR_K,veh_param(p,base,"sensorNmPerRad",1,2000));
    store64(e+EP_BAR_C,veh_param(p,base,"sensorDampingNmsPerRad",0,20));
    store64(e+EP_RETURN_C,veh_param(p,base,"returnDampingNmsPerRad",0,5));
    store64(e+EP_DEAD,veh_param(p,base,"deadbandNm",0,10));
    store64(e+EP_PARK,veh_param(p,base,"parkingGain",0,20));
    store64(e+EP_FAST,veh_param(p,base,"highSpeedGain",0,20));
    store64(e+EP_KNEE,f64_div(veh_param(p,base,"halfGainKmh",1,300),cad_f64_frac(36,10)));
    let ambient=veh_param(p,base,"ambientC",-60,180);
    let initial=ambient;
    if j_get(p,"initialC") {initial=veh_param(p,0,"initialC",-60,220);}
    store64(e+EP_AMBIENT,ambient);store64(e+EP_START,initial);
    store64(e+EP_CAPACITY,veh_param(p,base,"heatCapacityJPerK",10,10000));
    store64(e+EP_COOL,veh_param(p,base,"coolingWPerK",0,200));
    store64(e+EP_WARM,veh_param(p,base,"derateC",0,220));
    store64(e+EP_HOT,veh_param(p,base,"cutoffC",0,220));
    if cg_error {return 0;}
    if !f64_gt(load64(e+EP_KT),0) || !f64_gt(load64(e+EP_R),0) || !f64_gt(load64(e+EP_L),0)
        || !f64_gt(load64(e+EP_EFF),0) || !f64_gt(tau,0) || !f64_gt(rotor,0) || !f64_gt(output,0)
        || !f64_gt(load64(e+EP_HAND_I),0) {return cg_fail("EPS motor constants, time, efficiency and inertias must be positive");}
    if f64_gt(load64(e+EP_FAST),load64(e+EP_PARK)) || !f64_gt(load64(e+EP_HOT),load64(e+EP_WARM)) {
        return cg_fail("EPS requires decreasing boost and cutoffC above derateC");
    }
    store64(v+VE_EPS_RATIO,load64(e+EP_N));
    store64(e+EP_LOOP,f64_div(load64(e+EP_L),tau));
    store64(load64(v+VE_STATE)+VS_WINDING,initial);store64(v+VE_EPS_PEAK_TEMP,initial);
    if manual {store64(v+VE_EPS_STATUS,EP_MANUAL);}
    else if f64_lt(load64(e+EP_SUPPLY),f64_from_i64(9)) {veh_eps_trip(v,EP_LOW);}
    if j_get(p,"fault") || j_get(p,"faultMs") {
        let cause=j_string(p,"fault");
        let ms=veh_size(p,0,"faultMs",-1,0,60000);
        if manual || ms<0 || (!m_eq(cause,"power") && !m_eq(cause,"sensor")) {
            return cg_fail("EPS fault needs assist mode, power or sensor, and faultMs");
        }
        let code=EP_POWER;if m_eq(cause,"sensor") {code=EP_SENSOR;}
        store64(e+EP_FAULT,code);store64(e+EP_CUT_US,ms*1000);
        veh_eps_check_trip(v,load64(v+VE_STATE));
    }
    // Resolve the current loop, hot winding pole and the stiffest sensor
    // mode (including its positive mechanical travel stop). Keep at least
    // three steps per current-loop time constant on all supported studies.
    let rate=cad_f64_max(f64_div(f64_from_i64(6),tau),f64_div(f64_mul(cad_f64_two(),load64(e+EP_R)),load64(e+EP_L)));
    let inv=f64_add(f64_div(cad_f64_one(),load64(e+EP_HAND_I)),f64_div(cad_f64_one(),load64(e+EP_SHAFT_I)));
    let stiffness=veh_muladd(load64(e+EP_BAR_K),f64_add(cad_f64_one(),load64(e+EP_PARK)),f64_from_i64(2050));
    rate=cad_f64_max(rate,f64_sqrt(f64_mul(inv,stiffness)));
    rate=cad_f64_max(rate,f64_mul(inv,f64_add(load64(e+EP_BAR_C),f64_from_i64(8))));
    return !cg_error && veh_step_bound(v,rate);
}
