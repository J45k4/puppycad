// Browser WebAssembly entrypoints for non-blocking host-driven execution.

fn puppy_web_open(path) {
    puppy_web_mode=1;
    cg_begin();
    let source=puppy_load_pcad_source(path,1);
    if !source {
        if cg_error {puppy_error(cg_error);return 0;}
        puppy_file_format=puppy_path_format(path);
        if !puppy_editor_init(path,0,cad_project_new(puppy_new_name(path)),0) {return 0;}
        puppy_editor_step();
        return 1;
    }
    let report=cad_project_inspect_source(source);
    if !report {puppy_error(cg_error);return 0;}
    if !puppy_editor_init(path,source,j_get(report,"document"),report) {return 0;}
    puppy_editor_step();
    return 1;
}

fn puppy_web_step() {
    return puppy_editor_step();
}

fn puppy_web_has_unsaved() {
    return puppy_has_unsaved_changes();
}

fn puppy_web_save() {
    if !puppy_history {return 0;}
    puppy_save(cad_project_open(puppy_history+24));
    puppy_ed_dirty=1;
    puppy_editor_step();
    return 1;
}

fn puppy_web_export(out_path) {
    if !puppy_history || !out_path {return 0;}
    let text_ir=puppy_file_format==PUPPY_FILE_IR || puppy_path_is_ir(out_path);
    if !text_ir && puppy_ehist_checkpoint_count()==0 {
        let txt=puppy_history+24;
        return puppy_write(out_path,txt,m_len(txt));
    }
    let mark=m_mark();
    cg_begin();
    let project=cad_project_open(puppy_history+24);
    if !project {m_reset(mark);return 0;}
    puppy_ehist_inject_into_doc(project);
    let format=PUPPY_FILE_BINARY;if text_ir {format=PUPPY_FILE_IR;}
    let payload=puppy_serialize_document(project,format,0);
    if !payload {m_reset(mark);return 0;}
    let ok=puppy_write(out_path,load64(payload),load64(payload+8));
    m_reset(mark);
    return ok;
}

