// Per-Footprint 3D Models (STL / STEP / Project Part / Inline Mesh) &
// Native PCB Fabrication Exporter (RS-274X Gerber, Excellon Drill, CPL CSV, BOM CSV).
import "step-import.flex";

// --- IEEE-754 Float32 (mm) -> Integer Nanometers ---
fn puppy_f32_to_nm(u32) {
    let sign=(u32>>31)&1;
    let exp_raw=(u32>>23)&255;
    let frac=u32&0x7fffff;
    if exp_raw==0 && frac==0 {return 0;}
    if exp_raw==255 {return 0;} // NaN / Inf
    let e=exp_raw-127;
    let mant=frac;
    if exp_raw>0 {mant=mant|0x800000;}
    else {e=-126;}
    if e>20 {
        let v=2000000000000;
        if sign {return -v;}
        return v;
    }
    if e<-25 {return 0;}
    let shift=e-23;
    let scaled=mant*1000000; // fits in 44 bits
    let nm=0;
    if shift>=0 {
        if shift>18 {nm=2000000000000;}
        else {nm=scaled<<shift;}
    }else {
        let rshift=-shift;
        if rshift>=62 {nm=0;}
        else {nm=(scaled+(1<<(rshift-1)))>>rshift;}
    }
    if sign {return -nm;}
    return nm;
}

fn puppy_u32_le(ptr) {
    return load8(ptr) | (load8(ptr+1)<<8) | (load8(ptr+2)<<16) | (load8(ptr+3)<<24);
}

// Parse ASCII float token at [p, end) into integer nanometers
fn puppy_ascii_f_to_nm(p,end) {
    if p>=end {return 0;}
    let neg=0;
    if load8(p)==45 {neg=1;p=p+1;}
    else if load8(p)==43 {p=p+1;}
    let ipart=0;
    while p<end && load8(p)>=48 && load8(p)<=57 {
        if ipart<100000000 {ipart=ipart*10+(load8(p)-48);}
        p=p+1;
    }
    let fpart=0;let fdiv=1;
    if p<end && load8(p)==46 {
        p=p+1;
        while p<end && load8(p)>=48 && load8(p)<=57 {
            if fdiv<1000000000 {
                fpart=fpart*10+(load8(p)-48);
                fdiv=fdiv*10;
            }
            p=p+1;
        }
    }
    let exp_val=0;let exp_neg=0;
    if p<end && (load8(p)==101 || load8(p)==69) {
        p=p+1;
        if p<end && load8(p)==45 {exp_neg=1;p=p+1;}
        else if p<end && load8(p)==43 {p=p+1;}
        while p<end && load8(p)>=48 && load8(p)<=57 {
            if exp_val<100 {exp_val=exp_val*10+(load8(p)-48);}
            p=p+1;
        }
        if exp_neg {exp_val=-exp_val;}
    }
    let nm=ipart*1000000+(fpart*1000000)/fdiv;
    while exp_val>0 && nm<10000000000000 {nm=nm*10;exp_val=exp_val-1;}
    while exp_val<0 && nm>0 {nm=nm/10;exp_val=exp_val+1;}
    if neg {return -nm;}
    return nm;
}

fn puppy_stl_is_space(c) {
    return c==32 || c==9 || c==10 || c==13;
}

// Parse binary or ASCII STL into JSON arrays out_verts_j ([[x,y,z],...]) & out_tris_j ([i0,i1,i2,...]).
fn puppy_pcb_parse_stl(data_ptr,size,out_verts_j,out_tris_j) {
    if !data_ptr || size<15 {cg_fail("Empty or invalid STL file");return 0;}
    if size>=84 {
        let tri_cnt=puppy_u32_le(data_ptr+80);
        if tri_cnt>0 && 84+tri_cnt*50==size {
            if tri_cnt>25000 {cg_fail("STL exceeds 25000 triangles");return 0;}
            let i=0;let v_idx=0;
            while i<tri_cnt {
                let rec=data_ptr+84+i*50;
                let k=0;
                while k<3 {
                    let vp=rec+12+k*12;
                    let x=puppy_f32_to_nm(puppy_u32_le(vp));
                    let y=puppy_f32_to_nm(puppy_u32_le(vp+4));
                    let z=puppy_f32_to_nm(puppy_u32_le(vp+8));
                    let v=j_array();
                    j_add(v,0,cg_json_number(x));
                    j_add(v,0,cg_json_number(y));
                    j_add(v,0,cg_json_number(z));
                    j_add(out_verts_j,0,v);
                    j_add(out_tris_j,0,j_number(v_idx));
                    v_idx=v_idx+1;
                    k=k+1;
                }
                i=i+1;
            }
            return 1;
        }
    }

    // ASCII STL fallback: scan for "vertex" <x> <y> <z>
    let pos=0;let v_idx=0;let tri_cnt=0;
    while pos<size {
        while pos<size && puppy_stl_is_space(load8(data_ptr+pos)) {pos=pos+1;}
        let t0=pos;
        while pos<size && !puppy_stl_is_space(load8(data_ptr+pos)) {pos=pos+1;}
        if pos-t0==6 && load8(data_ptr+t0)==118 && load8(data_ptr+t0+1)==101 && load8(data_ptr+t0+2)==114
            && load8(data_ptr+t0+3)==116 && load8(data_ptr+t0+4)==101 && load8(data_ptr+t0+5)==120 {
            let coords=m_take(24);let ok=1;let k=0;
            while k<3 && ok {
                while pos<size && puppy_stl_is_space(load8(data_ptr+pos)) {pos=pos+1;}
                let s0=pos;
                while pos<size && !puppy_stl_is_space(load8(data_ptr+pos)) {pos=pos+1;}
                if pos<=s0 {ok=0;}
                else {store64(coords+k*8,puppy_ascii_f_to_nm(data_ptr+s0,data_ptr+pos));}
                k=k+1;
            }
            if ok {
                if v_idx>=75000 {cg_fail("ASCII STL exceeds 25000 triangles");return 0;}
                let v=j_array();
                j_add(v,0,cg_json_number(load64(coords)));
                j_add(v,0,cg_json_number(load64(coords+8)));
                j_add(v,0,cg_json_number(load64(coords+16)));
                j_add(out_verts_j,0,v);
                j_add(out_tris_j,0,j_number(v_idx));
                v_idx=v_idx+1;
                if v_idx%3==0 {tri_cnt=tri_cnt+1;}
            }
        }
    }
    if tri_cnt<=0 || v_idx%3!=0 {cg_fail("Failed to parse STL triangles");return 0;}
    return 1;
}

