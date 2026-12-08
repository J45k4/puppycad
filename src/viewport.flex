import "render";
import "toolbar.flex";
import "sketch-view.flex";
import "draft.flex";
import "viewport-input.flex";
import "objects.flex";
import "harness.flex";
import "view-cube.flex";
import "drawing-view.flex";
import "part-sketches.flex";
import "part-planes.flex";
import "sketch-context.flex";
import "extrusion-preview.flex";
import "face-selection.flex";
import "viewport-menu.flex";
import "properties-panel.flex";
import "couplings.flex";
import "coupled-drag.flex";
import "motion.flex";
import "netlist.flex";
import "schematic.flex";
import "pcb-silkfont.flex";
import "pcb.flex";
import "pcb-kicad-import.flex";
import "pcb-pdn.flex";
import "section.flex";
import "pcb-autorouter.flex";
import "pcb-3d.flex";
import "bom.flex";
import "pcb-fab.flex";
import "mrc.flex";
import "mrc-viz.flex";
import "capture-overlays.flex";

global puppy_studio_bg=0;

global puppy_device=0;
global puppy_empty=0;
global puppy_surface=0;
global puppy_material=0;
global puppy_center=0;
global puppy_radius=1;
global puppy_cam_basis=0;
global puppy_start_basis=0;
global puppy_zoom=280;
global puppy_orthographic=0;
global puppy_solved_assembly=0;
global puppy_mesh_bounds=0;
global puppy_active_is_part=0;

// Positions use three floats, followed by a normalized RGBA (RGB color + encoded material ID).
fn puppy_colored_mesh() {return render_colored_mesh(puppy_device);}
// Shaded solid surfaces add a smooth per-corner normal after position and color/material.
fn puppy_shaded_mesh() {return render_shaded_mesh(puppy_device);}
fn puppy_vertex_color_mat(vertex,rgb,mat_id) {
    let a=255-puppy_limit(mat_id,0,15);
    store8(vertex+12,rgb>>16);store8(vertex+13,rgb>>8);store8(vertex+14,rgb);store8(vertex+15,a);
}
fn puppy_vertex_color(vertex,rgb) {
    store8(vertex+12,rgb>>16);store8(vertex+13,rgb>>8);store8(vertex+14,rgb);store8(vertex+15,255);
}
fn puppy_parse_rgb(value,fallback) {
    if !cg_color(value) {return fallback;}
    let rgb=0;let i=1;while i<7 {rgb=rgb*16+j_hex(load8(value+i));i=i+1;}return rgb;
}
fn puppy_part_rgb(part) {
    if puppy_history {return puppy_part_rgb_in(puppy_project_ro(),part);}
    return puppy_parse_rgb(j_string(part,"color"),0x66ad94);
}

