// Browser WebAssembly entrypoints for non-blocking host-driven execution.

fn puppy_web_stage_free_protos(st) {
    if !st {return 1;}
    let protos=load64(st+48);
    let n_proto=load64(st+40);
    if protos {
        syscall(11,protos,n_proto*40,0,0,0,0);
        store64(st+48,0);
    }
    let scratch=load64(st+136);
    if scratch>0 {syscall(11,scratch,load64(st+144),0,0,0,0);store64(st+136,0);}
    let ip=load64(st+56);let n_inst=load64(st+32);
    if ip>0 {syscall(11,ip,n_inst*8,0,0,0,0);store64(st+56,0);}
    return 1;
}

fn puppy_web_stage_free() {
    if puppy_web_stage {
        let st=puppy_web_stage;
        let mstate=load64(st+8);
        if mstate {m_free_state(mstate);}
        puppy_web_stage_free_protos(st);
        let n_inst=load64(st+32);
        let total_verts=load64(st+80);
        let total_tris=load64(st+88);
        let gbuf=load64(st+96);let gbytes=load64(st+104);
        if gbuf>0 {syscall(11,gbuf,gbytes,0,0,0,0);}
        let hv=load64(st+112);if hv>0 {syscall(11,hv,total_verts*24,0,0,0,0);}
        let ht=load64(st+120);if ht>0 {syscall(11,ht,total_tris*72,0,0,0,0);}
        let hb=load64(st+128);if hb>0 {syscall(11,hb,n_inst*64,0,0,0,0);}
        let cf=load64(st+152);if cf>0 {syscall(11,cf,n_inst*16,0,0,0,0);}
        gui__zero(st,256);
    }
    return 1;
}

fn puppy_web_stage_ensure() {
    if !puppy_web_stage {
        let b=alloc(256);
        if b<=0 {return 0;}
        gui__zero(b,256);
        puppy_web_stage=b;
    }
    return puppy_web_stage;
}

fn puppy_web_open_progress() {
    if !puppy_web_stage || !load64(puppy_web_stage+16) {return 0;}
    let st=puppy_web_stage;
    let ph=load64(st+24);
    if ph<2 {
        let ni=load64(st+32);
        if ni<=0 {return 0;}
        return (load64(st+72)*95)/ni;
    }
    if ph==2 {return 96;}
    return 99;
}

fn puppy_web_buf_byte(buf,ch) {
    let b=m_take(1);store8(b,ch);m_append(buf,b,1);return 1;
}

fn puppy_web_buf_json_str(buf,s) {
    puppy_web_buf_byte(buf,34);
    if s {
        let i=0;let c=load8(s);
        while c {
            if c==34 {m_append(buf,"\\\"",2);}
            else if c==92 {m_append(buf,"\\\\",2);}
            else if c==10 {m_append(buf,"\\n",2);}
            else if c==13 {m_append(buf,"\\r",2);}
            else if c==9 {m_append(buf,"\\t",2);}
            else if c<32 {
                let hex="0123456789abcdef";
                m_append(buf,"\\u00",4);
                puppy_web_buf_byte(buf,load8(hex+((c>>4)&15)));
                puppy_web_buf_byte(buf,load8(hex+(c&15)));
            }else {
                m_append(buf,s+i,1);
            }
            i=i+1;c=load8(s+i);
        }
    }
    puppy_web_buf_byte(buf,34);
    return 1;
}

fn puppy_web_buf_nm(buf,nm) {
    if nm<0 {
        puppy_web_buf_byte(buf,45);
        nm=-nm;
    }
    let whole=nm/1000000;
    let frac=nm%1000000;
    let ws=m_int(whole);
    m_append(buf,ws,m_len(ws));
    if frac>0 {
        puppy_web_buf_byte(buf,46);
        let fb=m_take(8);
        let d=5;
        while d>=0 {store8(fb+d,48+(frac%10));frac=frac/10;d=d-1;}
        let n=6;
        while n>1 && load8(fb+n-1)==48 {n=n-1;}
        m_append(buf,fb,n);
    }
    return 1;
}

fn puppy_web_faceted_prepare(project) {
    if !project || cad_project_is_studio(project) || puppy_isolated || puppy_mrc_overlay_on || puppy_sov_color_on {return 0;}
    let item=cad_project_item(project);
    if !item || !m_eq(j_string(item,"type"),"assembly") {return 0;}
    let rows=puppy_asm_poses_ro(project);
    if !rows || cg_error {cg_error=0;return 0;}
    let n_inst=cg_count(rows);
    if n_inst<=0 {return 0;}

    let items=j_get(project,"items");
    let icount=cg_j_count(items);
    if icount<=0 {return 0;}
    let hsz=16;
    while hsz<icount*2 {hsz=hsz*2;}
    let hmask=hsz-1;
    let htab=m_take(hsz*16);
    gui__zero(htab,hsz*16);
    let it=pc_first(items);
    while it {
        let iid=j_string(it,"id");
        if iid && m_len(iid) {
            let slot=puppy_cables_str_hash(iid)&hmask;
            while load64(htab+slot*16) {slot=(slot+1)&hmask;}
            store64(htab+slot*16,it);
            store64(htab+slot*16+8,0);
        }
        it=load64(it+24);
    }

    let p_tmp=m_take(icount*32);
    let ip_tmp=m_take(n_inst*8);
    let n_proto=0;
    let total_verts=0;
    let total_tris=0;
    let i=0;
    while i<n_inst {
        let row=cg_at(rows,i);
        let inst=load64(row+8);
        let scale=load64(row+40);
        if !load64(scale) || !load64(scale+8) || !load64(scale+16) {return 0;}
        let pid=j_string(inst,"partId");
        if !pid || !m_len(pid) {return 0;}
        let slot=puppy_cables_str_hash(pid)&hmask;
        let found_it=0;let probing=1;
        while probing {
            let cand=load64(htab+slot*16);
            if !cand {probing=0;}
            else if m_eq(j_string(cand,"id"),pid) {found_it=cand;probing=0;}
            else {slot=(slot+1)&hmask;}
        }
        if !found_it || !m_eq(j_string(found_it,"type"),"part") {return 0;}
        let p_plus1=load64(htab+slot*16+8);
        let pidx=p_plus1-1;
        if p_plus1==0 {
            let nodes=j_get(j_get(j_get(found_it,"data"),"cad"),"nodes");
            let nd=pc_first(nodes);
            let fnode=0;let non_ref=0;
            while nd {
                if !m_eq(j_string(nd,"type"),"referencePlane") {
                    non_ref=non_ref+1;
                    fnode=nd;
                }
                nd=load64(nd+24);
            }
            if non_ref!=1 || !fnode || !m_eq(j_string(fnode,"type"),"faceted") {return 0;}
            let vc=puppy_ir_array_count(j_get(fnode,"vertices"));
            let t3=puppy_ir_array_count(j_get(fnode,"triangles"));
            if vc<4 || t3<12 || (t3%3)!=0 {return 0;}
            pidx=n_proto;
            let pr=p_tmp+pidx*32;
            store64(pr,found_it);
            store64(pr+8,fnode);
            store64(pr+16,vc);
            store64(pr+24,t3/3);
            store64(htab+slot*16+8,pidx+1);
            n_proto=n_proto+1;
        }
        store64(ip_tmp+i*8,pidx);
        let pr=p_tmp+pidx*32;
        total_verts=total_verts+load64(pr+16);
        total_tris=total_tris+load64(pr+24);
        i=i+1;
    }
    if n_proto<=0 || total_verts<=0 || total_tris<=0 || total_verts>524288 || total_tris>1048576 {return 0;}

    let st=puppy_web_stage_ensure();
    if !st {return 0;}
    puppy_web_stage_free();
    let protos=alloc(n_proto*40);
    let next_inst=alloc(n_inst*8);
    let gpu_bytes=total_tris*84;
    let gpu_buf=alloc(gpu_bytes);
    let hverts=alloc(total_verts*24);
    let htris=alloc(total_tris*72);
    let hpboxes=alloc(n_inst*64);
    let cat_first=alloc(n_inst*16);
    if protos<=0 || next_inst<=0 || gpu_buf<=0 || hverts<=0 || htris<=0 || hpboxes<=0 || cat_first<=0 {
        if protos>0 {syscall(11,protos,n_proto*40,0,0,0,0);}
        if next_inst>0 {syscall(11,next_inst,n_inst*8,0,0,0,0);}
        if gpu_buf>0 {syscall(11,gpu_buf,gpu_bytes,0,0,0,0);}
        if hverts>0 {syscall(11,hverts,total_verts*24,0,0,0,0);}
        if htris>0 {syscall(11,htris,total_tris*72,0,0,0,0);}
        if hpboxes>0 {syscall(11,hpboxes,n_inst*64,0,0,0,0);}
        if cat_first>0 {syscall(11,cat_first,n_inst*16,0,0,0,0);}
        return 0;
    }
    // Reserve final vertex and triangle ranges in catalog order. Each prototype
    // has a linked list of its instances, which can now be emitted together.
    // The catalog slots hold the two bases until emit_inst writes first/count.
    let p=0;let scratch_bytes=0;
    while p<n_proto {
        let src=p_tmp+p*32;
        let dst=protos+p*40;
        m_copy(dst,src,32);
        store64(dst+32,-1);
        let bytes=load64(src+16)*24+load64(src+24)*108;
        if bytes>scratch_bytes {scratch_bytes=bytes;}
        p=p+1;
    }
    let vbase=0;let tbase=0;
    i=0;
    while i<n_inst {
        let pr=protos+load64(ip_tmp+i*8)*40;
        store64(next_inst+i*8,load64(pr+32));
        store64(pr+32,i);
        store64(cat_first+i*16,vbase);store64(cat_first+i*16+8,tbase);
        vbase=vbase+load64(pr+16);tbase=tbase+load64(pr+24);
        i=i+1;
    }
    store64(st+16,1);
    store64(st+24,0);
    store64(st+32,n_inst);
    store64(st+40,n_proto);
    store64(st+48,protos);
    store64(st+56,next_inst);
    store64(st+64,0);
    store64(st+72,0);
    store64(st+80,total_verts);
    store64(st+88,total_tris);
    store64(st+96,gpu_buf);
    store64(st+104,gpu_bytes);
    store64(st+112,hverts);
    store64(st+120,htris);
    store64(st+128,hpboxes);
    store64(st+136,alloc(scratch_bytes));
    store64(st+144,scratch_bytes);
    store64(st+152,cat_first);
    store64(st+160,0);
    if load64(st+136)<=0 {puppy_web_stage_free();return 0;}
    return 1;
}

