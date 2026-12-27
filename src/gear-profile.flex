// Involute spur gears. Lengths inside the solver are doubles in nm,
// angles are radians. Keep the analytic flank and fillet data so a drawing
// consumer need not infer cutter dimensions from the display tessellation.
fn puppy_gear_pi() {return 0x400921fb54442d18;}

fn puppy_gear_scalar(spec,key,fallback) {
    let v=j_get(spec,key);if v {return cg_number(v);}return fallback;
}

fn puppy_gear_count(spec,key,fallback,low,high) {
    let n=j_get(spec,key);
    if !n {return fallback;}
    if j_kind(n)!=1 || j_value(n)<low || j_value(n)>high {
        return cg_fail(m_cat("Out of range gear parameter ",key));
    }
    return j_value(n);
}

fn puppy_gear_key(key) {
    return m_eq(key,"teeth") || m_eq(key,"moduleMm") || m_eq(key,"internal") || m_eq(key,"pressureAngleDeg")
        || m_eq(key,"profileShift") || m_eq(key,"thinningMm") || m_eq(key,"filletMm") || m_eq(key,"tipReliefMm")
        || m_eq(key,"phaseDeg") || m_eq(key,"flankSegments") || m_eq(key,"filletSegments") || m_eq(key,"arcSegments");
}

fn puppy_gear_interpolate(a,b,i,n) {
    return f64_add(a,f64_mul(f64_sub(b,a),f64_div(f64_from_i64(i),f64_from_i64(n))));
}

fn puppy_gear_polar(r,angle) {
    return cg_v(f64_mul(r,f64_cos(angle)),f64_mul(r,f64_sin(angle)),0);
}

fn puppy_gear_root(r,base,fillet,angle,sign) {
    // At tangency the fillet centre is on the involute normal, i.e. a
    // tangent to the base circle. Its radius is root +/- fillet.
    let one=f64_from_i64(1);let half=f64_div(puppy_gear_pi(),f64_from_i64(2));
    let sf=f64_mul(sign,fillet);
    let centre_radius=f64_add(r,sf);
    let square=f64_sub(f64_mul(centre_radius,centre_radius),f64_mul(base,base));
    let t=0;let start=0;
    if f64_lt(0,square) {
        t=f64_div(f64_sub(f64_sqrt(square),sf),base);
    }
    if f64_lt(0,t) {
        start=f64_mul(base,f64_sqrt(f64_add(one,f64_mul(t,t))));
    }else {
        if f64_lt(sign,0) {return cg_fail("Internal root fillet does not meet the involute");}
        // Below the base circle continue the tangent radially, then
        // blend it into the root circle. No fictitious involute at r<rb.
        t=0;start=f64_sqrt(f64_mul(r,f64_add(r,f64_add(fillet,fillet))));
    }
    let a=f64_atan2(t,one);
    let phi=f64_sub(angle,f64_sub(t,a));
    let delta=f64_atan2(f64_mul(sf,f64_cos(a)),f64_add(start,f64_mul(sf,f64_sin(a))));
    let root_angle=f64_add(phi,delta);
    let centre=puppy_gear_polar(centre_radius,root_angle);
    let begin=root_angle;if f64_lt(0,sign) {begin=f64_sub(begin,puppy_gear_pi());}
    let end=f64_sub(f64_sub(phi,a),f64_mul(sign,half));
    let out=m_take(48);
    store64(out,t);store64(out+8,root_angle);store64(out+16,centre);
    store64(out+24,begin);store64(out+32,end);store64(out+40,start);
    return out;
}

// Root to tip on the +Y half of one tooth (one space for a ring gear).
fn puppy_gear_half(root,fillet,base,angle,tip_t,blend_count,flank_count) {
    let points=cg_array();let i=0;let center=load64(root+16);
    while i<blend_count {
        let q=puppy_gear_interpolate(load64(root+24),load64(root+32),i,blend_count);
        let point=puppy_gear_polar(fillet,q);
        store64(point,f64_add(load64(point),load64(center)));
        store64(point+8,f64_add(load64(point+8),load64(center+8)));
        cg_push(points,point);i=i+1;
    }
    if !load64(root) && f64_lt(f64_add(load64(root+40),f64_from_i64(2)),base) {
        cg_push(points,puppy_gear_polar(load64(root+40),angle));
    }
    i=0;
    while i<=flank_count {
        let t=puppy_gear_interpolate(load64(root),tip_t,i,flank_count);
        let a=f64_sub(angle,t);
        // Rotate (rb, rb*t) by (base half angle - t).
        let ct=f64_cos(a);let st=f64_sin(a);
        cg_push(points,cg_v(f64_mul(base,f64_sub(ct,f64_mul(t,st))),
            f64_mul(base,f64_add(st,f64_mul(t,ct))),0));
        i=i+1;
    }
    return points;
}

