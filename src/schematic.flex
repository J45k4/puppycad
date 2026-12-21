// Native full-viewport Circuit / Schematic Editor & automatic generator from Netlist.
// Persists sheets under top-level `project.electrical.sheets` compatible with
// studio/pcad-schematic-print.flex and tests/fixtures/sensor-unit.pcad.

global puppy_sch_open=0;
global puppy_sch_sheet_idx=0;
global puppy_sch_inspector_open=1;
global puppy_sch_cx0=0;
global puppy_sch_cy0=41;
global puppy_sch_tool=0;            // 0 = Select/Move, 1 = Wire, 2 = No-Connect
global puppy_sch_sel_sym_idx=-1;
global puppy_sch_sel_ids=0;         // puppy_snapshot of JSON array of selected placement ids
global puppy_sch_hover=0;
global puppy_sch_hover_pin_sym=-1;
global puppy_sch_hover_pin_idx=-1;
global puppy_sch_wire_from_sym=-1;
global puppy_sch_wire_from_pin=-1;
global puppy_sch_dragging=0;
global puppy_sch_drag_sym_idx=-1;
global puppy_sch_drag_start_mx=0;
global puppy_sch_drag_start_my=0;
global puppy_sch_drag_orig_x=0;
global puppy_sch_drag_orig_y=0;
global puppy_sch_drag_dx=0;
global puppy_sch_drag_dy=0;
global puppy_sch_drag_moved=0;
global puppy_sch_drag_collapse=0;
global puppy_sch_box_active=0;
global puppy_sch_box_x0=0;
global puppy_sch_box_y0=0;
global puppy_sch_box_x1=0;
global puppy_sch_box_y1=0;
global puppy_sch_box_additive=0;
global puppy_sch_panning=0;
global puppy_sch_pan_sx=0;
global puppy_sch_pan_sy=0;
global puppy_sch_pan_x=-40;
global puppy_sch_pan_y=-40;
global puppy_sch_zoom=100;
global puppy_sch_tex=0;
global puppy_sch_tex_w=0;
global puppy_sch_tex_h=0;
global puppy_sch_chrome_tex=0;
global puppy_sch_chrome_pw=0;
global puppy_sch_chrome_ph=0;
global puppy_sch_chrome_gen=-1;
global puppy_sch_chrome_insp=-1;
global puppy_sch_chrome_tab=-1;
global puppy_sch_chrome_sel=-1;
global puppy_sch_chrome_scr=-1;
global puppy_sch_chrome_dscr=-1;
global puppy_sch_chrome_tool=-1;
global puppy_sch_chrome_hov=-1;
global puppy_sch_chrome_studio=-1;
global puppy_sch_ftr_tex=0;
global puppy_sch_ftr_pw=0;
global puppy_sch_ftr_gen=-1;
global puppy_sch_ftr_tool=-1;
global puppy_sch_ftr_zoom=-1;
global puppy_sch_ftr_wf=-2;
global puppy_sch_ftr_sver=-1;
global puppy_sch_ftr_sidx=-2;
global puppy_sch_ftr_errs=-1;
global puppy_sch_ftr_warns=-1;
global puppy_sch_sel_ver=0;
global puppy_sch_sync_pending=0;
global puppy_sch_fit_pending=0;

// Persistent document-generation flat cache for fast Circuit pan/zoom/drag/hover
global puppy_sch_c_gen=-1;
global puppy_sch_c_sidx=-1;
global puppy_sch_c_is_studio=0;
global puppy_sch_c_errs=0;
global puppy_sch_c_warns=0;
global puppy_sch_c_syms=0;
global puppy_sch_c_syms_n=0;
global puppy_sch_c_syms_bytes=0;
global puppy_sch_c_pins=0;
global puppy_sch_c_pins_n=0;
global puppy_sch_c_pins_bytes=0;
global puppy_sch_c_wires=0;
global puppy_sch_c_wires_n=0;
global puppy_sch_c_wires_bytes=0;
global puppy_sch_c_strs=0;
global puppy_sch_c_strs_bytes=0;

// Cached inspector highlight target
global puppy_sch_hi_gen=-1;
global puppy_sch_hi_tab=-1;
global puppy_sch_hi_sel=-1;
global puppy_sch_hi_insp=-1;
global puppy_sch_hi_net_id=0;
global puppy_sch_hi_comp_id=0;
global puppy_sch_hi_is_err=0;

fn puppy_sch_sel_clear() {
    puppy_sch_sel_sym_idx=-1;
    if puppy_sch_sel_ids {
        puppy_drop(puppy_sch_sel_ids);
        puppy_sch_sel_ids=0;
    }
    puppy_sch_sel_ver=puppy_sch_sel_ver+1;
    return 1;
}

fn puppy_sch_sel_count() {
    if !puppy_sch_sel_ids {return 0;}
    return cg_j_count(j_parse(puppy_sch_sel_ids+24));
}

