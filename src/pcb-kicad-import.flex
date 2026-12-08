// Native KiCad .kicad_mod S-expression footprint importer, custom landPattern builder,
// 4-layer stackup configurator, and keepout region ops.

global puppy_sexp_src=0;
global puppy_sexp_len=0;
global puppy_sexp_pos=0;

fn puppy_sexp_ws() {
    while puppy_sexp_pos<puppy_sexp_len {
        let c=load8(puppy_sexp_src+puppy_sexp_pos);
        if c==32 || c==9 || c==10 || c==13 {puppy_sexp_pos=puppy_sexp_pos+1;}
        else {return 0;}
    }
    return 0;
}

fn puppy_sexp_parse_node() {
    puppy_sexp_ws();
    if puppy_sexp_pos>=puppy_sexp_len {return 0;}
    let c=load8(puppy_sexp_src+puppy_sexp_pos);
    if c==40 {
        puppy_sexp_pos=puppy_sexp_pos+1;
        let list=j_array();
        while puppy_sexp_pos<puppy_sexp_len {
            puppy_sexp_ws();
            if puppy_sexp_pos>=puppy_sexp_len {return list;}
            if load8(puppy_sexp_src+puppy_sexp_pos)==41 {
                puppy_sexp_pos=puppy_sexp_pos+1;
                return list;
            }
            let child=puppy_sexp_parse_node();
            if child {j_add(list,0,child);}
        }
        return list;
    }
    if c==41 {return 0;}
    if c==34 {
        puppy_sexp_pos=puppy_sexp_pos+1;
        let buf=m_buffer();
        let ch_box=m_take(8);
        while puppy_sexp_pos<puppy_sexp_len {
            let ch=load8(puppy_sexp_src+puppy_sexp_pos);
            puppy_sexp_pos=puppy_sexp_pos+1;
            if ch==34 {return j_text(m_data(buf));}
            if ch==92 && puppy_sexp_pos<puppy_sexp_len {
                let esc=load8(puppy_sexp_src+puppy_sexp_pos);
                puppy_sexp_pos=puppy_sexp_pos+1;
                store8(ch_box,esc);m_append(buf,ch_box,1);
            }else {
                store8(ch_box,ch);m_append(buf,ch_box,1);
            }
        }
        return j_text(m_data(buf));
    }
    let start=puppy_sexp_pos;
    let stop=0;
    while !stop && puppy_sexp_pos<puppy_sexp_len {
        let ch=load8(puppy_sexp_src+puppy_sexp_pos);
        if ch==32 || ch==9 || ch==10 || ch==13 || ch==40 || ch==41 {stop=1;}
        else {puppy_sexp_pos=puppy_sexp_pos+1;}
    }
    return j_text(m_slice(puppy_sexp_src+start,puppy_sexp_pos-start));
}

fn puppy_sexp_tag(node) {
    if !node || j_kind(node)!=3 {return "";}
    let f=pc_first(node);
    if !f || j_kind(f)!=2 {return "";}
    return j_value(f);
}

fn puppy_sexp_arg(node,idx) {
    if !node || j_kind(node)!=3 {return 0;}
    let p=pc_first(node);let i=0;
    while p && i<idx {p=load64(p+24);i=i+1;}
    return p;
}

fn puppy_sexp_find_child(node,tag) {
    if !node || j_kind(node)!=3 {return 0;}
    let p=pc_first(node);
    while p {
        if m_eq(puppy_sexp_tag(p),tag) {return p;}
        p=load64(p+24);
    }
    return 0;
}

fn puppy_sexp_um(node,idx) {
    let a=puppy_sexp_arg(node,idx);
    if !a {return 0;}
    let s=j_value(a);
    if !s || !m_len(s) {return 0;}
    let nm=cg_number_bounded(j_text(s),5000);
    if cg_error {cg_error=0;return 0;}
    return nm/1000;
}

fn puppy_sexp_int(node,idx) {
    let a=puppy_sexp_arg(node,idx);
    if !a {return 0;}
    let s=j_value(a);
    if !s || !m_len(s) {return 0;}
    let nm=cg_number_bounded(j_text(s),5000);
    if cg_error {cg_error=0;return 0;}
    return nm/1000000;
}

