// Native assembly Motion & Animation system: keyframe clips, joint limits,
// live timeline playback/scrubbing, and full-motion collision sweeps.

import "vehicle/drive-panel.flex";

global puppy_motion_open=0;
global puppy_motion_playing=0;
global puppy_motion_clip_idx=0;
global puppy_motion_time_ms=0;
global puppy_motion_last_tick=0;
global puppy_motion_limits_on=1;
global puppy_motion_col_on=0;
global puppy_motion_scrubbing=0;
global puppy_motion_hover=0;
global puppy_motion_tex=0;
global puppy_motion_track_scroll=0;
global puppy_motion_sync_pending=0;

// Cached collision sweep over the active clip.
global puppy_motion_sweep_valid=0;
global puppy_motion_sweep_count=0;
global puppy_motion_sweep_buf=0;
global puppy_motion_sweep_min_nm=0;
global puppy_motion_sweep_worst_ms=0;
global puppy_motion_sweep_hits=0;
global puppy_motion_sweep_problem=0;

// Persistent fast GPU-streamed playback cache (rest vertices, inverse base poses,
// lightweight assembly graph, and optional live physics world).
global puppy_motion_fast_valid=0;
global puppy_motion_fast_gen=-1;
global puppy_motion_fast_hist=0;
global puppy_motion_fast_n=0;
global puppy_motion_fast_insts=0;       // n * 160B: +0 first, +8 count, +16 pcb_first, +24 pcb_count, +32 inv_base[96B], +128 dirty
global puppy_motion_fast_base_verts=0;
global puppy_motion_fast_out_verts=0;
global puppy_motion_fast_vcount=0;
global puppy_motion_fast_vbytes=0;
global puppy_motion_fast_pcb_out=0;
global puppy_motion_fast_pcb_count=0;
global puppy_motion_fast_pcb_bytes=0;
global puppy_motion_fast_mini_snap=0;
global puppy_motion_fast_sim=0;
global puppy_motion_fast_sim_clip_idx=-1;
global puppy_explode_scale=0;
global puppy_explode_offsets=0;
global puppy_explode_n=0;

// GPU rigid-body transform table (32B per catalog part: +0 mode, +4 qxyzw f32, +20 txyz f32).
global puppy_gpu_xform_active=0;
global puppy_gpu_xforms=0;
global puppy_gpu_xforms_n=0;
global puppy_motion_cpu_dirty=0;
global puppy_cables_dirty=0;
global puppy_motion_fast_rest_poses=0;

// Precompiled flat kinematic tree + active clip cache for pure-tree assemblies.
global puppy_kin_valid=0;
global puppy_kin_n=0;
global puppy_kin_m_count=0;
global puppy_kin_mates=0;       // m_count * 288B
global puppy_kin_mate_ids=0;    // snapshot JSON array of mate IDs
global puppy_kin_order=0;       // n * 128B BFS topological order
global puppy_kin_clip_idx=-1;
global puppy_kin_clip_valid=0;
global puppy_kin_mate_to_tr=0;  // m_count * 8B (-1 if undriven)
global puppy_kin_tr_count=0;
global puppy_kin_tracks=0;      // tr_count * 32B
global puppy_kin_kf_count=0;
global puppy_kin_kfs=0;         // kf_count * 64B

fn puppy_kin_clip_clear() {
    if puppy_kin_mate_to_tr {syscall(11,puppy_kin_mate_to_tr,puppy_kin_m_count*8,0,0,0,0);puppy_kin_mate_to_tr=0;}
    if puppy_kin_tracks {syscall(11,puppy_kin_tracks,puppy_kin_tr_count*32,0,0,0,0);puppy_kin_tracks=0;}
    if puppy_kin_kfs {syscall(11,puppy_kin_kfs,puppy_kin_kf_count*64,0,0,0,0);puppy_kin_kfs=0;}
    puppy_kin_clip_idx=-1;puppy_kin_clip_valid=0;puppy_kin_tr_count=0;puppy_kin_kf_count=0;
    return 1;
}

fn puppy_kin_clear() {
    puppy_kin_clip_clear();
    if puppy_kin_mates {syscall(11,puppy_kin_mates,puppy_kin_m_count*288,0,0,0,0);puppy_kin_mates=0;}
    if puppy_kin_mate_ids {puppy_drop(puppy_kin_mate_ids);puppy_kin_mate_ids=0;}
    if puppy_kin_order {syscall(11,puppy_kin_order,puppy_kin_n*128,0,0,0,0);puppy_kin_order=0;}
    puppy_kin_valid=0;puppy_kin_n=0;puppy_kin_m_count=0;
    return 1;
}

fn puppy_motion_fast_clear() {
    veh_drive_gpu_close();
    veh_preview_close();
    puppy_kin_clear();
    if puppy_motion_fast_sim {puppy_phys_close(puppy_motion_fast_sim);puppy_motion_fast_sim=0;}
    puppy_motion_fast_sim_clip_idx=-1;
    if puppy_motion_fast_mini_snap {puppy_drop(puppy_motion_fast_mini_snap);puppy_motion_fast_mini_snap=0;}
    if puppy_motion_fast_insts {syscall(11,puppy_motion_fast_insts,puppy_motion_fast_n*160,0,0,0,0);puppy_motion_fast_insts=0;}
    if puppy_motion_fast_rest_poses {syscall(11,puppy_motion_fast_rest_poses,puppy_motion_fast_n*96,0,0,0,0);puppy_motion_fast_rest_poses=0;}
    if puppy_gpu_xforms {syscall(11,puppy_gpu_xforms,puppy_gpu_xforms_n*32,0,0,0,0);puppy_gpu_xforms=0;}
    if puppy_motion_fast_base_verts {syscall(11,puppy_motion_fast_base_verts,puppy_motion_fast_vbytes,0,0,0,0);puppy_motion_fast_base_verts=0;}
    if puppy_motion_fast_out_verts {syscall(11,puppy_motion_fast_out_verts,puppy_motion_fast_vbytes,0,0,0,0);puppy_motion_fast_out_verts=0;}
    if puppy_motion_fast_pcb_out {syscall(11,puppy_motion_fast_pcb_out,puppy_motion_fast_pcb_bytes,0,0,0,0);puppy_motion_fast_pcb_out=0;}
    puppy_motion_fast_valid=0;puppy_motion_fast_gen=-1;puppy_motion_fast_hist=0;
    puppy_motion_fast_n=0;puppy_motion_fast_vcount=0;puppy_motion_fast_vbytes=0;
    puppy_motion_fast_pcb_count=0;puppy_motion_fast_pcb_bytes=0;
    puppy_gpu_xform_active=0;puppy_gpu_xforms_n=0;puppy_motion_cpu_dirty=0;puppy_cables_dirty=0;
    return 1;
}

fn puppy_motion_close_resources() {
    veh_pad_close();puppy_motion_fast_clear();
    if puppy_explode_offsets {
        syscall(11,puppy_explode_offsets,puppy_explode_n*24,0,0,0,0);
        puppy_explode_offsets=0;
    }
    puppy_explode_n=0;puppy_explode_scale=0;
    if puppy_motion_sweep_buf {
        syscall(11,puppy_motion_sweep_buf,32768,0,0,0,0);
        puppy_motion_sweep_buf=0;
    }
    puppy_motion_sweep_valid=0;puppy_motion_sweep_count=0;
    puppy_motion_playing=0;puppy_motion_scrubbing=0;
    return 1;
}

fn puppy_motion_available(project) {
    if !project || puppy_draft || puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 0;}
    if cad_project_is_studio(project) {return 0;}
    let item=cad_project_item(project);
    return item && m_eq(j_string(item,"type"),"assembly");
}

fn puppy_motion_panel_rect(out) {
    let window=load64(puppy_device);
    let w=gui_width(window);let h=gui_height(window);
    let lx=puppy_panel_resize_width(puppy_panel_resize_kind());
    if veh_view {lx=0;}
    let pw=w-lx;let ph=216;
    if h<420 {ph=puppy_limit(h-200,130,216);}
    if veh_view {ph=puppy_limit(h-80,130,216);}
    if veh_driving {ph=140;}
    store64(out,lx);store64(out+8,h-ph);store64(out+16,pw);store64(out+24,ph);
    return (pw>320 || (veh_view && pw>=320)) && ph>=130;
}

fn puppy_motion_panel_contains(x,y) {
    if !puppy_motion_open {return 0;}
    let project=puppy_project_ro();
    if !puppy_motion_available(project) {return 0;}
    let r=m_take(32);if !puppy_motion_panel_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    return x>=px && x<px+pw && y>=py && y<py+ph;
}

// --- Formatting & pixel vector icon helpers ---
fn puppy_motion_format_num_secs(ms) {
    if ms<0 {ms=0;}
    let s=ms/1000;let cs=(ms%1000)/10;
    let tail=m_int(cs);if cs<10 {tail=m_cat("0",tail);}
    return m_cat(m_int(s),m_cat(".",tail));
}
fn puppy_motion_format_secs(ms) {
    return m_cat(puppy_motion_format_num_secs(ms),"s");
}

fn puppy_motion_format_deg(deg_nm) {
    let neg=deg_nm<0;let a=cg_abs(deg_nm);
    let whole=(a+50000)/1000000;
    if neg && whole {return m_cat("-",m_int(whole));}
    return m_int(whole);
}

fn puppy_motion_format_mm(nm) {
    let neg=nm<0;let a=cg_abs(nm);
    let tenths=(a+50000)/100000;
    let whole=tenths/10;let frac=tenths%10;
    let s=m_cat(m_int(whole),m_cat(".",m_int(frac)));
    if neg && (whole || frac) {return m_cat("-",s);}
    return s;
}

fn puppy_motion_draw_diamond(rgb,pw,ph,cx,cy,rad,r,g,b) {
    let dy=-rad;
    while dy<=rad {
        let span=rad-cg_abs(dy);
        let dx=-span;
        while dx<=span {
            let px=cx+dx;let py=cy+dy;
            if px>=0 && px<pw && py>=0 && py<ph {
                let p=rgb+(py*pw+px)*4;
                store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);
            }
            dx=dx+1;
        }
        dy=dy+1;
    }
    return 1;
}

fn puppy_motion_draw_play_icon(rgb,pw,ph,cx,cy,playing,r,g,b) {
    if playing {
        puppy_ui_rect(rgb,pw,ph,cx-4,cy-5,3,10,r,g,b);
        puppy_ui_rect(rgb,pw,ph,cx+1,cy-5,3,10,r,g,b);
        return 1;
    }
    let dy=-5;
    while dy<=5 {
        let len=6-cg_abs(dy);
        if len>0 {puppy_ui_rect(rgb,pw,ph,cx-3,cy+dy,len*2-1,1,r,g,b);}
        dy=dy+1;
    }
    return 1;
}

fn puppy_motion_draw_step_icon(rgb,pw,ph,cx,cy,dir,r,g,b) {
    if dir<0 {
        puppy_ui_rect(rgb,pw,ph,cx-4,cy-4,2,8,r,g,b);
        let dy=-4;while dy<=4 {
            let w=5-cg_abs(dy);puppy_ui_rect(rgb,pw,ph,cx-1+(4-w),cy+dy,w,1,r,g,b);dy=dy+1;
        }
    }else {
        let dy=-4;while dy<=4 {
            let w=5-cg_abs(dy);puppy_ui_rect(rgb,pw,ph,cx-4,cy+dy,w,1,r,g,b);dy=dy+1;
        }
        puppy_ui_rect(rgb,pw,ph,cx+2,cy-4,2,8,r,g,b);
    }
    return 1;
}

// --- Schema lookups & clip interpolation ---
fn puppy_motion_animations(data) {
    let anims=j_get(data,"animations");
    if anims && j_kind(anims)==3 {return anims;}
    return 0;
}

fn puppy_motion_ensure_animations(data) {
    let anims=j_get(data,"animations");
    if anims && j_kind(anims)==3 {return anims;}
    anims=j_array();cg_j_set(data,"animations",anims);
    return anims;
}

fn puppy_motion_find_clip(data,wanted) {
    let anims=puppy_motion_animations(data);
    if !anims {return 0;}
    if !wanted || !m_len(wanted) {return pc_first(anims);}
    let c=pc_first(anims);
    while c {
        if m_eq(j_string(c,"id"),wanted) || m_eq(j_string(c,"name"),wanted) {return c;}
        c=load64(c+24);
    }
    return 0;
}

