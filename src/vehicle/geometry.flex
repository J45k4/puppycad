import "model.flex";

// A vertical coordinate parametrizes each mechanism, not a vertical slider.
// The wishbone rotates about X. The upright/yoke can lean about X, but its
// strut axis must continue to pass through the fixed top mount. The kingpin
// is offset from that axis by the yoke's installed lateral offset.
fn veh_front(a,i,q,cmd,g) {
    let py=load64(a+VA_PIVOT+8);let pz=load64(a+VA_PIVOT+16);
    let by=load64(a+VA_LOWER+8);let bz=load64(a+VA_LOWER+16);
    let ty=load64(a+VA_TOP+8);let tz=load64(a+VA_TOP+16);
    let uy=f64_sub(by,py);let uz=f64_sub(bz,pz);
    let arm2=veh_norm_sq(uy,uz);let az=f64_add(uz,q);
    let ay2=f64_sub(arm2,veh_sq(az));
    if !f64_gt(ay2,0) {return 0;}
    let ay=f64_sqrt(ay2);let y=f64_add(py,ay);let z=f64_add(bz,q);
    let x=load64(a+VA_X);
    veh_put3(g+VG_LOWER,x,veh_side(i,y),z);
    store64(g+VG_ARM_C,f64_div(veh_pair(uy,ay,uz,az),arm2));
    store64(g+VG_ARM_S,veh_side(i,f64_div(veh_dif(uy,az,uz,ay),arm2)));

    let dy=f64_sub(ty,y);let dz=f64_sub(tz,z);let d2=veh_norm_sq(dy,dz);
    let off=f64_sub(ty,by);let h2=f64_sub(d2,veh_sq(off));
    if !f64_gt(h2,0) {return 0;}
    let h=f64_sqrt(h2);
    let c=f64_div(veh_pair(off,dy,h,dz),d2);
    let s=f64_div(veh_dif(off,dz,h,dy),d2);
    store64(g+VG_STRUT_C,c);store64(g+VG_STRUT_S,veh_side(i,s));
    store64(g+VG_STROKE,f64_sub(f64_sub(tz,bz),h));

    // Close each side's four-bar in 3D. The shafts turn together, but
    // independent crank and knuckle offsets give different road angles.
    // In the kingpin plane the rigid tie imposes A cos(delta)+B sin(delta)=C.
    let ex=load64(a+VA_ROD);let ey=load64(a+VA_ROD+8);let ez=load64(a+VA_ROD+16);
    let cx=load64(a+VA_CRANK);let cy=load64(a+VA_CRANK+8);let cz=load64(a+VA_CRANK+16);
    let cc=f64_cos(cmd);let sc=veh_side(i,f64_sin(cmd));
    let ux=load64(a+VA_CRANK_ARM);let uy0=load64(a+VA_CRANK_ARM+8);
    let ix=f64_add(cx,veh_dif(ux,cc,uy0,sc));let iy=f64_add(cy,veh_pair(ux,sc,uy0,cc));
    let iz=f64_add(cz,load64(a+VA_CRANK_ARM+16));
    veh_put3(g+VG_INNER,ix,veh_side(i,iy),iz);
    let dx=f64_sub(x,ix);
    dy=f64_sub(f64_sub(y,f64_mul(s,ez)),iy);
    dz=f64_sub(veh_muladd(c,ez,z),iz);
    let transverse=veh_pair(dy,c,dz,s);
    let A=veh_pair(dx,ex,transverse,ey);
    let B=veh_dif(transverse,ex,dx,ey);
    let L2=load64(a+VA_TIE_LENGTH2);
    let C=f64_mul(cad_f64_half(),f64_sub(f64_sub(L2,veh_norm_sq(ex,ey)),f64_add(veh_norm_sq(dx,dy),veh_sq(dz))));
    let den=veh_norm_sq(A,B);
    if !f64_gt(den,cad_f64_frac(1,1000000000)) {return 0;}
    let disc=f64_sub(den,veh_sq(C));
    if f64_lt(disc,0) {return 0;}
    let root=f64_sqrt(disc);
    // Keep the installed branch, even for an oblique tie rod.
    if load64(a+VA_REVERSE_ROOT) {root=cad_f64_neg(root);}
    let ca=f64_div(veh_dif(A,C,B,root),den);
    let sa=f64_div(veh_pair(B,C,A,root),den);
    store64(g+VG_STEER_C,ca);store64(g+VG_STEER_S,veh_side(i,sa));
    let ox=f64_add(x,veh_dif(ex,ca,ey,sa));let oy=veh_pair(ex,sa,ey,ca);
    let ot=f64_add(y,veh_dif(c,oy,s,ez));let oz=f64_add(z,veh_pair(s,oy,c,ez));
    veh_put3(g+VG_OUTER,ox,veh_side(i,ot),oz);
    let actual=veh_length(veh_sub(g+VG_OUTER,g+VG_INNER));
    store64(g+VG_ERROR,cad_f64_abs(f64_sub(actual,f64_sqrt(L2))));

    let scrub=f64_sub(load64(a+VA_Y),by);let above=f64_sub(load64(a+VA_RADIUS),bz);
    let lateral=f64_mul(scrub,ca);
    veh_put3(g+VG_HUB,f64_sub(x,f64_mul(scrub,sa)),
        veh_side(i,f64_add(y,veh_dif(c,lateral,s,above))),f64_add(z,veh_pair(s,lateral,c,above)));
    return 1;
}

