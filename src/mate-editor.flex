// Live Onshape-style 3D mate connector gizmos, floating Mate dialog panel, and
// snapshot-backed v4 mate authoring (Fastened, Revolute, Slider, Planar, Ball).
import "cad/mate-author.flex";
global puppy_mating=0;
global puppy_mate_preset=0;
global puppy_mate_first=0;
global puppy_mate_second=0;
global puppy_mate_first_label=0;
global puppy_mate_second_label=0;
global puppy_mate_flip=0;
global puppy_mate_spin=0;
global puppy_mate_preview_active=0;
global puppy_mate_type_open=0;
global puppy_mate_panel_tex=0;
global puppy_mate_panel_hover=0;
global puppy_mate_selection_frame=0;
global puppy_selected_mate=0;
global puppy_first_marker=0;
global puppy_second_marker=0;
global puppy_first_gizmo_fill=0;
global puppy_first_gizmo_fill_count=0;
global puppy_first_gizmo_line=0;
global puppy_first_gizmo_line_count=0;
global puppy_second_gizmo_fill=0;
global puppy_second_gizmo_fill_count=0;
global puppy_second_gizmo_line=0;
global puppy_second_gizmo_line_count=0;
global puppy_mate_hover_valid=0;
global puppy_mate_hover_pt=0;
global puppy_mate_hover_z=0;
global puppy_mate_hover_fill=0;
global puppy_mate_hover_fill_count=0;
global puppy_mate_hover_line=0;
global puppy_mate_hover_line_count=0;