// --- Per-Footprint 3D Model Assignment (`set_footprint_model`) ---
fn puppy_pcb_exec_set_footprint_model(doc,op,flags_out) {
    let b=puppy_pcb_ensure_editable_board(doc,j_string(op,"board"));
    if !b {return 0;}
    let elec=puppy_netlist_electrical(doc);
    let comp_w=j_string(op,"component");
    let fp_w=j_string(op,"footprint");
    let pl_w=j_string(op,"placement");
    if !m_len(comp_w) && !m_len(fp_w) && !m_len(pl_w) {
        cg_fail("set_footprint_model requires 'component', 'footprint', or 'placement'");return 0;
    }

    let targets=cg_array();
    let target_id="";
    if m_len(pl_w) {
        let pl=pc_first(j_get(b,"placements"));
        while pl {
            if m_eq(j_string(pl,"id"),pl_w) || m_eq(j_string(pl,"component_id"),pl_w) {
                cg_push(targets,pl);
                if !m_len(target_id) {target_id=j_string(pl,"component_id");}
            }
            pl=load64(pl+24);
        }
    }else if m_len(comp_w) {
        let c=puppy_netlist_find_component(elec,comp_w);
        if !c {cg_fail(m_cat("Component not found: ",comp_w));return 0;}
        cg_push(targets,c);
        target_id=j_string(c,"id");
    }else {
        let c=pc_first(puppy_netlist_arr(elec,"components"));
        while c {
            let cfp=puppy_pcb_infer_footprint(c,"");
            if m_eq(j_string(c,"footprint"),fp_w) || m_eq(cfp,fp_w) {
                cg_push(targets,c);
                if !m_len(target_id) {target_id=j_string(c,"id");}
            }
            c=load64(c+24);
        }
    }
    if cg_count(targets)<=0 {cg_fail("No matching component or placement found for set_footprint_model");return 0;}

    if j_value(j_get(op,"clear")) {
        let i=0;let n=cg_count(targets);
        while i<n {
            cg_j_set(cg_at(targets,i),"model3d",j_new(0,0));
            i=i+1;
        }
        store64(flags_out,1);
        if m_len(target_id) {store64(flags_out+48,target_id);}
        return doc;
    }

    let verts=j_array();
    let tris=j_array();
    let parts_j=0;
    let src_kind="inline";
    let src_path=j_string(op,"path");
    let src_part="";
    let def_color=j_string(op,"color");
    let def_mat=j_string(op,"material");

    let stl_path=j_string(op,"stlPath");
    let step_path=j_string(op,"stepPath");
    let part_w=j_string(op,"partId");if !m_len(part_w) {part_w=j_string(op,"part");}

    if m_len(stl_path) {
        let raw=puppy_read_bytes(stl_path);
        if !raw {cg_fail(m_cat("Cannot read STL file: ",stl_path));return 0;}
        if !puppy_pcb_parse_stl(load64(raw),load64(raw+8),verts,tris) {return 0;}
        src_kind="stl";src_path=stl_path;
    }else if m_len(step_path) {
        let bytes=puppy_read_limit(step_path,67108864);
        if !bytes {cg_fail(m_cat("Cannot read STEP file: ",step_path));return 0;}
        let digest=puppy_step_sha(bytes);
        if !digest {return 0;}
        let parsed=cad_step_read(bytes);
        if !parsed {return 0;}
        let catalog=cad_step_bodies(parsed);
        if !catalog || cg_j_count(catalog)<=0 {cg_fail("STEP file has no supported faceted solids");return 0;}
        let idx=j_integer(op,"bodyIndex");
        if idx<0 || idx>=cg_j_count(catalog) {idx=0;}
        let entry=sr_arg(catalog,idx);
        let shape=cad_step_shape(parsed,j_integer(entry,"id"),puppy_step_basename(step_path),digest);
        if !shape {return 0;}
        verts=j_parse(j_encode(j_get(shape,"vertices")));
        tris=j_parse(j_encode(j_get(shape,"triangles")));
        src_kind="step";src_path=step_path;
    }else if m_len(part_w) {
        let part=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),part_w);
        if !part || !m_eq(j_string(part,"type"),"part") {
            cg_fail(m_cat("Part not found for set_footprint_model: ",part_w));return 0;
        }
        let pid=j_string(part,"id");
        if !m_len(def_color) {def_color=j_string(part,"color");}
        if !m_len(def_mat) {def_mat=j_string(part,"material");}
        let tmp_doc=j_parse(j_encode(doc));
        cg_j_set(tmp_doc,"selectedPath",pc_item_path_json(j_get(tmp_doc,"items"),pid));
        let mesh=cad_project_mesh(tmp_doc);
        if !mesh || j_get(mesh,"error") || !pc_first(j_get(mesh,"vertices")) {
            cg_fail("Cannot triangulate part for footprint model");return 0;
        }
        verts=j_parse(j_encode(j_get(mesh,"vertices")));
        let mpart=pc_first(j_get(mesh,"parts"));
        while mpart {
            let t=pc_first(j_get(mpart,"triangles"));
            while t {
                j_add(tris,0,j_number(j_value(t)));
                t=load64(t+24);
            }
            mpart=load64(mpart+24);
        }
        src_kind="part";src_part=pid;
    }else if j_get(op,"parts") && j_kind(j_get(op,"parts"))==3 {
        parts_j=j_parse(j_encode(j_get(op,"parts")));
        src_kind="multi";
    }else if j_get(op,"vertices") && j_get(op,"triangles") {
        verts=j_parse(j_encode(j_get(op,"vertices")));
        tris=j_parse(j_encode(j_get(op,"triangles")));
        src_kind="inline";
    }else {
        cg_fail("set_footprint_model requires 'stlPath', 'stepPath', 'partId', 'parts', 'vertices'+'triangles', or 'clear'");return 0;
    }

    if parts_j {
        if cg_j_count(parts_j)<=0 {cg_fail("Footprint 3D model 'parts' array is empty");return 0;}
    }else if !verts || !tris || cg_j_count(verts)<3 || cg_j_count(tris)<3 {
        cg_fail("Footprint 3D model has no triangles");return 0;
    }

    let mdl=j_object();
    cg_j_text(mdl,"source",src_kind);
    if m_len(src_path) {cg_j_text(mdl,"path",src_path);}
    if m_len(src_part) {cg_j_text(mdl,"partId",src_part);}
    if m_len(def_color) {cg_j_text(mdl,"color",def_color);}
    if m_len(def_mat) {cg_j_text(mdl,"material",def_mat);}
    if j_get(op,"offsetMm") {j_add(mdl,"offsetMm",j_parse(j_encode(j_get(op,"offsetMm"))));}
    if j_get(op,"rotationDeg") {j_add(mdl,"rotationDeg",j_parse(j_encode(j_get(op,"rotationDeg"))));}
    if j_get(op,"scale") {j_add(mdl,"scale",j_parse(j_encode(j_get(op,"scale"))));}
    if parts_j {
        j_add(mdl,"parts",parts_j);
    }else {
        j_add(mdl,"vertices",verts);
        j_add(mdl,"triangles",tris);
    }

    let encoded=j_encode(mdl);
    let i=0;let n=cg_count(targets);
    while i<n {
        cg_j_set(cg_at(targets,i),"model3d",j_parse(encoded));
        i=i+1;
    }
    store64(flags_out,1);
    if m_len(target_id) {store64(flags_out+48,target_id);}
    return doc;
}

