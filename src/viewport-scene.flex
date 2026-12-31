// The retained scene contains evaluated CAD occurrences, in the same order
// as the precise picking ranges. Geometry changes replace it. A different
// camera, selection, pose, visibility mask or lighting preset never does.
import "engine/viewport.flex";

global puppy_scene=0;
// Per occurrence: node ID and the whole-mm displacement from a shared mesh.
global puppy_scene_nodes=0;
global puppy_scene_count=0;
global puppy_scene_light=-1;
// The filtered reflection map belongs to the editor, across model rebuilds.
global puppy_studio_atlas=0;
global puppy_scene_drawn=0;
global puppy_scene_unavailable=0;
global puppy_studio=0;
global puppy_capture_studio=-1;

fn puppy_studio_active() {
    if puppy_capture_studio>=0 {return puppy_capture_studio;}
    return puppy_studio;
}
fn puppy_background_light() {
    if puppy_custom_bg {return puppy_custom_bg_light;}
    return puppy_studio_active();
}
fn puppy_set_studio(studio) {
    puppy_studio=studio!=0;
    puppy_ed_dirty=1;
    return 1;
}
fn puppy_scene_drop() {
    if puppy_scene {puppy_scene=engine_viewport_close(puppy_scene);}
    if puppy_scene_nodes {puppy_scene_nodes=engine_buffer_free(puppy_scene_nodes,puppy_scene_count*32);}
    puppy_scene_count=0;puppy_scene_light= -1;puppy_scene_drawn=0;puppy_scene_unavailable=0;
    return 1;
}

fn puppy_scene_material(e,vertex) {
    let rgb=(load8(vertex+12)<<16)|(load8(vertex+13)<<8)|load8(vertex+14);
    // Material IDs come from puppy_mat_id_from_name. Keep authored colours
    // and solid silhouettes even for the acrylic/glass editing material.
    let kind=255-load8(vertex+15);
    if kind==1 {return engine_pbr(e,rgb,620,345,135,0,0);}
    if kind==2 {return engine_pbr(e,rgb,715,315,95,0,0);}
    if kind==3 || kind==4 {return engine_pbr(e,rgb,800,280,120,0,0);}
    if kind==5 {return engine_pbr(e,rgb,0,490,100,0,0);}
    if kind==6 {return engine_pbr(e,rgb,0,660,30,0,0);}
    if kind==7 {return engine_pbr(e,rgb,0,740,0,0,0);}
    if kind==8 {return engine_pbr(e,rgb,0,580,80,0,0);}
    if kind==9 {return engine_pbr(e,rgb,0,180,560,0,0);}
    return engine_pbr(e,rgb,40,540,45,0,0);
}

fn puppy_scene_mesh(e,verts,count,scratch) {
    // SDK vertex layout is float3 position, float3 normal, float2 UV.
    // Carry all six float32 values through unchanged, including sub-mm detail.
    let i=0;
    while i<count {
        let v=verts+28*i;let p=scratch+32*i;
        store64(p,load64(v));
        store64(p+8,(load64(v+8)&0xffffffff)|(load64(v+16)<<32));
        store64(p+16,load64(v+20));store64(p+24,0);
        i=i+1;
    }
    let mesh=engine_mesh(e,scratch,count);
    if !mesh || !engine_lod(e,mesh,0,0) {return 0;}
    return mesh;
}

// Verify a candidate against the exact picking vertices, including winding
// and all corner normals. Equal triangle counts alone say nothing about shape.
// Fractional offsets, missing triangles and rotated copies keep their own mesh.
fn puppy_scene_translation(a,b,count,out) {
    let ta=puppy_hover_tris+a*24;let tb=puppy_hover_tris+b*24;
    let va=puppy_last_gpu_buf+a*28;let vb=puppy_last_gpu_buf+b*28;
    let p=puppy_hover_verts+24*load64(ta);let q=puppy_hover_verts+24*load64(tb);
    let x=load64(p)-load64(q);let y=load64(p+8)-load64(q+8);let z=load64(p+16)-load64(q+16);
    if x%1000000 || y%1000000 || z%1000000 {return 0;}
    let i=0;
    while i<count {
        let k=0;
        while k<24 {
            p=puppy_hover_verts+24*load64(ta+k);q=puppy_hover_verts+24*load64(tb+k);
            if load64(p)-load64(q)!=x || load64(p+8)-load64(q+8)!=y || load64(p+16)-load64(q+16)!=z ||
               load64(va+16)!=load64(vb+16) || load64(va+20)!=load64(vb+20) {return 0;}
            va=va+28;vb=vb+28;k=k+8;
        }
        ta=ta+72;tb=tb+72;i=i+3;
    }
    store64(out,x/1000000);store64(out+8,y/1000000);store64(out+16,z/1000000);
    return 1;
}

