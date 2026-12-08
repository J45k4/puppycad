// Multi-Stage Capacity Mesh & Hypergraph PCB Autorouter for PuppyCAD.
// Architecture inspired by tscircuit's @tscircuit/capacity-autorouter:
//   Stage 0: Problem extraction, fixed route seeding (preserveExisting), B.Cu zone stitching, MST decomposition
//   Stage 1: Adaptive Quadtree Capacity Mesh subdivision (CapacityMeshNodeSolver)
//   Stage 2: Region Boundary Port Edge Graph construction (CapacityMeshEdgeSolver)
//   Stage 3: Global Hypergraph A* Pathing with negotiated congestion & selective rip-up (CapacityPathingSolver)
//   Stage 4: Uniform Port Distribution & Topological Unraveling along edges (UnravelSolver)
//   Stage 5: Guided Corridor Follow + High-Density 2-Layer 0°/45°/90° A* + Detailed Rip-Up-and-Reroute
//   Stage 6: Trace Simplification (0°/45°/90° string-pulling) & Redundant Via Elimination
//
// All coordinates and dimensions use 64-bit signed integer micrometers (um).
// Transient solver arrays use alloc() + munmap via puppy_ar_free() to avoid scratch-arena exhaustion.

fn puppy_ar_alloc(bytes) {
    if bytes<=0 {bytes=8;}
    let p=alloc(bytes);
    m_assert(p>0,"PCB autorouter out of memory");
    gui__zero(p,bytes);
    return p;
}

fn puppy_ar_free(ptr,bytes) {
    if ptr && bytes>0 {syscall(11,ptr,bytes,0,0,0,0);}
    return 0;
}

fn puppy_ar_min(a,b) {if a<b {return a;}return b;}
fn puppy_ar_max(a,b) {if a>b {return a;}return b;}
fn puppy_ar_clamp(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}

// Router context layout (400 bytes):
//   +0   elec
//   +8   board
//   +16  bw (um)
//   +24  bh (um)
//   +32  board_clr (um)
//   +40  pads (cg_array)
//   +48  pad_cnt
//   +56  holes (cg_array)
//   +64  hole_cnt
//   +72  segs_buf (alloc: 80 bytes/seg [x0,y0,x1,y1,w,lmask,nid,conn_id,nid_i,clr_um])
//   +80  segs_cnt
//   +88  segs_cap
//   +96  vias_buf (alloc: 72 bytes/via [vx,vy,r,diam,drill,nid,conn_id,nid_i,clr_um])
//   +104 vias_cnt
//   +112 vias_cap
//   +120 conns_buf (alloc: 80 bytes/conn [nid,pa,pb,trk_w,via_d,via_dr,clr_um,conn_id,dist,nid_i])
//   +128 conns_cnt
//   +136 pad_node_map (alloc: pad_cnt*8)
//   +144 nodes_buf (alloc: 80 bytes/node [x0,y0,x1,y1,cx,cy,avail_z,is_target,nid,cap_x100])
//   +152 nodes_cnt
//   +160 nodes_cap
//   +168 node_used (alloc: nodes_cap*8)
//   +176 node_hist (alloc: nodes_cap*8)
//   +184 edges_buf (alloc: 80 bytes/edge [u,v,x0,y0,x1,y1,lmask,len,cap_x100,hist])
//   +192 edges_cnt
//   +200 edges_cap
//   +208 edge_used (alloc: edges_cap*8)
//   +216 adj_head (alloc: nodes_cap*8)
//   +224 adj_edge (alloc: edges_cap*16)
//   +232 adj_nbr (alloc: edges_cap*16)
//   +240 adj_next (alloc: edges_cap*16)
//   +248 adj_cnt
//   +256 gpath_nodes (alloc: conns_cnt*8)
//   +264 gpath_layers (alloc: conns_cnt*8)
//   +272 gpath_edges (alloc: conns_cnt*8)
//   +280 gpath_len (alloc: conns_cnt*8)
//   +288 wpt_x (alloc: conns_cnt*8)
//   +296 wpt_y (alloc: conns_cnt*8)
//   +304 wpt_l (alloc: conns_cnt*8)
//   +312 wpt_cnt (alloc: conns_cnt*8)
//   +320 conn_ok (alloc: conns_cnt*8)
//   +336 net_map (j_object: net_id str -> 1-based int; 0=empty)
//   +344 net_cnt
//   +352 pads_flat (alloc: max(pad_cnt,1)*64 [x,y,hw,hh,lmask,nid_i,clr_um,pr_half])
//   +360 holes_flat (alloc: max(hole_cnt,1)*24 [x,y,r])

fn puppy_ar_net_idx(ctx,nid) {
    if !m_len(nid) {return 0;}
    let nm=load64(ctx+336);
    let idx=j_integer(nm,nid);
    if idx>0 {return idx;}
    idx=load64(ctx+344)+1;
    store64(ctx+344,idx);
    cg_j_int(nm,nid,idx);
    return idx;
}

fn puppy_ar_ctx_new(elec,board,bw,bh,board_clr,pads,holes) {
    let ctx=puppy_ar_alloc(400);
    store64(ctx,elec);store64(ctx+8,board);
    store64(ctx+16,bw);store64(ctx+24,bh);store64(ctx+32,board_clr);
    let pc=cg_count(pads);let hc=cg_count(holes);
    store64(ctx+40,pads);store64(ctx+48,pc);
    store64(ctx+56,holes);store64(ctx+64,hc);
    let scap=512;let vcap=256;
    store64(ctx+72,puppy_ar_alloc(scap*80));store64(ctx+80,0);store64(ctx+88,scap);
    store64(ctx+96,puppy_ar_alloc(vcap*72));store64(ctx+104,0);store64(ctx+112,vcap);
    store64(ctx+336,j_object());store64(ctx+344,0);

    let pflat=puppy_ar_alloc(puppy_ar_max(pc,1)*64);
    let pi=0;
    while pi<pc {
        let wp=cg_at(pads,pi);
        let pn=load64(wp+56);
        let nid_i=puppy_ar_net_idx(ctx,pn);
        let pclr=puppy_pcb_net_clearance_um(elec,board_clr,pn);
        let pw=load64(wp+16);let ph=load64(wp+24);
        let pr_half=puppy_ar_min(pw,ph)/2;
        let fp=pflat+pi*64;
        store64(fp,load64(wp));store64(fp+8,load64(wp+8));
        store64(fp+16,pw/2);store64(fp+24,ph/2);
        store64(fp+32,load64(wp+40));store64(fp+40,nid_i);
        store64(fp+48,pclr);store64(fp+56,pr_half);
        pi=pi+1;
    }
    store64(ctx+352,pflat);

    let hflat=puppy_ar_alloc(puppy_ar_max(hc,1)*24);
    let hi=0;
    while hi<hc {
        let dr=cg_at(holes,hi);
        let hp=hflat+hi*24;
        store64(hp,load64(dr));store64(hp+8,load64(dr+8));store64(hp+16,load64(dr+16));
        hi=hi+1;
    }
    store64(ctx+360,hflat);
    return ctx;
}

fn puppy_ar_ctx_free(ctx) {
    if !ctx {return 0;}
    puppy_ar_free(load64(ctx+352),puppy_ar_max(load64(ctx+48),1)*64);
    puppy_ar_free(load64(ctx+360),puppy_ar_max(load64(ctx+64),1)*24);
    puppy_ar_free(load64(ctx+72),load64(ctx+88)*80);
    puppy_ar_free(load64(ctx+96),load64(ctx+112)*72);
    let cc=load64(ctx+128);
    if cc>0 {
        let gp_n=load64(ctx+256);let gp_l=load64(ctx+264);
        let gp_e=load64(ctx+272);let gp_len=load64(ctx+280);
        let wx=load64(ctx+288);let wy=load64(ctx+296);
        let wl=load64(ctx+304);let wc=load64(ctx+312);
        let ci=0;
        while ci<cc {
            let gl=0;if gp_len {gl=load64(gp_len+ci*8);}
            if gl>0 {
                if gp_n {puppy_ar_free(load64(gp_n+ci*8),gl*8);}
                if gp_l {puppy_ar_free(load64(gp_l+ci*8),gl*8);}
                if gp_e {puppy_ar_free(load64(gp_e+ci*8),gl*8);}
            }
            let wn=0;if wc {wn=load64(wc+ci*8);}
            if wn>0 {
                if wx {puppy_ar_free(load64(wx+ci*8),wn*8);}
                if wy {puppy_ar_free(load64(wy+ci*8),wn*8);}
                if wl {puppy_ar_free(load64(wl+ci*8),wn*8);}
            }
            ci=ci+1;
        }
        puppy_ar_free(load64(ctx+120),cc*80);
        puppy_ar_free(gp_n,cc*8);puppy_ar_free(gp_l,cc*8);
        puppy_ar_free(gp_e,cc*8);puppy_ar_free(gp_len,cc*8);
        puppy_ar_free(wx,cc*8);puppy_ar_free(wy,cc*8);
        puppy_ar_free(wl,cc*8);puppy_ar_free(wc,cc*8);
        puppy_ar_free(load64(ctx+320),cc*8);
    }
    puppy_ar_free(load64(ctx+136),load64(ctx+48)*8);
    let ncap=load64(ctx+160);
    if ncap>0 {
        puppy_ar_free(load64(ctx+144),ncap*80);
        puppy_ar_free(load64(ctx+168),ncap*8);
        puppy_ar_free(load64(ctx+176),ncap*8);
        puppy_ar_free(load64(ctx+216),ncap*8);
    }
    let ecap=load64(ctx+200);
    if ecap>0 {
        puppy_ar_free(load64(ctx+184),ecap*80);
        puppy_ar_free(load64(ctx+208),ecap*8);
        puppy_ar_free(load64(ctx+224),ecap*16);
        puppy_ar_free(load64(ctx+232),ecap*16);
        puppy_ar_free(load64(ctx+240),ecap*16);
    }
    puppy_ar_free(ctx,400);
    return 0;
}

fn puppy_ar_push_seg(ctx,x0,y0,x1,y1,w_um,lmask,nid,nid_i,clr_um,conn_id) {
    if x0==x1 && y0==y1 {return 0;}
    let cnt=load64(ctx+80);let cap=load64(ctx+88);
    if cnt>=cap {
        let ncap=cap*2;
        let nb=puppy_ar_alloc(ncap*80);
        m_copy(nb,load64(ctx+72),cnt*80);
        puppy_ar_free(load64(ctx+72),cap*80);
        store64(ctx+72,nb);store64(ctx+88,ncap);
    }
    let p=load64(ctx+72)+cnt*80;
    store64(p,x0);store64(p+8,y0);store64(p+16,x1);store64(p+24,y1);
    store64(p+32,w_um);store64(p+40,lmask);store64(p+48,nid);store64(p+56,conn_id);
    store64(p+64,nid_i);store64(p+72,clr_um);
    store64(ctx+80,cnt+1);
    return 1;
}

fn puppy_ar_push_via(ctx,vx,vy,diam_um,drill_um,nid,nid_i,clr_um,conn_id) {
    let cnt=load64(ctx+104);let vbuf=load64(ctx+96);
    let i=0;
    while i<cnt {
        let vp=vbuf+i*72;
        if load64(vp+56)==nid_i {
            let dx=vx-load64(vp);let dy=vy-load64(vp+8);
            if dx*dx+dy*dy<10000 {return 0;}
        }
        i=i+1;
    }
    let cap=load64(ctx+112);
    if cnt>=cap {
        let ncap=cap*2;
        let nb=puppy_ar_alloc(ncap*72);
        m_copy(nb,vbuf,cnt*72);
        puppy_ar_free(vbuf,cap*72);
        store64(ctx+96,nb);store64(ctx+112,ncap);
        vbuf=nb;
    }
    let p=vbuf+cnt*72;
    store64(p,vx);store64(p+8,vy);store64(p+16,diam_um/2);
    store64(p+24,diam_um);store64(p+32,drill_um);store64(p+40,nid);store64(p+48,conn_id);
    store64(p+56,nid_i);store64(p+64,clr_um);
    store64(ctx+104,cnt+1);
    return 1;
}

// --- Exact DRC-Compliant Clearance & Distance Primitives ---
fn puppy_ar_pt_rect_dist2(px,py,hw,hh,x,y) {
    let dx=0;
    if x<px-hw {dx=(px-hw)-x;}else if x>px+hw {dx=x-(px+hw);}
    let dy=0;
    if y<py-hh {dy=(py-hh)-y;}else if y>py+hh {dy=y-(py+hh);}
    return dx*dx+dy*dy;
}

fn puppy_ar_seg_rect_dist2(px,py,hw,hh,x0,y0,x1,y1) {
    if x0==x1 && y0==y1 {return puppy_ar_pt_rect_dist2(px,py,hw,hh,x0,y0);}
    let bx0=x0;let bx1=x1;if bx1<bx0 {bx0=x1;bx1=x0;}
    let by0=y0;let by1=y1;if by1<by0 {by0=y1;by1=y0;}
    let rx0=px-hw;let rx1=px+hw;let ry0=py-hh;let ry1=py+hh;
    if bx1<rx0 || bx0>rx1 || by1<ry0 || by0>ry1 {
        let dx=0;if bx1<rx0 {dx=rx0-bx1;}else if bx0>rx1 {dx=bx0-rx1;}
        let dy=0;if by1<ry0 {dy=ry0-by1;}else if by0>ry1 {dy=by0-ry1;}
        return dx*dx+dy*dy;
    }
    if x0>=rx0 && x0<=rx1 && y0>=ry0 && y0<=ry1 {return 0;}
    if x1>=rx0 && x1<=rx1 && y1>=ry0 && y1<=ry1 {return 0;}
    if puppy_pcb_segs_intersect(x0,y0,x1,y1,rx0,ry0,rx1,ry0) {return 0;}
    if puppy_pcb_segs_intersect(x0,y0,x1,y1,rx1,ry0,rx1,ry1) {return 0;}
    if puppy_pcb_segs_intersect(x0,y0,x1,y1,rx1,ry1,rx0,ry1) {return 0;}
    if puppy_pcb_segs_intersect(x0,y0,x1,y1,rx0,ry1,rx0,ry0) {return 0;}
    let d=puppy_pcb_seg_seg_dist2(x0,y0,x1,y1,rx0,ry0,rx1,ry0);
    let d2=puppy_pcb_seg_seg_dist2(x0,y0,x1,y1,rx1,ry0,rx1,ry1);if d2<d {d=d2;}
    let d3=puppy_pcb_seg_seg_dist2(x0,y0,x1,y1,rx1,ry1,rx0,ry1);if d3<d {d=d3;}
    let d4=puppy_pcb_seg_seg_dist2(x0,y0,x1,y1,rx0,ry1,rx0,ry0);if d4<d {d=d4;}
    return d;
}

fn puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,x0,y0,x1,y1,trk_w) {
    let bw=load64(ctx+16);let bh=load64(ctx+24);let bclr=load64(ctx+32);
    let htw=trk_w/2;
    let margin=bclr+htw+25;
    if x0<margin || x0>bw-margin || x1<margin || x1>bw-margin {return 0;}
    if y0<margin || y0>bh-margin || y1<margin || y1>bh-margin {return 0;}

    let hflat=load64(ctx+360);let hc=load64(ctx+64);let hi=0;
    while hi<hc {
        let hp=hflat+hi*24;
        let md=load64(hp+16)+htw+bclr+100;
        if puppy_pcb_seg_pt_dist2(load64(hp),load64(hp+8),x0,y0,x1,y1)<md*md {return 0;}
        hi=hi+1;
    }

    let min_x=x0;if x1<min_x {min_x=x1;}
    let max_x=x0;if x1>max_x {max_x=x1;}
    let min_y=y0;if y1<min_y {min_y=y1;}
    let max_y=y0;if y1>max_y {max_y=y1;}

    let pflat=load64(ctx+352);let pc=load64(ctx+48);let pi=0;
    while pi<pc {
        let fp=pflat+pi*64;
        if (load64(fp+32)&lmask) && load64(fp+40)!=nid_i {
            let wpx=load64(fp);let wpy=load64(fp+8);
            let hw=load64(fp+16);let hh=load64(fp+24);
            let req=my_clr;let oc=load64(fp+48);if oc>req {req=oc;}
            let md_rect=htw+req+25;
            if max_x+md_rect>=wpx-hw && min_x-md_rect<=wpx+hw && max_y+md_rect>=wpy-hh && min_y-md_rect<=wpy+hh {
                if puppy_ar_seg_rect_dist2(wpx,wpy,hw,hh,x0,y0,x1,y1)<md_rect*md_rect {return 0;}
                let md_ctr=htw+load64(fp+56)+req-50;if md_ctr<100 {md_ctr=100;}
                if puppy_pcb_seg_pt_dist2(wpx,wpy,x0,y0,x1,y1)<md_ctr*md_ctr {return 0;}
            }
        }
        pi=pi+1;
    }

    let sbuf=load64(ctx+72);let sc=load64(ctx+80);let si=0;
    while si<sc {
        let sg=sbuf+si*80;
        if (load64(sg+40)&lmask) && load64(sg+64)!=nid_i {
            let sax=load64(sg);let say=load64(sg+8);
            let sbx=load64(sg+16);let sby=load64(sg+24);
            let req=my_clr;let oc=load64(sg+72);if oc>req {req=oc;}
            let md=(trk_w+load64(sg+32))/2+req+25;
            let smnx=sax;if sbx<smnx {smnx=sbx;}let smxx=sax;if sbx>smxx {smxx=sbx;}
            let smny=say;if sby<smny {smny=sby;}let smxy=say;if sby>smxy {smxy=sby;}
            if max_x+md>=smnx && min_x-md<=smxx && max_y+md>=smny && min_y-md<=smxy {
                if puppy_pcb_seg_seg_dist2(x0,y0,x1,y1,sax,say,sbx,sby)<md*md {return 0;}
            }
        }
        si=si+1;
    }

    let vbuf=load64(ctx+96);let vc=load64(ctx+104);let vi=0;
    while vi<vc {
        let vr=vbuf+vi*72;
        if load64(vr+56)!=nid_i {
            let vx=load64(vr);let vy=load64(vr+8);
            let req=my_clr;let oc=load64(vr+64);if oc>req {req=oc;}
            let md=htw+load64(vr+16)+req+25;
            if vx>=min_x-md && vx<=max_x+md && vy>=min_y-md && vy<=max_y+md {
                if puppy_pcb_seg_pt_dist2(vx,vy,x0,y0,x1,y1)<md*md {return 0;}
            }
        }
        vi=vi+1;
    }
    return 1;
}

