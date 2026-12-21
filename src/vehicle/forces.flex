import "stabilizer.flex";
import "drive-input.flex";

global VEH_END_RATE=4000000;
global VEH_END_DAMPING=12000;

// Each key stores seconds, steering crank angle, rear axle torque, total
// brake torque and four independent post heights. Interpolate with a quintic
// whose first two derivatives vanish at both ends.
fn veh_ramp(t,dt,out) {
    let u=f64_div(t,dt);let back=veh_one_minus(u);
    let poly=veh_muladd(u,veh_muladd(u,f64_from_i64(6),f64_from_i64(-15)),f64_from_i64(10));
    let f=f64_mul(u,back);let grad=f64_mul(f64_from_i64(30),veh_sq(f));
    let curve=f64_mul(f64_mul(f64_from_i64(60),f),f64_sub(back,u));
    return veh_put3(out,f64_mul(cad_f64_pow3(u),poly),f64_div(grad,dt),f64_div(curve,veh_sq(dt)));
}
fn veh_inputs(v,t,out) {
    if load64(v+VE_DRIVER) {return veh_drive_input(load64(v+VE_DRIVER),t,out);}
    let a=load64(v+VE_KEYS);let n=load64(v+VE_NKEYS);
    while n>1 && f64_ge(t,load64(a+64)) {a=a+64;n=n-1;}
    let b=a;let mix=0;let rate=0;let accel=0;
    if n>1 && f64_gt(t,load64(a)) {
        b=a+64;
        let ramp=veh_ramp(f64_sub(t,load64(a)),f64_sub(load64(b),load64(a)),m_take(24));
        mix=load64(ramp);rate=load64(ramp+8);accel=load64(ramp+16);
    }
    let i=1;
    while i<8 {
        let start=load64(a+i*8);let diff=f64_sub(load64(b+i*8),start);
        let val=veh_muladd(diff,mix,start);
        if i==1 {veh_put3(out,val,f64_mul(diff,rate),f64_mul(diff,accel));}
        else {
            store64(out+(i+1)*8,val);
            if i>=4 {store64(out+(i+5)*8,f64_mul(diff,rate));}
        }
        i=i+1;
    }
    if load64(v+VE_NPOSTS) {
        let ramp=m_take(24);let dt=cad_f64_frac(240,1000);
        let post=load64(v+VE_POSTS);let j=0;
        while j<load64(v+VE_NPOSTS) && f64_ge(t,load64(post)) {
            let at=load64(post+8)*8;let amount=cad_f64_frac(load64(post+16),1000);
            let elapsed=f64_sub(t,load64(post));
            if f64_lt(elapsed,dt) {
                veh_ramp(elapsed,dt,ramp);
                veh_acc(out+72+at,f64_mul(amount,load64(ramp+8)));
                amount=f64_mul(amount,load64(ramp));
            }
            veh_acc(out+40+at,amount);post=post+24;j=j+1;
        }
    }
    return out;
}

fn veh_damping(a,speed) {
    let n=load64(a+VA_DAMPER_N);
    if n>0 {
        let row=load64(a+VA_DAMPER_MAP);
        if f64_le(speed,load64(row)) {return load64(row+8);}
        while n>1 && f64_gt(speed,load64(row+16)) {n=n-1;row=row+16;}
        if n==1 {return load64(row+8);}
        let u=f64_div(f64_sub(speed,load64(row)),f64_sub(load64(row+16),load64(row)));
        return veh_muladd(u,f64_sub(load64(row+24),load64(row+8)),load64(row+8));
    }
    let c=load64(a+VA_BUMP_C);
    if f64_lt(speed,0) {c=load64(a+VA_REBOUND_C);}
    return f64_mul(c,speed);
}

