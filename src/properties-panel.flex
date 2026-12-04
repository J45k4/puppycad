// Floating Properties panel for Part and Assembly Occurrence color & material.
global puppy_props_open=0;
global puppy_props_owner_id=0;
global puppy_props_target_id=0;
global puppy_props_hex_focus=0;
global puppy_props_hex_buf=0;
global puppy_props_hex_cursor=0;
global puppy_props_hex_anchor=0;
global puppy_props_hex_drag=0;
global puppy_props_hex_paste=0;
global puppy_props_hover=0;
global puppy_props_tex=0;

fn puppy_j_remove(obj,key) {
    if j_kind(obj)!=4 {return 0;}
    let prev=0;let p=load64(obj+16);
    while p {
        if m_eq(load64(p+32),key) {
            let next=load64(p+24);
            if prev {store64(prev+24,next);}else {store64(obj+16,next);}
            return 1;
        }
        prev=p;p=load64(p+24);
    }
    return 0;
}
fn puppy_find_doc_item(items,id) {
    if !items || !id || !m_len(id) {return 0;}
    let item=pc_first(items);
    while item {
        if m_eq(j_string(item,"id"),id) {return item;}
        if m_eq(j_string(item,"kind"),"folder") {
            let found=puppy_find_doc_item(j_get(item,"items"),id);
            if found {return found;}
        }
        item=load64(item+24);
    }
    return 0;
}

fn puppy_mat_count() {return 10;}
fn puppy_mat_key(idx) {
    if idx==1 {return "aluminum";}
    if idx==2 {return "steel";}
    if idx==3 {return "brass";}
    if idx==4 {return "copper";}
    if idx==5 {return "abs";}
    if idx==6 {return "pla";}
    if idx==7 {return "rubber";}
    if idx==8 {return "wood";}
    if idx==9 {return "acrylic";}
    return "default";
}
fn puppy_mat_label(idx) {
    if idx==1 {return "Aluminum";}
    if idx==2 {return "Steel";}
    if idx==3 {return "Brass";}
    if idx==4 {return "Copper";}
    if idx==5 {return "ABS Plastic";}
    if idx==6 {return "PLA Matte";}
    if idx==7 {return "Rubber";}
    if idx==8 {return "Wood";}
    if idx==9 {return "Acrylic";}
    return "Default";
}
fn puppy_mat_color(idx) {
    if idx==1 {return "#bfc7ce";}
    if idx==2 {return "#8b959e";}
    if idx==3 {return "#cca858";}
    if idx==4 {return "#c97b59";}
    if idx==5 {return "#4f83b8";}
    if idx==6 {return "#62a87c";}
    if idx==7 {return "#363b40";}
    if idx==8 {return "#a97c52";}
    if idx==9 {return "#88c2d8";}
    return "#66ad94";
}
fn puppy_mat_glossy(idx) {
    return idx==1 || idx==2 || idx==3 || idx==4 || idx==5 || idx==9;
}
fn puppy_mat_id_from_name(name) {
    if !name || !m_len(name) {return 0;}
    if m_eq(name,"aluminum") || m_eq(name,"Aluminum") || m_eq(name,"aluminium") {return 1;}
    if m_eq(name,"steel") || m_eq(name,"Steel") {return 2;}
    if m_eq(name,"brass") || m_eq(name,"Brass") {return 3;}
    if m_eq(name,"copper") || m_eq(name,"Copper") {return 4;}
    if m_eq(name,"abs") || m_eq(name,"ABS") || m_eq(name,"ABS Plastic") {return 5;}
    if m_eq(name,"pla") || m_eq(name,"PLA") || m_eq(name,"PLA Matte") {return 6;}
    if m_eq(name,"rubber") || m_eq(name,"Rubber") {return 7;}
    if m_eq(name,"wood") || m_eq(name,"Wood") {return 8;}
    if m_eq(name,"acrylic") || m_eq(name,"Acrylic") || m_eq(name,"glass") || m_eq(name,"Glass") {return 9;}
    return 0;
}

fn puppy_swatch_count() {return 16;}
fn puppy_swatch_hex(idx) {
    if idx==0 {return "#3b434a";}
    if idx==1 {return "#7d8790";}
    if idx==2 {return "#c8d0d8";}
    if idx==3 {return "#e5e2d8";}
    if idx==4 {return "#66ad94";}
    if idx==5 {return "#3a9b96";}
    if idx==6 {return "#4f8fc9";}
    if idx==7 {return "#3c64b0";}
    if idx==8 {return "#cf4d4d";}
    if idx==9 {return "#e07846";}
    if idx==10 {return "#dea43b";}
    if idx==11 {return "#8ca84a";}
    if idx==12 {return "#3d855c";}
    if idx==13 {return "#8a5ca8";}
    if idx==14 {return "#c9628b";}
    return "#262b30";
}

