// The live rigid cable cache and the integer solver must agree on both ports.
import "support/cli.flex";
import "../src/cable-cache.flex";

fn cache_pose(x,y,z) {
    let pose=m_take(96);
    let i=0;
    while i<72 {store64(pose+i,0);i=i+8;}
    store64(pose,1000000);store64(pose+32,1000000);store64(pose+64,1000000);
    store64(pose+72,x);store64(pose+80,y);store64(pose+88,z);
    return pose;
}

fn test_cable_cache_composes_translation_before_truncating() {
    // At 53.13 degrees, translating after rounding the rotated point
    // separately would produce (0,0,5) instead of (1,-1,4) um.
    let p=cache_pose(700,-700,-450);
    store64(p,600000);store64(p+8,800000);
    store64(p+24,-800000);store64(p+32,600000);
    let q=m_take(24);let t=m_take(24);
    puppy_cables_xform_pts_tans_i64(p,cg_v(1,0,5),cg_v(1000000,0,0),1,q,t);
    ft_eq(load64(q),1,"positive fractional displacement");
    ft_eq(load64(q+8),-1,"negative fractional displacement");
    ft_eq(load64(q+16),4,"opposite signs at the um boundary");
    ft_eq(load64(t),600000,"tangent x uses rotation only");
    ft_eq(load64(t+8),-800000,"tangent y uses rotation only");
    ft_eq(load64(t+16),0,"tangent z has no translation");
    return 0;
}

fn test_cable_cache_rejects_small_drift_on_either_port() {
    let plan=m_take(560);
    let pa=cache_pose(-20000999,7000999,3000000);
    let pb=cache_pose(42000500,-16000000,9500000);
    store64(pa,0);store64(pa+8,-1000000);
    store64(pa+24,1000000);store64(pa+32,0);
    m_copy(plan+40,cg_v(1000000,2000000,23000000),24);
    m_copy(plan+64,cg_v(4500000,-2000000,23000000),24);
    let pts=m_take(72);
    m_copy(pts,cg_v(-22000,8000,26000),24);
    m_copy(pts+24,cg_v(0,0,38000),24);
    m_copy(pts+48,cg_v(46500,-18000,32500),24);
    ft_eq(puppy_cables_on_ports_i64(plan,pa,pb,pts,3),1,"offsets in both port frames agree");
    ft_eq(puppy_cables_on_ports_i64(plan,pa,pb,pts,1),0,"two endpoints required");
    store64(pts,-22001);
    ft_eq(puppy_cables_on_ports_i64(plan,pa,pb,pts,3),0,"one micron at inlet invalidates curve");
    store64(pts,-22000);store64(pts+64,32497);
    ft_eq(puppy_cables_on_ports_i64(plan,pa,pb,pts,3),0,"three microns at outlet invalidate curve");
    ft_eq(load64(pts+64),32497,"validation never moves a stale point");
    return 0;
}
