// Visible 3D default reference planes (Top XY, Front XZ, Right YZ) for Part mode
// and 3D Sketch orbit, plus Design-tree selection highlight, 3D ray picking,
// and interactive corner-handle resizing.

global puppy_planes_fill_mesh=0;
global puppy_planes_line_mesh=0;
global puppy_planes_handle_mesh=0;
global puppy_planes_origin_mesh=0;
global puppy_planes_dirty=1;
global puppy_planes_fill_count=0;
global puppy_planes_line_count=0;
global puppy_planes_handle_count=0;
global puppy_planes_half=50000000;
global puppy_planes_hover_3d=0;
global puppy_planes_hover_tree=0;
global puppy_planes_hover_handle=-1;
global puppy_planes_drag_active=0;
global puppy_planes_drag_code=0;
global puppy_planes_drag_corner=-1;
global puppy_planes_drag_u0=0;
global puppy_planes_drag_u1=0;
global puppy_planes_drag_v0=0;
global puppy_planes_drag_v1=0;
global puppy_planes_drag_orig_u0=0;
global puppy_planes_drag_orig_u1=0;
global puppy_planes_drag_orig_v0=0;
global puppy_planes_drag_orig_v1=0;
global puppy_planes_cache_vis=0;
global puppy_planes_cache_sel=0;
global puppy_planes_cache_bounds=0;

fn puppy_planes_code_num(code) {
    if !code {return 0;}
    if m_eq(code,"XY") {return 1;}
    if m_eq(code,"XZ") {return 2;}
    if m_eq(code,"YZ") {return 3;}
    return 0;
}

fn puppy_planes_pickable() {
    return !puppy_step_input && !puppy_reader_report && !puppy_extrusion_view_active
        && (!puppy_sketch || (puppy_draft && puppy_draft_3d))
        && (puppy_planes_fill_count || puppy_planes_line_count || puppy_planes_dirty);
}

fn puppy_planes_available() {
    return !puppy_step_input && !puppy_reader_report && !puppy_extrusion_view_active && !puppy_planes_dirty
        && (!puppy_sketch || (puppy_draft && puppy_draft_3d))
        && (puppy_planes_fill_count || puppy_planes_line_count);
}

fn puppy_planes_hover_clear_3d_plane_only() {
    if !puppy_planes_hover_3d {return 0;}
    puppy_planes_hover_3d=0;puppy_planes_dirty=1;return 1;
}

fn puppy_planes_hover_clear_3d() {
    let changed=0;
    if puppy_planes_hover_3d {puppy_planes_hover_3d=0;puppy_planes_dirty=1;changed=1;}
    if puppy_planes_hover_handle>=0 {puppy_planes_hover_handle=-1;puppy_planes_dirty=1;changed=1;}
    return changed;
}

fn puppy_planes_hover_set_tree(code_num) {
    if puppy_planes_hover_tree==code_num {return 0;}
    puppy_planes_hover_tree=code_num;puppy_planes_dirty=1;return 1;
}

fn puppy_planes_effective_bounds(part,node,default_h,out) {
    if puppy_planes_drag_active && puppy_planes_code_num(j_string(node,"plane"))==puppy_planes_drag_code {
        store64(out,puppy_planes_drag_u0);store64(out+8,puppy_planes_drag_u1);
        store64(out+16,puppy_planes_drag_v0);store64(out+24,puppy_planes_drag_v1);
        return 1;
    }
    return puppy_plane_bounds(part,node,default_h,out);
}

fn puppy_planes_corner_point(code,u,v) {
    if m_eq(code,"XY") {return cg_v(u,v,0);}
    if m_eq(code,"XZ") {return cg_v(u,0,v);}
    if m_eq(code,"YZ") {return cg_v(0,u,v);}
    return 0;
}

