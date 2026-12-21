import "scene.flex";

// The production and HUD viewers share one mesh evaluation path. These
// deformations only affect display. Tire forces come from veh_tire. Bar
// ends use the simulated angles, or geometric closure in equivalent mode.
fn veh_mesh_value(p) {return gpu_f32_unpack(bytes_load32(p));}
fn veh_mesh_put(p,value) {return bytes_store32(p,gpu_f32_pack(value));}

fn veh_mesh_bar(maps,i,src,dst,first,count) {
    // The forged arms rotate with the end bearings. The circular crossbar
    // connects their end rings, allowing different left and right angles.
    let j=first;let stop=first+count;
    while j<stop {
        let start=j;let side=bytes_load32(src+j*28+4)>>31;
        j=j+1;
        while j<stop && (bytes_load32(src+j*28+4)>>31)==side {j=j+1;}
        let delta=load64(maps+((i+side)*VR_COUNT+VR_EYE)*8);
        puppy_motion_xform_verts(src,dst,start,j-start,delta);
    }
    return 1;
}

// Move the centreline of each turn. The wire's round section and the
// ground ends should retain their thickness as the active pitch changes.
fn veh_coil_weights(v,i,src,first,count,weights) {
    let a=veh_axle(v,i);let origin=v+VE_ORIGIN;
    let cx=f64_sub(load64(a+VA_TOP),load64(origin));
    let cy=f64_sub(veh_side(i,load64(a+VA_TOP+8)),load64(origin+8));
    let lo=f64_sub(f64_add(load64(a+VA_COIL_BOTTOM),load64(a+VA_END_MM)),load64(origin+16));
    let hi=f64_sub(f64_sub(load64(a+VA_COIL_TOP),load64(a+VA_END_MM)),load64(origin+16));
    let turns=load64(a+VA_ACTIVE);let inactive=load64(a+VA_END_TURNS);
    let factor=f64_div(turns,f64_sub(hi,lo));let tau=f64_mul(cad_f64_two(),cad_f64_pi());
    let j=first;let stop=first+count;
    while j<stop {
        let p=src+j*28;let z=veh_mesh_value(p+8);
        let x=veh_side(i,f64_sub(veh_mesh_value(p),cx));let y=veh_side(i,f64_sub(veh_mesh_value(p+4),cy));
        let phase=f64_div(f64_atan2(y,x),tau);
        let approx=veh_muladd(f64_sub(z,lo),factor,inactive);
        let whole=f64_from_i64(f64_to_i64_round(f64_sub(approx,phase)));
        let u=f64_div(f64_sub(f64_add(whole,phase),inactive),turns);
        let fraction=veh_one_minus(cad_f64_clamp(u,0,cad_f64_one()));
        if f64_le(z,lo) {fraction=cad_f64_one();}
        if f64_ge(z,hi) {fraction=0;}
        store64(weights+(j-first)*8,fraction);j=j+1;
    }
    return weights;
}
fn veh_mesh_coil(v,maps,i,src,dst,first,count) {
    let a=veh_axle(v,i);let stroke=load64(veh_corner(v,i)+VG_STROKE);
    let gap=veh_coil_gap(a,stroke);let compressed=f64_add(stroke,gap);
    let weights=veh_coil_weights(v,i,src,first,count,m_take(count*8));
    bytes_copy(dst+first*28,src+first*28,count*28);
    let j=0;
    while j<count {
        let p=dst+(first+j)*28+8;
        veh_mesh_put(p,veh_muladd(compressed,load64(weights+j*8),f64_sub(veh_mesh_value(p),gap)));
        j=j+1;
    }
    let upper=load64(maps+(i*VR_COUNT+VR_UPPER)*8);
    return puppy_motion_xform_verts(dst,dst,first,count,upper);
}

// Keep the rim rigid. Only tread near the normal contact patch relaxes or
// compresses relative to the nominal, statically loaded CAD radius.
fn veh_mesh_tread(v,maps,i,dst,first,count) {
    let a=veh_axle(v,i);let g=veh_corner(v,i);let s=load64(v+VE_STATE);
    let hub=veh_installed(load64(maps+VR_BODY*8),g+VG_HUB);
    let normal=veh_unrotate(veh_rotation(0,0,load64(s+VS_EULER+16)),g+VC_NORMAL);
    let nx=load64(normal);let ny=load64(normal+8);let nz=load64(normal+16);
    let base=veh_dot(normal,hub);let radius=load64(a+VA_RADIUS);
    let pad=f64_sub(f64_div(load64(a+VA_REST_LOAD),load64(a+VA_TIRE_K)),load64(g+VC_DEFL));
    let reach=f64_add(radius,pad);let band=f64_mul(radius,cad_f64_frac(24,100));
    let start=f64_sub(radius,band);
    let j=first;let stop=first+count;
    while j<stop {
        let p=dst+j*28;let x=veh_mesh_value(p);let y=veh_mesh_value(p+4);let z=veh_mesh_value(p+8);
        let depth=f64_sub(base,veh_muladd(nz,z,veh_pair(nx,x,ny,y)));
        if f64_gt(depth,start) {
            let f=cad_f64_min(cad_f64_one(),f64_div(f64_sub(depth,start),band));
            let correction=cad_f64_max(f64_sub(depth,reach),cad_f64_neg(f64_mul(pad,veh_sq(f))));
            veh_mesh_put(p,veh_muladd(correction,nx,x));veh_mesh_put(p+4,veh_muladd(correction,ny,y));
            veh_mesh_put(p+8,veh_muladd(correction,nz,z));
        }
        j=j+1;
    }
    return 1;
}
fn veh_mesh_flexible(role) {return role==VR_BAR || role==VR_COIL || role==VR_TIRE;}
fn veh_mesh_part(v,maps,b,src,dst,first,count) {
    let role=load64(b+VB_ROLE);let i=load64(b+VB_CORNER);
    if role==VR_BAR {return veh_mesh_bar(maps,i,src,dst,first,count);}
    if role==VR_COIL && f64_gt(load64(veh_axle(v,i)+VA_ACTIVE),0) {
        return veh_mesh_coil(v,maps,i,src,dst,first,count);
    }
    puppy_motion_xform_verts(src,dst,first,count,veh_delta(maps,b));
    if role==VR_TIRE {return veh_mesh_tread(v,maps,i,dst,first,count);}
    return 1;
}
