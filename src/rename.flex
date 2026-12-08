// Inline rename for Design tree records and the open .pcad project file.
global puppy_rename_mode=0;
global puppy_rename_label=0;
global puppy_path_owned=0;
global puppy_rename_box_x=0;
global puppy_rename_box_y=0;
global puppy_rename_box_w=0;
global puppy_rename_box_h=0;
global puppy_rename_text_x=0;

fn puppy_rename_close() {
    puppy_rename_mode=0;
    puppy_rename_box_w=0;puppy_rename_box_h=0;puppy_rename_text_x=0;
    if puppy_rename_label {puppy_drop(puppy_rename_label);puppy_rename_label=0;}
    return 1;
}
fn puppy_rename_drop_path() {
    if puppy_path_owned {puppy_drop(puppy_path_owned);puppy_path_owned=0;}
    return 1;
}
fn puppy_rename_trim(text) {
    let end=m_len(text);
    while end && load8(text+end-1)<=32 {end=end-1;}
    while end && load8(text)<=32 {text=text+1;end=end-1;}
    return m_slice(text,end);
}
fn puppy_path_base(path) {
    let base=path;let i=0;
    while load8(path+i) {if load8(path+i)==47 {base=path+i+1;}i=i+1;}
    return base;
}
fn puppy_path_dir(path) {
    let base=puppy_path_base(path);
    return m_slice(path,base-path);
}
fn puppy_path_is_json(path) {
    let n=m_len(path);
    return n>=5 && m_eq(path+n-5,".json");
}
fn puppy_path_is_pcad(path) {
    let n=m_len(path);
    return n>=5 && m_eq(path+n-5,".pcad");
}
fn puppy_path_stem(path) {
    let base=puppy_path_base(path);let n=m_len(base);
    if n>=10 && m_eq(base+n-10,".pcad.json") {n=n-10;}
    else if n>=5 && (m_eq(base+n-5,".pcad") || m_eq(base+n-5,".json")) {n=n-5;}
    return m_slice(base,n);
}
fn puppy_design_renameable(row) {
    if !row || !load64(row+24) {return 0;}
    let kind=load64(row+16);
    return m_eq(kind,"part") || m_eq(kind,"assembly") || m_eq(kind,"folder") || m_eq(kind,"sketch")
        || m_eq(kind,"extrude") || m_eq(kind,"revolve") || m_eq(kind,"loft")
        || m_eq(kind,"edgeFinish") || m_eq(kind,"chamfer") || m_eq(kind,"instance")
        || m_eq(kind,"mate") || m_eq(kind,"definition") || m_eq(kind,"subassembly")
        || m_eq(kind,"feature") || m_eq(kind,"sheet")
        || m_eq(kind,"electrical") || m_eq(kind,"board") || m_eq(kind,"schematic")
        || m_eq(kind,"net") || m_eq(kind,"net_class");
}
fn puppy_rename_prompt_text() {
    if puppy_rename_label {return puppy_rename_label+24;}
    if puppy_rename_mode==2 {return "Rename file";}
    if puppy_rename_mode==3 {return "Save as";}
    if puppy_rename_mode==4 {return "New project";}
    if puppy_rename_mode==5 {return "Save as binary";}
    if puppy_rename_mode==6 {return "Save as JSON";}
    return "Rename";
}
fn puppy_rename_item_begin(project,row) {
    if !puppy_design_renameable(row) {return puppy_title(project,"Select an item to rename");}
    puppy_rename_close();
    puppy_design_open=1;puppy_tree_open=0;puppy_design_focus=1;
    puppy_design_select(load64(row+8));
    let rows=puppy_design_rows(project);let count=cg_count(rows);let i=0;
    while i<count && !m_eq(load64(cg_at(rows,i)+8),load64(row+8)) {i=i+1;}
    if i<count {
        let capacity=puppy_design_capacity(gui_height(load64(puppy_device))-76);
        if i<puppy_design_scroll {puppy_design_scroll=i;}
        if capacity && i>=puppy_design_scroll+capacity {puppy_design_scroll=i-capacity+1;}
    }
    let label=m_cat("Rename ",load64(row));
    puppy_rename_mode=1;puppy_rename_label=puppy_snapshot(label);
    puppy_text_open(project,load64(row));
    puppy_tree_dirty=1;
    return puppy_title(project,label);
}
fn puppy_rename_file_begin(project) {
    if puppy_reader_report {return 1;}
    puppy_rename_close();
    let label="Rename file (.pcad)";
    if puppy_path_is_json(puppy_path) {label="Rename file (.json)";}
    puppy_rename_mode=2;puppy_rename_label=puppy_snapshot(label);
    puppy_text_open(project,puppy_path_base(puppy_path));
    return puppy_title(project,"Rename file");
}
fn puppy_save_as_begin(project) {
    if puppy_reader_report {return 1;}
    puppy_rename_close();
    let label="Save as (.pcad)";
    if puppy_path_is_json(puppy_path) {label="Save as (.json)";}
    puppy_rename_mode=3;puppy_rename_label=puppy_snapshot(label);
    puppy_text_open(project,puppy_path_base(puppy_path));
    return puppy_title(project,"Save as");
}
fn puppy_save_format_begin(project,as_binary) {
    if puppy_reader_report {return 1;}
    puppy_rename_close();
    let stem=puppy_path_stem(puppy_path);
    if !m_len(stem) {stem="untitled";}
    if as_binary {
        puppy_rename_mode=5;puppy_rename_label=puppy_snapshot("Save as binary (.pcad)");
        puppy_text_open(project,m_cat(stem,".pcad"));
        return puppy_title(project,"Save as binary");
    }
    puppy_rename_mode=6;puppy_rename_label=puppy_snapshot("Save as JSON (.json)");
    puppy_text_open(project,m_cat(stem,".json"));
    return puppy_title(project,"Save as JSON");
}
fn puppy_next_untitled_name() {
    let dir=puppy_path_dir(puppy_path);
    let stat=m_take(144);
    let name="untitled.pcad";
    let n=2;
    while syscall(6,m_cat(dir,name),stat,0,0,0,0)==0 && n<1000 {
        name=m_cat("untitled-",m_cat(m_int(n),".pcad"));
        n=n+1;
    }
    return name;
}
fn puppy_new_project_begin(project) {
    if puppy_reader_report {return 1;}
    puppy_rename_close();
    puppy_props_close();puppy_vmenu_close();puppy_tmenu_close();puppy_design_menu_close();
    puppy_rename_mode=4;
    let prompt="New project (.pcad)";
    if puppy_has_unsaved_changes() {prompt="New project (.pcad) — discards unsaved edits";}
    puppy_rename_label=puppy_snapshot(prompt);
    puppy_text_open(project,puppy_next_untitled_name());
    return puppy_title(project,"New project");
}
fn puppy_rename_item_apply(project,text) {
    let name=puppy_rename_trim(text);
    if !m_len(name) {return puppy_title(project,"Enter a name");}
    let row=puppy_design_selected(puppy_design_rows(project));
    if !puppy_design_renameable(row) {puppy_number_close();return puppy_title(project,"Select an item to rename");}
    let node=load64(row+24);
    if m_eq(j_string(node,"name"),name) && m_eq(load64(row),name) {
        puppy_number_close();return puppy_title(project,"Name unchanged");
    }
    let kind=load64(row+16);
    if m_eq(kind,"electrical") {puppy_electrical_rename_apply(project,node,name);}
    else if m_eq(kind,"board") {puppy_board_rename_apply(project,node,name);}
    else {cg_j_text(node,"name",name);}
    puppy_push(project);
    puppy_number_close();puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    return puppy_title(project,m_cat("Renamed to ",name));
}
fn puppy_rename_file_apply(project,text) {
    let name=puppy_rename_trim(text);let n=m_len(name);
    if !n || m_eq(name,".") || m_eq(name,"..") || load8(name+n-1)==47 {
        return puppy_title(project,"Enter a file name");
    }
    if !puppy_path_is_pcad(name) && !puppy_path_is_json(name) {
        if puppy_path_is_json(puppy_path) {name=m_cat(name,".json");}
        else {name=m_cat(name,".pcad");}
        n=m_len(name);
    }
    let has_slash=0;let i=0;
    while i<n {if load8(name+i)==47 {has_slash=1;}i=i+1;}
    let target=name;
    if !has_slash {target=m_cat(puppy_path_dir(puppy_path),name);}
    let base=puppy_path_base(target);
    if !m_len(base) || m_eq(base,".pcad") || m_eq(base,"..pcad") || m_eq(base,".json") || m_eq(base,"..json") || m_eq(base,".pcad.json") {
        return puppy_title(project,"Enter a file name");
    }
    if m_eq(target,puppy_path) {
        puppy_number_close();return puppy_title(project,"File name unchanged");
    }
    if puppy_disk && !puppy_disk_matches(puppy_path) {
        return puppy_title(project,"File changed on disk");
    }
    if !cad_project_is_studio(project) && puppy_revision==0x7fffffffffffffff {
        return puppy_title(project,"Revision limit reached");
    }
    let old_stem=puppy_path_stem(puppy_path);let new_stem=puppy_path_stem(target);
    let updated_part=0;
    if !cad_project_is_studio(project) {
        let def=pc_find(j_get(project,"items"),"native-part-1");
        if def && m_eq(j_string(def,"name"),old_stem) && m_len(new_stem) {
            cg_j_text(def,"name",new_stem);updated_part=1;
        }
        cg_j_int(project,"revision",puppy_revision+1);
    }
    let save_bin=!puppy_path_is_json(target);
    let payload=puppy_serialize_document(project,save_bin);
    let bytes=load64(payload);let size=load64(payload+8);
    let staged=puppy_stage(target,bytes,size);
    if !staged {return puppy_title(project,"Rename failed");}
    let status=syscall(316,-100,staged,-100,target,1,0);
    if status {
        syscall(87,staged,0,0,0,0,0);
        if status==-17 {return puppy_title(project,"File already exists");}
        return puppy_title(project,"Rename failed");
    }
    if puppy_disk {syscall(87,puppy_path,0,0,0,0,0);}
    let next_path=puppy_snapshot(target);
    puppy_rename_drop_path();puppy_path_owned=next_path;puppy_path=next_path+24;
    puppy_file_binary=save_bin;puppy_live_write_registry();
    if updated_part {puppy_push(project);}
    if puppy_disk {puppy_drop(puppy_disk);}
    puppy_disk=puppy_disk_snapshot(bytes,size);puppy_revision=puppy_revision+1;
    puppy_saved_history=puppy_history;puppy_projection_save_needed=0;
    puppy_number_close();puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    return puppy_title(project,m_cat("Renamed to ",puppy_path_base(puppy_path)));
}
fn puppy_save_as_with_format(project,text,as_binary,allow_inplace) {
    let name=puppy_rename_trim(text);let n=m_len(name);
    if !n || m_eq(name,".") || m_eq(name,"..") || load8(name+n-1)==47 {
        return puppy_title(project,"Enter a file name");
    }
    if puppy_path_is_json(name) {as_binary=0;}
    else if puppy_path_is_pcad(name) {as_binary=1;}
    else {
        if !as_binary && (allow_inplace || puppy_path_is_json(puppy_path)) {name=m_cat(name,".json");}
        else {name=m_cat(name,".pcad");}
        n=m_len(name);
    }
    let has_slash=0;let i=0;
    while i<n {if load8(name+i)==47 {has_slash=1;}i=i+1;}
    let target=name;
    if !has_slash {target=m_cat(puppy_path_dir(puppy_path),name);}
    let base=puppy_path_base(target);
    if !m_len(base) || m_eq(base,".pcad") || m_eq(base,"..pcad") || m_eq(base,".json") || m_eq(base,"..json") || m_eq(base,".pcad.json") {
        return puppy_title(project,"Enter a file name");
    }
    let inplace=m_eq(target,puppy_path);
    if inplace && !allow_inplace {
        puppy_number_close();return puppy_save(project);
    }
    if inplace && puppy_disk && !puppy_disk_matches(puppy_path) {
        return puppy_title(project,"File changed on disk");
    }
    if !cad_project_is_studio(project) && puppy_revision==0x7fffffffffffffff {
        return puppy_title(project,"Revision limit reached");
    }
    let old_stem=puppy_path_stem(puppy_path);let new_stem=puppy_path_stem(target);
    let updated_part=0;
    if !cad_project_is_studio(project) {
        let def=pc_find(j_get(project,"items"),"native-part-1");
        if def && m_eq(j_string(def,"name"),old_stem) && m_len(new_stem) {
            cg_j_text(def,"name",new_stem);updated_part=1;
        }
        cg_j_int(project,"revision",puppy_revision+1);
    }
    let payload=puppy_serialize_document(project,as_binary);
    let bytes=load64(payload);let size=load64(payload+8);
    if inplace {
        if !puppy_write(target,bytes,size) {return puppy_title(project,"Save failed");}
    }else {
        let staged=puppy_stage(target,bytes,size);
        if !staged {return puppy_title(project,"Save as failed");}
        let status=syscall(316,-100,staged,-100,target,1,0);
        if status {
            syscall(87,staged,0,0,0,0,0);
            if status==-17 {return puppy_title(project,"File already exists");}
            return puppy_title(project,"Save as failed");
        }
    }
    let next_path=puppy_snapshot(target);
    puppy_rename_drop_path();puppy_path_owned=next_path;puppy_path=next_path+24;
    puppy_file_binary=as_binary;puppy_live_write_registry();
    if updated_part {puppy_push(project);}
    if puppy_disk {puppy_drop(puppy_disk);}
    puppy_disk=puppy_disk_snapshot(bytes,size);puppy_revision=puppy_revision+1;
    puppy_saved_history=puppy_history;puppy_projection_save_needed=0;
    puppy_number_close();puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    if allow_inplace && as_binary {return puppy_title(project,m_cat("Saved binary: ",puppy_path_base(puppy_path)));}
    if allow_inplace && !as_binary {return puppy_title(project,m_cat("Saved JSON: ",puppy_path_base(puppy_path)));}
    return puppy_title(project,m_cat("Saved as ",puppy_path_base(puppy_path)));
}
fn puppy_save_as_apply(project,text) {
    return puppy_save_as_with_format(project,text,puppy_file_binary,0);
}
fn puppy_new_project_apply(project,text) {
    let name=puppy_rename_trim(text);let n=m_len(name);
    if !n || m_eq(name,".") || m_eq(name,"..") || load8(name+n-1)==47 {
        return puppy_title(project,"Enter a file name");
    }
    if !puppy_path_is_pcad(name) && !puppy_path_is_json(name) {name=m_cat(name,".pcad");n=m_len(name);}
    let has_slash=0;let i=0;
    while i<n {if load8(name+i)==47 {has_slash=1;}i=i+1;}
    let target=name;
    if !has_slash {target=m_cat(puppy_path_dir(puppy_path),name);}
    let base=puppy_path_base(target);
    if !m_len(base) || m_eq(base,".pcad") || m_eq(base,"..pcad") || m_eq(base,".json") || m_eq(base,"..json") || m_eq(base,".pcad.json") {
        return puppy_title(project,"Enter a file name");
    }
    let stat=m_take(144);
    if syscall(6,target,stat,0,0,0,0)==0 {
        return puppy_title(project,"File already exists");
    }
    let stem=puppy_path_stem(target);if !m_len(stem) {stem="Untitled";}
    let fresh=cad_project_new(stem);
    if !fresh {return puppy_title(project,cg_error);}
    puppy_strip_default_sketch(cad_project_part(fresh));
    puppy_draft_exit_3d();
    // Close active modes, overlays, and document-scoped caches cleanly.
    puppy_props_close();puppy_vmenu_close();puppy_tmenu_close();puppy_design_menu_close();
    puppy_search_focus(0);puppy_query_set("");
    if puppy_mating {puppy_mate_cancel(project);}
    if puppy_edge_kind {puppy_edge_close();}
    if puppy_history_rows {puppy_history_close();}
    if puppy_sheet_scene {puppy_sheet_close();}
    if puppy_loft_open {puppy_loft_close();}
    puppy_workspace_clear_parent();puppy_design_drag_clear();puppy_asm_drag_clear();puppy_cdrag_clear();
    puppy_end_isolation();puppy_clear_pick();puppy_hover_clear();puppy_sketch_hover_clear();
    puppy_draft_notice_clear();puppy_infer_reset();puppy_sketch_sel_clear();
    if puppy_design_folds {puppy_drop(puppy_design_folds);puppy_design_folds=0;}
    if puppy_design_selection {puppy_drop(puppy_design_selection);puppy_design_selection=0;}
    if puppy_design_entity {puppy_drop(puppy_design_entity);puppy_design_entity=0;}
    if puppy_folded_paths {puppy_drop(puppy_folded_paths);puppy_folded_paths=0;}
    puppy_design_scroll=0;puppy_tree_scroll=0;
    puppy_selected=0;puppy_property=0;puppy_revision=0;puppy_orthographic=0;
    puppy_exit_requested=0;puppy_projection_save_needed=0;
    puppy_draft_index=0;puppy_draft_cx=0;puppy_draft_cy=0;puppy_draft_scale=4000;
    puppy_anchor=0;puppy_tool=0;puppy_explicit_sketch=0;
    puppy_camera_set_angles(42000,26000,0);puppy_zoom=280;gui__zero(puppy_pan,24);
    let next_path=puppy_snapshot(target);
    puppy_rename_drop_path();puppy_path_owned=next_path;puppy_path=next_path+24;
    puppy_file_binary=!puppy_path_is_json(target);puppy_bin_gpu_cache_clear();puppy_live_write_registry();
    if puppy_disk {puppy_drop(puppy_disk);puppy_disk=0;}
    if puppy_root {puppy_trim(puppy_root);puppy_root=0;puppy_history=0;puppy_saved_history=0;}
    let encoded=j_encode(fresh);
    puppy_history=puppy_history_snapshot(encoded);puppy_root=puppy_history;puppy_saved_history=puppy_history;puppy_doc_gen=puppy_doc_gen+1;
    puppy_number_close();
    puppy_refresh(fresh);
    let first_item=pc_first(j_get(fresh,"items"));
    if first_item {puppy_design_select_item(first_item);}
    puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    return puppy_title(fresh,m_cat("New project: ",puppy_path_base(puppy_path)));
}
fn puppy_rename_apply(project,text) {
    if puppy_rename_mode==2 {return puppy_rename_file_apply(project,text);}
    if puppy_rename_mode==3 {return puppy_save_as_apply(project,text);}
    if puppy_rename_mode==4 {return puppy_new_project_apply(project,text);}
    if puppy_rename_mode==5 {return puppy_save_as_with_format(project,text,1,1);}
    if puppy_rename_mode==6 {return puppy_save_as_with_format(project,text,0,1);}
    return puppy_rename_item_apply(project,text);
}
