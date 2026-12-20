// Native CAD Library & Scale/Sweep/STEP Ops:
// - set_mesh_budget ("default" | "large" | "xl")
// - import_step (native STEP -> v4 part or assembly)
// - add_pipe_sweep (3D multi-bend cable / pipe sweep feature)
// - add_hardware (parametric screws, shoulder screws, nuts, spacers, bearings, hubs with BOM metadata)
import "step-import.flex";

fn puppy_lib_next_part_id(items) {
    let idx=1;
    while idx<100000 {
        let cid=m_cat("native-part-",m_int(idx));
        if !pc_find(items,cid) {return cid;}
        idx=idx+1;
    }
    return "native-part-99999";
}

fn puppy_lib_create_part(doc,name,color,material,mfg,mpn,cat,desc) {
    let items=j_get(doc,"items");
    let pid=puppy_lib_next_part_id(items);
    let part=j_object();
    cg_j_text(part,"id",pid);
    cg_j_text(part,"type","part");
    cg_j_text(part,"name",name);
    if m_len(color) {cg_j_text(part,"color",color);}
    if m_len(material) {cg_j_text(part,"material",material);}
    cg_j_text(part,"procurement","purchased");
    if m_len(mfg) {cg_j_text(part,"manufacturer",mfg);}
    if m_len(mpn) {cg_j_text(part,"part_number",mpn);}
    if m_len(cat) {cg_j_text(part,"category",cat);}
    if m_len(desc) {cg_j_text(part,"description",desc);}

    let data=j_object();
    j_add(data,"features",j_array());
    let cad=j_object();
    let nodes=j_array();
    let plane=j_object();
    cg_j_text(plane,"id","plane-top");
    cg_j_text(plane,"type","referencePlane");
    cg_j_text(plane,"name","Top");
    cg_j_text(plane,"plane","XY");
    j_add(nodes,0,plane);
    j_add(cad,"nodes",nodes);
    let roots=j_array();
    j_add(roots,0,j_text("plane-top"));
    j_add(cad,"rootNodeIds",roots);
    j_add(data,"cad",cad);

    let tree=j_object();
    j_add(tree,"orderedNodeIds",j_array());
    j_add(tree,"dirtySketchIds",j_array());
    j_add(tree,"sketchVisibility",j_object());
    j_add(data,"tree",tree);
    j_add(part,"data",data);
    j_add(items,0,part);
    return part;
}

fn puppy_lib_xy(x_nm,y_nm) {
    let o=j_object();
    j_add(o,"x",cg_json_number(x_nm));
    j_add(o,"y",cg_json_number(y_nm));
    return o;
}

fn puppy_lib_xyz(x_nm,y_nm,z_nm) {
    let o=j_object();
    j_add(o,"x",cg_json_number(x_nm));
    j_add(o,"y",cg_json_number(y_nm));
    j_add(o,"z",cg_json_number(z_nm));
    return o;
}

fn puppy_lib_add_circle_prim(nodes,sk_id,prim_id,cx_nm,cy_nm,r_nm,segs) {
    let wrap=j_object();
    cg_j_text(wrap,"type","sketchPrimitive");
    cg_j_text(wrap,"sketchId",sk_id);
    cg_j_text(wrap,"id",prim_id);
    let pr=j_object();
    cg_j_text(pr,"type","circle");
    cg_j_text(pr,"id",prim_id);
    cg_j_int(pr,"segments",segs);
    j_add(pr,"center",puppy_lib_xy(cx_nm,cy_nm));
    j_add(pr,"radius",cg_json_number(r_nm));
    j_add(wrap,"primitive",pr);
    j_add(nodes,0,wrap);
    return wrap;
}

