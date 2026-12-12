// Product acceptance criteria are separate from the candidate document. Evaluate
// named occurrences even when a design doesn't yet contain the necessary mate.
// A successful RPC only means we evaluated the request. 'passed' is the gate.

import "bom-usage.flex";

fn puppy_req_error(message) {
    let out=puppy_live_err(message);
    cg_j_text(out,"status","invalid");j_add(out,"passed",j_new(5,0));
    return out;
}

fn puppy_req_names(names) {
    let row=pc_first(names);
    if !row {return 0;}
    while row {
        if j_kind(row)!=2 || !m_len(j_value(row)) {return 0;}
        let prev=pc_first(names);
        while prev!=row {
            if m_eq(j_value(prev),j_value(row)) {return 0;}
            prev=load64(prev+24);
        }
        row=load64(row+24);
    }
    return 1;
}

// Reject unknown fields. Silently ignoring a misspelled constraint is unsafe
// for a machine-driven stopping condition.
fn puppy_req_fields(obj,kind) {
    if j_kind(obj)!=4 {return "Expected an object";}
    let entry=load64(obj+16);
    while entry {
        let k=load64(entry+32);let allowed=0;
        if m_eq(kind,"document") {
            allowed=m_eq(k,"version") || m_eq(k,"assembly") || m_eq(k,"rules");
        }else if m_eq(kind,"homePose") {
            allowed=m_eq(k,"translationMm") || m_eq(k,"rotationDeg");
        }else {
            allowed=m_eq(k,"id") || m_eq(k,"type") || m_eq(k,"description");
            if m_eq(kind,"rotation") {
                allowed=allowed || m_eq(k,"target") || m_eq(k,"drive") || m_eq(k,"axis")
                    || m_eq(k,"rangeDeg") || m_eq(k,"pivotMm") || m_eq(k,"homeDeg")
                    || m_eq(k,"homePose") || m_eq(k,"maxStepDeg") || m_eq(k,"continuous") || m_eq(k,"movesWith")
                    || m_eq(k,"stationary");
            }else if m_eq(kind,"mechanical") {
                allowed=allowed || m_eq(k,"minConnections") || m_eq(k,"maxWarnings");
            }else if m_eq(kind,"bomUsage") {
                allowed=allowed || m_eq(k,"minLines") || m_eq(k,"minQuantity");
            }else if m_eq(kind,"present") {allowed=allowed || m_eq(k,"instances");}
        }
        if !allowed {return m_cat("Unknown field ",k);}
        entry=load64(entry+24);
    }
    return 0;
}

fn puppy_req_home(rule) {
    if j_get(rule,"homeDeg") {return cg_number(j_get(rule,"homeDeg"));}
    return 0;
}

