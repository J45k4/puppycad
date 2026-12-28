// Interactive OpenGL 3D PCB Viewer, Scene Copper/Component Overlay, and
// 3D Part / Assembly Sync for PuppyCAD.
// Uses PuppyCAD's existing studio PBR shader (`puppy_material`) and assembly pose solver.

global puppy_pcb_view_3d=0;         // 0 = 2D PCB Layout, 1 = 3D PCB View
global puppy_pcb3d_mesh=0;
global puppy_pcb3d_vert_count=0;
global puppy_pcb3d_cache_gen=0;
global puppy_pcb3d_cache_bidx=-1;
global puppy_pcb3d_cache_lmask=-1;
global puppy_pcb3d_bw_um=60000;
global puppy_pcb3d_bh_um=40000;
global puppy_pcb3d_thick_um=1600;
global puppy_pcb3d_is_studio=0;
global puppy_pcb3d_cam_active=0;
global puppy_pcb3d_cam_inited=0;
global puppy_pcb3d_saved_cam=0;
global puppy_pcb3d_view_cam=0;
global puppy_pcb3d_board_id=0;
global puppy_pcb3d_drc_errs=0;
global puppy_pcb3d_drc_warns=0;
global puppy_pcb3d_fit_pending=1;
global puppy_pcb3d_hover=0;
global puppy_pcb3d_hdr_tex=0;
global puppy_pcb3d_ftr_tex=0;
global puppy_pcb3d_lay_tex=0;
global puppy_pcb3d_hdr_pw=0;
global puppy_pcb3d_hdr_hov=-1;
global puppy_pcb3d_hdr_studio=-1;
global puppy_pcb3d_hdr_lopen=-1;
global puppy_pcb3d_hdr_lmask=-1;
global puppy_pcb3d_ftr_pw=0;
global puppy_pcb3d_ftr_bw=0;
global puppy_pcb3d_ftr_bh=0;
global puppy_pcb3d_ftr_zoom=-1;
global puppy_pcb3d_ftr_ortho=-1;
global puppy_pcb3d_ftr_hov=-1;
global puppy_pcb3d_ftr_errs=-1;
global puppy_pcb3d_ftr_warns=-1;
global puppy_pcb3d_lay_lmask=-1;
global puppy_pcb3d_lay_act=-1;
global puppy_pcb3d_lay_hov=-1;

// 3D Scene Overlay for synced PCB Parts inside Part & Assembly viewports
global puppy_pcb3d_scene_mesh=0;
global puppy_pcb3d_scene_count=0;
global puppy_pcb3d_scene_base=0;
global puppy_pcb3d_scene_base_bytes=0;
global puppy_pcb3d_scene_ranges=0;  // puppy_snapshot of JSON array: [{"id":..., "first":..., "count":...}]
global puppy_pcb3d_scene_bminx=0;
global puppy_pcb3d_scene_bminy=0;
global puppy_pcb3d_scene_bminz=0;
global puppy_pcb3d_scene_bmaxx=0;
global puppy_pcb3d_scene_bmaxy=0;
global puppy_pcb3d_scene_bmaxz=0;
global puppy_pcb3d_scene_bbox_valid=0;

// 3D Per-Component & Per-Net Selection, Highlighting, Focus & Picking Tables
// Item record (160 bytes): [kind(0), id_off(8), inst_off(16), first(24), count(32), x0_nm(40), y0_nm(48), z0_nm(56), x1_nm(64), y1_nm(72), z1_nm(80), label_off(88), flags(96), ax_nm(104), ay_nm(112), az_nm(120), bx_nm(128), by_nm(136), bz_nm(144), rad_nm(152)]
global puppy_pcb3d_sel_kind=0;      // 0=none, 1=component, 2=net
global puppy_pcb3d_sel_id=0;        // puppy_snapshot of component_id or net_id
global puppy_pcb3d_hov_kind=0;      // 0=none, 1=component, 2=net
global puppy_pcb3d_hov_id=0;        // puppy_snapshot of hovered component_id or net_id
global puppy_pcb3d_hov_wire_mesh=0;
global puppy_pcb3d_hov_wire_count=0;
global puppy_pcb3d_hov_wire_is_scene=-1;
global puppy_pcb3d_items=0;
global puppy_pcb3d_items_n=0;
global puppy_pcb3d_items_bytes=0;
global puppy_pcb3d_strs=0;
global puppy_pcb3d_strs_bytes=0;
global puppy_pcb3d_scene_items=0;
global puppy_pcb3d_scene_items_n=0;
global puppy_pcb3d_scene_items_bytes=0;
global puppy_pcb3d_scene_strs=0;
global puppy_pcb3d_scene_strs_bytes=0;
global puppy_pcb3d_bb_on=0;
global puppy_pcb3d_bb_x0=0;
global puppy_pcb3d_bb_y0=0;
global puppy_pcb3d_bb_z0=0;
global puppy_pcb3d_bb_x1=0;
global puppy_pcb3d_bb_y1=0;
global puppy_pcb3d_bb_z1=0;

fn puppy_pcb3d_sel_clear() {
    let changed=(puppy_pcb3d_sel_kind!=0 || puppy_pcb3d_sel_id!=0);
    puppy_pcb3d_sel_kind=0;
    if puppy_pcb3d_sel_id {puppy_drop(puppy_pcb3d_sel_id);puppy_pcb3d_sel_id=0;}
    return changed;
}

fn puppy_pcb3d_sel_set(kind,id) {
    if !kind || !id || !m_len(id) {return puppy_pcb3d_sel_clear();}
    puppy_pcb3d_sel_kind=kind;
    if puppy_pcb3d_sel_id {puppy_drop(puppy_pcb3d_sel_id);}
    puppy_pcb3d_sel_id=puppy_snapshot(id);
    return 1;
}

fn puppy_pcb3d_hov_clear() {
    let changed=(puppy_pcb3d_hov_kind!=0 || puppy_pcb3d_hov_id!=0 || puppy_pcb3d_hov_wire_count!=0);
    puppy_pcb3d_hov_kind=0;
    if puppy_pcb3d_hov_id {puppy_drop(puppy_pcb3d_hov_id);puppy_pcb3d_hov_id=0;}
    puppy_pcb3d_hov_wire_count=0;
    puppy_pcb3d_hov_wire_is_scene=-1;
    return changed;
}

fn puppy_pcb3d_wire_seg(buf,ax,ay,az,bx,by,bz,rgb) {
    let va=m_take(16);let vb=m_take(16);
    render_float(va,ax,1000000000);render_float(va+4,ay,1000000000);render_float(va+8,az,1000000000);
    puppy_vertex_color(va,rgb);
    render_float(vb,bx,1000000000);render_float(vb+4,by,1000000000);render_float(vb+8,bz,1000000000);
    puppy_vertex_color(vb,rgb);
    m_append(buf,va,16);m_append(buf,vb,16);
    return 1;
}

fn puppy_pcb3d_hov_set(is_scene,kind,id) {
    if !kind || !id || !m_len(id) {return puppy_pcb3d_hov_clear();}
    if puppy_pcb3d_hov_kind==kind && puppy_pcb3d_hov_wire_is_scene==is_scene
        && puppy_pcb3d_hov_id && m_eq(puppy_pcb3d_hov_id+24,id) {
        return 0;
    }
    puppy_pcb3d_hov_kind=kind;
    puppy_pcb3d_hov_wire_is_scene=is_scene;
    if puppy_pcb3d_hov_id {puppy_drop(puppy_pcb3d_hov_id);}
    puppy_pcb3d_hov_id=puppy_snapshot(id);
    puppy_pcb3d_hov_wire_count=0;
    if kind==1 {
        let items=puppy_pcb3d_items;let n=puppy_pcb3d_items_n;let strs=puppy_pcb3d_strs;
        if is_scene {items=puppy_pcb3d_scene_items;n=puppy_pcb3d_scene_items_n;strs=puppy_pcb3d_scene_strs;}
        if items && strs && n>0 {
            let inf=0x3fffffffffffffff;
            let x0=inf;let y0=inf;let z0=inf;let x1=-inf;let y1=-inf;let z1=-inf;let found=0;
            let i=0;
            while i<n {
                let rec=items+i*160;
                if load64(rec)==1 && m_eq(strs+load64(rec+8),id) {
                    found=1;
                    if load64(rec+40)<x0 {x0=load64(rec+40);}
                    if load64(rec+48)<y0 {y0=load64(rec+48);}
                    if load64(rec+56)<z0 {z0=load64(rec+56);}
                    if load64(rec+64)>x1 {x1=load64(rec+64);}
                    if load64(rec+72)>y1 {y1=load64(rec+72);}
                    if load64(rec+80)>z1 {z1=load64(rec+80);}
                }
                i=i+1;
            }
            if found {
                let pad=120000;
                x0=x0-pad;y0=y0-pad;z0=z0-pad;x1=x1+pad;y1=y1+pad;z1=z1+pad;
                let buf=m_buffer();let col=0xf6e068;
                puppy_pcb3d_wire_seg(buf,x0,y0,z0,x1,y0,z0,col);
                puppy_pcb3d_wire_seg(buf,x1,y0,z0,x1,y1,z0,col);
                puppy_pcb3d_wire_seg(buf,x1,y1,z0,x0,y1,z0,col);
                puppy_pcb3d_wire_seg(buf,x0,y1,z0,x0,y0,z0,col);
                puppy_pcb3d_wire_seg(buf,x0,y0,z1,x1,y0,z1,col);
                puppy_pcb3d_wire_seg(buf,x1,y0,z1,x1,y1,z1,col);
                puppy_pcb3d_wire_seg(buf,x1,y1,z1,x0,y1,z1,col);
                puppy_pcb3d_wire_seg(buf,x0,y1,z1,x0,y0,z1,col);
                puppy_pcb3d_wire_seg(buf,x0,y0,z0,x0,y0,z1,col);
                puppy_pcb3d_wire_seg(buf,x1,y0,z0,x1,y0,z1,col);
                puppy_pcb3d_wire_seg(buf,x1,y1,z0,x1,y1,z1,col);
                puppy_pcb3d_wire_seg(buf,x0,y1,z0,x0,y1,z1,col);
                let vc=load64(buf+8)/16;
                if vc>0 {
                    if !puppy_pcb3d_hov_wire_mesh {puppy_pcb3d_hov_wire_mesh=puppy_colored_mesh();}
                    if puppy_pcb3d_hov_wire_mesh && render_mesh_upload(puppy_pcb3d_hov_wire_mesh,m_data(buf),vc,0x88e8) {
                        puppy_pcb3d_hov_wire_count=vc;
                    }
                }
            }
        }
    }
    return 1;
}

fn puppy_pcb3d_free_items(is_scene) {
    if is_scene {
        if puppy_pcb3d_scene_items && puppy_pcb3d_scene_items_bytes>0 {syscall(11,puppy_pcb3d_scene_items,puppy_pcb3d_scene_items_bytes,0,0,0,0);}
        if puppy_pcb3d_scene_strs && puppy_pcb3d_scene_strs_bytes>0 {syscall(11,puppy_pcb3d_scene_strs,puppy_pcb3d_scene_strs_bytes,0,0,0,0);}
        puppy_pcb3d_scene_items=0;puppy_pcb3d_scene_items_n=0;puppy_pcb3d_scene_items_bytes=0;
        puppy_pcb3d_scene_strs=0;puppy_pcb3d_scene_strs_bytes=0;
    }else {
        if puppy_pcb3d_items && puppy_pcb3d_items_bytes>0 {syscall(11,puppy_pcb3d_items,puppy_pcb3d_items_bytes,0,0,0,0);}
        if puppy_pcb3d_strs && puppy_pcb3d_strs_bytes>0 {syscall(11,puppy_pcb3d_strs,puppy_pcb3d_strs_bytes,0,0,0,0);}
        puppy_pcb3d_items=0;puppy_pcb3d_items_n=0;puppy_pcb3d_items_bytes=0;
        puppy_pcb3d_strs=0;puppy_pcb3d_strs_bytes=0;
    }
    return 1;
}

fn puppy_pcb3d_active() {
    return puppy_pcb_open && puppy_pcb_view_3d && !puppy_sheet_scene && !puppy_reader_report && !puppy_history_rows;
}

fn puppy_pcb3d_alloc_zero(bytes) {
    let p=alloc(bytes);
    m_assert(p>0,"Cannot allocate PCB 3D state");
    gui__zero(p,bytes);
    return p;
}

fn puppy_pcb3d_init() {
    let sz=render_orbit_state_bytes();
    if !puppy_pcb3d_saved_cam {puppy_pcb3d_saved_cam=puppy_pcb3d_alloc_zero(sz);}
    if !puppy_pcb3d_view_cam {puppy_pcb3d_view_cam=puppy_pcb3d_alloc_zero(sz);}
    return 1;
}

fn puppy_pcb3d_cam_save(dst) {
    if !dst || !puppy_orbit {return 0;}
    return render_orbit_save(puppy_orbit,dst);
}

fn puppy_pcb3d_cam_load(src) {
    if !src || !puppy_orbit {return 0;}
    return render_orbit_load(puppy_orbit,src);
}

fn puppy_pcb3d_clear_ranges() {
    if puppy_pcb3d_scene_ranges {
        puppy_drop(puppy_pcb3d_scene_ranges);
        puppy_pcb3d_scene_ranges=0;
    }
    return 1;
}

fn puppy_pcb3d_fit_dims(bw_um,bh_um,thick_um) {
    puppy_pcb3d_init();
    if puppy_pcb3d_cam_active {
        let bw=bw_um/1000;let bh=bh_um/1000;
        if bw<10 {bw=60;}if bh<10 {bh=40;}
        let thick_mm=(thick_um+500)/1000;
        store64(puppy_center,bw/2);
        store64(puppy_center+8,bh/2);
        store64(puppy_center+16,thick_mm/2);
        let rad=bw;if bh>rad {rad=bh;}
        let r_fit=(rad*65)/100;
        if r_fit<12 {r_fit=12;}
        render_orbit_set_radius(puppy_orbit,r_fit);
        render_orbit_fit(puppy_orbit);
        puppy_pcb3d_fit_pending=0;
    }else {
        puppy_pcb3d_fit_pending=1;
    }
    return 1;
}

fn puppy_pcb3d_fit(board) {
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let thick=puppy_pcb_mm_to_um(j_get(board,"thickness"),1600);
    return puppy_pcb3d_fit_dims(load64(wh),load64(wh+8),thick);
}

fn puppy_pcb3d_cam_enter(project) {
    puppy_pcb3d_init();
    if puppy_pcb3d_cam_active {
        if puppy_pcb3d_fit_pending {
            if puppy_pcb3d_cache_gen==puppy_doc_gen && puppy_pcb3d_cache_bidx==puppy_pcb_board_idx {
                puppy_pcb3d_fit_dims(puppy_pcb3d_bw_um,puppy_pcb3d_bh_um,puppy_pcb3d_thick_um);
            }else {
                if !project {project=puppy_project_ro();}
                puppy_pcb3d_fit(puppy_pcb_active_board(project));
            }
        }
        return 1;
    }
    if !project && (puppy_pcb3d_cache_gen!=puppy_doc_gen || puppy_pcb3d_cache_bidx!=puppy_pcb_board_idx) {
        project=puppy_project_ro();
    }
    if project {
        let board=puppy_pcb_active_board(project);
        let bid="";if board {bid=j_string(board,"id");}
        if !puppy_pcb3d_board_id || !m_eq(puppy_pcb3d_board_id+24,bid) {
            if puppy_pcb3d_board_id {puppy_drop(puppy_pcb3d_board_id);}
            puppy_pcb3d_board_id=puppy_snapshot(bid);
            puppy_pcb3d_fit_pending=1;
        }
    }
    puppy_pcb3d_cam_save(puppy_pcb3d_saved_cam);
    puppy_pcb3d_cam_active=1;
    puppy_views_open=0;
    puppy_hover_clear();
    if puppy_pcb3d_cam_inited && !puppy_pcb3d_fit_pending {
        puppy_pcb3d_cam_load(puppy_pcb3d_view_cam);
    }else {
        render_orbit_set_ortho(puppy_orbit,0);
        render_orbit_standard_view(puppy_orbit,6);
        if project {puppy_pcb3d_fit(puppy_pcb_active_board(project));}
        else {puppy_pcb3d_fit_dims(puppy_pcb3d_bw_um,puppy_pcb3d_bh_um,puppy_pcb3d_thick_um);}
        puppy_pcb3d_cam_inited=1;
    }
    return 1;
}

fn puppy_pcb3d_cam_leave() {
    if !puppy_pcb3d_cam_active {return 1;}
    puppy_pcb3d_cam_save(puppy_pcb3d_view_cam);
    puppy_pcb3d_cam_inited=1;
    puppy_pcb3d_cam_load(puppy_pcb3d_saved_cam);
    puppy_pcb3d_cam_active=0;
    puppy_button=0;
    puppy_views_open=0;
    puppy_pcb3d_hov_clear();
    puppy_hover_clear();
    return 1;
}

fn puppy_pcb3d_cam_sync(project) {
    if puppy_pcb3d_active() {return puppy_pcb3d_cam_enter(project);}
    return puppy_pcb3d_cam_leave();
}

