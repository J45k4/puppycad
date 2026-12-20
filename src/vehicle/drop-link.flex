import "inertia.flex";

global VL_CENTER=0;
global VL_VQ=24;
global VL_VT=48;
global VL_WQ=72;
global VL_WT=96;
global VL_ROT=120;
global VL_OFFSET=128;
global VL_ORIGINAL=136;
global VL_AXIS=144;
global VL_SCALE=152;
global VL_FRACTION=160;
global VL_EYE_T=168;
global VL_BYTES=176;

// The mass and inertia at trim include the links. Remove their locked
// contributions before adding their actual motion. The reference stays
// at the original sprung CG so existing poses, drag and payloads agree.
fn veh_link_mass(a,i) {return load64(a+VA_DROP)+(i&1)*VM_BYTES;}
fn veh_shift_inertia(I,r,mass) {
    let square=veh_dot(r,r);let j=0;
    while j<3 {
        let row=I+j*24;
        veh_acc3(row,veh_scale(r,cad_f64_neg(f64_mul(mass,load64(r+j*8)))));
        veh_acc(row+j*8,f64_mul(mass,square));j=j+1;
    }
    return 1;
}

// A physical, nondegenerate rigid body has positive definite second
// moment C = tr(I)/2 * identity - I. This also checks the triangle
// inequality in the principal frame of a non-diagonal inertia tensor.
fn veh_physical_tensor(I) {
    let trace=f64_add(f64_add(load64(I),load64(I+32)),load64(I+64));
    let half=f64_mul(cad_f64_half(),trace);
    let x=f64_sub(half,load64(I));let y=f64_sub(half,load64(I+32));let z=f64_sub(half,load64(I+64));
    let xy=load64(I+8);let xz=load64(I+16);let yz=load64(I+40);
    let minor=f64_sub(f64_mul(x,y),veh_sq(xy));
    let cross=f64_mul(f64_mul(cad_f64_two(),xy),f64_mul(xz,yz));
    let other=f64_add(cross,veh_pair(x,veh_sq(yz),y,veh_sq(xz)));
    return f64_gt(x,0) && f64_gt(minor,0) && f64_gt(f64_mul(minor,z),other);
}
fn veh_separate_links(v) {
    if !load64(veh_axle(v,0)+VA_DROP) && !load64(veh_axle(v,2)+VA_DROP) {return 1;}
    let shell=veh_zero(VM_BYTES);let I=shell+VM_INERTIA;
    store64(v+VE_SHELL,shell);let mass=load64(v+VE_MASS);
    let i=0;
    while i<3 {store64(I+i*32,load64(v+VE_INERTIA+i*8));i=i+1;}
    i=0;
    while i<4 {
        let a=veh_axle(v,i);
        if load64(a+VA_DROP) {
            let link=veh_link_mass(a,i);
            let m=load64(link+VM_MASS);
            let r=veh_sub(veh_add(veh_mirror(i,a+VA_EYE),link+VM_OFFSET),v+VE_CG);
            mass=f64_sub(mass,m);
            veh_acc3(shell+VM_OFFSET,veh_scale(r,cad_f64_neg(m)));
            let j=0;
            while j<72 {veh_acc(I+j,cad_f64_neg(load64(link+VM_INERTIA+j)));j=j+8;}
            veh_shift_inertia(I,r,cad_f64_neg(m));
        }
        i=i+1;
    }
    if !f64_gt(mass,0) {return cg_fail("Drop links exceed sprung mass");}
    store64(shell+VM_MASS,mass);
    let centroid=m_take(72);m_copy(centroid,I,72);
    veh_shift_inertia(centroid,shell+VM_OFFSET,cad_f64_neg(f64_div(cad_f64_one(),mass)));
    if !veh_physical_tensor(centroid) {return cg_fail("Drop links exceed available sprung inertia");}
    return 1;
}
fn veh_shell_balance(shell,omega,gravity,M,rhs) {
    let p=shell+VM_OFFSET;let I=shell+VM_INERTIA;let m=load64(shell+VM_MASS);
    let i=0;
    while i<3 {
        store64(M+i*VD_DIAG,m);
        let b=veh_zero(24);store64(b+i*8,cad_f64_one());
        let row=M+(i+3)*VD_STRIDE;
        m_copy(row,veh_cross(b,p),24);
        m_copy(row+24,I+i*24,(i+1)*8);i=i+1;
    }
    m_copy(rhs,veh_sub(veh_scale(gravity,m),veh_cross(omega,veh_cross(omega,p))),24);
    m_copy(rhs+24,veh_add(veh_cross(p,gravity),veh_cross(veh_rotate(I,omega),omega)),24);
    return 1;
}

