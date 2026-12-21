import "brakes.flex";
import "course.flex";

fn veh_corner_balance(v,s,i,input,R,gravity,M,rhs,out) {
    let a=veh_axle(v,i);let g=veh_corner(v,i);let mass=load64(a+VA_MASS);
    let rel=m_take(24);let curve=m_take(24);let qd=load64(s+VS_RATE+i*8);
    if !veh_kinematics(a,i,load64(s+VS_TRAVEL+i*8),qd,veh_crank(v,s),g,rel,curve) {return 0;}
    let r=veh_sub(g+VG_HUB,v+VE_CG);let omega=s+VS_ANG;
    let spin=load64(s+VS_SPIN+i*8);
    let turn=veh_cross(omega,r);
    let bias=veh_add(curve,veh_cross(omega,veh_add(turn,veh_scale(rel,cad_f64_two()))));
    let pos=veh_add(veh_add(s+VS_POS,v+VE_CG),veh_rotate(R,r));
    let vel=veh_add(s+VS_VEL,veh_rotate(R,veh_add(turn,rel)));
    let patch=m_take(24);let axis=veh_axis(i,g);
    let carrier=veh_add(omega,g+VC_W);
    if load64(v+VE_STICK)&(1<<i) {
        spin=veh_dot(carrier,axis);store64(s+VS_SPIN+i*8,spin);
    }
    let tire=veh_tire(v,i,g,pos,vel,R,axis,spin,carrier,input,patch,s,out);
    if !tire {return 0;}
    let force=veh_add(tire,veh_scale(veh_sub(gravity,bias),mass));
    let jac=m_take(192);let one=cad_f64_one();
    veh_put3(jac,one,0,0);veh_put3(jac+24,0,one,0);veh_put3(jac+48,0,0,one);
    let j=0;while j<3 {m_copy(jac+72+j*24,veh_cross(jac+j*24,r),24);j=j+1;}
    m_copy(jac+144,g+VC_J,24);if i<2 {m_copy(jac+168,g+VC_JS,24);}
    veh_mass_row(M,rhs,i,jac,force,mass);
    let support=veh_suspension(v,a,i,g,s,qd,out);
    if cg_error {return 0;}
    veh_acc(rhs+48+i*8,cad_f64_neg(support));
    if load64(a+VA_DROP) {
        if !veh_drop_balance(v,a,i,g,s,gravity,R,M,rhs,out,jac) {return 0;}
    }else if load64(a+VA_LEVER_I) {veh_bar_balance(a,i,g,s,rhs,out);}

    let moment=veh_add(veh_cross(patch,tire),veh_scale(veh_unrotate(R,g+VC_NORMAL),load64(g+VC_TIRE_MZ)));
    let spin_acc=veh_wheel_accel(v,i,a,g,input,spin,veh_dot(moment,axis));
    if load64(v+VE_LOCKING) && ((load64(v+VE_STICK)&(1<<i)) || f64_gt(load64(g+VC_BRAKE_CAP),0)) {
        veh_brake_row(v,s,a,g,i,axis,M,rhs);
    }
    veh_acc(out+VS_DRIVE_J,f64_mul(load64(g+VC_DRIVE),f64_sub(spin,veh_dot(omega,axis))));
    veh_acc(out+VS_ROLL_J,f64_mul(load64(g+VC_ROLLING),spin));
    veh_acc(out+VS_BRAKE_J,f64_mul(load64(g+VC_BRAKE),load64(g+VC_BEARING_SPEED)));
    store64(out+VS_ROT+i*8,load64(g+VC_BEARING_SPEED));
    store64(out+VS_SPIN+i*8,spin_acc);
    // Transfer the contact-patch moment less the rate of change of wheel
    // spin angular momentum to the chassis. In particular braking at the
    // contact patch produces a nose-down moment even at constant wheel speed.
    let transverse=load64(a+VA_TRANSVERSE_I);let axial=load64(a+VA_SPIN_I);
    let axis_rate=veh_cross(carrier,axis);
    let gyro=veh_dif(axial,spin,transverse,veh_dot(carrier,axis));
    let external=veh_sub(moment,veh_scale(axis,load64(g+VC_ROLLING)));
    let reaction=veh_sub(external,veh_add(veh_scale(axis,f64_mul(axial,spin_acc)),veh_scale(axis_rate,gyro)));
    if f64_gt(transverse,0) {
        veh_rotor_mass(M,i,g,axis,jac,transverse);
        let bias_w=veh_perp(veh_add(g+VC_W_BIAS,veh_cross(omega,g+VC_W)),axis);
        reaction=veh_sub(reaction,veh_scale(bias_w,transverse));
        store64(g+VC_TRANSVERSE_W2,veh_dot(axis_rate,axis_rate));
    }
    veh_acc3(rhs+24,reaction);
    // Brake reaction loads the carrier. The rear motor housing reacts on
    // the sprung body, so its torque is removed from the arm's reaction.
    let upright_moment=veh_add(reaction,veh_scale(axis,load64(g+VC_DRIVE)));
    veh_acc(rhs+48+i*8,veh_dot(g+VC_WQ,upright_moment));
    if i<2 {
        let stop=veh_knuckle_stop(v,g,out);
        veh_acc(rhs+48+i*8,f64_mul(load64(g+VC_STEER_Q),stop));
        veh_acc(rhs+80,veh_muladd(load64(g+VC_STEER_S),stop,veh_dot(g+VC_WS,upright_moment)));
    }
    return 1;
}

