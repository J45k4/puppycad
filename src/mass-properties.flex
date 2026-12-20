// The purchasing bill owns quantities and exclusions. Occurrences supply
// placed geometry. Never infer the contents of a purchased package from its
// display material, or substitute a bounding box for a missing solid.
import "mass-geometry.flex";

fn puppy_mass_density(material) {
    // Nominal bulk densities in kg/m^3. Use the authored name, since shading
    // presets deliberately treat several different materials as equivalent.
    // Generic labels like "plastic", "default", "fabric", "elastomer", and
    // "metal" intentionally return 0 so unknown masses stay visible.
    let n=m_len(material);let key=m_slice(material,n);let i=0;
    while i<n {
        let c=load8(key+i);if c>=65 && c<=90 {store8(key+i,c+32);}
        i=i+1;
    }
    if m_eq(key,"aluminum") || m_eq(key,"aluminium")
        || m_eq(key,"aluminum 6061") || m_eq(key,"aluminum 6061-t6") || m_eq(key,"6061") {return 2700;}
    if m_eq(key,"aluminum 7075") || m_eq(key,"aluminum 7075-t6") {return 2810;}
    if m_eq(key,"aluminum 5052") {return 2680;}
    if m_eq(key,"steel") || m_eq(key,"spring steel") {return 7850;}
    if m_eq(key,"stainless steel") || m_eq(key,"stainless steel 304")
        || m_eq(key,"stainless steel 316") || m_eq(key,"304 stainless") || m_eq(key,"316 stainless") {return 8000;}
    if m_eq(key,"cast iron") {return 7200;}
    if m_eq(key,"brass") {return 8500;}
    if m_eq(key,"copper") {return 8960;}
    if m_eq(key,"titanium") {return 4500;}
    if m_eq(key,"carbon fiber") || m_eq(key,"cfrp") {return 1600;}
    if m_eq(key,"abs") || m_eq(key,"abs plastic") {return 1040;}
    if m_eq(key,"pla") || m_eq(key,"pla matte") {return 1240;}
    if m_eq(key,"petg") {return 1270;}
    if m_eq(key,"nylon") {return 1150;}
    if m_eq(key,"delrin") || m_eq(key,"pom") || m_eq(key,"acetal") {return 1410;}
    if m_eq(key,"tpu") {return 1210;}
    if m_eq(key,"silicone") {return 1150;}
    if m_eq(key,"ptfe") || m_eq(key,"teflon") {return 2200;}
    if m_eq(key,"polypropylene") || m_eq(key,"pp") {return 905;}
    if m_eq(key,"hdpe") {return 950;}
    if m_eq(key,"rubber") {return 1100;}
    if m_eq(key,"wood") {return 600;}
    if m_eq(key,"acrylic") || m_eq(key,"pmma") {return 1180;}
    if m_eq(key,"polycarbonate") || m_eq(key,"pc") {return 1200;}
    if m_eq(key,"glass") {return 2500;}
    if m_eq(key,"fr4") || m_eq(key,"fr-4") {return 1850;}
    return 0;
}

// Authored numbers follow the CAD document's six-decimal convention. Report
// bad metadata from imported files as unknown rather than using a fallback.
fn puppy_mass_positive(value) {
    if j_kind(value)!=1 && j_kind(value)!=6 {return 0;}
    let saved=cg_error;cg_error=0;
    let n=cg_number_bounded(value,1000000000);
    if cg_error || n<1 {n=0;}
    cg_error=saved;return n;
}
fn puppy_mass_edit(target,op,key) {
    let v=j_get(op,key);
    if !v {return 1;}
    if j_kind(v)==0 {puppy_j_remove(target,key);return 1;}
    let n=puppy_mass_positive(v);
    if !n {return cg_fail(m_cat(key," must be a positive number up to 1000000000 with at most six decimals, or null to clear"));}
    cg_j_set(target,key,cg_json_number(n));
    return 1;
}
fn puppy_mass_apply(target,op) {
    return puppy_mass_edit(target,op,"massKg") && puppy_mass_edit(target,op,"densityKgM3");
}

fn puppy_mass_num_text(obj,key) {
    let v=j_get(obj,key);
    if !v {return "";}
    if j_kind(v)==6 {return j_value(v);}
    if j_kind(v)==1 {return cg_int(j_value(v));}
    return "";
}

fn puppy_mass_fmt_kg_node(v) {
    if !v || (j_kind(v)!=1 && j_kind(v)!=6) {return "";}
    let scaled=puppy_mass_positive(v);
    if !scaled {return "";}
    if scaled<100000 {
        let g10=(scaled+50)/100;
        return m_cat(m_int(g10/10),m_cat(".",m_cat(m_int(g10%10)," g")));
    }
    let kg100=(scaled+5000)/10000;
    let rem=kg100%100;
    let frac=m_int(rem);if rem<10 {frac=m_cat("0",frac);}
    return m_cat(m_int(kg100/100),m_cat(".",m_cat(frac," kg")));
}

