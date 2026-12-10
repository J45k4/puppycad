// Shared PCB silkscreen label constraint solver:
// - Collects fixed obstacles (board outline, pads, vias, holes, component bodies,
//   board-level silkscreen texts, and locked refdes labels).
// - Generates candidate slots around each unlocked component envelope (Top/Bottom/Left/Right,
//   corners, 0/90 deg, 950/750/620 um) and scores them against local static obstacles.
// - Resolves label-vs-label collisions via MRV initialization, iterative relaxation,
//   and 1-step cascading.
// - Feeds 2D PCB, 3D PCB preview, Gerber export, and DRC from one source of truth.

// Solved label record layout (120 bytes per placement in returned cg_array):
//   +0   pl_idx
//   +8   visible (0 or 1)
//   +16  rx_um
//   +24  ry_um
//   +32  size_um
//   +40  thick_um
//   +48  rot_deg
//   +56  is_back (0 or 1)
//   +64  locked (0 or 1)
//   +72  bx0_um
//   +80  by0_um
//   +88  bx1_um
//   +96  by1_um
//   +104 ref_str
//   +112 allow_ovh (0 or 1)

fn puppy_silk_push_obs(obs,x0,y0,x1,y1,kind,side_mask,owner_idx) {
    let rec=m_take(56);
    store64(rec,x0);store64(rec+8,y0);store64(rec+16,x1);store64(rec+24,y1);
    store64(rec+32,kind);store64(rec+40,side_mask);store64(rec+48,owner_idx);
    cg_push(obs,rec);
    return 1;
}

fn puppy_silk_thick_for(size_um) {
    let th=(size_um*16)/100;
    if th<110 {th=110;}
    return th;
}

fn puppy_silk_box_overlap(ax0,ay0,ax1,ay1,bx0,by0,bx1,by1) {
    if ax1<=bx0 || bx1<=ax0 || ay1<=by0 || by1<=ay0 {return 0;}
    let ox=ax1;if bx1<ox {ox=bx1;}
    let lx=ax0;if bx0>lx {lx=bx0;}
    let oy=ay1;if by1<oy {oy=by1;}
    let ly=ay0;if by0>ly {ly=by0;}
    return (ox-lx)+(oy-ly);
}

fn puppy_silk_add_cand(cands,cnt_ptr,ref,is_back,rx,ry,sz,rot,soft_pen,tmp_box) {
    let cnt=load64(cnt_ptr);
    if cnt>=46 {return 0;}
    let th=puppy_silk_thick_for(sz);
    puppy_pcb_silk_bounds(ref,rx,ry,sz,th,rot,is_back,0,tmp_box);
    let rec=cands+cnt*80;
    store64(rec,rx);store64(rec+8,ry);
    store64(rec+16,sz);store64(rec+24,th);store64(rec+32,rot);
    store64(rec+40,load64(tmp_box));store64(rec+48,load64(tmp_box+8));
    store64(rec+56,load64(tmp_box+16));store64(rec+64,load64(tmp_box+24));
    store64(rec+72,soft_pen);
    store64(cnt_ptr,cnt+1);
    return 1;
}

fn puppy_silk_half_extents(ref,sz,rot,is_back,tmp_box,out_hw,out_hh) {
    let th=puppy_silk_thick_for(sz);
    puppy_pcb_silk_bounds(ref,0,0,sz,th,rot,is_back,0,tmp_box);
    let w=load64(tmp_box+16)-load64(tmp_box);
    let h=load64(tmp_box+24)-load64(tmp_box+8);
    store64(out_hw,w/2);
    store64(out_hh,h/2);
    return 1;
}

fn puppy_silk_env_dist(rx,ry,ex0,ey0,ex1,ey1) {
    let dx=0;
    if rx<ex0 {dx=ex0-rx;}else if rx>ex1 {dx=rx-ex1;}
    let dy=0;
    if ry<ey0 {dy=ey0-ry;}else if ry>ey1 {dy=ry-ey1;}
    return dx+dy;
}

fn puppy_silk_pair_cost(cand_tbl,idx_a,ca,idx_b,cb) {
    let ra=cand_tbl+(idx_a*24+ca)*80;
    let rb=cand_tbl+(idx_b*24+cb)*80;
    let ov=puppy_silk_box_overlap(
        load64(ra+40)-100,load64(ra+48)-100,load64(ra+56)+100,load64(ra+64)+100,
        load64(rb+40)-100,load64(rb+48)-100,load64(rb+56)+100,load64(rb+64)+100);
    if ov>0 {return 40000+ov/10;}
    return 0;
}

