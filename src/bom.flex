// Unified Bill of Materials (BOM) & COTS Component List for Native v4 and Studio .pcad.
// Aggregates mechanical parts, assemblies/actuators (e.g. smart servos), PCBs,
// grouped electrical components, and custom off-the-shelf hardware items.

global puppy_bom_open=0;
global puppy_bom_filter=0; // 0=All, 1=Mech, 2=Elec, 3=Hardware
global puppy_bom_sel_idx=0;
global puppy_bom_scroll=0;
global puppy_bom_hover=0;
global puppy_bom_tex=0;
global puppy_bom_tex_w=0;
global puppy_bom_tex_h=0;
global puppy_bom_dirty=1;
global puppy_bom_cache_gen=0;
global puppy_bom_cache_json=0;
global puppy_bom_cache_is_studio=0;
global puppy_bom_cache_flt=-1;
global puppy_bom_cache_rcnt=0;
global puppy_bom_cache_sel_idx=-1;
global puppy_bom_cache_has_sel=0;
global puppy_bom_cache_has_custom=0;
global puppy_bom_draw_scroll=-1;
global puppy_bom_draw_hover=-1;

fn puppy_bom_close_resources() {
    puppy_bom_open=0;
    puppy_bom_filter=0;
    puppy_bom_sel_idx=0;
    puppy_bom_scroll=0;
    puppy_bom_hover=0;
    puppy_bom_tex_w=0;
    puppy_bom_tex_h=0;
    puppy_bom_dirty=1;
    puppy_bom_cache_gen=0;
    if puppy_bom_cache_json {puppy_drop(puppy_bom_cache_json);puppy_bom_cache_json=0;}
    puppy_bom_cache_is_studio=0;
    puppy_bom_cache_flt=-1;
    puppy_bom_cache_rcnt=0;
    puppy_bom_cache_sel_idx=-1;
    puppy_bom_cache_has_sel=0;
    puppy_bom_cache_has_custom=0;
    puppy_bom_draw_scroll=-1;
    puppy_bom_draw_hover=-1;
    return 1;
}

fn puppy_bom_available(project) {
    return project && !puppy_sheet_scene && !puppy_reader_report && !puppy_history_rows;
}

// --- JSON & Number Helpers ---
fn puppy_bom_str_first(obj,k1,k2,k3) {
    let s=j_string(obj,k1);if m_len(s) {return s;}
    if k2 && m_len(k2) {s=j_string(obj,k2);if m_len(s) {return s;}}
    if k3 && m_len(k3) {s=j_string(obj,k3);if m_len(s) {return s;}}
    return "";
}

fn puppy_bom_val_first(obj,k1,k2,k3) {
    let v=j_get(obj,k1);if v {return v;}
    if k2 && m_len(k2) {v=j_get(obj,k2);if v {return v;}}
    if k3 && m_len(k3) {v=j_get(obj,k3);if v {return v;}}
    return 0;
}

fn puppy_bom_cents(jval) {
    if !jval {return 0;}
    let saved=cg_error;cg_error=0;
    let n=cg_number(jval);
    if !cg_error {
        cg_error=saved;
        if n<=0 {return 0;}
        return (n+5000)/10000;
    }
    cg_error=saved;
    if j_kind(jval)==2 {
        let s=j_value(jval);
        let parsed=j_parse(s);
        if parsed {return puppy_bom_cents(parsed);}
    }
    return 0;
}

fn puppy_bom_cents_text(cents) {
    if cents<0 {cents=0;}
    let dollars=cents/100;
    let rem=cents%100;
    let frac=m_int(rem);
    if rem<10 {frac=m_cat("0",frac);}
    return m_cat(m_int(dollars),m_cat(".",frac));
}

fn puppy_bom_set_cents(obj,key,cents) {
    if cents>0 {cg_j_set(obj,key,cg_json_number(cents*10000));}
    else {puppy_j_remove(obj,key);}
    return 1;
}

fn puppy_bom_set_opt_text(obj,key,val) {
    if val && m_len(val) {cg_j_text(obj,key,val);}
    else {puppy_j_remove(obj,key);}
    return 1;
}

fn puppy_bom_copy_text_field(target,tkey,src,s1,s2,s3) {
    let v=puppy_bom_val_first(src,s1,s2,s3);
    if !v {return 0;}
    if j_kind(v)==2 {
        return puppy_bom_set_opt_text(target,tkey,j_value(v));
    }
    return 0;
}

fn puppy_bom_ensure(doc) {
    let bom=j_get(doc,"bom");
    if !bom || j_kind(bom)!=4 {
        bom=j_object();
        cg_j_text(bom,"currency","USD");
        j_add(bom,"items",j_array());
        cg_j_set(doc,"bom",bom);
    }
    if !m_len(j_string(bom,"currency")) {cg_j_text(bom,"currency","USD");}
    if !j_get(bom,"items") || j_kind(j_get(bom,"items"))!=3 {
        cg_j_set(bom,"items",j_array());
    }
    return bom;
}

fn puppy_bom_apply_sourcing(target,src) {
    if !target || !src {return 0;}
    let proc=j_string(src,"procurement");
    if m_len(proc) {
        if !m_eq(proc,"manufactured") && !m_eq(proc,"purchased") {
            cg_fail("BOM procurement must be 'manufactured' or 'purchased'");return 0;
        }
        cg_j_text(target,"procurement",proc);
    }
    puppy_bom_copy_text_field(target,"manufacturer",src,"manufacturer","mfg","");
    puppy_bom_copy_text_field(target,"part_number",src,"part_number","partNumber","mpn");
    puppy_bom_copy_text_field(target,"supplier",src,"supplier","vendor","");
    puppy_bom_copy_text_field(target,"supplier_sku",src,"supplier_sku","supplierSku","sku");
    puppy_bom_copy_text_field(target,"material",src,"material","","");
    puppy_bom_copy_text_field(target,"category",src,"category","","");
    puppy_bom_copy_text_field(target,"description",src,"description","desc","");
    puppy_bom_copy_text_field(target,"datasheet",src,"datasheet","","");
    puppy_bom_copy_text_field(target,"notes",src,"notes","","");
    let cv=puppy_bom_val_first(src,"unit_cost","unitCost","");
    if cv {
        let cents=puppy_bom_cents(cv);
        puppy_bom_set_cents(target,"unit_cost",cents);
    }
    let exv=puppy_bom_val_first(src,"exclude_from_bom","excludeFromBom","");
    if exv {
        if j_value(exv) {j_add(target,"exclude_from_bom",j_new(5,1));}
        else {puppy_j_remove(target,"exclude_from_bom");}
    }
    let pid=puppy_bom_str_first(src,"part_id","partId","");
    if puppy_bom_val_first(src,"part_id","partId","") {puppy_bom_set_opt_text(target,"part_id",pid);}
    let aid=puppy_bom_str_first(src,"actuator_id","actuatorId","");
    if puppy_bom_val_first(src,"actuator_id","actuatorId","") {puppy_bom_set_opt_text(target,"actuator_id",aid);}
    let cid=puppy_bom_str_first(src,"component_id","componentId","");
    if puppy_bom_val_first(src,"component_id","componentId","") {puppy_bom_set_opt_text(target,"component_id",cid);}
    if !puppy_mass_apply(target,src) {return 0;}
    return 1;
}

// --- Recursive Native Item & Target Lookup ---
fn puppy_bom_find_item_rec(items,wanted) {
    if !items || !wanted || !m_len(wanted) {return 0;}
    let it=pc_first(items);
    while it {
        if m_eq(j_string(it,"kind"),"folder") {
            let sub=puppy_bom_find_item_rec(j_get(it,"items"),wanted);
            if sub {return sub;}
        }else {
            if m_eq(j_string(it,"id"),wanted) || m_eq(j_string(it,"name"),wanted) {return it;}
        }
        it=load64(it+24);
    }
    return 0;
}

fn puppy_bom_collect_items_rec(items,want_type,out_arr) {
    if !items {return 0;}
    let it=pc_first(items);
    while it {
        if m_eq(j_string(it,"kind"),"folder") {
            puppy_bom_collect_items_rec(j_get(it,"items"),want_type,out_arr);
        }else {
            if !want_type || !m_len(want_type) || m_eq(j_string(it,"type"),want_type) {
                cg_push(out_arr,it);
            }
        }
        it=load64(it+24);
    }
    return 1;
}

fn puppy_bom_find_actuator(doc,wanted) {
    if !wanted || !m_len(wanted) {return 0;}
    let asms=cg_array();
    puppy_bom_collect_items_rec(j_get(doc,"items"),"assembly",asms);
    let ai=0;
    while ai<cg_count(asms) {
        let asm=cg_at(asms,ai);
        let data=j_get(asm,"data");
        let want_mid="";
        let m=pc_first(j_get(data,"mates"));
        while m && !m_len(want_mid) {
            if m_eq(j_string(m,"id"),wanted) || m_eq(j_string(m,"name"),wanted) {want_mid=j_string(m,"id");}
            m=load64(m+24);
        }
        let act=pc_first(j_get(data,"actuators"));
        while act {
            if m_eq(j_string(act,"id"),wanted) || m_eq(j_string(act,"name"),wanted)
                || m_eq(j_string(act,"mateId"),wanted)
                || (m_len(want_mid) && m_eq(j_string(act,"mateId"),want_mid)) {
                return act;
            }
            act=load64(act+24);
        }
        ai=ai+1;
    }
    return 0;
}

