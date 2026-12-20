// Physical quantities are accumulated in f64 (mm, mm^2, mm^3, mm^5, kg). Only
// round at the JSON boundary. Even a modest vehicle can overflow an i64
// determinant in the kernel's fixed-point coordinate system.
import "cad/mass.flex";

fn puppy_mass_decimal(scaled) {
    return f64_div(f64_from_i64(scaled),f64_from_i64(1000000));
}
fn puppy_mass_scaled(value) {
    return f64_to_i64_round(f64_mul(value,f64_from_i64(1000000)));
}
fn puppy_mass_number(value) {
    return cg_json_number(puppy_mass_scaled(value));
}
fn puppy_mass_f64_json(value) {
    let lim=f64_from_i64(900000000000);
    if f64_le(f64_magnitude(value),lim) {return puppy_mass_number(value);}
    let int_lim=f64_from_i64(9000000000000000);
    if f64_gt(f64_magnitude(value),int_lim) {
        if f64_lt(value,0) {return j_number(-9000000000000000);}
        return j_number(9000000000000000);
    }
    return j_number(f64_to_i64_round(value));
}
fn puppy_mass_vec3_json(v) {
    let a=j_array();
    j_add(a,0,puppy_mass_f64_json(load64(v)));
    j_add(a,0,puppy_mass_f64_json(load64(v+8)));
    j_add(a,0,puppy_mass_f64_json(load64(v+16)));
    return a;
}
fn puppy_mass_i6_json(i6_kg_mm2,scale) {
    let a=j_array();
    let k=0;
    while k<48 {
        j_add(a,0,puppy_mass_f64_json(f64_mul(load64(i6_kg_mm2+k),scale)));
        k=k+8;
    }
    return a;
}
fn puppy_mass_xyz(v) {
    return puppy_live_mm_vec(puppy_mass_scaled(load64(v)),puppy_mass_scaled(load64(v+8)),puppy_mass_scaled(load64(v+16)));
}

// [weight, first moment X, Y, Z]. Use volume as the weight to combine the
// solids of one uniform part, or mass to combine installed parts.
fn puppy_mass_moments() {
    let v=m_take(32);store64(v,0);store64(v+8,0);store64(v+16,0);store64(v+24,0);
    return v;
}
fn puppy_mass_accumulate(v,weight,center) {
    store64(v,f64_add(load64(v),weight));
    let i=0;
    while i<24 {
        store64(v+8+i,f64_add(load64(v+8+i),f64_mul(load64(center+i),weight)));
        i=i+8;
    }
    return v;
}
fn puppy_mass_center(v) {
    let weight=load64(v);
    if !f64_gt(weight,0) {return 0;}
    return cg_v(f64_div(load64(v+8),weight),f64_div(load64(v+16),weight),f64_div(load64(v+24),weight));
}

fn puppy_mass_vertices(mesh) {
    let points=j_get(mesh,"vertices");let count=cg_j_count(points);
    if !count {return 0;}
    let out=m_take(8+count*24);store64(out,count);
    let at=out+8;let point=pc_first(points);
    while point {
        let c=pc_first(point);let i=0;
        while i<3 {
            if !c {return 0;}
            store64(at,puppy_mass_decimal(cg_number_bounded(c,1000000)));
            at=at+8;i=i+1;c=load64(c+24);
        }
        if c || cg_error {return 0;}
        point=load64(point+24);
    }
    return out;
}

fn puppy_mass_has(text,needle) {
    if !text || !needle {return 0;}
    let n=m_len(text);let m=m_len(needle);
    if !m || m>n {return 0;}
    let i=0;
    while i<=n-m {
        let j=0;
        while j<m && load8(text+i+j)==load8(needle+j) {j=j+1;}
        if j==m {return 1;}
        i=i+1;
    }
    return 0;
}
fn puppy_mass_budget_error(err) {
    return puppy_mass_has(err,"budget") || puppy_mass_has(err,"work limit");
}

// [has_any, min X, Y, Z, max X, Y, Z] in f64 mm.
fn puppy_mass_bounds_new() {
    let b=m_take(56);
    let i=0;while i<56 {store64(b+i,0);i=i+8;}
    return b;
}
fn puppy_mass_bounds_merge(bounds,smin,smax) {
    if !load64(bounds) {
        store64(bounds,1);
        m_copy(bounds+8,smin,24);
        m_copy(bounds+32,smax,24);
        return bounds;
    }
    let i=0;
    while i<24 {
        let lo=load64(smin+i);let hi=load64(smax+i);
        if f64_lt(lo,load64(bounds+8+i)) {store64(bounds+8+i,lo);}
        if f64_gt(hi,load64(bounds+32+i)) {store64(bounds+32+i,hi);}
        i=i+8;
    }
    return bounds;
}

