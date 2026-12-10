// Constraint-Driven PCB Auto-Placer for PuppyCAD.
// Evaluates hard correctness rules (board outline, courtyard overlap, mounting holes,
// keepouts, edge locks) and pre-routing quality heuristics (signal HPWL, ratsnest
// crossings, decoupling proximity, perimeter alignment, 6x4 congestion hotspots)
// using pure integer micrometer (um) arithmetic (native + WASM safe).

fn puppy_plc_alloc(bytes) {
    if bytes<=0 {bytes=8;}
    let p=alloc(bytes);
    m_assert(p>0,"PCB placer out of memory");
    gui__zero(p,bytes);
    return p;
}

fn puppy_plc_free(ptr,bytes) {
    if ptr && bytes>0 {syscall(11,ptr,bytes,0,0,0,0);}
    return 0;
}

fn puppy_plc_rng(pctx) {
    let x=load64(pctx+96);
    if !x {x=0x9e3779b97f4a7c15;}
    x=x^(x<<13);
    x=x^(x>>7);
    x=x^(x<<17);
    if !x {x=0x517cc1b727220a95;}
    store64(pctx+96,x);
    return x&0x7fffffffffffffff;
}

fn puppy_plc_abs(v) {if v<0 {return 0-v;}return v;}
fn puppy_plc_min(a,b) {if a<b {return a;}return b;}
fn puppy_plc_max(a,b) {if a>b {return a;}return b;}
fn puppy_plc_snap500(v) {
    if v>=0 {return ((v+250)/500)*500;}
    return 0-((0-v+250)/500)*500;
}

fn puppy_plc_starts_with(s,pfx) {
    if !s || !pfx {return 0;}
    let ls=m_len(s);let lp=m_len(pfx);
    if ls<lp {return 0;}
    return m_eq(m_slice(s,lp),pfx);
}

fn puppy_plc_is_diff_net(nid) {
    if !nid {return 0;}
    let n=m_len(nid);
    if n>=3 {
        let s3=m_slice(nid+n-3,3);
        if m_eq(s3,"_DP") || m_eq(s3,"_DM") || m_eq(s3,"D_P") || m_eq(s3,"D_N") {return 1;}
    }
    if n>=2 {
        let s2=m_slice(nid+n-2,2);
        if m_eq(s2,"_P") || m_eq(s2,"_N") {return 1;}
    }
    return 0;
}

fn puppy_plc_world_box(x,y,rot,side,bx0,by0,bx1,by1,out4) {
    let pt=m_take(16);
    let min_x=0;let min_y=0;let max_x=0;let max_y=0;
    let c=0;
    while c<4 {
        let lx=bx0;let ly=by0;
        if c==1 || c==2 {lx=bx1;}
        if c==2 || c==3 {ly=by1;}
        puppy_pcb_rot_pt(lx,ly,rot,side,pt);
        let wx=x+load64(pt);let wy=y+load64(pt+8);
        if c==0 {min_x=wx;max_x=wx;min_y=wy;max_y=wy;}
        else {
            if wx<min_x {min_x=wx;}if wx>max_x {max_x=wx;}
            if wy<min_y {min_y=wy;}if wy>max_y {max_y=wy;}
        }
        c=c+1;
    }
    store64(out4,min_x);store64(out4+8,min_y);
    store64(out4+16,max_x);store64(out4+24,max_y);
    return 1;
}

fn puppy_plc_seg_cross(ax,ay,bx,by,cx,cy,dx,dy) {
    if puppy_plc_max(ax,bx)<puppy_plc_min(cx,dx) || puppy_plc_max(cx,dx)<puppy_plc_min(ax,bx) {return 0;}
    if puppy_plc_max(ay,by)<puppy_plc_min(cy,dy) || puppy_plc_max(cy,dy)<puppy_plc_min(ay,by) {return 0;}
    let abx=bx-ax;let aby=by-ay;
    let cdx=dx-cx;let cdy=dy-cy;
    let c1=abx*(cy-ay)-aby*(cx-ax);
    let c2=abx*(dy-ay)-aby*(dx-ax);
    let c3=cdx*(ay-cy)-cdy*(ax-cx);
    let c4=cdx*(by-cy)-cdy*(bx-cx);
    return ((c1>0 && c2<0) || (c1<0 && c2>0)) && ((c3>0 && c4<0) || (c3<0 && c4>0));
}