// Resolve effective color hex string & material ID for a mesh part in `project`.
fn puppy_resolve_part_color_str(project,part) {
    let fallback=j_string(part,"color");
    if !cg_color(fallback) {fallback="#66ad94";}
    if !project {return fallback;}
    if cad_project_is_studio(project) {
        let pid=j_string(part,"id");
        let p=pc_find(j_get(project,"parts"),pid);
        if !p {
            let inst=pc_find(j_get(j_get(project,"assembly"),"instances"),pid);
            if inst {p=pc_find(j_get(project,"parts"),j_string(inst,"part"));}
        }
        let col=j_string(p,"color");
        if cg_color(col) {return col;}
        return fallback;
    }
    let item=cad_project_item(project);
    if !item {return fallback;}
    if m_eq(j_string(item,"type"),"assembly") {
        let inst=pc_find(j_get(j_get(item,"data"),"instances"),j_string(part,"id"));
        if inst {
            let ic=j_string(inst,"color");
            if cg_color(ic) {return ic;}
            let src=puppy_find_doc_item(j_get(project,"items"),j_string(inst,"partId"));
            if src {
                let sc=j_string(src,"color");
                if cg_color(sc) {return sc;}
            }
        }
        return fallback;
    }
    let pc=j_string(item,"color");
    if cg_color(pc) {return pc;}
    return fallback;
}
fn puppy_resolve_part_mat_id(project,part) {
    if !project {return 0;}
    if cad_project_is_studio(project) {
        let pid=j_string(part,"id");
        let p=pc_find(j_get(project,"parts"),pid);
        if !p {
            let inst=pc_find(j_get(j_get(project,"assembly"),"instances"),pid);
            if inst {p=pc_find(j_get(project,"parts"),j_string(inst,"part"));}
        }
        return puppy_mat_id_from_name(j_string(p,"material"));
    }
    let item=cad_project_item(project);
    if !item {return 0;}
    if m_eq(j_string(item,"type"),"assembly") {
        let inst=pc_find(j_get(j_get(item,"data"),"instances"),j_string(part,"id"));
        if inst {
            let im=j_string(inst,"material");
            if m_len(im) {return puppy_mat_id_from_name(im);}
            let src=puppy_find_doc_item(j_get(project,"items"),j_string(inst,"partId"));
            if src {return puppy_mat_id_from_name(j_string(src,"material"));}
        }
        return 0;
    }
    return puppy_mat_id_from_name(j_string(item,"material"));
}
fn puppy_part_rgb_in(project,part) {
    return puppy_parse_rgb(puppy_resolve_part_color_str(project,part),0x66ad94);
}
fn puppy_part_mat_in(project,part) {
    return puppy_resolve_part_mat_id(project,part);
}

// Resolve color & material for a Design tree row (Part, Occurrence, or Studio Part).
fn puppy_props_row_supported(project,row) {
    if !project || !row {return 0;}
    let kind=load64(row+16);let node=load64(row+24);
    if !node {return 0;}
    if cad_project_is_studio(project) {
        return puppy_design_shell_part(project,row)!=0;
    }
    if m_eq(kind,"part") {return 1;}
    if puppy_replace_row(row) {return 1;}
    return 0;
}
fn puppy_row_appearance_color(project,row) {
    let kind=load64(row+16);let node=load64(row+24);
    if cad_project_is_studio(project) {
        let sp=puppy_design_shell_part(project,row);
        let c=j_string(sp,"color");if cg_color(c) {return c;}
        return "#66ad94";
    }
    if m_eq(kind,"part") {
        let c=j_string(node,"color");if cg_color(c) {return c;}
        return "#66ad94";
    }
    if puppy_replace_row(row) {
        let ic=j_string(node,"color");if cg_color(ic) {return ic;}
        let src=puppy_find_doc_item(j_get(project,"items"),j_string(node,"partId"));
        let sc=j_string(src,"color");if cg_color(sc) {return sc;}
        return "#66ad94";
    }
    return "#66ad94";
}
fn puppy_row_appearance_mat(project,row) {
    let kind=load64(row+16);let node=load64(row+24);
    if cad_project_is_studio(project) {
        let sp=puppy_design_shell_part(project,row);
        return puppy_mat_id_from_name(j_string(sp,"material"));
    }
    if m_eq(kind,"part") {
        return puppy_mat_id_from_name(j_string(node,"material"));
    }
    if puppy_replace_row(row) {
        let im=j_string(node,"material");
        if m_len(im) {return puppy_mat_id_from_name(im);}
        let src=puppy_find_doc_item(j_get(project,"items"),j_string(node,"partId"));
        return puppy_mat_id_from_name(j_string(src,"material"));
    }
    return 0;
}

