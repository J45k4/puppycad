// Native local AF_UNIX live bridge for AI agents (CLI, MCP, SDK) <-> open PuppyCAD GUI.
// Strictly local (0600 owner-only socket). Every agent batch commits as one Undo step.

global puppy_live_fd=-1;
global puppy_live_sock_path=0;
global puppy_live_reg_owned=0;
global puppy_live_libc=0;
global puppy_live_getenv_sym=0;
global puppy_last_shot_w=0;
global puppy_last_shot_h=0;
global puppy_live_dirty=0;

fn puppy_getenv(name) {
    if !puppy_live_libc {
        puppy_live_libc=ffi_open("libc.so.6");
        if puppy_live_libc {puppy_live_getenv_sym=ffi_symbol(puppy_live_libc,"getenv");}
    }
    if !puppy_live_getenv_sym {return 0;}
    let val=ffi_call(puppy_live_getenv_sym,name,0,0,0,0,0);
    if !val || !load8(val) {return 0;}
    return val;
}

// --- OpenGL PNG capture via shared libs/render/capture.flex ---
fn puppy_write_png_gl_rgba(path,rgba,w,h) {
    let dims=m_take(16);
    if !render_write_png_rgba(path,rgba,w,h,1600,1200,dims) {return 0;}
    puppy_last_shot_w=load64(dims);puppy_last_shot_h=load64(dims+8);
    return 1;
}

fn puppy_live_capture_png(path) {
    let dims=m_take(16);
    if !render_capture_png(puppy_device,path,1600,1200,dims) {return 0;}
    puppy_last_shot_w=load64(dims);puppy_last_shot_h=load64(dims+8);
    return 1;
}

// --- AF_UNIX Socket helpers ---
fn puppy_sock_set_timeout(fd,secs) {
    let tv=m_take(16);gui__zero(tv,16);
    store64(tv,secs);
    syscall(54,fd,1,20,tv,16,0); // SO_RCVTIMEO
    syscall(54,fd,1,21,tv,16,0); // SO_SNDTIMEO
    return 1;
}
fn puppy_sockaddr_un(path) {
    let n=m_len(path);
    if n<=0 || n>107 {return 0;}
    let sa=m_take(110);gui__zero(sa,110);
    store8(sa,1);store8(sa+1,0); // AF_UNIX = 1 (little-endian u16)
    m_copy(sa+2,path,n);
    store8(sa+2+n,0);
    return sa;
}
fn puppy_live_write_registry() {
    if !puppy_live_sock_path {return 0;}
    let reg=puppy_getenv("PUPPYCAD_LIVE_REGISTRY");
    if !reg {
        if puppy_getenv("PUPPYCAD_LIVE_SOCK") {return 0;}
        reg="/tmp/puppycad-active.json";
    }
    let obj=j_object();
    cg_j_int(obj,"pid",syscall(39,0,0,0,0,0,0));
    cg_j_text(obj,"socket",puppy_live_sock_path+24);
    if puppy_path {cg_j_text(obj,"path",puppy_path);}
    let text=j_encode(obj);
    if puppy_write(reg,text,m_len(text)) {
        syscall(90,reg,384,0,0,0,0);
        puppy_live_reg_owned=1;
    }
    return 1;
}
fn puppy_live_start() {
    if puppy_live_fd>=0 {return 1;}
    let dis=puppy_getenv("PUPPYCAD_LIVE_DISABLE");
    if dis && m_eq(dis,"1") {return 0;}
    let path=puppy_getenv("PUPPYCAD_LIVE_SOCK");
    if !path {
        let pid=syscall(39,0,0,0,0,0,0);
        path=m_cat("/tmp/puppycad-live-",m_cat(m_int(pid),".sock"));
    }
    if m_len(path)>107 {return 0;}
    let fd=syscall(41,1,1|0x800|0x80000,0,0,0,0); // AF_UNIX, SOCK_STREAM|SOCK_NONBLOCK|SOCK_CLOEXEC
    if fd<0 {return 0;}
    syscall(87,path,0,0,0,0,0); // unlink any stale socket at this path
    let sa=puppy_sockaddr_un(path);
    if !sa || syscall(49,fd,sa,2+m_len(path)+1,0,0,0)<0 {
        syscall(3,fd,0,0,0,0,0);return 0;
    }
    syscall(90,path,384,0,0,0,0); // chmod 0600 (owner-only)
    if syscall(50,fd,16,0,0,0,0)<0 {
        syscall(3,fd,0,0,0,0,0);syscall(87,path,0,0,0,0,0);return 0;
    }
    puppy_live_fd=fd;
    puppy_live_sock_path=puppy_snapshot(path);
    puppy_live_write_registry();
    return 1;
}
fn puppy_live_stop() {
    if puppy_live_fd>=0 {syscall(3,puppy_live_fd,0,0,0,0,0);puppy_live_fd=-1;}
    if puppy_live_sock_path {
        syscall(87,puppy_live_sock_path+24,0,0,0,0,0);
        if puppy_live_reg_owned {
            let reg=puppy_getenv("PUPPYCAD_LIVE_REGISTRY");
            if !reg {reg="/tmp/puppycad-active.json";}
            let cur=puppy_read(reg);
            if cur {
                let obj=j_parse(cur);
                if obj && j_integer(obj,"pid")==syscall(39,0,0,0,0,0,0) {
                    syscall(87,reg,0,0,0,0,0);
                }
            }
            puppy_live_reg_owned=0;
        }
        puppy_drop(puppy_live_sock_path);puppy_live_sock_path=0;
    }
    return 1;
}

