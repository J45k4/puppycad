// Native full-viewport 2-Layer PCB Editor, Footprint Library, Manhattan Auto-Router,
// Live Ratsnest & DRC, and KiCad 8 (.kicad_pcb) Exporter.
// Stores boards under top-level `project.electrical.boards` compatible with
// flexscript/libs/cad/electrical/ and tests/fixtures/sensor-unit.pcad.
import "pcb-outline.flex";

global puppy_pcb_open=0;
global puppy_pcb_board_idx=0;
global puppy_pcb_tool=0;            // 0 = Select/Move, 1 = Route, 2 = Via, 3 = Text
global puppy_pcb_layer=0;           // 0 = F.Cu, 1 = B.Cu, 2 = In1.Cu, 3 = In2.Cu
global puppy_pcb_layer_mask=1023;   // 1=F.Cu, 2=B.Cu, 4=Vias, 8=F.Silk, 16=B.Silk, 32=Board, 64=Zones, 128=Ratsnest/DRC, 256=In1.Cu, 512=In2.Cu
global puppy_pcb_layers_open=0;     // Popover selector open state
global puppy_pcb_sel_idx=-1;        // Selected placement index
global puppy_pcb_sel_ids=0;         // puppy_snapshot of JSON array of selected component_ids
global puppy_pcb_sel_track=-1;      // Selected track index
global puppy_pcb_sel_text=-1;       // Selected silkscreen text index
global puppy_pcb_sel_net_id=0;      // puppy_snapshot of selected net id (or 0)
global puppy_pcb_hover=0;
global puppy_pcb_hover_pad_pl=-1;
global puppy_pcb_hover_pad_idx=-1;
global puppy_pcb_hover_track=-1;
global puppy_pcb_hover_text=-1;
global puppy_pcb_hover_net_id=0;     // puppy_snapshot of hovered net id (or 0)
global puppy_pcb_route_active=0;
global puppy_pcb_route_net_id=0;    // puppy_snapshot of active net id (or 0)
global puppy_pcb_route_x_um=0;
global puppy_pcb_route_y_um=0;
global puppy_pcb_dragging=0;
global puppy_pcb_drag_idx=-1;
global puppy_pcb_drag_is_text=0;
global puppy_pcb_text_entry=0;      // 0=none, 1=add new text, 2=edit existing text
global puppy_pcb_text_x_um=0;
global puppy_pcb_text_y_um=0;
global puppy_pcb_text_edit_idx=-1;
global puppy_pcb_drag_start_mx=0;
global puppy_pcb_drag_start_my=0;
global puppy_pcb_drag_orig_x=0;
global puppy_pcb_drag_orig_y=0;
global puppy_pcb_drag_dx_um=0;
global puppy_pcb_drag_dy_um=0;
global puppy_pcb_drag_moved=0;
global puppy_pcb_drag_collapse=0;
global puppy_pcb_box_active=0;
global puppy_pcb_box_x0=0;
global puppy_pcb_box_y0=0;
global puppy_pcb_box_x1=0;
global puppy_pcb_box_y1=0;
global puppy_pcb_box_additive=0;
global puppy_pcb_panning=0;
global puppy_pcb_pan_sx=0;
global puppy_pcb_pan_sy=0;
global puppy_pcb_pan_x_um=-6000;
global puppy_pcb_pan_y_um=-6000;
global puppy_pcb_zoom=900;          // pixels per 100,000 um (100 mm)
global puppy_pcb_tex=0;
global puppy_pcb_tex_w=0;
global puppy_pcb_tex_h=0;
global puppy_pcb_sync_pending=0;
global puppy_pcb_fit_pending=0;
global puppy_pcb_last_cwx=-9999999;
global puppy_pcb_last_cwy=-9999999;

// Persistent document-generation cache for 2D PCB rendering, hit-testing & DRC
global puppy_pcb_c_gen=0;
global puppy_pcb_c_bidx=-1;
global puppy_pcb_c_has_board=0;
global puppy_pcb_c_is_studio=0;
global puppy_pcb_c_bw=60000;
global puppy_pcb_c_bh=40000;
global puppy_pcb_c_errs=0;
global puppy_pcb_c_warns=0;
global puppy_pcb_c_unrouted=0;
global puppy_pcb_c_zones=0;
global puppy_pcb_c_zones_n=0;
global puppy_pcb_c_zones_bytes=0;
global puppy_pcb_c_profiles=0;
global puppy_pcb_c_profiles_bytes=0;
global puppy_pcb_c_tracks=0;
global puppy_pcb_c_tracks_n=0;
global puppy_pcb_c_tracks_bytes=0;
global puppy_pcb_c_holes=0;
global puppy_pcb_c_holes_n=0;
global puppy_pcb_c_holes_bytes=0;
global puppy_pcb_c_vias=0;
global puppy_pcb_c_vias_n=0;
global puppy_pcb_c_vias_bytes=0;
global puppy_pcb_c_pls=0;
global puppy_pcb_c_pls_n=0;
global puppy_pcb_c_pls_bytes=0;
global puppy_pcb_c_pads=0;
global puppy_pcb_c_pads_n=0;
global puppy_pcb_c_pads_bytes=0;
global puppy_pcb_c_strs=0;
global puppy_pcb_c_strs_bytes=0;
global puppy_pcb_c_rats=0;
global puppy_pcb_c_rats_n=0;
global puppy_pcb_c_rats_bytes=0;
global puppy_pcb_c_marks=0;
global puppy_pcb_c_marks_n=0;
global puppy_pcb_c_marks_bytes=0;
global puppy_pcb_c_texts=0;
global puppy_pcb_c_texts_n=0;
global puppy_pcb_c_texts_bytes=0;
global puppy_pcb_c_refs=0;
global puppy_pcb_c_refs_n=0;
global puppy_pcb_c_refs_bytes=0;

fn puppy_pcb_sel_clear() {
    puppy_pcb_sel_idx=-1;
    if puppy_pcb_sel_ids {
        puppy_drop(puppy_pcb_sel_ids);
        puppy_pcb_sel_ids=0;
    }
    return 1;
}

fn puppy_pcb_sel_count() {
    if !puppy_pcb_sel_ids {return 0;}
    return cg_j_count(j_parse(puppy_pcb_sel_ids+24));
}

fn puppy_pcb_jarr_has(arr,cid) {
    return puppy_sch_jarr_has(arr,cid);
}

fn puppy_pcb_sel_has(cid) {
    if !puppy_pcb_sel_ids || !cid || !m_len(cid) {return 0;}
    return puppy_pcb_jarr_has(j_parse(puppy_pcb_sel_ids+24),cid);
}

fn puppy_pcb_sel_set(arr) {
    let encoded=0;
    if arr && cg_j_count(arr) {encoded=j_encode(arr);}
    if puppy_pcb_sel_ids {
        puppy_drop(puppy_pcb_sel_ids);
        puppy_pcb_sel_ids=0;
    }
    if encoded {puppy_pcb_sel_ids=puppy_snapshot(encoded);}
    return 1;
}

fn puppy_pcb_sel_set_one(cid,idx) {
    if !cid || !m_len(cid) {return puppy_pcb_sel_clear();}
    let arr=j_array();j_add(arr,0,j_text(cid));
    puppy_pcb_sel_set(arr);
    puppy_pcb_sel_idx=idx;
    return 1;
}

fn puppy_pcb_sel_net_clear() {
    if puppy_pcb_sel_net_id {
        puppy_drop(puppy_pcb_sel_net_id);
        puppy_pcb_sel_net_id=0;
    }
    return 1;
}

fn puppy_pcb_sel_net_set(nid) {
    if !nid || !m_len(nid) {return puppy_pcb_sel_net_clear();}
    if puppy_pcb_sel_net_id {puppy_drop(puppy_pcb_sel_net_id);}
    puppy_pcb_sel_net_id=puppy_snapshot(nid);
    return 1;
}

fn puppy_pcb_hover_net_clear() {
    if !puppy_pcb_hover_net_id {return 0;}
    puppy_drop(puppy_pcb_hover_net_id);
    puppy_pcb_hover_net_id=0;
    return 1;
}

fn puppy_pcb_hover_net_set(nid) {
    if !nid || !m_len(nid) {return puppy_pcb_hover_net_clear();}
    if puppy_pcb_hover_net_id && m_eq(puppy_pcb_hover_net_id+24,nid) {return 0;}
    if puppy_pcb_hover_net_id {puppy_drop(puppy_pcb_hover_net_id);}
    puppy_pcb_hover_net_id=puppy_snapshot(nid);
    return 1;
}

fn puppy_pcb_sel_set_by_id(project,cid) {
    puppy_pcb_sel_track=-1;
    puppy_pcb_sel_net_clear();
    if !project || !cid || !m_len(cid) {return puppy_pcb_sel_clear();}
    let board=puppy_pcb_active_board(project);
    if !board {return puppy_pcb_sel_clear();}
    let pl=pc_first(j_get(board,"placements"));let idx=0;
    while pl {
        if m_eq(j_string(pl,"component_id"),cid) {return puppy_pcb_sel_set_one(cid,idx);}
        idx=idx+1;pl=load64(pl+24);
    }
    return puppy_pcb_sel_clear();
}

fn puppy_pcb_sel_toggle(cid,idx) {
    if !cid || !m_len(cid) {return 0;}
    let next=j_array();
    let had=0;
    if puppy_pcb_sel_ids {
        let row=pc_first(j_parse(puppy_pcb_sel_ids+24));
        while row {
            let v=j_value(row);
            if m_eq(v,cid) {had=1;}
            else if m_len(v) {j_add(next,0,j_text(v));}
            row=load64(row+24);
        }
    }
    if !had {j_add(next,0,j_text(cid));}
    puppy_pcb_sel_set(next);
    if !had {puppy_pcb_sel_idx=idx;}
    else if !puppy_pcb_sel_ids {puppy_pcb_sel_idx=-1;}
    else if puppy_pcb_sel_idx==idx {puppy_pcb_sel_idx=-1;}
    return 1;
}

fn puppy_pcb_clear_route() {
    puppy_pcb_route_active=0;
    if puppy_pcb_route_net_id {
        puppy_drop(puppy_pcb_route_net_id);
        puppy_pcb_route_net_id=0;
    }
    return 1;
}

fn puppy_pcb_cache_free() {
    puppy_pcb_c_gen=0;puppy_pcb_c_bidx=-1;puppy_pcb_c_has_board=0;
    if puppy_pcb_c_profiles {syscall(11,puppy_pcb_c_profiles,puppy_pcb_c_profiles_bytes,0,0,0,0);}
    puppy_pcb_c_profiles=0;puppy_pcb_c_profiles_bytes=0;
    if puppy_pcb_c_zones && puppy_pcb_c_zones_bytes>0 {syscall(11,puppy_pcb_c_zones,puppy_pcb_c_zones_bytes,0,0,0,0);}
    if puppy_pcb_c_tracks && puppy_pcb_c_tracks_bytes>0 {syscall(11,puppy_pcb_c_tracks,puppy_pcb_c_tracks_bytes,0,0,0,0);}
    if puppy_pcb_c_holes && puppy_pcb_c_holes_bytes>0 {syscall(11,puppy_pcb_c_holes,puppy_pcb_c_holes_bytes,0,0,0,0);}
    if puppy_pcb_c_vias && puppy_pcb_c_vias_bytes>0 {syscall(11,puppy_pcb_c_vias,puppy_pcb_c_vias_bytes,0,0,0,0);}
    if puppy_pcb_c_pls && puppy_pcb_c_pls_bytes>0 {syscall(11,puppy_pcb_c_pls,puppy_pcb_c_pls_bytes,0,0,0,0);}
    if puppy_pcb_c_pads && puppy_pcb_c_pads_bytes>0 {syscall(11,puppy_pcb_c_pads,puppy_pcb_c_pads_bytes,0,0,0,0);}
    if puppy_pcb_c_strs && puppy_pcb_c_strs_bytes>0 {syscall(11,puppy_pcb_c_strs,puppy_pcb_c_strs_bytes,0,0,0,0);}
    if puppy_pcb_c_rats && puppy_pcb_c_rats_bytes>0 {syscall(11,puppy_pcb_c_rats,puppy_pcb_c_rats_bytes,0,0,0,0);}
    if puppy_pcb_c_marks && puppy_pcb_c_marks_bytes>0 {syscall(11,puppy_pcb_c_marks,puppy_pcb_c_marks_bytes,0,0,0,0);}
    if puppy_pcb_c_texts && puppy_pcb_c_texts_bytes>0 {syscall(11,puppy_pcb_c_texts,puppy_pcb_c_texts_bytes,0,0,0,0);}
    if puppy_pcb_c_refs && puppy_pcb_c_refs_bytes>0 {syscall(11,puppy_pcb_c_refs,puppy_pcb_c_refs_bytes,0,0,0,0);}
    puppy_pcb_c_zones=0;puppy_pcb_c_zones_n=0;puppy_pcb_c_zones_bytes=0;
    puppy_pcb_c_tracks=0;puppy_pcb_c_tracks_n=0;puppy_pcb_c_tracks_bytes=0;
    puppy_pcb_c_holes=0;puppy_pcb_c_holes_n=0;puppy_pcb_c_holes_bytes=0;
    puppy_pcb_c_vias=0;puppy_pcb_c_vias_n=0;puppy_pcb_c_vias_bytes=0;
    puppy_pcb_c_pls=0;puppy_pcb_c_pls_n=0;puppy_pcb_c_pls_bytes=0;
    puppy_pcb_c_pads=0;puppy_pcb_c_pads_n=0;puppy_pcb_c_pads_bytes=0;
    puppy_pcb_c_strs=0;puppy_pcb_c_strs_bytes=0;
    puppy_pcb_c_rats=0;puppy_pcb_c_rats_n=0;puppy_pcb_c_rats_bytes=0;
    puppy_pcb_c_marks=0;puppy_pcb_c_marks_n=0;puppy_pcb_c_marks_bytes=0;
    puppy_pcb_c_texts=0;puppy_pcb_c_texts_n=0;puppy_pcb_c_texts_bytes=0;
    puppy_pcb_c_refs=0;puppy_pcb_c_refs_n=0;puppy_pcb_c_refs_bytes=0;
    return 1;
}

fn puppy_pcb_alloc_buf(buf,elem_bytes,out_n,out_bytes) {
    let bytes=load64(buf+8);
    store64(out_n,bytes/elem_bytes);
    store64(out_bytes,bytes);
    if bytes<=0 {return 0;}
    let p=alloc(bytes);
    m_assert(p>0,"Cannot allocate PCB cache");
    m_copy(p,m_data(buf),bytes);
    return p;
}

fn puppy_pcb_close_resources() {
    puppy_pcb_open=0;
    puppy_pcb_hover=0;
    puppy_pcb_hover_pad_pl=-1;
    puppy_pcb_hover_pad_idx=-1;
    puppy_pcb_hover_track=-1;
    puppy_pcb_hover_text=-1;
    puppy_pcb_sel_text=-1;
    puppy_pcb_drag_is_text=0;
    puppy_pcb_hover_net_clear();
    puppy_pcb_layers_open=0;
    puppy_pcb_dragging=0;
    puppy_pcb_drag_dx_um=0;puppy_pcb_drag_dy_um=0;
    puppy_pcb_drag_collapse=0;
    puppy_pcb_box_active=0;
    puppy_pcb_panning=0;
    puppy_pcb_last_cwx=-9999999;puppy_pcb_last_cwy=-9999999;
    puppy_pcb_tex_w=0;puppy_pcb_tex_h=0;
    puppy_pcb_sel_clear();
    puppy_pcb_sel_net_clear();
    puppy_pcb_clear_route();
    puppy_pcb_cache_free();
    return 1;
}

fn puppy_pcb_available(project) {
    return project && !puppy_sheet_scene && !puppy_reader_report && !puppy_history_rows;
}

fn puppy_pcb_rect(out) {
    let window=load64(puppy_device);
    let w=gui_width(window);let h=gui_height(window);
    let lx=puppy_panel_resize_width(puppy_panel_resize_kind());
    let pw=w-lx;let ph=h-76;
    store64(out,lx);store64(out+8,76);store64(out+16,pw);store64(out+24,ph);
    return pw>320 && ph>=160;
}

// --- Unit Conversion & Schema Accessors ---
fn puppy_pcb_mm_to_um(jval,fallback_um) {
    if !jval {return fallback_um;}
    let saved=cg_error;cg_error=0;
    let nm=cg_number(jval);
    if cg_error {cg_error=saved;return fallback_um;}
    cg_error=saved;
    return nm/1000;
}

fn puppy_pcb_um_to_json(um) {
    return cg_json_number(um*1000);
}

fn puppy_pcb_snap_um(v) {
    if v>=0 {return ((v+250)/500)*500;}
    return -(((-v+250)/500)*500);
}

fn puppy_pcb_isqrt(n) {
    if n<=0 {return 0;}
    let x=n;
    let y=(x+1)/2;
    let k=0;
    while y<x && k<48 {
        x=y;
        y=(x+n/x)/2;
        k=k+1;
    }
    return x;
}

fn puppy_pcb_norm_rot(rot) {
    let r=rot%360;
    if r<0 {r=r+360;}
    if r>=45 && r<135 {return 90;}
    if r>=135 && r<225 {return 180;}
    if r>=225 && r<315 {return 270;}
    return 0;
}

fn puppy_pcb_boards(elec) {
    if !elec {return 0;}
    let bs=j_get(elec,"boards");
    if bs && j_kind(bs)==3 && pc_first(bs) {return bs;}
    let single=j_get(elec,"pcb");
    if single && j_kind(single)==4 {
        let arr=j_array();
        j_add(arr,0,j_parse(j_encode(single)));
        return arr;
    }
    if bs && j_kind(bs)==3 {return bs;}
    return 0;
}

fn puppy_pcb_ensure_boards(doc) {
    let elec=puppy_netlist_ensure(doc);
    let bs=j_get(elec,"boards");
    if !bs || j_kind(bs)!=3 {
        bs=j_array();
        cg_j_set(elec,"boards",bs);
    }
    return bs;
}

fn puppy_pcb_find_board(elec,wanted) {
    let bs=puppy_pcb_boards(elec);
    if !bs {return 0;}
    if !wanted || !m_len(wanted) {return pc_first(bs);}
    let b=pc_first(bs);
    while b {
        if m_eq(j_string(b,"id"),wanted) || m_eq(j_string(b,"name"),wanted) {return b;}
        b=load64(b+24);
    }
    return 0;
}

fn puppy_pcb_active_board(project) {
    let elec=puppy_netlist_electrical(project);
    let bs=puppy_pcb_boards(elec);
    let n=cg_j_count(bs);
    if !n {return 0;}
    if puppy_pcb_board_idx<0 || puppy_pcb_board_idx>=n {puppy_pcb_board_idx=0;}
    let b=pc_first(bs);let i=0;
    while b && i<puppy_pcb_board_idx {b=load64(b+24);i=i+1;}
    return b;
}

fn puppy_pcb_board_size_um(board,out_wh) {
    let w_um=60000;let h_um=40000;
    if board {
        let sz=j_get(board,"size");
        if sz && j_kind(sz)==3 && cg_j_count(sz)>=2 {
            let p0=pc_first(sz);let p1=load64(p0+24);
            let sw=puppy_pcb_mm_to_um(p0,60000);
            let sh=puppy_pcb_mm_to_um(p1,40000);
            if sw>0 {w_um=sw;}
            if sh>0 {h_um=sh;}
        }else {
            let bw=puppy_pcb_mm_to_um(j_get(board,"width"),0);
            let bh=puppy_pcb_mm_to_um(j_get(board,"height"),0);
            if bw>0 && bh>0 {w_um=bw;h_um=bh;}
            else {
                let ol=j_get(board,"outline");
                if ol && j_kind(ol)==3 && cg_j_count(ol)>=3 {
                    let pt=pc_first(ol);let mx=0;let my=0;
                    while pt {
                        let q0=pc_first(pt);
                        if q0 && load64(q0+24) {
                            let vx=puppy_pcb_mm_to_um(q0,0);
                            let vy=puppy_pcb_mm_to_um(load64(q0+24),0);
                            if vx>mx {mx=vx;}
                            if vy>my {my=vy;}
                        }
                        pt=load64(pt+24);
                    }
                    if mx>0 {w_um=mx;}
                    if my>0 {h_um=my;}
                }
            }
        }
    }
    store64(out_wh,w_um);store64(out_wh+8,h_um);
    return 1;
}

fn puppy_pcb_xy_um(jpair,out_xy) {
    if !jpair || j_kind(jpair)!=3 || cg_j_count(jpair)<2 {return 0;}
    let p0=pc_first(jpair);let p1=load64(p0+24);
    store64(out_xy,puppy_pcb_mm_to_um(p0,0));
    store64(out_xy+8,puppy_pcb_mm_to_um(p1,0));
    return 1;
}

fn puppy_pcb_make_xy_json(x_um,y_um) {
    let a=j_array();
    j_add(a,0,puppy_pcb_um_to_json(x_um));
    j_add(a,0,puppy_pcb_um_to_json(y_um));
    return a;
}

fn puppy_pcb_rect_outline_json(w_um,h_um,inset_um) {
    let o=j_array();
    j_add(o,0,puppy_pcb_make_xy_json(inset_um,inset_um));
    j_add(o,0,puppy_pcb_make_xy_json(w_um-inset_um,inset_um));
    j_add(o,0,puppy_pcb_make_xy_json(w_um-inset_um,h_um-inset_um));
    j_add(o,0,puppy_pcb_make_xy_json(inset_um,h_um-inset_um));
    return o;
}

// --- Footprint Library & Geometry ---
// Returns array of pad records (64 bytes each):
//   +0  pin_num (string)
//   +8  lx_um
//   +16 ly_um
//   +24 w_um
//   +32 h_um
//   +40 drill_um (0 = SMD)
//   +48 shape (0 = rect, 1 = circle, 2 = oval)
//   +56 is_tht (0 or 1)
// Also fills out_body[0..31] = [bx0_um, by0_um, bx1_um, by1_um] for silkscreen outline.
fn puppy_pcb_layer_bit(layer) {
    if m_eq(layer,"F.Cu") {return 1;}
    if m_eq(layer,"B.Cu") {return 2;}
    if m_eq(layer,"In1.Cu") {return 4;}
    if m_eq(layer,"In2.Cu") {return 8;}
    return 1;
}

fn puppy_pcb_push_pad(out,num,lx,ly,pw,ph,drill,shape) {
    let rec=m_take(64);
    store64(rec,num);store64(rec+8,lx);store64(rec+16,ly);
    store64(rec+24,pw);store64(rec+32,ph);store64(rec+40,drill);
    store64(rec+48,shape);store64(rec+56,drill>0);
    cg_push(out,rec);
    return 1;
}

fn puppy_pcb_infer_footprint(comp,explicit_fp) {
    if explicit_fp && m_len(explicit_fp) {return explicit_fp;}
    let cfp=j_string(comp,"footprint");
    if m_len(cfp) {return cfp;}
    let ref=j_string(comp,"reference");
    let val=j_string(comp,"value");
    let pt=cg_j_count(j_get(comp,"pins"));
    let c0=0;if m_len(ref) {c0=load8(ref);}
    if pt==2 {
        if m_len(ref)>=3 && m_eq(m_slice(ref,3),"LED") {return "0603_LED";}
        if c0==68 && m_len(val)>=3 && m_eq(m_slice(val,3),"LED") {return "0603_LED";}
        if c0==74 || c0==80 {return "PinHeader_1x02";}
        if c0==82 || c0==67 || c0==76 {return "0603";}
        return "AXIAL_P7_62";
    }
    if pt==3 {
        if c0==74 || c0==80 {return "PinHeader_1x03";}
        return "SOT-223";
    }
    if pt==4 {
        if c0==74 || c0==80 {return "PinHeader_2x02";}
        return "SOT-223";
    }
    if pt<=8 {return "SOIC-8";}
    return "TQFP-32";
}

fn puppy_pcb_footprint_pads(comp,fp_name,out_body) {
    let pads=cg_array();
    let pins=j_get(comp,"pins");
    let pt=cg_j_count(pins);
    let bx0=-2000;let by0=-1200;let bx1=2000;let by1=1200;

    // 1. Canonical SDK footprints (pad 1 at local (0,0) for sensor-unit.pcad compatibility)
    let pattern=j_get(comp,"landPattern");
    let entries=pc_first(j_get(pattern,"pads"));
    if entries && m_eq(j_string(pattern,"footprint"),fp_name) {
        let xy=m_take(16);let wh=m_take(16);
        let lo=j_get(pattern,"min");let hi=j_get(pattern,"max");
        if puppy_pcb_xy_um(lo,xy) && puppy_pcb_xy_um(hi,wh) {
            bx0=load64(xy);by0=load64(xy+8);bx1=load64(wh);by1=load64(wh+8);
        }
        let entry=entries;
        while entry {
            let shape=0;let kind=j_string(entry,"shape");
            if m_eq(kind,"circle") {shape=1;}else if m_eq(kind,"oval") {shape=2;}
            if puppy_pcb_xy_um(j_get(entry,"at"),xy) && puppy_pcb_xy_um(j_get(entry,"size"),wh) {
                puppy_pcb_push_pad(pads,j_string(entry,"number"),load64(xy),load64(xy+8),
                    load64(wh),load64(wh+8),puppy_pcb_mm_to_um(j_get(entry,"drill"),0),shape);
            }
            entry=load64(entry+24);
        }
    }else if m_eq(fp_name,"AXIAL_P7_62") {
        puppy_pcb_push_pad(pads,"1",0,0,2000,2000,800,1);
        puppy_pcb_push_pad(pads,"2",7620,0,2000,2000,800,1);
        bx0=660;by0=-1250;bx1=6960;by1=1250;
    }else if m_eq(fp_name,"LED_D5_P2_54") {
        puppy_pcb_push_pad(pads,"1",0,0,2000,2000,800,0);
        puppy_pcb_push_pad(pads,"2",2540,0,2000,2000,800,1);
        bx0=-1230;by0=-2500;bx1=3770;by1=2500;
    }else if m_eq(fp_name,"HEADER_1X02_P2_54") {
        puppy_pcb_push_pad(pads,"1",0,0,2000,2000,1000,0);
        puppy_pcb_push_pad(pads,"2",2540,0,2000,2000,1000,1);
        bx0=-1270;by0=-1270;bx1=3810;by1=1270;
    }else if m_eq(fp_name,"HEADER_1X03_P2_54") {
        puppy_pcb_push_pad(pads,"1",0,0,2000,2000,1000,0);
        puppy_pcb_push_pad(pads,"2",2540,0,2000,2000,1000,1);
        puppy_pcb_push_pad(pads,"3",5080,0,2000,2000,1000,1);
        bx0=-1270;by0=-1270;bx1=6350;by1=1270;
    }else if m_eq(fp_name,"HEADER_2X02_P2_54") {
        puppy_pcb_push_pad(pads,"1",0,0,2000,2000,1000,0);
        puppy_pcb_push_pad(pads,"2",2540,0,2000,2000,1000,1);
        puppy_pcb_push_pad(pads,"3",0,2540,2000,2000,1000,1);
        puppy_pcb_push_pad(pads,"4",2540,2540,2000,2000,1000,1);
        bx0=-1270;by0=-1270;bx1=3810;by1=3810;
    }else if m_eq(fp_name,"SMD_1206_OVAL") {
        puppy_pcb_push_pad(pads,"1",0,0,1400,1600,0,2);
        puppy_pcb_push_pad(pads,"2",3000,0,1400,1600,0,2);
        bx0=-100;by0=-800;bx1=3100;by1=800;
    }else if m_eq(fp_name,"DF40HC(3.0)-100DS-0.4V") {
        // Hirose DF40HC recommended land pattern, 50 contacts on each side.
        let i=0;
        while i<50 {
            let x=-9800+i*400;
            puppy_pcb_push_pad(pads,m_int(2*i+1),x,-1540,200,700,0,0);
            puppy_pcb_push_pad(pads,m_int(2*i+2),x,1540,200,700,0,0);
            i=i+1;
        }
        bx0=-11300;by0=-1500;bx1=11300;by1=1500;
    }else if m_eq(fp_name,"0603") || m_eq(fp_name,"0603_LED") {
        puppy_pcb_push_pad(pads,"1",-850,0,900,1000,0,0);
        puppy_pcb_push_pad(pads,"2",850,0,900,1000,0,0);
        bx0=-1500;by0=-750;bx1=1500;by1=750;
    }else if m_eq(fp_name,"0805") {
        puppy_pcb_push_pad(pads,"1",-1000,0,1000,1300,0,0);
        puppy_pcb_push_pad(pads,"2",1000,0,1000,1300,0,0);
        bx0=-1750;by0=-900;bx1=1750;by1=900;
    }else if m_eq(fp_name,"1206") {
        puppy_pcb_push_pad(pads,"1",-1500,0,1200,1600,0,0);
        puppy_pcb_push_pad(pads,"2",1500,0,1200,1600,0,0);
        bx0=-2350;by0=-1050;bx1=2350;by1=1050;
    }else if m_eq(fp_name,"SOT-223") {
        puppy_pcb_push_pad(pads,"1",-2300,-3100,1200,1600,0,0);
        puppy_pcb_push_pad(pads,"2",0,-3100,1200,1600,0,0);
        puppy_pcb_push_pad(pads,"3",2300,-3100,1200,1600,0,0);
        puppy_pcb_push_pad(pads,"4",0,3100,3400,1800,0,0);
        bx0=-3300;by0=-1800;bx1=3300;by1=1800;
    }else if m_eq(fp_name,"PinHeader_1x02") || m_eq(fp_name,"Header_1x02") {
        puppy_pcb_push_pad(pads,"1",0,1270,1800,1800,1000,0);
        puppy_pcb_push_pad(pads,"2",0,-1270,1800,1800,1000,1);
        bx0=-1300;by0=-2540;bx1=1300;by1=2540;
    }else if m_eq(fp_name,"PinHeader_1x03") || m_eq(fp_name,"Header_1x03") {
        puppy_pcb_push_pad(pads,"1",0,2540,1800,1800,1000,0);
        puppy_pcb_push_pad(pads,"2",0,0,1800,1800,1000,1);
        puppy_pcb_push_pad(pads,"3",0,-2540,1800,1800,1000,1);
        bx0=-1300;by0=-3810;bx1=1300;by1=3810;
    }else if m_eq(fp_name,"PinHeader_1x04") || m_eq(fp_name,"Header_1x04") {
        let i=0;while i<4 {
            let sh=1;if i==0 {sh=0;}
            puppy_pcb_push_pad(pads,m_int(i+1),0,3810-i*2540,1800,1800,1000,sh);
            i=i+1;
        }
        bx0=-1300;by0=-5080;bx1=1300;by1=5080;
    }else if m_eq(fp_name,"PinHeader_2x02") || m_eq(fp_name,"Header_2x02") {
        puppy_pcb_push_pad(pads,"1",-1270,1270,1800,1800,1000,0);
        puppy_pcb_push_pad(pads,"2",1270,1270,1800,1800,1000,1);
        puppy_pcb_push_pad(pads,"3",-1270,-1270,1800,1800,1000,1);
        puppy_pcb_push_pad(pads,"4",1270,-1270,1800,1800,1000,1);
        bx0=-2540;by0=-2540;bx1=2540;by1=2540;
    }else if m_eq(fp_name,"USB_C") || m_eq(fp_name,"USB-C") || m_eq(fp_name,"USB-C-16P") || m_eq(fp_name,"USB_C_Receptacle") {
        let n=pt;if n<4 {n=8;}
        if n>12 {n=12;}
        let pitch=1000;
        let x0=-((n-1)*pitch)/2;
        let i=0;
        while i<n {
            puppy_pcb_push_pad(pads,m_int(i+1),x0+i*pitch,-2800,550,1400,0,0);
            i=i+1;
        }
        bx0=-4500;by0=-3600;bx1=4500;by1=3600;
    }else if m_eq(fp_name,"ESP32-WROOM") || m_eq(fp_name,"ESP32-S3-WROOM-1") || m_eq(fp_name,"ESP32-WROOM-32") {
        let n=pt;if n<4 {n=14;}
        let pitch=2000;
        let left_cnt=(n+1)/2;let right_cnt=n-left_cnt;
        let y_top=4000;
        let i=0;
        while i<left_cnt {
            puppy_pcb_push_pad(pads,m_int(i+1),-9000,y_top-i*pitch,1600,1000,0,0);
            i=i+1;
        }
        let j=0;
        while j<right_cnt {
            puppy_pcb_push_pad(pads,m_int(left_cnt+j+1),9000,y_top-(right_cnt-1-j)*pitch,1600,1000,0,0);
            j=j+1;
        }
        bx0=-9000;by0=-12000;bx1=9000;by1=12000;
    }else if m_eq(fp_name,"JST_PH_2") || m_eq(fp_name,"JST-PH-2") {
        puppy_pcb_push_pad(pads,"1",-1000,0,1200,1200,750,0);
        puppy_pcb_push_pad(pads,"2",1000,0,1200,1200,750,1);
        bx0=-3000;by0=-2200;bx1=3000;by1=2200;
    }else if m_eq(fp_name,"JST_PH_3") || m_eq(fp_name,"JST-PH-3") {
        puppy_pcb_push_pad(pads,"1",-2000,0,1200,1200,750,0);
        puppy_pcb_push_pad(pads,"2",0,0,1200,1200,750,1);
        puppy_pcb_push_pad(pads,"3",2000,0,1200,1200,750,1);
        bx0=-4000;by0=-2200;bx1=4000;by1=2200;
    }else if m_eq(fp_name,"SOT-23-6") {
        let i=0;
        while i<3 {
            puppy_pcb_push_pad(pads,m_int(i+1),-1700,1400-i*1400,1100,650,0,0);
            i=i+1;
        }
        let j=0;
        while j<3 {
            puppy_pcb_push_pad(pads,m_int(4+j),1700,-1400+j*1400,1100,650,0,0);
            j=j+1;
        }
        bx0=-1000;by0=-2000;bx1=1000;by1=2000;
    }else if m_eq(fp_name,"SOIC-8") {
        let pitch=1600;let y_top=2400;
        let i=0;
        while i<4 {
            puppy_pcb_push_pad(pads,m_int(i+1),-2900,y_top-i*pitch,1500,750,0,0);
            i=i+1;
        }
        let j=0;
        while j<4 {
            puppy_pcb_push_pad(pads,m_int(5+j),2900,y_top-(3-j)*pitch,1500,750,0,0);
            j=j+1;
        }
        bx0=-2000;by0=-3300;bx1=2000;by1=3300;
    }else if m_eq(fp_name,"TQFP-32") || m_eq(fp_name,"QFN-32") {
        // Quad/dual perimeter footprint (supports arbitrary pin count nicely up to 32)
        let n=pt;if n<4 {n=8;}
        let pitch=1600;
        let left_cnt=(n+1)/2;let right_cnt=n-left_cnt;
        let span=left_cnt;if right_cnt>span {span=right_cnt;}
        let y_top=((span-1)*pitch)/2;
        let i=0;
        while i<left_cnt {
            let sh=0;if i>0 {sh=0;}
            puppy_pcb_push_pad(pads,m_int(i+1),-3800,y_top-i*pitch,1500,700,0,sh);
            i=i+1;
        }
        let j=0;
        while j<right_cnt {
            puppy_pcb_push_pad(pads,m_int(left_cnt+j+1),3800,y_top-(right_cnt-1-j)*pitch,1500,700,0,0);
            j=j+1;
        }
        bx0=-2800;by0=-y_top-900;bx1=2800;by1=y_top+900;
    }else if m_eq(fp_name,"DIP-8") || m_eq(fp_name,"DIP-14") || m_eq(fp_name,"DIP-16") {
        let n=pt;if n<4 {n=8;}
        let half=(n+1)/2;
        let y_top=((half-1)*2540)/2;
        let i=0;
        while i<half {
            let sh=1;if i==0 {sh=0;}
            puppy_pcb_push_pad(pads,m_int(i+1),-3810,y_top-i*2540,1700,1700,800,sh);
            i=i+1;
        }
        let j=0;
        while j<n-half {
            puppy_pcb_push_pad(pads,m_int(half+j+1),3810,y_top-(n-half-1-j)*2540,1700,1700,800,1);
            j=j+1;
        }
        bx0=-2700;by0=-y_top-1270;bx1=2700;by1=y_top+1270;
    }else {
        // Parametric fallback: SOIC / Header based on pin count & reference
        let n=pt;if n<1 {n=2;}
        let ref=j_string(comp,"reference");
        let is_hdr=(m_len(ref)>=1 && (load8(ref)==74 || load8(ref)==80));
        if is_hdr || m_len(fp_name)>=6 && (m_eq(m_slice(fp_name,6),"HEADER") || m_eq(m_slice(fp_name,6),"Header") || m_eq(m_slice(fp_name,6),"PinHea")) {
            let y_top=((n-1)*2540)/2;
            let i=0;
            while i<n {
                let sh=1;if i==0 {sh=0;}
                puppy_pcb_push_pad(pads,m_int(i+1),0,y_top-i*2540,1800,1800,1000,sh);
                i=i+1;
            }
            bx0=-1300;by0=-y_top-1270;bx1=1300;by1=y_top+1270;
        }else if n<=2 {
            puppy_pcb_push_pad(pads,"1",-1000,0,1000,1200,0,0);
            puppy_pcb_push_pad(pads,"2",1000,0,1000,1200,0,0);
            bx0=-1700;by0=-850;bx1=1700;by1=850;
        }else {
            let pitch=1600;
            let left_cnt=(n+1)/2;let right_cnt=n-left_cnt;
            let y_top=((left_cnt-1)*pitch)/2;
            let i=0;
            while i<left_cnt {
                puppy_pcb_push_pad(pads,m_int(i+1),-2900,y_top-i*pitch,1500,750,0,0);
                i=i+1;
            }
            let j=0;
            while j<right_cnt {
                puppy_pcb_push_pad(pads,m_int(left_cnt+j+1),2900,y_top-(right_cnt-1-j)*pitch,1500,750,0,0);
                j=j+1;
            }
            bx0=-2000;by0=-y_top-900;bx1=2000;by1=y_top+900;
        }
    }

    if out_body {
        store64(out_body,bx0);store64(out_body+8,by0);
        store64(out_body+16,bx1);store64(out_body+24,by1);
    }
    return pads;
}

