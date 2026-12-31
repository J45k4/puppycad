// Real-time GPU finite-pole delta preview for coupled assembly hinge dragging.
// Pre-bakes kinematic chains once on mouse-down, solves couplings on a tiny
// stripped JSON (< 5 KB), and animates moving occurrences on the GPU via
// puppy_material (moving=1 Rodrigues rotation, moving=2 translation) at 60+ FPS.

global puppy_cdrag_active=0;
global puppy_cdrag_pcount=0;
global puppy_cdrag_nodes=0;
global puppy_cdrag_topo=0;
global puppy_cdrag_draw=0;
global puppy_cdrag_rcount=0;
global puppy_cdrag_rev_ids=0;
global puppy_cdrag_mini_json=0;
global puppy_cdrag_orig_acts_json=0;

// Node stride = 424 bytes:
//   +0   first (8)
//   +8   count (8)
//   +16  parent_idx (8, -1 if root)
//   +24  rev_idx (8, -1 if fasten/root)
//   +32  active (8, 1 if driven/coupled or descendant)
//   +40  P_base (96)
//   +136 P_base_inv (96)
//   +232 fa_or_delta (96)
//   +328 fb_inv (96)
// Packed draw records (48 bytes each) followed by a parallel array of 96-byte rigid poses.
//   +0   count (8)
//   +8   mode (8: 0=static, 1=rotate, 2=translate)
//   +16  axis_f32[3] (12)
//   +28  pivot_f32[3] (12)
//   +40  cs_f32[2] (8)

fn puppy_f64_to_f32_bits(x) {
    let sign=(x>>63)&1;
    let exp=(x>>52)&2047;
    let mant=x&0xfffffffffffff;
    if !exp {return sign<<31;}
    if exp==2047 {
        let nan_bit=0;if mant {nan_bit=1;}
        return (sign<<31)|0x7f800000|nan_bit;
    }
    let e32=exp-1023+127;
    if e32>=255 {return (sign<<31)|0x7f800000;}
    if e32<=0 {
        if e32<-23 {return sign<<31;}
        let m=mant|0x10000000000000;
        let sh=29+(1-e32);
        let half=1<<(sh-1);
        let rem=m&((1<<sh)-1);
        let q=m>>sh;
        if rem>half || (rem==half && (q&1)) {q=q+1;}
        return (sign<<31)|q;
    }
    let q=mant>>29;
    let rem=mant&0x1fffffff;
    let half=0x10000000;
    if rem>half || (rem==half && (q&1)) {
        q=q+1;
        if q>=0x800000 {
            q=0;e32=e32+1;
            if e32>=255 {return (sign<<31)|0x7f800000;}
        }
    }
    return (sign<<31)|(e32<<23)|q;
}

fn puppy_put_f32(dst,x) {
    gui__put32(dst,puppy_f64_to_f32_bits(x));
    return 0;
}

fn puppy_cdrag_clear() {
    if puppy_cdrag_nodes && puppy_cdrag_pcount>0 {
        syscall(11,puppy_cdrag_nodes,puppy_cdrag_pcount*424,0,0,0,0);
    }
    if puppy_cdrag_topo && puppy_cdrag_pcount>0 {
        syscall(11,puppy_cdrag_topo,puppy_cdrag_pcount*8,0,0,0,0);
    }
    if puppy_cdrag_draw && puppy_cdrag_pcount>0 {
        syscall(11,puppy_cdrag_draw,puppy_cdrag_pcount*144,0,0,0,0);
    }
    if puppy_cdrag_rev_ids {puppy_drop(puppy_cdrag_rev_ids);puppy_cdrag_rev_ids=0;}
    if puppy_cdrag_mini_json {puppy_drop(puppy_cdrag_mini_json);puppy_cdrag_mini_json=0;}
    if puppy_cdrag_orig_acts_json {puppy_drop(puppy_cdrag_orig_acts_json);puppy_cdrag_orig_acts_json=0;}
    puppy_cdrag_nodes=0;puppy_cdrag_topo=0;puppy_cdrag_draw=0;
    puppy_cdrag_pcount=0;puppy_cdrag_rcount=0;puppy_cdrag_active=0;
    return 1;
}