fn puppy_plc_ctx_new(elec,board,bw,bh) {
    let pctx=puppy_plc_alloc(256);
    store64(pctx,elec);store64(pctx+8,board);
    store64(pctx+16,bw);store64(pctx+24,bh);
    store64(pctx+192,240);

    // Registration-locked components (componentA/B or refA/B)
    let reg_lock=j_object();
    let rchk=pc_first(j_get(board,"registrationChecks"));
    while rchk {
        let ca=j_string(rchk,"componentA");if !m_len(ca) {ca=j_string(rchk,"compA");}
        if !m_len(ca) {ca=j_string(rchk,"refA");}
        let cb=j_string(rchk,"componentB");if !m_len(cb) {cb=j_string(rchk,"compB");}
        if !m_len(cb) {cb=j_string(rchk,"refB");}
        if m_len(ca) {cg_j_int(reg_lock,ca,1);}
        if m_len(cb) {cg_j_int(reg_lock,cb,1);}
        rchk=load64(rchk+24);
    }

    // Placements
    let pls=j_get(board,"placements");
    let nc=cg_j_count(pls);
    let comps=puppy_plc_alloc(puppy_plc_max(nc,1)*144);
    let comp_idx_map=j_object();
    let xy=m_take(16);let body=m_take(32);
    let ci=0;let pl=pc_first(pls);
    while pl {
        let cid=j_string(pl,"component_id");
        let comp=puppy_netlist_find_component(elec,cid);
        if comp {
            let rec=comps+ci*144;
            store64(rec,pl);store64(rec+8,comp);
            let px=bw/2;let py=bh/2;
            if puppy_pcb_xy_um(j_get(pl,"at"),xy) {px=load64(xy);py=load64(xy+8);}
            let rot=puppy_pcb_norm_rot(j_integer(pl,"rotation"));
            let side=1;if m_eq(j_string(pl,"side"),"back") {side=-1;}
            store64(rec+16,px);store64(rec+24,py);
            store64(rec+32,rot);store64(rec+40,side);
            store64(rec+96,px);store64(rec+104,py);store64(rec+112,rot);

            let fp=puppy_pcb_infer_footprint(comp,j_string(pl,"footprint"));
            store64(rec+136,fp);
            let lpads=puppy_pcb_footprint_pads(comp,fp,body);
            let bx0=load64(body);let by0=load64(body+8);
            let bx1=load64(body+16);let by1=load64(body+24);
            let has_tht=0;
            let pi=0;let np=cg_count(lpads);
            while pi<np {
                let lp=cg_at(lpads,pi);
                let lx=load64(lp+8);let ly=load64(lp+16);
                let hw=load64(lp+24)/2;let hh=load64(lp+32)/2;
                if lx-hw<bx0 {bx0=lx-hw;}if lx+hw>bx1 {bx1=lx+hw;}
                if ly-hh<by0 {by0=ly-hh;}if ly+hh>by1 {by1=ly+hh;}
                if load64(lp+40)>0 {has_tht=1;}
                pi=pi+1;
            }
            let p_bx0=bx0;let p_by0=by0;let p_bx1=bx1;let p_by1=by1;
            let pat=j_get(comp,"landPattern");
            let crt=j_get(pat,"courtyard");
            if crt && j_kind(crt)==4 {
                let cmin=m_take(16);let cmax=m_take(16);
                if puppy_pcb_xy_um(j_get(crt,"min"),cmin) && puppy_pcb_xy_um(j_get(crt,"max"),cmax) {
                    let cx0=load64(cmin);let cy0=load64(cmin+8);
                    let cx1=load64(cmax);let cy1=load64(cmax+8);
                    if cx0<p_bx0-1500 {cx0=p_bx0-1500;}if cy0<p_by0-1500 {cy0=p_by0-1500;}
                    if cx1>p_bx1+1500 {cx1=p_bx1+1500;}if cy1>p_by1+1500 {cy1=p_by1+1500;}
                    if cx0<bx0 {bx0=cx0;}if cy0<by0 {by0=cy0;}
                    if cx1>bx1 {bx1=cx1;}if cy1>by1 {by1=cy1;}
                }
            }else if crt && j_kind(crt)==3 {
                let e0=pc_first(crt);
                let e1=0;if e0 {e1=load64(e0+24);}
                let e2=0;if e1 {e2=load64(e1+24);}
                let e3=0;if e2 {e3=load64(e2+24);}
                if e3 {
                    let cx0=puppy_pcb_mm_to_um(e0,bx0);let cy0=puppy_pcb_mm_to_um(e1,by0);
                    let cx1=puppy_pcb_mm_to_um(e2,bx1);let cy1=puppy_pcb_mm_to_um(e3,by1);
                    if cx0<p_bx0-1500 {cx0=p_bx0-1500;}if cy0<p_by0-1500 {cy0=p_by0-1500;}
                    if cx1>p_bx1+1500 {cx1=p_bx1+1500;}if cy1>p_by1+1500 {cy1=p_by1+1500;}
                    if cx0<bx0 {bx0=cx0;}if cy0<by0 {by0=cy0;}
                    if cx1>bx1 {bx1=cx1;}if cy1>by1 {by1=cy1;}
                }
            }
            store64(rec+48,bx0);store64(rec+56,by0);
            store64(rec+64,bx1);store64(rec+72,by1);

            let flags=0;
            let jlk=j_get(pl,"locked");
            let ref=j_string(comp,"reference");
            if (jlk && j_value(jlk)) || j_integer(reg_lock,cid) || (m_len(ref) && j_integer(reg_lock,ref)) {
                flags=flags|1;
            }
            let epref=0;
            let ep_s=j_string(pl,"edge");
            if m_eq(ep_s,"west") || m_eq(ep_s,"left") {epref=1;}
            else if m_eq(ep_s,"east") || m_eq(ep_s,"right") {epref=2;}
            else if m_eq(ep_s,"south") || m_eq(ep_s,"bottom") {epref=3;}
            else if m_eq(ep_s,"north") || m_eq(ep_s,"top") {epref=4;}
            else if m_eq(ep_s,"any") {epref=5;}

            if epref>0 || puppy_plc_starts_with(fp,"USB") || puppy_plc_starts_with(fp,"JST")
                || puppy_plc_starts_with(fp,"PinHeader") || puppy_plc_starts_with(fp,"Header")
                || puppy_plc_starts_with(fp,"HEADER") || puppy_plc_starts_with(fp,"Molex")
                || puppy_plc_starts_with(fp,"AMASS") {
                flags=flags|2;
                if epref==0 {epref=5;}
            }
            if puppy_plc_starts_with(fp,"ESP32-WROOM") || puppy_plc_starts_with(fp,"ESP32-S3") {
                flags=flags|4;
            }
            if has_tht {flags=flags|8;}
            let pt_cnt=cg_j_count(j_get(comp,"pins"));
            let c0=0;if m_len(ref) {c0=load8(ref);}
            if pt_cnt==2 && c0==67 {flags=flags|16;}
            if c0==85 || pt_cnt>=5 {flags=flags|32;}

            store64(rec+80,flags);
            store64(rec+88,epref);
            store64(rec+120,-1);
            cg_j_int(comp_idx_map,cid,ci+1);
            if m_len(ref) {cg_j_int(comp_idx_map,ref,ci+1);}
            ci=ci+1;
        }
        pl=load64(pl+24);
    }
    store64(pctx+32,ci);store64(pctx+40,comps);
    let sa_tot=puppy_plc_max(240,ci*5);
    store64(pctx+192,sa_tot);

    // Mounting holes
    let h_arr=j_get(board,"holes");let hc=cg_j_count(h_arr);
    let holes=puppy_plc_alloc(puppy_plc_max(hc,1)*24);
    let hi=0;let hl=pc_first(h_arr);
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            let hp=holes+hi*24;
            store64(hp,load64(xy));store64(hp+8,load64(xy+8));
            store64(hp+16,puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000)/2);
            hi=hi+1;
        }
        hl=load64(hl+24);
    }
    store64(pctx+48,holes);store64(pctx+56,hi);

    // Component keepouts (+1 slot for automatic mezzanine bay keepout)
    let k_arr=j_get(board,"keepouts");let kc=cg_j_count(k_arr);
    let keepouts=puppy_plc_alloc((kc+2)*40);
    let ki=0;let ko=pc_first(k_arr);
    while ko {
        let allow_c=j_get(ko,"allowComponents");
        if !allow_c || !j_value(allow_c) {
            let kmin=m_take(16);let kmax=m_take(16);
            if puppy_pcb_xy_um(j_get(ko,"min"),kmin) && puppy_pcb_xy_um(j_get(ko,"max"),kmax) {
                let kp=keepouts+ki*40;
                store64(kp,load64(kmin));store64(kp+8,load64(kmin+8));
                store64(kp+16,load64(kmax));store64(kp+24,load64(kmax+8));
                let ex_ci=-1;
                let ex_ref=j_string(ko,"excludeRef");
                if m_len(ex_ref) {
                    let idx1=j_integer(comp_idx_map,ex_ref);
                    if idx1>0 {
                        ex_ci=idx1-1;
                        let ex_rec=comps+ex_ci*144;
                        store64(ex_rec+80,load64(ex_rec+80)|1);
                    }
                }
                store64(kp+32,ex_ci);
                ki=ki+1;
            }
        }
        ko=load64(ko+24);
    }
    // Automatic mezzanine bay keepout if >=2 registration-locked connectors form a span >10mm
    let reg_cnt=0;let rmx0=0;let rmy0=0;let rmx1=0;let rmy1=0;
    let ri=0;
    while ri<ci {
        let rec=comps+ri*144;
        let rc=load64(rec+8);
        let rcid=j_string(rc,"id");let rref=j_string(rc,"reference");
        if j_integer(reg_lock,rcid) || (m_len(rref) && j_integer(reg_lock,rref)) {
            let rx=load64(rec+16);let ry=load64(rec+24);
            if reg_cnt==0 {rmx0=rx;rmx1=rx;rmy0=ry;rmy1=ry;}
            else {
                if rx<rmx0 {rmx0=rx;}if rx>rmx1 {rmx1=rx;}
                if ry<rmy0 {rmy0=ry;}if ry>rmy1 {rmy1=ry;}
            }
            reg_cnt=reg_cnt+1;
        }
        ri=ri+1;
    }
    if reg_cnt>=2 && rmx1-rmx0>10000 {
        let mx0=rmx0-2000;let mx1=rmx1+2000;
        let my0=rmy0-2000;let my1=rmy1+2000;
        let h_i=0;
        while h_i<hi {
            let hp=holes+h_i*24;
            let hx=load64(hp);let hy=load64(hp+8);
            if hx>=rmx0-3000 && hx<=rmx1+3000 && hy<my0 && hy>=my0-30000 {
                if hy-1500<my0 {my0=hy-1500;}
            }
            h_i=h_i+1;
        }
        let kp=keepouts+ki*40;
        store64(kp,mx0);store64(kp+8,my0);
        store64(kp+16,mx1);store64(kp+24,my1);
        store64(kp+32,-2);
        ki=ki+1;
    }
    store64(pctx+64,keepouts);store64(pctx+72,ki);

    // Zone nets (excluded from placement wirelength so poured planes don't collapse components)
    let zone_nets=j_object();
    let zn=pc_first(j_get(board,"zones"));
    while zn {
        let nid=j_string(zn,"net_id");
        if m_len(nid) {cg_j_int(zone_nets,nid,1);}
        zn=load64(zn+24);
    }

    // Signal connectivity edges (star/chain per non-zone net)
    let edge_cap=64;let edges=puppy_plc_alloc(edge_cap*40);let ec=0;
    let nt=pc_first(j_get(elec,"nets"));
    while nt {
        let nid=j_string(nt,"id");
        let nname=j_string(nt,"name");
        if m_len(nid) && !j_integer(zone_nets,nid) && (!m_len(nname) || !j_integer(zone_nets,nname)) {
            let net_cs=m_take(128);let n_u=0;
            let conns=pc_first(j_get(nt,"endpoints"));
            while conns && n_u<12 {
                let cid2=j_string(conns,"component_id");
                let idx1=j_integer(comp_idx_map,cid2);
                if idx1>0 {
                    let idx0=idx1-1;
                    let dup=0;let u=0;
                    while u<n_u {if load64(net_cs+u*8)==idx0 {dup=1;}u=u+1;}
                    if !dup {store64(net_cs+n_u*8,idx0);n_u=n_u+1;}
                }
                conns=load64(conns+24);
            }
            if n_u>=2 {
                let wt=1;
                if puppy_plc_is_diff_net(nid) || puppy_plc_is_diff_net(nname) {wt=2;}
                // Pick first IC as star hub if present
                let hub=load64(net_cs);let u=0;
                while u<n_u {
                    let cand=load64(net_cs+u*8);
                    if load64(comps+cand*144+80)&32 {hub=cand;u=n_u;}
                    u=u+1;
                }
                u=0;
                while u<n_u {
                    let dst=load64(net_cs+u*8);
                    if dst!=hub {
                        if ec>=edge_cap {
                            let ncap=edge_cap*2;
                            let ne=puppy_plc_alloc(ncap*40);
                            m_copy(ne,edges,ec*40);
                            puppy_plc_free(edges,edge_cap*40);
                            edges=ne;edge_cap=ncap;
                        }
                        let ep=edges+ec*40;
                        store64(ep,hub);store64(ep+8,dst);store64(ep+16,wt);
                        ec=ec+1;
                        // Link decap anchor_ci -> hub IC
                        let f_dst=load64(comps+dst*144+80);
                        let f_hub=load64(comps+hub*144+80);
                        if (f_dst&16) && (f_hub&32) && load64(comps+dst*144+120)<0 {
                            store64(comps+dst*144+120,hub);
                        }
                    }
                    u=u+1;
                }
            }
        }
        nt=load64(nt+24);
    }
    store64(pctx+80,edges);store64(pctx+88,ec);
    store64(pctx+112,puppy_plc_alloc(puppy_plc_max(ci,1)*24));
    store64(pctx+120,0x7fffffffffffffff);
    store64(pctx+128,999999);
    return pctx;
}

