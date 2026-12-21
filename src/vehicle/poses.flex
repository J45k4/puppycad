import "bindings.flex";

// All solver geometry is in metres. Convert once at the CAD boundary.
// Round the matrix first, then locate its pivot exactly in nanometres.
fn veh_map(R,from,to) {
    let pose=ca_identity();let j=0;
    while j<9 {
        store64(pose+j*8,f64_to_i64_round(f64_mul(load64(R+j*8),f64_from_i64(1000000))));
        j=j+1;
    }
    return veh_locate(pose,from,veh_nm3(to));
}
fn veh_locate(pose,from,q) {
    let p=ca_point(pose,veh_nm3(from));
    let j=0;
    while j<24 {
        store64(pose+72+j,load64(pose+72+j)+load64(q+j)-load64(p+j));
        j=j+8;
    }
    return pose;
}
fn veh_turn(roll,pitch,yaw,pivot) {return veh_map(veh_rotation(roll,pitch,yaw),pivot,pivot);}
fn veh_translation(p) {let pose=ca_identity();m_copy(pose+72,veh_nm3(p),24);return pose;}

// Rotate the full spoke and rim assembly about the installed column,
// independently of the crank lag. Keep the hub at its exact rest datum.
fn veh_handwheel_map(frame,angle) {
    if !angle {return ca_identity();}
    let spin=veh_turn(0,0,angle,veh_xyz(0,0,0));
    let delta=ca_product(ca_product(frame,spin),ca_inverse(frame));
    return veh_locate(delta,veh_point_m(frame+72),frame+72);
}

fn veh_axial(upper,top,height,stroke) {
    let R=veh_rotation(0,0,0);
    store64(R+64,cad_f64_max(cad_f64_frac(1,100),veh_one_minus(f64_div(stroke,height))));
    let point=veh_xyz(0,0,top);
    return ca_product(upper,veh_map(R,point,point));
}
fn veh_map_front(v,a,i,g,table,arm,lean) {
    let pivot=veh_mirror(i,a+VA_PIVOT);let ball=veh_mirror(i,a+VA_LOWER);
    let cmd=load64(veh_crank(v,load64(v+VE_STATE)));
    let steer=veh_steer_angle(g);
    store64(table+VR_ARM*8,veh_turn(arm,0,0,pivot));
    let lower=veh_map(veh_rotation(lean,0,0),ball,g+VG_LOWER);
    store64(table+VR_LOWER*8,lower);
    let upright=ca_product(lower,veh_turn(0,0,steer,ball));
    store64(table+VR_UPRIGHT*8,upright);
    let angle=load64(load64(v+VE_STATE)+VS_ROT+i*8);
    store64(table+VR_WHEEL*8,ca_product(upright,veh_turn(0,angle,0,veh_mirror(i,a+VA_X))));
    store64(table+VR_CRANK*8,veh_turn(0,0,cmd,veh_mirror(i,a+VA_CRANK)));
    if !i && load64(v+VE_HANDWHEEL) {
        store64(table+VR_HANDWHEEL*8,veh_handwheel_map(load64(v+VE_HANDWHEEL),veh_handwheel(v)));
    }
    if !i && load64(v+VE_EPS_COLUMN) {
        let hand=veh_handwheel(v);let shaft=hand;
        if load64(v+VE_EPS) {shaft=load64(load64(v+VE_STATE)+VS_COLUMN);}
        let rotor=f64_mul(load64(v+VE_EPS_RATIO),shaft);
        store64(table+VR_EPS_INPUT*8,veh_handwheel_map(load64(v+VE_EPS_INPUT),hand));
        store64(table+VR_EPS_COLUMN*8,veh_handwheel_map(load64(v+VE_EPS_COLUMN),shaft));
        store64(table+VR_EPS_ROTOR*8,veh_handwheel_map(load64(v+VE_EPS_ROTOR),rotor));
    }
    let inner=veh_mirror(i,veh_add(a+VA_CRANK,a+VA_CRANK_ARM));
    let axis=veh_mirror(i,a+VA_TIE);
    let R=veh_align(axis,veh_sub(g+VG_OUTER,g+VG_INNER));if !R {return 0;}
    store64(table+VR_TIE*8,veh_map(R,inner,g+VG_INNER));
    return 1;
}
fn veh_map_rear(v,a,i,g,table,arm,lean) {
    let foot=veh_mirror(i,a+VA_LOWER);let pivot=veh_mirror(i,a+VA_PIVOT);
    let swing=veh_turn(0,arm,0,pivot);
    store64(table+VR_ARM*8,swing);store64(table+VR_UPRIGHT*8,swing);
    store64(table+VR_LOWER*8,veh_map(veh_rotation(0,lean,0),foot,g+VG_LOWER));
    let angle=f64_add(arm,load64(load64(v+VE_STATE)+VS_ROT+i*8));
    let hub=veh_mirror(i,a+VA_X);let roll=veh_rotation(0,angle,0);
    store64(table+VR_WHEEL*8,veh_map(roll,hub,g+VG_HUB));
    let inboard=veh_xyz(load64(a+VA_X),veh_side(i,load64(a+VA_CV_IN)),load64(a+VA_RADIUS));
    let outboard=veh_xyz(load64(g+VG_HUB),veh_side(i,load64(a+VA_CV_OUT)),load64(g+VG_HUB+16));
    let shaft=veh_sub(outboard,inboard);let span=f64_sub(load64(a+VA_CV_OUT),load64(a+VA_CV_IN));
    let R=veh_align(veh_xyz(0,veh_side(i,span),0),shaft);if !R {return 0;}
    let plunge=f64_div(veh_length(shaft),span);
    let j=0;
    while j<3 {store64(R+j*24+8,f64_mul(load64(R+j*24+8),plunge));j=j+1;}
    let output=veh_map(roll,inboard,inboard);
    store64(table+VR_OUTPUT*8,output);store64(table+VR_SHAFT*8,ca_product(veh_map(R,inboard,inboard),output));
    return 1;
}
fn veh_corner_maps(v,i,table) {
    let g=veh_corner(v,i);let a=veh_axle(v,i);
    let arm=f64_atan2(load64(g+VG_ARM_S),load64(g+VG_ARM_C));
    let lean=f64_atan2(load64(g+VG_STRUT_S),load64(g+VG_STRUT_C));
    let top=veh_mirror(i,a+VA_TOP);let upper=0;
    if i<2 {
        if !veh_map_front(v,a,i,g,table,arm,lean) {return 0;}
        upper=veh_turn(lean,0,0,top);
    }else {
        if !veh_map_rear(v,a,i,g,table,arm,lean) {return 0;}
        upper=veh_turn(0,lean,0,top);
    }
    store64(table+VR_BODY*8,ca_identity());
    store64(table+VR_TIRE*8,load64(table+VR_WHEEL*8));
    store64(table+VR_UPPER*8,upper);
    let stroke=load64(g+VG_STROKE);
    let spring=load64(a+VA_COIL_TOP);let boot=load64(a+VA_BOOT_TOP);
    let gap=veh_coil_gap(a,stroke);let coil_top=upper;
    if f64_gt(gap,0) {coil_top=ca_product(upper,veh_translation(veh_xyz(0,0,cad_f64_neg(gap))));}
    store64(table+VR_COIL*8,veh_axial(coil_top,spring,f64_sub(spring,load64(a+VA_COIL_BOTTOM)),f64_add(stroke,gap)));
    store64(table+VR_BOOT*8,veh_axial(upper,boot,f64_sub(boot,load64(a+VA_BOOT_BOTTOM)),stroke));
    store64(table+VR_STOP*8,veh_axial(upper,spring,load64(a+VA_STOP_LENGTH),cad_f64_max(0,f64_sub(stroke,load64(a+VA_BUMP_GAP)))));
    if load64(a+VA_HAS_BAR) {
        let axis=veh_mirror(i,a+VA_BAR);let eye=veh_mirror(i,a+VA_EYE);
        let link=veh_mirror(i,a+VA_LINK);
        let R=veh_align(veh_sub(link,eye),veh_sub(g+VC_LINK_POS,g+VC_EYE_POS));if !R {return 0;}
        store64(table+VR_EYE*8,veh_turn(0,load64(g+VC_BAR_ANGLE),0,axis));
        store64(table+VR_LINK*8,veh_map(R,eye,g+VC_EYE_POS));
        // The bar mesh twists between its endpoints in the renderer.
        store64(table+VR_BAR*8,ca_identity());
    }
    return 1;
}

