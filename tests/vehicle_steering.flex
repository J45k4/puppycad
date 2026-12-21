// The public four-post rig exercises steering without the optional car files.
import "support/vehicle.flex";
import "cad/linalg.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn steer_rig(fields) {
    let doc=tc_load(vt_fixture());
    tc_update(tc_get(doc,"items/2/data/vehicleDynamics/front"),fields);
    return tc_write(tc_path("steer.pcad"),j_encode(doc));
}
fn steer_offset_rig() {
    // Match the spindle-to-crank separation, without changing the rig's
    // wheelbase or its centred kingpin. Vertical offset is intentional.
    return steer_rig("{\"crankMm\":[1200,349.5,300],\"crankArmMm\":[-96,0,44],\"steeringArmMm\":[-108.642854,-44.09087,54.5]}");
}
fn steer_sweep(path) {
    return tc_get(vt_analysis(path,"{\"durationMs\":0,\"steeringSweep\":true}",0),"steeringSweep");
}

fn test_legacy_parallel_arms_and_opposite_branch() {
    let legacy=steer_sweep(vt_fixture());
    let explicit=steer_sweep(steer_rig("{\"crankArmMm\":[-75,-65,0]}"));
    tc_expect(explicit,legacy,"legacy and explicit parallelograms agree");
    vt_near(legacy,"onCenterGain",1000000,1);
    vt_near(legacy,"tieLengthMm",350000000,1);
    let front=steer_sweep(steer_rig("{\"steeringArmMm\":[75,65,0]}"));
    let k=0;
    while k<65 {
        let row=tc_row(legacy,"atTrim",k);let opposite=tc_row(front,"atTrim",k);
        vt_near(row,"leftDeg",vt_num(row,"crankDeg"),1);
        vt_near(row,"rightDeg",vt_num(row,"crankDeg"),1);
        vt_near(opposite,"leftDeg",vt_num(row,"crankDeg"),1);
        vt_near(opposite,"rightDeg",vt_num(row,"crankDeg"),1);
        k=k+1;
    }
    return 0;
}

fn steer_check_curve(sweep) {
    let rows=j_get(sweep,"atTrim");
    ft_eq(cg_j_count(rows),65,"both locks and centre");
    vt_near(sweep,"tieLengthMm",356787836,2);
    vt_near(sweep,"maxTieRodErrorMm",0,1);
    vt_near(sweep,"onCenterGain",871089,2);
    vt_near(sweep,"minMomentArmMm",65331732,3);
    vt_near(sweep,"atTrim/32/leftDeg",0,1);
    vt_near(sweep,"atTrim/64/leftDeg",32000000,1);
    vt_near(sweep,"atTrim/64/rightDeg",24636810,1);
    let k=0;
    while k<65 {
        let w=tc_at(rows,k);let flip=tc_at(rows,64-k);
        vt_near(w,"leftDeg",-vt_num(flip,"rightDeg"),1);
        vt_near(w,"leftGain",vt_num(flip,"rightGain"),1);
        vt_near(w,"leftArmMm",vt_num(flip,"rightArmMm"),1);
        ft_gt(vt_num(w,"leftGain"),650000,"no toggle or reversal");
        if k!=32 {ft_gt(vt_num(w,"leftDeg"),vt_num(w,"rightDeg"),"inside wheel steers further");}
        if k>1 && k<63 {
            let prev=vt_num(tc_at(rows,k-1),"leftDeg");let next=vt_num(tc_at(rows,k+1),"leftDeg");
            // Five-point finite difference over the one-degree stations
            // checks the same Jacobian that reflects tire load to the shaft.
            let far=vt_num(tc_at(rows,k+2),"leftDeg")-vt_num(tc_at(rows,k-2),"leftDeg");
            vt_near(w,"leftGain",(8*(next-prev)-far)/12,5);
        }
        k=k+1;
    }
    return 0;
}

fn test_tie_closure_derivative_and_non_destructive_sweep() {
    let path=steer_offset_rig();
    let req=tc_json("{\"durationMs\":120,\"inputs\":[{\"timeMs\":0,\"steerDeg\":18}],\"sampleMs\":40}");
    let ref=vt_analysis(path,j_encode(req),0);
    tc_update(req,"{\"steeringSweep\":true}");
    let probed=vt_analysis(path,j_encode(req),0);
    steer_check_curve(j_get(probed,"steeringSweep"));
    tc_drop(probed,"steeringSweep");
    tc_expect(probed,ref,"sweep cannot change loads, steering, samples or poses");
    ft_gt(vt_num(probed,"state/wheels/FL/steerDeg"),vt_num(probed,"state/wheels/FR/steerDeg"),"loaded inner wheel");
    ft_gt(vt_num(probed,"state/wheels/FL/steerGain"),vt_num(probed,"state/wheels/FR/steerGain"),"different left and right feedback");
    return 0;
}

