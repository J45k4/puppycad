import "dashboard.flex";

// The course is a transient View-mode session. It shares the assembly
// pose cache and the existing motion clock, but has no editable clip.
global veh_driving=0;
global veh_drive_keys=0;
global veh_drive_axis=0;
global veh_drive_value=0;
global veh_drive_camera=0;
global veh_drive_latch=0;

fn veh_drive_available(project) {
    if !veh_saved_camera || !veh_default(project) {return 0;}
    let profile=j_get(j_get(cad_project_item(project),"data"),"vehicleDynamics");
    return !m_len(j_string(profile,"sectionCorner"));
}
fn veh_drive_state() {
    if !veh_driving || !veh_preview_scene {return 0;}
    return load64(load64(veh_preview_scene+VH_SOLVER)+VE_DRIVER);
}
fn veh_drive_release() {
    veh_drive_keys=0;veh_drive_axis=0;veh_drive_value=0;
    let d=veh_drive_state();
    if d && !load64(d+VDR_SOURCE) {veh_drive_demand(d,0,0,0);}
    return 1;
}
fn veh_drive_camera_fit() {
    render_orbit_fit(puppy_orbit);
    // Expand the viewing range to cover the upcoming gates. Camera state
    // including bounds, projection and target is restored on leaving.
    render_orbit_set_radius(puppy_orbit,22000);
    render_orbit_set_ortho(puppy_orbit,0);render_orbit_set_focal(puppy_orbit,1770000);
    let z=41;let pitch=18400;let ahead=1850;let level=420;
    if veh_drive_camera {z=72;pitch=58000;ahead=2400;level=0;}
    let win=load64(puppy_device);let h=gui_height(win);let w=gui_width(win);
    if h>0 && h<640 {z=z*420*h/(640*puppy_limit(h-220,100,420));}
    if w>0 && w<h {z=z*h/w;}
    veh_put3(render_orbit_center(puppy_orbit),ahead,0,level);
    puppy_camera_set_angles(180000,pitch,0);
    render_orbit_set_zoom(puppy_orbit,z);
    puppy_toolbar_dirty=1;return 1;
}
fn veh_drive_preview(project) {
    let mark=m_mark();cg_begin();
    if !puppy_motion_fast_ensure(project) {veh_preview_fail();m_reset(mark);return 0;}
    if !veh_preview_scene {
        let data=j_get(cad_project_item(project),"data");
        veh_preview_scene=veh_scene_build(data,0,puppy_asm_poses_ro(project),1);
    }
    let ok=0;
    if veh_drive_state() {ok=veh_preview_upload(project,load64(veh_preview_scene+VH_SOLVER));}
    else {veh_preview_fail();}
    m_reset(mark);return ok;
}
fn veh_drive_pause() {
    puppy_motion_playing=0;veh_drive_release();puppy_toolbar_dirty=1;return 1;
}
fn veh_drive_resume() {
    let d=veh_drive_state();if !d || load64(d+VDR_STATUS) {return 1;}
    puppy_motion_playing=1;puppy_motion_last_tick=gui_ticks();puppy_toolbar_dirty=1;return 1;
}
fn veh_drive_takeover() {
    let d=veh_drive_state();if !d || load64(d+VDR_STATUS) {return 1;}
    if load64(d+VDR_SOURCE) {store64(d+VDR_SOURCE,0);puppy_toolbar_dirty=1;}
    if !puppy_motion_playing {veh_drive_resume();}
    return 1;
}
// Disconnect assistance for the remainder of this run. Re-evaluate the
// instantaneous readings even if the driver cut power while paused.
fn veh_drive_cut_assist() {
    let d=veh_drive_state();if !d || load64(d+VDR_STATUS) {return 0;}
    let v=load64(veh_preview_scene+VH_SOLVER);
    if !veh_eps_trip(v,EP_POWER) {return 0;}
    cg_begin();
    if !veh_advance(v,puppy_motion_time_ms) {veh_preview_fail();veh_drive_pause();}
    puppy_toolbar_dirty=1;return 1;
}
fn veh_drive_restart(project,demo) {
    veh_drive_pause();veh_preview_close();puppy_motion_time_ms=0;
    if veh_drive_preview(project) && demo {
        store64(veh_drive_state()+VDR_SOURCE,1);veh_drive_resume();
    }
    return puppy_title(project,"Drive  |  Slalom");
}
fn veh_drive_enter(project) {
    if veh_view || !veh_drive_available(project) {return 0;}
    veh_view_begin();veh_driving=1;veh_drive_camera=0;veh_drive_latch=0;
    puppy_motion_open=1;puppy_motion_scrubbing=0;puppy_motion_sweep_valid=0;
    veh_drive_camera_fit();return veh_drive_restart(project,0);
}
fn veh_drive_tick(project) {
    let d=veh_drive_state();if !d {return veh_drive_pause();}
    let now=gui_ticks();let elapsed=now-puppy_motion_last_tick;
    if elapsed<VDR_PERIOD {return 0;}
    // Slow the clock under heavy rendering load. Never enlarge a physics
    // step or build a backlog of old pedal inputs when the UI is slow.
    let ticks=puppy_limit(elapsed/VDR_PERIOD,1,3);
    puppy_motion_last_tick=now-elapsed%VDR_PERIOD;
    let v=load64(veh_preview_scene+VH_SOLVER);let mark=m_mark();cg_begin();
    while ticks>0 && !load64(d+VDR_STATUS) {
        if !load64(d+VDR_SOURCE) {
            let keys=(veh_drive_keys&15)|(veh_drive_keys>>4);
            veh_drive_manual(d,keys,veh_drive_axis,veh_drive_value);
        }
        if !veh_drive_advance(v,puppy_motion_time_ms+VDR_PERIOD) {
            veh_preview_fail();veh_drive_pause();m_reset(mark);return 1;
        }
        puppy_motion_time_ms=load64(v+VE_TIME_US)/1000;ticks=ticks-1;
    }
    if load64(d+VDR_STATUS) {veh_drive_pause();}
    veh_preview_upload(project,v);puppy_toolbar_dirty=1;
    m_reset(mark);return 1;
}
fn veh_drive_toggle() {
    if puppy_motion_playing {return veh_drive_pause();}
    return veh_drive_resume();
}
fn veh_drive_key_bit(key) {
    if key==4 {return 1;}if key==7 {return 2;}if key==26 {return 4;}if key==22 {return 8;}
    if key==GUI_KEY_LEFT {return 16;}if key==GUI_KEY_RIGHT {return 32;}
    if key==GUI_KEY_UP_ARROW {return 64;}if key==GUI_KEY_DOWN_ARROW {return 128;}
    return 0;
}
fn veh_drive_keys_event(project,event) {
    let kind=gui_event_kind(event);let key=gui_event_code(event);
    if kind==GUI_FOCUS && !key {veh_drive_latch=0;veh_drive_pause();return 0;}
    if kind!=GUI_KEY_DOWN && kind!=GUI_KEY_UP {return 0;}
    let bit=veh_drive_key_bit(key);
    if kind==GUI_KEY_UP {
        veh_drive_keys=veh_drive_keys&(255-bit);
        if key==veh_drive_latch {veh_drive_latch=0;}
        return 1;
    }
    if gui_event_modifiers(event)&0x3c3 {return 0;}
    if bit {
        veh_drive_keys=veh_drive_keys|bit;return veh_drive_takeover();
    }
    if key==veh_drive_latch {return 1;}
    veh_drive_latch=key;
    if key==44 {return veh_drive_toggle();}
    if key==8 {return veh_drive_cut_assist();}
    if key==21 || key==10 {return veh_drive_restart(project,key==10);}
    if key==6 {veh_drive_camera=!veh_drive_camera;return veh_drive_camera_fit();}
    if key==74 {return veh_drive_camera_fit();}
    return 0;
}