fn puppy_sch_jarr_has(arr,sid) {
    if !arr || !sid || !m_len(sid) {return 0;}
    let row=pc_first(arr);
    while row {
        if m_eq(j_value(row),sid) {return 1;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_sch_sel_has(sid) {
    if !puppy_sch_sel_ids || !sid || !m_len(sid) {return 0;}
    return puppy_sch_jarr_has(j_parse(puppy_sch_sel_ids+24),sid);
}

fn puppy_sch_sel_set(arr) {
    let encoded=0;
    if arr && cg_j_count(arr) {encoded=j_encode(arr);}
    if puppy_sch_sel_ids {
        puppy_drop(puppy_sch_sel_ids);
        puppy_sch_sel_ids=0;
    }
    if encoded {puppy_sch_sel_ids=puppy_snapshot(encoded);}
    puppy_sch_sel_ver=puppy_sch_sel_ver+1;
    return 1;
}

fn puppy_sch_sel_set_one(sid,idx) {
    if !sid || !m_len(sid) {return puppy_sch_sel_clear();}
    let arr=j_array();j_add(arr,0,j_text(sid));
    puppy_sch_sel_set(arr);
    puppy_sch_sel_sym_idx=idx;
    return 1;
}

fn puppy_sch_sel_toggle(sid,idx) {
    if !sid || !m_len(sid) {return 0;}
    let next=j_array();
    let had=0;
    if puppy_sch_sel_ids {
        let row=pc_first(j_parse(puppy_sch_sel_ids+24));
        while row {
            let v=j_value(row);
            if m_eq(v,sid) {had=1;}
            else if m_len(v) {j_add(next,0,j_text(v));}
            row=load64(row+24);
        }
    }
    if !had {j_add(next,0,j_text(sid));}
    puppy_sch_sel_set(next);
    if !had {puppy_sch_sel_sym_idx=idx;}
    else if !puppy_sch_sel_ids {puppy_sch_sel_sym_idx=-1;}
    else if puppy_sch_sel_sym_idx==idx {puppy_sch_sel_sym_idx=-1;}
    return 1;
}

fn puppy_sch_rects_intersect(ax0,ay0,ax1,ay1,bx0,by0,bx1,by1) {
    let a0=ax0;let a1=ax1;if a1<a0 {a0=ax1;a1=ax0;}
    let a2=ay0;let a3=ay1;if a3<a2 {a2=ay1;a3=ay0;}
    let b0=bx0;let b1=bx1;if b1<b0 {b0=bx1;b1=bx0;}
    let b2=by0;let b3=by1;if b3<b2 {b2=by1;b3=by0;}
    return a0<=b1 && a1>=b0 && a2<=b3 && a3>=b2;
}

fn puppy_sch_draw_marquee_rect(rgb,w,h,cx0,cy0,cx1,cy1,x0,y0,x1,y1) {
    let bx0=x0;let bx1=x1;if bx1<bx0 {bx0=x1;bx1=x0;}
    let by0=y0;let by1=y1;if by1<by0 {by0=y1;by1=y0;}
    let ix0=puppy_limit(bx0,cx0,cx1);let ix1=puppy_limit(bx1+1,cx0,cx1);
    let iy0=puppy_limit(by0,cy0,cy1);let iy1=puppy_limit(by1+1,cy0,cy1);
    if ix1<=ix0 || iy1<=iy0 {return 0;}
    let py=iy0;
    while py<iy1 {
        let px=ix0;
        while px<ix1 {
            let p=rgb+(py*w+px)*4;
            store8(p,(load8(p)*4+88)/5);
            store8(p+1,(load8(p+1)*4+214)/5);
            store8(p+2,(load8(p+2)*4+178)/5);
            store8(p+3,255);
            px=px+1;
        }
        py=py+1;
    }
    puppy_sch_line(rgb,w,h,cx0,cy0,cx1,cy1,bx0,by0,bx1,by0,1,132,236,200);
    puppy_sch_line(rgb,w,h,cx0,cy0,cx1,cy1,bx1,by0,bx1,by1,1,132,236,200);
    puppy_sch_line(rgb,w,h,cx0,cy0,cx1,cy1,bx1,by1,bx0,by1,1,132,236,200);
    puppy_sch_line(rgb,w,h,cx0,cy0,cx1,cy1,bx0,by1,bx0,by0,1,132,236,200);
    return 1;
}

fn puppy_sch_draw_marquee(rgb,w,h,cy0,cy1,x0,y0,x1,y1) {
    return puppy_sch_draw_marquee_rect(rgb,w,h,0,cy0,w,cy1,x0,y0,x1,y1);
}

fn puppy_sch_close_resources() {
    puppy_sch_open=0;
    puppy_sch_hover=0;
    puppy_sch_dragging=0;
    puppy_sch_drag_dx=0;puppy_sch_drag_dy=0;
    puppy_sch_drag_collapse=0;
    puppy_sch_box_active=0;
    puppy_sch_panning=0;
    puppy_sch_wire_from_sym=-1;
    puppy_sch_wire_from_pin=-1;
    puppy_sch_sel_clear();
    puppy_sch_cache_free();
    return 1;
}

fn puppy_sch_available(project) {
    return project && !puppy_sheet_scene && !puppy_reader_report && !puppy_history_rows;
}

fn puppy_sch_rect(out) {
    let window=load64(puppy_device);
    let w=gui_width(window);let h=gui_height(window);
    let lx=puppy_panel_resize_width(puppy_panel_resize_kind());
    let pw=w-lx;let ph=h-76;
    store64(out,lx);store64(out+8,76);store64(out+16,pw);store64(out+24,ph);
    return pw>320 && ph>=160;
}

// --- Schema & Symbol Classification Helpers ---
fn puppy_sch_sheets(elec) {
    return puppy_netlist_arr(elec,"sheets");
}

fn puppy_sch_ensure_sheets(doc) {
    let elec=puppy_netlist_ensure(doc);
    let sh=j_get(elec,"sheets");
    if !sh || j_kind(sh)!=3 {
        sh=j_array();cg_j_set(elec,"sheets",sh);
    }
    return sh;
}

fn puppy_sch_find_sheet(elec,wanted) {
    let sh=puppy_sch_sheets(elec);
    if !sh {return 0;}
    if !wanted || !m_len(wanted) {return pc_first(sh);}
    let s=pc_first(sh);
    while s {
        if m_eq(j_string(s,"id"),wanted) || m_eq(j_string(s,"name"),wanted) {return s;}
        s=load64(s+24);
    }
    return 0;
}

fn puppy_sch_active_sheet(project) {
    let elec=puppy_netlist_electrical(project);
    let sh=puppy_sch_sheets(elec);
    let n=cg_j_count(sh);
    if !n {return 0;}
    if puppy_sch_sheet_idx<0 || puppy_sch_sheet_idx>=n {puppy_sch_sheet_idx=0;}
    let s=pc_first(sh);let i=0;
    while s && i<puppy_sch_sheet_idx {s=load64(s+24);i=i+1;}
    return s;
}

fn puppy_sch_find_placement_by_comp(sheet,comp_id) {
    let row=pc_first(j_get(sheet,"placements"));
    while row {
        if m_eq(j_string(row,"component_id"),comp_id) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_sch_find_placement_by_id(sheet,sym_id) {
    let row=pc_first(j_get(sheet,"placements"));
    while row {
        if m_eq(j_string(row,"id"),sym_id) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_sch_norm_rot(rot) {
    let r=rot%360;
    if r<0 {r=r+360;}
    if r>=45 && r<135 {return 90;}
    if r>=135 && r<225 {return 180;}
    if r>=225 && r<315 {return 270;}
    return 0;
}

fn puppy_sch_snap(v) {
    if v>=0 {return ((v+10)/20)*20;}
    return -(((-v+10)/20)*20);
}

fn puppy_sch_infer_symbol(comp,placement) {
    let exp="";
    if placement {exp=j_string(placement,"symbol");}
    if !m_len(exp) && comp {exp=j_string(comp,"symbol");}
    let pt=cg_j_count(j_get(comp,"pins"));
    if m_eq(exp,"ic") {return "ic";}
    if m_eq(exp,"connector") {return "connector";}
    if m_len(exp) && pt==2 {
        if m_eq(exp,"resistor") || m_eq(exp,"capacitor") || m_eq(exp,"diode")
            || m_eq(exp,"led") || m_eq(exp,"inductor") || m_eq(exp,"voltage") {
            return exp;
        }
    }
    let ref=j_string(comp,"reference");
    let n=m_len(ref);
    let c0=0;let c1=0;
    if n>=1 {c0=load8(ref);}
    if n>=2 {c1=load8(ref+1);}
    if n>=3 && m_eq(m_slice(ref,3),"LED") {
        if pt==2 {return "led";}
    }
    if n>=2 && (m_eq(m_slice(ref,2),"CN") || m_eq(m_slice(ref,2),"BT")) {
        if c0==67 {return "connector";}
        if pt==2 {return "voltage";}
    }
    if c0==74 || c0==80 {return "connector";} // J*, P*
    if pt==2 {
        if c0==82 && (c1>=48 && c1<=57) {return "resistor";}  // R1..
        if c0==67 && (c1>=48 && c1<=57) {return "capacitor";} // C1..
        if c0==68 && (c1>=48 && c1<=57) {
            let val=j_string(comp,"value");
            if m_len(val)>=3 && m_eq(m_slice(val,3),"LED") {return "led";}
            return "diode";
        }
        if c0==76 && (c1>=48 && c1<=57) {return "inductor";}  // L1..
        if c0==86 && (c1>=48 && c1<=57) {return "voltage";}   // V1..
    }
    return "ic";
}

fn puppy_sch_has_power_out(comp) {
    let p=pc_first(j_get(comp,"pins"));
    while p {
        if m_eq(j_string(p,"role"),"power_out") {return 1;}
        p=load64(p+24);
    }
    return 0;
}

fn puppy_sch_is_gnd_net(name) {
    return m_eq(name,"GND") || m_eq(name,"VSS") || m_eq(name,"AGND") || m_eq(name,"DGND") || m_eq(name,"PGND");
}

// --- Auto-Generation & Schematic Authoring Operations ---
fn puppy_sch_add_sheet_links(elec,sheet,net,sym_map) {
    let nid=j_string(net,"id");
    let ends=j_get(net,"endpoints");
    let prev_sym="";let prev_pin="";let idx=1;
    let conns=j_get(sheet,"connections");
    let ep=pc_first(ends);
    while ep {
        let cid=j_string(ep,"component_id");
        let pid=j_string(ep,"pin_id");
        let sid=j_string(sym_map,cid);
        if m_len(sid) {
            if m_len(prev_sym) {
                let link=j_object();
                cg_j_text(link,"id",m_cat(nid,m_cat("-",m_int(idx))));
                let pair=j_array();
                let ea=j_object();cg_j_text(ea,"symbol_id",prev_sym);cg_j_text(ea,"pin_id",prev_pin);
                let eb=j_object();cg_j_text(eb,"symbol_id",sid);cg_j_text(eb,"pin_id",pid);
                j_add(pair,0,ea);j_add(pair,0,eb);
                j_add(link,"ends",pair);
                j_add(link,"bends",j_array());
                j_add(conns,0,link);
                idx=idx+1;
            }
            prev_sym=sid;prev_pin=pid;
        }
        ep=load64(ep+24);
    }
    return 1;
}

fn puppy_sch_build_layout(elec,target) {
    let comps=puppy_netlist_arr(elec,"components");
    let nets=puppy_netlist_arr(elec,"nets");

    // Bucket components into signal-flow columns: Sources/Connectors -> ICs -> Passives/Loads
    let col0=cg_array();let col1=cg_array();let col2=cg_array();
    let comp=pc_first(comps);
    while comp {
        let sym=puppy_sch_infer_symbol(comp,0);
        if m_eq(sym,"voltage") || m_eq(sym,"connector") || puppy_sch_has_power_out(comp) {
            cg_push(col0,comp);
        }else if m_eq(sym,"ic") || cg_j_count(j_get(comp,"pins"))>=3 {
            cg_push(col1,comp);
        }else {
            cg_push(col2,comp);
        }
        comp=load64(comp+24);
    }

    let buckets=cg_array();
    if cg_count(col0)>0 {cg_push(buckets,col0);}
    if cg_count(col1)>0 {cg_push(buckets,col1);}
    if cg_count(col2)>0 {cg_push(buckets,col2);}

    let placements=j_array();
    let sym_map=j_object();
    let wh=m_take(16);
    let col_x=180;
    let bi=0;
    while bi<cg_count(buckets) {
        let list=cg_at(buckets,bi);
        let cnt=cg_count(list);
        let cur_x=col_x;
        let cur_top=60;
        let step_x=360;
        if bi<=1 {step_x=540;}
        let i=0;
        while i<cnt {
            let c=cg_at(list,i);
            let cid=j_string(c,"id");
            let sid=m_cat("sym-",cid);
            let sym=puppy_sch_infer_symbol(c,0);
            puppy_sch_symbol_bounds(c,sym,0,wh);
            let bh=load64(wh+8);
            if cur_top>60 && cur_top+bh>1060 {
                cur_x=cur_x+step_x;
                cur_top=60;
            }
            let px=puppy_sch_snap(cur_x);
            let py=puppy_sch_snap(cur_top+bh/2+20);
            cur_top=cur_top+bh+130;
            let pl=j_object();
            cg_j_text(pl,"id",sid);
            cg_j_text(pl,"component_id",cid);
            cg_j_int(pl,"x",px);
            cg_j_int(pl,"y",py);
            cg_j_int(pl,"rotation",0);
            cg_j_text(pl,"symbol",sym);
            j_add(placements,0,pl);
            cg_j_text(sym_map,cid,sid);
            i=i+1;
        }
        col_x=cur_x+step_x+40;
        bi=bi+1;
    }

    cg_j_set(target,"placements",placements);
    cg_j_set(target,"connections",j_array());
    cg_j_set(target,"notes",j_array());

    // Add orthogonal wire connections for every non-power signal net
    let net=pc_first(nets);
    while net {
        if !puppy_netlist_net_is_power(elec,net) {
            puppy_sch_add_sheet_links(elec,target,net,sym_map);
        }
        net=load64(net+24);
    }
    return 1;
}

fn puppy_sch_display_sheet(project) {
    let sh=puppy_sch_active_sheet(project);
    if sh {return sh;}
    let elec=puppy_netlist_electrical(project);
    if !elec || !pc_first(puppy_netlist_arr(elec,"components")) {return 0;}
    let virt=j_object();
    cg_j_text(virt,"id","sheet-preview");
    cg_j_text(virt,"name","Main Schematic");
    cg_j_text(virt,"mode","preview");
    puppy_sch_build_layout(elec,virt);
    return virt;
}

fn puppy_sch_generate(doc,sheet_id,sheet_name,out_id_ptr) {
    let elec=puppy_netlist_ensure(doc);
    let sheets=puppy_sch_ensure_sheets(doc);
    let target=0;
    if sheet_id && m_len(sheet_id) {target=puppy_sch_find_sheet(elec,sheet_id);}
    else if !sheet_name || !m_len(sheet_name) {target=pc_first(sheets);}

    if !target {
        let fid=sheet_id;
        if !fid || !m_len(fid) {fid=puppy_netlist_next_id(sheets,"sheet-");}
        target=j_object();
        cg_j_text(target,"id",fid);
        j_add(sheets,0,target);
    }
    let final_name=sheet_name;
    if !final_name || !m_len(final_name) {final_name=j_string(target,"name");}
    if !m_len(final_name) {final_name="Main Schematic";}
    cg_j_text(target,"name",final_name);
    cg_j_text(target,"mode","editable");

    puppy_sch_build_layout(elec,target);
    if out_id_ptr {store64(out_id_ptr,j_string(target,"id"));}
    return 1;
}

fn puppy_sch_sync_wire_symbols(doc,sheet,cid1,cid2) {
    if !sheet {return 0;}
    let elec=puppy_netlist_electrical(doc);
    // A single sheet represents the whole circuit. Detail sheets share the netlist
    // but wiring one of them must not import symbols from the others.
    let single=cg_j_count(puppy_sch_sheets(elec))==1;
    let pls=j_get(sheet,"placements");
    if !pls || j_kind(pls)!=3 {pls=j_array();cg_j_set(sheet,"placements",pls);}
    let max_x=140;let p=pc_first(pls);
    while p {
        let px=j_integer(p,"x");
        if px+260>max_x {max_x=px+260;}
        p=load64(p+24);
    }
    let y=120;
    let c=pc_first(puppy_netlist_arr(elec,"components"));
    while c {
        let cid=j_string(c,"id");
        if (single || m_eq(cid,cid1) || m_eq(cid,cid2)) && !puppy_sch_find_placement_by_comp(sheet,cid) {
            let pl=j_object();
            cg_j_text(pl,"id",m_cat("sym-",cid));
            cg_j_text(pl,"component_id",cid);
            cg_j_int(pl,"x",puppy_sch_snap(max_x));
            cg_j_int(pl,"y",puppy_sch_snap(y));
            cg_j_int(pl,"rotation",0);
            cg_j_text(pl,"symbol",puppy_sch_infer_symbol(c,0));
            j_add(pls,0,pl);
            y=y+180;
            if y>660 {y=120;max_x=max_x+260;}
        }
        c=load64(c+24);
    }
    return 1;
}

fn puppy_sch_ensure_editable_sheet(doc,sheet_w) {
    let sheets=puppy_sch_ensure_sheets(doc);
    let elec=puppy_netlist_electrical(doc);
    let sheet=puppy_sch_find_sheet(elec,sheet_w);
    if !sheet {
        if !pc_first(sheets) {
            if !puppy_sch_generate(doc,"sheet-1","Main Schematic",0) {return 0;}
            sheet=pc_first(sheets);
        }else if sheet_w && m_len(sheet_w) {
            cg_fail(m_cat("Schematic sheet not found: ",sheet_w));return 0;
        }else {
            sheet=pc_first(sheets);
        }
    }
    return sheet;
}

fn puppy_sch_place_symbol(doc,sheet_w,comp_w,x,y,rot,symbol,has_rot,out_id_ptr) {
    let elec=puppy_netlist_electrical(doc);
    let comp=puppy_netlist_find_component(elec,comp_w);
    if !comp {cg_fail(m_cat("Component not found: ",comp_w));return 0;}
    let sheet=puppy_sch_ensure_editable_sheet(doc,sheet_w);
    if !sheet {return 0;}
    let pls=j_get(sheet,"placements");
    if !pls || j_kind(pls)!=3 {pls=j_array();cg_j_set(sheet,"placements",pls);}
    let cid=j_string(comp,"id");
    let pl=puppy_sch_find_placement_by_comp(sheet,cid);
    if !pl {
        pl=j_object();
        cg_j_text(pl,"id",m_cat("sym-",cid));
        cg_j_text(pl,"component_id",cid);
        j_add(pls,0,pl);
    }
    cg_j_int(pl,"x",puppy_sch_snap(x));
    cg_j_int(pl,"y",puppy_sch_snap(y));
    if has_rot {cg_j_int(pl,"rotation",puppy_sch_norm_rot(rot));}
    else if !j_get(pl,"rotation") {cg_j_int(pl,"rotation",0);}
    if symbol && m_len(symbol) {cg_j_text(pl,"symbol",symbol);}
    else if !j_get(pl,"symbol") {cg_j_text(pl,"symbol",puppy_sch_infer_symbol(comp,0));}
    if out_id_ptr {store64(out_id_ptr,j_string(pl,"id"));}
    return 1;
}

fn puppy_sch_has_link(sheet,sa,pa,sb,pb) {
    let lk=pc_first(j_get(sheet,"connections"));
    while lk {
        let ends=j_get(lk,"ends");
        let e0=pc_first(ends);let e1=0;if e0 {e1=load64(e0+24);}
        if e0 && e1 {
            let s0=j_string(e0,"symbol_id");let p0=j_string(e0,"pin_id");
            let s1=j_string(e1,"symbol_id");let p1=j_string(e1,"pin_id");
            if (m_eq(s0,sa) && m_eq(p0,pa) && m_eq(s1,sb) && m_eq(p1,pb))
                || (m_eq(s0,sb) && m_eq(p0,pb) && m_eq(s1,sa) && m_eq(p1,pa)) {
                return 1;
            }
        }
        lk=load64(lk+24);
    }
    return 0;
}

fn puppy_sch_wire_pins(doc,sheet_w,c1_w,p1_w,c2_w,p2_w,net_name) {
    let elec=puppy_netlist_electrical(doc);
    let c1=puppy_netlist_find_component(elec,c1_w);
    let c2=puppy_netlist_find_component(elec,c2_w);
    if !c1 || !c2 {cg_fail("Component not found for wire_pins");return 0;}
    let p1=puppy_netlist_find_pin(c1,p1_w);
    let p2=puppy_netlist_find_pin(c2,p2_w);
    if !p1 || !p2 {cg_fail("Pin not found for wire_pins");return 0;}
    if j_value(j_get(p1,"no_connect")) || j_value(j_get(p2,"no_connect")) {
        cg_fail("Cannot wire a no_connect pin");return 0;
    }
    let cid1=j_string(c1,"id");let pid1=j_string(p1,"id");
    let cid2=j_string(c2,"id");let pid2=j_string(p2,"id");
    if m_eq(cid1,cid2) && m_eq(pid1,pid2) {cg_fail("Choose two distinct pins to wire");return 0;}

    let n1=puppy_netlist_pin_net(elec,cid1,pid1);
    let n2=puppy_netlist_pin_net(elec,cid2,pid2);
    let target_net="";
    if n1 && n2 && n1!=n2 {
        cg_fail(m_cat("Pins belong to different nets: ",m_cat(j_string(n1,"name"),m_cat(" vs ",j_string(n2,"name")))));
        return 0;
    }
    if n1 {target_net=j_string(n1,"id");}
    else if n2 {target_net=j_string(n2,"id");}
    else if net_name && m_len(net_name) {target_net=net_name;}
    else {target_net=puppy_netlist_next_net_name(j_get(elec,"nets"),"N");}

    if !puppy_netlist_connect_pin(doc,target_net,cid1,pid1,0,1) {return 0;}
    if !puppy_netlist_connect_pin(doc,target_net,cid2,pid2,0,1) {return 0;}

    let sheet=puppy_sch_ensure_editable_sheet(doc,sheet_w);
    if !sheet {return 0;}
    puppy_sch_sync_wire_symbols(doc,sheet,cid1,cid2);

    let sym1=puppy_sch_find_placement_by_comp(sheet,cid1);
    let sym2=puppy_sch_find_placement_by_comp(sheet,cid2);
    let final_net=puppy_netlist_find_net(elec,target_net);
    if sym1 && sym2 && final_net && !puppy_netlist_net_is_power(elec,final_net) {
        let sa=j_string(sym1,"id");let sb=j_string(sym2,"id");
        if !puppy_sch_has_link(sheet,sa,pid1,sb,pid2) {
            let conns=j_get(sheet,"connections");
            if !conns || j_kind(conns)!=3 {conns=j_array();cg_j_set(sheet,"connections",conns);}
            let link=j_object();
            cg_j_text(link,"id",puppy_netlist_next_id(conns,"wire-"));
            let pair=j_array();
            let ea=j_object();cg_j_text(ea,"symbol_id",sa);cg_j_text(ea,"pin_id",pid1);
            let eb=j_object();cg_j_text(eb,"symbol_id",sb);cg_j_text(eb,"pin_id",pid2);
            j_add(pair,0,ea);j_add(pair,0,eb);
            j_add(link,"ends",pair);
            j_add(link,"bends",j_array());
            j_add(conns,0,link);
        }
    }
    return 1;
}

// --- Opening & Viewport Geometry ---
fn puppy_sch_inspector_active(pw,ph) {
    return puppy_sch_inspector_open && pw>=560 && ph>=320;
}

fn puppy_sch_canvas_rect(pw,ph,out) {
    let cx0=0;let cy0=41;let cx1=pw;let cy1=ph-26;
    if puppy_sch_inspector_active(pw,ph) {
        cx0=puppy_netlist_list_width(pw)+1;
        cy1=puppy_netlist_diag_split_y(ph);
    }
    store64(out,cx0);store64(out+8,cy0);store64(out+16,cx1);store64(out+24,cy1);
    puppy_sch_cx0=cx0;puppy_sch_cy0=cy0;
    return 1;
}

fn puppy_sch_open_unified(project,wanted_sheet,insp_open,tab,wanted_item) {
    if !project {return 0;}
    puppy_motion_open=0;puppy_motion_playing=0;puppy_motion_scrubbing=0;
    puppy_netlist_open=0;puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_bom_open=0;puppy_mrc_open=0;
    puppy_sch_open=1;
    puppy_sch_inspector_open=insp_open;
    puppy_sch_sel_clear();
    puppy_sch_wire_from_sym=-1;
    puppy_sch_wire_from_pin=-1;
    puppy_sch_dragging=0;
    puppy_sch_drag_dx=0;puppy_sch_drag_dy=0;
    puppy_sch_drag_collapse=0;
    puppy_sch_box_active=0;
    puppy_sch_panning=0;
    let elec=puppy_netlist_electrical(project);
    let sh=puppy_sch_sheets(elec);
    if sh && wanted_sheet && m_len(wanted_sheet) {
        let s=pc_first(sh);let i=0;let found=0;
        while s && !found {
            if m_eq(j_string(s,"id"),wanted_sheet) || m_eq(j_string(s,"name"),wanted_sheet) {
                puppy_sch_sheet_idx=i;found=1;
            }
            i=i+1;s=load64(s+24);
        }
    }else {puppy_sch_sheet_idx=0;}
    if insp_open {
        puppy_netlist_select_item_wanted(elec,tab,wanted_item);
        if tab==1 && wanted_item && m_len(wanted_item) {
            let dsh=puppy_sch_display_sheet(project);
            let comp=puppy_netlist_find_component(elec,wanted_item);
            if dsh && comp {
                let pl=pc_first(j_get(dsh,"placements"));let idx=0;let found=0;
                let cid=j_string(comp,"id");
                while pl && !found {
                    if m_eq(j_string(pl,"component_id"),cid) {
                        puppy_sch_sel_set_one(j_string(pl,"id"),idx);
                        found=1;
                    }
                    idx=idx+1;pl=load64(pl+24);
                }
            }
        }
    }
    puppy_sch_fit_pending=1;
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_sch_open_sheet(project,wanted) {
    return puppy_sch_open_unified(project,wanted,0,puppy_netlist_tab,"");
}

fn puppy_sch_open_or_generate(project) {
    if !puppy_sch_available(project) {return 0;}
    puppy_sch_open_unified(project,"",1,0,"");
    return puppy_title(project,"Circuit editor opened");
}

// --- 2D Graphics Primitives ---
fn puppy_sch_isqrt(n) {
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

fn puppy_sch_outcode(x,y,xmin,ymin,xmax,ymax) {
    let c=0;
    if x<xmin {c=c|1;}
    else if x>xmax {c=c|2;}
    if y<ymin {c=c|4;}
    else if y>ymax {c=c|8;}
    return c;
}

fn puppy_sch_line(rgb,w,h,clip_x0,clip_y0,clip_x1,clip_y1,x0,y0,x1,y1,th,r,g,b) {
    if clip_x1<=clip_x0 || clip_y1<=clip_y0 {return 0;}
    if y0==y1 {
        if x1<x0 {let t=x0;x0=x1;x1=t;}
        if y0+th<clip_y0 || y0-th>=clip_y1 || x1<clip_x0 || x0>=clip_x1 {return 0;}
        let lx=puppy_limit(x0,clip_x0,clip_x1);let rx=puppy_limit(x1+1,clip_x0,clip_x1);
        let ty=puppy_limit(y0-th/2,clip_y0,clip_y1);let by=puppy_limit(y0-th/2+th,clip_y0,clip_y1);
        return puppy_ui_rect(rgb,w,h,lx,ty,rx-lx,by-ty,r,g,b);
    }
    if x0==x1 {
        if y1<y0 {let t=y0;y0=y1;y1=t;}
        if x0+th<clip_x0 || x0-th>=clip_x1 || y1<clip_y0 || y0>=clip_y1 {return 0;}
        let ty=puppy_limit(y0,clip_y0,clip_y1);let by=puppy_limit(y1+1,clip_y0,clip_y1);
        let lx=puppy_limit(x0-th/2,clip_x0,clip_x1);let rx=puppy_limit(x0-th/2+th,clip_x0,clip_x1);
        return puppy_ui_rect(rgb,w,h,lx,ty,rx-lx,by-ty,r,g,b);
    }
    let pad=th/2+2;
    let lx0=x0;let lx1=x1;if x1<x0 {lx0=x1;lx1=x0;}
    let ly0=y0;let ly1=y1;if y1<y0 {ly0=y1;ly1=y0;}
    if lx1+pad<clip_x0 || lx0-pad>=clip_x1 || ly1+pad<clip_y0 || ly0-pad>=clip_y1 {return 0;}

    if th>=3 {
        let dx=x1-x0;let dy=y1-y0;
        let len=puppy_sch_isqrt(dx*dx+dy*dy);
        if len<=0 {
            let rx=puppy_limit(x0-th/2,clip_x0,clip_x1);let rx1=puppy_limit(x0-th/2+th,clip_x0,clip_x1);
            let ry=puppy_limit(y0-th/2,clip_y0,clip_y1);let ry1=puppy_limit(y0-th/2+th,clip_y0,clip_y1);
            if rx1>rx && ry1>ry {return puppy_ui_rect(rgb,w,h,rx,ry,rx1-rx,ry1-ry,r,g,b);}
            return 0;
        }
        let r16=th*8;
        let nx16=(-dy*r16)/len;
        let ny16=(dx*r16)/len;
        let ax=x0*16+8-nx16;let ay=y0*16+8-ny16;
        let bx=x0*16+8+nx16;let by=y0*16+8+ny16;
        let cx=x1*16+8+nx16;let cy=y1*16+8+ny16;
        let ex=x1*16+8-nx16;let ey=y1*16+8-ny16;
        let sy0=ly0-pad;if sy0<clip_y0 {sy0=clip_y0;}
        let sy1=ly1+pad;if sy1>=clip_y1 {sy1=clip_y1-1;}
        let px32=(r&255)|((g&255)<<8)|((b&255)<<16)|(255<<24);
        let px64=px32|(px32<<32);
        let clip_x0_16=clip_x0*16;
        let clip_x1_16=clip_x1*16;
        let clip_xm_16=(clip_x1-1)*16;
        let py=sy0;
        while py<=sy1 {
            let y16=py*16+8;
            let have=0;let xmin16=0;let xmax16=0;
            let ei=0;
            while ei<4 {
                let ux=ax;let uy=ay;let vx=bx;let vy=by;
                if ei==1 {ux=bx;uy=by;vx=cx;vy=cy;}
                else if ei==2 {ux=cx;uy=cy;vx=ex;vy=ey;}
                else if ei==3 {ux=ex;uy=ey;vx=ax;vy=ay;}
                if (uy<=y16 && y16<=vy) || (vy<=y16 && y16<=uy) {
                    if uy==vy {
                        if !have {xmin16=ux;xmax16=ux;have=1;}
                        if ux<xmin16 {xmin16=ux;}if ux>xmax16 {xmax16=ux;}
                        if vx<xmin16 {xmin16=vx;}if vx>xmax16 {xmax16=vx;}
                    }else {
                        let ix=ux+((vx-ux)*(y16-uy))/(vy-uy);
                        if !have {xmin16=ix;xmax16=ix;have=1;}
                        else {if ix<xmin16 {xmin16=ix;}if ix>xmax16 {xmax16=ix;}}
                    }
                }
                ei=ei+1;
            }
            if have && xmax16>=clip_x0_16 && xmin16<clip_x1_16 {
                let sx0=clip_x0;
                if xmin16>clip_x0_16 {sx0=xmin16/16;}
                let sx1=clip_x1-1;
                if xmax16<clip_xm_16 {sx1=xmax16/16;}
                if sx1>=sx0 {
                    let p=rgb+(py*w+sx0)*4;
                    let end=rgb+(py*w+sx1+1)*4;
                    let end8=end-7;
                    while p<end8 {store64(p,px64);p=p+8;}
                    if p<end {store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);}
                }
            }
            py=py+1;
        }
        return 1;
    }

    let cxmin=clip_x0-pad;let cxmax=clip_x1-1+pad;
    let cymin=clip_y0-pad;let cymax=clip_y1-1+pad;
    let oc0=puppy_sch_outcode(x0,y0,cxmin,cymin,cxmax,cymax);
    let oc1=puppy_sch_outcode(x1,y1,cxmin,cymin,cxmax,cymax);
    let it=0;
    while (oc0|oc1)!=0 && (oc0&oc1)==0 && it<8 {
        let oc=oc0;if oc1>oc0 {oc=oc1;}
        let nx=0;let ny=0;
        if oc&8 {
            nx=x0+((x1-x0)*(cymax-y0))/(y1-y0);
            ny=cymax;
        }else if oc&4 {
            nx=x0+((x1-x0)*(cymin-y0))/(y1-y0);
            ny=cymin;
        }else if oc&2 {
            ny=y0+((y1-y0)*(cxmax-x0))/(x1-x0);
            nx=cxmax;
        }else {
            ny=y0+((y1-y0)*(cxmin-x0))/(x1-x0);
            nx=cxmin;
        }
        if oc==oc0 {x0=nx;y0=ny;oc0=puppy_sch_outcode(x0,y0,cxmin,cymin,cxmax,cymax);}
        else {x1=nx;y1=ny;oc1=puppy_sch_outcode(x1,y1,cxmin,cymin,cxmax,cymax);}
        it=it+1;
    }
    if (oc0&oc1)!=0 {return 0;}

    let dx=cg_abs(x1-x0);let sx=1;if x0>x1 {sx=-1;}
    let dy=-cg_abs(y1-y0);let sy=1;if y0>y1 {sy=-1;}
    let err=dx+dy;
    let steps=dx-dy+2;
    while steps>0 {
        let rx=x0-th/2;let ry=y0-th/2;
        let py=0;
        if rx+th<=clip_x0 || rx>=clip_x1 || ry+th<=clip_y0 || ry>=clip_y1 {py=th;}
        while py<th {
            let px=0;
            while px<th {
                let cx=rx+px;let cy=ry+py;
                if cx>=clip_x0 && cx<clip_x1 && cy>=clip_y0 && cy<clip_y1 {
                    let p=rgb+(cy*w+cx)*4;
                    store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);
                }
                px=px+1;
            }
            py=py+1;
        }
        if x0==x1 && y0==y1 {steps=0;}
        else {
            let e2=2*err;
            if e2>=dy {err=err+dy;x0=x0+sx;}
            if e2<=dx {err=err+dx;y0=y0+sy;}
            steps=steps-1;
        }
    }
    return 1;
}

fn puppy_sch_circle(rgb,w,h,cx0,cy0,cx1,cy1,cx,cy,rad,th,r,g,b) {
    let x=rad;let y=0;let err=1-x;
    while x>=y {
        let pts=cg_array();
        cg_push(pts,cx+x);cg_push(pts,cy+y);
        cg_push(pts,cx+y);cg_push(pts,cy+x);
        cg_push(pts,cx-y);cg_push(pts,cy+x);
        cg_push(pts,cx-x);cg_push(pts,cy+y);
        cg_push(pts,cx-x);cg_push(pts,cy-y);
        cg_push(pts,cx-y);cg_push(pts,cy-x);
        cg_push(pts,cx+y);cg_push(pts,cy-x);
        cg_push(pts,cx+x);cg_push(pts,cy-y);
        let k=0;
        while k<16 {
            let px=cg_at(pts,k);let py=cg_at(pts,k+1);
            if px>=cx0 && px<cx1 && py>=cy0 && py<cy1 {
                puppy_ui_rect(rgb,w,h,px,py,th,th,r,g,b);
            }
            k=k+2;
        }
        y=y+1;
        if err<0 {err=err+2*y+1;}else {x=x-1;err=err+2*(y-x+1);}
    }
    return 1;
}

fn puppy_sch_rot_pt(dx,dy,rot,out) {
    if rot==90 {store64(out,-dy);store64(out+8,dx);return 1;}
    if rot==180 {store64(out,-dx);store64(out+8,-dy);return 1;}
    if rot==270 {store64(out,dy);store64(out+8,-dx);return 1;}
    store64(out,dx);store64(out+8,dy);return 1;
}

fn puppy_sch_w2s_x(wx) {return puppy_sch_cx0+((wx-puppy_sch_pan_x)*puppy_sch_zoom)/100;}
fn puppy_sch_w2s_y(wy) {return puppy_sch_cy0+((wy-puppy_sch_pan_y)*puppy_sch_zoom)/100;}
fn puppy_sch_w2c_x(wx) {return ((wx-puppy_sch_pan_x)*puppy_sch_zoom)/100;}
fn puppy_sch_w2c_y(wy) {return ((wy-puppy_sch_pan_y)*puppy_sch_zoom)/100;}
fn puppy_sch_s2w_x(lx) {return puppy_sch_pan_x+((lx-puppy_sch_cx0)*100)/puppy_sch_zoom;}
fn puppy_sch_s2w_y(ly) {return puppy_sch_pan_y+((ly-puppy_sch_cy0)*100)/puppy_sch_zoom;}
fn puppy_sch_scale(v) {return (v*puppy_sch_zoom)/100;}

// Compute pin local geometry relative to placement center:
// Returns [pin, local_x, local_y, dir_dx, dir_dy, side] array.
fn puppy_sch_symbol_pins(comp,sym,rot) {
    let out=cg_array();
    let pins=j_get(comp,"pins");
    let pt=cg_j_count(pins);
    let rpt=m_take(16);let rdir=m_take(16);

    if m_eq(sym,"resistor") || m_eq(sym,"capacitor") || m_eq(sym,"diode") || m_eq(sym,"led") || m_eq(sym,"inductor") {
        let p=pc_first(pins);let i=0;
        while p && i<2 {
            let lx=-50;let dx=-1;
            if i==1 {lx=50;dx=1;}
            puppy_sch_rot_pt(lx,0,rot,rpt);
            puppy_sch_rot_pt(dx,0,rot,rdir);
            let rec=m_take(48);
            store64(rec,p);store64(rec+8,load64(rpt));store64(rec+16,load64(rpt+8));
            store64(rec+24,load64(rdir));store64(rec+32,load64(rdir+8));store64(rec+40,i);
            cg_push(out,rec);
            i=i+1;p=load64(p+24);
        }
        return out;
    }
    if m_eq(sym,"voltage") {
        let p=pc_first(pins);let i=0;
        while p && i<2 {
            let ly=-50;let dy=-1;
            if i==1 {ly=50;dy=1;}
            puppy_sch_rot_pt(0,ly,rot,rpt);
            puppy_sch_rot_pt(0,dy,rot,rdir);
            let rec=m_take(48);
            store64(rec,p);store64(rec+8,load64(rpt));store64(rec+16,load64(rpt+8));
            store64(rec+24,load64(rdir));store64(rec+32,load64(rdir+8));store64(rec+40,i);
            cg_push(out,rec);
            i=i+1;p=load64(p+24);
        }
        return out;
    }
    if m_eq(sym,"connector") {
        let h=56;if 24+pt*22>h {h=24+pt*22;}
        let y0=-h/2+24;
        let p=pc_first(pins);let i=0;
        while p {
            puppy_sch_rot_pt(64,y0+i*22,rot,rpt);
            puppy_sch_rot_pt(1,0,rot,rdir);
            let rec=m_take(48);
            store64(rec,p);store64(rec+8,load64(rpt));store64(rec+16,load64(rpt+8));
            store64(rec+24,load64(rdir));store64(rec+32,load64(rdir+8));store64(rec+40,1);
            cg_push(out,rec);
            i=i+1;p=load64(p+24);
        }
        return out;
    }

    // IC block: left inputs/power_in, right outputs/power_out
    let lcnt=0;let rcnt=0;let p=pc_first(pins);let pi=0;
    while p {
        if puppy_netlist_pin_side(p,pi,pt) {rcnt=rcnt+1;}else {lcnt=lcnt+1;}
        pi=pi+1;p=load64(p+24);
    }
    let max_s=lcnt;if rcnt>max_s {max_s=rcnt;}
    if max_s<1 {max_s=1;}
    let bw=176;let bh=34+max_s*22;if bh<76 {bh=76;}
    let y0=-bh/2+32;
    let li=0;let ri=0;pi=0;p=pc_first(pins);
    while p {
        let side=puppy_netlist_pin_side(p,pi,pt);
        let lx=-bw/2-18;let ly=y0+li*22;let dx=-1;
        if side==1 {lx=bw/2+18;ly=y0+ri*22;dx=1;ri=ri+1;}else {li=li+1;}
        puppy_sch_rot_pt(lx,ly,rot,rpt);
        puppy_sch_rot_pt(dx,0,rot,rdir);
        let rec=m_take(48);
        store64(rec,p);store64(rec+8,load64(rpt));store64(rec+16,load64(rpt+8));
        store64(rec+24,load64(rdir));store64(rec+32,load64(rdir+8));store64(rec+40,side);
        cg_push(out,rec);
        pi=pi+1;p=load64(p+24);
    }
    return out;
}

fn puppy_sch_symbol_bounds(comp,sym,rot,out_wh) {
    if m_eq(sym,"resistor") || m_eq(sym,"capacitor") || m_eq(sym,"diode") || m_eq(sym,"led") || m_eq(sym,"inductor") {
        let bw=100;let bh=48;
        if rot==90 || rot==270 {bw=48;bh=100;}
        store64(out_wh,bw);store64(out_wh+8,bh);return 1;
    }
    if m_eq(sym,"voltage") {
        let bw=56;let bh=100;
        if rot==90 || rot==270 {bw=100;bh=56;}
        store64(out_wh,bw);store64(out_wh+8,bh);return 1;
    }
    if m_eq(sym,"connector") {
        let pt=cg_j_count(j_get(comp,"pins"));
        let bw=96;let bh=56;if 24+pt*22>bh {bh=24+pt*22;}
        if rot==90 || rot==270 {let t=bw;bw=bh;bh=t;}
        store64(out_wh,bw);store64(out_wh+8,bh);return 1;
    }
    let pins=j_get(comp,"pins");let pt=cg_j_count(pins);
    let lcnt=0;let rcnt=0;let p=pc_first(pins);let pi=0;
    while p {if puppy_netlist_pin_side(p,pi,pt) {rcnt=rcnt+1;}else {lcnt=lcnt+1;}pi=pi+1;p=load64(p+24);}
    let max_s=lcnt;if rcnt>max_s {max_s=rcnt;}
    if max_s<1 {max_s=1;}
    let bw=176;let bh=34+max_s*22;if bh<76 {bh=76;}
    if rot==90 || rot==270 {let t=bw;bw=bh;bh=t;}
    store64(out_wh,bw);store64(out_wh+8,bh);return 1;
}

fn puppy_sch_fit_now(project,pw,ph) {
    let cr=m_take(32);puppy_sch_canvas_rect(pw,ph,cr);
    let cw=load64(cr+16)-load64(cr);let ch=load64(cr+24)-load64(cr+8);
    if cw<120 {cw=120;}if ch<120 {ch=120;}
    let sheet=puppy_sch_display_sheet(project);
    let elec=puppy_netlist_electrical(project);
    let pls=j_get(sheet,"placements");
    if !pls || !pc_first(pls) {
        puppy_sch_zoom=100;puppy_sch_pan_x=-60;puppy_sch_pan_y=-40;
        return 1;
    }
    let min_x=100000;let min_y=100000;let max_x=-100000;let max_y=-100000;
    let wh=m_take(16);
    let p=pc_first(pls);
    while p {
        let x=j_integer(p,"x");let y=j_integer(p,"y");
        let hw=120;let hh=90;
        let comp=puppy_netlist_find_component(elec,j_string(p,"component_id"));
        if comp {
            let sym=puppy_sch_infer_symbol(comp,p);
            let rot=puppy_sch_norm_rot(j_integer(p,"rotation"));
            puppy_sch_symbol_bounds(comp,sym,rot,wh);
            let nw=load64(wh)/2+70;if nw>hw {hw=nw;}
            let nh=load64(wh+8)/2+65;if nh>hh {hh=nh;}
        }
        if x-hw<min_x {min_x=x-hw;}if y-hh<min_y {min_y=y-hh;}
        if x+hw>max_x {max_x=x+hw;}if y+hh>max_y {max_y=y+hh;}
        p=load64(p+24);
    }
    let span_x=max_x-min_x;if span_x<240 {span_x=240;}
    let span_y=max_y-min_y;if span_y<180 {span_y=180;}
    let zx=(cw*92)/span_x;let zy=(ch*88)/span_y;
    let z=zx;if zy<z {z=zy;}
    z=puppy_limit(z,12,145);
    puppy_sch_zoom=z;
    let cx=(min_x+max_x)/2;let cy=(min_y+max_y)/2;
    puppy_sch_pan_x=cx-(cw*50)/z;
    puppy_sch_pan_y=cy-(ch*50)/z;
    return 1;
}

fn puppy_sch_focus_component(project,wanted) {
    if !project || !wanted || !m_len(wanted) {return 0;}
    let elec=puppy_netlist_electrical(project);
    let comp=puppy_netlist_find_component(elec,wanted);
    let sheet=puppy_sch_display_sheet(project);
    if !elec || !comp || !sheet {return 0;}
    let cid=j_string(comp,"id");
    let pl=pc_first(j_get(sheet,"placements"));let idx=0;let found=0;
    while pl && !found {
        if m_eq(j_string(pl,"component_id"),cid) {
            puppy_sch_sel_set_one(j_string(pl,"id"),idx);
            let r=m_take(32);let cr=m_take(32);
            if puppy_sch_rect(r) {
                let pw=load64(r+16);let ph=load64(r+24);
                puppy_sch_canvas_rect(pw,ph,cr);
                let cw=load64(cr+16)-load64(cr);let ch=load64(cr+24)-load64(cr+8);
                if cw<120 {cw=120;}if ch<120 {ch=120;}
                let z=puppy_sch_zoom;if z<110 {z=110;}if z>160 {z=160;}
                puppy_sch_zoom=z;
                puppy_sch_fit_pending=0;
                puppy_sch_pan_x=j_integer(pl,"x")-(cw*50)/z;
                puppy_sch_pan_y=j_integer(pl,"y")-(ch*50)/z;
            }
            found=1;
        }else {idx=idx+1;pl=load64(pl+24);}
    }
    return found;
}

// --- Schematic Symbol, Flag & Wire Rendering ---
fn puppy_sch_rline(rgb,w,h,c_x0,c_y0,c_x1,c_y1,cx,cy,rot,x0,y0,x1,y1,th,r,g,b) {
    let p0=m_take(16);let p1=m_take(16);
    puppy_sch_rot_pt(x0,y0,rot,p0);puppy_sch_rot_pt(x1,y1,rot,p1);
    let sx0=puppy_sch_w2s_x(cx+load64(p0));let sy0=puppy_sch_w2s_y(cy+load64(p0+8));
    let sx1=puppy_sch_w2s_x(cx+load64(p1));let sy1=puppy_sch_w2s_y(cy+load64(p1+8));
    return puppy_sch_line(rgb,w,h,c_x0,c_y0,c_x1,c_y1,sx0,sy0,sx1,sy1,th,r,g,b);
}

fn puppy_sch_draw_symbol_graphic(rgb,pw,ph,cx0,cy0,cx1,cy1,comp,pl,cx,cy,sym,rot,selected,hovered) {
    let lr=143;let lg=217;let lb=184;
    if selected {lr=180;lg=245;lb=218;}
    else if hovered {lr=165;lg=230;lb=200;}
    let th=2;if puppy_sch_zoom>=120 || selected {th=3;}

    let ref=j_string(comp,"reference");
    let val=j_string(comp,"value");
    let label_top=ref;if m_len(val) && m_eq(sym,"ic") {label_top=m_cat(ref,m_cat(" · ",val));}

    if m_eq(sym,"resistor") {
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-50,0,-26,0,2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,26,0,50,0,2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-26,0,-20,-11,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-20,-11,-12,11,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-12,11,-4,-11,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-4,-11,4,11,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,4,11,12,-11,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,12,-11,20,11,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,20,11,26,0,th,lr,lg,lb);
    }else if m_eq(sym,"capacitor") {
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-50,0,-7,0,2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,7,0,50,0,2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-7,-16,-7,16,th+1,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,7,-16,7,16,th+1,lr,lg,lb);
    }else if m_eq(sym,"diode") || m_eq(sym,"led") {
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-50,0,-12,0,2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,12,0,50,0,2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-12,-13,-12,13,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-12,-13,12,0,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-12,13,12,0,th,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,12,-14,12,14,th+1,lr,lg,lb);
        if m_eq(sym,"led") {
            puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-2,-18,7,-28,2,240,196,86);
            puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,6,-15,15,-25,2,240,196,86);
        }
    }else if m_eq(sym,"inductor") {
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-50,0,-24,0,2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,24,0,50,0,2,lr,lg,lb);
        let k=0;
        while k<4 {
            let ax=-24+k*12;
            puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,ax,0,ax+3,-11,th,lr,lg,lb);
            puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,ax+3,-11,ax+9,-11,th,lr,lg,lb);
            puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,ax+9,-11,ax+12,0,th,lr,lg,lb);
            k=k+1;
        }
    }else if m_eq(sym,"voltage") {
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,0,-50,0,-24,2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,0,24,0,50,2,lr,lg,lb);
        puppy_sch_circle(rgb,pw,ph,cx0,cy0,cx1,cy1,puppy_sch_w2s_x(cx),puppy_sch_w2s_y(cy),puppy_sch_scale(24),2,lr,lg,lb);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-5,-10,5,-10,2,240,176,64);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,0,-15,0,-5,2,240,176,64);
        puppy_sch_rline(rgb,pw,ph,cx0,cy0,cx1,cy1,cx,cy,rot,-5,10,5,10,2,180,204,202);
    }else {
        // Box symbols: ic & connector
        let wh=m_take(16);puppy_sch_symbol_bounds(comp,sym,rot,wh);
        let bw=puppy_sch_scale(load64(wh));let bh=puppy_sch_scale(load64(wh+8));
        let sx=puppy_sch_w2s_x(cx)-bw/2;let sy=puppy_sch_w2s_y(cy)-bh/2;
        let br=58;let bg=86;let bb=90;
        if selected {br=118;bg=196;bb=166;}
        else if hovered {br=88;bg=148;bb=136;}
        if sy+bh>cy0 && sy<cy1 && sx+bw>cx0 && sx<cx1 {
            let cy_top=puppy_limit(sy,cy0,cy1);let cy_bot=puppy_limit(sy+bh,cy0,cy1);
            let cx_l=puppy_limit(sx,cx0,cx1);let cx_r=puppy_limit(sx+bw,cx0,cx1);
            if cy_bot>cy_top && cx_r>cx_l {
                puppy_ui_rect(rgb,pw,ph,cx_l-1,cy_top-1,cx_r-cx_l+2,cy_bot-cy_top+2,br,bg,bb);
                puppy_ui_rect(rgb,pw,ph,cx_l,cy_top,cx_r-cx_l,cy_bot-cy_top,27,40,44);
                let hdr_h=puppy_sch_scale(22);if hdr_h<14 {hdr_h=14;}
                let hdr_bot=puppy_limit(sy+hdr_h,cy0,cy1);
                if hdr_bot>cy_top {
                    let hr=35;let hg=52;let hb=56;
                    if selected {hr=42;hg=74;hb=68;}
                    puppy_ui_rect(rgb,pw,ph,cx_l,cy_top,cx_r-cx_l,hdr_bot-cy_top,hr,hg,hb);
                }
                if sy+16>=cy0 && sy+16<cy1 && cx_r-cx_l>12 {
                    let tx_l=puppy_limit(sx+6,cx0,cx1);
                    let tc_l=puppy_limit(sx+4,cx0,cx1);let tc_r=puppy_limit(sx+bw-6,cx0,cx1);
                    if tc_r>tc_l {puppy_ui_clipped_text(rgb,pw,ph,tx_l,sy+16,label_top,tc_l,tc_r,puppy_toolbar_font,236);}
                }
            }
        }
    }

    // Draw reference & value caption for 2-pin symbols cleanly outside graphics
    if !m_eq(sym,"ic") {
        let sx=puppy_sch_w2s_x(cx);let sy=puppy_sch_w2s_y(cy);
        let cap_y=sy-puppy_sch_scale(22);let cap_x=sx-24;
        if m_eq(sym,"led") && (rot==0 || rot==180) {cap_y=sy+puppy_sch_scale(28);}
        else if m_eq(sym,"voltage") || rot==90 || rot==270 {cap_x=sx+puppy_sch_scale(28);cap_y=sy-4;}
        else if m_eq(sym,"connector") {cap_x=sx-puppy_sch_scale(44);cap_y=sy+puppy_sch_scale(32)+16;}
        if cap_y>=cy0+12 && cap_y<cy1-4 {
            let txt=ref;
            if m_len(val) {
                if m_eq(sym,"connector") {txt=val;}
                else {txt=m_cat(ref,m_cat(" ",val));}
            }
            let tc_l=puppy_limit(cap_x-4,cx0,cx1);let tc_r=puppy_limit(cap_x+140,cx0,cx1);
            if tc_r>tc_l+8 && cap_x>=cx0-40 && cap_x<cx1 {
                puppy_ui_clipped_text(rgb,pw,ph,cap_x,cap_y,txt,tc_l,tc_r,puppy_toolbar_font,224);
            }
        }
    }

    // Selection frame for 2-pin symbols
    if selected && !m_eq(sym,"ic") && !m_eq(sym,"connector") {
        let sx=puppy_sch_w2s_x(cx);let sy=puppy_sch_w2s_y(cy);
        let fw=puppy_sch_scale(64);let fh=puppy_sch_scale(46);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,sx-fw/2,sy-fh/2,sx+fw/2,sy-fh/2,1,118,196,166);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,sx-fw/2,sy+fh/2,sx+fw/2,sy+fh/2,1,118,196,166);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,sx-fw/2,sy-fh/2,sx-fw/2,sy+fh/2,1,118,196,166);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,sx+fw/2,sy-fh/2,sx+fw/2,sy+fh/2,1,118,196,166);
    }
    return 1;
}

