// Native Flexscript HTTP/1.1 + FlexDB server for PuppyCAD Web.
import "db/flexdb.flex";
import "http/model.flex";

fn srv_len(s) {let n=0;while load8(s+n) {n=n+1;}return n;}

fn srv_eq(a,b) {
    let i=0;while load8(a+i) && load8(a+i)==load8(b+i) {i=i+1;}
    return load8(a+i)==load8(b+i);
}

fn srv_starts_with(s,prefix) {
    let i=0;
    while load8(prefix+i) {
        if load8(s+i)!=load8(prefix+i) {return 0;}
        i=i+1;
    }
    return 1;
}

fn srv_lower(c) {if c>=65 && c<=90 {return c+32;}return c;}

fn srv_ci_starts_with(s,len,prefix) {
    let i=0;
    while load8(prefix+i) {
        if i>=len || srv_lower(load8(s+i))!=srv_lower(load8(prefix+i)) {return 0;}
        i=i+1;
    }
    return 1;
}

fn srv_copy(dst,src,n) {
    let i=0;while i<=n-8 {store64(dst+i,load64(src+i));i=i+8;}
    while i<n {store8(dst+i,load8(src+i));i=i+1;}
    return dst;
}

fn srv_buf_new(cap) {
    if cap<256 {cap=256;}
    let b=alloc(24);if b<=0 {return 0;}
    let data=alloc(cap);if data<=0 {syscall(11,b,24,0,0,0,0);return 0;}
    store64(b,data);store64(b+8,0);store64(b+16,cap);
    store8(data,0);
    return b;
}

fn srv_buf_free(b) {
    if !b {return 0;}
    let data=load64(b);let cap=load64(b+16);
    if data && cap>0 {syscall(11,data,cap,0,0,0,0);}
    syscall(11,b,24,0,0,0,0);
    return 0;
}

fn srv_buf_reserve(b,need) {
    let cap=load64(b+16);
    if need+1<=cap {return 1;}
    let next_cap=cap*2;
    while next_cap<need+1 {next_cap=next_cap*2;}
    let next=alloc(next_cap);if next<=0 {return 0;}
    let used=load64(b+8);
    if used>0 {srv_copy(next,load64(b),used);}
    store8(next+used,0);
    syscall(11,load64(b),cap,0,0,0,0);
    store64(b,next);store64(b+16,next_cap);
    return 1;
}

fn srv_buf_append(b,ptr,n) {
    let used=load64(b+8);
    if !srv_buf_reserve(b,used+n) {return 0;}
    if n>0 {srv_copy(load64(b)+used,ptr,n);}
    store64(b+8,used+n);
    store8(load64(b)+used+n,0);
    return 1;
}

fn srv_buf_text(b,s) {return srv_buf_append(b,s,srv_len(s));}

fn srv_buf_int(b,v) {
    let tmp=alloc(32);if tmp<=0 {return 0;}
    let neg=0;if v<0 {neg=1;v=-v;}
    let i=30;store8(tmp+31,0);
    if v==0 {store8(tmp+i,48);i=i-1;}
    while v>0 {store8(tmp+i,48+(v%10));v=v/10;i=i-1;}
    if neg {store8(tmp+i,45);i=i-1;}
    let start=tmp+i+1;let len=30-i;
    let ok=srv_buf_append(b,start,len);
    syscall(11,tmp,32,0,0,0,0);
    return ok;
}

fn srv_buf_json_str(b,s,n) {
    srv_buf_text(b,"\"");
    let i=0;
    while i<n {
        let c=load8(s+i);
        if c==34 {srv_buf_text(b,"\\\"");}
        else if c==92 {srv_buf_text(b,"\\\\");}
        else if c==10 {srv_buf_text(b,"\\n");}
        else if c==13 {srv_buf_text(b,"\\r");}
        else if c==9 {srv_buf_text(b,"\\t");}
        else if c>=32 {srv_buf_append(b,s+i,1);}
        i=i+1;
    }
    return srv_buf_text(b,"\"");
}

