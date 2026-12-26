// Pure-Flexscript 3D cable autorouter & port snapper for mechanical.connections (kind: "cable").
// Zero globals: all search grids, heaps, and temporary paths are allocated on demand and freed.
// Reuses puppy_col_nearest_surface, puppy_mrc_point_in_body, puppy_cable_eval_curve, and
// puppy_mrc_check_flex_cable_bvh so routes match exact viewport curves and MRC collision checks.

fn puppy_croute_f_abs(x) {
    let z=f64_from_i64(0);
    if f64_lt(x,z) {return f64_sub(z,x);}
    return x;
}

fn puppy_croute_f_min(a,b) {
    if f64_lt(a,b) {return a;}
    return b;
}

fn puppy_croute_f_max(a,b) {
    if f64_lt(a,b) {return b;}
    return a;
}

fn puppy_croute_f_clamp(x,lo,hi) {
    if f64_lt(x,lo) {return lo;}
    if f64_lt(hi,x) {return hi;}
    return x;
}

fn puppy_croute_nm_to_f3(pt_nm,out_f3) {
    let inv=f64_div(f64_from_i64(1),f64_from_i64(1000000));
    store64(out_f3,f64_mul(f64_from_i64(load64(pt_nm)),inv));
    store64(out_f3+8,f64_mul(f64_from_i64(load64(pt_nm+8)),inv));
    store64(out_f3+16,f64_mul(f64_from_i64(load64(pt_nm+16)),inv));
    return 1;
}

fn puppy_croute_f3_to_nm(pt_f3,out_nm) {
    let mil=f64_from_i64(1000000);
    store64(out_nm,f64_to_i64_round(f64_mul(load64(pt_f3),mil)));
    store64(out_nm+8,f64_to_i64_round(f64_mul(load64(pt_f3+8),mil)));
    store64(out_nm+16,f64_to_i64_round(f64_mul(load64(pt_f3+16),mil)));
    return 1;
}

fn puppy_croute_set_json_vec(obj,key,vec_nm) {
    let vo=j_object();
    j_add(vo,"x",cg_json_number(load64(vec_nm)));
    j_add(vo,"y",cg_json_number(load64(vec_nm+8)));
    j_add(vo,"z",cg_json_number(load64(vec_nm+16)));
    cg_j_set(obj,key,vo);
    return 1;
}

fn puppy_croute_ortho_u(axis_f3,out_u_f3) {
    let up=m_take(24);
    let az=puppy_croute_f_abs(load64(axis_f3+16));
    if f64_lt(f64_div(f64_from_i64(9),f64_from_i64(10)),az) {
        store64(up,f64_from_i64(1));store64(up+8,f64_from_i64(0));store64(up+16,f64_from_i64(0));
    }else {
        store64(up,f64_from_i64(0));store64(up+8,f64_from_i64(0));store64(up+16,f64_from_i64(1));
    }
    puppy_cables_cross_f3(out_u_f3,up,axis_f3);
    if !puppy_cables_norm_f3(out_u_f3) {
        store64(out_u_f3,f64_from_i64(1));
        store64(out_u_f3+8,f64_from_i64(0));
        store64(out_u_f3+16,f64_from_i64(0));
    }
    return 1;
}

fn puppy_croute_outward_normal(body,surf_f3,norm_f3) {
    let zero=f64_from_i64(0);
    let mil=f64_from_i64(1000000);
    let step=f64_div(f64_from_i64(45),f64_from_i64(100)); // 0.45 mm
    let sx=load64(surf_f3);let sy=load64(surf_f3+8);let sz=load64(surf_f3+16);
    if puppy_cables_norm_f3(norm_f3) {
        let px=f64_to_i64_round(f64_mul(f64_add(sx,f64_mul(step,load64(norm_f3))),mil));
        let py=f64_to_i64_round(f64_mul(f64_add(sy,f64_mul(step,load64(norm_f3+8))),mil));
        let pz=f64_to_i64_round(f64_mul(f64_add(sz,f64_mul(step,load64(norm_f3+16))),mil));
        if !puppy_mrc_point_in_body(body,px,py,pz) {return 1;}
        let nx=f64_sub(zero,load64(norm_f3));
        let ny=f64_sub(zero,load64(norm_f3+8));
        let nz=f64_sub(zero,load64(norm_f3+16));
        px=f64_to_i64_round(f64_mul(f64_add(sx,f64_mul(step,nx)),mil));
        py=f64_to_i64_round(f64_mul(f64_add(sy,f64_mul(step,ny)),mil));
        pz=f64_to_i64_round(f64_mul(f64_add(sz,f64_mul(step,nz)),mil));
        if !puppy_mrc_point_in_body(body,px,py,pz) {
            store64(norm_f3,nx);store64(norm_f3+8,ny);store64(norm_f3+16,nz);
            return 1;
        }
    }
    // Degenerate thin crease fallback: probe 6 cardinal axes at 1.0 mm
    let dmm=f64_from_i64(1);
    let ci=0;
    while ci<6 {
        let vx=zero;let vy=zero;let vz=zero;
        let sg=f64_from_i64(1);if (ci&1)!=0 {sg=f64_from_i64(-1);}
        let ax=ci/2;
        if ax==0 {vx=sg;}else if ax==1 {vy=sg;}else {vz=sg;}
        let px=f64_to_i64_round(f64_mul(f64_add(sx,f64_mul(dmm,vx)),mil));
        let py=f64_to_i64_round(f64_mul(f64_add(sy,f64_mul(dmm,vy)),mil));
        let pz=f64_to_i64_round(f64_mul(f64_add(sz,f64_mul(dmm,vz)),mil));
        if !puppy_mrc_point_in_body(body,px,py,pz) {
            store64(norm_f3,vx);store64(norm_f3+8,vy);store64(norm_f3+16,vz);
            return 1;
        }
        ci=ci+1;
    }
    return 0;
}

fn puppy_croute_body_exempt(body,cid,pida,pidb,skip_a,skip_b) {
    if !load64(body+56) {return 1;}
    let bid=load64(body);
    if m_len(cid) && m_eq(bid,cid) {return 1;}
    if m_len(pida) && m_eq(bid,pida) {return 1;}
    if m_len(pidb) && m_eq(bid,pidb) {return 1;}
    if m_len(skip_a) && m_eq(bid,skip_a) {return 1;}
    if m_len(skip_b) && m_eq(bid,skip_b) {return 1;}
    return 0;
}

fn puppy_croute_filter_bodies(bodies,bmin_nm,bmax_nm,pad_nm,cid,pida,pidb,skip_a,skip_b) {
    let out=cg_array();
    let x0=load64(bmin_nm)-pad_nm;let y0=load64(bmin_nm+8)-pad_nm;let z0=load64(bmin_nm+16)-pad_nm;
    let x1=load64(bmax_nm)+pad_nm;let y1=load64(bmax_nm+8)+pad_nm;let z1=load64(bmax_nm+16)+pad_nm;
    let i=0;let n=cg_count(bodies);
    while i<n {
        let bb=cg_at(bodies,i);
        if !puppy_croute_body_exempt(bb,cid,pida,pidb,skip_a,skip_b) {
            if !(load64(bb+88)<x0 || load64(bb+64)>x1
                || load64(bb+96)<y0 || load64(bb+72)>y1
                || load64(bb+104)<z0 || load64(bb+80)>z1) {
                cg_push(out,bb);
            }
        }
        i=i+1;
    }
    return out;
}

// Returns 1 if clear, 0 if blocked. Writes min surface distance (f64 mm) into out_dist_ptr if non-null.
fn puppy_croute_pt_clearance(p_f3,pad_mm,act_bodies,out_dist_ptr,out_hit_body_ptr) {
    let mil=f64_from_i64(1000000);
    let px=load64(p_f3);let py=load64(p_f3+8);let pz=load64(p_f3+16);
    let px_nm=f64_to_i64_round(f64_mul(px,mil));
    let py_nm=f64_to_i64_round(f64_mul(py,mil));
    let pz_nm=f64_to_i64_round(f64_mul(pz,mil));
    let pad_nm=f64_to_i64_round(f64_mul(pad_mm,mil));
    let probe_mm=pad_mm;
    let best_d=f64_from_i64(999);
    if out_dist_ptr {probe_mm=f64_add(pad_mm,f64_from_i64(4));}
    let q=m_take(24);
    let i=0;let n=cg_count(act_bodies);
    while i<n {
        let bb=cg_at(act_bodies,i);
        if px_nm>=load64(bb+64)-pad_nm && px_nm<=load64(bb+88)+pad_nm
            && py_nm>=load64(bb+72)-pad_nm && py_nm<=load64(bb+96)+pad_nm
            && pz_nm>=load64(bb+80)-pad_nm && pz_nm<=load64(bb+104)+pad_nm {
            if puppy_mrc_point_in_body(bb,px_nm,py_nm,pz_nm) {
                if out_hit_body_ptr {store64(out_hit_body_ptr,bb);}
                if out_dist_ptr {store64(out_dist_ptr,f64_from_i64(0));}
                return 0;
            }
            let found=puppy_col_nearest_surface(px,py,pz,load64(bb+16),load64(bb+32),load64(bb+48),probe_mm,q,0);
            if found {
                let d=puppy_cables_dist_f3(p_f3,q);
                if f64_lt(d,pad_mm) {
                    if out_hit_body_ptr {store64(out_hit_body_ptr,bb);}
                    if out_dist_ptr {store64(out_dist_ptr,d);}
                    return 0;
                }
                if f64_lt(d,best_d) {best_d=d;}
            }
        }
        i=i+1;
    }
    if out_dist_ptr {store64(out_dist_ptr,best_d);}
    if out_hit_body_ptr {store64(out_hit_body_ptr,0);}
    return 1;
}

fn puppy_croute_seg_clear(p0_f3,p1_f3,pad_mm,act_bodies) {
    let d=puppy_cables_dist_f3(p0_f3,p1_f3);
    let step_mm=puppy_croute_f_max(f64_from_i64(2),pad_mm);
    let steps=f64_to_i64_round(f64_div(d,step_mm))+1;
    if steps<4 {steps=4;}
    if steps>64 {steps=64;}
    let fsteps=f64_from_i64(steps);
    let s=m_take(24);
    let i=0;
    while i<=steps {
        let t=f64_div(f64_from_i64(i),fsteps);
        let k=0;
        while k<3 {
            let a=load64(p0_f3+k*8);let b=load64(p1_f3+k*8);
            store64(s+k*8,f64_add(a,f64_mul(t,f64_sub(b,a))));
            k=k+1;
        }
        if !puppy_croute_pt_clearance(s,pad_mm,act_bodies,0,0) {return 0;}
        i=i+1;
    }
    return 1;
}

// Push a point outward until clear of active bodies by pad_mm (up to 4 passes).
fn puppy_croute_push_pt(p_f3,pad_mm,act_bodies) {
    let mil=f64_from_i64(1000000);
    let target=f64_add(pad_mm,f64_div(f64_from_i64(6),f64_from_i64(10)));
    let probe_max=f64_from_i64(50);
    let q=m_take(24);let nrm=m_take(24);
    let pass=0;
    while pass<4 {
        let px=load64(p_f3);let py=load64(p_f3+8);let pz=load64(p_f3+16);
        let px_nm=f64_to_i64_round(f64_mul(px,mil));
        let py_nm=f64_to_i64_round(f64_mul(py,mil));
        let pz_nm=f64_to_i64_round(f64_mul(pz,mil));
        let pad_nm=f64_to_i64_round(f64_mul(target,mil));
        let moved=0;
        let i=0;let n=cg_count(act_bodies);
        while i<n {
            let bb=cg_at(act_bodies,i);
            if px_nm>=load64(bb+64)-pad_nm && px_nm<=load64(bb+88)+pad_nm
                && py_nm>=load64(bb+72)-pad_nm && py_nm<=load64(bb+96)+pad_nm
                && pz_nm>=load64(bb+80)-pad_nm && pz_nm<=load64(bb+104)+pad_nm {
                let inside=puppy_mrc_point_in_body(bb,px_nm,py_nm,pz_nm);
                let found=puppy_col_nearest_surface(px,py,pz,load64(bb+16),load64(bb+32),load64(bb+48),probe_max,q,nrm);
                if found {
                    let dist=puppy_cables_dist_f3(p_f3,q);
                    if inside || f64_lt(dist,pad_mm) {
                        puppy_croute_outward_normal(bb,q,nrm);
                        let k=0;
                        while k<3 {
                            store64(p_f3+k*8,f64_add(load64(q+k*8),f64_mul(target,load64(nrm+k*8))));
                            k=k+1;
                        }
                        px=load64(p_f3);py=load64(p_f3+8);pz=load64(p_f3+16);
                        px_nm=f64_to_i64_round(f64_mul(px,mil));
                        py_nm=f64_to_i64_round(f64_mul(py,mil));
                        pz_nm=f64_to_i64_round(f64_mul(pz,mil));
                        moved=1;
                    }
                }
            }
            i=i+1;
        }
        if !moved {return 1;}
        pass=pass+1;
    }
    return puppy_croute_pt_clearance(p_f3,pad_mm,act_bodies,0,0);
}

fn puppy_croute_port_eval(c,inst,iface,pose,bodies,rules,out_warns_ptr) {
    let tmp_issues=j_array();
    let warn_p=m_take(8);store64(warn_p,0);
    let errs=puppy_mrc_check_cable_port_geom(c,inst,iface,pose,bodies,rules,"check",j_string(inst,"id"),"",warn_p,tmp_issues);
    if out_warns_ptr {store64(out_warns_ptr,load64(warn_p));}
    return errs;
}

fn puppy_croute_port_needs_snap(c,inst,iface,pose,bodies,rules,include_warns) {
    let warn_p=m_take(8);store64(warn_p,0);
    let errs=puppy_croute_port_eval(c,inst,iface,pose,bodies,rules,warn_p);
    if include_warns {return errs>0 || load64(warn_p)>0;}
    return errs>0;
}