fn puppy_planes_selected_node(project) {
    let part=cad_project_part(project);if !part {return 0;}
    let sel_id=puppy_planes_selected_id(project);if !sel_id {return 0;}
    let n=pc_first(pc_nodes(part));
    while n {
        if m_eq(j_string(n,"type"),"referencePlane") && m_eq(j_string(n,"id"),sel_id) && puppy_plane_displayed(part,n) {
            return n;
        }
        n=load64(n+24);
    }
    return 0;
}

fn puppy_planes_pick_cached(x,y) {
    if !puppy_planes_cache_vis || !puppy_planes_cache_bounds {return 0;}
    let ray=puppy_ray(x,y);if !ray {return 0;}
    let orig=load64(ray);let dir=load64(ray+8);
    let u_p=m_take(8);let v_p=m_take(8);let t_p=m_take(8);
    let best_num=0;let best_t=0;
    let cnum=1;
    while cnum<=3 {
        if puppy_planes_cache_vis&(1<<(cnum-1)) {
            if render_ray_plane_hit(orig,dir,3-cnum,0,0,u_p,v_p,t_p) {
                let t=load64(t_p);
                if !best_num || f64_lt(t,best_t) {
                    let c1=load64(u_p);let c2=load64(v_p);
                    let cb=puppy_planes_cache_bounds+(cnum-1)*32;
                    let u0=load64(cb);let u1=load64(cb+8);let v0=load64(cb+16);let v1=load64(cb+24);
                    if puppy_planes_drag_active && cnum==puppy_planes_drag_code {
                        u0=puppy_planes_drag_u0;u1=puppy_planes_drag_u1;v0=puppy_planes_drag_v0;v1=puppy_planes_drag_v1;
                    }
                    if c1>=u0 && c1<=u1 && c2>=v0 && c2<=v1 {
                        best_num=cnum;best_t=t;
                    }
                }
            }
        }
        cnum=cnum+1;
    }
    return best_num;
}
fn puppy_planes_hover_move(x,y) {
    let next=0;
    if puppy_planes_pickable() && !puppy_button && puppy_planes_cache_vis {
        let w=gui_width(load64(puppy_device));let h=gui_height(load64(puppy_device));
        if y>=76 && y<h && x>=0 && x<w
            && !(puppy_design_open && puppy_design_available() && x<puppy_design_width())
            && !(puppy_tree_open && x<puppy_objects_width())
            && !(x>=w-104 && y<204) {
            next=puppy_planes_pick_cached(x,y);
        }
    }
    if next==puppy_planes_hover_3d {return 0;}
    puppy_planes_hover_3d=next;puppy_planes_dirty=1;return 1;
}

fn puppy_planes_pick_handle(project,x,y) {
    if !puppy_planes_pickable() {return -1;}
    let part=cad_project_part(project);if !part {return -1;}
    let node=puppy_planes_selected_node(project);if !node {return -1;}
    let code=j_string(node,"plane");
    let def_h=puppy_planes_half;if def_h<=0 {def_h=50000000;}
    let b=m_take(32);puppy_planes_effective_bounds(part,node,def_h,b);
    let u0=load64(b);let u1=load64(b+8);let v0=load64(b+16);let v1=load64(b+24);
    let win_h=gui_height(load64(puppy_device));if win_h<1 {return -1;}
    let ray=puppy_ray(x,y);if !ray {cg_error=0;return -1;}
    let origin=load64(ray);let dir=cg_normal(load64(ray+8));if !dir {cg_error=0;return -1;}
    let distance=puppy_radius*puppy_zoom/100+2;
    let best=-1;let best_along=0x7fffffffffffffff;let best_d2=0x7fffffffffffffff;
    let i=0;
    while i<4 {
        let u=u0;if i==1 || i==2 {u=u1;}
        let v=v0;if i>=2 {v=v1;}
        let p=puppy_planes_corner_point(code,u,v);
        let hit=puppy_edge_ray_seg_hit(p,p,origin,dir,14,win_h,distance);
        if hit {
            let d2=load64(hit);let along=load64(hit+8);
            if best<0 || along+80<best_along || (along<=best_along+80 && d2<best_d2) {
                best=i;best_along=along;best_d2=d2;
            }
        }
        i=i+1;
    }
    return best;
}

