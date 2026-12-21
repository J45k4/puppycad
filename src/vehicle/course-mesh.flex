import "platforms.flex";

// World-space markings and cones are in millimetres. The driving camera
// follows the assembly in XY and yaw only. Apply the inverse transform
// here, keeping the road level when the car pitches, rolls or heaves.
fn veh_road_point(p,frame,x,y,z,color) {
    let dx=x-load64(frame);let dy=y-load64(frame+8);
    let c=load64(frame+16);let s=load64(frame+24);
    return veh_deck_vertex(p,(c*dx+s*dy)/1000,(c*dy-s*dx)/1000,z*1000,color);
}
fn veh_road_rect(p,f,x0,x1,y0,y1,z,color) {
    veh_road_point(p,f,x0,y0,z,color);veh_road_point(p+16,f,x1,y0,z,color);
    veh_road_point(p+32,f,x1,y1,z,color);bytes_copy(p+48,p,16);bytes_copy(p+64,p+32,16);
    return veh_road_point(p+80,f,x0,y1,z,color);
}
fn veh_road_band(p,f,x0,x1,y0,y1,half,z,color) {
    veh_road_point(p,f,x0,y0-half,z,color);veh_road_point(p+16,f,x1,y1-half,z,color);
    veh_road_point(p+32,f,x1,y1+half,z,color);bytes_copy(p+48,p,16);bytes_copy(p+64,p+32,16);
    return veh_road_point(p+80,f,x0,y0+half,z,color);
}
fn veh_cone_ring(p,f,x,y,z0,z1,r0,r1,color) {
    let j=0;let a=1000;let b=0;
    while j<12 {
        let t=veh_rad(f64_from_i64((j+1)*30));
        let c=veh_drive_mm(f64_cos(t));let s=veh_drive_mm(f64_sin(t));
        let shade=(1500+a-b)/110;
        let paint=color+shade*0x010101;
        veh_road_point(p,f,x+a*r0/1000,y+b*r0/1000,z0,paint);
        veh_road_point(p+16,f,x+c*r0/1000,y+s*r0/1000,z0,paint);
        veh_road_point(p+32,f,x+c*r1/1000,y+s*r1/1000,z1,paint);
        bytes_copy(p+48,p,16);bytes_copy(p+64,p+32,16);
        p=veh_road_point(p+80,f,x+a*r1/1000,y+b*r1/1000,z1,paint);
        a=c;b=s;j=j+1;
    }
    return p;
}
fn veh_road_cone(p,f,x,y,hit) {
    let paint=0xe4490e;if hit {paint=0xe01e27;}
    p=veh_cone_ring(p,f,x,y,0,45,VDR_CONE,VDR_CONE,0x151b1e);
    p=veh_cone_ring(p,f,x,y,45,56,VDR_CONE,154,0x303a3e);
    p=veh_cone_ring(p,f,x,y,56,285,154,115,paint);
    p=veh_cone_ring(p,f,x,y,285,400,115,95,0xdedfd5);
    p=veh_cone_ring(p,f,x,y,400,535,95,72,paint);
    p=veh_cone_ring(p,f,x,y,535,630,72,56,0xdedfd5);
    p=veh_cone_ring(p,f,x,y,630,760,56,34,paint);
    return veh_cone_ring(p,f,x,y,760,760,34,0,0x492c1f);
}
fn veh_road_gates(p,f,d) {
    let i=0;
    while i<VDR_COUNT {
        let x=veh_gate_x(i);let y=veh_gate_y(i);
        let color=0xffb965;if i<load64(d+VDR_GATES) {color=0x75d5ad;}
        p=veh_road_rect(p,f,x-80,x+80,y-VDR_OPEN,y+VDR_OPEN,6,color);
        let side=0;
        while side<2 {
            let cy=veh_cone_y(i,side);
            p=veh_road_cone(p,f,x,cy,load64(d+VDR_HIT)==1+i*2+side);
            side=side+1;
        }
        i=i+1;
    }
    // Green lines bound the region in which the entire body must stop.
    let a=VDR_END-VDR_BOX_X;let b=VDR_END+VDR_BOX_X;let w=VDR_BOX_Y;
    p=veh_road_rect(p,f,a,b,-w,w,2,0x3c7062);
    p=veh_road_rect(p,f,a-110,a,-w-110,w+110,5,0xa0f6cd);
    p=veh_road_rect(p,f,b,b+110,-w-110,w+110,5,0xa0f6cd);
    p=veh_road_rect(p,f,a,b,-w-110,-w,5,0xa0f6cd);
    p=veh_road_rect(p,f,a,b,w,w+110,5,0xa0f6cd);
    let col=0;
    while col<16 {
        let offset=(col%2)*300;
        let edge=col*300-2400;
        p=veh_road_rect(p,f,b+180+offset,b+480+offset,edge,edge+300,4,0xe6eeee);
        col=col+1;
    }
    return p;
}
fn veh_road_edges(p,f) {
    let w=VDR_EDGE;
    // Alternating grass panels, edge lines, segmented curbs and a
    // chequered launch line give the driver depth and speed cues.
    let i=-10;
    while i<28 {
        let l=i*8000;let grass=0x506e60;if i&1 {grass=0x547365;}
        p=veh_road_rect(p,f,l,l+8000,-95000,-w-340,-10,grass);
        p=veh_road_rect(p,f,l,l+8000,w+340,95000,-10,grass);
        let j=0;
        while j<4 {
            let x=l+j*2000;let color=0xeaece8;if j&1 {color=0xb85642;}
            p=veh_road_rect(p,f,x,x+2000,-w-340,-w,1,color);
            p=veh_road_rect(p,f,x,x+2000,w,w+340,1,color);
            j=j+1;
        }
        i=i+1;
    }
    p=veh_road_rect(p,f,-80000,224000,-w,w,0,0x48535c);
    p=veh_road_rect(p,f,-80000,224000,-w,-w+80,4,0xd4dcdb);
    p=veh_road_rect(p,f,-80000,224000,w-80,w,4,0xd4dcdb);
    i=0;
    while i<24 {
        let x=2500+(i%2)*240;let y=-2880+i*240;
        p=veh_road_rect(p,f,x,x+240,y,y+240,4,0xe7eeed);i=i+1;
    }
    return p;
}
fn veh_course_mesh(p,v) {
    let d=load64(v+VE_DRIVER);let f=m_take(32);
    store64(f,veh_drive_mm(load64(d+VDR_X)));store64(f+8,veh_drive_mm(load64(d+VDR_Y)));
    store64(f+16,f64_to_i64_round(f64_mul(load64(d+VDR_COS),f64_from_i64(1000000))));
    store64(f+24,f64_to_i64_round(f64_mul(load64(d+VDR_SIN),f64_from_i64(1000000))));
    p=veh_road_edges(p,f);
    let x=3600;
    while x<VDR_END-VDR_BOX_X-1200 {
        p=veh_road_band(p,f,x,x+1070,veh_course_line(x),veh_course_line(x+1070),59,4,0xa0c8c0);
        x=x+2050;
    }
    p=veh_road_gates(p,f,d);
    // Grounding shadow in the car frame, inside the collision envelope.
    let j=0;
    while j<8 {
        let length=1990000-j*33000;let width=939000-j*29000;
        let shade=0x424d55-j*0x060606;
        p=veh_deck_top(p,-length,length,-width,width,6500+j*300,6500+j*300,6500+j*300,6500+j*300,shade);
        j=j+1;
    }
    return p;
}