fn puppy_sch_draw_power_flag(rgb,pw,ph,cx0,cy0,cx1,cy1,sx,sy,dx,dy,net_name,is_hi) {
    let fr=240;let fg=176;let fb=64;let th=2;let tcol=230;
    if is_hi {fr=255;fg=226;fb=112;th=3;tcol=252;}
    if puppy_sch_is_gnd_net(net_name) {
        let ex=sx+dx*24;let ey=sy+12;
        if dy>0 {ex=sx;ey=sy+16;}
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,sx,sy,ex,sy,th,fr,fg,fb);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ex,sy,ex,ey,th,fr,fg,fb);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ex-9,ey,ex+9,ey,th,fr,fg,fb);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ex-5,ey+4,ex+5,ey+4,th,fr,fg,fb);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ex-2,ey+8,ex+2,ey+8,th,fr,fg,fb);
        if ey+20>=cy0 && ey+20<cy1 {
            let tw=puppy_toolbar_text_width(net_name);
            let tl=puppy_limit(ex-30,cx0,cx1);let tr=puppy_limit(ex+40,cx0,cx1);
            if tr>tl+6 && ex-tw/2>=cx0 && ex+tw/2<=cx1 {
                puppy_ui_clipped_text(rgb,pw,ph,ex-tw/2,ey+21,net_name,tl,tr,puppy_toolbar_font,tcol);
            }
        }
    }else {
        let ex=sx+dx*24;let ey=sy-14;
        if dy<0 {ex=sx;ey=sy-16;}
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,sx,sy,ex,sy,th,fr,fg,fb);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ex,sy,ex,ey,th,fr,fg,fb);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ex-9,ey,ex+9,ey,th,fr,fg,fb);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ex-5,ey+4,ex,ey-2,th,fr,fg,fb);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ex+5,ey+4,ex,ey-2,th,fr,fg,fb);
        if ey-4>=cy0+12 && ey-4<cy1 {
            let tw=puppy_toolbar_text_width(net_name);
            let tl=puppy_limit(ex-40,cx0,cx1);let tr=puppy_limit(ex+56,cx0,cx1);
            if tr>tl+6 && ex-tw/2>=cx0 && ex+tw/2<=cx1 {
                puppy_ui_clipped_text(rgb,pw,ph,ex-tw/2,ey-5,net_name,tl,tr,puppy_toolbar_font,236);
            }
        }
    }
    return 1;
}