fn puppy_planes_hover_handle_update(x,y) {
    let next=-1;
    if puppy_planes_pickable() && !puppy_button && !puppy_sketch && puppy_planes_cache_sel>0 && puppy_planes_cache_bounds {
        let win_h=gui_height(load64(puppy_device));
        if win_h>=1 {
            let ray=puppy_ray(x,y);
            if ray {
                let origin=load64(ray);let dir=cg_normal(load64(ray+8));
                if dir {
                    let cnum=puppy_planes_cache_sel;
                    let code="XY";if cnum==2 {code="XZ";}else if cnum==3 {code="YZ";}
                    let cb=puppy_planes_cache_bounds+(cnum-1)*32;
                    let u0=load64(cb);let u1=load64(cb+8);let v0=load64(cb+16);let v1=load64(cb+24);
                    if puppy_planes_drag_active && cnum==puppy_planes_drag_code {
                        u0=puppy_planes_drag_u0;u1=puppy_planes_drag_u1;v0=puppy_planes_drag_v0;v1=puppy_planes_drag_v1;
                    }
                    let distance=puppy_radius*puppy_zoom/100+2;
                    let best=-1;let best_along=0x7fffffffffffffff;let best_d2=0x7fffffffffffffff;
                    let i=0;
                    while i<4 {
                        let u=u0;if i==1 || i==2 {u=u1;}
                        let v=v0;if i>=2 {v=v1;}
                        let p=puppy_planes_corner_point(code,u,v);
                        let hit=puppy_edge_ray_seg_hit(p,p,origin,dir,14,win_h,distance);
                        if hit {
                            let d2=load64(hit);let along=load64(hit+8);
                            if best<0 || along+80<best_along || (along<=best_along+80 && d2<best_d2) {
                                best=i;best_along=along;best_d2=d2;
                            }
                        }
                        i=i+1;
                    }
                    next=best;
                }
            }else {cg_error=0;}
        }
    }
    if next==puppy_planes_hover_handle {return 0;}
    puppy_planes_hover_handle=next;puppy_planes_dirty=1;return 1;
}

fn puppy_planes_drag_begin(project,corner) {
    let part=cad_project_part(project);if !part {return 0;}
    let node=puppy_planes_selected_node(project);if !node {return 0;}
    let def_h=puppy_planes_half;if def_h<=0 {def_h=50000000;}
    let b=m_take(32);puppy_plane_bounds(part,node,def_h,b);
    let u0=load64(b);let u1=load64(b+8);let v0=load64(b+16);let v1=load64(b+24);
    puppy_planes_drag_active=1;
    puppy_planes_drag_code=puppy_planes_code_num(j_string(node,"plane"));
    puppy_planes_drag_corner=corner;
    puppy_planes_drag_u0=u0;puppy_planes_drag_u1=u1;puppy_planes_drag_v0=v0;puppy_planes_drag_v1=v1;
    puppy_planes_drag_orig_u0=u0;puppy_planes_drag_orig_u1=u1;puppy_planes_drag_orig_v0=v0;puppy_planes_drag_orig_v1=v1;
    puppy_planes_hover_3d=0;puppy_planes_hover_handle=corner;puppy_planes_dirty=1;
    return puppy_title(project,"Drag corner to resize plane");
}

