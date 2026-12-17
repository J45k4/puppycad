// Native mechanical joint couplings: gear ratios and closed-loop 4-bar linkages.
// Solved automatically on drive_mate, servo drag, Value Editor edits, animations,
// and MRC sweeps so a single actuator drives coupled mechanisms in real time.
import "cad/studio/pcad-circuit-math.flex";

fn puppy_couplings_f64_from_nm(nm) {
    return f64_div(f64_from_i64(nm),f64_from_i64(1000000));
}

fn puppy_couplings_nm_from_f64(val) {
    return f64_to_i64_round(f64_mul(val,f64_from_i64(1000000)));
}

fn puppy_couplings_json_f64(node,def_val) {
    if !node {return def_val;}
    let nm=cg_number(node);
    if cg_error {cg_error=0;return def_val;}
    return puppy_couplings_f64_from_nm(nm);
}

// A gear coefficient is dimensionless. Decoding it as a CAD length would
// reject derived ratios with more than six decimal places, silently replacing
// them with 1. Convert to fixed-point only after evaluating the driven angle.
fn puppy_couplings_gear_value(node,def_val) {
    if !node {return def_val;}
    let value=psc_number(node);
    if !f64_is_finite(value) || f64_gt(f64_magnitude(value),f64_from_i64(5000)) {
        return cg_fail("Gear ratio and offset must be finite numbers within +/-5000");
    }
    return value;
}

fn puppy_couplings_wrap180_f64(deg) {
    let f180=f64_from_i64(180);
    let f360=f64_from_i64(360);
    let n180=f64_from_i64(-180);
    let k=0;
    while k<8 && f64_lt(f180,deg) {deg=f64_sub(deg,f360);k=k+1;}
    k=0;
    while k<8 && !f64_lt(n180,deg) {deg=f64_add(deg,f360);k=k+1;}
    return deg;
}

fn puppy_couplings_get_deg_nm(data,mate_id) {
    let servo=pc_mate_servo(data,mate_id);
    if !servo || !j_get(servo,"homeDeg") {return 0;}
    let v=cg_number(j_get(servo,"homeDeg"));
    if cg_error {cg_error=0;return 0;}
    return v;
}

fn puppy_couplings_exceeds_limits(data,mate_id,val_nm) {
    let mate=pc_find(j_get(data,"mates"),mate_id);
    if !mate {return 0;}
    let lim=j_get(mate,"limits");
    if lim && j_kind(lim)==3 {
        let p0=pc_first(lim);
        let p1=0;if p0 {p1=load64(p0+24);}
        if p0 && p1 {
            let lo=cg_number(p0);let hi=cg_number(p1);
            if !cg_error {
                if hi<lo {let tmp=lo;lo=hi;hi=tmp;}
                if val_nm<lo-50000 || val_nm>hi+50000 {return 1;}
            }else {cg_error=0;}
        }
    }
    return 0;
}

fn puppy_couplings_set_deg_nm(data,mate_id,val_nm) {
    let mate=pc_find(j_get(data,"mates"),mate_id);
    if !mate {return 0;}
    let lim=j_get(mate,"limits");
    if lim && j_kind(lim)==3 {
        let p0=pc_first(lim);
        let p1=0;if p0 {p1=load64(p0+24);}
        if p0 && p1 {
            let lo=cg_number(p0);let hi=cg_number(p1);
            if !cg_error {
                if hi<lo {let tmp=lo;lo=hi;hi=tmp;}
                if val_nm<lo {val_nm=lo;}
                if val_nm>hi {val_nm=hi;}
            }else {cg_error=0;}
        }
    }
    let servo=pc_mate_servo(data,mate_id);
    if !servo {
        let drivers=j_get(data,"actuators");
        if !drivers {drivers=j_array();j_add(data,"actuators",drivers);}
        servo=j_object();
        cg_j_text(servo,"id",m_cat("servo-",m_int(pc_free_index(drivers,"servo-"))));
        cg_j_text(servo,"type","servo");
        cg_j_text(servo,"mateId",mate_id);
        j_add(servo,"exclude_from_bom",j_new(5,1));
        j_add(drivers,0,servo);
    }
    cg_j_set(servo,"homeDeg",cg_json_number(val_nm));
    let rng=j_get(servo,"commandRange");
    if !rng {rng=j_object();j_add(servo,"commandRange",rng);}
    let rlo=-180000000;let rhi=180000000;
    if j_get(rng,"minDeg") {rlo=cg_number(j_get(rng,"minDeg"));if cg_error {cg_error=0;rlo=-180000000;}}
    if j_get(rng,"maxDeg") {rhi=cg_number(j_get(rng,"maxDeg"));if cg_error {cg_error=0;rhi=180000000;}}
    if val_nm<rlo {rlo=val_nm;}
    if val_nm>rhi {rhi=val_nm;}
    cg_j_set(rng,"minDeg",cg_json_number(rlo));
    cg_j_set(rng,"maxDeg",cg_json_number(rhi));
    return 1;
}