fn puppy_web_faceted_build_proto(st,prec) {
    let fnode=load64(prec+8);
    let vc=load64(prec+16);
    let tc=load64(prec+24);
    let verts_nm=load64(st+136);
    let fnorms=verts_nm+vc*24;
    let cnorms=fnorms+tc*24;
    let tris_i32=cnorms+tc*72;

    let vrow=pc_first(puppy_ir_array_rows(j_get(fnode,"vertices")));
    let vi=0;
    while vrow && vi<vc {
        let comp=pc_first(vrow);
        let k=0;
        while comp && k<3 {
            let val=cg_number(comp);
            if cg_error {cg_error=0;return 0;}
            store64(verts_nm+vi*24+k*8,val);
            comp=load64(comp+24);k=k+1;
        }
        if k!=3 {return 0;}
        vrow=load64(vrow+24);vi=vi+1;
    }
    if vi!=vc {return 0;}

    let trow=pc_first(puppy_ir_array_rows(j_get(fnode,"triangles")));
    let ti=0;
    while trow && ti<tc {
        let t1=load64(trow+24);if !t1 {return 0;}
        let t2=load64(t1+24);if !t2 {return 0;}
        let a=j_value(trow);let b=j_value(t1);let c=j_value(t2);
        if a<0 || a>=vc || b<0 || b>=vc || c<0 || c>=vc {return 0;}
        bytes_store32(tris_i32+ti*12,a);
        bytes_store32(tris_i32+ti*12+4,b);
        bytes_store32(tris_i32+ti*12+8,c);
        trow=load64(t2+24);ti=ti+1;
    }
    if ti!=tc {return 0;}

    let vhead=m_take(vc*8);
    let i=0;while i<vc {store64(vhead+i*8,-1);i=i+1;}
    let inc_tri=m_take(tc*24);
    let inc_next=m_take(tc*24);
    let inc_n=0;

    let t=0;
    while t<tc {
        let a=bytes_load32(tris_i32+t*12);
        let b=bytes_load32(tris_i32+t*12+4);
        let c=bytes_load32(tris_i32+t*12+8);
        let pa=verts_nm+a*24;let pb=verts_nm+b*24;let pc=verts_nm+c*24;
        let e1x=load64(pb)-load64(pa);let e1y=load64(pb+8)-load64(pa+8);let e1z=load64(pb+16)-load64(pa+16);
        let e2x=load64(pc)-load64(pa);let e2y=load64(pc+8)-load64(pa+8);let e2z=load64(pc+16)-load64(pa+16);
        let mabs=cg_abs(e1x);
        if cg_abs(e1y)>mabs {mabs=cg_abs(e1y);}if cg_abs(e1z)>mabs {mabs=cg_abs(e1z);}
        if cg_abs(e2x)>mabs {mabs=cg_abs(e2x);}if cg_abs(e2y)>mabs {mabs=cg_abs(e2y);}if cg_abs(e2z)>mabs {mabs=cg_abs(e2z);}
        while mabs>16384 {
            e1x=e1x/2;e1y=e1y/2;e1z=e1z/2;
            e2x=e2x/2;e2y=e2y/2;e2z=e2z/2;
            mabs=mabs/2;
        }
        let cx=e1y*e2z-e1z*e2y;
        let cy=e1z*e2x-e1x*e2z;
        let cz=e1x*e2y-e1y*e2x;
        let ln=puppy_motion_isqrt(cx*cx+cy*cy+cz*cz);
        let fdst=fnorms+t*24;
        if ln>0 {
            store64(fdst,(cx*1000000)/ln);
            store64(fdst+8,(cy*1000000)/ln);
            store64(fdst+16,(cz*1000000)/ln);
        }else {
            store64(fdst,0);store64(fdst+8,0);store64(fdst+16,1000000);
        }
        store64(inc_tri+inc_n*8,t);store64(inc_next+inc_n*8,load64(vhead+a*8));store64(vhead+a*8,inc_n);inc_n=inc_n+1;
        store64(inc_tri+inc_n*8,t);store64(inc_next+inc_n*8,load64(vhead+b*8));store64(vhead+b*8,inc_n);inc_n=inc_n+1;
        store64(inc_tri+inc_n*8,t);store64(inc_next+inc_n*8,load64(vhead+c*8));store64(vhead+c*8,inc_n);inc_n=inc_n+1;
        t=t+1;
    }

    t=0;
    while t<tc {
        let fn_p=fnorms+t*24;
        let fx=load64(fn_p);let fy=load64(fn_p+8);let fz=load64(fn_p+16);
        let k=0;
        while k<3 {
            let v=bytes_load32(tris_i32+t*12+k*4);
            let sx=fx;let sy=fy;let sz=fz;
            let cur=load64(vhead+v*8);
            while cur>=0 {
                let u=load64(inc_tri+cur*8);
                if u!=t {
                    let up=fnorms+u*24;
                    let ux=load64(up);let uy=load64(up+8);let uz=load64(up+16);
                    let dot=(fx*ux+fy*uy+fz*uz)/1000000;
                    if dot>=906308 {
                        sx=sx+ux;sy=sy+uy;sz=sz+uz;
                    }
                }
                cur=load64(inc_next+cur*8);
            }
            while cg_abs(sx)>1000000000 || cg_abs(sy)>1000000000 || cg_abs(sz)>1000000000 {
                sx=sx/2;sy=sy/2;sz=sz/2;
            }
            let sl=puppy_motion_isqrt(sx*sx+sy*sy+sz*sz);
            let cdst=cnorms+(t*3+k)*24;
            if sl>0 {
                store64(cdst,(sx*1000000)/sl);
                store64(cdst+8,(sy*1000000)/sl);
                store64(cdst+16,(sz*1000000)/sl);
            }else {
                store64(cdst,fx);store64(cdst+8,fy);store64(cdst+16,fz);
            }
            k=k+1;
        }
        t=t+1;
    }
    return 1;
}