fn puppy_pcb_rot_pt(x,y,rot,side,out) {
    let sx=x*side;
    if rot==90 {store64(out,-y);store64(out+8,sx);return 1;}
    if rot==180 {store64(out,-sx);store64(out+8,-y);return 1;}
    if rot==270 {store64(out,y);store64(out+8,-sx);return 1;}
    store64(out,sx);store64(out+8,y);return 1;
}

// World pad record (72 bytes):
//   +0  wx_um
//   +8  wy_um
//   +16 w_um (world axis aligned)
//   +24 h_um
//   +32 drill_um
//   +40 layer_mask (1 = F.Cu, 2 = B.Cu, 3 = THT *.Cu)
//   +48 shape
//   +56 net_id (string or "")
//   +64 pin_num (string)
fn puppy_pcb_placement_world_pads_ex(elec,pl,comp,override_xy,out_pads,out_bbox,need_nets) {
    let pos=m_take(16);
    if !puppy_pcb_xy_um(j_get(pl,"at"),pos) {store64(pos,10000);store64(pos+8,10000);}
    if override_xy {store64(pos,load64(override_xy));store64(pos+8,load64(override_xy+8));}
    let ox=load64(pos);let oy=load64(pos+8);
    let rot=puppy_pcb_norm_rot(j_integer(pl,"rotation"));
    let side=1;let side_s=j_string(pl,"side");
    if m_eq(side_s,"back") {side=-1;}
    let fp_name=puppy_pcb_infer_footprint(comp,j_string(pl,"footprint"));
    let body=m_take(32);
    let lpads=puppy_pcb_footprint_pads(comp,fp_name,body);

    // Transform body corners to world bbox
    let pt=m_take(16);
    let c=0;
    let min_x=0;let min_y=0;let max_x=0;let max_y=0;
    while c<4 {
        let bx=load64(body);let by=load64(body+8);
        if c==1 || c==2 {bx=load64(body+16);}
        if c==2 || c==3 {by=load64(body+24);}
        puppy_pcb_rot_pt(bx,by,rot,side,pt);
        let wx=ox+load64(pt);let wy=oy+load64(pt+8);
        if c==0 {min_x=wx;max_x=wx;min_y=wy;max_y=wy;}
        else {
            if wx<min_x {min_x=wx;}if wx>max_x {max_x=wx;}
            if wy<min_y {min_y=wy;}if wy>max_y {max_y=wy;}
        }
        c=c+1;
    }
    if out_bbox {
        store64(out_bbox,min_x);store64(out_bbox+8,min_y);
        store64(out_bbox+16,max_x);store64(out_bbox+24,max_y);
    }

    let cid=j_string(comp,"id");
    let pins=j_get(comp,"pins");
    let pad_pins=j_get(pl,"pad_pins");
    let pp=0;if need_nets && pad_pins && j_kind(pad_pins)==3 {pp=pc_first(pad_pins);}
    let pin_obj=0;if need_nets {pin_obj=pc_first(pins);}
    let i=0;let n=cg_count(lpads);
    while i<n {
        let lp=cg_at(lpads,i);
        let net_id="";
        if need_nets {
            let p_id="";
            if pp {p_id=j_value(pp);if !p_id {p_id="";}pp=load64(pp+24);}
            else if pin_obj {p_id=j_string(pin_obj,"id");}
            if m_len(cid) && m_len(p_id) {
                let net=puppy_netlist_pin_net(elec,cid,p_id);
                if net {net_id=j_string(net,"id");}
            }
            if pin_obj {pin_obj=load64(pin_obj+24);}
        }
        puppy_pcb_rot_pt(load64(lp+8),load64(lp+16),rot,side,pt);
        let pw=load64(lp+24);let ph=load64(lp+32);
        if rot==90 || rot==270 {let tmp=pw;pw=ph;ph=tmp;}
        let mask=1;if side<0 {mask=2;}
        if load64(lp+56) {mask=15;}
        let wp=m_take(72);
        store64(wp,ox+load64(pt));store64(wp+8,oy+load64(pt+8));
        store64(wp+16,pw);store64(wp+24,ph);
        store64(wp+32,load64(lp+40));store64(wp+40,mask);
        store64(wp+48,load64(lp+48));store64(wp+56,net_id);
        store64(wp+64,load64(lp));
        cg_push(out_pads,wp);
        i=i+1;
    }
    return 1;
}

fn puppy_pcb_placement_world_pads(elec,pl,comp,override_xy,out_pads,out_bbox) {
    return puppy_pcb_placement_world_pads_ex(elec,pl,comp,override_xy,out_pads,out_bbox,1);
}

// --- Ratsnest, Connectivity & DRC Engine ---
fn puppy_pcb_find_root(parent,x) {
    let p=load64(parent+x*8);
    while p!=x {
        let gp=load64(parent+p*8);
        store64(parent+x*8,gp);
        x=gp;p=load64(parent+x*8);
    }
    return x;
}

fn puppy_pcb_union(parent,a,b) {
    let ra=puppy_pcb_find_root(parent,a);
    let rb=puppy_pcb_find_root(parent,b);
    if ra!=rb {store64(parent+rb*8,ra);}
    return 1;
}

fn puppy_pcb_seg_pt_dist2(px,py,ax,ay,bx,by) {
    let vx=bx-ax;let vy=by-ay;
    let wx=px-ax;let wy=py-ay;
    let len2=vx*vx+vy*vy;
    if len2<=0 {return wx*wx+wy*wy;}
    let dot=wx*vx+wy*vy;
    if dot<=0 {return wx*wx+wy*wy;}
    if dot>=len2 {
        let dx=px-bx;let dy=py-by;
        return dx*dx+dy*dy;
    }
    let t=(dot*10000)/len2;
    let nx=ax+(vx*t)/10000;
    let ny=ay+(vy*t)/10000;
    let dx=px-nx;let dy=py-ny;
    return dx*dx+dy*dy;
}

fn puppy_pcb_orient(ax,ay,bx,by,cx,cy) {
    let v=(bx-ax)*(cy-ay)-(by-ay)*(cx-ax);
    if v>0 {return 1;}
    if v<0 {return -1;}
    return 0;
}

fn puppy_pcb_segs_intersect(ax,ay,bx,by,cx,cy,dx,dy) {
    let max_a_x=ax;if bx>max_a_x {max_a_x=bx;}
    let min_a_x=ax;if bx<min_a_x {min_a_x=bx;}
    let max_c_x=cx;if dx>max_c_x {max_c_x=dx;}
    let min_c_x=cx;if dx<min_c_x {min_c_x=dx;}
    if max_a_x<min_c_x || max_c_x<min_a_x {return 0;}
    let max_a_y=ay;if by>max_a_y {max_a_y=by;}
    let min_a_y=ay;if by<min_a_y {min_a_y=by;}
    let max_c_y=cy;if dy>max_c_y {max_c_y=dy;}
    let min_c_y=cy;if dy<min_c_y {min_c_y=dy;}
    if max_a_y<min_c_y || max_c_y<min_a_y {return 0;}
    let o1=puppy_pcb_orient(ax,ay,bx,by,cx,cy);
    let o2=puppy_pcb_orient(ax,ay,bx,by,dx,dy);
    let o3=puppy_pcb_orient(cx,cy,dx,dy,ax,ay);
    let o4=puppy_pcb_orient(cx,cy,dx,dy,bx,by);
    if o1!=o2 && o3!=o4 {return 1;}
    return 0;
}

fn puppy_pcb_seg_seg_dist2(ax,ay,bx,by,cx,cy,dx,dy) {
    if puppy_pcb_segs_intersect(ax,ay,bx,by,cx,cy,dx,dy) {return 0;}
    let d1=puppy_pcb_seg_pt_dist2(ax,ay,cx,cy,dx,dy);
    let d2=puppy_pcb_seg_pt_dist2(bx,by,cx,cy,dx,dy);
    let d3=puppy_pcb_seg_pt_dist2(cx,cy,ax,ay,bx,by);
    let d4=puppy_pcb_seg_pt_dist2(dx,dy,ax,ay,bx,by);
    let best=d1;
    if d2<best {best=d2;}
    if d3<best {best=d3;}
    if d4<best {best=d4;}
    return best;
}

fn puppy_pcb_pt_in_zone(zone,px_um,py_um) {
    let ol=j_get(zone,"outline");
    if !ol || j_kind(ol)!=3 || cg_j_count(ol)<3 {return 0;}
    let min_x=100000000;let min_y=100000000;let max_x=-100000000;let max_y=-100000000;
    let pt=pc_first(ol);
    let xy=m_take(16);
    while pt {
        if puppy_pcb_xy_um(pt,xy) {
            let x=load64(xy);let y=load64(xy+8);
            if x<min_x {min_x=x;}if x>max_x {max_x=x;}
            if y<min_y {min_y=y;}if y>max_y {max_y=y;}
        }
        pt=load64(pt+24);
    }
    return px_um>=min_x && px_um<=max_x && py_um>=min_y && py_um<=max_y;
}

fn puppy_pcb_net_clearance_um(elec,board_clr_um,net_id) {
    let clr=board_clr_um;
    let net=puppy_netlist_find_net(elec,net_id);
    if net {
        let cls=puppy_netlist_find_class(elec,j_string(net,"class_id"));
        if cls {
            let cc=puppy_pcb_mm_to_um(j_get(cls,"clearance"),0);
            if cc>clr {clr=cc;}
        }
    }
    return clr;
}

fn puppy_pcb_net_min_width_um(elec,net_id) {
    let mw=200;
    let net=puppy_netlist_find_net(elec,net_id);
    if net {
        let cls=puppy_netlist_find_class(elec,j_string(net,"class_id"));
        if cls {
            let cmw=puppy_pcb_mm_to_um(j_get(cls,"minimum_width"),200);
            if cmw>mw {mw=cmw;}
        }
    }
    return mw;
}

fn puppy_pcb_add_issue(issues,markers,sev,code,msg,x_um,y_um,net_id) {
    let o=j_object();
    cg_j_text(o,"severity",sev);
    cg_j_text(o,"code",code);
    cg_j_text(o,"message",msg);
    if net_id && m_len(net_id) {cg_j_text(o,"netId",net_id);}
    j_add(o,"at",puppy_pcb_make_xy_json(x_um,y_um));
    j_add(issues,0,o);
    if markers {
        let mk=m_take(24);
        store64(mk,x_um);store64(mk+8,y_um);store64(mk+16,m_eq(sev,"error"));
        cg_push(markers,mk);
    }
    return 1;
}

// DRC holds pointers to segments. The autorouter holds flat records with
// the same first 56 bytes. Return whether any pair violates the skew limit.
// The autorouter needs only the answer, so it can stop at the first error.
fn puppy_pcb_diff_pairs(elec,board,segs,sc,stride,issues) {
    let skewed=0;let wh=0;
    if issues {wh=m_take(16);puppy_pcb_board_size_um(board,wh);}
    let max_skew_um=puppy_pcb_mm_to_um(j_get(board,"maxDiffSkewMm"),500);
    let dp_net=pc_first(j_get(elec,"nets"));
    while dp_net {
        let nname=j_string(dp_net,"name");let nid=j_string(dp_net,"id");
        let nl=m_len(nname);let mate_name="";
        if nl>3 && m_eq(nname+nl-3,"_DP") {mate_name=m_cat(m_slice(nname,nl-3),"_DM");}
        else if nl>2 && m_eq(nname+nl-2,"_P") {mate_name=m_cat(m_slice(nname,nl-2),"_N");}
        if m_len(mate_name) {
            let mn=puppy_netlist_find_net(elec,mate_name);
            if mn {
                let mnid=j_string(mn,"id");
                let len_a=0;let len_b=0;let mask_a=0;let mask_b=0;
                let si=0;
                while si<sc {
                    let sg=segs+stride*si;
                    if !stride {sg=cg_at(segs,si);}
                    let sn=load64(sg+48);
                    let positive=m_eq(sn,nid);
                    if positive || m_eq(sn,mnid) {
                        let dx=load64(sg+16)-load64(sg);let dy=load64(sg+24)-load64(sg+8);
                        let slen=puppy_pcb_isqrt(dx*dx+dy*dy);
                        if positive {len_a=len_a+slen;mask_a=mask_a|load64(sg+40);}
                        else {len_b=len_b+slen;mask_b=mask_b|load64(sg+40);}
                    }
                    si=si+1;
                }
                if len_a>0 && len_b>0 {
                    if cg_abs(len_a-len_b)>max_skew_um {
                        if !issues {return 1;}
                        skewed=1;
                        puppy_pcb_add_issue(issues,0,"error","diff_pair_skew",
                            m_cat("Differential pair skew exceeds limit: ",m_cat(nname,m_cat(" vs ",mate_name))),
                            load64(wh)/2,load64(wh+8)/2,nid);
                    }
                    if issues && ((mask_a&(mask_a-1)) || (mask_b&(mask_b-1)) || mask_a!=mask_b) {
                        puppy_pcb_add_issue(issues,0,"warning","diff_pair_layer_change",
                            m_cat("Differential pair changes or mismatches copper layer: ",nname),load64(wh)/2,load64(wh+8)/2,nid);
                    }
                }
            }
        }
        dp_net=load64(dp_net+24);
    }
    return skewed;
}

// Analyzes board connectivity, generates ratsnest airwires (32 bytes each: x0,y0,x1,y1),
// collects DRC markers (24 bytes each: x,y,is_error), and returns full JSON report.
fn puppy_pcb_analyze_board(project,board,out_ratsnest,out_markers) {
    let elec=puppy_netlist_electrical(project);
    let out=j_object();
    let issues=j_array();
    if !board {
        cg_j_text(out,"status","empty");
        cg_j_int(out,"placementCount",0);cg_j_int(out,"trackCount",0);
        cg_j_int(out,"viaCount",0);cg_j_int(out,"holeCount",0);
        cg_j_int(out,"zoneCount",0);cg_j_int(out,"unroutedCount",0);
        cg_j_int(out,"errorCount",0);cg_j_int(out,"warningCount",0);
        j_add(out,"issues",issues);
        return out;
    }

    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);
    let board_clr=puppy_pcb_mm_to_um(j_get(board,"clearance"),250);
    if board_clr<100 {board_clr=100;}

    let pls=j_get(board,"placements");
    let trs=j_get(board,"tracks");
    let vis=j_get(board,"vias");
    let hls=j_get(board,"holes");
    let zns=j_get(board,"zones");

    // 1. Collect all placed pads
    let pads=cg_array();
    let drills=cg_array(); // 24 bytes: x_um, y_um, rad_um
    let pl=pc_first(pls);
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let pp=cg_array();
            puppy_pcb_placement_world_pads(elec,pl,comp,0,pp,0);
            let k=0;let pk=cg_count(pp);
            while k<pk {
                let wp=cg_at(pp,k);
                cg_push(pads,wp);
                if load64(wp+32)>0 {
                    let dr=m_take(24);
                    store64(dr,load64(wp));store64(dr+8,load64(wp+8));store64(dr+16,load64(wp+32)/2);
                    cg_push(drills,dr);
                }
                k=k+1;
            }
        }
        pl=load64(pl+24);
    }

    // 2. Collect mounting holes for drill DRC
    let xy=m_take(16);let xy2=m_take(16);
    let hl=pc_first(hls);
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            let hx=load64(xy);let hy=load64(xy+8);
            let hd=puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000);
            let dr=m_take(24);store64(dr,hx);store64(dr+8,hy);store64(dr+16,hd/2);
            cg_push(drills,dr);
            if hx-hd/2<board_clr || hx+hd/2>bw-board_clr || hy-hd/2<board_clr || hy+hd/2>bh-board_clr {
                puppy_pcb_add_issue(issues,out_markers,"error","drill_edge_clearance",
                    m_cat("Mounting hole ",m_cat(j_string(hl,"id")," too close to board edge")),hx,hy,"");
            }
        }
        hl=load64(hl+24);
    }

    // Check overlapping drills
    let di=0;let dc=cg_count(drills);
    while di<dc {
        let da=cg_at(drills,di);
        let ax=load64(da);let ay=load64(da+8);let ar=load64(da+16);
        let dj=di+1;
        while dj<dc {
            let db=cg_at(drills,dj);
            let dx=ax-load64(db);let dy=ay-load64(db+8);
            let req=ar+load64(db+16)+250;
            if dx*dx+dy*dy<req*req {
                puppy_pcb_add_issue(issues,out_markers,"error","overlapping_drills",
                    "Drill holes overlap or breach minimum drill clearance",(ax+load64(db))/2,(ay+load64(db+8))/2,"");
            }
            dj=dj+1;
        }
        di=di+1;
    }

    // Check pad bounds & pad-to-edge clearance, and precompute per-pad clearance
    let pi=0;let pc=cg_count(pads);
    let pad_clr=0;
    if pc>0 {pad_clr=m_take(pc*8);}
    while pi<pc {
        let wp=cg_at(pads,pi);
        let px=load64(wp);let py=load64(wp+8);
        let hw=load64(wp+16)/2;let hh=load64(wp+24)/2;
        store64(pad_clr+pi*8,puppy_pcb_net_clearance_um(elec,board_clr,load64(wp+56)));
        if px-hw<0 || px+hw>bw || py-hh<0 || py+hh>bh {
            puppy_pcb_add_issue(issues,out_markers,"error","out_of_bounds",
                m_cat("Pad ",m_cat(load64(wp+64)," lies outside board outline")),px,py,load64(wp+56));
        }else if px-hw<board_clr || px+hw>bw-board_clr || py-hh<board_clr || py+hh>bh-board_clr {
            puppy_pcb_add_issue(issues,out_markers,"error","copper_edge_clearance",
                m_cat("Pad ",m_cat(load64(wp+64)," violates edge clearance")),px,py,load64(wp+56));
        }
        pi=pi+1;
    }

    // 3. Collect track segments: 96 bytes [ax, ay, bx, by, width, lmask, net_id, clr, minx, maxx, miny, maxy]
    let segs=cg_array();
    let tr=pc_first(trs);
    while tr {
        if puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
            let ax=load64(xy);let ay=load64(xy+8);
            let bx=load64(xy2);let by=load64(xy2+8);
            let w_um=puppy_pcb_mm_to_um(j_get(tr,"width"),300);
            let nid=j_string(tr,"net_id");
            let lmask=puppy_pcb_layer_bit(j_string(tr,"layer"));
            let sg=m_take(96);
            store64(sg,ax);store64(sg+8,ay);store64(sg+16,bx);store64(sg+24,by);
            store64(sg+32,w_um);store64(sg+40,lmask);store64(sg+48,nid);
            store64(sg+56,puppy_pcb_net_clearance_um(elec,board_clr,nid));
            let mix=ax;let mxx=bx;if bx<ax {mix=bx;mxx=ax;}
            let miy=ay;let mxy=by;if by<ay {miy=by;mxy=ay;}
            store64(sg+64,mix);store64(sg+72,mxx);store64(sg+80,miy);store64(sg+88,mxy);
            cg_push(segs,sg);

            let minw=puppy_pcb_net_min_width_um(elec,nid);
            if w_um<minw {
                let neck_ok=0;
                let sdx=bx-ax;let sdy=by-ay;
                if w_um>=150 && sdx*sdx+sdy*sdy<=7840000 {
                    let pk2=0;
                    while pk2<pc && !neck_ok {
                        let wp2=cg_at(pads,pk2);
                        if (load64(wp2+40)&lmask) && m_eq(load64(wp2+56),nid) {
                            let wpx2=load64(wp2);let wpy2=load64(wp2+8);
                            let hw2=load64(wp2+16)/2;let hh2=load64(wp2+24)/2;
                            let dxa=cg_abs(ax-wpx2)-hw2;if dxa<0 {dxa=0;}
                            let dya=cg_abs(ay-wpy2)-hh2;if dya<0 {dya=0;}
                            let dra2=dxa*dxa+dya*dya;
                            let dxb=cg_abs(bx-wpx2)-hw2;if dxb<0 {dxb=0;}
                            let dyb=cg_abs(by-wpy2)-hh2;if dyb<0 {dyb=0;}
                            let drb2=dxb*dxb+dyb*dyb;
                            let dca2=(ax-wpx2)*(ax-wpx2)+(ay-wpy2)*(ay-wpy2);
                            let dcb2=(bx-wpx2)*(bx-wpx2)+(by-wpy2)*(by-wpy2);
                            if dra2<=62500 || drb2<=62500 || (dca2<=6760000 && dcb2<=6760000) {
                                let pmin=load64(wp2+16);if load64(wp2+24)<pmin {pmin=load64(wp2+24);}
                                if pmin<minw {neck_ok=1;}
                                else {
                                    let pclr2=load64(pad_clr+pk2*8);
                                    let pk3=0;
                                    while pk3<pc && !neck_ok {
                                        let wp3=cg_at(pads,pk3);
                                        if (load64(wp3+40)&lmask) && !m_eq(load64(wp3+56),nid) {
                                            let rclr=pclr2;let oc3=load64(pad_clr+pk3*8);if oc3>rclr {rclr=oc3;}
                                            let lim=minw+rclr+200;
                                            let fdx=load64(wp3)-wpx2;let fdy=load64(wp3+8)-wpy2;
                                            if fdx*fdx+fdy*fdy<=lim*lim {neck_ok=1;}
                                        }
                                        pk3=pk3+1;
                                    }
                                }
                            }
                        }
                        pk2=pk2+1;
                    }
                }
                if !neck_ok {
                    puppy_pcb_add_issue(issues,out_markers,"error","minimum_track_width",
                        m_cat("Track width violates net class minimum on ",nid),(ax+bx)/2,(ay+by)/2,nid);
                }
            }
            let htw=w_um/2;
            if ax-htw<board_clr || ax+htw>bw-board_clr || ay-htw<board_clr || ay+htw>bh-board_clr
                || bx-htw<board_clr || bx+htw>bw-board_clr || by-htw<board_clr || by+htw>bh-board_clr {
                puppy_pcb_add_issue(issues,out_markers,"error","copper_edge_clearance",
                    m_cat("Track ",m_cat(j_string(tr,"id")," violates board edge clearance")),(ax+bx)/2,(ay+by)/2,nid);
            }
        }
        tr=load64(tr+24);
    }

    // 4. Collect vias: 40 bytes [x, y, diam, net_id, clr]
    let vias=cg_array();
    let vi=pc_first(vis);
    while vi {
        if puppy_pcb_xy_um(j_get(vi,"at"),xy) {
            let vx=load64(xy);let vy=load64(xy+8);
            let vd=puppy_pcb_mm_to_um(j_get(vi,"diameter"),1000);
            let nid=j_string(vi,"net_id");
            let vr=m_take(40);
            store64(vr,vx);store64(vr+8,vy);store64(vr+16,vd);store64(vr+24,nid);
            store64(vr+32,puppy_pcb_net_clearance_um(elec,board_clr,nid));
            cg_push(vias,vr);
            if vx-vd/2<board_clr || vx+vd/2>bw-board_clr || vy-vd/2<board_clr || vy+vd/2>bh-board_clr {
                puppy_pcb_add_issue(issues,out_markers,"error","copper_edge_clearance",
                    m_cat("Via ",m_cat(j_string(vi,"id")," violates board edge clearance")),vx,vy,nid);
            }
        }
        vi=load64(vi+24);
    }

    // 5. Same-layer copper clearance checks
    let sc=cg_count(segs);
    let si=0;
    while si<sc {
        let sa=cg_at(segs,si);
        let na=load64(sa+48);let la=load64(sa+40);let wa=load64(sa+32);
        let ca=load64(sa+56);
        let mix_a=load64(sa+64);let mxx_a=load64(sa+72);let miy_a=load64(sa+80);let mxy_a=load64(sa+88);
        let sj=si+1;
        while sj<sc {
            let sb=cg_at(segs,sj);
            let nb=load64(sb+48);
            if (load64(sb+40)&la) && !m_eq(na,nb) {
                let cb=load64(sb+56);
                let req_clr=ca;if cb>req_clr {req_clr=cb;}
                let min_d=(wa+load64(sb+32))/2+req_clr;
                if mxx_a+min_d>=load64(sb+64) && load64(sb+72)+min_d>=mix_a
                    && mxy_a+min_d>=load64(sb+80) && load64(sb+88)+min_d>=miy_a {
                    let d2=puppy_pcb_seg_seg_dist2(load64(sa),load64(sa+8),load64(sa+16),load64(sa+24),
                                                   load64(sb),load64(sb+8),load64(sb+16),load64(sb+24));
                    if d2<min_d*min_d {
                        let mx=(load64(sa)+load64(sa+16)+load64(sb)+load64(sb+16))/4;
                        let my=(load64(sa+8)+load64(sa+24)+load64(sb+8)+load64(sb+24))/4;
                        puppy_pcb_add_issue(issues,out_markers,"error","copper_clearance",
                            m_cat("Track clearance violation between ",m_cat(na,m_cat(" and ",nb))),mx,my,na);
                    }
                }
            }
            sj=sj+1;
        }
        // Track vs foreign pads
        let pk=0;
        while pk<pc {
            let wp=cg_at(pads,pk);
            let pn=load64(wp+56);
            if (load64(wp+40)&la) && !m_eq(na,pn) {
                let cp=load64(pad_clr+pk*8);
                let req_clr=ca;if cp>req_clr {req_clr=cp;}
                let pr=load64(wp+16);if load64(wp+24)<pr {pr=load64(wp+24);}
                let min_d=wa/2+pr/2+req_clr-100;
                if min_d<100 {min_d=100;}
                let px=load64(wp);let py=load64(wp+8);
                if px+min_d>=mix_a && px-min_d<=mxx_a && py+min_d>=miy_a && py-min_d<=mxy_a {
                    let d2=puppy_pcb_seg_pt_dist2(px,py,load64(sa),load64(sa+8),load64(sa+16),load64(sa+24));
                    if d2<min_d*min_d {
                        puppy_pcb_add_issue(issues,out_markers,"error","copper_clearance",
                            m_cat("Track on ",m_cat(na,m_cat(" too close to pad ",load64(wp+64)))),px,py,na);
                    }
                }
            }
            pk=pk+1;
        }
        si=si+1;
    }

    // Pad-to-foreign-via & via-to-via clearance
    let vc=cg_count(vias);
    let vk=0;
    while vk<vc {
        let va=cg_at(vias,vk);
        let na=load64(va+24);let vx=load64(va);let vy=load64(va+8);let vr=load64(va+16)/2;
        let ca=load64(va+32);
        let vl=vk+1;
        while vl<vc {
            let vb=cg_at(vias,vl);
            let nb=load64(vb+24);
            if !m_eq(na,nb) {
                let req_clr=ca;let cb=load64(vb+32);
                if cb>req_clr {req_clr=cb;}
                let min_d=vr+load64(vb+16)/2+req_clr;
                let dx=vx-load64(vb);let dy=vy-load64(vb+8);
                if cg_abs(dx)<min_d && cg_abs(dy)<min_d && dx*dx+dy*dy<min_d*min_d {
                    puppy_pcb_add_issue(issues,out_markers,"error","copper_clearance",
                        m_cat("Via clearance violation between ",m_cat(na,m_cat(" and ",nb))),(vx+load64(vb))/2,(vy+load64(vb+8))/2,na);
                }
            }
            vl=vl+1;
        }
        si=0;
        while si<sc {
            let sb=cg_at(segs,si);
            let nb=load64(sb+48);
            if !m_eq(na,nb) {
                let req_clr=ca;let cb=load64(sb+56);
                if cb>req_clr {req_clr=cb;}
                let min_d=vr+load64(sb+32)/2+req_clr;
                if vx+min_d>=load64(sb+64) && vx-min_d<=load64(sb+72)
                    && vy+min_d>=load64(sb+80) && vy-min_d<=load64(sb+88) {
                    let d2=puppy_pcb_seg_pt_dist2(vx,vy,load64(sb),load64(sb+8),load64(sb+16),load64(sb+24));
                    if d2<min_d*min_d {
                        puppy_pcb_add_issue(issues,out_markers,"error","copper_clearance",
                            m_cat("Via on ",m_cat(na,m_cat(" violates clearance to track ",nb))),vx,vy,na);
                    }
                }
            }
            si=si+1;
        }
        vk=vk+1;
    }

    // 6. Connectivity Union-Find over pads + track endpoints + vias + zones per net
    // Graph nodes: [0..pc-1] = pads, [pc..pc+2*sc-1] = seg endpoints, [pc+2*sc..pc+2*sc+vc-1] = vias
    let tot=pc+2*sc+vc;
    let unrouted_cnt=0;
    if tot>0 {
        let parent=m_take(tot*8);
        let nx=m_take(tot*8);let ny=m_take(tot*8);
        let nl=m_take(tot*8);let nn=m_take(tot*8);
        let gi=0;
        while gi<tot {store64(parent+gi*8,gi);gi=gi+1;}
        pi=0;
        while pi<pc {
            let wp=cg_at(pads,pi);
            store64(nx+pi*8,load64(wp));store64(ny+pi*8,load64(wp+8));
            store64(nl+pi*8,load64(wp+40));store64(nn+pi*8,load64(wp+56));
            pi=pi+1;
        }
        si=0;
        while si<sc {
            let sg=cg_at(segs,si);
            let i0=pc+si*2;let i1=i0+1;
            store64(nx+i0*8,load64(sg));store64(ny+i0*8,load64(sg+8));
            store64(nl+i0*8,load64(sg+40));store64(nn+i0*8,load64(sg+48));
            store64(nx+i1*8,load64(sg+16));store64(ny+i1*8,load64(sg+24));
            store64(nl+i1*8,load64(sg+40));store64(nn+i1*8,load64(sg+48));
            puppy_pcb_union(parent,i0,i1);
            si=si+1;
        }
        vk=0;
        while vk<vc {
            let vr=cg_at(vias,vk);
            let iv=pc+2*sc+vk;
            store64(nx+iv*8,load64(vr));store64(ny+iv*8,load64(vr+8));
            store64(nl+iv*8,15);store64(nn+iv*8,load64(vr+24));
            vk=vk+1;
        }

        // Connect coincident/touching same-net copper vertices
        let ia=0;
        while ia<tot {
            let na=load64(nn+ia*8);
            if m_len(na) {
                let ax=load64(nx+ia*8);let ay=load64(ny+ia*8);let la=load64(nl+ia*8);
                let ib=ia+1;
                while ib<tot {
                    let dx=ax-load64(nx+ib*8);
                    if cg_abs(dx)<=500 {
                        let dy=ay-load64(ny+ib*8);
                        if cg_abs(dy)<=500 && dx*dx+dy*dy<=250000
                            && (load64(nl+ib*8)&la) && m_eq(na,load64(nn+ib*8)) {
                            puppy_pcb_union(parent,ia,ib);
                        }
                    }
                    ib=ib+1;
                }
            }
            ia=ia+1;
        }
        // Connect copper endpoints falling anywhere along same-net track segments (T-junctions)
        si=0;
        while si<sc {
            let sg=cg_at(segs,si);
            let na=load64(sg+48);let la=load64(sg+40);
            let tol=load64(sg+32)/2+250;
            let s_minx=load64(sg+64)-tol;let s_maxx=load64(sg+72)+tol;
            let s_miny=load64(sg+80)-tol;let s_maxy=load64(sg+88)+tol;
            let i0=pc+si*2;
            ia=0;
            while ia<tot {
                let px=load64(nx+ia*8);let py=load64(ny+ia*8);
                if px>=s_minx && px<=s_maxx && py>=s_miny && py<=s_maxy
                    && (load64(nl+ia*8)&la) && m_eq(na,load64(nn+ia*8)) {
                    let d2=puppy_pcb_seg_pt_dist2(px,py,load64(sg),load64(sg+8),load64(sg+16),load64(sg+24));
                    if d2<=tol*tol {puppy_pcb_union(parent,i0,ia);}
                }
                ia=ia+1;
            }
            si=si+1;
        }
        // Connect same-net nodes inside copper zones
        let zn=pc_first(zns);
        while zn {
            let znid=j_string(zn,"net_id");
            let zl=puppy_pcb_layer_bit(j_string(zn,"layer"));
            let anchor=-1;
            ia=0;
            while ia<tot {
                if (load64(nl+ia*8)&zl) && m_eq(znid,load64(nn+ia*8))
                    && puppy_pcb_pt_in_zone(zn,load64(nx+ia*8),load64(ny+ia*8)) {
                    if anchor<0 {anchor=ia;}else {puppy_pcb_union(parent,anchor,ia);}
                }
                ia=ia+1;
            }
            zn=load64(zn+24);
        }

        // Build minimal ratsnest per net & report unrouted nets
        let seen_nets=j_object();
        pi=0;
        while pi<pc {
            let nid=load64(nn+pi*8);
            if m_len(nid) && !j_get(seen_nets,nid) {
                cg_j_int(seen_nets,nid,1);
                let npads=cg_array();
                let pj=pi;
                while pj<pc {
                    if m_eq(load64(nn+pj*8),nid) {cg_push(npads,pj);}
                    pj=pj+1;
                }
                let np=cg_count(npads);
                if np>=2 {
                    // Prim's MST over pad components
                    let connected=m_take(np*8);gui__zero(connected,np*8);
                    store64(connected,1);
                    let r0=puppy_pcb_find_root(parent,cg_at(npads,0));
                    let m=0;
                    while m<np {
                        if puppy_pcb_find_root(parent,cg_at(npads,m))==r0 {store64(connected+m*8,1);}
                        m=m+1;
                    }
                    let unrouted_here=0;
                    let step=0;
                    while step<np {
                        let best_u=-1;let best_v=-1;let best_d=0;
                        let u=0;
                        while u<np {
                            if load64(connected+u*8) {
                                let ui=cg_at(npads,u);
                                let v=0;
                                while v<np {
                                    if !load64(connected+v*8) {
                                        let vi2=cg_at(npads,v);
                                        let dx=load64(nx+ui*8)-load64(nx+vi2*8);
                                        let dy=load64(ny+ui*8)-load64(ny+vi2*8);
                                        let d2=dx*dx+dy*dy;
                                        if best_u<0 || d2<best_d {best_u=u;best_v=v;best_d=d2;}
                                    }
                                    v=v+1;
                                }
                            }
                            u=u+1;
                        }
                        if best_u>=0 {
                            unrouted_here=unrouted_here+1;
                            let ui=cg_at(npads,best_u);let vi2=cg_at(npads,best_v);
                            if out_ratsnest {
                                let rw=m_take(32);
                                store64(rw,load64(nx+ui*8));store64(rw+8,load64(ny+ui*8));
                                store64(rw+16,load64(nx+vi2*8));store64(rw+24,load64(ny+vi2*8));
                                cg_push(out_ratsnest,rw);
                            }
                            let rv=puppy_pcb_find_root(parent,vi2);
                            m=0;
                            while m<np {
                                if puppy_pcb_find_root(parent,cg_at(npads,m))==rv {store64(connected+m*8,1);}
                                m=m+1;
                            }
                        }else {step=np;}
                        step=step+1;
                    }
                    if unrouted_here>0 {
                        unrouted_cnt=unrouted_cnt+unrouted_here;
                        let pfirst=cg_at(npads,0);
                        puppy_pcb_add_issue(issues,0,"warning","unrouted_net",
                            m_cat("Net ",m_cat(nid,m_cat(" has ",m_cat(m_int(unrouted_here)," unrouted connection(s)")))),
                            load64(nx+pfirst*8),load64(ny+pfirst*8),nid);
                    }
                }
            }
            pi=pi+1;
        }
    }

    // 7. Fab-ready DRC checks: min_drill_violation, keepout_violation, courtyard_overlap, diff_pair_skew, silkscreen_off_board
    let min_drill_um=puppy_pcb_mm_to_um(j_get(board,"minDrillMm"),150);
    if min_drill_um<50 {min_drill_um=50;}
    pi=0;
    while pi<pc {
        let wp=cg_at(pads,pi);
        let d_um=load64(wp+32);
        if d_um>0 && d_um<min_drill_um {
            puppy_pcb_add_issue(issues,out_markers,"error","min_drill_violation",
                m_cat("Pad drill ",m_cat(load64(wp+64)," below board minDrillMm")),load64(wp),load64(wp+8),load64(wp+56));
        }
        pi=pi+1;
    }
    vk=0;
    while vk<vc {
        let vi_row=pc_first(vis);let kvi=0;
        while vi_row && kvi<vk {vi_row=load64(vi_row+24);kvi=kvi+1;}
        if vi_row {
            let vd_um=puppy_pcb_mm_to_um(j_get(vi_row,"drill"),500);
            if vd_um>0 && vd_um<min_drill_um {
                let vr=cg_at(vias,vk);
                puppy_pcb_add_issue(issues,out_markers,"error","min_drill_violation",
                    m_cat("Via ",m_cat(j_string(vi_row,"id")," drill below board minDrillMm")),load64(vr),load64(vr+8),load64(vr+24));
            }
        }
        vk=vk+1;
    }

    // Collect placement courtyards & body bboxes: [x0, y0, x1, y1, side, has_crt, allow_ovh, ref_str] (64 bytes)
    let crts=cg_array();
    pl=pc_first(pls);
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp && puppy_pcb_xy_um(j_get(pl,"at"),xy) {
            let ox=load64(xy);let oy=load64(xy+8);
            let rot=puppy_pcb_norm_rot(j_integer(pl,"rotation"));
            let side=1;if m_eq(j_string(pl,"side"),"B.Cu") || m_eq(j_string(pl,"side"),"back") {side=-1;}
            let bbx=m_take(32);let dummy_pads=cg_array();
            puppy_pcb_placement_world_pads_ex(elec,pl,comp,0,dummy_pads,bbx,0);
            let x0=load64(bbx);let y0=load64(bbx+8);let x1=load64(bbx+16);let y1=load64(bbx+24);
            let has_crt=0;
            let lp_pat=j_get(comp,"landPattern");
            let crt_obj=j_get(lp_pat,"courtyard");
            if crt_obj && puppy_pcb_xy_um(j_get(crt_obj,"min"),xy) && puppy_pcb_xy_um(j_get(crt_obj,"max"),xy2) {
                has_crt=1;
                let p0=m_take(16);let p1=m_take(16);
                puppy_pcb_rot_pt(load64(xy),load64(xy+8),rot,side,p0);
                puppy_pcb_rot_pt(load64(xy2),load64(xy2+8),rot,side,p1);
                let cx0=ox+load64(p0);let cx1=ox+load64(p1);if cx1<cx0 {let t=cx0;cx0=cx1;cx1=t;}
                let cy0=oy+load64(p0+8);let cy1=oy+load64(p1+8);if cy1<cy0 {let t=cy0;cy0=cy1;cy1=t;}
                x0=cx0;y0=cy0;x1=cx1;y1=cy1;
            }
            let allow_ovh=j_value(j_get(pl,"allowOverhang"))!=0 || j_value(j_get(pl,"allowOverlap"))!=0;
            let rec=m_take(64);
            store64(rec,x0);store64(rec+8,y0);store64(rec+16,x1);store64(rec+24,y1);
            store64(rec+32,side);store64(rec+40,has_crt);store64(rec+48,allow_ovh);
            store64(rec+56,j_string(comp,"reference"));
            cg_push(crts,rec);
            if !allow_ovh && (x0<0 || x1>bw || y0<0 || y1>bh) {
                puppy_pcb_add_issue(issues,out_markers,"warning","silkscreen_off_board",
                    m_cat("Component ",m_cat(j_string(comp,"reference")," body extends outside board edge")),(x0+x1)/2,(y0+y1)/2,"");
            }
        }
        pl=load64(pl+24);
    }

    // Pairwise courtyard overlap (only for footprints with explicit courtyard)
    let ci=0;let cc=cg_count(crts);
    while ci<cc {
        let ca=cg_at(crts,ci);
        if load64(ca+40) && !load64(ca+48) {
            let cj=ci+1;
            while cj<cc {
                let cb=cg_at(crts,cj);
                if load64(cb+40) && !load64(cb+48) && load64(ca+32)==load64(cb+32) {
                    if load64(ca)<load64(cb+16) && load64(ca+16)>load64(cb)
                        && load64(ca+8)<load64(cb+24) && load64(ca+24)>load64(cb+8) {
                        puppy_pcb_add_issue(issues,out_markers,"error","courtyard_overlap",
                            m_cat("Courtyard overlap between ",m_cat(load64(ca+56),m_cat(" and ",load64(cb+56)))),
                            (load64(ca)+load64(ca+16))/2,(load64(ca+8)+load64(ca+24))/2,"");
                    }
                }
                cj=cj+1;
            }
        }
        ci=ci+1;
    }

    // Keepout checks
    let ko=pc_first(j_get(board,"keepouts"));
    while ko {
        if puppy_pcb_xy_um(j_get(ko,"min"),xy) && puppy_pcb_xy_um(j_get(ko,"max"),xy2) {
            let kx0=load64(xy);let ky0=load64(xy+8);let kx1=load64(xy2);let ky1=load64(xy2+8);
            if kx1<kx0 {let t=kx0;kx0=kx1;kx1=t;}
            if ky1<ky0 {let t=ky0;ky0=ky1;ky1=t;}
            let kkind=j_string(ko,"kind");let klay=j_string(ko,"layer");let kname=j_string(ko,"name");
            let ex_ref=j_string(ko,"excludeRef");
            if m_eq(kkind,"component") || m_eq(kkind,"module") {
                ci=0;
                while ci<cc {
                    let cr=cg_at(crts,ci);
                    if (!m_len(ex_ref) || !m_eq(load64(cr+56),ex_ref))
                        && load64(cr)<kx1 && load64(cr+16)>kx0 && load64(cr+8)<ky1 && load64(cr+24)>ky0 {
                        let side_ok=m_eq(klay,"All") || !m_len(klay)
                            || (load64(cr+32)>0 && (m_eq(klay,"F.CrtYd") || m_eq(klay,"F.Cu")))
                            || (load64(cr+32)<0 && (m_eq(klay,"B.CrtYd") || m_eq(klay,"B.Cu")));
                        if side_ok {
                            puppy_pcb_add_issue(issues,out_markers,"error","keepout_violation",
                                m_cat(load64(cr+56),m_cat(" violates keepout ",kname)),
                                (load64(cr)+load64(cr+16))/2,(load64(cr+8)+load64(cr+24))/2,"");
                        }
                    }
                    ci=ci+1;
                }
            }else {
                let klm=15;
                if m_eq(klay,"F.Cu") {klm=1;}else if m_eq(klay,"B.Cu") {klm=2;}
                else if m_eq(klay,"In1.Cu") {klm=4;}else if m_eq(klay,"In2.Cu") {klm=8;}
                si=0;
                while si<sc {
                    let sg=cg_at(segs,si);
                    if (load64(sg+40)&klm) && load64(sg+64)<kx1 && load64(sg+72)>kx0
                        && load64(sg+80)<ky1 && load64(sg+88)>ky0 {
                        puppy_pcb_add_issue(issues,out_markers,"error","keepout_violation",
                            m_cat("Track on ",m_cat(load64(sg+48),m_cat(" enters copper keepout ",kname))),
                            (load64(sg)+load64(sg+16))/2,(load64(sg+8)+load64(sg+24))/2,load64(sg+48));
                    }
                    si=si+1;
                }
            }
        }
        ko=load64(ko+24);
    }

    // Silkscreen label DRC checks: silk_off_board, silk_over_pad, silk_overlap
    let silk_labels=puppy_pcb_solve_silk_labels(elec,board,bw,bh);
    let sl_n=cg_count(silk_labels);
    let bt_boxes=cg_array();
    let btx=pc_first(j_get(board,"texts"));
    while btx {
        let bts=j_string(btx,"text");
        if m_len(bts) && puppy_pcb_xy_um(j_get(btx,"at"),xy) {
            let btsz=puppy_pcb_mm_to_um(j_get(btx,"size"),1200);
            let btth=puppy_pcb_mm_to_um(j_get(btx,"thickness"),(btsz*16)/100);
            if btth<100 {btth=100;}
            let btrot=puppy_pcb_norm_rot(j_integer(btx,"rotation"));
            let btlay=puppy_pcb_norm_silk_layer(j_string(btx,"layer"));
            let bt_b=0;if btlay && m_eq(btlay,"B.SilkS") {bt_b=1;}
            let btal=puppy_pcb_silk_align_code(j_string(btx,"align"));
            let btrec=m_take(48);
            puppy_pcb_silk_bounds(bts,load64(xy),load64(xy+8),btsz,btth,btrot,bt_b,btal,btrec);
            store64(btrec+32,bt_b);store64(btrec+40,bts);
            cg_push(bt_boxes,btrec);
        }
        btx=load64(btx+24);
    }
    let btb_n=cg_count(bt_boxes);

    let sli=0;
    while sli<sl_n {
        let srec=cg_at(silk_labels,sli);
        if load64(srec+8) {
            let sref=load64(srec+104);
            let srx=load64(srec+16);let sry=load64(srec+24);
            let sb=load64(srec+56);
            let sbx0=load64(srec+72);let sby0=load64(srec+80);
            let sbx1=load64(srec+88);let sby1=load64(srec+96);
            if !load64(srec+112) && (sbx0<0 || sby0<0 || sbx1>bw || sby1>bh) {
                puppy_pcb_add_issue(issues,out_markers,"warning","silk_off_board",
                    m_cat("Silkscreen label ",m_cat(sref," extends outside board edge")),srx,sry,"");
            }
            // Check against pads on same side (50 um margin)
            let pchk=0;let pad_hit=0;
            while pchk<pc && !pad_hit {
                let wp=cg_at(pads,pchk);
                let pm=load64(wp+40);let dr=load64(wp+32);
                let on_side=(pm==15 || pm==3 || dr>0) || (!sb && (pm&1)) || (sb && (pm&2));
                if on_side {
                    let px=load64(wp);let py=load64(wp+8);
                    let hw=load64(wp+16)/2+50;let hh=load64(wp+24)/2+50;
                    if sbx0<px+hw && sbx1>px-hw && sby0<py+hh && sby1>py-hh {
                        pad_hit=1;
                        puppy_pcb_add_issue(issues,out_markers,"warning","silk_over_pad",
                            m_cat("Silkscreen label ",m_cat(sref," overlaps pad")),srx,sry,"");
                    }
                }
                pchk=pchk+1;
            }
            // Check against other refdes labels on same side
            let slj=sli+1;
            while slj<sl_n {
                let srec2=cg_at(silk_labels,slj);
                if load64(srec2+8) && load64(srec2+56)==sb {
                    if sbx0<load64(srec2+88) && sbx1>load64(srec2+72)
                        && sby0<load64(srec2+96) && sby1>load64(srec2+80) {
                        puppy_pcb_add_issue(issues,out_markers,"warning","silk_overlap",
                            m_cat("Silkscreen overlap between ",m_cat(sref,m_cat(" and ",load64(srec2+104)))),
                            srx,sry,"");
                    }
                }
                slj=slj+1;
            }
            // Check against board-level silkscreen texts on same side
            let bti=0;
            while bti<btb_n {
                let btrec=cg_at(bt_boxes,bti);
                if load64(btrec+32)==sb {
                    if sbx0<load64(btrec+16) && sbx1>load64(btrec)
                        && sby0<load64(btrec+24) && sby1>load64(btrec+8) {
                        puppy_pcb_add_issue(issues,out_markers,"warning","silk_overlap",
                            m_cat("Silkscreen overlap between ",m_cat(sref,m_cat(" and ",load64(btrec+40)))),
                            srx,sry,"");
                    }
                }
                bti=bti+1;
            }
        }
        sli=sli+1;
    }

    puppy_pcb_diff_pairs(elec,board,segs,sc,0,issues);

    // Mezzanine / paired-component registration checks
    let rchk=pc_first(j_get(board,"registrationChecks"));
    while rchk {
        let ra=j_string(rchk,"refA");let rb=j_string(rchk,"refB");
        let ca=puppy_netlist_find_component(elec,ra);let cb=puppy_netlist_find_component(elec,rb);
        if ca && cb {
            let ida=j_string(ca,"id");let idb=j_string(cb,"id");
            let pa=0;let pb=0;
            pl=pc_first(pls);
            while pl {
                if m_eq(j_string(pl,"component_id"),ida) {pa=pl;}
                else if m_eq(j_string(pl,"component_id"),idb) {pb=pl;}
                pl=load64(pl+24);
            }
            if pa && pb && puppy_pcb_xy_um(j_get(pa,"at"),xy) && puppy_pcb_xy_um(j_get(pb,"at"),xy2) {
                let exp=m_take(16);
                if puppy_pcb_xy_um(j_get(rchk,"expectedDeltaMm"),exp) {
                    let adx=load64(xy2)-load64(xy);let ady=load64(xy2+8)-load64(xy+8);
                    let tol=puppy_pcb_mm_to_um(j_get(rchk,"toleranceMm"),50);
                    let ddx=cg_abs(adx-load64(exp));let ddy=cg_abs(ady-load64(exp+8));
                    if ddx>tol || ddy>tol {
                        puppy_pcb_add_issue(issues,0,"error","mezzanine_misaligned",
                            m_cat("Registration mismatch between ",m_cat(ra,m_cat(" and ",rb))),
                            load64(xy),load64(xy+8),"");
                    }
                }
            }
        }
        rchk=load64(rchk+24);
    }

    let errs=0;let warns=0;
    let iss=pc_first(issues);
    while iss {
        if m_eq(j_string(iss,"severity"),"error") {errs=errs+1;}else {warns=warns+1;}
        iss=load64(iss+24);
    }
    let status="passed";
    if errs>0 {status="errors";}else if warns>0 {status="warnings";}
    cg_j_text(out,"status",status);
    cg_j_text(out,"boardId",j_string(board,"id"));
    cg_j_text(out,"boardName",j_string(board,"name"));
    cg_j_int(out,"placementCount",cg_j_count(pls));
    cg_j_int(out,"trackCount",sc);
    cg_j_int(out,"viaCount",vc);
    cg_j_int(out,"holeCount",cg_j_count(hls));
    cg_j_int(out,"zoneCount",cg_j_count(zns));
    cg_j_int(out,"unroutedCount",unrouted_cnt);
    cg_j_int(out,"errorCount",errs);
    cg_j_int(out,"warningCount",warns);
    j_add(out,"issues",issues);
    return out;
}