// --- Native Fabrication Export (RS-274X Gerber, Excellon Drill, CPL CSV, BOM CSV) ---
fn puppy_fab_mkdir_p(dir_path) {
    if !dir_path || !m_len(dir_path) {return 0;}
    let n=m_len(dir_path);
    let buf=m_take(n+2);
    m_copy(buf,dir_path,n+1);
    let i=1;
    while i<=n {
        if load8(buf+i)==47 || i==n {
            let saved=load8(buf+i);
            if load8(buf+i)==47 {store8(buf+i,0);}
            if m_len(buf)>0 {
                let rc=syscall(83,buf,493,0,0,0,0);
                if rc<0 && rc!=-17 {return 0;}
            }
            store8(buf+i,saved);
        }
        i=i+1;
    }
    return 1;
}

fn puppy_fab_fmt_mm4(b,um) {
    if um<0 {m_text(b,"-");um=-um;}
    let tenths_um=um*10; // 0.0001 mm units
    let whole=tenths_um/10000;
    let frac=tenths_um%10000;
    m_text(b,m_int(whole));m_text(b,".");
    if frac<1000 {m_text(b,"0");}
    if frac<100 {m_text(b,"0");}
    if frac<10 {m_text(b,"0");}
    m_text(b,m_int(frac));
    return 1;
}

fn puppy_fab_fmt_mm3(b,um) {
    if um<0 {m_text(b,"-");um=-um;}
    let whole=um/1000;
    let frac=um%1000;
    m_text(b,m_int(whole));m_text(b,".");
    if frac<100 {m_text(b,"0");}
    if frac<10 {m_text(b,"0");}
    m_text(b,m_int(frac));
    return 1;
}