fn puppy_bom_find_custom(doc,wanted) {
    if !wanted || !m_len(wanted) {return 0;}
    let bom=j_get(doc,"bom");
    if !bom {return 0;}
    let row=pc_first(j_get(bom,"items"));
    while row {
        if m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn puppy_bom_find_instance(doc,wanted,asm_wanted) {
    if !doc || !wanted || !m_len(wanted) {return 0;}
    if cad_project_is_studio(doc) {
        return pc_find(j_get(j_get(doc,"assembly"),"instances"),wanted);
    }
    let asm=puppy_mass_assembly(doc,asm_wanted);
    if !asm {return 0;}
    return puppy_live_find_instance(asm,wanted);
}

fn puppy_bom_find_target(doc,wanted,kind_hint) {
    if !doc || !wanted || !m_len(wanted) {return 0;}
    if m_eq(kind_hint,"instance") || m_eq(kind_hint,"occurrence") {
        return puppy_bom_find_instance(doc,wanted,"");
    }
    if cad_project_is_studio(doc) {
        if m_eq(kind_hint,"board") || m_eq(kind_hint,"pcb") {
            let b=puppy_pcb_find_board(j_get(doc,"electrical"),wanted);
            if b {return b;}
        }
        if m_eq(kind_hint,"component") || m_eq(kind_hint,"electrical") {
            let c=puppy_netlist_find_component(j_get(doc,"electrical"),wanted);
            if c {return c;}
        }
        let p=pc_find(j_get(doc,"parts"),wanted);
        if p {return p;}
        let asm=j_get(doc,"assembly");
        if asm && (m_eq(j_string(asm,"id"),wanted) || m_eq(j_string(asm,"name"),wanted)) {return asm;}
        let b2=puppy_pcb_find_board(j_get(doc,"electrical"),wanted);
        if b2 {return b2;}
        return puppy_netlist_find_component(j_get(doc,"electrical"),wanted);
    }
    if m_eq(kind_hint,"actuator") || m_eq(kind_hint,"servo") {
        let a=puppy_bom_find_actuator(doc,wanted);
        if a {return a;}
    }
    if m_eq(kind_hint,"board") || m_eq(kind_hint,"pcb") || m_eq(kind_hint,"pcb-assembly") {
        let b=puppy_pcb_find_board(puppy_netlist_electrical(doc),wanted);
        if b {return b;}
    }
    if m_eq(kind_hint,"component") || m_eq(kind_hint,"electrical") {
        let c=puppy_netlist_find_component(puppy_netlist_electrical(doc),wanted);
        if c {return c;}
    }
    if m_eq(kind_hint,"hardware") || m_eq(kind_hint,"bom") || m_eq(kind_hint,"custom") {
        let bi=puppy_bom_find_custom(doc,wanted);
        if bi {return bi;}
    }
    if m_eq(kind_hint,"part") || m_eq(kind_hint,"assembly") || m_eq(kind_hint,"mechanical") {
        let it=puppy_bom_find_item_rec(j_get(doc,"items"),wanted);
        if it {return it;}
    }
    let it=puppy_bom_find_item_rec(j_get(doc,"items"),wanted);
    if it {return it;}
    let act=puppy_bom_find_actuator(doc,wanted);
    if act {return act;}
    let elec=puppy_netlist_electrical(doc);
    let brd=puppy_pcb_find_board(elec,wanted);
    if brd {return brd;}
    let comp=puppy_netlist_find_component(elec,wanted);
    if comp {return comp;}
    return puppy_bom_find_custom(doc,wanted);
}

fn puppy_bom_set_meta(doc,op) {
    let hint=j_string(op,"kind");if !m_len(hint) {hint=j_string(op,"targetKind");}
    let w=j_string(op,"target");
    if !m_len(w) && m_len(j_string(op,"instance")) {w=j_string(op,"instance");if !m_len(hint) {hint="instance";}}
    if !m_len(w) && m_len(j_string(op,"actuator")) {w=j_string(op,"actuator");if !m_len(hint) {hint="actuator";}}
    if !m_len(w) && m_len(j_string(op,"board")) {w=j_string(op,"board");if !m_len(hint) {hint="board";}}
    if !m_len(w) && m_len(j_string(op,"component")) {w=j_string(op,"component");if !m_len(hint) {hint="component";}}
    if !m_len(w) && m_len(j_string(op,"assembly")) {w=j_string(op,"assembly");if !m_len(hint) {hint="assembly";}}
    if !m_len(w) && m_len(j_string(op,"part")) {w=j_string(op,"part");if !m_len(hint) {hint="part";}}
    if !m_len(w) {w=j_string(op,"id");}
    if !m_len(w) {cg_fail("set_bom_meta requires target/instance/part/actuator/board/component/id");return 0;}

    let target=0;
    if m_eq(hint,"instance") || m_eq(hint,"occurrence") {
        target=puppy_bom_find_instance(doc,w,j_string(op,"assembly"));
        if cg_error {return 0;}
    }else {
        target=puppy_bom_find_target(doc,w,hint);
    }
    if !target {cg_fail(m_cat("BOM target not found: ",w));return 0;}
    if !puppy_bom_apply_sourcing(target,op) {return 0;}
    let nm=j_string(op,"name");
    if m_len(nm) && (puppy_bom_find_actuator(doc,w)==target || puppy_bom_find_custom(doc,w)==target) {
        cg_j_text(target,"name",nm);
    }
    let part_ref=puppy_bom_str_first(op,"part_id","partId","");
    if !m_len(part_ref) {
        let pn=j_string(op,"linkedPart");
        if m_len(pn) {
            let pt=puppy_bom_find_item_rec(j_get(doc,"items"),pn);
            if pt {cg_j_text(target,"part_id",j_string(pt,"id"));}
        }
    }
    if m_len(j_string(op,"currency")) {
        let bom=puppy_bom_ensure(doc);
        cg_j_text(bom,"currency",j_string(op,"currency"));
    }
    return 1;
}

fn puppy_bom_set_mass(doc,op) {
    let hint=j_string(op,"kind");if !m_len(hint) {hint=j_string(op,"targetKind");}
    let w=j_string(op,"target");
    if !m_len(w) && m_len(j_string(op,"instance")) {w=j_string(op,"instance");if !m_len(hint) {hint="instance";}}
    if !m_len(w) && m_len(j_string(op,"actuator")) {w=j_string(op,"actuator");if !m_len(hint) {hint="actuator";}}
    if !m_len(w) && m_len(j_string(op,"board")) {w=j_string(op,"board");if !m_len(hint) {hint="board";}}
    if !m_len(w) && m_len(j_string(op,"component")) {w=j_string(op,"component");if !m_len(hint) {hint="component";}}
    if !m_len(w) && m_len(j_string(op,"part")) {w=j_string(op,"part");if !m_len(hint) {hint="part";}}
    if !m_len(w) {w=j_string(op,"id");}
    if !m_len(w) {cg_fail("set_mass requires target/instance/part/actuator/board/component/id");return 0;}
    if !j_get(op,"massKg") && !j_get(op,"densityKgM3") && !j_get(op,"material") {
        cg_fail("set_mass requires massKg, densityKgM3, or material");return 0;
    }
    let asm_wanted=j_string(op,"assembly");
    let target=0;
    if m_eq(hint,"instance") || m_eq(hint,"occurrence") {
        target=puppy_bom_find_instance(doc,w,asm_wanted);
        if cg_error {return 0;}
    }else if m_len(hint) {
        target=puppy_bom_find_target(doc,w,hint);
    }else {
        let active=cad_project_item(doc);
        if m_len(asm_wanted) {
            target=puppy_bom_find_instance(doc,w,asm_wanted);
            if cg_error {return 0;}
        }else if cad_project_is_studio(doc) || m_eq(j_string(active,"type"),"assembly") {
            let saved=cg_error;cg_error=0;
            target=puppy_bom_find_instance(doc,w,"");
            cg_error=saved;
        }
        if !target {target=puppy_bom_find_target(doc,w,"");}
    }
    if !target {cg_fail(m_cat("Mass target not found: ",w));return 0;}
    if !puppy_mass_apply(target,op) {return 0;}
    let mv=j_get(op,"material");
    if mv {
        if j_kind(mv)==0 || (j_kind(mv)==2 && !m_len(j_value(mv))) {puppy_j_remove(target,"material");}
        else if j_kind(mv)==2 {cg_j_text(target,"material",j_value(mv));}
        else {cg_fail("material must be a string or null to clear");return 0;}
    }
    return 1;
}

fn puppy_bom_next_id(items,prefix) {
    let idx=1;
    while 1 {
        let cand=m_cat(prefix,m_int(idx));
        let taken=0;
        let row=pc_first(items);
        while row && !taken {
            if m_eq(j_string(row,"id"),cand) {taken=1;}
            row=load64(row+24);
        }
        if !taken {return cand;}
        idx=idx+1;
    }
    return "bom-1";
}

fn puppy_bom_add_item(doc,op,out_id_ptr) {
    if cad_project_is_studio(doc) {cg_fail("add_bom_item requires a native v4 project");return 0;}
    let bom=puppy_bom_ensure(doc);
    if m_len(j_string(op,"currency")) {cg_j_text(bom,"currency",j_string(op,"currency"));}
    let items=j_get(bom,"items");
    let id=j_string(op,"id");
    let target=0;
    if m_len(id) {target=puppy_bom_find_custom(doc,id);}
    let nm=j_string(op,"name");
    if !target && !m_len(nm) {cg_fail("add_bom_item requires 'name'");return 0;}
    if !target {
        if !m_len(id) {id=puppy_bom_next_id(items,"bom-");}
        target=j_object();
        cg_j_text(target,"id",id);
        j_add(items,0,target);
    }
    if m_len(nm) {cg_j_text(target,"name",nm);}
    let kd=j_string(op,"kind");
    if m_len(kd) {cg_j_text(target,"kind",kd);}
    else if !m_len(j_string(target,"kind")) {cg_j_text(target,"kind","hardware");}
    let qty=j_integer(op,"quantity");if qty<=0 {qty=j_integer(op,"qty");}
    if qty>0 {cg_j_int(target,"quantity",qty);}
    else if j_integer(target,"quantity")<=0 {cg_j_int(target,"quantity",1);}
    let refs=puppy_bom_str_first(op,"references","reference","ref");
    if m_len(refs) {cg_j_text(target,"references",refs);}
    let val=j_string(op,"value");if m_len(val) {cg_j_text(target,"value",val);}
    let fp=j_string(op,"footprint");if m_len(fp) {cg_j_text(target,"footprint",fp);}
    if !m_len(j_string(target,"procurement")) {cg_j_text(target,"procurement","purchased");}
    if !puppy_bom_apply_sourcing(target,op) {return 0;}
    if out_id_ptr {store64(out_id_ptr,j_string(target,"id"));}
    return 1;
}

fn puppy_bom_remove_item(doc,wanted) {
    if !wanted || !m_len(wanted) {cg_fail("remove_bom_item requires id or name");return 0;}
    let bom=j_get(doc,"bom");
    if !bom {cg_fail("Document has no BOM items");return 0;}
    let items=j_get(bom,"items");
    let target=puppy_bom_find_custom(doc,wanted);
    if !target {cg_fail(m_cat("BOM item not found: ",wanted));return 0;}
    let kept=j_array();
    let row=pc_first(items);
    while row {
        if row!=target {j_add(kept,0,j_parse(j_encode(row)));}
        row=load64(row+24);
    }
    cg_j_set(bom,"items",kept);
    return 1;
}

// --- Unified BOM Row Construction & Aggregation ---
fn puppy_bom_make_row(id,kind,cat,qty,refs,name,val,fp,mat,proc,mfg,mpn,sup,sku,cents,desc,ds,notes,pid,aid,cid,bid,editable) {
    let row=j_object();
    cg_j_text(row,"id",id);
    cg_j_text(row,"kind",kind);
    if m_len(cat) {cg_j_text(row,"category",cat);}
    if qty<=0 {qty=1;}
    cg_j_int(row,"quantity",qty);
    cg_j_text(row,"references",refs);
    cg_j_text(row,"name",name);
    if m_len(val) {cg_j_text(row,"value",val);}
    if m_len(fp) {cg_j_text(row,"footprint",fp);}
    if m_len(mat) {cg_j_text(row,"material",mat);}
    if !m_len(proc) {proc="purchased";}
    cg_j_text(row,"procurement",proc);
    cg_j_text(row,"manufacturer",mfg);
    cg_j_text(row,"part_number",mpn);
    if m_len(sup) {cg_j_text(row,"supplier",sup);}
    if m_len(sku) {cg_j_text(row,"supplier_sku",sku);}
    let identity="unresolved";
    if m_len(mfg) && m_len(mpn) {identity="declared";}
    cg_j_text(row,"purchasing_identity",identity);
    let ext_cents=cents*qty;
    if cents>0 {
        cg_j_set(row,"unit_cost",cg_json_number(cents*10000));
        cg_j_text(row,"unit_cost_text",puppy_bom_cents_text(cents));
        cg_j_set(row,"extended_cost",cg_json_number(ext_cents*10000));
        cg_j_text(row,"extended_cost_text",puppy_bom_cents_text(ext_cents));
    }
    if m_len(desc) {cg_j_text(row,"description",desc);}
    if m_len(ds) {cg_j_text(row,"datasheet",ds);}
    if m_len(notes) {cg_j_text(row,"notes",notes);}
    if m_len(pid) {cg_j_text(row,"part_id",pid);}
    if m_len(aid) {cg_j_text(row,"actuator_id",aid);}
    if m_len(cid) {cg_j_text(row,"component_id",cid);}
    if m_len(bid) {cg_j_text(row,"board_id",bid);}
    cg_j_int(row,"_cents",ext_cents);
    cg_j_int(row,"_custom",editable);
    return row;
}

fn puppy_bom_part_material(part) {
    let m=j_string(part,"material");if m_len(m) {return m;}
    let data=j_get(part,"data");
    if data {
        m=j_string(data,"material");
        if m_len(m) {return m;}
    }
    return "";
}

fn puppy_bom_studio_source(project,src_row) {
    let cid=j_string(src_row,"component_id");
    if m_len(cid) {return puppy_netlist_find_component(j_get(project,"electrical"),cid);}
    let bid=j_string(src_row,"board_id");
    if m_len(bid) {return puppy_pcb_find_board(j_get(project,"electrical"),bid);}
    let pid=j_string(src_row,"part_id");
    if m_len(pid) {return pc_find(j_get(project,"parts"),pid);}
    return 0;
}

fn puppy_bom_append_summary(raw_arr,currency,scope) {
    let out=j_object();
    cg_j_text(out,"format","puppycad-bom-1");
    cg_j_text(out,"scope",scope);
    cg_j_text(out,"currency",currency);

    let items=j_array();
    let total_qty=0;
    let mech_n=0;let act_n=0;let pcb_n=0;let elec_n=0;let hw_n=0;
    let decl_n=0;let unres_n=0;let total_cents=0;

    let i=0;let cnt=cg_count(raw_arr);
    while i<cnt {
        let row=cg_at(raw_arr,i);
        cg_j_int(row,"item_number",i+1);
        let ext_cents=j_integer(row,"_cents");
        let is_custom=j_integer(row,"_custom");
        puppy_j_remove(row,"_cents");
        puppy_j_remove(row,"_custom");
        if is_custom {cg_j_int(row,"custom",1);}

        let qty=j_integer(row,"quantity");
        let kd=j_string(row,"kind");
        total_qty=total_qty+qty;
        total_cents=total_cents+ext_cents;
        if m_eq(j_string(row,"purchasing_identity"),"declared") {decl_n=decl_n+1;}
        else {unres_n=unres_n+1;}

        if m_eq(kd,"mechanical") {mech_n=mech_n+1;}
        else if m_eq(kd,"actuator") {act_n=act_n+1;}
        else if m_eq(kd,"pcb-assembly") {pcb_n=pcb_n+1;}
        else if m_eq(kd,"electrical") {elec_n=elec_n+1;}
        else {hw_n=hw_n+1;}

        j_add(items,0,row);
        i=i+1;
    }

    let sum=j_object();
    cg_j_int(sum,"lineCount",cnt);
    cg_j_int(sum,"totalQuantity",total_qty);
    cg_j_int(sum,"mechanicalLines",mech_n);
    cg_j_int(sum,"actuatorLines",act_n);
    cg_j_int(sum,"pcbLines",pcb_n);
    cg_j_int(sum,"electricalLines",elec_n);
    cg_j_int(sum,"hardwareLines",hw_n);
    cg_j_int(sum,"declaredSourcingCount",decl_n);
    cg_j_int(sum,"unresolvedSourcingCount",unres_n);
    cg_j_set(sum,"totalCost",cg_json_number(total_cents*10000));
    cg_j_text(sum,"totalCostText",puppy_bom_cents_text(total_cents));

    j_add(out,"summary",sum);
    j_add(out,"items",items);
    return out;
}

fn puppy_bom_build(project,assembly_filter) {
    return puppy_bom_build_with_sources(project,assembly_filter,0);
}

// A usage check needs each original design object in grouped rows. Keep this
// ephemeral index out of the public bill and its exports.
fn puppy_bom_build_with_sources(project,assembly_filter,sources) {
    if !project {return 0;}
    let raw=cg_array();
    let currency="USD";
    let scope=j_string(project,"name");
    if !m_len(scope) && !cad_project_is_studio(project) {scope=j_string(cad_project_item(project),"name");}
    if !m_len(scope) && puppy_path {scope=puppy_document_name(project);}
    if !m_len(scope) {scope="Design";}

    if cad_project_is_studio(project) {
        let asm=j_get(project,"assembly");
        if asm && m_len(j_string(asm,"name")) {scope=j_string(asm,"name");}
        let resolved=pcad_resolve(j_parse(j_encode(project)));
        if resolved {
            let sbom=pdb_product(resolved);
            if sbom && !j_get(sbom,"error") {
                let srow=pc_first(j_get(sbom,"items"));
                while srow {
                    let sk=j_string(srow,"kind");
                    let kd="hardware";
                    if m_eq(sk,"mechanical-occurrence") {kd="mechanical";}
                    else if m_eq(sk,"pcb-assembly") {kd="pcb-assembly";}
                    else if m_eq(sk,"electrical-component") {kd="electrical";}
                    let src=puppy_bom_studio_source(project,srow);
                    let proc=j_string(srow,"procurement");
                    if !m_len(proc) && src {proc=j_string(src,"procurement");}
                    if !m_len(proc) {
                        if m_eq(kd,"mechanical") || m_eq(kd,"pcb-assembly") {proc="manufactured";}
                        else {proc="purchased";}
                    }
                    let nm=j_string(srow,"name");
                    let val=j_string(srow,"value");
                    if !m_len(nm) {nm=val;}
                    if !m_len(nm) {nm=j_string(srow,"id");}
                    let refs=j_string(srow,"reference");
                    if !m_len(refs) {refs=j_string(srow,"occurrence");}
                    let mfg=j_string(srow,"manufacturer");
                    let mpn=j_string(srow,"part_number");
                    let sup="";let sku="";let cat="";let desc="";let ds="";let notes="";let fp="";
                    let cents=0;
                    if src {
                        if !m_len(mfg) {mfg=j_string(src,"manufacturer");}
                        if !m_len(mpn) {mpn=j_string(src,"part_number");}
                        sup=j_string(src,"supplier");sku=j_string(src,"supplier_sku");
                        cat=j_string(src,"category");desc=j_string(src,"description");
                        ds=j_string(src,"datasheet");notes=j_string(src,"notes");
                        fp=j_string(src,"footprint");
                        cents=puppy_bom_cents(j_get(src,"unit_cost"));
                    }
                    cg_push(raw,puppy_bom_make_row(
                        j_string(srow,"id"),kd,cat,j_integer(srow,"quantity"),refs,nm,val,fp,
                        j_string(srow,"material"),proc,mfg,mpn,sup,sku,cents,desc,ds,notes,
                        j_string(srow,"part_id"),"",j_string(srow,"component_id"),j_string(srow,"board_id"),0));
                    srow=load64(srow+24);
                }
                return puppy_bom_append_summary(raw,currency,scope);
            }
        }
        cg_error=0;
        return puppy_bom_append_summary(raw,currency,scope);
    }

    // Native v4 path
    let bom_obj=j_get(project,"bom");
    if bom_obj && m_len(j_string(bom_obj,"currency")) {currency=j_string(bom_obj,"currency");}

    let target_asm=0;
    let all_asms=cg_array();
    puppy_bom_collect_items_rec(j_get(project,"items"),"assembly",all_asms);
    if assembly_filter && m_len(assembly_filter) {
        target_asm=puppy_bom_find_item_rec(j_get(project,"items"),assembly_filter);
        if target_asm && !m_eq(j_string(target_asm,"type"),"assembly") {target_asm=0;}
    }
    if !target_asm {
        let active=cad_project_item(project);
        if active && m_eq(j_string(active,"type"),"assembly") {target_asm=active;}
    }
    if !target_asm && cg_count(all_asms)>0 {target_asm=cg_at(all_asms,0);}
    if target_asm && m_len(j_string(target_asm,"name")) {scope=j_string(target_asm,"name");}

    // Track custom BOM cross-links so linked 3D parts / actuators / electrical components aren't double-counted.
    let linked_parts=j_object();
    let linked_acts=j_object();
    let linked_comps=j_object();
    if bom_obj {
        let crow=pc_first(j_get(bom_obj,"items"));
        while crow {
            let pid=j_string(crow,"part_id");if m_len(pid) {cg_j_int(linked_parts,pid,1);}
            let aid=j_string(crow,"actuator_id");if m_len(aid) {cg_j_int(linked_acts,aid,1);}
            let cid=j_string(crow,"component_id");if m_len(cid) {cg_j_int(linked_comps,cid,1);}
            crow=load64(crow+24);
        }
    }
    // Also suppress duplicate mechanical row if an actuator explicitly references its 3D STEP part via part_id.
    if target_asm {
        let act=pc_first(j_get(j_get(target_asm,"data"),"actuators"));
        while act {
            let apid=j_string(act,"part_id");
            if m_len(apid) && !j_value(j_get(act,"exclude_from_bom")) {cg_j_int(linked_parts,apid,1);}
            act=load64(act+24);
        }
    }

    // 1. Collect mechanical parts / assembly occurrences + board instance counts
    let all_parts=cg_array();
    puppy_bom_collect_items_rec(j_get(project,"items"),"part",all_parts);
    let elec=puppy_netlist_electrical(project);
    let board_qty=j_object();

    if target_asm {
        let part_qty=j_object();
        let part_refs=j_object();
        let part_order=cg_array();
        let inst=pc_first(j_get(j_get(target_asm,"data"),"instances"));
        while inst {
            if !j_value(j_get(inst,"suppressed")) && !j_value(j_get(inst,"exclude_from_bom")) {
                let pid=j_string(inst,"partId");
                if m_len(pid) {
                    let q=j_integer(part_qty,pid);
                    if q==0 {cg_push(part_order,pid);}
                    cg_j_int(part_qty,pid,q+1);
                    let rn=j_string(inst,"name");if !m_len(rn) {rn=j_string(inst,"id");}
                    let prev=j_string(part_refs,pid);
                    if m_len(prev) {cg_j_text(part_refs,pid,m_cat(prev,m_cat(", ",rn)));}
                    else {cg_j_text(part_refs,pid,rn);}
                }
            }
            inst=load64(inst+24);
        }
        let pi=0;
        while pi<cg_count(part_order) {
            let pid=cg_at(part_order,pi);
            let pt=puppy_bom_find_item_rec(j_get(project,"items"),pid);
            let qty=j_integer(part_qty,pid);
            if pt && !j_value(j_get(pt,"exclude_from_bom")) {
                let bid=j_string(pt,"pcbBoardId");
                if m_len(bid) && elec && puppy_pcb_find_board(elec,bid) {
                    cg_j_int(board_qty,bid,j_integer(board_qty,bid)+qty);
                }else if !j_get(linked_parts,pid) {
                    let proc=j_string(pt,"procurement");
                    if !m_len(proc) {proc="manufactured";}
                    let kd="mechanical";
                    if m_eq(proc,"purchased") {kd="hardware";}
                    cg_push(raw,puppy_bom_make_row(
                        m_cat("part/",pid),kd,j_string(pt,"category"),qty,
                        j_string(part_refs,pid),j_string(pt,"name"),"","",
                        puppy_bom_part_material(pt),proc,
                        j_string(pt,"manufacturer"),j_string(pt,"part_number"),
                        j_string(pt,"supplier"),j_string(pt,"supplier_sku"),
                        puppy_bom_cents(j_get(pt,"unit_cost")),
                        j_string(pt,"description"),j_string(pt,"datasheet"),j_string(pt,"notes"),
                        pid,"","","",0));
                }
            }
            pi=pi+1;
        }
    }else {
        let pi=0;
        while pi<cg_count(all_parts) {
            let pt=cg_at(all_parts,pi);
            let pid=j_string(pt,"id");
            if !j_value(j_get(pt,"exclude_from_bom")) {
                let bid=j_string(pt,"pcbBoardId");
                if m_len(bid) && elec && puppy_pcb_find_board(elec,bid) {
                    cg_j_int(board_qty,bid,j_integer(board_qty,bid)+1);
                }else if !j_get(linked_parts,pid) {
                    let proc=j_string(pt,"procurement");
                    if !m_len(proc) {proc="manufactured";}
                    let kd="mechanical";
                    if m_eq(proc,"purchased") {kd="hardware";}
                    cg_push(raw,puppy_bom_make_row(
                        m_cat("part/",pid),kd,j_string(pt,"category"),1,
                        j_string(pt,"name"),j_string(pt,"name"),"","",
                        puppy_bom_part_material(pt),proc,
                        j_string(pt,"manufacturer"),j_string(pt,"part_number"),
                        j_string(pt,"supplier"),j_string(pt,"supplier_sku"),
                        puppy_bom_cents(j_get(pt,"unit_cost")),
                        j_string(pt,"description"),j_string(pt,"datasheet"),j_string(pt,"notes"),
                        pid,"","","",0));
                }
            }
            pi=pi+1;
        }
    }

    // 2. Actuators / Smart Servos (grouped by mfg + part_number + display name)
    if target_asm {
        let act_groups=j_object();
        let act_keys=cg_array();
        let act=pc_first(j_get(j_get(target_asm,"data"),"actuators"));
        while act {
            let aid=j_string(act,"id");
            if !j_value(j_get(act,"exclude_from_bom")) && !j_get(linked_acts,aid) {
                let aname=j_string(act,"name");
                if !m_len(aname) {
                    let atype=j_string(act,"type");if !m_len(atype) {atype="servo";}
                    aname=m_cat("Servo Actuator (",m_cat(atype,")"));
                }
                let mfg=j_string(act,"manufacturer");
                let mpn=j_string(act,"part_number");
                let gkey=m_cat(mfg,m_cat("|",m_cat(mpn,m_cat("|",aname))));
                let grp=j_integer(act_groups,gkey);
                if !grp {
                    grp=cg_array();
                    cg_j_int(act_groups,gkey,grp);
                    cg_push(act_keys,gkey);
                }
                cg_push(grp,act);
            }
            act=load64(act+24);
        }
        let gi=0;
        while gi<cg_count(act_keys) {
            let gkey=cg_at(act_keys,gi);
            let grp=j_integer(act_groups,gkey);
            let first=cg_at(grp,0);
            let qty=cg_count(grp);
            let refs="";let ri=0;
            while ri<qty {
                let rname=j_string(cg_at(grp,ri),"id");
                if m_len(refs) {refs=m_cat(refs,m_cat(", ",rname));}else {refs=rname;}
                ri=ri+1;
            }
            let aname=j_string(first,"name");
            if !m_len(aname) {
                if m_len(j_string(first,"part_number")) {aname=j_string(first,"part_number");}
                else {aname=m_cat("Servo ",j_string(first,"id"));}
            }
            let cat=j_string(first,"category");if !m_len(cat) {cat="Actuator";}
            let proc=j_string(first,"procurement");if !m_len(proc) {proc="purchased";}
            let row_id=m_cat("actuator/",j_string(first,"id"));
            if sources {cg_j_int(sources,row_id,grp);}
            cg_push(raw,puppy_bom_make_row(
                row_id,"actuator",cat,qty,refs,aname,"","",
                j_string(first,"material"),proc,
                j_string(first,"manufacturer"),j_string(first,"part_number"),
                j_string(first,"supplier"),j_string(first,"supplier_sku"),
                puppy_bom_cents(j_get(first,"unit_cost")),
                j_string(first,"description"),j_string(first,"datasheet"),j_string(first,"notes"),
                j_string(first,"part_id"),j_string(first,"id"),"","",0));
            gi=gi+1;
        }
    }

    // 3. PCB Boards
    let purchased_boards=j_object();
    if elec {
        let bs=puppy_pcb_boards(elec);
        let b=pc_first(bs);
        while b {
            let bid=j_string(b,"id");
            if !j_value(j_get(b,"exclude_from_bom")) {
                let qty=j_integer(board_qty,bid);
                if qty<=0 {qty=1;}
                let proc=j_string(b,"procurement");
                if !m_len(proc) {proc="manufactured";}
                if m_eq(proc,"purchased") {cg_j_int(purchased_boards,bid,1);}
                let desc=j_string(b,"description");
                if !m_len(desc) {
                    let wh=m_take(16);puppy_pcb_board_size_um(b,wh);
                    let wmm=load64(wh)/1000;let hmm=load64(wh+8)/1000;
                    desc=m_cat(m_int(wmm),m_cat("x",m_cat(m_int(hmm)," mm, 2-layer FR-4")));
                }
                let bname=j_string(b,"name");if !m_len(bname) {bname=bid;}
                cg_push(raw,puppy_bom_make_row(
                    m_cat("pcb/",bid),"pcb-assembly","PCB",qty,bname,bname,"","","FR-4",proc,
                    j_string(b,"manufacturer"),j_string(b,"part_number"),
                    j_string(b,"supplier"),j_string(b,"supplier_sku"),
                    puppy_bom_cents(j_get(b,"unit_cost")),
                    desc,j_string(b,"datasheet"),j_string(b,"notes"),
                    "","","",bid,0));
            }
            b=load64(b+24);
        }

        // Determine if any component sits exclusively on a purchased board (collapse if so)
        let comp_board=j_object();
        let comp_unpurchased=j_object();
        let brd=pc_first(bs);
        while brd {
            let is_pur=j_get(purchased_boards,j_string(brd,"id"))!=0;
            let pl=pc_first(j_get(brd,"placements"));
            while pl {
                let cid=j_string(pl,"component_id");
                if !is_pur {cg_j_int(comp_unpurchased,cid,1);}
                cg_j_int(comp_board,cid,1);
                pl=load64(pl+24);
            }
            brd=load64(brd+24);
        }

        // 4. Electrical Components (grouped by value + footprint + mfg + part_number)
        let el_groups=j_object();
        let el_keys=cg_array();
        let comp=pc_first(j_get(elec,"components"));
        while comp {
            let cid=j_string(comp,"id");
            let on_only_pur=j_get(comp_board,cid) && !j_get(comp_unpurchased,cid);
            if !j_value(j_get(comp,"exclude_from_bom")) && !j_get(linked_comps,cid) && !on_only_pur {
                let val=j_string(comp,"value");
                let fp=j_string(comp,"footprint");
                let mfg=j_string(comp,"manufacturer");
                let mpn=j_string(comp,"part_number");
                let gkey=m_cat(val,m_cat("|",m_cat(fp,m_cat("|",m_cat(mfg,m_cat("|",mpn))))));
                if !m_len(val) && !m_len(fp) && !m_len(mpn) {
                    gkey=m_cat(gkey,m_cat("|",j_string(comp,"reference")));
                }
                let grp=j_integer(el_groups,gkey);
                if !grp {
                    grp=cg_array();
                    cg_j_int(el_groups,gkey,grp);
                    cg_push(el_keys,gkey);
                }
                cg_push(grp,comp);
            }
            comp=load64(comp+24);
        }
        let ei=0;
        while ei<cg_count(el_keys) {
            let gkey=cg_at(el_keys,ei);
            let grp=j_integer(el_groups,gkey);
            let first=cg_at(grp,0);
            let qty=cg_count(grp);
            let refs="";let ri=0;
            while ri<qty {
                let rref=j_string(cg_at(grp,ri),"reference");
                if !m_len(rref) {rref=j_string(cg_at(grp,ri),"id");}
                if m_len(refs) {refs=m_cat(refs,m_cat(", ",rref));}else {refs=rref;}
                ri=ri+1;
            }
            let val=j_string(first,"value");
            let fp=j_string(first,"footprint");
            let nm=val;if !m_len(nm) {nm=j_string(first,"part_number");}if !m_len(nm) {nm=refs;}
            let proc=j_string(first,"procurement");if !m_len(proc) {proc="purchased";}
            let cat=j_string(first,"category");if !m_len(cat) {cat="Electronic";}
            let row_id=m_cat("comp/",j_string(first,"id"));
            if sources {cg_j_int(sources,row_id,grp);}
            cg_push(raw,puppy_bom_make_row(
                row_id,"electrical",cat,qty,refs,nm,val,fp,
                j_string(first,"material"),proc,
                j_string(first,"manufacturer"),j_string(first,"part_number"),
                j_string(first,"supplier"),j_string(first,"supplier_sku"),
                puppy_bom_cents(j_get(first,"unit_cost")),
                j_string(first,"description"),j_string(first,"datasheet"),j_string(first,"notes"),
                j_string(first,"part_id"),"",j_string(first,"id"),"",0));
            ei=ei+1;
        }
    }

    // 5. Custom off-the-shelf hardware / extra BOM lines (`doc.bom.items`)
    if bom_obj {
        let row=pc_first(j_get(bom_obj,"items"));
        while row {
            if !j_value(j_get(row,"exclude_from_bom")) {
                let kd=j_string(row,"kind");if !m_len(kd) {kd="hardware";}
                let proc=j_string(row,"procurement");if !m_len(proc) {proc="purchased";}
                let qty=j_integer(row,"quantity");if qty<=0 {qty=1;}
                let nm=j_string(row,"name");if !m_len(nm) {nm=j_string(row,"id");}
                cg_push(raw,puppy_bom_make_row(
                    j_string(row,"id"),kd,j_string(row,"category"),qty,
                    j_string(row,"references"),nm,j_string(row,"value"),j_string(row,"footprint"),
                    j_string(row,"material"),proc,
                    j_string(row,"manufacturer"),j_string(row,"part_number"),
                    j_string(row,"supplier"),j_string(row,"supplier_sku"),
                    puppy_bom_cents(j_get(row,"unit_cost")),
                    j_string(row,"description"),j_string(row,"datasheet"),j_string(row,"notes"),
                    j_string(row,"part_id"),j_string(row,"actuator_id"),j_string(row,"component_id"),"",1));
            }
            row=load64(row+24);
        }
    }

    return puppy_bom_append_summary(raw,currency,scope);
}

// --- CSV & JSON Exporters ---
fn puppy_bom_csv_cell(b,text) {
    if !text || !m_len(text) {return 1;}
    let n=m_len(text);let quote=0;let i=0;
    while i<n && !quote {
        let c=load8(text+i);
        if c==44 || c==34 || c==10 || c==13 {quote=1;}
        i=i+1;
    }
    if !quote {m_append(b,text,n);return 1;}
    m_text(b,"\"");
    i=0;
    while i<n {
        let ch=load8(text+i);
        if ch==34 {m_text(b,"\"\"");}
        else {m_append(b,text+i,1);}
        i=i+1;
    }
    m_text(b,"\"");
    return 1;
}

fn puppy_bom_export_csv(project,assembly_filter) {
    let bom=puppy_mass_annotate_bom(project,assembly_filter,0);
    if !bom {return 0;}
    let b=m_buffer();
    m_text(b,"item_number,kind,category,quantity,references,name,value,footprint,material,procurement,manufacturer,part_number,supplier,supplier_sku,purchasing_identity,unit_cost,extended_cost,description,unit_mass_kg,extended_mass_kg,mass_source,mass_warning\n");
    let row=pc_first(j_get(bom,"items"));
    while row {
        m_text(b,m_int(j_integer(row,"item_number")));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"kind"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"category"));m_text(b,",");
        m_text(b,m_int(j_integer(row,"quantity")));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"references"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"name"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"value"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"footprint"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"material"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"procurement"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"manufacturer"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"part_number"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"supplier"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"supplier_sku"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"purchasing_identity"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"unit_cost_text"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"extended_cost_text"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"description"));m_text(b,",");
        puppy_bom_csv_cell(b,puppy_mass_num_text(row,"unit_mass_kg"));m_text(b,",");
        puppy_bom_csv_cell(b,puppy_mass_num_text(row,"extended_mass_kg"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"mass_source"));m_text(b,",");
        puppy_bom_csv_cell(b,j_string(row,"mass_warning"));
        m_text(b,"\n");
        row=load64(row+24);
    }
    let ptr=m_data(b);let sz=load64(b+8);
    let file=m_take(16);store64(file,ptr);store64(file+8,sz);
    return file;
}

