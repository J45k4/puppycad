import "test";
import "../src/swept-cones.flex";

// Two sloping patches whose radial ranges and axial ranges overlap.
// A rotation about Z leaves the conical gap intact.
fn sc_triangle(r,sign) {
    let t=m_take(72);
    store64(t,r);store64(t+8,0);store64(t+16,0);
    store64(t+24,r+2000000);store64(t+32,0);store64(t+40,4000000*sign);
    store64(t+48,r+1000000);store64(t+56,1000);store64(t+64,2000000*sign);
    return t;
}

fn sc_axis() {
    let axis=m_take(160);
    store64(axis,cg_v(0,0,0));store64(axis+8,16);
    return axis;
}

fn test_grooved_race_rejects_only_separated_surfaces() {
    let axis=sc_axis();let sign=-1;
    while sign<=1 {
        let a=sc_triangle(32100000,sign);let b=sc_triangle(32500000,sign);
        ft_eq(puppy_path_cone_candidate(a,b,axis,50000),0,"clear radial fit");
        ft_eq(puppy_path_cone_candidate(b,a,axis,50000),0,"independent of pair order");
        ft_eq(puppy_path_cone_candidate(a,b,axis,400000),1,"preserve the requested clearance");
        ft_eq(puppy_path_cone_candidate(a,a,axis,0),1,"coincident faces are candidates");
        store64(b,32000000);
        ft_eq(puppy_path_cone_candidate(a,b,axis,0),1,"crossing between vertices");
        sign=sign+2;
    }
    return 0;
}

fn test_rotating_axis_crossing_and_wide_coordinates_use_safe_bounds() {
    let axis=sc_axis();let a=sc_triangle(35000000,1);let b=sc_triangle(250000,1);
    // All vertices of a are far from the axis but the entire base
    // passes through it. A vertex-only minimum would miss the contact.
    store64(a,-35000000);store64(a+24,35000000);store64(a+40,0);
    ft_eq(puppy_path_cone_candidate(a,b,axis,0),1,"interior radial minimum");
    store64(a,4500000000);
    ft_eq(puppy_path_cone_candidate(a,b,axis,0),1,"large coordinates fall back");
    ft_eq(puppy_path_cone_candidate(a,b,0,0),1,"nested and tilted axes fall back");
    return 0;
}

// A disk in a radial section touches a sloping line even though none of
// the three vertices lies on the disk. Use its entire Euclidean radius.
fn test_orbit_bound_retains_tangency_and_crossings() {
    let bounds=m_take(72);let sign=-1;
    while sign<=1 {
        let tri=sc_triangle(36000000,sign);
        ft_eq(puppy_path_cone_vertices(tri,cg_v(0,0,0),16,bounds),1,"project race section");
        // Projected line r - 0.5*sign*z = 36 mm. From (36,2*sign) the
        // normal distance is 0.894427... mm, at an interior edge point.
        ft_eq(puppy_path_disk_separated(bounds,36000000,2000000*sign,890000),1,"separated");
        ft_eq(puppy_path_disk_separated(bounds,36000000,2000000*sign,894428),0,"round outward at tangency");
        ft_eq(puppy_path_disk_separated(bounds,38000000,2000000*sign,1000000),0,"crossing on other side");
        ft_eq(puppy_path_disk_separated(bounds,37000000,2000000*sign,1),0,"centre on the triangle");
        sign=sign+2;
    }
    return 0;
}

fn test_integer_isqrt_and_radius_round_exact() {
    ft_eq(puppy_path_isqrt(0),0,"isqrt 0");
    ft_eq(puppy_path_isqrt(-5),0,"isqrt negative");
    ft_eq(puppy_path_isqrt(1),1,"isqrt 1");
    ft_eq(puppy_path_isqrt(3),1,"isqrt 3");
    ft_eq(puppy_path_isqrt(4),2,"isqrt 4");
    ft_eq(puppy_path_isqrt(15),3,"isqrt 15");
    ft_eq(puppy_path_isqrt(16),4,"isqrt 16");
    ft_eq(puppy_path_isqrt(999999999*999999999),999999999,"isqrt large square");
    ft_eq(puppy_path_isqrt(999999999*999999999-1),999999998,"isqrt large square minus 1");
    ft_eq(puppy_path_isqrt(9223372036854775807),3037000499,"isqrt i64 max");
    ft_eq(puppy_path_radius(3,4),5,"3-4-5 triangle");
    ft_eq(puppy_path_radius(1,1),1,"sqrt(2) rounds to 1");
    ft_eq(puppy_path_radius(2,2),3,"sqrt(8) rounds to 3");
    ft_eq(puppy_path_radius(500000000,500000000),707106781,"large radius");
    return 0;
}
