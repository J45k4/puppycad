import "workspaces.flex";
import "pcad-file.flex";
import "live-bridge.flex";
import "collision.flex";
import "viewport.flex";
import "value-editor.flex";
import "edge-finish.flex";
import "feature-history.flex";
import "edit-history.flex";
import "read-only.flex";
import "line-editor.flex";
import "pattern.flex";
import "step-import.flex";
import "mate-editor.flex";
import "extrusion.flex";
import "revolve.flex";
import "shell.flex";

// History owns immutable document snapshots. Temporary evaluation and drawing
// allocations belong to the event's arena and are discarded after each event.
global puppy_history=0;
global puppy_doc_gen=1;
global puppy_ro_hist=0;
global puppy_ro_gen=-1;
global puppy_ro_state=0;
global puppy_ro_doc=0;
global puppy_ro_in_place_edits=0;
global puppy_poses_hist=0;
global puppy_poses_gen=-1;
global puppy_poses_asm_id=0;
global puppy_poses_state=0;
global puppy_poses_rows=0;
global puppy_ed_event=0;
global puppy_ed_running=0;
global puppy_ed_dirty=0;
global puppy_ed_drag_kind=0;
global puppy_ed_drag_x=0;
global puppy_ed_drag_y=0;
global puppy_ed_hover_pending=0;
global puppy_ed_hover_x=0;
global puppy_ed_hover_y=0;
global puppy_ed_wheel_dy=0;
global puppy_ed_last_bc=0;
global puppy_root=0;
global puppy_disk=0;
global puppy_revision=0;
global puppy_path=0;
global puppy_selected=0;
global puppy_property=0;
global puppy_saved_history=0;
global puppy_exit_requested=0;
global puppy_part_choice=0;
global puppy_picking_face=0;
global puppy_pending_title=0;
global puppy_title_prefix=0;
global puppy_projection_save_needed=0;

fn puppy_snapshot_allocate(text,n,tail_bytes) {
    let snapshot=alloc(n+25+tail_bytes);
    m_assert(snapshot>0,"Cannot allocate document history");
    store64(snapshot,0);store64(snapshot+8,0);store64(snapshot+16,n);
    m_copy(snapshot+24,text,n+1);return snapshot;
}
fn puppy_snapshot(text) {return puppy_snapshot_allocate(text,m_len(text),0);}
fn puppy_drop(snapshot) {return syscall(11,snapshot,load64(snapshot+16)+25,0,0,0,0);}
// Document history stores the workspace's assembly ID after the JSON string.
fn puppy_history_parent(snapshot) {return snapshot+25+load64(snapshot+16);}
fn puppy_history_snapshot(text) {
    let parent="";if puppy_workspace_parent_id {parent=puppy_workspace_parent_id+24;}
    let bytes=m_len(parent)+1;
    let snapshot=puppy_snapshot_allocate(text,m_len(text),bytes);
    m_copy(puppy_history_parent(snapshot),parent,bytes);return snapshot;
}
fn puppy_trim(snapshot) {
    while snapshot {
        let next=load64(snapshot+8);
        if !puppy_ehist_snap_owned(snapshot) {
            if puppy_saved_history==snapshot {puppy_saved_history=0;}
            let bytes=load64(snapshot+16)+26+m_len(puppy_history_parent(snapshot));
            syscall(11,snapshot,bytes,0,0,0,0);
        }
        snapshot=next;
    }
    return 0;
}
fn puppy_push(project) {
    let rebuilt=cad_project_rebuild_projections(project);
    if rebuilt {project=rebuilt;}
    let next=puppy_history_snapshot(j_encode(project));
    puppy_trim(load64(puppy_history+8));store64(puppy_history+8,next);
    store64(next,puppy_history);puppy_history=next;puppy_doc_gen=puppy_doc_gen+1;puppy_part_sketch_dirty=1;puppy_planes_dirty=1;puppy_tree_dirty=1;
    puppy_ehist_record(next,project,0);
    return 1;
}