fn puppy_req_validate_rule(rule) {
    let kind=j_string(rule,"type");
    if !m_eq(kind,"present") && !m_eq(kind,"rotation") && !m_eq(kind,"mechanical") && !m_eq(kind,"bomUsage") {
        return "Expected type present, rotation, mechanical or bomUsage";
    }
    let error=puppy_req_fields(rule,kind);if error {return error;}
    if j_get(rule,"description") && j_kind(j_get(rule,"description"))!=2 {return "Expected a description string";}
    if m_eq(kind,"present") {
        if !puppy_req_names(j_get(rule,"instances")) {return "Expected distinct, nonempty instance names or IDs in instances";}
        return 0;
    }
    if m_eq(kind,"bomUsage") {
        let n=j_get(rule,"minLines");let q=j_get(rule,"minQuantity");
        if (n && (j_kind(n)!=1 || j_value(n)<1)) || (q && (j_kind(q)!=1 || j_value(q)<1)) {
            return "minLines and minQuantity must be positive integers";
        }
        return 0;
    }
    if m_eq(kind,"mechanical") {
        let n=j_get(rule,"minConnections");let w=j_get(rule,"maxWarnings");
        if (n && (j_kind(n)!=1 || j_value(n)<0)) || (w && (j_kind(w)!=1 || j_value(w)<0)) {
            return "minConnections and maxWarnings must be non-negative integers";
        }
        return 0;
    }
    if !m_len(j_string(rule,"target")) {return "Missing target instance";}
    if j_get(rule,"drive") && !m_len(j_string(rule,"drive")) {return "Expected a drive instance";}
    let axis=j_string(rule,"axis");
    if !m_eq(axis,"X") && !m_eq(axis,"Y") && !m_eq(axis,"Z") {return "Expected world axis X, Y, or Z";}
    let pivot=j_get(rule,"pivotMm");
    if pivot && !puppy_motion_read_vec3(pivot,m_take(24)) {return "Expected three coordinates in pivotMm";}
    let pose=j_get(rule,"homePose");
    if pose {
        let problem=puppy_req_fields(pose,"homePose");if problem {return problem;}
        if !puppy_motion_read_vec3(j_get(pose,"translationMm"),m_take(24))
            || !puppy_motion_read_vec3(j_get(pose,"rotationDeg"),m_take(24)) {
            return "Expected homePose with translationMm and rotationDeg triples";
        }
    }
    let range=j_get(rule,"rangeDeg");
    if j_kind(range)!=3 || cg_j_count(range)!=2 {return "Expected rangeDeg [min, max]";}
    let lo=cg_number(pc_first(range));let hi=cg_number(load64(pc_first(range)+24));let home=puppy_req_home(rule);
    if cg_error || hi-lo<100000 || home<lo || home>hi || hi-home>360000000 || home-lo>360000000 {
        return "Expected at least 0.1 degrees of travel with homeDeg (default 0) in range and at most 360 degrees to either end";
    }
    let step=j_get(rule,"maxStepDeg");
    if step && (j_kind(step)!=1 || j_value(step)<1 || j_value(step)>90) {return "maxStepDeg must be an integer from 1 to 90";}
    let continuous=j_get(rule,"continuous");
    if continuous && j_kind(continuous)!=5 {return "continuous must be boolean";}
    if j_value(continuous) && hi-home<360000000 && home-lo<360000000 {return "Continuous rotation must test a full revolution from home";}
    let moving=j_get(rule,"movesWith");let fixed=j_get(rule,"stationary");
    if (moving && !puppy_req_names(moving)) || (fixed && !puppy_req_names(fixed)) {
        return "Expected distinct, nonempty instance names or IDs in movesWith and stationary";
    }
    return 0;
}

fn puppy_req_validate(spec) {
    cg_begin();
    if !spec {return puppy_req_error("Cannot read or parse requirements JSON");}
    let error=puppy_req_fields(spec,"document");
    if error {return puppy_req_error(error);}
    if j_integer(spec,"version")!=1 {return puppy_req_error("Expected requirements version 1");}
    if !m_len(j_string(spec,"assembly")) {return puppy_req_error("Required assembly name or ID is missing");}
    let rules=j_get(spec,"rules");let rule=pc_first(rules);
    if !rule {return puppy_req_error("Expected a nonempty rules array");}
    let ids=j_object();let count=0;
    while rule {
        let id=j_string(rule,"id");
        if !m_len(id) {return puppy_req_error("Missing rule id");}
        if j_get(ids,id) {return puppy_req_error(m_cat("Duplicate rule id ",id));}
        j_add(ids,id,j_number(1));
        error=puppy_req_validate_rule(rule);
        if error {return puppy_req_error(m_cat(id,m_cat(": ",error)));}
        count=count+1;rule=load64(rule+24);
    }
    let out=puppy_live_ok();
    cg_j_text(out,"status","valid");cg_j_text(out,"assembly",j_string(spec,"assembly"));
    cg_j_int(out,"ruleCount",count);
    return out;
}

fn puppy_req_fail(result,code,message) {
    cg_j_text(result,"code",code);cg_j_text(result,"message",message);
    return 0;
}

fn puppy_req_assembly(project,wanted) {
    let list=cg_array();
    puppy_bom_collect_items_rec(j_get(project,"items"),"assembly",list);
    let match=0;let i=0;
    while i<cg_count(list) {
        let item=cg_at(list,i);
        if m_eq(j_string(item,"id"),wanted) || m_eq(j_string(item,"name"),wanted) {
            if match {return cg_fail(m_cat("Ambiguous assembly ",wanted));}
            match=item;
        }
        i=i+1;
    }
    if !match {return cg_fail(m_cat("Missing assembly ",wanted));}
    return match;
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
        cg_push(group,inst);row=load64(row+24);
    }
    return 1;
}