fn puppy_props_hex_set(text) {
    if puppy_props_hex_buf {puppy_drop(puppy_props_hex_buf);puppy_props_hex_buf=0;}
    let n=0;
    if text {puppy_props_hex_buf=puppy_snapshot(text);n=m_len(puppy_props_hex_buf+24);}
    puppy_props_hex_cursor=n;puppy_props_hex_anchor=n;
    return 1;
}
fn puppy_props_hex_set_focus(active) {
    if active!=puppy_props_hex_focus {
        puppy_props_hex_focus=active;
        puppy_props_hex_drag=0;
        if active {puppy_search_focus(0);puppy_caret_reset();}
        else if puppy_props_hex_paste {gui_clipboard_cancel(puppy_props_hex_paste);puppy_props_hex_paste=0;}
        gui_text_focus(load64(puppy_device),active);
    }
    return 1;
}
fn puppy_props_hex_replace(add,remove_left,remove_right) {
    let cur="";if puppy_props_hex_buf {cur=puppy_props_hex_buf+24;}
    let n=m_len(cur);
    let at=puppy_limit(puppy_props_hex_cursor,0,n);let end=at;
    if puppy_props_hex_anchor!=at {
        let a=puppy_limit(puppy_props_hex_anchor,0,n);
        if a<at {at=a;}else {end=a;}
    }else {
        end=puppy_limit(at+remove_right,0,n);at=puppy_limit(at-remove_left,0,n);
        while at>0 && (load8(cur+at)&192)==128 {at=at-1;}
        while end<n && (load8(cur+end)&192)==128 {end=end+1;}
    }
    let len=m_len(add);let i=0;
    while i<len {
        let c=load8(add+i);
        if c<32 || c==127 || c>126 {return 1;}
        i=i+1;
    }
    if len+n-(end-at)>7 {return 1;}
    let next=m_cat(m_slice(cur,at),m_cat(add,cur+end));
    puppy_props_hex_set(next);
    puppy_props_hex_cursor=at+len;puppy_props_hex_anchor=puppy_props_hex_cursor;
    puppy_caret_reset();
    return 1;
}
fn puppy_props_close() {
    if !puppy_props_open {return 0;}
    puppy_props_hex_set_focus(0);
    puppy_props_open=0;puppy_props_hover=0;
    if puppy_props_owner_id {puppy_drop(puppy_props_owner_id);puppy_props_owner_id=0;}
    if puppy_props_target_id {puppy_drop(puppy_props_target_id);puppy_props_target_id=0;}
    puppy_props_hex_set(0);
    puppy_tree_dirty=1;
    return 1;
}
fn puppy_props_close_resources() {
    puppy_props_close();
    puppy_props_tex=0;
    return 1;
}

// Resolve current target JSON node and effective (color, mat_id, is_override, name, badge).
fn puppy_props_target_info(project,out) {
    // out: [0]=target_node, [8]=source_part, [16]=color_str, [24]=mat_id, [32]=overridden, [40]=name, [48]=subtitle
    gui__zero(out,56);
    if !puppy_props_open || !project || !puppy_props_target_id {return 0;}
    let tid=puppy_props_target_id+24;
    if puppy_props_open==3 && cad_project_is_studio(project) {
        let p=pc_find(j_get(project,"parts"),tid);
        if !p {return 0;}
        let col=j_string(p,"color");let ov=cg_color(col) || m_len(j_string(p,"material"))>0;
        if !cg_color(col) {col="#66ad94";}
        let mid=puppy_mat_id_from_name(j_string(p,"material"));
        let nm=j_string(p,"name");if !m_len(nm) {nm=tid;}
        store64(out,p);store64(out+16,col);store64(out+24,mid);store64(out+32,ov);
        store64(out+40,nm);store64(out+48,"Part");
        return 1;
    }
    if puppy_props_open==1 && !cad_project_is_studio(project) {
        let p=puppy_find_doc_item(j_get(project,"items"),tid);
        if !p || !m_eq(j_string(p,"type"),"part") {return 0;}
        let col=j_string(p,"color");let ov=cg_color(col) || m_len(j_string(p,"material"))>0;
        if !cg_color(col) {col="#66ad94";}
        let mid=puppy_mat_id_from_name(j_string(p,"material"));
        let nm=j_string(p,"name");if !m_len(nm) {nm="Part";}
        store64(out,p);store64(out+16,col);store64(out+24,mid);store64(out+32,ov);
        store64(out+40,nm);store64(out+48,"Part");
        return 1;
    }
    if puppy_props_open==2 && !cad_project_is_studio(project) && puppy_props_owner_id {
        let asm=puppy_find_doc_item(j_get(project,"items"),puppy_props_owner_id+24);
        if !asm || !m_eq(j_string(asm,"type"),"assembly") {return 0;}
        let inst=pc_find(j_get(j_get(asm,"data"),"instances"),tid);
        if !inst {return 0;}
        let src=puppy_find_doc_item(j_get(project,"items"),j_string(inst,"partId"));
        let ic=j_string(inst,"color");let im=j_string(inst,"material");
        let ov=cg_color(ic) || m_len(im)>0;
        let col=ic;
        if !cg_color(col) {
            col=j_string(src,"color");
            if !cg_color(col) {col="#66ad94";}
        }
        let mid=0;
        if m_len(im) {mid=puppy_mat_id_from_name(im);}
        else if src {mid=puppy_mat_id_from_name(j_string(src,"material"));}
        let nm=j_string(inst,"name");if !m_len(nm) {nm=tid;}
        let sub="Occurrence · Inherited";
        if ov {sub="Occurrence · Override";}
        store64(out,inst);store64(out+8,src);store64(out+16,col);store64(out+24,mid);
        store64(out+32,ov);store64(out+40,nm);store64(out+48,sub);
        return 1;
    }
    return 0;
}