fn puppy_pcb3d_enter(project) {
    puppy_pcb_view_3d=1;
    puppy_pcb_clear_route();
    puppy_pcb3d_cam_enter(project);
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_pcb3d_exit() {
    puppy_pcb_view_3d=0;
    puppy_pcb3d_cam_leave();
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_pcb3d_close_resources() {
    puppy_pcb_view_3d=0;
    puppy_pcb3d_cam_leave();
    puppy_pcb3d_cam_inited=0;
    puppy_pcb3d_hover=0;
    puppy_pcb3d_drc_errs=0;
    puppy_pcb3d_drc_warns=0;
    let sz=render_orbit_state_bytes();
    if puppy_pcb3d_saved_cam {syscall(11,puppy_pcb3d_saved_cam,sz,0,0,0,0);puppy_pcb3d_saved_cam=0;}
    if puppy_pcb3d_view_cam {syscall(11,puppy_pcb3d_view_cam,sz,0,0,0,0);puppy_pcb3d_view_cam=0;}
    if puppy_pcb3d_board_id {puppy_drop(puppy_pcb3d_board_id);puppy_pcb3d_board_id=0;}
    puppy_pcb3d_cache_gen=0;puppy_pcb3d_cache_bidx=-1;puppy_pcb3d_cache_lmask=-1;
    puppy_pcb3d_hdr_pw=0;puppy_pcb3d_ftr_pw=0;
    puppy_pcb3d_hdr_lopen=-1;puppy_pcb3d_hdr_lmask=-1;
    puppy_pcb3d_lay_lmask=-1;puppy_pcb3d_lay_act=-1;puppy_pcb3d_lay_hov=-1;
    if puppy_pcb3d_mesh {render_mesh_close(puppy_pcb3d_mesh);puppy_pcb3d_mesh=0;}
    puppy_pcb3d_vert_count=0;
    if puppy_pcb3d_scene_mesh {render_mesh_close(puppy_pcb3d_scene_mesh);puppy_pcb3d_scene_mesh=0;}
    if puppy_pcb3d_scene_base {syscall(11,puppy_pcb3d_scene_base,puppy_pcb3d_scene_base_bytes,0,0,0,0);puppy_pcb3d_scene_base=0;puppy_pcb3d_scene_base_bytes=0;}
    puppy_pcb3d_scene_count=0;
    if puppy_pcb3d_hov_wire_mesh {render_mesh_close(puppy_pcb3d_hov_wire_mesh);puppy_pcb3d_hov_wire_mesh=0;}
    puppy_pcb3d_hov_clear();
    puppy_pcb3d_free_items(0);
    puppy_pcb3d_free_items(1);
    puppy_pcb3d_sel_clear();
    puppy_pcb3d_clear_ranges();
    return 1;
}

fn puppy_pcb3d_set_preset(preset) {
    puppy_pcb3d_init();
    if puppy_pcb3d_active() && !puppy_pcb3d_cam_active {
        puppy_pcb3d_cam_enter(cad_project_open(puppy_history+24));
    }
    let face=6;
    if m_eq(preset,"front") {face=0;}
    else if m_eq(preset,"right") {face=1;}
    else if m_eq(preset,"top") {face=2;}
    else if m_eq(preset,"back") {face=3;}
    else if m_eq(preset,"left") {face=4;}
    else if m_eq(preset,"bottom") {face=5;}
    puppy_standard_view(face);
    render_orbit_fit(puppy_orbit);
    return 1;
}

// --- 28-byte Studio Shader Geometry Emitters (world coordinates in meters) ---
fn puppy_pcb3d_bb_reset() {
    puppy_pcb3d_bb_on=1;
    let inf=0x3fffffffffffffff;
    puppy_pcb3d_bb_x0=inf;puppy_pcb3d_bb_y0=inf;puppy_pcb3d_bb_z0=inf;
    puppy_pcb3d_bb_x1=-inf;puppy_pcb3d_bb_y1=-inf;puppy_pcb3d_bb_z1=-inf;
    return 1;
}

fn puppy_pcb3d_xform_pt(x_nm,y_nm,z_nm,pose,scale,out) {
    let px=x_nm;let py=y_nm;let pz=z_nm;
    if scale {
        px=(px*load64(scale))/1000000;
        py=(py*load64(scale+8))/1000000;
        pz=(pz*load64(scale+16))/1000000;
    }
    if pose {
        let nx=(load64(pose)*px+load64(pose+8)*py+load64(pose+16)*pz)/1000000+load64(pose+72);
        let ny=(load64(pose+24)*px+load64(pose+32)*py+load64(pose+40)*pz)/1000000+load64(pose+80);
        let nz=(load64(pose+48)*px+load64(pose+56)*py+load64(pose+64)*pz)/1000000+load64(pose+88);
        px=nx;py=ny;pz=nz;
    }
    store64(out,px);store64(out+8,py);store64(out+16,pz);
    return 1;
}

fn puppy_pcb3d_scale_rad(rad_nm,scale) {
    if !scale {return rad_nm;}
    let sx=cg_abs(load64(scale));let sy=cg_abs(load64(scale+8));
    if sy>sx {sx=sy;}
    return (rad_nm*sx)/1000000;
}

fn puppy_pcb3d_dbuf_new(init_cap) {
    if init_cap<4096 {init_cap=4096;}
    let b=m_take(24);
    let p=alloc(init_cap);
    m_assert(p>0,"Cannot allocate PCB 3D buffer");
    store64(b,p);
    store64(b+8,0);
    store64(b+16,init_cap);
    return b;
}

fn puppy_pcb3d_dbuf_free(b) {
    if !b {return 0;}
    let p=load64(b);
    let cap=load64(b+16);
    if p && cap>0 {syscall(11,p,cap,0,0,0,0);}
    store64(b,0);store64(b+8,0);store64(b+16,0);
    return 1;
}

fn puppy_pcb3d_dbuf_reserve(b,add_bytes) {
    let size=load64(b+8);
    let cap=load64(b+16);
    let ptr=load64(b);
    if size+add_bytes>cap {
        let ncap=cap;
        if ncap<4096 {ncap=4096;}
        while ncap<size+add_bytes {ncap=ncap*2;}
        let np=alloc(ncap);
        m_assert(np>0,"Cannot grow PCB 3D buffer");
        if ptr && size>0 {m_copy(np,ptr,size);}
        if ptr && cap>0 {syscall(11,ptr,cap,0,0,0,0);}
        store64(b,np);store64(b+16,ncap);
        ptr=np;
    }
    return ptr+size;
}

fn puppy_pcb3d_dbuf_append(b,src,n) {
    if n<=0 {return 0;}
    let dst=puppy_pcb3d_dbuf_reserve(b,n);
    m_copy(dst,src,n);
    store64(b+8,load64(b+8)+n);
    return 1;
}

fn puppy_pcb3d_dbuf_copy_out(b,elem_bytes,out_n,out_bytes) {
    let bytes=load64(b+8);
    store64(out_n,bytes/elem_bytes);
    store64(out_bytes,bytes);
    if bytes<=0 {return 0;}
    let p=alloc(bytes);
    m_assert(p>0,"Cannot allocate PCB 3D items");
    m_copy(p,load64(b),bytes);
    return p;
}

fn puppy_pcb3d_push_item_geom(item_buf,str_buf,kind,id_str,inst_str,label_str,v0,v1,flags,ax,ay,az,bx,by,bz,rad_nm) {
    if !item_buf || !str_buf || v1<=v0 || !id_str || !m_len(id_str) {return 0;}
    let id_off=load64(str_buf+8);
    puppy_pcb3d_dbuf_append(str_buf,id_str,m_len(id_str)+1);
    let inst_off=0;
    if inst_str && m_len(inst_str) {
        inst_off=load64(str_buf+8);
        puppy_pcb3d_dbuf_append(str_buf,inst_str,m_len(inst_str)+1);
    }
    let lbl_off=0;
    if label_str && m_len(label_str) {
        lbl_off=load64(str_buf+8);
        puppy_pcb3d_dbuf_append(str_buf,label_str,m_len(label_str)+1);
    }
    let rec=puppy_pcb3d_dbuf_reserve(item_buf,160);
    store64(rec,kind);store64(rec+8,id_off);store64(rec+16,inst_off);
    store64(rec+24,v0);store64(rec+32,v1-v0);
    store64(rec+40,puppy_pcb3d_bb_x0);store64(rec+48,puppy_pcb3d_bb_y0);store64(rec+56,puppy_pcb3d_bb_z0);
    store64(rec+64,puppy_pcb3d_bb_x1);store64(rec+72,puppy_pcb3d_bb_y1);store64(rec+80,puppy_pcb3d_bb_z1);
    store64(rec+88,lbl_off);store64(rec+96,flags);
    store64(rec+104,ax);store64(rec+112,ay);store64(rec+120,az);
    store64(rec+128,bx);store64(rec+136,by);store64(rec+144,bz);
    store64(rec+152,rad_nm);
    store64(item_buf+8,load64(item_buf+8)+160);
    return 1;
}

fn puppy_pcb3d_push_item(item_buf,str_buf,kind,id_str,inst_str,label_str,v0,v1) {
    return puppy_pcb3d_push_item_geom(item_buf,str_buf,kind,id_str,inst_str,label_str,v0,v1,0,0,0,0,0,0,0,0);
}

fn puppy_pcb3d_push_v_nm(buf,x_nm,y_nm,z_nm,pose,scale,rgb,mat_id) {
    let px=x_nm;let py=y_nm;let pz=z_nm;
    if scale {
        px=(px*load64(scale))/1000000;
        py=(py*load64(scale+8))/1000000;
        pz=(pz*load64(scale+16))/1000000;
    }
    if pose {
        let nx=(load64(pose)*px+load64(pose+8)*py+load64(pose+16)*pz)/1000000+load64(pose+72);
        let ny=(load64(pose+24)*px+load64(pose+32)*py+load64(pose+40)*pz)/1000000+load64(pose+80);
        let nz=(load64(pose+48)*px+load64(pose+56)*py+load64(pose+64)*pz)/1000000+load64(pose+88);
        px=nx;py=ny;pz=nz;
    }
    if puppy_pcb3d_bb_on {
        if px<puppy_pcb3d_bb_x0 {puppy_pcb3d_bb_x0=px;}
        if py<puppy_pcb3d_bb_y0 {puppy_pcb3d_bb_y0=py;}
        if pz<puppy_pcb3d_bb_z0 {puppy_pcb3d_bb_z0=pz;}
        if px>puppy_pcb3d_bb_x1 {puppy_pcb3d_bb_x1=px;}
        if py>puppy_pcb3d_bb_y1 {puppy_pcb3d_bb_y1=py;}
        if pz>puppy_pcb3d_bb_z1 {puppy_pcb3d_bb_z1=pz;}
    }
    let v=puppy_pcb3d_dbuf_reserve(buf,28);
    render_float(v,px,1000000000);
    render_float(v+4,py,1000000000);
    render_float(v+8,pz,1000000000);
    puppy_vertex_color_mat(v,rgb,mat_id);
    gui__zero(v+16,12);
    store64(buf+8,load64(buf+8)+28);
    return 1;
}

fn puppy_pcb3d_tri(buf,pose,scale,ax,ay,az,bx,by,bz,cx,cy,cz,rgb,mat_id) {
    puppy_pcb3d_push_v_nm(buf,ax*1000,ay*1000,az*1000,pose,scale,rgb,mat_id);
    puppy_pcb3d_push_v_nm(buf,bx*1000,by*1000,bz*1000,pose,scale,rgb,mat_id);
    puppy_pcb3d_push_v_nm(buf,cx*1000,cy*1000,cz*1000,pose,scale,rgb,mat_id);
    return 1;
}

fn puppy_pcb3d_quad(buf,pose,scale,ax,ay,az,bx,by,bz,cx,cy,cz,dx,dy,dz,rgb,mat_id) {
    puppy_pcb3d_tri(buf,pose,scale,ax,ay,az,bx,by,bz,cx,cy,cz,rgb,mat_id);
    puppy_pcb3d_tri(buf,pose,scale,ax,ay,az,cx,cy,cz,dx,dy,dz,rgb,mat_id);
    return 1;
}

fn puppy_pcb3d_box(buf,pose,scale,x0,y0,z0,x1,y1,z1,rgb,mat_id) {
    if z1<z0 {let tz=z0;z0=z1;z1=tz;}
    // Top (+Z) & Bottom (-Z)
    puppy_pcb3d_quad(buf,pose,scale,x0,y0,z1, x1,y0,z1, x1,y1,z1, x0,y1,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x0,y1,z0, x1,y1,z0, x1,y0,z0, x0,y0,z0, rgb,mat_id);
    // Four side faces
    puppy_pcb3d_quad(buf,pose,scale,x0,y0,z0, x1,y0,z0, x1,y0,z1, x0,y0,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x1,y0,z0, x1,y1,z0, x1,y1,z1, x1,y0,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x1,y1,z0, x0,y1,z0, x0,y1,z1, x1,y1,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x0,y1,z0, x0,y0,z0, x0,y0,z1, x0,y1,z1, rgb,mat_id);
    return 1;
}

// Oriented 3D box centered horizontally at (cx,cy), half-extents (hx,hy), unit X dir (dx,dy)
fn puppy_pcb3d_rot_box(buf,pose,scale,cx,cy,z0,z1,hx,hy,dx,dy,rgb,mat_id) {
    if z1<z0 {let tz=z0;z0=z1;z1=tz;}
    let ux=(hx*dx)/1000000;let uy=(hx*dy)/1000000;
    let vx=(-hy*dy)/1000000;let vy=(hy*dx)/1000000;
    let x0=cx-ux-vx;let y0=cy-uy-vy;
    let x1=cx+ux-vx;let y1=cy+uy-vy;
    let x2=cx+ux+vx;let y2=cy+uy+vy;
    let x3=cx-ux+vx;let y3=cy-uy+vy;
    puppy_pcb3d_quad(buf,pose,scale,x0,y0,z1, x1,y1,z1, x2,y2,z1, x3,y3,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x3,y3,z0, x2,y2,z0, x1,y1,z0, x0,y0,z0, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x0,y0,z0, x1,y1,z0, x1,y1,z1, x0,y0,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x1,y1,z0, x2,y2,z0, x2,y2,z1, x1,y1,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x2,y2,z0, x3,y3,z0, x3,y3,z1, x2,y2,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x3,y3,z0, x0,y0,z0, x0,y0,z1, x3,y3,z1, rgb,mat_id);
    return 1;
}

// Rotated box in component frame (local offset lx,ly -> world using rot/side)
fn puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,lx0,ly0,lz0,lx1,ly1,lz1,rgb,mat_id) {
    let p=m_take(16);
    let cx=(lx0+lx1)/2;let cy=(ly0+ly1)/2;
    let hx=cg_abs(lx1-lx0)/2;let hy=cg_abs(ly1-ly0)/2;
    puppy_pcb_rot_pt(cx,cy,rot,side,p);
    let wx=ox+load64(p);let wy=oy+load64(p+8);
    puppy_pcb_rot_pt(1000000,0,rot,side,p);
    let dx=load64(p);let dy=load64(p+8);
    return puppy_pcb3d_rot_box(buf,pose,scale,wx,wy,lz0,lz1,hx,hy,dx,dy,rgb,mat_id);
}

fn puppy_pcb3d_cyl(buf,pose,scale,cx,cy,z0,z1,rad,segs,rgb,mat_id) {
    if z1<z0 {let tz=z0;z0=z1;z1=tz;}
    if rad<20 || segs<4 {return 0;}
    let i=0;
    while i<segs {
        let a0=(i*360000)/segs;
        let a1=(((i+1)%segs)*360000)/segs;
        let x0=cx+(rad*cg_cos(a0))/1000000;let y0=cy+(rad*cg_sin(a0))/1000000;
        let x1=cx+(rad*cg_cos(a1))/1000000;let y1=cy+(rad*cg_sin(a1))/1000000;
        puppy_pcb3d_tri(buf,pose,scale,cx,cy,z1, x0,y0,z1, x1,y1,z1, rgb,mat_id);
        puppy_pcb3d_tri(buf,pose,scale,cx,cy,z0, x1,y1,z0, x0,y0,z0, rgb,mat_id);
        puppy_pcb3d_quad(buf,pose,scale,x0,y0,z0, x1,y1,z0, x1,y1,z1, x0,y0,z1, rgb,mat_id);
        i=i+1;
    }
    return 1;
}

fn puppy_pcb3d_ring_exposed(buf,pose,scale,cx,cy,z0,z1,r_in,r_out,segs,is_bottom,rgb,mat_id) {
    if z1<z0 {let tz=z0;z0=z1;z1=tz;}
    if r_in<=0 {return puppy_pcb3d_cyl(buf,pose,scale,cx,cy,z0,z1,r_out,segs,rgb,mat_id);}
    if r_out<=r_in {r_out=r_in+200;}
    let i=0;
    while i<segs {
        let a0=(i*360000)/segs;
        let a1=(((i+1)%segs)*360000)/segs;
        let c0=cg_cos(a0);let s0=cg_sin(a0);
        let c1=cg_cos(a1);let s1=cg_sin(a1);
        let ix0=cx+(r_in*c0)/1000000;let iy0=cy+(r_in*s0)/1000000;
        let ix1=cx+(r_in*c1)/1000000;let iy1=cy+(r_in*s1)/1000000;
        let ox0=cx+(r_out*c0)/1000000;let oy0=cy+(r_out*s0)/1000000;
        let ox1=cx+(r_out*c1)/1000000;let oy1=cy+(r_out*s1)/1000000;
        if is_bottom {puppy_pcb3d_quad(buf,pose,scale,ix0,iy0,z0, ix1,iy1,z0, ox1,oy1,z0, ox0,oy0,z0, rgb,mat_id);}
        else {puppy_pcb3d_quad(buf,pose,scale,ix0,iy0,z1, ox0,oy0,z1, ox1,oy1,z1, ix1,iy1,z1, rgb,mat_id);}
        puppy_pcb3d_quad(buf,pose,scale,ox0,oy0,z0, ox1,oy1,z0, ox1,oy1,z1, ox0,oy0,z1, rgb,mat_id);
        puppy_pcb3d_quad(buf,pose,scale,ix1,iy1,z0, ix0,iy0,z0, ix0,iy0,z1, ix1,iy1,z1, rgb,mat_id);
        i=i+1;
    }
    return 1;
}

fn puppy_pcb3d_barrel(buf,pose,scale,cx,cy,z0,z1,rad,segs,rgb,mat_id) {
    if z1<z0 {let tz=z0;z0=z1;z1=tz;}
    if rad<20 || segs<4 {return 0;}
    let i=0;
    while i<segs {
        let a0=(i*360000)/segs;
        let a1=(((i+1)%segs)*360000)/segs;
        let ix0=cx+(rad*cg_cos(a0))/1000000;let iy0=cy+(rad*cg_sin(a0))/1000000;
        let ix1=cx+(rad*cg_cos(a1))/1000000;let iy1=cy+(rad*cg_sin(a1))/1000000;
        puppy_pcb3d_quad(buf,pose,scale,ix1,iy1,z0, ix0,iy0,z0, ix0,iy0,z1, ix1,iy1,z1, rgb,mat_id);
        i=i+1;
    }
    return 1;
}

fn puppy_pcb3d_track_bar(buf,pose,scale,cx,cy,z0,z1,hx,hy,dx,dy,is_bottom,rgb,mat_id) {
    if z1<z0 {let tz=z0;z0=z1;z1=tz;}
    let ux=(hx*dx)/1000000;let uy=(hx*dy)/1000000;
    let vx=(-hy*dy)/1000000;let vy=(hy*dx)/1000000;
    let x0=cx-ux-vx;let y0=cy-uy-vy;
    let x1=cx+ux-vx;let y1=cy+uy-vy;
    let x2=cx+ux+vx;let y2=cy+uy+vy;
    let x3=cx-ux+vx;let y3=cy-uy+vy;
    if is_bottom {puppy_pcb3d_quad(buf,pose,scale,x3,y3,z0, x2,y2,z0, x1,y1,z0, x0,y0,z0, rgb,mat_id);}
    else {puppy_pcb3d_quad(buf,pose,scale,x0,y0,z1, x1,y1,z1, x2,y2,z1, x3,y3,z1, rgb,mat_id);}
    puppy_pcb3d_quad(buf,pose,scale,x0,y0,z0, x1,y1,z0, x1,y1,z1, x0,y0,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x1,y1,z0, x2,y2,z0, x2,y2,z1, x1,y1,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x2,y2,z0, x3,y3,z0, x3,y3,z1, x2,y2,z1, rgb,mat_id);
    puppy_pcb3d_quad(buf,pose,scale,x3,y3,z0, x0,y0,z0, x0,y0,z1, x3,y3,z1, rgb,mat_id);
    return 1;
}

fn puppy_pcb3d_flat_quad(buf,pose,scale,x0,y0,x1,y1,z,is_bottom,rgb,mat_id) {
    if is_bottom {puppy_pcb3d_quad(buf,pose,scale,x0,y1,z, x1,y1,z, x1,y0,z, x0,y0,z, rgb,mat_id);}
    else {puppy_pcb3d_quad(buf,pose,scale,x0,y0,z, x1,y0,z, x1,y1,z, x0,y1,z, rgb,mat_id);}
    return 1;
}

fn puppy_pcb3d_flat_hex(buf,pose,scale,cx,cy,z,rad,is_bottom,rgb,mat_id) {
    if rad<20 {return 0;}
    let i=0;
    while i<6 {
        let a0=i*60000;
        let a1=((i+1)%6)*60000;
        let x0=cx+(rad*cg_cos(a0))/1000000;let y0=cy+(rad*cg_sin(a0))/1000000;
        let x1=cx+(rad*cg_cos(a1))/1000000;let y1=cy+(rad*cg_sin(a1))/1000000;
        if is_bottom {puppy_pcb3d_tri(buf,pose,scale,cx,cy,z, x1,y1,z, x0,y0,z, rgb,mat_id);}
        else {puppy_pcb3d_tri(buf,pose,scale,cx,cy,z, x0,y0,z, x1,y1,z, rgb,mat_id);}
        i=i+1;
    }
    return 1;
}

fn puppy_pcb3d_track_flat(buf,pose,scale,cx,cy,z,hx,hy,dx,dy,is_bottom,rgb,mat_id) {
    let ux=(hx*dx)/1000000;let uy=(hx*dy)/1000000;
    let vx=(-hy*dy)/1000000;let vy=(hy*dx)/1000000;
    let x0=cx-ux-vx;let y0=cy-uy-vy;
    let x1=cx+ux-vx;let y1=cy+uy-vy;
    let x2=cx+ux+vx;let y2=cy+uy+vy;
    let x3=cx-ux+vx;let y3=cy-uy+vy;
    if is_bottom {puppy_pcb3d_quad(buf,pose,scale,x3,y3,z, x2,y2,z, x1,y1,z, x0,y0,z, rgb,mat_id);}
    else {puppy_pcb3d_quad(buf,pose,scale,x0,y0,z, x1,y1,z, x2,y2,z, x3,y3,z, rgb,mat_id);}
    return 1;
}

fn puppy_pcb3d_silk_seg(buf,pose,scale,x0,y0,x1,y1,z_um,half_w_um,is_bottom,rgb,mat_id) {
    if half_w_um<40 {half_w_um=40;}
    let dx=x1-x0;let dy=y1-y0;
    let len=puppy_pcb_isqrt(dx*dx+dy*dy);
    let udx=1000000;let udy=0;let hx=half_w_um;
    if len>0 {
        udx=(dx*1000000)/len;udy=(dy*1000000)/len;
        hx=len/2+half_w_um;
    }
    let hy=half_w_um;
    let cx=(x0+x1)/2;let cy=(y0+y1)/2;
    let ux=(hx*udx)/1000000;let uy=(hx*udy)/1000000;
    let vx=(-hy*udy)/1000000;let vy=(hy*udx)/1000000;
    let px0=cx-ux-vx;let py0=cy-uy-vy;
    let px1=cx+ux-vx;let py1=cy+uy-vy;
    let px2=cx+ux+vx;let py2=cy+uy+vy;
    let px3=cx-ux+vx;let py3=cy-uy+vy;
    if is_bottom {
        puppy_pcb3d_quad(buf,pose,scale,px3,py3,z_um, px2,py2,z_um, px1,py1,z_um, px0,py0,z_um, rgb,mat_id);
    }else {
        puppy_pcb3d_quad(buf,pose,scale,px0,py0,z_um, px1,py1,z_um, px2,py2,z_um, px3,py3,z_um, rgb,mat_id);
    }
    return 1;
}

fn puppy_pcb3d_emit_silk_text(buf,pose,scale,text,ox,oy,size_um,thick_um,rot_deg,is_bottom,align_code,z_um,rgb,mat_id) {
    if !text || !m_len(text) {return 0;}
    let segs=m_buffer();
    let cnt=puppy_pcb_silk_segments(text,ox,oy,size_um,rot_deg,is_bottom,align_code,segs);
    if cnt<=0 {return 0;}
    let hw=thick_um/2;if hw<50 {hw=50;}
    let sdata=m_data(segs);
    let i=0;
    while i<cnt {
        let seg=sdata+i*32;
        puppy_pcb3d_silk_seg(buf,pose,scale,load64(seg),load64(seg+8),load64(seg+16),load64(seg+24),z_um,hw,is_bottom,rgb,mat_id);
        i=i+1;
    }
    return 1;
}

fn puppy_pcb3d_cap_hex(buf,pose,scale,cx,cy,z0,z1,rad,is_bottom,rgb,mat_id) {
    if z1<z0 {let tz=z0;z0=z1;z1=tz;}
    if rad<20 {return 0;}
    let i=0;
    while i<6 {
        let a0=i*60000;
        let a1=((i+1)%6)*60000;
        let x0=cx+(rad*cg_cos(a0))/1000000;let y0=cy+(rad*cg_sin(a0))/1000000;
        let x1=cx+(rad*cg_cos(a1))/1000000;let y1=cy+(rad*cg_sin(a1))/1000000;
        if is_bottom {puppy_pcb3d_tri(buf,pose,scale,cx,cy,z0, x1,y1,z0, x0,y0,z0, rgb,mat_id);}
        else {puppy_pcb3d_tri(buf,pose,scale,cx,cy,z1, x0,y0,z1, x1,y1,z1, rgb,mat_id);}
        puppy_pcb3d_quad(buf,pose,scale,x0,y0,z0, x1,y1,z0, x1,y1,z1, x0,y0,z1, rgb,mat_id);
        i=i+1;
    }
    return 1;
}

// Extrude actual polygons. A bounding box can bridge antipads or
// project outside a stepped board even if the FR-4 itself is correct.
fn puppy_pcb3d_extrude_profile(buf,pose,scale,outline,z0,z1,rgb,material) {
    let profile=m_buffer();
    if puppy_pcb_profile(profile,outline)<0 {return 0;}
    return puppy_pcb3d_profile_solid(buf,pose,scale,profile,load64(m_data(profile)),0,z0,z1,rgb,material);
}

fn puppy_pcb3d_profile_solid(buf,pose,scale,profile,outer,sides,z0,z1,rgb,material) {
    let base=m_data(profile);let n=load64(base);let bands=load64(base+8);
    let pts=base+16;let t=pts+n*16;let i=0;
    while i<bands {
        let y=load64(t);let l=load64(t+8);let r=load64(t+16);
        let v=load64(t+24);let a=load64(t+32);let b=load64(t+40);
        if r>l {
            puppy_pcb3d_tri(buf,pose,scale,l,y,z1,r,y,z1,b,v,z1,rgb,material);
            puppy_pcb3d_tri(buf,pose,scale,l,y,z0,b,v,z0,r,y,z0,rgb,material);
        }
        if b>a {
            puppy_pcb3d_tri(buf,pose,scale,l,y,z1,b,v,z1,a,v,z1,rgb,material);
            puppy_pcb3d_tri(buf,pose,scale,l,y,z0,a,v,z0,b,v,z0,rgb,material);
        }
        t=t+48;i=i+1;
    }
    let end=outer;let start=0;
    while start<n {
        let area=0;i=start;
        while i<end {
            let j=i+1;if j==end {j=start;}
            let p=pts+i*16;let q=pts+j*16;
            area=area+load64(p)*load64(q+8)-load64(q)*load64(p+8);i=i+1;
        }
        let low=z0;let high=z1;
        if (area<0)!=(start>0) {low=z1;high=z0;}
        i=start;
        while i<end {
            let j=i+1;if j==end {j=start;}
            let p=pts+i*16;let q=pts+j*16;
            let x=load64(p);let y=load64(p+8);let u=load64(q);let v=load64(q+8);
            puppy_pcb3d_quad(buf,pose,scale,x,y,low,u,v,low,u,v,high,x,y,high,rgb,material);i=i+1;
        }
        start=end;end=end+sides;
    }
    return 1;
}

// The sketch kernel accepts up to 24 perimeter points. For finer imported
// outlines, keep the same drill containment tests and use the PCB scan fill.
fn puppy_pcb3d_profile_drills(buf,pose,scale,outline,holes,bw,bh,thick) {
    let outer=cg_j_count(outline);let sides=64;let count=cg_j_count(holes);
    if outer<3 || count<1 || count>20 {return 0;}
    let n=outer+sides*count;let pts=m_take(n*16);let p=pc_first(outline);
    let loop=cg_array();let i=0;
    while p {
        let dst=pts+i*16;
        if !puppy_pcb_xy_um(p,dst) {return 0;}
        cg_push(loop,cg_v(load64(dst)*1000,load64(dst+8)*1000,0));
        i=i+1;p=load64(p+24);
    }
    let rings=cg_array();let saved=cg_error;cg_error=0;
    let valid=cb_hole_rings(holes,bw*1000,bh*1000,sides,1,loop,rings,cg_array());
    cg_error=saved;
    if !valid || cg_count(rings)!=count {return 0;}
    while i<n {
        let ring=cg_at(rings,(i-outer)/sides);let v=cg_at(ring,(i-outer)%sides);
        store64(pts+i*16,load64(v)/1000);store64(pts+i*16+8,load64(v+8)/1000);
        i=i+1;
    }
    let profile=m_buffer();
    if puppy_pcb_profile_loops(profile,pts,n,outer,sides)<0 {return 0;}
    return puppy_pcb3d_profile_solid(buf,pose,scale,profile,outer,sides,0,thick,0x1b5239,5);
}

// Build real drilled FR-4 board substrate using CAD's `drilled-board` primitive
fn puppy_pcb3d_drilled_substrate(buf,pose,scale,bw,bh,thick,board) {
    let doc=j_object();
    cg_j_text(doc,"units","mm");
    cg_j_int(doc,"segments",32);
    let nodes=j_array();let parts=j_array();
    j_add(doc,"nodes",nodes);j_add(doc,"parts",parts);

    let nd=j_object();
    cg_j_text(nd,"id","sub");cg_j_text(nd,"type","drilled-board");
    let sz=j_array();
    j_add(sz,0,puppy_pcb_um_to_json(bw));
    j_add(sz,0,puppy_pcb_um_to_json(bh));
    j_add(sz,0,puppy_pcb_um_to_json(thick));
    j_add(nd,"size",sz);
    let outline=j_get(board,"outline");
    if outline && j_kind(outline)==3 && cg_j_count(outline)>=3 {
        j_add(nd,"outline",j_parse(j_encode(outline)));
    }

    let jholes=j_array();
    let xy=m_take(16);
    let hl=pc_first(j_get(board,"holes"));
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            let hd=puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000);
            let ho=j_object();
            let pos=j_array();
            j_add(pos,0,puppy_pcb_um_to_json(load64(xy)));
            j_add(pos,0,puppy_pcb_um_to_json(load64(xy+8)));
            j_add(pos,0,cg_json_number(0));
            j_add(ho,"position",pos);
            j_add(ho,"radius",puppy_pcb_um_to_json(hd/2));
            j_add(jholes,0,ho);
        }
        hl=load64(hl+24);
    }
    j_add(nd,"holes",jholes);
    j_add(nodes,0,nd);

    let pt=j_object();
    cg_j_text(pt,"id","sub");cg_j_text(pt,"node","sub");
    j_add(parts,0,pt);

    let saved_err=cg_error;cg_error=0;
    let mesh=cg_mesh(doc);
    let ok=mesh && !j_get(mesh,"error") && pc_first(j_get(mesh,"vertices"));
    if !ok {
        cg_error=saved_err;
        if outline && j_kind(outline)==3 && puppy_pcb3d_profile_drills(buf,pose,scale,outline,jholes,bw,bh,thick) {return 1;}
        // Preserve the perimeter even when a drill is invalid.
        if puppy_pcb3d_extrude_profile(buf,pose,scale,outline,0,thick,0x1b5239,5) {return 1;}
        return puppy_pcb3d_box(buf,pose,scale,0,0,0,bw,bh,thick,0x1b5239,5);
    }
    cg_error=saved_err;

    let verts=j_get(mesh,"vertices");
    let vc=cg_j_count(verts);
    let vnm=m_take(vc*24);
    let p=pc_first(verts);let i=0;
    while p {
        let c=pc_first(p);let k=0;
        while k<3 {
            store64(vnm+i*24+k*8,cg_number(c));
            c=load64(c+24);k=k+1;
        }
        p=load64(p+24);i=i+1;
    }

    let thick_nm=thick*1000;
    let mpart=pc_first(j_get(mesh,"parts"));
    if mpart {
        let tris=pc_first(j_get(mpart,"triangles"));
        while tris {
            let t1=load64(tris+24);
            let t2=0;if t1 {t2=load64(t1+24);}
            if t1 && t2 {
                let i0=j_value(tris);let i1=j_value(t1);let i2=j_value(t2);
                let z0=load64(vnm+i0*24+16);let z1=load64(vnm+i1*24+16);let z2=load64(vnm+i2*24+16);
                let rgb=0x787254;let mat_id=6; // FR-4 edge/drill barrel tan
                if (z0<50000 && z1<50000 && z2<50000)
                    || (cg_abs(z0-thick_nm)<50000 && cg_abs(z1-thick_nm)<50000 && cg_abs(z2-thick_nm)<50000) {
                    rgb=0x1b5239;mat_id=5; // Solder-mask green faces
                }
                puppy_pcb3d_push_v_nm(buf,load64(vnm+i0*24),load64(vnm+i0*24+8),z0,pose,scale,rgb,mat_id);
                puppy_pcb3d_push_v_nm(buf,load64(vnm+i1*24),load64(vnm+i1*24+8),z1,pose,scale,rgb,mat_id);
                puppy_pcb3d_push_v_nm(buf,load64(vnm+i2*24),load64(vnm+i2*24+8),z2,pose,scale,rgb,mat_id);
                tris=load64(t2+24);
            }else {tris=0;}
        }
    }
    return 1;
}

