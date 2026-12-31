// Chunked binary PCAD container v1 ("PCAD" magic + META / IR01 / MESH chunks + TOC + CRC32).
// Lossless 1:1 binary IR for both PuppyCAD v4 and Biscuit schema-v1 documents.

global puppy_last_gpu_buf=0;
global puppy_last_gpu_verts=0;
global puppy_last_gpu_bytes=0;
global puppy_crc32_table=0;

fn puppy_bin_gpu_cache_clear() {
    if puppy_last_gpu_buf {
        syscall(11,puppy_last_gpu_buf,puppy_last_gpu_bytes,0,0,0,0);
        puppy_last_gpu_buf=0;puppy_last_gpu_verts=0;puppy_last_gpu_bytes=0;
    }
    return 1;
}
// The evaluator writes straight into the packed cache. Reuse it for
// recolours and edits which do not change the triangle count.
fn puppy_bin_gpu_cache_resize(vert_count) {
    if vert_count==puppy_last_gpu_verts {return 1;}
    if vert_count<=0 {return puppy_bin_gpu_cache_clear();}
    let bytes=vert_count*28;
    let data=alloc(bytes);if data<=0 {return 0;}
    puppy_bin_gpu_cache_clear();
    puppy_last_gpu_buf=data;puppy_last_gpu_verts=vert_count;puppy_last_gpu_bytes=bytes;
    return 1;
}

// IEEE 802.3 CRC-32 (0xedb88320) with lazy 256-entry lookup table.
fn puppy_crc32(data,len) {
    if !puppy_crc32_table {
        let tbl=alloc(2048);
        if tbl>0 {
            let n=0;
            while n<256 {
                let c=n;let b=0;
                while b<8 {
                    let low=c&1;
                    c=(c>>1)&0x7fffffff;
                    if low {c=c^0xedb88320;}
                    b=b+1;
                }
                store64(tbl+n*8,c);
                n=n+1;
            }
            puppy_crc32_table=tbl;
        }
    }
    let crc=0xffffffff;let i=0;
    if puppy_crc32_table {
        while i<len {
            let idx=(crc^load8(data+i))&255;
            crc=(((crc>>8)&0x00ffffff)^load64(puppy_crc32_table+idx*8))&0xffffffff;
            i=i+1;
        }
        return (crc^0xffffffff)&0xffffffff;
    }
    while i<len {
        crc=(crc^load8(data+i))&0xffffffff;
        let b=0;while b<8 {
            let low=crc&1;
            crc=(crc>>1)&0x7fffffff;
            if low {crc=crc^0xedb88320;}
            b=b+1;
        }
        i=i+1;
    }
    return (crc^0xffffffff)&0xffffffff;
}

fn puppy_is_binary_pcad(data,len) {
    return data && len>=32
        && load8(data)==80 && load8(data+1)==67 && load8(data+2)==65 && load8(data+3)==68;
}

// The IR stream and its interned string table can each cross the UI
// response limit. Only promote a file buffer that actually needs it.
fn puppy_bw_append(buf,bytes,n) {
    let need=load64(buf+8)+n;
    if need>=PUPPY_FILE_LIMIT {return cg_fail("Binary PCAD exceeds the 32 MiB file limit");}
    if need>=8388608 && load64(buf+16)<PUPPY_FILE_LIMIT {m_reserve_file(buf,PUPPY_FILE_LIMIT);}
    return m_append(buf,bytes,n);
}

