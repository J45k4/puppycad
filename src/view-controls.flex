// Assembly-authored controls for the read-only product view. The catalog,
// bindings and control records live for one session. No operation here
// changes the editor's document or adds an undo step.
global puppy_product_controls=0;
global puppy_product_inputs=0;
global puppy_product_catalog=0;
global puppy_product_inverse=0;
global puppy_product_poses=0;
global puppy_product_posed=0;
global puppy_product_active_part=0;
global puppy_product_selected=0;
global puppy_product_last_input=0;
global puppy_product_error=0;
global puppy_product_play=0;
global puppy_product_started=0;
global puppy_product_from=0;
global puppy_product_last_tick=0;
global puppy_product_pressed=0;

fn puppy_product_attachment(data,id) {
    let mate=pc_first(j_get(data,"mates"));
    while mate {
        if m_eq(j_string(mate,"type"),"fasten") && !j_value(j_get(mate,"suppressed"))
            && m_eq(j_string(j_get(mate,"b"),"instanceId"),id) {
            return j_string(j_get(mate,"a"),"instanceId");
        }
        mate=load64(mate+24);
    }
    return "";
}

// A local button belongs to the drive's controller. A remote bank must
// have an installed route back to that controller via its own door loom.
fn puppy_product_signal(project,data,input,drive) {
    let path=j_get(input,"signalPath");let controller=j_string(drive,"controlId");
    let start=controller;
    if path {
        if j_kind(path)!=3 || !puppy_req_names(path) || cg_j_count(path)<3 {return cg_fail("Invalid switch signal path");}
        start=j_value(pc_first(path));
        let items=j_get(j_get(project,"bom"),"items");let instances=j_get(data,"instances");
        let p=pc_first(path);let prev=0;
        while p {
            let inst=pc_find(instances,j_value(p));
            if !inst || j_value(j_get(inst,"suppressed")) {return cg_fail("Missing switch connection");}
            if prev && !puppy_slide_link(items,prev,inst,0) && !puppy_slide_link(items,inst,prev,0) {
                return cg_fail(m_cat("Disconnected switch at ",j_string(inst,"name")));
            }
            if !load64(p+24) && (!m_eq(j_value(p),controller) ||
                !m_eq(j_string(prev,"id"),j_value(pc_first(j_get(drive,"powerPath"))))) {
                return cg_fail("Signal does not reach the motor controller");
            }
            prev=inst;p=load64(p+24);
        }
    }
    let id=j_string(input,"id");
    if m_eq(id,start) || m_eq(puppy_product_attachment(data,id),start) {return 1;}
    return cg_fail("Switch is not attached to its controller");
}

// Control record: spec, mate, original coordinate, low, high, duration,
// current coordinate, next direction, validation error. Units are the CAD
// solver's millionths of a millimetre or degree, and wall-clock milliseconds.
fn puppy_product_bind(project,data,rec) {
    let spec=load64(rec);let mid=j_string(spec,"mateId");let mate=pc_find(j_get(data,"mates"),mid);
    if !m_len(j_string(spec,"name")) || !m_len(mid) || !mate || j_value(j_get(mate,"suppressed"))
        || j_value(j_get(mate,"locked")) {return cg_fail("Missing or locked control joint");}
    store64(rec+8,mate);
    let dur=2200;
    if j_get(spec,"travelMs") {dur=j_integer(spec,"travelMs");}
    if dur<100 || dur>60000 {return cg_fail("Expected travelMs from 100 to 60000");}
    let limits=j_get(mate,"limits");
    if j_kind(limits)!=3 || cg_j_count(limits)!=2 {return cg_fail("Control needs two joint stops");}
    let lo=cg_number(pc_first(limits));let hi=cg_number(load64(pc_first(limits)+24));
    let now=0;let drive=j_get(mate,"electricDrive");
    if drive {
        now=cg_number(j_get(drive,"positionMm"));
        if !puppy_slide_accepts(mate,j_string(drive,"controlId"),now) || !puppy_slide_hardware(project,data,mate,0) {return 0;}
        let pair=pc_first(j_get(drive,"commandRangeMm"));
        let low=cg_number(pair);let high=cg_number(load64(pair+24));
        if lo<low {lo=low;}if hi>high {hi=high;}
    }else {
        let servo=pc_mate_servo(data,mid);
        if !m_eq(j_string(mate,"type"),"revolute") || !servo || j_value(j_get(servo,"suppressed")) {
            return cg_fail("Expected a servo hinge or electric slide");
        }
        now=cg_number(j_get(servo,"homeDeg"));
        let range=j_get(servo,"commandRange");
        if range {
            let low=cg_number(j_get(range,"minDeg"));let high=cg_number(j_get(range,"maxDeg"));
            if lo<low {lo=low;}if hi>high {hi=high;}
        }
    }
    if cg_error || lo>=hi || now<lo || now>hi {return cg_fail("Invalid control range or initial position");}
    store64(rec+16,now);store64(rec+24,lo);store64(rec+32,hi);store64(rec+40,dur);
    store64(rec+48,now);store64(rec+56,1);if now==hi {store64(rec+56,-1);}
    let inputs=j_get(spec,"inputs");let input=pc_first(inputs);
    if j_kind(inputs)!=3 || !input {return cg_fail("Control needs a switch or handle");}
    while input {
        let id=j_string(input,"id");let part=pc_find(j_get(data,"instances"),id);
        if !m_len(id) || !part || j_value(j_get(part,"suppressed")) {return cg_fail("Missing control occurrence");}
        if ca_find(puppy_product_inputs,id) {return cg_fail("Duplicate control occurrence");}
        if drive && !puppy_product_signal(project,data,input,drive) {return 0;}
        cg_push(puppy_product_inputs,cg_v(id,cg_count(puppy_product_controls),0));
        input=load64(input+24);
    }
    return 1;
}