fn puppy_web_faceted_emit_inst(st,rows,prec,i) {
    let row=cg_at(rows,i);
    let inst=load64(row+8);
    let pose=load64(row+24);
    let scale=load64(row+40);
    let vc=load64(prec+16);
    let tc=load64(prec+24);
    let verts_nm=load64(st+136);
    let fnorms=verts_nm+vc*24;
    let cnorms=fnorms+tc*24;
    let tris_i32=cnorms+tc*72;
    let v_base=load64(load64(st+152)+i*16);
    let t_base=load64(load64(st+152)+i*16+8);
    let hverts=load64(st+112);
    let htris=load64(st+120);
    let hpboxes=load64(st+128);
    let gpu_buf=load64(st+96);
    let cat_first=load64(st+152);

    let r00=load64(pose);let r01=load64(pose+8);let r02=load64(pose+16);
    let r10=load64(pose+24);let r11=load64(pose+32);let r12=load64(pose+40);
    let r20=load64(pose+48);let r21=load64(pose+56);let r22=load64(pose+64);
    let tx=load64(pose+72);let ty=load64(pose+80);let tz=load64(pose+88);
    let sx=load64(scale);let sy=load64(scale+8);let sz=load64(scale+16);
    let mirror=(((sx<0)^(sy<0)^(sz<0))!=0);
    let non_unit=(sx!=1000000 || sy!=1000000 || sz!=1000000);
    let m00=(r00*sx)/1000000;let m01=(r01*sy)/1000000;let m02=(r02*sz)/1000000;
    let m10=(r10*sx)/1000000;let m11=(r11*sy)/1000000;let m12=(r12*sz)/1000000;
    let m20=(r20*sx)/1000000;let m21=(r21*sy)/1000000;let m22=(r22*sz)/1000000;
    let n00=r00;let n01=r01;let n02=r02;
    let n10=r10;let n11=r11;let n12=r12;
    let n20=r20;let n21=r21;let n22=r22;
    if non_unit {
        n00=(r00*1000000)/sx;n01=(r01*1000000)/sy;n02=(r02*1000000)/sz;
        n10=(r10*1000000)/sx;n11=(r11*1000000)/sy;n12=(r12*1000000)/sz;
        n20=(r20*1000000)/sx;n21=(r21*1000000)/sy;n22=(r22*1000000)/sz;
    }

    let hex=j_string(inst,"color");
    if !cg_color(hex) {hex=j_string(load64(prec),"color");}
    let rgb=puppy_parse_rgb(hex,0x66ad94);
    let mat=j_string(inst,"material");
    if !m_len(mat) {mat=j_string(load64(prec),"material");}
    let mat_id=puppy_mat_id_from_name(mat);
    let cr=(rgb>>16)&255;let cg_c=(rgb>>8)&255;let cb=rgb&255;
    let ca=255-puppy_limit(mat_id,0,15);
    let tag=(i<<32)|(rgb&0xffffffff);

    let v_f32=m_take(vc*12);
    let pminx=0;let pminy=0;let pminz=0;let pmaxx=0;let pmaxy=0;let pmaxz=0;
    let v=0;
    while v<vc {
        let vp=verts_nm+v*24;
        let vx=load64(vp);let vy=load64(vp+8);let vz=load64(vp+16);
        let wx=0;let wy=0;let wz=0;
        if cg_abs(vx)>1000000000000 || cg_abs(vy)>1000000000000 || cg_abs(vz)>1000000000000 {
            let xk=vx/1000;let yk=vy/1000;let zk=vz/1000;
            wx=(m00*xk+m01*yk+m02*zk)/1000+tx;
            wy=(m10*xk+m11*yk+m12*zk)/1000+ty;
            wz=(m20*xk+m21*yk+m22*zk)/1000+tz;
        }else {
            wx=(m00*vx+m01*vy+m02*vz)/1000000+tx;
            wy=(m10*vx+m11*vy+m12*vz)/1000000+ty;
            wz=(m20*vx+m21*vy+m22*vz)/1000000+tz;
        }
        let hvp=hverts+(v_base+v)*24;
        store64(hvp,wx);store64(hvp+8,wy);store64(hvp+16,wz);
        let fp=v_f32+v*12;
        gui__put32(fp,render_f32(wx,1000000000));
        gui__put32(fp+4,render_f32(wy,1000000000));
        gui__put32(fp+8,render_f32(wz,1000000000));
        if v==0 {
            pminx=wx;pminy=wy;pminz=wz;pmaxx=wx;pmaxy=wy;pmaxz=wz;
        }else {
            if wx<pminx {pminx=wx;}if wx>pmaxx {pmaxx=wx;}
            if wy<pminy {pminy=wy;}if wy>pmaxy {pmaxy=wy;}
            if wz<pminz {pminz=wz;}if wz>pmaxz {pmaxz=wz;}
        }
        v=v+1;
    }

    let pb=hpboxes+i*64;
    store64(pb,pminx);store64(pb+8,pminy);store64(pb+16,pminz);
    store64(pb+24,pmaxx);store64(pb+32,pmaxy);store64(pb+40,pmaxz);
    store64(pb+48,t_base);store64(pb+56,t_base+tc);
    if !load64(st+160) {
        store64(st+168,pminx);store64(st+176,pminy);store64(st+184,pminz);
        store64(st+192,pmaxx);store64(st+200,pmaxy);store64(st+208,pmaxz);
        store64(st+160,1);
    }else {
        if pminx<load64(st+168) {store64(st+168,pminx);}
        if pminy<load64(st+176) {store64(st+176,pminy);}
        if pminz<load64(st+184) {store64(st+184,pminz);}
        if pmaxx>load64(st+192) {store64(st+192,pmaxx);}
        if pmaxy>load64(st+200) {store64(st+200,pmaxy);}
        if pmaxz>load64(st+208) {store64(st+208,pmaxz);}
    }
    store64(cat_first+i*16,t_base*3);
    store64(cat_first+i*16+8,tc*3);

    let gp=gpu_buf+t_base*84;
    let c1=1;let c2=2;
    if mirror {c1=2;c2=1;}
    let t=0;
    while t<tc {
        let a=bytes_load32(tris_i32+t*12);
        let b=bytes_load32(tris_i32+t*12+4);
        let c=bytes_load32(tris_i32+t*12+8);
        if mirror {let tmp=b;b=c;c=tmp;}
        let fnp=fnorms+t*24;
        let f0=load64(fnp);let f1=load64(fnp+8);let f2=load64(fnp+16);
        let fnx=(n00*f0+n01*f1+n02*f2)/1000000;
        let fny=(n10*f0+n11*f1+n12*f2)/1000000;
        let fnz=(n20*f0+n21*f1+n22*f2)/1000000;
        if non_unit {
            while cg_abs(fnx)>1000000000 || cg_abs(fny)>1000000000 || cg_abs(fnz)>1000000000 {fnx=fnx/2;fny=fny/2;fnz=fnz/2;}
            let fl=puppy_motion_isqrt(fnx*fnx+fny*fny+fnz*fnz);
            if fl>0 {fnx=(fnx*1000000)/fl;fny=(fny*1000000)/fl;fnz=(fnz*1000000)/fl;}
        }
        let htr=htris+(t_base+t)*72;
        store64(htr,v_base+a);store64(htr+8,v_base+b);store64(htr+16,v_base+c);
        store64(htr+24,fnx*1000);store64(htr+32,fny*1000);store64(htr+40,fnz*1000);
        store64(htr+48,tag);store64(htr+56,t_base+t);store64(htr+64,t_base+t);

        let ci=0;
        while ci<3 {
            let v_idx=a;let cn_slot=t*3;
            if ci==1 {v_idx=b;cn_slot=t*3+c1;}
            else if ci==2 {v_idx=c;cn_slot=t*3+c2;}
            m_copy(gp,v_f32+v_idx*12,12);
            store8(gp+12,cr);store8(gp+13,cg_c);store8(gp+14,cb);store8(gp+15,ca);
            let cnp=cnorms+cn_slot*24;
            let q0=load64(cnp);let q1=load64(cnp+8);let q2=load64(cnp+16);
            let wnx=(n00*q0+n01*q1+n02*q2)/1000000;
            let wny=(n10*q0+n11*q1+n12*q2)/1000000;
            let wnz=(n20*q0+n21*q1+n22*q2)/1000000;
            if non_unit {
                while cg_abs(wnx)>1000000000 || cg_abs(wny)>1000000000 || cg_abs(wnz)>1000000000 {wnx=wnx/2;wny=wny/2;wnz=wnz/2;}
                let wl=puppy_motion_isqrt(wnx*wnx+wny*wny+wnz*wnz);
                if wl>0 {wnx=(wnx*1000000)/wl;wny=(wny*1000000)/wl;wnz=(wnz*1000000)/wl;}
            }
            gui__put32(gp+16,render_f32(wnx,1000000));
            gui__put32(gp+20,render_f32(wny,1000000));
            gui__put32(gp+24,render_f32(wnz,1000000));
            gp=gp+28;
            ci=ci+1;
        }
        t=t+1;
    }
    return 1;
}

