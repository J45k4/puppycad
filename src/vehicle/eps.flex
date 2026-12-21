import "model.flex";

// Optional column power assist. All torques in this file are measured
// upstream of the steering gear unless explicitly labelled crank torque.
// The motor variables are a power-invariant, averaged one-axis equivalent.
// No rotor electrical angle or switching ripple is resolved.
global EP_SUPPLY=0;
global EP_N=8;
global EP_KT=16;
global EP_R=24;
global EP_L=32;
global EP_MAX_A=40;
global EP_LOOP=48;
global EP_EFF=56;
global EP_HAND_I=64;
global EP_SHAFT_I=72;
global EP_BAR_K=80;
global EP_BAR_C=88;
global EP_DEAD=96;
global EP_PARK=104;
global EP_FAST=112;
global EP_KNEE=120;
global EP_AMBIENT=128;
global EP_START=136;
global EP_CAPACITY=144;
global EP_COOL=152;
global EP_WARM=160;
global EP_HOT=168;
global EP_CUT_US=176;
global EP_FAULT=184;
global EP_RETURN_C=192;
global EP_BYTES=200;

// A shutdown opens the motor circuit and a clamp absorbs its remaining
// magnetic energy. Neither the shaft speed nor the torsion bar is reset.
// Call only at an accepted tick, never during an RK stage or event probe.
global EP_ON=0;
global EP_MANUAL=1;
global EP_POWER=2;
global EP_SENSOR=3;
global EP_LOW=4;
global EP_OVERCURRENT=5;
fn veh_eps_status(v) {
    let code=load64(v+VE_EPS_STATUS);
    if code==EP_MANUAL {return "manual";}
    if code==EP_POWER {return "powerLoss";}
    if code==EP_SENSOR {return "sensorFault";}
    if code==EP_LOW {return "undervoltage";}
    if code==EP_OVERCURRENT {return "overcurrent";}
    if load64(v+VE_EPS_FLAGS)&4 {return "thermalLimit";}
    return "assisting";
}
fn veh_eps_magnetic(e,s) {return f64_mul(cad_f64_half(),f64_mul(load64(e+EP_L),veh_sq(load64(s+VS_CURRENT))));}
fn veh_eps_trip(v,code) {
    let e=load64(v+VE_EPS);let s=load64(v+VE_STATE);
    if !e || load64(v+VE_EPS_STATUS) {return 0;}
    // Record the powered side of the discontinuity before zeroing the
    // winding current. At initialization there is no solved tick yet.
    if load64(v+VE_STEPS) {veh_eps_observe(v,s);}
    veh_acc(s+VS_DUMP_J,veh_eps_magnetic(e,s));
    store64(s+VS_CURRENT,0);
    store64(v+VE_EPS_TRIP_US,load64(v+VE_TIME_US));
    store64(v+VE_EPS_STATUS,code);
    return 1;
}
fn veh_eps_check_trip(v,s) {
    let e=load64(v+VE_EPS);
    if load64(v+VE_EPS_STATUS) {return 0;}
    if load64(e+EP_FAULT) && load64(v+VE_TIME_US)>=load64(e+EP_CUT_US) {return veh_eps_trip(v,load64(e+EP_FAULT));}
    if f64_gt(cad_f64_abs(load64(s+VS_CURRENT)),f64_mul(cad_f64_frac(11,10),load64(e+EP_MAX_A))) {
        return veh_eps_trip(v,EP_OVERCURRENT);
    }
    return 0;
}
fn veh_eps_excess(angle,limit) {return f64_sub(angle,cad_f64_clamp(angle,cad_f64_neg(limit),limit));}
fn veh_eps_dog(twist) {return veh_eps_excess(twist,veh_rad(cad_f64_frac(11,2)));}
fn veh_eps_end(v,angle) {return veh_eps_excess(angle,f64_mul(f64_from_i64(VEH_COLUMN_RATIO),load64(v+VE_MAX_STEER)));}
fn veh_eps_hand_rate(v,s) {
    if load64(v+VE_TORQUE_INPUT) {return load64(s+VS_HAND_RATE);}
    return f64_mul(load64(load64(v+VE_INPUT)+8),f64_from_i64(VEH_COLUMN_RATIO));
}
// Effective inertias use speeds relative to the cabin. The downstream
// crank retains its full yaw coupling in the vehicle mass matrix.
fn veh_eps_kinetic_twice(v,s) {
    let e=load64(v+VE_EPS);
    return veh_pair(load64(e+EP_HAND_I),veh_sq(veh_eps_hand_rate(v,s)),load64(e+EP_SHAFT_I),veh_sq(load64(s+VS_COLUMN_RATE)));
}
fn veh_eps_spring_twice(v,s) {
    let e=load64(v+VE_EPS);let hand=veh_hand_angle(v,s);let twist=f64_sub(hand,load64(s+VS_COLUMN));
    let spring=veh_pair(load64(e+EP_BAR_K),veh_sq(twist),f64_from_i64(1300),veh_sq(veh_eps_dog(twist)));
    return veh_muladd(f64_from_i64(750),veh_sq(veh_eps_end(v,hand)),spring);
}
fn veh_eps_gain(e,s) {
    let speed2=veh_norm_sq(load64(s+VS_VEL),load64(s+VS_VEL+8));
    let scale=f64_add(cad_f64_one(),f64_div(speed2,veh_sq(load64(e+EP_KNEE))));
    return f64_add(load64(e+EP_FAST),f64_div(f64_sub(load64(e+EP_PARK),load64(e+EP_FAST)),scale));
}
fn veh_eps_limit(e,temp) {
    let range=f64_sub(load64(e+EP_HOT),load64(e+EP_WARM));
    let fraction=f64_div(f64_sub(load64(e+EP_HOT),temp),range);
    return f64_mul(load64(e+EP_MAX_A),cad_f64_clamp(fraction,0,cad_f64_one()));
}
fn veh_eps_resistance(e,temp) {
    let scale=veh_muladd(cad_f64_frac(39,10000),f64_sub(temp,f64_from_i64(25)),cad_f64_one());
    return f64_mul(load64(e+EP_R),scale);
}
fn veh_eps_motor(v,s,out,sensor,relative) {
    let e=load64(v+VE_EPS);let rate=load64(s+VS_COLUMN_RATE);
    let temp=load64(s+VS_WINDING);let current=load64(s+VS_CURRENT);
    let k=f64_mul(load64(e+EP_KT),load64(e+EP_N));
    let resistance=veh_eps_resistance(e,temp);let emf=f64_mul(k,rate);
    let gain=veh_eps_gain(e,s);let limit=veh_eps_limit(e,temp);
    let target=0;let volts=0;let overhead=0;let flags=0;
    if !load64(v+VE_EPS_STATUS) {
        // Torque boost plus lead from the rate of twist. Suppress noise
        // inside the sensor dead band and cap the requested phase current.
        let signal=veh_eps_excess(sensor,load64(e+EP_DEAD));
        let lead=veh_dif(cad_f64_frac(3,2),relative,load64(e+EP_RETURN_C),rate);
        let request=f64_div(veh_muladd(gain,signal,lead),k);
        target=cad_f64_clamp(request,cad_f64_neg(limit),limit);
        if f64_ne(target,request) {flags=flags|1;}
        if f64_lt(limit,load64(e+EP_MAX_A)) {flags=flags|4;}
        // Feed forward back EMF and I*R. At the voltage rails the physical
        // winding equation, rather than the current command, sets di/dt.
        let sustain=veh_muladd(resistance,current,emf);
        let drive=veh_muladd(load64(e+EP_LOOP),f64_sub(target,current),sustain);
        let rail=load64(e+EP_SUPPLY);
        volts=cad_f64_clamp(drive,cad_f64_neg(rail),rail);
        if f64_ne(volts,drive) {flags=flags|2;}
        store64(out+VS_CURRENT,f64_div(f64_sub(volts,sustain),load64(e+EP_L)));
        overhead=f64_from_i64(3);
    }
    // Non-regenerating 95% bridge. Negative motor-terminal power goes to
    // the clamp. It cannot charge the low voltage bus in this model.
    let terminal=f64_mul(volts,current);
    let overheadW=veh_muladd(cad_f64_frac(1,19),cad_f64_max(terminal,0),overhead);
    let watts=f64_add(cad_f64_max(terminal,0),overheadW);
    let copper=f64_mul(resistance,veh_sq(current));
    let cooling=f64_mul(load64(e+EP_COOL),f64_sub(temp,load64(e+EP_AMBIENT)));
    store64(out+VS_WINDING,f64_div(f64_sub(copper,cooling),load64(e+EP_CAPACITY)));
    store64(out+VS_BUS_J,watts);store64(out+VS_COPPER_J,copper);
    store64(out+VS_INVERTER_J,overheadW);store64(out+VS_COOLING_J,cooling);
    store64(out+VS_DUMP_J,cad_f64_max(0,cad_f64_neg(terminal)));
    // A speed-smoothed opposing tooth force dissipates work in either
    // direction, including when a driver backdrives a loaded motor.
    let raw=f64_mul(k,current);
    let slip=f64_div(rate,f64_sqrt(veh_norm_sq(rate,cad_f64_frac(1,20))));
    let friction=f64_mul(veh_one_minus(load64(e+EP_EFF)),f64_mul(cad_f64_abs(raw),slip));
    let assist=f64_sub(raw,friction);
    store64(out+VS_REDUCER_J,f64_mul(friction,rate));
    store64(out+VS_ASSIST_J,f64_mul(assist,rate));
    store64(v+VE_EPS_ASSIST,assist);store64(v+VE_EPS_BUS_W,watts);
    store64(v+VE_EPS_VOLTS,volts);store64(v+VE_EPS_EMF,emf);
    store64(v+VE_EPS_TARGET,target);store64(v+VE_EPS_GAIN,gain);
    store64(v+VE_EPS_LIMIT,limit);store64(v+VE_EPS_HEAT,copper);
    store64(v+VE_EPS_FLAGS,flags);
    return assist;
}