// Gerber aperture table: array of 32-byte records [kind(0), w_um(8), h_um(16), d_code(24)]
fn puppy_fab_ap_get(aps,kind,w_um,h_um) {
    if w_um<10 {w_um=10;}
    if h_um<10 {h_um=10;}
    let i=0;let n=cg_count(aps);
    while i<n {
        let a=cg_at(aps,i);
        if load64(a)==kind && load64(a+8)==w_um && load64(a+16)==h_um {return load64(a+24);}
        i=i+1;
    }
    let dc=10+n;
    let a=m_take(32);
    store64(a,kind);store64(a+8,w_um);store64(a+16,h_um);store64(a+24,dc);
    cg_push(aps,a);
    return dc;
}

fn puppy_fab_gbr_coord(b,um) {
    let v=um*1000;
    if v<0 {m_text(b,"-");v=-v;}
    m_text(b,m_int(v));
    return 1;
}

fn puppy_fab_gbr_xy(b,x_um,y_um) {
    m_text(b,"X");puppy_fab_gbr_coord(b,x_um);
    m_text(b,"Y");puppy_fab_gbr_coord(b,y_um);
    return 1;
}

fn puppy_fab_gbr_line(b,aps,w_um,x0,y0,x1,y1) {
    let dc=puppy_fab_ap_get(aps,0,w_um,w_um);
    m_text(b,"D");m_text(b,m_int(dc));m_text(b,"*\n");
    puppy_fab_gbr_xy(b,x0,y0);m_text(b,"D02*\n");
    puppy_fab_gbr_xy(b,x1,y1);m_text(b,"D01*\n");
    return 1;
}

fn puppy_fab_gbr_flash_pad(b,aps,cx,cy,pw,ph,sh,rot_deg) {
    let r=((rot_deg%360)+360)%360;
    if sh==1 {
        let d=pw;if ph>d {d=ph;}
        let dc=puppy_fab_ap_get(aps,0,d,d);
        m_text(b,"D");m_text(b,m_int(dc));m_text(b,"*\n");
        puppy_fab_gbr_xy(b,cx,cy);m_text(b,"D03*\n");
        return 1;
    }
    if r==0 || r==90 || r==180 || r==270 {
        let rw=pw;let rh=ph;
        if r==90 || r==270 {rw=ph;rh=pw;}
        let kind=1;if sh==2 {kind=2;}
        let dc=puppy_fab_ap_get(aps,kind,rw,rh);
        m_text(b,"D");m_text(b,m_int(dc));m_text(b,"*\n");
        puppy_fab_gbr_xy(b,cx,cy);m_text(b,"D03*\n");
        return 1;
    }
    // Arbitrary-angle rotated rectangle -> G36/G37 region fill
    let c=cg_cos(r*1000);let s=cg_sin(r*1000);
    let hx=pw/2;let hy=ph/2;
    m_text(b,"G36*\n");
    let k=0;
    while k<5 {
        let idx=k%4;
        let lx=-hx;if idx==1 || idx==2 {lx=hx;}
        let ly=-hy;if idx==2 || idx==3 {ly=hy;}
        let wx=cx+(lx*c-ly*s)/1000000;
        let wy=cy+(lx*s+ly*c)/1000000;
        puppy_fab_gbr_xy(b,wx,wy);
        if k==0 {m_text(b,"D02*\n");}else {m_text(b,"D01*\n");}
        k=k+1;
    }
    m_text(b,"G37*\n");
    return 1;
}

fn puppy_fab_gbr_write(path,layer_name,aps,body_b) {
    let hdr=m_buffer();
    m_text(hdr,"G04 Generated by PuppyCAD native fab exporter (");m_text(hdr,layer_name);m_text(hdr,")*\n");
    m_text(hdr,"%FSLAX46Y46*%\n%MOMM*%\n%LPD*%\n");
    let i=0;let n=cg_count(aps);
    while i<n {
        let a=cg_at(aps,i);
        let kind=load64(a);let w=load64(a+8);let h=load64(a+16);let dc=load64(a+24);
        m_text(hdr,"%ADD");m_text(hdr,m_int(dc));
        if kind==0 {m_text(hdr,"C,");puppy_fab_fmt_mm4(hdr,w);}
        else if kind==1 {m_text(hdr,"R,");puppy_fab_fmt_mm4(hdr,w);m_text(hdr,"X");puppy_fab_fmt_mm4(hdr,h);}
        else {m_text(hdr,"O,");puppy_fab_fmt_mm4(hdr,w);m_text(hdr,"X");puppy_fab_fmt_mm4(hdr,h);}
        m_text(hdr,"*%\n");
        i=i+1;
    }
    let body_sz=load64(body_b+8);
    if body_sz>0 {m_append(hdr,m_data(body_b),body_sz);}
    m_text(hdr,"M02*\n");
    return puppy_write(path,m_data(hdr),load64(hdr+8));
}

