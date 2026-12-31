// Native Flexscript Capture HUD and multi-pane renderer.
// Renders side-by-side 3D views (same project with per-pane camera/visibility
// filters, or separate project files) with antialiased TrueType headers,
// dynamic phase badges, vector power-flow arrows, legends, live mate-bound
// telemetry bars, and multi-segment timeline recording directly via
// `puppycad --render ... --hud SPEC.json`.

global puppy_hud_tex=0;
global puppy_hud_fonts_ready=0;
global puppy_hud_f_title=0;
global puppy_hud_f_badge=0;
global puppy_hud_f_flow=0;
global puppy_hud_f_pane=0;
global puppy_hud_f_legend=0;
global puppy_hud_f_mlbl=0;
global puppy_hud_f_mval=0;
global puppy_hud_f_msub=0;

// Pane layout (256 bytes per pane, up to 4 panes):
//   +0   is_primary (0/1)
//   +8   surface (render_mesh handle)
//   +16  orbit (alloc(render_orbit_bytes()))
//   +24  base_v (alloc(vbytes))
//   +32  out_v (alloc(vbytes))
//   +40  vcount
//   +48  vbytes
//   +56  insts (alloc(n_inst * 160))
//   +64  n_inst
//   +72  mini_snap (puppy_snapshot of compact assembly graph)
//   +80  clip_snap (puppy_snapshot of animation clip JSON)
//   +88  vis_ranges (alloc(vis_count * 16): pairs of [first, count])
//   +96  vis_count
//   +104 has_filter (0/1)
//   +112 dur_ms
//   +120 json_node (pane spec object pointer in spec)
//   +128 bounds_lo (alloc(24))
//   +136 bounds_hi (alloc(24))
//   +144 base_v_owned (0/1)
//   +152 last_t_ms (-1 initially)
//   +160 anim_ready (0/1)
//   +168 proj_snap (secondary project snapshot, optional)
//   +176 optional vehicle scene, owned by this pane

fn puppy_hud_close() {
    puppy_hud_tex=0;
    return 1;
}

fn puppy_hud_open_font(family,pixels,style) {
    if !puppy_toolbar_context {return puppy_toolbar_font;}
    let f=tf_font_open(puppy_toolbar_context,family,pixels,style,0);
    if !f {return puppy_toolbar_font;}
    return f;
}

fn puppy_hud_ensure_resources() {
    if !puppy_hud_tex && puppy_device {
        puppy_hud_tex=render_rgba_texture(puppy_device);
    }
    if !puppy_hud_fonts_ready && puppy_toolbar_context {
        puppy_hud_f_title=puppy_hud_open_font("sans-serif",23,1);
        puppy_hud_f_badge=puppy_hud_open_font("sans-serif",13,1);
        puppy_hud_f_flow=puppy_hud_open_font("sans-serif",13,0);
        puppy_hud_f_pane=puppy_hud_open_font("sans-serif",14,1);
        puppy_hud_f_legend=puppy_hud_open_font("sans-serif",12,0);
        puppy_hud_f_mlbl=puppy_hud_open_font("sans-serif",13,1);
        puppy_hud_f_mval=puppy_hud_open_font("monospace",17,1);
        puppy_hud_f_msub=puppy_hud_open_font("sans-serif",12,0);
        puppy_hud_fonts_ready=1;
    }
    return puppy_hud_tex && puppy_toolbar_quad && puppy_toolbar_font;
}

fn puppy_hud_font(f) {
    if f {return f;}
    return puppy_toolbar_font;
}

fn puppy_hud_blend_px(rgb,w,h,px,py,r,g,b,alpha) {
    if px<0 || px>=w || py<0 || py>=h || alpha<=0 {return 0;}
    let dst=rgb+(py*w+px)*4;
    if alpha>=255 {
        store8(dst,r);store8(dst+1,g);store8(dst+2,b);store8(dst+3,255);
        return 1;
    }
    let inv=255-alpha;
    store8(dst,(load8(dst)*inv+r*alpha)/255);
    store8(dst+1,(load8(dst+1)*inv+g*alpha)/255);
    store8(dst+2,(load8(dst+2)*inv+b*alpha)/255);
    store8(dst+3,255);
    return 1;
}

fn puppy_hud_fill(rgb,w,h,r,g,b) {
    return puppy_ui_rect(rgb,w,h,0,0,w,h,r,g,b);
}

fn puppy_hud_corner_alpha(px,py,cx4,cy4,rad4) {
    let rad2=rad4*rad4;
    let hits=0;
    let sy=0;
    while sy<4 {
        let dy8=(py*8+sy*2+1)-cy4*2;
        let sx=0;
        while sx<4 {
            let dx8=(px*8+sx*2+1)-cx4*2;
            if dx8*dx8+dy8*dy8<=rad2*4 {hits=hits+1;}
            sx=sx+1;
        }
        sy=sy+1;
    }
    return hits*255/16;
}

fn puppy_hud_rrect(rgb,w,h,x,y,rw,rh,rad,r,g,b) {
    if rw<=0 || rh<=0 {return 0;}
    if rad<=0 {return puppy_ui_rect(rgb,w,h,x,y,rw,rh,r,g,b);}
    if rad*2>rw {rad=rw/2;}
    if rad*2>rh {rad=rh/2;}
    // Solid interior bands
    puppy_ui_rect(rgb,w,h,x+rad,y,rw-rad*2,rh,r,g,b);
    puppy_ui_rect(rgb,w,h,x,y+rad,rad,rh-rad*2,r,g,b);
    puppy_ui_rect(rgb,w,h,x+rw-rad,y+rad,rad,rh-rad*2,r,g,b);
    // 4x4 supersampled quarter-circle corners
    let rad4=rad*4;
    let clx4=(x+rad)*4;
    let crx4=(x+rw-rad)*4;
    let cty4=(y+rad)*4;
    let cby4=(y+rh-rad)*4;
    let dy=0;
    while dy<rad {
        let dx=0;
        while dx<rad {
            let px=x+dx;let py=y+dy;
            let a=puppy_hud_corner_alpha(px,py,clx4,cty4,rad4);
            puppy_hud_blend_px(rgb,w,h,px,py,r,g,b,a);
            px=x+rw-1-dx;
            a=puppy_hud_corner_alpha(px,py,crx4,cty4,rad4);
            puppy_hud_blend_px(rgb,w,h,px,py,r,g,b,a);
            py=y+rh-1-dy;
            a=puppy_hud_corner_alpha(px,py,crx4,cby4,rad4);
            puppy_hud_blend_px(rgb,w,h,px,py,r,g,b,a);
            px=x+dx;
            a=puppy_hud_corner_alpha(px,py,clx4,cby4,rad4);
            puppy_hud_blend_px(rgb,w,h,px,py,r,g,b,a);
            dx=dx+1;
        }
        dy=dy+1;
    }
    return 1;
}

fn puppy_hud_rrect_card(rgb,w,h,x,y,rw,rh,rad,fr,fg,fb,br,bg,bb) {
    puppy_hud_rrect(rgb,w,h,x,y,rw,rh,rad,br,bg,bb);
    let ir=rad-1;if ir<0 {ir=0;}
    return puppy_hud_rrect(rgb,w,h,x+1,y+1,rw-2,rh-2,ir,fr,fg,fb);
}

fn puppy_hud_arrow_right(rgb,w,h,x,cy,r,g,b) {
    puppy_ui_rect(rgb,w,h,x,cy-1,12,2,r,g,b);
    let i=0;
    while i<6 {
        let half=5-i;
        if half<1 {half=1;}
        puppy_ui_rect(rgb,w,h,x+12+i,cy-half+1,1,half*2-1,r,g,b);
        i=i+1;
    }
    return 1;
}

fn puppy_hud_blit(rgb,w,h,tx,ty,ph) {
    if !puppy_hud_tex || !puppy_toolbar_quad || w<1 || h<1 {return 0;}
    if !puppy_ui_upload(puppy_hud_tex,rgb,w,h) {return 0;}
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_hud_tex,tx,ph-(ty+h),w,h);
}