fn puppy_plc_ctx_free(pctx) {
    if !pctx {return 0;}
    let nc=load64(pctx+32);
    puppy_plc_free(load64(pctx+40),puppy_plc_max(nc,1)*144);
    puppy_plc_free(load64(pctx+48),puppy_plc_max(load64(pctx+56),1)*24);
    puppy_plc_free(load64(pctx+64),puppy_plc_max(load64(pctx+72)+2,2)*40);
    puppy_plc_free(load64(pctx+80),puppy_plc_max(load64(pctx+88),1)*40);
    puppy_plc_free(load64(pctx+112),puppy_plc_max(nc,1)*24);
    puppy_plc_free(pctx,256);
    return 1;
}

fn puppy_plc_save_best(pctx) {
    let nc=load64(pctx+32);let comps=load64(pctx+40);let bs=load64(pctx+112);
    let i=0;
    while i<nc {
        let rec=comps+i*144;let dst=bs+i*24;
        store64(dst,load64(rec+16));
        store64(dst+8,load64(rec+24));
        store64(dst+16,load64(rec+32));
        i=i+1;
    }
    store64(pctx+120,load64(pctx+152));
    store64(pctx+128,load64(pctx+160));
    store64(pctx+136,load64(pctx+168));
    store64(pctx+144,load64(pctx+176));
    return 1;
}

