import "profile.flex";

// Continuous guide line through the gate centres, for the driver and the
// optional paint marks. Never constrain the solver to this line.
fn veh_course_line(x) {
    if x<=0 {return 0;}
    let i=0;
    while i<VDR_COUNT && x>veh_gate_x(i) {i=i+1;}
    let left=0;let a=0;let right=VDR_END-10000;let b=0;
    if i {left=veh_gate_x(i-1);a=veh_gate_y(i-1);}
    if i<VDR_COUNT {right=veh_gate_x(i);b=veh_gate_y(i);}
    if x>=right {return b;}
    let theta=f64_mul(cad_f64_pi(),cad_f64_frac(x-left,right-left));
    return a+f64_to_i64_round(f64_mul(cad_f64_frac(b-a,2),veh_one_minus(f64_cos(theta))));
}
fn veh_drive_pilot(v,d) {
    // Pure pursuit in the actual body frame. Look further ahead as the
    // car accelerates. The gain allows for steering compliance and slip.
    let x=veh_drive_mm(load64(d+VDR_X));let y=veh_drive_mm(load64(d+VDR_Y));
    let speed=veh_drive_mm(load64(d+VDR_SPEED));
    let look=4100+speed/5;
    let offset=veh_course_line(x+look)-y;
    let across=veh_dif(load64(d+VDR_COS),veh_drive_m(offset),load64(d+VDR_SIN),veh_drive_m(look));
    let base=f64_sub(load64(veh_axle(v,0)+VA_X),load64(veh_axle(v,2)+VA_X));
    let r2=veh_norm_sq(veh_drive_m(look),veh_drive_m(offset));
    let angle=f64_atan2(f64_mul(cad_f64_frac(5,2),f64_mul(base,across)),r2);
    // Pure pursuit asks for a road angle. Convert it to a shaft demand
    // using the linkage derivative at straight ahead, before compliance.
    let gain=load64(veh_axle(v,0)+VA_STEER_GAIN);
    let wheel=veh_drive_mm(f64_div(angle,f64_mul(gain,load64(v+VE_MAX_STEER))));
    // Approach, lift and brake for the tighter transitions, then accelerate
    // down the exit. Close the final stop on measured kinetic speed and
    // remaining distance. Never set speed directly or teleport to the box.
    let target=10100;
    if x>=26000 && x<54000 {target=7100;}
    else if x>=54000 && x<78000 {target=9300;}
    else if x>=78000 && x<104000 {target=7350;}
    let remaining=VDR_END-x;
    let error=target-speed;let gas=0;let brake=0;
    if remaining<=speed*speed/6600+speed/5 || remaining<1500 {store64(d+VDR_STOPPING,1);}
    if load64(d+VDR_STOPPING) {
        let room=puppy_limit(remaining-speed/16,200,VDR_END);
        brake=puppy_limit(speed*speed/(2*room)*1000/6550-14,160,950);
        if speed<850 {brake=400;}
    }else if error< -120 {brake=puppy_limit(-error/6,0,650);}
    else if error>=0 {gas=puppy_limit(82+error/2,0,1000);}
    return veh_drive_demand(d,wheel,gas,brake);
}

fn veh_drive_field(row,key,prev,lo) {
    if !j_get(row,key) {return prev;}
    return veh_drive_mm(veh_param(row,0,key,lo,1));
}
fn veh_drive_record(d,rows) {
    if j_kind(rows)!=3 {return cg_fail("Expected an array of course controls");}
    let count=cg_j_count(rows);
    if count>6000 {return cg_fail("Expected at most 6000 course controls");}
    let records=veh_zero((count+1)*32);store64(d+VDR_RECORD,records);
    let row=pc_first(rows);let last=-1;let steer=0;let gas=0;let brake=0;
    while row && !cg_error {
        if !veh_options(row,"timeMs steering accelerator brake") {return 0;}
        let ms=veh_size(row,0,"timeMs",-1,0,60000);
        if ms<=last || ms%VDR_PERIOD {return cg_fail("Course controls require increasing timeMs on 10 ms ticks");}
        steer=veh_drive_field(row,"steering",steer,-1);
        gas=veh_drive_field(row,"accelerator",gas,0);
        brake=veh_drive_field(row,"brake",brake,0);
        store64(records,ms);veh_put3(records+8,steer,gas,brake);
        records=records+32;last=ms;row=load64(row+24);
    }
    store64(records,60001);return !cg_error;
}
fn veh_drive_new(v,source,rows) {
    if load64(v+VE_SECTION) {return cg_fail("Driving requires a complete vehicle, not a single corner");}
    let d=veh_zero(VDR_BYTES);store64(d+VDR_SOURCE,source);
    if source==2 && !veh_drive_record(d,rows) {return 0;}
    store64(d+VDR_COS,cad_f64_one());
    store64(d+VDR_GAP,f64_from_i64(1000));
    store64(v+VE_DRIVER,d);store64(v+VE_TRACK,1);store64(v+VE_STEER_INPUT,1);
    store64(v+VE_ROAD_VIEW,0);
    veh_course_check(v,d,0);
    return d;
}
// Digital steering takes smaller steps with speed. Releasing the key
// requests centre through the same rate-limited column. A pointer or an
// analog steering axis can still request the whole rack at any speed.
// keys = left 1, right 2, accelerator 4, brake 8. axis 1..3 overrides
// the corresponding digital channel while the pointer is held.
fn veh_drive_manual(d,keys,axis,value) {
    let target=0;let gas=0;let brake=0;
    if keys&1 {target=target+1000;}
    if keys&2 {target=target-1000;}
    if keys&4 {gas=1000;}
    if keys&8 {brake=1000;}
    let last=load64(d+VDR_COMMAND);
    let rate=puppy_limit(12-veh_drive_mm(load64(d+VDR_SPEED))/1200,4,12);
    if target*last<0 {rate=14;}
    let steer=last+puppy_limit(target-last,-rate,rate);
    if !target {steer=0;}
    if axis==1 {steer=value;}
    if axis==2 {gas=value;}
    if axis==3 {brake=value;}
    return veh_drive_demand(d,steer,gas,brake);
}
fn veh_drive_advance(v,target_ms) {
    let d=load64(v+VE_DRIVER);let ms=load64(v+VE_TIME_US)/1000;
    if !d || target_ms<ms || target_ms>60000 || target_ms%VDR_PERIOD {
        return cg_fail("Driving advances in 10 ms ticks up to 60000 ms");
    }
    while ms<target_ms && !load64(d+VDR_STATUS) {
        if load64(d+VDR_SOURCE)==1 {veh_drive_pilot(v,d);}
        else if load64(d+VDR_SOURCE)==2 {
            let at=load64(d+VDR_RECORD);
            if load64(at)==ms {
                m_copy(d+VDR_COMMAND,at+8,24);store64(d+VDR_RECORD,at+32);
            }
        }
        veh_drive_actuate(v,d);
        ms=ms+VDR_PERIOD;
        if !veh_advance(v,ms) {return 0;}
        if ms>=60000 && !load64(d+VDR_STATUS) {store64(d+VDR_STATUS,6);}
    }
    return v;
}