fn puppy_req_mechanical(project,asm_id,rule,result) {
    let settings=puppy_mrc_rules(project);
    if !puppy_mrc_rule_bool(settings,"checkSupport",1) || !puppy_mrc_rule_bool(settings,"checkPhysicalContact",1)
        || !puppy_mrc_rule_bool(settings,"checkBom",1) {
        return puppy_req_fail(result,"disabled_check","Enable support, physical contact and BOM checks");
    }
    let mrc=puppy_mrc_check(project,asm_id,0,"",0);
    let errs=j_integer(mrc,"errorCount");let warnings=j_integer(mrc,"warningCount");
    let checked=j_integer(mrc,"checkedConnections");let pairs=j_integer(mrc,"checkedPairs");
    cg_j_int(result,"checkedConnections",checked);cg_j_int(result,"checkedPairs",pairs);
    cg_j_int(result,"errorCount",errs);cg_j_int(result,"warningCount",warnings);
    if !m_eq(j_string(mrc,"status"),"passed") || errs || warnings>j_integer(rule,"maxWarnings") {
        j_add(result,"issues",j_parse(j_encode(j_get(mrc,"issues"))));
        return puppy_req_fail(result,"mechanical_issues","Resolve the reported mechanical issues");
    }
    if checked<j_integer(rule,"minConnections") {
        return puppy_req_fail(result,"missing_connections","Too few checked mechanical connections");
    }
    let data=j_get(cad_project_item(project),"data");let n=cg_j_count(j_get(data,"instances"));
    if !n || pairs!=n*(n-1)/2 {
        return puppy_req_fail(result,"incomplete_coverage","Mechanical checks must cover all instance pairs");
    }
    return 1;
}

// A driven occurrence must have a single usable incoming hinge. Never create
// a missing joint or widen an existing limit as part of a check.
fn puppy_req_driver(data,inst) {
    let mate=pc_first(j_get(data,"mates"));let incoming=0;
    while mate {
        if m_eq(j_string(j_get(mate,"b"),"instanceId"),j_string(inst,"id")) {
            if incoming {return cg_fail("Multiple incoming mates on the drive instance");}
            incoming=mate;
        }
        mate=load64(mate+24);
    }
    if !incoming {return cg_fail("The drive instance has no incoming mate");}
    if !m_eq(j_string(incoming,"type"),"revolute") {
        return cg_fail(m_cat("Expected a revolute mate, found ",j_string(incoming,"type")));
    }
    if j_value(j_get(inst,"fixed")) || j_value(j_get(incoming,"locked")) || j_value(j_get(incoming,"suppressed")) {
        return cg_fail("The drive instance or its mate is fixed, locked or suppressed");
    }
    return incoming;
}

fn puppy_req_travel(data,mate,rule,result,lo,hi,home) {
    let mid=j_string(mate,"id");
    cg_j_text(result,"mateId",mid);
    if j_get(mate,"limits") {
        let limits=m_take(16);
        if !puppy_motion_mate_limits(mate,limits) {return puppy_req_fail(result,"invalid_limits","Malformed joint limits");}
        j_add(result,"limitsDeg",j_parse(j_encode(j_get(mate,"limits"))));
        if j_value(j_get(rule,"continuous")) {return puppy_req_fail(result,"hard_stop","Continuous rotation cannot have joint stops");}
        if lo<load64(limits) || hi>load64(limits+8) {return puppy_req_fail(result,"travel_limit","Joint stops prevent the required travel");}
    }
    let servo=pc_mate_servo(data,mid);let initial=0;
    if servo {initial=cg_number(j_get(servo,"homeDeg"));}
    if cg_error || initial!=home {
        j_add(result,"actualHomeDeg",cg_json_number(initial));
        return puppy_req_fail(result,"wrong_home","Set the saved actuator angle to the required home position");
    }
    let range=j_get(servo,"commandRange");
    if range {
        let low=cg_number(j_get(range,"minDeg"));let high=cg_number(j_get(range,"maxDeg"));
        if cg_error || lo<low || hi>high {
            j_add(result,"commandRange",j_parse(j_encode(range)));
            return puppy_req_fail(result,"command_limit","Actuator command range does not cover the required travel");
        }
    }
    return 1;
}