fn puppy_props_open_target(project,kind,owner_id,target_id) {
    if !project || !target_id || !m_len(target_id) {return 0;}
    puppy_props_close();
    if puppy_mating {puppy_mate_cancel(project);}
    puppy_vmenu_close();puppy_design_menu_close();puppy_search_focus(0);
    puppy_props_open=kind;
    if owner_id && m_len(owner_id) {puppy_props_owner_id=puppy_snapshot(owner_id);}
    puppy_props_target_id=puppy_snapshot(target_id);
    let info=m_take(56);
    if !puppy_props_target_info(project,info) {puppy_props_close();return 0;}
    puppy_props_hex_set(load64(info+16));
    puppy_tree_dirty=1;
    return puppy_title(project,m_cat("Properties: ",load64(info+40)));
}
fn puppy_props_sync_row(project,row) {
    if !puppy_props_open || !puppy_props_row_supported(project,row) {return 0;}
    let kind=load64(row+16);let node=load64(row+24);
    let pk=0;let oid="";let tid="";
    if cad_project_is_studio(project) {
        let sp=puppy_design_shell_part(project,row);
        pk=3;oid=j_string(sp,"id");tid=oid;
    }else if m_eq(kind,"part") {
        pk=1;oid=j_string(node,"id");tid=oid;
    }else if puppy_replace_row(row) {
        let owner=puppy_design_owner(row);
        pk=2;oid=j_string(owner,"id");tid=j_string(node,"id");
    }
    if !pk || !m_len(tid) {return 0;}
    puppy_props_hex_set_focus(0);
    puppy_props_open=pk;
    if puppy_props_owner_id {puppy_drop(puppy_props_owner_id);puppy_props_owner_id=0;}
    if puppy_props_target_id {puppy_drop(puppy_props_target_id);puppy_props_target_id=0;}
    if m_len(oid) {puppy_props_owner_id=puppy_snapshot(oid);}
    puppy_props_target_id=puppy_snapshot(tid);
    let info=m_take(56);
    if puppy_props_target_info(project,info) {puppy_props_hex_set(load64(info+16));}
    return 1;
}
fn puppy_props_open_row(project,row) {
    if !puppy_props_row_supported(project,row) {return 0;}
    let kind=load64(row+16);let node=load64(row+24);
    if cad_project_is_studio(project) {
        let sp=puppy_design_shell_part(project,row);
        return puppy_props_open_target(project,3,j_string(sp,"id"),j_string(sp,"id"));
    }
    if m_eq(kind,"part") {
        return puppy_props_open_target(project,1,j_string(node,"id"),j_string(node,"id"));
    }
    if puppy_replace_row(row) {
        let owner=puppy_design_owner(row);
        return puppy_props_open_target(project,2,j_string(owner,"id"),j_string(node,"id"));
    }
    return 0;
}
fn puppy_props_open_active(project) {
    if !project {return 0;}
    if cad_project_is_studio(project) {
        if puppy_pick_id {
            let pid=puppy_pick_id+24;
            let p=pc_find(j_get(project,"parts"),pid);
            if !p {
                let inst=pc_find(j_get(j_get(project,"assembly"),"instances"),pid);
                if inst {p=pc_find(j_get(project,"parts"),j_string(inst,"part"));}
            }
            if p {return puppy_props_open_target(project,3,j_string(p,"id"),j_string(p,"id"));}
        }
        let first=pc_first(j_get(project,"parts"));
        if first {return puppy_props_open_target(project,3,j_string(first,"id"),j_string(first,"id"));}
        return 0;
    }
    let item=cad_project_item(project);
    if !item {return 0;}
    if m_eq(j_string(item,"type"),"part") {
        return puppy_props_open_target(project,1,j_string(item,"id"),j_string(item,"id"));
    }
    if m_eq(j_string(item,"type"),"assembly") {
        let iid="";
        if puppy_pick_id {iid=puppy_pick_id+24;}
        else if puppy_selected_face {
            let fd=j_parse(puppy_selected_face+24);
            let fp=j_string(fd,"partId");
            if m_len(fp) {iid=fp;}
        }
        if m_len(iid) {
            return puppy_props_open_target(project,2,j_string(item,"id"),iid);
        }
        let first=pc_first(j_get(j_get(item,"data"),"instances"));
        if first {return puppy_props_open_target(project,2,j_string(item,"id"),j_string(first,"id"));}
    }
    return 0;
}

// Apply color and/or material update to the document with Undo/Redo & live 3D refresh.
fn puppy_props_apply(project,new_color,new_mat,reset_all) {
    if !puppy_props_open || !project || !puppy_props_target_id {return 0;}
    let updated=j_parse(j_encode(project));
    let tid=puppy_props_target_id+24;
    let target=0;
    if puppy_props_open==3 && cad_project_is_studio(updated) {
        target=pc_find(j_get(updated,"parts"),tid);
    }else if puppy_props_open==1 {
        target=puppy_find_doc_item(j_get(updated,"items"),tid);
    }else if puppy_props_open==2 && puppy_props_owner_id {
        let asm=puppy_find_doc_item(j_get(updated,"items"),puppy_props_owner_id+24);
        if asm {target=pc_find(j_get(j_get(asm,"data"),"instances"),tid);}
    }
    if !target {return 0;}
    if reset_all {
        puppy_j_remove(target,"color");
        puppy_j_remove(target,"material");
        if puppy_props_open==3 {cg_j_text(target,"color","#66ad94");}
    }else {
        if new_color && cg_color(new_color) {cg_j_text(target,"color",new_color);}
        if new_mat>=0 {
            if new_mat==0 && puppy_props_open!=2 {puppy_j_remove(target,"material");}
            else {cg_j_text(target,"material",puppy_mat_key(new_mat));}
        }
    }
    puppy_keep_camera=1;
    let ok=puppy_refresh(updated);
    puppy_keep_camera=0;
    if !ok {return puppy_title(project,cg_error);}
    puppy_push(updated);
    let info=m_take(56);
    if puppy_props_target_info(updated,info) {
        puppy_props_hex_set(load64(info+16));
    }
    puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    if reset_all {
        if puppy_props_open==2 {return puppy_title(updated,"Reset appearance to part");}
        return puppy_title(updated,"Reset appearance to default");
    }
    if new_mat>=0 {return puppy_title(updated,m_cat("Material: ",puppy_mat_label(new_mat)));}
    return puppy_title(updated,m_cat("Color: ",new_color));
}

