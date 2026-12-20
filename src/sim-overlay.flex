// 3D viewport simulation overlays: Center-of-Gravity crosshair and
// shell-audit / beam-FEA stress heatmap part coloring.

global puppy_sov_cg_on=0;
global puppy_sov_cg_x=0;
global puppy_sov_cg_y=0;
global puppy_sov_cg_z=0;
global puppy_sov_cg_mesh=0;
global puppy_sov_color_on=0;
global puppy_sov_colors=0;

fn puppy_sov_clear() {
    puppy_sov_cg_on=0;
    puppy_sov_color_on=0;
    if puppy_sov_colors {puppy_drop(puppy_sov_colors);puppy_sov_colors=0;}
    return 1;
}

fn puppy_sov_close() {
    puppy_sov_clear();
    if puppy_sov_cg_mesh {render_mesh_close(puppy_sov_cg_mesh);puppy_sov_cg_mesh=0;}
    return 1;
}

// Smooth engineering heatmap: 0=blue -> 333=green -> 666=yellow -> 1000=red.
fn puppy_sov_heatmap_rgb(score) {
    if score<0 {score=0;}
    if score>1000 {score=1000;}
    let r=0;let g=0;let b=0;
    if score<333 {
        let t=score*255/333;
        r=43+(56-43)*t/255;
        g=108+(161-108)*t/255;
        b=176+(105-176)*t/255;
    }else if score<666 {
        let t=(score-333)*255/333;
        r=56+(236-56)*t/255;
        g=161+(201-161)*t/255;
        b=105+(75-105)*t/255;
    }else {
        let t=(score-666)*255/334;
        r=236+(229-236)*t/255;
        g=201+(62-201)*t/255;
        b=75+(62-75)*t/255;
    }
    return (r<<16)|(g<<8)|b;
}

fn puppy_sov_lookup_rgb(part_id,part_name,fallback_rgb) {
    if !puppy_sov_color_on || !puppy_sov_colors {return fallback_rgb;}
    let map=j_parse(puppy_sov_colors+24);
    if !map {return fallback_rgb;}
    let v=0;
    if m_len(part_id) {v=j_get(map,part_id);}
    if !v && m_len(part_name) {v=j_get(map,part_name);}
    if v && j_kind(v)==1 {return j_value(v);}
    return fallback_rgb;
}

fn puppy_sov_apply_cg(project) {
    puppy_sov_cg_on=0;
    let rep=puppy_mass_report(project,"",0,0);
    if !rep {return 0;}
    let cg=j_get(rep,"centerOfMassMm");
    if !cg || j_kind(cg)!=3 {cg=j_get(rep,"locatedCenterOfMassMm");}
    if !cg || j_kind(cg)!=3 {return 0;}
    let a=pc_first(cg);let b=0;let c=0;
    if a {b=load64(a+24);}if b {c=load64(b+24);}
    if !a || !b || !c {return 0;}
    puppy_sov_cg_x=cg_number(a);
    puppy_sov_cg_y=cg_number(b);
    puppy_sov_cg_z=cg_number(c);
    puppy_sov_cg_on=1;
    return 1;
}

fn puppy_sov_apply_audit(project) {
    if puppy_sov_colors {puppy_drop(puppy_sov_colors);puppy_sov_colors=0;}
    puppy_sov_color_on=0;
    let req=j_object();cg_j_text(req,"kind","shell_audit");
    let rep=puppy_sim_shell_audit(project,req);
    if !rep || !j_value(j_get(rep,"ok")) {return 0;}
    let map=j_object();
    let cp=pc_first(j_get(rep,"candidates"));
    while cp {
        let is_c=j_value(j_get(cp,"candidate"));
        let rgb=0x52606d;
        if is_c {
            let pct=cg_number_bounded(j_get(cp,"savingsPct"),1000000);
            if cg_error {cg_error=0;pct=50000000;}
            rgb=puppy_sov_heatmap_rgb(pct/100000);
        }
        let id=j_string(cp,"id");let nm=j_string(cp,"name");
        if m_len(id) {cg_j_int(map,id,rgb);}
        if m_len(nm) {cg_j_int(map,nm,rgb);}
        cp=load64(cp+24);
    }
    puppy_sov_colors=puppy_snapshot(j_encode(map));
    puppy_sov_color_on=1;
    return 1;
}

