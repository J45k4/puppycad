// Live 3D mesh collision detection and slide resolution for assembly dragging and drop previews.
// Uses flat binary BVHs for both dual-mesh edge piercing and ray-parity containment tests,
// plus a per-frame wall-clock deadline so hovering complex curved parts never stalls the UI.
global puppy_collision_mode=1;
global puppy_collision_hit=0;
global puppy_col_mov_tris=0;
global puppy_col_mov_count=0;
global puppy_col_mov_bytes=0;
global puppy_col_mov_bvh=0;
global puppy_col_mov_bvh_bytes=0;
global puppy_col_mov_root=0;
global puppy_col_mov_minx=0;
global puppy_col_mov_miny=0;
global puppy_col_mov_minz=0;
global puppy_col_mov_maxx=0;
global puppy_col_mov_maxy=0;
global puppy_col_mov_maxz=0;
global puppy_col_obs_tris=0;
global puppy_col_obs_count=0;
global puppy_col_obs_bytes=0;
global puppy_col_obs_bvh=0;
global puppy_col_obs_bvh_bytes=0;
global puppy_col_obs_boxes=0;
global puppy_col_obs_bcount=0;
global puppy_col_obs_bbytes=0;
global puppy_col_safe_valid=0;
global puppy_col_safe_x=0;
global puppy_col_safe_y=0;
global puppy_col_safe_z=0;
global puppy_col_deadline=0;
global puppy_col_pi_stack=0;
global puppy_col_ns_buf=0;
global puppy_col_timed_out=0;

fn puppy_col_free() {
    if puppy_col_mov_tris {syscall(11,puppy_col_mov_tris,puppy_col_mov_bytes,0,0,0,0);puppy_col_mov_tris=0;}
    if puppy_col_mov_bvh {syscall(11,puppy_col_mov_bvh,puppy_col_mov_bvh_bytes,0,0,0,0);puppy_col_mov_bvh=0;}
    if puppy_col_obs_tris {syscall(11,puppy_col_obs_tris,puppy_col_obs_bytes,0,0,0,0);puppy_col_obs_tris=0;}
    if puppy_col_obs_bvh {syscall(11,puppy_col_obs_bvh,puppy_col_obs_bvh_bytes,0,0,0,0);puppy_col_obs_bvh=0;}
    if puppy_col_obs_boxes {syscall(11,puppy_col_obs_boxes,puppy_col_obs_bbytes,0,0,0,0);puppy_col_obs_boxes=0;}
    puppy_col_mov_count=0;puppy_col_mov_bytes=0;puppy_col_mov_bvh_bytes=0;puppy_col_mov_root=0;
    puppy_col_obs_count=0;puppy_col_obs_bytes=0;puppy_col_obs_bvh_bytes=0;
    puppy_col_obs_bcount=0;puppy_col_obs_bbytes=0;
    puppy_col_safe_valid=0;puppy_collision_hit=0;puppy_col_deadline=0;puppy_col_timed_out=0;
    return 1;
}
fn puppy_col_isqrt(n) {
    if n<=0 {return 0;}
    let bits=0;let v=n;
    if v>=(1<<32) {v=v>>32;bits=bits+32;}
    if v>=(1<<16) {v=v>>16;bits=bits+16;}
    if v>=(1<<8) {v=v>>8;bits=bits+8;}
    if v>=(1<<4) {v=v>>4;bits=bits+4;}
    if v>=(1<<2) {v=v>>2;bits=bits+2;}
    if v>=2 {bits=bits+1;}
    let x=1<<((bits+2)>>1);
    let y=(x+n/x)>>1;
    while y<x {x=y;y=(x+n/x)>>1;}
    return x;
}
fn puppy_col_f64_from_i64(value) {
    if !value {return 0;}
    let sign=0;let mag=value;
    if mag<0 {
        sign=(-9223372036854775807-1);
        if mag==sign {return sign|(1086<<52);}
        mag=-mag;
    }
    let hb=0;let v=mag;
    if v>=(1<<32) {v=v>>32;hb=hb+32;}
    if v>=(1<<16) {v=v>>16;hb=hb+16;}
    if v>=(1<<8) {v=v>>8;hb=hb+8;}
    if v>=(1<<4) {v=v>>4;hb=hb+4;}
    if v>=(1<<2) {v=v>>2;hb=hb+2;}
    if v>=2 {hb=hb+1;}
    let exp=1023+hb;let mant=0;
    if hb<=52 {mant=mag<<(52-hb);}
    else {
        let shift=hb-52;
        mant=mag>>shift;
        let rem=mag&((1<<shift)-1);
        let half=1<<(shift-1);
        if rem>half || (rem==half && (mant&1)) {mant=mant+1;}
        if mant>=9007199254740992 {mant=mant>>1;exp=exp+1;}
    }
    return sign|(exp<<52)|(mant&4503599627370495);
}
fn puppy_col_store_tri(dst,ax,ay,az,bx,by,bz,cx,cy,cz) {
    store64(dst,ax);store64(dst+8,ay);store64(dst+16,az);
    store64(dst+24,bx);store64(dst+32,by);store64(dst+40,bz);
    store64(dst+48,cx);store64(dst+56,cy);store64(dst+64,cz);
    let minx=ax;if bx<minx {minx=bx;}if cx<minx {minx=cx;}
    let miny=ay;if by<miny {miny=by;}if cy<miny {miny=cy;}
    let minz=az;if bz<minz {minz=bz;}if cz<minz {minz=cz;}
    let maxx=ax;if bx>maxx {maxx=bx;}if cx>maxx {maxx=cx;}
    let maxy=ay;if by>maxy {maxy=by;}if cy>maxy {maxy=cy;}
    let maxz=az;if bz>maxz {maxz=bz;}if cz>maxz {maxz=cz;}
    store64(dst+72,minx);store64(dst+80,miny);store64(dst+88,minz);
    store64(dst+96,maxx);store64(dst+104,maxy);store64(dst+112,maxz);
    let e1x=(bx-ax)/1000;let e1y=(by-ay)/1000;let e1z=(bz-az)/1000;
    let e2x=(cx-ax)/1000;let e2y=(cy-ay)/1000;let e2z=(cz-az)/1000;
    let nx=e1y*e2z-e1z*e2y;let ny=e1z*e2x-e1x*e2z;let nz=e1x*e2y-e1y*e2x;
    let largest=nx;if largest<0 {largest=-largest;}
    let ay_=ny;if ay_<0 {ay_=-ay_;}if ay_>largest {largest=ay_;}
    let az_=nz;if az_<0 {az_=-az_;}if az_>largest {largest=az_;}
    if largest {
        let div=largest/1000000000+1;
        let sx=nx/div;let sy=ny/div;let sz=nz/div;
        let len=puppy_col_isqrt(sx*sx+sy*sy+sz*sz);
        if len {
            store64(dst+120,sx*1000000000/len);
            store64(dst+128,sy*1000000000/len);
            store64(dst+136,sz*1000000000/len);
        }else {store64(dst+120,0);store64(dst+128,0);store64(dst+136,0);}
    }else {store64(dst+120,0);store64(dst+128,0);store64(dst+136,0);}
    return 1;
}
fn puppy_col_swap_tri(a,b) {
    if a==b {return 1;}
    let k=0;
    while k<144 {
        let t=load64(a+k);store64(a+k,load64(b+k));store64(b+k,t);
        k=k+8;
    }
    return 1;
}
fn puppy_col_bvh_build(tris,first,count,nodes,next_ptr,depth) {
    let idx=load64(next_ptr);store64(next_ptr,idx+1);
    let node=nodes+idx*64;
    let t0=tris+first*144;
    let minx=load64(t0+72);let miny=load64(t0+80);let minz=load64(t0+88);
    let maxx=load64(t0+96);let maxy=load64(t0+104);let maxz=load64(t0+112);
    let i=1;
    while i<count {
        let tr=tris+(first+i)*144;
        if load64(tr+72)<minx {minx=load64(tr+72);}
        if load64(tr+80)<miny {miny=load64(tr+80);}
        if load64(tr+88)<minz {minz=load64(tr+88);}
        if load64(tr+96)>maxx {maxx=load64(tr+96);}
        if load64(tr+104)>maxy {maxy=load64(tr+104);}
        if load64(tr+112)>maxz {maxz=load64(tr+112);}
        i=i+1;
    }
    store64(node,minx);store64(node+8,miny);store64(node+16,minz);
    store64(node+24,maxx);store64(node+32,maxy);store64(node+40,maxz);
    if count<=4 || depth>=18 {
        store64(node+48,-count);store64(node+56,first);
        return idx;
    }
    let axis=0;let span=maxx-minx;
    if maxy-miny>span {axis=1;span=maxy-miny;}
    if maxz-minz>span {axis=2;span=maxz-minz;}
    let mid=load64(node+axis*8)/2+load64(node+24+axis*8)/2;
    let lo=first;let hi=first+count-1;
    while lo<=hi {
        let tr=tris+lo*144;
        let c=(load64(tr+axis*8)+load64(tr+24+axis*8)+load64(tr+48+axis*8))/3;
        if c<mid {lo=lo+1;}
        else {puppy_col_swap_tri(tris+lo*144,tris+hi*144);hi=hi-1;}
    }
    let lcount=lo-first;
    if lcount<=0 || lcount>=count {lcount=count/2;}
    let lchild=puppy_col_bvh_build(tris,first,lcount,nodes,next_ptr,depth+1);
    let rchild=puppy_col_bvh_build(tris,first+lcount,count-lcount,nodes,next_ptr,depth+1);
    store64(node+48,lchild);store64(node+56,rchild);
    return idx;
}
fn puppy_instance_collision_enabled(inst) {
    if !inst {return 1;}
    let v=j_get(inst,"collision");
    if j_kind(v)==5 {return j_value(v);}
    return 1;
}
fn puppy_col_part_enabled_table(project,count) {
    let flags=m_take(count);let i=0;
    while i<count {store8(flags+i,1);i=i+1;}
    if !project || cad_project_is_studio(project) || !puppy_catalog {return flags;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return flags;}
    let instances=j_get(j_get(item,"data"),"instances");
    let p=pc_first(j_parse(puppy_catalog+24));let pidx=0;
    while p && pidx<count {
        let inst=pc_find(instances,j_string(p,"id"));
        if inst && !puppy_instance_collision_enabled(inst) {store8(flags+pidx,0);}
        p=load64(p+24);pidx=pidx+1;
    }
    return flags;
}
fn puppy_col_build_obstacles_from_hover(project,skip_part_idx,skip_mask,skip_count) {
    if !puppy_hover_verts || !puppy_hover_tris || !puppy_hover_tri_count {return 1;}
    let total=puppy_hover_tri_count;
    let max_part=0;let i=0;
    while i<total {
        let pidx=load64(puppy_hover_tris+i*72+48)>>32;
        if pidx+1>max_part {max_part=pidx+1;}
        i=i+1;
    }
    if !max_part {return 1;}
    let flags=puppy_col_part_enabled_table(project,max_part);
    if skip_part_idx>=0 && skip_part_idx<max_part {store8(flags+skip_part_idx,0);}
    if skip_mask {
        i=0;while i<skip_count && i<max_part {
            if load8(skip_mask+i) {store8(flags+i,0);}
            i=i+1;
        }
    }
    let obs_cap=0;i=0;
    while i<total {
        let pidx=load64(puppy_hover_tris+i*72+48)>>32;
        if pidx>=0 && pidx<max_part && load8(flags+pidx) {obs_cap=obs_cap+1;}
        i=i+1;
    }
    if !obs_cap {return 1;}
    let tbytes=obs_cap*144;let tbuf=alloc(tbytes);if tbuf<=0 {return 0;}
    let vbytes=obs_cap*2*64;let vbuf=alloc(vbytes);
    if vbuf<=0 {syscall(11,tbuf,tbytes,0,0,0,0);return 0;}
    let bbytes=max_part*72;let bbuf=alloc(bbytes);
    if bbuf<=0 {syscall(11,tbuf,tbytes,0,0,0,0);syscall(11,vbuf,vbytes,0,0,0,0);return 0;}
    let next_node=m_take(8);store64(next_node,0);
    let out_t=0;let out_b=0;let p=0;
    while p<max_part {
        if load8(flags+p) {
            let first=out_t;let any=0;
            let minx=0;let miny=0;let minz=0;let maxx=0;let maxy=0;let maxz=0;
            i=0;while i<total {
                let row=puppy_hover_tris+i*72;
                if (load64(row+48)>>32)==p {
                    let v0=puppy_hover_verts+load64(row)*24;
                    let v1=puppy_hover_verts+load64(row+8)*24;
                    let v2=puppy_hover_verts+load64(row+16)*24;
                    let dst=tbuf+out_t*144;
                    puppy_col_store_tri(dst,load64(v0),load64(v0+8),load64(v0+16),
                        load64(v1),load64(v1+8),load64(v1+16),
                        load64(v2),load64(v2+8),load64(v2+16));
                    if !any {
                        minx=load64(dst+72);miny=load64(dst+80);minz=load64(dst+88);
                        maxx=load64(dst+96);maxy=load64(dst+104);maxz=load64(dst+112);any=1;
                    }else {
                        if load64(dst+72)<minx {minx=load64(dst+72);}
                        if load64(dst+80)<miny {miny=load64(dst+80);}
                        if load64(dst+88)<minz {minz=load64(dst+88);}
                        if load64(dst+96)>maxx {maxx=load64(dst+96);}
                        if load64(dst+104)>maxy {maxy=load64(dst+104);}
                        if load64(dst+112)>maxz {maxz=load64(dst+112);}
                    }
                    out_t=out_t+1;
                }
                i=i+1;
            }
            if any {
                let root=puppy_col_bvh_build(tbuf,first,out_t-first,vbuf,next_node,0);
                let box=bbuf+out_b*72;
                store64(box,first);store64(box+8,out_t-first);
                store64(box+16,minx);store64(box+24,miny);store64(box+32,minz);
                store64(box+40,maxx);store64(box+48,maxy);store64(box+56,maxz);
                store64(box+64,root);
                out_b=out_b+1;
            }
        }
        p=p+1;
    }
    puppy_col_obs_tris=tbuf;puppy_col_obs_count=out_t;puppy_col_obs_bytes=tbytes;
    puppy_col_obs_bvh=vbuf;puppy_col_obs_bvh_bytes=vbytes;
    puppy_col_obs_boxes=bbuf;puppy_col_obs_bcount=out_b;puppy_col_obs_bbytes=bbytes;
    return 1;
}
fn puppy_col_prepare_from_hover_group(project,group_mask,group_count) {
    puppy_col_free();
    if !puppy_hover_verts || !puppy_hover_tris || !puppy_hover_tri_count || !group_mask || group_count<=0 {return 0;}
    let flags=puppy_col_part_enabled_table(project,group_count);
    let active_mask=m_take(group_count);let any_active=0;let i=0;
    while i<group_count {
        let on=load8(group_mask+i) && load8(flags+i);
        store8(active_mask+i,on);if on {any_active=1;}
        i=i+1;
    }
    if !any_active {return 0;}
    let total=puppy_hover_tri_count;let mov_cap=0;i=0;
    while i<total {
        let pidx=load64(puppy_hover_tris+i*72+48)>>32;
        if pidx>=0 && pidx<group_count && load8(active_mask+pidx) {mov_cap=mov_cap+1;}
        i=i+1;
    }
    if !mov_cap {return 0;}
    let mbytes=mov_cap*144;let mbuf=alloc(mbytes);if mbuf<=0 {return 0;}
    let mvbytes=mov_cap*2*64;let mvbuf=alloc(mvbytes);
    if mvbuf<=0 {syscall(11,mbuf,mbytes,0,0,0,0);return 0;}
    let out_m=0;let any=0;i=0;
    while i<total {
        let row=puppy_hover_tris+i*72;
        let pidx=load64(row+48)>>32;
        if pidx>=0 && pidx<group_count && load8(active_mask+pidx) {
            let v0=puppy_hover_verts+load64(row)*24;
            let v1=puppy_hover_verts+load64(row+8)*24;
            let v2=puppy_hover_verts+load64(row+16)*24;
            let dst=mbuf+out_m*144;
            puppy_col_store_tri(dst,load64(v0),load64(v0+8),load64(v0+16),
                load64(v1),load64(v1+8),load64(v1+16),
                load64(v2),load64(v2+8),load64(v2+16));
            if !any {
                puppy_col_mov_minx=load64(dst+72);puppy_col_mov_miny=load64(dst+80);puppy_col_mov_minz=load64(dst+88);
                puppy_col_mov_maxx=load64(dst+96);puppy_col_mov_maxy=load64(dst+104);puppy_col_mov_maxz=load64(dst+112);any=1;
            }else {
                if load64(dst+72)<puppy_col_mov_minx {puppy_col_mov_minx=load64(dst+72);}
                if load64(dst+80)<puppy_col_mov_miny {puppy_col_mov_miny=load64(dst+80);}
                if load64(dst+88)<puppy_col_mov_minz {puppy_col_mov_minz=load64(dst+88);}
                if load64(dst+96)>puppy_col_mov_maxx {puppy_col_mov_maxx=load64(dst+96);}
                if load64(dst+104)>puppy_col_mov_maxy {puppy_col_mov_maxy=load64(dst+104);}
                if load64(dst+112)>puppy_col_mov_maxz {puppy_col_mov_maxz=load64(dst+112);}
            }
            out_m=out_m+1;
        }
        i=i+1;
    }
    let next_node=m_take(8);store64(next_node,0);
    puppy_col_mov_root=puppy_col_bvh_build(mbuf,0,out_m,mvbuf,next_node,0);
    puppy_col_mov_tris=mbuf;puppy_col_mov_count=out_m;puppy_col_mov_bytes=mbytes;
    puppy_col_mov_bvh=mvbuf;puppy_col_mov_bvh_bytes=mvbytes;
    puppy_col_build_obstacles_from_hover(project,-1,group_mask,group_count);
    if !puppy_col_test(0,0,0) {
        puppy_col_safe_valid=1;puppy_col_safe_x=0;puppy_col_safe_y=0;puppy_col_safe_z=0;
    }
    return 1;
}
fn puppy_col_prepare_from_hover(project,moving_part_idx) {
    if moving_part_idx<0 {puppy_col_free();return 0;}
    let mask=m_take(moving_part_idx+1);gui__zero(mask,moving_part_idx+1);
    store8(mask+moving_part_idx,1);
    return puppy_col_prepare_from_hover_group(project,mask,moving_part_idx+1);
}
fn puppy_col_prepare_from_preview(project,mesh) {
    puppy_col_free();
    if !mesh {return 0;}
    let vlist=j_get(mesh,"vertices");let vcount=cg_j_count(vlist);
    let tcount=j_integer(mesh,"triangles");
    if !vcount || tcount<=0 {return 0;}
    let verts=m_take(vcount*24);let p=pc_first(vlist);let vi=0;
    while p && vi<vcount {
        let c=pc_first(p);let k=0;
        while k<3 && c {store64(verts+vi*24+k*8,cg_number(c));c=load64(c+24);k=k+1;}
        cg_error=0;p=load64(p+24);vi=vi+1;
    }
    let mbytes=tcount*144;let mbuf=alloc(mbytes);if mbuf<=0 {return 0;}
    let mvbytes=tcount*2*64;let mvbuf=alloc(mvbytes);
    if mvbuf<=0 {syscall(11,mbuf,mbytes,0,0,0,0);return 0;}
    let out_m=0;let any=0;let part=pc_first(j_get(mesh,"parts"));
    while part && out_m<tcount {
        let id=pc_first(j_get(part,"triangles"));
        while id && load64(id+24) && load64(load64(id+24)+24) && out_m<tcount {
            let i0=j_value(id);let id1=load64(id+24);let i1=j_value(id1);
            let id2=load64(id1+24);let i2=j_value(id2);id=load64(id2+24);
            if i0>=0 && i0<vcount && i1>=0 && i1<vcount && i2>=0 && i2<vcount {
                let v0=verts+i0*24;let v1=verts+i1*24;let v2=verts+i2*24;
                let dst=mbuf+out_m*144;
                puppy_col_store_tri(dst,load64(v0),load64(v0+8),load64(v0+16),
                    load64(v1),load64(v1+8),load64(v1+16),
                    load64(v2),load64(v2+8),load64(v2+16));
                if !any {
                    puppy_col_mov_minx=load64(dst+72);puppy_col_mov_miny=load64(dst+80);puppy_col_mov_minz=load64(dst+88);
                    puppy_col_mov_maxx=load64(dst+96);puppy_col_mov_maxy=load64(dst+104);puppy_col_mov_maxz=load64(dst+112);any=1;
                }else {
                    if load64(dst+72)<puppy_col_mov_minx {puppy_col_mov_minx=load64(dst+72);}
                    if load64(dst+80)<puppy_col_mov_miny {puppy_col_mov_miny=load64(dst+80);}
                    if load64(dst+88)<puppy_col_mov_minz {puppy_col_mov_minz=load64(dst+88);}
                    if load64(dst+96)>puppy_col_mov_maxx {puppy_col_mov_maxx=load64(dst+96);}
                    if load64(dst+104)>puppy_col_mov_maxy {puppy_col_mov_maxy=load64(dst+104);}
                    if load64(dst+112)>puppy_col_mov_maxz {puppy_col_mov_maxz=load64(dst+112);}
                }
                out_m=out_m+1;
            }
        }
        part=load64(part+24);
    }
    if !out_m {syscall(11,mbuf,mbytes,0,0,0,0);syscall(11,mvbuf,mvbytes,0,0,0,0);return 0;}
    let next_node=m_take(8);store64(next_node,0);
    puppy_col_mov_root=puppy_col_bvh_build(mbuf,0,out_m,mvbuf,next_node,0);
    puppy_col_mov_tris=mbuf;puppy_col_mov_count=out_m;puppy_col_mov_bytes=mbytes;
    puppy_col_mov_bvh=mvbuf;puppy_col_mov_bvh_bytes=mvbytes;
    if !puppy_empty {puppy_col_build_obstacles_from_hover(project,-1,0,0);}
    return 1;
}
fn puppy_col_cross_size(ax,ay,az,bx,by,bz) {
    let nx=f64_sub(f64_mul(ay,bz),f64_mul(az,by));
    let ny=f64_sub(f64_mul(az,bx),f64_mul(ax,bz));
    let nz=f64_sub(f64_mul(ax,by),f64_mul(ay,bx));
    return f64_add(f64_add(nx&0x7fffffffffffffff,ny&0x7fffffffffffffff),nz&0x7fffffffffffffff);
}

