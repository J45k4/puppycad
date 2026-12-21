import "drive-render.flex";

global veh_preview_scene=0;
global veh_preview_error=0;
fn veh_preview_close() {
    veh_scene_close(veh_preview_scene);veh_preview_scene=0;
    if veh_preview_error {puppy_drop(veh_preview_error);veh_preview_error=0;}
    return 1;
}
fn veh_preview_fail() {
    let reason=cg_error;if !reason {reason="Vehicle motion preview unavailable";}
    veh_preview_close();veh_preview_error=puppy_snapshot(reason);
    puppy_motion_playing=0;cg_error=0;
    return 0;
}
fn veh_preview(project,clip,ms) {
    let mark=m_mark();
    let ok=veh_preview_frame(project,clip,ms);
    m_reset(mark);return ok;
}
fn veh_preview_frame(project,clip,ms) {
    cg_begin();
    if !puppy_motion_fast_ensure(project) {return veh_preview_fail();}
    let data=j_get(cad_project_item(project),"data");
    if veh_preview_scene && !m_eq(load64(veh_preview_scene+VH_ID),j_string(clip,"id")) {veh_preview_close();}
    if !veh_preview_scene {
        veh_preview_close();
        veh_preview_scene=veh_scene_open(data,clip,puppy_asm_poses_ro(project));
        if !veh_preview_scene {return veh_preview_fail();}
    }
    let v=veh_scene_seek(veh_preview_scene,ms);
    return veh_preview_upload(project,v);
}
fn veh_preview_upload(project,v) {
    if !v || load64(v+VE_COUNT)!=puppy_motion_fast_n {return veh_preview_fail();}
    if load64(v+VE_DRIVER) && veh_drive_gpu_prepare(v) {return 1;}
    let frame=1;if veh_focus && veh_can_focus() {frame=2;}
    let maps=veh_maps(v,frame);if !maps {return veh_preview_fail();}
    let poses=veh_poses(v,maps);
    if !poses || !puppy_motion_upload_motion(project,poses,v,maps) {return veh_preview_fail();}
    return 1;
}

// A live capture must not replace the operator's paused rig, time or post
// history. Keep its scene alive while a separate one drives the capture.
fn veh_capture_hold() {
    let saved=veh_xyz(veh_preview_scene,veh_preview_error,puppy_motion_playing);
    veh_preview_scene=0;veh_preview_error=0;puppy_motion_playing=0;
    return saved;
}
fn veh_capture_frame(project,clip,ms,saved) {
    let old=load64(saved);
    if !veh_preview_scene && old && load64(old+VH_MANUAL) && m_eq(load64(old+VH_ID),j_string(clip,"id")) {
        if !veh_preview(project,clip,0) {return 0;}
        let from=load64(old+VH_SOLVER);let to=load64(veh_preview_scene+VH_SOLVER);
        let n=load64(from+VE_NPOSTS);
        if n>0 {
            m_copy(load64(to+VE_POSTS),load64(from+VE_POSTS),n*24);
            store64(to+VE_NPOSTS,n);
        }
        if !ms {return 1;}
    }
    return veh_preview(project,clip,ms);
}
fn veh_capture_restore(project,saved) {
    veh_preview_close();
    veh_preview_scene=load64(saved);veh_preview_error=load64(saved+8);
    puppy_motion_playing=load64(saved+16);puppy_motion_last_tick=gui_ticks();
    if puppy_motion_open && !veh_preview_error {return puppy_motion_apply_preview(project);}
    if puppy_product_view && puppy_motion_fast_valid {
        if puppy_product_posed {return puppy_motion_upload_poses(project,puppy_product_poses);}
        return puppy_motion_rewind(project);
    }
    if !puppy_motion_open {return puppy_motion_restore_preview(project);}
    return 1;
}