fn puppy_pcb_check(project,board_wanted) {
    let elec=puppy_netlist_electrical(project);
    let board=0;
    if board_wanted && m_len(board_wanted) {board=puppy_pcb_find_board(elec,board_wanted);}
    else {board=puppy_pcb_active_board(project);}
    if !board {board=puppy_pcb_find_board(elec,"");}
    return puppy_pcb_analyze_board(project,board,0,0);
}

// --- Auto-Router (Clean 2-Layer Manhattan Channel Router) ---
fn puppy_pcb_add_seg_obj(tracks,tid_prefix,net_id,layer,x0_um,y0_um,x1_um,y1_um,w_um) {
    if x0_um==x1_um && y0_um==y1_um {return 0;}
    let tr=j_object();
    cg_j_text(tr,"id",puppy_netlist_next_id(tracks,tid_prefix));
    cg_j_text(tr,"net_id",net_id);
    cg_j_text(tr,"layer",layer);
    j_add(tr,"start",puppy_pcb_make_xy_json(x0_um,y0_um));
    j_add(tr,"end",puppy_pcb_make_xy_json(x1_um,y1_um));
    j_add(tr,"width",puppy_pcb_um_to_json(w_um));
    j_add(tracks,0,tr);
    return 1;
}

fn puppy_pcb_add_via_obj(vias,net_id,x_um,y_um,diam_um,drill_um) {
    // Skip duplicate via at exact same position & net
    let xy=m_take(16);
    let v=pc_first(vias);
    while v {
        if m_eq(j_string(v,"net_id"),net_id) && puppy_pcb_xy_um(j_get(v,"at"),xy) {
            let dx=x_um-load64(xy);let dy=y_um-load64(xy+8);
            if dx*dx+dy*dy<10000 {return 0;}
        }
        v=load64(v+24);
    }
    let vo=j_object();
    cg_j_text(vo,"id",puppy_netlist_next_id(vias,"via-"));
    cg_j_text(vo,"net_id",net_id);
    j_add(vo,"at",puppy_pcb_make_xy_json(x_um,y_um));
    j_add(vo,"diameter",puppy_pcb_um_to_json(diam_um));
    j_add(vo,"drill",puppy_pcb_um_to_json(drill_um));
    j_add(vias,0,vo);
    return 1;
}

fn puppy_pcb_pt_free_of_holes(holes,x_um,y_um,req_margin) {
    let hc=cg_count(holes);let i=0;
    while i<hc {
        let dr=cg_at(holes,i);
        let dx=x_um-load64(dr);let dy=y_um-load64(dr+8);
        let md=load64(dr+16)+req_margin;
        if dx*dx+dy*dy<md*md {return 0;}
        i=i+1;
    }
    return 1;
}

fn puppy_pcb_seg_free_of_holes(holes,x0,y0,x1,y1,req_margin) {
    let hc=cg_count(holes);let i=0;
    while i<hc {
        let dr=cg_at(holes,i);
        let md=load64(dr+16)+req_margin;
        if puppy_pcb_seg_pt_dist2(load64(dr),load64(dr+8),x0,y0,x1,y1)<md*md {return 0;}
        i=i+1;
    }
    return 1;
}

fn puppy_pcb_rt_req_clr(elec,board_clr,na,nb) {
    let ca=puppy_pcb_net_clearance_um(elec,board_clr,na);
    let cb=puppy_pcb_net_clearance_um(elec,board_clr,nb);
    if cb>ca {return cb;}
    return ca;
}

fn puppy_pcb_rt_rect_seg_dist2(px,py,hw,hh,x0,y0,x1,y1) {
    let sx0=x0;let sx1=x1;if sx1<sx0 {sx0=x1;sx1=x0;}
    let sy0=y0;let sy1=y1;if sy1<sy0 {sy0=y1;sy1=y0;}
    let dx=0;
    if sx1<px-hw {dx=(px-hw)-sx1;}
    else if sx0>px+hw {dx=sx0-(px+hw);}
    let dy=0;
    if sy1<py-hh {dy=(py-hh)-sy1;}
    else if sy0>py+hh {dy=sy0-(py+hh);}
    return dx*dx+dy*dy;
}

// Segment record in router (56 bytes): [ax, ay, bx, by, w_um, lmask, nid]
// Via record in router (32 bytes):     [vx, vy, r_um, nid]
fn puppy_pcb_rt_seg_clear(elec,board_clr,bw,bh,pads,holes,segs,rvias,nid,lmask,x0,y0,x1,y1,trk_w) {
    let htw=trk_w/2;
    let margin=board_clr+htw+200;
    if x0<margin || x0>bw-margin || x1<margin || x1>bw-margin {return 0;}
    if y0<margin || y0>bh-margin || y1<margin || y1>bh-margin {return 0;}
    if !puppy_pcb_seg_free_of_holes(holes,x0,y0,x1,y1,htw+350) {return 0;}

    let pc=cg_count(pads);let i=0;
    while i<pc {
        let wp=cg_at(pads,i);
        if (load64(wp+40)&lmask) && !m_eq(load64(wp+56),nid) {
            let req=puppy_pcb_rt_req_clr(elec,board_clr,nid,load64(wp+56));
            let md=htw+req+120;
            if puppy_pcb_rt_rect_seg_dist2(load64(wp),load64(wp+8),load64(wp+16)/2,load64(wp+24)/2,x0,y0,x1,y1)<md*md {return 0;}
        }
        i=i+1;
    }

    let sc=cg_count(segs);let si=0;
    while si<sc {
        let sg=cg_at(segs,si);
        if (load64(sg+40)&lmask) && !m_eq(load64(sg+48),nid) {
            let req=puppy_pcb_rt_req_clr(elec,board_clr,nid,load64(sg+48));
            let md=(trk_w+load64(sg+32))/2+req+100;
            if puppy_pcb_seg_seg_dist2(x0,y0,x1,y1,load64(sg),load64(sg+8),load64(sg+16),load64(sg+24))<md*md {
                return 0;
            }
        }
        si=si+1;
    }

    let vc=cg_count(rvias);let vi=0;
    while vi<vc {
        let vr=cg_at(rvias,vi);
        if !m_eq(load64(vr+24),nid) {
            let req=puppy_pcb_rt_req_clr(elec,board_clr,nid,load64(vr+24));
            let md=htw+load64(vr+16)+req+100;
            if puppy_pcb_seg_pt_dist2(load64(vr),load64(vr+8),x0,y0,x1,y1)<md*md {return 0;}
        }
        vi=vi+1;
    }
    return 1;
}

fn puppy_pcb_rt_via_clear(elec,board_clr,bw,bh,pads,holes,segs,rvias,nid,vx,vy,via_d,avoid_own_smd) {
    let vr=via_d/2;
    let margin=board_clr+vr+150;
    if vx<margin || vx>bw-margin || vy<margin || vy>bh-margin {return 0;}
    if !puppy_pcb_pt_free_of_holes(holes,vx,vy,vr+350) {return 0;}

    let pc=cg_count(pads);let i=0;
    while i<pc {
        let wp=cg_at(pads,i);
        let pn=load64(wp+56);
        let hw=load64(wp+16)/2;let hh=load64(wp+24)/2;
        if !m_eq(pn,nid) {
            let req=puppy_pcb_rt_req_clr(elec,board_clr,nid,pn);
            let md=vr+req+120;
            if puppy_pcb_rt_rect_seg_dist2(load64(wp),load64(wp+8),hw,hh,vx,vy,vx,vy)<md*md {return 0;}
        }else if avoid_own_smd {
            let md=vr+150;
            if puppy_pcb_rt_rect_seg_dist2(load64(wp),load64(wp+8),hw,hh,vx,vy,vx,vy)<md*md {return 0;}
        }
        i=i+1;
    }

    let sc=cg_count(segs);let si=0;
    while si<sc {
        let sg=cg_at(segs,si);
        if !m_eq(load64(sg+48),nid) {
            let req=puppy_pcb_rt_req_clr(elec,board_clr,nid,load64(sg+48));
            let md=vr+load64(sg+32)/2+req+100;
            if puppy_pcb_seg_pt_dist2(vx,vy,load64(sg),load64(sg+8),load64(sg+16),load64(sg+24))<md*md {
                return 0;
            }
        }
        si=si+1;
    }

    let vc=cg_count(rvias);let vi=0;
    while vi<vc {
        let vo=cg_at(rvias,vi);
        if !m_eq(load64(vo+24),nid) {
            let req=puppy_pcb_rt_req_clr(elec,board_clr,nid,load64(vo+24));
            let md=vr+load64(vo+16)+req+100;
            let dx=vx-load64(vo);let dy=vy-load64(vo+8);
            if dx*dx+dy*dy<md*md {return 0;}
        }
        vi=vi+1;
    }
    return 1;
}

fn puppy_pcb_rt_push_seg(tracks,rsegs,nid,layer,lmask,x0,y0,x1,y1,w_um) {
    if x0==x1 && y0==y1 {return 0;}
    puppy_pcb_add_seg_obj(tracks,"trk-",nid,layer,x0,y0,x1,y1,w_um);
    let sg=m_take(56);
    store64(sg,x0);store64(sg+8,y0);store64(sg+16,x1);store64(sg+24,y1);
    store64(sg+32,w_um);store64(sg+40,lmask);store64(sg+48,nid);
    cg_push(rsegs,sg);
    return 1;
}

fn puppy_pcb_rt_push_via(vias,rvias,nid,vx,vy,diam_um,drill_um) {
    let added=puppy_pcb_add_via_obj(vias,nid,vx,vy,diam_um,drill_um);
    if added {
        let vr=m_take(32);
        store64(vr,vx);store64(vr+8,vy);store64(vr+16,diam_um/2);store64(vr+24,nid);
        cg_push(rvias,vr);
    }
    return added;
}

fn puppy_pcb_rt_bcu_zone_for_net(board,nid) {
    let zn=pc_first(j_get(board,"zones"));
    while zn {
        if m_eq(j_string(zn,"net_id"),nid) && m_eq(j_string(zn,"layer"),"B.Cu") {return zn;}
        zn=load64(zn+24);
    }
    return 0;
}

// Authoring Ops (below); auto-routing implementation lives in src/pcb-autorouter.flex.

// --- Authoring Ops (Generate, Outline, Place, Track, Via, Hole, Zone) ---
fn puppy_pcb_generate(doc,board_id,board_name,w_um,h_um,thickness_um,clearance_um,auto_route_flag,out_id_ptr) {
    let elec=puppy_netlist_ensure(doc);
    let bs=puppy_pcb_ensure_boards(doc);
    let comps=puppy_netlist_arr(elec,"components");
    let cc=cg_j_count(comps);

    if w_um<=0 {
        w_um=60000;
        let need_w=20000+cc*11500;
        if need_w>w_um {w_um=need_w;}
        if w_um>220000 {w_um=220000;}
    }
    if h_um<=0 {
        h_um=40000;
        if cc>6 {h_um=52000;}
    }
    if thickness_um<=0 {thickness_um=1600;}
    if clearance_um<=0 {clearance_um=250;}

    let target=0;
    if board_id && m_len(board_id) {target=puppy_pcb_find_board(elec,board_id);}
    if !target && !m_len(board_id) {target=pc_first(bs);}
    if !target {
        target=j_object();
        let nid=board_id;
        if !nid || !m_len(nid) {nid=puppy_netlist_next_id(bs,"board-");}
        let nm=board_name;
        if !nm || !m_len(nm) {nm="Main PCB";}
        cg_j_text(target,"id",nid);
        cg_j_text(target,"name",nm);
        j_add(bs,0,target);
    }else if board_name && m_len(board_name) {
        cg_j_text(target,"name",board_name);
    }

    cg_j_set(target,"size",puppy_pcb_make_xy_json(w_um,h_um));
    cg_j_set(target,"thickness",puppy_pcb_um_to_json(thickness_um));
    cg_j_set(target,"clearance",puppy_pcb_um_to_json(clearance_um));
    cg_j_set(target,"outline",puppy_pcb_rect_outline_json(w_um,h_um,0));

    // Four corner M3 mounting holes (3.2 mm diameter, inset 4 mm)
    let holes=j_array();
    let hx0=4000;let hy0=4000;let hx1=w_um-4000;let hy1=h_um-4000;
    if hx1>hx0+4000 && hy1>hy0+4000 {
        let hi=0;
        while hi<4 {
            let h=j_object();
            let x=hx0;let y=hy0;
            if hi==1 {x=hx1;y=hy0;}else if hi==2 {x=hx1;y=hy1;}else if hi==3 {x=hx0;y=hy1;}
            cg_j_text(h,"id",m_cat("mount-",m_int(hi+1)));
            j_add(h,"at",puppy_pcb_make_xy_json(x,y));
            j_add(h,"diameter",puppy_pcb_um_to_json(3200));
            j_add(holes,0,h);
            hi=hi+1;
        }
    }
    cg_j_set(target,"holes",holes);

    // Place components cleanly in rows across component zone
    let pls=j_array();
    let cols=cc;
    if cc>5 {
        cols=(w_um-18000)/14000;if cols<2 {cols=2;}
        if cols>cc {cols=cc;}
    }
    if cols<1 {cols=1;}
    let rows=(cc+cols-1)/cols;if rows<1 {rows=1;}
    let margin_x=11000;
    let span_x=w_um-margin_x*2;if span_x<10000 {span_x=10000;}
    let step_x=12000;
    if cols>1 {step_x=span_x/(cols-1);if step_x<10000 {step_x=10000;}}
    let base_y=h_um-13000;if base_y<20000 {base_y=(h_um*55)/100;}
    let step_y=11500;
    if rows>1 {
        let avail_h=base_y-14000;
        if avail_h>6000 {step_y=avail_h/(rows-1);}
    }

    let c=pc_first(comps);let idx=0;
    while c {
        let col=idx%cols;let row=idx/cols;
        let px=puppy_pcb_snap_um(margin_x+col*step_x+(row%2)*3500);
        let py=puppy_pcb_snap_um(base_y-row*step_y);
        if px>w_um-9000 {px=w_um-9000;}
        if py<17500 {py=17500;}
        let pl=j_object();
        cg_j_text(pl,"component_id",j_string(c,"id"));
        cg_j_text(pl,"footprint",puppy_pcb_infer_footprint(c,""));
        j_add(pl,"at",puppy_pcb_make_xy_json(px,py));
        cg_j_int(pl,"rotation",0);
        cg_j_text(pl,"side","front");
        let ppins=j_array();
        let pin=pc_first(j_get(c,"pins"));
        while pin {j_add(ppins,0,j_text(j_string(pin,"id")));pin=load64(pin+24);}
        j_add(pl,"pad_pins",ppins);
        j_add(pls,0,pl);
        c=load64(c+24);idx=idx+1;
    }
    cg_j_set(target,"placements",pls);
    if !j_get(target,"tracks") || j_kind(j_get(target,"tracks"))!=3 {cg_j_set(target,"tracks",j_array());}
    if !j_get(target,"vias") || j_kind(j_get(target,"vias"))!=3 {cg_j_set(target,"vias",j_array());}
    if !j_get(target,"zones") || j_kind(j_get(target,"zones"))!=3 {cg_j_set(target,"zones",j_array());}
    if !j_get(target,"texts") || j_kind(j_get(target,"texts"))!=3 {cg_j_set(target,"texts",j_array());}

    if auto_route_flag {
        puppy_pcb_auto_route(doc,j_string(target,"id"));
    }
    if out_id_ptr {store64(out_id_ptr,j_string(target,"id"));}
    return 1;
}

fn puppy_pcb_ensure_editable_board(doc,board_w) {
    let bs=puppy_pcb_ensure_boards(doc);
    let elec=puppy_netlist_electrical(doc);
    let b=puppy_pcb_find_board(elec,board_w);
    if !b {
        if !pc_first(bs) {
            let dname="Main PCB";
            let ename=j_string(elec,"name");
            if m_len(ename) && !m_eq(ename,"Electrical") {dname=ename;}
            if !puppy_pcb_generate(doc,"board-1",dname,0,0,0,0,0,0) {return 0;}
            b=pc_first(bs);
        }else if board_w && m_len(board_w) {
            cg_fail(m_cat("PCB board not found: ",board_w));return 0;
        }else {
            b=pc_first(bs);
        }
    }
    return b;
}

fn puppy_pcb_set_outline(doc,board_w,w_um,h_um,thickness_um,clearance_um,holes_json) {
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let wh=m_take(16);puppy_pcb_board_size_um(b,wh);
    if w_um<=0 {w_um=load64(wh);}
    if h_um<=0 {h_um=load64(wh+8);}
    cg_j_set(b,"size",puppy_pcb_make_xy_json(w_um,h_um));
    cg_j_set(b,"outline",puppy_pcb_rect_outline_json(w_um,h_um,0));
    if thickness_um>0 {cg_j_set(b,"thickness",puppy_pcb_um_to_json(thickness_um));}
    if clearance_um>0 {cg_j_set(b,"clearance",puppy_pcb_um_to_json(clearance_um));}
    if holes_json && j_kind(holes_json)==3 {
        cg_j_set(b,"holes",j_parse(j_encode(holes_json)));
    }
    return 1;
}

fn puppy_pcb_place_footprint(doc,board_w,comp_w,x_um,y_um,rot,has_rot,side,fp_name) {
    let elec=puppy_netlist_electrical(doc);
    let comp=puppy_netlist_find_component(elec,comp_w);
    if !comp {cg_fail(m_cat("Component not found: ",comp_w));return 0;}
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let pls=j_get(b,"placements");
    if !pls || j_kind(pls)!=3 {pls=j_array();cg_j_set(b,"placements",pls);}
    let cid=j_string(comp,"id");
    let pl=0;let p=pc_first(pls);
    while p && !pl {if m_eq(j_string(p,"component_id"),cid) {pl=p;}p=load64(p+24);}
    if !pl {
        pl=j_object();
        cg_j_text(pl,"component_id",cid);
        let ppins=j_array();
        let pin=pc_first(j_get(comp,"pins"));
        while pin {j_add(ppins,0,j_text(j_string(pin,"id")));pin=load64(pin+24);}
        j_add(pl,"pad_pins",ppins);
        j_add(pls,0,pl);
    }
    cg_j_set(pl,"at",puppy_pcb_make_xy_json(x_um,y_um));
    if has_rot {cg_j_int(pl,"rotation",puppy_pcb_norm_rot(rot));}
    else if !j_get(pl,"rotation") {cg_j_int(pl,"rotation",0);}
    if side && m_len(side) {
        if m_eq(side,"back") {cg_j_text(pl,"side","back");}
        else {cg_j_text(pl,"side","front");}
    }else if !j_get(pl,"side") {cg_j_text(pl,"side","front");}
    if fp_name && m_len(fp_name) {cg_j_text(pl,"footprint",fp_name);}
    else if !j_get(pl,"footprint") {cg_j_text(pl,"footprint",puppy_pcb_infer_footprint(comp,""));}
    return 1;
}

fn puppy_pcb_add_track(doc,board_w,net_w,layer,x0_um,y0_um,x1_um,y1_um,w_um,out_id_ptr) {
    let elec=puppy_netlist_electrical(doc);
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let net_id=net_w;
    if net_w && m_len(net_w) {
        let net=puppy_netlist_find_net(elec,net_w);
        if !net {cg_fail(m_cat("Net not found: ",net_w));return 0;}
        net_id=j_string(net,"id");
    }else {net_id="";}
    if !layer || !m_len(layer) {layer="F.Cu";}
    if !m_eq(layer,"F.Cu") && !m_eq(layer,"B.Cu") && !m_eq(layer,"In1.Cu") && !m_eq(layer,"In2.Cu") {
        cg_fail("Track layer must be F.Cu, B.Cu, In1.Cu, or In2.Cu");return 0;
    }
    if w_um<=0 {w_um=puppy_pcb_net_min_width_um(elec,net_id);if w_um<300 {w_um=300;}}
    let trs=j_get(b,"tracks");
    if !trs || j_kind(trs)!=3 {trs=j_array();cg_j_set(b,"tracks",trs);}
    let tid=puppy_netlist_next_id(trs,"trk-");
    let tr=j_object();
    cg_j_text(tr,"id",tid);
    cg_j_text(tr,"net_id",net_id);
    cg_j_text(tr,"layer",layer);
    j_add(tr,"start",puppy_pcb_make_xy_json(x0_um,y0_um));
    j_add(tr,"end",puppy_pcb_make_xy_json(x1_um,y1_um));
    j_add(tr,"width",puppy_pcb_um_to_json(w_um));
    j_add(trs,0,tr);
    if out_id_ptr {store64(out_id_ptr,tid);}
    return 1;
}

