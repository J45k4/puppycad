import "geometry.flex";

// The two front contacts share a moving wishbone edge. The other edge
// belongs either to the forged arm or to the drop link. All three are
// supplied in installed, left-side body coordinates. The right is mirrored.
global VW_MIN_Q=0;
global VW_MAX_Q=8;
global VW_SCALE=16;
global VW_SKIN=24;
global VW_ARM=32;
global VW_LEVER=80;
global VW_LINK=128;
global VW_BRACKETS=176;
global VW_GRID=208;
global VW_N=128;

// Signed separation on the common normal. Check the two segment parameters
// at a root so the infinite lines cannot silently stand in for short edges.
fn veh_edge_gap(a,w,arm,u,seat,link,b,check) {
    let mark=m_mark();
    let R=veh_rotation(0,b,0);
    let pivot=a+VA_BAR;let origin=pivot;let edge=w+VW_LEVER;
    if link {
        origin=veh_add(pivot,veh_rotate(R,veh_sub(a+VA_EYE,pivot)));
        pivot=a+VA_EYE;edge=w+VW_LINK;
        R=veh_align(veh_sub(a+VA_LINK,pivot),veh_sub(seat,origin));
        if !R {return 0;}
    }
    let B=veh_add(origin,veh_rotate(R,veh_sub(edge,pivot)));
    let v=veh_rotate(R,veh_sub(edge+24,edge));
    let delta=veh_sub(B,arm);let normal=veh_cross(u,v);
    let norm2=veh_dot(normal,normal);
    if !f64_gt(norm2,0) || f64_eq(load64(normal),0) {return cg_fail("Degenerate wishbone contact edges");}
    if check {
        let x=veh_dot(veh_cross(delta,v),normal);
        let y=veh_dot(veh_cross(delta,u),normal);
        if f64_lt(x,0) || f64_lt(y,0) || f64_gt(x,norm2) || f64_gt(y,norm2) {
            return cg_fail("Wishbone contact lies outside the specified edges");
        }
    }
    let gap=f64_div(veh_dot(delta,normal),f64_sqrt(norm2));
    if f64_lt(load64(normal),0) {gap=cad_f64_neg(gap);}
    m_reset(mark);return f64_sub(gap,load64(w+VW_SKIN));
}
fn veh_edge_root(a,w,arm,u,seat,link,out) {
    let bracket=w+VW_BRACKETS+link*16;
    let lo=load64(bracket);let hi=load64(bracket+8);
    if !f64_gt(veh_edge_gap(a,w,arm,u,seat,link,lo,0),0)
        || !f64_lt(veh_edge_gap(a,w,arm,u,seat,link,hi,0),0) {
        return cg_fail("Wishbone contact search must bracket first touch");
    }
    let i=0;
    while i<40 && !cg_error {
        let mid=f64_mul(cad_f64_half(),f64_add(lo,hi));
        if f64_gt(veh_edge_gap(a,w,arm,u,seat,link,mid,0),0) {lo=mid;}else {hi=mid;}
        i=i+1;
    }
    let residual=veh_edge_gap(a,w,arm,u,seat,link,lo,1);
    let eps=cad_f64_frac(1,100000);
    let dg=f64_sub(veh_edge_gap(a,w,arm,u,seat,link,f64_add(lo,eps),0),
                   veh_edge_gap(a,w,arm,u,seat,link,f64_sub(lo,eps),0));
    let lever=f64_div(veh_side(link,dg),f64_add(eps,eps));
    if cg_error {return 0;}
    if !f64_gt(lever,eps) || f64_gt(cad_f64_abs(residual),cad_f64_frac(1,1000000000)) {
        return cg_fail("Singular wishbone contact normal");
    }
    return veh_put3(out,lo,0,lever);
}

