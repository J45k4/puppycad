// Mechanical Connection Spec & Mechanical Rules Check (MRC) verifier + UI panel.
// Stores mechanical mount interfaces, connections, and rules at top-level `project.mechanical`.
// Performs logical (MRC-L), 3D mesh fastener/bore/pocket probing, and BVH triangle-mesh collision checks (MRC-P).

global puppy_mrc_open=0;
global puppy_mrc_filter=0; // 0=all, 1=errors, 2=connections, 3=collisions
global puppy_mrc_sel_idx=0;
global puppy_mrc_scroll=0;
global puppy_mrc_last_report=0;
global puppy_mrc_last_sweep=0;
global puppy_mrc_tex=0;
global puppy_mrc_tex_w=0;
global puppy_mrc_tex_h=0;
global puppy_mrc_dirty=1;
global puppy_mrc_draw_scroll=-1;
global puppy_mrc_draw_sel=-1;
global puppy_mrc_draw_flt=-1;
global puppy_mrc_draw_report=0;
global puppy_mrc_graph_mode=0; // 0=auto, 1=kinematic, 2=all
global puppy_mrc_graph_pan_x=0;
global puppy_mrc_graph_pan_y=0;
global puppy_mrc_graph_drag=0;
global puppy_mrc_graph_dx=0;
global puppy_mrc_graph_dy=0;
global puppy_mrc_graph_sel_kind=0; // 0=none, 1=node, 2=edge
global puppy_mrc_graph_sel_idx=0;
global puppy_mrc_overlay_on=0;
global puppy_mrc_overlay_collide=0;
global puppy_mrc_overlay_float=0;

fn puppy_mrc_reset_ui() {
    puppy_mrc_open=0;
    puppy_mrc_filter=0;
    puppy_mrc_sel_idx=0;
    puppy_mrc_scroll=0;
    if puppy_mrc_last_report {puppy_drop(puppy_mrc_last_report);puppy_mrc_last_report=0;}
    puppy_mrc_last_sweep=0;
    puppy_mrc_tex_w=0;
    puppy_mrc_tex_h=0;
    puppy_mrc_dirty=1;
    puppy_mrc_draw_scroll=-1;
    puppy_mrc_draw_sel=-1;
    puppy_mrc_draw_flt=-1;
    puppy_mrc_draw_report=0;
    puppy_mrc_graph_mode=0;
    puppy_mrc_graph_pan_x=0;
    puppy_mrc_graph_pan_y=0;
    puppy_mrc_graph_drag=0;
    puppy_mrc_graph_dx=0;
    puppy_mrc_graph_dy=0;
    puppy_mrc_graph_sel_kind=0;
    puppy_mrc_graph_sel_idx=0;
    return 0;
}

fn puppy_mrc_fmt_mm(nm) {
    let neg=0;let v=nm;
    if v<0 {neg=1;v=-v;}
    let ip=v/1000000;
    let rem=v-ip*1000000;
    let hd=(rem+5000)/10000;
    if hd>=100 {ip=ip+1;hd=hd-100;}
    let b=m_buffer();
    if neg {m_text(b,"-");}
    m_text(b,m_int(ip));
    m_text(b,".");
    if hd<10 {m_text(b,"0");}
    m_text(b,m_int(hd));
    m_text(b," mm");
    return m_data(b);
}

fn puppy_mrc_mechanical(project) {
    if !project || cad_project_is_studio(project) {return 0;}
    let mech=j_get(project,"mechanical");
    if mech && j_kind(mech)==4 {return mech;}
    return 0;
}

fn puppy_mrc_default_rules() {
    let r=j_object();
    j_add(r,"minClearanceMm",cg_json_number(200000));
    j_add(r,"seatingToleranceMm",cg_json_number(500000));
    j_add(r,"alignmentToleranceMm",cg_json_number(350000));
    j_add(r,"minWallMm",cg_json_number(800000));
    j_add(r,"checkSupport",j_new(5,1));
    j_add(r,"checkPhysicalContact",j_new(5,1));
    j_add(r,"maxContactGapMm",cg_json_number(2000000));
    j_add(r,"checkBom",j_new(5,1));
    j_add(r,"checkRevoluteJoints",j_new(5,0));
    j_add(r,"requirePhysicalConnections",j_new(5,0));
    j_add(r,"checkCables",j_new(5,0));
    j_add(r,"minCableBendRadiusMm",cg_json_number(6000000));
    return r;
}

fn puppy_mrc_ensure_mechanical(project) {
    if !project || cad_project_is_studio(project) {cg_fail("Mechanical spec requires a project document");return 0;}
    let mech=j_get(project,"mechanical");
    if !mech || j_kind(mech)!=4 {
        mech=j_object();
        j_add(mech,"rules",puppy_mrc_default_rules());
        j_add(mech,"interfaces",j_array());
        j_add(mech,"connections",j_array());
        j_add(mech,"jointTypes",j_array());
        cg_j_set(project,"mechanical",mech);
    }else {
        if !j_get(mech,"rules") || j_kind(j_get(mech,"rules"))!=4 {j_add(mech,"rules",puppy_mrc_default_rules());}
        if !j_get(mech,"interfaces") || j_kind(j_get(mech,"interfaces"))!=3 {j_add(mech,"interfaces",j_array());}
        if !j_get(mech,"connections") || j_kind(j_get(mech,"connections"))!=3 {j_add(mech,"connections",j_array());}
        if !j_get(mech,"jointTypes") || j_kind(j_get(mech,"jointTypes"))!=3 {j_add(mech,"jointTypes",j_array());}
    }
    return mech;
}

fn puppy_mrc_rules(project) {
    let mech=puppy_mrc_mechanical(project);
    if mech && j_get(mech,"rules") && j_kind(j_get(mech,"rules"))==4 {return j_get(mech,"rules");}
    return puppy_mrc_default_rules();
}

fn puppy_mrc_rule_nm(rules,key,def_nm) {
    if !rules {return def_nm;}
    let v=j_get(rules,key);
    if !v {return def_nm;}
    let n=cg_number(v);
    if cg_error || n<=0 {cg_error=0;return def_nm;}
    return n;
}

fn puppy_mrc_rule_bool(rules,key,def_val) {
    if !rules {return def_val;}
    let v=j_get(rules,key);
    if !v {return def_val;}
    return j_value(v)!=0;
}

fn puppy_mrc_next_id(arr,prefix) {
    let n=1;let cur=pc_first(arr);
    while cur {n=n+1;cur=load64(cur+24);}
    let cand=m_cat(prefix,m_int(n));
    while pc_find(arr,cand) {n=n+1;cand=m_cat(prefix,m_int(n));}
    return cand;
}

fn puppy_mrc_find_part(doc,wanted) {
    if !doc || !wanted || !m_len(wanted) {return 0;}
    let found=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),wanted);
    if found && m_eq(j_string(found,"type"),"part") {return found;}
    return 0;
}