// The rear carrier is rigid on a transverse-axis trailing arm. The damper
// foot is farther from the pivot than the wheel, so its leverage varies
// during travel. The eye at each end of the telescopic damper can swivel.
fn veh_rear(a,i,q,g) {
    let px=load64(a+VA_PIVOT);let pz=load64(a+VA_PIVOT+16);
    let dx=f64_sub(load64(a+VA_X),px);let dz=f64_sub(load64(a+VA_RADIUS),pz);
    let arm2=veh_norm_sq(dx,dz);let az=f64_add(dz,q);
    let ax2=f64_sub(arm2,veh_sq(az));
    if !f64_gt(ax2,0) {return 0;}
    let ax=cad_f64_neg(f64_sqrt(ax2));
    let c=f64_div(veh_pair(dx,ax,dz,az),arm2);
    let s=f64_div(veh_dif(dz,ax,dx,az),arm2);
    store64(g+VG_ARM_C,c);store64(g+VG_ARM_S,s);
    veh_put3(g+VG_HUB,f64_add(px,ax),veh_side(i,load64(a+VA_Y)),f64_add(pz,az));
    let fx=f64_sub(load64(a+VA_LOWER),px);let fz=f64_sub(load64(a+VA_LOWER+16),pz);
    let x=f64_add(px,veh_pair(c,fx,s,fz));let z=f64_add(pz,veh_dif(c,fz,s,fx));
    veh_put3(g+VG_LOWER,x,veh_side(i,load64(a+VA_LOWER+8)),z);
    let tx=f64_sub(load64(a+VA_TOP),x);let tz=f64_sub(load64(a+VA_TOP+16),z);
    let length=f64_sqrt(veh_norm_sq(tx,tz));if !f64_gt(length,0) {return 0;}
    store64(g+VG_STRUT_C,f64_div(tz,length));store64(g+VG_STRUT_S,f64_div(tx,length));
    store64(g+VG_STROKE,f64_sub(f64_sub(load64(a+VA_TOP+16),load64(a+VA_LOWER+16)),length));
    store64(g+VG_STEER_C,cad_f64_one());store64(g+VG_STEER_S,0);store64(g+VG_ERROR,0);
    return 1;
}
fn veh_geometry(a,i,q,cmd,g) {
    if i<2 {return veh_front(a,i,q,cmd,g);}
    return veh_rear(a,i,q,g);
}
fn veh_axis(i,g) {
    let ca=load64(g+VG_STEER_C);let sa=load64(g+VG_STEER_S);
    if i>=2 {return veh_xyz(0,cad_f64_one(),0);}
    return veh_xyz(cad_f64_neg(sa),f64_mul(ca,load64(g+VG_STRUT_C)),f64_mul(ca,load64(g+VG_STRUT_S)));
}