fn puppy_lib_add_hex_lines(nodes,sk_id,prefix,af_nm) {
    // circumradius R = (AF / 2) / cos(30 deg) = AF / sqrt(3)
    let r_nm=f64_to_i64_round(f64_div(f64_from_i64(af_nm),f64_sqrt(f64_from_i64(3))));
    let i=0;
    while i<6 {
        let a0=i*60000;let a1=((i+1)%6)*60000;
        let x0=r_nm*cg_cos(a0)/1000000;let y0=r_nm*cg_sin(a0)/1000000;
        let x1=r_nm*cg_cos(a1)/1000000;let y1=r_nm*cg_sin(a1)/1000000;
        let ln=j_object();
        cg_j_text(ln,"id",m_cat(prefix,m_int(i)));
        cg_j_text(ln,"type","sketchLine");
        cg_j_text(ln,"sketchId",sk_id);
        j_add(ln,"p0",puppy_lib_xy(x0,y0));
        j_add(ln,"p1",puppy_lib_xy(x1,y1));
        j_add(nodes,0,ln);
        i=i+1;
    }
    return 1;
}

fn puppy_lib_add_sketch(part,sk_id,sk_name) {
    let data=j_get(part,"data");
    let cad=j_get(data,"cad");
    let tree=j_get(data,"tree");
    let sk=j_object();
    cg_j_text(sk,"id",sk_id);
    cg_j_text(sk,"type","sketch");
    cg_j_text(sk,"name",sk_name);
    cg_j_text(sk,"targetId","plane-top");
    j_add(sk,"relations",j_array());
    j_add(sk,"dimensions",j_array());
    j_add(sk,"variables",j_array());
    j_add(j_get(cad,"nodes"),0,sk);
    j_add(j_get(cad,"rootNodeIds"),0,j_text(sk_id));
    j_add(j_get(tree,"orderedNodeIds"),0,j_text(sk_id));
    cg_j_int(j_get(tree,"sketchVisibility"),sk_id,0);
    return sk;
}

fn puppy_lib_add_extrude(part,ext_id,ext_name,sk_id,depth_nm,op_str,flip_flag) {
    let data=j_get(part,"data");
    let cad=j_get(data,"cad");
    let tree=j_get(data,"tree");
    let ex=j_object();
    cg_j_text(ex,"id",ext_id);
    cg_j_text(ex,"type","extrude");
    cg_j_text(ex,"name",ext_name);
    cg_j_text(ex,"sketchId",sk_id);
    cg_j_text(ex,"profileId",m_cat(sk_id,"-profile-1"));
    cg_j_text(ex,"operation",op_str);
    j_add(ex,"depth",cg_json_number(depth_nm));
    if flip_flag {j_add(ex,"flip",j_new(5,1));}
    j_add(j_get(cad,"nodes"),0,ex);
    j_add(j_get(cad,"rootNodeIds"),0,j_text(ext_id));
    j_add(j_get(tree,"orderedNodeIds"),0,j_text(ext_id));
    return ex;
}

fn puppy_lib_num_opt(op,key,fallback_nm) {
    let v=j_get(op,key);
    if !v {return fallback_nm;}
    let n=cg_number(v);
    if cg_error {cg_error=0;return fallback_nm;}
    return n;
}

fn puppy_lib_maybe_insert(doc,op,part_id,flags_out) {
    let want_asm=j_string(op,"assembly");
    let asm=0;
    if m_len(want_asm) {
        asm=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),want_asm);
    }else if j_value(j_get(op,"insert")) {
        let cur=cad_project_item(doc);
        if cur && m_eq(j_string(cur,"type"),"assembly") {asm=cur;}
    }
    if !asm || !m_eq(j_string(asm,"type"),"assembly") {return doc;}
    let prev_path=j_encode(j_get(doc,"selectedPath"));
    cg_j_set(doc,"selectedPath",pc_item_path_json(j_get(doc,"items"),j_string(asm,"id")));
    let next=cad_project_insert_instance(doc,part_id);
    if !next {return 0;}
    let next_asm=cad_project_item(next);
    let inst=pc_first(j_get(j_get(next_asm,"data"),"instances"));
    while inst && load64(inst+24) {inst=load64(inst+24);}
    if inst {
        let iname=j_string(op,"instanceName");
        if m_len(iname) {cg_j_text(inst,"name",iname);}
        let tr=j_get(inst,"transform");
        if j_get(op,"translation") {
            let tv=puppy_live_vec3(j_get(op,"translation"));
            if !tv {return 0;}
            cg_j_set(tr,"translation",puppy_lib_xyz(load64(tv),load64(tv+8),load64(tv+16)));
        }
        if j_get(op,"rotation") {
            let rv=puppy_live_vec3(j_get(op,"rotation"));
            if !rv {return 0;}
            cg_j_set(tr,"rotation",puppy_lib_xyz(load64(rv),load64(rv+8),load64(rv+16)));
        }
        if flags_out {store64(flags_out+48,j_string(inst,"id"));}
    }
    if m_len(want_asm) && m_len(prev_path) {
        let p=j_parse(prev_path);
        if p {cg_j_set(next,"selectedPath",p);}
    }
    return next;
}