// A closed triangle contributes a signed tetrahedron relative to a local
// origin. Inner surfaces subtract from volume, first moments, and covariance.
// Keep the origin near the solid to avoid cancellation in translated thin shells.
// Return 136-byte:
//   +0   volume_mm3
//   +8   centroid X, +16 Y, +24 Z
//   +32  min X, +40 Y, +48 Z
//   +56  max X, +64 Y, +72 Z
//   +80  surface_area_mm2
//   +88  unit-density centroidal inertia [Ixx, Iyy, Izz, Ixy, Ixz, Iyz] (mm^5)
fn puppy_mass_solid(vertices,part) {
    if !cg_step() {return 0;}
    if !vertices || !j_value(j_get(part,"closed")) {return 0;}
    let count=load64(vertices);let data=vertices+8;
    let t=pc_first(j_get(part,"triangles"));
    if !t || j_kind(t)!=1 || j_value(t)<0 || j_value(t)>=count {return 0;}
    let origin=data+j_value(t)*24;
    let ox=load64(origin);let oy=load64(origin+8);let oz=load64(origin+16);
    let minx=ox;let miny=oy;let minz=oz;let maxx=ox;let maxy=oy;let maxz=oz;
    let volume6=0;let area2=0;let mx=0;let my=0;let mz=0;
    let cxx=0;let cyy=0;let czz=0;let cxy=0;let cxz=0;let cyz=0;
    let two=f64_from_i64(2);
    while t {
        let u=load64(t+24);if !u {return 0;}
        let v=load64(u+24);if !v {return 0;}
        let ia=j_value(t);let ib=j_value(u);let ic=j_value(v);
        if j_kind(t)!=1 || j_kind(u)!=1 || j_kind(v)!=1
            || ia<0 || ib<0 || ic<0 || ia>=count || ib>=count || ic>=count {return 0;}
        let a=data+ia*24;let b=data+ib*24;let c=data+ic*24;
        let k=0;
        while k<3 {
            let p=a;if k==1 {p=b;}else if k==2 {p=c;}
            let px=load64(p);let py=load64(p+8);let pz=load64(p+16);
            if f64_lt(px,minx) {minx=px;}if f64_gt(px,maxx) {maxx=px;}
            if f64_lt(py,miny) {miny=py;}if f64_gt(py,maxy) {maxy=py;}
            if f64_lt(pz,minz) {minz=pz;}if f64_gt(pz,maxz) {maxz=pz;}
            k=k+1;
        }
        let ax=f64_sub(load64(a),ox);let ay=f64_sub(load64(a+8),oy);let az=f64_sub(load64(a+16),oz);
        let bx=f64_sub(load64(b),ox);let by=f64_sub(load64(b+8),oy);let bz=f64_sub(load64(b+16),oz);
        let cx=f64_sub(load64(c),ox);let cy=f64_sub(load64(c+8),oy);let cz=f64_sub(load64(c+16),oz);
        let ux=f64_sub(bx,ax);let uy=f64_sub(by,ay);let uz=f64_sub(bz,az);
        let vx=f64_sub(cx,ax);let vy=f64_sub(cy,ay);let vz=f64_sub(cz,az);
        let nx=f64_sub(f64_mul(uy,vz),f64_mul(uz,vy));
        let ny=f64_sub(f64_mul(uz,vx),f64_mul(ux,vz));
        let nz=f64_sub(f64_mul(ux,vy),f64_mul(uy,vx));
        area2=f64_add(area2,f64_sqrt(f64_add(f64_add(f64_mul(nx,nx),f64_mul(ny,ny)),f64_mul(nz,nz))));
        let dx=f64_sub(f64_mul(by,cz),f64_mul(bz,cy));
        let dy=f64_sub(f64_mul(bz,cx),f64_mul(bx,cz));
        let dz=f64_sub(f64_mul(bx,cy),f64_mul(by,cx));
        let d=f64_add(f64_add(f64_mul(ax,dx),f64_mul(ay,dy)),f64_mul(az,dz));
        volume6=f64_add(volume6,d);
        mx=f64_add(mx,f64_mul(d,f64_add(f64_add(ax,bx),cx)));
        my=f64_add(my,f64_mul(d,f64_add(f64_add(ay,by),cy)));
        mz=f64_add(mz,f64_mul(d,f64_add(f64_add(az,bz),cz)));
        cxx=f64_add(cxx,f64_mul(d,f64_add(f64_add(f64_mul(ax,ax),f64_add(f64_mul(bx,bx),f64_mul(cx,cx))),
            f64_add(f64_mul(ax,bx),f64_add(f64_mul(bx,cx),f64_mul(cx,ax))))));
        cyy=f64_add(cyy,f64_mul(d,f64_add(f64_add(f64_mul(ay,ay),f64_add(f64_mul(by,by),f64_mul(cy,cy))),
            f64_add(f64_mul(ay,by),f64_add(f64_mul(by,cy),f64_mul(cy,ay))))));
        czz=f64_add(czz,f64_mul(d,f64_add(f64_add(f64_mul(az,az),f64_add(f64_mul(bz,bz),f64_mul(cz,cz))),
            f64_add(f64_mul(az,bz),f64_add(f64_mul(bz,cz),f64_mul(cz,az))))));
        cxy=f64_add(cxy,f64_mul(d,f64_add(
            f64_mul(two,f64_add(f64_mul(ax,ay),f64_add(f64_mul(bx,by),f64_mul(cx,cy)))),
            f64_add(f64_add(f64_mul(ax,by),f64_mul(bx,ay)),
            f64_add(f64_add(f64_mul(bx,cy),f64_mul(cx,by)),
                    f64_add(f64_mul(cx,ay),f64_mul(ax,cy)))))));
        cxz=f64_add(cxz,f64_mul(d,f64_add(
            f64_mul(two,f64_add(f64_mul(ax,az),f64_add(f64_mul(bx,bz),f64_mul(cx,cz)))),
            f64_add(f64_add(f64_mul(ax,bz),f64_mul(bx,az)),
            f64_add(f64_add(f64_mul(bx,cz),f64_mul(cx,bz)),
                    f64_add(f64_mul(cx,az),f64_mul(ax,cz)))))));
        cyz=f64_add(cyz,f64_mul(d,f64_add(
            f64_mul(two,f64_add(f64_mul(ay,az),f64_add(f64_mul(by,bz),f64_mul(cy,cz)))),
            f64_add(f64_add(f64_mul(ay,bz),f64_mul(by,az)),
            f64_add(f64_add(f64_mul(by,cz),f64_mul(cy,bz)),
                    f64_add(f64_mul(cy,az),f64_mul(ay,cz)))))));
        t=load64(v+24);
    }
    if !f64_gt(volume6,0) {return 0;}
    let vol=f64_div(volume6,f64_from_i64(6));
    let divisor=f64_mul(volume6,f64_from_i64(4));
    let lcx=f64_div(mx,divisor);let lcy=f64_div(my,divisor);let lcz=f64_div(mz,divisor);
    let d60=f64_from_i64(60);let d120=f64_from_i64(120);
    let c_xx=f64_sub(f64_div(cxx,d60),f64_mul(vol,f64_mul(lcx,lcx)));
    let c_yy=f64_sub(f64_div(cyy,d60),f64_mul(vol,f64_mul(lcy,lcy)));
    let c_zz=f64_sub(f64_div(czz,d60),f64_mul(vol,f64_mul(lcz,lcz)));
    let c_xy=f64_sub(f64_div(cxy,d120),f64_mul(vol,f64_mul(lcx,lcy)));
    let c_xz=f64_sub(f64_div(cxz,d120),f64_mul(vol,f64_mul(lcx,lcz)));
    let c_yz=f64_sub(f64_div(cyz,d120),f64_mul(vol,f64_mul(lcy,lcz)));
    let solid=m_take(136);store64(solid,vol);
    store64(solid+8,f64_add(ox,lcx));
    store64(solid+16,f64_add(oy,lcy));
    store64(solid+24,f64_add(oz,lcz));
    store64(solid+32,minx);store64(solid+40,miny);store64(solid+48,minz);
    store64(solid+56,maxx);store64(solid+64,maxy);store64(solid+72,maxz);
    store64(solid+80,f64_mul(area2,cad_f64_half()));
    store64(solid+88,f64_add(c_yy,c_zz));
    store64(solid+96,f64_add(c_xx,c_zz));
    store64(solid+104,f64_add(c_xx,c_yy));
    store64(solid+112,cad_f64_neg(c_xy));
    store64(solid+120,cad_f64_neg(c_xz));
    store64(solid+128,cad_f64_neg(c_yz));
    return solid;
}