fn puppy_sov_apply_stress(project) {
    if puppy_sov_colors {puppy_drop(puppy_sov_colors);puppy_sov_colors=0;}
    puppy_sov_color_on=0;
    let req=j_object();cg_j_text(req,"kind","beam_fea");
    let rep=puppy_sim_beam_fea(project,req);
    if !rep || !j_value(j_get(rep,"converged")) {return 0;}
    let map=j_object();
    let max_u=1;
    let ep=pc_first(j_get(rep,"elements"));
    while ep {
        let sf=puppy_sim_num(ep,"safetyFactor",f64_from_i64(999));
        let u=0;if f64_gt(sf,cad_f64_pow10(-3)) {u=f64_to_i64_round(f64_div(f64_from_i64(1000),sf));}
        if u>max_u {max_u=u;}
        ep=load64(ep+24);
    }
    ep=pc_first(j_get(rep,"elements"));
    while ep {
        let sf=puppy_sim_num(ep,"safetyFactor",f64_from_i64(999));
        let u=0;if f64_gt(sf,cad_f64_pow10(-3)) {u=f64_to_i64_round(f64_div(f64_from_i64(1000),sf));}
        let score=(u*1000)/max_u;
        let rgb=puppy_sov_heatmap_rgb(score);
        let id=j_string(ep,"id");let nm=j_string(ep,"name");
        if m_len(id) {cg_j_int(map,id,rgb);}
        if m_len(nm) {cg_j_int(map,nm,rgb);}
        ep=load64(ep+24);
    }
    puppy_sov_colors=puppy_snapshot(j_encode(map));
    puppy_sov_color_on=1;
    return 1;
}

fn puppy_sov_draw_cg() {
    if !puppy_sov_cg_on {return 1;}
    if !puppy_sov_cg_mesh {
        puppy_sov_cg_mesh=puppy_colored_mesh();
        if !puppy_sov_cg_mesh {return 0;}
    }
    let rad_nm=puppy_limit(puppy_radius_mm()*180000,8000000,320000000);
    let dm=rad_nm/3;
    let x=puppy_sov_cg_x;let y=puppy_sov_cg_y;let z=puppy_sov_cg_z;
    let buf=m_take(15*32);let at=0;
    // Bold 3-axis crosshair (X red, Y green, Z blue) + gold diamond reticle.
    at=puppy_capture_emit_seg(buf,at,x-rad_nm,y,z,x+rad_nm,y,z,235,68,68);
    at=puppy_capture_emit_seg(buf,at,x,y-rad_nm,z,x,y+rad_nm,z,56,198,112);
    at=puppy_capture_emit_seg(buf,at,x,y,z-rad_nm,x,y,z+rad_nm,66,153,225);
    // Diamond loops in XY, XZ, YZ planes (high-contrast amber/gold).
    at=puppy_capture_emit_seg(buf,at,x+dm,y,z,x,y+dm,z,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x,y+dm,z,x-dm,y,z,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x-dm,y,z,x,y-dm,z,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x,y-dm,z,x+dm,y,z,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x+dm,y,z,x,y,z+dm,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x,y,z+dm,x-dm,y,z,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x-dm,y,z,x,y,z-dm,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x,y,z-dm,x+dm,y,z,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x,y+dm,z,x,y,z+dm,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x,y,z+dm,x,y-dm,z,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x,y-dm,z,x,y,z-dm,245,190,30);
    at=puppy_capture_emit_seg(buf,at,x,y,z-dm,x,y+dm,z,245,190,30);
    let verts=at/16;
    if !render_mesh_upload(puppy_sov_cg_mesh,buf,verts,0x88e8) {return 0;}
    // Draw crosshair on top so internal CG stays clearly visible inside solid parts.
    render_depth_test(puppy_device,0);
    let ok=puppy_draw_wire(puppy_sov_cg_mesh,1,1,0,verts);
    render_depth_test(puppy_device,1);
    return ok;
}