fn puppy_pcb_remove_track(doc,board_w,track_id) {
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let trs=j_get(b,"tracks");
    let target=0;let t=pc_first(trs);
    while t && !target {if m_eq(j_string(t,"id"),track_id) {target=t;}t=load64(t+24);}
    if !target {cg_fail(m_cat("Track not found: ",track_id));return 0;}
    cg_j_set(b,"tracks",puppy_netlist_clone_without(trs,target));
    return 1;
}

fn puppy_pcb_add_via(doc,board_w,net_w,x_um,y_um,diam_um,drill_um,out_id_ptr) {
    let elec=puppy_netlist_electrical(doc);
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let net_id="";
    if net_w && m_len(net_w) {
        let net=puppy_netlist_find_net(elec,net_w);
        if !net {cg_fail(m_cat("Net not found: ",net_w));return 0;}
        net_id=j_string(net,"id");
    }
    if diam_um<=0 {diam_um=1000;}
    if drill_um<=0 {drill_um=500;}
    let vis=j_get(b,"vias");
    if !vis || j_kind(vis)!=3 {vis=j_array();cg_j_set(b,"vias",vis);}
    let vid=puppy_netlist_next_id(vis,"via-");
    let vo=j_object();
    cg_j_text(vo,"id",vid);
    cg_j_text(vo,"net_id",net_id);
    j_add(vo,"at",puppy_pcb_make_xy_json(x_um,y_um));
    j_add(vo,"diameter",puppy_pcb_um_to_json(diam_um));
    j_add(vo,"drill",puppy_pcb_um_to_json(drill_um));
    j_add(vis,0,vo);
    if out_id_ptr {store64(out_id_ptr,vid);}
    return 1;
}

fn puppy_pcb_add_hole(doc,board_w,x_um,y_um,diam_um,out_id_ptr) {
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    if diam_um<=0 {diam_um=3200;}
    let hls=j_get(b,"holes");
    if !hls || j_kind(hls)!=3 {hls=j_array();cg_j_set(b,"holes",hls);}
    let hid=puppy_netlist_next_id(hls,"mount-");
    let h=j_object();
    cg_j_text(h,"id",hid);
    j_add(h,"at",puppy_pcb_make_xy_json(x_um,y_um));
    j_add(h,"diameter",puppy_pcb_um_to_json(diam_um));
    j_add(hls,0,h);
    if out_id_ptr {store64(out_id_ptr,hid);}
    return 1;
}

fn puppy_pcb_add_zone(doc,board_w,net_w,layer,outline_json,out_id_ptr) {
    let elec=puppy_netlist_electrical(doc);
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let net=puppy_netlist_find_net(elec,net_w);
    if !net {cg_fail(m_cat("Net not found for copper zone: ",net_w));return 0;}
    if !layer || !m_len(layer) {layer="B.Cu";}
    if !m_eq(layer,"F.Cu") && !m_eq(layer,"B.Cu") && !m_eq(layer,"In1.Cu") && !m_eq(layer,"In2.Cu") {
        cg_fail("Zone layer must be F.Cu, B.Cu, In1.Cu, or In2.Cu");return 0;
    }
    let zns=j_get(b,"zones");
    if !zns || j_kind(zns)!=3 {zns=j_array();cg_j_set(b,"zones",zns);}
    let zid=puppy_netlist_next_id(zns,"zone-");
    let zo=j_object();
    cg_j_text(zo,"id",zid);
    cg_j_text(zo,"net_id",j_string(net,"id"));
    cg_j_text(zo,"layer",layer);
    if outline_json && j_kind(outline_json)==3 && cg_j_count(outline_json)>=3 {
        j_add(zo,"outline",j_parse(j_encode(outline_json)));
    }else {
        let wh=m_take(16);puppy_pcb_board_size_um(b,wh);
        j_add(zo,"outline",puppy_pcb_rect_outline_json(load64(wh),load64(wh+8),1500));
    }
    j_add(zns,0,zo);
    if out_id_ptr {store64(out_id_ptr,zid);}
    return 1;
}

fn puppy_pcb_norm_silk_layer(layer) {
    if !layer || !m_len(layer) {return "F.SilkS";}
    if m_eq(layer,"F.SilkS") || m_eq(layer,"F.Silk") || m_eq(layer,"front") {return "F.SilkS";}
    if m_eq(layer,"B.SilkS") || m_eq(layer,"B.Silk") || m_eq(layer,"back") {return "B.SilkS";}
    return 0;
}

fn puppy_pcb_norm_silk_align(align_s) {
    if !align_s || !m_len(align_s) {return "center";}
    if m_eq(align_s,"left") || m_eq(align_s,"right") || m_eq(align_s,"center") {return align_s;}
    return "center";
}

fn puppy_pcb_add_text(doc,board_w,text_s,layer,x_um,y_um,size_um,thick_um,rot_deg,align_s,out_id_ptr) {
    if !text_s || !m_len(text_s) {cg_fail("add_pcb_text requires non-empty text");return 0;}
    let norm_lay=puppy_pcb_norm_silk_layer(layer);
    if !norm_lay {cg_fail("Silkscreen layer must be F.SilkS or B.SilkS");return 0;}
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    if size_um<=0 {size_um=1200;}
    if size_um<500 {size_um=500;}
    if size_um>12000 {size_um=12000;}
    if thick_um<=0 {
        thick_um=(size_um*16)/100;
        if thick_um<120 {thick_um=120;}
    }
    if thick_um<100 {thick_um=100;}
    if thick_um>1500 {thick_um=1500;}
    let rot=((rot_deg%360)+360)%360;
    let al=puppy_pcb_norm_silk_align(align_s);
    let txts=j_get(b,"texts");
    if !txts || j_kind(txts)!=3 {txts=j_array();cg_j_set(b,"texts",txts);}
    let tid=puppy_netlist_next_id(txts,"txt-");
    let obj=j_object();
    cg_j_text(obj,"id",tid);
    cg_j_text(obj,"text",text_s);
    cg_j_text(obj,"layer",norm_lay);
    j_add(obj,"at",puppy_pcb_make_xy_json(x_um,y_um));
    j_add(obj,"size",puppy_pcb_um_to_json(size_um));
    j_add(obj,"thickness",puppy_pcb_um_to_json(thick_um));
    cg_j_int(obj,"rotation",rot);
    cg_j_text(obj,"align",al);
    j_add(txts,0,obj);
    if out_id_ptr {store64(out_id_ptr,tid);}
    return 1;
}

fn puppy_pcb_update_text(doc,board_w,text_id,op) {
    if !text_id || !m_len(text_id) {cg_fail("update_pcb_text requires id");return 0;}
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let txts=j_get(b,"texts");
    let target=0;let t=pc_first(txts);
    while t && !target {if m_eq(j_string(t,"id"),text_id) {target=t;}t=load64(t+24);}
    if !target {cg_fail(m_cat("PCB text not found: ",text_id));return 0;}
    let nt=j_string(op,"text");
    if m_len(nt) {cg_j_text(target,"text",nt);}
    let nl=j_string(op,"layer");
    if m_len(nl) {
        let norm_l=puppy_pcb_norm_silk_layer(nl);
        if !norm_l {cg_fail("Silkscreen layer must be F.SilkS or B.SilkS");return 0;}
        cg_j_text(target,"layer",norm_l);
    }
    let xy=m_take(16);
    if puppy_pcb_xy_um(j_get(op,"at"),xy) {
        cg_j_set(target,"at",puppy_pcb_make_xy_json(load64(xy),load64(xy+8)));
    }else if j_get(op,"x") || j_get(op,"y") {
        let cur_x=0;let cur_y=0;
        if puppy_pcb_xy_um(j_get(target,"at"),xy) {cur_x=load64(xy);cur_y=load64(xy+8);}
        if j_get(op,"x") {cur_x=puppy_pcb_mm_to_um(j_get(op,"x"),cur_x);}
        if j_get(op,"y") {cur_y=puppy_pcb_mm_to_um(j_get(op,"y"),cur_y);}
        cg_j_set(target,"at",puppy_pcb_make_xy_json(cur_x,cur_y));
    }
    if j_get(op,"size") {
        let sz=puppy_pcb_mm_to_um(j_get(op,"size"),1200);
        if sz<500 {sz=500;}if sz>12000 {sz=12000;}
        cg_j_set(target,"size",puppy_pcb_um_to_json(sz));
    }
    if j_get(op,"thickness") {
        let th=puppy_pcb_mm_to_um(j_get(op,"thickness"),180);
        if th<100 {th=100;}if th>1500 {th=1500;}
        cg_j_set(target,"thickness",puppy_pcb_um_to_json(th));
    }
    if j_get(op,"rotation") {
        let rot=j_integer(op,"rotation");
        cg_j_int(target,"rotation",((rot%360)+360)%360);
    }
    let na=j_string(op,"align");
    if m_len(na) {cg_j_text(target,"align",puppy_pcb_norm_silk_align(na));}
    return 1;
}

fn puppy_pcb_remove_text(doc,board_w,text_id) {
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let txts=j_get(b,"texts");
    let target=0;let t=pc_first(txts);
    while t && !target {if m_eq(j_string(t,"id"),text_id) {target=t;}t=load64(t+24);}
    if !target {cg_fail(m_cat("PCB text not found: ",text_id));return 0;}
    cg_j_set(b,"texts",puppy_netlist_clone_without(txts,target));
    return 1;
}

fn puppy_pcb_text_prompt_open(project,mode,wx_um,wy_um,tidx,init_text) {
    if puppy_number_text {puppy_number_close();}
    puppy_pcb_text_entry=mode;
    puppy_pcb_text_x_um=wx_um;
    puppy_pcb_text_y_um=wy_um;
    puppy_pcb_text_edit_idx=tidx;
    if !init_text {init_text="";}
    puppy_number_text=puppy_snapshot(init_text);
    puppy_number_anchor=0;puppy_number_cursor=m_len(init_text);
    puppy_number_scroll=0;puppy_number_drag=0;
    puppy_number_click_time=0;puppy_number_click_count=0;
    puppy_caret_reset();puppy_toolbar_dirty=1;
    gui_text_focus(load64(puppy_device),2);
    if mode==2 {return puppy_title(project,"Edit silkscreen text");}
    return puppy_title(project,"Enter silkscreen text");
}

fn puppy_pcb_text_prompt_apply(project,text) {
    if cad_project_is_studio(project) {puppy_number_close();return 0;}
    let trimmed=puppy_rename_trim(text);
    let mode=puppy_pcb_text_entry;
    let wx=puppy_pcb_text_x_um;
    let wy=puppy_pcb_text_y_um;
    let tidx=puppy_pcb_text_edit_idx;
    if !m_len(trimmed) {
        puppy_number_close();
        return puppy_title(project,"Silkscreen text cancelled");
    }
    let updated=j_parse(j_encode(project));
    let board=puppy_pcb_active_board(updated);
    if !board {puppy_number_close();return 0;}
    let bid=j_string(board,"id");
    if mode==2 {
        let tr=puppy_pcb_nth_row(j_get(board,"texts"),tidx);
        if tr {
            cg_j_text(tr,"text",trimmed);
            puppy_push(updated);
            puppy_number_close();
            return puppy_title(updated,m_cat("Updated text: ",trimmed));
        }
    }else {
        let lay="F.SilkS";if puppy_pcb_layer==1 {lay="B.SilkS";}
        puppy_pcb_add_text(updated,bid,trimmed,lay,wx,wy,1200,0,0,"center",0);
        let cnt=cg_j_count(j_get(board,"texts"));
        puppy_pcb_sel_text=cnt-1;
        puppy_push(updated);
        puppy_number_close();
        return puppy_title(updated,m_cat("Added silkscreen: ",trimmed));
    }
    puppy_number_close();
    return 1;
}

// --- KiCad 8 (.kicad_pcb) Exporter ---
fn puppy_pcb_kxy(buf,x_um,y_um) {
    m_text(buf,j_encode(puppy_pcb_um_to_json(x_um)));
    m_text(buf," ");
    m_text(buf,j_encode(puppy_pcb_um_to_json(-y_um)));
    return 1;
}

fn puppy_pcb_knum(buf,um) {
    m_text(buf,j_encode(puppy_pcb_um_to_json(um)));
    return 1;
}

// Optional bare-board stack, alternating copper and dielectric from the top.
fn puppy_pcb_kstackup(b,board) {
    let rows=j_get(board,"stackup");if !rows {return 1;}
    let count=3;if j_integer(board,"copperLayerCount")==4 {count=7;}
    if j_kind(rows)!=3 || cg_j_count(rows)!=count {
        return cg_fail("PCB stackup must include every copper and dielectric layer");
    }
    m_text(b," (stackup");
    let row=pc_first(rows);let i=0;
    while row {
        let thickness=j_get(row,"thickness");
        if (j_kind(thickness)!=1 && j_kind(thickness)!=6) || cg_number(thickness)<=0 {
            return cg_fail("PCB stackup thickness must be a positive number in mm");
        }
        let name="F.Cu";let kind="copper";
        if i%2==1 {
            name=m_cat("dielectric ",j_encode(j_number((i+1)/2)));
            kind=j_string(row,"type");
            if !m_eq(kind,"core") && !m_eq(kind,"prepreg") {
                return cg_fail("PCB dielectric type must be core or prepreg");
            }
        }else if i==count-1 {name="B.Cu";}
        else if i>0 {name=m_cat(m_cat("In",j_encode(j_number(i/2))),".Cu");}
        m_text(b," (layer ");m_text(b,j_encode(j_text(name)));
        m_text(b," (type ");m_text(b,j_encode(j_text(kind)));m_text(b,")");
        m_text(b," (thickness ");m_text(b,j_encode(thickness));m_text(b,")");
        if i%2==1 && m_len(j_string(row,"material")) {
            m_text(b," (material ");m_text(b,j_encode(j_get(row,"material")));m_text(b,")");
        }
        let er=j_get(row,"epsilonR");
        if i%2==1 && er {
            if (j_kind(er)!=1 && j_kind(er)!=6) || cg_number(er)<1000000 {
                return cg_fail("PCB relative permittivity must be at least one");
            }
            m_text(b," (epsilon_r ");m_text(b,j_encode(er));m_text(b,")");
        }
        m_text(b,")");row=load64(row+24);i=i+1;
    }
    let controlled=j_get(board,"impedanceControlled");
    if j_kind(controlled)==5 && j_value(controlled) {m_text(b," (dielectric_constraints yes)");}
    m_text(b,")");return 1;
}

fn puppy_pcb_export_kicad(project) {
    let elec=puppy_netlist_electrical(project);
    let board=puppy_pcb_active_board(project);
    if !board {board=puppy_pcb_find_board(elec,"");}
    if !board {cg_fail("Project has no PCB board to export");return 0;}

    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);
    let thick=puppy_pcb_mm_to_um(j_get(board,"thickness"),1600);
    let clr=puppy_pcb_mm_to_um(j_get(board,"clearance"),250);

    // Map net id -> integer KiCad net code
    let net_codes=j_object();
    let net_names=j_object();
    let b=m_buffer();
    m_text(b,"(kicad_pcb (version 20240108) (generator \"puppycad\")\n");
    m_text(b,"  (general (thickness ");puppy_pcb_knum(b,thick);m_text(b,"))\n");
    m_text(b,"  (paper \"A4\")\n");
    m_text(b,"  (layers (0 \"F.Cu\" signal)");
    if j_integer(board,"copperLayerCount")==4 {
        m_text(b," (1 \"In1.Cu\" signal) (2 \"In2.Cu\" signal)");
    }
    m_text(b," (31 \"B.Cu\" signal) (34 \"B.Paste\" user) (35 \"F.Paste\" user) (36 \"B.SilkS\" user) (37 \"F.SilkS\" user) (38 \"B.Mask\" user) (39 \"F.Mask\" user) (44 \"Edge.Cuts\" user) (46 \"B.CrtYd\" user) (47 \"F.CrtYd\" user) (48 \"B.Fab\" user) (49 \"F.Fab\" user))\n");
    m_text(b,"  (setup");if !puppy_pcb_kstackup(b,board) {return 0;}
    m_text(b," (pad_to_mask_clearance 0))\n");
    m_text(b,"  (net 0 \"\")\n");

    let nets=puppy_netlist_arr(elec,"nets");
    let ncode=1;let net=pc_first(nets);
    while net {
        let nid=j_string(net,"id");let nname=j_string(net,"name");
        if m_len(nid) {
            cg_j_int(net_codes,nid,ncode);
            cg_j_text(net_names,nid,nname);
            m_text(b,"  (net ");m_text(b,m_int(ncode));m_text(b," ");
            puppy_netlist_sexp_atom(b,nname);m_text(b,")\n");
            ncode=ncode+1;
        }
        net=load64(net+24);
    }

    // Board outline on Edge.Cuts
    let ol=j_get(board,"outline");
    if ol && j_kind(ol)==3 && cg_j_count(ol)>=3 {
        let pts=cg_array();let xy=m_take(16);
        let p=pc_first(ol);
        while p {
            if puppy_pcb_xy_um(p,xy) {
                let rec=m_take(16);store64(rec,load64(xy));store64(rec+8,load64(xy+8));
                cg_push(pts,rec);
            }
            p=load64(p+24);
        }
        let k=0;let pc=cg_count(pts);
        while k<pc {
            let a=cg_at(pts,k);let bpt=cg_at(pts,(k+1)%pc);
            m_text(b,"  (gr_line (start ");puppy_pcb_kxy(b,load64(a),load64(a+8));
            m_text(b,") (end ");puppy_pcb_kxy(b,load64(bpt),load64(bpt+8));
            m_text(b,") (stroke (width 0.05) (type default)) (fill none) (layer \"Edge.Cuts\"))\n");
            k=k+1;
        }
    }else {
        m_text(b,"  (gr_rect (start 0 0) (end ");puppy_pcb_kxy(b,bw,bh);
        m_text(b,") (stroke (width 0.05) (type default)) (fill none) (layer \"Edge.Cuts\"))\n");
    }

    // Mounting holes
    let xy=m_take(16);
    let hl=pc_first(j_get(board,"holes"));
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            let hd=puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000);
            m_text(b,"  (footprint \"MountingHole\" (layer \"F.Cu\") (at ");
            puppy_pcb_kxy(b,load64(xy),load64(xy+8));
            m_text(b,")\n    (pad \"\" np_thru_hole circle (at 0 0) (size ");
            puppy_pcb_knum(b,hd);m_text(b," ");puppy_pcb_knum(b,hd);
            m_text(b,") (drill ");puppy_pcb_knum(b,hd);m_text(b,") (layers \"*.Cu\" \"*.Mask\"))\n  )\n");
        }
        hl=load64(hl+24);
    }

    // Footprints & pads
    let pos=m_take(16);let body_box=m_take(32);
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            if !puppy_pcb_xy_um(j_get(pl,"at"),pos) {store64(pos,10000);store64(pos+8,10000);}
            let ox=load64(pos);let oy=load64(pos+8);
            let side_s=j_string(pl,"side");let prefix="F";if m_eq(side_s,"back") {prefix="B";}
            let fp_name=puppy_pcb_infer_footprint(comp,j_string(pl,"footprint"));
            m_text(b,"  (footprint ");puppy_netlist_sexp_atom(b,fp_name);
            m_text(b," (layer \"");m_text(b,prefix);m_text(b,".Cu\") (at ");
            puppy_pcb_kxy(b,ox,oy);m_text(b,")\n");

            let ref=j_string(comp,"reference");if !m_len(ref) {ref=j_string(comp,"id");}
            let val=j_string(comp,"value");if !m_len(val) {val=fp_name;}
            m_text(b,"    (fp_text reference ");puppy_netlist_sexp_atom(b,ref);
            m_text(b," (at 0 2.2) (layer \"");m_text(b,prefix);m_text(b,".SilkS\") (effects (font (size 1 1) (thickness 0.15))))\n");
            m_text(b,"    (fp_text value ");puppy_netlist_sexp_atom(b,val);
            m_text(b," (at 0 -2.2) (layer \"");m_text(b,prefix);m_text(b,".Fab\") (effects (font (size 1 1) (thickness 0.15))))\n");

            let wpads=cg_array();
            puppy_pcb_placement_world_pads(elec,pl,comp,0,wpads,body_box);
            let bx0=load64(body_box)-ox;let by0=load64(body_box+8)-oy;
            let bx1=load64(body_box+16)-ox;let by1=load64(body_box+24)-oy;
            m_text(b,"    (fp_rect (start ");puppy_pcb_kxy(b,bx0,by0);m_text(b,") (end ");
            puppy_pcb_kxy(b,bx1,by1);m_text(b,") (stroke (width 0.12) (type default)) (fill none) (layer \"");
            m_text(b,prefix);m_text(b,".SilkS\"))\n");

            let pi=0;let pc=cg_count(wpads);
            while pi<pc {
                let wp=cg_at(wpads,pi);
                let dx=load64(wp)-ox;let dy=load64(wp+8)-oy;
                let pw=load64(wp+16);let ph=load64(wp+24);let drill=load64(wp+32);
                let sh=load64(wp+48);
                let sh_s="rect";if sh==1 {sh_s="circle";}else if sh==2 {sh_s="oval";}
                m_text(b,"    (pad ");puppy_netlist_sexp_atom(b,load64(wp+64));
                if drill>0 {
                    m_text(b," thru_hole ");m_text(b,sh_s);
                    m_text(b," (at ");puppy_pcb_kxy(b,dx,dy);m_text(b,") (size ");
                    puppy_pcb_knum(b,pw);m_text(b," ");puppy_pcb_knum(b,ph);
                    m_text(b,") (drill ");puppy_pcb_knum(b,drill);m_text(b,") (layers \"*.Cu\" \"*.Mask\")");
                }else {
                    m_text(b," smd ");m_text(b,sh_s);
                    m_text(b," (at ");puppy_pcb_kxy(b,dx,dy);m_text(b,") (size ");
                    puppy_pcb_knum(b,pw);m_text(b," ");puppy_pcb_knum(b,ph);
                    m_text(b,") (layers \"");m_text(b,prefix);m_text(b,".Cu\" \"");m_text(b,prefix);m_text(b,".Paste\" \"");m_text(b,prefix);m_text(b,".Mask\")");
                }
                let nid=load64(wp+56);
                let nc=j_integer(net_codes,nid);
                if nc>0 {
                    m_text(b," (net ");m_text(b,m_int(nc));m_text(b," ");
                    puppy_netlist_sexp_atom(b,j_string(net_names,nid));m_text(b,")");
                }
                m_text(b,")\n");
                pi=pi+1;
            }
            let mdl=j_get(pl,"model3d");
            if !mdl || j_kind(mdl)!=4 {mdl=j_get(comp,"model3d");}
            if mdl && j_kind(mdl)==4 && m_len(j_string(mdl,"path")) {
                m_text(b,"    (model ");puppy_netlist_sexp_atom(b,j_string(mdl,"path"));
                m_text(b," (offset (xyz 0 0 0)) (scale (xyz 1 1 1)) (rotate (xyz 0 0 0)))\n");
            }
            m_text(b,"  )\n");
        }
        pl=load64(pl+24);
    }

    // Tracks
    let xy2=m_take(16);
    let tr=pc_first(j_get(board,"tracks"));
    while tr {
        if puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
            let tw=puppy_pcb_mm_to_um(j_get(tr,"width"),300);
            let lay=j_string(tr,"layer");if !m_len(lay) {lay="F.Cu";}
            let nc=j_integer(net_codes,j_string(tr,"net_id"));
            m_text(b,"  (segment (start ");puppy_pcb_kxy(b,load64(xy),load64(xy+8));
            m_text(b,") (end ");puppy_pcb_kxy(b,load64(xy2),load64(xy2+8));
            m_text(b,") (width ");puppy_pcb_knum(b,tw);m_text(b,") (layer ");
            puppy_netlist_sexp_atom(b,lay);m_text(b,") (net ");m_text(b,m_int(nc));m_text(b,"))\n");
        }
        tr=load64(tr+24);
    }

    // Vias
    let vi=pc_first(j_get(board,"vias"));
    while vi {
        if puppy_pcb_xy_um(j_get(vi,"at"),xy) {
            let vd=puppy_pcb_mm_to_um(j_get(vi,"diameter"),1000);
            let dr=puppy_pcb_mm_to_um(j_get(vi,"drill"),500);
            let nc=j_integer(net_codes,j_string(vi,"net_id"));
            m_text(b,"  (via (at ");puppy_pcb_kxy(b,load64(xy),load64(xy+8));
            m_text(b,") (size ");puppy_pcb_knum(b,vd);
            m_text(b,") (drill ");puppy_pcb_knum(b,dr);
            m_text(b,") (layers \"F.Cu\" \"B.Cu\") (net ");m_text(b,m_int(nc));m_text(b,"))\n");
        }
        vi=load64(vi+24);
    }

    // Copper zones
    let zn=pc_first(j_get(board,"zones"));
    while zn {
        let nid=j_string(zn,"net_id");
        let nc=j_integer(net_codes,nid);
        let lay=j_string(zn,"layer");if !m_len(lay) {lay="B.Cu";}
        let zname=j_string(net_names,nid);
        m_text(b,"  (zone (net ");m_text(b,m_int(nc));m_text(b,") (net_name ");
        puppy_netlist_sexp_atom(b,zname);m_text(b,") (layer ");
        puppy_netlist_sexp_atom(b,lay);m_text(b,") (name ");
        puppy_netlist_sexp_atom(b,j_string(zn,"id"));
        m_text(b,") (hatch edge 0.5)");
        let priority=j_integer(zn,"priority");
        if priority>0 {m_text(b," (priority ");m_text(b,m_int(priority));m_text(b,")");}
        m_text(b,"\n    (connect_pads yes (clearance ");puppy_pcb_knum(b,clr);
        m_text(b,"))\n    (min_thickness 0.25) (filled_areas_thickness no)\n    (polygon (pts");
        let pt=pc_first(j_get(zn,"outline"));
        while pt {
            if puppy_pcb_xy_um(pt,xy) {
                m_text(b," (xy ");puppy_pcb_kxy(b,load64(xy),load64(xy+8));m_text(b,")");
            }
            pt=load64(pt+24);
        }
        m_text(b,"))\n  )\n");
        zn=load64(zn+24);
    }

    // Board-level Silkscreen Texts (gr_text)
    let tx=pc_first(j_get(board,"texts"));
    while tx {
        let s=j_string(tx,"text");
        if m_len(s) && puppy_pcb_xy_um(j_get(tx,"at"),xy) {
            let lay=puppy_pcb_norm_silk_layer(j_string(tx,"layer"));
            if !lay {lay="F.SilkS";}
            let is_b=m_eq(lay,"B.SilkS");
            let sz=puppy_pcb_mm_to_um(j_get(tx,"size"),1200);
            let th=puppy_pcb_mm_to_um(j_get(tx,"thickness"),(sz*16)/100);
            let rot=((j_integer(tx,"rotation")%360)+360)%360;
            let al=puppy_pcb_norm_silk_align(j_string(tx,"align"));
            m_text(b,"  (gr_text ");puppy_netlist_sexp_atom(b,s);
            m_text(b," (at ");puppy_pcb_kxy(b,load64(xy),load64(xy+8));
            if rot!=0 {m_text(b," ");m_text(b,m_int(rot));}
            m_text(b,") (layer \"");m_text(b,lay);m_text(b,"\") (effects (font (size ");
            puppy_pcb_knum(b,sz);m_text(b," ");puppy_pcb_knum(b,sz);
            m_text(b,") (thickness ");puppy_pcb_knum(b,th);m_text(b,"))");
            if is_b || !m_eq(al,"center") {
                m_text(b," (justify");
                if !m_eq(al,"center") {m_text(b," ");m_text(b,al);}
                if is_b {m_text(b," mirror");}
                m_text(b,")");
            }
            m_text(b,"))\n");
        }
        tx=load64(tx+24);
    }

    m_text(b,")\n");
    let file=m_take(16);store64(file,m_data(b));store64(file+8,load64(b+8));
    return file;
}

// --- Opening & Screen Transform (CAD Y-up) ---
fn puppy_pcb_open_board(project,wanted) {
    if !project {return 0;}
    puppy_motion_open=0;puppy_motion_playing=0;puppy_motion_scrubbing=0;
    puppy_netlist_open=0;puppy_sch_open=0;puppy_bom_open=0;puppy_mrc_open=0;
    puppy_pcb_open=1;
    puppy_pcb_sel_clear();puppy_pcb_sel_track=-1;puppy_pcb_sel_text=-1;puppy_pcb_sel_net_clear();
    puppy_pcb_hover_track=-1;puppy_pcb_hover_text=-1;puppy_pcb_hover_net_clear();
    puppy_pcb_dragging=0;puppy_pcb_drag_dx_um=0;puppy_pcb_drag_dy_um=0;
    puppy_pcb_drag_collapse=0;puppy_pcb_drag_is_text=0;puppy_pcb_box_active=0;puppy_pcb_panning=0;
    puppy_pcb_clear_route();
    let elec=puppy_netlist_electrical(project);
    let bs=puppy_pcb_boards(elec);
    if bs && wanted && m_len(wanted) {
        let b=pc_first(bs);let i=0;let found=0;
        while b && !found {
            if m_eq(j_string(b,"id"),wanted) || m_eq(j_string(b,"name"),wanted) {
                puppy_pcb_board_idx=i;found=1;
            }
            i=i+1;b=load64(b+24);
        }
    }else {puppy_pcb_board_idx=0;}
    puppy_pcb_fit_pending=1;
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_pcb_open_or_generate(project) {
    if !puppy_pcb_available(project) {return 0;}
    let elec=puppy_netlist_electrical(project);
    let bs=puppy_pcb_boards(elec);
    if (!bs || !pc_first(bs)) && !cad_project_is_studio(project) {
        let updated=j_parse(j_encode(project));
        let dname="Main PCB";
        let ename=j_string(elec,"name");
        if m_len(ename) && !m_eq(ename,"Electrical") {dname=ename;}
        puppy_pcb_generate(updated,"board-1",dname,0,0,0,0,0,0);
        puppy_push(updated);
        puppy_pcb_open_board(updated,"");
        return puppy_title(updated,"Generated PCB from netlist");
    }
    puppy_pcb_open_board(project,"");
    return puppy_title(project,"PCB editor opened");
}

fn puppy_pcb_scale_px(um) {return (um*puppy_pcb_zoom)/100000;}
fn puppy_pcb_w2s_x(x_um) {return ((x_um-puppy_pcb_pan_x_um)*puppy_pcb_zoom)/100000;}
fn puppy_pcb_w2s_y(ph,y_um) {return (ph-26)-((y_um-puppy_pcb_pan_y_um)*puppy_pcb_zoom)/100000;}
fn puppy_pcb_s2w_x(lx) {return puppy_pcb_pan_x_um+(lx*100000)/puppy_pcb_zoom;}
fn puppy_pcb_s2w_y(ph,ly) {return puppy_pcb_pan_y_um+(((ph-26)-ly)*100000)/puppy_pcb_zoom;}

fn puppy_pcb_fit_dims(bw,bh,pw,ph) {
    if bw<10000 {bw=60000;}
    if bh<10000 {bh=40000;}
    let avail_w=pw-76;if avail_w<120 {avail_w=120;}
    let avail_h=ph-110;if avail_h<100 {avail_h=100;}
    let zx=(avail_w*100000)/bw;
    let zy=(avail_h*100000)/bh;
    let z=zx;if zy<z {z=zy;}
    z=puppy_limit(z,100,12000);
    puppy_pcb_zoom=z;
    let span_w=(pw*100000)/z;
    let span_h=((ph-67)*100000)/z;
    puppy_pcb_pan_x_um=(bw-span_w)/2;
    puppy_pcb_pan_y_um=(bh-span_h)/2;
    return 1;
}

fn puppy_pcb_fit_now(project,pw,ph) {
    let board=puppy_pcb_active_board(project);
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    return puppy_pcb_fit_dims(load64(wh),load64(wh+8),pw,ph);
}

fn puppy_pcb_focus_box_um(x0,y0,x1,y1) {
    if x1<x0 || y1<y0 {return 0;}
    let r=m_take(32);if !puppy_pcb_rect(r) {return 0;}
    let pw=load64(r+16);let ph=load64(r+24);
    let avail_w=pw-76;if avail_w<120 {avail_w=120;}
    let avail_h=ph-110;if avail_h<100 {avail_h=100;}
    let bw=x1-x0;let bh=y1-y0;
    let span_w=bw*3;if span_w<14000 {span_w=14000;}
    let span_h=bh*3;if span_h<11000 {span_h=11000;}
    let zx=(avail_w*100000)/span_w;
    let zy=(avail_h*100000)/span_h;
    let z=zx;if zy<z {z=zy;}
    z=puppy_limit(z,600,12000);
    puppy_pcb_zoom=z;
    puppy_pcb_fit_pending=0;
    let vis_w=(pw*100000)/z;
    let vis_h=((ph-67)*100000)/z;
    puppy_pcb_pan_x_um=(x0+x1)/2-vis_w/2;
    puppy_pcb_pan_y_um=(y0+y1)/2-vis_h/2;
    return 1;
}

fn puppy_pcb_focus_component(project,wanted) {
    if !project || !wanted || !m_len(wanted) {return 0;}
    let elec=puppy_netlist_electrical(project);
    let board=puppy_pcb_active_board(project);
    let comp=puppy_netlist_find_component(elec,wanted);
    if !elec || !board || !comp {return 0;}
    let cid=j_string(comp,"id");
    let pl=pc_first(j_get(board,"placements"));let idx=0;let found=0;
    let bbox=m_take(32);let wpads=cg_array();
    while pl && !found {
        if m_eq(j_string(pl,"component_id"),cid) {
            puppy_pcb_placement_world_pads_ex(elec,pl,comp,0,wpads,bbox,0);
            found=1;
        }else {idx=idx+1;pl=load64(pl+24);}
    }
    if !found {return 0;}
    puppy_pcb_sel_track=-1;
    puppy_pcb_sel_net_clear();
    puppy_pcb_sel_set_one(cid,idx);
    puppy_pcb3d_sel_set(1,cid);
    puppy_pcb_focus_box_um(load64(bbox),load64(bbox+8),load64(bbox+16),load64(bbox+24));
    return 1;
}

fn puppy_pcb_focus_net(project,wanted) {
    if !project || !wanted || !m_len(wanted) {return 0;}
    let elec=puppy_netlist_electrical(project);
    let board=puppy_pcb_active_board(project);
    let net=puppy_netlist_find_net(elec,wanted);
    if !elec || !board || !net {return 0;}
    let nid=j_string(net,"id");
    let inf=0x3fffffffffffffff;
    let x0=inf;let y0=inf;let x1=-inf;let y1=-inf;let any=0;
    let xy=m_take(16);let xy2=m_take(16);
    let tr=pc_first(j_get(board,"tracks"));
    while tr {
        if m_eq(j_string(tr,"net_id"),nid) && puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
            let ax=load64(xy);let ay=load64(xy+8);let bx=load64(xy2);let by=load64(xy2+8);
            if ax<x0 {x0=ax;}if ay<y0 {y0=ay;}if ax>x1 {x1=ax;}if ay>y1 {y1=ay;}
            if bx<x0 {x0=bx;}if by<y0 {y0=by;}if bx>x1 {x1=bx;}if by>y1 {y1=by;}
            any=1;
        }
        tr=load64(tr+24);
    }
    let vi=pc_first(j_get(board,"vias"));
    while vi {
        if m_eq(j_string(vi,"net_id"),nid) && puppy_pcb_xy_um(j_get(vi,"at"),xy) {
            let vx=load64(xy);let vy=load64(xy+8);
            if vx<x0 {x0=vx;}if vy<y0 {y0=vy;}if vx>x1 {x1=vx;}if vy>y1 {y1=vy;}
            any=1;
        }
        vi=load64(vi+24);
    }
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let wpads=cg_array();
            puppy_pcb_placement_world_pads_ex(elec,pl,comp,0,wpads,0,1);
            let k=0;let pk=cg_count(wpads);
            while k<pk {
                let wp=cg_at(wpads,k);
                if m_eq(load64(wp+56),nid) {
                    let wx=load64(wp);let wy=load64(wp+8);
                    if wx<x0 {x0=wx;}if wy<y0 {y0=wy;}if wx>x1 {x1=wx;}if wy>y1 {y1=wy;}
                    any=1;
                }
                k=k+1;
            }
        }
        pl=load64(pl+24);
    }
    if !any {return 0;}
    puppy_pcb_sel_clear();puppy_pcb_sel_track=-1;
    puppy_pcb_sel_net_set(nid);
    puppy_pcb3d_sel_set(2,nid);
    puppy_pcb_focus_box_um(x0,y0,x1,y1);
    return 1;
}