fn puppy_bom_export_json(project,assembly_filter) {
    let bom=puppy_mass_annotate_bom(project,assembly_filter,0);
    if !bom {return 0;}
    let txt=m_cat(j_encode(bom),"\n");
    let file=m_take(16);store64(file,txt);store64(file+8,m_len(txt));
    return file;
}

// --- Interactive Full-Viewport BOM Panel ---
fn puppy_bom_filter_matches(row,flt) {
    if flt==0 {return 1;}
    let kd=j_string(row,"kind");
    if flt==1 {return m_eq(kd,"mechanical") || m_eq(kd,"actuator") || m_eq(kd,"pcb-assembly");}
    if flt==2 {return m_eq(kd,"pcb-assembly") || m_eq(kd,"electrical");}
    return m_eq(kd,"hardware") || m_eq(kd,"actuator");
}

fn puppy_bom_filtered_rows(bom,flt) {
    let out=cg_array();
    if !bom {return out;}
    let row=pc_first(j_get(bom,"items"));
    while row {
        if puppy_bom_filter_matches(row,flt) {cg_push(out,row);}
        row=load64(row+24);
    }
    return out;
}

fn puppy_bom_ensure_cache(project) {
    if !puppy_bom_cache_json || puppy_bom_cache_gen!=puppy_doc_gen {
        if !project {project=puppy_project_ro();}
        if !project {return 0;}
        let bom=puppy_mass_annotate_bom(project,"",0);
        if !bom {cg_error=0;bom=puppy_bom_build(project,"");}
        if !bom {return 0;}
        if puppy_bom_cache_json {puppy_drop(puppy_bom_cache_json);}
        puppy_bom_cache_json=puppy_snapshot(j_encode(bom));
        puppy_bom_cache_gen=puppy_doc_gen;
        puppy_bom_cache_is_studio=cad_project_is_studio(project)!=0;
        puppy_bom_cache_flt=-1;
        puppy_bom_dirty=1;
    }
    return j_parse(puppy_bom_cache_json+24);
}