fn puppy_mate_hover_clear() {
    let had=puppy_mate_hover_valid || puppy_mate_hover_fill_count || puppy_mate_hover_line_count;
    puppy_mate_hover_valid=0;puppy_mate_hover_fill_count=0;puppy_mate_hover_line_count=0;
    return had;
}
fn puppy_mate_clear_first() {
    if puppy_mate_first {puppy_drop(puppy_mate_first);puppy_mate_first=0;}
    if puppy_mate_first_label {puppy_drop(puppy_mate_first_label);puppy_mate_first_label=0;}
    puppy_first_gizmo_fill_count=0;puppy_first_gizmo_line_count=0;
    return 1;
}
fn puppy_mate_clear_second() {
    if puppy_mate_second {puppy_drop(puppy_mate_second);puppy_mate_second=0;}
    if puppy_mate_second_label {puppy_drop(puppy_mate_second_label);puppy_mate_second_label=0;}
    puppy_second_gizmo_fill_count=0;puppy_second_gizmo_line_count=0;
    return 1;
}
fn puppy_mate_clear() {
    puppy_mate_clear_first();puppy_mate_clear_second();puppy_mate_hover_clear();
    puppy_mating=0;puppy_mate_preset=0;puppy_mate_flip=0;puppy_mate_spin=0;
    puppy_mate_preview_active=0;puppy_mate_type_open=0;puppy_mate_panel_hover=0;
    puppy_toolbar_dirty=1;puppy_tree_dirty=1;return 1;
}
fn puppy_mate_close_resources() {
    puppy_mate_clear();
    render_mesh_close(puppy_first_gizmo_fill);puppy_first_gizmo_fill=0;
    render_mesh_close(puppy_first_gizmo_line);puppy_first_gizmo_line=0;
    render_mesh_close(puppy_second_gizmo_fill);puppy_second_gizmo_fill=0;
    render_mesh_close(puppy_second_gizmo_line);puppy_second_gizmo_line=0;
    render_mesh_close(puppy_mate_hover_fill);puppy_mate_hover_fill=0;
    render_mesh_close(puppy_mate_hover_line);puppy_mate_hover_line=0;
    if puppy_mate_hover_pt {syscall(11,puppy_mate_hover_pt,48,0,0,0,0);puppy_mate_hover_pt=0;puppy_mate_hover_z=0;}
    return 1;
}
fn puppy_mate_ensure_vecs() {
    if !puppy_mate_hover_pt {
        puppy_mate_hover_pt=alloc(48);
        if puppy_mate_hover_pt>0 {puppy_mate_hover_z=puppy_mate_hover_pt+24;gui__zero(puppy_mate_hover_pt,48);}
    }
    return puppy_mate_hover_pt>0;
}
fn puppy_mate_preset_name(preset) {
    if preset==1 {return "Fastened";}
    if preset==2 {return "Revolute";}
    if preset==3 {return "Slider";}
    if preset==4 {return "Planar";}
    if preset==5 {return "Ball";}
    return "Mate";
}
fn puppy_mate_preset_title(preset) {
    if preset==1 {return "Fastened mate";}
    if preset==2 {return "Revolute mate";}
    if preset==3 {return "Slider mate";}
    if preset==4 {return "Planar mate";}
    if preset==5 {return "Ball mate";}
    return "Mate";
}
fn puppy_mate_preset_kind(preset) {
    if preset==1 {return "fasten";}
    if preset==2 {return "revolute";}
    if preset==3 {return "prismatic";}
    if preset==4 {return "planar";}
    if preset==5 {return "ball";}
    return "fasten";
}
fn puppy_mate_actions() {
    let rows=cg_array();
    if puppy_mate_second {
        puppy_compact_button(rows,"Fasten",30,0);puppy_compact_button(rows,"Revolute",31,0);
        puppy_compact_button(rows,"Slider",32,0);puppy_compact_button(rows,"Planar",33,0);puppy_compact_button(rows,"Ball",34,0);
    }else if puppy_pick_id {puppy_compact_button(rows,"Fasten to world",10,0);}
    puppy_compact_button(rows,"Cancel",GUI_KEY_ESCAPE,0);return rows;
}
fn puppy_mate_panel_rect(out) {
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    let px=12;
    if puppy_design_open && puppy_design_available() {px=puppy_design_width()+12;}
    let pw=puppy_limit(264,180,w-px-12);
    let ph=206;
    if puppy_mate_type_open {ph=ph+124;}
    if px+pw>w-8 {px=puppy_limit(w-pw-8,8,w);}
    let py=86;if py+ph>h-8 {ph=puppy_limit(h-py-8,120,ph);}
    store64(out,px);store64(out+8,py);store64(out+16,pw);store64(out+24,ph);
    return 1;
}
fn puppy_mate_panel_contains(x,y) {
    if !puppy_mating || !puppy_mate_preset {return 0;}
    let r=m_take(32);puppy_mate_panel_rect(r);
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    return x>=px && x<px+pw && y>=py && y<py+ph;
}
fn puppy_mate_adjusted_second() {
    let frame=j_parse(puppy_mate_second+24);
    if !puppy_mate_flip && !puppy_mate_spin {return frame;}
    let pose=pc_pose_frame(frame,"position");
    // Flip primary axis (+Z -> -Z) via 180-deg proper rotation around local X (negates Y and Z columns).
    if puppy_mate_flip {
        let k=0;while k<3 {
            store64(pose+k*24+8,-load64(pose+k*24+8));
            store64(pose+k*24+16,-load64(pose+k*24+16));
            k=k+1;
        }
    }
    // Rotate secondary axes around local Z by 90 deg * spin: (X, Y) -> (-Y, X).
    let s=0;while s<puppy_mate_spin {
        let k=0;while k<3 {
            let x=load64(pose+k*24);let y=load64(pose+k*24+8);
            store64(pose+k*24,-y);store64(pose+k*24+8,x);
            k=k+1;
        }
        s=s+1;
    }
    let rot=pc_pose_rotation(pose);
    if rot {cg_j_set(frame,"rotation",rot);}
    return frame;
}
fn puppy_mate_restore_preview() {
    if !puppy_mate_preview_active {return 1;}
    puppy_mate_preview_active=0;
    let project=puppy_project_ro();
    let mesh=cad_project_mesh(project);
    if mesh && !j_get(mesh,"error") {
        let keep=puppy_keep_camera;puppy_keep_camera=1;
        puppy_upload(project,mesh);
        puppy_keep_camera=keep;
    }
    return 1;
}
fn puppy_mate_update_preview(project) {
    if !puppy_mate_first || !puppy_mate_second || !puppy_mate_preset {return puppy_mate_restore_preview();}
    let kind=puppy_mate_preset_kind(puppy_mate_preset);
    let staged=cad_project_add_mate(project,kind,j_parse(puppy_mate_first+24),puppy_mate_adjusted_second());
    if !staged {return puppy_title(project,cg_error);}
    let mesh=cad_project_mesh(staged);
    if !mesh || j_get(mesh,"error") {return puppy_title(project,cg_error);}
    let keep=puppy_keep_camera;puppy_keep_camera=1;
    puppy_upload(staged,mesh);
    puppy_keep_camera=keep;
    puppy_mate_preview_active=1;
    return puppy_title(project,m_cat(puppy_mate_preset_title(puppy_mate_preset)," preview   |   Press Enter or click Apply"));
}
fn puppy_mate_commit_preset(project) {
    if !puppy_mate_first || !puppy_mate_second || !puppy_mate_preset {
        return puppy_title(project,"Pick two mate connectors first");
    }
    let kind=puppy_mate_preset_kind(puppy_mate_preset);
    let updated=cad_project_add_mate(project,kind,j_parse(puppy_mate_first+24),puppy_mate_adjusted_second());
    return puppy_mate_accept(project,updated,m_cat("Created mate   ",kind));
}
fn puppy_mate_accept(project,updated,message) {
    if !updated {return puppy_title(project,cg_error);}
    puppy_mate_preview_active=0;
    let keep=puppy_keep_camera;puppy_keep_camera=1;
    let ok=puppy_refresh(updated);
    puppy_keep_camera=keep;
    if !ok {return puppy_title(project,cg_error);}
    puppy_mate_clear();puppy_push(updated);return puppy_title(updated,message);
}
fn puppy_mate_cancel(project) {
    let had_prev=puppy_mate_preview_active;
    puppy_mate_clear();
    puppy_hover_clear();
    if had_prev {
        let keep=puppy_keep_camera;puppy_keep_camera=1;
        puppy_refresh(project);
        puppy_keep_camera=keep;
    }
    return puppy_title(project,"Mate cancelled");
}
fn puppy_mate_ground(project) {
    let id=0;
    if puppy_mate_first {
        let fid=j_string(j_parse(puppy_mate_first+24),"instanceId");
        if m_len(fid) {id=fid;}
    }
    if !id && puppy_pick_id {id=puppy_pick_id+24;}
    if !id {return puppy_title(project,"Select an instance to fasten");}
    let updated=cad_project_fasten_to_world(project,id);
    return puppy_mate_accept(project,updated,"Fastened to world");
}
fn puppy_fast_surface_hit(ray,parts) {
    if !ray || !parts || puppy_empty || puppy_step_preview || !puppy_hover_tri_count || puppy_hover_raw_tri_count>=131072 {return 0;}
    let dir=cg_normal(load64(ray+8));if !dir {return 0;}
    let thit=puppy_hover_tri_hit(load64(ray),dir);
    if !thit {return 0;}
    let tri=load64(thit);let hit_p=load64(thit+16);
    let row=puppy_hover_tris+tri*72;let norm=row+24;
    let pid=load64(row+48)>>32;
    let entry=puppy_catalog_entry_at(parts,pid);
    if !entry {return 0;}
    let body=cg_v(j_string(entry,"id"),j_string(entry,"name"),0);
    return cg_v(hit_p,norm,body);
}
fn puppy_fast_mate_edge_hit(origin,dir,limit2,parts) {
    if !puppy_hover_edge_seg_count || !puppy_hover_verts || !puppy_hover_edge_chains {return 0;}
    let pad_nm=puppy_limit(cg_sqrt(limit2)*1000+100000,100000,500000000);
    if puppy_hover_sbox_valid && puppy_ray_box_near(origin,dir,puppy_hover_sminx,puppy_hover_sminy,puppy_hover_sminz,puppy_hover_smaxx,puppy_hover_smaxy,puppy_hover_smaxz,pad_nm)<0 {return 0;}
    let best_miss=limit2+1;let best_depth=20000001;let best_cid=-1;let best_pid=-1;
    let seg_buf=m_take(16);
    if puppy_hover_part_boxes && puppy_hover_part_count>0 && puppy_hover_part_chain_head && puppy_hover_chain_next {
        let pid=0;
        while pid<puppy_hover_part_count {
            let pb=puppy_hover_part_boxes+pid*64;
            let tf=load64(pb+48);let te=load64(pb+56);
            if te>tf && tf<puppy_hover_vis_end && te>puppy_hover_vis_first && load64(puppy_hover_part_chain_head+pid*8)>=0 {
                if puppy_ray_box_near(origin,dir,load64(pb),load64(pb+8),load64(pb+16),load64(pb+24),load64(pb+32),load64(pb+40),pad_nm)>=0 {
                    let cid=load64(puppy_hover_part_chain_head+pid*8);
                    while cid>=0 {
                        let c=puppy_hover_edge_chains+cid*64;
                        let flags=load64(c+24);
                        if flags&4 {
                            let s0=load64(c);let sc=load64(c+8);let j=0;
                            while j<sc {
                                let s=puppy_hover_edge_segs+(s0+j)*32;
                                store64(seg_buf,puppy_hover_verts+load64(s)*24);
                                store64(seg_buf+8,puppy_hover_verts+load64(s+8)*24);
                                let cand=pc_edge_ray_candidate(seg_buf,origin,dir,limit2);
                                if cand {
                                    let miss=load64(cand);let depth=load64(cand+8);
                                    if best_cid<0 || miss<best_miss || (miss==best_miss && depth<best_depth) {
                                        let th=puppy_hover_tri_hit(load64(cand+16),dir);
                                        if !th || load64(th+8)+6>=depth {
                                            best_miss=miss;best_depth=depth;best_cid=cid;best_pid=pid;
                                        }
                                    }
                                }
                                j=j+1;
                            }
                        }
                        cid=load64(puppy_hover_chain_next+cid*8);
                    }
                }
            }
            pid=pid+1;
        }
    }
    if best_cid<0 {return 0;}
    let entry=puppy_catalog_entry_at(parts,best_pid);
    if !entry {return 0;}
    let body=cg_v(j_string(entry,"id"),j_string(entry,"name"),0);
    let c=puppy_hover_edge_chains+best_cid*64;
    let s0=load64(c);let sc=load64(c+8);let flags=load64(c+24);
    let pick=m_take(48);
    if flags&1 {
        let a=puppy_hover_verts+load64(puppy_hover_edge_segs+s0*32)*24;
        let b=puppy_hover_verts+load64(puppy_hover_edge_segs+(s0+sc-1)*32+8)*24;
        let d=cg_sub(b,a);
        store64(pick,pcl_along(a,d,1,2));
        store64(pick+8,cg_normal(d));
        store64(pick+16,body);
        store64(pick+24,"Edge");
        store64(pick+40,cg_v(a,b,0));
        return pick;
    }
    let path=cg_array();
    let center=cg_v(0,0,0);let area=cg_v(0,0,0);
    let first_pt=puppy_hover_verts+load64(puppy_hover_edge_segs+s0*32)*24;
    let npts=0;let j=0;
    while j<sc {
        let s=puppy_hover_edge_segs+(s0+j)*32;
        let pa=puppy_hover_verts+load64(s)*24;let pb=puppy_hover_verts+load64(s+8)*24;
        cg_push(path,cg_v(pa,pb,0));
        let k=0;while k<24 {store64(center+k,load64(center+k)+load64(pa+k));k=k+8;}
        npts=npts+1;
        let a=cg_sub(pa,first_pt);let b=cg_sub(pb,first_pt);
        k=0;while k<24 {store64(a+k,load64(a+k)/100);store64(b+k,load64(b+k)/100);k=k+8;}
        let cross=cg_cross(a,b);
        k=0;while k<24 {store64(area+k,load64(area+k)+load64(cross+k));k=k+8;}
        j=j+1;
    }
    if !(flags&2) {
        let last_pt=puppy_hover_verts+load64(puppy_hover_edge_segs+(s0+sc-1)*32+8)*24;
        let k=0;while k<24 {store64(center+k,load64(center+k)+load64(last_pt+k));k=k+8;}
        npts=npts+1;
    }
    if npts>0 {
        let k=0;while k<24 {store64(center+k,load64(center+k)/npts);k=k+8;}
    }
    let axis=cg_normal(area);
    if !axis && !(flags&2) {
        let last_pt=puppy_hover_verts+load64(puppy_hover_edge_segs+(s0+sc-1)*32+8)*24;
        axis=cg_normal(cg_sub(last_pt,first_pt));
    }
    if !axis {axis=cg_v(0,0,1000000000);}
    store64(pick,center);store64(pick+8,axis);store64(pick+16,body);
    store64(pick+24,"Curved edge");store64(pick+40,path);
    return pick;
}
fn puppy_fast_mate_hit(ray,parts) {
    if !ray || !parts || puppy_empty || puppy_step_preview || !puppy_hover_tri_count || puppy_hover_raw_tri_count>=131072 {return 0;}
    let origin=load64(ray);let dir=cg_normal(load64(ray+8));if !dir {return 0;}
    let surface=puppy_fast_surface_hit(ray,parts);
    let distance=puppy_radius*puppy_zoom/100+2;
    let tolerance=puppy_limit(distance*8000000/(19*gui_height(load64(puppy_device))/10),1000,500000000);
    let et=tolerance/1000;let vt=tolerance*3/2000;
    let skip_v=puppy_hover_sbox_valid && puppy_ray_box_near(origin,dir,puppy_hover_sminx,puppy_hover_sminy,puppy_hover_sminz,puppy_hover_smaxx,puppy_hover_smaxy,puppy_hover_smaxz,vt*1000+10000)<0;
    if !skip_v && puppy_hover_vert_tri {
        let vidx=puppy_find_vertex_in(puppy_hover_verts,puppy_hover_vert_count,origin,dir,vt*vt,1);
        if vidx>=0 {
            let tri=load64(puppy_hover_vert_tri+vidx*8);
            if tri>=0 {
                let row=puppy_hover_tris+tri*72;let pid=load64(row+48)>>32;
                let entry=puppy_catalog_entry_at(parts,pid);
                if entry {
                    let body=cg_v(j_string(entry,"id"),j_string(entry,"name"),0);
                    let pick=m_take(48);
                    store64(pick,puppy_hover_verts+vidx*24);
                    store64(pick+8,row+24);
                    store64(pick+16,body);
                    store64(pick+24,"Vertex");
                    store64(pick+32,surface);
                    store64(pick+40,0);
                    return pick;
                }
            }
        }
    }
    let epick=puppy_fast_mate_edge_hit(origin,dir,et*et,parts);
    if epick {store64(epick+32,surface);return epick;}
    if surface {
        let pick=m_take(48);m_copy(pick,surface,24);
        store64(pick+24,"Face");store64(pick+32,surface);store64(pick+40,0);
        return pick;
    }
    return 0;
}
fn puppy_mate_hit(project,ray) {
    if !puppy_empty && !puppy_step_preview && puppy_hover_tri_count>0 && puppy_hover_raw_tri_count<131072 && puppy_catalog {
        return puppy_fast_mate_hit(ray,j_parse(puppy_catalog+24));
    }
    let distance=puppy_radius*puppy_zoom/100+2;
    let tolerance=puppy_limit(distance*8000000/(19*gui_height(load64(puppy_device))/10),1000,500000000);
    return pm_element_hit(project,load64(ray),load64(ray+8),puppy_visible_id(),tolerance);
}
fn puppy_mate_vec_add(p,axis,scale) {
    return cg_v(load64(p)+load64(axis)*scale/1000000000,
                load64(p+8)+load64(axis+8)*scale/1000000000,
                load64(p+16)+load64(axis+16)*scale/1000000000);
}
fn puppy_mate_axis_bar(buf,p,dir,perp,len,half_w,rgb) {
    let tip=puppy_mate_vec_add(p,dir,len);
    let a=puppy_mate_vec_add(p,perp,-half_w);
    let b=puppy_mate_vec_add(p,perp,half_w);
    let c=puppy_mate_vec_add(tip,perp,half_w);
    let d=puppy_mate_vec_add(tip,perp,-half_w);
    puppy_edge_quad(buf,a,b,c,d,rgb);
    return 1;
}
fn puppy_mate_point_depth_mm(point) {
    let distance=puppy_radius*puppy_zoom/100+2;
    if puppy_orthographic {return distance;}
    let eye=puppy_eye(distance);let fwd=puppy_cam_basis+48;
    let dx=(load64(point)-load64(puppy_pan))/1000000-load64(eye);
    let dy=(load64(point+8)-load64(puppy_pan+8))/1000000-load64(eye+8);
    let dz=(load64(point+16)-load64(puppy_pan+16))/1000000-load64(eye+16);
    let d=(dx*load64(fwd)+dy*load64(fwd+8)+dz*load64(fwd+16))/1000000;
    if d<2 {d=2;}
    return d;
}
fn puppy_mate_gizmo_build(point,z_axis,ring_rgb,sector_rgb,fill_buf,line_buf) {
    let z=cg_normal(z_axis);
    if !z {z=cg_v(0,0,1000000000);}
    let helper=cg_v(1000000000,0,0);
    if cg_abs(load64(z))>=900000000 {helper=cg_v(0,1000000000,0);}
    let y=cg_normal(cg_cross(z,helper));
    let x=cg_normal(cg_cross(y,z));
    if !x || !y {return 0;}
    let depth=puppy_mate_point_depth_mm(point);
    let h=gui_height(load64(puppy_device));if h<1 {h=640;}
    let rad=puppy_limit(depth*23000000/h,50000,200000000);
    let r_in=rad*64/100;
    let r_dot=rad*20/100;
    let c=puppy_mate_vec_add(point,z,rad/14);
    let dark=0x1e3c48;
    let segs=24;let i=0;
    while i<segs {
        let a0=i*360000/segs;let a1=((i+1)%segs)*360000/segs;
        let c0=cg_cos(a0);let s0=cg_sin(a0);
        let c1=cg_cos(a1);let s1=cg_sin(a1);
        let d0x=(load64(x)/1000*c0+load64(y)/1000*s0)/1000;
        let d0y=(load64(x+8)/1000*c0+load64(y+8)/1000*s0)/1000;
        let d0z=(load64(x+16)/1000*c0+load64(y+16)/1000*s0)/1000;
        let d1x=(load64(x)/1000*c1+load64(y)/1000*s1)/1000;
        let d1y=(load64(x+8)/1000*c1+load64(y+8)/1000*s1)/1000;
        let d1z=(load64(x+16)/1000*c1+load64(y+16)/1000*s1)/1000;
        let dir0=cg_v(d0x,d0y,d0z);let dir1=cg_v(d1x,d1y,d1z);
        let o0=puppy_mate_vec_add(c,dir0,rad);let o1=puppy_mate_vec_add(c,dir1,rad);
        let n0=puppy_mate_vec_add(c,dir0,r_in);let n1=puppy_mate_vec_add(c,dir1,r_in);
        puppy_edge_quad(fill_buf,n0,o0,o1,n1,ring_rgb);
        puppy_face_vertex(line_buf,o0,dark);puppy_face_vertex(line_buf,o1,dark);
        puppy_face_vertex(line_buf,n0,dark);puppy_face_vertex(line_buf,n1,dark);
        // Onshape-style filled 90-degree quadrant wedge (+X to +Y) inside the ring.
        if i<6 {
            puppy_face_vertex(fill_buf,c,sector_rgb);
            puppy_face_vertex(fill_buf,n0,sector_rgb);
            puppy_face_vertex(fill_buf,n1,sector_rgb);
        }
        i=i+1;
    }
    // Crisp dark borders along the 90-degree wedge radii (+X and +Y).
    puppy_face_vertex(line_buf,c,dark);puppy_face_vertex(line_buf,puppy_mate_vec_add(c,x,r_in),dark);
    puppy_face_vertex(line_buf,c,dark);puppy_face_vertex(line_buf,puppy_mate_vec_add(c,y,r_in),dark);
    // Small blue origin dot at center.
    let dot_c=puppy_mate_vec_add(c,z,rad/18);
    let q0=puppy_mate_vec_add(puppy_mate_vec_add(dot_c,x,-r_dot),y,-r_dot);
    let q1=puppy_mate_vec_add(puppy_mate_vec_add(dot_c,x,r_dot),y,-r_dot);
    let q2=puppy_mate_vec_add(puppy_mate_vec_add(dot_c,x,r_dot),y,r_dot);
    let q3=puppy_mate_vec_add(puppy_mate_vec_add(dot_c,x,-r_dot),y,r_dot);
    puppy_edge_quad(fill_buf,q0,q1,q2,q3,0x2574f4);
    // Bold RGB coordinate axes: Red (+X), Green (+Y), Blue (+Z primary mate axis).
    let alen=rad*175/100;let aw=rad*11/100;
    puppy_mate_axis_bar(fill_buf,c,x,y,alen,aw,0xe83b3b);
    puppy_mate_axis_bar(fill_buf,c,x,z,alen,aw,0xe83b3b);
    puppy_mate_axis_bar(fill_buf,c,y,x,alen,aw,0x28c758);
    puppy_mate_axis_bar(fill_buf,c,y,z,alen,aw,0x28c758);
    puppy_mate_axis_bar(fill_buf,c,z,x,alen,aw,0x2e7df6);
    puppy_mate_axis_bar(fill_buf,c,z,y,alen,aw,0x2e7df6);
    puppy_face_vertex(line_buf,c,0xe83b3b);puppy_face_vertex(line_buf,puppy_mate_vec_add(c,x,alen),0xe83b3b);
    puppy_face_vertex(line_buf,c,0x28c758);puppy_face_vertex(line_buf,puppy_mate_vec_add(c,y,alen),0x28c758);
    puppy_face_vertex(line_buf,c,0x2e7df6);puppy_face_vertex(line_buf,puppy_mate_vec_add(c,z,alen),0x2e7df6);
    return 1;
}
fn puppy_mate_snap_dot(fill_buf,p,rad) {
    let right=puppy_cam_basis;let up=puppy_cam_basis+24;let fwd=puppy_cam_basis+48;
    let c=puppy_hover_offset(p,fwd,-rad/2);
    let r2=rad*145/100;
    let o0=puppy_hover_offset(puppy_hover_offset(c,right,-r2),up,-r2);
    let o1=puppy_hover_offset(puppy_hover_offset(c,right,r2),up,-r2);
    let o2=puppy_hover_offset(puppy_hover_offset(c,right,r2),up,r2);
    let o3=puppy_hover_offset(puppy_hover_offset(c,right,-r2),up,r2);
    puppy_edge_quad(fill_buf,o0,o1,o2,o3,0x30525c);
    let f=puppy_hover_offset(c,fwd,-rad/4);
    let i0=puppy_hover_offset(puppy_hover_offset(f,right,-rad),up,-rad);
    let i1=puppy_hover_offset(puppy_hover_offset(f,right,rad),up,-rad);
    let i2=puppy_hover_offset(puppy_hover_offset(f,right,rad),up,rad);
    let i3=puppy_hover_offset(puppy_hover_offset(f,right,-rad),up,rad);
    puppy_edge_quad(fill_buf,i0,i1,i2,i3,0xf6faf9);
    return 1;
}
fn puppy_mate_upload_gizmo(slot,point,z_axis,ring_rgb,sector_rgb,extra_snaps) {
    let fill_buf=m_buffer();let line_buf=m_buffer();
    puppy_mate_gizmo_build(point,z_axis,ring_rgb,sector_rgb,fill_buf,line_buf);
    if extra_snaps {
        let h=gui_height(load64(puppy_device));if h<1 {h=640;}
        let i=0;while i<cg_count(extra_snaps) {
            let sp=cg_at(extra_snaps,i);
            let dr=puppy_limit(puppy_mate_point_depth_mm(sp)*5500000/h,25000,50000000);
            puppy_mate_snap_dot(fill_buf,sp,dr);
            i=i+1;
        }
    }
    let fc=load64(fill_buf+8)/16;let lc=load64(line_buf+8)/16;
    if slot==0 {
        if !puppy_mate_hover_fill {puppy_mate_hover_fill=puppy_colored_mesh();}
        if !puppy_mate_hover_line {puppy_mate_hover_line=puppy_colored_mesh();}
        if fc && render_mesh_upload(puppy_mate_hover_fill,m_data(fill_buf),fc,0x88e8) {puppy_mate_hover_fill_count=fc;}else {puppy_mate_hover_fill_count=0;}
        if lc && render_mesh_upload(puppy_mate_hover_line,m_data(line_buf),lc,0x88e8) {puppy_mate_hover_line_count=lc;}else {puppy_mate_hover_line_count=0;}
        return 1;
    }
    if slot==1 {
        if !puppy_first_gizmo_fill {puppy_first_gizmo_fill=puppy_colored_mesh();}
        if !puppy_first_gizmo_line {puppy_first_gizmo_line=puppy_colored_mesh();}
        if fc && render_mesh_upload(puppy_first_gizmo_fill,m_data(fill_buf),fc,0x88e8) {puppy_first_gizmo_fill_count=fc;}else {puppy_first_gizmo_fill_count=0;}
        if lc && render_mesh_upload(puppy_first_gizmo_line,m_data(line_buf),lc,0x88e8) {puppy_first_gizmo_line_count=lc;}else {puppy_first_gizmo_line_count=0;}
        return 1;
    }
    if !puppy_second_gizmo_fill {puppy_second_gizmo_fill=puppy_colored_mesh();}
    if !puppy_second_gizmo_line {puppy_second_gizmo_line=puppy_colored_mesh();}
    if fc && render_mesh_upload(puppy_second_gizmo_fill,m_data(fill_buf),fc,0x88e8) {puppy_second_gizmo_fill_count=fc;}else {puppy_second_gizmo_fill_count=0;}
    if lc && render_mesh_upload(puppy_second_gizmo_line,m_data(line_buf),lc,0x88e8) {puppy_second_gizmo_line_count=lc;}else {puppy_second_gizmo_line_count=0;}
    return 1;
}
fn puppy_mate_vertex_normal(vidx) {
    let sx=0;let sy=0;let sz=0;let i=puppy_hover_vis_first;
    while i<puppy_hover_vis_end {
        let row=puppy_hover_tris+i*72;
        if load64(row)==vidx || load64(row+8)==vidx || load64(row+16)==vidx {
            sx=sx+load64(row+24)/1000;sy=sy+load64(row+32)/1000;sz=sz+load64(row+40)/1000;
        }
        i=i+1;
    }
    let n=cg_normal(cg_v(sx,sy,sz));
    if n {return n;}
    return cg_v(0,0,1000000000);
}
fn puppy_mate_hover_move(x,y) {
    if !puppy_mating || puppy_empty || !puppy_hover_vert_count || puppy_button {
        return puppy_mate_hover_clear();
    }
    let w=gui_width(load64(puppy_device));let h=gui_height(load64(puppy_device));
    if y<76 || y>=h || x<0 || x>=w || puppy_mate_panel_contains(x,y)
        || (puppy_design_open && puppy_design_available() && x<puppy_design_width())
        || (x>=w-104 && y<204) {
        let c1=puppy_hover_clear();let c2=puppy_mate_hover_clear();
        return c1 || c2;
    }
    if !puppy_mate_ensure_vecs() {return 0;}
    // 1. Vertex snap (highest priority, matches pm_pick_body).
    let vidx=puppy_find_visible_vertex(x,y,8500,1);
    if vidx>=0 && vidx<100000 {
        let vp=puppy_hover_vertex_ptr(vidx);
        let vn=puppy_mate_vertex_normal(vidx);
        puppy_hover_kind=1;puppy_hover_index=vidx;puppy_hover_tri_seed=-1;
        puppy_hover_face_fill_count=0;puppy_hover_face_edge_count=0;puppy_hover_count=0;
        m_copy(puppy_mate_hover_pt,vp,24);m_copy(puppy_mate_hover_z,vn,24);
        puppy_mate_hover_valid=1;
        puppy_mate_upload_gizmo(0,vp,vn,0xf2df8d,0xd6c06c,0);
        return 1;
    }
    // 2. CAD Edge snap (midpoint for straight edges, circle center for curved rims).
    if puppy_hover_edge_seg_count {
        let cid=puppy_find_visible_edge(x,y,7,0);
        if cid>=0 {
            let ch=puppy_hover_edge_chains+cid*64;
            let fseg=load64(ch);let sc=load64(ch+8);let flags=load64(ch+24);
            let s0=puppy_hover_edge_segs+fseg*32;
            let s1=puppy_hover_edge_segs+(fseg+sc-1)*32;
            let p0=puppy_hover_verts+load64(s0)*24;
            let p1=puppy_hover_verts+load64(s1+8)*24;
            let pt=0;let ax=0;
            if flags&1 {
                pt=cg_v((load64(p0)+load64(p1))/2,(load64(p0+8)+load64(p1+8))/2,(load64(p0+16)+load64(p1+16))/2);
                ax=cg_normal(cg_sub(p1,p0));
            }else {
                let minx=load64(p0);let miny=load64(p0+8);let minz=load64(p0+16);
                let maxx=minx;let maxy=miny;let maxz=minz;
                let k=0;while k<sc {
                    let sg=puppy_hover_edge_segs+(fseg+k)*32;
                    let va=puppy_hover_verts+load64(sg)*24;let vb=puppy_hover_verts+load64(sg+8)*24;
                    if load64(va)<minx {minx=load64(va);}if load64(va)>maxx {maxx=load64(va);}
                    if load64(va+8)<miny {miny=load64(va+8);}if load64(va+8)>maxy {maxy=load64(va+8);}
                    if load64(va+16)<minz {minz=load64(va+16);}if load64(va+16)>maxz {maxz=load64(va+16);}
                    if load64(vb)<minx {minx=load64(vb);}if load64(vb)>maxx {maxx=load64(vb);}
                    if load64(vb+8)<miny {miny=load64(vb+8);}if load64(vb+8)>maxy {maxy=load64(vb+8);}
                    if load64(vb+16)<minz {minz=load64(vb+16);}if load64(vb+16)>maxz {maxz=load64(vb+16);}
                    k=k+1;
                }
                pt=cg_v(minx/2+maxx/2,miny/2+maxy/2,minz/2+maxz/2);
                let t0=load64(ch+40);
                if t0>=0 && t0<puppy_hover_tri_count {ax=puppy_hover_tris+t0*72+24;}
            }
            if !ax {ax=cg_v(0,0,1000000000);}
            puppy_hover_kind=3;puppy_hover_index=cid;puppy_hover_tri_seed=-1;
            puppy_edge_upload_chain(cid,0,1);
            m_copy(puppy_mate_hover_pt,pt,24);m_copy(puppy_mate_hover_z,ax,24);
            puppy_mate_hover_valid=3;
            puppy_mate_upload_gizmo(0,pt,ax,0xf2df8d,0xd6c06c,0);
            return 1;
        }
    }
    // 3. Face snap (snaps to planar face center with corner/midpoint dots, or ray hit).
    if puppy_hover_tri_count {
        let ray=puppy_ray(x,y);if !ray {cg_error=0;return puppy_mate_hover_clear();}
        let origin=load64(ray);let dir=cg_normal(load64(ray+8));if !dir {cg_error=0;return puppy_mate_hover_clear();}
        let hit=puppy_hover_tri_hit(origin,dir);
        if hit {
            let tri=load64(hit);
            let row=puppy_hover_tris+tri*72;
            let grp=load64(row+56);let fn_vec=row+24;
            let pt=load64(hit+16);
            let snaps=0;
            if puppy_mate_preset {
                // Compute planar face bounding-box center and collect corner/midpoint snap indicators.
                let minx=0;let miny=0;let minz=0;let maxx=0;let maxy=0;let maxz=0;let any=0;
                let planar=1;let corners=cg_array();
                let i=puppy_hover_vis_first;
                while i<puppy_hover_vis_end {
                    let r=puppy_hover_tris+i*72;
                    if load64(r+56)==grp {
                        if cg_dot(r+24,fn_vec)<=999000000 {planar=0;}
                        let c=0;while c<3 {
                            let vi=load64(r+c*8);let vp=puppy_hover_verts+vi*24;
                            if !any {
                                minx=load64(vp);miny=load64(vp+8);minz=load64(vp+16);
                                maxx=minx;maxy=miny;maxz=minz;any=1;
                            }else {
                                if load64(vp)<minx {minx=load64(vp);}if load64(vp)>maxx {maxx=load64(vp);}
                                if load64(vp+8)<miny {miny=load64(vp+8);}if load64(vp+8)>maxy {maxy=load64(vp+8);}
                                if load64(vp+16)<minz {minz=load64(vp+16);}if load64(vp+16)>maxz {maxz=load64(vp+16);}
                            }
                            if puppy_hover_vert_corner && load8(puppy_hover_vert_corner+vi) && cg_count(corners)<16 {
                                let dup=0;let j=0;while j<cg_count(corners) {
                                    if puppy_face_point_near(vp,cg_at(corners,j)) {dup=1;j=cg_count(corners);}
                                    j=j+1;
                                }
                                if !dup {cg_push(corners,vp);}
                            }
                            c=c+1;
                        }
                    }
                    i=i+1;
                }
                if any && planar {
                    pt=cg_v(minx/2+maxx/2,miny/2+maxy/2,minz/2+maxz/2);
                    snaps=cg_array();
                    let k=0;while k<cg_count(corners) {cg_push(snaps,cg_at(corners,k));k=k+1;}
                    // Add edge midpoints for CAD edges belonging to this face's part and lying on this face.
                    let pid=load64(row+48)>>32;
                    let ec=0;while ec<puppy_hover_edge_chain_count && cg_count(snaps)<28 {
                        let ch=puppy_hover_edge_chains+ec*64;
                        if load64(ch+16)==pid && (load64(ch+24)&1) {
                            let t0=load64(ch+40);let t1=load64(ch+48);
                            if (t0>=0 && load64(puppy_hover_tris+t0*72+56)==grp)
                                || (t1>=0 && load64(puppy_hover_tris+t1*72+56)==grp) {
                                let fseg=load64(ch);let sc=load64(ch+8);
                                let ea=puppy_hover_verts+load64(puppy_hover_edge_segs+fseg*32)*24;
                                let eb=puppy_hover_verts+load64(puppy_hover_edge_segs+(fseg+sc-1)*32+8)*24;
                                cg_push(snaps,cg_v((load64(ea)+load64(eb))/2,(load64(ea+8)+load64(eb+8))/2,(load64(ea+16)+load64(eb+16))/2));
                            }
                        }
                        ec=ec+1;
                    }
                }
            }
            puppy_hover_kind=2;puppy_hover_index=-1;puppy_hover_count=0;puppy_hover_tri_seed=tri;
            puppy_hover_build_face(tri);
            m_copy(puppy_mate_hover_pt,pt,24);m_copy(puppy_mate_hover_z,fn_vec,24);
            puppy_mate_hover_valid=2;
            puppy_mate_upload_gizmo(0,pt,fn_vec,0xf2df8d,0xd6c06c,snaps);
            return 1;
        }
    }
    let c1=puppy_hover_clear();let c2=puppy_mate_hover_clear();
    return c1 || c2;
}
fn puppy_mate_mark(hit,second) {
    let mesh=puppy_first_marker;if second {mesh=puppy_second_marker;}
    if !mesh {mesh=puppy_colored_mesh();if second {puppy_second_marker=mesh;}else {puppy_first_marker=mesh;}}
    if !mesh {return 0;}
    let color=0x70edcb;if second {color=0xffce67;}
    let lines=m_buffer();let low=cg_v(0,0,0);let high=cg_v(0,0,0);
    let outline=load64(hit+40);let count=0;let curve=m_eq(load64(hit+24),"Curved edge");
    if outline {count=1;if curve {count=cg_count(outline);}}
    let i=0;while i<count {
        let edge=outline;if curve {edge=cg_at(outline,i);}
        puppy_path_vertex(lines,load64(edge),color,low,high);puppy_path_vertex(lines,load64(edge+8),color,low,high);i=i+1;
    }
    let point=load64(hit);let p=cg_v(load64(point),load64(point+8),load64(point+16));
    let tick=(puppy_radius*puppy_zoom/100+2)*6500000/gui_height(load64(puppy_device));let k=0;
    while k<24 {
        store64(p+k,load64(point+k)-tick);puppy_path_vertex(lines,p,color,low,high);
        store64(p+k,load64(point+k)+tick);puppy_path_vertex(lines,p,color,low,high);store64(p+k,load64(point+k));k=k+8;
    }
    let ok=render_mesh_upload(mesh,m_data(lines),load64(lines+8)/16,0x88e8);
    let slot=1;let rrgb=0x7ee8c4;let srgb=0x5ccaa8;
    if second {slot=2;rrgb=0xffce67;srgb=0xe8aa48;}
    puppy_mate_upload_gizmo(slot,load64(hit),load64(hit+8),rrgb,srgb,0);
    return ok;
}
fn puppy_mate_connector_label(project,id,kind) {
    let name=id;
    let item=cad_project_item(project);
    let inst=pc_find(j_get(j_get(item,"data"),"instances"),id);
    if inst && m_len(j_string(inst,"name")) {name=j_string(inst,"name");}
    if !kind || !m_len(kind) {kind="Connector";}
    return m_cat(name,m_cat(" (",m_cat(kind,")")));
}
fn puppy_mate_element(project,hit) {
    // In preset panel mode, snap Face clicks to the hovered face center shown by the 3D gizmo.
    if puppy_mate_preset && m_eq(load64(hit+24),"Face") && puppy_mate_hover_valid==2 && puppy_mate_hover_pt {
        m_copy(load64(hit),puppy_mate_hover_pt,24);
    }
    let second_slot=puppy_mate_first!=0;
    let face=pm_element_frame(project,hit,second_slot);if !face {return puppy_title(project,cg_error);}
    let id=j_string(face,"instanceId");
    if puppy_mate_first && m_eq(id,j_string(j_parse(puppy_mate_first+24),"instanceId")) {
        return puppy_title(project,"Pick a vertex, edge or face on a different instance");
    }
    if !puppy_mate_mark(hit,second_slot) {return puppy_title(project,"Cannot draw mate selection");}
    let entry=pc_find(j_parse(puppy_catalog+24),id);if entry {puppy_select_entry(entry);}
    let clabel=puppy_mate_connector_label(project,id,j_string(face,"pickKind"));
    if !puppy_mate_first {
        puppy_mate_first=puppy_snapshot(j_encode(face));
        if puppy_mate_first_label {puppy_drop(puppy_mate_first_label);}
        puppy_mate_first_label=puppy_snapshot(clabel);
        let prompt=m_cat(j_string(face,"pickKind")," selected   |   Pick on the second instance");
        if puppy_mate_preset {prompt=m_cat(puppy_mate_preset_title(puppy_mate_preset),m_cat("   |   ",prompt));}
        return puppy_title(project,prompt);
    }
    puppy_mate_second=puppy_snapshot(j_encode(face));
    if puppy_mate_second_label {puppy_drop(puppy_mate_second_label);}
    puppy_mate_second_label=puppy_snapshot(clabel);
    if puppy_mate_preset {
        puppy_mate_hover_clear();puppy_hover_clear();
        return puppy_mate_update_preview(project);
    }
    return puppy_title(project,m_cat(j_string(face,"pickKind")," selected   |   Choose a mate type"));
}
fn puppy_mate_begin_kind(project,preset) {
    if puppy_empty {return puppy_title(project,"Insert an instance first");}
    if puppy_mating && puppy_mate_preset==preset {
        return puppy_mate_cancel(project);
    }
    let already=puppy_mating;
    puppy_mating=1;puppy_mate_preset=preset;puppy_menu_rows=0;puppy_search_focus(0);puppy_tree_open=0;
    puppy_mate_type_open=0;puppy_toolbar_dirty=1;puppy_tree_dirty=1;
    if !already && puppy_mate_selection_frame {
        let sf=j_parse(puppy_mate_selection_frame+24);
        puppy_mate_first=puppy_snapshot(puppy_mate_selection_frame+24);
        let clabel=puppy_mate_connector_label(project,j_string(sf,"instanceId"),j_string(sf,"pickKind"));
        if puppy_mate_first_label {puppy_drop(puppy_mate_first_label);}
        puppy_mate_first_label=puppy_snapshot(clabel);
    }
    if puppy_mate_first && puppy_mate_second {
        return puppy_mate_update_preview(project);
    }
    if puppy_mate_first {
        return puppy_title(project,m_cat(puppy_mate_preset_title(preset),"   |   Pick on the second instance"));
    }
    return puppy_title(project,m_cat(puppy_mate_preset_title(preset),"   |   Pick a vertex, edge or face on the first instance"));
}
fn puppy_mate_begin(project,hover) {
    if puppy_empty {return puppy_title(project,"Insert an instance first");}
    let in_tree=puppy_tree_open && puppy_pointer_x<puppy_objects_width();
    puppy_mating=1;puppy_mate_preset=0;puppy_menu_rows=0;puppy_search_focus(0);puppy_tree_open=0;puppy_toolbar_dirty=1;
    if puppy_mate_selection_frame {puppy_mate_first=puppy_snapshot(puppy_mate_selection_frame+24);}
    if hover && puppy_pick_id && puppy_pointer_y>=76 && !in_tree {
        let ray=puppy_ray(puppy_pointer_x,puppy_pointer_y);let hit=0;
        if ray {hit=puppy_mate_hit(project,ray);}
        if cg_error {return puppy_title(project,cg_error);}
        if !hit {return puppy_mate_ground(project);}
        if puppy_mate_first && !m_eq(puppy_pick_id+24,load64(load64(hit+16))) {
            return puppy_mate_element(project,hit);
        }
    }
    if puppy_mate_first {return puppy_title(project,"Pick on the second instance");}
    return puppy_title(project,"Pick a vertex, edge or face on the first instance");
}
fn puppy_mate_key(project,key) {
    if key==GUI_KEY_ESCAPE {return puppy_mate_cancel(project);}
    if puppy_mate_preset {
        if (key==40 || key==88) && puppy_mate_first && puppy_mate_second {return puppy_mate_commit_preset(project);}
        if key==9 && puppy_mate_first && puppy_mate_second {
            puppy_mate_flip=!puppy_mate_flip;return puppy_mate_update_preview(project);
        }
        if key==21 && puppy_mate_first && puppy_mate_second {
            puppy_mate_spin=(puppy_mate_spin+1)&3;return puppy_mate_update_preview(project);
        }
        if key==10 && !puppy_mate_second {return puppy_mate_ground(project);}
        if key>=30 && key<=35 {return puppy_standard_view(key-30);}
        if key==39 {return puppy_standard_view(6);}
        if key==74 {return puppy_fit();}
        return 1;
    }
    if key==10 && !puppy_mate_second {return puppy_mate_ground(project);}
    if !puppy_mate_second && key>=30 && key<=35 {return puppy_standard_view(key-30);}
    if puppy_mate_second && key>=30 && key<=34 {
        let kinds=j_parse("[\"fasten\",\"revolute\",\"prismatic\",\"planar\",\"ball\"]");let kind=j_value(sr_arg(kinds,key-30));
        let updated=cad_project_add_mate(project,kind,j_parse(puppy_mate_first+24),j_parse(puppy_mate_second+24));
        return puppy_mate_accept(project,updated,m_cat("Created mate   ",kind));
    }return 1;
}
fn puppy_mate_panel_hit_id(x,y) {
    if !puppy_mating || !puppy_mate_preset {return 0;}
    let r=m_take(32);puppy_mate_panel_rect(r);
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let lx=x-px;let ly=y-py;
    if lx<0 || ly<0 || lx>=pw || ly>=ph {return 0;}
    if ly>=5 && ly<31 {
        if lx>=pw-66 && lx<pw-36 {return 1;} // Apply ✓
        if lx>=pw-32 && lx<pw-6 {return 2;}  // Cancel ✕
    }
    if ly>=40 && ly<68 && lx>=10 && lx<pw-10 {return 3;} // Type dropdown
    let shift=0;
    if puppy_mate_type_open {
        if ly>=68 && ly<68+120 && lx>=10 && lx<pw-10 {
            return 10+(ly-68)/24; // 10..14: Fastened, Revolute, Slider, Planar, Ball
        }
        shift=124;
    }
    let cy=ly-shift;
    if cy>=98 && cy<122 && lx>=pw-32 && lx<pw-12 && puppy_mate_first {return 4;}  // Remove slot 1
    if cy>=124 && cy<148 && lx>=pw-32 && lx<pw-12 && puppy_mate_second {return 5;} // Remove slot 2
    if cy>=164 && cy<196 {
        if lx>=10 && lx<42 {return 6;}   // Flip primary axis
        if lx>=48 && lx<80 {return 7;}   // Rotate secondary axis 90°
        if lx>=86 && lx<152 {return 8;}  // Solve preview
        if lx>=158 && lx<pw-10 && puppy_mate_preset==1 && (puppy_mate_first || puppy_pick_id) {return 9;} // Ground
    }
    return 0;
}
fn puppy_mate_panel_click(project,x,y) {
    let hid=puppy_mate_panel_hit_id(x,y);
    if hid==1 {
        if puppy_mate_first && puppy_mate_second {return puppy_mate_commit_preset(project);}
        return puppy_title(project,"Pick two mate connectors first");
    }
    if hid==2 {return puppy_mate_cancel(project);}
    if hid==3 {puppy_mate_type_open=!puppy_mate_type_open;return 1;}
    if hid>=10 && hid<=14 {
        puppy_mate_preset=hid-9;puppy_mate_type_open=0;puppy_toolbar_dirty=1;
        if puppy_mate_first && puppy_mate_second {return puppy_mate_update_preview(project);}
        if puppy_mate_first {return puppy_title(project,m_cat(puppy_mate_preset_title(puppy_mate_preset),"   |   Pick on the second instance"));}
        return puppy_title(project,m_cat(puppy_mate_preset_title(puppy_mate_preset),"   |   Pick a vertex, edge or face on the first instance"));
    }
    if hid==4 {
        puppy_mate_restore_preview();
        puppy_mate_clear_first();
        // Promote slot 2 into slot 1 if slot 2 was populated so picking continues smoothly.
        if puppy_mate_second {
            puppy_mate_first=puppy_mate_second;puppy_mate_second=0;
            puppy_mate_first_label=puppy_mate_second_label;puppy_mate_second_label=0;
            puppy_first_gizmo_fill_count=puppy_second_gizmo_fill_count;puppy_second_gizmo_fill_count=0;
            puppy_first_gizmo_line_count=puppy_second_gizmo_line_count;puppy_second_gizmo_line_count=0;
            let tmp=puppy_first_gizmo_fill;puppy_first_gizmo_fill=puppy_second_gizmo_fill;puppy_second_gizmo_fill=tmp;
            tmp=puppy_first_gizmo_line;puppy_first_gizmo_line=puppy_second_gizmo_line;puppy_second_gizmo_line=tmp;
            return puppy_title(project,m_cat(puppy_mate_preset_title(puppy_mate_preset),"   |   Pick on the second instance"));
        }
        return puppy_title(project,m_cat(puppy_mate_preset_title(puppy_mate_preset),"   |   Pick a vertex, edge or face on the first instance"));
    }
    if hid==5 {
        puppy_mate_restore_preview();
        puppy_mate_clear_second();
        return puppy_title(project,m_cat(puppy_mate_preset_title(puppy_mate_preset),"   |   Pick on the second instance"));
    }
    if hid==6 {
        puppy_mate_flip=!puppy_mate_flip;
        if puppy_mate_first && puppy_mate_second {return puppy_mate_update_preview(project);}
        return puppy_title(project,"Flipped primary mate axis");
    }
    if hid==7 {
        puppy_mate_spin=(puppy_mate_spin+1)&3;
        if puppy_mate_first && puppy_mate_second {return puppy_mate_update_preview(project);}
        return puppy_title(project,m_cat("Rotated secondary axis ",m_cat(m_int(puppy_mate_spin*90)," deg")));
    }
    if hid==8 {
        if puppy_mate_first && puppy_mate_second {return puppy_mate_update_preview(project);}
        return puppy_title(project,"Pick two mate connectors to solve");
    }
    if hid==9 {return puppy_mate_ground(project);}
    if puppy_mate_type_open {puppy_mate_type_open=0;return 1;}
    return 1;
}
fn puppy_mate_event(event) {
    if !puppy_mating {return 0;}let kind=gui_event_kind(event);let project=puppy_project_ro();
    if kind==GUI_CLOSE || kind==GUI_QUIT {puppy_mate_cancel(project);return 0;}
    if kind==GUI_KEY_DOWN {return puppy_mate_key(project,gui_event_code(event));}
    let x=gui_event_x(event);let y=gui_event_y(event);
    if kind==GUI_MOUSE_DOWN {
        let button=gui_event_button(event);
        if button==1 && y>=42 && y<68 {
            if puppy_mate_preset {
                let w=gui_width(load64(puppy_device));
                if x>=194 && x<228 {return puppy_mate_begin_kind(project,1);}
                if x>=234 && x<268 {return puppy_mate_begin_kind(project,2);}
                if x>=274 && x<308 {return puppy_mate_begin_kind(project,3);}
                if x>=w-86 && x<w-52 {
                    puppy_collision_mode=!puppy_collision_mode;puppy_toolbar_dirty=1;
                    if puppy_collision_mode {return puppy_title(project,"Collision stop enabled");}
                    return puppy_title(project,"Collision stop disabled");
                }
                if x>=w-46 && x<w-12 {return puppy_fit();}
                return 1;
            }
            return puppy_action_bar(puppy_mate_actions(),0,gui_width(load64(puppy_device)),x);
        }
        if button==1 && puppy_mate_panel_contains(x,y) {
            return puppy_mate_panel_click(project,x,y);
        }
        if y>=76 {
            if puppy_mate_type_open {puppy_mate_type_open=0;}
            if button==2 || button==3 {return puppy_view_down(button,x,y);}
            if button==1 && !puppy_mate_second && !puppy_cube_click(x,y) {
                if puppy_design_open && puppy_design_available() && x<puppy_design_width() {return 1;}
                let ray=puppy_ray(x,y);if !ray {return 1;}
                let hit=puppy_mate_hit(project,ray);if !hit {
                    let message=cg_error;if !message {message="Click a visible vertex, edge or face";}return puppy_title(project,message);
                }
                return puppy_mate_element(project,hit);
            }
        }
    }
    if kind==GUI_MOUSE_MOVE {
        if puppy_button {return puppy_view_move(x,y);}
        let hid=puppy_mate_panel_hit_id(x,y);
        let changed=hid!=puppy_mate_panel_hover;
        puppy_mate_panel_hover=hid;
        if !puppy_mate_second {
            if puppy_mate_hover_move(x,y) {changed=1;}
        }else if puppy_mate_hover_clear() {changed=1;}
        return changed;
    }
    if puppy_button && (kind==GUI_MOUSE_UP || kind==GUI_FOCUS && !gui_event_code(event)) {return puppy_view_end(0);}
    if kind==GUI_WHEEL {
        puppy_zoom_wheel(gui_event_dy(event));
        if !puppy_mate_second {puppy_mate_hover_move(puppy_pointer_x,puppy_pointer_y);}
        return 1;
    }
    return kind!=GUI_RESIZE && kind!=GUI_EXPOSE;
}
fn puppy_mate_draw_3d() {
    if !puppy_mating {return 1;}
    if puppy_mate_first {
        if puppy_first_gizmo_fill_count && !puppy_draw_wire(puppy_first_gizmo_fill,2,4,0,puppy_first_gizmo_fill_count) {return 0;}
        if puppy_first_gizmo_line_count && !puppy_draw_wire(puppy_first_gizmo_line,2,1,0,puppy_first_gizmo_line_count) {return 0;}
        if !puppy_first_gizmo_fill_count && !puppy_draw_lines(puppy_first_marker,2) {return 0;}
    }
    if puppy_mate_second && !puppy_mate_preview_active {
        if puppy_second_gizmo_fill_count && !puppy_draw_wire(puppy_second_gizmo_fill,2,4,0,puppy_second_gizmo_fill_count) {return 0;}
        if puppy_second_gizmo_line_count && !puppy_draw_wire(puppy_second_gizmo_line,2,1,0,puppy_second_gizmo_line_count) {return 0;}
        if !puppy_second_gizmo_fill_count && !puppy_draw_lines(puppy_second_marker,2) {return 0;}
    }
    if puppy_mate_hover_valid && !puppy_mate_second {
        if puppy_mate_hover_fill_count && !puppy_draw_wire(puppy_mate_hover_fill,2,4,0,puppy_mate_hover_fill_count) {return 0;}
        if puppy_mate_hover_line_count && !puppy_draw_wire(puppy_mate_hover_line,2,1,0,puppy_mate_hover_line_count) {return 0;}
    }
    return 1;
}
fn puppy_mate_draw_check(rgb,w,h,x,y,r,g,b) {
    // Crisp checkmark glyph
    puppy_ui_rect(rgb,w,h,x+1,y+6,2,2,r,g,b);
    puppy_ui_rect(rgb,w,h,x+3,y+8,2,2,r,g,b);
    puppy_ui_rect(rgb,w,h,x+5,y+9,2,2,r,g,b);
    puppy_ui_rect(rgb,w,h,x+7,y+7,2,2,r,g,b);
    puppy_ui_rect(rgb,w,h,x+9,y+5,2,2,r,g,b);
    puppy_ui_rect(rgb,w,h,x+11,y+3,2,2,r,g,b);
    puppy_ui_rect(rgb,w,h,x+13,y+1,2,2,r,g,b);
}
fn puppy_mate_draw_x(rgb,w,h,x,y,r,g,b) {
    let i=0;while i<10 {
        puppy_ui_rect(rgb,w,h,x+i,y+i,2,2,r,g,b);
        puppy_ui_rect(rgb,w,h,x+9-i,y+i,2,2,r,g,b);
        i=i+1;
    }
}
fn puppy_mate_draw_flip_icon(rgb,w,h,x,y,active) {
    let r=210;let g=224;let b=222;
    if active {r=143;g=217;b=184;}
    // Opposing diagonal/vertical arrows (Flip primary axis)
    puppy_ui_rect(rgb,w,h,x+4,y+2,2,10,r,g,b);
    puppy_ui_rect(rgb,w,h,x+3,y+3,4,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+2,y+4,6,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+10,y+2,2,10,88,176,255);
    puppy_ui_rect(rgb,w,h,x+9,y+10,4,1,88,176,255);
    puppy_ui_rect(rgb,w,h,x+8,y+9,6,1,88,176,255);
}
fn puppy_mate_draw_spin_icon(rgb,w,h,x,y,active) {
    let r=210;let g=224;let b=222;
    if active {r=143;g=217;b=184;}
    // Circular 90-degree rotation icon
    puppy_ui_rect(rgb,w,h,x+4,y+2,6,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+4,y+12,6,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+2,y+4,1,6,r,g,b);
    puppy_ui_rect(rgb,w,h,x+11,y+4,1,6,r,g,b);
    puppy_ui_rect(rgb,w,h,x+3,y+3,1,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+10,y+3,1,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+3,y+11,1,1,r,g,b);
    puppy_ui_rect(rgb,w,h,x+10,y+11,1,1,r,g,b);
    // Arrowhead at top-right in sky blue
    puppy_ui_rect(rgb,w,h,x+9,y+1,3,2,88,176,255);
    puppy_ui_rect(rgb,w,h,x+11,y+2,2,3,88,176,255);
}
fn puppy_mate_panel_draw(pw_px,ph_px) {
    if !puppy_mating || !puppy_mate_preset {return 1;}
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    if !w || !h {return 1;}
    let rect=m_take(32);puppy_mate_panel_rect(rect);
    let px=load64(rect);let py=load64(rect+8);let pw=load64(rect+16);let ph=load64(rect+24);
    let rgb=m_take(pw*ph*4);
    // Outer frame + dark panel background
    puppy_ui_rect(rgb,pw,ph,0,0,pw,ph,89,111,109);
    puppy_ui_rect(rgb,pw,ph,1,1,pw-2,ph-2,27,39,43);
    // Header bar
    puppy_ui_rect(rgb,pw,ph,1,1,pw-2,34,34,49,54);
    puppy_ui_rect(rgb,pw,ph,1,35,pw-2,1,64,86,88);
    let project=puppy_project_ro();
    let mcount=cg_j_count(j_get(j_get(cad_project_item(project),"data"),"mates"))+1;
    let heading=m_cat(puppy_mate_preset_name(puppy_mate_preset),m_cat(" ",m_int(mcount)));
    puppy_ui_text(rgb,pw,ph,12,23,heading,pw-72);
    // Apply ✓ button
    let ready=puppy_mate_first && puppy_mate_second;
    let ar=44;let ag=60;let ab=62;let cr=118;let cg_c=136;let cb=136;
    if ready {
        ar=54;ag=146;ab=96;cr=248;cg_c=252;cb=250;
        if puppy_mate_panel_hover==1 {ar=68;ag=168;ab=112;}
    }
    puppy_ui_rect(rgb,pw,ph,pw-66,5,30,26,ar,ag,ab);
    puppy_mate_draw_check(rgb,pw,ph,pw-58,12,cr,cg_c,cb);
    // Cancel ✕ button
    let xr=44;let xg=58;let xb=60;
    if puppy_mate_panel_hover==2 {xr=72;xg=44;xb=48;}
    puppy_ui_rect(rgb,pw,ph,pw-32,5,26,26,xr,xg,xb);
    puppy_mate_draw_x(rgb,pw,ph,pw-24,13,230,96,96);
    // Mate type selector dropdown
    let dr=36;let dg=52;let db=56;
    if puppy_mate_panel_hover==3 || puppy_mate_type_open {dr=48;dg=68;db=72;}
    puppy_ui_rect(rgb,pw,ph,10,41,pw-20,27,76,100,102);
    puppy_ui_rect(rgb,pw,ph,11,42,pw-22,25,dr,dg,db);
    puppy_ui_text(rgb,pw,ph,18,60,puppy_mate_preset_name(puppy_mate_preset),pw-36);
    let k=0;while k<4 {puppy_ui_rect(rgb,pw,ph,pw-26+k,52+k,8-2*k,1,168,196,192);k=k+1;}
    let shift=0;
    if puppy_mate_type_open {
        puppy_ui_rect(rgb,pw,ph,10,68,pw-20,122,89,111,109);
        let ti=0;while ti<5 {
            let ty=69+ti*24;
            let tr=30;let tg=43;let tb=47;
            if puppy_mate_panel_hover==10+ti || puppy_mate_preset==ti+1 {tr=48;tg=72;tb=70;}
            puppy_ui_rect(rgb,pw,ph,11,ty,pw-22,23,tr,tg,tb);
            if puppy_mate_preset==ti+1 {puppy_ui_rect(rgb,pw,ph,11,ty+2,3,19,143,217,184);}
            puppy_ui_text(rgb,pw,ph,20,ty+16,puppy_mate_preset_name(ti+1),pw-18);
            ti=ti+1;
        }
        shift=124;
    }
    // Mate connectors box
    let by=76+shift;
    let br=88;let bg=176;let bb=255;
    if ready {br=143;bg=217;bb=184;}
    puppy_ui_rect(rgb,pw,ph,10,by,pw-20,78,br,bg,bb);
    puppy_ui_rect(rgb,pw,ph,11,by+1,pw-22,76,19,30,34);
    puppy_ui_tinted_text(rgb,pw,ph,18,by+16,"Mate connectors",pw-18,puppy_toolbar_font,156);
    // Slot 1
    let s1y=by+22;
    if puppy_mate_first {
        puppy_ui_rect(rgb,pw,ph,15,s1y,pw-30,22,34,54,54);
        puppy_ui_rect(rgb,pw,ph,20,s1y+8,6,6,112,237,203);
        let l1="Connector 1";if puppy_mate_first_label {l1=puppy_mate_first_label+24;}
        puppy_ui_text(rgb,pw,ph,31,s1y+16,l1,pw-34);
        let c1t=170;if puppy_mate_panel_hover==4 {c1t=245;}
        puppy_ui_tinted_text(rgb,pw,ph,pw-28,s1y+16,"×",pw-14,puppy_toolbar_font,c1t);
    }else {
        puppy_ui_tinted_text(rgb,pw,ph,18,s1y+16,"1. Hover & click 1st part...",pw-18,puppy_toolbar_font,134);
    }
    // Slot 2
    let s2y=by+48;
    if puppy_mate_second {
        puppy_ui_rect(rgb,pw,ph,15,s2y,pw-30,22,48,50,40);
        puppy_ui_rect(rgb,pw,ph,20,s2y+8,6,6,255,206,103);
        let l2="Connector 2";if puppy_mate_second_label {l2=puppy_mate_second_label+24;}
        puppy_ui_text(rgb,pw,ph,31,s2y+16,l2,pw-34);
        let c2t=170;if puppy_mate_panel_hover==5 {c2t=245;}
        puppy_ui_tinted_text(rgb,pw,ph,pw-28,s2y+16,"×",pw-14,puppy_toolbar_font,c2t);
    }else {
        puppy_ui_tinted_text(rgb,pw,ph,18,s2y+16,"2. Hover & click 2nd part...",pw-18,puppy_toolbar_font,134);
    }
    // Bottom action row: Flip axis, Rotate 90°, Solve, Ground
    let ay=164+shift;
    let fr=42;let fg=58;let fb=62;if puppy_mate_panel_hover==6 {fr=58;fg=80;fb=84;}
    puppy_ui_rect(rgb,pw,ph,10,ay,32,28,fr,fg,fb);
    puppy_mate_draw_flip_icon(rgb,pw,ph,19,ay+7,puppy_mate_flip);
    if puppy_mate_flip {puppy_ui_rect(rgb,pw,ph,10,ay+26,32,2,143,217,184);}
    let sr=42;let sg=58;let sb=62;if puppy_mate_panel_hover==7 {sr=58;sg=80;sb=84;}
    puppy_ui_rect(rgb,pw,ph,48,ay,32,28,sr,sg,sb);
    puppy_mate_draw_spin_icon(rgb,pw,ph,57,ay+7,puppy_mate_spin>0);
    if puppy_mate_spin {puppy_ui_rect(rgb,pw,ph,48,ay+26,32,2,143,217,184);}
    let vr=44;let vg=64;let vb=66;if puppy_mate_panel_hover==8 {vr=60;vg=86;vb=90;}
    puppy_ui_rect(rgb,pw,ph,86,ay,66,28,vr,vg,vb);
    puppy_ui_text(rgb,pw,ph,101,ay+19,"Solve",148);
    if puppy_mate_preset==1 && (puppy_mate_first || puppy_pick_id) {
        let gr=44;let gg=64;let gb=66;if puppy_mate_panel_hover==9 {gr=60;gg=86;gb=90;}
        puppy_ui_rect(rgb,pw,ph,158,ay,pw-168,28,gr,gg,gb);
        puppy_ui_text(rgb,pw,ph,169,ay+19,"Ground",pw-14);
    }
    if !puppy_mate_panel_tex {
        let p=m_take(8);store64(p,0);render_gl(puppy_device,"glGenTextures",1,p,0,0,0,0);
        puppy_mate_panel_tex=render_track(puppy_device,4,gui__u32(p));
        if !puppy_mate_panel_tex {return 0;}
    }
    render_gl(puppy_device,"glUseProgram",puppy_toolbar_program,0,0,0,0,0);
    render_gl(puppy_device,"glActiveTexture",0x84c0,0,0,0,0,0);
    render_gl(puppy_device,"glBindTexture",0x0de1,puppy_mate_panel_tex,0,0,0,0);
    puppy_ui_upload(rgb,pw,ph);
    let x0=px*pw_px/w;let x1=(px+pw)*pw_px/w;
    let y0=ph_px-(py+ph)*ph_px/h;let y1=ph_px-py*ph_px/h;
    render_gl(puppy_device,"glViewport",x0,y0,x1-x0,y1-y0,0,0);
    render_gl(puppy_device,"glDisable",0x0b71,0,0,0,0,0);
    render_gl(puppy_device,"glDisable",0x0b44,0,0,0,0,0);
    return render_draw(puppy_device,puppy_toolbar_vao,4,0,3);
}