// Positive damper stroke shortens the cartridge. Contact stops are unilateral.
// A finite stroke is independent of the elastomer engagement gap. Crossing
// the metal limit always records a violation, even if a penalty arrests it.
fn veh_end_deflection(a,stroke) {
    let end=load64(a+VA_STROKE);
    if f64_gt(load64(a+VA_SOLID),0) {
        let length=f64_sub(load64(a+VA_COIL_TOP),load64(a+VA_COIL_BOTTOM));
        end=cad_f64_min(end,f64_sub(length,load64(a+VA_SOLID)));
    }
    return f64_sub(stroke,cad_f64_clamp(stroke,cad_f64_neg(load64(a+VA_DROOP)),end));
}
fn veh_suspension(v,a,i,g,s,rel_speed,out) {
    let q=load64(s+VS_TRAVEL+i*8);let stroke=load64(g+VG_STROKE);
    let mr=load64(g+VC_MR);let vel=f64_mul(mr,rel_speed);
    let spring=cad_f64_max(0,veh_muladd(load64(a+VA_SPRING),stroke,load64(a+VA_PRELOAD)));
    let damper=veh_damping(a,vel);
    let rubber=cad_f64_max(0,f64_sub(stroke,load64(a+VA_BUMP_GAP)));
    let stop=f64_mul(veh_sq(rubber),load64(a+VA_STOP_K));
    let end=veh_end_deflection(a,stroke);
    let loss=f64_mul(damper,vel);
    if f64_ne(end,0) {
        // Compliant metal-stop penalty. No attractive contact on unloading.
        stop=veh_muladd(f64_from_i64(VEH_END_RATE),end,stop);
        if f64_gt(f64_mul(vel,end),0) {
            let extra=f64_mul(f64_from_i64(VEH_END_DAMPING),vel);
            stop=f64_add(stop,extra);loss=veh_muladd(extra,vel,loss);
        }
    }
    veh_acc(out+VS_DAMPER_J,loss);
    store64(g+VC_SPRING,spring);store64(g+VC_DAMPER,damper);store64(g+VC_STOP,stop);
    store64(g+VC_SPEED,vel);
    let support=f64_mul(mr,f64_add(spring,f64_add(damper,stop)));
    if load64(a+VA_LEVER_I) {
        return f64_add(support,veh_bar_support(a,i,g,s,rel_speed,out));
    }

    // Equivalent wheel-rate mode. At a linkage toggle the rigid eye can no longer reach the seat.
    // The remaining length error loads the joint stack. Ramp damping in
    // over the first millimetre on approach so there is no force jump.
    let gap=load64(g+VC_BAR_ERROR);let link=f64_mul(load64(a+VA_LINK_K),gap);
    if f64_ne(gap,0) {
        let rate=f64_mul(load64(g+VC_LINK_J),rel_speed);
        if f64_gt(f64_mul(rate,gap),0) {
            let blend=cad_f64_min(cad_f64_one(),veh_mm(cad_f64_abs(gap)));
            let diss=f64_mul(blend,f64_mul(load64(a+VA_LINK_C),rate));
            link=f64_add(link,diss);veh_acc(out+VS_DAMPER_J,f64_mul(diss,rate));
        }
    }
    store64(g+VC_LINK_FORCE,link);
    let bar=f64_mul(load64(a+VA_ARB),f64_sub(q,load64(s+VS_TRAVEL+(i^1)*8)));
    store64(g+VC_ARB,bar);
    return veh_muladd(load64(g+VC_LINK_J),link,f64_add(support,bar));
}