// Little-endian integer writers & readers.
fn puppy_bw_u8(buf,v) {
    let p=m_take(1);store8(p,v&255);puppy_bw_append(buf,p,1);
}
fn puppy_bw_u32(buf,v) {
    let p=m_take(4);
    store8(p,v&255);store8(p+1,(v>>8)&255);store8(p+2,(v>>16)&255);store8(p+3,(v>>24)&255);
    m_append(buf,p,4);
}
fn puppy_bw_u64(buf,v) {
    let p=m_take(8);let i=0;
    while i<8 {store8(p+i,(v>>(i*8))&255);i=i+1;}
    m_append(buf,p,8);
}
fn puppy_put_u32(dst,off,v) {
    store8(dst+off,v&255);store8(dst+off+1,(v>>8)&255);
    store8(dst+off+2,(v>>16)&255);store8(dst+off+3,(v>>24)&255);
    return 1;
}
fn puppy_put_u64(dst,off,v) {
    let i=0;
    while i<8 {store8(dst+off+i,(v>>(i*8))&255);i=i+1;}
    return 1;
}
fn puppy_bw_tag(buf,tag) {
    m_append(buf,tag,4);
}
fn puppy_bw_varint(buf,v) {
    let p=m_take(10);let n=0;
    while 1 {
        let byte=v&127;
        let next=(v>>7)&0x01ffffffffffffff;
        if next {store8(p+n,byte|128);n=n+1;v=next;}
        else {store8(p+n,byte);n=n+1;return puppy_bw_append(buf,p,n);}
    }
    return 1;
}
fn puppy_bw_svarint(buf,v) {
    let z=0;
    if v<0 {z=((-v-1)<<1)|1;}else {z=v<<1;}
    return puppy_bw_varint(buf,z);
}

fn puppy_br_u32(data,off) {
    return load8(data+off)|(load8(data+off+1)<<8)|(load8(data+off+2)<<16)|(load8(data+off+3)<<24);
}
fn puppy_br_u64(data,off) {
    let v=0;let i=0;
    while i<8 {v=v|(load8(data+off+i)<<(i*8));i=i+1;}
    return v;
}
// Reader state: [0]=data, [8]=len, [16]=pos, [24]=err
fn puppy_br_varint(r) {
    let data=load64(r);let len=load64(r+8);let pos=load64(r+16);
    let out=0;let shift=0;
    while shift<64 {
        if pos>=len {store64(r+24,1);return 0;}
        let b=load8(data+pos);pos=pos+1;
        out=out|((b&127)<<shift);
        if !(b&128) {store64(r+16,pos);return out;}
        shift=shift+7;
    }
    store64(r+24,1);return 0;
}
fn puppy_br_svarint(r) {
    let z=puppy_br_varint(r);
    if load64(r+24) {return 0;}
    if z&1 {return -((z>>1)&0x7fffffffffffffff)-1;}
    return (z>>1)&0x7fffffffffffffff;
}

// String interner for IR01: open-addressed hash table storing unique strings once.
// Pool struct: [0]=count, [8]=cap, [16]=strs_ptr (array of C strings), [24]=ht_cap, [32]=ht_ptr (slot stores id+1)
fn puppy_str_hash(s) {
    let h=2166136261;let i=0;
    while load8(s+i) {
        h=((h^load8(s+i))*16777619)&0xffffffff;
        i=i+1;
    }
    return h;
}
fn puppy_pool_new() {
    let p=m_take(40);
    let cap=256;let ht_cap=1024;
    let strs=m_take(cap*8);let ht=m_take(ht_cap*8);
    gui__zero(ht,ht_cap*8);
    store64(p,0);store64(p+8,cap);store64(p+16,strs);store64(p+24,ht_cap);store64(p+32,ht);
    return p;
}
fn puppy_pool_rehash(p,new_ht_cap) {
    let ht=m_take(new_ht_cap*8);gui__zero(ht,new_ht_cap*8);
    let mask=new_ht_cap-1;let count=load64(p);let strs=load64(p+16);
    let i=0;while i<count {
        let s=load64(strs+i*8);
        let slot=puppy_str_hash(s)&mask;
        while load64(ht+slot*8) {slot=(slot+1)&mask;}
        store64(ht+slot*8,i+1);
        i=i+1;
    }
    store64(p+24,new_ht_cap);store64(p+32,ht);
    return 1;
}
fn puppy_pool_intern(p,s) {
    if !s {s="";}
    let count=load64(p);let ht_cap=load64(p+24);
    if count*2>=ht_cap {puppy_pool_rehash(p,ht_cap*2);ht_cap=load64(p+24);}
    let ht=load64(p+32);let strs=load64(p+16);let mask=ht_cap-1;
    let slot=puppy_str_hash(s)&mask;
    while 1 {
        let cur=load64(ht+slot*8);
        if !cur {
            let cap=load64(p+8);
            if count>=cap {
                let ncap=cap*2;let nstrs=m_take(ncap*8);
                m_copy(nstrs,strs,count*8);
                strs=nstrs;store64(p+8,ncap);store64(p+16,strs);
            }
            store64(strs+count*8,s);
            store64(ht+slot*8,count+1);
            store64(p,count+1);
            return count;
        }
        if m_eq(load64(strs+(cur-1)*8),s) {return cur-1;}
        slot=(slot+1)&mask;
    }
    return 0;
}

