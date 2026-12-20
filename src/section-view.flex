// Interactive Multi-Plane 3D Section View (up to 4 simultaneous cuts):
// GPU shader clipping, mutually trimmed hatched per-part caps, crisp dark cut outlines,
// red overlap/interference regions, per-plane 3D drag arrow gizmos, and floating Section bar.

global PUPPY_SEC3D_MAX=4;
global PUPPY_SEC3D_SLOT_BYTES=320;
global puppy_sec3d_slots=0;
global puppy_sec3d_active=0;
global puppy_sec3d_sel=0;
global puppy_sec3d_bar_tex=0;
global puppy_sec3d_bar_dirty=0;
global puppy_sec3d_bar_w=0;
global puppy_sec3d_bar_h=0;
global puppy_sec3d_drag_mode=0;
global puppy_sec3d_drag_slot=0;
global puppy_sec3d_hover_slot=-1;
global puppy_sec3d_drag_t0=0;
global puppy_sec3d_drag_off0=0;

fn puppy_sec3d_ensure_slots() {
    if !puppy_sec3d_slots {
        let bytes=PUPPY_SEC3D_MAX*PUPPY_SEC3D_SLOT_BYTES;
        puppy_sec3d_slots=alloc(bytes);
        if puppy_sec3d_slots>0 {gui__zero(puppy_sec3d_slots,bytes);}
    }
    return puppy_sec3d_slots;
}

fn puppy_sec3d_slot(idx) {
    if !puppy_sec3d_slots || idx<0 || idx>=PUPPY_SEC3D_MAX {return 0;}
    return puppy_sec3d_slots+idx*PUPPY_SEC3D_SLOT_BYTES;
}

fn puppy_sec3d_slot_color(idx) {
    if idx==0 {return 0x5ec2c6;}
    if idx==1 {return 0xe5a94c;}
    if idx==2 {return 0x8da2fb;}
    return 0xf07a8a;
}

fn puppy_sec3d_recount() {
    let cnt=0;let first=-1;let i=0;
    while i<PUPPY_SEC3D_MAX {
        let s=puppy_sec3d_slot(i);
        if s && load64(s) {
            cnt=cnt+1;
            if first<0 {first=i;}
        }
        i=i+1;
    }
    puppy_sec3d_active=cnt;
    if cnt>0 {
        let cur=puppy_sec3d_slot(puppy_sec3d_sel);
        if !cur || !load64(cur) {puppy_sec3d_sel=first;}
    }else {
        puppy_sec3d_sel=0;
    }
    return cnt;
}

fn puppy_sec3d_mark_dirty() {
    if !puppy_sec3d_active {return 0;}
    let i=0;
    while i<PUPPY_SEC3D_MAX {
        let s=puppy_sec3d_slot(i);
        if s && load64(s) {store64(s+128,1);}
        i=i+1;
    }
    return 1;
}

fn puppy_sec3d_fabs(x) {
    if f64_lt(x,f64_from_i64(0)) {return f64_sub(f64_from_i64(0),x);}
    return x;
}

fn puppy_sec3d_dot_f(ax,ay,az,bx,by,bz) {
    return f64_add(f64_mul(ax,bx),f64_add(f64_mul(ay,by),f64_mul(az,bz)));
}

fn puppy_sec3d_build_basis_slot(s) {
    let nx=f64_div(f64_from_i64(load64(s+32)),f64_from_i64(1000000));
    let ny=f64_div(f64_from_i64(load64(s+40)),f64_from_i64(1000000));
    let nz=f64_div(f64_from_i64(load64(s+48)),f64_from_i64(1000000));
    let rx=f64_from_i64(0);let ry=f64_from_i64(0);let rz=f64_from_i64(1);
    if f64_gt(puppy_sec3d_fabs(nz),f64_div(f64_from_i64(9),f64_from_i64(10))) {
        rx=f64_from_i64(1);ry=f64_from_i64(0);rz=f64_from_i64(0);
    }
    let ux=f64_sub(f64_mul(ry,nz),f64_mul(rz,ny));
    let uy=f64_sub(f64_mul(rz,nx),f64_mul(rx,nz));
    let uz=f64_sub(f64_mul(rx,ny),f64_mul(ry,nx));
    let ulen=f64_sqrt(puppy_sec3d_dot_f(ux,uy,uz,ux,uy,uz));
    if f64_gt(ulen,f64_div(f64_from_i64(1),f64_from_i64(1000000))) {
        ux=f64_div(ux,ulen);uy=f64_div(uy,ulen);uz=f64_div(uz,ulen);
    }
    let vx=f64_sub(f64_mul(ny,uz),f64_mul(nz,uy));
    let vy=f64_sub(f64_mul(nz,ux),f64_mul(nx,uz));
    let vz=f64_sub(f64_mul(nx,uy),f64_mul(ny,ux));
    let vlen=f64_sqrt(puppy_sec3d_dot_f(vx,vy,vz,vx,vy,vz));
    if f64_gt(vlen,f64_div(f64_from_i64(1),f64_from_i64(1000000))) {
        vx=f64_div(vx,vlen);vy=f64_div(vy,vlen);vz=f64_div(vz,vlen);
    }
    let mil=f64_from_i64(1000000);
    store64(s+56,f64_to_i64_round(f64_mul(ux,mil)));
    store64(s+64,f64_to_i64_round(f64_mul(uy,mil)));
    store64(s+72,f64_to_i64_round(f64_mul(uz,mil)));
    store64(s+80,f64_to_i64_round(f64_mul(vx,mil)));
    store64(s+88,f64_to_i64_round(f64_mul(vy,mil)));
    store64(s+96,f64_to_i64_round(f64_mul(vz,mil)));
    return 1;
}

fn puppy_sec3d_compute_range_slot(s) {
    let mn=0;let mx=0;let has=0;
    let nx=f64_div(f64_from_i64(load64(s+32)),f64_from_i64(1000000));
    let ny=f64_div(f64_from_i64(load64(s+40)),f64_from_i64(1000000));
    let nz=f64_div(f64_from_i64(load64(s+48)),f64_from_i64(1000000));
    let ox=f64_from_i64(load64(s+8));
    let oy=f64_from_i64(load64(s+16));
    let oz=f64_from_i64(load64(s+24));
    let box_ptr=0;let box_cnt=0;
    if puppy_hover_part_boxes && puppy_hover_part_count>0 {
        box_ptr=puppy_hover_part_boxes;box_cnt=puppy_hover_part_count;
    }else if puppy_mesh_bounds {
        box_ptr=puppy_mesh_bounds;box_cnt=1;
    }
    let bi=0;
    while bi<box_cnt {
        let bx=box_ptr+bi*64;
        if box_cnt==1 && box_ptr==puppy_mesh_bounds {bx=puppy_mesh_bounds;}
        let ci=0;
        while ci<8 {
            let x=load64(bx);if ci&1 {x=load64(bx+24);}
            let y=load64(bx+8);if ci&2 {y=load64(bx+32);}
            let z=load64(bx+16);if ci&4 {z=load64(bx+40);}
            let d=f64_to_i64_round(puppy_sec3d_dot_f(f64_sub(f64_from_i64(x),ox),f64_sub(f64_from_i64(y),oy),f64_sub(f64_from_i64(z),oz),nx,ny,nz));
            if !has {mn=d;mx=d;has=1;}
            else {if d<mn {mn=d;}if d>mx {mx=d;}}
            ci=ci+1;
        }
        bi=bi+1;
    }
    if !has || mx-mn<2000000 {mn=-50000000;mx=50000000;}
    store64(s+112,mn);store64(s+120,mx);
    return 1;
}

fn puppy_sec3d_init_slot(idx,px,py,pz,nx_in,ny_in,nz_in,offset_nm,auto_nudge) {
    if !puppy_sec3d_ensure_slots() {return 0;}
    let s=puppy_sec3d_slot(idx);if !s {return 0;}
    let fnx=f64_from_i64(nx_in);let fny=f64_from_i64(ny_in);let fnz=f64_from_i64(nz_in);
    let len=f64_sqrt(puppy_sec3d_dot_f(fnx,fny,fnz,fnx,fny,fnz));
    if !f64_gt(len,f64_div(f64_from_i64(1),f64_from_i64(1000))) {
        store64(s+32,0);store64(s+40,0);store64(s+48,1000000);
    }else {
        let mil=f64_from_i64(1000000);
        store64(s+32,f64_to_i64_round(f64_mul(f64_div(fnx,len),mil)));
        store64(s+40,f64_to_i64_round(f64_mul(f64_div(fny,len),mil)));
        store64(s+48,f64_to_i64_round(f64_mul(f64_div(fnz,len),mil)));
    }
    store64(s+8,px);store64(s+16,py);store64(s+24,pz);
    puppy_sec3d_build_basis_slot(s);
    puppy_sec3d_compute_range_slot(s);
    let mn=load64(s+112);let mx=load64(s+120);
    let off=offset_nm;
    if auto_nudge {
        let span=mx-mn;
        if mn< -1000000 && mx>1000000 {
            off=0;
        }else if mx<=1000000 {
            let nudge=span/6;if nudge>5000000 {nudge=5000000;}if nudge<1000000 {nudge=1000000;}
            off=-nudge;
        }else {
            let nudge=span/6;if nudge>5000000 {nudge=5000000;}if nudge<1000000 {nudge=1000000;}
            off=nudge;
        }
    }
    store64(s,1);
    store64(s+104,puppy_limit(off,mn,mx));
    store64(s+128,1);
    store64(s+144,0);store64(s+160,0);store64(s+176,0);store64(s+192,0);
    store64(s+248,0);store64(s+256,0);
    puppy_sec3d_sel=idx;
    puppy_sec3d_recount();
    puppy_sec3d_bar_dirty=1;
    puppy_sec3d_drag_mode=0;
    puppy_sec3d_hover_slot=-1;
    return 1;
}

