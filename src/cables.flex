// Live 3D shaded flexible cable & 3-wire ribbon renderer for mechanical.connections (kind: "cable").
// Supports link-attached guide waypoints ("guides"), multi-segment Hermite splines, arc-length & min-bend-radius evaluation.

global puppy_cables_mesh=0;
global puppy_cables_count=0;
global puppy_cables_alert=0;
global puppy_cables_err_count=0;
global puppy_cables_warn_count=0;
global puppy_cables_clamped=0;
global puppy_cables_clamped_name=0;
global puppy_cables_obs_recs=0;
global puppy_cables_obs_count=0;
global puppy_cables_obs_bytes=0;
global puppy_cables_obs_src_verts=0;
global puppy_cables_obs_src_tris=0;
global puppy_cables_inst_map=0;
global puppy_cables_inst_count=0;
global puppy_cables_inst_bytes=0;
global puppy_cables_cat_count=0;
global puppy_cables_cache=0;
global puppy_cables_cache_cap=96;
global puppy_cables_slot_bytes=11264;
global puppy_cables_cache_clamp_sig=0;
global puppy_cables_cache_vis_sig=0;
global puppy_cables_rec_contacts=0;
global puppy_cables_push_scratch=0;
global puppy_cables_ext=0;

fn puppy_cables_ext_buf() {
    if !puppy_cables_ext {
        let b=alloc(128);
        if b>0 {gui__zero(b,128);store64(b+40,-1);store64(b+56,-1);puppy_cables_ext=b;}
    }
    return puppy_cables_ext;
}

fn puppy_cables_free_plan() {
    if !puppy_cables_ext {return 1;}
    let e=puppy_cables_ext;
    let plan=load64(e);let cap=load64(e+16);
    if plan {syscall(11,plan,cap*560,0,0,0,0);store64(e,0);}
    store64(e+8,0);store64(e+16,0);
    store64(e+24,0);store64(e+32,0);
    store64(e+40,-1);store64(e+48,0);
    store64(e+56,-1);store64(e+64,0);
    store64(e+72,0);
    return 1;
}

fn puppy_cables_ensure_mesh_cache() {
    let e=puppy_cables_ext_buf();if !e {return 0;}
    let mc=load64(e+80);
    if mc {return mc;}
    let bytes=puppy_cables_cache_cap*48;
    let buf=alloc(bytes);
    if buf>0 {gui__zero(buf,bytes);store64(e+80,buf);}
    return buf;
}

fn puppy_cables_clear_mesh_valid() {
    if !puppy_cables_ext {return 1;}
    let mc=load64(puppy_cables_ext+80);
    if !mc {return 1;}
    let i=0;
    while i<puppy_cables_cache_cap {
        store64(mc+i*48+40,0);
        i=i+1;
    }
    return 1;
}

fn puppy_cables_free_mesh_cache() {
    if !puppy_cables_ext {return 1;}
    let e=puppy_cables_ext;
    let mc=load64(e+80);
    if mc {
        let i=0;
        while i<puppy_cables_cache_cap {
            let rec=mc+i*48;
            let bp=load64(rec);let bcap=load64(rec+8);
            if bp>0 {syscall(11,bp,bcap,0,0,0,0);}
            i=i+1;
        }
        syscall(11,mc,puppy_cables_cache_cap*48,0,0,0,0);
        store64(e+80,0);
    }
    let vbo=load64(e+88);let vcap=load64(e+96);
    if vbo {syscall(11,vbo,vcap,0,0,0,0);store64(e+88,0);store64(e+96,0);}
    let ht=load64(e+104);
    if ht {syscall(11,ht,16*16*64,0,0,0,0);store64(e+104,0);}
    return 1;
}

fn puppy_cables_ensure_cache() {
    if puppy_cables_cache {return puppy_cables_cache;}
    let bytes=puppy_cables_cache_cap*puppy_cables_slot_bytes;
    let buf=alloc(bytes);
    if buf>0 {gui__zero(buf,bytes);puppy_cables_cache=buf;}
    return puppy_cables_cache;
}

fn puppy_cables_invalidate_cache() {
    if puppy_cables_cache {gui__zero(puppy_cables_cache,puppy_cables_cache_cap*puppy_cables_slot_bytes);}
    puppy_cables_clear_mesh_valid();
    puppy_cables_cache_clamp_sig=0;
    puppy_cables_cache_vis_sig=0;
    return 1;
}

fn puppy_cables_free_obstacles() {
    if puppy_cables_obs_recs {
        let i=0;
        while i<puppy_cables_obs_count {
            let rec=puppy_cables_obs_recs+i*352;
            let snap=load64(rec);
            if snap {puppy_drop(snap);}
            let tb=load64(rec+8);let tsz=load64(rec+16);
            if tb>0 {syscall(11,tb,tsz,0,0,0,0);}
            let bb=load64(rec+24);let bsz=load64(rec+32);
            if bb>0 {syscall(11,bb,bsz,0,0,0,0);}
            i=i+1;
        }
        syscall(11,puppy_cables_obs_recs,puppy_cables_obs_bytes,0,0,0,0);
        puppy_cables_obs_recs=0;
    }
    if puppy_cables_inst_map {
        syscall(11,puppy_cables_inst_map,puppy_cables_inst_bytes,0,0,0,0);
        puppy_cables_inst_map=0;
    }
    puppy_cables_free_plan();
    puppy_cables_free_mesh_cache();
    puppy_cables_invalidate_cache();
    puppy_cables_inst_count=0;puppy_cables_inst_bytes=0;puppy_cables_cat_count=0;
    puppy_cables_obs_count=0;puppy_cables_obs_bytes=0;
    puppy_cables_obs_src_verts=0;puppy_cables_obs_src_tris=0;
    return 1;
}

fn puppy_cables_ensure_obstacles(project) {
    if !project || cad_project_is_studio(project) || !puppy_hover_verts || !puppy_hover_tris
        || !puppy_hover_part_boxes || !puppy_catalog || puppy_hover_part_count<=0 {
        return 0;
    }
    if puppy_cables_inst_map && puppy_cables_obs_src_verts==puppy_hover_verts
        && puppy_cables_obs_src_tris==puppy_hover_tris
        && (puppy_embed_mode || (puppy_cables_obs_recs && puppy_cables_obs_count>0)) {
        return puppy_cables_obs_count;
    }
    puppy_cables_free_obstacles();
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");
    let instances=j_get(data,"instances");
    let base_rows=puppy_asm_poses_ro(project);
    if !base_rows {base_rows=pc_assembly_poses(data);}
    if !base_rows {return 0;}

    let parts=j_parse(puppy_catalog+24);
    let pcount=cg_j_count(parts);
    if pcount>puppy_hover_part_count {pcount=puppy_hover_part_count;}
    if pcount<=0 {return 0;}
    puppy_cables_cat_count=pcount;

    // Build O(1) instance -> (base_pose[96], cat_idx[8]) and catalog -> instance maps
    let cat_to_inst=m_take(pcount*8);
    let cat_inst_ptr=m_take(pcount*8);
    let ci_init=0;
    while ci_init<pcount {store64(cat_to_inst+ci_init*8,-1);store64(cat_inst_ptr+ci_init*8,0);ci_init=ci_init+1;}
    let n_inst=cg_j_count(instances);
    if n_inst>0 {
        let ibytes=n_inst*112;
        let imap=alloc(ibytes);
        if imap>0 {
            gui__zero(imap,ibytes);
            let base_n=cg_count(base_rows);
            let p_cur=pc_first(parts);let pi_cur=0;
            let inst=pc_first(instances);let ii=0;
            while inst && ii<n_inst {
                let iid_i=j_string(inst,"id");
                let bp_i=0;
                if ii<base_n {
                    let row_i=cg_at(base_rows,ii);
                    if row_i && m_eq(load64(row_i),iid_i) {bp_i=load64(row_i+24);}
                }
                if !bp_i {bp_i=puppy_mrc_pose_for(base_rows,iid_i);}
                if bp_i {m_copy(imap+ii*112,bp_i,96);}
                let cidx=-1;
                if p_cur && pi_cur<pcount && m_eq(j_string(p_cur,"id"),iid_i) {
                    cidx=pi_cur;
                    store64(cat_to_inst+pi_cur*8,ii);
                    store64(cat_inst_ptr+pi_cur*8,inst);
                    p_cur=load64(p_cur+24);pi_cur=pi_cur+1;
                }else {
                    let p_s=pc_first(parts);let pi_s=0;
                    while p_s && pi_s<pcount {
                        if m_eq(j_string(p_s,"id"),iid_i) {
                            cidx=pi_s;
                            store64(cat_to_inst+pi_s*8,ii);
                            store64(cat_inst_ptr+pi_s*8,inst);
                            p_s=0;
                        }else {p_s=load64(p_s+24);pi_s=pi_s+1;}
                    }
                }
                store64(imap+ii*112+96,cidx);
                inst=load64(inst+24);ii=ii+1;
            }
            puppy_cables_inst_map=imap;
            puppy_cables_inst_count=n_inst;
            puppy_cables_inst_bytes=ibytes;
        }
    }
    if puppy_embed_mode {
        puppy_cables_obs_src_verts=puppy_hover_verts;
        puppy_cables_obs_src_tris=puppy_hover_tris;
        puppy_cables_obs_count=0;
        return 0;
    }

    let rbytes=pcount*352;
    let recs=alloc(rbytes);
    if recs<=0 {return 0;}
    gui__zero(recs,rbytes);
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));
    let inv_mil=f64_div(f64_from_i64(1),f64_from_i64(1000000));

    let rcnt=0;
    let p=pc_first(parts);let pi=0;
    while p && pi<pcount {
        let iid=j_string(p,"id");
        let inst_idx=load64(cat_to_inst+pi*8);
        let inst=load64(cat_inst_ptr+pi*8);
        let bp=0;
        if puppy_cables_inst_map && inst_idx>=0 {bp=puppy_cables_inst_map+inst_idx*112;}
        else {bp=puppy_mrc_pose_for(base_rows,iid);}
        let pb=puppy_hover_part_boxes+pi*64;
        let t0=load64(pb+48);let t1=load64(pb+56);
        let ntris=t1-t0;
        if bp && ntris>0 && (!inst || puppy_instance_collision_enabled(inst)) {
            let rec=recs+rcnt*352;
            store64(rec,puppy_snapshot(iid));
            m_copy(rec+48,pb,48);
            m_copy(rec+96,bp,96);
            m_copy(rec+192,ca_inverse(bp),96);
            store64(rec+288,inst_idx);
            let bx0=f64_mul(f64_from_i64(load64(pb)),inv_mil);
            let by0=f64_mul(f64_from_i64(load64(pb+8)),inv_mil);
            let bz0=f64_mul(f64_from_i64(load64(pb+16)),inv_mil);
            let bx1=f64_mul(f64_from_i64(load64(pb+24)),inv_mil);
            let by1=f64_mul(f64_from_i64(load64(pb+32)),inv_mil);
            let bz1=f64_mul(f64_from_i64(load64(pb+40)),inv_mil);
            let hx=f64_mul(half,f64_sub(bx1,bx0));
            let hy=f64_mul(half,f64_sub(by1,by0));
            let hz=f64_mul(half,f64_sub(bz1,bz0));
            store64(rec+296,f64_mul(half,f64_add(bx0,bx1)));
            store64(rec+304,f64_mul(half,f64_add(by0,by1)));
            store64(rec+312,f64_mul(half,f64_add(bz0,bz1)));
            store64(rec+320,f64_sqrt(f64_add(f64_mul(hx,hx),f64_add(f64_mul(hy,hy),f64_mul(hz,hz)))));
            store64(rec+328,pi);
            store64(rec+336,t0);
            store64(rec+344,ntris);
            rcnt=rcnt+1;
        }
        p=load64(p+24);pi=pi+1;
    }
    puppy_cables_obs_recs=recs;
    puppy_cables_obs_count=rcnt;
    puppy_cables_obs_bytes=rbytes;
    puppy_cables_obs_src_verts=puppy_hover_verts;
    puppy_cables_obs_src_tris=puppy_hover_tris;
    return rcnt;
}

fn puppy_cables_poses_equal(a,b) {
    let k=0;
    while k<96 {
        if load64(a+k)!=load64(b+k) {return 0;}
        k=k+8;
    }
    return 1;
}

fn puppy_cables_ensure_obs_bvh(rec) {
    if load64(rec+8)>0 {return 1;}
    if !puppy_hover_verts || !puppy_hover_tris {return 0;}
    let t0=load64(rec+336);let ntris=load64(rec+344);
    if ntris<=0 {return 0;}
    let tsz=ntris*144;let tbuf=alloc(tsz);
    let bsz=ntris*2*64;let bbuf=alloc(bsz);
    if tbuf<=0 || bbuf<=0 {
        if tbuf>0 {syscall(11,tbuf,tsz,0,0,0,0);}
        if bbuf>0 {syscall(11,bbuf,bsz,0,0,0,0);}
        return 0;
    }
    let k=0;
    while k<ntris {
        let htr=puppy_hover_tris+(t0+k)*72;
        let v0=puppy_hover_verts+load64(htr)*24;
        let v1=puppy_hover_verts+load64(htr+8)*24;
        let v2=puppy_hover_verts+load64(htr+16)*24;
        puppy_col_store_tri(tbuf+k*144,
            load64(v0),load64(v0+8),load64(v0+16),
            load64(v1),load64(v1+8),load64(v1+16),
            load64(v2),load64(v2+8),load64(v2+16));
        k=k+1;
    }
    let next_nd=m_take(8);store64(next_nd,0);
    let root=puppy_col_bvh_build(tbuf,0,ntris,bbuf,next_nd,0);
    store64(rec+8,tbuf);store64(rec+16,tsz);
    store64(rec+24,bbuf);store64(rec+32,bsz);store64(rec+40,root);
    return 1;
}

fn puppy_cables_prep_frame_obs(instances,pose_buf,pose_n,poses_list) {
    let cnt=puppy_cables_obs_count;
    if cnt<=0 || !puppy_cables_obs_recs {return 0;}
    let frame_obs=m_take(cnt*240);
    let inv_mil=f64_div(f64_from_i64(1),f64_from_i64(1000000));
    let tmp_nm=m_take(24);
    let i=0;
    while i<cnt {
        let rec=puppy_cables_obs_recs+i*352;
        let xf=frame_obs+i*240;
        let inst_idx=load64(rec+288);
        let pcur=0;
        if pose_buf && inst_idx>=0 && inst_idx<pose_n {
            pcur=pose_buf+inst_idx*96;
        }else {
            let iid=load64(rec)+24;
            pcur=puppy_cables_get_pose(instances,pose_buf,pose_n,poses_list,iid);
        }
        if !pcur {
            store64(xf,0);
        }else if puppy_cables_poses_equal(pcur,rec+96) {
            store64(xf,1);
            store64(xf+200,load64(rec+296));
            store64(xf+208,load64(rec+304));
            store64(xf+216,load64(rec+312));
            store64(xf+224,load64(rec+320));
        }else {
            store64(xf,2);
            let minv=ca_product(rec+96,ca_inverse(pcur));
            let mfwd=ca_product(pcur,rec+192);
            m_copy(xf+8,minv,96);
            m_copy(xf+104,mfwd,96);
            puppy_cables_xform_pt_mm(xf+104,rec+296,tmp_nm);
            store64(xf+200,f64_mul(f64_from_i64(load64(tmp_nm)),inv_mil));
            store64(xf+208,f64_mul(f64_from_i64(load64(tmp_nm+8)),inv_mil));
            store64(xf+216,f64_mul(f64_from_i64(load64(tmp_nm+16)),inv_mil));
            store64(xf+224,load64(rec+320));
        }
        i=i+1;
    }
    return frame_obs;
}

fn puppy_cables_pts_aabb(pts,npts,margin_mm,out_min_f3,out_max_f3) {
    if !pts || npts<=0 {return 0;}
    let x0=load64(pts);let y0=load64(pts+8);let z0=load64(pts+16);
    let x1=x0;let y1=y0;let z1=z0;
    let i=1;
    while i<npts {
        let p=pts+i*24;
        let px=load64(p);let py=load64(p+8);let pz=load64(p+16);
        if f64_lt(px,x0) {x0=px;} else if f64_lt(x1,px) {x1=px;}
        if f64_lt(py,y0) {y0=py;} else if f64_lt(y1,py) {y1=py;}
        if f64_lt(pz,z0) {z0=pz;} else if f64_lt(z1,pz) {z1=pz;}
        i=i+1;
    }
    store64(out_min_f3,f64_sub(x0,margin_mm));
    store64(out_min_f3+8,f64_sub(y0,margin_mm));
    store64(out_min_f3+16,f64_sub(z0,margin_mm));
    store64(out_max_f3,f64_add(x1,margin_mm));
    store64(out_max_f3+8,f64_add(y1,margin_mm));
    store64(out_max_f3+16,f64_add(z1,margin_mm));
    return 1;
}

fn puppy_cables_filter_obs(c,frame_obs,bmin_f3,bmax_f3,pad_mm,out_idx) {
    let cnt=puppy_cables_obs_count;
    if cnt<=0 || !frame_obs || !out_idx {return 0;}
    let cid=j_string(c,"cableInstanceId");
    let pida=j_string(c,"plugInstanceAId");
    let pidb=j_string(c,"plugInstanceBId");
    let fzero=f64_from_i64(0);
    let x0=load64(bmin_f3);let y0=load64(bmin_f3+8);let z0=load64(bmin_f3+16);
    let x1=load64(bmax_f3);let y1=load64(bmax_f3+8);let z1=load64(bmax_f3+16);
    let n_act=0;
    let i=0;
    while i<cnt {
        let xf=frame_obs+i*240;
        if load64(xf) {
            let rec=puppy_cables_obs_recs+i*352;
            let iid=load64(rec)+24;
            if !(m_len(cid) && m_eq(iid,cid)) && !(m_len(pida) && m_eq(iid,pida)) && !(m_len(pidb) && m_eq(iid,pidb)) {
                let wx=load64(xf+200);let wy=load64(xf+208);let wz=load64(xf+216);
                let rr=f64_add(load64(xf+224),pad_mm);
                let dx=fzero;if f64_lt(wx,x0) {dx=f64_sub(x0,wx);} else if f64_lt(x1,wx) {dx=f64_sub(wx,x1);}
                let dy=fzero;if f64_lt(wy,y0) {dy=f64_sub(y0,wy);} else if f64_lt(y1,wy) {dy=f64_sub(wy,y1);}
                let dz=fzero;if f64_lt(wz,z0) {dz=f64_sub(z0,wz);} else if f64_lt(z1,wz) {dz=f64_sub(wz,z1);}
                let d2=f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)));
                if !f64_lt(f64_mul(rr,rr),d2) {
                    store64(out_idx+n_act*8,i);
                    n_act=n_act+1;
                }
            }
        }
        i=i+1;
    }
    return n_act;
}

fn puppy_cables_xform_pt_mm(pose,pt_f3,out_nm) {
    let mil=f64_from_i64(1000000);
    let lx=f64_to_i64_round(f64_mul(load64(pt_f3),mil));
    let ly=f64_to_i64_round(f64_mul(load64(pt_f3+8),mil));
    let lz=f64_to_i64_round(f64_mul(load64(pt_f3+16),mil));
    store64(out_nm,(load64(pose)*lx+load64(pose+8)*ly+load64(pose+16)*lz)/1000000+load64(pose+72));
    store64(out_nm+8,(load64(pose+24)*lx+load64(pose+32)*ly+load64(pose+40)*lz)/1000000+load64(pose+80));
    store64(out_nm+16,(load64(pose+48)*lx+load64(pose+56)*ly+load64(pose+64)*lz)/1000000+load64(pose+88));
    return 1;
}

fn puppy_cables_point_hits_solids(pt_f3,pad_mm,frame_obs,act_idx,n_act) {
    if n_act<=0 || !frame_obs || !act_idx {return 0;}
    let mil=f64_from_i64(1000000);
    let inv_mil=f64_div(f64_from_i64(1),mil);
    let pad_nm=f64_to_i64_round(f64_mul(pad_mm,mil));
    if !puppy_cables_push_scratch {puppy_cables_push_scratch=alloc(1024);}
    let q_nm=puppy_cables_push_scratch+512;
    let c_pt=puppy_cables_push_scratch+536;let c_n=puppy_cables_push_scratch+560;
    let px_w=load64(pt_f3);let py_w=load64(pt_f3+8);let pz_w=load64(pt_f3+16);
    let ai=0;
    while ai<n_act {
        let i=load64(act_idx+ai*8);
        let xf=frame_obs+i*240;
        let act=load64(xf);
        if act {
            let sdx=f64_sub(px_w,load64(xf+200));
            let sdy=f64_sub(py_w,load64(xf+208));
            let sdz=f64_sub(pz_w,load64(xf+216));
            let rr=f64_add(load64(xf+224),pad_mm);
            let sd2=f64_add(f64_mul(sdx,sdx),f64_add(f64_mul(sdy,sdy),f64_mul(sdz,sdz)));
            if !f64_lt(f64_mul(rr,rr),sd2) {
                let rec=puppy_cables_obs_recs+i*352;
                if act==1 {
                    store64(q_nm,f64_to_i64_round(f64_mul(px_w,mil)));
                    store64(q_nm+8,f64_to_i64_round(f64_mul(py_w,mil)));
                    store64(q_nm+16,f64_to_i64_round(f64_mul(pz_w,mil)));
                }else {
                    puppy_cables_xform_pt_mm(xf+8,pt_f3,q_nm);
                }
                let qx=load64(q_nm);let qy=load64(q_nm+8);let qz=load64(q_nm+16);
                if qx>=load64(rec+48)-pad_nm && qx<=load64(rec+72)+pad_nm
                    && qy>=load64(rec+56)-pad_nm && qy<=load64(rec+80)+pad_nm
                    && qz>=load64(rec+64)-pad_nm && qz<=load64(rec+88)+pad_nm {
                    if !load64(rec+8) {puppy_cables_ensure_obs_bvh(rec);}
                    let tris=load64(rec+8);let bvh=load64(rec+24);let root=load64(rec+40);
                    if tris>0 {
                        let qx_mm=f64_mul(f64_from_i64(qx),inv_mil);
                        let qy_mm=f64_mul(f64_from_i64(qy),inv_mil);
                        let qz_mm=f64_mul(f64_from_i64(qz),inv_mil);
                        if puppy_col_nearest_surface(qx_mm,qy_mm,qz_mm,tris,bvh,root,pad_mm,c_pt,c_n) {return 1;}
                        if qx>=load64(rec+48) && qx<=load64(rec+72)
                            && qy>=load64(rec+56) && qy<=load64(rec+80)
                            && qz>=load64(rec+64) && qz<=load64(rec+88) {
                            if puppy_col_point_inside(qx,qy,qz,tris,bvh,root,0,0,0) {return 1;}
                        }
                    }
                }
            }
        }
        ai=ai+1;
    }
    return 0;
}

fn puppy_cables_push_single_pass(pt_f3,pad_mm,frame_obs,act_idx,n_act,out_n1_f3,out_oppose_ptr) {
    if out_oppose_ptr {store64(out_oppose_ptr,0);}
    if n_act<=0 || !frame_obs || !act_idx {return 0;}
    let mil=f64_from_i64(1000000);
    let inv_mil=f64_div(f64_from_i64(1),mil);
    let fzero=f64_from_i64(0);
    let neg_thresh=f64_div(f64_from_i64(-35),f64_from_i64(100));
    let pad_nm=f64_to_i64_round(f64_mul(pad_mm,mil));
    if !puppy_cables_push_scratch {puppy_cables_push_scratch=alloc(1024);}
    let q_nm=puppy_cables_push_scratch;
    let c_pt=puppy_cables_push_scratch+24;let c_n=puppy_cables_push_scratch+48;let dir=puppy_cables_push_scratch+72;
    let prev_w=puppy_cables_push_scratch+96;let tmp_n=puppy_cables_push_scratch+120;
    let hit_cnt=0;
    let oppose=0;
    let ai=0;
    while ai<n_act {
        let i=load64(act_idx+ai*8);
        let xf=frame_obs+i*240;
        let act=load64(xf);
        if act {
            let px_w=load64(pt_f3);let py_w=load64(pt_f3+8);let pz_w=load64(pt_f3+16);
            let sdx=f64_sub(px_w,load64(xf+200));
            let sdy=f64_sub(py_w,load64(xf+208));
            let sdz=f64_sub(pz_w,load64(xf+216));
            let rr=f64_add(load64(xf+224),pad_mm);
            let sd2=f64_add(f64_mul(sdx,sdx),f64_add(f64_mul(sdy,sdy),f64_mul(sdz,sdz)));
            if !f64_lt(f64_mul(rr,rr),sd2) {
                let rec=puppy_cables_obs_recs+i*352;
                if act==1 {
                    store64(q_nm,f64_to_i64_round(f64_mul(px_w,mil)));
                    store64(q_nm+8,f64_to_i64_round(f64_mul(py_w,mil)));
                    store64(q_nm+16,f64_to_i64_round(f64_mul(pz_w,mil)));
                }else {
                    puppy_cables_xform_pt_mm(xf+8,pt_f3,q_nm);
                }
                let qx=load64(q_nm);let qy=load64(q_nm+8);let qz=load64(q_nm+16);
                if qx>=load64(rec+48)-pad_nm && qx<=load64(rec+72)+pad_nm
                    && qy>=load64(rec+56)-pad_nm && qy<=load64(rec+80)+pad_nm
                    && qz>=load64(rec+64)-pad_nm && qz<=load64(rec+88)+pad_nm {
                    if !load64(rec+8) {puppy_cables_ensure_obs_bvh(rec);}
                    let tris=load64(rec+8);let bvh=load64(rec+24);let root=load64(rec+40);
                    if tris>0 {
                    let qx_mm=f64_mul(f64_from_i64(qx),inv_mil);
                    let qy_mm=f64_mul(f64_from_i64(qy),inv_mil);
                    let qz_mm=f64_mul(f64_from_i64(qz),inv_mil);
                    let hit=puppy_col_nearest_surface(qx_mm,qy_mm,qz_mm,tris,bvh,root,pad_mm,c_pt,c_n);
                    if hit {
                        let dqx=f64_sub(qx_mm,load64(c_pt));
                        let dqy=f64_sub(qy_mm,load64(c_pt+8));
                        let dqz=f64_sub(qz_mm,load64(c_pt+16));
                        let dot_n=f64_add(f64_mul(dqx,load64(c_n)),f64_add(f64_mul(dqy,load64(c_n+8)),f64_mul(dqz,load64(c_n+16))));
                        if f64_lt(fzero,dot_n) {
                            store64(dir,dqx);store64(dir+8,dqy);store64(dir+16,dqz);
                            if !puppy_cables_norm_f3(dir) {m_copy(dir,c_n,24);puppy_cables_norm_f3(dir);}
                        }else {
                            if puppy_col_point_inside(qx,qy,qz,tris,bvh,root,0,0,0) {
                                m_copy(dir,c_n,24);puppy_cables_norm_f3(dir);
                            }else {
                                store64(dir,dqx);store64(dir+8,dqy);store64(dir+16,dqz);
                                if !puppy_cables_norm_f3(dir) {m_copy(dir,c_n,24);puppy_cables_norm_f3(dir);}
                            }
                        }
                    }else if qx>=load64(rec+48) && qx<=load64(rec+72)
                        && qy>=load64(rec+56) && qy<=load64(rec+80)
                        && qz>=load64(rec+64) && qz<=load64(rec+88) {
                        if puppy_col_point_inside(qx,qy,qz,tris,bvh,root,0,0,0) {
                            hit=puppy_col_nearest_surface(qx_mm,qy_mm,qz_mm,tris,bvh,root,f64_from_i64(1000),c_pt,c_n);
                            if hit {m_copy(dir,c_n,24);puppy_cables_norm_f3(dir);}
                        }
                    }
                    if hit {
                        if puppy_cables_rec_contacts {
                            let rc=load64(puppy_cables_rec_contacts);
                            if rc>=0 {
                                let dup=0;let rj=0;
                                while rj<rc {if load64(puppy_cables_rec_contacts+8+rj*8)==i {dup=1;rj=rc;}else {rj=rj+1;}}
                                if !dup {
                                    if rc<8 {store64(puppy_cables_rec_contacts+8+rc*8,i);store64(puppy_cables_rec_contacts,rc+1);}
                                    else {store64(puppy_cables_rec_contacts,-1);}
                                }
                            }
                        }
                        m_copy(prev_w,pt_f3,24);
                        let nx_mm=f64_add(load64(c_pt),f64_mul(pad_mm,load64(dir)));
                        let ny_mm=f64_add(load64(c_pt+8),f64_mul(pad_mm,load64(dir+8)));
                        let nz_mm=f64_add(load64(c_pt+16),f64_mul(pad_mm,load64(dir+16)));
                        if act==1 {
                            store64(pt_f3,nx_mm);store64(pt_f3+8,ny_mm);store64(pt_f3+16,nz_mm);
                        }else {
                            let tmp_f=puppy_cables_push_scratch+144;let out_nm=puppy_cables_push_scratch+168;
                            store64(tmp_f,nx_mm);store64(tmp_f+8,ny_mm);store64(tmp_f+16,nz_mm);
                            puppy_cables_xform_pt_mm(xf+104,tmp_f,out_nm);
                            store64(pt_f3,f64_mul(f64_from_i64(load64(out_nm)),inv_mil));
                            store64(pt_f3+8,f64_mul(f64_from_i64(load64(out_nm+8)),inv_mil));
                            store64(pt_f3+16,f64_mul(f64_from_i64(load64(out_nm+16)),inv_mil));
                        }
                        store64(tmp_n,f64_sub(load64(pt_f3),load64(prev_w)));
                        store64(tmp_n+8,f64_sub(load64(pt_f3+8),load64(prev_w+8)));
                        store64(tmp_n+16,f64_sub(load64(pt_f3+16),load64(prev_w+16)));
                        if puppy_cables_norm_f3(tmp_n) {
                            if hit_cnt==0 && out_n1_f3 {
                                m_copy(out_n1_f3,tmp_n,24);
                            }else if hit_cnt>0 && out_n1_f3 {
                                if f64_lt(puppy_cables_dot_f3(tmp_n,out_n1_f3),neg_thresh) {oppose=1;}
                            }
                        }
                        hit_cnt=hit_cnt+1;
                    }
                    }
                }
            }
        }
        ai=ai+1;
    }
    if out_oppose_ptr {store64(out_oppose_ptr,oppose);}
    return hit_cnt;
}

