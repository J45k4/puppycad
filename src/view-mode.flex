import "view-controls.flex";

global puppy_product_view=0;
global puppy_product_startup=0;
global puppy_product_state=0;
global puppy_product_camera=0;
global puppy_product_preset=0;
global puppy_product_home=0;
global puppy_product_hover=0;
global puppy_product_hot=0;
global puppy_product_page=0;
global puppy_product_hover_pending=0;
global puppy_product_prev_status=0;

fn puppy_product_entry_x(w) {
    if w<856 {return w-410;}
    return w-458;
}

fn puppy_product_available(project) {
    return project && !puppy_empty && !cad_project_is_studio(project)
        && m_eq(j_string(cad_project_item(project),"type"),"assembly")
        && !puppy_reader_report && !puppy_draft && !puppy_sketch && !puppy_isolated
        && !puppy_mating && !puppy_props_open && !puppy_motion_open && !puppy_mrc_open
        && !puppy_bom_open && !puppy_netlist_open && !puppy_pcb_open && !puppy_sch_open
        && !puppy_sheet_scene && !puppy_sec3d_active && !puppy_history_rows && !puppy_step_input
        && !puppy_design_drag_active && !puppy_panel_resize_mode && !puppy_button;
}

fn puppy_product_clear_hover() {
    puppy_product_hover_pending=0;puppy_product_hover=0;puppy_product_hot=0;puppy_toolbar_dirty=1;
    return 1;
}
fn puppy_product_enter() {
    let project=puppy_project_ro();
    if puppy_product_view {return 1;}
    if !puppy_product_available(project) {return puppy_title(project,"Open a full assembly to use View mode");}
    puppy_clear_pick();puppy_hover_clear();puppy_tmenu_close();puppy_menu_rows=0;
    puppy_toolbar_hover_id=0;puppy_product_selected=0;puppy_product_page=0;
    let data=j_get(cad_project_item(project),"data");
    let saved=m_state();m_fresh();cg_begin();
    if puppy_status {puppy_product_prev_status=m_slice(puppy_status+24,m_len(puppy_status+24));}
    puppy_product_camera=m_take(render_orbit_state_bytes());
    if j_get(data,"vehicleDynamics") {
        veh_saved_camera=m_take(render_orbit_state_bytes());veh_whole_camera=m_take(render_orbit_state_bytes());
    }
    render_orbit_save(puppy_orbit,puppy_product_camera);
    if puppy_catalog {puppy_product_catalog=j_parse(puppy_catalog+24);}
    puppy_views_open=1;let views=puppy_named_views();puppy_views_open=0;
    puppy_product_preset=ca_find(views,j_string(data,"controlView"));
    puppy_product_home=ca_find(views,j_string(data,"viewHome"));
    if !puppy_product_build(project,data) {
        puppy_product_error=puppy_snapshot(cg_error);cg_error=0;
    }
    if cg_count(puppy_product_controls) && puppy_hover_part_count>0 {
        puppy_product_inverse=m_take(puppy_hover_part_count*104);
        gui__zero(puppy_product_inverse,puppy_hover_part_count*104);
    }
    puppy_product_view=1;
    puppy_product_state=m_state();m_restore(saved);
    if cg_count(puppy_product_controls) && !puppy_product_error && !puppy_motion_fast_ensure(project) {
        puppy_product_error=puppy_snapshot("Motion preview unavailable");
    }
    if puppy_motion_fast_valid {
        saved=m_state();m_restore(puppy_product_state);
        puppy_product_poses=m_take(puppy_motion_fast_n*96);
        puppy_product_state=m_state();m_restore(saved);
    }
    if puppy_product_home {puppy_named_view(puppy_product_home);}
    return puppy_title(project,"View mode");
}

fn puppy_product_leave() {
    if !puppy_product_view {return 1;}
    if veh_view {veh_view_leave();}
    veh_saved_camera=0;veh_whole_camera=0;veh_focus=0;
    if puppy_button {puppy_view_end(0);}
    puppy_product_stop();puppy_product_clear_hover();puppy_views_open=0;
    let project=puppy_project_ro();
    if puppy_motion_fast_valid {puppy_motion_restore_preview(project);}
    render_orbit_load(puppy_orbit,puppy_product_camera);
    if puppy_product_error {puppy_drop(puppy_product_error);puppy_product_error=0;}
    puppy_title(project,puppy_product_prev_status);puppy_product_prev_status=0;
    puppy_product_poses=0;puppy_product_posed=0;
    puppy_product_view=0;puppy_product_inverse=0;puppy_product_controls=0;puppy_product_inputs=0;
    puppy_product_catalog=0;puppy_product_preset=0;puppy_product_home=0;puppy_product_camera=0;puppy_product_last_input=0;
    m_free_state(puppy_product_state);puppy_product_state=0;
    return 1;
}

