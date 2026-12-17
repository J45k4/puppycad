// Match named assembly members to the indexed mechanical bodies.
import "cad/project-nodes.flex";

// Listing the model may consume an entire geometry deadline. Start each
// independent report with the time allowance of its assembly.
fn puppy_assembly_report_begin(item) {
    let budget=j_string(j_get(item,"data"),"meshBudget");
    cg_begin();
    if m_eq(budget,"large") {cg_deadline=m_now()+15000;}
    else if m_eq(budget,"xl") {cg_deadline=m_now()+30000;}
    return 0;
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

fn puppy_req_match(rows,name) {
    let found=0;let row=pc_first(rows);
    while row {
        if m_eq(j_string(row,"id"),name) || m_eq(j_string(row,"name"),name) {
            if found {return cg_fail(m_cat("Ambiguous instance ",name));}
            found=row;
        }
        row=load64(row+24);
    }
    if !found {return cg_fail(m_cat("Missing instance ",name));}
    if j_value(j_get(found,"suppressed")) {return cg_fail(m_cat("Suppressed instance ",name));}
    return found;
}

// Resolve a role to exactly one physical body in the evaluated assembly.
fn puppy_req_body(data,bodies,name) {
    let inst=puppy_req_match(j_get(data,"instances"),name);
    if !inst {return 0;}
    if !puppy_mrc_find_body(bodies,j_string(inst,"id")) {return cg_fail(m_cat("Missing geometry for ",name));}
    return inst;
}

fn puppy_req_members(data,bodies,names,group) {
    let row=pc_first(names);
    while row {
        let inst=puppy_req_body(data,bodies,j_value(row));if !inst {return 0;}
        // An ID and a display name can refer to the very same occurrence.
        // A single installed item cannot satisfy two required members.
        let k=0;
        while k<cg_count(group) {
            if cg_at(group,k)==inst {return cg_fail(m_cat("Repeated instance ",j_value(row)));}
            k=k+1;
        }
        // A solver or work-budget failure must not silently shorten the
        // requested chain, motion group or list of required purchases.
        if !cg_push(group,inst) {return 0;}
        row=load64(row+24);
    }
    return 1;
}
