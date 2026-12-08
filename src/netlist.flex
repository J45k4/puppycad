// Native Netlist data model, authoring ops, Electrical Rules Check (ERC),
// KiCad/JSON exporters, and docked Netlist inspector panel.
// Stores schematic/board connectivity at top-level `project.electrical`
// (compatible with both PuppyCAD v4 and Studio schema-v1 documents).

global puppy_netlist_open=0;
global puppy_netlist_tab=0;           // 0 = Nets, 1 = Components, 2 = ERC
global puppy_netlist_sel_idx=0;
global puppy_netlist_scroll=0;
global puppy_netlist_detail_scroll=0;
global puppy_netlist_hover=0;
global puppy_netlist_sync_pending=0;

fn puppy_netlist_close_resources() {
    puppy_netlist_open=0;
    puppy_netlist_hover=0;
    return 1;
}

fn puppy_netlist_available(project) {
    return project && !puppy_sheet_scene && !puppy_reader_report && !puppy_history_rows;
}

fn puppy_netlist_panel_contains(x,y) {
    return 0;
}

// --- JSON & Schema Helpers ---
fn puppy_netlist_electrical(project) {
    if !project || j_kind(project)!=4 {return 0;}
    let elec=j_get(project,"electrical");
    if elec && j_kind(elec)==4 {return elec;}
    return 0;
}

fn puppy_netlist_ensure(project) {
    let elec=j_get(project,"electrical");
    if !elec || j_kind(elec)!=4 {
        elec=j_object();
        cg_j_set(project,"electrical",elec);
    }
    if !j_get(elec,"net_classes") || j_kind(j_get(elec,"net_classes"))!=3 {
        cg_j_set(elec,"net_classes",j_array());
    }
    if !j_get(elec,"components") || j_kind(j_get(elec,"components"))!=3 {
        cg_j_set(elec,"components",j_array());
    }
    if !j_get(elec,"nets") || j_kind(j_get(elec,"nets"))!=3 {
        cg_j_set(elec,"nets",j_array());
    }
    return elec;
}

fn puppy_netlist_arr(elec,key) {
    if !elec {return 0;}
    let a=j_get(elec,key);
    if a && j_kind(a)==3 {return a;}
    return 0;
}

fn puppy_netlist_clone_without(arr,drop_node) {
    let out=j_array();
    let p=pc_first(arr);
    while p {
        if p!=drop_node {j_add(out,0,j_parse(j_encode(p)));}
        p=load64(p+24);
    }
    return out;
}

fn puppy_netlist_next_id(arr,prefix) {
    let n=1;
    let plen=m_len(prefix);
    let row=pc_first(arr);
    while row {
        let id=j_string(row,"id");
        if m_len(id)>plen && m_eq(m_slice(id,plen),prefix) {
            let v=m_number(id+plen);
            if v>=n {n=v+1;}
        }
        row=load64(row+24);
    }
    let cand=m_cat(prefix,m_int(n));
    let taken=1;
    while taken {
        taken=0;row=pc_first(arr);
        while row && !taken {
            if m_eq(j_string(row,"id"),cand) {taken=1;}
            row=load64(row+24);
        }
        if taken {n=n+1;cand=m_cat(prefix,m_int(n));}
    }
    return cand;
}

fn puppy_netlist_next_ref(comps,prefix) {
    let n=1;
    let plen=m_len(prefix);
    let row=pc_first(comps);
    while row {
        let ref=j_string(row,"reference");
        if m_len(ref)>plen && m_eq(m_slice(ref,plen),prefix) {
            let v=m_number(ref+plen);
            if v>=n {n=v+1;}
        }
        row=load64(row+24);
    }
    let cand=m_cat(prefix,m_int(n));
    let taken=1;
    while taken {
        taken=0;row=pc_first(comps);
        while row && !taken {
            if m_eq(j_string(row,"reference"),cand) {taken=1;}
            row=load64(row+24);
        }
        if taken {n=n+1;cand=m_cat(prefix,m_int(n));}
    }
    return cand;
}

fn puppy_netlist_next_net_name(nets,prefix) {
    let n=1;
    let cand=m_cat(prefix,m_int(n));
    let taken=1;
    while taken {
        taken=0;
        let row=pc_first(nets);
        while row && !taken {
            if m_eq(j_string(row,"name"),cand) {taken=1;}
            row=load64(row+24);
        }
        if taken {n=n+1;cand=m_cat(prefix,m_int(n));}
    }
    return cand;
}

fn puppy_netlist_find_component(elec,wanted) {
    if !elec || !wanted || !m_len(wanted) {return 0;}
    let c=pc_first(puppy_netlist_arr(elec,"components"));
    while c {
        if m_eq(j_string(c,"id"),wanted) || m_eq(j_string(c,"reference"),wanted) {return c;}
        c=load64(c+24);
    }
    return 0;
}

fn puppy_netlist_find_pin(comp,wanted) {
    if !comp || !wanted || !m_len(wanted) {return 0;}
    let p=pc_first(j_get(comp,"pins"));
    while p {
        if m_eq(j_string(p,"id"),wanted) || m_eq(j_string(p,"number"),wanted) || m_eq(j_string(p,"name"),wanted) {
            return p;
        }
        p=load64(p+24);
    }
    return 0;
}

fn puppy_netlist_find_net(elec,wanted) {
    if !elec || !wanted || !m_len(wanted) {return 0;}
    let n=pc_first(puppy_netlist_arr(elec,"nets"));
    while n {
        if m_eq(j_string(n,"id"),wanted) || m_eq(j_string(n,"name"),wanted) {return n;}
        n=load64(n+24);
    }
    return 0;
}

fn puppy_netlist_find_class(elec,wanted) {
    if !elec || !wanted || !m_len(wanted) {return 0;}
    let nc=pc_first(puppy_netlist_arr(elec,"net_classes"));
    while nc {
        if m_eq(j_string(nc,"id"),wanted) || m_eq(j_string(nc,"name"),wanted) {return nc;}
        nc=load64(nc+24);
    }
    return 0;
}

fn puppy_netlist_pin_net(elec,comp_id,pin_id) {
    if !elec || !m_len(comp_id) || !m_len(pin_id) {return 0;}
    let net=pc_first(puppy_netlist_arr(elec,"nets"));
    while net {
        let ep=pc_first(j_get(net,"endpoints"));
        while ep {
            if m_eq(j_string(ep,"component_id"),comp_id) && m_eq(j_string(ep,"pin_id"),pin_id) {
                return net;
            }
            ep=load64(ep+24);
        }
        net=load64(net+24);
    }
    return 0;
}

fn puppy_netlist_role_valid(role) {
    if !role || !m_len(role) {return 1;}
    return m_eq(role,"passive") || m_eq(role,"input") || m_eq(role,"output")
        || m_eq(role,"bidirectional") || m_eq(role,"power_in") || m_eq(role,"power_out")
        || m_eq(role,"open_collector") || m_eq(role,"unspecified");
}

fn puppy_netlist_kicad_pintype(role) {
    if !role || !m_len(role) || m_eq(role,"passive") {return "passive";}
    if m_eq(role,"input") {return "input";}
    if m_eq(role,"output") {return "output";}
    if m_eq(role,"bidirectional") {return "bidirectional";}
    if m_eq(role,"power_in") {return "power_in";}
    if m_eq(role,"power_out") {return "power_out";}
    if m_eq(role,"open_collector") {return "open_collector";}
    return "unspecified";
}