// Construct the independent expected rigid transform around a world-space
// axis. Checking the full matrices catches eccentric rotation and static wheels
// whose start and end orientations happen to be identical after a full turn.
fn puppy_req_delta(axis,pivot,degrees) {
    let v=cg_v(0,0,0);let k=0;
    if m_eq(axis,"Y") {k=8;}else if m_eq(axis,"Z") {k=16;}
    store64(v+k,degrees);
    let frame=j_object();j_add(frame,"rotation",pc_pose_json(load64(v),load64(v+8),load64(v+16)));
    let delta=pc_pose_frame(frame,"position");let rotated=ca_point(delta,pivot);
    k=0;
    while k<24 {
        store64(delta+72+k,load64(pivot+k)-load64(rotated+k));
        k=k+8;
    }
    return delta;
}

fn puppy_req_pose_json(pose) {
    let out=j_object();let angles=pc_pose_vector(pc_pose_rotation(pose),0);
    j_add(out,"translationMm",puppy_live_mm_vec(load64(pose+72),load64(pose+80),load64(pose+88)));
    j_add(out,"rotationDeg",puppy_live_mm_vec(load64(angles),load64(angles+8),load64(angles+16)));
    return out;
}

fn puppy_req_pose_matches(inst,expected,actual,result) {
    let k=0;
    while k<96 {
        let tol=200;if k>=72 {tol=50000;}
        if cg_abs(load64(expected+k)-load64(actual+k))>tol {
            cg_j_text(result,"instance",j_string(inst,"name"));cg_j_text(result,"instanceId",j_string(inst,"id"));
            j_add(result,"expectedPose",puppy_req_pose_json(expected));
            j_add(result,"actualPose",puppy_req_pose_json(actual));
            return 0;
        }
        k=k+8;
    }
    return 1;
}

fn puppy_req_check_home(inst,initial,home,result) {
    let t=m_take(24);let r=m_take(24);
    puppy_motion_read_vec3(j_get(home,"translationMm"),t);
    puppy_motion_read_vec3(j_get(home,"rotationDeg"),r);
    let frame=j_object();
    j_add(frame,"translation",pc_pose_json(load64(t),load64(t+8),load64(t+16)));
    j_add(frame,"rotation",pc_pose_json(load64(r),load64(r+8),load64(r+16)));
    let expected=pc_pose_frame(frame,"translation");
    let actual=puppy_mrc_pose_for(initial,j_string(inst,"id"));
    if !actual {return puppy_req_fail(result,"missing_pose","Missing solved home pose");}
    if !puppy_req_pose_matches(inst,expected,actual,result) {
        return puppy_req_fail(result,"wrong_home_pose","The target is not in its required starting pose");
    }
    return 1;
}

fn puppy_req_transforms(group,initial,poses,delta,result) {
    let i=0;
    while i<cg_count(group) {
        let inst=cg_at(group,i);let id=j_string(inst,"id");
        let expected=puppy_mrc_pose_for(initial,id);let actual=puppy_mrc_pose_for(poses,id);
        if !expected || !actual {return puppy_req_fail(result,"missing_pose",m_cat("No solved pose for ",id));}
        if delta {expected=ca_product(delta,expected);}
        if !puppy_req_pose_matches(inst,expected,actual,result) {
            if !delta {return puppy_req_fail(result,"unexpected_motion","This instance must stay stationary");}
            return puppy_req_fail(result,"wrong_motion","The solved pose does not follow the requested axis, pivot and angle");
        }
        i=i+1;
    }
    return 1;
}

// Reuse the motion engine's transformed triangle meshes. Compare each changed
// body with the whole assembly, including its joint neighbours. These product
// checks cannot be bypassed with a per-instance collision flag or an exemption.
fn puppy_req_overlap(a,b) {
    return puppy_col_mesh_pair_overlap(
        load64(a+16),load64(a+32),load64(a+48),load64(a+64),load64(a+72),load64(a+80),load64(a+88),load64(a+96),load64(a+104),
        load64(b+16),load64(b+32),load64(b+48),load64(b+64),load64(b+72),load64(b+80),load64(b+88),load64(b+96),load64(b+104),50000);
}