fn puppy_sch_draw_route(rgb,pw,ph,cx0,cy0,cx1,cy1,ax,ay,adx,ady,bx,by,bdx,bdy,th,r,g,b) {
    let s=14;
    let p1x=ax+adx*s;let p1y=ay+ady*s;
    let p2x=bx+bdx*s;let p2y=by+bdy*s;
    puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ax,ay,p1x,p1y,th,r,g,b);
    puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,bx,by,p2x,p2y,th,r,g,b);
    let reverse_x=(adx>0 && bdx<0 && p1x>p2x) || (adx<0 && bdx>0 && p1x<p2x);
    if reverse_x && cg_abs(p1y-p2y)>=28 {
        let midy=(p1y+p2y)/2;
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,p1x,p1y,p1x,midy,th,r,g,b);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,p1x,midy,p2x,midy,th,r,g,b);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,p2x,midy,p2x,p2y,th,r,g,b);
    }else {
        let midx=(p1x+p2x)/2;
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,p1x,p1y,midx,p1y,th,r,g,b);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,midx,p1y,midx,p2y,th,r,g,b);
        puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,midx,p2y,p2x,p2y,th,r,g,b);
    }
    return 1;
}

fn puppy_sch_hit_id_cached(is_studio,lx,ly,pw,ph) {
    if ly>=7 && ly<33 {
        if lx>=80 && lx<138 {return 1;}    // Select
        if lx>=142 && lx<192 {return 2;}   // Wire
        if lx>=196 && lx<234 {return 3;}   // NC
        if !is_studio && pw>=920 {
            if lx>=246 && lx<280 {return 10;} // +R
            if lx>=284 && lx<318 {return 11;} // +C
            if lx>=322 && lx<366 {return 12;} // +LED
            if lx>=370 && lx<406 {return 13;} // +IC
            if lx>=410 && lx<454 {return 14;} // +Hdr
            if lx>=458 && lx<502 {return 15;} // +Net
        }
        if !is_studio && pw>=740 {
            if lx>=pw-358 && lx<pw-270 {return 20;} // Auto-Layout
        }
        if lx>=pw-266 && lx<pw-188 {return 22;} // Inspector toggle
        if lx>=pw-184 && lx<pw-148 {return 21;} // Fit
        if lx>=pw-144 && lx<pw-100 {return 24;} // PCB
        if lx>=pw-96 && lx<pw-8 {return 23;}    // Back to 3D
        return 0;
    }
    if ly>=ph-26 && lx>=pw-118 && lx<pw-10 {return 30;} // Status bar ERC pill
    if puppy_sch_inspector_active(pw,ph) {
        let list_w=puppy_netlist_list_width(pw);
        if lx>=0 && lx<list_w {
            if ly>=41 && ly<68 {
                let tw0=(list_w*32)/100;let tw1=(list_w*38)/100;
                if lx<tw0 {return 40;}
                if lx<tw0+tw1 {return 41;}
                return 42;
            }
            if ly>=69 && ly<ph-26 {
                return 100+(ly-69)/26;
            }
        }
    }
    return 0;
}

fn puppy_sch_hit_id(project,lx,ly,pw,ph) {
    return puppy_sch_hit_id_cached(cad_project_is_studio(project),lx,ly,pw,ph);
}

fn puppy_sch_draw_btn(rgb,pw,ph,x,w,label,active,hov) {
    let br=38;let bg=54;let bb=58;
    if active {
        puppy_ui_rect(rgb,pw,ph,x,7,w,26,118,196,166);
        puppy_ui_rect(rgb,pw,ph,x+1,8,w-2,24,42,74,68);
    }else {
        if hov {br=54;bg=76;bb=80;}
        puppy_ui_rect(rgb,pw,ph,x,7,w,26,br,bg,bb);
    }
    let tw=puppy_toolbar_text_width(label);
    let tx=x+(w-tw)/2;if tx<x+4 {tx=x+4;}
    let tone=200;if active {tone=242;}
    puppy_ui_tinted_text(rgb,pw,ph,tx,25,label,x+w-4,puppy_toolbar_font,tone);
    return 1;
}

fn puppy_sch_alloc_buf(buf,stride,out_n,out_bytes) {
    let sz=load64(buf+8);
    store64(out_n,sz/stride);
    if sz<=0 {store64(out_bytes,0);return 0;}
    let p=alloc(sz);
    m_assert(p>0,"Cannot allocate schematic cache");
    m_copy(p,load64(buf),sz);
    store64(out_bytes,sz);
    return p;
}

fn puppy_sch_cache_free() {
    if puppy_sch_c_syms && puppy_sch_c_syms_bytes>0 {syscall(11,puppy_sch_c_syms,puppy_sch_c_syms_bytes,0,0,0,0);}
    if puppy_sch_c_pins && puppy_sch_c_pins_bytes>0 {syscall(11,puppy_sch_c_pins,puppy_sch_c_pins_bytes,0,0,0,0);}
    if puppy_sch_c_wires && puppy_sch_c_wires_bytes>0 {syscall(11,puppy_sch_c_wires,puppy_sch_c_wires_bytes,0,0,0,0);}
    if puppy_sch_c_strs && puppy_sch_c_strs_bytes>0 {syscall(11,puppy_sch_c_strs,puppy_sch_c_strs_bytes,0,0,0,0);}
    puppy_sch_c_syms=0;puppy_sch_c_syms_n=0;puppy_sch_c_syms_bytes=0;
    puppy_sch_c_pins=0;puppy_sch_c_pins_n=0;puppy_sch_c_pins_bytes=0;
    puppy_sch_c_wires=0;puppy_sch_c_wires_n=0;puppy_sch_c_wires_bytes=0;
    puppy_sch_c_strs=0;puppy_sch_c_strs_bytes=0;
    puppy_sch_c_gen=-1;puppy_sch_c_sidx=-1;
    if puppy_sch_hi_net_id {puppy_drop(puppy_sch_hi_net_id);puppy_sch_hi_net_id=0;}
    if puppy_sch_hi_comp_id {puppy_drop(puppy_sch_hi_comp_id);puppy_sch_hi_comp_id=0;}
    puppy_sch_hi_gen=-1;puppy_sch_hi_is_err=0;
    puppy_sch_chrome_gen=-1;puppy_sch_ftr_gen=-1;
    puppy_sch_tex_w=0;puppy_sch_tex_h=0;
    puppy_sch_chrome_pw=0;puppy_sch_chrome_ph=0;puppy_sch_ftr_pw=0;
    return 1;
}

fn puppy_sch_sym_kind_code(sym) {
    if m_eq(sym,"ic") {return 0;}
    if m_eq(sym,"connector") {return 1;}
    if m_eq(sym,"resistor") {return 2;}
    if m_eq(sym,"capacitor") {return 3;}
    if m_eq(sym,"diode") {return 4;}
    if m_eq(sym,"led") {return 5;}
    if m_eq(sym,"inductor") {return 6;}
    if m_eq(sym,"voltage") {return 7;}
    return 0;
}

fn puppy_sch_str_add(strbuf,s) {
    if !s || !m_len(s) {return 0;}
    let off=load64(strbuf+8);
    m_append(strbuf,s,m_len(s)+1);
    return off;
}

fn puppy_sch_ensure_cache(project) {
    if puppy_sch_c_gen==puppy_doc_gen && puppy_sch_c_sidx==puppy_sch_sheet_idx {return 1;}
    puppy_sch_cache_free();
    if !project {project=puppy_project_ro();}
    if !project {return 0;}
    puppy_sch_c_gen=puppy_doc_gen;
    puppy_sch_c_sidx=puppy_sch_sheet_idx;
    puppy_sch_c_is_studio=cad_project_is_studio(project);
    let elec=puppy_netlist_electrical(project);
    let sheet=puppy_sch_display_sheet(project);
    let erc=puppy_netlist_check(project);
    puppy_sch_c_errs=j_integer(erc,"errorCount");
    puppy_sch_c_warns=j_integer(erc,"warningCount");

    let err_nets=j_object();
    let iss=pc_first(j_get(erc,"issues"));
    while iss {
        if m_eq(j_string(iss,"severity"),"error") && m_len(j_string(iss,"netId")) {
            cg_j_int(err_nets,j_string(iss,"netId"),1);
        }
        iss=load64(iss+24);
    }

    // Build O(nets * endpoints) pin->net lookup once instead of scanning all nets per pin/wire
    let pin_net_map=j_object();
    let net=pc_first(puppy_netlist_arr(elec,"nets"));
    while net {
        let ep=pc_first(j_get(net,"endpoints"));
        while ep {
            let key=m_cat(j_string(ep,"component_id"),m_cat("@",j_string(ep,"pin_id")));
            cg_j_int(pin_net_map,key,net);
            ep=load64(ep+24);
        }
        net=load64(net+24);
    }

    let sbuf=m_buffer();let pbuf=m_buffer();let wbuf=m_buffer();let strbuf=m_buffer();
    let nul=m_take(8);store64(nul,0);m_append(strbuf,nul,1);
    let tmp=m_take(112);let wh=m_take(16);
    let sym_idx_map=j_object();
    let pin_idx_map=j_object();
    let comp_id_map=j_object();
    let pin_total=0;let sym_idx=0;

    let pl=pc_first(j_get(sheet,"placements"));
    while pl {
        let cid=j_string(pl,"component_id");
        let comp=puppy_netlist_find_component(elec,cid);
        if comp {
            let sid=j_string(pl,"id");
            let sym=puppy_sch_infer_symbol(comp,pl);
            let kind_code=puppy_sch_sym_kind_code(sym);
            let rot=puppy_sch_norm_rot(j_integer(pl,"rotation"));
            puppy_sch_symbol_bounds(comp,sym,rot,wh);
            let pins_arr=puppy_sch_symbol_pins(comp,sym,rot);
            let pstart=pin_total;let pt=cg_count(pins_arr);
            let k=0;
            while k<pt {
                let prec=cg_at(pins_arr,k);
                let po=load64(prec);
                let pid=j_string(po,"id");
                let pkey=m_cat(cid,m_cat("@",pid));
                let pnet=j_integer(pin_net_map,pkey);
                let flags=0;
                if j_value(j_get(po,"no_connect"))!=0 {flags=flags+1;}
                let nid="";let nname="";let nw=0;
                if pnet {
                    flags=flags+16;
                    nid=j_string(pnet,"id");
                    nname=j_string(pnet,"name");
                    if puppy_netlist_net_is_power(elec,pnet) {flags=flags+2;}
                    if puppy_sch_is_gnd_net(nname) {flags=flags+4;}
                    if m_len(nid) && j_get(err_nets,nid) {flags=flags+8;}
                    if m_len(nname) {nw=puppy_toolbar_text_width(nname);}
                }
                let pname=j_string(po,"name");
                if !m_len(pname) {pname=j_string(po,"number");}
                else {pname=m_cat(j_string(po,"number"),m_cat(" ",pname));}
                let pnw=0;if m_len(pname) {pnw=puppy_toolbar_text_width(pname);}

                gui__zero(tmp,96);
                store64(tmp,load64(prec+8));store64(tmp+8,load64(prec+16));
                store64(tmp+16,load64(prec+24));store64(tmp+24,load64(prec+32));
                store64(tmp+32,load64(prec+40));store64(tmp+40,flags);
                store64(tmp+48,puppy_sch_str_add(strbuf,nid));
                store64(tmp+56,puppy_sch_str_add(strbuf,nname));
                store64(tmp+64,nw);
                store64(tmp+72,puppy_sch_str_add(strbuf,pname));
                store64(tmp+80,pnw);
                store64(tmp+88,sym_idx);
                m_append(pbuf,tmp,96);
                cg_j_int(pin_idx_map,m_cat(sid,m_cat("@",pid)),pin_total);
                pin_total=pin_total+1;
                k=k+1;
            }
            let ref=j_string(comp,"reference");
            let val=j_string(comp,"value");
            let cap="";
            if kind_code==0 {
                cap=ref;if m_len(val) {cap=m_cat(ref,m_cat(" · ",val));}
            }else if kind_code==1 {
                cap=ref;if m_len(val) {cap=val;}
            }else {
                cap=ref;if m_len(val) {cap=m_cat(ref,m_cat(" ",val));}
            }
            let cap_w=0;if m_len(cap) {cap_w=puppy_toolbar_text_width(cap);}

            gui__zero(tmp,112);
            store64(tmp,j_integer(pl,"x"));store64(tmp+8,j_integer(pl,"y"));
            store64(tmp+16,rot);store64(tmp+24,kind_code);
            store64(tmp+32,load64(wh));store64(tmp+40,load64(wh+8));
            store64(tmp+48,pstart);store64(tmp+56,pt);
            store64(tmp+64,puppy_sch_str_add(strbuf,sid));
            let cid_off=puppy_sch_str_add(strbuf,cid);
            store64(tmp+72,cid_off);
            store64(tmp+80,puppy_sch_str_add(strbuf,ref));
            store64(tmp+88,puppy_sch_str_add(strbuf,val));
            store64(tmp+96,puppy_sch_str_add(strbuf,cap));
            store64(tmp+104,cap_w);
            m_append(sbuf,tmp,112);
            cg_j_int(sym_idx_map,sid,sym_idx);
            cg_j_int(comp_id_map,sid,cid_off);
            sym_idx=sym_idx+1;
        }
        pl=load64(pl+24);
    }

    let lbl_done=j_object();
    let lk=pc_first(j_get(sheet,"connections"));
    while lk {
        let ends=j_get(lk,"ends");
        let e0=pc_first(ends);let e1=0;if e0 {e1=load64(e0+24);}
        if e0 && e1 {
            let s0=j_string(e0,"symbol_id");let p0=j_string(e0,"pin_id");
            let s1=j_string(e1,"symbol_id");let p1=j_string(e1,"pin_id");
            let k0=m_cat(s0,m_cat("@",p0));let k1=m_cat(s1,m_cat("@",p1));
            if j_get(sym_idx_map,s0) && j_get(sym_idx_map,s1) && j_get(pin_idx_map,k0) && j_get(pin_idx_map,k1) {
                let si0=j_integer(sym_idx_map,s0);let pi0=j_integer(pin_idx_map,k0);
                let si1=j_integer(sym_idx_map,s1);let pi1=j_integer(pin_idx_map,k1);
                let c0_off=j_integer(comp_id_map,s0);let c1_off=j_integer(comp_id_map,s1);
                let c0id=load64(strbuf)+c0_off;
                let pnet=j_integer(pin_net_map,m_cat(c0id,m_cat("@",p0)));
                let wflags=0;let nid="";let nname="";let nw=0;
                if pnet {
                    wflags=wflags+1;
                    nid=j_string(pnet,"id");
                    nname=j_string(pnet,"name");
                    if m_len(nid) && j_get(err_nets,nid) {wflags=wflags+2;}
                    if m_len(nid) && !j_get(lbl_done,nid) {
                        cg_j_int(lbl_done,nid,1);
                        wflags=wflags+4;
                    }
                    if m_len(nname) {nw=puppy_toolbar_text_width(nname);}
                }
                gui__zero(tmp,80);
                store64(tmp,si0);store64(tmp+8,pi0);
                store64(tmp+16,si1);store64(tmp+24,pi1);
                store64(tmp+32,wflags);
                store64(tmp+40,puppy_sch_str_add(strbuf,nid));
                store64(tmp+48,puppy_sch_str_add(strbuf,nname));
                store64(tmp+56,nw);
                store64(tmp+64,c0_off);store64(tmp+72,c1_off);
                m_append(wbuf,tmp,80);
            }
        }
        lk=load64(lk+24);
    }

    let nz=m_take(8);let nb=m_take(8);
    puppy_sch_c_syms=puppy_sch_alloc_buf(sbuf,112,nz,nb);
    puppy_sch_c_syms_n=load64(nz);puppy_sch_c_syms_bytes=load64(nb);
    puppy_sch_c_pins=puppy_sch_alloc_buf(pbuf,96,nz,nb);
    puppy_sch_c_pins_n=load64(nz);puppy_sch_c_pins_bytes=load64(nb);
    puppy_sch_c_wires=puppy_sch_alloc_buf(wbuf,80,nz,nb);
    puppy_sch_c_wires_n=load64(nz);puppy_sch_c_wires_bytes=load64(nb);
    puppy_sch_c_strs=puppy_sch_alloc_buf(strbuf,1,nz,nb);
    puppy_sch_c_strs_bytes=load64(nb);
    return 1;
}