fn puppy_couplings_read_vec2(arr,out_ax,out_ay) {
    if !arr || j_kind(arr)!=3 {return 0;}
    let p0=pc_first(arr);let p1=0;if p0 {p1=load64(p0+24);}
    if !p0 || !p1 {return 0;}
    store64(out_ax,puppy_couplings_json_f64(p0,f64_from_i64(0)));
    store64(out_ay,puppy_couplings_json_f64(p1,f64_from_i64(0)));
    return 1;
}

fn puppy_couplings_mate_is_coupled(data,mate_id) {
    if !data || !mate_id || !m_len(mate_id) {return 0;}
    let cp=pc_first(j_get(data,"couplings"));
    while cp {
        let ctype=j_string(cp,"type");
        if m_eq(ctype,"gear") {
            if m_eq(j_string(cp,"masterMateId"),mate_id) || m_eq(j_string(cp,"slaveMateId"),mate_id) {return 1;}
        }else if m_eq(ctype,"four_bar") {
            if m_eq(j_string(cp,"inputMateId"),mate_id) || m_eq(j_string(cp,"couplerMateId"),mate_id) || m_eq(j_string(cp,"outputMateId"),mate_id) {return 1;}
        }
        cp=load64(cp+24);
    }
    return 0;
}

fn puppy_couplings_coupler_driver(data,mate_id) {
    if !data || !mate_id || !m_len(mate_id) {return "";}
    let cp=pc_first(j_get(data,"couplings"));
    while cp {
        if m_eq(j_string(cp,"type"),"four_bar") && m_eq(j_string(cp,"couplerMateId"),mate_id) {
            return j_string(cp,"inputMateId");
        }
        cp=load64(cp+24);
    }
    return "";
}

fn puppy_couplings_in_group(group,mate_id) {
    if !group || !mate_id || !m_len(mate_id) {return 0;}
    let n=cg_count(group);let i=0;
    while i<n {
        if m_eq(cg_at(group,i),mate_id) {return 1;}
        i=i+1;
    }
    return 0;
}

fn puppy_couplings_group_add(group,mate_id) {
    if !group || !mate_id || !m_len(mate_id) {return 0;}
    if puppy_couplings_in_group(group,mate_id) {return 0;}
    cg_push(group,mate_id);
    return 1;
}