// --- 1. set_mesh_budget ---
fn puppy_lib_exec_mesh_budget(doc,op,flags_out) {
    let asm=cad_project_item(doc);
    if m_len(j_string(op,"assembly")) {
        asm=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"assembly"));
    }
    if !asm || !m_eq(j_string(asm,"type"),"assembly") {cg_fail("Assembly not found for set_mesh_budget");return 0;}
    let budget=j_string(op,"budget");if !m_len(budget) {budget=j_string(op,"meshBudget");}
    if !m_eq(budget,"default") && !m_eq(budget,"large") && !m_eq(budget,"xl") {
        cg_fail("meshBudget must be 'default', 'large', or 'xl'");return 0;
    }
    cg_j_text(j_get(asm,"data"),"meshBudget",budget);
    store64(flags_out,1);
    return doc;
}

// --- 2. import_step ---
fn puppy_lib_exec_import_step(doc,op,flags_out) {
    let path=j_string(op,"path");
    if !m_len(path) {cg_fail("import_step requires 'path'");return 0;}
    let bytes=puppy_read_limit(path,67108864);
    if !bytes {cg_fail("Cannot read STEP file (limit 64 MiB)");return 0;}
    let digest=puppy_step_sha(bytes);
    if !digest {return 0;}
    let parsed=cad_step_read(bytes);
    if !parsed {return 0;}
    let fname=puppy_step_basename(path);
    if j_value(j_get(op,"wholeAssembly")) {
        let base=doc;if !cad_project_is_studio(doc) {base=0;}
        let cand=cad_step_adopt(base,parsed,fname,digest);
        if !cand {return 0;}
        store64(flags_out,1);
        return cand;
    }
    let catalog=cad_step_bodies(parsed);
    if !catalog || cg_j_count(catalog)<=0 {cg_fail("STEP file has no supported faceted solids");return 0;}
    let idx=j_integer(op,"bodyIndex");
    if idx<0 || idx>=cg_j_count(catalog) {idx=0;}
    let entry=sr_arg(catalog,idx);
    let shape=cad_step_shape(parsed,j_integer(entry,"id"),fname,digest);
    if !shape {return 0;}
    let pname=j_string(op,"name");
    if !m_len(pname) {pname=j_string(entry,"name");}
    if !m_len(pname) {pname=fname;}
    let part=puppy_lib_create_part(doc,pname,j_string(op,"color"),j_string(op,"material"),
        j_string(op,"manufacturer"),j_string(op,"part_number"),j_string(op,"category"),j_string(op,"description"));
    cg_j_text(shape,"id","step-body-1");
    cg_j_text(shape,"name",pname);
    cg_j_text(shape,"operation","newBody");
    let data=j_get(part,"data");
    let cad=j_get(data,"cad");
    let tree=j_get(data,"tree");
    j_add(j_get(cad,"nodes"),0,shape);
    j_add(j_get(cad,"rootNodeIds"),0,j_text("step-body-1"));
    j_add(j_get(tree,"orderedNodeIds"),0,j_text("step-body-1"));
    let pid=j_string(part,"id");
    store64(flags_out+48,pid);
    let next=puppy_lib_maybe_insert(doc,op,pid,flags_out);
    if !next {return 0;}
    store64(flags_out,1);
    return next;
}