fn puppy_sch_ensure_hi(project,insp_on) {
    if puppy_sch_hi_gen==puppy_doc_gen && puppy_sch_hi_insp==insp_on
        && puppy_sch_hi_tab==puppy_netlist_tab && puppy_sch_hi_sel==puppy_netlist_sel_idx {
        return 1;
    }
    if puppy_sch_hi_net_id {puppy_drop(puppy_sch_hi_net_id);puppy_sch_hi_net_id=0;}
    if puppy_sch_hi_comp_id {puppy_drop(puppy_sch_hi_comp_id);puppy_sch_hi_comp_id=0;}
    puppy_sch_hi_is_err=0;
    puppy_sch_hi_gen=puppy_doc_gen;puppy_sch_hi_insp=insp_on;
    puppy_sch_hi_tab=puppy_netlist_tab;puppy_sch_hi_sel=puppy_netlist_sel_idx;
    if !insp_on {return 1;}
    if !project {project=puppy_project_ro();}
    if !project {return 1;}
    let elec=puppy_netlist_electrical(project);
    let erc=puppy_netlist_check(project);
    let isel=puppy_netlist_selected_row(elec,erc);
    if isel {
        if puppy_netlist_tab==0 {
            let nid=j_string(isel,"id");if m_len(nid) {puppy_sch_hi_net_id=puppy_snapshot(nid);}
        }else if puppy_netlist_tab==1 {
            let cid=j_string(isel,"id");if m_len(cid) {puppy_sch_hi_comp_id=puppy_snapshot(cid);}
        }else {
            let nid=j_string(isel,"netId");if m_len(nid) {puppy_sch_hi_net_id=puppy_snapshot(nid);}
            let cid=j_string(isel,"componentId");if m_len(cid) {puppy_sch_hi_comp_id=puppy_snapshot(cid);}
            puppy_sch_hi_is_err=m_eq(j_string(isel,"severity"),"error");
        }
    }
    return 1;
}

fn puppy_sch_fit_cached(pw,ph) {
    let cr=m_take(32);puppy_sch_canvas_rect(pw,ph,cr);
    let cw=load64(cr+16)-load64(cr);let ch=load64(cr+24)-load64(cr+8);
    if cw<120 {cw=120;}if ch<120 {ch=120;}
    if puppy_sch_c_syms_n<=0 {
        puppy_sch_zoom=100;puppy_sch_pan_x=-60;puppy_sch_pan_y=-40;
        return 1;
    }
    let min_x=100000;let min_y=100000;let max_x=-100000;let max_y=-100000;
    let i=0;
    while i<puppy_sch_c_syms_n {
        let srec=puppy_sch_c_syms+i*112;
        let x=load64(srec);let y=load64(srec+8);
        let hw=load64(srec+32)/2+70;if hw<120 {hw=120;}
        let hh=load64(srec+40)/2+65;if hh<90 {hh=90;}
        if x-hw<min_x {min_x=x-hw;}if y-hh<min_y {min_y=y-hh;}
        if x+hw>max_x {max_x=x+hw;}if y+hh>max_y {max_y=y+hh;}
        i=i+1;
    }
    let span_x=max_x-min_x;if span_x<240 {span_x=240;}
    let span_y=max_y-min_y;if span_y<180 {span_y=180;}
    let zx=(cw*92)/span_x;let zy=(ch*88)/span_y;
    let z=zx;if zy<z {z=zy;}
    z=puppy_limit(z,12,145);
    puppy_sch_zoom=z;
    let cx=(min_x+max_x)/2;let cy=(min_y+max_y)/2;
    puppy_sch_pan_x=cx-(cw*50)/z;
    puppy_sch_pan_y=cy-(ch*50)/z;
    return 1;
}

fn puppy_sch_crline(rgb,cw,ch,cx,cy,rot,x0,y0,x1,y1,th,r,g,b) {
    let p0=m_take(16);let p1=m_take(16);
    puppy_sch_rot_pt(x0,y0,rot,p0);puppy_sch_rot_pt(x1,y1,rot,p1);
    let sx0=puppy_sch_w2c_x(cx+load64(p0));let sy0=puppy_sch_w2c_y(cy+load64(p0+8));
    let sx1=puppy_sch_w2c_x(cx+load64(p1));let sy1=puppy_sch_w2c_y(cy+load64(p1+8));
    return puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx0,sy0,sx1,sy1,th,r,g,b);
}

fn puppy_sch_draw_symbol_cached(rgb,cw,ch,srec,cx,cy,selected,hovered) {
    let rot=load64(srec+16);let kind_code=load64(srec+24);
    let bw_w=load64(srec+32);let bh_w=load64(srec+40);
    let cap=puppy_sch_c_strs+load64(srec+96);let cap_w=load64(srec+104);
    let lr=143;let lg=217;let lb=184;
    if selected {lr=180;lg=245;lb=218;}
    else if hovered {lr=165;lg=230;lb=200;}
    let th=2;if puppy_sch_zoom>=120 || selected {th=3;}

    if kind_code==2 {
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-50,0,-26,0,2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,26,0,50,0,2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-26,0,-20,-11,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-20,-11,-12,11,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-12,11,-4,-11,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-4,-11,4,11,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,4,11,12,-11,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,12,-11,20,11,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,20,11,26,0,th,lr,lg,lb);
    }else if kind_code==3 {
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-50,0,-7,0,2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,7,0,50,0,2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-7,-16,-7,16,th+1,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,7,-16,7,16,th+1,lr,lg,lb);
    }else if kind_code==4 || kind_code==5 {
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-50,0,-12,0,2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,12,0,50,0,2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-12,-13,-12,13,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-12,-13,12,0,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-12,13,12,0,th,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,12,-14,12,14,th+1,lr,lg,lb);
        if kind_code==5 {
            puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-2,-18,7,-28,2,240,196,86);
            puppy_sch_crline(rgb,cw,ch,cx,cy,rot,6,-15,15,-25,2,240,196,86);
        }
    }else if kind_code==6 {
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-50,0,-24,0,2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,24,0,50,0,2,lr,lg,lb);
        let k=0;
        while k<4 {
            let ax=-24+k*12;
            puppy_sch_crline(rgb,cw,ch,cx,cy,rot,ax,0,ax+3,-11,th,lr,lg,lb);
            puppy_sch_crline(rgb,cw,ch,cx,cy,rot,ax+3,-11,ax+9,-11,th,lr,lg,lb);
            puppy_sch_crline(rgb,cw,ch,cx,cy,rot,ax+9,-11,ax+12,0,th,lr,lg,lb);
            k=k+1;
        }
    }else if kind_code==7 {
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,0,-50,0,-24,2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,0,24,0,50,2,lr,lg,lb);
        puppy_sch_circle(rgb,cw,ch,0,0,cw,ch,puppy_sch_w2c_x(cx),puppy_sch_w2c_y(cy),puppy_sch_scale(24),2,lr,lg,lb);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-5,-10,5,-10,2,240,176,64);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,0,-15,0,-5,2,240,176,64);
        puppy_sch_crline(rgb,cw,ch,cx,cy,rot,-5,10,5,10,2,180,204,202);
    }else {
        let bw=puppy_sch_scale(bw_w);let bh=puppy_sch_scale(bh_w);
        let sx=puppy_sch_w2c_x(cx)-bw/2;let sy=puppy_sch_w2c_y(cy)-bh/2;
        let br=58;let bg=86;let bb=90;
        if selected {br=118;bg=196;bb=166;}
        else if hovered {br=88;bg=148;bb=136;}
        if sy+bh>0 && sy<ch && sx+bw>0 && sx<cw {
            let cy_top=puppy_limit(sy,0,ch);let cy_bot=puppy_limit(sy+bh,0,ch);
            let cx_l=puppy_limit(sx,0,cw);let cx_r=puppy_limit(sx+bw,0,cw);
            if cy_bot>cy_top && cx_r>cx_l {
                puppy_ui_rect(rgb,cw,ch,cx_l-1,cy_top-1,cx_r-cx_l+2,cy_bot-cy_top+2,br,bg,bb);
                puppy_ui_rect(rgb,cw,ch,cx_l,cy_top,cx_r-cx_l,cy_bot-cy_top,27,40,44);
                let hdr_h=puppy_sch_scale(22);if hdr_h<14 {hdr_h=14;}
                let hdr_bot=puppy_limit(sy+hdr_h,0,ch);
                if hdr_bot>cy_top {
                    let hr=35;let hg=52;let hb=56;
                    if selected {hr=42;hg=74;hb=68;}
                    puppy_ui_rect(rgb,cw,ch,cx_l,cy_top,cx_r-cx_l,hdr_bot-cy_top,hr,hg,hb);
                }
                if sy+16>=0 && sy+16<ch && cx_r-cx_l>12 && cap_w>0 {
                    let tx_l=puppy_limit(sx+6,0,cw);
                    let tc_l=puppy_limit(sx+4,0,cw);let tc_r=puppy_limit(sx+bw-6,0,cw);
                    if tc_r>tc_l {puppy_ui_clipped_text(rgb,cw,ch,tx_l,sy+16,cap,tc_l,tc_r,puppy_toolbar_font,236);}
                }
            }
        }
    }

    if kind_code!=0 && cap_w>0 {
        let sx=puppy_sch_w2c_x(cx);let sy=puppy_sch_w2c_y(cy);
        let cap_y=sy-puppy_sch_scale(22);let cap_x=sx-24;
        if kind_code==5 && (rot==0 || rot==180) {cap_y=sy+puppy_sch_scale(28);}
        else if kind_code==7 || rot==90 || rot==270 {cap_x=sx+puppy_sch_scale(28);cap_y=sy-4;}
        else if kind_code==1 {cap_x=sx-puppy_sch_scale(44);cap_y=sy+puppy_sch_scale(32)+16;}
        if cap_y>=12 && cap_y<ch-4 {
            let tc_l=puppy_limit(cap_x-4,0,cw);let tc_r=puppy_limit(cap_x+140,0,cw);
            if tc_r>tc_l+8 && cap_x>=-40 && cap_x<cw {
                puppy_ui_clipped_text(rgb,cw,ch,cap_x,cap_y,cap,tc_l,tc_r,puppy_toolbar_font,224);
            }
        }
    }

    if selected && kind_code>1 {
        let sx=puppy_sch_w2c_x(cx);let sy=puppy_sch_w2c_y(cy);
        let fw=puppy_sch_scale(64);let fh=puppy_sch_scale(46);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx-fw/2,sy-fh/2,sx+fw/2,sy-fh/2,1,118,196,166);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx-fw/2,sy+fh/2,sx+fw/2,sy+fh/2,1,118,196,166);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx-fw/2,sy-fh/2,sx-fw/2,sy+fh/2,1,118,196,166);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx+fw/2,sy-fh/2,sx+fw/2,sy+fh/2,1,118,196,166);
    }
    return 1;
}

fn puppy_sch_draw_power_flag_cached(rgb,cw,ch,sx,sy,dx,dy,net_name,nw,is_gnd,is_hi) {
    let fr=240;let fg=176;let fb=64;let th=2;let tcol=230;
    if is_hi {fr=255;fg=226;fb=112;th=3;tcol=252;}
    if is_gnd {
        let ex=sx+dx*24;let ey=sy+12;
        if dy>0 {ex=sx;ey=sy+16;}
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx,sy,ex,sy,th,fr,fg,fb);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ex,sy,ex,ey,th,fr,fg,fb);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ex-9,ey,ex+9,ey,th,fr,fg,fb);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ex-5,ey+4,ex+5,ey+4,th,fr,fg,fb);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ex-2,ey+8,ex+2,ey+8,th,fr,fg,fb);
        if nw>0 && ey+20>=0 && ey+20<ch {
            let tl=puppy_limit(ex-30,0,cw);let tr=puppy_limit(ex+40,0,cw);
            if tr>tl+6 && ex-nw/2>=0 && ex+nw/2<=cw {
                puppy_ui_clipped_text(rgb,cw,ch,ex-nw/2,ey+21,net_name,tl,tr,puppy_toolbar_font,tcol);
            }
        }
    }else {
        let ex=sx+dx*24;let ey=sy-14;
        if dy<0 {ex=sx;ey=sy-16;}
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx,sy,ex,sy,th,fr,fg,fb);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ex,sy,ex,ey,th,fr,fg,fb);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ex-9,ey,ex+9,ey,th,fr,fg,fb);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ex-5,ey+4,ex,ey-2,th,fr,fg,fb);
        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ex+5,ey+4,ex,ey-2,th,fr,fg,fb);
        if nw>0 && ey-4>=12 && ey-4<ch {
            let tl=puppy_limit(ex-40,0,cw);let tr=puppy_limit(ex+56,0,cw);
            if tr>tl+6 && ex-nw/2>=0 && ex+nw/2<=cw {
                puppy_ui_clipped_text(rgb,cw,ch,ex-nw/2,ey-5,net_name,tl,tr,puppy_toolbar_font,236);
            }
        }
    }
    return 1;
}

fn puppy_sch_gen_tex() {
    return render_rgba_texture(puppy_device);
}

fn puppy_sch_draw_quad(tex,px,py,qw,qh,win_w,win_h,pw_px,ph_px) {
    let x0=px*pw_px/win_w;let x1=(px+qw)*pw_px/win_w;
    let y0=ph_px-(py+qh)*ph_px/win_h;let y1=ph_px-py*ph_px/win_h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,tex,x0,y0,x1-x0,y1-y0);
}

