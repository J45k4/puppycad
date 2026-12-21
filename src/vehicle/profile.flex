import "dynamics.flex";
import "eps-profile.flex";

// Fail on malformed physical data. No implicit default car or per-part
// bounding-box masses. Run overrides leave the stored study untouched.
// In particular, a typo in a parameter sweep must not produce an apparently
// valid family of identical runs.
fn veh_options(obj,allowed) {
    if !obj {return 1;}
    if j_kind(obj)!=4 {return cg_fail("Expected a vehicle parameter object");}
    let node=load64(obj+16);
    while node {
        let name=load64(node+32);let found=0;let start=0;
        while load8(allowed+start) && !found {
            let end=start;
            while load8(allowed+end) && load8(allowed+end)!=32 {end=end+1;}
            if end-start==m_len(name) && m_eq(name,m_slice(allowed+start,end-start)) {found=1;}
            start=end;if load8(allowed+start) {start=start+1;}
        }
        if !found {return cg_fail(m_cat("Unknown vehicle parameter ",name));}
        node=load64(node+24);
    }
    return 1;
}
fn veh_value(node,key,lo,hi) {
    if j_kind(node)!=1 && j_kind(node)!=6 {return cg_fail(m_cat("Expected a vehicle number for ",key));}
    let x=puppy_sim_node_num(node,0);
    if !f64_is_finite(x) || f64_lt(x,f64_from_i64(lo)) || f64_gt(x,f64_from_i64(hi)) {
        return cg_fail(m_cat("Vehicle value outside allowed range for ",key));
    }
    return x;
}
fn veh_field(obj,defaults,key) {
    let val=j_get(obj,key);if val {return val;}return j_get(defaults,key);
}
fn veh_param(obj,defaults,key,lo,hi) {return veh_value(veh_field(obj,defaults,key),key,lo,hi);}
fn veh_size(obj,defaults,key,fallback,lo,hi) {
    let p=veh_field(obj,defaults,key);if !p {return fallback;}
    if j_kind(p)!=1 || j_value(p)<lo || j_value(p)>hi {return cg_fail(m_cat("Invalid vehicle integer for ",key));}
    return j_value(p);
}
fn veh_array(p,key,dest,n,lo,hi,scale) {
    if j_kind(p)!=3 || cg_j_count(p)!=n {return cg_fail(m_cat("Incorrect vehicle vector length for ",key));}
    let k=pc_first(p);let i=0;
    while k && !cg_error {
        store64(dest+i*8,f64_mul(scale,veh_value(k,key,lo,hi)));
        k=load64(k+24);i=i+1;
    }
    return !cg_error;
}
fn veh_point(obj,key,dest) {return veh_array(j_get(obj,key),key,dest,3,-5000,5000,cad_f64_frac(1,1000));}

fn veh_damper_map(a,rows) {
    if !rows {return 1;}
    let n=cg_j_count(rows);
    if j_kind(rows)!=3 || n<3 || n>64 {return cg_fail("damperCurve needs 3..64 [m/s, N] pairs");}
    let p=m_take(n*16);store64(a+VA_DAMPER_MAP,p);store64(a+VA_DAMPER_N,n);
    let r=pc_first(rows);let zero=0;
    while r {
        if !veh_array(r,"damperCurve",p,2,-100000,100000,cad_f64_one()) {return 0;}
        let x=load64(p);let f=load64(p+8);
        if f64_gt(cad_f64_abs(x),f64_from_i64(30)) || f64_lt(f64_mul(x,f),0)
            || (f64_eq(x,0) && f64_ne(f,0)) || (p!=load64(a+VA_DAMPER_MAP) && !f64_gt(x,load64(p-16))) {
            return cg_fail("Damper speeds must increase, and forces must dissipate energy");
        }
        if f64_eq(x,0) {zero=1;}
        p=p+16;r=load64(r+24);
    }
    if !zero || !f64_lt(load64(load64(a+VA_DAMPER_MAP)),0) || !f64_gt(load64(p-16),0) {
        return cg_fail("Damper curve needs rebound, [0,0] and compression");
    }
    return 1;
}

// Close-coiled round wire: k = G d^4 / (8 D^3 N_active). G is in
// N/mm^2. A measured spring rate, when supplied, overrides this estimate.
fn veh_read_spring(a,base,params) {
    let coil=j_get(base,"coil");let k=0;
    if coil {
        let wire=veh_param(coil,0,"wireMm",1,100);
        let mean=veh_param(coil,0,"meanDiameterMm",1,500);
        let turns=veh_param(coil,0,"turns",1,100);
        let end=veh_param(coil,0,"closedTurnsPerEnd",0,10);
        let active=f64_sub(turns,f64_mul(cad_f64_two(),end));
        let height=veh_param(coil,0,"inactiveHeightMm",0,500);
        let shear=veh_param(coil,0,"shearModulusMPa",1000,200000);
        if !f64_gt(mean,wire) || !f64_gt(active,0)
            || !f64_gt(f64_sub(load64(a+VA_COIL_TOP),load64(a+VA_COIL_BOTTOM)),veh_m(f64_mul(cad_f64_two(),height))) {
            return cg_fail("Invalid coil geometry or inactive height");
        }
        let den=f64_mul(f64_from_i64(8),f64_mul(cad_f64_pow3(mean),active));
        k=f64_div(f64_mul(shear,veh_sq(veh_sq(wire))),den);
        store64(a+VA_ACTIVE,active);store64(a+VA_END_TURNS,end);
        store64(a+VA_END_MM,veh_m(height));store64(a+VA_SOLID,veh_m(f64_mul(turns,wire)));
        if !f64_gt(f64_sub(load64(a+VA_COIL_TOP),load64(a+VA_COIL_BOTTOM)),load64(a+VA_SOLID)) {
            return cg_fail("Installed coil is already at or below solid height");
        }
        store64(a+VA_K_GEOMETRY,k);
    }
    if veh_field(params,base,"springNPerMm") {k=veh_param(params,base,"springNPerMm",1,2000);}
    if !f64_ge(k,cad_f64_one()) || f64_gt(k,f64_from_i64(2000)) {return cg_fail("Expected a spring rate in 1..2000 N/mm");}
    store64(a+VA_SPRING,veh_mm(k));return !cg_error;
}