fn srv_now_ms() {
    let ts=alloc(16);if ts<=0 {return 0;}
    let ms=0;
    if syscall(228,0,ts,0,0,0,0)==0 {
        ms=load64(ts)*1000+load64(ts+8)/1000000;
    }
    syscall(11,ts,16,0,0,0,0);
    return ms;
}

fn srv_parse_int(s,n) {
    let v=0;let i=0;
    while i<n {
        let c=load8(s+i);
        if c<48 || c>57 {return -1;}
        v=v*10+(c-48);
        i=i+1;
    }
    return v;
}

fn srv_slug_valid(s,n) {
    if n<1 || n>96 {return 0;}
    let i=0;
    while i<n {
        let c=load8(s+i);
        let ok=(c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) || c==45 || c==95 || c==46;
        if !ok {return 0;}
        i=i+1;
    }
    if n==1 && load8(s)==46 {return 0;}
    if n>=2 && load8(s)==46 && load8(s+1)==46 {return 0;}
    return 1;
}

fn srv_hex_val(c) {
    if c>=48 && c<=57 {return c-48;}
    if c>=65 && c<=70 {return c-55;}
    if c>=97 && c<=102 {return c-87;}
    return -1;
}

fn srv_url_decode(src,n,out) {
    let i=0;let j=0;
    while i<n {
        let c=load8(src+i);
        if c==43 {store8(out+j,32);j=j+1;i=i+1;}
        else if c==37 && i+2<n {
            let a=srv_hex_val(load8(src+i+1));
            let b=srv_hex_val(load8(src+i+2));
            if a>=0 && b>=0 {store8(out+j,(a<<4)|b);j=j+1;i=i+3;}
            else {store8(out+j,c);j=j+1;i=i+1;}
        }else {store8(out+j,c);j=j+1;i=i+1;}
    }
    store8(out+j,0);
    return j;
}

fn srv_ends_with(s,n,suffix) {
    let sl=srv_len(suffix);
    if n<sl {return 0;}
    let i=0;
    while i<sl {
        if srv_lower(load8(s+n-sl+i))!=srv_lower(load8(suffix+i)) {return 0;}
        i=i+1;
    }
    return 1;
}

fn srv_mime_type(path) {
    let n=srv_len(path);
    if srv_ends_with(path,n,".html") {return "text/html; charset=utf-8";}
    if srv_ends_with(path,n,".js") {return "application/javascript; charset=utf-8";}
    if srv_ends_with(path,n,".css") {return "text/css; charset=utf-8";}
    if srv_ends_with(path,n,".wasm") {return "application/wasm";}
    if srv_ends_with(path,n,".json") {return "application/json; charset=utf-8";}
    if srv_ends_with(path,n,".svg") {return "image/svg+xml";}
    if srv_ends_with(path,n,".png") {return "image/png";}
    return "application/octet-stream";
}

fn srv_send_response(fd,status,ctype,extra_headers,body,body_len,deadline) {
    let hdr=srv_buf_new(512);if !hdr {return 0;}
    srv_buf_text(hdr,"HTTP/1.1 ");
    srv_buf_text(hdr,status);
    srv_buf_text(hdr,"\r\nContent-Type: ");
    srv_buf_text(hdr,ctype);
    srv_buf_text(hdr,"\r\nContent-Length: ");
    srv_buf_int(hdr,body_len);
    srv_buf_text(hdr,"\r\nAccess-Control-Allow-Origin: *\r\nAccess-Control-Allow-Methods: GET, PUT, POST, DELETE, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type, X-Project-Name\r\nCache-Control: no-store\r\nConnection: close\r\n");
    if extra_headers {srv_buf_text(hdr,extra_headers);}
    srv_buf_text(hdr,"\r\n");
    let ok=tcp_write(fd,load64(hdr),load64(hdr+8),deadline);
    srv_buf_free(hdr);
    if ok && body_len>0 {
        ok=tcp_write(fd,body,body_len,deadline);
    }
    return ok;
}