// Differentiate the two closed loops analytically. q is ball height,
// sigma the common crank angle. All derivatives are in the body frame.
// The bias vectors omit q'' and sigma'', both unknown in the coupled solve.
fn veh_front_jac(a,i,g,qd,sd,vel,bias) {
    let one=cad_f64_one();
    let x_axis=veh_xyz(one,0,0);let z_axis=veh_xyz(0,0,one);
    let ball=g+VG_LOWER;
    let y=f64_sub(load64(ball+8),veh_side(i,load64(a+VA_PIVOT+8)));
    let z=f64_sub(load64(ball+16),load64(a+VA_PIVOT+16));
    let dy=cad_f64_neg(f64_div(z,y));
    let ddy=cad_f64_neg(f64_div(f64_add(one,veh_sq(dy)),y));
    let bq=veh_xyz(0,dy,one);let bqq=veh_xyz(0,ddy,0);
    let c=load64(g+VG_STRUT_C);let s=load64(g+VG_STRUT_S);
    let h=f64_sub(f64_sub(load64(a+VA_TOP+16),load64(a+VA_LOWER+16)),load64(g+VG_STROKE));
    let off=veh_side(i,f64_sub(load64(a+VA_TOP+8),load64(a+VA_LOWER+8)));
    // T - B = off*n + h*t. n and t are the leaning lateral and kingpin axes.
    let t=veh_xyz(0,cad_f64_neg(s),c);
    let along=veh_dot(t,bq);
    let tilt=f64_div(veh_muladd(c,dy,s),h);
    let mr=veh_muladd(off,tilt,along);
    let tilt2=f64_div(veh_pair(c,ddy,tilt,f64_add(along,mr)),h);
    store64(g+VC_MR,mr);
    if load64(a+VA_HAS_BAR) {
        let seat=veh_sub(a+VA_LINK,a+VA_LOWER);
        let sy=veh_side(i,load64(seat+8));let sz=load64(seat+16);
        let ry=veh_dif(sy,c,sz,s);let rz=veh_pair(sy,s,sz,c);
        veh_put3(g+VC_SEAT_J,0,f64_sub(dy,f64_mul(tilt,rz)),veh_muladd(tilt,ry,one));
        if load64(a+VA_DROP) {
            veh_put3(g+VC_SEAT_QQ,0,f64_sub(ddy,veh_pair(tilt2,rz,veh_sq(tilt),ry)),veh_dif(tilt2,ry,veh_sq(tilt),rz));
        }
    }

    // D is the tie vector. Differentiate D.D = L² once for the two
    // Jacobians, twice for the velocity-dependent angular acceleration.
    let crank=veh_xyz(load64(a+VA_CRANK),veh_side(i,load64(a+VA_CRANK+8)),load64(a+VA_CRANK+16));
    let inner=veh_cross(z_axis,veh_sub(g+VG_INNER,crank));
    let rod=veh_sub(g+VG_OUTER,g+VG_INNER);
    let arm=veh_sub(g+VG_OUTER,ball);
    let denom=veh_dot(rod,veh_cross(t,arm));
    if f64_lt(cad_f64_abs(denom),cad_f64_frac(1,100000000)) {return 0;}
    // Perpendicular lever arm of the tie force about the leaning kingpin.
    store64(g+VC_STEER_ARM,f64_div(cad_f64_abs(denom),f64_sqrt(load64(a+VA_TIE_LENGTH2))));
    let pivot=veh_add(bq,veh_scale(veh_cross(x_axis,arm),tilt));
    let dq=cad_f64_neg(f64_div(veh_dot(rod,pivot),denom));
    let ds=f64_div(veh_dot(rod,inner),denom);
    store64(g+VC_STEER_Q,dq);store64(g+VC_STEER_S,ds);
    m_copy(g+VC_WQ,veh_add(veh_scale(x_axis,tilt),veh_scale(t,dq)),24);
    m_copy(g+VC_WS,veh_scale(t,ds),24);
    let hub=veh_sub(g+VG_HUB,ball);
    m_copy(g+VC_J,veh_add(bq,veh_cross(g+VC_WQ,hub)),24);
    m_copy(g+VC_JS,veh_cross(g+VC_WS,hub),24);
    m_copy(vel,veh_add(veh_scale(g+VC_J,qd),veh_scale(g+VC_JS,sd)),24);
    let rate=veh_pair(dq,qd,ds,sd);let lean=f64_mul(tilt,qd);
    store64(g+VC_KNUCKLE_RATE,rate);
    let omega=veh_add(veh_scale(x_axis,lean),veh_scale(t,rate));
    m_copy(g+VC_W,omega,24);
    let alpha=veh_add(veh_scale(x_axis,f64_mul(tilt2,veh_sq(qd))),veh_scale(veh_cross(x_axis,t),f64_mul(lean,rate)));
    let arm_v=veh_cross(omega,arm);
    let rod_v=veh_sub(veh_add(veh_scale(bq,qd),arm_v),veh_scale(inner,sd));
    let bacc=veh_scale(bqq,veh_sq(qd));
    let rod_acc=veh_sub(veh_add(bacc,veh_add(veh_cross(alpha,arm),veh_cross(omega,arm_v))),veh_scale(veh_cross(z_axis,inner),veh_sq(sd)));
    let bend=cad_f64_neg(f64_div(f64_add(veh_dot(rod_v,rod_v),veh_dot(rod,rod_acc)),denom));
    m_copy(g+VC_W_BIAS,veh_add(alpha,veh_scale(t,bend)),24);
    m_copy(bias,veh_add(bacc,veh_add(veh_cross(g+VC_W_BIAS,hub),veh_cross(omega,veh_cross(omega,hub)))),24);
    return 1;
}

