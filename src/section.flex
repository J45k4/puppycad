// Native 2D Assembly Cross-Section SVG Slicer.
// Slices evaluated 3D triangle meshes against an X, Y, or Z plane and writes a dimensioned SVG.

fn puppy_section_coord(p,axis_idx) {
    if axis_idx==0 {return load64(p);}
    if axis_idx==1 {return load64(p+8);}
    return load64(p+16);
}

fn puppy_section_uv(p,axis_idx,out_uv) {
    if axis_idx==0 {store64(out_uv,load64(p+8));store64(out_uv+8,load64(p+16));}
    else if axis_idx==1 {store64(out_uv,load64(p));store64(out_uv+8,load64(p+16));}
    else {store64(out_uv,load64(p));store64(out_uv+8,load64(p+8));}
    return 1;
}

fn puppy_section_svg_num(nm) {
    let tenth=nm/100000;
    let whole=tenth/10;let frac=cg_abs(tenth%10);
    if tenth<0 && whole==0 {return m_cat("-0.",m_int(frac));}
    return m_cat(m_int(whole),m_cat(".",m_int(frac)));
}

fn puppy_section_slice(project,req) {
    let out=j_object();
    let ax_str=j_string(req,"axis");if !m_len(ax_str) {ax_str="Z";}
    let ax_idx=2;let u_lbl="X (mm)";let v_lbl="Y (mm)";
    if m_eq(ax_str,"X") || m_eq(ax_str,"x") {ax_idx=0;u_lbl="Y (mm)";v_lbl="Z (mm)";ax_str="X";}
    else if m_eq(ax_str,"Y") || m_eq(ax_str,"y") {ax_idx=1;u_lbl="X (mm)";v_lbl="Z (mm)";ax_str="Y";}
    else {ax_str="Z";}

    let off_nm=0;
    if j_get(req,"offsetMm") {off_nm=cg_number(j_get(req,"offsetMm"));if cg_error {cg_error=0;off_nm=0;}}

    let doc=j_parse(j_encode(project));
    let mesh=cad_project_mesh(doc);
    if !mesh || j_get(mesh,"error") {
        cg_j_text(out,"status","error");cg_j_text(out,"error","Mesh evaluation failed");return out;
    }

    let jverts=j_get(mesh,"vertices");
    let vcount=cg_j_count(jverts);
    if vcount<=0 {cg_j_text(out,"status","error");cg_j_text(out,"error","Empty mesh");return out;}
    let vbuf=alloc(vcount*24);
    let vi=0;let vp=pc_first(jverts);
    while vp && vi<vcount {
        let c0=pc_first(vp);let c1=load64(c0+24);let c2=load64(c1+24);
        store64(vbuf+vi*24,cg_number(c0));
        store64(vbuf+vi*24+8,cg_number(c1));
        store64(vbuf+vi*24+16,cg_number(c2));
        vi=vi+1;vp=load64(vp+24);
    }

    // Collect part entries + world transforms
    let item=cad_project_item(doc);
    let is_asm=item && m_eq(j_string(item,"type"),"assembly");
    let poses=0;
    if is_asm {poses=pc_assembly_poses(j_get(item,"data"));}

    let groups=cg_array(); // each: [name, color, segs_array] (24 bytes), seg: [u0,v0,u1,v1] (32 bytes)
    let umin=1000000000000;let vmin=1000000000000;
    let umax=-1000000000000;let vmax=-1000000000000;
    let total_segs=0;

    let parts=j_get(mesh,"parts");
    let insts=0;
    if is_asm {insts=pc_first(j_get(j_get(item,"data"),"instances"));}

    let pass_inst=insts;
    let single_part=0;if !is_asm {single_part=pc_first(parts);}

    let uva=m_take(16);let uvb=m_take(16);
    while pass_inst || single_part {
        let match_id="";let gname="";let gcol="#3b6e8c";
        if pass_inst {
            match_id=j_string(pass_inst,"id");
            let pid=j_string(pass_inst,"partId");
            gname=j_string(pass_inst,"name");if !m_len(gname) {gname=match_id;}
            let pitem=pc_find(j_get(doc,"items"),pid);
            if pitem && m_len(j_string(pitem,"color")) {gcol=j_string(pitem,"color");}
            pass_inst=load64(pass_inst+24);
        }else {
            match_id=j_string(single_part,"id");
            gname=j_string(single_part,"name");if !m_len(gname) {gname=match_id;}
            if m_len(j_string(single_part,"color")) {gcol=j_string(single_part,"color");}
            single_part=load64(single_part+24);
        }

        let mp=pc_first(parts);
        while mp {
            if m_eq(j_string(mp,"id"),match_id) || !is_asm {
                let tris=j_get(mp,"triangles");
                let segs=cg_array();
                let tp=pc_first(tris);
                while tp && load64(tp+24) && load64(load64(tp+24)+24) {
                    let i0=j_value(tp);tp=load64(tp+24);
                    let i1=j_value(tp);tp=load64(tp+24);
                    let i2=j_value(tp);tp=load64(tp+24);
                    let p0=vbuf+i0*24;let p1=vbuf+i1*24;let p2=vbuf+i2*24;
                    let d0=puppy_section_coord(p0,ax_idx)-off_nm;
                    let d1=puppy_section_coord(p1,ax_idx)-off_nm;
                    let d2=puppy_section_coord(p2,ax_idx)-off_nm;
                    let hits=cg_array();
                    // Check 3 edges against plane d==0
                    let e=0;
                    while e<3 {
                        let pa=p0;let da=d0;let pb=p1;let db=d1;
                        if e==1 {pa=p1;da=d1;pb=p2;db=d2;}
                        else if e==2 {pa=p2;da=d2;pb=p0;db=d0;}
                        if (da>=0 && db<0) || (da<0 && db>=0) {
                            let den=da-db;
                            if den!=0 {
                                let hx=load64(pa)+(load64(pb)-load64(pa))*da/den;
                                let hy=load64(pa+8)+(load64(pb+8)-load64(pa+8))*da/den;
                                let hz=load64(pa+16)+(load64(pb+16)-load64(pa+16))*da/den;
                                cg_push(hits,cg_v(hx,hy,hz));
                            }
                        }
                        e=e+1;
                    }
                    if cg_count(hits)>=2 {
                        puppy_section_uv(cg_at(hits,0),ax_idx,uva);
                        puppy_section_uv(cg_at(hits,1),ax_idx,uvb);
                        let u0=load64(uva);let v0=load64(uva+8);
                        let u1=load64(uvb);let v1=load64(uvb+8);
                        if cg_abs(u1-u0)>1000 || cg_abs(v1-v0)>1000 {
                            let sg=m_take(32);
                            store64(sg,u0);store64(sg+8,v0);store64(sg+16,u1);store64(sg+24,v1);
                            cg_push(segs,sg);
                            total_segs=total_segs+1;
                            if u0<umin {umin=u0;}if u0>umax {umax=u0;}
                            if u1<umin {umin=u1;}if u1>umax {umax=u1;}
                            if v0<vmin {vmin=v0;}if v0>vmax {vmax=v0;}
                            if v1<vmin {vmin=v1;}if v1>vmax {vmax=v1;}
                        }
                    }
                }
                if cg_count(segs)>0 {
                    let g=m_take(24);
                    store64(g,gname);store64(g+8,gcol);store64(g+16,segs);
                    cg_push(groups,g);
                }
                if is_asm {mp=0;}
            }
            if mp {mp=load64(mp+24);}
        }
    }
    syscall(11,vbuf,vcount*24,0,0,0,0);

    let out_path=j_string(req,"out");
    if m_len(out_path) {
        let w=j_integer(req,"width");if w<=0 {w=1000;}
        let h=j_integer(req,"height");if h<=0 {h=640;}
        let svg=m_buffer();
        m_text(svg,"<svg xmlns=\"http://www.w3.org/2000/svg\" width=\"");
        m_text(svg,m_int(w));m_text(svg,"\" height=\"");m_text(svg,m_int(h));
        m_text(svg,"\" viewBox=\"0 0 ");m_text(svg,m_int(w));m_text(svg," ");m_text(svg,m_int(h));
        m_text(svg,"\">\n<rect width=\"100%\" height=\"100%\" fill=\"#ffffff\"/>\n");
        let title=j_string(req,"title");
        if !m_len(title) {title=m_cat("Cross-Section  ",m_cat(ax_str,m_cat(" = ",m_cat(puppy_section_svg_num(off_nm)," mm"))));}
        m_text(svg,"<text x=\"40\" y=\"34\" font-family=\"sans-serif\" font-size=\"20\" font-weight=\"bold\" fill=\"#1b2631\">");
        m_text(svg,title);m_text(svg,"</text>\n");

        if total_segs>0 && umax>umin && vmax>vmin {
            let pad_l=70;let pad_r=220;let pad_t=60;let pad_b=55;
            let plot_w=w-pad_l-pad_r;let plot_h=h-pad_t-pad_b;
            let du=(umax-umin)/1000;let dv=(vmax-vmin)/1000;
            if du<1000 {du=1000;}if dv<1000 {dv=1000;}
            // scale in px per 1000 um (mm)
            let sx_num=plot_w*1000;let sy_num=plot_h*1000;
            let scale_nm=sx_num/du;
            if sy_num/dv<scale_nm {scale_nm=sy_num/dv;}
            scale_nm=scale_nm*85/100;
            if scale_nm<=0 {scale_nm=1;}
            let cu=(umin+umax)/2;let cv=(vmin+vmax)/2;
            let cx_px=pad_l+plot_w/2;let cy_px=pad_t+plot_h/2;

            // Plot frame
            m_text(svg,"<rect x=\"");m_text(svg,m_int(pad_l));m_text(svg,"\" y=\"");m_text(svg,m_int(pad_t));
            m_text(svg,"\" width=\"");m_text(svg,m_int(plot_w));m_text(svg,"\" height=\"");m_text(svg,m_int(plot_h));
            m_text(svg,"\" fill=\"#f8fafb\" stroke=\"#cbd5e1\" stroke-width=\"1.5\"/>\n");

            // Draw each part group
            let gi=0;let gn=cg_count(groups);
            while gi<gn {
                let g=cg_at(groups,gi);
                let gnm=load64(g);let gcol=load64(g+8);let segs=load64(g+16);
                m_text(svg,"<g id=\"");m_text(svg,gnm);m_text(svg,"\" stroke=\"");m_text(svg,gcol);
                m_text(svg,"\" stroke-width=\"2.2\" stroke-linecap=\"round\">\n");
                let si=0;let sn=cg_count(segs);
                while si<sn {
                    let sg=cg_at(segs,si);
                    let x0=cx_px+((load64(sg)-cu)/1000)*scale_nm/1000;
                    let y0=cy_px-((load64(sg+8)-cv)/1000)*scale_nm/1000;
                    let x1=cx_px+((load64(sg+16)-cu)/1000)*scale_nm/1000;
                    let y1=cy_px-((load64(sg+24)-cv)/1000)*scale_nm/1000;
                    m_text(svg,"  <line x1=\"");m_text(svg,m_int(x0));m_text(svg,"\" y1=\"");m_text(svg,m_int(y0));
                    m_text(svg,"\" x2=\"");m_text(svg,m_int(x1));m_text(svg,"\" y2=\"");m_text(svg,m_int(y1));
                    m_text(svg,"\"/>\n");
                    si=si+1;
                }
                m_text(svg,"</g>\n");
                // Legend row
                let lx=w-pad_r+18;let ly=pad_t+16+gi*22;
                if ly<h-30 {
                    m_text(svg,"<rect x=\"");m_text(svg,m_int(lx));m_text(svg,"\" y=\"");m_text(svg,m_int(ly-10));
                    m_text(svg,"\" width=\"12\" height=\"12\" fill=\"");m_text(svg,gcol);m_text(svg,"\"/>\n");
                    m_text(svg,"<text x=\"");m_text(svg,m_int(lx+18));m_text(svg,"\" y=\"");m_text(svg,m_int(ly));
                    m_text(svg,"\" font-family=\"sans-serif\" font-size=\"12\" fill=\"#334155\">");
                    m_text(svg,gnm);m_text(svg,"</text>\n");
                }
                gi=gi+1;
            }
            m_text(svg,"<text x=\"");m_text(svg,m_int(cx_px-20));m_text(svg,"\" y=\"");m_text(svg,m_int(h-18));
            m_text(svg,"\" font-family=\"sans-serif\" font-size=\"13\" fill=\"#475569\">");
            m_text(svg,u_lbl);m_text(svg,"</text>\n");
            m_text(svg,"<text x=\"16\" y=\"");m_text(svg,m_int(cy_px));
            m_text(svg,"\" font-family=\"sans-serif\" font-size=\"13\" fill=\"#475569\">");
            m_text(svg,v_lbl);m_text(svg,"</text>\n");
        }
        m_text(svg,"</svg>\n");
        puppy_write(out_path,m_data(svg),load64(svg+8));
        cg_j_text(out,"out",out_path);
    }

    cg_j_text(out,"status","ok");
    cg_j_text(out,"axis",ax_str);
    j_add(out,"offsetMm",cg_json_number(off_nm));
    cg_j_int(out,"partCount",cg_count(groups));
    cg_j_int(out,"segmentCount",total_segs);
    if total_segs>0 {
        let mn=j_array();j_add(mn,0,cg_json_number(umin));j_add(mn,0,cg_json_number(vmin));
        let mx=j_array();j_add(mx,0,cg_json_number(umax));j_add(mx,0,cg_json_number(vmax));
        j_add(out,"minMm",mn);j_add(out,"maxMm",mx);
    }
    return out;
}

fn puppy_section_exec_op(doc,op,flags_out) {
    let res=puppy_section_slice(doc,op);
    if !m_eq(j_string(res,"status"),"ok") {
        cg_fail(j_string(res,"error"));return 0;
    }
    return doc;
}