fn puppy_couplings_group(data,seed_mate_id) {
    let group=cg_array();
    if !seed_mate_id || !m_len(seed_mate_id) {return group;}
    cg_push(group,seed_mate_id);
    let coups=0;if data {coups=j_get(data,"couplings");}
    if !coups || !pc_first(coups) {return group;}
    let changed=1;
    while changed {
        changed=0;
        let cp=pc_first(coups);
        while cp {
            let ctype=j_string(cp,"type");
            if m_eq(ctype,"gear") {
                let mid=j_string(cp,"masterMateId");
                let sid=j_string(cp,"slaveMateId");
                if puppy_couplings_in_group(group,mid) || puppy_couplings_in_group(group,sid) {
                    if puppy_couplings_group_add(group,mid) {changed=1;}
                    if puppy_couplings_group_add(group,sid) {changed=1;}
                }
            }else if m_eq(ctype,"four_bar") {
                let in_id=j_string(cp,"inputMateId");
                let coup_id=j_string(cp,"couplerMateId");
                let out_id=j_string(cp,"outputMateId");
                if puppy_couplings_in_group(group,in_id) || puppy_couplings_in_group(group,coup_id) || puppy_couplings_in_group(group,out_id) {
                    if puppy_couplings_group_add(group,in_id) {changed=1;}
                    if puppy_couplings_group_add(group,coup_id) {changed=1;}
                    if puppy_couplings_group_add(group,out_id) {changed=1;}
                }
            }
            cp=load64(cp+24);
        }
    }
    return group;
}

fn puppy_couplings_cp_in_group(cp,group) {
    if !group {return 1;}
    let ctype=j_string(cp,"type");
    if m_eq(ctype,"gear") {
        if puppy_couplings_in_group(group,j_string(cp,"masterMateId")) || puppy_couplings_in_group(group,j_string(cp,"slaveMateId")) {return 1;}
    }else if m_eq(ctype,"four_bar") {
        if puppy_couplings_in_group(group,j_string(cp,"inputMateId")) || puppy_couplings_in_group(group,j_string(cp,"couplerMateId")) || puppy_couplings_in_group(group,j_string(cp,"outputMateId")) {return 1;}
    }
    return 0;
}