fn veh_read_steering(v,base,params) {
    if !base && !params {return 1;}
    let options="model inertiaKgM2 stiffnessNmPerRad dampingNmsPerRad torqueLimitNm stopNmPerRad stopNmsPerRad";
    if !veh_options(base,options) || !veh_options(params,options) {return 0;}
    let model=veh_field(params,base,"model");
    if model && j_kind(model)!=2 {return cg_fail("Invalid steering model");}
    if model && m_eq(j_value(model),"prescribed") {
        if !veh_options(params,"model") {return 0;}
        return 1;
    }
    if model && !m_eq(j_value(model),"compliant") {return cg_fail("Steering model must be prescribed or compliant");}
    store64(v+VE_GEAR_I,veh_param(params,base,"inertiaKgM2",0,200));
    store64(v+VE_GEAR_K,veh_param(params,base,"stiffnessNmPerRad",1,1000000));
    store64(v+VE_GEAR_C,veh_param(params,base,"dampingNmsPerRad",0,5000));
    store64(v+VE_GEAR_LIMIT,veh_param(params,base,"torqueLimitNm",1,50000));
    store64(v+VE_STOP_K,veh_param(params,base,"stopNmPerRad",0,5000000));
    store64(v+VE_STOP_C,veh_param(params,base,"stopNmsPerRad",0,10000));
    if !f64_gt(load64(v+VE_GEAR_I),0) {return cg_fail("Steering inertia must be positive");}
    return !cg_error;
}

// A lower support face beneath the rearward lever. The critical corner
// is specified in the body XZ frame relative to the installed bar axis.
fn veh_read_subframe(a,face) {
    if !face || (j_kind(face)==5 && !j_value(face)) {return 1;}
    if !veh_options(face,"vertexXZmm topZmm frameId frameTopLocalMm") {return 0;}
    if j_get(face,"frameId") || j_get(face,"frameTopLocalMm") {
        let id=j_string(face,"frameId");
        if !m_len(id) {return cg_fail("Subframe datum needs frameId");}
        if !veh_point(face,"frameTopLocalMm",a+VA_FRAME_LOCAL) {return 0;}
        store64(a+VA_FRAME_ID,m_slice(id,m_len(id)));
    }
    if !veh_array(j_get(face,"vertexXZmm"),"vertexXZmm",a+VA_PLANE_X,2,-1000,1000,cad_f64_frac(1,1000)) {return 0;}
    let z=veh_m(veh_param(face,0,"topZmm",-5000,5000));
    store64(a+VA_PLANE_HEIGHT,f64_sub(load64(a+VA_BAR+16),z));
    let lo=cad_f64_neg(f64_mul(cad_f64_pi(),cad_f64_half()));let hi=0;
    if !f64_gt(load64(a+VA_PLANE_HEIGHT),0) || !f64_gt(veh_lever_gap(a,hi),0)
        || !f64_lt(veh_lever_gap(a,lo),0) || !f64_lt(load64(a+VA_EYE),load64(a+VA_BAR)) {
        return cg_fail("Subframe plane must intercept a rearward lever below trim");
    }
    let i=0;
    while i<58 {
        let mid=f64_mul(f64_add(lo,hi),cad_f64_half());
        if f64_gt(veh_lever_gap(a,mid),0) {hi=mid;}else {lo=mid;}
        i=i+1;
    }
    store64(a+VA_MIN_LEVER,hi);
    let x=veh_pair(load64(a+VA_PLANE_X),f64_cos(hi),load64(a+VA_PLANE_Z),f64_sin(hi));
    store64(a+VA_PLANE_MR,cad_f64_neg(x));
    return !cg_error;
}

fn veh_read_edge(obj,key,p) {
    let edge=j_get(obj,key);
    if j_kind(edge)!=3 || cg_j_count(edge)!=2 {return cg_fail(m_cat("Expected two edge endpoints in ",key));}
    let start=pc_first(edge);let mm=cad_f64_frac(1,1000);
    if !veh_array(start,key,p,3,-5000,5000,mm) || !veh_array(load64(start+24),key,p+24,3,-5000,5000,mm) {return 0;}
    return f64_gt(veh_length(veh_sub(p,p+24)),mm) || cg_fail("Wishbone contact edge shorter than 1 mm");
}
fn veh_read_wishbone(a,front,obj) {
    if !obj || (j_kind(obj)==5 && !j_value(obj)) {return 1;}
    if !front || load64(a+VA_MIN_LEVER) {return cg_fail("Wishbone contact requires a front axle without a subframe stop");}
    if !veh_options(obj,"armEdgeMm leverEdgeMm linkEdgeMm jounceMm skinMm leverSearchDeg linkSearchDeg") {return 0;}
    let w=veh_zero(VW_GRID+48*(VW_N+1));
    if !veh_read_edge(obj,"armEdgeMm",w+VW_ARM) || !veh_read_edge(obj,"leverEdgeMm",w+VW_LEVER)
        || !veh_read_edge(obj,"linkEdgeMm",w+VW_LINK)
        || !veh_array(j_get(obj,"jounceMm"),"jounceMm",w+VW_MIN_Q,2,-500,500,cad_f64_frac(1,1000))
        || !veh_array(j_get(obj,"leverSearchDeg"),"leverSearchDeg",w+VW_BRACKETS,2,-179,0,veh_rad(cad_f64_one()))
        || !veh_array(j_get(obj,"linkSearchDeg"),"linkSearchDeg",w+VW_BRACKETS+16,2,0,179,veh_rad(cad_f64_one())) {return 0;}
    if !f64_lt(load64(w+VW_MIN_Q),0) || !f64_gt(load64(w+VW_MAX_Q),0)
        || !f64_gt(load64(w+VW_BRACKETS),load64(w+VW_BRACKETS+8))
        || !f64_lt(load64(w+VW_BRACKETS+16),load64(w+VW_BRACKETS+24)) {
        return cg_fail("Wishbone range must span trim and search from inside to outside");
    }
    store64(w+VW_SKIN,veh_m(veh_param(obj,0,"skinMm",0,1)));
    return !cg_error && veh_edge_map(a,w);
}