// Recursively encode JSON/document AST node into typed IR01 bytecode stream.
// Opcodes:
//   0x00=null, 0x01=false, 0x02=true, 0x03=svarint64, 0x04=decimal_str_id,
//   0x05=string_id, 0x06=array, 0x07=object, 0x10..0x4f=inline small int (-16..+47)
fn puppy_ir_write_node(buf,pool,node) {
    if cg_error {return 0;}
    let kind=j_kind(node);
    if kind<=0 {puppy_bw_u8(buf,0);return 1;}
    if kind==5 {
        if j_value(node) {puppy_bw_u8(buf,2);}else {puppy_bw_u8(buf,1);}
        return 1;
    }
    if kind==1 {
        let v=j_value(node);
        if v>=-16 && v<=47 {puppy_bw_u8(buf,16+(v+16));return 1;}
        puppy_bw_u8(buf,3);puppy_bw_svarint(buf,v);return 1;
    }
    if kind==6 {
        puppy_bw_u8(buf,4);puppy_bw_varint(buf,puppy_pool_intern(pool,j_value(node)));return 1;
    }
    if kind==2 {
        puppy_bw_u8(buf,5);puppy_bw_varint(buf,puppy_pool_intern(pool,j_value(node)));return 1;
    }
    if kind==3 {
        puppy_bw_u8(buf,6);
        let n=cg_j_count(node);puppy_bw_varint(buf,n);
        let c=load64(node+16);
        while c && !cg_error {puppy_ir_write_node(buf,pool,c);c=load64(c+24);}
        return 1;
    }
    if kind==4 {
        puppy_bw_u8(buf,7);
        let n=cg_j_count(node);puppy_bw_varint(buf,n);
        let c=load64(node+16);
        while c && !cg_error {
            puppy_bw_varint(buf,puppy_pool_intern(pool,load64(c+32)));
            puppy_ir_write_node(buf,pool,c);
            c=load64(c+24);
        }
        return 1;
    }
    puppy_bw_u8(buf,0);return 1;
}

fn puppy_ir_encode(project) {
    let pool=puppy_pool_new();
    let tree=m_buffer();
    puppy_ir_write_node(tree,pool,project);
    if cg_error {return 0;}
    let out=m_buffer();
    let count=load64(pool);let strs=load64(pool+16);
    puppy_bw_varint(out,count);
    let i=0;while i<count {
        let s=load64(strs+i*8);let slen=m_len(s);
        if !puppy_bw_varint(out,slen) {return 0;}
        if slen && !puppy_bw_append(out,s,slen) {return 0;}
        i=i+1;
    }
    if !puppy_bw_append(out,m_data(tree),load64(tree+8)) {return 0;}
    let res=m_take(16);store64(res,m_data(out));store64(res+8,load64(out+8));
    return res;
}

// A read-only staged viewer needs one prototype's coordinate/index lists at
// a time. Keep their validated IR01 bytes instead of millions of JSON nodes.
// This internal tag never enters the native editor, file format or serializer.
fn puppy_ir_view_tag() {return 7;}

fn puppy_ir_view_array(r,strs,scount,depth) {
    let start=load64(r+16);
    // Validate with the normal reader, including its depth and string bounds.
    // Only the small descriptor and its bytes survive the scratch arena.
    let saved=m_state();m_fresh();
    let array=puppy_ir_read_node(r,strs,scount,depth,0);
    let count=cg_j_count(array);
    let scratch=m_state();m_restore(saved);m_free_state(scratch);
    if load64(r+24) || !array {return 0;}
    let size=load64(r+16)-start;
    if size>=16777216 {
        store64(r+16,start);
        return puppy_ir_read_node(r,strs,scount,depth,0);
    }
    let info=m_take(40);
    store64(info,count);
    store64(info+8,m_copy(m_take(size),load64(r)+start,size));
    store64(info+16,size);store64(info+24,strs);store64(info+32,scount);
    return j_new(puppy_ir_view_tag(),info);
}