fn puppy_gear_point(points,p,c,s,mirror,ends) {
    let x=load64(p);let y=load64(p+8);if mirror {y=f64_math_neg(y);}
    let a=f64_to_i64_round(f64_sub(f64_mul(x,c),f64_mul(y,s)));
    let b=f64_to_i64_round(f64_add(f64_mul(x,s),f64_mul(y,c)));
    if !pc_first(points) {store64(ends,a);store64(ends+8,b);}
    else if a==load64(ends+16) && b==load64(ends+24) {
        return cg_fail("Coincident profile points at 1 nm precision. Reduce sampling or revise the tooth");
    }
    store64(ends+16,a);store64(ends+24,b);
    let pair=j_array();j_add(pair,0,cg_json_number(a));j_add(pair,0,cg_json_number(b));
    cg_json_push(points,pair);return 1;
}

fn puppy_gear_repeat(half,z,step,phase,internal,arcs) {
    let points=cg_json_array();let n=cg_count(half);let tooth=0;let ends=m_take(32);
    while tooth<z {
        let rotation=f64_add(phase,f64_mul(f64_from_i64(tooth),step));
        let c=f64_cos(rotation);let s=f64_sin(rotation);
        let side=0;
        while side<2 {
            let i=0;let p=0;
            while i<n {
                let idx=i;if side!=internal {idx=n-i-1;}
                p=cg_at(half,idx);
                if !puppy_gear_point(points,p,c,s,!side,ends) {return 0;}
                i=i+1;
            }
            // Tip and root arcs exclude endpoints already on the flanks.
            let x=load64(p);let y=load64(p+8);let a=f64_atan2(y,x);
            let start=f64_math_neg(a);let end=a;
            if side {start=a;end=f64_sub(step,a);}
            let radius=f64_sqrt(f64_add(f64_mul(x,x),f64_mul(y,y)));
            i=1;
            while i<arcs {
                let q=puppy_gear_polar(radius,puppy_gear_interpolate(start,end,i,arcs));
                if !puppy_gear_point(points,q,c,s,0,ends) {return 0;}
                i=i+1;
            }
            side=side+1;
        }
        tooth=tooth+1;
    }
    if load64(ends)==load64(ends+16) && load64(ends+8)==load64(ends+24) {
        return cg_fail("The closing edge collapses at 1 nm precision");
    }
    return points;
}

// Linear interpolation error is at most max(|p''|) * delta^2 / 8.
// For involute roll t, |p''(t)| = rb * sqrt(1 + t^2). For each circular
// segment parameterised by angle, the bound uses the arc radius.
fn puppy_gear_bound(prev,radius,span,count) {
    let delta=f64_div(span,f64_from_i64(count));
    let error=f64_div(f64_mul(radius,f64_mul(delta,delta)),f64_from_i64(8));
    if f64_lt(prev,error) {return error;}
    return prev;
}

fn puppy_gear_mm(out,key,x) {return j_add(out,key,cg_json_number(f64_to_i64_round(x)));}
fn puppy_gear_unit(out,key,x) {return puppy_gear_mm(out,key,f64_mul(x,f64_from_i64(1000000)));}