fn puppy_pcb_solve_silk_labels(elec,board,bw_um,bh_um) {
    let res=cg_array();
    if !elec || !board {return res;}
    let pls=j_get(board,"placements");
    let n=cg_j_count(pls);
    if n<=0 {return res;}

    let obs=cg_array();
    let xy=m_take(16);
    let tmp_box=m_take(32);

    // Collect holes and vias
    let hl=pc_first(j_get(board,"holes"));
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            let hx=load64(xy);let hy=load64(xy+8);
            let hr=puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000)/2+300;
            puppy_silk_push_obs(obs,hx-hr,hy-hr,hx+hr,hy+hr,20,3,-1);
        }
        hl=load64(hl+24);
    }
    let vi=pc_first(j_get(board,"vias"));
    while vi {
        if puppy_pcb_xy_um(j_get(vi,"at"),xy) {
            let vx=load64(xy);let vy=load64(xy+8);
            let vr=puppy_pcb_mm_to_um(j_get(vi,"diameter"),1000)/2+120;
            puppy_silk_push_obs(obs,vx-vr,vy-vr,vx+vr,vy+vr,21,3,-1);
        }
        vi=load64(vi+24);
    }

    // Collect board-level silkscreen texts
    let tx=pc_first(j_get(board,"texts"));
    while tx {
        let s=j_string(tx,"text");
        if m_len(s) && puppy_pcb_xy_um(j_get(tx,"at"),xy) {
            let sz=puppy_pcb_mm_to_um(j_get(tx,"size"),1200);
            let th=puppy_pcb_mm_to_um(j_get(tx,"thickness"),(sz*16)/100);
            if th<100 {th=100;}
            let rot=puppy_pcb_norm_rot(j_integer(tx,"rotation"));
            let lay=puppy_pcb_norm_silk_layer(j_string(tx,"layer"));
            let is_b=0;let smask=1;
            if lay && m_eq(lay,"B.SilkS") {is_b=1;smask=2;}
            let al=puppy_pcb_silk_align_code(j_string(tx,"align"));
            puppy_pcb_silk_bounds(s,load64(xy),load64(xy+8),sz,th,rot,is_b,al,tmp_box);
            puppy_silk_push_obs(obs,load64(tmp_box)-200,load64(tmp_box+8)-200,
                load64(tmp_box+16)+200,load64(tmp_box+24)+200,4,smask,-1);
        }
        tx=load64(tx+24);
    }

    // Per-placement metadata table (64 bytes):
    //   +0 ex0, +8 ey0, +16 ex1, +24 ey1, +32 cx, +40 cy, +48 is_back, +56 unlocked
    let pmeta=m_take(n*64);
    gui__zero(pmeta,n*64);

    let pl=pc_first(pls);
    let idx=0;
    while pl && idx<n {
        let srec=m_take(120);
        gui__zero(srec,120);
        store64(srec,idx);
        let pm=pmeta+idx*64;

        let cid=j_string(pl,"component_id");
        let comp=puppy_netlist_find_component(elec,cid);
        let is_back=m_eq(j_string(pl,"side"),"back");
        let side_bit=1;if is_back {side_bit=2;}
        let allow_ovh=j_value(j_get(pl,"allowOverhang"))!=0 || j_value(j_get(pl,"allowOverlap"))!=0;
        store64(srec+56,is_back);
        store64(srec+112,allow_ovh);
        store64(pm+48,is_back);

        let ref="";
        if comp {
            ref=j_string(comp,"reference");
            if !m_len(ref) {ref=cid;}
        }else {
            ref=cid;
        }
        store64(srec+104,ref);

        let vis=0;
        if comp && !j_value(j_get(pl,"hide_ref")) && m_len(ref) {vis=1;}
        store64(srec+8,vis);

        if comp {
            let wpads=cg_array();
            puppy_pcb_placement_world_pads_ex(elec,pl,comp,0,wpads,tmp_box,0);
            let bx0=load64(tmp_box);let by0=load64(tmp_box+8);
            let bx1=load64(tmp_box+16);let by1=load64(tmp_box+24);
            puppy_silk_push_obs(obs,bx0-80,by0-80,bx1+80,by1+80,3,side_bit,idx);

            let ex0=bx0;let ey0=by0;let ex1=bx1;let ey1=by1;
            let pk=0;let pcnt=cg_count(wpads);
            while pk<pcnt {
                let wp=cg_at(wpads,pk);
                let px=load64(wp);let py=load64(wp+8);
                let pw=load64(wp+16);let ph=load64(wp+24);
                let dr=load64(wp+32);let pmask=load64(wp+40);
                let px0=px-pw/2;let py0=py-ph/2;let px1=px+pw/2;let py1=py+ph/2;
                if px0<ex0 {ex0=px0;}if py0<ey0 {ey0=py0;}
                if px1>ex1 {ex1=px1;}if py1>ey1 {ey1=py1;}
                let ob_side=1;
                if pmask==15 || pmask==3 || dr>0 {ob_side=3;}
                else if pmask==2 {ob_side=2;}
                puppy_silk_push_obs(obs,px0-180,py0-180,px1+180,py1+180,1,ob_side,idx);
                pk=pk+1;
            }
            store64(pm,ex0);store64(pm+8,ey0);store64(pm+16,ex1);store64(pm+24,ey1);
            store64(pm+32,(ex0+ex1)/2);store64(pm+40,(ey0+ey1)/2);

            if vis {
                let has_ref_at=0;
                let ref_at_n=j_get(pl,"ref_at");
                if ref_at_n && j_kind(ref_at_n)==3 && puppy_pcb_xy_um(ref_at_n,xy) {has_ref_at=1;}
                let locked=0;
                let rl_n=j_get(pl,"ref_locked");
                if rl_n && j_kind(rl_n)==5 {
                    if j_value(rl_n) {locked=1;}
                }else if has_ref_at {
                    locked=1;
                }

                if locked {
                    let rx=(ex0+ex1)/2;let ry=ey1+900;
                    if has_ref_at {rx=load64(xy);ry=load64(xy+8);}
                    let sz=950;
                    let rsz_n=j_get(pl,"ref_size");
                    if rsz_n && (j_kind(rsz_n)==1 || j_kind(rsz_n)==2) {
                        sz=puppy_pcb_mm_to_um(rsz_n,950);
                        if sz<500 {sz=500;}if sz>3000 {sz=3000;}
                    }
                    let rot=0;
                    let rrot_n=j_get(pl,"ref_rot");
                    if rrot_n && (j_kind(rrot_n)==1 || j_kind(rrot_n)==2) {
                        rot=((j_integer(pl,"ref_rot")%360)+360)%360;
                    }
                    let th=puppy_silk_thick_for(sz);
                    puppy_pcb_silk_bounds(ref,rx,ry,sz,th,rot,is_back,0,tmp_box);
                    store64(srec+16,rx);store64(srec+24,ry);
                    store64(srec+32,sz);store64(srec+40,th);
                    store64(srec+48,rot);store64(srec+64,1);
                    store64(srec+72,load64(tmp_box));store64(srec+80,load64(tmp_box+8));
                    store64(srec+88,load64(tmp_box+16));store64(srec+96,load64(tmp_box+24));
                    puppy_silk_push_obs(obs,load64(tmp_box)-200,load64(tmp_box+8)-200,
                        load64(tmp_box+16)+200,load64(tmp_box+24)+200,5,side_bit,idx);
                }else {
                    store64(pm+56,1);
                }
            }
        }
        cg_push(res,srec);
        pl=load64(pl+24);
        idx=idx+1;
    }

    // Stage 1: Generate and score candidates for unlocked visible labels
    let K=24;
    let cand_tbl=m_take(n*K*80);
    let cand_cnt=m_take(n*8);
    gui__zero(cand_cnt,n*8);
    let obs_cnt=cg_count(obs);
    let local_obs=m_take((obs_cnt+1)*8);
    let raw_cands=m_take(46*80);
    let raw_cnt_ptr=m_take(8);
    let hw_ptr=m_take(8);let hh_ptr=m_take(8);

    let i=0;
    while i<n {
        let pm=pmeta+i*64;
        if load64(pm+56) {
            let srec=cg_at(res,i);
            let ref=load64(srec+104);
            let is_back=load64(pm+48);
            let side_bit=1;if is_back {side_bit=2;}
            let allow_ovh=load64(srec+112);
            let ex0=load64(pm);let ey0=load64(pm+8);
            let ex1=load64(pm+16);let ey1=load64(pm+24);
            let cx=load64(pm+32);let cy=load64(pm+40);

            // Build local static obstacle list within 5 mm of component envelope
            let lcnt=0;
            let oi=0;
            while oi<obs_cnt {
                let ob=cg_at(obs,oi);
                if (load64(ob+40)&side_bit)!=0 {
                    if load64(ob+16)>ex0-5000 && load64(ob)<ex1+5000
                        && load64(ob+24)>ey0-5000 && load64(ob+8)<ey1+5000 {
                        store64(local_obs+lcnt*8,ob);
                        lcnt=lcnt+1;
                    }
                }
                oi=oi+1;
            }

            // Generate 46 candidates across rings 1..3 and sizes 950/750/620
            store64(raw_cnt_ptr,0);
            let sz_list=m_take(24);store64(sz_list,950);store64(sz_list+8,750);store64(sz_list+16,620);
            let si=0;
            while si<3 {
                let sz=load64(sz_list+si*8);
                let sz_pen=0;if si==1 {sz_pen=120;}else if si==2 {sz_pen=320;}
                puppy_silk_half_extents(ref,sz,0,is_back,tmp_box,hw_ptr,hh_ptr);
                let hw0=load64(hw_ptr);let hh0=load64(hh_ptr);
                puppy_silk_half_extents(ref,sz,90,is_back,tmp_box,hw_ptr,hh_ptr);
                let hw9=load64(hw_ptr);let hh9=load64(hh_ptr);

                if si==0 {
                    // Ring 1 (250 um), 0 deg: 8 slots
                    let g=250;
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey1+g+hh0,sz,0,sz_pen+0,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey0-g-hh0,sz,0,sz_pen+15,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw0,cy,sz,0,sz_pen+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw0,cy,sz,0,sz_pen+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0+hw0,ey1+g+hh0,sz,0,sz_pen+45,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1-hw0,ey1+g+hh0,sz,0,sz_pen+45,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0+hw0,ey0-g-hh0,sz,0,sz_pen+50,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1-hw0,ey0-g-hh0,sz,0,sz_pen+50,tmp_box);
                    // Ring 1 (250 um), 90 deg: 4 slots
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw9,cy,sz,90,sz_pen+70+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw9,cy,sz,90,sz_pen+70+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey1+g+hh9,sz,90,sz_pen+70+0,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey0-g-hh9,sz,90,sz_pen+70+15,tmp_box);
                    // Ring 2 (900 um), 0 deg: 8 slots
                    g=900;
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey1+g+hh0,sz,0,sz_pen+180+0,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey0-g-hh0,sz,0,sz_pen+180+15,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw0,cy,sz,0,sz_pen+180+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw0,cy,sz,0,sz_pen+180+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0+hw0,ey1+g+hh0,sz,0,sz_pen+180+45,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1-hw0,ey1+g+hh0,sz,0,sz_pen+180+45,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0+hw0,ey0-g-hh0,sz,0,sz_pen+180+50,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1-hw0,ey0-g-hh0,sz,0,sz_pen+180+50,tmp_box);
                }else if si==1 {
                    // 750 um: Ring 1 (6), Ring 2 (6), Ring 3 (6)
                    let g=250;
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey1+g+hh0,sz,0,sz_pen+0,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey0-g-hh0,sz,0,sz_pen+15,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw0,cy,sz,0,sz_pen+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw0,cy,sz,0,sz_pen+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw9,cy,sz,90,sz_pen+70+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw9,cy,sz,90,sz_pen+70+25,tmp_box);
                    g=900;
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey1+g+hh0,sz,0,sz_pen+180+0,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey0-g-hh0,sz,0,sz_pen+180+15,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw0,cy,sz,0,sz_pen+180+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw0,cy,sz,0,sz_pen+180+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw9,cy,sz,90,sz_pen+180+70+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw9,cy,sz,90,sz_pen+180+70+25,tmp_box);
                    g=1650;
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey1+g+hh0,sz,0,sz_pen+420+0,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey0-g-hh0,sz,0,sz_pen+420+15,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw0,cy,sz,0,sz_pen+420+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw0,cy,sz,0,sz_pen+420+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw9,cy,sz,90,sz_pen+420+70+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw9,cy,sz,90,sz_pen+420+70+25,tmp_box);
                }else {
                    // 620 um micro fallback: Ring 1 (6), Ring 2 (2)
                    let g=200;
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey1+g+hh0,sz,0,sz_pen+0,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey0-g-hh0,sz,0,sz_pen+15,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw0,cy,sz,0,sz_pen+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw0,cy,sz,0,sz_pen+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex1+g+hw9,cy,sz,90,sz_pen+70+25,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,ex0-g-hw9,cy,sz,90,sz_pen+70+25,tmp_box);
                    g=850;
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey1+g+hh0,sz,0,sz_pen+180+0,tmp_box);
                    puppy_silk_add_cand(raw_cands,raw_cnt_ptr,ref,is_back,cx,ey0-g-hh0,sz,0,sz_pen+180+15,tmp_box);
                }
                si=si+1;
            }

            let rcnt=load64(raw_cnt_ptr);
            let ci=0;
            while ci<rcnt {
                let cr=raw_cands+ci*80;
                let rx=load64(cr);let ry=load64(cr+8);
                let cbx0=load64(cr+40);let cby0=load64(cr+48);
                let cbx1=load64(cr+56);let cby1=load64(cr+64);
                let cost=load64(cr+72);

                // Board bounds penalty (margin = 300 um)
                if !allow_ovh {
                    let oob=0;
                    if cbx0<300 {oob=oob+(300-cbx0);}
                    if cby0<300 {oob=oob+(300-cby0);}
                    if cbx1>bw_um-300 {oob=oob+(cbx1-(bw_um-300));}
                    if cby1>bh_um-300 {oob=oob+(cby1-(bh_um-300));}
                    if oob>0 {cost=cost+100000+oob/10;}
                }

                // Static obstacle penalties
                let li=0;
                while li<lcnt {
                    let ob=load64(local_obs+li*8);
                    let ov=puppy_silk_box_overlap(cbx0,cby0,cbx1,cby1,
                        load64(ob),load64(ob+8),load64(ob+16),load64(ob+24));
                    if ov>0 {
                        let knd=load64(ob+32);
                        if knd==4 || knd==5 {cost=cost+50000+ov/10;}
                        else if knd==20 {cost=cost+25000+ov/10;}
                        else if knd==1 {cost=cost+20000+ov/10;}
                        else if knd==3 {cost=cost+8000+ov/10;}
                        else if knd==21 {cost=cost+2500+ov/10;}
                    }
                    li=li+1;
                }

                // Ownership ambiguity check: keep label closer to owner than neighbors
                let own_d=puppy_silk_env_dist(rx,ry,ex0,ey0,ex1,ey1);
                let nj=0;
                while nj<n {
                    if nj!=i {
                        let npm=pmeta+nj*64;
                        if load64(npm+48)==is_back {
                            let nd=puppy_silk_env_dist(rx,ry,load64(npm),load64(npm+8),load64(npm+16),load64(npm+24));
                            if nd+400<own_d {cost=cost+600;nj=n;}
                        }
                    }
                    nj=nj+1;
                }

                store64(cr+72,cost);
                ci=ci+1;
            }

            // Sort raw candidates ascending by cost and copy top K=24
            let a=0;
            while a<rcnt {
                let best_b=a;let best_c=load64(raw_cands+a*80+72);
                let b=a+1;
                while b<rcnt {
                    let bc=load64(raw_cands+b*80+72);
                    if bc<best_c {best_c=bc;best_b=b;}
                    b=b+1;
                }
                if best_b!=a {
                    m_copy(tmp_box,raw_cands+a*80,32); // borrow tmp_box? no, 80 bytes needed
                    let swp=m_take(80);
                    m_copy(swp,raw_cands+a*80,80);
                    m_copy(raw_cands+a*80,raw_cands+best_b*80,80);
                    m_copy(raw_cands+best_b*80,swp,80);
                }
                a=a+1;
            }
            let keep=rcnt;if keep>K {keep=K;}
            store64(cand_cnt+i*8,keep);
            if keep>0 {m_copy(cand_tbl+i*K*80,raw_cands,keep*80);}
        }
        i=i+1;
    }

    // Stage 2: Coupled conflict-directed solver (MRV + relaxation + 1-step cascade)
    let nbr_list=m_take(n*64*8);
    let nbr_cnt=m_take(n*8);
    gui__zero(nbr_cnt,n*8);
    i=0;
    while i<n {
        let pm=pmeta+i*64;
        if load64(pm+56) && load64(cand_cnt+i*8)>0 {
            let is_back=load64(pm+48);
            let ex0=load64(pm);let ey0=load64(pm+8);
            let ex1=load64(pm+16);let ey1=load64(pm+24);
            let nc=0;
            let j=0;
            while j<n && nc<64 {
                if j!=i {
                    let pmj=pmeta+j*64;
                    if load64(pmj+56) && load64(cand_cnt+j*8)>0 && load64(pmj+48)==is_back {
                        if load64(pmj+16)>ex0-5000 && load64(pmj)<ex1+5000
                            && load64(pmj+24)>ey0-5000 && load64(pmj+8)<ey1+5000 {
                            store64(nbr_list+(i*64+nc)*8,j);
                            nc=nc+1;
                        }
                    }
                }
                j=j+1;
            }
            store64(nbr_cnt+i*8,nc);
        }
        i=i+1;
    }

    // Build MRV order: ascending clean-candidate count (< 2000)
    let order=m_take(n*8);
    let mrv_score=m_take(n*8);
    let unl_cnt=0;
    i=0;
    while i<n {
        let kc=load64(cand_cnt+i*8);
        if kc>0 {
            let clean=0;let ci=0;
            while ci<kc {
                if load64(cand_tbl+(i*K+ci)*80+72)<2000 {clean=clean+1;}
                ci=ci+1;
            }
            store64(order+unl_cnt*8,i);
            store64(mrv_score+i*8,clean);
            unl_cnt=unl_cnt+1;
        }
        i=i+1;
    }
    let oi=0;
    while oi<unl_cnt {
        let best_oj=oi;let best_sc=load64(mrv_score+load64(order+oi*8)*8);
        let oj=oi+1;
        while oj<unl_cnt {
            let sc=load64(mrv_score+load64(order+oj*8)*8);
            if sc<best_sc {best_sc=sc;best_oj=oj;}
            oj=oj+1;
        }
        if best_oj!=oi {
            let t=load64(order+oi*8);
            store64(order+oi*8,load64(order+best_oj*8));
            store64(order+best_oj*8,t);
        }
        oi=oi+1;
    }

    let choice=m_take(n*8);
    let assigned=m_take(n*8);
    gui__zero(choice,n*8);
    gui__zero(assigned,n*8);

    // MRV greedy initialization
    oi=0;
    while oi<unl_cnt {
        let u=load64(order+oi*8);
        let kc=load64(cand_cnt+u*8);
        let nc=load64(nbr_cnt+u*8);
        let best_c=0;let best_cost=0x7fffffffffffffff;
        let ci=0;
        while ci<kc {
            let cost=load64(cand_tbl+(u*K+ci)*80+72);
            let ni=0;
            while ni<nc {
                let nb=load64(nbr_list+(u*64+ni)*8);
                if load64(assigned+nb*8) {
                    cost=cost+puppy_silk_pair_cost(cand_tbl,u,ci,nb,load64(choice+nb*8));
                }
                ni=ni+1;
            }
            if cost<best_cost {best_cost=cost;best_c=ci;}
            ci=ci+1;
        }
        store64(choice+u*8,best_c);
        store64(assigned+u*8,1);
        oi=oi+1;
    }

    // Iterative relaxation + 1-step cascading (up to 8 passes)
    let pass=0;let changed=1;
    while pass<8 && changed {
        changed=0;
        oi=0;
        while oi<unl_cnt {
            let u=load64(order+oi*8);
            let kc=load64(cand_cnt+u*8);
            let nc=load64(nbr_cnt+u*8);
            let cur_c=load64(choice+u*8);

            let cur_cost=load64(cand_tbl+(u*K+cur_c)*80+72);
            let ni=0;
            while ni<nc {
                let nb=load64(nbr_list+(u*64+ni)*8);
                cur_cost=cur_cost+puppy_silk_pair_cost(cand_tbl,u,cur_c,nb,load64(choice+nb*8));
                ni=ni+1;
            }

            let best_c=cur_c;let best_cost=cur_cost;
            let ci=0;
            while ci<kc {
                let cost=load64(cand_tbl+(u*K+ci)*80+72);
                if cost<best_cost {
                    ni=0;
                    while ni<nc {
                        let nb=load64(nbr_list+(u*64+ni)*8);
                        cost=cost+puppy_silk_pair_cost(cand_tbl,u,ci,nb,load64(choice+nb*8));
                        ni=ni+1;
                    }
                    if cost<best_cost {best_cost=cost;best_c=ci;}
                }
                ci=ci+1;
            }
            if best_c!=cur_c {
                store64(choice+u*8,best_c);
                cur_c=best_c;cur_cost=best_cost;
                changed=1;
            }

            // 1-step cascade if u still collides
            if cur_cost>=20000 {
                ci=0;let cascaded=0;
                while ci<kc && !cascaded {
                    let st_u=load64(cand_tbl+(u*K+ci)*80+72);
                    if st_u<8000 {
                        let hit_cnt=0;let hit_nb=-1;
                        ni=0;
                        while ni<nc && hit_cnt<=1 {
                            let nb=load64(nbr_list+(u*64+ni)*8);
                            if puppy_silk_pair_cost(cand_tbl,u,ci,nb,load64(choice+nb*8))>0 {
                                hit_cnt=hit_cnt+1;hit_nb=nb;
                            }
                            ni=ni+1;
                        }
                        if hit_cnt==1 && hit_nb>=0 {
                            let v=hit_nb;
                            let v_cur=load64(choice+v*8);
                            let v_kc=load64(cand_cnt+v*8);
                            let v_nc=load64(nbr_cnt+v*8);
                            let old_v_cost=load64(cand_tbl+(v*K+v_cur)*80+72);
                            let vni=0;
                            while vni<v_nc {
                                let vnb=load64(nbr_list+(v*64+vni)*8);
                                if vnb==u {old_v_cost=old_v_cost+puppy_silk_pair_cost(cand_tbl,v,v_cur,u,cur_c);}
                                else {old_v_cost=old_v_cost+puppy_silk_pair_cost(cand_tbl,v,v_cur,vnb,load64(choice+vnb*8));}
                                vni=vni+1;
                            }
                            let old_comb=cur_cost+old_v_cost-puppy_silk_pair_cost(cand_tbl,u,cur_c,v,v_cur);

                            let best_vc=v_cur;let best_v_cost=0x7fffffffffffffff;
                            let vci=0;
                            while vci<v_kc {
                                let vc=load64(cand_tbl+(v*K+vci)*80+72);
                                vni=0;
                                while vni<v_nc {
                                    let vnb=load64(nbr_list+(v*64+vni)*8);
                                    if vnb==u {vc=vc+puppy_silk_pair_cost(cand_tbl,v,vci,u,ci);}
                                    else {vc=vc+puppy_silk_pair_cost(cand_tbl,v,vci,vnb,load64(choice+vnb*8));}
                                    vni=vni+1;
                                }
                                if vc<best_v_cost {best_v_cost=vc;best_vc=vci;}
                                vci=vci+1;
                            }
                            let new_comb=st_u+best_v_cost;
                            if new_comb<old_comb {
                                store64(choice+u*8,ci);
                                store64(choice+v*8,best_vc);
                                changed=1;cascaded=1;
                            }
                        }
                    }
                    ci=ci+1;
                }
            }
            oi=oi+1;
        }
        pass=pass+1;
    }

    // Write winning candidate into returned records
    i=0;
    while i<n {
        if load64(cand_cnt+i*8)>0 {
            let srec=cg_at(res,i);
            let win=cand_tbl+(i*K+load64(choice+i*8))*80;
            store64(srec+16,load64(win));store64(srec+24,load64(win+8));
            store64(srec+32,load64(win+16));store64(srec+40,load64(win+24));
            store64(srec+48,load64(win+32));store64(srec+64,0);
            store64(srec+72,load64(win+40));store64(srec+80,load64(win+48));
            store64(srec+88,load64(win+56));store64(srec+96,load64(win+64));
        }
        i=i+1;
    }
    return res;
}

