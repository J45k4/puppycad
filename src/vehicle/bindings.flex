import "profile.flex";

// A vehicle study overlays a solved assembly without editing ordinary mates.
// A binding names a subtree root by stable occurrence ID. A nearer explicit
// binding takes precedence (e.g. spindle -> rotor -> wheel -> tire).
global VB_ID=0;
global VB_REST=8;
global VB_PARENT=16;
global VB_ROLE=24;
global VB_CORNER=32;
global VB_BYTES=40;

global VR_BODY=1;
global VR_ARM=2;
global VR_UPRIGHT=3;
global VR_WHEEL=4;
global VR_TIRE=5;
global VR_LOWER=6;
global VR_UPPER=7;
global VR_COIL=8;
global VR_BOOT=9;
global VR_STOP=10;
global VR_TIE=11;
global VR_CRANK=12;
global VR_SHAFT=13;
global VR_OUTPUT=14;
global VR_LINK=15;
global VR_EYE=16;
global VR_BAR=17;
global VR_HANDWHEEL=18;
global VR_EPS_INPUT=19;
global VR_EPS_COLUMN=20;
global VR_EPS_ROTOR=21;
global VR_COUNT=22;

fn veh_role_name(role) {
    if role==VR_ARM {return "arm";}
    if role==VR_UPRIGHT {return "upright";}
    if role==VR_WHEEL {return "wheel";}
    if role==VR_TIRE {return "tire";}
    if role==VR_LOWER {return "lowerDamper";}
    if role==VR_UPPER {return "upperDamper";}
    if role==VR_COIL {return "coil";}
    if role==VR_BOOT {return "boot";}
    if role==VR_STOP {return "bumpStop";}
    if role==VR_TIE {return "tie";}
    if role==VR_CRANK {return "crank";}
    if role==VR_SHAFT {return "halfShaft";}
    if role==VR_OUTPUT {return "takeoff";}
    if role==VR_LINK {return "dropLink";}
    if role==VR_EYE {return "barEye";}
    if role==VR_BAR {return "antiRollBar";}
    if role==VR_HANDWHEEL {return "handwheel";}
    if role==VR_EPS_INPUT {return "epsInput";}
    if role==VR_EPS_COLUMN {return "epsOutput";}
    if role==VR_EPS_ROTOR {return "epsRotor";}
    return "body";
}
fn veh_role(name) {
    let i=1;
    while i<VR_COUNT {if m_eq(name,veh_role_name(i)) {return i;}i=i+1;}
    return 0;
}
fn veh_binding(v,i) {return load64(v+VE_BINDINGS)+i*VB_BYTES;}
fn veh_nm(x) {return f64_to_i64_round(f64_mul(x,f64_from_i64(1000000000)));}
fn veh_nm3(p) {return cg_v(veh_nm(load64(p)),veh_nm(load64(p+8)),veh_nm(load64(p+16)));}
fn veh_point_m(p) {return veh_xyz(cad_f64_frac(load64(p),1000000000),cad_f64_frac(load64(p+8),1000000000),cad_f64_frac(load64(p+16),1000000000));}
fn veh_installed(pose,local) {return veh_point_m(ca_point(pose,veh_nm3(local)));}