fn puppy_cables_escape_pinch(pt_f3,orig_f3,n1_f3,pad_mm,frame_obs,act_idx,n_act,ref_f3) {
    let fzero=f64_from_i64(0);let fone=f64_from_i64(1);
    let nbuf=m_take(24);
    m_copy(nbuf,n1_f3,24);
    if !puppy_cables_norm_f3(nbuf) {
        store64(nbuf,fzero);store64(nbuf+8,fzero);store64(nbuf+16,fone);
    }
    let nz=load64(nbuf+16);
    if f64_lt(nz,fzero) {nz=f64_sub(fzero,nz);}
    let up=m_take(24);
    if f64_lt(f64_div(f64_from_i64(9),f64_from_i64(10)),nz) {
        store64(up,fone);store64(up+8,fzero);store64(up+16,fzero);
    }else {
        store64(up,fzero);store64(up+8,fzero);store64(up+16,fone);
    }
    let t1=m_take(24);let t2=m_take(24);
    puppy_cables_cross_f3(t1,up,nbuf);puppy_cables_norm_f3(t1);
    puppy_cables_cross_f3(t2,nbuf,t1);puppy_cables_norm_f3(t2);

    let dirs=m_take(8*24);
    let d_diag=f64_div(f64_from_i64(70710678),f64_from_i64(100000000));
    let k=0;
    while k<3 {
        let a=load64(t1+k*8);let b=load64(t2+k*8);
        store64(dirs+k*8,a);
        store64(dirs+24+k*8,f64_sub(fzero,a));
        store64(dirs+48+k*8,b);
        store64(dirs+72+k*8,f64_sub(fzero,b));
        store64(dirs+96+k*8,f64_mul(f64_add(a,b),d_diag));
        store64(dirs+120+k*8,f64_mul(f64_sub(a,b),d_diag));
        store64(dirs+144+k*8,f64_mul(f64_sub(b,a),d_diag));
        store64(dirs+168+k*8,f64_mul(f64_sub(fzero,f64_add(a,b)),d_diag));
        k=k+1;
    }

    let rads=m_take(4*8);
    store64(rads,f64_from_i64(8));
    store64(rads+8,f64_from_i64(16));
    store64(rads+16,f64_from_i64(28));
    store64(rads+24,f64_from_i64(42));

    let kref=f64_div(f64_from_i64(55),f64_from_i64(100));
    let cand=m_take(24);let best_pt=m_take(24);
    let best_ok=0;let best_sc=fzero;let found_lvl=-1;
    let ri=0;
    while ri<4 {
        if found_lvl>=0 && (!ref_f3 || ri>found_lvl+1) {ri=4;}
        else {
            let r=load64(rads+ri*8);
            let di=0;
            while di<4 {
                let dptr=dirs+di*24;
                k=0;
                while k<3 {
                    store64(cand+k*8,f64_add(load64(orig_f3+k*8),f64_mul(r,load64(dptr+k*8))));
                    k=k+1;
                }
                if !puppy_cables_point_hits_solids(cand,pad_mm,frame_obs,act_idx,n_act) {
                    let sc=r;
                    if ref_f3 {sc=f64_add(sc,f64_mul(kref,puppy_cables_dist_f3(cand,ref_f3)));}
                    if !best_ok || f64_lt(sc,best_sc) {
                        best_ok=1;best_sc=sc;m_copy(best_pt,cand,24);
                    }
                    if found_lvl<0 {found_lvl=ri;}
                }
                di=di+1;
            }
            ri=ri+1;
        }
    }
    if !best_ok {
        let drads=m_take(3*8);
        store64(drads,f64_from_i64(10));
        store64(drads+8,f64_from_i64(20));
        store64(drads+16,f64_from_i64(34));
        ri=0;
        while ri<3 {
            if found_lvl>=0 && (!ref_f3 || ri>found_lvl+1) {ri=3;}
            else {
                let r=load64(drads+ri*8);
                let di=4;
                while di<8 {
                    let dptr=dirs+di*24;
                    k=0;
                    while k<3 {
                        store64(cand+k*8,f64_add(load64(orig_f3+k*8),f64_mul(r,load64(dptr+k*8))));
                        k=k+1;
                    }
                    if !puppy_cables_point_hits_solids(cand,pad_mm,frame_obs,act_idx,n_act) {
                        let sc=r;
                        if ref_f3 {sc=f64_add(sc,f64_mul(kref,puppy_cables_dist_f3(cand,ref_f3)));}
                        if !best_ok || f64_lt(sc,best_sc) {
                            best_ok=1;best_sc=sc;m_copy(best_pt,cand,24);
                        }
                        if found_lvl<0 {found_lvl=ri;}
                    }
                    di=di+1;
                }
                ri=ri+1;
            }
        }
    }
    if !best_ok {
        let nrads=m_take(3*8);
        store64(nrads,f64_from_i64(12));
        store64(nrads+8,f64_from_i64(24));
        store64(nrads+16,f64_from_i64(36));
        let ni=0;
        while ni<3 {
            let r=load64(nrads+ni*8);
            let sgn=-1;
            while sgn<=1 {
                let fs=f64_mul(r,f64_from_i64(sgn));
                k=0;
                while k<3 {
                    store64(cand+k*8,f64_add(load64(orig_f3+k*8),f64_mul(fs,load64(nbuf+k*8))));
                    k=k+1;
                }
                if !puppy_cables_point_hits_solids(cand,pad_mm,frame_obs,act_idx,n_act) {
                    let sc=r;
                    if ref_f3 {sc=f64_add(sc,f64_mul(kref,puppy_cables_dist_f3(cand,ref_f3)));}
                    if !best_ok || f64_lt(sc,best_sc) {
                        best_ok=1;best_sc=sc;m_copy(best_pt,cand,24);
                    }
                }
                sgn=sgn+2;
            }
            ni=ni+1;
        }
    }
    if best_ok {
        m_copy(pt_f3,best_pt,24);
        return 1;
    }
    return 0;
}

fn puppy_cables_push_point_solids_ex(pt_f3,pad_mm,frame_obs,act_idx,n_act,ref_f3) {
    if n_act<=0 || !frame_obs || !act_idx {return 0;}
    if !puppy_cables_push_scratch {puppy_cables_push_scratch=alloc(1024);}
    let orig_f3=puppy_cables_push_scratch+256;
    m_copy(orig_f3,pt_f3,24);
    let n1_buf=puppy_cables_push_scratch+280;let opp_ptr=puppy_cables_push_scratch+304;
    let h1=puppy_cables_push_single_pass(pt_f3,pad_mm,frame_obs,act_idx,n_act,n1_buf,opp_ptr);
    if h1==0 {return 0;}
    if h1==1 {return 1;}
    if !load64(opp_ptr) {
        let n2_buf=puppy_cables_push_scratch+312;let opp2_ptr=puppy_cables_push_scratch+336;
        let h2=puppy_cables_push_single_pass(pt_f3,pad_mm,frame_obs,act_idx,n_act,n2_buf,opp2_ptr);
        if h2==0 {return 1;}
    }
    puppy_cables_escape_pinch(pt_f3,orig_f3,n1_buf,pad_mm,frame_obs,act_idx,n_act,ref_f3);
    return 1;
}

fn puppy_cables_push_point_solids(pt_f3,pad_mm,frame_obs,act_idx,n_act) {
    return puppy_cables_push_point_solids_ex(pt_f3,pad_mm,frame_obs,act_idx,n_act,0);
}

fn puppy_cables_curve_hits_solids(pts,npts,pad_mm,frame_obs,act_idx,n_act) {
    if !pts || npts<5 || !frame_obs || n_act<=0 {return 0;}
    let pa=pts;let pb=pts+(npts-1)*24;
    let min_end=f64_from_i64(5);
    let hit_pad=f64_mul(pad_mm,f64_div(f64_from_i64(68),f64_from_i64(100)));
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));
    let q=m_take(24);
    let s=2;
    while s<npts-2 {
        let p=pts+s*24;
        if !f64_lt(puppy_cables_dist_f3(p,pa),min_end) && !f64_lt(puppy_cables_dist_f3(p,pb),min_end) {
            if puppy_cables_point_hits_solids(p,hit_pad,frame_obs,act_idx,n_act) {return 1;}
            if s<npts-3 {
                let p_next=pts+(s+1)*24;
                if !f64_lt(puppy_cables_dist_f3(p_next,pa),min_end) && !f64_lt(puppy_cables_dist_f3(p_next,pb),min_end) {
                    let k=0;
                    while k<3 {
                        store64(q+k*8,f64_mul(half,f64_add(load64(p+k*8),load64(p_next+k*8))));
                        k=k+1;
                    }
                    if puppy_cables_point_hits_solids(q,hit_pad,frame_obs,act_idx,n_act) {return 1;}
                }
            }
        }
        s=s+1;
    }
    return 0;
}

fn puppy_cables_poly_penetrates(pts,n,pad_chk,frame_obs,act_idx,n_act) {
    if !pts || n<5 || !frame_obs || n_act<=0 {return 0;}
    let pa=pts;let pb=pts+(n-1)*24;
    let min_end=f64_from_i64(4);
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));
    let q=m_take(24);
    let s=2;
    while s<n-2 {
        let p=pts+s*24;
        if !f64_lt(puppy_cables_dist_f3(p,pa),min_end) && !f64_lt(puppy_cables_dist_f3(p,pb),min_end) {
            if puppy_cables_point_hits_solids(p,pad_chk,frame_obs,act_idx,n_act) {return 1;}
            if s<n-3 {
                let p_next=pts+(s+1)*24;
                if !f64_lt(puppy_cables_dist_f3(p_next,pa),min_end) && !f64_lt(puppy_cables_dist_f3(p_next,pb),min_end) {
                    let k=0;
                    while k<3 {
                        store64(q+k*8,f64_mul(half,f64_add(load64(p+k*8),load64(p_next+k*8))));
                        k=k+1;
                    }
                    if puppy_cables_point_hits_solids(q,pad_chk,frame_obs,act_idx,n_act) {return 1;}
                }
            }
        }
        s=s+1;
    }
    return 0;
}

fn puppy_cables_resample_poly(src_pts,src_n,dst_pts,dst_n) {
    if src_n<=0 || dst_n<=1 {return 0;}
    let cum=m_take(src_n*8);
    store64(cum,f64_from_i64(0));
    let i=1;
    while i<src_n {
        let d=puppy_cables_dist_f3(src_pts+(i-1)*24,src_pts+i*24);
        store64(cum+i*8,f64_add(load64(cum+(i-1)*8),d));
        i=i+1;
    }
    let total=load64(cum+(src_n-1)*8);
    m_copy(dst_pts,src_pts,24);
    m_copy(dst_pts+(dst_n-1)*24,src_pts+(src_n-1)*24,24);
    let fnm1=f64_from_i64(dst_n-1);
    let j=1;let si=1;
    while j<dst_n-1 {
        let tgt=f64_div(f64_mul(total,f64_from_i64(j)),fnm1);
        while si<src_n-1 && f64_lt(load64(cum+si*8),tgt) {si=si+1;}
        let c0=load64(cum+(si-1)*8);let c1=load64(cum+si*8);
        let seg=f64_sub(c1,c0);
        let t=f64_from_i64(0);
        if f64_lt(f64_div(f64_from_i64(1),f64_from_i64(10000)),seg) {
            t=f64_div(f64_sub(tgt,c0),seg);
        }
        let k=0;
        while k<3 {
            let p0=load64(src_pts+(si-1)*24+k*8);
            let p1=load64(src_pts+si*24+k*8);
            store64(dst_pts+j*24+k*8,f64_add(p0,f64_mul(t,f64_sub(p1,p0))));
            k=k+1;
        }
        j=j+1;
    }
    return 1;
}

fn puppy_cables_pin_stubs(nodes,n,pa,da,pb,db,stub_a,stub_b) {
    let k=0;
    while k<3 {
        let p0=load64(pa+k*8);let p1=load64(pb+k*8);
        store64(nodes+k*8,p0);
        store64(nodes+24+k*8,f64_add(p0,f64_mul(stub_a,load64(da+k*8))));
        store64(nodes+(n-1)*24+k*8,p1);
        store64(nodes+(n-2)*24+k*8,f64_add(p1,f64_mul(stub_b,load64(db+k*8))));
        k=k+1;
    }
    return 1;
}

fn puppy_cables_push_seg_mid(nodes,i,n,pad_mm,frame_obs,act_idx,n_act,mid_buf,orig_buf) {
    let k=0;
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));
    while k<3 {
        let mv=f64_mul(half,f64_add(load64(nodes+i*24+k*8),load64(nodes+(i+1)*24+k*8)));
        store64(mid_buf+k*8,mv);store64(orig_buf+k*8,mv);
        k=k+1;
    }
    if puppy_cables_push_point_solids_ex(mid_buf,pad_mm,frame_obs,act_idx,n_act,nodes+i*24) {
        let f0=(i>=2 && i<=n-3);
        let f1=(i+1>=2 && i+1<=n-3);
        if f0 || f1 {
            let sc=f64_from_i64(1);
            if f0 && f1 {sc=f64_div(f64_from_i64(85),f64_from_i64(100));}
            k=0;
            while k<3 {
                let d=f64_mul(sc,f64_sub(load64(mid_buf+k*8),load64(orig_buf+k*8)));
                if f0 {store64(nodes+i*24+k*8,f64_add(load64(nodes+i*24+k*8),d));}
                if f1 {store64(nodes+(i+1)*24+k*8,f64_add(load64(nodes+(i+1)*24+k*8),d));}
                k=k+1;
            }
        }
    }
    return 1;
}

fn puppy_cables_pbd_geodesic(init_pts,init_n,pa,da,pb,db,pad_mm,frame_obs,act_idx,n_act,nodes,n_nodes) {
    puppy_cables_resample_poly(init_pts,init_n,nodes,n_nodes);
    let stub=f64_from_i64(4);
    puppy_cables_pin_stubs(nodes,n_nodes,pa,da,pb,db,stub,stub);
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));
    let sor=f64_div(f64_from_i64(140),f64_from_i64(100));
    let tol2=f64_div(f64_from_i64(16),f64_from_i64(10000));
    let mid_buf=m_take(24);let orig_buf=m_take(24);
    let it=0;
    while it<18 {
        let max_d2=f64_from_i64(0);
        let i=2;
        while i<n_nodes-2 {
            let ox=load64(nodes+i*24);let oy=load64(nodes+i*24+8);let oz=load64(nodes+i*24+16);
            let k=0;
            while k<3 {
                let p_i=load64(nodes+i*24+k*8);
                let avg=f64_mul(half,f64_add(load64(nodes+(i-1)*24+k*8),load64(nodes+(i+1)*24+k*8)));
                store64(nodes+i*24+k*8,f64_add(p_i,f64_mul(sor,f64_sub(avg,p_i))));
                k=k+1;
            }
            puppy_cables_push_single_pass(nodes+i*24,pad_mm,frame_obs,act_idx,n_act,0,0);
            let dx=f64_sub(load64(nodes+i*24),ox);
            let dy=f64_sub(load64(nodes+i*24+8),oy);
            let dz=f64_sub(load64(nodes+i*24+16),oz);
            let d2=f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)));
            if f64_lt(max_d2,d2) {max_d2=d2;}
            i=i+1;
        }
        i=n_nodes-3;
        while i>=2 {
            let ox=load64(nodes+i*24);let oy=load64(nodes+i*24+8);let oz=load64(nodes+i*24+16);
            let k=0;
            while k<3 {
                let p_i=load64(nodes+i*24+k*8);
                let avg=f64_mul(half,f64_add(load64(nodes+(i-1)*24+k*8),load64(nodes+(i+1)*24+k*8)));
                store64(nodes+i*24+k*8,f64_add(p_i,f64_mul(sor,f64_sub(avg,p_i))));
                k=k+1;
            }
            puppy_cables_push_single_pass(nodes+i*24,pad_mm,frame_obs,act_idx,n_act,0,0);
            let dx=f64_sub(load64(nodes+i*24),ox);
            let dy=f64_sub(load64(nodes+i*24+8),oy);
            let dz=f64_sub(load64(nodes+i*24+16),oz);
            let d2=f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)));
            if f64_lt(max_d2,d2) {max_d2=d2;}
            i=i-1;
        }
        if it>=10 && (it&1)==0 {
            i=1;
            while i<n_nodes-2 {
                puppy_cables_push_seg_mid(nodes,i,n_nodes,pad_mm,frame_obs,act_idx,n_act,mid_buf,orig_buf);
                i=i+1;
            }
        }
        puppy_cables_pin_stubs(nodes,n_nodes,pa,da,pb,db,stub,stub);
        if it>=6 && f64_lt(max_d2,tol2) {it=18;}
        else {it=it+1;}
    }
    let len=f64_from_i64(0);
    let s=0;
    while s<n_nodes-1 {
        len=f64_add(len,puppy_cables_dist_f3(nodes+s*24,nodes+(s+1)*24));
        s=s+1;
    }
    return len;
}

fn puppy_cables_proj_dist_1hop(pts,n,pin_lo,pin_hi,ds,rev,eps) {
    let one=f64_from_i64(1);let zero=f64_from_i64(0);
    let idx=pin_lo-1;
    if rev {idx=n-1-pin_hi;}
    while (!rev && idx<n-pin_hi) || (rev && idx>=pin_lo-1) {
        let p0=pts+idx*24;let p1=pts+(idx+1)*24;
        let l=puppy_cables_dist_f3(p0,p1);
        if f64_lt(eps,l) {
            let w0=one;if idx<pin_lo {w0=zero;}
            let w1=one;if idx+1>n-1-pin_hi {w1=zero;}
            let ws=f64_add(w0,w1);
            if f64_lt(eps,ws) {
                let corr=f64_div(f64_sub(l,ds),f64_mul(l,ws));
                let k=0;
                while k<3 {
                    let d=f64_sub(load64(p1+k*8),load64(p0+k*8));
                    if f64_lt(eps,w0) {store64(p0+k*8,f64_add(load64(p0+k*8),f64_mul(d,f64_mul(corr,w0))));}
                    if f64_lt(eps,w1) {store64(p1+k*8,f64_sub(load64(p1+k*8),f64_mul(d,f64_mul(corr,w1))));}
                    k=k+1;
                }
            }
        }
        if rev {idx=idx-1;} else {idx=idx+1;}
    }
    return 1;
}

fn puppy_cables_proj_bend_3pt(pts,n,pin_lo,pin_hi,r_min_mm,rev,eps) {
    let one=f64_from_i64(1);let two=f64_from_i64(2);let zero=f64_from_i64(0);
    let relax=f64_div(f64_from_i64(85),f64_from_i64(100));
    if !puppy_cables_push_scratch {puppy_cables_push_scratch=alloc(1024);}
    let u=puppy_cables_push_scratch+384;let v=puppy_cables_push_scratch+408;let cr=puppy_cables_push_scratch+432;let vec=puppy_cables_push_scratch+456;
    let istart=pin_lo-1;let iend=n-pin_hi;
    let i=istart;if rev {i=iend;}
    while (!rev && i<=iend) || (rev && i>=istart) {
        let pa=pts+(i-1)*24;let pb=pts+i*24;let pc=pts+(i+1)*24;
        let k=0;
        while k<3 {
            store64(u+k*8,f64_sub(load64(pb+k*8),load64(pa+k*8)));
            store64(v+k*8,f64_sub(load64(pc+k*8),load64(pb+k*8)));
            k=k+1;
        }
        let la=puppy_cables_dist_f3(pa,pb);
        let lb=puppy_cables_dist_f3(pb,pc);
        let lc=puppy_cables_dist_f3(pa,pc);
        puppy_cables_cross_f3(cr,u,v);
        let area2=f64_sqrt(puppy_cables_dot_f3(cr,cr));
        let lab=f64_add(la,lb);
        if f64_lt(eps,area2) && f64_lt(eps,lab) {
            let rad=f64_div(f64_mul(la,f64_mul(lb,lc)),f64_mul(two,area2));
            if f64_lt(rad,r_min_mm) {
                let t_m=f64_div(la,lab);
                let om_t=f64_sub(one,t_m);
                k=0;
                while k<3 {
                    let mk=f64_add(f64_mul(om_t,load64(pa+k*8)),f64_mul(t_m,load64(pc+k*8)));
                    store64(vec+k*8,f64_sub(load64(pb+k*8),mk));
                    k=k+1;
                }
                let h=f64_sqrt(puppy_cables_dot_f3(vec,vec));
                let wA=one;if i-1<pin_lo || i-1>n-1-pin_hi {wA=zero;}
                let wB=one;if i<pin_lo || i>n-1-pin_hi {wB=zero;}
                let wC=one;if i+1<pin_lo || i+1>n-1-pin_hi {wC=zero;}
                let ws=f64_add(f64_mul(wA,f64_mul(om_t,om_t)),f64_add(wB,f64_mul(wC,f64_mul(t_m,t_m))));
                if f64_lt(eps,h) && f64_lt(eps,ws) {
                    let dh=f64_mul(h,f64_mul(f64_sub(one,f64_div(rad,r_min_mm)),relax));
                    let sc=f64_div(dh,f64_mul(h,ws));
                    k=0;
                    while k<3 {
                        let vk=load64(vec+k*8);
                        if f64_lt(eps,wA) {store64(pa+k*8,f64_add(load64(pa+k*8),f64_mul(vk,f64_mul(sc,f64_mul(wA,om_t)))));}
                        if f64_lt(eps,wB) {store64(pb+k*8,f64_sub(load64(pb+k*8),f64_mul(vk,f64_mul(sc,wB))));}
                        if f64_lt(eps,wC) {store64(pc+k*8,f64_add(load64(pc+k*8),f64_mul(vk,f64_mul(sc,f64_mul(wC,t_m)))));}
                        k=k+1;
                    }
                }
            }
        }
        if rev {i=i-1;} else {i=i+1;}
    }
    return 1;
}

fn puppy_cables_pin_stubs_3(pts,n,pa,da,pb,db,stub) {
    let half_s=f64_mul(stub,f64_div(f64_from_i64(1),f64_from_i64(2)));
    let k=0;
    while k<3 {
        let p0=load64(pa+k*8);let p1=load64(pb+k*8);
        let d0c=load64(da+k*8);let d1c=load64(db+k*8);
        store64(pts+k*8,p0);
        store64(pts+24+k*8,f64_add(p0,f64_mul(half_s,d0c)));
        store64(pts+48+k*8,f64_add(p0,f64_mul(stub,d0c)));
        store64(pts+(n-1)*24+k*8,p1);
        store64(pts+(n-2)*24+k*8,f64_add(p1,f64_mul(half_s,d1c)));
        store64(pts+(n-3)*24+k*8,f64_add(p1,f64_mul(stub,d1c)));
        k=k+1;
    }
    return 1;
}