fn puppy_product_reset() {
    puppy_product_stop();puppy_product_clear_hover();puppy_product_last_input=0;puppy_product_posed=0;
    let i=0;
    while i<cg_count(puppy_product_controls) {
        let rec=cg_at(puppy_product_controls,i);
        store64(rec+48,load64(rec+16));store64(rec+56,1);
        if load64(rec+48)==load64(rec+32) {store64(rec+56,-1);}
        i=i+1;
    }
    if puppy_motion_fast_valid {
        let project=puppy_project_ro();
        if puppy_product_error {puppy_drop(puppy_product_error);puppy_product_error=0;}
        if puppy_product_inverse {gui__zero(puppy_product_inverse,puppy_hover_part_count*104);}
        // Keep the baseline and the per-occurrence dirty flags. On the next
        // motion frame, previously moved ranges must be restored in the CPU buffer.
        if !puppy_motion_rewind(project) {puppy_product_error=puppy_snapshot("Could not reset the preview");}
    }
    return 1;
}

fn puppy_product_anchor_delta(id) {
    if !puppy_product_posed || !m_len(id) {return 0;}
    let base=puppy_asm_poses_ro(puppy_project_ro());let i=0;
    while i<cg_count(base) && i<puppy_motion_fast_n {
        if m_eq(load64(cg_at(base,i)),id) {
            let inst=puppy_motion_fast_insts+i*160;
            if !load64(inst+128) {return 0;}
            return ca_product(puppy_product_poses+i*96,inst+32);
        }
        i=i+1;
    }
    return 0;
}

fn puppy_product_pick(x,y) {
    if y<76 || puppy_views_open || !cg_count(puppy_product_inputs) {return 0;}
    let hit=puppy_fast_surface_hit(puppy_ray(x,y),puppy_product_catalog);
    if !hit {return 0;}
    let trigger=ca_find(puppy_product_inputs,load64(load64(hit+16)));
    if trigger && load64(trigger+16) {return load64(trigger+16);}
    return trigger;
}

// Only ray-test the last pointer sample of a frame. A stationary pointer
// also needs a fresh hit once a door stops moving underneath it.
fn puppy_product_refresh_hover() {
    if veh_view || !puppy_product_view || !puppy_product_hover_pending || puppy_button {return 0;}
    puppy_product_hover_pending=0;
    let mark=m_mark();cg_begin();
    let hot=puppy_product_pick(puppy_pointer_x,puppy_pointer_y);
    m_reset(mark);
    if hot==puppy_product_hot {return 0;}
    puppy_product_clear_hover();puppy_product_hot=hot;
    if hot {puppy_product_hover=pc_find(puppy_product_catalog,load64(hot));}
    return 1;
}

fn puppy_product_label(rec,dir) {
    let spec=load64(rec);
    if dir<0 {
        if m_len(j_string(spec,"minLabel")) {return j_string(spec,"minLabel");}
        if j_get(load64(rec+8),"electricDrive") {return "Lower";}
        return "Min";
    }
    if m_len(j_string(spec,"maxLabel")) {return j_string(spec,"maxLabel");}
    if j_get(load64(rec+8),"electricDrive") {return "Raise";}
    return "Max";
}
fn puppy_product_hint(text,brief,space) {
    if puppy_toolbar_text_width(text)<=space {return text;}
    if puppy_toolbar_text_width(brief)<=space {return brief;}
    return "";
}
fn puppy_product_name(rec) {
    let name=j_string(load64(rec),"shortName");
    if m_len(name) {return name;}
    return j_string(load64(rec),"name");
}
fn puppy_product_message(space) {
    if puppy_product_error {return puppy_product_hint(puppy_product_error+24,"Blocked",space);}
    let rec=puppy_product_current();
    if puppy_product_hot {rec=cg_at(puppy_product_controls,load64(puppy_product_hot+8));}
    if rec && load64(rec+64) {return puppy_product_hint(m_cat("Blocked  /  ",load64(rec+64)),"Blocked",space);}
    if puppy_product_hot {
        let action=puppy_product_label(rec,load64(rec+56));
        if puppy_product_play && rec==puppy_product_current() {action="Stop";}
        let message=m_cat(j_string(load64(rec),"name"),m_cat("    /    ",m_cat(action,"    ·    Hold to jog")));
        return puppy_product_hint(message,puppy_product_name(rec),space);
    }
    if puppy_product_play {
        return puppy_product_hint(m_cat(j_string(load64(rec),"name"),"    ·    Click again or press Space to stop"),"Space to stop",space);
    }
    if rec {
        let text="Click a switch or handle";
        if space>390 {text="Click a switch or handle    ·    Hold to jog    ·    Drag to orbit";}
        return puppy_product_hint(text,"Tap a control",space);
    }
    return puppy_product_hint(j_string(cad_project_item(puppy_project_ro()),"name"),"",space);
}