fn veh_solve_steering(v,s,M,rhs,out) {
    let input=load64(v+VE_INPUT);let row=M+VD_GEAR_ROW;
    let inertia=load64(v+VE_GEAR_I);
    if inertia {
        let rate=load64(s+VS_STEER_RATE);
        let torque=veh_steering_torque(v,f64_sub(veh_gear_input(v,s),load64(s+VS_STEER)));
        let drag=f64_mul(load64(v+VE_GEAR_C),rate);
        let applied=f64_sub(torque,drag);
        // The spinning output's absolute speed is yaw rate + relative
        // crank rate. Motor and housing torques form an internal pair.
        veh_acc(M+5*VD_DIAG,inertia);veh_acc(row+40,inertia);veh_acc(row+80,inertia);
        let h=f64_mul(inertia,f64_add(load64(s+VS_ANG+16),rate));
        veh_acc3(rhs+24,veh_cross(veh_xyz(0,0,h),s+VS_ANG));
        veh_acc(rhs+80,applied);
        if !veh_solve(M,rhs,11) {return 0;}
        let accel=load64(rhs+80);
        store64(out+VS_STEER,rate);store64(out+VS_STEER_RATE,accel);
        if load64(v+VE_EPS) {veh_eps_balance(v,s,out,torque);}
        else {store64(out+VS_STEER_J,f64_mul(torque,load64(input+8)));}
        veh_acc(out+VS_COLUMN_J,f64_mul(rate,drag));
        store64(v+VE_GEAR_TORQUE,torque);store64(v+VE_GEAR_ACCEL,accel);
        store64(v+VE_GEAR_LOAD,f64_sub(applied,f64_mul(inertia,f64_add(load64(rhs+40),accel))));
    }else {
        let accel=load64(input+16);
        let k=0;
        while k<10 {
            veh_acc(rhs+k*8,cad_f64_neg(f64_mul(load64(row+k*8),accel)));
            k=k+1;
        }
        if !veh_solve(M,rhs,10) {return 0;}
        let reaction=f64_sub(veh_muladd(load64(row+80),accel,cad_la_dot(row,rhs,10)),load64(rhs+80));
        store64(v+VE_GEAR_TORQUE,reaction);store64(v+VE_GEAR_LOAD,reaction);store64(v+VE_GEAR_ACCEL,accel);
        store64(out+VS_STEER_J,f64_mul(reaction,load64(input+8)));
    }
    return 1;
}