fn puppy_plc_load_best(pctx) {
    let nc=load64(pctx+32);let comps=load64(pctx+40);let bs=load64(pctx+112);
    let i=0;
    while i<nc {
        let rec=comps+i*144;let src=bs+i*24;
        store64(rec+16,load64(src));
        store64(rec+24,load64(src+8));
        store64(rec+32,load64(src+16));
        i=i+1;
    }
    return 1;
}

fn puppy_plc_eval(pctx,out_vio,out_hpwl,out_cross) {
    let bw=load64(pctx+16);let bh=load64(pctx+24);
    let nc=load64(pctx+32);let comps=load64(pctx+40);
    let hc=load64(pctx+56);let holes=load64(pctx+48);
    let kc=load64(pctx+72);let keepouts=load64(pctx+64);
    let ec=load64(pctx+88);let edges=load64(pctx+80);

    let boxes=m_take(puppy_plc_max(nc,1)*32);
    let i=0;
    while i<nc {
        let rec=comps+i*144;
        store64(rec+128,0);
        puppy_plc_world_box(load64(rec+16),load64(rec+24),load64(rec+32),load64(rec+40),
            load64(rec+48),load64(rec+56),load64(rec+64),load64(rec+72),boxes+i*32);
        i=i+1;
    }

    let vio=0;let pen_hard=0;let soft=0;

    // 1. Board bounds + edge locks + keepouts + mounting holes
    i=0;
    while i<nc {
        let rec=comps+i*144;
        let fl=load64(rec+80);
        let epref=load64(rec+88);
        if !(fl&1) {
        let bx=boxes+i*32;
        let x0=load64(bx);let y0=load64(bx+8);let x1=load64(bx+16);let y1=load64(bx+24);

        let ins_w=1500;let ins_e=1500;let ins_s=1500;let ins_n=1500;
        if fl&2 {
            let dw=x0;let de=bw-x1;let ds=y0;let dn=bh-y1;
            let md=dw;let me=1;
            if de<md {md=de;me=2;}if ds<md {md=ds;me=3;}if dn<md {md=dn;me=4;}
            if epref>=1 && epref<=4 {me=epref;}
            if me==1 {ins_w=500;}else if me==2 {ins_e=500;}
            else if me==3 {ins_s=500;}else {ins_n=500;}
        }
        if x0<ins_w {vio=vio+1;pen_hard=pen_hard+(ins_w-x0)*4;store64(rec+128,1);}
        if x1>bw-ins_e {vio=vio+1;pen_hard=pen_hard+(x1-(bw-ins_e))*4;store64(rec+128,1);}
        if y0<ins_s {vio=vio+1;pen_hard=pen_hard+(ins_s-y0)*4;store64(rec+128,1);}
        if y1>bh-ins_n {vio=vio+1;pen_hard=pen_hard+(y1-(bh-ins_n))*4;store64(rec+128,1);}

        if epref==1 && x0>2500 {vio=vio+1;pen_hard=pen_hard+(x0-2500)*2;store64(rec+128,1);}
        else if epref==2 && bw-x1>2500 {vio=vio+1;pen_hard=pen_hard+(bw-x1-2500)*2;store64(rec+128,1);}
        else if epref==3 && y0>2500 {vio=vio+1;pen_hard=pen_hard+(y0-2500)*2;store64(rec+128,1);}
        else if epref==4 && bh-y1>2500 {vio=vio+1;pen_hard=pen_hard+(bh-y1-2500)*2;store64(rec+128,1);}
        else if epref==5 {
            let md=puppy_plc_min(puppy_plc_min(puppy_plc_abs(x0-600),puppy_plc_abs(bw-600-x1)),
                puppy_plc_min(puppy_plc_abs(y0-600),puppy_plc_abs(bh-600-y1)));
            soft=soft+(md/20);
        }

        if fl&4 {
            // RF module prefers perimeter antenna edge
            let md=puppy_plc_min(puppy_plc_min(puppy_plc_abs(x0-1500),puppy_plc_abs(bw-1500-x1)),
                puppy_plc_min(puppy_plc_abs(y0-1500),puppy_plc_abs(bh-1500-y1)));
            soft=soft+(md/30);
        }

        // Mounting holes (hole radius + 900 um clearance)
        let hi=0;
        while hi<hc {
            let hp=holes+hi*24;
            let hx=load64(hp);let hy=load64(hp+8);let hr=load64(hp+16)+900;
            if x1>hx-hr && x0<hx+hr && y1>hy-hr && y0<hy+hr {
                let ox=puppy_plc_min(x1,hx+hr)-puppy_plc_max(x0,hx-hr);
                let oy=puppy_plc_min(y1,hy+hr)-puppy_plc_max(y0,hy-hr);
                vio=vio+1;pen_hard=pen_hard+(ox+oy)*4;store64(rec+128,1);
            }
            hi=hi+1;
        }

        // Component keepouts
        let ki=0;
        while ki<kc {
            let kp=keepouts+ki*40;
            let ex_ci=load64(kp+32);
            if ex_ci!=i && !(ex_ci==-2 && (fl&1)) {
                let kx0=load64(kp);let ky0=load64(kp+8);let kx1=load64(kp+16);let ky1=load64(kp+24);
                if x1>kx0 && x0<kx1 && y1>ky0 && y0<ky1 {
                    let ox=puppy_plc_min(x1,kx1)-puppy_plc_max(x0,kx0);
                    let oy=puppy_plc_min(y1,ky1)-puppy_plc_max(y0,ky0);
                    vio=vio+1;pen_hard=pen_hard+(ox+oy)*4;store64(rec+128,1);
                }
            }
            ki=ki+1;
        }
        }
        i=i+1;
    }

    // 2. Pairwise courtyard overlap (700 um clearance, 450 um on dense >40-part boards)
    let clr=700;if nc>40 {clr=450;}
    i=0;
    while i<nc {
        let ra=comps+i*144;let sa=load64(ra+40);let ta=load64(ra+80)&8;
        let ba=boxes+i*32;
        let ax0=load64(ba);let ay0=load64(ba+8);let ax1=load64(ba+16);let ay1=load64(ba+24);
        let j=i+1;
        while j<nc {
            let rb=comps+j*144;let sb=load64(rb+40);let tb=load64(rb+80)&8;
            if sa==sb || ta || tb {
                let bb=boxes+j*32;
                let bx0=load64(bb);let by0=load64(bb+8);let bx1=load64(bb+16);let by1=load64(bb+24);
                if ax1+clr>bx0 && bx1+clr>ax0 && ay1+clr>by0 && by1+clr>ay0 {
                    let ox=puppy_plc_min(ax1+clr,bx1+clr)-puppy_plc_max(ax0,bx0);
                    let oy=puppy_plc_min(ay1+clr,by1+clr)-puppy_plc_max(ay0,by0);
                    if ox>0 && oy>0 {
                        vio=vio+1;
                        pen_hard=pen_hard+puppy_plc_min(ox,oy)*8+2000;
                        store64(ra+128,1);store64(rb+128,1);
                    }
                }
            }
            j=j+1;
        }
        i=i+1;
    }

    // 3. Decoupling cap proximity to anchor IC
    i=0;
    while i<nc {
        let rec=comps+i*144;
        let anc=load64(rec+120);
        if anc>=0 && anc<nc {
            let ar=comps+anc*144;
            let dist=puppy_plc_abs(load64(rec+16)-load64(ar+16))+puppy_plc_abs(load64(rec+24)-load64(ar+24));
            if dist>7000 {soft=soft+(dist-7000)/10;}
        }
        i=i+1;
    }

    // 4. Weighted signal HPWL + coarse 6x4 congestion grid + ratsnest crossings
    let hpwl_um=0;
    let grid=m_take(24*8);
    let gw=bw/6;if gw<1000 {gw=1000;}
    let gh=bh/4;if gh<1000 {gh=1000;}
    let ei=0;
    while ei<ec {
        let ep=edges+ei*40;
        let ra=comps+load64(ep)*144;let rb=comps+load64(ep+8)*144;
        let wt=load64(ep+16);
        let ax=load64(ra+16);let ay=load64(ra+24);
        let bx=load64(rb+16);let by=load64(rb+24);
        let d_um=puppy_plc_abs(ax-bx)+puppy_plc_abs(ay-by);
        hpwl_um=hpwl_um+d_um;
        soft=soft+(d_um*wt)/10;
        let mx=(ax+bx)/2;let my=(ay+by)/2;
        let gx=mx/gw;if gx<0 {gx=0;}if gx>5 {gx=5;}
        let gy=my/gh;if gy<0 {gy=0;}if gy>3 {gy=3;}
        let gidx=gy*6+gx;
        store64(grid+gidx*8,load64(grid+gidx*8)+1);
        ei=ei+1;
    }
    let gi=0;
    while gi<24 {
        let cnt=load64(grid+gi*8);
        if cnt>4 {let ex=cnt-4;soft=soft+ex*ex*1800;}
        gi=gi+1;
    }

    let cross=0;
    let lim_e=ec;if lim_e>64 {lim_e=64;}
    let e1=0;
    while e1<lim_e {
        let p1=edges+e1*40;
        let a1=load64(p1);let b1=load64(p1+8);
        let r1a=comps+a1*144;let r1b=comps+b1*144;
        let ax=load64(r1a+16);let ay=load64(r1a+24);
        let bx=load64(r1b+16);let by=load64(r1b+24);
        let e2=e1+1;
        while e2<lim_e {
            let p2=edges+e2*40;
            let a2=load64(p2);let b2=load64(p2+8);
            if a1!=a2 && a1!=b2 && b1!=a2 && b1!=b2 {
                let r2a=comps+a2*144;let r2b=comps+b2*144;
                if puppy_plc_seg_cross(ax,ay,bx,by,load64(r2a+16),load64(r2a+24),load64(r2b+16),load64(r2b+24)) {
                    cross=cross+1;
                }
            }
            e2=e2+1;
        }
        e1=e1+1;
    }
    soft=soft+cross*3500;

    let hpwl_mm=(hpwl_um+500)/1000;
    let total=vio*100000000+pen_hard+soft;
    store64(pctx+152,total);
    store64(pctx+160,vio);
    store64(pctx+168,hpwl_mm);
    store64(pctx+176,cross);
    if out_vio {store64(out_vio,vio);}
    if out_hpwl {store64(out_hpwl,hpwl_mm);}
    if out_cross {store64(out_cross,cross);}
    return total;
}