fn puppy_sec3d_clear() {
    let was=puppy_sec3d_active;
    if puppy_sec3d_drag_mode && puppy_device && load64(puppy_device) {
        gui_pointer_capture(load64(puppy_device),0);
    }
    let i=0;
    while i<PUPPY_SEC3D_MAX {
        let s=puppy_sec3d_slot(i);
        if s {
            store64(s,0);store64(s+128,0);
            store64(s+144,0);store64(s+160,0);store64(s+176,0);store64(s+192,0);
            store64(s+248,0);store64(s+256,0);
        }
        i=i+1;
    }
    puppy_sec3d_active=0;
    puppy_sec3d_sel=0;
    puppy_sec3d_drag_mode=0;
    puppy_sec3d_hover_slot=-1;
    return was;
}

fn puppy_sec3d_begin_plane(px,py,pz,nx_in,ny_in,nz_in,offset_nm,auto_nudge) {
    puppy_sec3d_clear();
    return puppy_sec3d_init_slot(0,px,py,pz,nx_in,ny_in,nz_in,offset_nm,auto_nudge);
}

fn puppy_sec3d_begin_face(px,py,pz,nx,ny,nz) {
    return puppy_sec3d_begin_plane(px,py,pz,nx,ny,nz,0,1);
}

fn puppy_sec3d_add_plane(px,py,pz,nx_in,ny_in,nz_in,offset_nm,auto_nudge) {
    if !puppy_sec3d_ensure_slots() {return 0;}
    let target=-1;let i=0;
    while i<PUPPY_SEC3D_MAX && target<0 {
        let s=puppy_sec3d_slot(i);
        if !load64(s) {target=i;}
        i=i+1;
    }
    if target<0 {target=puppy_limit(puppy_sec3d_sel,0,PUPPY_SEC3D_MAX-1);}
    return puppy_sec3d_init_slot(target,px,py,pz,nx_in,ny_in,nz_in,offset_nm,auto_nudge);
}

fn puppy_sec3d_add_face(px,py,pz,nx,ny,nz) {
    return puppy_sec3d_add_plane(px,py,pz,nx,ny,nz,0,1);
}

fn puppy_sec3d_remove_slot(idx) {
    let s=puppy_sec3d_slot(idx);
    if !s || !load64(s) {return 0;}
    store64(s,0);store64(s+128,0);
    store64(s+144,0);store64(s+160,0);store64(s+176,0);store64(s+192,0);
    puppy_sec3d_drag_mode=0;puppy_sec3d_hover_slot=-1;
    puppy_sec3d_recount();
    puppy_sec3d_bar_dirty=1;
    return 1;
}

fn puppy_sec3d_select_slot(idx) {
    let s=puppy_sec3d_slot(idx);
    if !s || !load64(s) {return 0;}
    if puppy_sec3d_sel!=idx {
        puppy_sec3d_sel=idx;
        puppy_sec3d_bar_dirty=1;
        puppy_sec3d_mark_dirty();
    }
    return 1;
}

fn puppy_sec3d_flip_slot(idx) {
    let s=puppy_sec3d_slot(idx);
    if !s || !load64(s) {return 0;}
    store64(s+32,-load64(s+32));
    store64(s+40,-load64(s+40));
    store64(s+48,-load64(s+48));
    let old_min=load64(s+112);let old_max=load64(s+120);
    let mn=-old_max;let mx=-old_min;
    store64(s+112,mn);store64(s+120,mx);
    store64(s+104,puppy_limit(-load64(s+104),mn,mx));
    puppy_sec3d_build_basis_slot(s);
    store64(s+128,1);
    puppy_sec3d_bar_dirty=1;
    return 1;
}

fn puppy_sec3d_flip() {
    return puppy_sec3d_flip_slot(puppy_sec3d_sel);
}

fn puppy_sec3d_set_slot_offset(idx,off_nm) {
    let s=puppy_sec3d_slot(idx);
    if !s || !load64(s) {return 0;}
    let clamped=puppy_limit(off_nm,load64(s+112),load64(s+120));
    if clamped!=load64(s+104) || load64(s+128) {
        store64(s+104,clamped);
        store64(s+128,1);
        if idx==puppy_sec3d_sel {puppy_sec3d_bar_dirty=1;}
    }
    return 1;
}

fn puppy_sec3d_set_offset(off_nm) {
    return puppy_sec3d_set_slot_offset(puppy_sec3d_sel,off_nm);
}

fn puppy_sec3d_close() {
    puppy_sec3d_clear();
    let i=0;
    while i<PUPPY_SEC3D_MAX {
        let s=puppy_sec3d_slot(i);
        if s {
            render_mesh_close(load64(s+136));store64(s+136,0);
            render_mesh_close(load64(s+152));store64(s+152,0);
            render_mesh_close(load64(s+168));store64(s+168,0);
            render_mesh_close(load64(s+184));store64(s+184,0);
        }
        i=i+1;
    }
    if puppy_sec3d_slots {syscall(11,puppy_sec3d_slots,PUPPY_SEC3D_MAX*PUPPY_SEC3D_SLOT_BYTES,0,0,0,0);puppy_sec3d_slots=0;}
    if puppy_sec3d_bar_tex {render_texture_close(puppy_device,puppy_sec3d_bar_tex);puppy_sec3d_bar_tex=0;}
    return 0;
}

fn puppy_sec3d_slot_dist_nm(s) {
    let dot_p=f64_add(f64_mul(f64_from_i64(load64(s+8)),f64_from_i64(load64(s+32))),
              f64_add(f64_mul(f64_from_i64(load64(s+16)),f64_from_i64(load64(s+40))),
                      f64_mul(f64_from_i64(load64(s+24)),f64_from_i64(load64(s+48)))));
    return f64_to_i64_round(f64_add(f64_div(dot_p,f64_from_i64(1000000)),f64_from_i64(load64(s+104))));
}

fn puppy_sec3d_point_clipped(px,py,pz) {
    if !puppy_sec3d_active {return 0;}
    let mil=f64_from_i64(1000000);
    let i=0;
    while i<PUPPY_SEC3D_MAX {
        let s=puppy_sec3d_slot(i);
        if s && load64(s) {
            let nx=f64_div(f64_from_i64(load64(s+32)),mil);
            let ny=f64_div(f64_from_i64(load64(s+40)),mil);
            let nz=f64_div(f64_from_i64(load64(s+48)),mil);
            let off_f=f64_from_i64(load64(s+104));
            let cx=f64_add(f64_from_i64(load64(s+8)),f64_mul(nx,off_f));
            let cy=f64_add(f64_from_i64(load64(s+16)),f64_mul(ny,off_f));
            let cz=f64_add(f64_from_i64(load64(s+24)),f64_mul(nz,off_f));
            let d=puppy_sec3d_dot_f(f64_sub(f64_from_i64(px),cx),f64_sub(f64_from_i64(py),cy),f64_sub(f64_from_i64(pz),cz),nx,ny,nz);
            if f64_gt(d,f64_from_i64(1000)) {return 1;}
        }
        i=i+1;
    }
    return 0;
}

fn puppy_sec3d_apply_clip_except(skip_idx) {
    if !puppy_material {return 0;}
    let i=0;
    while i<PUPPY_SEC3D_MAX {
        let s=puppy_sec3d_slot(i);
        if i!=skip_idx && s && load64(s) {
            render_studio_set_clip_slot(puppy_material,i,1,load64(s+32),load64(s+40),load64(s+48),puppy_sec3d_slot_dist_nm(s));
        }else {
            render_studio_set_clip_slot(puppy_material,i,0,0,0,0,0);
        }
        i=i+1;
    }
    return render_studio_flush(puppy_material);
}

fn puppy_sec3d_apply_clip(enabled) {
    if !puppy_material {return 0;}
    if !enabled || !puppy_sec3d_active {
        render_studio_set_clip(puppy_material,0,0,0,0,0);
        return render_studio_flush(puppy_material);
    }
    return puppy_sec3d_apply_clip_except(-1);
}

fn puppy_sec3d_push_shaded_pt(buf,wx_f,wy_f,wz_f,rgb,nx_f,ny_f,nz_f) {
    let p=m_take(28);
    let wx_um=f64_to_i64_round(f64_div(wx_f,f64_from_i64(1000)));
    let wy_um=f64_to_i64_round(f64_div(wy_f,f64_from_i64(1000)));
    let wz_um=f64_to_i64_round(f64_div(wz_f,f64_from_i64(1000)));
    render_float(p,wx_um,1000000);
    render_float(p+4,wy_um,1000000);
    render_float(p+8,wz_um,1000000);
    store8(p+12,rgb>>16);store8(p+13,rgb>>8);store8(p+14,rgb);store8(p+15,255);
    render_float(p+16,f64_to_i64_round(f64_mul(nx_f,f64_from_i64(1000))),1000);
    render_float(p+20,f64_to_i64_round(f64_mul(ny_f,f64_from_i64(1000))),1000);
    render_float(p+24,f64_to_i64_round(f64_mul(nz_f,f64_from_i64(1000))),1000);
    return m_append(buf,p,28);
}