fn veh_equations(v,s,t,out) {return veh_evaluate(v,s,t,out,0);}
fn veh_evaluate(v,s,t,out,impact) {
    if load64(v+VE_CONTACTS) {veh_prepare_stops(v,s);}
    let roll=load64(s+VS_EULER);let pitch=load64(s+VS_EULER+8);
    if f64_gt(cad_f64_abs(roll),cad_f64_one()) || f64_gt(cad_f64_abs(pitch),cad_f64_one()) {
        return cg_fail("Vehicle exceeded the upright model's roll or pitch range");
    }
    let R=veh_rotation(roll,pitch,load64(s+VS_EULER+16));
    let input=veh_inputs(v,t,load64(v+VE_INPUT));
    cad_la_zero(out,VS_BYTES/8);
    let M=veh_zero(VD_SIZE*VD_STRIDE);let rhs=veh_zero(VD_STRIDE);
    let mass=load64(v+VE_MASS);let gravity=veh_scale(R+48,cad_f64_neg(load64(v+VE_GRAVITY)));
    let angular=m_take(24);
    let i=0;
    while i<3 {
        let inertia=load64(v+VE_INERTIA+i*8);
        store64(M+i*VD_DIAG,mass);store64(M+(i+3)*VD_DIAG,inertia);
        store64(angular+i*8,f64_mul(inertia,load64(s+VS_ANG+i*8)));
        i=i+1;
    }
    let u=veh_unrotate(R,s+VS_VEL);
    let drag=f64_mul(load64(v+VE_AERO),f64_sqrt(veh_norm_sq(load64(u),load64(u+8))));
    store64(out+VS_DRAG_J,f64_mul(drag,veh_norm_sq(load64(u),load64(u+8))));
    if load64(v+VE_SHELL) {veh_shell_balance(load64(v+VE_SHELL),s+VS_ANG,gravity,M,rhs);}
    else {
        m_copy(rhs,veh_scale(gravity,mass),24);
        m_copy(rhs+24,veh_cross(angular,s+VS_ANG),24);
    }
    veh_acc(rhs,cad_f64_neg(f64_mul(drag,load64(u))));
    veh_acc(rhs+8,cad_f64_neg(f64_mul(drag,load64(u+8))));
    i=0;
    while i<4 {
        if !veh_corner_balance(v,s,i,input,R,gravity,M,rhs,out) {
            return cg_fail("Suspension linkage cannot close at the requested travel and steering angle");
        }
        i=i+1;
    }
    if !veh_solve_steering(v,s,M,rhs,out) {return cg_fail("Vehicle mass matrix is singular or non-finite");}
    i=0;
    while i<4 {
        if load64(veh_axle(v,i)+VA_LEVER_I) {
            veh_acc(out+VS_BAR_RATE+i*8,cad_f64_neg(cad_la_dot(veh_corner(v,i)+VC_BAR_COUPLING,rhs,10)));
        }
        i=i+1;
    }
    if (load64(v+VE_HELD) || impact) && !veh_stop_balance(v,s,M,rhs,out,impact,t) {return 0;}
    if load64(v+VE_LOCKING) && !impact {veh_brake_balance(v,rhs,out);}
    m_copy(out+VS_POS,s+VS_VEL,24);
    veh_euler_rate(s+VS_EULER,s+VS_ANG,out+VS_EULER);
    m_copy(out+VS_VEL,veh_rotate(R,rhs),24);m_copy(out+VS_ANG,rhs+24,24);
    m_copy(out+VS_TRAVEL,s+VS_RATE,32);m_copy(out+VS_RATE,rhs+48,32);
    return 1;
}
fn veh_peak(p,x) {if f64_gt(x,load64(p)) {store64(p,x);}return 1;}
fn veh_minimum(p,x) {if f64_lt(x,load64(p)) {store64(p,x);}return 1;}