fn puppy_cables_pbd_wrap(init_pts,init_n,pa,da,pb,db,target_mm,pad_mm,r_min_mm,frame_obs,act_idx,n_act,is_live,cache_slot,out_pts,out_tans) {
    let n=21;
    let max_it=24;let bend_end=14;let mid_start=18;let exit_it=12;
    if is_live {max_it=12;bend_end=8;mid_start=11;exit_it=6;}
    let nodes=m_take(n*24);
    let warm_used=0;
    if cache_slot && load64(cache_slot+4672)==n {
        let d_ports=f64_add(puppy_cables_dist_f3(pa,cache_slot+4680),puppy_cables_dist_f3(pb,cache_slot+4704));
        if f64_lt(d_ports,f64_from_i64(25)) {
            m_copy(nodes,cache_slot+4728,n*24);
            warm_used=1;
            if is_live {max_it=5;bend_end=3;mid_start=4;exit_it=3;}
            else {max_it=8;bend_end=4;mid_start=6;exit_it=4;}
        }
    }
    if !warm_used {puppy_cables_resample_poly(init_pts,init_n,nodes,n);}
    let one=f64_from_i64(1);let two=f64_from_i64(2);let half=f64_div(one,two);
    let ds_avg=f64_div(target_mm,f64_from_i64(n-1));
    let stub=ds_avg;
    let s_lo=f64_from_i64(3);
    let s_hi=f64_div(f64_from_i64(75),f64_from_i64(10));
    if f64_lt(stub,s_lo) {stub=s_lo;}
    if f64_lt(s_hi,stub) {stub=s_hi;}
    if !f64_lt(f64_mul(two,stub),target_mm) {
        stub=f64_mul(target_mm,f64_div(one,f64_from_i64(4)));
    }
    let ds=f64_div(f64_sub(target_mm,f64_mul(two,stub)),f64_from_i64(n-3));
    puppy_cables_pin_stubs(nodes,n,pa,da,pb,db,stub,stub);

    let kbend=f64_div(f64_from_i64(5),f64_from_i64(100));
    let eps=f64_div(one,f64_from_i64(10000));
    let r_eps=f64_div(one,f64_from_i64(10));
    let use_bend=f64_lt(r_eps,r_min_mm);
    let tol2=f64_div(f64_from_i64(25),f64_from_i64(10000));
    let mid_buf=m_take(24);let orig_buf=m_take(24);
    let prev_nodes=m_take(n*24);

    let it=0;
    while it<max_it {
        m_copy(prev_nodes,nodes,n*24);
        if it<bend_end {
            let i=2;
            while i<n-2 {
                let k=0;
                while k<3 {
                    let p_i=load64(nodes+i*24+k*8);
                    let avg=f64_mul(half,f64_add(load64(nodes+(i-1)*24+k*8),load64(nodes+(i+1)*24+k*8)));
                    store64(nodes+i*24+k*8,f64_add(p_i,f64_mul(kbend,f64_sub(avg,p_i))));
                    k=k+1;
                }
                i=i+1;
            }
        }
        let rev=(it&1)!=0;
        puppy_cables_proj_dist_1hop(nodes,n,2,2,ds,rev,eps);
        if use_bend {
            puppy_cables_proj_bend_3pt(nodes,n,2,2,r_min_mm,0,eps);
            puppy_cables_proj_bend_3pt(nodes,n,2,2,r_min_mm,1,eps);
            puppy_cables_proj_dist_1hop(nodes,n,2,2,ds,!rev,eps);
        }
        let pushed_any=0;
        let i=2;
        while i<n-2 {
            if puppy_cables_push_point_solids_ex(nodes+i*24,pad_mm,frame_obs,act_idx,n_act,nodes+(i-1)*24) {pushed_any=1;}
            i=i+1;
        }
        if (!is_live && ((it&1)==0 || it>=mid_start)) || (is_live && it>=max_it-1) {
            i=1;
            while i<n-2 {
                puppy_cables_push_seg_mid(nodes,i,n,pad_mm,frame_obs,act_idx,n_act,mid_buf,orig_buf);
                i=i+1;
            }
        }
        puppy_cables_pin_stubs(nodes,n,pa,da,pb,db,stub,stub);
        if it>=exit_it && !pushed_any {
            let max_d2=f64_from_i64(0);
            i=2;
            while i<n-2 {
                let dx=f64_sub(load64(nodes+i*24),load64(prev_nodes+i*24));
                let dy=f64_sub(load64(nodes+i*24+8),load64(prev_nodes+i*24+8));
                let dz=f64_sub(load64(nodes+i*24+16),load64(prev_nodes+i*24+16));
                let d2=f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)));
                if f64_lt(max_d2,d2) {max_d2=d2;}
                i=i+1;
            }
            if f64_lt(max_d2,tol2) {it=max_it;} else {it=it+1;}
        }else {
            it=it+1;
        }
    }

    let pen_frac=58;if is_live {pen_frac=52;}
    if warm_used && puppy_cables_poly_penetrates(nodes,n,f64_mul(pad_mm,f64_div(f64_from_i64(pen_frac),f64_from_i64(100))),frame_obs,act_idx,n_act) {
        warm_used=0;
        puppy_cables_resample_poly(init_pts,init_n,nodes,n);
        puppy_cables_pin_stubs(nodes,n,pa,da,pb,db,stub,stub);
        let i=0;
        let rec_max=16;let rec_bend=10;
        if is_live {rec_max=10;rec_bend=6;}
        let it_r=0;
        while it_r<rec_max {
            if it_r<rec_bend {
                i=2;
                while i<n-2 {
                    let k=0;
                    while k<3 {
                        let p_i=load64(nodes+i*24+k*8);
                        let avg=f64_mul(half,f64_add(load64(nodes+(i-1)*24+k*8),load64(nodes+(i+1)*24+k*8)));
                        store64(nodes+i*24+k*8,f64_add(p_i,f64_mul(kbend,f64_sub(avg,p_i))));
                        k=k+1;
                    }
                    i=i+1;
                }
            }
            let rev_r=(it_r&1)!=0;
            puppy_cables_proj_dist_1hop(nodes,n,2,2,ds,rev_r,eps);
            if use_bend {
                puppy_cables_proj_bend_3pt(nodes,n,2,2,r_min_mm,0,eps);
                puppy_cables_proj_bend_3pt(nodes,n,2,2,r_min_mm,1,eps);
                puppy_cables_proj_dist_1hop(nodes,n,2,2,ds,!rev_r,eps);
            }
            i=2;
            while i<n-2 {
                puppy_cables_push_point_solids_ex(nodes+i*24,pad_mm,frame_obs,act_idx,n_act,nodes+(i-1)*24);
                i=i+1;
            }
            if (!is_live && ((it_r&1)==0 || it_r>=12)) || (is_live && (it_r==4 || it_r>=8)) {
                i=1;
                while i<n-2 {
                    puppy_cables_push_seg_mid(nodes,i,n,pad_mm,frame_obs,act_idx,n_act,mid_buf,orig_buf);
                    i=i+1;
                }
            }
            puppy_cables_pin_stubs(nodes,n,pa,da,pb,db,stub,stub);
            it_r=it_r+1;
        }
    }

    if cache_slot {
        store64(cache_slot+4672,n);
        m_copy(cache_slot+4680,pa,24);
        m_copy(cache_slot+4704,pb,24);
        m_copy(cache_slot+4728,nodes,n*24);
    }

    // Catmull-Rom 2x upsample (21 -> 41 smooth points)
    let w1=f64_div(f64_from_i64(9),f64_from_i64(16));
    let w2=f64_div(f64_from_i64(1),f64_from_i64(16));
    let i=0;
    while i<n {
        m_copy(out_pts+(i*2)*24,nodes+i*24,24);
        if i<n-1 {
            let im1=i-1;if im1<0 {im1=0;}
            let ip2=i+2;if ip2>=n {ip2=n-1;}
            let k=0;
            while k<3 {
                let a=f64_add(load64(nodes+i*24+k*8),load64(nodes+(i+1)*24+k*8));
                let b=f64_add(load64(nodes+im1*24+k*8),load64(nodes+ip2*24+k*8));
                store64(out_pts+(i*2+1)*24+k*8,f64_sub(f64_mul(w1,a),f64_mul(w2,b)));
                k=k+1;
            }
        }
        i=i+1;
    }
    let nout=n*2-1;
    puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
    let ds_up=f64_mul(ds,half);
    let pad_fin=f64_mul(pad_mm,f64_div(f64_from_i64(82),f64_from_i64(100)));
    let pad_hard=f64_mul(pad_mm,f64_div(f64_from_i64(72),f64_from_i64(100)));
    let min_end_h=f64_div(f64_from_i64(45),f64_from_i64(10));
    if is_live {
        let pushed_odd=0;
        i=3;
        while i<nout-3 {
            let p_h=out_pts+i*24;
            if !f64_lt(puppy_cables_dist_f3(p_h,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p_h,pb),min_end_h) {
                if puppy_cables_push_point_solids_ex(p_h,pad_hard,frame_obs,act_idx,n_act,out_pts+(i-1)*24) {pushed_odd=1;}
            }
            i=i+2;
        }
        puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
        if pushed_odd {
            puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_up,0,eps);
            puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
            i=3;
            while i<nout-3 {
                let p_h=out_pts+i*24;
                if !f64_lt(puppy_cables_dist_f3(p_h,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p_h,pb),min_end_h) {
                    puppy_cables_push_point_solids_ex(p_h,pad_hard,frame_obs,act_idx,n_act,out_pts+(i-1)*24);
                }
                i=i+2;
            }
            puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
        }
    }else {
        let p_max=12;let p_cut=8;
        if warm_used {p_max=6;p_cut=4;}
        let p_it=0;
        while p_it<p_max {
            if p_it<=p_cut && (p_it&1)==0 {
                let p_rad=pad_fin;if (!warm_used && p_it>=6) || (warm_used && p_it>=4) {p_rad=pad_hard;}
                i=3;
                while i<nout-3 {
                    let p_h=out_pts+i*24;
                    if !f64_lt(puppy_cables_dist_f3(p_h,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p_h,pb),min_end_h) {
                        puppy_cables_push_point_solids_ex(p_h,p_rad,frame_obs,act_idx,n_act,out_pts+(i-1)*24);
                    }
                    i=i+1;
                }
                puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
            }
            let rev_up=(p_it&1)!=0;
            puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_up,rev_up,eps);
            puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_up,!rev_up,eps);
            if use_bend {
                puppy_cables_proj_bend_3pt(out_pts,nout,3,3,r_min_mm,0,eps);
                puppy_cables_proj_bend_3pt(out_pts,nout,3,3,r_min_mm,1,eps);
            }
            puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_up,!rev_up,eps);
            puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
            p_it=p_it+1;
        }
        let f_max=4;if warm_used {f_max=2;}
        let f_it=0;
        while f_it<f_max {
            if (f_it&1)==0 {
                i=3;
                while i<nout-3 {
                    let p_h=out_pts+i*24;
                    if !f64_lt(puppy_cables_dist_f3(p_h,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p_h,pb),min_end_h) {
                        puppy_cables_push_point_solids_ex(p_h,pad_hard,frame_obs,act_idx,n_act,out_pts+(i-1)*24);
                    }
                    i=i+1;
                }
                puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
            }
            puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_up,0,eps);
            puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_up,1,eps);
            if use_bend {
                puppy_cables_proj_bend_3pt(out_pts,nout,3,3,r_min_mm,f_it&1,eps);
            }
            puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
            f_it=f_it+1;
        }
        puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_up,1,eps);
        if use_bend {
            puppy_cables_proj_bend_3pt(out_pts,nout,3,3,r_min_mm,0,eps);
            puppy_cables_proj_bend_3pt(out_pts,nout,3,3,r_min_mm,1,eps);
            puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_up,0,eps);
        }
        puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
        i=3;
        while i<nout-3 {
            let p_h=out_pts+i*24;
            if !f64_lt(puppy_cables_dist_f3(p_h,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p_h,pb),min_end_h) {
                puppy_cables_push_point_solids_ex(p_h,pad_hard,frame_obs,act_idx,n_act,out_pts+(i-1)*24);
            }
            i=i+1;
        }
        i=2;
        while i<nout-3 {
            let p0=out_pts+i*24;let p1=out_pts+(i+1)*24;
            if !f64_lt(puppy_cables_dist_f3(p0,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p0,pb),min_end_h)
                && !f64_lt(puppy_cables_dist_f3(p1,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p1,pb),min_end_h) {
                puppy_cables_push_seg_mid(out_pts,i,nout,pad_hard,frame_obs,act_idx,n_act,mid_buf,orig_buf);
            }
            i=i+1;
        }
        puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
        let tol_len=f64_div(f64_from_i64(5),f64_from_i64(10));
        let neg_tol_len=f64_sub(f64_from_i64(0),tol_len);
        let ds_min=f64_mul(ds_up,f64_div(f64_from_i64(65),f64_from_i64(100)));
        let ds_max=f64_mul(ds_up,f64_div(f64_from_i64(115),f64_from_i64(100)));
        let k_trim=f64_div(f64_from_i64(85),f64_from_i64(100));
        let n_free=f64_from_i64(nout-5);
        let ds_cur=ds_up;
        let t_max=5;if warm_used {t_max=4;}
        let t_it=0;
        while t_it<t_max {
            let cur_arc=f64_from_i64(0);
            let s_a=0;
            while s_a<nout-1 {
                cur_arc=f64_add(cur_arc,puppy_cables_dist_f3(out_pts+s_a*24,out_pts+(s_a+1)*24));
                s_a=s_a+1;
            }
            let excess=f64_sub(cur_arc,target_mm);
            if !f64_lt(tol_len,excess) && !f64_lt(excess,neg_tol_len) {
                t_it=t_max;
            }else {
                ds_cur=f64_sub(ds_cur,f64_div(f64_mul(excess,k_trim),n_free));
                if f64_lt(ds_cur,ds_min) {ds_cur=ds_min;}
                if f64_lt(ds_max,ds_cur) {ds_cur=ds_max;}
                puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_cur,0,eps);
                puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_cur,1,eps);
                puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_cur,0,eps);
                puppy_cables_proj_dist_1hop(out_pts,nout,3,3,ds_cur,1,eps);
                if use_bend {
                    puppy_cables_proj_bend_3pt(out_pts,nout,3,3,r_min_mm,0,eps);
                    puppy_cables_proj_bend_3pt(out_pts,nout,3,3,r_min_mm,1,eps);
                }
                i=3;
                while i<nout-3 {
                    let p_h=out_pts+i*24;
                    if !f64_lt(puppy_cables_dist_f3(p_h,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p_h,pb),min_end_h) {
                        puppy_cables_push_point_solids_ex(p_h,pad_hard,frame_obs,act_idx,n_act,out_pts+(i-1)*24);
                    }
                    i=i+1;
                }
                i=2;
                while i<nout-3 {
                    let p0=out_pts+i*24;let p1=out_pts+(i+1)*24;
                    if !f64_lt(puppy_cables_dist_f3(p0,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p0,pb),min_end_h)
                        && !f64_lt(puppy_cables_dist_f3(p1,pa),min_end_h) && !f64_lt(puppy_cables_dist_f3(p1,pb),min_end_h) {
                        puppy_cables_push_seg_mid(out_pts,i,nout,pad_hard,frame_obs,act_idx,n_act,mid_buf,orig_buf);
                    }
                    i=i+1;
                }
                puppy_cables_pin_stubs_3(out_pts,nout,pa,da,pb,db,stub);
                t_it=t_it+1;
            }
        }
    }
    if out_tans {
        m_copy(out_tans,da,24);
        let k=0;
        while k<3 {store64(out_tans+(nout-1)*24+k*8,f64_sub(f64_from_i64(0),load64(db+k*8)));k=k+1;}
        i=1;
        while i<nout-1 {
            k=0;
            while k<3 {
                store64(out_tans+i*24+k*8,f64_sub(load64(out_pts+(i+1)*24+k*8),load64(out_pts+(i-1)*24+k*8)));
                k=k+1;
            }
            i=i+1;
        }
    }
    return nout;
}
fn puppy_cables_set_clamp(name) {
    if puppy_cables_clamped_name {puppy_drop(puppy_cables_clamped_name);puppy_cables_clamped_name=0;}
    if name && m_len(name) {puppy_cables_clamped_name=puppy_snapshot(name);}
    return 1;
}

fn puppy_cables_clear_clamp() {
    puppy_cables_clamped=0;
    if puppy_cables_clamped_name {puppy_drop(puppy_cables_clamped_name);puppy_cables_clamped_name=0;}
    return 1;
}

fn puppy_cables_set_alert(txt) {
    if puppy_cables_alert {puppy_drop(puppy_cables_alert);puppy_cables_alert=0;}
    if txt && m_len(txt) {puppy_cables_alert=puppy_snapshot(txt);}
    return 1;
}

fn puppy_cables_append_status(base_label) {
    if puppy_cables_alert && m_len(puppy_cables_alert+24) {
        return m_cat(base_label,m_cat("  ·  ",puppy_cables_alert+24));
    }
    return base_label;
}

fn puppy_cables_emit_v(buf,px_nm,py_nm,pz_nm,nx_1e6,ny_1e6,nz_1e6,rgb,mat_id) {
    let v=m_take(28);
    render_float(v,px_nm,1000000000);
    render_float(v+4,py_nm,1000000000);
    render_float(v+8,pz_nm,1000000000);
    puppy_vertex_color_mat(v,rgb,mat_id);
    render_float(v+16,nx_1e6,1000000);
    render_float(v+20,ny_1e6,1000000);
    render_float(v+24,nz_1e6,1000000);
    m_append(buf,v,28);
    return 1;
}

fn puppy_cables_emit_tri(buf,ax,ay,az,nax,nay,naz,bx,by,bz,nbx,nby,nbz,cx,cy,cz,ncx,ncy,ncz,rgb,mat_id) {
    puppy_cables_emit_v(buf,ax,ay,az,nax,nay,naz,rgb,mat_id);
    puppy_cables_emit_v(buf,bx,by,bz,nbx,nby,nbz,rgb,mat_id);
    puppy_cables_emit_v(buf,cx,cy,cz,ncx,ncy,ncz,rgb,mat_id);
    return 1;
}

fn puppy_cables_pose_from_buf(instances,pose_buf,n,iid) {
    let inst=pc_first(instances);let i=0;
    while inst && i<n {
        if m_eq(j_string(inst,"id"),iid) {return pose_buf+i*96;}
        inst=load64(inst+24);i=i+1;
    }
    return 0;
}

fn puppy_cables_get_pose(instances,pose_buf,pose_n,poses_list,iid) {
    if pose_buf {return puppy_cables_pose_from_buf(instances,pose_buf,pose_n,iid);}
    return puppy_mrc_pose_for(poses_list,iid);
}

fn puppy_cables_inst_visible(instances,iid) {
    if !puppy_vis_active || !puppy_vis_mask || puppy_vis_mask_n<=0 {return 1;}
    if !puppy_cables_inst_map || puppy_cables_inst_count<=0 {return 1;}
    let inst=pc_first(instances);let ii=0;
    while inst && ii<puppy_cables_inst_count {
        if m_eq(j_string(inst,"id"),iid) {
            let cidx=load64(puppy_cables_inst_map+ii*112+96);
            return cidx>=0 && cidx<puppy_vis_mask_n && load8(puppy_vis_mask+cidx)!=0;
        }
        inst=load64(inst+24);ii=ii+1;
    }
    return 1;
}

fn puppy_cables_nm_to_mm_f(nm) {return f64_div(f64_from_i64(nm),f64_from_i64(1000000));}
fn puppy_cables_dir_f(u) {return f64_div(f64_from_i64(u),f64_from_i64(1000000));}

fn puppy_cables_write_f3_from_pt(dst_f,pt_nm) {
    store64(dst_f,puppy_cables_nm_to_mm_f(load64(pt_nm)));
    store64(dst_f+8,puppy_cables_nm_to_mm_f(load64(pt_nm+8)));
    store64(dst_f+16,puppy_cables_nm_to_mm_f(load64(pt_nm+16)));
    return 1;
}

fn puppy_cables_write_f3_from_dir(dst_f,dir_1e6) {
    store64(dst_f,puppy_cables_dir_f(load64(dir_1e6)));
    store64(dst_f+8,puppy_cables_dir_f(load64(dir_1e6+8)));
    store64(dst_f+16,puppy_cables_dir_f(load64(dir_1e6+16)));
    return 1;
}

fn puppy_cables_norm_f3(v) {
    let x=load64(v);let y=load64(v+8);let z=load64(v+16);
    let len=f64_sqrt(f64_add(f64_mul(x,x),f64_add(f64_mul(y,y),f64_mul(z,z))));
    if f64_to_i64_round(f64_mul(len,f64_from_i64(1000000)))<=0 {return 0;}
    store64(v,f64_div(x,len));
    store64(v+8,f64_div(y,len));
    store64(v+16,f64_div(z,len));
    return 1;
}

fn puppy_cables_cross_f3(out,a,b) {
    let ax=load64(a);let ay=load64(a+8);let az=load64(a+16);
    let bx=load64(b);let by=load64(b+8);let bz=load64(b+16);
    store64(out,f64_sub(f64_mul(ay,bz),f64_mul(az,by)));
    store64(out+8,f64_sub(f64_mul(az,bx),f64_mul(ax,bz)));
    store64(out+16,f64_sub(f64_mul(ax,by),f64_mul(ay,bx)));
    return 1;
}

fn puppy_cables_dot_f3(a,b) {
    return f64_add(f64_mul(load64(a),load64(b)),f64_add(f64_mul(load64(a+8),load64(b+8)),f64_mul(load64(a+16),load64(b+16))));
}

fn puppy_cables_dist_f3(a,b) {
    let dx=f64_sub(load64(b),load64(a));
    let dy=f64_sub(load64(b+8),load64(a+8));
    let dz=f64_sub(load64(b+16),load64(a+16));
    return f64_sqrt(f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz))));
}

fn puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,slack_f,steps,want_tans,wp_tmp,wt_tmp,out_pts,out_tans,out_arc_ptr) {
    let one=f64_from_i64(1);let two=f64_from_i64(2);let three=f64_from_i64(3);
    let four=f64_from_i64(4);let six=f64_from_i64(6);
    let eff_nw=nw;
    let k=0;
    let g1_scale=f64_div(f64_from_i64(95),f64_from_i64(100));
    let use_two_seg=0;
    let s_gt_1=f64_to_i64_round(f64_mul(f64_sub(slack_f,one),f64_from_i64(1000000)))>0;

    if nw==2 {
        if !s_gt_1 {
            m_copy(wp_tmp,wp_base,48);
            let h_min=f64_from_i64(4);
            let h=h_nom;
            if f64_to_i64_round(f64_mul(f64_sub(h_nom,h_min),f64_from_i64(1000)))>0 {
                h=f64_add(h_min,f64_mul(slack_f,f64_sub(h_nom,h_min)));
            }
            let h3=f64_mul(three,h);
            k=0;
            while k<3 {
                store64(wt_tmp+k*8,f64_mul(load64(d0+k*8),h3));
                store64(wt_tmp+24+k*8,f64_sub(f64_from_i64(0),f64_mul(load64(d1+k*8),h3)));
                k=k+1;
            }
        }else {
            use_two_seg=1;
            eff_nw=3;
            m_copy(wp_tmp,wp_base,24);
            m_copy(wp_tmp+48,wp_base+24,24);
            let half=f64_div(one,two);
            let k375=f64_div(f64_from_i64(375),f64_from_i64(1000));
            let a=f64_mul(f64_sub(slack_f,one),f64_from_i64(30));
            let h375=f64_mul(k375,h_nom);
            k=0;
            while k<3 {
                let p0c=load64(wp_base+k*8);
                let p1c=load64(wp_base+24+k*8);
                let m0=f64_add(f64_mul(half,f64_add(p0c,p1c)),f64_mul(h375,f64_add(load64(d0+k*8),load64(d1+k*8))));
                store64(wp_tmp+24+k*8,f64_add(m0,f64_mul(a,load64(bow_dir+k*8))));
                k=k+1;
            }
        }
    }else {
        m_copy(wp_tmp,wp_base,24);
        m_copy(wp_tmp+(nw-1)*24,wp_base+(nw-1)*24,24);
        if !s_gt_1 {
            g1_scale=f64_add(f64_div(f64_from_i64(25),f64_from_i64(100)),f64_mul(slack_f,f64_div(f64_from_i64(70),f64_from_i64(100))));
            let wi=1;
            while wi<nw-1 {
                if g_fixed && load8(g_fixed+wi) {
                    m_copy(wp_tmp+wi*24,wp_base+wi*24,24);
                }else {
                    let ia=wi-1;
                    while ia>0 && !(g_fixed && load8(g_fixed+ia)) {ia=ia-1;}
                    let ib=wi+1;
                    while ib<nw-1 && !(g_fixed && load8(g_fixed+ib)) {ib=ib+1;}
                    let frac=f64_div(f64_from_i64(wi-ia),f64_from_i64(ib-ia));
                    k=0;
                    while k<3 {
                        let qa=load64(wp_base+ia*24+k*8);
                        let qb=load64(wp_base+ib*24+k*8);
                        let q=f64_add(qa,f64_mul(frac,f64_sub(qb,qa)));
                        store64(wp_tmp+wi*24+k*8,f64_add(q,f64_mul(slack_f,f64_sub(load64(wp_base+wi*24+k*8),q))));
                        k=k+1;
                    }
                }
                wi=wi+1;
            }
        }else {
            let alpha=f64_mul(f64_sub(slack_f,one),f64_div(f64_from_i64(12),f64_from_i64(10)));
            let wi=1;
            while wi<nw-1 {
                if g_fixed && load8(g_fixed+wi) {
                    m_copy(wp_tmp+wi*24,wp_base+wi*24,24);
                }else {
                    k=0;
                    while k<3 {
                        store64(wp_tmp+wi*24+k*8,f64_add(load64(wp_base+wi*24+k*8),f64_mul(alpha,load64(g_off+wi*24+k*8))));
                        k=k+1;
                    }
                }
                wi=wi+1;
            }
        }
    }

    if nw>=3 || use_two_seg {
        k=0;
        while k<3 {
            store64(wt_tmp+k*8,load64(d0+k*8));
            store64(wt_tmp+(eff_nw-1)*24+k*8,f64_sub(f64_from_i64(0),load64(d1+k*8)));
            k=k+1;
        }
        let wi=1;let va=m_take(24);let vb=m_take(24);let gdir=m_take(24);
        while wi<eff_nw-1 {
            k=0;
            while k<3 {
                store64(va+k*8,f64_sub(load64(wp_tmp+wi*24+k*8),load64(wp_tmp+(wi-1)*24+k*8)));
                store64(vb+k*8,f64_sub(load64(wp_tmp+(wi+1)*24+k*8),load64(wp_tmp+wi*24+k*8)));
                k=k+1;
            }
            puppy_cables_norm_f3(va);
            puppy_cables_norm_f3(vb);
            k=0;while k<3 {store64(gdir+k*8,f64_add(load64(va+k*8),load64(vb+k*8)));k=k+1;}
            if puppy_cables_norm_f3(gdir) {
                m_copy(wt_tmp+wi*24,gdir,24);
            }else {
                m_copy(wt_tmp+wi*24,vb,24);
            }
            wi=wi+1;
        }
    }

    let segs=eff_nw-1;
    let use_steps=steps;
    if segs*use_steps+1>96 {use_steps=95/segs;}
    if use_steps<4 {use_steps=4;}
    let npts=0;
    let fsteps=f64_from_i64(use_steps);
    let t0_seg=m_take(24);let t1_seg=m_take(24);

    let seg=0;
    while seg<segs {
        let p0=wp_tmp+seg*24;let p1=wp_tmp+(seg+1)*24;
        if eff_nw==2 {
            m_copy(t0_seg,wt_tmp+seg*24,24);
            m_copy(t1_seg,wt_tmp+(seg+1)*24,24);
        }else {
            let lseg=f64_mul(puppy_cables_dist_f3(p0,p1),g1_scale);
            k=0;
            while k<3 {
                store64(t0_seg+k*8,f64_mul(load64(wt_tmp+seg*24+k*8),lseg));
                store64(t1_seg+k*8,f64_mul(load64(wt_tmp+(seg+1)*24+k*8),lseg));
                k=k+1;
            }
        }
        let t0=t0_seg;let t1=t1_seg;
        let jend=use_steps;if seg<segs-1 {jend=use_steps-1;}
        let j=0;
        while j<=jend {
            let t=f64_div(f64_from_i64(j),fsteps);
            let t2=f64_mul(t,t);let t3=f64_mul(t2,t);
            let h00=f64_add(f64_sub(f64_mul(two,t3),f64_mul(three,t2)),one);
            let h10=f64_add(f64_sub(t3,f64_mul(two,t2)),t);
            let h01=f64_sub(f64_mul(three,t2),f64_mul(two,t3));
            let h11=f64_sub(t3,t2);
            let dh00=f64_sub(f64_mul(six,t2),f64_mul(six,t));
            let dh10=f64_add(f64_sub(f64_mul(three,t2),f64_mul(four,t)),one);
            let dh01=f64_sub(f64_mul(six,t),f64_mul(six,t2));
            let dh11=f64_sub(f64_mul(three,t2),f64_mul(two,t));
            k=0;
            while k<3 {
                let pv0=load64(p0+k*8);let pv1=load64(p1+k*8);
                let tv0=load64(t0+k*8);let tv1=load64(t1+k*8);
                let pos=f64_add(f64_mul(h00,pv0),f64_add(f64_mul(h10,tv0),f64_add(f64_mul(h01,pv1),f64_mul(h11,tv1))));
                store64(out_pts+npts*24+k*8,pos);
                if want_tans && out_tans {
                    let tan=f64_add(f64_mul(dh00,pv0),f64_add(f64_mul(dh10,tv0),f64_add(f64_mul(dh01,pv1),f64_mul(dh11,tv1))));
                    store64(out_tans+npts*24+k*8,tan);
                }
                k=k+1;
            }
            npts=npts+1;
            j=j+1;
        }
        seg=seg+1;
    }

    if out_arc_ptr {
        let arc=f64_from_i64(0);
        let s=0;
        while s<npts-1 {
            arc=f64_add(arc,puppy_cables_dist_f3(out_pts+s*24,out_pts+(s+1)*24));
            s=s+1;
        }
        store64(out_arc_ptr,arc);
    }
    return npts;
}

