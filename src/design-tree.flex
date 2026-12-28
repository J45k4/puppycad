// The design tree reads authored records, including sketches with no evaluated body.
// Selection and expansion use document-scoped keys. They never enter model history.
import "sketch-visibility.flex";
import "connector-editor.flex";
import "assembly-choice.flex";
import "rename.flex";

global puppy_design_open=1;
global puppy_design_focus=0;
global puppy_design_selection=0;
global puppy_design_entity=0;
global puppy_design_folds=0;
global puppy_design_scroll=0;
global puppy_design_menu_count=0;
global puppy_design_menu_blank=0;
global puppy_design_menu_x=0;
global puppy_design_menu_y=0;
global puppy_design_menu_choice=0;
global puppy_design_eye_row=-1;
global puppy_design_last_count=0;
global puppy_design_last_has_footer=0;
global puppy_design_hover_idx=-1;
global puppy_design_hover_plane=0;
global puppy_design_hover_gen=0;
global puppy_design_hover_scroll=-1;
global puppy_design_click_time=0;
global puppy_design_drag_armed=0;
global puppy_design_drag_active=0;
global puppy_design_drag_start_x=0;
global puppy_design_drag_start_y=0;
global puppy_design_drag_panel_x=0;
global puppy_design_drag_panel_y=0;
global puppy_design_drag_part_id=0;
global puppy_design_drag_part_name=0;
global puppy_design_drag_row_key=0;
global puppy_design_drag_kind=0;
global puppy_design_drag_nested=0;
global puppy_design_drag_target_kind=0;
global puppy_design_drag_target_id=0;
global puppy_design_drag_target_name=0;
global puppy_drag_preview_mesh=0;
global puppy_drag_preview_count=0;
global puppy_drag_preview_ready=0;
global puppy_drag_preview_active=0;
global puppy_drag_preview_cx=0;
global puppy_drag_preview_cy=0;
global puppy_drag_preview_cz=0;
global puppy_drag_preview_tx=0;
global puppy_drag_preview_ty=0;
global puppy_drag_preview_tz=0;
global puppy_keep_camera=0;
global PUPPY_DESIGN_MENU_WIDTH=162;
global PUPPY_DESIGN_MENU_ROW=26;

fn puppy_drag_preview_reset() {
    puppy_drag_preview_active=0;puppy_drag_preview_ready=0;puppy_drag_preview_count=0;
    puppy_drag_preview_tx=0;puppy_drag_preview_ty=0;puppy_drag_preview_tz=0;
    puppy_col_free();
    return 1;
}
fn puppy_drag_preview_prepare(project,part_id) {
    if puppy_drag_preview_ready {return puppy_drag_preview_ready>0;}
    if !part_id || !m_len(part_id) {puppy_drag_preview_ready=-1;return 0;}
    let staged=j_parse(j_encode(project));
    if puppy_design_drag_kind==4 {
        let bw=part_id;if m_eq(bw,"@auto") {bw="";}
        let linked=0;if m_len(bw) {linked=puppy_pcb_find_linked_part(j_get(staged,"items"),bw);}
        if !linked {
            let out_pid=m_take(8);store64(out_pid,0);
            staged=puppy_pcb_sync_to_3d(staged,bw,"","",0,0,out_pid,0);
            if !staged || !load64(out_pid) {cg_error=0;puppy_drag_preview_ready=-1;return 0;}
            part_id=load64(out_pid);
        }else {
            part_id=j_string(linked,"id");
        }
    }
    let path=pc_item_path_json(j_get(staged,"items"),part_id);
    if !path {puppy_drag_preview_ready=-1;return 0;}
    cg_j_set(staged,"selectedPath",path);
    let mesh=cad_project_mesh(staged);
    if !mesh || j_get(mesh,"error") {cg_error=0;puppy_drag_preview_ready=-1;return 0;}
    let low=cg_v(0,0,0);let high=cg_v(0,0,0);
    let vertices=puppy_mesh_vertices(mesh,low,high);
    if !vertices {cg_error=0;puppy_drag_preview_ready=-1;return 0;}
    let triangles=j_integer(mesh,"triangles");
    if triangles<=0 {puppy_drag_preview_ready=-1;return 0;}
    let data=m_take(triangles*84);let at=0;let corner=0;
    let part=pc_first(j_get(mesh,"parts"));
    let src_item=puppy_find_doc_item(j_get(staged,"items"),part_id);
    let drag_rgb=puppy_parse_rgb(j_string(src_item,"color"),0x7edcb8);
    let drag_mat=puppy_mat_id_from_name(j_string(src_item,"material"));
    while part {
        let id=pc_first(j_get(part,"triangles"));
        while id {
            m_copy(data+at,vertices+j_value(id)*12,12);
            puppy_vertex_color_mat(data+at,drag_rgb,drag_mat);
            gui__zero(data+at+16,12);
            at=at+28;corner=corner+1;id=load64(id+24);
        }
        part=load64(part+24);
    }
    if !corner {puppy_drag_preview_ready=-1;return 0;}
    if !puppy_drag_preview_mesh {
        puppy_drag_preview_mesh=puppy_shaded_mesh();
        if !puppy_drag_preview_mesh {puppy_drag_preview_ready=-1;return 0;}
    }
    if !render_mesh_upload(puppy_drag_preview_mesh,data,corner,0x88e4) {puppy_drag_preview_ready=-1;return 0;}
    puppy_drag_preview_cx=(load64(low)+load64(high))/2;
    puppy_drag_preview_cy=(load64(low+8)+load64(high+8))/2;
    puppy_drag_preview_cz=(load64(low+16)+load64(high+16))/2;
    if puppy_empty {
        let size=0;let k=0;
        while k<24 {
            let d=load64(high+k)-load64(low+k);
            if d>size {size=d;}
            k=k+8;
        }
        gui__zero(puppy_center,24);
        let rad=(size+999999)/1000000;
        if rad<10 {rad=10;}
        render_orbit_set_radius(puppy_orbit,rad*2);render_orbit_fit(puppy_orbit);
    }
    puppy_drag_preview_count=corner;puppy_drag_preview_ready=1;
    puppy_col_prepare_from_preview(project,mesh);
    return 1;
}
fn puppy_drag_preview_update(project,wx,wy) {
    if puppy_design_drag_target_kind!=2 || !puppy_design_drag_part_id {
        puppy_drag_preview_active=0;puppy_collision_hit=0;return 0;
    }
    if !puppy_drag_preview_prepare(project,puppy_design_drag_part_id+24) {
        puppy_drag_preview_active=0;puppy_collision_hit=0;return 0;
    }
    let ray=puppy_ray(wx,wy);
    if !ray {puppy_drag_preview_active=0;return 0;}
    let depth=puppy_distance()*1000;
    let pt=puppy_ray_at(ray,depth);
    let want_tx=puppy_limit(load64(pt)-puppy_drag_preview_cx,-500000000,500000000);
    let want_ty=puppy_limit(load64(pt+8)-puppy_drag_preview_cy,-500000000,500000000);
    let want_tz=puppy_limit(load64(pt+16)-puppy_drag_preview_cz,-500000000,500000000);
    let resolved=m_take(24);
    puppy_col_resolve(want_tx,want_ty,want_tz,resolved);
    puppy_drag_preview_tx=puppy_limit(load64(resolved),-500000000,500000000);
    puppy_drag_preview_ty=puppy_limit(load64(resolved+8),-500000000,500000000);
    puppy_drag_preview_tz=puppy_limit(load64(resolved+16),-500000000,500000000);
    puppy_drag_preview_active=1;
    return 1;
}
fn puppy_draw_drag_preview() {
    if !puppy_drag_preview_active || !puppy_drag_preview_mesh || !puppy_drag_preview_count {return 1;}
    let shift=m_take(12);
    render_float(shift,puppy_drag_preview_tx,1000000000);
    render_float(shift+4,puppy_drag_preview_ty,1000000000);
    render_float(shift+8,puppy_drag_preview_tz,1000000000);
    let sel_end=0;if puppy_collision_hit {sel_end=puppy_drag_preview_count;}
    render_studio_set_selection(puppy_material,0,sel_end);
    render_studio_set_motion(puppy_material,2,0,shift,0);
    let ok=render_studio_draw(puppy_device,puppy_material,puppy_drag_preview_mesh,4,0,puppy_drag_preview_count);
    render_studio_set_motion(puppy_material,0,0,0,0);
    return ok;
}