// Accumulate actual time unloaded or with locked brakes. Use integer nanoseconds
// for adjacent event boundaries so splitting or resampling never loses a
// fraction of a step. Each scene owns bounded wheel logs.
fn veh_init_logs(v) {
    let i=0;
    while i<4 {
        let g=veh_corner(v,i);
        store64(g+VC_LIFT_LOG+VI_DATA,m_take(VEH_INTERVAL_RECORDS*16));
        if load64(v+VE_LOCKING) {store64(g+VC_HOLD_LOG+VI_DATA,m_take(VEH_INTERVAL_RECORDS*16));}
        if load64(v+VE_CONTACTS)&(1<<i) {store64(g+VC_HIT_LOG,m_take(VEH_HIT_RECORDS*VEH_HIT_BYTES));}
        i=i+1;
    }
    return 1;
}
fn veh_free_mask(v) {
    let mask=0;let i=0;
    while i<4 {
        if !f64_gt(load64(veh_corner(v,i)+VC_LOAD),0) {mask=mask|(1<<i);}
        i=i+1;
    }
    return mask;
}
fn veh_log_intervals(v,mask,start,end,record,total) {
    let lo=veh_ns(start);let hi=veh_ns(end);if hi<=lo {return 1;}
    let i=0;
    while mask {
        if mask&1 {
            let g=veh_corner(v,i);
            store64(g+total,load64(g+total)+hi-lo);
            let d=g+record;let n=load64(d+VI_COUNT);let log=load64(d+VI_DATA);
            if !n || load64(d+VI_LAST)!=lo {
                if log && n<VEH_INTERVAL_RECORDS {store64(log+n*16,lo);}
                n=n+1;store64(d+VI_COUNT,n);
            }
            store64(d+VI_LAST,hi);
            if log && n<=VEH_INTERVAL_RECORDS {store64(log+(n-1)*16+8,hi);}
        }
        mask=mask>>1;i=i+1;
    }
    return 1;
}