// VS_SPIN is absolute angular speed about the axle. Braking opposes
// rotation relative to the caliper, rolling resistance opposes absolute
// rotation at the road. Saturate a viscous low-speed band to avoid
// discontinuous sign flips when a stopped wheel rocks against the pads.
fn veh_wheel_accel(v,i,a,g,input,spin,tire_moment) {
    let drive=0;let frac=load64(v+VE_BIAS);
    if i>=2 {frac=veh_one_minus(frac);drive=f64_mul(cad_f64_half(),load64(input+24));}
    let inertia=load64(a+VA_SPIN_I);
    let torque=f64_add(drive,tire_moment);
    let resist=f64_mul(f64_mul(load64(v+VE_CRR),load64(a+VA_RADIUS)),load64(g+VC_LOAD));
    let rr_band=f64_div(spin,f64_sqrt(f64_add(veh_sq(spin),cad_f64_frac(1,40))));
    let rolling=f64_mul(resist,rr_band);
    torque=f64_sub(torque,rolling);
    let max_brake=cad_f64_max(0,f64_mul(f64_mul(frac,cad_f64_half()),load64(input+32)));
    let demand=f64_mul(f64_mul(inertia,f64_from_i64(1100)),load64(g+VC_BEARING_SPEED));
    let brake=cad_f64_clamp(demand,cad_f64_neg(max_brake),max_brake);
    store64(g+VC_BRAKE_CAP,max_brake);
    if load64(v+VE_LOCKING) {
        // Keep the selected sliding direction throughout a trial. Locate
        // a zero relative speed as an event before reversing the torque.
        // For a held rotor, solve for the reaction after the coupled solve.
        brake=veh_side(load64(v+VE_BACKWARD)>>i,max_brake);
        if load64(v+VE_STICK)&(1<<i) {brake=0;}
        store64(g+VC_BRAKE_FREE,torque);
    }
    store64(g+VC_DRIVE,drive);store64(g+VC_BRAKE,brake);store64(g+VC_ROLLING,rolling);
    return f64_div(f64_sub(torque,brake),inertia);
}

// A spring and damper in series with rolling creep. For elastic tread
// displacement e, tangential force F = k*e + c*e' and, before sliding,
// e' = slip_velocity - |speed|*F/C. This gives a finite force at rest,
// and the specified steady slip stiffness C while rolling. Use the actual
// friction-limited force below to update e so it cannot wind up on ice.
fn veh_tread_demand(elastic,damping,velocity,speed,stiffness) {
    if !f64_gt(stiffness,0) {return 0;}
    let denom=veh_muladd(damping,f64_div(speed,stiffness),cad_f64_one());
    return f64_div(veh_muladd(damping,velocity,elastic),denom);
}

// A split surface stays fixed in world coordinates as the vehicle
// slides or yaws across it. Each shear point on a straddling tire has
// its own grip limit. Smooth the boundary across the requested width.
fn veh_surface_mu(v,y) {
    let width=load64(v+VE_MU_WIDTH);
    if !width {return load64(v+VE_MU);}
    let u=f64_add(cad_f64_half(),f64_div(f64_sub(y,load64(v+VE_MU_CENTER)),width));
    let right=load64(v+VE_MU_RIGHT);let left=load64(v+VE_MU_LEFT);
    if f64_le(u,0) {return right;}
    if f64_ge(u,cad_f64_one()) {return left;}
    let blend=f64_mul(veh_sq(u),f64_sub(f64_from_i64(3),f64_add(u,u)));
    return veh_muladd(blend,f64_sub(left,right),right);
}

