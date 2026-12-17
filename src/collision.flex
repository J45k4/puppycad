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
    let e1=cg_v((bx-ax)/1000,(by-ay)/1000,(bz-az)/1000);
    let e2=cg_v((cx-ax)/1000,(cy-ay)/1000,(cz-az)/1000);
    let n=cg_normal(cg_cross(e1,e2));
    if n {store64(dst+120,load64(n));store64(dst+128,load64(n+8));store64(dst+136,load64(n+16));}
    else {store64(dst+120,0);store64(dst+128,0);store64(dst+136,0);}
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
    let bound=f64_mul(f64_from_i64(4),f64_add(face,f64_add(a,b)));
    return f64_lt(bound,volume&0x7fffffffffffffff);
}

fn puppy_col_seg_tri(p0x,p0y,p0z,p1x,p1y,p1z,v0x,v0y,v0z,v1x,v1y,v1z,v2x,v2y,v2z) {
    let dx=f64_from_i64(p1x-p0x);let dy=f64_from_i64(p1y-p0y);let dz=f64_from_i64(p1z-p0z);
    let e1x=f64_from_i64(v1x-v0x);let e1y=f64_from_i64(v1y-v0y);let e1z=f64_from_i64(v1z-v0z);
    let e2x=f64_from_i64(v2x-v0x);let e2y=f64_from_i64(v2y-v0y);let e2z=f64_from_i64(v2z-v0z);
    let hx=f64_sub(f64_mul(dy,e2z),f64_mul(dz,e2y));
    let hy=f64_sub(f64_mul(dz,e2x),f64_mul(dx,e2z));
    let hz=f64_sub(f64_mul(dx,e2y),f64_mul(dy,e2x));
    let det=f64_add(f64_add(f64_mul(e1x,hx),f64_mul(e1y,hy)),f64_mul(e1z,hz));
    if f64_lt(det&0x7fffffffffffffff,f64_from_i64(1000)) {return 0;}
    let inv=f64_div(0x3ff0000000000000,det);
    let sx=f64_from_i64(p0x-v0x);let sy=f64_from_i64(p0y-v0y);let sz=f64_from_i64(p0z-v0z);
    let u=f64_mul(inv,f64_add(f64_add(f64_mul(sx,hx),f64_mul(sy,hy)),f64_mul(sz,hz)));
    let eps=f64_div(0x3ff0000000000000,f64_from_i64(10000));
    let one_minus=f64_sub(0x3ff0000000000000,eps);
    if !f64_lt(eps,u) || !f64_lt(u,one_minus) {return 0;}
    let qx=f64_sub(f64_mul(sy,e1z),f64_mul(sz,e1y));
    let qy=f64_sub(f64_mul(sz,e1x),f64_mul(sx,e1z));
    let qz=f64_sub(f64_mul(sx,e1y),f64_mul(sy,e1x));
    let v=f64_mul(inv,f64_add(f64_add(f64_mul(dx,qx),f64_mul(dy,qy)),f64_mul(dz,qz)));
    if !f64_lt(eps,v) || !f64_lt(f64_add(u,v),one_minus) {return 0;}
    let t=f64_mul(inv,f64_add(f64_add(f64_mul(e2x,qx),f64_mul(e2y,qy)),f64_mul(e2z,qz)));
    if !f64_lt(eps,t) || !f64_lt(t,one_minus) {return 0;}
    // Test only candidate hits. Both endpoints must lie clearly on
    // opposite sides, even when rotated mounting faces share a plane.
    let face=puppy_col_cross_size(e1x,e1y,e1z,e2x,e2y,e2z);
    if !puppy_col_clear_side(f64_mul(det,t),face,sx,sy,sz,e1x,e1y,e1z,e2x,e2y,e2z) {return 0;}
    let rest=f64_mul(det,f64_sub(0x3ff0000000000000,t));
    return puppy_col_clear_side(rest,face,f64_add(sx,dx),f64_add(sy,dy),f64_add(sz,dz),e1x,e1y,e1z,e2x,e2y,e2z);
}
fn puppy_col_tri_hit(mt,tx,ty,tz,ot) {
    let a0x=load64(mt)+tx;let a0y=load64(mt+8)+ty;let a0z=load64(mt+16)+tz;
    let a1x=load64(mt+24)+tx;let a1y=load64(mt+32)+ty;let a1z=load64(mt+40)+tz;
    let a2x=load64(mt+48)+tx;let a2y=load64(mt+56)+ty;let a2z=load64(mt+64)+tz;
    let b0x=load64(ot);let b0y=load64(ot+8);let b0z=load64(ot+16);
    let b1x=load64(ot+24);let b1y=load64(ot+32);let b1z=load64(ot+40);
    let b2x=load64(ot+48);let b2y=load64(ot+56);let b2z=load64(ot+64);
    if puppy_col_seg_tri(a0x,a0y,a0z,a1x,a1y,a1z,b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z) {return 1;}
    if puppy_col_seg_tri(a1x,a1y,a1z,a2x,a2y,a2z,b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z) {return 1;}
    if puppy_col_seg_tri(a2x,a2y,a2z,a0x,a0y,a0z,b0x,b0y,b0z,b1x,b1y,b1z,b2x,b2y,b2z) {return 1;}
    if puppy_col_seg_tri(b0x,b0y,b0z,b1x,b1y,b1z,a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z) {return 1;}
    if puppy_col_seg_tri(b1x,b1y,b1z,b2x,b2y,b2z,a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z) {return 1;}
    if puppy_col_seg_tri(b2x,b2y,b2z,b0x,b0y,b0z,a0x,a0y,a0z,a1x,a1y,a1z,a2x,a2y,a2z) {return 1;}
    return 0;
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
    let dx=f64_from_i64(1000003);let dy=f64_from_i64(317239);let dz=f64_from_i64(213719);
    let inv_dx=f64_div(0x3ff0000000000000,dx);
    let inv_dy=f64_div(0x3ff0000000000000,dy);
    let inv_dz=f64_div(0x3ff0000000000000,dz);
    if !puppy_col_pi_stack {puppy_col_pi_stack=alloc(512);}
    let stack=puppy_col_pi_stack;
    store64(stack,root);let sp=1;let hits=0;
    while sp>0 {
        sp=sp-1;
        let ni=load64(stack+sp*8);
        let nd=bvh+ni*64;
        let maxx=load64(nd+24)+tx;let maxy=load64(nd+32)+ty;let maxz=load64(nd+40)+tz;
        if maxx>=px && maxy>=py && maxz>=pz {
            let t0x=f64_mul(f64_from_i64(load64(nd)+tx-px),inv_dx);
            let t1x=f64_mul(f64_from_i64(maxx-px),inv_dx);
            let t0y=f64_mul(f64_from_i64(load64(nd+8)+ty-py),inv_dy);
            let t1y=f64_mul(f64_from_i64(maxy-py),inv_dy);
            let t0z=f64_mul(f64_from_i64(load64(nd+16)+tz-pz),inv_dz);
            let t1z=f64_mul(f64_from_i64(maxz-pz),inv_dz);
            let tmin=0;
            if f64_lt(tmin,t0x) {tmin=t0x;}
            if f64_lt(tmin,t0y) {tmin=t0y;}
            if f64_lt(tmin,t0z) {tmin=t0z;}
            let tmax=t1x;
            if f64_lt(t1y,tmax) {tmax=t1y;}
            if f64_lt(t1z,tmax) {tmax=t1z;}
            if !f64_lt(tmax,tmin) {
                let left=load64(nd+48);
                if left<0 {
                    let count=-left;let first=load64(nd+56);let i=0;
                    while i<count {
                        let tr=tris+(first+i)*144;
                        if load64(tr+96)+tx>=px && load64(tr+104)+ty>=py && load64(tr+112)+tz>=pz {
                            let v0x=load64(tr)+tx;let v0y=load64(tr+8)+ty;let v0z=load64(tr+16)+tz;
                            let v1x=load64(tr+24)+tx;let v1y=load64(tr+32)+ty;let v1z=load64(tr+40)+tz;
                            let v2x=load64(tr+48)+tx;let v2y=load64(tr+56)+ty;let v2z=load64(tr+64)+tz;
                            let e1x=f64_from_i64(v1x-v0x);let e1y=f64_from_i64(v1y-v0y);let e1z=f64_from_i64(v1z-v0z);
                            let e2x=f64_from_i64(v2x-v0x);let e2y=f64_from_i64(v2y-v0y);let e2z=f64_from_i64(v2z-v0z);
                            let hx=f64_sub(f64_mul(dy,e2z),f64_mul(dz,e2y));
                            let hy=f64_sub(f64_mul(dz,e2x),f64_mul(dx,e2z));
                            let hz=f64_sub(f64_mul(dx,e2y),f64_mul(dy,e2x));
                            let det=f64_add(f64_add(f64_mul(e1x,hx),f64_mul(e1y,hy)),f64_mul(e1z,hz));
                            if !f64_lt(det&0x7fffffffffffffff,f64_from_i64(1000)) {
                                let inv=f64_div(0x3ff0000000000000,det);
                                let sx=f64_from_i64(px-v0x);let sy=f64_from_i64(py-v0y);let sz=f64_from_i64(pz-v0z);
                                let u=f64_mul(inv,f64_add(f64_add(f64_mul(sx,hx),f64_mul(sy,hy)),f64_mul(sz,hz)));
                                if !f64_lt(u,0) && !f64_lt(0x3ff0000000000000,u) {
                                    let qx=f64_sub(f64_mul(sy,e1z),f64_mul(sz,e1y));
                                    let qy=f64_sub(f64_mul(sz,e1x),f64_mul(sx,e1z));
                                    let qz=f64_sub(f64_mul(sx,e1y),f64_mul(sy,e1x));
                                    let v=f64_mul(inv,f64_add(f64_add(f64_mul(dx,qx),f64_mul(dy,qy)),f64_mul(dz,qz)));
                                    if !f64_lt(v,0) && !f64_lt(0x3ff0000000000000,f64_add(u,v)) {
                                        let t=f64_mul(inv,f64_add(f64_add(f64_mul(e2x,qx),f64_mul(e2y,qy)),f64_mul(e2z,qz)));
                                        if f64_lt(0,t) {hits=hits+1;}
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

fn puppy_col_bvh_overlap_pair(ta,ba,ra,tb,bb,rb) {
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
                            if puppy_col_tri_hit(mt,0,0,0,ot) {return 1;}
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

// --- Exact BVH Triangle-Mesh Minimum Distance (in um, computed in f64 mm) ---
fn puppy_col_f64_mm(nm) {return f64_div(f64_from_i64(nm),f64_from_i64(1000000));}

fn puppy_col_pt_tri_dist2_f64(px,py,pz,ax,ay,az,bx,by,bz,cx,cy,cz) {
    let abx=f64_sub(bx,ax);let aby=f64_sub(by,ay);let abz=f64_sub(bz,az);
    let acx=f64_sub(cx,ax);let acy=f64_sub(cy,ay);let acz=f64_sub(cz,az);
    let apx=f64_sub(px,ax);let apy=f64_sub(py,ay);let apz=f64_sub(pz,az);
    let d1=f64_add(f64_mul(abx,apx),f64_add(f64_mul(aby,apy),f64_mul(abz,apz)));
    let d2=f64_add(f64_mul(acx,apx),f64_add(f64_mul(acy,apy),f64_mul(acz,apz)));
    let fzero=f64_from_i64(0);let fone=f64_from_i64(1);
    let vx=ax;let vy=ay;let vz=az;
    let done=0;
    if !f64_lt(fzero,d1) && !f64_lt(fzero,d2) {done=1;}
    if !done {
        let bpx=f64_sub(px,bx);let bpy=f64_sub(py,by);let bpz=f64_sub(pz,bz);
        let d3=f64_add(f64_mul(abx,bpx),f64_add(f64_mul(aby,bpy),f64_mul(abz,bpz)));
        let d4=f64_add(f64_mul(acx,bpx),f64_add(f64_mul(acy,bpy),f64_mul(acz,bpz)));
        if !f64_lt(d3,fzero) && !f64_lt(d3,d4) {vx=bx;vy=by;vz=bz;done=1;}
        if !done {
            let vc=f64_sub(f64_mul(d1,d4),f64_mul(d3,d2));
            if !f64_lt(fzero,vc) && !f64_lt(d1,fzero) && !f64_lt(fzero,d3) {
                let v=f64_div(d1,f64_sub(d1,d3));
                vx=f64_add(ax,f64_mul(v,abx));vy=f64_add(ay,f64_mul(v,aby));vz=f64_add(az,f64_mul(v,abz));
                done=1;
            }
            if !done {
                let cpx=f64_sub(px,cx);let cpy=f64_sub(py,cy);let cpz=f64_sub(pz,cz);
                let d5=f64_add(f64_mul(abx,cpx),f64_add(f64_mul(aby,cpy),f64_mul(abz,cpz)));
                let d6=f64_add(f64_mul(acx,cpx),f64_add(f64_mul(acy,cpy),f64_mul(acz,cpz)));
                if !f64_lt(d6,fzero) && !f64_lt(d6,d5) {vx=cx;vy=cy;vz=cz;done=1;}
                if !done {
                    let vb=f64_sub(f64_mul(d5,d2),f64_mul(d1,d6));
                    if !f64_lt(fzero,vb) && !f64_lt(d2,fzero) && !f64_lt(fzero,d6) {
                        let w=f64_div(d2,f64_sub(d2,d6));
                        vx=f64_add(ax,f64_mul(w,acx));vy=f64_add(ay,f64_mul(w,acy));vz=f64_add(az,f64_mul(w,acz));
                        done=1;
                    }
                    if !done {
                        let va=f64_sub(f64_mul(d3,d6),f64_mul(d5,d4));
                        if !f64_lt(fzero,va) && !f64_lt(f64_sub(d4,d3),fzero) && !f64_lt(f64_sub(d5,d6),fzero) {
                            let w=f64_div(f64_sub(d4,d3),f64_add(f64_sub(d4,d3),f64_sub(d5,d6)));
                            vx=f64_add(bx,f64_mul(w,f64_sub(cx,bx)));
                            vy=f64_add(by,f64_mul(w,f64_sub(cy,by)));
                            vz=f64_add(bz,f64_mul(w,f64_sub(cz,bz)));
                            done=1;
                        }
                        if !done {
                            let denom=f64_div(fone,f64_add(va,f64_add(vb,vc)));
                            let v=f64_mul(vb,denom);let w=f64_mul(vc,denom);
                            vx=f64_add(ax,f64_add(f64_mul(abx,v),f64_mul(acx,w)));
                            vy=f64_add(ay,f64_add(f64_mul(aby,v),f64_mul(acy,w)));
                            vz=f64_add(az,f64_add(f64_mul(abz,v),f64_mul(acz,w)));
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
    let fzero=f64_from_i64(0);let fone=f64_from_i64(1);
    let eps=f64_div(fone,f64_from_i64(1000000000));
    let s=fzero;let t=fzero;
    if !f64_lt(eps,a) && !f64_lt(eps,e) {
        return f64_add(f64_mul(rx,rx),f64_add(f64_mul(ry,ry),f64_mul(rz,rz)));
    }
    if !f64_lt(eps,a) {
        t=f64_div(f,e);if f64_lt(t,fzero) {t=fzero;}if f64_lt(fone,t) {t=fone;}
    }else {
        let c=f64_add(f64_mul(d1x,rx),f64_add(f64_mul(d1y,ry),f64_mul(d1z,rz)));
        if !f64_lt(eps,e) {
            s=f64_div(f64_sub(fzero,c),a);if f64_lt(s,fzero) {s=fzero;}if f64_lt(fone,s) {s=fone;}
        }else {
            let b=f64_add(f64_mul(d1x,d2x),f64_add(f64_mul(d1y,d2y),f64_mul(d1z,d2z)));
            let denom=f64_sub(f64_mul(a,e),f64_mul(b,b));
            if f64_lt(eps,denom) {
                s=f64_div(f64_sub(f64_mul(b,f),f64_mul(c,e)),denom);
                if f64_lt(s,fzero) {s=fzero;}if f64_lt(fone,s) {s=fone;}
            }
            t=f64_div(f64_add(f64_mul(b,s),f),e);
            if f64_lt(t,fzero) {
                t=fzero;s=f64_div(f64_sub(fzero,c),a);if f64_lt(s,fzero) {s=fzero;}if f64_lt(fone,s) {s=fone;}
            }else if f64_lt(fone,t) {
                t=fone;s=f64_div(f64_sub(b,c),a);if f64_lt(s,fzero) {s=fzero;}if f64_lt(fone,s) {s=fone;}
            }
        }
    }
    let cx=f64_sub(f64_add(p1x,f64_mul(d1x,s)),f64_add(p2x,f64_mul(d2x,t)));
    let cy=f64_sub(f64_add(p1y,f64_mul(d1y,s)),f64_add(p2y,f64_mul(d2y,t)));
    let cz=f64_sub(f64_add(p1z,f64_mul(d1z,s)),f64_add(p2z,f64_mul(d2z,t)));
    return f64_add(f64_mul(cx,cx),f64_add(f64_mul(cy,cy),f64_mul(cz,cz)));
}

fn puppy_col_tri_tri_dist2_f64(ta,tb) {
    let ax0=puppy_col_f64_mm(load64(ta));let ay0=puppy_col_f64_mm(load64(ta+8));let az0=puppy_col_f64_mm(load64(ta+16));
    let ax1=puppy_col_f64_mm(load64(ta+24));let ay1=puppy_col_f64_mm(load64(ta+32));let az1=puppy_col_f64_mm(load64(ta+40));
    let ax2=puppy_col_f64_mm(load64(ta+48));let ay2=puppy_col_f64_mm(load64(ta+56));let az2=puppy_col_f64_mm(load64(ta+64));
    let bx0=puppy_col_f64_mm(load64(tb));let by0=puppy_col_f64_mm(load64(tb+8));let bz0=puppy_col_f64_mm(load64(tb+16));
    let bx1=puppy_col_f64_mm(load64(tb+24));let by1=puppy_col_f64_mm(load64(tb+32));let bz1=puppy_col_f64_mm(load64(tb+40));
    let bx2=puppy_col_f64_mm(load64(tb+48));let by2=puppy_col_f64_mm(load64(tb+56));let bz2=puppy_col_f64_mm(load64(tb+64));

    let best=puppy_col_pt_tri_dist2_f64(ax0,ay0,az0,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2);
    let d=puppy_col_pt_tri_dist2_f64(ax1,ay1,az1,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2);if f64_lt(d,best) {best=d;}
    d=puppy_col_pt_tri_dist2_f64(ax2,ay2,az2,bx0,by0,bz0,bx1,by1,bz1,bx2,by2,bz2);if f64_lt(d,best) {best=d;}
    d=puppy_col_pt_tri_dist2_f64(bx0,by0,bz0,ax0,ay0,az0,ax1,ay1,az1,ax2,ay2,az2);if f64_lt(d,best) {best=d;}
    d=puppy_col_pt_tri_dist2_f64(bx1,by1,bz1,ax0,ay0,az0,ax1,ay1,az1,ax2,ay2,az2);if f64_lt(d,best) {best=d;}
    d=puppy_col_pt_tri_dist2_f64(bx2,by2,bz2,ax0,ay0,az0,ax1,ay1,az1,ax2,ay2,az2);if f64_lt(d,best) {best=d;}

    // 9 edge-edge pairs
    d=puppy_col_seg_seg_dist2_f64(ax0,ay0,az0,ax1,ay1,az1,bx0,by0,bz0,bx1,by1,bz1);if f64_lt(d,best) {best=d;}
    d=puppy_col_seg_seg_dist2_f64(ax0,ay0,az0,ax1,ay1,az1,bx1,by1,bz1,bx2,by2,bz2);if f64_lt(d,best) {best=d;}
    d=puppy_col_seg_seg_dist2_f64(ax0,ay0,az0,ax1,ay1,az1,bx2,by2,bz2,bx0,by0,bz0);if f64_lt(d,best) {best=d;}
    d=puppy_col_seg_seg_dist2_f64(ax1,ay1,az1,ax2,ay2,az2,bx0,by0,bz0,bx1,by1,bz1);if f64_lt(d,best) {best=d;}
    d=puppy_col_seg_seg_dist2_f64(ax1,ay1,az1,ax2,ay2,az2,bx1,by1,bz1,bx2,by2,bz2);if f64_lt(d,best) {best=d;}
    d=puppy_col_seg_seg_dist2_f64(ax1,ay1,az1,ax2,ay2,az2,bx2,by2,bz2,bx0,by0,bz0);if f64_lt(d,best) {best=d;}
    d=puppy_col_seg_seg_dist2_f64(ax2,ay2,az2,ax0,ay0,az0,bx0,by0,bz0,bx1,by1,bz1);if f64_lt(d,best) {best=d;}
    d=puppy_col_seg_seg_dist2_f64(ax2,ay2,az2,ax0,ay0,az0,bx1,by1,bz1,bx2,by2,bz2);if f64_lt(d,best) {best=d;}
    d=puppy_col_seg_seg_dist2_f64(ax2,ay2,az2,ax0,ay0,az0,bx2,by2,bz2,bx0,by0,bz0);if f64_lt(d,best) {best=d;}
    return best;
}

fn puppy_col_box_box_dist2_f64(na,nb) {
    let fzero=f64_from_i64(0);
    let dx=0;
    if load64(na+24)<load64(nb) {dx=load64(nb)-load64(na+24);}
    else if load64(nb+24)<load64(na) {dx=load64(na)-load64(nb+24);}
    let dy=0;
    if load64(na+32)<load64(nb+8) {dy=load64(nb+8)-load64(na+32);}
    else if load64(nb+32)<load64(na+8) {dy=load64(na+8)-load64(nb+32);}
    let dz=0;
    if load64(na+40)<load64(nb+16) {dz=load64(nb+16)-load64(na+40);}
    else if load64(nb+40)<load64(na+16) {dz=load64(na+16)-load64(nb+40);}
    let fx=puppy_col_f64_mm(dx);let fy=puppy_col_f64_mm(dy);let fz=puppy_col_f64_mm(dz);
    return f64_add(f64_mul(fx,fx),f64_add(f64_mul(fy,fy),f64_mul(fz,fz)));
}

// For disjoint solids the closest points are on their surfaces. A proof of
// separation must visit every potentially close leaf, including deep leaves
// of large meshes. BVH depth is bounded at 18 per tree, so the stack needs
// at most 37 pairs. Return a threshold predicate or the capped distance.
fn puppy_col_surface_distance_nm(ta,ba,ra,tb,bb,rb,limit_nm,within) {
    let mark=m_mark();
    let stack=m_take(64*16);
    store64(stack,ra);store64(stack+8,rb);let sp=1;
    let limit=puppy_col_f64_mm(limit_nm);let best_d2=f64_mul(limit,limit);
    while sp>0 {
        sp=sp-1;
        let ia=load64(stack+sp*16);let ib=load64(stack+sp*16+8);
        let na=ba+ia*64;let nb=bb+ib*64;
        if !f64_lt(best_d2,puppy_col_box_box_dist2_f64(na,nb)) {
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
                        if !f64_lt(best_d2,puppy_col_box_box_dist2_f64(mt+72,ot+72)) {
                            let d2=puppy_col_tri_tri_dist2_f64(mt,ot);
                            if within && !f64_lt(best_d2,d2) {m_reset(mark);return 1;}
                            if f64_lt(d2,best_d2) {best_d2=d2;}
                        }
                        b=b+1;
                    }
                    a=a+1;
                }
            }else {
                let descend_a=0;
                if lb<0 {descend_a=1;}
                else if la>=0 {
                    let sza=(load64(na+24)-load64(na))+(load64(na+32)-load64(na+8))+(load64(na+40)-load64(na+16));
                    let szb=(load64(nb+24)-load64(nb))+(load64(nb+32)-load64(nb+8))+(load64(nb+40)-load64(nb+16));
                    if sza>=szb {descend_a=1;}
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
    m_reset(mark);
    if within {return 0;}
    return f64_to_i64_round(f64_mul(f64_sqrt(best_d2),f64_from_i64(1000000)));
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
    if puppy_col_mesh_pair_overlap(ta,ba,ra,ax0,ay0,az0,ax1,ay1,az1,tb,bb,rb,bx0,by0,bz0,bx1,by1,bz1,0) {
        return 1;
    }
    return puppy_col_surface_distance_nm(ta,ba,ra,tb,bb,rb,max_nm,1);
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