// A simple electric slide already knows its switch. More elaborate panels
// can explicitly bind several switches to a joint in data.viewControls.
fn puppy_product_defaults(data) {
    let specs=j_array();let mate=pc_first(j_get(data,"mates"));
    while mate {
        let drive=j_get(mate,"electricDrive");
        if drive {
            let spec=j_object();let inputs=j_array();let input=j_object();
            let name=j_string(mate,"name");if !m_len(name) {name=j_string(mate,"id");}
            cg_j_text(spec,"name",name);cg_j_text(spec,"mateId",j_string(mate,"id"));
            cg_j_text(input,"id",j_string(drive,"controlId"));
            j_add(inputs,0,input);j_add(spec,"inputs",inputs);j_add(specs,0,spec);
        }
        mate=load64(mate+24);
    }
    return specs;
}

fn puppy_product_build(project,data) {
    puppy_product_controls=cg_array();puppy_product_inputs=cg_array();
    let specs=j_get(data,"viewControls");if !specs {specs=puppy_product_defaults(data);}
    if j_kind(specs)!=3 {return cg_fail("Expected an array of view controls");}
    let spec=pc_first(specs);
    while spec {
        let rec=m_take(72);gui__zero(rec,72);store64(rec,spec);
        let prior=pc_first(specs);
        while prior!=spec {
            if m_eq(j_string(prior,"mateId"),j_string(spec,"mateId")) {return cg_fail("Duplicate view control joint");}
            prior=load64(prior+24);
        }
        if !puppy_product_bind(project,data,rec) {
            let err=cg_error;if !err {err="Invalid view control";}
            store64(rec+64,err);cg_error=0;
        }
        cg_push(puppy_product_controls,rec);spec=load64(spec+24);
    }
    // A printed mark or cap fastened directly to a button is part of its
    // hit area. Never follow a chain into a neighbouring switch.
    let m=pc_first(j_get(data,"mates"));
    while m {
        if m_eq(j_string(m,"type"),"fasten") && !j_value(j_get(m,"suppressed")) {
            let parent=ca_find(puppy_product_inputs,j_string(j_get(m,"a"),"instanceId"));
            let child=j_string(j_get(m,"b"),"instanceId");
            if parent && !load64(parent+16) && !ca_find(puppy_product_inputs,child) {
                cg_push(puppy_product_inputs,cg_v(child,load64(parent+8),parent));
            }
        }
        m=load64(m+24);
    }
    return 1;
}

fn puppy_product_current() {
    if !cg_count(puppy_product_controls) {return 0;}
    return cg_at(puppy_product_controls,puppy_product_selected);
}

fn puppy_product_update_pick(irec,delta,unchanged) {
    let pid=load64(irec+136)-1;
    if pid<0 || pid>=puppy_hover_part_count {return 0;}
    let inv=puppy_product_inverse+pid*104;
    store64(inv,!unchanged);
    if !unchanged {m_copy(inv+8,ca_inverse(delta),96);}
    return 1;
}

// Only command-bearing records are writable. Share the immutable instance
// and connector lists with the document, and detach each list node before
// linking it into the frame's scratch graph.
fn puppy_product_shell(node) {
    let copy=m_take(48);m_copy(copy,node,48);store64(copy+24,0);return copy;
}
fn puppy_product_graph(data) {
    let work=j_object();
    j_add(work,"instances",puppy_product_shell(j_get(data,"instances")));
    if j_get(data,"connectors") {j_add(work,"connectors",puppy_product_shell(j_get(data,"connectors")));}
    if j_get(data,"meshBudget") {cg_j_text(work,"meshBudget",j_string(data,"meshBudget"));}
    if j_get(data,"couplings") {j_add(work,"couplings",puppy_product_shell(j_get(data,"couplings")));}
    if j_get(data,"actuators") {j_add(work,"actuators",j_parse(j_encode(j_get(data,"actuators"))));}
    let mates=j_array();let m=pc_first(j_get(data,"mates"));
    while m {
        if j_get(m,"electricDrive") {j_add(mates,0,j_parse(j_encode(m)));}
        else {j_add(mates,0,puppy_product_shell(m));}
        m=load64(m+24);
    }
    j_add(work,"mates",mates);
    return work;
}