// Observe accepted states only, including the initial and final instants.
// Peak and contact-loss checks are independent of the requested log interval.
fn veh_observe(v,s,d) {
    if !load64(v+VE_STEPS) {store64(v+VE_ENERGY_START,veh_energy(v,s,0));}
    m_copy(v+VE_ACCEL,d+VS_VEL,24);m_copy(v+VE_ANG_ACCEL,d+VS_ANG,24);
    if load64(v+VE_DRIVER) {veh_course_observe(v,load64(v+VE_DRIVER));}
    veh_peak(v+VE_MAX_BODY_SPEED,f64_sqrt(veh_norm_sq(load64(s+VS_VEL),load64(s+VS_VEL+8))));
    veh_peak(v+VE_MAX_AZ,cad_f64_abs(load64(d+VS_VEL+16)));
    veh_peak(v+VE_MAX_ROLL,cad_f64_abs(load64(s+VS_EULER)));
    veh_peak(v+VE_MAX_PITCH,cad_f64_abs(load64(s+VS_EULER+8)));
    veh_peak(v+VE_GEAR_PEAK,cad_f64_abs(load64(v+VE_GEAR_TORQUE)));
    if load64(v+VE_EPS) {veh_eps_observe(v,s);}
    veh_peak(v+VE_GEAR_LAG,cad_f64_abs(f64_sub(veh_requested_angle(v,s),load64(veh_crank(v,s)))));
    let flags=load64(v+VE_LIMITS);let i=0;
    while i<4 {
        let g=veh_corner(v,i);let a=veh_axle(v,i);
        let load=load64(g+VC_LOAD);let dz=load64(g+VC_DZ);let stroke=load64(g+VG_STROKE);
        store64(g+VC_QACC,load64(d+VS_RATE+i*8));
        if !load64(v+VE_STEPS) {store64(g+VC_MIN_LOAD,load);}
        veh_peak(g+VC_TIRE_MZ_PEAK,cad_f64_abs(load64(g+VC_TIRE_MZ)));
        veh_peak(g+VC_PEAK_LOAD,load);veh_minimum(g+VC_MIN_LOAD,load);
        veh_peak(g+VC_MAX_TRAVEL,dz);veh_minimum(g+VC_MIN_TRAVEL,dz);
        veh_peak(g+VC_MAX_STROKE,stroke);veh_minimum(g+VC_MIN_STROKE,stroke);
        veh_peak(g+VC_MAX_SPEED,cad_f64_abs(load64(g+VC_SPEED)));
        veh_peak(g+VC_MAX_STOP,cad_f64_abs(load64(g+VC_STOP)));
        veh_peak(g+VC_MAX_TIRE,load64(g+VC_DEFL));
        if load64(g+VC_PATCH_COUNT)>load64(v+VE_MAX_PATCHES) {store64(v+VE_MAX_PATCHES,load64(g+VC_PATCH_COUNT));}
        veh_peak(v+VE_MAX_STEER_ERROR,load64(g+VG_ERROR));
        if load64(a+VA_HAS_BAR) {
            if load64(a+VA_LEVER_I) {
                veh_peak(g+VC_LINK_STRETCH_MAX,cad_f64_abs(load64(g+VC_LINK_STRETCH)));
                if f64_le(load64(g+VC_LINK_ARM),0) {
                    if !load64(g+VC_TOGGLE_FIRST) {store64(g+VC_TOGGLE_FIRST,load64(v+VE_TIME_US)+1);}
                    flags=flags|256;
                }
                if load64(a+VA_MIN_LEVER) {
                    if !load64(v+VE_STEPS) {store64(g+VC_MIN_GAP,load64(g+VC_PLANE_GAP));}
                    veh_minimum(g+VC_MIN_GAP,load64(g+VC_PLANE_GAP));
                    veh_peak(g+VC_PEAK_PLANE,load64(g+VC_PLANE_FORCE));
                    if load64(g+VC_HIT_COUNT) {flags=flags|128;}
                }
                if load64(a+VA_WISH) {
                    let map=load64(a+VA_WISH);let q=load64(s+VS_TRAVEL+i*8);
                    if f64_lt(q,load64(map+VW_MIN_Q)) || f64_gt(q,load64(map+VW_MAX_Q)) {flags=flags|1024;}
                    let angle=load64(g+VC_BAR_ANGLE);
                    let margin=cad_f64_min(f64_sub(angle,load64(g+VC_BOUND)),f64_sub(load64(g+VC_UPPER),angle));
                    if !load64(v+VE_STEPS) {store64(g+VC_BAR_MARGIN,margin);}
                    veh_minimum(g+VC_BAR_MARGIN,margin);
                    veh_peak(g+VC_PEAK_PLANE,load64(g+VC_PLANE_FORCE));
                    if load64(g+VC_HIT_COUNT) {flags=flags|512;}
                }
                veh_peak(g+VC_MAX_TWIST,cad_f64_abs(load64(g+VC_TWIST)));
                veh_peak(g+VC_MAX_TORSION,cad_f64_abs(load64(g+VC_TORSION)));
            }else {store64(g+VC_BAR_ANGLE,veh_bar_angle(a,g));}
            veh_peak(g+VC_BAR_MAX,cad_f64_abs(load64(g+VC_BAR_ERROR)));
            veh_peak(g+VC_MAX_LINK_FORCE,cad_f64_abs(load64(g+VC_LINK_FORCE)));
            if f64_gt(load64(g+VC_BAR_MAX),cad_f64_frac(1,1000000000)) {
                if !load64(g+VC_LINK_FIRST) {
                    store64(g+VC_LINK_FIRST,load64(v+VE_TIME_US)+1);
                    store64(g+VC_LINK_TRAVEL,dz);
                }
                flags=flags|32;
            }
        }
        if !f64_gt(load,0) || load64(g+VC_LIFT_NS) {flags=flags|1;}
        veh_joint_demand(a,i,g);
        if f64_gt(load64(a+VA_SOLID),0) && f64_ge(f64_add(load64(a+VA_SOLID),stroke),f64_sub(load64(a+VA_COIL_TOP),load64(a+VA_COIL_BOTTOM))) {flags=flags|64;}
        if f64_gt(stroke,load64(a+VA_STROKE)) {flags=flags|2;}
        if f64_lt(stroke,cad_f64_neg(load64(a+VA_DROOP))) {flags=flags|4;}
        if !f64_gt(load64(g+VC_SPRING),0) {flags=flags|8;}
        if i<2 {
            veh_peak(g+VC_ANGLE_PEAK,cad_f64_abs(load64(g+VC_KNUCKLE_ANGLE)));
            veh_peak(g+VC_STOP_PEAK,cad_f64_abs(load64(g+VC_STOP_TORQUE)));
            if f64_gt(cad_f64_abs(load64(g+VC_STOP_OFFSET)),cad_f64_frac(1,1000000000)) {
                if !load64(g+VC_STEER_FIRST) {store64(g+VC_STEER_FIRST,load64(v+VE_TIME_US)+1);}
                flags=flags|16;
            }
        }
        i=i+1;
    }
    store64(v+VE_LIMITS,flags);
    return 1;
}
fn veh_stage(s,k,h,temp) {
    let j=0;
    while j<VS_BYTES {store64(temp+j,veh_muladd(h,load64(k+j),load64(s+j)));j=j+8;}
    return temp;
}
// A trial step has no side effects on the integrated state or event log.
// Reuse scratch between root-finding probes as well as accepted steps.
fn veh_trial(v,s,t,dt,finish,k1,next) {
    let k2=k1+VS_BYTES;let k3=k2+VS_BYTES;let k4=k3+VS_BYTES;let temp=k4+VS_BYTES;
    let half=f64_mul(dt,cad_f64_half());let mid=f64_add(t,half);
    let sixth=f64_div(dt,f64_from_i64(6));
    let mark=m_mark();
    if !veh_equations(v,veh_stage(s,k1,half,temp),mid,k2)
        || !veh_equations(v,veh_stage(s,k2,half,temp),mid,k3)
        || !veh_equations(v,veh_stage(s,k3,dt,temp),finish,k4) {m_reset(mark);return 0;}
    let j=0;
    while j<VS_BYTES {
        let outer=f64_add(load64(k1+j),load64(k4+j));
        let inner=f64_add(load64(k2+j),load64(k3+j));
        let x=veh_muladd(sixth,veh_muladd(cad_f64_two(),inner,outer),load64(s+j));
        if !f64_is_finite(x) {m_reset(mark);return cg_fail("Non-finite vehicle state");}
        store64(next+j,x);j=j+8;
    }
    m_reset(mark);return 1;
}
// A probe has already evaluated the bounds at the endpoint. Return
// lower crossings in bits 0..3, upper crossings in bits 4..7. The small
// angular tolerance avoids re-triggering at a just-released contact.
fn veh_crossed(v,s,adjacent) {
    let mask=load64(v+VE_CONTACTS)&(15^load64(v+VE_HELD));let i=0;let hit=0;
    let tol=cad_f64_frac(1,100000000000000);
    // Once a strike has been located, include other closing contacts
    // within 5e-14 rad at the same instant. Round-off can otherwise split
    // a symmetric strike into alternating impulses a few ps apart.
    if adjacent {tol=cad_f64_frac(-5,100000000000000);}
    while mask {
        if mask&1 {
            let g=veh_corner(v,i);let angle=load64(s+VS_BAR+i*8);
            let rate=load64(s+VS_BAR_RATE+i*8);let speed=load64(s+VS_RATE+i*8);
            if f64_lt(angle,f64_sub(load64(g+VC_BOUND),tol))
                && (!adjacent || f64_lt(rate,f64_mul(load64(g+VC_BOUND+8),speed))) {hit=hit|(1<<i);}
            if load64(veh_axle(v,i)+VA_WISH) && f64_gt(angle,f64_add(load64(g+VC_UPPER),tol))
                && (!adjacent || f64_gt(rate,f64_mul(load64(g+VC_UPPER+8),speed))) {
                hit=hit|(16<<i);
            }
        }
        i=i+1;mask=mask>>1;
    }
    return hit;
}
// Return the unloaded tire mask at the integrated endpoint, 16 for a
// stop impact or release, or -1 on failure. Keep the final derivative
// next to k1 for reuse. All probes overwrite only ephemeral solver data.
fn veh_probe(v,s,t,dt,finish,k1,next,free) {
    store64(v+VE_FREE_TIRES,free);
    let ok=veh_trial(v,s,t,dt,finish,k1,next);
    store64(v+VE_FREE_TIRES,0);
    if !ok {return -1;}
    let mark=m_mark();
    ok=veh_equations(v,next,finish,k1+VS_BYTES);
    m_reset(mark);if !ok {return -1;}
    if load64(v+VE_RELEASE) || veh_crossed(v,next,0) || (load64(v+VE_LOCKING) && veh_brake_crossing(v)) {return 16;}
    return veh_free_mask(v);
}
fn veh_apply_stops(v,s,hit,k1) {
    let changes=veh_crossed(v,s,0);
    if changes {changes=changes|veh_crossed(v,s,1);}
    let held=load64(v+VE_HELD)&(15^load64(v+VE_RELEASE));
    store64(v+VE_HELD,held);
    store64(v+VE_UPPER,(load64(v+VE_UPPER)&held)|(changes>>4));
    let mask=(changes&15)|(changes>>4);let j=0;
    while j<4 {
        if mask&(1<<j) {store64(s+VS_BAR+j*8,load64(veh_bound(v,j)));}
        j=j+1;
    }
    let mark=m_mark();
    // A finite brake torque cannot transfer an instantaneous impulse.
    // Re-evaluate the bearing velocities after the hardware impact.
    if mask {store64(v+VE_STICK,0);}
    if mask && !veh_evaluate(v,s,hit,k1,mask) {m_reset(mark);return 0;}
    let ok=veh_equations(v,s,hit,k1);
    if ok && load64(v+VE_LOCKING) {ok=veh_brake_settle(v,s,hit,k1);}
    m_reset(mark);return ok;
}
fn veh_interval(v,s,t,dt,finish,k1,next) {
    let events=0;
    while 1 {
        let free=veh_free_mask(v);
        let mode=veh_probe(v,s,t,dt,finish,k1,next,free);
        if mode<0 {return 0;}
        let hit=finish;
        if mode!=free {
            // Locate the first transition of either contact law. Simultaneous
            // wheel events use one split and simultaneous arms one impulse.
            let lo=0;let hi=dt;let j=0;
            while j<28 {
                let mid=f64_mul(cad_f64_half(),f64_add(lo,hi));
                mode=veh_probe(v,s,t,mid,f64_add(t,mid),k1,next,free);
                if mode<0 {return 0;}
                if mode!=free {hi=mid;}else {lo=mid;}
                j=j+1;
            }
            hit=cad_f64_min(finish,f64_add(t,hi));
            mode=veh_probe(v,s,t,hi,hit,k1,next,free);
            if mode<0 {return 0;}
        }
        if free {veh_log_intervals(v,free,t,hit,VC_LIFT_LOG,VC_LIFT_NS);}
        if load64(v+VE_STICK) {veh_log_intervals(v,load64(v+VE_STICK),t,hit,VC_HOLD_LOG,VC_HOLD_NS);}
        m_copy(s,next,VS_BYTES);
        if mode==16 {
            if !veh_apply_stops(v,s,hit,k1) {return 0;}
        }else {m_copy(k1,k1+VS_BYTES,VS_BYTES);}
        if load64(v+VE_LOCKING) {veh_brake_follow(v);}
        if f64_ge(hit,finish) {return 1;}
        dt=f64_sub(finish,hit);t=hit;events=events+1;
        if events>16 {return cg_fail("Unresolved vehicle contact transitions. Reduce stepUs");}
    }
    return 0;
}
// Classical RK4 with the final accepted derivative reused as the next k1.
// Use integral microsecond ticks so replay, scrubbing and batched runs agree.
fn veh_advance(v,target_ms) {
    let s=load64(v+VE_STATE);let start=load64(v+VE_TIME_US);let step=load64(v+VE_STEP_US);
    if target_ms<0 || target_ms>60000 || target_ms*1000<start {return cg_fail("Vehicle time must advance within 0..60000 ms");}
    let mark=m_mark();
    let scratch=m_take(VS_BYTES*6);let next=scratch+VS_BYTES*5;let iter=m_mark();
    let dt=cad_f64_frac(step,1000000);let t=cad_f64_frac(start,1000000);
    if !veh_equations(v,s,t,scratch) {m_reset(mark);return 0;}
    if !start && load64(v+VE_LOCKING) && !veh_brake_settle(v,s,t,scratch) {m_reset(mark);return 0;}
    veh_observe(v,s,scratch);m_reset(iter);
    while start<target_ms*1000 {
        start=start+step;let finish=cad_f64_frac(start,1000000);
        if !veh_interval(v,s,t,dt,finish,scratch,next) {m_reset(mark);return 0;}
        t=finish;
        store64(v+VE_TIME_US,start);store64(v+VE_STEPS,load64(v+VE_STEPS)+1);
        // A scheduled shutdown falls on an integer millisecond. Finish the
        // powered interval first, then replace the cached endpoint derivative.
        if load64(v+VE_EPS) && veh_eps_check_trip(v,s) {
            if !veh_equations(v,s,t,scratch) {m_reset(mark);return 0;}
        }
        veh_observe(v,s,scratch);m_reset(iter);
    }
    m_reset(mark);return 1;
}