fn puppy_cable_eval_curve_ex(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses_list,rule_min_bend_nm,frame_obs_in,cache_slot,out_pts,out_tans,out_stats) {
    let oa=puppy_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
    let ob=puppy_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
    let da=puppy_mrc_world_dir(pa,cg_number(j_get(j_get(if_a,"axis"),"x")),cg_number(j_get(j_get(if_a,"axis"),"y")),cg_number(j_get(j_get(if_a,"axis"),"z")));
    let db=puppy_mrc_world_dir(pb,cg_number(j_get(j_get(if_b,"axis"),"x")),cg_number(j_get(j_get(if_b,"axis"),"y")),cg_number(j_get(j_get(if_b,"axis"),"z")));
    let ua=puppy_mrc_world_dir(pa,cg_number(j_get(j_get(if_a,"uAxis"),"x")),cg_number(j_get(j_get(if_a,"uAxis"),"y")),cg_number(j_get(j_get(if_a,"uAxis"),"z")));

    let max_wp=10;
    let wp_base=m_take(max_wp*24);
    let g_off=m_take(max_wp*24);
    let g_fixed=m_take(max_wp);gui__zero(g_fixed,max_wp);
    let wp_tmp=m_take(max_wp*24);
    let wt_tmp=m_take(max_wp*24);
    let d0=m_take(24);let d1=m_take(24);let u0=m_take(24);
    puppy_cables_write_f3_from_pt(wp_base,oa);
    puppy_cables_write_f3_from_dir(d0,da);puppy_cables_norm_f3(d0);
    puppy_cables_write_f3_from_dir(d1,db);puppy_cables_norm_f3(d1);
    puppy_cables_write_f3_from_dir(u0,ua);puppy_cables_norm_f3(u0);

    let nw=1;
    let g=pc_first(j_get(c,"guides"));
    while g && nw<max_wp-1 {
        let gid=j_string(g,"instanceId");
        let gpt=puppy_mrc_parse_vec_any(j_get(g,"point"),0,0,0);
        if m_len(gid) && gpt {
            let pg=puppy_cables_get_pose(instances,pose_buf,pose_n,poses_list,gid);
            if pg {
                let wg=puppy_mrc_world_pt(pg,load64(gpt),load64(gpt+8),load64(gpt+16));
                puppy_cables_write_f3_from_pt(wp_base+nw*24,wg);
                if j_get(g,"fixed") && j_value(j_get(g,"fixed")) {store8(g_fixed+nw,1);}
                nw=nw+1;
            }
        }
        g=load64(g+24);
    }
    puppy_cables_write_f3_from_pt(wp_base+nw*24,ob);
    nw=nw+1; // nw >= 2, segments = nw - 1

    let one=f64_from_i64(1);let two=f64_from_i64(2);let zero=f64_from_i64(0);
    let bend_nm=0;
    if j_get(c,"bendMm") {bend_nm=cg_number(j_get(c,"bendMm"));if cg_error {cg_error=0;bend_nm=0;}}
    let dist_chord=puppy_cables_dist_f3(wp_base,wp_base+(nw-1)*24);
    let h_nom=f64_mul(dist_chord,f64_div(f64_from_i64(38),f64_from_i64(100)));
    if f64_to_i64_round(h_nom)<12 {h_nom=f64_from_i64(12);}
    if f64_to_i64_round(h_nom)>34 {h_nom=f64_from_i64(34);}
    if bend_nm>0 {h_nom=puppy_cables_nm_to_mm_f(bend_nm);}

    // Compute deterministic outward bow_dir perpendicular to chord C = P_last - P_0
    let cvec=m_take(24);let cdir=m_take(24);let bow_dir=m_take(24);
    let k=0;
    while k<3 {
        let cv=f64_sub(load64(wp_base+(nw-1)*24+k*8),load64(wp_base+k*8));
        store64(cvec+k*8,cv);store64(cdir+k*8,cv);
        k=k+1;
    }
    let has_cdir=puppy_cables_norm_f3(cdir);
    let c2=puppy_cables_dot_f3(cvec,cvec);
    k=0;
    while k<3 {
        store64(bow_dir+k*8,f64_add(load64(d0+k*8),load64(d1+k*8)));
        k=k+1;
    }
    if has_cdir {
        let dt=puppy_cables_dot_f3(bow_dir,cdir);
        k=0;while k<3 {store64(bow_dir+k*8,f64_sub(load64(bow_dir+k*8),f64_mul(dt,load64(cdir+k*8))));k=k+1;}
    }
    let bow_len=f64_sqrt(puppy_cables_dot_f3(bow_dir,bow_dir));
    if f64_to_i64_round(f64_mul(bow_len,f64_from_i64(1000)))<150 {
        m_copy(bow_dir,u0,24);
        if has_cdir {
            let dt=puppy_cables_dot_f3(bow_dir,cdir);
            k=0;while k<3 {store64(bow_dir+k*8,f64_sub(load64(bow_dir+k*8),f64_mul(dt,load64(cdir+k*8))));k=k+1;}
        }
        bow_len=f64_sqrt(puppy_cables_dot_f3(bow_dir,bow_dir));
        if f64_to_i64_round(f64_mul(bow_len,f64_from_i64(1000)))<150 {
            store64(bow_dir,zero);store64(bow_dir+8,zero);store64(bow_dir+16,one);
            if has_cdir {
                let dt=puppy_cables_dot_f3(bow_dir,cdir);
                k=0;while k<3 {store64(bow_dir+k*8,f64_sub(load64(bow_dir+k*8),f64_mul(dt,load64(cdir+k*8))));k=k+1;}
            }
            bow_len=f64_sqrt(puppy_cables_dot_f3(bow_dir,bow_dir));
            if f64_to_i64_round(f64_mul(bow_len,f64_from_i64(1000)))<150 {
                store64(bow_dir,zero);store64(bow_dir+8,one);store64(bow_dir+16,zero);
                if has_cdir {
                    let dt=puppy_cables_dot_f3(bow_dir,cdir);
                    k=0;while k<3 {store64(bow_dir+k*8,f64_sub(load64(bow_dir+k*8),f64_mul(dt,load64(cdir+k*8))));k=k+1;}
                }
            }
        }
    }
    puppy_cables_norm_f3(bow_dir);

    // Precompute outward guide offsets O_i = W_i - (P_0 + t_i * C)
    if nw>=3 {
        let wi=1;let sum_off=zero;let wmc=m_take(24);
        let c2_safe=c2;
        if f64_to_i64_round(f64_mul(c2_safe,f64_from_i64(1000000)))<=0 {c2_safe=f64_from_i64(1);}
        let t_lo=f64_div(one,f64_from_i64(10));
        let t_hi=f64_div(f64_from_i64(9),f64_from_i64(10));
        while wi<nw-1 {
            k=0;while k<3 {store64(wmc+k*8,f64_sub(load64(wp_base+wi*24+k*8),load64(wp_base+k*8)));k=k+1;}
            let ti=f64_div(puppy_cables_dot_f3(wmc,cvec),c2_safe);
            if f64_to_i64_round(f64_mul(f64_sub(ti,t_lo),f64_from_i64(1000000)))<0 {ti=t_lo;}
            if f64_to_i64_round(f64_mul(f64_sub(ti,t_hi),f64_from_i64(1000000)))>0 {ti=t_hi;}
            k=0;
            while k<3 {
                let qi=f64_add(load64(wp_base+k*8),f64_mul(ti,load64(cvec+k*8)));
                store64(g_off+wi*24+k*8,f64_sub(load64(wp_base+wi*24+k*8),qi));
                k=k+1;
            }
            let olen=f64_sqrt(puppy_cables_dot_f3(g_off+wi*24,g_off+wi*24));
            sum_off=f64_add(sum_off,olen);
            wi=wi+1;
        }
        if f64_to_i64_round(f64_mul(sum_off,f64_from_i64(1000)))<3000 {
            let pi=0x400921fb54442d18;
            let amp=f64_from_i64(20);
            wi=1;
            while wi<nw-1 {
                if !load8(g_fixed+wi) {
                    let sfac=f64_mul(amp,f64_sin(f64_div(f64_mul(pi,f64_from_i64(wi)),f64_from_i64(nw-1))));
                    k=0;while k<3 {store64(g_off+wi*24+k*8,f64_mul(sfac,load64(bow_dir+k*8)));k=k+1;}
                }
                wi=wi+1;
            }
        }
    }

    let phys_len_nm=0;
    if j_get(c,"lengthMm") {phys_len_nm=cg_number(j_get(c,"lengthMm"));if cg_error || phys_len_nm<=0 {cg_error=0;phys_len_nm=0;}}
    let max_len_nm=0;
    if j_get(c,"maxLengthMm") {max_len_nm=cg_number(j_get(c,"maxLengthMm"));if cg_error || max_len_nm<=0 {cg_error=0;max_len_nm=0;}}
    let min_slack_nm=0;
    if j_get(c,"minSlackMm") {min_slack_nm=cg_number(j_get(c,"minSlackMm"));if cg_error || min_slack_nm<0 {cg_error=0;min_slack_nm=0;}}
    let eff_bend_nm=rule_min_bend_nm;
    if j_get(c,"minBendRadiusMm") {
        let cb_r=cg_number(j_get(c,"minBendRadiusMm"));
        if !cg_error && cb_r>=0 {eff_bend_nm=cb_r;}
        cg_error=0;
    }

    let arc_ptr=m_take(8);
    puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,zero,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
    let l_taut=load64(arc_ptr);
    let chosen_s=one;
    let is_taut_clamped=0;

    if phys_len_nm>0 {
        let target_mm=puppy_cables_nm_to_mm_f(phys_len_nm);
        if f64_to_i64_round(f64_mul(f64_sub(l_taut,target_mm),f64_from_i64(1000)))>=0 {
            chosen_s=zero;
            is_taut_clamped=1;
        }else {
            puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,one,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
            let l_nom=load64(arc_ptr);
            if f64_to_i64_round(f64_mul(f64_sub(l_nom,target_mm),f64_from_i64(1000)))>=0 {
                let lo=zero;let hi=one;let bi=0;
                while bi<10 {
                    let mid=f64_div(f64_add(lo,hi),two);
                    puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,mid,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                    let lm=load64(arc_ptr);
                    if f64_to_i64_round(f64_mul(f64_sub(lm,target_mm),f64_from_i64(1000)))>=0 {hi=mid;}
                    else {lo=mid;}
                    bi=bi+1;
                }
                chosen_s=f64_div(f64_add(lo,hi),two);
            }else {
                let s_seam=f64_add(one,f64_div(one,f64_from_i64(10000)));
                let skip_bisect=0;
                if nw==2 {
                    puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,s_seam,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                    if f64_to_i64_round(f64_mul(f64_sub(load64(arc_ptr),target_mm),f64_from_i64(1000)))>=0 {
                        chosen_s=one;skip_bisect=1;
                    }
                }
                if !skip_bisect {
                    let lo=one;if nw==2 {lo=s_seam;}
                    let hi=two;
                    let ex=0;
                    while ex<4 {
                        puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,hi,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                        if f64_to_i64_round(f64_mul(f64_sub(load64(arc_ptr),target_mm),f64_from_i64(1000)))>=0 {ex=4;}
                        else {lo=hi;hi=f64_mul(hi,two);ex=ex+1;}
                    }
                    let bi=0;
                    while bi<10 {
                        let mid=f64_div(f64_add(lo,hi),two);
                        puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,mid,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                        let lm=load64(arc_ptr);
                        if f64_to_i64_round(f64_mul(f64_sub(lm,target_mm),f64_from_i64(1000)))>=0 {hi=mid;}
                        else {lo=mid;}
                        bi=bi+1;
                    }
                    chosen_s=f64_div(f64_add(lo,hi),two);
                }
            }
        }
    }

    let npts=puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,chosen_s,12,1,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
    let arc=load64(arc_ptr);
    let pad_mm=f64_div(f64_from_i64(27),f64_from_i64(10));
    if !j_value(j_get(c,"ribbon")) && j_get(c,"diameterMm") {
        let d_nm=cg_number(j_get(c,"diameterMm"));
        if !cg_error && d_nm>0 {
            pad_mm=f64_add(f64_mul(puppy_cables_nm_to_mm_f(d_nm),f64_div(one,two)),f64_div(f64_from_i64(11),f64_from_i64(10)));
        }
        cg_error=0;
    }
    let contacts_buf=m_take(72);gui__zero(contacts_buf,72);
    let did_forced_wrap=0;

    // Real-time solid collision wrapping for physical cables (lengthMm > 0)
    if phys_len_nm>0 && puppy_cables_obs_count>0 && !puppy_embed_mode {
        let frame_obs=frame_obs_in;
        if !frame_obs {frame_obs=puppy_cables_prep_frame_obs(instances,pose_buf,pose_n,poses_list);}
        if frame_obs {
            let bmin=m_take(24);let bmax=m_take(24);
            let act_idx=m_take(puppy_cables_obs_count*8);
            let margin=f64_add(pad_mm,f64_from_i64(50));
            puppy_cables_pts_aabb(out_pts,npts,margin,bmin,bmax);
            let n_act=puppy_cables_filter_obs(c,frame_obs,bmin,bmax,pad_mm,act_idx);
            if n_act>0 {
                let init_pts=0;let init_n=0;let init_arc=zero;
                let target_mm=puppy_cables_nm_to_mm_f(phys_len_nm);
                let skip_taut_geo=0;
                if pose_buf {
                    let straight_nm_chk=f64_to_i64_round(f64_mul(l_taut,f64_from_i64(1000000)));
                    if straight_nm_chk+45000000+min_slack_nm<phys_len_nm {skip_taut_geo=1;}
                }
                if !skip_taut_geo {
                    let taut_pts=m_take(96*24);
                    let n_taut=puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,zero,10,0,wp_tmp,wt_tmp,taut_pts,0,arc_ptr);
                    if puppy_cables_curve_hits_solids(taut_pts,n_taut,pad_mm,frame_obs,act_idx,n_act) {
                        init_pts=m_take(96*24);
                        let init_s=one;
                        if f64_lt(one,chosen_s) {init_s=chosen_s;}
                        init_n=puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,init_s,8,0,wp_tmp,wt_tmp,init_pts,0,arc_ptr);
                        init_arc=load64(arc_ptr);
                        let skip_geo=0;
                        if pose_buf {
                            let safe_lim_nm=phys_len_nm-min_slack_nm;
                            let safe_lim_mm=puppy_cables_nm_to_mm_f(safe_lim_nm);
                            if !f64_lt(safe_lim_mm,init_arc) && !puppy_cables_curve_hits_solids(init_pts,init_n,pad_mm,frame_obs,act_idx,n_act) {
                                skip_geo=1;
                            }
                        }
                        if !skip_geo {
                            let geo_nodes=m_take(17*24);
                            l_taut=puppy_cables_pbd_geodesic(init_pts,init_n,wp_base,d0,wp_base+(nw-1)*24,d1,pad_mm,frame_obs,act_idx,n_act,geo_nodes,17);
                            if !f64_lt(l_taut,target_mm) {is_taut_clamped=1;}
                        }
                    }
                }
                if puppy_cables_curve_hits_solids(out_pts,npts,pad_mm,frame_obs,act_idx,n_act) {
                    did_forced_wrap=1;
                    if !init_pts {
                        init_pts=m_take(96*24);
                        let init_s=one;
                        if f64_lt(one,chosen_s) {init_s=chosen_s;}
                        init_n=puppy_cable_sample_slack(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom,init_s,8,0,wp_tmp,wt_tmp,init_pts,0,arc_ptr);
                    }
                    if f64_lt(target_mm,l_taut) {target_mm=l_taut;}
                    let r_wrap_mm=zero;
                    if eff_bend_nm>0 {
                        r_wrap_mm=f64_add(puppy_cables_nm_to_mm_f(eff_bend_nm),f64_from_i64(2));
                    }
                    if cache_slot && !pose_buf {puppy_cables_rec_contacts=contacts_buf;}
                    npts=puppy_cables_pbd_wrap(init_pts,init_n,wp_base,d0,wp_base+(nw-1)*24,d1,target_mm,pad_mm,r_wrap_mm,frame_obs,act_idx,n_act,pose_buf!=0,cache_slot,out_pts,out_tans);
                    puppy_cables_rec_contacts=0;
                    arc=zero;let s_a=0;
                    while s_a<npts-1 {arc=f64_add(arc,puppy_cables_dist_f3(out_pts+s_a*24,out_pts+(s_a+1)*24));s_a=s_a+1;}
                }
            }
        }
    }
    if cache_slot && !pose_buf {
        store64(cache_slot+5256,pad_mm);
        m_copy(cache_slot+6288,contacts_buf,72);
    }

    if out_stats {
        let min_r=f64_from_i64(999);
        let u=m_take(24);let v=m_take(24);let cr=m_take(24);
        let s=1;
        while s<npts-1 {
            let pa_s=out_pts+(s-1)*24;let pb_s=out_pts+s*24;let pc_s=out_pts+(s+1)*24;
            k=0;
            while k<3 {
                store64(u+k*8,f64_sub(load64(pb_s+k*8),load64(pa_s+k*8)));
                store64(v+k*8,f64_sub(load64(pc_s+k*8),load64(pb_s+k*8)));
                k=k+1;
            }
            let la=puppy_cables_dist_f3(pa_s,pb_s);
            let lb=puppy_cables_dist_f3(pb_s,pc_s);
            let lc=puppy_cables_dist_f3(pa_s,pc_s);
            puppy_cables_cross_f3(cr,u,v);
            let area2=f64_sqrt(puppy_cables_dot_f3(cr,cr));
            if f64_to_i64_round(f64_mul(area2,f64_from_i64(100000)))>0 {
                let rad_cur=f64_div(f64_mul(la,f64_mul(lb,lc)),f64_mul(two,area2));
                if f64_to_i64_round(f64_mul(rad_cur,f64_from_i64(1000)))<f64_to_i64_round(f64_mul(min_r,f64_from_i64(1000))) {
                    min_r=rad_cur;
                }
            }
            s=s+1;
        }
        let mil=f64_from_i64(1000000);
        let arc_nm=f64_to_i64_round(f64_mul(arc,mil));
        let min_r_nm=f64_to_i64_round(f64_mul(min_r,mil));
        let taut_nm=arc_nm;
        if !is_taut_clamped {
            taut_nm=f64_to_i64_round(f64_mul(l_taut,mil));
            if taut_nm>arc_nm {taut_nm=arc_nm;}
        }
        let flags=0;
        if (phys_len_nm>0 && taut_nm>phys_len_nm+100000) || (max_len_nm>0 && arc_nm>max_len_nm+100000) {
            flags=flags|1;
        }
        if !(flags&1) && min_slack_nm>0 {
            if phys_len_nm>0 {
                if phys_len_nm-taut_nm<min_slack_nm {flags=flags|2;}
            }else if max_len_nm>0 {
                if max_len_nm-arc_nm<min_slack_nm {flags=flags|2;}
            }
        }
        if eff_bend_nm>0 && min_r_nm<eff_bend_nm {
            flags=flags|4;
        }
        if did_forced_wrap {
            flags=flags|8;
        }
        store64(out_stats,arc_nm);
        store64(out_stats+8,min_r_nm);
        store64(out_stats+16,taut_nm);
        store64(out_stats+24,flags);
    }
    return npts;
}

fn puppy_cable_eval_curve(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses_list,rule_min_bend_nm,out_pts,out_tans,out_stats) {
    return puppy_cable_eval_curve_ex(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses_list,rule_min_bend_nm,0,0,out_pts,out_tans,out_stats);
}

fn puppy_cables_sweep_strand(buf,pts,ns,bs,npts,rad_mm,off_n_mm,nsegs,rgb,mat_id) {
    let two_pi=0x401921fb54442d18;
    let fnseg=f64_from_i64(nsegs);
    let frad=rad_mm;
    let foff=off_n_mm;
    let ring_p=m_take(nsegs*24);
    let ring_n=m_take(nsegs*24);
    let prev_p=m_take(nsegs*24);
    let prev_n=m_take(nsegs*24);
    let mil=f64_from_i64(1000000);
    let ca_tab=m_take(nsegs*8);
    let sa_tab=m_take(nsegs*8);
    let kt=0;
    while kt<nsegs {
        let ang=f64_div(f64_mul(two_pi,f64_from_i64(kt)),fnseg);
        store64(ca_tab+kt*8,f64_cos(ang));
        store64(sa_tab+kt*8,f64_sin(ang));
        kt=kt+1;
    }

    let s=0;
    while s<npts {
        let p=pts+s*24;let nv=ns+s*24;let bv=bs+s*24;
        let px=load64(p);let py=load64(p+8);let pz=load64(p+16);
        let nx=load64(nv);let ny=load64(nv+8);let nz=load64(nv+16);
        let bx=load64(bv);let by=load64(bv+8);let bz=load64(bv+16);
        let cx=f64_add(px,f64_mul(nx,foff));
        let cy=f64_add(py,f64_mul(ny,foff));
        let cz=f64_add(pz,f64_mul(nz,foff));

        let k=0;
        while k<nsegs {
            let ca=load64(ca_tab+k*8);let sa=load64(sa_tab+k*8);
            let rnx=f64_add(f64_mul(nx,ca),f64_mul(bx,sa));
            let rny=f64_add(f64_mul(ny,ca),f64_mul(by,sa));
            let rnz=f64_add(f64_mul(nz,ca),f64_mul(bz,sa));
            let vx=f64_to_i64_round(f64_mul(f64_add(cx,f64_mul(rnx,frad)),mil));
            let vy=f64_to_i64_round(f64_mul(f64_add(cy,f64_mul(rny,frad)),mil));
            let vz=f64_to_i64_round(f64_mul(f64_add(cz,f64_mul(rnz,frad)),mil));
            let unx=f64_to_i64_round(f64_mul(rnx,mil));
            let uny=f64_to_i64_round(f64_mul(rny,mil));
            let unz=f64_to_i64_round(f64_mul(rnz,mil));
            store64(ring_p+k*24,vx);store64(ring_p+k*24+8,vy);store64(ring_p+k*24+16,vz);
            store64(ring_n+k*24,unx);store64(ring_n+k*24+8,uny);store64(ring_n+k*24+16,unz);
            k=k+1;
        }
        if s>0 {
            k=0;
            while k<nsegs {
                let k2=k+1;if k2>=nsegs {k2=0;}
                let p00=prev_p+k*24;let p01=prev_p+k2*24;
                let p10=ring_p+k*24;let p11=ring_p+k2*24;
                let n00=prev_n+k*24;let n01=prev_n+k2*24;
                let n10=ring_n+k*24;let n11=ring_n+k2*24;
                puppy_cables_emit_tri(buf,
                    load64(p00),load64(p00+8),load64(p00+16),load64(n00),load64(n00+8),load64(n00+16),
                    load64(p10),load64(p10+8),load64(p10+16),load64(n10),load64(n10+8),load64(n10+16),
                    load64(p11),load64(p11+8),load64(p11+16),load64(n11),load64(n11+8),load64(n11+16),
                    rgb,mat_id);
                puppy_cables_emit_tri(buf,
                    load64(p00),load64(p00+8),load64(p00+16),load64(n00),load64(n00+8),load64(n00+16),
                    load64(p11),load64(p11+8),load64(p11+16),load64(n11),load64(n11+8),load64(n11+16),
                    load64(p01),load64(p01+8),load64(p01+16),load64(n01),load64(n01+8),load64(n01+16),
                    rgb,mat_id);
                k=k+1;
            }
        }
        m_copy(prev_p,ring_p,nsegs*24);
        m_copy(prev_n,ring_n,nsegs*24);
        s=s+1;
    }
    return 1;
}

fn puppy_cables_sweep_mesh(buf,pts,tans,npts,u0_1e6,dia_mm_nm,is_ribbon,rgb,state_flags,is_live) {
    let u0=m_take(24);
    puppy_cables_write_f3_from_dir(u0,u0_1e6);
    let ns=m_take(npts*24);
    let bs=m_take(npts*24);
    let tvec=m_take(24);let nvec=m_take(24);let bvec=m_take(24);
    let one=f64_from_i64(1);
    let s=0;let k=0;
    while s<npts {
        m_copy(tvec,tans+s*24,24);
        if !puppy_cables_norm_f3(tvec) {
            store64(tvec,one);store64(tvec+8,f64_from_i64(0));store64(tvec+16,f64_from_i64(0));
        }
        if s==0 {
            let dot=puppy_cables_dot_f3(u0,tvec);
            k=0;while k<3 {store64(nvec+k*8,f64_sub(load64(u0+k*8),f64_mul(dot,load64(tvec+k*8))));k=k+1;}
            if !puppy_cables_norm_f3(nvec) {
                store64(nvec,f64_from_i64(0));store64(nvec+8,f64_from_i64(0));store64(nvec+16,one);
                dot=puppy_cables_dot_f3(nvec,tvec);
                k=0;while k<3 {store64(nvec+k*8,f64_sub(load64(nvec+k*8),f64_mul(dot,load64(tvec+k*8))));k=k+1;}
                if !puppy_cables_norm_f3(nvec) {
                    store64(nvec,one);store64(nvec+8,f64_from_i64(0));store64(nvec+16,f64_from_i64(0));
                }
            }
        }else {
            let dot=puppy_cables_dot_f3(nvec,tvec);
            k=0;while k<3 {store64(nvec+k*8,f64_sub(load64(nvec+k*8),f64_mul(dot,load64(tvec+k*8))));k=k+1;}
            puppy_cables_norm_f3(nvec);
        }
        puppy_cables_cross_f3(bvec,tvec,nvec);
        puppy_cables_norm_f3(bvec);
        m_copy(ns+s*24,nvec,24);
        m_copy(bs+s*24,bvec,24);
        s=s+1;
    }

    let c0=0x1e2329;let c1=0xc4342d;let c2=0xe68a2e;
    let jcol=rgb;
    let rscale=one;
    if state_flags&1 {
        c0=0xdc2626;c1=0xef4444;c2=0xf87171;jcol=0xef4444;
        rscale=f64_div(f64_from_i64(118),f64_from_i64(100));
    }else if state_flags&4 {
        c0=0xbe123c;c1=0xf43f5e;c2=0xfb7185;jcol=0xe11d48;
        rscale=f64_div(f64_from_i64(112),f64_from_i64(100));
    }else if state_flags&2 {
        c0=0xb45309;c1=0xf59e0b;c2=0xfcd34d;jcol=0xf59e0b;
        rscale=f64_div(f64_from_i64(106),f64_from_i64(100));
    }

    if is_ribbon {
        let srad=f64_mul(f64_div(f64_from_i64(55),f64_from_i64(100)),rscale);
        let off=f64_mul(f64_div(f64_from_i64(112),f64_from_i64(100)),rscale);
        let noff=f64_sub(f64_from_i64(0),off);
        let ns_rib=8;if is_live {ns_rib=6;}
        puppy_cables_sweep_strand(buf,pts,ns,bs,npts,srad,noff,ns_rib,c0,2);
        puppy_cables_sweep_strand(buf,pts,ns,bs,npts,srad,f64_from_i64(0),ns_rib,c1,2);
        puppy_cables_sweep_strand(buf,pts,ns,bs,npts,srad,off,ns_rib,c2,2);
    }else {
        let rad=f64_mul(f64_div(puppy_cables_nm_to_mm_f(dia_mm_nm),f64_from_i64(2)),rscale);
        let ns_rnd=10;if is_live {ns_rnd=8;}
        puppy_cables_sweep_strand(buf,pts,ns,bs,npts,rad,f64_from_i64(0),ns_rnd,jcol,2);
    }
    return 1;
}

fn puppy_cables_hash_i64(h,v) {
    return (h^v)*1099511628211;
}

fn puppy_cables_pose_hash(h,p) {
    let k=0;
    while k<96 {
        h=puppy_cables_hash_i64(h,load64(p+k));
        k=k+8;
    }
    return h;
}

fn puppy_cables_cable_sig(c,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses_list,frame_obs) {
    let h=0x14650fb0739d0383;
    h=puppy_cables_hash_i64(h,c);
    h=puppy_cables_pose_hash(h,pa);
    h=puppy_cables_pose_hash(h,pb);
    let org_a=j_get(if_a,"origin");
    let oa=puppy_mrc_world_pt(pa,cg_number(j_get(org_a,"x")),cg_number(j_get(org_a,"y")),cg_number(j_get(org_a,"z")));
    let org_b=j_get(if_b,"origin");
    let ob=puppy_mrc_world_pt(pb,cg_number(j_get(org_b,"x")),cg_number(j_get(org_b,"y")),cg_number(j_get(org_b,"z")));
    cg_error=0;
    let x0=load64(oa);let y0=load64(oa+8);let z0=load64(oa+16);
    let x1=x0;let y1=y0;let z1=z0;
    let bx=load64(ob);let by=load64(ob+8);let bz=load64(ob+16);
    if bx<x0 {x0=bx;} else if bx>x1 {x1=bx;}
    if by<y0 {y0=by;} else if by>y1 {y1=by;}
    if bz<z0 {z0=bz;} else if bz>z1 {z1=bz;}
    let g=pc_first(j_get(c,"guides"));
    while g {
        let gid=j_string(g,"instanceId");
        let gpt=puppy_mrc_parse_vec_any(j_get(g,"point"),0,0,0);
        if m_len(gid) {
            let pg=puppy_cables_get_pose(instances,pose_buf,pose_n,poses_list,gid);
            if pg {
                h=puppy_cables_pose_hash(h,pg);
                let gx=load64(pg+72);let gy=load64(pg+80);let gz=load64(pg+88);
                if gpt {
                    let wg=puppy_mrc_world_pt(pg,load64(gpt),load64(gpt+8),load64(gpt+16));
                    gx=load64(wg);gy=load64(wg+8);gz=load64(wg+16);
                }
                if gx<x0 {x0=gx;} else if gx>x1 {x1=gx;}
                if gy<y0 {y0=gy;} else if gy>y1 {y1=gy;}
                if gz<z0 {z0=gz;} else if gz>z1 {z1=gz;}
            }
        }
        g=load64(g+24);
    }
    if frame_obs && puppy_cables_obs_count>0 {
        let inv_mil=f64_div(f64_from_i64(1),f64_from_i64(1000000));
        let bmin=m_take(24);let bmax=m_take(24);
        let pad=f64_from_i64(65);
        store64(bmin,f64_sub(f64_mul(f64_from_i64(x0),inv_mil),pad));
        store64(bmin+8,f64_sub(f64_mul(f64_from_i64(y0),inv_mil),pad));
        store64(bmin+16,f64_sub(f64_mul(f64_from_i64(z0),inv_mil),pad));
        store64(bmax,f64_add(f64_mul(f64_from_i64(x1),inv_mil),pad));
        store64(bmax+8,f64_add(f64_mul(f64_from_i64(y1),inv_mil),pad));
        store64(bmax+16,f64_add(f64_mul(f64_from_i64(z1),inv_mil),pad));
        let act_idx=m_take(puppy_cables_obs_count*8);
        let n_act=puppy_cables_filter_obs(c,frame_obs,bmin,bmax,f64_from_i64(5),act_idx);
        h=puppy_cables_hash_i64(h,n_act);
        let ai=0;
        while ai<n_act {
            let oi=load64(act_idx+ai*8);
            let xf=frame_obs+oi*240;
            let act=load64(xf);
            h=puppy_cables_hash_i64(h,oi);
            h=puppy_cables_hash_i64(h,act);
            if act==2 {h=puppy_cables_pose_hash(h,xf+104);}
            ai=ai+1;
        }
    }
    return h;
}

fn puppy_cables_poses_near(a,b) {
    let k=0;
    while k<72 {
        if cg_abs(load64(a+k)-load64(b+k))>4 {return 0;}
        k=k+8;
    }
    while k<96 {
        if cg_abs(load64(a+k)-load64(b+k))>10000 {return 0;}
        k=k+8;
    }
    return 1;
}

