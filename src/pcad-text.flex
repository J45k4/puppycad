// PCAD text IR v1. Keep document order (including feature order), exact
// decimal tokens and unknown fields. Neither pool indices nor caches belong here.
fn puppy_text_key_char(c,first) {
    return (c>=65 && c<=90) || (c>=97 && c<=122) || c==95 || (!first && ((c>=48 && c<=57) || c==45));
}
fn puppy_text_number(node) {return j_kind(node)==1 || j_kind(node)==6;}
fn puppy_text_record(key,node) {
    return (m_eq(key,"id") || m_eq(key,"name")) && (j_kind(node)==2 || puppy_text_number(node));
}
fn puppy_text_key(line,key) {
    let n=0;
    while puppy_text_key_char(load8(key+n),n==0) {n=n+1;}
    if !n || load8(key+n) {m_escape(line,key,1);}
    else {m_append(line,key,n);}
    m_text(line," = ");
    return 1;
}

// A document can be larger than the SDK's 8 MiB response buffer once
// indented. Reuse a single JSON line buffer and grow the file separately.
fn puppy_text_emit(out,line,depth) {
    let n=load64(line+8);let need=load64(out+8)+depth*2+n+1;
    // Let the caller retry an oversized document with compact mesh rows.
    if need>=PUPPY_FILE_LIMIT {return 0;}
    if need>=8388608 && load64(out+16)<PUPPY_FILE_LIMIT {m_reserve_cad_file(out,PUPPY_FILE_LIMIT);}
    m_append(out,"                                                                ",depth*2);
    m_append(out,m_data(line),n);m_text(out,"\n");store64(line+8,0);
    return 1;
}

// Use a structural rule, independent of printed width. A coordinate edit
// cannot reflow its parents. Keep imported triangle indices in triples.
fn puppy_text_inline(node) {
    let kind=j_kind(node);
    if kind!=3 && kind!=4 {return 1;}
    let c=load64(node+16);
    if !c {return 1;}
    let n=0;
    while c {
        if !puppy_text_number(c) {return 0;}
        if kind==4 {
            let key=load64(c+32);
            if !m_eq(key,"x") && !m_eq(key,"y") && !m_eq(key,"z") && !m_eq(key,"w") {return 0;}
        }
        n=n+1;if n>12 {return 0;}
        c=load64(c+24);
    }
    return 1;
}
fn puppy_text_write(out,line,node,depth,compact) {
    if depth>=32 && load64(node+16) {return cg_fail("PCAD text IR nesting limit exceeded");}
    let object=j_kind(node)==4;
    let c=load64(node+16);
    if object {
        if depth && !load64(node+32) && c && puppy_text_record(load64(c+32),c) {
            m_text(line,load64(c+32));m_text(line," ");j_write(line,c);m_text(line," ");
            c=load64(c+24);
        }
        m_text(line,"{");
    }else {m_text(line,"[");}
    if !puppy_text_emit(out,line,depth) {return 0;}
    let width=12;if m_eq(load64(node+32),"triangles") {width=3;}
    let indent=depth+1;
    if compact==2 {indent=1;}
    let mesh=compact && object && m_eq(j_string(node,"type"),"faceted");
    while c {
        if object {puppy_text_key(line,load64(c+32));}
        if puppy_text_inline(c) {
            if depth>=31 && (j_kind(c)==3 || j_kind(c)==4) && load64(c+16) {return cg_fail("PCAD text IR nesting limit exceeded");}
            j_write(line,c);
            if !object && puppy_text_number(c) {
                let count=1;
                while count<width && puppy_text_number(load64(c+24)) {
                    c=load64(c+24);m_text(line," ");j_write(line,c);count=count+1;
                }
            }
            if !puppy_text_emit(out,line,indent) {return 0;}
        }else {
            let mode=compact!=0;
            if mesh && j_kind(c)==3 && (m_eq(load64(c+32),"vertices") || m_eq(load64(c+32),"triangles")) {mode=2;}
            if !puppy_text_write(out,line,c,depth+1,mode) {return 0;}
        }
        c=load64(c+24);
    }
    if object {m_text(line,"}");}else {m_text(line,"]");}
    return puppy_text_emit(out,line,depth);
}
fn puppy_text_encode(doc) {
    if j_kind(doc)!=4 {return cg_fail("Expected a PCAD document object");}
    let out=m_buffer();let line=m_buffer();
    m_text(line,"pcad-ir 1 ");
    if !puppy_text_write(out,line,doc,0,0) {
        if cg_error {return 0;}
        // Keep ordinary files byte-stable. At XL scale the indentation of
        // hundreds of thousands of triples can exceed the remaining budget.
        // Reuse both allocations. No number, index or row boundary changes.
        store64(out+8,0);store64(line+8,0);
        m_text(line,"pcad-ir 1 ");
        if !puppy_text_write(out,line,doc,0,1) {
            if cg_error {return 0;}
            return cg_fail("PCAD text IR exceeds the 32 MiB file limit");
        }
    }
    return out;
}