fn puppy_props_normalize_hex(raw) {
    if !raw {return 0;}
    let n=m_len(raw);
    let s=raw;
    if n==6 {s=m_cat("#",raw);}
    else if n!=7 {return 0;}
    if !cg_color(s) {return 0;}
    // Lowercase hex digits cleanly for canonical storage.
    let out=m_take(8);store8(out,35);
    let i=1;while i<7 {
        let c=load8(s+i);
        if c>=65 && c<=70 {c=c+32;}
        store8(out+i,c);i=i+1;
    }
    store8(out+7,0);
    return out;
}

fn puppy_props_panel_rect(out) {
    let window=load64(puppy_device);
    let w=gui_width(window);let h=gui_height(window);
    let pw=276;let ph=372;
    let px=12;if puppy_design_open && puppy_design_available() {px=puppy_design_width()+12;}
    let py=88;
    if px+pw>w-8 {px=w-pw-8;}
    if px<8 {px=8;}
    if py+ph>h-8 {py=h-ph-8;}
    if py<78 {py=78;}
    store64(out,px);store64(out+8,py);store64(out+16,pw);store64(out+24,ph);
    return 1;
}
fn puppy_props_panel_contains(x,y) {
    if !puppy_props_open {return 0;}
    let r=m_take(32);puppy_props_panel_rect(r);
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    return x>=px && x<px+pw && y>=py && y<py+ph;
}
fn puppy_props_panel_hit(x,y) {
    if !puppy_props_open {return 0;}
    let r=m_take(32);puppy_props_panel_rect(r);
    let lx=x-load64(r);let ly=y-load64(r+8);
    let pw=load64(r+16);let ph=load64(r+24);
    if lx<0 || lx>=pw || ly<0 || ly>=ph {return 0;}
    // Close X
    if lx>=pw-34 && lx<pw-6 && ly>=6 && ly<34 {return 1;}
    // Material grid: 2 cols x 5 rows at x=12+col*130, y=70+row*28, w=122, h=24
    let i=0;while i<10 {
        let col=i%2;let row=i/2;
        let bx=12+col*130;let by=70+row*28;
        if lx>=bx && lx<bx+122 && ly>=by && ly<by+24 {return 100+i;}
        i=i+1;
    }
    // Color swatches: 2 rows x 8 cols at x=12+col*32, y=236+row*28, w=26, h=22
    i=0;while i<16 {
        let col=i%8;let row=i/8;
        let sx=12+col*32;let sy=236+row*28;
        if lx>=sx && lx<sx+26 && ly>=sy && ly<sy+22 {return 200+i;}
        i=i+1;
    }
    // Hex input box & Apply button
    if lx>=46 && lx<182 && ly>=294 && ly<320 {return 2;}
    if lx>=188 && lx<pw-12 && ly>=294 && ly<320 {return 3;}
    // Footer buttons: Reset / Done
    if lx>=12 && lx<144 && ly>=334 && ly<362 {return 4;}
    if lx>=154 && lx<pw-12 && ly>=334 && ly<362 {return 5;}
    return -1;
}

fn puppy_props_commit_hex(project) {
    let raw="";if puppy_props_hex_buf {raw=puppy_props_hex_buf+24;}
    let norm=puppy_props_normalize_hex(raw);
    if !norm {return puppy_title(project,"Enter a hex color like #4f8fc9");}
    puppy_props_hex_set_focus(0);
    return puppy_props_apply(project,norm,-1,0);
}

