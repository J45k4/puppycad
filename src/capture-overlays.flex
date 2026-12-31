// GUI-free 3D capture overlays (floor grid, 3D bounding-box dimensions, plane/sketch overrides)
// and turntable / motion-clip frame recording.

global puppy_capture_clean=0;
global puppy_capture_planes=-1;
global puppy_capture_sketches=-1;
global puppy_capture_grid=0;
global puppy_capture_dims=0;
global puppy_capture_grid_mesh=0;
global puppy_capture_dim_mesh=0;
global puppy_capture_dim_tex=0;

fn puppy_capture_close() {
    if puppy_capture_grid_mesh {render_mesh_close(puppy_capture_grid_mesh);puppy_capture_grid_mesh=0;}
    if puppy_capture_dim_mesh {render_mesh_close(puppy_capture_dim_mesh);puppy_capture_dim_mesh=0;}
    puppy_capture_dim_tex=0;
    puppy_hud_close();
    return 1;
}

fn puppy_capture_set_opts(clean,studio,planes,grid,sketches,dims) {
    puppy_capture_clean=clean!=0;
    puppy_capture_studio=studio!=0;
    puppy_capture_planes=planes;
    puppy_capture_grid=grid!=0;
    puppy_capture_sketches=sketches;
    puppy_capture_dims=dims!=0;
    return 1;
}

fn puppy_capture_reset_opts() {
    puppy_capture_clean=0;
    puppy_capture_studio= -1;
    puppy_capture_planes=-1;
    puppy_capture_grid=0;
    puppy_capture_sketches=-1;
    puppy_capture_dims=0;
    return 1;
}

fn puppy_capture_apply_json(req) {
    if !req {return 1;}
    if j_get(req,"clean") {puppy_capture_clean=j_value(j_get(req,"clean"))!=0;}
    if j_get(req,"studio") {puppy_capture_studio=j_value(j_get(req,"studio"))!=0;}
    if j_get(req,"planes") {
        if j_value(j_get(req,"planes")) {puppy_capture_planes=1;}else {puppy_capture_planes=0;}
    }
    if j_get(req,"grid") {puppy_capture_grid=j_value(j_get(req,"grid"))!=0;}
    if j_get(req,"sketches") {
        if j_value(j_get(req,"sketches")) {puppy_capture_sketches=1;}else {puppy_capture_sketches=0;}
    }
    if j_get(req,"dimensions") {puppy_capture_dims=j_value(j_get(req,"dimensions"))!=0;}
    else if j_get(req,"dims") {puppy_capture_dims=j_value(j_get(req,"dims"))!=0;}
    return 1;
}

fn puppy_capture_emit_seg(buf,at,ax,ay,az,bx,by,bz,r,g,b) {
    let p=buf+at;
    render_float(p,ax,1000000000);render_float(p+4,ay,1000000000);render_float(p+8,az,1000000000);
    store8(p+12,r);store8(p+13,g);store8(p+14,b);store8(p+15,255);
    p=p+16;
    render_float(p,bx,1000000000);render_float(p+4,by,1000000000);render_float(p+8,bz,1000000000);
    store8(p+12,r);store8(p+13,g);store8(p+14,b);store8(p+15,255);
    return at+32;
}