fn puppy_cdrag_find_part_idx(parts_ids,pcount,id) {
    if !id || !m_len(id) {return -1;}
    let i=0;
    while i<pcount {
        if m_eq(cg_at(parts_ids,i),id) {return i;}
        i=i+1;
    }
    return -1;
}

fn puppy_cdrag_begin(project,data,parts,mate_id) {
    puppy_cdrag_clear();
    if !project || !data || !parts {return 0;}
    let pcount=cg_j_count(parts);
    if pcount<=0 {return 0;}

    // Validate unscaled instances before building the preview tree.
    let inst=pc_first(j_get(data,"instances"));
    while inst {
        let tr=j_get(inst,"transform");
        let sc=pc_pose_vector(j_get(tr,"scale"),1000000);
        if cg_abs(load64(sc)-1000000)>1 || cg_abs(load64(sc+8)-1000000)>1 || cg_abs(load64(sc+16)-1000000)>1 {
            return 0;
        }
        inst=load64(inst+24);
    }

    let mini=j_object();
    let mini_mates=j_array();
    let rev_ids_arr=j_array();
    let rev_id_list=cg_array();
    let mrow=pc_first(j_get(data,"mates"));
    while mrow {
        let mtype=j_string(mrow,"type");
        if m_eq(mtype,"revolute") {
            let rm=j_object();
            let mid=j_string(mrow,"id");
            cg_j_text(rm,"id",mid);
            cg_j_text(rm,"type","revolute");
            if j_get(mrow,"limits") {j_add(rm,"limits",j_parse(j_encode(j_get(mrow,"limits"))));}
            j_add(mini_mates,0,rm);
            j_add(rev_ids_arr,0,j_new(2,mid));
            cg_push(rev_id_list,mid);
        }else if m_eq(mtype,"prismatic") && j_get(mrow,"electricDrive") {
            // A commanded slide keeps its solved parent-relative transform
            // while a coupled hinge moves. Leave free slides to the solver.
            if !puppy_couplings_mate_is_coupled(data,mate_id) {return 0;}
        }else if !m_eq(mtype,"fasten") {
            return 0;
        }
        mrow=load64(mrow+24);
    }
    j_add(mini,"mates",mini_mates);
    let acts=j_get(data,"actuators");
    if acts {
        let acts_enc=j_encode(acts);
        j_add(mini,"actuators",j_parse(acts_enc));
        puppy_cdrag_orig_acts_json=puppy_snapshot(acts_enc);
    }else {
        j_add(mini,"actuators",j_array());
        puppy_cdrag_orig_acts_json=puppy_snapshot("[]");
    }
    let coups=j_get(data,"couplings");
    if coups {j_add(mini,"couplings",j_parse(j_encode(coups)));}
    else {j_add(mini,"couplings",j_array());}

    let base_rows=puppy_asm_poses_ro(project);
    if cg_error || !base_rows {cg_error=0;puppy_cdrag_clear();return 0;}

    let nodes=alloc(pcount*424);
    let topo=alloc(pcount*8);
    let draw=alloc(pcount*144);
    if nodes<=0 || topo<=0 || draw<=0 {
        if nodes>0 {syscall(11,nodes,pcount*424,0,0,0,0);}
        if topo>0 {syscall(11,topo,pcount*8,0,0,0,0);}
        if draw>0 {syscall(11,draw,pcount*144,0,0,0,0);}
        puppy_cdrag_clear();return 0;
    }
    gui__zero(nodes,pcount*424);
    gui__zero(topo,pcount*8);
    gui__zero(draw,pcount*144);

    let part_ids=cg_array();
    let p=pc_first(parts);let idx=0;
    while p && idx<pcount {
        let pid=j_string(p,"id");
        cg_push(part_ids,pid);
        let row=ca_find(base_rows,pid);
        if !row {
            syscall(11,nodes,pcount*424,0,0,0,0);
            syscall(11,topo,pcount*8,0,0,0,0);
            syscall(11,draw,pcount*144,0,0,0,0);
            puppy_cdrag_clear();return 0;
        }
        let nd=nodes+idx*424;
        let dr=draw+idx*48;
        let first=j_integer(p,"first");
        let count=j_integer(p,"count");
        store64(nd,first);store64(nd+8,count);
        store64(nd+16,-1);store64(nd+24,-1);store64(nd+32,0);
        let pbase=load64(row+24);
        m_copy(nd+40,pbase,96);
        m_copy(nd+136,ca_inverse(pbase),96);
        store64(dr,count);store64(dr+8,0);
        p=load64(p+24);idx=idx+1;
    }

    // Build mate edge list and BFS topological tree matching pc_solve_instances
    let visited=m_take(pcount*8);gui__zero(visited,pcount*8);
    let has_in=m_take(pcount*8);gui__zero(has_in,pcount*8);
    let fixed_flg=m_take(pcount*8);gui__zero(fixed_flg,pcount*8);
    let tcount=0;

    let mates=j_get(data,"mates");
    let mc=cg_j_count(mates);
    let edge_buf=m_take((mc+1)*40);
    let ei=0;
    mrow=pc_first(mates);
    while mrow && ei<mc {
        let a=j_get(mrow,"a");let b=j_get(mrow,"b");
        let ai=puppy_cdrag_find_part_idx(part_ids,pcount,j_string(a,"instanceId"));
        let bi=puppy_cdrag_find_part_idx(part_ids,pcount,j_string(b,"instanceId"));
        let is_rev=m_eq(j_string(mrow,"type"),"revolute");
        let ridx=-1;
        if is_rev {
            let mid=j_string(mrow,"id");
            let ri=0;while ri<cg_count(rev_id_list) && ridx<0 {if m_eq(cg_at(rev_id_list,ri),mid) {ridx=ri;}ri=ri+1;}
        }
        let eb=edge_buf+ei*40;
        store64(eb,ai);store64(eb+8,bi);store64(eb+16,ridx);store64(eb+24,mrow);store64(eb+32,0);
        if bi>=0 {store64(has_in+bi*8,1);}
        ei=ei+1;mrow=load64(mrow+24);
    }

    let i=0;
    while i<pcount {
        let ins=pc_find(j_get(data,"instances"),cg_at(part_ids,i));
        if ins && j_value(j_get(ins,"fixed")) {store64(fixed_flg+i*8,1);}
        i=i+1;
    }

    // Seed world-fastened, fixed, and world-revolute nodes
    let e=0;
    while e<ei {
        let eb=edge_buf+e*40;
        let ai=load64(eb);let bi=load64(eb+8);let ridx=load64(eb+16);let m=load64(eb+24);
        if ai<0 && bi>=0 && !load64(visited+bi*8) {
            store64(visited+bi*8,1);
            store64(topo+tcount*8,bi);tcount=tcount+1;
            let nd=nodes+bi*424;
            store64(nd+16,-1);store64(nd+24,ridx);
            if ridx>=0 {
                let fa=pc_pose_frame(pc_connector(data,j_get(m,"a")),"position");
                let fb_inv=ca_inverse(pc_pose_frame(pc_connector(data,j_get(m,"b")),"position"));
                m_copy(nd+232,fa,96);m_copy(nd+328,fb_inv,96);
            }
            store64(eb+32,1);
        }else if bi<0 && ai>=0 && ridx<0 && !load64(visited+ai*8) {
            store64(visited+ai*8,1);
            store64(topo+tcount*8,ai);tcount=tcount+1;
            store64(eb+32,1);
        }
        e=e+1;
    }

    i=0;
    while i<pcount {
        if !load64(visited+i*8) && (load64(fixed_flg+i*8) || !load64(has_in+i*8)) {
            store64(visited+i*8,1);
            store64(topo+tcount*8,i);tcount=tcount+1;
        }
        i=i+1;
    }

    let q=0;
    while tcount<pcount {
        if q>=tcount {
            let si=0;
            while si<pcount && load64(visited+si*8) {si=si+1;}
            if si<pcount {store64(visited+si*8,1);store64(topo+tcount*8,si);tcount=tcount+1;}
        }
        while q<tcount {
            let u=load64(topo+q*8);
            let nu=nodes+u*424;
            e=0;
            while e<ei {
                let eb=edge_buf+e*40;
                if !load64(eb+32) {
                    let ai=load64(eb);let bi=load64(eb+8);let ridx=load64(eb+16);let m=load64(eb+24);
                    if ai==u && bi>=0 && !load64(visited+bi*8) {
                        store64(visited+bi*8,1);store64(eb+32,1);
                        let nv=nodes+bi*424;
                        store64(nv+16,u);store64(nv+24,ridx);
                        if ridx>=0 {
                            let fa=pc_pose_frame(pc_connector(data,j_get(m,"a")),"position");
                            let fb_inv=ca_inverse(pc_pose_frame(pc_connector(data,j_get(m,"b")),"position"));
                            m_copy(nv+232,fa,96);m_copy(nv+328,fb_inv,96);
                        }else {
                            let d=ca_product(ca_inverse(nu+40),nv+40);
                            m_copy(nv+232,d,96);
                        }
                        store64(topo+tcount*8,bi);tcount=tcount+1;
                    }else if bi==u && ai>=0 && !load64(visited+ai*8) {
                        if ridx>=0 {
                            // Reversed revolute chain: fall back cleanly
                            syscall(11,nodes,pcount*424,0,0,0,0);
                            syscall(11,topo,pcount*8,0,0,0,0);
                            syscall(11,draw,pcount*144,0,0,0,0);
                            puppy_cdrag_clear();return 0;
                        }
                        store64(visited+ai*8,1);store64(eb+32,1);
                        let nv=nodes+ai*424;
                        store64(nv+16,u);store64(nv+24,-1);
                        let d=ca_product(ca_inverse(nu+40),nv+40);
                        m_copy(nv+232,d,96);
                        store64(topo+tcount*8,ai);tcount=tcount+1;
                    }
                }
                e=e+1;
            }
            q=q+1;
        }
    }

    // Mark active moving nodes in topological order
    let group=puppy_couplings_group(data,mate_id);
    let k=0;
    while k<pcount {
        let ni=load64(topo+k*8);
        let nd=nodes+ni*424;
        let par=load64(nd+16);
        let ridx=load64(nd+24);
        let act=0;
        if par>=0 && load64(nodes+par*424+32) {act=1;}
        if !act && ridx>=0 {
            let rmid=cg_at(rev_id_list,ridx);
            if puppy_couplings_in_group(group,rmid) {act=1;}
        }
        store64(nd+32,act);
        k=k+1;
    }

    puppy_cdrag_nodes=nodes;
    puppy_cdrag_topo=topo;
    puppy_cdrag_draw=draw;
    puppy_cdrag_pcount=pcount;
    puppy_cdrag_rcount=cg_count(rev_id_list);
    puppy_cdrag_rev_ids=puppy_snapshot(j_encode(rev_ids_arr));
    puppy_cdrag_mini_json=puppy_snapshot(j_encode(mini));
    puppy_cdrag_active=1;
    return 1;
}