fn test_steering_diagnostics_reject_bad_linkage() {
    vt_error(vt_fixture(),"{\"steeringSweep\":1}","steeringSweep must be a boolean");
    vt_error(steer_rig("{\"crankArmMm\":[0,0,0]}"),"{}","non-singular gain");
    vt_error(steer_rig("{\"crankArmMm\":[75,0,0]}"),"{}","non-singular gain");
    vt_error(steer_rig("{\"crankArmMm\":[75,0]}"),"{}","crankArmMm");
    vt_error(steer_rig("{\"crankArmMm\":[-150,0,0],\"steeringArmMm\":[-25,-10,0]}"),
        "{\"durationMs\":0,\"steeringSweep\":true}","unreachable");
    return 0;
}

// Cosine between two installed local axes. Both frames include the
// vehicle's roll, pitch and yaw, so compare them in the moving body.
fn steer_basis_dot(a,i,b,j) {
    let k=0;let sum=0;
    while k<3 {
        let u=vt_num(a,m_cat("basis/",m_int(3*k+i)));
        let v=vt_num(b,m_cat("basis/",m_int(3*k+j)));
        sum=sum+u*v;k=k+1;
    }
    return sum/1000000;
}

fn test_driver_handwheel_uses_its_installed_axis() {
    let doc=tc_load(vt_fixture());let data=tc_get(doc,"items/2/data");
    let bindings=tc_get(data,"vehicleDynamics/bindings/FL");
    let path=tc_path("handwheel.pcad");
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"rim\",\"name\":\"Rim\",\"partId\":\"part-wheel\",\"transform\":{\"translation\":{\"x\":400,\"y\":200,\"z\":800},\"rotation\":{\"x\":0,\"y\":-90,\"z\":0}}}"));
    tc_update(bindings,"{\"handwheel\":[\"rim\"]}");
    tc_update(tc_get(data,"animations/0/vehicle"),"{\"inputs\":[{\"timeMs\":0},{\"timeMs\":300,\"steerDeg\":6},{\"timeMs\":900,\"steerDeg\":-6}]}");
    tc_write(path,j_encode(doc));
    let sign=1;
    while sign>=-1 {
        let args=tc_args(ft_vec_push(tc_cmd("--simulate"),path),"--animation test-bench --duration");
        let r=tc_output(ft_vec_push(args,m_int(600-sign*300)),0);
        vt_near(r,"state/steeringWheelDeg",sign*90000000,1);
        let rim=tc_instance(r,"Rim");let body=tc_instance(r,"Body");
        tc_fields(rim,"{\"role\":\"handwheel\"}");
        ft_le(cg_abs(steer_basis_dot(rim,2,body,0)+1000000),8,"axis stays on the column");
        ft_le(cg_abs(steer_basis_dot(rim,0,body,1)-sign*1000000),8,"wheel moves left and right with input");
        sign=sign-2;
    }
    tc_update(bindings,"{\"handwheel\":[\"rim\",\"inst-chassis\"]}");
    vt_error(tc_write(path,j_encode(doc)),"{}","one handwheel root");
    tc_drop(bindings,"handwheel");
    tc_update(tc_get(data,"vehicleDynamics/bindings/FR"),"{\"handwheel\":[\"rim\"]}");
    vt_error(tc_write(path,j_encode(doc)),"{}","one handwheel root");
    return 0;
}

fn test_opencar_handwheel_is_upstream_of_gear_compliance() {
    let src=tc_opencar("OpenCar-EV1.pcad.ir");if !src {return 0;}
    let args=tc_args(ft_vec_push(tc_cmd("--simulate"),src),"--animation veh-lock --duration 850");
    let r=tc_output(args,0);
    let wheel=tc_instance(r,"SteeringWheel");let column=tc_instance(r,"SteeringColumn");
    tc_fields(wheel,"{\"role\":\"handwheel\"}");
    tc_fields(tc_instance(r,"SpokeKey_L2"),"{\"role\":\"handwheel\"}");
    tc_fields(tc_instance(r,"ColumnStalks"),"{\"role\":\"body\"}");
    vt_near(r,"state/steeringWheelDeg",480000000,1);
    ft_lt(vt_num(r,"state/crankDeg"),31900000,"loaded steering lags the handwheel");
    // At 480 degrees of left input the rim has passed one full turn.
    ft_le(cg_abs(steer_basis_dot(wheel,0,column,0)+500000),8,"cos of 480 degrees");
    ft_le(cg_abs(steer_basis_dot(wheel,0,column,1)-866025),8,"sin of 480 degrees");
    ft_le(cg_abs(steer_basis_dot(wheel,2,column,2)-1000000),8,"column axis");
    let k=0;
    while k<3 {
        let field="posMm/x";if k==1 {field="posMm/y";}if k==2 {field="posMm/z";}
        let target=vt_num(column,field)+vt_num(column,m_cat("basis/",m_int(3*k+2)))*391250/1000;
        vt_near(wheel,field,target,2000);k=k+1;
    }
    return 0;
}