fn puppy_hud_color_node(obj,key,fallback) {
    if !obj {return fallback;}
    let s=j_string(obj,key);
    if !m_len(s) {return fallback;}
    return puppy_parse_rgb(s,fallback);
}

fn puppy_hud_cr(c) {return (c>>16)&255;}
fn puppy_hud_cg(c) {return (c>>8)&255;}
fn puppy_hud_cb(c) {return c&255;}

fn puppy_hud_pow10(n) {
    let p=1;let i=0;
    while i<n {p=p*10;i=i+1;}
    return p;
}

fn puppy_hud_fmt_fixed(val_nm,decimals,force_plus) {
    if decimals<0 {decimals=0;}
    if decimals>6 {decimals=6;}
    let neg=val_nm<0;
    let mag=val_nm;if neg {mag=-mag;}
    let div=puppy_hud_pow10(6-decimals);
    let scaled=(mag+div/2)/div;
    if scaled==0 {neg=0;}
    let base=puppy_hud_pow10(decimals);
    let whole=scaled/base;
    let frac=scaled%base;
    let out=m_int(whole);
    if decimals>0 {
        let fs=m_int(frac);
        while m_len(fs)<decimals {fs=m_cat("0",fs);}
        out=m_cat(out,m_cat(".",fs));
    }
    if neg {return m_cat("-",out);}
    if force_plus {return m_cat("+",out);}
    return out;
}

fn puppy_hud_parent_dir(path) {
    if !path || !m_len(path) {return "";}
    let n=m_len(path);let slash=-1;let i=0;
    while i<n {
        if load8(path+i)==47 {slash=i;}
        i=i+1;
    }
    if slash<0 {return "";}
    if slash==0 {return "/";}
    let out=m_take(slash+1);
    m_copy(out,path,slash);store8(out+slash,0);
    return out;
}

fn puppy_hud_file_exists(path) {
    if !path || !m_len(path) {return 0;}
    let fd=syscall(2,path,0,0,0,0,0);
    if fd<0 {return 0;}
    syscall(3,fd,0,0,0,0,0);
    return 1;
}

fn puppy_hud_resolve_path(base_dir,path) {
    if !path || !m_len(path) {return "";}
    if load8(path)==47 || !base_dir || !m_len(base_dir) {return path;}
    if puppy_hud_file_exists(path) {return path;}
    let joined=m_cat(base_dir,m_cat("/",path));
    if m_eq(base_dir,"/") {joined=m_cat("/",path);}
    if puppy_hud_file_exists(joined) {return joined;}
    return path;
}

fn puppy_hud_load_spec(arg,out_base_dir) {
    if out_base_dir {store64(out_base_dir,"");}
    if !arg || !m_len(arg) {return 0;}
    let first=load8(arg);
    let src=0;
    if first==123 {
        src=arg;
    }else {
        if out_base_dir {store64(out_base_dir,puppy_hud_parent_dir(arg));}
        let raw=puppy_read_bytes(arg);
        if !raw {return 0;}
        let ptr=load64(raw);let len=load64(raw+8);
        src=m_take(len+1);m_copy(src,ptr,len);store8(src+len,0);
    }
    let parsed=j_parse(src);
    if !parsed || j_kind(parsed)!=4 {return 0;}
    return parsed;
}

fn puppy_hud_peek_dims(hud_arg,out_w,out_h) {
    store64(out_w,1280);store64(out_h,720);
    let spec=puppy_hud_load_spec(hud_arg,0);
    if !spec {return 0;}
    if j_get(spec,"width") {store64(out_w,puppy_limit(j_integer(spec,"width"),320,4096));}
    if j_get(spec,"height") {store64(out_h,puppy_limit(j_integer(spec,"height"),240,4096));}
    return 1;
}

fn puppy_hud_str_in_list(arr,val) {
    if !arr || j_kind(arr)!=3 || !val || !m_len(val) {return 0;}
    let it=pc_first(arr);
    while it {
        if j_kind(it)==2 && m_eq(load64(it+8),val) {return 1;}
        it=load64(it+24);
    }
    return 0;
}

fn puppy_hud_match_entry(arr,entry) {
    if puppy_hud_str_in_list(arr,j_string(entry,"id")) {return 1;}
    if puppy_hud_str_in_list(arr,j_string(entry,"name")) {return 1;}
    if puppy_hud_str_in_list(arr,j_string(entry,"part")) {return 1;}
    return 0;
}

fn puppy_hud_build_flat_verts(project,mesh,out_cat_ptr,out_buf_ptr,out_vcount_ptr) {
    let low=cg_v(0,0,0);let high=cg_v(0,0,0);
    let vertices=puppy_mesh_vertices(mesh,low,high);
    if !vertices {return 0;}
    let parts=j_get(mesh,"parts");
    let v_raw_count=cg_j_count(j_get(mesh,"vertices"));
    let instances=j_get(j_get(mesh,"assembly"),"instances");
    let source_field="part";
    if !cad_project_is_studio(project) {
        instances=j_get(j_get(cad_project_item(project),"data"),"instances");
        source_field="partId";
    }
    let style=puppy_catalog_styles(project,parts);
    let triangles=j_integer(mesh,"triangles");
    let vcount=triangles*3;
    let bytes=vcount*28;
    if bytes<=0 {return 0;}
    let buf=alloc(bytes);
    if buf<=0 {return 0;}
    let catalog=j_array();
    let at=0;let corner=0;
    let part=pc_first(parts);
    while part {
        let rgb=puppy_parse_rgb(load64(style),0x66ad94);
        let mat_id=load64(style+8);
        let start=corner;
        let id=pc_first(j_get(part,"triangles"));
        while id && load64(id+24) && load64(load64(id+24)+24) {
            let i0=j_value(id);let id1=load64(id+24);let i1=j_value(id1);
            let id2=load64(id1+24);let i2=j_value(id2);
            id=load64(id2+24);
            if i0>=0 && i0<v_raw_count && i1>=0 && i1<v_raw_count && i2>=0 && i2<v_raw_count {
                let p0=vertices+i0*12;let p1=vertices+i1*12;let p2=vertices+i2*12;
                let nx_b=0;let ny_b=0;let nz_b=0;
                // Compute outward flat triangle normal from float32 vertex positions in mm.
                let x0=gui__u32(p0);let y0=gui__u32(p0+4);let z0=gui__u32(p0+8);
                let x1=gui__u32(p1);let y1=gui__u32(p1+4);let z1=gui__u32(p1+8);
                let x2=gui__u32(p2);let y2=gui__u32(p2+4);let z2=gui__u32(p2+8);
                let e1x=f32_sub(x1,x0);let e1y=f32_sub(y1,y0);let e1z=f32_sub(z1,z0);
                let e2x=f32_sub(x2,x0);let e2y=f32_sub(y2,y0);let e2z=f32_sub(z2,z0);
                let cx=f32_sub(f32_mul(e1y,e2z),f32_mul(e1z,e2y));
                let cy=f32_sub(f32_mul(e1z,e2x),f32_mul(e1x,e2z));
                let cz=f32_sub(f32_mul(e1x,e2y),f32_mul(e1y,e2x));
                let l2=f32_add(f32_mul(cx,cx),f32_add(f32_mul(cy,cy),f32_mul(cz,cz)));
                if (l2&0xffffffff)>0x2edbe6ff && (l2&0xffffffff)<0x7f800000 {
                    let inv=f32_div(gpu_f32_pack(f64_from_i64(1)),f32_sqrt(l2));
                    nx_b=f32_mul(cx,inv);ny_b=f32_mul(cy,inv);nz_b=f32_mul(cz,inv);
                }else {
                    nz_b=gpu_f32_pack(f64_from_i64(1));
                }
                let vi=0;
                while vi<3 {
                    let sp=p0;if vi==1 {sp=p1;}else if vi==2 {sp=p2;}
                    m_copy(buf+at,sp,12);
                    puppy_vertex_color_mat(buf+at,rgb,mat_id);
                    gui__put32(buf+at+16,nx_b);
                    gui__put32(buf+at+20,ny_b);
                    gui__put32(buf+at+24,nz_b);
                    at=at+28;corner=corner+1;
                    vi=vi+1;
                }
            }
        }
        let entry=j_object();
        cg_j_text(entry,"id",j_string(part,"id"));
        cg_j_text(entry,"name",j_string(part,"name"));
        let occurrence=load64(style+16);
        if !occurrence && instances {occurrence=pc_find(instances,j_string(part,"id"));}
        if j_get(occurrence,source_field) {cg_j_text(entry,"part",j_string(occurrence,source_field));}
        cg_j_int(entry,"first",start);
        cg_j_int(entry,"count",corner-start);
        j_add(entry,"bounds",j_parse(j_encode(j_get(part,"bounds"))));
        j_add(catalog,0,entry);
        part=load64(part+24);style=style+24;
    }
    store64(out_cat_ptr,catalog);
    store64(out_buf_ptr,buf);
    store64(out_vcount_ptr,corner);
    return 1;
}