fn puppy_capture_draw_grid() {
    if !puppy_capture_grid {return 1;}
    if !puppy_capture_grid_mesh {
        puppy_capture_grid_mesh=puppy_colored_mesh();
        if !puppy_capture_grid_mesh {return 0;}
    }
    let z_nm=0;let cx_mm=0;let cy_mm=0;
    if !puppy_empty && puppy_mesh_bounds {
        z_nm=load64(puppy_mesh_bounds+16);
        cx_mm=(load64(puppy_mesh_bounds)+load64(puppy_mesh_bounds+24))/2000000;
        cy_mm=(load64(puppy_mesh_bounds+8)+load64(puppy_mesh_bounds+32))/2000000;
    }
    let rad=puppy_radius_mm();
    let step_mm=10;
    if rad>40 {step_mm=25;}
    if rad>120 {step_mm=50;}
    if rad>300 {step_mm=100;}
    if rad<12 {step_mm=5;}
    let cells=puppy_limit((rad*2+step_mm-1)/step_mm,6,20);
    let maj=step_mm*5;
    let ox_mm=(cx_mm/maj)*maj;let oy_mm=(cy_mm/maj)*maj;
    if rad>=80 {ox_mm=0;oy_mm=0;cells=22;}
    let half_nm=cells*step_mm*1000000;
    let ox_nm=ox_mm*1000000;let oy_nm=oy_mm*1000000;
    let x0=ox_nm-half_nm;let x1=ox_nm+half_nm;
    let y0=oy_nm-half_nm;let y1=oy_nm+half_nm;
    let total_lines=(cells*2+1)*2+2;
    let buf=m_take(total_lines*32);
    let at=0;
    let mr=42;let mg=58;let mb=64;
    let jr=66;let jg=92;let jb=102;
    let xr=170;let xg=76;let xb=76;
    let yr=76;let yg=160;let yb=100;
    if puppy_background_light() {
        mr=206;mg=213;mb=221;
        jr=166;jg=177;jb=190;
        xr=188;xg=76;xb=76;
        yr=62;yg=146;yb=92;
    }
    let i=-cells;
    while i<=cells {
        let is_maj=(i%5)==0;
        let r=mr;let g=mg;let b=mb;
        if is_maj {r=jr;g=jg;b=jb;}
        let pos_x=ox_nm+i*step_mm*1000000;
        let pos_y=oy_nm+i*step_mm*1000000;
        if pos_x!=0 {at=puppy_capture_emit_seg(buf,at,pos_x,y0,z_nm,pos_x,y1,z_nm,r,g,b);}
        if pos_y!=0 {at=puppy_capture_emit_seg(buf,at,x0,pos_y,z_nm,x1,pos_y,z_nm,r,g,b);}
        i=i+1;
    }
    if x0<=0 && x1>=0 {at=puppy_capture_emit_seg(buf,at,0,y0,z_nm,0,y1,z_nm,yr,yg,yb);}
    if y0<=0 && y1>=0 {at=puppy_capture_emit_seg(buf,at,x0,0,z_nm,x1,0,z_nm,xr,xg,xb);}
    let verts=at/16;
    if !verts {return 1;}
    if !render_mesh_upload(puppy_capture_grid_mesh,buf,verts,0x88e8) {return 0;}
    render_depth_lequal(puppy_device,1);
    let ok=puppy_draw_wire(puppy_capture_grid_mesh,1,1,0,verts);
    render_depth_lequal(puppy_device,0);
    return ok;
}

fn puppy_capture_draw_dims_3d() {
    if !puppy_capture_dims || puppy_empty || !puppy_mesh_bounds {return 1;}
    if !puppy_capture_dim_mesh {
        puppy_capture_dim_mesh=puppy_colored_mesh();
        if !puppy_capture_dim_mesh {return 0;}
    }
    let x0=load64(puppy_mesh_bounds);let y0=load64(puppy_mesh_bounds+8);let z0=load64(puppy_mesh_bounds+16);
    let x1=load64(puppy_mesh_bounds+24);let y1=load64(puppy_mesh_bounds+32);let z1=load64(puppy_mesh_bounds+40);
    let dx=x1-x0;let dy=y1-y0;let dz=z1-z0;
    let off=puppy_limit(puppy_radius_mm()*180000,4000000,30000000);
    let tk=off/4;
    let r=120;let g=210;let b=232;
    if puppy_background_light() {r=34;g=86;b=108;}
    let buf=m_take(20*32);
    let at=0;
    if dx>0 {
        let yd=y0-off;
        at=puppy_capture_emit_seg(buf,at,x0,yd,z0,x1,yd,z0,r,g,b);
        at=puppy_capture_emit_seg(buf,at,x0,y0,z0,x0,yd-tk,z0,r,g,b);
        at=puppy_capture_emit_seg(buf,at,x1,y0,z0,x1,yd-tk,z0,r,g,b);
    }
    if dy>0 {
        let xd=x1+off;
        at=puppy_capture_emit_seg(buf,at,xd,y0,z0,xd,y1,z0,r,g,b);
        at=puppy_capture_emit_seg(buf,at,x1,y0,z0,xd+tk,y0,z0,r,g,b);
        at=puppy_capture_emit_seg(buf,at,x1,y1,z0,xd+tk,y1,z0,r,g,b);
    }
    if dz>0 {
        let xd=x1+off;let yd=y1;
        at=puppy_capture_emit_seg(buf,at,xd,yd,z0,xd,yd,z1,r,g,b);
        at=puppy_capture_emit_seg(buf,at,x1,yd,z0,xd+tk,yd,z0,r,g,b);
        at=puppy_capture_emit_seg(buf,at,x1,yd,z1,xd+tk,yd,z1,r,g,b);
    }
    let verts=at/16;
    if !verts {return 1;}
    if !render_mesh_upload(puppy_capture_dim_mesh,buf,verts,0x88e8) {return 0;}
    return puppy_draw_wire(puppy_capture_dim_mesh,2,1,0,verts);
}