fn puppy_web_open_stage(stage,path) {
    if stage==0 {
        puppy_web_mode=1;pc_extended_xl=1;
        puppy_embed_mode=1;
        puppy_capture_clean=1;
        puppy_path=path;
        puppy_web_stage_free();
        if puppy_ro_state {m_free_state(puppy_ro_state);puppy_ro_state=0;puppy_ro_doc=0;puppy_ro_hist=0;puppy_ro_gen=-1;}
        if puppy_poses_state {m_free_state(puppy_poses_state);puppy_poses_state=0;puppy_poses_rows=0;puppy_poses_hist=0;puppy_poses_gen=-1;}
        if puppy_poses_asm_id {puppy_drop(puppy_poses_asm_id);puppy_poses_asm_id=0;}
        let mark=m_mark();
        cg_begin();
        let raw=puppy_read_bytes(path);
        if !raw {m_reset(mark);puppy_error(cg_error);return 0;}
        let format=puppy_input_format(raw,path);
        puppy_file_format=format;
        let saved=m_state();
        m_fresh();
        let doc=0;
        if format==PUPPY_FILE_BINARY {
            doc=puppy_bin_read_doc(load64(raw),load64(raw+8),1);
        }else {doc=puppy_raw_document(raw,format);}
        let next_state=m_state();
        m_restore(saved);
        if !doc {m_free_state(next_state);m_reset(mark);puppy_error(cg_error);return 0;}
        if !cad_project_is_studio(doc) && !cad_project_item(doc) {
            m_free_state(next_state);m_reset(mark);puppy_error("Project has no CAD item");return 0;
        }
        puppy_ro_state=next_state;
        puppy_ro_doc=doc;
        puppy_ro_in_place_edits=0;
        puppy_revision=j_integer(doc,"revision");
        m_reset(mark);
        if !puppy_view_open() {puppy_error(gui_error);return 0;}
        render_orbit_set_ortho(puppy_orbit,cad_project_is_studio(doc));
        puppy_loft_view=m_take(56);
        puppy_step_view=m_take(render_orbit_state_bytes()+16);
        puppy_curve_coords=m_take(4096*16);
        puppy_history=puppy_history_snapshot("{}");
        puppy_root=puppy_history;
        puppy_saved_history=puppy_history;
        puppy_doc_gen=puppy_doc_gen+1;
        puppy_ro_hist=puppy_history;
        puppy_ro_gen=puppy_doc_gen;
        puppy_active_is_part=cad_project_part(doc)!=0;
        puppy_ed_event=gui_event();
        puppy_ed_running=1;
        puppy_ed_dirty=1;
        puppy_ed_drag_kind=0;puppy_ed_drag_x=0;puppy_ed_drag_y=0;
        puppy_ed_hover_pending=0;puppy_ed_hover_x=0;puppy_ed_hover_y=0;puppy_ed_wheel_dy=0;
        puppy_ed_last_bc=0;
        return 1;
    }
    if stage==1 {
        let project=puppy_project_ro();
        if !project {puppy_error("No open document");return 0;}
        let mark=m_mark();cg_begin();
        if !puppy_active_is_part {puppy_asm_poses_ro(project);}
        m_reset(mark);
        return 1;
    }
    if stage==2 {
        let project=puppy_project_ro();
        if !project {puppy_error("No open document");return 0;}
        if !puppy_web_stage || (!load64(puppy_web_stage+16) && !load64(puppy_web_stage)) {
            let mkp=m_mark();cg_begin();
            let fast=puppy_web_faceted_prepare(project);
            m_reset(mkp);
            if fast {return 2;}
            puppy_web_stage_free();
            let saved=m_state();
            if puppy_file_format==PUPPY_FILE_BINARY {
                m_restore(puppy_ro_state);
                let expanded=puppy_ir_expand_view(project);
                puppy_ro_state=m_state();
                m_restore(saved);
                if !expanded {puppy_error("Faceted array decode failed");return 0;}
            }
            m_fresh();
            cg_begin();
            let mesh=puppy_display_mesh(project);
            let mstate=m_state();
            m_restore(saved);
            if !mesh || j_get(mesh,"error") {
                let msg=cg_error;
                if mesh && j_get(mesh,"error") {msg=j_string(mesh,"error");}
                if !msg {msg="Cannot display drawing";}
                m_free_state(mstate);
                puppy_error(msg);
                return 0;
            }
            let st=puppy_web_stage_ensure();
            if !st {m_free_state(mstate);puppy_error("Out of memory");return 0;}
            store64(st,mesh);
            store64(st+8,mstate);
            return 1;
        }
        if load64(puppy_web_stage+16)==1 {
            let st=puppy_web_stage;
            let ph=load64(st+24);
            let mk=m_mark();cg_begin();
            if ph<2 {
                let rows=puppy_asm_poses_ro(project);
                if !rows || cg_error {cg_error=0;m_reset(mk);puppy_web_stage_free();puppy_error("Missing assembly poses");return 0;}
                let protos=load64(st+48);let n_proto=load64(st+40);
                let cur=load64(st+64);let emitted=load64(st+72);
                let next_inst=load64(st+56);
                let chunk_tris=0;let chunk_n=0;
                // Phase 0 builds one set of normals. Phase 1 consumes all its
                // instances, continuing in the next frame for a repeated part.
                while cur<n_proto && chunk_tris<40000 && chunk_n<80 {
                    let prec=protos+cur*40;
                    if ph==0 {
                        let scratch=m_mark();
                        if !puppy_web_faceted_build_proto(st,prec) {
                            m_reset(mk);puppy_web_stage_free();puppy_error("Faceted prototype decode failed");return 0;
                        }
                        m_reset(scratch);
                        chunk_tris=chunk_tris+load64(prec+24);
                        ph=1;
                    }
                    let idx=load64(prec+32);
                    puppy_web_faceted_emit_inst(st,rows,prec,idx);
                    chunk_tris=chunk_tris+load64(prec+24);
                    chunk_n=chunk_n+1;emitted=emitted+1;
                    let next=load64(next_inst+idx*8);
                    store64(prec+32,next);
                    if next<0 {cur=cur+1;ph=0;}
                }
                store64(st+64,cur);store64(st+72,emitted);store64(st+24,ph);
                if cur<n_proto {m_reset(mk);return 2;}
                puppy_web_stage_free_protos(st);
                store64(st+24,2);
            }
            m_reset(mk);
            return 1;
        }
        return 1;
    }
    if stage==3 {
        let project=puppy_project_ro();
        if !project || !puppy_web_stage {puppy_error("Missing staged mesh");return 0;}
        if load64(puppy_web_stage+16)==1 {
            let st=puppy_web_stage;
            let ph=load64(st+24);
            if ph==2 {
                let mark=m_mark();cg_begin();
                puppy_vis_clear();puppy_forget_click();puppy_clear_pick();puppy_hover_clear();puppy_hover_free_cache();
                if !puppy_pcb3d_upload_scene(project,0) {
                    puppy_web_stage_free();m_reset(mark);puppy_error(gui_error);return 0;
                }
                store64(st+24,3);
                m_reset(mark);
                return 2;
            }
            let mark=m_mark();cg_begin();
            let n_inst=load64(st+32);
            let total_verts=load64(st+80);
            let total_tris=load64(st+88);
            let gpu_buf=load64(st+96);
            let gpu_bytes=load64(st+104);
            let low=st+168;let high=st+192;
            if !puppy_upload_harness(0,low,high) {
                puppy_web_stage_free();m_reset(mark);puppy_error(gui_error);return 0;
            }
            m_copy(puppy_mesh_bounds,low,24);m_copy(puppy_mesh_bounds+24,high,24);
            puppy_frame_bounds(low,high);
            let uploaded=render_mesh_upload(puppy_surface,gpu_buf,total_tris*3,0x88e4);
            if !uploaded {
                puppy_web_stage_free();m_reset(mark);puppy_error(gui_error);return 0;
            }
            puppy_bin_gpu_cache_clear();
            puppy_last_gpu_buf=gpu_buf;
            puppy_last_gpu_verts=total_tris*3;
            puppy_last_gpu_bytes=gpu_bytes;
            store64(st+96,0);store64(st+104,0);

            puppy_hover_verts=load64(st+112);puppy_hover_vert_count=total_verts;puppy_hover_vert_bytes=total_verts*24;store64(st+112,0);
            puppy_hover_tris=load64(st+120);puppy_hover_tri_count=total_tris;puppy_hover_tri_bytes=total_tris*72;puppy_hover_raw_tri_count=total_tris;store64(st+120,0);
            puppy_hover_part_boxes=load64(st+128);puppy_hover_part_count=n_inst;puppy_hover_part_box_bytes=n_inst*64;store64(st+128,0);
            puppy_hover_sminx=load64(low);puppy_hover_sminy=load64(low+8);puppy_hover_sminz=load64(low+16);
            puppy_hover_smaxx=load64(high);puppy_hover_smaxy=load64(high+8);puppy_hover_smaxz=load64(high+16);
            puppy_hover_sbox_valid=1;
            puppy_hover_vis_first=0;puppy_hover_vis_end=total_tris;puppy_hover_complete=1;

            puppy_body_count=n_inst;puppy_visible_first=0;puppy_visible_count=total_tris*3;
            puppy_first=0;puppy_last=0;puppy_face_clear();
            if puppy_solved_assembly {puppy_drop(puppy_solved_assembly);puppy_solved_assembly=0;}

            let rows=puppy_asm_poses_ro(project);
            let cat_first=load64(st+152);
            let hpboxes=puppy_hover_part_boxes;
            let cbuf=m_buffer();
            puppy_web_buf_byte(cbuf,91);
            let ci=0;
            while ci<n_inst {
                if ci>0 {puppy_web_buf_byte(cbuf,44);}
                let row=cg_at(rows,ci);
                let iid=load64(row);
                let inst=load64(row+8);
                let nm=j_string(inst,"name");if !m_len(nm) {nm=iid;}
                let ptid=j_string(inst,"partId");
                m_append(cbuf,"{\"id\":",6);puppy_web_buf_json_str(cbuf,iid);
                m_append(cbuf,",\"name\":",8);puppy_web_buf_json_str(cbuf,nm);
                if m_len(ptid) {m_append(cbuf,",\"part\":",8);puppy_web_buf_json_str(cbuf,ptid);}
                m_append(cbuf,",\"first\":",9);let fs=m_int(load64(cat_first+ci*16));m_append(cbuf,fs,m_len(fs));
                m_append(cbuf,",\"count\":",9);let cs=m_int(load64(cat_first+ci*16+8));m_append(cbuf,cs,m_len(cs));
                let pb=hpboxes+ci*64;
                m_append(cbuf,",\"bounds\":[[",12);
                puppy_web_buf_nm(cbuf,load64(pb));puppy_web_buf_byte(cbuf,44);
                puppy_web_buf_nm(cbuf,load64(pb+8));puppy_web_buf_byte(cbuf,44);
                puppy_web_buf_nm(cbuf,load64(pb+16));m_append(cbuf,"],[",3);
                puppy_web_buf_nm(cbuf,load64(pb+24));puppy_web_buf_byte(cbuf,44);
                puppy_web_buf_nm(cbuf,load64(pb+32));puppy_web_buf_byte(cbuf,44);
                puppy_web_buf_nm(cbuf,load64(pb+40));m_append(cbuf,"]]}",3);
                ci=ci+1;
            }
            puppy_web_buf_byte(cbuf,93);
            puppy_web_buf_byte(cbuf,0);
            if puppy_catalog {puppy_drop(puppy_catalog);}
            puppy_catalog=puppy_snapshot(m_data(cbuf));

            let vm=alloc(n_inst);
            if vm>0 {
                let vi=0;while vi<n_inst {store8(vm+vi,1);vi=vi+1;}
                puppy_vis_mask=vm;puppy_vis_ranges=cat_first;store64(st+152,0);
                puppy_vis_mask_n=n_inst;puppy_vis_active=0;
            }
            if puppy_pcb3d_scene_ranges {
                let pr_arr=j_parse(puppy_pcb3d_scene_ranges+24);
                let pn=cg_j_count(pr_arr);
                if pn>0 {
                    let pbuf=alloc(pn*24);
                    if pbuf>0 {
                        let hsz=16;while hsz<n_inst*2 {hsz=hsz*2;}
                        let hmask=hsz-1;
                        let htab=m_take(hsz*16);gui__zero(htab,hsz*16);
                        let ri=0;
                        while ri<n_inst {
                            let rid_k=load64(cg_at(rows,ri));
                            let sl=puppy_cables_str_hash(rid_k)&hmask;
                            while load64(htab+sl*16) {sl=(sl+1)&hmask;}
                            store64(htab+sl*16,rid_k);
                            store64(htab+sl*16+8,ri+1);
                            ri=ri+1;
                        }
                        let bi=0;let rr=pc_first(pr_arr);
                        while rr && bi<pn {
                            let rid=j_string(rr,"id");
                            let cpid=-1;
                            let sl=puppy_cables_str_hash(rid)&hmask;
                            let probing=1;
                            while probing {
                                let cand=load64(htab+sl*16);
                                if !cand {probing=0;}
                                else if m_eq(cand,rid) {cpid=load64(htab+sl*16+8)-1;probing=0;}
                                else {sl=(sl+1)&hmask;}
                            }
                            store64(pbuf+bi*24,j_integer(rr,"first"));
                            store64(pbuf+bi*24+8,j_integer(rr,"count"));
                            store64(pbuf+bi*24+16,cpid);
                            rr=load64(rr+24);bi=bi+1;
                        }
                        puppy_pcb3d_scene_parts=pbuf;puppy_pcb3d_scene_parts_n=pn;
                    }
                }
            }
            puppy_explode_scale=0;puppy_gpu_xform_active=0;
            let cmk=m_mark();let cok=puppy_cables_upload(project);m_reset(cmk);
            puppy_web_stage_free();
            if !cok {m_reset(mark);puppy_error(gui_error);return 0;}
            puppy_sec3d_mark_dirty();puppy_tree_dirty=1;
            puppy_empty=0;puppy_draft=0;puppy_sketch=0;puppy_property=0;
            puppy_ed_running=1;puppy_ed_dirty=1;
            puppy_ed_drag_kind=0;puppy_ed_drag_x=0;puppy_ed_drag_y=0;
            puppy_ed_hover_pending=0;puppy_ed_hover_x=0;puppy_ed_hover_y=0;puppy_ed_wheel_dy=0;
            puppy_ed_last_bc=0;
            m_reset(mark);
            puppy_editor_step();
            return 1;
        }
        let mesh=load64(puppy_web_stage);
        if !mesh {puppy_error("Missing staged mesh");return 0;}
        let mark=m_mark();cg_begin();
        puppy_forget_click();puppy_clear_pick();puppy_hover_clear();
        let ok=puppy_upload(project,mesh);
        puppy_web_stage_free();
        if !ok {m_reset(mark);puppy_error(gui_error);return 0;}
        puppy_empty=0;puppy_draft=0;puppy_sketch=0;puppy_property=0;
        puppy_ed_running=1;puppy_ed_dirty=1;
        puppy_ed_drag_kind=0;puppy_ed_drag_x=0;puppy_ed_drag_y=0;
        puppy_ed_hover_pending=0;puppy_ed_hover_x=0;puppy_ed_hover_y=0;puppy_ed_wheel_dy=0;
        puppy_ed_last_bc=0;
        m_reset(mark);
        puppy_editor_step();
        return 1;
    }
    return 0;
}