fn puppy_design_drag_clear_target() {
    let changed=puppy_design_drag_target_kind!=0;
    puppy_design_drag_target_kind=0;
    if puppy_design_drag_target_id {puppy_drop(puppy_design_drag_target_id);puppy_design_drag_target_id=0;changed=1;}
    if puppy_design_drag_target_name {puppy_drop(puppy_design_drag_target_name);puppy_design_drag_target_name=0;changed=1;}
    return changed;
}
fn puppy_design_drag_clear() {
    let was=puppy_design_drag_armed || puppy_design_drag_active;
    puppy_design_drag_armed=0;puppy_design_drag_active=0;
    puppy_design_drag_kind=0;puppy_design_drag_nested=0;
    if puppy_design_drag_part_id {puppy_drop(puppy_design_drag_part_id);puppy_design_drag_part_id=0;}
    if puppy_design_drag_part_name {puppy_drop(puppy_design_drag_part_name);puppy_design_drag_part_name=0;}
    if puppy_design_drag_row_key {puppy_drop(puppy_design_drag_row_key);puppy_design_drag_row_key=0;}
    puppy_design_drag_clear_target();
    puppy_drag_preview_reset();
    if was {puppy_tree_dirty=1;}
    return was;
}
fn puppy_design_items_have_type(items,want_type,want_folder) {
    let item=pc_first(items);
    while item {
        if want_folder && m_eq(j_string(item,"kind"),"folder") {return 1;}
        if want_type && m_eq(j_string(item,"type"),want_type) {return 1;}
        if m_eq(j_string(item,"kind"),"folder") && puppy_design_items_have_type(j_get(item,"items"),want_type,want_folder) {return 1;}
        item=load64(item+24);
    }
    return 0;
}
fn puppy_design_has_assembly(project) {
    if cad_project_is_studio(project) {return 0;}
    return puppy_design_items_have_type(j_get(project,"items"),"assembly",0);
}
fn puppy_design_has_folder(project) {
    if cad_project_is_studio(project) {return 0;}
    return puppy_design_items_have_type(j_get(project,"items"),0,1);
}
fn puppy_design_node_key_in(items,prefix,target_id) {
    let item=pc_first(items);
    while item {
        let id=j_string(item,"id");
        let kind=j_string(item,"type");
        if m_eq(j_string(item,"kind"),"folder") {kind="folder";}
        if !m_len(id) {id=puppy_design_item_name(item,kind);}
        let key=puppy_design_key(kind,id);
        if prefix && m_len(prefix) {key=m_cat(prefix,m_cat("/",key));}
        if m_eq(j_string(item,"id"),target_id) {return key;}
        if m_eq(kind,"folder") {
            let nested=puppy_design_node_key_in(j_get(item,"items"),key,target_id);
            if nested {return nested;}
        }
        item=load64(item+24);
    }
    return 0;
}
fn puppy_design_folder_key(project,folder_id) {
    return puppy_design_node_key_in(j_get(project,"items"),"",folder_id);
}
fn puppy_design_unfold_folder(project,folder_id) {
    if !puppy_design_folds || !folder_id || !m_len(folder_id) {return 0;}
    let key=puppy_design_folder_key(project,folder_id);
    if !key {return 0;}
    let folds=j_parse(puppy_design_folds+24);
    if j_get(folds,key) && !j_value(j_get(folds,key)) {
        puppy_drop(puppy_design_folds);
        cg_j_int(folds,key,1);
        puppy_design_folds=puppy_snapshot(j_encode(folds));
        puppy_tree_dirty=1;return 1;
    }
    return 0;
}
fn puppy_design_preserve_folds(project) {
    if cad_project_is_studio(project) {return 0;}
    let active=cad_project_item(project);
    if !active {return 0;}
    let key=puppy_design_node_key_in(j_get(project,"items"),"",j_string(active,"id"));
    if !key {return 0;}
    let folds=j_object();
    if puppy_design_folds {folds=j_parse(puppy_design_folds+24);}
    if j_get(folds,key) {return 0;}
    if puppy_design_folds {puppy_drop(puppy_design_folds);}
    cg_j_int(folds,key,1);
    puppy_design_folds=puppy_snapshot(j_encode(folds));
    return 1;
}
fn puppy_design_drag_try_arm(x,y) {
    if puppy_assembly_choice_kind || !puppy_design_open {return 0;}
    let w=puppy_design_width();let h=gui_height(load64(puppy_device))-76;
    if y<72 || (y>=h-36 && y<h-9) {return 0;}
    let project=puppy_project_ro();
    if cad_project_is_studio(project) {return 0;}
    let has_asm=puppy_design_has_assembly(project);
    let has_folder=puppy_design_has_folder(project);
    if !has_asm && !has_folder {return 0;}
    let rows=puppy_design_rows(project);
    let selected=puppy_design_selected(rows);
    if y>=h-96 && selected && puppy_connector_row(selected) && puppy_design_owner(selected)==cad_project_item(project) {return 0;}
    let r=puppy_design_hit(rows,y,h);if !r {return 0;}
    let rkind=load64(r+16);let dkind=0;
    if m_eq(rkind,"part") && (has_asm || has_folder) {dkind=1;}
    else if m_eq(rkind,"assembly") && has_folder {dkind=2;}
    else if m_eq(rkind,"folder") && has_folder {dkind=3;}
    else if !cad_project_is_studio(project) && has_asm
        && (m_eq(rkind,"electrical") || m_eq(rkind,"pcb") || m_eq(rkind,"board")) {dkind=4;}
    if !dkind {return 0;}
    if load64(r+56) && x<26+load64(r+40)*13 {return 0;}
    let node=load64(r+24);let part_id=j_string(node,"id");
    let drag_label=load64(r);
    if dkind==4 {
        if m_eq(rkind,"board") {
            part_id=j_string(node,"id");
        }else {
            let b=puppy_pcb_active_board(project);
            if b {part_id=j_string(b,"id");}
            else {part_id="@auto";}
            if m_eq(rkind,"pcb") {
                drag_label=puppy_pcb_default_name(puppy_netlist_electrical(project),b);
            }
        }
    }
    if !m_len(part_id) {return 0;}
    puppy_design_drag_clear();
    puppy_design_drag_armed=1;puppy_design_drag_active=0;
    puppy_design_drag_kind=dkind;
    puppy_design_drag_nested=load64(r+32)!=0 && dkind!=4;
    puppy_design_drag_start_x=x;puppy_design_drag_start_y=y+76;
    puppy_design_drag_panel_x=x;puppy_design_drag_panel_y=y;
    puppy_design_drag_part_id=puppy_snapshot(part_id);
    puppy_design_drag_part_name=puppy_snapshot(drag_label);
    puppy_design_drag_row_key=puppy_snapshot(load64(r+8));
    return 1;
}
fn puppy_design_drag_update_target(project,wx,wy) {
    let kind=0;let tid=0;let tname=0;
    let dw=puppy_design_width();let h=gui_height(load64(puppy_device))-76;
    let src_id="";if puppy_design_drag_part_id {src_id=puppy_design_drag_part_id+24;}
    if wy>=76 && wx>=0 && wx<dw {
        let r=puppy_design_hit(puppy_design_rows(project),wy-76,h);
        if r {
            let rkind=load64(r+16);
            if m_eq(rkind,"folder") && puppy_design_drag_kind!=4 {
                let fid=j_string(load64(r+24),"id");
                let src=pc_find(j_get(project,"items"),src_id);
                let invalid=m_eq(src_id,fid) || (puppy_design_drag_kind==3 && src && pc_find(j_get(src,"items"),fid));
                if !invalid && m_len(fid) {
                    kind=3;tid=fid;tname=load64(r);
                }
            }else if puppy_design_drag_kind==1 || puppy_design_drag_kind==4 {
                let owner=puppy_design_owner(r);
                if owner && m_eq(j_string(owner,"type"),"assembly") {
                    kind=1;tid=j_string(owner,"id");tname=puppy_design_item_name(owner,"assembly");
                }
            }
        }else if puppy_design_drag_nested && puppy_design_drag_kind!=4 && wy>=148 && wy<h+76-96 {
            kind=4;tid="";tname="Top level";
        }
    }else if wy>=76 && wx>=dw && (puppy_design_drag_kind==1 || puppy_design_drag_kind==4)
        && !puppy_draft && !puppy_sheet_scene && !puppy_netlist_open && !puppy_sch_open && !puppy_pcb_open && !puppy_bom_open {
        let item=cad_project_item(project);
        if item && m_eq(j_string(item,"type"),"assembly") {
            kind=2;tid=j_string(item,"id");tname=puppy_design_item_name(item,"assembly");
        }
    }
    let same=kind==puppy_design_drag_target_kind
        && ((!tid && !puppy_design_drag_target_id) || (tid && puppy_design_drag_target_id && m_eq(tid,puppy_design_drag_target_id+24)));
    if !same {
        puppy_design_drag_clear_target();
        if kind {
            puppy_design_drag_target_kind=kind;
            if tid {puppy_design_drag_target_id=puppy_snapshot(tid);}
            if tname {puppy_design_drag_target_name=puppy_snapshot(tname);}
        }
        puppy_tree_dirty=1;
    }
    puppy_drag_preview_update(project,wx,wy);
    return !same || puppy_drag_preview_active;
}
fn puppy_design_find_first_assembly(items) {
    let item=pc_first(items);
    while item {
        if m_eq(j_string(item,"type"),"assembly") {return item;}
        if m_eq(j_string(item,"kind"),"folder") {
            let sub=puppy_design_find_first_assembly(j_get(item,"items"));
            if sub {return sub;}
        }
        item=load64(item+24);
    }
    return 0;
}
fn puppy_design_insert_electrical(project,board_id,board_name,target_asm_id,had_preview,ptx,pty,ptz) {
    if cad_project_is_studio(project) {return puppy_title(project,"Sync 3D requires a native v4 project");}
    if !m_len(target_asm_id) {return puppy_title(project,"Select an assembly");}
    let assembly=puppy_find_doc_item(j_get(project,"items"),target_asm_id);
    if !assembly || !m_eq(j_string(assembly,"type"),"assembly") {return puppy_title(project,"Select an assembly");}
    let asm_name=puppy_design_item_name(assembly,"assembly");
    let staged=j_parse(j_encode(project));
    let bw=board_id;if !bw || m_eq(bw,"@auto") {bw="";}
    let out_pid=m_take(8);store64(out_pid,0);
    staged=puppy_pcb_sync_to_3d(staged,bw,"","",0,0,out_pid,0);
    if !staged || !load64(out_pid) {
        let why=cg_error;if !why {why="Cannot sync PCB to 3D";}
        return puppy_title(project,why);
    }
    let synced_pid=load64(out_pid);
    let selection=pc_item_path_json(j_get(staged,"items"),target_asm_id);
    if !selection {return puppy_title(project,"Select an assembly");}
    cg_j_set(staged,"selectedPath",selection);
    let updated=cad_project_insert_instance(staged,synced_pid);
    if !updated {
        let why=cg_error;if !why {why="Cannot insert PCB into assembly";}
        return puppy_title(project,why);
    }
    if had_preview {
        let new_asm=cad_project_item(updated);
        let new_inst=pc_first(j_get(j_get(new_asm,"data"),"instances"));
        while new_inst && load64(new_inst+24) {new_inst=load64(new_inst+24);}
        if new_inst {
            let new_id=j_string(new_inst,"id");
            let placed=cad_project_set_instance_component(updated,new_id,"translation","x",ptx);
            if placed {placed=cad_project_set_instance_component(placed,new_id,"translation","y",pty);}
            if placed {placed=cad_project_set_instance_component(placed,new_id,"translation","z",ptz);}
            if placed {updated=placed;}
        }
    }
    let previous_item=cad_project_item(project);
    puppy_netlist_open=0;puppy_sch_open=0;puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_bom_open=0;
    if had_preview {puppy_keep_camera=1;}
    let refreshed=puppy_refresh(updated);
    puppy_keep_camera=0;
    if !refreshed {
        let why=cg_error;if !why {why="Cannot display assembly";}
        return puppy_title(project,why);
    }
    if previous_item!=assembly {
        puppy_design_preserve_folds(project);
        puppy_workspace_clear_parent();
    }
    puppy_selected=0;puppy_property=0;puppy_anchor=0;puppy_revolve_axis=0;puppy_part_choice=0;puppy_sketch=0;
    let active_asm=cad_project_item(updated);
    let asm_key=puppy_design_node_key_in(j_get(updated,"items"),"",j_string(active_asm,"id"));
    if !asm_key {asm_key=puppy_design_key("assembly",j_string(active_asm,"id"));}
    if puppy_design_folds {
        let folds=j_parse(puppy_design_folds+24);
        if j_get(folds,asm_key) && !j_value(j_get(folds,asm_key)) {
            puppy_drop(puppy_design_folds);
            cg_j_int(folds,asm_key,1);
            puppy_design_folds=puppy_snapshot(j_encode(folds));
        }
    }
    let instances=j_get(j_get(active_asm,"data"),"instances");
    let last_inst=pc_first(instances);
    while last_inst && load64(last_inst+24) {last_inst=load64(last_inst+24);}
    if last_inst {
        let inst_key=m_cat(asm_key,m_cat("/",puppy_design_key("instance",j_string(last_inst,"id"))));
        puppy_design_select(inst_key);
    }else {
        puppy_design_select(asm_key);
    }
    puppy_push(updated);puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    let dlabel=board_name;if !dlabel || !m_len(dlabel) {dlabel="PCB";}
    return puppy_title(updated,m_cat("Inserted ",m_cat(dlabel,m_cat(" into ",asm_name))));
}
fn puppy_design_drag_drop(wx,wy) {
    let project=cad_project_open(puppy_history+24);
    puppy_design_drag_update_target(project,wx,wy);
    let part_id=0;let part_name=0;let target_kind=puppy_design_drag_target_kind;
    let target_id="";let target_name=0;let drag_kind=puppy_design_drag_kind;
    let had_preview=puppy_drag_preview_active && target_kind==2;
    let ptx=puppy_drag_preview_tx;let pty=puppy_drag_preview_ty;let ptz=puppy_drag_preview_tz;
    if puppy_design_drag_part_id {part_id=m_slice(puppy_design_drag_part_id+24,m_len(puppy_design_drag_part_id+24));}
    if puppy_design_drag_part_name {part_name=m_slice(puppy_design_drag_part_name+24,m_len(puppy_design_drag_part_name+24));}
    if puppy_design_drag_target_id {target_id=m_slice(puppy_design_drag_target_id+24,m_len(puppy_design_drag_target_id+24));}
    if puppy_design_drag_target_name {target_name=m_slice(puppy_design_drag_target_name+24,m_len(puppy_design_drag_target_name+24));}
    puppy_design_drag_clear();
    puppy_tree_dirty=1;
    if !target_kind || !part_id {
        if drag_kind==1 {return puppy_title(project,"Drop a part onto an assembly or folder");}
        if drag_kind==4 {return puppy_title(project,"Drop an electrical board onto an assembly");}
        return puppy_title(project,"Drop onto a folder");
    }
    if drag_kind==4 {
        return puppy_design_insert_electrical(project,part_id,part_name,target_id,had_preview,ptx,pty,ptz);
    }
    if target_kind==3 || target_kind==4 {
        let updated=cad_project_move_to_folder(project,part_id,target_id);
        if !updated {
            let why=cg_error;if !why {why="Cannot move item";}
            return puppy_title(project,why);
        }
        if target_kind==3 && m_len(target_id) {puppy_design_unfold_folder(updated,target_id);}
        let key=puppy_design_node_key_in(j_get(updated,"items"),"",part_id);
        if key {puppy_design_select(key);}
        puppy_push(updated);puppy_tree_dirty=1;puppy_toolbar_dirty=1;
        return puppy_title(updated,m_cat("Moved ",m_cat(part_name,m_cat(" to ",target_name))));
    }
    if !m_len(target_id) {return puppy_title(project,"Select an assembly");}
    let assembly=pc_find(j_get(project,"items"),target_id);
    if !assembly {return puppy_title(project,"Select an assembly");}
    let staged=j_parse(j_encode(project));
    let selection=pc_item_path_json(j_get(staged,"items"),target_id);
    if !selection {return puppy_title(project,"Select an assembly");}
    cg_j_set(staged,"selectedPath",selection);
    let updated=cad_project_insert_instance(staged,part_id);
    if !updated {
        let why=cg_error;if !why {why="Cannot insert part into assembly";}
        return puppy_title(project,why);
    }
    if had_preview {
        let new_asm=cad_project_item(updated);
        let new_inst=pc_first(j_get(j_get(new_asm,"data"),"instances"));
        while new_inst && load64(new_inst+24) {new_inst=load64(new_inst+24);}
        if new_inst {
            let new_id=j_string(new_inst,"id");
            let placed=cad_project_set_instance_component(updated,new_id,"translation","x",ptx);
            if placed {placed=cad_project_set_instance_component(placed,new_id,"translation","y",pty);}
            if placed {placed=cad_project_set_instance_component(placed,new_id,"translation","z",ptz);}
            if placed {updated=placed;}
        }
    }
    let previous_item=cad_project_item(project);
    if had_preview {puppy_keep_camera=1;}
    let refreshed=puppy_refresh(updated);
    puppy_keep_camera=0;
    if !refreshed {
        let why=cg_error;if !why {why="Cannot display assembly";}
        return puppy_title(project,why);
    }
    if previous_item!=assembly {
        puppy_design_preserve_folds(project);
        puppy_workspace_clear_parent();
    }
    puppy_selected=0;puppy_property=0;puppy_anchor=0;puppy_revolve_axis=0;puppy_part_choice=0;puppy_sketch=0;
    let active_asm=cad_project_item(updated);
    let asm_key=puppy_design_node_key_in(j_get(updated,"items"),"",j_string(active_asm,"id"));
    if !asm_key {asm_key=puppy_design_key("assembly",j_string(active_asm,"id"));}
    if puppy_design_folds {
        let folds=j_parse(puppy_design_folds+24);
        if j_get(folds,asm_key) && !j_value(j_get(folds,asm_key)) {
            puppy_drop(puppy_design_folds);
            cg_j_int(folds,asm_key,1);
            puppy_design_folds=puppy_snapshot(j_encode(folds));
        }
    }
    let instances=j_get(j_get(active_asm,"data"),"instances");
    let last_inst=pc_first(instances);
    while last_inst && load64(last_inst+24) {last_inst=load64(last_inst+24);}
    if last_inst {
        let inst_key=m_cat(asm_key,m_cat("/",puppy_design_key("instance",j_string(last_inst,"id"))));
        puppy_design_select(inst_key);
    }else {
        puppy_design_select(asm_key);
    }
    puppy_push(updated);puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    return puppy_title(updated,m_cat("Inserted ",m_cat(part_name,m_cat(" into ",target_name))));
}
fn puppy_design_drag_event(event) {
    if !puppy_design_drag_armed {return 0;}
    let kind=gui_event_kind(event);
    if kind==GUI_MOUSE_MOVE {
        let wx=gui_event_x(event);let wy=gui_event_y(event);
        if !puppy_design_drag_active && cg_abs(wx-puppy_design_drag_start_x)+cg_abs(wy-puppy_design_drag_start_y)>=6 {
            puppy_design_drag_active=1;puppy_design_click_time=0;puppy_tree_dirty=1;
        }
        if puppy_design_drag_active {
            puppy_design_drag_update_target(puppy_project_ro(),wx,wy);
        }
        return 1;
    }
    if kind==GUI_MOUSE_UP && gui_event_button(event)==1 {
        let wx=gui_event_x(event);let wy=gui_event_y(event);
        if !puppy_design_drag_active {
            let px=puppy_design_drag_panel_x;let py=puppy_design_drag_panel_y;
            puppy_design_drag_clear();
            return puppy_design_click(px,py);
        }
        return puppy_design_drag_drop(wx,wy);
    }
    if kind==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE {
        puppy_design_drag_clear();
        return puppy_title(puppy_project_ro(),"Drag cancelled");
    }
    if kind==GUI_FOCUS && !gui_event_code(event) {
        puppy_design_drag_clear();return 1;
    }
    return kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_UP || kind==GUI_WHEEL;
}