// Draw and hit-test the same rectangles, including the paged layout on
// smaller windows. A null drawing surface means a pointer press.
fn puppy_product_button(rgb,w,x,y,left,top,width,label,active) {
    if !rgb {return active>=0 && x>=left && x<left+width && y>=top && y<top+26;}
    if active>0 {puppy_bar_rect(rgb,w,left,top,width,26,38,103,88);}
    else {puppy_bar_rect(rgb,w,left,top,width,26,45,64,69);}
    let tone=236;if active<0 {tone=150;}
    puppy_ui_tinted_text(rgb,w,76,left+9,top+18,label,left+width-4,puppy_toolbar_font,tone);
    return 0;
}
fn puppy_product_bar(rgb,w,x,y) {
    if veh_driving {return veh_drive_bar(rgb,w,x,y);}
    if veh_view {return veh_view_bar(rgb,w,x,y);}
    if rgb {
        puppy_bar_rect(rgb,w,0,0,w,76,27,40,44);
        puppy_bar_rect(rgb,w,12,10,3,20,115,214,177);
        puppy_bar_text(rgb,w,24,25,"View mode",w-150);
        puppy_bar_rect(rgb,w,0,75,w,1,73,96,95);
    }
    let right=w-52;
    if puppy_product_button(rgb,w,x,y,right-86,7,86,"Exit view",1) {return puppy_product_leave();}
    right=right-92;
    if puppy_product_home && w>=530 {
        if puppy_product_button(rgb,w,x,y,right-86,7,86,load64(puppy_product_home),0) {return puppy_named_view(puppy_product_home);}
        right=right-92;
    }else if w>=384 {
        if puppy_product_button(rgb,w,x,y,right-48,7,48,"Fit",0) {return puppy_fit();}
        right=right-54;
    }
    let count=cg_count(puppy_product_controls);
    if count && w>=316 {
        if puppy_product_button(rgb,w,x,y,right-64,7,64,"Reset",0) {return puppy_product_reset();}
        right=right-70;
    }
    if puppy_product_preset && w>=480 {
        if puppy_product_button(rgb,w,x,y,right-100,7,100,load64(puppy_product_preset),0) {
            return puppy_named_view(puppy_product_preset);
        }
        right=right-106;
    }
    if veh_saved_camera && veh_default(puppy_project_ro()) && right>232 {
        if puppy_product_button(rgb,w,x,y,right-110,7,110,"Suspension",1) {return veh_view_enter(puppy_project_ro());}
        right=right-116;
        if right>194 && veh_drive_available(puppy_project_ro()) {
            if puppy_product_button(rgb,w,x,y,right-68,7,68,"Drive",1) {return veh_drive_enter(puppy_project_ro());}
            right=right-74;
        }
    }
    if rgb && right>160 {puppy_bar_text(rgb,w,128,25,puppy_product_message(right-138),right-10);}
    if !count {
        if rgb {
            let help=puppy_product_hint("Drag to orbit    ·    Middle drag to pan    ·    Scroll to zoom    ·    Esc to return to the editor","Drag to orbit    ·    Scroll to zoom",w-26);
            puppy_bar_text(rgb,w,14,60,help,w-12);
        }
        return 1;
    }
    let rec=puppy_product_current();
    let pos=m_cat(puppy_motion_format_deg(load64(rec+48))," deg");
    if j_get(load64(rec+8),"electricDrive") {pos=m_cat(puppy_motion_format_mm(load64(rec+48))," mm");}
    let low=puppy_product_play<0;let high=puppy_product_play>0;let stop=0;
    if load64(rec+48)==load64(rec+24) {low=-1;}
    if load64(rec+48)==load64(rec+32) {high=-1;}
    if !puppy_product_play {stop=-1;}
    if load64(rec+64) || puppy_product_error {pos="Blocked";low=-1;high=-1;}
    if rgb && w>=500 {puppy_bar_text(rgb,w,w-306,60,pos,w-211);}
    if puppy_product_button(rgb,w,x,y,w-210,42,68,puppy_product_label(rec,-1),low) {
        return puppy_product_start(puppy_product_selected,-1,0);
    }
    if puppy_product_button(rgb,w,x,y,w-137,42,54,"Stop",stop) {return puppy_product_stop();}
    if puppy_product_button(rgb,w,x,y,w-78,42,66,puppy_product_label(rec,1),high) {
        return puppy_product_start(puppy_product_selected,1,0);
    }
    let room=w-330;
    if w<500 {room=w-228;}
    if w<400 {
        let name=puppy_product_name(rec);
        if count>1 {name=m_cat(name," ›");}
        if puppy_product_button(rgb,w,x,y,8,42,w-224,name,1) && count>1 {
            puppy_product_stop();puppy_product_selected=(puppy_product_selected+1)%count;
        }
        return 1;
    }
    let visible=puppy_limit(room/96,1,count);let left=12;
    if visible<count {
        visible=puppy_limit((room-68)/96,1,count);
        if puppy_product_button(rgb,w,x,y,left,42,28,"<",0) {
            puppy_product_stop();puppy_product_selected=(puppy_product_selected+count-1)%count;return 1;
        }
        if puppy_product_button(rgb,w,x,y,room-16,42,28,">",0) {
            puppy_product_stop();puppy_product_selected=(puppy_product_selected+1)%count;return 1;
        }
        left=left+34;room=room-68;
    }
    puppy_product_page=puppy_limit(puppy_product_page,puppy_product_selected-visible+1,puppy_product_selected);
    puppy_product_page=puppy_limit(puppy_product_page,0,count-visible);
    let stride=puppy_limit(room/visible,1,138);let i=0;
    while i<visible {
        let index=puppy_product_page+i;let row=cg_at(puppy_product_controls,index);
        let label=j_string(load64(row),"name");let selected=index==puppy_product_selected;
        if stride<136 {label=puppy_product_name(row);}
        if puppy_product_button(rgb,w,x,y,left,42,stride-5,label,selected) {
            if !selected {puppy_product_stop();puppy_product_selected=index;}
            return 1;
        }
        if rgb {
            if load64(row+64) {puppy_bar_rect(rgb,w,left,67,stride-5,2,225,129,100);}
            else {
                let progress=cg_abs(load64(row+48)-load64(row+16))*(stride-5)/(load64(row+32)-load64(row+24));
                puppy_bar_rect(rgb,w,left,67,progress,2,108,193,166);
            }
        }
        left=left+stride;i=i+1;
    }
    return 1;
}