fn puppy_netlist_net_is_power(elec,net) {
    let nm=j_string(net,"name");
    if m_eq(nm,"VCC") || m_eq(nm,"VDD") || m_eq(nm,"GND") || m_eq(nm,"VSS")
        || m_eq(nm,"3V3") || m_eq(nm,"5V") || m_eq(nm,"12V") || m_eq(nm,"24V")
        || m_eq(nm,"VBAT") || m_eq(nm,"VIN") || m_eq(nm,"VBUS") {
        return 1;
    }
    let cid=j_string(net,"class_id");
    if m_len(cid) {
        let cls=puppy_netlist_find_class(elec,cid);
        let cname=j_string(cls,"name");
        if m_eq(cname,"Power") || m_eq(cname,"power") || m_eq(cname,"PWR") {return 1;}
    }
    return 0;
}

fn puppy_netlist_format_mm(nm) {
    let neg=nm<0;let a=cg_abs(nm);
    let mills=(a+500)/1000;
    let whole=mills/1000;let frac=mills%1000;
    let fstr=m_int(frac);
    if frac<10 {fstr=m_cat("00",fstr);}
    else if frac<100 {fstr=m_cat("0",fstr);}
    let len=3;
    while len>0 && load8(fstr+len-1)==48 {len=len-1;}
    let s=m_int(whole);
    if len>0 {s=m_cat(s,m_cat(".",m_slice(fstr,len)));}
    if neg && (whole || len>0) {return m_cat("-",s);}
    return s;
}

// --- Authoring Operations ---
fn puppy_netlist_add_net_class(doc,cid,name,min_w_j,clr_j,out_id_ptr) {
    if !name || !m_len(name) {cg_fail("Net class requires a name");return 0;}
    let w_nm=250000;let c_nm=200000;
    if min_w_j {w_nm=cg_number(min_w_j);if cg_error {return 0;}}
    if clr_j {c_nm=cg_number(clr_j);if cg_error {return 0;}}
    if w_nm<50000 || w_nm>10000000 {cg_fail("Net class minimum_width must be 0.05..10 mm");return 0;}
    if c_nm<50000 || c_nm>10000000 {cg_fail("Net class clearance must be 0.05..10 mm");return 0;}

    let elec=puppy_netlist_ensure(doc);
    let classes=j_get(elec,"net_classes");
    let target=0;
    if cid && m_len(cid) {target=puppy_netlist_find_class(elec,cid);}

    let row=pc_first(classes);
    while row {
        if row!=target && m_eq(j_string(row,"name"),name) {
            cg_fail(m_cat("Duplicate net class name: ",name));return 0;
        }
        if cid && m_len(cid) && row!=target && m_eq(j_string(row,"id"),cid) {
            cg_fail(m_cat("Duplicate net class ID: ",cid));return 0;
        }
        row=load64(row+24);
    }

    if !target {
        let final_id=cid;
        if !final_id || !m_len(final_id) {final_id=puppy_netlist_next_id(classes,"class-");}
        target=j_object();
        cg_j_text(target,"id",final_id);
        j_add(classes,0,target);
    }
    cg_j_text(target,"name",name);
    cg_j_set(target,"minimum_width",cg_json_number(w_nm));
    cg_j_set(target,"clearance",cg_json_number(c_nm));
    if out_id_ptr {store64(out_id_ptr,j_string(target,"id"));}
    return 1;
}

fn puppy_netlist_remove_net_class(doc,wanted) {
    let elec=puppy_netlist_electrical(doc);
    let cls=puppy_netlist_find_class(elec,wanted);
    if !cls {cg_fail("Net class not found");return 0;}
    let cid=j_string(cls,"id");
    cg_j_set(elec,"net_classes",puppy_netlist_clone_without(j_get(elec,"net_classes"),cls));
    let net=pc_first(j_get(elec,"nets"));
    while net {
        if m_eq(j_string(net,"class_id"),cid) {puppy_j_remove(net,"class_id");}
        net=load64(net+24);
    }
    return 1;
}

fn puppy_netlist_build_pins(pins_json,pin_count) {
    let out=j_array();
    let seen_id=j_object();
    let seen_num=j_object();
    if pins_json && j_kind(pins_json)==3 && pc_first(pins_json) {
        let idx=1;
        let row=pc_first(pins_json);
        while row {
            if j_kind(row)!=4 {cg_fail("Component pin must be an object");return 0;}
            let pnum=j_string(row,"number");
            if !m_len(pnum) && j_get(row,"number") && j_kind(j_get(row,"number"))==1 {
                pnum=m_int(j_value(j_get(row,"number")));
            }
            if !m_len(pnum) {pnum=m_int(idx);}
            let pid=j_string(row,"id");
            if !m_len(pid) {pid=m_cat("pin-",pnum);}
            if j_get(seen_id,pid) {cg_fail(m_cat("Duplicate pin ID: ",pid));return 0;}
            if j_get(seen_num,pnum) {cg_fail(m_cat("Duplicate pin number: ",pnum));return 0;}
            let role=j_string(row,"role");
            if !puppy_netlist_role_valid(role) {cg_fail(m_cat("Unsupported pin role: ",role));return 0;}
            cg_j_int(seen_id,pid,1);cg_j_int(seen_num,pnum,1);

            let pin=j_object();
            cg_j_text(pin,"id",pid);
            cg_j_text(pin,"number",pnum);
            let pname=j_string(row,"name");
            if m_len(pname) {cg_j_text(pin,"name",pname);}
            if m_len(role) {cg_j_text(pin,"role",role);}
            else {cg_j_text(pin,"role","passive");}
            if j_value(j_get(row,"no_connect")) {j_add(pin,"no_connect",j_new(5,1));}
            j_add(out,0,pin);
            idx=idx+1;row=load64(row+24);
        }
        return out;
    }
    let cnt=pin_count;
    if cnt<=0 {cnt=2;}
    if cnt>256 {cg_fail("Component pin count must be 1..256");return 0;}
    let i=1;
    while i<=cnt {
        let pin=j_object();
        cg_j_text(pin,"id",m_cat("pin-",m_int(i)));
        cg_j_text(pin,"number",m_int(i));
        cg_j_text(pin,"role","passive");
        j_add(out,0,pin);
        i=i+1;
    }
    return out;
}

fn puppy_netlist_prune_component_endpoints(elec,comp) {
    let cid=j_string(comp,"id");
    let net=pc_first(j_get(elec,"nets"));
    while net {
        let ends=j_get(net,"endpoints");
        let kept=j_array();
        let ep=pc_first(ends);
        while ep {
            let keep=1;
            if m_eq(j_string(ep,"component_id"),cid) {
                let pin=puppy_netlist_find_pin(comp,j_string(ep,"pin_id"));
                if !pin || j_value(j_get(pin,"no_connect")) {keep=0;}
            }
            if keep {j_add(kept,0,j_parse(j_encode(ep)));}
            ep=load64(ep+24);
        }
        cg_j_set(net,"endpoints",kept);
        net=load64(net+24);
    }
    return 1;
}