// The six tensor entries follow query --mass in the installed axes.
// Reflect the centre and the XY and YZ products for the right side.
fn veh_read_drop(a,obj) {
    if !obj || (j_kind(obj)==5 && !j_value(obj)) {return 1;}
    if !veh_options(obj,"massKg centerFromEyeMm inertiaTensorKgM2") {return 0;}
    let m=veh_value(j_get(obj,"massKg"),"massKg",0,200);
    if !f64_gt(m,0) {return cg_fail("Drop link massKg must be positive");}
    let r=m_take(24);let p=m_take(48);
    if !veh_point(obj,"centerFromEyeMm",r)
        || !veh_array(j_get(obj,"inertiaTensorKgM2"),"inertiaTensorKgM2",p,6,-200,200,cad_f64_one()) {return 0;}
    store64(a+VA_DROP,m_take(2*VM_BYTES));
    let i=0;
    while i<2 {
        let link=veh_link_mass(a,i);
        store64(link+VM_MASS,m);m_copy(link+VM_OFFSET,veh_mirror(i,r),24);
        let xy=veh_side(i,load64(p+24));let xz=load64(p+32);let yz=veh_side(i,load64(p+40));
        let I=link+VM_INERTIA;
        veh_put3(I,load64(p),xy,xz);veh_put3(I+24,xy,load64(p+8),yz);veh_put3(I+48,xz,yz,load64(p+16));
        if !veh_physical_tensor(I) {return cg_fail("Nonphysical drop link inertiaTensorKgM2");}
        i=i+1;
    }
    return 1;
}

// A solid or tubular round shaft, J=pi*(Do^4-Di^4)/32. Geometric
// stiffness is retained when a measured torsional stiffness overrides it.
fn veh_read_stabilizer(a,axle,overrides,front) {
    let base=j_get(axle,"stabilizer");let params=j_get(overrides,"stabilizer");
    if !base && !params {return 1;}
    let options="model outerDiameterMm innerDiameterMm activeLengthMm shearModulusMPa stiffnessNmPerRad dampingNmsPerRad leverInertiaKgM2 pivotDampingNmsPerRad linkNPerMm linkNsPerM subframe wishbone dropLink";
    if !veh_options(base,options) || !veh_options(params,options) {return 0;}
    let model=veh_field(params,base,"model");
    if model && j_kind(model)!=2 {return cg_fail("Invalid stabilizer model");}
    if model && m_eq(j_value(model),"equivalent") {return veh_options(params,"model");}
    if model && !m_eq(j_value(model),"torsion") {return cg_fail("Stabilizer model must be torsion or equivalent");}
    if !load64(a+VA_HAS_BAR) {return cg_fail("Torsion requires stabilizer geometry");}
    if j_get(overrides,"linkStopNPerMm") || j_get(overrides,"linkStopNsPerM") || j_get(overrides,"antiRollNPerMm") {
        return cg_fail("Use stabilizer.linkNPerMm and linkNsPerM or select the equivalent stabilizer model");
    }
    let outer=veh_m(veh_param(params,base,"outerDiameterMm",1,200));
    let inner=veh_m(veh_param(params,base,"innerDiameterMm",0,200));
    let length=veh_m(veh_param(params,base,"activeLengthMm",1,10000));
    let shear=f64_mul(f64_from_i64(1000000),veh_param(params,base,"shearModulusMPa",1,500000));
    if cg_error {return 0;}
    if !f64_gt(outer,inner) {return cg_fail("Stabilizer outer diameter must exceed bore");}
    let polar=f64_mul(f64_div(cad_f64_pi(),f64_from_i64(32)),f64_sub(veh_sq(veh_sq(outer)),veh_sq(veh_sq(inner))));
    let k=f64_div(f64_mul(shear,polar),length);
    store64(a+VA_TORSION_MODULUS,f64_div(f64_mul(cad_f64_two(),polar),outer));
    store64(a+VA_TORSION_REF,k);
    if veh_field(params,base,"stiffnessNmPerRad") {k=veh_param(params,base,"stiffnessNmPerRad",0,1000000);}
    store64(a+VA_TORSION_K,k);
    store64(a+VA_TORSION_C,veh_param(params,base,"dampingNmsPerRad",0,100));
    store64(a+VA_PIVOT_C,veh_param(params,base,"pivotDampingNmsPerRad",0,100));
    store64(a+VA_AXIAL_K,veh_mm(veh_param(params,base,"linkNPerMm",1,20000)));
    store64(a+VA_AXIAL_C,veh_param(params,base,"linkNsPerM",0,50000));
    store64(a+VA_LEVER_I,veh_param(params,base,"leverInertiaKgM2",0,100));
    if !f64_gt(load64(a+VA_LEVER_I),0) {return cg_fail("Stabilizer lever inertia must be positive");}
    return veh_read_drop(a,veh_field(params,base,"dropLink"))
        && veh_read_subframe(a,veh_field(params,base,"subframe"))
        && veh_read_wishbone(a,front,veh_field(params,base,"wishbone")) && !cg_error;
}

