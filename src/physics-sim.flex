// General CAD-to-physics assembly simulator built on Flexscript's libs/physics/api.flex.
// Compiles any PuppyCAD assembly (mates, couplings, actuators, part meshes) into
// rigid bodies, exact cylinder/box colliders, 6-DOF joints, and gear couplers.
import "physics/api.flex";

fn puppy_phys_f32_from_nm(nm) {
    return gpu_f32_pack(f64_div(f64_from_i64(nm),f64_from_i64(1000000000)));
}
fn puppy_phys_nm_from_f32(bits) {
    return f64_to_i64_round(f64_mul(gpu_f32_unpack(bits),f64_from_i64(1000000000)));
}
fn puppy_phys_f32_from_f64(v) {
    return gpu_f32_pack(v);
}
fn puppy_phys_f64_from_f32(bits) {
    return gpu_f32_unpack(bits);
}
fn puppy_phys_num_scaled(node) {
    return pc_serial_number(node,6,1000000,1000000);
}
fn puppy_phys_f32_from_num(node,def_f64) {
    if !node {return gpu_f32_pack(def_f64);}
    let nm=puppy_phys_num_scaled(node);
    if cg_error {cg_error=0;return gpu_f32_pack(def_f64);}
    return gpu_f32_pack(f64_div(f64_from_i64(nm),f64_from_i64(1000000)));
}
fn puppy_phys_rad_from_deg_f64(deg) {
    return f64_div(f64_mul(deg,0x400921fb54442d18),f64_from_i64(180));
}
fn puppy_phys_deg_from_rad_f64(rad) {
    return f64_div(f64_mul(rad,f64_from_i64(180)),0x400921fb54442d18);
}

// Convert PuppyCAD row-major 1e6 rotation matrix in `pose` to normalized f32 quaternion (x,y,z,w).
fn puppy_phys_mat_to_quat(pose,out_q4) {
    let s1e6=f64_from_i64(1000000);
    let m00=f64_div(f64_from_i64(load64(pose)),s1e6);
    let m01=f64_div(f64_from_i64(load64(pose+8)),s1e6);
    let m02=f64_div(f64_from_i64(load64(pose+16)),s1e6);
    let m10=f64_div(f64_from_i64(load64(pose+24)),s1e6);
    let m11=f64_div(f64_from_i64(load64(pose+32)),s1e6);
    let m12=f64_div(f64_from_i64(load64(pose+40)),s1e6);
    let m20=f64_div(f64_from_i64(load64(pose+48)),s1e6);
    let m21=f64_div(f64_from_i64(load64(pose+56)),s1e6);
    let m22=f64_div(f64_from_i64(load64(pose+64)),s1e6);
    let one=f64_from_i64(1);let two=f64_from_i64(2);let qtr=f64_div(one,f64_from_i64(4));
    let tr=f64_add(f64_add(m00,m11),m22);
    let qx=0;let qy=0;let qz=0;let qw=one;
    if f64_gt(tr,f64_from_i64(0)) {
        let s=f64_mul(f64_sqrt(f64_add(tr,one)),two);
        qw=f64_mul(qtr,s);
        qx=f64_div(f64_sub(m21,m12),s);
        qy=f64_div(f64_sub(m02,m20),s);
        qz=f64_div(f64_sub(m10,m01),s);
    }else if f64_gt(m00,m11) && f64_gt(m00,m22) {
        let s=f64_mul(f64_sqrt(f64_sub(f64_sub(f64_add(one,m00),m11),m22)),two);
        qw=f64_div(f64_sub(m21,m12),s);
        qx=f64_mul(qtr,s);
        qy=f64_div(f64_add(m01,m10),s);
        qz=f64_div(f64_add(m02,m20),s);
    }else if f64_gt(m11,m22) {
        let s=f64_mul(f64_sqrt(f64_sub(f64_sub(f64_add(one,m11),m00),m22)),two);
        qw=f64_div(f64_sub(m02,m20),s);
        qx=f64_div(f64_add(m01,m10),s);
        qy=f64_mul(qtr,s);
        qz=f64_div(f64_add(m12,m21),s);
    }else {
        let s=f64_mul(f64_sqrt(f64_sub(f64_sub(f64_add(one,m22),m00),m11)),two);
        qw=f64_div(f64_sub(m10,m01),s);
        qx=f64_div(f64_add(m02,m20),s);
        qy=f64_div(f64_add(m12,m21),s);
        qz=f64_mul(qtr,s);
    }
    store64(out_q4,gpu_f32_pack(qx));
    store64(out_q4+8,gpu_f32_pack(qy));
    store64(out_q4+16,gpu_f32_pack(qz));
    store64(out_q4+24,gpu_f32_pack(qw));
    ph_qnorm(out_q4);
    return out_q4;
}

// Convert libs/physics body (pos m, col-major R at b+256) -> PuppyCAD row-major 1e6 + nm pose.
fn puppy_phys_body_to_pose(b,out_pose) {
    let s1e6=f64_from_i64(1000000);
    let rmat=b+256;
    let row=0;
    while row<3 {
        let col=0;
        while col<3 {
            let v=gpu_f32_unpack(load64(rmat+(col*3+row)*8));
            store64(out_pose+(row*3+col)*8,f64_to_i64_round(f64_mul(v,s1e6)));
            col=col+1;
        }
        row=row+1;
    }
    let axis=0;
    while axis<3 {
        store64(out_pose+72+axis*8,puppy_phys_nm_from_f32(load64(b+8+axis*8)));
        axis=axis+1;
    }
    return out_pose;
}

fn puppy_phys_bodies_aabb(bodies,out_min,out_max) {
    let minx=0;let miny=0;let minz=0;let maxx=0;let maxy=0;let maxz=0;let any=0;
    let bi=0;
    while bi<cg_count(bodies) {
        let polys=load64(cg_at(bodies,bi)+24);
        let pi=0;
        while pi<cg_count(polys) {
            let verts=load64(cg_at(polys,pi));
            let k=0;let vcnt=cg_count(verts);
            while k<vcnt {
                let p=cg_at(verts,k);
                let x=load64(p);let y=load64(p+8);let z=load64(p+16);
                if !any {minx=x;maxx=x;miny=y;maxy=y;minz=z;maxz=z;any=1;}
                else {
                    if x<minx {minx=x;}if x>maxx {maxx=x;}
                    if y<miny {miny=y;}if y>maxy {maxy=y;}
                    if z<minz {minz=z;}if z>maxz {maxz=z;}
                }
                k=k+1;
            }
            pi=pi+1;
        }
        bi=bi+1;
    }
    if !any {
        store64(out_min,-5000000);store64(out_min+8,-5000000);store64(out_min+16,-5000000);
        store64(out_max,5000000);store64(out_max+8,5000000);store64(out_max+16,5000000);
        return 0;
    }
    store64(out_min,minx);store64(out_min+8,miny);store64(out_min+16,minz);
    store64(out_max,maxx);store64(out_max+8,maxy);store64(out_max+16,maxz);
    return 1;
}

fn puppy_phys_uf_find(parent,x) {
    while load64(parent+x*8)!=x {
        let px=load64(parent+x*8);
        store64(parent+x*8,load64(parent+px*8));
        x=load64(parent+x*8);
    }
    return x;
}
fn puppy_phys_uf_union(parent,a,b) {
    let ra=puppy_phys_uf_find(parent,a);
    let rb=puppy_phys_uf_find(parent,b);
    if ra!=rb {store64(parent+rb*8,ra);}
    return ra;
}