fn puppy_fab_emit_copper_gerber(elec,board,layer_name,out_path) {
    let aps=cg_array();
    let b=m_buffer();
    let xy=m_take(16);let xy2=m_take(16);
    let is_f=m_eq(layer_name,"F.Cu");
    let is_b=m_eq(layer_name,"B.Cu");

    // 1. Copper zones on this layer
    let zn=pc_first(j_get(board,"zones"));
    while zn {
        let zl=j_string(zn,"layer");if !m_len(zl) {zl="B.Cu";}
        if m_eq(zl,layer_name) {
            let ol=j_get(zn,"outline");
            if ol && j_kind(ol)==3 && cg_j_count(ol)>=3 {
                m_text(b,"G36*\n");
                let first_x=0;let first_y=0;let first_ok=0;
                let pt=pc_first(ol);
                while pt {
                    if puppy_pcb_xy_um(pt,xy) {
                        let px=load64(xy);let py=load64(xy+8);
                        puppy_fab_gbr_xy(b,px,py);
                        if !first_ok {m_text(b,"D02*\n");first_x=px;first_y=py;first_ok=1;}
                        else {m_text(b,"D01*\n");}
                    }
                    pt=load64(pt+24);
                }
                if first_ok {puppy_fab_gbr_xy(b,first_x,first_y);m_text(b,"D01*\n");}
                m_text(b,"G37*\n");
            }
        }
        zn=load64(zn+24);
    }

    // 2. Copper tracks on this layer
    let tr=pc_first(j_get(board,"tracks"));
    while tr {
        let tl=j_string(tr,"layer");if !m_len(tl) {tl="F.Cu";}
        if m_eq(tl,layer_name) && puppy_pcb_xy_um(j_get(tr,"start"),xy) && puppy_pcb_xy_um(j_get(tr,"end"),xy2) {
            let tw=puppy_pcb_mm_to_um(j_get(tr,"width"),300);
            puppy_fab_gbr_line(b,aps,tw,load64(xy),load64(xy+8),load64(xy2),load64(xy2+8));
        }
        tr=load64(tr+24);
    }

    // 3. Component pads (THT on all copper layers, SMD on F.Cu / B.Cu)
    let box=m_take(32);
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let prot=puppy_pcb_norm_rot(j_integer(pl,"rotation"));
            let wpads=cg_array();
            puppy_pcb_placement_world_pads(elec,pl,comp,0,wpads,box);
            let k=0;let pc=cg_count(wpads);
            while k<pc {
                let wp=cg_at(wpads,k);
                let drill=load64(wp+32);let pm=load64(wp+40);
                let on_layer=(drill>0) || (is_f && (pm&1)) || (is_b && (pm&2));
                if on_layer {
                    puppy_fab_gbr_flash_pad(b,aps,load64(wp),load64(wp+8),load64(wp+16),load64(wp+24),load64(wp+48),prot);
                }
                k=k+1;
            }
        }
        pl=load64(pl+24);
    }

    // 4. Vias (through-hole on all copper layers)
    let vi=pc_first(j_get(board,"vias"));
    while vi {
        if puppy_pcb_xy_um(j_get(vi,"at"),xy) {
            let vd=puppy_pcb_mm_to_um(j_get(vi,"diameter"),1000);
            puppy_fab_gbr_flash_pad(b,aps,load64(xy),load64(xy+8),vd,vd,1,0);
        }
        vi=load64(vi+24);
    }

    return puppy_fab_gbr_write(out_path,layer_name,aps,b);
}

fn puppy_fab_emit_mask_or_paste(elec,board,layer_name,is_mask,is_front,out_path) {
    let aps=cg_array();
    let b=m_buffer();
    let xy=m_take(16);let box=m_take(32);
    let exp_um=0;if is_mask {exp_um=100;} // +0.05 mm per side -> +100 um total width/height
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let prot=puppy_pcb_norm_rot(j_integer(pl,"rotation"));
            let wpads=cg_array();
            puppy_pcb_placement_world_pads(elec,pl,comp,0,wpads,box);
            let k=0;let pc=cg_count(wpads);
            while k<pc {
                let wp=cg_at(wpads,k);
                let drill=load64(wp+32);let pm=load64(wp+40);
                let match=0;
                if is_mask {
                    if drill>0 || (is_front && (pm&1)) || (!is_front && (pm&2)) {match=1;}
                }else {
                    if drill<=0 && ((is_front && (pm&1)) || (!is_front && (pm&2))) {match=1;}
                }
                if match {
                    puppy_fab_gbr_flash_pad(b,aps,load64(wp),load64(wp+8),load64(wp+16)+exp_um,load64(wp+24)+exp_um,load64(wp+48),prot);
                }
                k=k+1;
            }
        }
        pl=load64(pl+24);
    }
    if is_mask {
        let hl=pc_first(j_get(board,"holes"));
        while hl {
            if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
                let hd=puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000)+exp_um;
                puppy_fab_gbr_flash_pad(b,aps,load64(xy),load64(xy+8),hd,hd,1,0);
            }
            hl=load64(hl+24);
        }
    }
    return puppy_fab_gbr_write(out_path,layer_name,aps,b);
}