fn puppy_cdrag_eval_mini(mate_id,angle_nm) {
    if !puppy_cdrag_active || !puppy_cdrag_mini_json || !mate_id || !m_len(mate_id) {return 0;}
    let mini=j_parse(puppy_cdrag_mini_json+24);
    let mate=pc_find(j_get(mini,"mates"),mate_id);
    if !mate {return 0;}
    if angle_nm<-500000000 {angle_nm=-500000000;}
    if angle_nm>500000000 {angle_nm=500000000;}
    let lim=j_get(mate,"limits");
    if lim && j_kind(lim)==3 {
        let p0=pc_first(lim);let p1=0;if p0 {p1=load64(p0+24);}
        if p0 && p1 {
            let lo=cg_number(p0);let hi=cg_number(p1);
            if !cg_error {
                if hi<lo {let tmp=lo;lo=hi;hi=tmp;}
                if angle_nm<lo {angle_nm=lo;}
                if angle_nm>hi {angle_nm=hi;}
            }else {cg_error=0;}
        }
    }
    puppy_couplings_set_deg_nm(mini,mate_id,angle_nm);
    if puppy_couplings_mate_is_coupled(mini,mate_id) {
        if !puppy_couplings_solve_data(mini,mate_id) {return 0;}
        let got_nm=puppy_couplings_get_deg_nm(mini,mate_id);
        let diff_nm=got_nm-angle_nm;if diff_nm<0 {diff_nm=-diff_nm;}
        if diff_nm>1500000 {return 0;}
        if puppy_cdrag_orig_acts_json {
            let orig_acts=j_parse(puppy_cdrag_orig_acts_json+24);
            let orig_act=pc_first(orig_acts);
            while orig_act {
                let amid=j_string(orig_act,"mateId");
                if m_len(amid) && !m_eq(amid,mate_id) {
                    let rng=j_get(orig_act,"commandRange");
                    if rng && (j_get(rng,"minDeg") || j_get(rng,"maxDeg")) {
                        let rlo=-180000000;let rhi=180000000;
                        if j_get(rng,"minDeg") {rlo=cg_number(j_get(rng,"minDeg"));if cg_error {cg_error=0;rlo=-180000000;}}
                        if j_get(rng,"maxDeg") {rhi=cg_number(j_get(rng,"maxDeg"));if cg_error {cg_error=0;rhi=180000000;}}
                        let orig_v=0;if j_get(orig_act,"homeDeg") {orig_v=cg_number(j_get(orig_act,"homeDeg"));if cg_error {cg_error=0;orig_v=0;}}
                        let new_v=puppy_couplings_get_deg_nm(mini,amid);
                        if (new_v<rlo-50000 && new_v<orig_v) || (new_v>rhi+50000 && new_v>orig_v) {return 0;}
                    }
                }
                orig_act=load64(orig_act+24);
            }
        }
    }
    return mini;
}