fn puppy_phys_find_inst_idx(inst_rows,n_inst,id) {
    if !id || !m_len(id) {return -1;}
    let i=0;
    while i<n_inst {
        let row=cg_at(inst_rows,i);
        if m_eq(load64(row),id) {return i;}
        i=i+1;
    }
    return -1;
}

fn puppy_phys_str_in_array(arr,s) {
    if !arr || j_kind(arr)!=3 || !m_len(s) {return 0;}
    let el=pc_first(arr);
    while el {
        if j_kind(el)==6 && m_eq(j_string(el,0),s) {return 1;}
        el=load64(el+24);
    }
    return 0;
}

fn puppy_phys_find_track(clip,mate_id) {
    if !clip || !m_len(mate_id) {return 0;}
    let tr=pc_first(j_get(clip,"tracks"));
    while tr {
        if m_eq(j_string(tr,"mateId"),mate_id) {return tr;}
        tr=load64(tr+24);
    }
    return 0;
}

fn puppy_phys_coupling_role(data,mate_id) {
    // Returns: 0=none, 1=gear_slave, 2=four_bar_output_or_coupler
    let cp=pc_first(j_get(data,"couplings"));
    while cp {
        let ctype=j_string(cp,"type");
        if m_eq(ctype,"gear") && m_eq(j_string(cp,"slaveMateId"),mate_id) {return 1;}
        if m_eq(ctype,"four_bar") && (m_eq(j_string(cp,"outputMateId"),mate_id) || m_eq(j_string(cp,"couplerMateId"),mate_id)) {return 2;}
        cp=load64(cp+24);
    }
    return 0;
}

fn puppy_phys_eval_track(track,t_ms,mate_type,out_mode,out_pos,out_vel) {
    let kfs=j_get(track,"keyframes");
    if !kfs || j_kind(kfs)!=3 || !pc_first(kfs) {return 0;}
    let k0=pc_first(kfs);let k1=k0;
    let t0=puppy_motion_num_ms(k0,"t");
    if !j_get(k0,"t") {t0=puppy_motion_num_ms(k0,"timeMs");}
    if t_ms>t0 {
        let cur=k0;let done=0;
        while cur && !done {
            let tc=puppy_motion_num_ms(cur,"t");
            if !j_get(cur,"t") {tc=puppy_motion_num_ms(cur,"timeMs");}
            if tc<=t_ms {k0=cur;t0=tc;k1=cur;cur=load64(cur+24);}
            else {k1=cur;done=1;}
        }
    }
    let t1=puppy_motion_num_ms(k1,"t");
    if !j_get(k1,"t") {t1=puppy_motion_num_ms(k1,"timeMs");}
    let num=0;let den=0;
    if k0!=k1 && t1>t0 && t_ms>t0 {
        num=t_ms-t0;den=t1-t0;if num>den {num=den;}
    }
    let smooth=!m_eq(j_string(track,"easing"),"linear");
    let drv=j_string(track,"drive");
    if j_get(k0,"velocityDegPerSec") || j_get(k0,"velocityRadPerSec") || j_get(k0,"rpm") || m_eq(drv,"velocity") {
        let key="velocityDegPerSec";let scale=puppy_phys_rad_from_deg_f64(f64_from_i64(1));
        if j_get(k0,"velocityRadPerSec") {key="velocityRadPerSec";scale=f64_from_i64(1);}
        else if j_get(k0,"rpm") {key="rpm";scale=f64_div(0x401921fb54442d18,f64_from_i64(60));}
        let v0=0;if j_get(k0,key) {v0=puppy_phys_num_scaled(j_get(k0,key));}
        let v1=v0;if j_get(k1,key) {v1=puppy_phys_num_scaled(j_get(k1,key));}
        if cg_error {cg_error=0;return 0;}
        let val=puppy_motion_interp(v0,v1,num,den,smooth);
        let rad_s=f64_mul(f64_div(f64_from_i64(val),f64_from_i64(1000000)),scale);
        store64(out_mode,1);store64(out_pos,0);store64(out_vel,gpu_f32_pack(rad_s));
        return 1;
    }
    if j_get(k0,"velocityMmPerSec") {
        let v0=puppy_phys_num_scaled(j_get(k0,"velocityMmPerSec"));
        let v1=v0;if j_get(k1,"velocityMmPerSec") {v1=puppy_phys_num_scaled(j_get(k1,"velocityMmPerSec"));}
        if cg_error {cg_error=0;return 0;}
        let val=puppy_motion_interp(v0,v1,num,den,smooth);
        let m_s=f64_div(f64_from_i64(val),f64_from_i64(1000000000));
        store64(out_mode,1);store64(out_pos,0);store64(out_vel,gpu_f32_pack(m_s));
        return 1;
    }
    if j_get(k0,"angle") {
        let a0=puppy_phys_num_scaled(j_get(k0,"angle"));
        let a1=a0;if j_get(k1,"angle") {a1=puppy_phys_num_scaled(j_get(k1,"angle"));}
        if cg_error {cg_error=0;return 0;}
        let val=puppy_motion_interp(a0,a1,num,den,smooth);
        let rad=puppy_phys_rad_from_deg_f64(f64_div(f64_from_i64(val),f64_from_i64(1000000)));
        store64(out_mode,2);store64(out_pos,gpu_f32_pack(rad));store64(out_vel,0);
        return 1;
    }
    if j_get(k0,"distance") {
        let d0=puppy_phys_num_scaled(j_get(k0,"distance"));
        let d1=d0;if j_get(k1,"distance") {d1=puppy_phys_num_scaled(j_get(k1,"distance"));}
        if cg_error {cg_error=0;return 0;}
        let val=puppy_motion_interp(d0,d1,num,den,smooth);
        let m=f64_div(f64_from_i64(val),f64_from_i64(1000000000));
        store64(out_mode,2);store64(out_pos,gpu_f32_pack(m));store64(out_vel,0);
        return 1;
    }
    return 0;
}