fn test_opencar_steering_targets_and_bump_steer() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let sweep=steer_sweep(path);
    steer_check_curve(sweep);
    tc_fields(sweep,"{\"trackMm\":1520,\"wheelbaseMm\":2620,\"kingpinSpacingMm\":1432}");
    vt_near(sweep,"atTrim/64/outerErrorDeg",0,1);
    vt_near(sweep,"atTrim/64/kingpinIdealOuterDeg",24975539,2);
    ft_lt(vt_num(sweep,"maxAbsOuterErrorDeg"),380000,"over the full shaft range");
    ft_lt(vt_num(sweep,"maxAbsKingpinOuterErrorDeg"),340000,"axes with 44 mm scrub radius");
    ft_eq(cg_j_count(j_get(sweep,"bumpSteer")),13,"jounce and droop");
    vt_near(sweep,"bumpSteer/0/ballTravelMm",-60000000,1);
    vt_near(sweep,"bumpSteer/12/ballTravelMm",60000000,1);
    ft_lt(vt_num(sweep,"maxAbsBumpSteerDeg"),22000,"straight ahead through suspension travel");
    return 0;
}

fn steer_at(data,id) {
    return tc_num(j_get(tc_one(j_get(data,"actuators"),"mateId",id),"homeDeg"));
}
fn steer_check_studs(data,rod,inner,outer) {
    // Measure both installed ball centres in the driven CAD assembly.
    // Each stud extends 55 mm below its datum. The opposite socket is
    // offset by [0,356.633299,10.5] mm in the rod's own coordinate frame.
    let rows=j_get(data,"instances");
    let r=j_get(tc_one(rows,"id",rod),"transform");
    let a=tc_get(tc_one(rows,"id",inner),"transform/translation");
    let b=tc_get(tc_one(rows,"id",outer),"transform/translation");
    let c=j_get(r,"translation");
    let yaw=f64_mul(cad_f64_frac(vt_num(r,"rotation/z"),180000000),cad_f64_pi());
    let span=f64_from_i64(356633299);
    vt_near(a,"x",vt_num(c,"x"),1000);
    vt_near(a,"y",vt_num(c,"y"),1000);
    vt_near(a,"z",vt_num(c,"z")+55000000,1000);
    vt_near(b,"x",vt_num(c,"x")-f64_to_i64_round(f64_mul(span,f64_sin(yaw))),1000);
    vt_near(b,"y",vt_num(c,"y")+f64_to_i64_round(f64_mul(span,f64_cos(yaw))),1000);
    vt_near(b,"z",vt_num(c,"z")+65500000,1000);
    return 0;
}
fn steer_apply(path,command,sign,handwheel) {
    let r=tc_output(ft_vec_push(tc_project(path,"apply"),command),0);
    tc_fields(r,"{\"ok\":true,\"saved\":true}");
    let data=tc_get(tc_output(ft_vec_push(tc_cmd("--dump"),path),0),"items/0/data");
    ft_le(cg_abs(steer_at(data,"mate-1088")-sign*32000000),4,"left shaft");
    ft_le(cg_abs(steer_at(data,"mate-1097")-sign*32000000),4,"right shaft");
    if handwheel {
        ft_le(cg_abs(steer_at(data,"mate-149")-sign*480000000),75,"handwheel reduction");
    }
    let inner="mate-73";let outer="mate-78";
    if sign<0 {inner="mate-78";outer="mate-73";}
    ft_le(cg_abs(steer_at(data,inner)-sign*32000000),5,"inside CAD wheel angle");
    ft_le(cg_abs(steer_at(data,outer)-sign*24636810),5,"outside CAD wheel angle");
    steer_check_studs(data,"inst-72","inst-1091","inst-1093");
    steer_check_studs(data,"inst-77","inst-1100","inst-1102");
    return 0;
}
fn test_opencar_cad_steering_drive_and_back_drive() {
    let source=tc_opencar("Rolling-Chassis.pcad.ir");if !source {return 0;}
    let path=tc_copy_file(source,tc_path("steer.pcad.ir"));
    steer_apply(path,"{\"save\":true,\"ops\":[{\"op\":\"drive_mate\",\"mate\":\"Crank_FL\",\"angle\":32}]}",1,0);
    steer_apply(path,"{\"save\":true,\"ops\":[{\"op\":\"drive_mate\",\"mate\":\"SteerRight\",\"angle\":-32}]}",-1,0);
    return 0;
}

fn test_opencar_driver_can_steer_and_back_drive_the_bench() {
    let source=tc_opencar("Steering.pcad.ir");if !source {return 0;}
    let path=tc_copy_file(source,tc_path("bench.pcad.ir"));
    steer_apply(path,"{\"save\":true,\"ops\":[{\"op\":\"drive_mate\",\"mate\":\"Handwheel\",\"angle\":480}]}",1,1);
    steer_apply(path,"{\"save\":true,\"ops\":[{\"op\":\"drive_mate\",\"mate\":\"SteerRight\",\"angle\":-32}]}",-1,1);
    return 0;
}