fn puppy_croute_write_port_world(iface,inv_pose,q_f3,nrm_f3) {
    let mil=f64_from_i64(1000000);
    let u_w=m_take(24);
    puppy_croute_ortho_u(nrm_f3,u_w);
    let q_nm=m_take(24);let n_nm=m_take(24);let u_nm=m_take(24);
    puppy_croute_f3_to_nm(q_f3,q_nm);
    store64(n_nm,f64_to_i64_round(f64_mul(load64(nrm_f3),mil)));
    store64(n_nm+8,f64_to_i64_round(f64_mul(load64(nrm_f3+8),mil)));
    store64(n_nm+16,f64_to_i64_round(f64_mul(load64(nrm_f3+16),mil)));
    store64(u_nm,f64_to_i64_round(f64_mul(load64(u_w),mil)));
    store64(u_nm+8,f64_to_i64_round(f64_mul(load64(u_w+8),mil)));
    store64(u_nm+16,f64_to_i64_round(f64_mul(load64(u_w+16),mil)));
    let loc_o=puppy_mrc_world_pt(inv_pose,load64(q_nm),load64(q_nm+8),load64(q_nm+16));
    let loc_a=puppy_mrc_world_dir(inv_pose,load64(n_nm),load64(n_nm+8),load64(n_nm+16));
    let loc_u=puppy_mrc_world_dir(inv_pose,load64(u_nm),load64(u_nm+8),load64(u_nm+16));
    puppy_croute_set_json_vec(iface,"origin",loc_o);
    puppy_croute_set_json_vec(iface,"axis",loc_a);
    puppy_croute_set_json_vec(iface,"uAxis",loc_u);
    return 1;
}

// Returns 0 if far exit stub blocked, 1 if far stub clears rad_mm only, 2 if full near/mid/far stub clears with margin.
fn puppy_croute_port_stub_clear(cq,cn,rad_mm,nb_bodies) {
    let p=m_take(24);
    let far_d=f64_add(rad_mm,f64_div(f64_from_i64(25),f64_from_i64(10)));
    let near_d=f64_div(f64_from_i64(75),f64_from_i64(100));
    let mid_d=f64_div(f64_from_i64(175),f64_from_i64(100));
    let r_nm_pad=f64_add(rad_mm,f64_div(f64_from_i64(25),f64_from_i64(100)));
    let r_far_pad=f64_add(rad_mm,f64_div(f64_from_i64(5),f64_from_i64(10)));
    let k=0;while k<3 {store64(p+k*8,f64_add(load64(cq+k*8),f64_mul(far_d,load64(cn+k*8))));k=k+1;}
    if !puppy_croute_pt_clearance(p,rad_mm,nb_bodies,0,0) {return 0;}
    if !puppy_croute_pt_clearance(p,r_far_pad,nb_bodies,0,0) {return 1;}
    k=0;while k<3 {store64(p+k*8,f64_add(load64(cq+k*8),f64_mul(near_d,load64(cn+k*8))));k=k+1;}
    if !puppy_croute_pt_clearance(p,r_nm_pad,nb_bodies,0,0) {return 1;}
    k=0;while k<3 {store64(p+k*8,f64_add(load64(cq+k*8),f64_mul(mid_d,load64(cn+k*8))));k=k+1;}
    if !puppy_croute_pt_clearance(p,r_nm_pad,nb_bodies,0,0) {return 1;}
    return 2;
}

fn puppy_croute_port_align(cq,cn,other_p_f) {
    if !other_p_f {return f64_from_i64(1);}
    let v=m_take(24);
    let k=0;while k<3 {store64(v+k*8,f64_sub(load64(other_p_f+k*8),load64(cq+k*8)));k=k+1;}
    if !puppy_cables_norm_f3(v) {return f64_from_i64(1);}
    return puppy_cables_dot_f3(cn,v);
}

fn puppy_croute_port_score_dist(cq,cn,orig_p_f,other_p_f) {
    let base_d=puppy_cables_dist_f3(cq,orig_p_f);
    if !other_p_f {return base_d;}
    let align=puppy_croute_port_align(cq,cn,other_p_f);
    let pen=f64_mul(f64_sub(f64_from_i64(1),align),f64_from_i64(18));
    return f64_add(base_d,pen);
}

fn puppy_croute_snap_port(c,inst,iface,pose,body,bodies,rules,rad_mm,snap_all,other_p_f) {
    if !c || !inst || !iface || !pose || !body {return 0;}
    let orig_wp=m_take(8);store64(orig_wp,0);
    let orig_errs=puppy_croute_port_eval(c,inst,iface,pose,bodies,rules,orig_wp);
    let orig_warns=load64(orig_wp);
    if orig_errs==0 && (!snap_all || orig_warns==0) {return 0;}

    let orig_o_nm=m_take(24);let orig_a_nm=m_take(24);let orig_u_nm=m_take(24);
    let jo=j_get(iface,"origin");let ja=j_get(iface,"axis");let ju=j_get(iface,"uAxis");
    store64(orig_o_nm,cg_number(j_get(jo,"x")));store64(orig_o_nm+8,cg_number(j_get(jo,"y")));store64(orig_o_nm+16,cg_number(j_get(jo,"z")));
    store64(orig_a_nm,cg_number(j_get(ja,"x")));store64(orig_a_nm+8,cg_number(j_get(ja,"y")));store64(orig_a_nm+16,cg_number(j_get(ja,"z")));
    let has_u=0;
    if ju {
        has_u=1;
        store64(orig_u_nm,cg_number(j_get(ju,"x")));store64(orig_u_nm+8,cg_number(j_get(ju,"y")));store64(orig_u_nm+16,cg_number(j_get(ju,"z")));
    }
    cg_error=0;

    let oa=puppy_mrc_world_pt(pose,load64(orig_o_nm),load64(orig_o_nm+8),load64(orig_o_nm+16));
    let orig_p_f=m_take(24);
    puppy_croute_nm_to_f3(oa,orig_p_f);

    let iid=j_string(inst,"id");
    let cid=j_string(c,"cableInstanceId");
    let pida=j_string(c,"plugInstanceAId");
    let pidb=j_string(c,"plugInstanceBId");
    let nb_bodies=puppy_croute_filter_bodies(bodies,body+64,body+88,15000000,cid,pida,pidb,iid,"");
    let inv=ca_inverse(pose);
    let cq=m_take(24);let cn=m_take(24);let cwp=m_take(8);
    let best_q=m_take(24);let best_n=m_take(24);
    let best_found=0;let best_errs=999999;let best_warns=999999;let best_clear=-1;let best_dist=f64_from_i64(1000000000);

    // Candidate 0: nearest point on owner surface.
    let c0_clean=0;
    if puppy_col_nearest_surface(load64(orig_p_f),load64(orig_p_f+8),load64(orig_p_f+16),load64(body+16),load64(body+32),load64(body+48),f64_from_i64(60),cq,cn) {
        if puppy_croute_outward_normal(body,cq,cn) {
            puppy_croute_write_port_world(iface,inv,cq,cn);
            store64(cwp,0);
            let ce=puppy_croute_port_eval(c,inst,iface,pose,bodies,rules,cwp);
            let cw=load64(cwp);
            let cclear=puppy_croute_port_stub_clear(cq,cn,rad_mm,nb_bodies);
            let cdist=puppy_croute_port_score_dist(cq,cn,orig_p_f,other_p_f);
            let face_ok=1;
            if other_p_f && f64_lt(puppy_croute_port_align(cq,cn,other_p_f),f64_div(f64_from_i64(-15),f64_from_i64(100))) {face_ok=0;}
            best_found=1;best_errs=ce;best_warns=cw;best_clear=cclear;best_dist=cdist;
            m_copy(best_q,cq,24);m_copy(best_n,cn,24);
            if ce==0 && cclear==2 && face_ok {c0_clean=1;}
        }
    }

    if !c0_clean {
        let inv_mil=f64_div(f64_from_i64(1),f64_from_i64(1000000));
        let half=f64_div(f64_from_i64(1),f64_from_i64(2));
        let bc=m_take(24);let bh=m_take(24);let seed=m_take(24);
        let max_bh=f64_from_i64(0);
        let k=0;
        while k<3 {
            let lo=f64_mul(f64_from_i64(load64(body+64+k*8)),inv_mil);
            let hi=f64_mul(f64_from_i64(load64(body+88+k*8)),inv_mil);
            store64(bc+k*8,f64_mul(half,f64_add(lo,hi)));
            let hk=f64_mul(half,f64_sub(hi,lo));
            store64(bh+k*8,hk);
            if f64_lt(max_bh,hk) {max_bh=hk;}
            k=k+1;
        }
        let probe_r=f64_add(f64_mul(max_bh,f64_from_i64(2)),f64_from_i64(50));
        let ext=f64_from_i64(15);

        // Probe 26 exterior directions around the owner AABB.
        let dz=-1;
        while dz<=1 {
            let dy=-1;
            while dy<=1 {
                let dx=-1;
                while dx<=1 {
                    if dx!=0 || dy!=0 || dz!=0 {
                        store64(seed,f64_add(load64(bc),f64_mul(f64_from_i64(dx),f64_add(load64(bh),ext))));
                        store64(seed+8,f64_add(load64(bc+8),f64_mul(f64_from_i64(dy),f64_add(load64(bh+8),ext))));
                        store64(seed+16,f64_add(load64(bc+16),f64_mul(f64_from_i64(dz),f64_add(load64(bh+16),ext))));
                        if puppy_col_nearest_surface(load64(seed),load64(seed+8),load64(seed+16),load64(body+16),load64(body+32),load64(body+48),probe_r,cq,cn) {
                            if puppy_croute_outward_normal(body,cq,cn) {
                                puppy_croute_write_port_world(iface,inv,cq,cn);
                                store64(cwp,0);
                                let ce=puppy_croute_port_eval(c,inst,iface,pose,bodies,rules,cwp);
                                let cw=load64(cwp);
                                let cclear=puppy_croute_port_stub_clear(cq,cn,rad_mm,nb_bodies);
                                let cdist=puppy_croute_port_score_dist(cq,cn,orig_p_f,other_p_f);
                                let better=0;
                                if !best_found {better=1;}
                                else if ce<best_errs {better=1;}
                                else if ce==best_errs {
                                    if snap_all && cw<best_warns {better=1;}
                                    else if !snap_all || cw==best_warns {
                                        if cclear>best_clear {better=1;}
                                        else if cclear==best_clear && f64_lt(cdist,best_dist) {better=1;}
                                    }
                                }
                                if better {
                                    best_found=1;best_errs=ce;best_warns=cw;best_clear=cclear;best_dist=cdist;
                                    m_copy(best_q,cq,24);m_copy(best_n,cn,24);
                                }
                            }
                        }
                    }
                    dx=dx+1;
                }
                dy=dy+1;
            }
            dz=dz+1;
        }

        // Probe 12 cardinal offsets around the original port origin.
        let ri=0;
        while ri<2 {
            let rmm=f64_from_i64(18);if ri==1 {rmm=f64_from_i64(35);}
            let ci=0;
            while ci<6 {
                let sgn=f64_from_i64(1);if (ci&1)!=0 {sgn=f64_from_i64(-1);}
                let ax=ci/2;
                m_copy(seed,orig_p_f,24);
                store64(seed+ax*8,f64_add(load64(seed+ax*8),f64_mul(sgn,rmm)));
                if puppy_col_nearest_surface(load64(seed),load64(seed+8),load64(seed+16),load64(body+16),load64(body+32),load64(body+48),probe_r,cq,cn) {
                    if puppy_croute_outward_normal(body,cq,cn) {
                        puppy_croute_write_port_world(iface,inv,cq,cn);
                        store64(cwp,0);
                        let ce=puppy_croute_port_eval(c,inst,iface,pose,bodies,rules,cwp);
                        let cw=load64(cwp);
                        let cclear=puppy_croute_port_stub_clear(cq,cn,rad_mm,nb_bodies);
                        let cdist=puppy_croute_port_score_dist(cq,cn,orig_p_f,other_p_f);
                        let better=0;
                        if !best_found {better=1;}
                        else if ce<best_errs {better=1;}
                        else if ce==best_errs {
                            if snap_all && cw<best_warns {better=1;}
                            else if !snap_all || cw==best_warns {
                                if cclear>best_clear {better=1;}
                                else if cclear==best_clear && f64_lt(cdist,best_dist) {better=1;}
                            }
                        }
                        if better {
                            best_found=1;best_errs=ce;best_warns=cw;best_clear=cclear;best_dist=cdist;
                            m_copy(best_q,cq,24);m_copy(best_n,cn,24);
                        }
                    }
                }
                ci=ci+1;
            }
            ri=ri+1;
        }
    }

    if best_found && (best_errs<orig_errs || (best_errs==orig_errs && snap_all && best_warns<orig_warns)) {
        puppy_croute_write_port_world(iface,inv,best_q,best_n);
        return 1;
    }
    puppy_croute_set_json_vec(iface,"origin",orig_o_nm);
    puppy_croute_set_json_vec(iface,"axis",orig_a_nm);
    if has_u {puppy_croute_set_json_vec(iface,"uAxis",orig_u_nm);}
    else {puppy_j_remove(iface,"uAxis");}
    return 0;
}

fn puppy_croute_heap_push(heap_idx,heap_f,sz_ptr,cell,fval) {
    let i=load64(sz_ptr);
    store64(heap_idx+i*8,cell);
    store64(heap_f+i*8,fval);
    store64(sz_ptr,i+1);
    while i>0 {
        let p=(i-1)/2;
        if f64_lt(load64(heap_f+i*8),load64(heap_f+p*8)) {
            let ti=load64(heap_idx+p*8);let tf=load64(heap_f+p*8);
            store64(heap_idx+p*8,load64(heap_idx+i*8));store64(heap_f+p*8,load64(heap_f+i*8));
            store64(heap_idx+i*8,ti);store64(heap_f+i*8,tf);
            i=p;
        }else {
            i=0;
        }
    }
    return 1;
}