fn puppy_sch_draw(w,h) {
    if !puppy_sch_open || !puppy_history {return 1;}
    if puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 1;}
    let r=m_take(32);if !puppy_sch_rect(r) {return 1;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let window=load64(puppy_device);
    let win_w=gui_width(window);let win_h=gui_height(window);
    let pw_px=gui_pixel_width(window);let ph_px=gui_pixel_height(window);
    if win_w<=0 || win_h<=0 || pw_px<=0 || ph_px<=0 {return 1;}

    puppy_sch_ensure_cache(0);

    if puppy_sch_fit_pending {
        puppy_sch_fit_pending=0;
        puppy_sch_fit_cached(pw,ph);
    }

    let insp_on=puppy_sch_inspector_active(pw,ph);
    let cr=m_take(32);puppy_sch_canvas_rect(pw,ph,cr);
    let cx0=load64(cr);let cy0=load64(cr+8);let cx1=load64(cr+16);let cy1=load64(cr+24);
    let cw=cx1-cx0;let ch=cy1-cy0;
    let st_y=ph-26;

    puppy_sch_ensure_hi(0,insp_on);
    let hi_net_id="";if puppy_sch_hi_net_id {hi_net_id=puppy_sch_hi_net_id+24;}
    let hi_comp_id="";if puppy_sch_hi_comp_id {hi_comp_id=puppy_sch_hi_comp_id+24;}
    let hi_is_err=puppy_sch_hi_is_err;
    let has_hi=m_len(hi_net_id) || m_len(hi_comp_id);

    // 1. Cached Header + Docked Inspector (only rebuilt on doc/tab/selection/scroll/hover-chrome change)
    let ch_h=41;if insp_on {ch_h=ph;}
    let ch_hov=puppy_sch_hover;if ch_hov>=200 {ch_hov=0;}
    let need_ch=!puppy_sch_chrome_tex || puppy_sch_chrome_pw!=pw || puppy_sch_chrome_ph!=ch_h
        || puppy_sch_chrome_gen!=puppy_doc_gen || puppy_sch_chrome_insp!=insp_on
        || puppy_sch_chrome_tab!=puppy_netlist_tab || puppy_sch_chrome_sel!=puppy_netlist_sel_idx
        || puppy_sch_chrome_scr!=puppy_netlist_scroll || puppy_sch_chrome_dscr!=puppy_netlist_detail_scroll
        || puppy_sch_chrome_tool!=puppy_sch_tool || puppy_sch_chrome_hov!=ch_hov
        || puppy_sch_chrome_studio!=puppy_sch_c_is_studio;
    if need_ch {
        if !puppy_sch_chrome_tex {
            puppy_sch_chrome_tex=puppy_sch_gen_tex();
            if !puppy_sch_chrome_tex {return 0;}
        }
        let ch_rgb=puppy_ui_framebuffer(pw*ch_h*4);if !ch_rgb {return 0;}
        if insp_on {
            puppy_ui_rect(ch_rgb,pw,ch_h,0,0,pw,ch_h,18,27,31);
            let project=puppy_project_ro();
            let elec=puppy_netlist_electrical(project);
            let erc=puppy_netlist_check(project);
            let list_w=puppy_netlist_list_width(pw);
            puppy_netlist_draw_inspector(ch_rgb,pw,ch_h,elec,erc,list_w,cy1,st_y,ch_hov);
        }
        puppy_ui_rect(ch_rgb,pw,ch_h,0,0,pw,40,29,43,48);
        puppy_ui_rect(ch_rgb,pw,ch_h,0,40,pw,1,52,74,78);
        puppy_ui_text(ch_rgb,pw,ch_h,14,25,"Circuit",76);
        puppy_sch_draw_btn(ch_rgb,pw,ch_h,80,58,"Select",puppy_sch_tool==0,ch_hov==1);
        puppy_sch_draw_btn(ch_rgb,pw,ch_h,142,50,"Wire",puppy_sch_tool==1,ch_hov==2);
        puppy_sch_draw_btn(ch_rgb,pw,ch_h,196,38,"NC",puppy_sch_tool==2,ch_hov==3);
        if !puppy_sch_c_is_studio && pw>=920 {
            puppy_sch_draw_btn(ch_rgb,pw,ch_h,246,34,"+R",0,ch_hov==10);
            puppy_sch_draw_btn(ch_rgb,pw,ch_h,284,34,"+C",0,ch_hov==11);
            puppy_sch_draw_btn(ch_rgb,pw,ch_h,322,44,"+LED",0,ch_hov==12);
            puppy_sch_draw_btn(ch_rgb,pw,ch_h,370,36,"+IC",0,ch_hov==13);
            puppy_sch_draw_btn(ch_rgb,pw,ch_h,410,44,"+Hdr",0,ch_hov==14);
            puppy_sch_draw_btn(ch_rgb,pw,ch_h,458,44,"+Net",0,ch_hov==15);
        }
        if !puppy_sch_c_is_studio && pw>=740 {
            puppy_sch_draw_btn(ch_rgb,pw,ch_h,pw-358,88,"Auto-Layout",0,ch_hov==20);
        }
        puppy_sch_draw_btn(ch_rgb,pw,ch_h,pw-266,78,"Inspector",puppy_sch_inspector_open,ch_hov==22);
        puppy_sch_draw_btn(ch_rgb,pw,ch_h,pw-184,36,"Fit",0,ch_hov==21);
        puppy_sch_draw_btn(ch_rgb,pw,ch_h,pw-144,44,"PCB",0,ch_hov==24);
        puppy_sch_draw_btn(ch_rgb,pw,ch_h,pw-96,88,"Back to 3D",0,ch_hov==23);

        if puppy_sch_chrome_pw!=pw || puppy_sch_chrome_ph!=ch_h {
            puppy_ui_upload(puppy_sch_chrome_tex,ch_rgb,pw,ch_h);
            puppy_sch_chrome_pw=pw;puppy_sch_chrome_ph=ch_h;
        }else {
            puppy_ui_upload_sub(puppy_sch_chrome_tex,ch_rgb,pw,ch_h);
        }
        puppy_sch_chrome_gen=puppy_doc_gen;puppy_sch_chrome_insp=insp_on;
        puppy_sch_chrome_tab=puppy_netlist_tab;puppy_sch_chrome_sel=puppy_netlist_sel_idx;
        puppy_sch_chrome_scr=puppy_netlist_scroll;puppy_sch_chrome_dscr=puppy_netlist_detail_scroll;
        puppy_sch_chrome_tool=puppy_sch_tool;puppy_sch_chrome_hov=ch_hov;
        puppy_sch_chrome_studio=puppy_sch_c_is_studio;
    }
    if !puppy_sch_draw_quad(puppy_sch_chrome_tex,px,py,pw,ch_h,win_w,win_h,pw_px,ph_px) {return 0;}

    // 2. Live Schematic Canvas (cw x ch) using flat binary cache + 64-bit dot grid + bbox culling
    let sel_arr=0;let has_sel_arr=0;
    if puppy_sch_sel_ids {sel_arr=j_parse(puppy_sch_sel_ids+24);has_sel_arr=1;}
    let syms_n=puppy_sch_c_syms_n;
    let sel_mask=m_take(syms_n+1);let drag_mask=m_take(syms_n+1);
    gui__zero(sel_mask,syms_n+1);gui__zero(drag_mask,syms_n+1);
    let si=0;let first_sel_srec=0;
    while si<syms_n {
        let srec=puppy_sch_c_syms+si*112;
        let sid=puppy_sch_c_strs+load64(srec+64);
        let in_arr=0;if has_sel_arr {in_arr=puppy_sch_jarr_has(sel_arr,sid);}
        let is_s=in_arr || (si==puppy_sch_sel_sym_idx && !has_sel_arr);
        if is_s {store8(sel_mask+si,1);if !first_sel_srec {first_sel_srec=srec;}}
        if puppy_sch_dragging && (si==puppy_sch_drag_sym_idx || in_arr) {store8(drag_mask+si,1);}
        si=si+1;
    }

    if cw>0 && ch>0 {
        let rgb=puppy_ui_framebuffer(cw*ch*4);if !rgb {return 0;}
        puppy_ui_rect(rgb,cw,ch,0,0,cw,ch,18,27,31);

        // 2x2 dot grid via 64-bit word writes
        let step=puppy_sch_scale(20);if step<14 {step=14;}
        let gx0=puppy_sch_w2c_x(0)%step;if gx0<0 {gx0=gx0+step;}
        let gy0=puppy_sch_w2c_y(0)%step;if gy0<0 {gy0=gy0+step;}
        let dot32=(30)|((45)<<8)|((50)<<16)|(255<<24);
        let dot64=dot32|(dot32<<32);
        let gx=gx0;
        while gx<cw-1 {
            let gy=gy0;
            while gy<ch-1 {
                let p0=rgb+(gy*cw+gx)*4;
                store64(p0,dot64);
                store64(p0+cw*4,dot64);
                gy=gy+step;
            }
            gx=gx+step;
        }

        // Signal wires
        let wi=0;let wn=puppy_sch_c_wires_n;
        while wi<wn {
            let wrec=puppy_sch_c_wires+wi*80;
            let si0=load64(wrec);let pi0=load64(wrec+8);
            let si1=load64(wrec+16);let pi1=load64(wrec+24);
            let sr0=puppy_sch_c_syms+si0*112;let sr1=puppy_sch_c_syms+si1*112;
            let pr0=puppy_sch_c_pins+pi0*96;let pr1=puppy_sch_c_pins+pi1*96;
            let cx_a=load64(sr0);let cy_a=load64(sr0+8);
            if load8(drag_mask+si0) {cx_a=cx_a+puppy_sch_drag_dx;cy_a=cy_a+puppy_sch_drag_dy;}
            let cx_b=load64(sr1);let cy_b=load64(sr1+8);
            if load8(drag_mask+si1) {cx_b=cx_b+puppy_sch_drag_dx;cy_b=cy_b+puppy_sch_drag_dy;}
            let sx0=puppy_sch_w2c_x(cx_a+load64(pr0));let sy0=puppy_sch_w2c_y(cy_a+load64(pr0+8));
            let sx1=puppy_sch_w2c_x(cx_b+load64(pr1));let sy1=puppy_sch_w2c_y(cy_b+load64(pr1+8));
            let minx=sx0;if sx1<minx {minx=sx1;} let maxx=sx0;if sx1>maxx {maxx=sx1;}
            let miny=sy0;if sy1<miny {miny=sy1;} let maxy=sy0;if sy1>maxy {maxy=sy1;}
            if maxx+64>=0 && minx-64<=cw && maxy+48>=0 && miny-48<=ch {
                let dx0=load64(pr0+16);let dy0=load64(pr0+24);
                let dx1=load64(pr1+16);let dy1=load64(pr1+24);
                let wflags=load64(wrec+32);
                let nid=puppy_sch_c_strs+load64(wrec+40);
                let c0id=puppy_sch_c_strs+load64(wrec+64);
                let c1id=puppy_sch_c_strs+load64(wrec+72);
                let wr=118;let wg=220;let wb=182;let wth=2;
                let hi_wire=(m_len(hi_net_id) && m_eq(nid,hi_net_id))
                    || (m_len(hi_comp_id) && (m_eq(c0id,hi_comp_id) || m_eq(c1id,hi_comp_id)));
                if (wflags&2)!=0 {wr=228;wg=84;wb=84;}
                else if (wflags&1)==0 {wr=180;wg=130;wb=90;}
                if hi_wire {
                    wth=3;
                    if hi_is_err {wr=244;wg=96;wb=96;}
                    else {wr=162;wg=250;wb=214;}
                }else if has_hi {
                    wr=62;wg=108;wb=98;wth=1;
                }
                puppy_sch_draw_route(rgb,cw,ch,0,0,cw,ch,sx0,sy0,dx0,dy0,sx1,sy1,dx1,dy1,wth,wr,wg,wb);
                if (wflags&4)!=0 && (puppy_sch_zoom>=45 || hi_wire) {
                    let nw=load64(wrec+56);
                    if nw>0 {
                        let mx=(sx0+dx0*14+sx1+dx1*14)/2;
                        let my=(sy0+sy1)/2-4;
                        if my>=12 && my<ch-4 {
                            let lx=mx-nw/2;
                            if lx>=2 && lx+nw<cw-2 {
                                puppy_ui_rect(rgb,cw,ch,lx-3,my-12,nw+6,14,18,27,31);
                                let tcol=224;if hi_wire {tcol=248;}
                                puppy_ui_clipped_text(rgb,cw,ch,lx,my-1,puppy_sch_c_strs+load64(wrec+48),0,cw,puppy_toolbar_font,tcol);
                            }
                        }
                    }
                }
            }
            wi=wi+1;
        }

        // Symbols, pins, power/GND flags, NC crosses
        let box_live=puppy_sch_box_active && (cg_abs(puppy_sch_box_x1-puppy_sch_box_x0)+cg_abs(puppy_sch_box_y1-puppy_sch_box_y0)>=4);
        let mbx0=puppy_sch_box_x0-cx0;let mbx1=puppy_sch_box_x1-cx0;
        if mbx1<mbx0 {let t=mbx0;mbx0=mbx1;mbx1=t;}
        let mby0=puppy_sch_box_y0-cy0;let mby1=puppy_sch_box_y1-cy0;
        if mby1<mby0 {let t=mby0;mby0=mby1;mby1=t;}

        let ri=0;
        while ri<syms_n {
            let srec=puppy_sch_c_syms+ri*112;
            let cx=load64(srec);let cy=load64(srec+8);
            if load8(drag_mask+ri) {cx=cx+puppy_sch_drag_dx;cy=cy+puppy_sch_drag_dy;}
            let ssx=puppy_sch_w2c_x(cx);let ssy=puppy_sch_w2c_y(cy);
            let sbw=puppy_sch_scale(load64(srec+32));let sbh=puppy_sch_scale(load64(srec+40));
            let cull_hw=sbw/2+180;let cull_hh=sbh/2+120;
            if ssx+cull_hw>=0 && ssx-cull_hw<=cw && ssy+cull_hh>=0 && ssy-cull_hh<=ch {
                let cid=puppy_sch_c_strs+load64(srec+72);
                let is_sel=load8(sel_mask+ri) || (m_len(hi_comp_id) && m_eq(cid,hi_comp_id));
                if box_live {
                    let in_box=puppy_sch_rects_intersect(ssx-sbw/2,ssy-sbh/2,ssx+sbw/2,ssy+sbh/2,mbx0,mby0,mbx1,mby1);
                    if puppy_sch_box_additive {if in_box {is_sel=1;}}
                    else {is_sel=in_box;}
                }
                let is_hov=(ri==puppy_sch_hover-200);
                puppy_sch_draw_symbol_cached(rgb,cw,ch,srec,cx,cy,is_sel,is_hov);

                let kind_code=load64(srec+24);
                let pstart=load64(srec+48);let pt=load64(srec+56);let pi=0;
                while pi<pt {
                    let prec=puppy_sch_c_pins+(pstart+pi)*96;
                    let sx=puppy_sch_w2c_x(cx+load64(prec));
                    let sy=puppy_sch_w2c_y(cy+load64(prec+8));
                    let ddx=load64(prec+16);let ddy=load64(prec+24);let side=load64(prec+32);
                    let pflags=load64(prec+40);
                    let is_nc=(pflags&1)!=0;
                    let is_pwr=(pflags&2)!=0;
                    let is_gnd=(pflags&4)!=0;
                    let is_err_n=(pflags&8)!=0;
                    let has_net=(pflags&16)!=0;
                    let nid=puppy_sch_c_strs+load64(prec+48);
                    let pin_hi=(m_len(hi_net_id) && m_len(nid) && m_eq(nid,hi_net_id));

                    if kind_code==0 || kind_code==1 {
                        let bx=sx-ddx*18;let by=sy-ddy*18;
                        let lr=140;let lg=174;let lb=174;let lth=2;
                        if pin_hi {lr=255;lg=226;lb=112;lth=3;}
                        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,bx,by,sx,sy,lth,lr,lg,lb);
                        if kind_code==0 && puppy_sch_zoom>=60 && sy+5>=0 && sy+5<ch {
                            let pnw=load64(prec+80);
                            if pnw>0 {
                                let tx=bx+6;if side==1 {tx=bx-6-pnw;}
                                if tx>=0 && tx+pnw<=cw {
                                    puppy_ui_clipped_text(rgb,cw,ch,tx,sy+5,puppy_sch_c_strs+load64(prec+72),0,cw,puppy_toolbar_font,210);
                                }
                            }
                        }
                    }

                    let pr=236;let pg=170;let pb=62;let dot=7;
                    if is_nc {pr=126;pg=146;pb=150;}
                    else if has_net {
                        if is_err_n {pr=228;pg=84;pb=84;}
                        else if is_pwr {pr=240;pg=176;pb=64;}
                        else {pr=118;pg=220;pb=182;}
                    }
                    if pin_hi {
                        dot=11;
                        if hi_is_err {pr=255;pg=112;pb=112;}
                        else if is_pwr {pr=255;pg=226;pb=112;}
                        else {pr=162;pg=252;pb=216;}
                    }
                    if (ri==puppy_sch_wire_from_sym && pi==puppy_sch_wire_from_pin)
                        || (ri==puppy_sch_hover_pin_sym && pi==puppy_sch_hover_pin_idx) {
                        dot=11;pr=190;pg=252;pb=226;
                    }
                    if sx-dot/2>=0 && sx+dot/2<cw && sy-dot/2>=0 && sy+dot/2<ch {
                        puppy_ui_rect(rgb,cw,ch,sx-dot/2,sy-dot/2,dot,dot,pr,pg,pb);
                    }
                    if is_nc {
                        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx+ddx*4-4,sy+ddy*4-4,sx+ddx*4+4,sy+ddy*4+4,2,236,170,62);
                        puppy_sch_line(rgb,cw,ch,0,0,cw,ch,sx+ddx*4-4,sy+ddy*4+4,sx+ddx*4+4,sy+ddy*4-4,2,236,170,62);
                    }else if is_pwr {
                        puppy_sch_draw_power_flag_cached(rgb,cw,ch,sx,sy,ddx,ddy,puppy_sch_c_strs+load64(prec+56),load64(prec+64),is_gnd,pin_hi);
                    }
                    pi=pi+1;
                }
            }
            ri=ri+1;
        }

        // Rubber-band live wire preview
        if puppy_sch_tool==1 && puppy_sch_wire_from_sym>=0 && puppy_sch_wire_from_sym<syms_n {
            let sr=puppy_sch_c_syms+puppy_sch_wire_from_sym*112;
            let pstart=load64(sr+48);let pt=load64(sr+56);
            if puppy_sch_wire_from_pin>=0 && puppy_sch_wire_from_pin<pt {
                let prec=puppy_sch_c_pins+(pstart+puppy_sch_wire_from_pin)*96;
                let ax=puppy_sch_w2c_x(load64(sr)+load64(prec));
                let ay=puppy_sch_w2c_y(load64(sr+8)+load64(prec+8));
                let bx=puppy_pointer_x-px-cx0;let by=puppy_pointer_y-py-cy0;
                puppy_sch_line(rgb,cw,ch,0,0,cw,ch,ax,ay,bx,ay,2,180,250,220);
                puppy_sch_line(rgb,cw,ch,0,0,cw,ch,bx,ay,bx,by,2,180,250,220);
            }
        }

        if box_live {
            puppy_sch_draw_marquee_rect(rgb,cw,ch,0,0,cw,ch,puppy_sch_box_x0-cx0,puppy_sch_box_y0-cy0,puppy_sch_box_x1-cx0,puppy_sch_box_y1-cy0);
        }

        if !syms_n {
            puppy_ui_tinted_text(rgb,cw,ch,20,34,"Empty circuit — use +R / +C / +LED / +IC / +Hdr or click Auto-Layout.",cw-16,puppy_toolbar_font,164);
        }

        if !puppy_sch_tex {
            puppy_sch_tex=puppy_sch_gen_tex();
            if !puppy_sch_tex {return 0;}
        }
        if puppy_sch_tex_w!=cw || puppy_sch_tex_h!=ch {
            puppy_ui_upload(puppy_sch_tex,rgb,cw,ch);
            puppy_sch_tex_w=cw;puppy_sch_tex_h=ch;
        }else {
            puppy_ui_upload_sub(puppy_sch_tex,rgb,cw,ch);
        }
        if !puppy_sch_draw_quad(puppy_sch_tex,px+cx0,py+cy0,cw,ch,win_w,win_h,pw_px,ph_px) {return 0;}
    }

    // 3. Cached Bottom Status Bar (pw x 26)
    let ftr_h=26;
    let need_ftr=!puppy_sch_ftr_tex || puppy_sch_ftr_pw!=pw
        || puppy_sch_ftr_gen!=puppy_doc_gen || puppy_sch_ftr_tool!=puppy_sch_tool
        || puppy_sch_ftr_zoom!=puppy_sch_zoom || puppy_sch_ftr_wf!=puppy_sch_wire_from_sym
        || puppy_sch_ftr_sver!=puppy_sch_sel_ver || puppy_sch_ftr_sidx!=puppy_sch_sel_sym_idx
        || puppy_sch_ftr_errs!=puppy_sch_c_errs || puppy_sch_ftr_warns!=puppy_sch_c_warns;
    if need_ftr {
        if !puppy_sch_ftr_tex {
            puppy_sch_ftr_tex=puppy_sch_gen_tex();
            if !puppy_sch_ftr_tex {return 0;}
        }
        let frgb=m_take(pw*ftr_h*4);
        puppy_ui_rect(frgb,pw,ftr_h,0,0,pw,1,48,68,72);
        puppy_ui_rect(frgb,pw,ftr_h,0,1,pw,25,25,36,40);
        let hint="Drag canvas to box-select · Drag symbol to move · Shift+click multi · R rotate · W wire";
        let sel_cnt=puppy_sch_sel_count();
        if puppy_sch_tool==1 && puppy_sch_wire_from_sym>=0 {hint="Click destination pin to connect wire (Esc cancels)";}
        else if puppy_sch_tool==1 {hint="Wire tool: click first pin to start trace";}
        else if puppy_sch_tool==2 {hint="No-Connect tool: click pin to toggle NC flag";}
        else if sel_cnt>1 {
            hint=m_cat(m_int(sel_cnt)," symbols selected  (Drag move · Arrows nudge · R rotate · Del remove)");
        }else if (sel_cnt==1 || (puppy_sch_sel_sym_idx>=0 && puppy_sch_sel_sym_idx<syms_n)) && first_sel_srec {
            let sref=puppy_sch_c_strs+load64(first_sel_srec+80);
            let sval=puppy_sch_c_strs+load64(first_sel_srec+88);
            hint=m_cat(sref,m_cat(" · ",m_cat(sval,"   (R rotate, Del remove from sheet)")));
        }
        puppy_ui_clipped_text(frgb,pw,ftr_h,14,18,hint,12,pw-200,puppy_toolbar_font,184);
        puppy_ui_tinted_text(frgb,pw,ftr_h,pw-184,18,m_cat(m_int(puppy_sch_zoom),"%"),pw-124,puppy_toolbar_font,156);

        let er=74;let eg=196;let eb=122;let elbl="ERC: OK";
        if puppy_sch_c_errs>0 {er=224;eg=82;eb=82;elbl=m_cat("ERC: ",m_cat(m_int(puppy_sch_c_errs)," err"));}
        else if puppy_sch_c_warns>0 {er=236;eg=170;eb=62;elbl=m_cat("ERC: ",m_cat(m_int(puppy_sch_c_warns)," warn"));}
        puppy_ui_rect(frgb,pw,ftr_h,pw-118,4,108,18,36,52,56);
        puppy_ui_rect(frgb,pw,ftr_h,pw-112,9,8,8,er,eg,eb);
        puppy_ui_tinted_text(frgb,pw,ftr_h,pw-98,18,elbl,pw-12,puppy_toolbar_font,220);

        if puppy_sch_ftr_pw!=pw {
            puppy_ui_upload(puppy_sch_ftr_tex,frgb,pw,ftr_h);
            puppy_sch_ftr_pw=pw;
        }else {
            puppy_ui_upload_sub(puppy_sch_ftr_tex,frgb,pw,ftr_h);
        }
        puppy_sch_ftr_gen=puppy_doc_gen;puppy_sch_ftr_tool=puppy_sch_tool;
        puppy_sch_ftr_zoom=puppy_sch_zoom;puppy_sch_ftr_wf=puppy_sch_wire_from_sym;
        puppy_sch_ftr_sver=puppy_sch_sel_ver;puppy_sch_ftr_sidx=puppy_sch_sel_sym_idx;
        puppy_sch_ftr_errs=puppy_sch_c_errs;puppy_sch_ftr_warns=puppy_sch_c_warns;
    }
    return puppy_sch_draw_quad(puppy_sch_ftr_tex,px,py+st_y,pw,ftr_h,win_w,win_h,pw_px,ph_px);
}