// Differential of the same shortest rotation used to draw the link.
// u and n are the installed and current unit directions. For any change
// dn, angular displacement is (u+n) cross dn / (1 + u dot n).
fn veh_link_frame(a,i,g) {
    let eye=g+VC_EYE_POS;
    let delta=veh_sub(g+VC_LINK_POS,eye);
    let from=veh_mirror(i,veh_sub(a+VA_LINK,a+VA_EYE));
    let U=veh_align(from,delta);if !U {return 0;}
    let inv=f64_div(cad_f64_one(),veh_length(delta));
    let u=veh_unit(from);let n=veh_scale(delta,inv);
    let fraction=f64_div(cad_f64_one(),f64_add(cad_f64_one(),veh_dot(u,n)));
    let factor=veh_scale(veh_add(u,n),fraction);
    let eye_t=veh_xyz(f64_sub(load64(eye+16),load64(a+VA_BAR+16)),0,f64_sub(load64(a+VA_BAR),load64(eye)));
    let r=veh_rotate(U,veh_link_mass(a,i)+VM_OFFSET);
    let b=m_take(VL_BYTES);
    m_copy(b+VL_CENTER,veh_add(eye,r),24);
    m_copy(b+VL_WQ,veh_scale(veh_cross(factor,veh_perp(g+VC_SEAT_J,n)),inv),24);
    m_copy(b+VL_WT,veh_scale(veh_cross(factor,veh_perp(eye_t,n)),cad_f64_neg(inv)),24);
    m_copy(b+VL_VQ,veh_cross(b+VL_WQ,r),24);
    m_copy(b+VL_VT,veh_add(eye_t,veh_cross(b+VL_WT,r)),24);
    store64(b+VL_ROT,U);store64(b+VL_OFFSET,r);store64(b+VL_ORIGINAL,u);
    store64(b+VL_AXIS,n);store64(b+VL_SCALE,inv);store64(b+VL_FRACTION,fraction);
    store64(b+VL_EYE_T,eye_t);return b;
}

// The eye and seat are supplied at static ride height. Gravity requires
// a small axial preload to keep a massive link at that installed angle.
// Back out its free length and balance its q force at the coil spring.
fn veh_link_trim(v,a,i,g) {
    m_copy(g+VC_EYE_POS,veh_mirror(i,a+VA_EYE),24);
    let b=veh_link_frame(a,i,g);if !b {return 0;}
    let n=load64(b+VL_AXIS);
    let jt=cad_f64_neg(veh_dot(n,load64(b+VL_EYE_T)));
    if f64_lt(cad_f64_abs(jt),cad_f64_frac(1,100000)) {return cg_fail("Drop link at dead centre at trim");}
    let weight=f64_mul(load64(veh_link_mass(a,i)+VM_MASS),load64(v+VE_GRAVITY));
    let load=cad_f64_neg(f64_div(f64_mul(weight,load64(b+VL_VT+16)),jt));
    let stretch=f64_div(load,load64(a+VA_AXIAL_K));
    if !f64_lt(stretch,veh_length(veh_sub(a+VA_LINK,a+VA_EYE))) {return cg_fail("Drop link needs a positive free length");}
    store64(a+VA_TRIM_STRETCH,stretch);
    let support=veh_pair(weight,load64(b+VL_VQ+16),load,veh_dot(n,g+VC_SEAT_J));
    veh_acc(a+VA_PRELOAD,cad_f64_neg(f64_div(support,load64(g+VC_MR))));
    if !f64_gt(load64(a+VA_PRELOAD),0) {return cg_fail("Drop link requires negative spring preload");}
    return 1;
}

// Bias terms are time derivatives with q'' = theta'' = 0. Normalize
// d = seat - eye twice, then differentiate the rotation law above.
fn veh_link_bias(g,b,qd,td,omega,accel,alpha) {
    let n=load64(b+VL_AXIS);let u=load64(b+VL_ORIGINAL);let inv=load64(b+VL_SCALE);
    let eye_t=load64(b+VL_EYE_T);
    let eye_accel=veh_scale(veh_xyz(load64(eye_t+16),0,cad_f64_neg(load64(eye_t))),veh_sq(td));
    let rate=veh_sub(veh_scale(g+VC_SEAT_J,qd),veh_scale(eye_t,td));
    let bias=veh_sub(veh_scale(g+VC_SEAT_QQ,veh_sq(qd)),eye_accel);
    let dn=veh_scale(veh_perp(rate,n),inv);
    let curve=veh_sub(bias,veh_scale(dn,f64_mul(cad_f64_two(),veh_dot(n,rate))));
    let ddn=veh_sub(veh_scale(veh_perp(curve,n),inv),veh_scale(n,veh_dot(dn,dn)));
    let numerator=veh_sub(veh_cross(veh_add(u,n),ddn),veh_scale(omega,veh_dot(u,dn)));
    m_copy(alpha,veh_scale(numerator,load64(b+VL_FRACTION)),24);
    let r=load64(b+VL_OFFSET);
    m_copy(accel,veh_add(eye_accel,veh_add(veh_cross(alpha,r),veh_cross(omega,veh_cross(omega,r)))),24);
    return 1;
}