// --- 3. add_pipe_sweep ---
fn puppy_lib_exec_pipe_sweep(doc,op,flags_out) {
    let part=cad_project_item(doc);
    if m_len(j_string(op,"part")) {
        part=puppy_live_find_item_by_id_or_name(j_get(doc,"items"),j_string(op,"part"));
    }
    if !part || !m_eq(j_string(part,"type"),"part") {cg_fail("Target part not found for add_pipe_sweep");return 0;}
    let jpts=j_get(op,"points");
    if !jpts || j_kind(jpts)!=3 || cg_j_count(jpts)<2 {cg_fail("add_pipe_sweep needs 'points' array with >= 2 waypoints");return 0;}
    let dia=puppy_lib_num_opt(op,"diameterMm",0);
    if dia<=0 {dia=puppy_lib_num_opt(op,"outerDiameterMm",0);}
    if dia<=0 {cg_fail("add_pipe_sweep needs positive 'diameterMm'");return 0;}
    let in_dia=puppy_lib_num_opt(op,"innerDiameterMm",0);
    let wall=puppy_lib_num_opt(op,"wallMm",0);
    if in_dia>0 && in_dia>=dia {cg_fail("add_pipe_sweep innerDiameterMm must be smaller than diameterMm");return 0;}
    if wall>0 && wall*2>=dia {cg_fail("add_pipe_sweep wallMm must be smaller than radius");return 0;}
    let segs=j_integer(op,"segments");if segs<=0 {segs=32;}
    let bend_r=puppy_lib_num_opt(op,"bendRadiusMm",0);
    let op_str=j_string(op,"operation");if !m_len(op_str) {op_str="newBody";}

    let data=j_get(part,"data");
    let cad=j_get(data,"cad");
    let tree=j_get(data,"tree");
    let nodes=j_get(cad,"nodes");
    let nid=m_cat("pipe-",m_int(cg_j_count(nodes)+1));
    let nm=j_string(op,"name");if !m_len(nm) {nm="Pipe Sweep";}

    let node=j_object();
    cg_j_text(node,"id",nid);
    cg_j_text(node,"type","pipeSweep");
    cg_j_text(node,"name",nm);
    cg_j_text(node,"operation",op_str);
    j_add(node,"diameterMm",cg_json_number(dia));
    if in_dia>0 {j_add(node,"innerDiameterMm",cg_json_number(in_dia));}
    else if wall>0 {j_add(node,"wallMm",cg_json_number(wall));}
    cg_j_int(node,"segments",segs);
    if bend_r>0 {j_add(node,"bendRadiusMm",cg_json_number(bend_r));}
    let pts_out=j_array();
    let row=pc_first(jpts);
    while row {
        let v=puppy_live_vec3(row);if !v {return 0;}
        let arr=j_array();
        j_add(arr,0,cg_json_number(load64(v)));
        j_add(arr,0,cg_json_number(load64(v+8)));
        j_add(arr,0,cg_json_number(load64(v+16)));
        j_add(pts_out,0,arr);
        row=load64(row+24);
    }
    j_add(node,"points",pts_out);
    j_add(nodes,0,node);
    j_add(j_get(cad,"rootNodeIds"),0,j_text(nid));
    j_add(j_get(tree,"orderedNodeIds"),0,j_text(nid));
    store64(flags_out,1);
    store64(flags_out+48,nid);
    return doc;
}

// --- 4. add_hardware ---
fn puppy_lib_thread_dims(thread,out_dims) {
    // out_dims: [shank_d, head_d, head_h, nut_af, nut_h] in nm
    let sd=3000000;let hd=5500000;let hh=3000000;let af=5500000;let nh=2400000;
    if m_eq(thread,"M2") {sd=2000000;hd=3800000;hh=2000000;af=4000000;nh=1600000;}
    else if m_eq(thread,"M2.5") {sd=2500000;hd=4500000;hh=2500000;af=5000000;nh=2000000;}
    else if m_eq(thread,"M3") {sd=3000000;hd=5500000;hh=3000000;af=5500000;nh=2400000;}
    else if m_eq(thread,"M4") {sd=4000000;hd=7000000;hh=4000000;af=7000000;nh=3200000;}
    else if m_eq(thread,"M5") {sd=5000000;hd=8500000;hh=5000000;af=8000000;nh=4000000;}
    else if m_eq(thread,"M6") {sd=6000000;hd=10000000;hh=6000000;af=10000000;nh=5000000;}
    else if m_eq(thread,"M8") {sd=8000000;hd=13000000;hh=8000000;af=13000000;nh=6500000;}
    store64(out_dims,sd);store64(out_dims+8,hd);store64(out_dims+16,hh);
    store64(out_dims+24,af);store64(out_dims+32,nh);
    return out_dims;
}