fn puppy_mrc_find_asm(doc,wanted) {
    if !doc {return 0;}
    if wanted && m_len(wanted) {
        let found=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),wanted);
        if found && m_eq(j_string(found,"type"),"assembly") {return found;}
        return 0;
    }
    let active=cad_project_item(doc);
    if active && m_eq(j_string(active,"type"),"assembly") {return active;}
    let row=pc_first(j_get(doc,"items"));
    while row {
        if m_eq(j_string(row,"type"),"assembly") {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_mrc_find_iface(mech,part_id,wanted) {
    if !mech || !wanted || !m_len(wanted) {return 0;}
    let row=pc_first(j_get(mech,"interfaces"));
    while row {
        if m_eq(j_string(row,"id"),wanted) {return row;}
        if (!m_len(part_id) || m_eq(j_string(row,"partId"),part_id)) && m_eq(j_string(row,"name"),wanted) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_mrc_find_conn(mech,asm_id,wanted) {
    if !mech || !wanted || !m_len(wanted) {return 0;}
    let row=pc_first(j_get(mech,"connections"));
    while row {
        if m_eq(j_string(row,"id"),wanted) {return row;}
        if (!m_len(asm_id) || m_eq(j_string(row,"assemblyId"),asm_id)) && m_eq(j_string(row,"name"),wanted) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_mrc_find_joint_type(mech,wanted) {
    if !mech || !wanted || !m_len(wanted) {return 0;}
    let row=pc_first(j_get(mech,"jointTypes"));
    while row {
        if m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_mrc_clone_bom_hw(jhw) {
    let out=j_array();
    if !jhw || j_kind(jhw)!=3 {return out;}
    let row=pc_first(jhw);
    while row {
        if j_kind(row)==4 {
            let mat=j_string(row,"match");
            if m_len(mat) {
                let qty=j_integer(row,"qty");if qty<=0 {qty=1;}
                let o=j_object();
                cg_j_text(o,"match",mat);
                cg_j_int(o,"qty",qty);
                j_add(out,0,o);
            }
        }
        row=load64(row+24);
    }
    return out;
}

fn puppy_mrc_norm_dir(vx,vy,vz) {
    let sx=vx/1000;let sy=vy/1000;let sz=vz/1000;
    let d=cg_sqrt(sx*sx+sy*sy+sz*sz);
    if d<=0 {return 0;}
    return cg_v(sx*1000000/d,sy*1000000/d,sz*1000000/d);
}

fn puppy_mrc_cross_1e6(ax,ay,az,bx,by,bz) {
    let cx=(ay*bz-az*by)/1000000;
    let cy=(az*bx-ax*bz)/1000000;
    let cz=(ax*by-ay*bx)/1000000;
    return puppy_mrc_norm_dir(cx*1000,cy*1000,cz*1000);
}

fn puppy_mrc_remove_id(mech,key,drop_id) {
    let arr=j_get(mech,key);
    let next=j_array();
    if arr {
        let p=pc_first(arr);
        while p {
            let nxt=load64(p+24);
            if !m_eq(j_string(p,"id"),drop_id) {
                store64(p+24,0);
                j_add(next,0,p);
            }
            p=nxt;
        }
    }
    cg_j_set(mech,key,next);
    return j_get(mech,key);
}

fn puppy_mrc_ortho_uaxis(nx,ny,nz) {
    let rx=1000000;let ry=0;let rz=0;
    if cg_abs(nx)>900000 {rx=0;ry=1000000;rz=0;}
    let u=puppy_mrc_cross_1e6(rx,ry,rz,nx,ny,nz);
    if !u {u=cg_v(1000000,0,0);}
    return u;
}

fn puppy_mrc_dir_obj(v) {
    let o=j_object();
    j_add(o,"x",cg_json_number(load64(v)));
    j_add(o,"y",cg_json_number(load64(v+8)));
    j_add(o,"z",cg_json_number(load64(v+16)));
    return o;
}

fn puppy_mrc_parse_vec_any(val,defx,defy,defz) {
    if !val {return cg_v(defx,defy,defz);}
    if j_kind(val)==3 {return puppy_live_vec3(val);}
    if j_kind(val)==4 {
        let x=cg_number(j_get(val,"x"));let y=cg_number(j_get(val,"y"));let z=cg_number(j_get(val,"z"));
        if cg_error {return 0;}
        return cg_v(x,y,z);
    }
    cg_fail("Expected [x, y, z] vector");return 0;
}

fn puppy_mrc_set_rules(doc,op) {
    let mech=puppy_mrc_ensure_mechanical(doc);if !mech {return 0;}
    let rules=j_get(mech,"rules");
    let keys=cg_array();
    cg_push(keys,"minClearanceMm");cg_push(keys,"seatingToleranceMm");
    cg_push(keys,"alignmentToleranceMm");cg_push(keys,"minWallMm");
    let i=0;
    while i<cg_count(keys) {
        let k=cg_at(keys,i);let v=j_get(op,k);
        if v {
            let n=cg_number(v);
            if cg_error || n<0 {cg_fail(m_cat("Invalid rule value for ",k));return 0;}
            cg_j_set(rules,k,cg_json_number(n));
        }
        i=i+1;
    }
    if j_get(op,"checkSupport") {cg_j_set(rules,"checkSupport",j_new(5,j_value(j_get(op,"checkSupport"))!=0));}
    if j_get(op,"checkPhysicalContact") {cg_j_set(rules,"checkPhysicalContact",j_new(5,j_value(j_get(op,"checkPhysicalContact"))!=0));}
    if j_get(op,"maxContactGapMm") {
        let cg=cg_number(j_get(op,"maxContactGapMm"));
        if !cg_error && cg>=0 {cg_j_set(rules,"maxContactGapMm",cg_json_number(cg));} else {cg_error=0;}
    }
    if j_get(op,"checkBom") {cg_j_set(rules,"checkBom",j_new(5,j_value(j_get(op,"checkBom"))!=0));}
    if j_get(op,"checkRevoluteJoints") {cg_j_set(rules,"checkRevoluteJoints",j_new(5,j_value(j_get(op,"checkRevoluteJoints"))!=0));}
    if j_get(op,"requirePhysicalConnections") {cg_j_set(rules,"requirePhysicalConnections",j_new(5,j_value(j_get(op,"requirePhysicalConnections"))!=0));}
    if j_get(op,"checkCables") {cg_j_set(rules,"checkCables",j_new(5,j_value(j_get(op,"checkCables"))!=0));}
    if j_get(op,"minCableBendRadiusMm") {
        let br=cg_number(j_get(op,"minCableBendRadiusMm"));
        if !cg_error && br>=0 {cg_j_set(rules,"minCableBendRadiusMm",cg_json_number(br));} else {cg_error=0;}
    }
    return doc;
}

fn puppy_mrc_add_interface(doc,op) {
    let mech=puppy_mrc_ensure_mechanical(doc);if !mech {return 0;}
    let part=puppy_mrc_find_part(doc,j_string(op,"part"));
    if !part {cg_fail("Part not found for mount interface");return 0;}
    let part_id=j_string(part,"id");
    let name=j_string(op,"name");
    if !m_len(name) {cg_fail("Mount interface needs 'name'");return 0;}
    let kind=j_string(op,"kind");if !m_len(kind) {kind="bolt_pattern";}
    let role=j_string(op,"role");if !m_len(role) {role="clearance";}
    let thread=j_string(op,"thread");
    let orig=puppy_mrc_parse_vec_any(j_get(op,"origin"),0,0,0);if !orig {return 0;}
    let ax_raw=puppy_mrc_parse_vec_any(j_get(op,"axis"),0,0,1000000);if !ax_raw {return 0;}
    let ax=puppy_mrc_norm_dir(load64(ax_raw),load64(ax_raw+8),load64(ax_raw+16));
    if !ax {cg_fail("Mount interface axis must be non-zero");return 0;}
    let uax=0;
    if j_get(op,"uAxis") {
        let uraw=puppy_mrc_parse_vec_any(j_get(op,"uAxis"),1000000,0,0);if !uraw {return 0;}
        uax=puppy_mrc_norm_dir(load64(uraw),load64(uraw+8),load64(uraw+16));
    }
    if !uax {uax=puppy_mrc_ortho_uaxis(load64(ax),load64(ax+8),load64(ax+16));}

    let hdia=2400000;
    if m_eq(thread,"M2") {hdia=2200000;}
    else if m_eq(thread,"M2.5") {hdia=2700000;}
    else if m_eq(thread,"M3") {hdia=3200000;}
    else if m_eq(thread,"M4") {hdia=4300000;}
    if j_get(op,"holeDiameterMm") {
        hdia=cg_number(j_get(op,"holeDiameterMm"));
        if cg_error || hdia<=0 {cg_fail("holeDiameterMm must be positive");return 0;}
    }
    let thick=6000000;
    if j_get(op,"thicknessMm") {
        thick=cg_number(j_get(op,"thicknessMm"));
        if cg_error || thick<=0 {cg_fail("thicknessMm must be positive");return 0;}
    }

    let holes=j_array();
    let jholes=j_get(op,"holes");
    if jholes && j_kind(jholes)==3 {
        let h=pc_first(jholes);
        while h {
            let pt=puppy_live_pt2(h);if !pt {return 0;}
            let pair=j_array();
            j_add(pair,0,cg_json_number(load64(pt)));
            j_add(pair,0,cg_json_number(load64(pt+8)));
            j_add(holes,0,pair);
            h=load64(h+24);
        }
    }else if j_get(op,"grid") {
        let g=puppy_live_pt2(j_get(op,"grid"));if !g {return 0;}
        let hu=load64(g)/2;let hv=load64(g+8)/2;
        let su=-1;
        while su<=1 {
            let sv=-1;
            while sv<=1 {
                let pair=j_array();
                j_add(pair,0,cg_json_number(su*hu));
                j_add(pair,0,cg_json_number(sv*hv));
                j_add(holes,0,pair);
                sv=sv+2;
            }
            su=su+2;
        }
    }else if j_get(op,"boltCircle") && j_kind(j_get(op,"boltCircle"))==4 {
        let bc=j_get(op,"boltCircle");
        let dia=cg_number(j_get(bc,"diameter"));
        let cnt=j_integer(bc,"count");if cnt<=0 {cnt=4;}
        let sdeg=0;if j_get(bc,"startDeg") {sdeg=cg_number(j_get(bc,"startDeg"));}
        if cg_error || dia<=0 {cg_fail("boltCircle requires positive diameter");return 0;}
        let rad=dia/2;let k=0;
        while k<cnt {
            let ang_nm=sdeg+k*360000000/cnt;
            let rad_f=f64_mul(f64_div(f64_from_i64(ang_nm),f64_from_i64(180000000)),0x400921fb54442d18);
            let hu=f64_to_i64_round(f64_mul(f64_from_i64(rad),f64_cos(rad_f)));
            let hv=f64_to_i64_round(f64_mul(f64_from_i64(rad),f64_sin(rad_f)));
            let pair=j_array();
            j_add(pair,0,cg_json_number(hu));
            j_add(pair,0,cg_json_number(hv));
            j_add(holes,0,pair);
            k=k+1;
        }
    }

    let ifaces=j_get(mech,"interfaces");
    let existing=puppy_mrc_find_iface(mech,part_id,name);
    let iid="";
    if existing {
        iid=j_string(existing,"id");
        ifaces=puppy_mrc_remove_id(mech,"interfaces",iid);
    }else {
        iid=puppy_mrc_next_id(ifaces,"iface-");
    }
    let obj=j_object();
    cg_j_text(obj,"id",iid);
    cg_j_text(obj,"partId",part_id);
    cg_j_text(obj,"name",name);
    cg_j_text(obj,"kind",kind);
    cg_j_text(obj,"role",role);
    if m_len(thread) {cg_j_text(obj,"thread",thread);}
    j_add(obj,"holeDiameterMm",cg_json_number(hdia));
    j_add(obj,"thicknessMm",cg_json_number(thick));
    j_add(obj,"origin",puppy_mrc_dir_obj(orig));
    j_add(obj,"axis",puppy_mrc_dir_obj(ax));
    j_add(obj,"uAxis",puppy_mrc_dir_obj(uax));
    j_add(obj,"holes",holes);
    if j_get(op,"size") {
        let sv=puppy_mrc_parse_vec_any(j_get(op,"size"),10000000,10000000,20000000);
        if sv {
            let sarr=j_array();
            j_add(sarr,0,cg_json_number(load64(sv)));
            j_add(sarr,0,cg_json_number(load64(sv+8)));
            j_add(sarr,0,cg_json_number(load64(sv+16)));
            j_add(obj,"size",sarr);
        }
    }
    let ctype=j_string(op,"connectorType");
    if m_len(ctype) {cg_j_text(obj,"connectorType",ctype);}
    if j_get(op,"required") {j_add(obj,"required",j_new(5,j_value(j_get(op,"required"))!=0));}
    else if m_eq(kind,"cable_port") {j_add(obj,"required",j_new(5,1));}
    j_add(ifaces,0,obj);
    return doc;
}

fn puppy_mrc_remove_interface(doc,op) {
    let mech=puppy_mrc_mechanical(doc);if !mech {cg_fail("No mechanical spec");return 0;}
    let part_id="";
    if m_len(j_string(op,"part")) {
        let p=puppy_mrc_find_part(doc,j_string(op,"part"));
        if p {part_id=j_string(p,"id");}
    }
    let wanted=j_string(op,"interface");if !m_len(wanted) {wanted=j_string(op,"name");}
    let row=puppy_mrc_find_iface(mech,part_id,wanted);
    if !row {cg_fail("Mount interface not found");return 0;}
    puppy_mrc_remove_id(mech,"interfaces",j_string(row,"id"));
    return doc;
}

fn puppy_mrc_copy_joint_fields(dst,src) {
    let skeys=cg_array();
    cg_push(skeys,"radial");cg_push(skeys,"retention");cg_push(skeys,"retentionNote");
    cg_push(skeys,"shear");cg_push(skeys,"drive");cg_push(skeys,"bearingMpn");
    cg_push(skeys,"bushingMpn");cg_push(skeys,"fastener");
    let i=0;
    while i<cg_count(skeys) {
        let k=cg_at(skeys,i);
        let sv=j_string(src,k);
        if m_len(sv) {cg_j_text(dst,k,sv);}
        i=i+1;
    }
    let nkeys=cg_array();
    cg_push(nkeys,"boreDiaMm");cg_push(nkeys,"shaftDiaMm");cg_push(nkeys,"minWallMm");
    cg_push(nkeys,"minClearanceMm");cg_push(nkeys,"maxGapMm");cg_push(nkeys,"minHubRatio");
    i=0;
    while i<cg_count(nkeys) {
        let k=cg_at(nkeys,i);
        if j_get(src,k) {
            let nv=cg_number(j_get(src,k));
            if !cg_error && nv>=0 {cg_j_set(dst,k,cg_json_number(nv));}
            cg_error=0;
        }
        i=i+1;
    }
    if j_get(src,"bearingCount") {
        let bc=j_integer(src,"bearingCount");
        if bc>0 {cg_j_int(dst,"bearingCount",bc);}
    }
    if j_get(src,"allowZeroGap") {cg_j_set(dst,"allowZeroGap",j_new(5,j_value(j_get(src,"allowZeroGap"))!=0));}
    if j_get(src,"flanged") {cg_j_set(dst,"flanged",j_new(5,j_value(j_get(src,"flanged"))!=0));}
    let jhw=j_get(src,"bomHardware");
    if jhw && j_kind(jhw)==3 {
        cg_j_set(dst,"bomHardware",puppy_mrc_clone_bom_hw(jhw));
    }
    return 1;
}

fn puppy_mrc_add_joint_type(doc,op) {
    let mech=puppy_mrc_ensure_mechanical(doc);if !mech {return 0;}
    let name=j_string(op,"name");
    if !m_len(name) {cg_fail("Joint type needs 'name'");return 0;}
    let jtypes=j_get(mech,"jointTypes");
    let existing=puppy_mrc_find_joint_type(mech,name);
    let jid="";
    if existing {
        jid=j_string(existing,"id");
        jtypes=puppy_mrc_remove_id(mech,"jointTypes",jid);
    }else {
        jid=puppy_mrc_next_id(jtypes,"jtype-");
    }
    let obj=j_object();
    cg_j_text(obj,"id",jid);
    cg_j_text(obj,"name",name);
    puppy_mrc_copy_joint_fields(obj,op);
    j_add(jtypes,0,obj);
    return doc;
}

fn puppy_mrc_remove_joint_type(doc,op) {
    let mech=puppy_mrc_mechanical(doc);if !mech {cg_fail("No mechanical spec");return 0;}
    let wanted=j_string(op,"jointType");
    if !m_len(wanted) {wanted=j_string(op,"name");}
    if !m_len(wanted) {wanted=j_string(op,"id");}
    let row=puppy_mrc_find_joint_type(mech,wanted);
    if !row {cg_fail("Joint type not found");return 0;}
    puppy_mrc_remove_id(mech,"jointTypes",j_string(row,"id"));
    return doc;
}

fn puppy_mrc_add_connection(doc,op) {
    let mech=puppy_mrc_ensure_mechanical(doc);if !mech {return 0;}
    let asm=puppy_mrc_find_asm(doc,j_string(op,"assembly"));
    if !asm {cg_fail("Assembly not found for mechanical connection");return 0;}
    let asm_id=j_string(asm,"id");
    let name=j_string(op,"name");if !m_len(name) {cg_fail("Mechanical connection needs 'name'");return 0;}
    let kind=j_string(op,"kind");if !m_len(kind) {kind="bolted";}
    let ja=j_get(op,"a");let jb=j_get(op,"b");
    if !ja || j_kind(ja)!=4 || !jb || j_kind(jb)!=4 {cg_fail("Connection needs 'a' and 'b' objects");return 0;}
    let ia=puppy_live_find_instance(asm,j_string(ja,"instance"));
    let ib=puppy_live_find_instance(asm,j_string(jb,"instance"));
    if !ia || !ib {cg_fail("Connection instance not found in assembly");return 0;}
    let if_a_name=j_string(ja,"interface");
    let if_b_name=j_string(jb,"interface");
    if !m_len(if_a_name) || !m_len(if_b_name) {cg_fail("Connection endpoints need 'interface'");return 0;}
    let if_a=puppy_mrc_find_iface(mech,j_string(ia,"partId"),if_a_name);
    let if_b=puppy_mrc_find_iface(mech,j_string(ib,"partId"),if_b_name);
    if !if_a || !if_b {cg_fail("Referenced mount interface not found on part");return 0;}

    let mate_id="";
    let want_mate=j_string(op,"mate");
    if !m_len(want_mate) {want_mate=j_string(op,"mateId");}
    if m_len(want_mate) {
        let rm=puppy_live_find_mate(asm,want_mate);
        if !rm {cg_fail("Mate not found for mechanical connection");return 0;}
        mate_id=j_string(rm,"id");
    }

    let conns=j_get(mech,"connections");
    let existing=puppy_mrc_find_conn(mech,asm_id,name);
    let cid="";
    if existing {
        cid=j_string(existing,"id");
        conns=puppy_mrc_remove_id(mech,"connections",cid);
    }else {
        cid=puppy_mrc_next_id(conns,"conn-");
    }
    let obj=j_object();
    cg_j_text(obj,"id",cid);
    cg_j_text(obj,"assemblyId",asm_id);
    cg_j_text(obj,"name",name);
    cg_j_text(obj,"kind",kind);
    if m_len(mate_id) {cg_j_text(obj,"mateId",mate_id);}
    let piv=j_string(op,"pivot");
    if !m_len(piv) {piv=j_string(op,"jointType");}
    if m_len(piv) {cg_j_text(obj,"pivot",piv);}
    let ea=j_object();cg_j_text(ea,"instanceId",j_string(ia,"id"));cg_j_text(ea,"interface",j_string(if_a,"name"));
    let eb=j_object();cg_j_text(eb,"instanceId",j_string(ib,"id"));cg_j_text(eb,"interface",j_string(if_b,"name"));
    j_add(obj,"a",ea);j_add(obj,"b",eb);
    puppy_mrc_copy_joint_fields(obj,op);
    if j_get(op,"lengthMm") {
        let pl=cg_number(j_get(op,"lengthMm"));
        if !cg_error && pl>0 {j_add(obj,"lengthMm",cg_json_number(pl));} else {cg_error=0;}
    }
    if j_get(op,"maxLengthMm") {
        let ml=cg_number(j_get(op,"maxLengthMm"));
        if !cg_error && ml>0 {j_add(obj,"maxLengthMm",cg_json_number(ml));} else {cg_error=0;}
    }
    if j_get(op,"minSlackMm") {
        let ms=cg_number(j_get(op,"minSlackMm"));
        if !cg_error && ms>=0 {j_add(obj,"minSlackMm",cg_json_number(ms));} else {cg_error=0;}
    }
    if j_get(op,"endpointToleranceMm") {
        let et=cg_number(j_get(op,"endpointToleranceMm"));
        if !cg_error && et>0 {j_add(obj,"endpointToleranceMm",cg_json_number(et));} else {cg_error=0;}
    }
    if j_get(op,"diameterMm") {
        let dm=cg_number(j_get(op,"diameterMm"));
        if !cg_error && dm>0 {j_add(obj,"diameterMm",cg_json_number(dm));} else {cg_error=0;}
    }
    if j_get(op,"bendMm") {
        let bm=cg_number(j_get(op,"bendMm"));
        if !cg_error && bm>0 {j_add(obj,"bendMm",cg_json_number(bm));} else {cg_error=0;}
    }
    if j_get(op,"minBendRadiusMm") {
        let mb=cg_number(j_get(op,"minBendRadiusMm"));
        if !cg_error && mb>=0 {j_add(obj,"minBendRadiusMm",cg_json_number(mb));} else {cg_error=0;}
    }
    let jguides=j_get(op,"guides");
    if jguides && j_kind(jguides)==3 {
        let garr=j_array();
        let g=pc_first(jguides);
        while g {
            let wgi=j_string(g,"instanceId");if !m_len(wgi) {wgi=j_string(g,"instance");}
            let gpt=puppy_mrc_parse_vec_any(j_get(g,"point"),0,0,0);
            if m_len(wgi) && gpt {
                let gi=puppy_live_find_instance(asm,wgi);
                let gobj=j_object();
                if gi {cg_j_text(gobj,"instanceId",j_string(gi,"id"));}
                else {cg_j_text(gobj,"instanceId",wgi);}
                let parr=j_array();
                j_add(parr,0,cg_json_number(load64(gpt)));
                j_add(parr,0,cg_json_number(load64(gpt+8)));
                j_add(parr,0,cg_json_number(load64(gpt+16)));
                j_add(gobj,"point",parr);
                if j_get(g,"fixed") && j_value(j_get(g,"fixed")) {j_add(gobj,"fixed",j_new(5,1));}
                j_add(garr,0,gobj);
            }
            g=load64(g+24);
        }
        j_add(obj,"guides",garr);
    }
    let ccol=j_string(op,"color");if m_len(ccol) {cg_j_text(obj,"color",ccol);}
    let ctype=j_string(op,"connectorType");if m_len(ctype) {cg_j_text(obj,"connectorType",ctype);}
    if j_get(op,"conductorCount") {cg_j_int(obj,"conductorCount",j_integer(op,"conductorCount"));}
    if j_get(op,"flex") {j_add(obj,"flex",j_new(5,j_value(j_get(op,"flex"))!=0));}
    if j_get(op,"ribbon") {j_add(obj,"ribbon",j_new(5,j_value(j_get(op,"ribbon"))!=0));}
    let w_cab=j_string(op,"cableInstanceId");if !m_len(w_cab) {w_cab=j_string(op,"cableInstance");}
    if m_len(w_cab) {
        let ci=puppy_live_find_instance(asm,w_cab);
        if ci {cg_j_text(obj,"cableInstanceId",j_string(ci,"id"));}
        else {cg_j_text(obj,"cableInstanceId",w_cab);}
    }
    let w_pa=j_string(op,"plugInstanceAId");if !m_len(w_pa) {w_pa=j_string(op,"plugInstanceA");}
    if m_len(w_pa) {
        let pi=puppy_live_find_instance(asm,w_pa);
        if pi {cg_j_text(obj,"plugInstanceAId",j_string(pi,"id"));}
        else {cg_j_text(obj,"plugInstanceAId",w_pa);}
    }
    let w_pb=j_string(op,"plugInstanceBId");if !m_len(w_pb) {w_pb=j_string(op,"plugInstanceB");}
    if m_len(w_pb) {
        let pi=puppy_live_find_instance(asm,w_pb);
        if pi {cg_j_text(obj,"plugInstanceBId",j_string(pi,"id"));}
        else {cg_j_text(obj,"plugInstanceBId",w_pb);}
    }
    if j_get(op,"allowContact") {j_add(obj,"allowContact",j_new(5,j_value(j_get(op,"allowContact"))!=0));}
    if j_get(op,"allowOverlap") {j_add(obj,"allowOverlap",j_new(5,j_value(j_get(op,"allowOverlap"))!=0));}
    j_add(conns,0,obj);
    return doc;
}

fn puppy_mrc_remove_connection(doc,op) {
    let mech=puppy_mrc_mechanical(doc);if !mech {cg_fail("No mechanical spec");return 0;}
    let asm_id="";
    let asm=puppy_mrc_find_asm(doc,j_string(op,"assembly"));
    if asm {asm_id=j_string(asm,"id");}
    let wanted=j_string(op,"connection");if !m_len(wanted) {wanted=j_string(op,"name");}
    let row=puppy_mrc_find_conn(mech,asm_id,wanted);
    if !row {cg_fail("Mechanical connection not found");return 0;}
    puppy_mrc_remove_id(mech,"connections",j_string(row,"id"));
    return doc;
}

// --- BVH Body Builder for Exact Mesh Interference & Point-in-Solid Probing ---
fn puppy_mrc_build_bodies(doc,mesh) {
    if !mesh || j_get(mesh,"error") {return 0;}
    let jverts=j_get(mesh,"vertices");
    let vcount=cg_j_count(jverts);
    if vcount<=0 {return 0;}
    let vbuf=alloc(vcount*24);
    if vbuf<=0 {return 0;}
    let vi=0;let vp=pc_first(jverts);
    while vp && vi<vcount {
        let c0=pc_first(vp);let c1=load64(c0+24);let c2=load64(c1+24);
        store64(vbuf+vi*24,cg_number(c0));
        store64(vbuf+vi*24+8,cg_number(c1));
        store64(vbuf+vi*24+16,cg_number(c2));
        vi=vi+1;vp=load64(vp+24);
    }

    let item=cad_project_item(doc);
    let instances=0;
    if item && m_eq(j_string(item,"type"),"assembly") {instances=j_get(j_get(item,"data"),"instances");}

    let bodies=cg_array();
    let part=pc_first(j_get(mesh,"parts"));
    while part {
        let id=j_string(part,"id");
        let nm=j_string(part,"name");if !m_len(nm) {nm=id;}
        let col_on=1;
        if instances {
            let inst=pc_find(instances,id);
            if inst && !puppy_instance_collision_enabled(inst) {col_on=0;}
        }
        let jtris=j_get(part,"triangles");
        let tcount=cg_j_count(jtris)/3;
        if tcount>0 {
            let tbytes=tcount*144;let tbuf=alloc(tbytes);
            let bbytes=tcount*2*64;let bbuf=alloc(bbytes);
            if tbuf>0 && bbuf>0 {
                let ti=0;let tp=pc_first(jtris);
                let minx=0;let miny=0;let minz=0;let maxx=0;let maxy=0;let maxz=0;let any=0;
                while ti<tcount && tp {
                    let i0=j_value(tp);tp=load64(tp+24);
                    let i1=j_value(tp);tp=load64(tp+24);
                    let i2=j_value(tp);tp=load64(tp+24);
                    let dst=tbuf+ti*144;
                    let p0=vbuf+i0*24;let p1=vbuf+i1*24;let p2=vbuf+i2*24;
                    puppy_col_store_tri(dst,load64(p0),load64(p0+8),load64(p0+16),
                        load64(p1),load64(p1+8),load64(p1+16),
                        load64(p2),load64(p2+8),load64(p2+16));
                    if !any {
                        minx=load64(dst+72);miny=load64(dst+80);minz=load64(dst+88);
                        maxx=load64(dst+96);maxy=load64(dst+104);maxz=load64(dst+112);any=1;
                    }else {
                        if load64(dst+72)<minx {minx=load64(dst+72);}
                        if load64(dst+80)<miny {miny=load64(dst+80);}
                        if load64(dst+88)<minz {minz=load64(dst+88);}
                        if load64(dst+96)>maxx {maxx=load64(dst+96);}
                        if load64(dst+104)>maxy {maxy=load64(dst+104);}
                        if load64(dst+112)>maxz {maxz=load64(dst+112);}
                    }
                    ti=ti+1;
                }
                let next_node=m_take(8);store64(next_node,0);
                let root=puppy_col_bvh_build(tbuf,0,ti,bbuf,next_node,0);
                let rec=m_take(112);
                store64(rec,id);store64(rec+8,nm);
                store64(rec+16,tbuf);store64(rec+24,tbytes);
                store64(rec+32,bbuf);store64(rec+40,bbytes);
                store64(rec+48,root);store64(rec+56,col_on);
                store64(rec+64,minx);store64(rec+72,miny);store64(rec+80,minz);
                store64(rec+88,maxx);store64(rec+96,maxy);store64(rec+104,maxz);
                cg_push(bodies,rec);
            }else {
                if tbuf>0 {syscall(11,tbuf,tbytes,0,0,0,0);}
                if bbuf>0 {syscall(11,bbuf,bbytes,0,0,0,0);}
            }
        }
        part=load64(part+24);
    }
    syscall(11,vbuf,vcount*24,0,0,0,0);
    return bodies;
}

fn puppy_mrc_free_bodies(bodies) {
    if !bodies {return 0;}
    let i=0;let n=cg_count(bodies);
    while i<n {
        let rec=cg_at(bodies,i);
        let tb=load64(rec+16);let tsz=load64(rec+24);
        let bb=load64(rec+32);let bsz=load64(rec+40);
        if tb>0 {syscall(11,tb,tsz,0,0,0,0);}
        if bb>0 {syscall(11,bb,bsz,0,0,0,0);}
        i=i+1;
    }
    return 1;
}

fn puppy_mrc_find_body(bodies,id) {
    if !bodies {return 0;}
    let i=0;let n=cg_count(bodies);
    while i<n {
        let rec=cg_at(bodies,i);
        if m_eq(load64(rec),id) {return rec;}
        i=i+1;
    }
    return 0;
}

fn puppy_mrc_point_in_body(body,px,py,pz) {
    if !body {return 0;}
    if px<load64(body+64) || px>load64(body+88)
        || py<load64(body+72) || py>load64(body+96)
        || pz<load64(body+80) || pz>load64(body+104) {
        return 0;
    }
    return puppy_col_point_inside(px,py,pz,load64(body+16),load64(body+32),load64(body+48),0,0,0);
}

fn puppy_mrc_world_pt(pose,lx,ly,lz) {
    if !pose {return cg_v(lx,ly,lz);}
    let wx=(load64(pose)*lx+load64(pose+8)*ly+load64(pose+16)*lz)/1000000+load64(pose+72);
    let wy=(load64(pose+24)*lx+load64(pose+32)*ly+load64(pose+40)*lz)/1000000+load64(pose+80);
    let wz=(load64(pose+48)*lx+load64(pose+56)*ly+load64(pose+64)*lz)/1000000+load64(pose+88);
    return cg_v(wx,wy,wz);
}

fn puppy_mrc_world_dir(pose,dx,dy,dz) {
    if !pose {return cg_v(dx,dy,dz);}
    let wx=(load64(pose)*dx+load64(pose+8)*dy+load64(pose+16)*dz)/1000000;
    let wy=(load64(pose+24)*dx+load64(pose+32)*dy+load64(pose+40)*dz)/1000000;
    let wz=(load64(pose+48)*dx+load64(pose+56)*dy+load64(pose+64)*dz)/1000000;
    return cg_v(wx,wy,wz);
}

fn puppy_mrc_pose_for(poses,inst_id) {
    if !poses {return 0;}
    let row=ca_find(poses,inst_id);
    if !row {return 0;}
    return load64(row+24);
}

fn puppy_mrc_add_issue(issues,sev,code,msg,conn_name,inst_a,inst_b) {
    let o=j_object();
    cg_j_text(o,"severity",sev);
    cg_j_text(o,"code",code);
    cg_j_text(o,"message",msg);
    if m_len(conn_name) {cg_j_text(o,"connection",conn_name);}
    if m_len(inst_a) {cg_j_text(o,"instanceA",inst_a);}
    if m_len(inst_b) {cg_j_text(o,"instanceB",inst_b);}
    j_add(issues,0,o);
    return o;
}

fn puppy_mrc_pair_allow_overlap(mech,asm_id,id_a,id_b) {
    if !mech {return 0;}
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if !m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id) {
            if j_value(j_get(c,"allowOverlap")) {
                let ia=j_string(j_get(c,"a"),"instanceId");
                let ib=j_string(j_get(c,"b"),"instanceId");
                if (m_eq(ia,id_a) && m_eq(ib,id_b)) || (m_eq(ia,id_b) && m_eq(ib,id_a)) {return 1;}
            }
        }
        c=load64(c+24);
    }
    return 0;
}

fn puppy_mrc_dist_nm(p1,p2) {
    let dx=f64_div(f64_from_i64(load64(p2)-load64(p1)),f64_from_i64(1000000));
    let dy=f64_div(f64_from_i64(load64(p2+8)-load64(p1+8)),f64_from_i64(1000000));
    let dz=f64_div(f64_from_i64(load64(p2+16)-load64(p1+16)),f64_from_i64(1000000));
    let d_mm=f64_sqrt(f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz))));
    return f64_to_i64_round(f64_mul(d_mm,f64_from_i64(1000000)));
}

fn puppy_mrc_pt_near_aabb(pt,body,tol_nm) {
    let px=load64(pt);let py=load64(pt+8);let pz=load64(pt+16);
    if px<load64(body+64)-tol_nm || px>load64(body+88)+tol_nm {return 0;}
    if py<load64(body+72)-tol_nm || py>load64(body+96)+tol_nm {return 0;}
    if pz<load64(body+80)-tol_nm || pz>load64(body+104)+tol_nm {return 0;}
    return 1;
}

fn puppy_mrc_cable_exempts_body(mech,asm_id,inst_id,iface_name,body_id) {
    if !mech || !m_len(body_id) {return 0;}
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
            let ea=j_get(c,"a");let eb=j_get(c,"b");
            let match_a=m_eq(j_string(ea,"instanceId"),inst_id) && m_eq(j_string(ea,"interface"),iface_name);
            let match_b=m_eq(j_string(eb,"instanceId"),inst_id) && m_eq(j_string(eb,"interface"),iface_name);
            if match_a || match_b {
                if m_eq(body_id,j_string(c,"cableInstanceId")) {return 1;}
                if m_eq(body_id,j_string(c,"plugInstanceAId")) {return 1;}
                if m_eq(body_id,j_string(c,"plugInstanceBId")) {return 1;}
            }
        }
        c=load64(c+24);
    }
    return 0;
}

fn puppy_mrc_check_flex_cable_bvh(c,pts_f64,npts,rad_mm_nm,bodies,label,issues,col_rows) {
    if !bodies || npts<3 {return 0;}
    let cname=j_string(c,"name");
    let cid=j_string(c,"cableInstanceId");
    let pida=j_string(c,"plugInstanceAId");
    let pidb=j_string(c,"plugInstanceBId");

    // Compute cumulative arc length (mm) to trim 2.5mm at each plug exit
    let arc=m_take(npts*8);
    store64(arc,f64_from_i64(0));
    let s=1;
    while s<npts {
        let prev=load64(arc+(s-1)*8);
        let d=puppy_cables_dist_f3(pts_f64+(s-1)*24,pts_f64+s*24);
        store64(arc+s*8,f64_add(prev,d));
        s=s+1;
    }
    let total_arc=load64(arc+(npts-1)*8);
    let trim=f64_div(f64_from_i64(25),f64_from_i64(10)); // 2.5 mm
    let max_t=f64_sub(total_arc,trim);

    let act=m_take(npts*8);
    let nseg=0;
    s=0;
    while s<npts-1 {
        let a0=load64(arc+s*8);let a1=load64(arc+(s+1)*8);
        if f64_to_i64_round(f64_mul(a0,f64_from_i64(100)))>=f64_to_i64_round(f64_mul(trim,f64_from_i64(100)))
            && f64_to_i64_round(f64_mul(a1,f64_from_i64(100)))<=f64_to_i64_round(f64_mul(max_t,f64_from_i64(100))) {
            store64(act+nseg*8,s);
            nseg=nseg+1;
        }
        s=s+1;
    }
    if nseg<=0 {return 0;}

    let sides=6;
    let tcount=nseg*sides*2;
    let tbytes=tcount*144;
    let bbytes=tcount*2*64;
    let tbuf=alloc(tbytes);
    let bbuf=alloc(bbytes);
    if tbuf<=0 || bbuf<=0 {
        if tbuf>0 {syscall(11,tbuf,tbytes,0,0,0,0);}
        if bbuf>0 {syscall(11,bbuf,bbytes,0,0,0,0);}
        return 0;
    }

    let frad=f64_div(f64_from_i64(rad_mm_nm),f64_from_i64(1000000));
    let mil=f64_from_i64(1000000);
    let two_pi=0x401921fb54442d18;
    let fsides=f64_from_i64(sides);
    let dvec=m_take(24);let uvec=m_take(24);let vvec=m_take(24);let up=m_take(24);
    let r0=m_take(sides*24);let r1=m_take(sides*24);
    let ti=0;
    let minx=1000000000000;let miny=1000000000000;let minz=1000000000000;
    let maxx=-1000000000000;let maxy=-1000000000000;let maxz=-1000000000000;

    let si=0;
    while si<nseg {
        let idx=load64(act+si*8);
        let p0=pts_f64+idx*24;let p1=pts_f64+(idx+1)*24;
        let k=0;
        while k<3 {store64(dvec+k*8,f64_sub(load64(p1+k*8),load64(p0+k*8)));k=k+1;}
        if puppy_cables_norm_f3(dvec) {
            let dz_abs=f64_to_i64_round(f64_mul(load64(dvec+16),f64_from_i64(1000)));
            if dz_abs<0 {dz_abs=-dz_abs;}
            if dz_abs>900 {
                store64(up,f64_from_i64(1));store64(up+8,f64_from_i64(0));store64(up+16,f64_from_i64(0));
            }else {
                store64(up,f64_from_i64(0));store64(up+8,f64_from_i64(0));store64(up+16,f64_from_i64(1));
            }
            puppy_cables_cross_f3(uvec,up,dvec);puppy_cables_norm_f3(uvec);
            puppy_cables_cross_f3(vvec,dvec,uvec);puppy_cables_norm_f3(vvec);

            k=0;
            while k<sides {
                let ang=f64_div(f64_mul(two_pi,f64_from_i64(k)),fsides);
                let ca=f64_cos(ang);let sa=f64_sin(ang);
                let ox=f64_mul(f64_add(f64_mul(load64(uvec),ca),f64_mul(load64(vvec),sa)),frad);
                let oy=f64_mul(f64_add(f64_mul(load64(uvec+8),ca),f64_mul(load64(vvec+8),sa)),frad);
                let oz=f64_mul(f64_add(f64_mul(load64(uvec+16),ca),f64_mul(load64(vvec+16),sa)),frad);
                let x0=f64_to_i64_round(f64_mul(f64_add(load64(p0),ox),mil));
                let y0=f64_to_i64_round(f64_mul(f64_add(load64(p0+8),oy),mil));
                let z0=f64_to_i64_round(f64_mul(f64_add(load64(p0+16),oz),mil));
                let x1=f64_to_i64_round(f64_mul(f64_add(load64(p1),ox),mil));
                let y1=f64_to_i64_round(f64_mul(f64_add(load64(p1+8),oy),mil));
                let z1=f64_to_i64_round(f64_mul(f64_add(load64(p1+16),oz),mil));
                store64(r0+k*24,x0);store64(r0+k*24+8,y0);store64(r0+k*24+16,z0);
                store64(r1+k*24,x1);store64(r1+k*24+8,y1);store64(r1+k*24+16,z1);
                if x0<minx {minx=x0;}if x0>maxx {maxx=x0;}
                if y0<miny {miny=y0;}if y0>maxy {maxy=y0;}
                if z0<minz {minz=z0;}if z0>maxz {maxz=z0;}
                if x1<minx {minx=x1;}if x1>maxx {maxx=x1;}
                if y1<miny {miny=y1;}if y1>maxy {maxy=y1;}
                if z1<minz {minz=z1;}if z1>maxz {maxz=z1;}
                k=k+1;
            }
            k=0;
            while k<sides {
                let k2=k+1;if k2>=sides {k2=0;}
                let a0=r0+k*24;let a1=r0+k2*24;let b0=r1+k*24;let b1=r1+k2*24;
                puppy_col_store_tri(tbuf+ti*144,
                    load64(a0),load64(a0+8),load64(a0+16),
                    load64(b0),load64(b0+8),load64(b0+16),
                    load64(b1),load64(b1+8),load64(b1+16));
                ti=ti+1;
                puppy_col_store_tri(tbuf+ti*144,
                    load64(a0),load64(a0+8),load64(a0+16),
                    load64(b1),load64(b1+8),load64(b1+16),
                    load64(a1),load64(a1+8),load64(a1+16));
                ti=ti+1;
                k=k+1;
            }
        }
        si=si+1;
    }

    let hits=0;
    if ti>0 {
        let next_node=m_take(8);store64(next_node,0);
        let root=puppy_col_bvh_build(tbuf,0,ti,bbuf,next_node,0);
        let bi=0;let bn=cg_count(bodies);
        while bi<bn {
            let bb=cg_at(bodies,bi);
            let bid=load64(bb);
            if load64(bb+56) && !(m_len(cid) && m_eq(bid,cid))
                && !(m_len(pida) && m_eq(bid,pida)) && !(m_len(pidb) && m_eq(bid,pidb)) {
                if puppy_col_mesh_pair_overlap(tbuf,bbuf,root,minx,miny,minz,maxx,maxy,maxz,
                    load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),50000) {
                    let bnm=load64(bb+8);if !m_len(bnm) {bnm=bid;}
                    let msg="";
                    if m_len(label) {msg=m_cat(cname,m_cat(" (",m_cat(label,m_cat("): flex cable intersects ",bnm))));}
                    else {msg=m_cat(cname,m_cat(": flex cable intersects ",bnm));}
                    puppy_mrc_add_issue(issues,"error","cable_collision",msg,cname,cname,bnm);
                    if col_rows {
                        let cr=j_object();
                        let plbl="static";if m_len(label) {plbl=label;}
                        cg_j_text(cr,"pose",plbl);cg_j_text(cr,"instanceA",cname);cg_j_text(cr,"instanceB",bnm);
                        j_add(col_rows,0,cr);
                    }
                    hits=hits+1;
                }
            }
            bi=bi+1;
        }
    }
    syscall(11,bbuf,bbytes,0,0,0,0);
    syscall(11,tbuf,tbytes,0,0,0,0);
    return hits;
}