// A rectangular finite-width patch uses a two-by-two Gauss rule. Each
// point carries a quarter of the pressure and has its own saturating shear
// state. Use whole-tire coefficients here, then average the forces, moment,
// losses and stored energies with the same weights. Width zero recovers
// the single shear point for existing profiles.
fn veh_shear(v,a,g,i,s,out,vx,vy,u,rolling,turn,load,forward,left) {
    let count=1;let weight=cad_f64_one();
    let dx=0;let dy=0;let split=0;let speed=cad_f64_abs(u);
    if f64_gt(load64(a+VA_PATCH_WIDTH),0) {
        count=4;weight=cad_f64_frac(1,4);
        let spacing=f64_div(cad_f64_half(),f64_sqrt(f64_from_i64(3)));
        dx=f64_mul(spacing,load64(g+VC_PATCH_LENGTH));
        dy=f64_mul(spacing,load64(a+VA_PATCH_WIDTH));
        // Trailing tread has had longer to develop side force. Give the
        // rear row more steady cornering stiffness, preserving their sum.
        // On saturation both rows share the same pressure limit. Reversing
        // swaps which row leads. Blend the two rows over the last
        // 0.1 m/s so roundoff cannot flip the reported trail at rest.
        if f64_gt(speed,0) {
            split=f64_div(load64(a+VA_TRAIL),spacing);
            if f64_lt(speed,cad_f64_frac(1,10)) {
                let f=f64_mul(f64_from_i64(10),speed);
                let blend=f64_mul(veh_sq(f),f64_sub(f64_from_i64(3),f64_mul(cad_f64_two(),f)));
                split=f64_mul(split,blend);
            }
            if f64_lt(u,0) {split=cad_f64_neg(split);}
        }
    }
    store64(g+VC_TRAIL,f64_mul(dx,split));store64(g+VC_TURN_RATE,turn);
    let damp=load64(a+VA_TREAD_C);let kx=load64(a+VA_TREAD_KX);let ky=load64(a+VA_TREAD_KY);
    let fx=0;let fy=0;let mz=0;let loss=0;let mean_x=0;let mean_y=0;let mean_mu=0;
    let j=0;
    while j<count {
        let x=dx;let y=dy;let scale=split;
        if j&1 {x=cad_f64_neg(dx);scale=cad_f64_neg(split);}
        if j&2 {y=cad_f64_neg(dy);}
        let at=i*8+j*32;
        let tx=load64(s+VS_TREAD_X+at);let ty=load64(s+VS_TREAD_Y+at);
        let ex=f64_mul(kx,tx);let ey=f64_mul(ky,ty);
        let ux=veh_muladd(turn,y,vx);let uy=f64_sub(vy,f64_mul(turn,x));
        let cx=load64(a+VA_SLIP_K);let cy=f64_mul(load64(a+VA_CORNER_K),veh_one_minus(scale));
        let px=veh_tread_demand(ex,damp,ux,rolling,cx);
        let py=veh_tread_demand(ey,damp,uy,speed,cy);
        let mu=load64(v+VE_MU);
        if load64(v+VE_MU_WIDTH) {
            let offset=veh_pair(x,load64(forward+8),y,load64(left+8));
            mu=veh_surface_mu(v,f64_add(load64(g+VC_HUB_POS+8),offset));
        }
        let grip=f64_mul(mu,load);mean_mu=f64_add(mean_mu,mu);
        let demand=f64_sqrt(veh_norm_sq(px,py));
        if f64_gt(demand,f64_mul(cad_f64_half(),grip)) {
            let z=f64_div(grip,f64_mul(cad_f64_two(),demand));
            let ratio=f64_mul(z,f64_sub(cad_f64_two(),z));
            px=f64_mul(px,ratio);py=f64_mul(py,ratio);
        }
        let rx=f64_div(f64_sub(px,ex),damp);let ry=f64_div(f64_sub(py,ey),damp);
        store64(out+VS_TREAD_X+at,rx);store64(out+VS_TREAD_Y+at,ry);
        mean_x=f64_add(mean_x,tx);mean_y=f64_add(mean_y,ty);
        fx=f64_add(fx,px);fy=f64_add(fy,py);mz=f64_add(mz,veh_dif(x,py,y,px));
        loss=f64_add(loss,f64_sub(veh_pair(px,ux,py,uy),veh_pair(ex,rx,ey,ry)));
        j=j+1;
    }
    store64(g+VC_MU,f64_mul(mean_mu,weight));
    store64(g+VC_FX,f64_mul(fx,weight));store64(g+VC_FY,f64_mul(fy,weight));
    store64(g+VC_TIRE_MZ,f64_mul(mz,weight));
    store64(g+VC_TREAD_X,f64_mul(mean_x,weight));store64(g+VC_TREAD_Y,f64_mul(mean_y,weight));
    return f64_mul(loss,weight);
}