// --- Interactive Event Handling ---
fn puppy_sch_find_pin_under(project,lx,ly,out_pair) {
    let elec=puppy_netlist_electrical(project);
    let sheet=puppy_sch_display_sheet(project);
    let pls=j_get(sheet,"placements");
    let pl=pc_first(pls);let idx=0;
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let cx=j_integer(pl,"x");let cy=j_integer(pl,"y");
            let sym=puppy_sch_infer_symbol(comp,pl);
            let rot=puppy_sch_norm_rot(j_integer(pl,"rotation"));
            let pa=puppy_sch_symbol_pins(comp,sym,rot);
            let pi=0;let pt=cg_count(pa);
            while pi<pt {
                let prec=cg_at(pa,pi);
                let sx=puppy_sch_w2s_x(cx+load64(prec+8));
                let sy=puppy_sch_w2s_y(cy+load64(prec+16));
                if cg_abs(lx-sx)<=11 && cg_abs(ly-sy)<=11 {
                    store64(out_pair,idx);store64(out_pair+8,pi);
                    return 1;
                }
                pi=pi+1;
            }
        }
        idx=idx+1;pl=load64(pl+24);
    }
    return 0;
}

fn puppy_sch_find_sym_under(project,lx,ly) {
    let elec=puppy_netlist_electrical(project);
    let sheet=puppy_sch_display_sheet(project);
    let wh=m_take(16);
    let pl=pc_first(j_get(sheet,"placements"));let idx=0;
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let sym=puppy_sch_infer_symbol(comp,pl);
            let rot=puppy_sch_norm_rot(j_integer(pl,"rotation"));
            puppy_sch_symbol_bounds(comp,sym,rot,wh);
            let sx=puppy_sch_w2s_x(j_integer(pl,"x"));let sy=puppy_sch_w2s_y(j_integer(pl,"y"));
            let bw=puppy_sch_scale(load64(wh));let bh=puppy_sch_scale(load64(wh+8));
            if lx>=sx-bw/2-8 && lx<=sx+bw/2+8 && ly>=sy-bh/2-8 && ly<=sy+bh/2+8 {return idx;}
        }
        idx=idx+1;pl=load64(pl+24);
    }
    return -1;
}

fn puppy_sch_quick_add(project,kind_idx) {
    let updated=j_parse(j_encode(project));
    let elec=puppy_netlist_ensure(updated);
    let comps=j_get(elec,"components");
    let ref_pre="U";let val="IC";let fp="SOIC-8";let sym="ic";let pc=4;
    if kind_idx==0 {ref_pre="R";val="10k";fp="0603";sym="resistor";pc=2;}
    else if kind_idx==1 {ref_pre="C";val="100nF";fp="0603";sym="capacitor";pc=2;}
    else if kind_idx==2 {ref_pre="LED";val="Green";fp="0603_LED";sym="led";pc=2;}
    else if kind_idx==4 {ref_pre="J";val="Header_1x02";fp="PinHeader_1x02";sym="connector";pc=2;}
    let nref=puppy_netlist_next_ref(comps,ref_pre);
    let cid=m_take(8);store64(cid,0);
    if !puppy_netlist_add_component(updated,"",nref,val,fp,"",0,pc,cid) {
        return puppy_title(project,cg_error);
    }
    let sheet=puppy_sch_ensure_editable_sheet(updated,"");
    if sheet {
        let pls=j_get(sheet,"placements");
        let n=cg_j_count(pls);
        let px=puppy_sch_snap(140+(n%4)*240);
        let py=puppy_sch_snap(120+(n/4)*180);
        let sid_ptr=m_take(8);store64(sid_ptr,0);
        if puppy_sch_place_symbol(updated,j_string(sheet,"id"),load64(cid),px,py,0,sym,1,sid_ptr) {
            let nidx=cg_j_count(j_get(sheet,"placements"))-1;
            let nsid=load64(sid_ptr);
            if nsid && m_len(nsid) {puppy_sch_sel_set_one(nsid,nidx);}
            else {puppy_sch_sel_clear();puppy_sch_sel_sym_idx=nidx;}
        }
    }
    puppy_push(updated);
    return puppy_title(updated,m_cat("Added ",nref));
}

fn puppy_sch_nth_placement(sheet,idx) {
    let p=pc_first(j_get(sheet,"placements"));let i=0;
    while p && i<idx {p=load64(p+24);i=i+1;}
    return p;
}

fn puppy_sch_find_pin_cached(lx,ly,out_pair) {
    let idx=0;let n=puppy_sch_c_syms_n;
    while idx<n {
        let srec=puppy_sch_c_syms+idx*112;
        let cx=load64(srec);let cy=load64(srec+8);
        let sx_c=puppy_sch_w2s_x(cx);let sy_c=puppy_sch_w2s_y(cy);
        let hw=puppy_sch_scale(load64(srec+32))/2+36;
        let hh=puppy_sch_scale(load64(srec+40))/2+36;
        if lx>=sx_c-hw && lx<=sx_c+hw && ly>=sy_c-hh && ly<=sy_c+hh {
            let pstart=load64(srec+48);let pt=load64(srec+56);let pi=0;
            while pi<pt {
                let prec=puppy_sch_c_pins+(pstart+pi)*96;
                let sx=puppy_sch_w2s_x(cx+load64(prec));
                let sy=puppy_sch_w2s_y(cy+load64(prec+8));
                if cg_abs(lx-sx)<=11 && cg_abs(ly-sy)<=11 {
                    store64(out_pair,idx);store64(out_pair+8,pi);
                    return 1;
                }
                pi=pi+1;
            }
        }
        idx=idx+1;
    }
    return 0;
}

fn puppy_sch_find_sym_cached(lx,ly) {
    let idx=0;let n=puppy_sch_c_syms_n;
    while idx<n {
        let srec=puppy_sch_c_syms+idx*112;
        let sx=puppy_sch_w2s_x(load64(srec));let sy=puppy_sch_w2s_y(load64(srec+8));
        let bw=puppy_sch_scale(load64(srec+32));let bh=puppy_sch_scale(load64(srec+40));
        if lx>=sx-bw/2-8 && lx<=sx+bw/2+8 && ly>=sy-bh/2-8 && ly<=sy+bh/2+8 {return idx;}
        idx=idx+1;
    }
    return -1;
}

fn puppy_sch_apply_drag_move(wx,wy) {
    let r=m_take(32);if !puppy_sch_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);
    let lx=wx-px;let ly=wy-py;
    if puppy_sch_panning {
        puppy_sch_pan_x=puppy_sch_pan_x-((lx-puppy_sch_pan_sx)*100)/puppy_sch_zoom;
        puppy_sch_pan_y=puppy_sch_pan_y-((ly-puppy_sch_pan_sy)*100)/puppy_sch_zoom;
        puppy_sch_pan_sx=lx;puppy_sch_pan_sy=ly;
        return 1;
    }
    if puppy_sch_box_active {
        puppy_sch_box_x1=lx;puppy_sch_box_y1=ly;
        return 1;
    }
    if puppy_sch_dragging {
        let dx=lx-puppy_sch_drag_start_mx;let dy=ly-puppy_sch_drag_start_my;
        if cg_abs(dx)+cg_abs(dy)>=4 {puppy_sch_drag_moved=1;}
        let nwx=puppy_sch_snap(puppy_sch_drag_orig_x+(dx*100)/puppy_sch_zoom);
        let nwy=puppy_sch_snap(puppy_sch_drag_orig_y+(dy*100)/puppy_sch_zoom);
        puppy_sch_drag_dx=nwx-puppy_sch_drag_orig_x;
        puppy_sch_drag_dy=nwy-puppy_sch_drag_orig_y;
        return 1;
    }
    return 0;
}

fn puppy_sch_apply_hover_move(mx,my) {
    let r=m_take(32);if !puppy_sch_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let cr=m_take(32);puppy_sch_canvas_rect(pw,ph,cr);
    let cx0=load64(cr);let cy0=load64(cr+8);let cx1=load64(cr+16);let cy1=load64(cr+24);
    let old_hov=puppy_sch_hover;
    let old_psym=puppy_sch_hover_pin_sym;let old_pidx=puppy_sch_hover_pin_idx;
    if mx>=px && mx<px+pw && my>=py && my<py+ph {
        puppy_sch_ensure_cache(0);
        let lx=mx-px;let ly=my-py;
        puppy_sch_hover=puppy_sch_hit_id_cached(puppy_sch_c_is_studio,lx,ly,pw,ph);
        puppy_sch_hover_pin_sym=-1;puppy_sch_hover_pin_idx=-1;
        if lx>=cx0 && lx<cx1 && ly>=cy0 && ly<cy1 {
            let pair=m_take(16);
            if puppy_sch_find_pin_cached(lx,ly,pair) {
                puppy_sch_hover_pin_sym=load64(pair);puppy_sch_hover_pin_idx=load64(pair+8);
            }else {
                let sidx=puppy_sch_find_sym_cached(lx,ly);
                if sidx>=0 {puppy_sch_hover=200+sidx;}
            }
        }
        if puppy_sch_tool==1 && puppy_sch_wire_from_sym>=0 {return 1;}
        if puppy_sch_hover!=old_hov || puppy_sch_hover_pin_sym!=old_psym || puppy_sch_hover_pin_idx!=old_pidx {return 1;}
        return 0;
    }
    if old_hov || old_psym>=0 {
        puppy_sch_hover=0;puppy_sch_hover_pin_sym=-1;puppy_sch_hover_pin_idx=-1;return 1;
    }
    return 0;
}