fn puppy_planes_drag_move(x,y) {
    if !puppy_planes_drag_active {return 1;}
    let project=cad_project_open(puppy_history+24);
    let node=puppy_planes_selected_node(project);
    let code_num=puppy_planes_drag_code;
    if code_num<1 || code_num>3 {return 1;}
    let ray=puppy_ray(x,y);if !ray {cg_error=0;return 1;}
    let u_p=m_take(8);let v_p=m_take(8);
    if !render_ray_plane_hit(load64(ray),load64(ray+8),3-code_num,0,35000000,u_p,v_p,0) {cg_error=0;return 1;}
    let cu=load64(u_p);let cv=load64(v_p);
    let min_span=10000000;let max_abs=5000000000;
    let c=puppy_planes_drag_corner;
    if c==0 {
        puppy_planes_drag_u0=puppy_limit(cu,-max_abs,puppy_planes_drag_u1-min_span);
        puppy_planes_drag_v0=puppy_limit(cv,-max_abs,puppy_planes_drag_v1-min_span);
    }else if c==1 {
        puppy_planes_drag_u1=puppy_limit(cu,puppy_planes_drag_u0+min_span,max_abs);
        puppy_planes_drag_v0=puppy_limit(cv,-max_abs,puppy_planes_drag_v1-min_span);
    }else if c==2 {
        puppy_planes_drag_u1=puppy_limit(cu,puppy_planes_drag_u0+min_span,max_abs);
        puppy_planes_drag_v1=puppy_limit(cv,puppy_planes_drag_v0+min_span,max_abs);
    }else if c==3 {
        puppy_planes_drag_u0=puppy_limit(cu,-max_abs,puppy_planes_drag_u1-min_span);
        puppy_planes_drag_v1=puppy_limit(cv,puppy_planes_drag_v0+min_span,max_abs);
    }
    puppy_planes_dirty=1;
    let pname="Plane";
    if node {pname=puppy_design_name(node,j_string(node,"plane"));}
    let w_nm=((puppy_planes_drag_u1-puppy_planes_drag_u0)+50000)/100000*100000;
    let h_nm=((puppy_planes_drag_v1-puppy_planes_drag_v0)+50000)/100000*100000;
    return puppy_title(project,m_cat("Resizing ",m_cat(pname,m_cat(" (",m_cat(puppy_display_number(w_nm),m_cat(" × ",m_cat(puppy_display_number(h_nm)," mm)")))))));
}

fn puppy_planes_drag_end(commit,was_moved) {
    let u0=puppy_planes_drag_u0;let u1=puppy_planes_drag_u1;
    let v0=puppy_planes_drag_v0;let v1=puppy_planes_drag_v1;
    let changed=u0!=puppy_planes_drag_orig_u0 || u1!=puppy_planes_drag_orig_u1
        || v0!=puppy_planes_drag_orig_v0 || v1!=puppy_planes_drag_orig_v1;
    puppy_planes_drag_active=0;puppy_planes_drag_code=0;puppy_planes_drag_corner=-1;
    puppy_planes_hover_handle=-1;puppy_planes_dirty=1;
    let project=cad_project_open(puppy_history+24);
    if !commit {
        if was_moved {return puppy_title(project,"Resize cancelled");}
        return 1;
    }
    if was_moved && changed {
        let part=cad_project_part(project);let node=puppy_planes_selected_node(project);
        if part && node {
            let updated=puppy_set_plane_bounds(project,part,node,u0,u1,v0,v1);
            if updated {
                let pname=puppy_design_name(node,j_string(node,"plane"));
                puppy_push(updated);
                puppy_planes_dirty=1;puppy_tree_dirty=1;puppy_toolbar_dirty=1;
                return puppy_title(updated,m_cat("Resized ",pname));
            }
        }
    }
    return puppy_title(project,"Drag corner to resize plane");
}

fn puppy_planes_select_node(project,node) {
    if !node {return 0;}
    let part=cad_project_part(project);let id=j_string(node,"id");
    let rows=puppy_design_rows(project);
    let row=puppy_design_find_node_row(rows,part,"plane",id);
    if row {return puppy_design_sync_row(project,row);}
    puppy_design_select(puppy_design_key("plane",id));
    puppy_planes_dirty=1;puppy_tree_dirty=1;
    return 1;
}

