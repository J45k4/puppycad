import "slicer-render.flex";
import "slicer-panel.flex";

// This workspace owns an immutable source mesh, a replaceable plan, and a
// separate camera. None of its settings are editor history or document data.
global sl_startup=0;
global sl_active=0;
global sl_src_state=0;
global sl_plan_state=0;
global sl_job=0;
global sl_doc=0;
global sl_selected=0;
global sl_prev_status=0;
global sl_notice=0;
global sl_index=0;
global sl_playing=0;
global sl_scanning=0;
global sl_last_tick=0;
global sl_check_pid=0;
global sl_check_fd=0;
global sl_discard_check=0;
global sl_result=0;
global sl_drag=0;
global sl_hover=0;
global sl_scroll=0;
global sl_scroll_max=0;
global sl_choose=0;
global sl_offset=0;
global sl_hot_part=-1;

fn sl_available() {
    return !puppy_empty && !puppy_reader_report && !puppy_draft && !puppy_sketch && !puppy_isolated
        && !puppy_product_view && !puppy_mating && !puppy_props_open && !puppy_motion_open
        && !puppy_mrc_open && !puppy_bom_open && !puppy_netlist_open && !puppy_pcb_open
        && !puppy_sch_open && !puppy_sheet_scene && !puppy_sec3d_active && !puppy_history_rows
        && !puppy_step_input && !puppy_design_drag_active && !puppy_panel_resize_mode
        && !puppy_edge_kind && !puppy_loft_open && !puppy_button;
}

fn sl_note(text) {
    if sl_notice {puppy_drop(sl_notice);sl_notice=0;}
    if text {sl_notice=puppy_snapshot(text);}
    return 1;
}

fn sl_forget_check() {
    if sl_result {puppy_drop(sl_result);sl_result=0;}
    if sl_check_pid {sl_discard_check=1;}
    return 1;
}

fn sl_title() {
    let title=m_buffer();m_text(title,"Slicer  |  ");m_text(title,load64(load64(sl_job+32)+40));
    m_text(title,"  |  ");m_text(title,j_string(load64(sl_job+40),"name"));
    m_text(title,"  |  Layer ");m_text(title,m_int(sl_index));m_text(title," / ");m_text(title,m_int(load64(sl_job+48)));
    if sl_check_pid && !sl_discard_check {m_text(title,"  |  Checking in Creality Print");}
    if load64(load64(sl_job+104))==load64(sl_job+48) {m_text(title,"  |  All layers analyzed");}
    if sl_result {
        let report=j_parse(sl_result+24);
        if !j_value(j_get(report,"ok")) {m_text(title,"  |  Check failed");}
        else {m_text(title,"  |  Creality Print  ");m_text(title,j_string(report,"estimatedTime"));}
    }
    return puppy_title_status(m_data(title));
}

fn sl_clear_error(state) {
    let msg=cg_error;if !msg {msg="Could not slice this part";}
    let why=m_slice(msg,m_len(msg));
    m_free_state(state);cg_error=why;return 0;
}

fn sl_replan(src,settings,index) {
    let saved=m_state();m_fresh();
    let job=sl_plan(src,j_parse(j_encode(settings)));
    let ends=0;if job && load64(job+112) {ends=m_take((load64(job+48)+1)*8);}
    let state=m_state();m_restore(saved);
    if !job {return sl_clear_error(state);}
    if index>load64(job+48) {
        cg_fail(m_cat("Last layer is ",m_int(load64(job+48))));return sl_clear_error(state);
    }
    if !index {
        if sl_job && src==load64(sl_job+32) {
            index=sl_max(1,(sl_index*load64(job+48)+load64(sl_job+48)/2)/load64(sl_job+48));
        }else {index=load64(job+48);}
    }
    if sl_plan_state {m_free_state(sl_plan_state);}
    sl_plan_state=state;sl_job=job;sl_index=index;sl_support_ends=ends;
    sl_playing=0;sl_scanning=0;sl_mesh_dirty=1;sl_shown_layer=0;sl_note(0);sl_forget_check();
    return 1;
}

fn sl_load_part(wanted,settings,index) {
    cg_begin();
    let doc=cad_project_open(puppy_history+24);if !doc {return 0;}
    let evaluated=sl_evaluate(doc,wanted);if !evaluated {return 0;}
    let id=j_string(load64(evaluated+24),"id");
    let saved=m_state();m_fresh();
    let src=sl_source(evaluated);
    let state=m_state();m_restore(saved);
    if !src {return sl_clear_error(state);}
    if !sl_replan(src,settings,index) {m_free_state(state);return 0;}
    if sl_src_state {m_free_state(sl_src_state);}
    if sl_selected {puppy_drop(sl_selected);}
    sl_selected=puppy_snapshot(id);sl_src_state=state;
    sl_reset_view();sl_scroll=0;
    return 1;
}