fn puppy_mrc_check_cable_conn(data,mech,c,ia,ib,if_a,if_b,pa,pb,poses,bodies,issues,col_rows,cname,na,nb,warn_ptr,col_hits_ptr,min_bend_rule_nm,out_dist_ptr,out_arc_ptr,out_bend_ptr,out_taut_ptr) {
    let errs=0;
    let cta=j_string(if_a,"connectorType");
    let ctb=j_string(if_b,"connectorType");
    if m_len(cta) && m_len(ctb) && !m_eq(cta,ctb) {
        puppy_mrc_add_issue(issues,"error","cable_connector_mismatch",
            m_cat(cname,m_cat(": connector type mismatch (",m_cat(cta,m_cat(" vs ",m_cat(ctb,")"))))),
            cname,na,nb);
        errs=errs+1;
    }
    let oa=puppy_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
    let ob=puppy_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
    let dist_nm=puppy_mrc_dist_nm(oa,ob);
    if out_dist_ptr {store64(out_dist_ptr,dist_nm);}

    let cid=j_string(c,"cableInstanceId");
    let is_flex=j_value(j_get(c,"flex"))!=0 || !m_len(cid);
    let check_len_nm=dist_nm;
    let arc_nm=0;
    let taut_nm=dist_nm;

    if is_flex {
        let pts=m_take(96*24);let tans=m_take(96*24);let stats=m_take(32);
        let instances=j_get(data,"instances");
        let npts=puppy_cable_eval_curve(c,ia,ib,if_a,if_b,pa,pb,instances,0,0,poses,min_bend_rule_nm,pts,tans,stats);
        arc_nm=load64(stats);let min_r_nm=load64(stats+8);taut_nm=load64(stats+16);
        if out_arc_ptr {store64(out_arc_ptr,arc_nm);}
        if out_bend_ptr {store64(out_bend_ptr,min_r_nm);}
        if out_taut_ptr {store64(out_taut_ptr,taut_nm);}
        if arc_nm>check_len_nm {check_len_nm=arc_nm;}

        let eff_bend=min_bend_rule_nm;
        if j_get(c,"minBendRadiusMm") {
            let cb_r=cg_number(j_get(c,"minBendRadiusMm"));
            if !cg_error && cb_r>=0 {eff_bend=cb_r;}
            cg_error=0;
        }
        if eff_bend>0 && min_r_nm<eff_bend {
            puppy_mrc_add_issue(issues,"error","cable_bend_radius",
                m_cat(cname,m_cat(": minimum bend radius ",m_cat(puppy_mrc_fmt_mm(min_r_nm),m_cat(" is below limit ",puppy_mrc_fmt_mm(eff_bend))))),
                cname,na,nb);
            errs=errs+1;
        }
        if bodies && npts>=3 {
            let rad_nm=1600000;
            if !j_value(j_get(c,"ribbon")) && j_get(c,"diameterMm") {
                let d_nm=cg_number(j_get(c,"diameterMm"));
                if !cg_error && d_nm>0 {rad_nm=d_nm/2;}
                cg_error=0;
            }
            let chits=puppy_mrc_check_flex_cable_bvh(c,pts,npts,rad_nm,bodies,"",issues,col_rows);
            if chits>0 {
                errs=errs+chits;
                if col_hits_ptr {store64(col_hits_ptr,load64(col_hits_ptr)+chits);}
            }
        }
    }else if out_taut_ptr {
        store64(out_taut_ptr,taut_nm);
    }

    let phys_len=0;
    if j_get(c,"lengthMm") {phys_len=cg_number(j_get(c,"lengthMm"));if cg_error || phys_len<=0 {cg_error=0;phys_len=0;}}
    let max_len=0;
    if j_get(c,"maxLengthMm") {max_len=cg_number(j_get(c,"maxLengthMm"));if cg_error || max_len<=0 {cg_error=0;max_len=0;}}
    let slack=0;
    if j_get(c,"minSlackMm") {slack=cg_number(j_get(c,"minSlackMm"));if cg_error || slack<0 {cg_error=0;slack=0;}}

    if phys_len>0 {
        if taut_nm>phys_len+100000 {
            puppy_mrc_add_issue(issues,"error","cable_overstretched",
                m_cat(cname,m_cat(": minimum taut length ",m_cat(puppy_mrc_fmt_mm(taut_nm),m_cat(" exceeds lengthMm ",m_cat(puppy_mrc_fmt_mm(phys_len),m_cat(" between ",m_cat(na,m_cat(" and ",nb)))))))),
                cname,na,nb);
            errs=errs+1;
        }else if max_len>0 && check_len_nm>max_len+100000 {
            puppy_mrc_add_issue(issues,"error","cable_overstretched",
                m_cat(cname,m_cat(": routed length ",m_cat(puppy_mrc_fmt_mm(check_len_nm),m_cat(" exceeds maxLengthMm ",m_cat(puppy_mrc_fmt_mm(max_len),m_cat(" between ",m_cat(na,m_cat(" and ",nb)))))))),
                cname,na,nb);
            errs=errs+1;
        }else if slack>0 && taut_nm+slack>phys_len {
            puppy_mrc_add_issue(issues,"warning","cable_insufficient_slack",
                m_cat(cname,m_cat(": available slack ",m_cat(puppy_mrc_fmt_mm(phys_len-taut_nm),m_cat(" below minSlackMm ",puppy_mrc_fmt_mm(slack))))),
                cname,na,nb);
            store64(warn_ptr,load64(warn_ptr)+1);
        }
    }else if max_len>0 {
        if check_len_nm>max_len+100000 {
            puppy_mrc_add_issue(issues,"error","cable_overstretched",
                m_cat(cname,m_cat(": routed length ",m_cat(puppy_mrc_fmt_mm(check_len_nm),m_cat(" exceeds maxLengthMm ",m_cat(puppy_mrc_fmt_mm(max_len),m_cat(" between ",m_cat(na,m_cat(" and ",nb)))))))),
                cname,na,nb);
            errs=errs+1;
        }else if slack>0 && check_len_nm+slack>max_len {
            puppy_mrc_add_issue(issues,"warning","cable_insufficient_slack",
                m_cat(cname,m_cat(": slack ",m_cat(puppy_mrc_fmt_mm(max_len-check_len_nm),m_cat(" below minSlackMm ",puppy_mrc_fmt_mm(slack))))),
                cname,na,nb);
            store64(warn_ptr,load64(warn_ptr)+1);
        }
    }
    if m_len(cid) {
        let cinst=pc_find(j_get(data,"instances"),cid);
        if !cinst {
            puppy_mrc_add_issue(issues,"error","missing_cable_body",
                m_cat(cname,m_cat(": cableInstanceId not found: ",cid)),cname,na,nb);
            errs=errs+1;
        }else if bodies {
            let cb=puppy_mrc_find_body(bodies,cid);
            if cb {
                let etol=10000000;
                if j_get(c,"endpointToleranceMm") {
                    let et=cg_number(j_get(c,"endpointToleranceMm"));
                    if !cg_error && et>0 {etol=et;}
                    cg_error=0;
                }
                if !puppy_mrc_pt_near_aabb(oa,cb,etol) || !puppy_mrc_pt_near_aabb(ob,cb,etol) {
                    puppy_mrc_add_issue(issues,"error","cable_endpoint_detached",
                        m_cat(cname,m_cat(": cable body ",m_cat(j_string(cinst,"name")," does not reach both connected ports"))),
                        cname,na,nb);
                    errs=errs+1;
                }
            }
        }
    }
    return errs;
}

fn puppy_mrc_check_cable_ports(data,mech,asm_id,issues) {
    if !mech {return 0;}
    let errs=0;
    let inst=pc_first(j_get(data,"instances"));
    while inst {
        let iid=j_string(inst,"id");
        let pid=j_string(inst,"partId");
        let iname=j_string(inst,"name");if !m_len(iname) {iname=iid;}
        let kf=pc_first(j_get(mech,"interfaces"));
        while kf {
            if m_eq(j_string(kf,"partId"),pid) && m_eq(j_string(kf,"kind"),"cable_port") {
                let is_req=1;
                if j_get(kf,"required") && !j_value(j_get(kf,"required")) {is_req=0;}
                if is_req {
                    let pname=j_string(kf,"name");
                    let found=0;
                    let c=pc_first(j_get(mech,"connections"));
                    while c && !found {
                        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
                            let ea=j_get(c,"a");let eb=j_get(c,"b");
                            if (m_eq(j_string(ea,"instanceId"),iid) && m_eq(j_string(ea,"interface"),pname))
                                || (m_eq(j_string(eb,"instanceId"),iid) && m_eq(j_string(eb,"interface"),pname)) {
                                found=1;
                            }
                        }
                        c=load64(c+24);
                    }
                    if !found {
                        puppy_mrc_add_issue(issues,"error","unconnected_cable_port",
                            m_cat(iname,m_cat(" cable port '",m_cat(pname,"' requires a cable connection"))),
                            pname,iname,"");
                        errs=errs+1;
                    }
                }
            }
            kf=load64(kf+24);
        }
        inst=load64(inst+24);
    }
    return errs;
}

fn puppy_mrc_sweep_cable_reach(sdata,mech,asm_id,label,issues,poses) {
    if !sdata || !mech {return 0;}
    let instances=j_get(sdata,"instances");
    let errs=0;
    let c=pc_first(j_get(mech,"connections"));
    while c {
        let cid_c=j_string(c,"cableInstanceId");
        let is_flex=j_value(j_get(c,"flex"))!=0 || !m_len(cid_c);
        let max_len=0;
        if j_get(c,"lengthMm") {max_len=cg_number(j_get(c,"lengthMm"));if cg_error || max_len<=0 {cg_error=0;max_len=0;}}
        if max_len<=0 && j_get(c,"maxLengthMm") {max_len=cg_number(j_get(c,"maxLengthMm"));if cg_error || max_len<=0 {cg_error=0;max_len=0;}}
        if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") && !is_flex && max_len>0 {
            let ea=j_get(c,"a");let eb=j_get(c,"b");
            let ia=pc_find(instances,j_string(ea,"instanceId"));
            let ib=pc_find(instances,j_string(eb,"instanceId"));
            if ia && ib {
                let if_a=puppy_mrc_find_iface(mech,j_string(ia,"partId"),j_string(ea,"interface"));
                let if_b=puppy_mrc_find_iface(mech,j_string(ib,"partId"),j_string(eb,"interface"));
                if if_a && if_b {
                    let pa=puppy_mrc_pose_for(poses,j_string(ia,"id"));
                    let pb=puppy_mrc_pose_for(poses,j_string(ib,"id"));
                    let oa=puppy_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
                    let ob=puppy_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
                    let dist_nm=puppy_mrc_dist_nm(oa,ob);
                    if dist_nm>max_len+100000 {
                        let cname=j_string(c,"name");
                        let na=j_string(ia,"name");if !m_len(na) {na=j_string(ia,"id");}
                        let nb=j_string(ib,"name");if !m_len(nb) {nb=j_string(ib,"id");}
                        puppy_mrc_add_issue(issues,"error","cable_overstretched",
                            m_cat(cname,m_cat(" (",m_cat(label,m_cat("): port distance ",m_cat(puppy_mrc_fmt_mm(dist_nm),m_cat(" exceeds length limit ",puppy_mrc_fmt_mm(max_len))))))),
                            cname,na,nb);
                        errs=errs+1;
                    }
                }
            }
        }
        c=load64(c+24);
    }
    return errs;
}

