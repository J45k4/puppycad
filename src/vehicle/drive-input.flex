import "model.flex";

// The manual driver, recorded controls and course pilot all feed this
// actuator model. Nothing here writes a body pose, a velocity or a tire
// force. Evaluate the same command at every RK stage and event retry.
global VDR_PERIOD=10;           // ms
global VDR_START=0;
global VDR_C0=8;                // crank angle coefficients in normalized time
global VDR_C1=16;
global VDR_C2=24;
global VDR_C3=32;
global VDR_DRIVE0=40;
global VDR_DRIVE1=48;
global VDR_BRAKE0=56;
global VDR_BRAKE1=64;
global VDR_WHEEL=72;            // three most recent slew-limited demands
global VDR_GAS=96;              // per mille of pedal travel
global VDR_BRAKE=104;
global VDR_COMMAND=112;         // requested steering, accelerator, brake
global VDR_SOURCE=136;          // 0 live, 1 pilot, 2 recorded
global VDR_RECORD=144;
global VDR_STATUS=152;
global VDR_GATES=160;
global VDR_STOP_US=168;
global VDR_GAP=176;
global VDR_HIT=184;
global VDR_DISTANCE=192;
global VDR_SPEED=200;
global VDR_X=208;               // position of the assembly datum in road axes
global VDR_Y=216;
global VDR_COS=224;
global VDR_SIN=232;
global VDR_PEAK_ACCEL=240;
global VDR_PEAK_DECEL=248;
global VDR_PEAK_LAT=256;
global VDR_TIMES=264;           // five gate completion times
global VDR_STOPPING=304;
global VDR_LAST_US=312;
global VDR_BYTES=320;

fn veh_drive_input(d,t,out) {
    let hz=f64_from_i64(1000/VDR_PERIOD);
    let u=cad_f64_clamp(f64_mul(f64_sub(t,load64(d+VDR_START)),hz),0,cad_f64_one());
    let a=load64(d+VDR_C0);let b=load64(d+VDR_C1);let c=load64(d+VDR_C2);let e=load64(d+VDR_C3);
    let turn=veh_muladd(u,veh_muladd(u,veh_muladd(u,e,c),b),a);
    let k=f64_mul(f64_from_i64(3),e);let twice=f64_add(c,c);
    let rate=veh_muladd(u,veh_muladd(u,k,twice),b);
    let acc=veh_muladd(u,f64_add(k,k),twice);
    veh_put3(out,turn,f64_mul(hz,rate),f64_mul(veh_sq(hz),acc));
    store64(out+24,veh_pair(veh_one_minus(u),load64(d+VDR_DRIVE0),u,load64(d+VDR_DRIVE1)));
    store64(out+32,veh_pair(veh_one_minus(u),load64(d+VDR_BRAKE0),u,load64(d+VDR_BRAKE1)));
    // No rig posts in course mode. VE_INPUT is zero-initialized.
    return out;
}

// When wheel inertia is modeled, limit the change in handwheel speed
// to 60 deg/s per 10 ms control tick. For each possible stopping time
// k, the next k moves cover at least k*u - k*(k-1)*a/2 at speed u.
// The tightest bound lets a driver brake before the target, including
// either lock. A reversal takes time even with an ideal angle source.
fn veh_drive_hand_step(distance,previous,limit) {
    let change=f64_div(limit,f64_from_i64(10));
    let speed=limit;let k=1;
    while k<=10 {
        let stopping=veh_muladd(cad_f64_frac(k-1,2),change,f64_div(cad_f64_abs(distance),f64_from_i64(k)));
        speed=cad_f64_min(speed,stopping);k=k+1;
    }
    if f64_lt(distance,0) {speed=cad_f64_neg(speed);}
    return cad_f64_clamp(speed,f64_sub(previous,change),f64_add(previous,change));
}

// A uniform cubic B-spline keeps angle, rate and acceleration continuous
// across input ticks, including a sudden reversal or keyboard release.
// Its convex hull also respects the profile's steering lock. Left is +Y.
fn veh_drive_column(v,d,request) {
    let p=d+VDR_WHEEL;let a=load64(p);let b=load64(p+8);let c=load64(p+16);
    let limit=load64(v+VE_MAX_STEER);
    let target=f64_mul(limit,cad_f64_frac(request,1000));
    // 15:1 handwheel to crank, up to 600 degrees per second at the rim.
    let delta=veh_rad(cad_f64_frac(600*VDR_PERIOD,1000*VEH_COLUMN_RATIO));
    let move=cad_f64_clamp(f64_sub(target,c),cad_f64_neg(delta),delta);
    if load64(v+VE_EPS) {move=veh_drive_hand_step(f64_sub(target,c),f64_sub(c,b),delta);}
    let end=cad_f64_clamp(f64_add(c,move),cad_f64_neg(limit),limit);
    let sixth=cad_f64_frac(1,6);
    let diff=f64_sub(b,c);
    store64(d+VDR_C0,f64_mul(sixth,veh_muladd(f64_from_i64(4),b,f64_add(a,c))));
    store64(d+VDR_C1,f64_mul(cad_f64_half(),f64_sub(c,a)));
    store64(d+VDR_C2,f64_mul(cad_f64_half(),f64_sub(f64_sub(a,b),diff)));
    store64(d+VDR_C3,f64_mul(sixth,veh_muladd(f64_from_i64(3),diff,f64_sub(end,a))));
    return veh_put3(p,b,c,end);
}

fn veh_drive_demand(d,steer,gas,brake) {
    return veh_put3(d+VDR_COMMAND,puppy_limit(steer,-1000,1000),puppy_limit(gas,0,1000),puppy_limit(brake,0,1000));
}
fn veh_drive_pedal(from,to,rise,fall) {
    return from+puppy_limit(to-from,-fall*VDR_PERIOD,rise*VDR_PERIOD);
}
fn veh_drive_actuate(v,d) {
    store64(d+VDR_START,cad_f64_frac(load64(v+VE_TIME_US),1000000));
    let cmd=d+VDR_COMMAND;
    veh_drive_column(v,d,load64(cmd));
    let gas=veh_drive_pedal(load64(d+VDR_GAS),load64(cmd+8),3,6);
    let brake=veh_drive_pedal(load64(d+VDR_BRAKE),load64(cmd+16),6,8);
    // Brake priority. Unwind drive before building pressure, even for
    // simultaneous key presses. Reapply torque through the pedal ramp.
    if brake {gas=0;}
    store64(d+VDR_GAS,gas);store64(d+VDR_BRAKE,brake);
    let old=load64(d+VDR_DRIVE1);let pressure=load64(d+VDR_BRAKE1);
    store64(d+VDR_DRIVE0,old);store64(d+VDR_BRAKE0,pressure);
    let capacity=cad_f64_frac(3200*brake,1000);
    if f64_gt(old,0) {capacity=0;}
    store64(d+VDR_BRAKE1,capacity);
    // Representative single-speed rear drive. Above base speed, limit
    // mechanical power using actual axle speed, including wheel slip.
    let spin=load64(v+VE_STATE)+VS_SPIN;
    let omega=cad_f64_abs(f64_mul(cad_f64_half(),f64_add(load64(spin+16),load64(spin+24))));
    let available=f64_div(f64_from_i64(75000),cad_f64_max(f64_from_i64(50),omega));
    let opening=cad_f64_frac(gas*(1000+gas),2000000);
    if f64_gt(pressure,0) {opening=0;}
    store64(d+VDR_DRIVE1,f64_mul(opening,available));
    return 1;
}