fn puppy_fab_emit_silk_gerber(elec,board,is_front,out_path) {
    let aps=cg_array();
    let b=m_buffer();
    let box=m_take(32);let xy=m_take(16);
    let segs=m_buffer();
    let layer_name="F.SilkS";if !is_front {layer_name="B.SilkS";}

    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let silk_labels=puppy_pcb_solve_silk_labels(elec,board,load64(wh),load64(wh+8));

    let pl=pc_first(j_get(board,"placements"));
    let pl_idx=0;
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let is_b=m_eq(j_string(pl,"side"),"back");
            if (!is_b && is_front) || (is_b && !is_front) {
                let wpads=cg_array();
                puppy_pcb_placement_world_pads(elec,pl,comp,0,wpads,box);
                let x0=load64(box);let y0=load64(box+8);
                let x1=load64(box+16);let y1=load64(box+24);
                puppy_fab_gbr_line(b,aps,150,x0,y0,x1,y0);
                puppy_fab_gbr_line(b,aps,150,x1,y0,x1,y1);
                puppy_fab_gbr_line(b,aps,150,x1,y1,x0,y1);
                puppy_fab_gbr_line(b,aps,150,x0,y1,x0,y0);

                let srec=cg_at(silk_labels,pl_idx);
                if srec && load64(srec+8) {
                    let ref=load64(srec+104);
                    let rx=load64(srec+16);let ry=load64(srec+24);
                    let sz=load64(srec+32);let th=load64(srec+40);let rot=load64(srec+48);
                    store64(segs+8,0);
                    let cnt=puppy_pcb_silk_segments(ref,rx,ry,sz,rot,is_b,0,segs);
                    let sdata=m_data(segs);let k=0;
                    while k<cnt {
                        let s=sdata+k*32;
                        puppy_fab_gbr_line(b,aps,th,load64(s),load64(s+8),load64(s+16),load64(s+24));
                        k=k+1;
                    }
                }
            }
        }
        pl=load64(pl+24);
        pl_idx=pl_idx+1;
    }

    let tx=pc_first(j_get(board,"texts"));
    while tx {
        let lay=puppy_pcb_norm_silk_layer(j_string(tx,"layer"));
        if m_eq(lay,layer_name) && puppy_pcb_xy_um(j_get(tx,"at"),xy) {
            let txt=j_string(tx,"text");
            let sz=puppy_pcb_mm_to_um(j_get(tx,"size"),1200);
            let th=puppy_pcb_mm_to_um(j_get(tx,"thickness"),180);
            let rot=puppy_pcb_norm_rot(j_integer(tx,"rotation"));
            let al=puppy_pcb_silk_align_code(j_string(tx,"align"));
            store64(segs+8,0);
            let cnt=puppy_pcb_silk_segments(txt,load64(xy),load64(xy+8),sz,rot,!is_front,al,segs);
            let sdata=m_data(segs);let k=0;
            while k<cnt {
                let s=sdata+k*32;
                puppy_fab_gbr_line(b,aps,th,load64(s),load64(s+8),load64(s+16),load64(s+24));
                k=k+1;
            }
        }
        tx=load64(tx+24);
    }

    return puppy_fab_gbr_write(out_path,layer_name,aps,b);
}

fn puppy_fab_emit_edge_cuts(board,out_path) {
    let aps=cg_array();
    let b=m_buffer();
    let wh=m_take(16);puppy_pcb_board_size_um(board,wh);
    let bw=load64(wh);let bh=load64(wh+8);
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
            puppy_fab_gbr_line(b,aps,50,load64(a),load64(a+8),load64(bpt),load64(bpt+8));
            k=k+1;
        }
    }else {
        puppy_fab_gbr_line(b,aps,50,0,0,bw,0);
        puppy_fab_gbr_line(b,aps,50,bw,0,bw,bh);
        puppy_fab_gbr_line(b,aps,50,bw,bh,0,bh);
        puppy_fab_gbr_line(b,aps,50,0,bh,0,0);
    }
    return puppy_fab_gbr_write(out_path,"Edge.Cuts",aps,b);
}

// Excellon drill records: [x_um(0), y_um(8), dia_um(16)]
fn puppy_fab_emit_excellon(hits,out_path) {
    let tools=cg_array(); // unique dia_um integers
    let i=0;let n=cg_count(hits);
    while i<n {
        let d=load64(cg_at(hits,i)+16);
        let k=0;let tn=cg_count(tools);let found=0;
        while k<tn && !found {
            if cg_at(tools,k)==d {found=1;}
            k=k+1;
        }
        if !found {cg_push(tools,d);}
        i=i+1;
    }

    let b=m_buffer();
    m_text(b,"M48\nFMAT,2\nMETRIC,TZ\n");
    let k=0;let tn=cg_count(tools);
    while k<tn {
        m_text(b,"T");m_text(b,m_int(k+1));m_text(b,"C");
        puppy_fab_fmt_mm3(b,cg_at(tools,k));
        m_text(b,"\n");
        k=k+1;
    }
    m_text(b,"%\nG90\nG05\n");
    k=0;
    while k<tn {
        let td=cg_at(tools,k);
        m_text(b,"T");m_text(b,m_int(k+1));m_text(b,"\n");
        i=0;
        while i<n {
            let h=cg_at(hits,i);
            if load64(h+16)==td {
                m_text(b,"X");puppy_fab_fmt_mm3(b,load64(h));
                m_text(b,"Y");puppy_fab_fmt_mm3(b,load64(h+8));
                m_text(b,"\n");
            }
            i=i+1;
        }
        k=k+1;
    }
    m_text(b,"T0\nM30\n");
    return puppy_write(out_path,m_data(b),load64(b+8));
}

