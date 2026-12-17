// Branching Edit History & Persistent Checkpoints Sidebar for PuppyCAD.
// Tracks session edits non-destructively (no lost redo branches), supports
// You vs Agent attribution, domain filtering (All / Checkpoints / PCB / 3D),
// side-by-side Compare metrics, and persistent checkpoints saved inside .pcad.

global puppy_ehist_open=0;
global puppy_ehist_filter=0;      // 0=All, 1=Checkpoints, 2=PCB, 3=3D
global puppy_ehist_scroll=0;
global puppy_ehist_hover_id=0;
global puppy_ehist_compare_id=0;
global puppy_ehist_nodes=0;
global puppy_ehist_count=0;
global puppy_ehist_cap=0;
global puppy_ehist_next_id=1;
global puppy_ehist_active_id=0;
global puppy_ehist_pending_author=0; // 0=You, 1=Agent
global puppy_ehist_pending_label=0;
global puppy_ehist_dirty_save=0;
global puppy_ehist_original=0;
global puppy_ehist_before=0;
global puppy_ehist_custom_width=0;

// Node layout (128 bytes):
//   +0   id
//   +8   parent_id
//   +16  snap (immutable snapshot pointer)
//   +24  label_snap
//   +32  summary_snap
//   +40  author (0=You, 1=Agent)
//   +48  domain (0=General, 1=3D, 2=PCB)
//   +56  ts_ms
//   +64  pinned (0 or 1)
//   +72  branch_col (0=main, 1=fork)
//   +80  track_cnt
//   +88  via_cnt
//   +96  part_cnt
//   +104 item_cnt
//   +112 saved_flag

fn puppy_ehist_alloc(bytes) {
    if bytes<=0 {bytes=8;}
    let p=alloc(bytes);
    m_assert(p>0,"Edit history out of memory");
    gui__zero(p,bytes);
    return p;
}

fn puppy_ehist_free_mem(ptr,bytes) {
    if ptr && bytes>0 {syscall(11,ptr,bytes,0,0,0,0);}
    return 0;
}

fn puppy_ehist_width() {
    if puppy_ehist_custom_width {return puppy_panel_clamp_width(3,puppy_ehist_custom_width);}
    let w=gui_width(load64(puppy_device));
    return puppy_limit(w/3,260,312);
}

fn puppy_ehist_find_node(node_id) {
    if node_id<=0 || !puppy_ehist_nodes {return 0;}
    let i=0;
    while i<puppy_ehist_count {
        let nd=puppy_ehist_nodes+i*128;
        if load64(nd)==node_id {return nd;}
        i=i+1;
    }
    return 0;
}

fn puppy_ehist_find_by_snap(snap) {
    if !snap || !puppy_ehist_nodes {return 0;}
    let i=puppy_ehist_count-1;
    while i>=0 {
        let nd=puppy_ehist_nodes+i*128;
        if load64(nd+16)==snap {return nd;}
        i=i-1;
    }
    return 0;
}

fn puppy_ehist_find_by_label(name) {
    if !name || !m_len(name) || !puppy_ehist_nodes {return 0;}
    let i=puppy_ehist_count-1;
    while i>=0 {
        let nd=puppy_ehist_nodes+i*128;
        let lbl=load64(nd+24);
        if lbl && m_eq(lbl+24,name) {return nd;}
        i=i-1;
    }
    return 0;
}

fn puppy_ehist_snap_owned(snap) {
    if !snap {return 0;}
    if snap==puppy_root || snap==puppy_history {return 1;}
    return puppy_ehist_find_by_snap(snap)!=0;
}

fn puppy_ehist_clear_all() {
    if puppy_ehist_original {puppy_drop(puppy_ehist_original);puppy_ehist_original=0;}
    if puppy_ehist_before {puppy_drop(puppy_ehist_before);puppy_ehist_before=0;}
    if puppy_ehist_nodes {
        let i=0;
        while i<puppy_ehist_count {
            let nd=puppy_ehist_nodes+i*128;
            let lbl=load64(nd+24);if lbl {puppy_drop(lbl);}
            let sum=load64(nd+32);if sum {puppy_drop(sum);}
            let sn=load64(nd+16);
            if sn && sn!=puppy_root && sn!=puppy_history {
                let bytes=load64(sn+16)+26+m_len(puppy_history_parent(sn));
                syscall(11,sn,bytes,0,0,0,0);
            }
            i=i+1;
        }
        puppy_ehist_free_mem(puppy_ehist_nodes,puppy_ehist_cap*128);
    }
    puppy_ehist_nodes=0;puppy_ehist_count=0;puppy_ehist_cap=0;
    puppy_ehist_next_id=1;puppy_ehist_active_id=0;
    puppy_ehist_compare_id=0;puppy_ehist_scroll=0;puppy_ehist_hover_id=0;
    puppy_ehist_dirty_save=0;
    return 1;
}

