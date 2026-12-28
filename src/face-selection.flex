// Highlight the clicked connected planar face region or sharp crease edge.
global puppy_face_fill_mesh=0;
global puppy_face_edge_mesh=0;
global puppy_face_tube_mesh=0;
global puppy_face_fill_count=0;
global puppy_face_edge_count=0;
global puppy_face_tube_count=0;
global puppy_selected_face=0;
global puppy_selected_edge=0;
global puppy_selected_vertex=0;
global puppy_sel_vx=0;
global puppy_sel_vy=0;
global puppy_sel_vz=0;
global puppy_sel_vert_mesh=0;
global puppy_sel_vert_count=0;
global puppy_sel_face_normal=0;
global puppy_sel_face_normal_valid=0;
global puppy_sel_face_point=0;
global puppy_sel_face_key=0;
global puppy_sel_edge_key=0;
global puppy_sel_edge_length=0;
global puppy_tree_fill_mesh=0;
global puppy_tree_fill_count=0;
global puppy_tree_edge_mesh=0;
global puppy_tree_edge_count=0;
global puppy_hover_verts=0;
global puppy_hover_vert_count=0;
global puppy_hover_vert_bytes=0;
global puppy_hover_vert_corner=0;
global puppy_hover_vert_corner_bytes=0;
global puppy_hover_tris=0;
global puppy_hover_tri_count=0;
global puppy_hover_tri_bytes=0;
global puppy_hover_tri_norms=0;
global puppy_hover_tri_norms_bytes=0;
global puppy_hover_raw_tri_count=0;
global puppy_hover_complete=0;
global puppy_hover_vis_first=0;
global puppy_hover_vis_end=0;
global puppy_hover_edge_segs=0;
global puppy_hover_edge_seg_count=0;
global puppy_hover_edge_seg_bytes=0;
global puppy_hover_edge_chains=0;
global puppy_hover_edge_chain_count=0;
global puppy_hover_edge_chain_bytes=0;
global puppy_hover_skverts=0;
global puppy_hover_skvert_count=0;
global puppy_hover_skvert_bytes=0;
global puppy_hover_skedges=0;
global puppy_hover_skedge_count=0;
global puppy_hover_skedge_bytes=0;
global puppy_hover_skchains=0;
global puppy_hover_skchain_count=0;
global puppy_hover_skchain_bytes=0;
global puppy_hover_kind=0;
global puppy_hover_index=-1;
global puppy_hover_tri_seed=-1;
global puppy_hover_mesh=0;
global puppy_hover_count=0;
global puppy_hover_face_fill_mesh=0;
global puppy_hover_face_fill_count=0;
global puppy_hover_face_edge_mesh=0;
global puppy_hover_face_edge_count=0;
global puppy_hover_part_boxes=0;
global puppy_hover_part_count=0;
global puppy_hover_part_box_bytes=0;
global puppy_hover_sminx=0;
global puppy_hover_sminy=0;
global puppy_hover_sminz=0;
global puppy_hover_smaxx=0;
global puppy_hover_smaxy=0;
global puppy_hover_smaxz=0;
global puppy_hover_sbox_valid=0;
global puppy_hover_vert_tri=0;
global puppy_hover_vert_tri_bytes=0;
global puppy_hover_corners=0;
global puppy_hover_corner_count=0;
global puppy_hover_corner_bytes=0;
global puppy_hover_part_chain_head=0;
global puppy_hover_part_chain_bytes=0;
global puppy_hover_chain_next=0;
global puppy_hover_chain_next_bytes=0;

