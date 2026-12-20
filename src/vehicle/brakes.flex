import "constraints.flex";

// The bearing rate is absolute shaft spin minus carrier spin about the
// moving spindle n. If locked, spin' = L*x'' + b, where L projects the
// body, arm and steering accelerations. In body coordinates n' = w x n
// and b includes carrier angular bias and the motion of the spindle.
// Eliminating the unknown brake torque T = freeTorque - I*(L*x'' + b)
// adds I L^T L to the mass matrix and L^T (freeTorque - I b) to the RHS.
fn veh_brake_row(v,s,a,g,i,axis,M,rhs) {
    let L=g+VC_BRAKE_L;let inertia=load64(a+VA_SPIN_I);
    m_copy(L+24,axis,24);
    store64(L+48+i*8,veh_dot(g+VC_WQ,axis));
    if i<2 {store64(L+80,veh_dot(g+VC_WS,axis));}
    let bias=f64_add(veh_dot(axis,g+VC_W_BIAS),veh_dot(s+VS_ANG,veh_cross(g+VC_W,axis)));
    store64(g+VC_BRAKE_BIAS,bias);
    if !(load64(v+VE_STICK)&(1<<i)) {return 1;}
    let free=f64_sub(load64(g+VC_BRAKE_FREE),f64_mul(inertia,bias));
    let j=3;
    while j<11 {
        let vj=load64(L+j*8);
        if !f64_eq(vj,0) {
            veh_acc(rhs+j*8,f64_mul(vj,free));
            let row=M+j*VD_STRIDE;let m=f64_mul(inertia,vj);let k=3;
            while k<=j {
                veh_acc(row+k*8,f64_mul(m,load64(L+k*8)));k=k+1;
            }
        }
        j=j+1;
    }
    return 1;
}

fn veh_brake_balance(v,rhs,out) {
    let i=0;
    while i<4 {
        let g=veh_corner(v,i);let bit=1<<i;
        if (load64(v+VE_STICK)&bit) || f64_gt(load64(g+VC_BRAKE_CAP),0) {
            let L=g+VC_BRAKE_L;
            let angular=veh_muladd(load64(L+80),load64(v+VE_GEAR_ACCEL),cad_la_dot(L,rhs,10));
            let rate=f64_add(angular,load64(g+VC_BRAKE_BIAS));
            if load64(v+VE_STICK)&bit {
                let inertia=load64(veh_axle(v,i)+VA_SPIN_I);
                store64(g+VC_BRAKE,f64_sub(load64(g+VC_BRAKE_FREE),f64_mul(inertia,rate)));
                store64(out+VS_SPIN+i*8,rate);
            }
            store64(g+VC_BRAKE_ACCEL,f64_sub(load64(out+VS_SPIN+i*8),rate));
        }
        i=i+1;
    }
    return 1;
}

fn veh_brake_crossing(v) {
    let i=0;
    while i<4 {
        let g=veh_corner(v,i);let cap=load64(g+VC_BRAKE_CAP);
        if load64(v+VE_STICK)&(1<<i) {
            if !f64_gt(cap,0) || f64_gt(cad_f64_abs(load64(g+VC_BRAKE)),f64_add(cap,cad_f64_frac(1,100000000))) {return 1;}
        }else if f64_gt(cap,0) {
            let speed=veh_side(load64(v+VE_BACKWARD)>>i,load64(g+VC_BEARING_SPEED));
            let rate=veh_side(load64(v+VE_BACKWARD)>>i,load64(g+VC_BRAKE_ACCEL));
            if f64_lt(speed,cad_f64_frac(-1,1000000000))
                || (f64_le(speed,cad_f64_frac(1,10000000000)) && f64_lt(rate,cad_f64_frac(-1,10000000))) {return 1;}
        }
        i=i+1;
    }
    return 0;
}

// A released brake exerts no torque, but keep the direction current for
// the next application, including reversing and unpowered coast-down.
fn veh_brake_follow(v) {
    let mask=load64(v+VE_BACKWARD);let i=0;
    while i<4 {
        let g=veh_corner(v,i);let bit=1<<i;
        if !f64_gt(load64(g+VC_BRAKE_CAP),0) {
            mask=mask&(15^bit);
            if f64_lt(load64(g+VC_BEARING_SPEED),0) {mask=mask|bit;}
        }
        i=i+1;
    }
    store64(v+VE_BACKWARD,mask);return 1;
}

// Resolve simultaneous zero crossings by trying all stationary rotors
// locked. Remove an inadmissible reaction at a time, checking the coupled
// accelerations after each change. A sliding brake at zero speed must
// oppose impending relative motion. No static brake work is dissipated.
fn veh_brake_settle(v,s,t,out) {
    let mark=m_mark();let at_rest=0;let backward=0;let i=0;
    while i<4 {
        let g=veh_corner(v,i);let speed=load64(g+VC_BEARING_SPEED);
        if f64_lt(speed,0) {backward=backward|(1<<i);}
        if f64_gt(load64(g+VC_BRAKE_CAP),0) && f64_lt(cad_f64_abs(speed),cad_f64_frac(1,10000000)) {
            at_rest=at_rest|(1<<i);
        }
        i=i+1;
    }
    let stick=at_rest;let it=0;
    while it<24 {
        store64(v+VE_STICK,stick);store64(v+VE_BACKWARD,backward);
        if !veh_equations(v,s,t,out) {return 0;}
        m_reset(mark);let change=0;let largest=cad_f64_frac(1,100000000);
        i=0;
        while i<4 {
            let g=veh_corner(v,i);let bit=1<<i;
            if stick&bit {
                let torque=load64(g+VC_BRAKE);
                let excess=f64_sub(cad_f64_abs(torque),load64(g+VC_BRAKE_CAP));
                if f64_gt(excess,largest) {
                    change=bit;largest=excess;
                    backward=backward&(15^bit);
                    if f64_lt(torque,0) {backward=backward|bit;}
                }
            }
            i=i+1;
        }
        if !change {
            i=0;
            while i<4 && !change {
                let bit=1<<i;
                if (at_rest&bit) && !(stick&bit) {
                    let rate=veh_side(backward>>i,load64(veh_corner(v,i)+VC_BRAKE_ACCEL));
                    if f64_lt(rate,cad_f64_frac(-1,10000000)) {change=bit;}
                }
                i=i+1;
            }
        }
        if !change {return 1;}
        stick=stick^change;it=it+1;
    }
    return cg_fail("Could not resolve coupled brake stick and slip");
}
