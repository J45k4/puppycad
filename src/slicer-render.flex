// The preview has its own camera and mesh buffers. World positions here are
// millimetres. Bind the SDK's orthographic matrix with micrometre extents.
global sl_body_mesh=0;
global sl_support_mesh=0;
global sl_support_ends=0;
global sl_grid_mesh=0;
global sl_path_mesh=0;
global sl_risk_mesh=0;
global sl_mesh_dirty=0;
global sl_shown_layer=0;
global sl_shown_length=0;
global sl_shown_count=0;
global sl_shown_error=0;
global sl_yaw=66000;
global sl_pitch=31000;
global sl_zoom=1000;
global sl_pan_x=0;
global sl_pan_y=0;
global sl_top=0;
global sl_show_risk=1;

fn sl_reset_view() {
    sl_pan_x=0;sl_pan_y=0;sl_zoom=1000;sl_yaw=66000;sl_pitch=31000;
    return 1;
}

fn sl_gpu_close() {
    render_mesh_close(sl_body_mesh);sl_body_mesh=0;
    render_mesh_close(sl_support_mesh);sl_support_mesh=0;
    render_mesh_close(sl_grid_mesh);sl_grid_mesh=0;
    render_mesh_close(sl_path_mesh);sl_path_mesh=0;
    render_mesh_close(sl_risk_mesh);sl_risk_mesh=0;
    if sl_shown_error {puppy_drop(sl_shown_error);sl_shown_error=0;}
    return 1;
}

fn sl_gpu_vertex(p,x,y,z,color) {
    render_float(p,x,1000);render_float(p+4,y,1000);render_float(p+8,z,1000);
    puppy_vertex_color(p,color);return p+16;
}

fn sl_grid_line(p,x,y,u,v,col) {
    p=sl_gpu_vertex(p,x,y,-20,col);return sl_gpu_vertex(p,u,v,-20,col);
}

fn sl_gpu_grid(job) {
    let settings=load64(job+40);
    let dx=j_integer(settings,"bedX")/2;let dy=j_integer(settings,"bedY")/2;
    let data=m_take((8+dx/5000+dy/5000)*32);let p=data;
    let x=-dx;
    while x<=dx {
        let color=0x20343c;if x%50000==0 {color=0x2d4750;}
        p=sl_grid_line(p,x,-dy,x,dy,color);x=x+10000;
    }
    let y=-dy;
    while y<=dy {
        let color=0x20343c;if y%50000==0 {color=0x2d4750;}
        p=sl_grid_line(p,-dx,y,dx,y,color);y=y+10000;
    }
    let col=0x54808b;if !load64(job+80) {col=0xff776a;}
    p=sl_grid_line(p,-dx,-dy,dx,-dy,col);p=sl_grid_line(p,dx,-dy,dx,dy,col);
    p=sl_grid_line(p,dx,dy,-dx,dy,col);p=sl_grid_line(p,-dx,dy,-dx,-dy,col);
    return render_mesh_upload(sl_grid_mesh,data,(p-data)/16,0x88e4);
}

// Cache the same alternating strokes used by the layer view as lightweight
// centre lines. Drawing a prefix shows the history below the active layer
// without hiding the part behind solid walls. For large jobs sample history
// at an odd interval to retain both directions. The active layer stays exact.
fn sl_gpu_supports(job) {
    let plan=load64(job+112);
    if !plan || !load64(plan+48) {return 1;}
    if !sl_support_mesh {sl_support_mesh=puppy_colored_mesh();if !sl_support_mesh {return 0;}}
    let first=load64(plan+16);let last=load64(plan+24);let runs=load64(plan+48);
    let work=(last-first+1)*runs;
    let stride=1+2*(work/16000000);
    // Each run contributes at most one segment on each matching layer.
    let budget=0;let dir=0;
    while dir<2 {
        let run=load64(plan+dir*8);
        while run {
            let count=1+(load64(run+32)-load64(run+24))/(2*stride);
            // A non-rib can only contribute a foot and one of the two
            // alternating roof layers in this direction.
            if !load64(run+40) {count=sl_min(count,2);}
            budget=budget+count;
            run=load64(run+48);
        }
        dir=dir+1;
    }
    let data=puppy_ui_framebuffer(budget*32);if !data {return 0;}
    let dx=load64(job)/2000;let dy=load64(job+8)/2000;
    let p=data;let index=first;
    while index<=last {
        if (index-first)%stride==0 {
            let mark=m_mark();cg_begin();
            let layer=gui__zero(m_take(88),88);store64(layer,cg_array());
            if !sl_support_paths(job,layer,index) {
                // A complex layer can exceed the path budget. Keep the
                // workspace usable so the part or placement can be changed.
                sl_support_ends=0;m_reset(mark);cg_begin();
                return sl_note("Too many support paths for 3D history. Inspect individual layers.");
            }
            let paths=load64(layer);let i=0;let z=sl_layer_mid(job,index)/1000;
            while i<cg_count(paths) {
                let line=cg_at(paths,i);let color=sl_role_color(load64(line+32));
                let alpha=125;if load64(line+32)==5 {alpha=220;}
                if p-data>=budget*32 {return 0;}
                p=sl_gpu_vertex(p,load64(line)-dx,load64(line+8)-dy,z,color);store8(p-1,alpha);
                p=sl_gpu_vertex(p,load64(line+16)-dx,load64(line+24)-dy,z,color);store8(p-1,alpha);
                i=i+1;
            }
            m_reset(mark);
        }
        store64(sl_support_ends+index*8,(p-data)/16);index=index+1;
    }
    return render_mesh_upload(sl_support_mesh,data,(p-data)/16,0x88e4);
}

