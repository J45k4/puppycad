import "display.flex";

// Each live car has a single immutable vertex buffer. Send the solved
// corner transforms once per frame instead of transforming and uploading
// every instance on every pedal tick. GL 3.3 and GLES 3.0 support this
// layout. Other backends keep the regular vehicle preview path.
global veh_drive_mesh=0;
global veh_drive_material=0;
global veh_drive_gpu_failed=0;

fn veh_drive_shader() {
    let b=m_buffer();
    if load64(puppy_device+64) {m_text(b,"#version 300 es\nprecision highp float;\nprecision highp int;\n");}
    else {m_text(b,"#version 330 core\n");}
    return b;
}
fn veh_drive_vertex() {
    let b=veh_drive_shader();
    m_text(b,"layout(location=0) in vec3 point; layout(location=1) in vec4 color;\n");
    m_text(b,"layout(location=2) in vec3 normal; layout(location=3) in vec2 bindingData;\n");
    m_text(b,"const int roles=");m_text(b,m_int(VR_COUNT));m_text(b,";\n");
    m_text(b,"layout(std140) uniform Drive {mat4 camera; vec4 pan; vec4 eye; vec4 tire[4]; vec4 gap; mat4 pose[4*roles];};\n");
    m_text(b,"out vec3 rgb; out vec3 n; out vec3 delta;\n");
    m_text(b,"void main(){int k=int(bindingData.x); int i=k/roles; int role=k%roles; vec3 p=point;\n");
    // Active coil turns move according to their centreline pitch. A zero
    // weight tag indicates a simple axial map (no active-turn profile).
    m_text(b,"if(role==8 && bindingData.y>0.0){p.z+=(tire[i].w+gap[i])*(bindingData.y-1.0)/65534.0-gap[i]; k-=1;}\n");
    m_text(b,"mat4 m=pose[k]; vec3 w=(m*vec4(p,1.0)).xyz; n=mat3(m)*normal;\n");
    m_text(b,"if(role==5){vec3 t=tire[i].xyz; float d=t.x-w.z; float band=t.y*0.24;\n");
    m_text(b,"float f=clamp(1.0+(d-t.y)/band,0.0,1.0); if(f>0.0)w.z+=max(d-t.y-t.z,-t.z*f*f);}\n");
    m_text(b,"rgb=color.rgb; delta=eye.xyz-w; vec4 clip=camera*vec4(w-pan.xyz,1.0);\n");
    m_text(b,"if(pan.w>0.0){clip.z=pan.w*(2.0*(clip.w-0.001)/(eye.w-0.001)-1.0);clip.w=pan.w;}gl_Position=clip;}\n");
    return m_data(b);
}
fn veh_drive_fragment() {
    let b=veh_drive_shader();
    m_text(b,"in vec3 rgb; in vec3 n; in vec3 delta; out vec4 paint;\n");
    m_text(b,"void main(){vec3 v=normalize(delta); vec3 flatN=cross(dFdy(delta),dFdx(delta));\n");
    m_text(b,"vec3 N=normalize(dot(n,n)>0.01?n:flatN); if(dot(N,v)<0.0) N=-N;\n");
    m_text(b,"vec3 light=vec3(-0.49,-0.43,0.76); float direct=max(0.0,dot(N,light));\n");
    m_text(b,"float rim=1.0-max(0.0,dot(N,v)); float sky=smoothstep(-0.25,0.6,reflect(-v,N).z);\n");
    m_text(b,"float h=max(0.0,dot(N,normalize(light+v))); float spec=h*h;spec*=spec;spec*=spec;spec*=spec;\n");
    m_text(b,"vec3 base=rgb*(0.62+0.22*N.z+0.51*direct);vec3 env=vec3(0.64,0.83,0.98)*sky;\n");
    m_text(b,"paint=vec4(base+env*(0.045+0.19*rim*rim)+0.34*spec*spec,1.0);}\n");
    return m_data(b);
}
fn veh_drive_gpu_close() {
    if veh_drive_mesh {render_mesh_close(veh_drive_mesh);veh_drive_mesh=0;}
    if veh_drive_material {render_material_close(veh_drive_material);veh_drive_material=0;}
    veh_drive_gpu_failed=0;
    return 1;
}