// Limit the requested RK4 step for the fastest nominal angular modes.
fn veh_step_bound(v,rate) {
    let step=load64(v+VE_STEP_US);
    while f64_gt(f64_mul(rate,cad_f64_frac(step,1000000)),cad_f64_two()) {
        if step<=125 {return cg_fail("Steering or stabilizer requires a step below 125 us");}
        step=step/2;
    }
    store64(v+VE_STEP_US,step);
    return 1;
}
// For I s² + c s + k = 0, the pole magnitude is bounded by R iff
// k <= I R² and c R <= I R² + k. Both conditions are affine in
// projected link leverage squared and shaft participation. Check their
// four extrema: zero/full lever arm and common/differential rotation.
// The bare lever inertia omits any positive contribution from the link.
fn veh_lever_rate(a) {
    let r2=veh_sq(f64_sub(load64(a+VA_EYE),load64(a+VA_BAR)));
    let inertia=load64(a+VA_LEVER_I);let rate=0;let j=0;
    while j<4 {
        let arm=0;let shaft=0;
        if j&1 {arm=r2;}if j&2 {shaft=cad_f64_two();}
        let k=veh_pair(arm,load64(a+VA_AXIAL_K),shaft,load64(a+VA_TORSION_K));
        let c=f64_add(load64(a+VA_PIVOT_C),veh_pair(arm,load64(a+VA_AXIAL_C),shaft,load64(a+VA_TORSION_C)));
        let half=f64_div(f64_mul(cad_f64_half(),c),inertia);
        let natural=f64_div(k,inertia);let disc=f64_sub(veh_sq(half),natural);
        let magnitude=f64_sqrt(natural);
        if f64_gt(disc,0) {magnitude=f64_add(half,f64_sqrt(disc));}
        rate=cad_f64_max(rate,magnitude);j=j+1;
    }
    return rate;
}
fn veh_rotary_steps(v) {
    let two=cad_f64_two();let i=0;
    while i<4 {
        let a=veh_axle(v,i);
        if load64(a+VA_MIN_LEVER) || load64(a+VA_WISH) {store64(v+VE_CONTACTS,load64(v+VE_CONTACTS)|(3<<i));}
        if load64(a+VA_LEVER_I) && !veh_step_bound(v,veh_lever_rate(a)) {return 0;}
        i=i+2;
    }
    if load64(v+VE_GEAR_I) {
        let inertia=veh_muladd(two,load64(veh_axle(v,0)+VA_TRANSVERSE_I),load64(v+VE_GEAR_I));
        let k=veh_muladd(two,load64(v+VE_STOP_K),load64(v+VE_GEAR_K));
        let c=veh_muladd(two,load64(v+VE_STOP_C),load64(v+VE_GEAR_C));
        return veh_step_bound(v,cad_f64_max(f64_div(c,inertia),f64_sqrt(f64_div(k,inertia))));
    }
    return 1;
}

fn veh_read_linkage(a,base) {
    let arm=a+VA_ROD;let crank=a+VA_CRANK_ARM;
    if !veh_point(base,"crankMm",a+VA_CRANK) || !veh_point(base,"steeringArmMm",arm) {return 0;}
    // Original profiles specified one offset for both ends of a parallelogram.
    if j_get(base,"crankArmMm") {
        if !veh_point(base,"crankArmMm",crank) {return 0;}
    }else {m_copy(crank,arm,24);}
    let tie=a+VA_TIE;
    m_copy(tie,veh_add(veh_sub(a+VA_LOWER,a+VA_CRANK),veh_sub(arm,crank)),24);
    store64(a+VA_TIE_LENGTH2,veh_dot(tie,tie));
    // D · (z × arm) selects the root giving zero steer at trim.
    // A dead centre at either pin gives undefined motion or zero control.
    let outer=veh_dif(load64(tie+8),load64(arm),load64(tie),load64(arm+8));
    let inner=veh_dif(load64(tie+8),load64(crank),load64(tie),load64(crank+8));
    let eps=cad_f64_frac(1,100000000);
    if !f64_gt(load64(tie+8),0) || !f64_gt(cad_f64_abs(outer),eps)
        || !f64_gt(cad_f64_abs(inner),eps) || f64_lt(inner,0)!=f64_lt(outer,0) {
        return cg_fail("Steering linkage needs an outboard tie end and positive, non-singular gain at trim");
    }
    store64(a+VA_REVERSE_ROOT,f64_gt(outer,0));
    store64(a+VA_STEER_GAIN,f64_div(inner,outer));
    return 1;
}