fn puppy_pcb3d_hex_digit(c) {
    if c>=48 && c<=57 {return c-48;}
    if c>=97 && c<=102 {return c-87;}
    if c>=65 && c<=70 {return c-55;}
    return 0;
}

fn puppy_pcb3d_parse_color(s,def_rgb) {
    if !s || m_len(s)<6 {return def_rgb;}
    let p=s;if load8(p)==35 {p=p+1;}
    if m_len(p)<6 {return def_rgb;}
    let r=(puppy_pcb3d_hex_digit(load8(p))<<4)|puppy_pcb3d_hex_digit(load8(p+1));
    let g=(puppy_pcb3d_hex_digit(load8(p+2))<<4)|puppy_pcb3d_hex_digit(load8(p+3));
    let b=(puppy_pcb3d_hex_digit(load8(p+4))<<4)|puppy_pcb3d_hex_digit(load8(p+5));
    return (r<<16)|(g<<8)|b;
}

fn puppy_pcb3d_parse_mat(s) {
    if !s || !m_len(s) {return 5;}
    if m_eq(s,"aluminum") || m_eq(s,"steel") || m_eq(s,"metal") {return 1;}
    if m_eq(s,"gold") || m_eq(s,"brass") {return 3;}
    if m_eq(s,"copper") {return 4;}
    return 5;
}

fn puppy_pcb3d_read_vec3_mdeg(v,def_val,out) {
    store64(out,def_val);store64(out+8,def_val);store64(out+16,def_val);
    if !v {return 0;}
    let k=j_kind(v);
    if k==1 || k==6 {
        let sv=cg_number(v)/1000;
        store64(out,sv);store64(out+8,sv);store64(out+16,sv);
        return 1;
    }
    if k==3 && cg_j_count(v)>=3 {
        let p0=pc_first(v);let p1=load64(p0+24);let p2=load64(p1+24);
        store64(out,cg_number(p0)/1000);
        store64(out+8,cg_number(p1)/1000);
        store64(out+16,cg_number(p2)/1000);
        return 1;
    }
    return 0;
}

fn puppy_pcb3d_emit_custom_model(buf,pose,scale,mdl,ox,oy,rot,side,thick) {
    let parts=j_get(mdl,"parts");
    if parts && j_kind(parts)==3 {
        let sp=pc_first(parts);let any=0;
        while sp {
            if j_kind(sp)==4 {
                if puppy_pcb3d_emit_custom_model(buf,pose,scale,sp,ox,oy,rot,side,thick) {any=1;}
            }
            sp=load64(sp+24);
        }
        return any;
    }
    let verts=j_get(mdl,"vertices");
    let tris=j_get(mdl,"triangles");
    if !verts || !tris || j_kind(verts)!=3 || j_kind(tris)!=3 {return 0;}
    let vc=cg_j_count(verts);let tc=cg_j_count(tris);
    if vc<3 || tc<3 {return 0;}

    let rgb=puppy_pcb3d_parse_color(j_string(mdl,"color"),0x3a3f46);
    let mat_id=puppy_pcb3d_parse_mat(j_string(mdl,"material"));

    let off=m_take(24);
    let joff=j_get(mdl,"offsetMm");
    store64(off,0);store64(off+8,0);store64(off+16,0);
    if joff && j_kind(joff)==3 && cg_j_count(joff)>=3 {
        let p0=pc_first(joff);let p1=load64(p0+24);let p2=load64(p1+24);
        store64(off,cg_number(p0));store64(off+8,cg_number(p1));store64(off+16,cg_number(p2));
    }
    let mrot=m_take(24);puppy_pcb3d_read_vec3_mdeg(j_get(mdl,"rotationDeg"),0,mrot);
    let mscl=m_take(24);puppy_pcb3d_read_vec3_mdeg(j_get(mdl,"scale"),1000,mscl);

    let cx=cg_cos(load64(mrot));let sx=cg_sin(load64(mrot));
    let cy=cg_cos(load64(mrot+8));let sy=cg_sin(load64(mrot+8));
    let cz=cg_cos(load64(mrot+16));let sz=cg_sin(load64(mrot+16));
    let cr=cg_cos(rot*1000);let sr=cg_sin(rot*1000);

    let vnm=m_take(vc*24);
    let p=pc_first(verts);let i=0;
    while p && i<vc {
        let c=pc_first(p);
        let vx=0;let vy=0;let vz=0;
        if c {vx=cg_number(c);c=load64(c+24);}
        if c {vy=cg_number(c);c=load64(c+24);}
        if c {vz=cg_number(c);}
        // 1. Scale (mscl is in thousandths, i.e. 1000 = 1.0)
        vx=(vx*load64(mscl))/1000;
        vy=(vy*load64(mscl+8))/1000;
        vz=(vz*load64(mscl+16))/1000;
        // 2. Euler X, Y, Z
        let y1=(vy*cx-vz*sx)/1000000;let z1=(vy*sx+vz*cx)/1000000;
        vy=y1;vz=z1;
        let x2=(vx*cy+vz*sy)/1000000;let z2=(-vx*sy+vz*cy)/1000000;
        vx=x2;vz=z2;
        let x3=(vx*cz-vy*sz)/1000000;let y3=(vx*sz+vy*cz)/1000000;
        vx=x3+load64(off);vy=y3+load64(off+8);vz=vz+load64(off+16);
        // 3. Placement rotation & board side
        if side<0 {vx=-vx;}
        let wx=ox*1000+(vx*cr-vy*sr)/1000000;
        let wy=oy*1000+(vx*sr+vy*cr)/1000000;
        let wz=thick*1000+vz;
        if side<0 {wz=-vz;}
        store64(vnm+i*24,wx);store64(vnm+i*24+8,wy);store64(vnm+i*24+16,wz);
        p=load64(p+24);i=i+1;
    }

    let t=pc_first(tris);
    while t {
        let t1=load64(t+24);
        let t2=0;if t1 {t2=load64(t1+24);}
        if t1 && t2 {
            let i0=j_value(t);let i1=j_value(t1);let i2=j_value(t2);
            if side<0 {let tmp=i1;i1=i2;i2=tmp;}
            if i0>=0 && i0<vc && i1>=0 && i1<vc && i2>=0 && i2<vc {
                puppy_pcb3d_push_v_nm(buf,load64(vnm+i0*24),load64(vnm+i0*24+8),load64(vnm+i0*24+16),pose,scale,rgb,mat_id);
                puppy_pcb3d_push_v_nm(buf,load64(vnm+i1*24),load64(vnm+i1*24+8),load64(vnm+i1*24+16),pose,scale,rgb,mat_id);
                puppy_pcb3d_push_v_nm(buf,load64(vnm+i2*24),load64(vnm+i2*24+8),load64(vnm+i2*24+16),pose,scale,rgb,mat_id);
            }
            t=load64(t2+24);
        }else {t=0;}
    }
    return 1;
}