fn sl_enter(wanted,settings,index) {
    if sl_active {return 1;}
    if !sl_available() {return cg_fail("Open a solid or an assembly and finish editing to slice");}
    if !sl_load_part(wanted,settings,index) {return 0;}
    if puppy_status {sl_prev_status=puppy_snapshot(puppy_status+24);}
    puppy_hover_clear();puppy_tmenu_close();puppy_vmenu_close();puppy_design_menu_close();puppy_search_focus(0);
    puppy_menu_rows=0;puppy_toolbar_hover_id=0;puppy_views_open=0;
    sl_active=1;sl_doc=puppy_doc_gen;sl_top=0;sl_show_risk=1;sl_hover=0;sl_choose=0;sl_offset=0;sl_settings_open=0;
    return sl_title();
}

fn sl_open_part(wanted) {
    cg_begin();
    if !sl_enter(wanted,sl_profile(0),0) {return puppy_title_status(cg_error);}
    return 1;
}

fn sl_row_id(row) {
    if row {
        if m_eq(load64(row+16),"instance") {return j_string(load64(row+24),"partId");}
        if m_eq(load64(row+16),"part") {return j_string(load64(row+24),"id");}
    }
    return "";
}

fn sl_current() {
    let project=puppy_project_ro();let item=cad_project_item(project);
    if !cad_project_is_studio(project) && m_eq(j_string(item,"type"),"assembly") {
        if puppy_pick_id {
            let inst=pc_find(j_get(j_get(item,"data"),"instances"),puppy_pick_id+24);
            if inst && m_len(j_string(inst,"partId")) {return sl_open_part(j_string(inst,"partId"));}
        }
        if puppy_design_selection {return sl_open_part(sl_row_id(puppy_design_selected(puppy_design_rows(project))));}
    }
    return sl_open_part("");
}

fn sl_release() {
    if sl_drag {gui_pointer_capture(load64(puppy_device),0);sl_drag=0;}
    return 1;
}

fn sl_leave() {
    if !sl_active {return 0;}
    sl_release();sl_playing=0;sl_scanning=0;sl_forget_check();sl_note(0);
    if sl_prev_status {puppy_title_status(sl_prev_status+24);puppy_drop(sl_prev_status);sl_prev_status=0;}
    else {puppy_title_status(0);}
    puppy_drop(sl_selected);sl_selected=0;
    m_free_state(sl_plan_state);m_free_state(sl_src_state);
    sl_active=0;sl_job=0;sl_plan_state=0;sl_src_state=0;sl_support_ends=0;
    puppy_toolbar_dirty=1;puppy_tree_dirty=1;
    return 1;
}

fn sl_check() {
    if sl_check_pid {return 0;}
    sl_forget_check();sl_note(0);sl_playing=0;
    let child=sl_start_check(sl_job);
    if !child {sl_result=puppy_snapshot(j_encode(puppy_live_err(cg_error)));}
    else {sl_check_pid=load64(child);sl_check_fd=load64(child+8);sl_discard_check=0;}
    return sl_title();
}

fn sl_tick() {
    if sl_active && sl_doc!=puppy_doc_gen {return sl_leave();}
    if sl_check_pid {
        let scratch=m_mark();
        let result=sl_poll_check(sl_check_pid,sl_check_fd,0);
        if result {
            sl_check_pid=0;sl_check_fd=0;
            if sl_active && !sl_discard_check {sl_result=puppy_snapshot(j_encode(result));}
            if sl_active {sl_title();}
            m_reset(scratch);return sl_active;
        }
        m_reset(scratch);
    }
    if sl_active && sl_scanning {
        // Keep processing input between batches. Redrawing the whole 3D
        // scene on every batch can cost more than slicing the part.
        let scratch=m_mark();let totals=load64(sl_job+104);let n=load64(sl_job+48);
        let before=load64(totals)*10/n;
        if !sl_scan_step(sl_job,16) {sl_scanning=0;sl_note(cg_error);cg_begin();}
        else if load64(totals)==n {sl_scanning=0;sl_title();}
        m_reset(scratch);return !sl_scanning || load64(totals)*10/n!=before;
    }
    if sl_active && sl_playing && gui_ticks()-sl_last_tick>=60 {
        sl_last_tick=gui_ticks();sl_index=sl_min(sl_index+1,load64(sl_job+48));
        if sl_index==load64(sl_job+48) {sl_playing=0;}
        let scratch=m_mark();sl_title();m_reset(scratch);return 1;
    }
    return 0;
}

