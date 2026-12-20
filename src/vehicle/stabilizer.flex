import "steering.flex";

// Height above the local subframe face of the first lever vertex to touch.
fn veh_lever_gap(a,angle) {
    let z=veh_dif(load64(a+VA_PLANE_Z),f64_cos(angle),load64(a+VA_PLANE_X),f64_sin(angle));
    return f64_add(load64(a+VA_PLANE_HEIGHT),z);
}

// The bar has two rotating ends about body Y. A torsional spring couples
// their angles. Compliant drop links transmit axial load to the moving
// seats. The rigid reach diagnostic from geometry.flex remains independent
// of the simulated deflections and never selects a new arm position here.
fn veh_bar_support(a,i,g,s,qd,out) {
    let own=i*8;let other=(i^1)*8;
    let angle=load64(s+VS_BAR+own);let rate=load64(s+VS_BAR_RATE+own);
    if load64(a+VA_MIN_LEVER) {
        store64(g+VC_PLANE_GAP,veh_lever_gap(a,angle));store64(g+VC_PLANE_FORCE,0);
    }
    let twist=f64_sub(angle,load64(s+VS_BAR+other));
    let twist_rate=f64_sub(rate,load64(s+VS_BAR_RATE+other));
    let spring=f64_mul(load64(a+VA_TORSION_K),twist);
    let shaft=veh_muladd(load64(a+VA_TORSION_C),twist_rate,spring);
    let drag=f64_mul(load64(a+VA_PIVOT_C),rate);
    let bar=a+VA_BAR;let end=a+VA_EYE;
    let arm=f64_sub(load64(end),load64(bar));
    let x=f64_mul(arm,f64_cos(angle));let z=cad_f64_neg(f64_mul(arm,f64_sin(angle)));
    let eye=g+VC_EYE_POS;
    veh_put3(eye,f64_add(load64(bar),x),veh_side(i,load64(end+8)),f64_add(load64(bar+16),z));
    let delta=veh_sub(g+VC_LINK_POS,eye);let length=veh_length(delta);
    if !f64_gt(length,cad_f64_frac(1,100000)) {return cg_fail("Collapsed compliant stabilizer link");}
    let stretch=f64_add(load64(a+VA_TRIM_STRETCH),f64_sub(length,veh_length(veh_sub(a+VA_LINK,end))));
    // dE/dtheta=(z,0,-x), e=|seat-eye|-rest. The two Jacobians
    // transform velocity and force in opposite directions by virtual work.
    let jq=f64_div(veh_dot(delta,g+VC_SEAT_J),length);
    let jt=f64_div(veh_dif(load64(delta+16),x,load64(delta),z),length);
    // Measure the signed moment arm relative to the installed branch.
    // A real, stretched link can pass dead center even when a solution
    // for the original length exists, and remain inverted on rebound.
    let leverage=jt;if f64_lt(arm,0) {leverage=cad_f64_neg(jt);}
    store64(g+VC_LINK_ARM,leverage);
    let speed=veh_pair(jq,qd,jt,rate);
    let load=veh_pair(load64(a+VA_AXIAL_K),stretch,load64(a+VA_AXIAL_C),speed);
    let torque=cad_f64_neg(veh_muladd(load,jt,f64_add(shaft,drag)));
    let reaction=f64_mul(load,jq);
    store64(g+VC_LINK_STRETCH,stretch);store64(g+VC_LINK_J,jq);
    store64(g+VC_LINK_FORCE,load);store64(g+VC_TWIST,twist);
    store64(g+VC_TORSION,spring);store64(g+VC_ARM_TORQUE,torque);
    store64(g+VC_ARB,reaction);store64(g+VC_BAR_ANGLE,angle);
    store64(out+VS_BAR+own,rate);
    let loss=veh_pair(drag,rate,load64(a+VA_AXIAL_C),veh_sq(speed));
    if !(i&1) {loss=veh_muladd(load64(a+VA_TORSION_C),veh_sq(twist_rate),loss);}
    veh_acc(out+VS_BAR_J,loss);
    return reaction;
}

// Eliminate each arm's absolute axial acceleration = torque/inertia.
// Its shaft and links react on body Y. Use the absolute angular momentum
// for the transport term and subtract body acceleration to integrate the
// relative angle seen in the CAD assembly.
fn veh_bar_balance(a,i,g,s,rhs,out) {
    let inertia=load64(a+VA_LEVER_I);let moment=load64(g+VC_ARM_TORQUE);
    store64(g+VC_BAR_I,inertia);store64(g+VC_BAR_COUPLING+32,cad_f64_one());
    let angular=s+VS_ANG;
    let h=f64_mul(inertia,f64_add(load64(angular+8),load64(s+VS_BAR_RATE+i*8)));
    veh_acc3(rhs+24,veh_xyz(f64_mul(h,load64(angular+16)),cad_f64_neg(moment),cad_f64_neg(f64_mul(h,load64(angular)))));
    store64(out+VS_BAR_RATE+i*8,f64_div(moment,inertia));return 1;
}