fn puppy_web_open(path) {
    puppy_web_mode=1;pc_extended_xl=1;
    cg_begin();
    let source=puppy_load_pcad_source(path,1);
    if !source {
        if cg_error {puppy_error(cg_error);return 0;}
        puppy_file_format=puppy_path_format(path);
        if !puppy_editor_init(path,0,cad_project_new(puppy_new_name(path)),0) {return 0;}
        puppy_editor_step();
        return 1;
    }
    let report=cad_project_inspect_source(source);
    if !report {puppy_error(cg_error);return 0;}
    if !puppy_editor_init(path,source,j_get(report,"document"),report) {return 0;}
    puppy_editor_step();
    return 1;
}

fn puppy_web_step() {
    return puppy_editor_step();
}

fn puppy_web_has_unsaved() {
    return puppy_has_unsaved_changes();
}

fn puppy_web_save() {
    if !puppy_history {return 0;}
    puppy_save(cad_project_open(puppy_history+24));
    puppy_ed_dirty=1;
    puppy_editor_step();
    return 1;
}

fn puppy_web_export(out_path) {
    if !puppy_history || !out_path {return 0;}
    let text_ir=puppy_file_format==PUPPY_FILE_IR || puppy_path_is_ir(out_path);
    if !text_ir && puppy_ehist_checkpoint_count()==0 {
        let txt=puppy_history+24;
        return puppy_write(out_path,txt,m_len(txt));
    }
    let mark=m_mark();
    cg_begin();
    let project=cad_project_open(puppy_history+24);
    if !project {m_reset(mark);return 0;}
    puppy_ehist_inject_into_doc(project);
    let format=PUPPY_FILE_BINARY;if text_ir {format=PUPPY_FILE_IR;}
    let payload=puppy_serialize_document(project,format,0);
    if !payload {m_reset(mark);return 0;}
    let ok=puppy_write(out_path,load64(payload),load64(payload+8));
    m_reset(mark);
    return ok;
}