fn puppy_hud_apply_pane_camera(orbit,pane_spec,lo,hi) {
    render_orbit_frame_bounds(orbit,lo,hi);
    let preset=j_string(pane_spec,"view");
    if m_len(preset) && !m_eq(preset,"current") {
        if m_eq(preset,"front") {render_orbit_standard_view(orbit,0);}
        else if m_eq(preset,"right") {render_orbit_standard_view(orbit,1);}
        else if m_eq(preset,"top") {render_orbit_standard_view(orbit,2);}
        else if m_eq(preset,"back") {render_orbit_standard_view(orbit,3);}
        else if m_eq(preset,"left") {render_orbit_standard_view(orbit,4);}
        else if m_eq(preset,"bottom") {render_orbit_standard_view(orbit,5);}
        else if m_eq(preset,"iso") || m_eq(preset,"isometric") {render_orbit_standard_view(orbit,6);}
        else if m_eq(preset,"fit") {render_orbit_frame_bounds(orbit,lo,hi);}
    }
    let jy=j_get(pane_spec,"yaw");let jp=j_get(pane_spec,"pitch");let jr=j_get(pane_spec,"roll");
    if jy || jp || jr {
        let yaw=42000;let pitch=26000;let roll=0;
        if jy {yaw=cg_number(jy)/1000;}
        if jp {pitch=cg_number(jp)/1000;}
        if jr {roll=cg_number(jr)/1000;}
        if cg_error {cg_error=0;}
        else {render_orbit_set_angles(orbit,yaw,pitch,roll);}
    }
    let jz=j_get(pane_spec,"zoom");
    if jz {
        let z=cg_number(jz)/1000000;
        if cg_error {cg_error=0;}
        else {render_orbit_set_zoom(orbit,puppy_limit(z,12,2000));}
    }
    let jpan=j_get(pane_spec,"pan");
    if jpan {
        let pv=puppy_live_vec3(jpan);
        if pv {m_copy(render_orbit_pan(orbit),pv,24);}
        else {cg_error=0;}
    }
    let jorth=j_get(pane_spec,"orthographic");
    if jorth {render_orbit_set_ortho(orbit,j_value(jorth)!=0);}
    if j_value(j_get(pane_spec,"fit")) {render_orbit_frame_bounds(orbit,lo,hi);}
    return 1;
}

fn puppy_hud_free_pane(p) {
    if !p {return 1;}
    let is_prim=load64(p);
    let surf=load64(p+8);
    if !is_prim && surf {render_mesh_close(surf);}
    let orb=load64(p+16);
    if orb {syscall(11,orb,render_orbit_bytes(),0,0,0,0);}
    let bv=load64(p+24);let vbytes=load64(p+48);
    if bv && vbytes>0 {syscall(11,bv,vbytes,0,0,0,0);}
    let ov=load64(p+32);
    if ov && vbytes>0 {syscall(11,ov,vbytes,0,0,0,0);}
    let insts=load64(p+56);let n_inst=load64(p+64);
    if insts && n_inst>0 {syscall(11,insts,n_inst*160,0,0,0,0);}
    let ms=load64(p+72);if ms {puppy_drop(ms);}
    let cs=load64(p+80);if cs {puppy_drop(cs);}
    let vr=load64(p+88);let vc=load64(p+96);
    if vr && vc>0 {syscall(11,vr,vc*16,0,0,0,0);}
    let lo=load64(p+128);if lo {syscall(11,lo,24,0,0,0,0);}
    let hi=load64(p+136);if hi {syscall(11,hi,24,0,0,0,0);}
    let ps=load64(p+168);if ps {puppy_drop(ps);}
    veh_scene_close(load64(p+176));
    return 1;
}

fn puppy_hud_free_panes(panes,count) {
    if !panes {return 1;}
    let i=0;
    while i<count {
        puppy_hud_free_pane(panes+i*256);
        i=i+1;
    }
    syscall(11,panes,count*256,0,0,0,0);
    return 1;
}

fn puppy_hud_init_pane_anim(p,project,cat,anim_name) {
    if !project || cad_project_is_studio(project) || !m_len(anim_name) {return 1;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 1;}
    let data=j_get(item,"data");
    let clip=puppy_motion_find_clip(data,anim_name);
    if !clip {return 0;}
    let dur=puppy_motion_num_ms(clip,"durationMs");
    if dur<=0 {dur=1000;}
    let rows=pc_assembly_poses(data);
    if !rows || cg_error {cg_error=0;return 0;}
    let n=cg_count(rows);
    if n<=0 {return 0;}
    let insts=alloc(n*160);
    if insts<=0 {return 0;}
    gui__zero(insts,n*160);
    let entry=pc_first(cat);let pid=0;let i=0;
    while i<n {
        let row=cg_at(rows,i);
        let iid=load64(row);
        let irec=insts+i*160;
        if !entry || !m_eq(j_string(entry,"id"),iid) {
            entry=pc_first(cat);pid=0;
            while entry && !m_eq(j_string(entry,"id"),iid) {entry=load64(entry+24);pid=pid+1;}
        }
        if entry {
            store64(irec,j_integer(entry,"first"));
            store64(irec+8,j_integer(entry,"count"));
            store64(irec+136,pid+1);
            entry=load64(entry+24);pid=pid+1;
        }
        m_copy(irec+32,ca_inverse(load64(row+24)),96);
        i=i+1;
    }
    if veh_is_clip(clip) {
        let scene=veh_scene_open(data,clip,rows);
        if !scene {syscall(11,insts,n*160,0,0,0,0);return 0;}
        store64(p+56,insts);store64(p+64,n);store64(p+112,dur);
        store64(p+160,1);store64(p+176,scene);return 1;
    }
    let mini=j_object();
    j_add(mini,"instances",j_parse(j_encode(j_get(data,"instances"))));
    j_add(mini,"connectors",j_parse(j_encode(j_get(data,"connectors"))));
    j_add(mini,"mates",j_parse(j_encode(j_get(data,"mates"))));
    if j_get(data,"actuators") {j_add(mini,"actuators",j_parse(j_encode(j_get(data,"actuators"))));}
    if j_get(data,"couplings") {j_add(mini,"couplings",j_parse(j_encode(j_get(data,"couplings"))));}
    store64(p+56,insts);
    store64(p+64,n);
    store64(p+72,puppy_snapshot(j_encode(mini)));
    store64(p+80,puppy_snapshot(j_encode(clip)));
    store64(p+112,dur);
    store64(p+160,1);
    return 1;
}