fn puppy_mass_fmt_coord_node(v) {
    if !v || (j_kind(v)!=1 && j_kind(v)!=6) {return "";}
    let saved=cg_error;cg_error=0;
    let scaled=cg_number_bounded(v,1000000000);
    if cg_error {cg_error=saved;return "";}
    cg_error=saved;
    let neg=0;if scaled<0 {neg=1;scaled=-scaled;}
    let t10=(scaled+50000)/100000;
    let s=m_cat(m_int(t10/10),m_cat(".",m_int(t10%10)));
    if neg && t10>0 {s=m_cat("-",s);}
    return s;
}

fn puppy_mass_assembly(project,wanted) {
    if cad_project_is_studio(project) {
        let asm=j_get(project,"assembly");
        if m_len(wanted) && !m_eq(wanted,j_string(asm,"id")) && !m_eq(wanted,j_string(asm,"name")) {
            return cg_fail(m_cat("Missing assembly ",wanted));
        }
        return asm;
    }
    if m_len(wanted) {return puppy_req_assembly(project,wanted);}
    let active=cad_project_item(project);
    if m_eq(j_string(active,"type"),"assembly") {return active;}
    let all=cg_array();puppy_bom_collect_items_rec(j_get(project,"items"),"assembly",all);
    return cg_at(all,0);
}

fn puppy_mass_preferred(instance,source,part,key) {
    let v=j_get(instance,key);if v && j_kind(v)!=0 {return v;}
    v=j_get(source,key);if v && j_kind(v)!=0 {return v;}
    v=j_get(part,key);if v && j_kind(v)!=0 {return v;}
    return 0;
}

// A grouping index is kept out of the public bill. Each placed unit carries
// its instance, part definition and transformed solid (possibly unavailable).
fn puppy_mass_group(groups,key,unit) {
    let group=j_integer(groups,key);
    if !group {group=cg_array();cg_j_int(groups,key,group);}
    return cg_push(group,unit);
}
fn puppy_mass_units(project,assembly,solids,stats,linked_parts) {
    let groups=j_object();
    if cad_project_is_studio(project) {
        let lookup=j_object();let sp=pc_first(j_get(project,"parts"));
        while sp {
            cg_j_int(lookup,j_string(sp,"id"),sp);
            sp=load64(sp+24);
        }
        let asm_insts=j_get(j_get(project,"assembly"),"instances");
        if asm_insts {
            let inst=pc_first(asm_insts);
            while inst {
                let oid=j_string(inst,"id");let pid=j_string(inst,"part");
                let pt=j_integer(lookup,pid);
                let solid=j_integer(solids,oid);if solid<0 {solid=0;}
                let unit=cg_v(inst,pt,solid);
                puppy_mass_group(groups,m_cat("inst/",oid),unit);
                if m_len(pid) {puppy_mass_group(groups,m_cat("part/",pid),unit);}
                inst=load64(inst+24);
            }
        }else {
            sp=pc_first(j_get(project,"parts"));
            while sp {
                let pid=j_string(sp,"id");
                let solid=j_integer(solids,pid);if solid<0 {solid=0;}
                puppy_mass_group(groups,m_cat("part/",pid),cg_v(0,sp,solid));
                sp=load64(sp+24);
            }
        }
        return groups;
    }
    let parts=cg_array();puppy_bom_collect_items_rec(j_get(project,"items"),"part",parts);
    let lookup=j_object();let i=0;
    while i<cg_count(parts) {
        let part=cg_at(parts,i);let id=j_string(part,"id");
        cg_j_int(lookup,id,part);
        if !assembly {
            let solid=j_integer(solids,id);if solid<0 {solid=0;}
            let unit=cg_v(0,part,solid);
            puppy_mass_group(groups,m_cat("part/",id),unit);
            let bid=j_string(part,"pcbBoardId");
            if m_len(bid) {puppy_mass_group(groups,m_cat("pcb/",bid),unit);}
        }
        i=i+1;
    }
    let inst=pc_first(j_get(j_get(assembly,"data"),"instances"));
    let excluded=0;let suppressed=0;
    while inst {
        let pid=j_string(inst,"partId");let pt=j_integer(lookup,pid);
        if j_value(j_get(inst,"suppressed")) {suppressed=suppressed+1;}
        else if j_value(j_get(inst,"exclude_from_bom")) {excluded=excluded+1;}
        else if pt && j_value(j_get(pt,"exclude_from_bom")) && !j_get(linked_parts,pid) {excluded=excluded+1;}
        else {
            let solid=j_integer(solids,j_string(inst,"id"));if solid<0 {solid=0;}
            let unit=cg_v(inst,pt,solid);
            puppy_mass_group(groups,m_cat("part/",pid),unit);
            let bid=j_string(pt,"pcbBoardId");
            if m_len(bid) {puppy_mass_group(groups,m_cat("pcb/",bid),unit);}
        }
        inst=load64(inst+24);
    }
    cg_j_int(stats,"excludedOccurrences",excluded);cg_j_int(stats,"suppressedOccurrences",suppressed);
    return groups;
}