fn puppy_bom_sync_meta(bom) {
    let rows=puppy_bom_filtered_rows(bom,puppy_bom_filter);
    let rcnt=cg_count(rows);
    if puppy_bom_sel_idx>=rcnt {puppy_bom_sel_idx=rcnt-1;}
    if puppy_bom_sel_idx<0 {puppy_bom_sel_idx=0;}
    let sel_row=0;
    if rcnt>0 {sel_row=cg_at(rows,puppy_bom_sel_idx);}
    puppy_bom_cache_flt=puppy_bom_filter;
    puppy_bom_cache_rcnt=rcnt;
    puppy_bom_cache_sel_idx=puppy_bom_sel_idx;
    puppy_bom_cache_has_sel=sel_row!=0;
    puppy_bom_cache_has_custom=sel_row && j_integer(sel_row,"custom")!=0;
    return rows;
}

fn puppy_bom_ensure_meta() {
    if puppy_bom_cache_json && puppy_bom_cache_gen==puppy_doc_gen
        && puppy_bom_cache_flt==puppy_bom_filter
        && puppy_bom_cache_sel_idx==puppy_bom_sel_idx {return 1;}
    let bom=puppy_bom_ensure_cache(0);
    if !bom {return 0;}
    puppy_bom_sync_meta(bom);
    return 1;
}