// Signed volume of an endpoint against the face is dot(s,cross(e1,e2)).
// World vertices are rounded independently to integer nm. Bound the
// resulting error using the three gradients of that triple product. A
// fixed angular cutoff would depend on edge length and miss narrow faces.
fn puppy_col_clear_side(volume,face,sx,sy,sz,e1x,e1y,e1z,e2x,e2y,e2z) {
    let a=puppy_col_cross_size(sx,sy,sz,e1x,e1y,e1z);
    let b=puppy_col_cross_size(sx,sy,sz,e2x,e2y,e2z);
    let bound=f64_mul(0x4010000000000000,f64_add(face,f64_add(a,b)));
    return f64_lt(bound,volume&0x7fffffffffffffff);
}

fn puppy_col_seg_tri(p0x,p0y,p0z,p1x,p1y,p1z,v0x,v0y,v0z,v1x,v1y,v1z,v2x,v2y,v2z) {
    let dx=puppy_col_f64_from_i64(p1x-p0x);let dy=puppy_col_f64_from_i64(p1y-p0y);let dz=puppy_col_f64_from_i64(p1z-p0z);
    let e1x=puppy_col_f64_from_i64(v1x-v0x);let e1y=puppy_col_f64_from_i64(v1y-v0y);let e1z=puppy_col_f64_from_i64(v1z-v0z);
    let e2x=puppy_col_f64_from_i64(v2x-v0x);let e2y=puppy_col_f64_from_i64(v2y-v0y);let e2z=puppy_col_f64_from_i64(v2z-v0z);
    let hx=f64_sub(f64_mul(dy,e2z),f64_mul(dz,e2y));
    let hy=f64_sub(f64_mul(dz,e2x),f64_mul(dx,e2z));
    let hz=f64_sub(f64_mul(dx,e2y),f64_mul(dy,e2x));
    let det=f64_add(f64_add(f64_mul(e1x,hx),f64_mul(e1y,hy)),f64_mul(e1z,hz));
    if f64_lt(det&0x7fffffffffffffff,0x408f400000000000) {return 0;}
    let neg=(det>>63)!=0;
    let lo_d=f64_mul(0x3f1a36e2eb1c432d,det);
    let hi_d=f64_mul(0x3fefff2e48e8a71e,det);
    if neg {let tmp=lo_d;lo_d=hi_d;hi_d=tmp;}
    let sx=puppy_col_f64_from_i64(p0x-v0x);let sy=puppy_col_f64_from_i64(p0y-v0y);let sz=puppy_col_f64_from_i64(p0z-v0z);
    let u_num=f64_add(f64_add(f64_mul(sx,hx),f64_mul(sy,hy)),f64_mul(sz,hz));
    if !f64_lt(lo_d,u_num) || !f64_lt(u_num,hi_d) {return 0;}
    let qx=f64_sub(f64_mul(sy,e1z),f64_mul(sz,e1y));
    let qy=f64_sub(f64_mul(sz,e1x),f64_mul(sx,e1z));
    let qz=f64_sub(f64_mul(sx,e1y),f64_mul(sy,e1x));
    let v_num=f64_add(f64_add(f64_mul(dx,qx),f64_mul(dy,qy)),f64_mul(dz,qz));
    if neg {
        if !f64_lt(v_num,hi_d) || !f64_lt(lo_d,f64_add(u_num,v_num)) {return 0;}
    }else {
        if !f64_lt(lo_d,v_num) || !f64_lt(f64_add(u_num,v_num),hi_d) {return 0;}
    }
    let t_num=f64_add(f64_add(f64_mul(e2x,qx),f64_mul(e2y,qy)),f64_mul(e2z,qz));
    if !f64_lt(lo_d,t_num) || !f64_lt(t_num,hi_d) {return 0;}
    // Test only candidate hits. Both endpoints must lie clearly on
    // opposite sides, even when rotated mounting faces share a plane.
    let face=puppy_col_cross_size(e1x,e1y,e1z,e2x,e2y,e2z);
    if !puppy_col_clear_side(t_num,face,sx,sy,sz,e1x,e1y,e1z,e2x,e2y,e2z) {return 0;}
    let rest=f64_sub(det,t_num);
    return puppy_col_clear_side(rest,face,f64_add(sx,dx),f64_add(sy,dy),f64_add(sz,dz),e1x,e1y,e1z,e2x,e2y,e2z);
}
fn puppy_col_axis_sep(nx,ny,nz,a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z,b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z) {
    let sx=nx/1000;let sy=ny/1000;let sz=nz/1000;
    if !sx && !sy && !sz {return 0;}
    let dx0=(a0x-b0x)/1000;let dy0=(a0y-b0y)/1000;let dz0=(a0z-b0z)/1000;
    let dx1=(a1x-b0x)/1000;let dy1=(a1y-b0y)/1000;let dz1=(a1z-b0z)/1000;
    let dx2=(a2x-b0x)/1000;let dy2=(a2y-b0y)/1000;let dz2=(a2z-b0z)/1000;
    let ex1=(b1x-b0x)/1000;let ey1=(b1y-b0y)/1000;let ez1=(b1z-b0z)/1000;
    let ex2=(b2x-b0x)/1000;let ey2=(b2y-b0y)/1000;let ez2=(b2z-b0z)/1000;
    let a0=sx*dx0+sy*dy0+sz*dz0;let a1=sx*dx1+sy*dy1+sz*dz1;let a2=sx*dx2+sy*dy2+sz*dz2;
    let b1=sx*ex1+sy*ey1+sz*ez1;let b2=sx*ex2+sy*ey2+sz*ez2;
    let alo=a0;if a1<alo {alo=a1;}if a2<alo {alo=a2;}
    let ahi=a0;if a1>ahi {ahi=a1;}if a2>ahi {ahi=a2;}
    let blo=0;if b1<blo {blo=b1;}if b2<blo {blo=b2;}
    let bhi=0;if b1>bhi {bhi=b1;}if b2>bhi {bhi=b2;}
    let span=cg_abs(dx0);
    if cg_abs(dy0)>span {span=cg_abs(dy0);}if cg_abs(dz0)>span {span=cg_abs(dz0);}
    if cg_abs(dx1)>span {span=cg_abs(dx1);}if cg_abs(dy1)>span {span=cg_abs(dy1);}if cg_abs(dz1)>span {span=cg_abs(dz1);}
    if cg_abs(dx2)>span {span=cg_abs(dx2);}if cg_abs(dy2)>span {span=cg_abs(dy2);}if cg_abs(dz2)>span {span=cg_abs(dz2);}
    if cg_abs(ex1)>span {span=cg_abs(ex1);}if cg_abs(ey1)>span {span=cg_abs(ey1);}if cg_abs(ez1)>span {span=cg_abs(ez1);}
    if cg_abs(ex2)>span {span=cg_abs(ex2);}if cg_abs(ey2)>span {span=cg_abs(ey2);}if cg_abs(ez2)>span {span=cg_abs(ez2);}
    let pad=4000000+span*16;
    return alo>bhi+pad || ahi<blo-pad;
}
fn puppy_col_edge_hits_box(p0x,p0y,p0z,p1x,p1y,p1z,bx0,by0,bz0,bx1,by1,bz1) {
    let lo=p0x;let hi=p1x;if p1x<p0x {lo=p1x;hi=p0x;}
    if hi<bx0 || lo>bx1 {return 0;}
    lo=p0y;hi=p1y;if p1y<p0y {lo=p1y;hi=p0y;}
    if hi<by0 || lo>by1 {return 0;}
    lo=p0z;hi=p1z;if p1z<p0z {lo=p1z;hi=p0z;}
    return hi>=bz0 && lo<=bz1;
}
fn puppy_col_tri_hit_ex(mt,tx,ty,tz,ot,near_ptr) {
    let a0x=load64(mt)+tx;let a0y=load64(mt+8)+ty;let a0z=load64(mt+16)+tz;
    let a1x=load64(mt+24)+tx;let a1y=load64(mt+32)+ty;let a1z=load64(mt+40)+tz;
    let a2x=load64(mt+48)+tx;let a2y=load64(mt+56)+ty;let a2z=load64(mt+64)+tz;
    let b0x=load64(ot);let b0y=load64(ot+8);let b0z=load64(ot+16);
    let b1x=load64(ot+24);let b1y=load64(ot+32);let b1z=load64(ot+40);
    let b2x=load64(ot+48);let b2y=load64(ot+56);let b2z=load64(ot+64);
    if puppy_col_axis_sep(load64(ot+120),load64(ot+128),load64(ot+136),a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z,b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z) {return 0;}
    if puppy_col_axis_sep(load64(mt+120),load64(mt+128),load64(mt+136),b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z,a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z) {return 0;}
    if near_ptr {store64(near_ptr,1);}
    let bx0=load64(ot+72);let by0=load64(ot+80);let bz0=load64(ot+88);
    let bx1=load64(ot+96);let by1=load64(ot+104);let bz1=load64(ot+112);
    if puppy_col_edge_hits_box(a0x,a0y,a0z,a1x,a1y,a1z,bx0,by0,bz0,bx1,by1,bz1)
        && puppy_col_seg_tri(a0x,a0y,a0z,a1x,a1y,a1z,b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z) {return 1;}
    if puppy_col_edge_hits_box(a1x,a1y,a1z,a2x,a2y,a2z,bx0,by0,bz0,bx1,by1,bz1)
        && puppy_col_seg_tri(a1x,a1y,a1z,a2x,a2y,a2z,b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z) {return 1;}
    if puppy_col_edge_hits_box(a2x,a2y,a2z,a0x,a0y,a0z,bx0,by0,bz0,bx1,by1,bz1)
        && puppy_col_seg_tri(a2x,a2y,a2z,a0x,a0y,a0z,b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z) {return 1;}
    let ax0=load64(mt+72)+tx;let ay0=load64(mt+80)+ty;let az0=load64(mt+88)+tz;
    let ax1=load64(mt+96)+tx;let ay1=load64(mt+104)+ty;let az1=load64(mt+112)+tz;
    if puppy_col_edge_hits_box(b0x,b0y,b0z,b1x,b1y,b1z,ax0,ay0,az0,ax1,ay1,az1)
        && puppy_col_seg_tri(b0x,b0y,b0z,b1x,b1y,b1z,a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z) {return 1;}
    if puppy_col_edge_hits_box(b1x,b1y,b1z,b2x,b2y,b2z,ax0,ay0,az0,ax1,ay1,az1)
        && puppy_col_seg_tri(b1x,b1y,b1z,b2x,b2y,b2z,a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z) {return 1;}
    if puppy_col_edge_hits_box(b2x,b2y,b2z,b0x,b0y,b0z,ax0,ay0,az0,ax1,ay1,az1)
        && puppy_col_seg_tri(b2x,b2y,b2z,b0x,b0y,b0z,a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z) {return 1;}
    return 0;
}
fn puppy_col_tri_hit(mt,tx,ty,tz,ot) {
    return puppy_col_tri_hit_ex(mt,tx,ty,tz,ot,0);
}
fn puppy_col_bvh_overlap(mroot,oroot,tx,ty,tz) {
    let stack=m_take(512*16);
    store64(stack,mroot);store64(stack+8,oroot);let sp=1;let iter=0;
    while sp>0 {
        iter=iter+1;
        if !(iter&255) && puppy_col_deadline && gui_ticks()>puppy_col_deadline {
            puppy_col_timed_out=1;return 1;
        }
        sp=sp-1;
        let mi=load64(stack+sp*16);let oi=load64(stack+sp*16+8);
        let mn=puppy_col_mov_bvh+mi*64;let on=puppy_col_obs_bvh+oi*64;
        if load64(mn+24)+tx>=load64(on) && load64(mn)+tx<=load64(on+24)
            && load64(mn+32)+ty>=load64(on+8) && load64(mn+8)+ty<=load64(on+32)
            && load64(mn+40)+tz>=load64(on+16) && load64(mn+16)+tz<=load64(on+40) {
            let ml=load64(mn+48);let ol=load64(on+48);
            if ml<0 && ol<0 {
                let mc=-ml;let mf=load64(mn+56);
                let oc=-ol;let of=load64(on+56);
                let a=0;
                while a<mc {
                    let mt=puppy_col_mov_tris+(mf+a)*144;
                    let tminx=load64(mt+72)+tx;let tminy=load64(mt+80)+ty;let tminz=load64(mt+88)+tz;
                    let tmaxx=load64(mt+96)+tx;let tmaxy=load64(mt+104)+ty;let tmaxz=load64(mt+112)+tz;
                    let b=0;
                    while b<oc {
                        let ot=puppy_col_obs_tris+(of+b)*144;
                        if tmaxx>=load64(ot+72) && tminx<=load64(ot+96)
                            && tmaxy>=load64(ot+80) && tminy<=load64(ot+104)
                            && tmaxz>=load64(ot+88) && tminz<=load64(ot+112) {
                            if puppy_col_tri_hit(mt,tx,ty,tz,ot) {return 1;}
                        }
                        b=b+1;
                    }
                    a=a+1;
                }
            }else if sp<510 {
                let descend_m=0;
                if ol<0 {descend_m=1;}
                else if ml>=0 {
                    let msize=(load64(mn+24)-load64(mn))+(load64(mn+32)-load64(mn+8))+(load64(mn+40)-load64(mn+16));
                    let osize=(load64(on+24)-load64(on))+(load64(on+32)-load64(on+8))+(load64(on+40)-load64(on+16));
                    if msize>=osize {descend_m=1;}
                }
                if descend_m {
                    store64(stack+sp*16,ml);store64(stack+sp*16+8,oi);sp=sp+1;
                    store64(stack+sp*16,load64(mn+56));store64(stack+sp*16+8,oi);sp=sp+1;
                }else {
                    store64(stack+sp*16,mi);store64(stack+sp*16+8,ol);sp=sp+1;
                    store64(stack+sp*16,mi);store64(stack+sp*16+8,load64(on+56));sp=sp+1;
                }
            }
        }
    }
    return 0;
}
fn puppy_col_point_inside(px,py,pz,tris,bvh,root,tx,ty,tz) {
    let dx=0x412e848600000000;let dy=0x41135cdc00000000;let dz=0x410a16b800000000;
    if !puppy_col_pi_stack {puppy_col_pi_stack=alloc(512);}
    let stack=puppy_col_pi_stack;
    store64(stack,root);let sp=1;let hits=0;
    while sp>0 {
        sp=sp-1;
        let ni=load64(stack+sp*8);
        let nd=bvh+ni*64;
        let maxx=load64(nd+24)+tx;let maxy=load64(nd+32)+ty;let maxz=load64(nd+40)+tz;
        if maxx>=px && maxy>=py && maxz>=pz {
            let ax0=load64(nd)+tx-px;if ax0<0 {ax0=0;}
            let ay0=load64(nd+8)+ty-py;if ay0<0 {ay0=0;}
            let az0=load64(nd+16)+tz-pz;if az0<0 {az0=0;}
            let ax1=maxx-px;let ay1=maxy-py;let az1=maxz-pz;
            if ax0*317239<=ay1*1000003 && ax0*213719<=az1*1000003
                && ay0*1000003<=ax1*317239 && ay0*213719<=az1*317239
                && az0*1000003<=ax1*213719 && az0*317239<=ay1*213719 {
                let left=load64(nd+48);
                if left<0 {
                    let count=-left;let first=load64(nd+56);let i=0;
                    while i<count {
                        let tr=tris+(first+i)*144;
                        let tmax_x=load64(tr+96)+tx;let tmax_y=load64(tr+104)+ty;let tmax_z=load64(tr+112)+tz;
                        if tmax_x>=px && tmax_y>=py && tmax_z>=pz {
                            let bx0=load64(tr+72)+tx-px;if bx0<0 {bx0=0;}
                            let by0=load64(tr+80)+ty-py;if by0<0 {by0=0;}
                            let bz0=load64(tr+88)+tz-pz;if bz0<0 {bz0=0;}
                            let bx1=tmax_x-px;let by1=tmax_y-py;let bz1=tmax_z-pz;
                            if bx0*317239<=by1*1000003 && bx0*213719<=bz1*1000003
                                && by0*1000003<=bx1*317239 && by0*213719<=bz1*317239
                                && bz0*1000003<=bx1*213719 && bz0*317239<=by1*213719 {
                                let v0x=load64(tr)+tx;let v0y=load64(tr+8)+ty;let v0z=load64(tr+16)+tz;
                                let v1x=load64(tr+24)+tx;let v1y=load64(tr+32)+ty;let v1z=load64(tr+40)+tz;
                                let v2x=load64(tr+48)+tx;let v2y=load64(tr+56)+ty;let v2z=load64(tr+64)+tz;
                                let e1x=puppy_col_f64_from_i64(v1x-v0x);let e1y=puppy_col_f64_from_i64(v1y-v0y);let e1z=puppy_col_f64_from_i64(v1z-v0z);
                                let e2x=puppy_col_f64_from_i64(v2x-v0x);let e2y=puppy_col_f64_from_i64(v2y-v0y);let e2z=puppy_col_f64_from_i64(v2z-v0z);
                                let hx=f64_sub(f64_mul(dy,e2z),f64_mul(dz,e2y));
                                let hy=f64_sub(f64_mul(dz,e2x),f64_mul(dx,e2z));
                                let hz=f64_sub(f64_mul(dx,e2y),f64_mul(dy,e2x));
                                let det=f64_add(f64_add(f64_mul(e1x,hx),f64_mul(e1y,hy)),f64_mul(e1z,hz));
                                if !f64_lt(det&0x7fffffffffffffff,0x408f400000000000) {
                                    let neg=(det>>63)!=0;
                                    let sx=puppy_col_f64_from_i64(px-v0x);let sy=puppy_col_f64_from_i64(py-v0y);let sz=puppy_col_f64_from_i64(pz-v0z);
                                    let u_num=f64_add(f64_add(f64_mul(sx,hx),f64_mul(sy,hy)),f64_mul(sz,hz));
                                    let u_ok=0;
                                    if neg {u_ok=!f64_lt(0,u_num) && !f64_lt(u_num,det);}
                                    else {u_ok=!f64_lt(u_num,0) && !f64_lt(det,u_num);}
                                    if u_ok {
                                        let qx=f64_sub(f64_mul(sy,e1z),f64_mul(sz,e1y));
                                        let qy=f64_sub(f64_mul(sz,e1x),f64_mul(sx,e1z));
                                        let qz=f64_sub(f64_mul(sx,e1y),f64_mul(sy,e1x));
                                        let v_num=f64_add(f64_add(f64_mul(dx,qx),f64_mul(dy,qy)),f64_mul(dz,qz));
                                        let v_ok=0;
                                        if neg {v_ok=!f64_lt(0,v_num) && !f64_lt(f64_add(u_num,v_num),det);}
                                        else {v_ok=!f64_lt(v_num,0) && !f64_lt(det,f64_add(u_num,v_num));}
                                        if v_ok {
                                            let t_num=f64_add(f64_add(f64_mul(e2x,qx),f64_mul(e2y,qy)),f64_mul(e2z,qz));
                                            if (neg && f64_lt(t_num,0)) || (!neg && f64_lt(0,t_num)) {hits=hits+1;}
                                        }
                                    }
                                }
                            }
                        }
                        i=i+1;
                    }
                }else if sp<62 {
                    store64(stack+sp*8,left);sp=sp+1;
                    store64(stack+sp*8,load64(nd+56));sp=sp+1;
                }
            }
        }
    }
    return hits&1;
}
fn puppy_col_tri_centroid_hit(tr,stx,sty,stz,bminx,bminy,bminz,bmaxx,bmaxy,bmaxz,tris,bvh,root,ttx,tty,ttz) {
    let nudge=2000;
    let px=(load64(tr)+load64(tr+24)+load64(tr+48))/3+stx-load64(tr+120)*nudge/1000000000;
    if px<=bminx || px>=bmaxx {return 0;}
    let py=(load64(tr+8)+load64(tr+32)+load64(tr+56))/3+sty-load64(tr+128)*nudge/1000000000;
    if py<=bminy || py>=bmaxy {return 0;}
    let pz=(load64(tr+16)+load64(tr+40)+load64(tr+64))/3+stz-load64(tr+136)*nudge/1000000000;
    if pz<=bminz || pz>=bmaxz {return 0;}
    return puppy_col_point_inside(px,py,pz,tris,bvh,root,ttx,tty,ttz);
}
fn puppy_col_bvh_samples(src_tris,src_bvh,src_root,stx,sty,stz,bminx,bminy,bminz,bmaxx,bmaxy,bmaxz,dst_tris,dst_bvh,dst_root,ttx,tty,ttz) {
    let stack=m_take(64*8);
    store64(stack,src_root);let sp=1;let tested=0;
    while sp>0 && tested<48 {
        sp=sp-1;
        let ni=load64(stack+sp*8);
        let nd=src_bvh+ni*64;
        if load64(nd+24)+stx>=bminx && load64(nd)+stx<=bmaxx
            && load64(nd+32)+sty>=bminy && load64(nd+8)+sty<=bmaxy
            && load64(nd+40)+stz>=bminz && load64(nd+16)+stz<=bmaxz {
            let left=load64(nd+48);
            if left<0 {
                let count=-left;let first=load64(nd+56);let i=0;
                while i<count && tested<48 {
                    let tr=src_tris+(first+i)*144;
                    if load64(tr+96)+stx>=bminx && load64(tr+72)+stx<=bmaxx
                        && load64(tr+104)+sty>=bminy && load64(tr+80)+sty<=bmaxy
                        && load64(tr+112)+stz>=bminz && load64(tr+88)+stz<=bmaxz {
                        if puppy_col_tri_centroid_hit(tr,stx,sty,stz,bminx,bminy,bminz,bmaxx,bmaxy,bmaxz,dst_tris,dst_bvh,dst_root,ttx,tty,ttz) {return 1;}
                        tested=tested+1;
                    }
                    i=i+1;
                }
            }else if sp<62 {
                store64(stack+sp*8,left);sp=sp+1;
                store64(stack+sp*8,load64(nd+56));sp=sp+1;
            }
        }
    }
    return 0;
}
fn puppy_col_test(tx,ty,tz) {
    if !puppy_col_mov_count || !puppy_col_obs_bcount {return 0;}
    if puppy_col_deadline && gui_ticks()>puppy_col_deadline {puppy_col_timed_out=1;return 1;}
    let tol=2000;
    let mminx=puppy_col_mov_minx+tx;let mminy=puppy_col_mov_miny+ty;let mminz=puppy_col_mov_minz+tz;
    let mmaxx=puppy_col_mov_maxx+tx;let mmaxy=puppy_col_mov_maxy+ty;let mmaxz=puppy_col_mov_maxz+tz;
    let mark=m_mark();
    let b=0;
    while b<puppy_col_obs_bcount {
        let box=puppy_col_obs_boxes+b*72;
        let ominx=load64(box+16);let ominy=load64(box+24);let ominz=load64(box+32);
        let omaxx=load64(box+40);let omaxy=load64(box+48);let omaxz=load64(box+56);
        if mmaxx>ominx+tol && mminx+tol<omaxx && mmaxy>ominy+tol && mminy+tol<omaxy && mmaxz>ominz+tol && mminz+tol<omaxz {
            let ofirst=load64(box);let oroot=load64(box+64);
            // 1. Dual-BVH strict edge-vs-triangle piercing.
            if puppy_col_bvh_overlap(puppy_col_mov_root,oroot,tx,ty,tz) {m_reset(mark);return 1;}
            // 2. Center of AABB overlap box (2 BVH ray casts: catches coplanar/box/corner/nested overlaps immediately).
            let iminx=mminx;if ominx>iminx {iminx=ominx;}
            let iminy=mminy;if ominy>iminy {iminy=ominy;}
            let iminz=mminz;if ominz>iminz {iminz=ominz;}
            let imaxx=mmaxx;if omaxx<imaxx {imaxx=omaxx;}
            let imaxy=mmaxy;if omaxy<imaxy {imaxy=omaxy;}
            let imaxz=mmaxz;if omaxz<imaxz {imaxz=omaxz;}
            let midx=iminx/2+imaxx/2;let midy=iminy/2+imaxy/2;let midz=iminz/2+imaxz/2;
            if puppy_col_point_inside(midx,midy,midz,puppy_col_obs_tris,puppy_col_obs_bvh,oroot,0,0,0)
                && puppy_col_point_inside(midx,midy,midz,puppy_col_mov_tris,puppy_col_mov_bvh,puppy_col_mov_root,tx,ty,tz) {
                m_reset(mark);return 1;
            }
            // 3. Representative containment points (off-center nested solids).
            if puppy_col_tri_centroid_hit(puppy_col_mov_tris,tx,ty,tz,ominx,ominy,ominz,omaxx,omaxy,omaxz,puppy_col_obs_tris,puppy_col_obs_bvh,oroot,0,0,0) {
                m_reset(mark);return 1;
            }
            if puppy_col_tri_centroid_hit(puppy_col_obs_tris+ofirst*144,0,0,0,mminx,mminy,mminz,mmaxx,mmaxy,mmaxz,puppy_col_mov_tris,puppy_col_mov_bvh,puppy_col_mov_root,tx,ty,tz) {
                m_reset(mark);return 1;
            }
            // 4. BVH-filtered inward centroids for overlapping boundary triangles.
            if puppy_col_bvh_samples(puppy_col_mov_tris,puppy_col_mov_bvh,puppy_col_mov_root,tx,ty,tz,ominx,ominy,ominz,omaxx,omaxy,omaxz,puppy_col_obs_tris,puppy_col_obs_bvh,oroot,0,0,0) {
                m_reset(mark);return 1;
            }
            if puppy_col_bvh_samples(puppy_col_obs_tris,puppy_col_obs_bvh,oroot,0,0,0,mminx,mminy,mminz,mmaxx,mmaxy,mmaxz,puppy_col_mov_tris,puppy_col_mov_bvh,puppy_col_mov_root,tx,ty,tz) {
                m_reset(mark);return 1;
            }
        }
        b=b+1;
    }
    m_reset(mark);
    return 0;
}
fn puppy_col_sweep(sx,sy,sz,ex,ey,ez,out,try_end) {
    let dx=ex-sx;let dy=ey-sy;let dz=ez-sz;
    let span=cg_abs(dx);if cg_abs(dy)>span {span=cg_abs(dy);}if cg_abs(dz)>span {span=cg_abs(dz);}
    if span<2000 || puppy_col_timed_out {
        store64(out,sx);store64(out+8,sy);store64(out+16,sz);
        return 0;
    }
    if try_end && !puppy_col_test(ex,ey,ez) {
        store64(out,ex);store64(out+8,ey);store64(out+16,ez);
        return 1024;
    }
    let lo=0;let hi=1024;let step=0;
    while step<10 && !puppy_col_timed_out && span*(hi-lo)/1024>=4000 {
        let mid=(lo+hi)/2;
        let mx=sx+dx*mid/1024;
        let my=sy+dy*mid/1024;
        let mz=sz+dz*mid/1024;
        if puppy_col_test(mx,my,mz) {hi=mid;}else {lo=mid;}
        step=step+1;
    }
    store64(out,sx+dx*lo/1024);
    store64(out+8,sy+dy*lo/1024);
    store64(out+16,sz+dz*lo/1024);
    return lo;
}
fn puppy_col_pushout(wx,wy,wz,out) {
    let best_d=0x7fffffffffffffff;let found=0;
    let bx=wx;let by=wy;let bz=wz;let gap=20000;
    let b=0;
    while b<puppy_col_obs_bcount && !puppy_col_timed_out {
        let box=puppy_col_obs_boxes+b*72;
        let ominx=load64(box+16);let ominy=load64(box+24);let ominz=load64(box+32);
        let omaxx=load64(box+40);let omaxy=load64(box+48);let omaxz=load64(box+56);
        if puppy_col_mov_maxx+wx>ominx && puppy_col_mov_minx+wx<omaxx
            && puppy_col_mov_maxy+wy>ominy && puppy_col_mov_miny+wy<omaxy
            && puppy_col_mov_maxz+wz>ominz && puppy_col_mov_minz+wz<omaxz {
            let cands=m_take(6*32);
            // +X, -X, +Y, -Y, +Z, -Z with Manhattan distance stored at +24
            store64(cands,omaxx-puppy_col_mov_minx+gap);store64(cands+8,wy);store64(cands+16,wz);
            store64(cands+32,ominx-puppy_col_mov_maxx-gap);store64(cands+40,wy);store64(cands+48,wz);
            store64(cands+64,wx);store64(cands+72,omaxy-puppy_col_mov_miny+gap);store64(cands+80,wz);
            store64(cands+96,wx);store64(cands+104,ominy-puppy_col_mov_maxy-gap);store64(cands+112,wz);
            store64(cands+128,wx);store64(cands+136,wy);store64(cands+144,omaxz-puppy_col_mov_minz+gap);
            store64(cands+160,wx);store64(cands+168,wy);store64(cands+176,ominz-puppy_col_mov_maxz-gap);
            let k=0;
            while k<6 {
                let c=cands+k*32;
                store64(c+24,cg_abs(load64(c)-wx)+cg_abs(load64(c+8)-wy)+cg_abs(load64(c+16)-wz));
                k=k+1;
            }
            // Sort 6 candidates by ascending distance so the nearest clear surface is found first.
            let i=1;
            while i<6 {
                let j=i;
                while j>0 && load64(cands+j*32+24)<load64(cands+(j-1)*32+24) {
                    let s=0;
                    while s<32 {
                        let tmp=load64(cands+j*32+s);
                        store64(cands+j*32+s,load64(cands+(j-1)*32+s));
                        store64(cands+(j-1)*32+s,tmp);
                        s=s+8;
                    }
                    j=j-1;
                }
                i=i+1;
            }
            let refined_count=0;
            k=0;
            while k<6 && refined_count<2 && !puppy_col_timed_out {
                let c=cands+k*32;
                let cx=load64(c);let cy=load64(c+8);let cz=load64(c+16);
                if !puppy_col_test(cx,cy,cz) {
                    let refined=m_take(24);
                    puppy_col_sweep(cx,cy,cz,wx,wy,wz,refined,0);
                    let rx=load64(refined);let ry=load64(refined+8);let rz=load64(refined+16);
                    let rdist=cg_abs(rx-wx)+cg_abs(ry-wy)+cg_abs(rz-wz);
                    if rdist<best_d {best_d=rdist;bx=rx;by=ry;bz=rz;found=1;}
                    refined_count=refined_count+1;
                }
                k=k+1;
            }
        }
        b=b+1;
    }
    if !found {return 0;}
    store64(out,bx);store64(out+8,by);store64(out+16,bz);
    return 1;
}
fn puppy_col_resolve(wx,wy,wz,out) {
    if !puppy_collision_mode || !puppy_col_mov_count || !puppy_col_obs_bcount {
        store64(out,wx);store64(out+8,wy);store64(out+16,wz);
        puppy_collision_hit=0;return 0;
    }
    puppy_col_deadline=gui_ticks()+12;
    puppy_col_timed_out=0;
    if !puppy_col_test(wx,wy,wz) {
        puppy_col_deadline=0;
        store64(out,wx);store64(out+8,wy);store64(out+16,wz);
        puppy_col_safe_valid=1;puppy_col_safe_x=wx;puppy_col_safe_y=wy;puppy_col_safe_z=wz;
        puppy_collision_hit=0;return 0;
    }
    puppy_collision_hit=1;
    if puppy_col_safe_valid {
        let cur=m_take(24);
        puppy_col_sweep(puppy_col_safe_x,puppy_col_safe_y,puppy_col_safe_z,wx,wy,wz,cur,0);
        let cx=load64(cur);let cy=load64(cur+8);let cz=load64(cur+16);
        let sx0=cx;let sy0=cy;let sz0=cz;
        // Slide smoothly along each remaining free axis (endpoint-checked first so free axes cost 1 test).
        if cx!=wx && !puppy_col_timed_out {
            puppy_col_sweep(cx,cy,cz,wx,cy,cz,cur,1);cx=load64(cur);
        }
        if cy!=wy && !puppy_col_timed_out {
            puppy_col_sweep(cx,cy,cz,cx,wy,cz,cur,1);cy=load64(cur+8);
        }
        if cz!=wz && !puppy_col_timed_out {
            puppy_col_sweep(cx,cy,cz,cx,cy,wz,cur,1);cz=load64(cur+16);
        }
        if cx!=wx && (cy!=sy0 || cz!=sz0) && !puppy_col_timed_out {
            puppy_col_sweep(cx,cy,cz,wx,cy,cz,cur,1);cx=load64(cur);
        }
        if cy!=wy && (cx!=sx0 || cz!=sz0) && !puppy_col_timed_out {
            puppy_col_sweep(cx,cy,cz,cx,wy,cz,cur,1);cy=load64(cur+8);
        }
        puppy_col_deadline=0;
        puppy_col_safe_x=cx;puppy_col_safe_y=cy;puppy_col_safe_z=cz;
        store64(out,cx);store64(out+8,cy);store64(out+16,cz);
        return 1;
    }
    if puppy_col_pushout(wx,wy,wz,out) {
        puppy_col_deadline=0;
        puppy_col_safe_valid=1;
        puppy_col_safe_x=load64(out);puppy_col_safe_y=load64(out+8);puppy_col_safe_z=load64(out+16);
        return 1;
    }
    puppy_col_deadline=0;
    store64(out,wx);store64(out+8,wy);store64(out+16,wz);
    return 1;
}