fn puppy_cables_xform_pts_tans(dmat,src_pts,src_tans,npts,dst_pts,dst_tans) {
    let inv_mil=f64_div(f64_from_i64(1),f64_from_i64(1000000));
    let r00=f64_mul(f64_from_i64(load64(dmat)),inv_mil);
    let r01=f64_mul(f64_from_i64(load64(dmat+8)),inv_mil);
    let r02=f64_mul(f64_from_i64(load64(dmat+16)),inv_mil);
    let r10=f64_mul(f64_from_i64(load64(dmat+24)),inv_mil);
    let r11=f64_mul(f64_from_i64(load64(dmat+32)),inv_mil);
    let r12=f64_mul(f64_from_i64(load64(dmat+40)),inv_mil);
    let r20=f64_mul(f64_from_i64(load64(dmat+48)),inv_mil);
    let r21=f64_mul(f64_from_i64(load64(dmat+56)),inv_mil);
    let r22=f64_mul(f64_from_i64(load64(dmat+64)),inv_mil);
    let tx=f64_mul(f64_from_i64(load64(dmat+72)),inv_mil);
    let ty=f64_mul(f64_from_i64(load64(dmat+80)),inv_mil);
    let tz=f64_mul(f64_from_i64(load64(dmat+88)),inv_mil);
    let s=0;
    while s<npts {
        let sp=src_pts+s*24;let dp=dst_pts+s*24;
        let px=load64(sp);let py=load64(sp+8);let pz=load64(sp+16);
        store64(dp,f64_add(f64_add(f64_mul(r00,px),f64_mul(r01,py)),f64_add(f64_mul(r02,pz),tx)));
        store64(dp+8,f64_add(f64_add(f64_mul(r10,px),f64_mul(r11,py)),f64_add(f64_mul(r12,pz),ty)));
        store64(dp+16,f64_add(f64_add(f64_mul(r20,px),f64_mul(r21,py)),f64_add(f64_mul(r22,pz),tz)));
        if src_tans && dst_tans {
            let st=src_tans+s*24;let dt=dst_tans+s*24;
            let vx=load64(st);let vy=load64(st+8);let vz=load64(st+16);
            store64(dt,f64_add(f64_mul(r00,vx),f64_add(f64_mul(r01,vy),f64_mul(r02,vz))));
            store64(dt+8,f64_add(f64_mul(r10,vx),f64_add(f64_mul(r11,vy),f64_mul(r12,vz))));
            store64(dt+16,f64_add(f64_mul(r20,vx),f64_add(f64_mul(r21,vy),f64_mul(r22,vz))));
        }
        s=s+1;
    }
    return 1;
}

fn puppy_cables_ports_hash(c,pa,pb,instances,pose_buf,pose_n,poses_list,out_guides_buf,out_ng_ptr) {
    let h=0x14650fb0739d0383;
    h=puppy_cables_hash_i64(h,c);
    h=puppy_cables_pose_hash(h,pa);
    h=puppy_cables_pose_hash(h,pb);
    let ng=0;
    let g=pc_first(j_get(c,"guides"));
    while g && ng<8 {
        let gid=j_string(g,"instanceId");
        if m_len(gid) {
            let pg=puppy_cables_get_pose(instances,pose_buf,pose_n,poses_list,gid);
            if pg {
                h=puppy_cables_pose_hash(h,pg);
                if out_guides_buf {m_copy(out_guides_buf+ng*96,pg,96);}
                ng=ng+1;
            }
        }
        g=load64(g+24);
    }
    if out_ng_ptr {store64(out_ng_ptr,ng);}
    return h;
}

fn puppy_cables_str_hash(s) {
    let h=0xcbf29ce484222325;
    if !s {return h;}
    let i=0;
    while 1 {
        let ch=load8(s+i);
        if !ch {return h;}
        h=(h^ch)*1099511628211;
        i=i+1;
    }
    return h;
}

fn puppy_cables_isqrt(v) {
    if v<=0 {return 0;}
    if v==1 {return 1;}
    let b=render_bits(v);
    let r=1<<((b+2)>>1);
    let i=0;
    while i<8 {
        if r<=0 {r=1;}
        let q=v/r;
        if q<r {r=(r+q)>>1;}
        else {i=8;}
        i=i+1;
    }
    while r>0 && r>v/r {r=r-1;}
    return r;
}

fn puppy_cables_norm_i3(v) {
    let x=load64(v);let y=load64(v+8);let z=load64(v+16);
    let ax=cg_abs(x);let ay=cg_abs(y);let az=cg_abs(z);
    let mx=ax;if ay>mx {mx=ay;}if az>mx {mx=az;}
    if mx<=0 {return 0;}
    while mx>100000000 {
        x=x/16;y=y/16;z=z/16;mx=mx/16;
    }
    let len=puppy_cables_isqrt(x*x+y*y+z*z);
    if len<=0 {return 0;}
    store64(v,x*1000000/len);
    store64(v+8,y*1000000/len);
    store64(v+16,z*1000000/len);
    return 1;
}

fn puppy_cables_cross_i3(out,a,b) {
    let ax=load64(a);let ay=load64(a+8);let az=load64(a+16);
    let bx=load64(b);let by=load64(b+8);let bz=load64(b+16);
    store64(out,(ay*bz-az*by)/1000000);
    store64(out+8,(az*bx-ax*bz)/1000000);
    store64(out+16,(ax*by-ay*bx)/1000000);
    return 1;
}

fn puppy_cables_dot_i3(a,b) {
    return load64(a)*load64(b)+load64(a+8)*load64(b+8)+load64(a+16)*load64(b+16);
}

fn puppy_cables_dist_i3(a,b) {
    let dx=load64(b)-load64(a);
    let dy=load64(b+8)-load64(a+8);
    let dz=load64(b+16)-load64(a+16);
    let mx=cg_abs(dx);let my=cg_abs(dy);let mz=cg_abs(dz);
    if my>mx {mx=my;}if mz>mx {mx=mz;}
    let sh=0;
    while mx>1000000000 {dx=dx/16;dy=dy/16;dz=dz/16;mx=mx/16;sh=sh+4;}
    let d=puppy_cables_isqrt(dx*dx+dy*dy+dz*dz);
    if sh>0 {d=d<<sh;}
    return d;
}

fn puppy_cables_trig_tab(nsegs,ca_out,sa_out) {
    if nsegs==5 {
        store64(ca_out,1000000);store64(sa_out,0);
        store64(ca_out+8,309017);store64(sa_out+8,951057);
        store64(ca_out+16,-809017);store64(sa_out+16,587785);
        store64(ca_out+24,-809017);store64(sa_out+24,-587785);
        store64(ca_out+32,309017);store64(sa_out+32,-951057);
        return 1;
    }
    if nsegs==6 {
        store64(ca_out,1000000);store64(sa_out,0);
        store64(ca_out+8,500000);store64(sa_out+8,866025);
        store64(ca_out+16,-500000);store64(sa_out+16,866025);
        store64(ca_out+24,-1000000);store64(sa_out+24,0);
        store64(ca_out+32,-500000);store64(sa_out+32,-866025);
        store64(ca_out+40,500000);store64(sa_out+40,-866025);
        return 1;
    }
    if nsegs==8 {
        store64(ca_out,1000000);store64(sa_out,0);
        store64(ca_out+8,707107);store64(sa_out+8,707107);
        store64(ca_out+16,0);store64(sa_out+16,1000000);
        store64(ca_out+24,-707107);store64(sa_out+24,707107);
        store64(ca_out+32,-1000000);store64(sa_out+32,0);
        store64(ca_out+40,-707107);store64(sa_out+40,-707107);
        store64(ca_out+48,0);store64(sa_out+48,-1000000);
        store64(ca_out+56,707107);store64(sa_out+56,-707107);
        return 1;
    }
    if nsegs==10 {
        store64(ca_out,1000000);store64(sa_out,0);
        store64(ca_out+8,809017);store64(sa_out+8,587785);
        store64(ca_out+16,309017);store64(sa_out+16,951057);
        store64(ca_out+24,-309017);store64(sa_out+24,951057);
        store64(ca_out+32,-809017);store64(sa_out+32,587785);
        store64(ca_out+40,-1000000);store64(sa_out+40,0);
        store64(ca_out+48,-809017);store64(sa_out+48,-587785);
        store64(ca_out+56,-309017);store64(sa_out+56,-951057);
        store64(ca_out+64,309017);store64(sa_out+64,-951057);
        store64(ca_out+72,809017);store64(sa_out+72,-587785);
        return 1;
    }
    let two_pi=0x401921fb54442d18;
    let fnseg=f64_from_i64(nsegs);
    let mil=f64_from_i64(1000000);
    let kt=0;
    while kt<nsegs {
        let ang=f64_div(f64_mul(two_pi,f64_from_i64(kt)),fnseg);
        store64(ca_out+kt*8,f64_to_i64_round(f64_mul(f64_cos(ang),mil)));
        store64(sa_out+kt*8,f64_to_i64_round(f64_mul(f64_sin(ang),mil)));
        kt=kt+1;
    }
    return 1;
}

fn puppy_cables_get_htab(steps) {
    if steps<1 || steps>15 {return 0;}
    let e=puppy_cables_ext_buf();if !e {return 0;}
    let htab=load64(e+104);
    if !htab {
        let b=alloc(16*16*64);
        if b<=0 {return 0;}
        gui__zero(b,16*16*64);
        store64(e+104,b);
        htab=b;
    }
    let tab=htab+steps*16*64;
    if load64(tab)==1048576 {return tab;}
    let s=1048576;
    let d1=steps;let d2=steps*steps;let d3=d2*steps;
    let j=0;
    while j<=steps {
        let t1=(j*s)/d1;
        let t2=(j*j*s)/d2;
        let t3=(j*j*j*s)/d3;
        let row=tab+j*64;
        store64(row,2*t3-3*t2+s);         // h00
        store64(row+8,t3-2*t2+t1);        // h10
        store64(row+16,3*t2-2*t3);        // h01
        store64(row+24,t3-t2);            // h11
        store64(row+32,6*t2-6*t1);        // dh00
        store64(row+40,3*t2-4*t1+s);      // dh10
        store64(row+48,6*t1-6*t2);        // dh01
        store64(row+56,3*t2-2*t1);        // dh11
        j=j+1;
    }
    return tab;
}

fn puppy_cables_xform_pt_um_inline(pose,lx_nm,ly_nm,lz_nm,out_um) {
    let r00=load64(pose);let r01=load64(pose+8);let r02=load64(pose+16);
    let r10=load64(pose+24);let r11=load64(pose+32);let r12=load64(pose+40);
    let r20=load64(pose+48);let r21=load64(pose+56);let r22=load64(pose+64);
    let wx=(r00*lx_nm+r01*ly_nm+r02*lz_nm)/1000000+load64(pose+72);
    let wy=(r10*lx_nm+r11*ly_nm+r12*lz_nm)/1000000+load64(pose+80);
    let wz=(r20*lx_nm+r21*ly_nm+r22*lz_nm)/1000000+load64(pose+88);
    store64(out_um,wx/1000);
    store64(out_um+8,wy/1000);
    store64(out_um+16,wz/1000);
    return 1;
}

fn puppy_cables_xform_dir_1e6_inline(pose,dx,dy,dz,out_1e6) {
    let wx=(load64(pose)*dx+load64(pose+8)*dy+load64(pose+16)*dz)/1000000;
    let wy=(load64(pose+24)*dx+load64(pose+32)*dy+load64(pose+40)*dz)/1000000;
    let wz=(load64(pose+48)*dx+load64(pose+56)*dy+load64(pose+64)*dz)/1000000;
    store64(out_1e6,wx);store64(out_1e6+8,wy);store64(out_1e6+16,wz);
    return 1;
}

fn puppy_cables_pose_by_idx(pose_buf,pose_n,poses,idx) {
    if idx<0 {return 0;}
    if pose_buf {
        if idx<pose_n {return pose_buf+idx*96;}
        return 0;
    }
    if poses && idx<cg_count(poses) {
        let row=cg_at(poses,idx);
        if row {return load64(row+24);}
    }
    return 0;
}

fn puppy_cables_hash_pair(a,b) {
    return (puppy_cables_str_hash(a)*1099511628211)^puppy_cables_str_hash(b);
}

fn puppy_cables_ht_lookup_inst(ht,mask,id) {
    if !ht || !id || !m_len(id) {return -1;}
    let slot=puppy_cables_str_hash(id)&mask;
    while 1 {
        let rec=ht+slot*32;
        let k=load64(rec);
        if !k {return -1;}
        if m_eq(k,id) {return load64(rec+8);}
        slot=(slot+1)&mask;
    }
    return -1;
}

fn puppy_cables_ht_lookup_iface(ht,mask,part_id,wanted) {
    if !ht || !wanted || !m_len(wanted) {return 0;}
    let slot=puppy_cables_hash_pair(part_id,wanted)&mask;
    while 1 {
        let rec=ht+slot*24;
        let row=load64(rec+16);
        if !row {return 0;}
        let kp=load64(rec);let kw=load64(rec+8);
        if m_eq(kp,part_id) && m_eq(kw,wanted) {return row;}
        slot=(slot+1)&mask;
    }
    return 0;
}

fn puppy_cables_ht_put_iface(ht,mask,part_id,wanted,row) {
    if !ht || !wanted || !m_len(wanted) {return 0;}
    let slot=puppy_cables_hash_pair(part_id,wanted)&mask;
    while 1 {
        let rec=ht+slot*24;
        let cur=load64(rec+16);
        if !cur {
            store64(rec,part_id);store64(rec+8,wanted);store64(rec+16,row);
            return 1;
        }
        if m_eq(load64(rec),part_id) && m_eq(load64(rec+8),wanted) {return 1;}
        slot=(slot+1)&mask;
    }
    return 0;
}

fn puppy_cables_ensure_plan(project,mech,instances,asm_id,out_plan_ptr) {
    let can_cache=(project && project==puppy_ro_doc);
    let e=0;if can_cache {e=puppy_cables_ext_buf();if !e {can_cache=0;}}
    if can_cache && load64(e) && load64(e+24)==project
        && load64(e+32)==mech && load64(e+40)==puppy_doc_gen
        && load64(e+48)==puppy_history && load64(e+56)==puppy_ro_in_place_edits
        && load64(e+64)==puppy_hover_verts && load64(e+72)==puppy_catalog {
        store64(out_plan_ptr,load64(e));
        return load64(e+8);
    }

    let conns=j_get(mech,"connections");
    let n_max=0;
    let c=pc_first(conns);
    while c {
        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
            let is_flex=j_value(j_get(c,"flex"))!=0;
            let has_body=m_len(j_string(c,"cableInstanceId"))>0;
            if is_flex || !has_body {n_max=n_max+1;}
        }
        c=load64(c+24);
    }
    if n_max<=0 {
        if can_cache {puppy_cables_free_plan();}
        store64(out_plan_ptr,0);
        return 0;
    }

    // Build temporary O(1) instance table: key=id, +8=idx, +16=inst_ptr, +24=partId
    let n_inst=cg_j_count(instances);
    let inst_sz=16;while inst_sz<n_inst*2+4 {inst_sz=inst_sz*2;}
    let inst_mask=inst_sz-1;
    let inst_ht=m_take(inst_sz*32);gui__zero(inst_ht,inst_sz*32);
    let inst=pc_first(instances);let ii=0;
    while inst && ii<n_inst {
        let iid=j_string(inst,"id");
        if m_len(iid) {
            let sl=puppy_cables_str_hash(iid)&inst_mask;
            while load64(inst_ht+sl*32) && !m_eq(load64(inst_ht+sl*32),iid) {sl=(sl+1)&inst_mask;}
            let rec=inst_ht+sl*32;
            if !load64(rec) {
                store64(rec,iid);store64(rec+8,ii);store64(rec+16,inst);store64(rec+24,j_string(inst,"partId"));
            }
        }
        inst=load64(inst+24);ii=ii+1;
    }

    // Build temporary O(1) interface table keyed by (partId, name) and (partId, id)
    let ifaces=j_get(mech,"interfaces");
    let n_if=cg_j_count(ifaces);
    let if_sz=16;while if_sz<n_if*4+8 {if_sz=if_sz*2;}
    let if_mask=if_sz-1;
    let if_ht=m_take(if_sz*24);gui__zero(if_ht,if_sz*24);
    let row=pc_first(ifaces);
    while row {
        let pid=j_string(row,"partId");
        puppy_cables_ht_put_iface(if_ht,if_mask,pid,j_string(row,"id"),row);
        puppy_cables_ht_put_iface(if_ht,if_mask,pid,j_string(row,"name"),row);
        row=load64(row+24);
    }

    let plan=0;
    if can_cache {
        if load64(e) && load64(e+16)>=n_max {
            plan=load64(e);
        }else {
            puppy_cables_free_plan();
            let bytes=n_max*560;
            plan=alloc(bytes);
            if plan<=0 {store64(out_plan_ptr,0);return 0;}
            store64(e,plan);store64(e+16,n_max);
        }
    }else {
        plan=m_take(n_max*560);
    }
    gui__zero(plan,n_max*560);

    let pcnt=0;
    c=pc_first(conns);
    while c && pcnt<n_max {
        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
            let is_flex=j_value(j_get(c,"flex"))!=0;
            let has_body=m_len(j_string(c,"cableInstanceId"))>0;
            if is_flex || !has_body {
                let ea=j_get(c,"a");let eb=j_get(c,"b");
                let ia_id=j_string(ea,"instanceId");let ib_id=j_string(eb,"instanceId");
                let ia_idx=puppy_cables_ht_lookup_inst(inst_ht,inst_mask,ia_id);
                let ib_idx=puppy_cables_ht_lookup_inst(inst_ht,inst_mask,ib_id);
                if ia_idx>=0 && ib_idx>=0 {
                    let sl_a=puppy_cables_str_hash(ia_id)&inst_mask;
                    while !m_eq(load64(inst_ht+sl_a*32),ia_id) {sl_a=(sl_a+1)&inst_mask;}
                    let ia_ptr=load64(inst_ht+sl_a*32+16);let pa_pid=load64(inst_ht+sl_a*32+24);
                    let sl_b=puppy_cables_str_hash(ib_id)&inst_mask;
                    while !m_eq(load64(inst_ht+sl_b*32),ib_id) {sl_b=(sl_b+1)&inst_mask;}
                    let ib_ptr=load64(inst_ht+sl_b*32+16);let pb_pid=load64(inst_ht+sl_b*32+24);
                    let if_a_nm=j_string(ea,"interface");let if_b_nm=j_string(eb,"interface");
                    let if_a=puppy_cables_ht_lookup_iface(if_ht,if_mask,pa_pid,if_a_nm);
                    if !if_a {if_a=puppy_mrc_find_iface(mech,pa_pid,if_a_nm);}
                    let if_b=puppy_cables_ht_lookup_iface(if_ht,if_mask,pb_pid,if_b_nm);
                    if !if_b {if_b=puppy_mrc_find_iface(mech,pb_pid,if_b_nm);}
                    if ia_ptr && ib_ptr && if_a && if_b {
                        let crec=plan+pcnt*560;
                        store64(crec,c);
                        store64(crec+8,ia_idx);store64(crec+16,ib_idx);
                        let cat_a=ia_idx;let cat_b=ib_idx;
                        if puppy_cables_inst_map && ia_idx<puppy_cables_inst_count {cat_a=load64(puppy_cables_inst_map+ia_idx*112+96);}
                        if puppy_cables_inst_map && ib_idx<puppy_cables_inst_count {cat_b=load64(puppy_cables_inst_map+ib_idx*112+96);}
                        store64(crec+24,cat_a);store64(crec+32,cat_b);
                        let oa_o=j_get(if_a,"origin");let ob_o=j_get(if_b,"origin");
                        store64(crec+40,cg_number(j_get(oa_o,"x")));store64(crec+48,cg_number(j_get(oa_o,"y")));store64(crec+56,cg_number(j_get(oa_o,"z")));
                        store64(crec+64,cg_number(j_get(ob_o,"x")));store64(crec+72,cg_number(j_get(ob_o,"y")));store64(crec+80,cg_number(j_get(ob_o,"z")));
                        let da_o=j_get(if_a,"axis");let db_o=j_get(if_b,"axis");let ua_o=j_get(if_a,"uAxis");
                        store64(crec+88,cg_number(j_get(da_o,"x")));store64(crec+96,cg_number(j_get(da_o,"y")));store64(crec+104,cg_number(j_get(da_o,"z")));
                        store64(crec+112,cg_number(j_get(db_o,"x")));store64(crec+120,cg_number(j_get(db_o,"y")));store64(crec+128,cg_number(j_get(db_o,"z")));
                        store64(crec+136,cg_number(j_get(ua_o,"x")));store64(crec+144,cg_number(j_get(ua_o,"y")));store64(crec+152,cg_number(j_get(ua_o,"z")));
                        cg_error=0;
                        let dia_nm=2400000;
                        if j_get(c,"diameterMm") {let dtmp=cg_number(j_get(c,"diameterMm"));if !cg_error && dtmp>0 {dia_nm=dtmp;}cg_error=0;}
                        let phys_len_nm=0;
                        if j_get(c,"lengthMm") {let ltmp=cg_number(j_get(c,"lengthMm"));if !cg_error && ltmp>0 {phys_len_nm=ltmp;}cg_error=0;}
                        let max_len_nm=0;
                        if j_get(c,"maxLengthMm") {let mtmp=cg_number(j_get(c,"maxLengthMm"));if !cg_error && mtmp>0 {max_len_nm=mtmp;}cg_error=0;}
                        let min_slack_nm=0;
                        if j_get(c,"minSlackMm") {let stmp=cg_number(j_get(c,"minSlackMm"));if !cg_error && stmp>=0 {min_slack_nm=stmp;}cg_error=0;}
                        let min_bend_nm=-1;
                        if j_get(c,"minBendRadiusMm") {let rtmp=cg_number(j_get(c,"minBendRadiusMm"));if !cg_error && rtmp>=0 {min_bend_nm=rtmp;}cg_error=0;}
                        let bend_nm=0;
                        if j_get(c,"bendMm") {let btmp=cg_number(j_get(c,"bendMm"));if !cg_error && btmp>0 {bend_nm=btmp;}cg_error=0;}
                        store64(crec+160,dia_nm);store64(crec+168,phys_len_nm);store64(crec+176,max_len_nm);
                        store64(crec+184,min_slack_nm);store64(crec+192,min_bend_nm);store64(crec+200,bend_nm);
                        store64(crec+208,puppy_parse_rgb(j_string(c,"color"),0x20252b));
                        store64(crec+216,j_value(j_get(c,"ribbon"))!=0);
                        store64(crec+232,ia_ptr);store64(crec+240,ib_ptr);
                        store64(crec+248,if_a);store64(crec+256,if_b);
                        let ng=0;let gmask=0;
                        let g=pc_first(j_get(c,"guides"));
                        while g && ng<8 {
                            let gid=j_string(g,"instanceId");
                            let gidx=puppy_cables_ht_lookup_inst(inst_ht,inst_mask,gid);
                            if gidx>=0 {
                                let gpt=puppy_mrc_parse_vec_any(j_get(g,"point"),0,0,0);
                                cg_error=0;
                                let gre=crec+264+ng*32;
                                store64(gre,gidx);
                                if gpt {
                                    store64(gre+8,load64(gpt));store64(gre+16,load64(gpt+8));store64(gre+24,load64(gpt+16));
                                }
                                if j_get(g,"fixed") && j_value(j_get(g,"fixed")) {gmask=gmask|(1<<(ng+1));}
                                ng=ng+1;
                            }
                            g=load64(g+24);
                        }
                        store64(crec+224,ng);
                        store64(crec+520,gmask);
                        store64(crec+528,j_string(c,"name"));
                        pcnt=pcnt+1;
                    }
                }
            }
        }
        c=load64(c+24);
    }

    if can_cache {
        store64(e+8,pcnt);
        store64(e+24,project);
        store64(e+32,mech);
        store64(e+40,puppy_doc_gen);
        store64(e+48,puppy_history);
        store64(e+56,puppy_ro_in_place_edits);
        store64(e+64,puppy_hover_verts);
        store64(e+72,puppy_catalog);
        puppy_cables_clear_mesh_valid();
    }
    store64(out_plan_ptr,plan);
    return pcnt;
}

fn puppy_cable_sample_slack_i64(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom_um,slack_1e6,steps,want_tans,wp_tmp,wt_tmp,out_pts,out_tans,out_arc_ptr) {
    let eff_nw=nw;
    let k=0;
    let g1_scale_1e6=950000;
    let use_two_seg=0;
    let s_gt_1=(slack_1e6>1000000);

    if nw==2 {
        if !s_gt_1 {
            m_copy(wp_tmp,wp_base,48);
            let h_min=4000;
            let h=h_nom_um;
            if h_nom_um>h_min {
                h=h_min+(slack_1e6*(h_nom_um-h_min))/1000000;
            }
            let h3=3*h;
            k=0;
            while k<3 {
                store64(wt_tmp+k*8,(load64(d0+k*8)*h3)/1000000);
                store64(wt_tmp+24+k*8,-((load64(d1+k*8)*h3)/1000000));
                k=k+1;
            }
        }else {
            use_two_seg=1;
            eff_nw=3;
            m_copy(wp_tmp,wp_base,24);
            m_copy(wp_tmp+48,wp_base+24,24);
            let a_um=((slack_1e6-1000000)*30000)/1000000;
            let h375=375*h_nom_um;
            k=0;
            while k<3 {
                let p0c=load64(wp_base+k*8);
                let p1c=load64(wp_base+24+k*8);
                let m0=(p0c+p1c)/2+(h375*(load64(d0+k*8)+load64(d1+k*8)))/1000000000;
                store64(wp_tmp+24+k*8,m0+(a_um*load64(bow_dir+k*8))/1000000);
                k=k+1;
            }
        }
    }else {
        m_copy(wp_tmp,wp_base,24);
        m_copy(wp_tmp+(nw-1)*24,wp_base+(nw-1)*24,24);
        if !s_gt_1 {
            g1_scale_1e6=250000+(slack_1e6*700000)/1000000;
            let wi=1;
            while wi<nw-1 {
                if g_fixed && load8(g_fixed+wi) {
                    m_copy(wp_tmp+wi*24,wp_base+wi*24,24);
                }else {
                    let ia=wi-1;
                    while ia>0 && !(g_fixed && load8(g_fixed+ia)) {ia=ia-1;}
                    let ib=wi+1;
                    while ib<nw-1 && !(g_fixed && load8(g_fixed+ib)) {ib=ib+1;}
                    let span=ib-ia;let rel=wi-ia;
                    k=0;
                    while k<3 {
                        let qa=load64(wp_base+ia*24+k*8);
                        let qb=load64(wp_base+ib*24+k*8);
                        let q=qa+(rel*(qb-qa))/span;
                        store64(wp_tmp+wi*24+k*8,q+(slack_1e6*(load64(wp_base+wi*24+k*8)-q))/1000000);
                        k=k+1;
                    }
                }
                wi=wi+1;
            }
        }else {
            let alpha_1e6=((slack_1e6-1000000)*12)/10;
            let wi=1;
            while wi<nw-1 {
                if g_fixed && load8(g_fixed+wi) {
                    m_copy(wp_tmp+wi*24,wp_base+wi*24,24);
                }else {
                    k=0;
                    while k<3 {
                        store64(wp_tmp+wi*24+k*8,load64(wp_base+wi*24+k*8)+(alpha_1e6*load64(g_off+wi*24+k*8))/1000000);
                        k=k+1;
                    }
                }
                wi=wi+1;
            }
        }
    }

    if nw>=3 || use_two_seg {
        k=0;
        while k<3 {
            store64(wt_tmp+k*8,load64(d0+k*8));
            store64(wt_tmp+(eff_nw-1)*24+k*8,-load64(d1+k*8));
            k=k+1;
        }
        let wi=1;let va=m_take(24);let vb=m_take(24);let gdir=m_take(24);
        while wi<eff_nw-1 {
            k=0;
            while k<3 {
                store64(va+k*8,load64(wp_tmp+wi*24+k*8)-load64(wp_tmp+(wi-1)*24+k*8));
                store64(vb+k*8,load64(wp_tmp+(wi+1)*24+k*8)-load64(wp_tmp+wi*24+k*8));
                k=k+1;
            }
            puppy_cables_norm_i3(va);
            puppy_cables_norm_i3(vb);
            k=0;while k<3 {store64(gdir+k*8,load64(va+k*8)+load64(vb+k*8));k=k+1;}
            if puppy_cables_norm_i3(gdir) {m_copy(wt_tmp+wi*24,gdir,24);}
            else {m_copy(wt_tmp+wi*24,vb,24);}
            wi=wi+1;
        }
    }

    let segs=eff_nw-1;
    let use_steps=steps;
    if segs*use_steps+1>96 {use_steps=95/segs;}
    if use_steps<4 {use_steps=4;}
    let htab=puppy_cables_get_htab(use_steps);
    let npts=0;
    let t0_seg=m_take(24);let t1_seg=m_take(24);
    let seg=0;
    while seg<segs {
        let p0=wp_tmp+seg*24;let p1=wp_tmp+(seg+1)*24;
        if eff_nw==2 {
            m_copy(t0_seg,wt_tmp+seg*24,24);
            m_copy(t1_seg,wt_tmp+(seg+1)*24,24);
        }else {
            let lseg=(puppy_cables_dist_i3(p0,p1)*g1_scale_1e6)/1000000;
            k=0;
            while k<3 {
                store64(t0_seg+k*8,(load64(wt_tmp+seg*24+k*8)*lseg)/1000000);
                store64(t1_seg+k*8,(load64(wt_tmp+(seg+1)*24+k*8)*lseg)/1000000);
                k=k+1;
            }
        }
        let jend=use_steps;if seg<segs-1 {jend=use_steps-1;}
        let j=0;
        while j<=jend {
            let hr=htab+j*64;
            let h00=load64(hr);let h10=load64(hr+8);let h01=load64(hr+16);let h11=load64(hr+24);
            let dh00=load64(hr+32);let dh10=load64(hr+40);let dh01=load64(hr+48);let dh11=load64(hr+56);
            let op=out_pts+npts*24;
            let ot=0;if want_tans && out_tans {ot=out_tans+npts*24;}
            k=0;
            while k<3 {
                let pv0=load64(p0+k*8);let pv1=load64(p1+k*8);
                let tv0=load64(t0_seg+k*8);let tv1=load64(t1_seg+k*8);
                store64(op+k*8,(h00*pv0+h10*tv0+h01*pv1+h11*tv1)>>20);
                if ot {
                    store64(ot+k*8,(dh00*pv0+dh10*tv0+dh01*pv1+dh11*tv1)>>20);
                }
                k=k+1;
            }
            if ot {puppy_cables_norm_i3(ot);}
            npts=npts+1;
            j=j+1;
        }
        seg=seg+1;
    }

    if out_arc_ptr {
        let arc=0;let s=0;
        while s<npts-1 {
            arc=arc+puppy_cables_dist_i3(out_pts+s*24,out_pts+(s+1)*24);
            s=s+1;
        }
        store64(out_arc_ptr,arc);
    }
    return npts;
}