fn puppy_bom_open_view(project,flt,wanted) {
    if !puppy_bom_available(project) {return 0;}
    puppy_bom_open=1;
    puppy_bom_filter=flt;
    puppy_sch_open=0;puppy_netlist_open=0;puppy_pcb_open=0;puppy_mrc_open=0;puppy_pcb3d_cam_leave();
    puppy_bom_sel_idx=0;puppy_bom_scroll=0;puppy_bom_hover=0;puppy_bom_dirty=1;
    let bom=puppy_bom_ensure_cache(project);
    if wanted && m_len(wanted) && bom {
        let rows=puppy_bom_filtered_rows(bom,puppy_bom_filter);
        let i=0;let cnt=cg_count(rows);let found=0;
        while i<cnt && !found {
            let r=cg_at(rows,i);
            if m_eq(j_string(r,"id"),wanted) || m_eq(j_string(r,"name"),wanted)
                || m_eq(j_string(r,"references"),wanted) {
                puppy_bom_sel_idx=i;
                if i>=8 {puppy_bom_scroll=i-4;}
                found=1;
            }
            i=i+1;
        }
    }
    if bom {puppy_bom_sync_meta(bom);}
    puppy_toolbar_dirty=1;
    return puppy_title(project,"BOM opened");
}

fn puppy_bom_toggle(project) {
    if !puppy_bom_available(project) {return 0;}
    if puppy_bom_open {
        puppy_bom_open=0;puppy_bom_dirty=1;puppy_toolbar_dirty=1;
        return puppy_title(project,"BOM closed");
    }
    return puppy_bom_open_view(project,puppy_bom_filter,"");
}

fn puppy_bom_split_y(ph) {
    let ftr=ph-26;
    if ph<340 {return ftr;}
    let dh=148;
    if ftr-dh<140 {dh=ftr-140;}
    return ftr-dh;
}

