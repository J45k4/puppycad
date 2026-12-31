// Native local AF_UNIX live bridge for AI agents (CLI, MCP, SDK) <-> open PuppyCAD GUI.
// Strictly local (0600 owner-only socket). Every agent batch commits as one Undo step.
import "live-ops.flex";
import "requirements.flex";
import "cad-library.flex";

global puppy_live_fd=-1;
global puppy_live_sock_path=0;
global puppy_live_reg_owned=0;
global puppy_live_libc=0;
global puppy_live_getenv_sym=0;
global puppy_live_setenv_sym=0;
global puppy_live_unsetenv_sym=0;
global puppy_last_shot_w=0;
global puppy_last_shot_h=0;
global puppy_live_dirty=0;
global puppy_web_mode=0;

fn puppy_ensure_libc() {
    if !puppy_live_libc {
        puppy_live_libc=ffi_open("libc.so.6");
        if puppy_live_libc {
            puppy_live_getenv_sym=ffi_symbol(puppy_live_libc,"getenv");
            puppy_live_setenv_sym=ffi_symbol(puppy_live_libc,"setenv");
            puppy_live_unsetenv_sym=ffi_symbol(puppy_live_libc,"unsetenv");
        }
    }
    return puppy_live_libc;
}
fn puppy_getenv(name) {
    puppy_ensure_libc();
    if !puppy_live_getenv_sym {return 0;}
    let val=ffi_call(puppy_live_getenv_sym,name,0,0,0,0,0);
    if !val || !load8(val) {return 0;}
    return val;
}
fn puppy_setenv(name,val) {
    puppy_ensure_libc();
    if !puppy_live_setenv_sym {return 0;}
    return ffi_call(puppy_live_setenv_sym,name,val,1,0,0,0)==0;
}
fn puppy_unsetenv(name) {
    puppy_ensure_libc();
    if !puppy_live_unsetenv_sym {return 0;}
    return ffi_call(puppy_live_unsetenv_sym,name,0,0,0,0,0)==0;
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
    if puppy_web_mode {return 0;}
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
    if puppy_web_mode {return 0;}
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
    puppy_pcb3d_cam_sync(project);
    let out=puppy_live_ok();
    cg_j_int(out,"pid",syscall(39,0,0,0,0,0,0));
    if puppy_live_sock_path {cg_j_text(out,"socket",puppy_live_sock_path+24);}
    if puppy_path {cg_j_text(out,"path",puppy_path);}
    j_add(out,"binary",j_new(5,puppy_file_format==PUPPY_FILE_BINARY));
    cg_j_text(out,"format",puppy_format_name(puppy_file_format));
    j_add(out,"unsaved",j_new(5,puppy_has_unsaved_changes()!=0));
    let mode="part";
    if cad_project_is_studio(project) {mode="studio";}
    else if puppy_draft {mode="sketch";}
    else if m_eq(j_string(cad_project_item(project),"type"),"assembly") {mode="assembly";}
    cg_j_text(out,"mode",mode);
    j_add(out,"viewport",puppy_scene_status());
    if puppy_product_view {j_add(out,"viewMode",puppy_product_status());}
    if sl_active {j_add(out,"slicer",sl_status());}
    if puppy_mrc_open && puppy_mrc_filter==8 && puppy_motor_last {
        let report=j_parse(puppy_motor_last+24);let panel=j_object();
        if puppy_mrc_sel_idx<9 {report=puppy_motor_case(report);}
        let selected=cad_drive_kind(puppy_mrc_sel_idx);
        if puppy_mrc_sel_idx==9 {selected="geometry";}
        if puppy_mrc_sel_idx==10 {selected="assembly";}
        cg_j_text(panel,"study",selected);
        cg_j_text(panel,"status",j_string(report,"status"));
        cg_j_text(panel,"name",j_string(report,"name"));
        cg_j_text(panel,"studyStatus",j_string(j_get(report,selected),"status"));
        j_add(out,"motorPanel",panel);
    }
    let item=cad_project_item(project);
    if item {
        let ai=j_object();
        cg_j_text(ai,"id",j_string(item,"id"));
        cg_j_text(ai,"type",j_string(item,"type"));
        cg_j_text(ai,"name",j_string(item,"name"));
        j_add(out,"activeItem",ai);
    }
    cg_j_int(out,"itemCount",puppy_live_count_cad_items(j_get(project,"items")));
    let cam=j_object();
    cg_j_int(cam,"zoom",puppy_zoom_val());
    j_add(cam,"orthographic",j_new(5,puppy_is_ortho()!=0));
    if puppy_pan {
        j_add(cam,"panMm",puppy_live_mm_vec(load64(puppy_pan),load64(puppy_pan+8),load64(puppy_pan+16)));
    }
    j_add(out,"camera",cam);
    if puppy_pcb_open && !puppy_pcb_view_3d {
        let p2=j_object();
        cg_j_int(p2,"zoom",puppy_pcb_zoom);
        cg_j_int(p2,"zoomPercent",(puppy_pcb_zoom*100)/900);
        j_add(out,"pcb2d",p2);
    }
    let sel=j_object();
    if puppy_pick_id {cg_j_text(sel,"id",puppy_pick_id+24);}
    if puppy_selected_mate {cg_j_text(sel,"mateId",puppy_selected_mate+24);}
    if puppy_selected_face {j_add(sel,"face",j_parse(puppy_selected_face+24));}
    if puppy_selected_edge {cg_j_text(sel,"edge",puppy_selected_edge+24);}
    if puppy_sel_edge_length>0 {j_add(sel,"edgeLengthMm",cg_json_number(puppy_sel_edge_length));}
    j_add(out,"selection",sel);
    if puppy_ar_race_active && puppy_ar_race_slots {
        let ar=j_object();
        j_add(ar,"active",j_new(5,1));
        j_add(ar,"done",j_new(5,puppy_ar_race_all_done()!=0));
        j_add(ar,"optimizePlacement",j_new(5,puppy_ar_race_opt_place!=0));
        cg_j_int(ar,"winner",puppy_ar_race_winner);
        cg_j_int(ar,"count",puppy_ar_race_count);
        cg_j_int(ar,"cols",puppy_ar_race_cols);
        cg_j_int(ar,"rows",puppy_ar_race_rows);
        let seeds=j_array();
        let k=0;
        while k<puppy_ar_race_count {
            let sl=puppy_ar_race_slots+k*160;
            let s_obj=j_object();
            cg_j_int(s_obj,"seed",load64(sl+8));
            cg_j_int(s_obj,"stage",load64(sl+16));
            cg_j_int(s_obj,"pct",load64(sl+144));
            cg_j_int(s_obj,"routed",load64(sl+96));
            cg_j_int(s_obj,"total",load64(sl+104));
            cg_j_int(s_obj,"vias",load64(sl+112));
            cg_j_int(s_obj,"segs",load64(sl+136));
            cg_j_int(s_obj,"lengthMm",load64(sl+120));
            cg_j_int(s_obj,"score",load64(sl+128));
            let pctx=load64(sl+152);
            if pctx {
                if load64(sl+16)<0 {
                    cg_j_int(s_obj,"placeViolations",load64(pctx+160));
                    cg_j_int(s_obj,"hpwlMm",load64(pctx+168));
                    cg_j_int(s_obj,"crossings",load64(pctx+176));
                    cg_j_int(s_obj,"placeScore",load64(pctx+152));
                }else {
                    cg_j_int(s_obj,"placeViolations",load64(pctx+128));
                    cg_j_int(s_obj,"hpwlMm",load64(pctx+136));
                    cg_j_int(s_obj,"crossings",load64(pctx+144));
                    cg_j_int(s_obj,"placeScore",load64(pctx+120));
                }
            }
            j_add(seeds,0,s_obj);
            k=k+1;
        }
        j_add(ar,"seeds",seeds);
        j_add(out,"autorouteRace",ar);
    }
    let eh=j_object();
    j_add(eh,"open",j_new(5,puppy_ehist_open!=0));
    cg_j_int(eh,"activeId",puppy_ehist_active_id);
    cg_j_int(eh,"compareId",puppy_ehist_compare_id);
    cg_j_int(eh,"filter",puppy_ehist_filter);
    cg_j_int(eh,"count",puppy_ehist_count);
    cg_j_int(eh,"checkpointCount",puppy_ehist_checkpoint_count());
    let e_nodes=j_array();
    let ei=0;
    while ei<puppy_ehist_count {
        let nd=puppy_ehist_nodes+ei*128;
        let eo=j_object();
        cg_j_int(eo,"id",load64(nd));
        cg_j_int(eo,"parentId",load64(nd+8));
        cg_j_text(eo,"label",load64(nd+24)+24);
        cg_j_text(eo,"summary",load64(nd+32)+24);
        let eauth="You";if load64(nd+40) {eauth="Agent";}
        cg_j_text(eo,"author",eauth);
        cg_j_int(eo,"domain",load64(nd+48));
        j_add(eo,"pinned",j_new(5,load64(nd+64)!=0));
        cg_j_int(eo,"branchCol",load64(nd+72));
        cg_j_int(eo,"tracks",load64(nd+80));
        cg_j_int(eo,"vias",load64(nd+88));
        cg_j_int(eo,"parts",load64(nd+96));
        cg_j_int(eo,"items",load64(nd+104));
        j_add(eo,"saved",j_new(5,load64(nd+112)!=0));
        j_add(e_nodes,0,eo);
        ei=ei+1;
    }
    j_add(eh,"nodes",e_nodes);
    j_add(out,"editHistory",eh);
    return out;
}

