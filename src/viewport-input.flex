// Gestures own transient selection and camera state. Hinge previews always
// evaluate from the document at mouse-down. Mouse-up creates one undo entry.
global puppy_pick_id=0;
global puppy_first=0;
global puppy_last=0;
global puppy_pan=0;
global puppy_button=0;
global puppy_start_x=0;
global puppy_start_y=0;
global puppy_prev_x=0;
global puppy_prev_y=0;
global puppy_moved=0;
global puppy_hinge=0;
global puppy_arc=0;
global puppy_draw_ranges=0;
global puppy_range_bytes=0;
global puppy_home=0;
global puppy_angle=0;
global puppy_low=0;
global puppy_high=0;
global puppy_asm_drag_id=0;
global puppy_asm_drag_name=0;
global puppy_asm_drag_first=0;
global puppy_asm_drag_count=0;
global puppy_asm_drag_start_pt=0;
global puppy_asm_drag_depth=0;
global puppy_asm_drag_base_tx=0;
global puppy_asm_drag_base_ty=0;
global puppy_asm_drag_base_tz=0;
global puppy_asm_drag_dx=0;
global puppy_asm_drag_dy=0;
global puppy_asm_drag_dz=0;
global puppy_asm_drag_toggle=0;
global puppy_asm_drag_group_ids=0;
global puppy_asm_drag_ranges=0;
global puppy_asm_drag_range_bytes=0;
global puppy_asm_drag_col_ready=0;
global puppy_asm_drag_col_mask=0;
global puppy_asm_drag_col_pcount=0;

global puppy_isolated=0;
global puppy_isolated_owner=0;
global puppy_visible_first=0;
global puppy_visible_count=0;
global puppy_body_count=0;
global puppy_click_id=0;
global puppy_click_time=0;
global puppy_click_x=0;
global puppy_click_y=0;

fn puppy_forget_click() {
    if puppy_click_id {puppy_drop(puppy_click_id);puppy_click_id=0;}
    return 1;
}
fn puppy_end_isolation() {
    if puppy_isolated {
        puppy_drop(puppy_isolated);puppy_isolated=0;
        puppy_drop(puppy_isolated_owner);puppy_isolated_owner=0;
    }
    return 1;
}
fn puppy_visible_id() {if puppy_isolated {return puppy_isolated+24;}return 0;}
fn puppy_isolate(project,id) {
    let mesh=cad_project_mesh(project);if j_get(mesh,"error") {return puppy_title(project,cg_error);}
    let part=0;if id {
        part=pc_find(j_get(mesh,"parts"),id);
        if !part || cg_j_count(j_get(mesh,"parts"))<2 {return 1;}
    }
    puppy_end_isolation();
    let message="Showing all parts";
    if part {
        puppy_isolated=puppy_snapshot(j_string(part,"id"));
        puppy_isolated_owner=puppy_snapshot(j_string(cad_project_item(project),"id"));
        message=m_cat("Isolated ",j_string(part,"name"));
    }
    if !puppy_upload(project,mesh) {return puppy_title(project,cg_error);}
    render_orbit_fit(puppy_orbit);
    return puppy_title(project,message);
}
fn puppy_occurrence_click() {
    let now=gui_ticks();let id=puppy_pick_id+24;
    let twice=puppy_click_id && m_eq(id,puppy_click_id+24) && now-puppy_click_time<=420
        && cg_abs(puppy_start_x-puppy_click_x)<=4 && cg_abs(puppy_start_y-puppy_click_y)<=4;
    puppy_forget_click();
    if twice {return puppy_isolate(puppy_project_ro(),id);}
    puppy_click_id=puppy_snapshot(id);puppy_click_time=now;
    puppy_click_x=puppy_start_x;puppy_click_y=puppy_start_y;return 0;
}