fn puppy_col_bvh_overlap_pair_ex(ta,ba,ra,tb,bb,rb,near_ptr) {
    let stack=m_take(512*16);
    store64(stack,ra);store64(stack+8,rb);let sp=1;
    while sp>0 {
        sp=sp-1;
        let ia=load64(stack+sp*16);let ib=load64(stack+sp*16+8);
        let na=ba+ia*64;let nb=bb+ib*64;
        if load64(na+24)>=load64(nb) && load64(na)<=load64(nb+24)
            && load64(na+32)>=load64(nb+8) && load64(na+8)<=load64(nb+32)
            && load64(na+40)>=load64(nb+16) && load64(na+16)<=load64(nb+40) {
            let la=load64(na+48);let lb=load64(nb+48);
            if la<0 && lb<0 {
                let ca=-la;let fa=load64(na+56);
                let cb=-lb;let fb=load64(nb+56);
                let a=0;
                while a<ca {
                    let mt=ta+(fa+a)*144;
                    let tminx=load64(mt+72);let tminy=load64(mt+80);let tminz=load64(mt+88);
                    let tmaxx=load64(mt+96);let tmaxy=load64(mt+104);let tmaxz=load64(mt+112);
                    let b=0;
                    while b<cb {
                        let ot=tb+(fb+b)*144;
                        if tmaxx>=load64(ot+72) && tminx<=load64(ot+96)
                            && tmaxy>=load64(ot+80) && tminy<=load64(ot+104)
                            && tmaxz>=load64(ot+88) && tminz<=load64(ot+112) {
                            if puppy_col_tri_hit_ex(mt,0,0,0,ot,near_ptr) {return 1;}
                        }
                        b=b+1;
                    }
                    a=a+1;
                }
            }else if sp<510 {
                let descend_a=0;
                if lb<0 {descend_a=1;}
                else if la>=0 {
                    let sa=(load64(na+24)-load64(na))+(load64(na+32)-load64(na+8))+(load64(na+40)-load64(na+16));
                    let sb=(load64(nb+24)-load64(nb))+(load64(nb+32)-load64(nb+8))+(load64(nb+40)-load64(nb+16));
                    if sa>=sb {descend_a=1;}
                }
                if descend_a {
                    store64(stack+sp*16,la);store64(stack+sp*16+8,ib);sp=sp+1;
                    store64(stack+sp*16,load64(na+56));store64(stack+sp*16+8,ib);sp=sp+1;
                }else {
                    store64(stack+sp*16,ia);store64(stack+sp*16+8,lb);sp=sp+1;
                    store64(stack+sp*16,ia);store64(stack+sp*16+8,load64(nb+56));sp=sp+1;
                }
            }
        }
    }
    return 0;
}

fn puppy_col_bvh_overlap_pair(ta,ba,ra,tb,bb,rb) {
    return puppy_col_bvh_overlap_pair_ex(ta,ba,ra,tb,bb,rb,0);
}

fn puppy_col_mesh_pair_overlap(ta,ba,ra,ax0,ay0,az0,ax1,ay1,az1,tb,bb,rb,bx0,by0,bz0,bx1,by1,bz1,tol) {
    if !ta || !tb {return 0;}
    if ax1<=bx0+tol || ax0+tol>=bx1 || ay1<=by0+tol || ay0+tol>=by1 || az1<=bz0+tol || az0+tol>=bz1 {
        return 0;
    }
    let mark=m_mark();
    if puppy_col_bvh_overlap_pair(ta,ba,ra,tb,bb,rb) {m_reset(mark);return 1;}
    let iminx=ax0;if bx0>iminx {iminx=bx0;}
    let iminy=ay0;if by0>iminy {iminy=by0;}
    let iminz=az0;if bz0>iminz {iminz=bz0;}
    let imaxx=ax1;if bx1<imaxx {imaxx=bx1;}
    let imaxy=ay1;if by1<imaxy {imaxy=by1;}
    let imaxz=az1;if bz1<imaxz {imaxz=bz1;}
    let midx=iminx/2+imaxx/2;let midy=iminy/2+imaxy/2;let midz=iminz/2+imaxz/2;
    if puppy_col_point_inside(midx,midy,midz,tb,bb,rb,0,0,0)
        && puppy_col_point_inside(midx,midy,midz,ta,ba,ra,0,0,0) {
        m_reset(mark);return 1;
    }
    if puppy_col_tri_centroid_hit(ta,0,0,0,bx0,by0,bz0,bx1,by1,bz1,tb,bb,rb,0,0,0) {m_reset(mark);return 1;}
    if puppy_col_tri_centroid_hit(tb,0,0,0,ax0,ay0,az0,ax1,ay1,az1,ta,ba,ra,0,0,0) {m_reset(mark);return 1;}
    if puppy_col_bvh_samples(ta,ba,ra,0,0,0,bx0,by0,bz0,bx1,by1,bz1,tb,bb,rb,0,0,0) {m_reset(mark);return 1;}
    if puppy_col_bvh_samples(tb,bb,rb,0,0,0,ax0,ay0,az0,ax1,ay1,az1,ta,ba,ra,0,0,0) {m_reset(mark);return 1;}
    m_reset(mark);
    return 0;
}