fn puppy_capture_project_pt(px_nm,py_nm,pz_nm,eye,distance,w,h,out_xy) {
    if !puppy_sync_view(w,h) {return 0;}
    let xyd=m_take(24);
    if !render_view_project_nm(puppy_view,px_nm,py_nm,pz_nm,xyd) {return 0;}
    store64(out_xy,load64(xyd));store64(out_xy+8,load64(xyd+8));
    return 1;
}

fn puppy_capture_draw_dim_badge(pw,ph,win_w,win_h,cx,cy,text) {
    if !puppy_capture_dim_tex {
        puppy_capture_dim_tex=render_rgba_texture(puppy_device);
        if !puppy_capture_dim_tex {return 0;}
    }
    let bw=puppy_limit(puppy_toolbar_text_width(text)+14,40,win_w-16);
    let bh=22;
    let bx=puppy_limit(cx-bw/2,8,win_w-bw-8);
    let by=puppy_limit(cy-bh/2,8,win_h-bh-8);
    let rgb=puppy_ui_framebuffer(bw*bh*4);
    if !rgb {return 0;}
    puppy_ui_rect(rgb,bw,bh,0,0,bw,bh,74,148,176);
    puppy_ui_rect(rgb,bw,bh,1,1,bw-2,bh-2,24,38,44);
    puppy_ui_text(rgb,bw,bh,7,16,text,bw-5);
    puppy_ui_upload(puppy_capture_dim_tex,rgb,bw,bh);
    let x0=bx*pw/win_w;let x1=(bx+bw)*pw/win_w;
    let y0=ph-(by+bh)*ph/win_h;let y1=ph-by*ph/win_h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_capture_dim_tex,x0,y0,x1-x0,y1-y0);
}

fn puppy_capture_draw_dims_badges(pw,ph,eye,distance) {
    if !puppy_capture_dims || puppy_empty || !puppy_mesh_bounds {return 1;}
    if !puppy_toolbar_quad || !puppy_toolbar_font {return 1;}
    let window=load64(puppy_device);
    let win_w=gui_width(window);let win_h=gui_height(window);
    if win_w<120 || win_h<120 || pw<1 || ph<1 {return 1;}
    let x0=load64(puppy_mesh_bounds);let y0=load64(puppy_mesh_bounds+8);let z0=load64(puppy_mesh_bounds+16);
    let x1=load64(puppy_mesh_bounds+24);let y1=load64(puppy_mesh_bounds+32);let z1=load64(puppy_mesh_bounds+40);
    let dx=x1-x0;let dy=y1-y0;let dz=z1-z0;
    let off=puppy_limit(puppy_radius_mm()*180000,4000000,30000000);
    let xy=m_take(16);
    if dx>0 && puppy_capture_project_pt((x0+x1)/2,y0-off,z0,eye,distance,win_w,win_h,xy) {
        let lbl=m_cat("X ",m_cat(puppy_display_number(dx)," mm"));
        puppy_capture_draw_dim_badge(pw,ph,win_w,win_h,load64(xy),load64(xy+8),lbl);
    }
    if dy>0 && puppy_capture_project_pt(x1+off,(y0+y1)/2,z0,eye,distance,win_w,win_h,xy) {
        let lbl=m_cat("Y ",m_cat(puppy_display_number(dy)," mm"));
        puppy_capture_draw_dim_badge(pw,ph,win_w,win_h,load64(xy),load64(xy+8),lbl);
    }
    if dz>0 && puppy_capture_project_pt(x1+off,y1,(z0+z1)/2,eye,distance,win_w,win_h,xy) {
        let lbl=m_cat("Z ",m_cat(puppy_display_number(dz)," mm"));
        puppy_capture_draw_dim_badge(pw,ph,win_w,win_h,load64(xy),load64(xy+8),lbl);
    }
    render_viewport(puppy_device,0,0,pw,ph);
    return 1;
}

fn puppy_capture_ends_with(s,suf) {
    let n=m_len(s);let k=m_len(suf);
    if n<k {return 0;}
    return m_eq(s+n-k,suf);
}

fn puppy_capture_pad4(n) {
    let s=m_int(n);
    while m_len(s)<4 {s=m_cat("0",s);}
    return s;
}