fn veh_steer_angle(g) {return f64_atan2(load64(g+VG_STEER_S),load64(g+VG_STEER_C));}

fn veh_rear_jac(a,g,qd,vel,bias) {
    let one=cad_f64_one();let foot=g+VG_LOWER;
    let d=f64_div(one,f64_sub(load64(a+VA_PIVOT),load64(g+VG_HUB)));
    let z=f64_sub(load64(g+VG_HUB+16),load64(a+VA_PIVOT+16));
    let dd=f64_mul(z,cad_f64_pow3(d));
    veh_put3(g+VC_WQ,0,d,0);veh_put3(g+VC_W,0,f64_mul(d,qd),0);
    veh_put3(g+VC_W_BIAS,0,f64_mul(dd,veh_sq(qd)),0);
    veh_put3(g+VC_J,f64_mul(z,d),0,one);
    m_copy(vel,veh_scale(g+VC_J,qd),24);
    veh_put3(bias,f64_mul(veh_muladd(z,dd,d),veh_sq(qd)),0,0);
    let fx=f64_mul(d,f64_sub(load64(foot+16),load64(a+VA_PIVOT+16)));
    let fz=f64_mul(d,f64_sub(load64(a+VA_PIVOT),load64(foot)));
    let c=load64(g+VG_STRUT_C);let s=load64(g+VG_STRUT_S);
    store64(g+VC_MR,veh_pair(c,fz,s,fx));
    if load64(a+VA_HAS_BAR) {
        let h=f64_sub(f64_sub(load64(a+VA_TOP+16),load64(a+VA_LOWER+16)),load64(g+VG_STROKE));
        let tilt=f64_div(veh_dif(s,fz,c,fx),h);
        let x=f64_sub(load64(a+VA_LINK),load64(a+VA_LOWER));
        let dz=f64_sub(load64(a+VA_LINK+16),load64(a+VA_LOWER+16));
        let rx=veh_pair(c,x,s,dz);let rz=veh_dif(c,dz,s,x);
        veh_put3(g+VC_SEAT_J,veh_muladd(tilt,rz,fx),0,f64_sub(fz,f64_mul(tilt,rx)));
        if load64(a+VA_DROP) {
            let fxx=veh_muladd(dd,f64_sub(load64(foot+16),load64(a+VA_PIVOT+16)),f64_mul(d,fz));
            let fzz=veh_dif(dd,f64_sub(load64(a+VA_PIVOT),load64(foot)),d,fx);
            let tilt2=f64_div(veh_muladd(f64_mul(cad_f64_two(),tilt),load64(g+VC_MR),veh_dif(s,fzz,c,fxx)),h);
            veh_put3(g+VC_SEAT_QQ,f64_add(fxx,veh_dif(tilt2,rz,veh_sq(tilt),rx)),0,f64_sub(fzz,veh_pair(tilt2,rx,veh_sq(tilt),rz)));
        }
    }
    return 1;
}

fn veh_kinematics(a,i,q,qd,gear,g,vel,bias) {
    if !veh_geometry(a,i,q,load64(gear),g) {return 0;}
    if i<2 {
        if !veh_front_jac(a,i,g,qd,load64(gear+8),vel,bias) {return 0;}
    }else {veh_rear_jac(a,g,qd,vel,bias);}
    if load64(a+VA_HAS_BAR) && !veh_stabilizer(a,i,g) {return 0;}
    return 1;
}