fn puppy_live_cmd_inspect(project,req) {
    let out=puppy_live_ok();
    if puppy_path {cg_j_text(out,"path",puppy_path);}
    j_add(out,"binary",j_new(5,puppy_file_format==PUPPY_FILE_BINARY));
    cg_j_text(out,"format",puppy_format_name(puppy_file_format));
    if j_value(j_get(req,"summary")) {
        let sum=j_object();
        let arr=j_array();
        puppy_live_summary_items(j_get(project,"items"),arr);
        j_add(sum,"items",arr);
        let esum=puppy_live_summary_electrical(project);
        if esum {j_add(sum,"electrical",esum);}
        j_add(out,"summary",sum);
        return out;
    }
    j_add(out,"document",project);
    return out;
}

fn puppy_live_add_bounds(out,lo,hi) {
    j_add(out,"minMm",puppy_live_mm_vec(load64(lo),load64(lo+8),load64(lo+16)));
    j_add(out,"maxMm",puppy_live_mm_vec(load64(hi),load64(hi+8),load64(hi+16)));
    j_add(out,"sizeMm",puppy_live_mm_vec(load64(hi)-load64(lo),load64(hi+8)-load64(lo+8),load64(hi+16)-load64(lo+16)));
    return out;
}

fn puppy_live_cmd_query(project,req) {
    let out=puppy_live_ok();
    let active=cad_project_item(project);
    let catalog=0;let mesh=0;
    if puppy_catalog && !puppy_empty {catalog=j_parse(puppy_catalog+24);}
    else if active && (m_eq(j_string(active,"type"),"part") || m_eq(j_string(active,"type"),"assembly")) {
        // A file or server query has no viewport buffers. Use the same
        // evaluated solids for the occurrence list and mechanical checks.
        mesh=cad_project_mesh(project);
        if mesh && !j_get(mesh,"error") {catalog=j_get(mesh,"parts");}
        cg_begin();
    }
    let overall=0;
    if !mesh && puppy_mesh_bounds && !puppy_empty {overall=puppy_mesh_bounds;}
    let objs=j_array();
    if catalog {
        let style=puppy_catalog_styles(project,catalog);
        let entry=pc_first(catalog);
        while entry {
            let o=j_object();
            cg_j_text(o,"id",j_string(entry,"id"));
            cg_j_text(o,"name",j_string(entry,"name"));
            if m_len(j_string(entry,"part")) {cg_j_text(o,"partId",j_string(entry,"part"));}
            cg_j_text(o,"color",load64(style));
            cg_j_text(o,"material",puppy_mat_key(load64(style+8)));
            style=style+24;
            let eb=j_get(entry,"bounds");
            if eb {
                let p0=pc_first(eb);let p1=0;if p0 {p1=load64(p0+24);}
                if p0 && p1 {
                    let lo=cg_vector(p0,0);let hi=cg_vector(p1,0);
                    if mesh {
                        if !overall {overall=m_take(48);m_copy(overall,lo,24);m_copy(overall+24,hi,24);}
                        else {
                            let i=0;
                            while i<24 {
                                if load64(lo+i)<load64(overall+i) {store64(overall+i,load64(lo+i));}
                                if load64(hi+i)>load64(overall+24+i) {store64(overall+24+i,load64(hi+i));}
                                i=i+8;
                            }
                        }
                    }
                    puppy_live_add_bounds(o,lo,hi);
                }
            }
            j_add(objs,0,o);
            entry=load64(entry+24);
        }
    }
    if overall {j_add(out,"bounds",puppy_live_add_bounds(j_object(),overall,overall+24));}
    j_add(out,"objects",objs);
    let sel=j_object();
    if puppy_pick_id {cg_j_text(sel,"id",puppy_pick_id+24);}
    if puppy_selected_edge {cg_j_text(sel,"edge",puppy_selected_edge+24);}
    if puppy_sel_edge_length>0 {j_add(sel,"edgeLengthMm",cg_json_number(puppy_sel_edge_length));}
    j_add(out,"selection",sel);
    if active && m_eq(j_string(active,"type"),"part") {
        if j_value(j_get(req,"include_edges")) {j_add(out,"edges",puppy_live_part_edges_json(active));}
        if j_value(j_get(req,"include_faces")) {j_add(out,"faces",puppy_live_part_faces_json(active));}
    }
    if j_value(j_get(req,"include_netlist")) {
        let elec=puppy_netlist_electrical(project);
        if elec {j_add(out,"netlist",j_parse(j_encode(elec)));}
        else {j_add(out,"netlist",j_object());}
        j_add(out,"erc",puppy_netlist_check(project));
    }
    if j_value(j_get(req,"include_pcb")) {
        let elec=puppy_netlist_electrical(project);
        let bs=puppy_pcb_boards(elec);
        if bs {j_add(out,"pcb",j_parse(j_encode(bs)));}
        else {j_add(out,"pcb",j_array());}
        j_add(out,"drc",puppy_pcb_check(project,j_string(req,"board")));
        let scid="";
        if puppy_pcb3d_sel_kind==1 && puppy_pcb3d_sel_id {scid=puppy_pcb3d_sel_id+24;}
        else if puppy_pcb_sel_ids {let sa=pc_first(j_parse(puppy_pcb_sel_ids+24));if sa {scid=j_value(sa);}}
        let snid="";
        if puppy_pcb3d_sel_kind==2 && puppy_pcb3d_sel_id {snid=puppy_pcb3d_sel_id+24;}
        else if puppy_pcb_sel_net_id {snid=puppy_pcb_sel_net_id+24;}
        if scid && m_len(scid) {cg_j_text(out,"selectedComponentId",scid);}
        if snid && m_len(snid) {cg_j_text(out,"selectedNetId",snid);}
    }
    let want_bom=j_value(j_get(req,"include_bom"))!=0;
    let want_mass=j_value(j_get(req,"include_mass"))!=0;
    if want_bom || want_mass {
        puppy_assembly_report_begin(active);
        let bom_out=m_take(8);store64(bom_out,0);
        let mass_report=puppy_mass_evaluate(project,j_string(req,"assembly"),mesh,bom_out,want_mass);
        if !mass_report || cg_error {return puppy_live_err(cg_error);}
        if want_bom && load64(bom_out) {j_add(out,"bom",load64(bom_out));}
        if want_mass {j_add(out,"massProperties",mass_report);}
    }
    if j_value(j_get(req,"include_bom_usage")) {
        puppy_assembly_report_begin(active);
        let wanted=j_string(req,"assembly");
        if m_len(wanted) {
            let assembly=puppy_req_assembly(project,wanted);
            if !assembly {return puppy_live_err(cg_error);}
            j_add(out,"bomUsage",puppy_bom_usage(project,assembly));
        }else {j_add(out,"bomUsage",puppy_bom_usage_project(project));}
        // A failed collection must never look like a bill with zero lines.
        if cg_error {return puppy_live_err(cg_error);}
    }
    if j_value(j_get(req,"include_mrc")) {
        let mech=puppy_mrc_mechanical(project);
        if mech {j_add(out,"mechanical",j_parse(j_encode(mech)));}
        else {j_add(out,"mechanical",j_object());}
        let sw=j_value(j_get(req,"sweep_joints"))!=0;
        let anim=j_string(req,"animation");
        let samp=j_integer(req,"samples");
        if !puppy_geo_valid_samples(req) {samp=-1;}
        let policy=j_object();
        if j_value(j_get(req,"require_joint_specs")) {j_add(policy,"requireJointSpecs",j_new(5,1));}
        j_add(out,"mrc",puppy_mrc_run(project,j_string(req,"assembly"),sw,anim,samp,policy,mesh));
    }
    if j_value(j_get(req,"include_pdn")) {
        j_add(out,"pdn",puppy_pdn_solve(project,req));
    }
    if j_value(j_get(req,"include_section")) {
        j_add(out,"section",puppy_section_slice(project,req));
    }
    if j_value(j_get(req,"include_audit")) {
        let a_req=j_object();cg_j_text(a_req,"kind","shell_audit");
        if m_len(j_string(req,"assembly")) {cg_j_text(a_req,"assembly",j_string(req,"assembly"));}
        j_add(out,"shellAudit",puppy_sim_run(project,a_req));
    }
    if j_value(j_get(req,"include_fea")) {
        let f_req=j_object();cg_j_text(f_req,"kind","beam_fea");
        if m_len(j_string(req,"assembly")) {cg_j_text(f_req,"assembly",j_string(req,"assembly"));}
        j_add(out,"beamFea",puppy_sim_run(project,f_req));
    }
    if j_value(j_get(req,"include_aero")) {
        let ae_req=j_object();cg_j_text(ae_req,"kind","aero");
        if m_len(j_string(req,"assembly")) {cg_j_text(ae_req,"assembly",j_string(req,"assembly"));}
        j_add(out,"aero",puppy_sim_run(project,ae_req));
    }
    if j_value(j_get(req,"include_section_props")) {
        let s_req=j_object();cg_j_text(s_req,"kind","section_props");
        j_add(out,"sectionProps",puppy_sim_run(project,s_req));
    }
    return out;
}