fn puppy_plc_init_seed(pctx,seed) {
    store64(pctx+104,seed);
    let s=seed+1;
    store64(pctx+96,(s*0x9e3779b97f4a7c15)^0x517cc1b727220a95);
    store64(pctx+184,0);
    let bw=load64(pctx+16);let bh=load64(pctx+24);
    let nc=load64(pctx+32);let comps=load64(pctx+40);
    if nc<=0 {
        puppy_plc_eval(pctx,0,0,0);
        puppy_plc_save_best(pctx);
        return 1;
    }

    // Find primary RF / largest movable IC
    let big_i=-1;let big_area=0;
    let i=0;
    while i<nc {
        let rec=comps+i*144;
        let fl=load64(rec+80);
        if !(fl&1) {
            let w=load64(rec+64)-load64(rec+48);
            let h=load64(rec+72)-load64(rec+56);
            let area=w*h;
            if fl&4 {area=area*4;}
            if big_i<0 || area>big_area {big_i=i;big_area=area;}
        }
        i=i+1;
    }

    let edge_order=seed%4;
    let edge_cur=0;
    let box4=m_take(32);

    i=0;
    while i<nc {
        let rec=comps+i*144;
        let fl=load64(rec+80);
        if fl&1 {
            // Locked: keep original pose
        }else if i==big_i {
            let rot=((seed%4)*90)%360;
            let q=seed%6;
            let tx=(bw*30)/100;let ty=(bh*62)/100;
            if q==1 {tx=(bw*30)/100;ty=(bh*34)/100;}
            else if q==2 {tx=(bw*42)/100;ty=(bh*64)/100;}
            else if q==3 {tx=(bw*36)/100;ty=(bh*26)/100;}
            else if q==4 {tx=(bw*24)/100;ty=(bh*50)/100;}
            else if q==5 {tx=(bw*40)/100;ty=(bh*44)/100;}
            if tx<16000 {tx=16000;}if tx>bw-16000 {tx=bw-16000;}
            if ty<16000 {ty=16000;}if ty>bh-16000 {ty=bh-16000;}
            // Verify against keepouts & bounds; scan safe grid if needed
            let hc_b=load64(pctx+56);let holes_b=load64(pctx+48);
            let kc_b=load64(pctx+72);let ko_b=load64(pctx+64);
            let found_b=0;let try_i=0;
            let gx_b=puppy_plc_snap500(tx);let gy_b=puppy_plc_snap500(ty);let gr_b=rot;
            while try_i<2 && !found_b {
                let c_x=gx_b;let c_y=gy_b;let c_r=gr_b;
                let step_b=0;
                if try_i==1 {c_x=16000;c_y=16000;}
                while c_x<=bw-16000 && !found_b {
                    c_y=gy_b;if try_i==1 {c_y=16000;}
                    while c_y<=bh-16000 && !found_b {
                        let rk=0;
                        while rk<4 && !found_b {
                            let tr=(gr_b+rk*90)%360;
                            puppy_plc_world_box(c_x,c_y,tr,load64(rec+40),
                                load64(rec+48),load64(rec+56),load64(rec+64),load64(rec+72),box4);
                            let x0b=load64(box4);let y0b=load64(box4+8);let x1b=load64(box4+16);let y1b=load64(box4+24);
                            let bad=x0b<1500 || x1b>bw-1500 || y0b<1500 || y1b>bh-1500;
                            let ki=0;
                            while ki<kc_b && !bad {
                                let kp=ko_b+ki*40;
                                if load64(kp+32)!=i && x1b>load64(kp) && x0b<load64(kp+16) && y1b>load64(kp+8) && y0b<load64(kp+24) {bad=1;}
                                ki=ki+1;
                            }
                            let hi=0;
                            while hi<hc_b && !bad {
                                let hp=holes_b+hi*24;let hr=load64(hp+16)+900;
                                if x1b>load64(hp)-hr && x0b<load64(hp)+hr && y1b>load64(hp+8)-hr && y0b<load64(hp+8)+hr {bad=1;}
                                hi=hi+1;
                            }
                            if !bad {tx=c_x;ty=c_y;rot=tr;found_b=1;}
                            rk=rk+1;
                        }
                        if try_i==0 {c_y=bh;}else {c_y=c_y+4000;}
                    }
                    if try_i==0 {c_x=bw;}else {c_x=c_x+4000;}
                }
                try_i=try_i+1;
            }
            store64(rec+16,puppy_plc_snap500(tx));
            store64(rec+24,puppy_plc_snap500(ty));
            store64(rec+32,rot);
        }else if fl&2 {
            let epref=load64(rec+88);
            let e_use=epref;
            if e_use<1 || e_use>4 {
                e_use=((edge_order+edge_cur)%4)+1;
                edge_cur=edge_cur+1;
            }
            let rot=0;let tx=bw/2;let ty=bh/2;
            let span_x=puppy_plc_max(bw-18000,6000);
            let span_y=puppy_plc_max(bh-18000,6000);
            let rx=9000+(puppy_plc_rng(pctx)%span_x);
            let ry=9000+(puppy_plc_rng(pctx)%span_y);
            if e_use==1 {rot=90;tx=5000;ty=ry;}
            else if e_use==2 {rot=270;tx=bw-5000;ty=ry;}
            else if e_use==3 {rot=0;tx=rx;ty=5000;}
            else {rot=180;tx=rx;ty=bh-5000;}
            puppy_plc_world_box(tx,ty,rot,load64(rec+40),
                load64(rec+48),load64(rec+56),load64(rec+64),load64(rec+72),box4);
            if e_use==1 {tx=tx+(600-load64(box4));}
            else if e_use==2 {tx=tx+(bw-600-load64(box4+16));}
            else if e_use==3 {ty=ty+(600-load64(box4+8));}
            else {ty=ty+(bh-600-load64(box4+24));}
            store64(rec+16,puppy_plc_snap500(tx));
            store64(rec+24,puppy_plc_snap500(ty));
            store64(rec+32,rot);
        }else {
            let span_x=puppy_plc_max(bw-14000,4000);
            let span_y=puppy_plc_max(bh-14000,4000);
            let tx=7000+(puppy_plc_rng(pctx)%span_x);
            let ty=7000+(puppy_plc_rng(pctx)%span_y);
            let rot=((puppy_plc_rng(pctx)%4)*90)%360;
            store64(rec+16,puppy_plc_snap500(tx));
            store64(rec+24,puppy_plc_snap500(ty));
            store64(rec+32,rot);
        }
        i=i+1;
    }

    puppy_plc_eval(pctx,0,0,0);
    puppy_plc_save_best(pctx);
    return 1;
}