fn puppy_croute_heap_pop(heap_idx,heap_f,sz_ptr) {
    let n=load64(sz_ptr);
    if n<=0 {return -1;}
    let top=load64(heap_idx);
    n=n-1;store64(sz_ptr,n);
    if n>0 {
        store64(heap_idx,load64(heap_idx+n*8));
        store64(heap_f,load64(heap_f+n*8));
        let i=0;let going=1;
        while going {
            let l=i*2+1;let r=l+1;let best=i;
            if l<n && f64_lt(load64(heap_f+l*8),load64(heap_f+best*8)) {best=l;}
            if r<n && f64_lt(load64(heap_f+r*8),load64(heap_f+best*8)) {best=r;}
            if best!=i {
                let ti=load64(heap_idx+best*8);let tf=load64(heap_f+best*8);
                store64(heap_idx+best*8,load64(heap_idx+i*8));store64(heap_f+best*8,load64(heap_f+i*8));
                store64(heap_idx+i*8,ti);store64(heap_f+i*8,tf);
                i=best;
            }else {
                going=0;
            }
        }
    }
    return top;
}

fn puppy_croute_cell_center(ix,iy,iz,bmin_f3,cell_mm,out_f3) {
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));
    store64(out_f3,f64_add(load64(bmin_f3),f64_mul(f64_add(f64_from_i64(ix),half),cell_mm)));
    store64(out_f3+8,f64_add(load64(bmin_f3+8),f64_mul(f64_add(f64_from_i64(iy),half),cell_mm)));
    store64(out_f3+16,f64_add(load64(bmin_f3+16),f64_mul(f64_add(f64_from_i64(iz),half),cell_mm)));
    return 1;
}

fn puppy_croute_coord_to_idx(val,lo,n_max,cell_mm) {
    let idx=f64_to_i64_round(f64_div(f64_sub(val,lo),cell_mm));
    if idx<0 {idx=0;}
    if idx>=n_max {idx=n_max-1;}
    return idx;
}

// Lazy-voxelized 26-connected 3D A*. Writes up to max_pts world points (f64 mm) into out_pts and returns count.
fn puppy_croute_astar(s0_f3,s1_f3,pad_mm,bodies,cid,pida,pidb,anchor_surface,max_off_mm,out_pts,max_pts) {
    let dist=puppy_cables_dist_f3(s0_f3,s1_f3);
    let margin=puppy_croute_f_max(f64_from_i64(35),f64_mul(dist,f64_div(f64_from_i64(35),f64_from_i64(100))));
    let mil=f64_from_i64(1000000);
    let inv_mil=f64_div(f64_from_i64(1),mil);
    let min_x=f64_sub(puppy_croute_f_min(load64(s0_f3),load64(s1_f3)),margin);
    let min_y=f64_sub(puppy_croute_f_min(load64(s0_f3+8),load64(s1_f3+8)),margin);
    let min_z=f64_sub(puppy_croute_f_min(load64(s0_f3+16),load64(s1_f3+16)),margin);
    let max_x=f64_add(puppy_croute_f_max(load64(s0_f3),load64(s1_f3)),margin);
    let max_y=f64_add(puppy_croute_f_max(load64(s0_f3+8),load64(s1_f3+8)),margin);
    let max_z=f64_add(puppy_croute_f_max(load64(s0_f3+16),load64(s1_f3+16)),margin);

    let bmin_nm=m_take(24);let bmax_nm=m_take(24);
    store64(bmin_nm,f64_to_i64_round(f64_mul(min_x,mil)));
    store64(bmin_nm+8,f64_to_i64_round(f64_mul(min_y,mil)));
    store64(bmin_nm+16,f64_to_i64_round(f64_mul(min_z,mil)));
    store64(bmax_nm,f64_to_i64_round(f64_mul(max_x,mil)));
    store64(bmax_nm+8,f64_to_i64_round(f64_mul(max_y,mil)));
    store64(bmax_nm+16,f64_to_i64_round(f64_mul(max_z,mil)));
    let pad_nm=f64_to_i64_round(f64_mul(pad_mm,mil));
    let act_bodies=puppy_croute_filter_bodies(bodies,bmin_nm,bmax_nm,pad_nm+2000000,cid,pida,pidb,"","");

    // Ensure voxel size keeps total grid <= 16384 and axes <= 24.
    let sx=f64_sub(max_x,min_x);let sy=f64_sub(max_y,min_y);let sz=f64_sub(max_z,min_z);
    let max_span=puppy_croute_f_max(sx,puppy_croute_f_max(sy,sz));
    let cell_mm=puppy_croute_f_max(f64_from_i64(3),f64_div(max_span,f64_from_i64(22)));
    let nx=f64_to_i64_round(f64_div(sx,cell_mm))+1;
    let ny=f64_to_i64_round(f64_div(sy,cell_mm))+1;
    let nz=f64_to_i64_round(f64_div(sz,cell_mm))+1;
    if nx<3 {nx=3;}if ny<3 {ny=3;}if nz<3 {nz=3;}
    while nx*ny*nz>16384 || nx>24 || ny>24 || nz>24 {
        cell_mm=f64_mul(cell_mm,f64_div(f64_from_i64(115),f64_from_i64(100)));
        nx=f64_to_i64_round(f64_div(sx,cell_mm))+1;
        ny=f64_to_i64_round(f64_div(sy,cell_mm))+1;
        nz=f64_to_i64_round(f64_div(sz,cell_mm))+1;
        if nx<3 {nx=3;}if ny<3 {ny=3;}if nz<3 {nz=3;}
    }

    let bmin_f3=m_take(24);
    store64(bmin_f3,min_x);store64(bmin_f3+8,min_y);store64(bmin_f3+16,min_z);
    let nc=nx*ny*nz;
    let occ=alloc(nc);
    let closed=alloc(nc);
    let g_cost=alloc(nc*8);
    let parent=alloc(nc*8);
    let heap_idx=alloc(nc*8);
    let heap_f=alloc(nc*8);
    if occ<=0 || closed<=0 || g_cost<=0 || parent<=0 || heap_idx<=0 || heap_f<=0 {
        if occ>0 {syscall(11,occ,nc,0,0,0,0);}
        if closed>0 {syscall(11,closed,nc,0,0,0,0);}
        if g_cost>0 {syscall(11,g_cost,nc*8,0,0,0,0);}
        if parent>0 {syscall(11,parent,nc*8,0,0,0,0);}
        if heap_idx>0 {syscall(11,heap_idx,nc*8,0,0,0,0);}
        if heap_f>0 {syscall(11,heap_f,nc*8,0,0,0,0);}
        return 0;
    }
    gui__zero(occ,nc);
    gui__zero(closed,nc);
    let inf=f64_from_i64(1000000000);
    let zi=0;
    while zi<nc {
        store64(g_cost+zi*8,inf);
        store64(parent+zi*8,-1);
        zi=zi+1;
    }

    let sx0=puppy_croute_coord_to_idx(load64(s0_f3),min_x,nx,cell_mm);
    let sy0=puppy_croute_coord_to_idx(load64(s0_f3+8),min_y,ny,cell_mm);
    let sz0=puppy_croute_coord_to_idx(load64(s0_f3+16),min_z,nz,cell_mm);
    let gx1=puppy_croute_coord_to_idx(load64(s1_f3),min_x,nx,cell_mm);
    let gy1=puppy_croute_coord_to_idx(load64(s1_f3+8),min_y,ny,cell_mm);
    let gz1=puppy_croute_coord_to_idx(load64(s1_f3+16),min_z,nz,cell_mm);
    let start_c=(sz0*ny+sy0)*nx+sx0;
    let goal_c=(gz1*ny+gy1)*nx+gx1;
    store8(occ+start_c,1);
    store8(occ+goal_c,1);
    store64(g_cost+start_c*8,f64_from_i64(0));

    let gpos_f3=m_take(24);puppy_croute_cell_center(gx1,gy1,gz1,bmin_f3,cell_mm,gpos_f3);
    let cpos_f3=m_take(24);puppy_croute_cell_center(sx0,sy0,sz0,bmin_f3,cell_mm,cpos_f3);
    let npos_f3=m_take(24);
    let sz_ptr=m_take(8);store64(sz_ptr,0);
    puppy_croute_heap_push(heap_idx,heap_f,sz_ptr,start_c,puppy_cables_dist_f3(cpos_f3,gpos_f3));

    let wall_d_ptr=m_take(8);
    let near_thresh=f64_add(pad_mm,f64_from_i64(2));
    let pen_w=f64_div(f64_from_i64(18),f64_from_i64(10));
    let disc_f=f64_div(f64_from_i64(90),f64_from_i64(100));
    let pops=0;let reached=0;
    while load64(sz_ptr)>0 && pops<6000 && !reached {
        let cur=puppy_croute_heap_pop(heap_idx,heap_f,sz_ptr);
        if cur==goal_c {
            reached=1;
        }else if !load8(closed+cur) {
            store8(closed+cur,1);
            pops=pops+1;
            let cz=cur/(nx*ny);
            let rem=cur-cz*nx*ny;
            let cy=rem/nx;
            let cx=rem-cy*nx;
            let cg=load64(g_cost+cur*8);
            puppy_croute_cell_center(cx,cy,cz,bmin_f3,cell_mm,cpos_f3);
            let dz=-1;
            while dz<=1 {
                let nz_i=cz+dz;
                if nz_i>=0 && nz_i<nz {
                    let dy=-1;
                    while dy<=1 {
                        let ny_i=cy+dy;
                        if ny_i>=0 && ny_i<ny {
                            let dx=-1;
                            while dx<=1 {
                                if dx!=0 || dy!=0 || dz!=0 {
                                    let nx_i=cx+dx;
                                    if nx_i>=0 && nx_i<nx {
                                        let nb_c=(nz_i*ny+ny_i)*nx+nx_i;
                                        if !load8(closed+nb_c) {
                                            let st=load8(occ+nb_c);
                                            let wall_d=f64_from_i64(999);
                                            if st==0 {
                                                puppy_croute_cell_center(nx_i,ny_i,nz_i,bmin_f3,cell_mm,npos_f3);
                                                if puppy_croute_pt_clearance(npos_f3,pad_mm,act_bodies,wall_d_ptr,0) {
                                                    st=1;wall_d=load64(wall_d_ptr);
                                                }else {
                                                    st=2;
                                                }
                                                store8(occ+nb_c,st);
                                            }
                                            if st==1 {
                                                let s2=dx*dx+dy*dy+dz*dz;
                                                let mult=f64_sqrt(f64_from_i64(s2));
                                                let step_c=f64_mul(cell_mm,mult);
                                                if f64_lt(wall_d,near_thresh) {
                                                    step_c=f64_add(step_c,f64_mul(pen_w,f64_sub(near_thresh,wall_d)));
                                                }else if anchor_surface && !f64_lt(wall_d,pad_mm) && f64_lt(wall_d,max_off_mm) {
                                                    step_c=f64_mul(step_c,disc_f);
                                                }
                                                let ng=f64_add(cg,step_c);
                                                if f64_lt(ng,load64(g_cost+nb_c*8)) {
                                                    store64(g_cost+nb_c*8,ng);
                                                    store64(parent+nb_c*8,cur);
                                                    puppy_croute_cell_center(nx_i,ny_i,nz_i,bmin_f3,cell_mm,npos_f3);
                                                    let h=puppy_cables_dist_f3(npos_f3,gpos_f3);
                                                    puppy_croute_heap_push(heap_idx,heap_f,sz_ptr,nb_c,f64_add(ng,h));
                                                }
                                            }
                                        }
                                    }
                                }
                                dx=dx+1;
                            }
                        }
                        dy=dy+1;
                    }
                }
                dz=dz+1;
            }
        }
    }

    let n_out=0;
    if reached {
        let rev=alloc(max_pts*8);
        if rev>0 {
            let cnt=0;let cur=goal_c;
            while cur>=0 && cnt<max_pts {
                store64(rev+cnt*8,cur);
                cnt=cnt+1;
                if cur==start_c {cur=-1;}else {cur=load64(parent+cur*8);}
            }
            let ri=cnt-1;
            while ri>=0 {
                let cell=load64(rev+ri*8);
                let cz=cell/(nx*ny);let rem=cell-cz*nx*ny;
                let cy=rem/nx;let cx=rem-cy*nx;
                puppy_croute_cell_center(cx,cy,cz,bmin_f3,cell_mm,out_pts+n_out*24);
                n_out=n_out+1;
                ri=ri-1;
            }
            if n_out>=2 {
                m_copy(out_pts,s0_f3,24);
                m_copy(out_pts+(n_out-1)*24,s1_f3,24);
            }
            syscall(11,rev,max_pts*8,0,0,0,0);
        }
    }

    syscall(11,occ,nc,0,0,0,0);
    syscall(11,closed,nc,0,0,0,0);
    syscall(11,g_cost,nc*8,0,0,0,0);
    syscall(11,parent,nc*8,0,0,0,0);
    syscall(11,heap_idx,nc*8,0,0,0,0);
    syscall(11,heap_f,nc*8,0,0,0,0);
    return n_out;
}