// Natural cubic spline on a uniform grid. Solve for nodal slopes in units
// of one grid interval. C2 continuity matters for the acceleration bias
// f''(q) qdot^2 of a rotating lever held against the moving wishbone.
fn veh_edge_slopes(p) {
    let upper=m_take((VW_N+1)*8);let i=0;
    let one=cad_f64_one();let three=f64_from_i64(3);
    while i<=VW_N {
        let r=p+i*48;let a=r-48;let b=r+48;
        let diag=f64_from_i64(4);
        if i==0 {a=r;diag=cad_f64_two();}
        if i==VW_N {b=r;diag=cad_f64_two();}
        let y=f64_mul(three,f64_sub(load64(b),load64(a)));
        if i>0 {
            diag=f64_sub(diag,load64(upper+i*8-8));
            y=f64_sub(y,load64(r-40));
        }
        store64(upper+i*8,f64_div(one,diag));store64(r+8,f64_div(y,diag));i=i+1;
    }
    while i>1 {
        i=i-1;let r=p+i*48;
        veh_acc(r-40,cad_f64_neg(f64_mul(load64(upper+i*8-8),load64(r+8))));
    }
    return 1;
}

// Construct the map once, outside the time integrator. Each node solves
// the same 3D front linkage, lever rotation and minimal link rotation as
// the assembly poses. No mesh queries are needed in the RK stages.
fn veh_edge_map(a,w) {
    let span=f64_sub(load64(w+VW_MAX_Q),load64(w+VW_MIN_Q));
    let scale=f64_div(f64_from_i64(VW_N),span);store64(w+VW_SCALE,scale);
    let i=0;let mark=m_mark();
    while i<=VW_N {
        let q=f64_add(load64(w+VW_MIN_Q),f64_div(f64_from_i64(i),scale));
        let g=m_take(VG_BYTES);
        if !veh_front(a,0,q,0,g) {return cg_fail("Cannot close mechanism over wishbone contact range");}
        let seat=veh_link_seat(a,0,g);let p=a+VA_PIVOT;let edge=w+VW_ARM;
        let R=veh_rotation(f64_atan2(load64(g+VG_ARM_S),load64(g+VG_ARM_C)),0,0);
        let arm=veh_add(p,veh_rotate(R,veh_sub(edge,p)));
        let u=veh_rotate(R,veh_sub(edge+24,edge));
        let r=w+VW_GRID+i*48;
        if !veh_edge_root(a,w,arm,u,seat,0,r) || !veh_edge_root(a,w,arm,u,seat,1,r+24) {return 0;}
        m_reset(mark);i=i+1;
    }
    veh_edge_slopes(w+VW_GRID);veh_edge_slopes(w+VW_GRID+24);
    m_reset(mark);store64(a+VA_WISH,w);return 1;
}

fn veh_edge_bound(w,q,g) {
    let scale=load64(w+VW_SCALE);
    let current=cad_f64_clamp(q,load64(w+VW_MIN_Q),load64(w+VW_MAX_Q));
    let u=f64_mul(f64_sub(current,load64(w+VW_MIN_Q)),scale);
    let i=f64_to_i64_round(u);if f64_gt(f64_from_i64(i),u) {i=i-1;}
    if i>=VW_N {i=VW_N-1;}
    let t=f64_sub(u,f64_from_i64(i));let r=w+VW_GRID+i*48;
    let out=g+VC_BOUND;let side=0;
    while side<2 {
        let a=load64(r);let b=load64(r+8);
        let delta=f64_sub(load64(r+48),a);let end=load64(r+56);
        let d=f64_sub(f64_add(b,end),f64_add(delta,delta));
        let c=f64_sub(f64_sub(delta,b),d);
        let angle=veh_muladd(t,veh_muladd(t,veh_muladd(t,d,c),b),a);
        let twice=f64_add(c,c);let three=f64_mul(f64_from_i64(3),d);
        let slope=f64_mul(scale,veh_muladd(t,veh_muladd(t,three,twice),b));
        let bend=f64_mul(veh_sq(scale),veh_muladd(t,f64_add(three,three),twice));
        if f64_ne(current,q) {
            // Tangent continuation keeps velocity continuous. Flag every
            // excursion outside the profile's authored contact domain.
            angle=veh_muladd(slope,f64_sub(q,current),angle);bend=0;
        }
        veh_put3(out,angle,slope,bend);
        store64(out+24,veh_muladd(t,f64_sub(load64(r+64),load64(r+16)),load64(r+16)));
        r=r+24;out=out+32;side=side+1;
    }
    return 1;
}