fn puppy_hud_init_pane(p,primary_proj,pane_spec,spec,base_dir) {
    gui__zero(p,256);
    store64(p+120,pane_spec);
    store64(p+152,-1);
    let proj_path=j_string(pane_spec,"project");
    let is_prim=!m_len(proj_path);
    let proj=primary_proj;
    let cat=0;let vbuf=0;let vcount=0;let surf=0;
    if is_prim {
        if !puppy_last_gpu_buf || puppy_last_gpu_verts<=0 || !puppy_catalog {
            return cg_fail("Primary project mesh unavailable for HUD");
        }
        if !puppy_surface_ensure() {return 0;}
        vcount=puppy_last_gpu_verts;
        let vbytes=vcount*28;
        let bv=alloc(vbytes);let ov=alloc(vbytes);
        if bv<=0 || ov<=0 {
            if bv>0 {syscall(11,bv,vbytes,0,0,0,0);}
            if ov>0 {syscall(11,ov,vbytes,0,0,0,0);}
            return cg_fail("Out of memory for primary HUD pane");
        }
        m_copy(bv,puppy_last_gpu_buf,vbytes);
        m_copy(ov,puppy_last_gpu_buf,vbytes);
        cat=j_parse(puppy_catalog+24);
        vbuf=bv;surf=puppy_surface;
        store64(p,1);store64(p+8,surf);store64(p+24,bv);store64(p+32,ov);
        store64(p+40,vcount);store64(p+48,vbytes);store64(p+144,1);
    }else {
        let resolved=puppy_hud_resolve_path(base_dir,proj_path);
        let source=puppy_load_pcad_source(resolved,1);
        if !source {return cg_fail(m_cat("Cannot open HUD pane project: ",proj_path));}
        let sec_proj=cad_project_open(source);
        if !sec_proj {return cg_fail(m_cat("Invalid HUD pane project: ",proj_path));}
        let mesh=cad_project_mesh(sec_proj);
        if !mesh || j_get(mesh,"error") {return cg_fail(m_cat("Cannot mesh HUD pane project: ",proj_path));}
        let out_cat=m_take(8);let out_buf=m_take(8);let out_vc=m_take(8);
        if !puppy_hud_build_flat_verts(sec_proj,mesh,out_cat,out_buf,out_vc) {
            return cg_fail(m_cat("Cannot build HUD pane vertices: ",proj_path));
        }
        cat=load64(out_cat);vbuf=load64(out_buf);vcount=load64(out_vc);
        let vbytes=vcount*28;
        let ov=alloc(vbytes);
        if ov<=0 {syscall(11,vbuf,vbytes,0,0,0,0);return cg_fail("Out of memory for secondary HUD pane");}
        m_copy(ov,vbuf,vbytes);
        surf=puppy_shaded_mesh();
        if !surf || !render_mesh_upload(surf,ov,vcount,0x88e8) {
            if surf {render_mesh_close(surf);}
            syscall(11,vbuf,vbytes,0,0,0,0);syscall(11,ov,vbytes,0,0,0,0);
            return cg_fail("Cannot upload secondary HUD pane mesh");
        }
        proj=sec_proj;
        store64(p,0);store64(p+8,surf);store64(p+24,vbuf);store64(p+32,ov);
        store64(p+40,vcount);store64(p+48,vbytes);store64(p+144,1);
        store64(p+168,puppy_snapshot(j_encode(sec_proj)));
    }

    // Build visible draw ranges and visible bounding box
    let only_arr=j_get(pane_spec,"only");
    let hide_arr=j_get(pane_spec,"hide");
    let has_filter=(only_arr && j_kind(only_arr)==3) || (hide_arr && j_kind(hide_arr)==3);
    let cap=cg_j_count(cat);
    let vr=0;let vc=0;
    if has_filter && cap>0 {
        vr=alloc(cap*16);
        if vr<=0 {return cg_fail("Out of memory for HUD visibility ranges");}
    }
    let lo=alloc(24);let hi=alloc(24);
    gui__zero(lo,24);gui__zero(hi,24);
    let binit=0;
    let entry=pc_first(cat);
    while entry {
        let vis=1;
        if only_arr && j_kind(only_arr)==3 && !puppy_hud_match_entry(only_arr,entry) {vis=0;}
        if vis && hide_arr && j_kind(hide_arr)==3 && puppy_hud_match_entry(hide_arr,entry) {vis=0;}
        if vis {
            if has_filter && vr>0 {
                store64(vr+vc*16,j_integer(entry,"first"));
                store64(vr+vc*16+8,j_integer(entry,"count"));
                vc=vc+1;
            }
            let eb=j_get(entry,"bounds");
            if eb {
                let p0=pc_first(eb);let p1=0;if p0 {p1=load64(p0+24);}
                if p0 && p1 {
                    let elo=cg_vector(p0,0);let ehi=cg_vector(p1,0);
                    let k=0;
                    while k<3 {
                        if !binit || load64(elo+k*8)<load64(lo+k*8) {store64(lo+k*8,load64(elo+k*8));}
                        if !binit || load64(ehi+k*8)>load64(hi+k*8) {store64(hi+k*8,load64(ehi+k*8));}
                        k=k+1;
                    }
                    binit=1;
                }
            }
        }
        entry=load64(entry+24);
    }
    if !binit && puppy_mesh_bounds {
        m_copy(lo,puppy_mesh_bounds,24);m_copy(hi,puppy_mesh_bounds+24,24);
    }
    store64(p+88,vr);store64(p+96,vc);store64(p+104,has_filter!=0);
    store64(p+128,lo);store64(p+136,hi);

    let orb=render_orbit_init(alloc(render_orbit_bytes()),RENDER_UP_Z);
    puppy_hud_apply_pane_camera(orb,pane_spec,lo,hi);
    store64(p+16,orb);

    let anim_name=j_string(pane_spec,"animation");
    if !m_len(anim_name) {anim_name=j_string(spec,"animation");}
    if m_len(anim_name) {
        if !puppy_hud_init_pane_anim(p,proj,cat,anim_name) {
            return cg_fail(m_cat("HUD animation clip unavailable: ",anim_name));
        }
    }
    return 1;
}

fn puppy_hud_pose_pane(p,t_ms,out_mini_ptr) {
    if out_mini_ptr {store64(out_mini_ptr,0);}
    if !load64(p+160) {return 1;}
    if load64(p+176) {
        let ct=puppy_limit(t_ms,0,load64(p+112));
        let v=veh_scene_seek(load64(p+176),ct);if !v {return 0;}
        if out_mini_ptr {store64(out_mini_ptr,veh_sample(v));}
        if load64(p+152)==ct {return 1;}
        let maps=veh_maps(v,1);if !maps {return 0;}
        let i=0;
        while i<load64(p+64) {
            let rec=load64(p+56)+i*160;
            if load64(rec+8)>0 {
                veh_mesh_part(v,maps,veh_binding(v,i),load64(p+24),load64(p+32),load64(rec),load64(rec+8));
            }
            i=i+1;
        }
        store64(p+152,ct);
        return render_mesh_upload(load64(p+8),load64(p+32),load64(p+40),0x88e8);
    }
    let mini=j_parse(load64(p+72)+24);
    let clip=j_parse(load64(p+80)+24);
    let dur=load64(p+112);
    let ct=puppy_limit(t_ms,0,dur);
    if !puppy_motion_eval_tracks(mini,clip,ct,1) {return 0;}
    if out_mini_ptr {store64(out_mini_ptr,mini);}
    if load64(p+152)==ct {return 1;}
    let rows=pc_assembly_poses(mini);
    let n=load64(p+64);
    if !rows || cg_error || cg_count(rows)!=n {cg_error=0;return 0;}
    let insts=load64(p+56);
    let base_v=load64(p+24);let out_v=load64(p+32);
    let i=0;
    while i<n {
        let irec=insts+i*160;
        let first=load64(irec);let count=load64(irec+8);
        let delta=ca_product(load64(cg_at(rows,i)+24),irec+32);
        let unchanged=puppy_motion_is_ident_pose(delta);
        if unchanged {
            if load64(irec+128) {
                if count>0 {m_copy(out_v+first*28,base_v+first*28,count*28);}
                store64(irec+128,0);
            }
        }else {
            if count>0 {puppy_motion_xform_verts(base_v,out_v,first,count,delta);}
            store64(irec+128,1);
        }
        i=i+1;
    }
    store64(p+152,ct);
    return render_mesh_upload(load64(p+8),out_v,load64(p+40),0x88e8);
}