fn puppy_sec3d_push_color_pt(buf,wx_nm,wy_nm,wz_nm,rgb,alpha) {
    let p=m_take(16);
    render_float(p,wx_nm/1000,1000000);
    render_float(p+4,wy_nm/1000,1000000);
    render_float(p+8,wz_nm/1000,1000000);
    store8(p+12,rgb>>16);store8(p+13,rgb>>8);store8(p+14,rgb);store8(p+15,alpha);
    return m_append(buf,p,16);
}

fn puppy_sec3d_uv_to_world(u_f,v_f,cx_f,cy_f,cz_f,ux_f,uy_f,uz_f,vx_f,vy_f,vz_f,out_xyz) {
    store64(out_xyz,f64_add(cx_f,f64_add(f64_mul(u_f,ux_f),f64_mul(v_f,vx_f))));
    store64(out_xyz+8,f64_add(cy_f,f64_add(f64_mul(u_f,uy_f),f64_mul(v_f,vy_f))));
    store64(out_xyz+16,f64_add(cz_f,f64_add(f64_mul(u_f,uz_f),f64_mul(v_f,vz_f))));
    return 1;
}

fn puppy_sec3d_poly_area(pts) {
    let n=cg_count(pts);if n<3 {return f64_from_i64(0);}
    let sum=f64_from_i64(0);
    let i=0;
    while i<n {
        let a=cg_at(pts,i);let b=cg_at(pts,(i+1)%n);
        let ax=load64(a);let ay=load64(a+8);
        let bx=load64(b);let by=load64(b+8);
        sum=f64_add(sum,f64_sub(f64_mul(ax,by),f64_mul(bx,ay)));
        i=i+1;
    }
    return f64_div(sum,f64_from_i64(2));
}

fn puppy_sec3d_pt_in_poly(qx,qy,pts) {
    let n=cg_count(pts);if n<3 {return 0;}
    let inside=0;
    let i=0;
    while i<n {
        let a=cg_at(pts,i);let b=cg_at(pts,(i+1)%n);
        let ax=load64(a);let ay=load64(a+8);
        let bx=load64(b);let by=load64(b+8);
        let cond1=f64_gt(ay,qy);let cond2=f64_gt(by,qy);
        if cond1!=cond2 {
            let xint=f64_add(ax,f64_div(f64_mul(f64_sub(bx,ax),f64_sub(qy,ay)),f64_sub(by,ay)));
            if f64_lt(qx,xint) {inside=!inside;}
        }
        i=i+1;
    }
    return inside;
}

fn puppy_sec3d_cross2(ax,ay,bx,by,cx,cy) {
    return f64_sub(f64_mul(f64_sub(bx,ax),f64_sub(cy,ay)),f64_mul(f64_sub(by,ay),f64_sub(cx,ax)));
}

fn puppy_sec3d_pt_in_tri(px,py,ax,ay,bx,by,cx,cy) {
    let eps=f64_from_i64(-100);
    let c1=puppy_sec3d_cross2(ax,ay,bx,by,px,py);
    let c2=puppy_sec3d_cross2(bx,by,cx,cy,px,py);
    let c3=puppy_sec3d_cross2(cx,cy,ax,ay,px,py);
    return !f64_lt(c1,eps) && !f64_lt(c2,eps) && !f64_lt(c3,eps);
}

fn puppy_sec3d_segs_cross(ax,ay,bx,by,cx,cy,dx,dy) {
    let c1=puppy_sec3d_cross2(ax,ay,bx,by,cx,cy);
    let c2=puppy_sec3d_cross2(ax,ay,bx,by,dx,dy);
    let c3=puppy_sec3d_cross2(cx,cy,dx,dy,ax,ay);
    let c4=puppy_sec3d_cross2(cx,cy,dx,dy,bx,by);
    let z=f64_from_i64(0);
    return f64_lt(f64_mul(c1,c2),z) && f64_lt(f64_mul(c3,c4),z);
}

fn puppy_sec3d_bridge_hole(outer,hole) {
    let on=cg_count(outer);let hn=cg_count(hole);
    if on<3 || hn<3 {return outer;}
    let hi=0;let best_hx=load64(cg_at(hole,0));
    let i=1;
    while i<hn {
        let hx=load64(cg_at(hole,i));
        if f64_gt(hx,best_hx) {best_hx=hx;hi=i;}
        i=i+1;
    }
    let hp=cg_at(hole,hi);
    let hx=load64(hp);let hy=load64(hp+8);
    let oi_best=-1;let best_d2=f64_from_i64(0);
    let pass=0;
    while pass<2 && oi_best<0 {
        i=0;
        while i<on {
            let op=cg_at(outer,i);
            let ox=load64(op);let oy=load64(op+8);
            if pass==1 || !f64_lt(ox,hx) {
                let clear=1;let k=0;
                while k<on && clear {
                    let k2=(k+1)%on;
                    if k!=i && k2!=i {
                        let p1=cg_at(outer,k);let p2=cg_at(outer,k2);
                        if puppy_sec3d_segs_cross(hx,hy,ox,oy,load64(p1),load64(p1+8),load64(p2),load64(p2+8)) {clear=0;}
                    }
                    k=k+1;
                }
                if clear {
                    let dx=f64_sub(ox,hx);let dy=f64_sub(oy,hy);
                    let d2=f64_add(f64_mul(dx,dx),f64_mul(dy,dy));
                    if oi_best<0 || f64_lt(d2,best_d2) {best_d2=d2;oi_best=i;}
                }
            }
            i=i+1;
        }
        pass=pass+1;
    }
    if oi_best<0 {oi_best=0;}
    let merged=cg_array();
    i=0;
    while i<=oi_best {cg_push(merged,cg_at(outer,i));i=i+1;}
    let j=0;
    while j<=hn {
        let idx=(hi+j)%hn;
        cg_push(merged,cg_at(hole,idx));
        j=j+1;
    }
    cg_push(merged,cg_at(outer,oi_best));
    i=oi_best+1;
    while i<on {cg_push(merged,cg_at(outer,i));i=i+1;}
    return merged;
}

fn puppy_sec3d_ear_clip(pts,out_tris) {
    let n=cg_count(pts);
    if n<3 {return 0;}
    if n==3 {
        let t=m_take(48);
        let p0=cg_at(pts,0);let p1=cg_at(pts,1);let p2=cg_at(pts,2);
        store64(t,load64(p0));store64(t+8,load64(p0+8));
        store64(t+16,load64(p1));store64(t+24,load64(p1+8));
        store64(t+32,load64(p2));store64(t+40,load64(p2+8));
        cg_push(out_tris,t);
        return 1;
    }
    let idx=m_take(n*8);
    let i=0;while i<n {store64(idx+i*8,i);i=i+1;}
    let rem=n;let guard=0;let max_guard=n*n+32;
    let pos=0;let z=f64_from_i64(0);let eq_tol=f64_from_i64(1000);
    while rem>=3 && guard<max_guard {
        if rem==3 {
            let p0=cg_at(pts,load64(idx));
            let p1=cg_at(pts,load64(idx+8));
            let p2=cg_at(pts,load64(idx+16));
            let t=m_take(48);
            store64(t,load64(p0));store64(t+8,load64(p0+8));
            store64(t+16,load64(p1));store64(t+24,load64(p1+8));
            store64(t+32,load64(p2));store64(t+40,load64(p2+8));
            cg_push(out_tris,t);
            rem=0;
        }else {
            let i0=(pos+rem-1)%rem;let i1=pos%rem;let i2=(pos+1)%rem;
            let p0=cg_at(pts,load64(idx+i0*8));
            let p1=cg_at(pts,load64(idx+i1*8));
            let p2=cg_at(pts,load64(idx+i2*8));
            let ax=load64(p0);let ay=load64(p0+8);
            let bx=load64(p1);let by=load64(p1+8);
            let cx=load64(p2);let cy=load64(p2+8);
            let cr=puppy_sec3d_cross2(ax,ay,bx,by,cx,cy);
            let is_ear=f64_gt(cr,z);
            if is_ear {
                let k=0;
                while k<rem && is_ear {
                    if k!=i0 && k!=i1 && k!=i2 {
                        let pk=cg_at(pts,load64(idx+k*8));
                        let kx=load64(pk);let ky=load64(pk+8);
                        let same0=!f64_gt(puppy_sec3d_fabs(f64_sub(kx,ax)),eq_tol) && !f64_gt(puppy_sec3d_fabs(f64_sub(ky,ay)),eq_tol);
                        let same1=!f64_gt(puppy_sec3d_fabs(f64_sub(kx,bx)),eq_tol) && !f64_gt(puppy_sec3d_fabs(f64_sub(ky,by)),eq_tol);
                        let same2=!f64_gt(puppy_sec3d_fabs(f64_sub(kx,cx)),eq_tol) && !f64_gt(puppy_sec3d_fabs(f64_sub(ky,cy)),eq_tol);
                        if !same0 && !same1 && !same2 && puppy_sec3d_pt_in_tri(kx,ky,ax,ay,bx,by,cx,cy) {is_ear=0;}
                    }
                    k=k+1;
                }
            }
            if is_ear {
                let t=m_take(48);
                store64(t,ax);store64(t+8,ay);
                store64(t+16,bx);store64(t+24,by);
                store64(t+32,cx);store64(t+40,cy);
                cg_push(out_tris,t);
                let k=i1;while k+1<rem {store64(idx+k*8,load64(idx+(k+1)*8));k=k+1;}
                rem=rem-1;
                if pos>=rem {pos=0;}
            }else {
                pos=(pos+1)%rem;
            }
        }
        guard=guard+1;
    }
    return 1;
}

