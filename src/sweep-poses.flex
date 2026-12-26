import "cad/project-assembly.flex";

fn puppy_motion_pose_eq(pa,pb) {
    if !pa || !pb {return 0;}
    let k=0;
    while k<12 {
        if load64(pa+k*8)!=load64(pb+k*8) {return 0;}
        k=k+1;
    }
    return 1;
}

// A clip can drive one branch while unrelated free joints stay at rest.
// Propagate only fixed and driven links from ground. A passive branch can
// retain its already solved poses only if neither connector was edited,
// each grounded endpoint is exactly stationary and nothing in the branch
// is driven. All other cases need the full free-mate solve.
fn puppy_sweep_parked(data,initial,edited) {
    if !initial || !cg_count(initial) || cg_error {return 0;}
    // Most clips completely prescribe the assembly, including nominally
    // passive hinges. Leave that common case on the regular solver.
    let mate=pc_first(j_get(data,"mates"));let passive=0;
    while mate && !passive {
        let kind=j_string(mate,"type");
        if !m_eq(kind,"fasten") && !(m_eq(kind,"revolute") && pc_mate_servo(data,j_string(mate,"id")))
            && !(m_eq(kind,"prismatic") && j_get(mate,"electricDrive")) {passive=1;}
        mate=load64(mate+24);
    }
    if !passive {return 0;}
    let rows=cg_array();let world=pc_instance_row(0);store64(world+24,load64(world+16));
    let i=0;
    while i<cg_count(initial) {
        let start=cg_at(initial,i);
        if !load64(start+24) || !pc_unscaled(start) {return 0;}
        let row=pc_instance_row(load64(start+8));
        if !cg_push(rows,row) {return 0;}
        i=i+1;
    }
    let links=pc_assembly_links(data,rows,world);if cg_error {return 0;}
    let rigid=cg_array();i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);
        if load64(link+32)<=PC_SERVO && !cg_push(rigid,link) {return 0;}
        i=i+1;
    }
    if cg_count(rigid)==cg_count(links) {return 0;}
    if !pc_propagate(rigid,1) || !load64(cg_at(rows,0)+24) || !pc_propagate(rigid,0) {return 0;}
    i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);let mode=load64(link+32);
        if mode>PC_SERVO || !load64(load64(link)+24) {
            if mode==PC_SERVO {return 0;}
            let end=0;
            while end<16 {
                if edited && j_get(edited,j_string(load64(link+40+end),"id")) {return 0;}
                let row=load64(link+end);
                if row!=world && load64(row+24) {
                    let start=ca_find(initial,load64(row));
                    if !start || !puppy_motion_pose_eq(load64(start+24),load64(row+24)) {return 0;}
                }
                end=end+8;
            }
        }
        i=i+1;
    }
    i=0;
    while i<cg_count(rows) {
        let row=cg_at(rows,i);
        if !load64(row+24) {store64(row+24,load64(cg_at(initial,i)+24));}
        i=i+1;
    }
    // A speculative forward pass cannot rule out a solution that needs
    // the free-mate solver. Let it resolve or reject any such conflict.
    if !pc_check_links(rigid,0) {
        if m_eq(cg_error,"Conflicting assembly mates") {cg_error=0;}
        return 0;
    }
    return rows;
}