fn puppy_cable_eval_fast_i64(crec,pa,pb,pose_buf,pose_n,poses,rule_min_bend_nm,is_live,out_pts,out_tans,out_stats) {
    let max_wp=10;
    let wp_base=m_take(max_wp*24);
    let g_off=m_take(max_wp*24);
    let g_fixed=m_take(max_wp);gui__zero(g_fixed,max_wp);
    let wp_tmp=m_take(max_wp*24);
    let wt_tmp=m_take(max_wp*24);
    let d0=m_take(24);let d1=m_take(24);let u0=m_take(24);
    puppy_cables_xform_pt_um_inline(pa,load64(crec+40),load64(crec+48),load64(crec+56),wp_base);
    puppy_cables_xform_dir_1e6_inline(pa,load64(crec+88),load64(crec+96),load64(crec+104),d0);
    puppy_cables_norm_i3(d0);
    puppy_cables_xform_dir_1e6_inline(pb,load64(crec+112),load64(crec+120),load64(crec+128),d1);
    puppy_cables_norm_i3(d1);
    puppy_cables_xform_dir_1e6_inline(pa,load64(crec+136),load64(crec+144),load64(crec+152),u0);
    puppy_cables_norm_i3(u0);

    let nw=1;
    let ng_plan=load64(crec+224);
    let gmask=load64(crec+520);
    let gi=0;
    while gi<ng_plan && nw<max_wp-1 {
        let gre=crec+264+gi*32;
        let pg=puppy_cables_pose_by_idx(pose_buf,pose_n,poses,load64(gre));
        if pg {
            puppy_cables_xform_pt_um_inline(pg,load64(gre+8),load64(gre+16),load64(gre+24),wp_base+nw*24);
            if gmask&(1<<(gi+1)) {store8(g_fixed+nw,1);}
            nw=nw+1;
        }
        gi=gi+1;
    }
    puppy_cables_xform_pt_um_inline(pb,load64(crec+64),load64(crec+72),load64(crec+80),wp_base+nw*24);
    nw=nw+1;

    let bend_nm=load64(crec+200);
    let dist_chord=puppy_cables_dist_i3(wp_base,wp_base+(nw-1)*24);
    let h_nom_um=(dist_chord*38)/100;
    if h_nom_um<12000 {h_nom_um=12000;}
    if h_nom_um>34000 {h_nom_um=34000;}
    if bend_nm>0 {h_nom_um=bend_nm/1000;}

    let cvec=m_take(24);let cdir=m_take(24);let bow_dir=m_take(24);
    let k=0;
    while k<3 {
        let cv=load64(wp_base+(nw-1)*24+k*8)-load64(wp_base+k*8);
        store64(cvec+k*8,cv);store64(cdir+k*8,cv);
        k=k+1;
    }
    let has_cdir=puppy_cables_norm_i3(cdir);
    let cx=load64(cvec);let cy=load64(cvec+8);let cz=load64(cvec+16);
    k=0;while k<3 {store64(bow_dir+k*8,load64(d0+k*8)+load64(d1+k*8));k=k+1;}
    if has_cdir {
        let dt=puppy_cables_dot_i3(bow_dir,cdir)/1000000;
        k=0;while k<3 {store64(bow_dir+k*8,load64(bow_dir+k*8)-(dt*load64(cdir+k*8))/1000000);k=k+1;}
    }
    let b0=load64(bow_dir);let b1=load64(bow_dir+8);let b2=load64(bow_dir+16);
    let bow_len=puppy_cables_isqrt(b0*b0+b1*b1+b2*b2);
    if bow_len<150000 {
        m_copy(bow_dir,u0,24);
        if has_cdir {
            let dt=puppy_cables_dot_i3(bow_dir,cdir)/1000000;
            k=0;while k<3 {store64(bow_dir+k*8,load64(bow_dir+k*8)-(dt*load64(cdir+k*8))/1000000);k=k+1;}
        }
        b0=load64(bow_dir);b1=load64(bow_dir+8);b2=load64(bow_dir+16);
        bow_len=puppy_cables_isqrt(b0*b0+b1*b1+b2*b2);
        if bow_len<150000 {
            store64(bow_dir,0);store64(bow_dir+8,0);store64(bow_dir+16,1000000);
            if has_cdir {
                let dt=puppy_cables_dot_i3(bow_dir,cdir)/1000000;
                k=0;while k<3 {store64(bow_dir+k*8,load64(bow_dir+k*8)-(dt*load64(cdir+k*8))/1000000);k=k+1;}
            }
            b0=load64(bow_dir);b1=load64(bow_dir+8);b2=load64(bow_dir+16);
            bow_len=puppy_cables_isqrt(b0*b0+b1*b1+b2*b2);
            if bow_len<150000 {
                store64(bow_dir,0);store64(bow_dir+8,1000000);store64(bow_dir+16,0);
                if has_cdir {
                    let dt=puppy_cables_dot_i3(bow_dir,cdir)/1000000;
                    k=0;while k<3 {store64(bow_dir+k*8,load64(bow_dir+k*8)-(dt*load64(cdir+k*8))/1000000);k=k+1;}
                }
            }
        }
    }
    puppy_cables_norm_i3(bow_dir);

    if nw>=3 {
        let wi=1;let sum_off=0;let wmc=m_take(24);
        let cmax=cg_abs(cx);if cg_abs(cy)>cmax {cmax=cg_abs(cy);}if cg_abs(cz)>cmax {cmax=cg_abs(cz);}
        let cs=1;while cmax>100000000 {cmax=cmax/16;cs=cs*16;}
        let csx=cx/cs;let csy=cy/cs;let csz=cz/cs;
        let c2=csx*csx+csy*csy+csz*csz;if c2<=0 {c2=1;}
        while wi<nw-1 {
            k=0;while k<3 {store64(wmc+k*8,load64(wp_base+wi*24+k*8)-load64(wp_base+k*8));k=k+1;}
            let wx=load64(wmc)/cs;let wy=load64(wmc+8)/cs;let wz=load64(wmc+16)/cs;
            let ti=((wx*csx+wy*csy+wz*csz)*1000)/c2;
            if ti<100 {ti=100;}if ti>900 {ti=900;}
            k=0;
            while k<3 {
                let qi=load64(wp_base+k*8)+(ti*load64(cvec+k*8))/1000;
                store64(g_off+wi*24+k*8,load64(wp_base+wi*24+k*8)-qi);
                k=k+1;
            }
            let ox=load64(g_off+wi*24);let oy=load64(g_off+wi*24+8);let oz=load64(g_off+wi*24+16);
            sum_off=sum_off+puppy_cables_isqrt(ox*ox+oy*oy+oz*oz);
            wi=wi+1;
        }
        if sum_off<3000 {
            let pi=0x400921fb54442d18;
            let amp=f64_from_i64(20000);
            wi=1;
            while wi<nw-1 {
                if !load8(g_fixed+wi) {
                    let sfac=f64_to_i64_round(f64_mul(amp,f64_sin(f64_div(f64_mul(pi,f64_from_i64(wi)),f64_from_i64(nw-1)))));
                    k=0;while k<3 {store64(g_off+wi*24+k*8,(sfac*load64(bow_dir+k*8))/1000000);k=k+1;}
                }
                wi=wi+1;
            }
        }
    }

    let phys_len_nm=load64(crec+168);
    let max_len_nm=load64(crec+176);
    let min_slack_nm=load64(crec+184);
    let eff_bend_nm=rule_min_bend_nm;
    let cb_r=load64(crec+192);
    if cb_r>=0 {eff_bend_nm=cb_r;}

    let arc_ptr=m_take(8);
    puppy_cable_sample_slack_i64(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom_um,0,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
    let l_taut_um=load64(arc_ptr);
    let chosen_s=1000000;
    let is_taut_clamped=0;

    if phys_len_nm>0 {
        let target_um=phys_len_nm/1000;
        let max_bi=10;if is_live {max_bi=8;}
        if l_taut_um>=target_um {
            chosen_s=0;is_taut_clamped=1;
        }else {
            puppy_cable_sample_slack_i64(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom_um,1000000,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
            let l_nom_um=load64(arc_ptr);
            if l_nom_um>=target_um {
                let lo=0;let hi=1000000;let bi=0;
                while bi<max_bi {
                    let mid=(lo+hi)>>1;
                    puppy_cable_sample_slack_i64(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom_um,mid,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                    if load64(arc_ptr)>=target_um {hi=mid;}else {lo=mid;}
                    bi=bi+1;
                }
                chosen_s=(lo+hi)>>1;
            }else {
                let s_seam=1000100;let skip_bisect=0;
                if nw==2 {
                    puppy_cable_sample_slack_i64(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom_um,s_seam,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                    if load64(arc_ptr)>=target_um {chosen_s=1000000;skip_bisect=1;}
                }
                if !skip_bisect {
                    let lo=1000000;if nw==2 {lo=s_seam;}
                    let hi=2000000;let ex=0;
                    while ex<4 {
                        puppy_cable_sample_slack_i64(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom_um,hi,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                        if load64(arc_ptr)>=target_um {ex=4;}else {lo=hi;hi=hi*2;ex=ex+1;}
                    }
                    let bi=0;
                    while bi<max_bi {
                        let mid=(lo+hi)>>1;
                        puppy_cable_sample_slack_i64(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom_um,mid,6,0,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
                        if load64(arc_ptr)>=target_um {hi=mid;}else {lo=mid;}
                        bi=bi+1;
                    }
                    chosen_s=(lo+hi)>>1;
                }
            }
        }
    }

    let final_steps=12;if is_live {final_steps=8;}
    let npts=puppy_cable_sample_slack_i64(wp_base,nw,d0,d1,g_off,g_fixed,bow_dir,h_nom_um,chosen_s,final_steps,1,wp_tmp,wt_tmp,out_pts,out_tans,arc_ptr);
    let arc_um=load64(arc_ptr);

    if out_stats {
        let min_r_nm=999000000;
        let s=1;
        while s<npts-1 {
            let pa_s=out_pts+(s-1)*24;let pb_s=out_pts+s*24;let pc_s=out_pts+(s+1)*24;
            let ux=load64(pb_s)-load64(pa_s);let uy=load64(pb_s+8)-load64(pa_s+8);let uz=load64(pb_s+16)-load64(pa_s+16);
            let vx=load64(pc_s)-load64(pb_s);let vy=load64(pc_s+8)-load64(pb_s+8);let vz=load64(pc_s+16)-load64(pb_s+16);
            let m_abs=cg_abs(ux);
            if cg_abs(uy)>m_abs {m_abs=cg_abs(uy);}if cg_abs(uz)>m_abs {m_abs=cg_abs(uz);}
            if cg_abs(vx)>m_abs {m_abs=cg_abs(vx);}if cg_abs(vy)>m_abs {m_abs=cg_abs(vy);}if cg_abs(vz)>m_abs {m_abs=cg_abs(vz);}
            let unit_nm=1000;let div=1;
            while m_abs>10000 {m_abs=m_abs/10;div=div*10;unit_nm=unit_nm*10;}
            if div>1 {ux=ux/div;uy=uy/div;uz=uz/div;vx=vx/div;vy=vy/div;vz=vz/div;}
            let crx=uy*vz-uz*vy;let cry=uz*vx-ux*vz;let crz=ux*vy-uy*vx;
            let area2=puppy_cables_isqrt(crx*crx+cry*cry+crz*crz);
            if area2*div*div>10 {
                let la=puppy_cables_isqrt(ux*ux+uy*uy+uz*uz);
                let lb=puppy_cables_isqrt(vx*vx+vy*vy+vz*vz);
                let wx=ux+vx;let wy=uy+vy;let wz=uz+vz;
                let lc=puppy_cables_isqrt(wx*wx+wy*wy+wz*wz);
                let prod=la*lb*lc;
                let denom=2*area2;
                let rad_nm=999000000;
                if denom>0 {
                    if prod<=9000000000000000/unit_nm {rad_nm=(prod*unit_nm)/denom;}
                    else {
                        let rq=prod/denom;
                        if rq<999000000/unit_nm {rad_nm=rq*unit_nm;}
                    }
                }
                if rad_nm<min_r_nm {min_r_nm=rad_nm;}
            }
            s=s+1;
        }
        let arc_nm=arc_um*1000;
        let taut_nm=arc_nm;
        if !is_taut_clamped {
            taut_nm=l_taut_um*1000;
            if taut_nm>arc_nm {taut_nm=arc_nm;}
        }
        let flags=0;
        if (phys_len_nm>0 && taut_nm>phys_len_nm+100000) || (max_len_nm>0 && arc_nm>max_len_nm+100000) {flags=flags|1;}
        if !(flags&1) && min_slack_nm>0 {
            if phys_len_nm>0 {if phys_len_nm-taut_nm<min_slack_nm {flags=flags|2;}}
            else if max_len_nm>0 {if max_len_nm-arc_nm<min_slack_nm {flags=flags|2;}}
        }
        if eff_bend_nm>0 && min_r_nm<eff_bend_nm {flags=flags|4;}
        store64(out_stats,arc_nm);
        store64(out_stats+8,min_r_nm);
        store64(out_stats+16,taut_nm);
        store64(out_stats+24,flags);
    }
    return npts;
}

fn puppy_cables_copy64(dst,src,n) {
    let i=0;let n8=n&(-8);
    while i<n8 {store64(dst+i,load64(src+i));i=i+8;}
    while i<n {store8(dst+i,load8(src+i));i=i+1;}
    return dst;
}
fn puppy_cables_copy_v28(dst,src) {
    store64(dst,load64(src));
    store64(dst+8,load64(src+8));
    store64(dst+16,load64(src+16));
    gui__put32(dst+24,bytes_load32(src+24));
    return 1;
}

fn puppy_cables_sweep_strand_i64(out_ptr,pts_um,ns_1e6,bs_1e6,npts,rad_um,off_n_um,nsegs,rgb,mat_id) {
    let ring_v=m_take(nsegs*28);
    let prev_v=m_take(nsegs*28);
    let ca_tab=m_take(nsegs*8);
    let sa_tab=m_take(nsegs*8);
    puppy_cables_trig_tab(nsegs,ca_tab,sa_tab);
    let dst=out_ptr;
    let s=0;
    while s<npts {
        let p=pts_um+s*24;let nv=ns_1e6+s*24;let bv=bs_1e6+s*24;
        let nx=load64(nv);let ny=load64(nv+8);let nz=load64(nv+16);
        let bx=load64(bv);let by=load64(bv+8);let bz=load64(bv+16);
        let cx=load64(p)+(nx*off_n_um)/1000000;
        let cy=load64(p+8)+(ny*off_n_um)/1000000;
        let cz=load64(p+16)+(nz*off_n_um)/1000000;
        let k=0;
        while k<nsegs {
            let ca=load64(ca_tab+k*8);let sa=load64(sa_tab+k*8);
            let rnx=(nx*ca+bx*sa)/1000000;
            let rny=(ny*ca+by*sa)/1000000;
            let rnz=(nz*ca+bz*sa)/1000000;
            let vx=cx+(rnx*rad_um)/1000000;
            let vy=cy+(rny*rad_um)/1000000;
            let vz=cz+(rnz*rad_um)/1000000;
            let vp=ring_v+k*28;
            gui__put32(vp,render_f32(vx,1000000));
            gui__put32(vp+4,render_f32(vy,1000000));
            gui__put32(vp+8,render_f32(vz,1000000));
            puppy_vertex_color_mat(vp,rgb,mat_id);
            gui__put32(vp+16,render_f32(rnx,1000000));
            gui__put32(vp+20,render_f32(rny,1000000));
            gui__put32(vp+24,render_f32(rnz,1000000));
            k=k+1;
        }
        if s>0 {
            k=0;
            while k<nsegs {
                let k2=k+1;if k2>=nsegs {k2=0;}
                let v00=prev_v+k*28;let v01=prev_v+k2*28;
                let v10=ring_v+k*28;let v11=ring_v+k2*28;
                puppy_cables_copy_v28(dst,v00);puppy_cables_copy_v28(dst+28,v10);puppy_cables_copy_v28(dst+56,v11);
                puppy_cables_copy_v28(dst+84,v00);puppy_cables_copy_v28(dst+112,v11);puppy_cables_copy_v28(dst+140,v01);
                dst=dst+168;
                k=k+1;
            }
        }
        let tmp_v=prev_v;prev_v=ring_v;ring_v=tmp_v;
        s=s+1;
    }
    return dst-out_ptr;
}

fn puppy_cables_sweep_mesh_i64(out_ptr,pts_in,tans_in,npts,pts_is_i64,u0_1e6,dia_mm_nm,is_ribbon,rgb,state_flags,is_live) {
    let pts_um=pts_in;
    let tans_1e6=tans_in;
    if !pts_is_i64 {
        pts_um=m_take(npts*24);tans_1e6=m_take(npts*24);
        let mil=f64_from_i64(1000000);let tho=f64_from_i64(1000);
        let ci=0;
        while ci<npts {
            let sp=pts_in+ci*24;let dp=pts_um+ci*24;
            store64(dp,f64_to_i64_round(f64_mul(load64(sp),tho)));
            store64(dp+8,f64_to_i64_round(f64_mul(load64(sp+8),tho)));
            store64(dp+16,f64_to_i64_round(f64_mul(load64(sp+16),tho)));
            let st=tans_in+ci*24;let dt=tans_1e6+ci*24;
            store64(dt,f64_to_i64_round(f64_mul(load64(st),mil)));
            store64(dt+8,f64_to_i64_round(f64_mul(load64(st+8),mil)));
            store64(dt+16,f64_to_i64_round(f64_mul(load64(st+16),mil)));
            ci=ci+1;
        }
    }
    let ns=m_take(npts*24);let bs=m_take(npts*24);
    let tvec=m_take(24);let nvec=m_take(24);let bvec=m_take(24);
    let s=0;
    while s<npts {
        m_copy(tvec,tans_1e6+s*24,24);
        if !puppy_cables_norm_i3(tvec) {store64(tvec,1000000);store64(tvec+8,0);store64(tvec+16,0);}
        if s==0 {
            let dot=puppy_cables_dot_i3(u0_1e6,tvec)/1000000;
            store64(nvec,load64(u0_1e6)-(dot*load64(tvec))/1000000);
            store64(nvec+8,load64(u0_1e6+8)-(dot*load64(tvec+8))/1000000);
            store64(nvec+16,load64(u0_1e6+16)-(dot*load64(tvec+16))/1000000);
            if !puppy_cables_norm_i3(nvec) {
                store64(nvec,0);store64(nvec+8,0);store64(nvec+16,1000000);
                dot=puppy_cables_dot_i3(nvec,tvec)/1000000;
                store64(nvec,-(dot*load64(tvec))/1000000);
                store64(nvec+8,-(dot*load64(tvec+8))/1000000);
                store64(nvec+16,1000000-(dot*load64(tvec+16))/1000000);
                if !puppy_cables_norm_i3(nvec) {store64(nvec,1000000);store64(nvec+8,0);store64(nvec+16,0);}
            }
        }else {
            let dot=puppy_cables_dot_i3(nvec,tvec)/1000000;
            store64(nvec,load64(nvec)-(dot*load64(tvec))/1000000);
            store64(nvec+8,load64(nvec+8)-(dot*load64(tvec+8))/1000000);
            store64(nvec+16,load64(nvec+16)-(dot*load64(tvec+16))/1000000);
            puppy_cables_norm_i3(nvec);
        }
        puppy_cables_cross_i3(bvec,tvec,nvec);
        puppy_cables_norm_i3(bvec);
        m_copy(ns+s*24,nvec,24);m_copy(bs+s*24,bvec,24);
        s=s+1;
    }

    let c0=0x1e2329;let c1=0xc4342d;let c2=0xe68a2e;
    let jcol=rgb;let rscale_100=100;
    if state_flags&1 {c0=0xdc2626;c1=0xef4444;c2=0xf87171;jcol=0xef4444;rscale_100=118;}
    else if state_flags&4 {c0=0xbe123c;c1=0xf43f5e;c2=0xfb7185;jcol=0xe11d48;rscale_100=112;}
    else if state_flags&2 {c0=0xb45309;c1=0xf59e0b;c2=0xfcd34d;jcol=0xf59e0b;rscale_100=106;}

    let written=0;
    if is_ribbon {
        let srad_um=(550*rscale_100)/100;
        let off_um=(1120*rscale_100)/100;
        let ns_rib=8;if puppy_embed_mode {ns_rib=5;}else if is_live {ns_rib=6;}
        written=written+puppy_cables_sweep_strand_i64(out_ptr+written,pts_um,ns,bs,npts,srad_um,-off_um,ns_rib,c0,2);
        written=written+puppy_cables_sweep_strand_i64(out_ptr+written,pts_um,ns,bs,npts,srad_um,0,ns_rib,c1,2);
        written=written+puppy_cables_sweep_strand_i64(out_ptr+written,pts_um,ns,bs,npts,srad_um,off_um,ns_rib,c2,2);
    }else {
        let rad_um=((dia_mm_nm/2000)*rscale_100)/100;
        let ns_rnd=10;if puppy_embed_mode {ns_rnd=6;}else if is_live {ns_rnd=8;}
        written=written+puppy_cables_sweep_strand_i64(out_ptr,pts_um,ns,bs,npts,rad_um,0,ns_rnd,jcol,2);
    }
    return written;
}

fn puppy_cables_xform_pts_tans_i64(dmat,src_pts,src_tans,npts,dst_pts,dst_tans) {
    let r00=load64(dmat);let r01=load64(dmat+8);let r02=load64(dmat+16);
    let r10=load64(dmat+24);let r11=load64(dmat+32);let r12=load64(dmat+40);
    let r20=load64(dmat+48);let r21=load64(dmat+56);let r22=load64(dmat+64);
    let tx=load64(dmat+72)/1000;let ty=load64(dmat+80)/1000;let tz=load64(dmat+88)/1000;
    let s=0;
    while s<npts {
        let sp=src_pts+s*24;let dp=dst_pts+s*24;
        let px=load64(sp);let py=load64(sp+8);let pz=load64(sp+16);
        store64(dp,(r00*px+r01*py+r02*pz)/1000000+tx);
        store64(dp+8,(r10*px+r11*py+r12*pz)/1000000+ty);
        store64(dp+16,(r20*px+r21*py+r22*pz)/1000000+tz);
        if src_tans && dst_tans {
            let st=src_tans+s*24;let dt=dst_tans+s*24;
            let vx=load64(st);let vy=load64(st+8);let vz=load64(st+16);
            store64(dt,(r00*vx+r01*vy+r02*vz)/1000000);
            store64(dt+8,(r10*vx+r11*vy+r12*vz)/1000000);
            store64(dt+16,(r20*vx+r21*vy+r22*vz)/1000000);
        }
        s=s+1;
    }
    return 1;
}

fn puppy_cables_ports_hash_fast(crec,pa,pb,pose_buf,pose_n,poses,out_guides_buf,out_ng_ptr) {
    let h=0x14650fb0739d0383;
    h=puppy_cables_hash_i64(h,load64(crec));
    h=puppy_cables_pose_hash(h,pa);
    h=puppy_cables_pose_hash(h,pb);
    let ng=0;
    let ng_plan=load64(crec+224);
    let gi=0;
    while gi<ng_plan && ng<8 {
        let gidx=load64(crec+264+gi*32);
        let pg=puppy_cables_pose_by_idx(pose_buf,pose_n,poses,gidx);
        if pg {
            h=puppy_cables_pose_hash(h,pg);
            if out_guides_buf {m_copy(out_guides_buf+ng*96,pg,96);}
            ng=ng+1;
        }
        gi=gi+1;
    }
    if out_ng_ptr {store64(out_ng_ptr,ng);}
    return h;
}

fn puppy_cables_store_base_slot_ex(slot,npts,phash,pa,pb,guides_buf,ng,pts,tans,stats,is_i64) {
    store64(slot+5232,1);
    store64(slot+5240,0);
    store64(slot+5248,npts);
    store64(slot+5264,phash);
    store64(slot+11008,is_i64);
    m_copy(slot+5272,pa,96);
    m_copy(slot+5368,pb,96);
    if !is_i64 {puppy_cables_pts_aabb(pts,npts,f64_from_i64(0),slot+5464,slot+5488);}
    store64(slot+5512,ng);
    if ng>0 && guides_buf {m_copy(slot+5520,guides_buf,ng*96);}
    m_copy(slot+6360,stats,32);
    m_copy(slot+6392,pts,npts*24);
    m_copy(slot+8696,tans,npts*24);
    return 1;
}

fn puppy_cables_store_base_slot(slot,npts,phash,pa,pb,guides_buf,ng,pts,tans,stats) {
    return puppy_cables_store_base_slot_ex(slot,npts,phash,pa,pb,guides_buf,ng,pts,tans,stats,0);
}

fn puppy_cables_obs_cur_pose(oi,instances,pose_buf,pose_n,poses_list) {
    let rec=puppy_cables_obs_recs+oi*352;
    let inst_idx=load64(rec+288);
    if pose_buf && inst_idx>=0 && inst_idx<pose_n {return pose_buf+inst_idx*96;}
    return puppy_cables_get_pose(instances,pose_buf,pose_n,poses_list,load64(rec)+24);
}

fn puppy_cables_try_smart_cache(slot,crec,c,pa,pb,instances,pose_buf,pose_n,poses_list,frame_obs,is_live,out_pts,out_tans,out_stats,out_npts_ptr,out_guides_buf,out_ng_ptr,out_phash_ptr,out_is_i64_ptr) {
    if !slot || !load64(slot+5232) {return 0;}
    if !frame_obs && !puppy_embed_mode && (!puppy_cables_inst_map || puppy_cables_inst_count<=0) {return 0;}
    if !is_live && load64(slot+5240) {return 0;}
    let n_contacts=load64(slot+6288);
    if n_contacts<0 {return 0;}
    let npts=load64(slot+5248);
    if npts<2 {return 0;}
    let base_is_i64=load64(slot+11008);
    if out_is_i64_ptr {store64(out_is_i64_ptr,base_is_i64);}
    let ng_ptr=m_take(8);
    let guides_buf=out_guides_buf;if !guides_buf {guides_buf=m_take(8*96);}
    let phash=0;
    if crec {phash=puppy_cables_ports_hash_fast(crec,pa,pb,pose_buf,pose_n,poses_list,guides_buf,ng_ptr);}
    else {phash=puppy_cables_ports_hash(c,pa,pb,instances,pose_buf,pose_n,poses_list,guides_buf,ng_ptr);}
    let ng=load64(ng_ptr);
    if out_ng_ptr {store64(out_ng_ptr,ng);}
    if out_phash_ptr {store64(out_phash_ptr,phash);}

    let pad_chk=load64(slot+5256);
    let cid="";let pida="";let pidb="";
    let fzero=0;let margin=0;
    if frame_obs && puppy_cables_obs_count>0 {
        cid=j_string(c,"cableInstanceId");
        pida=j_string(c,"plugInstanceAId");
        pidb=j_string(c,"plugInstanceBId");
        fzero=f64_from_i64(0);
        margin=f64_add(pad_chk,f64_from_i64(4));
    }

    if phash==load64(slot+5264) {
        if frame_obs && puppy_cables_obs_count>0 {
            let ci_k=0;
            while ci_k<n_contacts {
                let oi=load64(slot+6296+ci_k*8);
                let rec=puppy_cables_obs_recs+oi*352;
                let inst_idx=load64(rec+288);
                if inst_idx<0 || inst_idx>=puppy_cables_inst_count {return 0;}
                let p_base=puppy_cables_inst_map+inst_idx*112;
                let p_cur=puppy_cables_obs_cur_pose(oi,instances,pose_buf,pose_n,poses_list);
                if !p_cur || !puppy_cables_poses_near(p_cur,p_base) {return 0;}
                ci_k=ci_k+1;
            }
            let bmin=slot+5464;let bmax=slot+5488;
            let x0=f64_sub(load64(bmin),margin);let y0=f64_sub(load64(bmin+8),margin);let z0=f64_sub(load64(bmin+16),margin);
            let x1=f64_add(load64(bmax),margin);let y1=f64_add(load64(bmax+8),margin);let z1=f64_add(load64(bmax+16),margin);
            let mov_idx=m_take(puppy_cables_obs_count*8);
            let n_mov=0;
            let oi=0;
            while oi<puppy_cables_obs_count {
                let xf=frame_obs+oi*240;
                if load64(xf) {
                    let rec=puppy_cables_obs_recs+oi*352;
                    let iid=load64(rec)+24;
                    if !(m_len(cid) && m_eq(iid,cid)) && !(m_len(pida) && m_eq(iid,pida)) && !(m_len(pidb) && m_eq(iid,pidb)) {
                        let inst_idx=load64(rec+288);
                        let moved=1;
                        if inst_idx>=0 && inst_idx<puppy_cables_inst_count {
                            let p_base=puppy_cables_inst_map+inst_idx*112;
                            let p_cur=puppy_cables_obs_cur_pose(oi,instances,pose_buf,pose_n,poses_list);
                            if p_cur && puppy_cables_poses_equal(p_cur,p_base) {moved=0;}
                        }
                        if moved {
                            let wx=load64(xf+200);let wy=load64(xf+208);let wz=load64(xf+216);
                            let rr=f64_add(load64(xf+224),pad_chk);
                            let dx=fzero;if f64_lt(wx,x0) {dx=f64_sub(x0,wx);} else if f64_lt(x1,wx) {dx=f64_sub(wx,x1);}
                            let dy=fzero;if f64_lt(wy,y0) {dy=f64_sub(y0,wy);} else if f64_lt(y1,wy) {dy=f64_sub(wy,y1);}
                            let dz=fzero;if f64_lt(wz,z0) {dz=f64_sub(z0,wz);} else if f64_lt(z1,wz) {dz=f64_sub(wz,z1);}
                            let d2=f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)));
                            if !f64_lt(f64_mul(rr,rr),d2) {
                                store64(mov_idx+n_mov*8,oi);
                                n_mov=n_mov+1;
                            }
                        }
                    }
                }
                oi=oi+1;
            }
            if n_mov>0 && puppy_cables_poly_penetrates(slot+6392,npts,pad_chk,frame_obs,mov_idx,n_mov) {return 0;}
        }
        m_copy(out_pts,slot+6392,npts*24);
        m_copy(out_tans,slot+8696,npts*24);
        m_copy(out_stats,slot+6360,32);
        store64(out_npts_ptr,npts);
        return 1;
    }

    if ng!=load64(slot+5512) {return 0;}
    let dmat=ca_product(pa,ca_inverse(slot+5272));
    if !puppy_cables_poses_near(pb,ca_product(dmat,slot+5368)) {return 0;}
    let gi=0;
    while gi<ng {
        if !puppy_cables_poses_near(guides_buf+gi*96,ca_product(dmat,slot+5520+gi*96)) {return 0;}
        gi=gi+1;
    }
    if frame_obs && puppy_cables_obs_count>0 {
        let ci_k=0;
        while ci_k<n_contacts {
            let oi=load64(slot+6296+ci_k*8);
            let rec=puppy_cables_obs_recs+oi*352;
            let inst_idx=load64(rec+288);
            if inst_idx<0 || inst_idx>=puppy_cables_inst_count {return 0;}
            let p_base=puppy_cables_inst_map+inst_idx*112;
            let p_cur=puppy_cables_obs_cur_pose(oi,instances,pose_buf,pose_n,poses_list);
            if !p_cur || !puppy_cables_poses_near(p_cur,ca_product(dmat,p_base)) {return 0;}
            ci_k=ci_k+1;
        }
    }

    if base_is_i64 {puppy_cables_xform_pts_tans_i64(dmat,slot+6392,slot+8696,npts,out_pts,out_tans);}
    else {puppy_cables_xform_pts_tans(dmat,slot+6392,slot+8696,npts,out_pts,out_tans);}
    if frame_obs && puppy_cables_obs_count>0 {
        let tmin=m_take(24);let tmax=m_take(24);
        puppy_cables_pts_aabb(out_pts,npts,margin,tmin,tmax);
        let x0=load64(tmin);let y0=load64(tmin+8);let z0=load64(tmin+16);
        let x1=load64(tmax);let y1=load64(tmax+8);let z1=load64(tmax+16);
        let non_idx=m_take(puppy_cables_obs_count*8);
        let n_non=0;
        let oi=0;
        while oi<puppy_cables_obs_count {
            let xf=frame_obs+oi*240;
            if load64(xf) {
                let rec=puppy_cables_obs_recs+oi*352;
                let iid=load64(rec)+24;
                if !(m_len(cid) && m_eq(iid,cid)) && !(m_len(pida) && m_eq(iid,pida)) && !(m_len(pidb) && m_eq(iid,pidb)) {
                    let wx=load64(xf+200);let wy=load64(xf+208);let wz=load64(xf+216);
                    let rr=f64_add(load64(xf+224),pad_chk);
                    let dx=fzero;if f64_lt(wx,x0) {dx=f64_sub(x0,wx);} else if f64_lt(x1,wx) {dx=f64_sub(wx,x1);}
                    let dy=fzero;if f64_lt(wy,y0) {dy=f64_sub(y0,wy);} else if f64_lt(y1,wy) {dy=f64_sub(wy,y1);}
                    let dz=fzero;if f64_lt(wz,z0) {dz=f64_sub(z0,wz);} else if f64_lt(z1,wz) {dz=f64_sub(wz,z1);}
                    let d2=f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)));
                    if !f64_lt(f64_mul(rr,rr),d2) {
                        let inst_idx=load64(rec+288);
                        let non_co=1;
                        if inst_idx>=0 && inst_idx<puppy_cables_inst_count {
                            let p_base=puppy_cables_inst_map+inst_idx*112;
                            let p_cur=puppy_cables_obs_cur_pose(oi,instances,pose_buf,pose_n,poses_list);
                            if p_cur && !puppy_cables_poses_equal(p_cur,p_base) {
                                if puppy_cables_poses_near(p_cur,ca_product(dmat,p_base)) {non_co=0;}
                            }
                        }
                        if non_co {
                            store64(non_idx+n_non*8,oi);
                            n_non=n_non+1;
                        }
                    }
                }
            }
            oi=oi+1;
        }
        if n_non>0 && puppy_cables_poly_penetrates(out_pts,npts,pad_chk,frame_obs,non_idx,n_non) {return 0;}
    }
    m_copy(out_stats,slot+6360,32);
    store64(out_npts_ptr,npts);
    return 2;
}