fn puppy_phys_create(project,clip) {
    if !project || cad_project_is_studio(project) {return 0;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");
    let rows=pc_assembly_poses(data);
    if !rows || cg_error {return 0;}
    let n_inst=cg_count(rows);
    if n_inst<=0 {return 0;}

    // Cache part geometry prototypes and local AABBs once.
    let part_cache=cg_array();
    let i=0;
    while i<n_inst && !cg_error {
        let row=cg_at(rows,i);
        let inst=load64(row+8);
        let pid=j_string(inst,"partId");
        if !ca_find(part_cache,pid) {
            let part=pc_find(j_get(project,"items"),pid);
            if !part || !m_eq(j_string(part,"type"),"part") {return 0;}
            let bodies=pc_part_bodies(part);
            if cg_error {return 0;}
            let bmin=m_take(24);let bmax=m_take(24);
            puppy_phys_bodies_aabb(bodies,bmin,bmax);
            let entry=m_take(32);
            store64(entry,pid);store64(entry+8,bodies);store64(entry+16,bmin);store64(entry+24,bmax);
            cg_push(part_cache,entry);
        }
        i=i+1;
    }

    // Union-Find over non-suppressed fasten mates.
    let uf=m_take(n_inst*8);
    let inst_pinned=m_take(n_inst*8);
    let inst_mated=m_take(n_inst*8);
    i=0;
    while i<n_inst {store64(uf+i*8,i);store64(inst_pinned+i*8,0);store64(inst_mated+i*8,0);i=i+1;}

    let free_base=0;
    if clip && j_get(clip,"freeBase") {free_base=j_value(j_get(clip,"freeBase"))!=0;}
    let static_list=0;
    if clip {static_list=j_get(clip,"staticInstances");}

    let mate=pc_first(j_get(data,"mates"));
    let n_dyn_mates=0;
    while mate {
        if !j_value(j_get(mate,"suppressed")) {
            let mtype=j_string(mate,"type");
            let ia=puppy_phys_find_inst_idx(rows,n_inst,j_string(j_get(mate,"a"),"instanceId"));
            let ib=puppy_phys_find_inst_idx(rows,n_inst,j_string(j_get(mate,"b"),"instanceId"));
            if ia>=0 {store64(inst_mated+ia*8,1);}
            if ib>=0 {store64(inst_mated+ib*8,1);}
            if m_eq(mtype,"fasten") {
                if ia>=0 && ib>=0 {puppy_phys_uf_union(uf,ia,ib);}
                else if ia>=0 {store64(inst_pinned+ia*8,1);}
                else if ib>=0 {store64(inst_pinned+ib*8,1);}
            }else {
                n_dyn_mates=n_dyn_mates+1;
            }
        }
        mate=load64(mate+24);
    }

    // If freeBase, merge all world-pinned instances (except staticInstances) into one base group.
    let first_base=-1;
    if free_base {
        i=0;
        while i<n_inst {
            if load64(inst_pinned+i*8) {
                let row=cg_at(rows,i);
                if !puppy_phys_str_in_array(static_list,load64(row)) {
                    if first_base<0 {first_base=i;}
                    else {puppy_phys_uf_union(uf,first_base,i);}
                }
            }
            i=i+1;
        }
    }

    // Map UF roots -> compact group indices [0..n_groups-1].
    let root_to_grp=m_take(n_inst*8);
    let grp_static=m_take(n_inst*8);
    let grp_free=m_take(n_inst*8);
    i=0;while i<n_inst {store64(root_to_grp+i*8,-1);store64(grp_static+i*8,0);store64(grp_free+i*8,0);i=i+1;}
    let n_groups=0;
    i=0;
    while i<n_inst {
        let r=puppy_phys_uf_find(uf,i);
        if load64(root_to_grp+r*8)<0 {
            store64(root_to_grp+r*8,n_groups);
            n_groups=n_groups+1;
        }
        let gi=load64(root_to_grp+r*8);
        let row=cg_at(rows,i);
        if puppy_phys_str_in_array(static_list,load64(row)) {store64(grp_static+gi*8,1);}
        else if load64(inst_pinned+i*8) && !free_base {store64(grp_static+gi*8,1);}
        if free_base && !load64(inst_mated+i*8) && !load64(grp_static+gi*8) {store64(grp_free+gi*8,1);}
        i=i+1;
    }

    // Count couplings for capacity.
    let n_gears=0;
    let four_bars=cg_array();
    let cp=pc_first(j_get(data,"couplings"));
    while cp {
        let ctype=j_string(cp,"type");
        if m_eq(ctype,"gear") {n_gears=n_gears+1;}
        else if m_eq(ctype,"four_bar") {cg_push(four_bars,cp);}
        cp=load64(cp+24);
    }

    let bodies_cap=1+n_groups+4;
    let shapes_cap=1+n_inst+16;
    let contacts_cap=512;
    let joints_cap=n_dyn_mates+n_gears+8;
    let w_bytes=ph_world_bytes_raw(bodies_cap,shapes_cap,contacts_cap,joints_cap);
    let w=alloc(w_bytes);
    if w<=0 {return 0;}
    ph_world_init_raw(w,bodies_cap,shapes_cap,contacts_cap,joints_cap);

    let dt_ms=2;
    if clip && j_get(clip,"dtMs") {dt_ms=puppy_limit(j_integer(clip,"dtMs"),1,10);}
    let iters=32;
    if clip && j_get(clip,"iterations") {iters=puppy_limit(j_integer(clip,"iterations"),8,128);}
    let fric=puppy_phys_f32_from_num(j_get(clip,"friction"),f64_div(f64_from_i64(95),f64_from_i64(100)));
    let rest=puppy_phys_f32_from_num(j_get(clip,"restitution"),f64_div(f64_from_i64(5),f64_from_i64(100)));
    ph_settings_raw(w,gpu_f32_pack(f64_div(f64_from_i64(dt_ms),f64_from_i64(1000))),iters,fric,rest);
    if clip && j_get(clip,"gravity") {
        let gv=m_take(24);
        if puppy_motion_read_vec3(j_get(clip,"gravity"),gv) {
            store64(w+128,gpu_f32_pack(f64_div(f64_from_i64(load64(gv)),f64_from_i64(1000000))));
            store64(w+136,gpu_f32_pack(f64_div(f64_from_i64(load64(gv+8)),f64_from_i64(1000000))));
            store64(w+144,gpu_f32_pack(f64_div(f64_from_i64(load64(gv+16)),f64_from_i64(1000000))));
        }
    }

    // Floor body 0 (static box, top at floorZ).
    let floor_z=f64_from_i64(0);
    if clip && j_get(clip,"floorZ") {
        let fz_nm=puppy_phys_num_scaled(j_get(clip,"floorZ"));
        if !cg_error {floor_z=f64_div(f64_from_i64(fz_nm),f64_from_i64(1000000000));}
        else {cg_error=0;}
    }
    let half_f=gpu_f32_pack(f64_div(f64_from_i64(5),f64_from_i64(10)));
    let floor_b=ph_body_add_raw(w,0,0,0,gpu_f32_pack(f64_sub(floor_z,f64_div(f64_from_i64(5),f64_from_i64(10)))),0,0,0,0);
    ph_shape_add_raw(w,floor_b,1,0,0,0,gpu_f32_pack(f64_from_i64(50)),gpu_f32_pack(f64_from_i64(50)),half_f);
    ph_body_set_filter_raw(w,floor_b,1,7);

    // Precompute per-instance world AABB center & mass.
    let density=f64_from_i64(1200);
    let inst_cx=m_take(n_inst*8);let inst_cy=m_take(n_inst*8);let inst_cz=m_take(n_inst*8);
    let inst_hx=m_take(n_inst*8);let inst_hy=m_take(n_inst*8);let inst_hz=m_take(n_inst*8);
    let inst_mass=m_take(n_inst*8);
    let inst_grp=m_take(n_inst*8);
    i=0;
    while i<n_inst {
        let row=cg_at(rows,i);
        let inst=load64(row+8);
        let pid=j_string(inst,"partId");
        let entry=ca_find(part_cache,pid);
        let bmin=load64(entry+16);let bmax=load64(entry+24);
        let pose=load64(row+24);
        let scale=load64(row+40);
        // Transform 8 corners of scaled local AABB into world space for tight center & inertia.
        let wminx=0;let wminy=0;let wminz=0;let wmaxx=0;let wmaxy=0;let wmaxz=0;
        let corner=0;
        while corner<8 {
            let lx=load64(bmin);if corner&1 {lx=load64(bmax);}
            let ly=load64(bmin+8);if corner&2 {ly=load64(bmax+8);}
            let lz=load64(bmin+16);if corner&4 {lz=load64(bmax+16);}
            let pt=cg_v((lx*load64(scale))/1000000,(ly*load64(scale+8))/1000000,(lz*load64(scale+16))/1000000);
            let wp=ca_point(pose,pt);
            let wx=load64(wp);let wy=load64(wp+8);let wz=load64(wp+16);
            if !corner {wminx=wx;wmaxx=wx;wminy=wy;wmaxy=wy;wminz=wz;wmaxz=wz;}
            else {
                if wx<wminx {wminx=wx;}if wx>wmaxx {wmaxx=wx;}
                if wy<wminy {wminy=wy;}if wy>wmaxy {wmaxy=wy;}
                if wz<wminz {wminz=wz;}if wz>wmaxz {wmaxz=wz;}
            }
            corner=corner+1;
        }
        store64(inst_cx+i*8,(wminx+wmaxx)/2);
        store64(inst_cy+i*8,(wminy+wmaxy)/2);
        store64(inst_cz+i*8,(wminz+wmaxz)/2);
        let hx_nm=(load64(bmax)-load64(bmin))*cg_abs(load64(scale))/2000000;
        let hy_nm=(load64(bmax+8)-load64(bmin+8))*cg_abs(load64(scale+8))/2000000;
        let hz_nm=(load64(bmax+16)-load64(bmin+16))*cg_abs(load64(scale+16))/2000000;
        if hx_nm<500000 {hx_nm=500000;}
        if hy_nm<500000 {hy_nm=500000;}
        if hz_nm<500000 {hz_nm=500000;}
        store64(inst_hx+i*8,hx_nm);store64(inst_hy+i*8,hy_nm);store64(inst_hz+i*8,hz_nm);

        let vol=f64_mul(f64_from_i64(8),f64_mul(f64_div(f64_from_i64(hx_nm),f64_from_i64(1000000000)),
            f64_mul(f64_div(f64_from_i64(hy_nm),f64_from_i64(1000000000)),f64_div(f64_from_i64(hz_nm),f64_from_i64(1000000000)))));
        let m_f64=f64_mul(vol,density);
        if j_get(inst,"massKg") {
            let m_ov=puppy_phys_num_scaled(j_get(inst,"massKg"));
            if !cg_error && m_ov>0 {m_f64=f64_div(f64_from_i64(m_ov),f64_from_i64(1000000));}
            else {cg_error=0;}
        }
        let m_min=f64_div(f64_from_i64(5),f64_from_i64(1000));
        let m_max=f64_from_i64(25);
        if f64_lt(m_f64,m_min) {m_f64=m_min;}
        if f64_lt(m_max,m_f64) {m_f64=m_max;}
        store64(inst_mass+i*8,m_f64);
        store64(inst_grp+i*8,load64(root_to_grp+puppy_phys_uf_find(uf,i)*8));
        i=i+1;
    }

    // Allocate persistent simulator tables.
    let sim=alloc(144);
    let inst_recs=alloc(n_inst*128);
    let grp_recs=alloc(n_groups*32);
    let joint_recs=alloc((n_dyn_mates+1)*64);
    let inst_scales=alloc(n_inst*24);
    let str_buf=alloc(16384);
    if sim<=0 || inst_recs<=0 || grp_recs<=0 || joint_recs<=0 || inst_scales<=0 || str_buf<=0 {syscall(11,w,w_bytes,0,0,0,0);return 0;}
    ph_zero_bytes(sim,144);
    ph_zero_bytes(inst_recs,n_inst*128);
    ph_zero_bytes(grp_recs,n_groups*32);
    ph_zero_bytes(joint_recs,(n_dyn_mates+1)*64);
    i=0;
    while i<n_inst {
        m_copy(inst_scales+i*24,load64(cg_at(rows,i)+40),24);
        i=i+1;
    }
    store64(sim,w);store64(sim+8,w_bytes);
    store64(sim+16,n_inst);store64(sim+24,inst_recs);
    store64(sim+32,n_groups);store64(sim+40,grp_recs);
    store64(sim+48,n_dyn_mates);store64(sim+56,joint_recs);
    store64(sim+64,clip);store64(sim+72,data);store64(sim+80,project);
    store64(sim+88,0);store64(sim+96,dt_ms);
    store64(sim+104,part_cache);store64(sim+112,four_bars);
    store64(sim+120,inst_scales);
    store64(sim+128,str_buf);
    let str_used=0;

    let self_collide=0;
    if clip && j_get(clip,"selfCollide") {self_collide=j_value(j_get(clip,"selfCollide"))!=0;}

    // Build each rigid body from its group members.
    let grp_cx=m_take(n_groups*8);let grp_cy=m_take(n_groups*8);let grp_cz=m_take(n_groups*8);
    let gi=0;
    while gi<n_groups {
        let tot_m=f64_from_i64(0);
        let sx=f64_from_i64(0);let sy=f64_from_i64(0);let sz=f64_from_i64(0);
        let mem_count=0;
        i=0;
        while i<n_inst {
            if load64(inst_grp+i*8)==gi {
                let m=load64(inst_mass+i*8);
                tot_m=f64_add(tot_m,m);
                sx=f64_add(sx,f64_mul(m,f64_from_i64(load64(inst_cx+i*8))));
                sy=f64_add(sy,f64_mul(m,f64_from_i64(load64(inst_cy+i*8))));
                sz=f64_add(sz,f64_mul(m,f64_from_i64(load64(inst_cz+i*8))));
                mem_count=mem_count+1;
            }
            i=i+1;
        }
        let cx_nm=f64_to_i64_round(f64_div(sx,tot_m));
        let cy_nm=f64_to_i64_round(f64_div(sy,tot_m));
        let cz_nm=f64_to_i64_round(f64_div(sz,tot_m));
        store64(grp_cx+gi*8,cx_nm);store64(grp_cy+gi*8,cy_nm);store64(grp_cz+gi*8,cz_nm);

        // Compute principal inertia around group CoM with regularization.
        let ix_f=f64_div(f64_from_i64(1),f64_from_i64(10000));
        let iy_f=ix_f;let iz_f=ix_f;
        let dyn_m=tot_m;
        let m_floor=f64_div(f64_from_i64(5),f64_from_i64(100));
        if f64_lt(dyn_m,m_floor) {dyn_m=m_floor;}
        let s1e9=f64_from_i64(1000000000);
        let tw=f64_from_i64(12);
        i=0;
        while i<n_inst {
            if load64(inst_grp+i*8)==gi {
                let m=load64(inst_mass+i*8);
                let dx=f64_div(f64_from_i64(load64(inst_cx+i*8)-cx_nm),s1e9);
                let dy=f64_div(f64_from_i64(load64(inst_cy+i*8)-cy_nm),s1e9);
                let dz=f64_div(f64_from_i64(load64(inst_cz+i*8)-cz_nm),s1e9);
                let ax=f64_div(f64_from_i64(load64(inst_hx+i*8)*2),s1e9);
                let ay=f64_div(f64_from_i64(load64(inst_hy+i*8)*2),s1e9);
                let az=f64_div(f64_from_i64(load64(inst_hz+i*8)*2),s1e9);
                ix_f=f64_add(ix_f,f64_mul(m,f64_add(f64_div(f64_add(f64_mul(ay,ay),f64_mul(az,az)),tw),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)))));
                iy_f=f64_add(iy_f,f64_mul(m,f64_add(f64_div(f64_add(f64_mul(ax,ax),f64_mul(az,az)),tw),f64_add(f64_mul(dx,dx),f64_mul(dz,dz)))));
                iz_f=f64_add(iz_f,f64_mul(m,f64_add(f64_div(f64_add(f64_mul(ax,ax),f64_mul(ay,ay)),tw),f64_add(f64_mul(dx,dx),f64_mul(dy,dy)))));
            }
            i=i+1;
        }
        let bkind=1;
        if load64(grp_static+gi*8) {bkind=0;}
        let bid=ph_body_add_raw(w,bkind,puppy_phys_f32_from_nm(cx_nm),puppy_phys_f32_from_nm(cy_nm),puppy_phys_f32_from_nm(cz_nm),
            gpu_f32_pack(dyn_m),gpu_f32_pack(ix_f),gpu_f32_pack(iy_f),gpu_f32_pack(iz_f));
        let grec=grp_recs+gi*32;
        store64(grec,bid);store64(grec+8,load64(grp_static+gi*8));
        store64(grec+16,load64(grp_free+gi*8));store64(grec+24,gpu_f32_pack(dyn_m));
        if load64(grp_free+gi*8) {ph_body_set_filter_raw(w,bid,4,7);}
        else if self_collide {ph_body_set_filter_raw(w,bid,2,7);}
        else {ph_body_set_filter_raw(w,bid,2,5);}

        // Record relative poses for every member instance in group body's frame.
        let t_grp=ca_identity();
        store64(t_grp+72,cx_nm);store64(t_grp+80,cy_nm);store64(t_grp+88,cz_nm);
        let t_grp_inv=ca_inverse(t_grp);
        i=0;
        while i<n_inst {
            if load64(inst_grp+i*8)==gi {
                let row=cg_at(rows,i);
                let irec=inst_recs+i*128;
                store64(irec,load64(row));
                store64(irec+8,j_string(load64(row+8),"name"));
                store64(irec+16,j_string(load64(row+8),"partId"));
                store64(irec+24,gi);
                let rel=ca_product(t_grp_inv,load64(row+24));
                m_copy(irec+32,rel,96);
            }
            i=i+1;
        }

        // Check if this dynamic group is a single-revolute rotor (e.g. a wheel) for exact cylinder collider.
        let rotor_mate=0;let mate_count=0;
        let mcur=pc_first(j_get(data,"mates"));
        while mcur {
            if !j_value(j_get(mcur,"suppressed")) && !m_eq(j_string(mcur,"type"),"fasten") {
                let ia=puppy_phys_find_inst_idx(rows,n_inst,j_string(j_get(mcur,"a"),"instanceId"));
                let ib=puppy_phys_find_inst_idx(rows,n_inst,j_string(j_get(mcur,"b"),"instanceId"));
                let ga=-1;if ia>=0 {ga=load64(inst_grp+ia*8);}
                let gb=-1;if ib>=0 {gb=load64(inst_grp+ib*8);}
                if ga==gi || gb==gi {mate_count=mate_count+1;rotor_mate=mcur;}
            }
            mcur=load64(mcur+24);
        }
        let emitted_cyl=0;
        if bkind==1 && !load64(grp_free+gi*8) && rotor_mate && mate_count==1 && m_eq(j_string(rotor_mate,"type"),"revolute") {
            let ref_a=j_get(rotor_mate,"a");let ref_b=j_get(rotor_mate,"b");
            let ia=puppy_phys_find_inst_idx(rows,n_inst,j_string(ref_a,"instanceId"));
            let ib=puppy_phys_find_inst_idx(rows,n_inst,j_string(ref_b,"instanceId"));
            let mref=ref_b;let mi=ib;
            if ia>=0 && load64(inst_grp+ia*8)==gi {mref=ref_a;mi=ia;}
            if mi>=0 {
                let mc=pc_connector(data,mref);
                let mf=ca_product(load64(cg_at(rows,mi)+24),pc_pose_frame(mc,"position"));
                let mf_inv=ca_inverse(mf);
                // Measure group AABB in mate local frame (Z = spin axis).
                let lminx=0;let lminy=0;let lminz=0;let lmaxx=0;let lmaxy=0;let lmaxz=0;let lany=0;
                i=0;
                while i<n_inst {
                    if load64(inst_grp+i*8)==gi {
                        let row=cg_at(rows,i);
                        let entry=ca_find(part_cache,j_string(load64(row+8),"partId"));
                        let bmin=load64(entry+16);let bmax=load64(entry+24);
                        let rel_m=ca_product(mf_inv,load64(row+24));
                        let sc=load64(row+40);
                        let cn=0;
                        while cn<8 {
                            let lx=load64(bmin);if cn&1 {lx=load64(bmax);}
                            let ly=load64(bmin+8);if cn&2 {ly=load64(bmax+8);}
                            let lz=load64(bmin+16);if cn&4 {lz=load64(bmax+16);}
                            let wp=ca_point(rel_m,cg_v((lx*load64(sc))/1000000,(ly*load64(sc+8))/1000000,(lz*load64(sc+16))/1000000));
                            let x=load64(wp);let y=load64(wp+8);let z=load64(wp+16);
                            if !lany {lminx=x;lmaxx=x;lminy=y;lmaxy=y;lminz=z;lmaxz=z;lany=1;}
                            else {
                                if x<lminx {lminx=x;}if x>lmaxx {lmaxx=x;}
                                if y<lminy {lminy=y;}if y>lmaxy {lmaxy=y;}
                                if z<lminz {lminz=z;}if z>lmaxz {lmaxz=z;}
                            }
                            cn=cn+1;
                        }
                    }
                    i=i+1;
                }
                let ex=lmaxx-lminx;let ey=lmaxy-lminy;let ez=lmaxz-lminz;
                let max_xy=ex;if ey>max_xy {max_xy=ey;}
                if lany && max_xy>15000000 && ez>2000000 && cg_abs(ex-ey)*100/max_xy<15 {
                    let lc=cg_v((lminx+lmaxx)/2,(lminy+lmaxy)/2,(lminz+lmaxz)/2);
                    let wc=ca_point(mf,lc);
                    let q4=m_take(32);
                    puppy_phys_mat_to_quat(mf,q4);
                    let rad_f=puppy_phys_f32_from_nm((ex+ey)/4);
                    let hh_f=puppy_phys_f32_from_nm(ez/2);
                    let sid=ph_shape_add_raw(w,bid,3,
                        puppy_phys_f32_from_nm(load64(wc)-cx_nm),
                        puppy_phys_f32_from_nm(load64(wc+8)-cy_nm),
                        puppy_phys_f32_from_nm(load64(wc+16)-cz_nm),
                        rad_f,hh_f,0);
                    ph_shape_set_quat_raw(w,sid,load64(q4),load64(q4+8),load64(q4+16),load64(q4+24));
                    emitted_cyl=1;
                }
            }
        }
        if !emitted_cyl {
            let emitted=0;
            i=0;
            while i<n_inst && emitted<16 {
                if load64(inst_grp+i*8)==gi {
                    let maxd=load64(inst_hx+i*8)*2;
                    if load64(inst_hy+i*8)*2>maxd {maxd=load64(inst_hy+i*8)*2;}
                    if load64(inst_hz+i*8)*2>maxd {maxd=load64(inst_hz+i*8)*2;}
                    if mem_count==1 || maxd>=25000000 {
                        let row=cg_at(rows,i);
                        let entry=ca_find(part_cache,j_string(load64(row+8),"partId"));
                        let bmin=load64(entry+16);let bmax=load64(entry+24);
                        let sc=load64(row+40);
                        let lc=cg_v(((load64(bmin)+load64(bmax))/2)*load64(sc)/1000000,
                                    ((load64(bmin+8)+load64(bmax+8))/2)*load64(sc+8)/1000000,
                                    ((load64(bmin+16)+load64(bmax+16))/2)*load64(sc+16)/1000000);
                        let wc=ca_point(load64(row+24),lc);
                        let q4=m_take(32);
                        puppy_phys_mat_to_quat(load64(row+24),q4);
                        let sid=ph_shape_add_raw(w,bid,1,
                            puppy_phys_f32_from_nm(load64(wc)-cx_nm),
                            puppy_phys_f32_from_nm(load64(wc+8)-cy_nm),
                            puppy_phys_f32_from_nm(load64(wc+16)-cz_nm),
                            puppy_phys_f32_from_nm(load64(inst_hx+i*8)),
                            puppy_phys_f32_from_nm(load64(inst_hy+i*8)),
                            puppy_phys_f32_from_nm(load64(inst_hz+i*8)));
                        ph_shape_set_quat_raw(w,sid,load64(q4),load64(q4+8),load64(q4+16),load64(q4+24));
                        emitted=emitted+1;
                    }
                }
                i=i+1;
            }
            if !emitted && mem_count>0 {
                ph_shape_add_raw(w,bid,1,0,0,0,puppy_phys_f32_from_nm(15000000),puppy_phys_f32_from_nm(15000000),puppy_phys_f32_from_nm(15000000));
            }
        }
        gi=gi+1;
    }

    // Create 6-DOF joints for all non-fasten mates.
    let ji=0;
    mate=pc_first(j_get(data,"mates"));
    while mate {
        if !j_value(j_get(mate,"suppressed")) && !m_eq(j_string(mate,"type"),"fasten") {
            let mid=j_string(mate,"id");
            let mtype=j_string(mate,"type");
            let lmask=PH_LOCK_HINGE;let mcode=0;
            if m_eq(mtype,"prismatic") {lmask=PH_LOCK_SLIDER;mcode=1;}
            else if m_eq(mtype,"cylindrical") {lmask=PH_LOCK_CYLINDRICAL;mcode=2;}
            else if m_eq(mtype,"planar") {lmask=PH_LOCK_PLANAR;mcode=3;}
            else if m_eq(mtype,"ball") {lmask=PH_LOCK_BALL;mcode=4;}

            let ref_a=j_get(mate,"a");let ref_b=j_get(mate,"b");
            let ia=puppy_phys_find_inst_idx(rows,n_inst,j_string(ref_a,"instanceId"));
            let ib=puppy_phys_find_inst_idx(rows,n_inst,j_string(ref_b,"instanceId"));
            let ba=floor_b;let ga=-1;
            let pa_pose=ca_identity();let cxa=0;let cya=0;let cza=0;
            if ia>=0 {
                ga=load64(inst_grp+ia*8);ba=load64(grp_recs+ga*32);
                pa_pose=load64(cg_at(rows,ia)+24);
                cxa=load64(grp_cx+ga*8);cya=load64(grp_cy+ga*8);cza=load64(grp_cz+ga*8);
            }else {cza=f64_to_i64_round(f64_mul(f64_sub(floor_z,f64_div(f64_from_i64(5),f64_from_i64(10))),f64_from_i64(1000000000)));}
            let bb=floor_b;let gb=-1;
            let pb_pose=ca_identity();let cxb=0;let cyb=0;let czb=0;
            if ib>=0 {
                gb=load64(inst_grp+ib*8);bb=load64(grp_recs+gb*32);
                pb_pose=load64(cg_at(rows,ib)+24);
                cxb=load64(grp_cx+gb*8);cyb=load64(grp_cy+gb*8);czb=load64(grp_cz+gb*8);
            }else {czb=f64_to_i64_round(f64_mul(f64_sub(floor_z,f64_div(f64_from_i64(5),f64_from_i64(10))),f64_from_i64(1000000000)));}

            let ca=pc_connector(data,ref_a);let cb=pc_connector(data,ref_b);
            let fa_w=ca_product(pa_pose,pc_pose_frame(ca,"position"));
            let fb_w=ca_product(pb_pose,pc_pose_frame(cb,"position"));
            // Rotate fa_w by initial servo homeDeg so joint zero matches CAD homeDeg = 0.
            let zero_rad=f64_from_i64(0);
            let servo=pc_mate_servo(data,mid);
            if mcode==0 && servo && j_get(servo,"homeDeg") {
                let hdeg_nm=puppy_phys_num_scaled(j_get(servo,"homeDeg"));
                if !cg_error {zero_rad=puppy_phys_rad_from_deg_f64(f64_div(f64_from_i64(hdeg_nm),f64_from_i64(1000000)));}
                else {cg_error=0;}
            }
            let qja=m_take(32);let qjb=m_take(32);
            // Since fb_w is the solved frame of B (which equals fa_w * Rz(homeDeg)),
            // qjb = q(fb_w), and qja = q(fb_w * Rz(-homeDeg)).
            puppy_phys_mat_to_quat(fb_w,qjb);
            if f64_eq(zero_rad,f64_from_i64(0)) {
                m_copy(qja,qjb,32);
            }else {
                let half=f64_mul(f64_sub(f64_from_i64(0),zero_rad),f64_div(f64_from_i64(1),f64_from_i64(2)));
                let qz=m_take(32);
                store64(qz,0);store64(qz+8,0);
                store64(qz+16,gpu_f32_pack(f64_sin(half)));store64(qz+24,gpu_f32_pack(f64_cos(half)));
                ph_qmul(qja,qjb,qz);
                ph_qnorm(qja);
            }

            let pid_j=ph_joint_6dof_add_raw(w,ba,bb,lmask,1,
                puppy_phys_f32_from_nm(load64(fa_w+72)-cxa),
                puppy_phys_f32_from_nm(load64(fa_w+80)-cya),
                puppy_phys_f32_from_nm(load64(fa_w+88)-cza),
                puppy_phys_f32_from_nm(load64(fb_w+72)-cxb),
                puppy_phys_f32_from_nm(load64(fb_w+80)-cyb),
                puppy_phys_f32_from_nm(load64(fb_w+88)-czb),
                load64(qja),load64(qja+8),load64(qja+16),load64(qja+24),
                load64(qjb),load64(qjb+8),load64(qjb+16),load64(qjb+24));

            // Apply limits if present.
            let lim=m_take(16);
            if (mcode==0 || mcode==1) && puppy_motion_mate_limits(mate,lim) {
                let l0=f64_div(f64_from_i64(load64(lim)),f64_from_i64(1000000));
                let l1=f64_div(f64_from_i64(load64(lim+8)),f64_from_i64(1000000));
                if mcode==0 {l0=puppy_phys_rad_from_deg_f64(l0);l1=puppy_phys_rad_from_deg_f64(l1);}
                else {l0=f64_div(l0,f64_from_i64(1000));l1=f64_div(l1,f64_from_i64(1000));}
                ph_joint_set_limits_raw(w,pid_j,1,gpu_f32_pack(l0),gpu_f32_pack(l1));
            }

            let crole=puppy_phys_coupling_role(data,mid);
            let trk=puppy_phys_find_track(clip,mid);
            let max_tq=gpu_f32_pack(f64_div(f64_from_i64(25),f64_from_i64(10)));
            let kp_def=gpu_f32_pack(f64_from_i64(25));
            if trk {
                if j_get(trk,"maxTorqueNm") {max_tq=puppy_phys_f32_from_num(j_get(trk,"maxTorqueNm"),f64_div(f64_from_i64(25),f64_from_i64(10)));}
                if j_get(trk,"kp") {kp_def=puppy_phys_f32_from_num(j_get(trk,"kp"),f64_from_i64(25));}
            }
            let dmode=0;
            if crole==1 {dmode=0;}
            else if crole==2 {
                dmode=2;
                ph_joint_set_motor_raw(w,pid_j,2,gpu_f32_pack(zero_rad),0,max_tq,gpu_f32_pack(f64_from_i64(35)),0);
            }else if trk {
                dmode=2;
                ph_joint_set_motor_raw(w,pid_j,2,gpu_f32_pack(zero_rad),0,max_tq,kp_def,0);
            }else if servo && !j_value(j_get(servo,"exclude_from_bom")) {
                dmode=2;
                ph_joint_set_motor_raw(w,pid_j,2,gpu_f32_pack(zero_rad),0,max_tq,kp_def,0);
            }

            let jrec=joint_recs+ji*64;
            let mlen=m_len(mid);
            let mid_ptr=mid;
            if str_used+mlen+1<=16384 {
                mid_ptr=str_buf+str_used;
                m_copy(mid_ptr,mid,mlen+1);
                str_used=str_used+mlen+1;
            }
            store64(jrec,mid_ptr);store64(jrec+8,pid_j);store64(jrec+16,mcode);
            store64(jrec+24,crole);store64(jrec+32,gpu_f32_pack(zero_rad));
            store64(jrec+40,kp_def);store64(jrec+48,max_tq);store64(jrec+56,dmode);
            ji=ji+1;
        }
        mate=load64(mate+24);
    }

    // Create 1-DOF physical gear couplers for every gear coupling in assembly.
    cp=pc_first(j_get(data,"couplings"));
    while cp {
        if m_eq(j_string(cp,"type"),"gear") {
            let mm_id=j_string(cp,"masterMateId");
            let sm_id=j_string(cp,"slaveMateId");
            let mm=pc_find(j_get(data,"mates"),mm_id);
            let sm=pc_find(j_get(data,"mates"),sm_id);
            if mm && sm && !j_value(j_get(mm,"suppressed")) && !j_value(j_get(sm,"suppressed")) {
                let ia_m=puppy_phys_find_inst_idx(rows,n_inst,j_string(j_get(mm,"a"),"instanceId"));
                let ib_m=puppy_phys_find_inst_idx(rows,n_inst,j_string(j_get(mm,"b"),"instanceId"));
                let ia_s=puppy_phys_find_inst_idx(rows,n_inst,j_string(j_get(sm,"a"),"instanceId"));
                let ib_s=puppy_phys_find_inst_idx(rows,n_inst,j_string(j_get(sm,"b"),"instanceId"));
                let pa_m=floor_b;if ia_m>=0 {pa_m=load64(grp_recs+load64(inst_grp+ia_m*8)*32);}
                let ba_m=floor_b;if ib_m>=0 {ba_m=load64(grp_recs+load64(inst_grp+ib_m*8)*32);}
                let pa_s=floor_b;if ia_s>=0 {pa_s=load64(grp_recs+load64(inst_grp+ia_s*8)*32);}
                let ba_s=floor_b;if ib_s>=0 {ba_s=load64(grp_recs+load64(inst_grp+ib_s*8)*32);}
                let pm_pose=ca_identity();if ia_m>=0 {pm_pose=load64(cg_at(rows,ia_m)+24);}
                let ps_pose=ca_identity();if ia_s>=0 {ps_pose=load64(cg_at(rows,ia_s)+24);}
                let fm_w=ca_product(pm_pose,pc_pose_frame(pc_connector(data,j_get(mm,"a")),"position"));
                let fs_w=ca_product(ps_pose,pc_pose_frame(pc_connector(data,j_get(sm,"a")),"position"));
                // Local +Z of connector frame is column 2 of row-major fm_w / fs_w.
                let s1e6=f64_from_i64(1000000);
                let nax=gpu_f32_pack(f64_div(f64_from_i64(load64(fm_w+16)),s1e6));
                let nay=gpu_f32_pack(f64_div(f64_from_i64(load64(fm_w+40)),s1e6));
                let naz=gpu_f32_pack(f64_div(f64_from_i64(load64(fm_w+64)),s1e6));
                let nbx=gpu_f32_pack(f64_div(f64_from_i64(load64(fs_w+16)),s1e6));
                let nby=gpu_f32_pack(f64_div(f64_from_i64(load64(fs_w+40)),s1e6));
                let nbz=gpu_f32_pack(f64_div(f64_from_i64(load64(fs_w+64)),s1e6));
                let rat=puppy_phys_f32_from_num(j_get(cp,"ratio"),f64_from_i64(1));
                ph_gear_add_raw(w,ba_m,pa_m,ba_s,pa_s,nax,nay,naz,nbx,nby,nbz,rat,0);
            }
        }
        cp=load64(cp+24);
    }

    return sim;
}