fn puppy_kicad_parse_mod(text,comp,lib_name) {
    puppy_sexp_src=text;puppy_sexp_len=m_len(text);puppy_sexp_pos=0;
    let root=puppy_sexp_parse_node();
    let root_tag=puppy_sexp_tag(root);
    if !m_eq(root_tag,"footprint") && !m_eq(root_tag,"module") {
        cg_fail("Expected (footprint ...) or (module ...) in .kicad_mod");return 0;
    }
    let fp_name=j_value(puppy_sexp_arg(root,1));
    if !m_len(fp_name) {fp_name="CustomFootprint";}

    let pads=j_array();
    let b_minx=100000000;let b_miny=100000000;let b_maxx=-100000000;let b_maxy=-100000000;
    let c_minx=100000000;let c_miny=100000000;let c_maxx=-100000000;let c_maxy=-100000000;
    let has_body=0;let has_crt=0;
    let keepouts=j_array();

    let ch=pc_first(root);
    while ch {
        let tag=puppy_sexp_tag(ch);
        if m_eq(tag,"pad") {
            let pnum=j_value(puppy_sexp_arg(ch,1));
            let ptype=j_value(puppy_sexp_arg(ch,2));
            let pshape=j_value(puppy_sexp_arg(ch,3));
            let at_n=puppy_sexp_find_child(ch,"at");
            let sz_n=puppy_sexp_find_child(ch,"size");
            let dr_n=puppy_sexp_find_child(ch,"drill");
            let lay_n=puppy_sexp_find_child(ch,"layers");
            let px=0;let py=0;let prot=0;
            if at_n {
                px=puppy_sexp_um(at_n,1);
                py=-puppy_sexp_um(at_n,2);
                prot=puppy_sexp_int(at_n,3);
            }
            let pw=1000;let ph=1000;
            if sz_n {
                pw=puppy_sexp_um(sz_n,1);
                ph=puppy_sexp_um(sz_n,2);
                if ph<=0 {ph=pw;}
            }
            if prot==90 || prot==-90 || prot==270 || prot==-270 {
                let tmp=pw;pw=ph;ph=tmp;
            }
            let drill=0;
            if dr_n {
                let d1=j_value(puppy_sexp_arg(dr_n,1));
                if m_eq(d1,"oval") {drill=puppy_sexp_um(dr_n,2);}
                else {drill=puppy_sexp_um(dr_n,1);}
            }
            let sh="rect";
            if m_eq(pshape,"circle") {sh="circle";}
            else if m_eq(pshape,"oval") {sh="oval";}
            let layer="F.Cu";
            if lay_n {
                let la=j_value(puppy_sexp_arg(lay_n,1));
                if m_eq(la,"B.Cu") {layer="B.Cu";}
                else if m_eq(la,"*.Cu") {layer="*.Cu";}
            }
            if m_len(pnum) {
                let po=j_object();
                cg_j_text(po,"number",pnum);
                j_add(po,"at",puppy_pcb_make_xy_json(px,py));
                j_add(po,"size",puppy_pcb_make_xy_json(pw,ph));
                if drill>0 {j_add(po,"drill",puppy_pcb_um_to_json(drill));}
                cg_j_text(po,"shape",sh);
                j_add(po,"smd",j_new(5,m_eq(ptype,"smd")!=0));
                cg_j_text(po,"layer",layer);
                j_add(pads,0,po);
            }
            if px-pw/2<b_minx {b_minx=px-pw/2;}if px+pw/2>b_maxx {b_maxx=px+pw/2;}
            if py-ph/2<b_miny {b_miny=py-ph/2;}if py+ph/2>b_maxy {b_maxy=py+ph/2;}
            has_body=1;
        }else if m_eq(tag,"fp_line") || m_eq(tag,"fp_rect") {
            let st_n=puppy_sexp_find_child(ch,"start");
            let en_n=puppy_sexp_find_child(ch,"end");
            let lay_n=puppy_sexp_find_child(ch,"layer");
            if st_n && en_n {
                let x0=puppy_sexp_um(st_n,1);let y0=-puppy_sexp_um(st_n,2);
                let x1=puppy_sexp_um(en_n,1);let y1=-puppy_sexp_um(en_n,2);
                let lnm="";if lay_n {lnm=j_value(puppy_sexp_arg(lay_n,1));}
                if m_eq(lnm,"F.CrtYd") || m_eq(lnm,"B.CrtYd") {
                    if x0<c_minx {c_minx=x0;}if x0>c_maxx {c_maxx=x0;}
                    if x1<c_minx {c_minx=x1;}if x1>c_maxx {c_maxx=x1;}
                    if y0<c_miny {c_miny=y0;}if y0>c_maxy {c_maxy=y0;}
                    if y1<c_miny {c_miny=y1;}if y1>c_maxy {c_maxy=y1;}
                    has_crt=1;
                }else if m_eq(lnm,"F.Fab") || m_eq(lnm,"F.SilkS") || m_eq(lnm,"B.Fab") {
                    if x0<b_minx {b_minx=x0;}if x0>b_maxx {b_maxx=x0;}
                    if x1<b_minx {b_minx=x1;}if x1>b_maxx {b_maxx=x1;}
                    if y0<b_miny {b_miny=y0;}if y0>b_maxy {b_maxy=y0;}
                    if y1<b_miny {b_miny=y1;}if y1>b_maxy {b_maxy=y1;}
                    has_body=1;
                }
            }
        }else if m_eq(tag,"zone") {
            let ko_n=puppy_sexp_find_child(ch,"keepout");
            let poly_n=puppy_sexp_find_child(ch,"polygon");
            if ko_n && poly_n {
                let pts_n=puppy_sexp_find_child(poly_n,"pts");
                if pts_n {
                    let kx0=100000000;let ky0=100000000;let kx1=-100000000;let ky1=-100000000;
                    let pt=pc_first(pts_n);
                    while pt {
                        if m_eq(puppy_sexp_tag(pt),"xy") {
                            let x=puppy_sexp_um(pt,1);let y=-puppy_sexp_um(pt,2);
                            if x<kx0 {kx0=x;}if x>kx1 {kx1=x;}
                            if y<ky0 {ky0=y;}if y>ky1 {ky1=y;}
                        }
                        pt=load64(pt+24);
                    }
                    if kx1>kx0 && ky1>ky0 {
                        let ko=j_object();
                        j_add(ko,"min",puppy_pcb_make_xy_json(kx0,ky0));
                        j_add(ko,"max",puppy_pcb_make_xy_json(kx1,ky1));
                        j_add(keepouts,0,ko);
                    }
                }
            }
        }
        ch=load64(ch+24);
    }
    if !has_body {b_minx=-1500;b_miny=-1500;b_maxx=1500;b_maxy=1500;}
    let pat=j_object();
    cg_j_text(pat,"footprint",fp_name);
    if m_len(lib_name) {cg_j_text(pat,"library",lib_name);}
    j_add(pat,"min",puppy_pcb_make_xy_json(b_minx,b_miny));
    j_add(pat,"max",puppy_pcb_make_xy_json(b_maxx,b_maxy));
    if has_crt {
        let crt=j_object();
        j_add(crt,"min",puppy_pcb_make_xy_json(c_minx,c_miny));
        j_add(crt,"max",puppy_pcb_make_xy_json(c_maxx,c_maxy));
        j_add(pat,"courtyard",crt);
    }
    if cg_j_count(keepouts)>0 {j_add(pat,"keepouts",keepouts);}
    j_add(pat,"pads",pads);

    cg_j_text(comp,"footprint",fp_name);
    cg_j_set(comp,"landPattern",pat);
    return pat;
}

