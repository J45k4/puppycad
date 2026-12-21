import "controls.flex";

global veh_pad_mesh=0;
global VEH_TRACK_CELLS=112;
fn veh_pad_close() {
    if veh_pad_mesh {render_mesh_close(veh_pad_mesh);veh_pad_mesh=0;}
    return 1;
}

// Draw the apparatus in the same camera frame as the moving assembly.
// These triangles are presentation geometry only. Positions here are in
// micrometres and packed colours are 0xRRGGBB.
fn veh_deck_vertex(p,x,y,z,c) {
    veh_mesh_put(p,cad_f64_frac(x,1000000));
    veh_mesh_put(p+4,cad_f64_frac(y,1000000));
    veh_mesh_put(p+8,cad_f64_frac(z,1000000));
    store8(p+12,c>>16);store8(p+13,(c>>8)&255);store8(p+14,c&255);store8(p+15,255);
    return p+16;
}
fn veh_deck_top(p,l,r,a,b,z0,z1,z2,z3,c) {
    veh_deck_vertex(p,l,a,z0,c);veh_deck_vertex(p+16,r,a,z1,c);veh_deck_vertex(p+32,r,b,z2,c);
    bytes_copy(p+48,p,16);bytes_copy(p+64,p+32,16);
    return veh_deck_vertex(p+80,l,b,z3,c);
}
fn veh_deck_side(p,x0,y0,z0,x1,y1,z1,h,c) {
    veh_deck_vertex(p,x0,y0,z0-h,c);veh_deck_vertex(p+16,x1,y1,z1-h,c);veh_deck_vertex(p+32,x1,y1,z1,c);
    bytes_copy(p+48,p,16);bytes_copy(p+64,p+32,16);
    return veh_deck_vertex(p+80,x0,y0,z0,c);
}
fn veh_platen(p,x,y,z,u,v,h,c) {
    let l=x-u;let r=x+u;let a=y-v;let b=y+v;
    p=veh_deck_top(p,l,r,a,b,z,z,z,z,c);
    p=veh_deck_side(p,l,a,z,r,a,z,h,c-0x151515);
    p=veh_deck_side(p,r,a,z,r,b,z,h,c-0x242424);
    p=veh_deck_side(p,r,b,z,l,b,z,h,c-0x101010);
    p=veh_deck_side(p,l,b,z,l,a,z,h,c-0x1c1c1c);
    return veh_deck_top(p,r,l,a,b,z-h,z-h,z-h,z-h,c-0x303030);
}
fn veh_ram(p,x,y,z,r,h,c) {
    let x0=x+r;let y0=y;let j=1;
    while j<=24 {
        let phase=f64_mul(cad_f64_pi(),cad_f64_frac(j,12));
        let x1=x+f64_to_i64_round(f64_mul(f64_from_i64(r),f64_cos(phase)));
        let y1=y+f64_to_i64_round(f64_mul(f64_from_i64(r),f64_sin(phase)));
        let shade=(x1-x0+y1-y0)*64/r;
        p=veh_deck_side(p,x0,y0,z,x1,y1,z,h,c+shade*0x010101);
        p=veh_deck_vertex(p,x,y,z,c+0x101010);
        p=veh_deck_vertex(p,x0,y0,z,c+0x101010);p=veh_deck_vertex(p,x1,y1,z,c+0x101010);
        x0=x1;y0=y1;j=j+1;
    }
    return p;
}
fn veh_contact_colour(g) {
    if !f64_gt(load64(g+VC_LOAD),0) {return 0xf39653;}
    return 0x58c4a4;
}
fn veh_grip_tint(v,hub_y,sn,cs) {
    let tint=0;
    if load64(v+VE_MU_WIDTH) {
        let left=load64(v+VE_MU_LEFT);let right=load64(v+VE_MU_RIGHT);
        let range=cad_f64_abs(f64_sub(left,right));
        if f64_gt(range,0) {
            let um=cad_f64_frac(1,1000000);
            tint=veh_put3(m_take(48),hub_y,f64_mul(sn,um),f64_mul(cs,um));
            store64(tint+24,v);store64(tint+32,cad_f64_max(left,right));
            store64(tint+40,f64_div(f64_from_i64(17),range));
        }
    }
    return tint;
}
// A soft falloff around the solved hub helps read the gap under a lifted
// tire. Interpolate the deck itself so the shading follows every slope.
fn veh_deck_tint(x,y,c,depth,tint) {
    // Keep the grip boundary fixed on the road even as the vehicle
    // translates and rotates across it. Coordinates are hub-relative.
    if tint {
        let v=load64(tint+24);
        let offset=veh_pair(load64(tint+8),f64_from_i64(x),load64(tint+16),f64_from_i64(y));
        let grip=veh_surface_mu(v,f64_add(load64(tint),offset));
        let cold=f64_mul(f64_sub(load64(tint+32),grip),load64(tint+40));
        let n=puppy_limit(f64_to_i64_round(cold),0,17);
        c=c+n*0x020405;
    }
    let d=puppy_limit(1000-x*x/100000000-y*y/40000000,0,1000);
    return c-0x010101*(depth*d*d/1000000);
}
fn veh_shaded_deck(p,l,r,a,b,z0,z1,z2,z3,c,hx,hy,depth,tint) {
    if !tint && (l-hx>320000 || hx-r>320000) {return veh_deck_top(p,l,r,a,b,z0,z1,z2,z3,c);}
    let y=a;let zl=z0;let zr=z1;
    let cl=veh_deck_tint(l-hx,y-hy,c,depth,tint);let cr=veh_deck_tint(r-hx,y-hy,c,depth,tint);
    let j=1;
    while j<=8 {
        let next=a+(b-a)*j/8;
        let zln=z0+(z3-z0)*j/8;let zrn=z1+(z2-z1)*j/8;
        let cnl=veh_deck_tint(l-hx,next-hy,c,depth,tint);let cnr=veh_deck_tint(r-hx,next-hy,c,depth,tint);
        veh_deck_vertex(p,l,y,zl,cl);veh_deck_vertex(p+16,r,y,zr,cr);veh_deck_vertex(p+32,r,next,zrn,cnr);
        bytes_copy(p+48,p,16);bytes_copy(p+64,p+32,16);
        p=veh_deck_vertex(p+80,l,next,zln,cnl);
        y=next;zl=zln;zr=zrn;cl=cnl;cr=cnr;j=j+1;
    }
    return p;
}
fn veh_shadow_depth(g) {
    if !f64_gt(load64(g+VC_LOAD),0) {return 24;}
    return 56;
}
fn veh_post(p,v,i) {
    let a=veh_axle(v,i);let g=veh_corner(v,i);
    let x=veh_nm(load64(a+VA_X))/1000;let y=veh_nm(veh_side(i,load64(a+VA_Y)))/1000;
    let z=veh_nm(load64(g+VC_ROAD))/1000;
    // The foot and cylinder stay fixed as the piston follows post input.
    p=veh_platen(p,x,y,-310000,220000,184000,34000,0x596a70);
    p=veh_ram(p,x,y,-146000,117000,164000,0x465964);
    p=veh_ram(p,x,y,-131000,124000,24000,0x788b91);
    if z> -85000 {p=veh_ram(p,x,y,z-46000,76000,z+85000,0xaec0c6);}
    p=veh_platen(p,x,y,z-31000,276000,210000,19000,0x788991);
    p=veh_platen(p,x,y,z-19000,282000,216000,12000,veh_contact_colour(g));
    p=veh_platen(p,x,y,z,282000,216000,19000,0x4f5c64);
    let k=-6;
    while k<6 {
        let l=x+k*47000;let level=z+400;
        p=veh_shaded_deck(p,l,l+47000,y-216000,y+216000,level,level,level,level,0x4f5c64,x,y,veh_shadow_depth(g),0);
        k=k+1;
    }
    k=-5;
    while k<=5 {
        let dx=x+k*48000;
        let level=z+900;
        p=veh_shaded_deck(p,dx-2250,dx+2250,y-201000,y+201000,level,level,level,level,0x39464b,x,y,veh_shadow_depth(g)*2/3,0);
        k=k+1;
    }
    return p;
}