fn srv_send_json(fd,status,json_ptr,json_len,deadline) {
    return srv_send_response(fd,status,"application/json; charset=utf-8",0,json_ptr,json_len,deadline);
}

fn srv_send_error(fd,status,msg,deadline) {
    let b=srv_buf_new(256);if !b {return 0;}
    srv_buf_text(b,"{\"ok\":false,\"error\":");
    srv_buf_json_str(b,msg,srv_len(msg));
    srv_buf_text(b,"}");
    let ok=srv_send_json(fd,status,load64(b),load64(b+8),deadline);
    srv_buf_free(b);
    return ok;
}

fn srv_ensure_projects_table(db) {
    let t=flexdb_table(db,"projects");
    if t {return t;}
    if !flexdb_begin(db) {return 0;}
    let schema=flexdb_schema(db);
    flexdb_column(db,schema,"slug",2,0);
    flexdb_column(db,schema,"name",2,0);
    flexdb_column(db,schema,"updated_at",1,0);
    flexdb_column(db,schema,"size_bytes",1,0);
    flexdb_column(db,schema,"data",3,0);
    t=flexdb_create(db,"projects",schema);
    if !t || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    return t;
}

fn srv_find_rowid(db,table,slug) {
    let q=flexdb_query(db);if !q {return 0;}
    let res=flexdb_where(q,flexdb_scan(q,table),0,flexdb_eq(),flexdb_text(q,slug));
    let rowid=0;
    if res && flexdb_count(res)>0 {
        rowid=flexdb_rowid(flexdb_at(res,0));
    }
    flexdb_query_close(q);
    return rowid;
}

fn srv_upsert_project(db,table,slug,name,data_ptr,data_len) {
    let existing=srv_find_rowid(db,table,slug);
    let now=srv_now_ms();
    if !flexdb_begin(db) {return 0;}
    let v=flexdb_values(db);
    flexdb_add(db,v,flexdb_text(db,slug));
    flexdb_add(db,v,flexdb_text(db,name));
    flexdb_add(db,v,flexdb_int(db,now));
    flexdb_add(db,v,flexdb_int(db,data_len));
    let blob=flexdb_blob(db,data_ptr,data_len);
    if !blob {flexdb_rollback(db);return 0;}
    flexdb_add(db,v,blob);
    let ok=0;
    if existing>0 {ok=flexdb_update(table,existing,v);}
    else {ok=flexdb_insert(table,v)!=0;}
    if !ok || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    return now;
}

fn srv_delete_project(db,table,slug) {
    let existing=srv_find_rowid(db,table,slug);
    if existing<=0 {return 0;}
    if !flexdb_begin(db) {return -1;}
    if !flexdb_delete(table,existing) || !flexdb_commit(db) {flexdb_rollback(db);return -1;}
    return 1;
}

fn srv_handle_list_projects(fd,db,table,deadline) {
    let q=flexdb_query(db);if !q {return srv_send_error(fd,"500 Internal Server Error","Query init failed",deadline);}
    let res=flexdb_scan(q,table);
    if !res {flexdb_query_close(q);return srv_send_error(fd,"500 Internal Server Error","Scan failed",deadline);}
    let b=srv_buf_new(1024);
    srv_buf_text(b,"[");
    let count=flexdb_count(res);let i=0;
    while i<count {
        let row=flexdb_at(res,i);
        let slug=flexdb_cell(row,0);
        let name=flexdb_cell(row,1);
        let updated=flexdb_cell(row,2);
        let sz=flexdb_cell(row,3);
        if i>0 {srv_buf_text(b,",");}
        srv_buf_text(b,"{\"id\":");
        srv_buf_json_str(b,load64(slug+8),flexdb_bytes(slug));
        srv_buf_text(b,",\"name\":");
        srv_buf_json_str(b,load64(name+8),flexdb_bytes(name));
        srv_buf_text(b,",\"updatedAt\":");
        srv_buf_int(b,flexdb_word(updated));
        srv_buf_text(b,",\"sizeBytes\":");
        srv_buf_int(b,flexdb_word(sz));
        srv_buf_text(b,"}");
        i=i+1;
    }
    srv_buf_text(b,"]");
    flexdb_query_close(q);
    let ok=srv_send_json(fd,"200 OK",load64(b),load64(b+8),deadline);
    srv_buf_free(b);
    return ok;
}

