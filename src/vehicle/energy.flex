import "forces.flex";

// Track accumulated work through the same four RK stages as the motion.
// Mechanical energy below is independently evaluated from positions and
// velocities. Gravity is relative to trim. Other elastic energies include
// preload, so a held post or added payload doesn't reset the datum.
fn veh_energy(v,s,terms) {
    let mass=load64(v+VE_MASS);let gravity=load64(v+VE_GRAVITY);
    let kin=f64_mul(mass,veh_dot(s+VS_VEL,s+VS_VEL));
    let grav=f64_mul(mass,load64(s+VS_POS+16));let elastic=0;
    if load64(v+VE_GEAR_I) {
        kin=veh_muladd(load64(v+VE_GEAR_I),veh_sq(f64_add(load64(s+VS_ANG+16),load64(s+VS_STEER_RATE))),kin);
        elastic=f64_mul(cad_f64_two(),veh_gear_energy(v,s));
        if load64(v+VE_EPS) {
            kin=f64_add(kin,veh_eps_kinetic_twice(v,s));
            elastic=f64_add(elastic,veh_eps_spring_twice(v,s));
        }
    }
    let i=0;
    let shell=load64(v+VE_SHELL);
    if shell {
        let R=veh_rotation(load64(s+VS_EULER),load64(s+VS_EULER+8),load64(s+VS_EULER+16));
        let omega=s+VS_ANG;let p=shell+VM_OFFSET;
        let u=veh_unrotate(R,s+VS_VEL);
        let delta=f64_sub(load64(shell+VM_MASS),mass);
        kin=veh_muladd(delta,veh_dot(s+VS_VEL,s+VS_VEL),kin);
        kin=veh_muladd(cad_f64_two(),veh_dot(u,veh_cross(omega,p)),kin);
        kin=f64_add(kin,veh_dot(omega,veh_rotate(shell+VM_INERTIA,omega)));
        grav=veh_muladd(load64(shell+VM_MASS),load64(s+VS_POS+16),veh_dot(R+48,p));
    }else {
        while i<3 {kin=veh_muladd(load64(v+VE_INERTIA+i*8),veh_sq(load64(s+VS_ANG+i*8)),kin);i=i+1;}
    }
    i=0;
    while i<4 {
        let a=veh_axle(v,i);let g=veh_corner(v,i);
        let m=load64(a+VA_MASS);
        kin=veh_muladd(m,veh_dot(g+VC_HUB_V,g+VC_HUB_V),kin);
        kin=veh_muladd(load64(a+VA_SPIN_I),veh_sq(load64(s+VS_SPIN+i*8)),kin);
        kin=veh_muladd(load64(a+VA_TRANSVERSE_I),load64(g+VC_TRANSVERSE_W2),kin);
        elastic=veh_muladd(load64(v+VE_STOP_K),veh_sq(load64(g+VC_STOP_OFFSET)),elastic);
        grav=veh_muladd(m,f64_sub(load64(g+VC_HUB_POS+16),load64(a+VA_RADIUS)),grav);
        elastic=f64_add(elastic,f64_div(veh_sq(load64(g+VC_SPRING)),load64(a+VA_SPRING)));
        elastic=veh_muladd(load64(a+VA_TIRE_K),veh_sq(load64(g+VC_DEFL)),elastic);
        let count=1;if f64_gt(load64(a+VA_PATCH_WIDTH),0) {count=4;}
        let j=0;let tread=0;
        while j<count {
            let at=i*8+j*32;
            tread=veh_muladd(load64(a+VA_TREAD_KX),veh_sq(load64(s+VS_TREAD_X+at)),tread);
            tread=veh_muladd(load64(a+VA_TREAD_KY),veh_sq(load64(s+VS_TREAD_Y+at)),tread);
            j=j+1;
        }
        elastic=f64_add(elastic,f64_div(tread,f64_from_i64(count)));
        if load64(a+VA_LEVER_I) {
            kin=f64_add(kin,load64(g+VC_DROP_KIN));
            grav=f64_add(grav,load64(g+VC_DROP_GRAV));
            let speed=f64_add(load64(s+VS_ANG+8),load64(s+VS_BAR_RATE+i*8));
            kin=veh_muladd(load64(a+VA_LEVER_I),veh_sq(speed),kin);
            elastic=veh_muladd(load64(a+VA_AXIAL_K),veh_sq(load64(g+VC_LINK_STRETCH)),elastic);
            if !(i&1) {elastic=veh_muladd(load64(a+VA_TORSION_K),veh_sq(load64(g+VC_TWIST)),elastic);}
        }else if !(i&1) {
            let diff=f64_sub(load64(s+VS_TRAVEL+i*8),load64(s+VS_TRAVEL+(i+1)*8));
            elastic=veh_muladd(load64(a+VA_ARB),veh_sq(diff),elastic);
        }
        let stroke=load64(g+VG_STROKE);
        let rubber=cad_f64_max(0,f64_sub(stroke,load64(a+VA_BUMP_GAP)));
        elastic=veh_muladd(f64_mul(cad_f64_frac(2,3),load64(a+VA_STOP_K)),cad_f64_pow3(rubber),elastic);
        elastic=veh_muladd(f64_from_i64(VEH_END_RATE),veh_sq(veh_end_deflection(a,stroke)),elastic);
        if !load64(a+VA_LEVER_I) {elastic=veh_muladd(load64(a+VA_LINK_K),veh_sq(load64(g+VC_BAR_ERROR)),elastic);}
        i=i+1;
    }
    kin=f64_mul(kin,cad_f64_half());elastic=f64_mul(elastic,cad_f64_half());
    grav=f64_mul(grav,gravity);
    if terms {veh_put3(terms,kin,grav,elastic);}
    return f64_add(kin,f64_add(grav,elastic));
}

fn veh_energy_report(v,s) {
    let terms=m_take(24);let energy=veh_energy(v,s,terms);
    let p=j_object();
    veh_number(p,"kineticJ",load64(terms));veh_number(p,"gravityJ",load64(terms+8));
    veh_number(p,"elasticJ",load64(terms+16));veh_number(p,"mechanicalJ",energy);
    let expected=load64(v+VE_ENERGY_START);veh_number(p,"initialJ",expected);
    veh_number(p,"driveJ",load64(s+VS_DRIVE_J));
    veh_number(p,"steeringJ",load64(s+VS_STEER_J));
    veh_number(p,"postJ",load64(s+VS_POST_J));
    veh_number(p,"camberJ",load64(s+VS_CAMBER_J));
    veh_number(p,"damperAndStopLossJ",load64(s+VS_DAMPER_J));
    veh_number(p,"brakeLossJ",load64(s+VS_BRAKE_J));
    veh_number(p,"dragLossJ",load64(s+VS_DRAG_J));
    veh_number(p,"rollingLossJ",load64(s+VS_ROLL_J));
    veh_number(p,"tireLossJ",load64(s+VS_TIRE_J));
    veh_number(p,"steeringLossJ",load64(s+VS_COLUMN_J));
    veh_number(p,"stabilizerLossJ",load64(s+VS_BAR_J));
    veh_number(p,"impactLossJ",load64(s+VS_IMPACT_J));
    let k=VS_DRIVE_J;
    while k<=VS_IMPACT_J {
        if k<VS_DAMPER_J {expected=f64_add(expected,load64(s+k));}
        else {expected=f64_sub(expected,load64(s+k));}
        k=k+8;
    }
    veh_number(p,"balanceErrorJ",f64_sub(energy,expected));
    return p;
}