fn puppy_hud_draw_header(spec,seg,pw,hdr_h,ph,theme_dark) {
    let rgb=puppy_ui_framebuffer(pw*hdr_h*4);
    if !rgb {return 0;}
    let bg=0xffffff;let div=0xd6dee8;let title_c=0x161f2c;let sub_c=0x3e4a5c;
    if theme_dark {bg=0x1b262c;div=0x32434c;title_c=0xecf1f5;sub_c=0x9fb0bc;}
    puppy_hud_fill(rgb,pw,hdr_h,puppy_hud_cr(bg),puppy_hud_cg(bg),puppy_hud_cb(bg));
    puppy_ui_rect(rgb,pw,hdr_h,0,hdr_h-1,pw,1,puppy_hud_cr(div),puppy_hud_cg(div),puppy_hud_cb(div));

    let title=j_string(spec,"title");
    if m_len(title) {
        let tf=puppy_hud_font(puppy_hud_f_title);
        puppy_ui_text_rgb(rgb,pw,hdr_h,22,34,title,pw-24,tf,puppy_hud_cr(title_c),puppy_hud_cg(title_c),puppy_hud_cb(title_c));
    }

    let badge="";let badge_c=0x15805c;
    if seg && m_len(j_string(seg,"badge")) {
        badge=j_string(seg,"badge");
        badge_c=puppy_hud_color_node(seg,"badgeColor",badge_c);
    }else if m_len(j_string(spec,"badge")) {
        badge=j_string(spec,"badge");
        badge_c=puppy_hud_color_node(spec,"badgeColor",badge_c);
    }
    if m_len(badge) {
        let bf=puppy_hud_font(puppy_hud_f_badge);
        let tw=puppy_ui_font_text_width(bf,badge);
        let bw=tw+28;let bh=28;let bx=pw-22-bw;let by=12;
        puppy_hud_rrect(rgb,pw,hdr_h,bx,by,bw,bh,14,puppy_hud_cr(badge_c),puppy_hud_cg(badge_c),puppy_hud_cb(badge_c));
        puppy_ui_text_rgb(rgb,pw,hdr_h,bx+14,by+19,badge,bx+bw-8,bf,255,255,255);
    }

    let flow_prefix="";let flow_steps=0;let flow_c=sub_c;let subtitle="";
    if seg && j_get(seg,"flowSteps") {
        flow_prefix=j_string(seg,"flowPrefix");
        flow_steps=j_get(seg,"flowSteps");
        flow_c=puppy_hud_color_node(seg,"flowColor",badge_c);
    }else if seg && m_len(j_string(seg,"subtitle")) {
        subtitle=j_string(seg,"subtitle");
        flow_c=puppy_hud_color_node(seg,"flowColor",sub_c);
    }else if j_get(spec,"flowSteps") {
        flow_prefix=j_string(spec,"flowPrefix");
        flow_steps=j_get(spec,"flowSteps");
        flow_c=puppy_hud_color_node(spec,"flowColor",sub_c);
    }else if m_len(j_string(spec,"subtitle")) {
        subtitle=j_string(spec,"subtitle");
        flow_c=puppy_hud_color_node(spec,"flowColor",sub_c);
    }
    let ff=puppy_hud_font(puppy_hud_f_flow);
    let fy=hdr_h-16;
    if fy<48 {fy=hdr_h-12;}
    if flow_steps && j_kind(flow_steps)==3 {
        let cx=22;
        if m_len(flow_prefix) {
            puppy_ui_text_rgb(rgb,pw,hdr_h,cx,fy,flow_prefix,pw-22,ff,puppy_hud_cr(flow_c),puppy_hud_cg(flow_c),puppy_hud_cb(flow_c));
            cx=cx+puppy_ui_font_text_width(ff,flow_prefix)+12;
        }
        let step=pc_first(flow_steps);
        while step {
            if j_kind(step)==2 {
                let st=load64(step+8);
                puppy_ui_text_rgb(rgb,pw,hdr_h,cx,fy,st,pw-22,ff,puppy_hud_cr(flow_c),puppy_hud_cg(flow_c),puppy_hud_cb(flow_c));
                cx=cx+puppy_ui_font_text_width(ff,st)+10;
                if load64(step+24) {
                    puppy_hud_arrow_right(rgb,pw,hdr_h,cx,fy-4,puppy_hud_cr(badge_c),puppy_hud_cg(badge_c),puppy_hud_cb(badge_c));
                    cx=cx+28;
                }
            }
            step=load64(step+24);
        }
    }else if m_len(subtitle) {
        puppy_ui_text_rgb(rgb,pw,hdr_h,22,fy,subtitle,pw-22,ff,puppy_hud_cr(flow_c),puppy_hud_cg(flow_c),puppy_hud_cb(flow_c));
    }
    return puppy_hud_blit(rgb,pw,hdr_h,0,0,ph);
}

fn puppy_hud_draw_solid_strip(sx,sy,sw,sh,ph,color) {
    if sw<1 || sh<1 {return 1;}
    let rgb=puppy_ui_framebuffer(sw*sh*4);
    if !rgb {return 0;}
    puppy_hud_fill(rgb,sw,sh,puppy_hud_cr(color),puppy_hud_cg(color),puppy_hud_cb(color));
    return puppy_hud_blit(rgb,sw,sh,sx,sy,ph);
}

fn puppy_hud_draw_pane_header(pane_spec,cx,cy,cw,hdr_h,ph,outer_c,card_c,border_c,div_c,title_c) {
    let rgb=puppy_ui_framebuffer(cw*hdr_h*4);
    if !rgb {return 0;}
    puppy_hud_fill(rgb,cw,hdr_h,puppy_hud_cr(outer_c),puppy_hud_cg(outer_c),puppy_hud_cb(outer_c));
    puppy_hud_rrect_card(rgb,cw,hdr_h,0,0,cw,hdr_h+12,9,
        puppy_hud_cr(card_c),puppy_hud_cg(card_c),puppy_hud_cb(card_c),
        puppy_hud_cr(border_c),puppy_hud_cg(border_c),puppy_hud_cb(border_c));
    puppy_ui_rect(rgb,cw,hdr_h,1,hdr_h-1,cw-2,1,puppy_hud_cr(div_c),puppy_hud_cg(div_c),puppy_hud_cb(div_c));
    let title=j_string(pane_spec,"title");
    if m_len(title) {
        let pf=puppy_hud_font(puppy_hud_f_pane);
        puppy_ui_text_rgb(rgb,cw,hdr_h,14,20,title,cw-14,pf,puppy_hud_cr(title_c),puppy_hud_cg(title_c),puppy_hud_cb(title_c));
    }
    return puppy_hud_blit(rgb,cw,hdr_h,cx,cy,ph);
}