fn puppy_fab_csv_cell(b,s) {
    if !s {return 1;}
    let n=m_len(s);let q=0;let i=0;
    while i<n {
        let c=load8(s+i);
        if c==44 || c==34 || c==10 || c==13 {q=1;}
        i=i+1;
    }
    if !q {m_text(b,s);return 1;}
    m_text(b,"\"");
    let ch=m_take(1);
    i=0;
    while i<n {
        let c=load8(s+i);
        if c==34 {m_text(b,"\"\"");}
        else {store8(ch,c);m_append(b,ch,1);}
        i=i+1;
    }
    m_text(b,"\"");
    return 1;
}

fn puppy_fab_emit_cpl(elec,board,out_path) {
    let b=m_buffer();
    m_text(b,"Designator,Val,Package,Mid X,Mid Y,Rotation,Layer\n");
    let pos=m_take(16);
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            if !puppy_pcb_xy_um(j_get(pl,"at"),pos) {store64(pos,0);store64(pos+8,0);}
            let ref=j_string(comp,"reference");if !m_len(ref) {ref=j_string(comp,"id");}
            let fp=puppy_pcb_infer_footprint(comp,j_string(pl,"footprint"));
            let val=j_string(comp,"value");if !m_len(val) {val=fp;}
            let rot=puppy_pcb_norm_rot(j_integer(pl,"rotation"));
            let side="top";if m_eq(j_string(pl,"side"),"back") {side="bottom";}
            puppy_fab_csv_cell(b,ref);m_text(b,",");
            puppy_fab_csv_cell(b,val);m_text(b,",");
            puppy_fab_csv_cell(b,fp);m_text(b,",");
            puppy_fab_fmt_mm4(b,load64(pos));m_text(b,",");
            puppy_fab_fmt_mm4(b,load64(pos+8));m_text(b,",");
            m_text(b,m_int(rot));m_text(b,",");
            m_text(b,side);m_text(b,"\n");
        }
        pl=load64(pl+24);
    }
    return puppy_write(out_path,m_data(b),load64(b+8));
}