// --- Live Command Helpers ---
fn puppy_live_ok() {
    let o=j_object();j_add(o,"ok",j_new(5,1));return o;
}
fn puppy_live_err(msg) {
    if !msg || !m_len(msg) {msg="Command failed";}
    let o=j_object();j_add(o,"ok",j_new(5,0));cg_j_text(o,"error",msg);return o;
}
fn puppy_live_mm_vec(x_nm,y_nm,z_nm) {
    let a=j_array();
    j_add(a,0,cg_json_number(x_nm));
    j_add(a,0,cg_json_number(y_nm));
    j_add(a,0,cg_json_number(z_nm));
    return a;
}
fn puppy_live_find_item_by_id_or_name(items,wanted) {
    if !items || !wanted || !m_len(wanted) {return 0;}
    let item=pc_first(items);
    while item {
        if m_eq(j_string(item,"id"),wanted) || m_eq(j_string(item,"name"),wanted) {return item;}
        if m_eq(j_string(item,"kind"),"folder") {
            let found=puppy_live_find_item_by_id_or_name(j_get(item,"items"),wanted);
            if found {return found;}
        }
        item=load64(item+24);
    }
    return 0;
}
fn puppy_live_find_instance(asm,wanted) {
    if !asm || !wanted || !m_len(wanted) {return 0;}
    let inst=pc_first(j_get(j_get(asm,"data"),"instances"));
    while inst {
        if m_eq(j_string(inst,"id"),wanted) || m_eq(j_string(inst,"name"),wanted) {return inst;}
        inst=load64(inst+24);
    }
    return 0;
}
fn puppy_live_find_sketch(part,wanted) {
    let nodes=pc_nodes(part);
    if !nodes {return 0;}
    let last=0;let row=pc_first(nodes);
    while row {
        if m_eq(j_string(row,"type"),"sketch") {
            if wanted && m_len(wanted) && (m_eq(j_string(row,"id"),wanted) || m_eq(j_string(row,"name"),wanted)) {
                return row;
            }
            last=row;
        }
        row=load64(row+24);
    }
    if wanted && m_len(wanted) {return 0;}
    return last;
}
fn puppy_live_apply_view_preset(preset) {
    if !preset || !m_len(preset) || m_eq(preset,"current") {return 1;}
    if m_eq(preset,"fit") {return puppy_fit();}
    if m_eq(preset,"front") {return puppy_standard_view(0);}
    if m_eq(preset,"right") {return puppy_standard_view(1);}
    if m_eq(preset,"top") {return puppy_standard_view(2);}
    if m_eq(preset,"back") {return puppy_standard_view(3);}
    if m_eq(preset,"left") {return puppy_standard_view(4);}
    if m_eq(preset,"bottom") {return puppy_standard_view(5);}
    if m_eq(preset,"iso") || m_eq(preset,"isometric") {return puppy_standard_view(6);}
    return 0;
}