fn puppy_hud_draw_pane_footer(pane_spec,cx,cy,cw,ftr_h,ph,outer_c,card_c,border_c,div_c,text_c,muted_c) {
    let rgb=puppy_ui_framebuffer(cw*ftr_h*4);
    if !rgb {return 0;}
    puppy_hud_fill(rgb,cw,ftr_h,puppy_hud_cr(outer_c),puppy_hud_cg(outer_c),puppy_hud_cb(outer_c));
    puppy_hud_rrect_card(rgb,cw,ftr_h,0,-12,cw,ftr_h+12,9,
        puppy_hud_cr(card_c),puppy_hud_cg(card_c),puppy_hud_cb(card_c),
        puppy_hud_cr(border_c),puppy_hud_cg(border_c),puppy_hud_cb(border_c));
    puppy_ui_rect(rgb,cw,ftr_h,1,0,cw-2,1,puppy_hud_cr(div_c),puppy_hud_cg(div_c),puppy_hud_cb(div_c));
    let lf=puppy_hud_font(puppy_hud_f_legend);
    let legend=j_get(pane_spec,"legend");
    if legend && j_kind(legend)==3 {
        let lx=10;let ly=9;
        let item=pc_first(legend);
        while item {
            let lbl=j_string(item,"label");
            let col=puppy_hud_color_node(item,"color",0x66ad94);
            if m_len(lbl) && lx<cw-24 {
                puppy_hud_rrect(rgb,cw,ftr_h,lx,ly,10,10,2,puppy_hud_cr(col),puppy_hud_cg(col),puppy_hud_cb(col));
                puppy_ui_text_rgb(rgb,cw,ftr_h,lx+14,ly+9,lbl,cw-8,lf,puppy_hud_cr(text_c),puppy_hud_cg(text_c),puppy_hud_cb(text_c));
                lx=lx+14+puppy_ui_font_text_width(lf,lbl)+9;
            }
            item=load64(item+24);
        }
    }else {
        let fl=j_string(pane_spec,"footerLeft");
        let fr=j_string(pane_spec,"footerRight");
        if m_len(fl) {
            puppy_ui_text_rgb(rgb,cw,ftr_h,14,18,fl,cw-14,lf,puppy_hud_cr(text_c),puppy_hud_cg(text_c),puppy_hud_cb(text_c));
        }
        if m_len(fr) {
            let rw=puppy_ui_font_text_width(lf,fr);
            let rx=cw-14-rw;if rx<14 {rx=14;}
            puppy_ui_text_rgb(rgb,cw,ftr_h,rx,18,fr,cw-10,lf,puppy_hud_cr(muted_c),puppy_hud_cg(muted_c),puppy_hud_cb(muted_c));
        }
    }
    return puppy_hud_blit(rgb,cw,ftr_h,cx,cy,ph);
}

fn puppy_hud_draw_telemetry(spec,primary_mini,pw,ftr_h,ph,outer_c,card_c,border_c,title_c,muted_c,theme_dark) {
    let items=j_get(spec,"telemetry");
    let count=cg_j_count(items);
    let rgb=puppy_ui_framebuffer(pw*ftr_h*4);
    if !rgb {return 0;}
    puppy_hud_fill(rgb,pw,ftr_h,puppy_hud_cr(outer_c),puppy_hud_cg(outer_c),puppy_hud_cb(outer_c));
    if count<=0 {return puppy_hud_blit(rgb,pw,ftr_h,0,ph-ftr_h,ph);}

    let mx=18;let gx=12;
    let cw=(pw-mx*2-(count-1)*gx)/count;
    let ch=ftr_h-10;
    if ch<64 {ch=ftr_h-4;}
    let cy=0;
    let f_lbl=puppy_hud_font(puppy_hud_f_mlbl);
    let f_val=puppy_hud_font(puppy_hud_f_mval);
    let f_sub=puppy_hud_font(puppy_hud_f_msub);

    let it=pc_first(items);let idx=0;
    while it && idx<count {
        let cx=mx+idx*(cw+gx);
        let accent=puppy_hud_color_node(it,"accent",0xd69116);
        let track_def=0xf0ebe0;if theme_dark {track_def=0x28353c;}
        let track_bg=puppy_hud_color_node(it,"trackBg",track_def);
        puppy_hud_rrect_card(rgb,pw,ftr_h,cx,cy,cw,ch,10,
            puppy_hud_cr(card_c),puppy_hud_cg(card_c),puppy_hud_cb(card_c),
            puppy_hud_cr(border_c),puppy_hud_cg(border_c),puppy_hud_cb(border_c));
        puppy_hud_rrect(rgb,pw,ftr_h,cx+3,cy+10,5,ch-20,2,
            puppy_hud_cr(accent),puppy_hud_cg(accent),puppy_hud_cb(accent));

        let lbl=j_string(it,"title");
        if m_len(lbl) {
            puppy_ui_text_rgb(rgb,pw,ftr_h,cx+16,cy+19,lbl,cx+cw-10,f_lbl,
                puppy_hud_cr(muted_c),puppy_hud_cg(muted_c),puppy_hud_cb(muted_c));
        }

        let val_nm=0;
        let mid=j_string(it,"mateId");let channel=j_string(it,"channel");
        if m_len(channel) {
            let row=primary_mini;let corner=j_string(it,"corner");
            if m_len(corner) {row=j_get(j_get(primary_mini,"wheels"),corner);}
            else if m_len(channel)>4 && m_eq(m_slice(channel,4),"eps.") {
                row=j_get(primary_mini,"eps");channel=channel+4;
            }
            let value=j_get(row,channel);
            if j_kind(value)!=1 && j_kind(value)!=6 {return cg_fail("Missing numeric vehicle HUD channel");}
            val_nm=pc_serial_number(value,6,1000000,100000000);
            if cg_error {return 0;}
        }else if primary_mini && m_len(mid) {
            val_nm=puppy_couplings_get_deg_nm(primary_mini,mid);
        }
        let dec=1;if j_get(it,"decimals") {dec=puppy_limit(j_integer(it,"decimals"),0,3);}
        let unit=j_string(it,"unit");if !m_len(unit) {unit="°";}
        let show_sign=!m_len(channel) || j_value(j_get(it,"showSign"));
        let val_str=m_cat(puppy_hud_fmt_fixed(val_nm,dec,show_sign),unit);
        while m_len(val_str)<9 {val_str=m_cat(val_str," ");}
        let extra="";
        if j_value(j_get(it,"showTurns")) {
            let t_nm=val_nm/360;
            let t_str=puppy_hud_fmt_fixed(t_nm,2,0);
            let tsuf=j_string(it,"turnsSuffix");if !m_len(tsuf) {tsuf="turns";}
            extra=m_cat("(",m_cat(t_str,m_cat(" ",m_cat(tsuf,")"))));
        }else if m_len(j_string(it,"valueSuffix")) {
            extra=j_string(it,"valueSuffix");
        }
        let disp=val_str;
        if m_len(extra) {disp=m_cat(val_str,m_cat(" ",extra));}
        let val_c=0x131b26;if theme_dark {val_c=0xf2f6f9;}
        puppy_ui_text_rgb(rgb,pw,ftr_h,cx+16,cy+44,disp,cx+cw-10,f_val,
            puppy_hud_cr(val_c),puppy_hud_cg(val_c),puppy_hud_cb(val_c));

        // Progress bar mapped across [min, max]
        let min_nm=0;let max_nm=360000000;
        if j_get(it,"min") {min_nm=pc_serial_number(j_get(it,"min"),6,1000000,100000000);}
        if j_get(it,"max") {max_nm=pc_serial_number(j_get(it,"max"),6,1000000,100000000);}
        if cg_error {return 0;}
        let span=max_nm-min_nm;
        let bx=cx+16;let by=cy+55;let bw=cw-32;let bh=11;
        puppy_hud_rrect(rgb,pw,ftr_h,bx,by,bw,bh,5,
            puppy_hud_cr(track_bg),puppy_hud_cg(track_bg),puppy_hud_cb(track_bg));
        let fill_w=0;
        if span>0 {
            let num=val_nm-min_nm;
            if num<0 {num=0;}
            if num>span {num=span;}
            fill_w=num*bw/span;
        }else if span<0 {
            let num=min_nm-val_nm;
            let aspan=-span;
            if num<0 {num=0;}
            if num>aspan {num=aspan;}
            fill_w=num*bw/aspan;
        }
        if fill_w>=4 {
            puppy_hud_rrect(rgb,pw,ftr_h,bx,by,fill_w,bh,5,
                puppy_hud_cr(accent),puppy_hud_cg(accent),puppy_hud_cb(accent));
        }
        let mid_tick_c=0x96a2b2;if theme_dark {mid_tick_c=0x586d78;}
        puppy_ui_rect(rgb,pw,ftr_h,bx+bw/2,by-2,1,bh+4,
            puppy_hud_cr(mid_tick_c),puppy_hud_cg(mid_tick_c),puppy_hud_cb(mid_tick_c));

        let sub=j_string(it,"subtitle");
        if m_len(sub) {
            puppy_ui_text_rgb(rgb,pw,ftr_h,cx+16,cy+83,sub,cx+cw-10,f_sub,
                puppy_hud_cr(muted_c),puppy_hud_cg(muted_c),puppy_hud_cb(muted_c));
        }
        it=load64(it+24);idx=idx+1;
    }
    return puppy_hud_blit(rgb,pw,ftr_h,0,ph-ftr_h,ph);
}