fn puppy_couplings_solve_four_bar_one(data,cp,reverse) {
    let in_id=j_string(cp,"inputMateId");
    let coup_id=j_string(cp,"couplerMateId");
    let out_id=j_string(cp,"outputMateId");
    if !m_len(in_id) || !m_len(out_id) {return 0;}

    let pt=m_take(32);
    if !puppy_couplings_read_vec2(j_get(cp,"groundA"),pt,pt+8) {return 0;}
    if !puppy_couplings_read_vec2(j_get(cp,"groundB"),pt+16,pt+24) {return 0;}
    let ax=load64(pt);let ay=load64(pt+8);
    let bx=load64(pt+16);let by=load64(pt+24);

    let fzero=f64_from_i64(0);
    let r_in=puppy_couplings_json_f64(j_get(cp,"rInput"),fzero);
    let r_coup=puppy_couplings_json_f64(j_get(cp,"rCoupler"),fzero);
    let r_out=puppy_couplings_json_f64(j_get(cp,"rOutput"),fzero);
    if !f64_lt(fzero,r_in) || !f64_lt(fzero,r_coup) || !f64_lt(fzero,r_out) {return 0;}

    let in0=puppy_couplings_json_f64(j_get(cp,"inputZeroDeg"),fzero);
    let out0=puppy_couplings_json_f64(j_get(cp,"outputZeroDeg"),fzero);
    let coup0=puppy_couplings_json_f64(j_get(cp,"couplerZeroDeg"),fzero);
    let br=f64_from_i64(1);
    if j_get(cp,"branch") && j_integer(cp,"branch")<0 {br=f64_from_i64(-1);}
    let rel=1;
    if j_get(cp,"couplerRelativeToInput") && !j_value(j_get(cp,"couplerRelativeToInput")) {rel=0;}

    let pi=0x400921fb54442d18;
    let deg2rad=f64_div(pi,f64_from_i64(180));
    let rad2deg=f64_div(f64_from_i64(180),pi);
    let f2=f64_from_i64(2);
    let eps=f64_div(f64_from_i64(1),f64_from_i64(1000000));
    let neg_tol=f64_div(f64_from_i64(-1),f64_from_i64(100));

    let px=fzero;let py=fzero;let qx=fzero;let qy=fzero;let alpha_deg=fzero;
    if !reverse {
        alpha_deg=puppy_couplings_f64_from_nm(puppy_couplings_get_deg_nm(data,in_id));
        let ti=f64_mul(f64_add(in0,alpha_deg),deg2rad);
        px=f64_add(ax,f64_mul(r_in,f64_cos(ti)));
        py=f64_add(ay,f64_mul(r_in,f64_sin(ti)));
        let dx=f64_sub(bx,px);let dy=f64_sub(by,py);
        let d2=f64_add(f64_mul(dx,dx),f64_mul(dy,dy));
        let d=f64_sqrt(d2);
        if !f64_lt(eps,d) {return 0;}
        let ad=f64_div(f64_add(f64_sub(f64_mul(r_coup,r_coup),f64_mul(r_out,r_out)),d2),f64_mul(f2,d));
        let disc=f64_sub(f64_mul(r_coup,r_coup),f64_mul(ad,ad));
        if f64_lt(disc,neg_tol) {return 0;}
        let h=fzero;if f64_lt(fzero,disc) {h=f64_sqrt(disc);}
        let mx=f64_add(px,f64_div(f64_mul(ad,dx),d));
        let my=f64_add(py,f64_div(f64_mul(ad,dy),d));
        qx=f64_add(mx,f64_div(f64_mul(br,f64_mul(f64_sub(fzero,dy),h)),d));
        qy=f64_add(my,f64_div(f64_mul(br,f64_mul(dx,h)),d));
        let out_deg=puppy_couplings_wrap180_f64(f64_sub(f64_mul(f64_atan2(f64_sub(qy,by),f64_sub(qx,bx)),rad2deg),out0));
        let out_nm=puppy_couplings_nm_from_f64(out_deg);
        if puppy_couplings_exceeds_limits(data,out_id,out_nm) {return 0;}
        puppy_couplings_set_deg_nm(data,out_id,out_nm);
    }else {
        let beta_deg=puppy_couplings_f64_from_nm(puppy_couplings_get_deg_nm(data,out_id));
        let to=f64_mul(f64_add(out0,beta_deg),deg2rad);
        qx=f64_add(bx,f64_mul(r_out,f64_cos(to)));
        qy=f64_add(by,f64_mul(r_out,f64_sin(to)));
        let dx=f64_sub(ax,qx);let dy=f64_sub(ay,qy);
        let d2=f64_add(f64_mul(dx,dx),f64_mul(dy,dy));
        let d=f64_sqrt(d2);
        if !f64_lt(eps,d) {return 0;}
        let ad=f64_div(f64_add(f64_sub(f64_mul(r_coup,r_coup),f64_mul(r_in,r_in)),d2),f64_mul(f2,d));
        let disc=f64_sub(f64_mul(r_coup,r_coup),f64_mul(ad,ad));
        if f64_lt(disc,neg_tol) {return 0;}
        let h=fzero;if f64_lt(fzero,disc) {h=f64_sqrt(disc);}
        let mx=f64_add(qx,f64_div(f64_mul(ad,dx),d));
        let my=f64_add(qy,f64_div(f64_mul(ad,dy),d));
        let rbr=f64_sub(fzero,br);
        px=f64_add(mx,f64_div(f64_mul(rbr,f64_mul(f64_sub(fzero,dy),h)),d));
        py=f64_add(my,f64_div(f64_mul(rbr,f64_mul(dx,h)),d));
        alpha_deg=puppy_couplings_wrap180_f64(f64_sub(f64_mul(f64_atan2(f64_sub(py,ay),f64_sub(px,ax)),rad2deg),in0));
        let in_nm=puppy_couplings_nm_from_f64(alpha_deg);
        if puppy_couplings_exceeds_limits(data,in_id,in_nm) {return 0;}
        puppy_couplings_set_deg_nm(data,in_id,in_nm);
    }

    if m_len(coup_id) {
        let coup_w=f64_sub(f64_mul(f64_atan2(f64_sub(qy,py),f64_sub(qx,px)),rad2deg),coup0);
        if rel {coup_w=f64_sub(coup_w,alpha_deg);}
        let coup_deg=puppy_couplings_wrap180_f64(coup_w);
        let coup_nm=puppy_couplings_nm_from_f64(coup_deg);
        if puppy_couplings_exceeds_limits(data,coup_id,coup_nm) {return 0;}
        puppy_couplings_set_deg_nm(data,coup_id,coup_nm);
    }
    return 1;
}