// --- 3D Component Package Builder ---
fn puppy_pcb3d_emit_package(buf,pose,scale,comp,pl,ox,oy,thick) {
    let rot=puppy_pcb_norm_rot(j_integer(pl,"rotation"));
    let side=1;if m_eq(j_string(pl,"side"),"back") {side=-1;}
    let mdl=j_get(pl,"model3d");
    if !mdl || j_kind(mdl)!=4 {mdl=j_get(comp,"model3d");}
    if mdl && j_kind(mdl)==4 && (j_get(mdl,"parts") || (j_get(mdl,"vertices") && j_get(mdl,"triangles"))) {
        if puppy_pcb3d_emit_custom_model(buf,pose,scale,mdl,ox,oy,rot,side,thick) {return 1;}
    }
    let fp=puppy_pcb_infer_footprint(comp,j_string(pl,"footprint"));
    let ref=j_string(comp,"reference");
    let val=j_string(comp,"value");
    let z_base=thick;let dz=1;
    if side<0 {z_base=0;dz=-1;}

    if m_eq(fp,"DF40HC(3.0)-100DS-0.4V") {
        // Recessed socket for the plug on the underside of a daughterboard.
        let floor=z_base+dz*1600;let rim=z_base+dz*2900;
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-11300,-1500,z_base,11300,1500,floor,0x35312e,5);
        let edge=-1;
        while edge<=1 {
            let x=edge*11050;let y=edge*1290;
            puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,x-250,-1500,floor,x+250,1500,rim,0x584d40,5);
            puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-10800,y-210,floor,10800,y+210,rim,0x584d40,5);
            edge=edge+2;
        }
        return 1;
    }

    // LED_D5_P2_54 (through-hole domed/cylindrical LED)
    if m_eq(fp,"LED_D5_P2_54") {
        let p=m_take(16);
        puppy_pcb_rot_pt(1270,0,rot,side,p);
        let lx=ox+load64(p);let ly=oy+load64(p+8);
        let col=0xdc443c;
        if m_len(val)>=5 && (m_eq(m_slice(val,5),"Green") || m_eq(m_slice(val,5),"GREEN")) {col=0x38cc74;}
        puppy_pcb3d_cyl(buf,pose,scale,lx,ly,z_base+dz*400,z_base+dz*1400,2800,14,col,9);
        puppy_pcb3d_cyl(buf,pose,scale,lx,ly,z_base+dz*1400,z_base+dz*6800,2500,14,col,9);
        puppy_pcb3d_cyl(buf,pose,scale,ox,oy,z_base-dz*1800,z_base+dz*1200,250,8,0xcfd6dc,1);
        puppy_pcb_rot_pt(2540,0,rot,side,p);
        puppy_pcb3d_cyl(buf,pose,scale,ox+load64(p),oy+load64(p+8),z_base-dz*1800,z_base+dz*1200,250,8,0xcfd6dc,1);
        return 1;
    }

    // AXIAL_P7_62 (through-hole axial resistor/diode)
    if m_eq(fp,"AXIAL_P7_62") {
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,1300,-1250,z_base+dz*600,6320,1250,z_base+dz*3100,0xc6a26f,6);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-200,-200,z_base+dz*50,200,200,z_base+dz*1900,0xcfd6dc,1);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,7420,-200,z_base+dz*50,7820,200,z_base+dz*1900,0xcfd6dc,1);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,0,-200,z_base+dz*1600,7620,200,z_base+dz*2000,0xcfd6dc,1);
        return 1;
    }

    // SMD 0603_LED
    if m_eq(fp,"0603_LED") {
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-950,-550,z_base+dz*60,950,550,z_base+dz*350,0xd6dce0,5);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-550,-420,z_base+dz*350,550,420,z_base+dz*950,0x36d47a,9);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-1050,-550,z_base+dz*40,-750,550,z_base+dz*400,0xcfd6dc,1);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,750,-550,z_base+dz*40,1050,550,z_base+dz*400,0xcfd6dc,1);
        return 1;
    }

    // SMD Passive Chips (0603, 0805, 1206, SMD_1206_OVAL)
    if m_eq(fp,"0603") || m_eq(fp,"0805") || m_eq(fp,"1206") || m_eq(fp,"SMD_1206_OVAL") {
        let len=1600;let wid=850;let ht=550;let xshift=0;
        if m_eq(fp,"0805") {len=2100;wid=1250;ht=700;}
        else if m_eq(fp,"1206") {len=3200;wid=1600;ht=800;}
        else if m_eq(fp,"SMD_1206_OVAL") {len=3200;wid=1600;ht=800;xshift=1500;}
        let is_cap=(m_len(ref)>=1 && load8(ref)==67);
        let body_col=0x23282c;let body_mat=5;
        if is_cap {body_col=0xb88e5a;body_mat=6;}
        let cap_w=len/5;
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,xshift-len/2+cap_w,-wid/2,z_base+dz*40,xshift+len/2-cap_w,wid/2,z_base+dz*ht,body_col,body_mat);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,xshift-len/2,-wid/2,z_base+dz*30,xshift-len/2+cap_w,wid/2,z_base+dz*(ht+30),0xd0d7dd,1);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,xshift+len/2-cap_w,-wid/2,z_base+dz*30,xshift+len/2,wid/2,z_base+dz*(ht+30),0xd0d7dd,1);
        return 1;
    }

    // SOT-223 Voltage Regulator / Power Transistor
    if m_eq(fp,"SOT-223") {
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-3250,-1750,z_base+dz*150,3250,1750,z_base+dz*1650,0x1e2226,5);
        // Tab + 3 leads
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-1500,1650,z_base+dz*60,1500,3400,z_base+dz*450,0xd0d7dd,1);
        let k=-1;
        while k<=1 {
            puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,k*2300-450,-3400,z_base+dz*60,k*2300+450,-1700,z_base+dz*420,0xd0d7dd,1);
            k=k+1;
        }
        return 1;
    }

    // USB Type-C Receptacle (metal shield, recessed port cavity & center tongue, SMD leads)
    if m_eq(fp,"USB_C") || m_eq(fp,"USB-C") || m_eq(fp,"USB-C-16P") || m_eq(fp,"USB_C_Receptacle") {
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-4400,-3500,z_base+dz*120,4400,3200,z_base+dz*3200,0xc6cfd6,1);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-3800,2600,z_base+dz*500,3800,3600,z_base+dz*2700,0x1a1e22,5);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-3100,2900,z_base+dz*1350,3100,3650,z_base+dz*1850,0x343c44,5);
        let pads=puppy_pcb_footprint_pads(comp,fp,0);
        let i=0;let n=cg_count(pads);
        while i<n {
            let lp=cg_at(pads,i);let lx=load64(lp+8);
            puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,lx-240,-3500,z_base+dz*40,lx+240,-2100,z_base+dz*420,0xd6dde2,1);
            i=i+1;
        }
        return 1;
    }

    // ESP32-WROOM Wireless Module (dark carrier PCB, brushed metal shield can, gold PCB antenna)
    if m_eq(fp,"ESP32-WROOM") || m_eq(fp,"ESP32-S3-WROOM-1") || m_eq(fp,"ESP32-WROOM-32") {
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-8900,-11900,z_base+dz*60,8900,11900,z_base+dz*860,0x1d2329,5);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-7800,-11000,z_base+dz*860,7800,4000,z_base+dz*3200,0xcfd6dc,1);
        // Gold meandering PCB antenna traces in upper keepout region (y = +5500 .. +11200)
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-6200,5600,z_base+dz*860,6200,6300,z_base+dz*940,0xe2b856,3);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-6200,5600,z_base+dz*860,-5300,10800,z_base+dz*940,0xe2b856,3);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-6200,10100,z_base+dz*860,2600,10800,z_base+dz*940,0xe2b856,3);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,1700,7200,z_base+dz*860,2600,10800,z_base+dz*940,0xe2b856,3);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,1700,7200,z_base+dz*860,6200,7900,z_base+dz*940,0xe2b856,3);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,5300,7200,z_base+dz*860,6200,10800,z_base+dz*940,0xe2b856,3);
        let pads=puppy_pcb_footprint_pads(comp,fp,0);
        let i=0;let n=cg_count(pads);
        while i<n {
            let lp=cg_at(pads,i);let lx=load64(lp+8);let ly=load64(lp+16);
            let x0=lx-600;let x1=lx+300;
            if lx<0 {x0=lx-300;x1=lx+600;}
            puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,x0,ly-420,z_base+dz*40,x1,ly+420,z_base+dz*720,0xd6dde2,1);
            i=i+1;
        }
        return 1;
    }

    // JST-PH 2.0 mm Vertical Shrouded Battery / Servo Headers
    if m_eq(fp,"JST_PH_2") || m_eq(fp,"JST-PH-2") || m_eq(fp,"JST_PH_3") || m_eq(fp,"JST-PH-3") {
        let body=m_take(32);
        let pads=puppy_pcb_footprint_pads(comp,fp,body);
        let bx0=load64(body);let by0=load64(body+8);let bx1=load64(body+16);let by1=load64(body+24);
        let col=0xebeae4;
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,bx0,by0,z_base+dz*80,bx1,by1,z_base+dz*1200,col,5);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,bx0,by1-650,z_base+dz*1200,bx1,by1,z_base+dz*6000,col,5);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,bx0,by0,z_base+dz*1200,bx1,by0+650,z_base+dz*6000,col,5);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,bx0,by0,z_base+dz*1200,bx0+650,by1,z_base+dz*6000,col,5);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,bx1-650,by0,z_base+dz*1200,bx1,by1,z_base+dz*6000,col,5);
        let p=m_take(16);let i=0;let n=cg_count(pads);
        while i<n {
            let lp=cg_at(pads,i);
            puppy_pcb_rot_pt(load64(lp+8),load64(lp+16),rot,side,p);
            let px=ox+load64(p);let py=oy+load64(p+8);
            puppy_pcb3d_box(buf,pose,scale,px-250,py-250,z_base-dz*1800,px+250,py+250,z_base+dz*4600,0xd8dfe4,1);
            i=i+1;
        }
        return 1;
    }

    // SOT-23-6 (BMS / USB ESD Protection IC)
    if m_eq(fp,"SOT-23-6") {
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,-950,-1900,z_base+dz*120,950,1900,z_base+dz*1120,0x1d2126,5);
        let pads=puppy_pcb_footprint_pads(comp,fp,0);
        let i=0;let n=cg_count(pads);
        while i<n {
            let lp=cg_at(pads,i);let lx=load64(lp+8);let ly=load64(lp+16);
            let sx0=-1900;let sx1=-900;if lx>0 {sx0=900;sx1=1900;}
            puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,sx0,ly-240,z_base+dz*40,sx1,ly+240,z_base+dz*460,0xd0d7dd,1);
            i=i+1;
        }
        return 1;
    }

    // Through-Hole Pin Headers (SDK & Standard)
    let is_hdr=m_eq(fp,"HEADER_1X02_P2_54") || m_eq(fp,"HEADER_1X03_P2_54") || m_eq(fp,"HEADER_2X02_P2_54")
        || m_eq(fp,"PinHeader_1x02") || m_eq(fp,"Header_1x02") || m_eq(fp,"PinHeader_1x03") || m_eq(fp,"Header_1x03")
        || m_eq(fp,"PinHeader_1x04") || m_eq(fp,"Header_1x04") || m_eq(fp,"PinHeader_2x02") || m_eq(fp,"Header_2x02");
    if is_hdr {
        let body=m_take(32);
        let pads=puppy_pcb_footprint_pads(comp,fp,body);
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,
            load64(body),load64(body+8),z_base+dz*60,
            load64(body+16),load64(body+24),z_base+dz*2560,0x22272c,5);
        let p=m_take(16);
        let i=0;let n=cg_count(pads);
        while i<n {
            let lp=cg_at(pads,i);
            puppy_pcb_rot_pt(load64(lp+8),load64(lp+16),rot,side,p);
            let px=ox+load64(p);let py=oy+load64(p+8);
            puppy_pcb3d_box(buf,pose,scale,px-320,py-320,z_base-dz*2200,px+320,py+320,z_base+dz*8200,0xe2b856,3);
            i=i+1;
        }
        return 1;
    }

    // Multi-pin IC Packages (TQFP, SOIC, DIP, parametric fallback)
    let body=m_take(32);
    let pads=puppy_pcb_footprint_pads(comp,fp,body);
    let bx0=load64(body);let by0=load64(body+8);let bx1=load64(body+16);let by1=load64(body+24);
    let bh_z=1400;
    if m_len(fp)>=3 && m_eq(m_slice(fp,3),"DIP") {bh_z=2800;}
    puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,bx0,by0,z_base+dz*120,bx1,by1,z_base+dz*bh_z,0x1d2126,5);
    // Pin-1 orientation marker on top of IC package
    puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,bx0+450,by1-950,z_base+dz*bh_z,bx0+950,by1-450,z_base+dz*(bh_z+60),0xb8c2c8,5);

    // Metallic IC pins bridging from IC body to pads
    let b_mid=(bx0+bx1)/2;
    let p=m_take(16);
    let i=0;let n=cg_count(pads);
    while i<n {
        let lp=cg_at(pads,i);
        let lx=load64(lp+8);let ly=load64(lp+16);
        let is_tht=load64(lp+56);
        let span_x0=bx0;let span_x1=lx;
        if lx>b_mid {span_x0=bx1;span_x1=lx;}
        if span_x1<span_x0 {let tmp=span_x0;span_x0=span_x1;span_x1=tmp;}
        if span_x1-span_x0<400 {span_x0=lx-300;span_x1=lx+300;}
        puppy_pcb3d_comp_box(buf,pose,scale,ox,oy,rot,side,span_x0,ly-250,z_base+dz*60,span_x1,ly+250,z_base+dz*520,0xd0d7dd,1);
        if is_tht {
            puppy_pcb_rot_pt(lx,ly,rot,side,p);
            let px=ox+load64(p);let py=oy+load64(p+8);
            puppy_pcb3d_box(buf,pose,scale,px-240,py-240,z_base-dz*1800,px+240,py+240,z_base+dz*520,0xd0d7dd,1);
        }
        i=i+1;
    }
    return 1;
}