fn puppy_web_mark_dirty() {
    puppy_ed_dirty=1;
    puppy_toolbar_dirty=1;
    return 1;
}

fn puppy_web_set_capture_opts(clean,studio,planes,grid,sketches,dims) {
    return puppy_capture_set_opts(clean,studio,planes,grid,sketches,dims);
}

fn puppy_web_orbit_step(dyaw_mdeg,dpitch_mdeg) {
    let mark=m_mark();cg_begin();
    let ok=puppy_camera_rotate(dyaw_mdeg,dpitch_mdeg);
    m_reset(mark);
    return ok;
}

fn puppy_web_draw_now() {
    let mark=m_mark();cg_begin();
    let ok=puppy_draw_frame(1);
    m_reset(mark);
    return ok;
}

fn puppy_web_close() {
    puppy_web_stage_free();
    puppy_editor_cleanup();
    return 0;
}

fn puppy_web_last_error() {
    if gui_error {return gui_error;}
    if cg_error {return cg_error;}
    return "";
}

fn puppy_web_sync_doc(path,author_is_agent,label_ptr) {
    if !path || !puppy_history {return 0;}
    let mark=m_mark();
    cg_begin();
    let raw=puppy_read_bytes(path);
    if !raw {m_reset(mark);return 0;}
    let ptr=load64(raw);
    let new_doc=0;
    let format=puppy_input_format(raw,path);
    if format!=PUPPY_FILE_JSON {
        new_doc=puppy_raw_document(raw,format);
    }else {
        let rep=cad_project_inspect_source(ptr);
        if rep {new_doc=j_get(rep,"document");}
    }
    if !new_doc {m_reset(mark);return 0;}
    if j_get(new_doc,"editHistory") {puppy_j_remove(new_doc,"editHistory");}
    let clean_snap=puppy_snapshot(j_encode(new_doc));
    m_reset(mark);
    if !clean_snap {return 0;}

    // The preview retains bindings into the old read-only document.
    if puppy_product_view {puppy_product_leave();}
    // Free cached read-only document state before rebuilding geometry in WASM memory
    if puppy_ro_state {
        m_free_state(puppy_ro_state);
        puppy_ro_state=0;puppy_ro_doc=0;puppy_ro_hist=0;puppy_ro_gen=-1;
    }

    let mark2=m_mark();
    cg_begin();
    let clean_doc=cad_project_open(clean_snap+24);
    if !clean_doc {puppy_drop(clean_snap);m_reset(mark2);return 0;}
    puppy_keep_camera=1;
    let ok=puppy_refresh(clean_doc);
    puppy_keep_camera=0;
    if !ok {puppy_drop(clean_snap);m_reset(mark2);return 0;}
    puppy_ehist_pending_author=(author_is_agent!=0);
    if puppy_ehist_pending_label {puppy_drop(puppy_ehist_pending_label);puppy_ehist_pending_label=0;}
    let lbl="Remote update";
    if label_ptr && m_len(label_ptr) {lbl=label_ptr;}
    puppy_ehist_pending_label=puppy_snapshot(lbl);
    puppy_push(clean_doc);
    puppy_drop(clean_snap);
    puppy_saved_history=puppy_history;
    puppy_ed_dirty=1;puppy_toolbar_dirty=1;puppy_tree_dirty=1;puppy_pcb_sync_pending=1;
    puppy_title(clean_doc,lbl);
    m_reset(mark2);
    return 1;
}