// A pair held rigidly together needs one overlap test at home. All other
// moving pairs need the actual mesh test at every sample. Rebuild the groups
// for each input because steering and rolling can move the same wheel.
fn puppy_req_rigid_groups(data,mid,cache) {
    if !cache {return 0;}
    let driven=puppy_couplings_group(data,mid);
    let links=load64(cache+8);let rows=load64(cache);let i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);
        let a=load64(link);let b=load64(link+8);
        store64(a+56,a);store64(b+56,b);i=i+1;
    }
    let mate=pc_first(j_get(data,"mates"));i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);
        if load64(link+32)==PC_FASTEN || !puppy_couplings_in_group(driven,j_string(mate,"id")) {
            store64(pf_root(load64(link))+56,pf_root(load64(link+8)));
        }
        i=i+1;mate=load64(mate+24);
    }
    let groups=cg_array();i=0;
    while i<cg_count(rows) {cg_push(groups,pf_root(cg_at(rows,i)));i=i+1;}
    return groups;
}

fn puppy_req_collision(bodies,initial,poses,result,groups,probed) {
    let owned=cg_array();let frame=puppy_mrc_frame_bodies(bodies,initial,poses,owned);
    let n=cg_count(bodies);let i=0;
    let ok=1;
    if !frame {ok=puppy_req_fail(result,"mesh_error",cg_error);}
    while i<n && ok {
        let a=cg_at(frame,i);
        if a!=cg_at(bodies,i) {
            let j=0;
            while j<n && ok {
                let b=cg_at(frame,j);
                if i<j || b==cg_at(bodies,j) {
                    let home_hit=!load8(probed+i) && puppy_req_overlap(cg_at(bodies,i),cg_at(bodies,j));
                    let rigid=groups && cg_at(groups,i)==cg_at(groups,j);
                    if home_hit || (!rigid && puppy_req_overlap(a,b)) {
                        cg_j_text(result,"instanceA",load64(a+8));cg_j_text(result,"instanceB",load64(b+8));
                        if home_hit {ok=puppy_req_fail(result,"home_collision","Interference in the starting position");}
                        else {ok=puppy_req_fail(result,"collision","Interference during the required motion");}
                    }
                }
                j=j+1;
            }
            store8(probed+i,1);
        }
        i=i+1;
    }
    puppy_mrc_free_bodies(owned);
    return ok;
}

// The connector lookup in pc_assembly_links is quadratic. Reuse its resolved
// links when every body is grounded through fixed and servo mates. Free joints,
// ungrounded groups and scaled instances still use the full assembly solver.
// The cache stores topology and local frames, never an expected product pose.
fn puppy_req_link_cache(data,initial) {
    let rows=cg_array();let world=pc_instance_row(0);store64(world+24,load64(world+16));
    let i=0;
    while i<cg_count(initial) {
        let row=pc_instance_row(load64(cg_at(initial,i)+8));
        if !pc_unscaled(row) {return 0;}
        cg_push(rows,row);i=i+1;
    }
    let links=pc_assembly_links(data,rows,world);if cg_error {return 0;}
    let drives=cg_array();let mate=pc_first(j_get(data,"mates"));i=0;
    while i<cg_count(links) {
        let link=cg_at(links,i);let mode=load64(link+32);
        if mode==PC_SERVO {
            let fa=pc_pose_frame(load64(link+40),"position");
            let fb=pc_pose_frame(load64(link+48),"position");
            cg_push(drives,cg_v(link,j_string(mate,"id"),cg_v(fa,ca_inverse(fb),0)));
        }else if mode!=PC_FASTEN {return 0;}
        mate=load64(mate+24);i=i+1;
    }
    if !pc_propagate(links,1) || !pc_propagate(links,0) {return 0;}
    i=0;
    while i<cg_count(rows) {
        if !puppy_motion_pose_eq(load64(cg_at(rows,i)+24),load64(cg_at(initial,i)+24)) {return 0;}
        i=i+1;
    }
    return cg_v(rows,links,drives);
}