// Check the in-place edit budget before updating the mesh. Otherwise the
// fallback path can apply the same rigid delta to the GPU buffers twice.
fn puppy_can_commit_assembly(project) {
    return project && project==puppy_ro_doc && puppy_ro_state && puppy_history
        && puppy_ro_hist==puppy_history && puppy_ro_gen==puppy_doc_gen && puppy_ro_in_place_edits<16;
}
fn puppy_commit_assembly_data(new_data_text) {
    if !puppy_can_commit_assembly(puppy_ro_doc) || !new_data_text {return 0;}
    let cur_item=cad_project_item(puppy_ro_doc);
    if !cur_item || !m_eq(j_string(cur_item,"type"),"assembly") {return 0;}
    let aid=j_string(cur_item,"id");

    let saved=m_state();
    m_restore(puppy_ro_state);
    let fresh_data=j_parse(new_data_text);
    if fresh_data {cg_j_set(cur_item,"data",fresh_data);}
    let upd_state=m_state();
    m_restore(saved);
    if !fresh_data {return 0;}
    puppy_ro_state=upd_state;
    puppy_ro_in_place_edits=puppy_ro_in_place_edits+1;

    let next=puppy_history_snapshot(j_encode(puppy_ro_doc));
    puppy_trim(load64(puppy_history+8));
    store64(puppy_history+8,next);
    store64(next,puppy_history);
    puppy_history=next;
    puppy_doc_gen=puppy_doc_gen+1;
    puppy_ehist_record(next,puppy_ro_doc,"Moved assembly");
    puppy_ro_hist=puppy_history;
    puppy_ro_gen=puppy_doc_gen;
    puppy_part_sketch_dirty=1;
    puppy_planes_dirty=1;
    puppy_tree_dirty=1;

    if puppy_poses_state {m_free_state(puppy_poses_state);puppy_poses_state=0;puppy_poses_rows=0;puppy_poses_hist=0;puppy_poses_gen=-1;}
    if puppy_poses_asm_id {puppy_drop(puppy_poses_asm_id);puppy_poses_asm_id=0;}
    let saved_p=m_state();
    m_fresh();
    let rows=pc_assembly_poses(fresh_data);
    let next_pstate=m_state();
    m_restore(saved_p);
    if rows && !cg_error {
        puppy_poses_state=next_pstate;
        puppy_poses_rows=rows;
        puppy_poses_hist=puppy_history;
        puppy_poses_gen=puppy_doc_gen;
        puppy_poses_asm_id=puppy_snapshot(aid);
    }else {
        cg_error=0;
        m_free_state(next_pstate);
    }
    return 1;
}
fn puppy_driving_feature(row) {
    let kind=j_string(row,"type");
    return (m_eq(kind,"extrude") || m_eq(kind,"revolve") || m_eq(kind,"edgeFinish") || m_eq(kind,"chamfer"))
        && !j_value(j_get(row,"suppressed"));
}
fn puppy_feature(project) {
    let part=cad_project_part(project);if !part {return 0;}
    let row=pc_first(pc_nodes(part));let first=0;let i=0;let position=0;
    let bar=j_get(j_get(j_get(part,"data"),"tree"),"rollbackIndex");
    while row && (!bar || position<j_value(bar)) {
        if pc_model_feature(row) {position=position+1;}
        if puppy_driving_feature(row) {
            if i==puppy_selected {return row;}if !first {first=row;}i=i+1;
        }
        row=load64(row+24);
    }
    puppy_selected=0;return first;
}
fn puppy_property_name(feature,property) {
    if m_eq(j_string(feature,"type"),"chamfer") {if property==1 {return "d2";}return "d1";}
    if property==1 {return "width";}
    if property==2 {return "height";}
    if m_eq(j_string(feature,"type"),"revolve") {return "angle";}
    if m_eq(j_string(feature,"type"),"edgeFinish") {return pc_edge_field(feature);}
    return "depth";
}
fn puppy_field(feature) {return puppy_property_name(feature,puppy_property);}
fn puppy_property_unit(feature,property) {
    if !property && m_eq(j_string(feature,"type"),"revolve") {return " deg";}
    return " mm";
}
fn puppy_profile(project,feature) {
    let nodes=pc_nodes(cad_project_part(project));
    return cad_project_profile(nodes,pc_find(nodes,j_string(feature,"sketchId")),feature);
}
fn puppy_servo(data) {
    if puppy_selected_mate {return pc_mate_servo(data,puppy_selected_mate+24);}
    let row=pc_first(j_get(data,"actuators"));let first=0;let i=0;
    while row {
        if m_eq(j_string(row,"type"),"servo") && j_get(row,"homeDeg") {
            if i==puppy_selected {return row;}if !first {first=row;}i=i+1;
        }
        row=load64(row+24);
    }
    puppy_selected=0;return first;
}
fn puppy_servo_name(data,servo) {
    let mate=pc_find(j_get(data,"mates"),j_string(servo,"mateId"));
    let name=j_string(mate,"name");if !m_len(name) {name=j_string(servo,"mateId");}
    return name;
}
fn puppy_servo_label(data,servo) {
    return m_cat(puppy_servo_name(data,servo),m_cat("  ",m_cat(puppy_display_number(pc_pose_number(j_get(servo,"homeDeg")))," deg")));
}
fn puppy_rectangle(project,feature) {
    if !j_get(feature,"sketchId") {return 0;}
    let region=puppy_profile(project,feature);
    if !region {return 0;}
    let entity=load64(cg_at(region,0)+8);
    if m_eq(j_string(entity,"type"),"sketchCornerRectangle") {return entity;}
    return 0;
}
fn puppy_property_count(feature,rectangle) {
    if m_eq(j_string(feature,"type"),"chamfer") {return 2;}
    if rectangle {return 3;}
    return 1;
}
fn puppy_feature_measure(feature,property,rectangle) {
    let field=puppy_property_name(feature,property);
    if m_eq(j_string(feature,"type"),"chamfer") {
        let value=j_get(feature,field);if !value {value=j_get(feature,"d1");}
        return pc_pose_number(value);
    }
    if !property {return pc_pose_number(j_get(feature,field));}
    return cad_rectangle_dimension(rectangle,field);
}
fn puppy_measure(project,feature) {
    let rectangle=0;if puppy_property {rectangle=puppy_rectangle(project,feature);}
    return puppy_feature_measure(feature,puppy_property,rectangle);
}
fn puppy_display_dimension(project,feature) {
    return puppy_display_number(puppy_measure(project,feature));
}
fn puppy_display_number(n) {
    if n%1000000==0 {return cg_int(n/1000000);}
    let number=cg_decimal(n);let length=m_len(number);
    while load8(number+length-1)==48 {length=length-1;}
    return m_slice(number,length);
}
fn puppy_studio_field(project) {
    let fields=cad_studio_properties(project);if puppy_selected>=cg_count(fields) {puppy_selected=0;}
    return cg_at(fields,puppy_selected);
}
fn puppy_studio_label(project) {
    let field=puppy_studio_field(project);if !field {return "PCAD design";}
    let value=0;if load64(field+16) {value=cg_number(load64(field+16));}
    return m_cat(load64(field+24),m_cat("  ",m_cat(puppy_display_number(value),m_cat(" ",load64(field+32)))));
}
fn puppy_document_name(project) {
    if !cad_project_is_studio(project) {return j_string(cad_project_item(project),"name");}
    let name=j_string(project,"name");if m_len(name) {return name;}
    let base=puppy_path;let i=0;while load8(puppy_path+i) {if load8(puppy_path+i)==47 {base=puppy_path+i+1;}i=i+1;}return base;
}
fn puppy_title(project,message) {
    if puppy_status {puppy_drop(puppy_status);puppy_status=0;}
    if message {puppy_status=puppy_snapshot(message);}
    puppy_toolbar_dirty=1;puppy_tree_dirty=1;
    let feature=puppy_feature(project);let title=m_buffer();m_text(title,"PuppyCAD  |  ");
    let item=cad_project_item(project);m_text(title,puppy_document_name(project));
    if m_eq(j_string(item,"type"),"assembly") || (cad_project_is_studio(project) && j_get(project,"assembly")) {
        m_text(title,"  |  Assembly");let data=j_get(item,"data");let servo=0;if data {servo=puppy_servo(data);}
        if servo {m_text(title,"  |  ");m_text(title,puppy_servo_label(data,servo));}
    }else if puppy_sketch {m_text(title,"  |  Sketch");}else {m_text(title,"  |  Solid");}
    if cad_project_is_studio(project) {m_text(title,"  |  ");m_text(title,puppy_studio_label(project));}
    else if puppy_draft {
        m_text(title,"  |  ");m_text(title,j_string(puppy_draft_sketch(project),"name"));
    }else if feature {
        m_text(title,"  |  ");m_text(title,j_string(feature,"name"));m_text(title,"  ");
        m_text(title,puppy_field(feature));m_text(title," ");m_text(title,puppy_display_dimension(project,feature));m_text(title,puppy_property_unit(feature,puppy_property));
    }
    if puppy_title_prefix {puppy_drop(puppy_title_prefix);}
    puppy_title_prefix=puppy_snapshot(m_data(title));
    if message {m_text(title,"  |  ");m_text(title,message);}
    if puppy_pending_title {puppy_drop(puppy_pending_title);}
    puppy_pending_title=puppy_snapshot(m_data(title));
    if !puppy_product_view && !sl_active {puppy_ehist_update_active_label(message);}
    return 1;
}
fn puppy_title_status(message) {
    if puppy_status {puppy_drop(puppy_status);puppy_status=0;}
    if message {puppy_status=puppy_snapshot(message);}
    puppy_toolbar_dirty=1;
    if !puppy_title_prefix {return puppy_title(puppy_project_ro(),message);}
    let title=m_buffer();m_text(title,puppy_title_prefix+24);
    if message {m_text(title,"  |  ");m_text(title,message);}
    if puppy_pending_title {puppy_drop(puppy_pending_title);}
    puppy_pending_title=puppy_snapshot(m_data(title));
    if !puppy_product_view && !sl_active {puppy_ehist_update_active_label(message);}
    return 1;
}
fn puppy_has_unsaved_changes() {
    return !puppy_disk || puppy_saved_history!=puppy_history || puppy_projection_save_needed || puppy_ehist_dirty_save;
}
// Serialize checkpoints for Save, Save as and Rename, without nesting
// the saved history inside the next undo snapshot.
fn puppy_editor_payload(project,format) {
    let dirty=puppy_ehist_dirty_save;
    puppy_ehist_inject_into_doc(project);
    let payload=puppy_serialize_document(project,format,1);
    if j_get(project,"editHistory") {puppy_j_remove(project,"editHistory");}
    puppy_ehist_dirty_save=dirty;
    return payload;
}
fn puppy_save(project) {
    cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
    if !puppy_has_unsaved_changes() {return puppy_title(project,"Saved");}
    if puppy_disk && !puppy_disk_matches(puppy_path) {return puppy_title(project,"File changed on disk");}
    if !cad_project_is_studio(project) && puppy_revision==0x7fffffffffffffff {return puppy_title(project,"Revision limit reached");}
    if !cad_project_is_studio(project) {cg_j_int(project,"revision",puppy_revision+1);}
    let payload=puppy_editor_payload(project,puppy_file_format);
    if !payload {return puppy_title(project,cg_error);}
    let bytes=load64(payload);let size=load64(payload+8);
    let saved=0;
    if puppy_disk {saved=puppy_write(puppy_path,bytes,size);}
    else {
        let staged=puppy_stage(puppy_path,bytes,size);
        if staged {
            let status=syscall(316,-100,staged,-100,puppy_path,1,0);
            if !status {saved=1;}else {syscall(87,staged,0,0,0,0,0);}
            if status==-17 {return puppy_title(project,"File changed on disk");}
        }
    }
    if !saved {return puppy_title(project,"Save failed");}
    if puppy_disk {puppy_drop(puppy_disk);}puppy_disk=puppy_disk_snapshot(bytes,size);puppy_revision=puppy_revision+1;puppy_saved_history=puppy_history;
    puppy_projection_save_needed=0;puppy_ehist_dirty_save=0;
    return puppy_title(project,"Saved");
}
fn puppy_collect_items(items,out) {
    let row=pc_first(items);
    while row {
        let kind=j_string(row,"type");
        if m_eq(kind,"part") || m_eq(kind,"assembly") {cg_push(out,row);}
        else if m_eq(j_string(row,"kind"),"folder") {puppy_collect_items(j_get(row,"items"),out);}
        row=load64(row+24);
    }
    return out;
}
fn puppy_has_other_item(project) {
    let list=puppy_collect_items(j_get(project,"items"),cg_array());
    return cg_count(list)>1;
}
fn puppy_next_item(project) {
    let list=puppy_collect_items(j_get(project,"items"),cg_array());
    if cg_count(list)<2 {return 1;}
    let active=cad_project_item(project);let i=0;let next=cg_at(list,0);
    while i<cg_count(list) {
        if cg_at(list,i)==active {
            if i+1<cg_count(list) {next=cg_at(list,i+1);}
            i=cg_count(list);
        }else {i=i+1;}
    }
    if !puppy_open_item_node(project,next) {return puppy_title(cad_project_open(puppy_history+24),"Cannot open this item");}return 1;
}
fn puppy_item_index(project,item) {
    let row=pc_first(j_get(project,"items"));let index=0;
    while row && row!=item {row=load64(row+24);index=index+1;}
    if row {return index;}return -1;
}
fn puppy_find_item_by_id(items,want_id) {
    let it=pc_first(items);
    while it {
        if m_eq(j_string(it,"id"),want_id) {return it;}
        if m_eq(j_string(it,"kind"),"folder") || m_eq(j_string(it,"type"),"folder") {
            let sub=puppy_find_item_by_id(j_get(it,"items"),want_id);
            if sub {return sub;}
        }
        it=load64(it+24);
    }
    return 0;
}
fn puppy_project_ro() {
    if !puppy_history {return 0;}
    if puppy_ro_hist==puppy_history && puppy_ro_gen==puppy_doc_gen && puppy_ro_doc {return puppy_ro_doc;}
    if puppy_ro_state {m_free_state(puppy_ro_state);puppy_ro_state=0;puppy_ro_doc=0;puppy_ro_hist=0;puppy_ro_gen=-1;}
    let saved=m_state();
    m_fresh();
    let doc=cad_project_open(puppy_history+24);
    let next_state=m_state();
    m_restore(saved);
    if !doc {m_free_state(next_state);return 0;}
    puppy_ro_state=next_state;
    puppy_ro_doc=doc;
    puppy_ro_hist=puppy_history;
    puppy_ro_gen=puppy_doc_gen;
    puppy_ro_in_place_edits=0;
    return puppy_ro_doc;
}
fn puppy_asm_poses_ro(project) {
    if !project {return 0;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let aid=j_string(item,"id");
    if project==puppy_ro_doc && puppy_poses_hist==puppy_history && puppy_poses_gen==puppy_doc_gen
        && puppy_poses_asm_id && m_eq(puppy_poses_asm_id+24,aid) && puppy_poses_rows {
        return puppy_poses_rows;
    }
    let data=j_get(item,"data");
    if project!=puppy_ro_doc {return pc_assembly_poses(data);}
    if puppy_poses_state {m_free_state(puppy_poses_state);puppy_poses_state=0;puppy_poses_rows=0;puppy_poses_hist=0;puppy_poses_gen=-1;}
    if puppy_poses_asm_id {puppy_drop(puppy_poses_asm_id);puppy_poses_asm_id=0;}
    let saved=m_state();
    m_fresh();
    let rows=pc_assembly_poses(data);
    let next_state=m_state();
    m_restore(saved);
    if !rows || cg_error {m_free_state(next_state);return 0;}
    puppy_poses_state=next_state;
    puppy_poses_rows=rows;
    puppy_poses_hist=puppy_history;
    puppy_poses_gen=puppy_doc_gen;
    puppy_poses_asm_id=puppy_snapshot(aid);
    return puppy_poses_rows;
}
fn puppy_open_item_node(project,item) {
    if !item {return 0;}
    if project && project==puppy_ro_doc {
        let want_id=j_string(item,"id");
        project=cad_project_open(puppy_history+24);
        item=puppy_find_item_by_id(j_get(project,"items"),want_id);
        if !item {return 0;}
    }
    let selection=pc_item_path_json(j_get(project,"items"),j_string(item,"id"));
    if !selection {return 0;}
    let previous_item=cad_project_item(project);
    if previous_item!=item {puppy_design_preserve_folds(project);}
    cg_j_set(project,"selectedPath",selection);
    let previous=puppy_draft_index;puppy_draft_index=0;
    if !puppy_refresh(project) {puppy_draft_index=previous;return 0;}
    if previous_item!=cad_project_item(project) {puppy_workspace_track_parent(project,previous_item,cad_project_part(project));}
    puppy_netlist_open=0;puppy_sch_open=0;puppy_pcb_open=0;puppy_bom_open=0;puppy_mrc_open=0;puppy_toolbar_dirty=1;
    puppy_selected=0;puppy_property=0;puppy_anchor=0;puppy_revolve_axis=0;puppy_part_choice=0;puppy_sketch=puppy_draft;
    puppy_push(project);return puppy_title(project,"Item opened");
}
fn puppy_open_item(project,next) {
    if next<0 {return 0;}
    let row=pc_first(j_get(project,"items"));let i=0;
    while row && i<next {row=load64(row+24);i=i+1;}
    return puppy_open_item_node(project,row);
}
fn puppy_insert_part_choice(project) {
    let list=puppy_collect_items(j_get(project,"items"),cg_array());
    let first=0;let index=0;let i=0;
    while i<cg_count(list) {
        let row=cg_at(list,i);
        if m_eq(j_string(row,"type"),"part") {
            if !first {first=row;}
            if index==puppy_part_choice {return row;}index=index+1;
        }
        i=i+1;
    }
    puppy_part_choice=0;return first;
}
fn puppy_add_item_in(project,kind,parent_id) {
    let updated=cad_project_add_item_in(project,kind,parent_id);
    if !updated {return puppy_title(project,cg_error);}
    if m_eq(kind,"part") {puppy_strip_default_sketch(cad_project_item(updated));}
    if !puppy_refresh(updated) {return puppy_title(project,cg_error);}
    puppy_design_preserve_folds(project);
    if parent_id && m_len(parent_id) {puppy_design_unfold_folder(updated,parent_id);}
    puppy_workspace_clear_parent();
    puppy_part_choice=0;puppy_selected=0;puppy_property=0;puppy_anchor=0;puppy_revolve_axis=0;puppy_sketch=puppy_draft;
    puppy_design_select_item(cad_project_item(updated));
    puppy_push(updated);puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    if puppy_draft {return puppy_title(updated,puppy_draft_hint());}
    if m_eq(kind,"part") {return puppy_title(updated,m_cat("Created ",puppy_design_item_name(cad_project_item(updated),"part")));}
    return puppy_title(updated,"Choose a part to insert");
}
fn puppy_add_item(project,kind) {
    return puppy_add_item_in(project,kind,"");
}
fn puppy_add_folder(project,parent_id) {
    let updated=cad_project_add_folder(project,parent_id);
    if !updated {return puppy_title(project,cg_error);}
    let container=j_get(updated,"items");let parent_name=0;
    if parent_id && m_len(parent_id) {
        let parent=pc_find(container,parent_id);
        if parent {
            parent_name=puppy_design_name(parent,"Folder");
            container=j_get(parent,"items");
            puppy_design_unfold_folder(updated,parent_id);
        }
    }
    let folder=pc_first(container);
    while folder && load64(folder+24) {folder=load64(folder+24);}
    if folder {
        let key=puppy_design_folder_key(updated,j_string(folder,"id"));
        if key {puppy_design_select(key);}
    }
    puppy_push(updated);puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    let name="Folder";if folder {name=puppy_design_name(folder,"Folder");}
    if parent_name {return puppy_title(updated,m_cat("Created ",m_cat(name,m_cat(" in ",parent_name))));}
    return puppy_title(updated,m_cat("Created ",name));
}
fn puppy_export_shortcut(project,extension) {
    let base=m_cat(puppy_path_dir(puppy_path),puppy_path_stem(puppy_path));
    let out=puppy_export(project,m_cat(base,extension),1);
    if !out {return puppy_title(project,cg_error);}
    return puppy_title(project,m_cat("Exported ",out));
}
fn puppy_close_request() {
    if puppy_web_mode {
        puppy_clear_pick();puppy_design_clear_selection();
        return 1;
    }
    if puppy_saved_history==puppy_history || puppy_exit_requested {return 0;}
    puppy_exit_requested=1;
    return puppy_title(puppy_project_ro(),"Unsaved edits. Save or close again to discard.");
}
fn puppy_command(key,mods) {
    if puppy_assembly_choice_kind {
        if key==GUI_KEY_ESCAPE || key==60 {return puppy_assembly_choice_cancel(cad_project_open(puppy_history+24));}
        return 1;
    }
    puppy_forget_click();puppy_draft_notice_clear();
    if puppy_shell_open {return puppy_shell_key(cad_project_open(puppy_history+24),key,mods);}
    if puppy_revolve_open {return puppy_revolve_key(cad_project_open(puppy_history+24),key,mods);}
    if puppy_extrusion_open {return puppy_extrusion_key(cad_project_open(puppy_history+24),key,mods);}
    if key==60 && !(mods&0x3c3) && (puppy_design_available() || puppy_tree_open || puppy_step_input) {return puppy_design_toggle();}
    if puppy_plane_chooser {return puppy_plane_command(cad_project_open(puppy_history+24),key,mods);}
    if puppy_support_stage {return puppy_support_key(cad_project_open(puppy_history+24),key,mods);}
    if puppy_sheet_scene {return puppy_sheet_key(cad_project_open(puppy_history+24),key,mods);}
    if puppy_join_drag {
        if key==GUI_KEY_ESCAPE {puppy_join_end_drag();return puppy_title(puppy_project_ro(),"Smooth drag cancelled");}return 1;
    }
    if puppy_construction_ids {return puppy_construction_key(cad_project_open(puppy_history+24),key);}
    if puppy_mating {return puppy_mate_key(cad_project_open(puppy_history+24),key);}
    if puppy_step_input {return puppy_step_key(cad_project_open(puppy_history+24),key);}
    if puppy_patterns {
        if puppy_pattern_drag {if key==GUI_KEY_ESCAPE {return puppy_pattern_cancel(cad_project_open(puppy_history+24));}return 1;}
        if !(mods&0x3c0) {return puppy_pattern_key(cad_project_open(puppy_history+24),key);}
        if !(mods&192) || (key!=29 && key!=28 && key!=22 && key!=8) {return 1;}
    }else if key==62 && !(mods&0x3c0) && puppy_draft && !puppy_line_report && !puppy_loft_open && !puppy_revolve_axis {
        return puppy_pattern_begin(cad_project_open(puppy_history+24));
    }
    if key==12 && mods&192 && !puppy_line_report && !puppy_loft_open && !puppy_history_rows && !puppy_edge_kind {
        return puppy_step_prompt(cad_project_open(puppy_history+24));
    }
    if puppy_line_report {
        if !(mods&0x3c0) {return puppy_line_command(cad_project_open(puppy_history+24),key);}
        if puppy_line_drag || !(mods&192) || (key!=29 && key!=28 && key!=22 && key!=8) {return 1;}
    }
    if key==65 && !(mods&0x3c0) && !puppy_history_rows && !puppy_edge_kind && !puppy_loft_open {
        let project=cad_project_open(puppy_history+24);if cad_project_part(project) {return puppy_line_choose(project,0);}
    }
    if puppy_history_rows {
        if !(mods&0x3c0) {return puppy_history_key(cad_project_open(puppy_history+24),key);}
        if puppy_history_recovery && (mods&192) && (key==22 || key==8) {
            return puppy_title(cad_project_open(puppy_history+24),"Apply a repair before saving or exporting");
        }
        if puppy_history_preview && (key==29 || key==28) {return 1;}
        if !(mods&192) || (key!=29 && key!=28 && key!=22 && key!=8) {return 1;}
    }
    if !puppy_history_rows && key==64 && !puppy_edge_kind && !puppy_loft_open {
        let current=cad_project_open(puppy_history+24);
        if cad_project_part(current) || cad_project_is_studio(current) {return puppy_history_begin(current);}
    }
    if puppy_edge_kind {return puppy_edge_key(cad_project_open(puppy_history+24),key,mods);}
    if puppy_loft_open {return puppy_loft_key(cad_project_open(puppy_history+24),key,mods);}
    if key==11 && !(mods&0x3c0) && !puppy_sketch && !puppy_empty {
        let project=cad_project_open(puppy_history+24);
        if pc_nodes(cad_project_part(project)) {return puppy_edge_begin(project,mods&3);}
    }
    if key==38 && !(mods&0x3c0) {
        let project=cad_project_open(puppy_history+24);let part=cad_project_part(project);
        if part && !pc_legacy_solid_part(part) {return puppy_loft_begin(project);}
    }
    if puppy_button {
        puppy_view_end(0);if key==GUI_KEY_ESCAPE {return 1;}
    }
    if key==23 && !(mods&0x3c0) && !puppy_sketch && !puppy_empty {return puppy_objects_toggle();}
    if key==62 && !(mods&0x3c3) && puppy_product_available(puppy_project_ro()) {return puppy_product_enter();}
    if key==19 && (mods&192) && (mods&3) {return sl_current();}
    if key==68 && puppy_isolated && !(mods&0x3c0) {
        return puppy_isolate(cad_project_open(puppy_history+24),0);
    }
    if puppy_camera_available() && !(mods&0x3c0) {
        if key==18 {
            render_orbit_set_ortho(puppy_orbit,!puppy_is_ortho());
            let label="Perspective";if puppy_is_ortho() {label="Orthographic";}
            return puppy_title(puppy_project_ro(),label);
        }
        if key>=30 && key<=35 {return puppy_standard_view(key-30);}
        if key==39 {return puppy_standard_view(6);}
    }
    if key==74 && puppy_camera_available() {return puppy_fit();}
    if key==GUI_KEY_UP_ARROW {return puppy_camera_rotate(0,8000);}
    if key==GUI_KEY_DOWN_ARROW {return puppy_camera_rotate(0,-8000);}
    if key==GUI_KEY_ESCAPE {
        if puppy_draft && puppy_tool==-7 {puppy_tool=-10;return puppy_title(puppy_project_ro(),"Edge projection cancelled");}
        if puppy_revolve_axis {puppy_revolve_axis=0;puppy_anchor=0;return puppy_title(puppy_project_ro(),"Revolve cancelled");}
        if puppy_draft && puppy_line_edit_active() {return puppy_line_edit_cancel(cad_project_open(puppy_history+24));}
        if puppy_picking_face {puppy_picking_face=0;return puppy_title(puppy_project_ro(),0);}
        if puppy_anchor {
            if puppy_tool==-6 {puppy_split_ellipse_clear();}
            puppy_anchor=0;puppy_curves_page=0;puppy_tool=-10;
            return puppy_title(puppy_project_ro(),puppy_draft_hint());
        }
        if puppy_draft && puppy_tool!=-10 {
            if puppy_tool==-6 {puppy_split_ellipse_clear();}
            if puppy_tool==-11 {puppy_dim_hover_clear();puppy_dim_clear_target();}
            puppy_curves_page=0;puppy_tool=-10;
            return puppy_title(puppy_project_ro(),puppy_draft_hint());
        }
        if puppy_sch_open {
            puppy_sch_open=0;puppy_netlist_open=0;puppy_pcb_open=0;puppy_toolbar_dirty=1;
            return puppy_title(puppy_project_ro(),"Circuit closed");
        }
        if puppy_pcb_open {
            puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_toolbar_dirty=1;
            return puppy_title(puppy_project_ro(),"PCB editor closed");
        }
        if puppy_bom_open {
            puppy_bom_open=0;puppy_toolbar_dirty=1;
            return puppy_title(puppy_project_ro(),"BOM closed");
        }
        if puppy_mrc_open {
            puppy_mrc_open=0;puppy_toolbar_dirty=1;
            return puppy_title(puppy_project_ro(),"MRC closed");
        }
        return puppy_close_request();
    }
    puppy_exit_requested=0;
    if key==GUI_KEY_LEFT {return puppy_camera_rotate(-15000,0);}
    if key==GUI_KEY_RIGHT {return puppy_camera_rotate(15000,0);}
    if !puppy_draft && !(mods&0x3c0) && (key==46 || key==45 || key==87 || key==86)
        && puppy_placement_slot<0 && puppy_connector_slot<0 && !puppy_line_report && !puppy_history_rows {
        let ro=puppy_project_ro();
        if ro && !cad_project_is_studio(ro) && m_eq(j_string(cad_project_item(ro),"type"),"assembly") {
            let field=puppy_active_field(ro);
            if field {
                let change=1000000;if key==45 || key==86 {change=-change;}
                if puppy_write_field(ro,field,load64(field+8)+change) {return puppy_title(puppy_project_ro(),"Edited");}
                cg_error=0;
            }
        }
    }
    let project=cad_project_open(puppy_history+24);
    if key==61 && !(mods&0x3c3) && !puppy_sketch && cad_project_part(project) {
        let feature=puppy_feature(project);
        if m_eq(j_string(feature,"type"),"extrude") {return puppy_extrusion_begin(project,feature);}
    }
    if !cad_project_is_studio(project) && (mods&3) && !(mods&0x3c0) {
        if key==17 {return puppy_add_item(project,"part");}
        if key==4 {return puppy_add_item(project,"assembly");}
    }
    if key==22 && mods&3 && !(mods&0x3c0) && pc_nodes(cad_project_part(project)) && !puppy_draft {
        return puppy_start_plane_chooser(project);
    }
    if key==69 && !(mods&0x3c3) {return puppy_workspace_switch(project);}
    if key==9 && !(mods&0x3c0) && pc_nodes(cad_project_part(project)) && !puppy_draft {
        puppy_sketch=0;puppy_picking_face=!puppy_picking_face;
        if puppy_picking_face {return puppy_title(project,"Click a face for the new sketch");}
        return puppy_title(project,0);
    }
    if key==63 && !cad_project_is_studio(project) {return puppy_next_item(project);}
    if key==25 && !(mods&0x3c0) && puppy_pending_face_index(project)>=0 {
        if puppy_draft {puppy_draft=0;puppy_sketch=0;puppy_anchor=0;}
        else {puppy_pending_face(project);puppy_sketch=1;puppy_draft=1;}
        puppy_picking_face=0;return puppy_title(project,0);
    }
    if !puppy_draft && key==25 && !(mods&0x3c0) && cad_project_part(project) {
        if !puppy_sketch && !j_get(puppy_feature(project),"sketchId") {return puppy_title(project,"Select a sketch-based feature");}
        puppy_sketch=!puppy_sketch;return puppy_title(project,0);}
    if (mods&192) && (key==8 || (key==19 && cad_project_is_studio(project))) {
        let extension=".stl";if mods&768 {extension=".3mf";}else if mods&3 {extension=".step";}
        if key==19 {extension=".pdf";}
        return puppy_export_shortcut(project,extension);
    }
    if (mods&192) && !(mods&3) && key==11 {return puppy_ehist_toggle();}
    if (mods&192) && !(mods&3) && key==17 {return puppy_new_project_begin(project);}
    if (mods&192) && (mods&3) && key==22 {return puppy_rename_file_begin(project);}
    if (mods&192) && key==22 {return puppy_save(project);}
    if (mods&192) && (key==29 || key==28) {
        let next=load64(puppy_history);
        if key==28 || (mods&3) {next=load64(puppy_history+8);}
        if next {
            let previous_item=cad_project_item(project);
            let part=cad_project_part(project);let owner=j_string(part,"id");let sketch="";
            let keep_part=part && !puppy_sketch;
            if puppy_draft && puppy_explicit_sketch && !puppy_line_report {sketch=j_string(puppy_draft_sketch(project),"id");}
            project=cad_project_open(next+24);
            let next_part=cad_project_part(project);
            keep_part=keep_part && m_eq(owner,j_string(next_part,"id"))
                && (!m_eq(j_encode(j_get(puppy_part_tree(part),"sketchVisibility")),
                          j_encode(j_get(puppy_part_tree(next_part),"sketchVisibility")))
                    || !m_eq(j_encode(j_get(puppy_part_tree(part),"planeVisibility")),
                             j_encode(j_get(puppy_part_tree(next_part),"planeVisibility")))
                    || !m_eq(j_encode(j_get(puppy_part_tree(part),"planeBounds")),
                             j_encode(j_get(puppy_part_tree(next_part),"planeBounds"))));
            if puppy_refresh(project) || puppy_history_try_recovery(project,cg_error) {
                puppy_history=next;puppy_doc_gen=puppy_doc_gen+1;puppy_anchor=0;puppy_planes_dirty=1;
                puppy_ehist_sync_active_snap(next);
                puppy_sketch_sel_clear();
                puppy_dim_hover_clear();puppy_dim_clear_target();
                let next_item=cad_project_item(project);
                if !m_eq(j_string(previous_item,"id"),j_string(next_item,"id")) {
                    puppy_workspace_clear_parent();
                    let parent=puppy_history_parent(next);
                    if load8(parent) {puppy_workspace_parent_id=puppy_snapshot(parent);}
                    puppy_design_select_item(next_item);
                }
                if keep_part {puppy_workspace_show_part(project);}
                if m_len(sketch) && m_eq(owner,j_string(cad_project_part(project),"id")) {
                    let index=puppy_workspace_sketch_index(project,sketch);
                    if index>=0 {puppy_draft_index=index;puppy_draft=1;puppy_sketch=1;puppy_empty=0;puppy_explicit_sketch=1;}
                    else {puppy_workspace_show_part(project);}
                }
            }else {project=cad_project_open(puppy_history+24);}
        }
        if puppy_patterns {puppy_sketch=1;puppy_draft=1;puppy_pattern_selection(0);return puppy_title(project,puppy_pattern_hint(project));}
        if puppy_line_report {
            puppy_symmetry_end();puppy_distance_cancel();let report=puppy_line_read(project,j_string(puppy_draft_sketch(project),"id"));
            if !report {return puppy_line_close(project);}puppy_line_cache(report);return puppy_title(project,puppy_line_label());
        }
        if puppy_history_rows {return puppy_history_select(project,j_parse(puppy_history_rows+24));}
        return puppy_title(project,0);
    }
    if !puppy_draft && !(mods&0x3c0) && (key==59 || key==46 || key==45 || key==87 || key==86) {
        let field=puppy_active_field(project);if !field {return 1;}
        if key==59 {return puppy_number_open(project,field);}
        let change=1000000;if key==45 || key==86 {change=-change;}
        if !puppy_write_field(project,field,load64(field+8)+change) {return puppy_title(project,cg_error);}
        return puppy_title(puppy_project_ro(),"Edited");
    }
    if cad_project_is_studio(project) {
        let updated=0;
        if key==43 {puppy_selected=puppy_selected+1;return puppy_title(project,0);}
        if key==19 && puppy_pick_id && j_get(project,"assembly") {
            updated=cad_studio_toggle_fixed(project,puppy_pick_id+24);
        }else {return 1;}
        if !updated || !puppy_upload(updated,cad_project_mesh(updated)) {return puppy_title(project,cg_error);}
        puppy_push(updated);return puppy_title(updated,"Edited");
    }
    if puppy_draft {if !(mods&0x3c0) {return puppy_draft_key(project,key,mods);}return 1;}
    let item=cad_project_item(project);
    if m_eq(j_string(item,"type"),"assembly") {
        if key==76 && !(mods&0x3c3) {return puppy_delete_selection(project);}
        if (key==13 || key==16) && !(mods&0x3c0) {return puppy_mate_begin(project,1);}
        if key==14 && !(mods&0x3c0) {
            puppy_collision_mode=!puppy_collision_mode;puppy_toolbar_dirty=1;
            if puppy_collision_mode {return puppy_title(project,"Collision stop enabled");}
            return puppy_title(project,"Collision stop disabled");
        }
        if key==10 && !(mods&0x3c0) {return puppy_mate_ground(project);}
        if key==19 && !(mods&0x3c0) {
            puppy_part_choice=puppy_part_choice+1;let part=puppy_insert_part_choice(project);
            return puppy_title(project,m_cat("Insert part: ",j_string(part,"name")));
        }
        if key==12 && !(mods&0x3c0) {
            let part=puppy_insert_part_choice(project);
            let updated=cad_project_insert_instance(project,j_string(part,"id"));
            if !updated || !puppy_refresh(updated) {return puppy_title(project,cg_error);}
            puppy_push(updated);return puppy_title(updated,m_cat("Inserted ",j_string(part,"name")));
        }
        if key==43 {puppy_mate_selection(0);puppy_selected=puppy_selected+1;return puppy_title(project,0);}
        if key==25 && !(mods&0x3c0) {
            let updated=cad_project_solve_assembly(project);
            if !updated {return puppy_title(project,cg_error);}
            if !puppy_refresh(updated) {return puppy_title(project,"Cannot display assembly");}
            if !m_eq(j_encode(updated),j_encode(project)) {puppy_push(updated);}
            return puppy_title(updated,"Solved placements");
        }
        return 1;
    }
    if key==43 {
        let feature=puppy_feature(project);
        puppy_property=(puppy_property+1)%puppy_property_count(feature,puppy_rectangle(project,feature));
        if !puppy_property {puppy_selected=puppy_selected+1;}
        if puppy_sketch && !j_get(puppy_feature(project),"sketchId") {puppy_sketch=0;}
        return puppy_title(project,0);
    }
    return 1;
}
fn puppy_open_face_sketch(project,face) {
    let updated=cad_project_add_face_sketch(project,face);
    if !updated || !puppy_refresh(updated) {return puppy_title(project,cg_error);}
    puppy_tool=0;puppy_push(updated);return puppy_title(updated,puppy_draft_hint());
}
fn puppy_pick_sketch(x,y) {
    let project=cad_project_open(puppy_history+24);
    let face=puppy_face_ray(project,x,y);
    if !face {return puppy_title(project,cg_error);}
    return puppy_open_face_sketch(project,face);
}
// Only the viewport may add segments to circles. Picking, projections and
// exports must address the same face numbers as the authored drawing.
fn puppy_display_mesh(project) {
    let saved=pc_circle_smooth_render;
    let mark=m_mark();
    pc_circle_smooth_render=1;
    let mesh=cad_project_mesh(project);
    // Viewport-only circle subdivision can push an otherwise editable
    // assembly over its mesh budget. Retry the authored geometry with the
    // original limits. Any failure of that geometry still reaches recovery.
    let why=j_string(mesh,"error");
    if ((m_len(why)>=16 && m_eq(m_slice(why,16),"Preview exceeds "))
        || m_eq(why,"Geometry polygon/vertex limit exceeded"))
        && m_eq(j_string(cad_project_item(project),"type"),"assembly") {
        m_reset(mark);
        pc_circle_smooth_render=0;
        mesh=cad_project_mesh(project);
    }
    pc_circle_smooth_render=saved;
    return mesh;
}
fn puppy_display_history(project,part) {
    let saved=pc_circle_smooth_render;
    pc_circle_smooth_render=!pc_part_has_projections(part) && !pc_part_has_edge_refs(part);
    let preview=cad_project_feature_history(project);
    pc_circle_smooth_render=saved;
    return preview;
}
fn puppy_refresh(project) {
    puppy_pcb3d_cam_leave();
    puppy_part_sketch_dirty=1;puppy_planes_dirty=1;puppy_sketch_ctx_invalidate();
    puppy_revolve_axis=0;puppy_explicit_sketch=0;puppy_draft_panning=0;
    puppy_forget_click();puppy_clear_pick();puppy_hover_clear();puppy_sketch_hover_clear();puppy_infer_reset();puppy_sketch_sel_clear();puppy_vmenu_close();puppy_tmenu_close();puppy_draft_notice_clear();puppy_design_drag_clear();puppy_asm_drag_clear();puppy_cdrag_clear();puppy_search_focus(0);
    if puppy_isolated && !m_eq(puppy_isolated_owner+24,j_string(cad_project_item(project),"id")) {puppy_end_isolation();puppy_sec3d_clear();}
    puppy_picking_face=0;
    let item=cad_project_item(project);let data=j_get(item,"data");
    let instances=j_get(data,"instances");
    if !cad_project_part(project) {
        puppy_history_diagnostic(0);
        if puppy_history_rows {
            if cad_project_is_studio(project) {
                let history=cad_studio_feature_history(project);let rows=j_get(history,"features");
                if pc_first(rows) {puppy_history_set_rows(rows);}else {puppy_history_close();}
            }else {puppy_history_close();}
        }
    }
    if m_eq(j_string(item,"type"),"assembly") && j_kind(instances)==3 && !pc_first(instances)
        && !cg_j_count(j_get(data,"mates")) && !cg_j_count(j_get(data,"actuators")) {
        puppy_end_isolation();puppy_empty=1;puppy_visible_count=0;puppy_sketch=0;puppy_draft=0;puppy_draft_exit_3d();return 1;
    }
    let mesh=0;
    let part=cad_project_part(project);
    puppy_active_is_part=part!=0;
    if part {
        let preview=puppy_display_history(project,part);
        if j_get(preview,"error") {return 0;}
        let rows=j_get(preview,"features");mesh=j_get(preview,"mesh");puppy_history_diagnostic(rows);
        if puppy_history_rows {puppy_history_set_rows(rows);}
        if !mesh && pc_legacy_sketch_only(part) {
            puppy_end_isolation();puppy_empty=0;puppy_sketch=1;puppy_draft=1;return 1;
        }
        if !mesh && pc_first(rows) {
            puppy_end_isolation();puppy_empty=1;puppy_visible_count=0;puppy_sketch=0;puppy_draft=0;puppy_draft_exit_3d();return 1;
        }
    }
    if !mesh {mesh=puppy_display_mesh(project);}
    let error=j_get(mesh,"error");
    if !error {
        if !puppy_upload(project,mesh) {return 0;}puppy_empty=0;
        puppy_history_recovery=0;
        if puppy_pending_face(project) {puppy_sketch=1;puppy_draft=1;return 1;}
        if puppy_draft || !cad_project_part(project) {puppy_sketch=0;puppy_property=0;}puppy_draft=0;puppy_draft_exit_3d();return 1;
    }
    if !m_eq(j_value(error),"Part has no evaluated solid") || puppy_feature(project) {return 0;}
    cg_begin();let sketch=puppy_draft_sketch(project);
    if !sketch {
        puppy_end_isolation();puppy_empty=1;puppy_visible_count=0;puppy_sketch=0;puppy_draft=0;puppy_draft_exit_3d();
        puppy_planes_half=50000000;puppy_planes_fit();render_orbit_fit(puppy_orbit);
        return 1;
    }
    let paths=cad_sketch_paths(pc_nodes(cad_project_part(project)),j_string(sketch,"id"));
    if !paths {return 0;}puppy_end_isolation();puppy_empty=0;puppy_sketch=1;puppy_draft=1;return 1;
}

fn puppy_editor_init(path,source,project,report) {
    puppy_path=path;puppy_revision=j_integer(project,"revision");
    if !puppy_view_open() {puppy_error(gui_error);return 0;}
    render_orbit_set_ortho(puppy_orbit,cad_project_is_studio(project));
    puppy_live_start();
    puppy_loft_view=m_take(56);puppy_step_view=m_take(render_orbit_state_bytes()+16);puppy_curve_coords=m_take(4096*16);let mark=m_mark();
    let normalized=0;
    if source && !j_get(report,"readOnly") {
        let rebuilt=cad_project_rebuild_projections(project);
        if rebuilt && rebuilt!=project && !m_eq(j_encode(project),j_encode(rebuilt)) {project=rebuilt;normalized=1;}
    }
    if !j_get(report,"readOnly") && !puppy_refresh(project) {
        if !source || !cg_error {
            let why=cg_error;if !why {why=gui_error;}if !why {why="Cannot display drawing";}
            puppy_error(why);puppy_view_close();return 0;
        }
        if !puppy_history_try_recovery(project,cg_error) {
            let message=puppy_snapshot(cg_error);m_reset(mark);cg_j_text(report,"readOnly",m_slice(message+24,load64(message+16)));
            puppy_drop(message);mark=m_mark();
        }
    }
    if j_get(report,"readOnly") {
        if !puppy_reader_begin(report,source) {puppy_view_close();puppy_error(gui_error);return 0;}
    }else if source && puppy_draft {puppy_fit_sketch(project,1);}
    puppy_projection_save_needed=normalized && !puppy_reader_report;
    let eh_saved=j_get(project,"editHistory");
    let had_eh=eh_saved!=0;
    if had_eh {puppy_j_remove(project,"editHistory");}
    if !source || puppy_projection_save_needed || had_eh {source=j_encode(project);}
    puppy_history=puppy_history_snapshot(source);puppy_root=puppy_history;puppy_saved_history=puppy_history;puppy_doc_gen=puppy_doc_gen+1;
    puppy_ehist_init(project,puppy_history,eh_saved);
    if !puppy_reader_report && !puppy_history_recovery {
        if puppy_step_input {puppy_step_begin(project);}
        else if cad_project_is_studio(project) {puppy_title(project,"PCAD design opened");}
        else if puppy_draft {puppy_title(project,puppy_draft_hint());}
        else if !cad_project_part(project) {puppy_title(project,"Assembly opened");}
        else if puppy_history_problem {puppy_title(project,puppy_history_problem+24);}
        else {puppy_title(project,"Tab selects a dimension");}
    }
    puppy_active_is_part=cad_project_part(project)!=0;
    if !puppy_active_is_part && !puppy_empty {puppy_asm_poses_ro(puppy_project_ro());}
    if puppy_product_startup {puppy_product_enter();}
    if sl_startup && !sl_enter(j_string(sl_startup,"--part"),j_get(sl_startup,"settings"),j_integer(sl_startup,"--layer")) {
        puppy_error(cg_error);m_reset(mark);puppy_editor_cleanup();return 0;
    }
    m_reset(mark);
    puppy_ed_event=gui_event();puppy_ed_running=1;puppy_ed_dirty=1;
    puppy_ed_drag_kind=0;puppy_ed_drag_x=0;puppy_ed_drag_y=0;
    puppy_ed_hover_pending=0;puppy_ed_hover_x=0;puppy_ed_hover_y=0;puppy_ed_wheel_dy=0;
    puppy_ed_last_bc=0;
    return 1;
}

fn puppy_embed_clear_pick() {
    puppy_first=0;puppy_last=0;
    puppy_pcb3d_sel_clear();
    if puppy_embed_picked_name {puppy_drop(puppy_embed_picked_name);puppy_embed_picked_name=0;}
    return 1;
}

fn puppy_embed_pick_at(x,y) {
    puppy_embed_clear_pick();
    let ray=puppy_ray(x,y);
    if !ray || puppy_empty {cg_error=0;return 1;}
    let project=puppy_project_ro();
    let parts=0;if puppy_catalog {parts=j_parse(puppy_catalog+24);}
    let hit=puppy_surface_pick_hit(project,ray,parts);
    cg_error=0;
    if puppy_pcb3d_scene_count>0 {
        let max_t=0x3fffffffffffffff;let can_pcb=1;
        if hit {
            let pt=load64(hit);let orig=load64(ray);let dir=load64(ray+8);
            let ax=0;if cg_abs(load64(dir+8))>cg_abs(load64(dir+ax)) {ax=8;}
            if cg_abs(load64(dir+16))>cg_abs(load64(dir+ax)) {ax=16;}
            let d_ax=load64(dir+ax);
            if cg_abs(d_ax)>=100 {
                max_t=((load64(pt+ax)-load64(orig+ax))*1000)/d_ax+1500;
                if max_t<0 {can_pcb=0;}
            }
        }
        let hk_p=m_take(8);let cid_p=m_take(8);let lbl_p=m_take(8);let t_p=m_take(8);
        if can_pcb && puppy_pcb3d_pick_hover_ray_max(1,ray,max_t,hk_p,cid_p,lbl_p,t_p) {
            puppy_pcb3d_sel_set(load64(hk_p),load64(cid_p));
            let lbl=load64(lbl_p);
            if lbl && m_len(lbl) {puppy_embed_picked_name=puppy_snapshot(lbl);}
            return 1;
        }
    }
    if hit && parts {
        let body=load64(hit+16);
        let entry=pc_find(parts,load64(body));
        if entry {
            puppy_first=j_integer(entry,"first");
            puppy_last=puppy_first+j_integer(entry,"count");
            let nm=j_string(entry,"name");
            if !m_len(nm) {nm=load64(body+8);}
            if nm && m_len(nm) {puppy_embed_picked_name=puppy_snapshot(nm);}
        }
    }
    return 1;
}

fn puppy_embed_event(event) {
    let kind=gui_event_kind(event);
    if kind==GUI_RESIZE || kind==GUI_EXPOSE {return 1;}
    if kind==GUI_FOCUS && !gui_event_code(event) {
        if puppy_button {puppy_view_end(0);}
        return 1;
    }
    // The Web host sends pinch steps while the two-finger pan is held.
    if kind==GUI_WHEEL && (!puppy_button || puppy_button==2) {
        puppy_zoom_wheel(gui_event_dy(event));
        if puppy_button==2 && !puppy_is_ortho() {
            // A perspective zoom changes the depth of the active pan plane.
            let win=load64(puppy_device);
            render_orbit_begin(puppy_orbit,puppy_view,RENDER_DRAG_PAN,puppy_pointer_x,puppy_pointer_y,0,gui_width(win),gui_height(win));
        }
        return 1;
    }
    if kind==GUI_KEY_DOWN {
        let key=gui_event_code(event);let mods=gui_event_modifiers(event);
        if mods&0x3c0 {return 0;}
        if key==GUI_KEY_LEFT {return puppy_camera_rotate(-8000,0);}
        if key==GUI_KEY_RIGHT {return puppy_camera_rotate(8000,0);}
        if key==GUI_KEY_UP_ARROW {return puppy_camera_rotate(0,8000);}
        if key==GUI_KEY_DOWN_ARROW {return puppy_camera_rotate(0,-8000);}
        if key==46 {puppy_zoom_wheel(1);return 1;}
        if key==45 {puppy_zoom_wheel(-1);return 1;}
        if key==74 || key==9 || key==39 {puppy_fit();return 1;}
        if key==18 {render_orbit_set_ortho(puppy_orbit,!puppy_is_ortho());return 1;}
        if key==44 && puppy_motion_open {
            puppy_motion_playing=!puppy_motion_playing;
            puppy_motion_last_tick=gui_ticks();
            return 1;
        }
        if key==GUI_KEY_ESCAPE {return puppy_embed_clear_pick();}
        if key>=30 && key<=35 {puppy_standard_view(key-30);render_orbit_fit(puppy_orbit);return 1;}
        return 0;
    }
    if kind==GUI_MOUSE_MOVE {
        puppy_pointer_x=gui_event_x(event);puppy_pointer_y=gui_event_y(event);
        if puppy_button {puppy_view_move(puppy_pointer_x,puppy_pointer_y);return 1;}
        return 0;
    }
    if kind==GUI_MOUSE_DOWN {
        let x=gui_event_x(event);let y=gui_event_y(event);let btn=gui_event_button(event);
        puppy_pointer_x=x;puppy_pointer_y=y;
        if puppy_button {return 0;}
        if btn==2 || btn==3 || (btn==1 && (gui_event_modifiers(event)&3)) {return puppy_view_down(2,x,y);}
        if btn==1 {return puppy_view_down(3,x,y);}
        return 0;
    }
    if kind==GUI_MOUSE_UP {
        let x=gui_event_x(event);let y=gui_event_y(event);let btn=gui_event_button(event);
        puppy_pointer_x=x;puppy_pointer_y=y;
        if puppy_button {
            let was_moved=puppy_moved;let was_orbit=(puppy_button==3);
            if was_moved {puppy_view_move(x,y);}
            puppy_view_end(0);
            if btn==1 && was_orbit && !was_moved {puppy_embed_pick_at(x,y);}
            return 1;
        }
        return 0;
    }
    return 0;
}

fn puppy_editor_step() {
    if !puppy_ed_running {return 0;}
    let event=puppy_ed_event;let running=puppy_ed_running;let dirty=puppy_ed_dirty;
    let drag_move_kind=puppy_ed_drag_kind;let drag_move_x=puppy_ed_drag_x;let drag_move_y=puppy_ed_drag_y;
    let hover_move_pending=puppy_ed_hover_pending;let hover_move_x=puppy_ed_hover_x;let hover_move_y=puppy_ed_hover_y;
    let wheel_pending_dy=puppy_ed_wheel_dy;let last_bc_target=puppy_ed_last_bc;
    let project=puppy_project_ro();
    while running && gui_poll(event) {
            let kind=gui_event_kind(event);
            if sl_active {
                let scratch=m_mark();cg_begin();
                hover_move_pending=0;drag_move_kind=0;wheel_pending_dy=0;
                if kind==GUI_QUIT || kind==GUI_CLOSE {sl_leave();running=puppy_close_request();dirty=1;}
                else if sl_view_event(event) {dirty=1;}
                m_reset(scratch);
            // Coalesce high-frequency pointer motion during live 3D drags, orbit/pan, 2D PCB drags, and Circuit drags/pans so queued OS events never stall the UI.
            }else if kind==GUI_MOUSE_MOVE && !puppy_reader_report && !puppy_panel_resize_mode
                && ((puppy_design_drag_active && (puppy_design_drag_kind==1 || puppy_design_drag_kind==4))
                    || (puppy_button>0 && !puppy_draft)
                    || (puppy_pcb_open && !puppy_pcb_view_3d && (puppy_pcb_panning || puppy_pcb_dragging || puppy_pcb_box_active))
                    || (puppy_sch_open && (puppy_sch_panning || puppy_sch_dragging || puppy_sch_box_active))) {
                drag_move_x=gui_event_x(event);drag_move_y=gui_event_y(event);
                puppy_pointer_x=drag_move_x;puppy_pointer_y=drag_move_y;
                if puppy_design_drag_active && (puppy_design_drag_kind==1 || puppy_design_drag_kind==4) {drag_move_kind=2;}
                else if puppy_pcb_open && !puppy_pcb_view_3d && (puppy_pcb_panning || puppy_pcb_dragging || puppy_pcb_box_active) {drag_move_kind=3;}
                else if puppy_sch_open && (puppy_sch_panning || puppy_sch_dragging || puppy_sch_box_active) {drag_move_kind=4;}
                else {drag_move_kind=1;}
                dirty=1;
            }else if kind==GUI_MOUSE_MOVE && !puppy_embed_mode && !puppy_product_view && !puppy_reader_report && !puppy_panel_resize_mode && !puppy_sec3d_drag_mode
                && !puppy_design_drag_active && !puppy_design_drag_armed && !puppy_button
                && !puppy_draft && !puppy_draft_panning && !puppy_draft_orbit_down && !puppy_anchor
                && !puppy_netlist_open && !puppy_sheet_scene && !puppy_history_rows
                && !puppy_mating && !puppy_props_open && !puppy_motion_open && !puppy_step_input
                && !puppy_patterns && !puppy_line_report && !puppy_number_text
                && !puppy_extrusion_open && !puppy_revolve_open && !puppy_shell_open
                && !puppy_tmenu_group && !puppy_vmenu_open && !puppy_menu_rows
                && !puppy_plane_chooser && !puppy_support_stage
                && !puppy_assembly_choice_kind && !puppy_design_menu_count {
                hover_move_pending=1;hover_move_x=gui_event_x(event);hover_move_y=gui_event_y(event);
                puppy_pointer_x=hover_move_x;puppy_pointer_y=hover_move_y;
            }else if kind==GUI_WHEEL && !puppy_reader_report && !puppy_panel_resize_mode
                && !puppy_design_drag_active && !puppy_design_drag_armed && !puppy_button
                && !puppy_draft && !puppy_draft_panning && !puppy_draft_orbit_down && !puppy_anchor
                && !puppy_pcb_open && !puppy_sch_open && !puppy_netlist_open && !puppy_bom_open && !puppy_mrc_open
                && !puppy_mating && !puppy_props_open && (!puppy_motion_open || puppy_embed_mode) && !puppy_step_input
                && !puppy_patterns && !puppy_line_report && !puppy_number_text
                && !puppy_extrusion_open && !puppy_revolve_open && !puppy_shell_open
                && !puppy_tmenu_group && !puppy_vmenu_open && !puppy_menu_rows
                && !puppy_plane_chooser && !puppy_support_stage && !puppy_sheet_scene
                && !puppy_assembly_choice_kind && !puppy_design_menu_count && !puppy_history_rows
                && !(!puppy_embed_mode && puppy_design_available() && puppy_design_open && puppy_pointer_x>=0 && puppy_pointer_x<puppy_design_width() && puppy_pointer_y>=76)
                && !(!puppy_embed_mode && puppy_tree_open && puppy_pointer_x>=0 && puppy_pointer_x<puppy_objects_width() && puppy_pointer_y>=76)
                && !(!puppy_embed_mode && puppy_ehist_open && puppy_pointer_x>=0 && puppy_pointer_x<puppy_ehist_width() && puppy_pointer_y>=76) {
                if puppy_product_view {puppy_product_clear_hover();}
                wheel_pending_dy=wheel_pending_dy+gui_event_dy(event);
            }else {
                if drag_move_kind {
                    let fmark=m_mark();cg_begin();
                    if drag_move_kind==2 && puppy_design_drag_active {
                        puppy_design_drag_update_target(puppy_project_ro(),drag_move_x,drag_move_y);
                    }else if drag_move_kind==1 && puppy_button>0 {
                        puppy_view_move(drag_move_x,drag_move_y);
                    }else if drag_move_kind==3 && puppy_pcb_open && !puppy_pcb_view_3d {
                        puppy_pcb_apply_drag_move(drag_move_x,drag_move_y);
                    }else if drag_move_kind==4 && puppy_sch_open {
                        puppy_sch_apply_drag_move(drag_move_x,drag_move_y);
                    }
                    m_reset(fmark);drag_move_kind=0;dirty=1;
                }
                if wheel_pending_dy {
                    let wmark=m_mark();cg_begin();
                    puppy_forget_click();puppy_hover_clear();
                    let wrem=wheel_pending_dy;let wstep=1;if wrem<0 {wstep=-1;}
                    while wrem {puppy_zoom_wheel(wstep);wrem=wrem-wstep;}
                    m_reset(wmark);wheel_pending_dy=0;dirty=1;
                }
                if hover_move_pending {
                    let hmark=m_mark();cg_begin();
                    let bct=puppy_breadcrumb_target(hover_move_x,hover_move_y);
                    if bct!=last_bc_target {last_bc_target=bct;puppy_toolbar_dirty=1;dirty=1;}
                    if puppy_panel_resize_sync_hover(hover_move_x,hover_move_y) {dirty=1;}
                    if !puppy_reader_report && !puppy_panel_resize_mode && (hover_move_y<76 || puppy_toolbar_hover_id) {
                        let cur=puppy_project_ro();
                        if puppy_toolbar_hover_update(cur,gui_width(load64(puppy_device)),hover_move_x,hover_move_y) {dirty=1;}
                    }
                    if puppy_pcb_open && puppy_pcb_view_3d {
                        if puppy_pcb3d_apply_hover_move(hover_move_x,hover_move_y) {dirty=1;}
                        if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
                    }else if puppy_pcb_open {
                        if puppy_pcb_apply_hover_move(hover_move_x,hover_move_y) {dirty=1;}
                        if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
                    }else if puppy_sch_open {
                        if puppy_sch_apply_hover_move(hover_move_x,hover_move_y) {dirty=1;}
                        if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
                    }else if puppy_bom_open {
                        if puppy_bom_hover_move(hover_move_x,hover_move_y) {dirty=1;}
                        if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
                    }else if puppy_mrc_open {
                        if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
                    }else {
                        if puppy_hover_3d_move(hover_move_x,hover_move_y) {dirty=1;}
                        if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
                    }
                    if puppy_tree_dirty || puppy_planes_dirty {dirty=1;}
                    m_reset(hmark);hover_move_pending=0;
                }
                let scratch=m_mark();cg_begin();
                let breadcrumb=0;
                if kind==GUI_KEY_DOWN || kind==GUI_KEY_UP {puppy_pattern_mods=gui_event_modifiers(event);}
                if kind==GUI_FOCUS && !gui_event_code(event) {puppy_pattern_mods=0;}
                if !puppy_embed_mode && !puppy_product_view && (kind==GUI_MOUSE_MOVE || kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_UP) {
                    let x=gui_event_x(event);let y=gui_event_y(event);
                    let target=puppy_breadcrumb_target(x,y);
                    if target!=last_bc_target {
                        last_bc_target=target;puppy_toolbar_dirty=1;dirty=1;
                    }
                    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 && !puppy_design_drag_armed && !puppy_panel_resize_mode {breadcrumb=target;}
                    puppy_pointer_x=x;puppy_pointer_y=y;
                    if kind==GUI_MOUSE_MOVE && !puppy_reader_report && puppy_panel_resize_sync_hover(x,y) {dirty=1;}
                    if kind==GUI_MOUSE_MOVE && !puppy_reader_report && !puppy_panel_resize_mode && (y<76 || puppy_toolbar_hover_id) {
                        let cur=puppy_project_ro();
                        if puppy_toolbar_hover_update(cur,gui_width(load64(puppy_device)),x,y) {dirty=1;}
                    }
                }
            if puppy_embed_mode {
                if kind==GUI_QUIT || kind==GUI_CLOSE {running=puppy_close_request();dirty=1;}
                else if puppy_embed_event(event) {dirty=1;}
            }
            else if puppy_product_view {
                if kind==GUI_QUIT || kind==GUI_CLOSE || (kind==GUI_MOUSE_DOWN && gui_event_button(event)==1
                    && puppy_close_button_hit(gui_width(load64(puppy_device)),gui_event_x(event),gui_event_y(event))) {
                    puppy_product_leave();running=puppy_close_request();dirty=1;
                }else if puppy_product_event(event) {dirty=1;}
            }
            else if puppy_reader_report {
                let result=puppy_reader_event(event);running=result!=0;
                if result==2 {dirty=1;}
            }
            else if breadcrumb {
                puppy_breadcrumb_navigate(cad_project_open(puppy_history+24),breadcrumb);dirty=1;
            }
            else if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 && !puppy_button && !puppy_design_drag_active && !puppy_panel_resize_mode
                && puppy_close_button_hit(gui_width(load64(puppy_device)),gui_event_x(event),gui_event_y(event)) {
                puppy_vmenu_close();puppy_tmenu_close();
                if puppy_sheet_scene {puppy_sheet_close();}
                running=puppy_close_request();dirty=1;
            }
            else if puppy_construction_ids && kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
                let x=gui_event_x(event);let y=gui_event_y(event);let current=cad_project_open(puppy_history+24);
                if y>=76 {puppy_construction_pick(current,x,y);}
                else if y>=42 && y<68 {puppy_action_bar(puppy_construction_actions(),0,gui_width(load64(puppy_device)),x);}
                dirty=1;
            }
            else if puppy_panel_resize_mode && puppy_panel_resize_event(event) {dirty=1;}
            else if puppy_number_event(event) {dirty=1;}
            else if puppy_feature_preview_event(event) {dirty=1;}
            else if puppy_panel_resize_event(event) {dirty=1;}
            else if (puppy_design_drag_armed || puppy_design_menu_count) && puppy_design_available() && puppy_objects_event(event) {dirty=1;}
            else if puppy_mate_event(event) {dirty=1;}
            else if puppy_props_event(event) {dirty=1;}
            else if puppy_motion_event(event) {dirty=1;}
            else if puppy_sch_event(event) {dirty=1;}
            else if puppy_pcb_event(event) {dirty=1;}
            else if puppy_bom_event(event) {dirty=1;}
            else if puppy_mrc_event(event) {dirty=1;}
            else if puppy_step_event(event) {dirty=1;}
            else if puppy_pattern_event(event) {dirty=1;}
            else if puppy_tmenu_event(event) {dirty=1;}
            else if puppy_plane_chooser && puppy_plane_event(event) {if kind==GUI_MOUSE_DOWN || puppy_planes_dirty {dirty=1;}}
            else if puppy_support_stage && puppy_support_event(event) {dirty=1;}
            else if puppy_ehist_open && puppy_ehist_event(event) {dirty=1;}
            else if puppy_design_available() && puppy_objects_event(event) {dirty=1;}
            else if puppy_assembly_choice_kind && puppy_assembly_choice_event(event) {if kind==GUI_MOUSE_DOWN {dirty=1;}}
            else if puppy_sheet_scene && (kind==GUI_QUIT || kind==GUI_CLOSE) {
                puppy_sheet_close();running=puppy_close_request();dirty=1;
            }
            else if puppy_sheet_scene && puppy_sheet_event(event) {if kind==GUI_MOUSE_DOWN {dirty=1;}}
            else if puppy_join_event(event) {dirty=1;}
            else if puppy_line_event(event) {dirty=1;}
            else if puppy_vmenu_event(event) {dirty=1;}
            else if puppy_context_event(event) {dirty=1;}
            else if puppy_sec3d_active && !puppy_draft && !puppy_sketch && !puppy_sch_open && !puppy_pcb_open && !puppy_bom_open && !puppy_mrc_open && puppy_sec3d_event(event) {dirty=1;}
            else if !puppy_netlist_open && !puppy_sch_open && !puppy_pcb_open && !puppy_bom_open && !puppy_mrc_open && kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 && !puppy_button && puppy_cube_click(puppy_pointer_x,puppy_pointer_y) {
                puppy_search_focus(0);puppy_forget_click();dirty=1;
            }else if !puppy_design_available() && !puppy_history_rows && puppy_objects_event(event) {dirty=1;}
            else if kind==GUI_QUIT || kind==GUI_CLOSE {running=puppy_close_request();dirty=1;}
            else if kind==GUI_KEY_DOWN {running=puppy_command(gui_event_code(event),gui_event_modifiers(event));dirty=1;}
            else if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
                let x=gui_event_x(event);let y=gui_event_y(event);
                let width=gui_width(load64(puppy_device));
                let current=0;let compact=0;
                if y<76 {
                    puppy_forget_click();current=puppy_project_ro();
                    compact=puppy_workspace_toolbar_compact(current,width);
                }
                if puppy_history_rows {
                    let current=puppy_project_ro();
                    if y>=42 && y<68 {running=puppy_compact_bar(0,width,current,x);}
                    else if x<puppy_objects_width() && y>=76 {puppy_history_click(current,y);}
                    dirty=1;
                }
                else if puppy_edge_kind {
                    let current=puppy_project_ro();
                    if y>=42 && y<68 {
                        if width<800 {puppy_compact_bar(0,width,current,x);}
                        else {puppy_action_bar(puppy_edge_actions(),0,width,x);}
                    }else if y>=76 {puppy_edge_pick(current,x,y);}
                    dirty=1;
                }
                else if !puppy_sketch && !puppy_empty && !compact && y>=6 && y<34 && x>=width-420 && x<width-335 && pc_nodes(cad_project_part(current)) && puppy_draft {
                    puppy_command(11,0);dirty=1;
                }
                else if puppy_loft_open {
                    if y>=42 && y<68 {
                        if width<800 {puppy_compact_bar(0,width,project,x);}
                        else {puppy_action_bar(puppy_loft_actions(),0,width,x);}
                    }
                    dirty=1;
                }
                else if !compact && y>=6 && y<34 && x>=width-505 && x<width-429 && pc_nodes(cad_project_part(current)) && puppy_draft {
                    puppy_command(38,0);dirty=1;
                }
                else if puppy_isolated && x>=12 && x<98 && y>=6 && y<37 {puppy_command(68,0);dirty=1;}
                else if !puppy_sketch && !puppy_empty && y>=6 && y<37 && puppy_objects_button(x) {puppy_command(23,0);dirty=1;}
                else if !puppy_sketch && !puppy_empty && y>=6 && y<37 && puppy_ehist_button(x) {puppy_ehist_toggle();dirty=1;}
                else if puppy_draft && !compact && y>=6 && y<34 && x>=12 && x<88 {puppy_command(37,0);dirty=1;}
                else if puppy_draft && !compact && y>=6 && y<37 && x>=width-420 && x<width-335 {
                    puppy_command(10,0);dirty=1;
                }
                else if !compact && y>=6 && y<37 && cad_project_is_studio(current) && x>=width-182 && x<width-54 {
                    puppy_command(18,0);dirty=1;
                }else if !compact && y>=6 && y<37 && cad_project_is_studio(current) && x>=width-302 && x<width-190 {
                    puppy_command(12,192);dirty=1;
                }else if !compact && y>=6 && y<37 && cad_project_is_studio(current) && pc_first(j_get(current,"nodes")) && x>=width-390 && x<width-310 {
                    puppy_command(64,0);dirty=1;
                }else if !compact && y>=6 && y<37 && !cad_project_is_studio(current) && puppy_draft && x>=width-151 && x<width-54 {
                    puppy_command(69,0);dirty=1;
                }else if compact && y>=42 && y<68 {
                    puppy_compact_bar(0,width,current,x);dirty=1;
                }else if y>=42 && y<68 {
                    let is_part=!puppy_draft && !cad_project_is_studio(current) && cad_project_part(current);
                    if (puppy_draft || puppy_camera_available()) && x>=width-46 && x<width-12 {puppy_command(74,0);}
                    else if cad_project_is_studio(current) && !puppy_empty && x>=width-132 && x<width-68 {puppy_command(8,195);}
                    else if x>=12 && x<64 {puppy_command(29,192);}
                    else if x>=70 && x<122 {puppy_command(28,192);}
                    else if x>=128 && x<164 {puppy_command(22,192);}
                    else if x>=164 && x<180 {puppy_tmenu_open(7,128);}
                    else if is_part {
                        let part_node=cad_project_part(current);let feat=puppy_feature(current);
                        if width>=920 && !puppy_empty && x>=width-326 && x<width-270 {sl_current();}
                        else if x>=width-264 && x<width-210 {puppy_bom_toggle(current);}
                        else if x>=width-204 && x<width-132 {puppy_netlist_toggle(current);}
                        else if !puppy_empty && x>=width-126 && x<width-92 {puppy_command(8,192);}
                        else if !puppy_empty && x>=width-86 && x<width-52 {puppy_command(8,195);}
                        else if pc_nodes(part_node) && x>=194 && x<228 {puppy_command(22,3);}
                        else if (pc_nodes(part_node) || pc_legacy_solid_part(part_node)) && puppy_draft_sketch(current) && x>=234 && x<268 {puppy_command(69,0);}
                        else if !puppy_sketch && !puppy_empty && pc_nodes(part_node) && x>=274 && x<308 {puppy_command(11,0);}
                        else if pc_nodes(part_node) && x>=314 && x<348 {puppy_command(38,0);}
                        else if ((pc_nodes(part_node) && feat) || (pc_legacy_solid_part(part_node) && !puppy_empty)) && x>=354 && x<388 {puppy_command(64,0);}
                        else if feat && puppy_line_button(current) && x>=394 && x<428 {puppy_command(65,0);}
                        else if feat {
                            let sx=puppy_part_step_x(current);
                            if x>=sx && x<sx+30 {puppy_command(45,0);}
                            else if x>=sx+36 && x<sx+66 {puppy_command(46,0);}
                            else if x>=sx+72 && x<sx+106 {puppy_command(59,0);}
                            else if x>=sx+116 && x<width-272 {puppy_command(43,0);}
                        }
                    }
                    else if cad_project_is_studio(current) {
                        let bom_x=width-192;if j_get(current,"electrical") {bom_x=width-270;}
                        if x>=bom_x && x<bom_x+54 {puppy_bom_toggle(current);}
                        else if j_get(current,"electrical") && x>=width-210 && x<width-138 {puppy_netlist_toggle(current);}
                        else if x>=194 && x<232 {puppy_command(45,0);}
                        else if x>=238 && x<276 {puppy_command(46,0);}
                        else if x>=288 && x<366 {puppy_command(43,0);}
                        else if x>=376 && x<444 {puppy_command(8,192);}
                        else if x>=452 && x<549 {puppy_command(19,0);}
                    }
                    else if puppy_draft {
                        if puppy_revolve_axis {
                            if x>=194 && x<270 {puppy_command(27,0);}
                            else if x>=278 && x<354 {puppy_command(28,0);}
                            else if x>=362 && x<438 {puppy_command(37,0);}
                        }else if puppy_curves_page {puppy_curve_bar(current,0,width,x);}
                        else if x>=width-86 && x<width-52 {puppy_command(7,0);}
                        else if x>=194 && x<228 {puppy_command(19,1);}
                        else if x>=234 && x<268 {puppy_command(15,0);}
                        else if x>=274 && x<300 {puppy_draft_select_tool(current,puppy_rect_tool);}
                        else if x>=300 && x<312 {puppy_tmenu_open(1,274);}
                        else if x>=314 && x<340 {puppy_draft_select_tool(current,puppy_circle_tool);}
                        else if x>=340 && x<352 {puppy_tmenu_open(2,314);}
                        else if x>=354 && x<380 {puppy_draft_select_tool(current,puppy_arc_tool);}
                        else if x>=380 && x<392 {puppy_tmenu_open(3,354);}
                        else if x>=394 && x<420 {puppy_draft_select_tool(current,puppy_poly_tool);}
                        else if x>=420 && x<432 {puppy_tmenu_open(4,394);}
                        else if x>=434 && x<460 {puppy_draft_select_tool(current,puppy_spline_tool);}
                        else if x>=460 && x<472 {puppy_tmenu_open(5,434);}
                        else if x>=474 && x<500 {puppy_draft_select_tool(current,puppy_point_tool);}
                        else if x>=500 && x<512 {puppy_tmenu_open(6,474);}
                        else if x>=522 && x<556 {puppy_command(27,0);}
                        else if x>=562 && x<608 {puppy_command(19,0);}
                        else {
                            let next_x=614;let handled=0;
                            if puppy_line_button(current) {
                                if x>=614 && x<648 {puppy_command(65,0);handled=1;}
                                next_x=654;
                            }
                            if !handled && puppy_draft_on_face(current) {
                                if x>=614 && x<676 {puppy_command(18,0);handled=1;}
                                next_x=682;
                            }
                            if !handled && puppy_pending_face_index(current)>=0 {
                                if x>=next_x && x<next_x+34 {puppy_command(25,0);handled=1;}
                                next_x=next_x+40;
                            }
                            if !handled && width>=860 && x>=next_x && x<next_x+34 {puppy_command(62,0);}
                        }
                    }
                    else if !cad_project_part(current) && m_eq(j_string(cad_project_item(current),"type"),"assembly") {
                        let data=j_get(cad_project_item(current),"data");
                        if x>=194 && x<228 {puppy_mate_begin_kind(current,1);}
                        else if x>=234 && x<268 {puppy_mate_begin_kind(current,2);}
                        else if x>=274 && x<308 {puppy_mate_begin_kind(current,3);}
                        else if width>=940 && !puppy_empty && x>=puppy_product_entry_x(width)-62 && x<puppy_product_entry_x(width)-6 {sl_current();}
                        else if x>=puppy_product_entry_x(width) && x<width-368 {puppy_product_enter();}
                        else if x>=width-362 && x<width-308 {puppy_mrc_toggle(current);}
                        else if x>=width-302 && x<width-248 {puppy_bom_toggle(current);}
                        else if x>=width-242 && x<width-170 {puppy_netlist_toggle(current);}
                        else if x>=width-164 && x<width-92 {puppy_motion_toggle(current);}
                        else if x>=width-86 && x<width-52 {puppy_command(14,0);}
                        else if puppy_servo(data) {
                            if x>=324 && x<354 {puppy_command(45,0);}
                            else if x>=360 && x<390 {puppy_command(46,0);}
                            else if x>=398 && x<puppy_product_entry_x(width)-6 {puppy_command(43,0);}
                        }
                    }
                    else if x>=194 && x<232 {puppy_command(45,0);}
                    else if x>=238 && x<276 {puppy_command(46,0);}
                    else if x>=288 && x<372 {
                        if cad_project_part(current) && puppy_draft_sketch(current) {puppy_command(69,0);}
                        else if !puppy_empty && x<366 {puppy_command(25,0);}
                    }
                    else if !puppy_empty && x>=376 && x<444 {puppy_command(8,192);}
                    else if x>=452 && x<560 && cad_project_part(current) {puppy_command(22,3);}
                    else if x>=452 {puppy_command(43,0);}
                    dirty=1;
                }
                else if puppy_picking_face && y>=76 {puppy_pick_sketch(x,y);dirty=1;}
                else if puppy_draft && y>=76 {puppy_draft_click(x,y);dirty=1;}
                else if !puppy_sketch && puppy_camera_available() && y>=76 {puppy_draft_notice_clear();puppy_view_down(1,x,y);dirty=1;}
            }
            else if kind==GUI_MOUSE_DOWN && gui_event_button(event)==3 && gui_event_y(event)>=42 && gui_event_y(event)<68
                && puppy_draft && !puppy_revolve_axis && !puppy_curves_page && !puppy_history_rows && !puppy_edge_kind && !puppy_loft_open
                && gui_event_x(event)>=274 && gui_event_x(event)<512 {
                let rx=gui_event_x(event);
                if rx>=274 && rx<312 {puppy_tmenu_open(1,274);dirty=1;}
                else if rx>=314 && rx<352 {puppy_tmenu_open(2,314);dirty=1;}
                else if rx>=354 && rx<392 {puppy_tmenu_open(3,354);dirty=1;}
                else if rx>=394 && rx<432 {puppy_tmenu_open(4,394);dirty=1;}
                else if rx>=434 && rx<472 {puppy_tmenu_open(5,434);dirty=1;}
                else if rx>=474 && rx<512 {puppy_tmenu_open(6,474);dirty=1;}
            }
            else if kind==GUI_MOUSE_DOWN && gui_event_button(event)==3 && gui_event_y(event)>=42 && gui_event_y(event)<68
                && gui_event_x(event)>=128 && gui_event_x(event)<180 && !puppy_history_rows && !puppy_edge_kind && !puppy_loft_open {
                let current=puppy_project_ro();
                if !puppy_workspace_toolbar_compact(current,gui_width(load64(puppy_device))) {
                    puppy_tmenu_open(7,128);dirty=1;
                }
            }
            else if kind==GUI_MOUSE_DOWN && gui_event_button(event)==3 && gui_event_y(event)>=42 && gui_event_y(event)<68
                && puppy_draft && !puppy_curves_page && !puppy_revolve_axis && !puppy_history_rows && !puppy_edge_kind && !puppy_loft_open
                && gui_event_x(event)>=562 && gui_event_x(event)<608 {
                let current=puppy_project_ro();
                if !puppy_workspace_toolbar_compact(current,gui_width(load64(puppy_device))) {
                    puppy_command(19,1);dirty=1;
                }
            }
            else if kind==GUI_MOUSE_DOWN && puppy_draft && gui_event_button(event)==2 && gui_event_y(event)>=76 {
                if puppy_draft_3d {puppy_view_down(2,gui_event_x(event),gui_event_y(event));}
                else {puppy_draft_pan_begin(gui_event_x(event),gui_event_y(event));dirty=1;}
            }
            else if kind==GUI_MOUSE_MOVE && puppy_draft_panning {
                puppy_draft_pan_move(gui_event_x(event),gui_event_y(event));dirty=1;
            }
            else if kind==GUI_MOUSE_UP && puppy_draft_panning && gui_event_button(event)==2 {
                puppy_draft_pan_end(gui_event_x(event),gui_event_y(event),1);dirty=1;
            }
            else if kind==GUI_MOUSE_DOWN && puppy_draft && gui_event_button(event)==3 && gui_event_y(event)>=76 {
                if puppy_anchor {
                    puppy_anchor=0;puppy_draft_notice_clear();
                    puppy_title(cad_project_open(puppy_history+24),"Drawing cancelled");dirty=1;
                }else {
                    puppy_draft_orbit_down=1;puppy_draft_orbit_moved=0;
                    puppy_draft_orbit_x=gui_event_x(event);puppy_draft_orbit_y=gui_event_y(event);
                }
            }
            else if kind==GUI_MOUSE_MOVE && puppy_draft_orbit_down {
                let ox=gui_event_x(event);let oy=gui_event_y(event);
                if !puppy_draft_orbit_moved && cg_abs(ox-puppy_draft_orbit_x)+cg_abs(oy-puppy_draft_orbit_y)>=4 {
                    puppy_draft_orbit_moved=1;
                    if !puppy_draft_3d {puppy_draft_enter_3d(cad_project_open(puppy_history+24));}
                    puppy_view_down(3,puppy_draft_orbit_x,puppy_draft_orbit_y);
                }
                if puppy_draft_orbit_moved {puppy_view_move(ox,oy);dirty=1;}
            }
            else if kind==GUI_MOUSE_UP && puppy_draft_orbit_down && gui_event_button(event)==3 {
                let moved=puppy_draft_orbit_moved;
                puppy_draft_orbit_down=0;puppy_draft_orbit_moved=0;
                if moved {
                    puppy_view_move(gui_event_x(event),gui_event_y(event));puppy_view_end(1);dirty=1;
                }else if puppy_sketch_right_click(gui_event_x(event),gui_event_y(event)) {dirty=1;}
            }
            else if kind==GUI_MOUSE_DOWN && puppy_camera_available() && gui_event_y(event)>=76 {
                let button=gui_event_button(event);
                if button==2 || button==3 {puppy_view_down(button,gui_event_x(event),gui_event_y(event));}
            }
            else if kind==GUI_MOUSE_MOVE && puppy_button {puppy_view_move(gui_event_x(event),gui_event_y(event));dirty=1;}
            else if kind==GUI_MOUSE_UP && puppy_button==gui_event_button(event) {
                let moved=puppy_moved;
                if moved {puppy_view_move(gui_event_x(event),gui_event_y(event));}
                if puppy_view_end(1) || moved {dirty=1;}
            }
            else if kind==GUI_FOCUS && !gui_event_code(event) {
                puppy_draft_orbit_down=0;puppy_draft_orbit_moved=0;
                if puppy_panel_resize_clear() {dirty=1;}
                if puppy_toolbar_hover_id {puppy_toolbar_hover_id=0;puppy_toolbar_dirty=1;dirty=1;}
                if puppy_draft_panning {puppy_draft_pan_end(0,0,0);dirty=1;}
                if puppy_button {puppy_view_end(0);dirty=1;}
                if puppy_hover_clear() || puppy_sketch_hover_clear() || puppy_tree_dirty || puppy_planes_dirty {dirty=1;}
            }
            else if kind==GUI_MOUSE_MOVE && puppy_anchor {
                let p=puppy_draft_point(gui_event_x(event),gui_event_y(event));
                puppy_mx=load64(p);puppy_my=load64(p+8);
                puppy_sketch_hover_move(gui_event_x(event),gui_event_y(event));
                if puppy_tool>=-2 && !puppy_revolve_axis && !puppy_line_report && !puppy_patterns && !puppy_construction_ids {
                    if puppy_sketch_hover_valid==2 {puppy_mx=puppy_sketch_hover_x;puppy_my=puppy_sketch_hover_y;}
                    else if puppy_infer_h_valid || puppy_infer_v_valid {
                        let sx=puppy_infer_sx;let sy=puppy_infer_sy;
                        if puppy_tool==0 {
                            if cg_abs(sx-puppy_ax)<10000 {sx=puppy_mx;}
                            if cg_abs(sy-puppy_ay)<10000 {sy=puppy_my;}
                        }
                        puppy_mx=sx;puppy_my=sy;
                    }
                }
                dirty=1;
            }
            else if kind==GUI_MOUSE_MOVE {
                if puppy_draft {if puppy_sketch_hover_move(gui_event_x(event),gui_event_y(event)) {dirty=1;}}
                else if !puppy_pcb_open && !puppy_sch_open && !puppy_netlist_open && !puppy_bom_open && !puppy_mrc_open && puppy_hover_3d_move(gui_event_x(event),gui_event_y(event)) {dirty=1;}
                if puppy_tree_dirty || puppy_planes_dirty {dirty=1;}
            }
            else if kind==GUI_WHEEL && puppy_draft && !puppy_draft_3d {
                let step=puppy_limit(puppy_draft_scale/4,1,1000);
                puppy_draft_scale=puppy_limit(puppy_draft_scale+gui_event_dy(event)*step,400,32000);dirty=1;
            }else if kind==GUI_WHEEL && !puppy_button {
                puppy_forget_click();puppy_hover_clear();
                puppy_zoom_wheel(gui_event_dy(event));dirty=1;
            }else if kind==GUI_RESIZE || kind==GUI_EXPOSE {dirty=1;}
            m_reset(scratch);
            }
        }
        if running && drag_move_kind {
            let fmark=m_mark();cg_begin();
            if drag_move_kind==2 && puppy_design_drag_active {
                puppy_design_drag_update_target(puppy_project_ro(),drag_move_x,drag_move_y);
            }else if drag_move_kind==1 && puppy_button>0 {
                puppy_view_move(drag_move_x,drag_move_y);
            }else if drag_move_kind==3 && puppy_pcb_open && !puppy_pcb_view_3d {
                puppy_pcb_apply_drag_move(drag_move_x,drag_move_y);
            }else if drag_move_kind==4 && puppy_sch_open {
                puppy_sch_apply_drag_move(drag_move_x,drag_move_y);
            }
            m_reset(fmark);drag_move_kind=0;dirty=1;
        }
        if running && wheel_pending_dy {
            let wmark=m_mark();cg_begin();
            puppy_forget_click();puppy_hover_clear();
            let wrem=wheel_pending_dy;let wstep=1;if wrem<0 {wstep=-1;}
            while wrem {puppy_zoom_wheel(wstep);wrem=wrem-wstep;}
            m_reset(wmark);wheel_pending_dy=0;dirty=1;
        }
        if running && hover_move_pending {
            let hmark=m_mark();cg_begin();
            let bct=puppy_breadcrumb_target(hover_move_x,hover_move_y);
            if bct!=last_bc_target {last_bc_target=bct;puppy_toolbar_dirty=1;dirty=1;}
            if puppy_panel_resize_sync_hover(hover_move_x,hover_move_y) {dirty=1;}
            if !puppy_reader_report && !puppy_panel_resize_mode && (hover_move_y<76 || puppy_toolbar_hover_id) {
                let cur=puppy_project_ro();
                if puppy_toolbar_hover_update(cur,gui_width(load64(puppy_device)),hover_move_x,hover_move_y) {dirty=1;}
            }
            if puppy_pcb_open && puppy_pcb_view_3d {
                if puppy_pcb3d_apply_hover_move(hover_move_x,hover_move_y) {dirty=1;}
                if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
            }else if puppy_pcb_open {
                if puppy_pcb_apply_hover_move(hover_move_x,hover_move_y) {dirty=1;}
                if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
            }else if puppy_sch_open {
                if puppy_sch_apply_hover_move(hover_move_x,hover_move_y) {dirty=1;}
                if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
            }else if puppy_bom_open {
                if puppy_bom_hover_move(hover_move_x,hover_move_y) {dirty=1;}
                if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
            }else if puppy_mrc_open {
                if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
            }else {
                if puppy_hover_3d_move(hover_move_x,hover_move_y) {dirty=1;}
                if puppy_design_available() && puppy_design_eye_move(hover_move_x,hover_move_y-76) {dirty=1;}
            }
            if puppy_tree_dirty || puppy_planes_dirty {dirty=1;}
            m_reset(hmark);hover_move_pending=0;
        }
        if running && puppy_live_poll() {dirty=1;}
        if running && (sl_active || sl_check_pid) && sl_tick() {dirty=1;}
        if running && puppy_motion_tick() {dirty=1;}
        if running && puppy_product_tick() {dirty=1;}
        if running && puppy_product_refresh_hover() {dirty=1;}
        if running && puppy_ar_race_tick() {dirty=1;}
        if running && puppy_caret_tick() {dirty=1;}
        if running && dirty {
            let scratch=m_mark();cg_begin();
            if !puppy_draw() {puppy_error(gui_error);running=0;}
            else if puppy_pending_title {
                // Publish the edit status once its updated frame has been presented.
                gui_title(load64(puppy_device),puppy_pending_title+24);
                puppy_drop(puppy_pending_title);puppy_pending_title=0;
            }
            m_reset(scratch);dirty=0;
        }
        puppy_ed_running=running;puppy_ed_dirty=dirty;
        puppy_ed_drag_kind=drag_move_kind;puppy_ed_drag_x=drag_move_x;puppy_ed_drag_y=drag_move_y;
        puppy_ed_hover_pending=hover_move_pending;puppy_ed_hover_x=hover_move_x;puppy_ed_hover_y=hover_move_y;
        puppy_ed_wheel_dy=wheel_pending_dy;puppy_ed_last_bc=last_bc_target;
        return running;
}