// The extra two unsigned shorts select a pose and the contribution of
// spring compression. The stock position, colour and normal stay intact.
fn veh_drive_vertices(v,dst) {
    let n=puppy_motion_fast_vcount;let src=puppy_motion_fast_base_verts;
    if !src {src=puppy_last_gpu_buf;}
    let j=0;
    while j<n {
        let p=src+j*28;let q=dst+j*32;
        m_copy(q,p,28);bytes_store32(q+28,VR_BODY);j=j+1;
    }
    let i=0;
    while i<puppy_motion_fast_n {
        let rec=puppy_motion_fast_insts+i*160;
        let first=load64(rec);let count=load64(rec+8);
        if first<0 || count<0 || first>n || count>n-first {return 0;}
        let b=veh_binding(v,i);let corner=load64(b+VB_CORNER);let role=load64(b+VB_ROLE);
        if role!=VR_BODY && count {
            let code=corner*VR_COUNT+role;let weights=0;
            if role==VR_COIL && f64_gt(load64(veh_axle(v,corner)+VA_ACTIVE),0) {
                weights=veh_coil_weights(v,corner,src,first,count,m_take(count*8));
            }
            j=first;
            while j<first+count {
                let tag=code;
                if role==VR_BAR {tag=(corner+(bytes_load32(src+j*28+4)>>31))*VR_COUNT+VR_EYE;}
                if weights {
                    let weight=f64_to_i64_round(f64_mul(load64(weights+(j-first)*8),f64_from_i64(65534)));
                    tag=tag|((weight+1)<<16);
                }
                bytes_store32(dst+j*32+28,tag);j=j+1;
            }
        }
        i=i+1;
    }
    return 1;
}
fn veh_drive_gpu_prepare(v) {
    if veh_drive_mesh {return 1;}
    if veh_drive_gpu_failed || render_is_webgpu(puppy_device) || puppy_motion_fast_pcb_count
       || puppy_sec3d_active || puppy_definition || puppy_isolated {return 0;}
    let n=puppy_motion_fast_vcount;if n<1 || n>4194304 {return 0;}
    let attr=veh_zero(192);
    veh_put3(attr,0,3,0x1406);
    veh_put3(attr+48,1,4,0x1401);store64(attr+72,1);store64(attr+80,12);
    veh_put3(attr+96,2,3,0x1406);store64(attr+128,16);
    veh_put3(attr+144,3,2,0x1403);store64(attr+176,28);
    let dst=alloc(n*32);if dst<=0 {return 0;}
    veh_drive_material=render_material(puppy_device,veh_drive_vertex(),veh_drive_fragment());
    if veh_drive_material {veh_drive_mesh=render_mesh(puppy_device,32,attr,4);}
    let ok=veh_drive_mesh && veh_drive_vertices(v,dst) && render_mesh_upload(veh_drive_mesh,dst,n,0x88e4);
    syscall(11,dst,n*32,0,0,0,0);
    if !ok {veh_drive_gpu_close();veh_drive_gpu_failed=1;}
    return ok;
}
fn veh_drive_matrix(dst,pose) {
    let i=0;
    while i<3 {
        let j=0;
        while j<3 {render_float(dst+j*16+i*4,load64(pose+i*24+j*8),1000000);j=j+1;}
        render_float(dst+48+i*4,load64(pose+72+i*8),1000000000);i=i+1;
    }
    render_float(dst+60,1,1);return 1;
}
fn veh_drive_gpu_draw() {
    let v=load64(veh_preview_scene+VH_SOLVER);let maps=veh_maps(v,1);if !maps {return 0;}
    let bytes=176+64*4*VR_COUNT;let frame=veh_zero(bytes);
    m_copy(frame,render_view_matrix(puppy_view),64);
    let pan=render_view_pan(puppy_view);let eye=render_view_eye(puppy_view);let i=0;
    while i<3 {
        render_float(frame+64+i*4,load64(pan+i*8),1000000000);
        render_float(frame+80+i*4,load64(eye+i*8)*1000000+load64(pan+i*8),1000000000);
        i=i+1;
    }
    let dist=render_view_distance(puppy_view);
    if render_view_proj(puppy_view) {render_float(frame+76,dist,1000);}
    render_float(frame+92,dist+puppy_radius_mm()*3+10,1000);
    i=0;
    while i<4 {
        let a=veh_axle(v,i);let g=veh_corner(v,i);let t=frame+96+16*i;
        let hub=veh_installed(load64(maps+VR_BODY*8),g+VG_HUB);
        veh_mesh_put(t,load64(hub+16));veh_mesh_put(t+4,load64(a+VA_RADIUS));
        veh_mesh_put(t+8,f64_sub(f64_div(load64(a+VA_REST_LOAD),load64(a+VA_TIRE_K)),load64(g+VC_DEFL)));
        veh_mesh_put(t+12,load64(g+VG_STROKE));veh_mesh_put(frame+160+i*4,veh_coil_gap(a,load64(g+VG_STROKE)));
        i=i+1;
    }
    i=0;
    while i<4*VR_COUNT {
        let pose=load64(maps+i*8);if pose {veh_drive_matrix(frame+176+i*64,pose);}
        i=i+1;
    }
    return render_block_update(veh_drive_material,0,"Drive",1,frame,bytes)
        && render_mesh_draw(veh_drive_mesh,veh_drive_material,0,puppy_visible_first,puppy_visible_count)
        && puppy_bind_camera(0,0);
}