fn puppy_gear_profile(spec) {
    cg_begin();
    if j_kind(spec)!=4 {return cg_fail("Expected a gear profile object");}
    let field=load64(spec+16);let seen=j_object();
    while field {
        let key=load64(field+32);
        if !puppy_gear_key(key) {return cg_fail(m_cat("Unknown gear field ",key));}
        if j_get(seen,key) {return cg_fail(m_cat("Duplicate gear field ",key));}
        j_add(seen,key,j_number(1));
        field=load64(field+24);
    }
    let z=puppy_gear_count(spec,"teeth",0,6,400);
    let flanks=puppy_gear_count(spec,"flankSegments",8,4,128);
    let blends=puppy_gear_count(spec,"filletSegments",3,2,64);
    let arcs=puppy_gear_count(spec,"arcSegments",2,1,64);
    if cg_error {return 0;}
    let mm=cg_number(j_get(spec,"moduleMm"));
    let pa=puppy_gear_scalar(spec,"pressureAngleDeg",20000000);
    let x=puppy_gear_scalar(spec,"profileShift",0);
    let thin=puppy_gear_scalar(spec,"thinningMm",0);
    let f=puppy_gear_scalar(spec,"filletMm",mm*22/100);
    let relief=puppy_gear_scalar(spec,"tipReliefMm",0);
    let phase=puppy_gear_scalar(spec,"phaseDeg",0);
    if cg_error {return 0;}
    if !z || mm<50000 || mm>25000000 || z*mm>4800000000 || pa<14000000 || pa>35000000
        || cg_abs(x)>1000000 || thin<0 || thin*2>mm || f<1000 || f*2>mm || relief<0 || relief*2>mm {
        return cg_fail("Invalid tooth count, module, pressure angle, shift, fillet, thinning or tip relief");
    }
    if 2*z*(flanks+blends+arcs+1)>32768 {return cg_fail("Gear exceeds 32768 points. Reduce the sampling counts");}
    if j_get(spec,"internal") && j_kind(j_get(spec,"internal"))!=5 {return cg_fail("internal must be boolean");}
    let internal=j_value(j_get(spec,"internal"));let direction=1;if internal {direction=-1;}
    let sign=f64_from_i64(direction);let one=f64_from_i64(1);let two=f64_from_i64(2);
    let theta=pc_radians(pa);let sin=f64_sin(theta);let cos=f64_cos(theta);
    let tan=f64_div(sin,cos);let count=f64_from_i64(z);let step=f64_div(f64_add(puppy_gear_pi(),puppy_gear_pi()),count);
    let m=f64_from_i64(mm);let pitch=f64_div(f64_mul(m,count),two);let base=f64_mul(pitch,cos);
    let shift=f64_div(f64_from_i64(x),f64_from_i64(1000000));
    let min_shift=f64_sub(one,f64_mul(f64_div(count,two),f64_mul(sin,sin)));
    if !internal && f64_lt(shift,min_shift) {return cg_fail("Undercut risk for a standard rack. Increase profileShift or teeth");}
    let shifted=f64_add(pitch,f64_mul(m,shift));
    let tip=f64_add(shifted,f64_from_i64(direction*(mm-relief)));
    let bottom=f64_sub(shifted,f64_from_i64(direction*mm*5/4));
    if !f64_lt(base,tip) || !f64_lt(0,bottom) {return cg_fail("Tooth tip below the base circle or invalid root");}
    let half_pitch=f64_div(step,f64_from_i64(4));
    let mod=f64_sub(f64_mul(two,f64_mul(shift,tan)),f64_div(f64_from_i64(direction*thin),m));
    let half=f64_add(half_pitch,f64_div(mod,count));
    let angle=f64_add(half,f64_sub(tan,theta));
    let ratio=f64_div(tip,base);let tip_t=f64_sqrt(f64_sub(f64_mul(ratio,ratio),one));
    let tip_angle=f64_sub(angle,f64_sub(tip_t,f64_atan2(tip_t,one)));
    let root=puppy_gear_root(bottom,base,f64_from_i64(f),angle,sign);
    if !root {return 0;}
    let root_angle=load64(root+8);let boundary=f64_div(step,two);
    if !f64_lt(0,tip_angle) || !f64_lt(tip_angle,boundary) || !f64_lt(0,root_angle)
        || !f64_lt(root_angle,boundary) || !f64_lt(0,f64_mul(sign,f64_sub(tip_t,load64(root)))) {
        return cg_fail("Pointed tooth, overlapping fillet or empty involute");
    }
    let curve=puppy_gear_half(root,f64_from_i64(f),base,angle,tip_t,blends,flanks);
    let points=puppy_gear_repeat(curve,z,step,pc_radians(phase),internal,arcs);
    if !points {return 0;}
    let rmax=tip;if internal {rmax=bottom;}
    let error=puppy_gear_bound(0,rmax,f64_sub(tip_t,load64(root)),flanks);
    error=puppy_gear_bound(error,f64_from_i64(f),f64_sub(load64(root+32),load64(root+24)),blends);
    let tip_span=f64_mul(two,tip_angle);let root_span=f64_mul(two,root_angle);
    if internal {tip_span=f64_sub(step,tip_span);}else {root_span=f64_sub(step,root_span);}
    error=puppy_gear_bound(error,tip,tip_span,arcs);
    error=puppy_gear_bound(error,bottom,root_span,arcs);
    let out=j_object();j_add(out,"ok",j_new(5,1));cg_j_int(out,"teeth",z);j_add(out,"internal",j_new(5,internal));
    cg_j_int(out,"flankSegments",flanks);cg_j_int(out,"filletSegments",blends);cg_j_int(out,"arcSegments",arcs);
    // Include coordinate rounding and a possible sub-2 nm radial extension.
    j_add(out,"chordErrorBoundMm",cg_json_number(f64_to_i64_round(error)+4));
    j_add(out,"moduleMm",cg_json_number(mm));j_add(out,"pressureAngleDeg",cg_json_number(pa));
    j_add(out,"profileShift",cg_json_number(x));j_add(out,"thinningMm",cg_json_number(thin));
    j_add(out,"phaseDeg",cg_json_number(phase));j_add(out,"tipReliefMm",cg_json_number(relief));
    j_add(out,"filletMm",cg_json_number(f));
    puppy_gear_mm(out,"pitchDiameterMm",f64_mul(two,pitch));puppy_gear_mm(out,"baseDiameterMm",f64_mul(two,base));
    puppy_gear_mm(out,"tipDiameterMm",f64_mul(two,tip));puppy_gear_mm(out,"rootDiameterMm",f64_mul(two,bottom));
    puppy_gear_mm(out,"joinDiameterMm",f64_mul(two,load64(root+40)));
    puppy_gear_mm(out,"pitchThicknessMm",f64_mul(f64_add(pitch,pitch),half));
    if internal {
        // The reference space width on an internal contour complements the tooth.
        cg_j_set(out,"pitchThicknessMm",cg_json_number(f64_to_i64_round(f64_mul(pitch,f64_sub(step,f64_mul(two,half))))));
    }
    puppy_gear_unit(out,"baseHalfAngleRad",angle);
    puppy_gear_unit(out,"startRoll",load64(root));puppy_gear_unit(out,"tipRoll",tip_t);
    j_add(out,"pointsMm",points);
    return out;
}