fn puppy_planes_clear_selection(project) {
    if !puppy_planes_selected_id(project) {return 0;}
    puppy_drop(puppy_design_selection);puppy_design_selection=0;
    puppy_planes_dirty=1;puppy_tree_dirty=1;
    return 1;
}

fn puppy_planes_half_extent() {
    let h=50000000;
    let max_abs=0;
    if !puppy_empty && puppy_visible_count && puppy_mesh_bounds {
        let k=0;
        while k<48 {
            let v=cg_abs(load64(puppy_mesh_bounds+k));
            if v>max_abs {max_abs=v;}
            k=k+8;
        }
    }
    if puppy_part_sketch_available() && puppy_part_sketch_bounds {
        let k=0;
        while k<48 {
            let v=cg_abs(load64(puppy_part_sketch_bounds+k));
            if v<500000000 && v>max_abs {max_abs=v;}
            k=k+8;
        }
    }
    if max_abs>0 {
        let scaled=max_abs*115/100;
        if scaled>h {h=scaled;}
    }
    if h>500000000 {h=500000000;}
    return h;
}

fn puppy_planes_key_matches(full,suffix) {
    if !full || !suffix {return 0;}
    let flen=m_len(full);let slen=m_len(suffix);
    if flen==slen {return m_eq(full,suffix);}
    if flen>slen && load8(full+flen-slen-1)==47 {return m_eq(full+flen-slen,suffix);}
    return 0;
}

fn puppy_planes_selected_id(project) {
    if !puppy_design_selection {return 0;}
    let part=cad_project_part(project);if !part {return 0;}
    let n=pc_first(pc_nodes(part));
    while n {
        if m_eq(j_string(n,"type"),"referencePlane") {
            let id=j_string(n,"id");
            if puppy_planes_key_matches(puppy_design_selection+24,puppy_design_key("plane",id)) {return id;}
        }
        n=load64(n+24);
    }
    return 0;
}

fn puppy_planes_emit_v(buf,x_nm,y_nm,z_nm,rgb,alpha) {
    let p=m_take(16);
    render_float(p,x_nm,1000000000);
    render_float(p+4,y_nm,1000000000);
    render_float(p+8,z_nm,1000000000);
    store8(p+12,(rgb>>16)&255);
    store8(p+13,(rgb>>8)&255);
    store8(p+14,rgb&255);
    store8(p+15,alpha&255);
    m_append(buf,p,16);
}

fn puppy_planes_emit_quad(fill,lines,p0,p1,p2,p3,fill_rgb,border_rgb,alpha) {
    puppy_planes_emit_v(fill,load64(p0),load64(p0+8),load64(p0+16),fill_rgb,alpha);
    puppy_planes_emit_v(fill,load64(p1),load64(p1+8),load64(p1+16),fill_rgb,alpha);
    puppy_planes_emit_v(fill,load64(p2),load64(p2+8),load64(p2+16),fill_rgb,alpha);
    puppy_planes_emit_v(fill,load64(p0),load64(p0+8),load64(p0+16),fill_rgb,alpha);
    puppy_planes_emit_v(fill,load64(p2),load64(p2+8),load64(p2+16),fill_rgb,alpha);
    puppy_planes_emit_v(fill,load64(p3),load64(p3+8),load64(p3+16),fill_rgb,alpha);

    puppy_planes_emit_v(lines,load64(p0),load64(p0+8),load64(p0+16),border_rgb,255);
    puppy_planes_emit_v(lines,load64(p1),load64(p1+8),load64(p1+16),border_rgb,255);
    puppy_planes_emit_v(lines,load64(p1),load64(p1+8),load64(p1+16),border_rgb,255);
    puppy_planes_emit_v(lines,load64(p2),load64(p2+8),load64(p2+16),border_rgb,255);
    puppy_planes_emit_v(lines,load64(p2),load64(p2+8),load64(p2+16),border_rgb,255);
    puppy_planes_emit_v(lines,load64(p3),load64(p3+8),load64(p3+16),border_rgb,255);
    puppy_planes_emit_v(lines,load64(p3),load64(p3+8),load64(p3+16),border_rgb,255);
    puppy_planes_emit_v(lines,load64(p0),load64(p0+8),load64(p0+16),border_rgb,255);
}