// Camera follows position and heading, leaving heave, pitch and roll visible.
// On a flat split surface the road heading remains fixed, so the yaw and
// the moving tire footprints are visible against the grip boundary.
// Detailed strut assemblies use their fixed upper mount as datum.
fn veh_body_pose(v,follow) {
    if load64(v+VE_SECTION) {return veh_translation(veh_scale(v+VE_ORIGIN,f64_from_i64(-1)));}
    if follow==2 {return ca_identity();}
    let s=load64(v+VE_STATE);let pos=s+VS_POS;let yaw=load64(s+VS_EULER+16);
    if follow {
        if !load64(v+VE_ROAD_VIEW) {yaw=0;}
        pos=veh_xyz(0,0,load64(pos+16));
    }
    let R=veh_rotation(load64(s+VS_EULER),load64(s+VS_EULER+8),yaw);
    return veh_map(R,v+VE_CG,veh_add(v+VE_CG,pos));
}
fn veh_maps(v,follow) {
    let all=veh_zero(4*VR_COUNT*8);let body=veh_body_pose(v,follow);
    let shift=veh_translation(v+VE_ORIGIN);let i=0;
    while i<4 {
        let table=all+i*VR_COUNT*8;
        if !veh_corner_maps(v,i,table) {return 0;}
        let j=1;
        while j<VR_COUNT {
            let at=table+j*8;let transform=load64(at);
            if transform {
                if load64(v+VE_SECTION) {transform=ca_product(transform,shift);}
                let delta=ca_product(body,transform);
                // Composing body, camber, steer and spin in fixed point
                // introduces micron-scale pivot drift. Locate both tire and
                // rim on the same solved hub after the final quantization.
                if (j==VR_WHEEL || j==VR_TIRE) && !load64(v+VE_SECTION) {
                    let g=veh_corner(v,i);let hub=veh_nm3(g+VC_HUB_POS);
                    if follow {hub=ca_point(body,veh_nm3(g+VG_HUB));}
                    veh_locate(delta,veh_mirror(i,veh_axle(v,i)+VA_X),hub);
                }
                store64(at,delta);
            }
            j=j+1;
        }
        i=i+1;
    }
    return all;
}
fn veh_delta(all,b) {return load64(all+(load64(b+VB_CORNER)*VR_COUNT+load64(b+VB_ROLE))*8);}
fn veh_poses(v,all) {
    let n=load64(v+VE_COUNT);let out=m_take(n*96);let j=0;
    while j<n {
        let b=veh_binding(v,j);let delta=veh_delta(all,b);
        if !delta {return cg_fail("No transform for bound vehicle instance");}
        m_copy(out+j*96,ca_product(delta,load64(b+VB_REST)),96);
        j=j+1;
    }
    return out;
}