fn puppy_design_available() {
    return !puppy_plane_chooser && !puppy_support_stage && !puppy_reader_report && !puppy_tree_open && !puppy_history_rows && !puppy_step_input && !(puppy_mating && !puppy_mate_preset)
        && !puppy_line_report && (!puppy_number_text || puppy_rename_mode==1 || puppy_dim_target_id) && !puppy_loft_open && !puppy_patterns && !puppy_edge_kind && !puppy_construction_ids;
}
fn puppy_design_toggle() {
    if puppy_assembly_choice_kind {return puppy_assembly_choice_cancel(puppy_project_ro());}
    puppy_panel_resize_clear();
    puppy_ehist_open=0;
    puppy_design_menu_close();puppy_design_eye_clear();puppy_design_drag_clear();puppy_design_click_time=0;
    puppy_design_focus=0;puppy_search_focus(0);puppy_query_set("");puppy_design_open=puppy_tree_open || !puppy_design_open;puppy_tree_open=0;
    puppy_tree_dirty=1;return 1;
}
fn puppy_design_width() {
    if puppy_design_custom_width {return puppy_panel_clamp_width(1,puppy_design_custom_width);}
    let w=gui_width(load64(puppy_device));return puppy_limit(w/3,130,254);
}
fn puppy_design_name(node,fallback) {
    let name=j_string(node,"name");if m_len(name) {return name;}
    let id=j_string(node,"id");if m_len(id) {return id;}return fallback;
}
fn puppy_design_item_name(item,kind) {
    let name=puppy_design_name(item,kind);
    if !m_eq(j_string(item,"id"),"native-part-1") || !m_eq(kind,"part") {return name;}
    if m_eq(name,puppy_path_stem(puppy_path)) {return "Part 1";}
    return name;
}
// Each row holds the label, key, kind, document record, parent, depth,
// initial expansion, child flag, search match, current expansion, row visibility
// and whether the sketch is shown in Part.
fn puppy_design_key(kind,id) {return m_cat(kind,m_cat(m_int(m_len(id)),m_cat("/",id)));}
fn puppy_design_row(rows,parent,kind,node,label,open) {
    let id=j_string(node,"id");
    if m_eq(kind,"electrical") && !m_len(id) {id="electrical";}
    if !m_len(id) {id=label;}
    let key=puppy_design_key(kind,id);
    if m_eq(kind,"connector") {key=puppy_connector_key(j_string(node,"instanceId"),id);}
    let depth=0;if parent {key=m_cat(load64(parent+8),m_cat("/",key));depth=load64(parent+40)+1;store64(parent+56,1);}
    let row=m_take(104);gui__zero(row,104);
    store64(row,label);store64(row+8,key);store64(row+16,kind);store64(row+24,node);store64(row+32,parent);
    store64(row+40,depth);store64(row+48,open);cg_push(rows,row);return row;
}
fn puppy_design_list(rows,parent,records,kind) {
    let node=pc_first(records);while node {
        puppy_design_row(rows,parent,kind,node,puppy_design_name(node,kind),0);node=load64(node+24);
    }
}
fn puppy_design_group(rows,parent,records,kind,label,open) {
    if !pc_first(records) {return 0;}
    let group=puppy_design_row(rows,parent,"group",0,label,open);puppy_design_list(rows,group,records,kind);return group;
}
fn puppy_design_node(rows,parent,node,nodes,used) {
    let kind=j_string(node,"type");let name=puppy_design_name(node,kind);
    let row=puppy_design_row(rows,parent,kind,node,name,0);
    if !m_eq(kind,"sketch") {return row;}
    store64(row+88,puppy_sketch_displayed(load64(parent+24),node,used));
    let projected=puppy_projected_entities(node);
    let id=j_string(node,"id");let entity=pc_first(nodes);while entity {
        let type=j_string(entity,"type");
        if m_eq(j_string(entity,"sketchId"),id) && !pc_model_feature(entity) {
            let geom=j_string(j_get(entity,"primitive"),"type");if !m_len(geom) {geom=type;if m_len(type)>6 && m_eq(m_slice(type,6),"sketch") {geom=type+6;}}
            if m_eq(geom,"CornerRectangle") {geom="Corner rectangle";}
            if pc_capsule_entity(entity) {geom="Slot";}
            if pc_polygon_entity(entity) {geom="Polygon";}
            if j_get(projected,j_string(entity,"id")) {
                let kind=pc_projection_kind(entity);
                geom="Projected line";
                if kind==2 {geom="Projected circle";}else if kind==3 {geom="Projected arc";}
            }
            let name=j_string(entity,"name");if m_len(name) {geom=name;}
            puppy_design_row(rows,row,"geometry",entity,geom,0);
        }entity=load64(entity+24);
    }
    puppy_design_group(rows,row,j_get(node,"relations"),"relation","Constraints",0);
    puppy_design_group(rows,row,j_get(node,"variables"),"variable","Variables",0);
    puppy_design_group(rows,row,j_get(node,"dimensions"),"dimension","Dimensions",0);
    return row;
}
fn puppy_design_part(rows,parent,part,active_sketch_id) {
    if pc_legacy_solid_part(part) {
        let data=j_get(part,"data");let step=pc_first(pc_legacy_solid_steps(data));
        while step {
            puppy_design_row(rows,parent,"legacy-step",step,pc_legacy_step_name(data,step),0);
            step=load64(step+24);
        }
        let feature=pc_first(j_get(data,"features"));
        while feature {
            if m_eq(j_string(feature,"type"),"sketch") {
                let row=puppy_design_row(rows,parent,"sketch",feature,puppy_design_name(feature,"Sketch"),0);
                puppy_design_list(rows,row,j_get(feature,"entities"),"geometry");
                puppy_design_group(rows,row,j_get(feature,"relations"),"relation","Constraints",0);
                puppy_design_group(rows,row,j_get(feature,"variables"),"variable","Variables",0);
            }
            feature=load64(feature+24);
        }
        return 1;
    }
    let nodes=pc_nodes(part);let ordered=j_get(j_get(j_get(part,"data"),"tree"),"orderedNodeIds");
    let n=pc_first(nodes);let used=j_object();let sketch_uses=puppy_part_used_sketches(part);
    while n {
        if m_eq(j_string(n,"type"),"referencePlane") {
            let prow=puppy_design_row(rows,parent,"plane",n,puppy_design_name(n,"Plane"),0);
            store64(prow+88,puppy_plane_displayed(part,n));
        }n=load64(n+24);
    }
    let past=0;
    let ref=pc_first(ordered);while ref {
        let id=j_value(ref);let node=pc_find(nodes,id);
        if node && !j_get(used,id) {
            let start_idx=cg_count(rows);
            puppy_design_node(rows,parent,node,nodes,sketch_uses);
            if past {
                let k=start_idx;
                while k<cg_count(rows) {store64(cg_at(rows,k)+96,1);k=k+1;}
            }
            if active_sketch_id && m_len(active_sketch_id) && m_eq(id,active_sketch_id) {past=1;}
            j_add(used,id,j_number(1));
        }
        ref=load64(ref+24);
    }
    // Older documents may omit the UI order while still containing a valid graph.
    n=pc_first(nodes);while n {
        if (pc_model_feature(n) || m_eq(j_string(n,"type"),"sketch")) && !j_get(used,j_string(n,"id")) {
            let start_idx=cg_count(rows);
            puppy_design_node(rows,parent,n,nodes,sketch_uses);
            if past {
                let k=start_idx;
                while k<cg_count(rows) {store64(cg_at(rows,k)+96,1);k=k+1;}
            }
            if active_sketch_id && m_len(active_sketch_id) && m_eq(j_string(n,"id"),active_sketch_id) {past=1;}
        }
        n=load64(n+24);
    }
}
fn puppy_design_instances(rows,parent,records) {
    let node=pc_first(records);
    while node {
        let g=j_string(node,"group");
        if !m_len(g) {
            puppy_design_row(rows,parent,"instance",node,puppy_design_name(node,"instance"),0);
        }
        node=load64(node+24);
    }
    let groups=cg_array();
    node=pc_first(records);
    while node {
        let g=j_string(node,"group");
        if m_len(g) {
            let gi=0;let found=0;let gc=cg_count(groups);
            while gi<gc && !found {
                if m_eq(cg_at(groups,gi),g) {found=1;}
                gi=gi+1;
            }
            if !found {cg_push(groups,g);}
        }
        node=load64(node+24);
    }
    let gi=0;let gc=cg_count(groups);
    while gi<gc {
        let gname=cg_at(groups,gi);
        let grow=puppy_design_row(rows,parent,"group",0,gname,0);
        node=pc_first(records);
        while node {
            if m_eq(j_string(node,"group"),gname) {
                puppy_design_row(rows,grow,"instance",node,puppy_design_name(node,"instance"),0);
            }
            node=load64(node+24);
        }
        gi=gi+1;
    }
    return 1;
}
fn puppy_design_assembly(rows,parent,data) {
    puppy_design_instances(rows,parent,j_get(data,"instances"));
    puppy_design_group(rows,parent,j_get(data,"mates"),"mate","Mates",0);
    puppy_design_group(rows,parent,j_get(data,"patterns"),"pattern","Patterns",0);
    puppy_design_group(rows,parent,j_get(data,"actuators"),"actuator","Actuators",0);
    puppy_design_group(rows,parent,j_get(data,"connectors"),"connector","Connectors",0);
    puppy_design_group(rows,parent,j_get(data,"animations"),"animation","Animations",0);
}
fn puppy_design_studio(rows,project) {
    let parts=puppy_design_row(rows,0,"group",0,"Parts",1);let part=pc_first(j_get(project,"parts"));
    let nodes=j_get(project,"nodes");
    while part {
        let row=puppy_design_row(rows,parts,"definition",part,puppy_design_name(part,"Part"),0);
        let feature=pc_find(nodes,j_string(part,"node"));
        if feature {puppy_design_row(rows,row,"feature",feature,puppy_design_name(feature,"Feature"),0);}
        puppy_design_group(rows,row,j_get(part,"datums"),"datum","Datums",0);
        part=load64(part+24);
    }
    puppy_design_group(rows,0,nodes,"feature","Features",0);
    let assembly=j_get(project,"assembly");
    if assembly {puppy_design_assembly(rows,puppy_design_row(rows,0,"group",0,"Assembly",0),assembly);}
    let definitions=pc_first(j_get(project,"assembly_definitions"));
    if definitions {
        let group=puppy_design_row(rows,0,"group",0,"Assembly definitions",0);
        while definitions {
            let sub=puppy_design_row(rows,group,"subassembly",definitions,puppy_design_name(definitions,"Assembly"),0);
            puppy_design_assembly(rows,sub,definitions);definitions=load64(definitions+24);
        }
    }
    puppy_design_group(rows,0,j_get(project,"parameters"),"parameter","Parameters",0);
    let sheets=j_get(project,"drawings");
    if pc_first(j_get(project,"parts")) {
        let group=puppy_design_row(rows,0,"group",0,"Drawing sheets",0);let sheet=pc_first(sheets);
        while sheet {
            let row=puppy_design_row(rows,group,"sheet",sheet,puppy_design_name(sheet,"Sheet"),0);
            puppy_design_list(rows,row,j_get(sheet,"dimensions"),"dimension");sheet=load64(sheet+24);
        }
        if cg_j_count(sheets)<4 {puppy_design_row(rows,group,"add-sheet",0,"New sheet",0);}
    }
    let electrical=j_get(project,"electrical");
    if electrical {puppy_design_electrical(rows,project);}
    puppy_design_row(rows,0,"bom",0,"BOM",0);
}
fn puppy_design_electrical(rows,project) {
    let electrical=j_get(project,"electrical");
    if !electrical {return 0;}
    let nc=j_get(electrical,"net_classes");let bs=j_get(electrical,"boards");
    let pcb=j_get(electrical,"pcb");let cs=j_get(electrical,"components");
    let ns=j_get(electrical,"nets");let sh=j_get(electrical,"sheets");
    let harness=j_get(electrical,"harness");
    if cad_project_is_studio(project) && !pc_first(nc) && !pc_first(bs) && !pcb && !pc_first(cs) && !pc_first(ns) && !pc_first(sh) && !harness && !m_len(j_string(electrical,"name")) {
        return 0;
    }
    let elabel=j_string(electrical,"name");
    if !m_len(elabel) {elabel="Electrical";}
    let group=puppy_design_row(rows,0,"electrical",electrical,elabel,1);
    puppy_design_row(rows,group,"circuit",electrical,"Circuit",0);
    puppy_design_row(rows,group,"pcb",electrical,"PCB",0);
    puppy_design_group(rows,group,nc,"net_class","Net classes",0);
    puppy_design_group(rows,group,bs,"board","Boards",0);
    if pcb {puppy_design_row(rows,group,"board",pcb,puppy_design_name(pcb,"PCB"),0);}
    if pc_first(cs) {
        let cgrp=puppy_design_row(rows,group,"group",0,"Components",0);
        let c=pc_first(cs);
        while c {
            let label=j_string(c,"reference");
            if !m_len(label) {label=puppy_design_name(c,"Component");}
            else if m_len(j_string(c,"value")) {label=m_cat(label,m_cat(" (",m_cat(j_string(c,"value"),")")));}
            puppy_design_row(rows,cgrp,"component",c,label,0);
            c=load64(c+24);
        }
    }
    puppy_design_group(rows,group,ns,"net","Nets",0);
    puppy_design_group(rows,group,sh,"schematic","Schematics",0);
    if harness {
        let branch=puppy_design_row(rows,group,"group",0,"Harness",0);
        puppy_design_group(rows,branch,j_get(harness,"wires"),"wire","Wires",0);
        puppy_design_group(rows,branch,j_get(harness,"cables"),"cable","Cables",0);
        puppy_design_group(rows,branch,j_get(harness,"splices"),"splice","Splices",0);
    }
    return 1;
}
fn puppy_design_folder_has(items,target) {
    if !items || !target {return 0;}
    let item=pc_first(items);
    while item {
        if item==target {return 1;}
        if m_eq(j_string(item,"kind"),"folder") && puppy_design_folder_has(j_get(item,"items"),target) {return 1;}
        item=load64(item+24);
    }
    return 0;
}
fn puppy_design_items(rows,parent,items,active,active_sketch_id) {
    let item=pc_first(items);
    while item {
        if m_eq(j_string(item,"kind"),"folder") {
            let f_open=1;
            if j_get(item,"collapsed") && j_value(j_get(item,"collapsed")) && !puppy_design_folder_has(j_get(item,"items"),active) {f_open=0;}
            let row=puppy_design_row(rows,parent,"folder",item,puppy_design_name(item,"Folder"),f_open);
            puppy_design_items(rows,row,j_get(item,"items"),active,active_sketch_id);
        }else {
            let kind=j_string(item,"type");
            let row=puppy_design_row(rows,parent,kind,item,puppy_design_item_name(item,kind),item==active);
            if m_eq(kind,"part") {
                let sk_id=0;
                if item==active {sk_id=active_sketch_id;}
                puppy_design_part(rows,row,item,sk_id);
            }
            if m_eq(kind,"assembly") {puppy_design_assembly(rows,row,j_get(item,"data"));}
        }
        item=load64(item+24);
    }
}
fn puppy_design_rows(project) {
    let rows=cg_array();
    if puppy_assembly_choice_kind {puppy_assembly_choice_rows(rows,project);
    }else if cad_project_is_studio(project) {puppy_design_studio(rows,project);}else {
        let active_sketch_id=0;
        if puppy_draft && !puppy_reader_report && !puppy_loft_open {
            let sk=puppy_draft_sketch(project);
            if sk {active_sketch_id=j_string(sk,"id");}
        }
        puppy_design_items(rows,0,j_get(project,"items"),cad_project_item(project),active_sketch_id);
        puppy_design_electrical(rows,project);
        puppy_design_row(rows,0,"bom",0,"BOM",0);
    }
    let folds=0;if puppy_design_folds {folds=j_parse(puppy_design_folds+24);}
    let query=puppy_query();let search=m_len(query);let i=0;
    while i<cg_count(rows) {
        let r=cg_at(rows,i);let match=!search || puppy_matches(load64(r),query) || puppy_matches(load64(r+16),query) || puppy_matches(j_string(load64(r+24),"type"),query) || puppy_matches(j_string(load64(r+24),"id"),query);
        if match {let a=r;while a && !load64(a+64) {store64(a+64,1);a=load64(a+32);}}
        i=i+1;
    }
    let visible=cg_array();i=0;while i<cg_count(rows) {
        let r=cg_at(rows,i);let parent=load64(r+32);let state=j_get(folds,load64(r+8));let open=load64(r+48);if state {open=j_value(state);}
        store64(r+72,open || search);
        if load64(r+64) && (!parent || (load64(parent+72) && load64(parent+80))) {store64(r+80,1);cg_push(visible,r);}
        i=i+1;
    }
    return visible;
}
fn puppy_design_row_by_key(rows,key) {
    let i=0;while i<cg_count(rows) {
        let r=cg_at(rows,i);if m_eq(load64(r+8),key) {return r;}i=i+1;
    }return 0;
}
fn puppy_design_selected(rows) {
    if !puppy_design_selection {return 0;}
    return puppy_design_row_by_key(rows,puppy_design_selection+24);
}
fn puppy_design_action(row) {
    let kind=load64(row+16);let node=load64(row+24);
    if m_eq(kind,"geometry") {
        let type=j_string(puppy_profile_shape(node),"type");
        if m_eq(type,"polygon") {return "Set sides";}
        if m_eq(type,"capsule") {return "Set width";}
    }
    if m_eq(kind,"sketch") || m_eq(kind,"geometry") {return "Edit sketch";}
    if m_eq(kind,"plane") && !pc_legacy_solid_part(puppy_design_owner(row)) {return "New sketch";}
    if m_eq(kind,"part") {return "Open part";}
    if m_eq(kind,"assembly") {return "Open assembly";}
    if m_eq(kind,"electrical") {return "Open circuit";}
    if m_eq(kind,"netlist") {return "Open circuit";}
    if m_eq(kind,"circuit") || m_eq(kind,"schematic") {return "Open circuit";}
    if m_eq(kind,"pcb") || m_eq(kind,"board") {return "Open PCB";}
    if m_eq(kind,"bom") {return "Open BOM";}
    if m_eq(kind,"sheet") {return "Open sheet";}
    if m_eq(kind,"add-sheet") {return "Create sheet";}
    if m_eq(kind,"feature") || m_eq(kind,"definition") || m_eq(kind,"legacy-step") {return "Feature history";}
    if puppy_connector_row(row) {return "Edit connector";}
    if puppy_replace_row(row) {return "Replace part";}
    if m_eq(kind,j_string(node,"type")) && pc_model_feature(node) && m_eq(j_string(puppy_design_owner(row),"type"),"part") {return "Feature history";}
    return 0;
}
fn puppy_design_owner(row) {
    let cur=row;
    while cur {
        let k=load64(cur+16);
        if m_eq(k,"part") || m_eq(k,"assembly") {return load64(cur+24);}
        cur=load64(cur+32);
    }
    while load64(row+32) {row=load64(row+32);}return load64(row+24);
}
fn puppy_design_sketch_row(row) {
    return m_eq(load64(row+16),"sketch") && !pc_legacy_solid_part(puppy_design_owner(row));
}
fn puppy_design_plane_row(row) {
    return m_eq(load64(row+16),"plane") && !pc_legacy_solid_part(puppy_design_owner(row));
}
fn puppy_design_toggle_sketch(project,row) {
    let visible=!load64(row+88);
    let updated=puppy_set_sketch_visibility(project,puppy_design_owner(row),load64(row+24),visible);
    if !updated {return 1;}
    puppy_push(updated);puppy_tree_dirty=1;puppy_part_sketch_dirty=1;puppy_sketch_ctx_invalidate();
    let status="Hidden ";if visible {status="Shown ";}
    return puppy_title(updated,m_cat(status,load64(row)));
}
fn puppy_design_toggle_plane(project,row) {
    let visible=!load64(row+88);
    let updated=puppy_set_plane_visibility(project,puppy_design_owner(row),load64(row+24),visible);
    if !updated {return 1;}
    puppy_push(updated);puppy_tree_dirty=1;puppy_planes_dirty=1;
    let status="Hidden ";if visible {status="Shown ";}
    return puppy_title(updated,m_cat(status,load64(row)));
}
fn puppy_set_instance_collision(project,owner,inst,enabled) {
    if !owner || !inst {return 0;}
    let updated=j_parse(j_encode(project));
    let asm=pc_find(j_get(updated,"items"),j_string(owner,"id"));
    if !asm || !m_eq(j_string(asm,"type"),"assembly") {return 0;}
    let target=pc_find(j_get(j_get(asm,"data"),"instances"),j_string(inst,"id"));
    if !target {return 0;}
    cg_j_set(target,"collision",j_new(5,enabled));
    return updated;
}
fn puppy_design_toggle_collision(project,row) {
    let inst=load64(row+24);
    let enabled=!puppy_instance_collision_enabled(inst);
    let updated=puppy_set_instance_collision(project,puppy_design_owner(row),inst,enabled);
    if !updated {return 1;}
    puppy_push(updated);puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    let status="Collision disabled for ";if enabled {status="Collision enabled for ";}
    return puppy_title(updated,m_cat(status,load64(row)));
}
fn puppy_design_activate(project,row) {
    let kind=load64(row+16);let node=load64(row+24);
    if m_eq(kind,"folder") {if load64(row+56) {puppy_design_fold(row);}return 1;}
    if m_eq(kind,"electrical") {puppy_netlist_open_item(project,0,"");return puppy_title(project,m_cat("Opened ",load64(row)));}
    if m_eq(kind,"netlist") {puppy_netlist_open_item(project,0,"");return puppy_title(project,"Opened Circuit");}
    if m_eq(kind,"circuit") {puppy_netlist_open_item(project,0,"");return puppy_title(project,"Opened Circuit");}
    if m_eq(kind,"schematic") {puppy_sch_open_unified(project,j_string(node,"id"),1,puppy_netlist_tab,"");return puppy_title(project,m_cat("Opened ",load64(row)));}
    if m_eq(kind,"pcb") {return puppy_pcb_open_or_generate(project);}
    if m_eq(kind,"board") {puppy_pcb_open_board(project,j_string(node,"id"));return puppy_title(project,m_cat("Opened ",load64(row)));}
    if m_eq(kind,"bom") {return puppy_bom_open_view(project,0,"");}
    if m_eq(kind,"sheet") {return puppy_sheet_open(project,j_string(node,"id"));}
    if m_eq(kind,"add-sheet") {return puppy_sheet_add(project);}
    if cad_project_is_studio(project) && (m_eq(kind,"feature") || m_eq(kind,"definition")) {
        let id="";if m_eq(kind,"feature") {id=j_string(node,"id");}
        return puppy_history_begin_at(project,id,puppy_design_history_part(project,row));
    }
    let item=puppy_design_owner(row);
    if !item || !(m_eq(j_string(item,"type"),"part") || m_eq(j_string(item,"type"),"assembly")) {return 1;}
    // Opening another item replaces the cached document. Keep both the
    // selection and its owner in the editable copy for the rest of the action.
    // Local sketch and entity IDs can occur in more than one part.
    if project==puppy_ro_doc && cad_project_item(project)!=item {
        let editable=cad_project_open(puppy_history+24);
        if !editable {return puppy_title(project,"Cannot open this item");}
        let target=puppy_design_row_by_key(puppy_design_rows(editable),load64(row+8));
        if !target {return puppy_title(project,"Cannot open this item");}
        return puppy_design_activate(editable,target);
    }
    let opened=puppy_snapshot(m_cat("Opened ",load64(row)));
    let switched=cad_project_item(project)!=item;
    if switched && !puppy_open_item_node(project,item) {
        puppy_drop(opened);
        return puppy_title(puppy_project_ro(),"Cannot open this item");
    }
    if puppy_connector_row(row) {puppy_drop(opened);return puppy_connector_begin(project,row,0);}
    if puppy_replace_row(row) {puppy_drop(opened);return puppy_replace_begin(project,node);}
    if m_eq(kind,"sketch") || m_eq(kind,"geometry") {
        puppy_drop(opened);
        let geometry=0;
        if m_eq(kind,"geometry") {geometry=node;node=load64(load64(row+32)+24);}
        let result=puppy_workspace_edit_sketch(project,j_string(node,"id"));
        if puppy_profile_property(geometry) {return puppy_profile_open(project,geometry);}
        return result;
    }
    if m_eq(kind,"plane") && !pc_legacy_solid_part(item) {
        puppy_drop(opened);
        let updated=cad_project_add_plane_sketch(project,j_string(node,"plane"));
        if !updated {return puppy_title(project,cg_error);}
        let row=pc_first(pc_nodes(cad_project_part(updated)));
        while load64(row+24) {row=load64(row+24);}
        puppy_plane_chooser=0;puppy_push(updated);
        puppy_draft_cx=0;puppy_draft_cy=0;puppy_draft_scale=4000;
        return puppy_workspace_edit_sketch(updated,j_string(row,"id"));
    }
    if !m_eq(kind,"part") && !m_eq(kind,"assembly") && pc_model_feature(node) {
        puppy_drop(opened);
        return puppy_history_begin_at(project,j_string(node,"id"),0);
    }
    if !switched && !puppy_refresh(project) {puppy_drop(opened);return puppy_title(project,cg_error);}
    if m_eq(kind,"part") {puppy_workspace_show_part(puppy_project_ro());}
    puppy_title(puppy_project_ro(),opened+24);
    puppy_drop(opened);
    return 1;
}
fn puppy_design_select(key) {
    if !puppy_design_entity && puppy_design_selection && m_eq(puppy_design_selection+24,key) {return 0;}
    if puppy_design_entity {puppy_drop(puppy_design_entity);puppy_design_entity=0;}
    if puppy_design_selection {puppy_drop(puppy_design_selection);}
    puppy_design_selection=puppy_snapshot(key);puppy_tree_dirty=1;
}
fn puppy_design_clear_selection() {
    let changed=0;
    if puppy_design_entity {puppy_drop(puppy_design_entity);puppy_design_entity=0;changed=1;}
    if puppy_design_selection {puppy_drop(puppy_design_selection);puppy_design_selection=0;changed=1;}
    if changed {puppy_tree_dirty=1;puppy_planes_dirty=1;}
    return changed;
}
fn puppy_design_unfold_key(key) {
    if !key || !m_len(key) {return 0;}
    let folds=j_object();
    if puppy_design_folds {folds=j_parse(puppy_design_folds+24);}
    if j_get(folds,key) && j_value(j_get(folds,key)) {return 0;}
    cg_j_int(folds,key,1);
    let encoded=j_encode(folds);
    if puppy_design_folds {puppy_drop(puppy_design_folds);}
    puppy_design_folds=puppy_snapshot(encoded);puppy_tree_dirty=1;return 1;
}
fn puppy_design_scroll_to(rows,row) {
    if !rows || !row {return 0;}
    let count=cg_count(rows);let i=0;
    while i<count && cg_at(rows,i)!=row {i=i+1;}
    if i>=count {return 0;}
    let capacity=puppy_design_capacity_for(gui_height(load64(puppy_device))-76,puppy_design_has_footer(rows));
    if capacity>0 {
        if i<puppy_design_scroll {puppy_design_scroll=i;}
        if i>=puppy_design_scroll+capacity {puppy_design_scroll=i-capacity+1;}
    }
    puppy_tree_dirty=1;return 1;
}
fn puppy_design_sync_row(project,row) {
    if !row {return 0;}
    puppy_design_select(load64(row+8));
    puppy_design_scroll_to(puppy_design_rows(project),row);
    if puppy_props_open {puppy_props_sync_row(project,row);}
    puppy_planes_dirty=1;return 1;
}
fn puppy_design_reveal_electrical(project) {
    let rows=puppy_design_rows(project);
    let count=cg_count(rows);let i=0;
    while i<count {
        let r=cg_at(rows,i);
        if m_eq(load64(r+16),"electrical") {
            puppy_design_select(load64(r+8));
            puppy_design_scroll_to(rows,r);
            return 1;
        }
        i=i+1;
    }
    return 0;
}
fn puppy_design_sync_electrical(project,kind,target_id) {
    if !project || !target_id || !m_len(target_id) {return 0;}
    let rows=puppy_design_rows(project);
    let erow=0;let i=0;let count=cg_count(rows);
    while i<count && !erow {
        let r=cg_at(rows,i);
        if m_eq(load64(r+16),"electrical") {erow=r;}
        i=i+1;
    }
    if !erow {return 0;}
    if !load64(erow+72) {
        puppy_design_unfold_key(load64(erow+8));
        rows=puppy_design_rows(project);
    }
    let want_grp="Nets";if m_eq(kind,"component") {want_grp="Components";}
    let grow=0;i=0;count=cg_count(rows);
    while i<count && !grow {
        let r=cg_at(rows,i);
        if m_eq(load64(r+16),"group") && m_eq(load64(r),want_grp) {grow=r;}
        i=i+1;
    }
    if grow && !load64(grow+72) {
        puppy_design_unfold_key(load64(grow+8));
        rows=puppy_design_rows(project);
    }
    i=0;count=cg_count(rows);
    while i<count {
        let r=cg_at(rows,i);
        if m_eq(load64(r+16),kind) && load64(r+24) && m_eq(j_string(load64(r+24),"id"),target_id) {
            return puppy_design_sync_row(project,r);
        }
        i=i+1;
    }
    return 0;
}
fn puppy_design_focus_in_active_viewer(project,is_comp,id) {
    if !project || !id || !m_len(id) {return 0;}
    let k_num=2;if is_comp {k_num=1;}
    if puppy_pcb_open && !puppy_pcb_view_3d {
        if is_comp {return puppy_pcb_focus_component(project,id);}
        return puppy_pcb_focus_net(project,id);
    }
    if puppy_pcb3d_active() {
        puppy_pcb3d_ensure_mesh(project,0);
        puppy_pcb3d_sel_set(k_num,id);
        if is_comp {puppy_pcb_sel_set_by_id(project,id);}else {puppy_pcb_sel_net_set(id);}
        return puppy_pcb3d_focus_item(0,k_num,id);
    }
    if !puppy_sch_open && !puppy_netlist_open && !puppy_bom_open && !puppy_draft && !puppy_sketch
        && puppy_pcb3d_scene_count>0 && puppy_pcb3d_has_item(1,k_num,id) {
        puppy_pcb3d_sel_set(k_num,id);
        if is_comp {puppy_pcb_sel_set_by_id(project,id);}else {puppy_pcb_sel_net_set(id);}
        return puppy_pcb3d_focus_item(1,k_num,id);
    }
    return 0;
}
fn puppy_design_find_node_row(rows,owner,kind,target_id) {
    if !rows || !target_id || !m_len(target_id) {return 0;}
    let i=0;let count=cg_count(rows);
    while i<count {
        let r=cg_at(rows,i);
        if (!owner || puppy_design_owner(r)==owner)
            && (!kind || m_eq(load64(r+16),kind))
            && load64(r+24) && m_eq(j_string(load64(r+24),"id"),target_id) {
            return r;
        }
        i=i+1;
    }
    return 0;
}
fn puppy_design_find_group_row(rows,label) {
    if !rows || !label {return 0;}
    let i=0;let count=cg_count(rows);
    while i<count {
        let r=cg_at(rows,i);
        if m_eq(load64(r+16),"group") && m_eq(load64(r),label) {return r;}
        i=i+1;
    }
    return 0;
}
fn puppy_design_sync_part_feature(project,feature_id) {
    let part=cad_project_part(project);if !part {return 0;}
    let rows=puppy_design_rows(project);
    let prow=puppy_design_find_node_row(rows,part,"part",j_string(part,"id"));
    if feature_id && m_len(feature_id) {
        let row=puppy_design_find_node_row(rows,part,0,feature_id);
        if !row && prow && !load64(prow+72) {
            puppy_design_unfold_key(load64(prow+8));
            rows=puppy_design_rows(project);
            row=puppy_design_find_node_row(rows,part,0,feature_id);
        }
        if row {
            let node=load64(row+24);
            if puppy_driving_feature(node) {
                let n=pc_first(pc_nodes(part));let i=0;
                while n && n!=node {if puppy_driving_feature(n) {i=i+1;}n=load64(n+24);}
                if n {puppy_selected=i;puppy_property=0;}
            }
            return puppy_design_sync_row(project,row);
        }
    }
    if prow {return puppy_design_sync_row(project,prow);}
    return 0;
}
fn puppy_design_sync_assembly_instance(project,inst_id) {
    let row=puppy_vmenu_find_instance_row(project,inst_id,1);
    if row {return puppy_design_sync_row(project,row);}
    return 0;
}
fn puppy_design_sync_studio_pick(project,entry) {
    if !entry {return 0;}
    let id=j_string(entry,"id");let part_id=j_string(entry,"part");
    let rows=puppy_design_rows(project);
    let row=puppy_design_find_node_row(rows,0,"instance",id);
    if !row {
        let grow=puppy_design_find_group_row(rows,"Assembly");
        if grow && !load64(grow+72) {
            puppy_design_unfold_key(load64(grow+8));
            rows=puppy_design_rows(project);
            row=puppy_design_find_node_row(rows,0,"instance",id);
        }
    }
    if !row {
        let pkey=id;if m_len(part_id) {pkey=part_id;}
        row=puppy_design_find_node_row(rows,0,"definition",pkey);
        if !row {
            let pgrow=puppy_design_find_group_row(rows,"Parts");
            if pgrow && !load64(pgrow+72) {
                puppy_design_unfold_key(load64(pgrow+8));
                rows=puppy_design_rows(project);
                row=puppy_design_find_node_row(rows,0,"definition",pkey);
            }
        }
    }
    if row {return puppy_design_sync_row(project,row);}
    return 0;
}
fn puppy_design_sync_sketch_entity(project,sketch_id,entity_id) {
    let part=cad_project_part(project);if !part || !sketch_id || !m_len(sketch_id) {return 0;}
    let rows=puppy_design_rows(project);
    let sk_row=puppy_design_find_node_row(rows,part,"sketch",sketch_id);
    if !sk_row {
        let prow=puppy_design_find_node_row(rows,part,"part",j_string(part,"id"));
        if prow && !load64(prow+72) {
            puppy_design_unfold_key(load64(prow+8));
            rows=puppy_design_rows(project);
            sk_row=puppy_design_find_node_row(rows,part,"sketch",sketch_id);
        }
    }
    if !sk_row {return 0;}
    if entity_id && m_len(entity_id) {
        if !load64(sk_row+72) {
            puppy_design_unfold_key(load64(sk_row+8));
            rows=puppy_design_rows(project);
            sk_row=puppy_design_find_node_row(rows,part,"sketch",sketch_id);
        }
        let i=0;let count=cg_count(rows);
        while i<count {
            let r=cg_at(rows,i);
            if m_eq(load64(r+16),"geometry") && load64(r+32)
                && m_eq(j_string(load64(load64(r+32)+24),"id"),sketch_id)
                && m_eq(j_string(load64(r+24),"id"),entity_id) {
                return puppy_design_sync_row(project,r);
            }
            i=i+1;
        }
    }
    return puppy_design_sync_row(project,sk_row);
}
fn puppy_design_select_item(item) {
    let kind=j_string(item,"type");let id=j_string(item,"id");
    if m_eq(j_string(item,"kind"),"folder") {kind="folder";}
    if puppy_history && m_len(id) {
        let key=puppy_design_node_key_in(j_get(puppy_project_ro(),"items"),"",id);
        if key {return puppy_design_select(key);}
    }
    if !m_len(id) {id=puppy_design_item_name(item,kind);}
    puppy_design_select(puppy_design_key(kind,id));
}
fn puppy_design_choose(project,row) {
    let kind=load64(row+16);let node=load64(row+24);let id=j_string(node,"id");
    puppy_design_select(load64(row+8));
    if m_eq(kind,"geometry") {puppy_design_entity=puppy_snapshot(load64(row+8));}
    puppy_clear_pick();
    if m_eq(kind,"definition") {puppy_definition=puppy_snapshot(id);puppy_copy_index=0;}
    if m_eq(kind,"instance") && (cad_project_is_studio(project) || puppy_design_owner(row)==cad_project_item(project)) {
        let p=0;if puppy_catalog && !puppy_draft && !puppy_empty {p=pc_first(j_parse(puppy_catalog+24));}
        while p {
            if m_eq(j_string(p,"id"),id) {
                puppy_select_entry(p);p=0;
            }else {p=load64(p+24);}
        }
    }
    if puppy_driving_feature(node) && puppy_design_owner(row)==cad_project_part(project) {
        let n=pc_first(pc_nodes(cad_project_part(project)));let i=0;
        while n && n!=node {if puppy_driving_feature(n) {i=i+1;}n=load64(n+24);}
        if n {puppy_selected=i;puppy_property=0;}
    }
    if cad_project_is_studio(project) && (m_eq(kind,"parameter") || m_eq(kind,"feature") || m_eq(kind,"mate")) {
        let fields=cad_studio_properties(project);let i=0;while i<cg_count(fields) && load64(cg_at(fields,i))!=node {i=i+1;}
        if i<cg_count(fields) {puppy_selected=i;}
        if m_eq(kind,"feature") && !puppy_draft && !puppy_sketch {
            let def_id="";
            if load64(row+32) && m_eq(load64(load64(row+32)+16),"definition") {
                def_id=j_string(load64(load64(row+32)+24),"id");
            }else {
                let dp=pc_first(j_get(project,"parts"));
                while dp && !m_len(def_id) {
                    if m_eq(j_string(dp,"node"),id) {def_id=j_string(dp,"id");}
                    dp=load64(dp+24);
                }
            }
            if m_len(def_id) {puppy_definition=puppy_snapshot(def_id);puppy_copy_index=0;}
        }
    }
    if !puppy_draft && !puppy_sketch {
        let part=cad_project_part(project);let owner=puppy_design_owner(row);
        if part && owner==part {
            if node && pc_model_feature(node) {
                // F12 opens the sketch driving the selected feature.
                let sketch=j_string(node,"sketchId");
                if m_len(sketch) {
                    let index=puppy_workspace_sketch_index(project,sketch);
                    if index>=0 {puppy_draft_index=index;}
                }
                puppy_tree_highlight_feature(project,part,node);
            }
            else if m_eq(kind,"legacy-step") && !puppy_empty && puppy_catalog {
                let first_entry=pc_first(j_parse(puppy_catalog+24));
                if first_entry {puppy_select_entry(first_entry);}
            }else if m_eq(kind,"sketch") {
                puppy_tree_highlight_sketch_3d(project,id,0);
            }else if m_eq(kind,"geometry") && load64(row+32) {
                let sk_id=j_string(load64(load64(row+32)+24),"id");
                puppy_tree_highlight_sketch_3d(project,sk_id,id);
            }
        }else if !cad_project_is_studio(project) && owner==cad_project_item(project)
            && m_eq(j_string(cad_project_item(project),"type"),"assembly") {
            if m_eq(kind,"mate") {
                puppy_mate_selection(id);
                let data=j_get(owner,"data");
                let oid=puppy_asm_mate_side_owner(data,j_get(node,"a"));
                if !m_len(oid) {oid=puppy_asm_mate_side_owner(data,j_get(node,"b"));}
                if m_len(oid) && puppy_catalog && !puppy_empty {
                    let me=pc_find(j_parse(puppy_catalog+24),oid);
                    if me {
                        puppy_pick_id=puppy_snapshot(j_string(me,"id"));
                        puppy_first=j_integer(me,"first");
                        puppy_last=puppy_first+j_integer(me,"count");
                    }
                }
            }else if m_eq(kind,"animation") {
                puppy_motion_open_clip_id(project,id);
            }else if puppy_connector_row(row) && puppy_catalog && !puppy_empty {
                let ce=pc_find(j_parse(puppy_catalog+24),j_string(node,"instanceId"));
                if ce {puppy_select_entry(ce);}
            }
        }
    }
    if m_eq(kind,"netlist") {puppy_netlist_open_item(project,0,"");}
    else if m_eq(kind,"circuit") {puppy_netlist_open_item(project,0,"");}
    else if m_eq(kind,"schematic") {puppy_sch_open_unified(project,id,1,puppy_netlist_tab,"");}
    else if m_eq(kind,"pcb") {puppy_pcb_open_or_generate(project);}
    else if m_eq(kind,"board") {puppy_pcb_open_board(project,id);}
    else if m_eq(kind,"bom") {puppy_bom_open_view(project,0,"");}
    else if m_eq(kind,"net") || m_eq(kind,"component") {
        let is_comp=m_eq(kind,"component");
        if !puppy_design_focus_in_active_viewer(project,is_comp,id) {
            if puppy_sch_open {
                let tab=0;if is_comp {tab=1;}
                puppy_netlist_open_item(project,tab,id);
                if is_comp {puppy_sch_focus_component(project,id);}
            }else {
                let tab=0;if is_comp {tab=1;}
                puppy_netlist_open_item(project,tab,id);
                if is_comp {
                    let pid=j_string(node,"part_id");
                    if m_len(pid) && puppy_catalog && !puppy_empty {
                        let ce=pc_find(j_parse(puppy_catalog+24),pid);
                        if ce {puppy_select_entry(ce);}
                    }
                }
            }
        }
    }else if m_eq(kind,"net_class") {puppy_netlist_open_item(project,0,"");}
    else if !m_eq(kind,"folder") && !m_eq(kind,"group") && !m_eq(kind,"electrical") && !m_eq(kind,"bom")
        && !m_eq(kind,"wire") && !m_eq(kind,"cable") && !m_eq(kind,"splice") {
        if puppy_netlist_open || puppy_sch_open || puppy_pcb_open || puppy_bom_open || puppy_mrc_open {
            puppy_netlist_open=0;puppy_sch_open=0;puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_bom_open=0;puppy_mrc_open=0;puppy_toolbar_dirty=1;
        }
    }
    if puppy_props_open {puppy_props_sync_row(project,row);}
    puppy_planes_dirty=1;
    return puppy_title(project,m_cat("Selected ",load64(row)));
}
fn puppy_design_fold(row) {
    let folds=j_object();if puppy_design_folds {folds=j_parse(puppy_design_folds+24);puppy_drop(puppy_design_folds);}
    cg_j_int(folds,load64(row+8),!load64(row+72));puppy_design_folds=puppy_snapshot(j_encode(folds));puppy_tree_dirty=1;
}
fn puppy_design_has_footer(rows) {return !puppy_assembly_choice_kind && puppy_design_selected(rows)!=0;}
fn puppy_design_capacity_for(h,has_footer) {
    if has_footer {return puppy_limit((h-172)/26,0,1024);}
    return puppy_limit((h-76)/26,0,1024);
}
fn puppy_design_capacity(h) {return puppy_design_capacity_for(h,1);}
fn puppy_design_hit(rows,y,h) {
    if y<72 || (y-72)/26>=puppy_design_capacity_for(h,puppy_design_has_footer(rows)) {return 0;}
    return cg_at(rows,puppy_design_scroll+(y-72)/26);
}
fn puppy_design_menu_close() {
    if puppy_design_menu_count || puppy_design_menu_blank {puppy_design_menu_count=0;puppy_design_menu_blank=0;puppy_tree_dirty=1;}
}
fn puppy_design_shell_part(project,row) {
    let node=load64(row+24);let kind=load64(row+16);
    if m_eq(kind,"definition") {return node;}
    if m_eq(kind,"instance") {return pc_find(j_get(project,"parts"),j_string(node,"part"));}
    return 0;
}
fn puppy_design_history_part(project,row) {
    if m_eq(load64(row+16),"feature") {row=load64(row+32);}
    if row {return puppy_design_shell_part(project,row);}
    return 0;
}
fn puppy_design_selected_folder_id(project) {
    let sel=puppy_design_selected(puppy_design_rows(project));
    if sel && m_eq(load64(sel+16),"folder") {return j_string(load64(sel+24),"id");}
    return "";
}
fn puppy_design_delete_geometry(project,row) {
    if !row || !m_eq(load64(row+16),"geometry") || !load64(row+32) {return 0;}
    if puppy_design_owner(row)!=cad_project_part(project) {return 0;}
    let sk=load64(load64(row+32)+24);let sk_id=j_string(sk,"id");
    let ent_id=j_string(load64(row+24),"id");
    if !m_len(sk_id) || !m_len(ent_id) {return 0;}
    let ids=j_array();j_add(ids,0,j_text(ent_id));
    return puppy_sketch_delete_apply(project,sk_id,ids);
}
fn puppy_design_menu_entries(project,row) {
    let entries=cg_array();
    if !row {
        if !cad_project_is_studio(project) {
            cg_push(entries,cg_v("New part",12,0));
            cg_push(entries,cg_v("New assembly",13,0));
            cg_push(entries,cg_v("New folder",14,0));
            if m_len(puppy_design_selected_folder_id(project)) {
                cg_push(entries,cg_v("New top-level folder",15,0));
            }
            if puppy_netlist_available(project) {
                let nlabel="New netlist";
                if puppy_netlist_electrical(project) {nlabel="Circuit";}
                cg_push(entries,cg_v(nlabel,22,0));
            }
        }
        cg_push(entries,cg_v("Rename file",11,0));
        return entries;
    }
    if m_eq(load64(row+16),"folder") {
        cg_push(entries,cg_v("New folder",14,0));
        cg_push(entries,cg_v("New part",16,0));
        cg_push(entries,cg_v("New assembly",17,0));
        if load64(row+56) && !m_len(puppy_query()) {
            let label="Expand";if load64(row+72) {label="Collapse";}
            cg_push(entries,cg_v(label,2,0));
        }
        cg_push(entries,cg_v("Rename",10,0));
        return entries;
    }
    if cad_project_is_studio(project) {
        if m_eq(load64(row+16),"feature") && m_eq(j_string(load64(row+24),"type"),"shell") {
            cg_push(entries,cg_v("Edit shell",6,0));
        }else if puppy_design_shell_part(project,row) && cg_j_count(j_get(project,"nodes"))<48 {
            cg_push(entries,cg_v("Shell part",5,0));
        }
    }
    let action=puppy_design_action(row);
    if action {cg_push(entries,cg_v(action,1,0));}
    if load64(row+56) && !m_len(puppy_query()) {
        let label="Expand";if load64(row+72) {label="Collapse";}
        cg_push(entries,cg_v(label,2,0));
    }
    if puppy_design_sketch_row(row) {
        let label="Show sketch";if load64(row+88) {label="Hide sketch";}
        cg_push(entries,cg_v(label,3,0));
        cg_push(entries,cg_v("Rename",10,0));
        if !puppy_sketch && puppy_design_owner(row)==cad_project_part(project) {
            cg_push(entries,cg_v("Sketch support",9,0));
        }
    }
    if puppy_design_plane_row(row) {
        let label="Show plane";if load64(row+88) {label="Hide plane";}
        cg_push(entries,cg_v(label,20,0));
    }
    if !puppy_sketch && m_eq(load64(row+16),"extrude") && puppy_design_owner(row)==cad_project_part(project) {
        cg_push(entries,cg_v("Extrusion options",4,0));
    }
    if puppy_connector_row(row) && puppy_design_owner(row)==cad_project_item(project) {
        cg_push(entries,cg_v("Rename ID",7,0));cg_push(entries,cg_v("Attach to",8,0));
    }
    if !cad_project_is_studio(project) && puppy_replace_row(row) && load64(row+24) {
        let clabel="Enable collision";
        if puppy_instance_collision_enabled(load64(row+24)) {clabel="Disable collision";}
        cg_push(entries,cg_v(clabel,18,0));
    }
    if puppy_design_renameable(row) && !puppy_design_sketch_row(row) {
        cg_push(entries,cg_v("Rename",10,0));
    }
    if puppy_props_row_supported(project,row) {
        cg_push(entries,cg_v("Properties",19,0));
    }
    if m_eq(load64(row+16),"geometry") && puppy_design_owner(row)==cad_project_part(project) {
        cg_push(entries,cg_v("Delete",21,0));
    }
    let kind=load64(row+16);
    if !cad_project_is_studio(project) && (m_eq(kind,"component") || m_eq(kind,"net")) && puppy_pcb_active_board(project) {
        cg_push(entries,cg_v("Show on PCB",26,0));
    }
    if !cad_project_is_studio(project) && (m_eq(kind,"electrical") || m_eq(kind,"pcb") || m_eq(kind,"board")) {
        if puppy_design_has_assembly(project) {cg_push(entries,cg_v("Add to assembly",23,0));}
        cg_push(entries,cg_v("Sync to 3D part",24,0));
    }
    if (!load64(row+32) && (m_eq(kind,"part") || m_eq(kind,"assembly")))
        || (cad_project_is_studio(project) && !load64(row+32) && m_eq(load64(row),"Parts")) {
        cg_push(entries,cg_v("Rename file",11,0));
    }
    if !cad_project_is_studio(project) && m_len(sl_row_id(row)) && sl_available() {
        cg_push(entries,cg_v("Slice part",27,0));
    }
    return entries;
}
fn puppy_design_context(x,y) {
    if puppy_assembly_choice_kind {return 1;}
    let h=gui_height(load64(puppy_device))-76;
    let project=puppy_project_ro();
    let row=puppy_design_hit(puppy_design_rows(project),y,h);
    puppy_menu_rows=0;
    if !row {
        if y<72 {return 1;}
        puppy_search_focus(0);puppy_design_focus=1;puppy_design_menu_blank=1;
        let count=cg_count(puppy_design_menu_entries(project,0));
        if !count {puppy_design_menu_blank=0;return 1;}
        let width=puppy_design_width();
        let menu_width=puppy_limit(PUPPY_DESIGN_MENU_WIDTH,1,width-4);
        puppy_design_menu_x=puppy_limit(x,2,width-menu_width-2);
        puppy_design_menu_y=puppy_limit(y+2,2,h-count*PUPPY_DESIGN_MENU_ROW-4);
        puppy_design_menu_choice=0;puppy_design_menu_count=count;puppy_tree_dirty=1;
        return 1;
    }
    puppy_design_menu_blank=0;
    puppy_search_focus(0);puppy_design_focus=1;puppy_design_choose(project,row);
    let count=cg_count(puppy_design_menu_entries(project,row));
    if !count {return 1;}
    let width=puppy_design_width();
    let menu_width=puppy_limit(PUPPY_DESIGN_MENU_WIDTH,1,width-4);
    puppy_design_menu_x=puppy_limit(x,2,width-menu_width-2);
    puppy_design_menu_y=puppy_limit(y+2,2,h-count*PUPPY_DESIGN_MENU_ROW-4);
    puppy_design_menu_choice=0;puppy_design_menu_count=count;
    return 1;
}
fn puppy_design_menu_activate(choice) {
    let blank=puppy_design_menu_blank;
    puppy_design_menu_close();
    let project=puppy_project_ro();
    let row=0;
    if !blank {row=puppy_design_selected(puppy_design_rows(project));}
    if blank || row {
        let entry=cg_at(puppy_design_menu_entries(project,row),choice);
        if entry {
            let command=load64(entry+8);
            if command==1 {puppy_design_activate(project,row);}
            if command==2 {puppy_design_fold(row);}
            if command==3 {puppy_design_toggle_sketch(project,row);}
            if command==4 {puppy_extrusion_begin(project,load64(row+24));}
            if command==5 {puppy_shell_begin(project,puppy_design_shell_part(project,row),0);}
            if command==6 {puppy_shell_begin(project,0,load64(row+24));}
            if command==7 {puppy_connector_rename_begin(project,load64(row+24));}
            if command==8 {puppy_connector_attach_begin(project,load64(row+24));}
            if command==9 {puppy_support_begin(project,load64(row+24));}
            if command==10 {puppy_rename_item_begin(project,row);}
            if command==11 {puppy_rename_file_begin(project);}
            if command==12 {puppy_add_item(project,"part");}
            if command==13 {puppy_add_item(project,"assembly");}
            if command==14 {
                let fid="";
                if row && m_eq(load64(row+16),"folder") {fid=j_string(load64(row+24),"id");}
                else {fid=puppy_design_selected_folder_id(project);}
                puppy_add_folder(project,fid);
            }
            if command==15 {puppy_add_folder(project,"");}
            if command==16 && row && m_eq(load64(row+16),"folder") {puppy_add_item_in(project,"part",j_string(load64(row+24),"id"));}
            if command==17 && row && m_eq(load64(row+16),"folder") {puppy_add_item_in(project,"assembly",j_string(load64(row+24),"id"));}
            if command==18 && row {puppy_design_toggle_collision(project,row);}
            if command==19 && row {puppy_props_open_row(project,row);}
            if command==20 && row {puppy_design_toggle_plane(project,row);}
            if command==21 && row {puppy_design_delete_geometry(project,row);}
            if command==22 {puppy_netlist_create_or_open(project);}
            if command==27 && row {sl_open_part(sl_row_id(row));}
            if command==23 && row {
                let target_asm=cad_project_item(project);
                if !target_asm || !m_eq(j_string(target_asm,"type"),"assembly") {
                    target_asm=puppy_design_find_first_assembly(j_get(project,"items"));
                }
                if !target_asm {return puppy_title(project,"Create an assembly first");}
                let rkind=load64(row+16);let rnode=load64(row+24);
                let bid="";let bname="";
                if m_eq(rkind,"board") {
                    bid=j_string(rnode,"id");bname=load64(row);
                }else {
                    let b=puppy_pcb_active_board(project);
                    if b {bid=j_string(b,"id");}else {bid="@auto";}
                    if m_eq(rkind,"electrical") {bname=load64(row);}
                    else {bname=puppy_pcb_default_name(puppy_netlist_electrical(project),b);}
                }
                puppy_design_insert_electrical(project,bid,bname,j_string(target_asm,"id"),0,0,0,0);
            }
            if command==24 && row {
                let bw="";
                if m_eq(load64(row+16),"board") {bw=j_string(load64(row+24),"id");}
                puppy_pcb_sync_to_3d_ui(project,bw);
            }
            if command==26 && row {
                let rkind=load64(row+16);let rid=j_string(load64(row+24),"id");
                let is_c=m_eq(rkind,"component");let k_num=2;if is_c {k_num=1;}
                if !puppy_pcb_open {puppy_pcb_open_board(project,"");}
                if puppy_pcb_view_3d {
                    puppy_pcb3d_ensure_mesh(project,0);
                    puppy_pcb3d_sel_set(k_num,rid);
                    if is_c {puppy_pcb_sel_set_by_id(project,rid);}else {puppy_pcb_sel_net_set(rid);}
                    puppy_pcb3d_focus_item(0,k_num,rid);
                }else {
                    if is_c {puppy_pcb_focus_component(project,rid);}else {puppy_pcb_focus_net(project,rid);}
                }
            }
        }
    }
    return 1;
}
fn puppy_design_eye_hit(x,w) {return x>=w-38 && x<w-5;}
fn puppy_design_eye_clear() {
    let changed=0;
    if puppy_design_eye_row>=0 {puppy_design_eye_row=-1;puppy_tree_dirty=1;changed=1;}
    puppy_design_hover_idx=-1;puppy_design_hover_plane=0;
    let pchanged=puppy_planes_hover_set_tree(0);
    return changed || pchanged;
}
fn puppy_design_eye_move(x,y) {
    let dw=puppy_design_width();
    if !puppy_design_open || x<0 || x>=dw || y<0 {
        puppy_design_eye_clear();
        return 0;
    }
    let row=-1;let plane_hover=0;
    if !puppy_button && y>=72 {
        let height=gui_height(load64(puppy_device))-76;
        let index=(y-72)/26;
        let cap=puppy_design_capacity_for(height,puppy_design_last_has_footer);
        if puppy_design_eye_hit(x,dw) && index<cap {row=index;}
        if puppy_active_is_part && !puppy_bom_open && !puppy_mrc_open && !puppy_pcb_open && !puppy_sch_open && !puppy_netlist_open && !puppy_sketch {
            if index<cap {
                if index==puppy_design_hover_idx && puppy_design_hover_gen==puppy_doc_gen && puppy_design_hover_scroll==puppy_design_scroll {
                    plane_hover=puppy_design_hover_plane;
                }else {
                    let project=puppy_project_ro();
                    let rows=puppy_design_rows(project);
                    let hit_row=puppy_design_hit(rows,y,height);
                    if hit_row && m_eq(load64(hit_row+16),"plane") && puppy_design_owner(hit_row)==cad_project_part(project) {
                        plane_hover=puppy_planes_code_num(j_string(load64(hit_row+24),"plane"));
                    }
                    puppy_design_hover_idx=index;
                    puppy_design_hover_plane=plane_hover;
                    puppy_design_hover_gen=puppy_doc_gen;
                    puppy_design_hover_scroll=puppy_design_scroll;
                }
            }else {
                puppy_design_hover_idx=-1;puppy_design_hover_plane=0;
            }
        }
    }
    let pchanged=puppy_planes_hover_set_tree(plane_hover);
    let eye_changed=row!=puppy_design_eye_row;
    if eye_changed {puppy_design_eye_row=row;puppy_tree_dirty=1;}
    if !eye_changed && !pchanged {return 0;}
    return !puppy_button && !puppy_anchor;
}
fn puppy_design_eye_event(event,x,y) {
    let kind=gui_event_kind(event);
    if kind==GUI_MOUSE_MOVE {
        return puppy_design_eye_move(x,y);
    }
    if kind==GUI_FOCUS && !gui_event_code(event) {
        puppy_design_eye_clear();
        return 0;
    }
    if kind==GUI_MOUSE_DOWN || kind==GUI_WHEEL || kind==GUI_RESIZE || kind==GUI_KEY_DOWN {puppy_design_eye_clear();}
    return 0;
}
fn puppy_design_menu_event(event,x,y) {
    if !puppy_design_menu_count {return puppy_design_eye_event(event,x,y);}
    let kind=gui_event_kind(event);
    if kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_MOVE {
        let width=puppy_limit(PUPPY_DESIGN_MENU_WIDTH,1,puppy_design_width()-4);
        let dy=y-puppy_design_menu_y-1;
        let inside=x>puppy_design_menu_x && x<puppy_design_menu_x+width-1 && dy>=0 && dy<puppy_design_menu_count*PUPPY_DESIGN_MENU_ROW;
        if kind==GUI_MOUSE_MOVE {
            if inside {puppy_design_menu_choice=dy/PUPPY_DESIGN_MENU_ROW;puppy_tree_dirty=1;}
            return 1;
        }
        if inside && gui_event_button(event)==1 {return puppy_design_menu_activate(dy/PUPPY_DESIGN_MENU_ROW);}
        puppy_design_menu_close();
        if gui_event_button(event)==3 && x>=0 && x<puppy_design_width() && y>=0 {return puppy_design_context(x,y);}
        return 1;
    }
    if kind==GUI_KEY_DOWN {
        let key=gui_event_code(event);
        if key==40 || key==88 {return puppy_design_menu_activate(puppy_design_menu_choice);}
        if key==GUI_KEY_ESCAPE {puppy_design_menu_close();}
        if key==GUI_KEY_UP_ARROW || key==GUI_KEY_DOWN_ARROW {
            let step=1;if key==GUI_KEY_UP_ARROW {step=puppy_design_menu_count-1;}
            puppy_design_menu_choice=(puppy_design_menu_choice+step)%puppy_design_menu_count;puppy_tree_dirty=1;
        }
        return 1;
    }
    if kind==GUI_WHEEL || kind==GUI_RESIZE || (kind==GUI_FOCUS && !gui_event_code(event)) {
        puppy_design_menu_close();return 1;
    }
    return 0;
}
fn puppy_design_menu_draw(rgb,w,h,project,row) {
    let x=puppy_design_menu_x;let y=puppy_design_menu_y;
    let width=puppy_limit(PUPPY_DESIGN_MENU_WIDTH,1,w-4);
    let height=puppy_design_menu_count*PUPPY_DESIGN_MENU_ROW+2;
    puppy_ui_rect(rgb,w,h,x+2,y+2,width,height,16,25,27);
    puppy_ui_rect(rgb,w,h,x,y,width,height,89,111,109);
    let entries=puppy_design_menu_entries(project,row);
    let i=0;while i<cg_count(entries) {
        let top=y+1+i*PUPPY_DESIGN_MENU_ROW;let label=load64(cg_at(entries,i));
        if i==puppy_design_menu_choice {puppy_ui_rect(rgb,w,h,x+1,top,width-2,PUPPY_DESIGN_MENU_ROW,53,76,72);}
        else {puppy_ui_rect(rgb,w,h,x+1,top,width-2,PUPPY_DESIGN_MENU_ROW,30,43,47);}
        puppy_ui_text(rgb,w,h,x+10,top+18,label,x+width-6);
        i=i+1;
    }
}
fn puppy_design_eye(rgb,w,h,x,y,visible) {
    let r=115;let g=139;let b=139;
    if visible {r=153;g=218;b=191;}
    puppy_ui_rect(rgb,w,h,x+5,y,7,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+5,y+8,7,1,r,g,b);
    let i=1;while i<4 {
        let inset=4-i;let width=1+(i==1);
        puppy_ui_rect(rgb,w,h,x+inset,y+i,width,1,r,g,b);
        puppy_ui_rect(rgb,w,h,x+17-inset-width,y+i,width,1,r,g,b);
        puppy_ui_rect(rgb,w,h,x+inset,y+8-i,width,1,r,g,b);
        puppy_ui_rect(rgb,w,h,x+17-inset-width,y+8-i,width,1,r,g,b);
        i=i+1;
    }
    puppy_ui_rect(rgb,w,h,x,y+4,1,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+16,y+4,1,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+7,y+3,3,3,r,g,b);
    if !visible {
        i=0;while i<11 {
            puppy_ui_rect(rgb,w,h,x+3+i,y+9-i,2,1,178,193,193);i=i+1;
        }
    }
}
fn puppy_design_collision_icon(rgb,w,h,x,y,enabled) {
    let r=115;let g=139;let b=139;
    let br=115;let bg=139;let bb=139;
    if enabled {r=196;g=216;b=214;br=143;bg=217;bb=184;}
    // Left block outline (4x7)
    puppy_ui_rect(rgb,w,h,x,y+1,4,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x,y+7,4,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x,y+1,1,7,r,g,b);
    puppy_ui_rect(rgb,w,h,x+3,y+1,1,7,r,g,b);
    // Center contact barrier (2x9)
    puppy_ui_rect(rgb,w,h,x+6,y,2,9,br,bg,bb);
    // Right block outline (4x7)
    puppy_ui_rect(rgb,w,h,x+10,y+1,4,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+10,y+7,4,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+10,y+1,1,7,r,g,b);
    puppy_ui_rect(rgb,w,h,x+13,y+1,1,7,r,g,b);
    if !enabled {
        let i=0;while i<11 {
            puppy_ui_rect(rgb,w,h,x+2+i,y+9-i,2,1,178,193,193);i=i+1;
        }
    }
}
fn puppy_design_eye_tooltip(rgb,w,h,y,label) {
    let width=puppy_limit(puppy_toolbar_text_width(label)+18,110,w-16);
    let x=w-width-8;y=puppy_limit(y,2,h-28);
    puppy_ui_rect(rgb,w,h,x+2,y+2,width,24,16,25,27);
    puppy_ui_rect(rgb,w,h,x,y,width,24,89,111,109);
    puppy_ui_rect(rgb,w,h,x+1,y+1,width-2,22,23,34,37);
    puppy_ui_text(rgb,w,h,x+8,y+17,label,w-12);
}
fn puppy_design_folder_icon(rgb,w,h,x,y) {
    puppy_ui_rect(rgb,w,h,x+1,y,4,1,152,206,190);
    puppy_ui_rect(rgb,w,h,x,y+1,11,1,152,206,190);
    puppy_ui_rect(rgb,w,h,x,y+2,12,7,96,144,136);
    puppy_ui_rect(rgb,w,h,x+1,y+3,10,5,54,84,82);
    puppy_ui_rect(rgb,w,h,x,y+2,12,1,152,206,190);
    puppy_ui_rect(rgb,w,h,x,y+8,12,1,132,178,166);
    puppy_ui_rect(rgb,w,h,x,y+2,1,7,140,188,174);
    puppy_ui_rect(rgb,w,h,x+11,y+2,1,7,140,188,174);
}
fn puppy_design_panel(w,h) {
    puppy_rename_box_w=0;puppy_rename_box_h=0;
    let rgb=m_take(w*h*4);puppy_ui_rect(rgb,w,h,0,0,w,h,30,43,47);
    if puppy_assembly_choice_kind {puppy_ui_text(rgb,w,h,13,23,puppy_assembly_choice_title(),w-8);}
    else {puppy_ui_text(rgb,w,h,13,23,"Design",w-35);puppy_ui_text(rgb,w,h,w-27,23,"‹",w-6);}
    puppy_ui_rect(rgb,w,h,10,35,w-20,30,19,30,33);let q=puppy_query();
    if !m_len(q) {
        let hint="Search design";if puppy_assembly_choice_kind {hint=puppy_assembly_choice_search();}
        puppy_ui_tinted_text(rgb,w,h,17,55,hint,w-36,puppy_toolbar_font,142);
        if puppy_search_active && puppy_caret_visible() {puppy_ui_rect(rgb,w,h,17,41,1,18,230,248,240);}
    }else {
        puppy_search_scroll=puppy_text_scroll_update(q,puppy_search_cursor,w-54,puppy_search_scroll);
        puppy_ui_text_field(rgb,w,h,17,w-36,55,41,18,q,puppy_search_cursor,puppy_search_anchor,puppy_search_scroll,puppy_search_active,puppy_caret_visible());
        puppy_ui_text(rgb,w,h,w-31,55,"×",w-12);
    }
    if puppy_search_active {puppy_ui_rect(rgb,w,h,10,63,w-20,2,143,217,184);}
    let project=puppy_project_ro();let rows=puppy_design_rows(project);
    let selected=puppy_design_selected(rows);
    if puppy_assembly_choice_kind {selected=cg_at(rows,puppy_assembly_choice_cursor);}
    let has_footer=selected && !puppy_assembly_choice_kind;
    puppy_design_last_count=cg_count(rows);
    puppy_design_last_has_footer=has_footer!=0;
    let count=puppy_design_capacity_for(h,has_footer);let max=cg_count(rows)-count;if max<0 {max=0;}
    puppy_design_scroll=puppy_limit(puppy_design_scroll,0,max);let i=0;
    let eye_tip=0;let eye_y=0;
    while i<count && i+puppy_design_scroll<cg_count(rows) {
        let r=cg_at(rows,i+puppy_design_scroll);let x=10+load64(r+40)*13;let y=72+i*26;
        let is_drag_source=puppy_design_drag_active && puppy_design_drag_row_key && m_eq(load64(r+8),puppy_design_drag_row_key+24);
        let is_drop_target=puppy_design_drag_active && puppy_design_drag_target_id
            && ((puppy_design_drag_target_kind==1 && m_eq(load64(r+16),"assembly"))
                || (puppy_design_drag_target_kind==3 && m_eq(load64(r+16),"folder")))
            && m_eq(j_string(load64(r+24),"id"),puppy_design_drag_target_id+24);
        let is_multi_sel=0;
        if puppy_draft && puppy_sketch_sel_ids && m_eq(load64(r+16),"geometry") && load64(r+32)
            && puppy_design_owner(r)==cad_project_part(project) {
            let ask=puppy_draft_sketch(project);
            if ask && m_eq(j_string(load64(load64(r+32)+24),"id"),j_string(ask,"id"))
                && puppy_sketch_sel_has(j_string(load64(r+24),"id")) {is_multi_sel=1;}
        }
        if is_drop_target {
            puppy_ui_rect(rgb,w,h,5,y,w-10,25,143,217,184);
            puppy_ui_rect(rgb,w,h,6,y+1,w-12,23,44,82,78);
        }else if is_drag_source {
            puppy_ui_rect(rgb,w,h,5,y,w-10,25,38,56,61);
            puppy_ui_rect(rgb,w,h,5,y,2,25,106,152,160);
        }else if r==selected || is_multi_sel {
            puppy_ui_rect(rgb,w,h,5,y,w-10,25,53,76,72);
            puppy_ui_rect(rgb,w,h,5,y,2,25,143,217,184);
        }
        if load64(r+56) {
            let k=0;while k<4 {
                if load64(r+72) {puppy_ui_rect(rgb,w,h,x+k,y+10+k,8-2*k,1,153,180,174);}
                else {puppy_ui_rect(rgb,w,h,x+2+k,y+8+k,1,8-2*k,153,180,174);}
                k=k+1;
            }
        }
        let is_folder=m_eq(load64(r+16),"folder");
        let text_x=x+15;
        if is_folder {
            puppy_design_folder_icon(rgb,w,h,x+13,y+8);
            text_x=x+30;
        }
        let label=load64(r);if j_value(j_get(load64(r+24),"suppressed")) {label=m_cat(label," (suppressed)");}
        let right=w-8;if cg_count(rows)>count {right=w-10;}
        if puppy_design_sketch_row(r) {
            let visible=load64(r+88);right=w-40;
            puppy_design_eye(rgb,w,h,w-30,y+8,visible);
            if i==puppy_design_eye_row {
                eye_tip="Show sketch";if visible {eye_tip="Hide sketch";}
                eye_y=y+26;
            }
        }else if puppy_design_plane_row(r) {
            let visible=load64(r+88);right=w-40;
            puppy_design_eye(rgb,w,h,w-30,y+8,visible);
            if i==puppy_design_eye_row {
                eye_tip="Show plane";if visible {eye_tip="Hide plane";}
                eye_y=y+26;
            }
        }else if !cad_project_is_studio(project) && puppy_replace_row(r) && load64(r+24) {
            let col_on=puppy_instance_collision_enabled(load64(r+24));right=w-40;
            puppy_design_collision_icon(rgb,w,h,w-28,y+8,col_on);
            if i==puppy_design_eye_row {
                eye_tip="Enable collision";if col_on {eye_tip="Disable collision";}
                eye_y=y+26;
            }
        }
        if r==selected && puppy_rename_mode==1 && puppy_number_text && !puppy_assembly_choice_kind {
            let bx=text_x-4;let by=y+1;let bw=right-bx;let bh=23;
            if bw<40 {bx=puppy_limit(right-40,8,w-48);bw=right-bx;}
            puppy_rename_box_x=bx;puppy_rename_box_y=by+76;puppy_rename_box_w=bw;puppy_rename_box_h=bh;
            puppy_ui_rect(rgb,w,h,bx,by,bw,bh,143,217,184);
            puppy_ui_rect(rgb,w,h,bx+1,by+1,bw-2,bh-2,19,30,34);
            let edit=puppy_number_text+24;let tx=bx+5;let text_right=bx+bw-5;let avail=text_right-tx;
            puppy_rename_text_x=tx;
            puppy_number_scroll=puppy_text_scroll_update(edit,puppy_number_cursor,avail,puppy_number_scroll);
            puppy_ui_text_field(rgb,w,h,tx,text_right,y+18,by+3,bh-6,edit,puppy_number_cursor,puppy_number_anchor,puppy_number_scroll,1,puppy_caret_visible());
        }else {
            if is_drop_target && right-text_x>96 {
                let badge="+ Drop";if puppy_design_drag_target_kind==3 {badge="Move";}
                puppy_ui_text(rgb,w,h,text_x,y+18,label,right-54);
                puppy_ui_tinted_text(rgb,w,h,right-48,y+18,badge,right-2,puppy_toolbar_font,190);
            }else if load64(r+96) {
                puppy_ui_tinted_text(rgb,w,h,text_x,y+18,label,right,puppy_toolbar_font,118);
            }else {
                puppy_ui_text(rgb,w,h,text_x,y+18,label,right);
            }
        }
        i=i+1;
    }
    if !cg_count(rows) {puppy_ui_text(rgb,w,h,14,93,"No matches",w-8);}
    if cg_count(rows)>count && count>0 && max>0 {
        let track_y=72;let track_end=h-6;
        if has_footer {track_end=h-100;}
        let track_h=track_end-track_y;
        if track_h>20 {
            puppy_ui_rect(rgb,w,h,w-5,track_y,3,track_h,22,33,36);
            let thumb_h=puppy_limit((track_h*count)/cg_count(rows),20,track_h);
            let thumb_y=track_y+((track_h-thumb_h)*puppy_design_scroll)/max;
            puppy_ui_rect(rgb,w,h,w-5,thumb_y,3,thumb_h,82,114,116);
        }
    }
    if selected && !puppy_assembly_choice_kind {
        let node=load64(selected+24);let detail=j_string(node,"id");if !m_len(detail) {detail=load64(selected+16);}
        puppy_ui_rect(rgb,w,h,0,h-96,w,1,72,91,92);
        if puppy_connector_row(selected) && puppy_design_owner(selected)==cad_project_item(project) {
            let label=load64(selected);
            if !m_eq(label,detail) {label=m_cat(label,m_cat(" · ",detail));}
            puppy_ui_text(rgb,w,h,13,h-80,label,w-8);
            puppy_connector_grid(rgb,w,h,project,selected);
        }else {
            puppy_ui_text(rgb,w,h,13,h-74,load64(selected),w-8);
            if puppy_props_row_supported(project,selected) {
                let pcol=puppy_row_appearance_color(project,selected);
                let pmat=puppy_row_appearance_mat(project,selected);
                let prgb=puppy_parse_rgb(pcol,0x66ad94);
                puppy_ui_rect(rgb,w,h,10,h-63,w-20,22,38,54,58);
                puppy_ui_rect(rgb,w,h,15,h-58,12,12,18,26,29);
                puppy_ui_rect(rgb,w,h,16,h-57,10,10,(prgb>>16)&255,(prgb>>8)&255,prgb&255);
                puppy_ui_text(rgb,w,h,33,h-47,puppy_mat_label(pmat),w-88);
                puppy_ui_tinted_text(rgb,w,h,w-84,h-47,"Properties",w-14,puppy_toolbar_font,164);
            }else {
                puppy_ui_text(rgb,w,h,13,h-51,detail,w-8);
            }
            let action=puppy_design_action(selected);
            if action {puppy_ui_rect(rgb,w,h,10,h-36,w-20,27,48,68,70);puppy_ui_text(rgb,w,h,18,h-17,action,w-16);}
        }
    }
    puppy_panel_draw_border(rgb,w,h);
    if puppy_design_menu_count && !puppy_assembly_choice_kind {
        let mrow=selected;if puppy_design_menu_blank {mrow=0;}
        if puppy_design_menu_blank || mrow {puppy_design_menu_draw(rgb,w,h,project,mrow);}
    }
    if eye_tip && !puppy_design_menu_count {puppy_design_eye_tooltip(rgb,w,h,eye_y,eye_tip);}
    puppy_ui_upload(puppy_tree_texture,rgb,w,h);return 1;
}
fn puppy_design_click(x,y) {
    let w=puppy_design_width();let h=gui_height(load64(puppy_device))-76;
    if !puppy_assembly_choice_kind && y<31 && x>=w-45 {return puppy_design_toggle();}
    puppy_design_focus=1;
    if y>=35 && y<65 {
        if x>=w-37 {puppy_query_set("");}
        else if puppy_search_active {
            let pos=puppy_text_hit_offset(puppy_query(),x-17+puppy_search_scroll);
            puppy_search_cursor=pos;puppy_search_anchor=pos;puppy_caret_reset();puppy_tree_dirty=1;
        }
        return puppy_search_focus(1);
    }
    puppy_search_focus(0);
    let project=puppy_project_ro();let rows=puppy_design_rows(project);
    if puppy_assembly_choice_kind {
        let row=puppy_design_hit(rows,y,h);if row {return puppy_assembly_choice_apply(project,load64(row+24));}return 1;
    }
    let selected=puppy_design_selected(rows);
    if selected && y>=h-96 {
        if puppy_connector_row(selected) && puppy_design_owner(selected)==cad_project_item(project) {
            return puppy_connector_click(project,selected,x,y,w,h);
        }
        if y>=h-63 && y<h-41 && puppy_props_row_supported(project,selected) {
            return puppy_props_open_row(project,selected);
        }
        if y>=h-36 && y<h-9 {
            if puppy_design_action(selected) {return puppy_design_activate(project,selected);}
        }
        return 1;
    }
    let r=puppy_design_hit(rows,y,h);if !r {puppy_design_click_time=0;return 1;}
    if puppy_design_sketch_row(r) && puppy_design_eye_hit(x,w) {puppy_design_click_time=0;return puppy_design_toggle_sketch(project,r);}
    if puppy_design_plane_row(r) && puppy_design_eye_hit(x,w) {puppy_design_click_time=0;return puppy_design_toggle_plane(project,r);}
    if !cad_project_is_studio(project) && puppy_replace_row(r) && load64(r+24) && puppy_design_eye_hit(x,w) {
        puppy_design_click_time=0;return puppy_design_toggle_collision(project,r);
    }
    if load64(r+56) && (x<26+load64(r+40)*13 || m_eq(load64(r+16),"group")) {puppy_design_click_time=0;puppy_design_fold(r);return 1;}
    let previous_time=puppy_design_click_time;let now=gui_ticks();
    let same=puppy_design_selection && m_eq(puppy_design_selection+24,load64(r+8));
    puppy_design_click_time=now;
    if previous_time && same && now-previous_time<=420 && x>=26+load64(r+40)*13 && puppy_design_renameable(r) {
        puppy_design_click_time=0;
        return puppy_rename_item_begin(project,r);
    }
    puppy_design_choose(project,r);
    puppy_design_scroll_to(rows,r);
    let kind=load64(r+16);
    if !cad_project_is_studio(project) && (m_eq(kind,"part") || m_eq(kind,"assembly") || m_eq(kind,"sketch")) {
        return puppy_design_activate(project,r);
    }
    return 1;
}