fn puppy_product_event(event) {
    let kind=gui_event_kind(event);
    if veh_driving && veh_drive_keys_event(puppy_project_ro(),event) {return 1;}
    if veh_view && !puppy_button && puppy_motion_event(event) {return 1;}
    if kind==GUI_KEY_DOWN {
        let key=gui_event_code(event);
        if gui_event_modifiers(event)&0x3c3 {return 0;}
        if key==GUI_KEY_ESCAPE && veh_view {return veh_view_leave();}
        if key==GUI_KEY_ESCAPE || key==62 {return puppy_product_leave();}
        if key==22 && veh_saved_camera && !veh_view {return veh_view_enter(puppy_project_ro());}
        if key==7 && veh_saved_camera && !veh_view {return veh_drive_enter(puppy_project_ro());}
        if key==74 && veh_view {return veh_frame_model();}
        if key==44 {return puppy_product_stop();}
        if key==21 {return puppy_product_reset();}
        if key==74 && puppy_product_home {puppy_product_clear_hover();return puppy_named_view(puppy_product_home);}
        if key==18 || (key>=30 && key<=35) || key==39 || key==74 || key==GUI_KEY_UP_ARROW || key==GUI_KEY_DOWN_ARROW {
            puppy_product_clear_hover();return puppy_command(key,0);
        }
        return 0;
    }
    if kind==GUI_FOCUS && !gui_event_code(event) {
        if puppy_button {puppy_view_end(0);}
        if veh_view {puppy_motion_playing=0;puppy_motion_scrubbing=0;}
        puppy_product_stop();return puppy_product_clear_hover();
    }
    if kind==GUI_RESIZE || kind==GUI_EXPOSE {return 1;}
    if kind==GUI_WHEEL && !puppy_button {puppy_product_clear_hover();return puppy_zoom_wheel(gui_event_dy(event));}
    if kind!=GUI_MOUSE_MOVE && kind!=GUI_MOUSE_DOWN && kind!=GUI_MOUSE_UP {return 0;}
    let x=gui_event_x(event);let y=gui_event_y(event);let button=gui_event_button(event);
    puppy_pointer_x=x;puppy_pointer_y=y;
    if kind==GUI_MOUSE_MOVE {puppy_product_hover_pending=1;return 0;}
    if kind==GUI_MOUSE_UP {
        if button==1 && puppy_product_pressed {
            puppy_product_pressed=0;
            if gui_ticks()-puppy_product_started>=320 {return puppy_product_stop();}
            return 1;
        }
        if puppy_button {return puppy_view_end(0);}
        return 0;
    }
    if puppy_button {return 0;}
    puppy_product_clear_hover();
    if y<76 {
        puppy_views_open=0;
        if button==1 {return puppy_product_bar(0,gui_width(load64(puppy_device)),x,y);}
        return 0;
    }
    if button==1 {
        if puppy_cube_click(x,y) {return 1;}
        let hit=0;if !veh_view {hit=puppy_product_pick(x,y);}
        if hit {return puppy_product_start(load64(hit+8),0,load64(hit));}
    }
    if button==2 {return puppy_view_down(2,x,y);}
    return puppy_view_down(3,x,y);
}

