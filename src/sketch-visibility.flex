// Sketch display preferences belong to the part, alongside its tree order.
fn puppy_part_tree(part) {return j_get(j_get(part,"data"),"tree");}

fn puppy_part_used_sketches(part) {
    let used=j_object();let row=pc_first(pc_nodes(part));let index=0;
    let rollback=j_get(puppy_part_tree(part),"rollbackIndex");
    while row && (!rollback || index<j_value(rollback)) {
        if pc_model_feature(row) {
            index=index+1;
            if !j_value(j_get(row,"suppressed")) {
                let id=j_string(row,"sketchId");
                if m_len(id) && !j_get(used,id) {cg_j_int(used,id,1);}
                if m_eq(j_string(row,"type"),"loft") {
                    let profile=pc_first(j_get(row,"profiles"));
                    while profile {
                        let id=j_string(profile,"sketchId");
                        if m_len(id) && !j_get(used,id) {cg_j_int(used,id,1);}
                        profile=load64(profile+24);
                    }
                }
            }
        }
        row=load64(row+24);
    }
    return used;
}

fn puppy_sketch_displayed(part,sketch,used) {
    let id=j_string(sketch,"id");
    let value=j_get(j_get(puppy_part_tree(part),"sketchVisibility"),id);
    if j_kind(value)==5 {return j_value(value);}
    return !j_get(used,id);
}

fn puppy_part_sketch_ids(part) {
    let ids=cg_array();let used=puppy_part_used_sketches(part);let sketch=pc_first(pc_nodes(part));
    while sketch {
        if m_eq(j_string(sketch,"type"),"sketch") && puppy_sketch_displayed(part,sketch,used) {
            cg_push(ids,j_string(sketch,"id"));
        }
        sketch=load64(sketch+24);
    }
    return ids;
}

fn puppy_set_sketch_visibility(project,item,sketch,visible) {
    let updated=j_parse(j_encode(project));
    let part=puppy_find_doc_item(j_get(updated,"items"),j_string(item,"id"));
    let id=j_string(sketch,"id");
    if !m_eq(j_string(part,"type"),"part") || !m_eq(j_string(pc_find(pc_nodes(part),id),"type"),"sketch") {return 0;}
    let tree=puppy_part_tree(part);
    if !tree {
        tree=j_object();
        j_add(j_get(part,"data"),"tree",tree);
    }
    let flags=j_get(tree,"sketchVisibility");
    if j_kind(flags)!=4 {flags=j_object();cg_j_set(tree,"sketchVisibility",flags);}
    cg_j_set(flags,id,j_new(5,visible));
    return updated;
}

fn puppy_strip_default_sketch(part) {
    if !part {return 0;}
    let data=j_get(part,"data");if !data {return 0;}
    let graph=j_get(data,"cad");if !graph {return 0;}
    let kept_nodes=j_array();let kept_roots=j_array();
    let n=pc_first(j_get(graph,"nodes"));
    while n {
        if m_eq(j_string(n,"type"),"referencePlane") {
            j_add(kept_nodes,0,j_parse(j_encode(n)));
            j_add(kept_roots,0,j_text(j_string(n,"id")));
        }
        n=load64(n+24);
    }
    cg_j_set(graph,"nodes",kept_nodes);
    cg_j_set(graph,"rootNodeIds",kept_roots);
    let tree=j_get(data,"tree");
    if !tree {tree=j_object();cg_j_set(data,"tree",tree);}
    cg_j_set(tree,"orderedNodeIds",j_array());
    return 1;
}

fn puppy_plane_displayed(part,plane) {
    let id=j_string(plane,"id");
    let value=j_get(j_get(puppy_part_tree(part),"planeVisibility"),id);
    if j_kind(value)==5 {return j_value(value);}
    return 1;
}

fn puppy_set_plane_visibility(project,item,plane,visible) {
    let updated=j_parse(j_encode(project));
    let part=puppy_find_doc_item(j_get(updated,"items"),j_string(item,"id"));
    let id=j_string(plane,"id");
    if !m_eq(j_string(part,"type"),"part") || !m_eq(j_string(pc_find(pc_nodes(part),id),"type"),"referencePlane") {return 0;}
    let tree=puppy_part_tree(part);
    if !tree {
        tree=j_object();
        j_add(j_get(part,"data"),"tree",tree);
    }
    let flags=j_get(tree,"planeVisibility");
    if j_kind(flags)!=4 {flags=j_object();cg_j_set(tree,"planeVisibility",flags);}
    cg_j_set(flags,id,j_new(5,visible));
    return updated;
}

fn puppy_plane_bound_num(v,out_nm) {
    let k=j_kind(v);
    if k!=1 && k!=6 {return 0;}
    let prev_err=cg_error;cg_error=0;
    let n=cg_number_bounded(v,5000);
    let err=cg_error;cg_error=prev_err;
    if err {return 0;}
    store64(out_nm,puppy_limit(n,-5000000000,5000000000));
    return 1;
}

fn puppy_plane_bounds(part,plane,default_h,out) {
    store64(out,-default_h);store64(out+8,default_h);
    store64(out+16,-default_h);store64(out+24,default_h);
    let arr=j_get(j_get(puppy_part_tree(part),"planeBounds"),j_string(plane,"id"));
    if j_kind(arr)!=3 {return 0;}
    let parsed=m_take(32);
    let cur=pc_first(arr);let i=0;
    while i<4 {
        if !cur || !puppy_plane_bound_num(cur,parsed+i*8) {return 0;}
        cur=load64(cur+24);i=i+1;
    }
    if load64(parsed+8)<=load64(parsed) || load64(parsed+24)<=load64(parsed+16) {return 0;}
    store64(out,load64(parsed));store64(out+8,load64(parsed+8));
    store64(out+16,load64(parsed+16));store64(out+24,load64(parsed+24));
    return 1;
}

fn puppy_set_plane_bounds(project,item,plane,u0,u1,v0,v1) {
    let updated=j_parse(j_encode(project));
    let part=puppy_find_doc_item(j_get(updated,"items"),j_string(item,"id"));
    let id=j_string(plane,"id");
    if !m_eq(j_string(part,"type"),"part") || !m_eq(j_string(pc_find(pc_nodes(part),id),"type"),"referencePlane") {return 0;}
    let tree=puppy_part_tree(part);
    if !tree {
        tree=j_object();
        j_add(j_get(part,"data"),"tree",tree);
    }
    let bounds=j_get(tree,"planeBounds");
    if j_kind(bounds)!=4 {bounds=j_object();cg_j_set(tree,"planeBounds",bounds);}
    let arr=j_array();
    j_add(arr,0,cg_json_number(u0));
    j_add(arr,0,cg_json_number(u1));
    j_add(arr,0,cg_json_number(v0));
    j_add(arr,0,cg_json_number(v1));
    cg_j_set(bounds,id,arr);
    return updated;
}