fn puppy_design_navigation(key) {
    let project=puppy_project_ro();let rows=puppy_design_rows(project);
    let count=cg_count(rows);if !count {return 1;}
    if puppy_assembly_choice_kind {
        let cursor=puppy_limit(puppy_assembly_choice_cursor,0,count-1);
        if key==40 {return puppy_assembly_choice_apply(project,load64(cg_at(rows,cursor)+24));}
        if key==81 {cursor=puppy_limit(puppy_assembly_choice_cursor+1,0,count-1);}
        if key==82 {cursor=puppy_limit(puppy_assembly_choice_cursor-1,0,count-1);}
        puppy_assembly_choice_cursor=cursor;
        let capacity=puppy_design_capacity_for(gui_height(load64(puppy_device))-76,0);
        if cursor<puppy_design_scroll {puppy_design_scroll=cursor;}
        if capacity && cursor>=puppy_design_scroll+capacity {puppy_design_scroll=cursor-capacity+1;}
        puppy_tree_dirty=1;return 1;
    }
    let row=puppy_design_selected(rows);let i=0;
    while row && i<count && cg_at(rows,i)!=row {i=i+1;}
    if row {
        if key==40 && puppy_design_action(row) {return puppy_design_activate(project,row);}
        if load64(row+56) && !m_len(puppy_query()) && (key==40 || (key==79 && !load64(row+72)) || (key==80 && load64(row+72))) {
            puppy_design_fold(row);return 1;
        }
        if key==80 && load64(row+32) {while i && cg_at(rows,i)!=load64(row+32) {i=i-1;}}
        if key==79 && load64(row+56) && load64(row+72) && i+1<count {i=i+1;}
        if key==81 && i+1<count {i=i+1;}
        if key==82 && i {i=i-1;}
    }
    let capacity=puppy_design_capacity_for(gui_height(load64(puppy_device))-76,1);
    if i<puppy_design_scroll {puppy_design_scroll=i;}
    if capacity && i>=puppy_design_scroll+capacity {puppy_design_scroll=i-capacity+1;}
    return puppy_design_choose(project,cg_at(rows,i));
}