// Append complete 3D geometry of a board into `buf` (28-byte shader vertices).
// `pose`/`scale` optionally transform local board coords (in nm) into assembly world space.
fn puppy_pcb3d_append_board_layers(buf,elec,board,pose,scale,include_substrate,item_buf,str_buf,inst_id,lmask) {
    if !board {return 0;}
    let is_asm=(inst_id && m_len(inst_id)>0);
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);
    let thick=puppy_pcb_mm_to_um(j_get(board,"thickness"),1600);
    if thick<200 {thick=1600;}
    puppy_pcb3d_bb_on=0;

    // 1. Drilled green FR-4 substrate
    if include_substrate && (lmask&32) {
        puppy_pcb3d_drilled_substrate(buf,pose,scale,bw,bh,thick,board);
    }

    // Board holes are unplated cuts in the substrate (NPTH drill file).
    // Only vias and actual through-hole pads contribute plated material.
    let xy=m_take(16);let xy2=m_take(16);

    // 3. Copper Zones
    let show_routing=1;
    let overlay=j_get(board,"assemblyShowRouting");
    if overlay && m_len(inst_id) && !j_value(overlay) {show_routing=0;}
    if show_routing && (lmask&64) {
        let zn=pc_first(j_get(board,"zones"));
        while zn {
            let zlay=j_string(zn,"layer");
            let is_bz=m_eq(zlay,"B.Cu");let is_in1=m_eq(zlay,"In1.Cu");let is_in2=m_eq(zlay,"In2.Cu");
            let show_z=(is_bz && (lmask&2)) || (m_eq(zlay,"F.Cu") && (lmask&1)) || (!is_asm && ((is_in1 && (lmask&256)) || (is_in2 && (lmask&512))));
            if show_z {
                let ol=j_get(zn,"outline");
                let z=thick;let color=0x27734f;
                if is_bz {z=-35;color=0x1f5976;}
                else if is_in1 {z=thick-180;color=0x2aa8b2;}
                else if is_in2 {z=145;color=0xd49834;}
                puppy_pcb3d_extrude_profile(buf,pose,scale,ol,z,z+35,color,4);
            }
            zn=load64(zn+24);
        }
    }

    // 4. Copper Tracks (raised above solder mask / zones for crisp 3D relief)
    let track_n=cg_j_count(j_get(board,"tracks"));
    let via_n=cg_j_count(j_get(board,"vias"));
    let skip_caps=(track_n>300);
    let via_segs=8;if via_n>150 {via_segs=6;}
    if show_routing && ((lmask&1) || (lmask&2) || (!is_asm && ((lmask&256) || (lmask&512)))) {
        let tr=pc_first(j_get(board,"tracks"));
        while tr {
            let tlay=j_string(tr,"layer");
            let is_b=m_eq(tlay,"B.Cu");let is_in1=m_eq(tlay,"In1.Cu");let is_in2=m_eq(tlay,"In2.Cu");
            let show_t=(is_b && (lmask&2)) || (m_eq(tlay,"F.Cu") && (lmask&1)) || (!is_asm && ((is_in1 && (lmask&256)) || (is_in2 && (lmask&512))));
            if show_t && puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
                let tnid="";if !is_asm {tnid=j_string(tr,"net_id");}
                let tv0=load64(buf+8)/28;
                if !is_asm && item_buf && m_len(tnid) {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                let x0=load64(xy);let y0=load64(xy+8);
                let x1=load64(xy2);let y1=load64(xy2+8);
                let tw=puppy_pcb_mm_to_um(j_get(tr,"width"),300);
                let z0=thick+25;let z1=thick+85;let col=0xd87e48;
                if is_b {z0=-85;z1=-25;col=0x4f98dd;}
                else if is_in1 {z0=thick-180;z1=thick-120;col=0x2aa8b2;}
                else if is_in2 {z0=120;z1=180;col=0xd49834;}
                let dx=x1-x0;let dy=y1-y0;
                let len=puppy_pcb_isqrt(dx*dx+dy*dy);
                if is_asm {
                    let zf=z1;if is_b {zf=z0;}
                    if len>0 {
                        let udx=(dx*1000000)/len;let udy=(dy*1000000)/len;
                        puppy_pcb3d_track_flat(buf,pose,scale,(x0+x1)/2,(y0+y1)/2,zf,len/2,tw/2,udx,udy,is_b,col,4);
                    }else {
                        let r=tw/2;
                        puppy_pcb3d_flat_quad(buf,pose,scale,x0-r,y0-r,x0+r,y0+r,zf,is_b,col,4);
                    }
                }else {
                    if len>0 {
                        let udx=(dx*1000000)/len;let udy=(dy*1000000)/len;
                        puppy_pcb3d_track_bar(buf,pose,scale,(x0+x1)/2,(y0+y1)/2,z0,z1,len/2,tw/2,udx,udy,is_b,col,4);
                    }
                    if !skip_caps {
                        puppy_pcb3d_cap_hex(buf,pose,scale,x0,y0,z0,z1,tw/2,is_b,col,4);
                        puppy_pcb3d_cap_hex(buf,pose,scale,x1,y1,z0,z1,tw/2,is_b,col,4);
                    }else if len==0 {
                        puppy_pcb3d_cap_hex(buf,pose,scale,x0,y0,z0,z1,tw/2,is_b,col,4);
                    }
                    let tv1=load64(buf+8)/28;
                    if item_buf && m_len(tnid) {
                        let pa=m_take(24);let pb=m_take(24);
                        let zm=((z0+z1)/2)*1000;
                        puppy_pcb3d_xform_pt(x0*1000,y0*1000,zm,pose,scale,pa);
                        puppy_pcb3d_xform_pt(x1*1000,y1*1000,zm,pose,scale,pb);
                        let rad_nm=puppy_pcb3d_scale_rad((tw*1000)/2,scale);
                        puppy_pcb3d_push_item_geom(item_buf,str_buf,2,tnid,inst_id,tnid,tv0,tv1,1,
                            load64(pa),load64(pa+8),load64(pa+16),load64(pb),load64(pb+8),load64(pb+16),rad_nm);
                    }
                }
            }
            tr=load64(tr+24);
        }
    }

    // 5. Vias
    if show_routing && (lmask&4) {
        let vi=pc_first(j_get(board,"vias"));
        while vi {
            if puppy_pcb_xy_um(j_get(vi,"at"),xy) {
                let vx=load64(xy);let vy=load64(xy+8);
                let vd=puppy_pcb_mm_to_um(j_get(vi,"diameter"),1000);
                if is_asm {
                    let hr=vd/2;
                    puppy_pcb3d_bb_on=0;
                    puppy_pcb3d_flat_quad(buf,pose,scale,vx-hr,vy-hr,vx+hr,vy+hr,thick+95,0,0xd2dae0,1);
                    puppy_pcb3d_flat_quad(buf,pose,scale,vx-hr,vy-hr,vx+hr,vy+hr,-95,1,0xd2dae0,1);
                }else {
                    let vnid=j_string(vi,"net_id");
                    let dr=puppy_pcb_mm_to_um(j_get(vi,"drill"),500);
                    if dr>=vd {dr=vd/2;}
                    let vrad=puppy_pcb3d_scale_rad((vd*1000)/2,scale);
                    let pt=m_take(24);

                    let vv0=load64(buf+8)/28;
                    if item_buf && m_len(vnid) {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                    puppy_pcb3d_ring_exposed(buf,pose,scale,vx,vy,thick,thick+95,dr/2,vd/2,via_segs,0,0xd2dae0,1);
                    let vv_top=load64(buf+8)/28;
                    if item_buf && m_len(vnid) && vv_top>vv0 {
                        puppy_pcb3d_xform_pt(vx*1000,vy*1000,(thick+50)*1000,pose,scale,pt);
                        puppy_pcb3d_push_item_geom(item_buf,str_buf,2,vnid,inst_id,vnid,vv0,vv_top,1,
                            load64(pt),load64(pt+8),load64(pt+16),load64(pt),load64(pt+8),load64(pt+16),vrad);
                    }

                    if item_buf && m_len(vnid) {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                    puppy_pcb3d_ring_exposed(buf,pose,scale,vx,vy,-95,0,dr/2,vd/2,via_segs,1,0xd2dae0,1);
                    let vv_bot=load64(buf+8)/28;
                    if item_buf && m_len(vnid) && vv_bot>vv_top {
                        puppy_pcb3d_xform_pt(vx*1000,vy*1000,-50000,pose,scale,pt);
                        puppy_pcb3d_push_item_geom(item_buf,str_buf,2,vnid,inst_id,vnid,vv_top,vv_bot,1,
                            load64(pt),load64(pt+8),load64(pt+16),load64(pt),load64(pt+8),load64(pt+16),vrad);
                    }

                    if item_buf && m_len(vnid) {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                    puppy_pcb3d_barrel(buf,pose,scale,vx,vy,0,thick,dr/2,6,0xbcc4ca,1);
                    let vv1=load64(buf+8)/28;
                    if item_buf && m_len(vnid) && vv1>vv_bot {
                        puppy_pcb3d_push_item_geom(item_buf,str_buf,2,vnid,inst_id,vnid,vv_bot,vv1,4,0,0,0,0,0,0,0);
                    }
                }
            }
            vi=load64(vi+24);
        }
    }

    // 6. Pads & 3D Component Packages
    let need_nets=0;if !is_asm && item_buf {need_nets=1;}
    let inf=0x3fffffffffffffff;
    let comp_bbox=m_take(32);
    let silk_labels=0;
    if !is_asm && (lmask&24) {silk_labels=puppy_pcb_solve_silk_labels(elec,board,bw,bh);}
    let pl=pc_first(j_get(board,"placements"));
    let pl_idx=0;
    while pl {
        let cid=j_string(pl,"component_id");
        let comp=puppy_netlist_find_component(elec,cid);
        if comp {
            let comp_v0=load64(buf+8)/28;
            let cx0=inf;let cy0=inf;let cz0=inf;
            let cx1=-inf;let cy1=-inf;let cz1=-inf;
            let wpads=cg_array();
            puppy_pcb_placement_world_pads_ex(elec,pl,comp,0,wpads,comp_bbox,need_nets);
            let k=0;let pk=cg_count(wpads);
            while k<pk {
                let wp=cg_at(wpads,k);
                let wx=load64(wp);let wy=load64(wp+8);
                let pw=load64(wp+16);let ph=load64(wp+24);
                let drill=load64(wp+32);let pm=load64(wp+40);
                let pnid=load64(wp+56);
                let pv0=load64(buf+8)/28;
                if drill>0 {
                    if (lmask&1) || (lmask&2) || (!is_asm && (lmask&4)) {
                        let r_out=pw/2;if ph/2>r_out {r_out=ph/2;}
                        let prad=puppy_pcb3d_scale_rad(r_out*1000,scale);
                        let pt=m_take(24);
                        if lmask&1 {
                            let tv0=load64(buf+8)/28;
                            if item_buf {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                            if is_asm {puppy_pcb3d_flat_hex(buf,pose,scale,wx,wy,thick+95,r_out,0,0xe4ba58,3);}
                            else {puppy_pcb3d_ring_exposed(buf,pose,scale,wx,wy,thick,thick+95,drill/2,r_out,8,0,0xe4ba58,3);}
                            let tv1=load64(buf+8)/28;
                            if item_buf && tv1>tv0 {
                                if puppy_pcb3d_bb_x0<cx0 {cx0=puppy_pcb3d_bb_x0;}if puppy_pcb3d_bb_y0<cy0 {cy0=puppy_pcb3d_bb_y0;}if puppy_pcb3d_bb_z0<cz0 {cz0=puppy_pcb3d_bb_z0;}
                                if puppy_pcb3d_bb_x1>cx1 {cx1=puppy_pcb3d_bb_x1;}if puppy_pcb3d_bb_y1>cy1 {cy1=puppy_pcb3d_bb_y1;}if puppy_pcb3d_bb_z1>cz1 {cz1=puppy_pcb3d_bb_z1;}
                                if !is_asm && m_len(pnid) {
                                    puppy_pcb3d_xform_pt(wx*1000,wy*1000,(thick+50)*1000,pose,scale,pt);
                                    puppy_pcb3d_push_item_geom(item_buf,str_buf,2,pnid,inst_id,pnid,tv0,tv1,1,
                                        load64(pt),load64(pt+8),load64(pt+16),load64(pt),load64(pt+8),load64(pt+16),prad);
                                }
                            }
                        }
                        if lmask&2 {
                            let bv0=load64(buf+8)/28;
                            if item_buf {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                            if is_asm {puppy_pcb3d_flat_hex(buf,pose,scale,wx,wy,-95,r_out,1,0xe4ba58,3);}
                            else {puppy_pcb3d_ring_exposed(buf,pose,scale,wx,wy,-95,0,drill/2,r_out,8,1,0xe4ba58,3);}
                            let bv1=load64(buf+8)/28;
                            if item_buf && bv1>bv0 {
                                if puppy_pcb3d_bb_x0<cx0 {cx0=puppy_pcb3d_bb_x0;}if puppy_pcb3d_bb_y0<cy0 {cy0=puppy_pcb3d_bb_y0;}if puppy_pcb3d_bb_z0<cz0 {cz0=puppy_pcb3d_bb_z0;}
                                if puppy_pcb3d_bb_x1>cx1 {cx1=puppy_pcb3d_bb_x1;}if puppy_pcb3d_bb_y1>cy1 {cy1=puppy_pcb3d_bb_y1;}if puppy_pcb3d_bb_z1>cz1 {cz1=puppy_pcb3d_bb_z1;}
                                if !is_asm && m_len(pnid) {
                                    puppy_pcb3d_xform_pt(wx*1000,wy*1000,-50000,pose,scale,pt);
                                    puppy_pcb3d_push_item_geom(item_buf,str_buf,2,pnid,inst_id,pnid,bv0,bv1,1,
                                        load64(pt),load64(pt+8),load64(pt+16),load64(pt),load64(pt+8),load64(pt+16),prad);
                                }
                            }
                        }
                        if !is_asm && (lmask&4) {
                            let dv0=load64(buf+8)/28;
                            if item_buf {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                            puppy_pcb3d_barrel(buf,pose,scale,wx,wy,0,thick,drill/2,8,0xd6ac4c,3);
                            let dv1=load64(buf+8)/28;
                            if item_buf && dv1>dv0 {
                                if puppy_pcb3d_bb_x0<cx0 {cx0=puppy_pcb3d_bb_x0;}if puppy_pcb3d_bb_y0<cy0 {cy0=puppy_pcb3d_bb_y0;}if puppy_pcb3d_bb_z0<cz0 {cz0=puppy_pcb3d_bb_z0;}
                                if puppy_pcb3d_bb_x1>cx1 {cx1=puppy_pcb3d_bb_x1;}if puppy_pcb3d_bb_y1>cy1 {cy1=puppy_pcb3d_bb_y1;}if puppy_pcb3d_bb_z1>cz1 {cz1=puppy_pcb3d_bb_z1;}
                                if m_len(pnid) {
                                    puppy_pcb3d_push_item_geom(item_buf,str_buf,2,pnid,inst_id,pnid,dv0,dv1,4,0,0,0,0,0,0,0);
                                }
                            }
                        }
                    }
                }else {
                    if item_buf {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                    let emitted=0;
                    if pm==2 {
                        if lmask&2 {
                            if is_asm {puppy_pcb3d_flat_quad(buf,pose,scale,wx-pw/2,wy-ph/2,wx+pw/2,wy+ph/2,-90,1,0x7ab4e6,3);}
                            else {puppy_pcb3d_box(buf,pose,scale,wx-pw/2,wy-ph/2,-90,wx+pw/2,wy+ph/2,0,0x7ab4e6,3);}
                            emitted=1;
                        }
                    }else if lmask&1 {
                        if is_asm {puppy_pcb3d_flat_quad(buf,pose,scale,wx-pw/2,wy-ph/2,wx+pw/2,wy+ph/2,thick+90,0,0xe4ba58,3);}
                        else {puppy_pcb3d_box(buf,pose,scale,wx-pw/2,wy-ph/2,thick,wx+pw/2,wy+ph/2,thick+90,0xe4ba58,3);}
                        emitted=1;
                    }
                    let pv1=load64(buf+8)/28;
                    if emitted && item_buf {
                        if puppy_pcb3d_bb_x0<cx0 {cx0=puppy_pcb3d_bb_x0;}if puppy_pcb3d_bb_y0<cy0 {cy0=puppy_pcb3d_bb_y0;}if puppy_pcb3d_bb_z0<cz0 {cz0=puppy_pcb3d_bb_z0;}
                        if puppy_pcb3d_bb_x1>cx1 {cx1=puppy_pcb3d_bb_x1;}if puppy_pcb3d_bb_y1>cy1 {cy1=puppy_pcb3d_bb_y1;}if puppy_pcb3d_bb_z1>cz1 {cz1=puppy_pcb3d_bb_z1;}
                        if !is_asm && m_len(pnid) {puppy_pcb3d_push_item(item_buf,str_buf,2,pnid,inst_id,pnid,pv0,pv1);}
                    }
                }
                k=k+1;
            }
            let pads_v1=load64(buf+8)/28;
            let px0=inf;let py0=inf;let pz0=inf;
            let px1=-inf;let py1=-inf;let pz1=-inf;
            let is_back_p=m_eq(j_string(pl,"side"),"back");
            if (!is_back_p && (lmask&8)) || (is_back_p && (lmask&16)) {
                if !puppy_pcb_xy_um(j_get(pl,"at"),xy) {store64(xy,10000);store64(xy+8,10000);}
                if item_buf {puppy_pcb3d_bb_reset();}else {puppy_pcb3d_bb_on=0;}
                puppy_pcb3d_emit_package(buf,pose,scale,comp,pl,load64(xy),load64(xy+8),thick);
                let comp_v1=load64(buf+8)/28;
                if item_buf && comp_v1>pads_v1 {
                    px0=puppy_pcb3d_bb_x0;py0=puppy_pcb3d_bb_y0;pz0=puppy_pcb3d_bb_z0;
                    px1=puppy_pcb3d_bb_x1;py1=puppy_pcb3d_bb_y1;pz1=puppy_pcb3d_bb_z1;
                }
            }
            let total_v1=load64(buf+8)/28;
            if item_buf && total_v1>comp_v0 {
                if total_v1>pads_v1 && px1>=px0 {
                    puppy_pcb3d_bb_x0=px0;puppy_pcb3d_bb_y0=py0;puppy_pcb3d_bb_z0=pz0;
                    puppy_pcb3d_bb_x1=px1;puppy_pcb3d_bb_y1=py1;puppy_pcb3d_bb_z1=pz1;
                }else if cx1>=cx0 {
                    puppy_pcb3d_bb_x0=cx0;puppy_pcb3d_bb_y0=cy0;puppy_pcb3d_bb_z0=cz0;
                    puppy_pcb3d_bb_x1=cx1;puppy_pcb3d_bb_y1=cy1;puppy_pcb3d_bb_z1=cz1;
                }else {
                    total_v1=comp_v0;
                }
                if total_v1>comp_v0 {
                    let lbl=j_string(comp,"reference");if !m_len(lbl) {lbl=cid;}
                    if m_len(j_string(comp,"value")) {lbl=m_cat(lbl,m_cat(" (",m_cat(j_string(comp,"value"),")")));}
                    puppy_pcb3d_push_item(item_buf,str_buf,1,cid,inst_id,lbl,comp_v0,total_v1);
                }
            }
            if !is_asm && ((!is_back_p && (lmask&8)) || (is_back_p && (lmask&16))) {
                let srec=0;if silk_labels {srec=cg_at(silk_labels,pl_idx);}
                if srec && load64(srec+8) {
                    puppy_pcb3d_bb_on=0;
                    let rz=thick+100;if is_back_p {rz=-100;}
                    puppy_pcb3d_emit_silk_text(buf,pose,scale,load64(srec+104),
                        load64(srec+16),load64(srec+24),load64(srec+32),load64(srec+40),load64(srec+48),
                        is_back_p,0,rz,0xeef3f1,5);
                }
            }
        }
        pl=load64(pl+24);
        pl_idx=pl_idx+1;
    }

    // 7. Board-level Silkscreen Markings (F.SilkS / B.SilkS)
    if !is_asm {
        puppy_pcb3d_bb_on=0;
        let tx=pc_first(j_get(board,"texts"));
        while tx {
            let s=j_string(tx,"text");
            let lay=puppy_pcb_norm_silk_layer(j_string(tx,"layer"));
            let is_b=0;if lay && m_eq(lay,"B.SilkS") {is_b=1;}
            if m_len(s) && ((!is_b && (lmask&8)) || (is_b && (lmask&16))) && puppy_pcb_xy_um(j_get(tx,"at"),xy) {
                let sz=puppy_pcb_mm_to_um(j_get(tx,"size"),1200);
                let th=puppy_pcb_mm_to_um(j_get(tx,"thickness"),(sz*16)/100);
                let rot=j_integer(tx,"rotation");
                let al=puppy_pcb_silk_align_code(j_string(tx,"align"));
                let rz=thick+100;if is_b {rz=-100;}
                puppy_pcb3d_emit_silk_text(buf,pose,scale,s,load64(xy),load64(xy+8),sz,th,rot,is_b,al,rz,0xf4f7f5,5);
            }
            tx=load64(tx+24);
        }
    }

    puppy_pcb3d_bb_on=0;
    return 1;
}

fn puppy_pcb3d_append_board_ex(buf,elec,board,pose,scale,include_substrate,item_buf,str_buf,inst_id) {
    return puppy_pcb3d_append_board_layers(buf,elec,board,pose,scale,include_substrate,item_buf,str_buf,inst_id,1023);
}

fn puppy_pcb3d_append_board(buf,elec,board,pose,scale,include_substrate) {
    return puppy_pcb3d_append_board_ex(buf,elec,board,pose,scale,include_substrate,0,0,"");
}

// --- Standalone 3D View Inside PCB Editor (uses Main 3D Viewport Camera & View Cube) ---
fn puppy_pcb3d_ensure_mesh(project,board) {
    puppy_pcb3d_init();
    if puppy_pcb3d_mesh && puppy_pcb3d_cache_gen==puppy_doc_gen && puppy_pcb3d_cache_bidx==puppy_pcb_board_idx && puppy_pcb3d_cache_lmask==puppy_pcb_layer_mask {
        if puppy_pcb3d_fit_pending && puppy_pcb3d_cam_active {
            puppy_pcb3d_fit_dims(puppy_pcb3d_bw_um,puppy_pcb3d_bh_um,puppy_pcb3d_thick_um);
        }
        return 1;
    }
    puppy_pcb3d_hov_clear();
    if !project {
        project=puppy_project_ro();
        board=puppy_pcb_active_board(project);
    }
    puppy_pcb3d_is_studio=cad_project_is_studio(project);
    puppy_pcb3d_free_items(0);
    if !board {
        puppy_pcb3d_vert_count=0;
        puppy_pcb3d_drc_errs=0;
        puppy_pcb3d_drc_warns=0;
        puppy_pcb3d_bw_um=60000;puppy_pcb3d_bh_um=40000;puppy_pcb3d_thick_um=1600;
        puppy_pcb3d_cache_gen=puppy_doc_gen;
        puppy_pcb3d_cache_bidx=puppy_pcb_board_idx;
        puppy_pcb3d_cache_lmask=puppy_pcb_layer_mask;
        return 1;
    }
    let elec=puppy_netlist_electrical(project);
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    puppy_pcb3d_bw_um=load64(wh);puppy_pcb3d_bh_um=load64(wh+8);
    puppy_pcb3d_thick_um=puppy_pcb_mm_to_um(j_get(board,"thickness"),1600);
    let bid=j_string(board,"id");
    if !puppy_pcb3d_board_id || !m_eq(puppy_pcb3d_board_id+24,bid) {
        if puppy_pcb3d_board_id {puppy_drop(puppy_pcb3d_board_id);}
        puppy_pcb3d_board_id=puppy_snapshot(bid);
        puppy_pcb3d_fit_pending=1;
    }
    let buf=puppy_pcb3d_dbuf_new(262144);
    let item_buf=puppy_pcb3d_dbuf_new(32768);
    let str_buf=puppy_pcb3d_dbuf_new(16384);
    let nul=m_take(8);store64(nul,0);puppy_pcb3d_dbuf_append(str_buf,nul,1);
    puppy_pcb3d_append_board_layers(buf,elec,board,0,0,1,item_buf,str_buf,"",puppy_pcb_layer_mask);
    let nz=m_take(8);let nb=m_take(8);
    puppy_pcb3d_items=puppy_pcb3d_dbuf_copy_out(item_buf,160,nz,nb);
    puppy_pcb3d_items_n=load64(nz);puppy_pcb3d_items_bytes=load64(nb);
    puppy_pcb3d_strs=puppy_pcb3d_dbuf_copy_out(str_buf,1,nz,nb);
    puppy_pcb3d_strs_bytes=load64(nb);
    let count=load64(buf+8)/28;
    let ok=1;
    if !puppy_pcb3d_mesh {
        puppy_pcb3d_mesh=puppy_shaded_mesh();
        if !puppy_pcb3d_mesh {ok=0;}
    }
    if ok && count>0 && !render_mesh_upload(puppy_pcb3d_mesh,load64(buf),count,0x88e4) {ok=0;}
    puppy_pcb3d_dbuf_free(buf);
    puppy_pcb3d_dbuf_free(item_buf);
    puppy_pcb3d_dbuf_free(str_buf);
    if !ok {return 0;}
    puppy_pcb3d_vert_count=count;
    puppy_pcb_ensure_cache(project);
    puppy_pcb3d_drc_errs=puppy_pcb_c_errs;
    puppy_pcb3d_drc_warns=puppy_pcb_c_warns;
    puppy_pcb3d_cache_gen=puppy_doc_gen;
    puppy_pcb3d_cache_bidx=puppy_pcb_board_idx;
    puppy_pcb3d_cache_lmask=puppy_pcb_layer_mask;
    if puppy_pcb3d_fit_pending && puppy_pcb3d_cam_active {
        puppy_pcb3d_fit_dims(puppy_pcb3d_bw_um,puppy_pcb3d_bh_um,puppy_pcb3d_thick_um);
    }
    return 1;
}

fn puppy_pcb3d_ray_hit_dims(bx_nm,by_nm,bz_nm,ray) {
    if bx_nm<=0 || by_nm<=0 || bz_nm<=0 || !ray {return 0;}
    let orig=load64(ray);let dir=load64(ray+8);
    let tmin=-0x3fffffffffffffff;let tmax=0x3fffffffffffffff;
    let axis=0;
    while axis<3 {
        let hi=bx_nm;if axis==1 {hi=by_nm;}else if axis==2 {hi=bz_nm;}
        let o=load64(orig+axis*8);let d=load64(dir+axis*8);
        if cg_abs(d)<100 {
            if o<0 || o>hi {return 0;}
        }else {
            let t0=(-o*1000)/d;
            let t1=((hi-o)*1000)/d;
            if t0>t1 {let tmp=t0;t0=t1;t1=tmp;}
            if t0>tmin {tmin=t0;}
            if t1<tmax {tmax=t1;}
            if tmin>tmax {return 0;}
        }
        axis=axis+1;
    }
    if tmax<0 {return 0;}
    let thit=tmin;if thit<0 {thit=tmax;}
    return cg_v(puppy_ray_at(ray,thit),0,0);
}

fn puppy_pcb3d_hit_id_cached(is_studio,lx,ly,pw,ph) {
    if puppy_pcb_layers_open {
        let lhid=puppy_pcb_layers_hit(pw,ph,lx,ly);
        if lhid {return lhid;}
    }
    if ly>=7 && ly<33 {
        if lx>=54 && lx<86 {return 1;}    // 2D
        if lx>=90 && lx<122 {return 2;}   // 3D
        if lx>=132 && lx<172 {return 3;}  // Top
        if lx>=176 && lx<232 {return 4;}  // Bottom
        if lx>=236 && lx<270 {return 5;}  // Iso
        if lx>=276 && lx<330 {return 6;}  // Layers
        if !is_studio && pw>=700 {
            if lx>=pw-274 && lx<pw-206 {return 25;} // Sync 3D
        }
        if lx>=pw-202 && lx<pw-170 {return 21;} // Fit
        if lx>=pw-166 && lx<pw-108 {return 22;} // Circuit
        if lx>=pw-104 && lx<pw-10 {return 24;}  // Back to 3D
        return 0;
    }
    if ly>=ph-26 {
        if lx>=pw-118 && lx<pw-10 {return 30;} // DRC pill
        if lx>=pw-236 && lx<pw-188 {return 31;} // Persp/Ortho toggle
    }
    return 0;
}

fn puppy_pcb3d_draw_strip(slot,rgb,pw,sh,sx,sy,win_w,win_h,pw_px,ph_px) {
    let tid=puppy_pcb3d_hdr_tex;
    if slot==1 {tid=puppy_pcb3d_ftr_tex;}
    else if slot==2 {tid=puppy_pcb3d_lay_tex;}
    if !tid {
        tid=render_rgba_texture(puppy_device);
        if !tid {return 0;}
        if slot==1 {puppy_pcb3d_ftr_tex=tid;}
        else if slot==2 {puppy_pcb3d_lay_tex=tid;}
        else {puppy_pcb3d_hdr_tex=tid;}
    }
    if rgb {puppy_ui_upload(tid,rgb,pw,sh);}
    let x0=sx*pw_px/win_w;let x1=(sx+pw)*pw_px/win_w;
    let y0=ph_px-(sy+sh)*ph_px/win_h;let y1=ph_px-sy*ph_px/win_h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,tid,x0,y0,x1-x0,y1-y0);
}

fn puppy_pcb3d_has_item(is_scene,kind,id) {
    if !kind || !id || !m_len(id) {return 0;}
    let items=puppy_pcb3d_items;let n=puppy_pcb3d_items_n;let strs=puppy_pcb3d_strs;
    if is_scene {items=puppy_pcb3d_scene_items;n=puppy_pcb3d_scene_items_n;strs=puppy_pcb3d_scene_strs;}
    if !items || !strs || n<=0 {return 0;}
    let i=0;
    while i<n {
        let rec=items+i*160;
        if load64(rec)==kind && m_eq(strs+load64(rec+8),id) {return 1;}
        i=i+1;
    }
    return 0;
}

fn puppy_pcb3d_drag_has(gids_first,inst_id) {
    if !inst_id || !load8(inst_id) {return 0;}
    if puppy_asm_drag_id && m_eq(inst_id,puppy_asm_drag_id+24) {return 1;}
    let g=gids_first;
    while g {
        if m_eq(inst_id,j_value(g)) {return 1;}
        g=load64(g+24);
    }
    return 0;
}

fn puppy_pcb3d_scene_visible(pid) {
    if puppy_vis_active && puppy_vis_mask && pid>=0 && pid<puppy_vis_mask_n {return load8(puppy_vis_mask+pid)!=0;}
    return 1;
}

fn puppy_pcb3d_draw_selection(is_scene,dragging) {
    let has_sel=(puppy_pcb3d_sel_kind && puppy_pcb3d_sel_id);
    let has_hov=(!dragging && puppy_pcb3d_hov_kind && puppy_pcb3d_hov_id && puppy_pcb3d_hov_wire_is_scene==is_scene);
    if !has_sel && !has_hov {return 1;}
    let mesh=puppy_pcb3d_mesh;let items=puppy_pcb3d_items;let n=puppy_pcb3d_items_n;let strs=puppy_pcb3d_strs;
    if is_scene {
        mesh=puppy_pcb3d_scene_mesh;items=puppy_pcb3d_scene_items;n=puppy_pcb3d_scene_items_n;strs=puppy_pcb3d_scene_strs;
    }
    if !mesh || !items || !strs || n<=0 {return 1;}
    let drag_gids=0;
    if is_scene && dragging && puppy_asm_drag_group_ids {
        drag_gids=pc_first(j_parse(puppy_asm_drag_group_ids+24));
    }
    render_depth_write(puppy_device,0);
    render_studio_set_selection(puppy_material,0,0x7fffffff);
    render_studio_set_overlay(puppy_material,3);
    let ok=1;let i=0;let bi=0;
    while i<n && ok {
        let rec=items+i*160;
        let rk=load64(rec);let rname=strs+load64(rec+8);
        let match_sel=(has_sel && rk==puppy_pcb3d_sel_kind && m_eq(rname,puppy_pcb3d_sel_id+24));
        let match_hov=(has_hov && rk==puppy_pcb3d_hov_kind && m_eq(rname,puppy_pcb3d_hov_id+24));
        if match_sel || match_hov {
            let pid=-1;let first=load64(rec+24);let count=load64(rec+32);
            if is_scene && !dragging && (puppy_gpu_xform_active || puppy_vis_active) {
                let bp=puppy_pcb3d_scene_parts+bi*24;
                while bi<puppy_pcb3d_scene_parts_n && first>=load64(bp)+load64(bp+8) {bi=bi+1;bp=bp+24;}
                if bi<puppy_pcb3d_scene_parts_n {pid=load64(bp+16);}
            }
            if puppy_pcb3d_scene_visible(pid) {
                if puppy_gpu_xform_active && puppy_gpu_xforms && pid>=0 && pid<puppy_gpu_xforms_n {
                    ok=puppy_gpu_draw_span(mesh,puppy_gpu_xforms+pid*32,first,count);
                }else {
                    let mv=0;
                    if is_scene && dragging && load64(rec+16) && puppy_pcb3d_drag_has(drag_gids,strs+load64(rec+16)) {mv=2;}
                    render_studio_set_motion(puppy_material,mv,0,0,0);
                    ok=render_studio_draw(puppy_device,puppy_material,mesh,4,first,count);
                }
            }
        }
        i=i+1;
    }
    render_studio_set_motion(puppy_material,0,0,0,0);
    render_studio_set_overlay(puppy_material,0);
    render_studio_set_selection(puppy_material,0,0);
    render_studio_flush(puppy_material);
    render_depth_write(puppy_device,1);
    if ok && !dragging && puppy_pcb3d_hov_kind==1 && puppy_pcb3d_hov_wire_count>0 && puppy_pcb3d_hov_wire_is_scene==is_scene {
        if !puppy_draw_wire(puppy_pcb3d_hov_wire_mesh,2,1,0,puppy_pcb3d_hov_wire_count) {ok=0;}
    }
    return ok;
}

fn puppy_pcb3d_focus_item(is_scene,kind,id) {
    if !kind || !id || !m_len(id) {return 0;}
    let items=puppy_pcb3d_items;let n=puppy_pcb3d_items_n;let strs=puppy_pcb3d_strs;
    if is_scene {items=puppy_pcb3d_scene_items;n=puppy_pcb3d_scene_items_n;strs=puppy_pcb3d_scene_strs;}
    if !items || !strs || n<=0 {return 0;}
    let inf=0x3fffffffffffffff;
    let x0=inf;let y0=inf;let z0=inf;let x1=-inf;let y1=-inf;let z1=-inf;let found=0;
    let i=0;
    while i<n {
        let rec=items+i*160;
        if load64(rec)==kind && m_eq(strs+load64(rec+8),id) {
            found=1;
            if load64(rec+40)<x0 {x0=load64(rec+40);}
            if load64(rec+48)<y0 {y0=load64(rec+48);}
            if load64(rec+56)<z0 {z0=load64(rec+56);}
            if load64(rec+64)>x1 {x1=load64(rec+64);}
            if load64(rec+72)>y1 {y1=load64(rec+72);}
            if load64(rec+80)>z1 {z1=load64(rec+80);}
        }
        i=i+1;
    }
    if !found || !puppy_center || !puppy_pan {return 0;}
    let cx=(x0+x1)/2;let cy=(y0+y1)/2;let cz=(z0+z1)/2;
    store64(puppy_pan,puppy_limit(cx-load64(puppy_center)*1000000,-500000000,500000000));
    store64(puppy_pan+8,puppy_limit(cy-load64(puppy_center+8)*1000000,-500000000,500000000));
    store64(puppy_pan+16,puppy_limit(cz-load64(puppy_center+16)*1000000,-500000000,500000000));
    let dx=x1-x0;let dy=y1-y0;let dz=z1-z0;
    let span_nm=dx;if dy>span_nm {span_nm=dy;}if dz>span_nm {span_nm=dz;}
    let span_mm=span_nm/1000000;
    let rad=puppy_radius_mm();if rad<12 {rad=12;}
    let dist_mm=0;
    if kind==1 {
        let max_d=(rad*220)/100;if max_d<42 {max_d=42;}
        dist_mm=puppy_limit(span_mm*3+16,22,max_d);
    }else {
        let max_d=(rad*280)/100;if max_d<50 {max_d=50;}
        dist_mm=puppy_limit(span_mm*2+20,26,max_d);
    }
    render_orbit_set_zoom(puppy_orbit,puppy_limit(((dist_mm-2)*100)/rad,22,280));
    puppy_hover_clear();
    return 1;
}

fn puppy_pcb3d_ray_hit_aabb(ray,x0,y0,z0,x1,y1,z1,out_t) {
    if !ray || x1<x0 || y1<y0 || z1<z0 {return 0;}
    let orig=load64(ray);let dir=load64(ray+8);
    let tmin=-0x3fffffffffffffff;let tmax=0x3fffffffffffffff;
    let axis=0;
    while axis<3 {
        let lo=x0;let hi=x1;
        if axis==1 {lo=y0;hi=y1;}else if axis==2 {lo=z0;hi=z1;}
        let o=load64(orig+axis*8);let d=load64(dir+axis*8);
        if cg_abs(d)<100 {
            if o<lo || o>hi {return 0;}
        }else {
            let t0=((lo-o)*1000)/d;
            let t1=((hi-o)*1000)/d;
            if t0>t1 {let tmp=t0;t0=t1;t1=tmp;}
            if t0>tmin {tmin=t0;}
            if t1<tmax {tmax=t1;}
            if tmin>tmax {return 0;}
        }
        axis=axis+1;
    }
    if tmax<0 {return 0;}
    let thit=tmin;if thit<0 {thit=tmax;}
    if out_t {store64(out_t,thit);}
    return 1;
}

fn puppy_pcb3d_ray_seg_dist(ox_um,oy_um,oz_um,ux,uy,uz,ax_nm,ay_nm,az_nm,bx_nm,by_nm,bz_nm,out_dist_um,out_t_um) {
    let ax=ax_nm/1000;let ay=ay_nm/1000;let az=az_nm/1000;
    let bx=bx_nm/1000;let by=by_nm/1000;let bz=bz_nm/1000;
    let wx=ox_um-ax;let wy=oy_um-ay;let wz=oz_um-az;
    let vx=bx-ax;let vy=by-ay;let vz=bz-az;
    let len2=vx*vx+vy*vy+vz*vz;
    if len2==0 {
        let proj=-(wx*ux+wy*uy+wz*uz)/1000000;
        if proj<=0 {return 0;}
        let dx=wx+(ux*proj)/1000000;
        let dy=wy+(uy*proj)/1000000;
        let dz=wz+(uz*proj)/1000000;
        store64(out_dist_um,puppy_pcb_isqrt(dx*dx+dy*dy+dz*dz));
        store64(out_t_um,proj);
        return 1;
    }
    let seg_len=puppy_pcb_isqrt(len2);
    if seg_len<1 {seg_len=1;}
    let sx=(vx*1000000)/seg_len;
    let sy=(vy*1000000)/seg_len;
    let sz=(vz*1000000)/seg_len;
    let b=(ux*sx+uy*sy+uz*sz)/1000000;
    let d=(ux*wx+uy*wy+uz*wz)/1000000;
    let e=(sx*wx+sy*wy+sz*wz)/1000000;
    let denom=1000000-(b*b)/1000000;
    let t=0;let s=0;
    if denom>100 {
        t=(b*e-1000000*d)/denom;
        s=(1000000*e-b*d)/denom;
    }else {
        s=0;t=-d;
    }
    if s<0 {
        s=0;t=-d;
    }else if s>seg_len {
        s=seg_len;t=-d+(b*seg_len)/1000000;
    }else if t<0 {
        t=0;s=e;
        if s<0 {s=0;}else if s>seg_len {s=seg_len;}
    }
    if t<=0 {return 0;}
    let rx=wx+(ux*t)/1000000-(sx*s)/1000000;
    let ry=wy+(uy*t)/1000000-(sy*s)/1000000;
    let rz=wz+(uz*t)/1000000-(sz*s)/1000000;
    store64(out_dist_um,puppy_pcb_isqrt(rx*rx+ry*ry+rz*rz));
    store64(out_t_um,t);
    return 1;
}

fn puppy_pcb3d_hover_pad_um(t_um) {
    let eff=t_um;
    if puppy_is_ortho() {eff=puppy_distance()*1000;}
    let win_h=gui_height(load64(puppy_device));
    if win_h<1 {win_h=640;}
    let um_per_px=(eff*1050)/(win_h*1000);
    return puppy_limit(um_per_px*7,180,1400);
}

fn puppy_pcb3d_backside_culled(cull_side,thick_nm,rec) {
    if cull_side==1 {return load64(rec+56)>=thick_nm-10000;}
    if cull_side==2 {return load64(rec+80)<=10000;}
    return 0;
}

fn puppy_pcb3d_pick_kind_ray(is_scene,ray,want_kind,pad_nm,out_id_ptr,out_lbl_ptr,out_t_ptr) {
    if !ray {return 0;}
    let items=puppy_pcb3d_items;let n=puppy_pcb3d_items_n;let strs=puppy_pcb3d_strs;
    if is_scene {
        items=puppy_pcb3d_scene_items;n=puppy_pcb3d_scene_items_n;strs=puppy_pcb3d_scene_strs;
        if puppy_pcb3d_scene_bbox_valid {
            let bt_s=m_take(8);
            if !puppy_pcb3d_ray_hit_aabb(ray,puppy_pcb3d_scene_bminx,puppy_pcb3d_scene_bminy,puppy_pcb3d_scene_bminz,
                puppy_pcb3d_scene_bmaxx,puppy_pcb3d_scene_bmaxy,puppy_pcb3d_scene_bmaxz,bt_s) {return 0;}
        }
    }
    if !items || !strs || n<=0 {return 0;}
    let tbuf=m_take(8);let best_rec=0;let best_t=0;let i=0;
    while i<n {
        let rec=items+i*160;
        if load64(rec)==want_kind && load64(rec+96)!=4 {
            if puppy_pcb3d_ray_hit_aabb(ray,load64(rec+40)-pad_nm,load64(rec+48)-pad_nm,load64(rec+56)-pad_nm,
                load64(rec+64)+pad_nm,load64(rec+72)+pad_nm,load64(rec+80)+pad_nm,tbuf) {
                let t=load64(tbuf);
                if !best_rec || t<best_t {best_rec=rec;best_t=t;}
            }
        }
        i=i+1;
    }
    if !best_rec {return 0;}
    if out_id_ptr {store64(out_id_ptr,strs+load64(best_rec+8));}
    if out_lbl_ptr {
        let loff=load64(best_rec+88);
        if loff>0 {store64(out_lbl_ptr,strs+loff);}else {store64(out_lbl_ptr,strs+load64(best_rec+8));}
    }
    if out_t_ptr {store64(out_t_ptr,best_t);}
    return 1;
}

fn puppy_pcb3d_pick_ray(is_scene,ray,out_cid_ptr,out_lbl_ptr,out_t_ptr) {
    return puppy_pcb3d_pick_kind_ray(is_scene,ray,1,300000,out_cid_ptr,out_lbl_ptr,out_t_ptr);
}

fn puppy_pcb3d_pick_hover_ray_max(is_scene,ray,max_t,out_kind_ptr,out_id_ptr,out_lbl_ptr,out_t_ptr) {
    if !ray {return 0;}
    let items=puppy_pcb3d_items;let n=puppy_pcb3d_items_n;let strs=puppy_pcb3d_strs;
    if is_scene {
        items=puppy_pcb3d_scene_items;n=puppy_pcb3d_scene_items_n;strs=puppy_pcb3d_scene_strs;
        if (puppy_explode_scale || puppy_vis_active) && puppy_pcb3d_scene_parts_n>0 && items && strs {
            // The component and copper records are consecutive for each board.
            // Intersect visible boards in their original frame and keep the
            // nearest hit, including boards moved outside the saved scene box.
            let shifted=m_take(24);let local_ray=cg_v(0,load64(ray+8),0);
            let depth=m_take(8);let found=0;let i=0;let bi=0;
            while bi<puppy_pcb3d_scene_parts_n && i<n {
                let bp=puppy_pcb3d_scene_parts+bi*24;
                let end=load64(bp)+load64(bp+8);let pid=load64(bp+16);
                let start=i;
                while i<n && load64(items+i*160+24)<end {i=i+1;}
                if i>start && puppy_pcb3d_scene_visible(pid) {
                    store64(local_ray,puppy_explode_pick_origin(load64(ray),pid,shifted));
                    if puppy_pcb3d_pick_items(1,items+start*160,i-start,strs,local_ray,max_t,out_kind_ptr,out_id_ptr,out_lbl_ptr,depth) {
                        found=1;max_t=load64(depth);
                    }
                }
                bi=bi+1;
            }
            if found && out_t_ptr {store64(out_t_ptr,max_t);}
            return found;
        }
        if puppy_pcb3d_scene_bbox_valid {
            let bt_s=m_take(8);
            if !puppy_pcb3d_ray_hit_aabb(ray,puppy_pcb3d_scene_bminx,puppy_pcb3d_scene_bminy,puppy_pcb3d_scene_bminz,
                puppy_pcb3d_scene_bmaxx,puppy_pcb3d_scene_bmaxy,puppy_pcb3d_scene_bmaxz,bt_s) {return 0;}
            if load64(bt_s)>max_t {return 0;}
        }
    }
    return puppy_pcb3d_pick_items(is_scene,items,n,strs,ray,max_t,out_kind_ptr,out_id_ptr,out_lbl_ptr,out_t_ptr);
}
fn puppy_pcb3d_pick_items(is_scene,items,n,strs,ray,max_t,out_kind_ptr,out_id_ptr,out_lbl_ptr,out_t_ptr) {
    if !items || !strs || n<=0 {return 0;}
    let orig=load64(ray);let dir=load64(ray+8);
    let ox_um=load64(orig)/1000;let oy_um=load64(orig+8)/1000;let oz_um=load64(orig+16)/1000;
    let dx=load64(dir)/1000;let dy=load64(dir+8)/1000;let dz=load64(dir+16)/1000;
    let dir_len=puppy_pcb_isqrt(dx*dx+dy*dy+dz*dz)*1000;
    if dir_len<100 {return 0;}
    let ux=(load64(dir)*1000000)/dir_len;
    let uy=(load64(dir+8)*1000000)/dir_len;
    let uz=(load64(dir+16)*1000000)/dir_len;

    let thick_nm=puppy_pcb3d_thick_um*1000;
    let cull_side=0;let board_t=0;
    if !is_scene && (puppy_pcb_layer_mask&32) {
        let bt=m_take(8);
        if puppy_pcb3d_ray_hit_aabb(ray,0,0,0,puppy_pcb3d_bw_um*1000,puppy_pcb3d_bh_um*1000,thick_nm,bt) {
            board_t=load64(bt);
            let orig_z=load64(orig+16);
            if orig_z<0 {cull_side=1;}
            else if orig_z>thick_nm {cull_side=2;}
            else {cull_side=3;}
        }
    }

    let tbuf=m_take(8);let dbuf=m_take(8);let utbuf=m_take(8);
    let best_comp=0;let best_comp_t=0;
    let i=0;
    while i<n {
        let rec=items+i*160;
        if load64(rec)==1 && load64(rec+96)!=4 && !puppy_pcb3d_backside_culled(cull_side,thick_nm,rec) {
            if puppy_pcb3d_ray_hit_aabb(ray,load64(rec+40)-100000,load64(rec+48)-100000,load64(rec+56)-100000,
                load64(rec+64)+100000,load64(rec+72)+100000,load64(rec+80)+100000,tbuf) {
                let t=load64(tbuf);
                if t<=max_t && (cull_side!=3 || t<=board_t+thick_nm/2000) {
                    if !best_comp || t<best_comp_t {best_comp=rec;best_comp_t=t;}
                }
            }
        }
        i=i+1;
    }

    let best_net=0;let best_net_edge=0;let best_net_dist=0;let best_net_t=0;
    i=0;
    while i<n {
        let rec=items+i*160;
        let flags=load64(rec+96);
        if load64(rec)==2 && flags!=4 && !puppy_pcb3d_backside_culled(cull_side,thick_nm,rec) {
            if puppy_pcb3d_ray_hit_aabb(ray,load64(rec+40)-1600000,load64(rec+48)-1600000,load64(rec+56)-1600000,
                load64(rec+64)+1600000,load64(rec+72)+1600000,load64(rec+80)+1600000,tbuf) && load64(tbuf)<=max_t {
                let hit_ok=0;let edge_um=0;let dist_um=0;let t_ray=0;
                if flags==1 {
                    if puppy_pcb3d_ray_seg_dist(ox_um,oy_um,oz_um,ux,uy,uz,
                        load64(rec+104),load64(rec+112),load64(rec+120),
                        load64(rec+128),load64(rec+136),load64(rec+144),dbuf,utbuf) {
                        let d_um=load64(dbuf);let t_um=load64(utbuf);
                        let rad_um=load64(rec+152)/1000;
                        let hpad=puppy_pcb3d_hover_pad_um(t_um);
                        if d_um<=rad_um+hpad {
                            hit_ok=1;
                            dist_um=d_um;
                            if d_um>rad_um {edge_um=d_um-rad_um;}
                            t_ray=(t_um*1000000)/dir_len;
                        }
                    }
                }else {
                    let rx0=load64(rec+40);let ry0=load64(rec+48);let rz0=load64(rec+56);
                    let rx1=load64(rec+64);let ry1=load64(rec+72);let rz1=load64(rec+80);
                    if puppy_pcb3d_ray_hit_aabb(ray,rx0,ry0,rz0,rx1,ry1,rz1,tbuf) {
                        hit_ok=1;t_ray=load64(tbuf);edge_um=0;
                        let hx_um=(load64(orig)+load64(dir)*t_ray/1000)/1000;
                        let hy_um=(load64(orig+8)+load64(dir+8)*t_ray/1000)/1000;
                        let hz_um=(load64(orig+16)+load64(dir+16)*t_ray/1000)/1000;
                        let cx_um=(rx0+rx1)/2000;let cy_um=(ry0+ry1)/2000;let cz_um=(rz0+rz1)/2000;
                        let ddx=hx_um-cx_um;let ddy=hy_um-cy_um;let ddz=hz_um-cz_um;
                        dist_um=puppy_pcb_isqrt(ddx*ddx+ddy*ddy+ddz*ddz);
                    }else {
                        let approx_t=load64(tbuf);
                        let approx_um=(approx_t*dir_len)/1000000;
                        let hpad=puppy_pcb3d_hover_pad_um(approx_um);
                        let pad=hpad*1000;
                        if puppy_pcb3d_ray_hit_aabb(ray,rx0-pad,ry0-pad,rz0-pad,rx1+pad,ry1+pad,rz1+pad,tbuf) {
                            t_ray=load64(tbuf);
                            let hx_nm=load64(orig)+load64(dir)*t_ray/1000;
                            let hy_nm=load64(orig+8)+load64(dir+8)*t_ray/1000;
                            let hz_nm=load64(orig+16)+load64(dir+16)*t_ray/1000;
                            let ex=0;let ey=0;let ez=0;
                            if hx_nm<rx0 {ex=(rx0-hx_nm)/1000;}else if hx_nm>rx1 {ex=(hx_nm-rx1)/1000;}
                            if hy_nm<ry0 {ey=(ry0-hy_nm)/1000;}else if hy_nm>ry1 {ey=(hy_nm-ry1)/1000;}
                            if hz_nm<rz0 {ez=(rz0-hz_nm)/1000;}else if hz_nm>rz1 {ez=(hz_nm-rz1)/1000;}
                            edge_um=puppy_pcb_isqrt(ex*ex+ey*ey+ez*ez);
                            if edge_um<=hpad {
                                hit_ok=1;
                                let cx_um=(rx0+rx1)/2000;let cy_um=(ry0+ry1)/2000;let cz_um=(rz0+rz1)/2000;
                                let ddx=hx_nm/1000-cx_um;let ddy=hy_nm/1000-cy_um;let ddz=hz_nm/1000-cz_um;
                                dist_um=puppy_pcb_isqrt(ddx*ddx+ddy*ddy+ddz*ddz);
                            }
                        }
                    }
                }
                if hit_ok && t_ray<=max_t && (cull_side!=3 || t_ray<=board_t+thick_nm/2000) {
                    let better=0;
                    if !best_net {better=1;}
                    else if edge_um+25<best_net_edge {better=1;}
                    else if best_net_edge+25>=edge_um {
                        if t_ray+200<best_net_t {better=1;}
                        else if best_net_t+200>=t_ray && dist_um<best_net_dist {better=1;}
                    }
                    if better {
                        best_net=rec;best_net_edge=edge_um;best_net_dist=dist_um;best_net_t=t_ray;
                    }
                }
            }
        }
        i=i+1;
    }

    let chosen=0;let chosen_kind=0;let chosen_t=0;
    if best_comp && best_net {
        if best_comp_t+50<best_net_t {chosen=best_comp;chosen_kind=1;chosen_t=best_comp_t;}
        else {chosen=best_net;chosen_kind=2;chosen_t=best_net_t;}
    }else if best_comp {
        chosen=best_comp;chosen_kind=1;chosen_t=best_comp_t;
    }else if best_net {
        chosen=best_net;chosen_kind=2;chosen_t=best_net_t;
    }
    if !chosen {return 0;}
    if out_kind_ptr {store64(out_kind_ptr,chosen_kind);}
    if out_id_ptr {store64(out_id_ptr,strs+load64(chosen+8));}
    if out_lbl_ptr {
        let loff=load64(chosen+88);
        if loff>0 {store64(out_lbl_ptr,strs+loff);}else {store64(out_lbl_ptr,strs+load64(chosen+8));}
    }
    if out_t_ptr {store64(out_t_ptr,chosen_t);}
    return 1;
}

fn puppy_pcb3d_pick_hover_ray(is_scene,ray,out_kind_ptr,out_id_ptr,out_lbl_ptr,out_t_ptr) {
    return puppy_pcb3d_pick_hover_ray_max(is_scene,ray,0x3fffffffffffffff,out_kind_ptr,out_id_ptr,out_lbl_ptr,out_t_ptr);
}

fn puppy_pcb3d_draw_mesh() {
    if !puppy_pcb3d_mesh || puppy_pcb3d_vert_count<=0 {return 1;}
    render_studio_set_motion(puppy_material,0,0,0,0);
    render_studio_set_overlay(puppy_material,0);
    if !render_studio_draw(puppy_device,puppy_material,puppy_pcb3d_mesh,4,0,puppy_pcb3d_vert_count) {return 0;}
    return puppy_pcb3d_draw_selection(0,0);
}

fn puppy_pcb3d_draw_chrome(pw_px,ph_px,project) {
    let window=load64(puppy_device);
    let win_w=gui_width(window);let win_h=gui_height(window);
    if win_w<=0 || win_h<=0 || pw_px<=0 || ph_px<=0 {return 1;}
    let r=m_take(32);if !puppy_pcb_rect(r) {return 1;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let is_studio=puppy_pcb3d_is_studio;
    if project {is_studio=cad_project_is_studio(project);}

    // 1. Top 41 px Header Bar (cached unless width / hover / studio / layer state changes)
    let hdr_h=41;
    let hdr_hov=puppy_pcb3d_hover;if hdr_hov>=30 {hdr_hov=0;}
    let hrgb=0;
    if !puppy_pcb3d_hdr_tex || puppy_pcb3d_hdr_pw!=pw || puppy_pcb3d_hdr_hov!=hdr_hov || puppy_pcb3d_hdr_studio!=is_studio
        || puppy_pcb3d_hdr_lopen!=puppy_pcb_layers_open || puppy_pcb3d_hdr_lmask!=puppy_pcb_layer_mask {
        hrgb=m_take(pw*hdr_h*4);
        puppy_ui_rect(hrgb,pw,hdr_h,0,0,pw,40,29,43,48);
        puppy_ui_rect(hrgb,pw,hdr_h,0,40,pw,1,52,74,78);
        puppy_ui_text(hrgb,pw,hdr_h,14,25,"PCB",52);
        puppy_sch_draw_btn(hrgb,pw,hdr_h,54,32,"2D",0,puppy_pcb3d_hover==1);
        puppy_sch_draw_btn(hrgb,pw,hdr_h,90,32,"3D",1,puppy_pcb3d_hover==2);
        puppy_sch_draw_btn(hrgb,pw,hdr_h,132,40,"Top",0,puppy_pcb3d_hover==3);
        puppy_sch_draw_btn(hrgb,pw,hdr_h,176,56,"Bottom",0,puppy_pcb3d_hover==4);
        puppy_sch_draw_btn(hrgb,pw,hdr_h,236,34,"Iso",0,puppy_pcb3d_hover==5);
        puppy_sch_draw_btn(hrgb,pw,hdr_h,276,54,"Layers",puppy_pcb_layers_open,puppy_pcb3d_hover==6);
        if puppy_pcb_layer_mask!=1023 {puppy_ui_rect(hrgb,pw,hdr_h,322,11,5,5,240,176,64);}
        if !is_studio && pw>=700 {
            puppy_sch_draw_btn(hrgb,pw,hdr_h,pw-274,68,"Sync 3D",0,puppy_pcb3d_hover==25);
        }
        puppy_sch_draw_btn(hrgb,pw,hdr_h,pw-202,32,"Fit",0,puppy_pcb3d_hover==21);
        puppy_sch_draw_btn(hrgb,pw,hdr_h,pw-166,58,"Circuit",0,puppy_pcb3d_hover==22);
        puppy_sch_draw_btn(hrgb,pw,hdr_h,pw-104,94,"Back to 3D",0,puppy_pcb3d_hover==24);
        puppy_pcb3d_hdr_pw=pw;puppy_pcb3d_hdr_hov=hdr_hov;puppy_pcb3d_hdr_studio=is_studio;
        puppy_pcb3d_hdr_lopen=puppy_pcb_layers_open;puppy_pcb3d_hdr_lmask=puppy_pcb_layer_mask;
    }
    puppy_pcb3d_draw_strip(0,hrgb,pw,hdr_h,px,py,win_w,win_h,pw_px,ph_px);

    // 1b. Optional cached Layers Popover overlay
    if puppy_pcb_layers_open {
        let lr_buf=m_take(32);
        if puppy_pcb_layers_rect(pw,ph,lr_buf) {
            let lx0=load64(lr_buf);let ly0=load64(lr_buf+8);
            let lw=load64(lr_buf+16);let lh=load64(lr_buf+24);
            let lay_hov=0;if puppy_pcb3d_hover>=60 && puppy_pcb3d_hover<=83 {lay_hov=puppy_pcb3d_hover;}
            let lrgb=0;
            if !puppy_pcb3d_lay_tex || puppy_pcb3d_lay_lmask!=puppy_pcb_layer_mask
                || puppy_pcb3d_lay_act!=puppy_pcb_layer || puppy_pcb3d_lay_hov!=lay_hov {
                lrgb=m_take(lw*lh*4);
                puppy_pcb_layers_draw(lrgb,lw,lh,0,0,lay_hov);
                puppy_pcb3d_lay_lmask=puppy_pcb_layer_mask;
                puppy_pcb3d_lay_act=puppy_pcb_layer;
                puppy_pcb3d_lay_hov=lay_hov;
            }
            puppy_pcb3d_draw_strip(2,lrgb,lw,lh,px+lx0,py+ly0,win_w,win_h,pw_px,ph_px);
        }
    }

    // 2. Bottom 26 px Status Bar (cached unless dims / zoom / projection / DRC / hover change)
    let ftr_h=26;
    let ftr_hov=0;if puppy_pcb3d_hover>=30 {ftr_hov=puppy_pcb3d_hover;}
    let frgb=0;
    let cur_zoom=puppy_zoom_val();let cur_ortho=puppy_is_ortho();
    if !puppy_pcb3d_ftr_tex || puppy_pcb3d_ftr_pw!=pw || puppy_pcb3d_ftr_bw!=puppy_pcb3d_bw_um
        || puppy_pcb3d_ftr_bh!=puppy_pcb3d_bh_um || puppy_pcb3d_ftr_zoom!=cur_zoom
        || puppy_pcb3d_ftr_ortho!=cur_ortho || puppy_pcb3d_ftr_hov!=ftr_hov
        || puppy_pcb3d_ftr_errs!=puppy_pcb3d_drc_errs || puppy_pcb3d_ftr_warns!=puppy_pcb3d_drc_warns {
        frgb=m_take(pw*ftr_h*4);
        puppy_ui_rect(frgb,pw,ftr_h,0,0,pw,1,48,68,72);
        puppy_ui_rect(frgb,pw,ftr_h,0,1,pw,25,25,36,40);
        let dim_txt=m_cat(puppy_pcb_format_mm1(puppy_pcb3d_bw_um),m_cat("x",m_cat(puppy_pcb_format_mm1(puppy_pcb3d_bh_um)," mm  |  Drag/Right-drag orbit · Mid-drag pan · Wheel zoom · O: Ortho · 3: 2D")));
        puppy_ui_clipped_text(frgb,pw,ftr_h,14,18,dim_txt,12,pw-244,puppy_toolbar_font,184);

        let proj_lbl="Persp";if cur_ortho {proj_lbl="Ortho";}
        let pr_bg=36;let pr_bg_g=52;let pr_bg_b=56;
        if puppy_pcb3d_hover==31 {pr_bg=48;pr_bg_g=70;pr_bg_b=75;}
        puppy_ui_rect(frgb,pw,ftr_h,pw-236,4,48,18,pr_bg,pr_bg_g,pr_bg_b);
        if cur_ortho {puppy_ui_rect(frgb,pw,ftr_h,pw-236,4,3,18,143,217,184);}
        puppy_ui_tinted_text(frgb,pw,ftr_h,pw-228,18,proj_lbl,pw-190,puppy_toolbar_font,214);

        puppy_ui_tinted_text(frgb,pw,ftr_h,pw-180,18,m_cat(m_int((280*100)/cur_zoom),"%"),pw-124,puppy_toolbar_font,156);

        let dr_r=74;let dr_g=196;let dr_b=122;let dr_lbl="DRC: OK";
        if puppy_pcb3d_drc_errs>0 {dr_r=224;dr_g=82;dr_b=82;dr_lbl=m_cat("DRC: ",m_cat(m_int(puppy_pcb3d_drc_errs)," err"));}
        else if puppy_pcb3d_drc_warns>0 {dr_r=236;dr_g=170;dr_b=62;dr_lbl=m_cat("DRC: ",m_cat(m_int(puppy_pcb3d_drc_warns)," warn"));}
        puppy_ui_rect(frgb,pw,ftr_h,pw-118,4,108,18,36,52,56);
        puppy_ui_rect(frgb,pw,ftr_h,pw-112,9,8,8,dr_r,dr_g,dr_b);
        puppy_ui_tinted_text(frgb,pw,ftr_h,pw-98,18,dr_lbl,pw-12,puppy_toolbar_font,220);
        puppy_pcb3d_ftr_pw=pw;puppy_pcb3d_ftr_bw=puppy_pcb3d_bw_um;puppy_pcb3d_ftr_bh=puppy_pcb3d_bh_um;
        puppy_pcb3d_ftr_zoom=cur_zoom;puppy_pcb3d_ftr_ortho=cur_ortho;puppy_pcb3d_ftr_hov=ftr_hov;
        puppy_pcb3d_ftr_errs=puppy_pcb3d_drc_errs;puppy_pcb3d_ftr_warns=puppy_pcb3d_drc_warns;
    }
    puppy_pcb3d_draw_strip(1,frgb,pw,ftr_h,px,py+ph-ftr_h,win_w,win_h,pw_px,ph_px);

    return 1;
}

fn puppy_pcb3d_apply_hover_move(mx,my) {
    let r=m_take(32);if !puppy_pcb_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    puppy_pcb3d_cam_sync(0);
    if mx>=px && mx<px+pw && my>=py && my<py+ph {
        let nh=puppy_pcb3d_hit_id_cached(puppy_pcb3d_is_studio,mx-px,my-py,pw,ph);
        let hch=0;if nh!=puppy_pcb3d_hover {puppy_pcb3d_hover=nh;hch=1;}
        let bch=0;
        if my-py>=41 && my-py<ph-26 && !(nh>=60 && nh<=83) {
            puppy_pcb3d_ensure_mesh(0,0);
            let hk_p=m_take(8);let hid_p=m_take(8);let hlbl_p=m_take(8);let ht_p=m_take(8);
            if puppy_pcb3d_pick_hover_ray(0,puppy_ray(mx,my),hk_p,hid_p,hlbl_p,ht_p) {
                bch=puppy_pcb3d_hov_set(0,load64(hk_p),load64(hid_p));
            }else {
                bch=puppy_pcb3d_hov_clear();
            }
        }else {
            bch=puppy_pcb3d_hov_clear();
        }
        return hch || bch;
    }
    let hch=0;if puppy_pcb3d_hover {puppy_pcb3d_hover=0;hch=1;}
    let bch=puppy_pcb3d_hov_clear();
    return hch || bch;
}

fn puppy_pcb3d_event(event,project,px,py,pw,ph) {
    let kind=gui_event_kind(event);
    puppy_pcb3d_cam_sync(project);

    if puppy_button {
        if kind==GUI_MOUSE_MOVE {
            puppy_view_move(gui_event_x(event),gui_event_y(event));
            return 1;
        }
        if kind==GUI_MOUSE_UP && gui_event_button(event)==puppy_button {
            let click_btn=puppy_button;
            let ex=gui_event_x(event);let ey=gui_event_y(event);
            puppy_view_move(ex,ey);
            let was_click=(click_btn==1 && !puppy_moved);
            puppy_view_end(1);
            if was_click && ex>=px && ex<px+pw && ey>=py+41 && ey<py+ph-26 {
                puppy_pcb3d_ensure_mesh(0,0);
                let hk_p=m_take(8);let cid_p=m_take(8);let lbl_p=m_take(8);let t_p=m_take(8);
                if !project {project=puppy_project_ro();}
                if puppy_pcb3d_pick_hover_ray(0,puppy_ray(ex,ey),hk_p,cid_p,lbl_p,t_p) {
                    let hkind=load64(hk_p);let hid=load64(cid_p);let lbl=load64(lbl_p);
                    puppy_pcb3d_sel_set(hkind,hid);
                    if hkind==1 {
                        puppy_pcb_sel_set_by_id(project,hid);
                        puppy_design_sync_electrical(project,"component",hid);
                    }else {
                        puppy_pcb_sel_clear();puppy_pcb_sel_track=-1;
                        puppy_pcb_sel_net_set(hid);
                        puppy_design_sync_electrical(project,"net",hid);
                    }
                    return puppy_title(project,m_cat("Selected ",lbl));
                }
                puppy_pcb3d_sel_clear();puppy_pcb_sel_clear();puppy_pcb_sel_net_clear();
                puppy_design_clear_selection();
            }
            return 1;
        }
        if kind==GUI_FOCUS && !gui_event_code(event) {
            puppy_view_end(0);
            return 1;
        }
    }

    if kind==GUI_KEY_DOWN && !puppy_number_text && !puppy_search_active && !puppy_design_focus {
        let code=gui_event_code(event);let mods=gui_event_modifiers(event);
        if code==GUI_KEY_ESCAPE {
            if puppy_pcb_layers_open {puppy_pcb_layers_open=0;return 1;}
            if puppy_views_open {puppy_views_open=0;return 1;}
            puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_toolbar_dirty=1;
            return puppy_title(puppy_project_ro(),"PCB editor closed");
        }
        if code==60 && !(mods&0x3c3) {return 0;} // F3 toggles Design tree in editor.flex
        if (mods&192) && (code==22 || code==29 || code==28) {return 0;} // Ctrl+S/Z/Y
        if !(mods&0x3c3) {
            if code==15 {puppy_pcb_layers_open=!puppy_pcb_layers_open;return 1;} // L
            if code==32 { // '3' key -> toggle back to 2D
                puppy_pcb3d_exit();
                return puppy_title(puppy_project_ro(),"Switched to 2D PCB layout");
            }
            if code==18 { // 'O' key -> Orthographic / Perspective
                render_orbit_set_ortho(puppy_orbit,!puppy_is_ortho());
                let label="Perspective";if puppy_is_ortho() {label="Orthographic";}
                return puppy_title(puppy_project_ro(),label);
            }
            if code==74 {return puppy_fit();} // Home -> Fit
            if code==39 {return puppy_standard_view(6);} // 0 -> Isometric
            if code>=30 && code<=35 {return puppy_standard_view(code-30);} // 1..6 standard views
        }
        if code==GUI_KEY_UP_ARROW {return puppy_camera_rotate(0,8000);}
        if code==GUI_KEY_DOWN_ARROW {return puppy_camera_rotate(0,-8000);}
        if code==GUI_KEY_LEFT {return puppy_camera_rotate(-15000,0);}
        if code==GUI_KEY_RIGHT {return puppy_camera_rotate(15000,0);}
        return 1;
    }

    let mx=puppy_pointer_x;let my=puppy_pointer_y;
    if kind==GUI_MOUSE_MOVE {return puppy_pcb3d_apply_hover_move(mx,my);}

    if kind==GUI_WHEEL && mx>=px && mx<px+pw && my>=py && my<py+ph {
        puppy_forget_click();puppy_hover_clear();puppy_pcb3d_hov_clear();
        puppy_zoom_wheel(gui_event_dy(event));
        return 1;
    }

    if kind==GUI_MOUSE_DOWN && mx>=px && mx<px+pw && my>=py && my<py+ph {
        puppy_design_focus=0;
        let lx=mx-px;let ly=my-py;let btn=gui_event_button(event);
        if (btn==2 || btn==3) && ly>=41 && ly<ph-26 {
            puppy_views_open=0;
            if puppy_view_press(btn,mx,my) {
                puppy_pcb3d_hov_clear();
                let ray=puppy_ray(mx,my);
                puppy_view_anchor_camera(btn,ray,puppy_pcb3d_ray_hit_dims(puppy_pcb3d_bw_um*1000,puppy_pcb3d_bh_um*1000,puppy_pcb3d_thick_um*1000,ray));
            }
            return 1;
        }
        if btn!=1 {return 1;}
        let hid=puppy_pcb3d_hit_id_cached(puppy_pcb3d_is_studio,lx,ly,pw,ph);
        if hid==2 {return 1;}
        if hid==3 {return puppy_standard_view(2);}
        if hid==4 {return puppy_standard_view(5);}
        if hid==5 {return puppy_standard_view(6);}
        if hid==6 {puppy_pcb_layers_open=!puppy_pcb_layers_open;return 1;}
        if hid>=60 && hid<=83 {
            if !project {project=cad_project_open(puppy_history+24);}
            return puppy_pcb_layers_click(project,hid);
        }
        if hid==21 {return puppy_fit();}
        if hid==31 {
            render_orbit_set_ortho(puppy_orbit,!puppy_is_ortho());
            let label="Perspective";if puppy_is_ortho() {label="Orthographic";}
            return puppy_title(puppy_project_ro(),label);
        }
        if hid {
            if hid==25 {
                if !project {project=cad_project_open(puppy_history+24);}
                if !cad_project_is_studio(project) {return puppy_pcb_sync_to_3d_ui(project,"");}
            }
            if !project {project=puppy_project_ro();}
            if hid==1 {puppy_pcb3d_exit();return puppy_title(project,"Switched to 2D PCB layout");}
            if hid==22 {puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_netlist_open_item(project,0,"");return puppy_title(project,"Circuit opened");}
            if hid==24 {puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_toolbar_dirty=1;return puppy_title(project,"Returned to 3D");}
            if hid==30 {puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_netlist_open_item(project,2,"");return puppy_title(project,"ERC / DRC inspector");}
        }
        if puppy_cube_click(mx,my) {
            puppy_search_focus(0);puppy_forget_click();
            return 1;
        }
        if ly>=41 && ly<ph-26 {
            if puppy_view_press(1,mx,my) {
                let ray=puppy_ray(mx,my);
                puppy_view_anchor_camera(1,ray,puppy_pcb3d_ray_hit_dims(puppy_pcb3d_bw_um*1000,puppy_pcb3d_bh_um*1000,puppy_pcb3d_thick_um*1000,ray));
            }
            return 1;
        }
        return 1;
    }
    return 0;
}

// --- Direct Sync of PCB Board to Native v4 3D Part & Assembly ---
fn puppy_pcb_find_linked_part(items,board_id) {
    if !items || !board_id || !m_len(board_id) {return 0;}
    let item=pc_first(items);
    while item {
        if m_eq(j_string(item,"type"),"part") && m_eq(j_string(item,"pcbBoardId"),board_id) {return item;}
        if m_eq(j_string(item,"kind"),"folder") {
            let sub=puppy_pcb_find_linked_part(j_get(item,"items"),board_id);
            if sub {return sub;}
        }
        item=load64(item+24);
    }
    return 0;
}

fn puppy_pcb_reset_part_nodes(part) {
    let data=j_get(part,"data");if !data {data=j_object();j_add(part,"data",data);}
    let cad=j_get(data,"cad");if !cad {cad=j_object();j_add(data,"cad",cad);}
    let keep=j_array();let roots=j_array();
    let r=pc_first(j_get(cad,"nodes"));
    while r {
        if m_eq(j_string(r,"type"),"referencePlane") {
            j_add(keep,0,j_parse(j_encode(r)));
            j_add(roots,0,j_text(j_string(r,"id")));
        }
        r=load64(r+24);
    }
    if !pc_first(keep) {
        j_add(keep,0,j_parse("{\"id\":\"plane-top\",\"type\":\"referencePlane\",\"name\":\"Top\",\"plane\":\"XY\"}"));
        j_add(keep,0,j_parse("{\"id\":\"plane-front\",\"type\":\"referencePlane\",\"name\":\"Front\",\"plane\":\"XZ\"}"));
        j_add(keep,0,j_parse("{\"id\":\"plane-right\",\"type\":\"referencePlane\",\"name\":\"Right\",\"plane\":\"YZ\"}"));
        j_add(roots,0,j_text("plane-top"));
        j_add(roots,0,j_text("plane-front"));
        j_add(roots,0,j_text("plane-right"));
    }
    cg_j_set(cad,"nodes",keep);
    cg_j_set(cad,"rootNodeIds",roots);
    let tree=j_get(data,"tree");if !tree || j_kind(tree)!=4 {tree=j_object();j_add(data,"tree",tree);}
    cg_j_set(tree,"orderedNodeIds",j_array());
    cg_j_set(tree,"dirtySketchIds",j_array());
    return 1;
}

fn puppy_pcb_default_name(elec,board) {
    let bn="";if board {bn=j_string(board,"name");}
    let en="";if elec {en=j_string(elec,"name");}
    if m_len(bn) && !m_eq(bn,"Main PCB") {return bn;}
    if m_len(en) && !m_eq(en,"Electrical") {return en;}
    if m_len(bn) {return bn;}
    return "PCB Board";
}

fn puppy_board_rename_apply(doc,board,new_name) {
    if !board || !new_name || !m_len(new_name) {return 0;}
    let old_name=j_string(board,"name");
    cg_j_text(board,"name",new_name);
    if !cad_project_is_studio(doc) {
        let part=puppy_pcb_find_linked_part(j_get(doc,"items"),j_string(board,"id"));
        if part {
            let pname=j_string(part,"name");
            if !m_len(pname) || m_eq(pname,old_name) || m_eq(pname,"Main PCB") || m_eq(pname,"PCB Board") {
                cg_j_text(part,"name",new_name);
            }
        }
    }
    return 1;
}

fn puppy_electrical_rename_apply(doc,elec,new_name) {
    if !elec || !new_name || !m_len(new_name) {return 0;}
    let old_name=j_string(elec,"name");
    if !m_len(old_name) {old_name="Electrical";}
    cg_j_text(elec,"name",new_name);
    let bs=j_get(elec,"boards");
    if bs && j_kind(bs)==3 && cg_j_count(bs)==1 {
        let b=pc_first(bs);
        let bn=j_string(b,"name");
        if !m_len(bn) || m_eq(bn,"Main PCB") || m_eq(bn,old_name) {
            puppy_board_rename_apply(doc,b,new_name);
        }
    }else {
        let pcb=j_get(elec,"pcb");
        if pcb && j_kind(pcb)==4 {
            let bn=j_string(pcb,"name");
            if !m_len(bn) || m_eq(bn,"Main PCB") || m_eq(bn,old_name) {
                puppy_board_rename_apply(doc,pcb,new_name);
            }
        }
    }
    return 1;
}

fn puppy_pcb_sync_to_3d(doc,board_w,asm_w,part_name_w,j_trans,j_rot,out_part_id,out_inst_id) {
    if cad_project_is_studio(doc) {cg_fail("PCB 3D sync requires a native v4 project");return 0;}
    let board=puppy_pcb_ensure_editable_board(doc,board_w);
    if !board {return 0;}
    let bid=j_string(board,"id");
    // Validate before resetting the linked part. A four-corner axis-aligned
    // loop can keep its rectangle primitive regardless of winding or spelling.
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);
    let outline=j_get(board,"outline");let loop=0;
    if outline && j_kind(outline)==3 && pc_first(outline) {
        loop=cb_outline(outline,bw*1000,bh*1000);
        if !loop || cg_error {return 0;}
        if cg_count(loop)==4 {
            let j=0;let rect=1;
            while j<4 {
                let a=cg_at(loop,j);let b=cg_at(loop,(j+1)%4);
                if load64(a)!=load64(b) && load64(a+8)!=load64(b+8) {rect=0;}
                j=j+1;
            }
            if rect {loop=0;}
        }
        if loop {
            let pt=m_take(16);let hole=pc_first(j_get(board,"holes"));
            while hole {
                if puppy_pcb_xy_um(j_get(hole,"at"),pt) {
                    let r=puppy_pcb_mm_to_um(j_get(hole,"diameter"),3000)/2;
                    if !cb_ring_clear(loop,cg_v(load64(pt)*1000,load64(pt+8)*1000,0),r*1000) {
                        cg_fail("PCB mounting hole crosses the outline");return 0;
                    }
                }
                hole=load64(hole+24);
            }
        }
    }
    let saved_path=0;
    if j_get(doc,"selectedPath") {saved_path=j_parse(j_encode(j_get(doc,"selectedPath")));}

    let part=puppy_pcb_find_linked_part(j_get(doc,"items"),bid);
    if !part {
        let next=cad_project_add_item_in(doc,"part","");
        if !next {return 0;}
        doc=next;
        part=cad_project_item(doc);
        puppy_strip_default_sketch(part);
        cg_j_text(part,"pcbBoardId",bid);
        let nm=part_name_w;if !nm || !m_len(nm) {nm=puppy_pcb_default_name(puppy_netlist_electrical(doc),board);}
        cg_j_text(part,"name",nm);
        cg_j_text(part,"color","#1b5239");
        cg_j_text(part,"material","abs");
    }else {
        if part_name_w && m_len(part_name_w) {cg_j_text(part,"name",part_name_w);}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(part,"id")));
        puppy_pcb_reset_part_nodes(part);
    }

    let part_id=j_string(part,"id");
    if out_part_id {store64(out_part_id,part_id);}

    // Build CAD geometry via canonical SDK authoring helpers (outline + holes + extrude)
    let thick=puppy_pcb_mm_to_um(j_get(board,"thickness"),1600);
    if thick<200 {thick=1600;}

    let next_sk=cad_project_add_plane_sketch(doc,"XY");
    if !next_sk {return 0;}
    doc=next_sk;
    let cur_part=cad_project_part(doc);
    let sk=puppy_live_find_sketch(cur_part,"");
    if !sk {cg_fail("Failed to create PCB sketch");return 0;}
    let sk_id=j_string(sk,"id");
    cg_j_text(sk,"name","PCB Outline");

    if loop {
        let i=0;
        while i<cg_count(loop) {
            if !cad_project_add_primitive(doc,sk_id,"line",cg_at(loop,i),cg_at(loop,(i+1)%cg_count(loop))) {return 0;}
            i=i+1;
        }
    }else if !cad_project_add_primitive(doc,sk_id,"rectangle",cg_v(0,0,0),cg_v(bw*1000,bh*1000,0)) {return 0;}
    let xy=m_take(16);
    let hl=pc_first(j_get(board,"holes"));
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            let hx=load64(xy);let hy=load64(xy+8);
            let rad=puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000)/2;
            if rad>=100 && hx-rad>100 && hx+rad<bw-100 && hy-rad>100 && hy+rad<bh-100 {
                let ent=cad_project_add_primitive(doc,sk_id,"circle",cg_v(hx*1000,hy*1000,0),cg_v((hx+rad)*1000,hy*1000,0));
                if !ent {return 0;}
                cg_j_int(j_get(ent,"primitive"),"segments",24);
            }
        }
        hl=load64(hl+24);
    }

    let next_ext=cad_project_add_extrusion_options(doc,sk_id,1,thick*1000,"newBody","blind",0,"");
    if !next_ext {return 0;}
    doc=next_ext;
    cur_part=cad_project_part(doc);
    let last_ext=pc_first(pc_nodes(cur_part));
    let feat=0;
    while last_ext {if m_eq(j_string(last_ext,"type"),"extrude") {feat=last_ext;}last_ext=load64(last_ext+24);}
    if feat {cg_j_text(feat,"name","PCB Substrate");}
    let tree=j_get(j_get(cur_part,"data"),"tree");
    if tree && j_kind(tree)==4 {
        let sk_vis=j_object();cg_j_int(sk_vis,sk_id,0);
        cg_j_set(tree,"sketchVisibility",sk_vis);
    }

    // Optionally insert or update occurrence inside an Assembly
    if asm_w && m_len(asm_w) {
        let asm=0;
        if m_eq(asm_w,"@active") {
            let cur=0;
            if saved_path {
                cg_j_set(doc,"selectedPath",j_parse(j_encode(saved_path)));
                cur=cad_project_item(doc);
            }
            if cur && m_eq(j_string(cur,"type"),"assembly") {asm=cur;}
        }
        if !asm {asm=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),asm_w);}
        if !asm || !m_eq(j_string(asm,"type"),"assembly") {cg_fail("Assembly not found for PCB sync");return 0;}
        cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));

        let inst=0;
        let cand=pc_first(j_get(j_get(asm,"data"),"instances"));
        while cand && !inst {
            if m_eq(j_string(cand,"partId"),part_id) {inst=cand;}
            cand=load64(cand+24);
        }
        if !inst {
            let next=cad_project_insert_instance(doc,part_id);
            if !next {return 0;}
            doc=next;
            let a=cad_project_item(doc);
            inst=pc_first(j_get(j_get(a,"data"),"instances"));
            while inst && load64(inst+24) {inst=load64(inst+24);}
            if inst {
                let nm=part_name_w;if !nm || !m_len(nm) {nm=puppy_pcb_default_name(puppy_netlist_electrical(doc),board);}
                if nm && m_len(nm) {cg_j_text(inst,"name",nm);}
            }
        }
        if inst {
            if j_trans || j_rot {
                let tf=j_get(inst,"transform");if !tf {tf=j_object();j_add(inst,"transform",tf);}
                if j_trans && !puppy_live_set_tf_vec(tf,"translation",j_trans) {return 0;}
                if j_rot && !puppy_live_set_tf_vec(tf,"rotation",j_rot) {return 0;}
            }
            if out_inst_id {store64(out_inst_id,j_string(inst,"id"));}
        }
    }

    if saved_path && (!asm_w || !m_len(asm_w)) {
        cg_j_set(doc,"selectedPath",saved_path);
    }
    return doc;
}

