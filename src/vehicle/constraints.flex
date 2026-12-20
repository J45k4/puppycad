import "drop-link.flex";

// A closed stop has theta=f(q), where q is the local suspension coordinate.
// The fixed subframe has f'=0. Front contacts move with the wishbone.
// Integrate on that surface until its reaction changes sign. Project each
// RK stage so a held contact cannot gradually acquire velocity or drift.
fn veh_bound(v,i) {
    return veh_corner(v,i)+VC_BOUND+((load64(v+VE_UPPER)>>i)&1)*32;
}
fn veh_prepare_stops(v,s) {
    let mask=load64(v+VE_CONTACTS);let i=0;
    while mask {
        if mask&1 {
            let g=veh_corner(v,i);let a=veh_axle(v,i);
            let map=load64(a+VA_WISH);
            if map {veh_edge_bound(map,load64(s+VS_TRAVEL+i*8),g);}
            else {
                store64(g+VC_BOUND,load64(a+VA_MIN_LEVER));
                store64(g+VC_BOUND+24,load64(a+VA_PLANE_MR));
            }
            store64(g+VC_PLANE_FORCE,0);
            if load64(v+VE_HELD)&(1<<i) {
                let b=veh_bound(v,i);
                store64(s+VS_BAR+i*8,load64(b));
                store64(s+VS_BAR_RATE+i*8,f64_mul(load64(b+8),load64(s+VS_RATE+i*8)));
            }
        }
        mask=mask>>1;i=i+1;
    }
    store64(v+VE_RELEASE,0);return 1;
}

// With normal sign sigma (+1 for a lower bound), a unit angular impulse
// contributes sigma/I_theta at the lever and -sigma z in the reduced
// system, z = h/I_theta + f' e_q. For a massless link h/I_theta=e_pitch.
// Use the original Cholesky factors to obtain M^-1 z for each candidate.
fn veh_response(M,n,i,slope,coupling,col) {
    let j=0;
    while j<n {
        let value=load64(coupling+j*8);
        if j==6+i {value=f64_add(value,slope);}
        store64(col+j*8,f64_div(f64_sub(value,cad_la_dot(col,M+j*VD_STRIDE,j)),load64(M+j*VD_DIAG)));
        j=j+1;
    }
    while j>0 {
        j=j-1;let k=j+1;let value=load64(col+j*8);
        while k<n {
            value=f64_sub(value,f64_mul(load64(M+k*VD_STRIDE+j*8),load64(col+k*8)));k=k+1;
        }
        store64(col+j*8,f64_div(value,load64(M+j*VD_DIAG)));
    }
    return 1;
}