fn puppy_planes_emit_plane(fill,lines,handles,code,u0,u1,v0,v1,fill_rgb,border_rgb,alpha,show_handles) {
    let p0=puppy_planes_corner_point(code,u0,v0);
    let p1=puppy_planes_corner_point(code,u1,v0);
    let p2=puppy_planes_corner_point(code,u1,v1);
    let p3=puppy_planes_corner_point(code,u0,v1);
    if !p0 {return 0;}
    puppy_planes_emit_quad(fill,lines,p0,p1,p2,p3,fill_rgb,border_rgb,alpha);
    if show_handles {
        let i=0;
        while i<4 {
            let pt=p0;
            if i==1 {pt=p1;}
            else if i==2 {pt=p2;}
            else if i==3 {pt=p3;}
            let hrgb=0x7aa6d6;
            if i==puppy_planes_hover_handle || (puppy_planes_drag_active && i==puppy_planes_drag_corner) {
                hrgb=0xffd26e;
            }
            puppy_planes_emit_v(handles,load64(pt),load64(pt+8),load64(pt+16),hrgb,255);
            i=i+1;
        }
    }
    return 1;
}

fn puppy_planes_upload(project) {
    puppy_planes_dirty=0;puppy_planes_fill_count=0;puppy_planes_line_count=0;
    puppy_planes_handle_count=0;
    puppy_planes_cache_vis=0;puppy_planes_cache_sel=0;
    let part=cad_project_part(project);if !part {return 1;}
    if !puppy_planes_cache_bounds {
        puppy_planes_cache_bounds=alloc(96);
        if puppy_planes_cache_bounds>0 {gui__zero(puppy_planes_cache_bounds,96);}
    }
    let h=puppy_planes_half_extent();puppy_planes_half=h;
    let sel_id=puppy_planes_selected_id(project);
    let hover_num=puppy_planes_hover_3d;if !hover_num {hover_num=puppy_planes_hover_tree;}
    let fill=m_buffer();let lines=m_buffer();let handles=m_buffer();
    let b=m_take(32);
    let pass=0;
    while pass<3 {
        let n=pc_first(pc_nodes(part));
        while n {
            if m_eq(j_string(n,"type"),"referencePlane") && puppy_plane_displayed(part,n) {
                let code=j_string(n,"plane");
                let cnum=puppy_planes_code_num(code);
                let id=j_string(n,"id");
                let is_sel=sel_id && m_eq(id,sel_id);
                let is_hov=hover_num && cnum==hover_num;
                let stage=0;
                if is_sel {stage=2;}
                else if is_hov {stage=1;}
                if stage==pass {
                    puppy_planes_effective_bounds(part,n,h,b);
                    if cnum>=1 && cnum<=3 {
                        puppy_planes_cache_vis=puppy_planes_cache_vis|(1<<(cnum-1));
                        if is_sel {puppy_planes_cache_sel=cnum;}
                        if puppy_planes_cache_bounds>0 {m_copy(puppy_planes_cache_bounds+(cnum-1)*32,b,32);}
                    }
                    let fill_rgb=0x5d8eb8;let border_rgb=0x7aa6cc;let alpha=24;
                    let show_handles=0;
                    if stage==1 {
                        fill_rgb=0xffc252;border_rgb=0xffc857;alpha=38;
                    }else if stage==2 {
                        fill_rgb=0xffb22e;border_rgb=0xffa214;alpha=136;show_handles=1;
                        if is_hov {alpha=144;}
                    }
                    puppy_planes_emit_plane(fill,lines,handles,code,load64(b),load64(b+8),load64(b+16),load64(b+24),fill_rgb,border_rgb,alpha,show_handles);
                }
            }
            n=load64(n+24);
        }
        pass=pass+1;
    }
    let fcount=load64(fill+8)/16;let lcount=load64(lines+8)/16;
    let hcount=load64(handles+8)/16;
    if !fcount && !lcount {return 1;}
    if !puppy_planes_fill_mesh {puppy_planes_fill_mesh=puppy_colored_mesh();}
    if !puppy_planes_line_mesh {puppy_planes_line_mesh=puppy_colored_mesh();}
    if !puppy_planes_origin_mesh {puppy_planes_origin_mesh=puppy_colored_mesh();}
    if !render_mesh_upload(puppy_planes_fill_mesh,m_data(fill),fcount,0x88e4) {return 0;}
    if !render_mesh_upload(puppy_planes_line_mesh,m_data(lines),lcount,0x88e4) {return 0;}
    if hcount {
        if !puppy_planes_handle_mesh {puppy_planes_handle_mesh=puppy_colored_mesh();}
        if !render_mesh_upload(puppy_planes_handle_mesh,m_data(handles),hcount,0x88e4) {return 0;}
    }
    let orig=m_buffer();
    puppy_planes_emit_v(orig,0,0,0,0xeaf5fa,255);
    if !render_mesh_upload(puppy_planes_origin_mesh,m_data(orig),1,0x88e4) {return 0;}
    puppy_planes_fill_count=fcount;puppy_planes_line_count=lcount;
    puppy_planes_handle_count=hcount;
    return 1;
}