fn puppy_plc_step(pctx,n_moves) {
    let nc=load64(pctx+32);
    if nc<=0 {store64(pctx+184,load64(pctx+192));return 1;}
    let comps=load64(pctx+40);
    let bw=load64(pctx+16);let bh=load64(pctx+24);
    let step=load64(pctx+184);
    let total_steps=load64(pctx+192);
    if total_steps<1 {total_steps=240;}

    let cur_sc=load64(pctx+152);
    let m=0;
    while m<n_moves && step<total_steps {
        let rem=total_steps-step;
        let rad=1000+(17000*rem)/total_steps;
        let temp=(35000*rem)/total_steps;

        let ci=puppy_plc_rng(pctx)%nc;
        let ra=comps+ci*144;
        if !(load64(ra+80)&1) {
            let old_x=load64(ra+16);let old_y=load64(ra+24);let old_r=load64(ra+32);
            let mv_kind=puppy_plc_rng(pctx)%10;
            let ci2=-1;let old_x2=0;let old_y2=0;let old_r2=0;

            if mv_kind<5 {
                // Slide within cooling radius
                let dx=(puppy_plc_rng(pctx)%(2*rad+1))-rad;
                let dy=(puppy_plc_rng(pctx)%(2*rad+1))-rad;
                let nx=puppy_plc_snap500(old_x+dx);
                let ny=puppy_plc_snap500(old_y+dy);
                if nx<2000 {nx=2000;}if nx>bw-2000 {nx=bw-2000;}
                if ny<2000 {ny=2000;}if ny>bh-2000 {ny=bh-2000;}
                store64(ra+16,nx);store64(ra+24,ny);
            }else if mv_kind<7 {
                // 90 deg rotation
                let nr=(old_r+90*((puppy_plc_rng(pctx)%3)+1))%360;
                store64(ra+32,nr);
            }else if mv_kind<9 {
                // Swap positions with another movable component
                let c2=puppy_plc_rng(pctx)%nc;
                let rb=comps+c2*144;
                if c2!=ci && !(load64(rb+80)&1) {
                    ci2=c2;old_x2=load64(rb+16);old_y2=load64(rb+24);old_r2=load64(rb+32);
                    store64(ra+16,old_x2);store64(ra+24,old_y2);
                    store64(rb+16,old_x);store64(rb+24,old_y);
                }
            }else {
                // Pull toward anchor IC or random connected neighbor
                let anc=load64(ra+120);
                if anc<0 && load64(pctx+88)>0 {
                    let e_i=puppy_plc_rng(pctx)%load64(pctx+88);
                    let ep=load64(pctx+80)+e_i*40;
                    if load64(ep)==ci {anc=load64(ep+8);}
                    else if load64(ep+8)==ci {anc=load64(ep);}
                }
                if anc>=0 && anc<nc {
                    let rb=comps+anc*144;
                    let nx=puppy_plc_snap500((old_x+load64(rb+16))/2);
                    let ny=puppy_plc_snap500((old_y+load64(rb+24))/2);
                    store64(ra+16,nx);store64(ra+24,ny);
                }
            }

            let new_sc=puppy_plc_eval(pctx,0,0,0);
            let new_vio=load64(pctx+160);
            let accept=0;
            if new_sc<=cur_sc {accept=1;}
            else if temp>0 {
                let diff=new_sc-cur_sc;
                if diff<temp && (puppy_plc_rng(pctx)%(diff+temp))<temp/2 {accept=1;}
            }
            if accept {
                cur_sc=new_sc;
                let b_vio=load64(pctx+128);let b_sc=load64(pctx+120);
                if new_vio<b_vio || (new_vio==b_vio && new_sc<b_sc) {
                    puppy_plc_save_best(pctx);
                }
            }else {
                store64(ra+16,old_x);store64(ra+24,old_y);store64(ra+32,old_r);
                if ci2>=0 {
                    let rb=comps+ci2*144;
                    store64(rb+16,old_x2);store64(rb+24,old_y2);store64(rb+32,old_r2);
                }
                store64(pctx+152,cur_sc);
            }
        }
        step=step+1;
        m=m+1;
    }
    store64(pctx+184,step);
    return 1;
}

