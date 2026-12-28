// The PCB editor and the 3D overlay share XY outlines, in micrometres.
// Store vertices followed by trapezoids. Offsets survive document cache copies.
// Each trapezoid holds two rows [y, left x, right x] in ascending Y order.

fn puppy_pcb_edge_x(edge,y) {
    let a=load64(edge);let b=load64(edge+8);
    return load64(a)+(load64(b)-load64(a))*(y-load64(a+8))/(load64(b+8)-load64(a+8));
}

fn puppy_pcb_profile(out,outline) {
    if !outline || j_kind(outline)!=3 {return -1;}
    let n=cg_j_count(outline);
    if n<3 {return -1;}
    let vertices=m_take(n*16);let p=pc_first(outline);let i=0;
    while p {
        if !puppy_pcb_xy_um(p,vertices+i*16) {return -1;}
        i=i+1;p=load64(p+24);
    }
    return puppy_pcb_profile_loops(out,vertices,n,n,0);
}

// A perimeter and disjoint interior drills share one scan. Close each
// contour independently so there are no edges from the rim to a drill.
fn puppy_pcb_profile_loops(out,vertices,n,outer,sides) {
    let i=0;let start_loop=0;let end_loop=outer;
    // Sort non-horizontal edges by their first active row.
    let pending=m_take(n*8);let edges=m_take(n*32);let count=0;i=0;
    while i<n {
        if i==end_loop {start_loop=i;end_loop=i+sides;}
        let next_vertex=i+1;if next_vertex==end_loop {next_vertex=start_loop;}
        let a=vertices+i*16;let b=vertices+next_vertex*16;
        if load64(a+8)>load64(b+8) {let swap=a;a=b;b=swap;}
        if load64(a+8)<load64(b+8) {
            let e=edges+count*32;
            store64(e,a);store64(e+8,b);store64(e+16,0);
            let j=count;
            while j>0 && load64(load64(load64(pending+(j-1)*8))+8)>load64(a+8) {
                store64(pending+j*8,load64(pending+(j-1)*8));j=j-1;
            }
            store64(pending+j*8,e);count=count+1;
        }
        i=i+1;
    }
    if count<2 {return -1;}
    let start=load64(out+8);let row=m_take(24);
    store64(row,n);store64(row+8,0);
    m_append(out,row,16);m_append(out,vertices,n*16);
    let active=m_take(n*8);let used=0;let next=0;
    let y=load64(load64(load64(pending))+8);
    while used || next<count {
        let until=0;let k=0;i=0;
        while i<used || (next<count && load64(load64(load64(pending+next*8))+8)==y) {
            let e=0;
            if i<used {e=load64(active+i*8);i=i+1;}
            else {e=load64(pending+next*8);next=next+1;}
            let end=load64(load64(e+8)+8);
            if end>y {
                if !k || end<until {until=end;}
                store64(active+k*8,e);k=k+1;
            }
        }
        used=k;
        if next<count {
            let event=load64(load64(load64(pending+next*8))+8);
            if !used || event<until {until=event;}
        }
        // Order crossings at the middle of the slab. Pairwise filling
        // handles concave notches and either winding of an imported loop.
        i=0;
        while i<used {
            let e=load64(active+i*8);let j=i;
            let x=puppy_pcb_edge_x(e,y)+puppy_pcb_edge_x(e,until);
            store64(e+24,x);
            while j>0 && load64(load64(active+(j-1)*8)+24)>x {
                store64(active+j*8,load64(active+(j-1)*8));j=j-1;
            }
            store64(active+j*8,e);i=i+1;
        }
        i=0;
        while i+1<used {
            let l=load64(active+i*8);let r=load64(active+(i+1)*8);
            // Extend a pair of unchanged edges instead of subdividing
            // an entire plane whenever one distant via changes width.
            let prev=load64(l+16);
            if !prev || prev!=load64(r+16) || load64(m_data(out)+prev)!=y {
                store64(row,y);store64(row+8,puppy_pcb_edge_x(l,y));store64(row+16,puppy_pcb_edge_x(r,y));
                m_append(out,row,24);prev=load64(out+8);m_append(out,row,24);
                store64(l+16,prev);store64(r+16,prev);
            }
            let top=m_data(out)+prev;
            store64(top,until);store64(top+8,puppy_pcb_edge_x(l,until));store64(top+16,puppy_pcb_edge_x(r,until));
            i=i+2;
        }
        y=until;
    }
    store64(m_data(out)+start+8,(load64(out+8)-start-16-n*16)/48);
    return start;
}

fn puppy_pcb_paint_profile(rgb,w,h,top,bottom,profile,fill,zone,r,g,b) {
    let n=load64(profile);let bands=load64(profile+8);
    let pts=profile+16;let trap=pts+n*16;
    let i=0;
    while fill && i<bands {
        let y0=puppy_pcb_w2s_y(h,load64(trap));let y1=puppy_pcb_w2s_y(h,load64(trap+24));
        let y=puppy_limit(y1,top,bottom);let last=puppy_limit(y0,top,bottom);
        if y<last {
            let a=puppy_pcb_w2s_x(load64(trap+8));let b0=puppy_pcb_w2s_x(load64(trap+16));
            let c=puppy_pcb_w2s_x(load64(trap+32));let d=puppy_pcb_w2s_x(load64(trap+40));
            let step=1;
            if zone {step=4;y=((y+3)/4)*4;}
            while y<last {
                let lx=puppy_limit(c+(a-c)*(y-y1)/(y0-y1),0,w);
                let rx=puppy_limit(d+(b0-d)*(y-y1)/(y0-y1),0,w);
                if zone {
                    let x=lx+(((y/4&1)*2-lx)&3);
                    while x<rx {
                        let p=rgb+(y*w+x)*4;
                        store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);
                        x=x+4;
                    }
                }else if rx>lx {puppy_ui_rect(rgb,w,h,lx,y,rx-lx,1,20,50,37);}
                y=y+step;
            }
        }
        trap=trap+48;i=i+1;
    }
    i=0;
    while i<n {
        let a=pts+i*16;let q=pts+((i+1)%n)*16;
        puppy_sch_line(rgb,w,h,0,top,w,bottom,
            puppy_pcb_w2s_x(load64(a)),puppy_pcb_w2s_y(h,load64(a+8)),
            puppy_pcb_w2s_x(load64(q)),puppy_pcb_w2s_y(h,load64(q+8)),2-zone,r,g,b);
        i=i+1;
    }
    return 1;
}