fn puppy_web_doc_gen() {return puppy_doc_gen;}
fn puppy_web_project_path() {return puppy_path;}

fn puppy_web_last_edit_label() {
    let nd=puppy_ehist_find_node(puppy_ehist_active_id);
    if nd && load64(nd+24) {return load64(nd+24)+24;}
    return "Edited";
}

fn puppy_web_project_summary() {
    let nd=puppy_ehist_find_node(puppy_ehist_active_id);
    if nd && load64(nd+32) {return load64(nd+32)+24;}
    return "";
}

fn puppy_web_project_domain() {
    let p=puppy_project_ro();
    if !p {return "3d";}
    let has_3d=0;let has_pcb=0;
    if cad_project_is_studio(p) {
        if cg_j_count(j_get(p,"parts"))>0 {has_3d=1;}
        let el=j_get(p,"electrical");
        if el && cg_j_count(j_get(el,"boards"))>0 {has_pcb=1;}
    }else {
        if cg_j_count(j_get(p,"items"))>0 {has_3d=1;}
        let el=j_get(p,"electrical");
        if el && cg_j_count(j_get(el,"boards"))>0 {has_pcb=1;}
    }
    if has_3d && has_pcb {return "3d+pcb";}
    if has_pcb {return "pcb";}
    return "3d";
}

fn puppy_web_active_view() {
    if puppy_pcb_open {
        if puppy_pcb_view_3d {return "pcb3d";}
        return "pcb2d";
    }
    if puppy_sch_open {return "circuit";}
    if puppy_sketch {return "sketch";}
    return "3d";
}