fn puppy_pcb_sync_to_3d_ui(project,board_w) {
    if cad_project_is_studio(project) {return puppy_title(project,"Sync 3D requires a native v4 project");}
    let updated=j_parse(j_encode(project));
    let out_part=m_take(8);store64(out_part,0);
    let active=cad_project_item(updated);
    let asm_target="";
    if active && m_eq(j_string(active,"type"),"assembly") {asm_target="@active";}
    updated=puppy_pcb_sync_to_3d(updated,board_w,asm_target,"",0,0,out_part,0);
    if !updated || !puppy_refresh(updated) {return puppy_title(project,cg_error);}
    puppy_push(updated);
    puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    if m_len(asm_target) {return puppy_title(updated,"Synced PCB into assembly");}
    return puppy_title(updated,"Synced PCB to 3D Part");
}

// --- 3D Viewport Copper & Component Overlay for Synced PCB Parts & Assemblies ---
fn puppy_pcb3d_upload_scene(project,mesh) {
    puppy_pcb3d_clear_ranges();
    puppy_pcb3d_hov_clear();
    puppy_pcb3d_free_items(1);
    if puppy_pcb3d_scene_base {syscall(11,puppy_pcb3d_scene_base,puppy_pcb3d_scene_base_bytes,0,0,0,0);puppy_pcb3d_scene_base=0;puppy_pcb3d_scene_base_bytes=0;}
    puppy_pcb3d_scene_bbox_valid=0;
    if !project || cad_project_is_studio(project) {
        puppy_pcb3d_scene_count=0;
        return 1;
    }
    let elec=puppy_netlist_electrical(project);
    let bs=puppy_pcb_boards(elec);
    let active=cad_project_item(project);
    if !elec || !bs || !active {
        puppy_pcb3d_scene_count=0;
        return 1;
    }

    let ikind=j_string(active,"type");
    let init_cap=262144;if m_eq(ikind,"assembly") {init_cap=1048576;}
    let buf=puppy_pcb3d_dbuf_new(init_cap);
    let item_buf=puppy_pcb3d_dbuf_new(32768);
    let str_buf=puppy_pcb3d_dbuf_new(16384);
    let nul=m_take(8);store64(nul,0);puppy_pcb3d_dbuf_append(str_buf,nul,1);
    let ranges=j_array();
    if m_eq(ikind,"part") {
        let bid=j_string(active,"pcbBoardId");
        if m_len(bid) {
            let board=puppy_pcb_find_board(elec,bid);
            if board {puppy_pcb3d_append_board_ex(buf,elec,board,0,0,0,item_buf,str_buf,"");}
        }
    }else if m_eq(ikind,"assembly") {
        let saved_err=cg_error;cg_error=0;
        let rows=puppy_asm_poses_ro(project);
        if cg_error || !rows {
            cg_error=saved_err;
            puppy_pcb3d_dbuf_free(buf);
            puppy_pcb3d_dbuf_free(item_buf);
            puppy_pcb3d_dbuf_free(str_buf);
            puppy_pcb3d_scene_count=0;
            return 1;
        }
        cg_error=saved_err;
        let i=0;let n=cg_count(rows);
        while i<n {
            let row=cg_at(rows,i);
            let iid=load64(row);
            let inst=load64(row+8);
            let pid=j_string(inst,"partId");
            let pitem=puppy_find_doc_item(j_get(project,"items"),pid);
            let bid="";if pitem {bid=j_string(pitem,"pcbBoardId");}
            if m_len(bid) && (!puppy_isolated || m_eq(iid,puppy_isolated+24)) {
                let board=puppy_pcb_find_board(elec,bid);
                if board {
                    let v0=load64(buf+8)/28;
                    puppy_pcb3d_append_board_ex(buf,elec,board,load64(row+24),load64(row+40),0,item_buf,str_buf,iid);
                    let v1=load64(buf+8)/28;
                    if v1>v0 {
                        let rr=j_object();
                        cg_j_text(rr,"id",iid);
                        cg_j_int(rr,"first",v0);
                        cg_j_int(rr,"count",v1-v0);
                        j_add(ranges,0,rr);
                    }
                }
            }
            i=i+1;
        }
    }

    if pc_first(ranges) {puppy_pcb3d_scene_ranges=puppy_snapshot(j_encode(ranges));}
    let nz=m_take(8);let nb=m_take(8);
    puppy_pcb3d_scene_items=puppy_pcb3d_dbuf_copy_out(item_buf,160,nz,nb);
    puppy_pcb3d_scene_items_n=load64(nz);puppy_pcb3d_scene_items_bytes=load64(nb);
    if puppy_pcb3d_scene_items && puppy_pcb3d_scene_items_n>0 {
        let binit=0;let bi=0;
        while bi<puppy_pcb3d_scene_items_n {
            let rec=puppy_pcb3d_scene_items+bi*160;
            let x0=load64(rec+40);let y0=load64(rec+48);let z0=load64(rec+56);
            let x1=load64(rec+64);let y1=load64(rec+72);let z1=load64(rec+80);
            if !binit {
                puppy_pcb3d_scene_bminx=x0;puppy_pcb3d_scene_bminy=y0;puppy_pcb3d_scene_bminz=z0;
                puppy_pcb3d_scene_bmaxx=x1;puppy_pcb3d_scene_bmaxy=y1;puppy_pcb3d_scene_bmaxz=z1;
                binit=1;
            }else {
                if x0<puppy_pcb3d_scene_bminx {puppy_pcb3d_scene_bminx=x0;}
                if y0<puppy_pcb3d_scene_bminy {puppy_pcb3d_scene_bminy=y0;}
                if z0<puppy_pcb3d_scene_bminz {puppy_pcb3d_scene_bminz=z0;}
                if x1>puppy_pcb3d_scene_bmaxx {puppy_pcb3d_scene_bmaxx=x1;}
                if y1>puppy_pcb3d_scene_bmaxy {puppy_pcb3d_scene_bmaxy=y1;}
                if z1>puppy_pcb3d_scene_bmaxz {puppy_pcb3d_scene_bmaxz=z1;}
            }
            bi=bi+1;
        }
        if binit {
            puppy_pcb3d_scene_bminx=puppy_pcb3d_scene_bminx-2000000;
            puppy_pcb3d_scene_bminy=puppy_pcb3d_scene_bminy-2000000;
            puppy_pcb3d_scene_bminz=puppy_pcb3d_scene_bminz-2000000;
            puppy_pcb3d_scene_bmaxx=puppy_pcb3d_scene_bmaxx+2000000;
            puppy_pcb3d_scene_bmaxy=puppy_pcb3d_scene_bmaxy+2000000;
            puppy_pcb3d_scene_bmaxz=puppy_pcb3d_scene_bmaxz+2000000;
            puppy_pcb3d_scene_bbox_valid=1;
        }
    }
    puppy_pcb3d_scene_strs=puppy_pcb3d_dbuf_copy_out(str_buf,1,nz,nb);
    puppy_pcb3d_scene_strs_bytes=load64(nb);
    let count=load64(buf+8)/28;
    puppy_pcb3d_scene_count=count;
    let ok=1;
    if count>0 {
        if !puppy_pcb3d_scene_mesh {
            puppy_pcb3d_scene_mesh=puppy_shaded_mesh();
            if !puppy_pcb3d_scene_mesh {ok=0;}
        }
        if ok && !render_mesh_upload(puppy_pcb3d_scene_mesh,load64(buf),count,0x88e4) {ok=0;}
        if ok && puppy_embed_mode {
            // The read-only viewer keeps this mesh for motion. Hand over the
            // allocation instead of duplicating every board vertex in WASM.
            puppy_pcb3d_scene_base=load64(buf);
            puppy_pcb3d_scene_base_bytes=load64(buf+16);
            store64(buf,0);
        }else if ok {
            let bbytes=count*28;
            let bcopy=alloc(bbytes);
            if bcopy>0 {
                m_copy(bcopy,load64(buf),bbytes);
                puppy_pcb3d_scene_base=bcopy;puppy_pcb3d_scene_base_bytes=bbytes;
            }
        }
    }
    puppy_pcb3d_dbuf_free(buf);
    puppy_pcb3d_dbuf_free(item_buf);
    puppy_pcb3d_dbuf_free(str_buf);
    if !ok {return 0;}
    return 1;
}