// Internal scratch object storing pointers ("moments") and raw f64 bit
// patterns ("known", "volume") in integer JSON nodes. Never pass to j_encode.
fn puppy_mass_bucket() {
    let bucket=j_object();cg_j_int(bucket,"moments",puppy_mass_moments());
    return bucket;
}
fn puppy_mass_add(bucket,qty,mass,source,center) {
    cg_j_int(bucket,"qty",j_integer(bucket,"qty")+qty);
    if !f64_gt(mass,0) {
        cg_j_int(bucket,"unknown",j_integer(bucket,"unknown")+qty);
        return 0;
    }
    let key="computed";if m_eq(source,"override") {key="overrides";}
    cg_j_int(bucket,key,j_integer(bucket,key)+qty);
    let weight=f64_mul(mass,f64_from_i64(qty));
    cg_j_int(bucket,"known",f64_add(j_integer(bucket,"known"),weight));
    if center {puppy_mass_accumulate(j_integer(bucket,"moments"),weight,center);}
    else {cg_j_int(bucket,"unlocated",j_integer(bucket,"unlocated")+qty);}
    return 1;
}
fn puppy_mass_summary(out,bucket) {
    let unknown=j_integer(bucket,"unknown");let unlocated=j_integer(bucket,"unlocated");
    let mismatches=j_integer(bucket,"mismatches");
    let complete=j_integer(bucket,"qty")>0 && !unknown && !mismatches;
    let moments=j_integer(bucket,"moments");let center=puppy_mass_center(moments);
    let located=complete && !unlocated && center!=0;
    let known=j_integer(bucket,"known");
    cg_j_set(out,"massComplete",j_new(5,complete));
    cg_j_set(out,"knownMassKg",puppy_mass_number(known));
    if complete {cg_j_set(out,"totalMassKg",puppy_mass_number(known));}
    else {cg_j_set(out,"totalMassKg",j_new(0,0));}
    cg_j_set(out,"totalVolumeMm3",puppy_mass_number(j_integer(bucket,"volume")));
    cg_j_int(out,"unknownMassQuantity",unknown);
    cg_j_int(out,"unlocatedMassQuantity",unlocated);
    cg_j_int(out,"computedMassQuantity",j_integer(bucket,"computed"));
    cg_j_int(out,"overrideMassQuantity",j_integer(bucket,"overrides"));
    cg_j_int(out,"quantityMismatchCount",mismatches);
    cg_j_int(out,"excludedOccurrences",j_integer(bucket,"excludedOccurrences"));
    cg_j_int(out,"suppressedOccurrences",j_integer(bucket,"suppressedOccurrences"));
    cg_j_set(out,"locatedMassKg",puppy_mass_number(load64(moments)));
    if located {cg_j_set(out,"centerOfMassMm",puppy_mass_xyz(center));}
    else {
        cg_j_set(out,"centerOfMassMm",j_new(0,0));
        if center {cg_j_set(out,"locatedCenterOfMassMm",puppy_mass_xyz(center));}
    }
    return out;
}

fn puppy_mass_reason_code(reason) {
    if puppy_mass_has(reason,"Invalid massKg") {return "invalid_mass";}
    if puppy_mass_has(reason,"Invalid densityKgM3") {return "invalid_density";}
    if puppy_mass_has(reason,"Purchased item") {return "purchased_unknown_mass";}
    if puppy_mass_has(reason,"Unknown material") {return "unknown_material";}
    if puppy_mass_has(reason,"No closed solid") {return "no_solid";}
    return "unknown_mass";
}

fn puppy_mass_warn(warnings,row,code,qty,message) {
    let issue=j_object();cg_j_text(issue,"code",code);
    cg_j_text(issue,"itemId",j_string(row,"id"));cg_j_text(issue,"name",j_string(row,"name"));
    cg_j_int(issue,"quantity",qty);cg_j_text(issue,"message",message);
    j_add(warnings,0,issue);
    if !j_get(row,"mass_warning") {cg_j_text(row,"mass_warning",message);}
    return 1;
}