fn puppy_phys_update_controls_with(sim,clip,data,t_ms) {
    let w=load64(sim);
    let n_joints=load64(sim+48);
    let joint_recs=load64(sim+56);

    // 1. Apply track commands at t_ms.
    let ji=0;
    let out_m=m_take(8);let out_p=m_take(8);let out_v=m_take(8);
    while ji<n_joints {
        let jrec=joint_recs+ji*64;
        let mid=load64(jrec);
        let pid_j=load64(jrec+8);
        let mcode=load64(jrec+16);
        let crole=load64(jrec+24);
        if crole==0 {
            let trk=puppy_phys_find_track(clip,mid);
            if trk && puppy_phys_eval_track(trk,t_ms,mcode,out_m,out_p,out_v) {
                ph_joint_set_motor_raw(w,pid_j,load64(out_m),load64(out_p),load64(out_v),load64(jrec+48),load64(jrec+40),0);
            }
        }
        ji=ji+1;
    }

    // 2. Solve four-bar linkages from live simulated input angles.
    let cp=pc_first(j_get(data,"couplings"));
    let any_fb=0;
    while cp {
        if m_eq(j_string(cp,"type"),"four_bar") {
            any_fb=1;
            let in_id=j_string(cp,"inputMateId");
            ji=0;
            while ji<n_joints {
                let jrec=joint_recs+ji*64;
                if m_eq(load64(jrec),in_id) {
                    let coord_rad=gpu_f32_unpack(ph_joint_coord_raw(w,load64(jrec+8)));
                    let deg_nm=f64_to_i64_round(f64_mul(puppy_phys_deg_from_rad_f64(coord_rad),f64_from_i64(1000000)));
                    puppy_couplings_set_deg_nm(data,in_id,deg_nm);
                }
                ji=ji+1;
            }
            puppy_couplings_solve_four_bar_one(data,cp,0);
        }
        cp=load64(cp+24);
    }
    if any_fb {
        ji=0;
        while ji<n_joints {
            let jrec=joint_recs+ji*64;
            if load64(jrec+24)==2 {
                let mid=load64(jrec);
                let deg_nm=puppy_couplings_get_deg_nm(data,mid);
                let rad=puppy_phys_rad_from_deg_f64(f64_div(f64_from_i64(deg_nm),f64_from_i64(1000000)));
                ph_joint_set_motor_raw(w,load64(jrec+8),2,gpu_f32_pack(rad),0,load64(jrec+48),gpu_f32_pack(f64_from_i64(35)),0);
            }
            ji=ji+1;
        }
    }
    return 1;
}