// --- Exact BVH Triangle-Mesh Minimum Distance (in nm, integer-first + f64) ---
fn puppy_col_f64_mm(nm) {return f64_mul(puppy_col_f64_from_i64(nm),0x3eb0c6f7a0b5ed8d);}

fn puppy_col_gaps_within(dx,dy,dz,lim_nm) {
    if lim_nm<0 {return 0;}
    if dx>lim_nm || dy>lim_nm || dz>lim_nm {return 0;}
    if lim_nm<=1500000000 {
        let sdx=dx/1000;let sdy=dy/1000;let sdz=dz/1000;let sb=(lim_nm+999)/1000;
        if sdx*sdx+sdy*sdy+sdz*sdz>sb*sb {return 0;}
    }
    if lim_nm<=1000000000 {
        if dx*dx+dy*dy+dz*dz>lim_nm*lim_nm {return 0;}
    }
    return 1;
}

fn puppy_col_box_gaps(na,nb,out) {
    let dx=0;
    if load64(na+24)<load64(nb) {dx=load64(nb)-load64(na+24);}
    else if load64(nb+24)<load64(na) {dx=load64(na)-load64(nb+24);}
    let dy=0;
    if load64(na+32)<load64(nb+8) {dy=load64(nb+8)-load64(na+32);}
    else if load64(nb+32)<load64(na+8) {dy=load64(na+8)-load64(nb+32);}
    let dz=0;
    if load64(na+40)<load64(nb+16) {dz=load64(nb+16)-load64(na+40);}
    else if load64(nb+40)<load64(na+16) {dz=load64(na+16)-load64(nb+40);}
    store64(out,dx);store64(out+8,dy);store64(out+16,dz);
    return 0;
}

fn puppy_col_box_sort_key(dx,dy,dz) {
    let sx=dx>>10;let sy=dy>>10;let sz=dz>>10;
    if sx>1000000000 || sy>1000000000 || sz>1000000000 {return 0x7fffffffffffffff;}
    return sx*sx+sy*sy+sz*sz;
}

fn puppy_col_box_within(na,nb,lim_nm) {
    if lim_nm<0 {return 0;}
    let dx=0;
    if load64(na+24)<load64(nb) {dx=load64(nb)-load64(na+24);}
    else if load64(nb+24)<load64(na) {dx=load64(na)-load64(nb+24);}
    if dx>lim_nm {return 0;}
    let dy=0;
    if load64(na+32)<load64(nb+8) {dy=load64(nb+8)-load64(na+32);}
    else if load64(nb+32)<load64(na+8) {dy=load64(na+8)-load64(nb+32);}
    if dy>lim_nm {return 0;}
    let dz=0;
    if load64(na+40)<load64(nb+16) {dz=load64(nb+16)-load64(na+40);}
    else if load64(nb+40)<load64(na+16) {dz=load64(na+16)-load64(nb+40);}
    if dz>lim_nm {return 0;}
    return puppy_col_gaps_within(dx,dy,dz,lim_nm);
}

fn puppy_col_box_box_dist2_f64(na,nb) {
    let dx=0;
    if load64(na+24)<load64(nb) {dx=load64(nb)-load64(na+24);}
    else if load64(nb+24)<load64(na) {dx=load64(na)-load64(nb+24);}
    let dy=0;
    if load64(na+32)<load64(nb+8) {dy=load64(nb+8)-load64(na+32);}
    else if load64(nb+32)<load64(na+8) {dy=load64(na+8)-load64(nb+32);}
    let dz=0;
    if load64(na+40)<load64(nb+16) {dz=load64(nb+16)-load64(na+40);}
    else if load64(nb+40)<load64(na+16) {dz=load64(na+16)-load64(nb+40);}
    let fx=puppy_col_f64_from_i64(dx);let fy=puppy_col_f64_from_i64(dy);let fz=puppy_col_f64_from_i64(dz);
    return f64_add(f64_mul(fx,fx),f64_add(f64_mul(fy,fy),f64_mul(fz,fz)));
}

fn puppy_col_pt_tri_dist2_f64(px,py,pz,ax,ay,az,bx,by,bz,cx,cy,cz) {
    let abx=f64_sub(bx,ax);let aby=f64_sub(by,ay);let abz=f64_sub(bz,az);
    let acx=f64_sub(cx,ax);let acy=f64_sub(cy,ay);let acz=f64_sub(cz,az);
    let apx=f64_sub(px,ax);let apy=f64_sub(py,ay);let apz=f64_sub(pz,az);
    let d1=f64_add(f64_mul(abx,apx),f64_add(f64_mul(aby,apy),f64_mul(abz,apz)));
    let d2=f64_add(f64_mul(acx,apx),f64_add(f64_mul(acy,apy),f64_mul(acz,apz)));
    let fone=0x3ff0000000000000;
    let vx=ax;let vy=ay;let vz=az;
    let done=0;
    if !f64_lt(0,d1) && !f64_lt(0,d2) {done=1;}
    if !done {
        let bpx=f64_sub(px,bx);let bpy=f64_sub(py,by);let bpz=f64_sub(pz,bz);
        let d3=f64_add(f64_mul(abx,bpx),f64_add(f64_mul(aby,bpy),f64_mul(abz,bpz)));
        let d4=f64_add(f64_mul(acx,bpx),f64_add(f64_mul(acy,bpy),f64_mul(acz,bpz)));
        if !f64_lt(d3,0) && !f64_lt(d3,d4) {vx=bx;vy=by;vz=bz;done=1;}
        if !done {
            let vc=f64_sub(f64_mul(d1,d4),f64_mul(d3,d2));
            if !f64_lt(0,vc) && !f64_lt(d1,0) && !f64_lt(0,d3) {
                let den=f64_sub(d1,d3);let v=0;
                if f64_magnitude(den) {v=f64_div(d1,den);}
                vx=f64_add(ax,f64_mul(v,abx));vy=f64_add(ay,f64_mul(v,aby));vz=f64_add(az,f64_mul(v,abz));
                done=1;
            }
            if !done {
                let cpx=f64_sub(px,cx);let cpy=f64_sub(py,cy);let cpz=f64_sub(pz,cz);
                let d5=f64_add(f64_mul(abx,cpx),f64_add(f64_mul(aby,cpy),f64_mul(abz,cpz)));
                let d6=f64_add(f64_mul(acx,cpx),f64_add(f64_mul(acy,cpy),f64_mul(acz,cpz)));
                if !f64_lt(d6,0) && !f64_lt(d6,d5) {vx=cx;vy=cy;vz=cz;done=1;}
                if !done {
                    let vb=f64_sub(f64_mul(d5,d2),f64_mul(d1,d6));
                    if !f64_lt(0,vb) && !f64_lt(d2,0) && !f64_lt(0,d6) {
                        let den=f64_sub(d2,d6);let w=0;
                        if f64_magnitude(den) {w=f64_div(d2,den);}
                        vx=f64_add(ax,f64_mul(w,acx));vy=f64_add(ay,f64_mul(w,acy));vz=f64_add(az,f64_mul(w,acz));
                        done=1;
                    }
                    if !done {
                        let va=f64_sub(f64_mul(d3,d6),f64_mul(d5,d4));
                        if !f64_lt(0,va) && !f64_lt(f64_sub(d4,d3),0) && !f64_lt(f64_sub(d5,d6),0) {
                            let d43=f64_sub(d4,d3);let den=f64_add(d43,f64_sub(d5,d6));let w=0;
                            if f64_magnitude(den) {w=f64_div(d43,den);}
                            vx=f64_add(bx,f64_mul(w,f64_sub(cx,bx)));
                            vy=f64_add(by,f64_mul(w,f64_sub(cy,by)));
                            vz=f64_add(bz,f64_mul(w,f64_sub(cz,bz)));
                            done=1;
                        }
                        if !done {
                            let sum=f64_add(va,f64_add(vb,vc));
                            if f64_magnitude(sum) {
                                let denom=f64_div(fone,sum);
                                let v=f64_mul(vb,denom);let w=f64_mul(vc,denom);
                                vx=f64_add(ax,f64_add(f64_mul(abx,v),f64_mul(acx,w)));
                                vy=f64_add(ay,f64_add(f64_mul(aby,v),f64_mul(acy,w)));
                                vz=f64_add(az,f64_add(f64_mul(abz,v),f64_mul(acz,w)));
                            }else {vx=ax;vy=ay;vz=az;}
                        }
                    }
                }
            }
        }
    }
    let dx=f64_sub(px,vx);let dy=f64_sub(py,vy);let dz=f64_sub(pz,vz);
    return f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)));
}

fn puppy_col_seg_seg_dist2_f64(p1x,p1y,p1z,q1x,q1y,q1z,p2x,p2y,p2z,q2x,q2y,q2z) {
    let d1x=f64_sub(q1x,p1x);let d1y=f64_sub(q1y,p1y);let d1z=f64_sub(q1z,p1z);
    let d2x=f64_sub(q2x,p2x);let d2y=f64_sub(q2y,p2y);let d2z=f64_sub(q2z,p2z);
    let rx=f64_sub(p1x,p2x);let ry=f64_sub(p1y,p2y);let rz=f64_sub(p1z,p2z);
    let a=f64_add(f64_mul(d1x,d1x),f64_add(f64_mul(d1y,d1y),f64_mul(d1z,d1z)));
    let e=f64_add(f64_mul(d2x,d2x),f64_add(f64_mul(d2y,d2y),f64_mul(d2z,d2z)));
    let f=f64_add(f64_mul(d2x,rx),f64_add(f64_mul(d2y,ry),f64_mul(d2z,rz)));
    let fone=0x3ff0000000000000;
    let eps=0x408f400000000000;
    let s=0;let t=0;
    if !f64_lt(eps,a) && !f64_lt(eps,e) {
        return f64_add(f64_mul(rx,rx),f64_add(f64_mul(ry,ry),f64_mul(rz,rz)));
    }
    if !f64_lt(eps,a) {
        t=f64_div(f,e);if f64_lt(t,0) {t=0;}if f64_lt(fone,t) {t=fone;}
    }else {
        let c=f64_add(f64_mul(d1x,rx),f64_add(f64_mul(d1y,ry),f64_mul(d1z,rz)));
        if !f64_lt(eps,e) {
            s=f64_div(f64_sub(0,c),a);if f64_lt(s,0) {s=0;}if f64_lt(fone,s) {s=fone;}
        }else {
            let b=f64_add(f64_mul(d1x,d2x),f64_add(f64_mul(d1y,d2y),f64_mul(d1z,d2z)));
            let ae=f64_mul(a,e);
            let denom=f64_sub(ae,f64_mul(b,b));
            let rel_eps=f64_mul(ae,0x3e112e0be826d695);
            if f64_lt(eps,denom) && f64_lt(rel_eps,denom) {
                s=f64_div(f64_sub(f64_mul(b,f),f64_mul(c,e)),denom);
                if f64_lt(s,0) {s=0;}if f64_lt(fone,s) {s=fone;}
            }
            t=f64_div(f64_add(f64_mul(b,s),f),e);
            if f64_lt(t,0) {
                t=0;s=f64_div(f64_sub(0,c),a);if f64_lt(s,0) {s=0;}if f64_lt(fone,s) {s=fone;}
            }else if f64_lt(fone,t) {
                t=fone;s=f64_div(f64_sub(b,c),a);if f64_lt(s,0) {s=0;}if f64_lt(fone,s) {s=fone;}
            }
        }
    }
    let cx=f64_sub(f64_add(p1x,f64_mul(d1x,s)),f64_add(p2x,f64_mul(d2x,t)));
    let cy=f64_sub(f64_add(p1y,f64_mul(d1y,s)),f64_add(p2y,f64_mul(d2y,t)));
    let cz=f64_sub(f64_add(p1z,f64_mul(d1z,s)),f64_add(p2z,f64_mul(d2z,t)));
    return f64_add(f64_mul(cx,cx),f64_add(f64_mul(cy,cy),f64_mul(cz,cz)));
}

fn puppy_col_pt_tri_update(px,py,pz,ax,ay,az,bx,by,bz,cx,cy,cz,tminx,tminy,tminz,tmaxx,tmaxy,tmaxz,small,best_d2_ptr,best_nm_ptr,within) {
    let best_nm=load64(best_nm_ptr);
    let dx=0;if px<tminx {dx=tminx-px;}else if px>tmaxx {dx=px-tmaxx;}
    if dx>best_nm {return 0;}
    let dy=0;if py<tminy {dy=tminy-py;}else if py>tmaxy {dy=py-tmaxy;}
    if dy>best_nm {return 0;}
    let dz=0;if pz<tminz {dz=tminz-pz;}else if pz>tmaxz {dz=pz-tmaxz;}
    if dz>best_nm {return 0;}
    if !puppy_col_gaps_within(dx,dy,dz,best_nm) {return 0;}
    let d2=0;let i_d2=-1;
    if small {
        let abx=bx-ax;let aby=by-ay;let abz=bz-az;
        let acx=cx-ax;let acy=cy-ay;let acz=cz-az;
        let apx=px-ax;let apy=py-ay;let apz=pz-az;
        let d1=abx*apx+aby*apy+abz*apz;
        let d2i=acx*apx+acy*apy+acz*apz;
        if d1<=0 && d2i<=0 {
            i_d2=apx*apx+apy*apy+apz*apz;
            d2=puppy_col_f64_from_i64(i_d2);
        }else {
            let bpx=px-bx;let bpy=py-by;let bpz=pz-bz;
            let d3=abx*bpx+aby*bpy+abz*bpz;
            let d4=acx*bpx+acy*bpy+acz*bpz;
            if d3>=0 && d4<=d3 {
                i_d2=bpx*bpx+bpy*bpy+bpz*bpz;
                d2=puppy_col_f64_from_i64(i_d2);
            }else {
                let cpx=px-cx;let cpy=py-cy;let cpz=pz-cz;
                let d5=abx*cpx+aby*cpy+abz*cpz;
                let d6=acx*cpx+acy*cpy+acz*cpz;
                if d6>=0 && d5<=d6 {
                    i_d2=cpx*cpx+cpy*cpy+cpz*cpz;
                    d2=puppy_col_f64_from_i64(i_d2);
                }else {
                    let fd1=puppy_col_f64_from_i64(d1);let fd2=puppy_col_f64_from_i64(d2i);
                    let fd3=puppy_col_f64_from_i64(d3);let fd4=puppy_col_f64_from_i64(d4);
                    let fd5=puppy_col_f64_from_i64(d5);let fd6=puppy_col_f64_from_i64(d6);
                    let fabx=puppy_col_f64_from_i64(abx);let faby=puppy_col_f64_from_i64(aby);let fabz=puppy_col_f64_from_i64(abz);
                    let facx=puppy_col_f64_from_i64(acx);let facy=puppy_col_f64_from_i64(acy);let facz=puppy_col_f64_from_i64(acz);
                    let fax=puppy_col_f64_from_i64(ax);let fay=puppy_col_f64_from_i64(ay);let faz=puppy_col_f64_from_i64(az);
                    let fpx=puppy_col_f64_from_i64(px);let fpy=puppy_col_f64_from_i64(py);let fpz=puppy_col_f64_from_i64(pz);
                    let vx=0;let vy=0;let vz=0;let done=0;
                    let vc=f64_sub(f64_mul(fd1,fd4),f64_mul(fd3,fd2));
                    if !f64_lt(0,vc) && d1>=0 && d3<=0 {
                        let den=f64_sub(fd1,fd3);let v=0;
                        if f64_magnitude(den) {v=f64_div(fd1,den);}
                        vx=f64_add(fax,f64_mul(v,fabx));vy=f64_add(fay,f64_mul(v,faby));vz=f64_add(faz,f64_mul(v,fabz));
                        done=1;
                    }
                    let vb=0;
                    if !done {
                        vb=f64_sub(f64_mul(fd5,fd2),f64_mul(fd1,fd6));
                        if !f64_lt(0,vb) && d2i>=0 && d6<=0 {
                            let den=f64_sub(fd2,fd6);let w=0;
                            if f64_magnitude(den) {w=f64_div(fd2,den);}
                            vx=f64_add(fax,f64_mul(w,facx));vy=f64_add(fay,f64_mul(w,facy));vz=f64_add(faz,f64_mul(w,facz));
                            done=1;
                        }
                    }
                    if !done {
                        let va=f64_sub(f64_mul(fd3,fd6),f64_mul(fd5,fd4));
                        if !f64_lt(0,va) && d4>=d3 && d5>=d6 {
                            let d43=f64_sub(fd4,fd3);let d56=f64_sub(fd5,fd6);
                            let den=f64_add(d43,d56);let w=0;
                            if f64_magnitude(den) {w=f64_div(d43,den);}
                            vx=f64_add(puppy_col_f64_from_i64(bx),f64_mul(w,puppy_col_f64_from_i64(cx-bx)));
                            vy=f64_add(puppy_col_f64_from_i64(by),f64_mul(w,puppy_col_f64_from_i64(cy-by)));
                            vz=f64_add(puppy_col_f64_from_i64(bz),f64_mul(w,puppy_col_f64_from_i64(cz-bz)));
                        }else {
                            let sum=f64_add(va,f64_add(vb,vc));
                            if f64_magnitude(sum) {
                                let denom=f64_div(0x3ff0000000000000,sum);
                                let v=f64_mul(vb,denom);let w=f64_mul(vc,denom);
                                vx=f64_add(fax,f64_add(f64_mul(fabx,v),f64_mul(facx,w)));
                                vy=f64_add(fay,f64_add(f64_mul(faby,v),f64_mul(facy,w)));
                                vz=f64_add(faz,f64_add(f64_mul(fabz,v),f64_mul(facz,w)));
                            }else {vx=fax;vy=fay;vz=faz;}
                        }
                    }
                    let qx=f64_sub(fpx,vx);let qy=f64_sub(fpy,vy);let qz=f64_sub(fpz,vz);
                    d2=f64_add(f64_mul(qx,qx),f64_add(f64_mul(qy,qy),f64_mul(qz,qz)));
                }
            }
        }
    }else {
        d2=puppy_col_pt_tri_dist2_f64(
            puppy_col_f64_from_i64(px),puppy_col_f64_from_i64(py),puppy_col_f64_from_i64(pz),
            puppy_col_f64_from_i64(ax),puppy_col_f64_from_i64(ay),puppy_col_f64_from_i64(az),
            puppy_col_f64_from_i64(bx),puppy_col_f64_from_i64(by),puppy_col_f64_from_i64(bz),
            puppy_col_f64_from_i64(cx),puppy_col_f64_from_i64(cy),puppy_col_f64_from_i64(cz));
    }
    let best_d2=load64(best_d2_ptr);
    if within && (f64_lt(d2,best_d2) || f64_eq(d2,best_d2)) {store64(best_d2_ptr,d2);return 1;}
    if f64_lt(d2,best_d2) {
        store64(best_d2_ptr,d2);
        let nb=0;
        if i_d2>=0 {nb=puppy_col_isqrt(i_d2);if nb*nb<i_d2 {nb=nb+1;}}
        else {nb=f64_to_i64_round(f64_sqrt(d2))+1;}
        if nb<best_nm {store64(best_nm_ptr,nb);}
    }
    return 0;
}