// Resolve a per-unit mass once. An explicit mass wins over any density.
// An occurrence can override its bill line, which can override a linked part.
fn puppy_mass_unit(row,source,unit,qty,detail) {
    let inst=0;let pt=0;let solid=0;
    if unit {inst=load64(unit);pt=load64(unit+8);solid=load64(unit+16);}
    let fixed=puppy_mass_preferred(inst,source,pt,"massKg");
    let density=puppy_mass_preferred(inst,source,pt,"densityKgM3");
    let material=j_string(inst,"material");
    if !m_len(material) {material=j_string(source,"material");}
    if !m_len(material) {material=j_string(row,"material");}
    if !m_len(material) {material=puppy_bom_part_material(pt);}
    if !m_len(material) && m_len(j_string(row,"board_id")) {material="FR-4";}
    let mass=0;let rho=0;let method="unknown";let reason="";
    if fixed {
        let pos=puppy_mass_positive(fixed);
        if pos {mass=puppy_mass_decimal(pos);method="override";}
        else {reason="Invalid massKg. Set a positive unit mass.";}
    }else {
        if density {
            rho=puppy_mass_positive(density);
            if !rho {reason="Invalid densityKgM3. Set a positive density.";}
        }else if m_eq(j_string(row,"procurement"),"purchased") {
            reason="Purchased item. Set unit mass or specify a density for a solid model.";
        }else {
            rho=puppy_mass_density(material)*1000000;
            if !rho {reason="Unknown material. Set a density or unit mass.";}
        }
        if rho {
            if solid {
                mass=f64_div(f64_mul(load64(solid),puppy_mass_decimal(rho)),f64_from_i64(1000000000));
                method="material";if density {method="density";}
            }else {reason="No closed solid. Set unit mass or repair the model.";}
        }
    }
    if detail {
        cg_j_text(detail,"itemId",j_string(row,"id"));cg_j_text(detail,"name",j_string(row,"name"));
        if inst {
            cg_j_text(detail,"instanceId",j_string(inst,"id"));
            if m_len(j_string(inst,"name")) {cg_j_text(detail,"instanceName",j_string(inst,"name"));}
        }
        if pt {cg_j_text(detail,"partId",j_string(pt,"id"));}
        if source && source!=pt {cg_j_text(detail,"sourceId",j_string(source,"id"));}
        if m_len(material) {cg_j_text(detail,"material",material);}
        if rho {cg_j_set(detail,"densityKgM3",cg_json_number(rho));}
        if solid {
            cg_j_set(detail,"volumeMm3",puppy_mass_number(load64(solid)));
            cg_j_set(detail,"surfaceAreaMm2",puppy_mass_f64_json(load64(solid+80)));
            cg_j_set(detail,"centroidMm",puppy_mass_xyz(solid+8));
            if f64_gt(mass,0) && f64_gt(load64(solid),0) {
                let iscale=f64_div(mass,load64(solid));
                let ip=m_take(48);let ik=0;
                while ik<48 {store64(ip+ik,f64_mul(load64(solid+88+ik),iscale));ik=ik+8;}
                cg_j_set(detail,"inertiaTensorKgM2",puppy_mass_i6_json(ip,cad_f64_pow10(-6)));
            }
        }
        cg_j_int(detail,"quantity",qty);cg_j_text(detail,"massSource",method);
        if f64_gt(mass,0) {
            cg_j_set(detail,"unitMassKg",puppy_mass_number(mass));
            cg_j_set(detail,"massKg",puppy_mass_number(f64_mul(mass,f64_from_i64(qty))));
        }else {cg_j_set(detail,"massKg",j_new(0,0));cg_j_text(detail,"warning",reason);}
    }
    let result=m_take(32);store64(result,mass);store64(result+8,rho);
    store64(result+16,method);store64(result+24,reason);
    return result;
}

fn puppy_mass_dist_bucket(groups,order,key) {
    let b=j_integer(groups,key);
    if !b {
        b=puppy_mass_bucket();
        cg_j_int(groups,key,b);
        cg_push(order,key);
    }
    return b;
}

fn puppy_mass_dist_array(groups,order,key_name,total_known) {
    let out=j_array();let cnt=cg_count(order);
    if !cnt {return out;}
    let used=m_take(cnt);gui__zero(used,cnt);
    let hundred=f64_from_i64(100);let picked=0;
    while picked<cnt {
        let best=-1;let best_m=0;let i=0;
        while i<cnt {
            if !load8(used+i) {
                let m=j_integer(j_integer(groups,cg_at(order,i)),"known");
                if best<0 || f64_gt(m,best_m) {best=i;best_m=m;}
            }
            i=i+1;
        }
        store8(used+best,1);
        let key=cg_at(order,best);let b=j_integer(groups,key);
        let known=j_integer(b,"known");let unknown=j_integer(b,"unknown");
        let share=0;
        if f64_gt(total_known,0) {share=f64_mul(f64_div(known,total_known),hundred);}
        let entry=j_object();
        cg_j_text(entry,key_name,key);
        cg_j_int(entry,"lineCount",j_integer(b,"lineCount"));
        cg_j_int(entry,"quantity",j_integer(b,"qty"));
        cg_j_set(entry,"knownMassKg",puppy_mass_number(known));
        cg_j_set(entry,"sharePercent",puppy_mass_number(share));
        cg_j_int(entry,"unknownMassQuantity",unknown);
        let center=puppy_mass_center(j_integer(b,"moments"));
        if !unknown && center {cg_j_set(entry,"centerOfMassMm",puppy_mass_xyz(center));}
        j_add(out,0,entry);
        picked=picked+1;
    }
    return out;
}