fn puppy_phys_update_controls(sim,t_ms) {
    return puppy_phys_update_controls_with(sim,load64(sim+64),load64(sim+72),t_ms);
}

fn puppy_phys_step_to_with(sim,clip,data,target_ms) {
    if !sim {return 0;}
    let w=load64(sim);
    let t_ms=load64(sim+88);
    let dt_ms=load64(sim+96);
    while t_ms<target_ms && !load64(w+192) {
        puppy_phys_update_controls_with(sim,clip,data,t_ms);
        if !ph_step(w) {return 0;}
        t_ms=t_ms+dt_ms;
    }
    store64(sim+88,t_ms);
    return !load64(w+192);
}

fn puppy_phys_step_to(sim,target_ms) {
    return puppy_phys_step_to_with(sim,load64(sim+64),load64(sim+72),target_ms);
}

fn puppy_phys_write_poses(sim,out_poses) {
    if !sim {return 0;}
    let w=load64(sim);
    let n_inst=load64(sim+16);
    let inst_recs=load64(sim+24);
    let n_groups=load64(sim+32);
    let grp_recs=load64(sim+40);
    let grp_poses=m_take(n_groups*8);
    let gi=0;
    while gi<n_groups {
        let bid=load64(grp_recs+gi*32);
        let b=ph_body(w,bid);
        let p=m_take(96);
        puppy_phys_body_to_pose(b,p);
        store64(grp_poses+gi*8,p);
        gi=gi+1;
    }
    let i=0;
    while i<n_inst {
        let irec=inst_recs+i*128;
        let gi2=load64(irec+24);
        let pose=ca_product(load64(grp_poses+gi2*8),irec+32);
        m_copy(out_poses+i*96,pose,96);
        i=i+1;
    }
    return 1;
}