fn sl_status() {
    let out=j_object();cg_j_text(out,"part",load64(load64(sl_job+32)+40));
    cg_j_int(out,"layer",sl_index);cg_j_int(out,"layers",load64(sl_job+48));
    j_add(out,"settings",j_parse(j_encode(load64(sl_job+40))));
    j_add(out,"support",sl_support_report(sl_job));
    j_add(out,"fits",j_new(5,load64(sl_job+80)));j_add(out,"playing",j_new(5,sl_playing));
    if sl_result {j_add(out,"crealityPrint",j_parse(sl_result+24));}
    if load64(load64(sl_job+104))==load64(sl_job+48) {j_add(out,"build",sl_summary(sl_job));}
    return out;
}

fn sl_goto(index) {
    sl_playing=0;sl_index=puppy_limit(index,1,load64(sl_job+48));sl_note(0);return sl_title();
}

fn sl_scrub(x,w) {
    let width=sl_max(1,sl_view_width(w)-44);
    return sl_goto(1+(puppy_limit(x-22,0,width)*(load64(sl_job+48)-1)+width/2)/width);
}

fn sl_toggle_play() {
    sl_scanning=0;
    sl_playing=!sl_playing;sl_last_tick=gui_ticks();
    if sl_playing && sl_index==load64(sl_job+48) {sl_index=1;}
    sl_note(0);return sl_title();
}

// Offer a temporary stock filament only for a material declared by the
// part. The adapter checks the preset against the real machine before use.
fn sl_filament_choice() {
    let current=j_string(load64(sl_job+40),"filament");if m_len(current) {return current;}
    let material=load64(load64(sl_job+32)+56);
    let names=cg_array();cg_push(names,"PLA");cg_push(names,"PETG");cg_push(names,"ABS");cg_push(names,"ASA");cg_push(names,"TPU");
    let i=0;
    while i<cg_count(names) {
        let name=cg_at(names,i);
        if m_len(name)==m_len(material) && puppy_matches(material,name) {
            return m_cat("Generic ",m_cat(name," @Creality K1 Max 0.4 nozzle"));
        }
        i=i+1;
    }
    return "";
}

fn sl_change(id) {
    let settings=load64(sl_job+40);
    let next=j_parse(j_encode(settings));
    if id==10 || id==11 {
        next=sl_profile(id==11);
        if m_eq(j_string(next,"printer"),j_string(settings,"printer")) {return 0;}
        cg_j_int(next,"layer",j_integer(settings,"layer"));cg_j_int(next,"axis",j_integer(settings,"axis"));
        cg_j_int(next,"walls",j_integer(settings,"walls"));cg_j_int(next,"infill",j_integer(settings,"infill"));
        cg_j_int(next,"supports",j_integer(settings,"supports"));cg_j_int(next,"bedOnly",j_integer(settings,"bedOnly"));
    }else if id>=20 && id<=25 {cg_j_int(next,"axis",id-20);}
    else if id==46 || id==47 || id==48 {
        cg_j_int(next,"supports",id!=46);cg_j_int(next,"bedOnly",id==47);
    }
    else if id==37 {cg_j_text(next,"filament","");}
    else if id==38 {cg_j_text(next,"filament",sl_filament_choice());}
    else if id==44 || id==45 {cg_j_int(next,"gyroid",id==45);}
    else {
        let delta=-1;if id%2 {delta=1;}
        if id==12 || id==13 {cg_j_int(next,"layer",puppy_limit(j_integer(settings,"layer")+20*delta,40,1000));}
        if id==14 || id==15 {cg_j_int(next,"walls",puppy_limit(j_integer(settings,"walls")+delta,1,6));}
        if id==16 || id==17 {cg_j_int(next,"infill",puppy_limit(j_integer(settings,"infill")+5*delta,0,100));}
    }
    if m_eq(j_encode(settings),j_encode(next)) {return 0;}
    let rotated=j_integer(settings,"axis")!=j_integer(next,"axis");
    if !sl_replan(load64(sl_job+32),next,0) {return sl_note(cg_error);}
    if rotated {sl_reset_view();}
    return sl_title();
}

fn sl_activate(id) {
    if id==5 {return sl_leave();}
    if id==1 {sl_choose=!sl_choose;sl_hot_part=-1;sl_playing=0;return 1;}
    if id==6 {sl_settings_open=!sl_settings_open;return 1;}
    if id==2 || id==3 {sl_top=id==3;sl_reset_view();return 1;}
    if id==4 {return sl_reset_view();}
    if id==30 {sl_show_risk=!sl_show_risk;sl_mesh_dirty=1;return 1;}
    if id==31 {
        if !sl_show_risk {sl_show_risk=1;sl_mesh_dirty=1;}
        return sl_goto(load64(sl_job+72));
    }
    if id==34 {return sl_check();}
    if id==35 {sl_note(0);sl_playing=0;sl_scanning=!sl_scanning;return 1;}
    if id==36 {return sl_goto(load64(load64(sl_job+104)+16));}
    if id==40 {return sl_toggle_play();}
    if id==41 {return sl_goto(sl_index-1);}
    if id==42 {return sl_goto(sl_index+1);}
    if id==49 && load64(sl_job+112) {return sl_goto(load64(load64(sl_job+112)+64));}
    if id>=100 {
        let row=cg_at(sl_parts(),id-100);
        if !row {return 0;}
        let wanted="";
        if m_eq(j_string(row,"type"),"part") {wanted=j_string(row,"id");}
        if !sl_load_part(wanted,load64(sl_job+40),0) {return sl_note(cg_error);}
        return sl_title();
    }
    if (id>=10 && id<=25) || id==37 || id==38 || (id>=44 && id<=48) {return sl_change(id);}
    return 0;
}