fn veh_read_axle(a,base,params,front) {
    if j_kind(base)!=4 || (params && j_kind(params)!=4) {return cg_fail("Expected front and rear vehicle axle objects");}
    if !veh_options(params,"unsprungKg wheelInertiaKgM2 transverseInertiaKgM2 springNPerMm compressionNsPerM reboundNsPerM damperCurve antiRollNPerMm linkStopNPerMm linkStopNsPerM stabilizer tireNPerMm tireNsPerM slipStiffnessN corneringNPerRad camberNPerRad contactWidthMm trailFraction relaxationMm treadDampingNsPerM bumpGapMm compressionLimitMm extensionLimitMm bumpNPerMm2") {return 0;}
    if veh_field(params,base,"damperCurve") && (j_get(params,"compressionNsPerM") || j_get(params,"reboundNsPerM")) {
        return cg_fail("A damperCurve replaces the scalar damping coefficients");
    }
    if !veh_point(base,"wheelMm",a+VA_X) || !veh_point(base,"pivotMm",a+VA_PIVOT)
        || !veh_point(base,"lowerMm",a+VA_LOWER) || !veh_point(base,"topMm",a+VA_TOP) {return 0;}
    if front {
        if !veh_read_linkage(a,base) {return 0;}
        if !f64_gt(load64(a+VA_LOWER+8),load64(a+VA_PIVOT+8))
            || !f64_gt(load64(a+VA_LOWER+8),load64(a+VA_CRANK+8))
            || f64_ne(load64(a+VA_X),load64(a+VA_LOWER)) || f64_ne(load64(a+VA_X),load64(a+VA_TOP)) {
            return cg_fail("Expected a transverse wishbone with inboard steering crank at trim");
        }
    }else {
        if !f64_lt(load64(a+VA_X),load64(a+VA_PIVOT)) || f64_ne(load64(a+VA_LOWER),load64(a+VA_TOP))
            || f64_ne(load64(a+VA_LOWER+8),load64(a+VA_TOP+8)) {
            return cg_fail("Expected trailing arms and upright rear dampers at trim");
        }
        store64(a+VA_CV_IN,veh_m(veh_param(base,0,"cvInnerMm",0,2000)));
        store64(a+VA_CV_OUT,veh_m(veh_param(base,0,"cvOuterMm",1,2000)));
        if !f64_gt(load64(a+VA_CV_OUT),load64(a+VA_CV_IN)) {return cg_fail("Expected positive half-shaft span");}
    }
    if j_get(base,"barCenterMm") {
        if !veh_point(base,"barCenterMm",a+VA_BAR) || !veh_point(base,"barEyeMm",a+VA_EYE)
            || !veh_point(base,"linkTopMm",a+VA_LINK) {return 0;}
        if f64_eq(load64(a+VA_EYE),load64(a+VA_BAR)) || f64_ne(load64(a+VA_EYE+16),load64(a+VA_BAR+16))
            || !f64_gt(load64(a+VA_LINK+16),load64(a+VA_EYE+16)) {return cg_fail("Invalid stabilizer geometry at trim");}
        store64(a+VA_HAS_BAR,1);
        if veh_field(params,base,"linkStopNPerMm") {
            store64(a+VA_LINK_K,veh_mm(veh_param(params,base,"linkStopNPerMm",0,20000)));
        }
        if veh_field(params,base,"linkStopNsPerM") {
            store64(a+VA_LINK_C,veh_param(params,base,"linkStopNsPerM",0,50000));
        }
    }else if veh_field(params,base,"linkStopNPerMm") || veh_field(params,base,"linkStopNsPerM") {
        return cg_fail("Link stop requires stabilizer geometry");
    }
    if !veh_read_stabilizer(a,base,params,front) {return 0;}
    store64(a+VA_MASS,veh_param(params,base,"unsprungKg",5,500));
    store64(a+VA_SPIN_I,veh_param(params,base,"wheelInertiaKgM2",0,100));
    if veh_field(params,base,"transverseInertiaKgM2") {
        let value=veh_param(params,base,"transverseInertiaKgM2",0,100);
        if f64_gt(value,0) && f64_lt(f64_mul(cad_f64_two(),value),load64(a+VA_SPIN_I)) {
            return cg_fail("Wheel transverse inertia must be at least half the axial inertia");
        }
        store64(a+VA_TRANSVERSE_I,value);
    }
    store64(a+VA_BUMP_C,veh_param(params,base,"compressionNsPerM",0,50000));
    store64(a+VA_REBOUND_C,veh_param(params,base,"reboundNsPerM",0,50000));
    store64(a+VA_ARB,veh_mm(veh_param(params,base,"antiRollNPerMm",0,2000)));
    store64(a+VA_TIRE_K,veh_mm(veh_param(params,base,"tireNPerMm",1,3000)));
    store64(a+VA_TIRE_C,veh_param(params,base,"tireNsPerM",0,10000));
    store64(a+VA_SLIP_K,veh_param(params,base,"slipStiffnessN",0,500000));
    store64(a+VA_CORNER_K,veh_param(params,base,"corneringNPerRad",0,500000));
    store64(a+VA_CAMBER_K,veh_param(params,base,"camberNPerRad",0,50000));
    if !veh_array(veh_field(params,base,"relaxationMm"),"relaxationMm",a+VA_RELAX_X,2,1,5000,cad_f64_frac(1,1000)) {return 0;}
    if veh_field(params,base,"contactWidthMm") {
        store64(a+VA_PATCH_WIDTH,veh_m(veh_param(params,base,"contactWidthMm",0,1000)));
    }
    if veh_field(params,base,"trailFraction") {
        let trail=veh_param(params,base,"trailFraction",0,1);
        if f64_gt(trail,cad_f64_frac(1,4)) {return cg_fail("trailFraction exceeds 0.25 of the footprint length");}
        if f64_gt(trail,0) && !load64(a+VA_PATCH_WIDTH) && j_get(params,"trailFraction") {
            return cg_fail("Tire trail requires positive contactWidthMm");
        }
        if load64(a+VA_PATCH_WIDTH) {store64(a+VA_TRAIL,trail);}
    }
    store64(a+VA_TREAD_C,veh_param(params,base,"treadDampingNsPerM",1,50000));
    store64(a+VA_TREAD_KX,f64_div(load64(a+VA_SLIP_K),load64(a+VA_RELAX_X)));
    store64(a+VA_TREAD_KY,f64_div(load64(a+VA_CORNER_K),load64(a+VA_RELAX_Y)));
    store64(a+VA_BUMP_GAP,veh_m(veh_param(params,base,"bumpGapMm",0,500)));
    store64(a+VA_STROKE,veh_m(veh_param(params,base,"compressionLimitMm",1,500)));
    store64(a+VA_DROOP,veh_m(veh_param(params,base,"extensionLimitMm",1,500)));
    store64(a+VA_STOP_K,f64_mul(f64_from_i64(1000000),veh_param(params,base,"bumpNPerMm2",0,100)));
    store64(a+VA_STOP_LENGTH,veh_m(veh_param(base,0,"bumpLengthMm",1,500)));
    if !veh_array(j_get(base,"springEndsMm"),"springEndsMm",a+VA_COIL_BOTTOM,2,-5000,5000,cad_f64_frac(1,1000))
        || !veh_array(j_get(base,"bootEndsMm"),"bootEndsMm",a+VA_BOOT_BOTTOM,2,-5000,5000,cad_f64_frac(1,1000)) {return 0;}
    if !f64_gt(load64(a+VA_Y),0) || !f64_gt(load64(a+VA_RADIUS),0) || !f64_gt(load64(a+VA_SPIN_I),0)
        || !f64_gt(load64(a+VA_TOP+16),load64(a+VA_LOWER+16))
        || !f64_gt(load64(a+VA_COIL_TOP),load64(a+VA_COIL_BOTTOM))
        || !f64_gt(load64(a+VA_BOOT_TOP),load64(a+VA_BOOT_BOTTOM)) {return cg_fail("Invalid tire, spring, damper or inertia dimensions");}
    if !veh_read_spring(a,base,params) {return 0;}
    return veh_damper_map(a,veh_field(params,base,"damperCurve"));
}