fn puppy_phys_build_mesh(sim,project) {
    if !sim {return 0;}
    let w=load64(sim);
    let n_inst=load64(sim+16);
    let inst_recs=load64(sim+24);
    let n_groups=load64(sim+32);
    let grp_recs=load64(sim+40);
    let part_cache=load64(sim+104);
    let inst_scales=load64(sim+120);

    let grp_poses=m_take(n_groups*8);
    let gi=0;
    while gi<n_groups {
        let bid=load64(grp_recs+gi*32);
        let b=ph_body(w,bid);
        let p=m_take(96);
        puppy_phys_body_to_pose(b,p);
        store64(grp_poses+gi*8,p);
        gi=gi+1;
    }

    let bodies=cg_array();
    let i=0;
    while i<n_inst && !cg_error {
        let irec=inst_recs+i*128;
        let id=load64(irec);
        let name=load64(irec+8);if !m_len(name) {name=id;}
        let pid=load64(irec+16);
        let gi=load64(irec+24);
        let rel=irec+32;
        let pose=ca_product(load64(grp_poses+gi*8),rel);
        let entry=ca_find(part_cache,pid);
        let proto_bodies=load64(entry+8);
        let sc=inst_scales+i*24;
        let polygons=pc_place_scaled_bodies(proto_bodies,pose,sc);
        cad_part(bodies,polygons,id,name,"#82b38e");
        i=i+1;
    }
    return cg_tessellate(bodies);
}