fn puppy_bom_visible_rows(ph) {
    let sy=puppy_bom_split_y(ph);
    let avail=sy-66;
    if avail<26 {return 1;}
    return avail/26;
}

fn puppy_bom_hit_id(is_studio,has_custom,lx,ly,pw,ph,has_sel) {
    if lx<0 || lx>=pw || ly<0 || ly>=ph {return 0;}
    if ly>=7 && ly<33 {
        if lx>=64 && lx<106 {return 10;} // All
        if lx>=110 && lx<164 {return 11;} // Mech
        if lx>=168 && lx<216 {return 12;} // Elec
        if lx>=220 && lx<296 {return 13;} // Hardware
        if !is_studio && pw>=620 && lx>=pw-256 && lx<pw-198 {return 20;} // + Item
        if lx>=pw-194 && lx<pw-102 {return 21;} // Export CSV
        if lx>=pw-98 && lx<pw-10 {return 22;} // Back to 3D
        return 0;
    }
    let sy=puppy_bom_split_y(ph);
    if ly>=66 && ly<sy {
        return 100+(ly-66)/26;
    }
    if has_sel && ly>=sy+10 && ly<sy+36 {
        if !is_studio && lx>=pw-228 && lx<pw-142 {return 30;} // Make / Buy
        if has_custom && lx>=pw-138 && lx<pw-74 {return 31;} // Remove
        if lx>=pw-70 && lx<pw-14 {return 32;} // Show
    }
    return 0;
}

fn puppy_bom_kind_badge(kd) {
    if m_eq(kd,"mechanical") {return "Mech";}
    if m_eq(kd,"actuator") {return "Servo";}
    if m_eq(kd,"pcb-assembly") {return "PCB";}
    if m_eq(kd,"electrical") {return "Elec";}
    return "HW";
}

fn puppy_bom_export_path() {
    if puppy_path {
        let base=puppy_path+24;let n=m_len(base);let dot=n;let i=0;
        while i<n {
            let c=load8(base+i);
            if c==46 {dot=i;}else if c==47 {dot=n;}
            i=i+1;
        }
        return m_cat(m_slice(base,dot),".bom.csv");
    }
    return "workdir/bom-export.bom.csv";
}

fn puppy_bom_show_selected(project,row) {
    if !row {return 0;}
    let cid=j_string(row,"component_id");
    if m_len(cid) {
        puppy_bom_open=0;puppy_toolbar_dirty=1;
        return puppy_netlist_open_item(project,1,cid);
    }
    let bid=j_string(row,"board_id");
    if m_len(bid) {
        puppy_bom_open=0;puppy_toolbar_dirty=1;
        return puppy_pcb_open_board(project,bid);
    }
    let pid=j_string(row,"part_id");
    if m_len(pid) && !cad_project_is_studio(project) {
        let it=puppy_bom_find_item_rec(j_get(project,"items"),pid);
        if it {
            puppy_bom_open=0;puppy_toolbar_dirty=1;
            puppy_open_item_node(project,it);
            puppy_design_select_item(it);
            return puppy_title(project,m_cat("Opened ",puppy_bom_str_first(it,"name","id","")));
        }
    }
    return puppy_title(project,m_cat("BOM item: ",j_string(row,"name")));
}

