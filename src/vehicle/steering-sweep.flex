import "geometry.flex";

fn veh_number(o,name,x) {return j_add(o,name,puppy_mass_f64_json(x));}

// cot(outer)-cot(inner)=track/wheelbase, including the straight-ahead
// limit. This is a geometric reference only. Neither wheel is prescribed.
fn veh_ideal_outer(base,track,inner) {
    let sine=f64_sin(inner);
    return f64_atan2(f64_mul(base,sine),veh_pair(base,f64_cos(inner),track,sine));
}

// Probe the very same linkage and Jacobian used for tire and stop forces.
// Scratch corners keep this independent of the current run's loads and pose.
fn veh_steering_sweep(v,result) {
    let a=veh_axle(v,0);
    let base=f64_sub(load64(a+VA_X),load64(veh_axle(v,2)+VA_X));
    let track=f64_mul(cad_f64_two(),load64(a+VA_Y));
    let pivots=f64_mul(cad_f64_two(),load64(a+VA_LOWER+8));
    let left=veh_zero(VC_BYTES);let right=veh_zero(VC_BYTES);
    let o=j_object();let rows=j_array();let bump=j_array();
    veh_number(o,"wheelbaseMm",veh_mm(base));
    veh_number(o,"trackMm",veh_mm(track));
    veh_number(o,"kingpinSpacingMm",veh_mm(pivots));
    veh_number(o,"tieLengthMm",veh_mm(f64_sqrt(load64(a+VA_TIE_LENGTH2))));
    veh_number(o,"onCenterGain",load64(a+VA_STEER_GAIN));
    let peak=0;let pivotPeak=0;let minimum=0;let error=0;let k=-32;
    while k<=32 {
        let cmd=f64_mul(load64(v+VE_MAX_STEER),cad_f64_frac(k,32));
        let mark=m_mark();let i=0;
        while i<2 {
            let g=left;if i {g=right;}
            if !veh_front(a,i,0,cmd,g) || !veh_front_jac(a,i,g,0,0,m_take(24),m_take(24))
                || !f64_gt(load64(g+VC_STEER_S),0) {
                return cg_fail("Steering sweep encountered an unreachable or reversing linkage at trim");
            }
            let arm=load64(g+VC_STEER_ARM);
            if !minimum || f64_lt(arm,minimum) {minimum=arm;}
            error=cad_f64_max(error,load64(g+VG_ERROR));i=i+1;
        }
        m_reset(mark);
        let l=veh_steer_angle(left);let r=veh_steer_angle(right);
        let inner=l;let outer=r;
        if k<0 {inner=cad_f64_neg(r);outer=cad_f64_neg(l);}
        let ideal=veh_ideal_outer(base,track,inner);
        let miss=f64_sub(outer,ideal);
        peak=cad_f64_max(peak,cad_f64_abs(miss));
        let row=j_object();
        veh_number(row,"crankDeg",veh_deg(cmd));
        veh_number(row,"leftDeg",veh_deg(l));veh_number(row,"rightDeg",veh_deg(r));
        veh_number(row,"leftArmMm",veh_mm(load64(left+VC_STEER_ARM)));
        veh_number(row,"rightArmMm",veh_mm(load64(right+VC_STEER_ARM)));
        veh_number(row,"leftGain",load64(left+VC_STEER_S));
        veh_number(row,"rightGain",load64(right+VC_STEER_S));
        veh_number(row,"idealOuterDeg",veh_deg(ideal));
        veh_number(row,"outerErrorDeg",veh_deg(miss));
        // The modeled hub rotates around an offset upright. For a common
        // centre of the actual wheel axes the scrub offset cancels.
        let axisIdeal=veh_ideal_outer(base,pivots,inner);
        let axisError=f64_sub(outer,axisIdeal);
        pivotPeak=cad_f64_max(pivotPeak,cad_f64_abs(axisError));
        veh_number(row,"kingpinIdealOuterDeg",veh_deg(axisIdeal));
        veh_number(row,"kingpinOuterErrorDeg",veh_deg(axisError));
        j_add(rows,0,row);k=k+1;
    }
    // Measure straight-ahead toe change through +/-60 mm ball travel,
    // clipped to the rated travel on vehicles with less suspension stroke.
    let toe=0;k=-6;
    while k<=6 {
        let limit=load64(a+VA_STROKE);if k<0 {limit=load64(a+VA_DROOP);}
        let q=f64_mul(cad_f64_frac(k,6),cad_f64_min(limit,cad_f64_frac(60,1000)));
        let mark=m_mark();
        if !veh_front(a,0,q,0,left) {return cg_fail("Steering sweep cannot close the tie rod through travel");}
        m_reset(mark);
        let row=j_object();let change=veh_steer_angle(left);
        toe=cad_f64_max(toe,cad_f64_abs(change));
        error=cad_f64_max(error,load64(left+VG_ERROR));
        veh_number(row,"ballTravelMm",veh_mm(q));veh_number(row,"leftDeg",veh_deg(change));
        j_add(bump,0,row);k=k+1;
    }
    veh_number(o,"maxAbsOuterErrorDeg",veh_deg(peak));
    veh_number(o,"maxAbsKingpinOuterErrorDeg",veh_deg(pivotPeak));
    veh_number(o,"minMomentArmMm",veh_mm(minimum));
    veh_number(o,"maxTieRodErrorMm",veh_mm(error));
    veh_number(o,"maxAbsBumpSteerDeg",veh_deg(toe));
    j_add(o,"atTrim",rows);j_add(o,"bumpSteer",bump);j_add(result,"steeringSweep",o);
    return 1;
}
