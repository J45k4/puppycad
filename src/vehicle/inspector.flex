import "preview.flex";

// Corner inspection is an alternate draw list over the same solved poses.
// Do not edit the project, hide flags, camera of the whole vehicle, or
// strip components from the dynamic system to get a clear line of sight.
global veh_focus=0;
global veh_whole_camera=0;
fn veh_can_focus() {
    return veh_view && veh_preview_scene && load64(load64(veh_preview_scene+VH_SOLVER)+VE_INSPECT);
}
fn veh_focus_name() {
    if veh_focus {return veh_id(veh_focus-1);}
    return "all";
}
fn veh_focus_fit() {
    if !veh_focus || !veh_can_focus() {return 0;}
    let v=load64(veh_preview_scene+VH_SOLVER);let i=veh_focus-1;
    let a=veh_axle(v,i);let eye=veh_mirror(i,a+VA_EYE);
    let pivot=a+VA_BAR;
    let x=(veh_nm(load64(eye))+veh_nm(load64(pivot)))/2;
    let y=veh_nm(load64(eye+8));let z=veh_nm(load64(pivot+16));
    let radius=cg_abs(veh_nm(load64(eye))-veh_nm(load64(pivot)))/1000000;
    let span=puppy_limit(radius*7,220,1100);
    let yaw=-31000;let pitch=-14000;
    if i>=2 {yaw=203000;pitch=19000;span=span*4/5;}
    if i&1 {yaw=-yaw;}
    let win=load64(puppy_device);let h=gui_height(win);let w=gui_width(win);
    if w<1 || h<1 {return 0;}
    if h<740 {span=span*444*h/(740*puppy_limit(h-296,110,444));}
    if w<h {span=span*h/w;}
    let half=span*500000;
    render_orbit_frame_bounds(puppy_orbit,cg_v(x-half,y-half,z-half),cg_v(x+half,y+half,z+half));
    render_orbit_fit(puppy_orbit);render_orbit_set_ortho(puppy_orbit,1);
    puppy_camera_set_angles(yaw,pitch,0);
    render_orbit_set_zoom(puppy_orbit,122);
    render_orbit_shift_pan(puppy_orbit,16,-span*90000000/h);
    return 1;
}
fn veh_inspect(project,focus) {
    if !veh_whole_camera || !veh_can_focus() {return 0;}
    let v=load64(veh_preview_scene+VH_SOLVER);
    if focus && !(load64(v+VE_INSPECT)&(1<<(focus-1))) {return 0;}
    if focus==veh_focus {return 1;}
    if !veh_focus {render_orbit_save(puppy_orbit,veh_whole_camera);}
    veh_focus=focus;
    if focus {veh_focus_fit();}
    else {render_orbit_load(puppy_orbit,veh_whole_camera);}
    puppy_toolbar_dirty=1;
    puppy_motion_apply_preview(project);return 1;
}

// Mounted anti-roll bar, both ends of the selected drop link and the
// solid surfaces that constrain them. Color the part pressing on its stop.
fn veh_draw_links() {
    if !puppy_surface_ensure() {return 0;}
    let v=load64(veh_preview_scene+VH_SOLVER);let i=veh_focus-1;
    let a=veh_axle(v,i);let g=veh_corner(v,i);
    let contact=0;
    if f64_gt(load64(g+VC_PLANE_FORCE),0) {
        contact=VR_BAR;
        if load64(v+VE_UPPER)&(1<<i) {contact=VR_LINK;}
    }
    let j=0;let ok=1;
    render_studio_set_motion(puppy_material,0,0,0,0);
    while j<puppy_motion_fast_n && ok {
        let b=veh_binding(v,j);let role=load64(b+VB_ROLE);let k=load64(b+VB_CORNER);
        let visible=role==VR_BAR && k/2==i/2;
        if k==i && (role==VR_ARM || role==VR_LINK || role==VR_EYE || role==VR_LOWER || role==VR_COIL) {visible=1;}
        if j+1==load64(a+VA_FRAME_SLOT) {visible=1;}
        if visible {
            let item=puppy_motion_fast_insts+j*160;
            let first=load64(item);let count=load64(item+8);
            if role==contact {render_studio_set_selection(puppy_material,first,first+count);}
            else {render_studio_set_selection(puppy_material,0,0);}
            ok=render_studio_draw(puppy_device,puppy_material,puppy_surface,4,first,count);
        }
        j=j+1;
    }
    render_studio_set_selection(puppy_material,0,0);return ok;
}
fn veh_focus_controls(project,rgb,w,x,y) {
    if !veh_can_focus() || w<636 {return 0;}
    let start=w-476;
    if rgb && w>=744 {puppy_ui_tinted_text(rgb,w,76,start-89,25,"Link view",start-4,puppy_toolbar_font,188);}
    let mask=load64(load64(veh_preview_scene+VH_SOLVER)+VE_INSPECT);
    let i=0;
    while i<5 {
        let text="All";let active=i==veh_focus;
        if i {
            text=veh_id(i-1);
            if !(mask&(1<<(i-1))) {active=-1;}
        }
        if puppy_product_button(rgb,w,x,y,start+i*46,7,42,text,active) {return veh_inspect(project,i);}
        i=i+1;
    }
    return 0;
}

// Navigation lands on the first displayable millisecond at or after an
// impact. The event retains its sub-millisecond time and impulse. Search
// ahead by advancing the actual scene so the same checkpoints serve the
// viewer, timeline, reverse seeks and subsequent playback.
fn veh_jump_hit(project,next) {
    if !veh_focus || !veh_can_focus() {return 0;}
    let scene=veh_preview_scene;let now=puppy_motion_time_ms;let time=now;
    let v=load64(scene+VH_SOLVER);let g=veh_corner(v,veh_focus-1);
    let dur=load64(scene+VH_DURATION);let log=load64(g+VC_HIT_LOG);
    let target=-1;let j=0;
    puppy_motion_playing=0;puppy_motion_scrubbing=0;
    while log && j<VEH_HIT_RECORDS {
        while j<load64(g+VC_HIT_COUNT) && j<VEH_HIT_RECORDS && (!next || target<0) {
            let at=(veh_ns(load64(log+j*VEH_HIT_BYTES))+999999)/1000000;
            if (next && at>now) || (!next && at<now) {target=at;}
            j=j+1;
        }
        if !next || target>=0 || time>=dur || load64(scene+VH_MANUAL) {log=0;}
        else {
            time=puppy_limit(time+150,0,dur);
            if !veh_scene_seek(scene,time) {return veh_preview_fail();}
        }
    }
    if target<0 {target=now;}
    puppy_motion_time_ms=target;puppy_motion_apply_preview(project);return 1;
}