fn srv_handle_get_project(fd,db,table,slug,deadline) {
    let q=flexdb_query(db);if !q {return srv_send_error(fd,"500 Internal Server Error","Query init failed",deadline);}
    let res=flexdb_where(q,flexdb_scan(q,table),0,flexdb_eq(),flexdb_text(q,slug));
    if !res || flexdb_count(res)==0 {
        flexdb_query_close(q);
        return srv_send_error(fd,"404 Not Found","Project not found",deadline);
    }
    let row=flexdb_at(res,0);
    let name_cell=flexdb_cell(row,1);
    let blob_cell=flexdb_cell(row,4);
    let sz=flexdb_bytes(blob_cell);
    let data_buf=alloc(sz+1);
    if data_buf<=0 {flexdb_query_close(q);return srv_send_error(fd,"500 Internal Server Error","Out of memory",deadline);}
    let got=flexdb_blob_read(blob_cell,0,data_buf,sz);
    let hdr=srv_buf_new(256);
    srv_buf_text(hdr,"X-Project-Name: ");
    srv_buf_append(hdr,load64(name_cell+8),flexdb_bytes(name_cell));
    srv_buf_text(hdr,"\r\n");
    flexdb_query_close(q);
    let ok=0;
    if got==sz {ok=srv_send_response(fd,"200 OK","application/octet-stream",load64(hdr),data_buf,sz,deadline);}
    else {ok=srv_send_error(fd,"500 Internal Server Error","Blob read failed",deadline);}
    srv_buf_free(hdr);
    syscall(11,data_buf,sz+1,0,0,0,0);
    return ok;
}

fn srv_handle_static(fd,web_dir,url_path,deadline) {
    let rel=url_path;
    if srv_eq(url_path,"/") {rel="/index.html";}
    let i=0;
    while load8(rel+i) {
        if load8(rel+i)==46 && load8(rel+i+1)==46 {
            return srv_send_error(fd,"403 Forbidden","Invalid path",deadline);
        }
        i=i+1;
    }
    let full=srv_buf_new(512);
    srv_buf_text(full,web_dir);
    srv_buf_text(full,rel);
    let file_fd=syscall(2,load64(full),0x80000,0,0,0,0);
    let ctype=srv_mime_type(load64(full));
    srv_buf_free(full);
    if file_fd<0 {return srv_send_error(fd,"404 Not Found","File not found",deadline);}
    let st=alloc(144);
    let size=0;
    if syscall(5,file_fd,st,0,0,0,0)==0 {size=load64(st+48);}
    syscall(11,st,144,0,0,0,0);
    let buf=alloc(size+1);
    if buf<=0 {syscall(3,file_fd,0,0,0,0,0);return srv_send_error(fd,"500 Internal Server Error","Out of memory",deadline);}
    let at=0;let ok=1;
    while ok && at<size {
        let n=syscall(0,file_fd,buf+at,size-at,0,0,0);
        if n>0 {at=at+n;}
        else if n==-4 {}
        else {ok=0;}
    }
    syscall(3,file_fd,0,0,0,0,0);
    if !ok {syscall(11,buf,size+1,0,0,0,0);return srv_send_error(fd,"500 Internal Server Error","File read failed",deadline);}
    let sent=srv_send_response(fd,"200 OK",ctype,0,buf,at,deadline);
    syscall(11,buf,size+1,0,0,0,0);
    return sent;
}

fn srv_find_header_end(p,n) {
    let i=0;
    while i+3<n {
        if load8(p+i)==13 && load8(p+i+1)==10 && load8(p+i+2)==13 && load8(p+i+3)==10 {return i;}
        i=i+1;
    }
    return -1;
}