fn puppy_cdrag_fill_draw_entry(dr,d) {
    let fzero=f64_from_i64(0);
    let fone=f64_from_i64(1);
    let ftwo=f64_from_i64(2);
    let fhalf=f64_div(fone,ftwo);
    let f1e6=f64_from_i64(1000000);
    let f1e9=f64_from_i64(1000000000);

    let r00=f64_div(f64_from_i64(load64(d)),f1e6);
    let r01=f64_div(f64_from_i64(load64(d+8)),f1e6);
    let r02=f64_div(f64_from_i64(load64(d+16)),f1e6);
    let r10=f64_div(f64_from_i64(load64(d+24)),f1e6);
    let r11=f64_div(f64_from_i64(load64(d+32)),f1e6);
    let r12=f64_div(f64_from_i64(load64(d+40)),f1e6);
    let r20=f64_div(f64_from_i64(load64(d+48)),f1e6);
    let r21=f64_div(f64_from_i64(load64(d+56)),f1e6);
    let r22=f64_div(f64_from_i64(load64(d+64)),f1e6);

    let tx_m=f64_div(f64_from_i64(load64(d+72)),f1e9);
    let ty_m=f64_div(f64_from_i64(load64(d+80)),f1e9);
    let tz_m=f64_div(f64_from_i64(load64(d+88)),f1e9);

    let tr=f64_add(r00,f64_add(r11,r22));
    let cth=f64_mul(f64_sub(tr,fone),fhalf);
    let fneg1=f64_from_i64(-1);
    if f64_lt(fone,cth) {cth=fone;}
    if f64_lt(cth,fneg1) {cth=fneg1;}

    let sx=f64_sub(r21,r12);
    let sy=f64_sub(r02,r20);
    let sz=f64_sub(r10,r01);
    let snorm=f64_sqrt(f64_add(f64_mul(sx,sx),f64_add(f64_mul(sy,sy),f64_mul(sz,sz))));
    let eps_sn=f64_div(fone,f64_from_i64(10000));
    let eps_tr=f64_div(fone,f64_from_i64(1000000));

    if f64_lt(snorm,eps_sn) && !f64_lt(cth,fzero) {
        let t2=f64_add(f64_mul(tx_m,tx_m),f64_add(f64_mul(ty_m,ty_m),f64_mul(tz_m,tz_m)));
        if f64_lt(t2,f64_mul(eps_tr,eps_tr)) {
            store64(dr+8,0);
            return 1;
        }
        store64(dr+8,2);
        puppy_put_f32(dr+28,tx_m);
        puppy_put_f32(dr+32,ty_m);
        puppy_put_f32(dr+36,tz_m);
        return 1;
    }

    let ax=fzero;let ay=fzero;let az=fzero;let sth=fzero;let kfac=fzero;
    if f64_lt(snorm,eps_sn) {
        // Near 180-degree rotation (cth < 0): extract axis from largest column of R + I
        let m0=f64_add(r00,fone);
        let m1=f64_add(r11,fone);
        let m2=f64_add(r22,fone);
        let vx=fzero;let vy=fzero;let vz=fzero;
        if !f64_lt(m0,m1) && !f64_lt(m0,m2) {
            vx=m0;vy=r10;vz=r20;
        }else if !f64_lt(m1,m2) {
            vx=r01;vy=m1;vz=r21;
        }else {
            vx=r02;vy=r12;vz=m2;
        }
        let vn=f64_sqrt(f64_add(f64_mul(vx,vx),f64_add(f64_mul(vy,vy),f64_mul(vz,vz))));
        if !f64_lt(eps_tr,vn) {store64(dr+8,0);return 1;}
        ax=f64_div(vx,vn);ay=f64_div(vy,vn);az=f64_div(vz,vn);
        cth=fneg1;sth=fzero;kfac=fzero;
    }else {
        ax=f64_div(sx,snorm);
        ay=f64_div(sy,snorm);
        az=f64_div(sz,snorm);
        sth=f64_mul(snorm,fhalf);
        if f64_lt(fone,sth) {sth=fone;}
        let c2=f64_sub(fone,f64_mul(sth,sth));
        if f64_lt(c2,fzero) {c2=fzero;}
        let cth_mag=f64_sqrt(c2);
        if !f64_lt(cth,fzero) {
            cth=cth_mag;
            kfac=f64_div(f64_add(fone,cth),f64_mul(ftwo,sth));
        }else {
            cth=f64_sub(fzero,cth_mag);
            kfac=f64_div(sth,f64_mul(ftwo,f64_sub(fone,cth)));
        }
    }

    let t_par=f64_add(f64_mul(tx_m,ax),f64_add(f64_mul(ty_m,ay),f64_mul(tz_m,az)));
    let abs_tpar=t_par;if f64_lt(abs_tpar,fzero) {abs_tpar=f64_sub(fzero,abs_tpar);}
    let max_screw_m=f64_div(f64_from_i64(5),f64_from_i64(100000));
    if f64_lt(max_screw_m,abs_tpar) {return 0;}

    let tpx=f64_sub(tx_m,f64_mul(t_par,ax));
    let tpy=f64_sub(ty_m,f64_mul(t_par,ay));
    let tpz=f64_sub(tz_m,f64_mul(t_par,az));

    let cx=f64_sub(f64_mul(ay,tpz),f64_mul(az,tpy));
    let cy=f64_sub(f64_mul(az,tpx),f64_mul(ax,tpz));
    let cz=f64_sub(f64_mul(ax,tpy),f64_mul(ay,tpx));

    let px=f64_add(f64_mul(fhalf,tpx),f64_mul(kfac,cx));
    let py=f64_add(f64_mul(fhalf,tpy),f64_mul(kfac,cy));
    let pz=f64_add(f64_mul(fhalf,tpz),f64_mul(kfac,cz));

    store64(dr+8,1);
    puppy_put_f32(dr+16,ax);puppy_put_f32(dr+20,ay);puppy_put_f32(dr+24,az);
    puppy_put_f32(dr+28,px);puppy_put_f32(dr+32,py);puppy_put_f32(dr+36,pz);
    puppy_put_f32(dr+40,cth);puppy_put_f32(dr+44,sth);
    return 1;
}