fn puppy_pcb_exec_import_footprint(doc,op,flags_out) {
    let elec=puppy_netlist_electrical(doc);
    let comp=puppy_netlist_find_component(elec,j_string(op,"component"));
    if !comp {cg_fail("Component not found for import_footprint");return 0;}
    let text=j_string(op,"content");
    if !m_len(text) {
        let path=j_string(op,"path");
        if !m_len(path) {cg_fail("import_footprint requires 'path' or 'content'");return 0;}
        text=puppy_read_limit(path,4194304);
        if !text {cg_fail("Cannot read .kicad_mod file");return 0;}
    }
    let lib_name=j_string(op,"library");
    if !puppy_kicad_parse_mod(text,comp,lib_name) {return 0;}
    store64(flags_out,1);
    store64(flags_out+48,j_string(comp,"id"));
    return doc;
}

fn puppy_pcb_exec_add_land_pattern(doc,op,flags_out) {
    let elec=puppy_netlist_electrical(doc);
    let comp=puppy_netlist_find_component(elec,j_string(op,"component"));
    if !comp {cg_fail("Component not found for add_land_pattern");return 0;}
    let fp=j_string(op,"footprint");
    if !m_len(fp) {fp=j_string(comp,"footprint");}
    if !m_len(fp) {fp="CustomPattern";}
    let pat=j_object();
    cg_j_text(pat,"footprint",fp);
    if m_len(j_string(op,"library")) {cg_j_text(pat,"library",j_string(op,"library"));}
    if j_get(op,"min") {j_add(pat,"min",j_parse(j_encode(j_get(op,"min"))));}
    else {j_add(pat,"min",puppy_pcb_make_xy_json(-2000,-2000));}
    if j_get(op,"max") {j_add(pat,"max",j_parse(j_encode(j_get(op,"max"))));}
    else {j_add(pat,"max",puppy_pcb_make_xy_json(2000,2000));}
    if j_get(op,"courtyard") {j_add(pat,"courtyard",j_parse(j_encode(j_get(op,"courtyard"))));}
    let pads=j_array();
    if j_get(op,"pads") && j_kind(j_get(op,"pads"))==3 {
        let p=pc_first(j_get(op,"pads"));
        while p {j_add(pads,0,j_parse(j_encode(p)));p=load64(p+24);}
    }else if j_get(op,"rowPair") && j_kind(j_get(op,"rowPair"))==4 {
        let rp=j_get(op,"rowPair");
        let cnt=j_integer(rp,"pinsPerRow");if cnt<=0 {cnt=10;}
        let pitch=puppy_pcb_mm_to_um(j_get(rp,"pitchMm"),400);
        let row_gap=puppy_pcb_mm_to_um(j_get(rp,"rowGapMm"),2000);
        let pw=puppy_pcb_mm_to_um(j_get(rp,"padW"),250);
        let ph=puppy_pcb_mm_to_um(j_get(rp,"padH"),900);
        let k=0;
        let x0=-((cnt-1)*pitch)/2;
        while k<cnt {
            let x=x0+k*pitch;
            let p1=j_object();cg_j_text(p1,"number",m_int(k*2+1));
            j_add(p1,"at",puppy_pcb_make_xy_json(x,-row_gap/2));
            j_add(p1,"size",puppy_pcb_make_xy_json(pw,ph));
            cg_j_text(p1,"shape","rect");j_add(pads,0,p1);
            let p2=j_object();cg_j_text(p2,"number",m_int(k*2+2));
            j_add(p2,"at",puppy_pcb_make_xy_json(x,row_gap/2));
            j_add(p2,"size",puppy_pcb_make_xy_json(pw,ph));
            cg_j_text(p2,"shape","rect");j_add(pads,0,p2);
            k=k+1;
        }
    }
    j_add(pat,"pads",pads);
    cg_j_text(comp,"footprint",fp);
    cg_j_set(comp,"landPattern",pat);
    store64(flags_out,1);
    store64(flags_out+48,j_string(comp,"id"));
    return doc;
}