fn sl_gpu_body(job) {
    if !sl_body_mesh {sl_body_mesh=puppy_shaded_mesh();}
    if !sl_grid_mesh {sl_grid_mesh=puppy_colored_mesh();}
    if !sl_path_mesh {sl_path_mesh=puppy_colored_mesh();}
    if !sl_risk_mesh {sl_risk_mesh=puppy_colored_mesh();}
    if !sl_body_mesh || !sl_grid_mesh || !sl_path_mesh || !sl_risk_mesh || !sl_gpu_grid(job) {return 0;}
    if !sl_shown_layer && !sl_gpu_supports(job) {return 0;}
    let src=load64(job+32);let v=load64(job+24);let n=load64(src+24);
    let data=puppy_ui_framebuffer(n*84);if !data {return 0;}
    let i=0;
    while i<n {
        let t=load64(src+16)+i*32;
        let color=0x489eaa;
        if sl_show_risk && load64(load64(job+96)+i*16) {color=0xf26b56;}
        let j=0;
        while j<3 {
            let pt=v+load64(t+j*8);let p=data+i*84+j*28;
            render_float(p,load64(pt)-load64(job)/2,1000000);
            render_float(p+4,load64(pt+8)-load64(job+8)/2,1000000);
            render_float(p+8,load64(pt+16),1000000);
            puppy_vertex_color(p,color);
            // Zero requests the shader's geometric face normal.
            store64(p+16,0);cg_put32(p+24,0);
            j=j+1;
        }
        i=i+1;
    }
    return render_mesh_upload(sl_body_mesh,data,n*3,0x88e4);
}

// An octagonal pair of end caps approximates a round extrusion. Without
// caps, neighbouring wall segments appear disconnected when zoomed in.
fn sl_gpu_cap(p,x,y,z,hx,hy,color) {
    let ax=hx;let ay=hy;let i=0;
    while i<4 {
        let bx=(ax+ay)*707107/1000000;let by=(ay-ax)*707107/1000000;
        if i==3 {bx=-hx;by=-hy;}
        p=sl_gpu_vertex(p,x,y,z,color);
        p=sl_gpu_vertex(p,x+ax,y+ay,z,color);
        p=sl_gpu_vertex(p,x+bx,y+by,z,color);
        ax=bx;ay=by;i=i+1;
    }
    return p;
}

fn sl_gpu_paths(job,layer,index) {
    let dx=load64(job)/2000;let dy=load64(job+8)/2000;let z=sl_layer_z(job,index)/1000;
    let paths=load64(layer);let n=cg_count(paths);let width=j_integer(load64(job+40),"width");
    let data=puppy_ui_framebuffer(n*480+8);if !data {return 0;}
    let p=data;let i=0;
    while i<n {
        let line=cg_at(paths,i);let color=sl_role_color(load64(line+32));
        let ax=load64(line)-dx;let ay=load64(line+8)-dy;
        let bx=load64(line+16)-dx;let by=load64(line+24)-dy;
        let ux=bx-ax;let uy=by-ay;let len=cg_sqrt(ux*ux+uy*uy);
        if len>0 {
            let hx=-uy*width/(2*len);let hy=ux*width/(2*len);
            p=sl_gpu_vertex(p,ax-hx,ay-hy,z,color);p=sl_gpu_vertex(p,bx-hx,by-hy,z,color);
            p=sl_gpu_vertex(p,bx+hx,by+hy,z,color);p=sl_gpu_vertex(p,bx+hx,by+hy,z,color);
            p=sl_gpu_vertex(p,ax+hx,ay+hy,z,color);p=sl_gpu_vertex(p,ax-hx,ay-hy,z,color);
            p=sl_gpu_cap(p,ax,ay,z,-hx,-hy,color);p=sl_gpu_cap(p,bx,by,z,hx,hy,color);
        }
        i=i+1;
    }
    sl_shown_length=sl_layer_length(layer);
    sl_shown_count=n;
    return render_mesh_upload(sl_path_mesh,data,(p-data)/16,0x88e0);
}