fn sl_key(key,mods) {
    if key==GUI_KEY_ESCAPE {
        if sl_choose {sl_choose=0;return 1;}
        if sl_settings_open {sl_settings_open=0;return 1;}
        return sl_leave();
    }
    if key==19 && (mods&192) && (mods&3) {return sl_leave();}
    if sl_choose || (mods&0x3c0) {return 0;}
    if key==44 {return sl_toggle_play();}
    if key==74 {return sl_goto(1);}
    if key==77 {return sl_goto(load64(sl_job+48));}
    if key==75 {return sl_goto(sl_index+10);}
    if key==78 {return sl_goto(sl_index-10);}
    if key==79 || key==82 {return sl_goto(sl_index+1);}
    if key==80 || key==81 {return sl_goto(sl_index-1);}
    if key==9 {return sl_reset_view();}
    if key==22 {
        if j_integer(load64(sl_job+40),"supports") {return sl_change(46);}
        return sl_change(48);
    }
    if key==15 {return sl_activate(3-sl_top);}
    return 0;
}

fn sl_view_event(event) {
    let kind=gui_event_kind(event);
    if kind==GUI_KEY_DOWN {return sl_key(gui_event_code(event),gui_event_modifiers(event));}
    if kind==GUI_FOCUS && !gui_event_code(event) {sl_playing=0;sl_choose=0;return sl_release();}
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    if kind==GUI_RESIZE || kind==GUI_EXPOSE {if w>=650 {sl_settings_open=0;}return 1;}
    if kind==GUI_WHEEL {
        let dy=gui_event_dy(event);
        if sl_choose {
            let n=cg_count(sl_parts());sl_offset=puppy_limit(sl_offset-dy,0,n-sl_visible(w,h,n));return 1;
        }
        if (w>=650 || sl_settings_open) && puppy_pointer_x>=w-sl_side_width(w) {
            sl_scroll=puppy_limit(sl_scroll-dy*32,0,sl_scroll_max);return 1;
        }
        let zoom=puppy_limit(sl_zoom+dy*sl_zoom/6,120,50000);
        let x=puppy_pointer_x-sl_view_width(w)/2;let y=puppy_pointer_y-(h+sl_header_height(w)-sl_footer_height(w,h))/2;
        sl_pan_x=x+(sl_pan_x-x)*zoom/sl_zoom;sl_pan_y=y+(sl_pan_y-y)*zoom/sl_zoom;
        sl_zoom=zoom;return 1;
    }
    if kind!=GUI_MOUSE_MOVE && kind!=GUI_MOUSE_DOWN && kind!=GUI_MOUSE_UP {return 0;}
    let x=gui_event_x(event);let y=gui_event_y(event);let button=gui_event_button(event);
    let dx=x-puppy_pointer_x;let dy=y-puppy_pointer_y;puppy_pointer_x=x;puppy_pointer_y=y;
    if kind==GUI_MOUSE_UP {
        if sl_drag==3 {sl_scrub(x,w);}
        if sl_drag {return sl_release();}
        return 0;
    }
    if kind==GUI_MOUSE_MOVE && sl_drag {
        if sl_drag==3 {return sl_scrub(x,w);}
        if sl_drag==1 {sl_yaw=(sl_yaw-dx*450)%360000;sl_pitch=puppy_limit(sl_pitch+dy*450,-89000,89000);}
        else {sl_pan_x=sl_pan_x+dx;sl_pan_y=sl_pan_y+dy;}
        return 1;
    }
    let id=sl_action_at(x,y,w,h);
    if kind==GUI_MOUSE_MOVE {
        if id==sl_hover {return 0;}
        sl_hover=id;sl_hot_part=id-100;return 1;
    }
    if sl_choose && id!=1 {sl_choose=0;if id<100 {return 1;}}
    if id==-1 || (id==43 && button==1) {
        sl_drag=2;
        if id==43 {sl_drag=3;sl_scrub(x,w);}
        else if button==1 && !sl_top {sl_drag=1;}
        gui_pointer_capture(window,1);return 1;
    }
    if button==1 {return sl_activate(id);}
    return 0;
}