fn puppy_props_event(event) {
    if !puppy_props_open {return 0;}
    if puppy_draft || puppy_sheet_scene || puppy_reader_source || puppy_reader_report {
        puppy_props_close();return 0;
    }
    let kind=gui_event_kind(event);
    let project=cad_project_open(puppy_history+24);
    let info=m_take(56);
    if !puppy_props_target_info(project,info) {puppy_props_close();return 0;}
    if kind==GUI_FOCUS && !gui_event_code(event) {
        puppy_props_hex_drag=0;puppy_props_hex_set_focus(0);return 0;
    }
    if puppy_props_hex_focus && kind==GUI_CLIPBOARD && gui_event_code(event)==puppy_props_hex_paste {
        let text=gui_clipboard_take(gui_event_code(event));puppy_props_hex_paste=0;
        if text {puppy_props_hex_replace(text,0,0);gui_clipboard_release(text);}
        return 1;
    }
    if puppy_props_hex_focus && kind==GUI_TEXT {
        return puppy_props_hex_replace(gui_event_text(event),0,0);
    }
    if puppy_props_hex_focus && kind==GUI_IME {
        let data=gui_ime_data(gui_event_code(event));
        if data && load64(data+64) && !load64(data+80) {puppy_props_hex_replace(load64(data+96),0,0);}
        return 1;
    }
    if kind==GUI_KEY_DOWN {
        let key=gui_event_code(event);
        if puppy_props_hex_focus {
            if key>=224 && key<=231 {return 1;}
            let mods=gui_event_modifiers(event);let ctrl=(mods&192)!=0;let shift=(mods&3)!=0;
            let cur="";if puppy_props_hex_buf {cur=puppy_props_hex_buf+24;}
            let n=m_len(cur);
            if ctrl {
                if key==4 {puppy_props_hex_anchor=0;puppy_props_hex_cursor=n;puppy_caret_reset();return 1;}
                if key==6 || key==27 {
                    if puppy_props_hex_anchor!=puppy_props_hex_cursor {
                        let low=puppy_limit(puppy_props_hex_anchor,0,n);let high=puppy_limit(puppy_props_hex_cursor,0,n);
                        if high<low {let t=low;low=high;high=t;}
                        gui_clipboard_copy(m_slice(cur+low,high-low));
                        if key==27 {return puppy_props_hex_replace("",0,0);}
                    }
                    return 1;
                }
                if key==25 {puppy_props_hex_paste=gui_clipboard_request(load64(puppy_device));return 1;}
                if key==42 {
                    if puppy_props_hex_anchor!=puppy_props_hex_cursor {return puppy_props_hex_replace("",0,0);}
                    puppy_props_hex_anchor=puppy_text_word_prev(cur,puppy_props_hex_cursor);
                    return puppy_props_hex_replace("",0,0);
                }
                if key==76 {
                    if puppy_props_hex_anchor!=puppy_props_hex_cursor {return puppy_props_hex_replace("",0,0);}
                    puppy_props_hex_anchor=puppy_text_word_next(cur,puppy_props_hex_cursor,n);
                    return puppy_props_hex_replace("",0,0);
                }
                if key!=74 && key!=77 && key!=GUI_KEY_LEFT && key!=GUI_KEY_RIGHT {puppy_props_hex_set_focus(0);return 0;}
            }
            if key==GUI_KEY_ESCAPE {puppy_props_hex_set_focus(0);puppy_props_hex_set(load64(info+16));return 1;}
            if key==40 || key==88 {return puppy_props_commit_hex(project);}
            if key==42 || key==76 {return puppy_props_hex_replace("",key==42,key==76);}
            if key==74 || key==77 || key==GUI_KEY_LEFT || key==GUI_KEY_RIGHT {
                let pos=puppy_limit(puppy_props_hex_cursor,0,n);
                let has_sel=puppy_props_hex_anchor!=pos;
                if key==74 {pos=0;}
                else if key==77 {pos=n;}
                else if key==GUI_KEY_LEFT {
                    if !shift && has_sel && !ctrl {
                        let a=puppy_limit(puppy_props_hex_anchor,0,n);
                        if a<pos {pos=a;}
                    }else if ctrl {pos=puppy_text_word_prev(cur,pos);}
                    else {pos=puppy_utf8_prev(cur,pos);}
                }else {
                    if !shift && has_sel && !ctrl {
                        let a=puppy_limit(puppy_props_hex_anchor,0,n);
                        if a>pos {pos=a;}
                    }else if ctrl {pos=puppy_text_word_next(cur,pos,n);}
                    else {pos=puppy_utf8_next(cur,pos,n);}
                }
                puppy_props_hex_cursor=pos;
                if !shift {puppy_props_hex_anchor=pos;}
                puppy_caret_reset();
                return 1;
            }
            return 1;
        }
        if key==GUI_KEY_ESCAPE {puppy_props_close();return puppy_title(project,"Properties closed");}
        return 0;
    }
    if kind==GUI_MOUSE_UP {
        if puppy_props_hex_drag {puppy_props_hex_drag=0;return 1;}
        return 0;
    }
    if kind==GUI_MOUSE_MOVE {
        let x=gui_event_x(event);let y=gui_event_y(event);
        if puppy_props_hex_drag && puppy_props_hex_focus {
            let cur="";if puppy_props_hex_buf {cur=puppy_props_hex_buf+24;}
            let r=m_take(32);puppy_props_panel_rect(r);
            puppy_props_hex_cursor=puppy_text_hit_offset(cur,x-(load64(r)+54));
            puppy_caret_reset();
            return 1;
        }
        let hid=puppy_props_panel_hit(x,y);
        if hid!=puppy_props_hover {puppy_props_hover=hid;return 1;}
        if puppy_props_panel_contains(x,y) {return 1;}
        return 0;
    }
    if kind==GUI_MOUSE_DOWN {
        let x=gui_event_x(event);let y=gui_event_y(event);
        if !puppy_props_panel_contains(x,y) {
            if puppy_props_hex_focus {puppy_props_hex_set_focus(0);}
            return 0;
        }
        if gui_event_button(event)!=1 {return 1;}
        let hid=puppy_props_panel_hit(x,y);
        if hid==1 || hid==5 {puppy_props_close();return puppy_title(project,"Properties closed");}
        if hid==2 {
            let cur="";if puppy_props_hex_buf {cur=puppy_props_hex_buf+24;}
            let r=m_take(32);puppy_props_panel_rect(r);
            let pos=puppy_text_hit_offset(cur,x-(load64(r)+54));
            if !puppy_props_hex_focus {
                puppy_props_hex_set_focus(1);
                puppy_props_hex_anchor=0;puppy_props_hex_cursor=m_len(cur);puppy_props_hex_drag=0;
            }else {
                if gui_event_modifiers(event)&3 {puppy_props_hex_cursor=pos;}
                else {puppy_props_hex_anchor=pos;puppy_props_hex_cursor=pos;}
                puppy_props_hex_drag=1;
            }
            puppy_caret_reset();
            return 1;
        }
        puppy_props_hex_set_focus(0);
        if hid==3 {return puppy_props_commit_hex(project);}
        if hid==4 {return puppy_props_apply(project,0,-1,1);}
        if hid>=100 && hid<110 {
            let mid=hid-100;
            return puppy_props_apply(project,puppy_mat_color(mid),mid,0);
        }
        if hid>=200 && hid<216 {
            let sid=hid-200;
            return puppy_props_apply(project,puppy_swatch_hex(sid),-1,0);
        }
        return 1;
    }
    if kind==GUI_WHEEL && puppy_props_panel_contains(puppy_pointer_x,puppy_pointer_y) {return 1;}
    return 0;
}