// Check the authored datum on the first instance of each named role. A
// changed mate must not leave the solver silently running the old geometry.
fn veh_check_datum(v,i,rec,local,target) {
    let actual=veh_add(veh_installed(load64(rec+VB_REST),local),v+VE_ORIGIN);
    let error=veh_length(veh_sub(actual,veh_mirror(i,target)));
    store64(v+VE_ANCHORS,load64(v+VE_ANCHORS)+1);
    veh_peak(v+VE_ANCHOR_ERROR,error);
    if f64_gt(error,cad_f64_frac(5,100000)) {
        return cg_fail(m_cat(m_cat(veh_id(i)," assembly hardpoint differs from the vehicle profile on "),load64(rec)));
    }
    return 1;
}
fn veh_check_anchor(v,i,roots,role,local,target) {
    let rec=load64(roots+role*8);
    if !rec {return cg_fail(m_cat("Missing vehicle binding for ",veh_role_name(role)));}
    return veh_check_datum(v,i,rec,local,target);
}
// A support face is fixed to the body. Its local +Z normal must still
// point up and the projection of the bar centre onto its top plane must
// agree with the installed datum. Detailed contours are checked separately.
fn veh_check_frame(v,i,index,all) {
    let a=veh_axle(v,i);let id=load64(a+VA_FRAME_ID);
    if !id {return 1;}
    let b=pc_pose_find(index,all,id);
    if !b || load64(b+VB_ROLE)!=VR_BODY {return cg_fail("Stabilizer support requires a body-fixed frame");}
    let pose=load64(b+VB_REST);
    if load64(pose+16) || load64(pose+40) || load64(pose+64)!=1000000 {
        return cg_fail("Stabilizer support must have an upward horizontal face");
    }
    store64(a+VA_FRAME_SLOT,(b-load64(v+VE_BINDINGS))/VB_BYTES+1);
    let p=veh_sub(a+VA_BAR,veh_xyz(0,0,load64(a+VA_PLANE_HEIGHT)));
    return veh_check_datum(v,i,b,a+VA_FRAME_LOCAL,p);
}
fn veh_check_roots(v,i,roots) {
    let profile=load64(v+VE_PROFILE);let a=veh_axle(v,i);
    let local=m_take(24);
    if !load64(v+VE_SECTION) {
        if !veh_point(profile,"tireCenterLocalMm",local) || !veh_check_anchor(v,i,roots,VR_TIRE,local,a+VA_X) {return 0;}
    }else if !load64(roots+VR_LOWER*8) || !load64(roots+VR_UPPER*8) {
        return cg_fail("Damper detail requires lowerDamper and upperDamper bindings");
    }
    let axle="front";if i>=2 {axle="rear";}
    let anchors=j_get(j_get(profile,axle),"anchors");
    if anchors && j_kind(anchors)!=3 {return cg_fail("Expected an array of suspension anchors");}
    let anchor=pc_first(anchors);
    while anchor {
        let role=veh_role(j_string(anchor,"role"));let key=j_string(anchor,"point");
        let p=0;
        if m_eq(key,"wheelMm") {p=a+VA_X;}
        if m_eq(key,"pivotMm") {p=a+VA_PIVOT;}
        if m_eq(key,"lowerMm") {p=a+VA_LOWER;}
        if m_eq(key,"topMm") {p=a+VA_TOP;}
        if m_eq(key,"crankMm") && i<2 {p=a+VA_CRANK;}
        if m_eq(key,"innerTieMm") && i<2 {p=veh_add(a+VA_CRANK,a+VA_CRANK_ARM);}
        if m_eq(key,"outerTieMm") && i<2 {p=veh_add(a+VA_LOWER,a+VA_ROD);}
        if load64(a+VA_HAS_BAR) {
            if m_eq(key,"barCenterMm") {p=a+VA_BAR;}
            if m_eq(key,"barEyeMm") {p=a+VA_EYE;}
            if m_eq(key,"linkTopMm") {p=a+VA_LINK;}
        }
        if i<2 && (m_eq(key,"armEdgeMm") || m_eq(key,"leverEdgeMm") || m_eq(key,"linkEdgeMm")) {
            let end=veh_size(anchor,0,"endpoint",0,0,1);
            let map=load64(a+VA_WISH);
            if map {
                let edge=VW_ARM;
                if m_eq(key,"leverEdgeMm") {edge=VW_LEVER;}
                if m_eq(key,"linkEdgeMm") {edge=VW_LINK;}
                p=map+edge+end*24;
            }else {
                // A sensitivity run can disable contact. The installed
                // edge datums must still agree with the saved profile.
                let bar=j_get(j_get(profile,"front"),"stabilizer");
                let edge=m_take(48);
                if !veh_read_edge(j_get(bar,"wishbone"),key,edge) {return 0;}
                p=edge+end*24;
            }
        }
        if !p || !role {return cg_fail("Unknown suspension anchor point or role");}
        let field="localMm";if (i&1) && j_get(anchor,"rightLocalMm") {field="rightLocalMm";}
        if !veh_point(anchor,field,local) || !veh_check_anchor(v,i,roots,role,local,p) {return 0;}
        anchor=load64(anchor+24);
    }
    return 1;
}
fn veh_bind_groups(v,i,groups,index,all) {
    if j_kind(groups)!=4 {return cg_fail(m_cat("Missing vehicle bindings for ",veh_id(i)));}
    let roots=veh_zero(VR_COUNT*8);
    let group=load64(groups+16);
    while group {
        let name=load64(group+32);let role=veh_role(name);
        if !role || (i<2 && (role==VR_SHAFT || role==VR_OUTPUT))
            || (i>=2 && (role==VR_TIE || role==VR_CRANK)) || ((i&1) && role==VR_BAR) {
            return cg_fail(m_cat("Unknown or incompatible vehicle role ",name));
        }
        let id=pc_first(group);
        if !id {return cg_fail(m_cat("Empty vehicle binding for ",name));}
        if role==VR_HANDWHEEL && (i || load64(id+24) || load64(v+VE_HANDWHEEL) || load64(v+VE_SECTION)) {
            return cg_fail("Bind one handwheel root under FL on a complete vehicle");
        }
        let frame_slot=0;
        if role==VR_HANDWHEEL {frame_slot=VE_HANDWHEEL;}
        if role==VR_EPS_INPUT {frame_slot=VE_EPS_INPUT;}
        if role==VR_EPS_COLUMN {frame_slot=VE_EPS_COLUMN;}
        if role==VR_EPS_ROTOR {frame_slot=VE_EPS_ROTOR;}
        if role>=VR_EPS_INPUT && (i || load64(id+24) || load64(v+frame_slot) || load64(v+VE_SECTION) || !load64(v+VE_EPS_RATIO)) {
            return cg_fail("Bind one of each EPS root under FL on a complete vehicle with an eps profile");
        }
        while id {
            if j_kind(id)!=2 {return cg_fail("Vehicle bindings require instance IDs");}
            let b=pc_pose_find(index,all,j_value(id));
            if !b {return cg_fail(m_cat("Missing vehicle instance ",j_value(id)));}
            if load64(b+VB_ROLE) {return cg_fail(m_cat("Duplicate vehicle binding for ",j_value(id)));}
            store64(b+VB_ROLE,role);store64(b+VB_CORNER,i);
            if frame_slot {
                // The scene can outlive the editor's rest-pose arena.
                let frame=m_take(96);m_copy(frame,load64(b+VB_REST),96);
                store64(v+frame_slot,frame);
            }
            if !load64(roots+role*8) {store64(roots+role*8,b);}
            id=load64(id+24);
        }
        group=load64(group+24);
    }
    if !i && (load64(v+VE_EPS_INPUT) || load64(v+VE_EPS_COLUMN) || load64(v+VE_EPS_ROTOR))
        && (!load64(v+VE_EPS_INPUT) || !load64(v+VE_EPS_COLUMN) || !load64(v+VE_EPS_ROTOR)) {
        return cg_fail("Install epsInput, epsOutput and epsRotor together");
    }
    if (load64(roots+VR_LINK*8) || load64(roots+VR_EYE*8) || load64(roots+VR_BAR*8))
        && !load64(veh_axle(v,i)+VA_HAS_BAR) {return cg_fail("Stabilizer bindings require bar and drop link hardpoints");}
    // Both arms belong to a single bar occurrence on the left. The right
    // anchor uses the opposite local end of that same installed part.
    if (i&1) && load64(veh_axle(v,i)+VA_HAS_BAR) {
        let j=0;
        while j<load64(v+VE_COUNT) && !load64(roots+VR_BAR*8) {
            let b=veh_binding(v,j);
            if load64(b+VB_CORNER)==i-1 && load64(b+VB_ROLE)==VR_BAR {store64(roots+VR_BAR*8,b);}
            j=j+1;
        }
    }
    if !load64(v+VE_SECTION) && load64(roots+VR_BAR*8) && load64(roots+VR_LINK*8) {
        store64(v+VE_INSPECT,load64(v+VE_INSPECT)|(1<<i));
    }
    return veh_check_roots(v,i,roots);
}
fn veh_bind(v,data,rows) {
    if !rows || !cg_count(rows) || cg_error {return cg_fail("No solved assembly for vehicle dynamics");}
    let profile=load64(v+VE_PROFILE);
    let groups=j_get(profile,"bindings");
    if j_kind(groups)!=4 {return cg_fail("Vehicle profile requires instance bindings");}
    let n=cg_count(rows);let all=cg_array();let index=pc_pose_index(n);
    store64(v+VE_BINDINGS,veh_zero(n*VB_BYTES));store64(v+VE_COUNT,n);
    let j=0;
    while j<n {
        let base=cg_at(rows,j);let b=veh_binding(v,j);
        store64(b+VB_ID,load64(base));store64(b+VB_REST,load64(base+24));
        cg_push(all,b);j=j+1;
    }
    let mate=pc_first(j_get(data,"mates"));
    while mate {
        if !j_value(j_get(mate,"suppressed")) {
            let from=j_string(j_get(mate,"a"),"instanceId");
            if m_len(from) {
                let b=pc_pose_find(index,all,j_string(j_get(mate,"b"),"instanceId"));
                if b {store64(b+VB_PARENT,pc_pose_find(index,all,from));}
            }
        }
        mate=load64(mate+24);
    }
    let section=j_string(profile,"sectionCorner");let i=0;
    if m_len(section) {
        while i<4 && !m_eq(veh_id(i),section) {i=i+1;}
        if i==4 {return cg_fail("Unknown damper section corner");}
        if !veh_point(profile,"sectionOriginMm",v+VE_ORIGIN) {return 0;}
        store64(v+VE_SECTION,i+1);
    }
    let k=0;
    while i<4 {
        if !veh_bind_groups(v,i,j_get(groups,veh_id(i)),index,all) {return 0;}
        k=k+1;i=i+1;if m_len(section) {i=4;}
    }
    let obj=load64(groups+16);while obj {obj=load64(obj+24);k=k-1;}
    if k!=0 {return cg_fail("Unexpected vehicle binding corner");}
    j=0;
    while j<n {
        let b=veh_binding(v,j);let owner=b;let depth=0;
        while owner && !load64(owner+VB_ROLE) {
            owner=load64(owner+VB_PARENT);depth=depth+1;
            if depth>n {return cg_fail("Cyclic vehicle binding");}
        }
        if owner {
            store64(b+VB_ROLE,load64(owner+VB_ROLE));store64(b+VB_CORNER,load64(owner+VB_CORNER));
        }else {store64(b+VB_ROLE,VR_BODY);}
        if load64(b+VB_ROLE)!=VR_BODY {store64(v+VE_MOVING,load64(v+VE_MOVING)+1);}
        j=j+1;
    }
    return veh_check_frame(v,0,index,all) && veh_check_frame(v,2,index,all) && !cg_error;
}