fn puppy_ehist_push_slot() {
    if puppy_ehist_count>=puppy_ehist_cap {
        let ncap=puppy_ehist_cap*2;if ncap<64 {ncap=64;}
        let nb=puppy_ehist_alloc(ncap*128);
        if puppy_ehist_nodes && puppy_ehist_count>0 {
            m_copy(nb,puppy_ehist_nodes,puppy_ehist_count*128);
            puppy_ehist_free_mem(puppy_ehist_nodes,puppy_ehist_cap*128);
        }
        puppy_ehist_nodes=nb;puppy_ehist_cap=ncap;
    }
    let nd=puppy_ehist_nodes+puppy_ehist_count*128;
    gui__zero(nd,128);
    puppy_ehist_count=puppy_ehist_count+1;
    return nd;
}

fn puppy_ehist_compute_metrics(project,out_dom,out_trk,out_via,out_prt,out_itm) {
    let dom=1;let trk=0;let via=0;let prt=0;let itm=0;
    if project {
        itm=cg_j_count(j_get(project,"items"));
        let elec=j_get(project,"electrical");
        if elec {
            prt=cg_j_count(j_get(elec,"components"));
            let b=pc_first(j_get(elec,"boards"));
            if b {
                trk=cg_j_count(j_get(b,"tracks"));
                via=cg_j_count(j_get(b,"vias"));
            }
        }
        if puppy_pcb_open || trk>0 || via>0 || prt>0 {
            if puppy_pcb_open || trk>0 || via>0 {dom=2;}
        }
    }
    if out_dom {store64(out_dom,dom);}
    if out_trk {store64(out_trk,trk);}
    if out_via {store64(out_via,via);}
    if out_prt {store64(out_prt,prt);}
    if out_itm {store64(out_itm,itm);}
    let sb=m_buffer();
    if dom==2 {
        m_text(sb,"PCB · ");m_text(sb,m_int(prt));m_text(sb," parts · ");
        m_text(sb,m_int(trk));m_text(sb," trk · ");m_text(sb,m_int(via));m_text(sb," vias");
    }else {
        m_text(sb,"3D · ");m_text(sb,m_int(itm));m_text(sb," items");
        if prt>0 {m_text(sb," · ");m_text(sb,m_int(prt));m_text(sb," parts");}
    }
    return puppy_snapshot(m_data(sb));
}

fn puppy_ehist_init(doc,root_snap,eh_saved) {
    puppy_ehist_clear_all();
    let nd=puppy_ehist_push_slot();
    let id=puppy_ehist_next_id;puppy_ehist_next_id=puppy_ehist_next_id+1;
    let m=m_take(40);
    let sum=puppy_ehist_compute_metrics(doc,m,m+8,m+16,m+24,m+32);
    store64(nd,id);
    store64(nd+8,0);
    store64(nd+16,root_snap);
    store64(nd+24,puppy_snapshot("Opened project"));
    store64(nd+32,sum);
    store64(nd+40,0);
    store64(nd+48,load64(m));
    store64(nd+56,m_now());
    store64(nd+64,0);
    store64(nd+72,0);
    store64(nd+80,load64(m+8));
    store64(nd+88,load64(m+16));
    store64(nd+96,load64(m+24));
    store64(nd+104,load64(m+32));
    store64(nd+112,1);
    puppy_ehist_active_id=id;

    // Load persisted checkpoints from doc.editHistory.checkpoints
    let eh=eh_saved;
    if !eh {eh=j_get(doc,"editHistory");}
    if eh && j_kind(eh)==4 {
        // Working history uses session IDs and computed metrics. Unrelated
        // edits must keep the original checkpoint IDs, extensions and order.
        puppy_ehist_original=puppy_snapshot(j_encode(eh));
        let next=load64(eh+24);
        if next {puppy_ehist_before=puppy_snapshot(load64(next+32));}
        let cps=j_get(eh,"checkpoints");
        let cp=pc_first(cps);
        while cp {
            let cp_doc=j_get(cp,"document");
            if !cp_doc || j_kind(cp_doc)!=4 {
                let cp_js=j_string(cp,"documentJson");
                if m_len(cp_js) {cp_doc=j_parse(cp_js);}
            }
            if cp_doc && j_kind(cp_doc)==4 {
                puppy_j_remove(cp_doc,"editHistory");
                let cnd=puppy_ehist_push_slot();
                let cid=puppy_ehist_next_id;puppy_ehist_next_id=puppy_ehist_next_id+1;
                let cname=j_string(cp,"name");if !m_len(cname) {cname="Checkpoint";}
                let csum=j_string(cp,"summary");
                let mc=m_take(40);
                let calc_sum=puppy_ehist_compute_metrics(cp_doc,mc,mc+8,mc+16,mc+24,mc+32);
                if m_len(csum) {puppy_drop(calc_sum);calc_sum=puppy_snapshot(csum);}
                let csn=puppy_history_snapshot(j_encode(cp_doc));
                store64(cnd,cid);
                store64(cnd+8,id);
                store64(cnd+16,csn);
                store64(cnd+24,puppy_snapshot(cname));
                store64(cnd+32,calc_sum);
                store64(cnd+40,j_integer(cp,"author"));
                store64(cnd+48,load64(mc));
                store64(cnd+56,m_now());
                store64(cnd+64,1);
                store64(cnd+72,0);
                store64(cnd+80,load64(mc+8));
                store64(cnd+88,load64(mc+16));
                store64(cnd+96,load64(mc+24));
                store64(cnd+104,load64(mc+32));
                store64(cnd+112,1);
            }
            cp=load64(cp+24);
        }
    }
    puppy_tree_dirty=1;
    return 1;
}