fn puppy_ar_seg_clear_local(ctx,nid_i,my_clr,lmask,x0,y0,x1,y1,trk_w,loc_pads,loc_pc,loc_segs,loc_sc,loc_vias,loc_vc) {
    let bw=load64(ctx+16);let bh=load64(ctx+24);let bclr=load64(ctx+32);
    let htw=trk_w/2;
    let margin=bclr+htw+25;
    if x0<margin || x0>bw-margin || x1<margin || x1>bw-margin {return 0;}
    if y0<margin || y0>bh-margin || y1<margin || y1>bh-margin {return 0;}

    let hflat=load64(ctx+360);let hc=load64(ctx+64);let hi=0;
    while hi<hc {
        let hp=hflat+hi*24;
        let md=load64(hp+16)+htw+bclr+100;
        if puppy_pcb_seg_pt_dist2(load64(hp),load64(hp+8),x0,y0,x1,y1)<md*md {return 0;}
        hi=hi+1;
    }

    let min_x=x0;if x1<min_x {min_x=x1;}
    let max_x=x0;if x1>max_x {max_x=x1;}
    let min_y=y0;if y1<min_y {min_y=y1;}
    let max_y=y0;if y1>max_y {max_y=y1;}

    let pflat=load64(ctx+352);let k=0;
    while k<loc_pc {
        let fp=pflat+load64(loc_pads+k*8)*64;
        if load64(fp+32)&lmask {
            let wpx=load64(fp);let wpy=load64(fp+8);
            let hw=load64(fp+16);let hh=load64(fp+24);
            let req=my_clr;let oc=load64(fp+48);if oc>req {req=oc;}
            let md_rect=htw+req+25;
            if max_x+md_rect>=wpx-hw && min_x-md_rect<=wpx+hw && max_y+md_rect>=wpy-hh && min_y-md_rect<=wpy+hh {
                if puppy_ar_seg_rect_dist2(wpx,wpy,hw,hh,x0,y0,x1,y1)<md_rect*md_rect {return 0;}
                let md_ctr=htw+load64(fp+56)+req-50;if md_ctr<100 {md_ctr=100;}
                if puppy_pcb_seg_pt_dist2(wpx,wpy,x0,y0,x1,y1)<md_ctr*md_ctr {return 0;}
            }
        }
        k=k+1;
    }

    let sbuf=load64(ctx+72);k=0;
    while k<loc_sc {
        let sg=sbuf+load64(loc_segs+k*8)*80;
        if load64(sg+40)&lmask {
            let sax=load64(sg);let say=load64(sg+8);
            let sbx=load64(sg+16);let sby=load64(sg+24);
            let req=my_clr;let oc=load64(sg+72);if oc>req {req=oc;}
            let md=(trk_w+load64(sg+32))/2+req+25;
            let smnx=sax;if sbx<smnx {smnx=sbx;}let smxx=sax;if sbx>smxx {smxx=sbx;}
            let smny=say;if sby<smny {smny=sby;}let smxy=say;if sby>smxy {smxy=sby;}
            if max_x+md>=smnx && min_x-md<=smxx && max_y+md>=smny && min_y-md<=smxy {
                if puppy_pcb_seg_seg_dist2(x0,y0,x1,y1,sax,say,sbx,sby)<md*md {return 0;}
            }
        }
        k=k+1;
    }

    let vbuf=load64(ctx+96);k=0;
    while k<loc_vc {
        let vr=vbuf+load64(loc_vias+k*8)*72;
        let vx=load64(vr);let vy=load64(vr+8);
        let req=my_clr;let oc=load64(vr+64);if oc>req {req=oc;}
        let md=htw+load64(vr+16)+req+25;
        if vx>=min_x-md && vx<=max_x+md && vy>=min_y-md && vy<=max_y+md {
            if puppy_pcb_seg_pt_dist2(vx,vy,x0,y0,x1,y1)<md*md {return 0;}
        }
        k=k+1;
    }
    return 1;
}

fn puppy_ar_via_clear(ctx,nid_i,my_clr,vx,vy,via_d,avoid_own_smd) {
    let bw=load64(ctx+16);let bh=load64(ctx+24);let bclr=load64(ctx+32);
    let vr=via_d/2;
    let margin=bclr+vr+25;
    if vx<margin || vx>bw-margin || vy<margin || vy>bh-margin {return 0;}

    let hflat=load64(ctx+360);let hc=load64(ctx+64);let hi=0;
    while hi<hc {
        let hp=hflat+hi*24;
        let dx=vx-load64(hp);let dy=vy-load64(hp+8);
        let md=load64(hp+16)+vr+bclr+100;
        if dx*dx+dy*dy<md*md {return 0;}
        hi=hi+1;
    }

    let pflat=load64(ctx+352);let pc=load64(ctx+48);let pi=0;
    while pi<pc {
        let fp=pflat+pi*64;
        let pn=load64(fp+40);
        let wpx=load64(fp);let wpy=load64(fp+8);
        let hw=load64(fp+16);let hh=load64(fp+24);
        if pn!=nid_i {
            let req=my_clr;let oc=load64(fp+48);if oc>req {req=oc;}
            let md=vr+req+40;
            if vx+md>=wpx-hw && vx-md<=wpx+hw && vy+md>=wpy-hh && vy-md<=wpy+hh {
                if puppy_ar_pt_rect_dist2(wpx,wpy,hw,hh,vx,vy)<md*md {return 0;}
            }
        }else if avoid_own_smd && load64(fp+32)!=3 {
            let md=vr+120;
            if vx+md>=wpx-hw && vx-md<=wpx+hw && vy+md>=wpy-hh && vy-md<=wpy+hh {
                if puppy_ar_pt_rect_dist2(wpx,wpy,hw,hh,vx,vy)<md*md {return 0;}
            }
        }
        pi=pi+1;
    }

    let sbuf=load64(ctx+72);let sc=load64(ctx+80);let si=0;
    while si<sc {
        let sg=sbuf+si*80;
        if load64(sg+64)!=nid_i {
            let req=my_clr;let oc=load64(sg+72);if oc>req {req=oc;}
            let md=vr+load64(sg+32)/2+req+25;
            let sax=load64(sg);let say=load64(sg+8);
            let sbx=load64(sg+16);let sby=load64(sg+24);
            let smnx=sax;if sbx<smnx {smnx=sbx;}let smxx=sax;if sbx>smxx {smxx=sbx;}
            let smny=say;if sby<smny {smny=sby;}let smxy=say;if sby>smxy {smxy=sby;}
            if vx+md>=smnx && vx-md<=smxx && vy+md>=smny && vy-md<=smxy {
                if puppy_pcb_seg_pt_dist2(vx,vy,sax,say,sbx,sby)<md*md {return 0;}
            }
        }
        si=si+1;
    }

    let vbuf=load64(ctx+96);let vc=load64(ctx+104);let vi=0;
    while vi<vc {
        let vo=vbuf+vi*72;
        if load64(vo+56)!=nid_i {
            let req=my_clr;let oc=load64(vo+64);if oc>req {req=oc;}
            let md=vr+load64(vo+16)+req+25;
            let dx=vx-load64(vo);let dy=vy-load64(vo+8);
            if cg_abs(dx)<md && cg_abs(dy)<md && dx*dx+dy*dy<md*md {return 0;}
        }
        vi=vi+1;
    }
    return 1;
}

// Try direct or single 45-deg octilinear 2-segment elbow (or 90-deg fallback) between (x0,y0)->(x1,y1).
// Writes 1 or 2 segments into out_pts (64 bytes max: [ax,ay,bx,by, ...] count returned).
fn puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lmask,trk_w,x0,y0,x1,y1,allow_any_angle,out_segs) {
    if x0==x1 && y0==y1 {return 0;}
    let dx=x1-x0;let dy=y1-y0;
    let adx=cg_abs(dx);let ady=cg_abs(dy);
    let oct=(dx==0 || dy==0 || adx==ady);
    if oct || allow_any_angle {
        if puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,x0,y0,x1,y1,trk_w) {
            store64(out_segs,x0);store64(out_segs+8,y0);
            store64(out_segs+16,x1);store64(out_segs+24,y1);
            return 1;
        }
    }
    // Two 45-degree chamfered elbows (straight+diag and diag+straight)
    let m=puppy_ar_min(adx,ady);
    let sx=1;if dx<0 {sx=-1;}
    let sy=1;if dy<0 {sy=-1;}
    if adx>0 && ady>0 && adx!=ady {
        let mx1=x0+sx*m;let my1=y0+sy*m;
        if puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,x0,y0,mx1,my1,trk_w)
            && puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,mx1,my1,x1,y1,trk_w) {
            store64(out_segs,x0);store64(out_segs+8,y0);store64(out_segs+16,mx1);store64(out_segs+24,my1);
            store64(out_segs+32,mx1);store64(out_segs+40,my1);store64(out_segs+48,x1);store64(out_segs+56,y1);
            return 2;
        }
        let mx2=x1-sx*m;let my2=y1-sy*m;
        if puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,x0,y0,mx2,my2,trk_w)
            && puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,mx2,my2,x1,y1,trk_w) {
            store64(out_segs,x0);store64(out_segs+8,y0);store64(out_segs+16,mx2);store64(out_segs+24,my2);
            store64(out_segs+32,mx2);store64(out_segs+40,my2);store64(out_segs+48,x1);store64(out_segs+56,y1);
            return 2;
        }
    }
    // Orthogonal L-bends
    if dx!=0 && dy!=0 {
        if puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,x0,y0,x1,y0,trk_w)
            && puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,x1,y0,x1,y1,trk_w) {
            store64(out_segs,x0);store64(out_segs+8,y0);store64(out_segs+16,x1);store64(out_segs+24,y0);
            store64(out_segs+32,x1);store64(out_segs+40,y0);store64(out_segs+48,x1);store64(out_segs+56,y1);
            return 2;
        }
        if puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,x0,y0,x0,y1,trk_w)
            && puppy_ar_seg_clear(ctx,nid_i,my_clr,lmask,x0,y1,x1,y1,trk_w) {
            store64(out_segs,x0);store64(out_segs+8,y0);store64(out_segs+16,x0);store64(out_segs+24,y1);
            store64(out_segs+32,x0);store64(out_segs+40,y1);store64(out_segs+48,x1);store64(out_segs+56,y1);
            return 2;
        }
    }
    return 0;
}

// --- Stage 0: B.Cu Zone Stitching + Existing Route Seeding + MST Decomposition ---
fn puppy_ar_stitch_zones(ctx) {
    let board=load64(ctx+8);let elec=load64(ctx);
    let pads=load64(ctx+40);let pc=load64(ctx+48);
    let bclr=load64(ctx+32);
    let zns=j_get(board,"zones");
    let zn=pc_first(zns);
    while zn {
        if m_eq(j_string(zn,"layer"),"B.Cu") {
            let nid=j_string(zn,"net_id");
            if m_len(nid) {
                let nid_i=puppy_ar_net_idx(ctx,nid);
                let zclr=puppy_pcb_net_clearance_um(elec,bclr,nid);
                let trk_w=puppy_pcb_net_min_width_um(elec,nid);if trk_w<300 {trk_w=300;}
                let via_d=900;let via_dr=400;if trk_w>=500 {via_d=1000;via_dr=500;}
                let pi=0;
                while pi<pc {
                    let wp=cg_at(pads,pi);
                    if m_eq(load64(wp+56),nid) {
                        let px=load64(wp);let py=load64(wp+8);
                        let lmask=load64(wp+40);
                        let inside=puppy_pcb_pt_in_zone(zn,px,py);
                        if !(inside && (lmask&2)) {
                            // Try short fanouts (orthogonal + 45-deg) + stitching via into B.Cu zone
                            let stitched=0;
                            let rad=1500;
                            while rad<=8500 && !stitched {
                                let dir=0;
                                while dir<8 && !stitched {
                                    let dx=0;let dy=0;
                                    if dir==0 {dx=rad;}
                                    else if dir==1 {dx=-rad;}
                                    else if dir==2 {dy=rad;}
                                    else if dir==3 {dy=-rad;}
                                    else {
                                        let d=(rad*707)/1000;
                                        if dir==4 {dx=d;dy=d;}
                                        else if dir==5 {dx=-d;dy=d;}
                                        else if dir==6 {dx=d;dy=-d;}
                                        else {dx=-d;dy=-d;}
                                    }
                                    let vx=px+dx;let vy=py+dy;
                                    let slm=2;if lmask&1 {slm=1;}
                                    if puppy_pcb_pt_in_zone(zn,vx,vy)
                                        && puppy_ar_via_clear(ctx,nid_i,zclr,vx,vy,via_d,1)
                                        && puppy_ar_seg_clear(ctx,nid_i,zclr,slm,px,py,vx,vy,trk_w) {
                                        puppy_ar_push_seg(ctx,px,py,vx,vy,trk_w,slm,nid,nid_i,zclr,-1);
                                        puppy_ar_push_via(ctx,vx,vy,via_d,via_dr,nid,nid_i,zclr,-1);
                                        stitched=1;
                                    }
                                    dir=dir+1;
                                }
                                rad=rad+1200;
                            }
                            if !stitched && lmask==3 && inside {stitched=1;}
                            if !stitched && lmask==1 && inside && puppy_ar_via_clear(ctx,nid_i,zclr,px,py,via_d,0) {
                                puppy_ar_push_via(ctx,px,py,via_d,via_dr,nid,nid_i,zclr,-1);
                            }
                        }
                    }
                    pi=pi+1;
                }
            }
        }
        zn=load64(zn+24);
    }
    return 1;
}

