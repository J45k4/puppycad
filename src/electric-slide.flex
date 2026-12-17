// A powered prismatic mate names installed hardware. Its normal coordinate
// is a signed distance along connector A's local Z, in millimetres.
fn puppy_slide_range(pair,value) {
    if j_kind(pair)!=3 || cg_j_count(pair)!=2 {return 0;}
    let lo=cg_number(pc_first(pair));let hi=cg_number(load64(pc_first(pair)+24));
    return !cg_error && lo<hi && lo<=value && value<=hi;
}

fn puppy_slide_accepts(mate,control_id,value) {
    let drive=j_get(mate,"electricDrive");
    if !m_eq(j_string(mate,"type"),"prismatic") || !drive || j_value(j_get(mate,"locked"))
        || j_value(j_get(mate,"suppressed")) {return cg_fail("Expected an unlocked electric slider");}
    if !m_len(control_id) || !m_eq(control_id,j_string(drive,"controlId")) {
        return cg_fail("Wrong control for electric slider");
    }
    if !puppy_slide_range(j_get(mate,"limits"),value) {return cg_fail("Outside slider stops");}
    if !puppy_slide_range(j_get(drive,"commandRangeMm"),value) {return cg_fail("Outside motor command range");}
    return 1;
}

fn puppy_slide_command(mate,control_id,value) {
    if !puppy_slide_accepts(mate,control_id,value) {return 0;}
    cg_j_set(j_get(mate,"electricDrive"),"positionMm",cg_json_number(value));
    return 1;
}

// A hardware link has to come from the installed part's own BOM allocation.
// Free-text notes, mounting screws and unrelated route targets do not qualify.
fn puppy_slide_link(items,from,to,number) {
    let use=pc_first(j_get(from,"bomUses"));
    while use {
        if m_eq(j_string(use,"method"),"part") && j_integer(use,"quantity")==1 {
            let item=pc_find(items,j_string(use,"itemId"));
            if j_integer(item,"quantity")>0 && m_len(j_string(from,"partId"))
                && m_eq(j_string(item,"part_id"),j_string(from,"partId"))
                && (!number || m_eq(j_string(item,"part_number"),number)) {
                let t=pc_first(j_get(use,"targets"));
                while t {
                    if j_kind(t)==2 && m_eq(j_value(t),j_string(to,"id")) {return 1;}
                    t=load64(t+24);
                }
            }
        }
        use=load64(use+24);
    }
    return 0;
}

// Verify the actual drive binding for interactive commands and acceptance
// checks. The first loom reaches both switch and motor. Each following hop
// must be evidenced by a link in at least one direction, up to the supply.
fn puppy_slide_hardware(project,data,mate,number) {
    let drive=j_get(mate,"electricDrive");let rows=j_get(data,"instances");
    let target=pc_find(rows,j_string(j_get(mate,"b"),"instanceId"));
    let motor=pc_find(rows,j_string(drive,"motorId"));
    let control=pc_find(rows,j_string(drive,"controlId"));
    if !motor || !control || !target || target==motor || target==control || motor==control
        || j_value(j_get(target,"fixed")) || j_value(j_get(target,"suppressed"))
        || j_value(j_get(motor,"suppressed")) || j_value(j_get(control,"suppressed")) {
        return cg_fail("Expected a moving target, an installed motor and a separate control");
    }
    let items=j_get(j_get(project,"bom"),"items");
    if !puppy_slide_link(items,motor,target,number) {return cg_fail("Motor BOM part must drive this target");}
    if !puppy_slide_link(items,control,motor,0) {return cg_fail("Control must be connected to this motor");}
    let path=j_get(drive,"powerPath");
    if !puppy_req_names(path) || cg_j_count(path)<2 {return cg_fail("Missing harness or power source");}
    let p=pc_first(path);let last=0;
    while p {
        let inst=pc_find(rows,j_value(p));
        if !inst || inst==target || inst==motor || inst==control || j_value(j_get(inst,"suppressed")) {
            return cg_fail(m_cat("Invalid power path instance ",j_value(p)));
        }
        if !last {
            if !puppy_slide_link(items,inst,motor,0) || !puppy_slide_link(items,inst,control,0) {
                return cg_fail("The harness must reach both motor and control");
            }
        }else if !puppy_slide_link(items,last,inst,0) && !puppy_slide_link(items,inst,last,0) {
            return cg_fail(m_cat("Disconnected power path at ",j_string(inst,"name")));
        }
        last=inst;p=load64(p+24);
    }
    return 1;
}