fn veh_read_keys(v,keys) {
    let n=cg_j_count(keys);
    if keys && (j_kind(keys)!=3 || n>256) {return cg_fail("Expected up to 256 vehicle inputs");}
    let row=veh_zero((n+1)*64);store64(v+VE_KEYS,row);store64(v+VE_NKEYS,1);
    let key=pc_first(keys);let prev=-1;let angle_source=0;
    while key && !cg_error {
        if !veh_options(key,"timeMs steerDeg handTorqueNm driveNm brakeNm postsMm") {return 0;}
        let ms=veh_size(key,0,"timeMs",-1,0,60000);
        if ms<=prev {return cg_fail("Vehicle inputs need increasing timeMs values starting at or after zero");}
        if ms>0 {
            m_copy(row+64,row,64);row=row+64;
            store64(v+VE_NKEYS,load64(v+VE_NKEYS)+1);
        }
        store64(row,cad_f64_frac(ms,1000));
        if j_get(key,"steerDeg") {
            angle_source=1;
            let cmd=veh_rad(veh_param(key,0,"steerDeg",-85,85));
            if f64_gt(cad_f64_abs(cmd),load64(v+VE_MAX_STEER)) {return cg_fail("Steering input exceeds the vehicle limit");}
            if !f64_eq(cmd,0) {store64(v+VE_STEER_INPUT,1);}
            store64(row+8,cmd);
        }
        if j_get(key,"handTorqueNm") {
            if !load64(v+VE_EPS) {return cg_fail("handTorqueNm requires an installed EPS column in assist or manual mode");}
            store64(v+VE_TORQUE_INPUT,1);store64(v+VE_STEER_INPUT,1);
            store64(row+8,veh_param(key,0,"handTorqueNm",-30,30));
        }
        if angle_source && load64(v+VE_TORQUE_INPUT) {return cg_fail("Use either handTorqueNm or steerDeg throughout a study");}
        if j_get(key,"driveNm") {
            store64(row+16,veh_param(key,0,"driveNm",-30000,30000));
            if !f64_eq(load64(row+16),0) {store64(v+VE_TRACK,1);}
        }
        if j_get(key,"brakeNm") {store64(row+24,veh_param(key,0,"brakeNm",0,50000));}
        if j_get(key,"postsMm") {store64(v+VE_ROAD_VIEW,0);}
        if j_get(key,"postsMm") && !veh_array(j_get(key,"postsMm"),"postsMm",row+32,4,-250,250,cad_f64_frac(1,1000)) {return 0;}
        prev=ms;key=load64(key+24);
    }
    return !cg_error;
}
fn veh_read_road(v,road) {
    let n=cg_j_count(road);
    if road && (j_kind(road)!=3 || n>64) {return cg_fail("Expected up to 64 road strips");}
    let p=veh_zero((n+1)*VR_STRIP_BYTES);store64(v+VE_ROAD,p);store64(v+VE_NROAD,n);
    let row=pc_first(road);
    while row && !cg_error {
        if !veh_options(row,"startM lengthM heightMm wheels") {return 0;}
        let start=veh_param(row,0,"startM",-5000,5000);
        let len=veh_param(row,0,"lengthM",0,1000);
        let height=veh_m(veh_param(row,0,"heightMm",-250,250));
        if !f64_gt(len,cad_f64_frac(1,20)) {return cg_fail("Road length must exceed 50 mm");}
        veh_put3(p,f64_add(start,load64(veh_axle(v,0)+VA_X)),len,height);
        let mask=15;let wheels=j_get(row,"wheels");
        if wheels {
            if j_kind(wheels)!=3 {return cg_fail("Expected an array of road wheels");}
            let key=pc_first(wheels);mask=0;
            while key {
                let i=0;while i<4 && (j_kind(key)!=2 || !m_eq(j_value(key),veh_id(i))) {i=i+1;}
                if i==4 || (mask&(1<<i)) {return cg_fail("Road wheels must be unique FL, FR, RL or RR");}
                mask=mask|(1<<i);key=load64(key+24);
            }
            if !mask {return cg_fail("Road strip has no affected wheels");}
        }
        store64(p+24,mask);store64(p+32,f64_div(f64_mul(cad_f64_two(),cad_f64_pi()),len));
        p=p+VR_STRIP_BYTES;row=load64(row+24);
    }
    return !cg_error;
}