fn puppy_sec3d_chain_segments(segs) {
    let n=cg_count(segs);
    let loops=cg_array();
    if !n {return loops;}
    let used=m_take(n*8);gui__zero(used,n*8);
    let tol=f64_from_i64(50000);
    let start=0;
    while start<n {
        if !load64(used+start*8) {
            store64(used+start*8,1);
            let s0=cg_at(segs,start);
            let loop=cg_array();
            let p0=m_take(16);store64(p0,load64(s0));store64(p0+8,load64(s0+8));
            let p1=m_take(16);store64(p1,load64(s0+16));store64(p1+8,load64(s0+24));
            cg_push(loop,p0);cg_push(loop,p1);
            let sx=load64(p0);let sy=load64(p0+8);
            let cx=load64(p1);let cy=load64(p1+8);
            let closed=0;let steps=0;
            while !closed && steps<n {
                if !f64_gt(puppy_sec3d_fabs(f64_sub(cx,sx)),tol) && !f64_gt(puppy_sec3d_fabs(f64_sub(cy,sy)),tol) && cg_count(loop)>=3 {
                    closed=1;
                }else {
                    let best=-1;let best_d=f64_mul(tol,f64_from_i64(4));
                    let j=0;
                    while j<n {
                        if !load64(used+j*8) {
                            let sj=cg_at(segs,j);
                            let dx=puppy_sec3d_fabs(f64_sub(load64(sj),cx));
                            let dy=puppy_sec3d_fabs(f64_sub(load64(sj+8),cy));
                            let d=f64_add(dx,dy);
                            if f64_lt(d,best_d) {best_d=d;best=j;}
                        }
                        j=j+1;
                    }
                    if best<0 {steps=n;}
                    else {
                        store64(used+best*8,1);
                        let sb=cg_at(segs,best);
                        cx=load64(sb+16);cy=load64(sb+24);
                        if !f64_gt(puppy_sec3d_fabs(f64_sub(cx,sx)),tol) && !f64_gt(puppy_sec3d_fabs(f64_sub(cy,sy)),tol) {
                            closed=1;
                        }else {
                            let np=m_take(16);store64(np,cx);store64(np+8,cy);
                            cg_push(loop,np);
                        }
                    }
                }
                steps=steps+1;
            }
            if closed && cg_count(loop)>=3 {cg_push(loops,loop);}
        }
        start=start+1;
    }
    return loops;
}

fn puppy_sec3d_triangulate_segments(segs,out_tris) {
    let loops=puppy_sec3d_chain_segments(segs);
    let nl=cg_count(loops);
    if !nl {return 0;}
    let outers=cg_array();let holes=cg_array();
    let i=0;
    while i<nl {
        let lp=cg_at(loops,i);
        let area=puppy_sec3d_poly_area(lp);
        let row=m_take(24);store64(row,lp);store64(row+8,area);store64(row+16,cg_array());
        if f64_gt(area,f64_from_i64(1000)) {cg_push(outers,row);}
        else if f64_lt(area,f64_from_i64(-1000)) {cg_push(holes,row);}
        i=i+1;
    }
    let no=cg_count(outers);let nh=cg_count(holes);
    let hi=0;
    while hi<nh {
        let hrow=cg_at(holes,hi);let hpts=load64(hrow);
        let hp0=cg_at(hpts,0);
        let qx=load64(hp0);let qy=load64(hp0+8);
        let best=-1;let best_area=f64_from_i64(0);
        let oi=0;
        while oi<no {
            let orow=cg_at(outers,oi);
            let oarea=load64(orow+8);
            if (best<0 || f64_lt(oarea,best_area)) && puppy_sec3d_pt_in_poly(qx,qy,load64(orow)) {
                best=oi;best_area=oarea;
            }
            oi=oi+1;
        }
        if best>=0 {cg_push(load64(cg_at(outers,best)+16),hpts);}
        hi=hi+1;
    }
    let oi=0;
    while oi<no {
        let orow=cg_at(outers,oi);
        let poly=load64(orow);
        let oholes=load64(orow+16);
        let kh=0;let nkh=cg_count(oholes);
        while kh<nkh {
            poly=puppy_sec3d_bridge_hole(poly,cg_at(oholes,kh));
            kh=kh+1;
        }
        puppy_sec3d_ear_clip(poly,out_tris);
        oi=oi+1;
    }
    return cg_count(out_tris);
}

fn puppy_sec3d_clip_halfplane_buf(in_buf,n_in,out_buf,ax,ay,bx,by) {
    if n_in<3 {return 0;}
    let z=f64_from_i64(0);
    let n_out=0;let i=0;
    while i<n_in {
        let j=(i+1)%n_in;
        let x1=load64(in_buf+i*16);let y1=load64(in_buf+i*16+8);
        let x2=load64(in_buf+j*16);let y2=load64(in_buf+j*16+8);
        let d1=puppy_sec3d_cross2(ax,ay,bx,by,x1,y1);
        let d2=puppy_sec3d_cross2(ax,ay,bx,by,x2,y2);
        let in1=!f64_lt(d1,z);let in2=!f64_lt(d2,z);
        if in1 && in2 {
            if n_out<10 {store64(out_buf+n_out*16,x2);store64(out_buf+n_out*16+8,y2);n_out=n_out+1;}
        }else if in1 && !in2 {
            let den=f64_sub(d1,d2);
            if f64_gt(puppy_sec3d_fabs(den),f64_from_i64(1)) && n_out<10 {
                let t=f64_div(d1,den);
                store64(out_buf+n_out*16,f64_add(x1,f64_mul(t,f64_sub(x2,x1))));
                store64(out_buf+n_out*16+8,f64_add(y1,f64_mul(t,f64_sub(y2,y1))));
                n_out=n_out+1;
            }
        }else if !in1 && in2 {
            let den=f64_sub(d1,d2);
            if f64_gt(puppy_sec3d_fabs(den),f64_from_i64(1)) && n_out<10 {
                let t=f64_div(d1,den);
                store64(out_buf+n_out*16,f64_add(x1,f64_mul(t,f64_sub(x2,x1))));
                store64(out_buf+n_out*16+8,f64_add(y1,f64_mul(t,f64_sub(y2,y1))));
                n_out=n_out+1;
            }
            if n_out<10 {store64(out_buf+n_out*16,x2);store64(out_buf+n_out*16+8,y2);n_out=n_out+1;}
        }
        i=i+1;
    }
    return n_out;
}

fn puppy_sec3d_tri_overlap(ta,tb,out_tris) {
    let ax0=load64(ta);let ay0=load64(ta+8);
    let ax1=load64(ta+16);let ay1=load64(ta+24);
    let ax2=load64(ta+32);let ay2=load64(ta+40);
    let aminx=ax0;if f64_lt(ax1,aminx) {aminx=ax1;}if f64_lt(ax2,aminx) {aminx=ax2;}
    let amaxx=ax0;if f64_gt(ax1,amaxx) {amaxx=ax1;}if f64_gt(ax2,amaxx) {amaxx=ax2;}
    let aminy=ay0;if f64_lt(ay1,aminy) {aminy=ay1;}if f64_lt(ay2,aminy) {aminy=ay2;}
    let amaxy=ay0;if f64_gt(ay1,amaxy) {amaxy=ay1;}if f64_gt(ay2,amaxy) {amaxy=ay2;}

    let bx0=load64(tb);let by0=load64(tb+8);
    let bx1=load64(tb+16);let by1=load64(tb+24);
    let bx2=load64(tb+32);let by2=load64(tb+40);
    let bminx=bx0;if f64_lt(bx1,bminx) {bminx=bx1;}if f64_lt(bx2,bminx) {bminx=bx2;}
    let bmaxx=bx0;if f64_gt(bx1,bmaxx) {bmaxx=bx1;}if f64_gt(bx2,bmaxx) {bmaxx=bx2;}
    let bminy=by0;if f64_lt(by1,bminy) {bminy=by1;}if f64_lt(by2,bminy) {bminy=by2;}
    let bmaxy=by0;if f64_gt(by1,bmaxy) {bmaxy=by1;}if f64_gt(by2,bmaxy) {bmaxy=by2;}

    if !f64_gt(amaxx,bminx) || !f64_gt(bmaxx,aminx) || !f64_gt(amaxy,bminy) || !f64_gt(bmaxy,aminy) {return 0;}

    let buf_a=m_take(160);let buf_b=m_take(160);
    store64(buf_a,ax0);store64(buf_a+8,ay0);
    store64(buf_a+16,ax1);store64(buf_a+24,ay1);
    store64(buf_a+32,ax2);store64(buf_a+40,ay2);
    let n=puppy_sec3d_clip_halfplane_buf(buf_a,3,buf_b,bx0,by0,bx1,by1);
    if n<3 {return 0;}
    n=puppy_sec3d_clip_halfplane_buf(buf_b,n,buf_a,bx1,by1,bx2,by2);
    if n<3 {return 0;}
    n=puppy_sec3d_clip_halfplane_buf(buf_a,n,buf_b,bx2,by2,bx0,by0);
    if n<3 {return 0;}

    let sum=f64_from_i64(0);let i=0;
    while i<n {
        let j=(i+1)%n;
        let px0=load64(buf_b+i*16);let py0=load64(buf_b+i*16+8);
        let px1=load64(buf_b+j*16);let py1=load64(buf_b+j*16+8);
        sum=f64_add(sum,f64_sub(f64_mul(px0,py1),f64_mul(px1,py0)));
        i=i+1;
    }
    let area=f64_div(sum,f64_from_i64(2));
    if !f64_gt(area,f64_from_i64(10000000000)) {return 0;}
    let p0x=load64(buf_b);let p0y=load64(buf_b+8);
    let k=1;
    while k+1<n {
        let t=m_take(48);
        store64(t,p0x);store64(t+8,p0y);
        store64(t+16,load64(buf_b+k*16));store64(t+24,load64(buf_b+k*16+8));
        store64(t+32,load64(buf_b+(k+1)*16));store64(t+40,load64(buf_b+(k+1)*16+8));
        cg_push(out_tris,t);
        k=k+1;
    }
    return 1;
}