fn puppy_live_cmd_status(project) {
    let out=puppy_live_ok();
    cg_j_int(out,"pid",syscall(39,0,0,0,0,0,0));
    if puppy_live_sock_path {cg_j_text(out,"socket",puppy_live_sock_path+24);}
    if puppy_path {cg_j_text(out,"path",puppy_path);}
    j_add(out,"binary",j_new(5,puppy_file_binary!=0));
    j_add(out,"unsaved",j_new(5,puppy_has_unsaved_changes()!=0));
    let mode="part";
    if cad_project_is_studio(project) {mode="studio";}
    else if puppy_draft {mode="sketch";}
    else if m_eq(j_string(cad_project_item(project),"type"),"assembly") {mode="assembly";}
    cg_j_text(out,"mode",mode);
    let item=cad_project_item(project);
    if item {
        let ai=j_object();
        cg_j_text(ai,"id",j_string(item,"id"));
        cg_j_text(ai,"type",j_string(item,"type"));
        cg_j_text(ai,"name",j_string(item,"name"));
        j_add(out,"activeItem",ai);
    }
    let sel=j_object();
    if puppy_pick_id {cg_j_text(sel,"id",puppy_pick_id+24);}
    if puppy_selected_mate {cg_j_text(sel,"mateId",puppy_selected_mate+24);}
    if puppy_selected_face {j_add(sel,"face",j_parse(puppy_selected_face+24));}
    if puppy_selected_edge {cg_j_text(sel,"edge",puppy_selected_edge+24);}
    if puppy_sel_edge_length>0 {j_add(sel,"edgeLengthMm",cg_json_number(puppy_sel_edge_length));}
    j_add(out,"selection",sel);
    return out;
}

fn puppy_live_cmd_inspect(project) {
    let out=puppy_live_ok();
    if puppy_path {cg_j_text(out,"path",puppy_path);}
    j_add(out,"binary",j_new(5,puppy_file_binary!=0));
    j_add(out,"document",project);
    return out;
}

fn puppy_live_cmd_query(project) {
    let out=puppy_live_ok();
    if puppy_mesh_bounds && !puppy_empty {
        let b=j_object();
        let x0=load64(puppy_mesh_bounds);let y0=load64(puppy_mesh_bounds+8);let z0=load64(puppy_mesh_bounds+16);
        let x1=load64(puppy_mesh_bounds+24);let y1=load64(puppy_mesh_bounds+32);let z1=load64(puppy_mesh_bounds+40);
        j_add(b,"minMm",puppy_live_mm_vec(x0,y0,z0));
        j_add(b,"maxMm",puppy_live_mm_vec(x1,y1,z1));
        j_add(b,"sizeMm",puppy_live_mm_vec(x1-x0,y1-y0,z1-z0));
        j_add(out,"bounds",b);
    }
    let objs=j_array();
    if puppy_catalog && !puppy_empty {
        let entry=pc_first(j_parse(puppy_catalog+24));
        while entry {
            let o=j_object();
            cg_j_text(o,"id",j_string(entry,"id"));
            cg_j_text(o,"name",j_string(entry,"name"));
            if m_len(j_string(entry,"part")) {cg_j_text(o,"partId",j_string(entry,"part"));}
            cg_j_text(o,"color",puppy_resolve_part_color_str(project,entry));
            cg_j_text(o,"material",puppy_mat_key(puppy_resolve_part_mat_id(project,entry)));
            let eb=j_get(entry,"bounds");
            if eb {
                let p0=pc_first(eb);let p1=0;if p0 {p1=load64(p0+24);}
                if p0 && p1 {
                    let lo=cg_vector(p0,0);let hi=cg_vector(p1,0);
                    j_add(o,"minMm",puppy_live_mm_vec(load64(lo),load64(lo+8),load64(lo+16)));
                    j_add(o,"maxMm",puppy_live_mm_vec(load64(hi),load64(hi+8),load64(hi+16)));
                    j_add(o,"sizeMm",puppy_live_mm_vec(load64(hi)-load64(lo),load64(hi+8)-load64(lo+8),load64(hi+16)-load64(lo+16)));
                }
            }
            j_add(objs,0,o);
            entry=load64(entry+24);
        }
    }
    j_add(out,"objects",objs);
    let sel=j_object();
    if puppy_pick_id {cg_j_text(sel,"id",puppy_pick_id+24);}
    if puppy_selected_edge {cg_j_text(sel,"edge",puppy_selected_edge+24);}
    if puppy_sel_edge_length>0 {j_add(sel,"edgeLengthMm",cg_json_number(puppy_sel_edge_length));}
    j_add(out,"selection",sel);
    return out;
}

