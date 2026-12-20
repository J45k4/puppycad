import "wishbone.flex";

// An extruded road profile in world X. Each row has a start, length,
// peak height, wheel mask and wave number. Heights add above the moving
// posts. Set grad to zero when only the height is needed.
global VR_STRIP_BYTES=40;
global VF_X=0;
global VF_Z=8;
global VF_R=16;
global VF_START=24;
global VF_WIDTH=32;
global VF_RISE=40;
global VF_AREA=48;
global VF_COUNT=56;
global VF_BYTES=64;
fn veh_surface(v,i,X,grad) {
    let h=0;let slope=0;let j=0;let row=load64(v+VE_ROAD);
    while j<load64(v+VE_NROAD) {
        if load64(row+24)&(1<<i) {
            let x=f64_sub(X,load64(row));
            if f64_gt(x,0) && f64_lt(x,load64(row+8)) {
                let k=load64(row+32);let phase=f64_mul(k,x);
                let amp=f64_mul(load64(row+16),cad_f64_half());
                h=veh_muladd(amp,veh_one_minus(f64_cos(phase)),h);
                if grad {slope=veh_muladd(f64_mul(k,amp),f64_sin(phase),slope);}
            }
        }
        row=row+VR_STRIP_BYTES;j=j+1;
    }
    if grad {store64(grad,slope);}
    return h;
}

// Exact integral of the profile between two contact edges. Integrating
// each strip separately also handles overlapping bumps and depressions.
fn veh_road_integral(v,i,left,right) {
    let sum=0;let j=0;let row=load64(v+VE_ROAD);
    while j<load64(v+VE_NROAD) {
        if load64(row+24)&(1<<i) {
            let a=cad_f64_max(0,f64_sub(left,load64(row)));
            let b=cad_f64_min(load64(row+8),f64_sub(right,load64(row)));
            if f64_gt(b,a) {
                let k=load64(row+32);
                let sin_d=f64_sub(f64_sin(f64_mul(k,b)),f64_sin(f64_mul(k,a)));
                let area=f64_sub(f64_sub(b,a),f64_div(sin_d,k));
                sum=veh_muladd(f64_mul(load64(row+16),cad_f64_half()),area,sum);
            }
        }
        row=row+VR_STRIP_BYTES;j=j+1;
    }
    return sum;
}

// Circular segment cut by a straight road. depth is the radial deflection
// and 2*half is the chord length, also d(area)/d(depth).
fn veh_half_chord(r,depth) {
    return f64_sqrt(cad_f64_max(0,f64_mul(depth,f64_sub(f64_mul(cad_f64_two(),r),depth))));
}
fn veh_cap(r,height,half) {
    return veh_dif(veh_sq(r),f64_atan2(half,height),half,height);
}
fn veh_cap_depth(r,area,span) {
    let depth=f64_sub(r,f64_sqrt(cad_f64_max(0,f64_sub(veh_sq(r),f64_mul(veh_sq(span),cad_f64_frac(1,4))))));
    let lo=0;let hi=r;let j=0;
    while j<18 {
        let half=veh_half_chord(r,depth);
        let residual=f64_sub(veh_cap(r,f64_sub(r,depth),half),area);
        if f64_lt(cad_f64_abs(residual),cad_f64_frac(1,10000000000000)) {return depth;}
        if f64_gt(residual,0) {hi=depth;}else {lo=depth;}
        let next=lo;
        if f64_gt(half,0) {next=f64_sub(depth,f64_div(residual,f64_mul(cad_f64_two(),half)));}
        if f64_le(next,lo) || f64_ge(next,hi) {next=f64_mul(cad_f64_half(),f64_add(lo,hi));}
        depth=next;j=j+1;
    }
    return cg_fail("Could not resolve tire contact area within the radial model");
}