fn puppy_pcb_find_placement(elec,board,comp_w) {
    if !elec || !board || !comp_w || !m_len(comp_w) {return 0;}
    let comp=puppy_netlist_find_component(elec,comp_w);
    if !comp {return 0;}
    let cid=j_string(comp,"id");
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        if m_eq(j_string(pl,"component_id"),cid) {return pl;}
        pl=load64(pl+24);
    }
    return 0;
}

fn puppy_pcb_place_ref_label(doc,board_w,comp_w,op) {
    let elec=puppy_netlist_electrical(doc);
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    if !comp_w || !m_len(comp_w) {cg_fail("place_ref_label requires component");return 0;}
    let pl=puppy_pcb_find_placement(elec,b,comp_w);
    if !pl {cg_fail(m_cat("Placed component not found: ",comp_w));return 0;}

    if j_value(j_get(op,"reset")) {
        cg_j_set(pl,"ref_at",j_new(0,0));
        cg_j_set(pl,"ref_rot",j_new(0,0));
        cg_j_set(pl,"ref_size",j_new(0,0));
        cg_j_set(pl,"ref_locked",j_new(0,0));
        cg_j_set(pl,"hide_ref",j_new(5,0));
        return 1;
    }

    let xy=m_take(16);let has_at=0;
    let at_n=j_get(op,"ref_at");if !at_n {at_n=j_get(op,"at");}
    if at_n && puppy_pcb_xy_um(at_n,xy) {
        cg_j_set(pl,"ref_at",puppy_pcb_make_xy_json(load64(xy),load64(xy+8)));
        has_at=1;
    }

    let rot_n=j_get(op,"ref_rot");if !rot_n {rot_n=j_get(op,"rotation");}
    if rot_n && (j_kind(rot_n)==1 || j_kind(rot_n)==2) {
        let r=0;
        if j_get(op,"ref_rot") {r=j_integer(op,"ref_rot");}else {r=j_integer(op,"rotation");}
        r=((r%360)+360)%360;
        cg_j_int(pl,"ref_rot",r);
    }

    let sz_n=j_get(op,"ref_size");if !sz_n {sz_n=j_get(op,"size");}
    if sz_n && (j_kind(sz_n)==1 || j_kind(sz_n)==2) {
        let sz=puppy_pcb_mm_to_um(sz_n,950);
        if sz<500 {sz=500;}if sz>3000 {sz=3000;}
        cg_j_set(pl,"ref_size",puppy_pcb_um_to_json(sz));
    }

    let hide_n=j_get(op,"hide_ref");if !hide_n {hide_n=j_get(op,"hide");}
    if hide_n && j_kind(hide_n)==5 {
        cg_j_set(pl,"hide_ref",j_new(5,j_value(hide_n)!=0));
    }

    let lock_n=j_get(op,"ref_locked");if !lock_n {lock_n=j_get(op,"locked");}
    if lock_n && j_kind(lock_n)==5 {
        cg_j_set(pl,"ref_locked",j_new(5,j_value(lock_n)!=0));
    }else if has_at {
        cg_j_set(pl,"ref_locked",j_new(5,1));
    }
    return 1;
}

fn puppy_pcb_bake_silk_labels(doc,board_w,lock_flag) {
    let elec=puppy_netlist_electrical(doc);
    let b=puppy_pcb_ensure_editable_board(doc,board_w);
    if !b {return 0;}
    let wh=m_take(16);
    puppy_pcb_board_size_um(b,wh);
    let labels=puppy_pcb_solve_silk_labels(elec,b,load64(wh),load64(wh+8));
    let pl=pc_first(j_get(b,"placements"));
    let i=0;let n=cg_count(labels);
    while pl && i<n {
        let srec=cg_at(labels,i);
        if load64(srec+8) && !load64(srec+64) {
            cg_j_set(pl,"ref_at",puppy_pcb_make_xy_json(load64(srec+16),load64(srec+24)));
            cg_j_int(pl,"ref_rot",load64(srec+48));
            cg_j_set(pl,"ref_size",puppy_pcb_um_to_json(load64(srec+32)));
            if lock_flag {cg_j_set(pl,"ref_locked",j_new(5,1));}
        }
        pl=load64(pl+24);
        i=i+1;
    }
    return 1;
}
