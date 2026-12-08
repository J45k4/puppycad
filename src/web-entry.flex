// Browser WebAssembly entrypoints for non-blocking host-driven execution.

fn puppy_web_open(path) {
    puppy_web_mode=1;
    cg_begin();
    let source=puppy_load_pcad_source(path);
    if !source {
        if cg_error {puppy_error(cg_error);return 0;}
        let start=0;let end=m_len(path);let i=0;
        while i<end {if load8(path+i)==47 {start=i+1;}i=i+1;}
        if end-start>=10 && m_eq(path+end-10,".pcad.json") {end=end-10;}
        else if end-start>=5 && (m_eq(path+end-5,".pcad") || m_eq(path+end-5,".json")) {end=end-5;}
        let name="Untitled";if end>start {name=m_slice(path+start,end-start);}
        puppy_file_binary=!puppy_path_is_json(path);
        if !puppy_editor_init(path,0,cad_project_new(name),0) {return 0;}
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
    cg_begin();
    let project=cad_project_open(puppy_history+24);
    if !project {return 0;}
    let payload=puppy_serialize_document(project,1);
    if !payload {return 0;}
    return puppy_write(out_path,load64(payload),load64(payload+8));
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