fn puppy_ar_seed_fixed_and_decompose(ctx,preserve_existing) {
    let board=load64(ctx+8);let elec=load64(ctx);let bclr=load64(ctx+32);
    let xy=m_take(16);let xy2=m_take(16);

    if preserve_existing {
        let tr=pc_first(j_get(board,"tracks"));
        while tr {
            if puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
                let lm=1;if m_eq(j_string(tr,"layer"),"B.Cu") {lm=2;}
                let tw=puppy_pcb_mm_to_um(j_get(tr,"width"),300);
                let tnid=j_string(tr,"net_id");
                let tnid_i=puppy_ar_net_idx(ctx,tnid);
                let tclr=puppy_pcb_net_clearance_um(elec,bclr,tnid);
                puppy_ar_push_seg(ctx,load64(xy),load64(xy+8),load64(xy2),load64(xy2+8),tw,lm,tnid,tnid_i,tclr,-1);
            }
            tr=load64(tr+24);
        }
        let vi=pc_first(j_get(board,"vias"));
        while vi {
            if puppy_pcb_xy_um(j_get(vi,"at"),xy) {
                let vd=puppy_pcb_mm_to_um(j_get(vi,"diameter"),1000);
                let vdr=puppy_pcb_mm_to_um(j_get(vi,"drill"),500);
                let vnid=j_string(vi,"net_id");
                let vnid_i=puppy_ar_net_idx(ctx,vnid);
                let vclr=puppy_pcb_net_clearance_um(elec,bclr,vnid);
                puppy_ar_push_via(ctx,load64(xy),load64(xy+8),vd,vdr,vnid,vnid_i,vclr,-1);
            }
            vi=load64(vi+24);
        }
    }

    puppy_ar_stitch_zones(ctx);

    // Union-find across existing pads + fixed segs + vias + zones to find remaining unrouted pairs
    let pc=load64(ctx+48);let pads=load64(ctx+40);
    let sc=load64(ctx+80);let sbuf=load64(ctx+72);
    let vc=load64(ctx+104);let vbuf=load64(ctx+96);
    let tot=pc+2*sc+vc;
    let parent=puppy_ar_alloc((tot+1)*8);
    let nx=puppy_ar_alloc((tot+1)*8);let ny=puppy_ar_alloc((tot+1)*8);
    let nl=puppy_ar_alloc((tot+1)*8);let nn=puppy_ar_alloc((tot+1)*8);let nni=puppy_ar_alloc((tot+1)*8);
    let i=0;while i<tot {store64(parent+i*8,i);i=i+1;}
    let pflat=load64(ctx+352);
    let pi=0;
    while pi<pc {
        let wp=cg_at(pads,pi);let fp=pflat+pi*64;
        store64(nx+pi*8,load64(wp));store64(ny+pi*8,load64(wp+8));
        store64(nl+pi*8,load64(wp+40));store64(nn+pi*8,load64(wp+56));
        store64(nni+pi*8,load64(fp+40));
        pi=pi+1;
    }
    let si=0;
    while si<sc {
        let sg=sbuf+si*80;let i0=pc+si*2;let i1=i0+1;
        store64(nx+i0*8,load64(sg));store64(ny+i0*8,load64(sg+8));
        store64(nl+i0*8,load64(sg+40));store64(nn+i0*8,load64(sg+48));store64(nni+i0*8,load64(sg+64));
        store64(nx+i1*8,load64(sg+16));store64(ny+i1*8,load64(sg+24));
        store64(nl+i1*8,load64(sg+40));store64(nn+i1*8,load64(sg+48));store64(nni+i1*8,load64(sg+64));
        puppy_pcb_union(parent,i0,i1);
        si=si+1;
    }
    let vi=0;
    while vi<vc {
        let vp=vbuf+vi*72;let iv=pc+2*sc+vi;
        store64(nx+iv*8,load64(vp));store64(ny+iv*8,load64(vp+8));
        store64(nl+iv*8,3);store64(nn+iv*8,load64(vp+40));store64(nni+iv*8,load64(vp+56));
        vi=vi+1;
    }
    let ia=0;
    while ia<tot {
        let nai=load64(nni+ia*8);
        if nai>0 {
            let ax=load64(nx+ia*8);let ay=load64(ny+ia*8);let la=load64(nl+ia*8);
            let ib=ia+1;
            while ib<tot {
                if load64(nni+ib*8)==nai && (load64(nl+ib*8)&la) {
                    let dx=ax-load64(nx+ib*8);let dy=ay-load64(ny+ib*8);
                    if dx*dx+dy*dy<=250000 {puppy_pcb_union(parent,ia,ib);}
                }
                ib=ib+1;
            }
        }
        ia=ia+1;
    }
    let zn=pc_first(j_get(board,"zones"));
    while zn {
        let znid=j_string(zn,"net_id");
        let znid_i=puppy_ar_net_idx(ctx,znid);
        let zl=1;if m_eq(j_string(zn,"layer"),"B.Cu") {zl=2;}
        let anchor=-1;
        ia=0;
        while ia<tot {
            if znid_i>0 && load64(nni+ia*8)==znid_i && (load64(nl+ia*8)&zl)
                && puppy_pcb_pt_in_zone(zn,load64(nx+ia*8),load64(ny+ia*8)) {
                if anchor<0 {anchor=ia;}else {puppy_pcb_union(parent,anchor,ia);}
            }
            ia=ia+1;
        }
        zn=load64(zn+24);
    }

    // Decompose remaining disconnected net components using Prim's MST
    let cap=puppy_ar_max(pc*2,32);
    let conns=puppy_ar_alloc(cap*80);
    let cc=0;
    let seen=j_object();
    pi=0;
    while pi<pc {
        let nid=load64(nn+pi*8);
        let nid_i=load64(nni+pi*8);
        if nid_i>0 && !j_get(seen,nid) {
            cg_j_int(seen,nid,1);
            let npads=cg_array();
            let pj=pi;
            while pj<pc {
                if load64(nni+pj*8)==nid_i {cg_push(npads,pj+1);} // store +1 so 0 never skipped
                pj=pj+1;
            }
            let np=cg_count(npads);
            if np>=2 {
                let trk_w=puppy_pcb_net_min_width_um(elec,nid);if trk_w<300 {trk_w=300;}
                let clr_um=load64(pflat+pi*64+48);
                let via_d=900;let via_dr=400;if trk_w>=500 {via_d=1000;via_dr=500;}

                // Seed MST from first pad's connected component
                let connected=puppy_ar_alloc(np*8);
                let r0=puppy_pcb_find_root(parent,cg_at(npads,0)-1);
                let m=0;
                while m<np {
                    if puppy_pcb_find_root(parent,cg_at(npads,m)-1)==r0 {store64(connected+m*8,1);}
                    m=m+1;
                }
                let step=0;
                while step<np {
                    let best_u=-1;let best_v=-1;let best_d2=0;
                    let u=0;
                    while u<np {
                        if load64(connected+u*8) {
                            let ui=cg_at(npads,u)-1;
                            let v=0;
                            while v<np {
                                if !load64(connected+v*8) {
                                    let vi2=cg_at(npads,v)-1;
                                    let dx=load64(nx+ui*8)-load64(nx+vi2*8);
                                    let dy=load64(ny+ui*8)-load64(ny+vi2*8);
                                    let d2=dx*dx+dy*dy;
                                    if best_u<0 || d2<best_d2 {best_u=u;best_v=v;best_d2=d2;}
                                }
                                v=v+1;
                            }
                        }
                        u=u+1;
                    }
                    if best_u>=0 {
                        let pa=cg_at(npads,best_u)-1;let pb=cg_at(npads,best_v)-1;
                        if cc>=cap {
                            let ncap=cap*2;let nc2=puppy_ar_alloc(ncap*80);
                            m_copy(nc2,conns,cc*80);puppy_ar_free(conns,cap*80);
                            conns=nc2;cap=ncap;
                        }
                        let cp=conns+cc*80;
                        store64(cp,nid);store64(cp+8,pa);store64(cp+16,pb);
                        store64(cp+24,trk_w);store64(cp+32,via_d);store64(cp+40,via_dr);
                        store64(cp+48,clr_um);store64(cp+56,cc);store64(cp+64,puppy_pcb_isqrt(best_d2));
                        store64(cp+72,nid_i);
                        cc=cc+1;

                        let rv=puppy_pcb_find_root(parent,pb);
                        m=0;
                        while m<np {
                            if puppy_pcb_find_root(parent,cg_at(npads,m)-1)==rv {store64(connected+m*8,1);}
                            m=m+1;
                        }
                    }else {step=np;}
                    step=step+1;
                }
                puppy_ar_free(connected,np*8);
            }
        }
        pi=pi+1;
    }
    puppy_ar_free(parent,(tot+1)*8);puppy_ar_free(nx,(tot+1)*8);puppy_ar_free(ny,(tot+1)*8);
    puppy_ar_free(nl,(tot+1)*8);puppy_ar_free(nn,(tot+1)*8);puppy_ar_free(nni,(tot+1)*8);

    // Insertion sort connections shortest-first, re-indexing conn_id
    i=1;
    while i<cc {
        let tmp=m_take(80);m_copy(tmp,conns+i*80,80);
        let dist=load64(tmp+64);
        let j=i-1;
        while j>=0 && load64(conns+j*80+64)>dist {
            m_copy(conns+(j+1)*80,conns+j*80,80);
            j=j-1;
        }
        m_copy(conns+(j+1)*80,tmp,80);
        i=i+1;
    }
    i=0;
    while i<cc {store64(conns+i*80+56,i);i=i+1;}

    if cc>0 {
        let exact=puppy_ar_alloc(cc*80);m_copy(exact,conns,cc*80);
        store64(ctx+120,exact);
    }
    store64(ctx+128,cc);
    puppy_ar_free(conns,cap*80);
    return 1;
}

// --- Stage 1 & Stage 2: Adaptive Quadtree Capacity Mesh & Boundary Port Edges ---
fn puppy_ar_box_should_split(ctx,x0,y0,x1,y1,max_open,min_cell) {
    let w=x1-x0;let h=y1-y0;let md=puppy_ar_max(w,h);
    if md<=min_cell {return 0;}
    if md>max_open {return 1;}
    let holes=load64(ctx+56);let hc=load64(ctx+64);let hi=0;
    while hi<hc {
        let dr=cg_at(holes,hi);
        let r=load64(dr+16)+600;
        let hx=load64(dr);let hy=load64(dr+8);
        if hx+r>x0 && hx-r<x1 && hy+r>y0 && hy-r<y1 {return 1;}
        hi=hi+1;
    }
    let pads=load64(ctx+40);let pc=load64(ctx+48);
    let hit_nets=0;let first_net="";let partial=0;let pi=0;
    while pi<pc {
        let wp=cg_at(pads,pi);
        let px=load64(wp);let py=load64(wp+8);
        let hw=load64(wp+16)/2+250;let hh=load64(wp+24)/2+250;
        if px+hw>x0 && px-hw<x1 && py+hh>y0 && py-hh<y1 {
            let nid=load64(wp+56);
            if !hit_nets {first_net=nid;hit_nets=1;}
            else if !m_eq(first_net,nid) {return 1;}
            if px-hw>x0 || px+hw<x1 || py-hh>y0 || py+hh<y1 {partial=1;}
        }
        pi=pi+1;
    }
    return partial;
}

fn puppy_ar_add_edge(ctx,u,v,x0,y0,x1,y1,lmask) {
    let cnt=load64(ctx+192);let cap=load64(ctx+200);
    if cnt>=cap {return 0;}
    let nodes=load64(ctx+144);
    let nu=nodes+u*80;let nv=nodes+v*80;
    let dx=load64(nv+32)-load64(nu+32);let dy=load64(nv+40)-load64(nu+40);
    let len=puppy_pcb_isqrt(dx*dx+dy*dy);if len<100 {len=100;}
    let ex=(x0-x1);let ey=(y0-y1);
    let span=puppy_ar_max(cg_abs(ex),cg_abs(ey));
    let cap_x100=(span*100)/750;if cap_x100<100 {cap_x100=100;}
    let ep=load64(ctx+184)+cnt*80;
    store64(ep,u);store64(ep+8,v);store64(ep+16,x0);store64(ep+24,y0);
    store64(ep+32,x1);store64(ep+40,y1);store64(ep+48,lmask);
    store64(ep+56,len);store64(ep+64,cap_x100);store64(ep+72,0);
    store64(ctx+192,cnt+1);

    // Add both directed adjacency entries
    let ah=load64(ctx+216);let ae=load64(ctx+224);let an=load64(ctx+232);let ax=load64(ctx+240);
    let ac=load64(ctx+248);
    store64(ae+ac*8,cnt);store64(an+ac*8,v);store64(ax+ac*8,load64(ah+u*8));store64(ah+u*8,ac);ac=ac+1;
    store64(ae+ac*8,cnt);store64(an+ac*8,u);store64(ax+ac*8,load64(ah+v*8));store64(ah+v*8,ac);ac=ac+1;
    store64(ctx+248,ac);
    return 1;
}

fn puppy_ar_build_capacity_mesh(ctx) {
    let bw=load64(ctx+16);let bh=load64(ctx+24);let bclr=load64(ctx+32);
    let pc=load64(ctx+48);let pads=load64(ctx+40);
    let holes=load64(ctx+56);let hc=load64(ctx+64);

    let margin=bclr+300;
    let bx0=margin;let by0=margin;let bx1=bw-margin;let by1=bh-margin;
    if bx1<=bx0+1000 {bx0=200;bx1=bw-200;}
    if by1<=by0+1000 {by0=200;by1=bh-200;}

    let max_open=puppy_ar_clamp(puppy_ar_max(bw,bh)/6,5000,12000);
    let min_cell=1600;
    let qcap=520;
    let qboxes=puppy_ar_alloc(qcap*32);
    let qhead=0;let qtail=1;
    store64(qboxes,bx0);store64(qboxes+8,by0);store64(qboxes+16,bx1);store64(qboxes+24,by1);

    let leaf_cap=600;
    let leaves=puppy_ar_alloc(leaf_cap*32);
    let lcnt=0;

    while qhead<qtail {
        let qp=qboxes+qhead*32;qhead=qhead+1;
        let x0=load64(qp);let y0=load64(qp+8);let x1=load64(qp+16);let y1=load64(qp+24);
        let can_split=(qtail+2<=qcap) && (lcnt+(qtail-qhead)+2<=leaf_cap);
        if can_split && puppy_ar_box_should_split(ctx,x0,y0,x1,y1,max_open,min_cell) {
            let w=x1-x0;let h=y1-y0;
            if w>=h && w>=1200 {
                let xm=(x0+x1)/2;
                let p0=qboxes+qtail*32;qtail=qtail+1;
                store64(p0,x0);store64(p0+8,y0);store64(p0+16,xm);store64(p0+24,y1);
                let p1=qboxes+qtail*32;qtail=qtail+1;
                store64(p1,xm);store64(p1+8,y0);store64(p1+16,x1);store64(p1+24,y1);
            }else if h>=1200 {
                let ym=(y0+y1)/2;
                let p0=qboxes+qtail*32;qtail=qtail+1;
                store64(p0,x0);store64(p0+8,y0);store64(p0+16,x1);store64(p0+24,ym);
                let p1=qboxes+qtail*32;qtail=qtail+1;
                store64(p1,x0);store64(p1+8,ym);store64(p1+16,x1);store64(p1+24,y1);
            }else {
                let lp=leaves+lcnt*32;lcnt=lcnt+1;
                store64(lp,x0);store64(lp+8,y0);store64(lp+16,x1);store64(lp+24,y1);
            }
        }else {
            let lp=leaves+lcnt*32;lcnt=lcnt+1;
            store64(lp,x0);store64(lp+8,y0);store64(lp+16,x1);store64(lp+24,y1);
        }
    }
    puppy_ar_free(qboxes,qcap*32);

    // Count pad terminal nodes needed for connection endpoints
    let pad_map=puppy_ar_alloc(puppy_ar_max(pc,1)*8);
    let i=0;while i<pc {store64(pad_map+i*8,-1);i=i+1;}
    let cc=load64(ctx+128);let conns=load64(ctx+120);
    let ci=0;let term_cnt=0;
    while ci<cc {
        let cp=conns+ci*80;
        let pa=load64(cp+8);let pb=load64(cp+16);
        if load64(pad_map+pa*8)<0 {store64(pad_map+pa*8,term_cnt);term_cnt=term_cnt+1;}
        if load64(pad_map+pb*8)<0 {store64(pad_map+pb*8,term_cnt);term_cnt=term_cnt+1;}
        ci=ci+1;
    }

    let ncap=lcnt+term_cnt+4;
    let nbuf=puppy_ar_alloc(ncap*80);
    let li=0;
    while li<lcnt {
        let lp=leaves+li*32;
        let x0=load64(lp);let y0=load64(lp+8);let x1=load64(lp+16);let y1=load64(lp+24);
        let cx=(x0+x1)/2;let cy=(y0+y1)/2;
        let az=3;let blocked=0;let hi=0;
        while hi<hc && !blocked {
            let dr=cg_at(holes,hi);
            let r=load64(dr+16)+bclr+150;
            let dx=cx-load64(dr);let dy=cy-load64(dr+8);
            if dx*dx+dy*dy<r*r {blocked=1;}
            hi=hi+1;
        }
        if blocked {az=0;}
        let md=puppy_ar_min(x1-x0,y1-y0);
        let cap_x100=(md*100)/750;if cap_x100<100 {cap_x100=100;}
        let np=nbuf+li*80;
        store64(np,x0);store64(np+8,y0);store64(np+16,x1);store64(np+24,y1);
        store64(np+32,cx);store64(np+40,cy);store64(np+48,az);
        store64(np+56,0);store64(np+64,"");store64(np+72,cap_x100);
        li=li+1;
    }
    puppy_ar_free(leaves,leaf_cap*32);

    // Append terminal nodes
    let pi=0;
    while pi<pc {
        let rel=load64(pad_map+pi*8);
        if rel>=0 {
            let nidx=lcnt+rel;store64(pad_map+pi*8,nidx);
            let wp=cg_at(pads,pi);
            let px=load64(wp);let py=load64(wp+8);
            let np=nbuf+nidx*80;
            store64(np,px-200);store64(np+8,py-200);store64(np+16,px+200);store64(np+24,py+200);
            store64(np+32,px);store64(np+40,py);store64(np+48,load64(wp+40));
            store64(np+56,1);store64(np+64,load64(wp+56));store64(np+72,200);
        }
        pi=pi+1;
    }

    let ncnt=lcnt+term_cnt;
    let ecap=ncnt*10+64;
    let ah=puppy_ar_alloc(ncap*8);
    i=0;while i<ncap {store64(ah+i*8,-1);i=i+1;}

    store64(ctx+136,pad_map);
    store64(ctx+144,nbuf);store64(ctx+152,ncnt);store64(ctx+160,ncap);
    store64(ctx+168,puppy_ar_alloc(ncap*8));
    store64(ctx+176,puppy_ar_alloc(ncap*8));
    store64(ctx+184,puppy_ar_alloc(ecap*80));
    store64(ctx+192,0);store64(ctx+200,ecap);
    store64(ctx+208,puppy_ar_alloc(ecap*8));
    store64(ctx+216,ah);
    store64(ctx+224,puppy_ar_alloc(ecap*16));
    store64(ctx+232,puppy_ar_alloc(ecap*16));
    store64(ctx+240,puppy_ar_alloc(ecap*16));
    store64(ctx+248,0);

    // Stage 2: Connect leaf pairs sharing a positive-length horizontal or vertical boundary
    let u=0;
    while u<lcnt {
        let nu=nbuf+u*80;
        let azu=load64(nu+48);
        if azu {
            let ux0=load64(nu);let uy0=load64(nu+8);let ux1=load64(nu+16);let uy1=load64(nu+24);
            let v=u+1;
            while v<lcnt {
                let nv=nbuf+v*80;
                let lm=azu&load64(nv+48);
                if lm {
                    let vx0=load64(nv);let vy0=load64(nv+8);let vx1=load64(nv+16);let vy1=load64(nv+24);
                    if ux1==vx0 || vx1==ux0 {
                        let ox=ux1;if vx1==ux0 {ox=ux0;}
                        let oy0=puppy_ar_max(uy0,vy0);let oy1=puppy_ar_min(uy1,vy1);
                        if oy1>oy0+200 {puppy_ar_add_edge(ctx,u,v,ox,oy0,ox,oy1,lm);}
                    }else if uy1==vy0 || vy1==uy0 {
                        let oy=uy1;if vy1==uy0 {oy=uy0;}
                        let ox0=puppy_ar_max(ux0,vx0);let ox1=puppy_ar_min(ux1,vx1);
                        if ox1>ox0+200 {puppy_ar_add_edge(ctx,u,v,ox0,oy,ox1,oy,lm);}
                    }
                }
                v=v+1;
            }
        }
        u=u+1;
    }

    // Connect each Pad Terminal Node to nearby leaf nodes (guaranteed >= 1 nearest)
    let ti=lcnt;
    while ti<ncnt {
        let nt=nbuf+ti*80;
        let tx=load64(nt+32);let ty=load64(nt+40);let tl=load64(nt+48);
        let best_leaf=-1;let best_d2=0;let attached=0;
        li=0;
        while li<lcnt {
            let nl=nbuf+li*80;
            if load64(nl+48)&tl {
                let lx0=load64(nl);let ly0=load64(nl+8);let lx1=load64(nl+16);let ly1=load64(nl+24);
                let dx=0;if tx<lx0 {dx=lx0-tx;}else if tx>lx1 {dx=tx-lx1;}
                let dy=0;if ty<ly0 {dy=ly0-ty;}else if ty>ly1 {dy=ty-ly1;}
                let d2=dx*dx+dy*dy;
                if best_leaf<0 || d2<best_d2 {best_leaf=li;best_d2=d2;}
                if dx<=1800 && dy<=1800 {
                    puppy_ar_add_edge(ctx,ti,li,tx,ty,tx,ty,load64(nl+48)&tl);
                    attached=1;
                }
            }
            li=li+1;
        }
        if !attached && best_leaf>=0 {
            let nl=nbuf+best_leaf*80;
            puppy_ar_add_edge(ctx,ti,best_leaf,tx,ty,tx,ty,load64(nl+48)&tl);
        }
        ti=ti+1;
    }
    return 1;
}