// One strip per wheel path. Join front and rear at the wheelbase midpoint.
// Sample the actual road at both edges in world X, including vehicle yaw.
// Separate masks can split the two halves for independent wheel inputs.
fn veh_track_height(v,i,base,cosine,sine,x,y) {
    let X=f64_add(base,veh_dif(cosine,cad_f64_frac(x,1000000),sine,cad_f64_frac(y,1000000)));
    return veh_nm(f64_add(veh_surface(v,i,X,0),load64(load64(v+VE_INPUT)+40+i*8)))/1000;
}
fn veh_track(p,v,i,body) {
    let s=load64(v+VE_STATE);let g=veh_corner(v,i);let a=veh_axle(v,i);
    let center=veh_installed(body,g+VG_HUB);
    let hx=veh_nm(load64(center))/1000;let hy=veh_nm(load64(center+8))/1000;
    let front=veh_nm(load64(veh_axle(v,0)+VA_X))/1000;
    let rear=veh_nm(load64(veh_axle(v,2)+VA_X))/1000;
    let mid=(front+rear)/2;
    let start=mid;let end=front+1100000;
    if i>=2 {start=rear-1100000;end=mid;}
    let y=veh_nm(veh_side(i,load64(a+VA_Y)))/1000;
    let yaw=load64(s+VS_EULER+16);let cs=f64_cos(yaw);let sn=f64_sin(yaw);
    let base=f64_sub(load64(g+VC_HUB_POS),veh_dif(cs,load64(center),sn,load64(center+8)));
    let tint=veh_grip_tint(v,load64(g+VC_HUB_POS+8),sn,cs);
    let width=288000;let ya=y-width;let yb=y+width;
    let l=start;let a0=veh_track_height(v,i,base,cs,sn,l,ya);let b0=veh_track_height(v,i,base,cs,sn,l,yb);
    if i>=2 {p=veh_deck_side(p,l,yb,b0,l,ya,a0,48000,0x3c474c);}
    let a1=a0;let b1=b0;let k=1;let span=end-start;let travel=veh_nm(load64(s+VS_POS))/1000;
    let phase=((travel*VEH_TRACK_CELLS%span)+span)%span;
    while l<end && k<=VEH_TRACK_CELLS+1 {
        let r=start+(span*k-phase+VEH_TRACK_CELLS-1)/VEH_TRACK_CELLS;
        if r>end {r=end;}
        a1=veh_track_height(v,i,base,cs,sn,r,ya);b1=veh_track_height(v,i,base,cs,sn,r,yb);
        let shade=puppy_limit((a1-a0+b1-b0)*90/(r-l),-26,26);
        let dx=cg_abs(hx-(l+r)/2);
        let face=0x5c686e+shade*0x010101;
        let paint=0xa9b8ba;
        if (a0+a1+b0+b1)>500 {paint=0xf5bd59;}
        if (a0+a1+b0+b1)< -500 {paint=0x92b7e0;}
        let dash=((l+r)/2+travel+5000000000)%500000<200000;
        if dx<260000 {paint=veh_contact_colour(g);dash=1;}
        p=veh_shaded_deck(p,l,r,ya,yb,a0,a1,b1,b0,face,hx,hy,veh_shadow_depth(g),tint);
        let side=0x3d4a50;if dx<260000 {side=paint;}
        p=veh_deck_side(p,l,ya,a0,r,ya,a1,48000,side);
        p=veh_deck_side(p,r,yb,b1,l,yb,b0,48000,side);
        if dash {
            p=veh_deck_top(p,l,r,ya,ya+24000,a0+500,a1+500,a1+(b1-a1)/24+500,a0+(b0-a0)/24+500,paint);
            p=veh_deck_top(p,l,r,yb-24000,yb,b0+(a0-b0)/24+500,b1+(a1-b1)/24+500,b1+500,b0+500,paint);
        }
        l=r;a0=a1;b0=b1;k=k+1;
    }
    if i<2 {p=veh_deck_side(p,end,ya,a1,end,yb,b1,48000,0x3c474c);}
    return p;
}
// A single road plane for flat split tests. Keep markings at fixed
// world coordinates while following translation. The four short shadow
// grids use the very same colour field as the road beneath them.
fn veh_split_pad(p,v) {
    let s=load64(v+VE_STATE);
    let travel=veh_nm(load64(s+VS_POS))/1000;
    let shift=veh_nm(load64(s+VS_POS+8))/1000;
    let mid=veh_nm(load64(v+VE_MU_CENTER))/1000-shift;
    let u=2900000;let w=2220000;
    let tint=veh_grip_tint(v,load64(s+VS_POS+8),0,cad_f64_one());
    let base=0x505c63;let y=-w;let k=1;
    while k<=16 {
        let next=-w+2*w*k/16;
        p=veh_shaded_deck(p,-u,u,y,next,0,0,0,0,base,0,0,0,tint);
        y=next;k=k+1;
    }
    p=veh_deck_side(p,-u,-w,0,u,-w,0,54000,0x354249);
    p=veh_deck_side(p,u,-w,0,u,w,0,54000,0x3e4c54);
    p=veh_deck_side(p,u,w,0,-u,w,0,54000,0x354249);
    p=veh_deck_side(p,-u,w,0,-u,-w,0,54000,0x3e4c54);
    // Yellow ticks mark the friction boundary. White ticks at constant
    // spacing give a ground-speed reference after leaving the split.
    let first=-u-((travel-u)%1000000+1000000)%1000000;
    let row=-4;
    while row<=4 {
        let line=mid+row*1550000;
        if cg_abs(line)<w-18000 {
            let paint=0xbdced2;if !row {paint=0xffce70;}
            let x=first;
            while x<u {
                let l=puppy_limit(x,-u,u);let r=puppy_limit(x+390000,-u,u);
                if r>l {p=veh_deck_top(p,l,r,line-18000,line+18000,400,400,400,400,paint);}
                x=x+1000000;
            }
        }
        row=row+1;
    }
    let i=0;
    while i<4 {
        let g=veh_corner(v,i);let hub=g+VC_HUB_POS;
        let hx=veh_nm(load64(hub))/1000-travel;let hy=veh_nm(load64(hub+8))/1000-shift;
        tint=veh_grip_tint(v,load64(hub+8),0,cad_f64_one());
        let k=-7;
        while k<7 {
            let x=hx+k*50000;
            p=veh_shaded_deck(p,x,x+50000,hy-232000,hy+232000,650,650,650,650,base,hx,hy,veh_shadow_depth(g),tint);
            k=k+1;
        }
        i=i+1;
    }
    return p;
}
fn veh_draw_pads() {
    if !veh_preview_scene {return 1;}
    return veh_render_pads(load64(veh_preview_scene+VH_SOLVER));
}
fn veh_render_pads(v) {
    if load64(v+VE_SECTION) {return 1;}
    if !veh_pad_mesh {veh_pad_mesh=puppy_colored_mesh();if !veh_pad_mesh {return 0;}}
    let mark=m_mark();
    // At most eight top bands, two edge markings and two sides per
    // cell, plus the end cap. Both the four-post rig and the flat split
    // plane (128 strips, 4 walls, <=63 ticks and 448 shadow cells) fit.
    // Slalom needs <1,600 quads including 10 cones at 96 each.
    let buf=m_take(4*96*(12*(VEH_TRACK_CELLS+1)+1));let p=buf;
    let i=0;let body=veh_body_pose(v,1);
    if load64(v+VE_DRIVER) {p=veh_course_mesh(p,v);i=4;}
    else if load64(v+VE_ROAD_VIEW) {p=veh_split_pad(p,v);i=4;}
    while i<4 {
        if load64(v+VE_TRACK) {p=veh_track(p,v,i,body);}
        else {p=veh_post(p,v,i);}
        i=i+1;
    }
    let count=(p-buf)/16;let ok=render_mesh_upload(veh_pad_mesh,buf,count,0x88e8);
    m_reset(mark);if !ok {return 0;}
    render_depth_lequal(puppy_device,1);
    ok=puppy_draw_wire(veh_pad_mesh,1,4,0,count);
    render_depth_lequal(puppy_device,0);return ok;
}