fn puppy_ir_array_count(node) {
    if j_kind(node)==puppy_ir_view_tag() {return load64(j_value(node));}
    return cg_j_count(node);
}

fn puppy_ir_array_rows(node) {
    if j_kind(node)!=puppy_ir_view_tag() {return node;}
    let info=j_value(node);
    let r=m_take(32);
    store64(r,load64(info+8));store64(r+8,load64(info+16));
    store64(r+16,0);store64(r+24,0);
    return puppy_ir_read_node(r,load64(info+24),load64(info+32),0,0);
}

// Mixed assemblies fall back to the general CAD mesher. Restore the ordinary
// arrays in the document arena before passing the tree to that path.
fn puppy_ir_expand_view(node) {
    if j_kind(node)==puppy_ir_view_tag() {
        let rows=puppy_ir_array_rows(node);
        if !rows {return 0;}
        store64(node,3);store64(node+8,0);store64(node+16,load64(rows+16));
        return 1;
    }
    let child=load64(node+16);
    while child {
        if !puppy_ir_expand_view(child) {return 0;}
        child=load64(child+24);
    }
    return 1;
}

fn puppy_ir_read_node(r,strs,scount,depth,view) {
    if depth>64 || load64(r+24) {store64(r+24,1);return 0;}
    let data=load64(r);let len=load64(r+8);let pos=load64(r+16);
    if pos>=len {store64(r+24,1);return 0;}
    let op=load8(data+pos);store64(r+16,pos+1);
    if op==0 {return j_new(0,0);}
    if op==1 {return j_new(5,0);}
    if op==2 {return j_new(5,1);}
    if op>=16 && op<=79 {return j_number((op-16)-16);}
    if op==3 {return j_number(puppy_br_svarint(r));}
    if op==4 {
        let sid=puppy_br_varint(r);
        if load64(r+24) || sid<0 || sid>=scount {store64(r+24,1);return 0;}
        return j_new(6,load64(strs+sid*8));
    }
    if op==5 {
        let sid=puppy_br_varint(r);
        if load64(r+24) || sid<0 || sid>=scount {store64(r+24,1);return 0;}
        return j_text(load64(strs+sid*8));
    }
    if op==6 {
        let n=puppy_br_varint(r);
        if load64(r+24) || n<0 || n>1000000 {store64(r+24,1);return 0;}
        let arr=j_array();let tail=0;let i=0;
        while i<n {
            let child=puppy_ir_read_node(r,strs,scount,depth+1,view);
            if load64(r+24) || !child {store64(r+24,1);return 0;}
            store64(child+32,0);
            if !tail {store64(arr+16,child);}else {store64(tail+24,child);}
            tail=child;i=i+1;
        }
        return arr;
    }
    if op==7 {
        let n=puppy_br_varint(r);
        if load64(r+24) || n<0 || n>1000000 {store64(r+24,1);return 0;}
        let obj=j_object();let tail=0;let i=0;
        while i<n {
            let kid=puppy_br_varint(r);
            if load64(r+24) || kid<0 || kid>=scount {store64(r+24,1);return 0;}
            let key=load64(strs+kid*8);
            let child=0;
            if view && (m_eq(key,"vertices") || m_eq(key,"triangles")) && m_eq(j_string(obj,"type"),"faceted")
                && load64(r+16)<len && load8(data+load64(r+16))==6 {
                child=puppy_ir_view_array(r,strs,scount,depth+1);
            }else {
                child=puppy_ir_read_node(r,strs,scount,depth+1,view);
            }
            if load64(r+24) || !child {store64(r+24,1);return 0;}
            store64(child+32,key);
            if !tail {store64(obj+16,child);}else {store64(tail+24,child);}
            tail=child;i=i+1;
        }
        return obj;
    }
    store64(r+24,1);return 0;
}

