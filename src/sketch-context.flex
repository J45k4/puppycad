// Earlier-feature 3D context (solids and visible sketches strictly above the
// currently edited sketch) rendered behind both 2D and 3D sketch views.
global puppy_sketch_ctx_dirty=1;
global puppy_sketch_ctx_solid_mesh=0;
global puppy_sketch_ctx_solid_count=0;
global puppy_sketch_ctx_wire_mesh=0;
global puppy_sketch_ctx_wire_lines=0;
global puppy_sketch_ctx_wire_points=0;
global puppy_sketch_ctx_radius=60;
global puppy_sketch_ctx_mirrored=0;
global puppy_sketch_ctx_part_id=0;
global puppy_sketch_ctx_sketch_id=0;
global puppy_sketch_ctx_frame_ready=0;

fn puppy_sketch_ctx_invalidate() {
    puppy_sketch_ctx_dirty=1;
    return 1;
}
fn puppy_sketch_ctx_clear_ids() {
    if puppy_sketch_ctx_part_id {puppy_drop(puppy_sketch_ctx_part_id);puppy_sketch_ctx_part_id=0;}
    if puppy_sketch_ctx_sketch_id {puppy_drop(puppy_sketch_ctx_sketch_id);puppy_sketch_ctx_sketch_id=0;}
    return 1;
}
fn puppy_sketch_ctx_reset() {
    puppy_sketch_ctx_solid_count=0;
    puppy_sketch_ctx_wire_lines=0;
    puppy_sketch_ctx_wire_points=0;
    puppy_sketch_ctx_radius=60;
    puppy_sketch_ctx_mirrored=0;
    puppy_sketch_ctx_frame_ready=0;
    return 1;
}
fn puppy_sketch_ctx_has_geometry() {
    return puppy_sketch_ctx_frame_ready
        && (puppy_sketch_ctx_solid_count || puppy_sketch_ctx_wire_lines || puppy_sketch_ctx_wire_points);
}
fn puppy_sketch_ctx_above(part,sketch_id,earlier_sketches) {
    let nodes=pc_nodes(part);
    let tree=puppy_part_tree(part);
    let ordered=j_get(tree,"orderedNodeIds");
    let feat_count=0;let found=0;
    let seen=j_object();
    let ref=pc_first(ordered);
    while ref && !found {
        let id=j_value(ref);
        let node=pc_find(nodes,id);
        if node && !j_get(seen,id) {
            cg_j_int(seen,id,1);
            if m_eq(id,sketch_id) {found=1;}
            else {
                if pc_model_feature(node) {feat_count=feat_count+1;}
                else if m_eq(j_string(node,"type"),"sketch") {cg_push(earlier_sketches,id);}
            }
        }
        ref=load64(ref+24);
    }
    if !found {
        store64(earlier_sketches,0);
        feat_count=0;
        let row=pc_first(nodes);
        while row && !m_eq(j_string(row,"id"),sketch_id) {
            if pc_model_feature(row) {feat_count=feat_count+1;}
            else if m_eq(j_string(row,"type"),"sketch") {cg_push(earlier_sketches,j_string(row,"id"));}
            row=load64(row+24);
        }
    }
    let bar=j_get(tree,"rollbackIndex");
    if bar && j_kind(bar)==1 {
        let b=j_value(bar);
        if b>=0 && b<feat_count {feat_count=b;}
    }
    return feat_count;
}
fn puppy_sketch_ctx_stage(project,feat_count) {
    let copy=project;
    let part=cad_project_part(copy);
    if j_kind(puppy_part_tree(part))!=4 {
        copy=j_parse(j_encode(project));
        part=cad_project_part(copy);
        let data=j_get(part,"data");
        if j_kind(data)!=4 {return 0;}
        cg_j_set(data,"tree",j_object());
    }
    let stage=cad_project_roll_to(copy,feat_count);
    if !stage {cg_error=0;return 0;}
    return stage;
}
fn puppy_sketch_ctx_update_mirrored() {
    let u=puppy_draft_frame+24;let v=puppy_draft_frame+48;let n=puppy_draft_frame+72;
    let u6=cg_v(load64(u)/1000,load64(u+8)/1000,load64(u+16)/1000);
    let v6=cg_v(load64(v)/1000,load64(v+8)/1000,load64(v+16)/1000);
    let c=m_take(24);
    render_cross(c,u6,v6);
    let det=(load64(c)*(load64(n)/1000)+load64(c+8)*(load64(n+8)/1000)+load64(c+16)*(load64(n+16)/1000))/1000000;
    puppy_sketch_ctx_mirrored=det<0;
    return 1;
}
fn puppy_sketch_ctx_resolve_face(part,target) {
    if !part {return 0;}
    cg_begin();
    let sources=cg_array();
    pc_walk_features(part,sources,cg_array());
    let frame=0;
    if !cg_error {
        let source=pc_find_source(sources,j_string(target,"sourceId"));
        let number=pc_face_number(target);
        if source && number && number<=pc_source_face_count(source) {frame=pc_source_frame(source,number);}
    }
    cg_error=0;
    return frame;
}
fn puppy_sketch_ctx_resolve_frame(part,sketch,stage_part) {
    puppy_draft_ensure_frame();
    let frame=0;
    if part && sketch {
        let nodes=pc_nodes(part);
        let target=pc_find(nodes,j_string(sketch,"targetId"));
        let kind=j_string(target,"type");
        if m_eq(kind,"referencePlane") {
            frame=pc_reference_frame(j_string(target,"plane"));
        }else if m_eq(kind,"face") {
            frame=puppy_sketch_ctx_resolve_face(stage_part,target);
            if !frame {frame=puppy_sketch_ctx_resolve_face(part,target);}
        }else if m_len(j_string(sketch,"plane")) {
            frame=pc_reference_frame(j_string(sketch,"plane"));
        }
    }
    if !frame {frame=pc_reference_frame("XY");}
    m_copy(puppy_draft_frame,load64(frame),24);
    m_copy(puppy_draft_frame+24,load64(frame+8),24);
    m_copy(puppy_draft_frame+48,load64(frame+16),24);
    m_copy(puppy_draft_frame+72,load64(frame+24),24);
    puppy_sketch_ctx_update_mirrored();
    puppy_sketch_ctx_frame_ready=1;
    return 1;
}
fn puppy_sketch_ctx_upload_solids(project,mesh) {
    let low=cg_v(0,0,0);let high=cg_v(0,0,0);
    let vertices=puppy_mesh_vertices(mesh,low,high);
    if !vertices {return 0;}
    let size=0;let k=0;
    while k<24 {
        let d=load64(high+k)-load64(low+k);
        if d>size {size=d;}
        k=k+8;
    }
    let rad=(size+999999)/1000000;
    if rad<1 {rad=1;}
    puppy_sketch_ctx_radius=rad;
    let triangles=j_integer(mesh,"triangles");
    if triangles<=0 {return 1;}
    let data=m_take(triangles*84);let at=0;let corner=0;
    let part=pc_first(j_get(mesh,"parts"));
    while part {
        let rgb=puppy_part_rgb_in(project,part);
        let mat_id=puppy_part_mat_in(project,part);
        let id=pc_first(j_get(part,"triangles"));
        while id {
            m_copy(data+at,vertices+j_value(id)*12,12);
            puppy_vertex_color_mat(data+at,rgb,mat_id);
            gui__zero(data+at+16,12);
            at=at+28;corner=corner+1;id=load64(id+24);
        }
        part=load64(part+24);
    }
    if !corner {return 1;}
    if !puppy_sketch_ctx_solid_mesh {puppy_sketch_ctx_solid_mesh=puppy_shaded_mesh();}
    if !puppy_sketch_ctx_solid_mesh || !render_mesh_upload(puppy_sketch_ctx_solid_mesh,data,corner,0x88e4) {return 0;}
    puppy_sketch_ctx_solid_count=corner;
    return 1;
}
fn puppy_sketch_ctx_upload_sketches(stage,earlier_sketches) {
    let stage_part=cad_project_part(stage);
    if !stage_part {return 1;}
    let nodes=pc_nodes(stage_part);
    let used=puppy_part_used_sketches(stage_part);
    let visible_ids=cg_array();
    let i=0;
    while i<cg_count(earlier_sketches) {
        let sid=cg_at(earlier_sketches,i);
        let sk=pc_find(nodes,sid);
        if sk && puppy_sketch_displayed(stage_part,sk,used) {cg_push(visible_ids,sid);}
        i=i+1;
    }
    if !cg_count(visible_ids) {return 1;}
    let paths=cad_project_world_sketch_paths(stage,visible_ids);
    if !paths || !cg_count(paths) {cg_error=0;return 1;}
    let low=m_take(24);let high=m_take(24);let k=0;
    while k<24 {store64(low+k,500000001);store64(high+k,-500000001);k=k+8;}
    let lines=m_buffer();let markers=m_buffer();
    i=0;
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
    if !puppy_sketch_ctx_wire_mesh {puppy_sketch_ctx_wire_mesh=puppy_colored_mesh();}
    if !puppy_sketch_ctx_wire_mesh || !render_mesh_upload(puppy_sketch_ctx_wire_mesh,m_data(lines),line_count+point_count,0x88e4) {return 0;}
    puppy_sketch_ctx_wire_lines=line_count;
    puppy_sketch_ctx_wire_points=point_count;
    return 1;
}
fn puppy_sketch_ctx_sync(project) {
    if !puppy_draft || puppy_reader_report || puppy_step_input || puppy_extrusion_view_active || puppy_loft_open {return 1;}
    let part=cad_project_part(project);
    let sketch=puppy_draft_sketch(project);
    if !part || !sketch || pc_legacy_solid_part(part) || cad_project_is_studio(project) {
        puppy_sketch_ctx_reset();puppy_sketch_ctx_dirty=0;
        return 1;
    }
    let pid=j_string(part,"id");let sid=j_string(sketch,"id");
    if !puppy_sketch_ctx_dirty && puppy_sketch_ctx_part_id && puppy_sketch_ctx_sketch_id
        && m_eq(pid,puppy_sketch_ctx_part_id+24) && m_eq(sid,puppy_sketch_ctx_sketch_id+24) {
        return 1;
    }
    puppy_sketch_ctx_clear_ids();
    if m_len(pid) {puppy_sketch_ctx_part_id=puppy_snapshot(pid);}
    if m_len(sid) {puppy_sketch_ctx_sketch_id=puppy_snapshot(sid);}
    puppy_sketch_ctx_reset();
    puppy_sketch_ctx_dirty=0;
    let earlier_sketches=cg_array();
    let feat_count=puppy_sketch_ctx_above(part,sid,earlier_sketches);
    let stage=puppy_sketch_ctx_stage(project,feat_count);
    let stage_part=0;
    if stage {stage_part=cad_project_part(stage);}
    puppy_sketch_ctx_resolve_frame(part,sketch,stage_part);
    if feat_count>0 && stage {
        let history=cad_project_feature_history(stage);
        if history && !j_get(history,"error") && j_get(history,"mesh") {
            puppy_sketch_ctx_upload_solids(project,j_get(history,"mesh"));
        }
        cg_error=0;
    }
    if cg_count(earlier_sketches) && stage {
        puppy_sketch_ctx_upload_sketches(stage,earlier_sketches);
        cg_error=0;
    }
    return 1;
}
fn puppy_sketch_ctx_bind_2d_camera() {
    let window=load64(puppy_device);
    let w=gui_width(window);let h=gui_height(window);
    if w<1 || h<1 || !puppy_draft_frame {return 1;}
    let sc=puppy_draft_scale;
    let o=puppy_draft_frame;let u=o+24;let v=o+48;let n=o+72;
    let camera=m_take(64);
    let k=0;
    while k<3 {
        let uk=load64(u+k*8)/1000;let vk=load64(v+k*8)/1000;let nk=load64(n+k*8);
        render_float(camera+k*16,uk*2*sc,w*1000000);
        render_float(camera+k*16+4,vk*2*sc,h*1000000);
        render_float(camera+k*16+8,-(nk/2),1000000000);
        render_float(camera+k*16+12,0,1);
        k=k+1;
    }
    render_float(camera+48,0,1);
    render_float(camera+52,-76,h);
    render_float(camera+56,0,1);
    render_float(camera+60,1,1);
    if !render_matrix(puppy_material,0,"camera",camera) {return 0;}
    let ortho=m_take(8);gui__zero(ortho,8);
    render_gl(puppy_device,"glUniform2fv",render_uniform(puppy_material,0,"ortho"),1,ortho,0,0,0);
    let shift=m_take(12);let eye_v=m_take(12);let r_v=m_take(12);let u_v=m_take(12);let f_v=m_take(12);
    k=0;
    while k<3 {
        let uk=load64(u+k*8)/1000;let vk=load64(v+k*8)/1000;let nk=load64(n+k*8)/1000;
        let center_nm=load64(o+k*8)+(puppy_draft_cx*uk+puppy_draft_cy*vk)/1000000;
        render_float(shift+k*4,center_nm,1000000000);
        render_float(eye_v+k*4,center_nm/1000+nk*100,1000000);
        render_float(r_v+k*4,load64(u+k*8),1000000000);
        render_float(u_v+k*4,load64(v+k*8),1000000000);
        render_float(f_v+k*4,-load64(n+k*8),1000000000);
        k=k+1;
    }
    render_gl(puppy_device,"glUniform3fv",render_uniform(puppy_material,0,"cameraPan"),1,shift,0,0,0);
    render_gl(puppy_device,"glUniform3fv",render_uniform(puppy_material,0,"camEye"),1,eye_v,0,0,0);
    render_gl(puppy_device,"glUniform3fv",render_uniform(puppy_material,0,"camRight"),1,r_v,0,0,0);
    render_gl(puppy_device,"glUniform3fv",render_uniform(puppy_material,0,"camUp"),1,u_v,0,0,0);
    render_gl(puppy_device,"glUniform3fv",render_uniform(puppy_material,0,"camFwd"),1,f_v,0,0,0);
    render_gl(puppy_device,"glUniform2i",render_uniform(puppy_material,0,"selection"),0,0,0,0,0);
    return 1;
}
fn puppy_sketch_ctx_draw_solids(use_2d_winding) {
    if !puppy_sketch_ctx_solid_count || !puppy_sketch_ctx_solid_mesh {return 1;}
    render_gl(puppy_device,"glUniform1i",render_uniform(puppy_material,0,"moving"),0,0,0,0,0);
    render_gl(puppy_device,"glUniform1i",render_uniform(puppy_material,0,"lineOverlay"),0,0,0,0,0);
    let flip=use_2d_winding && puppy_sketch_ctx_mirrored;
    if flip {render_gl(puppy_device,"glFrontFace",0x0900,0,0,0,0,0);}
    let ok=render_mesh_draw(puppy_sketch_ctx_solid_mesh,puppy_material,0,0,puppy_sketch_ctx_solid_count);
    if flip {render_gl(puppy_device,"glFrontFace",0x0901,0,0,0,0,0);}
    return ok;
}
fn puppy_sketch_ctx_draw_sketches() {
    if !puppy_sketch_ctx_wire_mesh || (!puppy_sketch_ctx_wire_lines && !puppy_sketch_ctx_wire_points) {return 1;}
    let ok=puppy_draw_wire(puppy_sketch_ctx_wire_mesh,2,1,0,puppy_sketch_ctx_wire_lines);
    if !ok || !puppy_sketch_ctx_wire_points {return ok;}
    render_gl(puppy_device,"glEnable",0x8642,0,0,0,0,0);
    ok=puppy_draw_wire(puppy_sketch_ctx_wire_mesh,2,0,puppy_sketch_ctx_wire_lines,puppy_sketch_ctx_wire_points);
    render_gl(puppy_device,"glDisable",0x8642,0,0,0,0,0);
    return ok;
}
fn puppy_sketch_ctx_close() {
    puppy_sketch_ctx_clear_ids();
    render_mesh_close(puppy_sketch_ctx_solid_mesh);puppy_sketch_ctx_solid_mesh=0;
    render_mesh_close(puppy_sketch_ctx_wire_mesh);puppy_sketch_ctx_wire_mesh=0;
    puppy_sketch_ctx_reset();
    return 1;
}