fn puppy_editor_cleanup() {
    puppy_live_stop();
    if sl_active {sl_leave();}
    if puppy_product_view {puppy_product_leave();}
    if puppy_reader_offsets {syscall(11,puppy_reader_offsets,(puppy_reader_count+1)*8,0,0,0,0);}
    puppy_distance_cancel();puppy_line_cancel_drag();if puppy_line_report {puppy_drop(puppy_line_report);}
    puppy_dim_cleanup();puppy_sketch_sel_ids_clear();puppy_vmenu_entity_clear();
    if puppy_number_text {puppy_number_close();}
    if puppy_support_sketch {puppy_support_end();}
    puppy_extrusion_close();puppy_revolve_close();puppy_shell_close();
    puppy_ar_race_close();
    puppy_workspace_clear_parent();
    puppy_sheet_close();puppy_step_clear();puppy_join_end_drag();puppy_join_select(0);puppy_split_ellipse_clear();
    if puppy_pending_title {puppy_drop(puppy_pending_title);}
    if puppy_title_prefix {puppy_drop(puppy_title_prefix);puppy_title_prefix=0;}
    puppy_forget_click();puppy_end_isolation();puppy_clear_pick();puppy_trim(puppy_root);puppy_rename_drop_path();puppy_sketch_face_cache_free();puppy_infer_close();if puppy_disk {puppy_drop(puppy_disk);}if puppy_status {puppy_drop(puppy_status);}puppy_view_close();return 0;
}

fn puppy_editor(path,source,project,report) {
    if !puppy_editor_init(path,source,project,report) {return 1;}
    while puppy_ed_running {
        puppy_editor_step();
        if puppy_ed_running {
            if sl_scanning {gui_wait(1);}
            else if sl_playing {gui_wait(16);}
            else if puppy_product_play {
                let left=16-(gui_ticks()-puppy_product_last_tick);
                if left>0 {gui_wait(left);}
            }else if veh_driving && puppy_motion_playing {
                let left=VDR_PERIOD-(gui_ticks()-puppy_motion_last_tick);
                if left>0 {gui_wait(left);}
            }else if (puppy_motion_open && puppy_motion_playing) || (puppy_ar_race_active && !puppy_ar_race_paused) {gui_wait(16);}
            else if puppy_live_fd>=0 {gui_wait(30);}else {gui_wait(100);}
        }
    }
    return puppy_editor_cleanup();
}