fn puppy_is_text_ir(data,len) {
    let pos=0;
    while pos<len && (load8(data+pos)==32 || load8(data+pos)==9 || load8(data+pos)==13 || load8(data+pos)==10) {pos=pos+1;}
    return len-pos>=7 && m_eq(m_slice(data+pos,7),"pcad-ir");
}
fn puppy_text_error(line,why) {
    return cg_fail(m_cat("PCAD text IR line ",m_cat(m_int(line),m_cat(": ",why))));
}

// j_pos..j_size is bounded to one physical line. Use the same JSON parser
// as IR01 for escaped strings, precise numbers, vectors and other literals.
fn puppy_text_read_entry(parent,depth,line) {
    let object=j_kind(parent)==4;let key=0;
    if depth>=32 {return puppy_text_error(line,"Nesting limit exceeded");}
    if object {
        if load8(j_source+j_pos)==34 {key=j_parse_string();}
        else {
            let start=j_pos;
            while j_pos<j_size && puppy_text_key_char(load8(j_source+j_pos),j_pos==start) {j_pos=j_pos+1;}
            if start==j_pos {return puppy_text_error(line,"Expected a field name");}
            key=m_slice(j_source+start,j_pos-start);
        }
        j_ws();
        if j_error || j_pos>=j_size || load8(j_source+j_pos)!=61 {return puppy_text_error(line,"Expected field = value");}
        if j_get(parent,key) {return puppy_text_error(line,m_cat("Duplicate field ",key));}
        j_pos=j_pos+1;j_ws();
    }
    if j_pos>=j_size {return puppy_text_error(line,"Missing value");}
    let c=load8(j_source+j_pos);
    if !object && (c==105 || c==110) && load8(j_source+j_size-1)==123 {
        let start=j_pos;
        while j_pos<j_size && puppy_text_key_char(load8(j_source+j_pos),j_pos==start) {j_pos=j_pos+1;}
        let tag=m_slice(j_source+start,j_pos-start);
        if j_pos>=j_size || load8(j_source+j_pos)>32 {return puppy_text_error(line,"Expected a record label");}
        let label=j_parse_value(depth+2);j_ws();
        if j_error || j_pos+1!=j_size || !puppy_text_record(tag,label) {return puppy_text_error(line,"Invalid id or name record");}
        let row=j_object();j_add(row,tag,label);j_add(parent,0,row);return row;
    }
    if j_pos+1==j_size && (c==123 || c==91) {
        let child=0;
        if c==123 {child=j_object();}else {child=j_array();}
        j_add(parent,key,child);return child;
    }
    let value=j_parse_value(depth+1);
    if j_error || !value {return puppy_text_error(line,"Invalid JSON value");}
    j_add(parent,key,value);
    while j_pos<j_size {
        let before=j_pos;j_ws();
        if j_pos==j_size {return parent;}
        if object || j_pos==before || !puppy_text_number(value) {return puppy_text_error(line,"Unexpected text after value");}
        value=j_parse_value(depth+1);
        if j_error || !puppy_text_number(value) {return puppy_text_error(line,"Expected an array of numbers");}
        j_add(parent,0,value);
    }
    return parent;
}

fn puppy_text_decode(data,len) {
    let stack=m_take(33*8);let depth=0;let cursor=0;let line=0;let doc=0;
    j_source=data;j_error=0;
    while cursor<len {
        line=line+1;j_pos=cursor;
        while cursor<len && load8(data+cursor)!=10 {
            if !load8(data+cursor) {return puppy_text_error(line,"Unexpected NUL byte");}
            cursor=cursor+1;
        }
        j_size=cursor;cursor=cursor+1;j_ws();
        while j_size>j_pos && (load8(data+j_size-1)==32 || load8(data+j_size-1)==9 || load8(data+j_size-1)==13) {j_size=j_size-1;}
        if j_pos<j_size {
            let c=load8(data+j_pos);
            if (c==60 || c==61 || c==62 || c==124) && j_size-j_pos>=7 {
                let marker=m_slice(data+j_pos,7);
                if m_eq(marker,"<<<<<<<") || m_eq(marker,"=======") || m_eq(marker,">>>>>>>") || m_eq(marker,"|||||||") {
                    return puppy_text_error(line,"Unresolved Git merge conflict");
                }
            }
            if !doc {
                if j_size-j_pos!=11 || !m_eq(m_slice(data+j_pos,11),"pcad-ir 1 {") {return puppy_text_error(line,"Expected pcad-ir 1 {");}
                doc=j_object();store64(stack,doc);
            }else if depth<0 {return puppy_text_error(line,"Unexpected text after document");}
            else {
                let parent=load64(stack+depth*8);
                if c==125 || c==93 {
                    if j_pos+1!=j_size || (c==125)!=(j_kind(parent)==4) {return puppy_text_error(line,"Mismatched closing delimiter");}
                    depth=depth-1;
                }else {
                    let child=puppy_text_read_entry(parent,depth,line);
                    if !child {return 0;}
                    if child!=parent {depth=depth+1;store64(stack+depth*8,child);}
                }
            }
        }
    }
    if !doc {return puppy_text_error(1,"Missing pcad-ir header");}
    if depth>=0 {return puppy_text_error(line+1,"Unclosed block at end of file");}
    return doc;
}