fn puppy_hover_clear_solid() {
    let changed=puppy_hover_kind!=0 || puppy_hover_index>=0 || puppy_hover_count!=0
        || puppy_hover_face_fill_count!=0 || puppy_hover_face_edge_count!=0;
    puppy_hover_kind=0;puppy_hover_index=-1;puppy_hover_tri_seed=-1;
    puppy_hover_count=0;puppy_hover_face_fill_count=0;puppy_hover_face_edge_count=0;
    return changed;
}
fn puppy_hover_clear() {
    let changed=puppy_hover_clear_solid();
    let pchanged=puppy_planes_hover_clear_3d();
    let bchanged=puppy_pcb3d_hov_clear();
    return changed || pchanged || bchanged;
}
fn puppy_hover_free_skverts() {
    if puppy_hover_skverts {syscall(11,puppy_hover_skverts,puppy_hover_skvert_bytes,0,0,0,0);puppy_hover_skverts=0;}
    puppy_hover_skvert_count=0;puppy_hover_skvert_bytes=0;
    if puppy_hover_skedges {syscall(11,puppy_hover_skedges,puppy_hover_skedge_bytes,0,0,0,0);puppy_hover_skedges=0;}
    puppy_hover_skedge_count=0;puppy_hover_skedge_bytes=0;
    if puppy_hover_skchains {syscall(11,puppy_hover_skchains,puppy_hover_skchain_bytes,0,0,0,0);puppy_hover_skchains=0;}
    puppy_hover_skchain_count=0;puppy_hover_skchain_bytes=0;
    return 1;
}
fn puppy_hover_free_cache() {
    if puppy_hover_verts {syscall(11,puppy_hover_verts,puppy_hover_vert_bytes,0,0,0,0);puppy_hover_verts=0;}
    puppy_hover_vert_count=0;puppy_hover_vert_bytes=0;
    if puppy_hover_vert_corner {syscall(11,puppy_hover_vert_corner,puppy_hover_vert_corner_bytes,0,0,0,0);puppy_hover_vert_corner=0;}
    puppy_hover_vert_corner_bytes=0;
    if puppy_hover_tris {syscall(11,puppy_hover_tris,puppy_hover_tri_bytes,0,0,0,0);puppy_hover_tris=0;}
    puppy_hover_tri_count=0;puppy_hover_tri_bytes=0;
    if puppy_hover_tri_norms {syscall(11,puppy_hover_tri_norms,puppy_hover_tri_norms_bytes,0,0,0,0);puppy_hover_tri_norms=0;}
    puppy_hover_tri_norms_bytes=0;puppy_hover_raw_tri_count=0;puppy_hover_complete=0;
    if puppy_hover_edge_segs {syscall(11,puppy_hover_edge_segs,puppy_hover_edge_seg_bytes,0,0,0,0);puppy_hover_edge_segs=0;}
    puppy_hover_edge_seg_count=0;puppy_hover_edge_seg_bytes=0;
    if puppy_hover_edge_chains {syscall(11,puppy_hover_edge_chains,puppy_hover_edge_chain_bytes,0,0,0,0);puppy_hover_edge_chains=0;}
    puppy_hover_edge_chain_count=0;puppy_hover_edge_chain_bytes=0;
    if puppy_hover_part_boxes {syscall(11,puppy_hover_part_boxes,puppy_hover_part_box_bytes,0,0,0,0);puppy_hover_part_boxes=0;}
    puppy_hover_part_count=0;puppy_hover_part_box_bytes=0;
    puppy_hover_sminx=0;puppy_hover_sminy=0;puppy_hover_sminz=0;
    puppy_hover_smaxx=0;puppy_hover_smaxy=0;puppy_hover_smaxz=0;
    puppy_hover_sbox_valid=0;
    if puppy_hover_vert_tri {syscall(11,puppy_hover_vert_tri,puppy_hover_vert_tri_bytes,0,0,0,0);puppy_hover_vert_tri=0;}
    puppy_hover_vert_tri_bytes=0;
    if puppy_hover_corners {syscall(11,puppy_hover_corners,puppy_hover_corner_bytes,0,0,0,0);puppy_hover_corners=0;}
    puppy_hover_corner_count=0;puppy_hover_corner_bytes=0;
    if puppy_hover_part_chain_head {syscall(11,puppy_hover_part_chain_head,puppy_hover_part_chain_bytes,0,0,0,0);puppy_hover_part_chain_head=0;}
    puppy_hover_part_chain_bytes=0;
    if puppy_hover_chain_next {syscall(11,puppy_hover_chain_next,puppy_hover_chain_next_bytes,0,0,0,0);puppy_hover_chain_next=0;}
    puppy_hover_chain_next_bytes=0;
    puppy_hover_vis_first=0;puppy_hover_vis_end=0;
    return puppy_hover_clear();
}
fn puppy_tree_highlight_clear() {
    puppy_tree_fill_count=0;puppy_tree_edge_count=0;
    return 1;
}
fn puppy_face_clear() {
    puppy_face_fill_count=0;puppy_face_edge_count=0;puppy_face_tube_count=0;
    puppy_tree_highlight_clear();
    puppy_selected_vertex=0;puppy_sel_vert_count=0;puppy_sel_face_normal_valid=0;
    puppy_sel_face_key=0;puppy_sel_edge_key=0;puppy_sel_edge_length=0;
    if puppy_selected_face {puppy_drop(puppy_selected_face);puppy_selected_face=0;}
    if puppy_selected_edge {puppy_drop(puppy_selected_edge);puppy_selected_edge=0;}
    return 1;
}
fn puppy_face_close() {
    puppy_face_clear();puppy_hover_free_cache();puppy_hover_free_skverts();
    render_mesh_close(puppy_face_fill_mesh);render_mesh_close(puppy_face_edge_mesh);
    render_mesh_close(puppy_tree_fill_mesh);render_mesh_close(puppy_tree_edge_mesh);
    render_mesh_close(puppy_face_tube_mesh);render_mesh_close(puppy_hover_mesh);
    render_mesh_close(puppy_sel_vert_mesh);
    render_mesh_close(puppy_hover_face_fill_mesh);render_mesh_close(puppy_hover_face_edge_mesh);
    puppy_face_fill_mesh=0;puppy_face_edge_mesh=0;puppy_face_tube_mesh=0;puppy_hover_mesh=0;puppy_sel_vert_mesh=0;
    puppy_tree_fill_mesh=0;puppy_tree_edge_mesh=0;
    puppy_hover_face_fill_mesh=0;puppy_hover_face_edge_mesh=0;
    return 1;
}
fn puppy_face_point_near(a,b) {
    return cg_abs(load64(a)-load64(b))<=5000 && cg_abs(load64(a+8)-load64(b+8))<=5000
        && cg_abs(load64(a+16)-load64(b+16))<=5000;
}
fn puppy_face_point_on_seg(p,a,b) {
    if puppy_face_point_near(p,a) || puppy_face_point_near(p,b) {return -1;}
    let dx=(load64(b)-load64(a))/1000;let dy=(load64(b+8)-load64(a+8))/1000;let dz=(load64(b+16)-load64(a+16))/1000;
    let len2=dx*dx+dy*dy+dz*dz;if len2<=25 {return -1;}
    let px=(load64(p)-load64(a))/1000;let py=(load64(p+8)-load64(a+8))/1000;let pz=(load64(p+16)-load64(a+16))/1000;
    let dot=px*dx+py*dy+pz*dz;if dot<=0 || dot>=len2 {return -1;}
    let len=cg_sqrt(len2);if !len {return -1;}
    let cx=py*dz-pz*dy;let cy=pz*dx-px*dz;let cz=px*dy-py*dx;
    if cg_abs(cx)>5*len || cg_abs(cy)>5*len || cg_abs(cz)>5*len {return -1;}
    return dot;
}
fn puppy_face_vertex_on_poly(verts,p) {
    let n=cg_count(verts);let i=0;
    while i<n {
        if puppy_face_point_on_seg(p,cg_at(verts,i),cg_at(verts,(i+1)%n))>0 {return 1;}
        i=i+1;
    }
    return 0;
}
fn puppy_face_polys_touch(pa,pb) {
    let va=load64(pa);let vb=load64(pb);let na=cg_count(va);let nb=cg_count(vb);
    let i=0;while i<na {
        let a=cg_at(va,i);let j=0;
        while j<nb {
            if puppy_face_point_near(a,cg_at(vb,j)) {return 1;}
            j=j+1;
        }
        if puppy_face_vertex_on_poly(vb,a) {return 1;}
        i=i+1;
    }
    let j=0;while j<nb {
        if puppy_face_vertex_on_poly(va,cg_at(vb,j)) {return 1;}
        j=j+1;
    }
    return 0;
}
fn puppy_face_vertex(buf,p,rgb) {
    let v=m_take(16);let k=0;
    while k<3 {render_float(v+k*4,load64(p+k*8),1000000000);k=k+1;}
    puppy_vertex_color(v,rgb);return m_append(buf,v,16);
}
fn puppy_shaded_vertex(buf,p,rgb,norm_ptr) {
    let v=m_take(28);let k=0;
    while k<3 {render_float(v+k*4,load64(p+k*8),1000000000);k=k+1;}
    puppy_vertex_color(v,rgb);
    if norm_ptr {m_copy(v+16,norm_ptr,12);}else {gui__zero(v+16,12);}
    return m_append(buf,v,28);
}
fn puppy_face_seed(plane,point) {
    let count=cg_count(plane);let best=0;let best_dist=0x7fffffffffffffff;let i=0;
    while i<count {
        let verts=load64(cg_at(plane,i));let n=cg_count(verts);
        let sx=0;let sy=0;let sz=0;let j=0;
        while j<n {
            let p=cg_at(verts,j);sx=sx+load64(p)/1000;sy=sy+load64(p+8)/1000;sz=sz+load64(p+16)/1000;j=j+1;
        }
        let dx=sx/n-load64(point)/1000;let dy=sy/n-load64(point+8)/1000;let dz=sz/n-load64(point+16)/1000;
        let d=dx*dx+dy*dy+dz*dz;
        if d<best_dist {best_dist=d;best=i;}
        i=i+1;
    }
    return best;
}
fn puppy_face_add_unique(points,p) {
    let n=cg_count(points);if n>=512 {return 0;}
    let i=0;while i<n {
        if puppy_face_point_near(cg_at(points,i),p) {return 0;}
        i=i+1;
    }
    cg_push(points,p);return 1;
}
fn puppy_face_emit_split_edge(segs,all_pts,a,b) {
    if puppy_face_point_near(a,b) {return 0;}
    let hits=cg_array();let i=0;let total=cg_count(all_pts);
    while i<total {
        let p=cg_at(all_pts,i);let t=puppy_face_point_on_seg(p,a,b);
        if t>0 {cg_push(hits,cg_v(p,t,0));}
        i=i+1;
    }
    let m=cg_count(hits);let hdata=load64(hits+16);let j=1;
    while j<m {
        let key=load64(hdata+j*8);let kt=load64(key+8);let k=j-1;
        while k>=0 && load64(load64(hdata+k*8)+8)>kt {
            store64(hdata+(k+1)*8,load64(hdata+k*8));k=k-1;
        }
        store64(hdata+(k+1)*8,key);j=j+1;
    }
    let prev=a;i=0;
    while i<m {
        let next=load64(cg_at(hits,i));
        if !puppy_face_point_near(prev,next) {cg_push(segs,cg_v(prev,next,0));prev=next;}
        i=i+1;
    }
    if !puppy_face_point_near(prev,b) {cg_push(segs,cg_v(prev,b,0));}
    return 1;
}
fn puppy_sel_mesh_key(data,count,stride) {
    let sum=count*1000003+1;let i=0;
    while i<count {
        let p=data+i*stride;
        sum=sum+bytes_load32(p)+bytes_load32(p+4)*3+bytes_load32(p+8)*7;
        i=i+1;
    }
    if !sum {sum=1;}
    return sum;
}
fn puppy_face_select(project,ray,hit) {
    puppy_face_clear();
    if !hit {return 0;}
    if puppy_hover_tri_count && ray {
        let origin=load64(ray);let dir=cg_normal(load64(ray+8));
        if dir {
            let thit=puppy_hover_tri_hit(origin,dir);
            if thit {
                let tri=load64(thit);
                let planar=puppy_surface_upload_from_tri(tri,1);
                if planar>0 {
                    if planar==2 {
                        let sn=puppy_hover_tris+tri*72+24;
                        if puppy_sel_face_normal {m_copy(puppy_sel_face_normal,sn,24);puppy_sel_face_normal_valid=1;}
                        if puppy_sel_face_point {m_copy(puppy_sel_face_point,load64(thit+16),24);}
                        if cad_project_part(project) {
                            let face=cad_project_pick_face_in(project,origin,load64(ray+8),puppy_visible_id());
                            if face {puppy_selected_face=puppy_snapshot(j_encode(face));}
                            cg_error=0;
                        }
                    }
                    return 1;
                }
            }
        }
        cg_error=0;
    }
    let point=load64(hit);let normal=load64(hit+8);let body=load64(hit+16);
    if !body {return 0;}
    let faces=load64(body+24);if !faces {return 0;}
    let plane=cg_array();let i=0;let nfaces=cg_count(faces);
    while i<nfaces {
        let poly=cg_at(faces,i);let verts=load64(poly);
        if cg_count(verts)>=3 && cg_dot(load64(poly+8),normal)>999000000 {
            let dist=cg_dot(normal,cg_sub(cg_at(verts,0),point));
            if cg_abs(dist)<10000 {cg_push(plane,poly);}
        }
        i=i+1;
    }
    let count=cg_count(plane);if !count {return 0;}
    let marks=m_take(count*8);gui__zero(marks,count*8);
    let queue=m_take(count*8);let tail=0;i=0;
    while i<count {
        if pc_hit_polygon(cg_at(plane,i),point) {store64(marks+i*8,1);store64(queue+tail*8,i);tail=tail+1;}
        i=i+1;
    }
    if !tail {
        let seed=puppy_face_seed(plane,point);store64(marks+seed*8,1);store64(queue,seed);tail=1;
    }
    let head=0;
    while head<tail {
        let current=cg_at(plane,load64(queue+head*8));let v=0;
        while v<count {
            if !load64(marks+v*8) && puppy_face_polys_touch(current,cg_at(plane,v)) {
                store64(marks+v*8,1);store64(queue+tail*8,v);tail=tail+1;
            }
            v=v+1;
        }
        head=head+1;
    }
    let fill_buf=m_buffer();let all_pts=cg_array();
    let sel_count=tail;i=0;
    while i<sel_count {
        let verts=load64(cg_at(plane,load64(queue+i*8)));let nv=cg_count(verts);
        let j=0;while j<nv {puppy_face_add_unique(all_pts,cg_at(verts,j));j=j+1;}
        let v0=cg_at(verts,0);j=1;
        while j+1<nv {
            puppy_shaded_vertex(fill_buf,v0,0xd48e18,0);
            puppy_shaded_vertex(fill_buf,cg_at(verts,j),0xd48e18,0);
            puppy_shaded_vertex(fill_buf,cg_at(verts,j+1),0xd48e18,0);
            j=j+1;
        }
        i=i+1;
    }
    let fill_verts=load64(fill_buf+8)/28;if !fill_verts {return 0;}
    let segs=cg_array();i=0;
    while i<sel_count {
        let verts=load64(cg_at(plane,load64(queue+i*8)));let nv=cg_count(verts);let j=0;
        while j<nv {
            puppy_face_emit_split_edge(segs,all_pts,cg_at(verts,j),cg_at(verts,(j+1)%nv));
            j=j+1;
        }
        i=i+1;
    }
    let nsegs=cg_count(segs);let cancelled=m_take((nsegs+1)*8);gui__zero(cancelled,(nsegs+1)*8);
    i=0;while i<nsegs {
        if !load64(cancelled+i*8) {
            let si=cg_at(segs,i);let ui=load64(si);let vi=load64(si+8);let j=i+1;
            while j<nsegs {
                if !load64(cancelled+j*8) {
                    let sj=cg_at(segs,j);
                    if puppy_face_point_near(ui,load64(sj+8)) && puppy_face_point_near(vi,load64(sj)) {
                        store64(cancelled+i*8,1);store64(cancelled+j*8,1);j=nsegs;
                    }
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    let edge_buf=m_buffer();i=0;
    while i<nsegs {
        if !load64(cancelled+i*8) {
            let s=cg_at(segs,i);
            puppy_face_vertex(edge_buf,load64(s),0xffa600);
            puppy_face_vertex(edge_buf,load64(s+8),0xffa600);
        }
        i=i+1;
    }
    let edge_verts=load64(edge_buf+8)/16;
    if !puppy_face_fill_mesh {puppy_face_fill_mesh=puppy_shaded_mesh();}
    if !render_mesh_upload(puppy_face_fill_mesh,m_data(fill_buf),fill_verts,0x88e4) {return 0;}
    puppy_face_fill_count=fill_verts;
    puppy_sel_face_key=puppy_sel_mesh_key(m_data(fill_buf),fill_verts,28);
    if puppy_sel_face_normal {m_copy(puppy_sel_face_normal,normal,24);puppy_sel_face_normal_valid=1;}
    if puppy_sel_face_point {m_copy(puppy_sel_face_point,point,24);}
    if edge_verts {
        if !puppy_face_edge_mesh {puppy_face_edge_mesh=puppy_colored_mesh();}
        if render_mesh_upload(puppy_face_edge_mesh,m_data(edge_buf),edge_verts,0x88e4) {
            puppy_face_edge_count=edge_verts;
        }
    }
    if cad_project_part(project) && ray {
        let face=cad_project_pick_face_in(project,load64(ray),load64(ray+8),puppy_visible_id());
        if face {puppy_selected_face=puppy_snapshot(j_encode(face));}
        cg_error=0;
    }
    return 1;
}
fn puppy_edge_offset(p,axis,rad) {
    return cg_v(load64(p)+load64(axis)*rad/1000000000,
                load64(p+8)+load64(axis+8)*rad/1000000000,
                load64(p+16)+load64(axis+16)*rad/1000000000);
}
fn puppy_edge_quad(buf,a0,a1,b1,b0,rgb) {
    puppy_face_vertex(buf,a0,rgb);puppy_face_vertex(buf,a1,rgb);puppy_face_vertex(buf,b1,rgb);
    puppy_face_vertex(buf,a0,rgb);puppy_face_vertex(buf,b1,rgb);return puppy_face_vertex(buf,b0,rgb);
}
fn puppy_edge_seg_length_nm(a,b) {
    let dx=f64_from_i64(load64(b)-load64(a));
    let dy=f64_from_i64(load64(b+8)-load64(a+8));
    let dz=f64_from_i64(load64(b+16)-load64(a+16));
    let s=f64_add(f64_add(f64_mul(dx,dx),f64_mul(dy,dy)),f64_mul(dz,dz));
    return f64_to_i64_round(f64_sqrt(s));
}
fn puppy_edge_append_tube(tube,line,a,b,rad,rgb) {
    let dir=cg_normal(cg_sub(b,a));if !dir {return 0;}
    let ref=cg_v(0,0,1000000);
    if cg_abs(load64(dir+16))>900000000 {ref=cg_v(1000000,0,0);}
    let u=cg_normal(cg_cross(dir,ref));if !u {return 0;}
    let v=cg_normal(cg_cross(dir,cg_v(load64(u)/1000,load64(u+8)/1000,load64(u+16)/1000)));
    if !v {return 0;}
    let a0=puppy_edge_offset(a,u,rad);let a1=puppy_edge_offset(a,v,rad);
    let a2=puppy_edge_offset(a,u,-rad);let a3=puppy_edge_offset(a,v,-rad);
    let b0=puppy_edge_offset(b,u,rad);let b1=puppy_edge_offset(b,v,rad);
    let b2=puppy_edge_offset(b,u,-rad);let b3=puppy_edge_offset(b,v,-rad);
    puppy_edge_quad(tube,a0,a1,b1,b0,rgb);
    puppy_edge_quad(tube,a1,a2,b2,b1,rgb);
    puppy_edge_quad(tube,a2,a3,b3,b2,rgb);
    puppy_edge_quad(tube,a3,a0,b0,b3,rgb);
    puppy_face_vertex(line,a,rgb);puppy_face_vertex(line,b,rgb);
    return 1;
}
fn puppy_edge_upload_chain(chain_id,is_sketch,is_hover) {
    let first=0;let scount=0;let length_nm=0;
    if is_sketch {
        if chain_id<0 || chain_id>=puppy_hover_skchain_count {return 0;}
        let c=puppy_hover_skchains+chain_id*24;
        first=load64(c);scount=load64(c+8);length_nm=load64(c+16);
    }else {
        if chain_id<0 || chain_id>=puppy_hover_edge_chain_count {return 0;}
        let c=puppy_hover_edge_chains+chain_id*64;
        first=load64(c);scount=load64(c+8);length_nm=load64(c+32);
    }
    if scount<1 {return 0;}
    if scount>512 {scount=512;}
    let distance=puppy_distance();
    let h=gui_height(load64(puppy_device));if h<1 {h=640;}
    let rad_scale=2000000;let rgb=0xffa600;
    if is_hover {rad_scale=1650000;rgb=0xffb833;}
    let rad=puppy_limit(distance*rad_scale/h,40000,2500000);
    let tube=m_buffer();let line=m_buffer();
    let key=scount*1000003+(is_sketch+1)*97;let i=0;
    while i<scount {
        let a=0;let b=0;
        if is_sketch {
            let s=puppy_hover_skedges+(first+i)*56;a=s;b=s+24;
        }else {
            let s=puppy_hover_edge_segs+(first+i)*32;
            a=puppy_hover_verts+load64(s)*24;b=puppy_hover_verts+load64(s+8)*24;
        }
        puppy_edge_append_tube(tube,line,a,b,rad,rgb);
        key=key+(load64(a)+load64(b))*31+(load64(a+8)+load64(b+8))*131+(load64(a+16)+load64(b+16))*1009;
        i=i+1;
    }
    let tube_verts=load64(tube+8)/16;let line_verts=load64(line+8)/16;
    if !tube_verts {return 0;}
    if is_hover {
        if !puppy_hover_mesh {puppy_hover_mesh=puppy_colored_mesh();}
        if !render_mesh_upload(puppy_hover_mesh,m_data(tube),tube_verts,0x88e8) {return 0;}
        puppy_hover_count=tube_verts;
        puppy_hover_face_fill_count=0;puppy_hover_face_edge_count=0;
        if line_verts {
            if !puppy_hover_face_edge_mesh {puppy_hover_face_edge_mesh=puppy_colored_mesh();}
            if render_mesh_upload(puppy_hover_face_edge_mesh,m_data(line),line_verts,0x88e8) {
                puppy_hover_face_edge_count=line_verts;
            }
        }
        return 1;
    }
    if !puppy_face_tube_mesh {puppy_face_tube_mesh=puppy_colored_mesh();}
    if !render_mesh_upload(puppy_face_tube_mesh,m_data(tube),tube_verts,0x88e4) {return 0;}
    puppy_face_tube_count=tube_verts;
    if !key {key=1;}
    puppy_sel_edge_key=key;puppy_sel_edge_length=length_nm;
    puppy_face_edge_count=0;
    if line_verts {
        if !puppy_face_edge_mesh {puppy_face_edge_mesh=puppy_colored_mesh();}
        if render_mesh_upload(puppy_face_edge_mesh,m_data(line),line_verts,0x88e4) {puppy_face_edge_count=line_verts;}
    }
    return 1;
}
fn puppy_edge_ray_seg_hit(a,b,origin,dir,px_tol,h,distance) {
    let out=m_take(40);
    if !render_ray_segment_hit(a,b,origin,dir,px_tol,h,distance,puppy_is_ortho(),out) {return 0;}
    return cg_v(load64(out),load64(out+8),cg_v(load64(out+16),load64(out+24),load64(out+32)));
}
fn puppy_ray_box_near(origin,dir,minx,miny,minz,maxx,maxy,maxz,pad_nm) {
    let near=0;let far=200000001;
    let ox=load64(origin);let oy=load64(origin+8);let oz=load64(origin+16);
    let dx=load64(dir);let dy=load64(dir+8);let dz=load64(dir+16);
    let k=0;
    while k<3 {
        let bmin=minx;let bmax=maxx;let ok=ox;let dk=dx;
        if k==1 {bmin=miny;bmax=maxy;ok=oy;dk=dy;}
        else if k==2 {bmin=minz;bmax=maxz;ok=oz;dk=dz;}
        let lo=(bmin-pad_nm-ok)/1000-1;
        let hi=(bmax+pad_nm-ok)/1000+1;
        if cg_abs(lo)>8000000000 || cg_abs(hi)>8000000000 {return 0;}
        if !dk {
            if lo>0 || hi<0 {return -1;}
        }else {
            let a=lo*1000000000/dk;let b=hi*1000000000/dk;
            if a>b {let tmp=a;a=b;b=tmp;}
            if a>near {near=a;}
            if b<far {far=b;}
            if far<near {return -1;}
        }
        k=k+1;
    }
    if near>2 {return near-2;}
    return 0;
}
fn puppy_cand_edge_insert(cands,cand_n,cid,along,d2,p) {
    let i=0;
    while i<cand_n {
        let row=cands+i*48;
        if load64(row)==cid {
            let ea=load64(row+8);let ed2=load64(row+16);
            if !(along<ea || (along==ea && d2<ed2)) {return cand_n;}
            while i+1<cand_n {
                let dst=cands+i*48;let src=dst+48;
                store64(dst,load64(src));store64(dst+8,load64(src+8));store64(dst+16,load64(src+16));
                store64(dst+24,load64(src+24));store64(dst+32,load64(src+32));store64(dst+40,load64(src+40));
                i=i+1;
            }
            cand_n=cand_n-1;
            i=cand_n;
        }
        i=i+1;
    }
    if cand_n>=16 {
        let last=cands+15*48;
        let la=load64(last+8);let ld2=load64(last+16);
        if !(along<la || (along==la && d2<ld2)) {return cand_n;}
    }
    let pos=cand_n;
    if pos>=16 {pos=15;}else {cand_n=cand_n+1;}
    let shifting=1;
    while pos>0 && shifting {
        let prev=cands+(pos-1)*48;
        let pa=load64(prev+8);let pd2=load64(prev+16);
        if along<pa || (along==pa && d2<pd2) {
            let dst=cands+pos*48;
            store64(dst,load64(prev));store64(dst+8,pa);store64(dst+16,pd2);
            store64(dst+24,load64(prev+24));store64(dst+32,load64(prev+32));store64(dst+40,load64(prev+40));
            pos=pos-1;
        }else {
            shifting=0;
        }
    }
    let dst=cands+pos*48;
    store64(dst,cid);store64(dst+8,along);store64(dst+16,d2);
    store64(dst+24,load64(p));store64(dst+32,load64(p+8));store64(dst+40,load64(p+16));
    return cand_n;
}
fn puppy_find_visible_edge(x,y,px_tol,filter_mode) {
    if !puppy_hover_edge_seg_count || !puppy_hover_verts {return -1;}
    let h=gui_height(load64(puppy_device));if h<1 {return -1;}
    let ray=puppy_ray(x,y);if !ray {cg_error=0;return -1;}
    let origin=load64(ray);let dir=cg_normal(load64(ray+8));if !dir {cg_error=0;return -1;}
    let distance=puppy_distance();
    let pad_nm=puppy_limit((distance+puppy_radius_mm()*2)*px_tol*4000/h,200000,5000000000);
    if puppy_hover_sbox_valid && puppy_ray_box_near(origin,dir,puppy_hover_sminx,puppy_hover_sminy,puppy_hover_sminz,puppy_hover_smaxx,puppy_hover_smaxy,puppy_hover_smaxz,pad_nm)<0 {return -1;}
    let cands=m_take(16*48);let cand_n=0;
    let out=m_take(40);let c_p=m_take(24);
    if puppy_hover_part_boxes && puppy_hover_part_count>0 && puppy_hover_part_chain_head && puppy_hover_chain_next {
        let pid=0;
        while pid<puppy_hover_part_count {
            let pb=puppy_hover_part_boxes+pid*64;
            let tf=load64(pb+48);let te=load64(pb+56);
            if te>tf && tf<puppy_hover_vis_end && te>puppy_hover_vis_first && load64(puppy_hover_part_chain_head+pid*8)>=0 {
                let bnear=puppy_ray_box_near(origin,dir,load64(pb),load64(pb+8),load64(pb+16),load64(pb+24),load64(pb+32),load64(pb+40),pad_nm);
                if bnear>=0 && (cand_n<16 || bnear<=load64(cands+15*48+8)+80) {
                    let cid=load64(puppy_hover_part_chain_head+pid*8);
                    while cid>=0 {
                        let c=puppy_hover_edge_chains+cid*64;
                        let flags=load64(c+24);
                        if !filter_mode || (filter_mode==1 && (flags&1)) || (filter_mode==2 && (flags&4)) {
                            let s0=load64(c);let sc=load64(c+8);let j=0;
                            let c_hit=0;let c_along=0x7fffffffffffffff;let c_d2=0x7fffffffffffffff;
                            while j<sc {
                                let s=puppy_hover_edge_segs+(s0+j)*32;
                                let a=puppy_hover_verts+load64(s)*24;let b=puppy_hover_verts+load64(s+8)*24;
                                if render_ray_segment_hit(a,b,origin,dir,px_tol,h,distance,puppy_is_ortho(),out) {
                                    let d2=load64(out);let along=load64(out+8);
                                    if !c_hit || along+80<c_along || (along<=c_along+80 && d2<c_d2) {
                                        c_hit=1;c_along=along;c_d2=d2;
                                        store64(c_p,load64(out+16));store64(c_p+8,load64(out+24));store64(c_p+16,load64(out+32));
                                    }
                                }
                                j=j+1;
                            }
                            if c_hit {cand_n=puppy_cand_edge_insert(cands,cand_n,cid,c_along,c_d2,c_p);}
                        }
                        cid=load64(puppy_hover_chain_next+cid*8);
                    }
                }
            }
            pid=pid+1;
        }
    }else {
        let i=0;
        while i<puppy_hover_edge_seg_count {
            let s=puppy_hover_edge_segs+i*32;let cid=load64(s+16);
            let flags=load64(puppy_hover_edge_chains+cid*64+24);
            if !filter_mode || (filter_mode==1 && (flags&1)) || (filter_mode==2 && (flags&4)) {
                let a=puppy_hover_verts+load64(s)*24;let b=puppy_hover_verts+load64(s+8)*24;
                if render_ray_segment_hit(a,b,origin,dir,px_tol,h,distance,puppy_is_ortho(),out) {
                    cand_n=puppy_cand_edge_insert(cands,cand_n,cid,load64(out+8),load64(out),out+16);
                }
            }
            i=i+1;
        }
    }
    let best=-1;let best_along=0x7fffffffffffffff;let best_d2=0x7fffffffffffffff;
    let k=0;
    while k<cand_n {
        let row=cands+k*48;
        let ca=load64(row+8);let cd2=load64(row+16);
        if best>=0 && ca>best_along+80 {return best;}
        if best<0 || ca+80<best_along || (ca<=best_along+80 && cd2<best_d2) {
            if puppy_hover_vertex_visible(row+24,origin,dir) {
                best=load64(row);best_along=ca;best_d2=cd2;
            }
        }
        k=k+1;
    }
    return best;
}
fn puppy_find_visible_skedge(x,y,px_tol) {
    if !puppy_part_sketch_available() || !puppy_hover_skedge_count {return -1;}
    let h=gui_height(load64(puppy_device));if h<1 {return -1;}
    let ray=puppy_ray(x,y);if !ray {cg_error=0;return -1;}
    let origin=load64(ray);let dir=cg_normal(load64(ray+8));if !dir {cg_error=0;return -1;}
    let distance=puppy_distance();
    let best=-1;let best_along=0x7fffffffffffffff;let best_d2=0x7fffffffffffffff;
    let i=0;
    while i<puppy_hover_skedge_count {
        let s=puppy_hover_skedges+i*56;
        let hit=puppy_edge_ray_seg_hit(s,s+24,origin,dir,px_tol,h,distance);
        if hit {
            let d2=load64(hit);let along=load64(hit+8);let p=load64(hit+16);
            if best<0 || along+80<best_along || (along<=best_along+80 && d2<best_d2) {
                if puppy_empty || puppy_hover_vertex_visible(p,origin,dir) {
                    best=load64(s+48);best_along=along;best_d2=d2;
                }
            }
        }
        i=i+1;
    }
    return best;
}
fn puppy_edge_finish_ref_from_chain(chain_id) {
    let c=puppy_hover_edge_chains+chain_id*64;
    let flags=load64(c+24);
    if !(flags&4) {return 0;}
    let first=load64(c);let scount=load64(c+8);
    let t0=load64(c+40);let t1=load64(c+48);let seed_s=load64(c+56);
    if t0<0 || t1<0 || t0>=puppy_hover_tri_count || t1>=puppy_hover_tri_count {return 0;}
    let a=puppy_hover_verts+load64(puppy_hover_edge_segs+first*32)*24;
    let b=puppy_hover_verts+load64(puppy_hover_edge_segs+(first+scount-1)*32+8)*24;
    let n0=puppy_hover_tris+t0*72+24;let n1=puppy_hover_tris+t1*72+24;
    let ref=j_object();j_add(ref,"a",pcd_json_vector(a));j_add(ref,"b",pcd_json_vector(b));
    let pair=j_array();j_add(ref,"normals",pair);
    j_add(pair,0,pcd_json_vector(cg_v(load64(n0)/1000,load64(n0+8)/1000,load64(n0+16)/1000)));
    j_add(pair,0,pcd_json_vector(cg_v(load64(n1)/1000,load64(n1+8)/1000,load64(n1+16)/1000)));
    if !(flags&1) {
        let ss=puppy_hover_edge_segs+seed_s*32;
        let ma=puppy_hover_verts+load64(ss)*24;let mb=puppy_hover_verts+load64(ss+8)*24;
        let mid=cg_v((load64(ma)+load64(mb))/2,(load64(ma+8)+load64(mb+8))/2,(load64(ma+16)+load64(mb+16))/2);
        j_add(ref,"mid",pcd_json_vector(mid));
        j_add(ref,"curved",j_new(5,1));
    }
    return ref;
}
fn puppy_edge_find_chain_for_ref(ref) {
    if !puppy_hover_edge_seg_count || !puppy_hover_verts {return -1;}
    let mid=0;
    if j_get(ref,"mid") {mid=pc_edge_vector(j_get(ref,"mid"));}
    else {
        let a=pc_edge_vector(j_get(ref,"a"));let b=pc_edge_vector(j_get(ref,"b"));
        if a && b {mid=cg_v((load64(a)+load64(b))/2,(load64(a+8)+load64(b+8))/2,(load64(a+16)+load64(b+16))/2);}
    }
    if cg_error || !mid {cg_error=0;return -1;}
    let best=-1;let best_d2=250000;let i=0;
    while i<puppy_hover_edge_seg_count {
        let s=puppy_hover_edge_segs+i*32;
        let a=puppy_hover_verts+load64(s)*24;let b=puppy_hover_verts+load64(s+8)*24;
        let d2=pc_ce_point_seg_dist2_um(mid,a,b);
        if d2<best_d2 {best_d2=d2;best=load64(s+16);}
        i=i+1;
    }
    return best;
}
fn puppy_edge_select(project,x,y,ray) {
    if !ray {return 0;}
    let cid=puppy_find_visible_edge(x,y,7,0);
    if cid>=0 {
        puppy_face_clear();
        if !puppy_edge_upload_chain(cid,0,0) {return 0;}
        let c=puppy_hover_edge_chains+cid*64;
        let flags=load64(c+24);
        if cad_project_part(project) && (flags&4) {
            let ref=0;
            if flags&1 {
                let distance=puppy_distance();
                let h=gui_height(load64(puppy_device));if h<1 {h=640;}
                let tol=puppy_limit(distance*12000000/h,10000,5000000000);
                ref=cad_project_pick_edge_in(project,load64(ray),load64(ray+8),tol,puppy_visible_id());
                cg_error=0;
            }
            if !ref {ref=puppy_edge_finish_ref_from_chain(cid);}
            if ref {puppy_selected_edge=puppy_snapshot(j_encode(ref));}
        }
        return load64(c+16)+1;
    }
    let skid=puppy_find_visible_skedge(x,y,7);
    if skid>=0 {
        puppy_face_clear();
        if !puppy_edge_upload_chain(skid,1,0) {return 0;}
        return -1;
    }
    return 0;
}
fn puppy_hover_cache_skverts(paths) {
    puppy_hover_free_skverts();
    if !paths || !cg_count(paths) {return 1;}
    let pts=cg_array();let i=0;
    while i<cg_count(paths) && cg_count(pts)<512 {
        let path=cg_at(paths,i);let list=load64(path);let n=cg_count(list);
        if n<=8 {
            let j=0;while j<n && cg_count(pts)<512 {puppy_face_add_unique(pts,cg_at(list,j));j=j+1;}
        }else if n>1 {
            puppy_face_add_unique(pts,cg_at(list,0));
            puppy_face_add_unique(pts,cg_at(list,n-1));
        }
        i=i+1;
    }
    let count=cg_count(pts);if !count {return 1;}
    let bytes=count*24;let buf=alloc(bytes);if buf<=0 {return 0;}
    i=0;while i<count {m_copy(buf+i*24,cg_at(pts,i),24);i=i+1;}
    puppy_hover_skverts=buf;puppy_hover_skvert_count=count;puppy_hover_skvert_bytes=bytes;
    return 1;
}
fn puppy_hover_cache_skedges(paths) {
    if !paths || !cg_count(paths) {return 1;}
    let total_segs=0;let total_chains=0;let i=0;
    while i<cg_count(paths) {
        let path=cg_at(paths,i);let list=load64(path);let n=cg_count(list);
        if n>1 {
            let segs=n-1+load64(path+8);
            total_segs=total_segs+segs;
            if n<=8 {total_chains=total_chains+segs;}else {total_chains=total_chains+1;}
        }
        i=i+1;
    }
    if !total_segs || !total_chains {return 1;}
    if total_segs>4096 {total_segs=4096;}
    if total_chains>4096 {total_chains=4096;}
    let sbytes=total_segs*56;let sbuf=alloc(sbytes);if sbuf<=0 {return 0;}
    let cbytes=total_chains*24;let cbuf=alloc(cbytes);
    if cbuf<=0 {syscall(11,sbuf,sbytes,0,0,0,0);return 0;}
    let scount=0;let ccount=0;i=0;
    while i<cg_count(paths) && scount<total_segs && ccount<total_chains {
        let path=cg_at(paths,i);let list=load64(path);let n=cg_count(list);
        if n>1 {
            let segs=n-1+load64(path+8);
            if n<=8 {
                let j=0;
                while j<segs && scount<total_segs && ccount<total_chains {
                    let a=cg_at(list,j);let b=cg_at(list,(j+1)%n);
                    let len=puppy_edge_seg_length_nm(a,b);
                    if len>0 {
                        let s=sbuf+scount*56;
                        m_copy(s,a,24);m_copy(s+24,b,24);store64(s+48,ccount);
                        let c=cbuf+ccount*24;
                        store64(c,scount);store64(c+8,1);store64(c+16,len);
                        scount=scount+1;ccount=ccount+1;
                    }
                    j=j+1;
                }
            }else {
                let start_s=scount;let len_sum=0;let j=0;
                while j<segs && scount<total_segs {
                    let a=cg_at(list,j);let b=cg_at(list,(j+1)%n);
                    let len=puppy_edge_seg_length_nm(a,b);
                    if len>0 {
                        let s=sbuf+scount*56;
                        m_copy(s,a,24);m_copy(s+24,b,24);store64(s+48,ccount);
                        len_sum=len_sum+len;scount=scount+1;
                    }
                    j=j+1;
                }
                if scount>start_s {
                    let c=cbuf+ccount*24;
                    store64(c,start_s);store64(c+8,scount-start_s);store64(c+16,len_sum);
                    ccount=ccount+1;
                }
            }
        }
        i=i+1;
    }
    if !scount || !ccount {
        syscall(11,sbuf,sbytes,0,0,0,0);syscall(11,cbuf,cbytes,0,0,0,0);return 1;
    }
    puppy_hover_skedges=sbuf;puppy_hover_skedge_count=scount;puppy_hover_skedge_bytes=sbytes;
    puppy_hover_skchains=cbuf;puppy_hover_skchain_count=ccount;puppy_hover_skchain_bytes=cbytes;
    return 1;
}
fn puppy_uf_find(parent,x) {
    let r=x;
    while load64(parent+r*8)!=r {r=load64(parent+r*8);}
    while load64(parent+x*8)!=r {
        let next=load64(parent+x*8);store64(parent+x*8,r);x=next;
    }
    return r;
}
fn puppy_hover_edge_add(buckets,mask,edges,ecount_ptr,a,b,part_idx,tri) {
    if a>b {let tmp=a;a=b;b=tmp;}
    let h=((a*73856093)^(b*19349663)^(part_idx*83492791))&mask;
    let idx=load64(buckets+h*8);
    while idx>=0 {
        let e=edges+idx*56;
        if load64(e)==a && load64(e+8)==b && load64(e+16)==part_idx {
            if load64(e+32)<0 {store64(e+32,tri);}
            else {store64(e+40,1);}
            return 1;
        }
        idx=load64(e+48);
    }
    let cur=load64(ecount_ptr);
    let e=edges+cur*56;
    store64(e,a);store64(e+8,b);store64(e+16,part_idx);
    store64(e+24,tri);store64(e+32,-1);store64(e+40,0);
    store64(e+48,load64(buckets+h*8));
    store64(buckets+h*8,cur);
    store64(ecount_ptr,cur+1);
    return 1;
}
fn puppy_hover_sharp_dir_add(sdeg,sdir0,sdir1,v,d,sign) {
    let deg=load64(sdeg+v*8);
    if deg<2 {
        let dst=sdir0+v*24;if deg==1 {dst=sdir1+v*24;}
        store64(dst,load64(d)*sign);
        store64(dst+8,load64(d+8)*sign);
        store64(dst+16,load64(d+16)*sign);
    }
    store64(sdeg+v*8,deg+1);return 1;
}
fn puppy_hover_cache_mesh(styles,mesh,isolated) {
    puppy_hover_free_cache();
    let vlist=j_get(mesh,"vertices");let total=cg_j_count(vlist);
    if !total {return 1;}
    // Keep both bounds in sync with the XL assembly budget. Allocate only
    // the vertices and triangles present in the current document.
    let cap=total;if cap>524288 {cap=524288;}
    let bytes=cap*24;let buf=alloc(bytes);if buf<=0 {return 0;}
    let p=pc_first(vlist);let i=0;let count=0;
    while p && count<cap {
        let c=pc_first(p);let k=0;
        while k<3 && c {
            store64(buf+count*24+k*8,cg_number(c));
            c=load64(c+24);k=k+1;
        }
        if !cg_error && k==3 {count=count+1;}else {cg_error=0;gui__zero(buf+count*24,24);count=count+1;}
        p=load64(p+24);i=i+1;
    }
    if !count {syscall(11,buf,bytes,0,0,0,0);return 1;}
    let cbytes=count;let cbuf=alloc(cbytes);
    if cbuf<=0 {syscall(11,buf,bytes,0,0,0,0);return 1;}
    gui__zero(cbuf,cbytes);
    puppy_hover_verts=buf;puppy_hover_vert_count=count;puppy_hover_vert_bytes=bytes;
    puppy_hover_vert_corner=cbuf;puppy_hover_vert_corner_bytes=cbytes;
    let total_tris=j_integer(mesh,"triangles");if !total_tris {return 1;}
    // Cover the complete XL mesh, including its last occurrence.
    let tcap=total_tris;if tcap>1048576 {tcap=1048576;}
    let tbytes=tcap*72;let tbuf=alloc(tbytes);if tbuf<=0 {return 1;}
    let nbytes=tcap*36;let nbuf=alloc(nbytes);
    if nbuf<=0 {syscall(11,tbuf,tbytes,0,0,0,0);return 1;}
    gui__zero(nbuf,nbytes);
    let plist=j_get(mesh,"parts");
    let pcount=cg_j_count(plist);
    let pboxes=0;let pbox_bytes=0;
    if pcount>0 {
        pbox_bytes=pcount*64;pboxes=alloc(pbox_bytes);
        if pboxes>0 {gui__zero(pboxes,pbox_bytes);}
    }
    let tcount=0;let raw_idx=0;let part_idx=0;let part=pc_first(plist);
    let vis_first=0;let vis_end=0;let vis_set=0;
    while part && raw_idx<tcap {
        let part_start=tcount;
        let pminx=0;let pminy=0;let pminz=0;let pmaxx=0;let pmaxy=0;let pmaxz=0;let pbox_init=0;
        let rgb=puppy_parse_rgb(load64(styles+part_idx*24),0x66ad94);
        let tag=(part_idx<<32)|(rgb&0xffffffff);
        let id=pc_first(j_get(part,"triangles"));
        while id && load64(id+24) && load64(load64(id+24)+24) && raw_idx<tcap {
            let i0=j_value(id);let id1=load64(id+24);let i1=j_value(id1);
            let id2=load64(id1+24);let i2=j_value(id2);
            id=load64(id2+24);
            if i0>=0 && i0<count && i1>=0 && i1<count && i2>=0 && i2<count {
                let v0=buf+i0*24;let v1=buf+i1*24;let v2=buf+i2*24;
                if pboxes>0 {
                    let vi=0;
                    while vi<3 {
                        let vp=v0;if vi==1 {vp=v1;}else if vi==2 {vp=v2;}
                        let vx=load64(vp);let vy=load64(vp+8);let vz=load64(vp+16);
                        if !pbox_init {
                            pminx=vx;pminy=vy;pminz=vz;pmaxx=vx;pmaxy=vy;pmaxz=vz;pbox_init=1;
                        }else {
                            if vx<pminx {pminx=vx;}if vx>pmaxx {pmaxx=vx;}
                            if vy<pminy {pminy=vy;}if vy>pmaxy {pmaxy=vy;}
                            if vz<pminz {pminz=vz;}if vz>pmaxz {pmaxz=vz;}
                        }
                        vi=vi+1;
                    }
                }
                let e1=cg_v((load64(v1)-load64(v0))/1000,(load64(v1+8)-load64(v0+8))/1000,(load64(v1+16)-load64(v0+16))/1000);
                let e2=cg_v((load64(v2)-load64(v0))/1000,(load64(v2+8)-load64(v0+8))/1000,(load64(v2+16)-load64(v0+16))/1000);
                let n=cg_normal(cg_cross(e1,e2));
                if n {
                    let row=tbuf+tcount*72;
                    store64(row,i0);store64(row+8,i1);store64(row+16,i2);
                    store64(row+24,load64(n));store64(row+32,load64(n+8));store64(row+40,load64(n+16));
                    store64(row+48,tag);store64(row+56,tcount);store64(row+64,raw_idx);
                    tcount=tcount+1;
                }
            }
            raw_idx=raw_idx+1;
        }
        if pboxes>0 && part_idx<pcount {
            let pb=pboxes+part_idx*64;
            if pbox_init && tcount>part_start {
                store64(pb,pminx);store64(pb+8,pminy);store64(pb+16,pminz);
                store64(pb+24,pmaxx);store64(pb+32,pmaxy);store64(pb+40,pmaxz);
                store64(pb+48,part_start);store64(pb+56,tcount);
            }else {
                gui__zero(pb,64);
            }
        }
        if isolated && part==isolated {vis_first=part_start;vis_end=tcount;vis_set=1;}
        part_idx=part_idx+1;part=load64(part+24);
    }
    if !tcount {
        if pboxes>0 {syscall(11,pboxes,pbox_bytes,0,0,0,0);}
        syscall(11,tbuf,tbytes,0,0,0,0);syscall(11,nbuf,nbytes,0,0,0,0);return 1;
    }
    if !vis_set {vis_first=0;vis_end=tcount;}
    if pboxes>0 {
        puppy_hover_part_boxes=pboxes;puppy_hover_part_count=part_idx;puppy_hover_part_box_bytes=pbox_bytes;
        let sinit=0;let pi=0;
        while pi<part_idx {
            let pb=pboxes+pi*64;
            let tf=load64(pb+48);let te=load64(pb+56);
            if te>tf && tf<vis_end && te>vis_first {
                if !sinit {
                    puppy_hover_sminx=load64(pb);puppy_hover_sminy=load64(pb+8);puppy_hover_sminz=load64(pb+16);
                    puppy_hover_smaxx=load64(pb+24);puppy_hover_smaxy=load64(pb+32);puppy_hover_smaxz=load64(pb+40);
                    sinit=1;
                }else {
                    if load64(pb)<puppy_hover_sminx {puppy_hover_sminx=load64(pb);}
                    if load64(pb+8)<puppy_hover_sminy {puppy_hover_sminy=load64(pb+8);}
                    if load64(pb+16)<puppy_hover_sminz {puppy_hover_sminz=load64(pb+16);}
                    if load64(pb+24)>puppy_hover_smaxx {puppy_hover_smaxx=load64(pb+24);}
                    if load64(pb+32)>puppy_hover_smaxy {puppy_hover_smaxy=load64(pb+32);}
                    if load64(pb+40)>puppy_hover_smaxz {puppy_hover_smaxz=load64(pb+40);}
                }
            }
            pi=pi+1;
        }
        puppy_hover_sbox_valid=sinit;
    }
    let vtbytes=count*8;let vtbuf=alloc(vtbytes);
    if vtbuf>0 {
        i=0;while i<count {store64(vtbuf+i*8,-1);i=i+1;}
        i=vis_first;while i<vis_end {
            let row=tbuf+i*72;
            let v0i=load64(row);let v1i=load64(row+8);let v2i=load64(row+16);
            if load64(vtbuf+v0i*8)<0 {store64(vtbuf+v0i*8,i);}
            if load64(vtbuf+v1i*8)<0 {store64(vtbuf+v1i*8,i);}
            if load64(vtbuf+v2i*8)<0 {store64(vtbuf+v2i*8,i);}
            i=i+1;
        }
        puppy_hover_vert_tri=vtbuf;puppy_hover_vert_tri_bytes=vtbytes;
    }
    // Build O(T) undirected edge table to group smooth surfaces and detect sharp corners.
    let size=4096;while size<tcount {size=size*2;}
    let buckets=m_take(size*8);i=0;while i<size {store64(buckets+i*8,-1);i=i+1;}
    // Both temporary tables exceed the 16 MiB arena limit for XL assemblies.
    let edge_bytes=tcount*3*56;let edges=alloc(edge_bytes);
    let node_bytes=tcount*3*40;let nodes=alloc(node_bytes);
    if edges<=0 || nodes<=0 {
        if edges>0 {syscall(11,edges,edge_bytes,0,0,0,0);}
        if nodes>0 {syscall(11,nodes,node_bytes,0,0,0,0);}
        syscall(11,tbuf,tbytes,0,0,0,0);syscall(11,nbuf,nbytes,0,0,0,0);
        puppy_hover_free_cache();return 0;
    }
    let ecount_ptr=m_take(8);store64(ecount_ptr,0);
    i=0;while i<tcount {
        let row=tbuf+i*72;let pid=load64(row+48)>>32;
        let a=load64(row);let b=load64(row+8);let c=load64(row+16);
        puppy_hover_edge_add(buckets,size-1,edges,ecount_ptr,a,b,pid,i);
        puppy_hover_edge_add(buckets,size-1,edges,ecount_ptr,b,c,pid,i);
        puppy_hover_edge_add(buckets,size-1,edges,ecount_ptr,c,a,pid,i);
        i=i+1;
    }
    let ecount=load64(ecount_ptr);
    let cparent=m_take(tcount*8);i=0;while i<tcount {store64(cparent+i*8,i);i=i+1;}
    i=0;while i<ecount {
        let e=edges+i*56;let t0=load64(e+24);let t1=load64(e+32);
        if t1>=0 && !load64(e+40) {
            if 1000000000-cg_dot(tbuf+t0*72+24,tbuf+t1*72+24)<500000 {
                let ra=puppy_uf_find(cparent,t0);let rb=puppy_uf_find(cparent,t1);
                if ra!=rb {store64(cparent+rb*8,ra);}
            }
        }
        i=i+1;
    }
    let max_smooth=m_take(tcount*8);gui__zero(max_smooth,tcount*8);
    i=0;while i<ecount {
        let e=edges+i*56;let t0=load64(e+24);let t1=load64(e+32);
        if t1>=0 && !load64(e+40) {
            let dot=cg_dot(tbuf+t0*72+24,tbuf+t1*72+24);
            let d=1000000000-dot;
            if d>=500000 && dot>=906307787 {
                let c0=puppy_uf_find(cparent,t0);let c1=puppy_uf_find(cparent,t1);
                if d>load64(max_smooth+c0*8) {store64(max_smooth+c0*8,d);}
                if d>load64(max_smooth+c1*8) {store64(max_smooth+c1*8,d);}
            }
        }
        i=i+1;
    }
    let parent=m_take(tcount*8);i=0;while i<tcount {store64(parent+i*8,puppy_uf_find(cparent,i));i=i+1;}
    let sdeg=m_take(count*8);gui__zero(sdeg,count*8);
    let sdir0=m_take(count*24);let sdir1=m_take(count*24);
    i=0;while i<ecount {
        let e=edges+i*56;let a=load64(e);let b=load64(e+8);
        let t0=load64(e+24);let t1=load64(e+32);let multi=load64(e+40);
        let sharp=1;
        if t1>=0 && !multi {
            let dot=cg_dot(tbuf+t0*72+24,tbuf+t1*72+24);
            if dot>=906307787 {
                sharp=0;
                let d=1000000000-dot;
                let c0=puppy_uf_find(cparent,t0);let c1=puppy_uf_find(cparent,t1);
                // Keep tangent flat-to-fillet seams separate (half-step 1-cos is 4x smaller than strip step).
                if d>=500000 && d*5>=load64(max_smooth+c0*8)*2 && d*5>=load64(max_smooth+c1*8)*2 {
                    let ra=puppy_uf_find(parent,t0);let rb=puppy_uf_find(parent,t1);
                    if ra!=rb {store64(parent+rb*8,ra);}
                }
            }
        }
        if !puppy_embed_mode && sharp && ((t0>=vis_first && t0<vis_end) || (t1>=vis_first && t1<vis_end)) {
            let dir=cg_normal(cg_sub(buf+b*24,buf+a*24));
            if dir {
                puppy_hover_sharp_dir_add(sdeg,sdir0,sdir1,a,dir,1);
                puppy_hover_sharp_dir_add(sdeg,sdir0,sdir1,b,dir,-1);
            }
        }
        i=i+1;
    }
    i=0;while i<tcount {
        store64(tbuf+i*72+56,puppy_uf_find(parent,i));
        i=i+1;
    }
    // Mark only genuine CAD corner vertices (excluding internal smooth/rim tessellation points).
    if !puppy_embed_mode {
        let ccnt=0;
        i=0;while i<count {
            let deg=load64(sdeg+i*8);let flag=0;
            if deg==1 || deg>=3 {flag=1;}
            else if deg==2 {
                if cg_dot(sdir0+i*24,sdir1+i*24)> -906307787 {flag=1;}
            }
            store8(cbuf+i,flag);
            if flag {ccnt=ccnt+1;}
            i=i+1;
        }
        if ccnt>0 {
            let corbytes=ccnt*8;let corbuf=alloc(corbytes);
            if corbuf>0 {
                let co=0;i=0;while i<count {
                    if load8(cbuf+i) {store64(corbuf+co*8,i);co=co+1;}
                    i=i+1;
                }
                puppy_hover_corners=corbuf;puppy_hover_corner_count=co;puppy_hover_corner_bytes=corbytes;
            }
        }
    }
    // Accumulate smooth per-(vertex, smooth-group) normals for curved surface shading.
    let vhead=m_take(count*8);i=0;while i<count {store64(vhead+i*8,-1);i=i+1;}
    let ncount=0;
    i=0;while i<tcount {
        let row=tbuf+i*72;let grp=load64(row+56);
        let nx=load64(row+24)/1000;let ny=load64(row+32)/1000;let nz=load64(row+40)/1000;
        let c=0;while c<3 {
            let v=load64(row+c*8);
            let cur=load64(vhead+v*8);let found=-1;
            while cur>=0 && found<0 {
                let nd=nodes+cur*40;
                if load64(nd)==grp {found=cur;}
                else {cur=load64(nd+32);}
            }
            if found>=0 {
                let nd=nodes+found*40;
                store64(nd+8,load64(nd+8)+nx);
                store64(nd+16,load64(nd+16)+ny);
                store64(nd+24,load64(nd+24)+nz);
            }else {
                let nd=nodes+ncount*40;
                store64(nd,grp);store64(nd+8,nx);store64(nd+16,ny);store64(nd+24,nz);
                store64(nd+32,load64(vhead+v*8));
                store64(vhead+v*8,ncount);ncount=ncount+1;
            }
            c=c+1;
        }
        i=i+1;
    }
    i=0;while i<ncount {
        let nd=nodes+i*40;
        let u=cg_normal(cg_v(load64(nd+8),load64(nd+16),load64(nd+24)));
        if u {store64(nd+8,load64(u));store64(nd+16,load64(u+8));store64(nd+24,load64(u+16));}
        else {store64(nd+8,0);store64(nd+16,0);store64(nd+24,0);}
        i=i+1;
    }
    i=0;while i<tcount {
        let row=tbuf+i*72;let grp=load64(row+56);let ridx=load64(row+64);
        let c=0;while c<3 {
            let v=load64(row+c*8);let cur=load64(vhead+v*8);
            let dst=nbuf+ridx*36+c*12;
            while cur>=0 {
                let nd=nodes+cur*40;
                if load64(nd)==grp {
                    render_float(dst,load64(nd+8),1000000000);
                    render_float(dst+4,load64(nd+16),1000000000);
                    render_float(dst+8,load64(nd+24),1000000000);
                    cur=-1;
                }else {cur=load64(nd+32);}
            }
            c=c+1;
        }
        i=i+1;
    }
    syscall(11,nodes,node_bytes,0,0,0,0);
    puppy_hover_complete=raw_idx==total_tris && count==total;
    puppy_hover_tris=tbuf;puppy_hover_tri_count=tcount;puppy_hover_tri_bytes=tbytes;
    puppy_hover_tri_norms=nbuf;puppy_hover_tri_norms_bytes=nbytes;puppy_hover_raw_tri_count=raw_idx;
    puppy_hover_vis_first=vis_first;puppy_hover_vis_end=vis_end;
    let ok=1;
    if !puppy_embed_mode {ok=puppy_hover_cache_cad_edges(buf,count,tbuf,edges,ecount,vis_first,vis_end);}
    syscall(11,edges,edge_bytes,0,0,0,0);
    return ok;
}
fn puppy_cad_edge_next(buf,cedges,cdeg,chead,adj,used,v,cur_ce) {
    if load64(cdeg+v*8)!=2 {return -1;}
    let rc=cedges+cur_ce*56;
    let ov_cur=load64(rc);if ov_cur==v {ov_cur=load64(rc+8);}
    let d_cur=cg_normal(cg_sub(buf+ov_cur*24,buf+v*24));if !d_cur {return -1;}
    let node=load64(chead+v*8);
    while node>=0 {
        let a=adj+node*16;let ne=load64(a);
        if ne!=cur_ce && !load8(used+ne) {
            let rn=cedges+ne*56;
            if load64(rc+16)==load64(rn+16) && load64(rc+24)==load64(rn+24) && load64(rc+32)==load64(rn+32) {
                let ov_nxt=load64(rn);if ov_nxt==v {ov_nxt=load64(rn+8);}
                let d_nxt=cg_normal(cg_sub(buf+ov_nxt*24,buf+v*24));
                if d_nxt && cg_dot(d_cur,d_nxt)<= -906307787 {return ne;}
            }
        }
        node=load64(a+8);
    }
    return -1;
}
fn puppy_hover_cache_cad_edges(buf,count,tbuf,edges,ecount,vis_first,vis_end) {
    if !ecount {return 1;}
    // Keep only visible CAD edges. Both records have a 56-byte stride and
    // the write index cannot pass the current, already-read source record.
    let cedges=edges;let cecount=0;let i=0;
    while i<ecount {
        let e=edges+i*56;let a=load64(e);let b=load64(e+8);let pid=load64(e+16);
        let t0=load64(e+24);let t1=load64(e+32);let multi=load64(e+40);
        if a!=b && ((t0>=vis_first && t0<vis_end) || (t1>=vis_first && t1<vis_end)) {
            let g0=load64(tbuf+t0*72+56);let g1=-1;let rt1=-1;
            if t1>=0 && !multi {g1=load64(tbuf+t1*72+56);rt1=t1;}
            if rt1<0 || g0!=g1 {
                if puppy_edge_seg_length_nm(buf+a*24,buf+b*24)>0 {
                    let lo=g0;let hi=g1;if hi>=0 && lo>hi {lo=g1;hi=g0;}
                    let ce=cedges+cecount*56;
                    store64(ce,a);store64(ce+8,b);store64(ce+16,pid);
                    store64(ce+24,lo);store64(ce+32,hi);store64(ce+40,t0);store64(ce+48,rt1);
                    cecount=cecount+1;
                }
            }
        }
        i=i+1;
    }
    if !cecount {return 1;}
    let cdeg=m_take(count*8);gui__zero(cdeg,count*8);
    let chead=m_take(count*8);i=0;while i<count {store64(chead+i*8,-1);i=i+1;}
    // Edge index and next link suffice. The endpoints are in cedges.
    let adj=m_take(cecount*2*16);let acount=0;
    i=0;while i<cecount {
        let ce=cedges+i*56;let a=load64(ce);let b=load64(ce+8);
        store64(cdeg+a*8,load64(cdeg+a*8)+1);store64(cdeg+b*8,load64(cdeg+b*8)+1);
        let n0=adj+acount*16;store64(n0,i);store64(n0+8,load64(chead+a*8));
        store64(chead+a*8,acount);acount=acount+1;
        let n1=adj+acount*16;store64(n1,i);store64(n1+8,load64(chead+b*8));
        store64(chead+b*8,acount);acount=acount+1;
        i=i+1;
    }
    let sbytes=cecount*32;let sbuf=alloc(sbytes);if sbuf<=0 {return 0;}
    let cbytes=cecount*64;let cbuf=alloc(cbytes);
    if cbuf<=0 {syscall(11,sbuf,sbytes,0,0,0,0);return 0;}
    let used=m_take(cecount);gui__zero(used,cecount);
    let back_a=m_take(cecount*8);let back_b=m_take(cecount*8);
    let fwd_a=m_take(cecount*8);let fwd_b=m_take(cecount*8);
    let scount=0;let ccount=0;i=0;
    while i<cecount {
        if !load8(used+i) {
            store8(used+i,1);
            let r0=cedges+i*56;let va=load64(r0);let vb=load64(r0+8);
            let pid=load64(r0+16);let t0=load64(r0+40);let t1=load64(r0+48);
            let cur_v=va;let cur_e=i;let bn=0;let step=1;
            while step {
                let ne=puppy_cad_edge_next(buf,cedges,cdeg,chead,adj,used,cur_v,cur_e);
                if ne>=0 {
                    store8(used+ne,1);
                    let rn=cedges+ne*56;let nv=load64(rn);if nv==cur_v {nv=load64(rn+8);}
                    store64(back_a+bn*8,nv);store64(back_b+bn*8,cur_v);bn=bn+1;
                    cur_v=nv;cur_e=ne;
                    if cur_v==vb {step=0;}
                }else {step=0;}
            }
            let start_v=cur_v;let end_v=vb;let fn_cnt=0;
            if start_v!=vb {
                cur_v=vb;cur_e=i;step=1;
                while step {
                    let ne=puppy_cad_edge_next(buf,cedges,cdeg,chead,adj,used,cur_v,cur_e);
                    if ne>=0 {
                        store8(used+ne,1);
                        let rn=cedges+ne*56;let nv=load64(rn);if nv==cur_v {nv=load64(rn+8);}
                        store64(fwd_a+fn_cnt*8,cur_v);store64(fwd_b+fn_cnt*8,nv);fn_cnt=fn_cnt+1;
                        cur_v=nv;cur_e=ne;
                        if cur_v==start_v {step=0;}
                    }else {step=0;}
                }
                end_v=cur_v;
            }
            let first_seg=scount;
            let k=bn;while k>0 {
                k=k-1;let s=sbuf+scount*32;
                store64(s,load64(back_a+k*8));store64(s+8,load64(back_b+k*8));
                store64(s+16,ccount);store64(s+24,pid);scount=scount+1;
            }
            let sm=sbuf+scount*32;
            store64(sm,va);store64(sm+8,vb);store64(sm+16,ccount);store64(sm+24,pid);scount=scount+1;
            k=0;while k<fn_cnt {
                let s=sbuf+scount*32;
                store64(s,load64(fwd_a+k*8));store64(s+8,load64(fwd_b+k*8));
                store64(s+16,ccount);store64(s+24,pid);scount=scount+1;
                k=k+1;
            }
            let closed=start_v==end_v;let straight=!closed;let len_sum=0;let d0=0;
            k=first_seg;while k<scount {
                let s=sbuf+k*32;let pa=buf+load64(s)*24;let pb=buf+load64(s+8)*24;
                len_sum=len_sum+puppy_edge_seg_length_nm(pa,pb);
                let dk=cg_normal(cg_sub(pb,pa));
                if dk {
                    if !d0 {d0=dk;}
                    else if cg_abs(cg_dot(dk,d0))<999900000 {straight=0;}
                }
                k=k+1;
            }
            let flags=0;
            if straight {flags=flags|1;}
            if closed {flags=flags|2;}
            if t1>=0 && cg_dot(tbuf+t0*72+24,tbuf+t1*72+24)<906307787 {flags=flags|4;}
            let ch=cbuf+ccount*64;
            store64(ch,first_seg);store64(ch+8,scount-first_seg);store64(ch+16,pid);
            store64(ch+24,flags);store64(ch+32,len_sum);store64(ch+40,t0);store64(ch+48,t1);
            store64(ch+56,first_seg+bn);
            ccount=ccount+1;
        }
        i=i+1;
    }
    puppy_hover_edge_segs=sbuf;puppy_hover_edge_seg_count=scount;puppy_hover_edge_seg_bytes=sbytes;
    puppy_hover_edge_chains=cbuf;puppy_hover_edge_chain_count=ccount;puppy_hover_edge_chain_bytes=cbytes;
    if puppy_hover_part_count>0 && ccount>0 {
        let phbytes=puppy_hover_part_count*8;let phbuf=alloc(phbytes);
        let cnbytes=ccount*8;let cnbuf=alloc(cnbytes);
        if phbuf>0 && cnbuf>0 {
            i=0;while i<puppy_hover_part_count {store64(phbuf+i*8,-1);i=i+1;}
            i=0;while i<ccount {
                let c=cbuf+i*64;let cpid=load64(c+16);
                if cpid>=0 && cpid<puppy_hover_part_count {
                    store64(cnbuf+i*8,load64(phbuf+cpid*8));
                    store64(phbuf+cpid*8,i);
                }else {store64(cnbuf+i*8,-1);}
                i=i+1;
            }
            puppy_hover_part_chain_head=phbuf;puppy_hover_part_chain_bytes=phbytes;
            puppy_hover_chain_next=cnbuf;puppy_hover_chain_next_bytes=cnbytes;
        }else {
            if phbuf>0 {syscall(11,phbuf,phbytes,0,0,0,0);}
            if cnbuf>0 {syscall(11,cnbuf,cnbytes,0,0,0,0);}
        }
    }
    return 1;
}
fn puppy_hover_tri_hit(origin,dir) {
    if !puppy_hover_tri_count {return 0;}
    let moved=puppy_product_inverse || puppy_explode_scale;
    if !moved && puppy_hover_sbox_valid && puppy_ray_box_near(origin,dir,puppy_hover_sminx,puppy_hover_sminy,puppy_hover_sminz,puppy_hover_smaxx,puppy_hover_smaxy,puppy_hover_smaxz,0)<0 {return 0;}
    let nearest=200000001;let best=-1;let hit_p=m_take(24);
    let pts=m_take(24);let pt=m_take(24);
    let ox=load64(origin);let oy=load64(origin+8);let oz=load64(origin+16);
    let dx=load64(dir);let dy=load64(dir+8);let dz=load64(dir+16);
    if puppy_hover_part_boxes && puppy_hover_part_count>0 {
        let shifted=0;if puppy_explode_scale {shifted=m_take(24);}
        let pid=0;
        while pid<puppy_hover_part_count {
            let pvis=1;
            if puppy_vis_active && puppy_vis_mask && pid<puppy_vis_mask_n {pvis=load8(puppy_vis_mask+pid);}
            let pb=puppy_hover_part_boxes+pid*64;
            let t0=load64(pb+48);let t1=load64(pb+56);
            if t0<puppy_hover_vis_first {t0=puppy_hover_vis_first;}
            if t1>puppy_hover_vis_end {t1=puppy_hover_vis_end;}
            if pvis && t1>t0 {
                // Both the bounds and the triangles stay in the saved pose.
                // View mode's inverse already includes the explosion offset.
                let o=origin;let d=dir;
                if puppy_product_inverse {
                    let inv=puppy_product_inverse+pid*104;
                    if load64(inv) {o=ca_point(inv+8,origin);d=cg_sub(ca_point(inv+8,dir),inv+80);}
                }else if shifted {o=puppy_explode_pick_origin(origin,pid,shifted);}
                let bnear=puppy_ray_box_near(o,d,load64(pb),load64(pb+8),load64(pb+16),load64(pb+24),load64(pb+32),load64(pb+40),0);
                if bnear>=0 && bnear<nearest {
                    ox=load64(o);oy=load64(o+8);oz=load64(o+16);
                    dx=load64(d);dy=load64(d+8);dz=load64(d+16);
                    let i=t0;
                    while i<t1 {
                        let row=puppy_hover_tris+i*72;let n=row+24;
                        let den=cg_dot(n,d);
                        if den< -10000 {
                            let v0=puppy_hover_verts+load64(row)*24;
                            let dot=((load64(v0)-ox)/1000)*load64(n)
                                   +((load64(v0+8)-oy)/1000)*load64(n+8)
                                   +((load64(v0+16)-oz)/1000)*load64(n+16);
                            let dist=dot/den;
                            if dist>=0 && dist<nearest {
                                let px=ox+dist*dx/1000000;
                                let py=oy+dist*dy/1000000;
                                let pz=oz+dist*dz/1000000;
                                let major=0;if cg_abs(load64(n+8))>cg_abs(load64(n)) {major=8;}
                                if cg_abs(load64(n+16))>cg_abs(load64(n+major)) {major=16;}
                                let u=(major+8)%24;let v=(major+16)%24;
                                store64(pts,v0);store64(pts+8,puppy_hover_verts+load64(row+8)*24);store64(pts+16,puppy_hover_verts+load64(row+16)*24);
                                store64(pt,px);store64(pt+8,py);store64(pt+16,pz);
                                let inside=1;let e=0;
                                while e<3 && inside {
                                    let a=load64(pts+e*8);let b=load64(pts+((e+1)%3)*8);
                                    let ex=(load64(b+u)-load64(a+u))/1000;let ey=(load64(b+v)-load64(a+v))/1000;
                                    let turn=ex*((load64(pt+v)-load64(a+v))/1000)-ey*((load64(pt+u)-load64(a+u))/1000);
                                    if load64(n+major)<0 {turn=-turn;}
                                    if turn< -4*(cg_abs(ex)+cg_abs(ey)) {inside=0;}
                                    e=e+1;
                                }
                                if inside && !puppy_sec3d_point_clipped(px,py,pz) {
                                    nearest=dist;best=i;
                                    store64(hit_p,px);store64(hit_p+8,py);store64(hit_p+16,pz);
                                }
                            }
                        }
                        i=i+1;
                    }
                }
            }
            pid=pid+1;
        }
        if best<0 {return 0;}
        if moved {
            let k=0;
            while k<24 {store64(hit_p+k,load64(origin+k)+nearest*load64(dir+k)/1000000);k=k+8;}
        }
        return cg_v(best,nearest,hit_p);
    }
    let i=puppy_hover_vis_first;
    while i<puppy_hover_vis_end {
        let row=puppy_hover_tris+i*72;let n=row+24;
        let den=cg_dot(n,dir);
        if den< -10000 {
            let v0=puppy_hover_verts+load64(row)*24;
            let dot=((load64(v0)-ox)/1000)*load64(n)
                   +((load64(v0+8)-oy)/1000)*load64(n+8)
                   +((load64(v0+16)-oz)/1000)*load64(n+16);
            let dist=dot/den;
            if dist>=0 && dist<nearest {
                let px=ox+dist*dx/1000000;
                let py=oy+dist*dy/1000000;
                let pz=oz+dist*dz/1000000;
                let major=0;if cg_abs(load64(n+8))>cg_abs(load64(n)) {major=8;}
                if cg_abs(load64(n+16))>cg_abs(load64(n+major)) {major=16;}
                let u=(major+8)%24;let v=(major+16)%24;
                store64(pts,v0);store64(pts+8,puppy_hover_verts+load64(row+8)*24);store64(pts+16,puppy_hover_verts+load64(row+16)*24);
                store64(pt,px);store64(pt+8,py);store64(pt+16,pz);
                let inside=1;let e=0;
                while e<3 && inside {
                    let a=load64(pts+e*8);let b=load64(pts+((e+1)%3)*8);
                    let ex=(load64(b+u)-load64(a+u))/1000;let ey=(load64(b+v)-load64(a+v))/1000;
                    let turn=ex*((load64(pt+v)-load64(a+v))/1000)-ey*((load64(pt+u)-load64(a+u))/1000);
                    if load64(n+major)<0 {turn=-turn;}
                    if turn< -4*(cg_abs(ex)+cg_abs(ey)) {inside=0;}
                    e=e+1;
                }
                if inside && !puppy_sec3d_point_clipped(px,py,pz) {
                    nearest=dist;best=i;
                    store64(hit_p,px);store64(hit_p+8,py);store64(hit_p+16,pz);
                }
            }
        }
        i=i+1;
    }
    if best<0 {return 0;}
    return cg_v(best,nearest,hit_p);
}
fn puppy_hover_ray_blocked(origin,dir,max_dist) {
    if !puppy_hover_tri_count || max_dist<=0 {return 0;}
    if max_dist>200000001 {max_dist=200000001;}
    if !puppy_product_inverse && puppy_hover_sbox_valid {
        let sb=puppy_ray_box_near(origin,dir,puppy_hover_sminx,puppy_hover_sminy,puppy_hover_sminz,puppy_hover_smaxx,puppy_hover_smaxy,puppy_hover_smaxz,0);
        if sb<0 || sb>=max_dist {return 0;}
    }
    let pts=m_take(24);let pt=m_take(24);
    let ox=load64(origin);let oy=load64(origin+8);let oz=load64(origin+16);
    let dx=load64(dir);let dy=load64(dir+8);let dz=load64(dir+16);
    if puppy_hover_part_boxes && puppy_hover_part_count>0 {
        let pid=0;
        while pid<puppy_hover_part_count {
            let pvis=1;
            if puppy_vis_active && puppy_vis_mask && pid<puppy_vis_mask_n {pvis=load8(puppy_vis_mask+pid);}
            let pb=puppy_hover_part_boxes+pid*64;
            let t0=load64(pb+48);let t1=load64(pb+56);
            if t0<puppy_hover_vis_first {t0=puppy_hover_vis_first;}
            if t1>puppy_hover_vis_end {t1=puppy_hover_vis_end;}
            if pvis && t1>t0 {
                let o=origin;let d=dir;
                if puppy_product_inverse {
                    let inv=puppy_product_inverse+pid*104;
                    if load64(inv) {o=ca_point(inv+8,origin);d=cg_sub(ca_point(inv+8,dir),inv+80);}
                }
                let bnear=puppy_ray_box_near(o,d,load64(pb),load64(pb+8),load64(pb+16),load64(pb+24),load64(pb+32),load64(pb+40),0);
                if bnear>=0 && bnear<max_dist {
                    ox=load64(o);oy=load64(o+8);oz=load64(o+16);
                    dx=load64(d);dy=load64(d+8);dz=load64(d+16);
                    let i=t0;
                    while i<t1 {
                        let row=puppy_hover_tris+i*72;let n=row+24;
                        let den=cg_dot(n,d);
                        if den< -10000 {
                            let v0=puppy_hover_verts+load64(row)*24;
                            let dot=((load64(v0)-ox)/1000)*load64(n)
                                   +((load64(v0+8)-oy)/1000)*load64(n+8)
                                   +((load64(v0+16)-oz)/1000)*load64(n+16);
                            let dist=dot/den;
                            if dist>=0 && dist<max_dist {
                                let px=ox+dist*dx/1000000;
                                let py=oy+dist*dy/1000000;
                                let pz=oz+dist*dz/1000000;
                                let major=0;if cg_abs(load64(n+8))>cg_abs(load64(n)) {major=8;}
                                if cg_abs(load64(n+16))>cg_abs(load64(n+major)) {major=16;}
                                let u=(major+8)%24;let v=(major+16)%24;
                                store64(pts,v0);store64(pts+8,puppy_hover_verts+load64(row+8)*24);store64(pts+16,puppy_hover_verts+load64(row+16)*24);
                                store64(pt,px);store64(pt+8,py);store64(pt+16,pz);
                                let inside=1;let e=0;
                                while e<3 && inside {
                                    let a=load64(pts+e*8);let b=load64(pts+((e+1)%3)*8);
                                    let ex=(load64(b+u)-load64(a+u))/1000;let ey=(load64(b+v)-load64(a+v))/1000;
                                    let turn=ex*((load64(pt+v)-load64(a+v))/1000)-ey*((load64(pt+u)-load64(a+u))/1000);
                                    if load64(n+major)<0 {turn=-turn;}
                                    if turn< -4*(cg_abs(ex)+cg_abs(ey)) {inside=0;}
                                    e=e+1;
                                }
                                if inside && !puppy_sec3d_point_clipped(px,py,pz) {return 1;}
                            }
                        }
                        i=i+1;
                    }
                }
            }
            pid=pid+1;
        }
        return 0;
    }
    let i=puppy_hover_vis_first;
    while i<puppy_hover_vis_end {
        let row=puppy_hover_tris+i*72;let n=row+24;
        let den=cg_dot(n,dir);
        if den< -10000 {
            let v0=puppy_hover_verts+load64(row)*24;
            let dot=((load64(v0)-ox)/1000)*load64(n)
                   +((load64(v0+8)-oy)/1000)*load64(n+8)
                   +((load64(v0+16)-oz)/1000)*load64(n+16);
            let dist=dot/den;
            if dist>=0 && dist<max_dist {
                let px=ox+dist*dx/1000000;
                let py=oy+dist*dy/1000000;
                let pz=oz+dist*dz/1000000;
                let major=0;if cg_abs(load64(n+8))>cg_abs(load64(n)) {major=8;}
                if cg_abs(load64(n+16))>cg_abs(load64(n+major)) {major=16;}
                let u=(major+8)%24;let v=(major+16)%24;
                store64(pts,v0);store64(pts+8,puppy_hover_verts+load64(row+8)*24);store64(pts+16,puppy_hover_verts+load64(row+16)*24);
                store64(pt,px);store64(pt+8,py);store64(pt+16,pz);
                let inside=1;let e=0;
                while e<3 && inside {
                    let a=load64(pts+e*8);let b=load64(pts+((e+1)%3)*8);
                    let ex=(load64(b+u)-load64(a+u))/1000;let ey=(load64(b+v)-load64(a+v))/1000;
                    let turn=ex*((load64(pt+v)-load64(a+v))/1000)-ey*((load64(pt+u)-load64(a+u))/1000);
                    if load64(n+major)<0 {turn=-turn;}
                    if turn< -4*(cg_abs(ex)+cg_abs(ey)) {inside=0;}
                    e=e+1;
                }
                if inside && !puppy_sec3d_point_clipped(px,py,pz) {return 1;}
            }
        }
        i=i+1;
    }
    return 0;
}
fn puppy_hover_vertex_visible(v,origin,dir) {
    if !puppy_hover_tri_count {return 1;}
    let vorigin=origin;let vdir=0;let v_along=0;
    if puppy_is_ortho() {
        let shift=(puppy_distance()+puppy_radius_mm()*2+8)*1000;
        vdir=dir;v_along=shift;
        vorigin=cg_v(load64(v)-shift*load64(dir)/1000000,
                     load64(v+8)-shift*load64(dir+8)/1000000,
                     load64(v+16)-shift*load64(dir+16)/1000000);
    }else {
        vdir=cg_normal(cg_sub(v,origin));if !vdir {return 1;}
        v_along=cg_dot(vdir,cg_sub(v,origin))/1000;
    }
    if v_along<=350 {return 1;}
    return !puppy_hover_ray_blocked(vorigin,vdir,v_along-350);
}
fn puppy_hover_offset(p,axis,rad) {
    return cg_v(load64(p)+load64(axis)*rad/1000000,
                load64(p+8)+load64(axis+8)*rad/1000000,
                load64(p+16)+load64(axis+16)*rad/1000000);
}
fn puppy_vertex_coords_text() {
    return m_cat(puppy_display_number(puppy_sel_vx),m_cat(", ",m_cat(puppy_display_number(puppy_sel_vy),m_cat(", ",m_cat(puppy_display_number(puppy_sel_vz)," mm")))));
}
fn puppy_vertex_badge_upload(p,rad_scale,selected) {
    let distance=puppy_distance();
    let h=gui_height(load64(puppy_device));if h<1 {h=640;}
    let rad=puppy_limit(distance*rad_scale/h,80000,6000000);
    let inner=rad*45/100;if inner<30000 {inner=30000;}
    let right=puppy_cam_basis;let up=puppy_cam_basis+24;let forward=puppy_cam_basis+48;
    let c0=puppy_hover_offset(puppy_hover_offset(p,right,-rad),up,-rad);
    let c1=puppy_hover_offset(puppy_hover_offset(p,right,rad),up,-rad);
    let c2=puppy_hover_offset(puppy_hover_offset(p,right,rad),up,rad);
    let c3=puppy_hover_offset(puppy_hover_offset(p,right,-rad),up,rad);
    let front=puppy_hover_offset(p,forward,-rad/3);
    let d0=puppy_hover_offset(puppy_hover_offset(front,right,-inner),up,-inner);
    let d1=puppy_hover_offset(puppy_hover_offset(front,right,inner),up,-inner);
    let d2=puppy_hover_offset(puppy_hover_offset(front,right,inner),up,inner);
    let d3=puppy_hover_offset(puppy_hover_offset(front,right,-inner),up,inner);
    let buf=m_buffer();
    puppy_edge_quad(buf,c0,c1,c2,c3,0xffa600);
    puppy_edge_quad(buf,d0,d1,d2,d3,0xfff3d1);
    if selected {
        if !puppy_sel_vert_mesh {puppy_sel_vert_mesh=puppy_colored_mesh();}
        if !render_mesh_upload(puppy_sel_vert_mesh,m_data(buf),12,0x88e8) {return 0;}
        puppy_sel_vert_count=12;return 1;
    }
    if !puppy_hover_mesh {puppy_hover_mesh=puppy_colored_mesh();}
    if !render_mesh_upload(puppy_hover_mesh,m_data(buf),12,0x88e8) {return 0;}
    puppy_hover_count=12;return 1;
}
fn puppy_cand_vert_insert(cands,cand_n,idx,along,d2) {
    if cand_n>=16 {
        let last=cands+15*24;
        let la=load64(last+8);let ld2=load64(last+16);
        if !(along<la || (along==la && d2<ld2)) {return cand_n;}
    }
    let pos=cand_n;
    if pos>=16 {pos=15;}else {cand_n=cand_n+1;}
    let shifting=1;
    while pos>0 && shifting {
        let prev=cands+(pos-1)*24;
        let pa=load64(prev+8);let pd2=load64(prev+16);
        if along<pa || (along==pa && d2<pd2) {
            let dst=cands+pos*24;
            store64(dst,load64(prev));store64(dst+8,pa);store64(dst+16,pd2);
            pos=pos-1;
        }else {
            shifting=0;
        }
    }
    let dst=cands+pos*24;
    store64(dst,idx);store64(dst+8,along);store64(dst+16,d2);
    return cand_n;
}
fn puppy_find_vertex_in(verts,count,origin,dir,limit2,check_vis) {
    let best=-1;let best_along=0x7fffffffffffffff;let best_dist2=limit2+1;
    if check_vis {
        let cands=m_take(16*24);let cand_n=0;
        let ox=load64(origin);let oy=load64(origin+8);let oz=load64(origin+16);
        let dx=load64(dir);let dy=load64(dir+8);let dz=load64(dir+16);
        if verts==puppy_hover_verts && puppy_hover_corners && puppy_hover_corner_count>0 {
            let k=0;
            while k<puppy_hover_corner_count {
                let i=load64(puppy_hover_corners+k*8);
                let v=verts+i*24;
                let rx=(load64(v)-ox)/1000;let ry=(load64(v+8)-oy)/1000;let rz=(load64(v+16)-oz)/1000;
                let along=(rx*dx+ry*dy+rz*dz)/1000000000;
                if along>0 {
                    let mx=rx-along*dx/1000000000;
                    let my=ry-along*dy/1000000000;
                    let mz=rz-along*dz/1000000000;
                    let d2=mx*mx+my*my+mz*mz;
                    if d2<=limit2 {cand_n=puppy_cand_vert_insert(cands,cand_n,i,along,d2);}
                }
                k=k+1;
            }
        }else {
            let i=0;
            while i<count {
                if !puppy_hover_vert_corner || load8(puppy_hover_vert_corner+i) {
                    let v=verts+i*24;
                    let rx=(load64(v)-ox)/1000;let ry=(load64(v+8)-oy)/1000;let rz=(load64(v+16)-oz)/1000;
                    let along=(rx*dx+ry*dy+rz*dz)/1000000000;
                    if along>0 {
                        let mx=rx-along*dx/1000000000;
                        let my=ry-along*dy/1000000000;
                        let mz=rz-along*dz/1000000000;
                        let d2=mx*mx+my*my+mz*mz;
                        if d2<=limit2 {cand_n=puppy_cand_vert_insert(cands,cand_n,i,along,d2);}
                    }
                }
                i=i+1;
            }
        }
        let k=0;
        while k<cand_n {
            let row=cands+k*24;
            let ca=load64(row+8);let cd2=load64(row+16);
            if best>=0 && ca>best_along+50 {return best;}
            if best<0 || ca+50<best_along || (ca<=best_along+50 && cd2<best_dist2) {
                let ci=load64(row);
                if puppy_hover_vertex_visible(verts+ci*24,origin,dir) {
                    best=ci;best_along=ca;best_dist2=cd2;
                }
            }
            k=k+1;
        }
        return best;
    }
    let i=0;
    while i<count {
        let v=verts+i*24;
        let ox=(load64(v)-load64(origin))/1000;
        let oy=(load64(v+8)-load64(origin+8))/1000;
        let oz=(load64(v+16)-load64(origin+16))/1000;
        let along=(ox*load64(dir)+oy*load64(dir+8)+oz*load64(dir+16))/1000000000;
        if along>0 {
            let mx=ox-along*load64(dir)/1000000000;
            let my=oy-along*load64(dir+8)/1000000000;
            let mz=oz-along*load64(dir+16)/1000000000;
            let d2=mx*mx+my*my+mz*mz;
            if d2<=limit2 && (best<0 || along+50<best_along || (along<=best_along+50 && d2<best_dist2)) {
                best=i;best_along=along;best_dist2=d2;
            }
        }
        i=i+1;
    }
    return best;
}
fn puppy_find_visible_vertex(x,y,tol_scale,check_vis) {
    if !puppy_hover_vert_count && !puppy_hover_skvert_count {return -1;}
    let h=gui_height(load64(puppy_device));if h<1 {return -1;}
    let ray=puppy_ray(x,y);if !ray {cg_error=0;return -1;}
    let origin=load64(ray);let dir=cg_normal(load64(ray+8));if !dir {cg_error=0;return -1;}
    let distance=puppy_distance();
    let tol=puppy_limit(distance*tol_scale/h,10,500000);let limit2=tol*tol;
    let skip_solid=check_vis && puppy_hover_sbox_valid && puppy_ray_box_near(origin,dir,puppy_hover_sminx,puppy_hover_sminy,puppy_hover_sminz,puppy_hover_smaxx,puppy_hover_smaxy,puppy_hover_smaxz,tol*1000+10000)<0;
    let best=-1;
    if !skip_solid {best=puppy_find_vertex_in(puppy_hover_verts,puppy_hover_vert_count,origin,dir,limit2,check_vis);}
    if best>=0 {return best;}
    if puppy_part_sketch_available() && puppy_hover_skvert_count {
        let sb=puppy_find_vertex_in(puppy_hover_skverts,puppy_hover_skvert_count,origin,dir,limit2,0);
        // Sketch picks follow the entire solid cache. XL meshes can have
        // more than 100,000 solid vertices, including genuine corners.
        if sb>=0 {return puppy_hover_vert_count+sb;}
    }
    return -1;
}
fn puppy_hover_vertex_ptr(idx) {
    if idx<0 {return 0;}
    if idx<puppy_hover_vert_count {
        if !puppy_hover_verts {return 0;}
        return puppy_hover_verts+idx*24;
    }
    let sketch_idx=idx-puppy_hover_vert_count;
    if !puppy_hover_skverts || sketch_idx>=puppy_hover_skvert_count {return 0;}
    return puppy_hover_skverts+sketch_idx*24;
}
fn puppy_vertex_select(x,y) {
    let idx=puppy_find_visible_vertex(x,y,6000,1);
    let v=puppy_hover_vertex_ptr(idx);if !v {return 0;}
    puppy_face_clear();
    puppy_selected_vertex=1;
    puppy_sel_vx=load64(v);puppy_sel_vy=load64(v+8);puppy_sel_vz=load64(v+16);
    puppy_vertex_badge_upload(v,5200000,1);
    return 1;
}
fn puppy_hover_blend_tint(rgb) {
    let r=((rgb>>16)&255)*55/100+255*45/100;
    let g=((rgb>>8)&255)*55/100+176*45/100;
    let b=(rgb&255)*55/100+32*45/100;
    return (r<<16)|(g<<8)|b;
}
fn puppy_hover_tri_touch(ra,rb) {
    let a=cg_v(load64(ra),load64(ra+8),load64(ra+16));
    let b=cg_v(load64(rb),load64(rb+8),load64(rb+16));
    let i=0;while i<3 {
        let pa=puppy_hover_verts+load64(a+i*8)*24;let j=0;
        while j<3 {
            if load64(a+i*8)==load64(b+j*8) {return 1;}
            let pb=puppy_hover_verts+load64(b+j*8)*24;
            if puppy_face_point_near(pa,pb) {return 1;}
            j=j+1;
        }
        j=0;while j<3 {
            let pb0=puppy_hover_verts+load64(b+j*8)*24;
            let pb1=puppy_hover_verts+load64(b+((j+1)%3)*8)*24;
            if puppy_face_point_on_seg(pa,pb0,pb1)>0 {return 1;}
            j=j+1;
        }
        i=i+1;
    }
    let j=0;while j<3 {
        let pb=puppy_hover_verts+load64(b+j*8)*24;let k=0;
        while k<3 {
            let pa0=puppy_hover_verts+load64(a+k*8)*24;
            let pa1=puppy_hover_verts+load64(a+((k+1)%3)*8)*24;
            if puppy_face_point_on_seg(pb,pa0,pa1)>0 {return 1;}
            k=k+1;
        }
        j=j+1;
    }
    return 0;
}
fn puppy_hover_same_face(a_idx,b_idx) {
    if a_idx<puppy_hover_vis_first || b_idx<puppy_hover_vis_first || a_idx>=puppy_hover_vis_end || b_idx>=puppy_hover_vis_end {return 0;}
    if a_idx==b_idx {return 1;}
    let ra=puppy_hover_tris+a_idx*72;let rb=puppy_hover_tris+b_idx*72;
    if load64(ra+56)==load64(rb+56) {return 1;}
    if load64(ra+48)!=load64(rb+48) {return 0;}
    if cg_dot(ra+24,rb+24)<=999000000 {return 0;}
    let va=puppy_hover_verts+load64(ra)*24;let vb=puppy_hover_verts+load64(rb)*24;
    return cg_abs(cg_dot(ra+24,cg_sub(vb,va)))<10000;
}
fn puppy_surface_upload_from_tri(seed_idx,is_select) {
    let seed=puppy_hover_tris+seed_idx*72;let tag=load64(seed+48);let grp=load64(seed+56);
    let sn=seed+24;let sv0=puppy_hover_verts+load64(seed)*24;
    let scan_first=puppy_hover_vis_first;let scan_end=puppy_hover_vis_end;
    let pid=tag>>32;
    if puppy_hover_part_boxes && pid>=0 && pid<puppy_hover_part_count {
        let pb=puppy_hover_part_boxes+pid*64;
        let tf=load64(pb+48);let te=load64(pb+56);
        if tf>scan_first {scan_first=tf;}
        if te<scan_end {scan_end=te;}
    }
    let vis_n=scan_end-scan_first;if vis_n<1 {return 0;}
    let sel=m_take(vis_n*8);let scount=0;let planar=1;
    let i=scan_first;
    while i<scan_end {
        let row=puppy_hover_tris+i*72;
        if load64(row+56)==grp {
            store64(sel+scount*8,i);scount=scount+1;
            if cg_dot(row+24,sn)<=999000000 {planar=0;}
        }
        i=i+1;
    }
    if !scount {return 0;}
    let merged_t=0;
    if planar {
        // Merge coplanar T-junction patches that did not share an exact vertex-index edge.
        let plane=m_take(vis_n*8);let pcount=0;let seed_slot=0;
        i=scan_first;
        while i<scan_end {
            let row=puppy_hover_tris+i*72;
            if load64(row+48)==tag && cg_dot(row+24,sn)>999000000 {
                let v0=puppy_hover_verts+load64(row)*24;
                if cg_abs(cg_dot(sn,cg_sub(v0,sv0)))<10000 {
                    if i==seed_idx {seed_slot=pcount;}
                    store64(plane+pcount*8,i);pcount=pcount+1;
                }
            }
            i=i+1;
        }
        if pcount>scount {
            merged_t=1;
            let marks=m_take(pcount*8);gui__zero(marks,pcount*8);
            let queue=m_take(pcount*8);store64(marks+seed_slot*8,1);store64(queue,seed_slot);
            let head=0;let tail=1;
            while head<tail {
                let cur=puppy_hover_tris+load64(plane+load64(queue+head*8)*8)*72;let v=0;
                while v<pcount {
                    if !load64(marks+v*8) && puppy_hover_tri_touch(cur,puppy_hover_tris+load64(plane+v*8)*72) {
                        store64(marks+v*8,1);store64(queue+tail*8,v);tail=tail+1;
                    }
                    v=v+1;
                }
                head=head+1;
            }
            scount=tail;i=0;
            while i<scount {store64(sel+i*8,load64(plane+load64(queue+i*8)*8));i=i+1;}
        }
    }
    let fill_rgb=puppy_hover_blend_tint(tag&0xffffffff);
    let edge_rgb=0xffb833;
    if is_select {fill_rgb=0xd48e18;edge_rgb=0xffa600;}
    let fill_buf=m_buffer();let edge_buf=m_buffer();
    if planar && merged_t {
        let all_pts=cg_array();i=0;
        while i<scount {
            let row=puppy_hover_tris+load64(sel+i*8)*72;let ridx=load64(row+64);
            let p0=puppy_hover_verts+load64(row)*24;
            let p1=puppy_hover_verts+load64(row+8)*24;
            let p2=puppy_hover_verts+load64(row+16)*24;
            puppy_face_add_unique(all_pts,p0);puppy_face_add_unique(all_pts,p1);puppy_face_add_unique(all_pts,p2);
            let nb=0;let n1=0;let n2=0;
            if puppy_hover_tri_norms && ridx<puppy_hover_raw_tri_count {nb=puppy_hover_tri_norms+ridx*36;n1=nb+12;n2=nb+24;}
            puppy_shaded_vertex(fill_buf,p0,fill_rgb,nb);
            puppy_shaded_vertex(fill_buf,p1,fill_rgb,n1);
            puppy_shaded_vertex(fill_buf,p2,fill_rgb,n2);
            i=i+1;
        }
        let segs=cg_array();i=0;
        while i<scount {
            let row=puppy_hover_tris+load64(sel+i*8)*72;
            let p0=puppy_hover_verts+load64(row)*24;
            let p1=puppy_hover_verts+load64(row+8)*24;
            let p2=puppy_hover_verts+load64(row+16)*24;
            puppy_face_emit_split_edge(segs,all_pts,p0,p1);
            puppy_face_emit_split_edge(segs,all_pts,p1,p2);
            puppy_face_emit_split_edge(segs,all_pts,p2,p0);
            i=i+1;
        }
        let nsegs=cg_count(segs);let cancelled=m_take((nsegs+1)*8);gui__zero(cancelled,(nsegs+1)*8);
        i=0;while i<nsegs {
            if !load64(cancelled+i*8) {
                let si=cg_at(segs,i);let ui=load64(si);let vi=load64(si+8);let j=i+1;
                while j<nsegs {
                    if !load64(cancelled+j*8) {
                        let sj=cg_at(segs,j);
                        if puppy_face_point_near(ui,load64(sj+8)) && puppy_face_point_near(vi,load64(sj)) {
                            store64(cancelled+i*8,1);store64(cancelled+j*8,1);j=nsegs;
                        }
                    }
                    j=j+1;
                }
            }
            i=i+1;
        }
        i=0;while i<nsegs {
            if !load64(cancelled+i*8) {
                let s=cg_at(segs,i);
                puppy_face_vertex(edge_buf,load64(s),edge_rgb);
                puppy_face_vertex(edge_buf,load64(s+8),edge_rgb);
            }
            i=i+1;
        }
    }else {
        let max_e=scount*3;
        let eslot=m_take(max_e*16);let nsegs=0;
        let hsize=64;while hsize<max_e*2 && hsize<262144 {hsize=hsize*2;}
        let hmask=hsize-1;
        let hhead=m_take(hsize*8);i=0;while i<hsize {store64(hhead+i*8,-1);i=i+1;}
        let enext=m_take(max_e*8);
        let cancelled=m_take(max_e+8);gui__zero(cancelled,max_e+8);
        i=0;
        while i<scount {
            let row=puppy_hover_tris+load64(sel+i*8)*72;let ridx=load64(row+64);
            let i0=load64(row);let i1=load64(row+8);let i2=load64(row+16);
            let p0=puppy_hover_verts+i0*24;let p1=puppy_hover_verts+i1*24;let p2=puppy_hover_verts+i2*24;
            let nb=0;let n1=0;let n2=0;
            if puppy_hover_tri_norms && ridx<puppy_hover_raw_tri_count {nb=puppy_hover_tri_norms+ridx*36;n1=nb+12;n2=nb+24;}
            puppy_shaded_vertex(fill_buf,p0,fill_rgb,nb);
            puppy_shaded_vertex(fill_buf,p1,fill_rgb,n1);
            puppy_shaded_vertex(fill_buf,p2,fill_rgb,n2);
            let ek=0;
            while ek<3 {
                let ui=i0;let vi=i1;
                if ek==1 {ui=i1;vi=i2;}else if ek==2 {ui=i2;vi=i0;}
                let lo=ui;let hi=vi;if lo>hi {lo=vi;hi=ui;}
                let h=((lo*73856093)^(hi*19349663))&hmask;
                let idx=nsegs;nsegs=nsegs+1;
                store64(eslot+idx*16,ui);store64(eslot+idx*16+8,vi);
                let matched=0;let cur=load64(hhead+h*8);
                while cur>=0 && !matched {
                    if !load8(cancelled+cur) && load64(eslot+cur*16)==vi && load64(eslot+cur*16+8)==ui {
                        store8(cancelled+idx,1);store8(cancelled+cur,1);matched=1;
                    }
                    cur=load64(enext+cur*8);
                }
                if !matched {
                    store64(enext+idx*8,load64(hhead+h*8));
                    store64(hhead+h*8,idx);
                }
                ek=ek+1;
            }
            i=i+1;
        }
        let surv=m_take((nsegs+1)*8);let nsurv=0;
        i=0;while i<nsegs {
            if !load8(cancelled+i) {store64(surv+nsurv*8,i);nsurv=nsurv+1;}
            i=i+1;
        }
        i=0;while i<nsurv {
            let si=load64(surv+i*8);
            if !load8(cancelled+si) {
                let ui=load64(eslot+si*16);let vi=load64(eslot+si*16+8);
                let pui=puppy_hover_verts+ui*24;let pvi=puppy_hover_verts+vi*24;
                let j=i+1;
                while j<nsurv {
                    let sj=load64(surv+j*8);
                    if !load8(cancelled+sj) {
                        let uj=load64(eslot+sj*16);let vj=load64(eslot+sj*16+8);
                        if puppy_face_point_near(pui,puppy_hover_verts+vj*24) && puppy_face_point_near(pvi,puppy_hover_verts+uj*24) {
                            store8(cancelled+si,1);store8(cancelled+sj,1);j=nsurv;
                        }
                    }
                    j=j+1;
                }
            }
            i=i+1;
        }
        i=0;while i<nsurv {
            let si=load64(surv+i*8);
            if !load8(cancelled+si) {
                puppy_face_vertex(edge_buf,puppy_hover_verts+load64(eslot+si*16)*24,edge_rgb);
                puppy_face_vertex(edge_buf,puppy_hover_verts+load64(eslot+si*16+8)*24,edge_rgb);
            }
            i=i+1;
        }
    }
    let fill_verts=load64(fill_buf+8)/28;let edge_verts=load64(edge_buf+8)/16;
    if !fill_verts {return 0;}
    if is_select {
        if !puppy_face_fill_mesh {puppy_face_fill_mesh=puppy_shaded_mesh();}
        if !render_mesh_upload(puppy_face_fill_mesh,m_data(fill_buf),fill_verts,0x88e4) {return 0;}
        puppy_face_fill_count=fill_verts;
        puppy_sel_face_key=puppy_sel_mesh_key(m_data(fill_buf),fill_verts,28);
        puppy_face_edge_count=0;
        if edge_verts {
            if !puppy_face_edge_mesh {puppy_face_edge_mesh=puppy_colored_mesh();}
            if render_mesh_upload(puppy_face_edge_mesh,m_data(edge_buf),edge_verts,0x88e4) {
                puppy_face_edge_count=edge_verts;
            }
        }
    }else {
        if !puppy_hover_face_fill_mesh {puppy_hover_face_fill_mesh=puppy_shaded_mesh();}
        if !render_mesh_upload(puppy_hover_face_fill_mesh,m_data(fill_buf),fill_verts,0x88e8) {return 0;}
        puppy_hover_face_fill_count=fill_verts;
        puppy_hover_face_edge_count=0;
        if edge_verts {
            if !puppy_hover_face_edge_mesh {puppy_hover_face_edge_mesh=puppy_colored_mesh();}
            if render_mesh_upload(puppy_hover_face_edge_mesh,m_data(edge_buf),edge_verts,0x88e8) {
                puppy_hover_face_edge_count=edge_verts;
            }
        }
    }
    if planar {return 2;}
    return 1;
}
fn puppy_hover_build_face(seed_idx) {
    return puppy_surface_upload_from_tri(seed_idx,0)>0;
}
fn puppy_hover_3d_move(x,y) {
    if puppy_button || puppy_sketch || puppy_extrusion_view_active || puppy_reader_report || puppy_sheet_scene {
        return puppy_hover_clear();
    }
    let w=gui_width(load64(puppy_device));let h=gui_height(load64(puppy_device));
    if y<76 || y>=h || x<0 || x>=w {return puppy_hover_clear();}
    if puppy_design_open && puppy_design_available() && x<puppy_design_width() {return puppy_hover_clear();}
    if puppy_tree_open && x<puppy_objects_width() {return puppy_hover_clear();}
    if x>=w-104 && y<204 {return puppy_hover_clear();}
    let hchanged=0;
    if !puppy_edge_kind {
        hchanged=puppy_planes_hover_handle_update(x,y);
        if puppy_planes_hover_handle>=0 {
            let sc=puppy_hover_clear_solid();
            let pc=puppy_planes_hover_clear_3d_plane_only();
            return hchanged || sc || pc;
        }
    }else if puppy_planes_hover_handle>=0 {
        puppy_planes_hover_handle=-1;puppy_planes_dirty=1;hchanged=1;
    }
    if !puppy_hover_vert_count && !puppy_hover_skvert_count && !puppy_hover_skedge_count {
        let cleared=puppy_hover_clear_solid();
        let pchanged=puppy_planes_hover_move(x,y);
        return hchanged || cleared || pchanged;
    }
    if puppy_edge_kind {
        if puppy_empty || !puppy_hover_edge_seg_count {return puppy_hover_clear();}
        let cid=puppy_find_visible_edge(x,y,8,2);
        if cid<0 {return puppy_hover_clear();}
        let pchanged=puppy_planes_hover_clear_3d();
        if puppy_hover_kind==3 && cid==puppy_hover_index {return hchanged || pchanged;}
        puppy_hover_kind=3;puppy_hover_index=cid;puppy_hover_tri_seed=-1;
        if !puppy_edge_upload_chain(cid,0,1) {return puppy_hover_clear();}
        return 1;
    }
    let best=puppy_find_visible_vertex(x,y,8500,1);
    if best>=0 {
        let vertex=puppy_hover_vertex_ptr(best);if !vertex {return puppy_hover_clear();}
        let pchanged=puppy_planes_hover_clear_3d_plane_only();
        let bchanged=puppy_pcb3d_hov_clear();
        if puppy_hover_kind==1 && best==puppy_hover_index {return hchanged || pchanged || bchanged;}
        puppy_hover_kind=1;puppy_hover_index=best;puppy_hover_tri_seed=-1;
        puppy_hover_face_fill_count=0;puppy_hover_face_edge_count=0;
        puppy_vertex_badge_upload(vertex,4600000,0);
        return 1;
    }
    if !puppy_empty && puppy_hover_edge_seg_count {
        let cid=puppy_find_visible_edge(x,y,7,0);
        if cid>=0 {
            let pchanged=puppy_planes_hover_clear_3d_plane_only();
            let bchanged=puppy_pcb3d_hov_clear();
            if puppy_hover_kind==3 && cid==puppy_hover_index {return hchanged || pchanged || bchanged;}
            puppy_hover_kind=3;puppy_hover_index=cid;puppy_hover_tri_seed=-1;
            if !puppy_edge_upload_chain(cid,0,1) {return puppy_hover_clear();}
            return 1;
        }
    }
    if puppy_part_sketch_available() && puppy_hover_skedge_count {
        let skid=puppy_find_visible_skedge(x,y,7);
        if skid>=0 {
            let pchanged=puppy_planes_hover_clear_3d_plane_only();
            let bchanged=puppy_pcb3d_hov_clear();
            if puppy_hover_kind==4 && skid==puppy_hover_index {return hchanged || pchanged || bchanged;}
            puppy_hover_kind=4;puppy_hover_index=skid;puppy_hover_tri_seed=-1;
            if !puppy_edge_upload_chain(skid,1,1) {return puppy_hover_clear();}
            return 1;
        }
    }
    if puppy_empty || !puppy_hover_tri_count {
        let cleared=puppy_hover_clear_solid();
        let pchanged=puppy_planes_hover_move(x,y);
        let bchanged=puppy_pcb3d_hov_clear();
        return hchanged || cleared || pchanged || bchanged;
    }
    let ray=puppy_ray(x,y);if !ray {cg_error=0;return puppy_hover_clear();}
    let origin=load64(ray);let dir=cg_normal(load64(ray+8));if !dir {cg_error=0;return puppy_hover_clear();}
    let hit=puppy_hover_tri_hit(origin,dir);
    if !puppy_edge_kind && !puppy_mating && !puppy_empty && puppy_pcb3d_scene_count>0 {
        let max_t=0x3fffffffffffffff;let can_pcb=1;
        if hit {
            let pt=load64(hit+16);let rorig=load64(ray);let rdir=load64(ray+8);
            let ax=0;if cg_abs(load64(rdir+8))>cg_abs(load64(rdir+ax)) {ax=8;}
            if cg_abs(load64(rdir+16))>cg_abs(load64(rdir+ax)) {ax=16;}
            let d_ax=load64(rdir+ax);
            if cg_abs(d_ax)>=100 {
                max_t=((load64(pt+ax)-load64(rorig+ax))*1000)/d_ax+1500;
                if max_t<0 {can_pcb=0;}
            }
        }
        let hk_p=m_take(8);let hid_p=m_take(8);let hlbl_p=m_take(8);let ht_p=m_take(8);
        if can_pcb && puppy_pcb3d_pick_hover_ray_max(1,ray,max_t,hk_p,hid_p,hlbl_p,ht_p) {
            let sc=puppy_hover_clear_solid();
            let pc=puppy_planes_hover_clear_3d_plane_only();
            let bc=puppy_pcb3d_hov_set(1,load64(hk_p),load64(hid_p));
            return hchanged || sc || pc || bc;
        }
    }
    let pcb_hc=puppy_pcb3d_hov_clear();
    if !hit {
        let cleared=puppy_hover_clear_solid();
        let pchanged=puppy_planes_hover_move(x,y);
        return hchanged || cleared || pchanged || pcb_hc;
    }
    let tri=load64(hit);
    let pchanged=puppy_planes_hover_clear_3d_plane_only();
    if puppy_hover_kind==2 && puppy_hover_same_face(tri,puppy_hover_tri_seed) {return hchanged || pchanged || pcb_hc;}
    puppy_hover_kind=2;puppy_hover_index=-1;puppy_hover_count=0;puppy_hover_tri_seed=tri;
    if !puppy_hover_build_face(tri) {return puppy_hover_clear();}
    return 1;
}
fn puppy_tree_highlight_feature(project,part,node) {
    puppy_tree_highlight_clear();
    if !part || !node || puppy_empty {return 0;}
    let fid=j_string(node,"id");let ftype=j_string(node,"type");
    if m_eq(ftype,"extrude") && puppy_hover_tri_count>0 && puppy_hover_vis_end>puppy_hover_vis_first {
        cg_begin();
        let sources=cg_array();
        pc_evaluate_part(part,sources);
        cg_error=0;
        let src=0;let si=0;
        while si<cg_count(sources) && !src {
            let cand=cg_at(sources,si);
            if m_eq(load64(cand),fid) {src=cand;}
            si=si+1;
        }
        if src {
            let fcount=pc_source_face_count(src);
            if fcount>0 {
                let frames=m_take(fcount*8);let fi=0;
                while fi<fcount {
                    store64(frames+fi*8,pc_source_frame(src,fi+1));
                    fi=fi+1;
                }
                let is_cut=m_eq(j_string(node,"operation"),"cut");
                let tri_mark=m_take(puppy_hover_tri_count);gui__zero(tri_mark,puppy_hover_tri_count);
                let fill_buf=m_buffer();
                let i=puppy_hover_vis_first;
                while i<puppy_hover_vis_end {
                    let row=puppy_hover_tris+i*72;
                    let p0=puppy_hover_verts+load64(row)*24;
                    let p1=puppy_hover_verts+load64(row+8)*24;
                    let p2=puppy_hover_verts+load64(row+16)*24;
                    let n=row+24;
                    let c=cg_v((load64(p0)+load64(p1)+load64(p2))/3,
                               (load64(p0+8)+load64(p1+8)+load64(p2+8))/3,
                               (load64(p0+16)+load64(p1+16)+load64(p2+16))/3);
                    fi=0;let matched=0;
                    while fi<fcount && !matched {
                        let frame=load64(frames+fi*8);
                        if frame {
                            let fnrm=load64(frame+24);
                            let ndot=cg_dot(fnrm,n);
                            if (!is_cut && ndot>999000000) || (is_cut && ndot < -999000000) {
                                let delta=cg_sub(c,load64(frame));
                                if cg_abs(cg_dot(fnrm,delta))<10000 {
                                    let uv=cg_v(cg_dot(load64(frame+8),delta),cg_dot(load64(frame+16),delta),0);
                                    let loops=pc_face_loops(src,fi+1);
                                    if loops && pc_inside(cg_at(loops,0),uv) {
                                        let inside=1;let li=1;
                                        while inside && li<cg_count(loops) {
                                            if pc_inside(cg_at(loops,li),uv) {inside=0;}
                                            li=li+1;
                                        }
                                        if inside {matched=1;}
                                    }
                                }
                            }
                        }
                        fi=fi+1;
                    }
                    if matched {
                        store8(tri_mark+i,1);
                        let ridx=load64(row+64);let nb=0;let n1=0;let n2=0;
                        if puppy_hover_tri_norms && ridx<puppy_hover_raw_tri_count {nb=puppy_hover_tri_norms+ridx*36;n1=nb+12;n2=nb+24;}
                        puppy_shaded_vertex(fill_buf,p0,0xd48e18,nb);
                        puppy_shaded_vertex(fill_buf,p1,0xd48e18,n1);
                        puppy_shaded_vertex(fill_buf,p2,0xd48e18,n2);
                    }
                    i=i+1;
                }
                cg_error=0;
                let fill_verts=load64(fill_buf+8)/28;
                if fill_verts>0 {
                    if !puppy_tree_fill_mesh {puppy_tree_fill_mesh=puppy_shaded_mesh();}
                    if render_mesh_upload(puppy_tree_fill_mesh,m_data(fill_buf),fill_verts,0x88e4) {
                        puppy_tree_fill_count=fill_verts;
                    }
                    let edge_buf=m_buffer();let cid=0;
                    while cid<puppy_hover_edge_chain_count {
                        let ch=puppy_hover_edge_chains+cid*64;
                        let t0=load64(ch+40);let t1=load64(ch+48);
                        let m0=t0>=0 && t0<puppy_hover_tri_count && load8(tri_mark+t0);
                        let m1=t1>=0 && t1<puppy_hover_tri_count && load8(tri_mark+t1);
                        if m0 || m1 {
                            let seg=load64(ch);let scount=load64(ch+8);let si2=0;
                            while si2<scount {
                                let s=puppy_hover_edge_segs+(seg+si2)*32;
                                let pa=puppy_hover_verts+load64(s)*24;
                                let pb=puppy_hover_verts+load64(s+8)*24;
                                puppy_face_vertex(edge_buf,pa,0xffa600);
                                puppy_face_vertex(edge_buf,pb,0xffa600);
                                si2=si2+1;
                            }
                        }
                        cid=cid+1;
                    }
                    let edge_verts=load64(edge_buf+8)/16;
                    if edge_verts>0 {
                        if !puppy_tree_edge_mesh {puppy_tree_edge_mesh=puppy_colored_mesh();}
                        if render_mesh_upload(puppy_tree_edge_mesh,m_data(edge_buf),edge_verts,0x88e4) {
                            puppy_tree_edge_count=edge_verts;
                        }
                    }
                    return 1;
                }
            }
        }
    }
    if !puppy_catalog {return 0;}
    let parts=j_parse(puppy_catalog+24);
    let entry=pc_find(parts,fid);
    if !entry {
        let owner_id="";let n=pc_first(pc_nodes(part));let done=0;
        while n && !done {
            if pc_model_feature(n) && m_eq(j_string(n,"operation"),"newBody") {owner_id=j_string(n,"id");}
            if n==node {done=1;}else {n=load64(n+24);}
        }
        if m_len(owner_id) {entry=pc_find(parts,owner_id);}
        if !entry && cg_j_count(parts)==1 {entry=pc_first(parts);}
    }
    if entry {
        puppy_pick_id=puppy_snapshot(j_string(entry,"id"));
        puppy_first=j_integer(entry,"first");
        puppy_last=puppy_first+j_integer(entry,"count");
        return 1;
    }
    return 0;
}
fn puppy_tree_highlight_sketch_3d(project,sketch_id,entity_id) {
    puppy_tree_highlight_clear();
    if !sketch_id || !m_len(sketch_id) || !cad_project_part(project) {return 0;}
    let ids=cg_array();cg_push(ids,sketch_id);
    let paths=cad_project_world_sketch_paths(project,ids);
    cg_error=0;
    if !paths || !cg_count(paths) {return 0;}
    let edge_buf=m_buffer();let pt_hit=0;let i=0;
    while i<cg_count(paths) {
        let path=cg_at(paths,i);let ent=load64(path+16);
        if !entity_id || !m_len(entity_id) || m_eq(j_string(ent,"id"),entity_id) {
            let pts=load64(path);let n=cg_count(pts);
            if n==1 && !pt_hit {pt_hit=cg_at(pts,0);}
            if n>1 {
                let segs=n-1+load64(path+8);let j=0;
                while j<segs {
                    puppy_face_vertex(edge_buf,cg_at(pts,j),0xffa600);
                    puppy_face_vertex(edge_buf,cg_at(pts,(j+1)%n),0xffa600);
                    j=j+1;
                }
            }
        }
        i=i+1;
    }
    let edge_verts=load64(edge_buf+8)/16;
    if edge_verts>0 {
        if !puppy_tree_edge_mesh {puppy_tree_edge_mesh=puppy_colored_mesh();}
        if render_mesh_upload(puppy_tree_edge_mesh,m_data(edge_buf),edge_verts,0x88e4) {
            puppy_tree_edge_count=edge_verts;
        }
        return 1;
    }
    if pt_hit {
        puppy_vertex_badge_upload(pt_hit,5200000,1);
        return 1;
    }
    return 0;
}
fn puppy_draw_face_selection_fills() {
    let show_tree=!puppy_props_open && puppy_tree_fill_count;
    if !puppy_face_fill_count && !puppy_hover_face_fill_count && !show_tree {return 1;}
    if puppy_draw_ranges && puppy_angle!=puppy_home {return 1;}
    let ok=1;
    render_depth_write(puppy_device,0);
    if ok && puppy_hover_face_fill_count && !puppy_draw_wire(puppy_hover_face_fill_mesh,3,4,0,puppy_hover_face_fill_count) {ok=0;}
    if ok && !puppy_props_open && puppy_tree_fill_count && !puppy_draw_wire(puppy_tree_fill_mesh,3,4,0,puppy_tree_fill_count) {ok=0;}
    if ok && puppy_face_fill_count && !puppy_draw_wire(puppy_face_fill_mesh,3,4,0,puppy_face_fill_count) {ok=0;}
    render_depth_write(puppy_device,1);
    return ok;
}
fn puppy_draw_face_selection_edges() {
    let show_tree=!puppy_props_open && puppy_tree_edge_count;
    if !puppy_face_tube_count && !puppy_face_edge_count
        && !puppy_hover_count && !puppy_sel_vert_count
        && !puppy_hover_face_edge_count && !show_tree {return 1;}
    if puppy_draw_ranges && puppy_angle!=puppy_home {return 1;}
    if puppy_hover_face_edge_count && !puppy_draw_wire(puppy_hover_face_edge_mesh,2,1,0,puppy_hover_face_edge_count) {return 0;}
    if !puppy_props_open && puppy_tree_edge_count && !puppy_draw_wire(puppy_tree_edge_mesh,2,1,0,puppy_tree_edge_count) {return 0;}
    if puppy_face_tube_count && !puppy_draw_wire(puppy_face_tube_mesh,2,4,0,puppy_face_tube_count) {return 0;}
    if puppy_face_edge_count && !puppy_draw_wire(puppy_face_edge_mesh,2,1,0,puppy_face_edge_count) {return 0;}
    if puppy_sel_vert_count && !puppy_draw_wire(puppy_sel_vert_mesh,2,4,0,puppy_sel_vert_count) {return 0;}
    if puppy_hover_count && !puppy_draw_wire(puppy_hover_mesh,2,4,0,puppy_hover_count) {return 0;}
    return 1;
}
fn puppy_draw_face_selection() {
    return puppy_draw_face_selection_fills() && puppy_draw_face_selection_edges();
}