fn puppy_couplings_solve_data(data,driven_mate_id) {
    if !data {return 1;}
    let coups=j_get(data,"couplings");
    if !coups || !pc_first(coups) {return 1;}
    let fzero=f64_from_i64(0);
    let fone=f64_from_i64(1);
    let eps=f64_div(fone,f64_from_i64(1000000));

    // Optional reverse pass when user directly drives a slave/output mate
    if driven_mate_id && m_len(driven_mate_id) {
        let target_id=driven_mate_id;
        let rpass=0;
        while rpass<2 && m_len(target_id) {
            let next_target="";
            let cp=pc_first(coups);
            while cp && !m_len(next_target) {
                let ctype=j_string(cp,"type");
                if m_eq(ctype,"gear") && m_eq(j_string(cp,"slaveMateId"),target_id) {
                    let ratio=puppy_couplings_gear_value(j_get(cp,"ratio"),fone);
                    if cg_error {return 0;}
                    let ar=ratio;if f64_lt(ar,fzero) {ar=f64_sub(fzero,ar);}
                    if f64_lt(eps,ar) {
                        let off=puppy_couplings_gear_value(j_get(cp,"offsetDeg"),fzero);
                        if cg_error {return 0;}
                        let sv=puppy_couplings_f64_from_nm(puppy_couplings_get_deg_nm(data,target_id));
                        let mv=f64_div(f64_sub(sv,off),ratio);
                        let mid=j_string(cp,"masterMateId");
                        let mv_nm=puppy_couplings_nm_from_f64(mv);
                        if puppy_couplings_exceeds_limits(data,mid,mv_nm) {return 0;}
                        puppy_couplings_set_deg_nm(data,mid,mv_nm);
                        next_target=mid;
                    }
                }else if m_eq(ctype,"four_bar") && m_eq(j_string(cp,"outputMateId"),target_id) {
                    if !puppy_couplings_solve_four_bar_one(data,cp,1) {return 0;}
                    next_target=j_string(cp,"inputMateId");
                }
                cp=load64(cp+24);
            }
            target_id=next_target;
            rpass=rpass+1;
        }
    }

    let group=0;
    if driven_mate_id && m_len(driven_mate_id) {
        group=puppy_couplings_group(data,driven_mate_id);
    }

    // Forward pass (2 iterations for chained couplings)
    let pass=0;
    while pass<2 {
        let cp=pc_first(coups);
        while cp {
            if puppy_couplings_cp_in_group(cp,group) {
                let ctype=j_string(cp,"type");
                if m_eq(ctype,"gear") {
                    let mid=j_string(cp,"masterMateId");
                    let sid=j_string(cp,"slaveMateId");
                    if m_len(mid) && m_len(sid) {
                        let ratio=puppy_couplings_gear_value(j_get(cp,"ratio"),fone);
                        let off=puppy_couplings_gear_value(j_get(cp,"offsetDeg"),fzero);
                        if cg_error {return 0;}
                        let mv=puppy_couplings_f64_from_nm(puppy_couplings_get_deg_nm(data,mid));
                        let sv=f64_add(f64_mul(ratio,mv),off);
                        let sv_nm=puppy_couplings_nm_from_f64(sv);
                        if puppy_couplings_exceeds_limits(data,sid,sv_nm) {return 0;}
                        puppy_couplings_set_deg_nm(data,sid,sv_nm);
                    }
                }else if m_eq(ctype,"four_bar") {
                    if !puppy_couplings_solve_four_bar_one(data,cp,0) {return 0;}
                }
            }
            cp=load64(cp+24);
        }
        pass=pass+1;
    }
    return 1;
}