fn puppy_mrc_probe_host_holes(body,if_obj,pose,holes_world,min_wall,issues,cname,iname,is_bore) {
    let hdia=cg_number(j_get(if_obj,"holeDiameterMm"));if cg_error || hdia<=0 {cg_error=0;hdia=2400000;}
    let thick=cg_number(j_get(if_obj,"thicknessMm"));if cg_error || thick<=0 {cg_error=0;thick=6000000;}
    let ax=puppy_mrc_world_dir(pose,
        cg_number(j_get(j_get(if_obj,"axis"),"x")),
        cg_number(j_get(j_get(if_obj,"axis"),"y")),
        cg_number(j_get(j_get(if_obj,"axis"),"z")));
    let uax=puppy_mrc_world_dir(pose,
        cg_number(j_get(j_get(if_obj,"uAxis"),"x")),
        cg_number(j_get(j_get(if_obj,"uAxis"),"y")),
        cg_number(j_get(j_get(if_obj,"uAxis"),"z")));
    let vax=puppy_mrc_cross_1e6(load64(ax),load64(ax+8),load64(ax+16),load64(uax),load64(uax+8),load64(uax+16));
    if !vax {vax=cg_v(0,1000000,0);}
    let r_wall=hdia/2+min_wall;
    let err=0;
    let i=0;let n=cg_count(holes_world);
    while i<n {
        let hp=cg_at(holes_world,i);
        let hx=load64(hp);let hy=load64(hp+8);let hz=load64(hp+16);
        // Probe along -axis into host thickness (at 0.25*t, 0.5*t, 0.75*t)
        let d_list=cg_array();
        cg_push(d_list,thick/4);cg_push(d_list,thick/2);cg_push(d_list,thick*3/4);
        let blocked=0;let di=0;
        while di<3 {
            let d=cg_at(d_list,di);
            let px=hx-load64(ax)*d/1000000;
            let py=hy-load64(ax+8)*d/1000000;
            let pz=hz-load64(ax+16)*d/1000000;
            if puppy_mrc_point_in_body(body,px,py,pz) {blocked=1;}
            di=di+1;
        }
        if blocked {
            let code="missing_clearance_hole";if is_bore {code="missing_bore";}
            puppy_mrc_add_issue(issues,"error",code,
                m_cat(cname,m_cat(": solid material blocks hole #",m_cat(m_int(i+1),m_cat(" on ",iname)))),
                cname,iname,"");
            err=err+1;
        }else {
            // Check 4 wall points at mid-thickness around the hole perimeter
            let d=thick/2;
            let mx=hx-load64(ax)*d/1000000;
            let my=hy-load64(ax+8)*d/1000000;
            let mz=hz-load64(ax+16)*d/1000000;
            let solid_cnt=0;
            let s=-1;
            while s<=1 {
                let wx=mx+load64(uax)*(s*r_wall)/1000000;
                let wy=my+load64(uax+8)*(s*r_wall)/1000000;
                let wz=mz+load64(uax+16)*(s*r_wall)/1000000;
                if puppy_mrc_point_in_body(body,wx,wy,wz) {solid_cnt=solid_cnt+1;}
                wx=mx+load64(vax)*(s*r_wall)/1000000;
                wy=my+load64(vax+8)*(s*r_wall)/1000000;
                wz=mz+load64(vax+16)*(s*r_wall)/1000000;
                if puppy_mrc_point_in_body(body,wx,wy,wz) {solid_cnt=solid_cnt+1;}
                s=s+2;
            }
            if solid_cnt<3 {
                puppy_mrc_add_issue(issues,"error","insufficient_wall",
                    m_cat(cname,m_cat(": hole #",m_cat(m_int(i+1),m_cat(" on ",m_cat(iname," lacks surrounding solid wall (floating in cutout or near edge)"))))),
                    cname,iname,"");
                err=err+1;
            }
        }
        i=i+1;
    }
    return err;
}

fn puppy_mrc_probe_target_material(body,if_obj,pose,holes_world,issues,cname,iname) {
    let ax=puppy_mrc_world_dir(pose,
        cg_number(j_get(j_get(if_obj,"axis"),"x")),
        cg_number(j_get(j_get(if_obj,"axis"),"y")),
        cg_number(j_get(j_get(if_obj,"axis"),"z")));
    let err=0;let i=0;let n=cg_count(holes_world);
    while i<n {
        let hp=cg_at(holes_world,i);
        let hx=load64(hp);let hy=load64(hp+8);let hz=load64(hp+16);
        // Probe into target along -axis at +1.5 mm and +2.5 mm depth
        let p1x=hx-load64(ax)*1500000/1000000;let p1y=hy-load64(ax+8)*1500000/1000000;let p1z=hz-load64(ax+16)*1500000/1000000;
        let p2x=hx-load64(ax)*2500000/1000000;let p2y=hy-load64(ax+8)*2500000/1000000;let p2z=hz-load64(ax+16)*2500000/1000000;
        if !puppy_mrc_point_in_body(body,p1x,p1y,p1z) && !puppy_mrc_point_in_body(body,p2x,p2y,p2z) {
            puppy_mrc_add_issue(issues,"error","target_missing_material",
                m_cat(cname,m_cat(": fastener #",m_cat(m_int(i+1),m_cat(" has no solid engagement material in ",iname)))),
                cname,iname,"");
            err=err+1;
        }
        i=i+1;
    }
    return err;
}

fn puppy_mrc_world_holes(if_obj,pose) {
    let orig_o=j_get(if_obj,"origin");
    let ox=cg_number(j_get(orig_o,"x"));let oy=cg_number(j_get(orig_o,"y"));let oz=cg_number(j_get(orig_o,"z"));
    let ax_o=j_get(if_obj,"axis");
    let ax=cg_number(j_get(ax_o,"x"));let ay=cg_number(j_get(ax_o,"y"));let az=cg_number(j_get(ax_o,"z"));
    let u_o=j_get(if_obj,"uAxis");
    let ux=cg_number(j_get(u_o,"x"));let uy=cg_number(j_get(u_o,"y"));let uz=cg_number(j_get(u_o,"z"));
    let v_loc=puppy_mrc_cross_1e6(ax,ay,az,ux,uy,uz);
    if !v_loc {v_loc=cg_v(0,1000000,0);}
    let vx=load64(v_loc);let vy=load64(v_loc+8);let vz=load64(v_loc+16);

    let out=cg_array();
    let h=pc_first(j_get(if_obj,"holes"));
    while h {
        let c0=pc_first(h);let c1=load64(c0+24);
        let hu=cg_number(c0);let hv=cg_number(c1);
        let lx=ox+(ux*hu+vx*hv)/1000000;
        let ly=oy+(uy*hu+vy*hv)/1000000;
        let lz=oz+(uz*hu+vz*hv)/1000000;
        cg_push(out,puppy_mrc_world_pt(pose,lx,ly,lz));
        h=load64(h+24);
    }
    if cg_count(out)==0 {
        cg_push(out,puppy_mrc_world_pt(pose,ox,oy,oz));
    }
    return out;
}

fn puppy_mrc_check_hole_alignment(ha,hb,tol_nm,issues,cname,ia_name,ib_name) {
    let na=cg_count(ha);let nb=cg_count(hb);
    let n=na;if nb<n {n=nb;}
    let tol2=(tol_nm/1000)*(tol_nm/1000);
    let err=0;let i=0;
    while i<n {
        let pa=cg_at(ha,i);
        let best2=0x7fffffffffffffff;
        let j=0;
        while j<nb {
            let pb=cg_at(hb,j);
            let dx=(load64(pa)-load64(pb))/1000;
            let dy=(load64(pa+8)-load64(pb+8))/1000;
            let dz=(load64(pa+16)-load64(pb+16))/1000;
            let d2=dx*dx+dy*dy+dz*dz;
            if d2<best2 {best2=d2;}
            j=j+1;
        }
        if best2>tol2 {
            puppy_mrc_add_issue(issues,"error","hole_misaligned",
                m_cat(cname,m_cat(": hole #",m_cat(m_int(i+1),m_cat(" misaligned between ",m_cat(ia_name,m_cat(" and ",ib_name)))))),
                cname,ia_name,ib_name);
            err=err+1;
        }
        i=i+1;
    }
    return err;
}

fn puppy_mrc_aabb_overlap_nm(ba,bb,out_vec) {
    let min_ov=0;let k=0;
    while k<3 {
        let a0=load64(ba+64+k*8);let a1=load64(ba+88+k*8);
        let b0=load64(bb+64+k*8);let b1=load64(bb+88+k*8);
        let lo=a0;if b0>lo {lo=b0;}
        let hi=a1;if b1<hi {hi=b1;}
        let ov=hi-lo;if ov<0 {ov=0;}
        if out_vec {store64(out_vec+k*8,ov);}
        if k==0 || ov<min_ov {min_ov=ov;}
        k=k+1;
    }
    return min_ov;
}

fn puppy_mrc_aabb_gap_vec_nm(ba,bb,out_vec) {
    let d2_um=0;let k=0;
    while k<3 {
        let a0=load64(ba+64+k*8);let a1=load64(ba+88+k*8);
        let b0=load64(bb+64+k*8);let b1=load64(bb+88+k*8);
        let d=0;
        if a1<b0 {d=b0-a1;}
        else if b1<a0 {d=b1-a0;}
        if out_vec {store64(out_vec+k*8,d);}
        let du=d/1000;if du<0 {du=-du;}
        d2_um=d2_um+du*du;
        k=k+1;
    }
    return d2_um;
}

fn puppy_mrc_check_physical_contact(data,bodies,max_gap_nm,issues,floating_rows) {
    if !bodies {return 0;}
    let nbod=cg_count(bodies);
    if nbod<=1 {return 0;}
    let instances=j_get(data,"instances");
    let grounded=alloc(nbod);if grounded<=0 {return 0;}
    let visited=alloc(nbod);if visited<=0 {syscall(11,grounded,nbod,0,0,0,0);return 0;}
    let queue=alloc(nbod*8);if queue<=0 {syscall(11,grounded,nbod,0,0,0,0);syscall(11,visited,nbod,0,0,0,0);return 0;}
    gui__zero(grounded,nbod);gui__zero(visited,nbod);

    let g_ids=cg_array();
    let inst=pc_first(instances);
    while inst {
        if j_value(j_get(inst,"grounded")) {cg_push(g_ids,j_string(inst,"id"));}
        inst=load64(inst+24);
    }
    let wm=pc_first(j_get(data,"mates"));
    while wm {
        let ia=j_string(j_get(wm,"a"),"instanceId");
        let ib=j_string(j_get(wm,"b"),"instanceId");
        if !m_len(ia) && m_len(ib) {cg_push(g_ids,ib);}
        else if !m_len(ib) && m_len(ia) {cg_push(g_ids,ia);}
        wm=load64(wm+24);
    }
    if cg_count(g_ids)==0 {
        syscall(11,grounded,nbod,0,0,0,0);
        syscall(11,visited,nbod,0,0,0,0);syscall(11,queue,nbod*8,0,0,0,0);
        return 0;
    }

    let qhead=0;let qtail=0;
    let bi=0;
    while bi<nbod {
        let b=cg_at(bodies,bi);let bid=load64(b);
        let k=0;let is_g=0;
        while k<cg_count(g_ids) && !is_g {
            if m_eq(cg_at(g_ids,k),bid) {is_g=1;}
            k=k+1;
        }
        if is_g {
            store8(grounded+bi,1);
            store8(visited+bi,1);
            store64(queue+qtail*8,bi);qtail=qtail+1;
        }
        bi=bi+1;
    }
    if qtail==0 {
        syscall(11,grounded,nbod,0,0,0,0);
        syscall(11,visited,nbod,0,0,0,0);syscall(11,queue,nbod*8,0,0,0,0);
        return 0;
    }

    let max_gap_um=max_gap_nm/1000;
    while qhead<qtail {
        let cur=load64(queue+qhead*8);qhead=qhead+1;
        let ba=cg_at(bodies,cur);
        if load64(ba+56) {
            let nxt=0;
            while nxt<nbod {
                if !load8(visited+nxt) {
                    let bb=cg_at(bodies,nxt);
                    if load64(bb+56) {
                        let dx=0;if load64(ba+88)<load64(bb+64) {dx=load64(bb+64)-load64(ba+88);}else if load64(bb+88)<load64(ba+64) {dx=load64(ba+64)-load64(bb+88);}
                        let dy=0;if load64(ba+96)<load64(bb+72) {dy=load64(bb+72)-load64(ba+96);}else if load64(bb+96)<load64(ba+72) {dy=load64(ba+72)-load64(bb+96);}
                        let dz=0;if load64(ba+104)<load64(bb+80) {dz=load64(bb+80)-load64(ba+104);}else if load64(bb+104)<load64(ba+80) {dz=load64(ba+80)-load64(bb+104);}
                        if dx<=max_gap_nm && dy<=max_gap_nm && dz<=max_gap_nm {
                            if puppy_col_mesh_pair_within_um(
                                load64(ba+16),load64(ba+32),load64(ba+48),load64(ba+64),load64(ba+72),load64(ba+80),load64(ba+88),load64(ba+96),load64(ba+104),
                                load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),
                                max_gap_um) {
                                store8(visited+nxt,1);
                                store64(queue+qtail*8,nxt);qtail=qtail+1;
                            }
                        }
                    }
                }
                nxt=nxt+1;
            }
        }
    }

    let gap_vec=m_take(24);
    let floating_cnt=0;
    let cands=m_take(32); // top 2 (idx, d2_um)
    bi=0;
    while bi<nbod {
        let ba=cg_at(bodies,bi);
        if load64(ba+56) && !load8(visited+bi) {
            let ck=0;while ck<2 {store64(cands+ck*16,-1);store64(cands+ck*16+8,0x7fffffffffffffff);ck=ck+1;}
            let bj=0;
            while bj<nbod {
                if bj!=bi && load8(visited+bj) && load64(cg_at(bodies,bj)+56) {
                    let d2=puppy_mrc_aabb_gap_vec_nm(ba,cg_at(bodies,bj),gap_vec);
                    if d2<load64(cands+24) {
                        store64(cands+16,bj);store64(cands+24,d2);
                        if load64(cands+24)<load64(cands+8) {
                            let ti=load64(cands);let td=load64(cands+8);
                            store64(cands,load64(cands+16));store64(cands+8,load64(cands+24));
                            store64(cands+16,ti);store64(cands+24,td);
                        }
                    }
                }
                bj=bj+1;
            }
            let best_bj=-1;let best_um=0x7fffffffffffffff;
            ck=0;
            while ck<2 {
                let cand_j=load64(cands+ck*16);
                if cand_j>=0 {
                    let bb=cg_at(bodies,cand_j);
                    let du=puppy_col_mesh_pair_min_dist_um(
                        load64(ba+16),load64(ba+32),load64(ba+48),load64(ba+64),load64(ba+72),load64(ba+80),load64(ba+88),load64(ba+96),load64(ba+104),
                        load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104));
                    if du<best_um {best_um=du;best_bj=cand_j;}
                }
                ck=ck+1;
            }
            let ina=load64(ba+8);let near_nm="";let gap_nm=0;
            let darr=j_array();
            if best_bj>=0 {
                let bb=cg_at(bodies,best_bj);
                near_nm=load64(bb+8);
                gap_nm=best_um*1000;
                puppy_mrc_aabb_gap_vec_nm(ba,bb,gap_vec);
                j_add(darr,0,cg_json_number(load64(gap_vec)));
                j_add(darr,0,cg_json_number(load64(gap_vec+8)));
                j_add(darr,0,cg_json_number(load64(gap_vec+16)));
            }else {
                j_add(darr,0,cg_json_number(0));j_add(darr,0,cg_json_number(0));j_add(darr,0,cg_json_number(0));
            }
            let msg=m_cat("Floating / disconnected part: ",m_cat(ina,m_cat(" is ",m_cat(puppy_mrc_fmt_mm(gap_nm),m_cat(" from nearest solid ",m_cat(near_nm," (no physical contact path to chassis)"))))));
            let iss=puppy_mrc_add_issue(issues,"error","floating_part",msg,"",ina,near_nm);
            j_add(iss,"gapMm",cg_json_number(gap_nm));
            j_add(iss,"deltaMm",darr);
            let fr=j_object();
            cg_j_text(fr,"instance",ina);
            cg_j_text(fr,"nearest",near_nm);
            j_add(fr,"gapMm",cg_json_number(gap_nm));
            j_add(fr,"deltaMm",j_parse(j_encode(darr)));
            j_add(floating_rows,0,fr);
            floating_cnt=floating_cnt+1;
        }
        bi=bi+1;
    }

    syscall(11,grounded,nbod,0,0,0,0);
    syscall(11,visited,nbod,0,0,0,0);syscall(11,queue,nbod*8,0,0,0,0);
    return floating_cnt;
}

fn puppy_mrc_check_support(data,mech,asm_id,require_phys,issues) {
    let instances=j_get(data,"instances");
    let grounded=cg_array();
    let all_ids=cg_array();
    let inst=pc_first(instances);
    while inst {
        let id=j_string(inst,"id");
        cg_push(all_ids,inst);
        if j_value(j_get(inst,"grounded")) {cg_push(grounded,id);}
        inst=load64(inst+24);
    }
    let wm=pc_first(j_get(data,"mates"));
    while wm {
        let ia=j_string(j_get(wm,"a"),"instanceId");
        let ib=j_string(j_get(wm,"b"),"instanceId");
        if !m_len(ia) && m_len(ib) {cg_push(grounded,ib);}
        else if !m_len(ib) && m_len(ia) {cg_push(grounded,ia);}
        wm=load64(wm+24);
    }
    if cg_count(grounded)==0 {return 0;}
    // BFS over assembly mates (unless requirePhysicalConnections is enabled) and declared connections
    let changed=1;
    while changed {
        changed=0;
        if !require_phys {
            let m=pc_first(j_get(data,"mates"));
            while m {
                let ia=j_string(j_get(m,"a"),"instanceId");
                let ib=j_string(j_get(m,"b"),"instanceId");
                if m_len(ia) && m_len(ib) {
                    let ha=0;let hb=0;let k=0;
                    while k<cg_count(grounded) {
                        if m_eq(cg_at(grounded,k),ia) {ha=1;}
                        if m_eq(cg_at(grounded,k),ib) {hb=1;}
                        k=k+1;
                    }
                    if ha && !hb {cg_push(grounded,ib);changed=1;}
                    else if hb && !ha {cg_push(grounded,ia);changed=1;}
                }
                m=load64(m+24);
            }
        }
        if mech {
            let c=pc_first(j_get(mech,"connections"));
            while c {
                if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && !m_eq(j_string(c,"kind"),"cable") {
                    let ia=j_string(j_get(c,"a"),"instanceId");
                    let ib=j_string(j_get(c,"b"),"instanceId");
                    let ha=0;let hb=0;let k=0;
                    while k<cg_count(grounded) {
                        if m_eq(cg_at(grounded,k),ia) {ha=1;}
                        if m_eq(cg_at(grounded,k),ib) {hb=1;}
                        k=k+1;
                    }
                    if ha && !hb {cg_push(grounded,ib);changed=1;}
                    else if hb && !ha {cg_push(grounded,ia);changed=1;}
                }
                c=load64(c+24);
            }
        }
    }
    let errs=0;let i=0;
    while i<cg_count(all_ids) {
        let row=cg_at(all_ids,i);
        let id=j_string(row,"id");
        let col_on=puppy_instance_collision_enabled(row);
        if col_on {
            let found=0;let k=0;
            while k<cg_count(grounded) {if m_eq(cg_at(grounded,k),id) {found=1;}k=k+1;}
            if !found {
                let nm=j_string(row,"name");if !m_len(nm) {nm=id;}
                puppy_mrc_add_issue(issues,"error","unsupported_part",
                    m_cat(nm," has no grounded mechanical connection or mate path"),"",nm,"");
                errs=errs+1;
            }
        }
        i=i+1;
    }
    return errs;
}