fn puppy_cables_rebuild_ex(project,pose_buf,pose_n,frame_obs_in) {
    if !puppy_device || !project || cad_project_is_studio(project) {
        puppy_cables_count=0;puppy_cables_err_count=0;puppy_cables_warn_count=0;puppy_cables_set_alert("");return 1;
    }
    let mech=puppy_mrc_mechanical(project);
    let item=cad_project_item(project);
    if !mech || !item || !m_eq(j_string(item,"type"),"assembly") {
        puppy_cables_count=0;puppy_cables_err_count=0;puppy_cables_warn_count=0;puppy_cables_set_alert("");return 1;
    }
    let asm_id=j_string(item,"id");
    // Skip building per-occurrence obstacle transforms for a cable-free
    // assembly. Other mechanical connections do not need a cable preview.
    let cable=pc_first(j_get(mech,"connections"));
    while cable && !(m_eq(j_string(cable,"kind"),"cable")
        && (!m_len(asm_id) || m_eq(j_string(cable,"assemblyId"),asm_id))) {
        cable=load64(cable+24);
    }
    if !cable {
        puppy_cables_count=0;puppy_cables_err_count=0;puppy_cables_warn_count=0;puppy_cables_set_alert("");return 1;
    }
    puppy_cables_ensure_obstacles(project);
    let data=j_get(item,"data");
    let instances=j_get(data,"instances");
    let poses=0;
    if !pose_buf {
        poses=puppy_asm_poses_ro(project);
        if !poses {poses=pc_assembly_poses(data);}
    }
    let plan_ptr=m_take(8);
    let plan_n=puppy_cables_ensure_plan(project,mech,instances,asm_id,plan_ptr);
    let plan=load64(plan_ptr);
    if plan_n<=0 || !plan {
        puppy_cables_count=0;puppy_cables_err_count=0;puppy_cables_warn_count=0;puppy_cables_set_alert("");return 1;
    }
    let rules=puppy_mrc_rules(project);
    let min_bend_rule=puppy_mrc_rule_nm(rules,"minCableBendRadiusMm",6000000);
    let is_live=(pose_buf!=0);
    let cache=puppy_cables_ensure_cache();
    let mcache=puppy_cables_ensure_mesh_cache();

    let pts=m_take(96*24);
    let tans=m_take(96*24);
    let stats=m_take(32);
    let frame_obs=frame_obs_in;
    if !frame_obs && !puppy_embed_mode {frame_obs=puppy_cables_prep_frame_obs(instances,pose_buf,pose_n,poses);}
    let use_fast_i64=(puppy_embed_mode && !frame_obs);

    let clamp_sig=0;
    if puppy_cables_clamped && puppy_cables_clamped_name {
        clamp_sig=1;
        let cn=puppy_cables_clamped_name+24;
        let k_c=0;let len_c=m_len(cn);
        while k_c<len_c {clamp_sig=puppy_cables_hash_i64(clamp_sig,load8(cn+k_c));k_c=k_c+1;}
    }

    let vis_sig=0;
    if puppy_vis_active && puppy_vis_mask && puppy_vis_mask_n>0 {
        vis_sig=1;
        let vi=0;
        while vi<puppy_vis_mask_n {
            vis_sig=puppy_cables_hash_i64(vis_sig,load8(puppy_vis_mask+vi));
            vi=vi+1;
        }
    }

    // Pass 1: evaluate dirty cables via compiled plan + smart base cache + per-cable curve cache
    let any_dirty=0;
    if !is_live || !puppy_cables_mesh || puppy_cables_count<=0 || clamp_sig!=puppy_cables_cache_clamp_sig || vis_sig!=puppy_cables_cache_vis_sig {any_dirty=1;}
    let smart_npts_ptr=m_take(8);
    let smart_guides=m_take(8*96);
    let smart_ng_ptr=m_take(8);
    let smart_phash_ptr=m_take(8);
    let smart_i64_ptr=m_take(8);
    let ci=0;
    while ci<plan_n {
        let crec=plan+ci*560;
        let c=load64(crec);
        let ia=load64(crec+232);let ib=load64(crec+240);
        let if_a=load64(crec+248);let if_b=load64(crec+256);
        let pa=puppy_cables_pose_by_idx(pose_buf,pose_n,poses,load64(crec+8));
        let pb=puppy_cables_pose_by_idx(pose_buf,pose_n,poses,load64(crec+16));
        if pa && pb {
            let slot=0;let mc=0;
            if cache && ci<puppy_cables_cache_cap {slot=cache+ci*puppy_cables_slot_bytes;}
            if mcache && ci<puppy_cables_cache_cap {mc=mcache+ci*48;}
            let smart=0;
            if slot {
                store64(smart_i64_ptr,0);
                smart=puppy_cables_try_smart_cache(slot,crec,c,pa,pb,instances,pose_buf,pose_n,poses,frame_obs,is_live,pts,tans,stats,smart_npts_ptr,smart_guides,smart_ng_ptr,smart_phash_ptr,smart_i64_ptr);
            }
            if smart==1 {
                let snpts=load64(smart_npts_ptr);
                let bhash=load64(slot+5264);
                let bis_live=load64(slot+5240);
                let bi64=load64(smart_i64_ptr);
                if !(load64(slot) && load64(slot+8)==bhash && load64(slot+16)==bis_live && load64(slot+11000)==bi64) {
                    any_dirty=1;
                    store64(slot,1);
                    store64(slot+8,bhash);
                    store64(slot+16,bis_live);
                    store64(slot+24,snpts);
                    store64(slot+11000,bi64);
                    m_copy(slot+32,stats,32);
                    m_copy(slot+64,pts,snpts*24);
                    m_copy(slot+2368,tans,snpts*24);
                    if mc {store64(mc+40,0);}
                }
            }else if smart==2 {
                any_dirty=1;
                let snpts=load64(smart_npts_ptr);
                let bi64=load64(smart_i64_ptr);
                store64(slot,1);
                store64(slot+8,0);
                store64(slot+16,load64(slot+5240));
                store64(slot+24,snpts);
                store64(slot+11000,bi64);
                m_copy(slot+32,stats,32);
                m_copy(slot+64,pts,snpts*24);
                m_copy(slot+2368,tans,snpts*24);
                if mc {store64(mc+40,0);}
                if !is_live {
                    puppy_cables_store_base_slot_ex(slot,snpts,load64(smart_phash_ptr),pa,pb,smart_guides,load64(smart_ng_ptr),pts,tans,stats,bi64);
                    if !bi64 && load64(slot+4672)==21 {
                        puppy_cables_resample_poly(pts,snpts,slot+4728,21);
                        let oa_w=puppy_mrc_world_pt(pa,load64(crec+40),load64(crec+48),load64(crec+56));
                        let ob_w=puppy_mrc_world_pt(pb,load64(crec+64),load64(crec+72),load64(crec+80));
                        cg_error=0;
                        puppy_cables_write_f3_from_pt(slot+4680,oa_w);
                        puppy_cables_write_f3_from_pt(slot+4704,ob_w);
                    }
                }
            }else {
                let sig=0;
                let hit=0;
                if slot {
                    if use_fast_i64 {
                        sig=load64(smart_phash_ptr);
                        if !sig {sig=puppy_cables_ports_hash_fast(crec,pa,pb,pose_buf,pose_n,poses,0,0);}
                    }else {
                        sig=puppy_cables_cable_sig(c,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses,frame_obs);
                    }
                    if load64(slot) && load64(slot+8)==sig && (is_live || !load64(slot+16)) && load64(slot+11000)==use_fast_i64 {
                        hit=1;
                    }
                }
                if !hit {
                    any_dirty=1;
                    let mk=m_mark();
                    let npts=0;
                    if use_fast_i64 {
                        npts=puppy_cable_eval_fast_i64(crec,pa,pb,pose_buf,pose_n,poses,min_bend_rule,is_live,pts,tans,stats);
                    }else {
                        npts=puppy_cable_eval_curve_ex(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses,min_bend_rule,frame_obs,slot,pts,tans,stats);
                    }
                    m_reset(mk);
                    if mc {store64(mc+40,0);}
                    if slot && npts>=2 {
                        store64(slot,1);
                        store64(slot+8,sig);
                        store64(slot+16,is_live);
                        store64(slot+24,npts);
                        store64(slot+11000,use_fast_i64);
                        m_copy(slot+32,stats,32);
                        m_copy(slot+64,pts,npts*24);
                        m_copy(slot+2368,tans,npts*24);
                        if !is_live {
                            let b_ng_ptr=m_take(8);
                            let b_guides=m_take(8*96);
                            let b_phash=puppy_cables_ports_hash_fast(crec,pa,pb,pose_buf,pose_n,poses,b_guides,b_ng_ptr);
                            puppy_cables_store_base_slot_ex(slot,npts,b_phash,pa,pb,b_guides,load64(b_ng_ptr),pts,tans,stats,use_fast_i64);
                        }
                    }else if slot {
                        store64(slot,0);
                    }
                }
            }
        }
        ci=ci+1;
    }

    if !is_live && !puppy_embed_mode && puppy_cables_inst_map && puppy_cables_inst_count>0 && poses {
        let pose_cnt=cg_count(poses);
        let inst_s=pc_first(instances);let ii_s=0;
        while inst_s && ii_s<puppy_cables_inst_count {
            let iid_s=j_string(inst_s,"id");
            let p_n=0;
            if ii_s<pose_cnt {
                let row_s=cg_at(poses,ii_s);
                if row_s && m_eq(load64(row_s),iid_s) {p_n=load64(row_s+24);}
            }
            if !p_n {p_n=puppy_mrc_pose_for(poses,iid_s);}
            if p_n {m_copy(puppy_cables_inst_map+ii_s*112,p_n,96);}
            inst_s=load64(inst_s+24);ii_s=ii_s+1;
        }
    }

    if is_live && !any_dirty {return 1;}

    // Pass 2: build alerts & pack cached per-cable vertex buffers directly into staging VBO
    let err_cnt=0;let warn_cnt=0;let best_prio=0;let best_msg="";
    let vbo_len=0;
    let u0_tmp=m_take(24);
    let has_clamped_filter=(puppy_cables_clamped && puppy_cables_clamped_name!=0);
    ci=0;
    while ci<plan_n {
        let crec=plan+ci*560;
        let pa=puppy_cables_pose_by_idx(pose_buf,pose_n,poses,load64(crec+8));
        let pb=puppy_cables_pose_by_idx(pose_buf,pose_n,poses,load64(crec+16));
        if pa && pb {
            let cat_a=load64(crec+24);let cat_b=load64(crec+32);
            let vis_ok=!puppy_vis_active || !puppy_vis_mask
                || (cat_a>=0 && cat_a<puppy_vis_mask_n && load8(puppy_vis_mask+cat_a)!=0
                    && cat_b>=0 && cat_b<puppy_vis_mask_n && load8(puppy_vis_mask+cat_b)!=0);
            if vis_ok {
                let npts=0;let cur_i64=use_fast_i64;
                let use_pts=pts;let use_tans=tans;let use_stats=stats;
                let mc=0;
                if cache && ci<puppy_cables_cache_cap {
                    let slot=cache+ci*puppy_cables_slot_bytes;
                    if load64(slot) {
                        npts=load64(slot+24);
                        cur_i64=load64(slot+11000);
                        use_stats=slot+32;
                        use_pts=slot+64;
                        use_tans=slot+2368;
                    }
                    if mcache {mc=mcache+ci*48;}
                }else {
                    let mk=m_mark();
                    if use_fast_i64 {
                        npts=puppy_cable_eval_fast_i64(crec,pa,pb,pose_buf,pose_n,poses,min_bend_rule,is_live,pts,tans,stats);
                        cur_i64=1;
                    }else {
                        npts=puppy_cable_eval_curve_ex(load64(crec),load64(crec+232),load64(crec+240),load64(crec+248),load64(crec+256),pa,pb,instances,pose_buf,pose_n,poses,min_bend_rule,frame_obs,0,pts,tans,stats);
                        cur_i64=0;
                    }
                    m_reset(mk);
                }
                if npts>=2 {
                    let arc_nm=load64(use_stats);let min_r_nm=load64(use_stats+8);
                    let taut_nm=load64(use_stats+16);let flags=load64(use_stats+24);
                    let cname=load64(crec+528);
                    let clamped_this=0;
                    if has_clamped_filter && m_eq(cname,puppy_cables_clamped_name+24) {
                        flags=flags|1;clamped_this=1;
                        if best_prio<4 {best_prio=4;best_msg=m_cat("Cable taut (stop): ",cname);}
                    }
                    if flags&1 {
                        err_cnt=err_cnt+1;
                        if best_prio<3 {
                            best_prio=3;
                            let lim_nm=load64(crec+168);
                            if lim_nm<=0 {lim_nm=load64(crec+176);}
                            let excess_nm=taut_nm-lim_nm;if excess_nm<0 {excess_nm=arc_nm-lim_nm;}
                            if excess_nm>0 {best_msg=m_cat("Cable too short: ",m_cat(cname,m_cat(" (+",m_cat(puppy_mrc_fmt_mm(excess_nm),")"))));}
                            else {best_msg=m_cat("Cable too short: ",cname);}
                        }
                    }else if flags&4 {
                        err_cnt=err_cnt+1;
                        if best_prio<2 {
                            best_prio=2;
                            best_msg=m_cat("Cable bend too tight: ",m_cat(cname,m_cat(" (R ",m_cat(puppy_mrc_fmt_mm(min_r_nm),")"))));
                        }
                    }else if flags&2 {
                        warn_cnt=warn_cnt+1;
                        if best_prio<1 {
                            best_prio=1;
                            let lim_nm=load64(crec+168);
                            if lim_nm<=0 {lim_nm=load64(crec+176);}
                            let rem_nm=lim_nm-taut_nm;if rem_nm<0 {rem_nm=0;}
                            best_msg=m_cat("Cable near taut: ",m_cat(cname,m_cat(" (slack ",m_cat(puppy_mrc_fmt_mm(rem_nm),")"))));
                        }
                    }

                    let is_rib=load64(crec+216);
                    let dia_nm=load64(crec+160);
                    let rgb=load64(crec+208);
                    let ns_est=10;
                    if is_rib {
                        ns_est=8;if puppy_embed_mode {ns_est=5;}else if is_live {ns_est=6;}
                        ns_est=ns_est*3;
                    }else if puppy_embed_mode {
                        ns_est=6;
                    }else if is_live {
                        ns_est=8;
                    }
                    let c_bytes=(npts-1)*ns_est*168;
                    let live_flag=is_live;if puppy_embed_mode {live_flag=0;}
                    let want_mflags=flags|(live_flag<<8)|(clamped_this<<9)|(puppy_embed_mode<<10);

                    let ext_v=puppy_cables_ext_buf();
                    if mc {
                        let cbuf=load64(mc);let ccap=load64(mc+8);let clen=load64(mc+16);
                        if !(load64(mc+40) && load64(mc+32)==want_mflags && cbuf>0 && clen>0) {
                            if cbuf<=0 || ccap<c_bytes {
                                if cbuf>0 {syscall(11,cbuf,ccap,0,0,0,0);}
                                let ncap=c_bytes;
                                cbuf=alloc(ncap);
                                if cbuf<=0 {store64(mc,0);store64(mc+8,0);store64(mc+16,0);store64(mc+40,0);}
                                else {store64(mc,cbuf);store64(mc+8,ncap);}
                            }
                            if cbuf>0 {
                                puppy_cables_xform_dir_1e6_inline(pa,load64(crec+136),load64(crec+144),load64(crec+152),u0_tmp);
                                let mk_s=m_mark();
                                clen=puppy_cables_sweep_mesh_i64(cbuf,use_pts,use_tans,npts,cur_i64,u0_tmp,dia_nm,is_rib,rgb,flags,is_live);
                                m_reset(mk_s);
                                store64(mc+16,clen);store64(mc+32,want_mflags);store64(mc+40,1);
                            }
                        }
                        if ext_v && cbuf>0 && clen>0 {
                            let vbo=load64(ext_v+88);let vcap=load64(ext_v+96);
                            if !vbo || vbo_len+clen>vcap {
                                let ncap=vcap*2;
                                if ncap<vbo_len+clen+65536 {ncap=vbo_len+clen+65536;}
                                let nbuf=alloc(ncap);
                                if nbuf>0 {
                                    if vbo && vbo_len>0 {puppy_cables_copy64(nbuf,vbo,vbo_len);}
                                    if vbo {syscall(11,vbo,vcap,0,0,0,0);}
                                    vbo=nbuf;vcap=ncap;
                                    store64(ext_v+88,vbo);store64(ext_v+96,vcap);
                                }
                            }
                            if vbo && vbo_len+clen<=vcap {
                                puppy_cables_copy64(vbo+vbo_len,cbuf,clen);
                                vbo_len=vbo_len+clen;
                            }
                        }
                    }else if ext_v {
                        let vbo=load64(ext_v+88);let vcap=load64(ext_v+96);
                        if !vbo || vbo_len+c_bytes>vcap {
                            let ncap=vcap*2;
                            if ncap<vbo_len+c_bytes+65536 {ncap=vbo_len+c_bytes+65536;}
                            let nbuf=alloc(ncap);
                            if nbuf>0 {
                                if vbo && vbo_len>0 {puppy_cables_copy64(nbuf,vbo,vbo_len);}
                                if vbo {syscall(11,vbo,vcap,0,0,0,0);}
                                vbo=nbuf;vcap=ncap;
                                store64(ext_v+88,vbo);store64(ext_v+96,vcap);
                            }
                        }
                        if vbo && vbo_len+c_bytes<=vcap {
                            puppy_cables_xform_dir_1e6_inline(pa,load64(crec+136),load64(crec+144),load64(crec+152),u0_tmp);
                            let mk_s=m_mark();
                            let wl=puppy_cables_sweep_mesh_i64(vbo+vbo_len,use_pts,use_tans,npts,cur_i64,u0_tmp,dia_nm,is_rib,rgb,flags,is_live);
                            m_reset(mk_s);
                            vbo_len=vbo_len+wl;
                        }
                    }
                }
            }
        }
        ci=ci+1;
    }

    puppy_cables_cache_clamp_sig=clamp_sig;
    puppy_cables_cache_vis_sig=vis_sig;
    puppy_cables_err_count=err_cnt;
    puppy_cables_warn_count=warn_cnt;
    puppy_cables_set_alert(best_msg);

    let count=vbo_len/28;
    puppy_cables_count=count;
    if count<=0 {return 1;}
    if !puppy_cables_mesh {
        puppy_cables_mesh=puppy_shaded_mesh();
        if !puppy_cables_mesh {return 0;}
    }
    let ext_u=puppy_cables_ext_buf();
    if !ext_u || !load64(ext_u+88) {return 0;}
    return render_mesh_upload(puppy_cables_mesh,load64(ext_u+88),count,0x88e8);
}

fn puppy_cables_rebuild(project,pose_buf,pose_n) {return puppy_cables_rebuild_ex(project,pose_buf,pose_n,0);}

fn puppy_cables_upload(project) {return puppy_cables_rebuild(project,0,0);}
fn puppy_cables_upload_pose_buf(project,pose_buf,n) {return puppy_cables_rebuild(project,pose_buf,n);}

fn puppy_cables_rodrigues_pose(pivot_nm,axis_1e6,delta_deg_nm) {
    let ax=f64_div(f64_from_i64(load64(axis_1e6)),f64_from_i64(1000000));
    let ay=f64_div(f64_from_i64(load64(axis_1e6+8)),f64_from_i64(1000000));
    let az=f64_div(f64_from_i64(load64(axis_1e6+16)),f64_from_i64(1000000));
    let th=pc_radians(delta_deg_nm);
    let c=f64_cos(th);let s=f64_sin(th);
    let omc=f64_sub(f64_from_i64(1),c);
    let r00=f64_add(c,f64_mul(f64_mul(ax,ax),omc));
    let r01=f64_sub(f64_mul(f64_mul(ax,ay),omc),f64_mul(az,s));
    let r02=f64_add(f64_mul(f64_mul(ax,az),omc),f64_mul(ay,s));
    let r10=f64_add(f64_mul(f64_mul(ay,ax),omc),f64_mul(az,s));
    let r11=f64_add(c,f64_mul(f64_mul(ay,ay),omc));
    let r12=f64_sub(f64_mul(f64_mul(ay,az),omc),f64_mul(ax,s));
    let r20=f64_sub(f64_mul(f64_mul(az,ax),omc),f64_mul(ay,s));
    let r21=f64_add(f64_mul(f64_mul(az,ay),omc),f64_mul(ax,s));
    let r22=f64_add(c,f64_mul(f64_mul(az,az),omc));
    let mil=f64_from_i64(1000000);
    let pose=m_take(96);
    let i00=f64_to_i64_round(f64_mul(r00,mil));let i01=f64_to_i64_round(f64_mul(r01,mil));let i02=f64_to_i64_round(f64_mul(r02,mil));
    let i10=f64_to_i64_round(f64_mul(r10,mil));let i11=f64_to_i64_round(f64_mul(r11,mil));let i12=f64_to_i64_round(f64_mul(r12,mil));
    let i20=f64_to_i64_round(f64_mul(r20,mil));let i21=f64_to_i64_round(f64_mul(r21,mil));let i22=f64_to_i64_round(f64_mul(r22,mil));
    store64(pose,i00);store64(pose+8,i01);store64(pose+16,i02);
    store64(pose+24,i10);store64(pose+32,i11);store64(pose+40,i12);
    store64(pose+48,i20);store64(pose+56,i21);store64(pose+64,i22);
    let px=load64(pivot_nm);let py=load64(pivot_nm+8);let pz=load64(pivot_nm+16);
    store64(pose+72,px-(i00*px+i01*py+i02*pz)/1000000);
    store64(pose+80,py-(i10*px+i11*py+i12*pz)/1000000);
    store64(pose+88,pz-(i20*px+i21*py+i22*pz)/1000000);
    return pose;
}