fn puppy_ir_decode(payload,plen,view) {
    let r=m_take(32);store64(r,payload);store64(r+8,plen);store64(r+16,0);store64(r+24,0);
    let scount=puppy_br_varint(r);
    if load64(r+24) || scount<0 || scount>1000000 {return cg_fail("Corrupt binary PCAD string pool");}
    let strs=m_take(scount*8+8);
    let i=0;while i<scount {
        let slen=puppy_br_varint(r);let pos=load64(r+16);
        if load64(r+24) || slen<0 || pos+slen>plen {return cg_fail("Corrupt binary PCAD string entry");}
        let s=m_take(slen+1);
        if slen {m_copy(s,payload+pos,slen);}
        store8(s+slen,0);
        store64(r+16,pos+slen);
        store64(strs+i*8,s);
        i=i+1;
    }
    let root=puppy_ir_read_node(r,strs,scount,0,view);
    if load64(r+24) || !root || load64(r+16)!=plen {return cg_fail("Corrupt binary PCAD IR tree");}
    return root;
}

// Build META chunk payload: [schema_kind u32][revision i64][item_count u32][units_len u32 + units][name_len u32 + name].
fn puppy_meta_encode(project) {
    let buf=m_buffer();
    let kind=4;let rev=j_integer(project,"revision");let icount=0;let units="mm";let name="Untitled";
    if cad_project_is_studio(project) {
        kind=1;icount=cg_j_count(j_get(project,"parts"));
        let u=j_string(project,"units");if m_len(u) {units=u;}
        let asm=j_get(project,"assembly");
        if asm && m_len(j_string(asm,"name")) {name=j_string(asm,"name");}
        else {let fp=pc_first(j_get(project,"parts"));if fp && m_len(j_string(fp,"name")) {name=j_string(fp,"name");}}
    }else {
        icount=cg_j_count(j_get(project,"items"));
        let active=cad_project_item(project);
        if active && m_len(j_string(active,"name")) {name=j_string(active,"name");}
    }
    puppy_bw_u32(buf,kind);puppy_bw_u64(buf,rev);puppy_bw_u32(buf,icount);
    puppy_bw_u32(buf,m_len(units));m_append(buf,units,m_len(units));
    puppy_bw_u32(buf,m_len(name));m_append(buf,name,m_len(name));
    let res=m_take(16);store64(res,m_data(buf));store64(res+8,load64(buf+8));
    return res;
}

// Optional MESH cache chunk (v1): GPU-ready 28-byte vertices + bounds + part ranges, keyed by ir_crc32.
fn puppy_mesh_chunk_encode(ir_crc,gpu_buf,gpu_verts,bounds,catalog_json) {
    if !gpu_buf || gpu_verts<=0 || !bounds || !catalog_json {return 0;}
    let cat=j_parse(catalog_json);if !cat {return 0;}
    let pcount=cg_j_count(cat);
    let buf=m_buffer();
    puppy_bw_u32(buf,ir_crc);
    puppy_bw_u32(buf,gpu_verts);
    puppy_bw_u32(buf,pcount);
    puppy_bw_u32(buf,0);
    let k=0;while k<6 {puppy_bw_u64(buf,load64(bounds+k*8));k=k+1;}
    let p=pc_first(cat);
    while p {
        let id=j_string(p,"id");let nm=j_string(p,"name");let pt=j_string(p,"part");
        puppy_bw_u32(buf,m_len(id));if m_len(id) {m_append(buf,id,m_len(id));}
        puppy_bw_u32(buf,m_len(nm));if m_len(nm) {m_append(buf,nm,m_len(nm));}
        puppy_bw_u32(buf,m_len(pt));if m_len(pt) {m_append(buf,pt,m_len(pt));}
        puppy_bw_u32(buf,j_integer(p,"first"));
        puppy_bw_u32(buf,j_integer(p,"count"));
        p=load64(p+24);
    }
    m_append(buf,gpu_buf,gpu_verts*28);
    let res=m_take(16);store64(res,m_data(buf));store64(res+8,load64(buf+8));
    return res;
}