fn puppy_lib_exec_add_hardware(doc,op,flags_out) {
    let kind=j_string(op,"kind");
    if !m_len(kind) {cg_fail("add_hardware requires 'kind' (screw|shoulder_screw|nut|spacer|standoff|bearing|hub)");return 0;}
    let thread=j_string(op,"thread");if !m_len(thread) {thread="M3";}
    let dims=m_take(40);puppy_lib_thread_dims(thread,dims);
    let segs=j_integer(op,"segments");if segs<=0 {segs=32;}

    let pname=j_string(op,"name");
    let color=j_string(op,"color");
    let cat=j_string(op,"category");if !m_len(cat) {cat="Fastener";}
    let mfg=j_string(op,"manufacturer");
    let mpn=j_string(op,"part_number");
    let desc=j_string(op,"description");
    let part=0;

    if m_eq(kind,"screw") {
        let sd=puppy_lib_num_opt(op,"shankDiaMm",load64(dims));
        let hd=puppy_lib_num_opt(op,"headDiaMm",load64(dims+8));
        let hh=puppy_lib_num_opt(op,"headHeightMm",load64(dims+16));
        let slen=puppy_lib_num_opt(op,"lengthMm",10000000);
        if !m_len(pname) {pname=m_cat(thread,m_cat("x",m_cat(m_int(slen/1000000)," Screw")));}
        if !m_len(color) {color="#b8c0c8";}
        if !m_len(desc) {desc=m_cat(thread," socket/pan head screw");}
        part=puppy_lib_create_part(doc,pname,color,"steel",mfg,mpn,cat,desc);
        let nodes=j_get(j_get(j_get(part,"data"),"cad"),"nodes");
        puppy_lib_add_sketch(part,"sk-head","Head");
        if j_value(j_get(op,"hexHead")) {
            puppy_lib_add_hex_lines(nodes,"sk-head","hex-",puppy_lib_num_opt(op,"acrossFlatsMm",load64(dims+24)));
        }else {
            puppy_lib_add_circle_prim(nodes,"sk-head","c-head",0,0,hd/2,segs);
        }
        puppy_lib_add_extrude(part,"ext-head","Head","sk-head",hh,"newBody",0);
        puppy_lib_add_sketch(part,"sk-shank","Shank");
        puppy_lib_add_circle_prim(nodes,"sk-shank","c-shank",0,0,sd/2,segs);
        puppy_lib_add_extrude(part,"ext-shank","Shank","sk-shank",slen,"join",1);
    }else if m_eq(kind,"shoulder_screw") {
        let hd=puppy_lib_num_opt(op,"headDiaMm",13000000);
        let hh=puppy_lib_num_opt(op,"headHeightMm",5500000);
        let shd=puppy_lib_num_opt(op,"shoulderDiaMm",8000000);
        let shl=puppy_lib_num_opt(op,"shoulderLengthMm",55000000);
        let thd=puppy_lib_num_opt(op,"threadDiaMm",6000000);
        let thl=puppy_lib_num_opt(op,"threadLengthMm",11000000);
        if !m_len(pname) {pname="Shoulder Screw";}
        if !m_len(color) {color="#5e6873";}
        if !m_len(desc) {desc="ISO 7379 shoulder screw";}
        part=puppy_lib_create_part(doc,pname,color,"steel",mfg,mpn,cat,desc);
        let nodes=j_get(j_get(j_get(part,"data"),"cad"),"nodes");
        puppy_lib_add_sketch(part,"sk-head","Head");
        puppy_lib_add_circle_prim(nodes,"sk-head","c-head",0,0,hd/2,segs);
        puppy_lib_add_extrude(part,"ext-head","Head","sk-head",hh,"newBody",0);
        puppy_lib_add_sketch(part,"sk-sh","Shoulder");
        puppy_lib_add_circle_prim(nodes,"sk-sh","c-sh",0,0,shd/2,segs);
        puppy_lib_add_extrude(part,"ext-sh","Shoulder","sk-sh",shl,"join",1);
        if thl>0 && thd>0 {
            puppy_lib_add_sketch(part,"sk-th","Thread");
            puppy_lib_add_circle_prim(nodes,"sk-th","c-th",0,0,thd/2,segs);
            puppy_lib_add_extrude(part,"ext-th","Thread","sk-th",shl+thl,"join",1);
        }
    }else if m_eq(kind,"nut") {
        let af=puppy_lib_num_opt(op,"acrossFlatsMm",load64(dims+24));
        let thk=puppy_lib_num_opt(op,"thicknessMm",load64(dims+32));
        let bore=puppy_lib_num_opt(op,"boreDiaMm",load64(dims));
        if !m_len(pname) {pname=m_cat(thread," Hex Nut");}
        if !m_len(color) {color="#c8cdd4";}
        if !m_len(desc) {desc=m_cat(thread," hex nut");}
        part=puppy_lib_create_part(doc,pname,color,"steel",mfg,mpn,cat,desc);
        let nodes=j_get(j_get(j_get(part,"data"),"cad"),"nodes");
        puppy_lib_add_sketch(part,"sk-nut","Nut");
        puppy_lib_add_hex_lines(nodes,"sk-nut","hex-",af);
        if bore>0 {puppy_lib_add_circle_prim(nodes,"sk-nut","c-bore",0,0,bore/2,segs);}
        puppy_lib_add_extrude(part,"ext-nut","Nut","sk-nut",thk,"newBody",0);
    }else if m_eq(kind,"spacer") || m_eq(kind,"standoff") {
        let od=puppy_lib_num_opt(op,"odMm",6000000);
        let id=puppy_lib_num_opt(op,"idMm",3200000);
        let slen=puppy_lib_num_opt(op,"lengthMm",10000000);
        if !m_len(pname) {pname=m_cat("Spacer ",m_cat(m_int(slen/1000000),"mm"));}
        if !m_len(color) {color="#d4b96a";}
        if !m_len(desc) {desc="Threaded/clearance standoff";}
        part=puppy_lib_create_part(doc,pname,color,"brass",mfg,mpn,cat,desc);
        let nodes=j_get(j_get(j_get(part,"data"),"cad"),"nodes");
        puppy_lib_add_sketch(part,"sk-sp","Spacer");
        if j_value(j_get(op,"hex")) {
            puppy_lib_add_hex_lines(nodes,"sk-sp","hex-",od);
        }else {
            puppy_lib_add_circle_prim(nodes,"sk-sp","c-od",0,0,od/2,segs);
        }
        if id>0 {puppy_lib_add_circle_prim(nodes,"sk-sp","c-id",0,0,id/2,segs);}
        puppy_lib_add_extrude(part,"ext-sp","Spacer","sk-sp",slen,"newBody",0);
    }else if m_eq(kind,"bearing") {
        let preset=j_string(op,"preset");
        let id=3000000;let od=7000000;let bw=3000000;
        if m_eq(preset,"688-2RS") {id=8000000;od=16000000;bw=5000000;}
        else if m_eq(preset,"608-2RS") {id=8000000;od=22000000;bw=7000000;}
        id=puppy_lib_num_opt(op,"idMm",id);
        od=puppy_lib_num_opt(op,"odMm",od);
        bw=puppy_lib_num_opt(op,"widthMm",bw);
        if !m_len(pname) {
            if m_len(preset) {pname=m_cat("Bearing ",preset);}else {pname="Ball Bearing";}
        }
        if !m_len(color) {color="#788490";}
        if !m_len(mpn) && m_len(preset) {mpn=preset;}
        if !m_len(desc) {desc="Deep-groove ball bearing";}
        part=puppy_lib_create_part(doc,pname,color,"steel",mfg,mpn,"Bearing",desc);
        let nodes=j_get(j_get(j_get(part,"data"),"cad"),"nodes");
        puppy_lib_add_sketch(part,"sk-brg","Bearing");
        puppy_lib_add_circle_prim(nodes,"sk-brg","c-od",0,0,od/2,segs);
        if id>0 {puppy_lib_add_circle_prim(nodes,"sk-brg","c-id",0,0,id/2,segs);}
        puppy_lib_add_extrude(part,"ext-brg","Bearing","sk-brg",bw,"newBody",0);
    }else if m_eq(kind,"hub") {
        let preset=j_string(op,"preset");
        let fd=25400000;let ft=4000000;let bd=14000000;let bh=6000000;
        let sd=8000000;let bcd=19050000;let bcnt=6;let bhd=3200000;
        if m_eq(preset,"Pololu2693") {
            if !m_len(mfg) {mfg="Pololu";}
            if !m_len(mpn) {mpn="2693";}
            if !m_len(pname) {pname="Pololu 2693 Hub (8mm)";}
        }
        fd=puppy_lib_num_opt(op,"flangeDiaMm",fd);
        ft=puppy_lib_num_opt(op,"flangeThickMm",ft);
        bd=puppy_lib_num_opt(op,"bossDiaMm",bd);
        bh=puppy_lib_num_opt(op,"bossHeightMm",bh);
        sd=puppy_lib_num_opt(op,"shaftDiaMm",sd);
        bcd=puppy_lib_num_opt(op,"boltCircleMm",bcd);
        if j_get(op,"boltCount") {bcnt=j_integer(op,"boltCount");}
        bhd=puppy_lib_num_opt(op,"boltHoleDiaMm",bhd);
        if !m_len(pname) {pname="Wheel Mounting Hub";}
        if !m_len(color) {color="#a2aeb8";}
        if !m_len(desc) {desc="Machined shaft mounting hub";}
        part=puppy_lib_create_part(doc,pname,color,"aluminum",mfg,mpn,"Drivetrain",desc);
        let nodes=j_get(j_get(j_get(part,"data"),"cad"),"nodes");
        puppy_lib_add_sketch(part,"sk-fl","Flange");
        puppy_lib_add_circle_prim(nodes,"sk-fl","c-fd",0,0,fd/2,segs);
        if sd>0 {puppy_lib_add_circle_prim(nodes,"sk-fl","c-sd",0,0,sd/2,segs);}
        let hi=0;
        while hi<bcnt && bcd>0 && bhd>0 {
            let ang=hi*360000/bcnt;
            let hx=(bcd/2)*cg_cos(ang)/1000000;
            let hy=(bcd/2)*cg_sin(ang)/1000000;
            puppy_lib_add_circle_prim(nodes,"sk-fl",m_cat("c-bh",m_int(hi)),hx,hy,bhd/2,8);
            hi=hi+1;
        }
        puppy_lib_add_extrude(part,"ext-fl","Flange","sk-fl",ft,"newBody",0);
        if bh>0 && bd>sd {
            puppy_lib_add_sketch(part,"sk-boss","Boss");
            puppy_lib_add_circle_prim(nodes,"sk-boss","c-bd",0,0,bd/2,segs);
            if sd>0 {puppy_lib_add_circle_prim(nodes,"sk-boss","c-bsd",0,0,sd/2,segs);}
            puppy_lib_add_extrude(part,"ext-boss","Boss","sk-boss",ft+bh,"join",0);
        }
    }else {
        cg_fail(m_cat("Unknown hardware kind: ",kind));return 0;
    }

    let pid=j_string(part,"id");
    store64(flags_out+48,pid);
    let next=puppy_lib_maybe_insert(doc,op,pid,flags_out);
    if !next {return 0;}
    store64(flags_out,1);
    return next;
}

fn puppy_live_exec_cad_lib_op(doc,op,flags_out) {
    let kind=j_string(op,"op");
    if m_eq(kind,"set_mesh_budget") {return puppy_lib_exec_mesh_budget(doc,op,flags_out);}
    if m_eq(kind,"import_step") {return puppy_lib_exec_import_step(doc,op,flags_out);}
    if m_eq(kind,"add_pipe_sweep") {return puppy_lib_exec_pipe_sweep(doc,op,flags_out);}
    if m_eq(kind,"add_hardware") {return puppy_lib_exec_add_hardware(doc,op,flags_out);}
    return 0;
}