// --- 2D PCB Canvas Drawing Helpers ---
fn puppy_pcb_fill_circle(rgb,w,h,cx0,cy0,cx1,cy1,cx,cy,rad,r,g,b) {
    if rad<=1 {
        if cx>=cx0 && cx<cx1 && cy>=cy0 && cy<cy1 {
            let p=rgb+(cy*w+cx)*4;store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);
        }
        return 1;
    }
    let y0=cy-rad;if y0<cy0 {y0=cy0;}
    let y1=cy+rad;if y1>=cy1 {y1=cy1-1;}
    let rr=rad*rad;
    let py=y0;
    while py<=y1 {
        let dy=py-cy;
        let dx=puppy_pcb_isqrt(rr-dy*dy);
        let x0=cx-dx;if x0<cx0 {x0=cx0;}
        let x1=cx+dx;if x1>=cx1 {x1=cx1-1;}
        if x1>=x0 {
            let px32=(r&255)|((g&255)<<8)|((b&255)<<16)|(255<<24);
            let px64=px32|(px32<<32);
            let p=rgb+(py*w+x0)*4;
            let end=rgb+(py*w+x1+1)*4;
            let end8=end-7;
            while p<end8 {store64(p,px64);p=p+8;}
            if p<end {store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);}
        }
        py=py+1;
    }
    return 1;
}

fn puppy_pcb_fill_rect_clipped(rgb,w,h,cx0,cy0,cx1,cy1,x,y,rw,rh,r,g,b) {
    let lx=puppy_limit(x,cx0,cx1);let rx=puppy_limit(x+rw,cx0,cx1);
    let ty=puppy_limit(y,cy0,cy1);let by=puppy_limit(y+rh,cy0,cy1);
    if rx<=lx || by<=ty {return 0;}
    return puppy_ui_rect(rgb,w,h,lx,ty,rx-lx,by-ty,r,g,b);
}

fn puppy_pcb_draw_zone_tint(rgb,w,h,cx0,cy0,cx1,cy1,x0,y0,x1,y1,r,g,b) {
    let lx=puppy_limit(x0,cx0,cx1);let rx=puppy_limit(x1,cx0,cx1);
    let ty=puppy_limit(y0,cy0,cy1);let by=puppy_limit(y1,cy0,cy1);
    if rx<=lx || by<=ty {return 0;}
    // Staggered copper pour dot pattern so solder mask shows through quickly without modulo overhead
    let py=ty;let row=0;
    while py<by {
        let px=lx+(row&1)*2;
        while px<rx {
            let p=rgb+(py*w+px)*4;
            store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);
            px=px+4;
        }
        py=py+4;row=row+1;
    }
    // Crisp zone border
    puppy_pcb_fill_rect_clipped(rgb,w,h,cx0,cy0,cx1,cy1,lx,ty,rx-lx,1,r+20,g+20,b+20);
    puppy_pcb_fill_rect_clipped(rgb,w,h,cx0,cy0,cx1,cy1,lx,by-1,rx-lx,1,r+20,g+20,b+20);
    puppy_pcb_fill_rect_clipped(rgb,w,h,cx0,cy0,cx1,cy1,lx,ty,1,by-ty,r+20,g+20,b+20);
    puppy_pcb_fill_rect_clipped(rgb,w,h,cx0,cy0,cx1,cy1,rx-1,ty,1,by-ty,r+20,g+20,b+20);
    return 1;
}

fn puppy_pcb_draw_track_seg(rgb,w,h,cy0,cy1,x0,y0,x1,y1,th,r,g,b) {
    if th<2 {th=2;}
    let rad=th/2;
    if rad>=2 {
        puppy_pcb_fill_circle(rgb,w,h,0,cy0,w,cy1,x0,y0,rad,r,g,b);
        puppy_pcb_fill_circle(rgb,w,h,0,cy0,w,cy1,x1,y1,rad,r,g,b);
    }
    return puppy_sch_line(rgb,w,h,0,cy0,w,cy1,x0,y0,x1,y1,th,r,g,b);
}

fn puppy_pcb_draw_dashed_line(rgb,w,h,cy0,cy1,x0,y0,x1,y1,r,g,b) {
    let dx=x1-x0;let dy=y1-y0;
    let steps=cg_abs(dx);if cg_abs(dy)>steps {steps=cg_abs(dy);}
    if steps<=0 {return 0;}
    let i=0;
    while i<=steps {
        if (i%9)<5 {
            let px=x0+(dx*i)/steps;
            let py=y0+(dy*i)/steps;
            if px>=0 && px<w && py>=cy0 && py<cy1 {
                let p=rgb+(py*w+px)*4;
                store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);
            }
        }
        i=i+1;
    }
    return 1;
}

fn puppy_pcb_format_mm1(um) {
    let neg=um<0;let a=cg_abs(um);
    let tenths=(a+50)/100;
    let whole=tenths/10;let frac=tenths%10;
    let s=m_cat(m_int(whole),m_cat(".",m_int(frac)));
    if neg && tenths>0 {return m_cat("-",s);}
    return s;
}

fn puppy_pcb_active_layer_name() {
    if puppy_pcb_layer==1 {return "B.Cu";}
    if puppy_pcb_layer==2 {return "In1.Cu";}
    if puppy_pcb_layer==3 {return "In2.Cu";}
    return "F.Cu";
}
fn puppy_pcb_active_layer_tbit() {
    if puppy_pcb_layer==1 {return 2;}
    if puppy_pcb_layer==2 {return 4;}
    if puppy_pcb_layer==3 {return 8;}
    return 1;
}
fn puppy_pcb_active_layer_vmask() {
    if puppy_pcb_layer==1 {return 2;}
    if puppy_pcb_layer==2 {return 256;}
    if puppy_pcb_layer==3 {return 512;}
    return 1;
}
fn puppy_pcb_cycle_layer(project) {
    let board=puppy_pcb_active_board(project);
    let is4=0;
    if board && j_integer(board,"copperLayerCount")==4 {is4=1;}
    if is4 {
        if puppy_pcb_layer==0 {puppy_pcb_layer=2;}
        else if puppy_pcb_layer==2 {puppy_pcb_layer=3;}
        else if puppy_pcb_layer==3 {puppy_pcb_layer=1;}
        else {puppy_pcb_layer=0;}
    }else {
        if puppy_pcb_layer==0 {puppy_pcb_layer=1;}else {puppy_pcb_layer=0;}
    }
    let vm=puppy_pcb_active_layer_vmask();
    if !(puppy_pcb_layer_mask&vm) {puppy_pcb_layer_mask=puppy_pcb_layer_mask+vm;}
    return 1;
}

fn puppy_pcb_layers_bit(row_idx) {
    if row_idx==0 {return 1;}
    if row_idx==1 {return 256;}
    if row_idx==2 {return 512;}
    if row_idx==3 {return 2;}
    if row_idx==4 {return 4;}
    if row_idx==5 {return 64;}
    if row_idx==6 {return 8;}
    if row_idx==7 {return 16;}
    if row_idx==8 {return 32;}
    if row_idx==9 {return 128;}
    return 0;
}

fn puppy_pcb_layers_row_layer_id(row_idx) {
    if row_idx==0 {return 0;}
    if row_idx==1 {return 2;}
    if row_idx==2 {return 3;}
    if row_idx==3 {return 1;}
    return -1;
}

fn puppy_pcb_layers_rect(pw,ph,out) {
    let lw=236;let lh=296;
    let lx0=185;
    if lx0+lw+8>pw {lx0=pw-lw-8;}
    if lx0<8 {lx0=8;}
    let ly0=45;
    if ly0+lh+8>ph {ly0=ph-lh-8;}
    if ly0<45 {ly0=45;}
    store64(out,lx0);store64(out+8,ly0);store64(out+16,lw);store64(out+24,lh);
    return pw>=260 && ph>=310;
}

fn puppy_pcb_layers_hit(pw,ph,lx,ly) {
    if !puppy_pcb_layers_open {return 0;}
    let r=m_take(32);if !puppy_pcb_layers_rect(pw,ph,r) {return 0;}
    let ox=load64(r);let oy=load64(r+8);let lw=load64(r+16);let lh=load64(r+24);
    if lx<ox || lx>=ox+lw || ly<oy || ly>=oy+lh {return 0;}
    let rx=lx-ox;let ry=ly-oy;
    if ry>=4 && ry<26 {
        if rx>=110 && rx<140 {return 60;}
        if rx>=144 && rx<182 {return 61;}
        if rx>=186 && rx<224 {return 62;}
        return 69;
    }
    if ry>=30 && ry<30+10*26 {
        let row=(ry-30)/26;
        if row<=3 && rx>=176 && rx<228 {return 80+row;}
        return 70+row;
    }
    return 69;
}

fn puppy_pcb_layers_draw_pill(rgb,bw,bh,x,y,w,h,label,active,hov) {
    let br=42;let bg=58;let bb=62;
    if active {
        puppy_ui_rect(rgb,bw,bh,x,y,w,h,118,196,166);
        puppy_ui_rect(rgb,bw,bh,x+1,y+1,w-2,h-2,42,74,68);
    }else {
        if hov {br=58;bg=82;bb=86;}
        puppy_ui_rect(rgb,bw,bh,x,y,w,h,br,bg,bb);
    }
    let tw=puppy_toolbar_text_width(label);
    let tx=x+(w-tw)/2;if tx<x+2 {tx=x+2;}
    let tone=198;if active {tone=242;}
    puppy_ui_tinted_text(rgb,bw,bh,tx,y+h-5,label,x+w-2,puppy_toolbar_font,tone);
    return 1;
}

fn puppy_pcb_layers_draw_row(rgb,bw,bh,ox,ry,lw,row_idx,name,sr,sg,sb,hov) {
    let bit=puppy_pcb_layers_bit(row_idx);
    let vis=(puppy_pcb_layer_mask&bit)!=0;
    if hov==70+row_idx || hov==80+row_idx {puppy_ui_rect(rgb,bw,bh,ox+1,ry,lw-2,26,34,50,55);}
    else if row_idx%2==1 {puppy_ui_rect(rgb,bw,bh,ox+1,ry,lw-2,26,27,39,44);}
    puppy_ui_rect(rgb,bw,bh,ox+1,ry+25,lw-2,1,35,50,54);

    // Visibility swatch box
    if vis {
        puppy_ui_rect(rgb,bw,bh,ox+10,ry+7,12,12,sr,sg,sb);
    }else {
        puppy_ui_rect(rgb,bw,bh,ox+10,ry+7,12,12,56,74,78);
        puppy_ui_rect(rgb,bw,bh,ox+12,ry+9,8,8,24,35,39);
    }
    let ttone=116;if vis {ttone=226;}
    let text_r=ox+lw-8;if row_idx<=3 {text_r=ox+172;}
    puppy_ui_clipped_text(rgb,bw,bh,ox+28,ry+18,name,ox+28,text_r,puppy_toolbar_font,ttone);
    if row_idx<=3 {
        let is_act=(puppy_pcb_layer==puppy_pcb_layers_row_layer_id(row_idx));
        let plbl="Use";if is_act {plbl="Active";}
        puppy_pcb_layers_draw_pill(rgb,bw,bh,ox+176,ry+4,52,18,plbl,is_act,hov==80+row_idx);
    }
    return 1;
}

fn puppy_pcb_layers_draw(rgb,bw,bh,ox,oy,hov) {
    let lw=236;let lh=296;
    puppy_ui_rect(rgb,bw,bh,ox,oy,lw,lh,72,104,108);
    puppy_ui_rect(rgb,bw,bh,ox+1,oy+1,lw-2,lh-2,24,35,39);
    puppy_ui_rect(rgb,bw,bh,ox+1,oy+1,lw-2,28,31,46,51);
    puppy_ui_rect(rgb,bw,bh,ox+1,oy+29,lw-2,1,52,74,78);
    puppy_ui_tinted_text(rgb,bw,bh,ox+10,oy+20,"Layers",ox+106,puppy_toolbar_font,234);

    puppy_pcb_layers_draw_pill(rgb,bw,bh,ox+110,oy+5,30,19,"All",puppy_pcb_layer_mask==1023,hov==60);
    puppy_pcb_layers_draw_pill(rgb,bw,bh,ox+144,oy+5,38,19,"F.Cu",puppy_pcb_layer_mask==237,hov==61);
    puppy_pcb_layers_draw_pill(rgb,bw,bh,ox+186,oy+5,38,19,"B.Cu",puppy_pcb_layer_mask==246,hov==62);

    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+30,lw,0,"F.Cu Copper",224,82,82,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+56,lw,1,"In1.Cu Inner 1",42,168,178,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+82,lw,2,"In2.Cu Inner 2",212,152,52,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+108,lw,3,"B.Cu Copper",72,144,232,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+134,lw,4,"Vias & Drills",210,220,224,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+160,lw,5,"Zones",68,148,176,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+186,lw,6,"F.Silk / Top 3D",216,226,228,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+212,lw,7,"B.Silk / Bot 3D",126,168,214,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+238,lw,8,"FR-4 Board",52,136,96,hov);
    puppy_pcb_layers_draw_row(rgb,bw,bh,ox,oy+264,lw,9,"Ratsnest & DRC",98,214,234,hov);
    return 1;
}

fn puppy_pcb_layers_click(project,hid) {
    if hid==60 {
        puppy_pcb_layer_mask=1023;
        return puppy_title(project,"All PCB layers visible");
    }
    if hid==61 {
        puppy_pcb_layer=0;
        puppy_pcb_layer_mask=237;
        return puppy_title(project,"Solo F.Cu layers");
    }
    if hid==62 {
        puppy_pcb_layer=1;
        puppy_pcb_layer_mask=246;
        return puppy_title(project,"Solo B.Cu layers");
    }
    if hid>=70 && hid<=79 {
        let bit=puppy_pcb_layers_bit(hid-70);
        if puppy_pcb_layer_mask&bit {puppy_pcb_layer_mask=puppy_pcb_layer_mask-bit;}
        else {puppy_pcb_layer_mask=puppy_pcb_layer_mask+bit;}
        return 1;
    }
    if hid>=80 && hid<=83 {
        puppy_pcb_layer=puppy_pcb_layers_row_layer_id(hid-80);
        let vm=puppy_pcb_active_layer_vmask();
        if !(puppy_pcb_layer_mask&vm) {puppy_pcb_layer_mask=puppy_pcb_layer_mask+vm;}
        return puppy_title(project,m_cat("Active layer: ",puppy_pcb_active_layer_name()));
    }
    if hid==69 {return 1;}
    return 0;
}

fn puppy_pcb_hit_id_cached(is_studio,lx,ly,pw,ph) {
    if puppy_pcb_layers_open {
        let lhid=puppy_pcb_layers_hit(pw,ph,lx,ly);
        if lhid {return lhid;}
    }
    if ly>=7 && ly<33 {
        if lx>=50 && lx<100 {return 1;}    // Select
        if lx>=103 && lx<149 {return 2;}   // Route
        if lx>=152 && lx<184 {return 3;}   // Via
        if lx>=187 && lx<225 {return 7;}   // Text
        if lx>=228 && lx<276 {return 4;}   // Layer F.Cu/B.Cu
        if lx>=279 && lx<309 {return 5;}   // 3D view toggle
        if lx>=312 && lx<364 {return 6;}   // Layers selector popover
        if !is_studio && pw>=820 {
            if lx>=pw-422 && lx<pw-366 {return 26;} // Race 6
        }
        if !is_studio && pw>=760 {
            if lx>=pw-362 && lx<pw-294 {return 25;} // Sync 3D
        }
        if !is_studio && pw>=680 {
            if lx>=pw-290 && lx<pw-208 {return 20;} // Auto-Route
        }
        if lx>=pw-204 && lx<pw-172 {return 21;} // Fit
        if lx>=pw-168 && lx<pw-110 {return 22;} // Circuit
        if lx>=pw-106 && lx<pw-10 {return 24;}  // Back to 3D
        return 0;
    }
    if ly>=ph-26 && lx>=pw-118 && lx<pw-10 {return 30;} // DRC pill
    return 0;
}

fn puppy_pcb_hit_id(project,lx,ly,pw,ph) {
    return puppy_pcb_hit_id_cached(cad_project_is_studio(project),lx,ly,pw,ph);
}

fn puppy_pcb_ensure_cache(project) {
    if puppy_pcb_c_gen==puppy_doc_gen && puppy_pcb_c_bidx==puppy_pcb_board_idx {return 1;}
    puppy_pcb_cache_free();
    if !project {project=puppy_project_ro();}
    if !project {return 0;}
    puppy_pcb_c_gen=puppy_doc_gen;
    puppy_pcb_c_bidx=puppy_pcb_board_idx;
    puppy_pcb_c_is_studio=cad_project_is_studio(project);
    let elec=puppy_netlist_electrical(project);
    let board=puppy_pcb_active_board(project);
    if !board {
        puppy_pcb_c_has_board=0;puppy_pcb_c_bw=60000;puppy_pcb_c_bh=40000;
        puppy_pcb_c_errs=0;puppy_pcb_c_warns=0;puppy_pcb_c_unrouted=0;
        return 1;
    }
    puppy_pcb_c_has_board=1;
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    puppy_pcb_c_bw=load64(wh);puppy_pcb_c_bh=load64(wh+8);

    let ratsnest=cg_array();
    let drc_markers=cg_array();
    let drc=puppy_pcb_analyze_board(project,board,ratsnest,drc_markers);
    puppy_pcb_c_errs=j_integer(drc,"errorCount");
    puppy_pcb_c_warns=j_integer(drc,"warningCount");
    puppy_pcb_c_unrouted=j_integer(drc,"unroutedCount");

    let zbuf=m_buffer();let tbuf=m_buffer();let hbuf=m_buffer();let vbuf=m_buffer();
    let pbuf=m_buffer();let padbuf=m_buffer();let strbuf=m_buffer();
    let rbuf=m_buffer();let mbuf=m_buffer();let txtbuf=m_buffer();let refbuf=m_buffer();
    let nul=m_take(8);store64(nul,0);
    m_append(strbuf,nul,1);

    let xy=m_take(16);let xy2=m_take(16);let tmp=m_take(72);

    // Board first, then all copper polygons. Retain the bounds for race thumbnails.
    let profiles=m_buffer();
    if puppy_pcb_profile(profiles,j_get(board,"outline"))<0 {
        puppy_pcb_profile(profiles,puppy_pcb_rect_outline_json(puppy_pcb_c_bw,puppy_pcb_c_bh,0));
    }
    // 1. Zones [x0, y0, x1, y1, layer, profile offset] (48 bytes)
    let zn=pc_first(j_get(board,"zones"));
    while zn {
        let ol=j_get(zn,"outline");
        if ol && j_kind(ol)==3 && cg_j_count(ol)>=3 {
            let zmx0=100000000;let zmy0=100000000;let zmx1=-100000000;let zmy1=-100000000;
            let pt=pc_first(ol);
            while pt {
                if puppy_pcb_xy_um(pt,xy) {
                    let x=load64(xy);let y=load64(xy+8);
                    if x<zmx0 {zmx0=x;}if x>zmx1 {zmx1=x;}
                    if y<zmy0 {zmy0=y;}if y>zmy1 {zmy1=y;}
                }
                pt=load64(pt+24);
            }
            store64(tmp,zmx0);store64(tmp+8,zmy0);store64(tmp+16,zmx1);store64(tmp+24,zmy1);
            store64(tmp+32,puppy_pcb_layer_bit(j_string(zn,"layer")));
            let pos=puppy_pcb_profile(profiles,ol);
            if pos>=0 {store64(tmp+40,pos);m_append(zbuf,tmp,48);}
        }
        zn=load64(zn+24);
    }

    // 2. Tracks [x0, y0, x1, y1, w_um, is_bcu, nid_off] (56 bytes)
    let tr=pc_first(j_get(board,"tracks"));
    while tr {
        if puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
            let tnid=j_string(tr,"net_id");
            let tnoff=0;
            if m_len(tnid) {tnoff=load64(strbuf+8);m_append(strbuf,tnid,m_len(tnid)+1);}
            store64(tmp,load64(xy));store64(tmp+8,load64(xy+8));
            store64(tmp+16,load64(xy2));store64(tmp+24,load64(xy2+8));
            store64(tmp+32,puppy_pcb_mm_to_um(j_get(tr,"width"),300));
            store64(tmp+40,puppy_pcb_layer_bit(j_string(tr,"layer")));
            store64(tmp+48,tnoff);
            m_append(tbuf,tmp,56);
        }
        tr=load64(tr+24);
    }

    // 3. Holes [x, y, diam_um] (24 bytes)
    let hl=pc_first(j_get(board,"holes"));
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            store64(tmp,load64(xy));store64(tmp+8,load64(xy+8));
            store64(tmp+16,puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000));
            m_append(hbuf,tmp,24);
        }
        hl=load64(hl+24);
    }

    // 4. Vias [x, y, diam_um, drill_um, nid_off] (40 bytes)
    let vi=pc_first(j_get(board,"vias"));
    while vi {
        if puppy_pcb_xy_um(j_get(vi,"at"),xy) {
            let vnid=j_string(vi,"net_id");
            let vnoff=0;
            if m_len(vnid) {vnoff=load64(strbuf+8);m_append(strbuf,vnid,m_len(vnid)+1);}
            store64(tmp,load64(xy));store64(tmp+8,load64(xy+8));
            store64(tmp+16,puppy_pcb_mm_to_um(j_get(vi,"diameter"),1000));
            store64(tmp+24,puppy_pcb_mm_to_um(j_get(vi,"drill"),500));
            store64(tmp+32,vnoff);
            m_append(vbuf,tmp,40);
        }
        vi=load64(vi+24);
    }

    // 5. Placements [bx0, by0, bx1, by1, is_back, pad_start, pad_count, cid_off, ref_off] (72 bytes)
    //    and Pads [wx, wy, pw, ph, drill, mask, shape, nid_off] (64 bytes)
    let bbox=m_take(32);let pad_total=0;
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let cid=j_string(pl,"component_id");
        let comp=puppy_netlist_find_component(elec,cid);
        if comp {
            let wpads=cg_array();
            puppy_pcb_placement_world_pads_ex(elec,pl,comp,0,wpads,bbox,1);
            let k=0;let pc=cg_count(wpads);
            while k<pc {
                let wp=cg_at(wpads,k);
                let pnid=load64(wp+56);
                let pnoff=0;
                if pnid && m_len(pnid) {pnoff=load64(strbuf+8);m_append(strbuf,pnid,m_len(pnid)+1);}
                store64(tmp,load64(wp));store64(tmp+8,load64(wp+8));
                store64(tmp+16,load64(wp+16));store64(tmp+24,load64(wp+24));
                store64(tmp+32,load64(wp+32));store64(tmp+40,load64(wp+40));
                store64(tmp+48,load64(wp+48));store64(tmp+56,pnoff);
                m_append(padbuf,tmp,64);
                k=k+1;
            }
            let cid_off=load64(strbuf+8);
            m_append(strbuf,cid,m_len(cid)+1);
            let ref=j_string(comp,"reference");if !m_len(ref) {ref=cid;}
            let ref_off=load64(strbuf+8);
            m_append(strbuf,ref,m_len(ref)+1);
            store64(tmp,load64(bbox));store64(tmp+8,load64(bbox+8));
            store64(tmp+16,load64(bbox+16));store64(tmp+24,load64(bbox+24));
            store64(tmp+32,m_eq(j_string(pl,"side"),"back"));
            store64(tmp+40,pad_total);store64(tmp+48,pc);
            store64(tmp+56,cid_off);store64(tmp+64,ref_off);
            m_append(pbuf,tmp,72);
            pad_total=pad_total+pc;
        }
        pl=load64(pl+24);
    }

    // 6. Ratsnest & DRC markers
    let ri=0;let rc=cg_count(ratsnest);
    while ri<rc {m_append(rbuf,cg_at(ratsnest,ri),32);ri=ri+1;}
    let mi=0;let mc=cg_count(drc_markers);
    while mi<mc {m_append(mbuf,cg_at(drc_markers,mi),24);mi=mi+1;}

    // 7. Silkscreen texts [ox_um(0), oy_um(8), size_um(16), thick_um(24), rot_deg(32), is_back(40), align_code(48), text_off(56), id_off(64)] (72 bytes)
    let tx=pc_first(j_get(board,"texts"));
    while tx {
        let s=j_string(tx,"text");
        if m_len(s) && puppy_pcb_xy_um(j_get(tx,"at"),xy) {
            let sz=puppy_pcb_mm_to_um(j_get(tx,"size"),1200);
            let th=puppy_pcb_mm_to_um(j_get(tx,"thickness"),(sz*16)/100);
            if th<100 {th=100;}
            let rot=((j_integer(tx,"rotation")%360)+360)%360;
            let lay=puppy_pcb_norm_silk_layer(j_string(tx,"layer"));
            let is_b=0;if lay && m_eq(lay,"B.SilkS") {is_b=1;}
            let al=puppy_pcb_silk_align_code(j_string(tx,"align"));
            let toff=load64(strbuf+8);m_append(strbuf,s,m_len(s)+1);
            let tid=j_string(tx,"id");
            let ioff=0;if m_len(tid) {ioff=load64(strbuf+8);m_append(strbuf,tid,m_len(tid)+1);}
            store64(tmp,load64(xy));store64(tmp+8,load64(xy+8));
            store64(tmp+16,sz);store64(tmp+24,th);
            store64(tmp+32,rot);store64(tmp+40,is_b);
            store64(tmp+48,al);store64(tmp+56,toff);store64(tmp+64,ioff);
            m_append(txtbuf,tmp,72);
        }
        tx=load64(tx+24);
    }

    // 7b. Solved RefDes labels [rx_um(0), ry_um(8), size_um(16), thick_um(24), rot_deg(32), is_back(40), pl_idx(48), ref_off(56)] (64 bytes)
    let silk_labels=puppy_pcb_solve_silk_labels(elec,board,puppy_pcb_c_bw,puppy_pcb_c_bh);
    let sl_n=cg_count(silk_labels);
    let sli=0;
    while sli<sl_n {
        let srec=cg_at(silk_labels,sli);
        if load64(srec+8) {
            let sref=load64(srec+104);
            let roff=load64(strbuf+8);m_append(strbuf,sref,m_len(sref)+1);
            store64(tmp,load64(srec+16));store64(tmp+8,load64(srec+24));
            store64(tmp+16,load64(srec+32));store64(tmp+24,load64(srec+40));
            store64(tmp+32,load64(srec+48));store64(tmp+40,load64(srec+56));
            store64(tmp+48,load64(srec));store64(tmp+56,roff);
            m_append(refbuf,tmp,64);
        }
        sli=sli+1;
    }

    let nz=m_take(8);let nb=m_take(8);
    puppy_pcb_c_profiles=puppy_pcb_alloc_buf(profiles,1,nz,nb);
    puppy_pcb_c_profiles_bytes=load64(nb);
    puppy_pcb_c_zones=puppy_pcb_alloc_buf(zbuf,48,nz,nb);
    puppy_pcb_c_zones_n=load64(nz);puppy_pcb_c_zones_bytes=load64(nb);
    puppy_pcb_c_tracks=puppy_pcb_alloc_buf(tbuf,56,nz,nb);
    puppy_pcb_c_tracks_n=load64(nz);puppy_pcb_c_tracks_bytes=load64(nb);
    puppy_pcb_c_holes=puppy_pcb_alloc_buf(hbuf,24,nz,nb);
    puppy_pcb_c_holes_n=load64(nz);puppy_pcb_c_holes_bytes=load64(nb);
    puppy_pcb_c_vias=puppy_pcb_alloc_buf(vbuf,40,nz,nb);
    puppy_pcb_c_vias_n=load64(nz);puppy_pcb_c_vias_bytes=load64(nb);
    puppy_pcb_c_pls=puppy_pcb_alloc_buf(pbuf,72,nz,nb);
    puppy_pcb_c_pls_n=load64(nz);puppy_pcb_c_pls_bytes=load64(nb);
    puppy_pcb_c_pads=puppy_pcb_alloc_buf(padbuf,64,nz,nb);
    puppy_pcb_c_pads_n=load64(nz);puppy_pcb_c_pads_bytes=load64(nb);
    puppy_pcb_c_strs=puppy_pcb_alloc_buf(strbuf,1,nz,nb);
    puppy_pcb_c_strs_bytes=load64(nb);
    puppy_pcb_c_rats=puppy_pcb_alloc_buf(rbuf,32,nz,nb);
    puppy_pcb_c_rats_n=load64(nz);puppy_pcb_c_rats_bytes=load64(nb);
    puppy_pcb_c_marks=puppy_pcb_alloc_buf(mbuf,24,nz,nb);
    puppy_pcb_c_marks_n=load64(nz);puppy_pcb_c_marks_bytes=load64(nb);
    puppy_pcb_c_texts=puppy_pcb_alloc_buf(txtbuf,72,nz,nb);
    puppy_pcb_c_texts_n=load64(nz);puppy_pcb_c_texts_bytes=load64(nb);
    puppy_pcb_c_refs=puppy_pcb_alloc_buf(refbuf,64,nz,nb);
    puppy_pcb_c_refs_n=load64(nz);puppy_pcb_c_refs_bytes=load64(nb);
    return 1;
}

fn puppy_pcb_race_hit_id(lx,ly,pw,ph) {
    if ly>=7 && ly<33 {
        if lx>=pw-74 && lx<pw-10 {return 94;}   // Cancel
        if lx>=pw-166 && lx<pw-80 {return 93;}  // New Seeds
        if lx>=pw-258 && lx<pw-172 {return 92;} // Apply Best
        if !puppy_ar_race_all_done() && lx>=pw-354 && lx<pw-264 {return 91;} // Finish Now
        if pw>=960 {
            if lx>=pw-412 && lx<pw-364 {return 99;} // 12x12
            if lx>=pw-454 && lx<pw-416 {return 98;} // 8x8
            if lx>=pw-496 && lx<pw-458 {return 97;} // 4x4
            if lx>=pw-538 && lx<pw-500 {return 96;} // 3x2
            if lx>=pw-580 && lx<pw-542 {return 95;} // 2x2
            if lx>=pw-676 && lx<pw-586 {return 90;} // Place+Route
        }else if pw>=880 {
            if lx>=pw-412 && lx<pw-364 {return 99;} // 12x12
            if lx>=pw-454 && lx<pw-416 {return 98;} // 8x8
            if lx>=pw-496 && lx<pw-458 {return 97;} // 4x4
            if lx>=pw-538 && lx<pw-500 {return 96;} // 3x2
            if lx>=pw-580 && lx<pw-542 {return 95;} // 2x2
        }else if pw>=820 {
            if lx>=pw-402 && lx<pw-364 {return 98;} // 8x8
            if lx>=pw-444 && lx<pw-406 {return 97;} // 4x4
            if lx>=pw-486 && lx<pw-448 {return 96;} // 3x2
            if lx>=pw-528 && lx<pw-490 {return 95;} // 2x2
        }else if pw>=760 {
            if lx>=pw-402 && lx<pw-364 {return 97;} // 4x4
            if lx>=pw-444 && lx<pw-406 {return 96;} // 3x2
            if lx>=pw-486 && lx<pw-448 {return 95;} // 2x2
        }
        return 0;
    }
    if ly>=44 && ly<ph-28 && lx>=6 && lx<pw-6 {
        let cols=puppy_ar_race_cols;if cols<1 {cols=1;}
        let rows=puppy_ar_race_rows;if rows<1 {rows=1;}
        let n=puppy_ar_race_count;
        let gap=6;if cols>=10 || rows>=10 {gap=2;}else if cols>=4 || rows>=4 {gap=4;}
        let col_w=(pw-gap*(cols+1))/cols;let row_h=(ph-72-gap*(rows-1))/rows;
        if col_w>12 && row_h>12 {
            let c=(lx-gap)/(col_w+gap);let r=(ly-44)/(row_h+gap);
            if c>=0 && c<cols && r>=0 && r<rows {
                let idx=r*cols+c;
                if idx<n {
                    let tx=gap+c*(col_w+gap);let ty=44+r*(row_h+gap);
                    if lx>=tx && lx<tx+col_w && ly>=ty && ly<ty+row_h {return 100+idx;}
                }
            }
        }
    }
    return 0;
}