fn puppy_sec3d_rebuild_slot(idx) {
    let s=puppy_sec3d_slot(idx);
    if !s {return 0;}
    store64(s+128,0);
    store64(s+144,0);store64(s+160,0);store64(s+176,0);store64(s+192,0);
    store64(s+248,0);store64(s+256,0);
    if !load64(s) {return 1;}

    let mark=m_mark();cg_begin();
    let mil=f64_from_i64(1000000);
    let nx_i=load64(s+32);let ny_i=load64(s+40);let nz_i=load64(s+48);
    let ux_i=load64(s+56);let uy_i=load64(s+64);let uz_i=load64(s+72);
    let vx_i=load64(s+80);let vy_i=load64(s+88);let vz_i=load64(s+96);
    let nx=f64_div(f64_from_i64(nx_i),mil);let ny=f64_div(f64_from_i64(ny_i),mil);let nz=f64_div(f64_from_i64(nz_i),mil);
    let ux=f64_div(f64_from_i64(ux_i),mil);let uy=f64_div(f64_from_i64(uy_i),mil);let uz=f64_div(f64_from_i64(uz_i),mil);
    let vx=f64_div(f64_from_i64(vx_i),mil);let vy=f64_div(f64_from_i64(vy_i),mil);let vz=f64_div(f64_from_i64(vz_i),mil);
    let off_f=f64_from_i64(load64(s+104));
    let cx=f64_add(f64_from_i64(load64(s+8)),f64_mul(nx,off_f));
    let cy=f64_add(f64_from_i64(load64(s+16)),f64_mul(ny,off_f));
    let cz=f64_add(f64_from_i64(load64(s+24)),f64_mul(nz,off_f));

    let pitch_mm=f64_div(f64_from_i64(puppy_radius_mm()),f64_from_i64(55));
    let pmin=f64_div(f64_from_i64(12),f64_from_i64(10));let pmax=f64_from_i64(40);
    if f64_lt(pitch_mm,pmin) {pitch_mm=pmin;}
    if f64_gt(pitch_mm,pmax) {pitch_mm=pmax;}
    let freq=f64_div(f64_from_i64(1000),pitch_mm);

    let cap_buf=m_buffer();let edge_buf=m_buffer();
    let part_caps=cg_array();
    let u_all_min=0;let u_all_max=0;let v_all_min=0;let v_all_max=0;let uv_init=0;
    let tmp_w=m_take(24);let hits=m_take(72);

    if puppy_hover_verts && puppy_hover_tris && puppy_hover_part_boxes && puppy_hover_part_count>0 {
        let pid=0;let z0=f64_from_i64(0);
        while pid<puppy_hover_part_count {
            let pb=puppy_hover_part_boxes+pid*64;
            let tf=load64(pb+48);let te=load64(pb+56);
            if tf<puppy_hover_vis_first {tf=puppy_hover_vis_first;}
            if te>puppy_hover_vis_end {te=puppy_hover_vis_end;}
            if te>tf {
                let has_neg=0;let has_pos=0;let ci=0;
                while ci<8 && (!has_neg || !has_pos) {
                    let bx=load64(pb);if ci&1 {bx=load64(pb+24);}
                    let by=load64(pb+8);if ci&2 {by=load64(pb+32);}
                    let bz=load64(pb+16);if ci&4 {bz=load64(pb+40);}
                    let sd=puppy_sec3d_dot_f(f64_sub(f64_from_i64(bx),cx),f64_sub(f64_from_i64(by),cy),f64_sub(f64_from_i64(bz),cz),nx,ny,nz);
                    if f64_lt(sd,z0) {has_neg=1;}else {has_pos=1;}
                    ci=ci+1;
                }
                if has_neg && has_pos {
                    let segs=cg_array();
                    let rgb=load64(puppy_hover_tris+tf*72+48)&0xffffffff;
                    let ti=tf;
                    while ti<te {
                        let row=puppy_hover_tris+ti*72;
                        let p0=puppy_hover_verts+load64(row)*24;
                        let p1=puppy_hover_verts+load64(row+8)*24;
                        let p2=puppy_hover_verts+load64(row+16)*24;
                        let d0=puppy_sec3d_dot_f(f64_sub(f64_from_i64(load64(p0)),cx),f64_sub(f64_from_i64(load64(p0+8)),cy),f64_sub(f64_from_i64(load64(p0+16)),cz),nx,ny,nz);
                        let d1=puppy_sec3d_dot_f(f64_sub(f64_from_i64(load64(p1)),cx),f64_sub(f64_from_i64(load64(p1+8)),cy),f64_sub(f64_from_i64(load64(p1+16)),cz),nx,ny,nz);
                        let d2=puppy_sec3d_dot_f(f64_sub(f64_from_i64(load64(p2)),cx),f64_sub(f64_from_i64(load64(p2+8)),cy),f64_sub(f64_from_i64(load64(p2+16)),cz),nx,ny,nz);
                        let hc=0;let e=0;
                        while e<3 {
                            let pa=p0;let da=d0;let pbv=p1;let db=d1;
                            if e==1 {pa=p1;da=d1;pbv=p2;db=d2;}
                            else if e==2 {pa=p2;da=d2;pbv=p0;db=d0;}
                            let sa=!f64_lt(da,z0);let sb=!f64_lt(db,z0);
                            if sa!=sb {
                                let t=f64_div(da,f64_sub(da,db));
                                let hp=hits+hc*24;
                                store64(hp,f64_add(f64_from_i64(load64(pa)),f64_mul(t,f64_from_i64(load64(pbv)-load64(pa)))));
                                store64(hp+8,f64_add(f64_from_i64(load64(pa+8)),f64_mul(t,f64_from_i64(load64(pbv+8)-load64(pa+8)))));
                                store64(hp+16,f64_add(f64_from_i64(load64(pa+16)),f64_mul(t,f64_from_i64(load64(pbv+16)-load64(pa+16)))));
                                hc=hc+1;
                            }
                            e=e+1;
                        }
                        if hc>=2 {
                            let h0=hits;let h1=hits+24;
                            let dxw=f64_sub(load64(h1),load64(h0));
                            let dyw=f64_sub(load64(h1+8),load64(h0+8));
                            let dzw=f64_sub(load64(h1+16),load64(h0+16));
                            let crx=f64_sub(f64_mul(dyw,nz),f64_mul(dzw,ny));
                            let cry=f64_sub(f64_mul(dzw,nx),f64_mul(dxw,nz));
                            let crz=f64_sub(f64_mul(dxw,ny),f64_mul(dyw,nx));
                            if f64_lt(puppy_sec3d_dot_f(crx,cry,crz,f64_from_i64(load64(row+24)),f64_from_i64(load64(row+32)),f64_from_i64(load64(row+40))),z0) {
                                let sw=h0;h0=h1;h1=sw;
                            }
                            let u0=puppy_sec3d_dot_f(f64_sub(load64(h0),cx),f64_sub(load64(h0+8),cy),f64_sub(load64(h0+16),cz),ux,uy,uz);
                            let v0=puppy_sec3d_dot_f(f64_sub(load64(h0),cx),f64_sub(load64(h0+8),cy),f64_sub(load64(h0+16),cz),vx,vy,vz);
                            let u1=puppy_sec3d_dot_f(f64_sub(load64(h1),cx),f64_sub(load64(h1+8),cy),f64_sub(load64(h1+16),cz),ux,uy,uz);
                            let v1=puppy_sec3d_dot_f(f64_sub(load64(h1),cx),f64_sub(load64(h1+8),cy),f64_sub(load64(h1+16),cz),vx,vy,vz);
                            if f64_gt(puppy_sec3d_fabs(f64_sub(u1,u0)),f64_from_i64(1000)) || f64_gt(puppy_sec3d_fabs(f64_sub(v1,v0)),f64_from_i64(1000)) {
                                let sg=m_take(32);
                                store64(sg,u0);store64(sg+8,v0);store64(sg+16,u1);store64(sg+24,v1);
                                cg_push(segs,sg);
                                puppy_sec3d_push_color_pt(edge_buf,f64_to_i64_round(load64(h0)),f64_to_i64_round(load64(h0+8)),f64_to_i64_round(load64(h0+16)),0x101820,255);
                                puppy_sec3d_push_color_pt(edge_buf,f64_to_i64_round(load64(h1)),f64_to_i64_round(load64(h1+8)),f64_to_i64_round(load64(h1+16)),0x101820,255);
                            }
                        }
                        ti=ti+1;
                    }
                    if cg_count(segs)>=3 {
                        let ptris=cg_array();
                        puppy_sec3d_triangulate_segments(segs,ptris);
                        let npt=cg_count(ptris);
                        if npt>0 {
                            store64(s+248,load64(s+248)+1);
                            let ang_deg=45;
                            let modp=(pid+idx)%6;
                            if modp==1 {ang_deg=-45;}
                            else if modp==2 {ang_deg=25;}
                            else if modp==3 {ang_deg=-25;}
                            else if modp==4 {ang_deg=65;}
                            else if modp==5 {ang_deg=-65;}
                            let rad=f64_div(f64_mul(f64_from_i64(ang_deg),f64_from_i64(3141592)),f64_from_i64(180000000));
                            let ca=f64_cos(rad);let sa=f64_sin(rad);
                            let hdir_x=f64_mul(f64_add(f64_mul(ca,ux),f64_mul(sa,vx)),freq);
                            let hdir_y=f64_mul(f64_add(f64_mul(ca,uy),f64_mul(sa,vy)),freq);
                            let hdir_z=f64_mul(f64_add(f64_mul(ca,uz),f64_mul(sa,vz)),freq);

                            let pumin=0;let pvmin=0;let pumax=0;let pvmax=0;let puv_init=0;
                            let ki=0;
                            while ki<npt {
                                let tr=cg_at(ptris,ki);
                                let vi=0;
                                while vi<3 {
                                    let tu=load64(tr+vi*16);let tv=load64(tr+vi*16+8);
                                    let tui=f64_to_i64_round(tu);let tvi=f64_to_i64_round(tv);
                                    if !puv_init {pumin=tui;pumax=tui;pvmin=tvi;pvmax=tvi;puv_init=1;}
                                    else {
                                        if tui<pumin {pumin=tui;}if tui>pumax {pumax=tui;}
                                        if tvi<pvmin {pvmin=tvi;}if tvi>pvmax {pvmax=tvi;}
                                    }
                                    if !uv_init {u_all_min=tui;u_all_max=tui;v_all_min=tvi;v_all_max=tvi;uv_init=1;}
                                    else {
                                        if tui<u_all_min {u_all_min=tui;}if tui>u_all_max {u_all_max=tui;}
                                        if tvi<v_all_min {v_all_min=tvi;}if tvi>v_all_max {v_all_max=tvi;}
                                    }
                                    puppy_sec3d_uv_to_world(tu,tv,cx,cy,cz,ux,uy,uz,vx,vy,vz,tmp_w);
                                    puppy_sec3d_push_shaded_pt(cap_buf,load64(tmp_w),load64(tmp_w+8),load64(tmp_w+16),rgb,hdir_x,hdir_y,hdir_z);
                                    vi=vi+1;
                                }
                                ki=ki+1;
                            }
                            let pc=m_take(40);
                            store64(pc,pumin);store64(pc+8,pvmin);store64(pc+16,pumax);store64(pc+24,pvmax);store64(pc+32,ptris);
                            cg_push(part_caps,pc);
                        }
                    }
                }
            }
            pid=pid+1;
        }
    }

    let ov_buf=m_buffer();
    let npc=cg_count(part_caps);
    let ai=0;
    while ai<npc {
        let pa=cg_at(part_caps,ai);
        let a_tris=load64(pa+32);let na=cg_count(a_tris);
        let bi=ai+1;
        while bi<npc {
            let pb=cg_at(part_caps,bi);
            if load64(pa+16)>load64(pb) && load64(pb+16)>load64(pa)
                && load64(pa+24)>load64(pb+8) && load64(pb+24)>load64(pa+8) {
                let b_tris=load64(pb+32);let nb=cg_count(b_tris);
                if na<=2000 && nb<=2000 {
                    let ov_tris=cg_array();
                    let ia=0;
                    while ia<na && cg_count(ov_tris)<512 {
                        let ta=cg_at(a_tris,ia);
                        let ib=0;
                        while ib<nb && cg_count(ov_tris)<512 {
                            let tb=cg_at(b_tris,ib);
                            puppy_sec3d_tri_overlap(ta,tb,ov_tris);
                            ib=ib+1;
                        }
                        ia=ia+1;
                    }
                    let nov=cg_count(ov_tris);
                    if nov>0 {
                        store64(s+256,load64(s+256)+nov);
                        let ko=0;
                        while ko<nov {
                            let otr=cg_at(ov_tris,ko);
                            let vi=0;
                            while vi<3 {
                                puppy_sec3d_uv_to_world(load64(otr+vi*16),load64(otr+vi*16+8),cx,cy,cz,ux,uy,uz,vx,vy,vz,tmp_w);
                                puppy_sec3d_push_shaded_pt(ov_buf,load64(tmp_w),load64(tmp_w+8),load64(tmp_w+16),0xdc2626,f64_from_i64(0),f64_from_i64(0),f64_from_i64(1));
                                vi=vi+1;
                            }
                            ko=ko+1;
                        }
                    }
                }
            }
            bi=bi+1;
        }
        ai=ai+1;
    }

    let cap_verts=load64(cap_buf+8)/28;
    if cap_verts>0 {
        let cm=load64(s+136);if !cm {cm=puppy_shaded_mesh();store64(s+136,cm);}
        if cm && render_mesh_upload(cm,m_data(cap_buf),cap_verts,0x88e4) {store64(s+144,cap_verts);}
    }
    let ov_verts=load64(ov_buf+8)/28;
    if ov_verts>0 {
        let om=load64(s+152);if !om {om=puppy_shaded_mesh();store64(s+152,om);}
        if om && render_mesh_upload(om,m_data(ov_buf),ov_verts,0x88e4) {store64(s+160,ov_verts);}
    }
    let edge_verts=load64(edge_buf+8)/16;
    if edge_verts>0 {
        let em=load64(s+168);if !em {em=puppy_colored_mesh();store64(s+168,em);}
        if em && render_mesh_upload(em,m_data(edge_buf),edge_verts,0x88e4) {store64(s+176,edge_verts);}
    }

    if !uv_init {
        let half=puppy_radius_mm()*600000;if half<25000000 {half=25000000;}
        u_all_min=-half;u_all_max=half;v_all_min=-half;v_all_max=half;
    }else {
        let pad=puppy_limit(puppy_radius_mm()*180000,8000000,250000000);
        u_all_min=u_all_min-pad;u_all_max=u_all_max+pad;
        v_all_min=v_all_min-pad;v_all_max=v_all_max+pad;
    }
    let gline=m_buffer();
    let cu=(u_all_min+u_all_max)/2;let cv=(v_all_min+v_all_max)/2;
    let cxi=f64_to_i64_round(cx);let cyi=f64_to_i64_round(cy);let czi=f64_to_i64_round(cz);
    let q0x=cxi+u_all_min*ux_i/1000000+v_all_min*vx_i/1000000;
    let q0y=cyi+u_all_min*uy_i/1000000+v_all_min*vy_i/1000000;
    let q0z=czi+u_all_min*uz_i/1000000+v_all_min*vz_i/1000000;
    let q1x=cxi+u_all_max*ux_i/1000000+v_all_min*vx_i/1000000;
    let q1y=cyi+u_all_max*uy_i/1000000+v_all_min*vy_i/1000000;
    let q1z=czi+u_all_max*uz_i/1000000+v_all_min*vz_i/1000000;
    let q2x=cxi+u_all_max*ux_i/1000000+v_all_max*vx_i/1000000;
    let q2y=cyi+u_all_max*uy_i/1000000+v_all_max*vy_i/1000000;
    let q2z=czi+u_all_max*uz_i/1000000+v_all_max*vz_i/1000000;
    let q3x=cxi+u_all_min*ux_i/1000000+v_all_max*vx_i/1000000;
    let q3y=cyi+u_all_min*uy_i/1000000+v_all_min*vy_i/1000000;
    let q3z=czi+u_all_min*uz_i/1000000+v_all_max*vz_i/1000000;

    let bcol=puppy_sec3d_slot_color(idx);
    puppy_sec3d_push_color_pt(gline,q0x,q0y,q0z,bcol,255);puppy_sec3d_push_color_pt(gline,q1x,q1y,q1z,bcol,255);
    puppy_sec3d_push_color_pt(gline,q1x,q1y,q1z,bcol,255);puppy_sec3d_push_color_pt(gline,q2x,q2y,q2z,bcol,255);
    puppy_sec3d_push_color_pt(gline,q2x,q2y,q2z,bcol,255);puppy_sec3d_push_color_pt(gline,q3x,q3y,q3z,bcol,255);
    puppy_sec3d_push_color_pt(gline,q3x,q3y,q3z,bcol,255);puppy_sec3d_push_color_pt(gline,q0x,q0y,q0z,bcol,255);

    let acx=cxi+cu*ux_i/1000000+cv*vx_i/1000000;
    let acy=cyi+cu*uy_i/1000000+cv*vy_i/1000000;
    let acz=czi+cu*uz_i/1000000+cv*vz_i/1000000;
    let alen=puppy_limit(puppy_radius_mm()*260000,12000000,360000000);
    let head=alen/3;
    let ax0=acx-alen*nx_i/1000000;let ay0=acy-alen*ny_i/1000000;let az0=acz-alen*nz_i/1000000;
    let ax1=acx+alen*nx_i/1000000;let ay1=acy+alen*ny_i/1000000;let az1=acz+alen*nz_i/1000000;
    store64(s+200,ax0);store64(s+208,ay0);store64(s+216,az0);
    store64(s+224,ax1);store64(s+232,ay1);store64(s+240,az1);
    let is_hot=(puppy_sec3d_hover_slot==idx) || (puppy_sec3d_drag_mode==1 && puppy_sec3d_drag_slot==idx);
    let acol=0xfbbf24;
    if is_hot {acol=0xf59e0b;}
    else if idx!=puppy_sec3d_sel {acol=bcol;}
    puppy_sec3d_push_color_pt(gline,ax0,ay0,az0,acol,255);puppy_sec3d_push_color_pt(gline,ax1,ay1,az1,acol,255);
    let hx1=ax1-head*nx_i/1000000;let hy1=ay1-head*ny_i/1000000;let hz1=az1-head*nz_i/1000000;
    let hw=head/2;
    puppy_sec3d_push_color_pt(gline,ax1,ay1,az1,acol,255);puppy_sec3d_push_color_pt(gline,hx1+hw*ux_i/1000000,hy1+hw*uy_i/1000000,hz1+hw*uz_i/1000000,acol,255);
    puppy_sec3d_push_color_pt(gline,ax1,ay1,az1,acol,255);puppy_sec3d_push_color_pt(gline,hx1-hw*ux_i/1000000,hy1-hw*uy_i/1000000,hz1-hw*uz_i/1000000,acol,255);
    let hx0=ax0+head*nx_i/1000000;let hy0=ay0+head*ny_i/1000000;let hz0=az0+head*nz_i/1000000;
    puppy_sec3d_push_color_pt(gline,ax0,ay0,az0,acol,255);puppy_sec3d_push_color_pt(gline,hx0+hw*ux_i/1000000,hy0+hw*uy_i/1000000,hz0+hw*uz_i/1000000,acol,255);
    puppy_sec3d_push_color_pt(gline,ax0,ay0,az0,acol,255);puppy_sec3d_push_color_pt(gline,hx0-hw*ux_i/1000000,hy0-hw*uy_i/1000000,hz0-hw*uz_i/1000000,acol,255);

    let glv=load64(gline+8)/16;
    if glv>0 {
        let gm=load64(s+184);if !gm {gm=puppy_colored_mesh();store64(s+184,gm);}
        if gm && render_mesh_upload(gm,m_data(gline),glv,0x88e4) {store64(s+192,glv);}
    }

    m_reset(mark);
    cg_error=0;cg_work=0;
    return 1;
}