fn puppy_netlist_add_component(doc,cid,reference,value,footprint,part_id,pins_json,pin_count,out_id_ptr) {
    if !reference || !m_len(reference) {cg_fail("Component requires a reference designator");return 0;}
    let pins=puppy_netlist_build_pins(pins_json,pin_count);
    if !pins {return 0;}

    let elec=puppy_netlist_ensure(doc);
    let comps=j_get(elec,"components");
    let target=0;
    if cid && m_len(cid) {
        let existing=pc_first(comps);
        while existing {
            if m_eq(j_string(existing,"id"),cid) {target=existing;}
            existing=load64(existing+24);
        }
    }

    let row=pc_first(comps);
    while row {
        if row!=target && m_eq(j_string(row,"reference"),reference) {
            cg_fail(m_cat("Duplicate component reference: ",reference));return 0;
        }
        row=load64(row+24);
    }

    if !target {
        let final_id=cid;
        if !final_id || !m_len(final_id) {final_id=puppy_netlist_next_id(comps,"comp-");}
        target=j_object();
        cg_j_text(target,"id",final_id);
        j_add(comps,0,target);
    }
    cg_j_text(target,"reference",reference);
    if value && m_len(value) {cg_j_text(target,"value",value);}
    else {puppy_j_remove(target,"value");}
    if footprint && m_len(footprint) {cg_j_text(target,"footprint",footprint);}
    else {puppy_j_remove(target,"footprint");}
    if part_id && m_len(part_id) {cg_j_text(target,"part_id",part_id);}
    else {puppy_j_remove(target,"part_id");}
    cg_j_set(target,"pins",pins);
    puppy_netlist_prune_component_endpoints(elec,target);
    if out_id_ptr {store64(out_id_ptr,j_string(target,"id"));}
    return 1;
}

fn puppy_netlist_remove_component(doc,wanted) {
    let elec=puppy_netlist_electrical(doc);
    let comp=puppy_netlist_find_component(elec,wanted);
    if !comp {cg_fail("Component not found");return 0;}
    let cid=j_string(comp,"id");
    cg_j_set(elec,"components",puppy_netlist_clone_without(j_get(elec,"components"),comp));
    let net=pc_first(j_get(elec,"nets"));
    while net {
        let kept=j_array();
        let ep=pc_first(j_get(net,"endpoints"));
        while ep {
            if !m_eq(j_string(ep,"component_id"),cid) {
                j_add(kept,0,j_parse(j_encode(ep)));
            }
            ep=load64(ep+24);
        }
        cg_j_set(net,"endpoints",kept);
        net=load64(net+24);
    }
    return 1;
}

fn puppy_netlist_remove_ep_from_net(net,comp_id,pin_id) {
    let ends=j_get(net,"endpoints");
    let kept=j_array();
    let removed=0;
    let ep=pc_first(ends);
    while ep {
        if m_eq(j_string(ep,"component_id"),comp_id) && m_eq(j_string(ep,"pin_id"),pin_id) {
            removed=1;
        }else {
            j_add(kept,0,j_parse(j_encode(ep)));
        }
        ep=load64(ep+24);
    }
    if removed {cg_j_set(net,"endpoints",kept);}
    return removed;
}

fn puppy_netlist_connect_pin(doc,net_wanted,comp_wanted,pin_wanted,allow_move,auto_create) {
    if !net_wanted || !m_len(net_wanted) {cg_fail("Specify a net ID or name");return 0;}
    let elec=puppy_netlist_ensure(doc);
    let comp=puppy_netlist_find_component(elec,comp_wanted);
    if !comp {cg_fail(m_cat("Component not found: ",comp_wanted));return 0;}
    let pin=puppy_netlist_find_pin(comp,pin_wanted);
    if !pin {cg_fail(m_cat("Pin not found on ",j_string(comp,"reference")));return 0;}
    if j_value(j_get(pin,"no_connect")) {
        cg_fail(m_cat("Pin is marked no_connect on ",j_string(comp,"reference")));return 0;
    }

    let net=puppy_netlist_find_net(elec,net_wanted);
    if !net {
        if !auto_create {cg_fail(m_cat("Net not found: ",net_wanted));return 0;}
        let nets=j_get(elec,"nets");
        let nid=puppy_netlist_next_id(nets,"net-");
        net=j_object();
        cg_j_text(net,"id",nid);
        cg_j_text(net,"name",net_wanted);
        cg_j_set(net,"endpoints",j_array());
        j_add(nets,0,net);
    }

    let cid=j_string(comp,"id");
    let pid=j_string(pin,"id");
    let cur=puppy_netlist_pin_net(elec,cid,pid);
    if cur==net {return 1;}
    if cur {
        if !allow_move {
            cg_fail(m_cat("Pin is already connected to net ",j_string(cur,"name")));return 0;
        }
        puppy_netlist_remove_ep_from_net(cur,cid,pid);
    }
    let ends=j_get(net,"endpoints");
    if !ends || j_kind(ends)!=3 {ends=j_array();cg_j_set(net,"endpoints",ends);}
    let ep=j_object();
    cg_j_text(ep,"component_id",cid);
    cg_j_text(ep,"pin_id",pid);
    j_add(ends,0,ep);
    return 1;
}

fn puppy_netlist_disconnect_pin(doc,comp_wanted,pin_wanted,net_wanted) {
    let elec=puppy_netlist_electrical(doc);
    let comp=puppy_netlist_find_component(elec,comp_wanted);
    if !comp {cg_fail(m_cat("Component not found: ",comp_wanted));return 0;}
    let pin=puppy_netlist_find_pin(comp,pin_wanted);
    if !pin {cg_fail(m_cat("Pin not found on ",j_string(comp,"reference")));return 0;}
    let cid=j_string(comp,"id");let pid=j_string(pin,"id");

    if net_wanted && m_len(net_wanted) {
        let net=puppy_netlist_find_net(elec,net_wanted);
        if !net {cg_fail(m_cat("Net not found: ",net_wanted));return 0;}
        if !puppy_netlist_remove_ep_from_net(net,cid,pid) {
            cg_fail("Pin is not connected to that net");return 0;
        }
        return 1;
    }
    let cur=puppy_netlist_pin_net(elec,cid,pid);
    if !cur {cg_fail("Pin is not connected to any net");return 0;}
    puppy_netlist_remove_ep_from_net(cur,cid,pid);
    return 1;
}

fn puppy_netlist_set_pin_nc(doc,comp_wanted,pin_wanted,nc_flag) {
    let elec=puppy_netlist_electrical(doc);
    let comp=puppy_netlist_find_component(elec,comp_wanted);
    if !comp {cg_fail(m_cat("Component not found: ",comp_wanted));return 0;}
    let pin=puppy_netlist_find_pin(comp,pin_wanted);
    if !pin {cg_fail(m_cat("Pin not found on ",j_string(comp,"reference")));return 0;}
    if nc_flag && puppy_netlist_pin_net(elec,j_string(comp,"id"),j_string(pin,"id")) {
        cg_fail("Disconnect pin before marking no_connect");return 0;
    }
    if nc_flag {j_add(pin,"no_connect",j_new(5,1));}
    else {puppy_j_remove(pin,"no_connect");}
    return 1;
}