// Pack a project into the full chunked binary PCAD v1 container (returns [ptr, size]).
fn puppy_bin_pack(project,include_gpu_cache) {
    let meta=puppy_meta_encode(project);
    let ir=puppy_ir_encode(project);
    if !ir {return 0;}
    let ir_crc=puppy_crc32(load64(ir),load64(ir+8));
    let mesh_chunk=0;
    if include_gpu_cache && puppy_last_gpu_buf && puppy_last_gpu_verts>0 && puppy_last_gpu_bytes<=3145728 && load64(ir+8)+puppy_last_gpu_bytes<=6291456 && puppy_mesh_bounds && puppy_catalog {
        mesh_chunk=puppy_mesh_chunk_encode(ir_crc,puppy_last_gpu_buf,puppy_last_gpu_verts,puppy_mesh_bounds,puppy_catalog+24);
    }
    let chunks=cg_array();
    cg_push(chunks,cg_v("META",load64(meta),load64(meta+8)));
    cg_push(chunks,cg_v("IR01",load64(ir),load64(ir+8)));
    if mesh_chunk {cg_push(chunks,cg_v("MESH",load64(mesh_chunk),load64(mesh_chunk+8)));}
    let count=cg_count(chunks);
    // Include chunk headers and the directory in the same file bound.
    let body_len=0;
    let i=0;while i<count {
        let c=cg_at(chunks,i);
        body_len=body_len+24+load64(c+16);
        i=i+1;
    }
    let toc_offset=32+body_len;
    let total=toc_offset+count*32;
    if total>=PUPPY_FILE_LIMIT {return cg_fail("Binary PCAD exceeds the 32 MiB file limit");}
    let out=0;
    if total>=16777216 {out=m_take_block(PUPPY_FILE_LIMIT);}else {out=m_take(total);}
    let pos=32;
    i=0;while i<count {
        let c=cg_at(chunks,i);
        let tag=load64(c);let ptr=load64(c+8);let plen=load64(c+16);
        let crc=puppy_crc32(ptr,plen);
        let off=pos;
        // Chunk header (24 bytes) + payload
        m_copy(out+pos,tag,4);
        puppy_put_u32(out,pos+4,1);
        puppy_put_u64(out,pos+8,plen);
        puppy_put_u32(out,pos+16,crc);
        puppy_put_u32(out,pos+20,0);
        if plen {m_copy(out+pos+24,ptr,plen);}
        pos=pos+24+plen;
        // TOC entry (32 bytes)
        let te=toc_offset+i*32;
        m_copy(out+te,tag,4);
        puppy_put_u32(out,te+4,1);
        puppy_put_u64(out,te+8,off);
        puppy_put_u64(out,te+16,plen);
        puppy_put_u32(out,te+24,crc);
        puppy_put_u32(out,te+28,0);
        i=i+1;
    }
    let body_crc=puppy_crc32(out+32,body_len);
    // 32-byte file header
    m_copy(out,"PCAD",4);
    puppy_put_u32(out,4,1);
    puppy_put_u32(out,8,0);
    puppy_put_u32(out,12,count);
    puppy_put_u64(out,16,toc_offset);
    puppy_put_u32(out,24,body_crc);
    puppy_put_u32(out,28,0);
    let res=m_take(16);store64(res,out);store64(res+8,total);
    return res;
}

// Validate container header + TOC and locate a chunk by 4-char tag (returns [payload_ptr, payload_len, crc] or 0).
fn puppy_bin_find_chunk(data,len,wanted_tag) {
    if !puppy_is_binary_pcad(data,len) {return cg_fail("Not a binary PCAD file");}
    let ver=puppy_br_u32(data,4);
    if ver!=1 {return cg_fail("Unsupported binary PCAD container version");}
    let count=puppy_br_u32(data,12);
    let toc_off=puppy_br_u64(data,16);
    if count<=0 || count>1024 || toc_off<32 || toc_off+count*32>len {
        return cg_fail("Corrupt binary PCAD table of contents");
    }
    let body_crc=puppy_br_u32(data,24);
    if puppy_crc32(data+32,toc_off-32)!=body_crc {
        return cg_fail("Binary PCAD container checksum mismatch");
    }
    let i=0;while i<count {
        let e=toc_off+i*32;
        if load8(data+e)==load8(wanted_tag) && load8(data+e+1)==load8(wanted_tag+1)
            && load8(data+e+2)==load8(wanted_tag+2) && load8(data+e+3)==load8(wanted_tag+3) {
            let off=puppy_br_u64(data,e+8);
            let plen=puppy_br_u64(data,e+16);
            let crc=puppy_br_u32(data,e+24);
            if off<32 || off+24+plen>toc_off {return cg_fail("Corrupt binary PCAD chunk bounds");}
            let payload=data+off+24;
            if puppy_crc32(payload,plen)!=crc {return cg_fail("Binary PCAD chunk checksum mismatch");}
            let out=m_take(24);store64(out,payload);store64(out+8,plen);store64(out+16,crc);
            return out;
        }
        i=i+1;
    }
    return 0;
}