fn puppy_sec3d_draw_3d() {
    if !puppy_sec3d_active {return 1;}
    let ok=1;let i=0;
    while i<PUPPY_SEC3D_MAX && ok {
        let s=puppy_sec3d_slot(i);
        if s && load64(s) {
            if load64(s+128) {puppy_sec3d_rebuild_slot(i);}
            // Clip this slot's caps and outlines against all OTHER active planes
            puppy_sec3d_apply_clip_except(i);
            render_cull(puppy_device,0);
            let cap_c=load64(s+144);
            if cap_c>0 {
                ok=render_studio_draw_overlay(puppy_device,puppy_material,load64(s+136),7,4,0,cap_c);
            }
            let ov_c=load64(s+160);
            if ok && ov_c>0 {
                ok=render_studio_draw_overlay(puppy_device,puppy_material,load64(s+152),8,4,0,ov_c);
            }
            render_cull(puppy_device,1);
            let edge_c=load64(s+176);
            if ok && edge_c>0 {
                ok=render_studio_draw_overlay(puppy_device,puppy_material,load64(s+168),9,1,0,edge_c);
            }
        }
        i=i+1;
    }
    puppy_sec3d_apply_clip(0);
    if ok && !puppy_capture_clean {
        i=0;
        while i<PUPPY_SEC3D_MAX && ok {
            let s=puppy_sec3d_slot(i);
            if s && load64(s) {
                let gl_c=load64(s+192);
                if gl_c>0 {
                    ok=render_studio_draw_overlay(puppy_device,puppy_material,load64(s+184),2,1,0,gl_c);
                }
            }
            i=i+1;
        }
    }
    return ok;
}