// Radial-bypass fallback when A* fails (e.g., narrow sub-voxel gaps).
fn puppy_croute_radial_bypass(s0_f3,s1_f3,pad_mm,act_bodies,out_pts) {
    let cvec=m_take(24);let u=m_take(24);let v=m_take(24);let mid=m_take(24);let cand=m_take(24);
    let k=0;
    while k<3 {store64(cvec+k*8,f64_sub(load64(s1_f3+k*8),load64(s0_f3+k*8)));k=k+1;}
    if !puppy_cables_norm_f3(cvec) {return 0;}
    puppy_croute_ortho_u(cvec,u);
    puppy_cables_cross_f3(v,cvec,u);
    puppy_cables_norm_f3(v);
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));
    k=0;while k<3 {store64(mid+k*8,f64_mul(half,f64_add(load64(s0_f3+k*8),load64(s1_f3+k*8))));k=k+1;}

    let best_len=f64_from_i64(1000000);
    let best_pt=m_take(24);let found=0;
    let inv_s2=f64_div(f64_from_i64(1),f64_sqrt(f64_from_i64(2)));
    let dir=m_take(24);
    let ri=0;
    while ri<3 {
        let rmm=f64_from_i64(15);
        if ri==1 {rmm=f64_from_i64(30);}else if ri==2 {rmm=f64_from_i64(50);}
        let di=0;
        while di<6 {
            let cu=f64_from_i64(0);let cv=f64_from_i64(0);
            if di==0 {cu=f64_from_i64(1);}
            else if di==1 {cu=f64_from_i64(-1);}
            else if di==2 {cv=f64_from_i64(1);}
            else if di==3 {cv=f64_from_i64(-1);}
            else if di==4 {cu=inv_s2;cv=inv_s2;}
            else {cu=f64_sub(f64_from_i64(0),inv_s2);cv=f64_sub(f64_from_i64(0),inv_s2);}
            k=0;
            while k<3 {
                let dv=f64_add(f64_mul(cu,load64(u+k*8)),f64_mul(cv,load64(v+k*8)));
                store64(dir+k*8,dv);
                store64(cand+k*8,f64_add(load64(mid+k*8),f64_mul(rmm,dv)));
                k=k+1;
            }
            puppy_croute_push_pt(cand,pad_mm,act_bodies);
            if puppy_croute_seg_clear(s0_f3,cand,pad_mm,act_bodies)
                && puppy_croute_seg_clear(cand,s1_f3,pad_mm,act_bodies) {
                let l=f64_add(puppy_cables_dist_f3(s0_f3,cand),puppy_cables_dist_f3(cand,s1_f3));
                if f64_lt(l,best_len) {
                    best_len=l;m_copy(best_pt,cand,24);found=1;
                }
            }
            di=di+1;
        }
        ri=ri+1;
    }
    if found {
        m_copy(out_pts,s0_f3,24);
        m_copy(out_pts+24,best_pt,24);
        m_copy(out_pts+48,s1_f3,24);
        return 3;
    }
    return 0;
}

// Shortcut polyline using line-of-sight clearance checks, spacing merge, and prune to <= max_guides interior waypoints.
fn puppy_croute_simplify_poly(src_pts,src_n,pad_mm,eff_bend_mm,act_bodies,max_guides,out_pts) {
    if src_n<=2 {
        let i=0;while i<src_n {m_copy(out_pts+i*24,src_pts+i*24,24);i=i+1;}
        return src_n;
    }
    let tmp=m_take(src_n*24);
    let m=0;let cur=0;
    m_copy(tmp+m*24,src_pts,24);m=m+1;
    while cur<src_n-1 {
        let nxt=src_n-1;
        let found=0;
        while nxt>cur+1 && !found {
            if puppy_croute_seg_clear(src_pts+cur*24,src_pts+nxt*24,pad_mm,act_bodies) {
                found=1;
            }else {
                nxt=nxt-1;
            }
        }
        m_copy(tmp+m*24,src_pts+nxt*24,24);m=m+1;
        cur=nxt;
    }

    // First pass: remove redundant interior waypoints while preserving line-of-sight clearance.
    let ab=m_take(24);let ap=m_take(24);let cr=m_take(24);
    let pruned_any=1;
    while pruned_any && m>3 {
        pruned_any=0;
        let drop_r=-1;
        let best_r=f64_from_i64(1000000000);
        let wi=1;
        while wi<m-1 {
            let p_prev=tmp+(wi-1)*24;let p_cur=tmp+wi*24;let p_next=tmp+(wi+1)*24;
            if puppy_croute_seg_clear(p_prev,p_next,pad_mm,act_bodies) {
                let k=0;
                while k<3 {
                    store64(ab+k*8,f64_sub(load64(p_next+k*8),load64(p_prev+k*8)));
                    store64(ap+k*8,f64_sub(load64(p_cur+k*8),load64(p_prev+k*8)));
                    k=k+1;
                }
                puppy_cables_cross_f3(cr,ab,ap);
                let ab_l=f64_sqrt(puppy_cables_dot_f3(ab,ab));
                let dev=f64_from_i64(0);
                if f64_lt(f64_div(f64_from_i64(1),f64_from_i64(1000)),ab_l) {
                    dev=f64_div(f64_sqrt(puppy_cables_dot_f3(cr,cr)),ab_l);
                }
                if f64_lt(dev,best_r) {best_r=dev;drop_r=wi;}
            }
            wi=wi+1;
        }
        if drop_r>=0 {
            let sh=drop_r;
            while sh<m-1 {m_copy(tmp+sh*24,tmp+(sh+1)*24,24);sh=sh+1;}
            m=m-1;pruned_any=1;
        }
    }

    let max_wp=max_guides+2;
    // Merge consecutive interior waypoints closer than max(12 mm, 2 * eff_bend_mm).
    let min_sep=puppy_croute_f_max(f64_from_i64(12),f64_mul(eff_bend_mm,f64_from_i64(2)));
    let merged_any=1;
    let mpt=m_take(24);
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));
    while merged_any && m>=4 {
        merged_any=0;
        let mi=1;
        while mi<m-2 && !merged_any {
            if f64_lt(puppy_cables_dist_f3(tmp+mi*24,tmp+(mi+1)*24),min_sep) {
                let k=0;
                while k<3 {
                    store64(mpt+k*8,f64_mul(half,f64_add(load64(tmp+mi*24+k*8),load64(tmp+(mi+1)*24+k*8))));
                    k=k+1;
                }
                puppy_croute_push_pt(mpt,f64_add(pad_mm,f64_from_i64(1)),act_bodies);
                m_copy(tmp+mi*24,mpt,24);
                let sh=mi+1;
                while sh<m-1 {m_copy(tmp+sh*24,tmp+(sh+1)*24,24);sh=sh+1;}
                m=m-1;merged_any=1;
            }
            mi=mi+1;
        }
    }
    // Drop endpoint-crowding interior waypoints that induce sharp exit/entry hairpins.
    let end_sep=puppy_croute_f_max(f64_from_i64(10),f64_mul(eff_bend_mm,f64_div(f64_from_i64(15),f64_from_i64(10))));
    while m>3 && f64_lt(puppy_cables_dist_f3(tmp,tmp+24),end_sep) {
        let sh=1;
        while sh<m-1 {m_copy(tmp+sh*24,tmp+(sh+1)*24,24);sh=sh+1;}
        m=m-1;
    }
    while m>3 && f64_lt(puppy_cables_dist_f3(tmp+(m-1)*24,tmp+(m-2)*24),end_sep) {
        m=m-1;
    }
    while m>max_wp {
        let drop_idx=-1;
        let best_dev=f64_from_i64(1000000000);
        let wi=1;
        while wi<m-1 {
            let p_prev=tmp+(wi-1)*24;let p_cur=tmp+wi*24;let p_next=tmp+(wi+1)*24;
            let k=0;
            while k<3 {
                store64(ab+k*8,f64_sub(load64(p_next+k*8),load64(p_prev+k*8)));
                store64(ap+k*8,f64_sub(load64(p_cur+k*8),load64(p_prev+k*8)));
                k=k+1;
            }
            puppy_cables_cross_f3(cr,ab,ap);
            let ab_l=f64_sqrt(puppy_cables_dot_f3(ab,ab));
            let dev=f64_from_i64(0);
            if f64_lt(f64_div(f64_from_i64(1),f64_from_i64(1000)),ab_l) {
                dev=f64_div(f64_sqrt(puppy_cables_dot_f3(cr,cr)),ab_l);
            }
            if puppy_croute_seg_clear(p_prev,p_next,pad_mm,act_bodies) && f64_lt(dev,best_dev) {
                best_dev=dev;drop_idx=wi;
            }
            wi=wi+1;
        }
        if drop_idx<0 {
            // Fall back to dropping the smallest deviation point even if chord grazes.
            best_dev=f64_from_i64(1000000000);
            wi=1;
            while wi<m-1 {
                let p_prev=tmp+(wi-1)*24;let p_cur=tmp+wi*24;let p_next=tmp+(wi+1)*24;
                let k=0;
                while k<3 {
                    store64(ab+k*8,f64_sub(load64(p_next+k*8),load64(p_prev+k*8)));
                    store64(ap+k*8,f64_sub(load64(p_cur+k*8),load64(p_prev+k*8)));
                    k=k+1;
                }
                puppy_cables_cross_f3(cr,ab,ap);
                let ab_l=f64_sqrt(puppy_cables_dot_f3(ab,ab));
                let dev=f64_from_i64(0);
                if f64_lt(f64_div(f64_from_i64(1),f64_from_i64(1000)),ab_l) {
                    dev=f64_div(f64_sqrt(puppy_cables_dot_f3(cr,cr)),ab_l);
                }
                if f64_lt(dev,best_dev) {best_dev=dev;drop_idx=wi;}
                wi=wi+1;
            }
        }
        if drop_idx<0 {drop_idx=1;}
        let sh=drop_idx;
        while sh<m-1 {m_copy(tmp+sh*24,tmp+(sh+1)*24,24);sh=sh+1;}
        m=m-1;
    }
    let oi=0;while oi<m {m_copy(out_pts+oi*24,tmp+oi*24,24);oi=oi+1;}
    return m;
}

// Convert interior waypoints (f64 mm) into link-attached guides JSON.
fn puppy_croute_build_guides_json(wp_f3,n_wp,ia,ib,pa,pb,poses,bodies,pad_mm,cid,pida,pidb,anchor_surface,max_off_mm,force_owner_id) {
    let garr=j_array();
    if n_wp<=2 {return garr;}
    let mil=f64_from_i64(1000000);
    let id_a=j_string(ia,"id");let id_b=j_string(ib,"id");
    let same=m_eq(id_a,id_b);
    let q=m_take(24);let nrm=m_take(24);let w_f3=m_take(24);let w_nm=m_take(24);
    let search_mm=f64_from_i64(25);
    if anchor_surface && f64_lt(search_mm,f64_add(max_off_mm,f64_from_i64(15))) {
        search_mm=f64_add(max_off_mm,f64_from_i64(15));
    }
    let act_all=puppy_croute_filter_bodies(bodies,
        cg_v(-100000000000,-100000000000,-100000000000),
        cg_v(100000000000,100000000000,100000000000),
        0,cid,pida,pidb,"","");

    let wi=1;
    while wi<n_wp-1 {
        m_copy(w_f3,wp_f3+wi*24,24);
        let owner_id=id_a;let owner_pose=pa;let owner_body=0;
        let best_d=f64_from_i64(999);
        let d_a=f64_from_i64(999);let d_b=f64_from_i64(999);
        let best_q=m_take(24);let best_n=m_take(24);let have_snap=0;
        if m_len(force_owner_id) {
            owner_id=force_owner_id;
            owner_body=puppy_mrc_find_body(bodies,owner_id);
            owner_pose=puppy_mrc_pose_for(poses,owner_id);
            if !owner_pose {owner_id=id_a;owner_pose=pa;owner_body=puppy_mrc_find_body(bodies,id_a);}
            if owner_body {
                have_snap=puppy_col_nearest_surface(load64(w_f3),load64(w_f3+8),load64(w_f3+16),load64(owner_body+16),load64(owner_body+32),load64(owner_body+48),search_mm,best_q,best_n);
            }
        }else if !same {
            let bi=0;let bn=cg_count(act_all);
            while bi<bn {
                let bb=cg_at(act_all,bi);
                let bid=load64(bb);
                let found=puppy_col_nearest_surface(load64(w_f3),load64(w_f3+8),load64(w_f3+16),load64(bb+16),load64(bb+32),load64(bb+48),search_mm,q,nrm);
                if found {
                    let d=puppy_cables_dist_f3(w_f3,q);
                    if m_eq(bid,id_a) {d_a=d;}
                    if m_eq(bid,id_b) {d_b=d;}
                    if f64_lt(d,best_d) {
                        best_d=d;owner_id=bid;owner_body=bb;
                        m_copy(best_q,q,24);m_copy(best_n,nrm,24);have_snap=1;
                    }
                }
                bi=bi+1;
            }
            if !have_snap {
                if wi*2<n_wp {owner_id=id_a;owner_pose=pa;}
                else {owner_id=id_b;owner_pose=pb;}
            }else {
                let two_mm=f64_from_i64(2);
                if f64_lt(d_a,f64_add(best_d,two_mm)) && f64_lt(d_a,search_mm) {
                    owner_id=id_a;owner_body=puppy_mrc_find_body(bodies,id_a);
                }else if f64_lt(d_b,f64_add(best_d,two_mm)) && f64_lt(d_b,search_mm) {
                    owner_id=id_b;owner_body=puppy_mrc_find_body(bodies,id_b);
                }
                owner_pose=puppy_mrc_pose_for(poses,owner_id);
                if !owner_pose {owner_id=id_a;owner_pose=pa;}
            }
        }else {
            owner_body=puppy_mrc_find_body(bodies,id_a);
            if owner_body {
                have_snap=puppy_col_nearest_surface(load64(w_f3),load64(w_f3+8),load64(w_f3+16),load64(owner_body+16),load64(owner_body+32),load64(owner_body+48),search_mm,best_q,best_n);
            }
        }

        if anchor_surface && owner_body {
            if puppy_col_nearest_surface(load64(w_f3),load64(w_f3+8),load64(w_f3+16),load64(owner_body+16),load64(owner_body+32),load64(owner_body+48),search_mm,best_q,best_n) {
                let wn_tmp=m_take(24);puppy_croute_f3_to_nm(w_f3,wn_tmp);
                let in_own=puppy_mrc_point_in_body(owner_body,load64(wn_tmp),load64(wn_tmp+8),load64(wn_tmp+16));
                let cur_d=puppy_cables_dist_f3(w_f3,best_q);
                let hi_lim=f64_sub(max_off_mm,f64_div(f64_from_i64(5),f64_from_i64(10)));
                if in_own || f64_lt(hi_lim,cur_d) {
                    let clamp_off=puppy_croute_f_max(pad_mm,f64_sub(max_off_mm,f64_div(f64_from_i64(8),f64_from_i64(10))));
                    if puppy_croute_outward_normal(owner_body,best_q,best_n) {
                        let cand=m_take(24);
                        let k=0;
                        while k<3 {store64(cand+k*8,f64_add(load64(best_q+k*8),f64_mul(clamp_off,load64(best_n+k*8))));k=k+1;}
                        if puppy_croute_pt_clearance(cand,f64_mul(pad_mm,f64_div(f64_from_i64(85),f64_from_i64(100))),act_all,0,0) {
                            m_copy(w_f3,cand,24);
                        }
                    }
                }
            }
        }

        puppy_croute_f3_to_nm(w_f3,w_nm);
        let inv=ca_inverse(owner_pose);
        let loc=puppy_mrc_world_pt(inv,load64(w_nm),load64(w_nm+8),load64(w_nm+16));
        let gobj=j_object();
        cg_j_text(gobj,"instanceId",owner_id);
        let parr=j_array();
        j_add(parr,0,cg_json_number(load64(loc)));
        j_add(parr,0,cg_json_number(load64(loc+8)));
        j_add(parr,0,cg_json_number(load64(loc+16)));
        j_add(gobj,"point",parr);
        if anchor_surface {
            j_add(gobj,"anchored",j_new(5,1));
            if f64_lt(f64_from_i64(8),max_off_mm) {
                j_add(gobj,"maxOffsetMm",cg_json_number(f64_to_i64_round(f64_mul(max_off_mm,mil))));
            }
        }
        j_add(garr,0,gobj);
        wi=wi+1;
    }
    return garr;
}

