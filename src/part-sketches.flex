// Cached world-space strokes for the Part workspace. Sketch edits continue
// to use the separate 2D canvas and its own fitting and hit testing.
global puppy_part_sketch_mesh=0;
global puppy_part_sketch_dirty=1;
global puppy_part_sketch_lines=0;
global puppy_part_sketch_points=0;
global puppy_part_sketch_bounds=0;

fn puppy_part_sketch_available() {
    return !puppy_sketch && !puppy_step_input && !puppy_reader_report && !puppy_part_sketch_dirty
        && (puppy_part_sketch_lines || puppy_part_sketch_points);
}
fn puppy_camera_available() {
    if puppy_pcb3d_active() {return 1;}
    if puppy_netlist_open || puppy_sch_open || (puppy_pcb_open && !puppy_pcb_view_3d) {return 0;}
    return (!puppy_sketch && (!puppy_empty || puppy_part_sketch_available() || puppy_planes_available()))
        || (puppy_draft && puppy_draft_3d);
}
fn puppy_part_sketch_upload(project) {
    puppy_part_sketch_dirty=0;puppy_part_sketch_lines=0;puppy_part_sketch_points=0;
    puppy_hover_free_skverts();
    let part=cad_project_part(project);if !part {return 1;}
    let ids=puppy_part_sketch_ids(part);if !cg_count(ids) {return 1;}
    let paths=cad_project_world_sketch_paths(project,ids);
    // Keep the evaluated model and history available if a sketch has errors.
    if !paths || !cg_count(paths) {return 1;}
    puppy_hover_cache_skverts(paths);puppy_hover_cache_skedges(paths);
    let low=puppy_part_sketch_bounds;let high=low+24;let k=0;
    while k<24 {store64(low+k,500000001);store64(high+k,-500000001);k=k+8;}
    let lines=m_buffer();let markers=m_buffer();let i=0;
    while i<cg_count(paths) {
        let path=cg_at(paths,i);let points=load64(path);
        let rgb=0x8ad7e8;if cad_sketch_is_construction(load64(path+16)) {rgb=0x829aa3;}
        let count=cg_count(points);
        if count==1 {puppy_path_vertex(markers,cg_at(points,0),rgb,low,high);}
        if count>1 {
            let segments=count-1+load64(path+8);let j=0;
            while j<segments {
                puppy_path_vertex(lines,cg_at(points,j),rgb,low,high);
                puppy_path_vertex(lines,cg_at(points,(j+1)%count),rgb,low,high);
                j=j+1;
            }
        }
        i=i+1;
    }
    let line_count=load64(lines+8)/16;let point_count=load64(markers+8)/16;
    if !line_count && !point_count {return 1;}
    if point_count {m_append(lines,m_data(markers),point_count*16);}
    if !puppy_part_sketch_mesh {puppy_part_sketch_mesh=puppy_colored_mesh();}
    if !render_mesh_upload(puppy_part_sketch_mesh,m_data(lines),line_count+point_count,0x88e4) {return 0;}
    puppy_part_sketch_lines=line_count;puppy_part_sketch_points=point_count;
    if puppy_empty {
        let ph=puppy_planes_half;if ph<=0 {ph=50000000;}
        let k=0;
        while k<24 {
            let a=load64(low+k);let b=load64(high+k);
            if -ph<a {store64(low+k,-ph);}
            if ph>b {store64(high+k,ph);}
            k=k+8;
        }
        puppy_frame_bounds(low,high);puppy_zoom=280;gui__zero(puppy_pan,24);
    }
    return 1;
}
fn puppy_part_sketch_fit() {
    if !puppy_part_sketch_available() {
        if !puppy_empty {puppy_frame_bounds(puppy_mesh_bounds,puppy_mesh_bounds+24);}
        else if puppy_planes_available() {puppy_planes_fit();}
        return 1;
    }
    let low=m_take(24);let high=m_take(24);let k=0;
    let ph=puppy_planes_half;if ph<=0 {ph=50000000;}
    while k<24 {
        let a=load64(puppy_part_sketch_bounds+k);let b=load64(puppy_part_sketch_bounds+24+k);
        if !puppy_empty {
            let solid_low=load64(puppy_mesh_bounds+k);let solid_high=load64(puppy_mesh_bounds+24+k);
            if solid_low<a {a=solid_low;}if solid_high>b {b=solid_high;}
        }else if puppy_planes_available() {
            if -ph<a {a=-ph;}
            if ph>b {b=ph;}
        }
        store64(low+k,a);store64(high+k,b);k=k+8;
    }
    puppy_frame_bounds(low,high);return 1;
}
fn puppy_part_sketch_draw() {
    if !puppy_part_sketch_available() {return 1;}
    let ok=puppy_draw_wire(puppy_part_sketch_mesh,2,1,0,puppy_part_sketch_lines);
    if !ok || !puppy_part_sketch_points {return ok;}
    render_point_size(puppy_device,1);
    ok=puppy_draw_wire(puppy_part_sketch_mesh,2,0,puppy_part_sketch_lines,puppy_part_sketch_points);
    render_point_size(puppy_device,0);return ok;
}
fn puppy_part_sketch_pick_edge_ids(project,x,y) {
    let part=cad_project_part(project);if !part {return 0;}
    let ids=puppy_part_sketch_ids(part);if !cg_count(ids) {return 0;}
    let paths=cad_project_world_sketch_paths(project,ids);
    if !paths {cg_error=0;return 0;}
    let h=gui_height(load64(puppy_device));if h<1 {return 0;}
    let ray=puppy_ray(x,y);if !ray {cg_error=0;return 0;}
    let origin=load64(ray);let dir=cg_normal(load64(ray+8));if !dir {cg_error=0;return 0;}
    let distance=puppy_radius*puppy_zoom/100+2;
    let best=0;let best_along=0x7fffffffffffffff;let best_d2=0x7fffffffffffffff;
    let i=0;
    while i<cg_count(paths) {
        let path=cg_at(paths,i);let list=load64(path);let n=cg_count(list);
        if n>1 {
            let segs=n-1+load64(path+8);let j=0;
            while j<segs {
                let a=cg_at(list,j);let b=cg_at(list,(j+1)%n);
                if puppy_edge_seg_length_nm(a,b)>0 {
                    let hit=puppy_edge_ray_seg_hit(a,b,origin,dir,8,h,distance);
                    if hit {
                        let d2=load64(hit);let along=load64(hit+8);let p=load64(hit+16);
                        if !best || along+80<best_along || (along<=best_along+80 && d2<best_d2) {
                            if puppy_empty || puppy_hover_vertex_visible(p,origin,dir) {
                                best=load64(path+16);best_along=along;best_d2=d2;
                            }
                        }
                    }
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    cg_error=0;
    if !best {return 0;}
    return cg_v(j_string(best,"sketchId"),j_string(best,"id"),0);
}
fn puppy_part_sketch_pick_vert_ids(project,vx,vy,vz) {
    let part=cad_project_part(project);if !part {return 0;}
    let ids=puppy_part_sketch_ids(part);if !cg_count(ids) {return 0;}
    let paths=cad_project_world_sketch_paths(project,ids);
    if !paths {cg_error=0;return 0;}
    let i=0;
    while i<cg_count(paths) {
        let path=cg_at(paths,i);let list=load64(path);let n=cg_count(list);let j=0;
        while j<n {
            let p=cg_at(list,j);
            if cg_abs(load64(p)-vx)<=5000 && cg_abs(load64(p+8)-vy)<=5000 && cg_abs(load64(p+16)-vz)<=5000 {
                let ent=load64(path+16);cg_error=0;
                return cg_v(j_string(ent,"sketchId"),j_string(ent,"id"),0);
            }
            j=j+1;
        }
        i=i+1;
    }
    cg_error=0;return 0;
}