// --- Binary Min-Heap Helpers (16-byte slots: [f_cost, state]) ---
fn puppy_ar_heap_push(heap,cnt_ptr,f_val,state) {
    let i=load64(cnt_ptr);
    store64(cnt_ptr,i+1);
    while i>0 {
        let p=(i-1)/2;
        if load64(heap+p*16)<=f_val {
            store64(heap+i*16,f_val);store64(heap+i*16+8,state);
            return 1;
        }
        store64(heap+i*16,load64(heap+p*16));
        store64(heap+i*16+8,load64(heap+p*16+8));
        i=p;
    }
    store64(heap,f_val);store64(heap+8,state);
    return 1;
}

fn puppy_ar_heap_pop(heap,cnt_ptr,out_state_ptr) {
    let n=load64(cnt_ptr);
    if n<=0 {return 0;}
    store64(out_state_ptr,load64(heap+8));
    n=n-1;store64(cnt_ptr,n);
    if n>0 {
        let lf=load64(heap+n*16);let ls=load64(heap+n*16+8);
        let i=0;let half=n/2;
        while i<half {
            let c=i*2+1;let r=c+1;
            if r<n && load64(heap+r*16)<load64(heap+c*16) {c=r;}
            if lf<=load64(heap+c*16) {
                store64(heap+i*16,lf);store64(heap+i*16+8,ls);
                return 1;
            }
            store64(heap+i*16,load64(heap+c*16));
            store64(heap+i*16+8,load64(heap+c*16+8));
            i=c;
        }
        store64(heap+i*16,lf);store64(heap+i*16+8,ls);
    }
    return 1;
}

// --- Stage 3: Global Hypergraph Pathing + Negotiated Congestion + Selective Rip-Up ---
fn puppy_ar_hyper_route_one(ctx,ci,g_buf,ps_buf,pe_buf,cl_buf,heap_buf,heap_cap) {
    let conns=load64(ctx+120);let cp=conns+ci*80;
    let nid=load64(cp);let pa=load64(cp+8);let pb=load64(cp+16);
    let pad_map=load64(ctx+136);
    let sn=load64(pad_map+pa*8);let gn=load64(pad_map+pb*8);
    let pads=load64(ctx+40);
    let slm=load64(cg_at(pads,pa)+40);let glm=load64(cg_at(pads,pb)+40);

    let nodes=load64(ctx+144);let ncnt=load64(ctx+152);
    let nused=load64(ctx+168);let nhist=load64(ctx+176);
    let edges=load64(ctx+184);let eused=load64(ctx+208);
    let ah=load64(ctx+216);let ae=load64(ctx+224);let an=load64(ctx+232);let ax=load64(ctx+240);

    let gnode=nodes+gn*80;
    let gx=load64(gnode+32);let gy=load64(gnode+40);
    let S=ncnt*2;
    let INF=0x3fffffffffffffff;
    let i=0;
    while i<S {
        store64(g_buf+i*8,INF);store64(ps_buf+i*8,-1);store64(pe_buf+i*8,-1);
        store8(cl_buf+i,0);i=i+1;
    }
    let hcnt=m_take(8);store64(hcnt,0);
    let snode=nodes+sn*80;
    let sx=load64(snode+32);let sy=load64(snode+40);
    let h0=puppy_pcb_isqrt((gx-sx)*(gx-sx)+(gy-sy)*(gy-sy));
    let lay=0;
    while lay<2 {
        if slm&(1<<lay) {
            let st=sn*2+lay;
            store64(g_buf+st*8,0);
            puppy_ar_heap_push(heap_buf,hcnt,h0,st);
        }
        lay=lay+1;
    }

    let cur_ptr=m_take(8);let found=-1;
    while load64(hcnt)>0 {
        puppy_ar_heap_pop(heap_buf,hcnt,cur_ptr);
        let cur=load64(cur_ptr);
        if !load8(cl_buf+cur) {
            store8(cl_buf+cur,1);
            let cu=cur/2;let cl=cur%2;
            if cu==gn && (glm&(1<<cl)) {found=cur;store64(hcnt,0);}
            else {
                let cg=load64(g_buf+cur*8);
                let cnode=nodes+cu*80;
                // Via transition within node if node allows both layers
                if load64(cnode+48)==3 {
                    let vcost=6000+load64(nhist+cu*8)/2;
                    if cu==sn || cu==gn {vcost=0;}
                    let ns=cu*2+(1-cl);
                    if !load8(cl_buf+ns) && cg+vcost<load64(g_buf+ns*8) {
                        store64(g_buf+ns*8,cg+vcost);store64(ps_buf+ns*8,cur);store64(pe_buf+ns*8,-1);
                        let dx=gx-load64(cnode+32);let dy=gy-load64(cnode+40);
                        if load64(hcnt)<heap_cap {puppy_ar_heap_push(heap_buf,hcnt,cg+vcost+puppy_pcb_isqrt(dx*dx+dy*dy),ns);}
                    }
                }
                // Edge transitions
                let ai=load64(ah+cu*8);
                while ai>=0 {
                    let ei=load64(ae+ai*8);let nv=load64(an+ai*8);
                    let ep=edges+ei*80;let nnode=nodes+nv*80;
                    let req_m=(1<<cl);
                    if (load64(ep+48)&req_m) && (load64(nnode+48)&req_m) {
                        let is_tgt=load64(nnode+56);
                        if !is_tgt || nv==gn || m_eq(load64(nnode+64),nid) {
                            let step=load64(ep+56);
                            let ncap_x100=load64(nnode+72);
                            let ecap_x100=load64(ep+64);
                            let ndem=(load64(nused+nv*8)+1)*100;
                            let edem=(load64(eused+ei*8)+1)*100;
                            let pen=load64(nhist+nv*8)+load64(ep+72);
                            if ndem>ncap_x100 {pen=pen+(ndem-ncap_x100)*30;}
                            if edem>ecap_x100 {pen=pen+(edem-ecap_x100)*40;}
                            let ns=nv*2+cl;
                            let ng=cg+step+pen;
                            if !load8(cl_buf+ns) && ng<load64(g_buf+ns*8) {
                                store64(g_buf+ns*8,ng);store64(ps_buf+ns*8,cur);store64(pe_buf+ns*8,ei);
                                let dx=gx-load64(nnode+32);let dy=gy-load64(nnode+40);
                                if load64(hcnt)<heap_cap {puppy_ar_heap_push(heap_buf,hcnt,ng+puppy_pcb_isqrt(dx*dx+dy*dy),ns);}
                            }
                        }
                    }
                    ai=load64(ax+ai*8);
                }
            }
        }
    }

    if found<0 {return 0;}
    // Reconstruct path length
    let len=0;let st=found;
    while st>=0 {len=len+1;st=load64(ps_buf+st*8);}
    let pn=puppy_ar_alloc(len*8);let pl=puppy_ar_alloc(len*8);let pe=puppy_ar_alloc(len*8);
    let idx=len-1;st=found;
    while st>=0 {
        let cu=st/2;let cl=st%2;
        store64(pn+idx*8,cu);store64(pl+idx*8,cl);store64(pe+idx*8,load64(pe_buf+st*8));
        if idx>0 && cu>=0 {store64(nused+cu*8,load64(nused+cu*8)+1);}
        let ei=load64(pe_buf+st*8);
        if ei>=0 {store64(eused+ei*8,load64(eused+ei*8)+1);}
        st=load64(ps_buf+st*8);idx=idx-1;
    }
    store64(load64(ctx+256)+ci*8,pn);store64(load64(ctx+264)+ci*8,pl);
    store64(load64(ctx+272)+ci*8,pe);store64(load64(ctx+280)+ci*8,len);
    return 1;
}

fn puppy_ar_hyper_unuse(ctx,ci) {
    let gp_len=load64(ctx+280);let len=load64(gp_len+ci*8);
    if len<=0 {return 0;}
    let gp_n=load64(ctx+256);let gp_l=load64(ctx+264);let gp_e=load64(ctx+272);
    let pn=load64(gp_n+ci*8);let pl=load64(gp_l+ci*8);let pe=load64(gp_e+ci*8);
    let nused=load64(ctx+168);let eused=load64(ctx+208);
    let k=0;
    while k<len {
        let u=load64(pn+k*8);let ei=load64(pe+k*8);
        if k>0 && u>=0 && load64(nused+u*8)>0 {store64(nused+u*8,load64(nused+u*8)-1);}
        if ei>=0 && load64(eused+ei*8)>0 {store64(eused+ei*8,load64(eused+ei*8)-1);}
        k=k+1;
    }
    puppy_ar_free(pn,len*8);puppy_ar_free(pl,len*8);puppy_ar_free(pe,len*8);
    store64(gp_n+ci*8,0);store64(gp_l+ci*8,0);store64(gp_e+ci*8,0);store64(gp_len+ci*8,0);
    return 1;
}

fn puppy_ar_global_pathing(ctx) {
    let cc=load64(ctx+128);
    if cc<=0 {return 1;}
    store64(ctx+256,puppy_ar_alloc(cc*8));store64(ctx+264,puppy_ar_alloc(cc*8));
    store64(ctx+272,puppy_ar_alloc(cc*8));store64(ctx+280,puppy_ar_alloc(cc*8));
    store64(ctx+288,puppy_ar_alloc(cc*8));store64(ctx+296,puppy_ar_alloc(cc*8));
    store64(ctx+304,puppy_ar_alloc(cc*8));store64(ctx+312,puppy_ar_alloc(cc*8));
    store64(ctx+320,puppy_ar_alloc(cc*8));

    let ncnt=load64(ctx+152);let S=ncnt*2;let heap_cap=S*4+64;
    let g_buf=puppy_ar_alloc(S*8);let ps_buf=puppy_ar_alloc(S*8);
    let pe_buf=puppy_ar_alloc(S*8);let cl_buf=puppy_ar_alloc(S+8);
    let heap_buf=puppy_ar_alloc(heap_cap*16);

    let ci=0;
    while ci<cc {
        puppy_ar_hyper_route_one(ctx,ci,g_buf,ps_buf,pe_buf,cl_buf,heap_buf,heap_cap);
        ci=ci+1;
    }

    // Negotiated congestion + SelectiveRerip (up to 3 passes)
    let nodes=load64(ctx+144);let edges=load64(ctx+184);let ecnt=load64(ctx+192);
    let nused=load64(ctx+168);let nhist=load64(ctx+176);
    let eused=load64(ctx+208);
    let iter=0;
    while iter<3 {
        let overfull=0;
        let u=0;
        while u<ncnt {
            let dem=load64(nused+u*8)*100;
            if dem>load64(nodes+u*80+72) {
                store64(nhist+u*8,load64(nhist+u*8)+1200);
                overfull=overfull+1;
            }
            u=u+1;
        }
        let ei=0;
        while ei<ecnt {
            let ep=edges+ei*80;
            let dem=load64(eused+ei*8)*100;
            if dem>load64(ep+64) {
                store64(ep+72,load64(ep+72)+1400);
                overfull=overfull+1;
            }
            ei=ei+1;
        }
        if !overfull {iter=3;}
        else {
            let gp_n=load64(ctx+256);let gp_e=load64(ctx+272);let gp_len=load64(ctx+280);
            let rerip=puppy_ar_alloc(cc);
            ci=0;
            while ci<cc {
                let gl=load64(gp_len+ci*8);
                if gl<=0 {store8(rerip+ci,1);}
                else {
                    let pn=load64(gp_n+ci*8);let pe=load64(gp_e+ci*8);
                    let k=0;let hit=0;
                    while k<gl && !hit {
                        let nu=load64(pn+k*8);let e2=load64(pe+k*8);
                        if nu>=0 && load64(nused+nu*8)*100>load64(nodes+nu*80+72) {hit=1;}
                        if e2>=0 && load64(eused+e2*8)*100>load64(edges+e2*80+64) {hit=1;}
                        k=k+1;
                    }
                    if hit {store8(rerip+ci,1);}
                }
                ci=ci+1;
            }
            ci=0;while ci<cc {if load8(rerip+ci) {puppy_ar_hyper_unuse(ctx,ci);}ci=ci+1;}
            ci=0;while ci<cc {if load8(rerip+ci) {puppy_ar_hyper_route_one(ctx,ci,g_buf,ps_buf,pe_buf,cl_buf,heap_buf,heap_cap);}ci=ci+1;}
            puppy_ar_free(rerip,cc);
            iter=iter+1;
        }
    }

    puppy_ar_free(g_buf,S*8);puppy_ar_free(ps_buf,S*8);
    puppy_ar_free(pe_buf,S*8);puppy_ar_free(cl_buf,S+8);
    puppy_ar_free(heap_buf,heap_cap*16);
    return 1;
}