fn puppy_mass_merge_solid(dst,src) {
    let sum=puppy_mass_moments();
    puppy_mass_accumulate(sum,load64(dst),dst+8);
    puppy_mass_accumulate(sum,load64(src),src+8);
    let center=puppy_mass_center(sum);
    if !center {return 0;}
    let acc_i=m_take(48);
    let z=0;while z<48 {store64(acc_i+z,0);z=z+8;}
    cad_mass_inertia_combine(acc_i,load64(dst),dst+88,dst+8,center);
    cad_mass_inertia_combine(acc_i,load64(src),src+88,src+8,center);
    store64(dst,load64(sum));
    m_copy(dst+8,center,24);
    store64(dst+80,f64_add(load64(dst+80),load64(src+80)));
    m_copy(dst+88,acc_i,48);
    let i=0;
    while i<24 {
        let lo=load64(src+32+i);let hi=load64(src+56+i);
        if f64_lt(lo,load64(dst+32+i)) {store64(dst+32+i,lo);}
        if f64_gt(hi,load64(dst+56+i)) {store64(dst+56+i,hi);}
        i=i+8;
    }
    return dst;
}

fn puppy_mass_part_solid(part,mesh) {
    // An unassembled part can have several bodies with feature IDs. Do not
    // assign its override once per body or retain every prototype mesh.
    let solid=m_take(136);let mark=m_mark();
    cg_begin();
    if !mesh {mesh=cg_tessellate(pc_evaluate_part(part,cg_array()));}
    let vertices=puppy_mass_vertices(mesh);
    let merged=0;
    let body=pc_first(j_get(mesh,"parts"));
    let ok=vertices && body && !j_get(mesh,"error");
    while body && ok {
        let one=puppy_mass_solid(vertices,body);
        if !one {ok=0;}
        else if !merged {m_copy(solid,one,136);merged=1;}
        else {puppy_mass_merge_solid(solid,one);}
        body=load64(body+24);
    }
    let budget_err=0;
    if !ok {
        if cg_error && puppy_mass_budget_error(cg_error) {budget_err=1;}
        else if mesh && puppy_mass_budget_error(j_string(mesh,"error")) {budget_err=1;}
    }
    m_reset(mark);cg_begin();
    if budget_err {return cg_fail("Geometry build exceeded its time budget");}
    if ok && merged {return solid;}
    return 0;
}