fn puppy_mass_balance_json(bounds,center,located) {
    if !load64(bounds) || !center {return 0;}
    let one=f64_from_i64(1);let half=f64_div(one,f64_from_i64(2));let hundred=f64_from_i64(100);
    let min_v=bounds+8;let max_v=bounds+32;
    let size_v=cg_v(f64_sub(load64(max_v),load64(min_v)),
        f64_sub(load64(max_v+8),load64(min_v+8)),
        f64_sub(load64(max_v+16),load64(min_v+16)));
    let bjson=j_object();
    cg_j_set(bjson,"minMm",puppy_mass_xyz(min_v));
    cg_j_set(bjson,"maxMm",puppy_mass_xyz(max_v));
    cg_j_set(bjson,"sizeMm",puppy_mass_xyz(size_v));
    let frac=m_take(24);let span=j_object();let k=0;
    while k<3 {
        let off=k*8;let lo=load64(min_v+off);let len=load64(size_v+off);let cg=load64(center+off);
        let f=half;
        if f64_gt(len,0) {f=f64_div(f64_sub(cg,lo),len);}
        store64(frac+off,f);
        let pair=j_array();
        j_add(pair,0,puppy_mass_number(f64_mul(f64_sub(one,f),hundred)));
        j_add(pair,0,puppy_mass_number(f64_mul(f,hundred)));
        let axis="x";if k==1 {axis="y";}else if k==2 {axis="z";}
        cg_j_set(span,axis,pair);
        k=k+1;
    }
    let out=j_object();
    cg_j_set(out,"complete",j_new(5,located));
    cg_j_set(out,"boundsMm",bjson);
    cg_j_set(out,"cgFraction",puppy_mass_xyz(frac));
    cg_j_set(out,"spanBalancePercent",span);
    return out;
}

fn puppy_mass_linked_parts(project,assembly) {
    let linked=j_object();
    if cad_project_is_studio(project) {return linked;}
    let bom_obj=j_get(project,"bom");
    if bom_obj {
        let crow=pc_first(j_get(bom_obj,"items"));
        while crow {
            let pid=j_string(crow,"part_id");
            if m_len(pid) && !j_value(j_get(crow,"exclude_from_bom")) {cg_j_int(linked,pid,1);}
            crow=load64(crow+24);
        }
    }
    if assembly {
        let act=pc_first(j_get(j_get(assembly,"data"),"actuators"));
        while act {
            let apid=j_string(act,"part_id");
            if m_len(apid) && !j_value(j_get(act,"exclude_from_bom")) {cg_j_int(linked,apid,1);}
            act=load64(act+24);
        }
    }
    return linked;
}