fn puppy_netlist_add_net(doc,nid,name,class_wanted,endpoints_json,out_id_ptr) {
    if !name || !m_len(name) {cg_fail("Net requires a name");return 0;}
    let elec=puppy_netlist_ensure(doc);
    let nets=j_get(elec,"nets");
    let cls_id="";
    if class_wanted && m_len(class_wanted) {
        let cls=puppy_netlist_find_class(elec,class_wanted);
        if !cls {cg_fail(m_cat("Net class not found: ",class_wanted));return 0;}
        cls_id=j_string(cls,"id");
    }

    let target=0;
    if nid && m_len(nid) {
        let existing=pc_first(nets);
        while existing {
            if m_eq(j_string(existing,"id"),nid) {target=existing;}
            existing=load64(existing+24);
        }
    }
    let row=pc_first(nets);
    while row {
        if row!=target && m_eq(j_string(row,"name"),name) {
            cg_fail(m_cat("Duplicate net name: ",name));return 0;
        }
        row=load64(row+24);
    }

    if !target {
        let final_id=nid;
        if !final_id || !m_len(final_id) {final_id=puppy_netlist_next_id(nets,"net-");}
        target=j_object();
        cg_j_text(target,"id",final_id);
        cg_j_set(target,"endpoints",j_array());
        j_add(nets,0,target);
    }
    cg_j_text(target,"name",name);
    if m_len(cls_id) {cg_j_text(target,"class_id",cls_id);}
    else {puppy_j_remove(target,"class_id");}

    if endpoints_json && j_kind(endpoints_json)==3 {
        let ep=pc_first(endpoints_json);
        while ep {
            let cw="";let pw="";
            if j_kind(ep)==2 {
                let s=j_value(ep);let n=m_len(s);let dot=0;let found=0;
                while dot<n && !found {
                    if load8(s+dot)==46 {found=1;}else {dot=dot+1;}
                }
                if !found || !dot || dot+1>=n {
                    cg_fail(m_cat("Expected 'REF.PIN' endpoint shorthand: ",s));return 0;
                }
                cw=m_slice(s,dot);pw=s+dot+1;
            }else if j_kind(ep)==4 {
                cw=j_string(ep,"component_id");if !m_len(cw) {cw=j_string(ep,"component");}
                pw=j_string(ep,"pin_id");if !m_len(pw) {pw=j_string(ep,"pin");}
            }else {
                cg_fail("Net endpoint must be {component, pin} or 'REF.PIN'");return 0;
            }
            if !puppy_netlist_connect_pin(doc,j_string(target,"id"),cw,pw,1,0) {return 0;}
            ep=load64(ep+24);
        }
    }
    if out_id_ptr {store64(out_id_ptr,j_string(target,"id"));}
    return 1;
}

fn puppy_netlist_remove_net(doc,wanted) {
    let elec=puppy_netlist_electrical(doc);
    let net=puppy_netlist_find_net(elec,wanted);
    if !net {cg_fail("Net not found");return 0;}
    cg_j_set(elec,"nets",puppy_netlist_clone_without(j_get(elec,"nets"),net));
    return 1;
}

// --- Electrical Rules Check (ERC) ---
fn puppy_netlist_erc_push(issues,sev,code,msg,comp_id,pin_id,net_id) {
    let o=j_object();
    cg_j_text(o,"severity",sev);
    cg_j_text(o,"code",code);
    cg_j_text(o,"message",msg);
    if comp_id && m_len(comp_id) {cg_j_text(o,"componentId",comp_id);}
    if pin_id && m_len(pin_id) {cg_j_text(o,"pinId",pin_id);}
    if net_id && m_len(net_id) {cg_j_text(o,"netId",net_id);}
    j_add(issues,0,o);
    return 1;
}

fn puppy_netlist_check(project) {
    let out=j_object();
    let issues=j_array();
    let elec=puppy_netlist_electrical(project);
    let classes=puppy_netlist_arr(elec,"net_classes");
    let comps=puppy_netlist_arr(elec,"components");
    let nets=puppy_netlist_arr(elec,"nets");

    let errs=0;let warns=0;let pin_total=0;
    let seen_cid=j_object();let seen_ref=j_object();
    let comp_map=j_object();

    let comp=pc_first(comps);
    while comp {
        let cid=j_string(comp,"id");let cref=j_string(comp,"reference");
        if m_len(cid) && j_get(seen_cid,cid) {
            puppy_netlist_erc_push(issues,"error","duplicate_component_id",m_cat("Duplicate component ID: ",cid),cid,0,0);
            errs=errs+1;
        }
        if m_len(cid) {cg_j_int(seen_cid,cid,1);cg_j_int(comp_map,cid,comp);}
        if m_len(cref) && j_get(seen_ref,cref) {
            puppy_netlist_erc_push(issues,"error","duplicate_component_ref",m_cat("Duplicate component reference: ",cref),cid,0,0);
            errs=errs+1;
        }
        if m_len(cref) {cg_j_int(seen_ref,cref,1);}
        pin_total=pin_total+cg_j_count(j_get(comp,"pins"));
        comp=load64(comp+24);
    }

    let seen_nid=j_object();let seen_nname=j_object();
    let pin_seen=j_object();

    let net=pc_first(nets);
    while net {
        let nid=j_string(net,"id");let nname=j_string(net,"name");
        if m_len(nid) && j_get(seen_nid,nid) {
            puppy_netlist_erc_push(issues,"error","duplicate_net_id",m_cat("Duplicate net ID: ",nid),0,0,nid);
            errs=errs+1;
        }
        if m_len(nid) {cg_j_int(seen_nid,nid,1);}
        if m_len(nname) && j_get(seen_nname,nname) {
            puppy_netlist_erc_push(issues,"error","duplicate_net_name",m_cat("Duplicate net name: ",nname),0,0,nid);
            errs=errs+1;
        }
        if m_len(nname) {cg_j_int(seen_nname,nname,1);}

        let clsid=j_string(net,"class_id");
        if m_len(clsid) && !puppy_netlist_find_class(elec,clsid) {
            puppy_netlist_erc_push(issues,"error","missing_net_class",m_cat("Net ",m_cat(nname,m_cat(" references missing class ",clsid))),0,0,nid);
            errs=errs+1;
        }

        let ends=j_get(net,"endpoints");
        let ep_count=cg_j_count(ends);
        if ep_count==0 {
            puppy_netlist_erc_push(issues,"warning","empty_net",m_cat("Net has no connected pins: ",nname),0,0,nid);
            warns=warns+1;
        }else if ep_count==1 {
            puppy_netlist_erc_push(issues,"warning","single_pin_net",m_cat("Single-pin net: ",nname),0,0,nid);
            warns=warns+1;
        }

        let outputs=0;let pwr_outs=0;let pwr_ins=0;
        let ep=pc_first(ends);
        while ep {
            let ecid=j_string(ep,"component_id");let epid=j_string(ep,"pin_id");
            let cobj=j_integer(comp_map,ecid);
            let pobj=0;
            if cobj {pobj=puppy_netlist_find_pin(cobj,epid);}
            if !cobj || !pobj {
                puppy_netlist_erc_push(issues,"error","dangling_endpoint",m_cat("Net ",m_cat(nname,m_cat(" references missing pin ",m_cat(ecid,m_cat(".",epid))))),ecid,epid,nid);
                errs=errs+1;
            }else {
                let pkey=m_cat(ecid,m_cat(":",j_string(pobj,"id")));
                let prev=j_string(pin_seen,pkey);
                if m_len(prev) {
                    puppy_netlist_erc_push(issues,"error","multi_net_pin",m_cat("Pin ",m_cat(j_string(cobj,"reference"),m_cat(".",m_cat(j_string(pobj,"number"),m_cat(" assigned to multiple nets: ",m_cat(prev,m_cat(", ",nname))))))),ecid,j_string(pobj,"id"),nid);
                    errs=errs+1;
                }else {cg_j_text(pin_seen,pkey,nname);}
                if j_value(j_get(pobj,"no_connect")) {
                    puppy_netlist_erc_push(issues,"error","no_connect_connected",m_cat("no_connect pin ",m_cat(j_string(cobj,"reference"),m_cat(".",m_cat(j_string(pobj,"number"),m_cat(" connected to net ",nname))))),ecid,j_string(pobj,"id"),nid);
                    errs=errs+1;
                }
                let role=j_string(pobj,"role");
                if m_eq(role,"output") {outputs=outputs+1;}
                if m_eq(role,"power_out") {pwr_outs=pwr_outs+1;}
                if m_eq(role,"power_in") {pwr_ins=pwr_ins+1;}
            }
            ep=load64(ep+24);
        }
        if outputs>=2 || pwr_outs>=2 {
            puppy_netlist_erc_push(issues,"error","driver_conflict",m_cat("Multiple driving output pins on net ",nname),0,0,nid);
            errs=errs+1;
        }
        if pwr_ins>0 && pwr_outs==0 {
            puppy_netlist_erc_push(issues,"warning","undriven_power_net",m_cat("Power net ",m_cat(nname," has power_in pin(s) without a power_out source")),0,0,nid);
            warns=warns+1;
        }
        net=load64(net+24);
    }

    comp=pc_first(comps);
    while comp {
        let cid=j_string(comp,"id");let cref=j_string(comp,"reference");
        let pin=pc_first(j_get(comp,"pins"));
        while pin {
            let pid=j_string(pin,"id");
            let pkey=m_cat(cid,m_cat(":",pid));
            if !j_value(j_get(pin,"no_connect")) && !m_len(j_string(pin_seen,pkey)) {
                let msg=m_cat("Unconnected pin ",m_cat(cref,m_cat(".",j_string(pin,"number"))));
                if m_len(j_string(pin,"name")) {msg=m_cat(msg,m_cat(" (",m_cat(j_string(pin,"name"),")")));}
                puppy_netlist_erc_push(issues,"warning","unconnected_pin",msg,cid,pid,0);
                warns=warns+1;
            }
            pin=load64(pin+24);
        }
        comp=load64(comp+24);
    }

    let status="passed";
    if errs>0 {status="errors";}else if warns>0 {status="warnings";}
    cg_j_text(out,"status",status);
    cg_j_int(out,"componentCount",cg_j_count(comps));
    cg_j_int(out,"pinCount",pin_total);
    cg_j_int(out,"netCount",cg_j_count(nets));
    cg_j_int(out,"netClassCount",cg_j_count(classes));
    cg_j_int(out,"errorCount",errs);
    cg_j_int(out,"warningCount",warns);
    j_add(out,"issues",issues);
    return out;
}