fn puppy_vis_id_visible(cat,inst_id) {
    if !puppy_vis_active || !puppy_vis_mask || !cat || !inst_id {return 1;}
    let entry=cat;let pid=0;
    while entry && pid<puppy_vis_mask_n {
        if m_eq(j_string(entry,"id"),inst_id) {return load8(puppy_vis_mask+pid)!=0;}
        entry=load64(entry+24);pid=pid+1;
    }
    return 1;
}

fn puppy_pcb3d_draw_scene() {
    if !puppy_pcb3d_scene_mesh || puppy_pcb3d_scene_count<=0 {return 1;}
    render_studio_set_selection(puppy_material,0,0);
    render_studio_set_overlay(puppy_material,0);

    let dragging=puppy_asm_drag_id && puppy_moved && (puppy_asm_drag_dx || puppy_asm_drag_dy || puppy_asm_drag_dz);
    if dragging && puppy_pcb3d_scene_ranges {
        let shift=m_take(12);
        render_float(shift,puppy_asm_drag_dx,1000000000);
        render_float(shift+4,puppy_asm_drag_dy,1000000000);
        render_float(shift+8,puppy_asm_drag_dz,1000000000);
        render_studio_set_motion(puppy_material,0,0,shift,0);
        let drag_gids=0;
        if puppy_asm_drag_group_ids {drag_gids=pc_first(j_parse(puppy_asm_drag_group_ids+24));}
        let rr=pc_first(j_parse(puppy_pcb3d_scene_ranges+24));
        while rr {
            let mv=0;if puppy_pcb3d_drag_has(drag_gids,j_string(rr,"id")) {mv=2;}
            render_studio_set_motion(puppy_material,mv,0,0,0);
            if !render_studio_draw(puppy_device,puppy_material,puppy_pcb3d_scene_mesh,4,j_integer(rr,"first"),j_integer(rr,"count")) {return 0;}
            rr=load64(rr+24);
        }
        render_studio_set_motion(puppy_material,0,0,0,0);
        render_studio_flush(puppy_material);
        return puppy_pcb3d_draw_selection(1,1);
    }

    if (puppy_gpu_xform_active || puppy_vis_active) && puppy_pcb3d_scene_parts && puppy_pcb3d_scene_parts_n>0 {
        let bi=0;
        while bi<puppy_pcb3d_scene_parts_n {
            let bp=puppy_pcb3d_scene_parts+bi*24;
            let bf=load64(bp);let bc=load64(bp+8);let pid=load64(bp+16);
            if puppy_pcb3d_scene_visible(pid) && bc>0 {
                if puppy_gpu_xform_active && puppy_gpu_xforms && pid>=0 && pid<puppy_gpu_xforms_n {
                    if !puppy_gpu_draw_span(puppy_pcb3d_scene_mesh,puppy_gpu_xforms+pid*32,bf,bc) {return 0;}
                }else {
                    render_studio_set_motion(puppy_material,0,0,0,0);
                    if !render_studio_draw(puppy_device,puppy_material,puppy_pcb3d_scene_mesh,4,bf,bc) {return 0;}
                }
            }
            bi=bi+1;
        }
        render_studio_set_motion(puppy_material,0,0,0,0);
        render_studio_flush(puppy_material);
        return puppy_pcb3d_draw_selection(1,0);
    }

    if puppy_vis_active && puppy_vis_mask && puppy_pcb3d_scene_ranges && puppy_catalog {
        render_studio_set_motion(puppy_material,0,0,0,0);
        let cat=pc_first(j_parse(puppy_catalog+24));
        let rr=pc_first(j_parse(puppy_pcb3d_scene_ranges+24));
        while rr {
            if puppy_vis_id_visible(cat,j_string(rr,"id")) {
                if !render_studio_draw(puppy_device,puppy_material,puppy_pcb3d_scene_mesh,4,j_integer(rr,"first"),j_integer(rr,"count")) {return 0;}
            }
            rr=load64(rr+24);
        }
        return puppy_pcb3d_draw_selection(1,0);
    }

    render_studio_set_motion(puppy_material,0,0,0,0);
    if !render_studio_draw(puppy_device,puppy_material,puppy_pcb3d_scene_mesh,4,0,puppy_pcb3d_scene_count) {return 0;}
    return puppy_pcb3d_draw_selection(1,0);
}