// Add J' m J and W' I W. The last coordinate (lever angle theta) only
// couples to the body and its own jounce q. Eliminate it here, retaining
// the row divided by I_theta for acceleration recovery and impacts.
fn veh_reduce_link(M,rhs,a,i,g,basis,r,b,force,torque,I,out) {
    let linear=m_take(8*24);let angular=veh_zero(8*24);
    m_copy(linear,basis,72);m_copy(angular+72,basis,72);
    let j=0;while j<3 {m_copy(linear+72+j*24,veh_cross(basis+j*24,r),24);j=j+1;}
    m_copy(linear+144,b+VL_VQ,48);m_copy(angular+144,b+VL_WQ,48);
    let mass=load64(veh_link_mass(a,i)+VM_MASS);
    let lever=load64(a+VA_LEVER_I);
    let coupling=g+VC_BAR_COUPLING;
    let moment=load64(g+VC_ARM_TORQUE);let effective=lever;
    veh_acc(M+4*VD_DIAG,lever);
    j=0;
    while j<8 {
        let vj=linear+j*24;let wj=angular+j*24;
        let f=f64_add(veh_dot(vj,force),veh_dot(wj,torque));
        let p=veh_scale(vj,mass);let h=veh_rotate(I,wj);
        let row=veh_index(i,j);
        if j==7 {moment=f64_add(moment,f);}
        else {veh_acc(rhs+row*8,f);}
        let k=0;
        while k<=j {
            let value=f64_add(veh_dot(p,linear+k*24),veh_dot(h,angular+k*24));
            let col=veh_index(i,k);
            if j<7 {veh_acc(M+row*VD_STRIDE+col*8,value);}
            else if k==7 {effective=f64_add(effective,value);}
            else {
                if k==4 {value=f64_add(value,lever);}
                store64(coupling+col*8,value);
            }
            k=k+1;
        }
        j=j+1;
    }
    store64(g+VC_BAR_I,effective);
    let free=f64_div(moment,effective);
    store64(out+VS_BAR_RATE+i*8,free);
    // M_red = M - h h'/I_theta, rhs_red = rhs - h T/I_theta.
    j=7;
    while j>0 {
        j=j-1;let row=veh_index(i,j);
        let h=load64(coupling+row*8);let ratio=f64_div(h,effective);
        veh_acc(rhs+row*8,cad_f64_neg(f64_mul(h,free)));
        let k=0;
        while k<=j {
            let col=veh_index(i,k);
            veh_acc(M+row*VD_STRIDE+col*8,cad_f64_neg(f64_mul(ratio,load64(coupling+col*8))));
            k=k+1;
        }
        store64(coupling+row*8,ratio);
    }
    return 1;
}

fn veh_drop_balance(v,a,i,g,s,gravity,R,M,rhs,out,basis) {
    let b=veh_link_frame(a,i,g);if !b {return 0;}
    let link=veh_link_mass(a,i);let mass=load64(link+VM_MASS);
    let qd=load64(s+VS_RATE+i*8);let td=load64(s+VS_BAR_RATE+i*8);
    let offset=veh_sub(b+VL_CENTER,v+VE_CG);let body=s+VS_ANG;
    let rel=veh_add(veh_scale(b+VL_VQ,qd),veh_scale(b+VL_VT,td));
    let turn=veh_add(veh_scale(b+VL_WQ,qd),veh_scale(b+VL_WT,td));
    let bias=m_take(24);let alpha=m_take(24);veh_link_bias(g,b,qd,td,turn,bias,alpha);
    let sweep=veh_cross(body,offset);
    veh_acc3(bias,veh_cross(body,veh_add(sweep,veh_scale(rel,cad_f64_two()))));
    veh_acc3(alpha,veh_cross(body,turn));
    let Omega=veh_add(body,turn);let U=load64(b+VL_ROT);
    let I=m_take(72);let j=0;
    while j<3 {
        m_copy(I+j*24,veh_rotate(U,veh_rotate(link+VM_INERTIA,U+j*24)),24);j=j+1;
    }
    let momentum=veh_rotate(I,Omega);
    let force=veh_scale(veh_sub(gravity,bias),mass);
    let torque=veh_sub(veh_cross(momentum,Omega),veh_rotate(I,alpha));
    let shaft=f64_mul(load64(a+VA_LEVER_I),f64_add(load64(body+8),td));
    veh_acc3(rhs+24,veh_xyz(f64_mul(shaft,load64(body+16)),0,cad_f64_neg(f64_mul(shaft,load64(body)))));
    let pos=veh_add(s+VS_POS,veh_rotate(R,offset));
    let vel=veh_add(s+VS_VEL,veh_rotate(R,veh_add(sweep,rel)));
    m_copy(g+VC_DROP_POS,veh_add(pos,v+VE_CG),24);
    m_copy(g+VC_DROP_VEL,vel,24);m_copy(g+VC_DROP_W,Omega,24);
    store64(g+VC_DROP_KIN,veh_muladd(mass,veh_dot(vel,vel),veh_dot(momentum,Omega)));
    store64(g+VC_DROP_GRAV,f64_mul(mass,load64(pos+16)));
    return veh_reduce_link(M,rhs,a,i,g,basis,offset,b,force,torque,I,out);
}