// For a circular tread in the XZ section the signed overlap function is
// R^2-u^2-(Z-h(X+u))^2. A zero is a boundary of a contact region. Its
// half derivative also lets us catch grazing and split contacts between
// neighboring search points. All distances in this calculation are metres.
fn veh_overlap(v,i,f,u,derivative) {
    let h=veh_surface(v,i,f64_add(load64(f+VF_X),u),derivative);
    let z=f64_sub(load64(f+VF_Z),h);
    if derivative {store64(derivative,f64_sub(f64_mul(z,load64(derivative)),u));}
    if !f64_gt(z,0) {return cg_fail("Road reaches the hub centre outside the radial tire model");}
    return f64_sub(veh_sq(load64(f+VF_R)),veh_norm_sq(u,z));
}
fn veh_patch_add(v,i,f,end) {
    let start=load64(f+VF_START);let dx=f64_sub(end,start);
    if !f64_gt(dx,0) {return 1;}
    let X=load64(f+VF_X);let a=f64_add(X,start);let b=f64_add(X,end);
    let ha=veh_surface(v,i,a,0);let hb=veh_surface(v,i,b,0);
    let dz=f64_sub(hb,ha);let r=load64(f+VF_R);
    let half=f64_mul(cad_f64_half(),f64_sqrt(veh_norm_sq(dx,dz)));
    let height=f64_sqrt(cad_f64_max(0,f64_sub(veh_sq(r),veh_sq(half))));
    let area=veh_cap(r,height,half);
    // Area between the actual road and the chord of the two intersections.
    let trapezoid=f64_mul(dx,f64_mul(cad_f64_half(),f64_add(ha,hb)));
    area=f64_add(area,f64_sub(veh_road_integral(v,i,a,b),trapezoid));
    if f64_gt(area,0) {
        veh_acc(f+VF_AREA,area);veh_acc(f+VF_WIDTH,dx);veh_acc(f+VF_RISE,dz);
        store64(f+VF_COUNT,load64(f+VF_COUNT)+1);
    }
    return 1;
}
// Safeguarded Newton iteration. Keep a sign bracket throughout and fall
// back to bisection on shallow contacts or discontinuities in curvature.
fn veh_patch_root(v,i,f,a,b,entering,guess) {
    let derivative=m_take(8);let j=0;
    while j<40 && !cg_error {
        if j>=8 || !f64_gt(guess,a) || !f64_lt(guess,b) {
            guess=f64_mul(cad_f64_half(),f64_add(a,b));
        }
        let slope=0;if j<8 {slope=derivative;}
        let value=veh_overlap(v,i,f,guess,slope);
        if f64_eq(value,0) {return guess;}
        if f64_gt(value,0)==entering {b=guess;}else {a=guess;}
        if slope && f64_ne(load64(slope),0) {
            let step=f64_div(f64_mul(cad_f64_half(),value),load64(slope));
            if f64_lt(cad_f64_abs(step),cad_f64_frac(1,100000000000)) {return guess;}
            guess=f64_sub(guess,step);
        }
        j=j+1;
    }
    return f64_mul(cad_f64_half(),f64_add(a,b));
}
fn veh_patch_edge(v,i,f,a,b,entering) {
    let edge=veh_patch_root(v,i,f,a,b,entering,a);
    if entering {store64(f+VF_START,edge);return 1;}
    return veh_patch_add(v,i,f,edge);
}
// In the common single-bump case, (Z-h)*h'' < 1 proves that the
// overlap function is strictly concave. If it is positive at u=0, one
// edge lies on each side. Seed both roots using the local tangent plane.
fn veh_single_patch(v,i,f,h,slope,half) {
    if load64(v+VE_NROAD)!=1 {return 0;}
    let row=load64(v+VE_ROAD);let r=load64(f+VF_R);
    let amp=cad_f64_abs(load64(row+16));let z=load64(f+VF_Z);
    let curvature=f64_mul(cad_f64_half(),f64_mul(amp,veh_sq(load64(row+32))));
    let above=f64_sub(z,h);
    if f64_le(z,amp) || f64_ge(f64_mul(f64_add(z,amp),curvature),cad_f64_one()) || f64_ge(above,r) {return 0;}
    let nz=f64_div(cad_f64_one(),f64_sqrt(f64_add(cad_f64_one(),veh_sq(slope))));
    let center=f64_mul(f64_mul(slope,above),veh_sq(nz));let dx=f64_mul(half,nz);
    let left=veh_patch_root(v,i,f,cad_f64_neg(r),0,1,f64_sub(center,dx));
    let right=veh_patch_root(v,i,f,0,r,0,f64_add(center,dx));
    store64(f+VF_START,left);
    return veh_patch_add(v,i,f,right);
}
fn veh_patch_search(v,i,f,n) {
    let r=load64(f+VF_R);let a=cad_f64_neg(r);let deriv=m_take(8);
    let inside=0;let da=r;let j=1;
    while j<=n && !cg_error {
        let b=f64_mul(r,cad_f64_frac(2*j-n,n));
        let next=f64_gt(veh_overlap(v,i,f,b,deriv),0);let db=load64(deriv);
        if next!=inside {veh_patch_edge(v,i,f,a,b,next);}
        else if (!inside && f64_gt(da,0) && f64_lt(db,0)) || (inside && f64_lt(da,0) && f64_gt(db,0)) {
            let lo=a;let hi=b;let k=0;
            while k<16 {
                let mid=f64_mul(cad_f64_half(),f64_add(lo,hi));
                veh_overlap(v,i,f,mid,deriv);
                if f64_gt(load64(deriv),0)==inside {hi=mid;}else {lo=mid;}
                k=k+1;
            }
            let peak=f64_mul(cad_f64_half(),f64_add(lo,hi));
            if f64_gt(veh_overlap(v,i,f,peak,0),0)!=inside {
                veh_patch_edge(v,i,f,a,peak,!inside);veh_patch_edge(v,i,f,peak,b,inside);
            }
        }
        da=db;a=b;inside=next;j=j+1;
    }
    return !cg_error;
}
fn veh_patch_samples(v,i,x,r) {
    let steps=0;let j=0;let row=load64(v+VE_ROAD);
    while j<load64(v+VE_NROAD) {
        if load64(row+24)&(1<<i) && f64_gt(f64_add(x,r),load64(row))
            && f64_lt(f64_sub(x,r),f64_add(load64(row),load64(row+8))) {
            let n=f64_to_i64_round(f64_div(f64_mul(r,f64_from_i64(16)),load64(row+8)))+1;
            if n>steps {steps=n;}
        }
        j=j+1;row=row+VR_STRIP_BYTES;
    }
    if !steps {return 0;}
    return puppy_limit(steps,6,256)*2;
}