fn puppy_capture_exec_ffmpeg_opts(pattern,out_path,fps,gif_fps,gif_width) {
    let fps_str=m_int(fps);
    let is_gif=puppy_capture_ends_with(out_path,".gif");
    let is_webm=puppy_capture_ends_with(out_path,".webm");
    let pid=syscall(57,0,0,0,0,0,0);
    if pid<0 {return 0;}
    if pid==0 {
        let devnull=syscall(2,"/dev/null",2,0,0,0,0);
        if devnull>=0 {
            syscall(33,devnull,0,0,0,0,0);
            syscall(33,devnull,1,0,0,0,0);
            syscall(33,devnull,2,0,0,0,0);
            if devnull>2 {syscall(3,devnull,0,0,0,0,0);}
        }
        let argv=m_take(160);
        let i=0;
        store64(argv+i*8,"/usr/bin/ffmpeg");i=i+1;
        store64(argv+i*8,"-nostdin");i=i+1;
        store64(argv+i*8,"-y");i=i+1;
        store64(argv+i*8,"-framerate");i=i+1;
        store64(argv+i*8,fps_str);i=i+1;
        store64(argv+i*8,"-i");i=i+1;
        store64(argv+i*8,pattern);i=i+1;
        if is_gif {
            let vf="split[s0][s1];[s0]palettegen=max_colors=128[p];[s1][p]paletteuse=dither=bayer";
            if gif_fps>0 || gif_width>0 {
                let pre="";
                if gif_fps>0 {pre=m_cat("fps=",m_cat(m_int(gif_fps),","));}
                if gif_width>0 {pre=m_cat(pre,m_cat("scale=",m_cat(m_int(gif_width),":-1:flags=lanczos,")));}
                vf=m_cat(pre,"split[s0][s1];[s0]palettegen=max_colors=256:stats_mode=diff[p];[s1][p]paletteuse=dither=bayer:bayer_scale=3");
            }
            store64(argv+i*8,"-vf");i=i+1;
            store64(argv+i*8,vf);i=i+1;
        }else if is_webm {
            store64(argv+i*8,"-c:v");i=i+1;
            store64(argv+i*8,"libvpx");i=i+1;
            store64(argv+i*8,"-b:v");i=i+1;
            store64(argv+i*8,"2M");i=i+1;
        }else {
            store64(argv+i*8,"-c:v");i=i+1;
            store64(argv+i*8,"libx264");i=i+1;
            store64(argv+i*8,"-pix_fmt");i=i+1;
            store64(argv+i*8,"yuv420p");i=i+1;
            store64(argv+i*8,"-crf");i=i+1;
            store64(argv+i*8,"18");i=i+1;
            store64(argv+i*8,"-movflags");i=i+1;
            store64(argv+i*8,"+faststart");i=i+1;
        }
        store64(argv+i*8,out_path);i=i+1;
        store64(argv+i*8,0);
        let envp=m_take(8);store64(envp,0);
        syscall(59,"/usr/bin/ffmpeg",argv,envp,0,0,0);
        syscall(60,127,0,0,0,0,0);
        return 0;
    }
    let st=m_take(8);store64(st,0);
    if syscall(61,pid,st,0,0,0,0)<0 {return 0;}
    return gui__u32(st)==0;
}

fn puppy_capture_exec_ffmpeg(pattern,out_path,fps) {
    return puppy_capture_exec_ffmpeg_opts(pattern,out_path,fps,0,0);
}