// --- Exporters ---
fn puppy_netlist_sexp_atom(buf,text) {
    m_text(buf,"\"");
    let i=0;
    while load8(text+i) {
        let c=load8(text+i);
        if c==34 || c==92 {m_text(buf,"\\");m_append(buf,text+i,1);}
        else if c<32 || c==127 {m_text(buf," ");}
        else {m_append(buf,text+i,1);}
        i=i+1;
    }
    m_text(buf,"\"");
    return 1;
}

fn puppy_netlist_export_kicad(project) {
    let elec=puppy_netlist_electrical(project);
    let comps=puppy_netlist_arr(elec,"components");
    let nets=puppy_netlist_arr(elec,"nets");
    if !elec || (!pc_first(comps) && !pc_first(nets)) {
        cg_fail("Project has no electrical netlist to export");return 0;
    }
    let b=m_buffer();
    m_text(b,"(export (version \"E\")\n");
    m_text(b,"  (design\n    (source \"PuppyCAD\")\n    (tool \"PuppyCAD Native Netlist\"))\n");
    m_text(b,"  (components\n");
    let c=pc_first(comps);
    while c {
        m_text(b,"    (comp (ref ");puppy_netlist_sexp_atom(b,j_string(c,"reference"));m_text(b,")\n");
        let val=j_string(c,"value");if !m_len(val) {val=j_string(c,"reference");}
        m_text(b,"      (value ");puppy_netlist_sexp_atom(b,val);m_text(b,")");
        let fp=j_string(c,"footprint");
        if m_len(fp) {m_text(b,"\n      (footprint ");puppy_netlist_sexp_atom(b,fp);m_text(b,")");}
        m_text(b,")\n");
        c=load64(c+24);
    }
    m_text(b,"  )\n  (nets\n");
    let code=1;
    let net=pc_first(nets);
    while net {
        m_text(b,"    (net (code \"");m_text(b,m_int(code));m_text(b,"\") (name ");
        puppy_netlist_sexp_atom(b,j_string(net,"name"));m_text(b,")");
        let cls=puppy_netlist_find_class(elec,j_string(net,"class_id"));
        if cls {m_text(b," (class ");puppy_netlist_sexp_atom(b,j_string(cls,"name"));m_text(b,")");}
        let ep=pc_first(j_get(net,"endpoints"));
        while ep {
            let co=puppy_netlist_find_component(elec,j_string(ep,"component_id"));
            let po=puppy_netlist_find_pin(co,j_string(ep,"pin_id"));
            if co && po {
                m_text(b,"\n      (node (ref ");puppy_netlist_sexp_atom(b,j_string(co,"reference"));
                m_text(b,") (pin ");puppy_netlist_sexp_atom(b,j_string(po,"number"));m_text(b,")");
                let pn=j_string(po,"name");
                if m_len(pn) {m_text(b," (pinfunction ");puppy_netlist_sexp_atom(b,pn);m_text(b,")");}
                m_text(b," (pintype ");puppy_netlist_sexp_atom(b,puppy_netlist_kicad_pintype(j_string(po,"role")));
                m_text(b,"))");
            }
            ep=load64(ep+24);
        }
        m_text(b,")\n");
        code=code+1;net=load64(net+24);
    }
    m_text(b,"  ))\n");
    let ptr=m_data(b);let sz=load64(b+8);
    let file=m_take(16);store64(file,ptr);store64(file+8,sz);
    return file;
}

fn puppy_netlist_export_json(project) {
    let elec=puppy_netlist_electrical(project);
    if !elec {cg_fail("Project has no electrical netlist to export");return 0;}
    let out=j_object();
    cg_j_text(out,"format","puppycad.netlist");
    cg_j_int(out,"version",1);
    let nc=puppy_netlist_arr(elec,"net_classes");
    if nc {j_add(out,"net_classes",j_parse(j_encode(nc)));}else {j_add(out,"net_classes",j_array());}
    let cs=puppy_netlist_arr(elec,"components");
    if cs {j_add(out,"components",j_parse(j_encode(cs)));}else {j_add(out,"components",j_array());}
    let ns=puppy_netlist_arr(elec,"nets");
    if ns {j_add(out,"nets",j_parse(j_encode(ns)));}else {j_add(out,"nets",j_array());}
    j_add(out,"erc",puppy_netlist_check(project));
    let txt=m_cat(j_encode(out),"\n");
    let file=m_take(16);store64(file,txt);store64(file+8,m_len(txt));
    return file;
}