fn puppy_pcb_exec_set_stackup(doc,op,flags_out) {
    let b=puppy_pcb_ensure_editable_board(doc,j_string(op,"board"));
    if !b {return 0;}
    if j_get(op,"copperLayerCount") {
        let cnt=j_integer(op,"copperLayerCount");
        if cnt!=2 && cnt!=4 {cg_fail("copperLayerCount must be 2 or 4");return 0;}
        cg_j_int(b,"copperLayerCount",cnt);
        if cnt==4 && !j_get(op,"stackup") && !j_get(b,"stackup") {
            // Default JLC04161H-2116 4-layer 1.6 mm stackup
            let st=j_array();
            let l0=j_object();j_add(l0,"thickness",cg_json_number(35000));j_add(st,0,l0);
            let l1=j_object();j_add(l1,"thickness",cg_json_number(116400));cg_j_text(l1,"type","prepreg");cg_j_text(l1,"material","FR4 2116");j_add(st,0,l1);
            let l2=j_object();j_add(l2,"thickness",cg_json_number(15200));j_add(st,0,l2);
            let l3=j_object();j_add(l3,"thickness",cg_json_number(1265000));cg_j_text(l3,"type","core");cg_j_text(l3,"material","FR4");j_add(st,0,l3);
            let l4=j_object();j_add(l4,"thickness",cg_json_number(15200));j_add(st,0,l4);
            let l5=j_object();j_add(l5,"thickness",cg_json_number(116400));cg_j_text(l5,"type","prepreg");cg_j_text(l5,"material","FR4 2116");j_add(st,0,l5);
            let l6=j_object();j_add(l6,"thickness",cg_json_number(35000));j_add(st,0,l6);
            cg_j_set(b,"stackup",st);
        }
    }
    if j_get(op,"stackup") && j_kind(j_get(op,"stackup"))==3 {
        cg_j_set(b,"stackup",j_parse(j_encode(j_get(op,"stackup"))));
    }
    if j_get(op,"impedanceControlled") {cg_j_set(b,"impedanceControlled",j_new(5,j_value(j_get(op,"impedanceControlled"))!=0));}
    if j_get(op,"assemblyShowRouting") {cg_j_set(b,"assemblyShowRouting",j_new(5,j_value(j_get(op,"assemblyShowRouting"))!=0));}
    if j_get(op,"clearanceMm") {cg_j_set(b,"clearance",j_parse(j_encode(j_get(op,"clearanceMm"))));}
    if j_get(op,"minDrillMm") {cg_j_set(b,"minDrillMm",j_parse(j_encode(j_get(op,"minDrillMm"))));}
    if j_get(op,"maxDiffSkewMm") {cg_j_set(b,"maxDiffSkewMm",j_parse(j_encode(j_get(op,"maxDiffSkewMm"))));}
    store64(flags_out,1);
    return doc;
}