fn puppy_mrc_str_has(hay,needle) {
    if !hay || !needle {return 0;}
    let nh=m_len(hay);let nn=m_len(needle);
    if nn<=0 || nh<nn {return 0;}
    let i=0;
    while i<=nh-nn {
        let k=0;let ok=1;
        while k<nn {
            let ca=load8(hay+i+k);let cb=load8(needle+k);
            if ca>=65 && ca<=90 {ca=ca+32;}
            if cb>=65 && cb<=90 {cb=cb+32;}
            if ca!=cb {ok=0;k=nn;}
            k=k+1;
        }
        if ok {return 1;}
        i=i+1;
    }
    return 0;
}

fn puppy_mrc_apply_spec_overrides(spec,src) {
    if !src {return 0;}
    let skeys=cg_array();
    cg_push(skeys,"radial");cg_push(skeys,"retention");cg_push(skeys,"shear");
    cg_push(skeys,"drive");cg_push(skeys,"bearingMpn");cg_push(skeys,"bushingMpn");cg_push(skeys,"fastener");
    let i=0;
    while i<cg_count(skeys) {
        let k=cg_at(skeys,i);
        let sv=j_string(src,k);
        if m_len(sv) {cg_j_text(spec,k,sv);}
        i=i+1;
    }
    let nkeys=cg_array();
    cg_push(nkeys,"minClearanceMm");cg_push(nkeys,"maxGapMm");cg_push(nkeys,"boreDiaMm");
    cg_push(nkeys,"shaftDiaMm");cg_push(nkeys,"minWallMm");cg_push(nkeys,"minHubRatio");
    i=0;
    while i<cg_count(nkeys) {
        let k=cg_at(nkeys,i);
        if j_get(src,k) {
            let nv=cg_number(j_get(src,k));
            if !cg_error && nv>=0 {cg_j_set(spec,k,cg_json_number(nv));}
            cg_error=0;
        }
        i=i+1;
    }
    if j_get(src,"bearingCount") {
        let bc=j_integer(src,"bearingCount");
        if bc>0 {cg_j_int(spec,"bearingCount",bc);}
    }
    if j_get(src,"allowZeroGap") {cg_j_set(spec,"allowZeroGap",j_new(5,j_value(j_get(src,"allowZeroGap"))!=0));}
    if j_get(src,"flanged") {cg_j_set(spec,"flanged",j_new(5,j_value(j_get(src,"flanged"))!=0));}
    let jhw=j_get(src,"bomHardware");
    if jhw && j_kind(jhw)==3 {
        cg_j_set(spec,"hasBomHardware",j_new(5,1));
        cg_j_set(spec,"bomHardware",puppy_mrc_clone_bom_hw(jhw));
    }
    return 1;
}

fn puppy_mrc_resolve_pivot_spec(mech,conn) {
    let spec=j_object();
    let piv=j_string(conn,"pivot");
    if !m_len(piv) {piv=j_string(conn,"jointType");}
    cg_j_text(spec,"pivotName",piv);
    cg_j_text(spec,"radial","bore_and_shaft");
    cg_j_text(spec,"retention","");
    cg_j_text(spec,"shear","single");
    cg_j_text(spec,"drive","");
    cg_j_text(spec,"bearingMpn","");
    cg_j_text(spec,"bushingMpn","");
    cg_j_text(spec,"fastener","");
    j_add(spec,"minClearanceMm",cg_json_number(150000));
    j_add(spec,"maxGapMm",cg_json_number(1000000));
    j_add(spec,"boreDiaMm",cg_json_number(0));
    j_add(spec,"shaftDiaMm",cg_json_number(0));
    j_add(spec,"minWallMm",cg_json_number(0));
    j_add(spec,"minHubRatio",cg_json_number(800000));
    cg_j_int(spec,"bearingCount",1);
    j_add(spec,"allowZeroGap",j_new(5,0));
    j_add(spec,"flanged",j_new(5,0));
    j_add(spec,"hasBomHardware",j_new(5,0));
    j_add(spec,"bomHardware",j_array());

    if !m_len(piv) {
        cg_j_int(spec,"valid",0);
        return spec;
    }
    let jtype=puppy_mrc_find_joint_type(mech,piv);
    if jtype {
        cg_j_int(spec,"valid",1);
        puppy_mrc_apply_spec_overrides(spec,jtype);
    }else if m_eq(piv,"custom") {
        cg_j_int(spec,"valid",1);
    }else if m_eq(piv,"bearing_pivot") {
        cg_j_int(spec,"valid",1);
        cg_j_text(spec,"radial","bearing_pocket");
        cg_j_set(spec,"maxGapMm",cg_json_number(1500000));
    }else if m_eq(piv,"bushing_pivot") {
        cg_j_int(spec,"valid",1);
    }else if m_eq(piv,"shoulder_bolt") {
        cg_j_int(spec,"valid",1);
        cg_j_set(spec,"maxGapMm",cg_json_number(800000));
    }else if m_eq(piv,"clevis_pin") {
        cg_j_int(spec,"valid",1);
        cg_j_text(spec,"shear","double");
    }else if m_eq(piv,"servo_direct") {
        cg_j_int(spec,"valid",1);
        cg_j_set(spec,"maxGapMm",cg_json_number(2500000));
        cg_j_text(spec,"retention","servo_spline");
        cg_j_text(spec,"drive","actuator");
    }else if m_eq(piv,"print_in_place") {
        cg_j_int(spec,"valid",1);
        cg_j_text(spec,"radial","integrated_boss");
        cg_j_set(spec,"minClearanceMm",cg_json_number(200000));
        cg_j_set(spec,"maxGapMm",cg_json_number(600000));
        cg_j_text(spec,"shear","exempt");
        cg_j_text(spec,"retention","captive_print");
        cg_j_set(spec,"hasBomHardware",j_new(5,1));
    }else if m_eq(piv,"living_hinge") {
        cg_j_int(spec,"valid",1);
        cg_j_text(spec,"radial","flexure");
        cg_j_set(spec,"minClearanceMm",cg_json_number(0));
        cg_j_set(spec,"maxGapMm",cg_json_number(2000000));
        cg_j_set(spec,"allowZeroGap",j_new(5,1));
        cg_j_text(spec,"shear","exempt");
        cg_j_text(spec,"retention","flexure");
        cg_j_set(spec,"hasBomHardware",j_new(5,1));
    }else {
        cg_j_int(spec,"valid",-1);
        return spec;
    }
    puppy_mrc_apply_spec_overrides(spec,conn);
    return spec;
}

fn puppy_mrc_add_hw_req(reqs,mat,qty) {
    if !m_len(mat) || qty<=0 {return 0;}
    let r=pc_first(reqs);
    while r {
        if m_eq(j_string(r,"match"),mat) {
            cg_j_int(r,"qty",j_integer(r,"qty")+qty);
            return 1;
        }
        r=load64(r+24);
    }
    let o=j_object();
    cg_j_text(o,"match",mat);
    cg_j_int(o,"qty",qty);
    j_add(reqs,0,o);
    return 1;
}

fn puppy_mrc_check_bom_fasteners(project,mech,asm_id,issues) {
    if !mech {return 0;}
    let req_m2=0;let req_m25=0;let req_m3=0;
    let hw_reqs=j_array();
    let c=pc_first(j_get(mech,"connections"));
    while c {
        if !m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id) {
            let kd=j_string(c,"kind");
            if m_eq(kd,"bolted") || m_eq(kd,"horn_drive") {
                let ia=puppy_mrc_find_iface(mech,"",j_string(j_get(c,"a"),"interface"));
                let th=j_string(ia,"thread");
                let hcnt=cg_j_count(j_get(ia,"holes"));if hcnt<=0 {hcnt=1;}
                if m_eq(th,"M2") {req_m2=req_m2+hcnt;}
                else if m_eq(th,"M2.5") {req_m25=req_m25+hcnt;}
                else if m_eq(th,"M3") {req_m3=req_m3+hcnt;}
            }else if m_eq(kd,"revolute_joint") {
                let spec=puppy_mrc_resolve_pivot_spec(mech,c);
                if j_integer(spec,"valid")==1 {
                    if j_value(j_get(spec,"hasBomHardware")) {
                        let hw=pc_first(j_get(spec,"bomHardware"));
                        while hw {
                            puppy_mrc_add_hw_req(hw_reqs,j_string(hw,"match"),j_integer(hw,"qty"));
                            hw=load64(hw+24);
                        }
                    }else {
                        let pnm=j_string(spec,"pivotName");
                        if m_eq(pnm,"bearing_pivot") {
                            let bmpn=j_string(spec,"bearingMpn");if !m_len(bmpn) {bmpn="bearing";}
                            let bcnt=j_integer(spec,"bearingCount");if bcnt<=0 {bcnt=1;}
                            puppy_mrc_add_hw_req(hw_reqs,bmpn,bcnt);
                        }else if m_eq(pnm,"bushing_pivot") {
                            let bsh=j_string(spec,"bushingMpn");
                            if m_len(bsh) {puppy_mrc_add_hw_req(hw_reqs,bsh,1);}
                        }else if m_eq(pnm,"shoulder_bolt") {
                            let fst=j_string(spec,"fastener");if !m_len(fst) {fst="shoulder";}
                            puppy_mrc_add_hw_req(hw_reqs,fst,1);
                        }
                        let ret=j_string(spec,"retention");
                        if m_eq(ret,"nyloc_nut") {puppy_mrc_add_hw_req(hw_reqs,"nut",1);}
                        else if m_eq(ret,"heat_set_insert") {puppy_mrc_add_hw_req(hw_reqs,"insert",1);}
                        else if m_eq(ret,"e_clip") {puppy_mrc_add_hw_req(hw_reqs,"e-clip",1);}
                        else if m_eq(ret,"snap_ring") {puppy_mrc_add_hw_req(hw_reqs,"snap",1);}
                    }
                }
            }
        }
        c=load64(c+24);
    }
    if req_m2==0 && req_m25==0 && req_m3==0 && cg_j_count(hw_reqs)==0 {return 0;}
    let bom=puppy_bom_build(project,asm_id);
    if !bom {return 0;}
    let have_m2=0;let have_m25=0;let have_m3=0;
    let it=pc_first(j_get(bom,"items"));
    while it {
        let nm=j_string(it,"name");let qty=j_integer(it,"quantity");
        if puppy_mrc_str_has(nm,"M2.5") {have_m25=have_m25+qty;}
        else if puppy_mrc_str_has(nm,"M2") && (puppy_mrc_str_has(nm,"screw") || puppy_mrc_str_has(nm,"bolt")) {have_m2=have_m2+qty;}
        else if puppy_mrc_str_has(nm,"M3") && (puppy_mrc_str_has(nm,"screw") || puppy_mrc_str_has(nm,"bolt")) {have_m3=have_m3+qty;}
        it=load64(it+24);
    }
    let warns=0;
    if req_m2>have_m2 {
        puppy_mrc_add_issue(issues,"warning","bom_fastener_shortage",
            m_cat("BOM has ",m_cat(m_int(have_m2),m_cat(" M2 screws, mechanical connections require ",m_int(req_m2)))),"","","");
        warns=warns+1;
    }
    if req_m25>have_m25 {
        puppy_mrc_add_issue(issues,"warning","bom_fastener_shortage",
            m_cat("BOM has ",m_cat(m_int(have_m25),m_cat(" M2.5 screws, mechanical connections require ",m_int(req_m25)))),"","","");
        warns=warns+1;
    }
    if req_m3>have_m3 {
        puppy_mrc_add_issue(issues,"warning","bom_fastener_shortage",
            m_cat("BOM has ",m_cat(m_int(have_m3),m_cat(" M3 screws, mechanical connections require ",m_int(req_m3)))),"","","");
        warns=warns+1;
    }
    let hr=pc_first(hw_reqs);
    while hr {
        let mat=j_string(hr,"match");let rqty=j_integer(hr,"qty");
        let have_hw=0;
        let bit=pc_first(j_get(bom,"items"));
        while bit {
            let bnm=j_string(bit,"name");
            let bmpn=j_string(bit,"part_number");
            if puppy_mrc_str_has(bnm,mat) || puppy_mrc_str_has(bmpn,mat) {
                have_hw=have_hw+j_integer(bit,"quantity");
            }
            bit=load64(bit+24);
        }
        if have_hw<rqty {
            puppy_mrc_add_issue(issues,"warning","bom_joint_hardware_shortage",
                m_cat("BOM has ",m_cat(m_int(have_hw),m_cat(" matching '",m_cat(mat,m_cat("', rotating joints require ",m_int(rqty)))))),"","","");
            warns=warns+1;
        }
        hr=load64(hr+24);
    }
    return warns;
}

// Rigid motion preserves the original mesh. Share stationary bodies and
// transform only the moving triangles. The caller frees the owned subset.
fn puppy_mrc_frame_bodies(base,initial,poses,owned) {
    if !base || !initial || !poses || cg_count(base)!=cg_count(poses) || cg_count(base)!=cg_count(initial) {
        return cg_fail("Expected one solid body per solved instance");
    }
    let frame=cg_array();let i=0;
    while i<cg_count(base) {
        let body=cg_at(base,i);let id=load64(body);
        let first=cg_at(initial,i);let row=cg_at(poses,i);
        if !m_eq(load64(first),id) {first=ca_find(initial,id);}
        if !m_eq(load64(row),id) {row=ca_find(poses,id);}
        if !first || !row || !load64(first+24) || !load64(row+24) {
            return cg_fail(m_cat("No pose for body ",id));
        }
        let p0=load64(first+24);let p=load64(row+24);
        if !puppy_motion_pose_eq(p0,p) {
            body=puppy_motion_transform_body(body,p0,p);
            if !body {return cg_fail(m_cat("Cannot pose body ",id));}
            cg_push(owned,body);
        }
        cg_push(frame,body);i=i+1;
    }
    return frame;
}

fn puppy_mrc_sweep_pose_collisions(sdata,mech,asm_id,tol_nm,label,issues,col_rows,bodies,poses) {
    let n=cg_count(bodies);let hits=0;let i=0;
    while i<n {
        let ba=cg_at(bodies,i);
        if load64(ba+56) {
            let j=i+1;
            while j<n {
                let bb=cg_at(bodies,j);
                if load64(bb+56) {
                    if puppy_col_mesh_pair_overlap(
                        load64(ba+16),load64(ba+32),load64(ba+48),load64(ba+64),load64(ba+72),load64(ba+80),load64(ba+88),load64(ba+96),load64(ba+104),
                        load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),
                        tol_nm) && !puppy_mrc_pair_allow_overlap(mech,asm_id,load64(ba),load64(bb)) {
                        let na=load64(ba+8);let nb=load64(bb+8);
                        let ovec=m_take(24);
                        let ov_nm=puppy_mrc_aabb_overlap_nm(ba,bb,ovec);
                        let obox=j_array();
                        j_add(obox,0,cg_json_number(load64(ovec)));
                        j_add(obox,0,cg_json_number(load64(ovec+8)));
                        j_add(obox,0,cg_json_number(load64(ovec+16)));
                        let iss=puppy_mrc_add_issue(issues,"error","mesh_collision",
                            m_cat("3D mesh collision (",m_cat(label,m_cat("): ",m_cat(na,m_cat(" intersects ",m_cat(nb,m_cat(" (overlap ",m_cat(puppy_mrc_fmt_mm(ov_nm)," mm)")))))))),
                            "",na,nb);
                        j_add(iss,"overlapMm",cg_json_number(ov_nm));
                        j_add(iss,"overlapBoxMm",obox);
                        let cr=j_object();
                        cg_j_text(cr,"pose",label);cg_j_text(cr,"instanceA",na);cg_j_text(cr,"instanceB",nb);
                        j_add(cr,"overlapMm",cg_json_number(ov_nm));
                        j_add(cr,"overlapBoxMm",j_parse(j_encode(obox)));
                        j_add(col_rows,0,cr);
                        hits=hits+1;
                    }
                }
                j=j+1;
            }
        }
        i=i+1;
    }
    if mech {
        let min_bend_rule=puppy_mrc_rule_nm(j_get(mech,"rules"),"minCableBendRadiusMm",6000000);
        if sdata {
            let instances=j_get(sdata,"instances");
            let pts=m_take(96*24);let tans=m_take(96*24);let stats=m_take(32);
            let c=pc_first(j_get(mech,"connections"));
            while c {
                if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"cable") {
                    let cid_c=j_string(c,"cableInstanceId");
                    let is_flex=j_value(j_get(c,"flex"))!=0 || !m_len(cid_c);
                    if is_flex {
                        let ea=j_get(c,"a");let eb=j_get(c,"b");
                        let ia=pc_find(instances,j_string(ea,"instanceId"));
                        let ib=pc_find(instances,j_string(eb,"instanceId"));
                        if ia && ib {
                            let if_a=puppy_mrc_find_iface(mech,j_string(ia,"partId"),j_string(ea,"interface"));
                            let if_b=puppy_mrc_find_iface(mech,j_string(ib,"partId"),j_string(eb,"interface"));
                            if if_a && if_b {
                                let pa=puppy_mrc_pose_for(poses,j_string(ia,"id"));
                                let pb=puppy_mrc_pose_for(poses,j_string(ib,"id"));
                                if pa && pb {
                                    let npts=puppy_cable_eval_curve(c,ia,ib,if_a,if_b,pa,pb,instances,0,0,poses,min_bend_rule,pts,tans,stats);
                                    let arc_nm=load64(stats);let min_r_nm=load64(stats+8);let taut_nm=load64(stats+16);
                                    let cname=j_string(c,"name");
                                    let na=j_string(ia,"name");if !m_len(na) {na=j_string(ia,"id");}
                                    let nb=j_string(ib,"name");if !m_len(nb) {nb=j_string(ib,"id");}
                                    let phys_len=0;
                                    if j_get(c,"lengthMm") {phys_len=cg_number(j_get(c,"lengthMm"));if cg_error || phys_len<=0 {cg_error=0;phys_len=0;}}
                                    if phys_len>0 && taut_nm>phys_len+100000 {
                                        puppy_mrc_add_issue(issues,"error","cable_overstretched",
                                            m_cat(cname,m_cat(" (",m_cat(label,m_cat("): minimum taut length ",m_cat(puppy_mrc_fmt_mm(taut_nm),m_cat(" exceeds lengthMm ",puppy_mrc_fmt_mm(phys_len))))))),
                                            cname,na,nb);
                                        hits=hits+1;
                                    }else if j_get(c,"maxLengthMm") {
                                        let max_len=cg_number(j_get(c,"maxLengthMm"));
                                        if !cg_error && max_len>0 && arc_nm>max_len+100000 {
                                            puppy_mrc_add_issue(issues,"error","cable_overstretched",
                                                m_cat(cname,m_cat(" (",m_cat(label,m_cat("): routed length ",m_cat(puppy_mrc_fmt_mm(arc_nm),m_cat(" exceeds maxLengthMm ",puppy_mrc_fmt_mm(max_len))))))),
                                                cname,na,nb);
                                            hits=hits+1;
                                        }
                                        cg_error=0;
                                    }
                                    let eff_bend=min_bend_rule;
                                    if j_get(c,"minBendRadiusMm") {
                                        let cb_r=cg_number(j_get(c,"minBendRadiusMm"));
                                        if !cg_error && cb_r>=0 {eff_bend=cb_r;}
                                        cg_error=0;
                                    }
                                    if eff_bend>0 && min_r_nm<eff_bend {
                                        puppy_mrc_add_issue(issues,"error","cable_bend_radius",
                                            m_cat(cname,m_cat(" (",m_cat(label,m_cat("): minimum bend radius ",m_cat(puppy_mrc_fmt_mm(min_r_nm),m_cat(" is below limit ",puppy_mrc_fmt_mm(eff_bend))))))),
                                            cname,na,nb);
                                        hits=hits+1;
                                    }
                                    if npts>=3 {
                                        let rad_nm=1100000;
                                        if !j_value(j_get(c,"ribbon")) && j_get(c,"diameterMm") {
                                            let d_nm=cg_number(j_get(c,"diameterMm"));
                                            if !cg_error && d_nm>0 {rad_nm=d_nm/2;}
                                            cg_error=0;
                                        }
                                        hits=hits+puppy_mrc_check_flex_cable_bvh(c,pts,npts,rad_nm,bodies,label,issues,col_rows);
                                    }
                                }
                            }
                        }
                    }
                }
                c=load64(c+24);
            }
        }
    }
    return hits;
}