fn puppy_web_mark_dirty() {
    puppy_ed_dirty=1;
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_web_set_capture_opts(clean,studio,planes,grid,sketches,dims) {
    return puppy_capture_set_opts(clean,studio,planes,grid,sketches,dims);
}

fn puppy_web_orbit_step(dyaw_mdeg,dpitch_mdeg) {
    let mark=m_mark();cg_begin();
    let ok=puppy_camera_rotate(dyaw_mdeg,dpitch_mdeg);
    m_reset(mark);
    return ok;
}

fn puppy_web_draw_now() {
    let mark=m_mark();cg_begin();
    let ok=puppy_draw_frame(1);
    m_reset(mark);
    return ok;
}

fn puppy_web_close() {
    puppy_editor_cleanup();
    return 0;
}

fn puppy_web_last_error() {
    if gui_error {return gui_error;}
    if cg_error {return cg_error;}
    return "";
}

fn puppy_web_sync_doc(path,author_is_agent,label_ptr) {
    if !path || !puppy_history {return 0;}
    let mark=m_mark();
    cg_begin();
    let raw=puppy_read_bytes(path);
    if !raw {m_reset(mark);return 0;}
    let ptr=load64(raw);
    let new_doc=0;
    let format=puppy_input_format(raw,path);
    if format!=PUPPY_FILE_JSON {
        new_doc=puppy_raw_document(raw,format);
    }else {
        let rep=cad_project_inspect_source(ptr);
        if rep {new_doc=j_get(rep,"document");}
    }
    if !new_doc {m_reset(mark);return 0;}
    if j_get(new_doc,"editHistory") {puppy_j_remove(new_doc,"editHistory");}
    let clean_snap=puppy_snapshot(j_encode(new_doc));
    m_reset(mark);
    if !clean_snap {return 0;}

    // The preview retains bindings into the old read-only document.
    if puppy_product_view {puppy_product_leave();}
    // Free cached read-only document state before rebuilding geometry in WASM memory
    if puppy_ro_state {
        m_free_state(puppy_ro_state);
        puppy_ro_state=0;puppy_ro_doc=0;puppy_ro_hist=0;puppy_ro_gen=-1;
    }

    let mark2=m_mark();
    cg_begin();
    let clean_doc=cad_project_open(clean_snap+24);
    if !clean_doc {puppy_drop(clean_snap);m_reset(mark2);return 0;}
    puppy_keep_camera=1;
    let ok=puppy_refresh(clean_doc);
    puppy_keep_camera=0;
    if !ok {puppy_drop(clean_snap);m_reset(mark2);return 0;}
    puppy_ehist_pending_author=(author_is_agent!=0);
    if puppy_ehist_pending_label {puppy_drop(puppy_ehist_pending_label);puppy_ehist_pending_label=0;}
    let lbl="Remote update";
    if label_ptr && m_len(label_ptr) {lbl=label_ptr;}
    puppy_ehist_pending_label=puppy_snapshot(lbl);
    puppy_push(clean_doc);
    puppy_drop(clean_snap);
    puppy_saved_history=puppy_history;
    puppy_ed_dirty=1;puppy_toolbar_dirty=1;puppy_tree_dirty=1;puppy_pcb_sync_pending=1;
    puppy_title(clean_doc,lbl);
    m_reset(mark2);
    return 1;
}

fn puppy_web_doc_gen() {return puppy_doc_gen;}
fn puppy_web_project_path() {return puppy_path;}

fn puppy_web_last_edit_label() {
    let nd=puppy_ehist_find_node(puppy_ehist_active_id);
    if nd && load64(nd+24) {return load64(nd+24)+24;}
    return "Edited";
}

fn puppy_web_project_summary() {
    let nd=puppy_ehist_find_node(puppy_ehist_active_id);
    if nd && load64(nd+32) {return load64(nd+32)+24;}
    return "";
}

fn puppy_web_project_domain() {
    let p=puppy_project_ro();
    if !p {return "3d";}
    let has_3d=0;let has_pcb=0;
    if cad_project_is_studio(p) {
        if cg_j_count(j_get(p,"parts"))>0 {has_3d=1;}
        let el=j_get(p,"electrical");
        if el && cg_j_count(j_get(el,"boards"))>0 {has_pcb=1;}
    }else {
        if cg_j_count(j_get(p,"items"))>0 {has_3d=1;}
        let el=j_get(p,"electrical");
        if el && cg_j_count(j_get(el,"boards"))>0 {has_pcb=1;}
    }
    if has_3d && has_pcb {return "3d+pcb";}
    if has_pcb {return "pcb";}
    return "3d";
}

fn puppy_web_active_view() {
    if puppy_pcb_open {
        if puppy_pcb_view_3d {return "pcb3d";}
        return "pcb2d";
    }
    if puppy_sch_open {return "circuit";}
    if puppy_sketch {return "sketch";}
    return "3d";
}

fn puppy_web_set_embed_mode(enabled) {
    puppy_embed_mode=(enabled!=0);
    puppy_capture_clean=(enabled!=0);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_bg_rgb(r,g,b,is_light) {
    puppy_custom_bg=1;
    puppy_custom_bg_r=puppy_limit(r,0,255);
    puppy_custom_bg_g=puppy_limit(g,0,255);
    puppy_custom_bg_b=puppy_limit(b,0,255);
    puppy_studio_bg=(is_light!=0);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_grid(enabled) {
    puppy_capture_grid=(enabled!=0);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_fit() {
    let mark=m_mark();cg_begin();
    puppy_fit();
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_standard_view(face) {
    let mark=m_mark();cg_begin();
    puppy_standard_view(face);
    render_orbit_fit(puppy_orbit);
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_camera_angles(yaw_mdeg,pitch_mdeg,roll_mdeg) {
    let mark=m_mark();cg_begin();
    puppy_camera_set_angles(yaw_mdeg,pitch_mdeg,roll_mdeg);
    render_orbit_fit(puppy_orbit);
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_ortho(ortho) {
    if puppy_orbit {render_orbit_set_ortho(puppy_orbit,ortho!=0);}
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_is_ortho() {
    return puppy_is_ortho();
}

fn puppy_web_zoom(delta) {
    if puppy_orbit && puppy_device {
        let mark=m_mark();cg_begin();
        let win=load64(puppy_device);
        let w=gui_width(win);let h=gui_height(win);
        render_orbit_zoom_wheel(puppy_orbit,puppy_view,delta,w/2,h/2,w,h,0);
        m_reset(mark);
    }
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_picked_label() {
    if puppy_embed_picked_name {return puppy_embed_picked_name+24;}
    return "";
}

fn puppy_web_clear_pick() {
    puppy_embed_clear_pick();
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_anim_count() {
    let mark=m_mark();cg_begin();
    let project=puppy_project_ro();
    let n=0;
    if puppy_motion_available(project) {
        let anims=puppy_motion_animations(j_get(cad_project_item(project),"data"));
        n=cg_j_count(anims);
    }
    m_reset(mark);
    return n;
}

fn puppy_web_anim_at(project,idx) {
    if !puppy_motion_available(project) || idx<0 {return 0;}
    let anims=puppy_motion_animations(j_get(cad_project_item(project),"data"));
    let node=pc_first(anims);let i=0;
    while node && i<idx {node=load64(node+24);i=i+1;}
    return node;
}

fn puppy_web_anim_name(idx) {
    let mark=m_mark();cg_begin();
    let clip=puppy_web_anim_at(puppy_project_ro(),idx);
    if puppy_web_str_buf {puppy_drop(puppy_web_str_buf);puppy_web_str_buf=0;}
    if clip {
        let nm=j_string(clip,"name");
        if nm && m_len(nm) {puppy_web_str_buf=puppy_snapshot(nm);}
    }
    m_reset(mark);
    if puppy_web_str_buf {return puppy_web_str_buf+24;}
    return "";
}

fn puppy_web_anim_duration_ms(idx) {
    let mark=m_mark();cg_begin();
    let clip=puppy_web_anim_at(puppy_project_ro(),idx);
    let dur=0;
    if clip {dur=puppy_motion_num_ms(clip,"durationMs");}
    m_reset(mark);
    return dur;
}

fn puppy_web_anim_set(idx,time_ms,playing) {
    let mark=m_mark();cg_begin();
    let project=puppy_project_ro();
    let ok=0;
    if puppy_motion_available(project) {
        let anims=puppy_motion_animations(j_get(cad_project_item(project),"data"));
        let n=cg_j_count(anims);
        if idx>=0 && idx<n {
            puppy_motion_open=1;
            puppy_motion_clip_idx=idx;
            puppy_motion_time_ms=time_ms;
            puppy_motion_playing=(playing!=0);
            puppy_motion_last_tick=gui_ticks();
            puppy_motion_apply_preview(project);
            puppy_ed_dirty=1;
            ok=1;
        }
    }
    m_reset(mark);
    return ok;
}

fn puppy_web_anim_stop() {
    let mark=m_mark();cg_begin();
    let project=puppy_project_ro();
    puppy_motion_playing=0;
    puppy_motion_time_ms=0;
    if veh_preview_scene || puppy_motion_fast_sim || !puppy_motion_rewind(project) {
        puppy_motion_restore_preview(project);
    }
    puppy_motion_open=0;
    if puppy_explode_scale {puppy_explode_apply(project);}
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_anim_time_ms() {
    return puppy_motion_time_ms;
}

fn puppy_web_anim_playing() {
    return puppy_motion_playing;
}

fn puppy_web_part_count() {
    return puppy_vis_mask_n;
}

fn puppy_web_part_catalog_json() {
    if puppy_catalog {return puppy_catalog+24;}
    return "[]";
}

fn puppy_web_part_name(idx) {
    let mark=m_mark();cg_begin();
    if puppy_web_str_buf {puppy_drop(puppy_web_str_buf);puppy_web_str_buf=0;}
    if puppy_catalog && idx>=0 && idx<puppy_vis_mask_n {
        let entry=pc_first(j_parse(puppy_catalog+24));let i=0;
        while entry && i<idx {entry=load64(entry+24);i=i+1;}
        if entry {
            let nm=j_string(entry,"id");
            if nm && m_len(nm) {puppy_web_str_buf=puppy_snapshot(nm);}
        }
    }
    m_reset(mark);
    if puppy_web_str_buf {return puppy_web_str_buf+24;}
    return "";
}

fn puppy_web_part_set_vis_raw(idx,visible) {
    if !puppy_vis_mask || idx<0 || idx>=puppy_vis_mask_n {return 0;}
    store8(puppy_vis_mask+idx,visible!=0);
    return 1;
}

fn puppy_web_vis_commit() {
    if !puppy_vis_mask || puppy_vis_mask_n<=0 {return 0;}
    let any_hidden=0;let i=0;
    while i<puppy_vis_mask_n {
        if !load8(puppy_vis_mask+i) {any_hidden=1;}
        i=i+1;
    }
    puppy_vis_active=any_hidden;
    if !puppy_vis_active && !puppy_explode_scale && puppy_cables_dirty {
        let mark=m_mark();cg_begin();
        puppy_cables_upload(puppy_project_ro());
        puppy_cables_dirty=0;
        m_reset(mark);
    }
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_part_set_vis(idx,visible) {
    if !puppy_web_part_set_vis_raw(idx,visible) {return 0;}
    return puppy_web_vis_commit();
}

fn puppy_web_vis_reset() {
    if !puppy_vis_mask || puppy_vis_mask_n<=0 {return 0;}
    let i=0;
    while i<puppy_vis_mask_n {store8(puppy_vis_mask+i,1);i=i+1;}
    puppy_vis_active=0;
    if !puppy_explode_scale && puppy_cables_dirty {
        let mark=m_mark();cg_begin();
        puppy_cables_upload(puppy_project_ro());
        puppy_cables_dirty=0;
        m_reset(mark);
    }
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_vis_fit() {
    if (!puppy_vis_active && !puppy_explode_scale) || !puppy_vis_mask || !puppy_hover_part_boxes || puppy_hover_part_count<=0 {
        if puppy_mesh_bounds && puppy_orbit {
            let mark0=m_mark();cg_begin();
            render_orbit_frame_bounds(puppy_orbit,puppy_mesh_bounds,puppy_mesh_bounds+24);
            render_orbit_fit(puppy_orbit);
            puppy_hover_clear();
            m_reset(mark0);
            puppy_ed_dirty=1;
            return 1;
        }
        return puppy_web_fit();
    }
    let mark=m_mark();cg_begin();
    let any=0;
    let minx=0;let miny=0;let minz=0;let maxx=0;let maxy=0;let maxz=0;
    let n=puppy_vis_mask_n;if puppy_hover_part_count<n {n=puppy_hover_part_count;}
    let i=0;
    while i<n {
        if load8(puppy_vis_mask+i) {
            let pb=puppy_hover_part_boxes+i*64;
            if load64(pb+56)>load64(pb+48) {
                let ex=0;let ey=0;let ez=0;
                if puppy_explode_scale && puppy_explode_offsets && i<puppy_explode_n {
                    let eoff=puppy_explode_offsets+i*24;
                    ex=load64(eoff)*puppy_explode_scale/1000000;
                    ey=load64(eoff+8)*puppy_explode_scale/1000000;
                    ez=load64(eoff+16)*puppy_explode_scale/1000000;
                }
                let x0=load64(pb)+ex;let y0=load64(pb+8)+ey;let z0=load64(pb+16)+ez;
                let x1=load64(pb+24)+ex;let y1=load64(pb+32)+ey;let z1=load64(pb+40)+ez;
                if !any {
                    minx=x0;miny=y0;minz=z0;maxx=x1;maxy=y1;maxz=z1;any=1;
                }else {
                    if x0<minx {minx=x0;}if y0<miny {miny=y0;}if z0<minz {minz=z0;}
                    if x1>maxx {maxx=x1;}if y1>maxy {maxy=y1;}if z1>maxz {maxz=z1;}
                }
            }
        }
        i=i+1;
    }
    if any {
        let low=cg_v(minx,miny,minz);let high=cg_v(maxx,maxy,maxz);
        render_orbit_frame_bounds(puppy_orbit,low,high);
        render_orbit_fit(puppy_orbit);
        puppy_hover_clear();
    }else {
        puppy_fit();
    }
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_motion_limits(on) {
    puppy_motion_limits_on=(on!=0);
    puppy_motion_sweep_valid=0;
    return 1;
}

fn puppy_web_set_explode_offset(idx,dx_nm,dy_nm,dz_nm) {
    if puppy_vis_mask_n<=0 || idx<0 || idx>=puppy_vis_mask_n {return 0;}
    if !puppy_explode_offsets || puppy_explode_n!=puppy_vis_mask_n {
        if puppy_explode_offsets {syscall(11,puppy_explode_offsets,puppy_explode_n*24,0,0,0,0);}
        let bytes=puppy_vis_mask_n*24;
        let buf=alloc(bytes);
        if buf<=0 {puppy_explode_offsets=0;puppy_explode_n=0;return 0;}
        gui__zero(buf,bytes);
        puppy_explode_offsets=buf;puppy_explode_n=puppy_vis_mask_n;
    }
    let off=puppy_explode_offsets+idx*24;
    store64(off,dx_nm);store64(off+8,dy_nm);store64(off+16,dz_nm);
    return 1;
}

fn puppy_web_set_explode(scale_m) {
    let mark=m_mark();cg_begin();
    puppy_explode_scale=puppy_limit(scale_m,0,1000000);
    puppy_explode_apply(puppy_project_ro());
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}