fn puppy_scene_part(e,node,first,count,hints,scratch) {
    let verts=puppy_last_gpu_buf+first*28;
    let mat=puppy_scene_material(e,verts);if !mat {return 0;}
    let mesh=0;let hint=0;
    if hints {
        hint=hints+(count%257)*24;
        if load64(hint)==count && puppy_scene_translation(first,load64(hint+8),count,node+8) {
            mesh=load64(hint+16);
        }
    }
    if !mesh {
        mesh=puppy_scene_mesh(e,verts,count,scratch);if !mesh {return 0;}
        if hint {store64(hint,count);store64(hint+8,first);store64(hint+16,mesh);}
    }
    let id=engine_add(e,0,mesh,mat);store64(node,id);
    return id && engine_position(e,id,load64(node+8),load64(node+16),load64(node+24));
}

fn puppy_scene_build(w,h) {
    let n=puppy_vis_mask_n;
    if !puppy_last_gpu_buf || !puppy_vis_ranges || n<1 || n>65535 {return 0;}
    let i=0;let largest=0;
    while i<n {
        let r=puppy_vis_ranges+i*16;let start=load64(r);let count=load64(r+8);
        if count<0 || count%3 || count>3145728 || start<0 || start>puppy_last_gpu_verts-count {return 0;}
        if count>largest {largest=count;}
        i=i+1;
    }
    if !largest {return 0;}
    let e=engine_viewport_open(puppy_device,w,h,n);if !e {return 0;}
    puppy_scene=e;puppy_scene_count=n;
    engine_profile(e,ENGINE_FULL,16667);
    engine_limits(e,0,0,536870912,60);
    puppy_scene_nodes=engine_buffer(n*32);if !puppy_scene_nodes {return 0;}
    let hints=0;
    if n>1 && puppy_hover_complete && puppy_hover_verts && puppy_hover_tris && puppy_hover_tri_count*3==puppy_last_gpu_verts {
        hints=gui__zero(m_take(257*24),257*24);
    }
    let scratch=engine_buffer(largest*32);if !scratch {return 0;}
    i=0;
    while i<n {
        let r=puppy_vis_ranges+i*16;let count=load64(r+8);
        if count && !puppy_scene_part(e,puppy_scene_nodes+i*32,load64(r),count,hints,scratch) {
            engine_buffer_free(scratch,largest*32);return 0;
        }
        i=i+1;
    }
    engine_buffer_free(scratch,largest*32);return 1;
}