// Drive a private copy without invoking the editing API, which rebuilds the
// entire mesh at every intermediate edit.
fn puppy_mrc_joint_sample(data,mid,value) {
    let mate=pc_find(j_get(data,"mates"),mid);
    if m_eq(j_string(mate,"type"),"prismatic") {
        // A slider's distance is measured along connector A's local Z.
        // Only this mate uses the displaced connector at this sample.
        let a=j_get(mate,"a");let connector=pc_connector(data,a);
        if !connector {return 0;}
        let pos=ca_point(pc_pose_frame(connector,"position"),cg_v(0,0,value));
        let copy=j_parse(j_encode(connector));let connectors=j_get(data,"connectors");
        let id=m_cat("sample-",m_int(pc_free_index(connectors,"sample-")));
        cg_j_set(copy,"id",j_text(id));puppy_motion_set_vec_obj(copy,"position",pos);
        j_add(connectors,0,copy);cg_j_set(a,"connectorId",j_text(id));
        cg_j_set(mate,"type",j_text("fasten"));
    }else if !puppy_couplings_set_deg_nm(data,mid,value) || !puppy_couplings_solve_data(data,mid) {return 0;}
    return !cg_error;
}

// Each pose has a private arena. Copy only diagnostics into the report before
// recycling solver state, mesh buffers and document nodes for the next pose.
fn puppy_mrc_finish_sample(parent,data,mech,asm_id,tol,label,issues,collisions,totals) {
    let problems=j_array();let hits=j_array();let errors=0;
    let base=load64(totals+16);let owned=cg_array();let bodies=0;let poses=0;
    if data {
        poses=pc_assembly_poses(data);
        if poses && !cg_error {bodies=puppy_mrc_frame_bodies(load64(base),load64(base+8),poses,owned);}
    }
    if !bodies {
        puppy_mrc_add_issue(problems,"error","sweep_failed",m_cat("Could not solve or mesh ",label),"","","");
        errors=1;
    }else {
        let count=puppy_mrc_sweep_pose_collisions(data,mech,asm_id,tol,label,problems,hits,bodies,poses);
        store64(totals,load64(totals)+count);store64(totals+8,load64(totals+8)+1);
        errors=count+puppy_mrc_sweep_cable_reach(data,mech,asm_id,label,problems,poses);
    }
    puppy_mrc_free_bodies(owned);
    let frame=m_state();m_restore(parent);cg_begin();
    let row=pc_first(problems);
    while row {j_add(issues,0,j_parse(j_encode(row)));row=load64(row+24);}
    row=pc_first(hits);
    while row {j_add(collisions,0,j_parse(j_encode(row)));row=load64(row+24);}
    m_free_state(frame);
    return errors;
}

fn puppy_mrc_coupling_uses_mate(coup,mid) {
    if !coup || !m_len(mid) {return 0;}
    if m_eq(j_string(coup,"masterMateId"),mid) {return 1;}
    if m_eq(j_string(coup,"slaveMateId"),mid) {return 1;}
    if m_eq(j_string(coup,"inputMateId"),mid) {return 1;}
    if m_eq(j_string(coup,"couplerMateId"),mid) {return 1;}
    if m_eq(j_string(coup,"outputMateId"),mid) {return 1;}
    return 0;
}

fn puppy_mrc_find_linked_revolute(data,conn,id_a,id_b) {
    let mates=j_get(data,"mates");
    let mid=j_string(conn,"mateId");
    if m_len(mid) {
        let rm=pc_find(mates,mid);
        if rm && m_eq(j_string(rm,"type"),"revolute") {return rm;}
    }
    let m=pc_first(mates);
    while m {
        if m_eq(j_string(m,"type"),"revolute") {
            let ma=j_string(j_get(m,"a"),"instanceId");
            let mb=j_string(j_get(m,"b"),"instanceId");
            if (m_eq(ma,id_a) && m_eq(mb,id_b)) || (m_eq(ma,id_b) && m_eq(mb,id_a)) {return m;}
        }
        m=load64(m+24);
    }
    return 0;
}

fn puppy_mrc_probe_revolute_side(if_x,bx,px,hx,nx,rx,radial,bore_dia,eff_min_wall,issues,cname) {
    if m_eq(radial,"bearing_pocket") || m_eq(radial,"bore_and_shaft") {
        if m_eq(rx,"bore") || m_eq(rx,"clearance") || m_eq(rx,"thru") {
            let errs=0;
            if bx {errs=errs+puppy_mrc_probe_host_holes(bx,if_x,px,hx,eff_min_wall,issues,cname,nx,1);}
            if bore_dia>0 && m_eq(rx,"bore") {
                let hdia=cg_number(j_get(if_x,"holeDiameterMm"));
                if !cg_error && hdia>0 && hdia+100000<bore_dia {
                    puppy_mrc_add_issue(issues,"error","bore_undersized",
                        m_cat(cname,m_cat(": bore hole on ",m_cat(nx," is smaller than required boreDiaMm"))),cname,nx,"");
                    errs=errs+1;
                }
                cg_error=0;
            }
            return errs;
        }
        if (m_eq(rx,"threaded") || m_eq(rx,"insert") || m_eq(rx,"boss") || m_eq(rx,"shaft")) && bx {
            return puppy_mrc_probe_target_material(bx,if_x,px,hx,issues,cname,nx);
        }
    }else if m_eq(radial,"integrated_boss") {
        if (m_eq(rx,"bore") || m_eq(rx,"clearance") || m_eq(rx,"thru")) && bx {
            return puppy_mrc_probe_host_holes(bx,if_x,px,hx,eff_min_wall,issues,cname,nx,1);
        }
        if (m_eq(rx,"boss") || m_eq(rx,"shaft") || m_eq(rx,"threaded") || m_eq(rx,"insert")) && bx {
            return puppy_mrc_probe_target_material(bx,if_x,px,hx,issues,cname,nx);
        }
    }
    return 0;
}

fn puppy_mrc_check_revolute_joint(data,mech,asm_id,c,ia,ib,if_a,if_b,pa,pb,ba,bb,ha,hb,gap_nm,min_wall,issues,cname,na,nb,warn_out) {
    let spec=puppy_mrc_resolve_pivot_spec(mech,c);
    let valid=j_integer(spec,"valid");
    if valid==0 {
        puppy_mrc_add_issue(issues,"error","missing_pivot_strategy",
            m_cat(cname,": revolute_joint requires 'pivot' strategy or custom joint type"),cname,na,nb);
        return 1;
    }
    if valid<0 {
        puppy_mrc_add_issue(issues,"error","unknown_joint_type",
            m_cat(cname,m_cat(": unknown pivot joint type '",m_cat(j_string(spec,"pivotName"),"'"))),cname,na,nb);
        return 1;
    }

    let c_errs=0;
    let abs_gap=cg_abs(gap_nm);
    let min_cl=cg_number(j_get(spec,"minClearanceMm"));if cg_error {cg_error=0;min_cl=150000;}
    let max_gap=cg_number(j_get(spec,"maxGapMm"));if cg_error {cg_error=0;max_gap=1000000;}
    let allow_zero=j_value(j_get(spec,"allowZeroGap"))!=0;
    let flanged=j_value(j_get(spec,"flanged"))!=0;

    if abs_gap>max_gap {
        puppy_mrc_add_issue(issues,"error","unbridged_pivot_gap",
            m_cat(cname,m_cat(": axial pivot gap exceeds maxGapMm between ",m_cat(na,m_cat(" and ",nb)))),cname,na,nb);
        c_errs=c_errs+1;
    }
    if !allow_zero && !flanged && min_cl>0 && abs_gap<min_cl {
        puppy_mrc_add_issue(issues,"error","pivot_pinch_risk",
            m_cat(cname,m_cat(": axial clearance below minClearanceMm (pinch risk) between ",m_cat(na,m_cat(" and ",nb)))),cname,na,nb);
        c_errs=c_errs+1;
    }

    let ret=j_string(spec,"retention");
    if !m_len(ret) || m_eq(ret,"none") {
        puppy_mrc_add_issue(issues,"error","missing_axial_retention",
            m_cat(cname,": revolute_joint requires axial retention (e.g. nyloc_nut, heat_set_insert, e_clip, captive_print)"),cname,na,nb);
        c_errs=c_errs+1;
    }

    let radial=j_string(spec,"radial");
    let bore_dia=cg_number(j_get(spec,"boreDiaMm"));if cg_error {cg_error=0;bore_dia=0;}
    let eff_min_wall=cg_number(j_get(spec,"minWallMm"));
    if cg_error || eff_min_wall<=0 {cg_error=0;eff_min_wall=min_wall;}
    let ra=j_string(if_a,"role");let rb=j_string(if_b,"role");
    c_errs=c_errs+puppy_mrc_probe_revolute_side(if_a,ba,pa,ha,na,ra,radial,bore_dia,eff_min_wall,issues,cname);
    c_errs=c_errs+puppy_mrc_probe_revolute_side(if_b,bb,pb,hb,nb,rb,radial,bore_dia,eff_min_wall,issues,cname);

    let shear=j_string(spec,"shear");
    let bcnt=j_integer(spec,"bearingCount");if bcnt<=0 {bcnt=1;}
    if m_eq(shear,"single") && bcnt<2 {
        let hub_if=0;
        if m_eq(rb,"bore") || m_eq(rb,"clearance") || m_eq(rb,"thru") {hub_if=if_b;}
        else if m_eq(ra,"bore") || m_eq(ra,"clearance") || m_eq(ra,"thru") {hub_if=if_a;}
        if hub_if {
            let hub_t=cg_number(j_get(hub_if,"thicknessMm"));if cg_error {cg_error=0;hub_t=0;}
            let eff_d=bore_dia;
            if eff_d<=0 {eff_d=cg_number(j_get(hub_if,"holeDiameterMm"));if cg_error {cg_error=0;eff_d=0;}}
            let min_ratio=cg_number(j_get(spec,"minHubRatio"));if cg_error || min_ratio<=0 {cg_error=0;min_ratio=800000;}
            if hub_t>0 && eff_d>0 && hub_t*1000<eff_d*(min_ratio/1000) {
                puppy_mrc_add_issue(issues,"warning","cantilever_pivot_wobble",
                    m_cat(cname,": single-shear pivot hub is thin relative to bore diameter; consider double-shear clevis or 2 spaced bearings"),cname,na,nb);
                store64(warn_out,load64(warn_out)+1);
            }
        }
    }

    let id_a=j_string(ia,"id");let id_b=j_string(ib,"id");
    let rm=puppy_mrc_find_linked_revolute(data,c,id_a,id_b);
    if rm {
        let rmid=j_string(rm,"id");
        let has_act=0;
        let act=pc_first(j_get(data,"actuators"));
        while act {
            if m_eq(j_string(act,"mateId"),rmid) {has_act=1;}
            act=load64(act+24);
        }
        let has_coup=0;
        let coup=pc_first(j_get(data,"couplings"));
        while coup {
            if puppy_mrc_coupling_uses_mate(coup,rmid) {has_coup=1;}
            coup=load64(coup+24);
        }
        let has_horn=0;
        let hc=pc_first(j_get(mech,"connections"));
        while hc {
            if (!m_len(asm_id) || m_eq(j_string(hc,"assemblyId"),asm_id)) && m_eq(j_string(hc,"kind"),"horn_drive") {
                let hia=j_string(j_get(hc,"a"),"instanceId");
                let hib=j_string(j_get(hc,"b"),"instanceId");
                if m_eq(hia,id_a) || m_eq(hib,id_a) || m_eq(hia,id_b) || m_eq(hib,id_b) {has_horn=1;}
            }
            hc=load64(hc+24);
        }
        let pnm=j_string(spec,"pivotName");
        let drv=j_string(spec,"drive");
        if has_act && !has_horn && !m_eq(pnm,"servo_direct")
            && !m_eq(drv,"horn_drive") && !m_eq(drv,"spline")
            && !m_eq(drv,"d_shaft") && !m_eq(drv,"keyed_hub") && !m_eq(drv,"custom") {
            puppy_mrc_add_issue(issues,"warning","missing_torque_coupling",
                m_cat(cname,": actuated revolute joint lacks physical torque coupling (horn_drive, spline, d_shaft, keyed_hub)"),cname,na,nb);
            store64(warn_out,load64(warn_out)+1);
        }else if !has_act && !has_coup && !m_len(drv) {
            puppy_mrc_add_issue(issues,"warning","undriven_revolute",
                m_cat(cname,": revolute joint has no actuator, coupling, or declared drive mode (e.g. passive)"),cname,na,nb);
            store64(warn_out,load64(warn_out)+1);
        }
    }
    return c_errs;
}

fn puppy_mrc_check_revolute_coverage(data,mech,asm_id,issues) {
    let instances=j_get(data,"instances");
    let m=pc_first(j_get(data,"mates"));
    let errs=0;
    while m {
        if m_eq(j_string(m,"type"),"revolute") {
            let mid=j_string(m,"id");
            let ma=j_string(j_get(m,"a"),"instanceId");
            let mb=j_string(j_get(m,"b"),"instanceId");
            let covered=0;
            if mech {
                let c=pc_first(j_get(mech,"connections"));
                while c {
                    if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && m_eq(j_string(c,"kind"),"revolute_joint") {
                        let cmid=j_string(c,"mateId");
                        if m_len(cmid) && m_eq(cmid,mid) {covered=1;}
                        else {
                            let ca=j_string(j_get(c,"a"),"instanceId");
                            let cb=j_string(j_get(c,"b"),"instanceId");
                            if (m_eq(ca,ma) && m_eq(cb,mb)) || (m_eq(ca,mb) && m_eq(cb,ma)) {covered=1;}
                        }
                    }
                    c=load64(c+24);
                }
            }
            if !covered {
                let mnm=j_string(m,"name");if !m_len(mnm) {mnm=mid;}
                let ina=ma;let inb=mb;
                let ia=pc_find(instances,ma);if ia && m_len(j_string(ia,"name")) {ina=j_string(ia,"name");}
                let ib=pc_find(instances,mb);if ib && m_len(j_string(ib,"name")) {inb=j_string(ib,"name");}
                puppy_mrc_add_issue(issues,"error","unspecified_revolute_joint",
                    m_cat("Revolute mate '",m_cat(mnm,"' has no mechanical revolute_joint connection")),mnm,ina,inb);
                errs=errs+1;
            }
        }
        m=load64(m+24);
    }
    return errs;
}

fn puppy_mrc_collect_joint_types(mech) {
    let out=j_array();
    if mech {
        let jt=pc_first(j_get(mech,"jointTypes"));
        while jt {
            let nm=j_string(jt,"name");
            let dummy=j_object();cg_j_text(dummy,"pivot",nm);
            let sp=puppy_mrc_resolve_pivot_spec(mech,dummy);
            cg_j_text(sp,"id",j_string(jt,"id"));
            cg_j_text(sp,"name",nm);
            j_add(sp,"builtin",j_new(5,0));
            let rn=j_string(jt,"retentionNote");
            if m_len(rn) {cg_j_text(sp,"retentionNote",rn);}
            j_add(out,0,sp);
            jt=load64(jt+24);
        }
    }
    let presets=cg_array();
    cg_push(presets,"bearing_pivot");cg_push(presets,"bushing_pivot");
    cg_push(presets,"shoulder_bolt");cg_push(presets,"clevis_pin");
    cg_push(presets,"servo_direct");cg_push(presets,"print_in_place");
    cg_push(presets,"living_hinge");
    let i=0;
    while i<cg_count(presets) {
        let nm=cg_at(presets,i);
        let dummy=j_object();cg_j_text(dummy,"pivot",nm);
        let sp=puppy_mrc_resolve_pivot_spec(0,dummy);
        cg_j_text(sp,"id",m_cat("preset-",nm));
        cg_j_text(sp,"name",nm);
        j_add(sp,"builtin",j_new(5,1));
        j_add(out,0,sp);
        i=i+1;
    }
    return out;
}

fn puppy_mrc_graph_depth_set(dmap,id,d) {
    if !m_len(id) {return 0;}
    let cur=j_get(dmap,id);
    if cur {
        if j_value(cur)>d {cg_j_int(dmap,id,d);}
        return 0;
    }
    cg_j_int(dmap,id,d);
    return 1;
}

fn puppy_mrc_graph_depth_get(dmap,id) {
    if !m_len(id) {return -1;}
    let cur=j_get(dmap,id);
    if !cur {return -1;}
    return j_value(cur);
}

fn puppy_mrc_graph_mark_set(smap,id) {
    if !m_len(id) {return 0;}
    cg_j_int(smap,id,1);
    return 1;
}

fn puppy_mrc_graph_mark_has(smap,id) {
    if !m_len(id) {return 0;}
    return j_get(smap,id)!=0;
}