fn puppy_col_seg_seg_update(p1x,p1y,p1z,q1x,q1y,q1z,p2x,p2y,p2z,q2x,q2y,q2z,small,best_d2_ptr,best_nm_ptr,within) {
    let best_nm=load64(best_nm_ptr);
    let x10=p1x;let x11=q1x;if q1x<p1x {x10=q1x;x11=p1x;}
    let x20=p2x;let x21=q2x;if q2x<p2x {x20=q2x;x21=p2x;}
    let dx=0;if x11<x20 {dx=x20-x11;}else if x21<x10 {dx=x10-x21;}
    if dx>best_nm {return 0;}
    let y10=p1y;let y11=q1y;if q1y<p1y {y10=q1y;y11=p1y;}
    let y20=p2y;let y21=q2y;if q2y<p2y {y20=q2y;y21=p2y;}
    let dy=0;if y11<y20 {dy=y20-y11;}else if y21<y10 {dy=y10-y21;}
    if dy>best_nm {return 0;}
    let z10=p1z;let z11=q1z;if q1z<p1z {z10=q1z;z11=p1z;}
    let z20=p2z;let z21=q2z;if q2z<p2z {z20=q2z;z21=p2z;}
    let dz=0;if z11<z20 {dz=z20-z11;}else if z21<z10 {dz=z10-z21;}
    if dz>best_nm {return 0;}
    if !puppy_col_gaps_within(dx,dy,dz,best_nm) {return 0;}
    let d2=0;let i_d2=-1;
    if small {
        let d1x=q1x-p1x;let d1y=q1y-p1y;let d1z=q1z-p1z;
        let d2x=q2x-p2x;let d2y=q2y-p2y;let d2z=q2z-p2z;
        let rx=p1x-p2x;let ry=p1y-p2y;let rz=p1z-p2z;
        let ai=d1x*d1x+d1y*d1y+d1z*d1z;
        let ei=d2x*d2x+d2y*d2y+d2z*d2z;
        if ai<=1000 && ei<=1000 {
            i_d2=rx*rx+ry*ry+rz*rz;
            d2=puppy_col_f64_from_i64(i_d2);
        }else {
            let fi=d2x*rx+d2y*ry+d2z*rz;
            let a=puppy_col_f64_from_i64(ai);
            let e=puppy_col_f64_from_i64(ei);
            let f=puppy_col_f64_from_i64(fi);
            let fone=0x3ff0000000000000;let eps=0x408f400000000000;
            let s=0;let t=0;
            if ai<=1000 {
                t=f64_div(f,e);if f64_lt(t,0) {t=0;}if f64_lt(fone,t) {t=fone;}
            }else {
                let ci=d1x*rx+d1y*ry+d1z*rz;
                let c=puppy_col_f64_from_i64(ci);
                if ei<=1000 {
                    s=f64_div(f64_sub(0,c),a);if f64_lt(s,0) {s=0;}if f64_lt(fone,s) {s=fone;}
                }else {
                    let b=puppy_col_f64_from_i64(d1x*d2x+d1y*d2y+d1z*d2z);
                    let ae=f64_mul(a,e);
                    let denom=f64_sub(ae,f64_mul(b,b));
                    let rel_eps=f64_mul(ae,0x3e112e0be826d695);
                    if f64_lt(eps,denom) && f64_lt(rel_eps,denom) {
                        s=f64_div(f64_sub(f64_mul(b,f),f64_mul(c,e)),denom);
                        if f64_lt(s,0) {s=0;}if f64_lt(fone,s) {s=fone;}
                    }
                    t=f64_div(f64_add(f64_mul(b,s),f),e);
                    if f64_lt(t,0) {
                        t=0;s=f64_div(f64_sub(0,c),a);if f64_lt(s,0) {s=0;}if f64_lt(fone,s) {s=fone;}
                    }else if f64_lt(fone,t) {
                        t=fone;s=f64_div(f64_sub(b,c),a);if f64_lt(s,0) {s=0;}if f64_lt(fone,s) {s=fone;}
                    }
                }
            }
            let cx=f64_sub(f64_add(puppy_col_f64_from_i64(p1x),f64_mul(puppy_col_f64_from_i64(d1x),s)),
                f64_add(puppy_col_f64_from_i64(p2x),f64_mul(puppy_col_f64_from_i64(d2x),t)));
            let cy=f64_sub(f64_add(puppy_col_f64_from_i64(p1y),f64_mul(puppy_col_f64_from_i64(d1y),s)),
                f64_add(puppy_col_f64_from_i64(p2y),f64_mul(puppy_col_f64_from_i64(d2y),t)));
            let cz=f64_sub(f64_add(puppy_col_f64_from_i64(p1z),f64_mul(puppy_col_f64_from_i64(d1z),s)),
                f64_add(puppy_col_f64_from_i64(p2z),f64_mul(puppy_col_f64_from_i64(d2z),t)));
            d2=f64_add(f64_mul(cx,cx),f64_add(f64_mul(cy,cy),f64_mul(cz,cz)));
        }
    }else {
        d2=puppy_col_seg_seg_dist2_f64(
            puppy_col_f64_from_i64(p1x),puppy_col_f64_from_i64(p1y),puppy_col_f64_from_i64(p1z),
            puppy_col_f64_from_i64(q1x),puppy_col_f64_from_i64(q1y),puppy_col_f64_from_i64(q1z),
            puppy_col_f64_from_i64(p2x),puppy_col_f64_from_i64(p2y),puppy_col_f64_from_i64(p2z),
            puppy_col_f64_from_i64(q2x),puppy_col_f64_from_i64(q2y),puppy_col_f64_from_i64(q2z));
    }
    let best_d2=load64(best_d2_ptr);
    if within && (f64_lt(d2,best_d2) || f64_eq(d2,best_d2)) {store64(best_d2_ptr,d2);return 1;}
    if f64_lt(d2,best_d2) {
        store64(best_d2_ptr,d2);
        let nb=0;
        if i_d2>=0 {nb=puppy_col_isqrt(i_d2);if nb*nb<i_d2 {nb=nb+1;}}
        else {nb=f64_to_i64_round(f64_sqrt(d2))+1;}
        if nb<best_nm {store64(best_nm_ptr,nb);}
    }
    return 0;
}

fn puppy_col_tri_plane_far(nx_raw,ny_raw,nz_raw,ax1,ay1,az1,ax2,ay2,az2,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2,best_nm) {
    if best_nm>1000000000 {return 0;}
    let nx=nx_raw/1000;let ny=ny_raw/1000;let nz=nz_raw/1000;
    if !nx && !ny && !nz {return 0;}
    if nx*nx+ny*ny+nz*nz>1000020000100 {return 0;}
    let a1=nx*ax1+ny*ay1+nz*az1;let a2=nx*ax2+ny*ay2+nz*az2;
    let alo=0;if a1<alo {alo=a1;}if a2<alo {alo=a2;}
    let ahi=0;if a1>ahi {ahi=a1;}if a2>ahi {ahi=a2;}
    let b0=nx*bx0+ny*by0+nz*bz0;let b1=nx*bx1+ny*by1+nz*bz1;let b2=nx*bx2+ny*by2+nz*bz2;
    let blo=b0;if b1<blo {blo=b1;}if b2<blo {blo=b2;}
    let bhi=b0;if b1>bhi {bhi=b1;}if b2>bhi {bhi=b2;}
    let gap=0;if blo>ahi {gap=blo-ahi;}else if alo>bhi {gap=alo-bhi;}
    return gap>best_nm*1000010;
}