fn puppy_product_status() {
    let out=j_object();let rows=j_array();let i=0;
    j_add(out,"running",j_new(5,puppy_product_play!=0 || (veh_view && puppy_motion_playing)));
    if veh_view {
        let clip=puppy_motion_active_clip(puppy_project_ro());
        if veh_driving {cg_j_text(out,"study","Slalom");}
        else {cg_j_text(out,"study",j_string(clip,"name"));cg_j_text(out,"linkView",veh_focus_name());}
        if veh_preview_scene {j_add(out,"vehicle",veh_sample(load64(veh_preview_scene+VH_SOLVER)));}
        if veh_preview_error {cg_j_text(out,"error",veh_preview_error+24);}
    }
    if puppy_product_error {cg_j_text(out,"error",puppy_product_error+24);}
    if puppy_product_hot {cg_j_text(out,"hoveredInputId",load64(puppy_product_hot));}
    if puppy_product_last_input {cg_j_text(out,"lastInputId",puppy_product_last_input);}
    while i<cg_count(puppy_product_controls) {
        let rec=cg_at(puppy_product_controls,i);let spec=load64(rec);let row=j_object();
        cg_j_text(row,"name",j_string(spec,"name"));cg_j_text(row,"mateId",j_string(spec,"mateId"));
        if puppy_product_selected==i {cg_j_text(out,"selected",j_string(spec,"mateId"));}
        let drive=j_get(load64(rec+8),"electricDrive");
        if load64(rec+64) {cg_j_text(row,"blocked",load64(rec+64));}
        else {
            if drive {
                cg_j_text(row,"motorId",j_string(drive,"motorId"));cg_j_text(row,"controlId",j_string(drive,"controlId"));
                j_add(row,"positionMm",cg_json_number(load64(rec+48)));
            }else {j_add(row,"angleDeg",cg_json_number(load64(rec+48)));}
            j_add(row,"min",cg_json_number(load64(rec+24)));j_add(row,"max",cg_json_number(load64(rec+32)));
        }
        j_add(rows,0,row);i=i+1;
    }
    // Report the actual solved occurrence origins, including rigid followers.
    // These are preview coordinates. Inspect and query still see the document.
    let moved=j_array();
    if puppy_product_posed {
        let base=puppy_asm_poses_ro(puppy_project_ro());i=0;
        while i<puppy_motion_fast_n {
            if load64(puppy_motion_fast_insts+i*160+128) {
                let pose=puppy_product_poses+i*96;let row=j_object();
                cg_j_text(row,"id",load64(cg_at(base,i)));
                j_add(row,"originMm",puppy_live_mm_vec(load64(pose+72),load64(pose+80),load64(pose+88)));
                j_add(moved,0,row);
            }
            i=i+1;
        }
    }
    j_add(out,"moved",moved);j_add(out,"controls",rows);return out;
}