// Establish nominal trim by force and moment balance, with the tires and
// springs preloaded. A payload is added *after* preload calculation so the
// body really settles under extra mass, rather than resetting ride height.
fn veh_trim(v,speed) {
    let s=load64(v+VE_STATE);store64(s+VS_VEL,speed);
    let front_x=load64(veh_axle(v,0)+VA_X);let rear_x=load64(veh_axle(v,2)+VA_X);
    let cg=load64(v+VE_CG);
    if !f64_gt(front_x,cg) || !f64_gt(cg,rear_x) || f64_ne(load64(v+VE_CG+8),0) {
        return cg_fail("Sprung CG must be on the centerline between the axles");
    }
    let fraction=f64_div(f64_sub(cg,rear_x),f64_sub(front_x,rear_x));
    let i=0;
    while i<4 {
        let a=veh_axle(v,i);let g=veh_corner(v,i);
        if !veh_kinematics(a,i,0,0,load64(v+VE_INPUT),g,m_take(24),m_take(24))
            || !f64_gt(load64(g+VC_MR),0) || !f64_gt(load64(g+VC_J+16),0) {
            return cg_fail("Invalid linkage or suspension motion ratio at trim");
        }
        let share=fraction;if i>=2 {share=veh_one_minus(fraction);}
        let supported=f64_mul(f64_mul(load64(v+VE_MASS),cad_f64_half()),share);
        let weight=f64_mul(supported,load64(v+VE_GRAVITY));
        store64(a+VA_REST_LOAD,veh_muladd(load64(a+VA_MASS),load64(v+VE_GRAVITY),weight));
        store64(a+VA_TRIM_MR,f64_div(load64(g+VC_MR),load64(g+VC_J+16)));
        store64(a+VA_PRELOAD,f64_mul(weight,f64_div(load64(g+VC_J+16),load64(g+VC_MR))));
        if load64(a+VA_DROP) && !veh_link_trim(v,a,i,g) {return 0;}
        store64(s+VS_SPIN+i*8,f64_div(speed,load64(a+VA_RADIUS)));
        i=i+1;
    }
    return 1;
}
fn veh_payload(v,req,study) {
    let p=veh_field(req,study,"payloadKg");
    if !p {
        if veh_field(req,study,"payloadXmm") {return cg_fail("payloadXmm requires payloadKg");}
        return 1;
    }
    let payload=veh_value(p,"payloadKg",0,3000);
    let x=load64(v+VE_CG);
    if veh_field(req,study,"payloadXmm") {x=veh_m(veh_param(req,study,"payloadXmm",-4000,4000));}
    let mass=load64(v+VE_MASS);let total=f64_add(mass,payload);
    let dx=f64_sub(x,load64(v+VE_CG));
    let extra=f64_mul(f64_div(f64_mul(mass,payload),total),veh_sq(dx));
    veh_acc(v+VE_INERTIA+8,extra);veh_acc(v+VE_INERTIA+16,extra);
    veh_acc(v+VE_CG,f64_mul(f64_div(payload,total),dx));store64(v+VE_MASS,total);
    return !cg_error;
}