fn puppy_mass_solids(project,assembly,active_mesh) {
    let solids=j_object();let active=cad_project_item(project);
    if !assembly && !cad_project_is_studio(project) {
        let parts=cg_array();puppy_bom_collect_items_rec(j_get(project,"items"),"part",parts);
        if cg_error {return 0;}
        let i=0;
        while i<cg_count(parts) {
            let part=cg_at(parts,i);let mesh=0;
            if part==active {mesh=active_mesh;}
            let solid=puppy_mass_part_solid(part,mesh);
            if cg_error {return 0;}
            if solid {cg_j_int(solids,j_string(part,"id"),solid);}
            i=i+1;
        }
        return solids;
    }
    let mesh=active_mesh;
    if cad_project_is_studio(project) {
        if !mesh {cg_begin();mesh=cad_project_mesh(project);}
    }else if !mesh || assembly!=active {
        cg_begin();
        mesh=cg_tessellate(pc_assembly_bodies(project,assembly));
    }
    if cg_error && puppy_mass_budget_error(cg_error) {return 0;}
    // A missing model must not disable sourcing or explicit unit masses.
    // The bill will account for all rows, with missing geometry flagged.
    if !mesh || j_get(mesh,"error") {
        let merr="";if mesh {merr=j_string(mesh,"error");}
        if puppy_mass_budget_error(merr) {return cg_fail(merr);}
        cg_error=0;
        return solids;
    }
    puppy_assembly_report_begin(assembly);
    let vertices=puppy_mass_vertices(mesh);
    if !vertices {return solids;}
    let part=pc_first(j_get(mesh,"parts"));
    while part {
        let id=j_string(part,"id");
        let existing=j_integer(solids,id);
        if existing>=0 {
            let solid=puppy_mass_solid(vertices,part);
            if cg_error {return 0;}
            if !solid {cg_j_int(solids,id,-1);}
            else if existing>0 {puppy_mass_merge_solid(existing,solid);}
            else {cg_j_int(solids,id,solid);}
        }
        part=load64(part+24);
    }
    return solids;
}