fn puppy_pcb_draw_race(rgb,pw,ph) {
    puppy_ui_rect(rgb,pw,ph,0,0,pw,ph,16,22,25);
    let all_done=puppy_ar_race_all_done();
    let winner=puppy_ar_race_winner;
    let cols=puppy_ar_race_cols;if cols<1 {cols=1;}
    let rows=puppy_ar_race_rows;if rows<1 {rows=1;}
    let n=puppy_ar_race_count;if n<1 {n=1;}

    // Header bar
    puppy_ui_rect(rgb,pw,ph,0,0,pw,40,29,43,48);
    puppy_ui_rect(rgb,pw,ph,0,40,pw,1,52,74,78);
    let rtitle=m_cat("Auto-Route Race (",m_cat(m_int(cols),m_cat("x",m_cat(m_int(rows),")"))));
    if puppy_ar_race_opt_place {rtitle=m_cat("Place+Route (",m_cat(m_int(cols),m_cat("x",m_cat(m_int(rows),")"))));}
    puppy_ui_clipped_text(rgb,pw,ph,12,25,rtitle,12,180,puppy_toolbar_font,234);
    let hmsg=m_cat("Racing ",m_cat(m_int(n)," seeds..."));
    if all_done && winner>=0 && puppy_ar_race_slots {
        let wsd=load64(puppy_ar_race_slots+winner*160+8);
        hmsg=m_cat("Win: #",m_cat(m_int(wsd)," — click tile"));
    }
    let hmax=pw-362;if pw>=960 {hmax=pw-684;}else if pw>=880 {hmax=pw-588;}else if pw>=820 {hmax=pw-536;}else if pw>=760 {hmax=pw-494;}
    puppy_ui_clipped_text(rgb,pw,ph,188,25,hmsg,12,hmax,puppy_toolbar_font,196);

    if pw>=960 {
        puppy_sch_draw_btn(rgb,pw,ph,pw-676,90,"Place+Route",puppy_ar_race_opt_place!=0,puppy_pcb_hover==90);
        puppy_sch_draw_btn(rgb,pw,ph,pw-580,38,"2x2",cols==2 && rows==2,puppy_pcb_hover==95);
        puppy_sch_draw_btn(rgb,pw,ph,pw-538,38,"3x2",cols==3 && rows==2,puppy_pcb_hover==96);
        puppy_sch_draw_btn(rgb,pw,ph,pw-496,38,"4x4",cols==4 && rows==4,puppy_pcb_hover==97);
        puppy_sch_draw_btn(rgb,pw,ph,pw-454,38,"8x8",cols==8 && rows==8,puppy_pcb_hover==98);
        puppy_sch_draw_btn(rgb,pw,ph,pw-412,48,"12x12",cols==12 && rows==12,puppy_pcb_hover==99);
    }else if pw>=880 {
        puppy_sch_draw_btn(rgb,pw,ph,pw-580,38,"2x2",cols==2 && rows==2,puppy_pcb_hover==95);
        puppy_sch_draw_btn(rgb,pw,ph,pw-538,38,"3x2",cols==3 && rows==2,puppy_pcb_hover==96);
        puppy_sch_draw_btn(rgb,pw,ph,pw-496,38,"4x4",cols==4 && rows==4,puppy_pcb_hover==97);
        puppy_sch_draw_btn(rgb,pw,ph,pw-454,38,"8x8",cols==8 && rows==8,puppy_pcb_hover==98);
        puppy_sch_draw_btn(rgb,pw,ph,pw-412,48,"12x12",cols==12 && rows==12,puppy_pcb_hover==99);
    }else if pw>=820 {
        puppy_sch_draw_btn(rgb,pw,ph,pw-528,38,"2x2",cols==2 && rows==2,puppy_pcb_hover==95);
        puppy_sch_draw_btn(rgb,pw,ph,pw-486,38,"3x2",cols==3 && rows==2,puppy_pcb_hover==96);
        puppy_sch_draw_btn(rgb,pw,ph,pw-444,38,"4x4",cols==4 && rows==4,puppy_pcb_hover==97);
        puppy_sch_draw_btn(rgb,pw,ph,pw-402,38,"8x8",cols==8 && rows==8,puppy_pcb_hover==98);
    }else if pw>=760 {
        puppy_sch_draw_btn(rgb,pw,ph,pw-486,38,"2x2",cols==2 && rows==2,puppy_pcb_hover==95);
        puppy_sch_draw_btn(rgb,pw,ph,pw-444,38,"3x2",cols==3 && rows==2,puppy_pcb_hover==96);
        puppy_sch_draw_btn(rgb,pw,ph,pw-402,38,"4x4",cols==4 && rows==4,puppy_pcb_hover==97);
    }
    if !all_done {
        puppy_sch_draw_btn(rgb,pw,ph,pw-354,90,"Finish Now",0,puppy_pcb_hover==91);
    }
    puppy_sch_draw_btn(rgb,pw,ph,pw-258,86,"Apply Best",all_done,puppy_pcb_hover==92);
    puppy_sch_draw_btn(rgb,pw,ph,pw-166,86,"New Seeds",0,puppy_pcb_hover==93);
    puppy_sch_draw_btn(rgb,pw,ph,pw-74,64,"Cancel",0,puppy_pcb_hover==94);

    let gap=6;if cols>=10 || rows>=10 {gap=2;}else if cols>=4 || rows>=4 {gap=4;}
    let col_w=(pw-gap*(cols+1))/cols;
    let row_h=(ph-72-gap*(rows-1))/rows;
    let bw=puppy_ar_race_bw;if bw<1000 {bw=60000;}
    let bh=puppy_ar_race_bh;if bh<1000 {bh=40000;}

    let k=0;
    while k<n && puppy_ar_race_slots {
        let sl=puppy_ar_race_slots+k*160;
        let ctx=load64(sl);
        let pctx=load64(sl+152);
        let is_par=puppy_ar_race_parallel && puppy_ar_race_shm;
        let sb=0;if is_par {sb=puppy_ar_race_shm+k*331776;}
        let geom_ctx=ctx;if is_par {geom_ctx=puppy_ar_race_tmpl_ctx;}
        let sd=load64(sl+8);
        let stg=load64(sl+16);
        let routed=load64(sl+96);let total=load64(sl+104);
        let vias=load64(sl+112);let len_mm=load64(sl+120);
        let pct=load64(sl+144);
        let is_win=(k==winner);

        let c=k%cols;let r=k/cols;
        let tx=gap+c*(col_w+gap);let ty=44+r*(row_h+gap);
        let tw=col_w;let th=row_h;

        // Card background & border
        puppy_ui_rect(rgb,pw,ph,tx,ty,tw,th,21,30,34);
        let br=58;let bg=76;let bb=82;let bth=1;
        if all_done && is_win {br=252;bg=206;bb=86;bth=2;}
        else if k==puppy_ar_race_hover_tile {br=130;bg=232;bb=188;bth=2;}
        else if stg<6 {br=84;bg=198;bb=224;bth=1;}
        puppy_ui_rect(rgb,pw,ph,tx,ty,tw,bth,br,bg,bb);
        puppy_ui_rect(rgb,pw,ph,tx,ty+th-bth,tw,bth,br,bg,bb);
        puppy_ui_rect(rgb,pw,ph,tx,ty,bth,th,br,bg,bb);
        puppy_ui_rect(rgb,pw,ph,tx+tw-bth,ty,bth,th,br,bg,bb);

        // Tile header bar
        let hdr_h=21;if tw<145 || th<96 {hdr_h=13;}else if tw<190 || th<115 {hdr_h=16;}
        puppy_ui_rect(rgb,pw,ph,tx+1,ty+1,tw-2,hdr_h,26,37,42);
        let st_lbl="Mesh";let st_r=86;let st_g=188;let st_b=214;
        if stg==-1 {st_lbl="Place";st_r=176;st_g=148;st_b=244;}
        else if stg==1 {st_lbl="Global";}
        else if stg==2 {st_lbl="Unravel";}
        else if stg==3 {st_lbl="Route";}
        else if stg==4 {st_lbl="Rip-up";st_r=240;st_g=168;st_b=64;}
        else if stg==5 {st_lbl="Simplify";st_r=148;st_g=220;st_b=168;}
        else if stg==6 {
            if all_done && is_win {st_lbl="BEST";st_r=252;st_g=206;st_b=86;}
            else {st_lbl="DONE";st_r=120;st_g=216;st_b=156;}
        }
        if tw>=270 {
            let lbl=m_cat("Seed #",m_int(sd));
            puppy_ui_clipped_text(rgb,pw,ph,tx+8,ty+16,lbl,11,tx+70,puppy_toolbar_font,234);
            puppy_ui_clipped_text(rgb,pw,ph,tx+72,ty+16,st_lbl,11,tx+130,puppy_toolbar_font,st_r);
            let stat_s=m_cat(m_int(routed),m_cat("/",m_cat(m_int(total),m_cat("  V:",m_cat(m_int(vias),m_cat("  ",m_cat(m_int(len_mm),"mm")))))));
            if stg==-1 && pctx {
                stat_s=m_cat("Vio:",m_cat(m_int(load64(pctx+160)),m_cat("  WL:",m_cat(m_int(load64(pctx+168)),m_cat("mm  X:",m_int(load64(pctx+176)))))));
            }
            puppy_ui_clipped_text(rgb,pw,ph,tx+132,ty+16,stat_s,10,tx+tw-6,puppy_toolbar_font,192);
        }else if tw>=190 {
            let lbl=m_cat("#",m_int(sd));
            puppy_ui_clipped_text(rgb,pw,ph,tx+6,ty+16,lbl,10,tx+34,puppy_toolbar_font,234);
            puppy_ui_clipped_text(rgb,pw,ph,tx+34,ty+16,st_lbl,10,tx+82,puppy_toolbar_font,st_r);
            let stat_s=m_cat(m_int(routed),m_cat("/",m_cat(m_int(total),m_cat(" V:",m_int(vias)))));
            if stg==-1 && pctx {
                stat_s=m_cat("V:",m_cat(m_int(load64(pctx+160)),m_cat(" WL:",m_cat(m_int(load64(pctx+168)),"m"))));
            }
            puppy_ui_clipped_text(rgb,pw,ph,tx+84,ty+16,stat_s,10,tx+tw-4,puppy_toolbar_font,192);
        }else if tw>=145 {
            let hy=ty+12;if hdr_h>=21 {hy=ty+15;}
            let lbl=m_cat("#",m_int(sd));
            puppy_ui_clipped_text(rgb,pw,ph,tx+4,hy,lbl,9,tx+32,puppy_toolbar_font,234);
            let stat_s=m_cat(m_int(routed),m_cat("/",m_int(total)));
            if all_done && is_win {stat_s=m_cat("BEST ",m_int(routed));}
            let sc_col=196;if all_done && is_win {sc_col=252;}else if stg<6 {sc_col=120;}
            puppy_ui_clipped_text(rgb,pw,ph,tx+34,hy,stat_s,9,tx+tw-3,puppy_toolbar_font,sc_col);
        }else {
            let hy=ty+10;if hdr_h>=16 {hy=ty+12;}
            let lbl=m_cat("#",m_int(sd));
            puppy_ui_clipped_text(rgb,pw,ph,tx+3,hy,lbl,8,tx+34,puppy_toolbar_font,234);
            let stat_s=m_int(routed);
            if tw>=110 {stat_s=m_cat(m_int(routed),m_cat("/",m_int(total)));}
            if all_done && is_win {stat_s="BEST";}
            let sc_col=196;
            if all_done && is_win {sc_col=252;}
            else if stg==6 && routed==total && total>0 {sc_col=148;}
            else if stg<6 {sc_col=120;}
            puppy_ui_clipped_text(rgb,pw,ph,tx+36,hy,stat_s,8,tx+tw-2,puppy_toolbar_font,sc_col);
        }

        // Tile PCB canvas
        let vx0=tx+4;let vy0=ty+hdr_h+3;let vw=tw-8;let vh=th-(hdr_h+9);
        if cols>=10 || rows>=10 {vx0=tx+2;vy0=ty+hdr_h+2;vw=tw-4;vh=th-(hdr_h+4);}
        if vw>8 && vh>8 && (geom_ctx || pctx) {
            let vx1=vx0+vw;let vy1=vy0+vh;
            puppy_ui_rect(rgb,pw,ph,vx0,vy0,vw,vh,14,19,22);
            let us_w=vw-12;let us_h=vh-12;
            if n>=64 {us_w=vw-2;us_h=vh-2;}else if n>=24 {us_w=vw-4;us_h=vh-4;}
            if us_w<12 {us_w=12;}if us_h<12 {us_h=12;}
            let sx_1e3=(us_w*1000)/bw;let sy_1e3=(us_h*1000)/bh;
            let sc=sx_1e3;if sy_1e3<sc {sc=sy_1e3;}if sc<1 {sc=1;}
            let ox=vx0+(vw-(bw*sc)/1000)/2;
            let oy=vy0+vh-(vh-(bh*sc)/1000)/2;

            // 1. Board substrate & outline
            let bx0=ox;let by1=oy;let bx1=ox+(bw*sc)/1000;let by0=oy-(bh*sc)/1000;
            puppy_pcb_fill_rect_clipped(rgb,pw,ph,vx0,vy0,vx1,vy1,bx0,by0,bx1-bx0,by1-by0,18,46,34);
            puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,bx0,by0,bx1,by0,1,218,192,74);
            puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,bx1,by0,bx1,by1,1,218,192,74);
            puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,bx1,by1,bx0,by1,1,218,192,74);
            puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,bx0,by1,bx0,by0,1,218,192,74);

            // 2. Copper zones (subtle tint) & 3. Component outlines
            if pctx {
                let p_nc=load64(pctx+32);let p_comps=load64(pctx+40);
                let b4=m_take(32);let pi_c=0;
                while pi_c<p_nc {
                    let rc=p_comps+pi_c*144;
                    puppy_plc_world_box(load64(rc+16),load64(rc+24),load64(rc+32),load64(rc+40),
                        load64(rc+48),load64(rc+56),load64(rc+64),load64(rc+72),b4);
                    let px0=ox+(load64(b4)*sc)/1000;let py1=oy-(load64(b4+8)*sc)/1000;
                    let px1=ox+(load64(b4+16)*sc)/1000;let py0=oy-(load64(b4+24)*sc)/1000;
                    let cr=64;let cg_c=148;let cb=136;
                    if load64(rc+40)<0 {cr=188;cg_c=138;cb=72;}
                    if load64(rc+128) {cr=236;cg_c=72;cb=72;}
                    puppy_pcb_fill_rect_clipped(rgb,pw,ph,vx0,vy0,vx1,vy1,px0,py0,px1-px0,py1-py0,26,44,44);
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,px0,py0,px1,py0,1,cr,cg_c,cb);
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,px1,py0,px1,py1,1,cr,cg_c,cb);
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,px1,py1,px0,py1,1,cr,cg_c,cb);
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,px0,py1,px0,py0,1,cr,cg_c,cb);
                    pi_c=pi_c+1;
                }
            }else if n<24 {
                let zi=0;
                while zi<puppy_pcb_c_zones_n {
                    let z=puppy_pcb_c_zones+zi*48;
                    let zx0=ox+(load64(z)*sc)/1000;let zy1=oy-(load64(z+8)*sc)/1000;
                    let zx1=ox+(load64(z+16)*sc)/1000;let zy0=oy-(load64(z+24)*sc)/1000;
                    puppy_pcb_draw_zone_tint(rgb,pw,ph,vx0,vy0,vx1,vy1,zx0,zy0,zx1,zy1,34,76,120);
                    zi=zi+1;
                }
                let pli=0;
                while pli<puppy_pcb_c_pls_n {
                    let prec=puppy_pcb_c_pls+pli*72;
                    let px0=ox+(load64(prec)*sc)/1000;let py1=oy-(load64(prec+8)*sc)/1000;
                    let px1=ox+(load64(prec+16)*sc)/1000;let py0=oy-(load64(prec+24)*sc)/1000;
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,px0,py0,px1,py0,1,58,82,80);
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,px1,py0,px1,py1,1,58,82,80);
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,px1,py1,px0,py1,1,58,82,80);
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,px0,py1,px0,py0,1,58,82,80);
                    pli=pli+1;
                }
            }

            // 4. Pads & mounting holes
            let pflat=0;
            if geom_ctx {
                pflat=load64(geom_ctx+352);let pc=load64(geom_ctx+48);let pi=0;
                while pi<pc {
                    let fp=pflat+pi*64;
                    let sx=ox+(load64(fp)*sc)/1000;let sy=oy-(load64(fp+8)*sc)/1000;
                    let pw_p=(load64(fp+16)*2*sc)/1000;if pw_p<1 {pw_p=1;}
                    let ph_p=(load64(fp+24)*2*sc)/1000;if ph_p<1 {ph_p=1;}
                    if n<24 {if pw_p<2 {pw_p=2;}if ph_p<2 {ph_p=2;}}
                    let lm=load64(fp+32);
                    let pr=220;let pg=166;let pb=76;
                    if lm==2 {pr=92;pg=156;pb=222;}
                    puppy_pcb_fill_rect_clipped(rgb,pw,ph,vx0,vy0,vx1,vy1,sx-pw_p/2,sy-ph_p/2,pw_p,ph_p,pr,pg,pb);
                    pi=pi+1;
                }
                let hflat=load64(geom_ctx+360);let hc=load64(geom_ctx+64);let hi=0;
                while hi<hc {
                    let hp=hflat+hi*24;
                    let hx=ox+(load64(hp)*sc)/1000;let hy=oy-(load64(hp+8)*sc)/1000;
                    let hr=(load64(hp+16)*sc)/1000;if hr<2 {hr=2;}
                    puppy_pcb_fill_circle(rgb,pw,ph,vx0,vy0,vx1,vy1,hx,hy,hr+1,170,184,186);
                    puppy_pcb_fill_circle(rgb,pw,ph,vx0,vy0,vx1,vy1,hx,hy,hr,14,19,22);
                    hi=hi+1;
                }
            }else if pctx {
                let hflat=load64(pctx+48);let hc=load64(pctx+56);let hi=0;
                while hi<hc {
                    let hp=hflat+hi*24;
                    let hx=ox+(load64(hp)*sc)/1000;let hy=oy-(load64(hp+8)*sc)/1000;
                    let hr=(load64(hp+16)*sc)/1000;if hr<2 {hr=2;}
                    puppy_pcb_fill_circle(rgb,pw,ph,vx0,vy0,vx1,vy1,hx,hy,hr+1,170,184,186);
                    puppy_pcb_fill_circle(rgb,pw,ph,vx0,vy0,vx1,vy1,hx,hy,hr,14,19,22);
                    hi=hi+1;
                }
            }

            if stg==-1 && pctx {
                let p_comps=load64(pctx+40);let p_edges=load64(pctx+80);let p_ec=load64(pctx+88);
                let ei=0;
                while ei<p_ec {
                    let ep=p_edges+ei*40;
                    let ra=p_comps+load64(ep)*144;let rb=p_comps+load64(ep+8)*144;
                    let ax=ox+(load64(ra+16)*sc)/1000;let ay=oy-(load64(ra+24)*sc)/1000;
                    let bx=ox+(load64(rb+16)*sc)/1000;let by=oy-(load64(rb+24)*sc)/1000;
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,ax,ay,bx,by,1,78,196,220);
                    ei=ei+1;
                }
            }else if is_par {
                // Parallel MAP_SHARED tile rendering
                let sbuf=sb+128;let seg_cnt=load64(sb+80);
                let last_ci=load64(sb+72);
                let lpass=0;
                while lpass<4 {
                    let want_lm=2;
                    if lpass==1 {want_lm=8;}
                    else if lpass==2 {want_lm=4;}
                    else if lpass==3 {want_lm=1;}
                    let si=0;
                    while si<seg_cnt {
                        let sg=sbuf+si*64;
                        if load64(sg+40)==want_lm && load64(sg+48)!=last_ci {
                            let sx0=ox+(load64(sg)*sc)/1000;let sy0=oy-(load64(sg+8)*sc)/1000;
                            let sx1=ox+(load64(sg+16)*sc)/1000;let sy1=oy-(load64(sg+24)*sc)/1000;
                            let th=(load64(sg+32)*sc)/1000;if th<1 {th=1;}
                            let tr=228;let tg=86;let tb=86;
                            if want_lm==2 {tr=68;tg=144;tb=236;}
                            else if want_lm==4 {tr=54;tg=184;tb=194;}
                            else if want_lm==8 {tr=224;tg=166;tb=62;}
                            puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,sx0,sy0,sx1,sy1,th,tr,tg,tb);
                        }
                        si=si+1;
                    }
                    lpass=lpass+1;
                }
                if last_ci>=0 {
                    let si=0;
                    while si<seg_cnt {
                        let sg=sbuf+si*64;
                        if load64(sg+48)==last_ci {
                            let sx0=ox+(load64(sg)*sc)/1000;let sy0=oy-(load64(sg+8)*sc)/1000;
                            let sx1=ox+(load64(sg+16)*sc)/1000;let sy1=oy-(load64(sg+24)*sc)/1000;
                            let th=(load64(sg+32)*sc)/1000+1;if th<2 {th=2;}
                            puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,sx0,sy0,sx1,sy1,th,255,228,96);
                        }
                        si=si+1;
                    }
                }
                let vbuf=sb+262272;let vc=load64(sb+88);let vi=0;
                while vi<vc {
                    let vp=vbuf+vi*64;
                    let vx=ox+(load64(vp)*sc)/1000;let vy=oy-(load64(vp+8)*sc)/1000;
                    let vr=(load64(vp+16)*sc)/1000;if vr<1 {vr=1;}
                    if n<24 && vr<2 {vr=2;}
                    puppy_pcb_fill_circle(rgb,pw,ph,vx0,vy0,vx1,vy1,vx,vy,vr,214,224,228);
                    if vr>=2 {
                        let dr=vr/2;if dr<1 {dr=1;}
                        puppy_pcb_fill_circle(rgb,pw,ph,vx0,vy0,vx1,vy1,vx,vy,dr,16,22,25);
                    }
                    vi=vi+1;
                }
            }else if stg==1 || stg==2 {
                let nodes=load64(ctx+144);let ncnt=load64(ctx+152);let nused=load64(ctx+168);
                let ni=0;
                while ni<ncnt {
                    let nd=nodes+ni*80;
                    let nx0=ox+(load64(nd)*sc)/1000;let ny1=oy-(load64(nd+8)*sc)/1000;
                    let nx1=ox+(load64(nd+16)*sc)/1000;let ny0=oy-(load64(nd+24)*sc)/1000;
                    if nused && load64(nused+ni*8)*100>load64(nd+72) {
                        puppy_pcb_draw_zone_tint(rgb,pw,ph,vx0,vy0,vx1,vy1,nx0,ny0,nx1,ny1,210,82,48);
                    }
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,nx0,ny0,nx1,ny0,1,44,82,92);
                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,nx0,ny0,nx0,ny1,1,44,82,92);
                    ni=ni+1;
                }
                let cc=load64(ctx+128);
                if stg==1 {
                    let gp_n=load64(ctx+256);let gp_l=load64(ctx+264);let gp_len=load64(ctx+280);
                    if gp_n && gp_l && gp_len {
                        let ci=0;
                        while ci<cc {
                            let gl=load64(gp_len+ci*8);
                            if gl>=2 {
                                let pn=load64(gp_n+ci*8);let pl2=load64(gp_l+ci*8);
                                let gi=0;
                                while gi<gl-1 {
                                    let na=nodes+load64(pn+gi*8)*80;let nb=nodes+load64(pn+(gi+1)*8)*80;
                                    let x0=ox+(load64(na+32)*sc)/1000;let y0=oy-(load64(na+40)*sc)/1000;
                                    let x1=ox+(load64(nb+32)*sc)/1000;let y1=oy-(load64(nb+40)*sc)/1000;
                                    let cr=84;let cg=224;let cb=240;
                                    if load64(pl2+gi*8) {cr=96;cg=168;cb=252;}
                                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,x0,y0,x1,y1,1,cr,cg,cb);
                                    gi=gi+1;
                                }
                            }
                            ci=ci+1;
                        }
                    }
                }else {
                    let wx=load64(ctx+288);let wy=load64(ctx+296);let wl=load64(ctx+304);let wc=load64(ctx+312);
                    if wx && wy && wl && wc {
                        let ci=0;
                        while ci<cc {
                            let wn=load64(wc+ci*8);
                            if wn>=2 {
                                let pxa=load64(wx+ci*8);let pya=load64(wy+ci*8);let pla=load64(wl+ci*8);
                                let gi=0;
                                while gi<wn-1 {
                                    let x0=ox+(load64(pxa+gi*8)*sc)/1000;let y0=oy-(load64(pya+gi*8)*sc)/1000;
                                    let x1=ox+(load64(pxa+(gi+1)*8)*sc)/1000;let y1=oy-(load64(pya+(gi+1)*8)*sc)/1000;
                                    let cr=84;let cg=224;let cb=240;
                                    if load64(pla+gi*8) {cr=96;cg=168;cb=252;}
                                    puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,x0,y0,x1,y1,1,cr,cg,cb);
                                    gi=gi+1;
                                }
                            }
                            ci=ci+1;
                        }
                    }
                }
            }else {
                // 6. Stages 0, 3-6: Unrouted airwires + real F.Cu/B.Cu tracks + active gold net + vias
                let cc=load64(ctx+128);let conns=load64(ctx+120);let conn_ok=load64(ctx+320);
                let ci=0;
                while ci<cc {
                    let ok_f=0;if conn_ok {ok_f=load64(conn_ok+ci*8);}
                    if !ok_f {
                        let cp=conns+ci*80;
                        let fa=pflat+load64(cp+8)*64;let fb=pflat+load64(cp+16)*64;
                        let x0=ox+(load64(fa)*sc)/1000;let y0=oy-(load64(fa+8)*sc)/1000;
                        let x1=ox+(load64(fb)*sc)/1000;let y1=oy-(load64(fb+8)*sc)/1000;
                        puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,x0,y0,x1,y1,1,52,130,152);
                    }
                    ci=ci+1;
                }

                let sbuf=load64(ctx+72);let seg_cnt=load64(ctx+80);
                let last_ci=load64(ctx+384);
                let lpass=0;
                while lpass<4 {
                    let want_lm=2;
                    if lpass==1 {want_lm=8;}
                    else if lpass==2 {want_lm=4;}
                    else if lpass==3 {want_lm=1;}
                    let si=0;
                    while si<seg_cnt {
                        let sg=sbuf+si*80;
                        if load64(sg+40)==want_lm && load64(sg+56)!=last_ci {
                            let sx0=ox+(load64(sg)*sc)/1000;let sy0=oy-(load64(sg+8)*sc)/1000;
                            let sx1=ox+(load64(sg+16)*sc)/1000;let sy1=oy-(load64(sg+24)*sc)/1000;
                            let th=(load64(sg+32)*sc)/1000;if th<1 {th=1;}
                            let tr=228;let tg=86;let tb=86;
                            if want_lm==2 {tr=68;tg=144;tb=236;}
                            else if want_lm==4 {tr=54;tg=184;tb=194;}
                            else if want_lm==8 {tr=224;tg=166;tb=62;}
                            puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,sx0,sy0,sx1,sy1,th,tr,tg,tb);
                        }
                        si=si+1;
                    }
                    lpass=lpass+1;
                }
                if last_ci>=0 {
                    let si=0;
                    while si<seg_cnt {
                        let sg=sbuf+si*80;
                        if load64(sg+56)==last_ci {
                            let sx0=ox+(load64(sg)*sc)/1000;let sy0=oy-(load64(sg+8)*sc)/1000;
                            let sx1=ox+(load64(sg+16)*sc)/1000;let sy1=oy-(load64(sg+24)*sc)/1000;
                            let th=(load64(sg+32)*sc)/1000+1;if th<2 {th=2;}
                            puppy_sch_line(rgb,pw,ph,vx0,vy0,vx1,vy1,sx0,sy0,sx1,sy1,th,255,228,96);
                        }
                        si=si+1;
                    }
                }

                let vbuf=load64(ctx+96);let vc=load64(ctx+104);let vi=0;
                while vi<vc {
                    let vp=vbuf+vi*72;
                    let vx=ox+(load64(vp)*sc)/1000;let vy=oy-(load64(vp+8)*sc)/1000;
                    let vr=(load64(vp+16)*sc)/1000;if vr<2 {vr=2;}
                    puppy_pcb_fill_circle(rgb,pw,ph,vx0,vy0,vx1,vy1,vx,vy,vr,214,224,228);
                    let dr=vr/2;if dr<1 {dr=1;}
                    puppy_pcb_fill_circle(rgb,pw,ph,vx0,vy0,vx1,vy1,vx,vy,dr,16,22,25);
                    vi=vi+1;
                }
            }
        }

        // Bottom progress bar
        let pbw=((tw-4)*pct)/100;
        puppy_ui_rect(rgb,pw,ph,tx+2,ty+th-4,tw-4,2,32,44,48);
        if pbw>0 {
            let pr_r=84;let pr_g=198;let pr_b=224;
            if all_done && is_win {pr_r=252;pr_g=206;pr_b=86;}
            else if stg==6 {pr_r=120;pr_g=216;pr_b=156;}
            puppy_ui_rect(rgb,pw,ph,tx+2,ty+th-4,pbw,2,pr_r,pr_g,pr_b);
        }

        k=k+1;
    }

    // Bottom status bar
    let cy1=ph-26;
    puppy_ui_rect(rgb,pw,ph,0,cy1,pw,1,48,68,72);
    puppy_ui_rect(rgb,pw,ph,0,cy1+1,pw,25,25,36,40);
    let binfo=m_cat("Seeds running in parallel (",m_cat(m_int(cols),m_cat("x",m_cat(m_int(rows),")  |  Esc cancel"))));
    if puppy_ar_race_slots && winner>=0 {
        let wsl=puppy_ar_race_slots+winner*160;
        let sb=m_buffer();
        m_text(sb,"Seeds ");m_text(sb,m_int(puppy_ar_race_base_seed));m_text(sb,"..");m_text(sb,m_int(puppy_ar_race_base_seed+n-1));
        m_text(sb," (");m_text(sb,m_int(cols));m_text(sb,"x");m_text(sb,m_int(rows));m_text(sb,")");
        m_text(sb,"  |  Best: Seed #");m_text(sb,m_int(load64(wsl+8)));
        m_text(sb," (");m_text(sb,m_int(load64(wsl+96)));m_text(sb,"/");m_text(sb,m_int(load64(wsl+104)));
        m_text(sb," routed, ");m_text(sb,m_int(load64(wsl+112)));m_text(sb," vias, ");m_text(sb,m_int(load64(wsl+120)));
        m_text(sb," mm)  |  Click tile to apply · Enter best · Esc cancel");
        binfo=m_data(sb);
    }
    puppy_ui_clipped_text(rgb,pw,ph,14,ph-8,binfo,12,pw-28,puppy_toolbar_font,184);
    return 1;
}