fn puppy_col_tri_tri_dist2_nm2(ta,tb,best_d2_ptr,best_nm_ptr,within) {
    let ox=load64(ta);let oy=load64(ta+8);let oz=load64(ta+16);
    let ax1=load64(ta+24)-ox;let ay1=load64(ta+32)-oy;let az1=load64(ta+40)-oz;
    let ax2=load64(ta+48)-ox;let ay2=load64(ta+56)-oy;let az2=load64(ta+64)-oz;
    let bx0=load64(tb)-ox;let by0=load64(tb+8)-oy;let bz0=load64(tb+16)-oz;
    let bx1=load64(tb+24)-ox;let by1=load64(tb+32)-oy;let bz1=load64(tb+40)-oz;
    let bx2=load64(tb+48)-ox;let by2=load64(tb+56)-oy;let bz2=load64(tb+64)-oz;
    let aminx=load64(ta+72)-ox;let aminy=load64(ta+80)-oy;let aminz=load64(ta+88)-oz;
    let amaxx=load64(ta+96)-ox;let amaxy=load64(ta+104)-oy;let amaxz=load64(ta+112)-oz;
    let bminx=load64(tb+72)-ox;let bminy=load64(tb+80)-oy;let bminz=load64(tb+88)-oz;
    let bmaxx=load64(tb+96)-ox;let bmaxy=load64(tb+104)-oy;let bmaxz=load64(tb+112)-oz;
    let lim=500000000;
    let small=cg_abs(ax1)<=lim && cg_abs(ay1)<=lim && cg_abs(az1)<=lim
        && cg_abs(ax2)<=lim && cg_abs(ay2)<=lim && cg_abs(az2)<=lim
        && cg_abs(bx0)<=lim && cg_abs(by0)<=lim && cg_abs(bz0)<=lim
        && cg_abs(bx1)<=lim && cg_abs(by1)<=lim && cg_abs(bz1)<=lim
        && cg_abs(bx2)<=lim && cg_abs(by2)<=lim && cg_abs(bz2)<=lim;
    if small {
        let bnm=load64(best_nm_ptr);
        if puppy_col_tri_plane_far(load64(ta+120),load64(ta+128),load64(ta+136),ax1,ay1,az1,ax2,ay2,az2,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2,bnm) {return 0;}
        if puppy_col_tri_plane_far(load64(tb+120),load64(tb+128),load64(tb+136),ax1,ay1,az1,ax2,ay2,az2,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2,bnm) {return 0;}
    }

    if puppy_col_pt_tri_update(0,0,0,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2,bminx,bminy,bminz,bmaxx,bmaxy,bmaxz,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_pt_tri_update(ax1,ay1,az1,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2,bminx,bminy,bminz,bmaxx,bmaxy,bmaxz,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_pt_tri_update(ax2,ay2,az2,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2,bminx,bminy,bminz,bmaxx,bmaxy,bmaxz,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_pt_tri_update(bx0,by0,bz0,0,0,0,ax1,ay1,az1,ax2,ay2,az2,aminx,aminy,aminz,amaxx,amaxy,amaxz,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_pt_tri_update(bx1,by1,bz1,0,0,0,ax1,ay1,az1,ax2,ay2,az2,aminx,aminy,aminz,amaxx,amaxy,amaxz,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_pt_tri_update(bx2,by2,bz2,0,0,0,ax1,ay1,az1,ax2,ay2,az2,aminx,aminy,aminz,amaxx,amaxy,amaxz,small,best_d2_ptr,best_nm_ptr,within) {return 1;}

    if puppy_col_seg_seg_update(0,0,0,ax1,ay1,az1,bx0,by0,bz0,bx1,by1,bz1,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_seg_seg_update(0,0,0,ax1,ay1,az1,bx1,by1,bz1,bx2,by2,bz2,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_seg_seg_update(0,0,0,ax1,ay1,az1,bx2,by2,bz2,bx0,by0,bz0,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_seg_seg_update(ax1,ay1,az1,ax2,ay2,az2,bx0,by0,bz0,bx1,by1,bz1,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_seg_seg_update(ax1,ay1,az1,ax2,ay2,az2,bx1,by1,bz1,bx2,by2,bz2,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_seg_seg_update(ax1,ay1,az1,ax2,ay2,az2,bx2,by2,bz2,bx0,by0,bz0,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_seg_seg_update(ax2,ay2,az2,0,0,0,bx0,by0,bz0,bx1,by1,bz1,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_seg_seg_update(ax2,ay2,az2,0,0,0,bx1,by1,bz1,bx2,by2,bz2,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    if puppy_col_seg_seg_update(ax2,ay2,az2,0,0,0,bx2,by2,bz2,bx0,by0,bz0,small,best_d2_ptr,best_nm_ptr,within) {return 1;}
    return 0;
}

// For disjoint solids the closest points are on their surfaces. A proof of
// separation must visit every potentially close leaf, including deep leaves
// of large meshes. Best-first child ordering tightens best_d2 quickly.
fn puppy_col_surface_distance_nm(ta,ba,ra,tb,bb,rb,limit_nm,within) {
    let mark=m_mark();
    let stack=m_take(64*24);
    let gaps=m_take(24);
    let best_d2_ptr=m_take(8);let best_nm_ptr=m_take(8);
    let flim=puppy_col_f64_from_i64(limit_nm);
    store64(best_d2_ptr,f64_mul(flim,flim));
    store64(best_nm_ptr,limit_nm);
    store64(stack,ra);store64(stack+8,rb);store64(stack+16,0);let sp=1;
    while sp>0 {
        sp=sp-1;
        let ia=load64(stack+sp*24);let ib=load64(stack+sp*24+8);
        let na=ba+ia*64;let nb=bb+ib*64;
        let best_nm=load64(best_nm_ptr);
        if puppy_col_box_within(na,nb,best_nm) {
            let la=load64(na+48);let lb=load64(nb+48);
            if la<0 && lb<0 {
                let sa=load64(na+56);let ca=-la;
                let sb=load64(nb+56);let cb=-lb;
                let a=0;
                while a<ca {
                    let mt=ta+(sa+a)*144;
                    let b=0;
                    while b<cb {
                        let ot=tb+(sb+b)*144;
                        if puppy_col_box_within(mt+72,ot+72,load64(best_nm_ptr)) {
                            if puppy_col_tri_tri_dist2_nm2(mt,ot,best_d2_ptr,best_nm_ptr,within) && within {
                                m_reset(mark);return 1;
                            }
                        }
                        b=b+1;
                    }
                    a=a+1;
                }
            }else if sp<62 {
                let descend_a=0;
                if lb<0 {descend_a=1;}
                else if la>=0 {
                    let sza=(load64(na+24)-load64(na))+(load64(na+32)-load64(na+8))+(load64(na+40)-load64(na+16));
                    let szb=(load64(nb+24)-load64(nb))+(load64(nb+32)-load64(nb+8))+(load64(nb+40)-load64(nb+16));
                    if sza>=szb {descend_a=1;}
                }
                let c0a=ia;let c0b=ib;let c1a=ia;let c1b=ib;
                if descend_a {c0a=la;c1a=load64(na+56);}
                else {c0b=lb;c1b=load64(nb+56);}
                best_nm=load64(best_nm_ptr);
                puppy_col_box_gaps(ba+c0a*64,bb+c0b*64,gaps);
                let ok0=puppy_col_gaps_within(load64(gaps),load64(gaps+8),load64(gaps+16),best_nm);
                let k0=0;if ok0 {k0=puppy_col_box_sort_key(load64(gaps),load64(gaps+8),load64(gaps+16));}
                puppy_col_box_gaps(ba+c1a*64,bb+c1b*64,gaps);
                let ok1=puppy_col_gaps_within(load64(gaps),load64(gaps+8),load64(gaps+16),best_nm);
                let k1=0;if ok1 {k1=puppy_col_box_sort_key(load64(gaps),load64(gaps+8),load64(gaps+16));}
                if ok0 && ok1 {
                    if k0<=k1 {
                        store64(stack+sp*24,c1a);store64(stack+sp*24+8,c1b);store64(stack+sp*24+16,k1);sp=sp+1;
                        store64(stack+sp*24,c0a);store64(stack+sp*24+8,c0b);store64(stack+sp*24+16,k0);sp=sp+1;
                    }else {
                        store64(stack+sp*24,c0a);store64(stack+sp*24+8,c0b);store64(stack+sp*24+16,k0);sp=sp+1;
                        store64(stack+sp*24,c1a);store64(stack+sp*24+8,c1b);store64(stack+sp*24+16,k1);sp=sp+1;
                    }
                }else if ok0 {
                    store64(stack+sp*24,c0a);store64(stack+sp*24+8,c0b);store64(stack+sp*24+16,k0);sp=sp+1;
                }else if ok1 {
                    store64(stack+sp*24,c1a);store64(stack+sp*24+8,c1b);store64(stack+sp*24+16,k1);sp=sp+1;
                }
            }
        }
    }
    let best_d2=load64(best_d2_ptr);
    m_reset(mark);
    if within {return 0;}
    return f64_to_i64_round(f64_sqrt(best_d2));
}

// --- Zero-copy rigid-transform BVH overlap & swept distance queries ---
fn puppy_col_xform_box(src,delta,dst) {
    if !delta {m_copy(dst,src,48);return dst;}
    let sx0=load64(src);let sy0=load64(src+8);let sz0=load64(src+16);
    let sx1=load64(src+24);let sy1=load64(src+32);let sz1=load64(src+40);
    let c0=load64(delta);let c1=load64(delta+8);let c2=load64(delta+16);
    let a=sx0*c0;let b=sx1*c0;let lo=a;let hi=b;if b<a {lo=b;hi=a;}
    a=sy0*c1;b=sy1*c1;if a<b {lo=lo+a;hi=hi+b;}else {lo=lo+b;hi=hi+a;}
    if c2 {a=sz0*c2;b=sz1*c2;if a<b {lo=lo+a;hi=hi+b;}else {lo=lo+b;hi=hi+a;}}
    let tx=load64(delta+72);
    store64(dst,lo/1000000+tx-1);store64(dst+24,hi/1000000+tx+1);
    c0=load64(delta+24);c1=load64(delta+32);let c5=load64(delta+40);
    a=sx0*c0;b=sx1*c0;lo=a;hi=b;if b<a {lo=b;hi=a;}
    a=sy0*c1;b=sy1*c1;if a<b {lo=lo+a;hi=hi+b;}else {lo=lo+b;hi=hi+a;}
    if c5 {a=sz0*c5;b=sz1*c5;if a<b {lo=lo+a;hi=hi+b;}else {lo=lo+b;hi=hi+a;}}
    let ty=load64(delta+80);
    store64(dst+8,lo/1000000+ty-1);store64(dst+32,hi/1000000+ty+1);
    let c6=load64(delta+48);let c7=load64(delta+56);let c8=load64(delta+64);
    let tz=load64(delta+88);
    if !c2 && !c5 && !c6 && !c7 && c8==1000000 {
        store64(dst+16,sz0+tz);store64(dst+40,sz1+tz);
    }else {
        a=sx0*c6;b=sx1*c6;lo=a;hi=b;if b<a {lo=b;hi=a;}
        a=sy0*c7;b=sy1*c7;if a<b {lo=lo+a;hi=hi+b;}else {lo=lo+b;hi=hi+a;}
        a=sz0*c8;b=sz1*c8;if a<b {lo=lo+a;hi=hi+b;}else {lo=lo+b;hi=hi+a;}
        store64(dst+16,lo/1000000+tz-1);store64(dst+40,hi/1000000+tz+1);
    }
    return dst;
}

fn puppy_col_rel_xform(da,db,out_t) {
    let b00=load64(db);let b01=load64(db+8);let b02=load64(db+16);
    let b10=load64(db+24);let b11=load64(db+32);let b12=load64(db+40);
    let b20=load64(db+48);let b21=load64(db+56);let b22=load64(db+64);
    let a00=load64(da);let a01=load64(da+8);let a02=load64(da+16);
    let a10=load64(da+24);let a11=load64(da+32);let a12=load64(da+40);
    let a20=load64(da+48);let a21=load64(da+56);let a22=load64(da+64);
    store64(out_t,(b00*a00+b10*a10+b20*a20)/1000000);
    store64(out_t+8,(b00*a01+b10*a11+b20*a21)/1000000);
    store64(out_t+16,(b00*a02+b10*a12+b20*a22)/1000000);
    store64(out_t+24,(b01*a00+b11*a10+b21*a20)/1000000);
    store64(out_t+32,(b01*a01+b11*a11+b21*a21)/1000000);
    store64(out_t+40,(b01*a02+b11*a12+b21*a22)/1000000);
    store64(out_t+48,(b02*a00+b12*a10+b22*a20)/1000000);
    store64(out_t+56,(b02*a01+b12*a11+b22*a21)/1000000);
    store64(out_t+64,(b02*a02+b12*a12+b22*a22)/1000000);
    let dx=load64(da+72)-load64(db+72);
    let dy=load64(da+80)-load64(db+80);
    let dz=load64(da+88)-load64(db+88);
    store64(out_t+72,(b00*dx+b10*dy+b20*dz)/1000000);
    store64(out_t+80,(b01*dx+b11*dy+b21*dz)/1000000);
    store64(out_t+88,(b02*dx+b12*dy+b22*dz)/1000000);
    return out_t;
}

fn puppy_col_rel_limits(db,lx,ly,lz,out_lim) {
    if lx>1000000000000 || ly>1000000000000 || lz>1000000000000 {
        let m=lx;if ly>m {m=ly;}if lz>m {m=lz;}
        store64(out_lim,m);store64(out_lim+8,m);store64(out_lim+16,m);
        return out_lim;
    }
    store64(out_lim,(cg_abs(load64(db))*lx+cg_abs(load64(db+24))*ly+cg_abs(load64(db+48))*lz+999999)/1000000);
    store64(out_lim+8,(cg_abs(load64(db+8))*lx+cg_abs(load64(db+32))*ly+cg_abs(load64(db+56))*lz+999999)/1000000);
    store64(out_lim+16,(cg_abs(load64(db+16))*lx+cg_abs(load64(db+40))*ly+cg_abs(load64(db+64))*lz+999999)/1000000);
    return out_lim;
}

fn puppy_col_xform_tri(src,delta,dst) {
    if !delta {m_copy(dst,src,144);return dst;}
    let r00=load64(delta);let r01=load64(delta+8);let r02=load64(delta+16);
    let r10=load64(delta+24);let r11=load64(delta+32);let r12=load64(delta+40);
    let r20=load64(delta+48);let r21=load64(delta+56);let r22=load64(delta+64);
    let tx=load64(delta+72);let ty=load64(delta+80);let tz=load64(delta+88);
    let x=load64(src);let y=load64(src+8);let z=load64(src+16);
    let ax=(r00*x+r01*y+r02*z)/1000000+tx;
    let ay=(r10*x+r11*y+r12*z)/1000000+ty;
    let az=(r20*x+r21*y+r22*z)/1000000+tz;
    x=load64(src+24);y=load64(src+32);z=load64(src+40);
    let bx=(r00*x+r01*y+r02*z)/1000000+tx;
    let by=(r10*x+r11*y+r12*z)/1000000+ty;
    let bz=(r20*x+r21*y+r22*z)/1000000+tz;
    x=load64(src+48);y=load64(src+56);z=load64(src+64);
    let cx=(r00*x+r01*y+r02*z)/1000000+tx;
    let cy=(r10*x+r11*y+r12*z)/1000000+ty;
    let cz=(r20*x+r21*y+r22*z)/1000000+tz;
    store64(dst,ax);store64(dst+8,ay);store64(dst+16,az);
    store64(dst+24,bx);store64(dst+32,by);store64(dst+40,bz);
    store64(dst+48,cx);store64(dst+56,cy);store64(dst+64,cz);
    let minx=ax;if bx<minx {minx=bx;}if cx<minx {minx=cx;}
    let miny=ay;if by<miny {miny=by;}if cy<miny {miny=cy;}
    let minz=az;if bz<minz {minz=bz;}if cz<minz {minz=cz;}
    let maxx=ax;if bx>maxx {maxx=bx;}if cx>maxx {maxx=cx;}
    let maxy=ay;if by>maxy {maxy=by;}if cy>maxy {maxy=cy;}
    let maxz=az;if bz>maxz {maxz=bz;}if cz>maxz {maxz=cz;}
    store64(dst+72,minx);store64(dst+80,miny);store64(dst+88,minz);
    store64(dst+96,maxx);store64(dst+104,maxy);store64(dst+112,maxz);
    let nx0=load64(src+120);let ny0=load64(src+128);let nz0=load64(src+136);
    store64(dst+120,(r00*nx0+r01*ny0+r02*nz0)/1000000);
    store64(dst+128,(r10*nx0+r11*ny0+r12*nz0)/1000000);
    store64(dst+136,(r20*nx0+r21*ny0+r22*nz0)/1000000);
    return dst;
}

fn puppy_col_inv_xform_pt(delta,px,py,pz,out) {
    let dx=px-load64(delta+72);let dy=py-load64(delta+80);let dz=pz-load64(delta+88);
    store64(out,(load64(delta)*dx+load64(delta+24)*dy+load64(delta+48)*dz)/1000000);
    store64(out+8,(load64(delta+8)*dx+load64(delta+32)*dy+load64(delta+56)*dz)/1000000);
    store64(out+16,(load64(delta+16)*dx+load64(delta+40)*dy+load64(delta+64)*dz)/1000000);
    return out;
}

fn puppy_col_point_inside_xform(px,py,pz,body,delta) {
    let lpx=px;let lpy=py;let lpz=pz;
    if delta {
        let lp=m_take(24);
        puppy_col_inv_xform_pt(delta,px,py,pz,lp);
        lpx=load64(lp);lpy=load64(lp+8);lpz=load64(lp+16);
    }
    if lpx<load64(body+64)-2000 || lpx>load64(body+88)+2000
        || lpy<load64(body+72)-2000 || lpy>load64(body+96)+2000
        || lpz<load64(body+80)-2000 || lpz>load64(body+104)+2000 {return 0;}
    return puppy_col_point_inside(lpx,lpy,lpz,load64(body+16),load64(body+32),load64(body+48),0,0,0);
}

fn puppy_col_xform_pt(px,py,pz,delta,out) {
    if !delta {store64(out,px);store64(out+8,py);store64(out+16,pz);return out;}
    store64(out,(load64(delta)*px+load64(delta+8)*py+load64(delta+16)*pz)/1000000+load64(delta+72));
    store64(out+8,(load64(delta+24)*px+load64(delta+32)*py+load64(delta+40)*pz)/1000000+load64(delta+80));
    store64(out+16,(load64(delta+48)*px+load64(delta+56)*py+load64(delta+64)*pz)/1000000+load64(delta+88));
    return out;
}

fn puppy_col_comp_inside(src_body,da,box_a,dst_body,db,bx0,by0,bz0,bx1,by1,bz1) {
    let cnt=load64(src_body+112);let pts=load64(src_body+120);
    if cnt==1 && !da {
        if load64(box_a)<bx0 || load64(box_a+24)>bx1
            || load64(box_a+8)<by0 || load64(box_a+32)>by1
            || load64(box_a+16)<bz0 || load64(box_a+40)>bz1 {return 0;}
    }
    let pt=m_take(24);let c=0;
    while c<cnt {
        let p=pts+c*24;
        puppy_col_xform_pt(load64(p),load64(p+8),load64(p+16),da,pt);
        let px=load64(pt);let py=load64(pt+8);let pz=load64(pt+16);
        if px>bx0 && px<bx1 && py>by0 && py<by1 && pz>bz0 && pz<bz1 {
            if puppy_col_point_inside_xform(px,py,pz,dst_body,db) {return 1;}
        }
        c=c+1;
    }
    return 0;
}

fn puppy_col_bvh_overlap_xform(ta,ba,ra,da,tb,bb,rb,db,near_ptr) {
    if !da && !db {return puppy_col_bvh_overlap_pair_ex(ta,ba,ra,tb,bb,rb,near_ptr);}
    if da && db {
        let t_rel=m_take(96);
        puppy_col_rel_xform(da,db,t_rel);
        da=t_rel;db=0;
    }else if !da && db {
        let tmp=ta;ta=tb;tb=tmp;
        tmp=ba;ba=bb;bb=tmp;
        tmp=ra;ra=rb;rb=tmp;
        da=db;db=0;
    }
    let stack=m_take(512*16);
    let box_a=m_take(48);
    let tbuf_a=m_take(4*144);
    let last_ia=-1;
    store64(stack,ra);store64(stack+8,rb);let sp=1;
    while sp>0 {
        sp=sp-1;
        let ia=load64(stack+sp*16);let ib=load64(stack+sp*16+8);
        let na=ba+ia*64;let nb=bb+ib*64;
        if ia!=last_ia {puppy_col_xform_box(na,da,box_a);last_ia=ia;}
        if load64(box_a+24)>=load64(nb) && load64(box_a)<=load64(nb+24)
            && load64(box_a+32)>=load64(nb+8) && load64(box_a+8)<=load64(nb+32)
            && load64(box_a+40)>=load64(nb+16) && load64(box_a+16)<=load64(nb+40) {
            let la=load64(na+48);let lb=load64(nb+48);
            if la<0 && lb<0 {
                let ca=-la;let fa=load64(na+56);
                let cb=-lb;let fb=load64(nb+56);
                let a=0;
                while a<ca {
                    puppy_col_xform_tri(ta+(fa+a)*144,da,tbuf_a+a*144);
                    a=a+1;
                }
                a=0;
                while a<ca {
                    let mt=tbuf_a+a*144;
                    let tminx=load64(mt+72);let tminy=load64(mt+80);let tminz=load64(mt+88);
                    let tmaxx=load64(mt+96);let tmaxy=load64(mt+104);let tmaxz=load64(mt+112);
                    let b=0;
                    while b<cb {
                        let ot=tb+(fb+b)*144;
                        if tmaxx>=load64(ot+72) && tminx<=load64(ot+96)
                            && tmaxy>=load64(ot+80) && tminy<=load64(ot+104)
                            && tmaxz>=load64(ot+88) && tminz<=load64(ot+112) {
                            if puppy_col_tri_hit_ex(mt,0,0,0,ot,near_ptr) {return 1;}
                        }
                        b=b+1;
                    }
                    a=a+1;
                }
            }else if sp<510 {
                let descend_a=0;
                if lb<0 {descend_a=1;}
                else if la>=0 {
                    let sa=(load64(na+24)-load64(na))+(load64(na+32)-load64(na+8))+(load64(na+40)-load64(na+16));
                    let sb=(load64(nb+24)-load64(nb))+(load64(nb+32)-load64(nb+8))+(load64(nb+40)-load64(nb+16));
                    if sa>=sb {descend_a=1;}
                }
                if descend_a {
                    store64(stack+sp*16,la);store64(stack+sp*16+8,ib);sp=sp+1;
                    store64(stack+sp*16,load64(na+56));store64(stack+sp*16+8,ib);sp=sp+1;
                }else {
                    store64(stack+sp*16,ia);store64(stack+sp*16+8,lb);sp=sp+1;
                    store64(stack+sp*16,ia);store64(stack+sp*16+8,load64(nb+56));sp=sp+1;
                }
            }
        }
    }
    return 0;
}

fn puppy_col_bvh_samples_xform(src_body,da,bminx,bminy,bminz,bmaxx,bmaxy,bmaxz,dst_body,db) {
    let src_tris=load64(src_body+16);let src_bvh=load64(src_body+32);let src_root=load64(src_body+48);
    let stack=m_take(64*8);let box=m_take(48);let tri=m_take(144);
    store64(stack,src_root);let sp=1;let tested=0;
    while sp>0 && tested<48 {
        sp=sp-1;
        let ni=load64(stack+sp*8);let nd=src_bvh+ni*64;
        let q=nd;if da {q=puppy_col_xform_box(nd,da,box);}
        if load64(q+24)>=bminx && load64(q)<=bmaxx
            && load64(q+32)>=bminy && load64(q+8)<=bmaxy
            && load64(q+40)>=bminz && load64(q+16)<=bmaxz {
            let left=load64(nd+48);
            if left<0 {
                let count=-left;let first=load64(nd+56);let i=0;
                while i<count && tested<48 {
                    let tr=src_tris+(first+i)*144;
                    if da {tr=puppy_col_xform_tri(tr,da,tri);}
                    if load64(tr+96)>=bminx && load64(tr+72)<=bmaxx
                        && load64(tr+104)>=bminy && load64(tr+80)<=bmaxy
                        && load64(tr+112)>=bminz && load64(tr+88)<=bmaxz {
                        let nudge=2000;
                        let px=(load64(tr)+load64(tr+24)+load64(tr+48))/3-load64(tr+120)*nudge/1000000000;
                        if px>bminx && px<bmaxx {
                            let py=(load64(tr+8)+load64(tr+32)+load64(tr+56))/3-load64(tr+128)*nudge/1000000000;
                            if py>bminy && py<bmaxy {
                                let pz=(load64(tr+16)+load64(tr+40)+load64(tr+64))/3-load64(tr+136)*nudge/1000000000;
                                if pz>bminz && pz<bmaxz && puppy_col_point_inside_xform(px,py,pz,dst_body,db) {return 1;}
                            }
                        }
                        tested=tested+1;
                    }
                    i=i+1;
                }
            }else if sp<62 {
                store64(stack+sp*8,left);sp=sp+1;
                store64(stack+sp*8,load64(nd+56));sp=sp+1;
            }
        }
    }
    return 0;
}

fn puppy_col_mesh_pair_overlap_xform(a,da,box_a,b,db,box_b,tol) {
    let ta=load64(a+16);let tb=load64(b+16);
    if !ta || !tb {return 0;}
    let ax0=load64(box_a);let ay0=load64(box_a+8);let az0=load64(box_a+16);
    let ax1=load64(box_a+24);let ay1=load64(box_a+32);let az1=load64(box_a+40);
    let bx0=load64(box_b);let by0=load64(box_b+8);let bz0=load64(box_b+16);
    let bx1=load64(box_b+24);let by1=load64(box_b+32);let bz1=load64(box_b+40);
    if ax1<=bx0+tol || ax0+tol>=bx1 || ay1<=by0+tol || ay0+tol>=by1 || az1<=bz0+tol || az0+tol>=bz1 {return 0;}
    let mark=m_mark();
    let near_ptr=m_take(8);store64(near_ptr,0);
    let ov_hit=0;
    if da && db && load64(a+24)>load64(b+24) {
        ov_hit=puppy_col_bvh_overlap_xform(tb,load64(b+32),load64(b+48),db,ta,load64(a+32),load64(a+48),da,near_ptr);
    }else {
        ov_hit=puppy_col_bvh_overlap_xform(ta,load64(a+32),load64(a+48),da,tb,load64(b+32),load64(b+48),db,near_ptr);
    }
    if ov_hit {m_reset(mark);return 1;}
    if !load64(near_ptr) && load64(a+112)>0 && load64(a+120) && load64(b+112)>0 && load64(b+120) {
        if puppy_col_comp_inside(a,da,box_a,b,db,bx0,by0,bz0,bx1,by1,bz1) {m_reset(mark);return 1;}
        if puppy_col_comp_inside(b,db,box_b,a,da,ax0,ay0,az0,ax1,ay1,az1) {m_reset(mark);return 1;}
        m_reset(mark);
        return 0;
    }
    let iminx=ax0;if bx0>iminx {iminx=bx0;}
    let iminy=ay0;if by0>iminy {iminy=by0;}
    let iminz=az0;if bz0>iminz {iminz=bz0;}
    let imaxx=ax1;if bx1<imaxx {imaxx=bx1;}
    let imaxy=ay1;if by1<imaxy {imaxy=by1;}
    let imaxz=az1;if bz1<imaxz {imaxz=bz1;}
    let midx=iminx/2+imaxx/2;let midy=iminy/2+imaxy/2;let midz=iminz/2+imaxz/2;
    if puppy_col_point_inside_xform(midx,midy,midz,b,db)
        && puppy_col_point_inside_xform(midx,midy,midz,a,da) {m_reset(mark);return 1;}
    let tri=m_take(144);
    let t0=ta;if da {t0=puppy_col_xform_tri(ta,da,tri);}
    let nudge=2000;
    let px=(load64(t0)+load64(t0+24)+load64(t0+48))/3-load64(t0+120)*nudge/1000000000;
    let py=(load64(t0+8)+load64(t0+32)+load64(t0+56))/3-load64(t0+128)*nudge/1000000000;
    let pz=(load64(t0+16)+load64(t0+40)+load64(t0+64))/3-load64(t0+136)*nudge/1000000000;
    if px>bx0 && px<bx1 && py>by0 && py<by1 && pz>bz0 && pz<bz1 && puppy_col_point_inside_xform(px,py,pz,b,db) {m_reset(mark);return 1;}
    t0=tb;if db {t0=puppy_col_xform_tri(tb,db,tri);}
    px=(load64(t0)+load64(t0+24)+load64(t0+48))/3-load64(t0+120)*nudge/1000000000;
    py=(load64(t0+8)+load64(t0+32)+load64(t0+56))/3-load64(t0+128)*nudge/1000000000;
    pz=(load64(t0+16)+load64(t0+40)+load64(t0+64))/3-load64(t0+136)*nudge/1000000000;
    if px>ax0 && px<ax1 && py>ay0 && py<ay1 && pz>az0 && pz<az1 && puppy_col_point_inside_xform(px,py,pz,a,da) {m_reset(mark);return 1;}
    if puppy_col_bvh_samples_xform(a,da,bx0,by0,bz0,bx1,by1,bz1,b,db) {m_reset(mark);return 1;}
    if puppy_col_bvh_samples_xform(b,db,ax0,ay0,az0,ax1,ay1,az1,a,da) {m_reset(mark);return 1;}
    m_reset(mark);
    return 0;
}

// Compute conservative per-node travel for 1..8 chained rigid ops.
// local layout: [op_count], then ops at +8 + i*64:
//   translation: [0, step_len, disp0]
//   rotation:    [1, px, py, pz, masks(mx=1,my=2,mz=4), dtheta_urad, qhi_urad]
fn puppy_col_local_reach(node,local,cap) {
    if !local {return cap;}
    let n=load64(local);
    if n<=0 {return cap;}
    let loc=0;let shift=0;let i=0;
    while i<n {
        let e=local+8+i*64;
        if !load64(e) {
            loc=loc+load64(e+8);
            shift=shift+load64(e+16);
        }else {
            let masks=load64(e+32);
            let dx=0;let dy=0;let dz=0;
            if masks&1 {
                let px=load64(e+8);
                let a=cg_abs(load64(node)-px);let b=cg_abs(load64(node+24)-px);
                dx=a;if b>dx {dx=b;}dx=(dx+999)/1000;
            }
            if masks&2 {
                let py=load64(e+16);
                let a=cg_abs(load64(node+8)-py);let b=cg_abs(load64(node+32)-py);
                dy=a;if b>dy {dy=b;}dy=(dy+999)/1000;
            }
            if masks&4 {
                let pz=load64(e+24);
                let a=cg_abs(load64(node+16)-pz);let b=cg_abs(load64(node+40)-pz);
                dz=a;if b>dz {dz=b;}dz=(dz+999)/1000;
            }
            let r_nm=0;
            if dx || dy || dz {r_nm=(puppy_col_isqrt(dx*dx+dy*dy+dz*dz)+1)*1000;}
            let radius=r_nm+shift;
            let r_um=(radius+999)/1000;
            let dth=load64(e+40);
            if dth {loc=loc+(r_um*dth+999)/1000+1;}
            if i+1<n {
                let qhi=load64(e+48);
                if qhi {
                    let disp=(r_um*qhi+999)/1000+1;
                    if disp>2*radius {disp=2*radius;}
                    shift=shift+disp;
                }
            }
        }
        if loc>=cap {return cap;}
        i=i+1;
    }
    return loc;
}

fn puppy_col_boxes_strict(na,nb,lx,ly,lz) {
    return load64(na+24)+lx>load64(nb) && load64(nb+24)+lx>load64(na)
        && load64(na+32)+ly>load64(nb+8) && load64(nb+32)+ly>load64(na+8)
        && load64(na+40)+lz>load64(nb+16) && load64(nb+40)+lz>load64(na+16);
}

// --- BVH-Accelerated GJK Separating-Plane Lower Bound ---
fn puppy_col_bvh_support_max(body,delta,dx,dy,dz,out_pt) {
    let lx=dx;let ly=dy;let lz=dz;
    if delta {
        lx=(load64(delta)*dx+load64(delta+24)*dy+load64(delta+48)*dz)/1000000;
        ly=(load64(delta+8)*dx+load64(delta+32)*dy+load64(delta+56)*dz)/1000000;
        lz=(load64(delta+16)*dx+load64(delta+40)*dy+load64(delta+64)*dz)/1000000;
    }
    let tris=load64(body+16);let bvh=load64(body+32);let root=load64(body+48);
    let stack=m_take(64*16);
    let rn=bvh+root*64;
    let rbx=load64(rn+24);if lx<0 {rbx=load64(rn);}
    let rby=load64(rn+32);if ly<0 {rby=load64(rn+8);}
    let rbz=load64(rn+40);if lz<0 {rbz=load64(rn+16);}
    store64(stack,root);store64(stack+8,rbx*lx+rby*ly+rbz*lz);let sp=1;
    let found=0;let best_dot=0;let bx=0;let by=0;let bz=0;
    while sp>0 {
        sp=sp-1;
        let ni=load64(stack+sp*16);let ndot=load64(stack+sp*16+8);
        if !found || ndot>best_dot {
            let nd=bvh+ni*64;let left=load64(nd+48);
            if left<0 {
                let cnt=-left;let first=load64(nd+56);let i=0;
                while i<cnt {
                    let tr=tris+(first+i)*144;
                    let k=0;
                    while k<72 {
                        let vx=load64(tr+k);let vy=load64(tr+k+8);let vz=load64(tr+k+16);
                        let dt=vx*lx+vy*ly+vz*lz;
                        if !found || dt>best_dot {found=1;best_dot=dt;bx=vx;by=vy;bz=vz;}
                        k=k+24;
                    }
                    i=i+1;
                }
            }else if sp<62 {
                let right=load64(nd+56);
                let nl=bvh+left*64;let nr=bvh+right*64;
                let lx0=load64(nl+24);if lx<0 {lx0=load64(nl);}
                let ly0=load64(nl+32);if ly<0 {ly0=load64(nl+8);}
                let lz0=load64(nl+40);if lz<0 {lz0=load64(nl+16);}
                let dl=lx0*lx+ly0*ly+lz0*lz;
                let rx0=load64(nr+24);if lx<0 {rx0=load64(nr);}
                let ry0=load64(nr+32);if ly<0 {ry0=load64(nr+8);}
                let rz0=load64(nr+40);if lz<0 {rz0=load64(nr+16);}
                let dr=rx0*lx+ry0*ly+rz0*lz;
                let okl=!found || dl>best_dot;let okr=!found || dr>best_dot;
                if okl && okr {
                    if dl>=dr {
                        store64(stack+sp*16,right);store64(stack+sp*16+8,dr);sp=sp+1;
                        store64(stack+sp*16,left);store64(stack+sp*16+8,dl);sp=sp+1;
                    }else {
                        store64(stack+sp*16,left);store64(stack+sp*16+8,dl);sp=sp+1;
                        store64(stack+sp*16,right);store64(stack+sp*16+8,dr);sp=sp+1;
                    }
                }else if okl {
                    store64(stack+sp*16,left);store64(stack+sp*16+8,dl);sp=sp+1;
                }else if okr {
                    store64(stack+sp*16,right);store64(stack+sp*16+8,dr);sp=sp+1;
                }
            }
        }
    }
    return puppy_col_xform_pt(bx,by,bz,delta,out_pt);
}

fn puppy_col_gjk_simplex_tri(s0,s1,s2,out_v,out_mask) {
    let ax=puppy_col_f64_from_i64(load64(s0));let ay=puppy_col_f64_from_i64(load64(s0+8));let az=puppy_col_f64_from_i64(load64(s0+16));
    let bx=puppy_col_f64_from_i64(load64(s1));let by=puppy_col_f64_from_i64(load64(s1+8));let bz=puppy_col_f64_from_i64(load64(s1+16));
    let cx=puppy_col_f64_from_i64(load64(s2));let cy=puppy_col_f64_from_i64(load64(s2+8));let cz=puppy_col_f64_from_i64(load64(s2+16));
    let abx=f64_sub(bx,ax);let aby=f64_sub(by,ay);let abz=f64_sub(bz,az);
    let acx=f64_sub(cx,ax);let acy=f64_sub(cy,ay);let acz=f64_sub(cz,az);
    let apx=f64_sub(0,ax);let apy=f64_sub(0,ay);let apz=f64_sub(0,az);
    let d1=f64_add(f64_mul(abx,apx),f64_add(f64_mul(aby,apy),f64_mul(abz,apz)));
    let d2=f64_add(f64_mul(acx,apx),f64_add(f64_mul(acy,apy),f64_mul(acz,apz)));
    let vx=ax;let vy=ay;let vz=az;let mask=1;let done=0;
    if !f64_lt(0,d1) && !f64_lt(0,d2) {done=1;}
    if !done {
        let bpx=f64_sub(0,bx);let bpy=f64_sub(0,by);let bpz=f64_sub(0,bz);
        let d3=f64_add(f64_mul(abx,bpx),f64_add(f64_mul(aby,bpy),f64_mul(abz,bpz)));
        let d4=f64_add(f64_mul(acx,bpx),f64_add(f64_mul(acy,bpy),f64_mul(acz,bpz)));
        if !f64_lt(d3,0) && !f64_lt(d3,d4) {vx=bx;vy=by;vz=bz;mask=2;done=1;}
        if !done {
            let vc=f64_sub(f64_mul(d1,d4),f64_mul(d3,d2));
            if !f64_lt(0,vc) && !f64_lt(d1,0) && !f64_lt(0,d3) {
                let den=f64_sub(d1,d3);let u=0;if f64_magnitude(den) {u=f64_div(d1,den);}
                vx=f64_add(ax,f64_mul(u,abx));vy=f64_add(ay,f64_mul(u,aby));vz=f64_add(az,f64_mul(u,abz));
                mask=3;done=1;
            }
            if !done {
                let cpx=f64_sub(0,cx);let cpy=f64_sub(0,cy);let cpz=f64_sub(0,cz);
                let d5=f64_add(f64_mul(abx,cpx),f64_add(f64_mul(aby,cpy),f64_mul(abz,cpz)));
                let d6=f64_add(f64_mul(acx,cpx),f64_add(f64_mul(acy,cpy),f64_mul(acz,cpz)));
                if !f64_lt(d6,0) && !f64_lt(d6,d5) {vx=cx;vy=cy;vz=cz;mask=4;done=1;}
                if !done {
                    let vb=f64_sub(f64_mul(d5,d2),f64_mul(d1,d6));
                    if !f64_lt(0,vb) && !f64_lt(d2,0) && !f64_lt(0,d6) {
                        let den=f64_sub(d2,d6);let w=0;if f64_magnitude(den) {w=f64_div(d2,den);}
                        vx=f64_add(ax,f64_mul(w,acx));vy=f64_add(ay,f64_mul(w,acy));vz=f64_add(az,f64_mul(w,acz));
                        mask=5;done=1;
                    }
                    if !done {
                        let va=f64_sub(f64_mul(d3,d6),f64_mul(d5,d4));
                        let d43=f64_sub(d4,d3);let d56=f64_sub(d5,d6);
                        if !f64_lt(0,va) && !f64_lt(d43,0) && !f64_lt(d56,0) {
                            let den=f64_add(d43,d56);let w=0;if f64_magnitude(den) {w=f64_div(d43,den);}
                            vx=f64_add(bx,f64_mul(w,f64_sub(cx,bx)));
                            vy=f64_add(by,f64_mul(w,f64_sub(cy,by)));
                            vz=f64_add(bz,f64_mul(w,f64_sub(cz,bz)));
                            mask=6;done=1;
                        }
                        if !done {
                            let sum=f64_add(va,f64_add(vb,vc));
                            if f64_magnitude(sum) {
                                let inv=f64_div(0x3ff0000000000000,sum);
                                let u=f64_mul(vb,inv);let w=f64_mul(vc,inv);
                                vx=f64_add(ax,f64_add(f64_mul(abx,u),f64_mul(acx,w)));
                                vy=f64_add(ay,f64_add(f64_mul(aby,u),f64_mul(acy,w)));
                                vz=f64_add(az,f64_add(f64_mul(abz,u),f64_mul(acz,w)));
                                mask=7;
                            }
                        }
                    }
                }
            }
        }
    }
    store64(out_v,f64_to_i64_round(vx));
    store64(out_v+8,f64_to_i64_round(vy));
    store64(out_v+16,f64_to_i64_round(vz));
    store64(out_mask,mask);
    return f64_add(f64_mul(vx,vx),f64_add(f64_mul(vy,vy),f64_mul(vz,vz)));
}

fn puppy_col_gjk_face_outside(a,b,c,opp) {
    let abx=puppy_col_f64_from_i64(load64(b)-load64(a));
    let aby=puppy_col_f64_from_i64(load64(b+8)-load64(a+8));
    let abz=puppy_col_f64_from_i64(load64(b+16)-load64(a+16));
    let acx=puppy_col_f64_from_i64(load64(c)-load64(a));
    let acy=puppy_col_f64_from_i64(load64(c+8)-load64(a+8));
    let acz=puppy_col_f64_from_i64(load64(c+16)-load64(a+16));
    let nx=f64_sub(f64_mul(aby,acz),f64_mul(abz,acy));
    let ny=f64_sub(f64_mul(abz,acx),f64_mul(abx,acz));
    let nz=f64_sub(f64_mul(abx,acy),f64_mul(aby,acx));
    let s_o=f64_add(f64_mul(nx,puppy_col_f64_from_i64(0-load64(a))),
        f64_add(f64_mul(ny,puppy_col_f64_from_i64(0-load64(a+8))),
                f64_mul(nz,puppy_col_f64_from_i64(0-load64(a+16)))));
    let s_d=f64_add(f64_mul(nx,puppy_col_f64_from_i64(load64(opp)-load64(a))),
        f64_add(f64_mul(ny,puppy_col_f64_from_i64(load64(opp+8)-load64(a+8))),
                f64_mul(nz,puppy_col_f64_from_i64(load64(opp+16)-load64(a+16)))));
    if !f64_magnitude(s_d) {return 1;}
    return f64_lt(f64_mul(s_o,s_d),0);
}

fn puppy_col_gjk_lower_bound(a,da,box_a,b,db,box_b,stop_nm) {
    let mag_a=0;let mag_b=0;let i=64;
    while i<112 {
        let va=cg_abs(load64(a+i));if va>mag_a {mag_a=va;}
        let vb=cg_abs(load64(b+i));if vb>mag_b {mag_b=vb;}
        i=i+8;
    }
    i=0;
    while i<48 {
        let va=cg_abs(load64(box_a+i));if va>mag_a {mag_a=va;}
        let vb=cg_abs(load64(box_b+i));if vb>mag_b {mag_b=vb;}
        i=i+8;
    }
    if mag_a>2000000000 || mag_b>2000000000 {return 0;}
    let err_margin=12000+(mag_a+mag_b)/25000;
    let mark=m_mark();
    let simp=m_take(4*24);let tmp_s=m_take(3*24);let pa=m_take(24);let pb=m_take(24);let w=m_take(24);
    let cand_v=m_take(24);let best_v=m_take(24);let mask_ptr=m_take(8);
    let vx=(load64(box_b)/2+load64(box_b+24)/2)-(load64(box_a)/2+load64(box_a+24)/2);
    let vy=(load64(box_b+8)/2+load64(box_b+32)/2)-(load64(box_a+8)/2+load64(box_a+32)/2);
    let vz=(load64(box_b+16)/2+load64(box_b+40)/2)-(load64(box_a+16)/2+load64(box_a+40)/2);
    if !vx && !vy && !vz {vx=1000000;}
    let sc=0;let best_lb=0;let iter=0;
    while iter<12 {
        let maxc=cg_abs(vx);if cg_abs(vy)>maxc {maxc=cg_abs(vy);}if cg_abs(vz)>maxc {maxc=cg_abs(vz);}
        if maxc<=1000 {m_reset(mark);return best_lb;}
        let dx=0;let dy=0;let dz=0;
        if maxc>=1000000 {
            let sdiv=maxc/1000000+1;dx=vx/sdiv;dy=vy/sdiv;dz=vz/sdiv;
        }else {
            dx=vx*1000000/maxc;dy=vy*1000000/maxc;dz=vz*1000000/maxc;
        }
        let d_len_up=puppy_col_isqrt(dx*dx+dy*dy+dz*dz)+1;
        puppy_col_bvh_support_max(a,da,dx,dy,dz,pa);
        puppy_col_bvh_support_max(b,db,-dx,-dy,-dz,pb);
        let wx=load64(pb)-load64(pa);let wy=load64(pb+8)-load64(pa+8);let wz=load64(pb+16)-load64(pa+16);
        store64(w,wx);store64(w+8,wy);store64(w+16,wz);
        let gap_num=dx*wx+dy*wy+dz*wz;
        let d_raw=gap_num/d_len_up;
        if gap_num>0 {
            let d_plane=d_raw-err_margin;
            if d_plane>best_lb {best_lb=d_plane;}
            if best_lb>stop_nm {m_reset(mark);return best_lb;}
        }
        if sc>0 {
            let ux=vx/1000;let uy=vy/1000;let uz=vz/1000;
            let v_len=puppy_col_isqrt(ux*ux+uy*uy+uz*uz)*1000;
            if d_raw>=v_len-5000 {m_reset(mark);return best_lb;}
        }
        if !sc {
            m_copy(simp,w,24);sc=1;vx=wx;vy=wy;vz=wz;
        }else if sc==1 {
            let s0x=load64(simp);let s0y=load64(simp+8);let s0z=load64(simp+16);
            let ex=f64_sub(puppy_col_f64_from_i64(s0x),puppy_col_f64_from_i64(wx));
            let ey=f64_sub(puppy_col_f64_from_i64(s0y),puppy_col_f64_from_i64(wy));
            let ez=f64_sub(puppy_col_f64_from_i64(s0z),puppy_col_f64_from_i64(wz));
            let fwx=puppy_col_f64_from_i64(wx);let fwy=puppy_col_f64_from_i64(wy);let fwz=puppy_col_f64_from_i64(wz);
            let num=f64_sub(0,f64_add(f64_mul(fwx,ex),f64_add(f64_mul(fwy,ey),f64_mul(fwz,ez))));
            let den=f64_add(f64_mul(ex,ex),f64_add(f64_mul(ey,ey),f64_mul(ez,ez)));
            if !f64_lt(0,num) || !f64_magnitude(den) {
                m_copy(simp,w,24);sc=1;vx=wx;vy=wy;vz=wz;
            }else if !f64_lt(num,den) {
                sc=1;vx=s0x;vy=s0y;vz=s0z;
            }else {
                let t=f64_div(num,den);
                m_copy(simp+24,w,24);sc=2;
                vx=f64_to_i64_round(f64_add(fwx,f64_mul(t,ex)));
                vy=f64_to_i64_round(f64_add(fwy,f64_mul(t,ey)));
                vz=f64_to_i64_round(f64_add(fwz,f64_mul(t,ez)));
            }
        }else if sc==2 {
            puppy_col_gjk_simplex_tri(simp,simp+24,w,cand_v,mask_ptr);
            let mask=load64(mask_ptr);let ns=0;
            if mask&1 {if ns!=0 {m_copy(simp+ns*24,simp,24);}ns=ns+1;}
            if mask&2 {if ns!=1 {m_copy(simp+ns*24,simp+24,24);}ns=ns+1;}
            if mask&4 {m_copy(simp+ns*24,w,24);ns=ns+1;}
            sc=ns;vx=load64(cand_v);vy=load64(cand_v+8);vz=load64(cand_v+16);
        }else {
            let f0=puppy_col_gjk_face_outside(w,simp,simp+24,simp+48);
            let f1=puppy_col_gjk_face_outside(w,simp+24,simp+48,simp);
            let f2=puppy_col_gjk_face_outside(w,simp+48,simp,simp+24);
            if !f0 && !f1 && !f2 {m_reset(mark);return best_lb;}
            let have=0;let bd2=0;let bface=-1;let bmask=0;
            if f0 {
                let d2=puppy_col_gjk_simplex_tri(w,simp,simp+24,cand_v,mask_ptr);
                have=1;bd2=d2;bface=0;bmask=load64(mask_ptr);m_copy(best_v,cand_v,24);
            }
            if f1 {
                let d2=puppy_col_gjk_simplex_tri(w,simp+24,simp+48,cand_v,mask_ptr);
                if !have || f64_lt(d2,bd2) {have=1;bd2=d2;bface=1;bmask=load64(mask_ptr);m_copy(best_v,cand_v,24);}
            }
            if f2 {
                let d2=puppy_col_gjk_simplex_tri(w,simp+48,simp,cand_v,mask_ptr);
                if !have || f64_lt(d2,bd2) {have=1;bd2=d2;bface=2;bmask=load64(mask_ptr);m_copy(best_v,cand_v,24);}
            }
            let p0=w;let p1=simp;let p2=simp+24;
            if bface==1 {p1=simp+24;p2=simp+48;}
            else if bface==2 {p1=simp+48;p2=simp;}
            let ns=0;
            if bmask&1 {m_copy(tmp_s+ns*24,p0,24);ns=ns+1;}
            if bmask&2 {m_copy(tmp_s+ns*24,p1,24);ns=ns+1;}
            if bmask&4 {m_copy(tmp_s+ns*24,p2,24);ns=ns+1;}
            m_copy(simp,tmp_s,ns*24);
            sc=ns;vx=load64(best_v);vy=load64(best_v+8);vz=load64(best_v+16);
        }
        iter=iter+1;
    }
    m_reset(mark);
    return best_lb;
}

// Returns 0 = entire subinterval certified clear, 1 = limit>0 violated (exact gap),
// 2 = undecided (certified safe fraction 0..1024 written to out_scale_ptr).
fn puppy_col_xform_swept_distance(base_a,da,base_b,db,lim_x,lim_y,lim_z,limit,reach_a,reach_b,local_a,local_b,resolution,limit_clear,out_gap_ptr,out_scale_ptr) {
    let mark=m_mark();
    if da && db {
        if load64(base_a+24)>load64(base_b+24) {
            let tmp=base_a;base_a=base_b;base_b=tmp;
            tmp=da;da=db;db=tmp;
            tmp=reach_a;reach_a=reach_b;reach_b=tmp;
            tmp=local_a;local_a=local_b;local_b=tmp;
        }
        let t_rel=m_take(96);puppy_col_rel_xform(da,db,t_rel);
        let rlim=m_take(24);puppy_col_rel_limits(db,lim_x,lim_y,lim_z,rlim);
        da=t_rel;db=0;
        lim_x=load64(rlim);lim_y=load64(rlim+8);lim_z=load64(rlim+16);
    }else if !da && db {
        let tmp=base_a;base_a=base_b;base_b=tmp;
        tmp=da;da=db;db=tmp;
        tmp=reach_a;reach_a=reach_b;reach_b=tmp;
        tmp=local_a;local_a=local_b;local_b=tmp;
    }
    let ta=load64(base_a+16);let ba=load64(base_a+32);let ra=load64(base_a+48);
    let tb=load64(base_b+16);let bb=load64(base_b+32);let rb=load64(base_b+48);
    let stack=m_take(64*32);
    let box_a=m_take(48);let gaps=m_take(24);
    let tbuf_a=m_take(4*144);
    let td2_ptr=m_take(8);let tnm_ptr=m_take(8);
    let cur_scale=1024;let violated=0;let best_nm=limit;
    let fast_abort=!limit || limit_clear;
    let reach_tot=reach_a+reach_b;
    let last_ia=-1;
    let flim=puppy_col_f64_from_i64(limit);let best_d2=f64_mul(flim,flim);
    store64(stack,ra);store64(stack+8,rb);store64(stack+16,reach_a);store64(stack+24,reach_b);let sp=1;
    while sp>0 {
        sp=sp-1;
        let ia=load64(stack+sp*32);let ib=load64(stack+sp*32+8);
        let r_a=load64(stack+sp*32+16);let r_b=load64(stack+sp*32+24);
        let na=ba+ia*64;let nb=bb+ib*64;
        let qa=na;
        if da {
            if ia!=last_ia {puppy_col_xform_box(na,da,box_a);last_ia=ia;}
            qa=box_a;
        }
        if puppy_col_boxes_strict(qa,nb,lim_x,lim_y,lim_z) {
            puppy_col_box_gaps(qa,nb,gaps);
            let gx=load64(gaps);let gy=load64(gaps+8);let gz=load64(gaps+16);
            let loc_r=r_a+r_b;
            let eff_lim=best_nm;
            if !violated {eff_lim=limit+(loc_r*cur_scale+1023)/1024;}
            if puppy_col_gaps_within(gx,gy,gz,eff_lim) {
                let la=load64(na+48);let lb=load64(nb+48);
                if la<0 && lb<0 {
                    let ca=-la;let fa=load64(na+56);
                    let cb=-lb;let fb=load64(nb+56);
                    let a=0;
                    if da {
                        while a<ca {
                            puppy_col_xform_tri(ta+(fa+a)*144,da,tbuf_a+a*144);
                            a=a+1;
                        }
                    }
                    a=0;
                    while a<ca {
                        let mt=ta+(fa+a)*144;if da {mt=tbuf_a+a*144;}
                        let b=0;
                        while b<cb {
                            let ot=tb+(fb+b)*144;
                            if puppy_col_boxes_strict(mt+72,ot+72,lim_x,lim_y,lim_z) {
                                puppy_col_box_gaps(mt+72,ot+72,gaps);
                                gx=load64(gaps);gy=load64(gaps+8);gz=load64(gaps+16);
                                eff_lim=best_nm;
                                if !violated {eff_lim=limit+(loc_r*cur_scale+1023)/1024;}
                                if puppy_col_gaps_within(gx,gy,gz,eff_lim) {
                                    let skip_eff=0;
                                    if fast_abort && !violated && reach_tot>resolution {
                                        let abort_nm=limit+(loc_r>>2);
                                        if abort_nm>0 && puppy_col_gaps_within(gx,gy,gz,abort_nm) {
                                            let fab=puppy_col_f64_from_i64(abort_nm);
                                            store64(td2_ptr,f64_mul(fab,fab));
                                            store64(tnm_ptr,abort_nm);
                                            if puppy_col_tri_tri_dist2_nm2(mt,ot,td2_ptr,tnm_ptr,1) {
                                                m_reset(mark);store64(out_scale_ptr,0);return 2;
                                            }
                                            if eff_lim<=abort_nm {skip_eff=1;}
                                        }
                                    }else if limit>0 && !violated && cur_scale>0 && reach_tot>resolution && !puppy_col_gaps_within(gx,gy,gz,limit) {
                                        let abort_nm=limit+(loc_r>>2);
                                        if puppy_col_gaps_within(gx,gy,gz,abort_nm) {
                                            let fab=puppy_col_f64_from_i64(abort_nm);
                                            store64(td2_ptr,f64_mul(fab,fab));
                                            store64(tnm_ptr,abort_nm);
                                            if puppy_col_tri_tri_dist2_nm2(mt,ot,td2_ptr,tnm_ptr,1) {
                                                cur_scale=0;skip_eff=1;
                                            }else if eff_lim<=abort_nm {skip_eff=1;}
                                        }
                                    }
                                    if !skip_eff {
                                        let feff=puppy_col_f64_from_i64(eff_lim);
                                        let eff_d2=f64_mul(feff,feff);
                                        store64(td2_ptr,eff_d2);
                                        store64(tnm_ptr,eff_lim);
                                        puppy_col_tri_tri_dist2_nm2(mt,ot,td2_ptr,tnm_ptr,0);
                                        let d2=load64(td2_ptr);
                                        if f64_lt(d2,eff_d2) {
                                            let sqrt_d=f64_sqrt(d2);
                                            let d_floor=f64_to_i64_trunc(sqrt_d);
                                            let d_round=f64_to_i64_round(sqrt_d);
                                            if limit>0 && !limit_clear && d_round<limit && f64_lt(d2,best_d2) {
                                                violated=1;best_d2=d2;best_nm=d_round;
                                            }else if !violated {
                                                if d_floor<=limit {
                                                    if reach_tot>resolution {
                                                        cur_scale=0;
                                                        if fast_abort {m_reset(mark);store64(out_scale_ptr,0);return 2;}
                                                    }
                                                }else if d_floor-limit<=loc_r {
                                                    if reach_tot>resolution {
                                                        let s_tri=((d_floor-limit-1)*1024)/loc_r;
                                                        if s_tri<256 {s_tri=0;}
                                                        if s_tri<cur_scale {cur_scale=s_tri;}
                                                        if !cur_scale && fast_abort {m_reset(mark);store64(out_scale_ptr,0);return 2;}
                                                    }
                                                }
                                            }
                                        }
                                    }
                                }
                            }
                            b=b+1;
                        }
                        a=a+1;
                    }
                }else if sp<62 {
                    let descend_a=0;
                    if lb<0 {descend_a=1;}
                    else if la>=0 {
                        let sza=(load64(na+24)-load64(na))+(load64(na+32)-load64(na+8))+(load64(na+40)-load64(na+16));
                        let szb=(load64(nb+24)-load64(nb))+(load64(nb+32)-load64(nb+8))+(load64(nb+40)-load64(nb+16));
                        if sza>=szb {descend_a=1;}
                    }
                    let c0a=ia;let c0b=ib;let c1a=ia;let c1b=ib;
                    let r0a=r_a;let r0b=r_b;let r1a=r_a;let r1b=r_b;
                    let ok0=0;let k0=0;let ok1=0;let k1=0;
                    if descend_a {
                        c0a=la;c1a=load64(na+56);
                        let q0a=ba+c0a*64;if da {q0a=puppy_col_xform_box(q0a,da,box_a);last_ia=c0a;}
                        if puppy_col_boxes_strict(q0a,nb,lim_x,lim_y,lim_z) {
                            puppy_col_box_gaps(q0a,nb,gaps);
                            r0a=puppy_col_local_reach(ba+c0a*64,local_a,reach_a);
                            let e0=best_nm;if !violated {e0=limit+((r0a+r_b)*cur_scale+1023)/1024;}
                            if puppy_col_gaps_within(load64(gaps),load64(gaps+8),load64(gaps+16),e0) {
                                ok0=1;k0=puppy_col_box_sort_key(load64(gaps),load64(gaps+8),load64(gaps+16));
                            }
                        }
                        let q1a=ba+c1a*64;if da {q1a=puppy_col_xform_box(q1a,da,box_a);last_ia=c1a;}
                        if puppy_col_boxes_strict(q1a,nb,lim_x,lim_y,lim_z) {
                            puppy_col_box_gaps(q1a,nb,gaps);
                            r1a=puppy_col_local_reach(ba+c1a*64,local_a,reach_a);
                            let e1=best_nm;if !violated {e1=limit+((r1a+r_b)*cur_scale+1023)/1024;}
                            if puppy_col_gaps_within(load64(gaps),load64(gaps+8),load64(gaps+16),e1) {
                                ok1=1;k1=puppy_col_box_sort_key(load64(gaps),load64(gaps+8),load64(gaps+16));
                            }
                        }
                    }else {
                        c0b=lb;c1b=load64(nb+56);
                        let q0b=bb+c0b*64;
                        if puppy_col_boxes_strict(qa,q0b,lim_x,lim_y,lim_z) {
                            puppy_col_box_gaps(qa,q0b,gaps);
                            r0b=puppy_col_local_reach(q0b,local_b,reach_b);
                            let e0=best_nm;if !violated {e0=limit+((r_a+r0b)*cur_scale+1023)/1024;}
                            if puppy_col_gaps_within(load64(gaps),load64(gaps+8),load64(gaps+16),e0) {
                                ok0=1;k0=puppy_col_box_sort_key(load64(gaps),load64(gaps+8),load64(gaps+16));
                            }
                        }
                        let q1b=bb+c1b*64;
                        if puppy_col_boxes_strict(qa,q1b,lim_x,lim_y,lim_z) {
                            puppy_col_box_gaps(qa,q1b,gaps);
                            r1b=puppy_col_local_reach(q1b,local_b,reach_b);
                            let e1=best_nm;if !violated {e1=limit+((r_a+r1b)*cur_scale+1023)/1024;}
                            if puppy_col_gaps_within(load64(gaps),load64(gaps+8),load64(gaps+16),e1) {
                                ok1=1;k1=puppy_col_box_sort_key(load64(gaps),load64(gaps+8),load64(gaps+16));
                            }
                        }
                    }
                    if ok0 && ok1 {
                        if k0<=k1 {
                            store64(stack+sp*32,c1a);store64(stack+sp*32+8,c1b);store64(stack+sp*32+16,r1a);store64(stack+sp*32+24,r1b);sp=sp+1;
                            store64(stack+sp*32,c0a);store64(stack+sp*32+8,c0b);store64(stack+sp*32+16,r0a);store64(stack+sp*32+24,r0b);sp=sp+1;
                        }else {
                            store64(stack+sp*32,c0a);store64(stack+sp*32+8,c0b);store64(stack+sp*32+16,r0a);store64(stack+sp*32+24,r0b);sp=sp+1;
                            store64(stack+sp*32,c1a);store64(stack+sp*32+8,c1b);store64(stack+sp*32+16,r1a);store64(stack+sp*32+24,r1b);sp=sp+1;
                        }
                    }else if ok0 {
                        store64(stack+sp*32,c0a);store64(stack+sp*32+8,c0b);store64(stack+sp*32+16,r0a);store64(stack+sp*32+24,r0b);sp=sp+1;
                    }else if ok1 {
                        store64(stack+sp*32,c1a);store64(stack+sp*32+8,c1b);store64(stack+sp*32+16,r1a);store64(stack+sp*32+24,r1b);sp=sp+1;
                    }
                }else {
                    cur_scale=0;
                    if fast_abort {m_reset(mark);store64(out_scale_ptr,0);return 2;}
                }
            }
        }
    }
    m_reset(mark);
    if violated {store64(out_gap_ptr,best_nm);return 1;}
    if cur_scale==1024 {return 0;}
    store64(out_scale_ptr,cur_scale);
    return 2;
}

fn puppy_col_mesh_pair_min_dist_um(ta,ba,ra,ax0,ay0,az0,ax1,ay1,az1,tb,bb,rb,bx0,by0,bz0,bx1,by1,bz1) {
    if !ta || !tb || !ba || !bb {return 0;}
    if puppy_col_mesh_pair_overlap(ta,ba,ra,ax0,ay0,az0,ax1,ay1,az1,tb,bb,rb,bx0,by0,bz0,bx1,by1,bz1,0) {
        return 0;
    }
    return (puppy_col_surface_distance_nm(ta,ba,ra,tb,bb,rb,1000000000000,0)+500)/1000;
}

fn puppy_col_mesh_pair_within_um(ta,ba,ra,ax0,ay0,az0,ax1,ay1,az1,tb,bb,rb,bx0,by0,bz0,bx1,by1,bz1,max_um) {
    if !ta || !tb || !ba || !bb {return 0;}
    let max_nm=max_um*1000;
    if ax1+max_nm<bx0 || bx1+max_nm<ax0 || ay1+max_nm<by0 || by1+max_nm<ay0 || az1+max_nm<bz0 || bz1+max_nm<az0 {
        return 0;
    }
    if puppy_col_surface_distance_nm(ta,ba,ra,tb,bb,rb,max_nm,1) {return 1;}
    if ax1>bx0 && bx1>ax0 && ay1>by0 && by1>ay0 && az1>bz0 && bz1>az0 {
        return puppy_col_mesh_pair_overlap(ta,ba,ra,ax0,ay0,az0,ax1,ay1,az1,tb,bb,rb,bx0,by0,bz0,bx1,by1,bz1,0);
    }
    return 0;
}

fn puppy_col_closest_pt_tri_f3(p,a,b,c,out_q) {
    let fzero=f64_from_i64(0);let fone=f64_from_i64(1);
    let ax=load64(a);let ay=load64(a+8);let az=load64(a+16);
    let bx=load64(b);let by=load64(b+8);let bz=load64(b+16);
    let cx=load64(c);let cy=load64(c+8);let cz=load64(c+16);
    let px=load64(p);let py=load64(p+8);let pz=load64(p+16);

    let abx=f64_sub(bx,ax);let aby=f64_sub(by,ay);let abz=f64_sub(bz,az);
    let acx=f64_sub(cx,ax);let acy=f64_sub(cy,ay);let acz=f64_sub(cz,az);
    let apx=f64_sub(px,ax);let apy=f64_sub(py,ay);let apz=f64_sub(pz,az);

    let d1=f64_add(f64_mul(abx,apx),f64_add(f64_mul(aby,apy),f64_mul(abz,apz)));
    let d2=f64_add(f64_mul(acx,apx),f64_add(f64_mul(acy,apy),f64_mul(acz,apz)));
    if !f64_lt(fzero,d1) && !f64_lt(fzero,d2) {
        store64(out_q,ax);store64(out_q+8,ay);store64(out_q+16,az);return 1;
    }

    let bpx=f64_sub(px,bx);let bpy=f64_sub(py,by);let bpz=f64_sub(pz,bz);
    let d3=f64_add(f64_mul(abx,bpx),f64_add(f64_mul(aby,bpy),f64_mul(abz,bpz)));
    let d4=f64_add(f64_mul(acx,bpx),f64_add(f64_mul(acy,bpy),f64_mul(acz,bpz)));
    if !f64_lt(d3,fzero) && !f64_lt(d3,d4) {
        store64(out_q,bx);store64(out_q+8,by);store64(out_q+16,bz);return 1;
    }

    let vc=f64_sub(f64_mul(d1,d4),f64_mul(d3,d2));
    if !f64_lt(fzero,vc) && !f64_lt(d1,fzero) && !f64_lt(fzero,d3) {
        let v=f64_div(d1,f64_sub(d1,d3));
        store64(out_q,f64_add(ax,f64_mul(v,abx)));
        store64(out_q+8,f64_add(ay,f64_mul(v,aby)));
        store64(out_q+16,f64_add(az,f64_mul(v,abz)));
        return 1;
    }

    let cpx=f64_sub(px,cx);let cpy=f64_sub(py,cy);let cpz=f64_sub(pz,cz);
    let d5=f64_add(f64_mul(abx,cpx),f64_add(f64_mul(aby,cpy),f64_mul(abz,cpz)));
    let d6=f64_add(f64_mul(acx,cpx),f64_add(f64_mul(acy,cpy),f64_mul(acz,cpz)));
    if !f64_lt(d6,fzero) && !f64_lt(d6,d5) {
        store64(out_q,cx);store64(out_q+8,cy);store64(out_q+16,cz);return 1;
    }

    let vb=f64_sub(f64_mul(d5,d2),f64_mul(d1,d6));
    if !f64_lt(fzero,vb) && !f64_lt(d2,fzero) && !f64_lt(fzero,d6) {
        let w=f64_div(d2,f64_sub(d2,d6));
        store64(out_q,f64_add(ax,f64_mul(w,acx)));
        store64(out_q+8,f64_add(ay,f64_mul(w,acy)));
        store64(out_q+16,f64_add(az,f64_mul(w,acz)));
        return 1;
    }

    let va=f64_sub(f64_mul(d3,d6),f64_mul(d5,d4));
    let d43=f64_sub(d4,d3);let d56=f64_sub(d5,d6);
    if !f64_lt(fzero,va) && !f64_lt(d43,fzero) && !f64_lt(d56,fzero) {
        let w=f64_div(d43,f64_add(d43,d56));
        store64(out_q,f64_add(bx,f64_mul(w,f64_sub(cx,bx))));
        store64(out_q+8,f64_add(by,f64_mul(w,f64_sub(cy,by))));
        store64(out_q+16,f64_add(bz,f64_mul(w,f64_sub(cz,bz))));
        return 1;
    }

    let denom=f64_div(fone,f64_add(va,f64_add(vb,vc)));
    let v=f64_mul(vb,denom);
    let w=f64_mul(vc,denom);
    store64(out_q,f64_add(ax,f64_add(f64_mul(abx,v),f64_mul(acx,w))));
    store64(out_q+8,f64_add(ay,f64_add(f64_mul(aby,v),f64_mul(acy,w))));
    store64(out_q+16,f64_add(az,f64_add(f64_mul(abz,v),f64_mul(acz,w))));
    return 1;
}

fn puppy_col_node_d2_mm(nd,px_mm,py_mm,pz_mm,inv_mil) {
    let fzero=f64_from_i64(0);
    let bx0=f64_mul(f64_from_i64(load64(nd)),inv_mil);
    let by0=f64_mul(f64_from_i64(load64(nd+8)),inv_mil);
    let bz0=f64_mul(f64_from_i64(load64(nd+16)),inv_mil);
    let bx1=f64_mul(f64_from_i64(load64(nd+24)),inv_mil);
    let by1=f64_mul(f64_from_i64(load64(nd+32)),inv_mil);
    let bz1=f64_mul(f64_from_i64(load64(nd+40)),inv_mil);
    let dx=fzero;
    if f64_lt(px_mm,bx0) {dx=f64_sub(bx0,px_mm);} else if f64_lt(bx1,px_mm) {dx=f64_sub(px_mm,bx1);}
    let dy=fzero;
    if f64_lt(py_mm,by0) {dy=f64_sub(by0,py_mm);} else if f64_lt(by1,py_mm) {dy=f64_sub(py_mm,by1);}
    let dz=fzero;
    if f64_lt(pz_mm,bz0) {dz=f64_sub(bz0,pz_mm);} else if f64_lt(bz1,pz_mm) {dz=f64_sub(pz_mm,bz1);}
    return f64_add(f64_mul(dx,dx),f64_add(f64_mul(dy,dy),f64_mul(dz,dz)));
}

fn puppy_col_nearest_surface(px_mm,py_mm,pz_mm,tris,bvh,root,max_dist_mm,out_pt_f3,out_norm_f3) {
    let mil=f64_from_i64(1000000);
    let inv_mil=f64_div(f64_from_i64(1),mil);
    let best_d2=f64_mul(max_dist_mm,max_dist_mm);
    let found=0;
    let px_nm=f64_to_i64_round(f64_mul(px_mm,mil));
    let py_nm=f64_to_i64_round(f64_mul(py_mm,mil));
    let pz_nm=f64_to_i64_round(f64_mul(pz_mm,mil));
    let r_nm=f64_to_i64_round(f64_mul(max_dist_mm,mil))+1000;

    if !puppy_col_ns_buf {puppy_col_ns_buf=alloc(1024);}
    let p=puppy_col_ns_buf;store64(p,px_mm);store64(p+8,py_mm);store64(p+16,pz_mm);
    let a=puppy_col_ns_buf+24;let b=puppy_col_ns_buf+48;let c=puppy_col_ns_buf+72;let q=puppy_col_ns_buf+96;
    let stack=puppy_col_ns_buf+128;
    store64(stack,root);let sp=1;

    while sp>0 {
        sp=sp-1;
        let ni=load64(stack+sp*8);
        let nd=bvh+ni*64;
        let box_d2=puppy_col_node_d2_mm(nd,px_mm,py_mm,pz_mm,inv_mil);
        if f64_lt(box_d2,best_d2) {
            let left=load64(nd+48);
            if left<0 {
                let count=-left;let first=load64(nd+56);let i=0;
                while i<count {
                    let tr=tris+(first+i)*144;
                    if px_nm>=load64(tr+72)-r_nm && px_nm<=load64(tr+96)+r_nm
                        && py_nm>=load64(tr+80)-r_nm && py_nm<=load64(tr+104)+r_nm
                        && pz_nm>=load64(tr+88)-r_nm && pz_nm<=load64(tr+112)+r_nm {
                        store64(a,f64_mul(f64_from_i64(load64(tr)),inv_mil));
                        store64(a+8,f64_mul(f64_from_i64(load64(tr+8)),inv_mil));
                        store64(a+16,f64_mul(f64_from_i64(load64(tr+16)),inv_mil));
                        store64(b,f64_mul(f64_from_i64(load64(tr+24)),inv_mil));
                        store64(b+8,f64_mul(f64_from_i64(load64(tr+32)),inv_mil));
                        store64(b+16,f64_mul(f64_from_i64(load64(tr+40)),inv_mil));
                        store64(c,f64_mul(f64_from_i64(load64(tr+48)),inv_mil));
                        store64(c+8,f64_mul(f64_from_i64(load64(tr+56)),inv_mil));
                        store64(c+16,f64_mul(f64_from_i64(load64(tr+64)),inv_mil));
                        puppy_col_closest_pt_tri_f3(p,a,b,c,q);
                        let qx=f64_sub(load64(q),px_mm);
                        let qy=f64_sub(load64(q+8),py_mm);
                        let qz=f64_sub(load64(q+16),pz_mm);
                        let d2=f64_add(f64_mul(qx,qx),f64_add(f64_mul(qy,qy),f64_mul(qz,qz)));
                        if f64_lt(d2,best_d2) {
                            best_d2=d2;found=1;
                            r_nm=f64_to_i64_round(f64_mul(f64_sqrt(best_d2),mil))+1000;
                            if out_pt_f3 {m_copy(out_pt_f3,q,24);}
                            if out_norm_f3 {
                                store64(out_norm_f3,f64_mul(f64_from_i64(load64(tr+120)),inv_mil));
                                store64(out_norm_f3+8,f64_mul(f64_from_i64(load64(tr+128)),inv_mil));
                                store64(out_norm_f3+16,f64_mul(f64_from_i64(load64(tr+136)),inv_mil));
                            }
                        }
                    }
                    i=i+1;
                }
            }else if sp<62 {
                let right=load64(nd+56);
                let dl=puppy_col_node_d2_mm(bvh+left*64,px_mm,py_mm,pz_mm,inv_mil);
                let dr=puppy_col_node_d2_mm(bvh+right*64,px_mm,py_mm,pz_mm,inv_mil);
                let hl=f64_lt(dl,best_d2);let hr=f64_lt(dr,best_d2);
                if hl && hr {
                    if f64_lt(dl,dr) {
                        store64(stack+sp*8,right);sp=sp+1;
                        store64(stack+sp*8,left);sp=sp+1;
                    }else {
                        store64(stack+sp*8,left);sp=sp+1;
                        store64(stack+sp*8,right);sp=sp+1;
                    }
                }else if hl {
                    store64(stack+sp*8,left);sp=sp+1;
                }else if hr {
                    store64(stack+sp*8,right);sp=sp+1;
                }
            }
        }
    }
    return found;
}