// Area-equivalent tire envelope. The chord sums give the *gradient* of
// the overlap area with respect to the hub. Its direction gives the contact
// normal and its magnitude divided by the equivalent chord is the virtual
// work ratio. Apply that ratio to deflection speed and to transmitted force.
// A flat plane is exact and needs no search or area inversion.
fn veh_contact(v,a,i,g,input,pos) {
    let post=load64(input+40+i*8);let x=load64(pos);let z=load64(pos+16);
    let r=f64_add(load64(a+VA_RADIUS),f64_div(load64(a+VA_REST_LOAD),load64(a+VA_TIRE_K)));
    let slope=m_take(8);let h=f64_add(post,veh_surface(v,i,x,slope));
    store64(g+VC_ROAD,h);store64(g+VC_ROAD_PLANE,h);
    let normal=veh_unit(veh_xyz(cad_f64_neg(load64(slope)),0,cad_f64_one()));
    let gap=f64_mul(f64_sub(z,h),load64(normal+16));
    let depth=cad_f64_max(0,f64_sub(r,gap));
    let count=f64_gt(depth,0);let span=f64_mul(cad_f64_two(),veh_half_chord(r,depth));
    let gain=cad_f64_one();let n=0;
    if load64(v+VE_ENVELOPE) {n=veh_patch_samples(v,i,x,r);}
    if n {
        let f=veh_zero(VF_BYTES);veh_put3(f,x,f64_sub(z,post),r);
        if !veh_single_patch(v,i,f,f64_sub(h,post),load64(slope),f64_mul(span,cad_f64_half()))
            && !veh_patch_search(v,i,f,n) {return 0;}
        if cg_error {return 0;}
        depth=0;count=0;span=0;
        if f64_gt(load64(f+VF_AREA),cad_f64_frac(1,1000000000000)) {
            let dx=load64(f+VF_WIDTH);let dz=load64(f+VF_RISE);
            span=f64_sqrt(veh_norm_sq(dx,dz));count=load64(f+VF_COUNT);
            depth=veh_cap_depth(r,load64(f+VF_AREA),span);if cg_error {return 0;}
            normal=veh_unit(veh_xyz(cad_f64_neg(dz),0,dx));
            gain=f64_div(span,f64_mul(cad_f64_two(),veh_half_chord(r,depth)));
            store64(g+VC_ROAD_PLANE,f64_sub(z,f64_div(f64_sub(r,depth),load64(normal+16))));
        }
    }
    if f64_ge(depth,r) {return cg_fail("Tire deflection exceeds its free radius");}
    store64(g+VC_PATCH_COUNT,count);store64(g+VC_PATCH_LENGTH,span);
    store64(g+VC_PATCH_GAIN,gain);store64(g+VC_DEFL,depth);
    m_copy(g+VC_NORMAL,normal,24);return 1;
}