// --- Stage 4: Uniform Port Distribution & Topological Unraveling ---
fn puppy_ar_unravel_and_build_waypoints(ctx) {
    let cc=load64(ctx+128);if cc<=0 {return 1;}
    let ecnt=load64(ctx+192);
    let nodes=load64(ctx+144);let edges=load64(ctx+184);
    let gp_n=load64(ctx+256);let gp_l=load64(ctx+264);
    let gp_e=load64(ctx+272);let gp_len=load64(ctx+280);

    // Build parallel coordinate arrays matching each global path step
    let px_arr=puppy_ar_alloc(cc*8);let py_arr=puppy_ar_alloc(cc*8);
    let ci=0;
    while ci<cc {
        let gl=load64(gp_len+ci*8);
        if gl>0 {
            let pxs=puppy_ar_alloc(gl*8);let pys=puppy_ar_alloc(gl*8);
            let pn=load64(gp_n+ci*8);
            let k=0;
            while k<gl {
                let np=nodes+load64(pn+k*8)*80;
                store64(pxs+k*8,load64(np+32));store64(pys+k*8,load64(np+40));
                k=k+1;
            }
            store64(px_arr+ci*8,pxs);store64(py_arr+ci*8,pys);
        }
        ci=ci+1;
    }

    // Group crossings by (edge_idx, layer)
    let cross_slots=ecnt*2;
    let c_cnt=puppy_ar_alloc(cross_slots*8+8);
    let total_cross=0;
    ci=0;
    while ci<cc {
        let gl=load64(gp_len+ci*8);
        let pe=load64(gp_e+ci*8);let pl=load64(gp_l+ci*8);
        let k=1;
        while k<gl {
            let ei=load64(pe+k*8);
            if ei>=0 {
                let slot=ei*2+load64(pl+k*8);
                store64(c_cnt+slot*8,load64(c_cnt+slot*8)+1);
                total_cross=total_cross+1;
            }
            k=k+1;
        }
        ci=ci+1;
    }

    if total_cross>0 {
        let off=puppy_ar_alloc(cross_slots*8+8);let cur=0;
        let sl=0;
        while sl<cross_slots {store64(off+sl*8,cur);cur=cur+load64(c_cnt+sl*8);store64(c_cnt+sl*8,0);sl=sl+1;}
        let cross_items=puppy_ar_alloc(total_cross*24); // [ci, k, proj_key]
        ci=0;
        while ci<cc {
            let gl=load64(gp_len+ci*8);
            let pe=load64(gp_e+ci*8);let pl=load64(gp_l+ci*8);let pn=load64(gp_n+ci*8);
            let k=1;
            while k<gl {
                let ei=load64(pe+k*8);
                if ei>=0 {
                    let ep=edges+ei*80;
                    let ex0=load64(ep+16);let ey0=load64(ep+24);let ex1=load64(ep+32);let ey1=load64(ep+40);
                    let nu=nodes+load64(pn+(k-1)*8)*80;let nv=nodes+load64(pn+k*8)*80;
                    let mx=(load64(nu+32)+load64(nv+32))/2;let my=(load64(nu+40)+load64(nv+40))/2;
                    let key=mx;if cg_abs(ey1-ey0)>cg_abs(ex1-ex0) {key=my;}
                    let slot=ei*2+load64(pl+k*8);
                    let pos=load64(off+slot*8)+load64(c_cnt+slot*8);
                    store64(c_cnt+slot*8,load64(c_cnt+slot*8)+1);
                    let it=cross_items+pos*24;
                    store64(it,ci);store64(it+8,k);store64(it+16,key);
                }
                k=k+1;
            }
            ci=ci+1;
        }

        // Sort + Unravel adjacent crossings along each edge and distribute uniformly
        sl=0;
        while sl<cross_slots {
            let n=load64(c_cnt+sl*8);
            let ei=sl/2;let ep=edges+ei*80;
            let ex0=load64(ep+16);let ey0=load64(ep+24);let ex1=load64(ep+32);let ey1=load64(ep+40);
            if n>0 && !(ex0==ex1 && ey0==ey1) {
                let base=load64(off+sl*8);
                // Insertion sort by tangent key
                let a=1;
                while a<n {
                    let tc=load64(cross_items+(base+a)*24);
                    let tk=load64(cross_items+(base+a)*24+8);
                    let tkey=load64(cross_items+(base+a)*24+16);
                    let b=a-1;
                    while b>=0 && load64(cross_items+(base+b)*24+16)>tkey {
                        m_copy(cross_items+(base+b+1)*24,cross_items+(base+b)*24,24);
                        b=b-1;
                    }
                    let dp=cross_items+(base+b+1)*24;
                    store64(dp,tc);store64(dp+8,tk);store64(dp+16,tkey);
                    a=a+1;
                }

                // Assign uniform port points along shrunk boundary span
                let dx=ex1-ex0;let dy=ey1-ey0;
                let pad_e=puppy_ar_min(puppy_ar_max(cg_abs(dx),cg_abs(dy))/6,350);
                if dx>0 {ex0=ex0+pad_e;ex1=ex1-pad_e;}else if dx<0 {ex0=ex0-pad_e;ex1=ex1+pad_e;}
                if dy>0 {ey0=ey0+pad_e;ey1=ey1-pad_e;}else if dy<0 {ey0=ey0-pad_e;ey1=ey1+pad_e;}

                let assign_ports=1;let pass=0;
                while pass<2 {
                    let r=0;
                    while r<n {
                        let it=cross_items+(base+r)*24;
                        let ci2=load64(it);let k2=load64(it+8);
                        let ux=ex0+((ex1-ex0)*(r+1))/(n+1);
                        let uy=ey0+((ey1-ey0)*(r+1))/(n+1);
                        store64(load64(px_arr+ci2*8)+k2*8,ux);
                        store64(load64(py_arr+ci2*8)+k2*8,uy);
                        r=r+1;
                    }
                    // Adjacent topological swap check to untangle crossing segments
                    let r2=0;
                    while r2+1<n {
                        let ia=cross_items+(base+r2)*24;let ib=cross_items+(base+r2+1)*24;
                        let ca=load64(ia);let ka=load64(ia+8);
                        let cb=load64(ib);let kb=load64(ib+8);
                        let gla=load64(gp_len+ca*8);let glb=load64(gp_len+cb*8);
                        let xa0=load64(load64(px_arr+ca*8)+(ka-1)*8);let ya0=load64(load64(py_arr+ca*8)+(ka-1)*8);
                        let xa1=load64(load64(px_arr+ca*8)+ka*8);let ya1=load64(load64(py_arr+ca*8)+ka*8);
                        let xb0=load64(load64(px_arr+cb*8)+(kb-1)*8);let yb0=load64(load64(py_arr+cb*8)+(kb-1)*8);
                        let xb1=load64(load64(px_arr+cb*8)+kb*8);let yb1=load64(load64(py_arr+cb*8)+kb*8);
                        let xings=puppy_pcb_segs_intersect(xa0,ya0,xa1,ya1,xb0,yb0,xb1,yb1);
                        if ka+1<gla && kb+1<glb {
                            let xa2=load64(load64(px_arr+ca*8)+(ka+1)*8);let ya2=load64(load64(py_arr+ca*8)+(ka+1)*8);
                            let xb2=load64(load64(px_arr+cb*8)+(kb+1)*8);let yb2=load64(load64(py_arr+cb*8)+(kb+1)*8);
                            if puppy_pcb_segs_intersect(xa1,ya1,xa2,ya2,xb1,yb1,xb2,yb2) {xings=xings+1;}
                        }
                        if xings>0 {
                            let sw1=puppy_pcb_segs_intersect(xa0,ya0,xb1,yb1,xb0,yb0,xa1,ya1);
                            if ka+1<gla && kb+1<glb {
                                let xa2=load64(load64(px_arr+ca*8)+(ka+1)*8);let ya2=load64(load64(py_arr+ca*8)+(ka+1)*8);
                                let xb2=load64(load64(px_arr+cb*8)+(kb+1)*8);let yb2=load64(load64(py_arr+cb*8)+(kb+1)*8);
                                if puppy_pcb_segs_intersect(xb1,yb1,xa2,ya2,xa1,ya1,xb2,yb2) {sw1=sw1+1;}
                            }
                            if sw1<xings {
                                let t0=load64(ia);let t1=load64(ia+8);let t2=load64(ia+16);
                                store64(ia,load64(ib));store64(ia+8,load64(ib+8));store64(ia+16,load64(ib+16));
                                store64(ib,t0);store64(ib+8,t1);store64(ib+16,t2);
                            }
                        }
                        r2=r2+1;
                    }
                    pass=pass+1;
                }
            }
            sl=sl+1;
        }
        puppy_ar_free(cross_items,total_cross*24);puppy_ar_free(off,cross_slots*8+8);
    }
    puppy_ar_free(c_cnt,cross_slots*8+8);

    // Emit final simplified waypoint polylines per connection (anchor exact pad_a and pad_b centers)
    let conns=load64(ctx+120);let pads=load64(ctx+40);
    let wx=load64(ctx+288);let wy=load64(ctx+296);let wl=load64(ctx+304);let wc=load64(ctx+312);
    ci=0;
    while ci<cc {
        let cp=conns+ci*80;
        let wp_a=cg_at(pads,load64(cp+8));let wp_b=cg_at(pads,load64(cp+16));
        let ax=load64(wp_a);let ay=load64(wp_a+8);
        let bx=load64(wp_b);let by=load64(wp_b+8);
        let gl=load64(gp_len+ci*8);
        if gl>=2 {
            let pxs=load64(px_arr+ci*8);let pys=load64(py_arr+ci*8);
            let pl=load64(gp_l+ci*8);
            let ox=puppy_ar_alloc((gl+2)*8);let oy=puppy_ar_alloc((gl+2)*8);let ol=puppy_ar_alloc((gl+2)*8);
            let on=0;
            let k=0;
            while k<gl {
                let xk=load64(pxs+k*8);let yk=load64(pys+k*8);let lk=load64(pl+k*8);
                if k==0 {xk=ax;yk=ay;}
                else if k==gl-1 {xk=bx;yk=by;}
                if !on || load64(ol+(on-1)*8)!=lk || load64(ox+(on-1)*8)!=xk || load64(oy+(on-1)*8)!=yk {
                    store64(ox+on*8,xk);store64(oy+on*8,yk);store64(ol+on*8,lk);on=on+1;
                }
                k=k+1;
            }
            store64(wx+ci*8,ox);store64(wy+ci*8,oy);store64(wl+ci*8,ol);store64(wc+ci*8,on);
            puppy_ar_free(pxs,gl*8);puppy_ar_free(pys,gl*8);
        }else {
            if gl==1 {
                puppy_ar_free(load64(px_arr+ci*8),8);puppy_ar_free(load64(py_arr+ci*8),8);
            }
            let ox=puppy_ar_alloc(16);let oy=puppy_ar_alloc(16);let ol=puppy_ar_alloc(16);
            let la=0;if !(load64(wp_a+40)&1) {la=1;}
            let lb=la;if !(load64(wp_b+40)&(1<<lb)) {lb=1-la;}
            store64(ox,ax);store64(oy,ay);store64(ol,la);
            store64(ox+8,bx);store64(oy+8,by);store64(ol+8,lb);
            store64(wx+ci*8,ox);store64(wy+ci*8,oy);store64(wl+ci*8,ol);store64(wc+ci*8,2);
        }
        ci=ci+1;
    }
    puppy_ar_free(px_arr,cc*8);puppy_ar_free(py_arr,cc*8);
    return 1;
}

// --- Stage 5: Guided Corridor Follow + High-Density 2-Layer 8-Dir A* Solver ---
fn puppy_ar_guided_route(ctx,ci) {
    let wn=load64(load64(ctx+312)+ci*8);
    if wn<2 {return 0;}
    let wx=load64(load64(ctx+288)+ci*8);let wy=load64(load64(ctx+296)+ci*8);
    let wl=load64(load64(ctx+304)+ci*8);
    let cp=load64(ctx+120)+ci*80;
    let nid=load64(cp);let nid_i=load64(cp+72);
    let trk_w=load64(cp+24);let via_d=load64(cp+32);let via_dr=load64(cp+40);let my_clr=load64(cp+48);
    let pflat=load64(ctx+352);
    let slm=load64(pflat+load64(cp+8)*64+32);
    let glm=load64(pflat+load64(cp+16)*64+32);

    let saved_sc=load64(ctx+80);let saved_vc=load64(ctx+104);
    let tmp=m_take(64);
    let cur_x=load64(wx);let cur_y=load64(wy);let cur_l=load64(wl);
    if !(slm&(1<<cur_l)) {cur_l=1-cur_l;}

    let i=1;
    while i<wn {
        let tx=load64(wx+i*8);let ty=load64(wy+i*8);let tl=load64(wl+i*8);
        let lm=1<<cur_l;
        if tl==cur_l {
            // Greedy skip forward on same layer
            let best_j=i;
            let j=puppy_ar_min(wn-1,i+3);
            while j>i {
                if load64(wl+j*8)==cur_l {
                    let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,cur_x,cur_y,load64(wx+j*8),load64(wy+j*8),0,tmp);
                    if nseg>0 {best_j=j;j=i;}
                }
                j=j-1;
            }
            tx=load64(wx+best_j*8);ty=load64(wy+best_j*8);
            let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,cur_x,cur_y,tx,ty,0,tmp);
            if !nseg {
                store64(ctx+80,saved_sc);store64(ctx+104,saved_vc);
                return 0;
            }
            let s=0;
            while s<nseg {
                puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),trk_w,lm,nid,nid_i,my_clr,ci);
                s=s+1;
            }
            cur_x=tx;cur_y=ty;i=best_j+1;
        }else {
            // Layer transition via needed around (tx, ty)
            let is_end_tht=(i==wn-1 && glm==3);
            if is_end_tht {
                let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,cur_x,cur_y,tx,ty,0,tmp);
                if !nseg {
                    store64(ctx+80,saved_sc);store64(ctx+104,saved_vc);
                    return 0;
                }
                let s=0;
                while s<nseg {
                    puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),trk_w,lm,nid,nid_i,my_clr,ci);
                    s=s+1;
                }
                cur_x=tx;cur_y=ty;cur_l=tl;i=i+1;
            }else {
                let placed=0;let step=0;
                while step<=900 && !placed {
                    let dir=0;let ndirs=1;if step {ndirs=8;}
                    while dir<ndirs && !placed {
                        let ox=0;let oy=0;
                        if step {
                            if dir==0 {ox=step;}else if dir==1 {ox=-step;}
                            else if dir==2 {oy=step;}else if dir==3 {oy=-step;}
                            else if dir==4 {ox=step;oy=step;}else if dir==5 {ox=-step;oy=step;}
                            else if dir==6 {ox=step;oy=-step;}else {ox=-step;oy=-step;}
                        }
                        let vx=tx+ox;let vy=ty+oy;
                        if puppy_ar_via_clear(ctx,nid_i,my_clr,vx,vy,via_d,1) {
                            let nseg=1;
                            if vx!=cur_x || vy!=cur_y {
                                nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,cur_x,cur_y,vx,vy,0,tmp);
                            }else {nseg=-1;}
                            if nseg!=0 {
                                if nseg>0 {
                                    let s=0;
                                    while s<nseg {
                                        puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),trk_w,lm,nid,nid_i,my_clr,ci);
                                        s=s+1;
                                    }
                                }
                                puppy_ar_push_via(ctx,vx,vy,via_d,via_dr,nid,nid_i,my_clr,ci);
                                cur_x=vx;cur_y=vy;cur_l=tl;placed=1;
                            }
                        }
                        dir=dir+1;
                    }
                    step=step+450;
                }
                if !placed {
                    store64(ctx+80,saved_sc);store64(ctx+104,saved_vc);
                    return 0;
                }
                i=i+1;
            }
        }
    }
    return 1;
}