fn puppy_couplings_eval_drag(project,mate_id,angle_nm) {
    if !project || !mate_id || !m_len(mate_id) {return 0;}
    let orig_item=cad_project_item(project);
    if !orig_item || !m_eq(j_string(orig_item,"type"),"assembly") {return 0;}
    let orig_data=j_get(orig_item,"data");
    let updated=j_parse(j_encode(project));
    let item=cad_project_item(updated);
    let data=j_get(item,"data");
    let mate=pc_find(j_get(data,"mates"),mate_id);
    if !mate || !m_eq(j_string(mate,"type"),"revolute") {return 0;}
    if angle_nm<-500000000 {angle_nm=-500000000;}
    if angle_nm>500000000 {angle_nm=500000000;}
    let lim=j_get(mate,"limits");
    if lim && j_kind(lim)==3 {
        let p0=pc_first(lim);
        let p1=0;if p0 {p1=load64(p0+24);}
        if p0 && p1 {
            let lo=cg_number(p0);let hi=cg_number(p1);
            if !cg_error {
                if hi<lo {let tmp=lo;lo=hi;hi=tmp;}
                if angle_nm<lo {angle_nm=lo;}
                if angle_nm>hi {angle_nm=hi;}
            }else {cg_error=0;}
        }
    }
    puppy_couplings_set_deg_nm(data,mate_id,angle_nm);
    if puppy_couplings_mate_is_coupled(data,mate_id) {
        if !puppy_couplings_solve_data(data,mate_id) {return 0;}
        let got_nm=puppy_couplings_get_deg_nm(data,mate_id);
        let diff_nm=got_nm-angle_nm;if diff_nm<0 {diff_nm=-diff_nm;}
        if diff_nm>1500000 {return 0;}
        let orig_act=pc_first(j_get(orig_data,"actuators"));
        while orig_act {
            let amid=j_string(orig_act,"mateId");
            if m_len(amid) && !m_eq(amid,mate_id) {
                let rng=j_get(orig_act,"commandRange");
                if rng && (j_get(rng,"minDeg") || j_get(rng,"maxDeg")) {
                    let rlo=-180000000;let rhi=180000000;
                    if j_get(rng,"minDeg") {rlo=cg_number(j_get(rng,"minDeg"));if cg_error {cg_error=0;rlo=-180000000;}}
                    if j_get(rng,"maxDeg") {rhi=cg_number(j_get(rng,"maxDeg"));if cg_error {cg_error=0;rhi=180000000;}}
                    let orig_v=puppy_couplings_get_deg_nm(orig_data,amid);
                    let new_v=puppy_couplings_get_deg_nm(data,amid);
                    if (new_v<rlo-50000 && new_v<orig_v) || (new_v>rhi+50000 && new_v>orig_v) {return 0;}
                }
            }
            orig_act=load64(orig_act+24);
        }
    }
    if !pc_record_poses(data) {cg_error=0;return 0;}
    return updated;
}