fn puppy_planes_fit() {
    let h=puppy_planes_half;
    if h<=0 {h=50000000;}
    let has_bounds=0;
    let min_x=0;let min_y=0;let min_z=0;
    let max_x=0;let max_y=0;let max_z=0;
    if puppy_history {
        let part=cad_project_part(cad_project_open(puppy_history+24));
        if part {
            let b=m_take(32);
            let n=pc_first(pc_nodes(part));
            while n {
                if m_eq(j_string(n,"type"),"referencePlane") && puppy_plane_displayed(part,n) {
                    let code=j_string(n,"plane");
                    puppy_planes_effective_bounds(part,n,h,b);
                    let u0=load64(b);let u1=load64(b+8);let v0=load64(b+16);let v1=load64(b+24);
                    let x0=0;let x1=0;let y0=0;let y1=0;let z0=0;let z1=0;
                    if m_eq(code,"XY") {x0=u0;x1=u1;y0=v0;y1=v1;}
                    else if m_eq(code,"XZ") {x0=u0;x1=u1;z0=v0;z1=v1;}
                    else if m_eq(code,"YZ") {y0=u0;y1=u1;z0=v0;z1=v1;}
                    if !has_bounds {
                        min_x=x0;max_x=x1;min_y=y0;max_y=y1;min_z=z0;max_z=z1;has_bounds=1;
                    }else {
                        if x0<min_x {min_x=x0;} if x1>max_x {max_x=x1;}
                        if y0<min_y {min_y=y0;} if y1>max_y {max_y=y1;}
                        if z0<min_z {min_z=z0;} if z1>max_z {max_z=z1;}
                    }
                }
                n=load64(n+24);
            }
        }
    }
    if !has_bounds {min_x=-h;min_y=-h;min_z=-h;max_x=h;max_y=h;max_z=h;}
    puppy_frame_bounds(cg_v(min_x,min_y,min_z),cg_v(max_x,max_y,max_z));
    return 1;
}