fn puppy_req_poses(data,cache) {
    if !cache {return pc_assembly_poses(data);}
    let rows=load64(cache);let links=load64(cache+8);let drives=load64(cache+16);
    // Scratch poses are valid for one sample, so clear every row and replace
    // both directions of every servo link before propagation.
    let i=0;
    while i<cg_count(rows) {store64(cg_at(rows,i)+24,0);i=i+1;}
    i=0;
    while i<cg_count(drives) {
        let drive=cg_at(drives,i);let link=load64(drive);let frames=load64(drive+16);
        let deg=puppy_couplings_get_deg_nm(data,load64(drive+8));
        let rz=j_object();j_add(rz,"rotation",pc_pose_json(0,0,deg));
        let fa=ca_product(load64(frames),pc_pose_frame(rz,"position"));
        let delta=ca_product(fa,load64(frames+8));
        store64(link+16,delta);store64(link+24,ca_inverse(delta));
        i=i+1;
    }
    if !pc_propagate(links,1) || !pc_propagate(links,0) || !pc_check_links(links,0) {return 0;}
    return rows;
}

// Couplings may drive other hinges. Check their original command ranges as
// well, because the editing API is allowed to widen ranges when authoring.
fn puppy_req_coupled_ranges(original,data,result) {
    let servo=pc_first(j_get(data,"actuators"));
    while servo {
        let id=j_string(servo,"mateId");let old=pc_mate_servo(original,id);
        let value=puppy_couplings_get_deg_nm(data,id);
        if value!=puppy_couplings_get_deg_nm(original,id) {
            let mate=pc_find(j_get(original,"mates"),id);
            if j_value(j_get(mate,"locked")) || j_value(j_get(mate,"suppressed")) {
                return puppy_req_fail(result,"locked_joint",m_cat("Locked or suppressed mate moved: ",id));
            }
            let range=j_get(old,"commandRange");
            if range {
                let lo=cg_number(j_get(range,"minDeg"));let hi=cg_number(j_get(range,"maxDeg"));
                if cg_error || value<lo || value>hi {
                    return puppy_req_fail(result,"command_limit",m_cat("Coupled actuator outside command range: ",id));
                }
            }
        }
        servo=load64(servo+24);
    }
    return 1;
}