fn puppy_motion_active_clip(project) {
    if !project || cad_project_is_studio(project) {return 0;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let anims=puppy_motion_animations(j_get(item,"data"));
    if !anims {return 0;}
    let n=cg_j_count(anims);
    if !n {return 0;}
    if puppy_motion_clip_idx<0 || puppy_motion_clip_idx>=n {puppy_motion_clip_idx=0;}
    let c=pc_first(anims);let i=0;
    while c && i<puppy_motion_clip_idx {c=load64(c+24);i=i+1;}
    return c;
}

fn puppy_motion_mate_limits(mate,out_pair) {
    let lim=j_get(mate,"limits");
    if !lim || j_kind(lim)!=3 || cg_j_count(lim)!=2 {return 0;}
    let p0=pc_first(lim);let p1=load64(p0+24);
    let a=cg_number(p0);let b=cg_number(p1);
    if cg_error {cg_error=0;return 0;}
    if b<a {let tmp=a;a=b;b=tmp;}
    store64(out_pair,a);store64(out_pair+8,b);
    return 1;
}

fn puppy_motion_interp(v0,v1,num,den,smooth) {
    if den<=0 || num<=0 {return v0;}
    if num>=den {return v1;}
    let u=num*PATH_ONE/den;
    if smooth {u=puppy_path_ease(u,cg_v(0,PATH_ONE,0));}
    return v0+puppy_path_scalar(v1-v0,u);
}

fn puppy_motion_num_ms(node,key) {
    let j=j_get(node,key);
    if !j {return 0;}
    if j_kind(j)==1 {return j_value(j);}
    let n=cg_number(j)/1000000;
    if cg_error {cg_error=0;return 0;}
    return n;
}

fn puppy_motion_read_vec3(arr,out_v) {
    if !arr || j_kind(arr)!=3 || cg_j_count(arr)!=3 {return 0;}
    let p0=pc_first(arr);let p1=load64(p0+24);let p2=load64(p1+24);
    store64(out_v,cg_number(p0));store64(out_v+8,cg_number(p1));store64(out_v+16,cg_number(p2));
    if cg_error {cg_error=0;return 0;}
    return 1;
}

// Older clips store the same vectors as named CAD coordinates.
fn puppy_motion_key_vector(value,out_v) {
    if j_kind(value)!=4 {return puppy_motion_read_vec3(value,out_v);}
    store64(out_v,cg_number(j_get(value,"x")));
    store64(out_v+8,cg_number(j_get(value,"y")));
    store64(out_v+16,cg_number(j_get(value,"z")));
    if cg_error {cg_error=0;return 0;}
    return 1;
}

fn puppy_motion_set_vec_obj(parent,key,vec) {
    let o=j_object();
    j_add(o,"x",cg_json_number(load64(vec)));
    j_add(o,"y",cg_json_number(load64(vec+8)));
    j_add(o,"z",cg_json_number(load64(vec+16)));
    cg_j_set(parent,key,o);
    return 1;
}

fn puppy_motion_track_eval_pose(data,track,t_ms,enforce_limits) {
    let kfs=j_get(track,"keyframes");
    if !kfs || j_kind(kfs)!=3 || !pc_first(kfs) {return 1;}
    let mid=j_string(track,"mateId");
    let mate=pc_find(j_get(data,"mates"),mid);
    if !mate {
        let m=pc_first(j_get(data,"mates"));
        while m && !mate {if m_eq(j_string(m,"name"),mid) {mate=m;}m=load64(m+24);}
    }
    if !mate {return 1;}

    let k0=pc_first(kfs);let k1=k0;
    let t0=puppy_motion_num_ms(k0,"t");
    if t_ms>t0 {
        let cur=k0;let done=0;
        while cur && !done {
            let tc=puppy_motion_num_ms(cur,"t");
            if tc<=t_ms {k0=cur;t0=tc;k1=cur;cur=load64(cur+24);}
            else {k1=cur;done=1;}
        }
    }
    let t1=puppy_motion_num_ms(k1,"t");
    let num=0;let den=0;
    if k0!=k1 && t1>t0 && t_ms>t0 {
        num=t_ms-t0;den=t1-t0;if num>den {num=den;}
    }
    let smooth=!m_eq(j_string(track,"easing"),"linear");

    if j_get(mate,"electricDrive") && (!j_get(k0,"distanceMm") || !j_get(k1,"distanceMm")) {
        return cg_fail("An electric slider keyframe needs distanceMm");
    }
    if j_get(k0,"distanceMm") {
        let a=cg_number(j_get(k0,"distanceMm"));let b=cg_number(j_get(k1,"distanceMm"));
        if cg_error {return 0;}
        let value=puppy_motion_interp(a,b,num,den,smooth);
        let drive=j_get(mate,"electricDrive");
        return puppy_slide_command(mate,j_string(drive,"controlId"),value);
    }
    if j_get(k0,"angle") {
        let a0=cg_number(j_get(k0,"angle"));let a1=a0;
        if j_get(k1,"angle") {a1=cg_number(j_get(k1,"angle"));}
        if cg_error {cg_error=0;return 1;}
        let val=puppy_motion_interp(a0,a1,num,den,smooth);
        let lim=m_take(16);
        if enforce_limits && puppy_motion_mate_limits(mate,lim) {
            val=puppy_limit(val,load64(lim),load64(lim+8));
        }
        let real_id=j_string(mate,"id");
        let servo=pc_mate_servo(data,real_id);
        if !servo {
            let drivers=j_get(data,"actuators");
            if !drivers {drivers=j_array();j_add(data,"actuators",drivers);}
            servo=j_object();
            cg_j_text(servo,"id",m_cat("servo-",m_int(pc_free_index(drivers,"servo-"))));
            cg_j_text(servo,"type","servo");cg_j_text(servo,"mateId",real_id);
            j_add(drivers,0,servo);
        }
        cg_j_set(servo,"homeDeg",cg_json_number(val));
        let rng=j_get(servo,"commandRange");
        if !rng {rng=j_object();j_add(servo,"commandRange",rng);}
        let lo=-180000000;let hi=180000000;
        if j_get(rng,"minDeg") {lo=cg_number(j_get(rng,"minDeg"));}
        if j_get(rng,"maxDeg") {hi=cg_number(j_get(rng,"maxDeg"));}
        if val<lo {lo=val;}if val>hi {hi=val;}
        cg_j_set(rng,"minDeg",cg_json_number(lo));cg_j_set(rng,"maxDeg",cg_json_number(hi));
        return 1;
    }
    if j_get(k0,"position") || j_get(k0,"rotation") {
        let ra=j_get(mate,"a");
        let cid=j_string(ra,"connectorId");let oid=j_string(ra,"instanceId");
        let conn=0;let c=pc_first(j_get(data,"connectors"));
        while c && !conn {
            if m_eq(j_string(c,"id"),cid) && m_eq(j_string(c,"instanceId"),oid) {conn=c;}
            c=load64(c+24);
        }
        if !conn {return 1;}
        let p0=m_take(24);let p1=m_take(24);let po=m_take(24);
        if j_get(k0,"position") && puppy_motion_key_vector(j_get(k0,"position"),p0) {
            if j_get(k1,"position") && puppy_motion_key_vector(j_get(k1,"position"),p1) {
                store64(po,puppy_motion_interp(load64(p0),load64(p1),num,den,smooth));
                store64(po+8,puppy_motion_interp(load64(p0+8),load64(p1+8),num,den,smooth));
                store64(po+16,puppy_motion_interp(load64(p0+16),load64(p1+16),num,den,smooth));
            }else {m_copy(po,p0,24);}
            puppy_motion_set_vec_obj(conn,"position",po);
        }
        let r0=m_take(24);let r1=m_take(24);let ro=m_take(24);
        if j_get(k0,"rotation") && puppy_motion_key_vector(j_get(k0,"rotation"),r0) {
            if j_get(k1,"rotation") && puppy_motion_key_vector(j_get(k1,"rotation"),r1) {
                store64(ro,puppy_motion_interp(load64(r0),load64(r1),num,den,smooth));
                store64(ro+8,puppy_motion_interp(load64(r0+8),load64(r1+8),num,den,smooth));
                store64(ro+16,puppy_motion_interp(load64(r0+16),load64(r1+16),num,den,smooth));
            }else {m_copy(ro,r0,24);}
            puppy_motion_set_vec_obj(conn,"rotation",ro);
        }
    }
    return 1;
}

fn puppy_motion_eval_tracks(data,clip,t_ms,enforce_limits) {
    let tr=pc_first(j_get(clip,"tracks"));
    while tr {
        if !puppy_motion_track_eval_pose(data,tr,t_ms,enforce_limits) {return 0;}
        tr=load64(tr+24);
    }
    return puppy_couplings_solve_data(data,"");
}

fn puppy_motion_eval_project(project,clip,t_ms,enforce_limits) {
    if !project || !clip {return 0;}
    let posed=j_parse(j_encode(project));
    let item=cad_project_item(posed);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");
    if !puppy_motion_eval_tracks(data,clip,t_ms,enforce_limits) {return 0;}
    if !pc_record_poses(data) {cg_error=0;return 0;}
    return posed;
}

fn puppy_motion_is_ident_pose(p) {
    if cg_abs(load64(p)-1000000)>2 || cg_abs(load64(p+32)-1000000)>2 || cg_abs(load64(p+64)-1000000)>2 {return 0;}
    if cg_abs(load64(p+8))>2 || cg_abs(load64(p+16))>2 || cg_abs(load64(p+24))>2
        || cg_abs(load64(p+40))>2 || cg_abs(load64(p+48))>2 || cg_abs(load64(p+56))>2 {return 0;}
    if cg_abs(load64(p+72))>1000 || cg_abs(load64(p+80))>1000 || cg_abs(load64(p+88))>1000 {return 0;}
    return 1;
}

fn puppy_motion_xform_verts(src,dst,first,count,delta) {
    if count<=0 {return 0;}
    let d00=load64(delta);let d01=load64(delta+8);let d02=load64(delta+16);
    let d10=load64(delta+24);let d11=load64(delta+32);let d12=load64(delta+40);
    let d20=load64(delta+48);let d21=load64(delta+56);let d22=load64(delta+64);
    let dtx=load64(delta+72);let dty=load64(delta+80);let dtz=load64(delta+88);
    let s1e9=f64_from_i64(1000000000);
    let tx=f64_div(f64_from_i64(dtx),s1e9);
    let ty=f64_div(f64_from_i64(dty),s1e9);
    let tz=f64_div(f64_from_i64(dtz),s1e9);
    let is_trans=(cg_abs(d00-1000000)<=2 && cg_abs(d11-1000000)<=2 && cg_abs(d22-1000000)<=2
        && cg_abs(d01)<=2 && cg_abs(d02)<=2 && cg_abs(d10)<=2 && cg_abs(d12)<=2
        && cg_abs(d20)<=2 && cg_abs(d21)<=2);
    if is_trans {
        let has_x=dtx!=0;let has_y=dty!=0;let has_z=dtz!=0;
        let i=0;
        while i<count {
            let sp=src+(first+i)*28;
            let dp=dst+(first+i)*28;
            if has_x {bytes_store32(dp,gpu_f32_pack(f64_add(gpu_f32_unpack(bytes_load32(sp)),tx)));}
            else {bytes_store32(dp,bytes_load32(sp));}
            if has_y {bytes_store32(dp+4,gpu_f32_pack(f64_add(gpu_f32_unpack(bytes_load32(sp+4)),ty)));}
            else {bytes_store32(dp+4,bytes_load32(sp+4));}
            if has_z {bytes_store32(dp+8,gpu_f32_pack(f64_add(gpu_f32_unpack(bytes_load32(sp+8)),tz)));}
            else {bytes_store32(dp+8,bytes_load32(sp+8));}
            bytes_store32(dp+12,bytes_load32(sp+12));
            bytes_store32(dp+16,bytes_load32(sp+16));
            bytes_store32(dp+20,bytes_load32(sp+20));
            bytes_store32(dp+24,bytes_load32(sp+24));
            i=i+1;
        }
        return 1;
    }
    let s1e6=f64_from_i64(1000000);
    let r00=f64_div(f64_from_i64(d00),s1e6);
    let r01=f64_div(f64_from_i64(d01),s1e6);
    let r02=f64_div(f64_from_i64(d02),s1e6);
    let r10=f64_div(f64_from_i64(d10),s1e6);
    let r11=f64_div(f64_from_i64(d11),s1e6);
    let r12=f64_div(f64_from_i64(d12),s1e6);
    let r20=f64_div(f64_from_i64(d20),s1e6);
    let r21=f64_div(f64_from_i64(d21),s1e6);
    let r22=f64_div(f64_from_i64(d22),s1e6);
    let i=0;
    while i<count {
        let sp=src+(first+i)*28;
        let dp=dst+(first+i)*28;
        let x=gpu_f32_unpack(bytes_load32(sp));
        let y=gpu_f32_unpack(bytes_load32(sp+4));
        let z=gpu_f32_unpack(bytes_load32(sp+8));
        let nx=f64_add(f64_add(f64_mul(r00,x),f64_mul(r01,y)),f64_add(f64_mul(r02,z),tx));
        let ny=f64_add(f64_add(f64_mul(r10,x),f64_mul(r11,y)),f64_add(f64_mul(r12,z),ty));
        let nz=f64_add(f64_add(f64_mul(r20,x),f64_mul(r21,y)),f64_add(f64_mul(r22,z),tz));
        bytes_store32(dp,gpu_f32_pack(nx));
        bytes_store32(dp+4,gpu_f32_pack(ny));
        bytes_store32(dp+8,gpu_f32_pack(nz));
        bytes_store32(dp+12,bytes_load32(sp+12));
        let raw_ox=bytes_load32(sp+16);let raw_oy=bytes_load32(sp+20);let raw_oz=bytes_load32(sp+24);
        if raw_ox || raw_oy || raw_oz {
            let ox=gpu_f32_unpack(raw_ox);let oy=gpu_f32_unpack(raw_oy);let oz=gpu_f32_unpack(raw_oz);
            let onx=f64_add(f64_add(f64_mul(r00,ox),f64_mul(r01,oy)),f64_mul(r02,oz));
            let ony=f64_add(f64_add(f64_mul(r10,ox),f64_mul(r11,oy)),f64_mul(r12,oz));
            let onz=f64_add(f64_add(f64_mul(r20,ox),f64_mul(r21,oy)),f64_mul(r22,oz));
            bytes_store32(dp+16,gpu_f32_pack(onx));
            bytes_store32(dp+20,gpu_f32_pack(ony));
            bytes_store32(dp+24,gpu_f32_pack(onz));
        }else {
            bytes_store32(dp+16,0);bytes_store32(dp+20,0);bytes_store32(dp+24,0);
        }
        i=i+1;
    }
    return 1;
}

fn puppy_gpu_xf_eq(a,b) {
    return load64(a)==load64(b) && load64(a+8)==load64(b+8) && load64(a+16)==load64(b+16) && load64(a+24)==load64(b+24);
}

fn puppy_motion_isqrt(n) {
    if n<=0 {return 0;}
    let x=1<<((render_bits(n)>>1)+1);
    let y=(x+n/x)>>1;
    while y<x {x=y;y=(x+n/x)>>1;}
    return x;
}

fn puppy_gpu_pack_delta(out32,delta) {
    gui__zero(out32,32);
    if puppy_motion_is_ident_pose(delta) {return 0;}
    let d00=load64(delta);let d01=load64(delta+8);let d02=load64(delta+16);
    let d10=load64(delta+24);let d11=load64(delta+32);let d12=load64(delta+40);
    let d20=load64(delta+48);let d21=load64(delta+56);let d22=load64(delta+64);
    let dtx=load64(delta+72);let dty=load64(delta+80);let dtz=load64(delta+88);
    let tx=render_f32(dtx,1000000000);
    let ty=render_f32(dty,1000000000);
    let tz=render_f32(dtz,1000000000);
    let is_trans=(cg_abs(d00-1000000)<=2 && cg_abs(d11-1000000)<=2 && cg_abs(d22-1000000)<=2
        && cg_abs(d01)<=2 && cg_abs(d02)<=2 && cg_abs(d10)<=2 && cg_abs(d12)<=2
        && cg_abs(d20)<=2 && cg_abs(d21)<=2);
    if is_trans {
        bytes_store32(out32,2);
        bytes_store32(out32+20,tx);
        bytes_store32(out32+24,ty);
        bytes_store32(out32+28,tz);
        return 2;
    }
    let tr=d00+d11+d22;
    let qx=0;let qy=0;let qz=0;let qw=0;
    if tr>0 {
        let r=puppy_motion_isqrt((1000000+tr)*10000000000);
        let s=r*2;
        if s>0 {
            qw=r/2;
            qx=((d21-d12)*10000000000)/s;
            qy=((d02-d20)*10000000000)/s;
            qz=((d10-d01)*10000000000)/s;
        }
    }else if d00>d11 && d00>d22 {
        let m=1000000+d00-d11-d22;if m<1 {m=1;}
        let r=puppy_motion_isqrt(m*10000000000);
        let s=r*2;
        if s>0 {
            qw=((d21-d12)*10000000000)/s;
            qx=r/2;
            qy=((d01+d10)*10000000000)/s;
            qz=((d02+d20)*10000000000)/s;
        }
    }else if d11>d22 {
        let m=1000000+d11-d00-d22;if m<1 {m=1;}
        let r=puppy_motion_isqrt(m*10000000000);
        let s=r*2;
        if s>0 {
            qw=((d02-d20)*10000000000)/s;
            qx=((d01+d10)*10000000000)/s;
            qy=r/2;
            qz=((d12+d21)*10000000000)/s;
        }
    }else {
        let m=1000000+d22-d00-d11;if m<1 {m=1;}
        let r=puppy_motion_isqrt(m*10000000000);
        let s=r*2;
        if s>0 {
            qw=((d10-d01)*10000000000)/s;
            qx=((d02+d20)*10000000000)/s;
            qy=((d12+d21)*10000000000)/s;
            qz=r/2;
        }
    }
    while cg_abs(qx)>1000000000 || cg_abs(qy)>1000000000 || cg_abs(qz)>1000000000 || cg_abs(qw)>1000000000 {
        qx=qx/2;qy=qy/2;qz=qz/2;qw=qw/2;
    }
    let qn2=qx*qx+qy*qy+qz*qz+qw*qw;
    let qn=puppy_motion_isqrt(qn2);
    if qn>0 {
        qx=(qx*100000000)/qn;qy=(qy*100000000)/qn;qz=(qz*100000000)/qn;qw=(qw*100000000)/qn;
    }else {
        qx=0;qy=0;qz=0;qw=100000000;
    }
    bytes_store32(out32,3);
    bytes_store32(out32+4,render_f32(qx,100000000));
    bytes_store32(out32+8,render_f32(qy,100000000));
    bytes_store32(out32+12,render_f32(qz,100000000));
    bytes_store32(out32+16,render_f32(qw,100000000));
    bytes_store32(out32+20,tx);
    bytes_store32(out32+24,ty);
    bytes_store32(out32+28,tz);
    return 3;
}

fn puppy_gpu_draw_span(mesh,xf,first,count) {
    let mode=bytes_load32(xf);
    if mode==0 {render_studio_set_motion(puppy_material,0,0,0,0);}
    else if mode==2 {render_studio_set_motion(puppy_material,2,0,xf+20,0);}
    else {render_studio_set_motion(puppy_material,3,xf+4,xf+20,xf+16);}
    return render_studio_draw(puppy_device,puppy_material,mesh,4,first,count);
}

fn puppy_kin_sin_1e6(ang) {
    let a=ang%360000000;
    if a>180000000 {a=a-360000000;}
    if a< -180000000 {a=a+360000000;}
    if a==0 || a==180000000 || a== -180000000 {return 0;}
    if a==90000000 {return 1000000;}
    if a== -90000000 {return -1000000;}
    if a>90000000 {a=180000000-a;}
    if a< -90000000 {a=-180000000-a;}
    let x=(a*314159265)/18000000000;
    let sq=(x*x)/1000000;
    let term=x;let sum=x;let i=1;
    while i<8 {
        term=-term*sq/(1000000*(i*2)*(i*2+1));
        sum=sum+term;
        i=i+1;
    }
    return sum;
}
fn puppy_kin_cos_1e6(ang) {return puppy_kin_sin_1e6(ang+90000000);}

fn puppy_kin_euler_pose(pos_nm,rot_mdeg,out96) {
    let rx=ca_identity();let ry=ca_identity();let rz=ca_identity();
    let ax=load64(rot_mdeg);let ay=load64(rot_mdeg+8);let az=load64(rot_mdeg+16);
    let c=puppy_kin_cos_1e6(ax);let s=puppy_kin_sin_1e6(ax);
    store64(rx+32,c);store64(rx+40,-s);store64(rx+56,s);store64(rx+64,c);
    c=puppy_kin_cos_1e6(ay);s=puppy_kin_sin_1e6(ay);
    store64(ry,c);store64(ry+16,s);store64(ry+48,-s);store64(ry+64,c);
    c=puppy_kin_cos_1e6(az);s=puppy_kin_sin_1e6(az);
    store64(rz,c);store64(rz+8,-s);store64(rz+24,s);store64(rz+32,c);
    let pose=ca_product(rx,ca_product(ry,rz));
    m_copy(out96,pose,72);
    m_copy(out96+72,pos_nm,24);
    return out96;
}

fn puppy_kin_find_inst(rows,n,id) {
    if !id || !m_len(id) {return -1;}
    let i=0;
    while i<n {
        if m_eq(load64(cg_at(rows,i)),id) {return i;}
        i=i+1;
    }
    return -1;
}

fn puppy_kin_find_conn(data,ref) {
    let cid=j_string(ref,"connectorId");let oid=j_string(ref,"instanceId");
    let c=pc_first(j_get(data,"connectors"));
    while c {
        if m_eq(j_string(c,"id"),cid) && m_eq(j_string(c,"instanceId"),oid) {return c;}
        c=load64(c+24);
    }
    return 0;
}

fn puppy_kin_build(data,rows,n) {
    puppy_kin_clear();
    if !data || !rows || n<=0 {return 0;}
    if cg_j_count(j_get(data,"couplings"))>0 {return 0;}
    let i=0;
    while i<n {
        if !pc_unscaled(cg_at(rows,i)) {return 0;}
        i=i+1;
    }
    let mates_node=j_get(data,"mates");
    let m_count=cg_j_count(mates_node);
    if m_count<=0 {return 0;}
    let mbuf=alloc(m_count*288);
    let obuf=alloc(n*128);
    if mbuf<=0 || obuf<=0 {
        if mbuf>0 {syscall(11,mbuf,m_count*288,0,0,0,0);}
        if obuf>0 {syscall(11,obuf,n*128,0,0,0,0);}
        return 0;
    }
    gui__zero(mbuf,m_count*288);
    gui__zero(obuf,n*128);
    let mid_arr=j_array();
    let inst_sz=16;while inst_sz<n*2+4 {inst_sz=inst_sz*2;}
    let inst_mask=inst_sz-1;
    let inst_ht=m_take(inst_sz*32);gui__zero(inst_ht,inst_sz*32);
    let ri=0;
    while ri<n {
        let rid=load64(cg_at(rows,ri));
        if rid && m_len(rid) {
            let sl=puppy_cables_str_hash(rid)&inst_mask;
            while load64(inst_ht+sl*32) && !m_eq(load64(inst_ht+sl*32),rid) {sl=(sl+1)&inst_mask;}
            let hrec=inst_ht+sl*32;
            if !load64(hrec) {store64(hrec,rid);store64(hrec+8,ri);}
        }
        ri=ri+1;
    }
    let conns_node=j_get(data,"connectors");
    let c_count=cg_j_count(conns_node);
    let conn_sz=16;while conn_sz<c_count*2+4 {conn_sz=conn_sz*2;}
    let conn_mask=conn_sz-1;
    let conn_ht=m_take(conn_sz*24);gui__zero(conn_ht,conn_sz*24);
    let cn=pc_first(conns_node);
    while cn {
        let cid=j_string(cn,"id");let oid=j_string(cn,"instanceId");
        let sl=puppy_cables_hash_pair(cid,oid)&conn_mask;
        while load64(conn_ht+sl*24+16) && !(m_eq(load64(conn_ht+sl*24),cid) && m_eq(load64(conn_ht+sl*24+8),oid)) {sl=(sl+1)&conn_mask;}
        let crec=conn_ht+sl*24;
        if !load64(crec+16) {store64(crec,cid);store64(crec+8,oid);store64(crec+16,cn);}
        cn=load64(cn+24);
    }
    let head=m_take((n+1)*8);
    let j=0;while j<=n {store64(head+j*8,-1);j=j+1;}
    let enext=m_take(m_count*2*8);
    let eto=m_take(m_count*2*8);
    let emate=m_take(m_count*2*8);
    let edir=m_take(m_count*2*8);
    let ec=0;
    let ok=1;
    let m=pc_first(mates_node);let mi=0;
    while m && mi<m_count && ok {
        if j_value(j_get(m,"suppressed")) {ok=0;}
        else {
            let kind_s=j_string(m,"type");
            let kind=-1;
            if m_eq(kind_s,"fasten") {kind=0;}
            else if m_eq(kind_s,"revolute") {kind=1;}
            else if m_eq(kind_s,"prismatic") {kind=2;}
            else {ok=0;}
            let ra=j_get(m,"a");let rb=j_get(m,"b");
            let a_idx=-1;let b_idx=-1;
            if ok {
                if j_kind(j_get(ra,"instanceId"))!=0 {
                    let aid=j_string(ra,"instanceId");
                    a_idx=puppy_cables_ht_lookup_inst(inst_ht,inst_mask,aid);
                    if a_idx<0 {a_idx=puppy_kin_find_inst(rows,n,aid);}
                    if a_idx<0 {ok=0;}
                }
                if j_kind(j_get(rb,"instanceId"))!=0 {
                    let bid=j_string(rb,"instanceId");
                    b_idx=puppy_cables_ht_lookup_inst(inst_ht,inst_mask,bid);
                    if b_idx<0 {b_idx=puppy_kin_find_inst(rows,n,bid);}
                    if b_idx<0 {ok=0;}
                }
                if a_idx==b_idx {ok=0;}
            }
            let ca=0;let cb=0;
            if ok {
                ca=puppy_cables_ht_lookup_iface(conn_ht,conn_mask,j_string(ra,"connectorId"),j_string(ra,"instanceId"));
                if !ca {ca=puppy_kin_find_conn(data,ra);}
                cb=puppy_cables_ht_lookup_iface(conn_ht,conn_mask,j_string(rb,"connectorId"),j_string(rb,"instanceId"));
                if !cb {cb=puppy_kin_find_conn(data,rb);}
                if !ca || !cb {ok=0;}
            }
            if ok {
                let rec=mbuf+mi*288;
                store64(rec,a_idx);store64(rec+8,b_idx);store64(rec+16,kind);
                let pair=m_take(16);
                if puppy_motion_mate_limits(m,pair) {
                    store64(rec+24,1);store64(rec+32,load64(pair));store64(rec+40,load64(pair+8));
                }
                let fa=pc_pose_frame(ca,"position");let fb=pc_pose_frame(cb,"position");
                m_copy(rec+48,fa,96);
                m_copy(rec+144,ca_inverse(fb),96);
                m_copy(rec+240,pc_pose_vector(j_get(ca,"position"),0),24);
                m_copy(rec+264,pc_pose_vector(j_get(ca,"rotation"),0),24);
                let mid_s=j_string(m,"id");
                let mid_j=j_new(2,0);store64(mid_j+8,mid_s);
                j_add(mid_arr,0,mid_j);
                let u=a_idx+1;let w=b_idx+1;
                store64(eto+ec*8,b_idx);store64(emate+ec*8,mi);store64(edir+ec*8,0);store64(enext+ec*8,load64(head+u*8));store64(head+u*8,ec);ec=ec+1;
                store64(eto+ec*8,a_idx);store64(emate+ec*8,mi);store64(edir+ec*8,1);store64(enext+ec*8,load64(head+w*8));store64(head+w*8,ec);ec=ec+1;
            }
        }
        m=load64(m+24);mi=mi+1;
    }
    if ok {
        let visited=m_take(n+1);gui__zero(visited,n+1);
        let used_mate=m_take(m_count);gui__zero(used_mate,m_count);
        let queue=m_take((n+1)*8);
        let qh=0;let qt=0;let out_k=0;
        // Start from world (-1).
        store8(visited,1);store64(queue+qt*8,-1);qt=qt+1;
        while qh<qt && ok {
            let cur=load64(queue+qh*8);qh=qh+1;
            let e=load64(head+(cur+1)*8);
            while e>=0 && ok {
                let nxt=load64(eto+e*8);let em=load64(emate+e*8);let dr=load64(edir+e*8);
                if !load8(used_mate+em) {
                    if load8(visited+(nxt+1)) {ok=0;}
                    else {
                        store8(used_mate+em,1);
                        store8(visited+(nxt+1),1);
                        store64(queue+qt*8,nxt);qt=qt+1;
                        if nxt>=0 {
                            let orec=obuf+out_k*128;
                            store64(orec,nxt);store64(orec+8,cur);store64(orec+16,em);store64(orec+24,dr);
                            let rp=load64(cg_at(rows,nxt)+24);
                            if cur<0 {m_copy(orec+32,rp,96);}
                            else {m_copy(orec+32,ca_product(ca_inverse(load64(cg_at(rows,cur)+24)),rp),96);}
                            out_k=out_k+1;
                        }
                    }
                }
                e=load64(enext+e*8);
            }
        }
        // Seed any disconnected grounded/fixed instances as independent roots.
        let gi=0;
        while gi<n && ok {
            if !load8(visited+(gi+1)) {
                let inst=load64(cg_at(rows,gi)+8);
                if j_value(j_get(inst,"grounded")) || j_value(j_get(inst,"fixed")) {
                    store8(visited+(gi+1),1);
                    let orec=obuf+out_k*128;
                    store64(orec,gi);store64(orec+8,-1);store64(orec+16,-1);store64(orec+24,0);
                    m_copy(orec+32,load64(cg_at(rows,gi)+24),96);
                    out_k=out_k+1;
                    store64(queue+qt*8,gi);qt=qt+1;
                    while qh<qt && ok {
                        let cur=load64(queue+qh*8);qh=qh+1;
                        let e=load64(head+(cur+1)*8);
                        while e>=0 && ok {
                            let nxt=load64(eto+e*8);let em=load64(emate+e*8);let dr=load64(edir+e*8);
                            if !load8(used_mate+em) {
                                if load8(visited+(nxt+1)) {ok=0;}
                                else {
                                    store8(used_mate+em,1);
                                    store8(visited+(nxt+1),1);
                                    store64(queue+qt*8,nxt);qt=qt+1;
                                    if nxt>=0 {
                                        let r2=obuf+out_k*128;
                                        store64(r2,nxt);store64(r2+8,cur);store64(r2+16,em);store64(r2+24,dr);
                                        let rp2=load64(cg_at(rows,nxt)+24);
                                        if cur<0 {m_copy(r2+32,rp2,96);}
                                        else {m_copy(r2+32,ca_product(ca_inverse(load64(cg_at(rows,cur)+24)),rp2),96);}
                                        out_k=out_k+1;
                                    }
                                }
                            }
                            e=load64(enext+e*8);
                        }
                    }
                }
            }
            gi=gi+1;
        }
        if out_k!=n {ok=0;}
    }
    if !ok {
        syscall(11,mbuf,m_count*288,0,0,0,0);
        syscall(11,obuf,n*128,0,0,0,0);
        return 0;
    }
    let id_snap=puppy_snapshot(j_encode(mid_arr));
    if !id_snap {
        syscall(11,mbuf,m_count*288,0,0,0,0);
        syscall(11,obuf,n*128,0,0,0,0);
        return 0;
    }
    puppy_kin_mates=mbuf;puppy_kin_m_count=m_count;
    puppy_kin_mate_ids=id_snap;
    puppy_kin_order=obuf;puppy_kin_n=n;
    puppy_kin_valid=1;
    return 1;
}

fn puppy_kin_compile_clip(clip,clip_idx) {
    if !puppy_kin_valid || !clip {return 0;}
    if puppy_kin_clip_idx==clip_idx && puppy_kin_tracks {return puppy_kin_clip_valid;}
    puppy_kin_clip_clear();
    puppy_kin_clip_idx=clip_idx;
    let tracks_node=j_get(clip,"tracks");
    let tr_count=cg_j_count(tracks_node);
    if tr_count<=0 {return 0;}
    let total_kfs=0;
    let tr=pc_first(tracks_node);
    while tr {total_kfs=total_kfs+cg_j_count(j_get(tr,"keyframes"));tr=load64(tr+24);}
    if total_kfs<=0 {return 0;}
    let m2t=alloc(puppy_kin_m_count*8);
    let tbuf=alloc(tr_count*32);
    let kbuf=alloc(total_kfs*64);
    if m2t<=0 || tbuf<=0 || kbuf<=0 {
        if m2t>0 {syscall(11,m2t,puppy_kin_m_count*8,0,0,0,0);}
        if tbuf>0 {syscall(11,tbuf,tr_count*32,0,0,0,0);}
        if kbuf>0 {syscall(11,kbuf,total_kfs*64,0,0,0,0);}
        return 0;
    }
    let zi=0;while zi<puppy_kin_m_count {store64(m2t+zi*8,-1);zi=zi+1;}
    gui__zero(tbuf,tr_count*32);gui__zero(kbuf,total_kfs*64);
    let ids=j_parse(puppy_kin_mate_ids+24);
    let ok=1;let ti=0;let kcur=0;
    tr=pc_first(tracks_node);
    while tr && ti<tr_count && ok {
        let mid=j_string(tr,"mateId");
        let midx=-1;let id_node=pc_first(ids);let ii=0;
        while id_node && midx<0 {
            if m_eq(j_value(id_node),mid) {midx=ii;}
            id_node=load64(id_node+24);ii=ii+1;
        }
        let kfs=j_get(tr,"keyframes");
        let kc=cg_j_count(kfs);
        if midx<0 || kc<=0 || load64(m2t+midx*8)>=0 {ok=0;}
        else {
            let k0=pc_first(kfs);
            let tkind=0;
            if j_get(k0,"angle") {tkind=1;}
            else if j_get(k0,"distanceMm") {tkind=2;}
            else if j_get(k0,"position") || j_get(k0,"rotation") {tkind=3;}
            else {ok=0;}
            if ok {
                let smooth=!m_eq(j_string(tr,"easing"),"linear");
                store64(m2t+midx*8,ti);
                let trec=tbuf+ti*32;
                store64(trec,tkind);store64(trec+8,smooth);store64(trec+16,kcur);store64(trec+24,kc);
                let prev_t=-1;let vtmp=m_take(24);
                let kf=k0;let ki=0;
                while kf && ki<kc && ok {
                    let t_ms=puppy_motion_num_ms(kf,"t");
                    if ki>0 && t_ms<prev_t {ok=0;}
                    prev_t=t_ms;
                    let krec=kbuf+(kcur+ki)*64;
                    store64(krec,t_ms);
                    if tkind==1 {
                        if !j_get(kf,"angle") {ok=0;}
                        else {
                            let av=cg_number(j_get(kf,"angle"));
                            if cg_error {cg_error=0;ok=0;}
                            store64(krec+8,1);store64(krec+16,av);
                        }
                    }else if tkind==2 {
                        if !j_get(kf,"distanceMm") {ok=0;}
                        else {
                            let dv=cg_number(j_get(kf,"distanceMm"));
                            if cg_error {cg_error=0;ok=0;}
                            store64(krec+8,1);store64(krec+16,dv);
                        }
                    }else {
                        let fl=0;
                        if j_get(kf,"position") {
                            if !puppy_motion_key_vector(j_get(kf,"position"),vtmp) {ok=0;}
                            else {fl=fl|1;m_copy(krec+16,vtmp,24);}
                        }
                        if ok && j_get(kf,"rotation") {
                            if !puppy_motion_key_vector(j_get(kf,"rotation"),vtmp) {ok=0;}
                            else {fl=fl|2;m_copy(krec+40,vtmp,24);}
                        }
                        store64(krec+8,fl);
                    }
                    kf=load64(kf+24);ki=ki+1;
                }
                kcur=kcur+kc;
            }
        }
        tr=load64(tr+24);ti=ti+1;
    }
    puppy_kin_mate_to_tr=m2t;puppy_kin_tracks=tbuf;puppy_kin_tr_count=tr_count;
    puppy_kin_kfs=kbuf;puppy_kin_kf_count=total_kfs;
    puppy_kin_clip_valid=ok;
    return ok;
}

fn puppy_kin_eval(t_ms,enforce_limits,out_poses) {
    if !puppy_kin_valid || !puppy_kin_clip_valid || !puppy_motion_fast_rest_poses {return 0;}
    let n=puppy_kin_n;
    let moved=m_take(n);gui__zero(moved,n);
    let pos_tmp=m_take(24);let rot_tmp=m_take(24);let fa_new=m_take(96);
    let k=0;
    while k<n {
        let orec=puppy_kin_order+k*128;
        let inst=load64(orec);let par=load64(orec+8);let midx=load64(orec+16);let dr=load64(orec+24);
        let tr_idx=-1;
        if midx>=0 {tr_idx=load64(puppy_kin_mate_to_tr+midx*8);}
        if tr_idx<0 {
            if par<0 || !load8(moved+par) {
                m_copy(out_poses+inst*96,puppy_motion_fast_rest_poses+inst*96,96);
            }else {
                m_copy(out_poses+inst*96,ca_product(out_poses+par*96,orec+32),96);
                store8(moved+inst,1);
            }
        }else {
            let trec=puppy_kin_tracks+tr_idx*32;
            let tkind=load64(trec);let smooth=load64(trec+8);let kbase=load64(trec+16);let kc=load64(trec+24);
            let i0=0;let i1=0;
            let kf0=puppy_kin_kfs+kbase*64;
            if t_ms>load64(kf0) {
                let lo=0;let hi=kc-1;
                if t_ms>=load64(puppy_kin_kfs+(kbase+hi)*64) {i0=hi;i1=hi;}
                else {
                    while lo+1<hi {
                        let mid=(lo+hi)/2;
                        if load64(puppy_kin_kfs+(kbase+mid)*64)<=t_ms {lo=mid;}
                        else {hi=mid;}
                    }
                    i0=lo;i1=hi;
                }
            }
            let r0=puppy_kin_kfs+(kbase+i0)*64;
            let r1=puppy_kin_kfs+(kbase+i1)*64;
            let t0=load64(r0);let t1=load64(r1);
            let num=0;let den=0;
            if i0!=i1 && t1>t0 && t_ms>t0 {num=t_ms-t0;den=t1-t0;if num>den {num=den;}}
            let mrec=puppy_kin_mates+midx*288;
            let link_delta=0;
            if tkind==1 {
                let ang=puppy_motion_interp(load64(r0+16),load64(r1+16),num,den,smooth);
                if enforce_limits && load64(mrec+24) {
                    ang=puppy_limit(ang,load64(mrec+32),load64(mrec+40));
                }
                let rot=ca_identity();
                let cc=puppy_kin_cos_1e6(ang);let ss=puppy_kin_sin_1e6(ang);
                store64(rot,cc);store64(rot+8,-ss);store64(rot+24,ss);store64(rot+32,cc);
                link_delta=ca_product(ca_product(mrec+48,rot),mrec+144);
            }else if tkind==2 {
                let dist=puppy_motion_interp(load64(r0+16),load64(r1+16),num,den,smooth);
                if enforce_limits && load64(mrec+24) {
                    dist=puppy_limit(dist,load64(mrec+32),load64(mrec+40));
                }
                let sld=ca_identity();store64(sld+88,dist);
                link_delta=ca_product(ca_product(mrec+48,sld),mrec+144);
            }else {
                let f0=load64(r0+8);let f1=load64(r1+8);
                if f0&1 {
                    if f1&1 {
                        store64(pos_tmp,puppy_motion_interp(load64(r0+16),load64(r1+16),num,den,smooth));
                        store64(pos_tmp+8,puppy_motion_interp(load64(r0+24),load64(r1+24),num,den,smooth));
                        store64(pos_tmp+16,puppy_motion_interp(load64(r0+32),load64(r1+32),num,den,smooth));
                    }else {m_copy(pos_tmp,r0+16,24);}
                }else {m_copy(pos_tmp,mrec+240,24);}
                if f0&2 {
                    if f1&2 {
                        store64(rot_tmp,puppy_motion_interp(load64(r0+40),load64(r1+40),num,den,smooth));
                        store64(rot_tmp+8,puppy_motion_interp(load64(r0+48),load64(r1+48),num,den,smooth));
                        store64(rot_tmp+16,puppy_motion_interp(load64(r0+56),load64(r1+56),num,den,smooth));
                    }else {m_copy(rot_tmp,r0+40,24);}
                }else {m_copy(rot_tmp,mrec+264,24);}
                puppy_kin_euler_pose(pos_tmp,rot_tmp,fa_new);
                link_delta=ca_product(fa_new,mrec+144);
            }
            if dr {link_delta=ca_inverse(link_delta);}
            if par<0 {m_copy(out_poses+inst*96,link_delta,96);}
            else {m_copy(out_poses+inst*96,ca_product(out_poses+par*96,link_delta),96);}
            store8(moved+inst,1);
        }
        k=k+1;
    }
    return 1;
}

fn puppy_motion_fast_ensure_cpu_bufs() {
    if puppy_motion_fast_base_verts && puppy_motion_fast_out_verts {return 1;}
    if !puppy_last_gpu_buf || puppy_last_gpu_verts<=0 {return 0;}
    let vcount=puppy_last_gpu_verts;let vbytes=vcount*28;
    let base_v=alloc(vbytes);let out_v=alloc(vbytes);
    if base_v<=0 || out_v<=0 {
        if base_v>0 {syscall(11,base_v,vbytes,0,0,0,0);}
        if out_v>0 {syscall(11,out_v,vbytes,0,0,0,0);}
        return 0;
    }
    bytes_copy(base_v,puppy_last_gpu_buf,vbytes);
    bytes_copy(out_v,puppy_last_gpu_buf,vbytes);
    let pcb_out=0;let pcb_count=0;let pcb_bytes=0;
    if puppy_pcb3d_scene_base && puppy_pcb3d_scene_count>0 {
        pcb_count=puppy_pcb3d_scene_count;pcb_bytes=pcb_count*28;
        pcb_out=alloc(pcb_bytes);
        if pcb_out>0 {bytes_copy(pcb_out,puppy_pcb3d_scene_base,pcb_bytes);}
        else {pcb_out=0;pcb_count=0;pcb_bytes=0;}
    }
    puppy_motion_fast_base_verts=base_v;puppy_motion_fast_out_verts=out_v;
    puppy_motion_fast_vcount=vcount;puppy_motion_fast_vbytes=vbytes;
    puppy_motion_fast_pcb_out=pcb_out;puppy_motion_fast_pcb_count=pcb_count;puppy_motion_fast_pcb_bytes=pcb_bytes;
    return 1;
}

fn puppy_motion_fast_ensure(project) {
    if puppy_motion_fast_valid && puppy_motion_fast_gen==puppy_doc_gen && puppy_motion_fast_hist==puppy_history {
        return 1;
    }
    puppy_motion_fast_clear();
    if !project || cad_project_is_studio(project) || !puppy_last_gpu_buf || puppy_last_gpu_verts<=0 || !puppy_catalog {return 0;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");
    let rows=puppy_asm_poses_ro(project);
    if !rows || cg_error {cg_error=0;return 0;}
    let n=cg_count(rows);
    if n<=0 {return 0;}

    let insts=alloc(n*160);
    let rest_poses=alloc(n*96);
    if insts<=0 || rest_poses<=0 {
        if insts>0 {syscall(11,insts,n*160,0,0,0,0);}
        if rest_poses>0 {syscall(11,rest_poses,n*96,0,0,0,0);}
        return 0;
    }
    let zi=0;while zi<n*160 {store64(insts+zi,0);zi=zi+8;}
    let xn=puppy_vis_mask_n;let xforms=0;
    if xn>0 {
        xforms=alloc(xn*32);
        if xforms>0 {gui__zero(xforms,xn*32);}
        else {xforms=0;xn=0;}
    }

    let cat=j_parse(puppy_catalog+24);
    let pcb_ranges=0;
    if puppy_pcb3d_scene_ranges {pcb_ranges=j_parse(puppy_pcb3d_scene_ranges+24);}
    let entry=pc_first(cat);let pid=0;
    let i=0;
    while i<n {
        let row=cg_at(rows,i);
        let iid=load64(row);
        let irec=insts+i*160;
        // The catalog normally follows instance order. Retain the index for picking.
        if !entry || !m_eq(j_string(entry,"id"),iid) {
            entry=pc_first(cat);pid=0;
            while entry && !m_eq(j_string(entry,"id"),iid) {entry=load64(entry+24);pid=pid+1;}
        }
        let ce=entry;
        if ce {
            store64(irec+136,pid+1);entry=load64(entry+24);pid=pid+1;
            store64(irec,j_integer(ce,"first"));
            store64(irec+8,j_integer(ce,"count"));
        }
        if pcb_ranges {
            let pe=pc_find(pcb_ranges,iid);
            if pe {
                store64(irec+16,j_integer(pe,"first"));
                store64(irec+24,j_integer(pe,"count"));
            }
        }
        let rpose=load64(row+24);
        m_copy(rest_poses+i*96,rpose,96);
        m_copy(irec+32,ca_inverse(rpose),96);
        i=i+1;
    }

    // Build flat kinematic tree cache (pure trees skip per-frame JSON re-parse).
    puppy_kin_build(data,rows,n);

    // Keep compact JSON graph only as fallback for non-tree assemblies or physics mode.
    let need_mini=0;
    if !puppy_product_view {
        if !puppy_kin_valid {need_mini=1;}
        else {
            let cl_chk=pc_first(puppy_motion_animations(data));
            while cl_chk && !need_mini {
                if m_eq(j_string(cl_chk,"mode"),"physics") {need_mini=1;}
                cl_chk=load64(cl_chk+24);
            }
        }
    }
    let mini_snap=0;
    if need_mini {
        let mini=j_object();
        j_add(mini,"instances",j_parse(j_encode(j_get(data,"instances"))));
        j_add(mini,"connectors",j_parse(j_encode(j_get(data,"connectors"))));
        j_add(mini,"mates",j_parse(j_encode(j_get(data,"mates"))));
        if j_get(data,"actuators") {j_add(mini,"actuators",j_parse(j_encode(j_get(data,"actuators"))));}
        if j_get(data,"couplings") {j_add(mini,"couplings",j_parse(j_encode(j_get(data,"couplings"))));}
        mini_snap=puppy_snapshot(j_encode(mini));
    }
    if !mini_snap && !puppy_product_view && !puppy_kin_valid {
        puppy_kin_clear();
        if xforms {syscall(11,xforms,xn*32,0,0,0,0);}
        syscall(11,insts,n*160,0,0,0,0);
        syscall(11,rest_poses,n*96,0,0,0,0);
        return 0;
    }

    puppy_motion_fast_n=n;
    puppy_motion_fast_insts=insts;
    puppy_motion_fast_rest_poses=rest_poses;
    puppy_gpu_xforms=xforms;
    puppy_gpu_xforms_n=xn;
    puppy_motion_fast_vcount=puppy_last_gpu_verts;
    puppy_motion_fast_vbytes=puppy_last_gpu_verts*28;
    puppy_motion_fast_mini_snap=mini_snap;
    puppy_motion_fast_gen=puppy_doc_gen;
    puppy_motion_fast_hist=puppy_history;
    puppy_motion_fast_valid=1;
    return 1;
}

// Both the timeline and product controls display poses against the immutable
// mesh captured on entry. Reusing the baseline avoids incremental drift.
fn puppy_motion_upload_poses(project,new_poses) {return puppy_motion_upload_motion(project,new_poses,0,0);}
fn puppy_motion_upload_motion(project,new_poses,v,maps) {
    let n=puppy_motion_fast_n;
    let insts=puppy_motion_fast_insts;
    let exp_delta=m_take(96);
    if !v && puppy_gpu_xforms && puppy_gpu_xforms_n>0 {
        let dcache=m_take(64*136);
        gui__zero(dcache,64*136);
        let i=0;
        while i<n {
            let irec=insts+i*160;
            let delta=ca_product(new_poses+i*96,irec+32);
            let epid=load64(irec+136)-1;
            if puppy_explode_scale && puppy_explode_offsets && epid>=0 && epid<puppy_explode_n {
                let eoff=puppy_explode_offsets+epid*24;
                let ex=load64(eoff)*puppy_explode_scale/1000000;
                let ey=load64(eoff+8)*puppy_explode_scale/1000000;
                let ez=load64(eoff+16)*puppy_explode_scale/1000000;
                if ex || ey || ez {
                    m_copy(exp_delta,delta,96);
                    store64(exp_delta+72,load64(exp_delta+72)+ex);
                    store64(exp_delta+80,load64(exp_delta+80)+ey);
                    store64(exp_delta+88,load64(exp_delta+88)+ez);
                    delta=exp_delta;
                }
            }
            let unchanged=puppy_motion_is_ident_pose(delta);
            if puppy_product_inverse {puppy_product_update_pick(irec,delta,unchanged);}
            store64(irec+128,!unchanged);
            if epid>=0 && epid<puppy_gpu_xforms_n {
                let dst32=puppy_gpu_xforms+epid*32;
                if unchanged {
                    gui__zero(dst32,32);
                }else {
                    let dh=(((load64(delta)>>4)^(load64(delta+32)>>2)^(load64(delta+72)>>8)^(load64(delta+80)>>6)^(load64(delta+88)>>10))&63);
                    let slot=dcache+dh*136;
                    if load64(slot)==1
                        && load64(slot+8)==load64(delta) && load64(slot+16)==load64(delta+8) && load64(slot+24)==load64(delta+16)
                        && load64(slot+32)==load64(delta+24) && load64(slot+40)==load64(delta+32) && load64(slot+48)==load64(delta+40)
                        && load64(slot+56)==load64(delta+48) && load64(slot+64)==load64(delta+56) && load64(slot+72)==load64(delta+64)
                        && load64(slot+80)==load64(delta+72) && load64(slot+88)==load64(delta+80) && load64(slot+96)==load64(delta+88) {
                        bytes_copy(dst32,slot+104,32);
                    }else {
                        puppy_gpu_pack_delta(dst32,delta);
                        store64(slot,1);
                        m_copy(slot+8,delta,96);
                        bytes_copy(slot+104,dst32,32);
                    }
                }
            }
            i=i+1;
        }
        puppy_gpu_xform_active=1;
        if puppy_explode_scale {puppy_cables_dirty=1;}
        else {puppy_cables_upload_pose_buf(project,new_poses,n);puppy_cables_dirty=0;}
        return 1;
    }
    if !puppy_motion_fast_ensure_cpu_bufs() {return 0;}
    puppy_gpu_xform_active=0;puppy_motion_cpu_dirty=1;
    let any_pcb=0;
    let i=0;
    while i<n {
        let irec=insts+i*160;
        let first=load64(irec);let count=load64(irec+8);
        let pf=load64(irec+16);let pc=load64(irec+24);
        let delta=0;
        if v {delta=veh_delta(maps,veh_binding(v,i));}
        else {delta=ca_product(new_poses+i*96,irec+32);}
        let epid=load64(irec+136)-1;
        if !v && puppy_explode_scale && puppy_explode_offsets && epid>=0 && epid<puppy_explode_n {
            let eoff=puppy_explode_offsets+epid*24;
            let ex=load64(eoff)*puppy_explode_scale/1000000;
            let ey=load64(eoff+8)*puppy_explode_scale/1000000;
            let ez=load64(eoff+16)*puppy_explode_scale/1000000;
            if ex || ey || ez {
                m_copy(exp_delta,delta,96);
                store64(exp_delta+72,load64(exp_delta+72)+ex);
                store64(exp_delta+80,load64(exp_delta+80)+ey);
                store64(exp_delta+88,load64(exp_delta+88)+ez);
                delta=exp_delta;
            }
        }
        let unchanged=puppy_motion_is_ident_pose(delta);
        if v && veh_mesh_flexible(load64(veh_binding(v,i)+VB_ROLE)) {unchanged=0;}
        if !v && puppy_product_inverse {puppy_product_update_pick(irec,delta,unchanged);}
        if unchanged {
            if load64(irec+128) {
                if count>0 {bytes_copy(puppy_motion_fast_out_verts+first*28,puppy_motion_fast_base_verts+first*28,count*28);}
                if pc>0 && puppy_motion_fast_pcb_out && puppy_pcb3d_scene_base {
                    bytes_copy(puppy_motion_fast_pcb_out+pf*28,puppy_pcb3d_scene_base+pf*28,pc*28);
                    any_pcb=1;
                }
                store64(irec+128,0);
            }
        }else {
            if count>0 {
                if v {veh_mesh_part(v,maps,veh_binding(v,i),puppy_motion_fast_base_verts,puppy_motion_fast_out_verts,first,count);}
                else {puppy_motion_xform_verts(puppy_motion_fast_base_verts,puppy_motion_fast_out_verts,first,count,delta);}
            }
            if pc>0 && puppy_motion_fast_pcb_out && puppy_pcb3d_scene_base {
                puppy_motion_xform_verts(puppy_pcb3d_scene_base,puppy_motion_fast_pcb_out,pf,pc,delta);
                any_pcb=1;
            }
            store64(irec+128,1);
        }
        i=i+1;
    }
    if !render_mesh_upload(puppy_surface,puppy_motion_fast_out_verts,puppy_motion_fast_vcount,0x88e8) {return 0;}
    if any_pcb && puppy_motion_fast_pcb_out && puppy_pcb3d_scene_mesh {
        render_mesh_upload(puppy_pcb3d_scene_mesh,puppy_motion_fast_pcb_out,puppy_motion_fast_pcb_count,0x88e8);
    }
    puppy_cables_upload_pose_buf(project,new_poses,n);puppy_cables_dirty=0;
    return 1;
}

fn puppy_explode_apply(project) {
    if !project || cad_project_is_studio(project) {return 0;}
    if puppy_motion_open {return puppy_motion_apply_preview(project);}
    if !puppy_explode_scale {
        puppy_gpu_xform_active=0;
        if puppy_cables_dirty && !puppy_explode_scale {
            puppy_cables_upload(project);puppy_cables_dirty=0;
        }
        return 1;
    }
    if !puppy_motion_fast_ensure(project) {return 0;}
    if puppy_motion_fast_rest_poses {
        return puppy_motion_upload_poses(project,puppy_motion_fast_rest_poses);
    }
    return 0;
}

fn puppy_motion_apply_preview(project) {
    if veh_driving {return veh_drive_preview(project);}
    let clip=puppy_motion_active_clip(project);
    if !clip {return 0;}
    let dur=puppy_motion_num_ms(clip,"durationMs");
    if dur<=0 {dur=1000;}
    puppy_motion_time_ms=puppy_limit(puppy_motion_time_ms,0,dur);

    if veh_is_clip(clip) {return veh_preview(project,clip,puppy_motion_time_ms);}
    veh_preview_close();
    if puppy_motion_fast_ensure(project) {
        let n=puppy_motion_fast_n;
        let new_poses=m_take(n*96);
        let ok_poses=0;

        if m_eq(j_string(clip,"mode"),"physics") {
            let mini=j_parse(puppy_motion_fast_mini_snap+24);
            if !puppy_motion_fast_sim || puppy_motion_fast_sim_clip_idx!=puppy_motion_clip_idx || puppy_motion_time_ms<load64(puppy_motion_fast_sim+88) {
                if puppy_motion_fast_sim {puppy_phys_close(puppy_motion_fast_sim);puppy_motion_fast_sim=0;}
                puppy_motion_fast_sim=puppy_phys_create(project,clip);
                puppy_motion_fast_sim_clip_idx=puppy_motion_clip_idx;
            }
            if puppy_motion_fast_sim {
                puppy_phys_step_to_with(puppy_motion_fast_sim,clip,mini,puppy_motion_time_ms);
                ok_poses=puppy_phys_write_poses(puppy_motion_fast_sim,new_poses);
            }
        }else {
            if puppy_kin_valid && puppy_kin_compile_clip(clip,puppy_motion_clip_idx) {
                ok_poses=puppy_kin_eval(puppy_motion_time_ms,puppy_motion_limits_on,new_poses);
            }
            if !ok_poses && puppy_motion_fast_mini_snap {
                let mini=j_parse(puppy_motion_fast_mini_snap+24);
                let rows=0;
                if puppy_motion_eval_tracks(mini,clip,puppy_motion_time_ms,puppy_motion_limits_on) {
                    rows=pc_assembly_poses(mini);
                }
                if rows && !cg_error && cg_count(rows)==n {
                    let ri=0;
                    while ri<n {
                        m_copy(new_poses+ri*96,load64(cg_at(rows,ri)+24),96);
                        ri=ri+1;
                    }
                    ok_poses=1;
                }else {cg_error=0;}
            }
        }

        if ok_poses {return puppy_motion_upload_poses(project,new_poses);}
    }

    let posed=puppy_motion_eval_project(project,clip,puppy_motion_time_ms,puppy_motion_limits_on);
    if !posed {return 0;}
    let mesh=cad_project_mesh(posed);
    if !mesh || j_get(mesh,"error") {cg_error=0;return 0;}
    puppy_keep_camera=1;
    let ok=puppy_upload(posed,mesh);
    puppy_keep_camera=0;
    puppy_toolbar_dirty=1;
    return ok;
}

fn puppy_motion_rewind(project) {
    if !puppy_motion_fast_valid || puppy_motion_fast_gen!=puppy_doc_gen || puppy_motion_fast_hist!=puppy_history {
        return 0;
    }
    puppy_gpu_xform_active=0;
    if puppy_motion_cpu_dirty && puppy_motion_fast_base_verts {
        if !render_mesh_upload(puppy_surface,puppy_motion_fast_base_verts,puppy_motion_fast_vcount,0x88e4) {return 0;}
        if puppy_pcb3d_scene_mesh && puppy_pcb3d_scene_base && puppy_pcb3d_scene_count>0 {
            render_mesh_upload(puppy_pcb3d_scene_mesh,puppy_pcb3d_scene_base,puppy_pcb3d_scene_count,0x88e4);
        }
        puppy_motion_cpu_dirty=0;
    }
    if puppy_explode_scale {puppy_cables_dirty=1;}
    else {puppy_cables_upload(project);puppy_cables_dirty=0;}
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_motion_restore_preview(project) {
    if !project || cad_project_is_studio(project) {return 0;}
    let rewound=puppy_motion_rewind(project);
    puppy_motion_fast_clear();
    if rewound {return 1;}
    let mesh=cad_project_mesh(project);
    if !mesh || j_get(mesh,"error") {cg_error=0;return 0;}
    puppy_keep_camera=1;
    let ok=puppy_upload(project,mesh);
    puppy_keep_camera=0;
    puppy_toolbar_dirty=1;
    return ok;
}

// --- Collision sweep over entire clip ---
// A rigid transform leaves every triangle in its original leaf. Refit the
// leaf boxes from the transformed vertices, then merge up the same tree.
// Resorting the triangles at every adaptive probe is especially expensive
// for curved surfaces on rotating wheels.
fn puppy_motion_refit(src,dst,idx,tris) {
    let node=dst+idx*64;let old=src+idx*64;
    let left=load64(old+48);let right=load64(old+56);
    store64(node+48,left);store64(node+56,right);
    let box=0;let other=0;let n=1;
    if left<0 {
        box=tris+right*144+72;other=box+144;n=-left-1;
    }else {
        box=puppy_motion_refit(src,dst,left,tris);
        other=puppy_motion_refit(src,dst,right,tris);
    }
    let minx=load64(box);let miny=load64(box+8);let minz=load64(box+16);
    let maxx=load64(box+24);let maxy=load64(box+32);let maxz=load64(box+40);
    while n>0 {
        if load64(other)<minx {minx=load64(other);}
        if load64(other+8)<miny {miny=load64(other+8);}
        if load64(other+16)<minz {minz=load64(other+16);}
        if load64(other+24)>maxx {maxx=load64(other+24);}
        if load64(other+32)>maxy {maxy=load64(other+32);}
        if load64(other+40)>maxz {maxz=load64(other+40);}
        n=n-1;other=other+144;
    }
    store64(node,minx);store64(node+8,miny);store64(node+16,minz);
    store64(node+24,maxx);store64(node+32,maxy);store64(node+40,maxz);
    return node;
}

fn puppy_motion_transform_body(base_rec,p0,ps) {
    let tbuf0=load64(base_rec+16);
    let tbytes=load64(base_rec+24);
    let bbytes=load64(base_rec+40);
    let tcount=tbytes/144;
    if tcount<=0 {return 0;}
    let tbuf=alloc(tbytes);
    let bbuf=alloc(bbytes);
    if tbuf<=0 || bbuf<=0 {
        if tbuf>0 {syscall(11,tbuf,tbytes,0,0,0,0);}
        if bbuf>0 {syscall(11,bbuf,bbytes,0,0,0,0);}
        return 0;
    }
    let r00=(load64(ps)*load64(p0)+load64(ps+8)*load64(p0+8)+load64(ps+16)*load64(p0+16))/1000000;
    let r01=(load64(ps)*load64(p0+24)+load64(ps+8)*load64(p0+32)+load64(ps+16)*load64(p0+40))/1000000;
    let r02=(load64(ps)*load64(p0+48)+load64(ps+8)*load64(p0+56)+load64(ps+16)*load64(p0+64))/1000000;
    let r10=(load64(ps+24)*load64(p0)+load64(ps+32)*load64(p0+8)+load64(ps+40)*load64(p0+16))/1000000;
    let r11=(load64(ps+24)*load64(p0+24)+load64(ps+32)*load64(p0+32)+load64(ps+40)*load64(p0+40))/1000000;
    let r12=(load64(ps+24)*load64(p0+48)+load64(ps+32)*load64(p0+56)+load64(ps+40)*load64(p0+64))/1000000;
    let r20=(load64(ps+48)*load64(p0)+load64(ps+56)*load64(p0+8)+load64(ps+64)*load64(p0+16))/1000000;
    let r21=(load64(ps+48)*load64(p0+24)+load64(ps+56)*load64(p0+32)+load64(ps+64)*load64(p0+40))/1000000;
    let r22=(load64(ps+48)*load64(p0+48)+load64(ps+56)*load64(p0+56)+load64(ps+64)*load64(p0+64))/1000000;
    let t0x=load64(p0+72);let t0y=load64(p0+80);let t0z=load64(p0+88);
    let tsx=load64(ps+72);let tsy=load64(ps+80);let tsz=load64(ps+88);
    let pure_shift=r00==1000000 && r11==1000000 && r22==1000000
        && !r01 && !r02 && !r10 && !r12 && !r20 && !r21;
    let ti=0;
    if pure_shift {
        let sx=tsx-t0x;let sy=tsy-t0y;let sz=tsz-t0z;
        while ti<tcount {
            let src=tbuf0+ti*144;let dst=tbuf+ti*144;
            store64(dst,load64(src)+sx);store64(dst+8,load64(src+8)+sy);store64(dst+16,load64(src+16)+sz);
            store64(dst+24,load64(src+24)+sx);store64(dst+32,load64(src+32)+sy);store64(dst+40,load64(src+40)+sz);
            store64(dst+48,load64(src+48)+sx);store64(dst+56,load64(src+56)+sy);store64(dst+64,load64(src+64)+sz);
            store64(dst+72,load64(src+72)+sx);store64(dst+80,load64(src+80)+sy);store64(dst+88,load64(src+88)+sz);
            store64(dst+96,load64(src+96)+sx);store64(dst+104,load64(src+104)+sy);store64(dst+112,load64(src+112)+sz);
            store64(dst+120,load64(src+120));store64(dst+128,load64(src+128));store64(dst+136,load64(src+136));
            ti=ti+1;
        }
    }else {
        while ti<tcount {
            let src=tbuf0+ti*144;
            let dst=tbuf+ti*144;
            let dx=load64(src)-t0x;let dy=load64(src+8)-t0y;let dz=load64(src+16)-t0z;
            let ax=(r00*dx+r01*dy+r02*dz)/1000000+tsx;
            let ay=(r10*dx+r11*dy+r12*dz)/1000000+tsy;
            let az=(r20*dx+r21*dy+r22*dz)/1000000+tsz;
            dx=load64(src+24)-t0x;dy=load64(src+32)-t0y;dz=load64(src+40)-t0z;
            let bx=(r00*dx+r01*dy+r02*dz)/1000000+tsx;
            let by=(r10*dx+r11*dy+r12*dz)/1000000+tsy;
            let bz=(r20*dx+r21*dy+r22*dz)/1000000+tsz;
            dx=load64(src+48)-t0x;dy=load64(src+56)-t0y;dz=load64(src+64)-t0z;
            let cx=(r00*dx+r01*dy+r02*dz)/1000000+tsx;
            let cy=(r10*dx+r11*dy+r12*dz)/1000000+tsy;
            let cz=(r20*dx+r21*dy+r22*dz)/1000000+tsz;
            store64(dst,ax);store64(dst+8,ay);store64(dst+16,az);
            store64(dst+24,bx);store64(dst+32,by);store64(dst+40,bz);
            store64(dst+48,cx);store64(dst+56,cy);store64(dst+64,cz);
            let minx=ax;if bx<minx {minx=bx;}if cx<minx {minx=cx;}
            let miny=ay;if by<miny {miny=by;}if cy<miny {miny=cy;}
            let minz=az;if bz<minz {minz=bz;}if cz<minz {minz=cz;}
            let maxx=ax;if bx>maxx {maxx=bx;}if cx>maxx {maxx=cx;}
            let maxy=ay;if by>maxy {maxy=by;}if cy>maxy {maxy=cy;}
            let maxz=az;if bz>maxz {maxz=bz;}if cz>maxz {maxz=cz;}
            store64(dst+72,minx);store64(dst+80,miny);store64(dst+88,minz);
            store64(dst+96,maxx);store64(dst+104,maxy);store64(dst+112,maxz);
            let nx0=load64(src+120);let ny0=load64(src+128);let nz0=load64(src+136);
            store64(dst+120,(r00*nx0+r01*ny0+r02*nz0)/1000000);
            store64(dst+128,(r10*nx0+r11*ny0+r12*nz0)/1000000);
            store64(dst+136,(r20*nx0+r21*ny0+r22*nz0)/1000000);
            ti=ti+1;
        }
    }
    let root=load64(base_rec+48);
    let bounds=puppy_motion_refit(load64(base_rec+32),bbuf,root,tbuf);
    let rec=m_take(128);
    store64(rec,load64(base_rec));store64(rec+8,load64(base_rec+8));
    store64(rec+16,tbuf);store64(rec+24,tbytes);
    store64(rec+32,bbuf);store64(rec+40,bbytes);
    store64(rec+48,root);store64(rec+56,load64(base_rec+56));
    m_copy(rec+64,bounds,48);
    let comp_count=load64(base_rec+112);let comp_pts0=load64(base_rec+120);
    if comp_count>0 && comp_pts0 {
        let comp_pts=m_take(comp_count*24);let ci=0;
        if pure_shift {
            let sx=tsx-t0x;let sy=tsy-t0y;let sz=tsz-t0z;
            while ci<comp_count {
                let sp=comp_pts0+ci*24;let dp=comp_pts+ci*24;
                store64(dp,load64(sp)+sx);store64(dp+8,load64(sp+8)+sy);store64(dp+16,load64(sp+16)+sz);
                ci=ci+1;
            }
        }else {
            while ci<comp_count {
                let sp=comp_pts0+ci*24;let dp=comp_pts+ci*24;
                let dx=load64(sp)-t0x;let dy=load64(sp+8)-t0y;let dz=load64(sp+16)-t0z;
                store64(dp,(r00*dx+r01*dy+r02*dz)/1000000+tsx);
                store64(dp+8,(r10*dx+r11*dy+r12*dz)/1000000+tsy);
                store64(dp+16,(r20*dx+r21*dy+r22*dz)/1000000+tsz);
                ci=ci+1;
            }
        }
        store64(rec+112,comp_count);store64(rec+120,comp_pts);
    }else {store64(rec+112,0);store64(rec+120,0);}
    return rec;
}

// Keep the timeline at the requested resolution. Fold extra keyframes
// and between-sample defects into the nearest bucket with their actual time.
fn puppy_motion_bucket(trace,ms) {
    let count=load64(trace);let duration=load64(trace+8);
    let index=puppy_limit((ms*(count-1)+duration/2)/duration,0,count-1);
    return load64(trace+16)+index*32;
}

fn puppy_motion_trace(trace,at,stats,hits,issues) {
    let bucket=puppy_motion_bucket(trace,at);
    if load64(stats)<load64(bucket) {store64(bucket,load64(stats));store64(bucket+24,at);}
    if load64(stats+8)>load64(bucket+8) {store64(bucket+8,load64(stats+8));}
    let hit=pc_first(hits);
    while hit {
        let ms=at;
        if j_get(hit,"ms") {ms=(cg_number_bounded(j_get(hit,"ms"),2147483647)+500000)/1000000;}
        cg_j_int(hit,"tMs",ms);
        let b=puppy_motion_bucket(trace,ms);
        store64(b,0);if !load64(b+8) {store64(b+8,1);}store64(b+24,ms);
        hit=load64(hit+24);
    }
    let issue=pc_first(issues);
    while issue {
        let ms=at;
        if j_get(issue,"ms") {ms=(cg_number_bounded(j_get(issue,"ms"),2147483647)+500000)/1000000;}
        let b=puppy_motion_bucket(trace,ms);
        if j_get(issue,"gapMm") {
            let gap=cg_number_bounded(j_get(issue,"gapMm"),1000000);
            if gap<load64(b) {store64(b,gap);store64(b+24,ms);}
        }
        store64(b+16,1);
        issue=load64(issue+24);
    }
    return 0;
}

fn puppy_motion_sweep_clip(project,clip,samples,enforce_limits) {
    if veh_is_clip(clip) {return puppy_live_err("Use analyze vehicle with clearancePairs to check moving suspension meshes");}
    puppy_motion_sweep_valid=0;
    let dur=puppy_motion_num_ms(clip,"durationMs");
    if dur<=0 || samples<2 || samples>4096 {return puppy_live_err("Expected a positive duration and 2 to 4096 samples");}
    if !puppy_motion_sweep_buf {puppy_motion_sweep_buf=alloc(32768);}
    let item=cad_project_item(project);let data=j_get(item,"data");
    let mesh=cad_project_mesh(project);let bodies=puppy_mrc_build_bodies(project,mesh);
    let poses=pc_assembly_poses(data);
    if !bodies || !poses || cg_error || cg_count(bodies)!=cg_count(poses) {
        puppy_mrc_free_bodies(bodies);return puppy_live_err("Cannot evaluate clip geometry");
    }
    cg_begin();
    let trace=m_take(32);let buf=m_take(samples*32);gui__zero(buf,samples*32);
    store64(trace,samples);store64(trace+8,dur);store64(trace+16,buf);store64(trace+24,enforce_limits);
    let i=0;
    while i<samples {store64(buf+i*32,1000000000000);i=i+1;}
    let mech=puppy_mrc_mechanical(project);let asm_id=j_string(item,"id");
    let plan=puppy_geo_plan(bodies,mech,asm_id,puppy_geo_rules(project,0),data);
    store64(plan+72,puppy_thread_map(bodies,data,poses,mech,asm_id));
    if cg_error || load64(plan+16)<0 || load64(plan+24)<0 {
        puppy_mrc_free_bodies(bodies);return puppy_live_err("Invalid minimum clearance or tolerance");
    }
    let hits=j_array();let issues=j_array();let totals=puppy_sweep_context(trace,bodies,poses,data);
    let name=j_string(clip,"name");
    puppy_sweep_run(j_encode(data),mech,asm_id,plan,cg_v(name,"ms",clip),0,samples,issues,hits,totals);
    puppy_mrc_free_bodies(bodies);
    let timeline=j_array();let pairs=j_array();let min=1000000000000;let worst=0;
    let hit=pc_first(hits);
    while hit {
        let pair=j_object();cg_j_int(pair,"tMs",j_integer(hit,"tMs"));
        cg_j_text(pair,"a",j_string(hit,"instanceA"));cg_j_text(pair,"b",j_string(hit,"instanceB"));
        j_add(pairs,0,pair);hit=load64(hit+24);
    }
    i=0;
    while i<samples {
        let b=buf+i*32;let count=load64(b+8);let gap=load64(b);
        let status=0;
        if count || load64(plan+56) {status=2;}
        else if gap<2000000 || load64(b+16) {status=1;}
        if puppy_motion_sweep_buf>0 {store64(puppy_motion_sweep_buf+i*8,status);}
        if gap<min {min=gap;worst=load64(b+24);}
        let row=j_object();cg_j_int(row,"tMs",i*dur/(samples-1));
        cg_j_int(row,"status",status);cg_j_int(row,"collisions",count);
        if gap<1000000000000 {j_add(row,"minGapMm",cg_json_number(gap));}
        j_add(timeline,0,row);i=i+1;
    }
    if pc_first(hits) {worst=j_integer(pc_first(hits),"tMs");}
    puppy_motion_sweep_count=samples;puppy_motion_sweep_min_nm=min;
    puppy_motion_sweep_hits=cg_j_count(hits);puppy_motion_sweep_worst_ms=worst;
    puppy_motion_sweep_problem=0;if pc_first(issues) {puppy_motion_sweep_problem=1;}
    if load64(plan+56) {puppy_motion_sweep_problem=2;}
    puppy_motion_sweep_valid=1;
    let res=j_object();cg_j_text(res,"animation",name);
    cg_j_int(res,"durationMs",dur);cg_j_int(res,"samples",samples);
    cg_j_int(res,"collisionCount",cg_j_count(hits));cg_j_int(res,"worstTimeMs",worst);
    cg_j_int(res,"sweepSamples",load64(totals+8));cg_j_int(res,"sweepProbes",load64(plan+40));
    cg_j_int(res,"sweepIntervals",load64(plan+48));j_add(res,"sweepComplete",j_new(5,!load64(plan+56)));
    if min<1000000000000 {j_add(res,"minGapMm",cg_json_number(min));}
    j_add(res,"timeline",timeline);j_add(res,"collidingPairs",pairs);j_add(res,"issues",issues);
    return res;
}

// --- Authoring operations ---
fn puppy_motion_set_mate_limits(project,wanted_mate,min_nm,max_nm) {
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {cg_fail("Active item is not an assembly");return 0;}
    let data=j_get(item,"data");
    let mate=pc_find(j_get(data,"mates"),wanted_mate);
    if !mate {
        let m=pc_first(j_get(data,"mates"));
        while m && !mate {if m_eq(j_string(m,"name"),wanted_mate) {mate=m;}m=load64(m+24);}
    }
    if !mate {cg_fail("Mate not found");return 0;}
    if max_nm<min_nm {let tmp=min_nm;min_nm=max_nm;max_nm=tmp;}
    let arr=j_array();
    j_add(arr,0,cg_json_number(min_nm));
    j_add(arr,0,cg_json_number(max_nm));
    cg_j_set(mate,"limits",arr);
    return project;
}

fn puppy_motion_create_clip(project,name,duration_ms,fps,loop_flag,out_id_ptr) {
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {cg_fail("Active item is not an assembly");return 0;}
    let data=j_get(item,"data");
    let anims=puppy_motion_ensure_animations(data);
    let idx=pc_free_index(anims,"anim-");
    let id=m_cat("anim-",m_int(idx));
    if !name || !m_len(name) {name=m_cat("Motion ",m_int(idx));}
    if duration_ms<=0 {duration_ms=2000;}
    if fps<=0 {fps=60;}
    let clip=j_object();
    cg_j_text(clip,"id",id);cg_j_text(clip,"name",name);
    cg_j_int(clip,"durationMs",duration_ms);cg_j_int(clip,"fps",fps);
    j_add(clip,"loop",j_new(5,loop_flag!=0));
    j_add(clip,"tracks",j_array());
    j_add(anims,0,clip);
    if out_id_ptr {store64(out_id_ptr,id);}
    puppy_motion_clip_idx=cg_j_count(anims)-1;
    puppy_motion_sweep_valid=0;
    return clip;
}

fn puppy_motion_delete_clip(project,wanted) {
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {cg_fail("Active item is not an assembly");return 0;}
    let data=j_get(item,"data");
    let anims=puppy_motion_animations(data);
    let clip=puppy_motion_find_clip(data,wanted);
    if !clip {cg_fail("Animation not found");return 0;}
    let cid=j_string(clip,"id");
    let link=anims+16;
    while load64(link) {
        let row=load64(link);
        if m_eq(j_string(row,"id"),cid) {store64(link,load64(row+24));}
        else {link=row+24;}
    }
    puppy_motion_clip_idx=0;puppy_motion_sweep_valid=0;
    return project;
}

fn puppy_motion_find_or_add_track(clip,mate_id,easing) {
    let tracks=j_get(clip,"tracks");
    if !tracks || j_kind(tracks)!=3 {tracks=j_array();cg_j_set(clip,"tracks",tracks);}
    let tr=pc_first(tracks);
    while tr {
        if m_eq(j_string(tr,"mateId"),mate_id) {
            if easing && m_len(easing) {cg_j_text(tr,"easing",easing);}
            return tr;
        }
        tr=load64(tr+24);
    }
    tr=j_object();
    cg_j_text(tr,"mateId",mate_id);
    if !easing || !m_len(easing) {easing="smooth";}
    cg_j_text(tr,"easing",easing);
    j_add(tr,"keyframes",j_array());
    j_add(tracks,0,tr);
    return tr;
}

fn puppy_motion_insert_keyframe_sorted(tr,t_ms,kf) {
    let kfs=j_get(tr,"keyframes");
    if !kfs || j_kind(kfs)!=3 {kfs=j_array();cg_j_set(tr,"keyframes",kfs);}
    // Rebuild array inserting `kf` sorted by timestamp `t` (replacing matching timestamp).
    let next=j_array();let inserted=0;
    let cur=pc_first(kfs);
    while cur {
        let tc=puppy_motion_num_ms(cur,"t");
        if tc==t_ms {
            if !inserted {j_add(next,0,kf);inserted=1;}
        }else {
            if !inserted && tc>t_ms {j_add(next,0,kf);inserted=1;}
            j_add(next,0,j_parse(j_encode(cur)));
        }
        cur=load64(cur+24);
    }
    if !inserted {j_add(next,0,kf);}
    cg_j_set(tr,"keyframes",next);
    return 1;
}

fn puppy_motion_set_keyframe(project,clip_wanted,mate_wanted,t_ms,has_angle,angle_nm,pos_arr,rot_arr,distance,easing) {
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {cg_fail("Active item is not an assembly");return 0;}
    let data=j_get(item,"data");
    let clip=puppy_motion_find_clip(data,clip_wanted);
    if !clip {cg_fail("Animation not found");return 0;}
    let mate=pc_find(j_get(data,"mates"),mate_wanted);
    if !mate {
        let m=pc_first(j_get(data,"mates"));
        while m && !mate {if m_eq(j_string(m,"name"),mate_wanted) {mate=m;}m=load64(m+24);}
    }
    if !mate {cg_fail("Mate not found");return 0;}
    let drive=j_get(mate,"electricDrive");
    if drive && !distance {return cg_fail("An electric slider keyframe needs distanceMm");}
    let mm=0;
    if distance {
        if has_angle || pos_arr || rot_arr {return cg_fail("Use distanceMm alone for a slider keyframe");}
        mm=cg_number(distance);
        if cg_error || !puppy_slide_accepts(mate,j_string(drive,"controlId"),mm)
            || !puppy_slide_hardware(project,data,mate,0) {return 0;}
    }
    if t_ms<0 {t_ms=0;}
    let dur=puppy_motion_num_ms(clip,"durationMs");
    if t_ms>dur {cg_j_int(clip,"durationMs",t_ms);}
    let kf=j_object();
    cg_j_int(kf,"t",t_ms);
    if distance {j_add(kf,"distanceMm",cg_json_number(mm));}
    if has_angle {j_add(kf,"angle",cg_json_number(angle_nm));}
    if pos_arr {j_add(kf,"position",j_parse(j_encode(pos_arr)));}
    if rot_arr {j_add(kf,"rotation",j_parse(j_encode(rot_arr)));}
    let tr=puppy_motion_find_or_add_track(clip,j_string(mate,"id"),easing);
    puppy_motion_insert_keyframe_sorted(tr,t_ms,kf);
    puppy_motion_sweep_valid=0;
    return project;
}

fn puppy_motion_record_pose_key(project,t_ms) {
    let updated=j_parse(j_encode(project));
    let item=cad_project_item(updated);if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");
    let anims=puppy_motion_animations(data);
    if !anims || !pc_first(anims) {
        puppy_motion_create_clip(updated,"Clip 1",2000,12,1,0);
    }
    let clip=puppy_motion_active_clip(updated);
    if !clip {return 0;}
    let cid=j_string(clip,"id");
    let servo=pc_first(j_get(data,"actuators"));
    let count=0;
    while servo {
        if m_eq(j_string(servo,"type"),"servo") && j_get(servo,"homeDeg") {
            let deg_nm=cg_number(j_get(servo,"homeDeg"));
            if !cg_error {
                puppy_motion_set_keyframe(updated,cid,j_string(servo,"mateId"),t_ms,1,deg_nm,0,0,0,"smooth");
                count=count+1;
            }else {cg_error=0;}
        }
        servo=load64(servo+24);
    }
    let mate=pc_first(j_get(data,"mates"));
    while mate {
        let distance=j_get(j_get(mate,"electricDrive"),"positionMm");
        if distance {
            if !puppy_motion_set_keyframe(updated,cid,j_string(mate,"id"),t_ms,0,0,0,0,distance,"smooth") {
                return puppy_title(project,"Cannot keyframe this electric slider");
            }
            count=count+1;
        }
        mate=load64(mate+24);
    }
    if !count {return puppy_title(project,"No drives to keyframe");}
    puppy_push(updated);
    if puppy_motion_col_on {puppy_motion_sweep_clip(updated,clip,9,puppy_motion_limits_on);}
    return puppy_title(updated,m_cat("Keyframed ",m_cat(m_int(count),m_cat(" drives @ ",puppy_motion_format_secs(t_ms)))));
}

// --- GUI panel drawing ---
fn puppy_motion_track_label(data,tr) {
    let mid=j_string(tr,"mateId");
    let mate=pc_find(j_get(data,"mates"),mid);
    if !mate {return mid;}
    let name=j_string(mate,"name");if !m_len(name) {name=mid;}
    let lim=m_take(16);
    if puppy_motion_mate_limits(mate,lim) {
        if m_eq(j_string(mate,"type"),"prismatic") {
            return m_cat(name,m_cat(" [",m_cat(puppy_motion_format_mm(load64(lim)),m_cat("..",m_cat(puppy_motion_format_mm(load64(lim+8))," mm]")))));
        }
        let lo=puppy_motion_format_deg(load64(lim));
        let hi=puppy_motion_format_deg(load64(lim+8));
        return m_cat(name,m_cat(" [",m_cat(lo,m_cat("..",m_cat(hi,"]")))));
    }
    return name;
}

fn puppy_motion_panel_draw(pw_px,ph_px) {
    if !puppy_motion_open {return 1;}
    let project=puppy_project_ro();
    if !puppy_motion_available(project) {return 1;}
    let r=m_take(32);if !puppy_motion_panel_rect(r) {return 1;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    let rgb=puppy_ui_framebuffer(pw*ph*4);if !rgb {return 0;}
    if veh_driving {
        veh_drive_panel(rgb,pw,ph);
        return puppy_motion_blit(rgb,pw,ph,px,py,pw_px,ph_px,w,h);
    }

    let data=j_get(cad_project_item(project),"data");
    let clip=puppy_motion_active_clip(project);
    if veh_is_clip(clip) {
        veh_panel(project,rgb,pw,ph,0,0);
        return puppy_motion_blit(rgb,pw,ph,px,py,pw_px,ph_px,w,h);
    }
    let dur=2000;let fps=12;let looping=1;
    let clip_name="No Clips";
    if clip {
        clip_name=m_cat(j_string(clip,"name")," v");
        dur=puppy_motion_num_ms(clip,"durationMs");if dur<=0 {dur=2000;}
        fps=puppy_motion_num_ms(clip,"fps");if fps<=0 {fps=60;}
        if j_get(clip,"loop") && !j_value(j_get(clip,"loop")) {looping=0;}
    }

    // Background & top border
    puppy_ui_rect(rgb,pw,ph,0,0,pw,ph,22,32,36);
    puppy_ui_rect(rgb,pw,ph,0,0,pw,1,60,86,88);
    // Header band (y=1..36)
    puppy_ui_rect(rgb,pw,ph,0,1,pw,35,29,43,48);
    puppy_ui_rect(rgb,pw,ph,0,36,pw,1,48,68,72);

    // Clip dropdown button (x=8..126)
    let br=44;let bg=62;let bb=66;if puppy_motion_hover==1 {br=58;bg=82;bb=86;}
    puppy_ui_rect(rgb,pw,ph,8,5,118,26,68,94,96);
    puppy_ui_rect(rgb,pw,ph,9,6,116,24,br,bg,bb);
    puppy_ui_clipped_text(rgb,pw,ph,14,23,clip_name,12,121,puppy_toolbar_font,236);

    // + Clip button (130..178)
    br=38;bg=56;bb=60;if puppy_motion_hover==2 {br=54;bg=78;bb=82;}
    puppy_ui_rect(rgb,pw,ph,130,5,48,26,62,86,88);
    puppy_ui_rect(rgb,pw,ph,131,6,46,24,br,bg,bb);
    puppy_ui_text(rgb,pw,ph,134,23,"+Clip",176);

    // + Key button (182..228)
    br=38;bg=56;bb=60;if puppy_motion_hover==3 {br=54;bg=78;bb=82;}
    puppy_ui_rect(rgb,pw,ph,182,5,46,26,62,86,88);
    puppy_ui_rect(rgb,pw,ph,183,6,44,24,br,bg,bb);
    puppy_ui_text(rgb,pw,ph,186,23,"+Key",226);

    // Transport buttons: Rewind (234..258), Play/Pause (262..294), Step (298..322), Loop (326..366)
    br=38;bg=56;bb=60;if puppy_motion_hover==4 {br=56;bg=80;bb=84;}
    puppy_ui_rect(rgb,pw,ph,234,5,24,26,br,bg,bb);
    puppy_motion_draw_step_icon(rgb,pw,ph,246,18,-1,220,236,232);

    let pr=46;let pg=82;let pb=76;let ir=230;let ig=248;let ib=240;
    if puppy_motion_playing {pr=118;pg=196;pb=166;ir=18;ig=30;ib=32;}
    else if puppy_motion_hover==5 {pr=62;pg=108;pb=98;}
    puppy_ui_rect(rgb,pw,ph,262,5,32,26,pr,pg,pb);
    puppy_motion_draw_play_icon(rgb,pw,ph,278,18,puppy_motion_playing,ir,ig,ib);

    br=38;bg=56;bb=60;if puppy_motion_hover==6 {br=56;bg=80;bb=84;}
    puppy_ui_rect(rgb,pw,ph,298,5,24,26,br,bg,bb);
    puppy_motion_draw_step_icon(rgb,pw,ph,310,18,1,220,236,232);

    if looping {
        puppy_ui_rect(rgb,pw,ph,326,5,40,26,118,196,166);
        puppy_ui_rect(rgb,pw,ph,327,6,38,24,42,74,68);
    }else {
        br=36;bg=50;bb=54;if puppy_motion_hover==7 {br=50;bg=70;bb=74;}
        puppy_ui_rect(rgb,pw,ph,326,5,40,26,br,bg,bb);
    }
    puppy_ui_text(rgb,pw,ph,331,23,"Loop",364);

    // Time & FPS readout
    let t_short=m_cat(puppy_motion_format_num_secs(puppy_motion_time_ms),m_cat("/",puppy_motion_format_secs(dur)));
    let t_str=m_cat(t_short,m_cat(" · ",m_cat(m_int(fps),"fps")));
    let lx_btn=pw-212;let cx_btn=pw-132;let x_btn=pw-32;
    if pw>=640 {
        puppy_ui_tinted_text(rgb,pw,ph,372,23,t_str,lx_btn-6,puppy_toolbar_font,212);
    }else {
        puppy_ui_tinted_text(rgb,pw,ph,372,23,t_short,lx_btn-6,puppy_toolbar_font,212);
    }

    // Right toggle pills: Limits (74px), Collide (94px), Close X (24px)
    if puppy_motion_limits_on {
        puppy_ui_rect(rgb,pw,ph,lx_btn,5,74,26,118,196,166);
        puppy_ui_rect(rgb,pw,ph,lx_btn+1,6,72,24,42,74,68);
        puppy_ui_text(rgb,pw,ph,lx_btn+6,23,"Limits",lx_btn+71);
    }else {
        br=36;bg=50;bb=54;if puppy_motion_hover==8 {br=50;bg=70;bb=74;}
        puppy_ui_rect(rgb,pw,ph,lx_btn,5,74,26,br,bg,bb);
        puppy_ui_tinted_text(rgb,pw,ph,lx_btn+6,23,"Limits",lx_btn+71,puppy_toolbar_font,155);
    }

    if puppy_motion_col_on {
        puppy_ui_rect(rgb,pw,ph,cx_btn,5,94,26,118,196,166);
        puppy_ui_rect(rgb,pw,ph,cx_btn+1,6,92,24,42,74,68);
        puppy_ui_text(rgb,pw,ph,cx_btn+6,23,"Collide",cx_btn+76);
        let dr=74;let dg=196;let db=122;
        if puppy_motion_sweep_valid && (puppy_motion_sweep_hits>0 || puppy_motion_sweep_problem==2) {dr=224;dg=82;db=82;}
        else if puppy_motion_sweep_valid && (puppy_motion_sweep_problem || puppy_motion_sweep_min_nm<2000000) {dr=236;dg=170;db=62;}
        puppy_ui_rect(rgb,pw,ph,cx_btn+79,14,8,8,dr,dg,db);
    }else {
        br=36;bg=50;bb=54;if puppy_motion_hover==9 {br=50;bg=70;bb=74;}
        puppy_ui_rect(rgb,pw,ph,cx_btn,5,94,26,br,bg,bb);
        puppy_ui_tinted_text(rgb,pw,ph,cx_btn+6,23,"Collide",cx_btn+90,puppy_toolbar_font,155);
    }

    br=42;bg=58;bb=62;if puppy_motion_hover==10 {br=112;bg=54;bb=58;}
    puppy_ui_rect(rgb,pw,ph,x_btn,5,24,26,br,bg,bb);
    puppy_ui_text(rgb,pw,ph,x_btn+7,23,"x",x_btn+22);

    // Track table layout
    let tx0=196;let tx1=pw-14;if tx0>pw/2 {tx0=140;}
    let tw=tx1-tx0;if tw<40 {tw=40;}
    puppy_ui_rect(rgb,pw,ph,tx0-1,37,1,ph-37,46,66,70);

    // Time ruler (y=37..60)
    puppy_ui_rect(rgb,pw,ph,0,37,pw,23,25,36,40);
    puppy_ui_rect(rgb,pw,ph,0,60,pw,1,46,66,70);
    puppy_ui_tinted_text(rgb,pw,ph,12,54,"Mate / Track",tx0-8,puppy_toolbar_font,168);
    let q_idx=0;
    while q_idx<=4 {
        let rx=tx0+(q_idx*tw)/4;
        if rx<tx1 {puppy_ui_rect(rgb,pw,ph,rx,40,1,20,56,78,82);}
        let ql=puppy_motion_format_secs((q_idx*dur)/4);
        let qx=rx+3;if q_idx==4 {qx=rx-38;}
        puppy_ui_tinted_text(rgb,pw,ph,qx,53,ql,tx1,puppy_toolbar_font,160);
        q_idx=q_idx+1;
    }

    // Track lanes (up to 5 visible tracks between y=61..ph-29)
    let sweep_y=ph-28;
    let visible_slots=(sweep_y-61)/24;if visible_slots<1 {visible_slots=1;}
    let tracks=0;let track_total=0;
    if clip {tracks=j_get(clip,"tracks");track_total=cg_j_count(tracks);}
    if puppy_motion_track_scroll<0 {puppy_motion_track_scroll=0;}
    if puppy_motion_track_scroll>track_total-visible_slots {
        puppy_motion_track_scroll=track_total-visible_slots;
        if puppy_motion_track_scroll<0 {puppy_motion_track_scroll=0;}
    }

    let slot=0;
    while slot<visible_slots {
        let ry=61+slot*24;
        if slot%2==1 {puppy_ui_rect(rgb,pw,ph,0,ry,pw,24,25,35,39);}
        puppy_ui_rect(rgb,pw,ph,0,ry+23,pw,1,34,48,52);
        let ti=puppy_motion_track_scroll+slot;
        let tr=0;
        if tracks && ti<track_total {
            tr=pc_first(tracks);let k=0;while tr && k<ti {tr=load64(tr+24);k=k+1;}
        }
        if tr {
            let tlabel=puppy_motion_track_label(data,tr);
            puppy_ui_clipped_text(rgb,pw,ph,12,ry+17,tlabel,12,tx0-8,puppy_toolbar_font,220);
            puppy_ui_rect(rgb,pw,ph,tx0,ry+12,tw,1,46,66,70);
            let kfs=j_get(tr,"keyframes");
            if kfs && pc_first(kfs) {
                let first_t=puppy_motion_num_ms(pc_first(kfs),"t");
                let last_kf=pc_first(kfs);
                while load64(last_kf+24) {last_kf=load64(last_kf+24);}
                let last_t=puppy_motion_num_ms(last_kf,"t");
                let sx0=tx0+(first_t*tw)/dur;let sx1=tx0+(last_t*tw)/dur;
                if sx1>sx0 {puppy_ui_rect(rgb,pw,ph,sx0,ry+10,sx1-sx0,4,56,112,102);}
                let kf=pc_first(kfs);
                while kf {
                    let tk=puppy_motion_num_ms(kf,"t");
                    let kx=tx0+(tk*tw)/dur;
                    if cg_abs(tk-puppy_motion_time_ms)<=(dur/60+10) {
                        puppy_motion_draw_diamond(rgb,pw,ph,kx,ry+12,5,235,248,242);
                    }else {
                        puppy_motion_draw_diamond(rgb,pw,ph,kx,ry+12,4,143,217,184);
                    }
                    kf=load64(kf+24);
                }
            }
        }
        slot=slot+1;
    }

    // Bottom Collision Sweep lane (y = sweep_y .. ph)
    puppy_ui_rect(rgb,pw,ph,0,sweep_y,pw,1,52,74,78);
    puppy_ui_rect(rgb,pw,ph,0,sweep_y+1,pw,ph-sweep_y-1,26,37,42);
    puppy_ui_tinted_text(rgb,pw,ph,12,sweep_y+19,"Collision Sweep",tx0-8,puppy_toolbar_font,205);
    if puppy_motion_col_on && puppy_motion_sweep_valid && puppy_motion_sweep_count>0 && puppy_motion_sweep_buf {
        let n=puppy_motion_sweep_count;let i=0;
        while i<n {
            let sx0=tx0+(i*tw)/n;let sx1=tx0+((i+1)*tw)/n;
            let st=load64(puppy_motion_sweep_buf+i*8);
            let sr=61;let sg=133;let sb=92;
            if st==1 {sr=216;sg=158;sb=52;}
            else if st==2 {sr=204;sg=74;sb=74;}
            if sx1>sx0 {puppy_ui_rect(rgb,pw,ph,sx0,sweep_y+8,sx1-sx0,11,sr,sg,sb);}
            i=i+1;
        }
        let smsg="";
        if puppy_motion_sweep_problem==2 {smsg="Sweep incomplete";}
        else if puppy_motion_sweep_hits>0 {
            let suffix=" pairs)";if puppy_motion_sweep_hits==1 {suffix=" pair)";}
            smsg=m_cat("Collision @ ",m_cat(puppy_motion_format_secs(puppy_motion_sweep_worst_ms),m_cat(" (",m_cat(m_int(puppy_motion_sweep_hits),suffix))));
        }else if puppy_motion_sweep_problem {smsg="Clearance or cable check failed";}
        else if puppy_motion_sweep_min_nm>=1000000000000 {smsg="No interfering pairs";}
        else {
            smsg=m_cat("Smallest measured gap ",m_cat(puppy_motion_format_mm(puppy_motion_sweep_min_nm)," mm"));
        }
        puppy_ui_text(rgb,pw,ph,tx0+8,sweep_y+18,smsg,tx1);
    }else {
        puppy_ui_rect(rgb,pw,ph,tx0,sweep_y+8,tw,11,42,58,62);
        let hint="Click Collide:ON to sweep";
        if puppy_motion_col_on {hint="Sweep ready";}
        puppy_ui_tinted_text(rgb,pw,ph,tx0+8,sweep_y+18,hint,tx1,puppy_toolbar_font,162);
    }

    // Playhead vertical line + top cap
    let hx=tx0+(puppy_motion_time_ms*tw)/dur;
    if hx<tx0 {hx=tx0;}if hx>tx1 {hx=tx1;}
    puppy_ui_rect(rgb,pw,ph,hx-4,40,9,6,143,217,184);
    puppy_ui_rect(rgb,pw,ph,hx-2,46,5,3,143,217,184);
    puppy_ui_rect(rgb,pw,ph,hx,49,2,ph-50,143,217,184);

    return puppy_motion_blit(rgb,pw,ph,px,py,pw_px,ph_px,w,h);
}
fn puppy_motion_blit(rgb,pw,ph,px,py,pw_px,ph_px,w,h) {
    if !puppy_motion_tex {
        puppy_motion_tex=render_rgba_texture(puppy_device);
        if !puppy_motion_tex {return 0;}
    }
    puppy_ui_upload(puppy_motion_tex,rgb,pw,ph);
    let x0=px*pw_px/w;let x1=(px+pw)*pw_px/w;
    let y0=ph_px-(py+ph)*ph_px/h;let y1=ph_px-py*ph_px/h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_motion_tex,x0,y0,x1-x0,y1-y0);
}

// --- GUI toggling, scrubbing & playback ---
fn puppy_motion_open_clip_id(project,clip_id) {
    if !puppy_motion_available(project) {return 0;}
    let data=j_get(cad_project_item(project),"data");
    let anims=puppy_motion_animations(data);
    let i=0;let c=pc_first(anims);
    while c {
        if m_eq(j_string(c,"id"),clip_id) {puppy_motion_clip_idx=i;c=0;}
        else {c=load64(c+24);i=i+1;}
    }
    puppy_netlist_open=0;puppy_sch_open=0;puppy_pcb_open=0;
    puppy_motion_open=1;puppy_motion_playing=0;puppy_motion_time_ms=0;
    puppy_motion_sweep_valid=0;
    let clip=puppy_motion_active_clip(project);
    if clip && !veh_is_clip(clip) && puppy_motion_col_on {puppy_motion_sweep_clip(project,clip,9,puppy_motion_limits_on);}
    puppy_motion_apply_preview(project);
    puppy_toolbar_dirty=1;
    if clip {return puppy_title(project,m_cat("Motion: ",j_string(clip,"name")));}
    return 1;
}

fn puppy_motion_toggle(project) {
    if !puppy_motion_available(project) {return 0;}
    if puppy_motion_open {
        puppy_motion_open=0;puppy_motion_playing=0;puppy_motion_scrubbing=0;
        puppy_motion_restore_preview(project);
        puppy_toolbar_dirty=1;
        return puppy_title(project,"Motion closed");
    }
    puppy_netlist_open=0;puppy_sch_open=0;puppy_pcb_open=0;
    puppy_motion_open=1;puppy_motion_playing=0;puppy_motion_time_ms=0;
    puppy_motion_sweep_valid=0;
    let clip=puppy_motion_active_clip(project);
    if clip && !veh_is_clip(clip) && puppy_motion_col_on {puppy_motion_sweep_clip(project,clip,9,puppy_motion_limits_on);}
    if clip {puppy_motion_apply_preview(project);}
    puppy_toolbar_dirty=1;
    return puppy_title(project,"Motion timeline opened");
}

fn puppy_motion_hit_id(lx,ly,pw,ph) {
    if ly>=5 && ly<31 {
        if lx>=8 && lx<126 {return 1;}
        if lx>=130 && lx<178 {return 2;}
        if lx>=182 && lx<228 {return 3;}
        if lx>=234 && lx<258 {return 4;}
        if lx>=262 && lx<294 {return 5;}
        if lx>=298 && lx<322 {return 6;}
        if lx>=326 && lx<366 {return 7;}
        if lx>=pw-212 && lx<pw-138 {return 8;}
        if lx>=pw-132 && lx<pw-38 {return 9;}
        if lx>=pw-32 && lx<pw-8 {return 10;}
    }
    if ly>=37 && ly<ph {
        let tx0=196;if tx0>pw/2 {tx0=140;}
        if lx>=tx0-6 && lx<pw-8 {return 20;}
    }
    return 0;
}

fn puppy_motion_scrub_to_x(project,lx,pw) {
    let clip=puppy_motion_active_clip(project);
    if !clip {return 0;}
    let dur=puppy_motion_num_ms(clip,"durationMs");if dur<=0 {dur=2000;}
    let tx0=196;if tx0>pw/2 {tx0=140;}
    let tx1=pw-14;let tw=tx1-tx0;if tw<40 {tw=40;}
    let clamped=puppy_limit(lx,tx0,tx1);
    puppy_motion_time_ms=((clamped-tx0)*dur)/tw;
    puppy_motion_apply_preview(project);
    return 1;
}

fn puppy_motion_event(event) {
    if !puppy_motion_open {return 0;}
    let project=puppy_project_ro();
    if !puppy_motion_available(project) {return 0;}
    let kind=gui_event_kind(event);
    let r=m_take(32);if !puppy_motion_panel_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);

    if veh_driving {return veh_drive_pointer(event,r);}
    if veh_is_clip(puppy_motion_active_clip(project)) {return veh_panel_event(project,event,r);}
    if puppy_motion_scrubbing {
        if kind==GUI_MOUSE_MOVE {
            puppy_motion_scrub_to_x(project,gui_event_x(event)-px,pw);
            return 1;
        }
        if kind==GUI_MOUSE_UP && gui_event_button(event)==1 {
            puppy_motion_scrub_to_x(project,gui_event_x(event)-px,pw);
            puppy_motion_scrubbing=0;
            return 1;
        }
    }

    if kind==GUI_KEY_DOWN && gui_event_code(event)==32 && !puppy_number_text && !puppy_search_active {
        let clip=puppy_motion_active_clip(project);
        if clip {
            puppy_motion_playing=!puppy_motion_playing;
            puppy_motion_last_tick=gui_ticks();
            return 1;
        }
    }

    let mx=puppy_pointer_x;let my=puppy_pointer_y;
    if kind==GUI_MOUSE_MOVE {
        if mx>=px && mx<px+pw && my>=py && my<py+ph {
            puppy_motion_hover=puppy_motion_hit_id(mx-px,my-py,pw,ph);
            return 1;
        }
        if puppy_motion_hover {puppy_motion_hover=0;return 1;}
        return 0;
    }

    if kind==GUI_WHEEL && mx>=px && mx<px+pw && my>=py && my<py+ph {
        puppy_motion_track_scroll=puppy_motion_track_scroll-gui_event_dy(event);
        if puppy_motion_track_scroll<0 {puppy_motion_track_scroll=0;}
        return 1;
    }

    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 && mx>=px && mx<px+pw && my>=py && my<py+ph {
        let hid=puppy_motion_hit_id(mx-px,my-py,pw,ph);
        let clip=puppy_motion_active_clip(project);
        if hid==10 {
            puppy_motion_open=0;puppy_motion_playing=0;puppy_motion_scrubbing=0;
            puppy_motion_restore_preview(project);puppy_toolbar_dirty=1;
            return puppy_title(project,"Motion closed");
        }
        if hid==1 {
            let anims=puppy_motion_animations(j_get(cad_project_item(project),"data"));
            let n=cg_j_count(anims);
            if n>0 {
                puppy_motion_clip_idx=(puppy_motion_clip_idx+1)%n;
                puppy_motion_time_ms=0;puppy_motion_playing=0;puppy_motion_sweep_valid=0;
                clip=puppy_motion_active_clip(project);
                if clip && !veh_is_clip(clip) && puppy_motion_col_on {puppy_motion_sweep_clip(project,clip,9,puppy_motion_limits_on);}
                puppy_motion_apply_preview(project);
            }
            return 1;
        }
        if hid==2 {
            let updated=j_parse(j_encode(project));
            puppy_motion_create_clip(updated,"",2000,12,1,0);
            puppy_push(updated);
            puppy_motion_record_pose_key(updated,0);
            return 1;
        }
        if hid==3 {
            puppy_motion_record_pose_key(project,puppy_motion_time_ms);
            return 1;
        }
        if hid==4 && clip {
            puppy_motion_playing=0;puppy_motion_time_ms=0;
            puppy_motion_apply_preview(project);
            return 1;
        }
        if hid==5 && clip {
            puppy_motion_playing=!puppy_motion_playing;
            puppy_motion_last_tick=gui_ticks();
            return 1;
        }
        if hid==6 && clip {
            let dur=puppy_motion_num_ms(clip,"durationMs");if dur<=0 {dur=2000;}
            let fps=puppy_motion_num_ms(clip,"fps");if fps<=0 {fps=60;}
            let step=1000/fps;if step<16 {step=16;}
            puppy_motion_playing=0;
            puppy_motion_time_ms=puppy_motion_time_ms+step;
            if puppy_motion_time_ms>dur {puppy_motion_time_ms=0;}
            puppy_motion_apply_preview(project);
            return 1;
        }
        if hid==7 && clip {
            let updated=j_parse(j_encode(project));
            let uclip=puppy_motion_active_clip(updated);
            let cur=1;if j_get(uclip,"loop") && !j_value(j_get(uclip,"loop")) {cur=0;}
            cg_j_set(uclip,"loop",j_new(5,!cur));
            puppy_push(updated);
            return 1;
        }
        if hid==8 {
            puppy_motion_limits_on=!puppy_motion_limits_on;
            puppy_motion_sweep_valid=0;
            if clip && !veh_is_clip(clip) && puppy_motion_col_on {puppy_motion_sweep_clip(project,clip,9,puppy_motion_limits_on);}
            if clip {puppy_motion_apply_preview(project);}
            return 1;
        }
        if hid==9 {
            puppy_motion_col_on=!puppy_motion_col_on;
            if puppy_motion_col_on && clip {puppy_motion_sweep_clip(project,clip,9,puppy_motion_limits_on);}
            return 1;
        }
        if hid==20 && clip {
            puppy_motion_playing=0;puppy_motion_scrubbing=1;
            puppy_motion_scrub_to_x(project,mx-px,pw);
            return 1;
        }
        return 1;
    }
    return 0;
}

fn puppy_motion_tick() {
    if !puppy_motion_open || !puppy_motion_playing {return 0;}
    let project=puppy_project_ro();
    if veh_driving {return veh_drive_tick(project);}
    if !puppy_motion_available(project) {puppy_motion_playing=0;return 0;}
    let clip=puppy_motion_active_clip(project);
    if !clip {puppy_motion_playing=0;return 0;}
    let now=gui_ticks();
    let dt=now-puppy_motion_last_tick;
    let fps=puppy_motion_num_ms(clip,"fps");if fps<=0 {fps=60;}
    let step=1000/fps;if step<14 {step=14;}
    if puppy_embed_mode {step=14;}
    if dt<step {return 0;}
    let mark=m_mark();cg_begin();
    puppy_motion_last_tick=now;
    if veh_is_clip(clip) {dt=veh_time_step(puppy_limit(dt,1,300));}
    else if dt>100 {dt=100;}
    let dur=puppy_motion_num_ms(clip,"durationMs");if dur<=0 {dur=2000;}
    let looping=1;if j_get(clip,"loop") && !j_value(j_get(clip,"loop")) {looping=0;}
    puppy_motion_time_ms=puppy_motion_time_ms+dt;
    if puppy_motion_time_ms>dur {
        if looping {puppy_motion_time_ms=puppy_motion_time_ms%dur;}
        else {puppy_motion_time_ms=dur;puppy_motion_playing=0;}
    }
    puppy_motion_apply_preview(project);
    m_reset(mark);
    return 1;
}
