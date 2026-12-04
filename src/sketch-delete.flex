// Sketch item selection (regions, entities, multi-select) and deletion helpers.
import "cad/project-line-edit.flex";

global puppy_sketch_sel_ids=0;
global puppy_vmenu_entity=0;

fn puppy_sketch_sel_ids_clear() {
    if !puppy_sketch_sel_ids {return 0;}
    puppy_drop(puppy_sketch_sel_ids);puppy_sketch_sel_ids=0;return 1;
}

fn puppy_vmenu_entity_clear() {
    if !puppy_vmenu_entity {return 0;}
    puppy_drop(puppy_vmenu_entity);puppy_vmenu_entity=0;return 1;
}

fn puppy_vmenu_entity_set(id) {
    puppy_vmenu_entity_clear();
    if id && m_len(id) {puppy_vmenu_entity=puppy_snapshot(id);}
    return 1;
}

fn puppy_sketch_sel_count() {
    if !puppy_sketch_sel_ids {return 0;}
    return cg_j_count(j_parse(puppy_sketch_sel_ids+24));
}

fn puppy_sketch_sel_has(id) {
    if !puppy_sketch_sel_ids || !id || !m_len(id) {return 0;}
    let row=pc_first(j_parse(puppy_sketch_sel_ids+24));
    while row {
        if m_eq(j_value(row),id) {return 1;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_sketch_sel_set(ids) {
    let encoded=0;
    if ids && cg_j_count(ids) {encoded=j_encode(ids);}
    puppy_sketch_sel_ids_clear();
    if encoded {puppy_sketch_sel_ids=puppy_snapshot(encoded);}
    return 1;
}

fn puppy_sketch_sel_set_one(id) {
    if !id || !m_len(id) {return puppy_sketch_sel_ids_clear();}
    let arr=j_array();j_add(arr,0,j_text(id));
    return puppy_sketch_sel_set(arr);
}

fn puppy_sketch_sel_toggle_list(target_ids) {
    if !target_ids || !cg_j_count(target_ids) {return 0;}
    let ids=j_array();
    if puppy_sketch_sel_ids {ids=j_parse(puppy_sketch_sel_ids+24);}
    let all_present=1;let item=pc_first(target_ids);
    while item && all_present {
        let tid=j_value(item);
        if !puppy_sketch_sel_has(tid) {all_present=0;}
        item=load64(item+24);
    }
    item=pc_first(target_ids);
    while item {
        let tid=j_value(item);
        if m_len(tid) {
            if all_present {pc_line_unlink(ids,0,tid);}
            else if !puppy_sketch_sel_has(tid) {j_add(ids,0,j_text(tid));}
        }
        item=load64(item+24);
    }
    return puppy_sketch_sel_set(ids);
}

fn puppy_sketch_entity_label(node) {
    if !node {return "Sketch item";}
    let name=j_string(node,"name");if m_len(name) {return name;}
    let type=j_string(node,"type");
    if m_eq(type,"sketchCornerRectangle") {return "Rectangle";}
    if m_eq(type,"sketchLine") {return "Line";}
    if m_eq(type,"sketchArc") {return "Arc";}
    if m_eq(type,"sketchSpline") {return "Spline";}
    let prim=j_string(j_get(node,"primitive"),"type");
    if m_eq(prim,"rectangle") {return "Rectangle";}
    if m_eq(prim,"circle") {return "Circle";}
    if m_eq(prim,"ellipse") {return "Ellipse";}
    if m_eq(prim,"ellipticArc") {return "Arc";}
    if m_eq(prim,"polygon") {return "Polygon";}
    if m_eq(prim,"capsule") {return "Slot";}
    if m_eq(prim,"point") {return "Point";}
    return "Sketch item";
}

fn puppy_sketch_sel_title(nodes) {
    let n=puppy_sketch_sel_count();
    if !n {return "Selection cleared";}
    if n==1 {
        let first=j_value(pc_first(j_parse(puppy_sketch_sel_ids+24)));
        return m_cat("Selected ",puppy_sketch_entity_label(pc_find(nodes,first)));
    }
    return m_cat(m_int(n)," items selected");
}

fn puppy_sketch_delete_menu_label(count) {
    if count>1 {return m_cat("Delete ",m_cat(m_int(count)," items"));}
    return "Delete";
}

fn puppy_sketch_is_open_or_point(entity) {
    if cad_sketch_is_construction(entity) {return 1;}
    let type=j_string(entity,"type");
    if m_eq(type,"sketchLine") || m_eq(type,"sketchArc") || m_eq(type,"sketchSpline") {return 1;}
    let prim=j_string(j_get(entity,"primitive"),"type");
    return m_eq(prim,"point") || m_eq(prim,"ellipticArc");
}

fn puppy_sketch_hit_filtered(nodes,sk,point,open_only,tol) {
    let paths=cad_sketch_paths(nodes,sk);if !paths {return 0;}
    let best=tol+1;let hit=0;let i=0;
    while i<cg_count(paths) {
        let path=cg_at(paths,i);let entity=load64(path+16);
        if !open_only || puppy_sketch_is_open_or_point(entity) {
            let pts=load64(path);let count=cg_count(pts);let j=0;
            if count==1 {
                let d=pc_line_span(point,cg_at(pts,0));
                if d<best {best=d;hit=entity;}
            }
            while j+1<count+load64(path+8) {
                let d=puppy_segment_distance(point,cg_at(pts,j),cg_at(pts,(j+1)%count));
                if d<best {best=d;hit=entity;}
                j=j+1;
            }
        }
        i=i+1;
    }
    return hit;
}

fn puppy_region_interior_point(region) {
    let outer=load64(cg_at(region,0));let n=cg_count(outer);
    if n<3 {return 0;}
    let i=0;
    while i<n {
        let a=cg_at(outer,(i+n-1)%n);let b=cg_at(outer,i);let c=cg_at(outer,(i+1)%n);
        if pc_turn(a,b,c)>0 {
            let clear=1;let k=0;
            while k<n && clear {
                let s=cg_at(outer,k);
                if s!=a && s!=b && s!=c && pc_turn(a,b,s)>=0 && pc_turn(b,c,s)>=0 && pc_turn(c,a,s)>=0 {clear=0;}
                k=k+1;
            }
            if clear {
                let cx=(load64(a)+load64(b)+load64(c))/3;
                let cy=(load64(a+8)+load64(b+8)+load64(c+8))/3;
                let cand=cg_v(cx,cy,0);
                if puppy_region_contains(region,cand) {return cand;}
                let cand2=cg_v((load64(b)*3+cx)/4,(load64(b+8)*3+cy)/4,0);
                if puppy_region_contains(region,cand2) {return cand2;}
            }
        }
        i=i+1;
    }
    let sx=0;let sy=0;i=0;
    while i<n {
        let p=cg_at(outer,i);sx=sx+load64(p);sy=sy+load64(p+8);
        i=i+1;
    }
    return cg_v(sx/n,sy/n,0);
}

fn puppy_profile_entity_ids(nodes,sketch,prof_idx) {
    let ids=j_array();
    if !nodes || !sketch || prof_idx<1 {return ids;}
    let regions=cad_project_profiles(nodes,sketch);
    if !regions {cg_error=0;return ids;}
    let region=cg_at(regions,prof_idx-1);
    if !region {return ids;}
    let q=puppy_region_interior_point(region);
    let sk_id=j_string(sketch,"id");
    // Step A: Find the smallest-area closed primitive containing q.
    if q {
        let row=pc_first(nodes);let best_row=0;let best_area=0;
        while row {
            let kind=j_string(row,"type");let prim=j_get(row,"primitive");
            if m_eq(j_string(row,"sketchId"),sk_id) && m_len(kind)>=6 && m_eq(m_slice(kind,6),"sketch")
                && !cad_sketch_is_construction(row) && !m_eq(kind,"sketchConstraint")
                && !m_eq(kind,"sketchLine") && !pc_sampled_curve(row)
                && !m_eq(j_string(prim,"type"),"point") {
                let ploop=pc_primitive_loop(row);
                if cg_error {cg_error=0;ploop=0;}
                if ploop && pc_inside(ploop,q) {
                    let area=pc_loop_area2(ploop);
                    if !best_row || f64_lt(area,best_area) {best_row=row;best_area=area;}
                }
            }
            row=load64(row+24);
        }
        if best_row {
            j_add(ids,0,j_text(j_string(best_row,"id")));
            cg_error=0;return ids;
        }
    }
    // Step B: Fallback to open-curve entities (lines/arcs/splines) tracing outer loop edges.
    let paths=cad_sketch_paths(nodes,sk_id);
    if !paths {cg_error=0;paths=0;}
    let outer=load64(cg_at(region,0));let on=cg_count(outer);
    let seen=j_object();let oi=0;
    while oi<on && paths {
        let oa=cg_at(outer,oi);let ob=cg_at(outer,(oi+1)%on);
        let mid=cg_v((load64(oa)+load64(ob))/2,(load64(oa+8)+load64(ob+8))/2,0);
        let pi=0;let best_d=2001;let hit=0;
        while pi<cg_count(paths) {
            let path=cg_at(paths,pi);let ent=load64(path+16);
            let ekind=j_string(ent,"type");let eprim=j_string(j_get(ent,"primitive"),"type");
            if !cad_sketch_is_construction(ent)
                && (m_eq(ekind,"sketchLine") || m_eq(ekind,"sketchArc") || m_eq(ekind,"sketchSpline") || m_eq(eprim,"ellipticArc")) {
                let pts=load64(path);let cnt=cg_count(pts);let pj=0;
                while pj+1<cnt+load64(path+8) {
                    let d=puppy_segment_distance(mid,cg_at(pts,pj),cg_at(pts,(pj+1)%cnt));
                    if d<best_d {best_d=d;hit=ent;}
                    pj=pj+1;
                }
            }
            pi=pi+1;
        }
        if hit {
            let hid=j_string(hit,"id");
            if m_len(hid) && !j_get(seen,hid) {cg_j_int(seen,hid,1);j_add(ids,0,j_text(hid));}
        }
        oi=oi+1;
    }
    // Step C: Last-resort fallback to contour's source node if available.
    if !cg_j_count(ids) {
        let src=load64(cg_at(region,0)+8);
        if src && j_kind(src)==4 && m_len(j_string(src,"id")) {
            j_add(ids,0,j_text(j_string(src,"id")));
        }
    }
    cg_error=0;return ids;
}

fn puppy_json_mentions_any(value,del_set) {
    if !value {return 0;}
    let kind=j_kind(value);
    if kind==2 {return j_get(del_set,j_value(value))!=0;}
    if kind!=3 && kind!=4 {return 0;}
    let item=load64(value+16);
    while item && !cg_error {
        if !cg_step() || puppy_json_mentions_any(item,del_set) {return 1;}
        item=load64(item+24);
    }
    return 0;
}

fn puppy_sketch_prune_array(list,del_set) {
    if !list || j_kind(list)!=3 {return 1;}
    let link=list+16;
    while load64(link) && !cg_error {
        if !cg_step() {return 0;}
        let row=load64(link);
        if puppy_json_mentions_any(row,del_set) {store64(link,load64(row+24));}
        else {link=row+24;}
    }
    return 1;
}

fn puppy_sketch_delete_entities(project,sketch_id,ids) {
    cg_begin();
    if !ids || !cg_j_count(ids) {return cg_fail("Select a sketch item to delete");}
    let model=puppy_sketch_model(project,sketch_id);if !model {return 0;}
    let edited=j_parse(j_encode(model));
    let part=cad_project_part(edited);let nodes=pc_nodes(part);
    let sketch=pc_find(nodes,sketch_id);
    if !m_eq(j_string(sketch,"type"),"sketch") {return cg_fail("Sketch is missing");}
    let del_set=j_object();let del_count=0;
    let item=pc_first(ids);
    while item {
        let id=j_value(item);let node=pc_find(nodes,id);
        if node && m_eq(j_string(node,"sketchId"),sketch_id)
            && !pc_model_feature(node) && !m_eq(j_string(node,"type"),"sketchConstraint") {
            if !j_get(del_set,id) {cg_j_int(del_set,id,1);del_count=del_count+1;}
        }
        item=load64(item+24);
    }
    if !del_count {return cg_fail("Select a sketch item to delete");}
    puppy_sketch_prune_array(j_get(sketch,"dimensions"),del_set);
    puppy_sketch_prune_array(j_get(sketch,"relations"),del_set);
    if nodes && j_kind(nodes)==3 {
        let link=nodes+16;
        while load64(link) && !cg_error {
            if !cg_step() {return 0;}
            let row=load64(link);
            if m_eq(j_string(row,"type"),"sketchConstraint") && m_eq(j_string(row,"sketchId"),sketch_id)
                && puppy_json_mentions_any(row,del_set) {
                store64(link,load64(row+24));
                ple_graph_indices(part,j_string(row,"id"),"");
            }else {link=row+24;}
        }
    }
    item=pc_first(ids);
    while item {
        let id=j_value(item);
        if j_get(del_set,id) {
            let node=pc_find(nodes,id);
            if node {
                pc_line_unlink(nodes,node,id);
                ple_graph_indices(part,id,"");
            }
        }
        item=load64(item+24);
    }
    if !pc_line_records(nodes,sketch) {return 0;}
    if !pc_legacy_solid_part(cad_project_part(project)) {
        edited=pc_checked_feature_edit(project,edited);
        if !edited {return 0;}
    }
    return puppy_sketch_result(project,sketch_id,edited);
}

fn puppy_sketch_delete_apply(project,sketch_id,ids) {
    let model=puppy_sketch_model(project,sketch_id);
    let label="Sketch item";let valid=0;
    if model && ids {
        let nodes=pc_nodes(cad_project_part(model));
        let seen=j_object();let row=pc_first(ids);
        while row {
            let id=j_value(row);let node=pc_find(nodes,id);
            if node && m_eq(j_string(node,"sketchId"),sketch_id)
                && !pc_model_feature(node) && !m_eq(j_string(node,"type"),"sketchConstraint") && !j_get(seen,id) {
                cg_j_int(seen,id,1);
                if !valid {label=puppy_sketch_entity_label(node);}
                valid=valid+1;
            }
            row=load64(row+24);
        }
    }
    let updated=puppy_sketch_delete_entities(project,sketch_id,ids);
    if !updated {
        puppy_draft_notice_set(cg_error);
        return puppy_title(project,cg_error);
    }
    let had_tree_entity=puppy_design_entity && puppy_design_selection && m_eq(puppy_design_entity+24,puppy_design_selection+24);
    if puppy_design_entity {puppy_drop(puppy_design_entity);puppy_design_entity=0;}
    if had_tree_entity && puppy_design_selection {
        let key=puppy_design_node_key_in(j_get(updated,"items"),"",j_string(cad_project_part(updated),"id"));
        if key {puppy_design_select(m_cat(key,m_cat("/",puppy_design_key("sketch",sketch_id))));}
        else {puppy_drop(puppy_design_selection);puppy_design_selection=0;}
    }
    puppy_sketch_sel_clear();puppy_sketch_hover_clear();puppy_vmenu_close();
    puppy_dim_hover_clear();puppy_dim_clear_target();
    let total=puppy_profile_count(updated);
    if total<=0 {puppy_profile_index=1;puppy_profile_selected=0;}
    else {
        if puppy_profile_index>total {puppy_profile_index=total;}
        puppy_profile_selected=0;
    }
    if !puppy_draft {puppy_refresh(updated);}
    puppy_push(updated);puppy_tree_dirty=1;puppy_part_sketch_dirty=1;puppy_toolbar_dirty=1;
    let status=m_cat("Deleted ",label);
    if valid>1 {status=m_cat("Deleted ",m_cat(m_int(valid)," items"));}
    return puppy_title(updated,status);
}

fn puppy_sketch_delete_selected(project) {
    let sketch=puppy_draft_sketch(project);if !sketch {return 1;}
    let sk_id=j_string(sketch,"id");let model=puppy_sketch_model(project,sk_id);
    if puppy_sketch_sel_count()>0 {
        return puppy_sketch_delete_apply(project,sk_id,j_parse(puppy_sketch_sel_ids+24));
    }
    if puppy_profile_selected && puppy_profile_index>0 && model {
        let nodes=pc_nodes(cad_project_part(model));
        let ids=puppy_profile_entity_ids(nodes,pc_find(nodes,sk_id),puppy_profile_index);
        return puppy_sketch_delete_apply(project,sk_id,ids);
    }
    if puppy_design_entity && puppy_design_open && puppy_design_available() {
        let row=puppy_design_selected(puppy_design_rows(project));
        if row && m_eq(load64(row+16),"geometry") && load64(row+32) {
            let parent_sk=j_string(load64(load64(row+32)+24),"id");
            if m_eq(parent_sk,sk_id) {
                let ids=j_array();j_add(ids,0,j_text(j_string(load64(row+24),"id")));
                return puppy_sketch_delete_apply(project,sk_id,ids);
            }
        }
    }
    return puppy_title(project,"Select a sketch item to delete");
}