fn puppy_couplings_eval_data_clone(orig_data,mate_id,angle_nm) {
    if !orig_data || !mate_id || !m_len(mate_id) {return 0;}
    let data=j_parse(j_encode(orig_data));
    if !data {return 0;}
    let mate=pc_find(j_get(data,"mates"),mate_id);
    if !mate || !m_eq(j_string(mate,"type"),"revolute") {return 0;}
    if angle_nm<-500000000 {angle_nm=-500000000;}
    if angle_nm>500000000 {angle_nm=500000000;}
    let lim=j_get(mate,"limits");
    if lim && j_kind(lim)==3 {
        let p0=pc_first(lim);
        let p1=0;if p0 {p1=load64(p0+24);}
        if p0 && p1 {
            let lo=cg_number(p0);let hi=cg_number(p1);
            if !cg_error {
                if hi<lo {let tmp=lo;lo=hi;hi=tmp;}
                if angle_nm<lo {angle_nm=lo;}
                if angle_nm>hi {angle_nm=hi;}
            }else {cg_error=0;}
        }
    }
    puppy_couplings_set_deg_nm(data,mate_id,angle_nm);
    if puppy_couplings_mate_is_coupled(data,mate_id) {
        if !puppy_couplings_solve_data(data,mate_id) {return 0;}
        let got_nm=puppy_couplings_get_deg_nm(data,mate_id);
        let diff_nm=got_nm-angle_nm;if diff_nm<0 {diff_nm=-diff_nm;}
        if diff_nm>1500000 {return 0;}
        let orig_act=pc_first(j_get(orig_data,"actuators"));
        while orig_act {
            let amid=j_string(orig_act,"mateId");
            if m_len(amid) && !m_eq(amid,mate_id) {
                let rng=j_get(orig_act,"commandRange");
                if rng && (j_get(rng,"minDeg") || j_get(rng,"maxDeg")) {
                    let rlo=-180000000;let rhi=180000000;
                    if j_get(rng,"minDeg") {rlo=cg_number(j_get(rng,"minDeg"));if cg_error {cg_error=0;rlo=-180000000;}}
                    if j_get(rng,"maxDeg") {rhi=cg_number(j_get(rng,"maxDeg"));if cg_error {cg_error=0;rhi=180000000;}}
                    let orig_v=puppy_couplings_get_deg_nm(orig_data,amid);
                    let new_v=puppy_couplings_get_deg_nm(data,amid);
                    if (new_v<rlo-50000 && new_v<orig_v) || (new_v>rhi+50000 && new_v>orig_v) {return 0;}
                }
            }
            orig_act=load64(orig_act+24);
        }
    }
    if !pc_record_poses(data) {cg_error=0;return 0;}
    return data;
}

fn puppy_couplings_finish(updated,mate_id) {
    if !updated {return 0;}
    let item=cad_project_item(updated);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return updated;}
    let data=j_get(item,"data");
    let coups=j_get(data,"couplings");
    if !coups || !pc_first(coups) {return updated;}
    if !puppy_couplings_solve_data(data,mate_id) {return cg_fail("Coupled linkage cannot close at target angle");}
    return pc_apply_assembly(updated,data);
}

fn puppy_drive_mate_coupled(project,mate_id,angle_nm) {
    let updated=cad_project_drive_mate(project,mate_id,angle_nm);
    return puppy_couplings_finish(updated,mate_id);
}

fn puppy_servo_angle_coupled(project,mate_id,angle_nm) {
    let updated=cad_project_servo_angle(project,mate_id,angle_nm);
    return puppy_couplings_finish(updated,mate_id);
}

fn puppy_couplings_find_mate_id(asm,wanted) {
    if !wanted || !m_len(wanted) {return "";}
    let m=puppy_live_find_mate(asm,wanted);
    if m {return j_string(m,"id");}
    return "";
}