fn puppy_croute_cable_rad_nm(c) {
    let rad_nm=1600000;
    if !j_value(j_get(c,"ribbon")) && j_get(c,"diameterMm") {
        let d_nm=cg_number(j_get(c,"diameterMm"));
        if !cg_error && d_nm>0 {rad_nm=d_nm/2;}
        cg_error=0;
    }
    return rad_nm;
}

fn puppy_croute_eval_hits(c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,min_bend_nm,rad_nm,out_pts,out_stats) {
    let tans=m_take(96*24);
    let npts=puppy_cable_eval_curve(c,ia,ib,if_a,if_b,pa,pb,instances,0,0,poses,min_bend_nm,out_pts,tans,out_stats);
    let tmp_i=j_array();
    let hits=puppy_mrc_check_flex_cable_bvh(c,out_pts,npts,rad_nm,bodies,"",tmp_i,0,j_string(ia,"id"),j_string(ib,"id"));
    return hits*1000+npts;
}

// Evaluate candidate cable across static + requested animation clips and compute worst length.
fn puppy_croute_measure_clips(data,source,c,ia_id,ib_id,if_a,if_b,min_bend_nm,rad_nm,bodies,poses,clips,sweep_samples,out_arc_ptr,out_taut_ptr,out_bend_ptr,out_col_ptr,out_flags_ptr,out_hits_ptr) {
    let instances=j_get(data,"instances");
    let ia=pc_find(instances,ia_id);let ib=pc_find(instances,ib_id);
    let pa=puppy_mrc_pose_for(poses,ia_id);let pb=puppy_mrc_pose_for(poses,ib_id);
    let pts=m_take(96*24);let stats=m_take(32);
    let packed=puppy_croute_eval_hits(c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,min_bend_nm,rad_nm,pts,stats);
    let worst_arc=load64(stats);let worst_taut=load64(stats+16);let min_bend=load64(stats+8);
    let all_flags=load64(stats+24);
    let total_hits=packed/1000;
    let col_poses=0;if total_hits>0 {col_poses=1;}

    let nc=cg_count(clips);
    if nc>0 {
        let base_cache=puppy_req_link_cache(data,poses);
        let ci=0;
        while ci<nc {
            let clip_name=cg_at(clips,ci);
            let clip_ref=puppy_motion_find_clip(data,clip_name);
            if clip_ref {
                let dur=puppy_motion_num_ms(clip_ref,"durationMs");
                if dur<=0 {dur=1000;}
                let s=0;
                while s<sweep_samples {
                    let at=0;
                    if sweep_samples>1 {at=s*dur/(sweep_samples-1);}
                    let parent=m_state();m_fresh();cg_begin();
                    let sdata=j_parse(source);
                    let sclip=puppy_motion_find_clip(sdata,clip_name);
                    let f_arc=0;let f_taut=0;let f_bend=999000000;let f_hits=0;let f_hit=0;let f_flags=0;
                    let owned=cg_array();
                    if sclip && puppy_sweep_eval_tracks(sdata,sclip,at,1) {
                        let sposes=puppy_req_poses(sdata,base_cache);
                        if sposes && !cg_error {
                            let sbodies=puppy_mrc_frame_bodies(bodies,poses,sposes,owned);
                            if sbodies && !cg_error {
                                let sinsts=j_get(sdata,"instances");
                                let sia=pc_find(sinsts,ia_id);let sib=pc_find(sinsts,ib_id);
                                let spa=puppy_mrc_pose_for(sposes,ia_id);let spb=puppy_mrc_pose_for(sposes,ib_id);
                                if sia && sib && spa && spb {
                                    let spts=m_take(96*24);let sstats=m_take(32);
                                    let spacked=puppy_croute_eval_hits(c,sia,sib,if_a,if_b,spa,spb,sinsts,sposes,sbodies,min_bend_nm,rad_nm,spts,sstats);
                                    f_arc=load64(sstats);f_bend=load64(sstats+8);f_taut=load64(sstats+16);f_flags=load64(sstats+24);
                                    f_hits=spacked/1000;
                                    if f_hits>0 {f_hit=1;}
                                }
                            }
                        }
                    }
                    puppy_mrc_free_bodies(owned);
                    m_restore(parent);cg_begin();
                    if f_arc>worst_arc {worst_arc=f_arc;}
                    if f_taut>worst_taut {worst_taut=f_taut;}
                    if f_bend<min_bend {min_bend=f_bend;}
                    all_flags=all_flags|f_flags;
                    total_hits=total_hits+f_hits;
                    col_poses=col_poses+f_hit;
                    s=s+1;
                }
            }
            ci=ci+1;
        }
    }
    store64(out_arc_ptr,worst_arc);
    store64(out_taut_ptr,worst_taut);
    store64(out_bend_ptr,min_bend);
    store64(out_col_ptr,col_poses);
    if out_flags_ptr {store64(out_flags_ptr,all_flags);}
    if out_hits_ptr {store64(out_hits_ptr,total_hits);}
    return 1;
}

fn puppy_croute_defect_score(c,data,poses,bodies,rules,cname,ia_id,ib_id,eff_bend,worst_arc,worst_taut,min_bend,col_poses,flags,out_errs_ptr,out_warns_ptr) {
    let gi_iss=j_array();let gw_p=m_take(8);store64(gw_p,0);
    let guide_errs=puppy_mrc_check_cable_guides(data,c,poses,bodies,rules,"",cname,ia_id,ib_id,gw_p,gi_iss);
    let guide_warns=load64(gw_p);
    let bend_v=0;if eff_bend>0 && min_bend<eff_bend {bend_v=1;}
    let over_v=0;if (flags&1)!=0 {over_v=1;}
    if j_get(c,"maxLengthMm") {
        let ml=cg_number(j_get(c,"maxLengthMm"));
        if !cg_error && ml>0 && worst_arc>ml {over_v=1;}
        cg_error=0;
    }
    if j_get(c,"lengthMm") {
        let ll=cg_number(j_get(c,"lengthMm"));
        if !cg_error && ll>0 && worst_taut>ll {over_v=1;}
        cg_error=0;
    }
    let wrap_w=0;if (flags&8)!=0 {wrap_w=1;}
    let errs=col_poses+bend_v+over_v+guide_errs;
    let warns=wrap_w+guide_warns;
    if out_errs_ptr {store64(out_errs_ptr,errs);}
    if out_warns_ptr {store64(out_warns_ptr,warns);}
    return errs*10000+warns*100;
}

fn puppy_croute_rad_dir(di,u,v,inv_s2,out_dir) {
    let z=f64_from_i64(0);let o=f64_from_i64(1);let no=f64_from_i64(-1);let ns2=f64_sub(z,inv_s2);
    let cu=z;let cv=z;
    if di==0 {cu=o;}
    else if di==1 {cu=no;}
    else if di==2 {cv=o;}
    else if di==3 {cv=no;}
    else if di==4 {cu=inv_s2;cv=inv_s2;}
    else if di==5 {cu=inv_s2;cv=ns2;}
    else if di==6 {cu=ns2;cv=inv_s2;}
    else {cu=ns2;cv=ns2;}
    let k=0;
    while k<3 {
        store64(out_dir+k*8,f64_add(f64_mul(cu,load64(u+k*8)),f64_mul(cv,load64(v+k*8))));
        k=k+1;
    }
    return 1;
}

// Tier-1 smooth single-guide radial sweep. Returns 1 if a collision-free, bend-compliant 1-guide route is set on `c`.
fn puppy_croute_try_single_guide(p0_f,p1_f,data,c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,rules,min_bend_rule,eff_bend,rad_nm,pad_mm,body_id,pida,pidb,anchor_surface,max_off_mm) {
    let cvec=m_take(24);let u=m_take(24);let v=m_take(24);let mid=m_take(24);
    let dir=m_take(24);let wp=m_take(72);let eval_pts=m_take(96*24);let eval_stats=m_take(32);
    let k=0;
    while k<3 {store64(cvec+k*8,f64_sub(load64(p1_f+k*8),load64(p0_f+k*8)));k=k+1;}
    if !puppy_cables_norm_f3(cvec) {return 0;}
    puppy_croute_ortho_u(cvec,u);
    puppy_cables_cross_f3(v,cvec,u);puppy_cables_norm_f3(v);
    let cdist=puppy_cables_dist_f3(p0_f,p1_f);
    let r_buf=m_take(40);
    store64(r_buf,puppy_croute_f_clamp(f64_mul(cdist,f64_div(f64_from_i64(14),f64_from_i64(100))),f64_from_i64(4),f64_from_i64(10)));
    store64(r_buf+8,puppy_croute_f_clamp(f64_mul(cdist,f64_div(f64_from_i64(30),f64_from_i64(100))),f64_from_i64(10),f64_from_i64(18)));
    store64(r_buf+16,puppy_croute_f_clamp(f64_mul(cdist,f64_div(f64_from_i64(45),f64_from_i64(100))),f64_from_i64(16),f64_from_i64(28)));
    store64(r_buf+24,puppy_croute_f_clamp(f64_mul(cdist,f64_div(f64_from_i64(65),f64_from_i64(100))),f64_from_i64(24),f64_from_i64(42)));
    store64(r_buf+32,puppy_croute_f_clamp(f64_mul(cdist,f64_div(f64_from_i64(90),f64_from_i64(100))),f64_from_i64(36),f64_from_i64(60)));
    m_copy(wp,p0_f,24);m_copy(wp+48,p1_f,24);

    let inv_s2=f64_div(f64_from_i64(1),f64_sqrt(f64_from_i64(2)));
    let ia_id=j_string(ia,"id");let ib_id=j_string(ib,"id");
    let cname=j_string(c,"name");
    let best_g=0;let best_wrap=2;let best_arc=900000000000;
    let warn_p=m_take(8);
    let ti=0;
    while ti<3 && (ti==0 || !best_g) {
        let frac=f64_div(f64_from_i64(50),f64_from_i64(100));
        let n_r=5;
        if ti==1 {frac=f64_div(f64_from_i64(33),f64_from_i64(100));n_r=3;}
        else if ti==2 {frac=f64_div(f64_from_i64(67),f64_from_i64(100));n_r=3;}
        k=0;
        while k<3 {
            let a=load64(p0_f+k*8);let b=load64(p1_f+k*8);
            store64(mid+k*8,f64_add(a,f64_mul(frac,f64_sub(b,a))));
            k=k+1;
        }
        let ri=0;
        while ri<n_r {
            let rmm=load64(r_buf+ri*8);
            let di=0;
            while di<8 {
                puppy_croute_rad_dir(di,u,v,inv_s2,dir);
                k=0;while k<3 {store64(wp+24+k*8,f64_add(load64(mid+k*8),f64_mul(rmm,load64(dir+k*8))));k=k+1;}
                let g1=puppy_croute_build_guides_json(wp,3,ia,ib,pa,pb,poses,bodies,pad_mm,body_id,pida,pidb,anchor_surface,max_off_mm,"");
                cg_j_set(c,"guides",g1);
                let pk=puppy_croute_eval_hits(c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,min_bend_rule,rad_nm,eval_pts,eval_stats);
                let hits=pk/1000;
                let arc_nm=load64(eval_stats);
                let bend_nm=load64(eval_stats+8);
                let is_wrap=0;if (load64(eval_stats+24)&8)!=0 {is_wrap=1;}
                if hits==0 && (eff_bend<=0 || bend_nm>=eff_bend) {
                    let gi_iss=j_array();store64(warn_p,0);
                    let g_errs=puppy_mrc_check_cable_guides(data,c,poses,bodies,rules,"",cname,ia_id,ib_id,warn_p,gi_iss);
                    if g_errs==0 && (!anchor_surface || load64(warn_p)==0) {
                        if is_wrap<best_wrap || (is_wrap==best_wrap && arc_nm<best_arc) {
                            best_wrap=is_wrap;best_arc=arc_nm;best_g=g1;
                        }
                    }
                }
                di=di+1;
            }
            ri=ri+1;
        }
        ti=ti+1;
    }
    if best_g {
        cg_j_set(c,"guides",best_g);
        return 1;
    }
    cg_j_set(c,"guides",j_array());
    return 0;
}