// --- Unified Circuit Inspector State, Helpers & Rendering ---
fn puppy_netlist_open_item(project,tab,wanted) {
    if !project {return 0;}
    return puppy_sch_open_unified(project,"",1,tab,wanted);
}

fn puppy_netlist_create_or_open(project) {
    if !puppy_netlist_available(project) {return 0;}
    if !cad_project_is_studio(project) && !puppy_netlist_electrical(project) {
        let updated=j_parse(j_encode(project));
        let elec=puppy_netlist_ensure(updated);
        cg_j_text(elec,"name","Electrical");
        puppy_push(updated);
        puppy_netlist_open_item(updated,0,"");
        puppy_design_reveal_electrical(updated);
        puppy_tree_dirty=1;puppy_toolbar_dirty=1;
        return puppy_title(updated,"Created Electrical circuit");
    }
    puppy_netlist_open_item(project,0,"");
    puppy_design_reveal_electrical(project);
    return puppy_title(project,"Circuit opened");
}

fn puppy_netlist_toggle(project) {
    if !puppy_netlist_available(project) {return 0;}
    if puppy_sch_open {
        puppy_sch_open=0;puppy_netlist_open=0;puppy_toolbar_dirty=1;
        return puppy_title(project,"Circuit closed");
    }
    return puppy_netlist_create_or_open(project);
}

fn puppy_netlist_list_width(pw) {
    if pw<620 {return pw/3;}
    if pw<860 {return 228;}
    return 276;
}

fn puppy_netlist_diag_split_y(ph) {
    let cy1=ph-26;
    let avail=cy1-41;
    let dh=(avail*58)/100;
    if dh<170 && avail>=300 {dh=170;}
    if avail-dh<125 && avail>=295 {dh=avail-125;}
    return 41+dh;
}

// Decide left (0) vs right (1) side for component pin in schematic IC blocks.
fn puppy_netlist_pin_side(pin,idx,total) {
    let role=j_string(pin,"role");
    if m_eq(role,"output") || m_eq(role,"power_out") || m_eq(role,"open_collector") {return 1;}
    if m_eq(role,"input") || m_eq(role,"power_in") {return 0;}
    return idx>=((total+1)/2);
}

fn puppy_netlist_select_item_wanted(elec,tab,wanted) {
    puppy_netlist_tab=tab;
    puppy_netlist_sel_idx=0;
    puppy_netlist_scroll=0;
    puppy_netlist_detail_scroll=0;
    if !elec || !wanted || !m_len(wanted) {return 0;}
    let arr=0;
    if tab==0 {arr=puppy_netlist_arr(elec,"nets");}
    else if tab==1 {arr=puppy_netlist_arr(elec,"components");}
    let row=pc_first(arr);let i=0;
    while row {
        if m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted)
            || m_eq(j_string(row,"reference"),wanted) {
            puppy_netlist_sel_idx=i;
            if i>=8 {puppy_netlist_scroll=i-4;}
            return 1;
        }
        i=i+1;row=load64(row+24);
    }
    return 0;
}

fn puppy_netlist_select_comp_id(elec,comp_id,ph) {
    if !elec || !comp_id || !m_len(comp_id) {return 0;}
    let comps=puppy_netlist_arr(elec,"components");
    let row=pc_first(comps);let i=0;
    while row {
        if m_eq(j_string(row,"id"),comp_id) {
            puppy_netlist_tab=1;
            puppy_netlist_sel_idx=i;
            puppy_netlist_detail_scroll=0;
            let cy1=ph-26;
            let visible=(cy1-69)/26;if visible<1 {visible=1;}
            if i<puppy_netlist_scroll {puppy_netlist_scroll=i;}
            else if i>=puppy_netlist_scroll+visible {puppy_netlist_scroll=i-visible+1;}
            return 1;
        }
        i=i+1;row=load64(row+24);
    }
    return 0;
}

fn puppy_netlist_selected_row(elec,erc) {
    let arr=0;
    if puppy_netlist_tab==0 {arr=puppy_netlist_arr(elec,"nets");}
    else if puppy_netlist_tab==1 {arr=puppy_netlist_arr(elec,"components");}
    else {arr=j_get(erc,"issues");}
    let total=cg_j_count(arr);
    if total<=0 {puppy_netlist_sel_idx=0;return 0;}
    if puppy_netlist_sel_idx>=total {puppy_netlist_sel_idx=total-1;}
    if puppy_netlist_sel_idx<0 {puppy_netlist_sel_idx=0;}
    let row=pc_first(arr);let k=0;
    while row && k<puppy_netlist_sel_idx {row=load64(row+24);k=k+1;}
    return row;
}

fn puppy_netlist_draw_insp_tab(rgb,pw,ph,x,w,label,active,hov,dot_r,dot_g,dot_b,has_dot) {
    let br=28;let bg=41;let bb=45;
    if active {
        puppy_ui_rect(rgb,pw,ph,x,41,w,27,118,196,166);
        puppy_ui_rect(rgb,pw,ph,x+1,42,w-2,25,40,70,64);
    }else {
        if hov {br=42;bg=60;bb=64;}
        puppy_ui_rect(rgb,pw,ph,x,41,w,27,br,bg,bb);
    }
    let tx=x+6;
    if has_dot {
        puppy_ui_rect(rgb,pw,ph,x+5,51,7,7,dot_r,dot_g,dot_b);
        tx=x+15;
    }
    let tone=180;if active {tone=242;}
    puppy_ui_tinted_text(rgb,pw,ph,tx,59,label,x+w-3,puppy_toolbar_font,tone);
    return 1;
}