fn puppy_props_panel_draw(pw_px,ph_px) {
    if !puppy_props_open || puppy_draft || puppy_sheet_scene || puppy_reader_report {return 1;}
    let project=cad_project_open(puppy_history+24);
    let info=m_take(56);
    if !puppy_props_target_info(project,info) {puppy_props_close();return 1;}
    let rect=m_take(32);puppy_props_panel_rect(rect);
    let px=load64(rect);let py=load64(rect+8);let pw=load64(rect+16);let ph=load64(rect+24);
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    let rgb=m_take(pw*ph*4);
    let cur_hex=load64(info+16);let cur_mat=load64(info+24);let cur_ov=load64(info+32);
    let cur_name=load64(info+40);let cur_sub=load64(info+48);
    // Outer frame & body
    puppy_ui_rect(rgb,pw,ph,0,0,pw,ph,89,111,109);
    puppy_ui_rect(rgb,pw,ph,1,1,pw-2,ph-2,28,40,44);
    // Header
    puppy_ui_rect(rgb,pw,ph,1,1,pw-2,44,35,50,55);
    puppy_ui_rect(rgb,pw,ph,1,45,pw-2,1,60,82,84);
    puppy_ui_text(rgb,pw,ph,12,21,m_cat("Properties · ",cur_name),pw-38);
    puppy_ui_tinted_text(rgb,pw,ph,12,38,cur_sub,pw-38,puppy_toolbar_font,160);
    // Close X button
    let xr=44;let xg=60;let xb=64;
    if puppy_props_hover==1 {xr=88;xg=46;xb=50;}
    puppy_ui_rect(rgb,pw,ph,pw-32,10,24,24,xr,xg,xb);
    puppy_ui_text(rgb,pw,ph,pw-24,27,"×",pw-6);
    // Material section
    puppy_ui_tinted_text(rgb,pw,ph,12,62,"Material",pw-12,puppy_toolbar_font,178);
    let i=0;while i<10 {
        let col=i%2;let row=i/2;
        let bx=12+col*130;let by=70+row*28;
        let active=(cur_mat==i);let hov=(puppy_props_hover==100+i);
        if active {
            puppy_ui_rect(rgb,pw,ph,bx,by,122,24,143,217,184);
            puppy_ui_rect(rgb,pw,ph,bx+1,by+1,120,22,42,68,66);
        }else if hov {
            puppy_ui_rect(rgb,pw,ph,bx,by,122,24,96,124,124);
            puppy_ui_rect(rgb,pw,ph,bx+1,by+1,120,22,44,62,66);
        }else {
            puppy_ui_rect(rgb,pw,ph,bx,by,122,24,52,70,74);
            puppy_ui_rect(rgb,pw,ph,bx+1,by+1,120,22,34,48,52);
        }
        let mc=puppy_parse_rgb(puppy_mat_color(i),0x66ad94);
        let mr=(mc>>16)&255;let mg=(mc>>8)&255;let mb=mc&255;
        puppy_ui_rect(rgb,pw,ph,bx+6,by+5,14,14,18,26,29);
        puppy_ui_rect(rgb,pw,ph,bx+7,by+6,12,12,mr,mg,mb);
        if puppy_mat_glossy(i) {
            let hr=puppy_limit(mr+75,0,255);let hg=puppy_limit(mg+75,0,255);let hb=puppy_limit(mb+75,0,255);
            puppy_ui_rect(rgb,pw,ph,bx+8,by+7,5,3,hr,hg,hb);
            puppy_ui_rect(rgb,pw,ph,bx+8,by+10,3,2,hr,hg,hb);
        }
        puppy_ui_text(rgb,pw,ph,bx+25,by+17,puppy_mat_label(i),bx+118);
        i=i+1;
    }
    // Color section
    puppy_ui_rect(rgb,pw,ph,12,213,pw-24,1,50,68,72);
    puppy_ui_tinted_text(rgb,pw,ph,12,229,"Color",140,puppy_toolbar_font,178);
    puppy_ui_tinted_text(rgb,pw,ph,pw-76,229,cur_hex,pw-12,puppy_toolbar_font,162);
    let cur_rgb=puppy_parse_rgb(cur_hex,0x66ad94);
    i=0;while i<16 {
        let col=i%8;let row=i/8;
        let sx=12+col*32;let sy=236+row*28;
        let sc=puppy_parse_rgb(puppy_swatch_hex(i),0x66ad94);
        let active=(sc==cur_rgb);let hov=(puppy_props_hover==200+i);
        if active {
            puppy_ui_rect(rgb,pw,ph,sx-1,sy-1,28,24,230,248,240);
            puppy_ui_rect(rgb,pw,ph,sx+1,sy+1,24,20,22,32,35);
            puppy_ui_rect(rgb,pw,ph,sx+2,sy+2,22,18,(sc>>16)&255,(sc>>8)&255,sc&255);
        }else if hov {
            puppy_ui_rect(rgb,pw,ph,sx-1,sy-1,28,24,160,196,190);
            puppy_ui_rect(rgb,pw,ph,sx+1,sy+1,24,20,(sc>>16)&255,(sc>>8)&255,sc&255);
        }else {
            puppy_ui_rect(rgb,pw,ph,sx,sy,26,22,56,74,78);
            puppy_ui_rect(rgb,pw,ph,sx+1,sy+1,24,20,(sc>>16)&255,(sc>>8)&255,sc&255);
        }
        i=i+1;
    }
    // Hex input row
    let preview_hex=cur_hex;
    if puppy_props_hex_buf && m_len(puppy_props_hex_buf+24) {
        let pn=puppy_props_normalize_hex(puppy_props_hex_buf+24);
        if pn {preview_hex=pn;}
    }
    let prgb=puppy_parse_rgb(preview_hex,cur_rgb);
    puppy_ui_rect(rgb,pw,ph,12,294,28,26,76,98,100);
    puppy_ui_rect(rgb,pw,ph,13,295,26,24,(prgb>>16)&255,(prgb>>8)&255,prgb&255);
    if puppy_props_hex_focus {
        puppy_ui_rect(rgb,pw,ph,46,294,136,26,143,217,184);
        puppy_ui_rect(rgb,pw,ph,47,295,134,24,19,30,34);
    }else {
        let br=62;let bg=82;let bb=86;
        if puppy_props_hover==2 {br=96;bg=124;bb=124;}
        puppy_ui_rect(rgb,pw,ph,46,294,136,26,br,bg,bb);
        puppy_ui_rect(rgb,pw,ph,47,295,134,24,21,32,36);
    }
    let shown=cur_hex;
    if puppy_props_hex_buf {shown=puppy_props_hex_buf+24;}
    puppy_ui_text_field(rgb,pw,ph,54,176,312,298,18,shown,puppy_props_hex_cursor,puppy_props_hex_anchor,0,puppy_props_hex_focus,puppy_caret_visible());
    // Apply button
    let ar=44;let ag=68;let ab=68;
    if puppy_props_hover==3 {ar=58;ag=92;ab=90;}
    puppy_ui_rect(rgb,pw,ph,188,294,pw-200,26,74,102,100);
    puppy_ui_rect(rgb,pw,ph,189,295,pw-202,24,ar,ag,ab);
    puppy_ui_text(rgb,pw,ph,207,312,"Apply",pw-14);
    // Footer divider & buttons
    puppy_ui_rect(rgb,pw,ph,1,327,pw-2,1,52,70,74);
    let rlabel="Reset";
    if puppy_props_open==2 {rlabel="Reset to part";}
    let rr=38;let rg=52;let rb=56;
    if cur_ov {rr=46;rg=64;rb=68;if puppy_props_hover==4 {rr=62;rg=86;rb=90;}}
    else if puppy_props_hover==4 {rr=48;rg=64;rb=68;}
    puppy_ui_rect(rgb,pw,ph,12,334,132,28,rr,rg,rb);
    let rtint=145;if cur_ov {rtint=232;}
    puppy_ui_tinted_text(rgb,pw,ph,22,353,rlabel,140,puppy_toolbar_font,rtint);
    let dr=48;let dg=84;let db=76;
    if puppy_props_hover==5 {dr=62;dg=108;db=96;}
    puppy_ui_rect(rgb,pw,ph,154,334,pw-166,28,dr,dg,db);
    puppy_ui_text(rgb,pw,ph,192,353,"Done",pw-16);
    if !puppy_props_tex {
        let p=m_take(8);store64(p,0);render_gl(puppy_device,"glGenTextures",1,p,0,0,0,0);
        puppy_props_tex=render_track(puppy_device,4,gui__u32(p));
        if !puppy_props_tex {return 0;}
    }
    render_gl(puppy_device,"glUseProgram",puppy_toolbar_program,0,0,0,0,0);
    render_gl(puppy_device,"glActiveTexture",0x84c0,0,0,0,0,0);
    render_gl(puppy_device,"glBindTexture",0x0de1,puppy_props_tex,0,0,0,0);
    puppy_ui_upload(rgb,pw,ph);
    let x0=px*pw_px/w;let x1=(px+pw)*pw_px/w;
    let y0=ph_px-(py+ph)*ph_px/h;let y1=ph_px-py*ph_px/h;
    render_gl(puppy_device,"glViewport",x0,y0,x1-x0,y1-y0,0,0);
    render_gl(puppy_device,"glDisable",0x0b71,0,0,0,0,0);
    render_gl(puppy_device,"glDisable",0x0b44,0,0,0,0,0);
    return render_draw(puppy_device,puppy_toolbar_vao,4,0,3);
}