fn puppy_mate_selection(id) {
    puppy_placement_open=0;puppy_placement_slot=-1;
    if puppy_selected_mate {puppy_drop(puppy_selected_mate);puppy_selected_mate=0;}
    if id {puppy_selected_mate=puppy_snapshot(id);}return 1;
}
fn puppy_mate_name(mate) {
    let label=j_string(mate,"name");if !m_len(label) {label=j_string(mate,"id");}return label;
}
fn puppy_other_instance(data,mate,id) {
    let other=j_string(j_get(mate,"a"),"instanceId");if m_eq(other,id) {other=j_string(j_get(mate,"b"),"instanceId");}
    if !m_len(other) {return "World";}let name=j_string(pc_find(j_get(data,"instances"),other),"name");
    if m_len(name) {return name;}return other;
}
fn puppy_restore_mate_pick(owner,id) {
    let part=pc_find(j_parse(puppy_catalog+24),owner);if part {puppy_select_entry(part);puppy_mate_selection(id);}return 1;
}
fn puppy_delete_selection(project) {
    if !puppy_pick_id {return puppy_title(project,"Select an instance or mate to remove");}
    let owner=m_slice(puppy_pick_id+24,m_len(puppy_pick_id+24));let result=0;let label=0;
    if puppy_selected_mate {
        let id=puppy_selected_mate+24;label=m_cat("Removed mate   ",id);result=cad_project_remove_mate(project,id);
    }else {label=m_cat("Removed instance   ",owner);result=cad_project_remove_instance(project,owner);owner=0;}
    if !result || !puppy_refresh(result) {return puppy_title(project,cg_error);}
    if owner {puppy_restore_mate_pick(owner,0);}puppy_push(result);return puppy_title(result,label);
}