// Execute a single typed op on `doc` (returns updated doc or 0 with cg_error set).
fn puppy_live_exec_op(doc,op,flags_out) {
    // flags_out[0]=doc_changed, [8]=reset_cam, [16]=want_save, [24]=want_undo, [32]=want_redo, [40]=view_preset
    let kind=j_string(op,"op");
    if !m_len(kind) {cg_fail("Operation missing 'op' field");return 0;}
    if m_eq(kind,"save") {store64(flags_out+16,1);return doc;}
    if m_eq(kind,"undo") {store64(flags_out+24,1);return doc;}
    if m_eq(kind,"redo") {store64(flags_out+32,1);return doc;}
    if m_eq(kind,"view") {
        let p=j_string(op,"preset");if !m_len(p) {p="fit";}
        store64(flags_out+40,p);return doc;
    }
    if m_eq(kind,"create_part") || m_eq(kind,"create_assembly") {
        let ik="part";if m_eq(kind,"create_assembly") {ik="assembly";}
        let next=cad_project_add_item_in(doc,ik,j_string(op,"folder"));
        if !next {return 0;}
        if m_eq(kind,"create_part") {puppy_strip_default_sketch(cad_project_item(next));}
        let nm=j_string(op,"name");
        if m_len(nm) {
            let created=cad_project_item(next);
            if created {cg_j_text(created,"name",nm);}
        }
        store64(flags_out,1);store64(flags_out+8,1);
        return next;
    }
    if m_eq(kind,"open_item") {
        let target=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"target"));
        if !target {cg_fail("Item not found");return 0;}
        let sel=pc_item_path_json(j_get(doc,"items"),j_string(target,"id"));
        if !sel {cg_fail("Cannot resolve item path");return 0;}
        cg_j_set(doc,"selectedPath",sel);
        store64(flags_out,1);store64(flags_out+8,1);
        return doc;
    }
    if m_eq(kind,"add_sketch") {
        let plane=j_string(op,"plane");
        let pcode="XY";
        if m_eq(plane,"Front") || m_eq(plane,"XZ") {pcode="XZ";}
        else if m_eq(plane,"Right") || m_eq(plane,"YZ") {pcode="YZ";}
        let next=cad_project_add_plane_sketch(doc,pcode);
        if !next {return 0;}
        let nm=j_string(op,"name");
        if m_len(nm) {
            let sk=puppy_live_find_sketch(cad_project_part(next),"");
            if sk {cg_j_text(sk,"name",nm);}
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"add_rectangle") || m_eq(kind,"add_line") || m_eq(kind,"add_circle") {
        let part=cad_project_part(doc);
        if !part {cg_fail("Active item is not a part");return 0;}
        let sk=puppy_live_find_sketch(part,j_string(op,"sketch"));
        if !sk {cg_fail("Sketch not found");return 0;}
        let sk_id=j_string(sk,"id");
        let p0=0;let p1=0;let pk="rectangle";
        if m_eq(kind,"add_circle") {
            pk="circle";
            let cx=cg_number(j_get(op,"cx"));let cy=cg_number(j_get(op,"cy"));
            let r=cg_number(j_get(op,"radius"));
            if r<=0 {cg_fail("Circle radius must be positive");return 0;}
            p0=cg_v(cx,cy,0);p1=cg_v(cx+r,cy,0);
        }else {
            if m_eq(kind,"add_line") {pk="line";}
            if j_get(op,"width") && j_get(op,"height") && m_eq(kind,"add_rectangle") {
                let cx=cg_number(j_get(op,"cx"));let cy=cg_number(j_get(op,"cy"));
                let hw=cg_number(j_get(op,"width"))/2;let hh=cg_number(j_get(op,"height"))/2;
                p0=cg_v(cx-hw,cy-hh,0);p1=cg_v(cx+hw,cy+hh,0);
            }else {
                p0=cg_v(cg_number(j_get(op,"x0")),cg_number(j_get(op,"y0")),0);
                p1=cg_v(cg_number(j_get(op,"x1")),cg_number(j_get(op,"y1")),0);
            }
        }
        if !cad_project_add_primitive(doc,sk_id,pk,p0,p1) {return 0;}
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"extrude") {
        let part=cad_project_part(doc);
        if !part {cg_fail("Active item is not a part");return 0;}
        let sk=puppy_live_find_sketch(part,j_string(op,"sketch"));
        if !sk {cg_fail("Sketch not found");return 0;}
        let prof=j_integer(op,"profile");if prof<=0 {prof=1;}
        let depth=cg_number(j_get(op,"depth"));
        if depth<=0 {cg_fail("Extrude depth must be positive");return 0;}
        let oper=j_string(op,"operation");if !m_len(oper) {oper="newBody";}
        let next=cad_project_add_extrusion(doc,j_string(sk,"id"),prof,depth,oper);
        if !next {return 0;}
        let nm=j_string(op,"name");
        if m_len(nm) {
            let row=pc_first(pc_nodes(cad_project_part(next)));let last=0;
            while row {if m_eq(j_string(row,"type"),"extrude") {last=row;}row=load64(row+24);}
            if last {cg_j_text(last,"name",nm);}
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"set_dimension") {
        let part=cad_project_part(doc);
        if !part {cg_fail("Active item is not a part");return 0;}
        let want=j_string(op,"feature");
        let node=0;let row=pc_first(pc_nodes(part));
        while row && !node {
            if (!m_len(want) && puppy_driving_feature(row))
                || (m_len(want) && (m_eq(j_string(row,"id"),want) || m_eq(j_string(row,"name"),want))) {
                node=row;
            }
            row=load64(row+24);
        }
        if !node {cg_fail("Feature not found");return 0;}
        let val=j_get(op,"value");
        if !val {cg_fail("Missing 'value'");return 0;}
        let ftype=j_string(node,"type");
        if m_eq(ftype,"extrude") {
            if !cad_project_set_depth(doc,j_string(node,"id"),val) {return 0;}
        }else if m_eq(ftype,"edgeFinish") {
            if !cad_project_set_edge_size(doc,j_string(node,"id"),val) {return 0;}
        }else {
            let field=j_string(op,"field");if !m_len(field) {field="depth";}
            cg_j_set(node,field,val);
        }
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"insert_occurrence") {
        let part_ref=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"part"));
        if !part_ref || !m_eq(j_string(part_ref,"type"),"part") {cg_fail("Part not found");return 0;}
        let asm_ref=cad_project_item(doc);
        if m_len(j_string(op,"assembly")) {
            asm_ref=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"assembly"));
            if !asm_ref || !m_eq(j_string(asm_ref,"type"),"assembly") {cg_fail("Assembly not found");return 0;}
            cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm_ref,"id")));
        }
        let next=cad_project_insert_instance(doc,j_string(part_ref,"id"));
        if !next {return 0;}
        let a=cad_project_item(next);
        let inst=pc_first(j_get(j_get(a,"data"),"instances"));
        while inst && load64(inst+24) {inst=load64(inst+24);}
        if inst {
            let nm=j_string(op,"name");if m_len(nm) {cg_j_text(inst,"name",nm);}
            let tr_arr=j_get(op,"translation");let rot_arr=j_get(op,"rotation");
            if tr_arr || rot_arr {
                let tf=j_get(inst,"transform");if !tf {tf=j_object();j_add(inst,"transform",tf);}
                if tr_arr {
                    let p0=pc_first(tr_arr);let p1=0;let p2=0;
                    if p0 {p1=load64(p0+24);}if p1 {p2=load64(p1+24);}
                    if p0 && p1 && p2 {
                        let t=j_object();j_add(t,"x",cg_json_number(cg_number(p0)));j_add(t,"y",cg_json_number(cg_number(p1)));j_add(t,"z",cg_json_number(cg_number(p2)));
                        cg_j_set(tf,"translation",t);
                    }
                }
                if rot_arr {
                    let p0=pc_first(rot_arr);let p1=0;let p2=0;
                    if p0 {p1=load64(p0+24);}if p1 {p2=load64(p1+24);}
                    if p0 && p1 && p2 {
                        let r=j_object();j_add(r,"x",cg_json_number(cg_number(p0)));j_add(r,"y",cg_json_number(cg_number(p1)));j_add(r,"z",cg_json_number(cg_number(p2)));
                        cg_j_set(tf,"rotation",r);
                    }
                }
            }
        }
        store64(flags_out,1);return next;
    }
    if m_eq(kind,"move_occurrence") {
        let asm=cad_project_item(doc);
        if m_len(j_string(op,"assembly")) {asm=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"assembly"));}
        if !asm || !m_eq(j_string(asm,"type"),"assembly") {cg_fail("Assembly not found");return 0;}
        let want=j_string(op,"instance");if !m_len(want) {want=j_string(op,"target");}
        let inst=puppy_live_find_instance(asm,want);
        if !inst {cg_fail("Occurrence not found");return 0;}
        let tf=j_get(inst,"transform");if !tf {tf=j_object();j_add(inst,"transform",tf);}
        let cur_t=j_get(tf,"translation");
        let cx=0;let cy=0;let cz=0;
        if cur_t {cx=cg_number(j_get(cur_t,"x"));cy=cg_number(j_get(cur_t,"y"));cz=cg_number(j_get(cur_t,"z"));}
        let tr_arr=j_get(op,"translation");let d_arr=j_get(op,"delta");
        if tr_arr {
            let p0=pc_first(tr_arr);let p1=0;let p2=0;if p0 {p1=load64(p0+24);}if p1 {p2=load64(p1+24);}
            if p0 && p1 && p2 {cx=cg_number(p0);cy=cg_number(p1);cz=cg_number(p2);}
        }
        if d_arr {
            let p0=pc_first(d_arr);let p1=0;let p2=0;if p0 {p1=load64(p0+24);}if p1 {p2=load64(p1+24);}
            if p0 && p1 && p2 {cx=cx+cg_number(p0);cy=cy+cg_number(p1);cz=cz+cg_number(p2);}
        }
        let t=j_object();j_add(t,"x",cg_json_number(cx));j_add(t,"y",cg_json_number(cy));j_add(t,"z",cg_json_number(cz));
        cg_j_set(tf,"translation",t);
        let rot_arr=j_get(op,"rotation");
        if rot_arr {
            let p0=pc_first(rot_arr);let p1=0;let p2=0;if p0 {p1=load64(p0+24);}if p1 {p2=load64(p1+24);}
            if p0 && p1 && p2 {
                let r=j_object();j_add(r,"x",cg_json_number(cg_number(p0)));j_add(r,"y",cg_json_number(cg_number(p1)));j_add(r,"z",cg_json_number(cg_number(p2)));
                cg_j_set(tf,"rotation",r);
            }
        }
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"set_collision") {
        let asm=cad_project_item(doc);
        if m_len(j_string(op,"assembly")) {asm=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"assembly"));}
        if !asm || !m_eq(j_string(asm,"type"),"assembly") {cg_fail("Assembly not found");return 0;}
        let want=j_string(op,"instance");if !m_len(want) {want=j_string(op,"target");}
        let inst=puppy_live_find_instance(asm,want);
        if !inst {cg_fail("Occurrence not found");return 0;}
        let en=j_get(op,"enabled");
        cg_j_set(inst,"collision",j_new(5,j_value(en)!=0));
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"set_appearance") {
        let want=j_string(op,"target");
        let target=0;
        let active=cad_project_item(doc);
        if cad_project_is_studio(doc) {
            target=pc_find(j_get(doc,"parts"),want);
            if !target && !m_len(want) {target=pc_first(j_get(doc,"parts"));}
        }else {
            if m_len(j_string(op,"assembly")) {
                let asm=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"assembly"));
                if asm {target=puppy_live_find_instance(asm,want);}
            }
            if !target && active && m_eq(j_string(active,"type"),"assembly") {
                let w=want;if !m_len(w) && puppy_pick_id {w=puppy_pick_id+24;}
                target=puppy_live_find_instance(active,w);
            }
            if !target && m_len(want) {target=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),want);}
            if !target && active && m_eq(j_string(active,"type"),"part") {target=active;}
        }
        if !target {cg_fail("Appearance target not found");return 0;}
        if j_value(j_get(op,"reset")) {
            puppy_j_remove(target,"color");puppy_j_remove(target,"material");
        }else {
            let mat=j_string(op,"material");let col=j_string(op,"color");
            if m_len(mat) {
                let mid=puppy_mat_id_from_name(mat);
                cg_j_text(target,"material",puppy_mat_key(mid));
                if !m_len(col) {cg_j_text(target,"color",puppy_mat_color(mid));}
            }
            if m_len(col) {
                let norm=puppy_props_normalize_hex(col);
                if !norm {cg_fail("Invalid hex color");return 0;}
                cg_j_text(target,"color",norm);
            }
        }
        store64(flags_out,1);return doc;
    }
    if m_eq(kind,"rename") {
        let want=j_string(op,"target");let nm=j_string(op,"name");
        if !m_len(nm) {cg_fail("Missing 'name'");return 0;}
        let target=0;
        let active=cad_project_item(doc);
        if active && m_eq(j_string(active,"type"),"assembly") {target=puppy_live_find_instance(active,want);}
        if !target {target=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),want);}
        if !target {cg_fail("Target not found");return 0;}
        cg_j_text(target,"name",nm);
        store64(flags_out,1);return doc;
    }
    cg_fail(m_cat("Unknown op: ",kind));return 0;
}