fn srv_extract_header(hdr,hdr_len,key,out_buf) {
    let pos=0;
    while pos<hdr_len {
        let line_end=pos;
        while line_end<hdr_len && load8(hdr+line_end)!=13 && load8(hdr+line_end)!=10 {line_end=line_end+1;}
        let line_len=line_end-pos;
        let klen=srv_len(key);
        if line_len>klen && srv_ci_starts_with(hdr+pos,line_len,key) && load8(hdr+pos+klen)==58 {
            let vstart=pos+klen+1;
            while vstart<line_end && (load8(hdr+vstart)==32 || load8(hdr+vstart)==9) {vstart=vstart+1;}
            let vend=line_end;
            while vend>vstart && (load8(hdr+vend-1)==32 || load8(hdr+vend-1)==9) {vend=vend-1;}
            srv_buf_append(out_buf,hdr+vstart,vend-vstart);
            return 1;
        }
        pos=line_end+1;
        if pos<hdr_len && load8(hdr+pos)==10 {pos=pos+1;}
    }
    return 0;
}

fn srv_extract_query_name(query,query_len,out_buf) {
    let pos=0;
    while pos<query_len {
        let amp=pos;
        while amp<query_len && load8(query+amp)!=38 {amp=amp+1;}
        if amp-pos>5 && srv_starts_with(query+pos,"name=") {
            let decoded=alloc(amp-pos);
            let dlen=srv_url_decode(query+pos+5,amp-pos-5,decoded);
            srv_buf_append(out_buf,decoded,dlen);
            syscall(11,decoded,amp-pos,0,0,0,0);
            return 1;
        }
        pos=amp+1;
    }
    return 0;
}