fn puppy_ehist_has_child(parent_id) {
    let i=0;
    while i<puppy_ehist_count {
        if load64(puppy_ehist_nodes+i*128+8)==parent_id {return 1;}
        i=i+1;
    }
    return 0;
}

fn puppy_ehist_record(snap,project,label_opt) {
    if !snap {return 0;}
    let par_id=puppy_ehist_active_id;
    let par_nd=puppy_ehist_find_node(par_id);
    let bcol=0;
    if puppy_ehist_has_child(par_id) {bcol=1;}
    else if par_nd {bcol=load64(par_nd+72);}

    let lbl="Edited";
    if label_opt && m_len(label_opt) {lbl=label_opt;}
    if puppy_ehist_pending_label {
        if m_len(puppy_ehist_pending_label+24) {lbl=puppy_ehist_pending_label+24;}
    }
    let auth=puppy_ehist_pending_author;

    let m=m_take(40);
    let sum=puppy_ehist_compute_metrics(project,m,m+8,m+16,m+24,m+32);
    let nd=puppy_ehist_push_slot();
    let id=puppy_ehist_next_id;puppy_ehist_next_id=puppy_ehist_next_id+1;
    store64(nd,id);
    store64(nd+8,par_id);
    store64(nd+16,snap);
    store64(nd+24,puppy_snapshot(lbl));
    store64(nd+32,sum);
    store64(nd+40,auth);
    store64(nd+48,load64(m));
    store64(nd+56,m_now());
    store64(nd+64,0);
    store64(nd+72,bcol);
    store64(nd+80,load64(m+8));
    store64(nd+88,load64(m+16));
    store64(nd+96,load64(m+24));
    store64(nd+104,load64(m+32));
    store64(nd+112,0);
    puppy_ehist_active_id=id;

    puppy_ehist_pending_author=0;
    if puppy_ehist_pending_label {puppy_drop(puppy_ehist_pending_label);puppy_ehist_pending_label=0;}
    puppy_tree_dirty=1;
    return id;
}

fn puppy_ehist_update_active_label(message) {
    if !message || !m_len(message) {return 0;}
    if m_eq(message,"Saved") || m_eq(message,"Edited") {return 0;}
    let nd=puppy_ehist_find_node(puppy_ehist_active_id);
    if !nd {return 0;}
    let cur=load64(nd+24);
    if cur && (m_eq(cur+24,"Edited") || m_eq(cur+24,"Updated by live agent")) {
        puppy_drop(cur);
        store64(nd+24,puppy_snapshot(message));
        puppy_tree_dirty=1;
        return 1;
    }
    return 0;
}

fn puppy_ehist_sync_active_snap(snap) {
    let nd=puppy_ehist_find_by_snap(snap);
    if nd {
        puppy_ehist_active_id=load64(nd);
        puppy_tree_dirty=1;
        return 1;
    }
    return 0;
}

fn puppy_ehist_jump(node_id) {
    let nd=puppy_ehist_find_node(node_id);
    if !nd {return 0;}
    let target=load64(nd+16);
    if !target {return 0;}
    let project=cad_project_open(target+24);
    if !project {return 0;}
    puppy_keep_camera=1;
    let ok=puppy_refresh(project) || puppy_history_try_recovery(project,cg_error);
    puppy_keep_camera=0;
    if !ok {return 0;}

    // Link doubly-linked undo/redo pointer to parent snapshot so Ctrl+Z/Y keep working
    let par_nd=puppy_ehist_find_node(load64(nd+8));
    if par_nd {
        let par_sn=load64(par_nd+16);
        store64(target,par_sn);
        if par_sn {store64(par_sn+8,target);}
    }
    puppy_history=target;
    puppy_ehist_active_id=node_id;
    puppy_doc_gen=puppy_doc_gen+1;
    puppy_anchor=0;
    puppy_planes_dirty=1;
    puppy_part_sketch_dirty=1;
    puppy_tree_dirty=1;
    puppy_toolbar_dirty=1;
    puppy_pcb_sync_pending=1;
    puppy_sketch_sel_clear();
    puppy_dim_hover_clear();
    puppy_dim_clear_target();
    return puppy_title(project,load64(nd+24)+24);
}