fn puppy_cable_eval_taut_nm_ex(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses_list,phys_len_nm,frame_obs_in,out_oa_f3,out_ob_f3) {
    let oa=puppy_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
    let ob=puppy_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
    let da=puppy_mrc_world_dir(pa,cg_number(j_get(j_get(if_a,"axis"),"x")),cg_number(j_get(j_get(if_a,"axis"),"y")),cg_number(j_get(j_get(if_a,"axis"),"z")));
    let db=puppy_mrc_world_dir(pb,cg_number(j_get(j_get(if_b,"axis"),"x")),cg_number(j_get(j_get(if_b,"axis"),"y")),cg_number(j_get(j_get(if_b,"axis"),"z")));

    let max_wp=10;
    let wp_base=m_take(max_wp*24);
    let g_fixed=m_take(max_wp);gui__zero(g_fixed,max_wp);
    let wp_tmp=m_take(max_wp*24);
    let wt_tmp=m_take(max_wp*24);
    let pts_tmp=m_take(96*24);
    let d0=m_take(24);let d1=m_take(24);
    puppy_cables_write_f3_from_pt(wp_base,oa);
    puppy_cables_write_f3_from_dir(d0,da);puppy_cables_norm_f3(d0);
    puppy_cables_write_f3_from_dir(d1,db);puppy_cables_norm_f3(d1);

    let nw=1;
    let g=pc_first(j_get(c,"guides"));
    while g && nw<max_wp-1 {
        let gid=j_string(g,"instanceId");
        let gpt=puppy_mrc_parse_vec_any(j_get(g,"point"),0,0,0);
        if m_len(gid) && gpt {
            let pg=puppy_cables_get_pose(instances,pose_buf,pose_n,poses_list,gid);
            if pg {
                let wg=puppy_mrc_world_pt(pg,load64(gpt),load64(gpt+8),load64(gpt+16));
                puppy_cables_write_f3_from_pt(wp_base+nw*24,wg);
                if j_get(g,"fixed") && j_value(j_get(g,"fixed")) {store8(g_fixed+nw,1);}
                nw=nw+1;
            }
        }
        g=load64(g+24);
    }
    puppy_cables_write_f3_from_pt(wp_base+nw*24,ob);
    nw=nw+1;

    if out_oa_f3 {m_copy(out_oa_f3,wp_base,24);}
    if out_ob_f3 {m_copy(out_ob_f3,wp_base+(nw-1)*24,24);}

    let bend_nm=0;
    if j_get(c,"bendMm") {bend_nm=cg_number(j_get(c,"bendMm"));if cg_error {cg_error=0;bend_nm=0;}}
    let dist_chord=puppy_cables_dist_f3(wp_base,wp_base+(nw-1)*24);
    let h_nom=f64_mul(dist_chord,f64_div(f64_from_i64(38),f64_from_i64(100)));
    if f64_to_i64_round(h_nom)<12 {h_nom=f64_from_i64(12);}
    if f64_to_i64_round(h_nom)>34 {h_nom=f64_from_i64(34);}
    if bend_nm>0 {h_nom=puppy_cables_nm_to_mm_f(bend_nm);}

    let arc_ptr=m_take(8);
    let n_taut=puppy_cable_sample_slack(wp_base,nw,d0,d1,0,g_fixed,0,h_nom,f64_from_i64(0),12,0,wp_tmp,wt_tmp,pts_tmp,0,arc_ptr);
    let straight_nm=f64_to_i64_round(f64_mul(load64(arc_ptr),f64_from_i64(1000000)));
    if phys_len_nm>0 && straight_nm>phys_len_nm {return straight_nm;}
    if pose_buf && phys_len_nm>0 && straight_nm+45000000<phys_len_nm {return straight_nm;}
    if puppy_cables_obs_count>0 {
        let frame_obs=frame_obs_in;
        if !frame_obs {frame_obs=puppy_cables_prep_frame_obs(instances,pose_buf,pose_n,poses_list);}
        if frame_obs {
            let pad_mm=f64_div(f64_from_i64(27),f64_from_i64(10));
            if !j_value(j_get(c,"ribbon")) && j_get(c,"diameterMm") {
                let d_nm=cg_number(j_get(c,"diameterMm"));
                if !cg_error && d_nm>0 {
                    pad_mm=f64_add(f64_mul(puppy_cables_nm_to_mm_f(d_nm),f64_div(f64_from_i64(1),f64_from_i64(2))),f64_div(f64_from_i64(11),f64_from_i64(10)));
                }
                cg_error=0;
            }
            let bmin=m_take(24);let bmax=m_take(24);
            let act_idx=m_take(puppy_cables_obs_count*8);
            puppy_cables_pts_aabb(pts_tmp,n_taut,f64_add(pad_mm,f64_from_i64(50)),bmin,bmax);
            let n_act=puppy_cables_filter_obs(c,frame_obs,bmin,bmax,pad_mm,act_idx);
            if n_act>0 && puppy_cables_curve_hits_solids(pts_tmp,n_taut,pad_mm,frame_obs,act_idx,n_act) {
                let init_pts=m_take(96*24);
                let init_n=puppy_cable_sample_slack(wp_base,nw,d0,d1,0,g_fixed,0,h_nom,f64_from_i64(1),8,0,wp_tmp,wt_tmp,init_pts,0,arc_ptr);
                let init_arc=load64(arc_ptr);
                if phys_len_nm>0 {
                    let target_mm=puppy_cables_nm_to_mm_f(phys_len_nm);
                    if !f64_lt(target_mm,init_arc) && !puppy_cables_curve_hits_solids(init_pts,init_n,pad_mm,frame_obs,act_idx,n_act) {
                        return straight_nm;
                    }
                }
                let geo_nodes=m_take(17*24);
                let geo_len=puppy_cables_pbd_geodesic(init_pts,init_n,wp_base,d0,wp_base+(nw-1)*24,d1,pad_mm,frame_obs,act_idx,n_act,geo_nodes,17);
                return f64_to_i64_round(f64_mul(geo_len,f64_from_i64(1000000)));
            }
        }
    }
    return straight_nm;
}

fn puppy_cable_eval_taut_nm(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses_list,out_oa_f3,out_ob_f3) {
    return puppy_cable_eval_taut_nm_ex(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses_list,0,0,out_oa_f3,out_ob_f3);
}

fn puppy_cables_max_excess_ex(project,pose_buf,pose_n,frame_obs_in,out_blocker_ptr,out_oa_f3,out_ob_f3,out_ia_ptr,out_ib_ptr) {
    if !project || cad_project_is_studio(project) {return 0;}
    puppy_cables_ensure_obstacles(project);
    let mech=puppy_mrc_mechanical(project);
    let item=cad_project_item(project);
    if !mech || !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let asm_id=j_string(item,"id");
    let data=j_get(item,"data");
    let instances=j_get(data,"instances");
    let poses=0;
    if !pose_buf {
        poses=puppy_asm_poses_ro(project);
        if !poses {poses=pc_assembly_poses(data);}
    }

    let best_ex=0;
    if out_blocker_ptr {store64(out_blocker_ptr,0);}
    if out_ia_ptr {store64(out_ia_ptr,0);}
    if out_ib_ptr {store64(out_ib_ptr,0);}
    let oa_tmp=m_take(24);let ob_tmp=m_take(24);
    let frame_obs=frame_obs_in;
    if !frame_obs {frame_obs=puppy_cables_prep_frame_obs(instances,pose_buf,pose_n,poses);}
    let cache=0;
    if pose_buf {cache=puppy_cables_ensure_cache();}

    let pts_ex=m_take(96*24);let tans_ex=m_take(96*24);let stats_ex=m_take(32);let npts_ex_ptr=m_take(8);
    let ci=0;
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
            let is_flex=j_value(j_get(c,"flex"))!=0;
            let has_body=m_len(j_string(c,"cableInstanceId"))>0;
            if is_flex || !has_body {
                let phys_len=0;
                if j_get(c,"lengthMm") {phys_len=cg_number(j_get(c,"lengthMm"));if cg_error || phys_len<=0 {cg_error=0;phys_len=0;}}
                let ea=j_get(c,"a");let eb=j_get(c,"b");
                let ia=pc_find(instances,j_string(ea,"instanceId"));
                let ib=pc_find(instances,j_string(eb,"instanceId"));
                if ia && ib {
                    let if_a=puppy_mrc_find_iface(mech,j_string(ia,"partId"),j_string(ea,"interface"));
                    let if_b=puppy_mrc_find_iface(mech,j_string(ib,"partId"),j_string(eb,"interface"));
                    if if_a && if_b {
                        let ia_id=j_string(ia,"id");let ib_id=j_string(ib,"id");
                        let pa=puppy_cables_get_pose(instances,pose_buf,pose_n,poses,ia_id);
                        let pb=puppy_cables_get_pose(instances,pose_buf,pose_n,poses,ib_id);
                        if pa && pb {
                            if phys_len>0 {
                                let taut_nm=0;
                                let hit_cache=0;
                                if cache && ci<puppy_cables_cache_cap {
                                    let slot=cache+ci*puppy_cables_slot_bytes;
                                    let smart=puppy_cables_try_smart_cache(slot,0,c,pa,pb,instances,pose_buf,pose_n,poses,frame_obs,1,pts_ex,tans_ex,stats_ex,npts_ex_ptr,0,0,0,0);
                                    if smart {
                                        taut_nm=load64(stats_ex+16);
                                        hit_cache=1;
                                    }else {
                                        let sig=puppy_cables_cable_sig(c,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses,frame_obs);
                                        if load64(slot) && load64(slot+8)==sig {
                                            taut_nm=load64(slot+48);
                                            hit_cache=1;
                                        }
                                    }
                                }
                                if !hit_cache {
                                    let mk=m_mark();
                                    taut_nm=puppy_cable_eval_taut_nm_ex(c,ia,ib,if_a,if_b,pa,pb,instances,pose_buf,pose_n,poses,phys_len,frame_obs,oa_tmp,ob_tmp);
                                    m_reset(mk);
                                }else if out_oa_f3 || out_ob_f3 {
                                    let org_a=j_get(if_a,"origin");
                                    let oa_nm=puppy_mrc_world_pt(pa,cg_number(j_get(org_a,"x")),cg_number(j_get(org_a,"y")),cg_number(j_get(org_a,"z")));
                                    let org_b=j_get(if_b,"origin");
                                    let ob_nm=puppy_mrc_world_pt(pb,cg_number(j_get(org_b,"x")),cg_number(j_get(org_b,"y")),cg_number(j_get(org_b,"z")));
                                    cg_error=0;
                                    puppy_cables_write_f3_from_pt(oa_tmp,oa_nm);
                                    puppy_cables_write_f3_from_pt(ob_tmp,ob_nm);
                                }
                                let ex=taut_nm-phys_len;
                                if ex>best_ex {
                                    best_ex=ex;
                                    if out_blocker_ptr {store64(out_blocker_ptr,j_string(c,"name"));}
                                    if out_oa_f3 {m_copy(out_oa_f3,oa_tmp,24);}
                                    if out_ob_f3 {m_copy(out_ob_f3,ob_tmp,24);}
                                    if out_ia_ptr {store64(out_ia_ptr,ia_id);}
                                    if out_ib_ptr {store64(out_ib_ptr,ib_id);}
                                }
                            }
                            ci=ci+1;
                        }
                    }
                }
            }
        }
        c=load64(c+24);
    }
    return best_ex;
}

fn puppy_cables_max_excess(project,pose_buf,pose_n,out_blocker_ptr,out_oa_f3,out_ob_f3,out_ia_ptr,out_ib_ptr) {
    return puppy_cables_max_excess_ex(project,pose_buf,pose_n,0,out_blocker_ptr,out_oa_f3,out_ob_f3,out_ia_ptr,out_ib_ptr);
}

fn puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,delta_deg_nm,out_n_ptr) {
    if !project || !puppy_draw_ranges || !puppy_catalog {return 0;}
    if !puppy_cables_inst_map {puppy_cables_ensure_obstacles(project);}
    let delta=puppy_cables_rodrigues_pose(pivot_nm,axis_1e6,delta_deg_nm);
    if puppy_cables_inst_map && puppy_cables_inst_count>0 && puppy_cables_cat_count>0 {
        let n=puppy_cables_inst_count;
        let pcount=puppy_cables_cat_count;
        let pose_buf=m_take(n*96);
        let i=0;
        while i<n {
            let row=puppy_cables_inst_map+i*112;
            let cat_idx=load64(row+96);
            let is_fol=0;
            if cat_idx>=0 && cat_idx<pcount {is_fol=load64(puppy_draw_ranges+cat_idx*16+8)!=0;}
            if is_fol {m_copy(pose_buf+i*96,ca_product(delta,row),96);}
            else {m_copy(pose_buf+i*96,row,96);}
            i=i+1;
        }
        if out_n_ptr {store64(out_n_ptr,n);}
        return pose_buf;
    }
    let parts=j_parse(puppy_catalog+24);
    let pcount=cg_j_count(parts);
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");
    let instances=j_get(data,"instances");
    let n=cg_j_count(instances);
    if n<=0 {return 0;}
    let base_rows=puppy_asm_poses_ro(project);
    if !base_rows {base_rows=pc_assembly_poses(data);}
    if !base_rows {return 0;}
    let pose_buf=m_take(n*96);
    let inst=pc_first(instances);let i=0;
    while inst && i<n {
        let iid=j_string(inst,"id");
        let bp=puppy_mrc_pose_for(base_rows,iid);
        let is_fol=0;
        let p=pc_first(parts);let pi=0;
        while p && pi<pcount {
            if m_eq(j_string(p,"id"),iid) {is_fol=load64(puppy_draw_ranges+pi*16+8)!=0;p=0;}
            else {p=load64(p+24);pi=pi+1;}
        }
        if bp {
            if is_fol {m_copy(pose_buf+i*96,ca_product(delta,bp),96);}
            else {m_copy(pose_buf+i*96,bp,96);}
        }
        inst=load64(inst+24);i=i+1;
    }
    if out_n_ptr {store64(out_n_ptr,n);}
    return pose_buf;
}

fn puppy_cables_update_hinge_drag(project,pivot_nm,axis_1e6,delta_deg_nm) {
    if !puppy_cables_count {return 1;}
    let n_ptr=m_take(8);
    let pose_buf=puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,delta_deg_nm,n_ptr);
    if !pose_buf {return 1;}
    return puppy_cables_rebuild(project,pose_buf,load64(n_ptr));
}

fn puppy_cables_resolve_hinge_drag(project,pivot_nm,axis_1e6,cur_angle_nm,want_angle_nm,home_nm) {
    if !puppy_cables_count {return want_angle_nm;}
    let n_ptr=m_take(8);
    let blocker=m_take(8);
    let p_want=puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,want_angle_nm-home_nm,n_ptr);
    if !p_want {return want_angle_nm;}
    let n=load64(n_ptr);
    let ex_want=puppy_cables_max_excess(project,p_want,n,blocker,0,0,0,0);
    if ex_want<=0 {puppy_cables_clear_clamp();return want_angle_nm;}

    let p_cur=puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,cur_angle_nm-home_nm,n_ptr);
    let ex_cur=0;if p_cur {ex_cur=puppy_cables_max_excess(project,p_cur,n,0,0,0,0,0);}
    let lim=0;if ex_cur>lim {lim=ex_cur;}
    if ex_want<=lim {puppy_cables_clear_clamp();return want_angle_nm;}

    let lo=cur_angle_nm;let hi=want_angle_nm;let bi=0;
    let b_tmp=m_take(8);
    while bi<10 {
        let mid=lo+(hi-lo)/2;
        let pm=puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,mid-home_nm,n_ptr);
        let ex=puppy_cables_max_excess(project,pm,n,b_tmp,0,0,0,0);
        if ex<=lim {lo=mid;}
        else {hi=mid;if load64(b_tmp) {store64(blocker,load64(b_tmp));}}
        bi=bi+1;
    }
    puppy_cables_set_clamp(load64(blocker));
    return lo;
}

fn puppy_cables_drag_hinge_step(project,pivot_nm,axis_1e6,cur_angle_nm,want_angle_nm,home_nm) {
    if !puppy_cables_count {return want_angle_nm;}
    let n_ptr=m_take(8);
    let blocker=m_take(8);
    let p_want=puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,want_angle_nm-home_nm,n_ptr);
    if !p_want {return want_angle_nm;}
    let n=load64(n_ptr);
    let item=cad_project_item(project);
    let instances=0;if item {instances=j_get(j_get(item,"data"),"instances");}
    let frame_obs=puppy_cables_prep_frame_obs(instances,p_want,n,0);
    let ex_want=puppy_cables_max_excess_ex(project,p_want,n,frame_obs,blocker,0,0,0,0);
    if ex_want<=0 {
        puppy_cables_clear_clamp();
        puppy_cables_rebuild_ex(project,p_want,n,frame_obs);
        return want_angle_nm;
    }

    let p_cur=puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,cur_angle_nm-home_nm,n_ptr);
    let ex_cur=0;if p_cur {ex_cur=puppy_cables_max_excess_ex(project,p_cur,n,0,0,0,0,0,0);}
    let lim=0;if ex_cur>lim {lim=ex_cur;}
    if ex_want<=lim {
        puppy_cables_clear_clamp();
        puppy_cables_rebuild_ex(project,p_want,n,frame_obs);
        return want_angle_nm;
    }

    let lo=cur_angle_nm;let hi=want_angle_nm;let bi=0;
    let b_tmp=m_take(8);
    while bi<10 {
        let mid=lo+(hi-lo)/2;
        let pm=puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,mid-home_nm,n_ptr);
        let ex=puppy_cables_max_excess_ex(project,pm,n,0,b_tmp,0,0,0,0);
        if ex<=lim {lo=mid;}
        else {hi=mid;if load64(b_tmp) {store64(blocker,load64(b_tmp));}}
        bi=bi+1;
    }
    puppy_cables_set_clamp(load64(blocker));
    let p_lo=puppy_cables_build_hinge_poses(project,pivot_nm,axis_1e6,lo-home_nm,n_ptr);
    if p_lo {puppy_cables_rebuild_ex(project,p_lo,n,0);}
    return lo;
}

fn puppy_cables_build_catalog_poses(project,cat_poses,pcount,out_n_ptr) {
    if !project || !puppy_catalog || !cat_poses || pcount<=0 {return 0;}
    if !puppy_cables_inst_map {puppy_cables_ensure_obstacles(project);}
    if puppy_cables_inst_map && puppy_cables_inst_count>0 {
        let n=puppy_cables_inst_count;
        let pose_buf=m_take(n*96);
        let i=0;
        while i<n {
            let row=puppy_cables_inst_map+i*112;
            let cat_idx=load64(row+96);
            if cat_idx>=0 && cat_idx<pcount {m_copy(pose_buf+i*96,cat_poses+cat_idx*96,96);}
            else {m_copy(pose_buf+i*96,row,96);}
            i=i+1;
        }
        if out_n_ptr {store64(out_n_ptr,n);}
        return pose_buf;
    }
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");
    let instances=j_get(data,"instances");
    let n=cg_j_count(instances);
    if n<=0 {return 0;}
    let parts=j_parse(puppy_catalog+24);
    let base_rows=0;
    let pose_buf=m_take(n*96);
    let inst=pc_first(instances);let i=0;
    while inst && i<n {
        let iid=j_string(inst,"id");
        let p=pc_first(parts);let pi=0;let found=0;
        while p && pi<pcount && !found {
            if m_eq(j_string(p,"id"),iid) {
                m_copy(pose_buf+i*96,cat_poses+pi*96,96);
                found=1;
            }
            p=load64(p+24);pi=pi+1;
        }
        if !found {
            if !base_rows {base_rows=puppy_asm_poses_ro(project);if !base_rows {base_rows=pc_assembly_poses(data);}}
            let bp=puppy_mrc_pose_for(base_rows,iid);
            if bp {m_copy(pose_buf+i*96,bp,96);}
        }
        inst=load64(inst+24);i=i+1;
    }
    if out_n_ptr {store64(out_n_ptr,n);}
    return pose_buf;
}

fn puppy_cables_excess_catalog_poses(project,cat_poses,pcount,out_blocker_ptr) {
    if !puppy_cables_count {return 0;}
    let n_ptr=m_take(8);
    let pose_buf=puppy_cables_build_catalog_poses(project,cat_poses,pcount,n_ptr);
    if !pose_buf {return 0;}
    return puppy_cables_max_excess(project,pose_buf,load64(n_ptr),out_blocker_ptr,0,0,0,0);
}

fn puppy_cables_upload_catalog_poses(project,cat_poses,pcount) {
    if !puppy_cables_count {return 1;}
    let n_ptr=m_take(8);
    let pose_buf=puppy_cables_build_catalog_poses(project,cat_poses,pcount,n_ptr);
    if !pose_buf {return 1;}
    return puppy_cables_rebuild(project,pose_buf,load64(n_ptr));
}

fn puppy_cables_group_has_id(gids,iid) {
    if !gids || !iid || !m_len(iid) {return 0;}
    let gp=pc_first(gids);
    while gp {
        if m_eq(j_string(gp,""),iid) || m_eq(j_value(gp),iid) {return 1;}
        gp=load64(gp+24);
    }
    return 0;
}

fn puppy_cables_build_translate_poses(project,dx_nm,dy_nm,dz_nm,out_n_ptr) {
    if !project || !puppy_asm_drag_group_ids {return 0;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");
    let instances=j_get(data,"instances");
    let n=cg_j_count(instances);
    if n<=0 {return 0;}
    let base_rows=puppy_asm_poses_ro(project);
    if !base_rows {base_rows=pc_assembly_poses(data);}
    if !base_rows {return 0;}
    let gids=j_parse(puppy_asm_drag_group_ids+24);
    let pose_buf=m_take(n*96);
    let inst=pc_first(instances);let i=0;
    while inst && i<n {
        let iid=j_string(inst,"id");
        let bp=puppy_mrc_pose_for(base_rows,iid);
        if bp {
            m_copy(pose_buf+i*96,bp,96);
            if puppy_cables_group_has_id(gids,iid) {
                store64(pose_buf+i*96+72,load64(bp+72)+dx_nm);
                store64(pose_buf+i*96+80,load64(bp+80)+dy_nm);
                store64(pose_buf+i*96+88,load64(bp+88)+dz_nm);
            }
        }
        inst=load64(inst+24);i=i+1;
    }
    if out_n_ptr {store64(out_n_ptr,n);}
    return pose_buf;
}

fn puppy_cables_update_translate_drag(project,dx_nm,dy_nm,dz_nm) {
    if !puppy_cables_count {return 1;}
    let n_ptr=m_take(8);
    let pose_buf=puppy_cables_build_translate_poses(project,dx_nm,dy_nm,dz_nm,n_ptr);
    if !pose_buf {return 1;}
    return puppy_cables_rebuild(project,pose_buf,load64(n_ptr));
}

fn puppy_cables_resolve_translate_drag(project,prev_dx,prev_dy,prev_dz,in_out_delta) {
    if !puppy_cables_count || !puppy_asm_drag_group_ids {return 0;}
    let wx=load64(in_out_delta);let wy=load64(in_out_delta+8);let wz=load64(in_out_delta+16);
    let n_ptr=m_take(8);
    let blocker=m_take(8);let ia_ptr=m_take(8);let ib_ptr=m_take(8);
    let oa_f3=m_take(24);let ob_f3=m_take(24);
    let p_want=puppy_cables_build_translate_poses(project,wx,wy,wz,n_ptr);
    if !p_want {return 0;}
    let n=load64(n_ptr);
    let ex_want=puppy_cables_max_excess(project,p_want,n,blocker,oa_f3,ob_f3,ia_ptr,ib_ptr);
    if ex_want<=0 {puppy_cables_clear_clamp();return 0;}

    let p_prev=puppy_cables_build_translate_poses(project,prev_dx,prev_dy,prev_dz,n_ptr);
    let ex_prev=0;if p_prev {ex_prev=puppy_cables_max_excess(project,p_prev,n,0,0,0,0,0);}
    let lim=0;if ex_prev>lim {lim=ex_prev;}
    if ex_want<=lim {puppy_cables_clear_clamp();return 0;}

    // Step A: radial bisection from prev_delta toward want_delta
    let t_lo=0;let t_hi=1024;let bi=0;
    let b_tmp=m_take(8);
    while bi<10 {
        let mid=(t_lo+t_hi)/2;
        let mx=prev_dx+(wx-prev_dx)*mid/1024;
        let my=prev_dy+(wy-prev_dy)*mid/1024;
        let mz=prev_dz+(wz-prev_dz)*mid/1024;
        let pm=puppy_cables_build_translate_poses(project,mx,my,mz,n_ptr);
        let ex=puppy_cables_max_excess(project,pm,n,b_tmp,0,0,0,0);
        if ex<=lim {t_lo=mid;}
        else {t_hi=mid;if load64(b_tmp) {store64(blocker,load64(b_tmp));}}
        bi=bi+1;
    }
    let hx=prev_dx+(wx-prev_dx)*t_lo/1024;
    let hy=prev_dy+(wy-prev_dy)*t_lo/1024;
    let hz=prev_dz+(wz-prev_dz)*t_lo/1024;

    // Step B: circular tether swing around anchor port at hit pose
    let t_probe=t_lo+1;if t_probe>1024 {t_probe=1024;}
    let px=prev_dx+(wx-prev_dx)*t_probe/1024;
    let py=prev_dy+(wy-prev_dy)*t_probe/1024;
    let pz=prev_dz+(wz-prev_dz)*t_probe/1024;
    let p_hit=puppy_cables_build_translate_poses(project,px,py,pz,n_ptr);
    if p_hit {
        puppy_cables_max_excess(project,p_hit,n,b_tmp,oa_f3,ob_f3,ia_ptr,ib_ptr);
        if load64(b_tmp) {store64(blocker,load64(b_tmp));}
    }
    let gids=j_parse(puppy_asm_drag_group_ids+24);
    let ma=puppy_cables_group_has_id(gids,load64(ia_ptr));
    let mb=puppy_cables_group_has_id(gids,load64(ib_ptr));
    if (ma && !mb) || (!ma && mb) {
        let mov_pt=oa_f3;let anc_pt=ob_f3;
        if mb {mov_pt=ob_f3;anc_pt=oa_f3;}
        let v0=m_take(24);let u=m_take(24);let rem=m_take(24);
        let k=0;
        while k<3 {store64(v0+k*8,f64_sub(load64(mov_pt+k*8),load64(anc_pt+k*8)));k=k+1;}
        let mil=f64_from_i64(1000000);
        store64(rem,f64_div(f64_from_i64(wx-hx),mil));
        store64(rem+8,f64_div(f64_from_i64(wy-hy),mil));
        store64(rem+16,f64_div(f64_from_i64(wz-hz),mil));
        let r_len=f64_sqrt(puppy_cables_dot_f3(v0,v0));
        let rem_len=f64_sqrt(puppy_cables_dot_f3(rem,rem));
        if f64_to_i64_round(f64_mul(r_len,f64_from_i64(1000)))>1000 && f64_to_i64_round(f64_mul(rem_len,f64_from_i64(1000)))>100 {
            k=0;while k<3 {store64(u+k*8,f64_add(load64(v0+k*8),load64(rem+k*8)));k=k+1;}
            let u_len=f64_sqrt(puppy_cables_dot_f3(u,u));
            if f64_to_i64_round(f64_mul(u_len,f64_from_i64(1000)))>1000 {
                let sc=f64_div(r_len,u_len);
                let cx=hx+f64_to_i64_round(f64_mul(f64_sub(f64_mul(sc,load64(u)),load64(v0)),mil));
                let cy=hy+f64_to_i64_round(f64_mul(f64_sub(f64_mul(sc,load64(u+8)),load64(v0+8)),mil));
                let cz=hz+f64_to_i64_round(f64_mul(f64_sub(f64_mul(sc,load64(u+16)),load64(v0+16)),mil));
                if puppy_collision_mode {
                    let col_tmp=m_take(24);
                    puppy_col_resolve(cx,cy,cz,col_tmp);
                    cx=load64(col_tmp);cy=load64(col_tmp+8);cz=load64(col_tmp+16);
                }
                let p_c=puppy_cables_build_translate_poses(project,cx,cy,cz,n_ptr);
                let ex_c=puppy_cables_max_excess(project,p_c,n,0,0,0,0,0);
                if ex_c<=lim {
                    hx=cx;hy=cy;hz=cz;
                }else {
                    let s_lo=0;let s_hi=64;let si=0;
                    while si<6 {
                        let sm=(s_lo+s_hi)/2;
                        let sx=hx+(cx-hx)*sm/64;
                        let sy=hy+(cy-hy)*sm/64;
                        let sz=hz+(cz-hz)*sm/64;
                        let ps=puppy_cables_build_translate_poses(project,sx,sy,sz,n_ptr);
                        if puppy_cables_max_excess(project,ps,n,0,0,0,0,0)<=lim {s_lo=sm;}
                        else {s_hi=sm;}
                        si=si+1;
                    }
                    hx=hx+(cx-hx)*s_lo/64;
                    hy=hy+(cy-hy)*s_lo/64;
                    hz=hz+(cz-hz)*s_lo/64;
                }
            }
        }
    }

    store64(in_out_delta,hx);store64(in_out_delta+8,hy);store64(in_out_delta+16,hz);
    puppy_cables_set_clamp(load64(blocker));
    return 1;
}

fn puppy_cables_draw() {
    if puppy_isolated || puppy_explode_scale || !puppy_cables_mesh || puppy_cables_count<=0 {return 1;}
    render_studio_set_selection(puppy_material,0,0);
    render_studio_set_overlay(puppy_material,0);
    render_studio_set_motion(puppy_material,0,0,0,0);
    return render_studio_draw(puppy_device,puppy_material,puppy_cables_mesh,4,0,puppy_cables_count);
}

fn puppy_cables_close() {
    if puppy_cables_mesh {render_mesh_close(puppy_cables_mesh);puppy_cables_mesh=0;}
    puppy_cables_free_obstacles();
    if puppy_cables_cache {
        syscall(11,puppy_cables_cache,puppy_cables_cache_cap*puppy_cables_slot_bytes,0,0,0,0);
        puppy_cables_cache=0;
    }
    puppy_cables_count=0;
    puppy_cables_err_count=0;
    puppy_cables_warn_count=0;
    puppy_cables_set_alert("");
    puppy_cables_clear_clamp();
    return 1;
}