fn puppy_cdrag_compute_poses(mini,poses,write_draw) {
    if !puppy_cdrag_active || !puppy_cdrag_nodes || !puppy_cdrag_draw || !mini {return 0;}
    let pcount=puppy_cdrag_pcount;
    let rev_angles=m_take((puppy_cdrag_rcount+1)*8);
    if puppy_cdrag_rev_ids {
        let rarr=j_parse(puppy_cdrag_rev_ids+24);
        let rp=pc_first(rarr);let ri=0;
        while rp && ri<puppy_cdrag_rcount {
            store64(rev_angles+ri*8,puppy_couplings_get_deg_nm(mini,j_value(rp)));
            rp=load64(rp+24);ri=ri+1;
        }
    }

    let k=0;
    while k<pcount {
        let ni=load64(puppy_cdrag_topo+k*8);
        let nd=puppy_cdrag_nodes+ni*424;
        let dr=puppy_cdrag_draw+ni*48;
        if !load64(nd+32) {
            m_copy(poses+ni*96,nd+40,96);
            if write_draw {store64(dr+8,0);}
        }else {
            let par=load64(nd+16);
            let ridx=load64(nd+24);
            let pnew=0;
            if ridx>=0 {
                let ang_rad=pc_radians(load64(rev_angles+ridx*8));
                let rot=ca_identity();
                let c=pc_sincos_component(f64_cos(ang_rad));
                let s=pc_sincos_component(f64_sin(ang_rad));
                store64(rot,c);store64(rot+8,-s);store64(rot+24,s);store64(rot+32,c);
                let rel=ca_product(nd+232,ca_product(rot,nd+328));
                if par>=0 {pnew=ca_product(poses+par*96,rel);}
                else {pnew=rel;}
            }else {
                if par>=0 {pnew=ca_product(poses+par*96,nd+232);}
                else {pnew=nd+40;}
            }
            m_copy(poses+ni*96,pnew,96);
            if write_draw {
                let d=ca_product(pnew,nd+136);
                m_copy(puppy_cdrag_draw+pcount*48+ni*96,d,96);
                if !puppy_cdrag_fill_draw_entry(dr,d) {return 0;}
            }
        }
        k=k+1;
    }
    return 1;
}