fn puppy_capture_record_frames(project,req) {
    if j_get(req,"hud") && m_len(j_string(req,"hud")) {
        return puppy_hud_record_frames(project,req);
    }
    let out_path=j_string(req,"out");
    if !m_len(out_path) {return puppy_live_err("Missing 'out' path");}
    let frames=36;
    if j_get(req,"frames") {frames=puppy_limit(j_integer(req,"frames"),2,240);}
    let fps=24;
    if j_get(req,"fps") {fps=puppy_limit(j_integer(req,"fps"),1,60);}
    let anim_name=j_string(req,"animation");
    let clip=0;let dur=1000;
    if m_len(anim_name) && project && !cad_project_is_studio(project) {
        let item=cad_project_item(project);
        if item && m_eq(j_string(item,"type"),"assembly") {
            clip=puppy_motion_find_clip(j_get(item,"data"),anim_name);
            if !clip {return puppy_live_err(m_cat("Animation clip not found: ",anim_name));}
            dur=puppy_motion_num_ms(clip,"durationMs");
            if dur<=0 {dur=1000;}
        }
    }
    let yaw_span=360;
    if clip {yaw_span=0;}
    if j_get(req,"yaw_span") {yaw_span=j_integer(req,"yaw_span");}
    let is_video=puppy_capture_ends_with(out_path,".gif") || puppy_capture_ends_with(out_path,".mp4") || puppy_capture_ends_with(out_path,".webm");
    let frame_dir=out_path;
    if is_video {
        frame_dir=m_cat("/tmp/puppycad-rec-",m_int(syscall(39,0,0,0,0,0,0)));
    }
    syscall(83,frame_dir,493,0,0,0,0);

    // Save camera state before recording.
    let saved_cam=m_take(render_orbit_state_bytes());
    render_orbit_save(puppy_orbit,saved_cam);

    puppy_pcb3d_cam_sync(project);
    if !puppy_live_apply_camera(req) {
        render_orbit_load(puppy_orbit,saved_cam);
        return puppy_live_err(cg_error);
    }
    puppy_capture_clean=1;
    puppy_capture_apply_json(req);

    let start_basis=m_take(72);m_copy(start_basis,puppy_cam_basis,72);
    let step_yaw=yaw_span*1000/frames;
    let use_phys=(clip && m_eq(j_string(clip,"mode"),"physics")) || j_value(j_get(req,"physics"));
    let sim=0;
    if use_phys && !veh_is_clip(clip) {
        sim=puppy_phys_create(project,clip);
        if !sim {
            render_orbit_load(puppy_orbit,saved_cam);
            puppy_capture_reset_opts();
            return puppy_live_err("Failed to initialize assembly physics simulation");
        }
    }
    let saved_rig=0;
    if veh_is_clip(clip) {saved_rig=veh_capture_hold();}
    let failure="Failed to capture animation frame";
    let ok=1;let i=0;
    while i<frames && ok {
        if saved_rig {
            ok=veh_capture_frame(project,clip,dur*i/(frames-1),saved_rig);
            if !ok && veh_preview_error {failure=m_slice(veh_preview_error+24,m_len(veh_preview_error+24));}
        }else if sim {
            let t_ms=dur*i/(frames-1);
            puppy_phys_step_to(sim,t_ms);
            let frame_mark=m_mark();
            let mesh=puppy_phys_build_mesh(sim,project);
            if mesh && !j_get(mesh,"error") {
                puppy_keep_camera=1;
                puppy_upload(project,mesh);
                puppy_keep_camera=0;
            }else {cg_error=0;}
            m_reset(frame_mark);
        }else if clip {
            // A solved assembly and its mesh are temporary, just like the
            // physics mesh above. Keep the uploaded geometry only.
            let frame_mark=m_mark();cg_begin();
            let t_ms=dur*i/(frames-1);
            let posed=puppy_motion_eval_project(project,clip,t_ms,1);
            if posed {
                let mesh=cad_project_mesh(posed);
                if mesh && !j_get(mesh,"error") {
                    puppy_keep_camera=1;
                    ok=puppy_upload(posed,mesh);
                    puppy_keep_camera=0;
                }else {ok=0;}
            }else {ok=0;}
            m_reset(frame_mark);cg_begin();
        }
        if yaw_span && i>0 {
            m_copy(puppy_cam_basis,start_basis,72);
            puppy_camera_rotate(step_yaw*i,0);
        }
        if ok {
            let fpath=m_cat(frame_dir,m_cat("/frame-",m_cat(puppy_capture_pad4(i),".png")));
            ok=puppy_draw_frame(0) && puppy_live_capture_png(fpath);
        }
        i=i+1;
    }

    // Restore camera, geometry, and capture flags.
    if sim {puppy_phys_close(sim);}
    render_orbit_load(puppy_orbit,saved_cam);
    if saved_rig {
        if !veh_capture_restore(project,saved_rig) {ok=0;}
    }else if sim || clip {puppy_motion_restore_preview(project);}
    puppy_capture_reset_opts();

    if !ok {
        if is_video {
            i=0;while i<frames {syscall(87,m_cat(frame_dir,m_cat("/frame-",m_cat(puppy_capture_pad4(i),".png"))),0,0,0,0,0);i=i+1;}
            syscall(84,frame_dir,0,0,0,0,0);
        }
        return puppy_live_err(failure);
    }

    if is_video {
        let pat=m_cat(frame_dir,"/frame-%04d.png");
        let enc_ok=puppy_capture_exec_ffmpeg(pat,out_path,fps);
        i=0;while i<frames {syscall(87,m_cat(frame_dir,m_cat("/frame-",m_cat(puppy_capture_pad4(i),".png"))),0,0,0,0,0);i=i+1;}
        syscall(84,frame_dir,0,0,0,0,0);
        if !enc_ok {return puppy_live_err("ffmpeg encoding failed (check /usr/bin/ffmpeg and output format)");}
    }

    let out=puppy_live_ok();
    cg_j_text(out,"path",out_path);
    cg_j_int(out,"frames",frames);
    cg_j_int(out,"fps",fps);
    cg_j_int(out,"width",puppy_last_shot_w);
    cg_j_int(out,"height",puppy_last_shot_h);
    return out;
}
