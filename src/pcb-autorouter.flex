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

global puppy_ar_race_active=0;
global puppy_ar_race_paused=0;
global puppy_ar_race_arena=0;
global puppy_ar_race_board_id=0;
global puppy_ar_race_bw=0;
global puppy_ar_race_bh=0;
global puppy_ar_race_base_seed=0;
global puppy_ar_race_preserve=0;
global puppy_ar_race_winner=-1;
global puppy_ar_race_hover_tile=-1;
global puppy_ar_race_tick_rr=0;
global puppy_ar_race_slots=0;
global puppy_ar_race_count=6;
global puppy_ar_race_cols=3;
global puppy_ar_race_rows=2;
global puppy_ar_race_pref_cols=4;
global puppy_ar_race_pref_rows=4;
global puppy_ar_race_parallel=0;
global puppy_ar_race_shm=0;
global puppy_ar_race_shm_bytes=0;
global puppy_ar_race_pids=0;
global puppy_ar_race_seqs=0;
global puppy_ar_race_tmpl_ctx=0;
global puppy_ar_race_net_names=0;
global puppy_ar_race_net_cnt=0;
global puppy_ar_race_max_w=8;
global puppy_ar_race_running=0;
global puppy_ar_race_next_launch=0;
global puppy_ar_race_opt_place=0;
global PUPPY_AR_SKEW_PENALTY=500000000;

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

fn puppy_ar_cpu_count() {
    if puppy_web_mode {return 1;}
    let fd=syscall(2,"/sys/devices/system/cpu/online",0,0,0,0,0);
    if fd<0 {return 8;}
    let buf=m_take(64);gui__zero(buf,64);
    let rd=syscall(0,fd,buf,63,0,0,0);
    syscall(3,fd,0,0,0,0,0);
    if rd<=0 {return 8;}
    let cnt=0;let i=0;
    while i<rd {
        while i<rd && (load8(buf+i)<48 || load8(buf+i)>57) {i=i+1;}
        if i<rd {
            let a=0;
            while i<rd && load8(buf+i)>=48 && load8(buf+i)<=57 {a=a*10+(load8(buf+i)-48);i=i+1;}
            let b=a;
            if i<rd && load8(buf+i)==45 {
                i=i+1;b=0;
                while i<rd && load8(buf+i)>=48 && load8(buf+i)<=57 {b=b*10+(load8(buf+i)-48);i=i+1;}
            }
            if b>=a {cnt=cnt+(b-a+1);}
        }
    }
    if cnt<1 {cnt=8;}
    if cnt>32 {cnt=32;}
    return cnt;
}

fn puppy_ar_shm_alloc(bytes) {
    if puppy_web_mode || bytes<=0 {return 0;}
    let p=syscall(9,0,bytes,3,33,-1,0);
    if p<=0 || p>0x7fffffffffff {return 0;}
    gui__zero(p,bytes);
    return p;
}

fn puppy_ar_shm_free(ptr,bytes) {
    if ptr && bytes>0 {syscall(11,ptr,bytes,0,0,0,0);}
    return 0;
}

fn puppy_ar_sleep_ms(ms) {
    if ms<=0 {return 0;}
    let ts=m_take(16);
    store64(ts,ms/1000);
    store64(ts+8,(ms%1000)*1000000);
    syscall(35,ts,0,0,0,0,0);
    return 0;
}

fn puppy_ar_child_close_fds() {
    let fd=3;
    while fd<128 {syscall(3,fd,0,0,0,0,0);fd=fd+1;}
    return 0;
}

fn puppy_ar_min(a,b) {if a<b {return a;}return b;}
fn puppy_ar_max(a,b) {if a>b {return a;}return b;}
fn puppy_ar_clamp(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}

// Router context layout (512 bytes):
//   +368 seed, +376 rng_state, +384 last_ci
//   +392 n_layers (2 or 4), +400 all_lmask (3 or 15), +408 min_drill_um
//   +416 pad_meta (alloc: max(pad_cnt,1)*32 [esc_w, min_fd, esc_dx, esc_dy])
//   +424 has_fine_pitch (0 or 1)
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

fn puppy_ar_set_seed(ctx,seed) {
    store64(ctx+368,seed);
    if seed {
        let st=(seed*0x9e3779b97f4a7c15)^0x517cc1b727220a95;
        if !st {st=0x9e3779b97f4a7c15;}
        store64(ctx+376,st);
    }else {
        store64(ctx+376,0);
    }
    return 1;
}

fn puppy_ar_rng_next(ctx) {
    if !load64(ctx+368) {return 0;}
    let x=load64(ctx+376);
    if !x {x=0x9e3779b97f4a7c15;}
    x=x^(x<<13);
    x=x^(x>>7);
    x=x^(x<<17);
    if !x {x=0x517cc1b727220a95;}
    store64(ctx+376,x);
    return x&0x7fffffffffffffff;
}

fn puppy_ar_via_dims(ctx,trk_w,out_vd,out_vdr) {
    let nlay=load64(ctx+392);
    let fp=load64(ctx+424);
    let mdr=load64(ctx+408);
    let vd=800;let vdr=400;
    if trk_w>=500 {vd=900;vdr=450;}
    if nlay>=4 {
        vdr=200;if mdr>vdr {vdr=mdr;}
        vd=vdr+200;if vd<400 {vd=400;}
        if trk_w>=500 {
            if vdr<250 {vdr=250;}
            if vd<450 {vd=450;}
        }
    }
    if out_vd {store64(out_vd,vd);}
    if out_vdr {store64(out_vdr,vdr);}
    return 1;
}

fn puppy_ar_ctx_new(elec,board,bw,bh,board_clr,pads,holes) {
    let ctx=puppy_ar_alloc(512);
    store64(ctx+384,-1);
    let n_layers=2;
    if board && j_integer(board,"copperLayerCount")==4 {n_layers=4;}
    let all_lmask=3;if n_layers==4 {all_lmask=15;}
    let min_dr=150;
    if board {min_dr=puppy_pcb_mm_to_um(j_get(board,"minDrillMm"),150);}
    if min_dr<100 {min_dr=100;}
    store64(ctx+392,n_layers);store64(ctx+400,all_lmask);store64(ctx+408,min_dr);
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

    // Compute per-pad fine-pitch escape width, nearest foreign pad distance, and outward escape vector
    let pmeta=puppy_ar_alloc(puppy_ar_max(pc,1)*32);
    let has_fp=0;
    pi=0;
    while pi<pc {
        let fpi=pflat+pi*64;
        let px=load64(fpi);let py=load64(fpi+8);
        let hw=load64(fpi+16);let hh=load64(fpi+24);
        let plm=load64(fpi+32);let pn=load64(fpi+40);let pclr=load64(fpi+48);
        let min_fd=100000;let max_drc_w=100000;
        let rx=0;let ry=0;
        let pj=0;
        while pj<pc {
            let fpj=pflat+pj*64;
            if load64(fpj+40)!=pn && (load64(fpj+32)&plm) {
                let dx=px-load64(fpj);let dy=py-load64(fpj+8);
                let d2=dx*dx+dy*dy;
                if d2<1440000 {
                    let d=puppy_pcb_isqrt(d2);
                    if d<min_fd {min_fd=d;}
                    let wgt=1200-d;if wgt<1 {wgt=1;}
                    if d>0 {rx=rx+(dx*wgt)/d;ry=ry+(dy*wgt)/d;}
                    if d<900 {
                        let req=pclr;let oc=load64(fpj+48);if oc>req {req=oc;}
                        let dw=2*(d+100-load64(fpj+56)-req);
                        if dw<max_drc_w {max_drc_w=dw;}
                    }
                }
            }
            pj=pj+1;
        }
        let esc_w=0;
        if min_fd<=550 {
            esc_w=150;
        }else if min_fd<850 {
            let min_dim=puppy_ar_min(hw,hh)*2;
            let cap_w=puppy_ar_max(200,min_dim);
            if max_drc_w<cap_w {cap_w=max_drc_w;}
            if min_fd>=750 && cap_w>300 {cap_w=300;}
            if cap_w<150 {cap_w=150;}
            esc_w=cap_w;
        }
        if min_fd<750 {has_fp=1;}
        let rlen=puppy_pcb_isqrt(rx*rx+ry*ry);
        let edx=0;let edy=-1000;
        if rlen>10 {
            edx=(rx*1000)/rlen;edy=(ry*1000)/rlen;
        }else if hw>hh {
            edx=1000;edy=0;
        }
        let mp=pmeta+pi*32;
        store64(mp,esc_w);store64(mp+8,min_fd);
        store64(mp+16,edx);store64(mp+24,edy);
        pi=pi+1;
    }
    store64(ctx+416,pmeta);
    store64(ctx+424,has_fp);
    store64(ctx+432,puppy_ar_alloc(puppy_ar_max(pc,1)));
    return ctx;
}