fn puppy_pcb_draw(w,h) {
    if !puppy_pcb_open || puppy_pcb_view_3d {return 1;}
    if puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 1;}
    let r=m_take(32);if !puppy_pcb_rect(r) {return 1;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let window=load64(puppy_device);
    let pw_px=gui_pixel_width(window);let ph_px=gui_pixel_height(window);
    if pw_px<=0 || ph_px<=0 {return 1;}

    puppy_pcb_ensure_cache(0);

    if puppy_ar_race_active {
        let rgb=puppy_ui_framebuffer(pw*ph*4);if !rgb {return 0;}
        puppy_pcb_draw_race(rgb,pw,ph);
        if !puppy_pcb_tex {
            puppy_pcb_tex=render_rgba_texture(puppy_device);
            if !puppy_pcb_tex {return 0;}
        }
        if puppy_pcb_tex_w!=pw || puppy_pcb_tex_h!=ph {
            puppy_ui_upload(puppy_pcb_tex,rgb,pw,ph);
            puppy_pcb_tex_w=pw;puppy_pcb_tex_h=ph;
        }else {
            puppy_ui_upload_sub(puppy_pcb_tex,rgb,pw,ph);
        }
        let x0=px*pw_px/w;let x1=(px+pw)*pw_px/w;
        let y0=ph_px-(py+ph)*ph_px/h;let y1=ph_px-py*ph_px/h;
        return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_pcb_tex,x0,y0,x1-x0,y1-y0);
    }

    if puppy_pcb_fit_pending {
        puppy_pcb_fit_pending=0;
        puppy_pcb_fit_dims(puppy_pcb_c_bw,puppy_pcb_c_bh,pw,ph);
    }

    let rgb=puppy_ui_framebuffer(pw*ph*4);if !rgb {return 0;}
    let err_cnt=puppy_pcb_c_errs;
    let warn_cnt=puppy_pcb_c_warns;
    let unrouted_cnt=puppy_pcb_c_unrouted;
    let is_studio=puppy_pcb_c_is_studio;

    // 1. Dark PCB canvas + 5 mm / 1 mm grid
    let cy0=41;let cy1=ph-26;
    puppy_ui_rect(rgb,pw,ph,0,cy0,pw,cy1-cy0,16,22,25);

    let grid_um=5000;
    if puppy_pcb_scale_px(100)>=16 {grid_um=100;}
    else if puppy_pcb_scale_px(250)>=16 {grid_um=250;}
    else if puppy_pcb_scale_px(500)>=14 {grid_um=500;}
    else if puppy_pcb_scale_px(1000)>=14 {grid_um=1000;}
    else if puppy_pcb_scale_px(5000)<14 {grid_um=10000;}
    let wx_min=puppy_pcb_s2w_x(0);let wx_max=puppy_pcb_s2w_x(pw);
    let wy_min=puppy_pcb_s2w_y(ph,cy1);let wy_max=puppy_pcb_s2w_y(ph,cy0);
    let gx0=(wx_min/grid_um)*grid_um-grid_um;
    let gy0=(wy_min/grid_um)*grid_um-grid_um;
    let gx=gx0;
    while gx<=wx_max {
        let sx=puppy_pcb_w2s_x(gx);
        if sx>=0 && sx<pw {
            let gy=gy0;
            while gy<=wy_max {
                let sy=puppy_pcb_w2s_y(ph,gy);
                if sy>=cy0 && sy<cy1 {let gp=rgb+(sy*pw+sx)*4;store8(gp,36);store8(gp+1,48);store8(gp+2,54);store8(gp+3,255);}
                gy=gy+grid_um;
            }
        }
        gx=gx+grid_um;
    }

    if puppy_pcb_c_has_board {
        let lmask=puppy_pcb_layer_mask;
        // 2. Green solder-mask PCB substrate & Edge.Cuts outline
        puppy_pcb_paint_profile(rgb,pw,ph,cy0,cy1,puppy_pcb_c_profiles,lmask&32,0,232,202,78);

        // 3. Copper zones
        if lmask&64 {
            let zi=0;
            while zi<puppy_pcb_c_zones_n {
                let z=puppy_pcb_c_zones+zi*48;
                let zl=load64(z+32);
                if (zl==1 && (lmask&1)) || (zl==2 && (lmask&2)) || (zl==4 && (lmask&256)) || (zl==8 && (lmask&512)) {
                    let zr=42;let zg=92;let zb=156;
                    if zl==1 {zr=152;zg=48;zb=52;}
                    else if zl==4 {zr=36;zg=136;zb=146;}
                    else if zl==8 {zr=164;zg=118;zb=38;}
                    puppy_pcb_paint_profile(rgb,pw,ph,cy0,cy1,puppy_pcb_c_profiles+load64(z+40),1,1,zr,zg,zb);
                }
                zi=zi+1;
            }
        }

        // 4. Tracks: inactive layers first, active layer last on top
        let sel_nid="";if puppy_pcb_sel_net_id {sel_nid=puppy_pcb_sel_net_id+24;}
        let hov_nid="";if puppy_pcb_hover_net_id {hov_nid=puppy_pcb_hover_net_id+24;}
        let act_tbit=puppy_pcb_active_layer_tbit();
        let pass=0;
        while pass<4 {
            let want_bit=1;
            if pass==0 {if act_tbit==4 {want_bit=1;}else {want_bit=4;}}
            else if pass==1 {if act_tbit==8 {want_bit=1;}else {want_bit=8;}}
            else if pass==2 {if act_tbit==2 {want_bit=1;}else {want_bit=2;}}
            else {want_bit=act_tbit;}
            let show_pass=(want_bit==1 && (lmask&1)) || (want_bit==2 && (lmask&2)) || (want_bit==4 && (lmask&256)) || (want_bit==8 && (lmask&512));
            if show_pass {
                let ti=0;
                while ti<puppy_pcb_c_tracks_n {
                    let tr=puppy_pcb_c_tracks+ti*56;
                    let tbit=load64(tr+40);
                    if tbit==want_bit {
                        let sx0=puppy_pcb_w2s_x(load64(tr));let sy0=puppy_pcb_w2s_y(ph,load64(tr+8));
                        let sx1=puppy_pcb_w2s_x(load64(tr+16));let sy1=puppy_pcb_w2s_y(ph,load64(tr+24));
                        let minx=sx0;let maxx=sx1;if sx1<sx0 {minx=sx1;maxx=sx0;}
                        let miny=sy0;let maxy=sy1;if sy1<sy0 {miny=sy1;maxy=sy0;}
                        let th=puppy_pcb_scale_px(load64(tr+32));
                        if th<2 {th=2;}
                        let tpad=th/2+8;
                        if maxx>=-tpad && minx<=pw+tpad && maxy>=cy0-tpad && miny<=cy1+tpad {
                            let tr_r=224;let tr_g=82;let tr_b=82;
                            if tbit==2 {tr_r=72;tr_g=144;tr_b=232;}
                            else if tbit==4 {tr_r=42;tr_g=168;tr_b=178;}
                            else if tbit==8 {tr_r=212;tr_g=152;tr_b=52;}
                            let tnoff=load64(tr+48);
                            if ti==puppy_pcb_sel_track || (m_len(sel_nid) && tnoff>0 && m_eq(puppy_pcb_c_strs+tnoff,sel_nid)) {
                                tr_r=252;tr_g=214;tr_b=96;th=th+2;
                            }else if ti==puppy_pcb_hover_track || (m_len(hov_nid) && tnoff>0 && m_eq(puppy_pcb_c_strs+tnoff,hov_nid)) {
                                tr_r=255;tr_g=232;tr_b=130;th=th+2;
                            }
                            puppy_pcb_draw_track_seg(rgb,pw,ph,cy0,cy1,sx0,sy0,sx1,sy1,th,tr_r,tr_g,tr_b);
                        }
                    }
                    ti=ti+1;
                }
            }
            pass=pass+1;
        }

        // 5. Mounting holes & 6. Vias
        if lmask&4 {
            let hi=0;
            while hi<puppy_pcb_c_holes_n {
                let hl=puppy_pcb_c_holes+hi*24;
                let sx=puppy_pcb_w2s_x(load64(hl));let sy=puppy_pcb_w2s_y(ph,load64(hl+8));
                let hr=puppy_pcb_scale_px(load64(hl+16))/2;
                if hr<4 {hr=4;}
                if sx+hr+4>=0 && sx-hr-4<pw && sy+hr+4>=cy0 && sy-hr-4<cy1 {
                    puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,hr+3,182,194,196);
                    puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,hr,16,22,25);
                }
                hi=hi+1;
            }

            let vi=0;
            while vi<puppy_pcb_c_vias_n {
                let vr_rec=puppy_pcb_c_vias+vi*40;
                let sx=puppy_pcb_w2s_x(load64(vr_rec));let sy=puppy_pcb_w2s_y(ph,load64(vr_rec+8));
                let vr=puppy_pcb_scale_px(load64(vr_rec+16))/2;
                if vr<4 {vr=4;}
                if sx+vr+2>=0 && sx-vr-2<pw && sy+vr+2>=cy0 && sy-vr-2<cy1 {
                    let dr=puppy_pcb_scale_px(load64(vr_rec+24))/2;
                    if dr<2 {dr=2;}if dr>=vr {dr=vr-2;}
                    let vnoff=load64(vr_rec+32);
                    if m_len(sel_nid) && vnoff>0 && m_eq(puppy_pcb_c_strs+vnoff,sel_nid) {
                        puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,vr+2,252,214,96);
                    }else if m_len(hov_nid) && vnoff>0 && m_eq(puppy_pcb_c_strs+vnoff,hov_nid) {
                        puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,vr+2,255,232,130);
                    }else {
                        puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,vr,210,220,224);
                    }
                    puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,dr,16,22,25);
                }
                vi=vi+1;
            }
        }

        // 7. Footprints: parse selection snapshot ONCE + draw pads, outlines, refs
        let sel_arr=0;let has_sel_arr=0;
        if puppy_pcb_sel_ids {sel_arr=j_parse(puppy_pcb_sel_ids+24);has_sel_arr=1;}
        let box_live=puppy_pcb_box_active && (cg_abs(puppy_pcb_box_x1-puppy_pcb_box_x0)+cg_abs(puppy_pcb_box_y1-puppy_pcb_box_y0)>=4);
        let mbx0=puppy_pcb_box_x0;let mbx1=puppy_pcb_box_x1;if mbx1<mbx0 {mbx0=puppy_pcb_box_x1;mbx1=puppy_pcb_box_x0;}
        let mby0=puppy_pcb_box_y0;let mby1=puppy_pcb_box_y1;if mby1<mby0 {mby0=puppy_pcb_box_y1;mby1=puppy_pcb_box_y0;}

        let idx=0;
        while idx<puppy_pcb_c_pls_n {
            let prec=puppy_pcb_c_pls+idx*72;
            let cid=puppy_pcb_c_strs+load64(prec+56);
            let in_sel_arr=0;
            if has_sel_arr {in_sel_arr=puppy_pcb_jarr_has(sel_arr,cid);}
            let drag_dx=0;let drag_dy=0;
            if puppy_pcb_dragging && !puppy_pcb_drag_is_text && (idx==puppy_pcb_drag_idx || in_sel_arr) {
                drag_dx=puppy_pcb_drag_dx_um;drag_dy=puppy_pcb_drag_dy_um;
            }
            let s_x0=puppy_pcb_w2s_x(load64(prec)+drag_dx);
            let s_y1=puppy_pcb_w2s_y(ph,load64(prec+8)+drag_dy);
            let s_x1=puppy_pcb_w2s_x(load64(prec+16)+drag_dx);
            let s_y0=puppy_pcb_w2s_y(ph,load64(prec+24)+drag_dy);
            let is_sel=in_sel_arr || (idx==puppy_pcb_sel_idx && !has_sel_arr);
            if box_live {
                let in_box=puppy_sch_rects_intersect(s_x0,s_y0,s_x1,s_y1,mbx0,mby0,mbx1,mby1);
                if puppy_pcb_box_additive {if in_box {is_sel=1;}}
                else {is_sel=in_box;}
            }
            if s_x1>=-40 && s_x0<=pw+40 && s_y1>=cy0-40 && s_y0<=cy1+40 {
                let is_back=load64(prec+32);
                let show_silk=(!is_back && (lmask&8)) || (is_back && (lmask&16));
                let is_hov=(idx==puppy_pcb_hover-200);
                let sr=216;let sg=226;let sb=228;
                if is_back {sr=126;sg=168;sb=214;}
                if is_sel {sr=143;sg=236;sb=196;}
                else if is_hov {sr=248;sg=220;sb=120;}

                if show_silk || is_sel || is_hov {
                    let sw_th=1;if is_sel || is_hov {sw_th=2;}
                    puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,s_x0,s_y0,s_x1,s_y0,sw_th,sr,sg,sb);
                    puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,s_x1,s_y0,s_x1,s_y1,sw_th,sr,sg,sb);
                    puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,s_x1,s_y1,s_x0,s_y1,sw_th,sr,sg,sb);
                    puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,s_x0,s_y1,s_x0,s_y0,sw_th,sr,sg,sb);
                    if is_sel || is_hov {
                        puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,s_x0-4,s_y0-4,s_x1+4,s_y0-4,1,sr,sg,sb);
                        puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,s_x1+4,s_y0-4,s_x1+4,s_y1+4,1,sr,sg,sb);
                        puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,s_x1+4,s_y1+4,s_x0-4,s_y1+4,1,sr,sg,sb);
                        puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,s_x0-4,s_y1+4,s_x0-4,s_y0-4,1,sr,sg,sb);
                    }
                }

                let p0=load64(prec+40);let pc=load64(prec+48);let k=0;
                while k<pc {
                    let wp=puppy_pcb_c_pads+(p0+k)*64;
                    let mask=load64(wp+40);
                    let show_pad=(mask==3 && ((lmask&1) || (lmask&2) || (lmask&4))) || (mask==1 && (lmask&1)) || (mask==2 && (lmask&2));
                    if show_pad {
                        let sx=puppy_pcb_w2s_x(load64(wp)+drag_dx);let sy=puppy_pcb_w2s_y(ph,load64(wp+8)+drag_dy);
                        let pwp=puppy_pcb_scale_px(load64(wp+16));let php=puppy_pcb_scale_px(load64(wp+24));
                        if pwp<5 {pwp=5;}if php<5 {php=5;}
                        if sx+pwp>=0 && sx-pwp<pw && sy+php>=cy0 && sy-php<cy1 {
                            let drp=puppy_pcb_scale_px(load64(wp+32))/2;
                            let pr=228;let pg=168;let pb=76;
                            if mask==3 {pr=218;pg=168;pb=72;}
                            else if mask==2 {pr=98;pg=164;pb=232;}
                            let pnoff=load64(wp+56);
                            if m_len(sel_nid) && pnoff>0 && m_eq(puppy_pcb_c_strs+pnoff,sel_nid) {
                                pr=252;pg=224;pb=112;
                            }else if m_len(hov_nid) && pnoff>0 && m_eq(puppy_pcb_c_strs+pnoff,hov_nid) {
                                pr=255;pg=238;pb=150;
                            }
                            if idx==puppy_pcb_hover_pad_pl && k==puppy_pcb_hover_pad_idx {
                                pr=190;pg=252;pb=220;
                            }
                            if load64(wp+48)==1 {
                                let rad=pwp/2;if php/2>rad {rad=php/2;}
                                puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,rad,pr,pg,pb);
                            }else {
                                puppy_pcb_fill_rect_clipped(rgb,pw,ph,0,cy0,pw,cy1,sx-pwp/2,sy-php/2,pwp,php,pr,pg,pb);
                            }
                            if load64(wp+32)>0 {
                                if drp<2 {drp=2;}
                                puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,drp,16,22,25);
                            }
                        }
                    }
                    k=k+1;
                }
            }
            idx=idx+1;
        }

        // 7b. Board-level Silkscreen Markings (vector stroke font)
        if puppy_pcb_c_texts_n>0 {
            let tsegs=m_buffer();let tbox=m_take(32);
            let ti=0;
            while ti<puppy_pcb_c_texts_n {
                let trec=puppy_pcb_c_texts+ti*72;
                let is_b=load64(trec+40);
                let is_sel=(ti==puppy_pcb_sel_text);
                let is_hov=(ti==puppy_pcb_hover_text);
                if (!is_b && (lmask&8)) || (is_b && (lmask&16)) || is_sel || is_hov {
                    let tdx=0;let tdy=0;
                    if puppy_pcb_dragging && puppy_pcb_drag_is_text && ti==puppy_pcb_drag_idx {
                        tdx=puppy_pcb_drag_dx_um;tdy=puppy_pcb_drag_dy_um;
                    }
                    let tox=load64(trec)+tdx;let toy=load64(trec+8)+tdy;
                    let tsz=load64(trec+16);let tth=load64(trec+24);
                    let trot=load64(trec+32);let tal=load64(trec+48);
                    let tstr=puppy_pcb_c_strs+load64(trec+56);
                    puppy_pcb_silk_bounds(tstr,tox,toy,tsz,tth,trot,is_b,tal,tbox);
                    let bx0=puppy_pcb_w2s_x(load64(tbox));let by1=puppy_pcb_w2s_y(ph,load64(tbox+8));
                    let bx1=puppy_pcb_w2s_x(load64(tbox+16));let by0=puppy_pcb_w2s_y(ph,load64(tbox+24));
                    let px_th=puppy_pcb_scale_px(tth);if px_th<1 {px_th=1;}
                    let tpad=px_th+40;
                    if bx1>=-tpad && bx0<=pw+tpad && by1>=cy0-tpad && by0<=cy1+tpad {
                        let tr=238;let tg=244;let tb=240;
                        if is_b {tr=136;tg=186;tb=232;}
                        if is_sel {tr=143;tg=236;tb=196;}
                        else if is_hov {tr=248;tg=220;tb=120;}
                        store64(tsegs+8,0);
                        let scnt=puppy_pcb_silk_segments(tstr,tox,toy,tsz,trot,is_b,tal,tsegs);
                        let sdata=m_data(tsegs);
                        let srad=px_th/2;
                        let sk=0;
                        while sk<scnt {
                            let seg=sdata+sk*32;
                            let sx0=puppy_pcb_w2s_x(load64(seg));let sy0=puppy_pcb_w2s_y(ph,load64(seg+8));
                            let sx1=puppy_pcb_w2s_x(load64(seg+16));let sy1=puppy_pcb_w2s_y(ph,load64(seg+24));
                            if px_th>=3 && srad>=1 {
                                puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx0,sy0,srad,tr,tg,tb);
                                puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx1,sy1,srad,tr,tg,tb);
                            }
                            puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,sx0,sy0,sx1,sy1,px_th,tr,tg,tb);
                            sk=sk+1;
                        }
                        if is_sel || is_hov {
                            puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,bx0-3,by0-3,bx1+3,by0-3,1,tr,tg,tb);
                            puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,bx1+3,by0-3,bx1+3,by1+3,1,tr,tg,tb);
                            puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,bx1+3,by1+3,bx0-3,by1+3,1,tr,tg,tb);
                            puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,bx0-3,by1+3,bx0-3,by0-3,1,tr,tg,tb);
                        }
                    }
                }
                ti=ti+1;
            }
        }

        // 7c. Solved Component Reference Labels (vector stroke font)
        if puppy_pcb_c_refs_n>0 {
            let rsegs=m_buffer();let rbox=m_take(32);
            let ri_s=0;
            while ri_s<puppy_pcb_c_refs_n {
                let rrec=puppy_pcb_c_refs+ri_s*64;
                let is_b=load64(rrec+40);
                let pl_idx=load64(rrec+48);
                let is_sel=(pl_idx==puppy_pcb_sel_idx);
                let is_hov=(pl_idx==puppy_pcb_hover-200);
                if (!is_b && (lmask&8)) || (is_b && (lmask&16)) || is_sel || is_hov {
                    let rdx=0;let rdy=0;
                    if puppy_pcb_dragging && !puppy_pcb_drag_is_text && pl_idx==puppy_pcb_drag_idx {
                        rdx=puppy_pcb_drag_dx_um;rdy=puppy_pcb_drag_dy_um;
                    }
                    let rox=load64(rrec)+rdx;let roy=load64(rrec+8)+rdy;
                    let rsz=load64(rrec+16);let rth=load64(rrec+24);
                    let rrot=load64(rrec+32);
                    let rstr=puppy_pcb_c_strs+load64(rrec+56);
                    puppy_pcb_silk_bounds(rstr,rox,roy,rsz,rth,rrot,is_b,0,rbox);
                    let bx0=puppy_pcb_w2s_x(load64(rbox));let by1=puppy_pcb_w2s_y(ph,load64(rbox+8));
                    let bx1=puppy_pcb_w2s_x(load64(rbox+16));let by0=puppy_pcb_w2s_y(ph,load64(rbox+24));
                    let px_th=puppy_pcb_scale_px(rth);if px_th<1 {px_th=1;}
                    let rpad=px_th+40;
                    if bx1>=-rpad && bx0<=pw+rpad && by1>=cy0-rpad && by0<=cy1+rpad {
                        let rr=224;let rg=234;let rb=232;
                        if is_b {rr=126;rg=174;rb=220;}
                        if is_sel {rr=143;rg=236;rb=196;}
                        else if is_hov {rr=248;rg=220;rb=120;}
                        store64(rsegs+8,0);
                        let scnt=puppy_pcb_silk_segments(rstr,rox,roy,rsz,rrot,is_b,0,rsegs);
                        let sdata=m_data(rsegs);
                        let srad=px_th/2;
                        let sk=0;
                        while sk<scnt {
                            let seg=sdata+sk*32;
                            let sx0=puppy_pcb_w2s_x(load64(seg));let sy0=puppy_pcb_w2s_y(ph,load64(seg+8));
                            let sx1=puppy_pcb_w2s_x(load64(seg+16));let sy1=puppy_pcb_w2s_y(ph,load64(seg+24));
                            if px_th>=3 && srad>=1 {
                                puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx0,sy0,srad,rr,rg,rb);
                                puppy_pcb_fill_circle(rgb,pw,ph,0,cy0,pw,cy1,sx1,sy1,srad,rr,rg,rb);
                            }
                            puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,sx0,sy0,sx1,sy1,px_th,rr,rg,rb);
                            sk=sk+1;
                        }
                    }
                }
                ri_s=ri_s+1;
            }
        }

        // 8. Live ratsnest airwires & 9. DRC violation rings
        if lmask&128 {
            let ri=0;
            while ri<puppy_pcb_c_rats_n {
                let rw=puppy_pcb_c_rats+ri*32;
                puppy_sch_line(rgb,pw,ph,0,cy0,pw,cy1,
                    puppy_pcb_w2s_x(load64(rw)),puppy_pcb_w2s_y(ph,load64(rw+8)),
                    puppy_pcb_w2s_x(load64(rw+16)),puppy_pcb_w2s_y(ph,load64(rw+24)),
                    1,98,214,234);
                ri=ri+1;
            }

            let mi=0;
            while mi<puppy_pcb_c_marks_n {
                let mk=puppy_pcb_c_marks+mi*24;
                let sx=puppy_pcb_w2s_x(load64(mk));let sy=puppy_pcb_w2s_y(ph,load64(mk+8));
                if sx>=-16 && sx<pw+16 && sy>=cy0-16 && sy<cy1+16 {
                    let mr=244;let mg=80;let mb=80;
                    if !load64(mk+16) {mr=236;mg=170;mb=62;}
                    puppy_sch_circle(rgb,pw,ph,0,cy0,pw,cy1,sx,sy,10,2,mr,mg,mb);
                }
                mi=mi+1;
            }
        }

        // 10. Active Route rubber-band preview
        if puppy_pcb_tool==1 && puppy_pcb_route_active {
            let cur_x=puppy_pcb_snap_um(puppy_pcb_s2w_x(puppy_pointer_x-px));
            let cur_y=puppy_pcb_snap_um(puppy_pcb_s2w_y(ph,puppy_pointer_y-py));
            let ax=puppy_pcb_w2s_x(puppy_pcb_route_x_um);let ay=puppy_pcb_w2s_y(ph,puppy_pcb_route_y_um);
            let bx=puppy_pcb_w2s_x(cur_x);let by=puppy_pcb_w2s_y(ph,cur_y);
            let pr=236;let pg=106;let pb=106;
            if puppy_pcb_layer==1 {pr=98;pg=168;pb=246;}
            else if puppy_pcb_layer==2 {pr=66;pg=196;pb=206;}
            else if puppy_pcb_layer==3 {pr=232;pg=176;pb=72;}
            puppy_pcb_draw_track_seg(rgb,pw,ph,cy0,cy1,ax,ay,bx,ay,3,pr,pg,pb);
            puppy_pcb_draw_track_seg(rgb,pw,ph,cy0,cy1,bx,ay,bx,by,3,pr,pg,pb);
        }

        // 10b. Translucent marquee box selection overlay
        if box_live {
            puppy_sch_draw_marquee(rgb,pw,ph,cy0,cy1,puppy_pcb_box_x0,puppy_pcb_box_y0,puppy_pcb_box_x1,puppy_pcb_box_y1);
        }
    }else {
        puppy_ui_tinted_text(rgb,pw,ph,24,cy0+34,"No PCB board yet — click Auto-Route or add components in Circuit first.",pw-20,puppy_toolbar_font,168);
    }

    // 11. Header toolbar (y = 0..40, fits pw >= 706 cleanly)
    puppy_ui_rect(rgb,pw,ph,0,0,pw,40,29,43,48);
    puppy_ui_rect(rgb,pw,ph,0,40,pw,1,52,74,78);
    puppy_ui_text(rgb,pw,ph,12,25,"PCB",48);
    puppy_sch_draw_btn(rgb,pw,ph,50,50,"Select",puppy_pcb_tool==0,puppy_pcb_hover==1);
    puppy_sch_draw_btn(rgb,pw,ph,103,46,"Route",puppy_pcb_tool==1,puppy_pcb_hover==2);
    puppy_sch_draw_btn(rgb,pw,ph,152,32,"Via",puppy_pcb_tool==2,puppy_pcb_hover==3);
    puppy_sch_draw_btn(rgb,pw,ph,187,38,"Text",puppy_pcb_tool==3,puppy_pcb_hover==7);

    // Layer badge [F.Cu / In1.Cu / In2.Cu / B.Cu] + 3D toggle
    let lbg_r=42;let lbg_g=54;let lbg_b=58;if puppy_pcb_hover==4 {lbg_r=58;lbg_g=76;lbg_b=80;}
    puppy_ui_rect(rgb,pw,ph,228,7,48,26,lbg_r,lbg_g,lbg_b);
    let lr=224;let lg=82;let lb=82;let llbl="F.Cu";
    if puppy_pcb_layer==1 {lr=72;lg=144;lb=232;llbl="B.Cu";}
    else if puppy_pcb_layer==2 {lr=42;lg=168;lb=178;llbl="In1";}
    else if puppy_pcb_layer==3 {lr=212;lg=152;lb=52;llbl="In2";}
    puppy_ui_rect(rgb,pw,ph,235,16,7,7,lr,lg,lb);
    puppy_ui_tinted_text(rgb,pw,ph,245,25,llbl,275,puppy_toolbar_font,234);
    puppy_sch_draw_btn(rgb,pw,ph,279,30,"3D",0,puppy_pcb_hover==5);
    puppy_sch_draw_btn(rgb,pw,ph,312,52,"Layers",puppy_pcb_layers_open,puppy_pcb_hover==6);
    if puppy_pcb_layer_mask!=1023 {puppy_ui_rect(rgb,pw,ph,356,11,5,5,240,176,64);}

    if !is_studio && pw>=820 {
        puppy_sch_draw_btn(rgb,pw,ph,pw-422,56,"Race",0,puppy_pcb_hover==26);
    }
    if !is_studio && pw>=760 {
        puppy_sch_draw_btn(rgb,pw,ph,pw-362,68,"Sync 3D",0,puppy_pcb_hover==25);
    }
    if !is_studio && pw>=680 {
        puppy_sch_draw_btn(rgb,pw,ph,pw-290,82,"Auto-Route",0,puppy_pcb_hover==20);
    }
    puppy_sch_draw_btn(rgb,pw,ph,pw-204,32,"Fit",0,puppy_pcb_hover==21);
    puppy_sch_draw_btn(rgb,pw,ph,pw-168,58,"Circuit",0,puppy_pcb_hover==22);
    puppy_sch_draw_btn(rgb,pw,ph,pw-106,96,"Back to 3D",0,puppy_pcb_hover==24);

    // 12. Bottom status bar (y = ph-26 .. ph)
    puppy_ui_rect(rgb,pw,ph,0,cy1,pw,1,48,68,72);
    puppy_ui_rect(rgb,pw,ph,0,cy1+1,pw,25,25,36,40);

    let cwx=puppy_pcb_snap_um(puppy_pcb_s2w_x(puppy_pointer_x-px));
    let cwy=puppy_pcb_snap_um(puppy_pcb_s2w_y(ph,puppy_pointer_y-py));
    puppy_pcb_last_cwx=cwx;puppy_pcb_last_cwy=cwy;
    let info=m_cat("X:",m_cat(puppy_pcb_format_mm1(cwx),m_cat(" Y:",m_cat(puppy_pcb_format_mm1(cwy)," mm   |   "))));
    if puppy_pcb_tool==1 && puppy_pcb_route_active {
        info=m_cat(info,"Click next point or pad (V via, Esc cancel)");
    }else if puppy_pcb_tool==1 {
        info=m_cat(info,"Route (T): click pad or track to begin");
    }else if puppy_pcb_tool==2 {
        info=m_cat(info,"Via (V): click board to place via");
    }else if puppy_pcb_tool==3 {
        info=m_cat(info,"Text (X): click board to place silkscreen label");
    }else if puppy_pcb_sel_text>=0 {
        info=m_cat(info,"Text selected  |  Drag move · Arrows · R rot · F flip · Enter edit · Del");
    }else if puppy_pcb_sel_count()>1 {
        info=m_cat(info,m_cat(m_int(puppy_pcb_sel_count())," parts selected  |  Drag move · Arrows · R rot · F flip"));
    }else {
        info=m_cat(info,m_cat("Unrouted: ",m_cat(m_int(unrouted_cnt),"  |  R rot · F flip · L layer · T route")));
    }
    puppy_ui_clipped_text(rgb,pw,ph,14,ph-8,info,12,pw-200,puppy_toolbar_font,184);
    puppy_ui_tinted_text(rgb,pw,ph,pw-186,ph-8,m_cat(m_int((puppy_pcb_zoom*100)/900),"%"),pw-124,puppy_toolbar_font,156);

    let dr_r=74;let dr_g=196;let dr_b=122;let dr_lbl="DRC: OK";
    if err_cnt>0 {dr_r=224;dr_g=82;dr_b=82;dr_lbl=m_cat("DRC: ",m_cat(m_int(err_cnt)," err"));}
    else if warn_cnt>0 {dr_r=236;dr_g=170;dr_b=62;dr_lbl=m_cat("DRC: ",m_cat(m_int(warn_cnt)," warn"));}
    puppy_ui_rect(rgb,pw,ph,pw-118,ph-22,108,18,36,52,56);
    puppy_ui_rect(rgb,pw,ph,pw-112,ph-17,8,8,dr_r,dr_g,dr_b);
    puppy_ui_tinted_text(rgb,pw,ph,pw-98,ph-8,dr_lbl,pw-12,puppy_toolbar_font,220);

    if puppy_pcb_layers_open {
        let lr_buf=m_take(32);
        if puppy_pcb_layers_rect(pw,ph,lr_buf) {
            puppy_pcb_layers_draw(rgb,pw,ph,load64(lr_buf),load64(lr_buf+8),puppy_pcb_hover);
        }
    }

    if !puppy_pcb_tex {
        puppy_pcb_tex=render_rgba_texture(puppy_device);
        if !puppy_pcb_tex {return 0;}
    }
    if puppy_pcb_tex_w!=pw || puppy_pcb_tex_h!=ph {
        puppy_ui_upload(puppy_pcb_tex,rgb,pw,ph);
        puppy_pcb_tex_w=pw;puppy_pcb_tex_h=ph;
    }else {
        puppy_ui_upload_sub(puppy_pcb_tex,rgb,pw,ph);
    }
    let x0=px*pw_px/w;let x1=(px+pw)*pw_px/w;
    let y0=ph_px-(py+ph)*ph_px/h;let y1=ph_px-py*ph_px/h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_pcb_tex,x0,y0,x1-x0,y1-y0);
}

// --- Interactive PCB Event Handling ---
fn puppy_pcb_find_pad_under(project,lx,ly,ph,out_pair,out_info) {
    let elec=puppy_netlist_electrical(project);
    let board=puppy_pcb_active_board(project);
    let pl=pc_first(j_get(board,"placements"));let idx=0;
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let wpads=cg_array();
            puppy_pcb_placement_world_pads(elec,pl,comp,0,wpads,0);
            let k=0;let pc=cg_count(wpads);
            while k<pc {
                let wp=cg_at(wpads,k);
                let sx=puppy_pcb_w2s_x(load64(wp));let sy=puppy_pcb_w2s_y(ph,load64(wp+8));
                let hw=puppy_pcb_scale_px(load64(wp+16))/2+4;if hw<7 {hw=7;}
                let hh=puppy_pcb_scale_px(load64(wp+24))/2+4;if hh<7 {hh=7;}
                if cg_abs(lx-sx)<=hw && cg_abs(ly-sy)<=hh {
                    if out_pair {store64(out_pair,idx);store64(out_pair+8,k);}
                    if out_info {
                        store64(out_info,load64(wp));store64(out_info+8,load64(wp+8));
                        store64(out_info+16,load64(wp+56));store64(out_info+24,load64(wp+40));
                    }
                    return 1;
                }
                k=k+1;
            }
        }
        idx=idx+1;pl=load64(pl+24);
    }
    return 0;
}

fn puppy_pcb_find_pl_under(project,lx,ly,ph) {
    let elec=puppy_netlist_electrical(project);
    let board=puppy_pcb_active_board(project);
    let bbox=m_take(32);
    let pl=pc_first(j_get(board,"placements"));let idx=0;
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let wpads=cg_array();
            puppy_pcb_placement_world_pads(elec,pl,comp,0,wpads,bbox);
            let x0=puppy_pcb_w2s_x(load64(bbox))-6;let x1=puppy_pcb_w2s_x(load64(bbox+16))+6;
            let y1=puppy_pcb_w2s_y(ph,load64(bbox+8))+6;let y0=puppy_pcb_w2s_y(ph,load64(bbox+24))-6;
            if lx>=x0 && lx<=x1 && ly>=y0 && ly<=y1 {return idx;}
        }
        idx=idx+1;pl=load64(pl+24);
    }
    return -1;
}

fn puppy_pcb_find_track_under(board,lx,ly,ph) {
    let trs=j_get(board,"tracks");
    let tr=pc_first(trs);let idx=0;let xy=m_take(16);let xy2=m_take(16);
    let best=-1;let best_edge=0;let best_d2=0;let best_act=0;
    while tr {
        if puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
            let sx0=puppy_pcb_w2s_x(load64(xy));let sy0=puppy_pcb_w2s_y(ph,load64(xy+8));
            let sx1=puppy_pcb_w2s_x(load64(xy2));let sy1=puppy_pcb_w2s_y(ph,load64(xy2+8));
            let hw=puppy_pcb_scale_px(puppy_pcb_mm_to_um(j_get(tr,"width"),300))/2;
            let lim=hw+6;
            let d2=puppy_pcb_seg_pt_dist2(lx,ly,sx0,sy0,sx1,sy1);
            if d2<=lim*lim {
                let d=puppy_pcb_isqrt(d2);
                let edge=0;if d>hw {edge=d-hw;}
                let act=(m_eq(j_string(tr,"layer"),puppy_pcb_active_layer_name()));
                let take=0;
                if best<0 {take=1;}
                else if edge<best_edge {take=1;}
                else if edge==best_edge {
                    if act>best_act {take=1;}
                    else if act==best_act && d2<best_d2 {take=1;}
                }
                if take {best=idx;best_edge=edge;best_d2=d2;best_act=act;}
            }
        }
        idx=idx+1;tr=load64(tr+24);
    }
    return best;
}

fn puppy_pcb_find_pad_cached(lx,ly,ph,out_pair) {
    let lmask=puppy_pcb_layer_mask;
    let idx=0;
    while idx<puppy_pcb_c_pls_n {
        let prec=puppy_pcb_c_pls+idx*72;
        let x0=puppy_pcb_w2s_x(load64(prec))-10;let x1=puppy_pcb_w2s_x(load64(prec+16))+10;
        let y1=puppy_pcb_w2s_y(ph,load64(prec+8))+10;let y0=puppy_pcb_w2s_y(ph,load64(prec+24))-10;
        if lx>=x0 && lx<=x1 && ly>=y0 && ly<=y1 {
            let p0=load64(prec+40);let pc=load64(prec+48);let k=0;
            while k<pc {
                let wp=puppy_pcb_c_pads+(p0+k)*64;
                let mask=load64(wp+40);
                let show_pad=(mask==3 && ((lmask&1) || (lmask&2) || (lmask&4))) || (mask==1 && (lmask&1)) || (mask==2 && (lmask&2));
                if show_pad {
                    let sx=puppy_pcb_w2s_x(load64(wp));let sy=puppy_pcb_w2s_y(ph,load64(wp+8));
                    let hw=puppy_pcb_scale_px(load64(wp+16))/2+4;if hw<7 {hw=7;}
                    let hh=puppy_pcb_scale_px(load64(wp+24))/2+4;if hh<7 {hh=7;}
                    if cg_abs(lx-sx)<=hw && cg_abs(ly-sy)<=hh {
                        if out_pair {store64(out_pair,idx);store64(out_pair+8,k);}
                        return 1;
                    }
                }
                k=k+1;
            }
        }
        idx=idx+1;
    }
    return 0;
}

fn puppy_pcb_find_pl_cached(lx,ly,ph) {
    let lmask=puppy_pcb_layer_mask;
    let idx=0;
    while idx<puppy_pcb_c_pls_n {
        let prec=puppy_pcb_c_pls+idx*72;
        let is_back=load64(prec+32);
        let vis=(!is_back && (lmask&8)) || (is_back && (lmask&16)) || (is_back && (lmask&2)) || (!is_back && (lmask&1)) || (lmask&4);
        if vis {
            let x0=puppy_pcb_w2s_x(load64(prec))-6;let x1=puppy_pcb_w2s_x(load64(prec+16))+6;
            let y1=puppy_pcb_w2s_y(ph,load64(prec+8))+6;let y0=puppy_pcb_w2s_y(ph,load64(prec+24))-6;
            if lx>=x0 && lx<=x1 && ly>=y0 && ly<=y1 {return idx;}
        }
        idx=idx+1;
    }
    return -1;
}

fn puppy_pcb_find_track_cached(lx,ly,ph) {
    let lmask=puppy_pcb_layer_mask;
    let idx=0;let best=-1;let best_edge=0;let best_d2=0;let best_act=0;
    while idx<puppy_pcb_c_tracks_n {
        let tr=puppy_pcb_c_tracks+idx*56;
        let tbit=load64(tr+40);
        if (tbit==1 && (lmask&1)) || (tbit==2 && (lmask&2)) || (tbit==4 && (lmask&256)) || (tbit==8 && (lmask&512)) {
            let sx0=puppy_pcb_w2s_x(load64(tr));let sy0=puppy_pcb_w2s_y(ph,load64(tr+8));
            let sx1=puppy_pcb_w2s_x(load64(tr+16));let sy1=puppy_pcb_w2s_y(ph,load64(tr+24));
            let hw=puppy_pcb_scale_px(load64(tr+32))/2;
            let lim=hw+6;
            let d2=puppy_pcb_seg_pt_dist2(lx,ly,sx0,sy0,sx1,sy1);
            if d2<=lim*lim {
                let d=puppy_pcb_isqrt(d2);
                let edge=0;if d>hw {edge=d-hw;}
                let act=(tbit==puppy_pcb_active_layer_tbit());
                let take=0;
                if best<0 {take=1;}
                else if edge<best_edge {take=1;}
                else if edge==best_edge {
                    if act>best_act {take=1;}
                    else if act==best_act && d2<best_d2 {take=1;}
                }
                if take {best=idx;best_edge=edge;best_d2=d2;best_act=act;}
            }
        }
        idx=idx+1;
    }
    return best;
}

fn puppy_pcb_find_via_cached(lx,ly,ph) {
    if !(puppy_pcb_layer_mask&4) {return -1;}
    let idx=0;
    while idx<puppy_pcb_c_vias_n {
        let vr_rec=puppy_pcb_c_vias+idx*40;
        let sx=puppy_pcb_w2s_x(load64(vr_rec));let sy=puppy_pcb_w2s_y(ph,load64(vr_rec+8));
        let rad=puppy_pcb_scale_px(load64(vr_rec+16))/2+3;if rad<7 {rad=7;}
        let dx=lx-sx;let dy=ly-sy;
        if dx*dx+dy*dy<=rad*rad {return idx;}
        idx=idx+1;
    }
    return -1;
}

fn puppy_pcb_find_text_cached(lx,ly,ph) {
    let lmask=puppy_pcb_layer_mask;
    let tbox=m_take(32);
    let idx=puppy_pcb_c_texts_n-1;
    while idx>=0 {
        let trec=puppy_pcb_c_texts+idx*72;
        let is_b=load64(trec+40);
        if (!is_b && (lmask&8)) || (is_b && (lmask&16)) {
            puppy_pcb_silk_bounds(puppy_pcb_c_strs+load64(trec+56),load64(trec),load64(trec+8),
                load64(trec+16),load64(trec+24),load64(trec+32),is_b,load64(trec+48),tbox);
            let x0=puppy_pcb_w2s_x(load64(tbox))-4;let x1=puppy_pcb_w2s_x(load64(tbox+16))+4;
            let y1=puppy_pcb_w2s_y(ph,load64(tbox+8))+4;let y0=puppy_pcb_w2s_y(ph,load64(tbox+24))-4;
            if lx>=x0 && lx<=x1 && ly>=y0 && ly<=y1 {return idx;}
        }
        idx=idx-1;
    }
    return -1;
}

fn puppy_pcb_apply_drag_move(wx,wy) {
    let r=m_take(32);if !puppy_pcb_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);
    let lx=wx-px;let ly=wy-py;
    if puppy_pcb_panning {
        puppy_pcb_pan_x_um=puppy_pcb_pan_x_um-((lx-puppy_pcb_pan_sx)*100000)/puppy_pcb_zoom;
        puppy_pcb_pan_y_um=puppy_pcb_pan_y_um+((ly-puppy_pcb_pan_sy)*100000)/puppy_pcb_zoom;
        puppy_pcb_pan_sx=lx;puppy_pcb_pan_sy=ly;
        return 1;
    }
    if puppy_pcb_box_active {
        puppy_pcb_box_x1=lx;puppy_pcb_box_y1=ly;
        return 1;
    }
    if puppy_pcb_dragging {
        let dx=lx-puppy_pcb_drag_start_mx;let dy=ly-puppy_pcb_drag_start_my;
        if cg_abs(dx)+cg_abs(dy)>=4 {puppy_pcb_drag_moved=1;}
        let wx_u=puppy_pcb_snap_um(puppy_pcb_drag_orig_x+(dx*100000)/puppy_pcb_zoom);
        let wy_u=puppy_pcb_snap_um(puppy_pcb_drag_orig_y-(dy*100000)/puppy_pcb_zoom);
        puppy_pcb_drag_dx_um=wx_u-puppy_pcb_drag_orig_x;
        puppy_pcb_drag_dy_um=wy_u-puppy_pcb_drag_orig_y;
        return 1;
    }
    return 0;
}

fn puppy_pcb_nth_row(arr,idx) {
    let p=pc_first(arr);let i=0;
    while p && i<idx {p=load64(p+24);i=i+1;}
    return p;
}