// The drop link attaches to the lower spring pan. Work in a mirrored
// left-side frame on both sides so the transverse offsets have one sign.
fn veh_link_seat(a,i,g) {
    let top=a+VA_LINK;
    let offset=veh_sub(top,a+VA_LOWER);
    let x=load64(offset);let y=load64(offset+8);let z=load64(offset+16);
    let c=load64(g+VG_STRUT_C);let s=load64(g+VG_STRUT_S);
    if i<2 {
        s=veh_side(i,s);
        veh_put3(offset,x,veh_dif(c,y,s,z),veh_pair(s,y,c,z));
    }else {
        veh_put3(offset,veh_pair(c,x,s,z),y,veh_dif(c,z,s,x));
    }
    return veh_add(offset,veh_xyz(load64(g+VG_LOWER),veh_side(i,load64(g+VG_LOWER+8)),load64(g+VG_LOWER+16)));
}

// The eye sweeps a circle. Intersect it with the sphere of reachable
// positions about the moving seat. If the two miss, the closest point
// lies on the line of centres. At this extremum the eye velocity is
// perpendicular to the link. Only the seat derivative contributes to
// d(length error)/dq. This remains finite at the linkage toggle.
fn veh_stabilizer(a,i,g) {
    let center=a+VA_BAR;let end=a+VA_EYE;
    let h=veh_link_seat(a,i,g);
    veh_put3(g+VC_LINK_POS,load64(h),veh_side(i,load64(h+8)),load64(h+16));
    let dx=f64_sub(load64(h),load64(center));let dz=f64_sub(load64(h+16),load64(center+16));
    let dy=f64_sub(load64(h+8),load64(end+8));
    let arm=f64_sub(load64(end),load64(center));let d2=veh_norm_sq(dx,dz);
    if !f64_gt(d2,cad_f64_frac(1,1000000000000)) {return cg_fail("Indeterminate stabilizer eye position");}
    let length=veh_length(veh_sub(a+VA_LINK,end));
    let proj=f64_div(f64_sub(f64_add(d2,veh_norm_sq(arm,dy)),veh_sq(length)),f64_mul(cad_f64_two(),arm));
    let disc=f64_sub(d2,veh_sq(proj));
    let root=f64_sqrt(cad_f64_max(0,disc));
    if f64_lt(disc,0) {
        let d=f64_sqrt(d2);proj=cad_f64_clamp(proj,cad_f64_neg(d),d);
    }
    let ex=f64_mul(arm,f64_div(veh_pair(dx,proj,dz,root),d2));
    let ez=f64_mul(arm,f64_div(veh_dif(dz,proj,dx,root),d2));
    veh_put3(g+VC_EYE_POS,f64_add(load64(center),ex),veh_side(i,load64(end+8)),f64_add(load64(center+16),ez));
    store64(g+VC_BAR_ERROR,0);store64(g+VC_LINK_J,0);
    if f64_lt(disc,0) {
        let delta=veh_xyz(f64_sub(dx,ex),dy,f64_sub(dz,ez));
        let span=veh_length(delta);
        if !f64_gt(span,0) {return cg_fail("Stabilizer link collapsed");}
        let shift=veh_xyz(load64(g+VC_SEAT_J),veh_side(i,load64(g+VC_SEAT_J+8)),load64(g+VC_SEAT_J+16));
        store64(g+VC_LINK_J,f64_div(veh_dot(delta,shift),span));
        store64(g+VC_BAR_ERROR,f64_sub(span,length));
    }
    return 1;
}
fn veh_bar_angle(a,g) {
    let dir=f64_sub(load64(a+VA_EYE),load64(a+VA_BAR));
    let dx=f64_mul(dir,f64_sub(load64(g+VC_EYE_POS),load64(a+VA_BAR)));
    let dz=f64_mul(dir,f64_sub(load64(g+VC_EYE_POS+16),load64(a+VA_BAR+16)));
    return f64_atan2(cad_f64_neg(dz),dx);
}