fn puppy_mass_evaluate(project,assembly_filter,active_mesh,out_bom_ptr,include_instances) {
    if !project {return 0;}
    let is_studio=cad_project_is_studio(project);
    let assembly=puppy_mass_assembly(project,assembly_filter);
    if cg_error {return 0;}
    let bom_filter=assembly_filter;
    if !m_len(bom_filter) && assembly && !is_studio {bom_filter=j_string(assembly,"id");}
    let sources=j_object();
    let bom=puppy_bom_build_with_sources(project,bom_filter,sources);
    if !bom || cg_error {return 0;}
    let linked_parts=puppy_mass_linked_parts(project,assembly);
    let active=cad_project_item(project);
    let reused_mesh=0;
    if active_mesh {
        if is_studio || (assembly && assembly==active) || (!assembly && m_eq(j_string(active,"type"),"part")) {
            reused_mesh=active_mesh;
        }
    }
    let solids=puppy_mass_solids(project,assembly,reused_mesh);
    if !solids || cg_error {return 0;}
    let bucket=puppy_mass_bucket();
    let located_bounds=puppy_mass_bounds_new();
    let inertia_items=cg_array();
    let warnings=j_array();
    let lines=j_array();
    let occurrences=0;if include_instances {occurrences=j_array();}
    let by_kind=j_object();let kind_order=cg_array();
    let by_cat=j_object();let cat_order=cg_array();
    let groups=puppy_mass_units(project,assembly,solids,bucket,linked_parts);
    let elec=puppy_netlist_electrical(project);

    let row=pc_first(j_get(bom,"items"));
    while row {
        let rid=j_string(row,"id");let pid=j_string(row,"part_id");let bid=j_string(row,"board_id");
        let qty=j_integer(row,"quantity");if qty<1 {qty=1;}
        let kd=j_string(row,"kind");if !m_len(kd) {kd="hardware";}
        let cat=j_string(row,"category");if !m_len(cat) {cat="Uncategorized";}
        let kb=puppy_mass_dist_bucket(by_kind,kind_order,kd);
        let cb=puppy_mass_dist_bucket(by_cat,cat_order,cat);
        cg_j_int(kb,"lineCount",j_integer(kb,"lineCount")+1);
        cg_j_int(cb,"lineCount",j_integer(cb,"lineCount")+1);

        let units=0;
        if is_studio {
            units=j_integer(groups,m_cat("inst/",j_string(row,"references")));
            if !units && m_len(pid) {units=j_integer(groups,m_cat("part/",pid));}
        }else if m_len(pid) {units=j_integer(groups,m_cat("part/",pid));}
        else if m_len(bid) {units=j_integer(groups,m_cat("pcb/",bid));}
        let ucnt=0;if units {ucnt=cg_count(units);}

        let src_obj=0;let src_grp=0;
        if j_integer(row,"custom") {src_obj=puppy_bom_find_custom(project,rid);}
        else if is_studio {src_obj=puppy_bom_studio_source(project,row);}
        else if j_integer(sources,rid) {src_grp=j_integer(sources,rid);}
        else if m_len(bid) {src_obj=puppy_pcb_find_board(elec,bid);}
        else if m_len(pid) {src_obj=puppy_bom_find_item_rec(j_get(project,"items"),pid);}

        if !is_studio && assembly && ((m_len(pid) && ucnt!=qty) || (!m_len(pid) && m_len(bid) && ucnt>0 && ucnt!=qty)) {
            cg_j_int(bucket,"mismatches",j_integer(bucket,"mismatches")+1);
            puppy_mass_warn(warnings,row,"quantity_mismatch",qty,
                m_cat("BOM quantity (",m_cat(m_int(qty),m_cat(") does not match installed occurrences (",m_cat(m_int(ucnt),")")))));
        }

        let row_bucket=puppy_mass_bucket();
        let row_vol=0;let uniform_unit=1;let has_first_mass=0;let first_unit_mass=0;
        let has_first_method=0;let first_method="unknown";let mixed_method=0;
        let uniform_rho=-1;let first_warn_msg="";let first_warn_code="";let warn_qty=0;
        let row_mat=j_string(row,"material");

        let steps=1;let mode=0; // 0=single/unplaced, 1=units, 2=grouped sources
        if ucnt>0 {
            mode=1;steps=ucnt;if steps>qty {steps=qty;}
        }else if src_grp && cg_count(src_grp)>0 {
            mode=2;steps=cg_count(src_grp);if steps>qty {steps=qty;}
        }
        let handled=0;let s=0;
        while s<steps {
            let u=0;let src=src_obj;let uqty=1;
            if mode==1 {u=cg_at(units,s);}
            else if mode==2 {src=cg_at(src_grp,s);}
            else {uqty=qty;}
            let detail=0;if include_instances {detail=j_object();}
            let res=puppy_mass_unit(row,src,u,uqty,detail);
            let m=load64(res);let rho=load64(res+8);let meth=load64(res+16);let reason=load64(res+24);
            if include_instances {j_add(occurrences,0,detail);}
            if !m_len(row_mat) {
                if detail {row_mat=j_string(detail,"material");}
                else {
                    if u {row_mat=j_string(load64(u),"material");}
                    if !m_len(row_mat) {row_mat=j_string(src,"material");}
                    if !m_len(row_mat) && u {row_mat=puppy_bom_part_material(load64(u+8));}
                    if !m_len(row_mat) && m_len(bid) {row_mat="FR-4";}
                }
            }
            let solid=0;if u {solid=load64(u+16);}
            let center=0;
            if solid {
                let uqf=f64_from_i64(uqty);
                let sv=f64_mul(load64(solid),uqf);
                let sa=f64_mul(load64(solid+80),uqf);
                row_vol=f64_add(row_vol,sv);
                cg_j_int(bucket,"volume",f64_add(j_integer(bucket,"volume"),sv));
                cg_j_int(bucket,"area",f64_add(j_integer(bucket,"area"),sa));
                center=solid+8;
                if f64_gt(m,0) {
                    puppy_mass_bounds_merge(located_bounds,solid+32,solid+56);
                    let rec=m_take(24);
                    store64(rec,f64_mul(m,uqf));
                    store64(rec+8,solid);
                    store64(rec+16,center);
                    cg_push(inertia_items,rec);
                }
            }
            if !has_first_method {first_method=meth;has_first_method=1;}
            else if !m_eq(first_method,meth) {mixed_method=1;}
            if uniform_rho== -1 {uniform_rho=rho;}
            else if uniform_rho!=rho {uniform_rho=0;}
            if f64_gt(m,0) {
                if !has_first_mass {first_unit_mass=m;has_first_mass=1;}
                else if !f64_eq(first_unit_mass,m) {uniform_unit=0;}
            }else {
                if !m_len(first_warn_msg) {first_warn_msg=reason;first_warn_code=puppy_mass_reason_code(reason);}
                warn_qty=warn_qty+uqty;
            }
            puppy_mass_add(row_bucket,uqty,m,meth,center);
            puppy_mass_add(bucket,uqty,m,meth,center);
            puppy_mass_add(kb,uqty,m,meth,center);
            puppy_mass_add(cb,uqty,m,meth,center);
            handled=handled+uqty;
            s=s+1;
        }
        if handled<qty {
            let rem=qty-handled;
            let detail=0;if include_instances {detail=j_object();}
            let res=puppy_mass_unit(row,src_obj,0,rem,detail);
            let m=load64(res);let rho=load64(res+8);let meth=load64(res+16);let reason=load64(res+24);
            if include_instances {j_add(occurrences,0,detail);}
            if !has_first_method {first_method=meth;has_first_method=1;}
            else if !m_eq(first_method,meth) {mixed_method=1;}
            if uniform_rho== -1 {uniform_rho=rho;}
            else if uniform_rho!=rho {uniform_rho=0;}
            if f64_gt(m,0) {
                if !has_first_mass {first_unit_mass=m;has_first_mass=1;}
                else if !f64_eq(first_unit_mass,m) {uniform_unit=0;}
            }else {
                if !m_len(first_warn_msg) {first_warn_msg=reason;first_warn_code=puppy_mass_reason_code(reason);}
                warn_qty=warn_qty+rem;
            }
            puppy_mass_add(row_bucket,rem,m,meth,0);
            puppy_mass_add(bucket,rem,m,meth,0);
            puppy_mass_add(kb,rem,m,meth,0);
            puppy_mass_add(cb,rem,m,meth,0);
        }

        let row_unknown=j_integer(row_bucket,"unknown");
        let row_unlocated=j_integer(row_bucket,"unlocated");
        let row_known=j_integer(row_bucket,"known");
        let row_center=puppy_mass_center(j_integer(row_bucket,"moments"));
        if row_unknown>0 && m_len(first_warn_msg) {
            puppy_mass_warn(warnings,row,first_warn_code,warn_qty,first_warn_msg);
        }
        let row_source=first_method;
        if row_unknown==qty {row_source="unknown";}
        else if row_unknown>0 || mixed_method {row_source="mixed";}

        cg_j_text(row,"mass_source",row_source);
        if f64_gt(row_vol,0) {cg_j_set(row,"volume_mm3",puppy_mass_number(row_vol));}
        if uniform_rho>0 {cg_j_set(row,"density_kg_m3",cg_json_number(uniform_rho));}
        if !row_unknown {
            cg_j_set(row,"extended_mass_kg",puppy_mass_number(row_known));
            cg_j_set(row,"known_mass_kg",puppy_mass_number(row_known));
            if uniform_unit && has_first_mass {cg_j_set(row,"unit_mass_kg",puppy_mass_number(first_unit_mass));}
            if !row_unlocated && row_center {cg_j_set(row,"center_of_mass_mm",puppy_mass_xyz(row_center));}
        }else {
            cg_j_set(row,"extended_mass_kg",j_new(0,0));
            cg_j_set(row,"known_mass_kg",puppy_mass_number(row_known));
            cg_j_int(row,"unknown_mass_quantity",row_unknown);
        }

        let line=j_object();
        cg_j_int(line,"itemNumber",j_integer(row,"item_number"));
        cg_j_text(line,"itemId",rid);
        cg_j_text(line,"name",j_string(row,"name"));
        cg_j_text(line,"kind",kd);
        cg_j_text(line,"category",cat);
        cg_j_text(line,"procurement",j_string(row,"procurement"));
        cg_j_int(line,"quantity",qty);
        if m_len(row_mat) {cg_j_text(line,"material",row_mat);}
        if uniform_rho>0 {cg_j_set(line,"densityKgM3",cg_json_number(uniform_rho));}
        if f64_gt(row_vol,0) {cg_j_set(line,"volumeMm3",puppy_mass_number(row_vol));}
        if !row_unknown && uniform_unit && has_first_mass {cg_j_set(line,"unitMassKg",puppy_mass_number(first_unit_mass));}
        if !row_unknown {cg_j_set(line,"massKg",puppy_mass_number(row_known));}
        else {cg_j_set(line,"massKg",j_new(0,0));}
        cg_j_set(line,"knownMassKg",puppy_mass_number(row_known));
        cg_j_int(line,"unknownMassQuantity",row_unknown);
        cg_j_text(line,"massSource",row_source);
        if !row_unknown && !row_unlocated && row_center {cg_j_set(line,"centerOfMassMm",puppy_mass_xyz(row_center));}
        if m_len(j_string(row,"mass_warning")) {cg_j_text(line,"warning",j_string(row,"mass_warning"));}
        j_add(lines,0,line);

        row=load64(row+24);
    }

    let bsum=j_get(bom,"summary");
    puppy_mass_summary(bsum,bucket);
    cg_j_int(bsum,"massWarningCount",cg_j_count(warnings));
    if out_bom_ptr {store64(out_bom_ptr,bom);}

    let report=j_object();
    cg_j_text(report,"format","puppycad-mass-1");
    cg_j_text(report,"scope",j_string(bom,"scope"));
    if assembly {cg_j_text(report,"assemblyId",j_string(assembly,"id"));}
    puppy_mass_summary(report,bucket);
    cg_j_int(report,"lineCount",j_integer(bsum,"lineCount"));
    cg_j_int(report,"totalQuantity",j_integer(bucket,"qty"));
    cg_j_int(report,"warningCount",cg_j_count(warnings));
    j_add(report,"warnings",warnings);
    let total_known=j_integer(bucket,"known");
    let total_area=j_integer(bucket,"area");
    if f64_gt(total_area,0) {cg_j_set(report,"totalSurfaceAreaMm2",puppy_mass_f64_json(total_area));}
    j_add(report,"byKind",puppy_mass_dist_array(by_kind,kind_order,"kind",total_known));
    j_add(report,"byCategory",puppy_mass_dist_array(by_cat,cat_order,"category",total_known));
    let asm_center=puppy_mass_center(j_integer(bucket,"moments"));
    let located_flag=j_value(j_get(report,"massComplete")) && !j_integer(bucket,"unlocated") && asm_center!=0;
    if located_flag && cg_count(inertia_items)>0 {
        let acc_i=m_take(48);let z=0;while z<48 {store64(acc_i+z,0);z=z+8;}
        let ii=0;
        while ii<cg_count(inertia_items) {
            let rec=cg_at(inertia_items,ii);
            let pm=load64(rec);let psolid=load64(rec+8);let pcg=load64(rec+16);
            let pi6=0;
            if psolid && f64_gt(load64(psolid),0) {
                pi6=m_take(48);let isc=f64_div(pm,load64(psolid));
                let ik=0;while ik<48 {store64(pi6+ik,f64_mul(load64(psolid+88+ik),isc));ik=ik+8;}
            }
            cad_mass_inertia_combine(acc_i,pm,pi6,pcg,asm_center);
            ii=ii+1;
        }
        let s_m2=cad_f64_pow10(-6);
        cg_j_set(report,"inertiaTensorKgM2",puppy_mass_i6_json(acc_i,s_m2));
        let prin=m_take(24);let axes=m_take(72);let rgyr=m_take(24);
        if cad_mass_principal(acc_i,total_known,prin,axes,rgyr) {
            let pa=j_array();
            j_add(pa,0,puppy_mass_f64_json(f64_mul(load64(prin),s_m2)));
            j_add(pa,0,puppy_mass_f64_json(f64_mul(load64(prin+8),s_m2)));
            j_add(pa,0,puppy_mass_f64_json(f64_mul(load64(prin+16),s_m2)));
            cg_j_set(report,"principalInertiaKgM2",pa);
            cg_j_set(report,"radiiOfGyrationMm",puppy_mass_vec3_json(rgyr));
        }
    }
    let balance=puppy_mass_balance_json(located_bounds,asm_center,located_flag);
    if balance {j_add(report,"balance",balance);}
    j_add(report,"lines",lines);
    if include_instances {j_add(report,"occurrences",occurrences);}
    return report;
}

fn puppy_mass_report(project,assembly_filter,active_mesh,include_instances) {
    return puppy_mass_evaluate(project,assembly_filter,active_mesh,0,include_instances);
}

fn puppy_mass_annotate_bom(project,assembly_filter,active_mesh) {
    let bom_out=m_take(8);store64(bom_out,0);
    if !puppy_mass_evaluate(project,assembly_filter,active_mesh,bom_out,0) {return 0;}
    return load64(bom_out);
}