fn puppy_pcb_exec_add_keepout(doc,op,flags_out) {
    let b=puppy_pcb_ensure_editable_board(doc,j_string(op,"board"));
    if !b {return 0;}
    if !j_get(op,"min") || !j_get(op,"max") {cg_fail("add_keepout requires 'min' and 'max'");return 0;}
    let kos=j_get(b,"keepouts");
    if !kos || j_kind(kos)!=3 {kos=j_array();cg_j_set(b,"keepouts",kos);}
    let kid=puppy_netlist_next_id(kos,"ko-");
    let ko=j_object();
    cg_j_text(ko,"id",kid);
    let nm=j_string(op,"name");if !m_len(nm) {nm=kid;}
    cg_j_text(ko,"name",nm);
    let lay=j_string(op,"layer");if !m_len(lay) {lay="F.CrtYd";}
    cg_j_text(ko,"layer",lay);
    let kind=j_string(op,"kind");if !m_len(kind) {kind="component";}
    cg_j_text(ko,"kind",kind);
    j_add(ko,"min",j_parse(j_encode(j_get(op,"min"))));
    j_add(ko,"max",j_parse(j_encode(j_get(op,"max"))));
    if m_len(j_string(op,"excludeRef")) {cg_j_text(ko,"excludeRef",j_string(op,"excludeRef"));}
    j_add(kos,0,ko);
    store64(flags_out,1);
    store64(flags_out+48,kid);
    return doc;
}

fn puppy_pcb_exec_add_reg_check(doc,op,flags_out) {
    let b=puppy_pcb_ensure_editable_board(doc,j_string(op,"board"));
    if !b {return 0;}
    let ra=j_string(op,"refA");let rb=j_string(op,"refB");
    if !m_len(ra) || !m_len(rb) || !j_get(op,"expectedDeltaMm") {
        cg_fail("add_registration_check requires refA, refB, expectedDeltaMm");return 0;
    }
    let chks=j_get(b,"registrationChecks");
    if !chks || j_kind(chks)!=3 {chks=j_array();cg_j_set(b,"registrationChecks",chks);}
    let rid=puppy_netlist_next_id(chks,"reg-");
    let rc=j_object();
    cg_j_text(rc,"id",rid);
    let nm=j_string(op,"name");if !m_len(nm) {nm=rid;}
    cg_j_text(rc,"name",nm);
    cg_j_text(rc,"refA",ra);cg_j_text(rc,"refB",rb);
    j_add(rc,"expectedDeltaMm",j_parse(j_encode(j_get(op,"expectedDeltaMm"))));
    if j_get(op,"toleranceMm") {j_add(rc,"toleranceMm",j_parse(j_encode(j_get(op,"toleranceMm"))));}
    j_add(chks,0,rc);
    store64(flags_out,1);
    store64(flags_out+48,rid);
    return doc;
}
