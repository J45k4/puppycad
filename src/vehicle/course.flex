import "drive-input.flex";

// Slalom layout in mm. One source for scoring, pilot, instruments and
// world geometry. A 4.06 x 1.90 m plan envelope encloses the EV-1 at trim,
// including mirrors. It follows yaw about the sprung CG, not the rear axle.
global VDR_COUNT=5;
global VDR_FIRST=25000;
global VDR_SPACING=24000;
global VDR_OFFSET=2400;
global VDR_OPEN=2100;
global VDR_CONE=200;
global VDR_EDGE=6500;
global VDR_END=151000;
global VDR_BOX_X=4000;
global VDR_BOX_Y=2200;
global VDR_LENGTH=2030;
global VDR_WIDTH=950;

fn veh_gate_x(i) {return VDR_FIRST+i*VDR_SPACING;}
fn veh_gate_y(i) {if i&1 {return -VDR_OFFSET;}return VDR_OFFSET;}
fn veh_cone_y(i,side) {
    if side {return veh_gate_y(i)-VDR_OPEN;}
    return veh_gate_y(i)+VDR_OPEN;
}
fn veh_course_status(d) {
    let code=load64(d+VDR_STATUS);
    if code==1 {return "finished";}if code==2 {return "cone";}
    if code==3 {return "missed";}if code==4 {return "offCourse";}
    if code==5 {return "overshoot";}if code==6 {return "timeout";}
    return "running";
}
fn veh_drive_m(mm) {return cad_f64_frac(mm,1000);}
fn veh_drive_mm(x) {return f64_to_i64_round(veh_mm(x));}

// Signed distance from the edge of a circular cone base to the closest
// point on the yawed body rectangle, in metres. A hit ends the attempt.
// Cones are course sensors, not impulsive contacts in the suspension solve.
fn veh_cone_gap(d,i,side) {
    let dx=f64_sub(veh_drive_m(veh_gate_x(i)),load64(d+VDR_X));
    let dy=f64_sub(veh_drive_m(veh_cone_y(i,side)),load64(d+VDR_Y));
    let c=load64(d+VDR_COS);let s=load64(d+VDR_SIN);
    let u=f64_sub(cad_f64_abs(veh_pair(c,dx,s,dy)),veh_drive_m(VDR_LENGTH));
    let w=f64_sub(cad_f64_abs(veh_dif(c,dy,s,dx)),veh_drive_m(VDR_WIDTH));
    return f64_sub(f64_sqrt(veh_norm_sq(cad_f64_max(0,u),cad_f64_max(0,w))),veh_drive_m(VDR_CONE));
}
fn veh_course_check(v,d,dt) {
    let x=load64(d+VDR_X);let y=load64(d+VDR_Y);
    let c=cad_f64_abs(load64(d+VDR_COS));let s=cad_f64_abs(load64(d+VDR_SIN));
    let hx=veh_pair(c,veh_drive_m(VDR_LENGTH),s,veh_drive_m(VDR_WIDTH));
    let hy=veh_pair(s,veh_drive_m(VDR_LENGTH),c,veh_drive_m(VDR_WIDTH));
    let front=f64_add(x,hx);let outer=f64_add(cad_f64_abs(y),hy);
    // Include previous gates if the driver turns back. Skip pairs that
    // cannot possibly improve the minimum, even at the nearest corner.
    let k=0;
    while k<VDR_COUNT {
        let dx=cad_f64_abs(f64_sub(x,veh_drive_m(veh_gate_x(k))));
        if f64_le(dx,f64_add(load64(d+VDR_GAP),f64_add(hx,veh_drive_m(VDR_CONE)))) {
            let j=0;
            while j<2 {
                let gap=veh_cone_gap(d,k,j);
                veh_minimum(d+VDR_GAP,gap);
                if f64_le(gap,0) {
                    store64(d+VDR_HIT,1+k*2+j);store64(d+VDR_STATUS,2);return 1;
                }
                j=j+1;
            }
        }
        k=k+1;
    }
    let i=load64(d+VDR_GATES);
    if i<VDR_COUNT {
        let gate=veh_drive_m(veh_gate_x(i));
        if f64_ge(x,gate) && f64_gt(cad_f64_abs(f64_sub(y,veh_drive_m(veh_gate_y(i)))),veh_drive_m(VDR_OPEN)) {
            store64(d+VDR_STATUS,3);return 1;
        }
        // Credit a gate only after the rear corner clears both cone bases.
        if f64_gt(f64_sub(x,hx),f64_add(gate,veh_drive_m(VDR_CONE))) {
            store64(d+VDR_TIMES+i*8,(load64(v+VE_TIME_US)+999)/1000);
            store64(d+VDR_GATES,i+1);
        }
    }
    if f64_gt(outer,veh_drive_m(VDR_EDGE)) || f64_lt(f64_sub(x,hx),f64_from_i64(-6)) {
        store64(d+VDR_STATUS,4);return 1;
    }
    if f64_gt(front,veh_drive_m(VDR_END+VDR_BOX_X)) {store64(d+VDR_STATUS,5);return 1;}
    let holding=load64(d+VDR_BRAKE)>0 && (!load64(v+VE_LOCKING) || load64(v+VE_STICK)==15);
    if holding && i==VDR_COUNT && f64_ge(f64_sub(x,hx),veh_drive_m(VDR_END-VDR_BOX_X))
        && f64_le(outer,veh_drive_m(VDR_BOX_Y)) && f64_le(load64(d+VDR_SPEED),cad_f64_frac(1,10)) {
        store64(d+VDR_STOP_US,load64(d+VDR_STOP_US)+dt);
        if load64(d+VDR_STOP_US)>=500000 {store64(d+VDR_STATUS,1);}
    }else {store64(d+VDR_STOP_US,0);}
    return 1;
}

// Observe accepted solver substeps only. veh_advance also evaluates its
// starting state on each call. Do not double-count time or distance there.
fn veh_course_observe(v,d) {
    let now=load64(v+VE_TIME_US);let dt=now-load64(d+VDR_LAST_US);
    if dt<=0 {return 1;}
    store64(d+VDR_LAST_US,now);
    let body=load64(v+VE_STATE);let pos=body+VS_POS;let vel=body+VS_VEL;
    let yaw=load64(body+VS_EULER+16);let c=f64_cos(yaw);let s=f64_sin(yaw);
    let speed=f64_sqrt(veh_norm_sq(load64(vel),load64(vel+8)));
    veh_acc(d+VDR_DISTANCE,f64_mul(cad_f64_frac(dt,2000000),f64_add(load64(d+VDR_SPEED),speed)));
    store64(d+VDR_SPEED,speed);store64(d+VDR_COS,c);store64(d+VDR_SIN,s);
    let cg=load64(v+VE_CG);
    store64(d+VDR_X,veh_muladd(veh_one_minus(c),cg,load64(pos)));
    store64(d+VDR_Y,f64_sub(load64(pos+8),f64_mul(s,cg)));
    let ax=load64(v+VE_ACCEL);let ay=load64(v+VE_ACCEL+8);
    let along=veh_pair(c,ax,s,ay);let across=veh_dif(c,ay,s,ax);
    veh_peak(d+VDR_PEAK_ACCEL,along);veh_peak(d+VDR_PEAK_DECEL,cad_f64_neg(along));
    veh_peak(d+VDR_PEAK_LAT,cad_f64_abs(across));
    if load64(d+VDR_STATUS) {return 1;}
    return veh_course_check(v,d,dt);
}
