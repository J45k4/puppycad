import "render";
import "toolbar.flex";
import "sketch-view.flex";
import "draft.flex";
import "viewport-input.flex";
import "objects.flex";
import "harness.flex";
import "cables.flex";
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
import "view-mode.flex";
import "physics-sim.flex";
import "netlist.flex";
import "schematic.flex";
import "pcb-silkfont.flex";
import "pcb.flex";
import "pcb-silk-solver.flex";
import "pcb-kicad-import.flex";
import "pcb-pdn.flex";
import "section.flex";
import "section-view.flex";
import "pcb-placer.flex";
import "pcb-autorouter.flex";
import "pcb-3d.flex";
import "bom.flex";
import "mass-properties.flex";
import "pcb-fab.flex";
import "mrc.flex";
import "mrc-viz.flex";
import "capture-overlays.flex";
import "capture-hud.flex";
import "simulation.flex";
import "sim-overlay.flex";

global puppy_headless_render=0;
global puppy_render_w=1280;
global puppy_render_h=800;

global puppy_studio_bg=0;
global puppy_embed_mode=0;
global puppy_custom_bg=0;
global puppy_custom_bg_r=20;
global puppy_custom_bg_g=29;
global puppy_custom_bg_b=33;
global puppy_embed_picked_name=0;
global puppy_web_str_buf=0;
global puppy_web_stage=0;
global puppy_vis_mask=0;
global puppy_vis_mask_n=0;
global puppy_vis_ranges=0;
global puppy_vis_active=0;
global puppy_pcb3d_scene_parts=0;
global puppy_pcb3d_scene_parts_n=0;