fn puppy_live_commit_doc(new_doc,reset_cam,status_label) {
    if !reset_cam {puppy_keep_camera=1;}
    let ok=puppy_refresh(new_doc);
    puppy_keep_camera=0;
    if !ok {return 0;}
    puppy_push(new_doc);
    if reset_cam {
        let active=cad_project_item(new_doc);
        if active {puppy_design_select_item(active);}
    }
    puppy_tree_dirty=1;puppy_toolbar_dirty=1;
    puppy_title(new_doc,status_label);
    return 1;
}

fn puppy_live_handle(req_text) {
    let req=j_parse(req_text);
    if !req || j_kind(req)!=4 {return puppy_live_err("Invalid JSON request");}
    let cmd=j_string(req,"cmd");
    let project=cad_project_open(puppy_history+24);
    if m_eq(cmd,"status") {return puppy_live_cmd_status(project);}
    if m_eq(cmd,"inspect") {return puppy_live_cmd_inspect(project);}
    if m_eq(cmd,"query") {return puppy_live_cmd_query(project);}
    if m_eq(cmd,"save") {
        puppy_save(project);
        let out=puppy_live_ok();cg_j_text(out,"path",puppy_path);
        j_add(out,"unsaved",j_new(5,puppy_has_unsaved_changes()!=0));
        return out;
    }
    if m_eq(cmd,"undo") {
        puppy_command(29,192);
        puppy_live_dirty=1;
        let out=puppy_live_ok();cg_j_text(out,"status","Undone");return out;
    }
    if m_eq(cmd,"redo") {
        puppy_command(28,192);
        puppy_live_dirty=1;
        let out=puppy_live_ok();cg_j_text(out,"status","Redone");return out;
    }
    if m_eq(cmd,"view") {
        let preset=j_string(req,"preset");if !m_len(preset) {preset="fit";}
        if !puppy_live_apply_view_preset(preset) {return puppy_live_err("Unknown view preset");}
        puppy_live_dirty=1;
        let out=puppy_live_ok();cg_j_text(out,"preset",preset);return out;
    }
    if m_eq(cmd,"screenshot") {
        let path=j_string(req,"out");
        if !m_len(path) {return puppy_live_err("Missing 'out' PNG path");}
        let preset=j_string(req,"view");
        if m_len(preset) && !m_eq(preset,"current") {
            if !puppy_live_apply_view_preset(preset) {return puppy_live_err("Unknown view preset");}
            puppy_live_dirty=1;
        }
        puppy_draw_frame(0);
        if !puppy_live_capture_png(path) {return puppy_live_err("Failed to capture PNG");}
        let out=puppy_live_ok();
        cg_j_text(out,"path",path);
        cg_j_int(out,"width",puppy_last_shot_w);
        cg_j_int(out,"height",puppy_last_shot_h);
        return out;
    }
    if m_eq(cmd,"set_doc") {
        let doc=j_get(req,"document");
        if !doc || j_kind(doc)!=4 {return puppy_live_err("Missing 'document' object");}
        let staged=j_parse(j_encode(doc));
        let reset_cam=j_value(j_get(req,"fit"))!=0;
        if !puppy_live_commit_doc(staged,reset_cam,"Updated by live agent") {
            return puppy_live_err(cg_error);
        }
        puppy_live_dirty=1;
        if j_value(j_get(req,"save")) {puppy_save(cad_project_open(puppy_history+24));}
        let out=puppy_live_ok();cg_j_text(out,"status","Document updated");return out;
    }
    if m_eq(cmd,"apply") {
        let ops=j_get(req,"ops");
        if !ops || j_kind(ops)!=3 {return puppy_live_err("Missing 'ops' array");}
        let staged=j_parse(j_encode(project));
        let flags=m_take(48);gui__zero(flags,48);
        let op=pc_first(ops);let idx=0;
        while op {
            cg_begin();
            let next=puppy_live_exec_op(staged,op,flags);
            if !next {
                let err=puppy_live_err(cg_error);
                cg_j_int(err,"failedOpIndex",idx);
                return err;
            }
            staged=next;
            op=load64(op+24);idx=idx+1;
        }
        if load64(flags) {
            if !puppy_live_commit_doc(staged,load64(flags+8)!=0,"Updated by live agent") {
                return puppy_live_err(cg_error);
            }
            puppy_live_dirty=1;
        }
        if load64(flags+24) {puppy_command(29,192);puppy_live_dirty=1;}
        if load64(flags+32) {puppy_command(28,192);puppy_live_dirty=1;}
        if load64(flags+40) {puppy_live_apply_view_preset(load64(flags+40));puppy_live_dirty=1;}
        if load64(flags+16) || j_value(j_get(req,"save")) {puppy_save(cad_project_open(puppy_history+24));}
        let out=puppy_live_ok();
        cg_j_int(out,"applied",idx);
        return out;
    }
    return puppy_live_err(m_cat("Unknown live command: ",cmd));
}