fn puppy_bom_draw(w,h) {
    if !puppy_bom_open || !puppy_history || puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 1;}
    let r=m_take(32);if !puppy_pcb_rect(r) {return 1;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let window=load64(puppy_device);
    let pw_px=gui_pixel_width(window);let ph_px=gui_pixel_height(window);
    if pw_px<=0 || ph_px<=0 {return 1;}

    let need_rebuild=!puppy_bom_tex || puppy_bom_dirty
        || puppy_bom_cache_gen!=puppy_doc_gen
        || puppy_bom_cache_flt!=puppy_bom_filter
        || puppy_bom_cache_sel_idx!=puppy_bom_sel_idx
        || puppy_bom_draw_scroll!=puppy_bom_scroll
        || puppy_bom_draw_hover!=puppy_bom_hover
        || puppy_bom_tex_w!=pw || puppy_bom_tex_h!=ph;

    let rgb=0;
    if need_rebuild {
        let bom=puppy_bom_ensure_cache(0);if !bom {return 1;}
        let rows=puppy_bom_sync_meta(bom);
        let is_studio=puppy_bom_cache_is_studio;
        let rcnt=puppy_bom_cache_rcnt;
        let max_vis=puppy_bom_visible_rows(ph);
        if puppy_bom_scroll>rcnt-max_vis {puppy_bom_scroll=rcnt-max_vis;}
        if puppy_bom_scroll<0 {puppy_bom_scroll=0;}

        rgb=puppy_ui_framebuffer(pw*ph*4);if !rgb {return 0;}
    puppy_ui_rect(rgb,pw,ph,0,0,pw,ph,19,28,32);

    // 1. Header bar (0..40)
    puppy_ui_rect(rgb,pw,ph,0,0,pw,40,29,43,48);
    puppy_ui_rect(rgb,pw,ph,0,40,pw,1,52,74,78);
    puppy_ui_text(rgb,pw,ph,14,25,"BOM",60);
    puppy_sch_draw_btn(rgb,pw,ph,64,42,"All",puppy_bom_filter==0,puppy_bom_hover==10);
    puppy_sch_draw_btn(rgb,pw,ph,110,54,"Mech",puppy_bom_filter==1,puppy_bom_hover==11);
    puppy_sch_draw_btn(rgb,pw,ph,168,48,"Elec",puppy_bom_filter==2,puppy_bom_hover==12);
    puppy_sch_draw_btn(rgb,pw,ph,220,76,"Hardware",puppy_bom_filter==3,puppy_bom_hover==13);
    if !is_studio && pw>=620 {
        puppy_sch_draw_btn(rgb,pw,ph,pw-256,58,"+ Item",0,puppy_bom_hover==20);
    }
    puppy_sch_draw_btn(rgb,pw,ph,pw-194,92,"Export CSV",0,puppy_bom_hover==21);
    puppy_sch_draw_btn(rgb,pw,ph,pw-98,88,"Back to 3D",0,puppy_bom_hover==22);

    // 2. Column headers (41..65)
    let split_y=puppy_bom_split_y(ph);
    let show_mass=(pw>=620);
    let col_name=152;let col_spec=(pw*45)/100;if col_spec<290 {col_spec=290;}
    let col_src=pw-212;let col_mass=0;let col_cost=pw-102;
    if show_mass {
        col_src=pw-270;col_mass=pw-172;col_cost=pw-86;
        col_spec=(pw*41)/100;
        if col_spec>col_src-120 && col_src-120>=250 {col_spec=col_src-120;}
        if col_spec<250 {col_spec=250;}
    }
    puppy_ui_rect(rgb,pw,ph,0,41,pw,24,25,36,40);
    puppy_ui_rect(rgb,pw,ph,0,65,pw,1,46,66,70);
    puppy_ui_tinted_text(rgb,pw,ph,14,58,"#",40,puppy_toolbar_font,156);
    puppy_ui_tinted_text(rgb,pw,ph,46,58,"Kind",104,puppy_toolbar_font,156);
    puppy_ui_tinted_text(rgb,pw,ph,112,58,"Qty",148,puppy_toolbar_font,156);
    puppy_ui_clipped_text(rgb,pw,ph,col_name,58,"Name / Ref",col_name,col_spec-8,puppy_toolbar_font,156);
    puppy_ui_clipped_text(rgb,pw,ph,col_spec,58,"Spec / Mfg / MPN",col_spec,col_src-8,puppy_toolbar_font,156);
    let src_right=col_cost-8;if show_mass {src_right=col_mass-8;}
    puppy_ui_tinted_text(rgb,pw,ph,col_src,58,"Sourcing",src_right,puppy_toolbar_font,156);
    if show_mass {puppy_ui_tinted_text(rgb,pw,ph,col_mass,58,"Mass",col_cost-8,puppy_toolbar_font,156);}
    puppy_ui_tinted_text(rgb,pw,ph,col_cost,58,"Ext Cost",pw-10,puppy_toolbar_font,156);

    // 3. BOM Table Rows
    if rcnt<=0 {
        puppy_ui_tinted_text(rgb,pw,ph,18,92,"No BOM items match this filter — add Parts, Servos, Components, or click + Item.",pw-16,puppy_toolbar_font,164);
    }
    let vis=0;
    while vis<max_vis && puppy_bom_scroll+vis<rcnt {
        let idx=puppy_bom_scroll+vis;
        let row=cg_at(rows,idx);
        let ry=66+vis*26;
        let is_sel=(idx==puppy_bom_sel_idx);
        let is_hov=(puppy_bom_hover==100+vis);
        if is_sel {puppy_ui_rect(rgb,pw,ph,0,ry,pw,26,41,66,64);}
        else if is_hov {puppy_ui_rect(rgb,pw,ph,0,ry,pw,26,31,45,50);}
        else if vis%2==1 {puppy_ui_rect(rgb,pw,ph,0,ry,pw,26,22,32,36);}
        if is_sel {puppy_ui_rect(rgb,pw,ph,0,ry,3,26,118,196,166);}
        puppy_ui_rect(rgb,pw,ph,0,ry+25,pw,1,30,43,47);

        let kd=j_string(row,"kind");
        let br=48;let bg=76;let bb=82;
        if m_eq(kd,"actuator") {br=116;bg=82;bb=44;}
        else if m_eq(kd,"pcb-assembly") {br=42;bg=92;bb=68;}
        else if m_eq(kd,"electrical") {br=46;bg=78;bb=112;}
        else if m_eq(kd,"hardware") {br=84;bg=66;bb=106;}
        puppy_ui_rect(rgb,pw,ph,44,ry+4,54,18,br,bg,bb);
        puppy_ui_tinted_text(rgb,pw,ph,51,ry+17,puppy_bom_kind_badge(kd),96,puppy_toolbar_font,234);

        puppy_ui_tinted_text(rgb,pw,ph,14,ry+18,m_int(j_integer(row,"item_number")),42,puppy_toolbar_font,176);
        puppy_ui_tinted_text(rgb,pw,ph,114,ry+18,m_int(j_integer(row,"quantity")),148,puppy_toolbar_font,226);

        let title_str=j_string(row,"name");
        let refs=j_string(row,"references");
        if m_len(refs) && !m_eq(refs,title_str) {
            title_str=m_cat(title_str,m_cat(" [",m_cat(refs,"]")));
        }
        puppy_ui_clipped_text(rgb,pw,ph,col_name,ry+18,title_str,col_name,col_spec-8,puppy_toolbar_font,234);

        let spec="";
        let mfg=j_string(row,"manufacturer");let mpn=j_string(row,"part_number");
        if m_len(mfg) && m_len(mpn) {spec=m_cat(mfg,m_cat(" · ",mpn));}
        else if m_len(mpn) {spec=mpn;}
        else if m_len(j_string(row,"footprint")) && m_len(j_string(row,"value")) {
            spec=m_cat(j_string(row,"value"),m_cat(" / ",j_string(row,"footprint")));
        }else if m_len(j_string(row,"material")) {spec=j_string(row,"material");}
        else if m_len(j_string(row,"description")) {spec=j_string(row,"description");}
        else {spec=j_string(row,"value");}
        if !m_len(spec) {spec="-";}
        puppy_ui_clipped_text(rgb,pw,ph,col_spec,ry+18,spec,col_spec,col_src-8,puppy_toolbar_font,194);

        let proc=j_string(row,"procurement");
        let ident=j_string(row,"purchasing_identity");
        let sr=224;let sg=168;let sb=64;let slbl="Unresolved";
        if m_eq(ident,"declared") {sr=74;sg=196;sb=122;slbl="Declared";}
        else if m_eq(proc,"manufactured") {sr=96;sg=186;sb=204;slbl="Make";}
        puppy_ui_rect(rgb,pw,ph,col_src,ry+9,8,8,sr,sg,sb);
        puppy_ui_tinted_text(rgb,pw,ph,col_src+14,ry+18,slbl,src_right,puppy_toolbar_font,206);

        if show_mass {
            let mtxt=puppy_mass_fmt_kg_node(j_get(row,"extended_mass_kg"));
            if m_len(mtxt) {
                puppy_ui_clipped_text(rgb,pw,ph,col_mass,ry+18,mtxt,col_mass,col_cost-8,puppy_toolbar_font,226);
            }else {
                let kt=puppy_mass_fmt_kg_node(j_get(row,"known_mass_kg"));
                if m_len(kt) {mtxt=m_cat(kt,"+?");}else {mtxt="?";}
                puppy_ui_clipped_text_rgb(rgb,pw,ph,col_mass,ry+18,mtxt,col_mass,col_cost-8,puppy_toolbar_font,224,168,64);
            }
        }

        let ctxt=j_string(row,"extended_cost_text");
        if m_len(ctxt) {ctxt=m_cat("$",ctxt);}else {ctxt="-";}
        puppy_ui_tinted_text(rgb,pw,ph,col_cost,ry+18,ctxt,pw-10,puppy_toolbar_font,226);
        vis=vis+1;
    }

    // 4. Detail Drawer (split_y .. ph-26)
    let st_y=ph-26;
    let sel_row=0;
    if rcnt>0 && puppy_bom_sel_idx<rcnt {sel_row=cg_at(rows,puppy_bom_sel_idx);}
    if split_y<st_y {
        puppy_ui_rect(rgb,pw,ph,0,split_y,pw,1,52,74,78);
        puppy_ui_rect(rgb,pw,ph,0,split_y+1,pw,st_y-split_y-1,24,34,38);
        if sel_row {
            let hdr_r=pw-14;if pw>=540 {hdr_r=pw-240;}
            let dtitle=m_cat("#",m_cat(m_int(j_integer(sel_row,"item_number")),m_cat("  ",j_string(sel_row,"name"))));
            if m_len(j_string(sel_row,"category")) {dtitle=m_cat(dtitle,m_cat("  ·  ",j_string(sel_row,"category")));}
            puppy_ui_clipped_text(rgb,pw,ph,16,split_y+24,dtitle,16,hdr_r,puppy_toolbar_font,238);

            let rcol=pw/2;if rcol<340 {rcol=340;}
            let l1=m_cat("Kind: ",j_string(sel_row,"kind"));
            l1=m_cat(l1,m_cat("   Qty: ",m_int(j_integer(sel_row,"quantity"))));
            if m_len(j_string(sel_row,"references")) {l1=m_cat(l1,m_cat("   Refs: ",j_string(sel_row,"references")));}
            puppy_ui_clipped_text(rgb,pw,ph,16,split_y+48,l1,16,rcol-12,puppy_toolbar_font,198);

            let l2="";
            if m_len(j_string(sel_row,"value")) {l2=m_cat("Value: ",j_string(sel_row,"value"));}
            if m_len(j_string(sel_row,"footprint")) {
                if m_len(l2) {l2=m_cat(l2,"   ");}
                l2=m_cat(l2,m_cat("Footprint: ",j_string(sel_row,"footprint")));
            }
            if m_len(j_string(sel_row,"material")) {
                if m_len(l2) {l2=m_cat(l2,"   ");}
                l2=m_cat(l2,m_cat("Material: ",j_string(sel_row,"material")));
            }
            if !m_len(l2) {l2="Spec: (none set)";}
            puppy_ui_clipped_text(rgb,pw,ph,16,split_y+72,l2,16,rcol-12,puppy_toolbar_font,184);

            let l3=j_string(sel_row,"description");
            if m_len(j_string(sel_row,"notes")) {
                if m_len(l3) {l3=m_cat(l3,m_cat(" · ",j_string(sel_row,"notes")));}
                else {l3=j_string(sel_row,"notes");}
            }
            if !m_len(l3) {l3=j_string(sel_row,"datasheet");}
            if !m_len(l3) {l3="Use MCP set_bom_meta or add_bom_item to enrich MPN, supplier, and cost.";}
            puppy_ui_clipped_text(rgb,pw,ph,16,split_y+96,l3,16,rcol-12,puppy_toolbar_font,162);

            let r1=m_cat("Proc: ",j_string(sel_row,"procurement"));
            if m_len(j_string(sel_row,"manufacturer")) || m_len(j_string(sel_row,"part_number")) {
                r1=m_cat(r1,m_cat("  ·  ",m_cat(j_string(sel_row,"manufacturer"),m_cat(" ",j_string(sel_row,"part_number")))));
            }
            puppy_ui_clipped_text(rgb,pw,ph,rcol,split_y+48,r1,rcol,pw-16,puppy_toolbar_font,204);

            let r2="Supplier: ";
            if m_len(j_string(sel_row,"supplier")) {r2=m_cat(r2,j_string(sel_row,"supplier"));}else {r2=m_cat(r2,"-");}
            if m_len(j_string(sel_row,"supplier_sku")) {r2=m_cat(r2,m_cat(" (",m_cat(j_string(sel_row,"supplier_sku"),")")));}
            puppy_ui_clipped_text(rgb,pw,ph,rcol,split_y+72,r2,rcol,pw-16,puppy_toolbar_font,184);

            let r3="Cost: -";
            if m_len(j_string(sel_row,"unit_cost_text")) {
                r3=m_cat("Unit: $",m_cat(j_string(sel_row,"unit_cost_text"),m_cat("   Ext: $",j_string(sel_row,"extended_cost_text"))));
            }
            puppy_ui_clipped_text(rgb,pw,ph,rcol,split_y+96,r3,rcol,pw-16,puppy_toolbar_font,194);

            let mext=puppy_mass_fmt_kg_node(j_get(sel_row,"extended_mass_kg"));
            if m_len(mext) {
                let munit=puppy_mass_fmt_kg_node(j_get(sel_row,"unit_mass_kg"));
                let msrc=j_string(sel_row,"mass_source");
                let r4="";
                if m_len(munit) {r4=m_cat("Mass: ",m_cat(munit,m_cat("/ea   Ext: ",mext)));}
                else {r4=m_cat("Mass: ",mext);}
                if m_len(msrc) {r4=m_cat(r4,m_cat(" (",m_cat(msrc,")")));}
                puppy_ui_clipped_text(rgb,pw,ph,rcol,split_y+120,r4,rcol,pw-16,puppy_toolbar_font,194);
            }else {
                let mk=puppy_mass_fmt_kg_node(j_get(sel_row,"known_mass_kg"));
                let mw=j_string(sel_row,"mass_warning");if !m_len(mw) {mw="Unknown mass";}
                let r4="Mass: Unknown — ";
                if m_len(mk) {r4=m_cat("Mass: ",m_cat(mk,"+? — "));}
                r4=m_cat(r4,mw);
                puppy_ui_clipped_text_rgb(rgb,pw,ph,16,split_y+122,r4,16,pw-16,puppy_toolbar_font,224,168,64);
            }

            if !is_studio {
                let mblbl="Buy / Make";
                if m_eq(j_string(sel_row,"procurement"),"manufactured") {mblbl="Buy"; }else {mblbl="Make";}
                let mbr=38;let mbg=54;let mbb=58;if puppy_bom_hover==30 {mbr=54;mbg=76;mbb=80;}
                puppy_ui_rect(rgb,pw,ph,pw-228,split_y+10,86,24,mbr,mbg,mbb);
                puppy_ui_tinted_text(rgb,pw,ph,pw-212,split_y+26,m_cat("-> ",mblbl),pw-144,puppy_toolbar_font,224);
            }
            if j_integer(sel_row,"custom") {
                let rbr=82;let rbg=46;let rbb=48;if puppy_bom_hover==31 {rbr=112;rbg=56;rbb=58;}
                puppy_ui_rect(rgb,pw,ph,pw-138,split_y+10,64,24,rbr,rbg,rbb);
                puppy_ui_tinted_text(rgb,pw,ph,pw-128,split_y+26,"Remove",pw-76,puppy_toolbar_font,234);
            }
            let sbr=38;let sbg=54;let sbb=58;if puppy_bom_hover==32 {sbr=54;sbg=76;sbb=80;}
            puppy_ui_rect(rgb,pw,ph,pw-70,split_y+10,56,24,sbr,sbg,sbb);
            puppy_ui_tinted_text(rgb,pw,ph,pw-58,split_y+26,"Show",pw-16,puppy_toolbar_font,224);
        }
    }

    // 5. Footer Summary Bar (ph-26 .. ph)
    puppy_ui_rect(rgb,pw,ph,0,st_y,pw,1,48,68,72);
    puppy_ui_rect(rgb,pw,ph,0,st_y+1,pw,25,25,36,40);
    let sum=j_get(bom,"summary");
    let flbl=m_cat(j_string(bom,"scope"),
        m_cat("  ·  ",m_cat(m_int(j_integer(sum,"lineCount")),
        m_cat("L / ",m_cat(m_int(j_integer(sum,"totalQuantity")),
        m_cat("q  ·  Src ",m_cat(m_int(j_integer(sum,"declaredSourcingCount")),
        m_cat("/",m_cat(m_int(j_integer(sum,"lineCount")),
        m_cat("  ·  ",m_cat(j_string(bom,"currency"),m_cat(" ",j_string(sum,"totalCostText")))))))))))));
    if j_get(sum,"massComplete") {
        if j_value(j_get(sum,"massComplete")) {
            let tm=puppy_mass_fmt_kg_node(j_get(sum,"totalMassKg"));
            if !m_len(tm) {tm="0.0 g";}
            flbl=m_cat(flbl,m_cat("  ·  Mass ",tm));
            let cg=j_get(sum,"centerOfMassMm");
            if cg && j_kind(cg)==3 && cg_j_count(cg)==3 {
                let c0=pc_first(cg);let c1=load64(c0+24);let c2=load64(c1+24);
                let cx=puppy_mass_fmt_coord_node(c0);let cy=puppy_mass_fmt_coord_node(c1);let cz=puppy_mass_fmt_coord_node(c2);
                flbl=m_cat(flbl,m_cat("  ·  CG (",m_cat(cx,m_cat(", ",m_cat(cy,m_cat(", ",m_cat(cz,") mm")))))));
            }
        }else {
            let km=puppy_mass_fmt_kg_node(j_get(sum,"knownMassKg"));
            if !m_len(km) {km="0.0 g";}
            flbl=m_cat(flbl,m_cat("  ·  Known ",m_cat(km,m_cat(" (",m_cat(m_int(j_integer(sum,"unknownMassQuantity"))," unk)")))));
        }
    }
    puppy_ui_clipped_text(rgb,pw,ph,14,ph-8,flbl,12,pw-126,puppy_toolbar_font,194);
    puppy_ui_tinted_text(rgb,pw,ph,pw-126,ph-8,"Esc: Back to 3D",pw-10,puppy_toolbar_font,156);
    }

    if !puppy_bom_tex {
        puppy_bom_tex=render_rgba_texture(puppy_device);
        if !puppy_bom_tex {return 0;}
        puppy_bom_tex_w=0;puppy_bom_tex_h=0;
    }
    if need_rebuild {
        if puppy_bom_tex_w==pw && puppy_bom_tex_h==ph {
            puppy_ui_upload_sub(puppy_bom_tex,rgb,pw,ph);
        }else {
            puppy_ui_upload(puppy_bom_tex,rgb,pw,ph);
            puppy_bom_tex_w=pw;puppy_bom_tex_h=ph;
        }
        puppy_bom_dirty=0;
        puppy_bom_draw_scroll=puppy_bom_scroll;
        puppy_bom_draw_hover=puppy_bom_hover;
    }
    let x0=px*pw_px/w;let x1=(px+pw)*pw_px/w;
    let y0=ph_px-(py+ph)*ph_px/h;let y1=ph_px-py*ph_px/h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_bom_tex,x0,y0,x1-x0,y1-y0);
}