fn puppy_sch_event(event) {
    if !puppy_sch_open || !puppy_history {return 0;}
    if puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 0;}
    let kind=gui_event_kind(event);
    let r=m_take(32);if !puppy_sch_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let insp_on=puppy_sch_inspector_active(pw,ph);
    let cr=m_take(32);puppy_sch_canvas_rect(pw,ph,cr);
    let cx0=load64(cr);let cy0=load64(cr+8);let cx1=load64(cr+16);let cy1=load64(cr+24);

    if puppy_sch_panning {
        if kind==GUI_MOUSE_MOVE {return puppy_sch_apply_drag_move(gui_event_x(event),gui_event_y(event));}
        if kind==GUI_MOUSE_UP {puppy_sch_panning=0;return 1;}
    }

    if puppy_sch_box_active {
        if kind==GUI_MOUSE_MOVE {return puppy_sch_apply_drag_move(gui_event_x(event),gui_event_y(event));}
        if kind==GUI_MOUSE_UP && gui_event_button(event)==1 {
            let x0=puppy_sch_box_x0;let y0=puppy_sch_box_y0;
            let x1=puppy_sch_box_x1;let y1=puppy_sch_box_y1;
            let additive=puppy_sch_box_additive;
            puppy_sch_box_active=0;
            puppy_sch_ensure_cache(0);
            if cg_abs(x1-x0)+cg_abs(y1-y0)>=4 {
                let bx0=x0;let bx1=x1;if bx1<bx0 {bx0=x1;bx1=x0;}
                let by0=y0;let by1=y1;if by1<by0 {by0=y1;by1=y0;}
                let next=j_array();
                if additive && puppy_sch_sel_ids {next=j_parse(puppy_sch_sel_ids+24);}
                let i=0;let last_idx=-1;
                while i<puppy_sch_c_syms_n {
                    let srec=puppy_sch_c_syms+i*112;
                    let sx=puppy_sch_w2s_x(load64(srec));let sy=puppy_sch_w2s_y(load64(srec+8));
                    let bw=puppy_sch_scale(load64(srec+32));let bh=puppy_sch_scale(load64(srec+40));
                    if puppy_sch_rects_intersect(sx-bw/2,sy-bh/2,sx+bw/2,sy+bh/2,bx0,by0,bx1,by1) {
                        let sid=puppy_sch_c_strs+load64(srec+64);
                        if !puppy_sch_jarr_has(next,sid) {j_add(next,0,j_text(sid));}
                        last_idx=i;
                    }
                    i=i+1;
                }
                puppy_sch_sel_set(next);
                if last_idx>=0 {puppy_sch_sel_sym_idx=last_idx;}
                else if !puppy_sch_sel_ids {puppy_sch_sel_sym_idx=-1;}
            }else if !additive {
                puppy_sch_sel_clear();
            }
            return 1;
        }
    }

    if puppy_sch_dragging {
        if kind==GUI_MOUSE_MOVE {return puppy_sch_apply_drag_move(gui_event_x(event),gui_event_y(event));}
        if kind==GUI_MOUSE_UP && gui_event_button(event)==1 {
            let moved=puppy_sch_drag_moved;
            let idx=puppy_sch_drag_sym_idx;
            let ddx=puppy_sch_drag_dx;let ddy=puppy_sch_drag_dy;
            let collapse=puppy_sch_drag_collapse;
            puppy_sch_dragging=0;puppy_sch_drag_dx=0;puppy_sch_drag_dy=0;puppy_sch_drag_collapse=0;
            let project=cad_project_open(puppy_history+24);
            if moved && (ddx!=0 || ddy!=0) && !cad_project_is_studio(project) {
                let updated=j_parse(j_encode(project));
                let sheet=puppy_sch_active_sheet(updated);
                if !sheet {
                    puppy_sch_generate(updated,"sheet-1","Main Schematic",0);
                    sheet=puppy_sch_active_sheet(updated);
                }
                let pl=pc_first(j_get(sheet,"placements"));let i=0;let changed=0;
                while pl {
                    if i==idx || puppy_sch_sel_has(j_string(pl,"id")) {
                        cg_j_int(pl,"x",j_integer(pl,"x")+ddx);
                        cg_j_int(pl,"y",j_integer(pl,"y")+ddy);
                        changed=1;
                    }
                    i=i+1;pl=load64(pl+24);
                }
                if changed {puppy_push(updated);}
            }else if !moved && collapse {
                let sheet=puppy_sch_display_sheet(project);
                let pl=puppy_sch_nth_placement(sheet,idx);
                if pl {puppy_sch_sel_set_one(j_string(pl,"id"),idx);}
            }
            return 1;
        }
    }

    if kind==GUI_FOCUS && !gui_event_code(event) {
        puppy_sch_dragging=0;puppy_sch_drag_dx=0;puppy_sch_drag_dy=0;puppy_sch_drag_collapse=0;
        puppy_sch_box_active=0;puppy_sch_panning=0;return 1;
    }

    if kind==GUI_KEY_DOWN && !puppy_number_text && !puppy_search_active && !puppy_design_focus {
        let project=cad_project_open(puppy_history+24);
        let code=gui_event_code(event);let mods=gui_event_modifiers(event);
        if code==GUI_KEY_ESCAPE {
            if puppy_sch_box_active {puppy_sch_box_active=0;return 1;}
            if puppy_sch_wire_from_sym>=0 {
                puppy_sch_wire_from_sym=-1;puppy_sch_wire_from_pin=-1;return 1;
            }
            if puppy_sch_tool!=0 {
                puppy_sch_tool=0;return puppy_title(project,"Select tool");
            }
            if puppy_sch_sel_count()>0 || puppy_sch_sel_sym_idx>=0 {
                puppy_sch_sel_clear();return puppy_title(project,"Selection cleared");
            }
            puppy_sch_open=0;puppy_toolbar_dirty=1;
            return puppy_title(project,"Circuit closed");
        }
        if code==4 && (mods&192) && !(mods&0x303) { // Ctrl+A select all symbols
            let sheet=puppy_sch_display_sheet(project);
            let arr=j_array();let pl=pc_first(j_get(sheet,"placements"));let i=0;let last_i=-1;
            while pl {
                let sid=j_string(pl,"id");
                if m_len(sid) {j_add(arr,0,j_text(sid));last_i=i;}
                i=i+1;pl=load64(pl+24);
            }
            puppy_sch_sel_set(arr);
            puppy_sch_sel_sym_idx=last_i;
            return puppy_title(project,m_cat("Selected ",m_cat(m_int(cg_j_count(arr))," symbols")));
        }
        if !(mods&0x3c3) {
            if code==30 || code==22 {puppy_sch_tool=0;puppy_sch_wire_from_sym=-1;return 1;} // 1 or S -> Select
            if code==26 {puppy_sch_tool=1;puppy_sch_wire_from_sym=-1;return 1;} // W
            if code==27 {puppy_sch_tool=2;puppy_sch_wire_from_sym=-1;return 1;} // X
            let has_sel=puppy_sch_sel_count()>0 || puppy_sch_sel_sym_idx>=0;
            if !cad_project_is_studio(project) && has_sel {
                if code==21 { // R rotate all selected
                    let updated=j_parse(j_encode(project));
                    let sheet=puppy_sch_active_sheet(updated);
                    if !sheet {
                        puppy_sch_generate(updated,"sheet-1","Main Schematic",0);
                        sheet=puppy_sch_active_sheet(updated);
                    }
                    let pl=pc_first(j_get(sheet,"placements"));let i=0;let cnt=0;let last_nr=0;
                    while pl {
                        let match=puppy_sch_sel_has(j_string(pl,"id")) || (i==puppy_sch_sel_sym_idx && !puppy_sch_sel_ids);
                        if match {
                            last_nr=puppy_sch_norm_rot(j_integer(pl,"rotation")+90);
                            cg_j_int(pl,"rotation",last_nr);
                            cnt=cnt+1;
                        }
                        i=i+1;pl=load64(pl+24);
                    }
                    if cnt {
                        puppy_push(updated);
                        if cnt>1 {return puppy_title(updated,m_cat("Rotated ",m_cat(m_int(cnt)," symbols")));}
                        return puppy_title(updated,m_cat("Rotated ",m_cat(m_int(last_nr)," deg")));
                    }
                }
                if code==GUI_KEY_LEFT || code==GUI_KEY_RIGHT || code==GUI_KEY_UP_ARROW || code==GUI_KEY_DOWN_ARROW {
                    let dx=0;let dy=0;
                    if code==GUI_KEY_LEFT {dx=-20;}
                    else if code==GUI_KEY_RIGHT {dx=20;}
                    else if code==GUI_KEY_UP_ARROW {dy=-20;}
                    else if code==GUI_KEY_DOWN_ARROW {dy=20;}
                    let updated=j_parse(j_encode(project));
                    let sheet=puppy_sch_active_sheet(updated);
                    if !sheet {
                        puppy_sch_generate(updated,"sheet-1","Main Schematic",0);
                        sheet=puppy_sch_active_sheet(updated);
                    }
                    let pl=pc_first(j_get(sheet,"placements"));let i=0;let cnt=0;
                    while pl {
                        let match=puppy_sch_sel_has(j_string(pl,"id")) || (i==puppy_sch_sel_sym_idx && !puppy_sch_sel_ids);
                        if match {
                            cg_j_int(pl,"x",j_integer(pl,"x")+dx);
                            cg_j_int(pl,"y",j_integer(pl,"y")+dy);
                            cnt=cnt+1;
                        }
                        i=i+1;pl=load64(pl+24);
                    }
                    if cnt {
                        puppy_push(updated);
                        if cnt>1 {return puppy_title(updated,m_cat("Moved ",m_cat(m_int(cnt)," symbols")));}
                        return puppy_title(updated,"Moved symbol");
                    }
                }
                if code==76 || code==42 { // Delete / Backspace -> remove all selected symbols from sheet
                    let updated=j_parse(j_encode(project));
                    let sheet=puppy_sch_active_sheet(updated);
                    if !sheet {
                        puppy_sch_generate(updated,"sheet-1","Main Schematic",0);
                        sheet=puppy_sch_active_sheet(updated);
                    }
                    let kept_pls=j_array();
                    let rm_ids=j_object();
                    let pl=pc_first(j_get(sheet,"placements"));let i=0;let rm_cnt=0;
                    while pl {
                        let sid=j_string(pl,"id");
                        let match=puppy_sch_sel_has(sid) || (i==puppy_sch_sel_sym_idx && !puppy_sch_sel_ids);
                        if match {
                            if m_len(sid) {cg_j_int(rm_ids,sid,1);}
                            rm_cnt=rm_cnt+1;
                        }else {
                            j_add(kept_pls,0,j_parse(j_encode(pl)));
                        }
                        i=i+1;pl=load64(pl+24);
                    }
                    if rm_cnt {
                        cg_j_set(sheet,"placements",kept_pls);
                        let conns=j_get(sheet,"connections");
                        let kept_conns=j_array();
                        let lk=pc_first(conns);
                        while lk {
                            let ends=j_get(lk,"ends");
                            let e0=pc_first(ends);let e1=0;if e0 {e1=load64(e0+24);}
                            let drop=0;
                            if e0 && j_get(rm_ids,j_string(e0,"symbol_id")) {drop=1;}
                            if e1 && j_get(rm_ids,j_string(e1,"symbol_id")) {drop=1;}
                            if !drop {j_add(kept_conns,0,j_parse(j_encode(lk)));}
                            lk=load64(lk+24);
                        }
                        cg_j_set(sheet,"connections",kept_conns);
                        puppy_sch_sel_clear();
                        puppy_push(updated);
                        if rm_cnt>1 {return puppy_title(updated,m_cat("Removed ",m_cat(m_int(rm_cnt)," symbols from sheet")));}
                        return puppy_title(updated,"Removed symbol from sheet");
                    }
                }
            }
        }
    }

    let mx=puppy_pointer_x;let my=puppy_pointer_y;
    if kind==GUI_MOUSE_MOVE {return puppy_sch_apply_hover_move(mx,my);}

    if kind==GUI_WHEEL && mx>=px && mx<px+pw && my>=py && my<py+ph {
        let lx=mx-px;let ly=my-py;
        if insp_on {
            let list_w=puppy_netlist_list_width(pw);
            if lx>=0 && lx<list_w && ly>=69 && ly<ph-26 {
                puppy_netlist_scroll=puppy_netlist_scroll-gui_event_dy(event);
                if puppy_netlist_scroll<0 {puppy_netlist_scroll=0;}
                return 1;
            }
            if lx>list_w && ly>=cy1 && ly<ph-26 {
                puppy_netlist_detail_scroll=puppy_netlist_detail_scroll-gui_event_dy(event);
                if puppy_netlist_detail_scroll<0 {puppy_netlist_detail_scroll=0;}
                return 1;
            }
        }
        if lx>=cx0 && lx<cx1 && ly>=cy0 && ly<cy1 {
            let wx=puppy_sch_s2w_x(lx);let wy=puppy_sch_s2w_y(ly);
            let step=puppy_limit(puppy_sch_zoom/7,5,32);
            let nz=puppy_limit(puppy_sch_zoom+gui_event_dy(event)*step,20,300);
            if nz!=puppy_sch_zoom {
                puppy_sch_zoom=nz;
                puppy_sch_pan_x=wx-((lx-puppy_sch_cx0)*100)/nz;
                puppy_sch_pan_y=wy-((ly-puppy_sch_cy0)*100)/nz;
            }
            return 1;
        }
        return 0;
    }

    if kind==GUI_MOUSE_DOWN && mx>=px && mx<px+pw && my>=py && my<py+ph {
        puppy_design_focus=0;
        let lx=mx-px;let ly=my-py;let btn=gui_event_button(event);
        if (btn==2 || btn==3) && lx>=cx0 && lx<cx1 && ly>=cy0 && ly<cy1 {
            puppy_sch_panning=1;puppy_sch_pan_sx=lx;puppy_sch_pan_sy=ly;return 1;
        }
        if btn!=1 {return 1;}
        let project=cad_project_open(puppy_history+24);
        let hid=puppy_sch_hit_id(project,lx,ly,pw,ph);
        if hid==1 {puppy_sch_tool=0;puppy_sch_wire_from_sym=-1;return 1;}
        if hid==2 {puppy_sch_tool=1;puppy_sch_wire_from_sym=-1;return 1;}
        if hid==3 {puppy_sch_tool=2;puppy_sch_wire_from_sym=-1;return 1;}
        if hid>=10 && hid<=14 && !cad_project_is_studio(project) {return puppy_sch_quick_add(project,hid-10);}
        if hid==15 && !cad_project_is_studio(project) {
            let updated=j_parse(j_encode(project));
            let elec=puppy_netlist_ensure(updated);
            let nname=puppy_netlist_next_net_name(j_get(elec,"nets"),"NET");
            if puppy_netlist_add_net(updated,"",nname,"",0,0) {
                puppy_sch_inspector_open=1;
                puppy_netlist_tab=0;
                puppy_netlist_sel_idx=cg_j_count(j_get(elec,"nets"))-1;
                puppy_netlist_detail_scroll=0;
                puppy_sch_sel_clear();
                puppy_sch_fit_pending=1;
                puppy_push(updated);
                return puppy_title(updated,m_cat("Added net ",nname));
            }
            return puppy_title(project,cg_error);
        }
        if hid==20 && !cad_project_is_studio(project) {
            let updated=j_parse(j_encode(project));
            let sheet=puppy_sch_active_sheet(updated);
            let sid=j_string(sheet,"id");let sname=j_string(sheet,"name");
            puppy_sch_generate(updated,sid,sname,0);
            puppy_push(updated);
            puppy_sch_fit_pending=1;
            return puppy_title(updated,"Auto-generated schematic from netlist");
        }
        if hid==21 {puppy_sch_fit_now(project,pw,ph);return 1;}
        if hid==22 {
            puppy_sch_inspector_open=!puppy_sch_inspector_open;
            puppy_sch_fit_now(project,pw,ph);
            let msg="Inspector shown";if !puppy_sch_inspector_open {msg="Inspector hidden";}
            return puppy_title(project,msg);
        }
        if hid==24 {return puppy_pcb_open_or_generate(project);}
        if hid==23 {puppy_sch_open=0;puppy_toolbar_dirty=1;return puppy_title(project,"Returned to 3D");}
        if hid==30 {
            puppy_sch_inspector_open=1;
            puppy_netlist_tab=2;
            puppy_netlist_sel_idx=0;puppy_netlist_scroll=0;puppy_netlist_detail_scroll=0;
            puppy_sch_sel_clear();
            puppy_sch_fit_now(project,pw,ph);
            return puppy_title(project,"ERC inspector");
        }
        if hid>=40 && hid<=42 {
            puppy_netlist_tab=hid-40;
            puppy_netlist_sel_idx=0;puppy_netlist_scroll=0;puppy_netlist_detail_scroll=0;
            puppy_sch_sel_clear();
            return 1;
        }
        if hid>=100 && hid<200 {
            puppy_netlist_sel_idx=puppy_netlist_scroll+(hid-100);
            puppy_netlist_detail_scroll=0;
            if puppy_netlist_tab==1 {
                let elec=puppy_netlist_electrical(project);
                let comp=puppy_netlist_selected_row(elec,0);
                let sheet=puppy_sch_display_sheet(project);
                if comp && sheet {
                    let cid=j_string(comp,"id");
                    let pl=pc_first(j_get(sheet,"placements"));let s_i=0;let f=0;
                    while pl && !f {
                        if m_eq(j_string(pl,"component_id"),cid) {
                            puppy_sch_sel_set_one(j_string(pl,"id"),s_i);f=1;
                        }
                        s_i=s_i+1;pl=load64(pl+24);
                    }
                }
            }else {puppy_sch_sel_clear();}
            return 1;
        }

        if lx>=cx0 && lx<cx1 && ly>=cy0 && ly<cy1 {
            let pair=m_take(16);
            if puppy_sch_find_pin_under(project,lx,ly,pair) && !cad_project_is_studio(project) {
                let sidx=load64(pair);let pidx=load64(pair+8);
                let elec=puppy_netlist_electrical(project);
                let sheet=puppy_sch_display_sheet(project);
                let pl=puppy_sch_nth_placement(sheet,sidx);
                let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
                let pin=pc_first(j_get(comp,"pins"));let k=0;while pin && k<pidx {pin=load64(pin+24);k=k+1;}
                if comp && pin {
                    if puppy_sch_tool==2 {
                        let updated=j_parse(j_encode(project));
                        let nc_now=!j_value(j_get(pin,"no_connect"));
                        if puppy_netlist_set_pin_nc(updated,j_string(comp,"id"),j_string(pin,"id"),nc_now) {
                            puppy_push(updated);return puppy_title(updated,"Toggled No-Connect");
                        }
                        return puppy_title(project,cg_error);
                    }
                    if puppy_sch_tool==1 {
                        if puppy_sch_wire_from_sym<0 {
                            puppy_sch_wire_from_sym=sidx;puppy_sch_wire_from_pin=pidx;return 1;
                        }
                        let pl0=puppy_sch_nth_placement(sheet,puppy_sch_wire_from_sym);
                        let c0=puppy_netlist_find_component(elec,j_string(pl0,"component_id"));
                        let p0=pc_first(j_get(c0,"pins"));let k0=0;while p0 && k0<puppy_sch_wire_from_pin {p0=load64(p0+24);k0=k0+1;}
                        puppy_sch_wire_from_sym=-1;puppy_sch_wire_from_pin=-1;
                        if c0 && p0 {
                            let updated=j_parse(j_encode(project));
                            let target_sh=j_string(puppy_sch_active_sheet(updated),"id");
                            if puppy_sch_wire_pins(updated,target_sh,j_string(c0,"id"),j_string(p0,"id"),j_string(comp,"id"),j_string(pin,"id"),"") {
                                puppy_push(updated);return puppy_title(updated,"Wired pins");
                            }
                            return puppy_title(project,cg_error);
                        }
                    }
                }
            }
            let sidx=puppy_sch_find_sym_under(project,lx,ly);
            let shift=(gui_event_modifiers(event)&3)!=0;
            if sidx>=0 && puppy_sch_wire_from_sym<0 && (puppy_sch_tool==0 || puppy_sch_tool==1) {
                let elec=puppy_netlist_electrical(project);
                let sheet=puppy_sch_display_sheet(project);
                let pl=puppy_sch_nth_placement(sheet,sidx);
                if pl {
                    let sid=j_string(pl,"id");
                    if insp_on {puppy_netlist_select_comp_id(elec,j_string(pl,"component_id"),ph);}
                    if shift {
                        puppy_sch_sel_toggle(sid,sidx);
                        return 1;
                    }
                    if puppy_sch_sel_has(sid) && puppy_sch_sel_count()>1 {
                        puppy_sch_drag_collapse=1;
                        puppy_sch_sel_sym_idx=sidx;
                    }else {
                        puppy_sch_sel_set_one(sid,sidx);
                        puppy_sch_drag_collapse=0;
                    }
                    puppy_sch_dragging=1;puppy_sch_drag_sym_idx=sidx;
                    puppy_sch_drag_start_mx=lx;puppy_sch_drag_start_my=ly;
                    puppy_sch_drag_orig_x=j_integer(pl,"x");puppy_sch_drag_orig_y=j_integer(pl,"y");
                    puppy_sch_drag_dx=0;puppy_sch_drag_dy=0;
                    puppy_sch_drag_moved=0;
                }
            }else if sidx<0 && puppy_sch_wire_from_sym<0 && (puppy_sch_tool==0 || puppy_sch_tool==1) {
                puppy_sch_box_active=1;
                puppy_sch_box_x0=lx;puppy_sch_box_y0=ly;
                puppy_sch_box_x1=lx;puppy_sch_box_y1=ly;
                puppy_sch_box_additive=shift;
            }else {
                puppy_sch_sel_sym_idx=sidx;
            }
        }
        return 1;
    }
    return 0;
}