fn puppy_view_open() {
    puppy_device=render_open("PuppyCAD",960,640,GUI_RESIZABLE|GUI_HIGH_DPI);
    if !puppy_device {return 0;}
    puppy_material=render_studio_material(puppy_device);
    if !puppy_material {return 0;}
    puppy_surface=puppy_shaded_mesh();
    puppy_center=cg_v(0,0,0);puppy_pan=cg_v(0,0,0);puppy_arc=m_take(96);puppy_orbit_point=m_take(24);puppy_asm_drag_start_pt=m_take(24);
    puppy_cam_basis=m_take(72);puppy_start_basis=m_take(72);puppy_camera_set_angles(42000,26000,0);
    puppy_sel_face_normal=m_take(24);
    puppy_mesh_bounds=m_take(48);puppy_part_sketch_bounds=m_take(48);
    puppy_extrusion_view_init();
    return puppy_surface && puppy_toolbar_open() && puppy_sketch_open();
}
fn puppy_frame_bounds(low,high) {
    if puppy_hinge || puppy_asm_drag_id || puppy_keep_camera {return 1;}
    let size=0;let k=0;
    while k<24 {
        let a=load64(low+k);let b=load64(high+k);
        store64(puppy_center+k,(a+b)/2000000);
        if b-a>size {size=b-a;}
        k=k+8;
    }
    puppy_radius=(size+999999)/1000000;
    if !puppy_radius {puppy_radius=1;}
    return 1;
}
fn puppy_mesh_vertices(mesh,low,high) {
    let points=pc_first(j_get(mesh,"vertices"));
    let count=cg_j_count(j_get(mesh,"vertices"));
    if !count || j_get(mesh,"error") {return 0;}
    let vertices=m_take(count*12);let index=0;
    while points {
        let component=pc_first(points);let k=0;
        while k<3 {
            let n=cg_number(component);
            render_float(vertices+index*12+k*4,n,1000000000);
            if !index || n<load64(low+k*8) {store64(low+k*8,n);}
            if !index || n>load64(high+k*8) {store64(high+k*8,n);}
            component=load64(component+24);k=k+1;
        }
        points=load64(points+24);index=index+1;
    }
    return vertices;
}
fn puppy_upload(project,mesh) {
    let low=cg_v(0,0,0);let high=cg_v(0,0,0);
    let vertices=puppy_mesh_vertices(mesh,low,high);if !vertices {return 0;}
    let parts=j_get(mesh,"parts");puppy_body_count=cg_j_count(parts);
    let catalog=j_array();let instances=j_get(j_get(mesh,"assembly"),"instances");let source_field="part";
    if !cad_project_is_studio(project) {instances=j_get(j_get(cad_project_item(project),"data"),"instances");source_field="partId";}
    let isolated=0;
    if puppy_isolated {
        isolated=pc_find(parts,puppy_isolated+24);
        if isolated {
            let bounds=pc_first(j_get(isolated,"bounds"));
            low=cg_vector(bounds,0);high=cg_vector(load64(bounds+24),0);
        }else {puppy_end_isolation();}
    }
    if !puppy_upload_harness(mesh,low,high) {return 0;}
    if !puppy_pcb3d_upload_scene(project,mesh) {return 0;}
    m_copy(puppy_mesh_bounds,low,24);m_copy(puppy_mesh_bounds+24,high,24);
    puppy_frame_bounds(low,high);
    puppy_hover_cache_mesh(project,mesh,isolated);
    let triangles=j_integer(mesh,"triangles");
    let data=m_take(triangles*84);let at=0;let corner=0;
    puppy_visible_first=0;puppy_visible_count=triangles*3;
    puppy_first=0;puppy_last=0;puppy_face_clear();let part=pc_first(parts);
    while part {
        let rgb=puppy_part_rgb_in(project,part);let mat_id=puppy_part_mat_in(project,part);
        let start=corner;let id=pc_first(j_get(part,"triangles"));
        while id {
            m_copy(data+at,vertices+j_value(id)*12,12);
            puppy_vertex_color_mat(data+at,rgb,mat_id);
            if puppy_hover_tri_norms && corner<puppy_hover_raw_tri_count*3 {
                m_copy(data+at+16,puppy_hover_tri_norms+corner*12,12);
            }else {gui__zero(data+at+16,12);}
            at=at+28;corner=corner+1;id=load64(id+24);
        }
        let entry=j_object();cg_j_text(entry,"id",j_string(part,"id"));cg_j_text(entry,"name",j_string(part,"name"));
        let occurrence=pc_find(instances,j_string(part,"id"));
        if j_get(occurrence,source_field) {cg_j_text(entry,"part",j_string(occurrence,source_field));}
        cg_j_int(entry,"first",start);cg_j_int(entry,"count",corner-start);
        j_add(entry,"bounds",j_parse(j_encode(j_get(part,"bounds"))));j_add(catalog,0,entry);
        if part==isolated {puppy_visible_first=start;puppy_visible_count=corner-start;}
        if puppy_pick_id && m_eq(puppy_pick_id+24,j_string(part,"id")) {puppy_first=start;puppy_last=corner;}
        part=load64(part+24);
    }
    if !render_mesh_upload(puppy_surface,data,corner,0x88e4) {return 0;}
    puppy_bin_gpu_cache_store(data,corner);
    if puppy_solved_assembly {puppy_drop(puppy_solved_assembly);puppy_solved_assembly=0;}
    let assembly=j_get(mesh,"assembly");
    if assembly {puppy_solved_assembly=puppy_snapshot(j_encode(assembly));}
    if puppy_catalog {puppy_drop(puppy_catalog);}
    puppy_catalog=puppy_snapshot(j_encode(catalog));puppy_tree_dirty=1;return 1;
}
fn puppy_camera_orthonormalize(basis) {return render_basis_orthonormalize(basis);}
fn puppy_camera_roll_basis(dst,src,angle) {return render_basis_roll(dst,src,angle);}
fn puppy_camera_set_angles(yaw,pitch,roll) {
    render_basis_angles(puppy_cam_basis,yaw,pitch,roll);
    puppy_hover_clear();
    return 1;
}
fn puppy_camera_align_normal(normal) {
    render_basis_align_normal(puppy_cam_basis,normal);
    puppy_hover_clear();
    return 1;
}
fn puppy_camera_rotate(yaw_delta,pitch_delta) {
    if !yaw_delta && !pitch_delta {return 1;}
    puppy_hover_clear();
    return render_basis_rotate(puppy_cam_basis,yaw_delta,pitch_delta);
}
fn puppy_eye(distance) {
    let p=m_take(24);
    render_orbit_eye(p,puppy_center,puppy_cam_basis,distance);
    return p;
}
fn puppy_zoom_wheel(dy) {
    if !dy {return 1;}
    let old_zoom=puppy_zoom;
    let step=puppy_limit(puppy_zoom/8,2,120);
    let new_zoom=puppy_limit(puppy_zoom-dy*step,12,2000);
    if new_zoom==old_zoom {return 1;}
    if puppy_pointer_y>=76 && !puppy_draft && !puppy_extrusion_view_active && !puppy_sheet_scene && puppy_pan {
        let ray=puppy_ray(puppy_pointer_x,puppy_pointer_y);
        if ray {
            let d0=puppy_radius*old_zoom/100+2;
            let d1=puppy_radius*new_zoom/100+2;
            if d0>0 && d1!=d0 {
                let pt=puppy_ray_at(ray,d0*1000);
                let k=0;
                while k<24 {
                    let focal=load64(puppy_center+k)*1000000+load64(puppy_pan+k);
                    let off=load64(pt+k)-focal;
                    let shift=off*(d0-d1)/d0;
                    store64(puppy_pan+k,puppy_limit(load64(puppy_pan+k)+shift,-500000000,500000000));
                    k=k+8;
                }
            }
        }
    }
    puppy_zoom=new_zoom;
    return 1;
}
fn puppy_ray(x,y) {
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    let distance=puppy_radius*puppy_zoom/100+2;let eye=puppy_eye(distance);
    let origin=m_take(24);let direction=m_take(24);
    if !render_unproject_ray(origin,direction,eye,puppy_center,puppy_view_up(0),puppy_pan,w,h,1900000,distance,puppy_orthographic,x,y) {
        return cg_fail(gui_error);
    }
    return cg_v(origin,direction,0);
}
fn puppy_face_ray(project,x,y) {
    let ray=puppy_ray(x,y);if !ray {return 0;}
    return cad_project_pick_face_in(project,load64(ray),load64(ray+8),puppy_visible_id());
}
fn puppy_bind_camera(camera,distance,first,last) {
    return render_studio_bind_camera(puppy_material,camera,puppy_eye(distance),puppy_cam_basis,puppy_pan,distance,puppy_radius,puppy_orthographic,first,last);
}
fn puppy_finish_frame(window,do_swap) {
    return render_finish(puppy_device,do_swap);
}
fn puppy_draw_frame(do_swap) {
    let window=load64(puppy_device);
    let w=gui_pixel_width(window);let h=gui_pixel_height(window);
    if !w || !h {return 1;}
    puppy_panel_resize_sync_hover(puppy_pointer_x,puppy_pointer_y);
    if puppy_reader_source {return puppy_reader_draw_source(w,h,do_swap);}
    if puppy_sheet_scene {
        if !render_begin(puppy_device,0,w,h) {return 0;}
        return puppy_toolbar_draw(w,h) && puppy_sheet_draw(w,h) && puppy_objects_draw(w,h) && puppy_finish_frame(window,do_swap);
    }
    if puppy_active_is_part && puppy_part_sketch_dirty && !puppy_sketch && !puppy_reader_report && !puppy_step_input {
        if !puppy_part_sketch_upload(puppy_project_ro()) {return 0;}
    }
    if puppy_active_is_part && puppy_planes_dirty && !puppy_reader_report && !puppy_step_input && !puppy_extrusion_view_active
        && (!puppy_sketch || (puppy_draft && puppy_draft_3d)) {
        if !puppy_planes_upload(puppy_project_ro()) {return 0;}
    }
    if puppy_draft && !puppy_reader_report && !puppy_step_input && !puppy_extrusion_view_active && !puppy_loft_open {
        puppy_sketch_ctx_sync(puppy_project_ro());
    }
    if !puppy_sheet_scene && !puppy_reader_report && !puppy_history_rows {
        if puppy_sch_open {
            puppy_pcb3d_cam_leave();
            let distance=puppy_radius*puppy_zoom/100+2;
            let eye=puppy_eye(distance);
            let camera=m_take(64);
            if !render_camera(camera,eye,puppy_center,puppy_view_up(cg_sub(puppy_center,eye)),w,h,1900000,1,distance+puppy_radius*3+10) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            return puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_sch_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
        if puppy_bom_open {
            puppy_pcb3d_cam_leave();
            let distance=puppy_radius*puppy_zoom/100+2;
            let eye=puppy_eye(distance);
            let camera=m_take(64);
            if !render_camera(camera,eye,puppy_center,puppy_view_up(cg_sub(puppy_center,eye)),w,h,1900000,1,distance+puppy_radius*3+10) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            return puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_bom_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
        if puppy_mrc_open {
            puppy_pcb3d_cam_leave();
            let distance=puppy_radius*puppy_zoom/100+2;
            let eye=puppy_eye(distance);
            let camera=m_take(64);
            if !render_camera(camera,eye,puppy_center,puppy_view_up(cg_sub(puppy_center,eye)),w,h,1900000,1,distance+puppy_radius*3+10) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            return puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_mrc_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
        if puppy_pcb_open && !puppy_pcb_view_3d {
            puppy_pcb3d_cam_leave();
            let distance=puppy_radius*puppy_zoom/100+2;
            let eye=puppy_eye(distance);
            let camera=m_take(64);
            if !render_camera(camera,eye,puppy_center,puppy_view_up(cg_sub(puppy_center,eye)),w,h,1900000,1,distance+puppy_radius*3+10) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            return puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_pcb_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
        if puppy_pcb3d_active() {
            puppy_pcb3d_cam_sync(0);
            if !puppy_pcb3d_ensure_mesh(0,0) {return 0;}
            let distance=puppy_radius*puppy_zoom/100+2;
            let eye=puppy_eye(distance);
            let camera=m_take(64);
            if !render_camera(camera,eye,puppy_center,puppy_view_up(cg_sub(puppy_center,eye)),w,h,1900000,1,distance+puppy_radius*3+10) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            if !puppy_bind_camera(camera,distance,0,0) {return 0;}
            if puppy_capture_clean {
                return puppy_pcb3d_draw_mesh() && puppy_finish_frame(window,do_swap);
            }
            return puppy_pcb3d_draw_mesh() && puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h)
                && puppy_pcb3d_draw_chrome(w,h,0) && puppy_cube_draw()
                && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
    }
    puppy_pcb3d_cam_leave();
    let distance=puppy_radius*puppy_zoom/100+2;
    let eye=puppy_eye(distance);
    let camera=m_take(64);
    if !render_camera(camera,eye,puppy_center,puppy_view_up(cg_sub(puppy_center,eye)),w,h,1900000,1,distance+puppy_radius*3+10) {return 0;}
    if !render_begin(puppy_device,0,w,h) {return 0;}
    if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
    if puppy_extrusion_view_active {
        return puppy_bind_camera(camera,distance,0,0) && puppy_extrusion_view_draw()
            && puppy_toolbar_draw(w,h) && puppy_finish_frame(window,do_swap);
    }
    let drawn=0;
    if puppy_empty && !puppy_part_sketch_available() && !puppy_planes_available() && !puppy_drag_preview_active {drawn=1;}
    else if puppy_draft && puppy_draft_3d {
        puppy_draft_cam_ptr=camera;puppy_draft_cam_dist=distance;
        drawn=puppy_bind_camera(camera,distance,0,0);
        if drawn {drawn=puppy_sketch_ctx_draw_solids(0);}
        if drawn {drawn=puppy_planes_draw();}
        if drawn {drawn=puppy_sketch_ctx_draw_sketches();}
        if drawn {drawn=puppy_draw_draft();}
    }
    else if puppy_draft {
        if puppy_sketch_ctx_has_geometry() && !puppy_reader_report && !puppy_loft_open {
            drawn=puppy_sketch_ctx_bind_2d_camera() && puppy_sketch_ctx_draw_solids(1) && puppy_sketch_ctx_draw_sketches();
        }else {drawn=1;}
        if drawn {drawn=puppy_draw_draft();}
    }
    else if puppy_sketch {drawn=puppy_draw_sketch(w,h);}
    else {
        let sel_a=puppy_first;let sel_b=puppy_last;
        if puppy_props_open || puppy_capture_clean {sel_a=0;sel_b=0;}
        if !puppy_bind_camera(camera,distance,sel_a,sel_b) {return 0;}
        if puppy_empty {drawn=puppy_draw_face_selection();}
        else if puppy_edge_kind && puppy_edge_preview_count {drawn=puppy_edge_draw_preview() && puppy_draw_face_selection();}
        else {drawn=puppy_draw_occurrences() && puppy_draw_face_selection_fills() && puppy_pcb3d_draw_scene() && puppy_draw_face_selection_edges() && puppy_draw_harness();}
        if drawn && puppy_capture_grid {drawn=puppy_capture_draw_grid();}
        if drawn {drawn=puppy_draw_drag_preview();}
        if drawn && puppy_capture_sketches!=0 {drawn=puppy_part_sketch_draw();}
        if drawn && puppy_capture_planes!=0 {drawn=puppy_planes_draw();}
        if drawn && puppy_mating {drawn=puppy_mate_draw_3d();}
        if drawn && puppy_edge_kind {drawn=puppy_draw_lines(puppy_edge_mesh,2);}
        if drawn && puppy_capture_dims {drawn=puppy_capture_draw_dims_3d() && puppy_capture_draw_dims_badges(w,h,eye,distance);}
    }
    if puppy_capture_clean {return drawn && puppy_finish_frame(window,do_swap);}
    if puppy_reader_report {return drawn && puppy_toolbar_draw(w,h) && puppy_finish_frame(window,do_swap);}
    if puppy_step_input {return drawn && puppy_toolbar_draw(w,h) && puppy_cube_draw() && puppy_finish_frame(window,do_swap);}
    if drawn && puppy_draft && puppy_tool==-11 && !puppy_reader_report && !puppy_line_report && !puppy_patterns && !puppy_loft_open {
        drawn=puppy_dim_overlay_draw(w,h);
    }
    return drawn && puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_cube_draw() && puppy_mate_panel_draw(w,h) && puppy_props_panel_draw(w,h) && puppy_motion_panel_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
}
fn puppy_draw() {return puppy_draw_frame(1);}
fn puppy_view_close() {
    puppy_ui_framebuffer_free();
    puppy_dim_cleanup();
    puppy_history_close();puppy_history_diagnostic(0);puppy_vmenu_cleanup();puppy_design_drag_clear();puppy_asm_drag_clear();puppy_cdrag_clear();puppy_panel_resize_clear();
    if puppy_solved_assembly {puppy_drop(puppy_solved_assembly);puppy_solved_assembly=0;}
    if puppy_catalog {puppy_drop(puppy_catalog);puppy_catalog=0;}
    if puppy_folded_paths {puppy_drop(puppy_folded_paths);puppy_folded_paths=0;}
    puppy_search_focus(0);if puppy_search {puppy_drop(puppy_search);puppy_search=0;}
    if puppy_toolbar_context {tf_context_free(puppy_toolbar_context);}
    puppy_mate_close_resources();puppy_props_close_resources();puppy_motion_close_resources();puppy_netlist_close_resources();puppy_sch_close_resources();puppy_pcb_close_resources();puppy_pcb3d_close_resources();puppy_bom_close_resources();puppy_mrc_reset_ui();puppy_bin_gpu_cache_clear();render_mesh_close(puppy_first_marker);render_mesh_close(puppy_second_marker);
    if puppy_edge_kind {puppy_edge_close();}render_mesh_close(puppy_edge_mesh);render_mesh_close(puppy_edge_preview_mesh);
    puppy_planes_close();
    puppy_sketch_ctx_close();
    if puppy_draft_frame {syscall(11,puppy_draft_frame,96,0,0,0,0);puppy_draft_frame=0;}
    render_mesh_close(puppy_part_sketch_mesh);render_mesh_close(puppy_drag_preview_mesh);puppy_drag_preview_mesh=0;puppy_col_free();puppy_face_close();
    puppy_extrusion_view_close();
    if puppy_sketch_material {render_material_close(puppy_sketch_material);puppy_sketch_material=0;}
    if puppy_toolbar_quad {render_material_close(puppy_toolbar_quad);puppy_toolbar_quad=0;}
    if puppy_cube_quad {render_material_close(puppy_cube_quad);puppy_cube_quad=0;}
    puppy_capture_close();
    render_mesh_close(puppy_harness_mesh);render_mesh_close(puppy_sketch_mesh);render_mesh_close(puppy_surface);render_material_close(puppy_material);
    render_close(puppy_device);gui_quit();return 0;
}