fn puppy_live_poll() {
    if puppy_live_fd<0 {return 0;}
    puppy_live_dirty=0;
    while 1 {
        let client=syscall(288,puppy_live_fd,0,0,0x80000,0,0); // accept4(..., SOCK_CLOEXEC)
        if client<0 {return puppy_live_dirty;}
        let mark=m_mark();cg_begin();
        puppy_sock_set_timeout(client,2);
        let req_buf=m_buffer();let chunk=m_take(4096);let done=0;
        while !done {
            let n=syscall(0,client,chunk,4096,0,0,0);
            if n>0 {
                let i=0;while i<n && load8(chunk+i)!=10 {i=i+1;}
                m_append(req_buf,chunk,i);
                if i<n || load64(req_buf+8)>=4194304 {done=1;}
            }else if n!=-4 {done=1;}
        }
        let resp=puppy_live_handle(m_data(req_buf));
        let wire=m_cat(j_encode(resp),"\n");
        let wlen=m_len(wire);let sent=0;
        while sent<wlen {
            let w=syscall(1,client,wire+sent,wlen-sent,0,0,0);
            if w>0 {sent=sent+w;}else if w!=-4 {sent=wlen;}
        }
        syscall(3,client,0,0,0,0,0);
        m_reset(mark);
    }
    return puppy_live_dirty;
}