fn puppy_phys_telemetry(sim) {
    if !sim {return 0;}
    let w=load64(sim);
    let out=j_object();
    j_add(out,"ok",j_new(5,load64(w+192)==0));
    cg_j_int(out,"steps",load64(w+176));
    cg_j_int(out,"timeMs",load64(sim+88));
    cg_j_int(out,"fault",load64(w+192));
    cg_j_int(out,"contacts",load64(w+24));

    let n_inst=load64(sim+16);
    let inst_recs=load64(sim+24);
    let grp_recs=load64(sim+40);
    let b_arr=j_array();
    let i=0;
    while i<n_inst {
        let irec=inst_recs+i*128;
        let gi=load64(irec+24);
        let bid=load64(grp_recs+gi*32);
        let b=ph_body(w,bid);
        let pose=m_take(96);
        puppy_phys_body_to_pose(b,pose);
        let wp=ca_product(pose,irec+32);
        let o=j_object();
        cg_j_text(o,"id",load64(irec));
        let nm=load64(irec+8);if m_len(nm) {cg_j_text(o,"name",nm);}
        j_add(o,"posMm",pc_pose_json(load64(wp+72),load64(wp+80),load64(wp+88)));
        j_add(o,"velMmPerSec",pc_pose_json(puppy_phys_nm_from_f32(load64(b+64)),puppy_phys_nm_from_f32(load64(b+72)),puppy_phys_nm_from_f32(load64(b+80))));
        j_add(o,"omegaRadPerSec",pc_pose_json(
            f64_to_i64_round(f64_mul(gpu_f32_unpack(load64(b+88)),f64_from_i64(1000000))),
            f64_to_i64_round(f64_mul(gpu_f32_unpack(load64(b+96)),f64_from_i64(1000000))),
            f64_to_i64_round(f64_mul(gpu_f32_unpack(load64(b+104)),f64_from_i64(1000000)))));
        j_add(b_arr,0,o);
        i=i+1;
    }
    j_add(out,"instances",b_arr);

    let n_joints=load64(sim+48);
    let joint_recs=load64(sim+56);
    let j_arr=j_array();
    let ji=0;
    while ji<n_joints {
        let jrec=joint_recs+ji*64;
        let pid_j=load64(jrec+8);
        let mcode=load64(jrec+16);
        let coord=gpu_f32_unpack(ph_joint_coord_raw(w,pid_j));
        let o=j_object();
        let mid_s=load64(jrec);
        cg_j_text(o,"mateId",m_slice(mid_s,m_len(mid_s)));
        if mcode==0 || mcode==2 {
            j_add(o,"angleDeg",cg_json_number(f64_to_i64_round(f64_mul(puppy_phys_deg_from_rad_f64(coord),f64_from_i64(1000000)))));
        }else {
            j_add(o,"distanceMm",cg_json_number(f64_to_i64_round(f64_mul(coord,f64_from_i64(1000000000)))));
        }
        j_add(j_arr,0,o);
        ji=ji+1;
    }
    j_add(out,"joints",j_arr);
    return out;
}

fn puppy_phys_close(sim) {
    if !sim {return 1;}
    let w=load64(sim);let w_bytes=load64(sim+8);
    let inst_recs=load64(sim+24);let n_inst=load64(sim+16);
    let grp_recs=load64(sim+40);let n_groups=load64(sim+32);
    let joint_recs=load64(sim+56);let n_joints=load64(sim+48);
    let inst_scales=load64(sim+120);
    let str_buf=load64(sim+128);
    if w {syscall(11,w,w_bytes,0,0,0,0);}
    if inst_recs {syscall(11,inst_recs,n_inst*128,0,0,0,0);}
    if grp_recs {syscall(11,grp_recs,n_groups*32,0,0,0,0);}
    if joint_recs {syscall(11,joint_recs,(n_joints+1)*64,0,0,0,0);}
    if inst_scales {syscall(11,inst_scales,n_inst*24,0,0,0,0);}
    if str_buf {syscall(11,str_buf,16384,0,0,0,0);}
    syscall(11,sim,144,0,0,0,0);
    return 1;
}