// High-Density 2-Layer 8-Direction (0/45/90 deg) A* Router connecting pad_a's component -> pad_b's component
fn puppy_ar_astar_route(ctx,ci,step_um,pad_box_um,full_board) {
    let bw=load64(ctx+16);let bh=load64(ctx+24);let bclr=load64(ctx+32);
    let board=load64(ctx+8);
    let cp=load64(ctx+120)+ci*80;
    let nid=load64(cp);let nid_i=load64(cp+72);
    let pa=load64(cp+8);let pb=load64(cp+16);
    let trk_w=load64(cp+24);let via_d=load64(cp+32);let via_dr=load64(cp+40);let my_clr=load64(cp+48);
    let pflat=load64(ctx+352);let pc=load64(ctx+48);
    let fpa=pflat+pa*64;let fpb=pflat+pb*64;
    let ax=load64(fpa);let ay=load64(fpa+8);let slm=load64(fpa+32);
    let bx=load64(fpb);let by=load64(fpb+8);let glm=load64(fpb+32);

    // Build same-net connected components so Steiner same_pts ONLY targets the goal component (never start component)
    let sbuf=load64(ctx+72);let sc=load64(ctx+80);
    let vbuf=load64(ctx+96);let vc=load64(ctx+104);
    let nv_max=0;let ns_net=0;
    let pi=0;
    while pi<pc {if load64(pflat+pi*64+40)==nid_i {nv_max=nv_max+1;}pi=pi+1;}
    let si=0;
    while si<sc {
        let sg=sbuf+si*80;
        if load64(sg+64)==nid_i && load64(sg+56)!=ci {nv_max=nv_max+2;ns_net=ns_net+1;}
        si=si+1;
    }
    let vi=0;
    while vi<vc {
        let vp=vbuf+vi*72;
        if load64(vp+56)==nid_i && load64(vp+48)!=ci {nv_max=nv_max+1;}
        vi=vi+1;
    }
    if nv_max<2 {nv_max=2;}

    let uf_p=puppy_ar_alloc(nv_max*8);
    let vx_a=puppy_ar_alloc(nv_max*8);let vy_a=puppy_ar_alloc(nv_max*8);
    let vl_a=puppy_ar_alloc(nv_max*8);
    let seg_si=puppy_ar_alloc(puppy_ar_max(ns_net,1)*8);
    let seg_v0=puppy_ar_alloc(puppy_ar_max(ns_net,1)*8);
    let nv=0;let v_a=-1;let v_b=-1;
    let k=0;while k<nv_max {store64(uf_p+k*8,k);k=k+1;}

    pi=0;
    while pi<pc {
        let fp=pflat+pi*64;
        if load64(fp+40)==nid_i {
            if pi==pa {v_a=nv;}
            if pi==pb {v_b=nv;}
            store64(vx_a+nv*8,load64(fp));store64(vy_a+nv*8,load64(fp+8));
            store64(vl_a+nv*8,load64(fp+32));nv=nv+1;
        }
        pi=pi+1;
    }
    let sc_net=0;
    si=0;
    while si<sc {
        let sg=sbuf+si*80;
        if load64(sg+64)==nid_i && load64(sg+56)!=ci {
            let i0=nv;let i1=nv+1;
            store64(vx_a+i0*8,load64(sg));store64(vy_a+i0*8,load64(sg+8));store64(vl_a+i0*8,load64(sg+40));
            store64(vx_a+i1*8,load64(sg+16));store64(vy_a+i1*8,load64(sg+24));store64(vl_a+i1*8,load64(sg+40));
            puppy_pcb_union(uf_p,i0,i1);
            store64(seg_si+sc_net*8,si);store64(seg_v0+sc_net*8,i0);sc_net=sc_net+1;
            nv=nv+2;
        }
        si=si+1;
    }
    vi=0;
    while vi<vc {
        let vp=vbuf+vi*72;
        if load64(vp+56)==nid_i && load64(vp+48)!=ci {
            store64(vx_a+nv*8,load64(vp));store64(vy_a+nv*8,load64(vp+8));store64(vl_a+nv*8,3);
            nv=nv+1;
        }
        vi=vi+1;
    }

    let ia=0;
    while ia<nv {
        let x0=load64(vx_a+ia*8);let y0=load64(vy_a+ia*8);let l0=load64(vl_a+ia*8);
        let ib=ia+1;
        while ib<nv {
            if load64(vl_a+ib*8)&l0 {
                let dx=x0-load64(vx_a+ib*8);let dy=y0-load64(vy_a+ib*8);
                if dx*dx+dy*dy<=250000 {puppy_pcb_union(uf_p,ia,ib);}
            }
            ib=ib+1;
        }
        let ks=0;
        while ks<sc_net {
            let sg=sbuf+load64(seg_si+ks*8)*80;
            if load64(sg+40)&l0 {
                let tol=load64(sg+32)/2+250;
                if puppy_pcb_seg_pt_dist2(x0,y0,load64(sg),load64(sg+8),load64(sg+16),load64(sg+24))<=tol*tol {
                    puppy_pcb_union(uf_p,ia,load64(seg_v0+ks*8));
                }
            }
            ks=ks+1;
        }
        ia=ia+1;
    }
    let zn=pc_first(j_get(board,"zones"));
    while zn {
        if m_eq(j_string(zn,"net_id"),nid) {
            let zl=1;if m_eq(j_string(zn,"layer"),"B.Cu") {zl=2;}
            let anchor=-1;ia=0;
            while ia<nv {
                if (load64(vl_a+ia*8)&zl) && puppy_pcb_pt_in_zone(zn,load64(vx_a+ia*8),load64(vy_a+ia*8)) {
                    if anchor<0 {anchor=ia;}else {puppy_pcb_union(uf_p,anchor,ia);}
                }
                ia=ia+1;
            }
        }
        zn=load64(zn+24);
    }

    let root_a=-1;let root_b=-1;
    if v_a>=0 {root_a=puppy_pcb_find_root(uf_p,v_a);}
    if v_b>=0 {root_b=puppy_pcb_find_root(uf_p,v_b);}
    if root_a>=0 && root_a==root_b {
        puppy_ar_free(uf_p,nv_max*8);puppy_ar_free(vx_a,nv_max*8);
        puppy_ar_free(vy_a,nv_max*8);puppy_ar_free(vl_a,nv_max*8);
        puppy_ar_free(seg_si,puppy_ar_max(ns_net,1)*8);puppy_ar_free(seg_v0,puppy_ar_max(ns_net,1)*8);
        return 1;
    }

    // Route from the smaller component into the larger existing connected tree
    let cnt_a=0;let cnt_b=0;ia=0;
    while ia<nv {
        let rt=puppy_pcb_find_root(uf_p,ia);
        if rt==root_a {cnt_a=cnt_a+1;}else if rt==root_b {cnt_b=cnt_b+1;}
        ia=ia+1;
    }
    if cnt_a>cnt_b {
        let t=ax;ax=bx;bx=t;
        t=ay;ay=by;by=t;
        t=slm;slm=glm;glm=t;
        t=root_a;root_a=root_b;root_b=t;
    }

    let same_pts=puppy_ar_alloc(128*24); // [x, y, lmask] strictly from root_b
    let same_cnt=0;
    ia=0;
    while ia<nv && same_cnt<128 {
        if puppy_pcb_find_root(uf_p,ia)==root_b {
            let sx=load64(vx_a+ia*8);let sy=load64(vy_a+ia*8);let sl=load64(vl_a+ia*8);
            if sx!=bx || sy!=by {
                let sp=same_pts+same_cnt*24;same_cnt=same_cnt+1;
                store64(sp,sx);store64(sp+8,sy);store64(sp+16,sl);
            }
        }
        ia=ia+1;
    }
    puppy_ar_free(uf_p,nv_max*8);puppy_ar_free(vx_a,nv_max*8);
    puppy_ar_free(vy_a,nv_max*8);puppy_ar_free(vl_a,nv_max*8);
    puppy_ar_free(seg_si,puppy_ar_max(ns_net,1)*8);puppy_ar_free(seg_v0,puppy_ar_max(ns_net,1)*8);

    // Quick direct / single-elbow check to (bx, by) or nearest Steiner target in goal component
    let common_lm=slm&glm;let tmp=m_take(64);
    let lay=0;
    while lay<2 {
        if common_lm&(1<<lay) {
            let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<lay,trk_w,ax,ay,bx,by,0,tmp);
            if nseg>0 {
                let s=0;
                while s<nseg {
                    puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),trk_w,1<<lay,nid,nid_i,my_clr,ci);
                    s=s+1;
                }
                puppy_ar_free(same_pts,128*24);
                return 1;
            }
        }
        lay=lay+1;
    }
    if same_cnt>0 {
        let best_i=-1;let best_lay=0;let best_d2=0;
        let si2=0;
        while si2<same_cnt {
            let sp=same_pts+si2*24;
            let clm=slm&load64(sp+16);
            if clm {
                let dx=load64(sp)-ax;let dy=load64(sp+8)-ay;
                let d2=dx*dx+dy*dy;
                if best_i<0 || d2<best_d2 {
                    best_i=si2;best_d2=d2;
                    best_lay=1;if !(clm&1) {best_lay=2;}
                }
            }
            si2=si2+1;
        }
        if best_i>=0 {
            let sp=same_pts+best_i*24;
            let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,best_lay,trk_w,ax,ay,load64(sp),load64(sp+8),0,tmp);
            if nseg>0 {
                let s=0;
                while s<nseg {
                    puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),trk_w,best_lay,nid,nid_i,my_clr,ci);
                    s=s+1;
                }
                puppy_ar_free(same_pts,128*24);
                return 1;
            }
        }
    }

    let wn=load64(load64(ctx+312)+ci*8);
    let wx=load64(load64(ctx+288)+ci*8);let wy=load64(load64(ctx+296)+ci*8);

    let margin=bclr+trk_w/2+100;
    let gx0=puppy_ar_min(ax,bx);let gx1=puppy_ar_max(ax,bx);
    let gy0=puppy_ar_min(ay,by);let gy1=puppy_ar_max(ay,by);
    let wi=0;
    while wi<wn {
        let px=load64(wx+wi*8);let py=load64(wy+wi*8);
        if px<gx0 {gx0=px;}if px>gx1 {gx1=px;}
        if py<gy0 {gy0=py;}if py>gy1 {gy1=py;}
        wi=wi+1;
    }
    gx0=gx0-pad_box_um;gy0=gy0-pad_box_um;gx1=gx1+pad_box_um;gy1=gy1+pad_box_um;
    if full_board {gx0=margin;gy0=margin;gx1=bw-margin;gy1=bh-margin;}
    if gx0<margin {gx0=margin;}if gy0<margin {gy0=margin;}
    if gx1>bw-margin {gx1=bw-margin;}if gy1>bh-margin {gy1=bh-margin;}
    if gx1<=gx0+step_um || gy1<=gy0+step_um {puppy_ar_free(same_pts,128*24);return 0;}

    let nx=(gx1-gx0)/step_um+1;let ny=(gy1-gy0)/step_um+1;
    while nx*ny>3800 && step_um<1400 {
        step_um=step_um+150;
        nx=(gx1-gx0)/step_um+1;ny=(gy1-gy0)/step_um+1;
    }
    if nx<2 || ny<2 {puppy_ar_free(same_pts,128*24);return 0;}
    let G=nx*ny;

    // Filter same_pts in-place to goal-component points near grid box
    let keep_sc=0;let si3=0;
    while si3<same_cnt {
        let sp=same_pts+si3*24;
        let sx=load64(sp);let sy=load64(sp+8);
        if sx>=gx0-2000 && sx<=gx1+2000 && sy>=gy0-2000 && sy<=gy1+2000 {
            if keep_sc!=si3 {m_copy(same_pts+keep_sc*24,sp,24);}
            keep_sc=keep_sc+1;
        }
        si3=si3+1;
    }
    same_cnt=keep_sc;

    // Rasterize obstacle clearances onto flags (bit 0=F.Cu clear, 1=B.Cu clear, 2=via clear, 3=near corridor)
    // and collect local obstacle index lists overlapping the grid box
    let flags=puppy_ar_alloc(G);
    let htw=trk_w/2;let vr=via_d/2;
    let trk_margin=bclr+htw+25;let via_margin=bclr+vr+25;
    let cy=0;
    while cy<ny {
        let y=gy0+cy*step_um;
        let cx=0;
        while cx<nx {
            let x=gx0+cx*step_um;
            let fl=7;
            if x<trk_margin || x>bw-trk_margin || y<trk_margin || y>bh-trk_margin {fl=0;}
            else if x<via_margin || x>bw-via_margin || y<via_margin || y>bh-via_margin {fl=3;}
            store8(flags+cy*nx+cx,fl);
            cx=cx+1;
        }
        cy=cy+1;
    }

    // Stamp holes onto flags
    let hflat=load64(ctx+360);let hc=load64(ctx+64);let hi=0;
    while hi<hc {
        let hp=hflat+hi*24;
        let hx=load64(hp);let hy=load64(hp+8);let hr=load64(hp+16);
        let md_trk=hr+htw+bclr+100;let md_via=hr+vr+bclr+100;
        let md_m=puppy_ar_max(md_trk,md_via);
        let ix0=puppy_ar_clamp((hx-md_m-gx0)/step_um,0,nx-1);
        let ix1=puppy_ar_clamp((hx+md_m-gx0)/step_um+1,0,nx-1);
        let iy0=puppy_ar_clamp((hy-md_m-gy0)/step_um,0,ny-1);
        let iy1=puppy_ar_clamp((hy+md_m-gy0)/step_um+1,0,ny-1);
        let md_t2=md_trk*md_trk;let md_v2=md_via*md_via;
        let iy=iy0;
        while iy<=iy1 {
            let dy=(gy0+iy*step_um)-hy;let dy2=dy*dy;
            let ix=ix0;
            while ix<=ix1 {
                let dx=(gx0+ix*step_um)-hx;let d2=dx*dx+dy2;
                let cell=iy*nx+ix;let fl=load8(flags+cell);
                if d2<md_t2 {fl=fl&(15-3);}
                if d2<md_v2 {fl=fl&(15-4);}
                store8(flags+cell,fl);
                ix=ix+1;
            }
            iy=iy+1;
        }
        hi=hi+1;
    }

    let lpad=step_um+1500;
    let ex0=gx0-lpad;let ex1=gx1+lpad;let ey0=gy0-lpad;let ey1=gy1+lpad;

    // Stamp pads onto flags + populate loc_pads
    let loc_pads=puppy_ar_alloc(puppy_ar_max(pc,1)*8);let loc_pc=0;
    pi=0;
    while pi<pc {
        let fp=pflat+pi*64;
        let pn=load64(fp+40);
        let wpx=load64(fp);let wpy=load64(fp+8);
        let hw=load64(fp+16);let hh=load64(fp+24);
        let plm=load64(fp+32);
        if pn!=nid_i {
            let req=my_clr;let oc=load64(fp+48);if oc>req {req=oc;}
            let md_rect=htw+req+25;
            let md_ctr=htw+load64(fp+56)+req-50;if md_ctr<100 {md_ctr=100;}
            let md_via=vr+req+40;
            let md_m=puppy_ar_max(md_rect,md_via);
            if wpx+hw+md_m>=ex0 && wpx-hw-md_m<=ex1 && wpy+hh+md_m>=ey0 && wpy-hh-md_m<=ey1 {
                store64(loc_pads+loc_pc*8,pi);loc_pc=loc_pc+1;
                let ix0=puppy_ar_clamp((wpx-hw-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((wpx+hw+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((wpy-hh-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((wpy+hh+md_m-gy0)/step_um+1,0,ny-1);
                let mr2=md_rect*md_rect;let mc2=md_ctr*md_ctr;let mv2=md_via*md_via;
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;
                    let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;
                        let cell=iy*nx+ix;let fl=load8(flags+cell);
                        if fl {
                            let d2r=puppy_ar_pt_rect_dist2(wpx,wpy,hw,hh,x,y);
                            if d2r<mr2 || (x-wpx)*(x-wpx)+(y-wpy)*(y-wpy)<mc2 {
                                if plm&1 {fl=fl&(15-1);}
                                if plm&2 {fl=fl&(15-2);}
                            }
                            if d2r<mv2 {fl=fl&(15-4);}
                            store8(flags+cell,fl);
                        }
                        ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
        }else if plm!=3 {
            let md_own=vr+120;
            if wpx+hw+md_own>=gx0 && wpx-hw-md_own<=gx1 && wpy+hh+md_own>=gy0 && wpy-hh-md_own<=gy1 {
                let ix0=puppy_ar_clamp((wpx-hw-md_own-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((wpx+hw+md_own-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((wpy-hh-md_own-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((wpy+hh+md_own-gy0)/step_um+1,0,ny-1);
                let mo2=md_own*md_own;
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;
                    let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;
                        let cell=iy*nx+ix;let fl=load8(flags+cell);
                        if (fl&4) && puppy_ar_pt_rect_dist2(wpx,wpy,hw,hh,x,y)<mo2 {
                            store8(flags+cell,fl&(15-4));
                        }
                        ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
        }
        pi=pi+1;
    }

    // Stamp foreign segs onto flags + populate loc_segs
    let loc_segs=puppy_ar_alloc(puppy_ar_max(sc,1)*8);let loc_sc=0;
    si=0;
    while si<sc {
        let sg=sbuf+si*80;
        if load64(sg+64)!=nid_i {
            let sax=load64(sg);let say=load64(sg+8);
            let sbx=load64(sg+16);let sby=load64(sg+24);
            let sw=load64(sg+32);let sl=load64(sg+40);
            let req=my_clr;let oc=load64(sg+72);if oc>req {req=oc;}
            let md_trk=(trk_w+sw)/2+req+25;let md_via=vr+sw/2+req+25;
            let md_m=puppy_ar_max(md_trk,md_via);
            let smnx=sax;if sbx<smnx {smnx=sbx;}let smxx=sax;if sbx>smxx {smxx=sbx;}
            let smny=say;if sby<smny {smny=sby;}let smxy=say;if sby>smxy {smxy=sby;}
            if smxx+md_m>=ex0 && smnx-md_m<=ex1 && smxy+md_m>=ey0 && smny-md_m<=ey1 {
                store64(loc_segs+loc_sc*8,si);loc_sc=loc_sc+1;
                let ix0=puppy_ar_clamp((smnx-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((smxx+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((smny-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((smxy+md_m-gy0)/step_um+1,0,ny-1);
                let mt2=md_trk*md_trk;let mv2=md_via*md_via;
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;
                    let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;
                        let cell=iy*nx+ix;let fl=load8(flags+cell);
                        if fl {
                            let d2=puppy_pcb_seg_pt_dist2(x,y,sax,say,sbx,sby);
                            if d2<mt2 {
                                if sl&1 {fl=fl&(15-1);}
                                if sl&2 {fl=fl&(15-2);}
                            }
                            if d2<mv2 {fl=fl&(15-4);}
                            store8(flags+cell,fl);
                        }
                        ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
        }
        si=si+1;
    }

    // Stamp foreign vias onto flags + populate loc_vias
    let loc_vias=puppy_ar_alloc(puppy_ar_max(vc,1)*8);let loc_vc=0;
    vi=0;
    while vi<vc {
        let vp=vbuf+vi*72;
        if load64(vp+56)!=nid_i {
            let vx=load64(vp);let vy=load64(vp+8);let vr_o=load64(vp+16);
            let req=my_clr;let oc=load64(vp+64);if oc>req {req=oc;}
            let md_trk=htw+vr_o+req+25;let md_via=vr+vr_o+req+25;
            let md_m=puppy_ar_max(md_trk,md_via);
            if vx+md_m>=ex0 && vx-md_m<=ex1 && vy+md_m>=ey0 && vy-md_m<=ey1 {
                store64(loc_vias+loc_vc*8,vi);loc_vc=loc_vc+1;
                let ix0=puppy_ar_clamp((vx-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((vx+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((vy-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((vy+md_m-gy0)/step_um+1,0,ny-1);
                let mt2=md_trk*md_trk;let mv2=md_via*md_via;
                let iy=iy0;
                while iy<=iy1 {
                    let dy=(gy0+iy*step_um)-vy;let dy2=dy*dy;
                    let ix=ix0;
                    while ix<=ix1 {
                        let dx=(gx0+ix*step_um)-vx;let d2=dx*dx+dy2;
                        let cell=iy*nx+ix;let fl=load8(flags+cell);
                        if d2<mt2 {fl=fl&(15-3);}
                        if d2<mv2 {fl=fl&(15-4);}
                        store8(flags+cell,fl);
                        ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
        }
        vi=vi+1;
    }

    // Stamp corridor attraction bit 3 (within 3.5 mm of global hypergraph waypoints)
    if wn>=2 {
        wi=0;
        while wi+1<wn {
            let cx0=load64(wx+wi*8);let cy0=load64(wy+wi*8);
            let cx1=load64(wx+(wi+1)*8);let cy1=load64(wy+(wi+1)*8);
            let cmnx=puppy_ar_min(cx0,cx1)-3500;let cmxx=puppy_ar_max(cx0,cx1)+3500;
            let cmny=puppy_ar_min(cy0,cy1)-3500;let cmxy=puppy_ar_max(cy0,cy1)+3500;
            if cmxx>=gx0 && cmnx<=gx1 && cmxy>=gy0 && cmny<=gy1 {
                let ix0=puppy_ar_clamp((cmnx-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((cmxx-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((cmny-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((cmxy-gy0)/step_um+1,0,ny-1);
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;
                    let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;
                        let cell=iy*nx+ix;
                        if puppy_pcb_seg_pt_dist2(x,y,cx0,cy0,cx1,cy1)<=12250000 {
                            store8(flags+cell,load8(flags+cell)|8);
                        }
                        ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
            wi=wi+1;
        }
    }

    let S=G*2+2;
    let START_ST=G*2;let GOAL_ST=G*2+1;
    let INF=0x3fffffffffffffff;
    let g_cost=puppy_ar_alloc(S*8);
    let p_state=puppy_ar_alloc(S*8);
    let p_via=puppy_ar_alloc(S); // 1 if reached start via escape (pad_a -> via -> B.Cu grid)
    let closed=puppy_ar_alloc(S);
    let heap_cap=S*4+64;
    let heap=puppy_ar_alloc(heap_cap*16);
    let hcnt=m_take(8);store64(hcnt,0);
    let i=0;while i<S {store64(g_cost+i*8,INF);store64(p_state+i*8,-1);i=i+1;}

    // Seed states reachable from exact pad_a center (direct + SMD fanout via if F.Cu blocked)
    let reach=puppy_ar_max(step_um*3,2000);
    let sx0=puppy_ar_clamp((ax-reach-gx0)/step_um,0,nx-1);
    let sx1=puppy_ar_clamp((ax+reach-gx0)/step_um,0,nx-1);
    let sy0=puppy_ar_clamp((ay-reach-gy0)/step_um,0,ny-1);
    let sy1=puppy_ar_clamp((ay+reach-gy0)/step_um,0,ny-1);
    let iy=sy0;
    while iy<=sy1 {
        let y=gy0+iy*step_um;
        let ix=sx0;
        while ix<=sx1 {
            let x=gx0+ix*step_um;let cell=iy*nx+ix;let fl=load8(flags+cell);
            let d2=(x-ax)*(x-ax)+(y-ay)*(y-ay);
            if d2<=reach*reach {
                let d=puppy_pcb_isqrt(d2);
                let l=0;
                while l<2 {
                    if (slm&(1<<l)) && (fl&(1<<l)) {
                        if (x==ax && y==ay) || puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<l,trk_w,ax,ay,x,y,1,tmp)>0 {
                            let st=cell*2+l;
                            if d<load64(g_cost+st*8) {
                                store64(g_cost+st*8,d);store64(p_state+st*8,START_ST);
                                let h=puppy_pcb_isqrt((bx-x)*(bx-x)+(by-y)*(by-y));
                                puppy_ar_heap_push(heap,hcnt,d+h,st);
                            }
                        }
                    }
                    l=l+1;
                }
                // SMD F.Cu pad fanout + via into B.Cu seed when F.Cu congested
                if slm==1 && (fl&2) && (fl&4) && d2<=4840000 {
                    if (x==ax && y==ay) || puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1,trk_w,ax,ay,x,y,1,tmp)>0 {
                        let st=cell*2+1;let cg=d+4200;
                        if cg<load64(g_cost+st*8) {
                            store64(g_cost+st*8,cg);store64(p_state+st*8,START_ST);store8(p_via+st,1);
                            let h=puppy_pcb_isqrt((bx-x)*(bx-x)+(by-y)*(by-y));
                            puppy_ar_heap_push(heap,hcnt,cg+h,st);
                        }
                    }
                }
            }
            ix=ix+1;
        }
        iy=iy+1;
    }

    let diag_step=(step_um*1414)/1000;
    let dxs=m_take(64);let dys=m_take(64);
    store64(dxs,1);store64(dys,0); store64(dxs+8,-1);store64(dys+8,0);
    store64(dxs+16,0);store64(dys+16,1); store64(dxs+24,0);store64(dys+24,-1);
    store64(dxs+32,1);store64(dys+32,1); store64(dxs+40,-1);store64(dys+40,1);
    store64(dxs+48,1);store64(dys+48,-1); store64(dxs+56,-1);store64(dys+56,-1);

    let goal_x=bx;let goal_y=by;let goal_via_drop=0;
    let cur_ptr=m_take(8);let pops=0;let solved=0;
    let greach=puppy_ar_max(step_um*3,2000);

    while load64(hcnt)>0 && pops<10000 {
        puppy_ar_heap_pop(heap,hcnt,cur_ptr);
        let cur=load64(cur_ptr);
        if cur==GOAL_ST {solved=1;store64(hcnt,0);}
        else if !load8(closed+cur) {
            store8(closed+cur,1);pops=pops+1;
            let cell=cur/2;let lay=cur%2;
            let cx=cell%nx;let cy2=cell/nx;
            let x=gx0+cx*step_um;let y=gy0+cy2*step_um;
            let cg=load64(g_cost+cur*8);let lm=1<<lay;

            // Check goal pad (bx, by) & same-net Steiner points in root_b ONLY
            let db2=(bx-x)*(bx-x)+(by-y)*(by-y);
            if db2<=greach*greach {
                let db=puppy_pcb_isqrt(db2);
                if (glm&lm) && ((x==bx && y==by) || puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,x,y,bx,by,1,tmp)>0) {
                    if cg+db<load64(g_cost+GOAL_ST*8) {
                        store64(g_cost+GOAL_ST*8,cg+db);store64(p_state+GOAL_ST*8,cur);
                        goal_x=bx;goal_y=by;goal_via_drop=0;
                        puppy_ar_heap_push(heap,hcnt,cg+db,GOAL_ST);
                    }
                }else if !(glm&lm) && (load8(flags+cell)&4) && (glm&(1<<(1-lay))) {
                    if (x==bx && y==by) || puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<(1-lay),trk_w,x,y,bx,by,1,tmp)>0 {
                        let gtot=cg+db+4200;
                        if gtot<load64(g_cost+GOAL_ST*8) {
                            store64(g_cost+GOAL_ST*8,gtot);store64(p_state+GOAL_ST*8,cur);
                            goal_x=bx;goal_y=by;goal_via_drop=1;
                            puppy_ar_heap_push(heap,hcnt,gtot,GOAL_ST);
                        }
                    }
                }
            }
            if same_cnt>0 {
                let si2=0;
                while si2<same_cnt {
                    let sp=same_pts+si2*24;
                    if load64(sp+16)&lm {
                        let tx=load64(sp);let ty=load64(sp+8);
                        let dt2=(tx-x)*(tx-x)+(ty-y)*(ty-y);
                        if dt2<=greach*greach {
                            let dt=puppy_pcb_isqrt(dt2);
                            if (x==tx && y==ty) || puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,x,y,tx,ty,1,tmp)>0 {
                                if cg+dt<load64(g_cost+GOAL_ST*8) {
                                    store64(g_cost+GOAL_ST*8,cg+dt);store64(p_state+GOAL_ST*8,cur);
                                    goal_x=tx;goal_y=ty;goal_via_drop=0;
                                    puppy_ar_heap_push(heap,hcnt,cg+dt,GOAL_ST);
                                }
                            }
                        }
                    }
                    si2=si2+1;
                }
            }

            // Via transition within cell
            let nlay=1-lay;let nfl=load8(flags+cell);
            if (nfl&4) && (nfl&(1<<nlay)) {
                let vst=cell*2+nlay;let vg=cg+4500;
                if !load8(closed+vst) && vg<load64(g_cost+vst*8) {
                    store64(g_cost+vst*8,vg);store64(p_state+vst*8,cur);
                    let h=puppy_pcb_isqrt((bx-x)*(bx-x)+(by-y)*(by-y));
                    if load64(hcnt)<heap_cap {puppy_ar_heap_push(heap,hcnt,vg+h,vst);}
                }
            }

            // 8-direction neighbors using prefiltered local obstacle sets
            let d=0;
            while d<8 {
                let ncx=cx+load64(dxs+d*8);let ncy=cy2+load64(dys+d*8);
                if ncx>=0 && ncx<nx && ncy>=0 && ncy<ny {
                    let ncell=ncy*nx+ncx;let cfl=load8(flags+ncell);
                    if cfl&lm {
                        let nst=ncell*2+lay;
                        if !load8(closed+nst) {
                            let nxw=gx0+ncx*step_um;let nyw=gy0+ncy*step_um;
                            let scost=step_um;if d>=4 {scost=diag_step;}
                            if !(cfl&8) && wn>=2 {scost=(scost*11)/10;}
                            else if (cfl&8) {scost=(scost*9)/10;}
                            let ng=cg+scost;
                            if ng<load64(g_cost+nst*8)
                                && puppy_ar_seg_clear_local(ctx,nid_i,my_clr,lm,x,y,nxw,nyw,trk_w,loc_pads,loc_pc,loc_segs,loc_sc,loc_vias,loc_vc) {
                                store64(g_cost+nst*8,ng);store64(p_state+nst*8,cur);
                                let h=puppy_pcb_isqrt((bx-nxw)*(bx-nxw)+(by-nyw)*(by-nyw));
                                if load64(hcnt)<heap_cap {puppy_ar_heap_push(heap,hcnt,ng+h,nst);}
                            }
                        }
                    }
                }
                d=d+1;
            }
        }
    }

    if solved && load64(p_state+GOAL_ST*8)>=0 {
        // Reconstruct state chain GOAL_ST -> ... -> seed -> START_ST
        let chain=puppy_ar_alloc(S*8);let clen=0;
        let st=load64(p_state+GOAL_ST*8);
        while st>=0 && st!=START_ST && clen<S {
            store64(chain+clen*8,st);clen=clen+1;
            st=load64(p_state+st*8);
        }
        // Reverse order: seed = chain[clen-1], end_grid = chain[0]
        let saved_sc=load64(ctx+80);let saved_vc=load64(ctx+104);
        let ok=1;
        let fst=load64(chain+(clen-1)*8);
        let fc=fst/2;let fl=fst%2;
        let fx=gx0+(fc%nx)*step_um;let fy=gy0+(fc/nx)*step_um;

        if load8(p_via+fst) {
            if fx!=ax || fy!=ay {
                let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1,trk_w,ax,ay,fx,fy,1,tmp);
                if nseg>0 {
                    let s=0;while s<nseg {puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),trk_w,1,nid,nid_i,my_clr,ci);s=s+1;}
                }else {ok=0;}
            }
            if ok {puppy_ar_push_via(ctx,fx,fy,via_d,via_dr,nid,nid_i,my_clr,ci);}
        }else if fx!=ax || fy!=ay {
            let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<fl,trk_w,ax,ay,fx,fy,1,tmp);
            if nseg>0 {
                let s=0;while s<nseg {puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),trk_w,1<<fl,nid,nid_i,my_clr,ci);s=s+1;}
            }else {ok=0;}
        }

        let prev_x=fx;let prev_y=fy;let prev_l=fl;
        k=clen-1;
        while k>0 && ok {
            k=k-1;
            let nst=load64(chain+k*8);
            let n_c=nst/2;let n_l=nst%2;
            let nxw=gx0+(n_c%nx)*step_um;let nyw=gy0+(n_c/nx)*step_um;
            if n_l!=prev_l {
                puppy_ar_push_via(ctx,prev_x,prev_y,via_d,via_dr,nid,nid_i,my_clr,ci);
                prev_l=n_l;
            }else {
                puppy_ar_push_seg(ctx,prev_x,prev_y,nxw,nyw,trk_w,1<<prev_l,nid,nid_i,my_clr,ci);
                prev_x=nxw;prev_y=nyw;
            }
        }

        if ok {
            if goal_via_drop {
                puppy_ar_push_via(ctx,prev_x,prev_y,via_d,via_dr,nid,nid_i,my_clr,ci);
                prev_l=1-prev_l;
            }
            if prev_x!=goal_x || prev_y!=goal_y {
                let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<prev_l,trk_w,prev_x,prev_y,goal_x,goal_y,1,tmp);
                if nseg>0 {
                    let s=0;while s<nseg {puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),trk_w,1<<prev_l,nid,nid_i,my_clr,ci);s=s+1;}
                }else {ok=0;}
            }
        }
        if !ok {store64(ctx+80,saved_sc);store64(ctx+104,saved_vc);solved=0;}
        puppy_ar_free(chain,S*8);
    }else {solved=0;}

    puppy_ar_free(loc_pads,puppy_ar_max(pc,1)*8);
    puppy_ar_free(loc_segs,puppy_ar_max(sc,1)*8);
    puppy_ar_free(loc_vias,puppy_ar_max(vc,1)*8);
    puppy_ar_free(same_pts,128*24);
    puppy_ar_free(flags,G);puppy_ar_free(g_cost,S*8);
    puppy_ar_free(p_state,S*8);puppy_ar_free(p_via,S);
    puppy_ar_free(closed,S);puppy_ar_free(heap,heap_cap*16);
    return solved;
}

fn puppy_ar_route_connection(ctx,ci) {
    if puppy_ar_guided_route(ctx,ci) {return 1;}
    if puppy_ar_astar_route(ctx,ci,500,10000,0) {return 1;}
    if puppy_ar_astar_route(ctx,ci,800,18000,1) {return 1;}
    let dist=load64(load64(ctx+120)+ci*80+64);
    if dist<=28000 && puppy_ar_astar_route(ctx,ci,350,7000,0) {return 1;}
    return 0;
}

fn puppy_ar_remove_conn_copper(ctx,target_ci) {
    let sbuf=load64(ctx+72);let sc=load64(ctx+80);let out_sc=0;let i=0;
    while i<sc {
        if load64(sbuf+i*80+56)!=target_ci {
            if out_sc!=i {m_copy(sbuf+out_sc*80,sbuf+i*80,80);}
            out_sc=out_sc+1;
        }
        i=i+1;
    }
    store64(ctx+80,out_sc);
    let vbuf=load64(ctx+96);let vc=load64(ctx+104);let out_vc=0;i=0;
    while i<vc {
        if load64(vbuf+i*72+48)!=target_ci {
            if out_vc!=i {m_copy(vbuf+out_vc*72,vbuf+i*72,72);}
            out_vc=out_vc+1;
        }
        i=i+1;
    }
    store64(ctx+104,out_vc);
    return 1;
}

fn puppy_ar_detailed_routing(ctx) {
    let cc=load64(ctx+128);if cc<=0 {return 1;}
    let conn_ok=load64(ctx+320);
    let ci=0;
    while ci<cc {
        store64(conn_ok+ci*8,puppy_ar_route_connection(ctx,ci));
        ci=ci+1;
    }

    // Detailed Rip-Up-and-Reroute passes for any remaining unrouted connections
    let pflat=load64(ctx+352);let conns=load64(ctx+120);
    let pass=0;
    while pass<2 {
        let failed=0;
        ci=0;
        while ci<cc {
            if !load64(conn_ok+ci*8) {
                failed=failed+1;
                let cp=conns+ci*80;
                let fp_a=pflat+load64(cp+8)*64;let fp_b=pflat+load64(cp+16)*64;
                let rx0=puppy_ar_min(load64(fp_a),load64(fp_b))-6000;
                let rx1=puppy_ar_max(load64(fp_a),load64(fp_b))+6000;
                let ry0=puppy_ar_min(load64(fp_a+8),load64(fp_b+8))-6000;
                let ry1=puppy_ar_max(load64(fp_a+8),load64(fp_b+8))+6000;

                // Find up to 3 candidate blocking non-fixed connections
                let cands=m_take(24);let ncand=0;
                let sbuf=load64(ctx+72);let sc=load64(ctx+80);let si=0;
                while si<sc && ncand<3 {
                    let sg=sbuf+si*80;let cid=load64(sg+56);
                    if cid>=0 && cid!=ci && load64(conn_ok+cid*8) {
                        let sx0=load64(sg);let sy0=load64(sg+8);
                        let sx1=load64(sg+16);let sy1=load64(sg+24);
                        if puppy_ar_max(sx0,sx1)>=rx0 && puppy_ar_min(sx0,sx1)<=rx1
                            && puppy_ar_max(sy0,sy1)>=ry0 && puppy_ar_min(sy0,sy1)<=ry1 {
                            let dup=0;let k=0;while k<ncand {if load64(cands+k*8)==cid {dup=1;}k=k+1;}
                            if !dup {store64(cands+ncand*8,cid);ncand=ncand+1;}
                        }
                    }
                    si=si+1;
                }

                let bi_k=0;let resolved=0;
                while bi_k<ncand && !resolved {
                    let bi=load64(cands+bi_k*8);
                    let snap_sc=load64(ctx+80);let snap_vc=load64(ctx+104);
                    let snap_s=puppy_ar_alloc(puppy_ar_max(snap_sc,1)*80);
                    let snap_v=puppy_ar_alloc(puppy_ar_max(snap_vc,1)*72);
                    if snap_sc>0 {m_copy(snap_s,load64(ctx+72),snap_sc*80);}
                    if snap_vc>0 {m_copy(snap_v,load64(ctx+96),snap_vc*72);}

                    puppy_ar_remove_conn_copper(ctx,bi);
                    if puppy_ar_route_connection(ctx,ci) && puppy_ar_route_connection(ctx,bi) {
                        store64(conn_ok+ci*8,1);resolved=1;
                    }else {
                        store64(ctx+80,snap_sc);store64(ctx+104,snap_vc);
                        if snap_sc>0 {m_copy(load64(ctx+72),snap_s,snap_sc*80);}
                        if snap_vc>0 {m_copy(load64(ctx+96),snap_v,snap_vc*72);}
                    }
                    puppy_ar_free(snap_s,puppy_ar_max(snap_sc,1)*80);
                    puppy_ar_free(snap_v,puppy_ar_max(snap_vc,1)*72);
                    bi_k=bi_k+1;
                }
            }
            ci=ci+1;
        }
        if !failed {pass=2;}
        pass=pass+1;
    }
    return 1;
}

// --- Stage 6: Trace Simplification (0°/45°/90° String-Pulling) ---
fn puppy_ar_erase_via_at(ctx,vx,vy,ci) {
    let vbuf=load64(ctx+96);let vc=load64(ctx+104);let out_vc=0;let i=0;
    while i<vc {
        let vp=vbuf+i*72;
        if !(load64(vp+48)==ci && load64(vp)==vx && load64(vp+8)==vy) {
            if out_vc!=i {m_copy(vbuf+out_vc*72,vp,72);}
            out_vc=out_vc+1;
        }
        i=i+1;
    }
    store64(ctx+104,out_vc);
    return 1;
}

fn puppy_ar_has_via_at(ctx,vx,vy,ci) {
    let vbuf=load64(ctx+96);let vc=load64(ctx+104);let i=0;
    while i<vc {
        let vp=vbuf+i*72;
        if load64(vp+48)==ci && load64(vp)==vx && load64(vp+8)==vy {return 1;}
        i=i+1;
    }
    return 0;
}

fn puppy_ar_pt_is_anchor(ctx,x,y,lm,ci) {
    let sbuf=load64(ctx+72);let sc=load64(ctx+80);let i=0;
    while i<sc {
        let sg=sbuf+i*80;
        if load64(sg+56)!=ci && (load64(sg+40)&lm) {
            if (load64(sg)==x && load64(sg+8)==y) || (load64(sg+16)==x && load64(sg+24)==y) {return 1;}
        }
        i=i+1;
    }
    let vbuf=load64(ctx+96);let vc=load64(ctx+104);i=0;
    while i<vc {
        let vp=vbuf+i*72;
        if load64(vp)==x && load64(vp+8)==y {return 1;}
        i=i+1;
    }
    return 0;
}

fn puppy_ar_simplify_connection(ctx,ci) {
    // 1. Redundant via elimination for short A -> via -> B -> via -> A hops
    let changed=1;let pass=0;let tmp=m_take(64);
    while changed && pass<3 {
        changed=0;pass=pass+1;
        let sbuf=load64(ctx+72);let sc=load64(ctx+80);
        let csegs=puppy_ar_alloc(puppy_ar_max(sc,1)*80);
        let ccnt=0;let i=0;
        while i<sc {
            let sg=sbuf+i*80;
            if load64(sg+56)==ci {m_copy(csegs+ccnt*80,sg,80);ccnt=ccnt+1;}
            i=i+1;
        }
        if ccnt>=3 {
            let nid=load64(csegs+48);let trk_w=load64(csegs+32);
            let nid_i=load64(csegs+64);let clr_um=load64(csegs+72);
            let k=1;
            while k<ccnt && !changed {
                let lm_prev=load64(csegs+(k-1)*80+40);
                let lm_mid=load64(csegs+k*80+40);
                if lm_prev!=lm_mid {
                    let vx0=load64(csegs+k*80);let vy0=load64(csegs+k*80+8);
                    let m_end=k;
                    while m_end+1<ccnt && load64(csegs+(m_end+1)*80+40)==lm_mid
                        && load64(csegs+(m_end+1)*80)==load64(csegs+m_end*80+16)
                        && load64(csegs+(m_end+1)*80+8)==load64(csegs+m_end*80+24) {
                        m_end=m_end+1;
                    }
                    if m_end+1<ccnt && load64(csegs+(m_end+1)*80+40)==lm_prev {
                        let vx1=load64(csegs+m_end*80+16);let vy1=load64(csegs+m_end*80+24);
                        if puppy_ar_has_via_at(ctx,vx0,vy0,ci) && puppy_ar_has_via_at(ctx,vx1,vy1,ci)
                            && cg_abs(vx1-vx0)+cg_abs(vy1-vy0)<=14000 {
                            let nseg=puppy_ar_try_route_2pt(ctx,nid_i,clr_um,lm_prev,trk_w,vx0,vy0,vx1,vy1,0,tmp);
                            if nseg>0 {
                                let out_sc=0;let si=0;
                                while si<sc {
                                    if load64(sbuf+si*80+56)!=ci {
                                        if out_sc!=si {m_copy(sbuf+out_sc*80,sbuf+si*80,80);}
                                        out_sc=out_sc+1;
                                    }
                                    si=si+1;
                                }
                                store64(ctx+80,out_sc);
                                si=0;
                                while si<k {
                                    let dp=csegs+si*80;
                                    puppy_ar_push_seg(ctx,load64(dp),load64(dp+8),load64(dp+16),load64(dp+24),trk_w,load64(dp+40),nid,nid_i,clr_um,ci);
                                    si=si+1;
                                }
                                si=0;
                                while si<nseg {
                                    puppy_ar_push_seg(ctx,load64(tmp+si*32),load64(tmp+si*32+8),load64(tmp+si*32+16),load64(tmp+si*32+24),trk_w,lm_prev,nid,nid_i,clr_um,ci);
                                    si=si+1;
                                }
                                si=m_end+1;
                                while si<ccnt {
                                    let dp=csegs+si*80;
                                    puppy_ar_push_seg(ctx,load64(dp),load64(dp+8),load64(dp+16),load64(dp+24),trk_w,load64(dp+40),nid,nid_i,clr_um,ci);
                                    si=si+1;
                                }
                                puppy_ar_erase_via_at(ctx,vx0,vy0,ci);
                                puppy_ar_erase_via_at(ctx,vx1,vy1,ci);
                                changed=1;
                            }
                        }
                    }
                }
                k=k+1;
            }
        }
        puppy_ar_free(csegs,puppy_ar_max(sc,1)*80);
    }

    // 2. Octilinear (0/45/90 deg) string-pulling per contiguous same-layer chain
    let sbuf=load64(ctx+72);let sc=load64(ctx+80);
    let csegs=puppy_ar_alloc(puppy_ar_max(sc,1)*80);
    let ccnt=0;let i=0;
    while i<sc {
        let sg=sbuf+i*80;
        if load64(sg+56)==ci {m_copy(csegs+ccnt*80,sg,80);ccnt=ccnt+1;}
        i=i+1;
    }
    if ccnt<2 {puppy_ar_free(csegs,puppy_ar_max(sc,1)*80);return 0;}

    let nid=load64(csegs+48);let trk_w=load64(csegs+32);
    let nid_i=load64(csegs+64);let clr_um=load64(csegs+72);
    let out_segs=puppy_ar_alloc(puppy_ar_max(ccnt*2,8)*80);
    let ocnt=0;
    let chain_px=puppy_ar_alloc((ccnt+2)*8);let chain_py=puppy_ar_alloc((ccnt+2)*8);
    let idx=0;
    while idx<ccnt {
        let lm=load64(csegs+idx*80+40);
        let ch_n=2;
        store64(chain_px,load64(csegs+idx*80));store64(chain_py,load64(csegs+idx*80+8));
        store64(chain_px+8,load64(csegs+idx*80+16));store64(chain_py+8,load64(csegs+idx*80+24));
        let j=idx+1;
        while j<ccnt && load64(csegs+j*80+40)==lm
            && load64(csegs+j*80)==load64(chain_px+(ch_n-1)*8)
            && load64(csegs+j*80+8)==load64(chain_py+(ch_n-1)*8)
            && !puppy_ar_pt_is_anchor(ctx,load64(chain_px+(ch_n-1)*8),load64(chain_py+(ch_n-1)*8),lm,ci) {
            store64(chain_px+ch_n*8,load64(csegs+j*80+16));
            store64(chain_py+ch_n*8,load64(csegs+j*80+24));
            ch_n=ch_n+1;j=j+1;
        }
        // Greedy octilinear string-pulling on [0 .. ch_n-1]
        let p=0;
        while p<ch_n-1 {
            let best_q=p+1;let best_nseg=0;
            let q=ch_n-1;
            while q>=p+2 && !best_nseg {
                let x0=load64(chain_px+p*8);let y0=load64(chain_py+p*8);
                let x1=load64(chain_px+q*8);let y1=load64(chain_py+q*8);
                let ns=puppy_ar_try_route_2pt(ctx,nid_i,clr_um,lm,trk_w,x0,y0,x1,y1,0,tmp);
                if ns==1 || (ns==2 && q-p>=3) {
                    best_q=q;best_nseg=ns;
                }
                q=q-1;
            }
            if best_nseg>0 {
                let s=0;
                while s<best_nseg {
                    let dp=out_segs+ocnt*80;ocnt=ocnt+1;
                    store64(dp,load64(tmp+s*32));store64(dp+8,load64(tmp+s*32+8));
                    store64(dp+16,load64(tmp+s*32+16));store64(dp+24,load64(tmp+s*32+24));
                    store64(dp+32,trk_w);store64(dp+40,lm);store64(dp+48,nid);store64(dp+56,ci);
                    store64(dp+64,nid_i);store64(dp+72,clr_um);
                    s=s+1;
                }
            }else {
                let dp=out_segs+ocnt*80;ocnt=ocnt+1;
                store64(dp,load64(chain_px+p*8));store64(dp+8,load64(chain_py+p*8));
                store64(dp+16,load64(chain_px+(p+1)*8));store64(dp+24,load64(chain_py+(p+1)*8));
                store64(dp+32,trk_w);store64(dp+40,lm);store64(dp+48,nid);store64(dp+56,ci);
                store64(dp+64,nid_i);store64(dp+72,clr_um);
            }
            p=best_q;
        }
        idx=j;
    }

    if ocnt>0 && ocnt<ccnt {
        let out_sc=0;i=0;
        while i<sc {
            if load64(sbuf+i*80+56)!=ci {
                if out_sc!=i {m_copy(sbuf+out_sc*80,sbuf+i*80,80);}
                out_sc=out_sc+1;
            }
            i=i+1;
        }
        store64(ctx+80,out_sc);
        i=0;
        while i<ocnt {
            let dp=out_segs+i*80;
            puppy_ar_push_seg(ctx,load64(dp),load64(dp+8),load64(dp+16),load64(dp+24),load64(dp+32),load64(dp+40),load64(dp+48),nid_i,clr_um,ci);
            i=i+1;
        }
    }

    puppy_ar_free(chain_px,(ccnt+2)*8);puppy_ar_free(chain_py,(ccnt+2)*8);
    puppy_ar_free(out_segs,puppy_ar_max(ccnt*2,8)*80);
    puppy_ar_free(csegs,puppy_ar_max(sc,1)*80);
    return 1;
}

fn puppy_ar_simplify_all(ctx) {
    let cc=load64(ctx+128);let conn_ok=load64(ctx+320);
    let ci=0;
    while ci<cc {
        if load64(conn_ok+ci*8) {puppy_ar_simplify_connection(ctx,ci);}
        ci=ci+1;
    }
    return 1;
}

// --- Public Entry Points ---
fn puppy_pcb_auto_route_ex(doc,board_wanted,preserve_existing) {
    let elec=puppy_netlist_electrical(doc);
    let board=puppy_pcb_find_board(elec,board_wanted);
    if !board {cg_fail("Board not found for auto-routing");return 0;}

    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);
    let bclr=puppy_pcb_mm_to_um(j_get(board,"clearance"),250);
    if bclr<100 {bclr=100;}

    let pads=cg_array();let holes=cg_array();
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {puppy_pcb_placement_world_pads(elec,pl,comp,0,pads,0);}
        pl=load64(pl+24);
    }
    let xy=m_take(16);
    let hl=pc_first(j_get(board,"holes"));
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            let dr=m_take(24);
            store64(dr,load64(xy));store64(dr+8,load64(xy+8));
            store64(dr+16,puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000)/2);
            cg_push(holes,dr);
        }
        hl=load64(hl+24);
    }

    let ctx=puppy_ar_ctx_new(elec,board,bw,bh,bclr,pads,holes);
    puppy_ar_seed_fixed_and_decompose(ctx,preserve_existing);
    if load64(ctx+128)>0 {
        puppy_ar_build_capacity_mesh(ctx);
        puppy_ar_global_pathing(ctx);
        puppy_ar_unravel_and_build_waypoints(ctx);
        puppy_ar_detailed_routing(ctx);
        puppy_ar_simplify_all(ctx);
    }

    // Serialize ctx segs & vias back to board JSON
    let tracks=j_array();let vias=j_array();
    let sbuf=load64(ctx+72);let sc=load64(ctx+80);let si=0;
    while si<sc {
        let sg=sbuf+si*80;
        let lay="F.Cu";if load64(sg+40)==2 {lay="B.Cu";}
        puppy_pcb_add_seg_obj(tracks,"trk-",load64(sg+48),lay,load64(sg),load64(sg+8),load64(sg+16),load64(sg+24),load64(sg+32));
        si=si+1;
    }
    let vbuf=load64(ctx+96);let vc=load64(ctx+104);let vi=0;
    while vi<vc {
        let vp=vbuf+vi*72;
        puppy_pcb_add_via_obj(vias,load64(vp+40),load64(vp),load64(vp+8),load64(vp+24),load64(vp+32));
        vi=vi+1;
    }

    puppy_ar_ctx_free(ctx);
    cg_j_set(board,"tracks",tracks);
    cg_j_set(board,"vias",vias);
    return 1;
}

fn puppy_pcb_auto_route(doc,board_wanted) {
    return puppy_pcb_auto_route_ex(doc,board_wanted,0);
}