fn puppy_product_apply(project) {
    let data=puppy_product_graph(j_get(cad_project_item(project),"data"));
    let i=0;let driven="";
    while i<cg_count(puppy_product_controls) {
        let rec=cg_at(puppy_product_controls,i);
        if !load64(rec+64) {
            let mid=j_string(load64(rec),"mateId");let value=load64(rec+48);
            let drive=j_get(load64(rec+8),"electricDrive");
            if drive {
                if !puppy_slide_command(pc_find(j_get(data,"mates"),mid),j_string(drive,"controlId"),value) {return 0;}
            }else {
                if !puppy_couplings_set_deg_nm(data,mid,value) {return 0;}
                if i==puppy_product_selected {driven=mid;}
            }
        }
        i=i+1;
    }
    if !puppy_couplings_solve_data(data,driven) {return 0;}
    if m_len(driven) && puppy_couplings_get_deg_nm(data,driven)!=load64(puppy_product_current()+48) {
        return cg_fail("Coupling prevented this motion");
    }
    // A linked hinge may have moved too. Validate every controlled output
    // against its original command range before displaying any of them.
    let solved=cg_array();i=0;
    while i<cg_count(puppy_product_controls) {
        let rec=cg_at(puppy_product_controls,i);
        if !load64(rec+64) && !j_get(load64(rec+8),"electricDrive") {
            let value=puppy_couplings_get_deg_nm(data,j_string(load64(rec),"mateId"));
            if value<load64(rec+24) || value>load64(rec+32) {return cg_fail("Linked hinge reached its command limit");}
            cg_push(solved,cg_v(rec,value,0));
        }
        i=i+1;
    }
    let rows=pc_assembly_poses(data);let n=puppy_motion_fast_n;
    if !rows || cg_error || cg_count(rows)!=n {return 0;}
    i=0;
    while i<n {m_copy(puppy_product_poses+i*96,load64(cg_at(rows,i)+24),96);i=i+1;}
    if !puppy_motion_upload_poses(project,puppy_product_poses) {return 0;}
    i=0;
    while i<cg_count(solved) {
        let pair=cg_at(solved,i);let rec=load64(pair);let value=load64(pair+8);
        store64(rec+48,value);
        if value==load64(rec+24) {store64(rec+56,1);}
        if value==load64(rec+32) {store64(rec+56,-1);}
        i=i+1;
    }
    puppy_product_posed=1;
    return 1;
}

fn puppy_product_stop() {
    if puppy_product_play {puppy_product_hover_pending=1;}
    puppy_product_play=0;puppy_product_pressed=0;puppy_product_active_part=0;puppy_toolbar_dirty=1;
    return 1;
}
fn puppy_product_start(index,direction,input) {
    let toggle=puppy_product_play && puppy_product_selected==index && !direction;
    puppy_product_stop();
    if toggle {return 1;}
    puppy_product_hover_pending=0;puppy_product_selected=index;puppy_product_last_input=input;
    let rec=puppy_product_current();
    if !rec || load64(rec+64) || puppy_product_error {return 1;}
    if !direction {direction=load64(rec+56);}
    let value=load64(rec+48);
    if (direction<0 && value==load64(rec+24)) || (direction>0 && value==load64(rec+32)) {return 1;}
    puppy_product_from=value;puppy_product_play=direction;store64(rec+56,-direction);
    puppy_product_started=gui_ticks();puppy_product_last_tick=puppy_product_started;
    puppy_product_pressed=1;
    if input {puppy_product_active_part=pc_find(puppy_product_catalog,input);}
    return 1;
}
fn puppy_product_tick() {
    if !puppy_product_play {return 0;}
    let now=gui_ticks();if now-puppy_product_last_tick<16 {return 0;}
    let mark=m_mark();cg_begin();
    puppy_product_last_tick=now;
    let rec=puppy_product_current();let dur=load64(rec+40);
    let lo=load64(rec+24);let hi=load64(rec+32);let prev=load64(rec+48);
    let elapsed=puppy_limit(now-puppy_product_started,0,dur);
    let value=puppy_limit(puppy_product_from+puppy_product_play*((hi-lo)*elapsed/dur),lo,hi);
    store64(rec+48,value);
    if !puppy_product_apply(puppy_project_ro()) {
        store64(rec+48,prev);puppy_product_stop();
        let err=cg_error;if !err {err="Unable to preview this motion";}
        puppy_product_error=puppy_snapshot(err);cg_error=0;
    }else if value==lo || value==hi {puppy_product_stop();}
    puppy_toolbar_dirty=1;m_reset(mark);return 1;
}