// Fixed world lighting. Size the softboxes to the whole model, so orbiting
// and zooming do not move a light or change exposure.
fn puppy_scene_lighting(e,studio) {
    let rgb=0x141d21;
    if studio {rgb=0xeef1f5;}
    if puppy_custom_bg {rgb=(puppy_custom_bg_r<<16)|(puppy_custom_bg_g<<8)|puppy_custom_bg_b;}
    engine_background(e,rgb);
    if puppy_scene_light==studio {return 1;}
    puppy_scene_light=studio;
    if !studio {
        engine_clear_environment(e);
        engine_sun(e,180000,-530000,840000,645,715);
        engine_sun_colour(e,0xffffff);engine_sun_radius(e,0);
        engine_effects(e,0,0,1100);
        let i=0;while i<3 {engine_emitter(e,i,0,0,0,0,0,0,0);i=i+1;}
        return 1;
    }
    let c=puppy_mesh_bounds;let r=1;let i=0;
    while i<24 {
        let half=(load64(c+24+i)-load64(c+i))/2000000;
        if half>r {r=half;}
        i=i+8;
    }
    r=puppy_limit(r,4,10000000);
    let x=(load64(c)+load64(c+24))/2000000;
    let y=(load64(c+8)+load64(c+32))/2000000;
    let z=(load64(c+16)+load64(c+40))/2000000;
    if !puppy_studio_atlas {puppy_studio_atlas=engine_environment_bake(0,0,0);}
    if puppy_studio_atlas {engine_environment_apply(e,puppy_studio_atlas);}
    engine_sun(e,180000,-530000,840000,420,925);
    engine_sun_colour(e,0xfff8ef);engine_sun_radius(e,48);
    engine_effects(e,ENGINE_SHADOW|ENGINE_POST,1536,1100);
    engine_softbox(e,0,x+r*3,y-r*3/4,z+r*2,x,y,z,r*3,r,15000,0xdbeaff,r*7,95);
    engine_softbox(e,1,x-r*2,y+r/2,z+r*3,x,y,z,r*5/2,r*2/3,-18000,0xffefd9,r*7,65);
    engine_softbox(e,2,x-r/3,y-r*3,z+r/4,x,y,z,r*5/2,r*3/4,0,0xe2edff,r*6,52);
    return 1;
}

fn puppy_scene_update(e,first,last) {
    let end=puppy_visible_first+puppy_visible_count;
    let entry=0;
    if puppy_definition && !puppy_props_open {entry=pc_first(j_parse(puppy_catalog+24));}
    let shift=0;let turn=0;
    if puppy_asm_drag_id && puppy_moved && (puppy_asm_drag_dx || puppy_asm_drag_dy || puppy_asm_drag_dz) {
        shift=ca_identity();
        store64(shift+72,puppy_asm_drag_dx);store64(shift+80,puppy_asm_drag_dy);store64(shift+88,puppy_asm_drag_dz);
    }else if puppy_draw_ranges && puppy_angle!=puppy_home {
        turn=puppy_cables_rodrigues_pose(puppy_arc,puppy_arc+72,puppy_angle-puppy_home);
    }
    let composed=m_take(96);let i=0;
    while i<puppy_scene_count {
        let node=puppy_scene_nodes+i*32;let id=load64(node);
        if id {
            let range=puppy_vis_ranges+i*16;let start=load64(range);
            let flags=0;let pose=0;
            if start<puppy_visible_first || start>=end || (puppy_vis_active && !load8(puppy_vis_mask+i)) {
                flags=ENGINE_HIDDEN;
            }else if puppy_definition {
                if entry && m_eq(j_string(entry,"part"),puppy_definition+24) {flags=ENGINE_SELECTED;}
            }else if start>=first && start<last {flags=ENGINE_SELECTED;}
            if shift {
                let moving=start>=puppy_asm_drag_first && start<puppy_asm_drag_first+puppy_asm_drag_count;
                if puppy_asm_drag_ranges && i*16<puppy_asm_drag_range_bytes {moving=load64(puppy_asm_drag_ranges+i*16+8);}
                if moving {pose=shift;}
            }else if puppy_cdrag_active && puppy_cdrag_draw && puppy_angle!=puppy_home && i<puppy_cdrag_pcount {
                if load64(puppy_cdrag_draw+i*48+8) {pose=puppy_cdrag_draw+puppy_cdrag_pcount*48+i*96;}
            }else if puppy_gpu_xform_active && puppy_gpu_xforms && i<puppy_gpu_xforms_n {
                if bytes_load32(puppy_gpu_xforms+i*32) {pose=puppy_gpu_xforms+puppy_gpu_xforms_n*32+i*96;}
            }else if turn && i*16<puppy_range_bytes && load64(puppy_draw_ranges+i*16+8) {pose=turn;}
            if pose && (load64(node+8) || load64(node+16) || load64(node+24)) {
                // Apply the world delta after the shared mesh displacement.
                // A rotation in millionths times mm yields nanometres.
                m_copy(composed,pose,72);let k=0;
                while k<24 {
                    let row=pose+3*k;
                    store64(composed+72+k,load64(pose+72+k)+load64(row)*load64(node+8)+
                        load64(row+8)*load64(node+16)+load64(row+16)*load64(node+24));
                    k=k+8;
                }
                pose=composed;
            }
            // Match the CAD tool's amber base colour. A grazing-angle rim
            // alone is hard to distinguish on a front-facing green plate.
            let tint= -1;if flags&ENGINE_SELECTED {tint=0xfab047;}
            if !engine_flags(e,id,flags) || !engine_tint(e,id,tint) || !engine_viewport_pose(e,id,pose) {return 0;}
        }
        if entry {entry=load64(entry+24);}
        i=i+1;
    }
    return 1;
}