fn puppy_plc_comp_vio(pctx,ci,cx,cy,crot,cside,boxes) {
    let bw=load64(pctx+16);let bh=load64(pctx+24);
    let nc=load64(pctx+32);let comps=load64(pctx+40);
    let hc=load64(pctx+56);let holes=load64(pctx+48);
    let kc=load64(pctx+72);let keepouts=load64(pctx+64);
    let rec=comps+ci*144;
    let fl=load64(rec+80);let epref=load64(rec+88);
    let sa=cside;let ta=fl&8;
    let b4=m_take(32);
    puppy_plc_world_box(cx,cy,crot,sa,load64(rec+48),load64(rec+56),load64(rec+64),load64(rec+72),b4);
    let x0=load64(b4);let y0=load64(b4+8);let x1=load64(b4+16);let y1=load64(b4+24);
    let ins_w=1500;let ins_e=1500;let ins_s=1500;let ins_n=1500;
    if fl&2 {ins_w=500;ins_e=500;ins_s=500;ins_n=500;}
    if x0<ins_w || x1>bw-ins_e || y0<ins_s || y1>bh-ins_n {return 1;}
    if epref==1 && x0>2500 {return 1;}
    if epref==2 && bw-x1>2500 {return 1;}
    if epref==3 && y0>2500 {return 1;}
    if epref==4 && bh-y1>2500 {return 1;}
    let hi=0;
    while hi<hc {
        let hp=holes+hi*24;let hx=load64(hp);let hy=load64(hp+8);let hr=load64(hp+16)+900;
        if x1>hx-hr && x0<hx+hr && y1>hy-hr && y0<hy+hr {return 1;}
        hi=hi+1;
    }
    let ki=0;
    while ki<kc {
        let kp=keepouts+ki*40;let ex_ci=load64(kp+32);
        if ex_ci!=ci && !(ex_ci==-2 && (fl&1)) {
            if x1>load64(kp) && x0<load64(kp+16) && y1>load64(kp+8) && y0<load64(kp+24) {return 1;}
        }
        ki=ki+1;
    }
    let clr=700;if nc>40 {clr=450;}
    let j=0;
    while j<nc {
        if j!=ci {
            let rb=comps+j*144;
            if sa==load64(rb+40) || ta || (load64(rb+80)&8) {
                let bb=boxes+j*32;
                if x1+clr>load64(bb) && load64(bb+16)+clr>x0 && y1+clr>load64(bb+8) && load64(bb+24)+clr>y0 {
                    return 1;
                }
            }
        }
        j=j+1;
    }
    return 0;
}