// Apply a physical hand torque or measure the effort needed to follow an
// imposed handwheel motion. The EPS motor acts downstream of the sensor.
// Its reaction reaches both tires through the existing compliant gear.
fn veh_eps_balance(v,s,out,crank_torque) {
    let e=load64(v+VE_EPS);let input=load64(v+VE_INPUT);
    let angle=veh_hand_angle(v,s);let hand_rate=veh_eps_hand_rate(v,s);
    let rate=load64(s+VS_COLUMN_RATE);let relative=f64_sub(hand_rate,rate);
    let twist=f64_sub(angle,load64(s+VS_COLUMN));
    let sensor=f64_mul(load64(e+EP_BAR_K),twist);
    let damper=f64_mul(load64(e+EP_BAR_C),relative);
    let through=veh_muladd(f64_from_i64(1300),veh_eps_dog(twist),f64_add(sensor,damper));
    let end=veh_eps_end(v,angle);let drag=f64_mul(cad_f64_frac(1,50),hand_rate);
    if f64_gt(f64_mul(end,hand_rate),0) {drag=veh_muladd(f64_from_i64(6),hand_rate,drag);}
    let reaction=veh_muladd(f64_from_i64(750),end,f64_add(through,drag));
    let ratio=f64_from_i64(VEH_COLUMN_RATIO);let hand=load64(input);
    if load64(v+VE_TORQUE_INPUT) {
        store64(out+VS_HAND,hand_rate);
        store64(out+VS_HAND_RATE,f64_div(f64_sub(hand,reaction),load64(e+EP_HAND_I)));
    }else {
        hand=veh_muladd(load64(e+EP_HAND_I),f64_mul(load64(input+16),ratio),reaction);
    }
    let motor=veh_eps_motor(v,s,out,sensor,relative);
    let bearing=f64_mul(cad_f64_frac(7,100),rate);
    let load=f64_add(f64_div(crank_torque,ratio),bearing);
    store64(out+VS_COLUMN,rate);
    store64(out+VS_COLUMN_RATE,f64_div(f64_sub(f64_add(through,motor),load),load64(e+EP_SHAFT_I)));
    store64(out+VS_HAND_J,f64_mul(hand,hand_rate));
    store64(out+VS_STEER_J,f64_add(load64(out+VS_HAND_J),load64(out+VS_ASSIST_J)));
    veh_acc(out+VS_COLUMN_J,veh_muladd(damper,relative,veh_pair(drag,hand_rate,bearing,rate)));
    store64(v+VE_EPS_HAND,hand);store64(v+VE_EPS_SENSE,sensor);
    return 1;
}
fn veh_eps_observe(v,s) {
    let flags=load64(v+VE_EPS_FLAGS);
    veh_peak(v+VE_EPS_PEAK_HAND,cad_f64_abs(load64(v+VE_EPS_HAND)));
    veh_peak(v+VE_EPS_PEAK_ASSIST,cad_f64_abs(load64(v+VE_EPS_ASSIST)));
    veh_peak(v+VE_EPS_PEAK_CURRENT,cad_f64_abs(load64(s+VS_CURRENT)));
    veh_peak(v+VE_EPS_PEAK_INPUT,load64(v+VE_EPS_BUS_W));
    veh_peak(v+VE_EPS_PEAK_TEMP,load64(s+VS_WINDING));
    veh_peak(v+VE_EPS_PEAK_TWIST,cad_f64_abs(f64_sub(veh_hand_angle(v,s),load64(s+VS_COLUMN))));
    veh_peak(v+VE_EPS_PEAK_RATE,cad_f64_abs(load64(s+VS_COLUMN_RATE)));
    if flags&1 {store64(v+VE_EPS_I_LIMIT,1);}
    if flags&2 {store64(v+VE_EPS_V_LIMIT,1);}
    if flags&4 {store64(v+VE_EPS_DERATE,1);}
    return 1;
}