// Decode a binary PCAD file into its lossless document JSON AST (validates header, TOC, and CRC32).
fn puppy_bin_unpack_doc(data,len) {
    return puppy_bin_read_doc(data,len,0);
}
fn puppy_bin_read_doc(data,len,view) {
    let chunk=puppy_bin_find_chunk(data,len,"IR01");
    if !chunk {
        if !cg_error {cg_fail("Binary PCAD file missing IR01 chunk");}
        return 0;
    }
    return puppy_ir_decode(load64(chunk),load64(chunk+8),view);
}

// Format a human-readable container inspection summary (O(1) via TOC + META, no IR decode needed).
fn puppy_bin_inspect_text(data,len) {
    if !puppy_is_binary_pcad(data,len) {return cg_fail("Not a binary PCAD file");}
    let ver=puppy_br_u32(data,4);
    let count=puppy_br_u32(data,12);
    let toc_off=puppy_br_u64(data,16);
    if ver!=1 || count<=0 || count>1024 || toc_off<32 || toc_off+count*32>len {
        return cg_fail("Corrupt binary PCAD container");
    }
    let out=m_buffer();
    m_text(out,"PCAD Binary Container v");m_text(out,m_int(ver));
    m_text(out," (");m_text(out,m_int(len));m_text(out," bytes, ");
    m_text(out,m_int(count));m_text(out," chunks)\n");
    let meta=puppy_bin_find_chunk(data,len,"META");
    if meta && load64(meta+8)>=24 {
        let mp=load64(meta);let ml=load64(meta+8);
        let sk=puppy_br_u32(mp,0);let rev=puppy_br_u64(mp,4);let ic=puppy_br_u32(mp,12);
        let ulen=puppy_br_u32(mp,16);let off=20;
        let units="mm";
        if off+ulen<=ml {units=m_slice(mp+off,ulen);off=off+ulen;}
        let name="";
        if off+4<=ml {
            let nlen=puppy_br_u32(mp,off);off=off+4;
            if off+nlen<=ml {name=m_slice(mp+off,nlen);}
        }
        m_text(out,"  schema: ");if sk==1 {m_text(out,"studio-v1");}else {m_text(out,"puppycad-v4");}
        m_text(out,", revision: ");m_text(out,m_int(rev));
        m_text(out,", items: ");m_text(out,m_int(ic));
        m_text(out,", units: ");m_text(out,units);
        if m_len(name) {m_text(out,", active: ");m_text(out,name);}
        m_text(out,"\n");
    }
    let i=0;while i<count {
        let e=toc_off+i*32;
        let tag=m_slice(data+e,4);
        let cv=puppy_br_u32(data,e+4);
        let coff=puppy_br_u64(data,e+8);
        let clen=puppy_br_u64(data,e+16);
        let crc=puppy_br_u32(data,e+24);
        let ok="ok";
        if coff<32 || coff+24+clen>toc_off || puppy_crc32(data+coff+24,clen)!=crc {ok="BAD_CRC";}
        m_text(out,"  [");m_text(out,tag);m_text(out," v");m_text(out,m_int(cv));
        m_text(out,"] offset=");m_text(out,m_int(coff));
        m_text(out," len=");m_text(out,m_int(clen));
        m_text(out," crc=");m_text(out,m_int(crc));
        m_text(out," (");m_text(out,ok);m_text(out,")\n");
        i=i+1;
    }
    return m_data(out);
}

// Snapshot raw bytes (binary-safe, preserves embedded NUL bytes).
fn puppy_disk_snapshot(bytes,size) {
    let snap=alloc(size+25);
    m_assert(snap>0,"Cannot allocate disk snapshot");
    store64(snap,0);store64(snap+8,0);store64(snap+16,size);
    if size {m_copy(snap+24,bytes,size);}
    store8(snap+24+size,0);
    return snap;
}
fn puppy_disk_matches(path) {
    if !puppy_disk {return 1;}
    let cur=puppy_read_bytes(path);
    if !cur {return 0;}
    return puppy_bytes_eq(load64(cur),load64(cur+8),puppy_disk+24,load64(puppy_disk+16));
}
