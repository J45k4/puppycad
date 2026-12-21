import "inspector.flex";

// View mode and the editor's Motion dock share one transport, one solver
// and one readout. The active study and manual edits are session-local.
global veh_view=0;
global veh_saved_camera=0;
global veh_previous_clip=0;
global veh_restore_controls=0;
global veh_slow=0;
global veh_speed_carry=0;
global veh_view_page=0;

fn veh_default(project) {
    let data=j_get(cad_project_item(project),"data");
    let name=j_string(j_get(data,"vehicleDynamics"),"defaultStudy");
    if !m_len(name) {return 0;}
    let c=puppy_motion_find_clip(data,name);if veh_is_clip(c) {return c;}return 0;
}
fn veh_time_step(dt) {
    if !veh_slow {return dt;}
    dt=dt+veh_speed_carry;veh_speed_carry=dt%4;return dt/4;
}
fn veh_frame_model() {
    if veh_focus && veh_can_focus() {return veh_focus_fit();}
    render_orbit_fit(puppy_orbit);
    let z=116;let pitch=17000;let yaw=49000;
    let bias=95000;
    let data=j_get(cad_project_item(puppy_project_ro()),"data");
    let section=j_string(j_get(data,"vehicleDynamics"),"sectionCorner");
    if m_len(section) {
        z=185;pitch=9000;yaw=32000;bias=-35000;
        if load8(section)==82 {z=202;yaw=215000;bias=0;}
    }
    let win=load64(puppy_device);let h=gui_height(win);let w=gui_width(win);
    // Reserve room for the study selector and load panel. The projection
    // is based on window height, including the space behind both overlays.
    if h<=0 || w<=0 {return 0;}
    if h<740 {z=z*444*h/(740*puppy_limit(h-296,110,444));}
    if w<h {z=z*h/w;}
    puppy_camera_set_angles(yaw,pitch,0);
    render_orbit_set_zoom(puppy_orbit,z);
    let center_offset=z*700000/h;
    render_orbit_shift_pan(puppy_orbit,16,-puppy_radius_mm()*(bias+center_offset));
    return 1;
}
fn veh_select(project,clip) {
    puppy_motion_scrubbing=0;puppy_motion_playing=0;puppy_motion_sweep_valid=0;
    veh_speed_carry=0;veh_preview_close();
    if !puppy_motion_open_clip_id(project,j_string(clip,"id")) {return 0;}
    if !veh_is_clip(clip) {veh_slow=0;return 1;}
    puppy_toolbar_dirty=1;
    return puppy_title(project,m_cat("Suspension  |  ",j_string(clip,"name")));
}
fn veh_view_begin() {
    render_orbit_save(puppy_orbit,veh_saved_camera);
    // Test the assembly at trim without destroying a door or window pose
    // the user was inspecting. The two previews share the mesh buffers.
    puppy_product_stop();puppy_product_clear_hover();puppy_views_open=0;
    veh_restore_controls=puppy_product_posed;puppy_product_posed=0;
    veh_previous_clip=puppy_motion_clip_idx;veh_view=1;veh_view_page=0;veh_slow=0;
    return 1;
}
fn veh_view_enter(project) {
    let clip=veh_default(project);if !clip || !veh_saved_camera {return 0;}
    veh_view_begin();veh_frame_model();
    return veh_select(project,clip);
}
fn veh_view_leave() {
    if !veh_view {return 0;}
    if veh_driving {veh_drive_gpu_close();}
    puppy_motion_open=0;puppy_motion_playing=0;puppy_motion_scrubbing=0;puppy_motion_time_ms=0;
    puppy_motion_clip_idx=veh_previous_clip;
    veh_view=0;veh_focus=0;veh_slow=0;veh_driving=0;veh_drive_release();veh_preview_close();
    let project=puppy_project_ro();
    if veh_restore_controls && puppy_product_poses && puppy_motion_fast_valid {
        puppy_product_posed=puppy_motion_upload_poses(project,puppy_product_poses);
        if !puppy_product_posed {puppy_product_reset();}
    }else if puppy_motion_fast_valid {puppy_motion_rewind(project);}
    veh_restore_controls=0;puppy_toolbar_dirty=1;
    render_orbit_load(puppy_orbit,veh_saved_camera);
    return puppy_title(project,"View mode");
}
fn veh_reset(project) {
    puppy_motion_playing=0;puppy_motion_scrubbing=0;puppy_motion_time_ms=0;
    veh_preview_close();veh_speed_carry=0;puppy_motion_apply_preview(project);return 1;
}
fn veh_play(project) {
    let clip=puppy_motion_active_clip(project);
    if puppy_motion_time_ms>=puppy_motion_num_ms(clip,"durationMs") {puppy_motion_time_ms=0;}
    puppy_motion_playing=!puppy_motion_playing;puppy_motion_last_tick=gui_ticks();
    return 1;
}
fn veh_step(project,offset) {
    puppy_motion_playing=0;
    puppy_motion_time_ms=puppy_limit(puppy_motion_time_ms+offset,0,puppy_motion_num_ms(puppy_motion_active_clip(project),"durationMs"));
    puppy_motion_apply_preview(project);return 1;
}
fn veh_scrub(project,x,w) {
    let dur=puppy_motion_num_ms(puppy_motion_active_clip(project),"durationMs");
    let target=puppy_limit(x-16,0,w-32)*dur/(w-32);puppy_motion_playing=0;
    if target==puppy_motion_time_ms && veh_preview_scene {return 1;}
    puppy_motion_time_ms=target;
    puppy_motion_apply_preview(project);return 1;
}
fn veh_cycle(project,direction) {
    let clips=puppy_motion_animations(j_get(cad_project_item(project),"data"));
    let n=cg_j_count(clips);let j=0;let idx=puppy_motion_clip_idx;
    while j<n {
        idx=(idx+n+direction)%n;
        let c=pc_first(clips);let k=0;
        while c && k<idx {c=load64(c+24);k=k+1;}
        if !veh_view || veh_is_clip(c) {return veh_select(project,c);}
        j=j+1;
    }
    return 1;
}
fn veh_post_move(project,i,mm) {
    if !veh_preview_scene || !load64(veh_preview_scene+VH_MANUAL) {return 0;}
    if puppy_motion_time_ms+240>load64(veh_preview_scene+VH_DURATION) {veh_reset(project);}
    if !veh_preview_scene {return 1;}
    if !veh_scene_post(veh_preview_scene,i,mm) {
        puppy_motion_playing=0;
        if cg_error {puppy_title(project,cg_error);cg_error=0;}
        return 1;
    }
    puppy_motion_playing=1;puppy_motion_last_tick=gui_ticks();return 1;
}
fn veh_view_bar(rgb,w,x,y) {
    let project=puppy_project_ro();
    if rgb {
        puppy_bar_rect(rgb,w,0,0,w,76,27,40,44);
        puppy_bar_rect(rgb,w,12,10,3,20,115,214,177);
        puppy_bar_text(rgb,w,24,25,"Suspension",w-180);
        let end=w-235;
        if veh_can_focus() && w>=636 {end=w-570;}
        if end>364 {
            let label="Estimated parameters";
            if end>670 {label="Four-wheel dynamics   /   Estimated parameters and idealized joints";}
            puppy_ui_tinted_text(rgb,w,76,145,25,label,end,puppy_toolbar_font,180);
        }
        puppy_bar_rect(rgb,w,0,75,w,1,73,96,95);
    }
    if veh_focus_controls(project,rgb,w,x,y) {return 1;}
    if puppy_product_button(rgb,w,x,y,w-175,7,125,"Back to view",1) {return veh_view_leave();}
    if w<636 && veh_focus {
        if puppy_product_button(rgb,w,x,y,w-227,7,46,"All",0) {return veh_inspect(project,0);}
    }else if w>400 && puppy_product_button(rgb,w,x,y,w-235,7,54,"Fit",0) {return veh_frame_model();}
    let studies=cg_array();let clip=pc_first(puppy_motion_animations(j_get(cad_project_item(project),"data")));
    let active=puppy_motion_active_clip(project);let selected=0;
    while clip {
        if veh_is_clip(clip) {
            if clip==active {selected=cg_count(studies);}
            cg_push(studies,clip);
        }
        clip=load64(clip+24);
    }
    let n=cg_count(studies);if !n {return 1;}
    let left=12;let room=w-24;let visible=n;
    if n*116>room {
        visible=puppy_limit((room-68)/116,1,n);
        if puppy_product_button(rgb,w,x,y,12,42,29,"<",0) {return veh_cycle(project,-1);}
        if puppy_product_button(rgb,w,x,y,w-41,42,29,">",0) {return veh_cycle(project,1);}
        left=46;room=room-68;
    }
    veh_view_page=puppy_limit(veh_view_page,selected-visible+1,selected);
    veh_view_page=puppy_limit(veh_view_page,0,n-visible);
    let stride=puppy_limit(room/visible,1,144);let i=0;
    while i<visible {
        let c=cg_at(studies,veh_view_page+i);
        if puppy_product_button(rgb,w,x,y,left,42,stride-5,j_string(c,"name"),c==active) {return veh_select(project,c);}
        if rgb && c==active {puppy_bar_rect(rgb,w,left,67,stride-5,2,111,219,179);}
        left=left+stride;i=i+1;
    }
    return 1;
}