fn puppy_bom_hover_move(x,y) {
    if !puppy_bom_open || !puppy_history || puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 0;}
    let r=m_take(32);if !puppy_pcb_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let inside=x>=px && x<px+pw && y>=py && y<py+ph;
    if !inside {
        if puppy_bom_hover {puppy_bom_hover=0;puppy_bom_dirty=1;return 1;}
        return 0;
    }
    if !puppy_bom_ensure_meta() {return 0;}
    let hid=puppy_bom_hit_id(puppy_bom_cache_is_studio,puppy_bom_cache_has_custom,x-px,y-py,pw,ph,puppy_bom_cache_has_sel);
    if hid!=puppy_bom_hover {puppy_bom_hover=hid;puppy_bom_dirty=1;return 1;}
    return 0;
}

fn puppy_bom_event(event) {
    if !puppy_bom_open || !puppy_history || puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 0;}
    let kind=gui_event_kind(event);
    if kind==GUI_MOUSE_MOVE {
        return puppy_bom_hover_move(gui_event_x(event),gui_event_y(event));
    }
    let r=m_take(32);if !puppy_pcb_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);

    if kind==GUI_KEY_DOWN && !puppy_number_text && !puppy_search_active && !puppy_design_focus {
        let code=gui_event_code(event);
        if code==GUI_KEY_ESCAPE {
            puppy_bom_open=0;puppy_bom_dirty=1;puppy_toolbar_dirty=1;
            return puppy_title(cad_project_open(puppy_history+24),"BOM closed");
        }
        if code==GUI_KEY_UP {
            if !puppy_bom_ensure_meta() {return 0;}
            if puppy_bom_sel_idx>0 {
                puppy_bom_sel_idx=puppy_bom_sel_idx-1;
                if puppy_bom_sel_idx<puppy_bom_scroll {puppy_bom_scroll=puppy_bom_sel_idx;}
                puppy_bom_dirty=1;
                return 1;
            }
            return 0;
        }
        if code==GUI_KEY_DOWN {
            if !puppy_bom_ensure_meta() {return 0;}
            if puppy_bom_sel_idx+1<puppy_bom_cache_rcnt {
                puppy_bom_sel_idx=puppy_bom_sel_idx+1;
                let max_vis=puppy_bom_visible_rows(ph);
                if puppy_bom_sel_idx>=puppy_bom_scroll+max_vis {puppy_bom_scroll=puppy_bom_sel_idx-max_vis+1;}
                puppy_bom_dirty=1;
                return 1;
            }
            return 0;
        }
        return 0;
    }

    let x=puppy_pointer_x;let y=puppy_pointer_y;
    if kind!=GUI_WHEEL {x=gui_event_x(event);y=gui_event_y(event);}
    let inside=x>=px && x<px+pw && y>=py && y<py+ph;
    if !inside {return 0;}
    let lx=x-px;let ly=y-py;

    if kind==GUI_WHEEL {
        if !puppy_bom_ensure_meta() {return 0;}
        let dy=gui_event_dy(event);
        let max_vis=puppy_bom_visible_rows(ph);
        let max_sc=puppy_bom_cache_rcnt-max_vis;if max_sc<0 {max_sc=0;}
        let next_sc=puppy_bom_scroll-dy*2;
        if next_sc<0 {next_sc=0;}
        if next_sc>max_sc {next_sc=max_sc;}
        if next_sc!=puppy_bom_scroll {puppy_bom_scroll=next_sc;puppy_bom_dirty=1;return 1;}
        return 0;
    }

    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
        if !puppy_bom_ensure_meta() {return 0;}
        let hid=puppy_bom_hit_id(puppy_bom_cache_is_studio,puppy_bom_cache_has_custom,lx,ly,pw,ph,puppy_bom_cache_has_sel);
        if hid>=10 && hid<=13 {
            puppy_bom_filter=hid-10;
            puppy_bom_sel_idx=0;puppy_bom_scroll=0;puppy_bom_dirty=1;
            return 1;
        }
        if hid>=100 {
            let nidx=puppy_bom_scroll+(hid-100);
            if nidx>=0 && nidx<puppy_bom_cache_rcnt && nidx!=puppy_bom_sel_idx {
                puppy_bom_sel_idx=nidx;puppy_bom_dirty=1;
                return 1;
            }
            return 1;
        }
        let project=cad_project_open(puppy_history+24);
        let is_studio=cad_project_is_studio(project);
        if hid==20 && !is_studio {
            let updated=j_parse(j_encode(project));
            let op=j_object();
            let n=cg_j_count(j_get(j_get(updated,"bom"),"items"))+1;
            cg_j_text(op,"name",m_cat("Hardware Item ",m_int(n)));
            cg_j_text(op,"kind","hardware");
            cg_j_int(op,"quantity",1);
            let out_id=m_take(8);store64(out_id,0);
            if puppy_bom_add_item(updated,op,out_id) {
                puppy_push(updated);
                return puppy_bom_open_view(updated,puppy_bom_filter,load64(out_id));
            }
            return puppy_title(project,"Failed to add BOM item");
        }
        if hid==21 {
            let outp=puppy_bom_export_path();
            if puppy_export(project,outp,0) {
                return puppy_title(project,m_cat("Exported ",outp));
            }
            return puppy_title(project,"BOM CSV export failed");
        }
        if hid==22 {
            puppy_bom_open=0;puppy_bom_dirty=1;puppy_toolbar_dirty=1;
            return puppy_title(project,"BOM closed");
        }
        let bom=puppy_bom_ensure_cache(project);
        let rows=puppy_bom_sync_meta(bom);
        let sel_row=0;
        if puppy_bom_cache_rcnt>0 && puppy_bom_sel_idx>=0 && puppy_bom_sel_idx<puppy_bom_cache_rcnt {
            sel_row=cg_at(rows,puppy_bom_sel_idx);
        }
        let has_custom=sel_row && j_integer(sel_row,"custom")!=0;
        if hid==30 && sel_row && !is_studio {
            let updated=j_parse(j_encode(project));
            let next_proc="purchased";
            if m_eq(j_string(sel_row,"procurement"),"purchased") {next_proc="manufactured";}
            let op=j_object();
            let tgt=j_string(sel_row,"part_id");let kd="part";
            if m_len(j_string(sel_row,"actuator_id")) {tgt=j_string(sel_row,"actuator_id");kd="actuator";}
            else if m_len(j_string(sel_row,"board_id")) {tgt=j_string(sel_row,"board_id");kd="board";}
            else if m_len(j_string(sel_row,"component_id")) {tgt=j_string(sel_row,"component_id");kd="component";}
            else if j_integer(sel_row,"custom") {tgt=j_string(sel_row,"id");kd="custom";}
            cg_j_text(op,"target",tgt);
            cg_j_text(op,"targetKind",kd);
            cg_j_text(op,"procurement",next_proc);
            if puppy_bom_set_meta(updated,op) {
                puppy_push(updated);
                puppy_bom_dirty=1;
                return puppy_title(updated,m_cat("Set procurement: ",next_proc));
            }
            return puppy_title(project,"Cannot toggle procurement on this row");
        }
        if hid==31 && has_custom {
            let updated=j_parse(j_encode(project));
            if puppy_bom_remove_item(updated,j_string(sel_row,"id")) {
                puppy_push(updated);
                puppy_bom_dirty=1;
                return puppy_title(updated,"Removed BOM item");
            }
            return 1;
        }
        if hid==32 && sel_row {
            return puppy_bom_show_selected(project,sel_row);
        }
        return 1;
    }

    return 0;
}