fn puppy_mrc_build_graph(data,mech,asm_id,conn_rows,issues,chk_rev,req_phys) {
    let g=j_object();
    let gnodes=j_array();
    let gedges=j_array();
    let instances=j_get(data,"instances");

    // 1. Compute grounded & BFS depth
    let dmap=j_object();
    let inst=pc_first(instances);
    while inst {
        if j_value(j_get(inst,"grounded")) {puppy_mrc_graph_depth_set(dmap,j_string(inst,"id"),0);}
        inst=load64(inst+24);
    }
    let wm=pc_first(j_get(data,"mates"));
    while wm {
        let ia=j_string(j_get(wm,"a"),"instanceId");
        let ib=j_string(j_get(wm,"b"),"instanceId");
        if !m_len(ia) && m_len(ib) {puppy_mrc_graph_depth_set(dmap,ib,0);}
        else if !m_len(ib) && m_len(ia) {puppy_mrc_graph_depth_set(dmap,ia,0);}
        wm=load64(wm+24);
    }
    let changed=1;
    while changed {
        changed=0;
        if !req_phys {
            let m=pc_first(j_get(data,"mates"));
            while m {
                let ia=j_string(j_get(m,"a"),"instanceId");
                let ib=j_string(j_get(m,"b"),"instanceId");
                if m_len(ia) && m_len(ib) {
                    let da=puppy_mrc_graph_depth_get(dmap,ia);
                    let db=puppy_mrc_graph_depth_get(dmap,ib);
                    if da>=0 && (db<0 || db>da+1) {puppy_mrc_graph_depth_set(dmap,ib,da+1);changed=1;}
                    else if db>=0 && (da<0 || da>db+1) {puppy_mrc_graph_depth_set(dmap,ia,db+1);changed=1;}
                }
                m=load64(m+24);
            }
        }
        if mech {
            let c=pc_first(j_get(mech,"connections"));
            while c {
                if (!m_len(asm_id) || m_eq(j_string(c,"assemblyId"),asm_id)) && !m_eq(j_string(c,"kind"),"cable") {
                    let ia=j_string(j_get(c,"a"),"instanceId");
                    let ib=j_string(j_get(c,"b"),"instanceId");
                    let da=puppy_mrc_graph_depth_get(dmap,ia);
                    let db=puppy_mrc_graph_depth_get(dmap,ib);
                    if da>=0 && (db<0 || db>da+1) {puppy_mrc_graph_depth_set(dmap,ib,da+1);changed=1;}
                    else if db>=0 && (da<0 || da>db+1) {puppy_mrc_graph_depth_set(dmap,ia,db+1);changed=1;}
                }
                c=load64(c+24);
            }
        }
    }

    // 2. Collect edge list & mark participating/kinematic/error nodes
    let used_nodes=j_object();
    let kin_nodes=j_object();
    let err_nodes=j_object();
    let warn_nodes=j_object();

    let cr=pc_first(conn_rows);
    let cidx=0;
    while cr {
        let aid=j_string(cr,"aId");let bid=j_string(cr,"bId");
        let kd=j_string(cr,"kind");
        let piv=j_string(cr,"pivot");
        let st=j_string(cr,"status");
        if m_len(aid) {puppy_mrc_graph_mark_set(used_nodes,aid);}
        if m_len(bid) {puppy_mrc_graph_mark_set(used_nodes,bid);}
        if m_eq(kd,"revolute_joint") || m_eq(kd,"horn_drive") {
            puppy_mrc_graph_mark_set(kin_nodes,aid);
            puppy_mrc_graph_mark_set(kin_nodes,bid);
        }
        if m_eq(st,"failed") {
            puppy_mrc_graph_mark_set(err_nodes,aid);
            puppy_mrc_graph_mark_set(err_nodes,bid);
        }
        if m_len(aid) && m_len(bid) {
            let e=j_object();
            cg_j_int(e,"connIndex",cidx);
            cg_j_text(e,"name",j_string(cr,"name"));
            cg_j_text(e,"kind",kd);
            if m_len(piv) {cg_j_text(e,"pivot",piv);}
            cg_j_text(e,"status",st);
            cg_j_text(e,"aId",aid);cg_j_text(e,"bId",bid);
            cg_j_text(e,"aName",j_string(cr,"a"));cg_j_text(e,"bName",j_string(cr,"b"));
            let lbl=kd;
            if m_len(piv) {lbl=piv;}
            cg_j_text(e,"label",lbl);
            j_add(gedges,0,e);
        }
        cidx=cidx+1;
        cr=load64(cr+24);
    }

    // Couplings as purple kinematic edges
    let coup=pc_first(j_get(data,"couplings"));
    while coup {
        let ctype=j_string(coup,"type");
        let mid1="";let mid2="";
        if m_eq(ctype,"gear") {mid1=j_string(coup,"masterMateId");mid2=j_string(coup,"slaveMateId");}
        else {mid1=j_string(coup,"inputMateId");mid2=j_string(coup,"outputMateId");}
        let m1=pc_find(j_get(data,"mates"),mid1);
        let m2=pc_find(j_get(data,"mates"),mid2);
        if m1 && m2 {
            let aid=j_string(j_get(m1,"b"),"instanceId");
            let bid=j_string(j_get(m2,"b"),"instanceId");
            if m_len(aid) && m_len(bid) {
                puppy_mrc_graph_mark_set(used_nodes,aid);puppy_mrc_graph_mark_set(used_nodes,bid);
                puppy_mrc_graph_mark_set(kin_nodes,aid);puppy_mrc_graph_mark_set(kin_nodes,bid);
                let ia=pc_find(instances,aid);let ib=pc_find(instances,bid);
                let anm=aid;if ia && m_len(j_string(ia,"name")) {anm=j_string(ia,"name");}
                let bnm=bid;if ib && m_len(j_string(ib,"name")) {bnm=j_string(ib,"name");}
                let e=j_object();
                cg_j_int(e,"connIndex",-1);
                cg_j_text(e,"name",j_string(coup,"name"));
                cg_j_text(e,"kind","coupling");
                cg_j_text(e,"couplingType",ctype);
                cg_j_text(e,"status","passed");
                cg_j_text(e,"aId",aid);cg_j_text(e,"bId",bid);
                cg_j_text(e,"aName",anm);cg_j_text(e,"bName",bnm);
                cg_j_text(e,"label",m_cat("coupling: ",ctype));
                j_add(gedges,0,e);
            }
        }
        coup=load64(coup+24);
    }

    // Bare revolute mates not backed by a revolute_joint connection
    let rm=pc_first(j_get(data,"mates"));
    while rm {
        if m_eq(j_string(rm,"type"),"revolute") {
            let rmid=j_string(rm,"id");
            let ma=j_string(j_get(rm,"a"),"instanceId");
            let mb=j_string(j_get(rm,"b"),"instanceId");
            let covered=0;
            if mech {
                let mc=pc_first(j_get(mech,"connections"));
                while mc {
                    if (!m_len(asm_id) || m_eq(j_string(mc,"assemblyId"),asm_id)) && m_eq(j_string(mc,"kind"),"revolute_joint") {
                        let cmid=j_string(mc,"mateId");
                        if m_len(cmid) && m_eq(cmid,rmid) {covered=1;}
                        else {
                            let ca=j_string(j_get(mc,"a"),"instanceId");
                            let cb=j_string(j_get(mc,"b"),"instanceId");
                            if (m_eq(ca,ma) && m_eq(cb,mb)) || (m_eq(ca,mb) && m_eq(cb,ma)) {covered=1;}
                        }
                    }
                    mc=load64(mc+24);
                }
            }
            if !covered && m_len(ma) && m_len(mb) {
                puppy_mrc_graph_mark_set(used_nodes,ma);puppy_mrc_graph_mark_set(used_nodes,mb);
                puppy_mrc_graph_mark_set(kin_nodes,ma);puppy_mrc_graph_mark_set(kin_nodes,mb);
                let ia=pc_find(instances,ma);let ib=pc_find(instances,mb);
                let anm=ma;if ia && m_len(j_string(ia,"name")) {anm=j_string(ia,"name");}
                let bnm=mb;if ib && m_len(j_string(ib,"name")) {bnm=j_string(ib,"name");}
                let e=j_object();
                cg_j_int(e,"connIndex",-1);
                let rnm=j_string(rm,"name");if !m_len(rnm) {rnm=rmid;}
                cg_j_text(e,"name",rnm);
                cg_j_text(e,"kind","bare_revolute");
                let bst="warning";if chk_rev {bst="failed";}
                cg_j_text(e,"status",bst);
                cg_j_text(e,"aId",ma);cg_j_text(e,"bId",mb);
                cg_j_text(e,"aName",anm);cg_j_text(e,"bName",bnm);
                cg_j_text(e,"label","unbacked revolute");
                j_add(gedges,0,e);
                if chk_rev {puppy_mrc_graph_mark_set(err_nodes,mb);}
                else {puppy_mrc_graph_mark_set(warn_nodes,mb);}
            }
        }
        rm=load64(rm+24);
    }

    // Mark unsupported/error/warning instances from issues
    let iss=pc_first(issues);
    while iss {
        let sev=j_string(iss,"severity");
        let ina=j_string(iss,"instanceA");let inb=j_string(iss,"instanceB");
        let ic=j_string(iss,"code");
        let iinst=pc_first(instances);
        while iinst {
            let iid=j_string(iinst,"id");
            let inm=j_string(iinst,"name");
            if (m_len(ina) && (m_eq(ina,iid) || m_eq(ina,inm))) || (m_len(inb) && (m_eq(inb,iid) || m_eq(inb,inm))) {
                if m_eq(ic,"unsupported_part") {puppy_mrc_graph_mark_set(used_nodes,iid);}
                if m_eq(sev,"error") {puppy_mrc_graph_mark_set(err_nodes,iid);}
                else {puppy_mrc_graph_mark_set(warn_nodes,iid);}
            }
            iinst=load64(iinst+24);
        }
        iss=load64(iss+24);
    }

    inst=pc_first(instances);
    while inst {
        let iid=j_string(inst,"id");
        let dep=puppy_mrc_graph_depth_get(dmap,iid);
        let is_gnd=j_value(j_get(inst,"grounded"))!=0 || dep==0;
        if is_gnd || puppy_mrc_graph_mark_has(used_nodes,iid) {
            let nm=j_string(inst,"name");if !m_len(nm) {nm=iid;}
            let nd=j_object();
            cg_j_text(nd,"id",iid);
            cg_j_text(nd,"name",nm);
            cg_j_int(nd,"depth",dep);
            j_add(nd,"grounded",j_new(5,is_gnd));
            j_add(nd,"supported",j_new(5,dep>=0));
            j_add(nd,"isKinematic",j_new(5,puppy_mrc_graph_mark_has(kin_nodes,iid)));
            j_add(nd,"hasError",j_new(5,puppy_mrc_graph_mark_has(err_nodes,iid)));
            j_add(nd,"hasWarning",j_new(5,puppy_mrc_graph_mark_has(warn_nodes,iid)));
            j_add(gnodes,0,nd);
        }
        inst=load64(inst+24);
    }
    j_add(g,"nodes",gnodes);
    j_add(g,"edges",gedges);
    return g;
}

