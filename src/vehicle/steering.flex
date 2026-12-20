import "contact.flex";

// The two gear outputs share a crank angle. An optional compliant drive
// connects this coordinate to the requested angle. The bounded elastic
// torque comes from a quadratic potential with linear tails. Damping acts
// against the gear housing, so winding the input and losses are distinct.
fn veh_steering_torque(v,error) {
    let cap=load64(v+VE_GEAR_LIMIT);
    return cad_f64_clamp(f64_mul(load64(v+VE_GEAR_K),error),cad_f64_neg(cap),cap);
}
fn veh_gear_energy(v,s) {
    let error=f64_sub(load64(load64(v+VE_INPUT)),load64(s+VS_STEER));
    let torque=veh_steering_torque(v,error);
    return f64_mul(torque,f64_sub(error,f64_div(f64_mul(cad_f64_half(),torque),load64(v+VE_GEAR_K))));
}

// Stop torque acts between upright and strut. Project it through the
// *solved* knuckle, including bump steer. A hard clamp of the angle alone
// would break tie-rod closure. Damping ramps in over the first 0.25 degree
// of compression and releases without tensile contact.
fn veh_knuckle_stop(v,g,out) {
    let angle=f64_atan2(load64(g+VG_STEER_S),load64(g+VG_STEER_C));
    store64(g+VC_KNUCKLE_ANGLE,angle);
    let limit=load64(v+VE_MAX_STEER);
    let offset=f64_sub(angle,cad_f64_clamp(angle,cad_f64_neg(limit),limit));
    store64(g+VC_STOP_OFFSET,offset);
    let torque=f64_mul(load64(v+VE_STOP_K),offset);
    let speed=load64(g+VC_KNUCKLE_RATE);
    if f64_gt(f64_mul(speed,offset),0) {
        let blend=cad_f64_min(cad_f64_one(),f64_mul(f64_from_i64(4),veh_deg(cad_f64_abs(offset))));
        let damp=f64_mul(load64(v+VE_STOP_C),f64_mul(blend,speed));
        torque=f64_add(torque,damp);veh_acc(out+VS_COLUMN_J,f64_mul(damp,speed));
    }
    store64(g+VC_STOP_TORQUE,cad_f64_neg(torque));
    return cad_f64_neg(torque);
}