fn srv_handle_client(fd,db,table,web_dir) {
    let deadline=net_now()+30000;
    let req=srv_buf_new(8192);
    let scratch=alloc(65536);
    if !req || scratch<=0 {
        if req {srv_buf_free(req);}
        if scratch>0 {syscall(11,scratch,65536,0,0,0,0);}
        return 0;
    }
    let hdr_end=-1;
    while hdr_end<0 && load64(req+8)<65536 {
        let n=tcp_read(fd,scratch,65536,deadline);
        if n<=0 {srv_buf_free(req);syscall(11,scratch,65536,0,0,0,0);return 0;}
        srv_buf_append(req,scratch,n);
        hdr_end=srv_find_header_end(load64(req),load64(req+8));
    }
    if hdr_end<0 {
        srv_send_error(fd,"400 Bad Request","Malformed HTTP headers",deadline);
        srv_buf_free(req);syscall(11,scratch,65536,0,0,0,0);return 0;
    }
    let body_start=hdr_end+4;
    let hdr_ptr=load64(req);

    // Parse Content-Length
    let cl_buf=srv_buf_new(64);
    let content_len=0;
    if srv_extract_header(hdr_ptr,hdr_end,"Content-Length",cl_buf) {
        content_len=srv_parse_int(load64(cl_buf),load64(cl_buf+8));
        if content_len<0 || content_len>33554432 {
            srv_buf_free(cl_buf);
            srv_send_error(fd,"413 Payload Too Large","Payload exceeds 32 MiB limit",deadline);
            srv_buf_free(req);syscall(11,scratch,65536,0,0,0,0);return 0;
        }
    }
    srv_buf_free(cl_buf);

    while load64(req+8)-body_start<content_len {
        let need=content_len-(load64(req+8)-body_start);
        if need>65536 {need=65536;}
        let n=tcp_read(fd,scratch,need,deadline);
        if n<=0 {srv_buf_free(req);syscall(11,scratch,65536,0,0,0,0);return 0;}
        srv_buf_append(req,scratch,n);
    }
    syscall(11,scratch,65536,0,0,0,0);

    hdr_ptr=load64(req);
    let body_ptr=hdr_ptr+body_start;

    // Parse request line: METHOD SP TARGET SP ...
    let line_end=0;
    while line_end<hdr_end && load8(hdr_ptr+line_end)!=13 && load8(hdr_ptr+line_end)!=10 {line_end=line_end+1;}
    let sp1=0;
    while sp1<line_end && load8(hdr_ptr+sp1)!=32 {sp1=sp1+1;}
    let sp2=sp1+1;
    while sp2<line_end && load8(hdr_ptr+sp2)!=32 {sp2=sp2+1;}
    if sp1==0 || sp1>=line_end || sp2<=sp1+1 {
        srv_send_error(fd,"400 Bad Request","Invalid request line",deadline);
        srv_buf_free(req);return 0;
    }

    let method=srv_buf_new(16);srv_buf_append(method,hdr_ptr,sp1);
    let target_len=sp2-(sp1+1);
    let qmark=0;
    while qmark<target_len && load8(hdr_ptr+sp1+1+qmark)!=63 {qmark=qmark+1;}
    let path=srv_buf_new(256);srv_buf_append(path,hdr_ptr+sp1+1,qmark);
    let query_ptr=hdr_ptr+sp1+1+qmark+1;
    let query_len=0;if qmark<target_len {query_len=target_len-qmark-1;}

    let m_str=load64(method);let p_str=load64(path);let p_len=load64(path+8);

    if srv_eq(m_str,"OPTIONS") {
        srv_send_response(fd,"204 No Content","text/plain",0,"",0,deadline);
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/api/health") {
        let msg="{\"ok\":true,\"storage\":\"flexdb\"}";
        srv_send_json(fd,"200 OK",msg,srv_len(msg),deadline);
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/api/projects") {
        srv_handle_list_projects(fd,db,table,deadline);
    }else if srv_starts_with(p_str,"/api/projects/") {
        let slug=p_str+14;let slug_len=p_len-14;
        if !srv_slug_valid(slug,slug_len) {
            srv_send_error(fd,"400 Bad Request","Invalid project id",deadline);
        }else if srv_eq(m_str,"GET") {
            srv_handle_get_project(fd,db,table,slug,deadline);
        }else if srv_eq(m_str,"PUT") || srv_eq(m_str,"POST") {
            let name_buf=srv_buf_new(128);
            if !srv_extract_query_name(query_ptr,query_len,name_buf) {
                srv_extract_header(hdr_ptr,hdr_end,"X-Project-Name",name_buf);
            }
            if load64(name_buf+8)==0 {
                srv_buf_append(name_buf,slug,slug_len);
                srv_buf_text(name_buf,".pcad");
            }
            let updated=srv_upsert_project(db,table,slug,load64(name_buf),body_ptr,content_len);
            if !updated {
                srv_send_error(fd,"500 Internal Server Error",flexdb_error(db),deadline);
            }else {
                let resp=srv_buf_new(256);
                srv_buf_text(resp,"{\"ok\":true,\"id\":");
                srv_buf_json_str(resp,slug,slug_len);
                srv_buf_text(resp,",\"name\":");
                srv_buf_json_str(resp,load64(name_buf),load64(name_buf+8));
                srv_buf_text(resp,",\"updatedAt\":");srv_buf_int(resp,updated);
                srv_buf_text(resp,",\"sizeBytes\":");srv_buf_int(resp,content_len);
                srv_buf_text(resp,"}");
                srv_send_json(fd,"200 OK",load64(resp),load64(resp+8),deadline);
                srv_buf_free(resp);
            }
            srv_buf_free(name_buf);
        }else if srv_eq(m_str,"DELETE") {
            let del=srv_delete_project(db,table,slug);
            if del==0 {srv_send_error(fd,"404 Not Found","Project not found",deadline);}
            else if del<0 {srv_send_error(fd,"500 Internal Server Error",flexdb_error(db),deadline);}
            else {
                let msg="{\"ok\":true}";
                srv_send_json(fd,"200 OK",msg,srv_len(msg),deadline);
            }
        }else {
            srv_send_error(fd,"405 Method Not Allowed","Method not allowed",deadline);
        }
    }else if srv_eq(m_str,"GET") {
        srv_handle_static(fd,web_dir,p_str,deadline);
    }else {
        srv_send_error(fd,"404 Not Found","Not found",deadline);
    }

    srv_buf_free(method);
    srv_buf_free(path);
    srv_buf_free(req);
    return 1;
}