// Compliant normal contact, with no tensile force or grip in free flight.
// The published tire radius is the loaded rolling datum at nominal trim.
// The tread has that datum plus the static radial deflection when unloaded.
// Longitudinal and cornering demands share one smooth friction envelope.
fn veh_tire(v,i,g,hpos,hvel,R,axis,spin,carrier,input,patch,s,out) {
    let a=veh_axle(v,i);let radius=load64(a+VA_RADIUS);
    m_copy(g+VC_HUB_POS,hpos,24);
    let post_speed=load64(input+72+i*8);
    if !veh_contact(v,a,i,g,input,hpos) {return 0;}
    let normal=g+VC_NORMAL;
    let gain=load64(g+VC_PATCH_GAIN);
    let defl=load64(g+VC_DEFL);
    let rate=f64_mul(gain,f64_sub(f64_mul(post_speed,load64(normal+16)),veh_dot(normal,hvel)));
    let load=0;
    // Integrate an airborne segment up to touchdown from its free side.
    // The final RK stage must not apply a landing force before contact.
    if f64_gt(defl,0) && !(load64(v+VE_FREE_TIRES)&(1<<i)) {
        let radial=veh_pair(load64(a+VA_TIRE_K),defl,load64(a+VA_TIRE_C),rate);
        load=cad_f64_max(0,f64_mul(radial,gain));
    }
    let spindle=veh_rotate(R,axis);
    let tangent_axis=veh_cross(spindle,normal);let projection=veh_length(tangent_axis);
    if !f64_gt(projection,cad_f64_frac(1,10)) {return cg_fail("Tire axis too close to the road normal");}
    let forward=veh_scale(tangent_axis,f64_div(cad_f64_one(),projection));let left=veh_cross(normal,forward);
    m_copy(patch,veh_scale(veh_unrotate(R,normal),cad_f64_neg(radius)),24);
    // Perpendicular carrier rotation (roll, camber and steer) contributes
    // to lateral scrub at the contact patch. Spin is accounted for below.
    let carrier_spin=veh_dot(carrier,axis);
    store64(g+VC_BEARING_SPEED,f64_sub(spin,carrier_spin));
    let precession=veh_sub(carrier,veh_scale(axis,carrier_spin));
    let contact_v=veh_add(hvel,veh_rotate(R,veh_cross(precession,patch)));
    let relative=veh_sub(contact_v,veh_xyz(0,0,post_speed));
    let u=veh_dot(relative,forward);let w=veh_dot(relative,left);
    let tread=f64_mul(f64_mul(radius,projection),spin);
    let speed=cad_f64_abs(u);let rolling=cad_f64_max(speed,cad_f64_abs(tread));
    let vx=f64_sub(tread,u);let vy=cad_f64_neg(w);
    // Camber creates a lateral creep demand per metre rolled. No camber
    // thrust at standstill, even with one post held above the others.
    let cy=load64(a+VA_CORNER_K);
    if f64_gt(cy,0) {
        let drift=f64_mul(load64(a+VA_CAMBER_K),veh_dot(spindle,normal));
        vy=f64_sub(vy,f64_mul(speed,f64_div(drift,cy)));
    }
    let turn=veh_dot(normal,veh_rotate(R,veh_add(precession,veh_scale(axis,spin))));
    let loss=veh_shear(v,a,g,i,s,out,vx,vy,u,rolling,turn,load,forward,left);
    let fx=load64(g+VC_FX);let fy=load64(g+VC_FY);
    // The speed floor here only keeps the displayed slip metrics bounded.
    let epsilon=cad_f64_frac(1,10);
    let slip=f64_div(vx,cad_f64_max(epsilon,rolling));
    let tangent=f64_div(w,cad_f64_max(epsilon,speed));
    store64(g+VC_LOAD,load);
    store64(g+VC_SLIP,slip);store64(g+VC_SLIP_ANGLE,f64_atan(tangent));
    store64(g+VC_DZ,f64_sub(load64(g+VG_HUB+16),radius));
    m_copy(g+VC_HUB_V,hvel,24);
    let world=veh_add(veh_scale(normal,load),veh_add(veh_scale(forward,fx),veh_scale(left,fy)));
    let radial_damping=f64_sub(f64_div(load,gain),f64_mul(load64(a+VA_TIRE_K),defl));
    veh_acc(out+VS_TIRE_J,veh_muladd(radial_damping,rate,loss));
    veh_acc(out+VS_POST_J,f64_mul(post_speed,load64(world+16)));
    veh_acc(out+VS_CAMBER_J,f64_mul(fy,f64_add(vy,w)));
    return veh_unrotate(R,world);
}
