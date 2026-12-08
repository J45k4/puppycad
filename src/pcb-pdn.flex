// Native 4-Layer Copper PDN DC Resistance Solver (20 C, SOR finite-difference on uniform grid).

fn puppy_pdn_f64_json(val_f64) {
    let scaled=f64_to_i64_round(f64_mul(val_f64,f64_from_i64(1000000)));
    return cg_json_number(scaled);
}

fn puppy_pdn_mark_pad_cells(active,via_mask,nx,ny,gx,gy,lmask,px,py,pw,ph,val) {
    let x0=(px-pw/2)/gx;let x1=(px+pw/2)/gx;
    let y0=(py-ph/2)/gy;let y1=(py+ph/2)/gy;
    if x0<0 {x0=0;}if x1>=nx {x1=nx-1;}
    if y0<0 {y0=0;}if y1>=ny {y1=ny-1;}
    let iy=y0;
    while iy<=y1 {
        let ix=x0;
        while ix<=x1 {
            let cell=iy*nx+ix;
            if lmask==15 {store8(via_mask+cell,1);}
            let l=0;
            while l<4 {
                if lmask&(1<<l) {
                    let idx=(l*ny+iy)*nx+ix;
                    let cur=load8(active+idx);
                    if val>cur {store8(active+idx,val);}
                }
                l=l+1;
            }
            ix=ix+1;
        }
        iy=iy+1;
    }
    return 1;
}