global puppy_device=0;
global puppy_empty=0;
global puppy_surface=0;
global puppy_material=0;
global puppy_orbit=0;
global puppy_view=0;
global puppy_center=0;
global puppy_cam_basis=0;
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
    if puppy_headless_render {
        puppy_device=render_open_headless(puppy_render_w,puppy_render_h,4);
    }else {
        puppy_device=render_open("PuppyCAD",960,640,GUI_RESIZABLE|GUI_HIGH_DPI);
    }
    if !puppy_device {return 0;}
    puppy_material=render_studio_material(puppy_device);
    if !puppy_material {return 0;}
    puppy_surface=puppy_shaded_mesh();
    puppy_orbit=render_orbit_init(m_take(render_orbit_bytes()),RENDER_UP_Z);
    puppy_view=render_view_init(m_take(render_view_bytes()));
    puppy_cam_basis=render_orbit_basis(puppy_orbit);
    puppy_center=render_orbit_center(puppy_orbit);
    puppy_pan=render_orbit_pan(puppy_orbit);
    puppy_arc=m_take(96);puppy_asm_drag_start_pt=m_take(24);
    puppy_sel_face_normal=m_take(24);puppy_sel_face_point=m_take(24);
    puppy_mesh_bounds=m_take(48);puppy_part_sketch_bounds=m_take(48);
    puppy_extrusion_view_init();
    return puppy_surface && puppy_toolbar_open() && puppy_sketch_open();
}
fn puppy_distance() {if !puppy_orbit {return 142;}return render_orbit_distance(puppy_orbit);}
fn puppy_radius_mm() {if !puppy_orbit {return 50;}return render_orbit_radius(puppy_orbit);}
fn puppy_zoom_val() {if !puppy_orbit {return 280;}return render_orbit_zoom(puppy_orbit);}
fn puppy_is_ortho() {if !puppy_orbit {return 0;}return render_orbit_ortho(puppy_orbit);}
fn puppy_sync_view(w,h) {if !puppy_orbit || !puppy_view {return 0;}return render_orbit_sync_view(puppy_orbit,puppy_view,w,h);}
fn puppy_frame_bounds(low,high) {
    if puppy_hinge || puppy_asm_drag_id || puppy_keep_camera {return 1;}
    return render_orbit_frame_bounds(puppy_orbit,low,high);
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
fn puppy_vis_clear() {
    if puppy_vis_mask {syscall(11,puppy_vis_mask,puppy_vis_mask_n,0,0,0,0);puppy_vis_mask=0;}
    if puppy_vis_ranges {syscall(11,puppy_vis_ranges,puppy_vis_mask_n*16,0,0,0,0);puppy_vis_ranges=0;}
    if puppy_pcb3d_scene_parts {syscall(11,puppy_pcb3d_scene_parts,puppy_pcb3d_scene_parts_n*24,0,0,0,0);puppy_pcb3d_scene_parts=0;}
    puppy_vis_mask_n=0;puppy_vis_active=0;puppy_pcb3d_scene_parts_n=0;puppy_gpu_xform_active=0;
    return 1;
}
fn puppy_upload(project,mesh) {
    puppy_vis_clear();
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
    let style=puppy_catalog_styles(project,parts);
    puppy_hover_cache_mesh(style,mesh,isolated);
    let triangles=j_integer(mesh,"triangles");
    let bytes=triangles*84;let data=0;let at=0;let corner=0;
    if bytes>=16777216 {
        data=alloc(bytes);if data<=0 {return 0;}
    }else {data=m_take(bytes);}
    puppy_visible_first=0;puppy_visible_count=triangles*3;
    puppy_first=0;puppy_last=0;puppy_face_clear();let part=pc_first(parts);
    while part {
        let rgb=puppy_parse_rgb(load64(style),0x66ad94);let mat_id=load64(style+8);
        if puppy_mrc_overlay_on {
            let ost=puppy_mrc_overlay_status(j_string(part,"id"),j_string(part,"name"));
            if ost==3 {rgb=0xff6b00;}
            else if ost==1 {rgb=0xe63946;}
            else if ost==2 {rgb=0xffd11a;}
            else {rgb=0x52606d;}
        }else if puppy_sov_color_on {
            rgb=puppy_sov_lookup_rgb(j_string(part,"id"),j_string(part,"name"),0x52606d);
        }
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
        let occurrence=load64(style+16);
        if !occurrence && instances {occurrence=pc_find(instances,j_string(part,"id"));}
        if j_get(occurrence,source_field) {cg_j_text(entry,"part",j_string(occurrence,source_field));}
        cg_j_int(entry,"first",start);cg_j_int(entry,"count",corner-start);
        j_add(entry,"bounds",j_parse(j_encode(j_get(part,"bounds"))));j_add(catalog,0,entry);
        if part==isolated {puppy_visible_first=start;puppy_visible_count=corner-start;}
        if puppy_pick_id && m_eq(puppy_pick_id+24,j_string(part,"id")) {puppy_first=start;puppy_last=corner;}
        part=load64(part+24);style=style+24;
    }
    let uploaded=render_mesh_upload(puppy_surface,data,corner,0x88e4);
    if uploaded {puppy_bin_gpu_cache_store(data,corner);}
    if bytes>=16777216 {syscall(11,data,bytes,0,0,0,0);}
    if !uploaded {return 0;}
    if puppy_solved_assembly {puppy_drop(puppy_solved_assembly);puppy_solved_assembly=0;}
    let assembly=j_get(mesh,"assembly");
    if assembly {puppy_solved_assembly=puppy_snapshot(j_encode(assembly));}
    if puppy_catalog {puppy_drop(puppy_catalog);}
    puppy_catalog=puppy_snapshot(j_encode(catalog));
    let pcount=cg_j_count(catalog);
    if pcount>0 {
        let vm=alloc(pcount);let vr=alloc(pcount*16);
        if vm>0 && vr>0 {
            let vi=0;let ventry=pc_first(catalog);
            while ventry && vi<pcount {
                store8(vm+vi,1);
                store64(vr+vi*16,j_integer(ventry,"first"));
                store64(vr+vi*16+8,j_integer(ventry,"count"));
                ventry=load64(ventry+24);vi=vi+1;
            }
            puppy_vis_mask=vm;puppy_vis_ranges=vr;puppy_vis_mask_n=pcount;puppy_vis_active=0;
        }else {
            if vm>0 {syscall(11,vm,pcount,0,0,0,0);}
            if vr>0 {syscall(11,vr,pcount*16,0,0,0,0);}
        }
        if puppy_pcb3d_scene_ranges {
            let pr_arr=j_parse(puppy_pcb3d_scene_ranges+24);
            let pn=cg_j_count(pr_arr);
            if pn>0 {
                let pb=alloc(pn*24);
                if pb>0 {
                    let bi=0;let rr=pc_first(pr_arr);
                    while rr && bi<pn {
                        let rid=j_string(rr,"id");
                        let cpid=-1;let ci=0;let ce=pc_first(catalog);
                        while ce && cpid<0 {
                            if m_eq(j_string(ce,"id"),rid) {cpid=ci;}
                            ce=load64(ce+24);ci=ci+1;
                        }
                        store64(pb+bi*24,j_integer(rr,"first"));
                        store64(pb+bi*24+8,j_integer(rr,"count"));
                        store64(pb+bi*24+16,cpid);
                        rr=load64(rr+24);bi=bi+1;
                    }
                    puppy_pcb3d_scene_parts=pb;puppy_pcb3d_scene_parts_n=pn;
                }
            }
        }
    }
    puppy_explode_scale=0;puppy_gpu_xform_active=0;
    let cmk=m_mark();let cok=puppy_cables_upload(project);m_reset(cmk);
    if !cok {return 0;}
    puppy_sec3d_mark_dirty();puppy_tree_dirty=1;return 1;
}

fn puppy_catalog_pose(poses,index,id) {
    // The catalog normally follows instance order. Hidden or filtered bodies
    // can shift the indices, so check the ID before using the direct lookup.
    let row=cg_at(poses,index);
    if row && m_eq(load64(row),id) {return load64(row+24);}
    return puppy_mrc_pose_for(poses,id);
}
fn puppy_upload_rigid_commit_data(old_project,new_data,new_poses) {
    if !old_project || !new_data || !new_poses || cad_project_is_studio(old_project) || puppy_isolated {return 0;}
    if !puppy_last_gpu_buf || puppy_last_gpu_verts<=0 || !puppy_hover_verts || !puppy_hover_tris
        || !puppy_hover_part_boxes || puppy_hover_part_count<=0 || !puppy_catalog {
        return 0;
    }
    let old_poses=puppy_asm_poses_ro(old_project);
    if !old_poses || cg_error {cg_error=0;return 0;}

    let parts=j_parse(puppy_catalog+24);
    let pcount=cg_j_count(parts);
    if pcount<=0 || pcount!=puppy_hover_part_count {return 0;}

    if puppy_pcb3d_scene_count>0 && puppy_pcb3d_scene_ranges {
        let rr=pc_first(j_parse(puppy_pcb3d_scene_ranges+24));
        while rr {
            let rid=j_string(rr,"id");
            let po=puppy_mrc_pose_for(old_poses,rid);
            let pn=puppy_mrc_pose_for(new_poses,rid);
            if !po || !pn || !puppy_cables_poses_equal(po,pn) {return 0;}
            rr=load64(rr+24);
        }
    }

    // Validate the entire update before writing to the shared picking buffers.
    let pairs=m_take(pcount*16);
    let chk_part=pc_first(parts);
    let chk_pi=0;
    while chk_part && chk_pi<pcount {
        let chk_id=j_string(chk_part,"id");
        let prior=puppy_catalog_pose(old_poses,chk_pi,chk_id);
        let next=puppy_catalog_pose(new_poses,chk_pi,chk_id);
        if !prior || !next {return 0;}
        store64(pairs+chk_pi*16,prior);store64(pairs+chk_pi*16+8,next);
        chk_part=load64(chk_part+24);chk_pi=chk_pi+1;
    }

    let visited=m_take(puppy_hover_vert_count);
    gui__zero(visited,puppy_hover_vert_count);
    let inv_mil=f64_div(f64_from_i64(1),f64_from_i64(1000000));
    let inv_bil=f64_div(f64_from_i64(1),f64_from_i64(1000000000));
    let half=f64_div(f64_from_i64(1),f64_from_i64(2));

    let part=pc_first(parts);
    let pi=0;
    while part && pi<pcount {
        let p_old=load64(pairs+pi*16);
        let p_new=load64(pairs+pi*16+8);
        if !puppy_cables_poses_equal(p_old,p_new) {
            let dmat=ca_product(p_new,ca_inverse(p_old));
            let d00=load64(dmat);let d01=load64(dmat+8);let d02=load64(dmat+16);
            let d10=load64(dmat+24);let d11=load64(dmat+32);let d12=load64(dmat+40);
            let d20=load64(dmat+48);let d21=load64(dmat+56);let d22=load64(dmat+64);
            let dtx=load64(dmat+72);let dty=load64(dmat+80);let dtz=load64(dmat+88);

            let r00=f64_mul(f64_from_i64(d00),inv_mil);let r01=f64_mul(f64_from_i64(d01),inv_mil);let r02=f64_mul(f64_from_i64(d02),inv_mil);
            let r10=f64_mul(f64_from_i64(d10),inv_mil);let r11=f64_mul(f64_from_i64(d11),inv_mil);let r12=f64_mul(f64_from_i64(d12),inv_mil);
            let r20=f64_mul(f64_from_i64(d20),inv_mil);let r21=f64_mul(f64_from_i64(d21),inv_mil);let r22=f64_mul(f64_from_i64(d22),inv_mil);
            let tx_m=f64_mul(f64_from_i64(dtx),inv_bil);let ty_m=f64_mul(f64_from_i64(dty),inv_bil);let tz_m=f64_mul(f64_from_i64(dtz),inv_bil);

            let first=j_integer(part,"first");
            let cnt=j_integer(part,"count");
            let vi=first;
            let vend=first+cnt;
            if vend>puppy_last_gpu_verts {vend=puppy_last_gpu_verts;}
            while vi<vend {
                let v=puppy_last_gpu_buf+vi*28;
                let px=gpu_f32_unpack(bytes_load32(v));
                let py=gpu_f32_unpack(bytes_load32(v+4));
                let pz=gpu_f32_unpack(bytes_load32(v+8));
                let nx_p=f64_add(f64_add(f64_mul(r00,px),f64_mul(r01,py)),f64_add(f64_mul(r02,pz),tx_m));
                let ny_p=f64_add(f64_add(f64_mul(r10,px),f64_mul(r11,py)),f64_add(f64_mul(r12,pz),ty_m));
                let nz_p=f64_add(f64_add(f64_mul(r20,px),f64_mul(r21,py)),f64_add(f64_mul(r22,pz),tz_m));
                bytes_store32(v,gpu_f32_pack(nx_p));
                bytes_store32(v+4,gpu_f32_pack(ny_p));
                bytes_store32(v+8,gpu_f32_pack(nz_p));

                let nrmx=gpu_f32_unpack(bytes_load32(v+16));
                let nrmy=gpu_f32_unpack(bytes_load32(v+20));
                let nrmz=gpu_f32_unpack(bytes_load32(v+24));
                let nnx=f64_add(f64_mul(r00,nrmx),f64_add(f64_mul(r01,nrmy),f64_mul(r02,nrmz)));
                let nny=f64_add(f64_mul(r10,nrmx),f64_add(f64_mul(r11,nrmy),f64_mul(r12,nrmz)));
                let nnz=f64_add(f64_mul(r20,nrmx),f64_add(f64_mul(r21,nrmy),f64_mul(r22,nrmz)));
                bytes_store32(v+16,gpu_f32_pack(nnx));
                bytes_store32(v+20,gpu_f32_pack(nny));
                bytes_store32(v+24,gpu_f32_pack(nnz));

                if puppy_hover_tri_norms && vi<puppy_hover_raw_tri_count*3 {
                    m_copy(puppy_hover_tri_norms+vi*12,v+16,12);
                }
                vi=vi+1;
            }

            let pb=puppy_hover_part_boxes+pi*64;
            let t0=load64(pb+48);let t1=load64(pb+56);
            let pminx=0;let pminy=0;let pminz=0;let pmaxx=0;let pmaxy=0;let pmaxz=0;let pinit=0;
            let ti=t0;
            while ti<t1 {
                let row=puppy_hover_tris+ti*72;
                let tnx=load64(row+24);let tny=load64(row+32);let tnz=load64(row+40);
                store64(row+24,(d00*tnx+d01*tny+d02*tnz)/1000000);
                store64(row+32,(d10*tnx+d11*tny+d12*tnz)/1000000);
                store64(row+40,(d20*tnx+d21*tny+d22*tnz)/1000000);
                let k=0;
                while k<3 {
                    let vidx=load64(row+k*8);
                    if vidx>=0 && vidx<puppy_hover_vert_count {
                        let vp=puppy_hover_verts+vidx*24;
                        if !load8(visited+vidx) {
                            store8(visited+vidx,1);
                            let vx=load64(vp);let vy=load64(vp+8);let vz=load64(vp+16);
                            store64(vp,(d00*vx+d01*vy+d02*vz)/1000000+dtx);
                            store64(vp+8,(d10*vx+d11*vy+d12*vz)/1000000+dty);
                            store64(vp+16,(d20*vx+d21*vy+d22*vz)/1000000+dtz);
                        }
                        let hx=load64(vp);let hy=load64(vp+8);let hz=load64(vp+16);
                        if !pinit {
                            pminx=hx;pminy=hy;pminz=hz;pmaxx=hx;pmaxy=hy;pmaxz=hz;pinit=1;
                        }else {
                            if hx<pminx {pminx=hx;}if hx>pmaxx {pmaxx=hx;}
                            if hy<pminy {pminy=hy;}if hy>pmaxy {pmaxy=hy;}
                            if hz<pminz {pminz=hz;}if hz>pmaxz {pmaxz=hz;}
                        }
                    }
                    k=k+1;
                }
                ti=ti+1;
            }
            if pinit {
                store64(pb,pminx);store64(pb+8,pminy);store64(pb+16,pminz);
                store64(pb+24,pmaxx);store64(pb+32,pmaxy);store64(pb+40,pmaxz);
                let nb=j_array();
                let b0=j_array();j_add(b0,0,cg_json_number(pminx));j_add(b0,0,cg_json_number(pminy));j_add(b0,0,cg_json_number(pminz));
                let b1=j_array();j_add(b1,0,cg_json_number(pmaxx));j_add(b1,0,cg_json_number(pmaxy));j_add(b1,0,cg_json_number(pmaxz));
                j_add(nb,0,b0);j_add(nb,0,b1);
                cg_j_set(part,"bounds",nb);

                if puppy_cables_obs_recs && puppy_cables_obs_count>0 {
                    let oi=0;
                    while oi<puppy_cables_obs_count {
                        let rec=puppy_cables_obs_recs+oi*352;
                        if load64(rec+328)==pi && !load64(rec+8) {
                            m_copy(rec+48,pb,48);
                            m_copy(rec+96,p_new,96);
                            m_copy(rec+192,ca_inverse(p_new),96);
                            let bx0=f64_mul(f64_from_i64(pminx),inv_mil);let by0=f64_mul(f64_from_i64(pminy),inv_mil);let bz0=f64_mul(f64_from_i64(pminz),inv_mil);
                            let bx1=f64_mul(f64_from_i64(pmaxx),inv_mil);let by1=f64_mul(f64_from_i64(pmaxy),inv_mil);let bz1=f64_mul(f64_from_i64(pmaxz),inv_mil);
                            let hx_s=f64_mul(half,f64_sub(bx1,bx0));let hy_s=f64_mul(half,f64_sub(by1,by0));let hz_s=f64_mul(half,f64_sub(bz1,bz0));
                            store64(rec+296,f64_mul(half,f64_add(bx0,bx1)));
                            store64(rec+304,f64_mul(half,f64_add(by0,by1)));
                            store64(rec+312,f64_mul(half,f64_add(bz0,bz1)));
                            store64(rec+320,f64_sqrt(f64_add(f64_mul(hx_s,hx_s),f64_add(f64_mul(hy_s,hy_s),f64_mul(hz_s,hz_s)))));
                        }
                        oi=oi+1;
                    }
                }
            }
        }
        part=load64(part+24);pi=pi+1;
    }

    let sinit=0;let sminx=0;let sminy=0;let sminz=0;let smaxx=0;let smaxy=0;let smaxz=0;
    let si=0;
    while si<pcount {
        let pb=puppy_hover_part_boxes+si*64;
        if load64(pb+56)>load64(pb+48) {
            if !sinit {
                sminx=load64(pb);sminy=load64(pb+8);sminz=load64(pb+16);
                smaxx=load64(pb+24);smaxy=load64(pb+32);smaxz=load64(pb+40);
                sinit=1;
            }else {
                if load64(pb)<sminx {sminx=load64(pb);}
                if load64(pb+8)<sminy {sminy=load64(pb+8);}
                if load64(pb+16)<sminz {sminz=load64(pb+16);}
                if load64(pb+24)>smaxx {smaxx=load64(pb+24);}
                if load64(pb+32)>smaxy {smaxy=load64(pb+32);}
                if load64(pb+40)>smaxz {smaxz=load64(pb+40);}
            }
        }
        si=si+1;
    }
    if sinit {
        puppy_hover_sminx=sminx;puppy_hover_sminy=sminy;puppy_hover_sminz=sminz;
        puppy_hover_smaxx=smaxx;puppy_hover_smaxy=smaxy;puppy_hover_smaxz=smaxz;
        puppy_hover_sbox_valid=1;
        let low=cg_v(sminx,sminy,sminz);let high=cg_v(smaxx,smaxy,smaxz);
        m_copy(puppy_mesh_bounds,low,24);m_copy(puppy_mesh_bounds+24,high,24);
        puppy_frame_bounds(low,high);
    }

    if !render_mesh_upload(puppy_surface,puppy_last_gpu_buf,puppy_last_gpu_verts,0x88e4) {return 0;}
    if puppy_solved_assembly {puppy_drop(puppy_solved_assembly);puppy_solved_assembly=0;}
    puppy_solved_assembly=puppy_snapshot(j_encode(new_data));
    if puppy_catalog {puppy_drop(puppy_catalog);}
    puppy_catalog=puppy_snapshot(j_encode(parts));
    puppy_face_clear();puppy_hover_clear();
    puppy_first=0;puppy_last=0;
    if puppy_pick_id {
        let pe=pc_find(parts,puppy_pick_id+24);
        if pe {puppy_first=j_integer(pe,"first");puppy_last=puppy_first+j_integer(pe,"count");}
    }
    puppy_tree_dirty=1;
    puppy_sec3d_mark_dirty();
    return 1;
}
fn puppy_upload_rigid_commit(old_project,new_project) {
    if !old_project || !new_project || cad_project_is_studio(new_project) || puppy_isolated {return 0;}
    let new_item=cad_project_item(new_project);
    if !new_item || !m_eq(j_string(new_item,"type"),"assembly") {return 0;}
    let new_data=j_get(new_item,"data");
    let new_poses=pc_assembly_poses(new_data);
    if !new_poses || cg_error {cg_error=0;return 0;}
    if !puppy_upload_rigid_commit_data(old_project,new_data,new_poses) {return 0;}
    if !puppy_cables_upload(new_project) {return 0;}
    return 1;
}
fn puppy_camera_orthonormalize(basis) {return render_basis_orthonormalize(basis);}
fn puppy_camera_roll_basis(dst,src,angle) {return render_basis_roll(dst,src,angle);}
fn puppy_camera_set_angles(yaw,pitch,roll) {
    render_orbit_set_angles(puppy_orbit,yaw,pitch,roll);
    puppy_hover_clear();
    return 1;
}
fn puppy_camera_align_normal(normal) {
    render_orbit_align_normal(puppy_orbit,normal);
    puppy_hover_clear();
    return 1;
}
fn puppy_camera_rotate(yaw_delta,pitch_delta) {
    if !yaw_delta && !pitch_delta {return 1;}
    puppy_hover_clear();
    return render_orbit_rotate(puppy_orbit,yaw_delta,pitch_delta);
}
fn puppy_eye(distance) {
    let p=m_take(24);
    render_orbit_eye(p,puppy_center,puppy_cam_basis,distance);
    return p;
}
// Orbit, pan and cursor zoom all translate the same camera target. A tighter
// limit in one gesture lets the picked point slip on large assemblies.
fn puppy_shift_pan(axis,shift) {
    return render_orbit_shift_pan(puppy_orbit,axis,shift);
}
fn puppy_zoom_wheel(dy) {
    let window=load64(puppy_device);
    let anchor=(puppy_embed_mode || puppy_pointer_y>=76) && !puppy_draft && !puppy_extrusion_view_active && !puppy_sheet_scene;
    render_orbit_zoom_wheel(puppy_orbit,puppy_view,dy,puppy_pointer_x,puppy_pointer_y,gui_width(window),gui_height(window),anchor);
    return 1;
}
fn puppy_ray(x,y) {
    let window=load64(puppy_device);
    if !puppy_sync_view(gui_width(window),gui_height(window)) {return cg_fail(gui_error);}
    let origin=m_take(24);let direction=m_take(24);
    if !render_view_unproject_ray(puppy_view,x,y,origin,direction) {return cg_fail(gui_error);}
    return cg_v(origin,direction,0);
}
fn puppy_face_ray(project,x,y) {
    let ray=puppy_ray(x,y);if !ray {return 0;}
    return cad_project_pick_face_in(project,load64(ray),load64(ray+8),puppy_visible_id());
}
fn puppy_bind_camera(first,last) {
    return render_studio_bind_view(puppy_material,puppy_view,puppy_radius_mm(),first,last);
}
fn puppy_finish_frame(window,do_swap) {
    return render_finish(puppy_device,do_swap);
}
fn puppy_draw_frame(do_swap) {
    let window=load64(puppy_device);
    let w=gui_pixel_width(window);let h=gui_pixel_height(window);
    if !w || !h {return 1;}
    if sl_active {return sl_draw(w,h,do_swap);}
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
            if !puppy_sync_view(w,h) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_custom_bg {render_clear_color(puppy_device,puppy_custom_bg_r,puppy_custom_bg_g,puppy_custom_bg_b,255);}
            else if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            return puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_sch_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
        if puppy_bom_open {
            puppy_pcb3d_cam_leave();
            if !puppy_sync_view(w,h) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_custom_bg {render_clear_color(puppy_device,puppy_custom_bg_r,puppy_custom_bg_g,puppy_custom_bg_b,255);}
            else if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            return puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_bom_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
        if puppy_mrc_open {
            puppy_pcb3d_cam_leave();
            if !puppy_sync_view(w,h) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_custom_bg {render_clear_color(puppy_device,puppy_custom_bg_r,puppy_custom_bg_g,puppy_custom_bg_b,255);}
            else if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            return puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_mrc_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
        if puppy_pcb_open && !puppy_pcb_view_3d {
            puppy_pcb3d_cam_leave();
            if !puppy_sync_view(w,h) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_custom_bg {render_clear_color(puppy_device,puppy_custom_bg_r,puppy_custom_bg_g,puppy_custom_bg_b,255);}
            else if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            return puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_pcb_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
        if puppy_pcb3d_active() {
            puppy_pcb3d_cam_sync(0);
            if !puppy_pcb3d_ensure_mesh(0,0) {return 0;}
            if !puppy_sync_view(w,h) {return 0;}
            if !render_begin(puppy_device,0,w,h) {return 0;}
            if puppy_custom_bg {render_clear_color(puppy_device,puppy_custom_bg_r,puppy_custom_bg_g,puppy_custom_bg_b,255);}
            else if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
            if !puppy_bind_camera(0,0) {return 0;}
            if puppy_capture_clean {
                return puppy_pcb3d_draw_mesh() && puppy_finish_frame(window,do_swap);
            }
            return puppy_pcb3d_draw_mesh() && puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h)
                && puppy_pcb3d_draw_chrome(w,h,0) && puppy_cube_draw()
                && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
        }
    }
    puppy_pcb3d_cam_leave();
    if !puppy_sync_view(w,h) {return 0;}
    if veh_drive_state() && !puppy_is_ortho() {
        // The studio's 1 mm near plane loses depth precision at the next
        // gate. Keep the striping separated from the asphalt at distance.
        if !render_view_from_orbit(puppy_view,render_view_eye(puppy_view),render_orbit_center(puppy_orbit),
            render_orbit_basis(puppy_orbit),render_orbit_pan(puppy_orbit),w,h,render_orbit_focal(puppy_orbit),
            80,puppy_distance()+puppy_radius_mm()*3+10,puppy_distance(),0) {return 0;}
    }
    let camera=render_view_matrix(puppy_view);
    let eye=render_view_eye(puppy_view);
    let distance=puppy_distance();
    if !render_begin(puppy_device,0,w,h) {return 0;}
    if veh_drive_state() {render_clear_color(puppy_device,183,211,228,255);}
    else if puppy_custom_bg {render_clear_color(puppy_device,puppy_custom_bg_r,puppy_custom_bg_g,puppy_custom_bg_b,255);}
    else if puppy_studio_bg {render_clear_color(puppy_device,238,241,245,255);}
    else {render_clear_color(puppy_device,20,29,33,255);}
    if puppy_extrusion_view_active {
        return puppy_bind_camera(0,0) && puppy_extrusion_view_draw()
            && puppy_toolbar_draw(w,h) && puppy_finish_frame(window,do_swap);
    }
    let drawn=0;
    if puppy_empty && !puppy_part_sketch_available() && !puppy_planes_available() && !puppy_drag_preview_active {drawn=1;}
    else if puppy_draft && puppy_draft_3d {
        puppy_draft_cam_ptr=camera;puppy_draft_cam_dist=distance;
        drawn=puppy_bind_camera(0,0);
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
        if puppy_props_open || (puppy_capture_clean && !puppy_embed_mode) {sel_a=0;sel_b=0;}
        if puppy_product_view {
            sel_a=0;sel_b=0;
            let control=puppy_product_hover;if !control {control=puppy_product_active_part;}
            if control && !puppy_capture_clean {
                sel_a=j_integer(control,"first");sel_b=sel_a+j_integer(control,"count");
            }
        }
        if !puppy_bind_camera(sel_a,sel_b) {return 0;}
        if !puppy_sec3d_apply_clip(1) {return 0;}
        if veh_focus && veh_can_focus() {drawn=veh_draw_links();}
        else if puppy_product_view {
            drawn=puppy_draw_occurrences() && puppy_pcb3d_draw_scene() && puppy_cables_draw() && puppy_draw_harness();
        }else if puppy_empty {drawn=puppy_draw_face_selection();}
        else if puppy_edge_kind && puppy_edge_preview_count {drawn=puppy_edge_draw_preview() && puppy_draw_face_selection();}
        else {drawn=puppy_draw_occurrences() && puppy_draw_face_selection_fills() && puppy_pcb3d_draw_scene() && puppy_cables_draw() && puppy_draw_face_selection_edges() && puppy_draw_harness();}
        if !puppy_sec3d_apply_clip(0) {return 0;}
        if drawn {drawn=puppy_sec3d_draw_3d();}
        if drawn && puppy_capture_grid {drawn=puppy_capture_draw_grid();}
        if drawn && veh_preview_scene && !veh_focus {drawn=veh_draw_pads();}
        if drawn {drawn=puppy_draw_drag_preview();}
        if drawn && puppy_capture_sketches!=0 {drawn=puppy_part_sketch_draw();}
        if drawn && puppy_capture_planes!=0 {drawn=puppy_planes_draw();}
        if drawn && puppy_mating {drawn=puppy_mate_draw_3d();}
        if drawn && puppy_edge_kind {drawn=puppy_draw_lines(puppy_edge_mesh,2);}
        if drawn && puppy_capture_dims {drawn=puppy_capture_draw_dims_3d() && puppy_capture_draw_dims_badges(w,h,eye,distance);}
        if drawn && puppy_sov_cg_on {drawn=puppy_sov_draw_cg();}
    }
    if puppy_capture_clean {return drawn && puppy_finish_frame(window,do_swap);}
    if puppy_reader_report {return drawn && puppy_toolbar_draw(w,h) && puppy_finish_frame(window,do_swap);}
    if veh_view {return drawn && puppy_toolbar_draw(w,h) && puppy_cube_draw() && puppy_motion_panel_draw(w,h) && puppy_finish_frame(window,do_swap);}
    if puppy_product_view || puppy_step_input {return drawn && puppy_toolbar_draw(w,h) && puppy_cube_draw() && puppy_finish_frame(window,do_swap);}
    if drawn && puppy_draft && puppy_tool==-11 && !puppy_reader_report && !puppy_line_report && !puppy_patterns && !puppy_loft_open {
        drawn=puppy_dim_overlay_draw(w,h);
    }
    return drawn && puppy_toolbar_draw(w,h) && puppy_objects_draw(w,h) && puppy_cube_draw() && puppy_mate_panel_draw(w,h) && puppy_props_panel_draw(w,h) && puppy_motion_panel_draw(w,h) && puppy_sec3d_bar_draw(w,h) && puppy_vmenu_draw(w,h) && puppy_finish_frame(window,do_swap);
}
fn puppy_draw() {return puppy_draw_frame(1);}
fn puppy_view_close() {
    sl_gpu_close();sl_panel_close();
    puppy_ui_framebuffer_free();
    puppy_dim_cleanup();
    puppy_history_close();puppy_history_diagnostic(0);puppy_vmenu_cleanup();puppy_design_drag_clear();puppy_asm_drag_clear();puppy_cdrag_clear();puppy_panel_resize_clear();
    if puppy_solved_assembly {puppy_drop(puppy_solved_assembly);puppy_solved_assembly=0;}
    if puppy_catalog {puppy_drop(puppy_catalog);puppy_catalog=0;}
    if puppy_embed_picked_name {puppy_drop(puppy_embed_picked_name);puppy_embed_picked_name=0;}
    if puppy_web_str_buf {puppy_drop(puppy_web_str_buf);puppy_web_str_buf=0;}
    puppy_vis_clear();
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
    puppy_sov_close();
    puppy_sec3d_close();
    puppy_cables_close();
    render_mesh_close(puppy_harness_mesh);render_mesh_close(puppy_sketch_mesh);render_mesh_close(puppy_surface);render_material_close(puppy_material);
    render_close(puppy_device);gui_quit();return 0;
}