// --- Client side (`puppycad --live ...`) ---
fn puppy_live_discover_socket() {
    let env=puppy_getenv("PUPPYCAD_LIVE_SOCK");
    if env {return env;}
    let reg=puppy_getenv("PUPPYCAD_LIVE_REGISTRY");
    if !reg {reg="/tmp/puppycad-active.json";}
    let text=puppy_read(reg);
    if !text {return cg_fail("No running PuppyCAD GUI found (start PuppyCAD first or set PUPPYCAD_LIVE_SOCK)");}
    let obj=j_parse(text);
    let sock=j_string(obj,"socket");
    if !m_len(sock) {return cg_fail("Invalid active PuppyCAD session registry");}
    return sock;
}
fn puppy_live_client_rpc(sock_path,req_json) {
    if !sock_path || !m_len(sock_path) {sock_path=puppy_live_discover_socket();if !sock_path {return 0;}}
    let sa=puppy_sockaddr_un(sock_path);
    if !sa {return cg_fail("Invalid socket path");}
    let fd=syscall(41,1,1|0x80000,0,0,0,0); // blocking AF_UNIX SOCK_STREAM
    if fd<0 {return cg_fail("Cannot create local socket");}
    puppy_sock_set_timeout(fd,15);
    if syscall(42,fd,sa,2+m_len(sock_path)+1,0,0,0)<0 {
        syscall(3,fd,0,0,0,0,0);
        return cg_fail(m_cat("Cannot connect to live PuppyCAD GUI at ",sock_path));
    }
    let wire=m_cat(req_json,"\n");let wlen=m_len(wire);let sent=0;
    while sent<wlen {
        let w=syscall(1,fd,wire+sent,wlen-sent,0,0,0);
        if w>0 {sent=sent+w;}else if w!=-4 {syscall(3,fd,0,0,0,0,0);return cg_fail("Socket write failed");}
    }
    syscall(48,fd,1,0,0,0,0); // shutdown(SHUT_WR)
    let resp=m_buffer();let chunk=m_take(4096);let n=1;
    while n>0 || n==-4 {
        n=syscall(0,fd,chunk,4096,0,0,0);
        if n>0 {m_append(resp,chunk,n);}
    }
    syscall(3,fd,0,0,0,0,0);
    if !load64(resp+8) {return cg_fail("No response or timeout from live PuppyCAD GUI");}
    return m_data(resp);
}
fn puppy_read_stdin() {
    let buf=m_buffer();let chunk=m_take(4096);let n=1;
    while n>0 || n==-4 {
        n=syscall(0,0,chunk,4096,0,0,0);
        if n>0 {m_append(buf,chunk,n);}
    }
    return m_data(buf);
}