fn puppy_sec3d_bar_layout(win_w,win_h,out_lay) {
    // out_lay: [bx, by, bw, bh, tab_x, lbl_x, sx, sw, rx] (72 bytes)
    let multi=puppy_sec3d_active>1;
    let bw=puppy_limit(win_w-32,280,448);
    if multi {bw=puppy_limit(win_w-32,360,584);}
    let bh=40;
    let bx=(win_w-bw)/2;
    let by=win_h-bh-14;if by<84 {by=84;}
    let tab_x=10;
    let lbl_x=10;
    let rx=bw-148;
    if multi {
        lbl_x=10+puppy_sec3d_active*24+4;
        rx=bw-184;
    }
    let sx=lbl_x+134;
    let sw=rx-sx-10;if sw<40 {sw=40;}
    store64(out_lay,bx);store64(out_lay+8,by);store64(out_lay+16,bw);store64(out_lay+24,bh);
    store64(out_lay+32,tab_x);store64(out_lay+40,lbl_x);store64(out_lay+48,sx);
    store64(out_lay+56,sw);store64(out_lay+64,rx);
    return 1;
}

fn puppy_sec3d_bar_draw(pw,ph) {
    if !puppy_sec3d_active || puppy_capture_clean {return 1;}
    if !puppy_toolbar_quad || !puppy_toolbar_font {return 1;}
    let s=puppy_sec3d_slot(puppy_sec3d_sel);
    if !s || !load64(s) {return 1;}
    let window=load64(puppy_device);
    let win_w=gui_width(window);let win_h=gui_height(window);
    if win_w<280 || win_h<140 || pw<1 || ph<1 {return 1;}
    if !puppy_sec3d_bar_tex {
        puppy_sec3d_bar_tex=render_rgba_texture(puppy_device);
        if !puppy_sec3d_bar_tex {return 1;}
        puppy_sec3d_bar_dirty=1;
    }
    let lay=m_take(72);
    puppy_sec3d_bar_layout(win_w,win_h,lay);
    let bx=load64(lay);let by=load64(lay+8);let bw=load64(lay+16);let bh=load64(lay+24);
    let tab_x=load64(lay+32);let lbl_x=load64(lay+40);let sx=load64(lay+48);let sw=load64(lay+56);let rx=load64(lay+64);
    if puppy_sec3d_bar_dirty || puppy_sec3d_bar_w!=bw || puppy_sec3d_bar_h!=bh {
        let rgb=puppy_ui_framebuffer(bw*bh*4);
        if !rgb {return 0;}
        puppy_ui_rect(rgb,bw,bh,0,0,bw,bh,72,98,104);
        puppy_ui_rect(rgb,bw,bh,1,1,bw-2,bh-2,24,35,40);
        if puppy_sec3d_active>1 {
            let ti=0;let tx=tab_x;
            while ti<PUPPY_SEC3D_MAX {
                let ts=puppy_sec3d_slot(ti);
                if ts && load64(ts) {
                    let col=puppy_sec3d_slot_color(ti);
                    let cr=(col>>16)&255;let cg=(col>>8)&255;let cb=col&255;
                    if ti==puppy_sec3d_sel {
                        puppy_ui_rect(rgb,bw,bh,tx,7,20,26,cr,cg,cb);
                        puppy_ui_rect(rgb,bw,bh,tx+1,8,18,24,34,54,60);
                    }else {
                        puppy_ui_rect(rgb,bw,bh,tx,7,20,26,42,58,62);
                    }
                    puppy_ui_text(rgb,bw,bh,tx+6,25,m_int(ti+1),tx+18);
                    tx=tx+24;
                }
                ti=ti+1;
            }
        }
        let off_nm=load64(s+104);
        let rounded_off=(off_nm+50000)/100000*100000;
        if off_nm<0 {rounded_off=(off_nm-50000)/100000*100000;}
        let lbl=m_cat("Section ",m_cat(puppy_display_number(rounded_off)," mm"));
        puppy_ui_text(rgb,bw,bh,lbl_x,25,lbl,sx-6);
        puppy_ui_rect(rgb,bw,bh,sx,18,sw,4,56,78,84);
        let mn=load64(s+112);let mx=load64(s+120);
        let span=mx-mn;if span<1 {span=1;}
        let frac=puppy_limit((off_nm-mn)*sw/span,0,sw);
        let scol=puppy_sec3d_slot_color(puppy_sec3d_sel);
        puppy_ui_rect(rgb,bw,bh,sx,18,frac,4,(scol>>16)&255,(scol>>8)&255,scol&255);
        puppy_ui_rect(rgb,bw,bh,sx+frac-4,13,8,14,143,217,184);
        puppy_ui_rect(rgb,bw,bh,rx,7,26,26,45,64,67);puppy_ui_text(rgb,bw,bh,rx+9,25,"-",rx+24);
        puppy_ui_rect(rgb,bw,bh,rx+30,7,26,26,45,64,67);puppy_ui_text(rgb,bw,bh,rx+38,25,"+",rx+54);
        puppy_ui_rect(rgb,bw,bh,rx+60,7,42,26,45,64,67);puppy_ui_text(rgb,bw,bh,rx+68,25,"Flip",rx+100);
        if puppy_sec3d_active>1 {
            puppy_ui_rect(rgb,bw,bh,rx+106,7,32,26,76,52,54);puppy_ui_text(rgb,bw,bh,rx+112,25,"Del",rx+136);
            puppy_ui_rect(rgb,bw,bh,rx+142,7,34,26,96,46,48);puppy_ui_text(rgb,bw,bh,rx+148,25,"Exit",rx+174);
        }else {
            puppy_ui_rect(rgb,bw,bh,rx+106,7,34,26,96,46,48);puppy_ui_text(rgb,bw,bh,rx+112,25,"Exit",rx+138);
        }
        puppy_ui_upload(puppy_sec3d_bar_tex,rgb,bw,bh);
        puppy_sec3d_bar_w=bw;puppy_sec3d_bar_h=bh;puppy_sec3d_bar_dirty=0;
    }
    let x0=bx*pw/win_w;let x1=(bx+bw)*pw/win_w;
    let y0=ph-(by+bh)*ph/win_h;let y1=ph-by*ph/win_h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_sec3d_bar_tex,x0,y0,x1-x0,y1-y0);
}