fn puppy_ehist_pin_toggle(node_id,name_opt) {
    let nd=puppy_ehist_find_node(node_id);
    if !nd {return 0;}
    if name_opt && m_len(name_opt) {
        let old=load64(nd+24);if old {puppy_drop(old);}
        store64(nd+24,puppy_snapshot(name_opt));
        store64(nd+64,1);
    }else {
        let next_p=!load64(nd+64);
        store64(nd+64,next_p);
    }
    puppy_ehist_dirty_save=1;
    puppy_tree_dirty=1;
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_ehist_create_checkpoint(name,author) {
    if !puppy_history {return 0;}
    let cname=name;
    if !cname || !m_len(cname) {
        cname=m_cat("Checkpoint #",m_int(puppy_ehist_next_id));
    }
    let nd=puppy_ehist_find_node(puppy_ehist_active_id);
    if nd && !load64(nd+64) && load64(nd)>1 {
        let old=load64(nd+24);if old {puppy_drop(old);}
        store64(nd+24,puppy_snapshot(cname));
        store64(nd+64,1);
        if author {store64(nd+40,author);}
        puppy_ehist_dirty_save=1;
        puppy_tree_dirty=1;
        puppy_toolbar_dirty=1;
        return load64(nd);
    }
    // Clone current snapshot into a dedicated pinned checkpoint node
    let cur_txt=puppy_history+24;
    let clone_sn=puppy_history_snapshot(cur_txt);
    let doc=cad_project_open(clone_sn+24);
    let m=m_take(40);
    let sum=puppy_ehist_compute_metrics(doc,m,m+8,m+16,m+24,m+32);
    let cnd=puppy_ehist_push_slot();
    let id=puppy_ehist_next_id;puppy_ehist_next_id=puppy_ehist_next_id+1;
    store64(cnd,id);
    store64(cnd+8,puppy_ehist_active_id);
    store64(cnd+16,clone_sn);
    store64(cnd+24,puppy_snapshot(cname));
    store64(cnd+32,sum);
    store64(cnd+40,author);
    store64(cnd+48,load64(m));
    store64(cnd+56,m_now());
    store64(cnd+64,1);
    store64(cnd+72,0);
    store64(cnd+80,load64(m+8));
    store64(cnd+88,load64(m+16));
    store64(cnd+96,load64(m+24));
    store64(cnd+104,load64(m+32));
    store64(cnd+112,0);
    store64(clone_sn,puppy_history);
    store64(puppy_history+8,clone_sn);
    puppy_history=clone_sn;
    puppy_ehist_active_id=id;
    puppy_ehist_dirty_save=1;
    puppy_tree_dirty=1;
    puppy_toolbar_dirty=1;
    return id;
}

fn puppy_ehist_checkpoint_count() {
    let cnt=0;let i=0;
    while i<puppy_ehist_count {
        if load64(puppy_ehist_nodes+i*128+64) {cnt=cnt+1;}
        i=i+1;
    }
    return cnt;
}

fn puppy_ehist_attach(project,eh) {
    if puppy_ehist_before && !j_get(project,"editHistory") {
        let link=project+16;
        while load64(link) {
            let field=load64(link);
            if m_eq(load64(field+32),puppy_ehist_before+24) {
                store64(eh+32,"editHistory");store64(eh+24,field);store64(link,eh);
                return 1;
            }
            link=field+24;
        }
    }
    cg_j_set(project,"editHistory",eh);return 1;
}
fn puppy_ehist_inject_into_doc(project) {
    if !project || !puppy_ehist_nodes {return 0;}
    if puppy_ehist_original {
        if !puppy_ehist_dirty_save {return puppy_ehist_attach(project,j_parse(puppy_ehist_original+24));}
        puppy_drop(puppy_ehist_original);puppy_ehist_original=0;
    }
    let idxs=m_take(128);
    let pick_n=0;let total_bytes=0;
    let i=puppy_ehist_count-1;
    while i>=0 && pick_n<16 {
        let nd=puppy_ehist_nodes+i*128;
        if load64(nd+64) {
            let sn=load64(nd+16);
            if sn {
                let sz=m_len(sn+24);
                if pick_n==0 || total_bytes+sz<=5500000 {
                    store64(idxs+pick_n*8,i);
                    pick_n=pick_n+1;
                    total_bytes=total_bytes+sz;
                }
            }
        }
        i=i-1;
    }
    let cps=j_array();
    let k=pick_n-1;
    while k>=0 {
        let nd=puppy_ehist_nodes+load64(idxs+k*8)*128;
        let sn=load64(nd+16);
        let cp_doc=j_parse(sn+24);
        if cp_doc && j_kind(cp_doc)==4 {
            puppy_j_remove(cp_doc,"editHistory");
            let entry=j_object();
            cg_j_int(entry,"id",load64(nd));
            cg_j_text(entry,"name",load64(nd+24)+24);
            cg_j_text(entry,"summary",load64(nd+32)+24);
            cg_j_int(entry,"author",load64(nd+40));
            cg_j_int(entry,"domain",load64(nd+48));
            cg_j_set(entry,"document",cp_doc);
            j_add(cps,0,entry);
            store64(nd+112,1);
        }
        k=k-1;
    }
    if cg_j_count(cps)>0 {
        let eh=j_object();
        cg_j_set(eh,"checkpoints",cps);
        puppy_ehist_attach(project,eh);
    }else {
        puppy_j_remove(project,"editHistory");
    }
    puppy_ehist_dirty_save=0;
    puppy_tree_dirty=1;
    return 1;
}

fn puppy_ehist_toggle() {
    puppy_panel_resize_clear();
    puppy_design_focus=0;puppy_search_focus(0);puppy_query_set("");
    puppy_ehist_open=!puppy_ehist_open;
    if puppy_ehist_open {
        puppy_design_open=0;
        puppy_tree_open=0;
    }
    puppy_tree_dirty=1;
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_ehist_button(x) {
    let project=puppy_project_ro();
    let compact=puppy_workspace_toolbar_compact(project,gui_width(load64(puppy_device)));
    if compact || puppy_sketch || puppy_empty {return 0;}
    let left=12;if puppy_isolated {left=108;}
    let is_part=!puppy_draft && !cad_project_is_studio(project) && cad_project_part(project);
    if is_part {left=left+44;}else {left=left+86;}
    return x>=left && x<left+68;
}

fn puppy_ehist_rel_time(ts_ms) {
    let dt=(m_now()-ts_ms)/1000;
    if dt<45 {return "just now";}
    if dt<90 {return "1m ago";}
    if dt<3600 {return m_cat(m_int(dt/60),"m ago");}
    return m_cat(m_int(dt/3600),"h ago");
}

fn puppy_ehist_row_matches(nd) {
    if puppy_ehist_filter==1 {return load64(nd+64)!=0;}
    if puppy_ehist_filter==2 {return load64(nd+48)==2;}
    if puppy_ehist_filter==3 {return load64(nd+48)==1;}
    return 1;
}

fn puppy_ehist_row_height(nd) {
    let id=load64(nd);
    let is_act=(id==puppy_ehist_active_id);
    let is_pin=(load64(nd+64)!=0);
    let is_fork=(load64(nd+72)!=0);
    if is_act || is_pin {return 82;}
    if is_fork {return 72;}
    return 46;
}

fn puppy_ehist_draw_pill(rgb,bw,bh,x,y,w,h,label,active,tone_kind,hov) {
    let br=42;let bg=58;let bb=62;let txt=210;
    if tone_kind==1 {
        // Teal accent (+ Checkpoint / active)
        br=34;bg=72;bb=66;txt=164;
        if hov {br=46;bg=96;bb=86;txt=234;}
        puppy_ui_rect(rgb,bw,bh,x,y,w,h,118,196,166);
        puppy_ui_rect(rgb,bw,bh,x+1,y+1,w-2,h-2,br,bg,bb);
    }else if tone_kind==2 {
        // Gold checkpoint pill
        br=62;bg=54;bb=30;txt=252;
        if hov {br=82;bg=72;bb=38;}
        puppy_ui_rect(rgb,bw,bh,x,y,w,h,164,136,64);
        puppy_ui_rect(rgb,bw,bh,x+1,y+1,w-2,h-2,br,bg,bb);
    }else if active {
        puppy_ui_rect(rgb,bw,bh,x,y,w,h,118,196,166);
        puppy_ui_rect(rgb,bw,bh,x+1,y+1,w-2,h-2,36,68,64);
        txt=240;
    }else {
        if hov {br=58;bg=80;bb=86;txt=238;}
        puppy_ui_rect(rgb,bw,bh,x,y,w,h,64,86,90);
        puppy_ui_rect(rgb,bw,bh,x+1,y+1,w-2,h-2,br,bg,bb);
    }
    let tw=puppy_toolbar_text_width(label);
    let tx=x+(w-tw)/2;if tx<x+3 {tx=x+3;}
    puppy_ui_tinted_text(rgb,bw,bh,tx,y+h-6,label,x+w-3,puppy_toolbar_font,txt);
    return 1;
}

fn puppy_ehist_circle(rgb,bw,bh,cx,cy,rad,cy0,cy1,r,g,b) {
    let r2=rad*rad;
    let dy=-rad;
    while dy<=rad {
        let py=cy+dy;
        if py>=cy0 && py<cy1 {
            let dx=-rad;
            while dx<=rad {
                if dx*dx+dy*dy<=r2 {
                    let px=cx+dx;
                    if px>=0 && px<bw {
                        let p=rgb+(py*bw+px)*4;
                        store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);
                    }
                }
                dx=dx+1;
            }
        }
        dy=dy+1;
    }
    return 1;
}

fn puppy_ehist_panel(w,h) {
    let rgb=m_take(w*h*4);
    puppy_ui_rect(rgb,w,h,0,0,w,h,22,32,36);

    // Header (0..40)
    puppy_ui_rect(rgb,w,h,0,0,w,40,26,38,43);
    puppy_ui_rect(rgb,w,h,0,40,w,1,50,72,76);
    puppy_ui_tinted_text(rgb,w,h,14,26,"History",w-132,puppy_toolbar_font,238);
    puppy_ehist_draw_pill(rgb,w,h,w-128,8,92,24,"+ Checkpoint",0,1,puppy_ehist_hover_id==901);
    puppy_ehist_draw_pill(rgb,w,h,w-30,8,22,24,"x",0,0,puppy_ehist_hover_id==902);

    // Filter pills (46..70)
    puppy_ehist_draw_pill(rgb,w,h,12,46,34,24,"All",puppy_ehist_filter==0,0,puppy_ehist_hover_id==910);
    puppy_ehist_draw_pill(rgb,w,h,50,46,96,24,"* Checkpoints",puppy_ehist_filter==1,0,puppy_ehist_hover_id==911);
    puppy_ehist_draw_pill(rgb,w,h,150,46,42,24,"PCB",puppy_ehist_filter==2,0,puppy_ehist_hover_id==912);
    puppy_ehist_draw_pill(rgb,w,h,196,46,36,24,"3D",puppy_ehist_filter==3,0,puppy_ehist_hover_id==913);
    puppy_ui_rect(rgb,w,h,0,76,w,1,42,60,64);

    let list_top=80;
    let cmp_nd=puppy_ehist_find_node(puppy_ehist_compare_id);
    let act_nd=puppy_ehist_find_node(puppy_ehist_active_id);
    if cmp_nd && act_nd {
        puppy_ui_rect(rgb,w,h,8,80,w-16,56,30,48,52);
        puppy_ui_rect(rgb,w,h,8,80,w-16,1,118,196,166);
        puppy_ui_rect(rgb,w,h,8,135,w-16,1,118,196,166);
        let ctitle=m_cat("Compare vs: ",load64(cmp_nd+24)+24);
        puppy_ui_tinted_text(rgb,w,h,14,97,ctitle,w-16,puppy_toolbar_font,238);
        let dt_t=load64(act_nd+80)-load64(cmp_nd+80);
        let dt_v=load64(act_nd+88)-load64(cmp_nd+88);
        let ds=m_buffer();
        m_text(ds,"dTrk: ");if dt_t>=0 {m_text(ds,"+");}m_text(ds,m_int(dt_t));
        m_text(ds,"   dVia: ");if dt_v>=0 {m_text(ds,"+");}m_text(ds,m_int(dt_v));
        puppy_ui_tinted_text(rgb,w,h,14,113,m_data(ds),w-140,puppy_toolbar_font,164);
        puppy_ehist_draw_pill(rgb,w,h,w-132,106,58,22,"Restore",0,1,puppy_ehist_hover_id==920);
        puppy_ehist_draw_pill(rgb,w,h,w-68,106,52,22,"Close",0,0,puppy_ehist_hover_id==921);
        list_top=142;
    }

    let list_bot=h-28;
    // Trunk rail
    puppy_ui_rect(rgb,w,h,18,list_top,2,list_bot-list_top,58,82,88);

    // Check if any visible node is forked to draw amber branch rail
    let has_fork=0;let fi=0;
    while fi<puppy_ehist_count {
        let fnd=puppy_ehist_nodes+fi*128;
        if puppy_ehist_row_matches(fnd) && load64(fnd+72) {has_fork=1;}
        fi=fi+1;
    }
    if has_fork {
        puppy_ui_rect(rgb,w,h,34,list_top+12,2,list_bot-list_top-24,186,136,52);
    }

    let y=list_top-puppy_ehist_scroll;
    let i=puppy_ehist_count-1;
    while i>=0 {
        let nd=puppy_ehist_nodes+i*128;
        if puppy_ehist_row_matches(nd) {
            let rh=puppy_ehist_row_height(nd);
            let nid=load64(nd);
            let is_act=(nid==puppy_ehist_active_id);
            let is_pin=(load64(nd+64)!=0);
            let is_fork=(load64(nd+72)!=0);
            let is_hov=(puppy_ehist_hover_id==nid);
            let cy=y+rh;
            if cy>list_top && y<list_bot {
                let cx=42;if is_fork {cx=54;}
                let cw=w-cx-10;
                let ch=rh-6;
                let card_y=y+3;
                if is_act {
                    puppy_ui_rect(rgb,w,h,cx,card_y,cw,ch,118,196,166);
                    puppy_ui_rect(rgb,w,h,cx+1,card_y+1,cw-2,ch-2,27,52,50);
                    if is_fork {
                        puppy_ui_rect(rgb,w,h,19,card_y+16,15,2,186,136,52);
                        puppy_ehist_circle(rgb,w,h,35,card_y+16,6,list_top,list_bot,96,232,210);
                    }else {
                        puppy_ehist_circle(rgb,w,h,19,card_y+16,6,list_top,list_bot,96,232,210);
                    }
                }else if is_pin {
                    puppy_ui_rect(rgb,w,h,cx,card_y,cw,ch,146,120,56);
                    puppy_ui_rect(rgb,w,h,cx+1,card_y+1,cw-2,ch-2,40,38,27);
                    if is_fork {
                        puppy_ui_rect(rgb,w,h,19,card_y+16,15,2,186,136,52);
                        puppy_ehist_circle(rgb,w,h,35,card_y+16,6,list_top,list_bot,236,192,82);
                    }else {
                        puppy_ehist_circle(rgb,w,h,19,card_y+16,6,list_top,list_bot,236,192,82);
                    }
                }else if is_fork {
                    let br=82;let bg=104;let bb=110;
                    if is_hov {br=118;bg=164;bb=170;}
                    puppy_ui_rect(rgb,w,h,cx,card_y,cw,ch,br,bg,bb);
                    puppy_ui_rect(rgb,w,h,cx+1,card_y+1,cw-2,ch-2,33,42,46);
                    puppy_ui_rect(rgb,w,h,19,card_y+16,15,2,186,136,52);
                    puppy_ehist_circle(rgb,w,h,35,card_y+16,5,list_top,list_bot,232,168,68);
                }else {
                    if is_hov {puppy_ui_rect(rgb,w,h,cx,card_y,cw,ch,30,44,48);}
                    puppy_ehist_circle(rgb,w,h,19,card_y+15,4,list_top,list_bot,114,148,154);
                    puppy_ehist_circle(rgb,w,h,19,card_y+15,2,list_top,list_bot,22,32,36);
                }

                // Title
                let lbl=load64(nd+24)+24;
                if is_pin {lbl=m_cat("* ",lbl);}
                let tcol=220;if is_act {tcol=244;}else if is_pin {tcol=248;}
                if card_y+18>list_top && card_y+18<list_bot {
                    puppy_ui_tinted_text(rgb,w,h,cx+8,card_y+18,lbl,cx+cw-6,puppy_toolbar_font,tcol);
                }

                // Author badge + relative time
                let auth_s="You";let abr=36;let abg=72;let abb=68;let atx=172;
                if load64(nd+40) {auth_s="Agent";abr=34;abg=68;abb=84;atx=140;}
                let meta_y=card_y+34;
                if meta_y>list_top && meta_y<list_bot {
                    if is_act || is_pin || is_fork {
                        puppy_ui_rect(rgb,w,h,cx+8,meta_y-11,42,15,abr,abg,abb);
                        puppy_ui_tinted_text(rgb,w,h,cx+12,meta_y,auth_s,cx+48,puppy_toolbar_font,atx);
                        let ms=puppy_ehist_rel_time(load64(nd+56));
                        if is_pin && load64(nd+112) {ms=m_cat(ms," · Saved in .pcad");}
                        puppy_ui_tinted_text(rgb,w,h,cx+56,meta_y,ms,cx+cw-6,puppy_toolbar_font,162);
                    }else {
                        let ms=m_cat(auth_s,m_cat(" · ",puppy_ehist_rel_time(load64(nd+56))));
                        puppy_ui_tinted_text(rgb,w,h,cx+8,meta_y,ms,cx+cw-6,puppy_toolbar_font,148);
                    }
                }

                // Summary & action pills on rich cards
                if is_act || is_pin || is_fork {
                    let sum_y=card_y+49;
                    if sum_y>list_top && sum_y<list_bot {
                        puppy_ui_tinted_text(rgb,w,h,cx+8,sum_y,load64(nd+32)+24,cx+cw-6,puppy_toolbar_font,156);
                    }
                    let btn_y=card_y+ch-24;
                    if btn_y>list_top && btn_y+20<list_bot {
                        if is_act {
                            let plbl="* Pin";if is_pin {plbl="Pinned";}
                            puppy_ehist_draw_pill(rgb,w,h,cx+8,btn_y,56,20,plbl,is_pin,2,0);
                            puppy_ehist_draw_pill(rgb,w,h,cx+70,btn_y,68,20,"Compare",puppy_ehist_compare_id==nid,0,0);
                        }else if is_pin {
                            puppy_ehist_draw_pill(rgb,w,h,cx+8,btn_y,62,20,"Restore",0,0,0);
                            puppy_ehist_draw_pill(rgb,w,h,cx+76,btn_y,68,20,"Compare",puppy_ehist_compare_id==nid,0,0);
                        }else if is_fork {
                            puppy_ehist_draw_pill(rgb,w,h,cx+cw-62,btn_y,54,20,"Switch",0,0,0);
                        }
                    }
                }
            }
            y=y+rh;
        }
        i=i-1;
    }

    // Footer (h-28..h)
    puppy_ui_rect(rgb,w,h,0,h-28,w,1,46,66,70);
    puppy_ui_rect(rgb,w,h,0,h-27,w,27,20,29,33);
    let ft=m_buffer();
    m_text(ft,m_int(puppy_ehist_count));m_text(ft," edits · ");
    m_text(ft,m_int(puppy_ehist_checkpoint_count()));m_text(ft," checkpoints in .pcad");
    puppy_ui_tinted_text(rgb,w,h,12,h-9,m_data(ft),w-10,puppy_toolbar_font,156);

    puppy_panel_draw_border(rgb,w,h);
    puppy_ui_upload(puppy_tree_texture,rgb,w,h);
    puppy_tree_width=w;puppy_tree_height=h;puppy_tree_dirty=0;
    return 1;
}

fn puppy_ehist_total_height() {
    let tot=0;let i=puppy_ehist_count-1;
    while i>=0 {
        let nd=puppy_ehist_nodes+i*128;
        if puppy_ehist_row_matches(nd) {tot=tot+puppy_ehist_row_height(nd);}
        i=i-1;
    }
    return tot;
}

fn puppy_ehist_event(event) {
    if !puppy_ehist_open {return 0;}
    let kind=gui_event_kind(event);
    let x=puppy_pointer_x;let y=puppy_pointer_y-76;
    let w=puppy_ehist_width();
    let h=gui_height(load64(puppy_device))-76;
    let inside=(x>=0 && x<w && y>=0 && y<h);
    if !inside {
        if puppy_ehist_hover_id {puppy_ehist_hover_id=0;puppy_tree_dirty=1;}
        return 0;
    }

    if kind==GUI_WHEEL {
        let list_top=80;if puppy_ehist_find_node(puppy_ehist_compare_id) {list_top=142;}
        let vis=h-28-list_top;if vis<40 {vis=40;}
        let max_sc=puppy_ehist_total_height()-vis;if max_sc<0 {max_sc=0;}
        let nsc=puppy_limit(puppy_ehist_scroll-gui_event_dy(event)*28,0,max_sc);
        if nsc!=puppy_ehist_scroll {puppy_ehist_scroll=nsc;puppy_tree_dirty=1;}
        return 1;
    }

    let hit_id=0;let hit_act=0; // 0=jump, 1=pin, 2=compare
    if y>=8 && y<32 {
        if x>=w-128 && x<w-36 {hit_id=901;}
        else if x>=w-30 && x<w-8 {hit_id=902;}
    }else if y>=46 && y<70 {
        if x>=12 && x<46 {hit_id=910;}
        else if x>=50 && x<146 {hit_id=911;}
        else if x>=150 && x<192 {hit_id=912;}
        else if x>=196 && x<232 {hit_id=913;}
    }else {
        let list_top=80;
        let cmp_nd=puppy_ehist_find_node(puppy_ehist_compare_id);
        if cmp_nd && y>=80 && y<136 {
            if y>=106 && y<128 {
                if x>=w-132 && x<w-74 {hit_id=920;}
                else if x>=w-68 && x<w-16 {hit_id=921;}
            }
        }else {
            if cmp_nd {list_top=142;}
            if y>=list_top && y<h-28 {
                let ry=list_top-puppy_ehist_scroll;
                let i=puppy_ehist_count-1;
                while i>=0 && !hit_id {
                    let nd=puppy_ehist_nodes+i*128;
                    if puppy_ehist_row_matches(nd) {
                        let rh=puppy_ehist_row_height(nd);
                        if y>=ry && y<ry+rh {
                            let nid=load64(nd);
                            let is_act=(nid==puppy_ehist_active_id);
                            let is_pin=(load64(nd+64)!=0);
                            let is_fork=(load64(nd+72)!=0);
                            let cx=42;if is_fork {cx=54;}
                            let ch=rh-6;let card_y=ry+3;let btn_y=card_y+ch-24;
                            hit_id=nid;
                            if (is_act || is_pin) && y>=btn_y && y<btn_y+20 {
                                if is_act && x>=cx+8 && x<cx+64 {hit_act=1;}
                                else if is_act && x>=cx+70 && x<cx+138 {hit_act=2;}
                                else if is_pin && x>=cx+76 && x<cx+144 {hit_act=2;}
                            }
                        }
                        ry=ry+rh;
                    }
                    i=i-1;
                }
            }
        }
    }

    if kind==GUI_MOUSE_MOVE {
        if hit_id!=puppy_ehist_hover_id {puppy_ehist_hover_id=hit_id;puppy_tree_dirty=1;}
        return 1;
    }

    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
        if hit_id==901 {
            puppy_ehist_create_checkpoint("",0);
            return 1;
        }
        if hit_id==902 {return puppy_ehist_toggle();}
        if hit_id>=910 && hit_id<=913 {
            puppy_ehist_filter=hit_id-910;
            puppy_ehist_scroll=0;
            puppy_tree_dirty=1;
            return 1;
        }
        if hit_id==920 {
            let cid=puppy_ehist_compare_id;
            puppy_ehist_compare_id=0;
            return puppy_ehist_jump(cid);
        }
        if hit_id==921 {
            puppy_ehist_compare_id=0;
            puppy_tree_dirty=1;
            return 1;
        }
        if hit_id>0 && hit_id<900 {
            if hit_act==1 {return puppy_ehist_pin_toggle(hit_id,"");}
            if hit_act==2 {
                if puppy_ehist_compare_id==hit_id {puppy_ehist_compare_id=0;}
                else {puppy_ehist_compare_id=hit_id;}
                puppy_tree_dirty=1;
                return 1;
            }
            return puppy_ehist_jump(hit_id);
        }
        return 1;
    }
    return 1;
}