fn puppy_mrc_check(project,asm_wanted,sweep_joints,anim_name,samples) {
    let asm=puppy_mrc_find_asm(project,asm_wanted);
    let res=j_object();
    if !asm {
        cg_j_text(res,"status","error");
        cg_j_int(res,"errorCount",1);cg_j_int(res,"warningCount",0);
        cg_j_int(res,"checkedConnections",0);cg_j_int(res,"passedConnections",0);
        cg_j_int(res,"collisionCount",0);
        let issues=j_array();
        puppy_mrc_add_issue(issues,"error","no_assembly","No assembly found for MRC check","","","");
        j_add(res,"issues",issues);
        j_add(res,"connections",j_array());
        j_add(res,"collisions",j_array());
        return res;
    }

    let asm_id=j_string(asm,"id");
    let data=j_get(asm,"data");
    let mech=puppy_mrc_mechanical(project);
    let rules=puppy_mrc_rules(project);
    let seat_tol=puppy_mrc_rule_nm(rules,"seatingToleranceMm",500000);
    let align_tol=puppy_mrc_rule_nm(rules,"alignmentToleranceMm",350000);
    let min_wall=puppy_mrc_rule_nm(rules,"minWallMm",800000);
    let chk_sup=puppy_mrc_rule_bool(rules,"checkSupport",1);
    let chk_phys_contact=puppy_mrc_rule_bool(rules,"checkPhysicalContact",1);
    let max_contact_gap_nm=puppy_mrc_rule_nm(rules,"maxContactGapMm",2000000);
    let chk_bom=puppy_mrc_rule_bool(rules,"checkBom",1);
    let chk_rev=puppy_mrc_rule_bool(rules,"checkRevoluteJoints",0);
    let req_phys=puppy_mrc_rule_bool(rules,"requirePhysicalConnections",0);
    let chk_cables=puppy_mrc_rule_bool(rules,"checkCables",0);
    let min_bend_rule=puppy_mrc_rule_nm(rules,"minCableBendRadiusMm",6000000);
    let tol_col=50000;

    let issues=j_array();
    let conn_rows=j_array();
    let col_rows=j_array();
    let floating_rows=j_array();
    let checked_conns=0;let passed_conns=0;let err_cnt=0;let floating_cnt=0;
    let warn_ptr=m_take(8);store64(warn_ptr,0);
    let col_hits_ptr=m_take(8);store64(col_hits_ptr,0);

    let posed_doc=j_parse(j_encode(project));
    cg_j_set(posed_doc,"selectedPath",pc_item_path_json(j_get(posed_doc,"items"),asm_id));
    let mesh=cad_project_mesh(posed_doc);
    let bodies=puppy_mrc_build_bodies(posed_doc,mesh);
    puppy_cables_ensure_obstacles(project);
    let poses=pc_assembly_poses(data);
    let instances=j_get(data,"instances");

    // 1. Check all declared mechanical connections (MRC-L + MRC-P probes)
    if mech {
        let c=pc_first(j_get(mech,"connections"));
        while c {
            let cid_asm=j_string(c,"assemblyId");
            if !m_len(cid_asm) || m_eq(cid_asm,asm_id) {
                checked_conns=checked_conns+1;
                let cname=j_string(c,"name");
                let ckind=j_string(c,"kind");
                let ea=j_get(c,"a");let eb=j_get(c,"b");
                let ia=pc_find(instances,j_string(ea,"instanceId"));
                let ib=pc_find(instances,j_string(eb,"instanceId"));
                let c_errs=0;
                let na="";let nb="";
                let has_gap=0;let abs_gap_nm=0;let max_gap_nm=seat_tol;
                let hca_cnt=0;let th_lbl="";let r_spec=0;
                let has_cable_dist=0;let cable_dist_nm=0;let cable_arc_nm=0;let cable_bend_nm=0;let cable_taut_nm=0;let cable_ctype="";
                if !ia || !ib {
                    puppy_mrc_add_issue(issues,"error","missing_instance",m_cat(cname,": instance not found"),cname,"","");
                    c_errs=c_errs+1;
                }else {
                    na=j_string(ia,"name");if !m_len(na) {na=j_string(ia,"id");}
                    nb=j_string(ib,"name");if !m_len(nb) {nb=j_string(ib,"id");}
                    let if_a=puppy_mrc_find_iface(mech,j_string(ia,"partId"),j_string(ea,"interface"));
                    let if_b=puppy_mrc_find_iface(mech,j_string(ib,"partId"),j_string(eb,"interface"));
                    if !if_a || !if_b {
                        puppy_mrc_add_issue(issues,"error","missing_interface",m_cat(cname,": referenced mount interface missing"),cname,na,nb);
                        c_errs=c_errs+1;
                    }else if m_eq(ckind,"cable") {
                        let pa=puppy_mrc_pose_for(poses,j_string(ia,"id"));
                        let pb=puppy_mrc_pose_for(poses,j_string(ib,"id"));
                        let dist_ptr=m_take(8);store64(dist_ptr,0);
                        let arc_ptr=m_take(8);store64(arc_ptr,0);
                        let bend_ptr=m_take(8);store64(bend_ptr,0);
                        let taut_ptr=m_take(8);store64(taut_ptr,0);
                        c_errs=c_errs+puppy_mrc_check_cable_conn(data,mech,c,ia,ib,if_a,if_b,pa,pb,poses,bodies,issues,col_rows,cname,na,nb,warn_ptr,col_hits_ptr,min_bend_rule,dist_ptr,arc_ptr,bend_ptr,taut_ptr);
                        has_cable_dist=1;cable_dist_nm=load64(dist_ptr);cable_arc_nm=load64(arc_ptr);cable_bend_nm=load64(bend_ptr);cable_taut_nm=load64(taut_ptr);
                        cable_ctype=j_string(if_a,"connectorType");
                        if !m_len(cable_ctype) {cable_ctype=j_string(if_b,"connectorType");}
                        if !m_len(cable_ctype) {cable_ctype=j_string(c,"connectorType");}
                    }else {
                        let th_a=j_string(if_a,"thread");let th_b=j_string(if_b,"thread");
                        if m_len(th_a) {th_lbl=th_a;} else if m_len(th_b) {th_lbl=th_b;}
                        if m_len(th_a) && m_len(th_b) && !m_eq(th_a,th_b) {
                            puppy_mrc_add_issue(issues,"error","thread_mismatch",
                                m_cat(cname,m_cat(": thread mismatch ",m_cat(th_a,m_cat(" vs ",th_b)))),cname,na,nb);
                            c_errs=c_errs+1;
                        }
                        let ra=j_string(if_a,"role");let rb=j_string(if_b,"role");
                        if (m_eq(ra,"threaded") && m_eq(rb,"threaded")) || (m_eq(ra,"insert") && m_eq(rb,"insert")) {
                            puppy_mrc_add_issue(issues,"error","role_incompatible",
                                m_cat(cname,": both interfaces are threaded/insert without a clearance side"),cname,na,nb);
                            c_errs=c_errs+1;
                        }
                        let hca=cg_j_count(j_get(if_a,"holes"));let hcb=cg_j_count(j_get(if_b,"holes"));
                        hca_cnt=hca;if hcb>hca_cnt {hca_cnt=hcb;}
                        if hca>0 && hcb>0 && hca!=hcb {
                            puppy_mrc_add_issue(issues,"error","hole_count_mismatch",
                                m_cat(cname,m_cat(": hole count mismatch (",m_cat(m_int(hca),m_cat(" vs ",m_cat(m_int(hcb),")"))))),cname,na,nb);
                            c_errs=c_errs+1;
                        }

                        // Physical 3D geometry & mesh probing
                        let pa=puppy_mrc_pose_for(poses,j_string(ia,"id"));
                        let pb=puppy_mrc_pose_for(poses,j_string(ib,"id"));
                        let ba=puppy_mrc_find_body(bodies,j_string(ia,"id"));
                        let bb=puppy_mrc_find_body(bodies,j_string(ib,"id"));
                        let wa=puppy_mrc_world_dir(pa,cg_number(j_get(j_get(if_a,"axis"),"x")),cg_number(j_get(j_get(if_a,"axis"),"y")),cg_number(j_get(j_get(if_a,"axis"),"z")));
                        let wb=puppy_mrc_world_dir(pb,cg_number(j_get(j_get(if_b,"axis"),"x")),cg_number(j_get(j_get(if_b,"axis"),"y")),cg_number(j_get(j_get(if_b,"axis"),"z")));
                        let dot=cg_abs((load64(wa)*load64(wb)+load64(wa+8)*load64(wb+8)+load64(wa+16)*load64(wb+16))/1000000);
                        if dot<985000 {
                            puppy_mrc_add_issue(issues,"error","axis_misaligned",
                                m_cat(cname,m_cat(": mount axes not parallel between ",m_cat(na,m_cat(" and ",nb)))),cname,na,nb);
                            c_errs=c_errs+1;
                        }
                        let oa=puppy_mrc_world_pt(pa,cg_number(j_get(j_get(if_a,"origin"),"x")),cg_number(j_get(j_get(if_a,"origin"),"y")),cg_number(j_get(j_get(if_a,"origin"),"z")));
                        let ob=puppy_mrc_world_pt(pb,cg_number(j_get(j_get(if_b,"origin"),"x")),cg_number(j_get(j_get(if_b,"origin"),"y")),cg_number(j_get(j_get(if_b,"origin"),"z")));
                        let gap_nm=((load64(ob)-load64(oa))*load64(wa)+(load64(ob+8)-load64(oa+8))*load64(wa+8)+(load64(ob+16)-load64(oa+16))*load64(wa+16))/1000000;
                        has_gap=1;abs_gap_nm=cg_abs(gap_nm);
                        let ha=puppy_mrc_world_holes(if_a,pa);
                        let hb=puppy_mrc_world_holes(if_b,pb);
                        if hca>0 && hcb>0 {
                            c_errs=c_errs+puppy_mrc_check_hole_alignment(ha,hb,align_tol,issues,cname,na,nb);
                        }
                        if m_eq(ckind,"revolute_joint") {
                            r_spec=puppy_mrc_resolve_pivot_spec(mech,c);
                            c_errs=c_errs+puppy_mrc_check_revolute_joint(
                                data,mech,asm_id,c,ia,ib,if_a,if_b,pa,pb,ba,bb,ha,hb,
                                gap_nm,min_wall,issues,cname,na,nb,warn_ptr);
                        }else {
                            let max_gap=seat_tol;
                            if j_get(c,"maxGapMm") {max_gap=cg_number(j_get(c,"maxGapMm"));if cg_error {cg_error=0;max_gap=seat_tol;}}
                            max_gap_nm=max_gap;
                            if cg_abs(gap_nm)>max_gap {
                                puppy_mrc_add_issue(issues,"error","seating_gap",
                                    m_cat(cname,m_cat(": seating plane gap exceeds tolerance between ",m_cat(na,m_cat(" and ",nb)))),cname,na,nb);
                                c_errs=c_errs+1;
                            }
                            if m_eq(ckind,"bolted") || m_eq(ckind,"horn_drive") {
                                if (m_eq(ra,"clearance") || m_eq(ra,"thru")) && ba {
                                    c_errs=c_errs+puppy_mrc_probe_host_holes(ba,if_a,pa,ha,min_wall,issues,cname,na,0);
                                }else if (m_eq(ra,"threaded") || m_eq(ra,"insert")) && ba {
                                    c_errs=c_errs+puppy_mrc_probe_target_material(ba,if_a,pa,ha,issues,cname,na);
                                }
                                if (m_eq(rb,"clearance") || m_eq(rb,"thru")) && bb {
                                    c_errs=c_errs+puppy_mrc_probe_host_holes(bb,if_b,pb,hb,min_wall,issues,cname,nb,0);
                                }else if (m_eq(rb,"threaded") || m_eq(rb,"insert")) && bb {
                                    c_errs=c_errs+puppy_mrc_probe_target_material(bb,if_b,pb,hb,issues,cname,nb);
                                }
                            }else if m_eq(ckind,"press_fit") || m_eq(ckind,"bearing_bore") {
                                if m_eq(ra,"bore") && ba {
                                    c_errs=c_errs+puppy_mrc_probe_host_holes(ba,if_a,pa,ha,min_wall,issues,cname,na,1);
                                }
                                if m_eq(rb,"bore") && bb {
                                    c_errs=c_errs+puppy_mrc_probe_host_holes(bb,if_b,pb,hb,min_wall,issues,cname,nb,1);
                                }
                            }
                        }
                    }
                }
                if c_errs==0 {passed_conns=passed_conns+1;}
                err_cnt=err_cnt+c_errs;
                let crow=j_object();
                cg_j_text(crow,"id",j_string(c,"id"));
                cg_j_text(crow,"name",cname);cg_j_text(crow,"kind",ckind);
                if m_len(j_string(c,"pivot")) {cg_j_text(crow,"pivot",j_string(c,"pivot"));}
                cg_j_text(crow,"a",na);cg_j_text(crow,"b",nb);
                cg_j_text(crow,"aId",j_string(ea,"instanceId"));
                cg_j_text(crow,"bId",j_string(eb,"instanceId"));
                cg_j_text(crow,"interfaceA",j_string(ea,"interface"));
                cg_j_text(crow,"interfaceB",j_string(eb,"interface"));
                if has_gap {j_add(crow,"gapMm",cg_json_number(abs_gap_nm));}
                if hca_cnt>0 {cg_j_int(crow,"holeCount",hca_cnt);}
                if m_len(th_lbl) {cg_j_text(crow,"thread",th_lbl);}
                if m_len(j_string(c,"fastener")) {cg_j_text(crow,"fastener",j_string(c,"fastener"));}
                if m_eq(ckind,"cable") {
                    if has_cable_dist {j_add(crow,"distanceMm",cg_json_number(cable_dist_nm));}
                    if cable_arc_nm>0 {j_add(crow,"arcLengthMm",cg_json_number(cable_arc_nm));}
                    if cable_taut_nm>0 {j_add(crow,"tautLengthMm",cg_json_number(cable_taut_nm));}
                    if cable_bend_nm>0 {j_add(crow,"minBendRadiusMm",cg_json_number(cable_bend_nm));}
                    let phys_l=0;
                    if j_get(c,"lengthMm") {
                        phys_l=cg_number(j_get(c,"lengthMm"));
                        if !cg_error && phys_l>0 {j_add(crow,"lengthMm",cg_json_number(phys_l));} else {phys_l=0;}
                        cg_error=0;
                    }
                    let ml=0;
                    if j_get(c,"maxLengthMm") {
                        ml=cg_number(j_get(c,"maxLengthMm"));
                        if !cg_error && ml>0 {j_add(crow,"maxLengthMm",cg_json_number(ml));} else {ml=0;}
                        cg_error=0;
                    }
                    if phys_l>0 && cable_taut_nm>0 {
                        j_add(crow,"slackMm",cg_json_number(phys_l-cable_taut_nm));
                    }else if ml>0 && cable_arc_nm>0 {
                        j_add(crow,"slackMm",cg_json_number(ml-cable_arc_nm));
                    }
                    if m_len(cable_ctype) {cg_j_text(crow,"connectorType",cable_ctype);}
                    if j_value(j_get(c,"flex")) {j_add(crow,"flex",j_new(5,1));}
                    if j_value(j_get(c,"ribbon")) {j_add(crow,"ribbon",j_new(5,1));}
                }else if r_spec {
                    puppy_mrc_apply_spec_overrides(crow,r_spec);
                }else {
                    j_add(crow,"maxGapMm",cg_json_number(max_gap_nm));
                }
                let cstat="passed";if c_errs>0 {cstat="failed";}
                cg_j_text(crow,"status",cstat);
                cg_j_int(crow,"errorCount",c_errs);
                j_add(conn_rows,0,crow);
            }
            c=load64(c+24);
        }
    }

    // 2. Support graph, revolute coverage, BOM hardware cross-check & plug_approach keepouts
    let warn_cnt=load64(warn_ptr);
    if chk_sup {err_cnt=err_cnt+puppy_mrc_check_support(data,mech,asm_id,req_phys,issues);}
    if chk_rev {err_cnt=err_cnt+puppy_mrc_check_revolute_coverage(data,mech,asm_id,issues);}
    if chk_cables {err_cnt=err_cnt+puppy_mrc_check_cable_ports(data,mech,asm_id,issues);}
    if chk_bom {warn_cnt=warn_cnt+puppy_mrc_check_bom_fasteners(project,mech,asm_id,issues);}
    if mech && bodies {
        let kf=pc_first(j_get(mech,"interfaces"));
        while kf {
            let kk=j_string(kf,"kind");
            if (m_eq(kk,"plug_approach") || m_eq(kk,"keepout") || m_eq(kk,"cable_port")) && j_get(kf,"size") {
                let sz=puppy_mrc_parse_vec_any(j_get(kf,"size"),0,0,0);
                if sz {
                    let hw=load64(sz)/2;let hh=load64(sz+8)/2;let dep=load64(sz+16);
                    let fpid=j_string(kf,"partId");
                    let inst=pc_first(j_get(data,"instances"));
                    while inst {
                        if m_eq(j_string(inst,"partId"),fpid) {
                            let iid=j_string(inst,"id");
                            let iname=j_string(inst,"name");if !m_len(iname) {iname=iid;}
                            let pose=puppy_mrc_pose_for(poses,iid);
                            let orig=puppy_mrc_world_pt(pose,cg_number(j_get(j_get(kf,"origin"),"x")),cg_number(j_get(j_get(kf,"origin"),"y")),cg_number(j_get(j_get(kf,"origin"),"z")));
                            let ax=puppy_mrc_world_dir(pose,cg_number(j_get(j_get(kf,"axis"),"x")),cg_number(j_get(j_get(kf,"axis"),"y")),cg_number(j_get(j_get(kf,"axis"),"z")));
                            let ux=puppy_mrc_world_dir(pose,cg_number(j_get(j_get(kf,"uAxis"),"x")),cg_number(j_get(j_get(kf,"uAxis"),"y")),cg_number(j_get(j_get(kf,"uAxis"),"z")));
                            let vx=puppy_mrc_cross_1e6(load64(ax),load64(ax+8),load64(ax+16),load64(ux),load64(ux+8),load64(ux+16));
                            if !vx {vx=cg_v(0,1000000,0);}
                            // 8 corners of keepout prism
                            let pts=alloc(8*24);
                            let ci=0;
                            while ci<8 {
                                let su=-1;if ci&1 {su=1;}
                                let sv=-1;if ci&2 {sv=1;}
                                let sd=500000;if ci&4 {sd=dep;}
                                let px=load64(orig)+(load64(ux)*(su*hw)+load64(vx)*(sv*hh)+load64(ax)*sd)/1000000;
                                let py=load64(orig+8)+(load64(ux+8)*(su*hw)+load64(vx+8)*(sv*hh)+load64(ax+8)*sd)/1000000;
                                let pz=load64(orig+16)+(load64(ux+16)*(su*hw)+load64(vx+16)*(sv*hh)+load64(ax+16)*sd)/1000000;
                                store64(pts+ci*24,px);store64(pts+ci*24+8,py);store64(pts+ci*24+16,pz);
                                ci=ci+1;
                            }
                            let kt=alloc(12*144);
                            let td=cg_array();
                            cg_push(td,0);cg_push(td,2);cg_push(td,3);cg_push(td,0);cg_push(td,3);cg_push(td,1);
                            cg_push(td,4);cg_push(td,5);cg_push(td,7);cg_push(td,4);cg_push(td,7);cg_push(td,6);
                            cg_push(td,0);cg_push(td,1);cg_push(td,5);cg_push(td,0);cg_push(td,5);cg_push(td,4);
                            cg_push(td,2);cg_push(td,6);cg_push(td,7);cg_push(td,2);cg_push(td,7);cg_push(td,3);
                            cg_push(td,0);cg_push(td,4);cg_push(td,6);cg_push(td,0);cg_push(td,6);cg_push(td,2);
                            cg_push(td,1);cg_push(td,3);cg_push(td,7);cg_push(td,1);cg_push(td,7);cg_push(td,5);
                            let ti=0;
                            let kminx=1000000000000;let kminy=1000000000000;let kminz=1000000000000;
                            let kmaxx=-1000000000000;let kmaxy=-1000000000000;let kmaxz=-1000000000000;
                            ci=0;
                            while ci<8 {
                                let x=load64(pts+ci*24);let y=load64(pts+ci*24+8);let z=load64(pts+ci*24+16);
                                if x<kminx {kminx=x;}if x>kmaxx {kmaxx=x;}
                                if y<kminy {kminy=y;}if y>kmaxy {kmaxy=y;}
                                if z<kminz {kminz=z;}if z>kmaxz {kmaxz=z;}
                                ci=ci+1;
                            }
                            while ti<12 {
                                let i0=cg_at(td,ti*3);let i1=cg_at(td,ti*3+1);let i2=cg_at(td,ti*3+2);
                                let p0=pts+i0*24;let p1=pts+i1*24;let p2=pts+i2*24;
                                puppy_col_store_tri(kt+ti*144,
                                    load64(p0),load64(p0+8),load64(p0+16),
                                    load64(p1),load64(p1+8),load64(p1+16),
                                    load64(p2),load64(p2+8),load64(p2+16));
                                ti=ti+1;
                            }
                            let kbvh=alloc(24*64);let next_ptr=m_take(8);store64(next_ptr,0);
                            let kroot=puppy_col_bvh_build(kt,0,12,kbvh,next_ptr,0);
                            let bi=0;let bn=cg_count(bodies);
                            while bi<bn {
                                let bb=cg_at(bodies,bi);
                                let bid=load64(bb);
                                if !m_eq(bid,iid) && load64(bb+56)
                                    && !puppy_mrc_pair_allow_overlap(mech,asm_id,iid,bid)
                                    && !puppy_mrc_cable_exempts_body(mech,asm_id,iid,j_string(kf,"name"),bid) {
                                    if puppy_col_mesh_pair_overlap(kt,kbvh,kroot,kminx,kminy,kminz,kmaxx,kmaxy,kmaxz,
                                        load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),0) {
                                        let bnm=load64(bb+8);if !m_len(bnm) {bnm=bid;}
                                        puppy_mrc_add_issue(issues,"error","plug_approach_blocked",
                                            m_cat(iname,m_cat(" plug approach '",m_cat(j_string(kf,"name"),m_cat("' blocked by ",bnm)))),
                                            j_string(kf,"name"),iname,bnm);
                                        err_cnt=err_cnt+1;
                                    }
                                }
                                bi=bi+1;
                            }
                            syscall(11,kbvh,24*64,0,0,0,0);
                            syscall(11,kt,12*144,0,0,0,0);
                            syscall(11,pts,8*24,0,0,0,0);
                        }
                        inst=load64(inst+24);
                    }
                }
            }
            kf=load64(kf+24);
        }
    }

    // 3. Exact BVH mesh collisions in static pose
    let checked_pairs=0;let col_hits=load64(col_hits_ptr);
    if bodies {
        let nbod=cg_count(bodies);let bi=0;
        while bi<nbod {
            let ba=cg_at(bodies,bi);
            if load64(ba+56) {
                let bj=bi+1;
                while bj<nbod {
                    let bb=cg_at(bodies,bj);
                    if load64(bb+56) && !puppy_mrc_pair_allow_overlap(mech,asm_id,load64(ba),load64(bb)) {
                        checked_pairs=checked_pairs+1;
                        if puppy_col_mesh_pair_overlap(
                            load64(ba+16),load64(ba+32),load64(ba+48),load64(ba+64),load64(ba+72),load64(ba+80),load64(ba+88),load64(ba+96),load64(ba+104),
                            load64(bb+16),load64(bb+32),load64(bb+48),load64(bb+64),load64(bb+72),load64(bb+80),load64(bb+88),load64(bb+96),load64(bb+104),
                            tol_col) {
                            let ina=load64(ba+8);let inb=load64(bb+8);
                            let ovec=m_take(24);
                            let ov_nm=puppy_mrc_aabb_overlap_nm(ba,bb,ovec);
                            let obox=j_array();
                            j_add(obox,0,cg_json_number(load64(ovec)));
                            j_add(obox,0,cg_json_number(load64(ovec+8)));
                            j_add(obox,0,cg_json_number(load64(ovec+16)));
                            let iss=puppy_mrc_add_issue(issues,"error","mesh_collision",
                                m_cat("3D mesh collision (static): ",m_cat(ina,m_cat(" intersects ",m_cat(inb,m_cat(" (overlap ",m_cat(puppy_mrc_fmt_mm(ov_nm)," mm)")))))),"",ina,inb);
                            j_add(iss,"overlapMm",cg_json_number(ov_nm));
                            j_add(iss,"overlapBoxMm",obox);
                            let cr=j_object();
                            cg_j_text(cr,"pose","static");cg_j_text(cr,"instanceA",ina);cg_j_text(cr,"instanceB",inb);
                            j_add(cr,"overlapMm",cg_json_number(ov_nm));
                            j_add(cr,"overlapBoxMm",j_parse(j_encode(obox)));
                            j_add(col_rows,0,cr);
                            col_hits=col_hits+1;err_cnt=err_cnt+1;
                        }
                    }
                    bj=bj+1;
                }
            }
            bi=bi+1;
        }
        if chk_sup && chk_phys_contact {
            floating_cnt=puppy_mrc_check_physical_contact(data,bodies,max_contact_gap_nm,issues,floating_rows);
            err_cnt=err_cnt+floating_cnt;
        }
    }

    // 4. Optional joint-limit sweep across all limited revolute/prismatic mates
    let sweep=cg_v(0,0,cg_v(bodies,poses,0));let source=0;
    if sweep_joints || (anim_name && m_len(anim_name)) {source=j_encode(data);}
    if sweep_joints {
        let jsamp=samples;if jsamp<2 {jsamp=5;}if jsamp>9 {jsamp=9;}
        let mate=pc_first(j_get(data,"mates"));
        let lim=m_take(16);
        while mate {
            let mtype=j_string(mate,"type");
            if (m_eq(mtype,"revolute") || m_eq(mtype,"prismatic")) && puppy_motion_mate_limits(mate,lim) {
                let lo=load64(lim);let hi=load64(lim+8);
                let mid=j_string(mate,"id");let mname=j_string(mate,"name");if !m_len(mname) {mname=mid;}
                let s=0;
                while s<jsamp {
                    let parent=m_state();m_fresh();cg_begin();
                    let ang=lo+(hi-lo)*s/(jsamp-1);
                    let frame=j_parse(source);
                    if !puppy_mrc_joint_sample(frame,mid,ang) {frame=0;}
                    let lbl=m_cat(mname,m_cat("@",j_encode(cg_json_number(ang))));
                    err_cnt=err_cnt+puppy_mrc_finish_sample(parent,frame,mech,asm_id,tol_col,lbl,issues,col_rows,sweep);
                    s=s+1;
                }
            }
            mate=load64(mate+24);
        }
    }

    // 5. Optional animation clip BVH sweep
    if anim_name && m_len(anim_name) {
        let clip=puppy_motion_find_clip(data,anim_name);
        if !clip {
            puppy_mrc_add_issue(issues,"error","animation_not_found",m_cat("Animation not found: ",anim_name),"","","");
            err_cnt=err_cnt+1;
        }else {
            let asamp=samples;if asamp<2 {asamp=8;}if asamp>16 {asamp=16;}
            let dur=puppy_motion_num_ms(clip,"durationMs");if dur<=0 {dur=1000;}
            let s=0;
            while s<asamp {
                let parent=m_state();m_fresh();cg_begin();
                let t_ms=(s*dur)/(asamp-1);
                let frame=j_parse(source);
                if !puppy_motion_eval_tracks(frame,clip,t_ms,puppy_motion_limits_on) {frame=0;}
                let lbl=m_cat(anim_name,m_cat("@",m_cat(m_int(t_ms),"ms")));
                err_cnt=err_cnt+puppy_mrc_finish_sample(parent,frame,mech,asm_id,tol_col,lbl,issues,col_rows,sweep);
                s=s+1;
            }
        }
    }

    puppy_mrc_free_bodies(bodies);
    col_hits=col_hits+load64(sweep);
    if sweep_joints || (anim_name && m_len(anim_name)) {cg_j_int(res,"sweepSamples",load64(sweep+8));}
    let status="passed";if err_cnt>0 {status="failed";}
    cg_j_text(res,"status",status);
    cg_j_int(res,"errorCount",err_cnt);
    cg_j_int(res,"warningCount",warn_cnt);
    cg_j_int(res,"checkedConnections",checked_conns);
    cg_j_int(res,"passedConnections",passed_conns);
    cg_j_int(res,"checkedPairs",checked_pairs);
    cg_j_int(res,"collisionCount",col_hits);
    cg_j_int(res,"floatingCount",floating_cnt);
    j_add(res,"issues",issues);
    j_add(res,"connections",conn_rows);
    j_add(res,"collisions",col_rows);
    j_add(res,"floating",floating_rows);
    j_add(res,"rules",j_parse(j_encode(rules)));
    j_add(res,"jointTypes",puppy_mrc_collect_joint_types(mech));
    j_add(res,"graph",puppy_mrc_build_graph(data,mech,asm_id,conn_rows,issues,chk_rev,req_phys));
    return res;
}

// --- MRC Panel Lifecycle ---
fn puppy_mrc_available(project) {
    return puppy_bom_available(project);
}

fn puppy_mrc_refresh(project,sweep_joints) {
    let r=puppy_mrc_check(project,"",sweep_joints,"",5);
    if puppy_mrc_last_report {puppy_drop(puppy_mrc_last_report);}
    puppy_mrc_last_report=puppy_snapshot(j_encode(r));
    puppy_mrc_last_sweep=sweep_joints;
    puppy_mrc_dirty=1;
    return r;
}

fn puppy_mrc_open_view(project,flt,sweep_joints) {
    if !puppy_mrc_available(project) {return 0;}
    puppy_mrc_open=1;
    puppy_mrc_filter=flt;
    puppy_bom_open=0;puppy_sch_open=0;puppy_netlist_open=0;puppy_pcb_open=0;puppy_pcb3d_cam_leave();
    puppy_mrc_sel_idx=0;puppy_mrc_scroll=0;
    puppy_mrc_graph_sel_kind=0;puppy_mrc_graph_sel_idx=0;
    puppy_mrc_refresh(project,sweep_joints);
    puppy_mrc_dirty=1;
    puppy_toolbar_dirty=1;
    return puppy_title(project,"MRC opened");
}

fn puppy_mrc_toggle(project) {
    if !puppy_mrc_available(project) {return 0;}
    if puppy_mrc_open {
        puppy_mrc_open=0;puppy_mrc_dirty=1;puppy_toolbar_dirty=1;
        return puppy_title(project,"MRC closed");
    }
    return puppy_mrc_open_view(project,puppy_mrc_filter,0);
}

fn puppy_mrc_overlay_clear() {
    puppy_mrc_overlay_on=0;
    if puppy_mrc_overlay_collide {puppy_drop(puppy_mrc_overlay_collide);puppy_mrc_overlay_collide=0;}
    if puppy_mrc_overlay_float {puppy_drop(puppy_mrc_overlay_float);puppy_mrc_overlay_float=0;}
    return 1;
}

fn puppy_mrc_overlay_apply(project) {
    puppy_mrc_overlay_clear();
    if !project {return 0;}
    let rep=puppy_mrc_check(project,"",0,"",5);
    if !rep {return 0;}
    let cols=j_array();
    let cr=pc_first(j_get(rep,"collisions"));
    while cr {
        j_add(cols,0,j_new(2,j_string(cr,"instanceA")));
        j_add(cols,0,j_new(2,j_string(cr,"instanceB")));
        cr=load64(cr+24);
    }
    let flts=j_array();
    let fr=pc_first(j_get(rep,"floating"));
    while fr {
        j_add(flts,0,j_new(2,j_string(fr,"instance")));
        fr=load64(fr+24);
    }
    puppy_mrc_overlay_collide=puppy_snapshot(j_encode(cols));
    puppy_mrc_overlay_float=puppy_snapshot(j_encode(flts));
    puppy_mrc_overlay_on=1;
    return rep;
}

fn puppy_mrc_overlay_status(inst_id,inst_name) {
    if !puppy_mrc_overlay_on {return 0;}
    let st=0;
    let qnm=m_cat("\"",m_cat(inst_name,"\""));
    let qid=m_cat("\"",m_cat(inst_id,"\""));
    if puppy_mrc_overlay_collide {
        let hay=puppy_mrc_overlay_collide+24;
        if (m_len(inst_name) && puppy_mrc_str_has(hay,qnm)) || (m_len(inst_id) && puppy_mrc_str_has(hay,qid)) {st=st|1;}
    }
    if puppy_mrc_overlay_float {
        let hay=puppy_mrc_overlay_float+24;
        if (m_len(inst_name) && puppy_mrc_str_has(hay,qnm)) || (m_len(inst_id) && puppy_mrc_str_has(hay,qid)) {st=st|2;}
    }
    return st;
}