fn puppy_pdn_solve(project,req) {
    let out=j_object();
    let elec=puppy_netlist_electrical(project);
    let board_w=j_string(req,"board");
    let board=0;
    if m_len(board_w) {board=puppy_pcb_find_board(elec,board_w);}
    if !board {board=puppy_pcb_active_board(project);}
    if !board {cg_j_text(out,"status","error");cg_j_text(out,"error","No PCB board found");return out;}

    let pdn_req=j_get(req,"pdn");
    if !pdn_req || j_kind(pdn_req)!=4 {pdn_req=req;}
    let net_w=j_string(pdn_req,"net");
    let net=puppy_netlist_find_net(elec,net_w);
    if !net {cg_j_text(out,"status","error");cg_j_text(out,"error",m_cat("Net not found: ",net_w));return out;}
    let nid=j_string(net,"id");

    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);
    let grid_um=puppy_pcb_mm_to_um(j_get(pdn_req,"gridMm"),500);
    if grid_um<100 {grid_um=100;}
    while ((bw/grid_um+1)*(bh/grid_um+1))>24000 {grid_um=grid_um+100;}
    let nx=bw/grid_um+1;let ny=bh/grid_um+1;
    let plane_n=nx*ny;let total_n=4*plane_n;

    let active=m_take(total_n);gui__zero(active,total_n);
    let via_mask=m_take(plane_n);gui__zero(via_mask,plane_n);
    let xy=m_take(16);let xy2=m_take(16);

    // 1. Rasterize zones on nid
    let zn=pc_first(j_get(board,"zones"));
    while zn {
        if m_eq(j_string(zn,"net_id"),nid) {
            let lbit=puppy_pcb_layer_bit(j_string(zn,"layer"));
            let l=0;if lbit==2 {l=1;}else if lbit==4 {l=2;}else if lbit==8 {l=3;}
            let iy=0;
            while iy<ny {
                let py=iy*grid_um;
                let ix=0;
                while ix<nx {
                    let px=ix*grid_um;
                    if puppy_pcb_pt_in_zone(zn,px,py) {
                        store8(active+(l*ny+iy)*nx+ix,1);
                    }
                    ix=ix+1;
                }
                iy=iy+1;
            }
        }
        zn=load64(zn+24);
    }

    // 2. Rasterize tracks on nid
    let tr=pc_first(j_get(board,"tracks"));
    while tr {
        if m_eq(j_string(tr,"net_id"),nid) && puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
            let ax=load64(xy);let ay=load64(xy+8);
            let bx=load64(xy2);let by=load64(xy2+8);
            let tw=puppy_pcb_mm_to_um(j_get(tr,"width"),300);
            let rad=tw/2+grid_um/2;let rad2=rad*rad;
            let lbit=puppy_pcb_layer_bit(j_string(tr,"layer"));
            let l=0;if lbit==2 {l=1;}else if lbit==4 {l=2;}else if lbit==8 {l=3;}
            let mix=ax;let mxx=bx;if bx<ax {mix=bx;mxx=ax;}
            let miy=ay;let mxy=by;if by<ay {miy=by;mxy=ay;}
            let x0=(mix-rad)/grid_um;let x1=(mxx+rad)/grid_um;
            let y0=(miy-rad)/grid_um;let y1=(mxy+rad)/grid_um;
            if x0<0 {x0=0;}if x1>=nx {x1=nx-1;}
            if y0<0 {y0=0;}if y1>=ny {y1=ny-1;}
            let iy=y0;
            while iy<=y1 {
                let py=iy*grid_um;
                let ix=x0;
                while ix<=x1 {
                    let px=ix*grid_um;
                    if puppy_pcb_seg_pt_dist2(px,py,ax,ay,bx,by)<=rad2 {
                        store8(active+(l*ny+iy)*nx+ix,1);
                    }
                    ix=ix+1;
                }
                iy=iy+1;
            }
        }
        tr=load64(tr+24);
    }

    // 3. Rasterize vias on nid
    let via_cnt=0;
    let vi=pc_first(j_get(board,"vias"));
    while vi {
        if m_eq(j_string(vi,"net_id"),nid) && puppy_pcb_xy_um(j_get(vi,"at"),xy) {
            let vx=load64(xy);let vy=load64(xy+8);
            let vd=puppy_pcb_mm_to_um(j_get(vi,"diameter"),800);
            puppy_pdn_mark_pad_cells(active,via_mask,nx,ny,grid_um,grid_um,15,vx,vy,vd,vd,1);
            via_cnt=via_cnt+1;
        }
        vi=load64(vi+24);
    }

    // 4. Rasterize pads on nid & mark source (2) / sink (3)
    let from_ref=j_string(pdn_req,"fromRef");
    let to_ref=j_string(pdn_req,"toRef");
    let has_src=0;let has_dst=0;
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let cref=j_string(comp,"reference");
            let pp=cg_array();
            puppy_pcb_placement_world_pads(elec,pl,comp,0,pp,0);
            let k=0;let pk=cg_count(pp);
            while k<pk {
                let wp=cg_at(pp,k);
                if m_eq(load64(wp+56),nid) {
                    let val=1;
                    if m_len(from_ref) && m_eq(cref,from_ref) {val=2;has_src=1;}
                    else if m_len(to_ref) && m_eq(cref,to_ref) {val=3;has_dst=1;}
                    puppy_pdn_mark_pad_cells(active,via_mask,nx,ny,grid_um,grid_um,
                        load64(wp+40),load64(wp),load64(wp+8),load64(wp+16),load64(wp+24),val);
                }
                k=k+1;
            }
        }
        pl=load64(pl+24);
    }

    // Optional explicit fromPos / toPos
    if !has_src && j_get(pdn_req,"fromPos") && puppy_pcb_xy_um(j_get(pdn_req,"fromPos"),xy) {
        let ix=load64(xy)/grid_um;let iy=load64(xy+8)/grid_um;
        if ix>=0 && ix<nx && iy>=0 && iy<ny {
            let l=0;while l<4 {if load8(active+(l*ny+iy)*nx+ix) {store8(active+(l*ny+iy)*nx+ix,2);has_src=1;}l=l+1;}
        }
    }
    if !has_dst && j_get(pdn_req,"toPos") && puppy_pcb_xy_um(j_get(pdn_req,"toPos"),xy) {
        let ix=load64(xy)/grid_um;let iy=load64(xy+8)/grid_um;
        if ix>=0 && ix<nx && iy>=0 && iy<ny {
            let l=0;while l<4 {if load8(active+(l*ny+iy)*nx+ix) {store8(active+(l*ny+iy)*nx+ix,3);has_dst=1;}l=l+1;}
        }
    }

    if !has_src || !has_dst {
        cg_j_text(out,"status","disconnected");
        cg_j_text(out,"net",j_string(net,"name"));
        cg_j_text(out,"error","Source or sink terminal not found on net");
        return out;
    }

    // 5. Conductances (S) at 20 C: rho = 1.678e-8 Ohm*m -> G_sq = t_um * 1e-6 / 1.678e-8 = t_um * 59.594755
    let out_cu_um=puppy_pcb_mm_to_um(j_get(pdn_req,"outerCopperUm"),35000);
    let in_cu_um=puppy_pcb_mm_to_um(j_get(pdn_req,"innerCopperUm"),15200);
    // Note: outerCopperUm is in um (e.g. 35 -> 35000 if parsed as mm)
    let g_outer=f64_mul(f64_div(f64_from_i64(out_cu_um),f64_from_i64(1000)),f64_div(f64_from_i64(1000000),f64_from_i64(16780)));
    let g_inner=f64_mul(f64_div(f64_from_i64(in_cu_um),f64_from_i64(1000)),f64_div(f64_from_i64(1000000),f64_from_i64(16780)));
    let g_via=f64_from_i64(667);

    let vbuf=alloc(total_n*8);
    if vbuf<=0 {cg_j_text(out,"status","error");return out;}
    let fzero=f64_from_i64(0);let fone=f64_from_i64(1);
    let active_cnt=0;
    let idx=0;
    while idx<total_n {
        let a=load8(active+idx);
        if a==2 {store64(vbuf+idx*8,fone);}
        else {store64(vbuf+idx*8,fzero);}
        if a>0 {active_cnt=active_cnt+1;}
        idx=idx+1;
    }

    // 6. SOR relaxation
    let omega=f64_div(f64_from_i64(175),f64_from_i64(100));
    let tol=f64_div(f64_from_i64(1),f64_from_i64(1000000));
    let iters=0;let max_iter=350;let converged=0;
    while iters<max_iter && !converged {
        let max_d=fzero;
        let l=0;
        while l<4 {
            let gl=g_outer;if l>=2 {gl=g_inner;}
            let base=l*plane_n;
            let iy=0;
            while iy<ny {
                let row=base+iy*nx;
                let ix=0;
                while ix<nx {
                    let ci=row+ix;
                    if load8(active+ci)==1 {
                        let sg=fzero;let sgv=fzero;
                        if ix>0 && load8(active+ci-1)>0 {sg=f64_add(sg,gl);sgv=f64_add(sgv,f64_mul(gl,load64(vbuf+(ci-1)*8)));}
                        if ix+1<nx && load8(active+ci+1)>0 {sg=f64_add(sg,gl);sgv=f64_add(sgv,f64_mul(gl,load64(vbuf+(ci+1)*8)));}
                        if iy>0 && load8(active+ci-nx)>0 {sg=f64_add(sg,gl);sgv=f64_add(sgv,f64_mul(gl,load64(vbuf+(ci-nx)*8)));}
                        if iy+1<ny && load8(active+ci+nx)>0 {sg=f64_add(sg,gl);sgv=f64_add(sgv,f64_mul(gl,load64(vbuf+(ci+nx)*8)));}
                        if load8(via_mask+iy*nx+ix) {
                            let ol=0;
                            while ol<4 {
                                if ol!=l {
                                    let oi=ol*plane_n+iy*nx+ix;
                                    if load8(active+oi)>0 {
                                        sg=f64_add(sg,g_via);
                                        sgv=f64_add(sgv,f64_mul(g_via,load64(vbuf+oi*8)));
                                    }
                                }
                                ol=ol+1;
                            }
                        }
                        if f64_lt(fzero,sg) {
                            let v_old=load64(vbuf+ci*8);
                            let v_tar=f64_div(sgv,sg);
                            let dv=f64_mul(omega,f64_sub(v_tar,v_old));
                            let v_new=f64_add(v_old,dv);
                            store64(vbuf+ci*8,v_new);
                            let ad=dv;if f64_lt(ad,fzero) {ad=f64_sub(fzero,ad);}
                            if f64_lt(max_d,ad) {max_d=ad;}
                        }
                    }
                    ix=ix+1;
                }
                iy=iy+1;
            }
            l=l+1;
        }
        iters=iters+1;
        if f64_lt(max_d,tol) {converged=1;}
    }

    // 7. Integrate source & sink currents
    let i_src=fzero;let i_dst=fzero;
    let l=0;
    while l<4 {
        let gl=g_outer;if l>=2 {gl=g_inner;}
        let base=l*plane_n;
        let iy=0;
        while iy<ny {
            let ix=0;
            while ix<nx {
                let ci=base+iy*nx+ix;
                let a=load8(active+ci);
                if a==2 || a==3 {
                    let v0=load64(vbuf+ci*8);
                    let dx=-1;
                    if ix>0 && load8(active+ci-1)>0 && load8(active+ci-1)!=a {
                        let c=f64_mul(gl,f64_sub(v0,load64(vbuf+(ci-1)*8)));
                        if a==2 {i_src=f64_add(i_src,c);}else {i_dst=f64_sub(i_dst,c);}
                    }
                    if ix+1<nx && load8(active+ci+1)>0 && load8(active+ci+1)!=a {
                        let c=f64_mul(gl,f64_sub(v0,load64(vbuf+(ci+1)*8)));
                        if a==2 {i_src=f64_add(i_src,c);}else {i_dst=f64_sub(i_dst,c);}
                    }
                    if iy>0 && load8(active+ci-nx)>0 && load8(active+ci-nx)!=a {
                        let c=f64_mul(gl,f64_sub(v0,load64(vbuf+(ci-nx)*8)));
                        if a==2 {i_src=f64_add(i_src,c);}else {i_dst=f64_sub(i_dst,c);}
                    }
                    if iy+1<ny && load8(active+ci+nx)>0 && load8(active+ci+nx)!=a {
                        let c=f64_mul(gl,f64_sub(v0,load64(vbuf+(ci+nx)*8)));
                        if a==2 {i_src=f64_add(i_src,c);}else {i_dst=f64_sub(i_dst,c);}
                    }
                }
                ix=ix+1;
            }
            iy=iy+1;
        }
        l=l+1;
    }
    syscall(11,vbuf,total_n*8,0,0,0,0);

    let i_avg=f64_mul(f64_add(i_src,i_dst),f64_div(fone,f64_from_i64(2)));
    let eps=f64_div(fone,f64_from_i64(1000000000));
    if f64_lt(i_avg,eps) {
        cg_j_text(out,"status","disconnected");
        cg_j_text(out,"net",j_string(net,"name"));
        cg_j_int(out,"activeCells",active_cnt);
        cg_j_int(out,"iterations",iters);
        return out;
    }
    let r_mohm=f64_div(f64_from_i64(1000),i_avg);
    cg_j_text(out,"status","ok");
    cg_j_text(out,"net",j_string(net,"name"));
    j_add(out,"resistanceMohm",puppy_pdn_f64_json(r_mohm));
    j_add(out,"dropMvPerAmp",puppy_pdn_f64_json(r_mohm));
    j_add(out,"gridMm",puppy_pcb_um_to_json(grid_um));
    cg_j_int(out,"activeCells",active_cnt);
    cg_j_int(out,"viaLinks",via_cnt);
    cg_j_int(out,"iterations",iters);
    return out;
}