fn puppy_pcb_export_fab(project,dir_path,board_w,prefix_w,include_bom,out_manifest) {
    if !dir_path || !m_len(dir_path) {cg_fail("export_pcb_fab requires output directory");return 0;}
    let elec=puppy_netlist_electrical(project);
    let board=0;
    if board_w && m_len(board_w) {board=puppy_pcb_find_board(elec,board_w);}
    if !board {board=puppy_pcb_active_board(project);}
    if !board {board=puppy_pcb_find_board(elec,"");}
    if !board {cg_fail("Project has no PCB board to export");return 0;}
    if !puppy_fab_mkdir_p(dir_path) {cg_fail(m_cat("Cannot create fab output directory: ",dir_path));return 0;}

    let prefix=prefix_w;
    if !prefix || !m_len(prefix) {prefix="pcb";}
    let base=dir_path;
    if load8(dir_path+m_len(dir_path)-1)!=47 {base=m_cat(dir_path,"/");}
    base=m_cat(base,prefix);

    let is4=(j_integer(board,"copperLayerCount")==4);
    if !is4 {
        let tr=pc_first(j_get(board,"tracks"));
        while tr && !is4 {
            let tl=j_string(tr,"layer");
            if m_eq(tl,"In1.Cu") || m_eq(tl,"In2.Cu") {is4=1;}
            tr=load64(tr+24);
        }
    }
    if !is4 {
        let zn=pc_first(j_get(board,"zones"));
        while zn && !is4 {
            let zl=j_string(zn,"layer");
            if m_eq(zl,"In1.Cu") || m_eq(zl,"In2.Cu") {is4=1;}
            zn=load64(zn+24);
        }
    }

    let files=j_array();
    let f=m_cat(base,"-F_Cu.gtl");if !puppy_fab_emit_copper_gerber(elec,board,"F.Cu",f) {return 0;}j_add(files,0,j_text(f));
    f=m_cat(base,"-B_Cu.gbl");if !puppy_fab_emit_copper_gerber(elec,board,"B.Cu",f) {return 0;}j_add(files,0,j_text(f));
    if is4 {
        f=m_cat(base,"-In1_Cu.g1");if !puppy_fab_emit_copper_gerber(elec,board,"In1.Cu",f) {return 0;}j_add(files,0,j_text(f));
        f=m_cat(base,"-In2_Cu.g2");if !puppy_fab_emit_copper_gerber(elec,board,"In2.Cu",f) {return 0;}j_add(files,0,j_text(f));
    }
    f=m_cat(base,"-F_Mask.gts");if !puppy_fab_emit_mask_or_paste(elec,board,"F.Mask",1,1,f) {return 0;}j_add(files,0,j_text(f));
    f=m_cat(base,"-B_Mask.gbs");if !puppy_fab_emit_mask_or_paste(elec,board,"B.Mask",1,0,f) {return 0;}j_add(files,0,j_text(f));
    f=m_cat(base,"-F_Paste.gtp");if !puppy_fab_emit_mask_or_paste(elec,board,"F.Paste",0,1,f) {return 0;}j_add(files,0,j_text(f));
    f=m_cat(base,"-B_Paste.gbp");if !puppy_fab_emit_mask_or_paste(elec,board,"B.Paste",0,0,f) {return 0;}j_add(files,0,j_text(f));
    f=m_cat(base,"-F_SilkS.gto");if !puppy_fab_emit_silk_gerber(elec,board,1,f) {return 0;}j_add(files,0,j_text(f));
    f=m_cat(base,"-B_SilkS.gbo");if !puppy_fab_emit_silk_gerber(elec,board,0,f) {return 0;}j_add(files,0,j_text(f));
    f=m_cat(base,"-Edge_Cuts.gm1");if !puppy_fab_emit_edge_cuts(board,f) {return 0;}j_add(files,0,j_text(f));

    // Excellon PTH & NPTH drills
    let pth=cg_array();let npth=cg_array();
    let xy=m_take(16);let box=m_take(32);
    let vi=pc_first(j_get(board,"vias"));
    while vi {
        if puppy_pcb_xy_um(j_get(vi,"at"),xy) {
            let rec=m_take(24);
            store64(rec,load64(xy));store64(rec+8,load64(xy+8));
            store64(rec+16,puppy_pcb_mm_to_um(j_get(vi,"drill"),500));
            cg_push(pth,rec);
        }
        vi=load64(vi+24);
    }
    let pl=pc_first(j_get(board,"placements"));
    while pl {
        let comp=puppy_netlist_find_component(elec,j_string(pl,"component_id"));
        if comp {
            let wpads=cg_array();
            puppy_pcb_placement_world_pads(elec,pl,comp,0,wpads,box);
            let k=0;let pc=cg_count(wpads);
            while k<pc {
                let wp=cg_at(wpads,k);
                let dr=load64(wp+32);
                if dr>0 {
                    let rec=m_take(24);
                    store64(rec,load64(wp));store64(rec+8,load64(wp+8));store64(rec+16,dr);
                    cg_push(pth,rec);
                }
                k=k+1;
            }
        }
        pl=load64(pl+24);
    }
    let hl=pc_first(j_get(board,"holes"));
    while hl {
        if puppy_pcb_xy_um(j_get(hl,"at"),xy) {
            let rec=m_take(24);
            store64(rec,load64(xy));store64(rec+8,load64(xy+8));
            store64(rec+16,puppy_pcb_mm_to_um(j_get(hl,"diameter"),3000));
            cg_push(npth,rec);
        }
        hl=load64(hl+24);
    }
    f=m_cat(base,"-PTH.drl");if !puppy_fab_emit_excellon(pth,f) {return 0;}j_add(files,0,j_text(f));
    f=m_cat(base,"-NPTH.drl");if !puppy_fab_emit_excellon(npth,f) {return 0;}j_add(files,0,j_text(f));

    // CPL & BOM CSV
    f=m_cat(base,"-cpl.csv");if !puppy_fab_emit_cpl(elec,board,f) {return 0;}j_add(files,0,j_text(f));
    if include_bom {
        let bom_f=puppy_bom_export_csv(project,"");
        if bom_f {
            f=m_cat(base,"-bom.csv");
            if !puppy_write(f,load64(bom_f),load64(bom_f+8)) {return 0;}
            j_add(files,0,j_text(f));
        }
    }

    let man=j_object();
    cg_j_text(man,"status","ok");
    cg_j_text(man,"board",j_string(board,"id"));
    cg_j_text(man,"prefix",prefix);
    cg_j_text(man,"dir",dir_path);
    let cl=2;if is4 {cl=4;}
    cg_j_int(man,"copperLayerCount",cl);
    cg_j_int(man,"pthCount",cg_count(pth));
    cg_j_int(man,"npthCount",cg_count(npth));
    cg_j_int(man,"placementCount",cg_j_count(j_get(board,"placements")));
    cg_j_int(man,"trackCount",cg_j_count(j_get(board,"tracks")));
    cg_j_int(man,"viaCount",cg_j_count(j_get(board,"vias")));
    j_add(man,"files",files);

    let man_path=m_cat(base,"-fab-manifest.json");
    let man_txt=j_encode(man);
    if !puppy_write(man_path,man_txt,m_len(man_txt)) {return 0;}
    if out_manifest {store64(out_manifest,man_path);}
    return man;
}

fn puppy_pcb_exec_export_fab(doc,op,flags_out) {
    let dir_path=j_string(op,"dir");
    if !m_len(dir_path) {dir_path=j_string(op,"outputDir");}
    if !m_len(dir_path) {dir_path=j_string(op,"path");}
    let bw=j_string(op,"board");
    let prefix=j_string(op,"prefix");
    let inc_bom=1;
    let jb=j_get(op,"includeBom");if jb && !j_value(jb) {inc_bom=0;}
    let out_m=m_take(8);store64(out_m,0);
    if !puppy_pcb_export_fab(doc,dir_path,bw,prefix,inc_bom,out_m) {return 0;}
    if load64(out_m) {store64(flags_out+48,load64(out_m));}
    return doc;
}