// The solved crank ends rotate about Z. At the outer end, the knuckle
// pin is tilted by the strut lean. Report how far each eye must tilt out
// of its own pin's transverse plane to avoid bending the rod.
fn veh_joint_demand(a,i,g) {
    if i<2 {
        let d=veh_sub(g+VG_OUTER,g+VG_INNER);
        let x=load64(d);let y=load64(d+8);let z=load64(d+16);
        let c=load64(g+VG_STRUT_C);let s=load64(g+VG_STRUT_S);
        let inner=f64_atan2(cad_f64_abs(z),f64_sqrt(veh_norm_sq(x,y)));
        let plane=veh_pair(c,y,s,z);let rise=veh_dif(c,z,s,y);
        let outer=f64_atan2(cad_f64_abs(rise),f64_sqrt(veh_norm_sq(x,plane)));
        store64(g+VC_TIE_INNER,inner);store64(g+VC_TIE_OUTER,outer);
        veh_peak(g+VC_MAX_INNER,inner);veh_peak(g+VC_MAX_OUTER,outer);
        // The socket follows the wishbone. Steering about the stud axis
        // leaves that axis fixed in the yoke. Compare their two local Z
        // axes, independent of body roll, jounce sign and steering angle.
        let ca=load64(g+VG_ARM_C);let sa=load64(g+VG_ARM_S);
        let tilt=f64_atan2(cad_f64_abs(veh_dif(sa,c,ca,s)),veh_pair(ca,c,sa,s));
        store64(g+VC_BALL_TILT,tilt);veh_peak(g+VC_MAX_BALL_TILT,tilt);
    }else {
        let damper=f64_atan2(load64(g+VG_STRUT_S),load64(g+VG_STRUT_C));
        let arm=f64_atan2(load64(g+VG_ARM_S),load64(g+VG_ARM_C));
        let swivel=f64_sub(damper,arm);
        store64(g+VC_FOOT,swivel);veh_peak(g+VC_MAX_FOOT,cad_f64_abs(swivel));
        let span=f64_sub(load64(a+VA_CV_OUT),load64(a+VA_CV_IN));
        let offset=f64_sqrt(veh_norm_sq(f64_sub(load64(g+VG_HUB),load64(a+VA_X)),load64(g+VC_DZ)));
        let angle=f64_atan2(offset,span);
        let plunge=f64_sub(f64_sqrt(veh_norm_sq(offset,span)),span);
        store64(g+VC_CV_ANGLE,angle);store64(g+VC_CV_PLUNGE,plunge);
        veh_peak(g+VC_MAX_CV,angle);veh_peak(g+VC_MAX_PLUNGE,plunge);
    }
    return 1;
}

// A compression spring cannot follow the top seat beyond its free length.
// When unseated we display the coil resting on the lower spring pan.
fn veh_coil_gap(a,stroke) {
    let preload=f64_div(load64(a+VA_PRELOAD),load64(a+VA_SPRING));
    return cad_f64_max(0,cad_f64_neg(f64_add(preload,stroke)));
}

// Minimal rotation carrying the old link axis to the new one. The
// non-collinear spherical ends do not imply any axial stretch.
fn veh_align(from,to) {
    let a=veh_unit(from);let b=veh_unit(to);let cross=veh_cross(a,b);
    let dot=veh_dot(a,b);let denom=f64_add(cad_f64_one(),dot);
    if !f64_gt(denom,cad_f64_frac(1,10000000)) {return cg_fail("Reversed vehicle link");}
    let R=m_take(72);let j=0;
    while j<3 {
        let v=veh_xyz(0,0,0);store64(v+j*8,cad_f64_one());
        let w=veh_cross(cross,v);let col=veh_add(veh_add(v,w),veh_scale(veh_cross(cross,w),f64_div(cad_f64_one(),denom)));
        veh_put3(R+j*24,load64(col),load64(col+8),load64(col+16));j=j+1;
    }
    // The columns above are contiguous. Convert to the row-major convention.
    return veh_rows(veh_xyz(load64(R),load64(R+24),load64(R+48)),
        veh_xyz(load64(R+8),load64(R+32),load64(R+56)),veh_xyz(load64(R+16),load64(R+40),load64(R+64)));
}
fn veh_rows(x,y,z) {let p=m_take(72);m_copy(p,x,24);m_copy(p+24,y,24);m_copy(p+48,z,24);return p;}