fn puppy_cdrag_cables_excess_poses(poses,out_blocker_ptr,out_pose_buf_ptr,out_pose_n_ptr,out_frame_obs_ptr) {
    if !puppy_cables_count || !puppy_cdrag_active || !poses {return 0;}
    let proj=puppy_project_ro();
    let n_ptr=m_take(8);
    let pose_buf=puppy_cables_build_catalog_poses(proj,poses,puppy_cdrag_pcount,n_ptr);
    if !pose_buf {return 0;}
    let n=load64(n_ptr);
    let item=cad_project_item(proj);
    let instances=0;if item {instances=j_get(j_get(item,"data"),"instances");}
    let frame_obs=puppy_cables_prep_frame_obs(instances,pose_buf,n,0);
    if out_pose_buf_ptr {store64(out_pose_buf_ptr,pose_buf);}
    if out_pose_n_ptr {store64(out_pose_n_ptr,n);}
    if out_frame_obs_ptr {store64(out_frame_obs_ptr,frame_obs);}
    return puppy_cables_max_excess_ex(proj,pose_buf,n,frame_obs,out_blocker_ptr,0,0,0,0);
}

fn puppy_cdrag_apply_gpu_with_poses(mini,poses,pose_buf,pose_n,frame_obs) {
    if !puppy_cdrag_active || !puppy_cdrag_nodes || !puppy_cdrag_draw || !mini {return 0;}
    if !poses {
        poses=m_take(puppy_cdrag_pcount*96);
        if !puppy_cdrag_compute_poses(mini,poses,1) {return 0;}
    }
    if puppy_cables_count && pose_buf {
        puppy_cables_rebuild_ex(puppy_project_ro(),pose_buf,pose_n,frame_obs);
    }else if puppy_cables_count {
        puppy_cables_upload_catalog_poses(puppy_project_ro(),poses,puppy_cdrag_pcount);
    }
    return 1;
}