fn puppy_req_rotation(original,bodies,initial,cache,rule,result) {
    let target=j_string(rule,"target");let drive=j_string(rule,"drive");
    if !m_len(drive) {drive=target;}
    cg_j_text(result,"drive",drive);cg_j_text(result,"axis",j_string(rule,"axis"));
    let moving=cg_array();let fixed=cg_array();
    let part=puppy_req_body(original,bodies,target);
    if !part {return puppy_req_fail(result,"target_missing",cg_error);}
    let start=j_get(rule,"homePose");
    if start && !puppy_req_check_home(part,initial,start,result) {return 0;}
    cg_push(moving,part);
    if !puppy_req_members(original,bodies,j_get(rule,"movesWith"),moving)
        || !puppy_req_members(original,bodies,j_get(rule,"stationary"),fixed) {
        return puppy_req_fail(result,"member_missing",cg_error);
    }
    let driver=puppy_req_body(original,bodies,drive);
    if !driver {return puppy_req_fail(result,"drive_missing",cg_error);}
    let mate=puppy_req_driver(original,driver);
    if !mate {return puppy_req_fail(result,"missing_motion",cg_error);}
    let range=pc_first(j_get(rule,"rangeDeg"));let lo=cg_number(range);let hi=cg_number(load64(range+24));
    let home=puppy_req_home(rule);
    if !puppy_req_travel(original,mate,rule,result,lo,hi,home) {return 0;}
    let pivot=m_take(24);
    if j_get(rule,"pivotMm") {puppy_motion_read_vec3(j_get(rule,"pivotMm"),pivot);}
    else {
        let a=j_get(mate,"a");let connector=pc_connector(original,a);
        let p=pc_pose_vector(j_get(connector,"position"),0);
        if j_kind(j_get(a,"instanceId"))!=0 {
            let parent=puppy_mrc_pose_for(initial,j_string(a,"instanceId"));
            if !parent {return puppy_req_fail(result,"missing_pose","No solved parent frame");}
            p=ca_point(parent,p);
        }
        if cg_error {return puppy_req_fail(result,"bad_pivot",cg_error);}
        m_copy(pivot,p,24);
    }
    j_add(result,"pivotMm",puppy_live_mm_vec(load64(pivot),load64(pivot+8),load64(pivot+16)));
    let mid=j_string(mate,"id");let axis=j_string(rule,"axis");
    let step=j_integer(rule,"maxStepDeg")*1000000;if !step {step=15000000;}
    let data=j_parse(j_encode(original));let side=0;let samples=0;
    let groups=puppy_req_rigid_groups(data,mid,cache);
    let probed=m_take(cg_count(bodies));gui__zero(probed,cg_count(bodies));
    // Keep actuator state through each out-and-back cycle. Only solver scratch
    // and the temporary BVHs are discarded between positions.
    while side<2 {
        let end=lo;if side {end=hi;}
        if end!=home {
            let span=cg_abs(end-home);let steps=(span+step-1)/step;if steps<2 {steps=2;}
            // Probe just inside both endpoints as well. A flush closure can
            // foul the frame only during the first few degrees of travel.
            let extra=0;if span/steps>1000000 {extra=1;}
            let count=steps+extra*2;let sign=1;if end<home {sign=-1;}
            let i=1;
            while i<=2*count {
                let k=i;if k>count {k=2*count-i;}
                let angle=home;
                if k==count {angle=end;}
                else if extra && k==1 {angle=home+sign*1000000;}
                else if extra && k==count-1 {angle=end-sign*1000000;}
                else if k {angle=home+(end-home)*(k-extra)/steps;}
                cg_begin();
                puppy_couplings_set_deg_nm(data,mid,angle);
                let solved=puppy_couplings_solve_data(data,mid);
                let mark=m_mark();
                let ok=solved && !cg_error && puppy_couplings_get_deg_nm(data,mid)==angle;
                if !ok {puppy_req_fail(result,"drive_failed","Coupled drive cannot reach this angle");}
                if ok {ok=puppy_req_coupled_ranges(original,data,result);}
                if ok {
                    let poses=puppy_req_poses(data,cache);
                    if !poses || cg_error {
                        let message=cg_error;if !message {message="No solution for the requested pose";}
                        ok=puppy_req_fail(result,"solve_failed",message);
                    }
                    else {
                        let delta=puppy_req_delta(axis,pivot,angle-home);
                        ok=puppy_req_transforms(moving,initial,poses,delta,result)
                            && puppy_req_transforms(fixed,initial,poses,0,result)
                            && puppy_req_collision(bodies,initial,poses,result,groups,probed);
                    }
                }
                if !ok {
                    if m_eq(j_string(result,"code"),"home_collision") {angle=home;}
                    j_add(result,"failedAtDeg",cg_json_number(angle));cg_j_int(result,"samplesPassed",samples);
                    return 0;
                }
                m_reset(mark);samples=samples+1;i=i+1;
            }
        }
        side=side+1;
    }
    cg_j_int(result,"samplesPassed",samples);
    j_add(result,"returnedHome",j_new(5,1));
    return 1;
}