fn puppy_ar_ctx_free(ctx) {
    if !ctx {return 0;}
    puppy_ar_free(load64(ctx+352),puppy_ar_max(load64(ctx+48),1)*64);
    puppy_ar_free(load64(ctx+416),puppy_ar_max(load64(ctx+48),1)*32);
    puppy_ar_free(load64(ctx+432),puppy_ar_max(load64(ctx+48),1));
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
    puppy_ar_free(ctx,512);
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
                let md_ctr=htw+load64(fp+56)+req-50;if md_ctr<100 {md_ctr=100;}
                let d0x=x0-wpx;let d0y=y0-wpy;let d1x=x1-wpx;let d1y=y1-wpy;
                let near_ep=(d0x*d0x+d0y*d0y<=810000) || (d1x*d1x+d1y*d1y<=810000);
                if near_ep {
                    let md_phys=htw+50;
                    if puppy_ar_seg_rect_dist2(wpx,wpy,hw,hh,x0,y0,x1,y1)<md_phys*md_phys {return 0;}
                    let md_drc=htw+load64(fp+56)+req-100;if md_drc<100 {md_drc=100;}
                    if puppy_pcb_seg_pt_dist2(wpx,wpy,x0,y0,x1,y1)<md_drc*md_drc {return 0;}
                }else {
                    if puppy_ar_seg_rect_dist2(wpx,wpy,hw,hh,x0,y0,x1,y1)<md_rect*md_rect {return 0;}
                    if puppy_pcb_seg_pt_dist2(wpx,wpy,x0,y0,x1,y1)<md_ctr*md_ctr {return 0;}
                }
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
            let sw=load64(sg+32);
            let req=my_clr;let oc=load64(sg+72);if oc>req {req=oc;}
            let md=(trk_w+sw)/2+req+25;
            if trk_w<=200 && sw<=200 {md=(trk_w+sw)/2+req;}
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
                let md_ctr=htw+load64(fp+56)+req-50;if md_ctr<100 {md_ctr=100;}
                let d0x=x0-wpx;let d0y=y0-wpy;let d1x=x1-wpx;let d1y=y1-wpy;
                let near_ep=(d0x*d0x+d0y*d0y<=810000) || (d1x*d1x+d1y*d1y<=810000);
                if near_ep {
                    let md_phys=htw+50;
                    if puppy_ar_seg_rect_dist2(wpx,wpy,hw,hh,x0,y0,x1,y1)<md_phys*md_phys {return 0;}
                    let md_drc=htw+load64(fp+56)+req-100;if md_drc<100 {md_drc=100;}
                    if puppy_pcb_seg_pt_dist2(wpx,wpy,x0,y0,x1,y1)<md_drc*md_drc {return 0;}
                }else {
                    if puppy_ar_seg_rect_dist2(wpx,wpy,hw,hh,x0,y0,x1,y1)<md_rect*md_rect {return 0;}
                    if puppy_pcb_seg_pt_dist2(wpx,wpy,x0,y0,x1,y1)<md_ctr*md_ctr {return 0;}
                }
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
            let sw=load64(sg+32);
            let req=my_clr;let oc=load64(sg+72);if oc>req {req=oc;}
            let md=(trk_w+sw)/2+req+25;
            if trk_w<=200 && sw<=200 {md=(trk_w+sw)/2+req;}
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
            let md=vr+req+15;
            if vx+md>=wpx-hw && vx-md<=wpx+hw && vy+md>=wpy-hh && vy-md<=wpy+hh {
                if puppy_ar_pt_rect_dist2(wpx,wpy,hw,hh,vx,vy)<md*md {return 0;}
            }
        }else if avoid_own_smd && (load64(fp+32)&3)!=3 {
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
            let md=vr+load64(sg+32)/2+req+10;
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
            let md=vr+load64(vo+16)+req+10;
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

// --- Stage 0 / 4b: All-Layer Zone Stitching + Existing Route Seeding + MST Decomposition ---
fn puppy_ar_route_pad_to_zone(ctx,pi,zn,nid,nid_i,zclr,trk_w,via_d,via_dr) {
    let bw=load64(ctx+16);let bh=load64(ctx+24);let bclr=load64(ctx+32);
    let nlay=load64(ctx+392);let all_lm=load64(ctx+400);
    let pflat=load64(ctx+352);let pmeta=load64(ctx+416);
    let fp=pflat+pi*64;
    let ax=load64(fp);let ay=load64(fp+8);let slm=load64(fp+32);
    let orig_l=0;if !(slm&1) {orig_l=1;}
    let ol_m=1<<orig_l;
    let min_fd_a=load64(pmeta+pi*32+8);
    let min_dim_a=puppy_ar_min(load64(fp+16),load64(fp+24))*2;
    let start_w=trk_w;let ew_a=load64(pmeta+pi*32);
    if (slm&3)!=3 && (min_dim_a<trk_w || min_fd_a<=trk_w+zclr+180) {
        if ew_a>0 && ew_a<start_w {start_w=ew_a;}
        else if min_fd_a<600 && start_w>200 {start_w=200;}
    }

    let step_um=200;
    let margin=bclr+trk_w/2+100;
    let gx0=puppy_ar_max(margin,ax-5000);let gx1=puppy_ar_min(bw-margin,ax+5000);
    let gy0=puppy_ar_max(margin,ay-5000);let gy1=puppy_ar_min(bh-margin,ay+5000);
    if gx1<=gx0+step_um || gy1<=gy0+step_um {return 0;}
    let nx=(gx1-gx0)/step_um+1;let ny=(gy1-gy0)/step_um+1;
    let G=nx*ny;
    let flags=puppy_ar_alloc(G);
    let htw=trk_w/2;let vr=via_d/2;
    let s_htw=start_w/2;
    let cy=0;
    while cy<ny {
        let cx=0;while cx<nx {store8(flags+cy*nx+cx,all_lm|16);cx=cx+1;}
        cy=cy+1;
    }
    let pc=load64(ctx+48);let pj=0;
    while pj<pc {
        let fpj=pflat+pj*64;
        if load64(fpj+40)!=nid_i {
            let wpx=load64(fpj);let wpy=load64(fpj+8);
            let hw=load64(fpj+16);let hh=load64(fpj+24);let plm=load64(fpj+32);
            let req=zclr;let oc=load64(fpj+48);if oc>req {req=oc;}
            let md_m=puppy_ar_max(htw+req+25,vr+req+15);
            if wpx+hw+md_m>=gx0 && wpx-hw-md_m<=gx1 && wpy+hh+md_m>=gy0 && wpy-hh-md_m<=gy1 {
                let ix0=puppy_ar_clamp((wpx-hw-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((wpx+hw+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((wpy-hh-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((wpy+hh-md_m-gy0)/step_um+1,0,ny-1);
                let mr2=(htw+req+25)*(htw+req+25);
                let sa_p2=(s_htw+50)*(s_htw+50);
                let sa_d=s_htw+load64(fpj+56)+req-100;if sa_d<100 {sa_d=100;}
                let sa_c2=sa_d*sa_d;
                let mv2=(vr+req+15)*(vr+req+15);
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;let cell=iy*nx+ix;let fl=load8(flags+cell);
                        let d2r=puppy_ar_pt_rect_dist2(wpx,wpy,hw,hh,x,y);
                        let d2c=(x-wpx)*(x-wpx)+(y-wpy)*(y-wpy);
                        let near_a=(x-ax)*(x-ax)+(y-ay)*(y-ay)<=5760000;
                        if d2r<mr2 {fl=fl&(255-(plm&all_lm));}
                        if start_w<trk_w && near_a && (plm&ol_m) && d2r>=sa_p2 && d2c>=sa_c2 {
                            fl=fl|(ol_m);
                        }
                        if d2r<mv2 {fl=fl&(255-16);}
                        store8(flags+cell,fl);ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
        }
        pj=pj+1;
    }
    let sbuf=load64(ctx+72);let sc=load64(ctx+80);let si=0;
    while si<sc {
        let sg=sbuf+si*80;
        if load64(sg+64)!=nid_i {
            let sax=load64(sg);let say=load64(sg+8);let sbx=load64(sg+16);let sby=load64(sg+24);
            let sw=load64(sg+32);let sl=load64(sg+40);
            let req=zclr;let oc=load64(sg+72);if oc>req {req=oc;}
            let md_trk=(trk_w+sw)/2+req+25;let md_strk=(start_w+sw)/2+req+10;
            if start_w<=200 && sw<=200 {md_strk=(start_w+sw)/2+req;}
            let md_via=vr+sw/2+req+10;let md_m=puppy_ar_max(md_trk,md_via);
            let smnx=puppy_ar_min(sax,sbx);let smxx=puppy_ar_max(sax,sbx);
            let smny=puppy_ar_min(say,sby);let smxy=puppy_ar_max(say,sby);
            if smxx+md_m>=gx0 && smnx-md_m<=gx1 && smxy+md_m>=gy0 && smny-md_m<=gy1 {
                let ix0=puppy_ar_clamp((smnx-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((smxx+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((smny-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((smxy+md_m-gy0)/step_um+1,0,ny-1);
                let mt2=md_trk*md_trk;let ms2=md_strk*md_strk;let mv2=md_via*md_via;
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;let cell=iy*nx+ix;let fl=load8(flags+cell);
                        let d2=puppy_pcb_seg_pt_dist2(x,y,sax,say,sbx,sby);
                        let near_a=(x-ax)*(x-ax)+(y-ay)*(y-ay)<=5760000;
                        let u_t2=mt2;if start_w<trk_w && near_a && (sl&ol_m) {u_t2=ms2;}
                        if d2<u_t2 {fl=fl&(255-(sl&all_lm));}
                        if d2<mv2 {fl=fl&(255-16);}
                        store8(flags+cell,fl);ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
        }
        si=si+1;
    }
    let vbuf=load64(ctx+96);let vc=load64(ctx+104);let vi=0;
    while vi<vc {
        let vp=vbuf+vi*72;
        if load64(vp+56)!=nid_i {
            let vx=load64(vp);let vy=load64(vp+8);let vr_o=load64(vp+16);
            let req=zclr;let oc=load64(vp+64);if oc>req {req=oc;}
            let md_m=puppy_ar_max(htw+vr_o+req+25,vr+vr_o+req+10);
            if vx+md_m>=gx0 && vx-md_m<=gx1 && vy+md_m>=gy0 && vy-md_m<=gy1 {
                let ix0=puppy_ar_clamp((vx-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((vx+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((vy-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((vy+md_m-gy0)/step_um+1,0,ny-1);
                let mt2=(htw+vr_o+req+25)*(htw+vr_o+req+25);let ms2=(s_htw+vr_o+req+15)*(s_htw+vr_o+req+15);
                let mv2=(vr+vr_o+req+10)*(vr+vr_o+req+10);
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;let cell=iy*nx+ix;let fl=load8(flags+cell);
                        let d2=(x-vx)*(x-vx)+(y-vy)*(y-vy);
                        let near_a=(x-ax)*(x-ax)+(y-ay)*(y-ay)<=5760000;
                        if d2<mt2 {
                            let clr_m=all_lm;if start_w<trk_w && near_a && d2>=ms2 {clr_m=all_lm-ol_m;}
                            fl=fl&(255-clr_m);
                        }
                        if d2<mv2 {fl=fl&(255-16);}
                        store8(flags+cell,fl);ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
        }
        vi=vi+1;
    }

    let tmp=m_take(64);
    let q=puppy_ar_alloc(G*8);let p_st=puppy_ar_alloc(G*8);let vis=puppy_ar_alloc(G);
    let p_anc_x=puppy_ar_alloc(G*8);let p_anc_y=puppy_ar_alloc(G*8);
    let p_esc_x=puppy_ar_alloc(G*8);let p_esc_y=puppy_ar_alloc(G*8);
    let i=0;while i<G {store64(p_st+i*8,-1);i=i+1;}
    let qh=0;let qt=0;
    let hw_a=load64(fp+16);let hh_a=load64(fp+24);
    let plong=puppy_ar_max(hw_a,hh_a);
    let tip=puppy_ar_min(plong-80,400);if tip<100 {tip=0;}
    let n_anc=1;if tip>0 {n_anc=3;}
    let rads=m_take(32);store64(rads,250);store64(rads+8,500);store64(rads+16,850);store64(rads+24,1300);
    let anc_i=0;
    while anc_i<n_anc {
        let sax=ax;let say=ay;
        if anc_i==1 {if hh_a>=hw_a {say=ay+tip;}else {sax=ax+tip;}}
        else if anc_i==2 {if hh_a>=hw_a {say=ay-tip;}else {sax=ax-tip;}}
        let ri=0;
        while ri<4 {
            let er=load64(rads+ri*8);
            let dir=0;
            while dir<8 {
                let eax=sax;let eay=say;let d45=(er*707)/1000;
                if dir==0 {eax=sax+er;}else if dir==1 {eax=sax-er;}
                else if dir==2 {eay=say+er;}else if dir==3 {eay=say-er;}
                else if dir==4 {eax=sax+d45;eay=say+d45;}else if dir==5 {eax=sax-d45;eay=say+d45;}
                else if dir==6 {eax=sax+d45;eay=say-d45;}else {eax=sax-d45;eay=say-d45;}
                if puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,sax,say,eax,eay,start_w) {
                    let icx0=puppy_ar_clamp((eax-gx0+step_um/2)/step_um,0,nx-1);
                    let icy0=puppy_ar_clamp((eay-gy0+step_um/2)/step_um,0,ny-1);
                    let oy=-1;
                    while oy<=1 {
                        let nyc=icy0+oy;
                        if nyc>=0 && nyc<ny {
                            let ox=-1;
                            while ox<=1 {
                                let nxc=icx0+ox;
                                if nxc>=0 && nxc<nx {
                                    let cell=nyc*nx+nxc;let gx_c=gx0+nxc*step_um;let gy_c=gy0+nyc*step_um;
                                    let seg_w_c=trk_w;
                                    if start_w<trk_w && (eax-ax)*(eax-ax)+(eay-ay)*(eay-ay)<=5760000
                                        && (gx_c-ax)*(gx_c-ax)+(gy_c-ay)*(gy_c-ay)<=5760000 {seg_w_c=start_w;}
                                    if !load8(vis+cell) && (load8(flags+cell)&ol_m)
                                        && puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,eax,eay,gx_c,gy_c,seg_w_c) {
                                        store8(vis+cell,1);store64(p_st+cell*8,-2);
                                        store64(p_anc_x+cell*8,sax);store64(p_anc_y+cell*8,say);
                                        store64(p_esc_x+cell*8,eax);store64(p_esc_y+cell*8,eay);
                                        store64(q+qt*8,cell);qt=qt+1;
                                    }
                                }
                                ox=ox+1;
                            }
                        }
                        oy=oy+1;
                    }
                }
                dir=dir+1;
            }
            ri=ri+1;
        }
        anc_i=anc_i+1;
    }

    let found_cell=-1;let found_vx=0;let found_vy=0;let found_via_exists=0;
    let dxs=m_take(64);let dys=m_take(64);
    store64(dxs,1);store64(dys,0);store64(dxs+8,-1);store64(dys+8,0);
    store64(dxs+16,0);store64(dys+16,1);store64(dxs+24,0);store64(dys+24,-1);
    store64(dxs+32,1);store64(dys+32,1);store64(dxs+40,-1);store64(dys+40,1);
    store64(dxs+48,1);store64(dys+48,-1);store64(dxs+56,-1);store64(dys+56,-1);
    while qh<qt && found_cell<0 {
        let cell=load64(q+qh*8);qh=qh+1;
        let cx=cell%nx;let cy2=cell/nx;
        let x=gx0+cx*step_um;let y=gy0+cy2*step_um;
        if (load8(flags+cell)&16) && puppy_pcb_pt_in_zone(zn,x,y) && puppy_ar_via_clear(ctx,nid_i,zclr,x,y,via_d,1) {
            found_cell=cell;found_vx=x;found_vy=y;found_via_exists=0;
        }else {
            // Check connecting to an existing same-net via within 1.6 mm
            let near_ax=(x-ax)*(x-ax)+(y-ay)*(y-ay)<=5760000;
            let vi2=0;
            while vi2<vc && found_cell<0 {
                let vp=vbuf+vi2*72;
                if load64(vp+56)==nid_i {
                    let vx=load64(vp);let vy=load64(vp+8);
                    let dx=vx-x;let dy=vy-y;
                    let d2=dx*dx+dy*dy;
                    if d2<=2560000 {
                        let ok_v=puppy_ar_try_route_2pt(ctx,nid_i,zclr,ol_m,trk_w,x,y,vx,vy,1,tmp)>0;
                        if !ok_v && start_w<trk_w && near_ax && (vx-ax)*(vx-ax)+(vy-ay)*(vy-ay)<=5760000
                            && puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,x,y,vx,vy,start_w) {ok_v=1;}
                        if ok_v {found_cell=cell;found_vx=vx;found_vy=vy;found_via_exists=1;}
                    }
                }
                vi2=vi2+1;
            }
            // Also check connecting on ol_m to an existing same-net THT pad or routed pad within 1.6 mm
            let pj2=0;
            while pj2<pc && found_cell<0 {
                if pj2!=pi {
                    let fpj=pflat+pj2*64;
                    if load64(fpj+40)==nid_i && ((load64(fpj+32)&3)==3 || (load64(fpj+32)&ol_m)) {
                        let wpx=load64(fpj);let wpy=load64(fpj+8);
                        let dx=wpx-x;let dy=wpy-y;
                        let d2=dx*dx+dy*dy;
                        if d2<=2560000 {
                            let is_ok_p=((load64(fpj+32)&3)==3);
                            if !is_ok_p {
                                let si3=0;
                                while si3<sc && !is_ok_p {
                                    let sg=sbuf+si3*80;
                                    if load64(sg+64)==nid_i && ((load64(sg)==wpx && load64(sg+8)==wpy) || (load64(sg+16)==wpx && load64(sg+24)==wpy)) {is_ok_p=1;}
                                    si3=si3+1;
                                }
                            }
                            if is_ok_p {
                                let ok_p=puppy_ar_try_route_2pt(ctx,nid_i,zclr,ol_m,trk_w,x,y,wpx,wpy,1,tmp)>0;
                                if !ok_p && start_w<trk_w && near_ax && (wpx-ax)*(wpx-ax)+(wpy-ay)*(wpy-ay)<=5760000
                                    && puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,x,y,wpx,wpy,start_w) {ok_p=1;}
                                if ok_p {found_cell=cell;found_vx=wpx;found_vy=wpy;found_via_exists=1;}
                            }
                        }
                    }
                }
                pj2=pj2+1;
            }
            if found_cell<0 {
                let d=0;
                while d<8 {
                    let ncx=cx+load64(dxs+d*8);let ncy=cy2+load64(dys+d*8);
                    if ncx>=0 && ncx<nx && ncy>=0 && ncy<ny {
                        let nc=ncy*nx+ncx;
                        if !load8(vis+nc) && (load8(flags+nc)&ol_m) {
                            let nxw=gx0+ncx*step_um;let nyw=gy0+ncy*step_um;
                            let seg_w=trk_w;
                            if start_w<trk_w && near_ax && (nxw-ax)*(nxw-ax)+(nyw-ay)*(nyw-ay)<=5760000 {seg_w=start_w;}
                            if puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,x,y,nxw,nyw,seg_w) {
                                store8(vis+nc,1);store64(p_st+nc*8,cell);store64(q+qt*8,nc);qt=qt+1;
                            }
                        }
                    }
                    d=d+1;
                }
            }
        }
    }

    let ok=0;
    if found_cell>=0 {
        let chain=puppy_ar_alloc(G*8);let clen=0;let cur=found_cell;
        while cur>=0 && clen<G {store64(chain+clen*8,cur);clen=clen+1;cur=load64(p_st+cur*8);}
        let fst=load64(chain+(clen-1)*8);
        let fx=gx0+(fst%nx)*step_um;let fy=gy0+(fst/nx)*step_um;
        let sax=load64(p_anc_x+fst*8);let say=load64(p_anc_y+fst*8);
        let eax=load64(p_esc_x+fst*8);let eay=load64(p_esc_y+fst*8);
        let use_sw=trk_w;
        if !puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,sax,say,eax,eay,trk_w) {use_sw=start_w;}
        if puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,sax,say,eax,eay,use_sw) {
            puppy_ar_push_seg(ctx,sax,say,eax,eay,use_sw,ol_m,nid,nid_i,zclr,-1);
            if eax!=fx || eay!=fy {
                let fw=trk_w;
                if !puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,eax,eay,fx,fy,fw) {fw=start_w;}
                puppy_ar_push_seg(ctx,eax,eay,fx,fy,fw,ol_m,nid,nid_i,zclr,-1);
            }
            let px=fx;let py=fy;let k=clen-1;
            while k>0 {
                k=k-1;let nc=load64(chain+k*8);
                let nxw=gx0+(nc%nx)*step_um;let nyw=gy0+(nc/nx)*step_um;
                let sw2=trk_w;
                if start_w<trk_w && (px-ax)*(px-ax)+(py-ay)*(py-ay)<=5760000
                    && (nxw-ax)*(nxw-ax)+(nyw-ay)*(nyw-ay)<=5760000
                    && !puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,px,py,nxw,nyw,sw2) {sw2=start_w;}
                puppy_ar_push_seg(ctx,px,py,nxw,nyw,sw2,ol_m,nid,nid_i,zclr,-1);
                px=nxw;py=nyw;
            }
            if found_via_exists {
                let nseg=puppy_ar_try_route_2pt(ctx,nid_i,zclr,ol_m,trk_w,px,py,found_vx,found_vy,1,tmp);
                let fw=trk_w;
                if !nseg && start_w<trk_w && (px-ax)*(px-ax)+(py-ay)*(py-ay)<=5760000
                    && (found_vx-ax)*(found_vx-ax)+(found_vy-ay)*(found_vy-ay)<=5760000
                    && puppy_ar_seg_clear(ctx,nid_i,zclr,ol_m,px,py,found_vx,found_vy,start_w) {
                    store64(tmp,px);store64(tmp+8,py);store64(tmp+16,found_vx);store64(tmp+24,found_vy);nseg=1;fw=start_w;
                }
                let s=0;while s<nseg {puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),fw,ol_m,nid,nid_i,zclr,-1);s=s+1;}
            }else {
                puppy_ar_push_via(ctx,found_vx,found_vy,via_d,via_dr,nid,nid_i,zclr,-1);
            }
            ok=1;
        }
        puppy_ar_free(chain,G*8);
    }
    puppy_ar_free(flags,G);puppy_ar_free(q,G*8);puppy_ar_free(p_st,G*8);puppy_ar_free(vis,G);
    puppy_ar_free(p_anc_x,G*8);puppy_ar_free(p_anc_y,G*8);
    puppy_ar_free(p_esc_x,G*8);puppy_ar_free(p_esc_y,G*8);
    return ok;
}

fn puppy_ar_stitch_zones(ctx,mode) {
    let board=load64(ctx+8);let elec=load64(ctx);
    let pads=load64(ctx+40);let pc=load64(ctx+48);
    let bclr=load64(ctx+32);
    let pflat=load64(ctx+352);let pmeta=load64(ctx+416);
    let phz=load64(ctx+432);
    if pc<=0 {return 1;}
    let pad_stitched=puppy_ar_alloc(pc);
    let tmp=m_take(64);
    let vd_p=m_take(16);let vdr_p=vd_p+8;
    let zns=j_get(board,"zones");

    // Pass 1: mark pads already inside a same-net zone on an overlapping layer
    let zn=pc_first(zns);
    while zn {
        let nid=j_string(zn,"net_id");
        let zl=puppy_pcb_layer_bit(j_string(zn,"layer"));
        if m_len(nid) {
            let pi=0;
            while pi<pc {
                if !load8(pad_stitched+pi) {
                    let wp=cg_at(pads,pi);
                    if (load64(wp+40)&zl) && m_eq(load64(wp+56),nid)
                        && puppy_pcb_pt_in_zone(zn,load64(wp),load64(wp+8)) {
                        store8(pad_stitched+pi,1);
                    }
                }
                pi=pi+1;
            }
        }
        zn=load64(zn+24);
    }

    if mode==1 {
        // Also mark pads that already have a segment or via touching them on their net
        let sbuf=load64(ctx+72);let sc=load64(ctx+80);
        let vbuf=load64(ctx+96);let vc=load64(ctx+104);
        let pi=0;
        while pi<pc {
            if !load8(pad_stitched+pi) && load8(phz+pi) {
                let fp=pflat+pi*64;let px=load64(fp);let py=load64(fp+8);let nid_i=load64(fp+40);
                let has_c=0;let si=0;
                while si<sc && !has_c {
                    let sg=sbuf+si*80;
                    if load64(sg+64)==nid_i {
                        if (load64(sg)==px && load64(sg+8)==py) || (load64(sg+16)==px && load64(sg+24)==py) {has_c=1;}
                    }
                    si=si+1;
                }
                let vi=0;
                while vi<vc && !has_c {
                    let vp=vbuf+vi*72;
                    if load64(vp+56)==nid_i && load64(vp)==px && load64(vp+8)==py {has_c=1;}
                    vi=vi+1;
                }
                if has_c {store8(pad_stitched+pi,1);}
            }
            pi=pi+1;
        }
    }

    // Pass 2: stitch remaining SMD pads that lie inside a same-net zone on another layer
    let n_zpass=1;if mode==1 {n_zpass=2;}
    let zpass=0;
    while zpass<n_zpass {
        zn=pc_first(zns);
        while zn {
            let nid=j_string(zn,"net_id");
            let zl=puppy_pcb_layer_bit(j_string(zn,"layer"));
            if m_len(nid) {
                let nid_i=puppy_ar_net_idx(ctx,nid);
                let zclr=puppy_pcb_net_clearance_um(elec,bclr,nid);
                let trk_w=puppy_pcb_net_min_width_um(elec,nid);if trk_w<300 {trk_w=300;}
                puppy_ar_via_dims(ctx,trk_w,vd_p,vdr_p);
                let via_d=load64(vd_p);let via_dr=load64(vdr_p);
                let pi=0;
                while pi<pc {
                    if !load8(pad_stitched+pi) {
                        let wp=cg_at(pads,pi);
                        let lmask=load64(wp+40);
                        if !(lmask&zl) && m_eq(load64(wp+56),nid) {
                            let px=load64(wp);let py=load64(wp+8);
                            if puppy_pcb_pt_in_zone(zn,px,py) {
                                store8(phz+pi,1);
                                let fp=pflat+pi*64;
                                let min_fd=load64(pmeta+pi*32+8);
                                let min_dim=puppy_ar_min(load64(fp+16),load64(fp+24))*2;
                                if mode==0 && load64(ctx+392)>=4 && (min_fd<850 || min_dim<500) {
                                    // Defer fine-pitch zone stitching until after signal routing
                                }else {
                                    let slm=1;if !(lmask&1) {slm=2;}
                                    let stub_w=trk_w;
                                    let esc_w=load64(pmeta+pi*32);
                                    if esc_w>0 && esc_w<stub_w && (min_dim<trk_w || min_fd<=trk_w+zclr+180) {stub_w=esc_w;}
                                    let evd=via_d;let evdr=via_dr;
                                    if min_fd<750 || load64(ctx+424) {
                                        let mdr=load64(ctx+408);if mdr<150 {mdr=150;}
                                        let cvd=mdr+200;if cvd<350 {cvd=350;}
                                        if cvd<evd {evd=cvd;evdr=mdr;}
                                    }
                                    let stitched=0;

                                    // 2a: Short bridge on slm to an already-stitched same-net pad or via within 2.4 mm
                                    let pj=0;
                                    while pj<pc && !stitched {
                                        if pj!=pi && load8(pad_stitched+pj) {
                                            let wp2=cg_at(pads,pj);
                                            if m_eq(load64(wp2+56),nid) && (load64(wp2+40)&slm) {
                                                let px2=load64(wp2);let py2=load64(wp2+8);
                                                let dx=px2-px;let dy=py2-py;
                                                let d2=dx*dx+dy*dy;
                                                if d2<=5760000 {
                                                    let nseg=puppy_ar_try_route_2pt(ctx,nid_i,zclr,slm,trk_w,px,py,px2,py2,1,tmp);
                                                    let bw2=trk_w;
                                                    if !nseg && stub_w<trk_w && puppy_ar_seg_clear(ctx,nid_i,zclr,slm,px,py,px2,py2,stub_w) {
                                                        store64(tmp,px);store64(tmp+8,py);store64(tmp+16,px2);store64(tmp+24,py2);
                                                        nseg=1;bw2=stub_w;
                                                    }
                                                    if nseg>0 {
                                                        let s=0;
                                                        while s<nseg {
                                                            puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),bw2,slm,nid,nid_i,zclr,-1);
                                                            s=s+1;
                                                        }
                                                        stitched=1;
                                                    }
                                                }
                                            }
                                        }
                                        pj=pj+1;
                                    }
                                    if !stitched {
                                        let vbuf=load64(ctx+96);let vc=load64(ctx+104);let vi=0;
                                        while vi<vc && !stitched {
                                            let vp=vbuf+vi*72;
                                            if load64(vp+56)==nid_i {
                                                let vx2=load64(vp);let vy2=load64(vp+8);
                                                let dx=vx2-px;let dy=vy2-py;let d2=dx*dx+dy*dy;
                                                if d2<=5760000 {
                                                    let nseg=puppy_ar_try_route_2pt(ctx,nid_i,zclr,slm,trk_w,px,py,vx2,vy2,1,tmp);
                                                    let bw2=trk_w;
                                                    if !nseg && stub_w<trk_w && puppy_ar_seg_clear(ctx,nid_i,zclr,slm,px,py,vx2,vy2,stub_w) {
                                                        store64(tmp,px);store64(tmp+8,py);store64(tmp+16,vx2);store64(tmp+24,vy2);
                                                        nseg=1;bw2=stub_w;
                                                    }
                                                    if nseg>0 {
                                                        let s=0;
                                                        while s<nseg {
                                                            puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),bw2,slm,nid,nid_i,zclr,-1);
                                                            s=s+1;
                                                        }
                                                        stitched=1;
                                                    }
                                                }
                                            }
                                            vi=vi+1;
                                        }
                                    }

                                    // 2b: Pad-length-aware directional fanout + via (testing center and +-tip)
                                    let edx=load64(pmeta+pi*32+16);let edy=load64(pmeta+pi*32+24);
                                    let hw_p=load64(fp+16);let hh_p=load64(fp+24);
                                    let plong=puppy_ar_max(hw_p,hh_p);
                                    let tip=puppy_ar_min(plong-80,400);if tip<100 {tip=0;}
                                    let n_anc=1;if tip>0 {n_anc=3;}
                                    let rads=m_take(72);
                                    store64(rads,300);store64(rads+8,500);store64(rads+16,800);
                                    store64(rads+24,1150);store64(rads+32,1600);store64(rads+40,2200);
                                    store64(rads+48,3000);store64(rads+56,4000);store64(rads+64,5500);
                                    let anc_i=0;
                                    while anc_i<n_anc && !stitched {
                                        let ptx=px;let pty=py;
                                        if anc_i==1 {if hh_p>=hw_p {pty=py+tip;}else {ptx=px+tip;}}
                                        else if anc_i==2 {if hh_p>=hw_p {pty=py-tip;}else {ptx=px-tip;}}
                                        let ri=0;
                                        while ri<9 && !stitched {
                                            let rad=load64(rads+ri*8);
                                            let dir=0;
                                            while dir<9 && !stitched {
                                                let vx=ptx;let vy=pty;
                                                if dir==0 {
                                                    vx=ptx+(edx*rad)/1000;vy=pty+(edy*rad)/1000;
                                                }else {
                                                    let d=(rad*707)/1000;
                                                    if dir==1 {vx=ptx+rad;}else if dir==2 {vx=ptx-rad;}
                                                    else if dir==3 {vy=pty+rad;}else if dir==4 {vy=pty-rad;}
                                                    else if dir==5 {vx=ptx+d;vy=pty+d;}else if dir==6 {vx=ptx-d;vy=pty+d;}
                                                    else if dir==7 {vx=ptx+d;vy=pty-d;}else {vx=ptx-d;vy=pty-d;}
                                                }
                                                if puppy_pcb_pt_in_zone(zn,vx,vy)
                                                    && puppy_ar_via_clear(ctx,nid_i,zclr,vx,vy,evd,1) {
                                                    let nseg=puppy_ar_try_route_2pt(ctx,nid_i,zclr,slm,trk_w,ptx,pty,vx,vy,1,tmp);
                                                    let sw2=trk_w;
                                                    if !nseg && stub_w<trk_w && (vx-ptx)*(vx-ptx)+(vy-pty)*(vy-pty)<=5760000 {
                                                        nseg=puppy_ar_try_route_2pt(ctx,nid_i,zclr,slm,stub_w,ptx,pty,vx,vy,1,tmp);
                                                        if nseg>0 {sw2=stub_w;}
                                                    }
                                                    if nseg>0 {
                                                        let s=0;
                                                        while s<nseg {
                                                            puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),sw2,slm,nid,nid_i,zclr,-1);
                                                            s=s+1;
                                                        }
                                                        puppy_ar_push_via(ctx,vx,vy,evd,evdr,nid,nid_i,zclr,-1);
                                                        stitched=1;
                                                    }
                                                }
                                                dir=dir+1;
                                            }
                                            ri=ri+1;
                                        }
                                        anc_i=anc_i+1;
                                    }

                                    // 2c: Via-in-pad fallback
                                    if !stitched && puppy_ar_via_clear(ctx,nid_i,zclr,px,py,evd,0) {
                                        puppy_ar_push_via(ctx,px,py,evd,evdr,nid,nid_i,zclr,-1);
                                        stitched=1;
                                    }
                                    // 2d: Local BFS escape-to-zone fallback on second pass in Stage 4b
                                    if !stitched && mode==1 && zpass==1 {
                                        stitched=puppy_ar_route_pad_to_zone(ctx,pi,zn,nid,nid_i,zclr,trk_w,evd,evdr);
                                    }
                                    if stitched {store8(pad_stitched+pi,1);}
                                }
                            }
                        }
                    }
                    pi=pi+1;
                }
            }
            zn=load64(zn+24);
        }
        zpass=zpass+1;
    }

    // Stage 4c: Rip-up-and-reroute fallback for any remaining unstitched zone pads
    if mode==1 {
        let conn_ok=load64(ctx+320);
        zn=pc_first(zns);
        while zn {
            let nid=j_string(zn,"net_id");
            let zl=puppy_pcb_layer_bit(j_string(zn,"layer"));
            if m_len(nid) {
                let nid_i=puppy_ar_net_idx(ctx,nid);
                let zclr=puppy_pcb_net_clearance_um(elec,bclr,nid);
                let trk_w=puppy_pcb_net_min_width_um(elec,nid);if trk_w<300 {trk_w=300;}
                puppy_ar_via_dims(ctx,trk_w,vd_p,vdr_p);
                let via_d=load64(vd_p);let via_dr=load64(vdr_p);
                let mdr=load64(ctx+408);if mdr<150 {mdr=150;}
                let evd=via_d;let evdr=via_dr;
                let cvd=mdr+200;if cvd<350 {cvd=350;}
                if cvd<evd {evd=cvd;evdr=mdr;}
                let pi=0;
                while pi<pc {
                    if !load8(pad_stitched+pi) && load8(phz+pi) {
                        let wp=cg_at(pads,pi);
                        let lmask=load64(wp+40);
                        if !(lmask&zl) && m_eq(load64(wp+56),nid) {
                            let px=load64(wp);let py=load64(wp+8);
                            if puppy_pcb_pt_in_zone(zn,px,py) {
                                // Find top-6 closest routed connections within 2.6 mm of (px, py)
                                let cands=m_take(48);let cand_d=m_take(48);let ncand=0;
                                let sbuf=load64(ctx+72);let sc=load64(ctx+80);let si=0;
                                while si<sc {
                                    let sg=sbuf+si*80;let cid=load64(sg+56);
                                    if cid>=0 && (!conn_ok || load64(conn_ok+cid*8)) {
                                        let sx0=load64(sg);let sy0=load64(sg+8);
                                        let sx1=load64(sg+16);let sy1=load64(sg+24);
                                        if puppy_ar_max(sx0,sx1)>=px-2600 && puppy_ar_min(sx0,sx1)<=px+2600
                                            && puppy_ar_max(sy0,sy1)>=py-2600 && puppy_ar_min(sy0,sy1)<=py+2600 {
                                            let d2=puppy_pcb_seg_pt_dist2(px,py,sx0,sy0,sx1,sy1);
                                            if d2<=6760000 {
                                                let fk=-1;let k=0;
                                                while k<ncand {if load64(cands+k*8)==cid {fk=k;}k=k+1;}
                                                if fk>=0 {if d2<load64(cand_d+fk*8) {store64(cand_d+fk*8,d2);}}
                                                else if ncand<6 {store64(cands+ncand*8,cid);store64(cand_d+ncand*8,d2);ncand=ncand+1;}
                                                else {
                                                    let wk=0;k=1;while k<6 {if load64(cand_d+k*8)>load64(cand_d+wk*8) {wk=k;}k=k+1;}
                                                    if d2<load64(cand_d+wk*8) {store64(cands+wk*8,cid);store64(cand_d+wk*8,d2);}
                                                }
                                            }
                                        }
                                    }
                                    si=si+1;
                                }
                                let i=1;
                                while i<ncand {
                                    let tc=load64(cands+i*8);let td=load64(cand_d+i*8);let j=i-1;
                                    while j>=0 && load64(cand_d+j*8)>td {
                                        store64(cands+(j+1)*8,load64(cands+j*8));
                                        store64(cand_d+(j+1)*8,load64(cand_d+j*8));
                                        j=j-1;
                                    }
                                    store64(cands+(j+1)*8,tc);store64(cand_d+(j+1)*8,td);
                                    i=i+1;
                                }
                                let resolved=0;let bk=0;
                                while bk<ncand && !resolved {
                                    let bi=load64(cands+bk*8);
                                    let snap_sc=load64(ctx+80);let snap_vc=load64(ctx+104);
                                    let snap_s=puppy_ar_alloc(puppy_ar_max(snap_sc,1)*80);
                                    let snap_v=puppy_ar_alloc(puppy_ar_max(snap_vc,1)*72);
                                    if snap_sc>0 {m_copy(snap_s,load64(ctx+72),snap_sc*80);}
                                    if snap_vc>0 {m_copy(snap_v,load64(ctx+96),snap_vc*72);}
                                    puppy_ar_remove_conn_copper(ctx,bi);
                                    let st_ok=0;
                                    if puppy_ar_via_clear(ctx,nid_i,zclr,px,py,evd,0) {
                                        puppy_ar_push_via(ctx,px,py,evd,evdr,nid,nid_i,zclr,-1);st_ok=1;
                                    }else {
                                        st_ok=puppy_ar_route_pad_to_zone(ctx,pi,zn,nid,nid_i,zclr,trk_w,evd,evdr);
                                    }
                                    if st_ok && puppy_ar_route_connection_ex(ctx,bi,1) {
                                        store8(pad_stitched+pi,1);resolved=1;
                                    }else {
                                        store64(ctx+80,snap_sc);store64(ctx+104,snap_vc);
                                        if snap_sc>0 {m_copy(load64(ctx+72),snap_s,snap_sc*80);}
                                        if snap_vc>0 {m_copy(load64(ctx+96),snap_v,snap_vc*72);}
                                    }
                                    puppy_ar_free(snap_s,puppy_ar_max(snap_sc,1)*80);
                                    puppy_ar_free(snap_v,puppy_ar_max(snap_vc,1)*72);
                                    bk=bk+1;
                                }
                                if !resolved && ncand>=2 {
                                    let pa_z=m_take(24);let pb_z=m_take(24);
                                    store64(pa_z,0);store64(pb_z,1);
                                    store64(pa_z+8,0);store64(pb_z+8,2);
                                    store64(pa_z+16,1);store64(pb_z+16,2);
                                    let npz=1;if ncand>=3 {npz=3;}
                                    let pkz=0;
                                    while pkz<npz && !resolved {
                                        let b1=load64(cands+load64(pa_z+pkz*8)*8);
                                        let b2=load64(cands+load64(pb_z+pkz*8)*8);
                                        let snap_sc=load64(ctx+80);let snap_vc=load64(ctx+104);
                                        let snap_s=puppy_ar_alloc(puppy_ar_max(snap_sc,1)*80);
                                        let snap_v=puppy_ar_alloc(puppy_ar_max(snap_vc,1)*72);
                                        if snap_sc>0 {m_copy(snap_s,load64(ctx+72),snap_sc*80);}
                                        if snap_vc>0 {m_copy(snap_v,load64(ctx+96),snap_vc*72);}
                                        puppy_ar_remove_conn_copper(ctx,b1);
                                        puppy_ar_remove_conn_copper(ctx,b2);
                                        let st_ok=0;
                                        if puppy_ar_via_clear(ctx,nid_i,zclr,px,py,evd,0) {
                                            puppy_ar_push_via(ctx,px,py,evd,evdr,nid,nid_i,zclr,-1);st_ok=1;
                                        }else {
                                            st_ok=puppy_ar_route_pad_to_zone(ctx,pi,zn,nid,nid_i,zclr,trk_w,evd,evdr);
                                        }
                                        if st_ok && puppy_ar_route_connection_ex(ctx,b1,1) && puppy_ar_route_connection_ex(ctx,b2,1) {
                                            store8(pad_stitched+pi,1);resolved=1;
                                        }else {
                                            store64(ctx+80,snap_sc);store64(ctx+104,snap_vc);
                                            if snap_sc>0 {m_copy(load64(ctx+72),snap_s,snap_sc*80);}
                                            if snap_vc>0 {m_copy(load64(ctx+96),snap_v,snap_vc*72);}
                                        }
                                        puppy_ar_free(snap_s,puppy_ar_max(snap_sc,1)*80);
                                        puppy_ar_free(snap_v,puppy_ar_max(snap_vc,1)*72);
                                        pkz=pkz+1;
                                    }
                                }
                            }
                        }
                    }
                    pi=pi+1;
                }
            }
            zn=load64(zn+24);
        }
    }
    if mode==1 {
        let unstitched=0;let pi=0;
        while pi<pc {
            if load8(phz+pi) && !load8(pad_stitched+pi) {unstitched=unstitched+1;}
            pi=pi+1;
        }
        store64(ctx+440,unstitched);
    }
    puppy_ar_free(pad_stitched,pc);
    return 1;
}

fn puppy_ar_seed_fixed_and_decompose(ctx,preserve_existing) {
    cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
    let board=load64(ctx+8);let elec=load64(ctx);let bclr=load64(ctx+32);
    let xy=m_take(16);let xy2=m_take(16);

    if preserve_existing {
        let tr=pc_first(j_get(board,"tracks"));
        while tr {
            if puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
                let lm=puppy_pcb_layer_bit(j_string(tr,"layer"));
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

    puppy_ar_stitch_zones(ctx,0);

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
        store64(nl+iv*8,15);store64(nn+iv*8,load64(vp+40));store64(nni+iv*8,load64(vp+56));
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
        let zl=puppy_pcb_layer_bit(j_string(zn,"layer"));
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
            let phz=load64(ctx+432);
            let has_zone_anchor=0;
            let pj=pi;
            while pj<pc {
                if load64(nni+pj*8)==nid_i {
                    if load8(phz+pj) {has_zone_anchor=1;}
                    cg_push(npads,pj+1);
                }
                pj=pj+1;
            }
            if has_zone_anchor {
                let filt=cg_array();
                let np0=cg_count(npads);let fi=0;
                while fi<np0 {
                    let p_idx=cg_at(npads,fi)-1;
                    if !load8(phz+p_idx) || (load64(pflat+p_idx*64+32)&3)==3 {cg_push(filt,p_idx+1);}
                    fi=fi+1;
                }
                if cg_count(filt)>=2 {npads=filt;}
            }
            let np=cg_count(npads);
            if np>=2 {
                let trk_w=puppy_pcb_net_min_width_um(elec,nid);if trk_w<300 {trk_w=300;}
                let clr_um=load64(pflat+pi*64+48);
                let vd_p=m_take(16);puppy_ar_via_dims(ctx,trk_w,vd_p,vd_p+8);
                let via_d=load64(vd_p);let via_dr=load64(vd_p+8);

                // Seed MST from first pad's connected component (or seeded start pad)
                let connected=puppy_ar_alloc(np*8);
                let start_m=0;
                if load64(ctx+368) {start_m=puppy_ar_rng_next(ctx)%np;}
                let r0=puppy_pcb_find_root(parent,cg_at(npads,start_m)-1);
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
                                    if best_u<0 || d2<best_d2 || (d2==best_d2 && load64(ctx+368) && (puppy_ar_rng_next(ctx)&1)) {best_u=u;best_v=v;best_d2=d2;}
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

    // Insertion sort connections (fine-pitch first, then shortest-first when seed==0 or seeded jitter when seed!=0), re-indexing conn_id
    let rseed=load64(ctx+368);
    let pmeta_s=load64(ctx+416);
    if cc>1 {
        let keys=puppy_ar_alloc(cc*8);
        i=0;
        while i<cc {
            let cp_i=conns+i*80;
            let pa_i=load64(cp_i+8);let pb_i=load64(cp_i+16);
            let is_fine=(load64(ctx+392)>=4 && (load64(pmeta_s+pa_i*32+8)<650 || load64(pmeta_s+pb_i*32+8)<650));
            let is_diff=0;
            if load64(ctx+392)<4 {
                let dn=puppy_netlist_find_net(elec,load64(cp_i));
                if dn {
                    let nnm=j_string(dn,"name");let nnl=m_len(nnm);
                    if (nnl>3 && (m_eq(m_slice(nnm+nnl-3,3),"_DP") || m_eq(m_slice(nnm+nnl-3,3),"_DM")))
                        || (nnl>2 && (m_eq(m_slice(nnm+nnl-2,2),"_P") || m_eq(m_slice(nnm+nnl-2,2),"_N"))) {
                        is_diff=1;
                    }
                }
            }
            let tier=10000000;if is_fine || is_diff {tier=0;}
            let d=load64(cp_i+64);
            let kv=tier+d;
            if rseed {
                if (rseed%3)==2 {
                    kv=tier-d+(puppy_ar_rng_next(ctx)%(d/2+12000));
                }else {
                    kv=tier+d+(puppy_ar_rng_next(ctx)%((d*3)/4+18000));
                }
            }
            store64(keys+i*8,kv);
            i=i+1;
        }
        i=1;
        while i<cc {
            let tmp=m_take(80);m_copy(tmp,conns+i*80,80);
            let kv=load64(keys+i*8);
            let j=i-1;
            while j>=0 && load64(keys+j*8)>kv {
                m_copy(conns+(j+1)*80,conns+j*80,80);
                store64(keys+(j+1)*8,load64(keys+j*8));
                j=j-1;
            }
            m_copy(conns+(j+1)*80,tmp,80);
            store64(keys+(j+1)*8,kv);
            i=i+1;
        }
        puppy_ar_free(keys,cc*8);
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
    let all_lm=load64(ctx+400);
    let nl_cnt=load64(ctx+392);
    let li=0;
    while li<lcnt {
        let lp=leaves+li*32;
        let x0=load64(lp);let y0=load64(lp+8);let x1=load64(lp+16);let y1=load64(lp+24);
        let cx=(x0+x1)/2;let cy=(y0+y1)/2;
        let az=all_lm;let blocked=0;let hi=0;
        while hi<hc && !blocked {
            let dr=cg_at(holes,hi);
            let r=load64(dr+16)+bclr+150;
            let dx=cx-load64(dr);let dy=cy-load64(dr+8);
            if dx*dx+dy*dy<r*r {blocked=1;}
            hi=hi+1;
        }
        if blocked {az=0;}
        let md=puppy_ar_min(x1-x0,y1-y0);
        let cap_x100=((md*100)/750)*nl_cnt/2;if cap_x100<100 {cap_x100=100;}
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

    let nlay=load64(ctx+392);
    let gnode=nodes+gn*80;
    let gx=load64(gnode+32);let gy=load64(gnode+40);
    let S=ncnt*nlay;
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
    let rseed=load64(ctx+368);
    let lay_i=0;
    while lay_i<nlay {
        let lay=lay_i;
        if rseed {lay=(lay_i+rseed+ci)%nlay;}
        if slm&(1<<lay) {
            let st=sn*nlay+lay;
            store64(g_buf+st*8,0);
            puppy_ar_heap_push(heap_buf,hcnt,h0,st);
        }
        lay_i=lay_i+1;
    }

    let cur_ptr=m_take(8);let found=-1;
    while load64(hcnt)>0 {
        puppy_ar_heap_pop(heap_buf,hcnt,cur_ptr);
        let cur=load64(cur_ptr);
        if !load8(cl_buf+cur) {
            store8(cl_buf+cur,1);
            let cu=cur/nlay;let cl=cur%nlay;
            if cu==gn && (glm&(1<<cl)) {found=cur;store64(hcnt,0);}
            else {
                let cg=load64(g_buf+cur*8);
                let cnode=nodes+cu*80;
                let caz=load64(cnode+48);
                // Via transition within node to any other allowed layer
                let nl2=0;
                while nl2<nlay {
                    if nl2!=cl && (caz&(1<<nl2)) {
                        let vcost=6000+load64(nhist+cu*8)/2;
                        if rseed {vcost=5200+((rseed*409)%1800)+load64(nhist+cu*8)/2;}
                        if nlay==4 {
                            if nl2==1 {vcost=vcost+120;}
                            else if nl2==3 {vcost=vcost+220;}
                            else if nl2==2 {vcost=vcost+520;}
                        }
                        if cu==sn || cu==gn {vcost=0;}
                        let ns=cu*nlay+nl2;
                        if !load8(cl_buf+ns) && cg+vcost<load64(g_buf+ns*8) {
                            store64(g_buf+ns*8,cg+vcost);store64(ps_buf+ns*8,cur);store64(pe_buf+ns*8,-1);
                            let dx=gx-load64(cnode+32);let dy=gy-load64(cnode+40);
                            if load64(hcnt)<heap_cap {puppy_ar_heap_push(heap_buf,hcnt,cg+vcost+puppy_pcb_isqrt(dx*dx+dy*dy),ns);}
                        }
                    }
                    nl2=nl2+1;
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
                            if nlay==4 && cl==2 {pen=pen+180;}
                            let j_cost=0;
                            if rseed {
                                j_cost=(((ei*2654435761)^(rseed*0x4f1bbcdcbfa54005)^(ci*40503))&255)*8;
                                if cl==(rseed%nlay) {j_cost=j_cost+250;}
                            }
                            let ns=nv*nlay+cl;
                            let ng=cg+step+pen+j_cost;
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
        let cu=st/nlay;let cl=st%nlay;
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

    let nlay=load64(ctx+392);
    let ncnt=load64(ctx+152);let S=ncnt*nlay;let heap_cap=S*4+64;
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
    let nlay=load64(ctx+392);
    let cross_slots=ecnt*nlay;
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
                let slot=ei*nlay+load64(pl+k*8);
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
                    let slot=ei*nlay+load64(pl+k*8);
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
            let ei=sl/nlay;let ep=edges+ei*80;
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
            let lb=la;if !(load64(wp_b+40)&(1<<lb)) {lb=1-la;if !(load64(wp_b+40)&(1<<lb)) {lb=0;}}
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
    let pflat=load64(ctx+352);let pmeta=load64(ctx+416);
    let pa=load64(cp+8);let pb=load64(cp+16);
    if load64(ctx+392)>=4 && (load64(pmeta+pa*32+8)<=550 || load64(pmeta+pb*32+8)<=550) {return 0;}
    let slm=load64(pflat+pa*64+32);
    let glm=load64(pflat+pb*64+32);
    let start_w=trk_w;let ew_a=load64(pmeta+pa*32);
    if ew_a>0 && ew_a<start_w {start_w=ew_a;}
    else if load64(pmeta+pa*32+8)<600 && start_w>200 {start_w=200;}
    let end_w=trk_w;let ew_b=load64(pmeta+pb*32);
    if ew_b>0 && ew_b<end_w {end_w=ew_b;}
    else if load64(pmeta+pb*32+8)<600 && end_w>200 {end_w=200;}

    let saved_sc=load64(ctx+80);let saved_vc=load64(ctx+104);
    let tmp=m_take(64);
    let cur_x=load64(wx);let cur_y=load64(wy);let cur_l=load64(wl);
    if !(slm&(1<<cur_l)) {
        cur_l=0;if !(slm&1) {cur_l=1;}
    }

    let i=1;
    while i<wn {
        let tx=load64(wx+i*8);let ty=load64(wy+i*8);let tl=load64(wl+i*8);
        let lm=1<<cur_l;
        if tl==cur_l {
            // Greedy skip forward on same layer
            let best_j=i;
            let j=puppy_ar_min(wn-1,i+3);
            let seg_w=trk_w;
            if i==1 && start_w<seg_w {
                let d2s=(load64(wx+8)-cur_x)*(load64(wx+8)-cur_x)+(load64(wy+8)-cur_y)*(load64(wy+8)-cur_y);
                if d2s<=3240000 {seg_w=start_w;}
            }
            while j>i {
                if load64(wl+j*8)==cur_l {
                    let jdx=load64(wx+j*8)-cur_x;let jdy=load64(wy+j*8)-cur_y;
                    let jw=trk_w;
                    if (i==1 || j==wn-1) && jdx*jdx+jdy*jdy<=3240000 {
                        if i==1 && start_w<jw {jw=start_w;}
                        if j==wn-1 && end_w<jw {jw=end_w;}
                    }
                    let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,jw,cur_x,cur_y,load64(wx+j*8),load64(wy+j*8),0,tmp);
                    if nseg>0 && (jw==trk_w || nseg==1) {best_j=j;seg_w=jw;j=i;}
                }
                j=j-1;
            }
            tx=load64(wx+best_j*8);ty=load64(wy+best_j*8);
            if best_j==wn-1 && end_w<seg_w && (tx-cur_x)*(tx-cur_x)+(ty-cur_y)*(ty-cur_y)<=3240000 {
                if puppy_ar_seg_clear(ctx,nid_i,my_clr,lm,cur_x,cur_y,tx,ty,end_w) {seg_w=end_w;}
            }
            let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,seg_w,cur_x,cur_y,tx,ty,0,tmp);
            if !nseg || (seg_w<trk_w && nseg!=1) {
                store64(ctx+80,saved_sc);store64(ctx+104,saved_vc);
                return 0;
            }
            let s=0;
            while s<nseg {
                puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),seg_w,lm,nid,nid_i,my_clr,ci);
                s=s+1;
            }
            cur_x=tx;cur_y=ty;i=best_j+1;
        }else {
            // Layer transition via needed around (tx, ty)
            let is_end_tht=(i==wn-1 && (glm&3)==3);
            if is_end_tht {
                let seg_w=trk_w;
                if i==1 && start_w<seg_w && (tx-cur_x)*(tx-cur_x)+(ty-cur_y)*(ty-cur_y)<=3240000 {
                    if puppy_ar_seg_clear(ctx,nid_i,my_clr,lm,cur_x,cur_y,tx,ty,start_w) {seg_w=start_w;}
                }
                let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,seg_w,cur_x,cur_y,tx,ty,0,tmp);
                if !nseg {
                    store64(ctx+80,saved_sc);store64(ctx+104,saved_vc);
                    return 0;
                }
                let s=0;
                while s<nseg {
                    puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),seg_w,lm,nid,nid_i,my_clr,ci);
                    s=s+1;
                }
                cur_x=tx;cur_y=ty;cur_l=tl;i=i+1;
            }else {
                let seg_w=trk_w;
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
                            let nseg=1;let use_w=trk_w;
                            if vx!=cur_x || vy!=cur_y {
                                nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,cur_x,cur_y,vx,vy,0,tmp);
                                if !nseg && i==1 && start_w<trk_w && (vx-cur_x)*(vx-cur_x)+(vy-cur_y)*(vy-cur_y)<=3240000
                                    && puppy_ar_seg_clear(ctx,nid_i,my_clr,lm,cur_x,cur_y,vx,vy,start_w) {
                                    store64(tmp,cur_x);store64(tmp+8,cur_y);store64(tmp+16,vx);store64(tmp+24,vy);
                                    nseg=1;use_w=start_w;
                                }
                            }else {nseg=-1;}
                            if nseg!=0 {
                                if nseg>0 {
                                    let s=0;
                                    while s<nseg {
                                        puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),use_w,lm,nid,nid_i,my_clr,ci);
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
    let pmeta=load64(ctx+416);
    let fpa=pflat+pa*64;let fpb=pflat+pb*64;
    let ax=load64(fpa);let ay=load64(fpa+8);let slm=load64(fpa+32);
    let hw_a=load64(fpa+16);let hh_a=load64(fpa+24);
    let bx=load64(fpb);let by=load64(fpb+8);let glm=load64(fpb+32);
    let hw_b=load64(fpb+16);let hh_b=load64(fpb+24);
    let min_fd_a=load64(pmeta+pa*32+8);
    let min_fd_b=load64(pmeta+pb*32+8);
    let neck_ok_a=((slm&3)!=3 && (puppy_ar_min(hw_a,hh_a)*2<trk_w || min_fd_a<=trk_w+my_clr+180));
    let neck_ok_b=((glm&3)!=3 && (puppy_ar_min(hw_b,hh_b)*2<trk_w || min_fd_b<=trk_w+my_clr+180));
    let start_w=trk_w;let ew_a=load64(pmeta+pa*32);
    if neck_ok_a {
        if ew_a>0 && ew_a<start_w {start_w=ew_a;}
        else if min_fd_a<600 && start_w>200 {start_w=200;}
    }
    let end_w=trk_w;let ew_b=load64(pmeta+pb*32);
    if neck_ok_b {
        if ew_b>0 && ew_b<end_w {end_w=ew_b;}
        else if min_fd_b<600 && end_w>200 {end_w=200;}
    }
    let stub_w=puppy_ar_min(start_w,end_w);
    let near_fp_a=(start_w<trk_w || min_fd_a<750);
    let near_fp_b=(end_w<trk_w || min_fd_b<750);
    let evd=via_d;let evdr=via_dr;
    if near_fp_a || near_fp_b || load64(ctx+424) {
        let md_r=load64(ctx+408);if md_r<150 {md_r=150;}
        let c_vd=md_r+200;if c_vd<350 {c_vd=350;}
        if c_vd<evd {evd=c_vd;evdr=md_r;}
    }
    let esc_dx_a=load64(pmeta+pa*32+16);let esc_dy_a=load64(pmeta+pa*32+24);
    let esc_dx_b=load64(pmeta+pb*32+16);let esc_dy_b=load64(pmeta+pb*32+24);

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
            store64(vx_a+nv*8,load64(vp));store64(vy_a+nv*8,load64(vp+8));store64(vl_a+nv*8,15);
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
            let zl=puppy_pcb_layer_bit(j_string(zn,"layer"));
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
        t=hw_a;hw_a=hw_b;hw_b=t;
        t=hh_a;hh_a=hh_b;hh_b=t;
        t=start_w;start_w=end_w;end_w=t;
        t=min_fd_a;min_fd_a=min_fd_b;min_fd_b=t;
        t=near_fp_a;near_fp_a=near_fp_b;near_fp_b=t;
        t=esc_dx_a;esc_dx_a=esc_dx_b;esc_dx_b=t;
        t=esc_dy_a;esc_dy_a=esc_dy_b;esc_dy_b=t;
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
    let nlay=load64(ctx+392);
    let all_lm=load64(ctx+400);
    let common_lm=slm&glm;let tmp=m_take(64);
    let h_num=1;let h_den=1;if nlay>=4 {h_num=5;h_den=4;if full_board {h_num=3;h_den=2;}}
    let force_a=(nlay>=4 && min_fd_a<=550 && start_w<trk_w);
    let force_b=(nlay>=4 && min_fd_b<=550 && end_w<trk_w);
    let ab_d2=(bx-ax)*(bx-ax)+(by-ay)*(by-ay);
    let lay=0;
    while lay<nlay {
        if common_lm&(1<<lay) {
            let nseg=0;let qw=trk_w;
            if !force_a && !force_b {
                nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<lay,trk_w,ax,ay,bx,by,0,tmp);
            }
            let qw_try=trk_w;
            if start_w<qw_try && (slm&(1<<lay)) {qw_try=start_w;}
            if end_w<qw_try && (glm&(1<<lay)) {qw_try=end_w;}
            if !nseg && qw_try<trk_w && ab_d2<=3240000 && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<lay,ax,ay,bx,by,qw_try) {
                store64(tmp,ax);store64(tmp+8,ay);store64(tmp+16,bx);store64(tmp+24,by);nseg=1;qw=qw_try;
            }
            if nseg>0 {
                let s=0;
                while s<nseg {
                    puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),qw,1<<lay,nid,nid_i,my_clr,ci);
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
                    best_lay=1;
                    let l2=0;while l2<nlay {if clm&(1<<l2) {best_lay=1<<l2;l2=nlay;}l2=l2+1;}
                }
            }
            si2=si2+1;
        }
        if best_i>=0 {
            let sp=same_pts+best_i*24;
            let nseg=0;let qw=trk_w;
            if !force_a && !force_b {
                nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,best_lay,trk_w,ax,ay,load64(sp),load64(sp+8),0,tmp);
            }
            if !nseg && start_w<trk_w && (slm&best_lay) && best_d2<=3240000 && puppy_ar_seg_clear(ctx,nid_i,my_clr,best_lay,ax,ay,load64(sp),load64(sp+8),start_w) {
                store64(tmp,ax);store64(tmp+8,ay);store64(tmp+16,load64(sp));store64(tmp+24,load64(sp+8));nseg=1;qw=start_w;
            }
            if nseg>0 {
                let s=0;
                while s<nseg {
                    puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),qw,best_lay,nid,nid_i,my_clr,ci);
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

    let g_budget=3400;if full_board {g_budget=8500;}
    let nx=(gx1-gx0)/step_um+1;let ny=(gy1-gy0)/step_um+1;
    while nx*ny>g_budget && step_um<1400 {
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

    // Rasterize obstacle clearances onto flags (bits 0..3=F/B/In1/In2 clear, bit 4 (16)=via clear, bit 5 (32)=near corridor)
    let flags=puppy_ar_alloc(G);
    let htw=trk_w/2;let vr=via_d/2;let evr=evd/2;
    let trk_margin=bclr+htw+25;let via_margin=bclr+vr+25;
    let cy=0;
    while cy<ny {
        let y=gy0+cy*step_um;
        let cx=0;
        while cx<nx {
            let x=gx0+cx*step_um;
            let fl=all_lm|16;
            if x<trk_margin || x>bw-trk_margin || y<trk_margin || y>bh-trk_margin {fl=0;}
            else if x<via_margin || x>bw-via_margin || y<via_margin || y>bh-via_margin {fl=all_lm;}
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
                if d2<md_t2 {fl=fl&(255-all_lm);}
                if d2<md_v2 {fl=fl&(255-16);}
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
            let md_via=vr+req+15;let md_evia=evr+req+15;
            let md_m=puppy_ar_max(md_rect,md_via);
            if wpx+hw+md_m>=ex0 && wpx-hw-md_m<=ex1 && wpy+hh+md_m>=ey0 && wpy-hh-md_m<=ey1 {
                store64(loc_pads+loc_pc*8,pi);loc_pc=loc_pc+1;
                let ix0=puppy_ar_clamp((wpx-hw-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((wpx+hw+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((wpy-hh-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((wpy+hh+md_m-gy0)/step_um+1,0,ny-1);
                let mr2=md_rect*md_rect;let mc2=md_ctr*md_ctr;let mv2=md_via*md_via;let mev2=md_evia*md_evia;
                let sa_p2=(start_w/2+50)*(start_w/2+50);
                let sa_d=start_w/2+load64(fp+56)+req-100;if sa_d<100 {sa_d=100;}
                let sa_c2=sa_d*sa_d;
                let sb_p2=(end_w/2+50)*(end_w/2+50);
                let sb_d=end_w/2+load64(fp+56)+req-100;if sb_d<100 {sb_d=100;}
                let sb_c2=sb_d*sb_d;
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;
                    let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;
                        let cell=iy*nx+ix;let fl=load8(flags+cell);
                        if fl {
                            let d2r=puppy_ar_pt_rect_dist2(wpx,wpy,hw,hh,x,y);
                            let d2c=(x-wpx)*(x-wpx)+(y-wpy)*(y-wpy);
                            let blk_m=plm&all_lm;
                            if d2r<mr2 || d2c<mc2 {
                                if start_w<trk_w && (x-ax)*(x-ax)+(y-ay)*(y-ay)<=4840000 && d2r>=sa_p2 && d2c>=sa_c2 {blk_m=blk_m&(255-(slm&all_lm));}
                                if end_w<trk_w && (x-bx)*(x-bx)+(y-by)*(y-by)<=4840000 && d2r>=sb_p2 && d2c>=sb_c2 {blk_m=blk_m&(255-(glm&all_lm));}
                                fl=fl&(255-blk_m);
                            }
                            let u_mv2=mv2;
                            if (near_fp_a && (x-ax)*(x-ax)+(y-ay)*(y-ay)<=6250000) || (near_fp_b && (x-bx)*(x-bx)+(y-by)*(y-by)<=6250000) {u_mv2=mev2;}
                            if d2r<u_mv2 {fl=fl&(255-16);}
                            store8(flags+cell,fl);
                        }
                        ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
        }else if (plm&3)!=3 {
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
                        if (fl&16) && puppy_ar_pt_rect_dist2(wpx,wpy,hw,hh,x,y)<mo2 {
                            store8(flags+cell,fl&(255-16));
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
            let md_trk=(trk_w+sw)/2+req+25;let md_via=vr+sw/2+req+10;let md_evia=evr+sw/2+req+10;
            let md_sa=(start_w+sw)/2+req+10;if start_w<=200 && sw<=200 {md_sa=(start_w+sw)/2+req;}
            let md_sb=(end_w+sw)/2+req+10;if end_w<=200 && sw<=200 {md_sb=(end_w+sw)/2+req;}
            let md_m=puppy_ar_max(md_trk,md_via);
            let smnx=sax;if sbx<smnx {smnx=sbx;}let smxx=sax;if sbx>smxx {smxx=sbx;}
            let smny=say;if sby<smny {smny=sby;}let smxy=say;if sby>smxy {smxy=sby;}
            if smxx+md_m>=ex0 && smnx-md_m<=ex1 && smxy+md_m>=ey0 && smny-md_m<=ey1 {
                store64(loc_segs+loc_sc*8,si);loc_sc=loc_sc+1;
                let ix0=puppy_ar_clamp((smnx-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((smxx+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((smny-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((smxy+md_m-gy0)/step_um+1,0,ny-1);
                let mt2=md_trk*md_trk;let mv2=md_via*md_via;let mev2=md_evia*md_evia;
                let msa2=md_sa*md_sa;let msb2=md_sb*md_sb;
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;
                    let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;
                        let cell=iy*nx+ix;let fl=load8(flags+cell);
                        if fl {
                            let d2=puppy_pcb_seg_pt_dist2(x,y,sax,say,sbx,sby);
                            let blk_m=sl&all_lm;
                            if d2<mt2 {
                                if start_w<trk_w && (x-ax)*(x-ax)+(y-ay)*(y-ay)<=4840000 && d2>=msa2 {blk_m=blk_m&(255-(slm&all_lm));}
                                if end_w<trk_w && (x-bx)*(x-bx)+(y-by)*(y-by)<=4840000 && d2>=msb2 {blk_m=blk_m&(255-(glm&all_lm));}
                                fl=fl&(255-blk_m);
                            }
                            let u_mv2=mv2;
                            if (near_fp_a && (x-ax)*(x-ax)+(y-ay)*(y-ay)<=6250000) || (near_fp_b && (x-bx)*(x-bx)+(y-by)*(y-by)<=6250000) {u_mv2=mev2;}
                            if d2<u_mv2 {fl=fl&(255-16);}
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
            let md_trk=htw+vr_o+req+25;let md_via=vr+vr_o+req+10;let md_evia=evr+vr_o+req+10;
            let md_sa=start_w/2+vr_o+req+15;let md_sb=end_w/2+vr_o+req+15;
            let md_m=puppy_ar_max(md_trk,md_via);
            if vx+md_m>=ex0 && vx-md_m<=ex1 && vy+md_m>=ey0 && vy-md_m<=ey1 {
                store64(loc_vias+loc_vc*8,vi);loc_vc=loc_vc+1;
                let ix0=puppy_ar_clamp((vx-md_m-gx0)/step_um,0,nx-1);
                let ix1=puppy_ar_clamp((vx+md_m-gx0)/step_um+1,0,nx-1);
                let iy0=puppy_ar_clamp((vy-md_m-gy0)/step_um,0,ny-1);
                let iy1=puppy_ar_clamp((vy+md_m-gy0)/step_um+1,0,ny-1);
                let mt2=md_trk*md_trk;let mv2=md_via*md_via;let mev2=md_evia*md_evia;
                let msa2=md_sa*md_sa;let msb2=md_sb*md_sb;
                let iy=iy0;
                while iy<=iy1 {
                    let y=gy0+iy*step_um;let dy=y-vy;let dy2=dy*dy;
                    let ix=ix0;
                    while ix<=ix1 {
                        let x=gx0+ix*step_um;let dx=x-vx;let d2=dx*dx+dy2;
                        let cell=iy*nx+ix;let fl=load8(flags+cell);
                        if d2<mt2 {
                            let blk_m=all_lm;
                            if start_w<trk_w && (x-ax)*(x-ax)+(y-ay)*(y-ay)<=4840000 && d2>=msa2 {blk_m=blk_m&(255-(slm&all_lm));}
                            if end_w<trk_w && (x-bx)*(x-bx)+(y-by)*(y-by)<=4840000 && d2>=msb2 {blk_m=blk_m&(255-(glm&all_lm));}
                            fl=fl&(255-blk_m);
                        }
                        let u_mv2=mv2;
                        if (near_fp_a && (x-ax)*(x-ax)+(y-ay)*(y-ay)<=6250000) || (near_fp_b && (x-bx)*(x-bx)+(y-by)*(y-by)<=6250000) {u_mv2=mev2;}
                        if d2<u_mv2 {fl=fl&(255-16);}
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
                            store8(flags+cell,load8(flags+cell)|32);
                        }
                        ix=ix+1;
                    }
                    iy=iy+1;
                }
            }
            wi=wi+1;
        }
    }

    let S=G*nlay+2;
    let START_ST=G*nlay;let GOAL_ST=G*nlay+1;
    let INF=0x3fffffffffffffff;
    let g_cost=puppy_ar_alloc(S*8);
    let p_state=puppy_ar_alloc(S*8);
    let p_via=puppy_ar_alloc(S); // 0=direct, 1+orig_lay=via from SMD pad on orig_lay
    let p_sx=puppy_ar_alloc(S*8); // start pad anchor X (0 => ax)
    let p_sy=puppy_ar_alloc(S*8); // start pad anchor Y (0 => ay)
    let p_ex=puppy_ar_alloc(S*8); // intermediate escape point X if 2-step fanout
    let p_ey=puppy_ar_alloc(S*8); // intermediate escape point Y if 2-step fanout
    let p_mx=puppy_ar_alloc(S*8); // optional 2-hop elbow X
    let p_my=puppy_ar_alloc(S*8); // optional 2-hop elbow Y
    let closed=puppy_ar_alloc(S);
    let heap_cap=S*4+64;
    let heap=puppy_ar_alloc(heap_cap*16);
    let hcnt=m_take(8);store64(hcnt,0);
    let i=0;while i<S {store64(g_cost+i*8,INF);store64(p_state+i*8,-1);i=i+1;}

    // Seed states reachable from exact pad_a center (direct + SMD fanout via onto any layer)
    let reach=puppy_ar_max(step_um*3,2400);
    let sx0=puppy_ar_clamp((ax-reach-gx0)/step_um,0,nx-1);
    let sx1=puppy_ar_clamp((ax+reach-gx0)/step_um,0,nx-1);
    let sy0=puppy_ar_clamp((ay-reach-gy0)/step_um,0,ny-1);
    let sy1=puppy_ar_clamp((ay+reach-gy0)/step_um,0,ny-1);
    let seeded_cnt=0;let via_seeded=0;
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
                while l<nlay {
                    if (slm&(1<<l)) && (fl&(1<<l)) {
                        let ok_s=(x==ax && y==ay);
                        if !ok_s && force_a && d2<=3240000 {ok_s=puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<l,ax,ay,x,y,start_w);}
                        if !ok_s && !force_a {
                            ok_s=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<l,trk_w,ax,ay,x,y,1,tmp)>0;
                            if !ok_s && start_w<trk_w && d2<=3240000 && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<l,ax,ay,x,y,start_w) {ok_s=1;}
                        }
                        if ok_s {
                            let st=cell*nlay+l;
                            if d<load64(g_cost+st*8) {
                                store64(g_cost+st*8,d);store64(p_state+st*8,START_ST);
                                let h=puppy_pcb_isqrt((bx-x)*(bx-x)+(by-y)*(by-y));
                                puppy_ar_heap_push(heap,hcnt,d+(h*h_num)/h_den,st);
                                seeded_cnt=seeded_cnt+1;
                            }
                        }
                    }
                    l=l+1;
                }
                // SMD pad fanout + via onto any other clear layer
                if (slm&3)!=3 && (fl&16) && d2<=4840000 {
                    let orig_l=0;if !(slm&1) {orig_l=1;}
                    let ok_v=(x==ax && y==ay);
                    if !ok_v && force_a && d2<=3240000 {ok_v=puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<orig_l,ax,ay,x,y,start_w);}
                    if !ok_v && !force_a {
                        ok_v=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<orig_l,trk_w,ax,ay,x,y,1,tmp)>0;
                        if !ok_v && start_w<trk_w && d2<=3240000 && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<orig_l,ax,ay,x,y,start_w) {ok_v=1;}
                    }
                    if ok_v {
                        let tl=0;
                        while tl<nlay {
                            if tl!=orig_l && (fl&(1<<tl)) {
                                let st=cell*nlay+tl;let cg=d+4200;
                                if tl==2 {cg=cg+100;}
                                if cg<load64(g_cost+st*8) {
                                    store64(g_cost+st*8,cg);store64(p_state+st*8,START_ST);
                                    store8(p_via+st,1+orig_l);
                                    let h=puppy_pcb_isqrt((bx-x)*(bx-x)+(by-y)*(by-y));
                                    puppy_ar_heap_push(heap,hcnt,cg+(h*h_num)/h_den,st);
                                    seeded_cnt=seeded_cnt+1;via_seeded=via_seeded+1;
                                }
                            }
                            tl=tl+1;
                        }
                    }
                }
            }
            ix=ix+1;
        }
        iy=iy+1;
    }

    // Pad-length-aware 8-direction 2-step escape fanout for pad_a (testing center and +-tip along long axis)
    if (near_fp_a || !seeded_cnt || (nlay==4 && !via_seeded)) && (slm&3)!=3 {
        let orig_l=0;if !(slm&1) {orig_l=1;}
        let ol_m=1<<orig_l;
        let plong_a=puppy_ar_max(hw_a,hh_a);
        let tip_a=puppy_ar_min(plong_a-80,400);if tip_a<100 {tip_a=0;}
        let n_anc=1;if tip_a>0 {n_anc=3;}
        let erads=m_take(48);
        store64(erads,750);store64(erads+8,1100);store64(erads+16,1600);
        store64(erads+24,450);store64(erads+32,2200);store64(erads+40,250);
        let anc_i=0;
        while anc_i<n_anc && (seeded_cnt<24 || (nlay==4 && via_seeded<8)) {
            let sax=ax;let say=ay;
            if anc_i==1 {if hh_a>=hw_a {say=ay+tip_a;}else {sax=ax+tip_a;}}
            else if anc_i==2 {if hh_a>=hw_a {say=ay-tip_a;}else {sax=ax-tip_a;}}
            let eri=0;
            while eri<6 && (seeded_cnt<24 || (nlay==4 && via_seeded<8)) {
                let er=load64(erads+eri*8);
                if !(start_w<trk_w && er>2400) {
                    let edir=0;
                    while edir<9 && (seeded_cnt<24 || (nlay==4 && via_seeded<8)) {
                        let eax=sax;let eay=say;let d45=(er*707)/1000;
                        if edir==8 {eax=sax+(esc_dx_a*er)/1000;eay=say+(esc_dy_a*er)/1000;}
                        else if hh_a>=hw_a {
                            if edir==0 {eay=say+er;}else if edir==1 {eay=say-er;}
                            else if edir==2 {eax=sax+er;}else if edir==3 {eax=sax-er;}
                            else if edir==4 {eax=sax+d45;eay=say+d45;}else if edir==5 {eax=sax-d45;eay=say+d45;}
                            else if edir==6 {eax=sax+d45;eay=say-d45;}else {eax=sax-d45;eay=say-d45;}
                        }else {
                            if edir==0 {eax=sax+er;}else if edir==1 {eax=sax-er;}
                            else if edir==2 {eay=say+er;}else if edir==3 {eay=say-er;}
                            else if edir==4 {eax=sax+d45;eay=say+d45;}else if edir==5 {eax=sax-d45;eay=say+d45;}
                            else if edir==6 {eax=sax+d45;eay=say-d45;}else {eax=sax-d45;eay=say-d45;}
                        }
                        if puppy_ar_seg_clear(ctx,nid_i,my_clr,ol_m,sax,say,eax,eay,start_w) {
                            let icx0=puppy_ar_clamp((eax-gx0+step_um/2)/step_um,0,nx-1);
                            let icy0=puppy_ar_clamp((eay-gy0+step_um/2)/step_um,0,ny-1);
                            let via_ok=puppy_ar_via_clear(ctx,nid_i,my_clr,eax,eay,evd,1);
                            let oy=-1;
                            while oy<=1 {
                                let nyc=icy0+oy;
                                if nyc>=0 && nyc<ny {
                                    let ox=-1;
                                    while ox<=1 {
                                        let nxc=icx0+ox;
                                        if nxc>=0 && nxc<nx {
                                            let cell=nyc*nx+nxc;let fl=load8(flags+cell);
                                            let gx_c=gx0+nxc*step_um;let gy_c=gy0+nyc*step_um;
                                            let sd=puppy_pcb_isqrt((gx_c-eax)*(gx_c-eax)+(gy_c-eay)*(gy_c-eay));
                                            let seg_w_c=trk_w;
                                            if start_w<trk_w && (eax-ax)*(eax-ax)+(eay-ay)*(eay-ay)<=4840000
                                                && (gx_c-ax)*(gx_c-ax)+(gy_c-ay)*(gy_c-ay)<=4840000 {seg_w_c=start_w;}
                                            if (fl&ol_m) && puppy_ar_seg_clear(ctx,nid_i,my_clr,ol_m,eax,eay,gx_c,gy_c,seg_w_c) {
                                                let st=cell*nlay+orig_l;let cg=er+sd;
                                                if cg<load64(g_cost+st*8) {
                                                    store64(g_cost+st*8,cg);store64(p_state+st*8,START_ST);
                                                    store64(p_sx+st*8,sax);store64(p_sy+st*8,say);
                                                    store64(p_ex+st*8,eax);store64(p_ey+st*8,eay);
                                                    store64(p_mx+st*8,0);store64(p_my+st*8,0);
                                                    let h=puppy_pcb_isqrt((bx-gx_c)*(bx-gx_c)+(by-gy_c)*(by-gy_c));
                                                    puppy_ar_heap_push(heap,hcnt,cg+(h*h_num)/h_den,st);
                                                    seeded_cnt=seeded_cnt+1;
                                                }
                                            }
                                            if via_ok {
                                                let tl=0;
                                                while tl<nlay {
                                                    if tl!=orig_l && (fl&(1<<tl)) && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<tl,eax,eay,gx_c,gy_c,trk_w) {
                                                        let st=cell*nlay+tl;let cg=er+sd+4200;
                                                        if tl==2 {cg=cg+100;}
                                                        if cg<load64(g_cost+st*8) {
                                                            store64(g_cost+st*8,cg);store64(p_state+st*8,START_ST);
                                                            store8(p_via+st,1+orig_l);
                                                            store64(p_sx+st*8,sax);store64(p_sy+st*8,say);
                                                            store64(p_ex+st*8,eax);store64(p_ey+st*8,eay);
                                                            store64(p_mx+st*8,0);store64(p_my+st*8,0);
                                                            let h=puppy_pcb_isqrt((bx-gx_c)*(bx-gx_c)+(by-gy_c)*(by-gy_c));
                                                            puppy_ar_heap_push(heap,hcnt,cg+(h*h_num)/h_den,st);
                                                            seeded_cnt=seeded_cnt+1;via_seeded=via_seeded+1;
                                                        }
                                                    }
                                                    tl=tl+1;
                                                }
                                            }
                                        }
                                        ox=ox+1;
                                    }
                                }
                                oy=oy+1;
                            }
                        }
                        edir=edir+1;
                    }
                }
                eri=eri+1;
            }
            anc_i=anc_i+1;
        }
        // 2-hop angled fanout when fine-pitch pad needs to step out past neighbors to drop a via
        if near_fp_a && via_seeded<4 && nlay==4 {
            let s1_dists=m_take(16);store64(s1_dists,350);store64(s1_dists+8,650);
            let s2_dists=m_take(24);store64(s2_dists,500);store64(s2_dists+8,900);store64(s2_dists+16,1400);
            let anc2=0;
            while anc2<n_anc && via_seeded<4 {
                let sax=ax;let say=ay;
                if anc2==1 {if hh_a>=hw_a {say=ay+tip_a;}else {sax=ax+tip_a;}}
                else if anc2==2 {if hh_a>=hw_a {say=ay-tip_a;}else {sax=ax-tip_a;}}
                let s1i=0;
                while s1i<2 && via_seeded<4 {
                    let d1=load64(s1_dists+s1i*8);
                    let dir1=0;
                    while dir1<4 && via_seeded<4 {
                        let mx=sax;let my=say;
                        if hh_a>=hw_a {
                            if dir1==0 {my=say+d1;}else if dir1==1 {my=say-d1;}
                            else if dir1==2 {mx=sax+d1;}else {mx=sax-d1;}
                        }else {
                            if dir1==0 {mx=sax+d1;}else if dir1==1 {mx=sax-d1;}
                            else if dir1==2 {my=say+d1;}else {my=say-d1;}
                        }
                        if puppy_ar_seg_clear(ctx,nid_i,my_clr,ol_m,sax,say,mx,my,start_w) {
                            let s2i=0;
                            while s2i<3 && via_seeded<4 {
                                let d2=load64(s2_dists+s2i*8);let d45=(d2*707)/1000;
                                let dir2=0;
                                while dir2<8 && via_seeded<4 {
                                    let eax=mx;let eay=my;
                                    if dir2==0 {eax=mx+d2;}else if dir2==1 {eax=mx-d2;}
                                    else if dir2==2 {eay=my+d2;}else if dir2==3 {eay=my-d2;}
                                    else if dir2==4 {eax=mx+d45;eay=my+d45;}else if dir2==5 {eax=mx-d45;eay=my+d45;}
                                    else if dir2==6 {eax=mx+d45;eay=my-d45;}else {eax=mx-d45;eay=my-d45;}
                                    if (eax-ax)*(eax-ax)+(eay-ay)*(eay-ay)<=5760000
                                        && puppy_ar_seg_clear(ctx,nid_i,my_clr,ol_m,mx,my,eax,eay,start_w)
                                        && puppy_ar_via_clear(ctx,nid_i,my_clr,eax,eay,evd,1) {
                                        let icx0=puppy_ar_clamp((eax-gx0+step_um/2)/step_um,0,nx-1);
                                        let icy0=puppy_ar_clamp((eay-gy0+step_um/2)/step_um,0,ny-1);
                                        let oy=-1;
                                        while oy<=1 {
                                            let nyc=icy0+oy;
                                            if nyc>=0 && nyc<ny {
                                                let ox=-1;
                                                while ox<=1 {
                                                    let nxc=icx0+ox;
                                                    if nxc>=0 && nxc<nx {
                                                        let cell=nyc*nx+nxc;let fl=load8(flags+cell);
                                                        let gx_c=gx0+nxc*step_um;let gy_c=gy0+nyc*step_um;
                                                        let sd=puppy_pcb_isqrt((gx_c-eax)*(gx_c-eax)+(gy_c-eay)*(gy_c-eay));
                                                        let tl=0;
                                                        while tl<nlay {
                                                            if tl!=orig_l && (fl&(1<<tl)) && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<tl,eax,eay,gx_c,gy_c,trk_w) {
                                                                let st=cell*nlay+tl;let cg=d1+d2+sd+4400;
                                                                if tl==2 {cg=cg+100;}
                                                                if cg<load64(g_cost+st*8) {
                                                                    store64(g_cost+st*8,cg);store64(p_state+st*8,START_ST);
                                                                    store8(p_via+st,1+orig_l);
                                                                    store64(p_sx+st*8,sax);store64(p_sy+st*8,say);
                                                                    store64(p_mx+st*8,mx);store64(p_my+st*8,my);
                                                                    store64(p_ex+st*8,eax);store64(p_ey+st*8,eay);
                                                                    let h=puppy_pcb_isqrt((bx-gx_c)*(bx-gx_c)+(by-gy_c)*(by-gy_c));
                                                                    puppy_ar_heap_push(heap,hcnt,cg+(h*h_num)/h_den,st);
                                                                    seeded_cnt=seeded_cnt+1;via_seeded=via_seeded+1;
                                                                }
                                                            }
                                                            tl=tl+1;
                                                        }
                                                    }
                                                    ox=ox+1;
                                                }
                                            }
                                            oy=oy+1;
                                        }
                                    }
                                    dir2=dir2+1;
                                }
                                s2i=s2i+1;
                            }
                        }
                        dir1=dir1+1;
                    }
                    s1i=s1i+1;
                }
                anc2=anc2+1;
            }
        }
    }

    if !seeded_cnt {
        puppy_ar_free(loc_pads,puppy_ar_max(pc,1)*8);
        puppy_ar_free(loc_segs,puppy_ar_max(sc,1)*8);
        puppy_ar_free(loc_vias,puppy_ar_max(vc,1)*8);
        puppy_ar_free(same_pts,128*24);
        puppy_ar_free(flags,G);puppy_ar_free(g_cost,S*8);
        puppy_ar_free(p_state,S*8);puppy_ar_free(p_via,S);
        puppy_ar_free(p_sx,S*8);puppy_ar_free(p_sy,S*8);
        puppy_ar_free(p_ex,S*8);puppy_ar_free(p_ey,S*8);
        puppy_ar_free(p_mx,S*8);puppy_ar_free(p_my,S*8);
        puppy_ar_free(closed,S);puppy_ar_free(heap,heap_cap*16);
        return 0;
    }

    // Precompute pad-length-aware 8-direction goal escape anchors for SMD pad_b (testing center and +-tip)
    let g_esc=m_take(1536); // up to 24 * 64 bytes: [ebx, eby, lay_mask, via_orig_l, gtx, gty, gmx, gmy]
    let g_esc_cnt=0;
    let g_fcu_cnt=0;let g_via_cnt=0;
    if (glm&3)!=3 {
        let g_orig_l=0;if !(glm&1) {g_orig_l=1;}
        let gol_m=1<<g_orig_l;
        let plong_b=puppy_ar_max(hw_b,hh_b);
        let tip_b=puppy_ar_min(plong_b-80,400);if tip_b<100 {tip_b=0;}
        let gn_anc=1;if tip_b>0 {gn_anc=3;}
        let grads=m_take(48);
        store64(grads,750);store64(grads+8,1100);store64(grads+16,1600);
        store64(grads+24,450);store64(grads+32,2200);store64(grads+40,250);
        let ganc=0;
        while ganc<gn_anc && g_esc_cnt<20 && (g_fcu_cnt<6 || (nlay==4 && g_via_cnt<8)) {
            let gtx=bx;let gty=by;
            if ganc==1 {if hh_b>=hw_b {gty=by+tip_b;}else {gtx=bx+tip_b;}}
            else if ganc==2 {if hh_b>=hw_b {gty=by-tip_b;}else {gtx=bx-tip_b;}}
            let gri=0;
            while gri<6 && g_esc_cnt<20 && (g_fcu_cnt<6 || (nlay==4 && g_via_cnt<8)) {
                let gr=load64(grads+gri*8);
                if !(end_w<trk_w && gr>2400) {
                    let gdir=0;
                    while gdir<9 && g_esc_cnt<20 && (g_fcu_cnt<6 || (nlay==4 && g_via_cnt<8)) {
                        let ebx=gtx;let eby=gty;let d45=(gr*707)/1000;
                        if gdir==8 {ebx=gtx+(esc_dx_b*gr)/1000;eby=gty+(esc_dy_b*gr)/1000;}
                        else if hh_b>=hw_b {
                            if gdir==0 {eby=gty+gr;}else if gdir==1 {eby=gty-gr;}
                            else if gdir==2 {ebx=gtx+gr;}else if gdir==3 {ebx=gtx-gr;}
                            else if gdir==4 {ebx=gtx+d45;eby=gty+d45;}else if gdir==5 {ebx=gtx-d45;eby=gty+d45;}
                            else if gdir==6 {ebx=gtx+d45;eby=gty-d45;}else {ebx=gtx-d45;eby=gty-d45;}
                        }else {
                            if gdir==0 {ebx=gtx+gr;}else if gdir==1 {ebx=gtx-gr;}
                            else if gdir==2 {eby=gty+gr;}else if gdir==3 {eby=gty-gr;}
                            else if gdir==4 {ebx=gtx+d45;eby=gty+d45;}else if gdir==5 {ebx=gtx-d45;eby=gty+d45;}
                            else if gdir==6 {ebx=gtx+d45;eby=gty-d45;}else {ebx=gtx-d45;eby=gty-d45;}
                        }
                        if puppy_ar_seg_clear(ctx,nid_i,my_clr,gol_m,ebx,eby,gtx,gty,end_w) {
                            if g_fcu_cnt<6 && g_esc_cnt<20 {
                                let gp=g_esc+g_esc_cnt*64;g_esc_cnt=g_esc_cnt+1;g_fcu_cnt=g_fcu_cnt+1;
                                store64(gp,ebx);store64(gp+8,eby);store64(gp+16,gol_m);store64(gp+24,-1);
                                store64(gp+32,gtx);store64(gp+40,gty);store64(gp+48,0);store64(gp+56,0);
                            }
                            if g_esc_cnt<22 && g_via_cnt<12 && puppy_ar_via_clear(ctx,nid_i,my_clr,ebx,eby,evd,1) {
                                let gp2=g_esc+g_esc_cnt*64;g_esc_cnt=g_esc_cnt+1;g_via_cnt=g_via_cnt+1;
                                store64(gp2,ebx);store64(gp2+8,eby);store64(gp2+16,all_lm-gol_m);store64(gp2+24,g_orig_l);
                                store64(gp2+32,gtx);store64(gp2+40,gty);store64(gp2+48,0);store64(gp2+56,0);
                            }
                        }
                        gdir=gdir+1;
                    }
                }
                gri=gri+1;
            }
            ganc=ganc+1;
        }
        // 2-hop angled goal fanout for fine-pitch pad_b
        if near_fp_b && g_via_cnt<6 && g_esc_cnt<24 && nlay==4 {
            let s1_dists=m_take(16);store64(s1_dists,350);store64(s1_dists+8,650);
            let s2_dists=m_take(24);store64(s2_dists,500);store64(s2_dists+8,900);store64(s2_dists+16,1400);
            let ganc2=0;
            while ganc2<gn_anc && g_via_cnt<6 && g_esc_cnt<24 {
                let gtx=bx;let gty=by;
                if ganc2==1 {if hh_b>=hw_b {gty=by+tip_b;}else {gtx=bx+tip_b;}}
                else if ganc2==2 {if hh_b>=hw_b {gty=by-tip_b;}else {gtx=bx-tip_b;}}
                let s1i=0;
                while s1i<2 && g_via_cnt<6 && g_esc_cnt<24 {
                    let d1=load64(s1_dists+s1i*8);
                    let dir1=0;
                    while dir1<4 && g_via_cnt<6 && g_esc_cnt<24 {
                        let gmx=gtx;let gmy=gty;
                        if hh_b>=hw_b {
                            if dir1==0 {gmy=gty+d1;}else if dir1==1 {gmy=gty-d1;}
                            else if dir1==2 {gmx=gtx+d1;}else {gmx=gtx-d1;}
                        }else {
                            if dir1==0 {gmx=gtx+d1;}else if dir1==1 {gmx=gtx-d1;}
                            else if dir1==2 {gmy=gty+d1;}else {gmy=gty-d1;}
                        }
                        if puppy_ar_seg_clear(ctx,nid_i,my_clr,gol_m,gtx,gty,gmx,gmy,end_w) {
                            let s2i=0;
                            while s2i<3 && g_via_cnt<6 && g_esc_cnt<24 {
                                let d2=load64(s2_dists+s2i*8);let d45=(d2*707)/1000;
                                let dir2=0;
                                while dir2<8 && g_via_cnt<6 && g_esc_cnt<24 {
                                    let ebx=gmx;let eby=gmy;
                                    if dir2==0 {ebx=gmx+d2;}else if dir2==1 {ebx=gmx-d2;}
                                    else if dir2==2 {eby=gmy+d2;}else if dir2==3 {eby=gmy-d2;}
                                    else if dir2==4 {ebx=gmx+d45;eby=gmy+d45;}else if dir2==5 {ebx=gmx-d45;eby=gmy+d45;}
                                    else if dir2==6 {ebx=gmx+d45;eby=gmy-d45;}else {ebx=gmx-d45;eby=gmy-d45;}
                                    if (ebx-bx)*(ebx-bx)+(eby-by)*(eby-by)<=5760000
                                        && puppy_ar_seg_clear(ctx,nid_i,my_clr,gol_m,gmx,gmy,ebx,eby,end_w)
                                        && puppy_ar_via_clear(ctx,nid_i,my_clr,ebx,eby,evd,1) {
                                        let gp2=g_esc+g_esc_cnt*64;g_esc_cnt=g_esc_cnt+1;g_via_cnt=g_via_cnt+1;
                                        store64(gp2,ebx);store64(gp2+8,eby);store64(gp2+16,all_lm-gol_m);store64(gp2+24,g_orig_l);
                                        store64(gp2+32,gtx);store64(gp2+40,gty);store64(gp2+48,gmx);store64(gp2+56,gmy);
                                    }
                                    dir2=dir2+1;
                                }
                                s2i=s2i+1;
                            }
                        }
                        dir1=dir1+1;
                    }
                    s1i=s1i+1;
                }
                ganc2=ganc2+1;
            }
        }
    }

    let diag_step=(step_um*1414)/1000;
    let dxs=m_take(64);let dys=m_take(64);
    store64(dxs,1);store64(dys,0); store64(dxs+8,-1);store64(dys+8,0);
    store64(dxs+16,0);store64(dys+16,1); store64(dxs+24,0);store64(dys+24,-1);
    store64(dxs+32,1);store64(dys+32,1); store64(dxs+40,-1);store64(dys+40,1);
    store64(dxs+48,1);store64(dys+48,-1); store64(dxs+56,-1);store64(dys+56,-1);

    let goal_x=bx;let goal_y=by;let goal_ex=0;let goal_ey=0;let goal_mx=0;let goal_my=0;let goal_via_lay=-1;
    let cur_ptr=m_take(8);let pops=0;let solved=0;
    let greach=puppy_ar_max(step_um*4,3000);
    let max_pops=8000;if full_board {max_pops=20000;}

    while load64(hcnt)>0 && pops<max_pops {
        puppy_ar_heap_pop(heap,hcnt,cur_ptr);
        let cur=load64(cur_ptr);
        if cur==GOAL_ST {solved=1;store64(hcnt,0);}
        else if !load8(closed+cur) {
            store8(closed+cur,1);pops=pops+1;
            let cell=cur/nlay;let lay=cur%nlay;
            let cx=cell%nx;let cy2=cell/nx;
            let x=gx0+cx*step_um;let y=gy0+cy2*step_um;
            let cg=load64(g_cost+cur*8);let lm=1<<lay;

            // Check goal pad (bx, by) & same-net Steiner points in root_b ONLY
            let db2=(bx-x)*(bx-x)+(by-y)*(by-y);
            if db2<=greach*greach {
                let db=puppy_pcb_isqrt(db2);
                if glm&lm {
                    let ok_g=(x==bx && y==by);
                    if !ok_g && force_b && db2<=3240000 {ok_g=puppy_ar_seg_clear(ctx,nid_i,my_clr,lm,x,y,bx,by,end_w);}
                    if !ok_g && !force_b {
                        ok_g=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,x,y,bx,by,1,tmp)>0;
                        if !ok_g && end_w<trk_w && db2<=3240000 && puppy_ar_seg_clear(ctx,nid_i,my_clr,lm,x,y,bx,by,end_w) {ok_g=1;}
                    }
                    if ok_g && cg+db<load64(g_cost+GOAL_ST*8) {
                        store64(g_cost+GOAL_ST*8,cg+db);store64(p_state+GOAL_ST*8,cur);
                        goal_x=bx;goal_y=by;goal_ex=0;goal_ey=0;goal_via_lay=-1;
                        puppy_ar_heap_push(heap,hcnt,cg+db,GOAL_ST);
                    }
                }else if load8(flags+cell)&16 {
                    let g_end_l=0;if !(glm&1) {g_end_l=1;}
                    if glm&(1<<g_end_l) {
                        let ok_g=(x==bx && y==by);
                        if !ok_g && force_b && db2<=3240000 {ok_g=puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<g_end_l,x,y,bx,by,end_w);}
                        if !ok_g && !force_b {
                            ok_g=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<g_end_l,trk_w,x,y,bx,by,1,tmp)>0;
                            if !ok_g && end_w<trk_w && db2<=3240000 && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<g_end_l,x,y,bx,by,end_w) {ok_g=1;}
                        }
                        let gtot=cg+db+4200;
                        if ok_g && gtot<load64(g_cost+GOAL_ST*8) {
                            store64(g_cost+GOAL_ST*8,gtot);store64(p_state+GOAL_ST*8,cur);
                            goal_x=bx;goal_y=by;goal_ex=0;goal_ey=0;goal_via_lay=g_end_l;
                            puppy_ar_heap_push(heap,hcnt,gtot,GOAL_ST);
                        }
                    }
                }
            }
            if g_esc_cnt>0 && db2<=(greach+2500)*(greach+2500) {
                let gei=0;
                while gei<g_esc_cnt {
                    let gp=g_esc+gei*64;
                    if load64(gp+16)&lm {
                        let ebx=load64(gp);let eby=load64(gp+8);
                        let de2=(ebx-x)*(ebx-x)+(eby-y)*(eby-y);
                        if de2<=greach*greach {
                            let gvl=load64(gp+24);
                            let extra=0;if gvl>=0 {extra=4200;}
                            let de=puppy_pcb_isqrt(de2);
                            let gtot=cg+de+extra+600;
                            if gtot<load64(g_cost+GOAL_ST*8) {
                                let ok_ge=(x==ebx && y==eby) || puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,x,y,ebx,eby,1,tmp)>0;
                                if !ok_ge && gvl<0 && end_w<trk_w && (glm&lm) && (x-bx)*(x-bx)+(y-by)*(y-by)<=4840000
                                    && puppy_ar_seg_clear(ctx,nid_i,my_clr,lm,x,y,ebx,eby,end_w) {ok_ge=1;}
                                if ok_ge {
                                    store64(g_cost+GOAL_ST*8,gtot);store64(p_state+GOAL_ST*8,cur);
                                    goal_x=load64(gp+32);goal_y=load64(gp+40);
                                    goal_mx=load64(gp+48);goal_my=load64(gp+56);
                                    goal_ex=ebx;goal_ey=eby;goal_via_lay=gvl;
                                    puppy_ar_heap_push(heap,hcnt,gtot,GOAL_ST);
                                }
                            }
                        }
                    }
                    gei=gei+1;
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
                            let ok_t=(x==tx && y==ty) || puppy_ar_try_route_2pt(ctx,nid_i,my_clr,lm,trk_w,x,y,tx,ty,1,tmp)>0;
                            let st_w=trk_w;
                            if end_w<st_w && (glm&lm) && (x-bx)*(x-bx)+(y-by)*(y-by)<=4840000
                                && (tx-bx)*(tx-bx)+(ty-by)*(ty-by)<=4840000 {st_w=end_w;}
                            if start_w<st_w && (slm&lm) && (x-ax)*(x-ax)+(y-ay)*(y-ay)<=4840000
                                && (tx-ax)*(tx-ax)+(ty-ay)*(ty-ay)<=4840000 {st_w=start_w;}
                            if !ok_t && st_w<trk_w && puppy_ar_seg_clear(ctx,nid_i,my_clr,lm,x,y,tx,ty,st_w) {ok_t=1;}
                            if ok_t && cg+dt<load64(g_cost+GOAL_ST*8) {
                                store64(g_cost+GOAL_ST*8,cg+dt);store64(p_state+GOAL_ST*8,cur);
                                goal_x=tx;goal_y=ty;goal_ex=0;goal_ey=0;goal_via_lay=-1;
                                puppy_ar_heap_push(heap,hcnt,cg+dt,GOAL_ST);
                            }
                        }
                    }
                    si2=si2+1;
                }
            }

            // Via transition within cell to any other clear layer
            let nfl=load8(flags+cell);
            if nfl&16 {
                let nl2=0;
                while nl2<nlay {
                    if nl2!=lay && (nfl&(1<<nl2)) {
                        let vst=cell*nlay+nl2;let vcost=4500;
                        if nlay==4 {
                            if nl2==1 {vcost=4550;}
                            else if nl2==3 {vcost=4600;}
                            else if nl2==2 {vcost=4650;}
                        }
                        let vg=cg+vcost;
                        if !load8(closed+vst) && vg<load64(g_cost+vst*8) {
                            store64(g_cost+vst*8,vg);store64(p_state+vst*8,cur);
                            let h=puppy_pcb_isqrt((bx-x)*(bx-x)+(by-y)*(by-y));
                            if load64(hcnt)<heap_cap {puppy_ar_heap_push(heap,hcnt,vg+(h*h_num)/h_den,vst);}
                        }
                    }
                    nl2=nl2+1;
                }
            }

            // 8-direction neighbors using prefiltered local obstacle sets
            let d=0;
            while d<8 {
                let ncx=cx+load64(dxs+d*8);let ncy=cy2+load64(dys+d*8);
                if ncx>=0 && ncx<nx && ncy>=0 && ncy<ny {
                    let ncell=ncy*nx+ncx;let cfl=load8(flags+ncell);
                    if cfl&lm {
                        let nst=ncell*nlay+lay;
                        if !load8(closed+nst) {
                            let nxw=gx0+ncx*step_um;let nyw=gy0+ncy*step_um;
                            let scost=step_um;if d>=4 {scost=diag_step;}
                            if !(cfl&32) && wn>=2 {scost=(scost*11)/10;}
                            else if (cfl&32) {scost=(scost*9)/10;}
                            if nlay==4 && lay==2 {scost=scost+20;}
                            let ng=cg+scost;
                            let seg_w=trk_w;
                            if start_w<trk_w && (slm&lm) && (x-ax)*(x-ax)+(y-ay)*(y-ay)<=4840000
                                && (nxw-ax)*(nxw-ax)+(nyw-ay)*(nyw-ay)<=4840000 {seg_w=start_w;}
                            else if end_w<trk_w && (glm&lm) && (x-bx)*(x-bx)+(y-by)*(y-by)<=4840000
                                && (nxw-bx)*(nxw-bx)+(nyw-by)*(nyw-by)<=4840000 {seg_w=end_w;}
                            if ng<load64(g_cost+nst*8)
                                && puppy_ar_seg_clear_local(ctx,nid_i,my_clr,lm,x,y,nxw,nyw,seg_w,loc_pads,loc_pc,loc_segs,loc_sc,loc_vias,loc_vc) {
                                store64(g_cost+nst*8,ng);store64(p_state+nst*8,cur);
                                let h=puppy_pcb_isqrt((bx-nxw)*(bx-nxw)+(by-nyw)*(by-nyw));
                                if load64(hcnt)<heap_cap {puppy_ar_heap_push(heap,hcnt,ng+(h*h_num)/h_den,nst);}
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
        let fc=fst/nlay;let fl=fst%nlay;
        let fx=gx0+(fc%nx)*step_um;let fy=gy0+(fc/nx)*step_um;
        let pv=load8(p_via+fst);
        let sax=load64(p_sx+fst*8);let say=load64(p_sy+fst*8);
        if !sax && !say {sax=ax;say=ay;}
        let mx_s=load64(p_mx+fst*8);let my_s=load64(p_my+fst*8);
        let eax=load64(p_ex+fst*8);let eay=load64(p_ey+fst*8);

        if eax || eay {
            let orig_l=fl;if pv>0 {orig_l=pv-1;}
            if mx_s || my_s {
                let use_sw=trk_w;
                if force_a || !puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<orig_l,sax,say,mx_s,my_s,trk_w) {use_sw=start_w;}
                if puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<orig_l,sax,say,mx_s,my_s,use_sw) {
                    puppy_ar_push_seg(ctx,sax,say,mx_s,my_s,use_sw,1<<orig_l,nid,nid_i,my_clr,ci);
                }else {ok=0;}
                if ok {
                    let use_sw2=trk_w;
                    if force_a || !puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<orig_l,mx_s,my_s,eax,eay,trk_w) {use_sw2=start_w;}
                    if puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<orig_l,mx_s,my_s,eax,eay,use_sw2) {
                        puppy_ar_push_seg(ctx,mx_s,my_s,eax,eay,use_sw2,1<<orig_l,nid,nid_i,my_clr,ci);
                    }else {ok=0;}
                }
            }else {
                let use_sw=trk_w;
                if force_a || !puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<orig_l,sax,say,eax,eay,trk_w) {use_sw=start_w;}
                if puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<orig_l,sax,say,eax,eay,use_sw) {
                    puppy_ar_push_seg(ctx,sax,say,eax,eay,use_sw,1<<orig_l,nid,nid_i,my_clr,ci);
                }else {ok=0;}
            }
            if ok && pv>0 {
                puppy_ar_push_via(ctx,eax,eay,evd,evdr,nid,nid_i,my_clr,ci);
                if fx!=eax || fy!=eay {
                    if puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<fl,eax,eay,fx,fy,trk_w) {
                        puppy_ar_push_seg(ctx,eax,eay,fx,fy,trk_w,1<<fl,nid,nid_i,my_clr,ci);
                    }else {ok=0;}
                }
            }else if ok && (fx!=eax || fy!=eay) {
                let fw=trk_w;
                if force_a && (slm&(1<<fl)) && (eax-ax)*(eax-ax)+(eay-ay)*(eay-ay)<=1960000
                    && (fx-ax)*(fx-ax)+(fy-ay)*(fy-ay)<=1960000 {fw=start_w;}
                else if start_w<trk_w && (slm&(1<<fl)) && (eax-ax)*(eax-ax)+(eay-ay)*(eay-ay)<=4840000
                    && (fx-ax)*(fx-ax)+(fy-ay)*(fy-ay)<=4840000
                    && !puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<fl,eax,eay,fx,fy,fw) {fw=start_w;}
                if puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<fl,eax,eay,fx,fy,fw) {
                    puppy_ar_push_seg(ctx,eax,eay,fx,fy,fw,1<<fl,nid,nid_i,my_clr,ci);
                }else {ok=0;}
            }
        }else if pv>0 {
            let orig_lm=1<<(pv-1);
            if fx!=ax || fy!=ay {
                let nseg=0;let use_sw=trk_w;
                if !force_a {nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,orig_lm,trk_w,ax,ay,fx,fy,1,tmp);}
                if !nseg && start_w<trk_w && (slm&orig_lm) && (fx-ax)*(fx-ax)+(fy-ay)*(fy-ay)<=3240000 && puppy_ar_seg_clear(ctx,nid_i,my_clr,orig_lm,ax,ay,fx,fy,start_w) {
                    store64(tmp,ax);store64(tmp+8,ay);store64(tmp+16,fx);store64(tmp+24,fy);nseg=1;use_sw=start_w;
                }
                if nseg>0 {
                    let s=0;while s<nseg {puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),use_sw,orig_lm,nid,nid_i,my_clr,ci);s=s+1;}
                }else {ok=0;}
            }
            if ok {
                let u_vd=via_d;let u_vdr=via_dr;
                if near_fp_a && (fx-ax)*(fx-ax)+(fy-ay)*(fy-ay)<=6250000 {u_vd=evd;u_vdr=evdr;}
                if !puppy_ar_via_clear(ctx,nid_i,my_clr,fx,fy,u_vd,1) {
                    if u_vd!=evd && puppy_ar_via_clear(ctx,nid_i,my_clr,fx,fy,evd,1) {u_vd=evd;u_vdr=evdr;}
                    else {ok=0;}
                }
                if ok {puppy_ar_push_via(ctx,fx,fy,u_vd,u_vdr,nid,nid_i,my_clr,ci);}
            }
        }else if fx!=ax || fy!=ay {
            let nseg=0;let use_sw=trk_w;
            if !force_a {nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<fl,trk_w,ax,ay,fx,fy,1,tmp);}
            if !nseg && start_w<trk_w && (slm&(1<<fl)) && (fx-ax)*(fx-ax)+(fy-ay)*(fy-ay)<=3240000 && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<fl,ax,ay,fx,fy,start_w) {
                store64(tmp,ax);store64(tmp+8,ay);store64(tmp+16,fx);store64(tmp+24,fy);nseg=1;use_sw=start_w;
            }
            if nseg>0 {
                let s=0;while s<nseg {puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),use_sw,1<<fl,nid,nid_i,my_clr,ci);s=s+1;}
            }else {ok=0;}
        }

        let prev_x=fx;let prev_y=fy;let prev_l=fl;
        k=clen-1;
        while k>0 && ok {
            k=k-1;
            let nst=load64(chain+k*8);
            let n_c=nst/nlay;let n_l=nst%nlay;
            let nxw=gx0+(n_c%nx)*step_um;let nyw=gy0+(n_c/nx)*step_um;
            if n_l!=prev_l {
                let u_vd=via_d;let u_vdr=via_dr;
                if (near_fp_a && (prev_x-ax)*(prev_x-ax)+(prev_y-ay)*(prev_y-ay)<=6250000)
                    || (near_fp_b && (prev_x-bx)*(prev_x-bx)+(prev_y-by)*(prev_y-by)<=6250000) {
                    u_vd=evd;u_vdr=evdr;
                }
                if !puppy_ar_via_clear(ctx,nid_i,my_clr,prev_x,prev_y,u_vd,1) {
                    if u_vd!=evd && puppy_ar_via_clear(ctx,nid_i,my_clr,prev_x,prev_y,evd,1) {u_vd=evd;u_vdr=evdr;}
                    else {ok=0;}
                }
                if ok {
                    puppy_ar_push_via(ctx,prev_x,prev_y,u_vd,u_vdr,nid,nid_i,my_clr,ci);
                    prev_l=n_l;
                }
            }else {
                let sw2=trk_w;
                let plm=1<<prev_l;
                if force_a && (slm&plm) && (prev_x-ax)*(prev_x-ax)+(prev_y-ay)*(prev_y-ay)<=1960000
                    && (nxw-ax)*(nxw-ax)+(nyw-ay)*(nyw-ay)<=1960000 {sw2=start_w;}
                else if force_b && (glm&plm) && (prev_x-bx)*(prev_x-bx)+(prev_y-by)*(prev_y-by)<=1960000
                    && (nxw-bx)*(nxw-bx)+(nyw-by)*(nyw-by)<=1960000 {sw2=end_w;}
                else if start_w<trk_w && (slm&plm) && (prev_x-ax)*(prev_x-ax)+(prev_y-ay)*(prev_y-ay)<=4840000
                    && (nxw-ax)*(nxw-ax)+(nyw-ay)*(nyw-ay)<=4840000
                    && !puppy_ar_seg_clear(ctx,nid_i,my_clr,plm,prev_x,prev_y,nxw,nyw,sw2) {sw2=start_w;}
                else if end_w<trk_w && (glm&plm) && (prev_x-bx)*(prev_x-bx)+(prev_y-by)*(prev_y-by)<=4840000
                    && (nxw-bx)*(nxw-bx)+(nyw-by)*(nyw-by)<=4840000
                    && !puppy_ar_seg_clear(ctx,nid_i,my_clr,plm,prev_x,prev_y,nxw,nyw,sw2) {sw2=end_w;}
                puppy_ar_push_seg(ctx,prev_x,prev_y,nxw,nyw,sw2,plm,nid,nid_i,my_clr,ci);
                prev_x=nxw;prev_y=nyw;
            }
        }

        if ok {
            if goal_ex || goal_ey {
                if prev_x!=goal_ex || prev_y!=goal_ey {
                    let nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<prev_l,trk_w,prev_x,prev_y,goal_ex,goal_ey,1,tmp);
                    let gw=trk_w;
                    let land_gw=trk_w;
                    if goal_via_lay<0 && end_w<land_gw && (glm&(1<<prev_l))
                        && (prev_x-bx)*(prev_x-bx)+(prev_y-by)*(prev_y-by)<=4840000 {land_gw=end_w;}
                    if start_w<land_gw && (slm&(1<<prev_l))
                        && (prev_x-ax)*(prev_x-ax)+(prev_y-ay)*(prev_y-ay)<=4840000
                        && (goal_ex-ax)*(goal_ex-ax)+(goal_ey-ay)*(goal_ey-ay)<=4840000 {land_gw=start_w;}
                    if !nseg && land_gw<trk_w
                        && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<prev_l,prev_x,prev_y,goal_ex,goal_ey,land_gw) {
                        store64(tmp,prev_x);store64(tmp+8,prev_y);store64(tmp+16,goal_ex);store64(tmp+24,goal_ey);nseg=1;gw=land_gw;
                    }
                    if nseg>0 {
                        let s=0;while s<nseg {puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),gw,1<<prev_l,nid,nid_i,my_clr,ci);s=s+1;}
                    }else {ok=0;}
                }
                if ok && goal_via_lay>=0 {
                    puppy_ar_push_via(ctx,goal_ex,goal_ey,evd,evdr,nid,nid_i,my_clr,ci);
                    prev_l=goal_via_lay;
                }
                if ok && (goal_ex!=goal_x || goal_ey!=goal_y) {
                    if goal_mx || goal_my {
                        let use_ew1=trk_w;
                        if force_b || !puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<prev_l,goal_ex,goal_ey,goal_mx,goal_my,trk_w) {use_ew1=end_w;}
                        if puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<prev_l,goal_ex,goal_ey,goal_mx,goal_my,use_ew1) {
                            puppy_ar_push_seg(ctx,goal_ex,goal_ey,goal_mx,goal_my,use_ew1,1<<prev_l,nid,nid_i,my_clr,ci);
                        }else {ok=0;}
                        if ok {
                            let use_ew2=trk_w;
                            if force_b || !puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<prev_l,goal_mx,goal_my,goal_x,goal_y,trk_w) {use_ew2=end_w;}
                            if puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<prev_l,goal_mx,goal_my,goal_x,goal_y,use_ew2) {
                                puppy_ar_push_seg(ctx,goal_mx,goal_my,goal_x,goal_y,use_ew2,1<<prev_l,nid,nid_i,my_clr,ci);
                            }else {ok=0;}
                        }
                    }else {
                        let use_ew=trk_w;
                        if force_b || !puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<prev_l,goal_ex,goal_ey,goal_x,goal_y,trk_w) {use_ew=end_w;}
                        if puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<prev_l,goal_ex,goal_ey,goal_x,goal_y,use_ew) {
                            puppy_ar_push_seg(ctx,goal_ex,goal_ey,goal_x,goal_y,use_ew,1<<prev_l,nid,nid_i,my_clr,ci);
                        }else {ok=0;}
                    }
                }
            }else {
                if goal_via_lay>=0 {
                    let u_vd=via_d;let u_vdr=via_dr;
                    if near_fp_b && (prev_x-bx)*(prev_x-bx)+(prev_y-by)*(prev_y-by)<=6250000 {u_vd=evd;u_vdr=evdr;}
                    if !puppy_ar_via_clear(ctx,nid_i,my_clr,prev_x,prev_y,u_vd,1) {
                        if u_vd!=evd && puppy_ar_via_clear(ctx,nid_i,my_clr,prev_x,prev_y,evd,1) {u_vd=evd;u_vdr=evdr;}
                        else {ok=0;}
                    }
                    if ok {
                        puppy_ar_push_via(ctx,prev_x,prev_y,u_vd,u_vdr,nid,nid_i,my_clr,ci);
                        prev_l=goal_via_lay;
                    }
                }
                if ok && (prev_x!=goal_x || prev_y!=goal_y) {
                    let nseg=0;let use_ew=trk_w;
                    if !(force_b && goal_x==bx && goal_y==by && (glm&(1<<prev_l))) {
                        nseg=puppy_ar_try_route_2pt(ctx,nid_i,my_clr,1<<prev_l,trk_w,prev_x,prev_y,goal_x,goal_y,1,tmp);
                    }
                    let land_w=trk_w;
                    if end_w<land_w && (glm&(1<<prev_l))
                        && (prev_x-bx)*(prev_x-bx)+(prev_y-by)*(prev_y-by)<=4840000
                        && (goal_x-bx)*(goal_x-bx)+(goal_y-by)*(goal_y-by)<=4840000 {land_w=end_w;}
                    if start_w<land_w && (slm&(1<<prev_l))
                        && (prev_x-ax)*(prev_x-ax)+(prev_y-ay)*(prev_y-ay)<=4840000
                        && (goal_x-ax)*(goal_x-ax)+(goal_y-ay)*(goal_y-ay)<=4840000 {land_w=start_w;}
                    if !nseg && land_w<trk_w && puppy_ar_seg_clear(ctx,nid_i,my_clr,1<<prev_l,prev_x,prev_y,goal_x,goal_y,land_w) {
                        store64(tmp,prev_x);store64(tmp+8,prev_y);store64(tmp+16,goal_x);store64(tmp+24,goal_y);nseg=1;use_ew=land_w;
                    }
                    if nseg>0 {
                        let s=0;while s<nseg {puppy_ar_push_seg(ctx,load64(tmp+s*32),load64(tmp+s*32+8),load64(tmp+s*32+16),load64(tmp+s*32+24),use_ew,1<<prev_l,nid,nid_i,my_clr,ci);s=s+1;}
                    }else {ok=0;}
                }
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
    puppy_ar_free(p_sx,S*8);puppy_ar_free(p_sy,S*8);
    puppy_ar_free(p_ex,S*8);puppy_ar_free(p_ey,S*8);
    puppy_ar_free(p_mx,S*8);puppy_ar_free(p_my,S*8);
    puppy_ar_free(closed,S);puppy_ar_free(heap,heap_cap*16);
    return solved;
}