fn puppy_cdrag_cables_excess(mini,out_blocker_ptr) {
    if !puppy_cables_count || !puppy_cdrag_active || !mini {return 0;}
    let poses=m_take(puppy_cdrag_pcount*96);
    if !puppy_cdrag_compute_poses(mini,poses,0) {return 0;}
    return puppy_cables_excess_catalog_poses(puppy_project_ro(),poses,puppy_cdrag_pcount,out_blocker_ptr);
}

fn puppy_cdrag_update_gpu(mini) {
    if !puppy_cdrag_active || !puppy_cdrag_nodes || !puppy_cdrag_draw || !mini {return 0;}
    let pcount=puppy_cdrag_pcount;
    let poses=m_take(pcount*96);
    if !puppy_cdrag_compute_poses(mini,poses,1) {return 0;}
    puppy_cables_upload_catalog_poses(puppy_project_ro(),poses,pcount);
    return 1;
}

fn puppy_cdrag_draw_occurrences(moving_uniform) {
    let u_axis=render_uniform(puppy_material,0,"axis");
    let u_pivot=render_uniform(puppy_material,0,"pivot");
    let u_cs=render_uniform(puppy_material,0,"cs");
    let vis_start=puppy_visible_first;
    let vis_end=vis_start+puppy_visible_count;
    let at=0;let i=0;
    while i<puppy_cdrag_pcount {
        let dr=puppy_cdrag_draw+i*48;
        let count=load64(dr);
        let mode=load64(dr+8);
        if mode==0 {
            let run_start=at;
            let run_count=0;
            while i<puppy_cdrag_pcount && load64(puppy_cdrag_draw+i*48+8)==0 {
                let c2=load64(puppy_cdrag_draw+i*48);
                run_count=run_count+c2;
                at=at+c2;
                i=i+1;
            }
            let d0=puppy_limit(run_start,vis_start,vis_end);
            let d1=puppy_limit(run_start+run_count,vis_start,vis_end);
            if d1>d0 {
                render_studio_set_motion(puppy_material,0,0,0,0);
                if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,d0,d1-d0) {return 0;}
            }
        }else {
            let d0=puppy_limit(at,vis_start,vis_end);
            let d1=puppy_limit(at+count,vis_start,vis_end);
            if d1>d0 {
                if mode==1 {
                    render_studio_set_motion(puppy_material,mode,dr+16,dr+28,dr+40);
                }else {
                    render_studio_set_motion(puppy_material,mode,0,dr+28,0);
                }
                if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,d0,d1-d0) {return 0;}
            }
            at=at+count;
            i=i+1;
        }
    }
    render_studio_set_motion(puppy_material,0,0,0,0);
    render_studio_flush(puppy_material);
    return 1;
}