fn puppy_web_set_embed_mode(enabled) {
    puppy_embed_mode=(enabled!=0);
    puppy_capture_clean=(enabled!=0);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_bg_rgb(r,g,b,is_light) {
    puppy_custom_bg=1;
    puppy_custom_bg_r=puppy_limit(r,0,255);
    puppy_custom_bg_g=puppy_limit(g,0,255);
    puppy_custom_bg_b=puppy_limit(b,0,255);
    puppy_studio_bg=(is_light!=0);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_grid(enabled) {
    puppy_capture_grid=(enabled!=0);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_fit() {
    let mark=m_mark();cg_begin();
    puppy_fit();
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_standard_view(face) {
    let mark=m_mark();cg_begin();
    puppy_standard_view(face);
    render_orbit_fit(puppy_orbit);
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_camera_angles(yaw_mdeg,pitch_mdeg,roll_mdeg) {
    let mark=m_mark();cg_begin();
    puppy_camera_set_angles(yaw_mdeg,pitch_mdeg,roll_mdeg);
    render_orbit_fit(puppy_orbit);
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_ortho(ortho) {
    if puppy_orbit {render_orbit_set_ortho(puppy_orbit,ortho!=0);}
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_is_ortho() {
    return puppy_is_ortho();
}

fn puppy_web_zoom(delta) {
    if puppy_orbit && puppy_device {
        let mark=m_mark();cg_begin();
        let win=load64(puppy_device);
        let w=gui_width(win);let h=gui_height(win);
        render_orbit_zoom_wheel(puppy_orbit,puppy_view,delta,w/2,h/2,w,h,0);
        m_reset(mark);
    }
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_picked_label() {
    if puppy_embed_picked_name {return puppy_embed_picked_name+24;}
    return "";
}

fn puppy_web_clear_pick() {
    puppy_embed_clear_pick();
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_anim_count() {
    let mark=m_mark();cg_begin();
    let project=puppy_project_ro();
    let n=0;
    if puppy_motion_available(project) {
        let anims=puppy_motion_animations(j_get(cad_project_item(project),"data"));
        n=cg_j_count(anims);
    }
    m_reset(mark);
    return n;
}

fn puppy_web_anim_at(project,idx) {
    if !puppy_motion_available(project) || idx<0 {return 0;}
    let anims=puppy_motion_animations(j_get(cad_project_item(project),"data"));
    let node=pc_first(anims);let i=0;
    while node && i<idx {node=load64(node+24);i=i+1;}
    return node;
}

fn puppy_web_anim_name(idx) {
    let mark=m_mark();cg_begin();
    let clip=puppy_web_anim_at(puppy_project_ro(),idx);
    if puppy_web_str_buf {puppy_drop(puppy_web_str_buf);puppy_web_str_buf=0;}
    if clip {
        let nm=j_string(clip,"name");
        if nm && m_len(nm) {puppy_web_str_buf=puppy_snapshot(nm);}
    }
    m_reset(mark);
    if puppy_web_str_buf {return puppy_web_str_buf+24;}
    return "";
}

fn puppy_web_anim_duration_ms(idx) {
    let mark=m_mark();cg_begin();
    let clip=puppy_web_anim_at(puppy_project_ro(),idx);
    let dur=0;
    if clip {dur=puppy_motion_num_ms(clip,"durationMs");}
    m_reset(mark);
    return dur;
}

fn puppy_web_anim_set(idx,time_ms,playing) {
    let mark=m_mark();cg_begin();
    let project=puppy_project_ro();
    let ok=0;
    if puppy_motion_available(project) {
        let anims=puppy_motion_animations(j_get(cad_project_item(project),"data"));
        let n=cg_j_count(anims);
        if idx>=0 && idx<n {
            puppy_motion_open=1;
            puppy_motion_clip_idx=idx;
            puppy_motion_time_ms=time_ms;
            puppy_motion_playing=(playing!=0);
            puppy_motion_last_tick=gui_ticks();
            puppy_motion_apply_preview(project);
            puppy_ed_dirty=1;
            ok=1;
        }
    }
    m_reset(mark);
    return ok;
}

fn puppy_web_anim_stop() {
    let mark=m_mark();cg_begin();
    let project=puppy_project_ro();
    puppy_motion_playing=0;
    puppy_motion_time_ms=0;
    if veh_preview_scene || puppy_motion_fast_sim || !puppy_motion_rewind(project) {
        puppy_motion_restore_preview(project);
    }
    puppy_motion_open=0;
    if puppy_explode_scale {puppy_explode_apply(project);}
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_anim_time_ms() {
    return puppy_motion_time_ms;
}

fn puppy_web_anim_playing() {
    return puppy_motion_playing;
}

fn puppy_web_part_count() {
    return puppy_vis_mask_n;
}

fn puppy_web_part_catalog_json() {
    if puppy_catalog {return puppy_catalog+24;}
    return "[]";
}

fn puppy_web_part_name(idx) {
    let mark=m_mark();cg_begin();
    if puppy_web_str_buf {puppy_drop(puppy_web_str_buf);puppy_web_str_buf=0;}
    if puppy_catalog && idx>=0 && idx<puppy_vis_mask_n {
        let entry=pc_first(j_parse(puppy_catalog+24));let i=0;
        while entry && i<idx {entry=load64(entry+24);i=i+1;}
        if entry {
            let nm=j_string(entry,"id");
            if nm && m_len(nm) {puppy_web_str_buf=puppy_snapshot(nm);}
        }
    }
    m_reset(mark);
    if puppy_web_str_buf {return puppy_web_str_buf+24;}
    return "";
}

fn puppy_web_part_set_vis_raw(idx,visible) {
    if !puppy_vis_mask || idx<0 || idx>=puppy_vis_mask_n {return 0;}
    store8(puppy_vis_mask+idx,visible!=0);
    return 1;
}

fn puppy_web_vis_commit() {
    if !puppy_vis_mask || puppy_vis_mask_n<=0 {return 0;}
    let any_hidden=0;let i=0;
    while i<puppy_vis_mask_n {
        if !load8(puppy_vis_mask+i) {any_hidden=1;}
        i=i+1;
    }
    puppy_vis_active=any_hidden;
    if !puppy_explode_scale {
        let mark=m_mark();cg_begin();
        if puppy_motion_open {puppy_motion_apply_preview(puppy_project_ro());}
        else {puppy_cables_upload(puppy_project_ro());puppy_cables_dirty=0;}
        m_reset(mark);
    }
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_part_set_vis(idx,visible) {
    if !puppy_web_part_set_vis_raw(idx,visible) {return 0;}
    return puppy_web_vis_commit();
}

fn puppy_web_vis_reset() {
    if !puppy_vis_mask || puppy_vis_mask_n<=0 {return 0;}
    let i=0;
    while i<puppy_vis_mask_n {store8(puppy_vis_mask+i,1);i=i+1;}
    puppy_vis_active=0;
    if !puppy_explode_scale {
        let mark=m_mark();cg_begin();
        if puppy_motion_open {puppy_motion_apply_preview(puppy_project_ro());}
        else {puppy_cables_upload(puppy_project_ro());puppy_cables_dirty=0;}
        m_reset(mark);
    }
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_vis_fit() {
    if (!puppy_vis_active && !puppy_explode_scale) || !puppy_vis_mask || !puppy_hover_part_boxes || puppy_hover_part_count<=0 {
        if puppy_mesh_bounds && puppy_orbit {
            let mark0=m_mark();cg_begin();
            render_orbit_frame_bounds(puppy_orbit,puppy_mesh_bounds,puppy_mesh_bounds+24);
            render_orbit_fit(puppy_orbit);
            puppy_hover_clear();
            m_reset(mark0);
            puppy_ed_dirty=1;
            return 1;
        }
        return puppy_web_fit();
    }
    let mark=m_mark();cg_begin();
    let any=0;
    let minx=0;let miny=0;let minz=0;let maxx=0;let maxy=0;let maxz=0;
    let n=puppy_vis_mask_n;if puppy_hover_part_count<n {n=puppy_hover_part_count;}
    let i=0;
    while i<n {
        if load8(puppy_vis_mask+i) {
            let pb=puppy_hover_part_boxes+i*64;
            if load64(pb+56)>load64(pb+48) {
                let ex=0;let ey=0;let ez=0;
                if puppy_explode_scale && puppy_explode_offsets && i<puppy_explode_n {
                    let eoff=puppy_explode_offsets+i*24;
                    ex=load64(eoff)*puppy_explode_scale/1000000;
                    ey=load64(eoff+8)*puppy_explode_scale/1000000;
                    ez=load64(eoff+16)*puppy_explode_scale/1000000;
                }
                let x0=load64(pb)+ex;let y0=load64(pb+8)+ey;let z0=load64(pb+16)+ez;
                let x1=load64(pb+24)+ex;let y1=load64(pb+32)+ey;let z1=load64(pb+40)+ez;
                if !any {
                    minx=x0;miny=y0;minz=z0;maxx=x1;maxy=y1;maxz=z1;any=1;
                }else {
                    if x0<minx {minx=x0;}if y0<miny {miny=y0;}if z0<minz {minz=z0;}
                    if x1>maxx {maxx=x1;}if y1>maxy {maxy=y1;}if z1>maxz {maxz=z1;}
                }
            }
        }
        i=i+1;
    }
    if any {
        let low=cg_v(minx,miny,minz);let high=cg_v(maxx,maxy,maxz);
        render_orbit_frame_bounds(puppy_orbit,low,high);
        render_orbit_fit(puppy_orbit);
        puppy_hover_clear();
    }else {
        puppy_fit();
    }
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}

fn puppy_web_set_motion_limits(on) {
    puppy_motion_limits_on=(on!=0);
    puppy_motion_sweep_valid=0;
    return 1;
}

fn puppy_web_set_explode_offset(idx,dx_nm,dy_nm,dz_nm) {
    if puppy_vis_mask_n<=0 || idx<0 || idx>=puppy_vis_mask_n {return 0;}
    if !puppy_explode_offsets || puppy_explode_n!=puppy_vis_mask_n {
        if puppy_explode_offsets {syscall(11,puppy_explode_offsets,puppy_explode_n*24,0,0,0,0);}
        let bytes=puppy_vis_mask_n*24;
        let buf=alloc(bytes);
        if buf<=0 {puppy_explode_offsets=0;puppy_explode_n=0;return 0;}
        gui__zero(buf,bytes);
        puppy_explode_offsets=buf;puppy_explode_n=puppy_vis_mask_n;
    }
    let off=puppy_explode_offsets+idx*24;
    store64(off,dx_nm);store64(off+8,dy_nm);store64(off+16,dz_nm);
    return 1;
}

fn puppy_web_set_explode(scale_m) {
    let mark=m_mark();cg_begin();
    puppy_explode_scale=puppy_limit(scale_m,0,1000000);
    puppy_explode_apply(puppy_project_ro());
    m_reset(mark);
    puppy_ed_dirty=1;
    return 1;
}