// Multi-pose radial search anchored to either endpoint link around the worst colliding pose.
fn puppy_croute_route_swept(data,source,c,ia_id,ib_id,if_a,if_b,rules,min_bend_rule,eff_bend,rad_nm,pad_mm,bodies,poses,clips,sweep_samples,anchor_surface,max_off_mm) {
    let nc=cg_count(clips);
    if nc<=0 {return 0;}
    let instances=j_get(data,"instances");
    let ia=pc_find(instances,ia_id);let ib=pc_find(instances,ib_id);
    let pa=puppy_mrc_pose_for(poses,ia_id);let pb=puppy_mrc_pose_for(poses,ib_id);
    let cname=j_string(c,"name");
    let body_id=j_string(c,"cableInstanceId");
    let pida=j_string(c,"plugInstanceAId");
    let pidb=j_string(c,"plugInstanceBId");
    let base_cache=puppy_req_link_cache(data,poses);

    // 1. Locate the worst colliding (or tightest-bend) pose across all clips.
    let w_clip_idx=-1;let w_at=0;let w_hits=-1;
    let ci=0;
    while ci<nc {
        let clip_name=cg_at(clips,ci);
        let clip_ref=puppy_motion_find_clip(data,clip_name);
        if clip_ref {
            let dur=puppy_motion_num_ms(clip_ref,"durationMs");
            if dur<=0 {dur=1000;}
            let s=0;
            while s<sweep_samples {
                let at=0;if sweep_samples>1 {at=s*dur/(sweep_samples-1);}
                let parent=m_state();m_fresh();cg_begin();
                let sdata=j_parse(source);
                let sclip=puppy_motion_find_clip(sdata,clip_name);
                let owned=cg_array();let fh=-1;
                if sclip && puppy_sweep_eval_tracks(sdata,sclip,at,1) {
                    let sposes=puppy_req_poses(sdata,base_cache);
                    if sposes && !cg_error {
                        let sbodies=puppy_mrc_frame_bodies(bodies,poses,sposes,owned);
                        if sbodies && !cg_error {
                            let sinsts=j_get(sdata,"instances");
                            let sia=pc_find(sinsts,ia_id);let sib=pc_find(sinsts,ib_id);
                            let spa=puppy_mrc_pose_for(sposes,ia_id);let spb=puppy_mrc_pose_for(sposes,ib_id);
                            if sia && sib && spa && spb {
                                let spts=m_take(96*24);let sstats=m_take(32);
                                let spk=puppy_croute_eval_hits(c,sia,sib,if_a,if_b,spa,spb,sinsts,sposes,sbodies,min_bend_rule,rad_nm,spts,sstats);
                                fh=spk/1000;
                            }
                        }
                    }
                }
                puppy_mrc_free_bodies(owned);
                m_restore(parent);cg_begin();
                if fh>0 && fh>=w_hits {w_hits=fh;w_clip_idx=ci;w_at=at;}
                s=s+1;
            }
        }
        ci=ci+1;
    }
    if w_clip_idx<0 {w_clip_idx=0;w_at=0;}

    // 2. Copy out endpoint world points & transforms at the worst pose.
    let p0_w=m_take(24);let p1_w=m_take(24);
    let pa_w=m_take(96);let pb_w=m_take(96);
    let got_pose=0;
    let wclip_name=cg_at(clips,w_clip_idx);
    let parent=m_state();m_fresh();cg_begin();
    let sdata=j_parse(source);
    let sclip=puppy_motion_find_clip(sdata,wclip_name);
    let ox0=0;let oy0=0;let oz0=0;let ox1=0;let oy1=0;let oz1=0;
    let p0_tmp=m_take(96);let p1_tmp=m_take(96);let got_tmp=0;
    if sclip && puppy_sweep_eval_tracks(sdata,sclip,w_at,1) {
        let sposes=puppy_req_poses(sdata,base_cache);
        if sposes && !cg_error {
            let spa=puppy_mrc_pose_for(sposes,ia_id);let spb=puppy_mrc_pose_for(sposes,ib_id);
            if spa && spb {
                let oa=puppy_mrc_world_pt(spa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
                let ob=puppy_mrc_world_pt(spb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
                ox0=load64(oa);oy0=load64(oa+8);oz0=load64(oa+16);
                ox1=load64(ob);oy1=load64(ob+8);oz1=load64(ob+16);
                m_copy(pa_w,spa,96);m_copy(pb_w,spb,96);
                got_tmp=1;
            }
        }
    }
    m_restore(parent);cg_begin();
    if !got_tmp {return 0;}
    let mil=f64_from_i64(1000000);
    let inv_mil=f64_div(f64_from_i64(1),mil);
    store64(p0_w,f64_mul(f64_from_i64(ox0),inv_mil));
    store64(p0_w+8,f64_mul(f64_from_i64(oy0),inv_mil));
    store64(p0_w+16,f64_mul(f64_from_i64(oz0),inv_mil));
    store64(p1_w,f64_mul(f64_from_i64(ox1),inv_mil));
    store64(p1_w+8,f64_mul(f64_from_i64(oy1),inv_mil));
    store64(p1_w+16,f64_mul(f64_from_i64(oz1),inv_mil));

    let cvec=m_take(24);let u=m_take(24);let v=m_take(24);
    let wx=m_take(24);let wy=m_take(24);
    store64(wx,f64_from_i64(1));store64(wx+8,f64_from_i64(0));store64(wx+16,f64_from_i64(0));
    store64(wy,f64_from_i64(0));store64(wy+8,f64_from_i64(1));store64(wy+16,f64_from_i64(0));
    let k=0;
    while k<3 {store64(cvec+k*8,f64_sub(load64(p1_w+k*8),load64(p0_w+k*8)));k=k+1;}
    if !puppy_cables_norm_f3(cvec) {return 0;}
    puppy_croute_ortho_u(cvec,u);
    puppy_cables_cross_f3(v,cvec,u);puppy_cables_norm_f3(v);

    let inv_s2=f64_div(f64_from_i64(1),f64_sqrt(f64_from_i64(2)));
    let dir=m_take(24);let base_pt=m_take(24);let cand=m_take(24);let cand_nm=m_take(24);
    let eval_pts=m_take(96*24);let eval_stats=m_take(32);
    let warn_p=m_take(8);
    let w_arc_p=m_take(8);let w_taut_p=m_take(8);let w_bend_p=m_take(8);let w_col_p=m_take(8);
    let saved_g=j_get(c,"guides");
    let best_g=0;let best_clean=0;let best_cols=999999;let best_bend=-1;let best_arc=900000000000;
    let inv_a=ca_inverse(pa_w);let inv_b=ca_inverse(pb_w);

    // 3. Sweep offsets (22, 34, 48 mm) x chord stations (0.25, 0.50, 0.75) x 16 dirs x 2 owners.
    let ri=0;
    while ri<3 && !best_clean {
        let rmm=f64_from_i64(22);
        if ri==1 {rmm=f64_from_i64(34);}else if ri==2 {rmm=f64_from_i64(48);}
        let ti=0;
        while ti<3 {
            let frac=f64_div(f64_from_i64(50),f64_from_i64(100));
            if ti==1 {frac=f64_div(f64_from_i64(25),f64_from_i64(100));}
            else if ti==2 {frac=f64_div(f64_from_i64(75),f64_from_i64(100));}
            k=0;
            while k<3 {
                let a=load64(p0_w+k*8);let b=load64(p1_w+k*8);
                store64(base_pt+k*8,f64_add(a,f64_mul(frac,f64_sub(b,a))));
                k=k+1;
            }
            let di=0;
            while di<16 {
                if di<8 {puppy_croute_rad_dir(di,u,v,inv_s2,dir);}
                else {puppy_croute_rad_dir(di-8,wx,wy,inv_s2,dir);}
                k=0;while k<3 {store64(cand+k*8,f64_add(load64(base_pt+k*8),f64_mul(rmm,load64(dir+k*8))));k=k+1;}
                puppy_croute_f3_to_nm(cand,cand_nm);
                let oi=0;
                while oi<2 {
                    let oid=ia_id;let inv_m=inv_a;
                    if oi==1 {oid=ib_id;inv_m=inv_b;}
                    let loc=puppy_mrc_world_pt(inv_m,load64(cand_nm),load64(cand_nm+8),load64(cand_nm+16));
                    let gobj=j_object();
                    cg_j_text(gobj,"instanceId",oid);
                    let parr=j_array();
                    j_add(parr,0,cg_json_number(load64(loc)));
                    j_add(parr,0,cg_json_number(load64(loc+8)));
                    j_add(parr,0,cg_json_number(load64(loc+16)));
                    j_add(gobj,"point",parr);
                    if anchor_surface {
                        j_add(gobj,"anchored",j_new(5,1));
                        if f64_lt(f64_from_i64(8),max_off_mm) {
                            j_add(gobj,"maxOffsetMm",cg_json_number(f64_to_i64_round(f64_mul(max_off_mm,mil))));
                        }
                    }
                    let garr=j_array();j_add(garr,0,gobj);
                    cg_j_set(c,"guides",garr);

                    // Stage 1: fast static check at t = 0.
                    let pk0=puppy_croute_eval_hits(c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,min_bend_rule,rad_nm,eval_pts,eval_stats);
                    let st_hits=pk0/1000;let st_bend=load64(eval_stats+8);
                    if st_hits==0 && (eff_bend<=0 || st_bend>=eff_bend) {
                        let gi_iss=j_array();store64(warn_p,0);
                        let g_errs=puppy_mrc_check_cable_guides(data,c,poses,bodies,rules,"",cname,ia_id,ib_id,warn_p,gi_iss);
                        if g_errs==0 && (!anchor_surface || load64(warn_p)==0) {
                            // Stage 2: full multi-pose clip evaluation.
                            puppy_croute_measure_clips(data,source,c,ia_id,ib_id,if_a,if_b,min_bend_rule,rad_nm,bodies,poses,clips,sweep_samples,w_arc_p,w_taut_p,w_bend_p,w_col_p,0,0);
                            let cols=load64(w_col_p);let bend=load64(w_bend_p);let arc=load64(w_arc_p);
                            let is_clean=(cols==0 && (eff_bend<=0 || bend>=eff_bend));
                            if is_clean {
                                if !best_clean || arc<best_arc {
                                    best_clean=1;best_cols=0;best_bend=bend;best_arc=arc;best_g=garr;
                                }
                            }else if !best_clean {
                                if cols<best_cols || (cols==best_cols && bend>best_bend) {
                                    best_cols=cols;best_bend=bend;best_arc=arc;best_g=garr;
                                }
                            }
                        }
                    }
                    oi=oi+1;
                }
                di=di+1;
            }
            ti=ti+1;
        }
        ri=ri+1;
    }
    if best_g {
        cg_j_set(c,"guides",best_g);
        return 1;
    }
    if saved_g {cg_j_set(c,"guides",saved_g);}
    return 0;
}

fn puppy_croute_list_wants(list_json,name,id) {
    if !list_json || j_kind(list_json)!=3 || !cg_j_count(list_json) {return 1;}
    let e=pc_first(list_json);
    while e {
        let s=j_value(e);
        if j_kind(e)==2 && (m_eq(s,"*") || m_eq(s,name) || m_eq(s,id)) {return 1;}
        e=load64(e+24);
    }
    return 0;
}

fn puppy_croute_round_up_half_mm(nm) {
    let step=500000;
    return ((nm+step-1)/step)*step;
}

fn puppy_croute_find_worst_hit_pt(pts_f3,npts,pad_mm,act_bodies,out_f3) {
    let idx=-1;let best_d=f64_from_i64(999);
    let d_ptr=m_take(8);
    let i=1;
    while i<npts-1 {
        if !puppy_croute_pt_clearance(pts_f3+i*24,pad_mm,act_bodies,d_ptr,0) {
            let d=load64(d_ptr);
            if f64_lt(d,best_d) {best_d=d;idx=i;}
        }
        i=i+1;
    }
    if idx>=0 {
        m_copy(out_f3,pts_f3+idx*24,24);
        return idx;
    }
    return -1;
}

// Main entry point: mutates `doc` in place for routed cables/snapped ports and optionally fills `report_out`.
fn puppy_cables_auto_route(doc,op,report_out) {
    let mech=puppy_mrc_ensure_mechanical(doc);if !mech {return 0;}
    let asm=puppy_mrc_find_asm(doc,j_string(op,"assembly"));
    if !asm {cg_fail("Assembly not found for auto_route_cables");return 0;}
    let asm_id=j_string(asm,"id");
    let data=j_get(asm,"data");
    let instances=j_get(data,"instances");
    if !instances || !cg_j_count(instances) {cg_fail("Assembly has no occurrences");return 0;}

    let snap_ports=j_get(op,"snapPorts") && j_value(j_get(op,"snapPorts"))!=0;
    let fix_bad_ports=1;
    if j_get(op,"fixBadPorts") && !j_value(j_get(op,"fixBadPorts")) {fix_bad_ports=0;}
    let clearance_nm=2000000;
    if j_get(op,"clearanceMm") {
        let cl=cg_number(j_get(op,"clearanceMm"));
        if cg_error || cl<0 {return cg_fail("Invalid clearanceMm");}
        clearance_nm=cl;
    }
    let has_min_slack=0;let min_slack_override=0;
    if j_get(op,"minSlackMm") {
        let ms=cg_number(j_get(op,"minSlackMm"));
        if cg_error || ms<0 {return cg_fail("Invalid minSlackMm");}
        has_min_slack=1;min_slack_override=ms;
    }
    let max_guides=4;
    if j_get(op,"maxGuides") {max_guides=puppy_limit(j_integer(op,"maxGuides"),1,8);}
    let anchor_surface=j_get(op,"anchorToSurface") && j_value(j_get(op,"anchorToSurface"))!=0;
    let max_off_nm=0;
    if anchor_surface {max_off_nm=8000000;}
    if j_get(op,"maxGuideOffsetMm") {
        let mo=cg_number(j_get(op,"maxGuideOffsetMm"));
        if cg_error || mo<0 {return cg_fail("Invalid maxGuideOffsetMm");}
        max_off_nm=mo;
    }
    let auto_length=1;
    if j_get(op,"autoLength") && !j_value(j_get(op,"autoLength")) {auto_length=0;}
    let preserve_existing=j_get(op,"preserveExisting") && j_value(j_get(op,"preserveExisting"))!=0;
    let sweep_samples=9;
    if j_get(op,"sweepSamples") {sweep_samples=puppy_limit(j_integer(op,"sweepSamples"),3,33);}
    let want_cables=j_get(op,"cables");

    // Collect animation clip names requested for multi-pose sizing.
    let clips=cg_array();
    let janims=j_get(op,"animations");
    if janims && j_kind(janims)==3 {
        let ae=pc_first(janims);
        while ae {
            let av=j_value(ae);
            if j_kind(ae)==2 && m_eq(av,"*") {
                let mc=pc_first(j_get(data,"animations"));
                while mc {
                    let mn=j_string(mc,"name");
                    if m_len(mn) {cg_push(clips,mn);}
                    mc=load64(mc+24);
                }
            }else if j_kind(ae)==2 && m_len(av) {
                cg_push(clips,av);
            }
            ae=load64(ae+24);
        }
    }

    // Evaluate geometry headlessly in an isolated selection copy.
    let posed_doc=j_parse(j_encode(doc));
    cg_j_set(posed_doc,"selectedPath",pc_item_path_json(j_get(posed_doc,"items"),asm_id));
    let mesh=cad_project_mesh(posed_doc);
    let bodies=puppy_mrc_build_bodies(posed_doc,mesh);
    let poses=pc_assembly_poses(data);
    if !bodies || !poses || cg_error {
        if bodies {puppy_mrc_free_bodies(bodies);}
        if !cg_error {cg_fail("Cannot evaluate assembly geometry for cable autorouting");}
        return 0;
    }

    let rules=j_get(mech,"rules");
    let min_bend_rule=puppy_mrc_rule_nm(rules,"minCableBendRadiusMm",6000000);
    let mil=f64_from_i64(1000000);
    let inv_mil=f64_div(f64_from_i64(1),mil);
    let data_src=0;if cg_count(clips)>0 {data_src=j_encode(data);}
    let rows_out=0;if report_out {rows_out=j_array();}
    let routed_cnt=0;let failed_cnt=0;let skipped_cnt=0;

    let act_all=puppy_croute_filter_bodies(bodies,
        cg_v(-100000000000,-100000000000,-100000000000),
        cg_v(100000000000,100000000000,100000000000),
        0,"","","","","");

    let c=pc_first(j_get(mech,"connections"));
    while c {
        let casm=j_string(c,"assemblyId");
        let cid_conn=j_string(c,"id");
        let cname=j_string(c,"name");
        if (!m_len(casm) || m_eq(casm,asm_id)) && m_eq(j_string(c,"kind"),"cable")
            && puppy_croute_list_wants(want_cables,cname,cid_conn) {
            let body_id=j_string(c,"cableInstanceId");
            let is_flex=j_value(j_get(c,"flex"))!=0 || !m_len(body_id);
            if is_flex {
                let ea=j_get(c,"a");let eb=j_get(c,"b");
                let ia=pc_find(instances,j_string(ea,"instanceId"));
                let ib=pc_find(instances,j_string(eb,"instanceId"));
                let if_a=0;let if_b=0;let pa=0;let pb=0;
                if ia && ib {
                    if_a=puppy_mrc_find_iface(mech,j_string(ia,"partId"),j_string(ea,"interface"));
                    if_b=puppy_mrc_find_iface(mech,j_string(ib,"partId"),j_string(eb,"interface"));
                    pa=puppy_mrc_pose_for(poses,j_string(ia,"id"));
                    pb=puppy_mrc_pose_for(poses,j_string(ib,"id"));
                }
                if ia && ib && if_a && if_b && pa && pb {
                    let ia_id=j_string(ia,"id");let ib_id=j_string(ib,"id");
                    let pida=j_string(c,"plugInstanceAId");let pidb=j_string(c,"plugInstanceBId");
                    let rad_nm=puppy_croute_cable_rad_nm(c);
                    let pad_mm=f64_mul(f64_from_i64(rad_nm+clearance_nm),inv_mil);
                    let max_off_mm=f64_mul(f64_from_i64(max_off_nm),inv_mil);
                    let eff_bend=min_bend_rule;
                    if j_get(c,"minBendRadiusMm") {
                        let cb_r=cg_number(j_get(c,"minBendRadiusMm"));
                        if !cg_error && cb_r>=0 {eff_bend=cb_r;}
                        cg_error=0;
                    }

                    let do_route=1;
                    let snapped_a=0;let snapped_b=0;
                    let ba=puppy_mrc_find_body(bodies,ia_id);
                    let bb=puppy_mrc_find_body(bodies,ib_id);
                    let rad_mm=f64_mul(f64_from_i64(rad_nm),inv_mil);
                    let want_snap_a=(snap_ports && puppy_croute_port_needs_snap(c,ia,if_a,pa,bodies,rules,1)) || (fix_bad_ports && puppy_croute_port_needs_snap(c,ia,if_a,pa,bodies,rules,0));
                    let want_snap_b=(snap_ports && puppy_croute_port_needs_snap(c,ib,if_b,pb,bodies,rules,1)) || (fix_bad_ports && puppy_croute_port_needs_snap(c,ib,if_b,pb,bodies,rules,0));
                    let p0_init_f=m_take(24);let p1_init_f=m_take(24);
                    let oa_init=puppy_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
                    let ob_init=puppy_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
                    puppy_croute_nm_to_f3(oa_init,p0_init_f);puppy_croute_nm_to_f3(ob_init,p1_init_f);cg_error=0;
                    if ba && want_snap_a {
                        snapped_a=puppy_croute_snap_port(c,ia,if_a,pa,ba,bodies,rules,rad_mm,snap_ports,p1_init_f);
                    }
                    if bb && want_snap_b {
                        let oa_post=puppy_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
                        let p0_after_f=m_take(24);puppy_croute_nm_to_f3(oa_post,p0_after_f);cg_error=0;
                        snapped_b=puppy_croute_snap_port(c,ib,if_b,pb,bb,bodies,rules,rad_mm,snap_ports,p0_after_f);
                    }

                    // Snapshot original route state as unaliased values/clones (cg_j_set mutates nodes in place).
                    let orig_guides=0;
                    if j_get(c,"guides") {orig_guides=j_parse(j_encode(j_get(c,"guides")));}
                    let has_orig_len=0;let orig_len_nm=0;
                    if j_get(c,"lengthMm") {
                        let vl=cg_number(j_get(c,"lengthMm"));
                        if !cg_error && vl>0 {has_orig_len=1;orig_len_nm=vl;}
                        cg_error=0;
                    }
                    let has_orig_max=0;let orig_max_nm=0;
                    if j_get(c,"maxLengthMm") {
                        let vm=cg_number(j_get(c,"maxLengthMm"));
                        if !cg_error && vm>0 {has_orig_max=1;orig_max_nm=vm;}
                        cg_error=0;
                    }
                    let w_arc=m_take(8);let w_taut=m_take(8);let w_bend=m_take(8);let w_cols=m_take(8);let w_flags=m_take(8);let w_hits=m_take(8);
                    let o_errs_p=m_take(8);let o_warns_p=m_take(8);
                    puppy_croute_measure_clips(data,data_src,c,ia_id,ib_id,if_a,if_b,min_bend_rule,rad_nm,bodies,poses,clips,sweep_samples,w_arc,w_taut,w_bend,w_cols,w_flags,w_hits);
                    puppy_croute_defect_score(c,data,poses,bodies,rules,cname,ia_id,ib_id,eff_bend,load64(w_arc),load64(w_taut),load64(w_bend),load64(w_hits),load64(w_flags),o_errs_p,o_warns_p);
                    let orig_errs=load64(o_errs_p);
                    let orig_warns=load64(o_warns_p);

                    if preserve_existing && orig_errs==0 && orig_warns==0 && !snapped_a && !snapped_b {
                        do_route=0;skipped_cnt=skipped_cnt+1;
                    }

                    if do_route {
                        // Ensure candidate flex cable uses clear guides starting with 0 guides.
                        if has_orig_len {puppy_j_remove(c,"lengthMm");}
                        if has_orig_max {puppy_j_remove(c,"maxLengthMm");}
                        cg_j_set(c,"guides",j_array());

                        let eval_pts=m_take(96*24);let eval_stats=m_take(32);
                        let pk0=puppy_croute_eval_hits(c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,min_bend_rule,rad_nm,eval_pts,eval_stats);
                        let hits0=pk0/1000;let npts0=pk0%1000;
                        let bend0=load64(eval_stats+8);
                        let routed_guides=j_array();
                        let wp_buf=m_take(12*24);let n_wp=0;

                        if hits0>0 || (eff_bend>0 && bend0<eff_bend) {
                            let oa=puppy_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
                            let ob=puppy_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
                            let da=puppy_mrc_world_dir(pa,cg_number(j_get(j_get(if_a,"axis"),"x")),cg_number(j_get(j_get(if_a,"axis"),"y")),cg_number(j_get(j_get(if_a,"axis"),"z")));
                            let db=puppy_mrc_world_dir(pb,cg_number(j_get(j_get(if_b,"axis"),"x")),cg_number(j_get(j_get(if_b,"axis"),"y")),cg_number(j_get(j_get(if_b,"axis"),"z")));
                            let p0_f=m_take(24);let p1_f=m_take(24);let d0_f=m_take(24);let d1_f=m_take(24);
                            puppy_croute_nm_to_f3(oa,p0_f);puppy_croute_nm_to_f3(ob,p1_f);
                            puppy_cables_write_f3_from_dir(d0_f,da);puppy_cables_norm_f3(d0_f);
                            puppy_cables_write_f3_from_dir(d1_f,db);puppy_cables_norm_f3(d1_f);

                            // Tier-1: smooth 1-guide radial sweep before A*.
                            let got_single=puppy_croute_try_single_guide(p0_f,p1_f,data,c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,rules,min_bend_rule,eff_bend,rad_nm,pad_mm,body_id,pida,pidb,anchor_surface,max_off_mm);
                            if !got_single {
                            let stub_mm=puppy_croute_f_max(f64_from_i64(4),f64_add(pad_mm,f64_div(f64_from_i64(15),f64_from_i64(10))));
                            let s0_f=m_take(24);let s1_f=m_take(24);
                            let k=0;
                            while k<3 {
                                store64(s0_f+k*8,f64_add(load64(p0_f+k*8),f64_mul(stub_mm,load64(d0_f+k*8))));
                                store64(s1_f+k*8,f64_add(load64(p1_f+k*8),f64_mul(stub_mm,load64(d1_f+k*8))));
                                k=k+1;
                            }
                            let cable_act=puppy_croute_filter_bodies(bodies,
                                cg_v(-100000000000,-100000000000,-100000000000),
                                cg_v(100000000000,100000000000,100000000000),
                                0,body_id,pida,pidb,"","");
                            puppy_croute_push_pt(s0_f,pad_mm,cable_act);
                            puppy_croute_push_pt(s1_f,pad_mm,cable_act);

                            let eff_bend_mm=f64_mul(f64_from_i64(eff_bend),inv_mil);
                            let raw_cap=128;
                            let raw_pts=alloc(raw_cap*24);
                            let n_raw=0;
                            if raw_pts>0 {
                                let use_pad=pad_mm;
                                n_raw=puppy_croute_astar(s0_f,s1_f,pad_mm,bodies,body_id,pida,pidb,anchor_surface,max_off_mm,raw_pts,raw_cap);
                                if n_raw<2 {
                                    n_raw=puppy_croute_radial_bypass(s0_f,s1_f,pad_mm,cable_act,raw_pts);
                                }
                                if n_raw<2 {
                                    let tight_pad=f64_add(rad_mm,f64_div(f64_from_i64(5),f64_from_i64(10)));
                                    if f64_lt(tight_pad,pad_mm) {
                                        n_raw=puppy_croute_astar(s0_f,s1_f,tight_pad,bodies,body_id,pida,pidb,anchor_surface,max_off_mm,raw_pts,raw_cap);
                                        if n_raw<2 {
                                            n_raw=puppy_croute_radial_bypass(s0_f,s1_f,tight_pad,cable_act,raw_pts);
                                        }
                                        if n_raw>=2 {use_pad=tight_pad;}
                                    }
                                }
                                if n_raw>=2 {
                                    n_wp=puppy_croute_simplify_poly(raw_pts,n_raw,use_pad,eff_bend_mm,cable_act,max_guides,wp_buf);
                                }
                                syscall(11,raw_pts,raw_cap*24,0,0,0,0);
                            }

                            // Refine guides against the exact Hermite spline + BVH tube check.
                            if n_wp>=2 {
                                let ref_it=0;let clean_done=0;
                                let hit_f=m_take(24);let rw_p=m_take(8);
                                let best_ref_g=0;let best_ref_hits=999999;let best_ref_bend_bad=2;let best_ref_bend=-1;let best_ref_gerrs=999999;
                                let min_wp_sep=puppy_croute_f_max(f64_from_i64(10),f64_mul(eff_bend_mm,f64_div(f64_from_i64(15),f64_from_i64(10))));
                                while ref_it<4 && !clean_done {
                                    routed_guides=puppy_croute_build_guides_json(wp_buf,n_wp,ia,ib,pa,pb,poses,bodies,pad_mm,body_id,pida,pidb,anchor_surface,max_off_mm,"");
                                    cg_j_set(c,"guides",routed_guides);
                                    let pkr=puppy_croute_eval_hits(c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,min_bend_rule,rad_nm,eval_pts,eval_stats);
                                    let rhits=pkr/1000;let rnpts=pkr%1000;
                                    let rbend=load64(eval_stats+8);
                                    let rbend_bad=0;if eff_bend>0 && rbend<eff_bend {rbend_bad=1;}
                                    let rgi=j_array();store64(rw_p,0);
                                    let rgerrs=puppy_mrc_check_cable_guides(data,c,poses,bodies,rules,"",cname,ia_id,ib_id,rw_p,rgi);
                                    let is_better=0;
                                    if !best_ref_g {is_better=1;}
                                    else if rhits<best_ref_hits {is_better=1;}
                                    else if rhits==best_ref_hits {
                                        if rbend_bad<best_ref_bend_bad {is_better=1;}
                                        else if rbend_bad==best_ref_bend_bad {
                                            if rgerrs<best_ref_gerrs {is_better=1;}
                                            else if rgerrs==best_ref_gerrs && rbend>best_ref_bend {is_better=1;}
                                        }
                                    }
                                    if is_better {
                                        best_ref_g=routed_guides;best_ref_hits=rhits;
                                        best_ref_bend_bad=rbend_bad;best_ref_bend=rbend;best_ref_gerrs=rgerrs;
                                    }
                                    if rhits==0 {
                                        // Greedy Hermite waypoint drop: allow dropping down to 0 guides if clean and bend-compliant.
                                        let dropped_any=0;
                                        let di=1;
                                        while di<n_wp-1 && n_wp>2 && !dropped_any {
                                            let saved_wp=m_take(24);
                                            m_copy(saved_wp,wp_buf+di*24,24);
                                            let sh=di;
                                            while sh<n_wp-1 {m_copy(wp_buf+sh*24,wp_buf+(sh+1)*24,24);sh=sh+1;}
                                            let try_g=puppy_croute_build_guides_json(wp_buf,n_wp-1,ia,ib,pa,pb,poses,bodies,pad_mm,body_id,pida,pidb,anchor_surface,max_off_mm,"");
                                            cg_j_set(c,"guides",try_g);
                                            let pkt=puppy_croute_eval_hits(c,ia,ib,if_a,if_b,pa,pb,instances,poses,bodies,min_bend_rule,rad_nm,eval_pts,eval_stats);
                                            let nbend=load64(eval_stats+8);
                                            if pkt/1000==0 && (nbend>=rbend || (eff_bend>0 && nbend>=eff_bend)) {
                                                n_wp=n_wp-1;routed_guides=try_g;rbend=nbend;dropped_any=1;
                                                let nb_bad=0;if eff_bend>0 && nbend<eff_bend {nb_bad=1;}
                                                let ngi=j_array();store64(rw_p,0);
                                                let ngerrs=puppy_mrc_check_cable_guides(data,c,poses,bodies,rules,"",cname,ia_id,ib_id,rw_p,ngi);
                                                let dbet=0;
                                                if 0<best_ref_hits {dbet=1;}
                                                else if 0==best_ref_hits {
                                                    if nb_bad<best_ref_bend_bad {dbet=1;}
                                                    else if nb_bad==best_ref_bend_bad {
                                                        if ngerrs<best_ref_gerrs {dbet=1;}
                                                        else if ngerrs==best_ref_gerrs && nbend>best_ref_bend {dbet=1;}
                                                    }
                                                }
                                                if dbet {
                                                    best_ref_g=try_g;best_ref_hits=0;
                                                    best_ref_bend_bad=nb_bad;best_ref_bend=nbend;best_ref_gerrs=ngerrs;
                                                }
                                            }else {
                                                sh=n_wp-1;
                                                while sh>di {m_copy(wp_buf+sh*24,wp_buf+(sh-1)*24,24);sh=sh-1;}
                                                m_copy(wp_buf+di*24,saved_wp,24);
                                                cg_j_set(c,"guides",routed_guides);
                                            }
                                            di=di+1;
                                        }
                                        if !dropped_any || (eff_bend>0 && rbend<eff_bend && n_wp<=2) {
                                            clean_done=1;
                                        }
                                    }else {
                                        let hidx=puppy_croute_find_worst_hit_pt(eval_pts,rnpts,pad_mm,cable_act,hit_f);
                                        if hidx<0 {
                                            clean_done=1;
                                        }else {
                                            let ep0_d=puppy_cables_dist_f3(hit_f,p0_f);
                                            let ep1_d=puppy_cables_dist_f3(hit_f,p1_f);
                                            let min_ep_d=puppy_croute_f_min(ep0_d,ep1_d);
                                            if f64_lt(min_ep_d,f64_from_i64(6)) {
                                                clean_done=1;
                                            }else {
                                                puppy_croute_push_pt(hit_f,f64_add(pad_mm,f64_from_i64(3)),cable_act);
                                                let ni=1;let best_d=f64_from_i64(1000000);
                                                if n_wp>2 {
                                                    let wi=1;
                                                    while wi<n_wp-1 {
                                                        let dd=puppy_cables_dist_f3(wp_buf+wi*24,hit_f);
                                                        if f64_lt(dd,best_d) {best_d=dd;ni=wi;}
                                                        wi=wi+1;
                                                    }
                                                }
                                                if n_wp>2 && f64_lt(best_d,min_wp_sep) {
                                                    m_copy(wp_buf+ni*24,hit_f,24);
                                                }else if n_wp<max_guides+2 {
                                                    let ins=1;let best_ins=f64_from_i64(1000000);
                                                    let wi=0;
                                                    while wi<n_wp-1 {
                                                        let dm=f64_add(puppy_cables_dist_f3(wp_buf+wi*24,hit_f),puppy_cables_dist_f3(hit_f,wp_buf+(wi+1)*24));
                                                        if f64_lt(dm,best_ins) {best_ins=dm;ins=wi+1;}
                                                        wi=wi+1;
                                                    }
                                                    let sh=n_wp;
                                                    while sh>ins {m_copy(wp_buf+sh*24,wp_buf+(sh-1)*24,24);sh=sh-1;}
                                                    m_copy(wp_buf+ins*24,hit_f,24);
                                                    n_wp=n_wp+1;
                                                }else if n_wp>2 {
                                                    m_copy(wp_buf+ni*24,hit_f,24);
                                                }
                                            }
                                        }
                                    }
                                    ref_it=ref_it+1;
                                }
                                if best_ref_g {cg_j_set(c,"guides",best_ref_g);}
                            }
                            }
                        }

                        // Restore length fields so auto-length knows whether lengthMm or maxLengthMm is primary.
                        if has_orig_len {cg_j_set(c,"lengthMm",cg_json_number(orig_len_nm));}
                        if has_orig_max {cg_j_set(c,"maxLengthMm",cg_json_number(orig_max_nm));}

                        // Swept-pose radial search if any animation frame still collides or violates bend radius.
                        if cg_count(clips)>0 {
                            let has_kl0=0;let kl0_nm=0;
                            if j_get(c,"lengthMm") {
                                let v0=cg_number(j_get(c,"lengthMm"));
                                if !cg_error && v0>0 {has_kl0=1;kl0_nm=v0;}
                                cg_error=0;
                                puppy_j_remove(c,"lengthMm");
                            }
                            puppy_croute_measure_clips(data,data_src,c,ia_id,ib_id,if_a,if_b,min_bend_rule,rad_nm,bodies,poses,clips,sweep_samples,w_arc,w_taut,w_bend,w_cols,w_flags,w_hits);
                            if load64(w_cols)>0 || (eff_bend>0 && load64(w_bend)<eff_bend) {
                                puppy_croute_route_swept(data,data_src,c,ia_id,ib_id,if_a,if_b,rules,min_bend_rule,eff_bend,rad_nm,pad_mm,bodies,poses,clips,sweep_samples,anchor_surface,max_off_mm);
                            }
                            if has_kl0 {cg_j_set(c,"lengthMm",cg_json_number(kl0_nm));}
                        }
                        if auto_length {
                            // Evaluate un-clamped natural arc across clips first.
                            let has_kl=0;let kl_nm=0;
                            if j_get(c,"lengthMm") {
                                let v1=cg_number(j_get(c,"lengthMm"));
                                if !cg_error && v1>0 {has_kl=1;kl_nm=v1;}
                                cg_error=0;
                                puppy_j_remove(c,"lengthMm");
                            }
                            puppy_croute_measure_clips(data,data_src,c,ia_id,ib_id,if_a,if_b,min_bend_rule,rad_nm,bodies,poses,clips,sweep_samples,w_arc,w_taut,w_bend,w_cols,w_flags,w_hits);
                            if has_kl {cg_j_set(c,"lengthMm",cg_json_number(kl_nm));}
                            let slack_nm=8000000;
                            if has_min_slack {slack_nm=min_slack_override;}
                            else if j_get(c,"minSlackMm") {
                                let cs=cg_number(j_get(c,"minSlackMm"));
                                if !cg_error && cs>=0 {slack_nm=cs;}
                                cg_error=0;
                            }
                            if has_orig_len {
                                let need_nm=load64(w_taut)+slack_nm;
                                if load64(w_arc)>need_nm {need_nm=load64(w_arc);}
                                need_nm=puppy_croute_round_up_half_mm(need_nm);
                                if need_nm<1000000 {need_nm=1000000;}
                                let chosen_len=need_nm;
                                if orig_len_nm>=need_nm {
                                    cg_j_set(c,"lengthMm",cg_json_number(orig_len_nm));
                                    puppy_croute_measure_clips(data,data_src,c,ia_id,ib_id,if_a,if_b,min_bend_rule,rad_nm,bodies,poses,clips,sweep_samples,w_arc,w_taut,w_bend,w_cols,w_flags,w_hits);
                                    if load64(w_cols)==0 && (eff_bend<=0 || load64(w_bend)>=eff_bend) {
                                        chosen_len=orig_len_nm;
                                    }
                                }
                                cg_j_set(c,"lengthMm",cg_json_number(chosen_len));
                                if has_orig_max {
                                    let mx_nm=puppy_croute_round_up_half_mm(chosen_len+slack_nm);
                                    if orig_max_nm>mx_nm {mx_nm=orig_max_nm;}
                                    cg_j_set(c,"maxLengthMm",cg_json_number(mx_nm));
                                }
                            }else {
                                let need_nm=load64(w_taut);
                                if load64(w_arc)>need_nm {need_nm=load64(w_arc);}
                                need_nm=puppy_croute_round_up_half_mm(need_nm+slack_nm);
                                if need_nm<1000000 {need_nm=1000000;}
                                if has_orig_max && orig_max_nm>=need_nm {
                                    cg_j_set(c,"maxLengthMm",cg_json_number(orig_max_nm));
                                }else {
                                    cg_j_set(c,"maxLengthMm",cg_json_number(need_nm));
                                }
                            }
                        }

                        // Final verification pass with sized length applied.
                        puppy_croute_measure_clips(data,data_src,c,ia_id,ib_id,if_a,if_b,min_bend_rule,rad_nm,bodies,poses,clips,sweep_samples,w_arc,w_taut,w_bend,w_cols,w_flags,w_hits);
                        if load64(w_cols)>0 && cg_count(clips)>0 {
                            puppy_croute_route_swept(data,data_src,c,ia_id,ib_id,if_a,if_b,rules,min_bend_rule,eff_bend,rad_nm,pad_mm,bodies,poses,clips,sweep_samples,anchor_surface,max_off_mm);
                            puppy_croute_measure_clips(data,data_src,c,ia_id,ib_id,if_a,if_b,min_bend_rule,rad_nm,bodies,poses,clips,sweep_samples,w_arc,w_taut,w_bend,w_cols,w_flags,w_hits);
                        }
                        let n_errs_p=m_take(8);let n_warns_p=m_take(8);
                        puppy_croute_defect_score(c,data,poses,bodies,rules,cname,ia_id,ib_id,eff_bend,load64(w_arc),load64(w_taut),load64(w_bend),load64(w_hits),load64(w_flags),n_errs_p,n_warns_p);
                        let new_errs=load64(n_errs_p);
                        let new_warns=load64(n_warns_p);
                        // Non-regression rollback guard: restore original route if routing worsened defects.
                        if new_errs>orig_errs || (new_errs==orig_errs && new_warns>orig_warns) {
                            if orig_guides {cg_j_set(c,"guides",j_parse(j_encode(orig_guides)));}else {puppy_j_remove(c,"guides");}
                            if has_orig_len {cg_j_set(c,"lengthMm",cg_json_number(orig_len_nm));}else {puppy_j_remove(c,"lengthMm");}
                            if has_orig_max {cg_j_set(c,"maxLengthMm",cg_json_number(orig_max_nm));}else {puppy_j_remove(c,"maxLengthMm");}
                            puppy_croute_measure_clips(data,data_src,c,ia_id,ib_id,if_a,if_b,min_bend_rule,rad_nm,bodies,poses,clips,sweep_samples,w_arc,w_taut,w_bend,w_cols,w_flags,w_hits);
                            puppy_croute_defect_score(c,data,poses,bodies,rules,cname,ia_id,ib_id,eff_bend,load64(w_arc),load64(w_taut),load64(w_bend),load64(w_hits),load64(w_flags),n_errs_p,n_warns_p);
                            new_errs=load64(n_errs_p);
                        }
                        let final_cols=load64(w_cols);
                        if new_errs==0 {routed_cnt=routed_cnt+1;}else {failed_cnt=failed_cnt+1;}
                        if rows_out {
                            let row=j_object();
                            let rstat="failed";
                            if new_errs==0 {rstat="routed";}
                            else if final_cols>0 {rstat="collision";}
                            cg_j_text(row,"name",cname);
                            cg_j_text(row,"id",cid_conn);
                            cg_j_text(row,"status",rstat);
                            cg_j_int(row,"guides",cg_j_count(j_get(c,"guides")));
                            j_add(row,"snappedPortA",j_new(5,snapped_a!=0));
                            j_add(row,"snappedPortB",j_new(5,snapped_b!=0));
                            if j_get(c,"lengthMm") {j_add(row,"lengthMm",cg_json_number(cg_number(j_get(c,"lengthMm"))));}
                            if j_get(c,"maxLengthMm") {j_add(row,"maxLengthMm",cg_json_number(cg_number(j_get(c,"maxLengthMm"))));}
                            j_add(row,"worstArcMm",cg_json_number(load64(w_arc)));
                            j_add(row,"worstTautMm",cg_json_number(load64(w_taut)));
                            j_add(row,"minBendRadiusMm",cg_json_number(load64(w_bend)));
                            cg_j_int(row,"collisionPoses",final_cols);
                            j_add(rows_out,0,row);
                        }
                    }
                }
            }else {
                skipped_cnt=skipped_cnt+1;
            }
        }
        c=load64(c+24);
    }

    puppy_mrc_free_bodies(bodies);
    if report_out {
        j_add(report_out,"ok",j_new(5,1));
        cg_j_int(report_out,"routed",routed_cnt);
        cg_j_int(report_out,"failed",failed_cnt);
        cg_j_int(report_out,"skipped",skipped_cnt);
        j_add(report_out,"cables",rows_out);
    }
    return doc;
}