fn puppy_ray_at(ray,depth) {
    let p=m_take(24);
    render_ray_point(p,load64(ray),load64(ray+8),depth);
    return p;
}
fn puppy_clear_pick() {
    puppy_placement_open=0;puppy_placement_slot=-1;
    puppy_mate_selection(0);
    if puppy_mate_selection_frame {puppy_drop(puppy_mate_selection_frame);puppy_mate_selection_frame=0;}
    if puppy_definition {puppy_drop(puppy_definition);puppy_definition=0;}
    puppy_copy_focus=0;
    if puppy_pick_id {puppy_drop(puppy_pick_id);puppy_pick_id=0;}
    puppy_pcb3d_sel_clear();puppy_pcb_sel_clear();puppy_pcb_sel_net_clear();
    puppy_face_clear();puppy_vmenu_close();
    puppy_first=0;puppy_last=0;return 1;
}
fn puppy_limit(value,low,high) {if value<low {return low;}if value>high {return high;}return value;}
fn puppy_fit() {
    let project=puppy_project_ro();
    if puppy_pcb3d_active() {
        puppy_pcb3d_fit(puppy_pcb_active_board(project));
        puppy_hover_clear();
        return puppy_title(project,"PCB view fitted");
    }
    if cad_project_part(project) {puppy_part_sketch_fit();}
    render_orbit_fit(puppy_orbit);puppy_hover_clear();
    return puppy_title(project,"View fitted");
}
// The cable solver uses one flag per occurrence. Coalesce only at draw time
// so the preview submits a single draw for each contiguous rigid range.
fn puppy_draw_drag_ranges(ranges,bytes,mode) {
    let first=0;let k=0;
    let vis_end=puppy_visible_first+puppy_visible_count;
    while k<bytes && first<vis_end {
        let moving=load64(ranges+k+8);
        let end=first;
        while k<bytes && load64(ranges+k+8)==moving {
            end=end+load64(ranges+k);k=k+16;
        }
        let lo=puppy_limit(first,puppy_visible_first,vis_end);
        let hi=puppy_limit(end,puppy_visible_first,vis_end);
        if hi>lo {
            render_studio_set_motion(puppy_material,moving*mode,0,0,0);
            if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,lo,hi-lo) {return 0;}
        }
        first=end;
    }
    render_studio_set_motion(puppy_material,0,0,0,0);
    return 1;
}
fn puppy_draw_occurrences() {
    if veh_drive_mesh && veh_drive_state() {return veh_drive_gpu_draw();}
    render_studio_set_motion(puppy_material,0,0,0,0);
    if puppy_definition {
        let part=pc_first(j_parse(puppy_catalog+24));
        while part {
            let start=j_integer(part,"first");let count=j_integer(part,"count");
            if !puppy_isolated || start==puppy_visible_first {
                let end=0;if !puppy_props_open && m_eq(j_string(part,"part"),puppy_definition+24) {end=start+count;}
                render_studio_set_selection(puppy_material,start,end);
                if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,start,count) {return 0;}
            }
            part=load64(part+24);
        }
        return 1;
    }
    if puppy_asm_drag_id && puppy_moved && (puppy_asm_drag_dx || puppy_asm_drag_dy || puppy_asm_drag_dz) {
        let shift=m_take(12);
        render_float(shift,puppy_asm_drag_dx,1000000000);
        render_float(shift+4,puppy_asm_drag_dy,1000000000);
        render_float(shift+8,puppy_asm_drag_dz,1000000000);
        render_studio_set_motion(puppy_material,0,0,shift,0);
        if puppy_asm_drag_ranges && puppy_asm_drag_range_bytes {
            return puppy_draw_drag_ranges(puppy_asm_drag_ranges,puppy_asm_drag_range_bytes,2);
        }
        let vis_start=puppy_visible_first;let vis_end=vis_start+puppy_visible_count;
        let d0=puppy_limit(puppy_asm_drag_first,vis_start,vis_end);
        let d1=puppy_limit(puppy_asm_drag_first+puppy_asm_drag_count,vis_start,vis_end);
        if d0>vis_start {
            render_studio_set_motion(puppy_material,0,0,0,0);
            if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,vis_start,d0-vis_start) {return 0;}
        }
        if d1>d0 {
            render_studio_set_motion(puppy_material,2,0,0,0);
            if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,d0,d1-d0) {return 0;}
        }
        if vis_end>d1 {
            render_studio_set_motion(puppy_material,0,0,0,0);
            if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,d1,vis_end-d1) {return 0;}
        }
        render_studio_set_motion(puppy_material,0,0,0,0);
        render_studio_flush(puppy_material);
        return 1;
    }
    if puppy_cdrag_active && puppy_cdrag_draw && puppy_angle!=puppy_home {
        return puppy_cdrag_draw_occurrences(0);
    }
    if puppy_gpu_xform_active && puppy_gpu_xforms && puppy_vis_ranges && puppy_vis_mask_n>0 {
        let vis_start=puppy_visible_first;let vis_end=vis_start+puppy_visible_count;
        let span_start=-1;let span_end=-1;let span_xf=0;let vi=0;
        while vi<puppy_vis_mask_n {
            let show=1;
            if puppy_vis_active && puppy_vis_mask {show=load8(puppy_vis_mask+vi);}
            let rf=load64(puppy_vis_ranges+vi*16);
            let rc=load64(puppy_vis_ranges+vi*16+8);
            if show && rc>0 {
                let lo=puppy_limit(rf,vis_start,vis_end);
                let hi=puppy_limit(rf+rc,vis_start,vis_end);
                if hi>lo {
                    let xf=puppy_gpu_xforms+vi*32;
                    if span_start<0 {span_start=lo;span_end=hi;span_xf=xf;}
                    else if lo==span_end && puppy_gpu_xf_eq(span_xf,xf) {span_end=hi;}
                    else {
                        if !puppy_gpu_draw_span(puppy_surface,span_xf,span_start,span_end-span_start) {return 0;}
                        span_start=lo;span_end=hi;span_xf=xf;
                    }
                }
            }
            vi=vi+1;
        }
        if span_start>=0 {
            if !puppy_gpu_draw_span(puppy_surface,span_xf,span_start,span_end-span_start) {return 0;}
        }
        render_studio_set_motion(puppy_material,0,0,0,0);
        render_studio_flush(puppy_material);
        return 1;
    }
    if puppy_vis_active && puppy_vis_mask && puppy_vis_ranges && puppy_vis_mask_n>0 {
        let vis_start=puppy_visible_first;let vis_end=vis_start+puppy_visible_count;
        let span_start=-1;let span_end=-1;let vi=0;
        while vi<puppy_vis_mask_n {
            let rf=load64(puppy_vis_ranges+vi*16);
            let rc=load64(puppy_vis_ranges+vi*16+8);
            if load8(puppy_vis_mask+vi) && rc>0 {
                let lo=puppy_limit(rf,vis_start,vis_end);
                let hi=puppy_limit(rf+rc,vis_start,vis_end);
                if hi>lo {
                    if span_start<0 {span_start=lo;span_end=hi;}
                    else if lo==span_end {span_end=hi;}
                    else {
                        if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,span_start,span_end-span_start) {return 0;}
                        span_start=lo;span_end=hi;
                    }
                }
            }
            vi=vi+1;
        }
        if span_start>=0 {
            if !render_studio_draw(puppy_device,puppy_material,puppy_surface,4,span_start,span_end-span_start) {return 0;}
        }
        return 1;
    }
    if !puppy_draw_ranges || puppy_angle==puppy_home {
        return render_studio_draw(puppy_device,puppy_material,puppy_surface,4,puppy_visible_first,puppy_visible_count);
    }
    let axis=m_take(12);let pivot=m_take(12);let cs=m_take(8);let k=0;
    while k<3 {
        render_float(axis+k*4,load64(puppy_arc+72+k*8),1000000);
        render_float(pivot+k*4,load64(puppy_arc+k*8),1000000000);k=k+1;
    }
    let angle=(puppy_angle-puppy_home)/1000;
    render_float(cs,cg_cos(angle),1000000);render_float(cs+4,cg_sin(angle),1000000);
    render_studio_set_motion(puppy_material,0,axis,pivot,cs);
    return puppy_draw_drag_ranges(puppy_draw_ranges,puppy_range_bytes,1);
}
fn puppy_project_revolute_frame(project,id) {
    cg_begin();let item=cad_project_item(project);if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let data=j_get(item,"data");let instances=j_get(data,"instances");let limit=cg_j_count(instances);
    let chain=0;
    while chain<limit {
        let instance=pc_find(instances,id);if !instance || j_value(j_get(instance,"fixed")) || j_value(j_get(instance,"grounded")) {return 0;}
        let mate=pc_first(j_get(data,"mates"));let incoming=0;
        while mate {
            if m_eq(j_string(j_get(mate,"b"),"instanceId"),id) {
                if incoming {return 0;}incoming=mate;
            }
            mate=load64(mate+24);
        }
        if !incoming || j_value(j_get(incoming,"suppressed")) || j_value(j_get(incoming,"locked")) {return 0;}
        let a=j_get(incoming,"a");id=j_string(a,"instanceId");
        let kind=j_string(incoming,"type");
        if m_eq(kind,"revolute") {
            let drv_id=puppy_couplings_coupler_driver(data,j_string(incoming,"id"));
            if m_len(drv_id) {
                let drv_mate=pc_find(j_get(data,"mates"),drv_id);
                if drv_mate && m_eq(j_string(drv_mate,"type"),"revolute") && !j_value(j_get(drv_mate,"suppressed")) && !j_value(j_get(drv_mate,"locked")) {
                    incoming=drv_mate;
                    a=j_get(incoming,"a");
                    id=j_string(a,"instanceId");
                }
            }
            let frame=pc_pose_frame(pc_connector(data,a),"position");
            let rows=puppy_asm_poses_ro(project);if cg_error {return 0;}
            if j_kind(j_get(a,"instanceId"))!=0 {
                let parent=ca_find(rows,id);if !parent {return 0;}
                frame=ca_product(load64(parent+24),frame);
            }
            let servo=pc_mate_servo(data,j_string(incoming,"id"));
            return cg_v(frame,servo,incoming);
        }
        if !m_eq(kind,"fasten") {return 0;}chain=chain+1;
    }
    return 0;
}
fn puppy_set_hinge(project,hit,parts) {
    puppy_cdrag_clear();
    let id=load64(load64(hit+16));let studio=cad_project_is_studio(project);let joint=0;
    let mesh=0;
    if studio {
        if !puppy_solved_assembly {return 0;}
        mesh=j_object();j_add(mesh,"assembly",j_parse(puppy_solved_assembly+24));joint=cad_studio_hinge(project,mesh,id);
    }else {joint=puppy_project_revolute_frame(project,id);}
    if !joint {return 0;}
    let frame=load64(joint);let servo=load64(joint+8);let mate=load64(joint+16);
    let point=load64(hit);let delta=cg_sub(point,frame+72);
    let axis=cg_v(load64(frame+16),load64(frame+40),load64(frame+64));
    m_copy(puppy_arc+72,axis,24);
    let along=(load64(delta)*load64(axis)+load64(delta+8)*load64(axis+8)+load64(delta+16)*load64(axis+16))/1000000;
    let k=0;let radius=0;
    while k<24 {
        let pivot=load64(frame+72+k)+load64(axis+k)*along/1000000;
        store64(puppy_arc+k,pivot);let r=load64(point+k)-pivot;
        store64(puppy_arc+24+k,r);radius=radius+r*r;k=k+8;
    }
    if radius<10000 {return 0;}
    let tangent=cg_cross(axis,puppy_arc+24);k=0;
    while k<24 {store64(puppy_arc+48+k,load64(tangent+k)/1000000);k=k+8;}
    let index=0;let followers=0;
    if studio {
        puppy_home=cg_number(j_get(mate,"value"));puppy_low=cg_number(j_get(mate,"minimum"));
        puppy_high=cg_number(j_get(mate,"maximum"));let fields=cad_studio_properties(project);
        while index<cg_count(fields) && load64(cg_at(fields,index))!=servo {index=index+1;}
        if index==cg_count(fields) {return 0;}
        followers=cad_studio_hinge_followers(mesh,mate);
        if puppy_harness_moves(project,followers) {followers=0;}
    }else {
        let data=j_get(cad_project_item(project),"data");
        puppy_home=0;puppy_low=-180000000;puppy_high=180000000;
        if servo {
            if j_get(servo,"homeDeg") {puppy_home=pc_pose_number(j_get(servo,"homeDeg"));}
            let range=j_get(servo,"commandRange");
            if j_get(range,"minDeg") {puppy_low=pc_pose_number(j_get(range,"minDeg"));}
            if j_get(range,"maxDeg") {puppy_high=pc_pose_number(j_get(range,"maxDeg"));}
            let row=pc_first(j_get(data,"actuators"));
            while row && row!=servo {
                if m_eq(j_string(row,"type"),"servo") && j_get(row,"homeDeg") {index=index+1;}
                row=load64(row+24);
            }
        }else {
            index=puppy_selected;
        }
        let mlim=j_get(mate,"limits");
        if mlim && j_kind(mlim)==3 {
            let p0=pc_first(mlim);let p1=0;if p0 {p1=load64(p0+24);}
            if p0 && p1 {
                let lo=cg_number(p0);let hi=cg_number(p1);
                if !cg_error {
                    if hi<lo {let tmp=lo;lo=hi;hi=tmp;}
                    if lo<=puppy_home && lo>puppy_low {puppy_low=lo;}
                    if hi>=puppy_home && hi<puppy_high {puppy_high=hi;}
                }else {cg_error=0;}
            }
        }
        if !puppy_couplings_mate_is_coupled(data,j_string(mate,"id")) {
            followers=cad_project_hinge_followers(data,mate);
        }
        if !followers {
            puppy_cdrag_begin(project,data,parts,j_string(mate,"id"));
        }
    }
    puppy_angle=puppy_home;
    if cg_error || puppy_low>puppy_home || puppy_high<puppy_home {return 0;}
    if followers {
        puppy_range_bytes=16*cg_j_count(parts);
        puppy_draw_ranges=alloc(puppy_range_bytes);let k=0;let part=pc_first(parts);
        while part {
            store64(puppy_draw_ranges+k,j_integer(part,"count"));
            store64(puppy_draw_ranges+k+8,ca_find(followers,j_string(part,"id"))!=0);
            k=k+16;part=load64(part+24);
        }
    }
    puppy_selected=index;puppy_hinge=puppy_snapshot(j_string(mate,"id"));return 1;
}
fn puppy_view_press(button,x,y) {
    if puppy_button {return 0;}
    puppy_button=button;puppy_start_x=x;puppy_start_y=y;puppy_prev_x=x;puppy_prev_y=y;puppy_moved=0;
    return 1;
}
fn puppy_view_anchor_camera(button,ray,hit) {
    let window=load64(puppy_device);
    let w=gui_width(window);let h=gui_height(window);
    let mode=RENDER_DRAG_ORBIT;if button==2 {mode=RENDER_DRAG_PAN;}
    let hit_pt=0;if hit {hit_pt=load64(hit);}
    render_orbit_begin(puppy_orbit,puppy_view,mode,puppy_start_x,puppy_start_y,hit_pt,w,h);
    return 1;
}
fn puppy_catalog_entry_at(parts,index) {
    let row=pc_first(parts);let i=0;
    while row && i<index {row=load64(row+24);i=i+1;}
    return row;
}
fn puppy_edge_title(name) {
    let base=m_cat("Selected ",m_cat(name,"   |   Edge"));
    if puppy_sel_edge_length>0 {
        let rounded=(puppy_sel_edge_length+5000)/10000*10000;
        return m_cat(base,m_cat(" (",m_cat(puppy_display_number(rounded)," mm)")));
    }
    return base;
}
fn puppy_asm_drag_clear() {
    if puppy_asm_drag_id {puppy_drop(puppy_asm_drag_id);puppy_asm_drag_id=0;}
    if puppy_asm_drag_name {puppy_drop(puppy_asm_drag_name);puppy_asm_drag_name=0;}
    if puppy_asm_drag_group_ids {puppy_drop(puppy_asm_drag_group_ids);puppy_asm_drag_group_ids=0;}
    if puppy_asm_drag_ranges {syscall(11,puppy_asm_drag_ranges,puppy_asm_drag_range_bytes,0,0,0,0);puppy_asm_drag_ranges=0;puppy_asm_drag_range_bytes=0;}
    if puppy_asm_drag_col_mask {syscall(11,puppy_asm_drag_col_mask,puppy_asm_drag_col_pcount,0,0,0,0);puppy_asm_drag_col_mask=0;}
    puppy_asm_drag_col_pcount=0;puppy_asm_drag_col_ready=0;
    puppy_asm_drag_first=0;puppy_asm_drag_count=0;puppy_asm_drag_depth=0;
    puppy_asm_drag_dx=0;puppy_asm_drag_dy=0;puppy_asm_drag_dz=0;puppy_asm_drag_toggle=0;
    puppy_col_free();
    return 1;
}
fn puppy_asm_mate_side_owner(data,side) {
    if !side {return "";}
    if j_kind(side)==2 {
        let conn=pc_find(j_get(data,"connectors"),j_value(side));
        if conn {return j_string(conn,"instanceId");}
        return "";
    }
    let owner=j_string(side,"instanceId");
    if m_len(owner) {return owner;}
    let cid=j_string(side,"connectorId");
    if m_len(cid) {
        let conn=pc_find(j_get(data,"connectors"),cid);
        if conn {return j_string(conn,"instanceId");}
    }
    return "";
}
fn puppy_asm_group_has(group,id) {
    let i=0;while i<cg_count(group) {
        if m_eq(cg_at(group,i),id) {return 1;}
        i=i+1;
    }
    return 0;
}
// A translation carries the entire connected component. Stop at the first
// anchor instead of walking the rest of a grounded assembly on every pick.
fn puppy_asm_free_group(data,start_id) {
    let group=cg_array();if !cg_push(group,start_id) {return 0;}
    let q=0;
    while q<cg_count(group) {
        let cur=cg_at(group,q);
        let inst=pc_find(j_get(data,"instances"),cur);
        if inst && (j_value(j_get(inst,"fixed")) || j_value(j_get(inst,"grounded"))) {return 0;}
        let mate=pc_first(j_get(data,"mates"));
        while mate {
            let a=puppy_asm_mate_side_owner(data,j_get(mate,"a"));
            let b=puppy_asm_mate_side_owner(data,j_get(mate,"b"));
            let other=0;
            if m_eq(a,cur) {other=b;}else if m_eq(b,cur) {other=a;}
            if other {
                if !m_len(other) {
                    if m_eq(j_string(mate,"type"),"fasten") {return 0;}
                }else if !puppy_asm_group_has(group,other) && !cg_push(group,other) {return 0;}
            }
            mate=load64(mate+24);
        }
        q=q+1;
    }
    return group;
}
fn puppy_asm_drag_arm(project,ray,hit,entry,toggle) {
    puppy_asm_drag_clear();
    if puppy_hinge || cad_project_is_studio(project) || !ray || !hit || !entry {return 0;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let id=j_string(entry,"id");
    if !m_len(id) {return 0;}
    let data=j_get(item,"data");
    let moving_group=puppy_asm_free_group(data,id);
    if !moving_group {return 0;}
    let rows=puppy_asm_poses_ro(project);
    let row=0;if rows {row=ca_find(rows,id);}
    if !row {cg_error=0;return 0;}
    let pose=load64(row+24);
    puppy_asm_drag_base_tx=load64(pose+72);
    puppy_asm_drag_base_ty=load64(pose+80);
    puppy_asm_drag_base_tz=load64(pose+88);
    let pt=load64(hit);
    m_copy(puppy_asm_drag_start_pt,pt,24);
    let dir=load64(ray+8);let axis=0;let k=8;
    while k<24 {if cg_abs(load64(dir+k))>cg_abs(load64(dir+axis)) {axis=k;}k=k+8;}
    if !load64(dir+axis) {return 0;}
    puppy_asm_drag_depth=(load64(pt+axis)-load64(load64(ray)+axis))*1000/load64(dir+axis);
    puppy_asm_drag_id=puppy_snapshot(id);
    let name=j_string(entry,"name");if !m_len(name) {name=id;}
    puppy_asm_drag_name=puppy_snapshot(name);
    puppy_asm_drag_first=j_integer(entry,"first");
    puppy_asm_drag_count=j_integer(entry,"count");
    puppy_asm_drag_toggle=toggle;
    let jids=j_array();let gi=0;
    while gi<cg_count(moving_group) {j_add(jids,0,j_new(2,cg_at(moving_group,gi)));gi=gi+1;}
    puppy_asm_drag_group_ids=puppy_snapshot(j_encode(jids));
    if puppy_catalog {
        let parts=j_parse(puppy_catalog+24);let pcount=cg_j_count(parts);
        if pcount>0 {
            let rbytes=pcount*16;let rbuf=alloc(rbytes);
            let mask=alloc(pcount);
            if mask>0 {gui__zero(mask,pcount);}
            let p=pc_first(parts);let pidx=0;
            while p && pidx<pcount {
                let in_grp=puppy_asm_group_has(moving_group,j_string(p,"id"));
                if in_grp && mask>0 {store8(mask+pidx,1);}
                if rbuf>0 {
                    store64(rbuf+pidx*16,j_integer(p,"count"));
                    store64(rbuf+pidx*16+8,in_grp);
                }
                p=load64(p+24);pidx=pidx+1;
            }
            if rbuf>0 {puppy_asm_drag_ranges=rbuf;puppy_asm_drag_range_bytes=rbytes;}
            if mask>0 {puppy_asm_drag_col_mask=mask;puppy_asm_drag_col_pcount=pcount;}
            puppy_asm_drag_col_ready=0;
        }
    }
    return 1;
}
fn puppy_drag_assembly(x,y) {
    let ray=puppy_ray(x,y);if !ray {return 1;}
    let pt=puppy_ray_at(ray,puppy_asm_drag_depth);
    let nx=puppy_limit(puppy_asm_drag_base_tx+load64(pt)-load64(puppy_asm_drag_start_pt),-5000000000,5000000000);
    let ny=puppy_limit(puppy_asm_drag_base_ty+load64(pt+8)-load64(puppy_asm_drag_start_pt+8),-5000000000,5000000000);
    let nz=puppy_limit(puppy_asm_drag_base_tz+load64(pt+16)-load64(puppy_asm_drag_start_pt+16),-5000000000,5000000000);
    let want_dx=nx-puppy_asm_drag_base_tx;
    let want_dy=ny-puppy_asm_drag_base_ty;
    let want_dz=nz-puppy_asm_drag_base_tz;
    if !puppy_asm_drag_col_ready {
        puppy_asm_drag_col_ready=1;
        if puppy_collision_mode && puppy_asm_drag_col_mask && puppy_asm_drag_col_pcount>0 {
            puppy_col_prepare_from_hover_group(puppy_project_ro(),puppy_asm_drag_col_mask,puppy_asm_drag_col_pcount);
        }
    }
    let resolved=m_take(24);
    puppy_col_resolve(want_dx,want_dy,want_dz,resolved);
    puppy_cables_resolve_translate_drag(puppy_project_ro(),puppy_asm_drag_dx,puppy_asm_drag_dy,puppy_asm_drag_dz,resolved);
    puppy_asm_drag_dx=load64(resolved);
    puppy_asm_drag_dy=load64(resolved+8);
    puppy_asm_drag_dz=load64(resolved+16);
    puppy_cables_update_translate_drag(puppy_project_ro(),puppy_asm_drag_dx,puppy_asm_drag_dy,puppy_asm_drag_dz);
    puppy_face_clear();
    puppy_first=puppy_asm_drag_first;puppy_last=puppy_asm_drag_first+puppy_asm_drag_count;
    let name="occurrence";if puppy_asm_drag_name {name=puppy_asm_drag_name+24;}
    let label=m_cat("Moving ",m_cat(name,m_cat("  (",m_cat(puppy_display_number(puppy_asm_drag_dx),m_cat(", ",m_cat(puppy_display_number(puppy_asm_drag_dy),m_cat(", ",m_cat(puppy_display_number(puppy_asm_drag_dz)," mm)"))))))));
    if puppy_collision_hit {label=m_cat(label,"  ·  Contact");}
    return puppy_title_status(puppy_cables_append_status(label));
}
fn puppy_part_pick_feature_id(project,ray,entry) {
    if puppy_selected_face {
        let sid=j_string(j_parse(puppy_selected_face+24),"sourceId");
        if m_len(sid) {return sid;}
    }
    if ray && cad_project_part(project) {
        let face=cad_project_pick_face_in(project,load64(ray),load64(ray+8),puppy_visible_id());
        cg_error=0;
        if face && m_len(j_string(face,"sourceId")) {return j_string(face,"sourceId");}
    }
    if entry {return j_string(entry,"id");}
    return 0;
}
fn puppy_design_sync_3d_pick(project,ray,entry) {
    if !entry {return 0;}
    if cad_project_is_studio(project) {return puppy_design_sync_studio_pick(project,entry);}
    let item=cad_project_item(project);
    if item && m_eq(j_string(item,"type"),"assembly") {
        return puppy_design_sync_assembly_instance(project,j_string(entry,"id"));
    }
    if cad_project_part(project) {
        return puppy_design_sync_part_feature(project,puppy_part_pick_feature_id(project,ray,entry));
    }
    return 0;
}
fn puppy_surface_pick_hit(project,ray,parts) {
    if !ray || puppy_empty {return 0;}
    if !puppy_step_preview && puppy_hover_tri_count>0 && puppy_hover_complete && parts {
        return puppy_fast_surface_hit(ray,parts);
    }
    return cad_project_surface_hit_in(project,load64(ray),load64(ray+8),puppy_visible_id());
}
fn puppy_element_frame_cached(project,hit,inward) {
    let owner=load64(load64(hit+16));
    let rows=puppy_asm_poses_ro(project);if cg_error {return 0;}
    let instance=ca_find(rows,owner);
    if !instance {return cg_fail("Pick a face on an assembly instance");}
    let inv=ca_inverse(load64(instance+24));let point=ca_point(inv,load64(hit));
    let k=0;while k<24 {
        let scale=load64(load64(instance+40)+k);if !scale {return cg_fail("Assembly scale must be nonzero");}
        store64(point+k,load64(point+k)*1000000/scale);store64(inv+72+k,0);k=k+8;
    }
    let z=cg_normal(ca_point(inv,load64(hit+8)));if !z {return cg_fail("Mate face needs a surface normal");}
    let kind=load64(hit+24);
    if inward && !pm_edge_kind(kind) {z=cg_v(-load64(z),-load64(z+8),-load64(z+16));}
    let frame=pm_frame(owner,point,pm_rotation(z));
    if frame {cg_j_text(frame,"pickKind",kind);}
    return frame;
}
fn puppy_view_down(button,x,y) {
    if !puppy_view_press(button,x,y) {return 1;}
    puppy_hover_clear();puppy_asm_drag_clear();
    let ray=puppy_ray(x,y);
    if button!=1 {
        let hit=0;
        if ray && !puppy_empty {
            if !puppy_step_preview && puppy_hover_tri_count>0 && puppy_hover_complete {
                let dir=cg_normal(load64(ray+8));
                if dir {
                    let thit=puppy_hover_tri_hit(load64(ray),dir);
                    if thit {hit=cg_v(load64(thit+16),0,0);}
                }
            }else {
                let source=puppy_history;if puppy_step_preview {source=puppy_step_preview;}
                let project=0;if source==puppy_history {project=puppy_project_ro();}else {project=cad_project_open(source+24);}
                hit=cad_project_surface_hit_in(project,load64(ray),load64(ray+8),puppy_visible_id());
            }
        }
        return puppy_view_anchor_camera(button,ray,hit);
    }
    let source=puppy_history;if puppy_step_preview {source=puppy_step_preview;}
    let project=0;if source==puppy_history {project=puppy_project_ro();}else {project=cad_project_open(source+24);}
    let hit=0;let element=0;
    let is_v4_asm=!cad_project_is_studio(project) && m_eq(j_string(cad_project_item(project),"type"),"assembly");
    if ray && !puppy_empty {
        if !puppy_step_preview && puppy_hover_tri_count>0 && puppy_hover_complete && puppy_catalog {
            let fast_parts=j_parse(puppy_catalog+24);
            if m_eq(j_string(cad_project_item(project),"type"),"assembly") {
                element=puppy_fast_mate_hit(ray,fast_parts);
                if element {hit=load64(element+32);}
            }else {
                hit=puppy_fast_surface_hit(ray,fast_parts);
            }
        }else if m_eq(j_string(cad_project_item(project),"type"),"assembly") {
            element=puppy_mate_hit(project,ray);if element {hit=load64(element+32);}
            if !hit {hit=cad_project_surface_hit_in(project,load64(ray),load64(ray+8),puppy_visible_id());}
        }else {
            hit=cad_project_surface_hit_in(project,load64(ray),load64(ray+8),puppy_visible_id());
        }
    }
    if cad_project_part(project) && puppy_planes_pickable() && puppy_planes_selected_id(project) {
        let corner=puppy_planes_pick_handle(project,x,y);
        if corner>=0 {return puppy_planes_drag_begin(project,corner);}
    }
    let can_toggle=!element && (cad_project_part(project) || !j_get(project,"assembly"));
    let prev_plane_id=puppy_planes_selected_id(project);
    let prev_vert=puppy_selected_vertex;let prev_vx=puppy_sel_vx;let prev_vy=puppy_sel_vy;let prev_vz=puppy_sel_vz;
    let prev_edge_key=puppy_sel_edge_key;let prev_face_key=puppy_sel_face_key;
    puppy_clear_pick();
    if !puppy_mating && ray && !puppy_empty && puppy_pcb3d_scene_count>0 {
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
            let hkind=load64(hk_p);let hid=load64(cid_p);let lbl=load64(lbl_p);
            if prev_plane_id {puppy_planes_clear_selection(project);}
            puppy_pcb3d_sel_set(hkind,hid);
            if hkind==1 {
                puppy_pcb_sel_set_by_id(project,hid);
                puppy_design_sync_electrical(project,"component",hid);
            }else {
                puppy_pcb_sel_clear();puppy_pcb_sel_track=-1;
                puppy_pcb_sel_net_set(hid);
                puppy_design_sync_electrical(project,"net",hid);
            }
            if hit && is_v4_asm {
                let body=load64(hit+16);let parts=j_parse(puppy_catalog+24);
                let entry=pc_find(parts,load64(body));
                if entry {
                    puppy_pick_id=puppy_snapshot(j_string(entry,"id"));
                    puppy_asm_drag_arm(project,ray,hit,entry,0);
                }
            }
            return puppy_title(project,m_cat("Selected ",lbl));
        }
    }
    let vert_hit=0;
    if !element && (!puppy_empty || puppy_part_sketch_available()) {vert_hit=puppy_vertex_select(x,y);}
    if vert_hit {
        let toggle_vert=can_toggle && prev_vert && puppy_sel_vx==prev_vx && puppy_sel_vy==prev_vy && puppy_sel_vz==prev_vz;
        if toggle_vert && !is_v4_asm {
            puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");
        }
        if prev_plane_id {puppy_planes_clear_selection(project);}
        let coords=puppy_vertex_coords_text();
        if hit {
            let body=load64(hit+16);let parts=j_parse(puppy_catalog+24);let entry=pc_find(parts,load64(body));
            if entry {
                puppy_pick_id=puppy_snapshot(j_string(entry,"id"));
                puppy_set_hinge(project,hit,parts);
                if !puppy_hinge {puppy_asm_drag_arm(project,ray,hit,entry,toggle_vert);}
                if toggle_vert && !puppy_asm_drag_id && !puppy_hinge {puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");}
                puppy_design_sync_3d_pick(project,ray,entry);
                return puppy_title(project,m_cat("Selected ",m_cat(load64(body+8),m_cat("   |   Vertex (",m_cat(coords,")")))));
            }
        }
        if toggle_vert {puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");}
        let skv=puppy_part_sketch_pick_vert_ids(project,puppy_sel_vx,puppy_sel_vy,puppy_sel_vz);
        if skv {puppy_design_sync_sketch_entity(project,load64(skv),load64(skv+8));}
        return puppy_title(project,m_cat("Selected Vertex (",m_cat(coords,")")));
    }
    let edge_sel=0;
    if !element && ray && (!puppy_empty || puppy_part_sketch_available()) {edge_sel=puppy_edge_select(project,x,y,ray);}
    let toggle_edge=edge_sel && can_toggle && prev_edge_key && puppy_sel_edge_key==prev_edge_key;
    if toggle_edge && !is_v4_asm {
        puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");
    }
    if edge_sel<0 {
        if prev_plane_id {puppy_planes_clear_selection(project);}
        let ske=puppy_part_sketch_pick_edge_ids(project,x,y);
        if ske {puppy_design_sync_sketch_entity(project,load64(ske),load64(ske+8));}
        return puppy_title(project,puppy_edge_title("Sketch"));
    }
    if edge_sel>0 {
        if prev_plane_id {puppy_planes_clear_selection(project);}
        let parts=j_parse(puppy_catalog+24);let entry=puppy_catalog_entry_at(parts,edge_sel-1);
        if !entry {puppy_face_clear();return puppy_title(project,"Occurrence unavailable");}
        puppy_pick_id=puppy_snapshot(j_string(entry,"id"));
        if hit && m_eq(load64(load64(hit+16)),j_string(entry,"id")) {
            puppy_set_hinge(project,hit,parts);
            if !puppy_hinge {puppy_asm_drag_arm(project,ray,hit,entry,toggle_edge);}
        }
        if toggle_edge && !puppy_asm_drag_id && !puppy_hinge {puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");}
        puppy_design_sync_3d_pick(project,ray,entry);
        return puppy_title(project,puppy_edge_title(j_string(entry,"name")));
    }
    if !element && !hit {
        if cad_project_part(project) && puppy_planes_pickable() {
            let hit_code=puppy_planes_pick_ray(project,x,y);
            if hit_code {
                let node=pc_first(pc_nodes(cad_project_part(project)));
                while node && !(m_eq(j_string(node,"type"),"referencePlane") && m_eq(j_string(node,"plane"),hit_code)) {
                    node=load64(node+24);
                }
                if node {
                    if prev_plane_id && m_eq(prev_plane_id,j_string(node,"id")) {
                        puppy_planes_clear_selection(project);
                        return puppy_title(project,"Selection cleared");
                    }
                    puppy_planes_select_node(project,node);
                    return puppy_title(project,m_cat("Selected ",puppy_design_name(node,hit_code)));
                }
            }
        }
        if prev_plane_id {
            puppy_planes_clear_selection(project);
            return puppy_title(project,"Selection cleared");
        }
        puppy_design_clear_selection();
        return puppy_title_status(cg_error);
    }
    if prev_plane_id {puppy_planes_clear_selection(project);}
    let picked=hit;if element {picked=element;}
    let body=load64(picked+16);
    let parts=j_parse(puppy_catalog+24);let entry=pc_find(parts,load64(body));
    if !entry {puppy_face_clear();return puppy_title(project,"Occurrence unavailable");}
    puppy_pick_id=puppy_snapshot(j_string(entry,"id"));
    let toggle_face=0;
    if element {
        puppy_first=j_integer(entry,"first");puppy_last=puppy_first+j_integer(entry,"count");
        let frame=puppy_element_frame_cached(project,element,0);if frame && puppy_mate_mark(element,0) {puppy_mate_selection_frame=puppy_snapshot(j_encode(frame));}
    }else {
        if !puppy_face_select(project,ray,hit) {
            puppy_first=j_integer(entry,"first");puppy_last=puppy_first+j_integer(entry,"count");
        }else if can_toggle && prev_face_key && puppy_sel_face_key==prev_face_key {
            toggle_face=1;
            if !is_v4_asm {puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");}
        }
    }
    let drag_hit=picked;
    if hit && load64(hit+16) && body && m_eq(load64(load64(hit+16)),load64(body)) {drag_hit=hit;}
    if drag_hit {
        puppy_set_hinge(project,drag_hit,parts);
        if !puppy_hinge {puppy_asm_drag_arm(project,ray,drag_hit,entry,toggle_face);}
    }
    if toggle_face && !puppy_asm_drag_id && !puppy_hinge {puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");}
    puppy_design_sync_3d_pick(project,ray,entry);
    let label=m_cat("Selected ",load64(body+8));if element {label=m_cat(label,m_cat("   |   ",load64(element+24)));}
    else if puppy_face_fill_count {label=m_cat(label,"   |   Face");}
    return puppy_title(project,label);
}
fn puppy_arc_error(ray,direction,angle) {
    let c=cg_cos((angle-puppy_home)/1000);let s=cg_sin((angle-puppy_home)/1000);let k=0;
    let offset=m_take(24);
    while k<24 {
        let p=load64(puppy_arc+k)+(c*load64(puppy_arc+24+k)+s*load64(puppy_arc+48+k))/1000000;
        store64(offset+k,(p-load64(load64(ray)+k))/1000);k=k+8;
    }
    let depth=cg_dot(offset,direction);if depth<0 {return 0x7fffffffffffffff;}
    let error=0;k=0;while k<24 {
        let miss=load64(offset+k)-depth*load64(direction+k)/1000000000;
        error=error+miss*miss;k=k+8;
    }
    return error;
}
fn puppy_apply_angle(project,angle) {
    if cad_project_is_studio(project) {return cad_studio_set_property(project,puppy_selected,angle);}
    return puppy_couplings_eval_drag(project,puppy_hinge+24,angle);
}
fn puppy_drag_hinge(x,y) {
    let ray=puppy_ray(x,y);if !ray {return 1;}
    let direction=cg_normal(load64(ray+8));let best=puppy_angle;
    let error=puppy_arc_error(ray,direction,best);let step=4000000;
    // Follow the nearest local branch of the projected circle, including
    // edge-on views. Refine below a tenth of a degree at the end.
    while step>=10000 {
        let before=best;let i=-1;
        while i<=1 {
            let trial=puppy_limit(before+i*step,puppy_low,puppy_high);
            if i && trial!=before {
                let score=puppy_arc_error(ray,direction,trial);
                if score<error {error=score;best=trial;}
            }
            i=i+2;
        }
        if best==before {step=step/4;}
    }
    if best==puppy_angle {return 1;}
    if puppy_draw_ranges {
        let chosen=puppy_cables_drag_hinge_step(puppy_project_ro(),puppy_arc,puppy_arc+72,puppy_angle,best,puppy_home);
        puppy_angle=chosen;
        return puppy_title_status(puppy_cables_append_status(m_cat("Dragging hinge  ",m_cat(puppy_display_number(chosen)," deg"))));
    }
    if puppy_cdrag_active {
        let mate_id=puppy_hinge+24;
        let chosen=best;
        let mini=puppy_cdrag_eval_mini(mate_id,chosen);
        if !mini {
            let lo=puppy_angle;let hi=best;let best_mini=0;let step_i=0;
            while step_i<8 {
                let mid=lo+(hi-lo)/2;
                let cand=puppy_cdrag_eval_mini(mate_id,mid);
                if cand {best_mini=cand;chosen=mid;lo=mid;}
                else {hi=mid;}
                step_i=step_i+1;
            }
            mini=best_mini;
            if !mini || chosen==puppy_angle {return 1;}
        }
        let poses=m_take(puppy_cdrag_pcount*96);
        let pose_ok=puppy_cdrag_compute_poses(mini,poses,1);
        let pose_buf_ptr=m_take(8);store64(pose_buf_ptr,0);
        let pose_n_ptr=m_take(8);store64(pose_n_ptr,0);
        let frame_obs_ptr=m_take(8);store64(frame_obs_ptr,0);
        let need_recompute=0;
        if pose_ok && puppy_cables_count {
            let blocker=m_take(8);
            let ex_want=puppy_cdrag_cables_excess_poses(poses,blocker,pose_buf_ptr,pose_n_ptr,frame_obs_ptr);
            if ex_want>0 {
                let mini_cur=puppy_cdrag_eval_mini(mate_id,puppy_angle);
                let ex_cur=0;if mini_cur {ex_cur=puppy_cdrag_cables_excess(mini_cur,0);}
                let lim=0;if ex_cur>lim {lim=ex_cur;}
                if ex_want>lim {
                    let lo=puppy_angle;let hi=chosen;let best_mini=mini_cur;let step_i=0;
                    let b_tmp=m_take(8);
                    while step_i<8 {
                        let mid=lo+(hi-lo)/2;
                        let cand=puppy_cdrag_eval_mini(mate_id,mid);
                        if cand && puppy_cdrag_cables_excess(cand,b_tmp)<=lim {best_mini=cand;chosen=mid;lo=mid;}
                        else {hi=mid;if load64(b_tmp) {store64(blocker,load64(b_tmp));}}
                        step_i=step_i+1;
                    }
                    if best_mini {mini=best_mini;}
                    chosen=lo;
                    need_recompute=1;
                    puppy_cables_set_clamp(load64(blocker));
                }else {puppy_cables_clear_clamp();}
            }else {puppy_cables_clear_clamp();}
        }
        let gpu_ok=0;
        if pose_ok {
            if need_recompute {gpu_ok=puppy_cdrag_update_gpu(mini);}
            else {gpu_ok=puppy_cdrag_apply_gpu_with_poses(mini,poses,load64(pose_buf_ptr),load64(pose_n_ptr),load64(frame_obs_ptr));}
        }
        if gpu_ok {
            if puppy_face_fill_count || puppy_face_edge_count {
                puppy_face_clear();
                if puppy_pick_id && puppy_catalog {
                    let pe=pc_find(j_parse(puppy_catalog+24),puppy_pick_id+24);
                    if pe {puppy_first=j_integer(pe,"first");puppy_last=puppy_first+j_integer(pe,"count");}
                }
            }
            puppy_angle=chosen;
            return puppy_title_status(puppy_cables_append_status(m_cat("Dragging hinge  ",m_cat(puppy_display_number(chosen)," deg"))));
        }
        puppy_cdrag_clear();
    }
    let original=cad_project_open(puppy_history+24);
    let chosen=best;
    let edit=puppy_apply_angle(original,chosen);
    if !edit && !cad_project_is_studio(original) {
        let lo=puppy_angle;let hi=best;let best_edit=0;let step_i=0;
        while step_i<5 {
            let mid=lo+(hi-lo)/2;
            let cand=puppy_apply_angle(original,mid);
            if cand {best_edit=cand;chosen=mid;lo=mid;}
            else {hi=mid;}
            step_i=step_i+1;
        }
        edit=best_edit;
        if !edit || chosen==puppy_angle {return 1;}
    }
    if !edit {return puppy_title(original,cg_error);}
    let mesh=cad_project_mesh(edit);
    if !mesh || j_get(mesh,"error") || !puppy_upload(edit,mesh) {return puppy_title(original,cg_error);}
    puppy_angle=chosen;
    return puppy_title_status(puppy_cables_append_status(m_cat("Dragging hinge  ",m_cat(puppy_display_number(chosen)," deg"))));
}
fn puppy_view_move(x,y) {
    if puppy_button==1 && !puppy_pcb3d_active() {
        if !puppy_moved && cg_abs(x-puppy_start_x)+cg_abs(y-puppy_start_y)<4 {return 1;}
        puppy_moved=1;puppy_prev_x=x;puppy_prev_y=y;
        if puppy_planes_drag_active {return puppy_planes_drag_move(x,y);}
        if puppy_hinge {return puppy_drag_hinge(x,y);}
        if puppy_asm_drag_id {return puppy_drag_assembly(x,y);}
        return 1;
    }
    let window=load64(puppy_device);let h=gui_height(window);let w=gui_width(window);if !h || !w {return 1;}
    render_orbit_move(puppy_orbit,puppy_view,x,y,w,h);
    if render_orbit_moved(puppy_orbit) {puppy_moved=1;puppy_prev_x=x;puppy_prev_y=y;}
    return 1;
}
fn puppy_open_context_menu(x,y,pick) {
    let project=puppy_project_ro();
    if !cad_project_is_studio(project) {
        let active_item=cad_project_item(project);
        let is_v4_asm=active_item && m_eq(j_string(active_item,"type"),"assembly");
        if is_v4_asm && !puppy_empty {
            if pick {
                let ray=puppy_ray(x,y);
                if ray {
                    let parts=0;if puppy_catalog {parts=j_parse(puppy_catalog+24);}
                    let hit=puppy_surface_pick_hit(project,ray,parts);
                    cg_error=0;
                    if hit && parts {
                        let entry=pc_find(parts,load64(load64(hit+16)));
                        if entry {
                            puppy_select_entry(entry);
                            if puppy_sel_face_point {m_copy(puppy_sel_face_point,load64(hit),24);}
                            if puppy_sel_face_normal {m_copy(puppy_sel_face_normal,load64(hit+8),24);puppy_sel_face_normal_valid=1;}
                            let row=puppy_vmenu_find_instance_row(project,j_string(entry,"id"),0);
                            if row {
                                puppy_design_select(load64(row+8));
                                if puppy_props_open {puppy_props_sync_row(project,row);}
                            }
                            return puppy_vmenu_open_at(6,x,y);
                        }
                    }
                }
            }
            if !pick && puppy_pick_id {return puppy_vmenu_open_at(6,x,y);}
        }
        if pick && (!puppy_empty || puppy_part_sketch_available()) {
            if puppy_vertex_select(x,y) {
                let ray=puppy_ray(x,y);
                let picked_entry=0;
                if ray && !puppy_empty {
                    let parts=0;if puppy_catalog {parts=j_parse(puppy_catalog+24);}
                    let hit=puppy_surface_pick_hit(project,ray,parts);
                    if hit && parts {
                        picked_entry=pc_find(parts,load64(load64(hit+16)));
                        if picked_entry {
                            if puppy_pick_id {puppy_drop(puppy_pick_id);}
                            puppy_pick_id=puppy_snapshot(j_string(picked_entry,"id"));
                        }
                    }
                    cg_error=0;
                }
                if picked_entry {puppy_design_sync_3d_pick(project,ray,picked_entry);}
                else {
                    let skv=puppy_part_sketch_pick_vert_ids(project,puppy_sel_vx,puppy_sel_vy,puppy_sel_vz);
                    if skv {puppy_design_sync_sketch_entity(project,load64(skv),load64(skv+8));}
                }
                return puppy_vmenu_open_at(1,x,y);
            }
            let ray=puppy_ray(x,y);
            if ray {
                let edge_sel=puppy_edge_select(project,x,y,ray);
                let edge_entry=0;
                if edge_sel>0 {
                    edge_entry=puppy_catalog_entry_at(j_parse(puppy_catalog+24),edge_sel-1);
                    if edge_entry {
                        if puppy_pick_id {puppy_drop(puppy_pick_id);}
                        puppy_pick_id=puppy_snapshot(j_string(edge_entry,"id"));
                    }
                }
                cg_error=0;
                if edge_sel<0 {
                    let ske=puppy_part_sketch_pick_edge_ids(project,x,y);
                    if ske {puppy_design_sync_sketch_entity(project,load64(ske),load64(ske+8));}
                    return puppy_vmenu_open_at(2,x,y);
                }
                if edge_sel {
                    if edge_entry {puppy_design_sync_3d_pick(project,ray,edge_entry);}
                    return puppy_vmenu_open_at(2,x,y);
                }
                if !puppy_empty && !is_v4_asm {
                    let parts=0;if puppy_catalog {parts=j_parse(puppy_catalog+24);}
                    let hit=puppy_surface_pick_hit(project,ray,parts);
                    cg_error=0;
                    if hit && parts {
                        let body=load64(hit+16);
                        let entry=pc_find(parts,load64(body));
                        if entry {
                            if puppy_pick_id {puppy_drop(puppy_pick_id);}
                            puppy_pick_id=puppy_snapshot(j_string(entry,"id"));
                            puppy_face_select(project,ray,hit);
                            puppy_design_sync_3d_pick(project,ray,entry);
                        }
                        return puppy_vmenu_open_at(3,x,y);
                    }
                }
            }
        }
        if puppy_selected_vertex {return puppy_vmenu_open_at(1,x,y);}
        if puppy_face_tube_count {return puppy_vmenu_open_at(2,x,y);}
        if puppy_face_fill_count {return puppy_vmenu_open_at(3,x,y);}
        if is_v4_asm && puppy_pick_id {return puppy_vmenu_open_at(6,x,y);}
        return 0;
    }
    if puppy_selected_vertex {return puppy_vmenu_open_at(1,x,y);}
    let window=load64(puppy_device);let h=gui_height(window);let w=gui_width(window);
    if h<196 || w<104 {return 0;}
    let parts=j_parse(puppy_catalog+24);let entry=0;
    if pick {
        let ray=puppy_ray(x,y);
        if ray {
            let hit=puppy_surface_pick_hit(project,ray,parts);
            if hit {entry=pc_find(parts,load64(load64(hit+16)));}
        }
    }
    if !entry && puppy_pick_id {entry=pc_find(parts,puppy_pick_id+24);}
    if !entry && puppy_definition {
        let copies=puppy_part_copies(parts);
        if cg_count(copies)==1 {entry=cg_at(copies,0);}
    }
    let assembly=j_get(project,"assembly");puppy_menu_first=2;puppy_menu_rows=1;let label="Fit view";
    if entry && assembly && j_get(entry,"part") {
        puppy_select_entry(entry);puppy_menu_first=0;puppy_menu_rows=2;label="Fix ";
        if j_get(j_get(assembly,"fixed_instances"),puppy_pick_id+24) {puppy_menu_first=1;label="Unfix ";}
        label=m_cat(label,j_string(entry,"name"));
    }
    puppy_menu_selected=0;puppy_tree_dirty=1;puppy_views_open=0;puppy_search_focus(0);
    puppy_menu_x=puppy_limit(x,0,w-96);puppy_menu_y=puppy_limit(y,76,h-24*puppy_menu_rows);
    return puppy_title(project,label);
}
fn puppy_view_end(commit) {
    render_orbit_end(puppy_orbit);
    if puppy_pcb3d_active() {puppy_button=0;puppy_forget_click();return 1;}
    let menu=commit && puppy_button==3 && !puppy_moved;
    let click=commit && puppy_button==1 && !puppy_moved && puppy_pick_id && puppy_body_count>1 && !puppy_isolated;
    let was_moved=puppy_moved;
    puppy_button=0;
    if !click {puppy_forget_click();}
    if menu {puppy_asm_drag_clear();return puppy_open_context_menu(puppy_start_x,puppy_start_y,1);}
    if puppy_planes_drag_active {return puppy_planes_drag_end(commit,was_moved);}
    if puppy_asm_drag_id {
        puppy_cables_clear_clamp();
        let project=puppy_project_ro();
        let id=m_slice(puppy_asm_drag_id+24,m_len(puppy_asm_drag_id+24));
        let name="occurrence";if puppy_asm_drag_name {name=m_slice(puppy_asm_drag_name+24,m_len(puppy_asm_drag_name+24));}
        let dx=puppy_asm_drag_dx;let dy=puppy_asm_drag_dy;let dz=puppy_asm_drag_dz;
        let nx=puppy_asm_drag_base_tx+dx;let ny=puppy_asm_drag_base_ty+dy;let nz=puppy_asm_drag_base_tz+dz;
        let toggle=puppy_asm_drag_toggle;let first=puppy_asm_drag_first;let count=puppy_asm_drag_count;
        if commit && was_moved && (dx || dy || dz) {
            let fast_asm_done=0;
            if !cad_project_is_studio(project) && puppy_can_commit_assembly(project) {
                let orig_item=cad_project_item(project);
                if orig_item && m_eq(j_string(orig_item,"type"),"assembly") {
                    let new_data=j_parse(j_encode(j_get(orig_item,"data")));
                    if new_data {
                        let ids=0;
                        if puppy_asm_drag_group_ids {ids=pc_first(j_parse(puppy_asm_drag_group_ids+24));}
                        if !ids {
                            let one=j_array();j_add(one,0,j_new(2,id));ids=pc_first(one);
                        }
                        while ids {
                            let gid=j_value(ids);
                            let inst=pc_find(j_get(new_data,"instances"),gid);
                            if inst {
                                let tr=j_get(inst,"transform");if !tr {tr=j_object();j_add(inst,"transform",tr);}
                                let tv=j_get(tr,"translation");if !tv {tv=pc_pose_json(0,0,0);j_add(tr,"translation",tv);}
                                let gx=puppy_limit(pc_pose_number(j_get(tv,"x"))+dx,-5000000000,5000000000);
                                let gy=puppy_limit(pc_pose_number(j_get(tv,"y"))+dy,-5000000000,5000000000);
                                let gz=puppy_limit(pc_pose_number(j_get(tv,"z"))+dz,-5000000000,5000000000);
                                cg_j_set(tv,"x",cg_json_number(gx));
                                cg_j_set(tv,"y",cg_json_number(gy));
                                cg_j_set(tv,"z",cg_json_number(gz));
                            }
                            ids=load64(ids+24);
                        }
                        if pc_record_poses(new_data) {
                            let new_poses=pc_assembly_poses(new_data);
                            if new_poses && !cg_error && puppy_upload_rigid_commit_data(project,new_data,new_poses) {
                                let nd_text=j_encode(new_data);
                                if puppy_commit_assembly_data(nd_text) {
                                    let cur_doc=puppy_project_ro();
                                    puppy_cables_upload(cur_doc);
                                    puppy_asm_drag_clear();
                                    if puppy_pick_id {puppy_drop(puppy_pick_id);}
                                    puppy_pick_id=puppy_snapshot(id);
                                    puppy_first=first;puppy_last=first+count;
                                    puppy_tree_dirty=1;puppy_toolbar_dirty=1;
                                    puppy_title(cur_doc,m_cat("Moved ",name));
                                    fast_asm_done=1;
                                }
                            }
                        }
                        cg_error=0;
                    }
                }
            }
            if fast_asm_done {return 1;}
            let edit=j_parse(j_encode(project));
            let data=j_get(cad_project_item(edit),"data");
            let ok=pc_record_poses(data);
            if ok {
                let ids=0;
                if puppy_asm_drag_group_ids {ids=pc_first(j_parse(puppy_asm_drag_group_ids+24));}
                if !ids {
                    let one=j_array();j_add(one,0,j_new(2,id));ids=pc_first(one);
                }
                while ids {
                    let gid=j_value(ids);
                    let inst=pc_find(j_get(data,"instances"),gid);
                    if inst {
                        let tr=j_get(inst,"transform");if !tr {tr=j_object();j_add(inst,"transform",tr);}
                        let tv=j_get(tr,"translation");if !tv {tv=pc_pose_json(0,0,0);j_add(tr,"translation",tv);}
                        let gx=puppy_limit(pc_pose_number(j_get(tv,"x"))+dx,-5000000000,5000000000);
                        let gy=puppy_limit(pc_pose_number(j_get(tv,"y"))+dy,-5000000000,5000000000);
                        let gz=puppy_limit(pc_pose_number(j_get(tv,"z"))+dz,-5000000000,5000000000);
                        cg_j_set(tv,"x",cg_json_number(gx));
                        cg_j_set(tv,"y",cg_json_number(gy));
                        cg_j_set(tv,"z",cg_json_number(gz));
                    }
                    ids=load64(ids+24);
                }
                edit=pc_apply_assembly(edit,data);
                ok=edit && (puppy_upload_rigid_commit(project,edit) || puppy_upload(edit,cad_project_mesh(edit)));
            }
            puppy_asm_drag_clear();
            if ok {
                puppy_push(edit);
                if puppy_pick_id {puppy_drop(puppy_pick_id);}
                puppy_pick_id=puppy_snapshot(id);
                puppy_first=first;puppy_last=first+count;
                puppy_tree_dirty=1;puppy_toolbar_dirty=1;
                return puppy_title(edit,m_cat("Moved ",name));
            }
            return puppy_title(project,"Drag cancelled");
        }
        puppy_asm_drag_clear();
        if !commit && was_moved {puppy_cables_upload(project);return puppy_title(project,"Drag cancelled");}
        if commit && !was_moved && toggle {puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");}
        if click {return puppy_occurrence_click();}
        return was_moved!=0;
    }
    if !puppy_hinge {
        if click {return puppy_occurrence_click();}return was_moved!=0;
    }
    let changed=(puppy_angle!=puppy_home) || (was_moved!=0);
    let used_cdrag=puppy_cdrag_active;
    puppy_cdrag_clear();
    puppy_cables_clear_clamp();
    if puppy_angle!=puppy_home {
        let project=puppy_project_ro();
        let fast_done=0;
        if commit && (puppy_draw_ranges || used_cdrag) && !cad_project_is_studio(project) && puppy_can_commit_assembly(project) {
            let orig_item=cad_project_item(project);
            if orig_item && m_eq(j_string(orig_item,"type"),"assembly") {
                let new_data=puppy_couplings_eval_data_clone(j_get(orig_item,"data"),puppy_hinge+24,puppy_angle);
                if new_data {
                    let new_poses=pc_assembly_poses(new_data);
                    if new_poses && !cg_error && puppy_upload_rigid_commit_data(project,new_data,new_poses) {
                        let nd_text=j_encode(new_data);
                        if puppy_commit_assembly_data(nd_text) {
                            let cur_doc=puppy_project_ro();
                            puppy_cables_upload(cur_doc);
                            puppy_title(cur_doc,"Hinge moved");
                            fast_done=1;
                        }
                    }
                    cg_error=0;
                }
            }
        }
        if !fast_done {
            let edit=0;if commit {edit=puppy_apply_angle(project,puppy_angle);}
            let ok=0;
            if edit {
                if (puppy_draw_ranges || used_cdrag) && !cad_project_is_studio(edit) {
                    ok=puppy_upload_rigid_commit(project,edit);
                }
                if !ok {
                    let mesh=cad_project_mesh(edit);
                    if mesh && !j_get(mesh,"error") {ok=puppy_upload(edit,mesh);}
                }
            }
            if ok {puppy_push(edit);puppy_title(edit,"Hinge moved");}
            else {if !puppy_draw_ranges && !used_cdrag {puppy_upload(project,cad_project_mesh(project));} else {puppy_cables_upload(project);} puppy_title(project,"Drag cancelled");}
        }
    }
    if puppy_draw_ranges {syscall(11,puppy_draw_ranges,puppy_range_bytes,0,0,0,0);puppy_draw_ranges=0;}
    puppy_drop(puppy_hinge);puppy_hinge=0;
    if click {return puppy_occurrence_click() || changed;}return changed;
}