fn puppy_planes_draw() {
    if !puppy_planes_available() {return 1;}
    render_gl(puppy_device,"glEnable",0x0be2,0,0,0,0,0);
    render_gl(puppy_device,"glBlendFunc",0x0302,0x0303,0,0,0,0);
    render_gl(puppy_device,"glDepthMask",0,0,0,0,0,0);
    render_gl(puppy_device,"glDisable",0x0b44,0,0,0,0,0);
    let ok=1;
    if puppy_planes_fill_count {
        ok=puppy_draw_wire(puppy_planes_fill_mesh,4,4,0,puppy_planes_fill_count);
    }
    render_gl(puppy_device,"glDepthMask",1,0,0,0,0,0);
    if ok && puppy_planes_line_count {
        render_gl(puppy_device,"glDepthFunc",0x0203,0,0,0,0,0);
        ok=puppy_draw_wire(puppy_planes_line_mesh,2,1,0,puppy_planes_line_count);
        render_gl(puppy_device,"glDepthFunc",0x0201,0,0,0,0,0);
    }
    if ok && puppy_planes_fill_count && (puppy_planes_origin_mesh || puppy_planes_handle_count) {
        render_gl(puppy_device,"glEnable",0x8642,0,0,0,0,0);
        if puppy_planes_origin_mesh {ok=puppy_draw_wire(puppy_planes_origin_mesh,5,0,0,1);}
        if ok && puppy_planes_handle_count {ok=puppy_draw_wire(puppy_planes_handle_mesh,6,0,0,puppy_planes_handle_count);}
        render_gl(puppy_device,"glDisable",0x8642,0,0,0,0,0);
    }
    render_gl(puppy_device,"glDisable",0x0be2,0,0,0,0,0);
    return ok;
}

fn puppy_planes_pick_ray(project,x,y) {
    let part=cad_project_part(project);if !part {return 0;}
    let ray=puppy_ray(x,y);if !ray {return 0;}
    let orig=load64(ray);let dir=load64(ray+8);
    let h=puppy_planes_half;if h<=0 {h=50000000;}
    let u_p=m_take(8);let v_p=m_take(8);let t_p=m_take(8);let b=m_take(32);
    let best_code=0;let best_t=0;
    let n=pc_first(pc_nodes(part));
    while n {
        if m_eq(j_string(n,"type"),"referencePlane") && puppy_plane_displayed(part,n) {
            let code=j_string(n,"plane");
            let cnum=puppy_planes_code_num(code);
            if cnum && render_ray_plane_hit(orig,dir,3-cnum,0,0,u_p,v_p,t_p) {
                let t=load64(t_p);
                if !best_code || f64_lt(t,best_t) {
                    let c1=load64(u_p);let c2=load64(v_p);
                    puppy_planes_effective_bounds(part,n,h,b);
                    if c1>=load64(b) && c1<=load64(b+8) && c2>=load64(b+16) && c2<=load64(b+24) {
                        best_code=code;best_t=t;
                    }
                }
            }
        }
        n=load64(n+24);
    }
    return best_code;
}

fn puppy_planes_close() {
    render_mesh_close(puppy_planes_fill_mesh);
    render_mesh_close(puppy_planes_line_mesh);
    render_mesh_close(puppy_planes_handle_mesh);
    render_mesh_close(puppy_planes_origin_mesh);
    puppy_planes_fill_mesh=0;puppy_planes_line_mesh=0;
    puppy_planes_handle_mesh=0;puppy_planes_origin_mesh=0;
    puppy_planes_fill_count=0;puppy_planes_line_count=0;
    puppy_planes_handle_count=0;
    puppy_planes_hover_3d=0;puppy_planes_hover_tree=0;puppy_planes_hover_handle=-1;
    puppy_planes_drag_active=0;puppy_planes_drag_code=0;puppy_planes_drag_corner=-1;
    puppy_planes_cache_vis=0;puppy_planes_cache_sel=0;
    if puppy_planes_cache_bounds>0 {syscall(11,puppy_planes_cache_bounds,96,0,0,0,0);puppy_planes_cache_bounds=0;}
    return 1;
}
