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
    return puppy_camera_rotate(dyaw_mdeg,dpitch_mdeg);
}

fn puppy_web_draw_now() {
    return puppy_draw_frame(1);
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