fn puppy_ar_route_connection_ex(ctx,ci,deep) {
    if puppy_ar_guided_route(ctx,ci) {return 1;}
    if puppy_ar_astar_route(ctx,ci,450,9000,0) {return 1;}
    if puppy_ar_astar_route(ctx,ci,220,4500,0) {return 1;}
    if deep && puppy_ar_astar_route(ctx,ci,180,3200,0) {return 1;}
    if deep && puppy_ar_astar_route(ctx,ci,650,18000,1) {return 1;}
    if deep>=2 && puppy_ar_astar_route(ctx,ci,150,2400,0) {return 1;}
    return 0;
}

fn puppy_ar_route_connection(ctx,ci) {
    return puppy_ar_route_connection_ex(ctx,ci,1);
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

fn puppy_ar_ripup_one(ctx,ci,pass) {
    let conn_ok=load64(ctx+320);
    if load64(conn_ok+ci*8) {return 1;}
    let pflat=load64(ctx+352);let conns=load64(ctx+120);
    let cp=conns+ci*80;
    let fp_a=pflat+load64(cp+8)*64;let fp_b=pflat+load64(cp+16)*64;
    let pax=load64(fp_a);let pay=load64(fp_a+8);
    let pbx=load64(fp_b);let pby=load64(fp_b+8);
    let rx0=puppy_ar_min(pax,pbx)-6000;
    let rx1=puppy_ar_max(pax,pbx)+6000;
    let ry0=puppy_ar_min(pay,pby)-6000;
    let ry1=puppy_ar_max(pay,pby)+6000;

    let max_c=5;if pass>=2 {max_c=8;}
    let cands=m_take(80);let cand_d=m_take(80);let ncand=0;
    let sbuf=load64(ctx+72);let sc=load64(ctx+80);let si=0;
    while si<sc {
        let sg=sbuf+si*80;let cid=load64(sg+56);
        if cid>=0 && cid!=ci && load64(conn_ok+cid*8) {
            let sx0=load64(sg);let sy0=load64(sg+8);
            let sx1=load64(sg+16);let sy1=load64(sg+24);
            if puppy_ar_max(sx0,sx1)>=rx0 && puppy_ar_min(sx0,sx1)<=rx1
                && puppy_ar_max(sy0,sy1)>=ry0 && puppy_ar_min(sy0,sy1)<=ry1 {
                let da2=puppy_pcb_seg_pt_dist2(pax,pay,sx0,sy0,sx1,sy1);
                let db2=puppy_pcb_seg_pt_dist2(pbx,pby,sx0,sy0,sx1,sy1);
                let md2=da2;if db2<md2 {md2=db2;}
                let found_k=-1;let k=0;
                while k<ncand {if load64(cands+k*8)==cid {found_k=k;}k=k+1;}
                if found_k>=0 {
                    if md2<load64(cand_d+found_k*8) {store64(cand_d+found_k*8,md2);}
                }else if ncand<max_c {
                    store64(cands+ncand*8,cid);store64(cand_d+ncand*8,md2);ncand=ncand+1;
                }else {
                    let worst_k=0;k=1;
                    while k<max_c {if load64(cand_d+k*8)>load64(cand_d+worst_k*8) {worst_k=k;}k=k+1;}
                    if md2<load64(cand_d+worst_k*8) {
                        store64(cands+worst_k*8,cid);store64(cand_d+worst_k*8,md2);
                    }
                }
            }
        }
        si=si+1;
    }
    // Sort top-5 candidates closest to pa/pb first
    let i=1;
    while i<ncand {
        let tc=load64(cands+i*8);let td=load64(cand_d+i*8);let j=i-1;
        while j>=0 && load64(cand_d+j*8)>td {
            store64(cands+(j+1)*8,load64(cands+j*8));
            store64(cand_d+(j+1)*8,load64(cand_d+j*8));
            j=j-1;
        }
        store64(cands+(j+1)*8,tc);store64(cand_d+(j+1)*8,td);
        i=i+1;
    }

    let use_deep=0;if pass>=1 {use_deep=1;}
    let max_singles=ncand;if pass==0 && max_singles>4 {max_singles=4;}
    let bi_start=0;
    if pass<2 && load64(ctx+368) && ncand>1 {bi_start=puppy_ar_rng_next(ctx)%ncand;}
    let bi_k=0;let resolved=0;
    while bi_k<max_singles && !resolved {
        let bi=load64(cands+((bi_start+bi_k)%ncand)*8);
        let snap_sc=load64(ctx+80);let snap_vc=load64(ctx+104);
        let snap_s=puppy_ar_alloc(puppy_ar_max(snap_sc,1)*80);
        let snap_v=puppy_ar_alloc(puppy_ar_max(snap_vc,1)*72);
        if snap_sc>0 {m_copy(snap_s,load64(ctx+72),snap_sc*80);}
        if snap_vc>0 {m_copy(snap_v,load64(ctx+96),snap_vc*72);}

        puppy_ar_remove_conn_copper(ctx,bi);
        let ci_deep=0;if pass==1 || (pass==2 && bi_k<5) {ci_deep=1;}else if pass>=3 {ci_deep=2;}
        let ok_c=puppy_ar_route_connection_ex(ctx,ci,ci_deep);
        let ok_b=0;
        if ok_c {
            ok_b=puppy_ar_route_connection_ex(ctx,bi,0);
            if !ok_b && pass>=1 {ok_b=puppy_ar_route_connection_ex(ctx,bi,1);}
        }
        if ok_c && ok_b {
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
    if !resolved && ncand>=2 {
        let p_a=m_take(80);let p_b=m_take(80);
        store64(p_a,0);store64(p_b,1);
        store64(p_a+8,0);store64(p_b+8,2);
        store64(p_a+16,1);store64(p_b+16,2);
        store64(p_a+24,0);store64(p_b+24,3);
        store64(p_a+32,1);store64(p_b+32,3);
        store64(p_a+40,2);store64(p_b+40,3);
        store64(p_a+48,0);store64(p_b+48,4);
        store64(p_a+56,1);store64(p_b+56,4);
        store64(p_a+64,2);store64(p_b+64,4);
        store64(p_a+72,3);store64(p_b+72,4);
        let npairs=1;
        if pass==1 && ncand>=3 {npairs=2;}
        else if pass==2 && ncand>=3 {npairs=3;}
        else if pass>=3 {
            if ncand>=4 {npairs=6;}
            else if ncand>=3 {npairs=3;}
        }
        let pci_d=0;if pass==2 {pci_d=1;}else if pass>=3 {pci_d=2;}
        let pi_k=0;
        while pi_k<npairs && !resolved {
            let b1=load64(cands+((bi_start+load64(p_a+pi_k*8))%ncand)*8);
            let b2=load64(cands+((bi_start+load64(p_b+pi_k*8))%ncand)*8);
            let snap_sc=load64(ctx+80);let snap_vc=load64(ctx+104);
            let snap_s=puppy_ar_alloc(puppy_ar_max(snap_sc,1)*80);
            let snap_v=puppy_ar_alloc(puppy_ar_max(snap_vc,1)*72);
            if snap_sc>0 {m_copy(snap_s,load64(ctx+72),snap_sc*80);}
            if snap_vc>0 {m_copy(snap_v,load64(ctx+96),snap_vc*72);}

            puppy_ar_remove_conn_copper(ctx,b1);
            puppy_ar_remove_conn_copper(ctx,b2);
            let ok_p=0;
            if puppy_ar_route_connection_ex(ctx,ci,pci_d) {
                let ob1=puppy_ar_route_connection_ex(ctx,b1,0) || (pass>=2 && puppy_ar_route_connection_ex(ctx,b1,1));
                let ob2=0;
                if ob1 {ob2=puppy_ar_route_connection_ex(ctx,b2,0) || (pass>=2 && puppy_ar_route_connection_ex(ctx,b2,1));}
                ok_p=ob1 && ob2;
            }
            if ok_p {
                store64(conn_ok+ci*8,1);resolved=1;
            }else {
                store64(ctx+80,snap_sc);store64(ctx+104,snap_vc);
                if snap_sc>0 {m_copy(load64(ctx+72),snap_s,snap_sc*80);}
                if snap_vc>0 {m_copy(load64(ctx+96),snap_v,snap_vc*72);}
            }
            puppy_ar_free(snap_s,puppy_ar_max(snap_sc,1)*80);
            puppy_ar_free(snap_v,puppy_ar_max(snap_vc,1)*72);
            pi_k=pi_k+1;
        }
    }
    if !resolved && pass>=2 && ncand>=3 {
        let b1=load64(cands+(bi_start%ncand)*8);
        let b2=load64(cands+((bi_start+1)%ncand)*8);
        let b3=load64(cands+((bi_start+2)%ncand)*8);
        let snap_sc=load64(ctx+80);let snap_vc=load64(ctx+104);
        let snap_s=puppy_ar_alloc(puppy_ar_max(snap_sc,1)*80);
        let snap_v=puppy_ar_alloc(puppy_ar_max(snap_vc,1)*72);
        if snap_sc>0 {m_copy(snap_s,load64(ctx+72),snap_sc*80);}
        if snap_vc>0 {m_copy(snap_v,load64(ctx+96),snap_vc*72);}

        puppy_ar_remove_conn_copper(ctx,b1);
        puppy_ar_remove_conn_copper(ctx,b2);
        puppy_ar_remove_conn_copper(ctx,b3);
        if puppy_ar_route_connection_ex(ctx,ci,1)
            && (puppy_ar_route_connection_ex(ctx,b1,0) || puppy_ar_route_connection_ex(ctx,b1,1))
            && (puppy_ar_route_connection_ex(ctx,b2,0) || puppy_ar_route_connection_ex(ctx,b2,1))
            && (puppy_ar_route_connection_ex(ctx,b3,0) || puppy_ar_route_connection_ex(ctx,b3,1)) {
            store64(conn_ok+ci*8,1);resolved=1;
        }else {
            store64(ctx+80,snap_sc);store64(ctx+104,snap_vc);
            if snap_sc>0 {m_copy(load64(ctx+72),snap_s,snap_sc*80);}
            if snap_vc>0 {m_copy(load64(ctx+96),snap_v,snap_vc*72);}
        }
        puppy_ar_free(snap_s,puppy_ar_max(snap_sc,1)*80);
        puppy_ar_free(snap_v,puppy_ar_max(snap_vc,1)*72);
    }
    if !resolved && pass>=3 && ncand>=4 {
        let b1=load64(cands+(bi_start%ncand)*8);
        let b2=load64(cands+((bi_start+1)%ncand)*8);
        let b3=load64(cands+((bi_start+2)%ncand)*8);
        let b4=load64(cands+((bi_start+3)%ncand)*8);
        let snap_sc=load64(ctx+80);let snap_vc=load64(ctx+104);
        let snap_s=puppy_ar_alloc(puppy_ar_max(snap_sc,1)*80);
        let snap_v=puppy_ar_alloc(puppy_ar_max(snap_vc,1)*72);
        if snap_sc>0 {m_copy(snap_s,load64(ctx+72),snap_sc*80);}
        if snap_vc>0 {m_copy(snap_v,load64(ctx+96),snap_vc*72);}

        puppy_ar_remove_conn_copper(ctx,b1);
        puppy_ar_remove_conn_copper(ctx,b2);
        puppy_ar_remove_conn_copper(ctx,b3);
        puppy_ar_remove_conn_copper(ctx,b4);
        if puppy_ar_route_connection_ex(ctx,ci,1)
            && (puppy_ar_route_connection_ex(ctx,b1,0) || puppy_ar_route_connection_ex(ctx,b1,1))
            && (puppy_ar_route_connection_ex(ctx,b2,0) || puppy_ar_route_connection_ex(ctx,b2,1))
            && (puppy_ar_route_connection_ex(ctx,b3,0) || puppy_ar_route_connection_ex(ctx,b3,1))
            && (puppy_ar_route_connection_ex(ctx,b4,0) || puppy_ar_route_connection_ex(ctx,b4,1)) {
            store64(conn_ok+ci*8,1);resolved=1;
        }else {
            store64(ctx+80,snap_sc);store64(ctx+104,snap_vc);
            if snap_sc>0 {m_copy(load64(ctx+72),snap_s,snap_sc*80);}
            if snap_vc>0 {m_copy(load64(ctx+96),snap_v,snap_vc*72);}
        }
        puppy_ar_free(snap_s,puppy_ar_max(snap_sc,1)*80);
        puppy_ar_free(snap_v,puppy_ar_max(snap_vc,1)*72);
    }
    return resolved;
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
    let pass=0;
    while pass<4 {
        let failed=0;
        ci=0;
        while ci<cc {
            if !load64(conn_ok+ci*8) {
                failed=failed+1;
                puppy_ar_ripup_one(ctx,ci,pass);
            }
            ci=ci+1;
        }
        if !failed || (pass==2 && failed>4) {pass=4;}
        pass=pass+1;
    }
    puppy_ar_stitch_zones(ctx,1);
    let rem_fail=0;ci=0;
    while ci<cc {if !load64(conn_ok+ci*8) {rem_fail=rem_fail+1;}ci=ci+1;}
    if rem_fail>0 && rem_fail<=4 {
        let fixed_any=0;ci=0;
        while ci<cc {
            if !load64(conn_ok+ci*8) && puppy_ar_ripup_one(ctx,ci,2) {fixed_any=1;}
            ci=ci+1;
        }
        if fixed_any {puppy_ar_stitch_zones(ctx,1);}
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
            let nid=load64(csegs+48);let trk_w=load64(load64(ctx+120)+ci*80+24);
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
                                    puppy_ar_push_seg(ctx,load64(dp),load64(dp+8),load64(dp+16),load64(dp+24),load64(dp+32),load64(dp+40),nid,nid_i,clr_um,ci);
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
                                    puppy_ar_push_seg(ctx,load64(dp),load64(dp+8),load64(dp+16),load64(dp+24),load64(dp+32),load64(dp+40),nid,nid_i,clr_um,ci);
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

    let nid=load64(csegs+48);
    let nid_i=load64(csegs+64);let clr_um=load64(csegs+72);
    let out_segs=puppy_ar_alloc(puppy_ar_max(ccnt*2,8)*80);
    let ocnt=0;
    let chain_px=puppy_ar_alloc((ccnt+2)*8);let chain_py=puppy_ar_alloc((ccnt+2)*8);
    let idx=0;
    while idx<ccnt {
        let lm=load64(csegs+idx*80+40);let seg_w=load64(csegs+idx*80+32);
        let ch_n=2;
        store64(chain_px,load64(csegs+idx*80));store64(chain_py,load64(csegs+idx*80+8));
        store64(chain_px+8,load64(csegs+idx*80+16));store64(chain_py+8,load64(csegs+idx*80+24));
        let j=idx+1;
        while j<ccnt && load64(csegs+j*80+40)==lm && load64(csegs+j*80+32)==seg_w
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
                let ns=puppy_ar_try_route_2pt(ctx,nid_i,clr_um,lm,seg_w,x0,y0,x1,y1,0,tmp);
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
                    store64(dp+32,seg_w);store64(dp+40,lm);store64(dp+48,nid);store64(dp+56,ci);
                    store64(dp+64,nid_i);store64(dp+72,clr_um);
                    s=s+1;
                }
            }else {
                let dp=out_segs+ocnt*80;ocnt=ocnt+1;
                store64(dp,load64(chain_px+p*8));store64(dp+8,load64(chain_py+p*8));
                store64(dp+16,load64(chain_px+(p+1)*8));store64(dp+24,load64(chain_py+(p+1)*8));
                store64(dp+32,seg_w);store64(dp+40,lm);store64(dp+48,nid);store64(dp+56,ci);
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

// --- Scoring, Serialization & Multi-Seed Entry Points ---
// Rank a connected but skewed pair below a clean route, and above a
// missing connection. Such a candidate must not stop automatic fallback.
fn puppy_ar_score_ctx(ctx,out_stats) {
    let cc=load64(ctx+128);
    let conn_ok=load64(ctx+320);
    let routed=0;
    let ci=0;
    while ci<cc {
        if conn_ok && load64(conn_ok+ci*8) {routed=routed+1;}
        ci=ci+1;
    }
    let unrouted=(cc-routed)+load64(ctx+440);
    let vias=load64(ctx+104);
    let segs=load64(ctx+80);
    let sbuf=load64(ctx+72);
    let len_um=0;
    let si=0;
    while si<segs {
        let sg=sbuf+si*80;
        let dx=load64(sg+16)-load64(sg);
        let dy=load64(sg+24)-load64(sg+8);
        len_um=len_um+puppy_pcb_isqrt(dx*dx+dy*dy);
        si=si+1;
    }
    let len_mm=(len_um+500)/1000;
    let score=unrouted*1000000000+vias*20000+len_mm*100+segs;
    if !unrouted && segs && puppy_pcb_diff_pairs(load64(ctx),load64(ctx+8),sbuf,segs,80,0) {
        score=score+PUPPY_AR_SKEW_PENALTY;
    }
    if out_stats {
        store64(out_stats,routed);
        store64(out_stats+8,cc);
        store64(out_stats+16,vias);
        store64(out_stats+24,len_mm);
        store64(out_stats+32,score);
    }
    return score;
}

fn puppy_ar_serialize_ctx(ctx,board) {
    let tracks=j_array();let vias=j_array();
    let sbuf=load64(ctx+72);let sc=load64(ctx+80);let si=0;
    while si<sc {
        let sg=sbuf+si*80;
        let lm_s=load64(sg+40);
        let lay="F.Cu";
        if lm_s==2 {lay="B.Cu";}else if lm_s==4 {lay="In1.Cu";}else if lm_s==8 {lay="In2.Cu";}
        let nid=load64(sg+48);
        if nid {nid=m_slice(nid,m_len(nid));}else {nid="";}
        puppy_pcb_add_seg_obj(tracks,"trk-",nid,lay,load64(sg),load64(sg+8),load64(sg+16),load64(sg+24),load64(sg+32));
        si=si+1;
    }
    let vbuf=load64(ctx+96);let vc=load64(ctx+104);let vi=0;
    while vi<vc {
        let vp=vbuf+vi*72;
        let nid=load64(vp+40);
        if nid {nid=m_slice(nid,m_len(nid));}else {nid="";}
        puppy_pcb_add_via_obj(vias,nid,load64(vp),load64(vp+8),load64(vp+24),load64(vp+32));
        vi=vi+1;
    }
    cg_j_set(board,"tracks",tracks);
    cg_j_set(board,"vias",vias);
    return 1;
}

fn puppy_pcb_auto_route_seeded(doc,board_wanted,preserve_existing,seed,num_seeds) {
    let elec=puppy_netlist_electrical(doc);
    let board=puppy_pcb_find_board(elec,board_wanted);
    if !board {cg_fail("Board not found for auto-routing");return 0;}
    if num_seeds<1 {num_seeds=1;}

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

    let best_ctx=0;let best_score=0x7fffffffffffffff;
    let st=m_take(40);
    let max_try=num_seeds;
    let auto_fallback=(num_seeds==1 && seed==0);
    let fb_seeds=m_take(64);
    store64(fb_seeds,0);store64(fb_seeds+8,1);store64(fb_seeds+16,7);
    store64(fb_seeds+24,4);store64(fb_seeds+32,5);store64(fb_seeds+40,2);
    store64(fb_seeds+48,3);store64(fb_seeds+56,6);
    if auto_fallback {max_try=8;}

    if !puppy_web_mode && max_try>1 {
        let ctx0=puppy_ar_ctx_new(elec,board,bw,bh,bclr,pads,holes);
        let ncnt_ptr=m_take(8);
        let net_names=puppy_ar_net_table_build(ctx0,elec,board,ncnt_ptr);
        let net_cnt=load64(ncnt_ptr);
        let shm_bytes=max_try*331776;
        let shm=puppy_ar_shm_alloc(shm_bytes);
        if shm {
            let max_w=puppy_ar_min(max_try,puppy_ar_cpu_count());
            let pids=puppy_ar_alloc(max_try*8);
            let st_w=m_take(8);
            let launched=0;let finished=0;let running=0;
            let winner_k=-1;let early_stop=0;let fork_ok=1;
            while finished<max_try && !early_stop && fork_ok {
                while running<max_w && launched<max_try && fork_ok {
                    let k=launched;
                    let use_seed=seed+k;
                    if auto_fallback {use_seed=load64(fb_seeds+k*8);}
                    let sb=shm+k*331776;
                    store64(sb,1);store64(sb+64,0x7fffffffffffffff);store64(sb+112,use_seed);
                    let pid=syscall(57,0,0,0,0,0,0);
                    if pid==0 {
                        puppy_ar_child_close_fds();
                        cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
                        puppy_ar_set_seed(ctx0,use_seed);
                        puppy_ar_seed_fixed_and_decompose(ctx0,preserve_existing);
                        if load64(ctx0+128)>0 {
                            puppy_ar_build_capacity_mesh(ctx0);
                            puppy_ar_global_pathing(ctx0);
                            puppy_ar_unravel_and_build_waypoints(ctx0);
                            puppy_ar_detailed_routing(ctx0);
                            puppy_ar_simplify_all(ctx0);
                        }
                        puppy_ar_shm_publish(ctx0,sb,6,100,1);
                        syscall(60,0,0,0,0,0,0);
                    }else if pid>0 {
                        store64(pids+k*8,pid);launched=launched+1;running=running+1;
                    }else {
                        fork_ok=0;
                    }
                }
                if running>0 {
                    let rpid=syscall(61,-1,st_w,1,0,0,0);
                    while rpid>0 {
                        let j=0;
                        while j<launched {
                            if load64(pids+j*8)==rpid {
                                store64(pids+j*8,0);running=running-1;finished=finished+1;
                                let sb_j=shm+j*331776;
                                if load64(sb_j)==2 {
                                    let sc_j=load64(sb_j+64);
                                    if winner_k<0 || sc_j<best_score {winner_k=j;best_score=sc_j;}
                                    if auto_fallback && sc_j<PUPPY_AR_SKEW_PENALTY {early_stop=1;}
                                }
                                j=launched;
                            }
                            j=j+1;
                        }
                        rpid=syscall(61,-1,st_w,1,0,0,0);
                    }
                }
                if finished<max_try && !early_stop && fork_ok {puppy_ar_sleep_ms(10);}
            }
            let j=0;
            while j<launched {
                let p_j=load64(pids+j*8);
                if p_j>0 {syscall(62,p_j,9,0,0,0,0);syscall(61,p_j,st_w,0,0,0,0);}
                j=j+1;
            }
            if winner_k>=0 {
                cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
                puppy_ar_serialize_shm(shm+winner_k*331776,board,net_names,net_cnt);
                puppy_ar_free(pids,max_try*8);
                puppy_ar_shm_free(shm,shm_bytes);
                puppy_ar_free(net_names,(net_cnt+4)*8);
                puppy_ar_ctx_free(ctx0);
                return 1;
            }
            puppy_ar_free(pids,max_try*8);
            puppy_ar_shm_free(shm,shm_bytes);
        }
        puppy_ar_free(net_names,(net_cnt+4)*8);
        puppy_ar_ctx_free(ctx0);
    }

    let k=0;
    while k<max_try {
        cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
        let use_seed=seed+k;
        if auto_fallback {use_seed=load64(fb_seeds+k*8);}
        let ctx=puppy_ar_ctx_new(elec,board,bw,bh,bclr,pads,holes);
        puppy_ar_set_seed(ctx,use_seed);
        puppy_ar_seed_fixed_and_decompose(ctx,preserve_existing);
        if load64(ctx+128)>0 {
            puppy_ar_build_capacity_mesh(ctx);
            puppy_ar_global_pathing(ctx);
            puppy_ar_unravel_and_build_waypoints(ctx);
            puppy_ar_detailed_routing(ctx);
            puppy_ar_simplify_all(ctx);
        }
        let sc=puppy_ar_score_ctx(ctx,st);
        let unrouted_k=load64(st+8)-load64(st);
        if !best_ctx || sc<best_score {
            if best_ctx {puppy_ar_ctx_free(best_ctx);}
            best_ctx=ctx;best_score=sc;
        }else {
            puppy_ar_ctx_free(ctx);
        }
        if auto_fallback && sc<PUPPY_AR_SKEW_PENALTY {k=max_try;}
        k=k+1;
    }

    if best_ctx {
        cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
        puppy_ar_serialize_ctx(best_ctx,board);
        puppy_ar_ctx_free(best_ctx);
    }
    return 1;
}

fn puppy_pcb_auto_route_ex(doc,board_wanted,preserve_existing) {
    return puppy_pcb_auto_route_seeded(doc,board_wanted,preserve_existing,0,1);
}

fn puppy_pcb_auto_route(doc,board_wanted) {
    return puppy_pcb_auto_route_ex(doc,board_wanted,0);
}

// --- Steppable 6-Seed Parallel Race State Machine (3x2 Grid) ---

// Slot stride = 160 bytes (6 slots = 960 bytes):
//   +0   ctx
//   +8   seed
//   +16  stage (0=Mesh, 1=Global, 2=Unravel, 3=Route, 4=RipUp, 5=Simplify, 6=Done)
//   +24  cursor
//   +32  sub_pass
//   +40  g_buf, +48 ps_buf, +56 pe_buf, +64 cl_buf, +72 heap_buf, +80 heap_cap
//   +96  routed, +104 total, +112 vias, +120 len_mm, +128 score, +136 segs, +144 pct

fn puppy_ar_race_free_slot_s1(sl) {
    let ctx=load64(sl);
    if !ctx {return 0;}
    let ncnt=load64(ctx+152);
    let S=ncnt*load64(ctx+392);
    let hcap=load64(sl+80);
    if load64(sl+40) {puppy_ar_free(load64(sl+40),S*8);store64(sl+40,0);}
    if load64(sl+48) {puppy_ar_free(load64(sl+48),S*8);store64(sl+48,0);}
    if load64(sl+56) {puppy_ar_free(load64(sl+56),S*8);store64(sl+56,0);}
    if load64(sl+64) {puppy_ar_free(load64(sl+64),S+8);store64(sl+64,0);}
    if load64(sl+72) {puppy_ar_free(load64(sl+72),hcap*16);store64(sl+72,0);}
    store64(sl+80,0);
    return 1;
}

fn puppy_ar_net_table_build(ctx,elec,board,out_cnt) {
    let tr=pc_first(j_get(board,"tracks"));
    while tr {puppy_ar_net_idx(ctx,j_string(tr,"net_id"));tr=load64(tr+24);}
    let vi=pc_first(j_get(board,"vias"));
    while vi {puppy_ar_net_idx(ctx,j_string(vi,"net_id"));vi=load64(vi+24);}
    let zn=pc_first(j_get(board,"zones"));
    while zn {puppy_ar_net_idx(ctx,j_string(zn,"net_id"));zn=load64(zn+24);}
    let nt=pc_first(j_get(elec,"nets"));
    while nt {puppy_ar_net_idx(ctx,j_string(nt,"id"));nt=load64(nt+24);}
    let ncnt=load64(ctx+344);
    let tbl=puppy_ar_alloc((ncnt+4)*8);
    let pads=load64(ctx+40);let pc=load64(ctx+48);let pflat=load64(ctx+352);
    let pi=0;
    while pi<pc {
        let idx=load64(pflat+pi*64+40);
        if idx>0 && idx<=ncnt && !load64(tbl+idx*8) {
            store64(tbl+idx*8,load64(cg_at(pads,pi)+56));
        }
        pi=pi+1;
    }
    tr=pc_first(j_get(board,"tracks"));
    while tr {
        let s=j_string(tr,"net_id");let idx=puppy_ar_net_idx(ctx,s);
        if idx>0 && idx<=ncnt && !load64(tbl+idx*8) {store64(tbl+idx*8,s);}
        tr=load64(tr+24);
    }
    vi=pc_first(j_get(board,"vias"));
    while vi {
        let s=j_string(vi,"net_id");let idx=puppy_ar_net_idx(ctx,s);
        if idx>0 && idx<=ncnt && !load64(tbl+idx*8) {store64(tbl+idx*8,s);}
        vi=load64(vi+24);
    }
    zn=pc_first(j_get(board,"zones"));
    while zn {
        let s=j_string(zn,"net_id");let idx=puppy_ar_net_idx(ctx,s);
        if idx>0 && idx<=ncnt && !load64(tbl+idx*8) {store64(tbl+idx*8,s);}
        zn=load64(zn+24);
    }
    nt=pc_first(j_get(elec,"nets"));
    while nt {
        let s=j_string(nt,"id");let idx=puppy_ar_net_idx(ctx,s);
        if idx>0 && idx<=ncnt && !load64(tbl+idx*8) {store64(tbl+idx*8,s);}
        nt=load64(nt+24);
    }
    store64(out_cnt,ncnt);
    return tbl;
}

fn puppy_ar_shm_publish(ctx,sb,stg,pct,is_done) {
    let st=m_take(40);
    puppy_ar_score_ctx(ctx,st);
    let sc=load64(ctx+80);let sbuf=load64(ctx+72);
    let sc_out=sc;if sc_out>4096 {sc_out=4096;}
    let dst_s=sb+128;let si=0;
    while si<sc_out {
        let sg=sbuf+si*80;let d=dst_s+si*64;
        store64(d,load64(sg));store64(d+8,load64(sg+8));
        store64(d+16,load64(sg+16));store64(d+24,load64(sg+24));
        store64(d+32,load64(sg+32));store64(d+40,load64(sg+40));
        store64(d+48,load64(sg+56));store64(d+56,load64(sg+64));
        si=si+1;
    }
    let vc=load64(ctx+104);let vbuf=load64(ctx+96);
    let vc_out=vc;if vc_out>1024 {vc_out=1024;}
    let dst_v=sb+262272;let vi=0;
    while vi<vc_out {
        let vp=vbuf+vi*72;let d=dst_v+vi*64;
        store64(d,load64(vp));store64(d+8,load64(vp+8));
        store64(d+16,load64(vp+16));store64(d+24,load64(vp+24));
        store64(d+32,load64(vp+32));store64(d+40,load64(vp+48));
        store64(d+48,load64(vp+56));
        vi=vi+1;
    }
    let cc=load64(ctx+128);let conn_ok=load64(ctx+320);
    let cc_out=cc;if cc_out>1024 {cc_out=1024;}
    let dst_c=sb+327808;let ci=0;
    while ci<cc_out {
        let ok_v=0;if conn_ok && load64(conn_ok+ci*8) {ok_v=1;}
        store8(dst_c+ci,ok_v);
        ci=ci+1;
    }
    store64(sb+16,stg);store64(sb+24,pct);
    store64(sb+32,load64(st));store64(sb+40,load64(st+8));
    store64(sb+48,load64(st+16));store64(sb+56,load64(st+24));
    store64(sb+64,load64(st+32));store64(sb+72,load64(ctx+384));
    store64(sb+80,sc_out);store64(sb+88,vc_out);store64(sb+96,cc_out);
    store64(sb+8,load64(sb+8)+1);
    if is_done {store64(sb,2);}
    return 1;
}

fn puppy_ar_serialize_shm(sb,board,net_names,net_cnt) {
    let tracks=j_array();let vias=j_array();
    let sc=load64(sb+80);let src_s=sb+128;let si=0;
    while si<sc {
        let sg=src_s+si*64;
        let lm_s=load64(sg+40);
        let lay="F.Cu";
        if lm_s==2 {lay="B.Cu";}else if lm_s==4 {lay="In1.Cu";}else if lm_s==8 {lay="In2.Cu";}
        let nid_i=load64(sg+56);let nid="";
        if net_names && nid_i>0 && nid_i<=net_cnt && load64(net_names+nid_i*8) {
            let s=load64(net_names+nid_i*8);nid=m_slice(s,m_len(s));
        }
        puppy_pcb_add_seg_obj(tracks,"trk-",nid,lay,load64(sg),load64(sg+8),load64(sg+16),load64(sg+24),load64(sg+32));
        si=si+1;
    }
    let vc=load64(sb+88);let src_v=sb+262272;let vi=0;
    while vi<vc {
        let vp=src_v+vi*64;
        let nid_i=load64(vp+48);let nid="";
        if net_names && nid_i>0 && nid_i<=net_cnt && load64(net_names+nid_i*8) {
            let s=load64(net_names+nid_i*8);nid=m_slice(s,m_len(s));
        }
        puppy_pcb_add_via_obj(vias,nid,load64(vp),load64(vp+8),load64(vp+24),load64(vp+32));
        vi=vi+1;
    }
    cg_j_set(board,"tracks",tracks);
    cg_j_set(board,"vias",vias);
    return 1;
}

fn puppy_ar_race_close() {
    if puppy_ar_race_pids {
        let st_w=m_take(8);
        let k=0;
        while k<puppy_ar_race_count {
            let pid=load64(puppy_ar_race_pids+k*8);
            if pid>0 {syscall(62,pid,9,0,0,0,0);syscall(61,pid,st_w,0,0,0,0);}
            k=k+1;
        }
        puppy_ar_free(puppy_ar_race_pids,puppy_ar_race_count*8);
        puppy_ar_race_pids=0;
    }
    if puppy_ar_race_seqs {puppy_ar_free(puppy_ar_race_seqs,puppy_ar_race_count*8);puppy_ar_race_seqs=0;}
    if puppy_ar_race_shm {puppy_ar_shm_free(puppy_ar_race_shm,puppy_ar_race_shm_bytes);puppy_ar_race_shm=0;puppy_ar_race_shm_bytes=0;}
    if puppy_ar_race_net_names {puppy_ar_free(puppy_ar_race_net_names,(puppy_ar_race_net_cnt+4)*8);puppy_ar_race_net_names=0;puppy_ar_race_net_cnt=0;}
    if puppy_ar_race_tmpl_ctx {puppy_ar_ctx_free(puppy_ar_race_tmpl_ctx);puppy_ar_race_tmpl_ctx=0;}
    puppy_ar_race_parallel=0;
    puppy_ar_race_running=0;
    puppy_ar_race_next_launch=0;
    if puppy_ar_race_slots {
        let k=0;
        while k<puppy_ar_race_count {
            let sl=puppy_ar_race_slots+k*160;
            puppy_ar_race_free_slot_s1(sl);
            let ctx=load64(sl);
            if ctx {puppy_ar_ctx_free(ctx);store64(sl,0);}
            let pctx=load64(sl+152);
            if pctx {puppy_plc_ctx_free(pctx);store64(sl+152,0);}
            k=k+1;
        }
        puppy_ar_free(puppy_ar_race_slots,puppy_ar_race_count*160);
        puppy_ar_race_slots=0;
    }
    if puppy_ar_race_arena {m_free_state(puppy_ar_race_arena);puppy_ar_race_arena=0;}
    if puppy_ar_race_board_id {puppy_drop(puppy_ar_race_board_id);puppy_ar_race_board_id=0;}
    puppy_ar_race_active=0;
    puppy_ar_race_paused=0;
    puppy_ar_race_bw=0;
    puppy_ar_race_bh=0;
    puppy_ar_race_winner=-1;
    puppy_ar_race_hover_tile=-1;
    puppy_ar_race_tick_rr=0;
    puppy_ar_race_opt_place=0;
    return 1;
}

fn puppy_ar_race_update_winner() {
    if !puppy_ar_race_slots {puppy_ar_race_winner=-1;return -1;}
    let best=-1;let best_stage=-2;let best_sc=0x7fffffffffffffff;
    let k=0;
    while k<puppy_ar_race_count {
        let sl=puppy_ar_race_slots+k*160;
        let stg=load64(sl+16);
        let sc=load64(sl+128);
        let pctx=load64(sl+152);
        if pctx {sc=sc+load64(pctx+128)*10000000000;}
        if stg==6 {
            if best_stage<6 || sc<best_sc {best=k;best_stage=6;best_sc=sc;}
        }else if best_stage<6 && stg>=3 {
            if best<0 || best_stage<3 || load64(sl+96)>load64(puppy_ar_race_slots+best*160+96)
                || (load64(sl+96)==load64(puppy_ar_race_slots+best*160+96) && sc<best_sc) {
                best=k;best_stage=stg;best_sc=sc;
            }
        }
        k=k+1;
    }
    if best<0 {best=0;}
    puppy_ar_race_winner=best;
    return best;
}

fn puppy_ar_race_update_slot_stats(sl) {
    let ctx=load64(sl);
    let st=m_take(40);
    puppy_ar_score_ctx(ctx,st);
    store64(sl+96,load64(st));
    store64(sl+104,load64(st+8));
    store64(sl+112,load64(st+16));
    store64(sl+120,load64(st+24));
    store64(sl+128,load64(st+32));
    store64(sl+136,load64(ctx+80));
    return 1;
}

fn puppy_ar_race_resolve_layout(req_seeds,req_cols,req_rows,out_n,out_c,out_r) {
    let c=req_cols;let r=req_rows;let n=req_seeds;
    if c>16 {c=16;}if r>16 {r=16;}
    if c>0 && r>0 {
        if n<=0 {n=c*r;}
        if n>256 {n=256;}
        if n>c*r {r=(n+c-1)/c;if r>16 {r=16;n=c*r;}}
    }else if c>0 {
        if n<=0 {n=c*c;}
        if n>256 {n=256;}
        r=(n+c-1)/c;if r>16 {r=16;n=c*r;}
    }else if r>0 {
        if n<=0 {n=r*r;}
        if n>256 {n=256;}
        c=(n+r-1)/r;if c>16 {c=16;n=c*r;}
    }else {
        if n<=0 {n=6;c=3;r=2;}
        else {
            if n>256 {n=256;}
            if n==1 {c=1;r=1;}
            else if n==2 {c=2;r=1;}
            else if n==3 {c=3;r=1;}
            else if n==4 {c=2;r=2;}
            else if n<=6 {c=3;r=2;}
            else if n<=9 {c=3;r=3;}
            else if n<=12 {c=4;r=3;}
            else if n<=16 {c=4;r=4;}
            else {
                c=puppy_pcb_isqrt(n);
                if c*c<n {c=c+1;}
                if c>16 {c=16;}
                r=(n+c-1)/c;
                if r>16 {r=16;n=c*r;}
            }
        }
    }
    if n<1 {n=1;c=1;r=1;}
    store64(out_n,n);store64(out_c,c);store64(out_r,r);
    return 1;
}

fn puppy_ar_race_par_worker(ctx,preserve_existing,seed,sb) {
    puppy_ar_child_close_fds();
    cg_error=0;cg_work=0;cg_deadline=m_now()+300000;
    puppy_ar_set_seed(ctx,seed);
    puppy_ar_seed_fixed_and_decompose(ctx,preserve_existing);
    puppy_ar_shm_publish(ctx,sb,0,5,0);
    let cc=load64(ctx+128);
    if cc>0 {
        puppy_ar_build_capacity_mesh(ctx);
        puppy_ar_shm_publish(ctx,sb,1,15,0);
        puppy_ar_global_pathing(ctx);
        puppy_ar_shm_publish(ctx,sb,2,30,0);
        puppy_ar_unravel_and_build_waypoints(ctx);
        puppy_ar_shm_publish(ctx,sb,3,35,0);

        let conn_ok=load64(ctx+320);
        let ci=0;
        while ci<cc {
            store64(ctx+384,ci);
            store64(conn_ok+ci*8,puppy_ar_route_connection(ctx,ci));
            if (ci%8)==7 || ci+1==cc {
                puppy_ar_shm_publish(ctx,sb,3,35+((ci+1)*45)/cc,0);
            }
            ci=ci+1;
        }
        let pass=0;
        while pass<4 {
            let failed=0;ci=0;
            while ci<cc {
                if !load64(conn_ok+ci*8) {
                    failed=failed+1;
                    store64(ctx+384,ci);
                    puppy_ar_ripup_one(ctx,ci,pass);
                }
                ci=ci+1;
            }
            puppy_ar_shm_publish(ctx,sb,4,80+pass,0);
            if !failed || (pass==2 && failed>4) {pass=4;}
            pass=pass+1;
        }
        puppy_ar_stitch_zones(ctx,1);
        let rem_fail=0;ci=0;
        while ci<cc {if !load64(conn_ok+ci*8) {rem_fail=rem_fail+1;}ci=ci+1;}
        if rem_fail>0 && rem_fail<=4 {
            let fixed_any=0;ci=0;
            while ci<cc {
                if !load64(conn_ok+ci*8) && puppy_ar_ripup_one(ctx,ci,2) {fixed_any=1;}
                ci=ci+1;
            }
            if fixed_any {puppy_ar_stitch_zones(ctx,1);}
        }
        store64(ctx+384,-1);
        puppy_ar_shm_publish(ctx,sb,5,90,0);
        puppy_ar_simplify_all(ctx);
    }
    store64(ctx+384,-1);
    puppy_ar_shm_publish(ctx,sb,6,100,1);
    syscall(60,0,0,0,0,0,0);
    return 0;
}

fn puppy_ar_race_par_pump() {
    if !puppy_ar_race_active || !puppy_ar_race_parallel || !puppy_ar_race_shm {return 0;}
    let n=puppy_ar_race_count;
    let st_w=m_take(8);
    let rpid=syscall(61,-1,st_w,1,0,0,0);
    while rpid>0 {
        let j=0;
        while j<n {
            if load64(puppy_ar_race_pids+j*8)==rpid {
                store64(puppy_ar_race_pids+j*8,0);
                if puppy_ar_race_running>0 {puppy_ar_race_running=puppy_ar_race_running-1;}
                let sb_j=puppy_ar_race_shm+j*331776;
                if load64(sb_j)!=2 {store64(sb_j,2);store64(sb_j+16,6);store64(sb_j+24,100);store64(sb_j+8,load64(sb_j+8)+1);}
                j=n;
            }
            j=j+1;
        }
        rpid=syscall(61,-1,st_w,1,0,0,0);
    }
    while puppy_ar_race_running<puppy_ar_race_max_w && puppy_ar_race_next_launch<n {
        let k=puppy_ar_race_next_launch;
        puppy_ar_race_next_launch=puppy_ar_race_next_launch+1;
        let sb=puppy_ar_race_shm+k*331776;
        if load64(sb)==0 {
            let sd=load64(sb+112);
            store64(sb,1);
            let pid=syscall(57,0,0,0,0,0,0);
            if pid==0 {
                puppy_ar_race_par_worker(puppy_ar_race_tmpl_ctx,puppy_ar_race_preserve,sd,sb);
            }else if pid>0 {
                store64(puppy_ar_race_pids+k*8,pid);
                puppy_ar_race_running=puppy_ar_race_running+1;
            }else {
                store64(sb,2);store64(sb+16,6);store64(sb+24,100);store64(sb+8,load64(sb+8)+1);
            }
        }
    }
    let changed=0;let k=0;
    while k<n {
        let sb=puppy_ar_race_shm+k*331776;
        let sq=load64(sb+8);
        if sq!=load64(puppy_ar_race_seqs+k*8) {
            store64(puppy_ar_race_seqs+k*8,sq);
            let sl=puppy_ar_race_slots+k*160;
            store64(sl+16,load64(sb+16));
            store64(sl+144,load64(sb+24));
            store64(sl+96,load64(sb+32));
            store64(sl+104,load64(sb+40));
            store64(sl+112,load64(sb+48));
            store64(sl+120,load64(sb+56));
            store64(sl+128,load64(sb+64));
            store64(sl+136,load64(sb+80));
            changed=1;
        }
        k=k+1;
    }
    if changed {puppy_ar_race_update_winner();}
    return changed;
}

fn puppy_ar_race_start_full(board_wanted,base_seed,preserve_existing,paused,req_seeds,req_cols,req_rows,opt_place) {
    puppy_ar_race_close();
    if !puppy_history {return 0;}
    let saved=m_state();
    m_fresh();
    cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
    let doc=cad_project_open(puppy_history+24);
    if !doc || cad_project_is_studio(doc) {
        let dead=m_state();m_restore(saved);m_free_state(dead);return 0;
    }
    let elec=puppy_netlist_electrical(doc);
    let board=puppy_pcb_find_board(elec,board_wanted);
    if !board {
        let dead=m_state();m_restore(saved);m_free_state(dead);return 0;
    }
    let bid=j_string(board,"id");
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);
    let bclr=puppy_pcb_mm_to_um(j_get(board,"clearance"),250);
    if bclr<100 {bclr=100;}

    let pads=cg_array();let holes=cg_array();
    if !opt_place {
        let pl=pc_first(j_get(board,"placements"));
        while pl {
            let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
            if comp {puppy_pcb_placement_world_pads(elec,pl,comp,0,pads,0);}
            pl=load64(pl+24);
        }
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

    let lay_out=m_take(24);
    puppy_ar_race_resolve_layout(req_seeds,req_cols,req_rows,lay_out,lay_out+8,lay_out+16);
    let n_slots=load64(lay_out);let cols=load64(lay_out+8);let rows=load64(lay_out+16);

    let use_par=(!puppy_web_mode && !paused && n_slots>=2 && !opt_place);
    if use_par {
        let shm_bytes=n_slots*331776;
        let shm=puppy_ar_shm_alloc(shm_bytes);
        if shm {
            let tmpl_ctx=puppy_ar_ctx_new(elec,board,bw,bh,bclr,pads,holes);
            let ncnt_ptr=m_take(8);
            let net_names=puppy_ar_net_table_build(tmpl_ctx,elec,board,ncnt_ptr);
            let net_cnt=load64(ncnt_ptr);
            let slots=puppy_ar_alloc(n_slots*160);
            let pids=puppy_ar_alloc(n_slots*8);
            let seqs=puppy_ar_alloc(n_slots*8);
            let k=0;
            while k<n_slots {
                let sd=base_seed+k;
                let sl=slots+k*160;
                store64(sl,0);store64(sl+8,sd);store64(sl+16,0);store64(sl+128,0x7fffffffffffffff);
                let sb=shm+k*331776;
                store64(sb,0);store64(sb+8,0);store64(sb+64,0x7fffffffffffffff);store64(sb+72,-1);store64(sb+112,sd);
                k=k+1;
            }
            let arena=m_state();
            m_restore(saved);
            puppy_ar_race_arena=arena;
            puppy_ar_race_slots=slots;
            puppy_ar_race_count=n_slots;
            puppy_ar_race_cols=cols;
            puppy_ar_race_rows=rows;
            puppy_ar_race_board_id=puppy_snapshot(bid);
            puppy_ar_race_bw=bw;
            puppy_ar_race_bh=bh;
            puppy_ar_race_base_seed=base_seed;
            puppy_ar_race_preserve=preserve_existing;
            puppy_ar_race_paused=0;
            puppy_ar_race_active=1;
            puppy_ar_race_winner=0;
            puppy_ar_race_parallel=1;
            puppy_ar_race_shm=shm;
            puppy_ar_race_shm_bytes=shm_bytes;
            puppy_ar_race_pids=pids;
            puppy_ar_race_seqs=seqs;
            puppy_ar_race_tmpl_ctx=tmpl_ctx;
            puppy_ar_race_net_names=net_names;
            puppy_ar_race_net_cnt=net_cnt;
            puppy_ar_race_max_w=puppy_ar_min(n_slots,puppy_ar_cpu_count());
            puppy_ar_race_running=0;
            puppy_ar_race_next_launch=0;
            puppy_pcb_open=1;
            puppy_pcb_view_3d=0;
            puppy_ar_race_par_pump();
            return 1;
        }
    }

    let slots=puppy_ar_alloc(n_slots*160);
    let k=0;
    while k<n_slots {
        cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
        let sl=slots+k*160;
        let sd=base_seed+k;
        if opt_place {
            let b_clone=j_parse(j_encode(board));
            let pctx=puppy_plc_ctx_new(elec,b_clone,bw,bh);
            puppy_plc_init_seed(pctx,sd);
            store64(sl,0);
            store64(sl+8,sd);
            store64(sl+16,-1);
            store64(sl+24,0);
            store64(sl+32,0);
            store64(sl+128,load64(pctx+152));
            store64(sl+144,0);
            store64(sl+152,pctx);
        }else {
            let ctx=puppy_ar_ctx_new(elec,board,bw,bh,bclr,pads,holes);
            puppy_ar_set_seed(ctx,sd);
            puppy_ar_seed_fixed_and_decompose(ctx,preserve_existing);
            store64(sl,ctx);
            store64(sl+8,sd);
            store64(sl+16,0);
            store64(sl+24,0);
            store64(sl+32,0);
            store64(sl+104,load64(ctx+128));
            puppy_ar_race_update_slot_stats(sl);
        }
        k=k+1;
    }

    let arena=m_state();
    m_restore(saved);
    puppy_ar_race_arena=arena;
    puppy_ar_race_slots=slots;
    puppy_ar_race_count=n_slots;
    puppy_ar_race_cols=cols;
    puppy_ar_race_rows=rows;
    puppy_ar_race_board_id=puppy_snapshot(bid);
    puppy_ar_race_bw=bw;
    puppy_ar_race_bh=bh;
    puppy_ar_race_base_seed=base_seed;
    puppy_ar_race_preserve=preserve_existing;
    puppy_ar_race_paused=paused;
    puppy_ar_race_opt_place=opt_place;
    puppy_ar_race_active=1;
    puppy_ar_race_winner=0;
    puppy_pcb_open=1;
    puppy_pcb_view_3d=0;
    return 1;
}

fn puppy_ar_race_start_ex(board_wanted,base_seed,preserve_existing,paused,req_seeds,req_cols,req_rows) {
    return puppy_ar_race_start_full(board_wanted,base_seed,preserve_existing,paused,req_seeds,req_cols,req_rows,0);
}

fn puppy_ar_race_start(board_wanted,base_seed,preserve_existing,paused) {
    return puppy_ar_race_start_ex(board_wanted,base_seed,preserve_existing,paused,6,3,2);
}

fn puppy_ar_race_step_slot(k) {
    if !puppy_ar_race_active || !puppy_ar_race_slots || k<0 || k>=puppy_ar_race_count {return 0;}
    cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
    let sl=puppy_ar_race_slots+k*160;
    let stg=load64(sl+16);
    if stg>=6 {return 0;}
    if stg==-1 {
        let pctx=load64(sl+152);
        if !pctx {store64(sl+16,6);store64(sl+144,100);return 1;}
        let nm=16;if load64(pctx+32)>40 {nm=32;}
        puppy_plc_step(pctx,nm);
        let sa_step=load64(pctx+184);let sa_tot=load64(pctx+192);
        if sa_tot<1 {sa_tot=240;}
        store64(sl+128,load64(pctx+152));
        store64(sl+144,(sa_step*24)/sa_tot);
        if sa_step>=sa_tot {
            puppy_plc_legalize(pctx);
            let sa=m_state();m_restore(puppy_ar_race_arena);
            let elec=load64(pctx);let b_clone=load64(pctx+8);
            let bw=load64(pctx+16);let bh=load64(pctx+24);
            puppy_plc_apply_to_board(pctx,b_clone);
            let bclr=puppy_pcb_mm_to_um(j_get(b_clone,"clearance"),250);
            if bclr<100 {bclr=100;}
            let pads_k=cg_array();let holes_k=cg_array();
            let pl=pc_first(j_get(b_clone,"placements"));
            while pl {
                let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
                if comp {puppy_pcb_placement_world_pads(elec,pl,comp,0,pads_k,0);}
                pl=load64(pl+24);
            }
            let xy=m_take(16);
            let hl=pc_first(j_get(b_clone,"holes"));
            while hl {
                if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
                    let dr=m_take(24);
                    store64(dr,load64(xy));store64(dr+8,load64(xy+8));
                    store64(dr+16,puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000)/2);
                    cg_push(holes_k,dr);
                }
                hl=load64(hl+24);
            }
            let ctx=puppy_ar_ctx_new(elec,b_clone,bw,bh,bclr,pads_k,holes_k);
            puppy_ar_set_seed(ctx,load64(sl+8));
            puppy_ar_seed_fixed_and_decompose(ctx,0);
            puppy_ar_race_arena=m_state();m_restore(sa);
            store64(sl,ctx);
            store64(sl+16,0);store64(sl+24,0);store64(sl+32,0);
            store64(sl+104,load64(ctx+128));
            store64(sl+144,25);
            puppy_ar_race_update_slot_stats(sl);
            puppy_ar_race_update_winner();
        }
        return 1;
    }
    let ctx=load64(sl);
    let cc=load64(ctx+128);
    if cc<=0 {
        store64(sl+16,6);store64(sl+144,100);store64(ctx+384,-1);
        puppy_ar_race_update_slot_stats(sl);
        puppy_ar_race_update_winner();
        return 1;
    }

    if stg==0 {
        puppy_ar_build_capacity_mesh(ctx);
        store64(sl+16,1);store64(sl+24,0);store64(sl+32,0);store64(sl+144,8);
        puppy_ar_race_update_winner();
        return 1;
    }

    if stg==1 {
        let cur=load64(sl+24);let sp=load64(sl+32);
        if cur==0 && sp==0 {
            store64(ctx+256,puppy_ar_alloc(cc*8));store64(ctx+264,puppy_ar_alloc(cc*8));
            store64(ctx+272,puppy_ar_alloc(cc*8));store64(ctx+280,puppy_ar_alloc(cc*8));
            store64(ctx+288,puppy_ar_alloc(cc*8));store64(ctx+296,puppy_ar_alloc(cc*8));
            store64(ctx+304,puppy_ar_alloc(cc*8));store64(ctx+312,puppy_ar_alloc(cc*8));
            store64(ctx+320,puppy_ar_alloc(cc*8));
            let ncnt=load64(ctx+152);let S=ncnt*load64(ctx+392);let hcap=S*4+64;
            store64(sl+40,puppy_ar_alloc(S*8));
            store64(sl+48,puppy_ar_alloc(S*8));
            store64(sl+56,puppy_ar_alloc(S*8));
            store64(sl+64,puppy_ar_alloc(S+8));
            store64(sl+72,puppy_ar_alloc(hcap*16));
            store64(sl+80,hcap);
        }
        let g_buf=load64(sl+40);let ps_buf=load64(sl+48);let pe_buf=load64(sl+56);
        let cl_buf=load64(sl+64);let heap_buf=load64(sl+72);let hcap=load64(sl+80);
        if sp==0 {
            let end_c=cur+16;if end_c>cc {end_c=cc;}
            while cur<end_c {
                puppy_ar_hyper_route_one(ctx,cur,g_buf,ps_buf,pe_buf,cl_buf,heap_buf,hcap);
                cur=cur+1;
            }
            store64(sl+24,cur);
            store64(sl+144,8+(cur*12)/cc);
            if cur>=cc {store64(sl+32,1);store64(sl+24,0);}
            puppy_ar_race_update_winner();
            return 1;
        }
        if sp>=1 && sp<=3 {
            let ncnt=load64(ctx+152);let nodes=load64(ctx+144);let edges=load64(ctx+184);let ecnt=load64(ctx+192);
            let nused=load64(ctx+168);let nhist=load64(ctx+176);let eused=load64(ctx+208);
            let overfull=0;let u=0;
            while u<ncnt {
                if load64(nused+u*8)*100>load64(nodes+u*80+72) {
                    store64(nhist+u*8,load64(nhist+u*8)+1200);overfull=overfull+1;
                }
                u=u+1;
            }
            let ei=0;
            while ei<ecnt {
                let ep=edges+ei*80;
                if load64(eused+ei*8)*100>load64(ep+64) {
                    store64(ep+72,load64(ep+72)+1400);overfull=overfull+1;
                }
                ei=ei+1;
            }
            if !overfull {
                puppy_ar_race_free_slot_s1(sl);
                store64(sl+16,2);store64(sl+24,0);store64(sl+32,0);store64(sl+144,28);
            }else {
                let gp_n=load64(ctx+256);let gp_e=load64(ctx+272);let gp_len=load64(ctx+280);
                let rerip=puppy_ar_alloc(cc);
                let ci=0;
                while ci<cc {
                    let gl=load64(gp_len+ci*8);
                    if gl<=0 {store8(rerip+ci,1);}
                    else {
                        let pn=load64(gp_n+ci*8);let pe=load64(gp_e+ci*8);
                        let kk=0;let hit=0;
                        while kk<gl && !hit {
                            let nu=load64(pn+kk*8);let e2=load64(pe+kk*8);
                            if nu>=0 && load64(nused+nu*8)*100>load64(nodes+nu*80+72) {hit=1;}
                            if e2>=0 && load64(eused+e2*8)*100>load64(edges+e2*80+64) {hit=1;}
                            kk=kk+1;
                        }
                        if hit {store8(rerip+ci,1);}
                    }
                    ci=ci+1;
                }
                ci=0;while ci<cc {if load8(rerip+ci) {puppy_ar_hyper_unuse(ctx,ci);}ci=ci+1;}
                ci=0;while ci<cc {if load8(rerip+ci) {puppy_ar_hyper_route_one(ctx,ci,g_buf,ps_buf,pe_buf,cl_buf,heap_buf,hcap);}ci=ci+1;}
                puppy_ar_free(rerip,cc);
                sp=sp+1;
                store64(sl+32,sp);
                store64(sl+144,20+sp*2);
                if sp>3 {
                    puppy_ar_race_free_slot_s1(sl);
                    store64(sl+16,2);store64(sl+24,0);store64(sl+32,0);store64(sl+144,28);
                }
            }
            puppy_ar_race_update_winner();
            return 1;
        }
    }

    if stg==2 {
        puppy_ar_unravel_and_build_waypoints(ctx);
        store64(sl+16,3);store64(sl+24,0);store64(sl+32,0);store64(sl+144,35);
        puppy_ar_race_update_winner();
        return 1;
    }

    if stg==3 {
        let conn_ok=load64(ctx+320);
        let cur=load64(sl+24);
        let end_c=cur+3;if end_c>cc {end_c=cc;}
        while cur<end_c {
            store64(ctx+384,cur);
            store64(conn_ok+cur*8,puppy_ar_route_connection(ctx,cur));
            cur=cur+1;
        }
        store64(sl+24,cur);
        store64(sl+144,35+(cur*45)/cc);
        puppy_ar_race_update_slot_stats(sl);
        if cur>=cc {
            store64(sl+16,4);store64(sl+24,0);store64(sl+32,0);
        }
        puppy_ar_race_update_winner();
        return 1;
    }

    if stg==4 {
        let conn_ok=load64(ctx+320);
        let cur=load64(sl+24);let sp=load64(sl+32);
        while cur<cc && load64(conn_ok+cur*8) {cur=cur+1;}
        if cur<cc {
            store64(ctx+384,cur);
            puppy_ar_ripup_one(ctx,cur,sp);
            store64(sl+24,cur+1);
            puppy_ar_race_update_slot_stats(sl);
        }else {
            sp=sp+1;
            let rem_f=0;let ci2=0;
            while ci2<cc {if !load64(conn_ok+ci2*8) {rem_f=rem_f+1;}ci2=ci2+1;}
            if !rem_f || sp>=4 || (sp>=3 && rem_f>4) {
                puppy_ar_stitch_zones(ctx,1);
                store64(sl+16,5);store64(sl+24,0);store64(sl+32,0);store64(sl+144,85);
            }else {
                store64(sl+32,sp);store64(sl+24,0);
            }
        }
        puppy_ar_race_update_winner();
        return 1;
    }

    if stg==5 {
        let conn_ok=load64(ctx+320);
        let cur=load64(sl+24);
        let end_c=cur+8;if end_c>cc {end_c=cc;}
        while cur<end_c {
            if load64(conn_ok+cur*8) {
                store64(ctx+384,cur);
                puppy_ar_simplify_connection(ctx,cur);
            }
            cur=cur+1;
        }
        store64(sl+24,cur);
        store64(sl+144,85+(cur*15)/cc);
        puppy_ar_race_update_slot_stats(sl);
        if cur>=cc {
            store64(sl+16,6);store64(sl+144,100);store64(ctx+384,-1);
        }
        puppy_ar_race_update_winner();
        return 1;
    }

    return 0;
}

fn puppy_ar_race_all_done() {
    if !puppy_ar_race_active || !puppy_ar_race_slots {return 1;}
    let k=0;
    while k<puppy_ar_race_count {
        if load64(puppy_ar_race_slots+k*160+16)<6 {return 0;}
        k=k+1;
    }
    return 1;
}

fn puppy_ar_race_step_all(steps) {
    if !puppy_ar_race_active || !puppy_ar_race_slots {return 1;}
    if puppy_ar_race_parallel {
        puppy_ar_race_par_pump();
        return puppy_ar_race_all_done();
    }
    if steps<1 {steps=1;}
    let s=0;
    while s<steps {
        let k=0;
        while k<puppy_ar_race_count {
            puppy_ar_race_step_slot(k);
            k=k+1;
        }
        if puppy_ar_race_all_done() {s=steps;}else {s=s+1;}
    }
    return puppy_ar_race_all_done();
}

fn puppy_ar_race_finish_all() {
    if puppy_ar_race_parallel {
        while !puppy_ar_race_all_done() {
            puppy_ar_race_par_pump();
            if !puppy_ar_race_all_done() {puppy_ar_sleep_ms(15);}
        }
        return 1;
    }
    while !puppy_ar_race_all_done() {
        puppy_ar_race_step_all(1);
    }
    return 1;
}

fn puppy_ar_race_tick() {
    if !puppy_ar_race_active || !puppy_ar_race_slots {return 0;}
    if puppy_ar_race_parallel {return puppy_ar_race_par_pump();}
    if puppy_ar_race_paused {return 0;}
    if puppy_ar_race_all_done() {return 0;}
    let n=puppy_ar_race_count;if n<1 {return 0;}
    let per_tick=2;if n>=12 {per_tick=4;}
    let stepped=0;let tried=0;
    while tried<n && stepped<per_tick {
        let k=(puppy_ar_race_tick_rr+tried)%n;
        if load64(puppy_ar_race_slots+k*160+16)<6 {
            puppy_ar_race_step_slot(k);
            stepped=stepped+1;
        }
        tried=tried+1;
    }
    puppy_ar_race_tick_rr=(puppy_ar_race_tick_rr+1)%n;
    return stepped>0;
}

fn puppy_ar_race_apply_to_doc_ex(doc,slot_idx,keep_open) {
    if !puppy_ar_race_active || !puppy_ar_race_slots || !doc {return 0;}
    if slot_idx<0 || slot_idx>=puppy_ar_race_count {slot_idx=puppy_ar_race_winner;}
    if slot_idx<0 || slot_idx>=puppy_ar_race_count {slot_idx=0;}
    if puppy_ar_race_parallel {
        let sb=puppy_ar_race_shm+slot_idx*331776;
        if load64(sb)==0 {
            let sd=load64(sb+112);store64(sb,1);
            let pid=syscall(57,0,0,0,0,0,0);
            if pid==0 {puppy_ar_race_par_worker(puppy_ar_race_tmpl_ctx,puppy_ar_race_preserve,sd,sb);}
            else if pid>0 {store64(puppy_ar_race_pids+slot_idx*8,pid);puppy_ar_race_running=puppy_ar_race_running+1;}
        }
        while load64(sb)!=2 {
            puppy_ar_race_par_pump();
            if load64(sb)!=2 {puppy_ar_sleep_ms(10);}
        }
        let elec=puppy_netlist_electrical(doc);
        let bw="";if puppy_ar_race_board_id {bw=puppy_ar_race_board_id+24;}
        let board=puppy_pcb_find_board(elec,bw);
        if !board {if !keep_open {puppy_ar_race_close();}return 0;}
        cg_error=0;cg_work=0;cg_deadline=m_now()+120000;
        puppy_ar_serialize_shm(sb,board,puppy_ar_race_net_names,puppy_ar_race_net_cnt);
        if !keep_open {puppy_ar_race_close();}
        puppy_pcb_fit_pending=1;
        return 1;
    }
    while load64(puppy_ar_race_slots+slot_idx*160+16)<6 {
        puppy_ar_race_step_slot(slot_idx);
    }
    let sl=puppy_ar_race_slots+slot_idx*160;
    let ctx=load64(sl);
    if !ctx {return 0;}
    let elec=puppy_netlist_electrical(doc);
    let bw="";if puppy_ar_race_board_id {bw=puppy_ar_race_board_id+24;}
    let board=puppy_pcb_find_board(elec,bw);
    if !board {return 0;}
    let pctx=load64(sl+152);
    if pctx {puppy_plc_apply_to_board(pctx,board);}
    puppy_ar_serialize_ctx(ctx,board);
    if !keep_open {puppy_ar_race_close();}
    puppy_pcb_fit_pending=1;
    return 1;
}

fn puppy_ar_race_apply_to_doc(doc,slot_idx) {
    return puppy_ar_race_apply_to_doc_ex(doc,slot_idx,0);
}

fn puppy_ar_race_apply(slot_idx) {
    if !puppy_ar_race_active || !puppy_history {return 0;}
    let project=cad_project_open(puppy_history+24);
    let updated=j_parse(j_encode(project));
    if !puppy_ar_race_apply_to_doc(updated,slot_idx) {return 0;}
    puppy_push(updated);
    return puppy_title(updated,"Applied winning autoroute seed");
}