fn puppy_hud_pane_has_footer(pane_spec) {
    let leg=j_get(pane_spec,"legend");
    if leg && j_kind(leg)==3 && cg_j_count(leg)>0 {return 1;}
    if m_len(j_string(pane_spec,"footerLeft")) || m_len(j_string(pane_spec,"footerRight")) {return 1;}
    return 0;
}

fn puppy_hud_draw_frame(spec,panes,pane_count,seg,primary_mini,do_swap) {
    if !puppy_hud_ensure_resources() {return 0;}
    let window=load64(puppy_device);
    let pw=gui_pixel_width(window);let ph=gui_pixel_height(window);
    if pw<120 || ph<120 || pane_count<=0 {return 0;}

    let theme_dark=m_eq(j_string(spec,"theme"),"dark");
    let outer_c=0xf2f5fa;let card_c=0xffffff;let border_c=0xd2dbe6;let div_c=0xe6ebf2;
    let bg3d_c=0xeef1f5;let title_c=0x1e2938;let text_c=0x263140;let muted_c=0x566274;
    if theme_dark {
        outer_c=0x141d21;card_c=0x1b262c;border_c=0x32434c;div_c=0x28363e;
        bg3d_c=0x141d21;title_c=0xecf1f5;text_c=0xd6e1e8;muted_c=0x90a3b0;
    }

    let hdr_h=76;
    if j_get(spec,"headerHeight") {hdr_h=puppy_limit(j_integer(spec,"headerHeight"),44,140);}
    let has_tel=cg_j_count(j_get(spec,"telemetry"))>0;
    let ftr_h=12;if has_tel {ftr_h=104;}
    if j_get(spec,"footerHeight") {ftr_h=puppy_limit(j_integer(spec,"footerHeight"),8,180);}

    let mx=18;let gx=12;let gy=8;
    let cy0=hdr_h+gy;let cy1=ph-ftr_h-gy;
    let card_h=cy1-cy0;
    if card_h<80 {return 0;}
    let cw=(pw-mx*2-(pane_count-1)*gx)/pane_count;
    if cw<80 {return 0;}

    // Clear full framebuffer with theme 3D studio background.
    if !render_begin(puppy_device,0,pw,ph) {return 0;}
    render_clear_color(puppy_device,puppy_hud_cr(bg3d_c),puppy_hud_cg(bg3d_c),puppy_hud_cb(bg3d_c),255);

    // Draw each 3D pane into its dedicated sub-viewport.
    let k=0;
    while k<pane_count {
        let p=panes+k*256;
        let ps=load64(p+120);
        let phdr_h=30;
        let pftr_h=0;if puppy_hud_pane_has_footer(ps) {pftr_h=28;}
        let cx=mx+k*(cw+gx);
        let vx=cx+1;let vy=cy0+phdr_h;let vw=cw-2;let vh=card_h-phdr_h-pftr_h-1;
        if vw>4 && vh>4 {
            let orb=load64(p+16);
            render_orbit_sync_view(orb,puppy_view,vw,vh);
            render_viewport(puppy_device,vx,ph-(vy+vh),vw,vh);
            render_studio_bind_view(puppy_material,puppy_view,render_orbit_radius(orb),0,0);
            render_studio_set_motion(puppy_material,0,0,0,0);
            render_studio_set_selection(puppy_material,0,0);
            let surf=load64(p+8);
            if load64(p+104) {
                let vr=load64(p+88);let vc=load64(p+96);let ri=0;
                while ri<vc {
                    let rf=load64(vr+ri*16);let rc=load64(vr+ri*16+8);
                    if rc>0 {render_studio_draw(puppy_device,puppy_material,surf,4,rf,rc);}
                    ri=ri+1;
                }
            }else {
                render_studio_draw(puppy_device,puppy_material,surf,4,0,load64(p+40));
            }
            if load64(p+176) && j_value(j_get(ps,"contactPads")) {
                if !veh_render_pads(load64(load64(p+176)+VH_SOLVER)) {return 0;}
            }
        }
        k=k+1;
    }

    // Draw 2D HUD background framing strips & borders (disjoint from 3D rects).
    puppy_hud_draw_header(spec,seg,pw,hdr_h,ph,theme_dark);
    puppy_hud_draw_solid_strip(0,hdr_h,pw,gy,ph,outer_c);
    puppy_hud_draw_solid_strip(0,cy1,pw,gy,ph,outer_c);
    puppy_hud_draw_solid_strip(0,cy0,mx,card_h,ph,outer_c);
    let last_x1=mx+(pane_count-1)*(cw+gx)+cw;
    if last_x1<pw {puppy_hud_draw_solid_strip(last_x1,cy0,pw-last_x1,card_h,ph,outer_c);}
    k=0;
    while k<pane_count {
        let p=panes+k*256;
        let ps=load64(p+120);
        let phdr_h=30;
        let pftr_h=0;if puppy_hud_pane_has_footer(ps) {pftr_h=28;}
        let cx=mx+k*(cw+gx);
        let vy=cy0+phdr_h;let vh=card_h-phdr_h-pftr_h;
        if vh>0 {
            puppy_hud_draw_solid_strip(cx,vy,1,vh,ph,border_c);
            puppy_hud_draw_solid_strip(cx+cw-1,vy,1,vh,ph,border_c);
        }
        if k+1<pane_count {
            puppy_hud_draw_solid_strip(cx+cw,cy0,gx,card_h,ph,outer_c);
        }
        puppy_hud_draw_pane_header(ps,cx,cy0,cw,phdr_h,ph,outer_c,card_c,border_c,div_c,title_c);
        if pftr_h>0 {
            puppy_hud_draw_pane_footer(ps,cx,cy1-pftr_h,cw,pftr_h,ph,outer_c,card_c,border_c,div_c,text_c,muted_c);
        }
        k=k+1;
    }

    if has_tel {
        if !puppy_hud_draw_telemetry(spec,primary_mini,pw,ftr_h,ph,outer_c,card_c,border_c,title_c,muted_c,theme_dark) {return 0;}
    }else {
        puppy_hud_draw_solid_strip(0,ph-ftr_h,pw,ftr_h,ph,outer_c);
    }

    render_viewport(puppy_device,0,0,pw,ph);
    return puppy_finish_frame(window,do_swap);
}

fn puppy_hud_build_panes(project,spec,base_dir,out_count_ptr) {
    let panes_arr=j_get(spec,"panes");
    let count=0;
    if panes_arr && j_kind(panes_arr)==3 {count=cg_j_count(panes_arr);}
    if count>4 {count=4;}
    let synth=0;
    if count<=0 {
        synth=j_array();
        let p0=j_object();
        j_add(synth,0,p0);
        panes_arr=synth;
        count=1;
    }
    let panes=alloc(count*256);
    if panes<=0 {return 0;}
    gui__zero(panes,count*256);
    let ps=pc_first(panes_arr);let i=0;
    while ps && i<count {
        if !puppy_hud_init_pane(panes+i*256,project,ps,spec,base_dir) {
            puppy_hud_free_panes(panes,i+1);
            return 0;
        }
        ps=load64(ps+24);i=i+1;
    }
    store64(out_count_ptr,count);
    return panes;
}

fn puppy_hud_pick_segment_for_ms(spec,at_ms) {
    let tl=j_get(spec,"timeline");
    if !tl || j_kind(tl)!=3 {return 0;}
    // Prefer exact hold checkpoints (e.g. peak atMs=4000) over sweep ranges containing the endpoint.
    let seg=pc_first(tl);
    while seg {
        if j_get(seg,"atMs") && at_ms==puppy_motion_num_ms(seg,"atMs") {return seg;}
        seg=load64(seg+24);
    }
    seg=pc_first(tl);
    while seg {
        if !j_get(seg,"atMs") {
            let a=puppy_motion_num_ms(seg,"fromMs");
            let b=puppy_motion_num_ms(seg,"toMs");
            if (a<=b && at_ms>=a && at_ms<=b) {return seg;}
        }
        seg=load64(seg+24);
    }
    return pc_first(tl);
}