// Tint only the portion of a downward surface within this layer's slab.
// A long sloping face must not paint neighbouring air or obscure the paths.
fn sl_gpu_risk(job,index) {
    let src=load64(job+32);let v=load64(job+24);let n=load64(src+24);
    let low=sl_layer_z(job,index-1);let high=sl_layer_z(job,index);
    let z=high/1000+2;let poly=m_take(288);
    let data=puppy_ui_framebuffer(n*144);if !data {return 0;}
    let p=data;let i=0;
    while i<n {
        let range=load64(job+96)+i*16;
        if index>=load64(range) && index<=load64(range+8) {
            let count=sl_project(poly,v,load64(src+16)+i*32,low,high);
            let j=2;
            while j<count {
                let k=0;
                while k<3 {
                    let pt=poly;if k {pt=poly+(j+k-2)*24;}
                    p=sl_gpu_vertex(p,load64(pt)-load64(job)/2000,load64(pt+8)-load64(job+8)/2000,z,0xff483a);
                    store8(p-1,185);k=k+1;
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    return render_mesh_upload(sl_risk_mesh,data,(p-data)/16,0x88e0);
}

fn sl_camera(job,w,h) {
    let basis=m_take(72);let mat=m_take(64);
    if sl_top {render_basis_angles(basis,90000,90000,0);}
    else {render_basis_angles(basis,sl_yaw,sl_pitch,0);}
    let extent=0;let k=0;
    while k<2 {
        let dir=basis+24*k;
        let span=(cg_abs(load64(dir))*load64(job)+cg_abs(load64(dir+8))*load64(job+8)
                 +cg_abs(load64(dir+16))*load64(job+16))/1000000000;
        if !k {span=span*h/w;}
        extent=sl_max(extent,span);k=k+1;
    }
    let half_h=puppy_limit(extent*600/sl_zoom,50,70000000);let half_w=sl_max(1,half_h*w/h);
    let center=cg_v(0,0,load64(job+16)/2000);k=0;
    while k<24 {
        let move=(sl_pan_y*load64(basis+24+k)-sl_pan_x*load64(basis+k))/1000;
        store64(center+k,load64(center+k)+move*half_h/500/h);k=k+8;
    }
    let depth=sl_max(600000,(load64(job)+load64(job+8)+load64(job+16))/1000);
    if !render_orthographic_view(mat,center,basis,half_w,half_h,depth) {return 0;}
    let eye=cg_v(0,0,0);render_orbit_eye(eye,center,basis,depth*8);
    return render_studio_bind_camera(puppy_material,mat,eye,basis,0,depth*8,depth,0,0,0);
}

fn sl_scene(job,index,w,h) {
    if sl_mesh_dirty {
        if !sl_gpu_body(job) {return 0;}
        sl_mesh_dirty=0;sl_shown_layer=0;
    }
    if sl_shown_layer!=index {
        if sl_shown_error {puppy_drop(sl_shown_error);sl_shown_error=0;}
        let layer=sl_layer(job,index);
        if !layer {
            sl_shown_error=puppy_snapshot(cg_error);cg_begin();sl_playing=0;
            sl_shown_count=0;sl_shown_length=0;
        }else if !sl_gpu_paths(job,layer,index) {return 0;}
        if !sl_gpu_risk(job,index) {return 0;}
        sl_shown_layer=index;
    }
    if !sl_camera(job,w,h) {return 0;}
    render_cull(puppy_device,0);
    let ok=render_studio_draw_overlay(puppy_device,puppy_material,sl_grid_mesh,1,1,0,load64(sl_grid_mesh+32));
    if ok && !sl_top {
        // Reveal only the material below the current slice. Keep the main
        // viewport's camera, uploaded model and section views untouched.
        render_studio_set_clip(puppy_material,1,0,0,1000000,sl_layer_mid(job,index)*1000);
        ok=render_studio_draw(puppy_device,puppy_material,sl_body_mesh,4,0,load64(sl_body_mesh+32));
        render_studio_set_clip(puppy_material,0,0,0,0,0);
        let plan=load64(job+112);
        if ok && sl_support_ends && plan && load64(plan+48) && index>load64(plan+16) {
            let count=load64(sl_support_ends+sl_min(index-1,load64(plan+24))*8);
            render_blend(puppy_device,1);
            ok=render_studio_draw_overlay(puppy_device,puppy_material,sl_support_mesh,4,1,0,count);
            render_blend(puppy_device,0);
        }
    }
    if ok && !sl_shown_error {
        ok=render_studio_draw_overlay(puppy_device,puppy_material,sl_path_mesh,1,4,0,load64(sl_path_mesh+32));
    }
    if ok && sl_show_risk && load64(sl_risk_mesh+32) {
        render_blend(puppy_device,1);render_depth_write(puppy_device,0);
        ok=render_studio_draw_overlay(puppy_device,puppy_material,sl_risk_mesh,4,4,0,load64(sl_risk_mesh+32));
        render_depth_write(puppy_device,1);render_blend(puppy_device,0);
    }
    render_cull(puppy_device,1);return ok;
}