fn puppy_plc_legalize(pctx) {
    puppy_plc_load_best(pctx);
    let nc=load64(pctx+32);let comps=load64(pctx+40);
    let bw=load64(pctx+16);let bh=load64(pctx+24);
    let sc=puppy_plc_eval(pctx,0,0,0);
    let vio=load64(pctx+160);
    if vio==0 {puppy_plc_save_best(pctx);return 1;}

    let boxes=m_take(puppy_plc_max(nc,1)*32);
    let done_i=m_take(puppy_plc_max(nc,1));
    let i=0;
    while i<nc {
        let rec=comps+i*144;
        puppy_plc_world_box(load64(rec+16),load64(rec+24),load64(rec+32),load64(rec+40),
            load64(rec+48),load64(rec+56),load64(rec+64),load64(rec+72),boxes+i*32);
        i=i+1;
    }

    let dirs=m_take(16*8);
    store64(dirs,1);store64(dirs+8,0);store64(dirs+16,-1);store64(dirs+24,0);
    store64(dirs+32,0);store64(dirs+40,1);store64(dirs+48,0);store64(dirs+56,-1);
    store64(dirs+64,1);store64(dirs+72,1);store64(dirs+80,-1);store64(dirs+88,1);
    store64(dirs+96,1);store64(dirs+104,-1);store64(dirs+112,-1);store64(dirs+120,-1);

    let max_pass=4;let gstep=4000;
    if nc>40 {max_pass=5;gstep=2000;}
    let pass=0;
    while pass<max_pass && vio>0 {
        gui__zero(done_i,puppy_plc_max(nc,1));
        let more=1;
        while more {
            // Pick largest-area unvisited violating movable component
            let pick=-1;let pick_area=-1;let k=0;
            while k<nc {
                if !load8(done_i+k) {
                    let rk=comps+k*144;
                    if !(load64(rk+80)&1) && load64(rk+128) {
                        let area=(load64(rk+64)-load64(rk+48))*(load64(rk+72)-load64(rk+56));
                        if area>pick_area {pick=k;pick_area=area;}
                    }
                }
                k=k+1;
            }
            if pick<0 {
                more=0;
            }else {
            store8(done_i+pick,1);
            let rec=comps+pick*144;
            let fl=load64(rec+80);
            let best_x=load64(rec+16);let best_y=load64(rec+24);let best_r=load64(rec+32);let best_s=load64(rec+40);
            let found_ok=0;
            let ri=0;
            while ri<6 && !found_ok {
                let rad=1500+ri*2500;
                let di=0;
                while di<8 && !found_ok {
                    let nx=puppy_plc_snap500(best_x+load64(dirs+di*16)*rad);
                    let ny=puppy_plc_snap500(best_y+load64(dirs+di*16+8)*rad);
                    if nx>=2000 && nx<=bw-2000 && ny>=2000 && ny<=bh-2000 {
                        let rot_k=0;
                        while rot_k<4 && !found_ok {
                            let nr=(best_r+rot_k*90)%360;
                            if !puppy_plc_comp_vio(pctx,pick,nx,ny,nr,best_s,boxes) {
                                best_x=nx;best_y=ny;best_r=nr;found_ok=1;
                            }
                            rot_k=rot_k+1;
                        }
                    }
                    di=di+1;
                }
                ri=ri+1;
            }
            let allow_back=(!(fl&8) && !(fl&32) && !(fl&2));
            let side_try=0;
            while side_try<2 && !found_ok {
                let cs=best_s;if side_try==1 {cs=0-best_s;}
                if side_try==0 || allow_back {
                let gx=3500;
                while gx<=bw-3500 && !found_ok {
                    let gy=3500;
                    while gy<=bh-3500 && !found_ok {
                        let rot_k=0;
                        while rot_k<4 && !found_ok {
                            let nr=(best_r+rot_k*90)%360;
                            if !puppy_plc_comp_vio(pctx,pick,gx,gy,nr,cs,boxes) {
                                best_x=gx;best_y=gy;best_r=nr;best_s=cs;found_ok=1;
                            }
                            rot_k=rot_k+1;
                        }
                        gy=gy+gstep;
                    }
                    gx=gx+gstep;
                }
                }
                side_try=side_try+1;
            }
            store64(rec+16,best_x);store64(rec+24,best_y);store64(rec+32,best_r);store64(rec+40,best_s);
            puppy_plc_world_box(best_x,best_y,best_r,best_s,
                load64(rec+48),load64(rec+56),load64(rec+64),load64(rec+72),boxes+pick*32);
            }
        }
        sc=puppy_plc_eval(pctx,0,0,0);
        vio=load64(pctx+160);
        pass=pass+1;
    }
    puppy_plc_eval(pctx,0,0,0);
    puppy_plc_save_best(pctx);
    return 1;
}

fn puppy_plc_apply_to_board(pctx,board) {
    if !pctx || !board {return 0;}
    puppy_plc_load_best(pctx);
    let nc=load64(pctx+32);let comps=load64(pctx+40);
    let pls=j_get(board,"placements");
    let i=0;
    while i<nc {
        let rec=comps+i*144;
        let comp=load64(rec+8);
        let cid="";if comp {cid=j_string(comp,"id");}
        let pl=0;
        if pls && m_len(cid) {
            let p=pc_first(pls);
            while p && !pl {if m_eq(j_string(p,"component_id"),cid) {pl=p;}p=load64(p+24);}
        }
        if !pl {pl=load64(rec);}
        if pl {
            cg_j_set(pl,"at",puppy_pcb_make_xy_json(load64(rec+16),load64(rec+24)));
            cg_j_int(pl,"rotation",load64(rec+32));
            if load64(rec+40)<0 {cg_j_text(pl,"side","back");}
            else {cg_j_text(pl,"side","front");}
        }
        i=i+1;
    }
    return 1;
}

fn puppy_pcb_auto_place_seeded(doc,board_wanted,seed,num_seeds) {
    let elec=puppy_netlist_electrical(doc);
    let board=puppy_pcb_find_board(elec,board_wanted);
    if !board {cg_fail("Board not found for auto-placement");return 0;}
    if num_seeds<1 {num_seeds=6;}
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);

    let best_pctx=0;let best_vio=999999;let best_sc=0x7fffffffffffffff;
    let k=0;
    while k<num_seeds {
        let pctx=puppy_plc_ctx_new(elec,board,bw,bh);
        puppy_plc_init_seed(pctx,seed+k);
        puppy_plc_step(pctx,load64(pctx+192));
        puppy_plc_legalize(pctx);
        let vio=load64(pctx+128);let sc=load64(pctx+120);
        if !best_pctx || vio<best_vio || (vio==best_vio && sc<best_sc) {
            if best_pctx {puppy_plc_ctx_free(best_pctx);}
            best_pctx=pctx;best_vio=vio;best_sc=sc;
        }else {
            puppy_plc_ctx_free(pctx);
        }
        k=k+1;
    }
    if best_pctx {
        puppy_plc_apply_to_board(best_pctx,board);
        cg_j_set(board,"tracks",j_array());
        cg_j_set(board,"vias",j_array());
        puppy_plc_ctx_free(best_pctx);
    }
    return 1;
}