fn puppy_couplings_exec_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    let asm=cad_project_item(doc);
    if m_len(j_string(op,"assembly")) {
        asm=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"assembly"));
    }
    if !asm || !m_eq(j_string(asm,"type"),"assembly") {
        cg_fail("Active item is not an assembly");return 0;
    }
    let data=j_get(asm,"data");
    let coups=j_get(data,"couplings");
    if !coups || j_kind(coups)!=3 {coups=j_array();cg_j_set(data,"couplings",coups);}

    if m_eq(kind,"add_coupling") {
        let ctype=j_string(op,"type");if !m_len(ctype) {ctype="gear";}
        if !m_eq(ctype,"gear") && !m_eq(ctype,"four_bar") {
            cg_fail("Coupling type must be 'gear' or 'four_bar'");return 0;
        }
        let cp=j_object();
        let cid=m_cat("coup-",m_int(pc_free_index(coups,"coup-")));
        let cname=j_string(op,"name");if !m_len(cname) {cname=cid;}
        cg_j_text(cp,"id",cid);cg_j_text(cp,"name",cname);cg_j_text(cp,"type",ctype);
        if m_eq(ctype,"gear") {
            let mid=puppy_couplings_find_mate_id(asm,j_string(op,"master"));
            if !m_len(mid) {mid=puppy_couplings_find_mate_id(asm,j_string(op,"masterMateId"));}
            let sid=puppy_couplings_find_mate_id(asm,j_string(op,"slave"));
            if !m_len(sid) {sid=puppy_couplings_find_mate_id(asm,j_string(op,"slaveMateId"));}
            if !m_len(mid) || !m_len(sid) {cg_fail("gear coupling requires master and slave mates");return 0;}
            cg_j_text(cp,"masterMateId",mid);cg_j_text(cp,"slaveMateId",sid);
            if j_get(op,"ratio") {j_add(cp,"ratio",j_parse(j_encode(j_get(op,"ratio"))));}
            else {j_add(cp,"ratio",cg_json_number(1000000));}
            if j_get(op,"offsetDeg") {j_add(cp,"offsetDeg",j_parse(j_encode(j_get(op,"offsetDeg"))));}
            else {j_add(cp,"offsetDeg",cg_json_number(0));}
        }else {
            let iid=puppy_couplings_find_mate_id(asm,j_string(op,"input"));
            if !m_len(iid) {iid=puppy_couplings_find_mate_id(asm,j_string(op,"inputMateId"));}
            let cid_m=puppy_couplings_find_mate_id(asm,j_string(op,"coupler"));
            if !m_len(cid_m) {cid_m=puppy_couplings_find_mate_id(asm,j_string(op,"couplerMateId"));}
            let oid=puppy_couplings_find_mate_id(asm,j_string(op,"output"));
            if !m_len(oid) {oid=puppy_couplings_find_mate_id(asm,j_string(op,"outputMateId"));}
            if !m_len(iid) || !m_len(oid) {cg_fail("four_bar coupling requires input and output mates");return 0;}
            cg_j_text(cp,"inputMateId",iid);
            if m_len(cid_m) {cg_j_text(cp,"couplerMateId",cid_m);}
            cg_j_text(cp,"outputMateId",oid);
            let k=0;
            let keys=j_array();
            j_add(keys,0,j_new(2,"groundA"));j_add(keys,0,j_new(2,"groundB"));
            j_add(keys,0,j_new(2,"rInput"));j_add(keys,0,j_new(2,"rCoupler"));j_add(keys,0,j_new(2,"rOutput"));
            j_add(keys,0,j_new(2,"inputZeroDeg"));j_add(keys,0,j_new(2,"outputZeroDeg"));j_add(keys,0,j_new(2,"couplerZeroDeg"));
            j_add(keys,0,j_new(2,"branch"));j_add(keys,0,j_new(2,"couplerRelativeToInput"));
            let kp=pc_first(keys);
            while kp {
                let fnm=j_value(kp);
                if j_get(op,fnm) {j_add(cp,fnm,j_parse(j_encode(j_get(op,fnm))));}
                kp=load64(kp+24);
            }
        }
        j_add(coups,0,cp);
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
        if !puppy_couplings_solve_data(data,"") {return cg_fail("Coupled linkage cannot close at the initial pose");}
        let next=pc_apply_assembly(doc,data);
        if !next {return 0;}
        store64(flags_out,1);
        return next;
    }

    if m_eq(kind,"remove_coupling") {
        let want=j_string(op,"coupling");
        if !m_len(want) {want=j_string(op,"name");}
        if !m_len(want) {want=j_string(op,"id");}
        let link=coups+16;let found=0;
        while load64(link) {
            let row=load64(link);
            if m_eq(j_string(row,"id"),want) || m_eq(j_string(row,"name"),want) {
                store64(link,load64(row+24));
                found=1;
            }else {link=row+24;}
        }
        if !found {cg_fail("Coupling not found");return 0;}
        store64(flags_out,1);
        return doc;
    }
    return 0;
}