// Execute a single typed op on `doc` (returns updated doc or 0 with cg_error set).
fn puppy_live_exec_op(doc,op,flags_out) {
    // flags_out[0]=doc_changed, [8]=reset_cam, [16]=want_save, [24]=want_undo,
    // [32]=want_redo, [40]=view_preset, [48]=last_created_id, [56]=camera_obj
    let kind=j_string(op,"op");
    if !m_len(kind) {cg_fail("Operation missing 'op' field");return 0;}
    if m_eq(kind,"save") {store64(flags_out+16,1);return doc;}
    if m_eq(kind,"undo") {store64(flags_out+24,1);return doc;}
    if m_eq(kind,"redo") {store64(flags_out+32,1);return doc;}
    if m_eq(kind,"view") {
        let p=j_string(op,"preset");if !m_len(p) {p="fit";}
        store64(flags_out+40,p);return doc;
    }
    if m_eq(kind,"set_camera") {store64(flags_out+56,op);return doc;}
    if m_eq(kind,"create_part") || m_eq(kind,"create_assembly") {
        let ik="part";if m_eq(kind,"create_assembly") {ik="assembly";}
        let next=cad_project_add_item_in(doc,ik,j_string(op,"folder"));
        if !next {return 0;}
        if m_eq(kind,"create_part") {puppy_strip_default_sketch(cad_project_item(next));}
        let created=cad_project_item(next);
        if created {
            let nm=j_string(op,"name");
            if m_len(nm) {cg_j_text(created,"name",nm);}
            let mat=j_string(op,"material");let col=j_string(op,"color");
            if m_len(mat) {puppy_props_store_material(created,mat,col);}
            if m_len(col) {
                let norm=puppy_props_normalize_hex(col);
                if !norm {cg_fail("Invalid hex color");return 0;}
                cg_j_text(created,"color",norm);
            }
            if !puppy_mass_apply(created,op) {return 0;}
            store64(flags_out+48,j_string(created,"id"));
        }
        store64(flags_out,1);store64(flags_out+8,1);
        return next;
    }
    if m_eq(kind,"delete_item") {
        let target=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"target"));
        if !target {cg_fail("Item not found");return 0;}
        if puppy_live_count_cad_items(j_get(doc,"items"))<=1 {cg_fail("Cannot delete the only CAD item");return 0;}
        let tid=j_string(target,"id");
        if m_eq(j_string(target,"type"),"part") && puppy_live_part_in_use(j_get(doc,"items"),tid) {
            cg_fail("Part is referenced by an assembly");return 0;
        }
        if !puppy_live_unlink_item(j_get(doc,"items"),tid) {cg_fail("Cannot remove item");return 0;}
        let first=puppy_live_first_cad_item(j_get(doc,"items"));
        if first {cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(first,"id")));}
        store64(flags_out,1);store64(flags_out+8,1);
        return doc;
    }
    if m_eq(kind,"open_item") {
        let target=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"target"));
        if !target {cg_fail("Item not found");return 0;}
        let sel=pc_item_path_json(j_get(doc,"items"),j_string(target,"id"));
        if !sel {cg_fail("Cannot resolve item path");return 0;}
        cg_j_set(doc,"selectedPath",sel);
        puppy_netlist_open=0;puppy_sch_open=0;puppy_pcb_open=0;puppy_pcb3d_cam_leave();puppy_bom_open=0;puppy_mrc_open=0;puppy_toolbar_dirty=1;
        store64(flags_out,1);store64(flags_out+8,1);
        return doc;
    }
    if m_eq(kind,"add_sketch") || m_eq(kind,"add_rectangle") || m_eq(kind,"add_line") || m_eq(kind,"add_circle")
        || m_eq(kind,"add_point") || m_eq(kind,"add_polygon") || m_eq(kind,"add_arc") || m_eq(kind,"add_spline")
        || m_eq(kind,"add_ellipse") || m_eq(kind,"add_slot") || m_eq(kind,"add_regular_polygon")
        || m_eq(kind,"toggle_construction") {
        return puppy_live_exec_sketch_op(doc,op,flags_out);
    }
    if m_eq(kind,"extrude") || m_eq(kind,"revolve") || m_eq(kind,"loft") || m_eq(kind,"solid_tool")
        || m_eq(kind,"fillet") || m_eq(kind,"chamfer") || m_eq(kind,"edge_finish")
        || m_eq(kind,"set_dimension") || m_eq(kind,"suppress_feature")
        || m_eq(kind,"delete_feature") || m_eq(kind,"rollback") || m_eq(kind,"set_plane_visibility") {
        return puppy_live_exec_feature_op(doc,op,flags_out);
    }
    if m_eq(kind,"insert_occurrence") || m_eq(kind,"move_occurrence") || m_eq(kind,"remove_occurrence")
        || m_eq(kind,"replace_occurrence_part") || m_eq(kind,"set_collision")
        || m_eq(kind,"add_mate") || m_eq(kind,"ground_occurrence") || m_eq(kind,"remove_mate")
        || m_eq(kind,"drive_mate") || m_eq(kind,"solve_assembly")
        || m_eq(kind,"set_mate_limits") || m_eq(kind,"create_animation")
        || m_eq(kind,"delete_animation") || m_eq(kind,"set_keyframe") || m_eq(kind,"open_motion") {
        return puppy_live_exec_assembly_op(doc,op,flags_out);
    }
    if m_eq(kind,"add_net_class") || m_eq(kind,"remove_net_class")
        || m_eq(kind,"add_component") || m_eq(kind,"remove_component")
        || m_eq(kind,"add_net") || m_eq(kind,"remove_net")
        || m_eq(kind,"connect_pin") || m_eq(kind,"disconnect_pin")
        || m_eq(kind,"set_pin_no_connect") || m_eq(kind,"open_netlist")
        || m_eq(kind,"generate_schematic") || m_eq(kind,"place_symbol")
        || m_eq(kind,"wire_pins") || m_eq(kind,"open_schematic") {
        return puppy_live_exec_netlist_op(doc,op,flags_out);
    }
    if m_eq(kind,"generate_pcb") || m_eq(kind,"set_board_outline")
        || m_eq(kind,"place_footprint") || m_eq(kind,"add_track")
        || m_eq(kind,"remove_track") || m_eq(kind,"add_via")
        || m_eq(kind,"add_mounting_hole") || m_eq(kind,"add_copper_zone")
        || m_eq(kind,"add_pcb_text") || m_eq(kind,"update_pcb_text") || m_eq(kind,"remove_pcb_text")
        || m_eq(kind,"place_ref_label") || m_eq(kind,"solve_silkscreen")
        || m_eq(kind,"auto_place_pcb") || m_eq(kind,"auto_route_pcb") || m_eq(kind,"start_autoroute_race") || m_eq(kind,"step_autoroute_race")
        || m_eq(kind,"apply_autoroute_race") || m_eq(kind,"cancel_autoroute_race")
        || m_eq(kind,"sync_pcb_to_3d") || m_eq(kind,"open_pcb") || m_eq(kind,"focus_pcb_item") {
        return puppy_live_exec_pcb_op(doc,op,flags_out);
    }
    if m_eq(kind,"set_bom_meta") || m_eq(kind,"set_mass") || m_eq(kind,"add_bom_item")
        || m_eq(kind,"remove_bom_item") || m_eq(kind,"open_bom") {
        return puppy_live_exec_bom_op(doc,op,flags_out);
    }
    if m_eq(kind,"set_mech_rules") || m_eq(kind,"add_mount_interface")
        || m_eq(kind,"remove_mount_interface") || m_eq(kind,"add_mech_connection")
        || m_eq(kind,"remove_mech_connection") || m_eq(kind,"add_joint_type")
        || m_eq(kind,"remove_joint_type") || m_eq(kind,"auto_route_cables")
        || m_eq(kind,"open_mrc") {
        return puppy_live_exec_mrc_op(doc,op,flags_out);
    }
    if m_eq(kind,"set_mesh_budget") || m_eq(kind,"import_step")
        || m_eq(kind,"add_pipe_sweep") || m_eq(kind,"add_hardware") {
        return puppy_live_exec_cad_lib_op(doc,op,flags_out);
    }
    if m_eq(kind,"add_coupling") || m_eq(kind,"remove_coupling") {
        return puppy_couplings_exec_op(doc,op,flags_out);
    }
    if m_eq(kind,"create_checkpoint") || m_eq(kind,"restore_history") || m_eq(kind,"open_history") {
        return puppy_live_exec_history_op(doc,op,flags_out);
    }
    if m_eq(kind,"import_footprint") {return puppy_pcb_exec_import_footprint(doc,op,flags_out);}
    if m_eq(kind,"add_land_pattern") {return puppy_pcb_exec_add_land_pattern(doc,op,flags_out);}
    if m_eq(kind,"set_board_stackup") {return puppy_pcb_exec_set_stackup(doc,op,flags_out);}
    if m_eq(kind,"add_keepout") {return puppy_pcb_exec_add_keepout(doc,op,flags_out);}
    if m_eq(kind,"add_registration_check") {return puppy_pcb_exec_add_reg_check(doc,op,flags_out);}
    if m_eq(kind,"set_footprint_model") {return puppy_pcb_exec_set_footprint_model(doc,op,flags_out);}
    if m_eq(kind,"export_pcb_fab") {return puppy_pcb_exec_export_fab(doc,op,flags_out);}
    if m_eq(kind,"export_section") {return puppy_section_exec_op(doc,op,flags_out);}
    if m_eq(kind,"set_section") {
        // The section is viewport state. Redraw it without editing history.
        let act=j_get(op,"active");
        if act && !j_value(act) {
            puppy_sec3d_clear();
            puppy_live_dirty=1;
            return doc;
        }
        let slot_node=j_get(op,"slot");
        if slot_node {
            let sidx=j_integer(op,"slot");
            if sidx>=0 && sidx<PUPPY_SEC3D_MAX {puppy_sec3d_select_slot(sidx);}
        }
        if j_value(j_get(op,"remove")) {
            puppy_sec3d_remove_slot(puppy_sec3d_sel);
            puppy_live_dirty=1;
            return doc;
        }
        let orig=j_get(op,"originMm");let norm=j_get(op,"normal");
        let px=0;let py=0;let pz=0;
        let nx=0;let ny=0;let nz=1000000;
        if orig && j_kind(orig)==3 && cg_j_count(orig)>=3 {
            let c0=pc_first(orig);let c1=load64(c0+24);let c2=load64(c1+24);
            px=cg_number(c0);py=cg_number(c1);pz=cg_number(c2);
        }
        if norm && j_kind(norm)==3 && cg_j_count(norm)>=3 {
            let n0=pc_first(norm);let n1=load64(n0+24);let n2=load64(n1+24);
            nx=cg_number(n0);ny=cg_number(n1);nz=cg_number(n2);
        }
        let off=0;let has_off=j_get(op,"offsetMm")!=0;
        if has_off {off=cg_number(j_get(op,"offsetMm"));}
        if j_value(j_get(op,"add")) {
            puppy_sec3d_add_plane(px,py,pz,nx,ny,nz,off,!has_off);
        }else if orig || norm {
            puppy_sec3d_begin_plane(px,py,pz,nx,ny,nz,off,!has_off);
        }else if !puppy_sec3d_active {
            puppy_sec3d_begin_plane(0,0,0,0,0,1000000,off,!has_off);
        }else if has_off {
            puppy_sec3d_set_offset(off);
        }
        if j_value(j_get(op,"flip")) {puppy_sec3d_flip();}
        puppy_live_dirty=1;
        return doc;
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
            if m_len(mat) {puppy_props_store_material(target,mat,col);}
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
        if !target {
            let elec=puppy_netlist_electrical(doc);
            if elec {
                if m_eq(want,"electrical") || m_eq(want,"Electrical") || (m_len(j_string(elec,"name")) && m_eq(want,j_string(elec,"name"))) {
                    puppy_electrical_rename_apply(doc,elec,nm);
                    store64(flags_out,1);return doc;
                }
                let bs=j_get(elec,"boards");
                if bs && j_kind(bs)==3 {
                    let b=pc_first(bs);
                    while b {
                        if m_eq(j_string(b,"id"),want) || m_eq(j_string(b,"name"),want) {
                            puppy_board_rename_apply(doc,b,nm);
                            store64(flags_out,1);return doc;
                        }
                        b=load64(b+24);
                    }
                }
                let pcb=j_get(elec,"pcb");
                if pcb && j_kind(pcb)==4 && (m_eq(j_string(pcb,"id"),want) || m_eq(j_string(pcb,"name"),want)) {
                    puppy_board_rename_apply(doc,pcb,nm);
                    store64(flags_out,1);return doc;
                }
                let found=puppy_sch_find_sheet(elec,want);
                if !found {found=puppy_netlist_find_net(elec,want);}
                if !found {found=puppy_netlist_find_class(elec,want);}
                if found {
                    cg_j_text(found,"name",nm);
                    store64(flags_out,1);return doc;
                }
            }
            cg_fail("Target not found");return 0;
        }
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
    puppy_ehist_pending_author=1;
    if puppy_ehist_pending_label {puppy_drop(puppy_ehist_pending_label);puppy_ehist_pending_label=0;}
    if status_label && m_len(status_label) {puppy_ehist_pending_label=puppy_snapshot(status_label);}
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
    let project=puppy_project_ro();
    if m_eq(cmd,"status") {return puppy_live_cmd_status(project);}
    if m_eq(cmd,"inspect") {return puppy_live_cmd_inspect(project,req);}
    if m_eq(cmd,"query") {return puppy_live_cmd_query(project,req);}
    if m_eq(cmd,"analyze") {return puppy_sim_run(project,req);}
    if m_eq(cmd,"check_requirements") {return puppy_req_report(project,req);}
    if m_eq(cmd,"measure") {return puppy_live_measure_doc(project,req);}
    if sl_active && !m_eq(cmd,"screenshot") {return puppy_live_err("Exit the slicer before editing the design");}
    // Vehicle recordings have an isolated playback scene. Keep editing and
    // operations that rebuild the live assembly disabled in View mode.
    if puppy_product_view && m_eq(cmd,"record") {
        let name=j_string(req,"animation");
        if m_len(j_string(req,"hud")) || (m_len(name) && veh_is_clip(puppy_motion_find_clip(j_get(cad_project_item(project),"data"),name))) {
            cg_begin();return puppy_capture_record_frames(project,req);
        }
    }
    if puppy_product_view && !m_eq(cmd,"camera") && !m_eq(cmd,"view") && !m_eq(cmd,"screenshot") {
        return puppy_live_err("Exit View mode before editing the design");
    }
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
        puppy_pcb3d_cam_sync(project);
        let preset=j_string(req,"preset");if !m_len(preset) {preset="fit";}
        if !puppy_live_apply_view_preset(preset) {return puppy_live_err("Unknown view preset");}
        puppy_live_dirty=1;
        let out=puppy_live_ok();cg_j_text(out,"preset",preset);return out;
    }
    if m_eq(cmd,"camera") {
        cg_begin();
        puppy_pcb3d_cam_sync(project);
        if !puppy_live_apply_camera(req) {return puppy_live_err(cg_error);}
        puppy_live_dirty=1;
        let out=puppy_live_ok();
        cg_j_int(out,"zoom",puppy_zoom_val());
        j_add(out,"orthographic",j_new(5,puppy_is_ortho()!=0));
        return out;
    }
    if m_eq(cmd,"screenshot") {
        let path=j_string(req,"out");
        if !m_len(path) {return puppy_live_err("Missing 'out' PNG path");}
        cg_begin();
        if j_get(req,"hud") && m_len(j_string(req,"hud")) {
            return puppy_hud_render_still(project,req,path);
        }
        let clip=0;
        if m_len(j_string(req,"animation")) {
            clip=puppy_motion_find_clip(j_get(cad_project_item(project),"data"),j_string(req,"animation"));
            if !clip {return puppy_live_err("Animation clip not found");}
        }
        puppy_pcb3d_cam_sync(project);
        if !puppy_live_apply_camera(req) {return puppy_live_err(cg_error);}
        puppy_capture_apply_json(req);
        let saved=0;let ready=1;let failure="Failed to capture PNG";
        if veh_is_clip(clip) {
            saved=veh_capture_hold();puppy_capture_clean=1;
            ready=veh_capture_frame(project,clip,j_integer(req,"at_ms"),saved);
            if !ready && veh_preview_error {failure=m_slice(veh_preview_error+24,m_len(veh_preview_error+24));}
        }
        let shot_ok=ready && puppy_draw_frame(0) && puppy_live_capture_png(path);
        if saved && !veh_capture_restore(project,saved) {shot_ok=0;}
        puppy_capture_reset_opts();
        if !shot_ok {return puppy_live_err(failure);}
        let out=puppy_live_ok();
        cg_j_text(out,"path",path);
        cg_j_int(out,"width",puppy_last_shot_w);
        cg_j_int(out,"height",puppy_last_shot_h);
        return out;
    }
    if m_eq(cmd,"record") {
        cg_begin();
        return puppy_capture_record_frames(project,req);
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
        let out=puppy_live_ok();cg_j_text(out,"status","Document updated");
        if j_get(req,"requirements") {j_add(out,"requirements",puppy_req_report(puppy_project_ro(),req));}
        return out;
    }
    if m_eq(cmd,"apply") {
        let ops=j_get(req,"ops");
        if !ops || j_kind(ops)!=3 {return puppy_live_err("Missing 'ops' array");}
        let staged=j_parse(j_encode(project));
        let flags=m_take(64);gui__zero(flags,64);
        let first_kind="";
        let op=pc_first(ops);let idx=0;
        while op {
            let prev_mut=load64(flags);
            cg_begin();
            let next=puppy_live_exec_op(staged,op,flags);
            if !next {
                let err=puppy_live_err(cg_error);
                cg_j_int(err,"failedOpIndex",idx);
                return err;
            }
            if !m_len(first_kind) && load64(flags) && !prev_mut {first_kind=j_string(op,"op");}
            staged=next;
            op=load64(op+24);idx=idx+1;
        }
        if load64(flags) {
            let want_fit=j_value(j_get(req,"fit"))!=0;
            let lbl="Updated by live agent";
            if m_eq(first_kind,"apply_autoroute_race") {lbl="Apply Place+Route";}
            else if m_eq(first_kind,"auto_route_pcb") {lbl="Auto-route PCB";}
            else if m_eq(first_kind,"auto_route_cables") {lbl="Auto-route cables";}
            else if m_eq(first_kind,"auto_place_pcb") {lbl="Auto-place PCB";}
            else if m_eq(first_kind,"place_footprint") {lbl="Moved footprint";}
            else if m_eq(first_kind,"solve_silkscreen") {lbl="Solved silkscreen";}
            else if m_eq(first_kind,"add_pcb_text") {lbl="Added PCB text";}
            else if m_eq(first_kind,"add_copper_zone") {lbl="Added copper zone";}
            else if m_len(first_kind) {lbl=first_kind;}
            if !puppy_live_commit_doc(staged,load64(flags+8)!=0 || want_fit,lbl) {
                return puppy_live_err(cg_error);
            }
            puppy_live_dirty=1;
        }
        if load64(flags+24) {puppy_command(29,192);puppy_live_dirty=1;}
        if load64(flags+32) {puppy_command(28,192);puppy_live_dirty=1;}
        if load64(flags+40) {puppy_live_apply_view_preset(load64(flags+40));puppy_live_dirty=1;}
        if load64(flags+56) {
            cg_begin();
            if !puppy_live_apply_camera(load64(flags+56)) {return puppy_live_err(cg_error);}
            puppy_live_dirty=1;
        }
        if puppy_motion_sync_pending {
            puppy_motion_sync_pending=0;
            let cur=cad_project_open(puppy_history+24);
            if puppy_motion_open {
                let cl=puppy_motion_active_clip(cur);
                if cl && puppy_motion_col_on {puppy_motion_sweep_clip(cur,cl,9,puppy_motion_limits_on);}
                if cl {puppy_motion_apply_preview(cur);}
            }else {puppy_motion_restore_preview(cur);}
            puppy_toolbar_dirty=1;puppy_live_dirty=1;
        }
        if puppy_netlist_sync_pending {
            puppy_netlist_sync_pending=0;
            puppy_toolbar_dirty=1;puppy_live_dirty=1;
        }
        if puppy_sch_sync_pending {
            puppy_sch_sync_pending=0;
            puppy_toolbar_dirty=1;puppy_live_dirty=1;
        }
        if puppy_pcb_sync_pending {
            puppy_pcb_sync_pending=0;
            puppy_toolbar_dirty=1;puppy_live_dirty=1;
        }
        if load64(flags+16) || j_value(j_get(req,"save")) {puppy_save(cad_project_open(puppy_history+24));}
        let out=puppy_live_ok();
        cg_j_int(out,"applied",idx);
        if load64(flags+48) {cg_j_text(out,"lastCreatedId",load64(flags+48));}
        if j_get(req,"requirements") {j_add(out,"requirements",puppy_req_report(puppy_project_ro(),req));}
        return out;
    }
    return puppy_live_err(m_cat("Unknown live command: ",cmd));
}

fn puppy_live_poll() {
    if puppy_web_mode || puppy_live_fd<0 {return 0;}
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
    let timeout=120;
    if puppy_mrc_str_has(req_json,"\"requirements\"") || puppy_mrc_str_has(req_json,"\"include_mrc\"")
        || puppy_mrc_str_has(req_json,"\"animation\"") {timeout=300;}
    puppy_sock_set_timeout(fd,timeout);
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