fn veh_stop_system(v,s,M,rhs,out,mask,impact,cols,A,target) {
    let n=10;if load64(v+VE_GEAR_I) {n=11;}
    let upper=load64(v+VE_UPPER);let i=0;
    while i<4 {
        if mask&(1<<i) {
            let bound=veh_bound(v,i);let slope=load64(bound+8);
            let value=0;
            if impact {value=f64_sub(f64_mul(slope,load64(s+VS_RATE+i*8)),load64(s+VS_BAR_RATE+i*8));}
            else {
                let bias=f64_mul(load64(bound+16),veh_sq(load64(s+VS_RATE+i*8)));
                value=f64_sub(veh_muladd(slope,load64(rhs+48+i*8),bias),load64(out+VS_BAR_RATE+i*8));
            }
            store64(target+i*8,veh_side(upper>>i,value));
            let col=cols+i*VD_STRIDE;veh_response(M,n,i,slope,veh_corner(v,i)+VC_BAR_COUPLING,col);
            let j=0;
            while j<=i {
                if mask&(1<<j) {
                    let g=veh_corner(v,j);
                    let z=veh_muladd(load64(veh_bound(v,j)+8),load64(col+48+j*8),cad_la_dot(g+VC_BAR_COUPLING,col,n));
                    if j==i {z=f64_add(z,f64_div(cad_f64_one(),load64(g+VC_BAR_I)));}
                    z=veh_side((upper>>i)^(upper>>j),z);
                    store64(A+i*32+j*8,z);store64(A+j*32+i*8,z);
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    return 1;
}

// At impact solve 0 <= lambda perpendicular to A lambda - target >= 0.
// There are at most four contacts. Try all closed first and, if necessary,
// enumerate subsets. During a held RK trial use the signed reaction so the
// integrator can locate release by bisection without a one-step delay.
fn veh_reactions(A,target,mask,impact,lambda) {
    let trial=mask;let B=m_take(4*VD_STRIDE);let y=m_take(32);
    let tol=cad_f64_frac(1,1000000000);
    while 1 {
        let n=0;let i=0;
        while i<4 {
            if trial&(1<<i) {
                let j=0;let k=0;
                while j<=i {
                    if trial&(1<<j) {store64(B+n*VD_STRIDE+k*8,load64(A+i*32+j*8));k=k+1;}
                    j=j+1;
                }
                store64(y+n*8,load64(target+i*8));n=n+1;
            }
            i=i+1;
        }
        if n && !veh_solve(B,y,n) {cg_fail("Singular stabilizer contact matrix");return -1;}
        i=0;n=0;let ok=1;
        while i<4 {
            let value=0;
            if trial&(1<<i) {
                value=load64(y+n*8);n=n+1;
                if f64_lt(value,0) {ok=0;}
            }
            store64(lambda+i*8,value);i=i+1;
        }
        if !impact {return trial;}
        i=0;
        while ok && i<4 {
            if (mask&(1<<i)) && !(trial&(1<<i)) {
                if f64_gt(load64(target+i*8),f64_add(cad_la_dot(A+i*32,lambda,4),tol)) {ok=0;}
            }
            i=i+1;
        }
        if ok {return trial;}
        if !trial {cg_fail("No admissible stabilizer impulse");return -1;}
        trial=(trial-1)&mask;
    }
    return -1;
}

fn veh_log_impact(v,s,i,t,impulse,closing) {
    if !f64_gt(impulse,0) {return 1;}
    let g=veh_corner(v,i);let lever=load64(veh_bound(v,i)+24);
    let normal=f64_div(impulse,lever);
    let loss=f64_mul(cad_f64_half(),f64_mul(impulse,closing));
    veh_acc(s+VS_IMPACT_J,loss);
    veh_acc(g+VC_IMPULSE,normal);
    // A held support can transmit a pulse from another arm without
    // striking the support again. Keep its impulse separate from hits.
    if load64(v+VE_HELD)&(1<<i) {veh_acc(g+VC_TRANSFER,normal);return 1;}
    let count=load64(g+VC_HIT_COUNT);let log=load64(g+VC_HIT_LOG);
    if !count {store64(g+VC_FIRST_HIT,t);}
    if log && count<VEH_HIT_RECORDS {
        let row=log+count*VEH_HIT_BYTES;
        veh_put3(row,t,f64_mul(closing,lever),normal);
        store64(row+24,loss);store64(row+32,(load64(v+VE_UPPER)>>i)&1);
    }
    store64(g+VC_HIT_COUNT,count+1);
    return 1;
}
fn veh_stop_balance(v,s,M,rhs,out,impact,t) {
    let mask=load64(v+VE_HELD)|impact;if !mask {return 1;}
    let cols=veh_zero(4*VD_STRIDE);let A=veh_zero(128);
    let target=veh_zero(32);let lambda=m_take(32);
    veh_stop_system(v,s,M,rhs,out,mask,impact,cols,A,target);
    let active=veh_reactions(A,target,mask,impact,lambda);if active<0 {return 0;}
    let upper=load64(v+VE_UPPER);let delta=veh_zero(VD_STRIDE);
    let i=0;let release=0;
    while i<4 {
        if active&(1<<i) {
            let value=load64(lambda+i*8);
            let magnitude=cad_f64_neg(veh_side(upper>>i,value));
            let col=cols+i*VD_STRIDE;let j=0;
            while j<VD_STRIDE {veh_acc(delta+j,f64_mul(magnitude,load64(col+j)));j=j+8;}
            if impact {veh_log_impact(v,s,i,t,value,load64(target+i*8));}
            else {
                if f64_lt(value,0) {release=release|(1<<i);}
                store64(veh_corner(v,i)+VC_PLANE_FORCE,f64_div(value,load64(veh_bound(v,i)+24)));
            }
        }
        i=i+1;
    }
    if impact {
        let R=veh_rotation(load64(s+VS_EULER),load64(s+VS_EULER+8),load64(s+VS_EULER+16));
        veh_acc3(s+VS_VEL,veh_rotate(R,delta));veh_acc3(s+VS_ANG,delta+24);
        if load64(v+VE_GEAR_I) {veh_acc(s+VS_STEER_RATE,load64(delta+80));}
        else {veh_acc(s+VS_STEER_J,f64_mul(cad_la_dot(delta,M+VD_GEAR_ROW,10),load64(load64(v+VE_INPUT)+8)));}
        store64(v+VE_HELD,active);
    }else {
        store64(v+VE_RELEASE,release);
        i=0;while i<10 {veh_acc(rhs+i*8,load64(delta+i*8));i=i+1;}
        if load64(v+VE_GEAR_I) {
            let gear=load64(delta+80);
            veh_acc(out+VS_STEER_RATE,gear);veh_acc(v+VE_GEAR_ACCEL,gear);
            veh_acc(v+VE_GEAR_LOAD,cad_f64_neg(f64_mul(load64(v+VE_GEAR_I),f64_add(load64(delta+40),gear))));
        }else {
            let extra=cad_la_dot(delta,M+VD_GEAR_ROW,10);
            veh_acc(v+VE_GEAR_TORQUE,extra);veh_acc(v+VE_GEAR_LOAD,extra);
            veh_acc(out+VS_STEER_J,f64_mul(extra,load64(load64(v+VE_INPUT)+8)));
        }
    }
    i=0;
    while i<4 {
        if impact {veh_acc(s+VS_RATE+i*8,load64(delta+48+i*8));}
        if load64(veh_axle(v,i)+VA_LEVER_I) {
            let p=out+VS_BAR_RATE+i*8;
            if impact {p=s+VS_BAR_RATE+i*8;}
            if active&(1<<i) {
                let b=veh_bound(v,i);let slope=load64(b+8);let rate=load64(s+VS_RATE+i*8);
                if impact {store64(p,f64_mul(slope,rate));}
                else {store64(p,veh_pair(slope,load64(rhs+48+i*8),load64(b+16),veh_sq(rate)));}
            }else {
                veh_acc(p,cad_f64_neg(cad_la_dot(veh_corner(v,i)+VC_BAR_COUPLING,delta,10)));
                // A pulse at the opposite end can induce an unresolved
                // opening speed at an already seated lever. Collapse this
                // final rebound only below 1e-8 rad/s (under 0.5 nm/s at
                // the 47 mm eye). Otherwise the two seats can chatter
                // indefinitely at the precision of the contact root.
                if impact && (mask&(1<<i)) {
                    let speed=f64_mul(load64(veh_bound(v,i)+8),load64(s+VS_RATE+i*8));
                    if f64_lt(cad_f64_abs(f64_sub(load64(p),speed)),cad_f64_frac(1,100000000)) {
                        store64(p,speed);store64(v+VE_HELD,load64(v+VE_HELD)|(1<<i));
                    }
                }
            }
        }
        i=i+1;
    }
    return 1;
}