fn puppy_hud_restore_primary_surface(project) {
    if puppy_last_gpu_buf && puppy_last_gpu_verts>0 && puppy_surface {
        render_mesh_upload(puppy_surface,puppy_last_gpu_buf,puppy_last_gpu_verts,0x88e4);
    }
    return 1;
}

fn puppy_hud_render_still(project,req,out_path) {
    let out_base=m_take(8);
    let spec=puppy_hud_load_spec(j_string(req,"hud"),out_base);
    if !spec {return puppy_live_err("Invalid --hud JSON spec or unreadable file");}
    let base_dir=load64(out_base);
    let out_cnt=m_take(8);
    let panes=puppy_hud_build_panes(project,spec,base_dir,out_cnt);
    if !panes {return puppy_live_err(cg_error);}
    let pane_count=load64(out_cnt);

    let at_ms=0;
    if j_get(req,"at_ms") {at_ms=puppy_limit(j_integer(req,"at_ms"),0,100000000);}
    else if j_get(spec,"atMs") {at_ms=puppy_limit(j_integer(spec,"atMs"),0,100000000);}
    let seg=puppy_hud_pick_segment_for_ms(spec,at_ms);

    let primary_mini=0;let out_m=m_take(8);let i=0;
    while i<pane_count {
        store64(out_m,0);
        if !puppy_hud_pose_pane(panes+i*256,at_ms,out_m) {
            puppy_hud_free_panes(panes,pane_count);
            puppy_hud_restore_primary_surface(project);
            return puppy_live_err("Failed to pose HUD pane");
        }
        if i==0 && load64(out_m) {primary_mini=load64(out_m);}
        i=i+1;
    }

    let ok=puppy_hud_draw_frame(spec,panes,pane_count,seg,primary_mini,0);
    if ok {ok=puppy_live_capture_png(out_path);}
    puppy_hud_free_panes(panes,pane_count);
    puppy_hud_restore_primary_surface(project);
    if !ok {if cg_error {return puppy_live_err(cg_error);}return puppy_live_err("Failed to capture HUD PNG");}
    let out=puppy_live_ok();
    cg_j_text(out,"path",out_path);
    cg_j_int(out,"width",puppy_last_shot_w);
    cg_j_int(out,"height",puppy_last_shot_h);
    cg_j_int(out,"atMs",at_ms);
    return out;
}

fn puppy_hud_record_frames(project,req) {
    let out_path=j_string(req,"out");
    if !m_len(out_path) {return puppy_live_err("Missing 'out' path");}
    let out_base=m_take(8);
    let spec=puppy_hud_load_spec(j_string(req,"hud"),out_base);
    if !spec {return puppy_live_err("Invalid --hud JSON spec or unreadable file");}
    let base_dir=load64(out_base);
    let out_cnt=m_take(8);
    let panes=puppy_hud_build_panes(project,spec,base_dir,out_cnt);
    if !panes {return puppy_live_err(cg_error);}
    let pane_count=load64(out_cnt);

    let tl=j_get(spec,"timeline");
    let has_tl=tl && j_kind(tl)==3 && cg_j_count(tl)>0;
    let fps=24;if has_tl {fps=30;}
    if j_get(spec,"fps") {fps=puppy_limit(j_integer(spec,"fps"),1,60);}
    if j_get(req,"fps") {fps=puppy_limit(j_integer(req,"fps"),1,60);}
    let gif_fps=0;if j_get(spec,"gifFps") {gif_fps=puppy_limit(j_integer(spec,"gifFps"),1,60);}
    let gif_w=0;if j_get(spec,"gifWidth") {gif_w=puppy_limit(j_integer(spec,"gifWidth"),64,2048);}

    let default_dur=load64(panes+112);if default_dur<=0 {default_dur=1000;}
    if !has_tl {
        let frames=36;
        if j_get(spec,"frames") {frames=puppy_limit(j_integer(spec,"frames"),2,1200);}
        if j_get(req,"frames") {frames=puppy_limit(j_integer(req,"frames"),2,1200);}
        tl=j_array();
        let s0=j_object();
        cg_j_int(s0,"fromMs",0);cg_j_int(s0,"toMs",default_dur);cg_j_int(s0,"frames",frames);
        j_add(tl,0,s0);
    }

    let is_video=puppy_capture_ends_with(out_path,".gif") || puppy_capture_ends_with(out_path,".mp4") || puppy_capture_ends_with(out_path,".webm");
    let frame_dir=out_path;
    if is_video {frame_dir=m_cat("/tmp/puppycad-hud-",m_int(syscall(39,0,0,0,0,0,0)));}
    syscall(83,frame_dir,493,0,0,0,0);

    let ok=1;let total=0;let max_frames=1200;
    let seg=pc_first(tl);
    while seg && ok && total<max_frames {
        let sframes=1;
        if j_get(seg,"frames") {sframes=puppy_limit(j_integer(seg,"frames"),1,max_frames);}
        let is_hold=j_get(seg,"atMs")!=0;
        let a=0;let b=0;
        if is_hold {a=puppy_motion_num_ms(seg,"atMs");b=a;}
        else {a=puppy_motion_num_ms(seg,"fromMs");b=puppy_motion_num_ms(seg,"toMs");}
        let si=0;
        while si<sframes && ok && total<max_frames {
            let t_ms=a;
            if !is_hold && sframes>1 {t_ms=a+(b-a)*si/(sframes-1);}
            let frame_mark=m_mark();cg_begin();
            let primary_mini=0;let out_m=m_take(8);let pi=0;
            while pi<pane_count && ok {
                store64(out_m,0);
                if !puppy_hud_pose_pane(panes+pi*256,t_ms,out_m) {ok=0;}
                if pi==0 && load64(out_m) {primary_mini=load64(out_m);}
                pi=pi+1;
            }
            if ok {ok=puppy_hud_draw_frame(spec,panes,pane_count,seg,primary_mini,0);}
            if ok {
                let fpath=m_cat(frame_dir,m_cat("/frame-",m_cat(puppy_capture_pad4(total),".png")));
                if !puppy_live_capture_png(fpath) {ok=0;}
            }
            m_reset(frame_mark);cg_begin();
            si=si+1;total=total+1;
        }
        seg=load64(seg+24);
    }

    puppy_hud_free_panes(panes,pane_count);
    puppy_hud_restore_primary_surface(project);

    if !ok {
        if is_video {
            let di=0;while di<total {syscall(87,m_cat(frame_dir,m_cat("/frame-",m_cat(puppy_capture_pad4(di),".png"))),0,0,0,0,0);di=di+1;}
            syscall(84,frame_dir,0,0,0,0,0);
        }
        return puppy_live_err("Failed to capture HUD animation frame");
    }

    if is_video {
        let pat=m_cat(frame_dir,"/frame-%04d.png");
        let enc_ok=puppy_capture_exec_ffmpeg_opts(pat,out_path,fps,gif_fps,gif_w);
        let di=0;while di<total {syscall(87,m_cat(frame_dir,m_cat("/frame-",m_cat(puppy_capture_pad4(di),".png"))),0,0,0,0,0);di=di+1;}
        syscall(84,frame_dir,0,0,0,0,0);
        if !enc_ok {return puppy_live_err("ffmpeg encoding failed (check /usr/bin/ffmpeg and output format)");}
    }

    let out=puppy_live_ok();
    cg_j_text(out,"path",out_path);
    cg_j_int(out,"frames",total);
    cg_j_int(out,"fps",fps);
    cg_j_int(out,"width",puppy_last_shot_w);
    cg_j_int(out,"height",puppy_last_shot_h);
    return out;
}