fn puppy_req_one(project,asm,bodies,poses,cache,problem,rule) {
    let result=j_object();let kind=j_string(rule,"type");
    cg_j_text(result,"id",j_string(rule,"id"));cg_j_text(result,"type",kind);
    if j_get(rule,"description") {cg_j_text(result,"description",j_string(rule,"description"));}
    let ok=0;
    if m_eq(kind,"rotation") {
        cg_j_text(result,"target",j_string(rule,"target"));
        j_add(result,"rangeDeg",j_parse(j_encode(j_get(rule,"rangeDeg"))));
    }
    if problem {puppy_req_fail(result,"unavailable",problem);}
    else if m_eq(kind,"mechanical") {ok=puppy_req_mechanical(project,j_string(asm,"id"),rule,result);}
    else if m_eq(kind,"bomUsage") {
        let usage=puppy_bom_usage(project,asm);j_add(result,"usage",usage);
        if !j_integer(usage,"lines") || j_integer(usage,"lines")<j_integer(rule,"minLines")
            || j_integer(usage,"quantity")<j_integer(rule,"minQuantity") {
            puppy_req_fail(result,"incomplete_bom","The bill of materials is missing required lines or units");
        }else if pc_first(j_get(usage,"unused")) || pc_first(j_get(usage,"mismatches")) || pc_first(j_get(usage,"issues")) {
            puppy_req_fail(result,"bom_usage","Resolve unused items, quantity mismatches and invalid assignments");
        }else {ok=1;}
    }
    else if m_eq(kind,"present") {
        let group=cg_array();
        ok=puppy_req_members(j_get(asm,"data"),bodies,j_get(rule,"instances"),group);
        if !ok {puppy_req_fail(result,"missing_instance",cg_error);}
        cg_j_int(result,"found",cg_count(group));
    }else {ok=puppy_req_rotation(j_get(asm,"data"),bodies,poses,cache,rule,result);}
    j_add(result,"passed",j_new(5,ok));
    return result;
}

fn puppy_check_requirements(doc,spec) {
    let validation=puppy_req_validate(spec);
    if !j_value(j_get(validation,"ok")) {return validation;}
    let out=puppy_live_ok();let wanted=j_string(spec,"assembly");
    cg_j_text(out,"assembly",wanted);
    if !doc {return puppy_req_error("No project to check");}
    let project=j_parse(j_encode(doc));let asm=puppy_req_assembly(project,wanted);
    let problem=0;let bodies=0;let poses=0;
    if !asm {problem=cg_error;}
    else {
        let id=j_string(asm,"id");cg_j_text(out,"assemblyId",id);
        cg_j_set(project,"selectedPath",pc_item_path_json(j_get(project,"items"),id));
        poses=pc_assembly_poses(j_get(asm,"data"));
        if !poses || cg_error {problem=cg_error;if !problem {problem="Cannot solve the initial assembly";}}
        else {
            let mesh=cad_project_mesh(project);
            bodies=puppy_mrc_build_bodies(project,mesh);
            if !bodies || cg_error || cg_count(bodies)!=cg_count(poses) {
                problem="Could not evaluate a solid mesh for every assembly instance";
                if cg_error {problem=cg_error;}
            }
        }
    }
    let cache=0;
    if !problem {
        // Match body and pose order once, before sampling.
        let ordered=cg_array();let i=0;
        while i<cg_count(poses) && !problem {
            let body=puppy_mrc_find_body(bodies,load64(cg_at(poses,i)));
            if !body {problem="Missing geometry for assembly instance";}
            else {cg_push(ordered,body);}
            i=i+1;
        }
        if !problem {
            bodies=ordered;
            cache=puppy_req_link_cache(j_get(asm,"data"),poses);
        }
    }
    let rule=pc_first(j_get(spec,"rules"));let results=j_array();let failed=0;let passed=0;
    while rule {
        let mark=m_mark();cg_begin();
        let row=puppy_req_one(project,asm,bodies,poses,cache,problem,rule);
        // Keep only the compact evidence, never the temporary project or meshes.
        let saved=puppy_snapshot(j_encode(row));m_reset(mark);cg_begin();
        let result=j_parse(saved+24);puppy_drop(saved);
        if j_value(j_get(result,"passed")) {passed=passed+1;}else {failed=failed+1;}
        j_add(results,0,result);rule=load64(rule+24);
    }
    puppy_mrc_free_bodies(bodies);
    let status="passed";if failed {status="failed";}
    cg_j_text(out,"status",status);j_add(out,"passed",j_new(5,!failed));
    cg_j_int(out,"passedCount",passed);cg_j_int(out,"failedCount",failed);
    j_add(out,"results",results);
    return out;
}

fn puppy_req_report(doc,request) {
    let spec=j_get(request,"requirements");
    let report=puppy_check_requirements(doc,spec);
    if j_value(j_get(request,"includeSpec")) && spec {j_add(report,"spec",j_parse(j_encode(spec)));}
    return report;
}