fn puppy_scene_submit(first,last) {
    let w=render_view_width(puppy_view);let h=render_view_height(puppy_view);
    if !puppy_scene && !puppy_scene_build(w,h) {return 0;}
    let e=puppy_scene;
    let view=m_take(render_view_bytes());m_copy(view,puppy_view,render_view_bytes());
    // The orbit matrix is already fitted. Only normalize the basis used by
    // the engine's culler, keeping the editor's projection and ray unchanged.
    if !render_basis_orthonormalize(render_view_basis(view)) || !engine_resize(e,w,h) || !engine_view(e,view) {return 0;}
    puppy_scene_lighting(e,puppy_studio_active());
    let i=0;
    while i<PUPPY_SEC3D_MAX {
        let s=puppy_sec3d_slot(i);
        if puppy_sec3d_active && s && load64(s) {
            if !engine_viewport_clip(e,i,1,load64(s+32),load64(s+40),load64(s+48),puppy_sec3d_slot_dist_nm(s)) {return 0;}
        }else if !engine_viewport_clip(e,i,0,0,0,0,0) {return 0;}
        i=i+1;
    }
    return puppy_scene_update(e,first,last) && engine_viewport_draw(e);
}

// Specialist passes address the original flat vertex ranges. Upload their
// buffer on first use, leaving ordinary viewport frames with one GPU copy.
fn puppy_surface_ensure() {
    if !puppy_surface_pending || puppy_motion_cpu_dirty {return 1;}
    if !render_mesh_upload(puppy_surface,puppy_last_gpu_buf,puppy_last_gpu_verts,0x88e4) {return 0;}
    puppy_surface_pending=0;
    return 1;
}

fn puppy_draw_model(first,last) {
    // A drive simulation can deform individual vertices outside a rigid pose.
    if !puppy_motion_cpu_dirty && !veh_drive_state() && !puppy_scene_unavailable {
        let mark=m_mark();
        let ok=puppy_scene_submit(first,last);
        m_reset(mark);
        if ok {
            puppy_scene_drawn=1;
            return puppy_bind_camera(first,last) && puppy_sec3d_apply_clip(1);
        }
        puppy_scene_drop();puppy_scene_unavailable=1;
        if !render_begin(puppy_device,0,render_view_width(puppy_view),render_view_height(puppy_view)) {return 0;}
        puppy_clear_viewport();
        if !puppy_bind_camera(first,last) || !puppy_sec3d_apply_clip(1) {return 0;}
    }
    return puppy_surface_ensure() && puppy_draw_occurrences();
}

fn puppy_scene_status() {
    let info=j_object();let mode="design";if puppy_studio_active() {mode="studio";}
    cg_j_text(info,"preset",mode);
    j_add(info,"retained",j_new(5,puppy_scene_drawn));
    if puppy_scene_drawn {
        let e=puppy_scene;
        cg_j_int(info,"parts",engine_count(e));cg_j_int(info,"visible",engine_stat(e,ENGINE_VISIBLE));
        cg_j_int(info,"geometryBytes",engine_stat(e,ENGINE_GEOMETRY_BYTES));
        cg_j_int(info,"instanceBytes",engine_stat(e,ENGINE_INSTANCE_BYTES));
        cg_j_int(info,"transforms",engine_stat(e,ENGINE_TRANSFORMS));
        cg_j_int(info,"draws",engine_stat(e,ENGINE_DRAW_CALLS));
        cg_j_int(info,"shadowUpdates",engine_stat(e,ENGINE_SHADOW_UPDATES));
    }
    return info;
}