fn srv_seed_file(db,table,seed_path) {
    let fd=syscall(2,seed_path,0x80000,0,0,0,0);
    if fd<0 {return 0;}
    let st=alloc(144);let size=0;
    if syscall(5,fd,st,0,0,0,0)==0 {size=load64(st+48);}
    syscall(11,st,144,0,0,0,0);
    if size<=0 {syscall(3,fd,0,0,0,0,0);return 0;}
    let buf=alloc(size);
    let at=0;let reading=1;
    while reading && at<size {
        let n=syscall(0,fd,buf+at,size-at,0,0,0);
        if n>0 {at=at+n;}
        else if n!=-4 {reading=0;}
    }
    syscall(3,fd,0,0,0,0,0);
    let base=seed_path;let i=0;
    while load8(seed_path+i) {if load8(seed_path+i)==47 {base=seed_path+i+1;}i=i+1;}
    let slug_buf=srv_buf_new(64);
    i=0;
    while load8(base+i) && load64(slug_buf+8)<64 && load8(base+i)!=46 {
        let c=load8(base+i);
        if (c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) || c==45 || c==95 {
            srv_buf_append(slug_buf,base+i,1);
        }
        i=i+1;
    }
    if load64(slug_buf+8)==0 {srv_buf_text(slug_buf,"starter");}
    if !srv_find_rowid(db,table,load64(slug_buf)) {
        srv_upsert_project(db,table,load64(slug_buf),base,buf,at);
    }
    srv_buf_free(slug_buf);
    syscall(11,buf,size,0,0,0,0);
    return 1;
}

fn main(argc,argv) {
    let host="127.0.0.1";
    let port="8080";
    let db_path="workdir/puppycad.flexdb";
    let web_dir="workdir/flexscript/web";
    let seed_path=0;

    let i=1;
    while i+1<argc {
        let flag=load64(argv+i*8);let val=load64(argv+(i+1)*8);
        if srv_eq(flag,"--host") {host=val;}
        else if srv_eq(flag,"--port") {port=val;}
        else if srv_eq(flag,"--db") {db_path=val;}
        else if srv_eq(flag,"--web") {web_dir=val;}
        else if srv_eq(flag,"--seed") {seed_path=val;}
        i=i+2;
    }

    let db=open_flexdb(db_path);
    if !db {
        let err=flexdb_error(0);
        syscall(1,2,"FlexDB open failed: ",20,0,0,0);
        syscall(1,2,err,srv_len(err),0,0,0);
        syscall(1,2,"\n",1,0,0,0);
        return 1;
    }
    let table=srv_ensure_projects_table(db);
    if !table {
        syscall(1,2,"Failed to initialize FlexDB projects table\n",43,0,0,0);
        close_flexdb(db);
        return 1;
    }
    if seed_path {srv_seed_file(db,table,seed_path);}

    let listener=tcp_listen(host,port,64);
    if listener<0 {
        syscall(1,2,"Failed to listen on HTTP port\n",32,0,0,0);
        close_flexdb(db);
        return 1;
    }

    let banner=srv_buf_new(256);
    srv_buf_text(banner,"PuppyCAD FlexDB server listening on http://");
    srv_buf_text(banner,host);
    srv_buf_text(banner,":");
    srv_buf_text(banner,port);
    srv_buf_text(banner," (db=");
    srv_buf_text(banner,db_path);
    srv_buf_text(banner,")\n");
    syscall(1,1,load64(banner),load64(banner+8),0,0,0);
    srv_buf_free(banner);

    while 1 {
        let client=tcp_accept(listener,net_now()+60000);
        if client>=0 {
            srv_handle_client(client,db,table,web_dir);
            tcp_close(client);
        }
    }
    close_flexdb(db);
    return 0;
}