fn puppy_netlist_draw_inspector(rgb,pw,ph,elec,erc,list_w,split_y,cy1,hov) {
    let nets=puppy_netlist_arr(elec,"nets");
    let comps=puppy_netlist_arr(elec,"components");
    let net_count=cg_j_count(nets);
    let comp_count=cg_j_count(comps);
    let err_count=j_integer(erc,"errorCount");
    let warn_count=j_integer(erc,"warningCount");
    let issues=j_get(erc,"issues");
    let issue_count=cg_j_count(issues);

    // 1. Left column (x = 0..list_w, y = 41..cy1)
    puppy_ui_rect(rgb,pw,ph,0,41,list_w,cy1-41,22,32,36);
    puppy_ui_rect(rgb,pw,ph,list_w,41,1,cy1-41,48,68,72);

    // Sub-tabs across left column (y = 41..68)
    let tw0=(list_w*32)/100;
    let tw1=(list_w*38)/100;
    let tw2=list_w-tw0-tw1;
    let nets_lbl=m_cat("Nets (",m_cat(m_int(net_count),")"));
    let comps_lbl=m_cat("Comps (",m_cat(m_int(comp_count),")"));
    let erc_lbl="ERC";let er=74;let eg=196;let eb=122;
    if err_count>0 {erc_lbl=m_cat("ERC (",m_cat(m_int(err_count),")"));er=224;eg=82;eb=82;}
    else if warn_count>0 {erc_lbl=m_cat("ERC (",m_cat(m_int(warn_count),")"));er=236;eg=170;eb=62;}
    puppy_netlist_draw_insp_tab(rgb,pw,ph,0,tw0,nets_lbl,puppy_netlist_tab==0,hov==40,0,0,0,0);
    puppy_netlist_draw_insp_tab(rgb,pw,ph,tw0,tw1,comps_lbl,puppy_netlist_tab==1,hov==41,0,0,0,0);
    puppy_netlist_draw_insp_tab(rgb,pw,ph,tw0+tw1,tw2,erc_lbl,puppy_netlist_tab==2,hov==42,er,eg,eb,1);
    puppy_ui_rect(rgb,pw,ph,0,68,list_w,1,46,66,70);

    let list_arr=nets;let list_total=net_count;
    if puppy_netlist_tab==1 {list_arr=comps;list_total=comp_count;}
    else if puppy_netlist_tab==2 {list_arr=issues;list_total=issue_count;}

    let visible_rows=(cy1-69)/26;if visible_rows<1 {visible_rows=1;}
    if puppy_netlist_sel_idx>=list_total {puppy_netlist_sel_idx=list_total-1;}
    if puppy_netlist_sel_idx<0 {puppy_netlist_sel_idx=0;}
    if puppy_netlist_scroll>list_total-visible_rows {puppy_netlist_scroll=list_total-visible_rows;}
    if puppy_netlist_scroll<0 {puppy_netlist_scroll=0;}

    let sel_row=0;
    let slot=0;
    while slot<visible_rows {
        let ry=69+slot*26;
        if ry+26<=cy1 {
            let idx=puppy_netlist_scroll+slot;
            let item=0;
            if list_arr && idx<list_total {
                item=pc_first(list_arr);let k=0;while item && k<idx {item=load64(item+24);k=k+1;}
            }
            if idx==puppy_netlist_sel_idx && item {
                sel_row=item;
                puppy_ui_rect(rgb,pw,ph,0,ry,list_w,26,42,74,68);
                puppy_ui_rect(rgb,pw,ph,0,ry,3,26,143,217,184);
            }else if hov==100+slot && item {
                puppy_ui_rect(rgb,pw,ph,0,ry,list_w,26,30,45,49);
            }else if slot%2==1 {
                puppy_ui_rect(rgb,pw,ph,0,ry,list_w,26,25,35,39);
            }
            puppy_ui_rect(rgb,pw,ph,0,ry+25,list_w,1,34,48,52);
            if item {
                let dr=118;let dg=196;let db=166;
                let main_lbl="";let badge="";
                if puppy_netlist_tab==0 {
                    main_lbl=j_string(item,"name");
                    badge=m_int(cg_j_count(j_get(item,"endpoints")));
                    if puppy_netlist_net_is_power(elec,item) {dr=236;dg=170;db=62;}
                }else if puppy_netlist_tab==1 {
                    main_lbl=j_string(item,"reference");
                    if m_len(j_string(item,"value")) {main_lbl=m_cat(main_lbl,m_cat(" · ",j_string(item,"value")));}
                    badge=m_cat(m_int(cg_j_count(j_get(item,"pins"))),"p");
                }else {
                    main_lbl=j_string(item,"message");
                    if m_eq(j_string(item,"severity"),"error") {dr=224;dg=82;db=82;badge="ERR";}
                    else {dr=236;dg=170;db=62;badge="WARN";}
                }
                puppy_ui_rect(rgb,pw,ph,10,ry+9,8,8,dr,dg,db);
                puppy_ui_clipped_text(rgb,pw,ph,24,ry+18,main_lbl,24,list_w-54,puppy_toolbar_font,226);
                puppy_ui_tinted_text(rgb,pw,ph,list_w-48,ry+18,badge,list_w-4,puppy_toolbar_font,156);
            }
        }
        slot=slot+1;
    }

    // 2. Bottom-right detail table (x = list_w+1..pw, y = split_y..cy1)
    let dx0=list_w+1;let dw=pw-dx0;
    puppy_ui_rect(rgb,pw,ph,dx0,split_y,dw,1,52,74,78);
    puppy_ui_rect(rgb,pw,ph,dx0,split_y+1,dw,26,25,36,40);
    puppy_ui_rect(rgb,pw,ph,dx0,split_y+27,dw,1,46,66,70);
    let body_y=split_y+28;
    if cy1>body_y {puppy_ui_rect(rgb,pw,ph,dx0,body_y,dw,cy1-body_y,22,32,36);}

    let ix0=dx0+14;let ix1=pw-14;
    let detail_rows=(cy1-body_y)/24;if detail_rows<1 {detail_rows=1;}

    if puppy_netlist_tab==0 {
        if !sel_row {
            puppy_ui_tinted_text(rgb,pw,ph,ix0,split_y+19,"No nets defined yet",ix1,puppy_toolbar_font,168);
            puppy_ui_tinted_text(rgb,pw,ph,ix0,body_y+22,"Use +Net / +R / +IC or Wire pins on the schematic canvas.",ix1,puppy_toolbar_font,162);
        }else {
            let nname=j_string(sel_row,"name");let nid=j_string(sel_row,"id");
            let cls=puppy_netlist_find_class(elec,j_string(sel_row,"class_id"));
            let cls_desc="Default class";
            if cls {
                let wnm=cg_number(j_get(cls,"minimum_width"));let cnm=cg_number(j_get(cls,"clearance"));
                if cg_error {cg_error=0;wnm=250000;cnm=200000;}
                cls_desc=m_cat(j_string(cls,"name"),m_cat(" · W ",m_cat(puppy_netlist_format_mm(wnm),m_cat(" mm · Clr ",m_cat(puppy_netlist_format_mm(cnm)," mm")))));
            }
            puppy_ui_clipped_text(rgb,pw,ph,ix0,split_y+19,m_cat("Net ",m_cat(nname,m_cat("  (",m_cat(nid,")")))),ix0,ix0+164,puppy_toolbar_font,234);
            puppy_ui_clipped_text(rgb,pw,ph,ix0+170,split_y+19,cls_desc,ix0+170,ix1,puppy_toolbar_font,175);

            let ends=j_get(sel_row,"endpoints");let ep_total=cg_j_count(ends);
            if puppy_netlist_detail_scroll>ep_total-detail_rows {puppy_netlist_detail_scroll=ep_total-detail_rows;}
            if puppy_netlist_detail_scroll<0 {puppy_netlist_detail_scroll=0;}
            if !ep_total {
                puppy_ui_tinted_text(rgb,pw,ph,ix0,body_y+22,"No pins connected to this net.",ix1,puppy_toolbar_font,162);
            }else {
                let di=0;let ep=pc_first(ends);let k=0;
                while ep && k<puppy_netlist_detail_scroll {ep=load64(ep+24);k=k+1;}
                while di<detail_rows && ep {
                    let dy=body_y+di*24;
                    if dy+24<=cy1 {
                        if di%2==1 {puppy_ui_rect(rgb,pw,ph,dx0,dy,dw,24,25,35,39);}
                        let co=puppy_netlist_find_component(elec,j_string(ep,"component_id"));
                        let po=puppy_netlist_find_pin(co,j_string(ep,"pin_id"));
                        let lhs=m_cat(j_string(ep,"component_id"),m_cat(".",j_string(ep,"pin_id")));
                        let pinfo="";let role="missing";let cdesc="";let dr=224;let dg=82;let db=82;
                        if co && po {
                            lhs=m_cat(j_string(co,"reference"),m_cat(".",j_string(po,"number")));
                            pinfo=j_string(po,"name");
                            role=j_string(po,"role");if !m_len(role) {role="passive";}
                            cdesc=j_string(co,"value");
                            if m_len(j_string(co,"footprint")) {cdesc=m_cat(cdesc,m_cat(" · ",j_string(co,"footprint")));}
                            dr=143;dg=217;db=184;
                            if puppy_netlist_net_is_power(elec,sel_row) {dr=240;dg=176;db=64;}
                        }
                        puppy_ui_rect(rgb,pw,ph,ix0,dy+8,7,7,dr,dg,db);
                        puppy_ui_clipped_text(rgb,pw,ph,ix0+14,dy+17,lhs,ix0+14,ix0+96,puppy_toolbar_font,230);
                        puppy_ui_clipped_text(rgb,pw,ph,ix0+102,dy+17,pinfo,ix0+102,ix0+186,puppy_toolbar_font,196);
                        puppy_ui_clipped_text(rgb,pw,ph,ix0+194,dy+17,cdesc,ix0+194,ix1-106,puppy_toolbar_font,158);
                        puppy_ui_clipped_text(rgb,pw,ph,ix1-100,dy+17,m_cat("[",m_cat(role,"]")),ix1-100,ix1,puppy_toolbar_font,164);
                    }
                    di=di+1;ep=load64(ep+24);
                }
            }
        }
    }else if puppy_netlist_tab==1 {
        if !sel_row {
            puppy_ui_tinted_text(rgb,pw,ph,ix0,split_y+19,"No electrical components defined yet",ix1,puppy_toolbar_font,168);
            puppy_ui_tinted_text(rgb,pw,ph,ix0,body_y+22,"Use +R / +C / +LED / +IC / +Hdr or MCP cad_apply.",ix1,puppy_toolbar_font,162);
        }else {
            let hdr=j_string(sel_row,"reference");
            if m_len(j_string(sel_row,"value")) {hdr=m_cat(hdr,m_cat(" · ",j_string(sel_row,"value")));}
            let sub="";
            if m_len(j_string(sel_row,"footprint")) {sub=j_string(sel_row,"footprint");}
            if m_len(j_string(sel_row,"part_id")) {
                if m_len(sub) {sub=m_cat(sub," · ");}
                sub=m_cat(sub,m_cat("3D:",j_string(sel_row,"part_id")));
            }
            puppy_ui_clipped_text(rgb,pw,ph,ix0,split_y+19,hdr,ix0,ix0+190,puppy_toolbar_font,234);
            puppy_ui_clipped_text(rgb,pw,ph,ix0+198,split_y+19,sub,ix0+198,ix1,puppy_toolbar_font,175);

            let pins=j_get(sel_row,"pins");let ptotal=cg_j_count(pins);
            if puppy_netlist_detail_scroll>ptotal-detail_rows {puppy_netlist_detail_scroll=ptotal-detail_rows;}
            if puppy_netlist_detail_scroll<0 {puppy_netlist_detail_scroll=0;}
            let di=0;let po=pc_first(pins);let k=0;
            while po && k<puppy_netlist_detail_scroll {po=load64(po+24);k=k+1;}
            let comp_id=j_string(sel_row,"id");
            while di<detail_rows && po {
                let dy=body_y+di*24;
                if dy+24<=cy1 {
                    if di%2==1 {puppy_ui_rect(rgb,pw,ph,dx0,dy,dw,24,25,35,39);}
                    let pnum=j_string(po,"number");let pname=j_string(po,"name");
                    let prole=j_string(po,"role");if !m_len(prole) {prole="passive";}
                    let net_lbl="Unconnected";let nr=236;let ng=170;let nb=62;let nt=210;
                    if j_value(j_get(po,"no_connect")) {
                        net_lbl="NC";nr=132;ng=152;nb=154;nt=152;
                    }else {
                        let pn=puppy_netlist_pin_net(elec,comp_id,j_string(po,"id"));
                        if pn {
                            net_lbl=j_string(pn,"name");nr=118;ng=220;nb=182;nt=226;
                            if puppy_netlist_net_is_power(elec,pn) {nr=240;ng=176;nb=64;}
                        }
                    }
                    puppy_ui_rect(rgb,pw,ph,ix0,dy+8,7,7,nr,ng,nb);
                    puppy_ui_clipped_text(rgb,pw,ph,ix0+14,dy+17,m_cat("Pin ",pnum),ix0+14,ix0+74,puppy_toolbar_font,230);
                    puppy_ui_clipped_text(rgb,pw,ph,ix0+82,dy+17,pname,ix0+82,ix0+186,puppy_toolbar_font,200);
                    puppy_ui_clipped_text(rgb,pw,ph,ix0+194,dy+17,prole,ix0+194,ix1-116,puppy_toolbar_font,158);
                    puppy_ui_clipped_text(rgb,pw,ph,ix1-108,dy+17,net_lbl,ix1-108,ix1,puppy_toolbar_font,nt);
                }
                di=di+1;po=load64(po+24);
            }
        }
    }else {
        let sum=m_cat("Comps: ",m_cat(m_int(comp_count),m_cat("   Pins: ",m_cat(m_int(j_integer(erc,"pinCount")),m_cat("   Nets: ",m_cat(m_int(net_count),m_cat("   Errors: ",m_cat(m_int(err_count),m_cat("   Warnings: ",m_int(warn_count))))))))));
        puppy_ui_clipped_text(rgb,pw,ph,ix0,split_y+19,sum,ix0,ix1,puppy_toolbar_font,212);
        if !sel_row {
            puppy_ui_rect(rgb,pw,ph,ix0,body_y+16,10,10,74,196,122);
            puppy_ui_tinted_text(rgb,pw,ph,ix0+18,body_y+25,"ERC passed — zero errors and zero warnings.",ix1,puppy_toolbar_font,220);
        }else {
            let sev=j_string(sel_row,"severity");
            let sr=236;let sg=170;let sb=62;
            if m_eq(sev,"error") {sr=224;sg=82;sb=82;}
            puppy_ui_rect(rgb,pw,ph,ix0,body_y+14,10,10,sr,sg,sb);
            puppy_ui_clipped_text(rgb,pw,ph,ix0+18,body_y+24,m_cat(sev,m_cat(" · ",j_string(sel_row,"code"))),ix0+18,ix1,puppy_toolbar_font,236);
            puppy_ui_clipped_text(rgb,pw,ph,ix0,body_y+50,j_string(sel_row,"message"),ix0,ix1,puppy_toolbar_font,218);
            let meta="";
            if m_len(j_string(sel_row,"componentId")) {meta=m_cat("Component: ",j_string(sel_row,"componentId"));}
            if m_len(j_string(sel_row,"pinId")) {meta=m_cat(meta,m_cat("   Pin: ",j_string(sel_row,"pinId")));}
            if m_len(j_string(sel_row,"netId")) {
                if m_len(meta) {meta=m_cat(meta,"   ");}
                meta=m_cat(meta,m_cat("Net: ",j_string(sel_row,"netId")));
            }
            if m_len(meta) && body_y+76<cy1 {puppy_ui_tinted_text(rgb,pw,ph,ix0,body_y+76,meta,ix1,puppy_toolbar_font,168);}
        }
    }
    return 1;
}