fn puppy_sec3d_ray_line_t_slot(s,x,y) {
    let ray=puppy_ray(x,y);if !ray || !s {return 0;}
    let ro=load64(ray);let rd=load64(ray+8);
    let mil=f64_from_i64(1000000);
    let ox=f64_from_i64(load64(ro));let oy=f64_from_i64(load64(ro+8));let oz=f64_from_i64(load64(ro+16));
    let dx=f64_div(f64_from_i64(load64(rd)),mil);let dy=f64_div(f64_from_i64(load64(rd+8)),mil);let dz=f64_div(f64_from_i64(load64(rd+16)),mil);
    let dlen=f64_sqrt(puppy_sec3d_dot_f(dx,dy,dz,dx,dy,dz));
    if !f64_gt(dlen,f64_div(f64_from_i64(1),f64_from_i64(1000))) {return 0;}
    dx=f64_div(dx,dlen);dy=f64_div(dy,dlen);dz=f64_div(dz,dlen);
    let nx=f64_div(f64_from_i64(load64(s+32)),mil);
    let ny=f64_div(f64_from_i64(load64(s+40)),mil);
    let nz=f64_div(f64_from_i64(load64(s+48)),mil);
    let wx=f64_sub(f64_from_i64(load64(s+8)),ox);
    let wy=f64_sub(f64_from_i64(load64(s+16)),oy);
    let wz=f64_sub(f64_from_i64(load64(s+24)),oz);
    let b=puppy_sec3d_dot_f(nx,ny,nz,dx,dy,dz);
    let d=puppy_sec3d_dot_f(nx,ny,nz,wx,wy,wz);
    let e=puppy_sec3d_dot_f(dx,dy,dz,wx,wy,wz);
    let denom=f64_sub(f64_from_i64(1),f64_mul(b,b));
    if !f64_gt(denom,f64_div(f64_from_i64(1),f64_from_i64(1000))) {return 0;}
    return f64_to_i64_round(f64_div(f64_sub(f64_mul(b,e),d),denom));
}

fn puppy_sec3d_arrow_hit_any(x,y) {
    if !puppy_sec3d_active {return -1;}
    let window=load64(puppy_device);
    let win_w=gui_width(window);let win_h=gui_height(window);
    if win_w<1 || win_h<1 {return -1;}
    let distance=puppy_distance();
    let eye=puppy_eye(distance);
    let pA=m_take(16);let pB=m_take(16);
    let best=-1;let best_d2=145;let i=0;
    while i<PUPPY_SEC3D_MAX {
        let s=puppy_sec3d_slot(i);
        if s && load64(s) && load64(s+192)>0 {
            if puppy_capture_project_pt(load64(s+200),load64(s+208),load64(s+216),eye,distance,win_w,win_h,pA)
                && puppy_capture_project_pt(load64(s+224),load64(s+232),load64(s+240),eye,distance,win_w,win_h,pB) {
                let ax=load64(pA);let ay=load64(pA+8);
                let bx=load64(pB);let by=load64(pB+8);
                let vx=bx-ax;let vy=by-ay;let l2=vx*vx+vy*vy;
                let wx=x-ax;let wy=y-ay;let d2=wx*wx+wy*wy;
                if l2>4 {
                    let t=puppy_limit((wx*vx+wy*vy)*1000/l2,0,1000);
                    let px=ax+vx*t/1000;let py=ay+vy*t/1000;
                    d2=(x-px)*(x-px)+(y-py)*(y-py);
                }
                if d2<best_d2 {best_d2=d2;best=i;}
            }
        }
        i=i+1;
    }
    return best;
}

fn puppy_sec3d_event(event) {
    if !puppy_sec3d_active {return 0;}
    let s=puppy_sec3d_slot(puppy_sec3d_sel);
    if !s || !load64(s) {return 0;}
    let kind=gui_event_kind(event);
    let window=load64(puppy_device);
    let win_w=gui_width(window);let win_h=gui_height(window);
    let lay=m_take(72);
    puppy_sec3d_bar_layout(win_w,win_h,lay);
    let bx=load64(lay);let by=load64(lay+8);let bw=load64(lay+16);let bh=load64(lay+24);
    let tab_x=load64(lay+32);let sx=load64(lay+48);let sw=load64(lay+56);let rx=load64(lay+64);

    if puppy_sec3d_drag_mode {
        let ds=puppy_sec3d_slot(puppy_sec3d_drag_slot);
        if kind==GUI_MOUSE_MOVE && ds && load64(ds) {
            let x=gui_event_x(event);let y=gui_event_y(event);
            if puppy_sec3d_drag_mode==2 {
                let mn=load64(ds+112);let mx=load64(ds+120);
                let span=mx-mn;if span<1 {span=1;}
                let lx=puppy_limit(x-bx-sx,0,sw);
                puppy_sec3d_set_slot_offset(puppy_sec3d_drag_slot,mn+lx*span/sw);
            }else if puppy_sec3d_drag_mode==1 {
                let t=puppy_sec3d_ray_line_t_slot(ds,x,y);
                puppy_sec3d_set_slot_offset(puppy_sec3d_drag_slot,puppy_sec3d_drag_off0+(t-puppy_sec3d_drag_t0));
            }
            return 1;
        }
        if kind==GUI_MOUSE_UP || kind==GUI_FOCUS || kind==GUI_CLOSE || kind==GUI_QUIT {
            puppy_sec3d_drag_mode=0;
            gui_pointer_capture(window,0);
            if ds {store64(ds+128,1);}
            return 1;
        }
        return kind==GUI_MOUSE_DOWN || kind==GUI_WHEEL;
    }

    if kind==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE {
        puppy_sec3d_clear();
        puppy_title(puppy_project_ro(),"Section view closed");
        return 1;
    }

    if kind==GUI_MOUSE_MOVE {
        let h=puppy_sec3d_arrow_hit_any(gui_event_x(event),gui_event_y(event));
        if h!=puppy_sec3d_hover_slot {
            puppy_sec3d_hover_slot=h;
            puppy_sec3d_mark_dirty();
            return 1;
        }
        return 0;
    }

    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
        let x=gui_event_x(event);let y=gui_event_y(event);
        if x>=bx && x<bx+bw && y>=by && y<by+bh {
            let lx=x-bx;
            if puppy_sec3d_active>1 {
                let ti=0;let tx=tab_x;
                while ti<PUPPY_SEC3D_MAX {
                    let ts=puppy_sec3d_slot(ti);
                    if ts && load64(ts) {
                        if lx>=tx && lx<tx+20 {puppy_sec3d_select_slot(ti);return 1;}
                        tx=tx+24;
                    }
                    ti=ti+1;
                }
            }
            if lx>=sx-6 && lx<=sx+sw+6 {
                puppy_sec3d_drag_mode=2;puppy_sec3d_drag_slot=puppy_sec3d_sel;
                gui_pointer_capture(window,1);
                let mn=load64(s+112);let mx=load64(s+120);
                let span=mx-mn;if span<1 {span=1;}
                let clx=puppy_limit(lx-sx,0,sw);
                puppy_sec3d_set_slot_offset(puppy_sec3d_sel,mn+clx*span/sw);
                return 1;
            }
            let step=1000000;if gui_event_modifiers(event)&3 {step=5000000;}
            if lx>=rx && lx<rx+26 {puppy_sec3d_set_offset(load64(s+104)-step);return 1;}
            if lx>=rx+30 && lx<rx+56 {puppy_sec3d_set_offset(load64(s+104)+step);return 1;}
            if lx>=rx+60 && lx<rx+102 {puppy_sec3d_flip();return 1;}
            if puppy_sec3d_active>1 {
                if lx>=rx+106 && lx<rx+138 {
                    puppy_sec3d_remove_slot(puppy_sec3d_sel);
                    return 1;
                }
                if lx>=rx+142 && lx<rx+176 {
                    puppy_sec3d_clear();
                    puppy_title(puppy_project_ro(),"Section view closed");
                    return 1;
                }
            }else if lx>=rx+106 && lx<rx+140 {
                puppy_sec3d_clear();
                puppy_title(puppy_project_ro(),"Section view closed");
                return 1;
            }
            return 1;
        }
        let h=puppy_sec3d_arrow_hit_any(x,y);
        if h>=0 {
            let hs=puppy_sec3d_slot(h);
            puppy_sec3d_select_slot(h);
            puppy_sec3d_drag_mode=1;puppy_sec3d_drag_slot=h;
            puppy_sec3d_drag_t0=puppy_sec3d_ray_line_t_slot(hs,x,y);
            puppy_sec3d_drag_off0=load64(hs+104);
            gui_pointer_capture(window,1);
            store64(hs+128,1);
            return 1;
        }
    }
    return 0;
}