fn veh_create(data,study,req) {
    let profile=j_get(data,"vehicleDynamics");
    if !m_eq(j_string(profile,"schema"),"puppycad-vehicle-1") {return cg_fail("Assembly needs a puppycad-vehicle-1 vehicleDynamics profile");}
    if study && j_kind(study)!=4 {return cg_fail("Expected a vehicle study object");}
    if !veh_options(study,"stepUs speedKmh payloadKg payloadXmm inputs road manualRig splitFriction eps")
        || !veh_options(req,"cmd kind study course controls durationMs stepUs sampleMs contactModel includePoses steeringSweep clearancePairs speedKmh payloadKg payloadXmm inputs road sprungMassKg sprungCgMm inertiaKgM2 friction splitFriction rollingResistance dragAreaM2 brakeFrontFraction brakeModel steering eps front rear") {return 0;}
    if j_get(req,"includePoses") && j_kind(j_get(req,"includePoses"))!=5 {return cg_fail("Expected boolean includePoses");}
    if j_get(study,"manualRig") && j_kind(j_get(study,"manualRig"))!=5 {return cg_fail("Expected boolean manualRig");}
    let v=veh_zero(VE_BYTES);
    store64(v+VE_STATE,veh_zero(VS_BYTES));store64(v+VE_AXLES,veh_zero(2*VA_BYTES));
    store64(v+VE_CORNERS,veh_zero(4*VC_BYTES));store64(v+VE_INPUT,veh_zero(104));
    store64(v+VE_PROFILE,profile);store64(v+VE_STUDY,study);
    let step=veh_size(req,study,"stepUs",500,125,1000);
    if step!=125 && step!=250 && step!=500 && step!=1000 {return cg_fail("stepUs must be 125, 250, 500 or 1000");}
    store64(v+VE_STEP_US,step);store64(v+VE_REQUEST_US,step);
    let model=veh_field(req,profile,"contactModel");
    if model && (j_kind(model)!=2 || (!m_eq(j_value(model),"envelope") && !m_eq(j_value(model),"point"))) {
        return cg_fail("contactModel must be envelope or point");
    }
    store64(v+VE_ENVELOPE,!model || m_eq(j_value(model),"envelope"));
    let speed=0;
    if veh_field(req,study,"speedKmh") {speed=f64_div(veh_param(req,study,"speedKmh",-100,300),cad_f64_frac(36,10));}
    store64(v+VE_MASS,veh_param(req,profile,"sprungMassKg",50,20000));
    store64(v+VE_GRAVITY,cad_f64_frac(980665,100000));
    store64(v+VE_MU,veh_param(req,profile,"friction",0,3));
    let split=veh_field(req,study,"splitFriction");
    if split && !(j_kind(split)==5 && !j_value(split)) {
        if j_get(req,"friction") {return cg_fail("Set splitFriction to false before overriding uniform friction");}
        if !veh_options(split,"left right centerYmm transitionMm") {return 0;}
        store64(v+VE_MU_LEFT,veh_param(split,0,"left",0,3));
        store64(v+VE_MU_RIGHT,veh_param(split,0,"right",0,3));
        store64(v+VE_MU_CENTER,veh_m(veh_param(split,0,"centerYmm",-100000,100000)));
        store64(v+VE_MU_WIDTH,veh_m(veh_param(split,0,"transitionMm",1,10000)));
        store64(v+VE_TRACK,1);
        if !j_value(j_get(study,"manualRig")) {store64(v+VE_ROAD_VIEW,1);}
        if cg_error {return 0;}
    }
    store64(v+VE_CRR,veh_param(req,profile,"rollingResistance",0,1));
    store64(v+VE_AERO,f64_mul(cad_f64_frac(1225,2000),veh_param(req,profile,"dragAreaM2",0,20)));
    store64(v+VE_BIAS,veh_param(req,profile,"brakeFrontFraction",0,1));
    let brake=veh_field(req,profile,"brakeModel");
    if brake {
        if j_kind(brake)!=2 || (!m_eq(j_value(brake),"regularized") && !m_eq(j_value(brake),"locking")) {
            return cg_fail("brakeModel must be locking or regularized");
        }
        store64(v+VE_LOCKING,m_eq(j_value(brake),"locking"));
    }
    store64(v+VE_MAX_STEER,veh_rad(veh_param(profile,0,"steerLimitDeg",1,70)));
    if !veh_read_steering(v,j_get(profile,"steering"),j_get(req,"steering")) {return 0;}
    if !veh_read_eps(v,j_get(profile,"eps"),veh_field(req,study,"eps")) {return 0;}
    if !veh_array(veh_field(req,profile,"sprungCgMm"),"sprungCgMm",v+VE_CG,3,-5000,5000,cad_f64_frac(1,1000))
        || !veh_array(veh_field(req,profile,"inertiaKgM2"),"inertiaKgM2",v+VE_INERTIA,3,1,100000,cad_f64_one()) {return 0;}
    let I=v+VE_INERTIA;
    let sum=f64_add(load64(I),f64_add(load64(I+8),load64(I+16)));
    let largest=cad_f64_max(load64(I),cad_f64_max(load64(I+8),load64(I+16)));
    if f64_gt(f64_mul(cad_f64_two(),largest),sum) {return cg_fail("inertiaKgM2 violates the moment of inertia triangle inequality");}
    if !veh_read_axle(veh_axle(v,0),j_get(profile,"front"),j_get(req,"front"),1)
        || !veh_read_axle(veh_axle(v,2),j_get(profile,"rear"),j_get(req,"rear"),0) {return 0;}
    if !veh_rotary_steps(v) {return 0;}
    step=load64(v+VE_STEP_US);
    let axle_index=0;
    while axle_index<4 {
        let a=veh_axle(v,axle_index);
        let fastest=cad_f64_max(load64(a+VA_TREAD_KX),load64(a+VA_TREAD_KY));
        if f64_gt(f64_mul(cad_f64_frac(step,1000000),fastest),f64_mul(cad_f64_frac(27,10),load64(a+VA_TREAD_C))) {
            return cg_fail("Reduce stepUs to resolve unloaded tread relaxation");
        }
        axle_index=axle_index+2;
    }
    if !veh_read_keys(v,veh_field(req,study,"inputs")) || !veh_read_road(v,veh_field(req,study,"road")) {return 0;}
    // A nonzero initial wheel position preloads the steering gear. Start
    // the torsion bar relaxed instead of twisting it by several revolutions.
    if load64(v+VE_EPS) && !load64(v+VE_TORQUE_INPUT) {
        store64(load64(v+VE_STATE)+VS_COLUMN,f64_mul(load64(load64(v+VE_KEYS)+8),f64_from_i64(VEH_COLUMN_RATIO)));
    }
    if load64(v+VE_NROAD) {store64(v+VE_ROAD_VIEW,0);}
    if !f64_eq(speed,0) || load64(v+VE_NROAD) {store64(v+VE_TRACK,1);}
    store64(v+VE_BASE_MASS,load64(v+VE_MASS));
    if cg_error || !veh_trim(v,speed) || !veh_payload(v,req,study) || !veh_separate_links(v) || !veh_advance(v,0) {return 0;}
    return v;
}