fn puppy_pcb_apply_hover_move(mx,my) {
    let r=m_take(32);if !puppy_pcb_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    if puppy_ar_race_active {
        let old_hov=puppy_pcb_hover;let old_ht=puppy_ar_race_hover_tile;
        puppy_pcb_hover=0;puppy_ar_race_hover_tile=-1;
        if mx>=px && mx<px+pw && my>=py && my<py+ph {
            let hid=puppy_pcb_race_hit_id(mx-px,my-py,pw,ph);
            if hid>=91 && hid<=98 {puppy_pcb_hover=hid;}
            else if hid>=100 && hid<100+puppy_ar_race_count {puppy_ar_race_hover_tile=hid-100;}
        }
        return puppy_pcb_hover!=old_hov || puppy_ar_race_hover_tile!=old_ht;
    }
    if mx>=px && mx<px+pw && my>=py && my<py+ph {
        puppy_pcb_ensure_cache(0);
        let lx=mx-px;let ly=my-py;
        let old_hov=puppy_pcb_hover;
        let old_pl=puppy_pcb_hover_pad_pl;let old_pi=puppy_pcb_hover_pad_idx;
        let old_ht=puppy_pcb_hover_track;let old_htx=puppy_pcb_hover_text;
        puppy_pcb_hover=puppy_pcb_hit_id_cached(puppy_pcb_c_is_studio,lx,ly,pw,ph);
        puppy_pcb_hover_pad_pl=-1;puppy_pcb_hover_pad_idx=-1;puppy_pcb_hover_track=-1;puppy_pcb_hover_text=-1;
        let nch=0;
        if ly>=41 && ly<ph-26 && !(puppy_pcb_hover>=60 && puppy_pcb_hover<=83) {
            let pair=m_take(16);
            if puppy_pcb_find_pad_cached(lx,ly,ph,pair) {
                puppy_pcb_hover_pad_pl=load64(pair);puppy_pcb_hover_pad_idx=load64(pair+8);
                puppy_pcb_hover=200+puppy_pcb_hover_pad_pl;
                let prec=puppy_pcb_c_pls+puppy_pcb_hover_pad_pl*72;
                let wp=puppy_pcb_c_pads+(load64(prec+40)+puppy_pcb_hover_pad_idx)*64;
                let pnoff=load64(wp+56);
                if pnoff>0 {nch=puppy_pcb_hover_net_set(puppy_pcb_c_strs+pnoff);}else {nch=puppy_pcb_hover_net_clear();}
            }else {
                let pidx=puppy_pcb_find_pl_cached(lx,ly,ph);
                if pidx>=0 {
                    puppy_pcb_hover=200+pidx;
                    nch=puppy_pcb_hover_net_clear();
                }else {
                    let txidx=puppy_pcb_find_text_cached(lx,ly,ph);
                    if txidx>=0 {
                        puppy_pcb_hover_text=txidx;
                        nch=puppy_pcb_hover_net_clear();
                    }else {
                        let tidx=puppy_pcb_find_track_cached(lx,ly,ph);
                        if tidx>=0 {
                            puppy_pcb_hover_track=tidx;
                            let tnoff=load64(puppy_pcb_c_tracks+tidx*56+48);
                            if tnoff>0 {nch=puppy_pcb_hover_net_set(puppy_pcb_c_strs+tnoff);}else {nch=puppy_pcb_hover_net_clear();}
                        }else {
                            let vidx=puppy_pcb_find_via_cached(lx,ly,ph);
                            if vidx>=0 {
                                let vnoff=load64(puppy_pcb_c_vias+vidx*40+32);
                                if vnoff>0 {nch=puppy_pcb_hover_net_set(puppy_pcb_c_strs+vnoff);}else {nch=puppy_pcb_hover_net_clear();}
                            }else {
                                nch=puppy_pcb_hover_net_clear();
                            }
                        }
                    }
                }
            }
        }else {
            nch=puppy_pcb_hover_net_clear();
        }
        let cwx=puppy_pcb_snap_um(puppy_pcb_s2w_x(lx));
        let cwy=puppy_pcb_snap_um(puppy_pcb_s2w_y(ph,ly));
        if puppy_pcb_hover!=old_hov || puppy_pcb_hover_pad_pl!=old_pl || puppy_pcb_hover_pad_idx!=old_pi
            || puppy_pcb_hover_track!=old_ht || puppy_pcb_hover_text!=old_htx || nch
            || cwx!=puppy_pcb_last_cwx || cwy!=puppy_pcb_last_cwy || (puppy_pcb_tool==1 && puppy_pcb_route_active) {
            return 1;
        }
        return 0;
    }
    let nch=puppy_pcb_hover_net_clear();
    if puppy_pcb_hover || puppy_pcb_hover_pad_pl>=0 || puppy_pcb_hover_track>=0 || puppy_pcb_hover_text>=0 || nch {
        puppy_pcb_hover=0;puppy_pcb_hover_pad_pl=-1;puppy_pcb_hover_pad_idx=-1;puppy_pcb_hover_track=-1;puppy_pcb_hover_text=-1;return 1;
    }
    return 0;
}

fn puppy_pcb_event(event) {
    if !puppy_pcb_open || !puppy_history {return 0;}
    if puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 0;}
    let kind=gui_event_kind(event);
    let r=m_take(32);if !puppy_pcb_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    if puppy_pcb_view_3d {
        return puppy_pcb3d_event(event,0,px,py,pw,ph);
    }

    if puppy_ar_race_active {
        if kind==GUI_KEY_DOWN {
            let code=gui_event_code(event);
            if code==GUI_KEY_ESCAPE {
                puppy_ar_race_close();
                return puppy_title(cad_project_open(puppy_history+24),"Autoroute race cancelled");
            }
            if code==40 {
                return puppy_ar_race_apply(-1);
            }
            return 1;
        }
        if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
            let mx=gui_event_x(event);let my=gui_event_y(event);
            if mx>=px && mx<px+pw && my>=py && my<py+ph {
                let hid=puppy_pcb_race_hit_id(mx-px,my-py,pw,ph);
                if hid==90 {
                    let bid="";if puppy_ar_race_board_id {bid=puppy_ar_race_board_id+24;}
                    let next_opt=!puppy_ar_race_opt_place;
                    puppy_ar_race_start_full(bid,puppy_ar_race_base_seed,puppy_ar_race_preserve,0,puppy_ar_race_count,puppy_ar_race_cols,puppy_ar_race_rows,next_opt);
                    return 1;
                }
                if hid==91 {puppy_ar_race_finish_all();return 1;}
                if hid==92 {return puppy_ar_race_apply(-1);}
                if hid==93 {
                    let bid="";if puppy_ar_race_board_id {bid=puppy_ar_race_board_id+24;}
                    let next_seed=puppy_ar_race_base_seed+puppy_ar_race_count;
                    puppy_ar_race_start_full(bid,next_seed,puppy_ar_race_preserve,0,puppy_ar_race_count,puppy_ar_race_cols,puppy_ar_race_rows,puppy_ar_race_opt_place);
                    return 1;
                }
                if hid==95 {
                    let bid="";if puppy_ar_race_board_id {bid=puppy_ar_race_board_id+24;}
                    puppy_ar_race_pref_cols=2;puppy_ar_race_pref_rows=2;
                    puppy_ar_race_start_full(bid,puppy_ar_race_base_seed,puppy_ar_race_preserve,0,4,2,2,puppy_ar_race_opt_place);
                    return 1;
                }
                if hid==96 {
                    let bid="";if puppy_ar_race_board_id {bid=puppy_ar_race_board_id+24;}
                    puppy_ar_race_pref_cols=3;puppy_ar_race_pref_rows=2;
                    puppy_ar_race_start_full(bid,puppy_ar_race_base_seed,puppy_ar_race_preserve,0,6,3,2,puppy_ar_race_opt_place);
                    return 1;
                }
                if hid==97 {
                    let bid="";if puppy_ar_race_board_id {bid=puppy_ar_race_board_id+24;}
                    puppy_ar_race_pref_cols=4;puppy_ar_race_pref_rows=4;
                    puppy_ar_race_start_full(bid,puppy_ar_race_base_seed,puppy_ar_race_preserve,0,16,4,4,puppy_ar_race_opt_place);
                    return 1;
                }
                if hid==98 {
                    let bid="";if puppy_ar_race_board_id {bid=puppy_ar_race_board_id+24;}
                    puppy_ar_race_pref_cols=8;puppy_ar_race_pref_rows=8;
                    puppy_ar_race_start_full(bid,puppy_ar_race_base_seed,puppy_ar_race_preserve,0,64,8,8,puppy_ar_race_opt_place);
                    return 1;
                }
                if hid==99 {
                    let bid="";if puppy_ar_race_board_id {bid=puppy_ar_race_board_id+24;}
                    puppy_ar_race_pref_cols=12;puppy_ar_race_pref_rows=12;
                    puppy_ar_race_start_full(bid,puppy_ar_race_base_seed,puppy_ar_race_preserve,0,144,12,12,puppy_ar_race_opt_place);
                    return 1;
                }
                if hid==94 {
                    puppy_ar_race_close();
                    return puppy_title(cad_project_open(puppy_history+24),"Autoroute race cancelled");
                }
                if hid>=100 && hid<100+puppy_ar_race_count {
                    return puppy_ar_race_apply(hid-100);
                }
            }
            return 1;
        }
        return 0;
    }

    if puppy_pcb_panning {
        if kind==GUI_MOUSE_MOVE {return puppy_pcb_apply_drag_move(gui_event_x(event),gui_event_y(event));}
        if kind==GUI_MOUSE_UP {puppy_pcb_panning=0;return 1;}
    }

    if puppy_pcb_box_active {
        if kind==GUI_MOUSE_MOVE {return puppy_pcb_apply_drag_move(gui_event_x(event),gui_event_y(event));}
        if kind==GUI_MOUSE_UP && gui_event_button(event)==1 {
            let x0=puppy_pcb_box_x0;let y0=puppy_pcb_box_y0;
            let x1=puppy_pcb_box_x1;let y1=puppy_pcb_box_y1;
            let additive=puppy_pcb_box_additive;
            puppy_pcb_box_active=0;
            puppy_pcb_ensure_cache(0);
            if cg_abs(x1-x0)+cg_abs(y1-y0)>=4 {
                let bx0=x0;let bx1=x1;if bx1<bx0 {bx0=x1;bx1=x0;}
                let by0=y0;let by1=y1;if by1<by0 {by0=y1;by1=y0;}
                let next=j_array();
                if additive && puppy_pcb_sel_ids {next=j_parse(puppy_pcb_sel_ids+24);}
                let i=0;let last_idx=-1;
                while i<puppy_pcb_c_pls_n {
                    let prec=puppy_pcb_c_pls+i*72;
                    let sx0=puppy_pcb_w2s_x(load64(prec));
                    let sy1=puppy_pcb_w2s_y(ph,load64(prec+8));
                    let sx1=puppy_pcb_w2s_x(load64(prec+16));
                    let sy0=puppy_pcb_w2s_y(ph,load64(prec+24));
                    if puppy_sch_rects_intersect(sx0,sy0,sx1,sy1,bx0,by0,bx1,by1) {
                        let cid=puppy_pcb_c_strs+load64(prec+56);
                        if !puppy_pcb_jarr_has(next,cid) {j_add(next,0,j_text(cid));}
                        last_idx=i;
                    }
                    i=i+1;
                }
                puppy_pcb_sel_set(next);
                puppy_pcb_sel_track=-1;puppy_pcb_sel_net_clear();
                if last_idx>=0 {
                    puppy_pcb_sel_idx=last_idx;
                    let prec=puppy_pcb_c_pls+last_idx*72;
                    let lcid=puppy_pcb_c_strs+load64(prec+56);
                    puppy_pcb3d_sel_set(1,lcid);
                    if puppy_pcb_sel_count()==1 {puppy_design_sync_electrical(cad_project_open(puppy_history+24),"component",lcid);}
                }else if !puppy_pcb_sel_ids {puppy_pcb_sel_idx=-1;puppy_pcb3d_sel_clear();}
            }else if !additive {
                puppy_pcb_sel_clear();puppy_pcb_sel_text=-1;puppy_pcb_sel_net_clear();puppy_pcb3d_sel_clear();
                if puppy_pcb_c_has_board {puppy_pcb_sel_track=puppy_pcb_find_track_cached(x0,y0,ph);}
                if puppy_pcb_sel_track>=0 {
                    let tnoff=load64(puppy_pcb_c_tracks+puppy_pcb_sel_track*56+48);
                    if tnoff>0 {
                        let tnid=puppy_pcb_c_strs+tnoff;
                        puppy_pcb_sel_net_set(tnid);
                        puppy_pcb3d_sel_set(2,tnid);
                        puppy_design_sync_electrical(cad_project_open(puppy_history+24),"net",tnid);
                    }
                }
            }
            return 1;
        }
    }

    if puppy_pcb_dragging {
        if kind==GUI_MOUSE_MOVE {return puppy_pcb_apply_drag_move(gui_event_x(event),gui_event_y(event));}
        if kind==GUI_MOUSE_UP && gui_event_button(event)==1 {
            let moved=puppy_pcb_drag_moved;
            let idx=puppy_pcb_drag_idx;
            let is_txt=puppy_pcb_drag_is_text;
            let ddx=puppy_pcb_drag_dx_um;let ddy=puppy_pcb_drag_dy_um;
            let collapse=puppy_pcb_drag_collapse;
            puppy_pcb_dragging=0;puppy_pcb_drag_dx_um=0;puppy_pcb_drag_dy_um=0;puppy_pcb_drag_collapse=0;puppy_pcb_drag_is_text=0;
            let project=cad_project_open(puppy_history+24);
            if moved && (ddx!=0 || ddy!=0) && !cad_project_is_studio(project) {
                let updated=j_parse(j_encode(project));
                let board=puppy_pcb_active_board(updated);
                let xy=m_take(16);
                if is_txt {
                    let tx=puppy_pcb_nth_row(j_get(board,"texts"),idx);
                    if tx && puppy_pcb_xy_um(j_get(tx,"at"),xy) {
                        cg_j_set(tx,"at",puppy_pcb_make_xy_json(load64(xy)+ddx,load64(xy+8)+ddy));
                        puppy_push(updated);
                    }
                }else {
                    let pl=pc_first(j_get(board,"placements"));let i=0;let changed=0;
                    while pl {
                        if i==idx || puppy_pcb_sel_has(j_string(pl,"component_id")) {
                            if puppy_pcb_xy_um(j_get(pl,"at"),xy) {
                                cg_j_set(pl,"at",puppy_pcb_make_xy_json(load64(xy)+ddx,load64(xy+8)+ddy));
                                changed=1;
                            }
                        }
                        i=i+1;pl=load64(pl+24);
                    }
                    if changed {puppy_push(updated);}
                }
            }else if !moved && collapse && !is_txt {
                let board=puppy_pcb_active_board(project);
                let pl=puppy_pcb_nth_row(j_get(board,"placements"),idx);
                if pl {puppy_pcb_sel_set_one(j_string(pl,"component_id"),idx);}
            }
            return 1;
        }
    }

    if kind==GUI_FOCUS && !gui_event_code(event) {
        puppy_pcb_dragging=0;puppy_pcb_drag_dx_um=0;puppy_pcb_drag_dy_um=0;puppy_pcb_drag_collapse=0;
        puppy_pcb_box_active=0;puppy_pcb_panning=0;return 1;
    }

    if kind==GUI_KEY_DOWN && !puppy_number_text && !puppy_search_active && !puppy_design_focus {
        let project=cad_project_open(puppy_history+24);
        let code=gui_event_code(event);let mods=gui_event_modifiers(event);
        if code==GUI_KEY_ESCAPE {
            if puppy_pcb_layers_open {puppy_pcb_layers_open=0;return 1;}
            if puppy_pcb_box_active {puppy_pcb_box_active=0;return 1;}
            if puppy_pcb_route_active {puppy_pcb_clear_route();return 1;}
            if puppy_pcb_tool!=0 {puppy_pcb_tool=0;return puppy_title(project,"Select tool");}
            if puppy_pcb_sel_count()>0 || puppy_pcb_sel_idx>=0 || puppy_pcb_sel_track>=0 || puppy_pcb_sel_text>=0 {
                puppy_pcb_sel_clear();puppy_pcb_sel_track=-1;puppy_pcb_sel_text=-1;puppy_pcb_sel_net_clear();
                puppy_pcb_hover_track=-1;puppy_pcb_hover_text=-1;puppy_pcb_hover_net_clear();
                return puppy_title(project,"Selection cleared");
            }
            puppy_pcb_open=0;puppy_toolbar_dirty=1;
            return puppy_title(project,"PCB editor closed");
        }
        if code==4 && (mods&192) && !(mods&0x303) { // Ctrl+A select all footprints
            let board=puppy_pcb_active_board(project);
            let arr=j_array();let pl=pc_first(j_get(board,"placements"));let i=0;let last_i=-1;
            while pl {
                let cid=j_string(pl,"component_id");
                if m_len(cid) {j_add(arr,0,j_text(cid));last_i=i;}
                i=i+1;pl=load64(pl+24);
            }
            puppy_pcb_sel_set(arr);
            puppy_pcb_sel_idx=last_i;puppy_pcb_sel_track=-1;
            return puppy_title(project,m_cat("Selected ",m_cat(m_int(cg_j_count(arr))," footprints")));
        }
        if !(mods&0x3c3) {
            if code==30 {puppy_pcb_tool=0;puppy_pcb_clear_route();return 1;} // 1
            if code==32 {                                                   // 3 toggle 3D PCB View
                puppy_pcb3d_enter(project);
                return puppy_title(project,"3D PCB view");
            }
            if code==23 {puppy_pcb_tool=1;puppy_pcb_clear_route();return 1;} // T
            if code==15 {
                puppy_pcb_cycle_layer(project);
                return 1;
            } // L
            if code==25 {                                                   // V
                if puppy_pcb_tool==1 && puppy_pcb_route_active && !cad_project_is_studio(project) {
                    let cur_x=puppy_pcb_snap_um(puppy_pcb_s2w_x(puppy_pointer_x-px));
                    let cur_y=puppy_pcb_snap_um(puppy_pcb_s2w_y(ph,puppy_pointer_y-py));
                    let updated=j_parse(j_encode(project));
                    let board=puppy_pcb_active_board(updated);
                    let bid=j_string(board,"id");
                    let nid="";if puppy_pcb_route_net_id {nid=puppy_pcb_route_net_id+24;}
                    let lay=puppy_pcb_active_layer_name();
                    puppy_pcb_add_track(updated,bid,nid,lay,puppy_pcb_route_x_um,puppy_pcb_route_y_um,cur_x,puppy_pcb_route_y_um,0,0);
                    puppy_pcb_add_track(updated,bid,nid,lay,cur_x,puppy_pcb_route_y_um,cur_x,cur_y,0,0);
                    puppy_pcb_add_via(updated,bid,nid,cur_x,cur_y,1000,500,0);
                    puppy_pcb_route_x_um=cur_x;puppy_pcb_route_y_um=cur_y;
                    puppy_pcb_cycle_layer(updated);
                    puppy_push(updated);
                    return puppy_title(updated,"Placed via & switched layer");
                }
                puppy_pcb_tool=2;puppy_pcb_clear_route();return 1;
            }
            if code==27 {puppy_pcb_tool=3;puppy_pcb_clear_route();return 1;} // X text tool
            if !cad_project_is_studio(project) && puppy_pcb_sel_text>=0 {
                if code==21 { // R rotate selected text +90
                    let updated=j_parse(j_encode(project));
                    let board=puppy_pcb_active_board(updated);
                    let tx=puppy_pcb_nth_row(j_get(board,"texts"),puppy_pcb_sel_text);
                    if tx {
                        let nr=puppy_pcb_norm_rot(j_integer(tx,"rotation")+90);
                        cg_j_int(tx,"rotation",nr);
                        puppy_push(updated);
                        return puppy_title(updated,m_cat("Rotated text ",m_cat(m_int(nr)," deg")));
                    }
                }
                if code==9 { // F flip text F.SilkS <-> B.SilkS
                    let updated=j_parse(j_encode(project));
                    let board=puppy_pcb_active_board(updated);
                    let tx=puppy_pcb_nth_row(j_get(board,"texts"),puppy_pcb_sel_text);
                    if tx {
                        let nl="B.SilkS";if m_eq(puppy_pcb_norm_silk_layer(j_string(tx,"layer")),"B.SilkS") {nl="F.SilkS";}
                        cg_j_text(tx,"layer",nl);
                        puppy_push(updated);
                        return puppy_title(updated,m_cat("Flipped text to ",nl));
                    }
                }
                if code==GUI_KEY_LEFT || code==GUI_KEY_RIGHT || code==GUI_KEY_UP_ARROW || code==GUI_KEY_DOWN_ARROW {
                    let ddx=0;let ddy=0;
                    if code==GUI_KEY_LEFT {ddx=-500;}
                    else if code==GUI_KEY_RIGHT {ddx=500;}
                    else if code==GUI_KEY_UP_ARROW {ddy=500;}
                    else if code==GUI_KEY_DOWN_ARROW {ddy=-500;}
                    let updated=j_parse(j_encode(project));
                    let board=puppy_pcb_active_board(updated);
                    let tx=puppy_pcb_nth_row(j_get(board,"texts"),puppy_pcb_sel_text);
                    let xy=m_take(16);
                    if tx && puppy_pcb_xy_um(j_get(tx,"at"),xy) {
                        cg_j_set(tx,"at",puppy_pcb_make_xy_json(load64(xy)+ddx,load64(xy+8)+ddy));
                        puppy_push(updated);
                        return puppy_title(updated,"Moved text");
                    }
                }
                if code==40 || code==59 { // Enter or F2 edit text
                    let board=puppy_pcb_active_board(project);
                    let tx=puppy_pcb_nth_row(j_get(board,"texts"),puppy_pcb_sel_text);
                    if tx {return puppy_pcb_text_prompt_open(project,2,0,0,puppy_pcb_sel_text,j_string(tx,"text"));}
                }
                if code==76 || code==42 { // Del/Bksp remove text
                    let updated=j_parse(j_encode(project));
                    let board=puppy_pcb_active_board(updated);
                    let tx=puppy_pcb_nth_row(j_get(board,"texts"),puppy_pcb_sel_text);
                    if tx {
                        puppy_pcb_remove_text(updated,j_string(board,"id"),j_string(tx,"id"));
                        puppy_pcb_sel_text=-1;
                        puppy_push(updated);
                        return puppy_title(updated,"Deleted silkscreen text");
                    }
                }
            }
            let has_sel=puppy_pcb_sel_count()>0 || puppy_pcb_sel_idx>=0;
            if code==21 && !cad_project_is_studio(project) && has_sel { // R rotate all selected
                let updated=j_parse(j_encode(project));
                let board=puppy_pcb_active_board(updated);
                let pl=pc_first(j_get(board,"placements"));let i=0;let cnt=0;let last_nr=0;
                while pl {
                    let match=puppy_pcb_sel_has(j_string(pl,"component_id")) || (i==puppy_pcb_sel_idx && !puppy_pcb_sel_ids);
                    if match {
                        last_nr=puppy_pcb_norm_rot(j_integer(pl,"rotation")+90);
                        cg_j_int(pl,"rotation",last_nr);
                        cnt=cnt+1;
                    }
                    i=i+1;pl=load64(pl+24);
                }
                if cnt {
                    puppy_push(updated);
                    if cnt>1 {return puppy_title(updated,m_cat("Rotated ",m_cat(m_int(cnt)," footprints")));}
                    return puppy_title(updated,m_cat("Rotated footprint ",m_cat(m_int(last_nr)," deg")));
                }
            }
            if code==9 && !cad_project_is_studio(project) && has_sel {  // F flip all selected
                let updated=j_parse(j_encode(project));
                let board=puppy_pcb_active_board(updated);
                let pl=pc_first(j_get(board,"placements"));let i=0;let cnt=0;let last_s="back";
                while pl {
                    let match=puppy_pcb_sel_has(j_string(pl,"component_id")) || (i==puppy_pcb_sel_idx && !puppy_pcb_sel_ids);
                    if match {
                        last_s="back";if m_eq(j_string(pl,"side"),"back") {last_s="front";}
                        cg_j_text(pl,"side",last_s);
                        cnt=cnt+1;
                    }
                    i=i+1;pl=load64(pl+24);
                }
                if cnt {
                    puppy_push(updated);
                    if cnt>1 {return puppy_title(updated,m_cat("Flipped ",m_cat(m_int(cnt)," footprints")));}
                    return puppy_title(updated,m_cat("Flipped footprint to ",last_s));
                }
            }
            if !cad_project_is_studio(project) && has_sel && (code==GUI_KEY_LEFT || code==GUI_KEY_RIGHT || code==GUI_KEY_UP_ARROW || code==GUI_KEY_DOWN_ARROW) {
                let ddx=0;let ddy=0;
                if code==GUI_KEY_LEFT {ddx=-500;}
                else if code==GUI_KEY_RIGHT {ddx=500;}
                else if code==GUI_KEY_UP_ARROW {ddy=500;}
                else if code==GUI_KEY_DOWN_ARROW {ddy=-500;}
                let updated=j_parse(j_encode(project));
                let board=puppy_pcb_active_board(updated);
                let xy=m_take(16);
                let pl=pc_first(j_get(board,"placements"));let i=0;let cnt=0;
                while pl {
                    let match=puppy_pcb_sel_has(j_string(pl,"component_id")) || (i==puppy_pcb_sel_idx && !puppy_pcb_sel_ids);
                    if match && puppy_pcb_xy_um(j_get(pl,"at"),xy) {
                        cg_j_set(pl,"at",puppy_pcb_make_xy_json(load64(xy)+ddx,load64(xy+8)+ddy));
                        cnt=cnt+1;
                    }
                    i=i+1;pl=load64(pl+24);
                }
                if cnt {
                    puppy_push(updated);
                    if cnt>1 {return puppy_title(updated,m_cat("Moved ",m_cat(m_int(cnt)," footprints")));}
                    return puppy_title(updated,"Moved footprint");
                }
            }
            if (code==76 || code==42) && !cad_project_is_studio(project) && puppy_pcb_sel_track>=0 { // Del/Bksp
                let updated=j_parse(j_encode(project));
                let board=puppy_pcb_active_board(updated);
                let tr=puppy_pcb_nth_row(j_get(board,"tracks"),puppy_pcb_sel_track);
                if tr {
                    puppy_pcb_remove_track(updated,j_string(board,"id"),j_string(tr,"id"));
                    puppy_pcb_sel_track=-1;
                    puppy_push(updated);
                    return puppy_title(updated,"Deleted track");
                }
            }
        }
    }

    let mx=puppy_pointer_x;let my=puppy_pointer_y;
    if kind==GUI_MOUSE_MOVE {return puppy_pcb_apply_hover_move(mx,my);}

    if kind==GUI_WHEEL && mx>=px && mx<px+pw && my>=py && my<py+ph {
        let lx=mx-px;let ly=my-py;
        let wx=puppy_pcb_s2w_x(lx);let wy=puppy_pcb_s2w_y(ph,ly);
        let rem=gui_event_dy(event);
        if rem>32 {rem=32;}
        if rem<-32 {rem=-32;}
        let nz=puppy_pcb_zoom;
        while rem>0 {
            let step=puppy_limit(nz/6,40,8000);
            nz=puppy_limit(nz+step,100,45000);
            rem=rem-1;
        }
        while rem<0 {
            let step=puppy_limit(nz/7,40,8000);
            nz=puppy_limit(nz-step,100,45000);
            rem=rem+1;
        }
        if nz!=puppy_pcb_zoom {
            puppy_pcb_zoom=nz;
            puppy_pcb_pan_x_um=wx-(lx*100000)/nz;
            puppy_pcb_pan_y_um=wy-(((ph-26)-ly)*100000)/nz;
        }
        return 1;
    }

    if kind==GUI_MOUSE_DOWN && mx>=px && mx<px+pw && my>=py && my<py+ph {
        puppy_design_focus=0;
        let project=cad_project_open(puppy_history+24);
        let lx=mx-px;let ly=my-py;let btn=gui_event_button(event);
        if (btn==2 || btn==3) && ly>=41 && ly<ph-26 {
            puppy_pcb_panning=1;puppy_pcb_pan_sx=lx;puppy_pcb_pan_sy=ly;return 1;
        }
        if btn!=1 {return 1;}
        let hid=puppy_pcb_hit_id(project,lx,ly,pw,ph);
        if hid==1 {puppy_pcb_tool=0;puppy_pcb_clear_route();return 1;}
        if hid==2 {puppy_pcb_tool=1;puppy_pcb_clear_route();return 1;}
        if hid==3 {puppy_pcb_tool=2;puppy_pcb_clear_route();return 1;}
        if hid==7 {puppy_pcb_tool=3;puppy_pcb_clear_route();return 1;}
        if hid==4 {
            puppy_pcb_cycle_layer(project);
            return 1;
        }
        if hid==5 {
            puppy_pcb3d_enter(project);
            return puppy_title(project,"3D PCB view");
        }
        if hid==6 {puppy_pcb_layers_open=!puppy_pcb_layers_open;return 1;}
        if hid>=60 && hid<=83 {return puppy_pcb_layers_click(project,hid);}
        if hid==26 && !cad_project_is_studio(project) {
            let board=puppy_pcb_active_board(project);
            if !board {return 1;}
            let p_c=puppy_ar_race_pref_cols;let p_r=puppy_ar_race_pref_rows;
            puppy_ar_race_start_ex(j_string(board,"id"),0,0,0,p_c*p_r,p_c,p_r);
            return puppy_title(project,m_cat("Auto-route race (",m_cat(m_int(p_c),m_cat("x",m_cat(m_int(p_r),")")))));
        }
        if hid==25 && !cad_project_is_studio(project) {
            return puppy_pcb_sync_to_3d_ui(project,"");
        }
        if hid==20 && !cad_project_is_studio(project) {
            let updated=j_parse(j_encode(project));
            let board=puppy_pcb_active_board(updated);
            if !board {
                puppy_pcb_generate(updated,"board-1","Main PCB",0,0,0,0,1,0);
            }else {
                puppy_pcb_auto_route(updated,j_string(board,"id"));
            }
            puppy_push(updated);
            puppy_pcb_fit_pending=1;
            return puppy_title(updated,"Auto-routed PCB");
        }
        if hid==21 {puppy_pcb_fit_now(project,pw,ph);return 1;}
        if hid==22 {puppy_pcb_open=0;puppy_netlist_open_item(project,0,"");return puppy_title(project,"Circuit opened");}
        if hid==24 {puppy_pcb_open=0;puppy_toolbar_dirty=1;return puppy_title(project,"Returned to 3D");}
        if hid==30 {puppy_pcb_open=0;puppy_netlist_open_item(project,2,"");return puppy_title(project,"ERC / DRC inspector");}

        if ly>=41 && ly<ph-26 {
            let board=puppy_pcb_active_board(project);
            if !board {return 1;}
            let bid=j_string(board,"id");

            if puppy_pcb_tool==2 && !cad_project_is_studio(project) {
                let wx=puppy_pcb_snap_um(puppy_pcb_s2w_x(lx));
                let wy=puppy_pcb_snap_um(puppy_pcb_s2w_y(ph,ly));
                let updated=j_parse(j_encode(project));
                puppy_pcb_add_via(updated,bid,"",wx,wy,1000,500,0);
                puppy_push(updated);
                return puppy_title(updated,"Placed via");
            }

            if puppy_pcb_tool==3 && !cad_project_is_studio(project) {
                let wx=puppy_pcb_snap_um(puppy_pcb_s2w_x(lx));
                let wy=puppy_pcb_snap_um(puppy_pcb_s2w_y(ph,ly));
                return puppy_pcb_text_prompt_open(project,1,wx,wy,-1,"");
            }

            if puppy_pcb_tool==1 && !cad_project_is_studio(project) {
                let pinfo=m_take(32);
                let hit_pad=puppy_pcb_find_pad_under(project,lx,ly,ph,0,pinfo);
                let tx=puppy_pcb_snap_um(puppy_pcb_s2w_x(lx));
                let ty=puppy_pcb_snap_um(puppy_pcb_s2w_y(ph,ly));
                let pad_nid="";
                if hit_pad {
                    tx=load64(pinfo);ty=load64(pinfo+8);
                    pad_nid=load64(pinfo+16);
                }
                if !puppy_pcb_route_active {
                    puppy_pcb_clear_route();
                    puppy_pcb_route_active=1;
                    puppy_pcb_route_x_um=tx;puppy_pcb_route_y_um=ty;
                    if m_len(pad_nid) {puppy_pcb_route_net_id=puppy_snapshot(pad_nid);}
                    return 1;
                }
                let nid="";if puppy_pcb_route_net_id {nid=puppy_pcb_route_net_id+24;}
                if !m_len(nid) && m_len(pad_nid) {nid=pad_nid;}
                let updated=j_parse(j_encode(project));
                let lay=puppy_pcb_active_layer_name();
                puppy_pcb_add_track(updated,bid,nid,lay,puppy_pcb_route_x_um,puppy_pcb_route_y_um,tx,puppy_pcb_route_y_um,0,0);
                puppy_pcb_add_track(updated,bid,nid,lay,tx,puppy_pcb_route_y_um,tx,ty,0,0);
                puppy_push(updated);
                if hit_pad {puppy_pcb_clear_route();}
                else {puppy_pcb_route_x_um=tx;puppy_pcb_route_y_um=ty;}
                return puppy_title(updated,"Routed track segment");
            }

            // Select / marquee box / drag footprint(s) or text or select track
            puppy_pcb_ensure_cache(project);
            let pidx=puppy_pcb_find_pl_cached(lx,ly,ph);
            let txidx=-1;
            if pidx<0 {txidx=puppy_pcb_find_text_cached(lx,ly,ph);}
            let shift=(gui_event_modifiers(event)&3)!=0;
            if pidx>=0 && !puppy_pcb_route_active && (puppy_pcb_tool==0 || puppy_pcb_tool==1) {
                puppy_pcb_sel_track=-1;puppy_pcb_sel_text=-1;puppy_pcb_sel_net_clear();
                let pl=puppy_pcb_nth_row(j_get(board,"placements"),pidx);
                let xy=m_take(16);
                if pl {
                    let cid=j_string(pl,"component_id");
                    if shift {
                        puppy_pcb_sel_toggle(cid,pidx);
                        puppy_pcb3d_sel_set(1,cid);
                        return 1;
                    }
                    if puppy_pcb_sel_has(cid) && puppy_pcb_sel_count()>1 {
                        puppy_pcb_drag_collapse=1;
                        puppy_pcb_sel_idx=pidx;
                    }else {
                        puppy_pcb_sel_set_one(cid,pidx);
                        puppy_pcb_drag_collapse=0;
                        puppy_pcb3d_sel_set(1,cid);
                        puppy_design_sync_electrical(project,"component",cid);
                    }
                    if puppy_pcb_xy_um(j_get(pl,"at"),xy) {
                        puppy_pcb_dragging=1;puppy_pcb_drag_idx=pidx;puppy_pcb_drag_is_text=0;
                        puppy_pcb_drag_start_mx=lx;puppy_pcb_drag_start_my=ly;
                        puppy_pcb_drag_orig_x=load64(xy);puppy_pcb_drag_orig_y=load64(xy+8);
                        puppy_pcb_drag_dx_um=0;puppy_pcb_drag_dy_um=0;
                        puppy_pcb_drag_moved=0;
                    }
                }
            }else if txidx>=0 && !puppy_pcb_route_active && puppy_pcb_tool==0 {
                puppy_pcb_sel_clear();puppy_pcb_sel_track=-1;puppy_pcb_sel_net_clear();puppy_pcb3d_sel_clear();
                puppy_pcb_sel_text=txidx;
                let tx=puppy_pcb_nth_row(j_get(board,"texts"),txidx);
                let xy=m_take(16);
                if tx && puppy_pcb_xy_um(j_get(tx,"at"),xy) {
                    puppy_pcb_dragging=1;puppy_pcb_drag_idx=txidx;puppy_pcb_drag_is_text=1;
                    puppy_pcb_drag_start_mx=lx;puppy_pcb_drag_start_my=ly;
                    puppy_pcb_drag_orig_x=load64(xy);puppy_pcb_drag_orig_y=load64(xy+8);
                    puppy_pcb_drag_dx_um=0;puppy_pcb_drag_dy_um=0;
                    puppy_pcb_drag_moved=0;
                }
            }else if pidx<0 {
                puppy_pcb_sel_text=-1;
                puppy_pcb_box_active=1;
                puppy_pcb_box_x0=lx;puppy_pcb_box_y0=ly;
                puppy_pcb_box_x1=lx;puppy_pcb_box_y1=ly;
                puppy_pcb_box_additive=shift;
            }
        }
        return 1;
    }
    return 0;
}
