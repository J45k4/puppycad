// Native Flexscript HTTP/1.1 + FlexDB server for PuppyCAD Web.
import "db/flexdb.flex";
import "http/transport.flex";
import "json/tree.flex";
import "verified.flex";
import "crypto.flex";
import "auth.flex";
import "mcp.flex";

global srv_sse=0;
global srv_peers=0;
global srv_activity=0;
global srv_activity_head=0;
global SRV_MAX_SLOTS=256;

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
    if cap<1 || cap>134217728 {return 0;}
    let next_cap=srv_buf_next_cap(cap,need,134217728);
    if !next_cap {return 0;}
    if next_cap==cap {return 1;}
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
    if !s || n<=0 || n>64 {return -1;}
    return srv_parse_uint_bounded(s,n,1000000000000000);
}

fn srv_slug_valid(s,n) {
    if !s || n<1 || n>96 {return 0;}
    return srv_slug_valid_checked(s,n);
}

fn srv_hex_val(c) {return srv_hex_val_checked(c);}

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

fn srv_append_cors_headers(hdr) {
    if srv_allowed_origin && load8(srv_allowed_origin) && !srv_eq(srv_allowed_origin,"*") {
        srv_buf_text(hdr,"\r\nAccess-Control-Allow-Origin: ");
        srv_buf_text(hdr,srv_allowed_origin);
        srv_buf_text(hdr,"\r\nAccess-Control-Allow-Credentials: true\r\nVary: Origin");
    }else {
        srv_buf_text(hdr,"\r\nAccess-Control-Allow-Origin: *");
    }
    srv_buf_text(hdr,"\r\nAccess-Control-Allow-Methods: GET, PUT, POST, DELETE, OPTIONS\r\nAccess-Control-Allow-Headers: Content-Type, Authorization, Mcp-Session-Id, If-Match, X-Expected-Revision, X-Project-Name, X-Author, X-Edit-Label, X-Client-Id, X-Project-Domain, X-Project-Summary, X-Project-Description, X-Project-Tags, X-Base-Rev\r\nAccess-Control-Expose-Headers: Mcp-Session-Id, X-Project-Name, X-Project-Revision, X-Project-Author, X-Edit-Label, X-Project-Domain, X-Project-Summary\r\nCache-Control: no-store\r\nConnection: close\r\n");
    return 1;
}

fn srv_send_response(fd,status,ctype,extra_headers,body,body_len,deadline) {
    let hdr=srv_buf_new(512);if !hdr {return 0;}
    srv_buf_text(hdr,"HTTP/1.1 ");
    srv_buf_text(hdr,status);
    srv_buf_text(hdr,"\r\nContent-Type: ");
    srv_buf_text(hdr,ctype);
    srv_buf_text(hdr,"\r\nContent-Length: ");
    srv_buf_int(hdr,body_len);
    srv_append_cors_headers(hdr);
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

fn srv_zero(ptr,n) {
    let i=0;while i<n {store8(ptr+i,0);i=i+1;}
    return ptr;
}

fn srv_set_cstr(dst,cap,src,slen) {
    if !dst || cap<=0 {return 0;}
    let n=slen;
    if n>=cap {n=cap-1;}
    if n>0 && src {srv_copy(dst,src,n);}
    store8(dst+n,0);
    return n;
}

fn srv_ci_contains(hay,hay_len,needle,needle_len) {
    if needle_len<=0 {return 1;}
    if hay_len<needle_len {return 0;}
    let i=0;
    while i<=hay_len-needle_len {
        let j=0;let ok=1;
        while j<needle_len && ok {
            if srv_lower(load8(hay+i+j))!=srv_lower(load8(needle+j)) {ok=0;}
            j=j+1;
        }
        if ok {return 1;}
        i=i+1;
    }
    return 0;
}

fn srv_send_nonblock(fd,ptr,len) {
    let sent=0;let tries=0;
    while sent<len {
        let n=syscall(44,fd,ptr+sent,len-sent,0x4000,0,0); // MSG_NOSIGNAL
        if n>0 {sent=sent+n;tries=0;}
        else if n==-4 || n==-11 {
            tries=tries+1;
            if tries>32 {return 0;}
        }else {return 0;}
    }
    return 1;
}

// --- In-memory Multiplayer Hub (256 SSE clients, 256 peers, 64 recent edits) ---

fn srv_hub_init() {
    srv_sse=alloc(SRV_MAX_SLOTS*256);if srv_sse<=0 {return 0;}
    srv_zero(srv_sse,SRV_MAX_SLOTS*256);
    srv_peers=alloc(SRV_MAX_SLOTS*320);if srv_peers<=0 {return 0;}
    srv_zero(srv_peers,SRV_MAX_SLOTS*320);
    srv_activity=alloc(64*256);if srv_activity<=0 {return 0;}
    srv_zero(srv_activity,64*256);
    srv_activity_head=0;
    return 1;
}

fn srv_peer_upsert(slug,cid,name,kind,color,view,action,sse_fd) {
    if !srv_peers || !slug || !load8(slug) {return 0;}
    let now=srv_now_ms();
    let match_idx=-1;let free_idx=-1;let i=0;
    while i<SRV_MAX_SLOTS {
        let p=srv_peers+i*320;
        if load64(p) {
            if srv_eq(p+24,slug) && ((cid && load8(cid) && srv_eq(p+120,cid)) || (sse_fd>=0 && load64(p+8)==sse_fd)) {
                match_idx=i;
            }
        }else if free_idx<0 {free_idx=i;}
        i=i+1;
    }
    let idx=match_idx;if idx<0 {idx=free_idx;}
    if idx<0 {idx=0;}
    let p=srv_peers+idx*320;
    if match_idx<0 {srv_zero(p,320);}
    store64(p,1);
    if sse_fd>=0 {store64(p+8,sse_fd);}else if match_idx<0 {store64(p+8,-1);}
    store64(p+16,now);
    srv_set_cstr(p+24,96,slug,srv_len(slug));
    if cid && load8(cid) {srv_set_cstr(p+120,48,cid,srv_len(cid));}
    else if !load8(p+120) {srv_set_cstr(p+120,48,"peer",4);}
    if name && load8(name) {srv_set_cstr(p+168,48,name,srv_len(name));}
    else if !load8(p+168) {srv_set_cstr(p+168,48,"Guest",5);}
    if kind && load8(kind) {srv_set_cstr(p+216,16,kind,srv_len(kind));}
    else if !load8(p+216) {srv_set_cstr(p+216,16,"browser",7);}
    if color && load8(color) {srv_set_cstr(p+232,16,color,srv_len(color));}
    else if !load8(p+232) {srv_set_cstr(p+232,16,"#4cd98c",7);}
    if view && load8(view) {srv_set_cstr(p+248,24,view,srv_len(view));}
    else if !load8(p+248) {srv_set_cstr(p+248,24,"3d",2);}
    if action && load8(action) {srv_set_cstr(p+272,48,action,srv_len(action));}
    return 1;
}

fn srv_peer_count_slug(slug,out_agents) {
    let tot=0;let ag=0;let i=0;
    while i<SRV_MAX_SLOTS {
        let p=srv_peers+i*320;
        if load64(p) && (!slug || srv_eq(p+24,slug)) {
            tot=tot+1;
            if srv_eq(p+216,"agent") {ag=ag+1;}
        }
        i=i+1;
    }
    if out_agents {store64(out_agents,ag);}
    return tot;
}

fn srv_append_peers_json(b,slug) {
    srv_buf_text(b,"[");
    let first=1;let i=0;
    while i<SRV_MAX_SLOTS {
        let p=srv_peers+i*320;
        if load64(p) && srv_eq(p+24,slug) {
            if !first {srv_buf_text(b,",");}
            first=0;
            srv_buf_text(b,"{\"clientId\":");srv_buf_json_str(b,p+120,srv_len(p+120));
            srv_buf_text(b,",\"name\":");srv_buf_json_str(b,p+168,srv_len(p+168));
            srv_buf_text(b,",\"kind\":");srv_buf_json_str(b,p+216,srv_len(p+216));
            srv_buf_text(b,",\"color\":");srv_buf_json_str(b,p+232,srv_len(p+232));
            srv_buf_text(b,",\"view\":");srv_buf_json_str(b,p+248,srv_len(p+248));
            srv_buf_text(b,",\"action\":");srv_buf_json_str(b,p+272,srv_len(p+272));
            srv_buf_text(b,",\"lastSeen\":");srv_buf_int(b,load64(p+16));
            srv_buf_text(b,"}");
        }
        i=i+1;
    }
    srv_buf_text(b,"]");
    return 1;
}

fn srv_activity_push(slug,rev,ts,author,label,cid) {
    if !srv_activity {return 0;}
    let slot=srv_activity_head%64;
    srv_activity_head=srv_activity_head+1;
    let a=srv_activity+slot*256;
    srv_zero(a,256);
    store64(a,rev);
    store64(a+8,ts);
    srv_set_cstr(a+16,96,slug,srv_len(slug));
    if author && load8(author) {srv_set_cstr(a+112,48,author,srv_len(author));}
    else {srv_set_cstr(a+112,48,"You",3);}
    if label && load8(label) {srv_set_cstr(a+160,64,label,srv_len(label));}
    else {srv_set_cstr(a+160,64,"Updated",7);}
    if cid && load8(cid) {srv_set_cstr(a+224,32,cid,srv_len(cid));}
    return 1;
}

fn srv_append_activity_json(b,slug) {
    srv_buf_text(b,"[");
    let count=srv_activity_head;if count>64 {count=64;}
    let shown=0;let k=0;
    while k<count && shown<12 {
        let idx=(srv_activity_head-1-k)%64;
        let a=srv_activity+idx*256;
        if srv_eq(a+16,slug) {
            if shown>0 {srv_buf_text(b,",");}
            shown=shown+1;
            srv_buf_text(b,"{\"revision\":");srv_buf_int(b,load64(a));
            srv_buf_text(b,",\"updatedAt\":");srv_buf_int(b,load64(a+8));
            srv_buf_text(b,",\"author\":");srv_buf_json_str(b,a+112,srv_len(a+112));
            srv_buf_text(b,",\"label\":");srv_buf_json_str(b,a+160,srv_len(a+160));
            srv_buf_text(b,",\"clientId\":");srv_buf_json_str(b,a+224,srv_len(a+224));
            srv_buf_text(b,"}");
        }
        k=k+1;
    }
    srv_buf_text(b,"]");
    return 1;
}

fn srv_sse_add(fd,is_catalog,slug,cid,name,kind,color) {
    if !srv_sse {return 0;}
    let i=0;
    while i<SRV_MAX_SLOTS {
        let s=srv_sse+i*256;
        if !load64(s) {
            srv_zero(s,256);
            store64(s,1);
            store64(s+8,fd);
            store64(s+16,is_catalog);
            store64(s+24,srv_now_ms());
            if slug {srv_set_cstr(s+32,96,slug,srv_len(slug));}
            if cid {srv_set_cstr(s+128,48,cid,srv_len(cid));}
            if name {srv_set_cstr(s+176,48,name,srv_len(name));}
            if kind {srv_set_cstr(s+224,16,kind,srv_len(kind));}
            if color {srv_set_cstr(s+240,16,color,srv_len(color));}
            return 1;
        }
        i=i+1;
    }
    return 0;
}

fn srv_sse_broadcast_raw(slug,is_cat_target,event_name,json_ptr,json_len) {
    if !srv_sse {return 0;}
    let msg=srv_buf_new(json_len+64);if !msg {return 0;}
    srv_buf_text(msg,"event: ");
    srv_buf_text(msg,event_name);
    srv_buf_text(msg,"\ndata: ");
    srv_buf_append(msg,json_ptr,json_len);
    srv_buf_text(msg,"\n\n");
    let mptr=load64(msg);let mlen=load64(msg+8);
    let i=0;
    while i<SRV_MAX_SLOTS {
        let s=srv_sse+i*256;
        if load64(s) {
            let match=0;
            if is_cat_target {if load64(s+16) {match=1;}}
            else if !load64(s+16) && srv_eq(s+32,slug) {match=1;}
            if match {
                if !srv_send_nonblock(load64(s+8),mptr,mlen) {
                    tcp_close(load64(s+8));
                    store64(s,0);
                }
            }
        }
        i=i+1;
    }
    srv_buf_free(msg);
    return 1;
}

fn srv_broadcast_presence(slug) {
    let b=srv_buf_new(1024);if !b {return 0;}
    srv_buf_text(b,"{\"id\":");srv_buf_json_str(b,slug,srv_len(slug));
    srv_buf_text(b,",\"peers\":");srv_append_peers_json(b,slug);
    srv_buf_text(b,"}");
    srv_sse_broadcast_raw(slug,0,"presence",load64(b),load64(b+8));
    srv_buf_free(b);
    let cb=srv_buf_new(128);
    srv_buf_text(cb,"{\"id\":");srv_buf_json_str(cb,slug,srv_len(slug));srv_buf_text(cb,"}");
    srv_sse_broadcast_raw(0,1,"catalog_update",load64(cb),load64(cb+8));
    srv_buf_free(cb);
    return 1;
}

fn srv_peer_remove_fd(fd) {
    if !srv_peers {return 0;}
    let removed_slug=srv_buf_new(128);
    let i=0;
    while i<SRV_MAX_SLOTS {
        let p=srv_peers+i*320;
        if load64(p) && load64(p+8)==fd {
            if load64(removed_slug+8)==0 {srv_buf_text(removed_slug,p+24);}
            store64(p,0);
        }
        i=i+1;
    }
    if load64(removed_slug+8)>0 {
        srv_broadcast_presence(load64(removed_slug));
    }
    srv_buf_free(removed_slug);
    return 1;
}

fn srv_peer_expire(now_ms) {
    if !srv_peers {return 0;}
    let expired_slug=srv_buf_new(128);
    let i=0;
    while i<SRV_MAX_SLOTS {
        let p=srv_peers+i*320;
        if load64(p) && load64(p+8)<0 && (now_ms-load64(p+16))>25000 {
            if load64(expired_slug+8)==0 {srv_buf_text(expired_slug,p+24);}
            store64(p,0);
        }
        i=i+1;
    }
    if load64(expired_slug+8)>0 {
        srv_broadcast_presence(load64(expired_slug));
    }
    srv_buf_free(expired_slug);
    return 1;
}

// --- FlexDB tables: `projects` + companion `project_meta` ---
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

fn srv_ensure_meta_table(db) {
    let t=flexdb_table(db,"project_meta");
    if t {return t;}
    if !flexdb_begin(db) {return 0;}
    let schema=flexdb_schema(db);
    flexdb_column(db,schema,"slug",2,0);
    flexdb_column(db,schema,"description",2,0);
    flexdb_column(db,schema,"tags",2,0);
    flexdb_column(db,schema,"domain",2,0);
    flexdb_column(db,schema,"summary",2,0);
    flexdb_column(db,schema,"revision",1,0);
    flexdb_column(db,schema,"author",2,0);
    flexdb_column(db,schema,"last_label",2,0);
    flexdb_column(db,schema,"thumb",3,0);
    t=flexdb_create(db,"project_meta",schema);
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

fn srv_read_meta_fields(db,meta_table,slug,out_desc,out_tags,out_dom,out_sum,out_rev,out_auth,out_lbl,out_has_thumb) {
    let rev=0;let has_th=0;
    let q=flexdb_query(db);if !q {store64(out_rev,0);store64(out_has_thumb,0);return 0;}
    let res=flexdb_where(q,flexdb_scan(q,meta_table),0,flexdb_eq(),flexdb_text(q,slug));
    if res && flexdb_count(res)>0 {
        let row=flexdb_at(res,0);
        let c1=flexdb_cell(row,1);if out_desc && flexdb_bytes(c1)>0 {srv_buf_append(out_desc,load64(c1+8),flexdb_bytes(c1));}
        let c2=flexdb_cell(row,2);if out_tags && flexdb_bytes(c2)>0 {srv_buf_append(out_tags,load64(c2+8),flexdb_bytes(c2));}
        let c3=flexdb_cell(row,3);if out_dom && flexdb_bytes(c3)>0 {srv_buf_append(out_dom,load64(c3+8),flexdb_bytes(c3));}
        let c4=flexdb_cell(row,4);if out_sum && flexdb_bytes(c4)>0 {srv_buf_append(out_sum,load64(c4+8),flexdb_bytes(c4));}
        rev=flexdb_word(flexdb_cell(row,5));
        let c6=flexdb_cell(row,6);if out_auth && flexdb_bytes(c6)>0 {srv_buf_append(out_auth,load64(c6+8),flexdb_bytes(c6));}
        let c7=flexdb_cell(row,7);if out_lbl && flexdb_bytes(c7)>0 {srv_buf_append(out_lbl,load64(c7+8),flexdb_bytes(c7));}
        let c8=flexdb_cell(row,8);if flexdb_bytes(c8)>=8 {has_th=1;}
    }
    flexdb_query_close(q);
    store64(out_rev,rev);
    store64(out_has_thumb,has_th);
    return 1;
}

fn srv_upsert_meta(db,meta_table,slug,desc,tags,dom,sum,author,label,bump_rev,thumb_ptr,thumb_len) {
    let old_desc=srv_buf_new(256);let old_tags=srv_buf_new(128);
    let old_dom=srv_buf_new(32);let old_sum=srv_buf_new(128);
    let old_auth=srv_buf_new(64);let old_lbl=srv_buf_new(128);
    let old_thumb=0;let old_thumb_len=0;
    let rev=0;let existing=0;

    let q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,meta_table),0,flexdb_eq(),flexdb_text(q,slug));
        if res && flexdb_count(res)>0 {
            let row=flexdb_at(res,0);
            existing=flexdb_rowid(row);
            let c1=flexdb_cell(row,1);srv_buf_append(old_desc,load64(c1+8),flexdb_bytes(c1));
            let c2=flexdb_cell(row,2);srv_buf_append(old_tags,load64(c2+8),flexdb_bytes(c2));
            let c3=flexdb_cell(row,3);srv_buf_append(old_dom,load64(c3+8),flexdb_bytes(c3));
            let c4=flexdb_cell(row,4);srv_buf_append(old_sum,load64(c4+8),flexdb_bytes(c4));
            rev=flexdb_word(flexdb_cell(row,5));
            let c6=flexdb_cell(row,6);srv_buf_append(old_auth,load64(c6+8),flexdb_bytes(c6));
            let c7=flexdb_cell(row,7);srv_buf_append(old_lbl,load64(c7+8),flexdb_bytes(c7));
            if !thumb_ptr {
                let c8=flexdb_cell(row,8);
                let sz=flexdb_bytes(c8);
                if sz>0 {
                    old_thumb=alloc(sz+1);
                    if old_thumb>0 && flexdb_blob_read(c8,0,old_thumb,sz)==sz {old_thumb_len=sz;}
                }
            }
        }
        flexdb_query_close(q);
    }

    if bump_rev {
        if rev<0 {rev=0;}
        if rev<0x7fffffffffffffff {rev=srv_policy_next_rev(rev);}
    }else if rev<=0 {rev=1;}

    let f_desc=load64(old_desc);if desc && load8(desc) {f_desc=desc;}
    let f_tags=load64(old_tags);if tags && load8(tags) {f_tags=tags;}
    let f_dom=load64(old_dom);if dom && load8(dom) {f_dom=dom;}
    if !load8(f_dom) {f_dom="3d";}
    let f_sum=load64(old_sum);if sum && load8(sum) {f_sum=sum;}
    let f_auth=load64(old_auth);if author && load8(author) {f_auth=author;}
    if !load8(f_auth) {f_auth="You";}
    let f_lbl=load64(old_lbl);if label && load8(label) {f_lbl=label;}
    if !load8(f_lbl) {f_lbl="Saved";}

    let f_th=thumb_ptr;let f_th_len=thumb_len;
    if !f_th || f_th_len<=0 {
        if old_thumb && old_thumb_len>0 {f_th=old_thumb;f_th_len=old_thumb_len;}
        else {f_th="-";f_th_len=1;}
    }

    let ok=0;
    if flexdb_begin(db) {
        let v=flexdb_values(db);
        flexdb_add(db,v,flexdb_text(db,slug));
        flexdb_add(db,v,flexdb_text(db,f_desc));
        flexdb_add(db,v,flexdb_text(db,f_tags));
        flexdb_add(db,v,flexdb_text(db,f_dom));
        flexdb_add(db,v,flexdb_text(db,f_sum));
        flexdb_add(db,v,flexdb_int(db,rev));
        flexdb_add(db,v,flexdb_text(db,f_auth));
        flexdb_add(db,v,flexdb_text(db,f_lbl));
        let blob=flexdb_blob(db,f_th,f_th_len);
        if blob {
            flexdb_add(db,v,blob);
            if existing>0 {ok=flexdb_update(meta_table,existing,v);}
            else {ok=flexdb_insert(meta_table,v)!=0;}
        }
        if ok && !flexdb_commit(db) {flexdb_rollback(db);ok=0;}
        else if !ok {flexdb_rollback(db);}
    }

    if old_thumb>0 {syscall(11,old_thumb,old_thumb_len+1,0,0,0,0);}
    srv_buf_free(old_desc);srv_buf_free(old_tags);
    srv_buf_free(old_dom);srv_buf_free(old_sum);
    srv_buf_free(old_auth);srv_buf_free(old_lbl);
    if !ok {return 0;}
    return rev;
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

fn srv_delete_project(db,table,meta_table,slug) {
    let existing=srv_find_rowid(db,table,slug);
    if existing<=0 {return 0;}
    if !flexdb_begin(db) {return -1;}
    if !flexdb_delete(table,existing) || !flexdb_commit(db) {flexdb_rollback(db);return -1;}
    let mrow=srv_find_rowid(db,meta_table,slug);
    if mrow>0 {
        if flexdb_begin(db) {
            if !flexdb_delete(meta_table,mrow) || !flexdb_commit(db) {flexdb_rollback(db);}
        }
    }
    srv_acl_delete(db,slug);
    return 1;
}

fn srv_handle_list_projects(fd,db,table,meta_table,query_ptr,query_len,owner_id,scopes,deadline) {
    let q_filter=srv_buf_new(128);
    let dom_filter=srv_buf_new(32);
    let live_filter=srv_buf_new(16);
    let sort_mode=srv_buf_new(32);
    srv_extract_query_param(query_ptr,query_len,"q=",q_filter);
    srv_extract_query_param(query_ptr,query_len,"domain=",dom_filter);
    srv_extract_query_param(query_ptr,query_len,"live=",live_filter);
    srv_extract_query_param(query_ptr,query_len,"sort=",sort_mode);
    let q_ptr=load64(q_filter);let q_len=load64(q_filter+8);
    let dom_ptr=load64(dom_filter);let dom_len=load64(dom_filter+8);
    let want_live=(load64(live_filter+8)>0 && srv_eq(load64(live_filter),"1"));

    let q=flexdb_query(db);if !q {
        srv_buf_free(q_filter);srv_buf_free(dom_filter);srv_buf_free(live_filter);srv_buf_free(sort_mode);
        return srv_send_error(fd,"500 Internal Server Error","Query init failed",deadline);
    }
    let res=flexdb_scan(q,table);
    if !res {
        flexdb_query_close(q);
        srv_buf_free(q_filter);srv_buf_free(dom_filter);srv_buf_free(live_filter);srv_buf_free(sort_mode);
        return srv_send_error(fd,"500 Internal Server Error","Scan failed",deadline);
    }

    let b=srv_buf_new(4096);
    srv_buf_text(b,"[");
    let count=flexdb_count(res);let i=0;let emitted=0;
    let st_buf=alloc(16);
    while i<count {
        let row=flexdb_at(res,i);
        let slug=flexdb_cell(row,0);
        let name=flexdb_cell(row,1);
        let updated=flexdb_cell(row,2);
        let sz=flexdb_cell(row,3);
        let slug_ptr=load64(slug+8);let slug_len=flexdb_bytes(slug);
        let name_ptr=load64(name+8);let name_len=flexdb_bytes(name);
        let slug_c=srv_buf_new(128);srv_buf_append(slug_c,slug_ptr,slug_len);

        let desc=srv_buf_new(256);let tags=srv_buf_new(128);
        let dom=srv_buf_new(32);let sum=srv_buf_new(128);
        let auth=srv_buf_new(64);let lbl=srv_buf_new(128);
        srv_read_meta_fields(db,meta_table,load64(slug_c),desc,tags,dom,sum,st_buf,auth,lbl,st_buf+8);
        let rev=load64(st_buf);if rev<=0 {rev=1;}
        let has_th=load64(st_buf+8);
        let ag_cnt=0;
        let peers_cnt=srv_peer_count_slug(load64(slug_c),st_buf);
        ag_cnt=load64(st_buf);

        let keep=1;
        if srv_auth_enabled && !srv_project_can_access(db,load64(slug_c),owner_id,scopes,0) {keep=0;}
        if keep && q_len>0 {
            let m=srv_ci_contains(name_ptr,name_len,q_ptr,q_len)
                || srv_ci_contains(slug_ptr,slug_len,q_ptr,q_len)
                || srv_ci_contains(load64(desc),load64(desc+8),q_ptr,q_len)
                || srv_ci_contains(load64(tags),load64(tags+8),q_ptr,q_len)
                || srv_ci_contains(load64(sum),load64(sum+8),q_ptr,q_len);
            if !m {keep=0;}
        }
        if keep && dom_len>0 && !srv_eq(dom_ptr,"all") {
            let dp=load64(dom);let dl=load64(dom+8);
            if !dl {dp="3d";dl=2;}
            if !srv_ci_contains(dp,dl,dom_ptr,dom_len) {keep=0;}
        }
        if keep && want_live && peers_cnt<=0 {keep=0;}

        if keep {
            if emitted>0 {srv_buf_text(b,",");}
            emitted=emitted+1;
            srv_buf_text(b,"{\"id\":");srv_buf_json_str(b,slug_ptr,slug_len);
            srv_buf_text(b,",\"name\":");srv_buf_json_str(b,name_ptr,name_len);
            srv_buf_text(b,",\"updatedAt\":");srv_buf_int(b,flexdb_word(updated));
            srv_buf_text(b,",\"sizeBytes\":");srv_buf_int(b,flexdb_word(sz));
            srv_buf_text(b,",\"revision\":");srv_buf_int(b,rev);
            srv_buf_text(b,",\"description\":");srv_buf_json_str(b,load64(desc),load64(desc+8));
            srv_buf_text(b,",\"tags\":");srv_buf_json_str(b,load64(tags),load64(tags+8));
            let dp=load64(dom);let dl=load64(dom+8);if !dl {dp="3d";dl=2;}
            srv_buf_text(b,",\"domain\":");srv_buf_json_str(b,dp,dl);
            srv_buf_text(b,",\"summary\":");srv_buf_json_str(b,load64(sum),load64(sum+8));
            let ap=load64(auth);let al=load64(auth+8);if !al {ap="You";al=3;}
            srv_buf_text(b,",\"author\":");srv_buf_json_str(b,ap,al);
            srv_buf_text(b,",\"lastLabel\":");srv_buf_json_str(b,load64(lbl),load64(lbl+8));
            srv_buf_text(b,",\"hasThumbnail\":");if has_th {srv_buf_text(b,"true");}else {srv_buf_text(b,"false");}
            srv_buf_text(b,",\"liveCount\":");srv_buf_int(b,peers_cnt);
            srv_buf_text(b,",\"agentCount\":");srv_buf_int(b,ag_cnt);
            srv_buf_text(b,"}");
        }

        srv_buf_free(slug_c);srv_buf_free(desc);srv_buf_free(tags);
        srv_buf_free(dom);srv_buf_free(sum);srv_buf_free(auth);srv_buf_free(lbl);
        i=i+1;
    }
    syscall(11,st_buf,16,0,0,0,0);
    srv_buf_text(b,"]");
    flexdb_query_close(q);
    let ok=srv_send_json(fd,"200 OK",load64(b),load64(b+8),deadline);
    srv_buf_free(b);
    srv_buf_free(q_filter);srv_buf_free(dom_filter);srv_buf_free(live_filter);srv_buf_free(sort_mode);
    return ok;
}

fn srv_handle_get_project(fd,db,table,meta_table,slug,deadline) {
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

    let dom=srv_buf_new(32);let sum=srv_buf_new(128);let auth=srv_buf_new(64);let lbl=srv_buf_new(128);
    let st_buf=alloc(16);
    srv_read_meta_fields(db,meta_table,slug,0,0,dom,sum,st_buf,auth,lbl,st_buf+8);
    let rev=load64(st_buf);if rev<=0 {rev=1;}
    syscall(11,st_buf,16,0,0,0,0);

    let hdr=srv_buf_new(512);
    srv_buf_text(hdr,"X-Project-Name: ");
    srv_buf_append(hdr,load64(name_cell+8),flexdb_bytes(name_cell));
    srv_buf_text(hdr,"\r\nX-Project-Revision: ");srv_buf_int(hdr,rev);
    if load64(auth+8)>0 {srv_buf_text(hdr,"\r\nX-Project-Author: ");srv_buf_append(hdr,load64(auth),load64(auth+8));}
    if load64(lbl+8)>0 {srv_buf_text(hdr,"\r\nX-Edit-Label: ");srv_buf_append(hdr,load64(lbl),load64(lbl+8));}
    if load64(dom+8)>0 {srv_buf_text(hdr,"\r\nX-Project-Domain: ");srv_buf_append(hdr,load64(dom),load64(dom+8));}
    if load64(sum+8)>0 {srv_buf_text(hdr,"\r\nX-Project-Summary: ");srv_buf_append(hdr,load64(sum),load64(sum+8));}
    srv_buf_text(hdr,"\r\n");
    flexdb_query_close(q);
    let ok=0;
    if got==sz {ok=srv_send_response(fd,"200 OK","application/octet-stream",load64(hdr),data_buf,sz,deadline);}
    else {ok=srv_send_error(fd,"500 Internal Server Error","Blob read failed",deadline);}
    srv_buf_free(hdr);srv_buf_free(dom);srv_buf_free(sum);srv_buf_free(auth);srv_buf_free(lbl);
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

fn srv_extract_query_param(query,query_len,key_eq,out_buf) {
    let klen=srv_len(key_eq);
    let pos=0;
    while pos<query_len {
        let amp=pos;
        while amp<query_len && load8(query+amp)!=38 {amp=amp+1;}
        if amp-pos>=klen && srv_starts_with(query+pos,key_eq) {
            let vlen=amp-pos-klen;
            if vlen>0 {
                let decoded=alloc(vlen+1);
                let dlen=srv_url_decode(query+pos+klen,vlen,decoded);
                srv_buf_append(out_buf,decoded,dlen);
                syscall(11,decoded,vlen+1,0,0,0,0);
            }
            return 1;
        }
        pos=amp+1;
    }
    return 0;
}

fn srv_extract_query_name(query,query_len,out_buf) {
    return srv_extract_query_param(query,query_len,"name=",out_buf);
}

// Minimal JSON string field extractor for flat JSON objects {"key":"value",...}
fn srv_json_extract_str(json,json_len,key,out_buf) {
    let klen=srv_len(key);
    let i=0;
    while i+klen+3<json_len {
        if load8(json+i)==34 {
            let match=1;let j=0;
            while j<klen && match {
                if load8(json+i+1+j)!=load8(key+j) {match=0;}
                j=j+1;
            }
            if match && load8(json+i+1+klen)==34 {
                let p=i+2+klen;
                while p<json_len && (load8(json+p)==32 || load8(json+p)==9 || load8(json+p)==10 || load8(json+p)==13) {p=p+1;}
                if p<json_len && load8(json+p)==58 {
                    p=p+1;
                    while p<json_len && (load8(json+p)==32 || load8(json+p)==9 || load8(json+p)==10 || load8(json+p)==13) {p=p+1;}
                    if p<json_len && load8(json+p)==34 {
                        p=p+1;
                        while p<json_len && load8(json+p)!=34 {
                            let c=load8(json+p);
                            if c==92 && p+1<json_len {
                                let nx=load8(json+p+1);
                                if nx==110 {srv_buf_text(out_buf,"\n");}
                                else if nx==114 {srv_buf_text(out_buf,"\r");}
                                else if nx==116 {srv_buf_text(out_buf,"\t");}
                                else {srv_buf_append(out_buf,json+p+1,1);}
                                p=p+2;
                            }else {
                                srv_buf_append(out_buf,json+p,1);
                                p=p+1;
                            }
                        }
                        return 1;
                    }
                }
            }
        }
        i=i+1;
    }
    return 0;
}

fn srv_handle_get_thumbnail(fd,db,meta_table,slug,deadline) {
    let q=flexdb_query(db);if !q {return srv_send_error(fd,"500 Internal Server Error","Query init failed",deadline);}
    let res=flexdb_where(q,flexdb_scan(q,meta_table),0,flexdb_eq(),flexdb_text(q,slug));
    if !res || flexdb_count(res)==0 {
        flexdb_query_close(q);
        return srv_send_error(fd,"404 Not Found","No thumbnail",deadline);
    }
    let row=flexdb_at(res,0);
    let th=flexdb_cell(row,8);
    let sz=flexdb_bytes(th);
    if sz<8 {
        flexdb_query_close(q);
        return srv_send_error(fd,"404 Not Found","No thumbnail",deadline);
    }
    let buf=alloc(sz+1);
    if buf<=0 {flexdb_query_close(q);return srv_send_error(fd,"500 Internal Server Error","Out of memory",deadline);}
    let got=flexdb_blob_read(th,0,buf,sz);
    flexdb_query_close(q);
    let ok=0;
    if got==sz {ok=srv_send_response(fd,"200 OK","image/png",0,buf,sz,deadline);}
    else {ok=srv_send_error(fd,"500 Internal Server Error","Thumbnail read failed",deadline);}
    syscall(11,buf,sz+1,0,0,0,0);
    return ok;
}

fn srv_handle_get_meta(fd,db,table,meta_table,slug,deadline) {
    let q=flexdb_query(db);if !q {return srv_send_error(fd,"500 Internal Server Error","Query init failed",deadline);}
    let res=flexdb_where(q,flexdb_scan(q,table),0,flexdb_eq(),flexdb_text(q,slug));
    if !res || flexdb_count(res)==0 {
        flexdb_query_close(q);
        return srv_send_error(fd,"404 Not Found","Project not found",deadline);
    }
    let row=flexdb_at(res,0);
    let name_c=flexdb_cell(row,1);
    let updated_c=flexdb_cell(row,2);
    let sz_c=flexdb_cell(row,3);

    let desc=srv_buf_new(256);let tags=srv_buf_new(128);
    let dom=srv_buf_new(32);let sum=srv_buf_new(128);
    let auth=srv_buf_new(64);let lbl=srv_buf_new(128);
    let st_buf=alloc(16);
    srv_read_meta_fields(db,meta_table,slug,desc,tags,dom,sum,st_buf,auth,lbl,st_buf+8);
    let rev=load64(st_buf);if rev<=0 {rev=1;}
    let has_th=load64(st_buf+8);
    syscall(11,st_buf,16,0,0,0,0);

    let b=srv_buf_new(1024);
    srv_buf_text(b,"{\"ok\":true,\"id\":");srv_buf_json_str(b,slug,srv_len(slug));
    srv_buf_text(b,",\"name\":");srv_buf_json_str(b,load64(name_c+8),flexdb_bytes(name_c));
    srv_buf_text(b,",\"updatedAt\":");srv_buf_int(b,flexdb_word(updated_c));
    srv_buf_text(b,",\"sizeBytes\":");srv_buf_int(b,flexdb_word(sz_c));
    srv_buf_text(b,",\"revision\":");srv_buf_int(b,rev);
    srv_buf_text(b,",\"description\":");srv_buf_json_str(b,load64(desc),load64(desc+8));
    srv_buf_text(b,",\"tags\":");srv_buf_json_str(b,load64(tags),load64(tags+8));
    let dp=load64(dom);let dl=load64(dom+8);if !dl {dp="3d";dl=2;}
    srv_buf_text(b,",\"domain\":");srv_buf_json_str(b,dp,dl);
    srv_buf_text(b,",\"summary\":");srv_buf_json_str(b,load64(sum),load64(sum+8));
    let ap=load64(auth);let al=load64(auth+8);if !al {ap="You";al=3;}
    srv_buf_text(b,",\"author\":");srv_buf_json_str(b,ap,al);
    srv_buf_text(b,",\"lastLabel\":");srv_buf_json_str(b,load64(lbl),load64(lbl+8));
    srv_buf_text(b,",\"hasThumbnail\":");if has_th {srv_buf_text(b,"true");}else {srv_buf_text(b,"false");}
    srv_buf_text(b,",\"peers\":");srv_append_peers_json(b,slug);
    srv_buf_text(b,",\"activity\":");srv_append_activity_json(b,slug);
    srv_buf_text(b,"}");
    flexdb_query_close(q);
    let ok=srv_send_json(fd,"200 OK",load64(b),load64(b+8),deadline);
    srv_buf_free(b);srv_buf_free(desc);srv_buf_free(tags);srv_buf_free(dom);srv_buf_free(sum);srv_buf_free(auth);srv_buf_free(lbl);
    return ok;
}

fn srv_handle_duplicate(fd,db,table,meta_table,slug,query_ptr,query_len,deadline) {
    let to_buf=srv_buf_new(128);
    let name_buf=srv_buf_new(128);
    srv_extract_query_param(query_ptr,query_len,"to=",to_buf);
    srv_extract_query_param(query_ptr,query_len,"name=",name_buf);
    let to_slug=load64(to_buf);let to_len=load64(to_buf+8);
    if !srv_slug_valid(to_slug,to_len) {
        srv_buf_free(to_buf);srv_buf_free(name_buf);
        return srv_send_error(fd,"400 Bad Request","Invalid target slug",deadline);
    }
    let q=flexdb_query(db);if !q {srv_buf_free(to_buf);srv_buf_free(name_buf);return srv_send_error(fd,"500 Internal Server Error","Query failed",deadline);}
    let res=flexdb_where(q,flexdb_scan(q,table),0,flexdb_eq(),flexdb_text(q,slug));
    if !res || flexdb_count(res)==0 {
        flexdb_query_close(q);srv_buf_free(to_buf);srv_buf_free(name_buf);
        return srv_send_error(fd,"404 Not Found","Source project not found",deadline);
    }
    let row=flexdb_at(res,0);
    let blob_c=flexdb_cell(row,4);
    let sz=flexdb_bytes(blob_c);
    let data_buf=alloc(sz+1);
    let got=0;
    if data_buf>0 {got=flexdb_blob_read(blob_c,0,data_buf,sz);}
    flexdb_query_close(q);
    if got!=sz {
        if data_buf>0 {syscall(11,data_buf,sz+1,0,0,0,0);}
        srv_buf_free(to_buf);srv_buf_free(name_buf);
        return srv_send_error(fd,"500 Internal Server Error","Read failed",deadline);
    }
    if load64(name_buf+8)==0 {srv_buf_append(name_buf,to_slug,to_len);srv_buf_text(name_buf,".pcad");}
    let desc=srv_buf_new(256);let tags=srv_buf_new(128);let dom=srv_buf_new(32);let sum=srv_buf_new(128);
    let st_buf=alloc(16);
    srv_read_meta_fields(db,meta_table,slug,desc,tags,dom,sum,st_buf,0,0,st_buf+8);
    syscall(11,st_buf,16,0,0,0,0);

    let updated=srv_upsert_project(db,table,to_slug,load64(name_buf),data_buf,sz);
    syscall(11,data_buf,sz+1,0,0,0,0);
    if updated {
        srv_upsert_meta(db,meta_table,to_slug,load64(desc),load64(tags),load64(dom),load64(sum),"You","Duplicated",0,0,0);
        let cb=srv_buf_new(128);srv_buf_text(cb,"{\"id\":");srv_buf_json_str(cb,to_slug,to_len);srv_buf_text(cb,"}");
        srv_sse_broadcast_raw(0,1,"catalog_update",load64(cb),load64(cb+8));
        srv_buf_free(cb);
    }
    srv_buf_free(desc);srv_buf_free(tags);srv_buf_free(dom);srv_buf_free(sum);
    let ok=0;
    if updated {
        let resp=srv_buf_new(256);
        srv_buf_text(resp,"{\"ok\":true,\"id\":");srv_buf_json_str(resp,to_slug,to_len);
        srv_buf_text(resp,",\"name\":");srv_buf_json_str(resp,load64(name_buf),load64(name_buf+8));
        srv_buf_text(resp,"}");
        ok=srv_send_json(fd,"200 OK",load64(resp),load64(resp+8),deadline);
        srv_buf_free(resp);
    }else {
        ok=srv_send_error(fd,"500 Internal Server Error","Duplicate failed",deadline);
    }
    srv_buf_free(to_buf);srv_buf_free(name_buf);
    return ok;
}

// Decode HTTP/1.1 Transfer-Encoding: chunked body from req (starting at body_start) into out_buf.
fn srv_decode_chunked(fd,req,body_start,deadline,out_buf) {
    let raw_pos=body_start;
    let scratch=alloc(65536);
    if scratch<=0 {return 0;}
    let done=0;
    while !done {
        // Ensure we have CRLF for the chunk-size line.
        let line_end=-1;
        while line_end<0 {
            let rp=load64(req);let rl=load64(req+8);
            let k=raw_pos;
            while k+1<rl {
                if load8(rp+k)==13 && load8(rp+k+1)==10 {line_end=k;k=rl;}
                else {k=k+1;}
            }
            if line_end<0 {
                if rl-raw_pos>1024 {syscall(11,scratch,65536,0,0,0,0);return 0;}
                let n=tcp_read(fd,scratch,65536,deadline);
                if n<=0 {syscall(11,scratch,65536,0,0,0,0);return 0;}
                srv_buf_append(req,scratch,n);
            }
        }
        // Parse hex chunk size (stop at ';' extension).
        let rp=load64(req);
        let csz=0;let p=raw_pos;
        if p==line_end {syscall(11,scratch,65536,0,0,0,0);return 0;}
        while p<line_end && load8(rp+p)!=59 {
            csz=srv_hex_acc_step(csz,load8(rp+p),33554432);
            if csz<0 {syscall(11,scratch,65536,0,0,0,0);return 0;}
            p=p+1;
        }
        raw_pos=line_end+2;
        if load64(out_buf+8)+csz>33554432 {syscall(11,scratch,65536,0,0,0,0);return -2;}
        let need_total=raw_pos+csz+2;
        while load64(req+8)<need_total {
            let need=need_total-load64(req+8);
            if need>65536 {need=65536;}
            let n=tcp_read(fd,scratch,need,deadline);
            if n<=0 {syscall(11,scratch,65536,0,0,0,0);return 0;}
            srv_buf_append(req,scratch,n);
        }
        if csz>0 {
            srv_buf_append(out_buf,load64(req)+raw_pos,csz);
        }
        raw_pos=raw_pos+csz+2;
        if csz==0 {done=1;}
    }
    syscall(11,scratch,65536,0,0,0,0);
    return 1;
}

fn srv_getenv(name) {
    let fd=syscall(2,"/proc/self/environ",0x80000,0,0,0,0);
    if fd<0 {return 0;}
    let buf=alloc(65536);
    if buf<=0 {syscall(3,fd,0,0,0,0,0);return 0;}
    let sz=0;let more=1;
    while more && sz<65535 {
        let n=syscall(0,fd,buf+sz,65535-sz,0,0,0);
        if n>0 {sz=sz+n;}
        else if n!=-4 {more=0;}
    }
    store8(buf+sz,0);
    syscall(3,fd,0,0,0,0,0);
    let nlen=srv_len(name);
    let pos=0;
    while pos<sz {
        let ent=buf+pos;
        let elen=srv_len(ent);
        if elen>nlen && srv_starts_with(ent,name) && load8(ent+nlen)==61 {
            let val=ent+nlen+1;
            let vlen=srv_len(val);
            let out=alloc(vlen+1);
            if out>0 && vlen>0 {srv_copy(out,val,vlen);}
            if out>0 {store8(out+vlen,0);}
            syscall(11,buf,65536,0,0,0,0);
            return out;
        }
        pos=pos+elen+1;
    }
    syscall(11,buf,65536,0,0,0,0);
    return 0;
}

fn srv_parse_expected_rev(hdr_ptr,hdr_end) {
    let rb=srv_buf_new(64);
    let val=-1;
    if srv_extract_header(hdr_ptr,hdr_end,"X-Expected-Revision",rb) && load64(rb+8)>0 {
        val=srv_parse_int(load64(rb),load64(rb+8));
    }else if srv_extract_header(hdr_ptr,hdr_end,"If-Match",rb) && load64(rb+8)>0 {
        let s=load64(rb);let n=load64(rb+8);
        // Strip optional surrounding quotes (e.g. If-Match: "3")
        if n>=2 && load8(s)==34 && load8(s+n-1)==34 {s=s+1;n=n-2;}
        val=srv_parse_int(s,n);
    }
    srv_buf_free(rb);
    return val;
}

fn srv_handle_client(fd,db,table,meta_table,web_dir) {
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

    // Check Transfer-Encoding: chunked vs Content-Length.
    let te_buf=srv_buf_new(64);
    let is_chunked=0;
    if srv_extract_header(hdr_ptr,hdr_end,"Transfer-Encoding",te_buf) {
        if srv_ci_contains(load64(te_buf),load64(te_buf+8),"chunked",7) {is_chunked=1;}
    }
    srv_buf_free(te_buf);

    let chunked_body=0;
    let content_len=0;
    let body_ptr=0;
    if is_chunked {
        syscall(11,scratch,65536,0,0,0,0);
        chunked_body=srv_buf_new(4096);
        let crc=srv_decode_chunked(fd,req,body_start,deadline,chunked_body);
        if crc==-2 {
            srv_send_error(fd,"413 Payload Too Large","Payload exceeds 32 MiB limit",deadline);
            srv_buf_free(chunked_body);srv_buf_free(req);return 0;
        }
        if crc!=1 {
            srv_send_error(fd,"400 Bad Request","Malformed chunked body",deadline);
            srv_buf_free(chunked_body);srv_buf_free(req);return 0;
        }
        hdr_ptr=load64(req);
        body_ptr=load64(chunked_body);
        content_len=load64(chunked_body+8);
    }else {
        let cl_buf=srv_buf_new(64);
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
        body_ptr=hdr_ptr+body_start;
    }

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
    let ret_code=1;
    let auth_owner_p=m_take(8);store64(auth_owner_p,"default");
    let auth_scopes_p=m_take(8);store64(auth_scopes_p,"projects:read projects:write admin");

    if srv_eq(m_str,"OPTIONS") {
        srv_send_response(fd,"204 No Content","text/plain",0,"",0,deadline);
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/api/health") {
        let hb=srv_buf_new(256);
        srv_buf_text(hb,"{\"ok\":true,\"storage\":\"flexdb\",\"multiplayer\":true,\"mcp\":true,\"authEnabled\":");
        if srv_auth_enabled {
            srv_buf_text(hb,"true");
        }else {
            let pcnt=0;
            let q=flexdb_query(db);
            if q {
                let res=flexdb_scan(q,table);
                if res {pcnt=flexdb_count(res);}
                flexdb_query_close(q);
            }
            let acnt=srv_peer_count_slug(0,0);
            srv_buf_text(hb,"false,\"projects\":");srv_buf_int(hb,pcnt);
            srv_buf_text(hb,",\"activePeers\":");srv_buf_int(hb,acnt);
        }
        srv_buf_text(hb,"}");
        srv_send_json(fd,"200 OK",load64(hb),load64(hb+8),deadline);
        srv_buf_free(hb);
    }else if srv_eq(p_str,"/mcp") {
        srv_handle_mcp(fd,db,table,meta_table,m_str,hdr_ptr,hdr_end,body_ptr,content_len,deadline);
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/.well-known/oauth-protected-resource") {
        srv_handle_oauth_well_known_resource(fd,hdr_ptr,hdr_end,deadline);
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/.well-known/oauth-authorization-server") {
        srv_handle_oauth_well_known_server(fd,hdr_ptr,hdr_end,deadline);
    }else if srv_eq(m_str,"POST") && srv_eq(p_str,"/oauth/register") {
        srv_handle_oauth_register(fd,db,body_ptr,content_len,deadline);
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/oauth/authorize") {
        srv_handle_oauth_authorize_get(fd,db,query_ptr,query_len,deadline);
    }else if srv_eq(m_str,"POST") && srv_eq(p_str,"/oauth/authorize") {
        srv_handle_oauth_authorize_post(fd,db,body_ptr,content_len,deadline);
    }else if srv_eq(m_str,"POST") && srv_eq(p_str,"/oauth/token") {
        srv_handle_oauth_token(fd,db,body_ptr,content_len,deadline);
    }else if srv_eq(m_str,"POST") && srv_eq(p_str,"/api/auth/session") {
        srv_handle_auth_session(fd,db,hdr_ptr,hdr_end,body_ptr,content_len,deadline);
    }else if srv_eq(m_str,"POST") && srv_eq(p_str,"/api/auth/logout") {
        srv_handle_auth_logout(fd,hdr_ptr,hdr_end,deadline);
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/api/auth/me") {
        srv_handle_auth_me(fd,db,hdr_ptr,hdr_end,deadline);
    }else if srv_eq(m_str,"POST") && srv_eq(p_str,"/api/keys") {
        if !srv_authenticate(db,hdr_ptr,hdr_end,auth_owner_p,auth_scopes_p) {
            srv_send_unauthorized(fd,hdr_ptr,hdr_end,deadline);
        }else {
            srv_handle_create_key(fd,db,load64(auth_owner_p),load64(auth_scopes_p),body_ptr,content_len,deadline);
        }
    }else if srv_eq(m_str,"DELETE") && srv_starts_with(p_str,"/api/keys/") {
        if !srv_authenticate(db,hdr_ptr,hdr_end,auth_owner_p,auth_scopes_p) {
            srv_send_unauthorized(fd,hdr_ptr,hdr_end,deadline);
        }else {
            srv_handle_delete_key(fd,db,load64(auth_owner_p),load64(auth_scopes_p),p_str+10,deadline);
        }
    }else if srv_eq(m_str,"GET") && srv_starts_with(p_str,"/api/artifacts/") {
        let rest=p_str+15;let rlen=p_len-15;
        let sl=0;while sl<rlen && load8(rest+sl)!=47 {sl=sl+1;}
        let tok=m_slice(rest,sl);
        srv_handle_get_artifact(fd,db,tok,deadline);
    }else if srv_eq(m_str,"GET") && srv_starts_with(p_str,"/api/share/") {
        let tok=p_str+11;
        let sslug=srv_acl_find_by_share(db,tok);
        if !sslug {srv_send_error(fd,"404 Not Found","Share link not found",deadline);}
        else {srv_handle_get_project(fd,db,table,meta_table,sslug,deadline);}
    }else if srv_eq(m_str,"GET") && srv_starts_with(p_str,"/share/") {
        let tok=p_str+7;
        if srv_len(tok)>=8 {srv_handle_static(fd,web_dir,"/index.html",deadline);}
        else {srv_send_error(fd,"404 Not Found","Not found",deadline);}
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/api/events") {
        if !srv_authenticate(db,hdr_ptr,hdr_end,auth_owner_p,auth_scopes_p) {
            srv_send_unauthorized(fd,hdr_ptr,hdr_end,deadline);
        }else {
            let sse_hdr=srv_buf_new(512);
            srv_buf_text(sse_hdr,"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: keep-alive\r\nAccess-Control-Allow-Origin: ");
            if srv_allowed_origin && load8(srv_allowed_origin) && !srv_eq(srv_allowed_origin,"*") {
                srv_buf_text(sse_hdr,srv_allowed_origin);
                srv_buf_text(sse_hdr,"\r\nAccess-Control-Allow-Credentials: true");
            }else {srv_buf_text(sse_hdr,"*");}
            srv_buf_text(sse_hdr,"\r\n\r\nevent: hello\ndata: {\"ok\":true}\n\n");
            if srv_send_nonblock(fd,load64(sse_hdr),load64(sse_hdr+8)) && srv_sse_add(fd,1,"","","","","") {
                ret_code=2;
            }
            srv_buf_free(sse_hdr);
        }
    }else if srv_eq(m_str,"GET") && srv_eq(p_str,"/api/projects") {
        if !srv_authenticate(db,hdr_ptr,hdr_end,auth_owner_p,auth_scopes_p) {
            srv_send_unauthorized(fd,hdr_ptr,hdr_end,deadline);
        }else {
            srv_handle_list_projects(fd,db,table,meta_table,query_ptr,query_len,load64(auth_owner_p),load64(auth_scopes_p),deadline);
        }
    }else if srv_starts_with(p_str,"/api/projects/") {
        let rest=p_str+14;let rest_len=p_len-14;
        let slash=0;
        while slash<rest_len && load8(rest+slash)!=47 {slash=slash+1;}
        let slug_buf=srv_buf_new(128);srv_buf_append(slug_buf,rest,slash);
        let slug=load64(slug_buf);let slug_len=load64(slug_buf+8);
        let sub="";if slash<rest_len {sub=rest+slash;}
        let is_write_req=(srv_eq(m_str,"PUT") || srv_eq(m_str,"POST") || srv_eq(m_str,"DELETE"));

        if !srv_authenticate(db,hdr_ptr,hdr_end,auth_owner_p,auth_scopes_p) {
            srv_send_unauthorized(fd,hdr_ptr,hdr_end,deadline);
        }else if !srv_slug_valid(slug,slug_len) {
            srv_send_error(fd,"400 Bad Request","Invalid project id",deadline);
        }else if srv_auth_enabled && (srv_find_rowid(db,table,slug)>0 || !srv_eq(m_str,"PUT") && !srv_eq(m_str,"POST") || load8(sub))
            && !srv_project_can_access(db,slug,load64(auth_owner_p),load64(auth_scopes_p),is_write_req) {
            srv_send_error(fd,"403 Forbidden","Forbidden",deadline);
        }else if srv_auth_enabled && is_write_req && !srv_scope_has(load64(auth_scopes_p),"projects:write") {
            srv_send_error(fd,"403 Forbidden","projects:write scope required",deadline);
        }else if srv_eq(sub,"/share") && srv_eq(m_str,"POST") {
            let stok=srv_acl_set_share(db,slug,load64(auth_owner_p));
            if !stok {srv_send_error(fd,"500 Internal Server Error","Share creation failed",deadline);}
            else {
                let base=srv_public_base(hdr_ptr,hdr_end);
                let sb=m_cat("{\"ok\":true,\"shareUrl\":\"",m_cat(base,m_cat("/share/",m_cat(stok,"\"}"))));
                srv_send_json(fd,"200 OK",sb,srv_len(sb),deadline);
            }
        }else if srv_eq(sub,"/revisions") && srv_eq(m_str,"GET") {
            let rj=srv_revisions_json(db,table,meta_table,slug);
            srv_send_json(fd,"200 OK",rj,srv_len(rj),deadline);
        }else if srv_eq(sub,"/revert") && srv_eq(m_str,"POST") {
            let robj=j_parse(m_slice(body_ptr,content_len));
            let trev=j_integer(robj,"revision");
            let nrev_p=alloc(8);store64(nrev_p,0);
            let rc=srv_revert_project(db,table,meta_table,slug,trev,load64(auth_owner_p),nrev_p);
            let nrev=load64(nrev_p);syscall(11,nrev_p,8,0,0,0,0);
            if rc<0 {srv_send_error(fd,"404 Not Found","Revision snapshot not found",deadline);}
            else if rc==0 {srv_send_error(fd,"500 Internal Server Error","Revert failed",deadline);}
            else {
                let rb=srv_buf_new(128);
                srv_buf_text(rb,"{\"ok\":true,\"revision\":");srv_buf_int(rb,nrev);
                srv_buf_text(rb,",\"revertedTo\":");srv_buf_int(rb,trev);srv_buf_text(rb,"}");
                srv_send_json(fd,"200 OK",load64(rb),load64(rb+8),deadline);
                srv_buf_free(rb);
            }
        }else if srv_eq(sub,"/events") && srv_eq(m_str,"GET") {
            let cid=srv_buf_new(64);let pnm=srv_buf_new(64);let pkd=srv_buf_new(32);let pcol=srv_buf_new(32);
            srv_extract_query_param(query_ptr,query_len,"clientId=",cid);
            srv_extract_query_param(query_ptr,query_len,"name=",pnm);
            srv_extract_query_param(query_ptr,query_len,"kind=",pkd);
            srv_extract_query_param(query_ptr,query_len,"color=",pcol);
            if load64(cid+8)==0 {srv_buf_text(cid,"peer");}
            if load64(pnm+8)==0 {srv_buf_text(pnm,"Guest");}
            if load64(pkd+8)==0 {srv_buf_text(pkd,"browser");}
            if load64(pcol+8)==0 {srv_buf_text(pcol,"#4cd98c");}

            let st_buf=alloc(16);
            srv_read_meta_fields(db,meta_table,slug,0,0,0,0,st_buf,0,0,st_buf+8);
            let rev=load64(st_buf);if rev<=0 {rev=1;}
            syscall(11,st_buf,16,0,0,0,0);

            let sse_hdr=srv_buf_new(512);
            srv_buf_text(sse_hdr,"HTTP/1.1 200 OK\r\nContent-Type: text/event-stream; charset=utf-8\r\nCache-Control: no-cache\r\nConnection: keep-alive\r\nAccess-Control-Allow-Origin: ");
            if srv_allowed_origin && load8(srv_allowed_origin) && !srv_eq(srv_allowed_origin,"*") {
                srv_buf_text(sse_hdr,srv_allowed_origin);
                srv_buf_text(sse_hdr,"\r\nAccess-Control-Allow-Credentials: true");
            }else {srv_buf_text(sse_hdr,"*");}
            srv_buf_text(sse_hdr,"\r\n\r\n");
            if srv_send_nonblock(fd,load64(sse_hdr),load64(sse_hdr+8))
                && srv_sse_add(fd,0,slug,load64(cid),load64(pnm),load64(pkd),load64(pcol)) {
                srv_peer_upsert(slug,load64(cid),load64(pnm),load64(pkd),load64(pcol),"3d","Joined",fd);
                let hb=srv_buf_new(1024);
                srv_buf_text(hb,"event: hello\ndata: {\"ok\":true,\"id\":");
                srv_buf_json_str(hb,slug,slug_len);
                srv_buf_text(hb,",\"revision\":");srv_buf_int(hb,rev);
                srv_buf_text(hb,",\"peers\":");srv_append_peers_json(hb,slug);
                srv_buf_text(hb,",\"activity\":");srv_append_activity_json(hb,slug);
                srv_buf_text(hb,"}\n\n");
                srv_send_nonblock(fd,load64(hb),load64(hb+8));
                srv_buf_free(hb);
                srv_broadcast_presence(slug);
                ret_code=2;
            }
            srv_buf_free(sse_hdr);
            srv_buf_free(cid);srv_buf_free(pnm);srv_buf_free(pkd);srv_buf_free(pcol);
        }else if srv_eq(sub,"/presence") && srv_eq(m_str,"POST") {
            let cid=srv_buf_new(64);let pnm=srv_buf_new(64);let pkd=srv_buf_new(32);
            let pcol=srv_buf_new(32);let pvw=srv_buf_new(32);let pact=srv_buf_new(64);
            srv_json_extract_str(body_ptr,content_len,"clientId",cid);
            srv_json_extract_str(body_ptr,content_len,"name",pnm);
            srv_json_extract_str(body_ptr,content_len,"kind",pkd);
            srv_json_extract_str(body_ptr,content_len,"color",pcol);
            srv_json_extract_str(body_ptr,content_len,"view",pvw);
            srv_json_extract_str(body_ptr,content_len,"action",pact);
            srv_peer_upsert(slug,load64(cid),load64(pnm),load64(pkd),load64(pcol),load64(pvw),load64(pact),-1);
            srv_broadcast_presence(slug);
            let pb=srv_buf_new(512);
            srv_buf_text(pb,"{\"ok\":true,\"peers\":");srv_append_peers_json(pb,slug);srv_buf_text(pb,"}");
            srv_send_json(fd,"200 OK",load64(pb),load64(pb+8),deadline);
            srv_buf_free(pb);
            srv_buf_free(cid);srv_buf_free(pnm);srv_buf_free(pkd);srv_buf_free(pcol);srv_buf_free(pvw);srv_buf_free(pact);
        }else if srv_eq(sub,"/meta") && srv_eq(m_str,"GET") {
            srv_handle_get_meta(fd,db,table,meta_table,slug,deadline);
        }else if srv_eq(sub,"/meta") && (srv_eq(m_str,"POST") || srv_eq(m_str,"PUT")) {
            let mdesc=srv_buf_new(256);let mtags=srv_buf_new(128);
            let mdom=srv_buf_new(32);let msum=srv_buf_new(128);
            let mname=srv_buf_new(128);
            srv_json_extract_str(body_ptr,content_len,"description",mdesc);
            srv_json_extract_str(body_ptr,content_len,"tags",mtags);
            srv_json_extract_str(body_ptr,content_len,"domain",mdom);
            srv_json_extract_str(body_ptr,content_len,"summary",msum);
            srv_json_extract_str(body_ptr,content_len,"name",mname);
            let rev=srv_upsert_meta(db,meta_table,slug,load64(mdesc),load64(mtags),load64(mdom),load64(msum),0,0,0,0,0);
            if load64(mname+8)>0 {
                // Rename in `projects` table if requested
                let q=flexdb_query(db);
                if q {
                    let res=flexdb_where(q,flexdb_scan(q,table),0,flexdb_eq(),flexdb_text(q,slug));
                    if res && flexdb_count(res)>0 {
                        let row=flexdb_at(res,0);
                        let rowid=flexdb_rowid(row);
                        let bc=flexdb_cell(row,4);
                        let sz=flexdb_bytes(bc);
                        let dbuf=alloc(sz+1);
                        if dbuf>0 && flexdb_blob_read(bc,0,dbuf,sz)==sz {
                            flexdb_query_close(q);q=0;
                            srv_upsert_project(db,table,slug,load64(mname),dbuf,sz);
                        }
                        if dbuf>0 {syscall(11,dbuf,sz+1,0,0,0,0);}
                    }
                    if q {flexdb_query_close(q);}
                }
            }
            let cb=srv_buf_new(128);srv_buf_text(cb,"{\"id\":");srv_buf_json_str(cb,slug,slug_len);srv_buf_text(cb,"}");
            srv_sse_broadcast_raw(0,1,"catalog_update",load64(cb),load64(cb+8));
            srv_buf_free(cb);
            let rb=srv_buf_new(128);srv_buf_text(rb,"{\"ok\":true,\"revision\":");srv_buf_int(rb,rev);srv_buf_text(rb,"}");
            srv_send_json(fd,"200 OK",load64(rb),load64(rb+8),deadline);
            srv_buf_free(rb);srv_buf_free(mdesc);srv_buf_free(mtags);srv_buf_free(mdom);srv_buf_free(msum);srv_buf_free(mname);
        }else if srv_eq(sub,"/thumbnail") && srv_eq(m_str,"GET") {
            srv_handle_get_thumbnail(fd,db,meta_table,slug,deadline);
        }else if srv_eq(sub,"/thumbnail") && (srv_eq(m_str,"PUT") || srv_eq(m_str,"POST")) {
            if content_len<8 || content_len>524288 {
                srv_send_error(fd,"400 Bad Request","Invalid thumbnail size",deadline);
            }else {
                let rev=srv_upsert_meta(db,meta_table,slug,0,0,0,0,0,0,0,body_ptr,content_len);
                if rev {
                    let cb=srv_buf_new(128);srv_buf_text(cb,"{\"id\":");srv_buf_json_str(cb,slug,slug_len);srv_buf_text(cb,"}");
                    srv_sse_broadcast_raw(0,1,"catalog_update",load64(cb),load64(cb+8));
                    srv_buf_free(cb);
                    let rb=srv_buf_new(64);srv_buf_text(rb,"{\"ok\":true}");
                    srv_send_json(fd,"200 OK",load64(rb),load64(rb+8),deadline);
                    srv_buf_free(rb);
                }else {
                    srv_send_error(fd,"500 Internal Server Error","Thumbnail save failed",deadline);
                }
            }
        }else if srv_eq(sub,"/duplicate") && srv_eq(m_str,"POST") {
            let to_b=srv_buf_new(128);
            let has_to=srv_extract_query_param(query_ptr,query_len,"to=",to_b) && load64(to_b+8)>0;
            let sm=srv_scopes_to_mask(load64(auth_scopes_p));
            let src_om=1;let dst_exists=0;let dst_om=1;
            if srv_auth_enabled && (sm&4)==0 {
                src_om=srv_eq(srv_acl_get_owner(db,slug),load64(auth_owner_p));
                if has_to && srv_find_rowid(db,table,load64(to_b))>0 {
                    dst_exists=1;
                    dst_om=srv_eq(srv_acl_get_owner(db,load64(to_b)),load64(auth_owner_p));
                }
            }
            if !srv_policy_can_duplicate(srv_auth_enabled,sm,src_om,dst_exists,dst_om) {
                srv_send_error(fd,"403 Forbidden","Forbidden",deadline);
            }else {
                srv_handle_duplicate(fd,db,table,meta_table,slug,query_ptr,query_len,deadline);
                if has_to && srv_find_rowid(db,table,load64(to_b))>0 {
                    srv_acl_ensure(db,load64(to_b),load64(auth_owner_p));
                }
            }
            srv_buf_free(to_b);
        }else if load8(sub) {
            srv_send_error(fd,"404 Not Found","Unknown project endpoint",deadline);
        }else if srv_eq(m_str,"GET") {
            srv_handle_get_project(fd,db,table,meta_table,slug,deadline);
        }else if srv_eq(m_str,"PUT") || srv_eq(m_str,"POST") {
            let exp_rev=srv_parse_expected_rev(hdr_ptr,hdr_end);
            let st_chk=alloc(16);
            srv_read_meta_fields(db,meta_table,slug,0,0,0,0,st_chk,0,0,st_chk+8);
            let cur_rev_chk=load64(st_chk);if cur_rev_chk<=0 {cur_rev_chk=1;}
            syscall(11,st_chk,16,0,0,0,0);
            let exists_chk=srv_find_rowid(db,table,slug)>0;
            if srv_policy_rev_conflict(exists_chk,exp_rev>=0,exp_rev,cur_rev_chk) {
                let cf=srv_buf_new(128);
                srv_buf_text(cf,"{\"ok\":false,\"error\":\"Revision conflict\",\"currentRevision\":");
                srv_buf_int(cf,cur_rev_chk);srv_buf_text(cf,"}");
                srv_send_json(fd,"409 Conflict",load64(cf),load64(cf+8),deadline);
                srv_buf_free(cf);
            }else {
            let name_buf=srv_buf_new(128);
            if !srv_extract_query_name(query_ptr,query_len,name_buf) {
                srv_extract_header(hdr_ptr,hdr_end,"X-Project-Name",name_buf);
            }
            if load64(name_buf+8)==0 {
                srv_buf_append(name_buf,slug,slug_len);
                srv_buf_text(name_buf,".pcad");
            }
            let auth_b=srv_buf_new(64);let lbl_b=srv_buf_new(128);let cid_b=srv_buf_new(64);
            let dom_b=srv_buf_new(32);let sum_b=srv_buf_new(128);
            let desc_b=srv_buf_new(256);let tags_b=srv_buf_new(128);
            srv_extract_header(hdr_ptr,hdr_end,"X-Author",auth_b);
            srv_extract_header(hdr_ptr,hdr_end,"X-Edit-Label",lbl_b);
            srv_extract_header(hdr_ptr,hdr_end,"X-Client-Id",cid_b);
            srv_extract_header(hdr_ptr,hdr_end,"X-Project-Domain",dom_b);
            srv_extract_header(hdr_ptr,hdr_end,"X-Project-Summary",sum_b);
            srv_extract_header(hdr_ptr,hdr_end,"X-Project-Description",desc_b);
            srv_extract_header(hdr_ptr,hdr_end,"X-Project-Tags",tags_b);

            if exists_chk {srv_rev_snapshot_current(db,table,meta_table,slug);}
            let updated=srv_upsert_project(db,table,slug,load64(name_buf),body_ptr,content_len);
            if !updated {
                srv_send_error(fd,"500 Internal Server Error",flexdb_error(db),deadline);
            }else {
                srv_acl_ensure(db,slug,load64(auth_owner_p));
                let rev=srv_upsert_meta(db,meta_table,slug,load64(desc_b),load64(tags_b),load64(dom_b),load64(sum_b),load64(auth_b),load64(lbl_b),1,0,0);
                if rev<=0 {rev=1;}
                srv_activity_push(slug,rev,updated,load64(auth_b),load64(lbl_b),load64(cid_b));

                // Broadcast live doc_update to room SSE subscribers + catalog_update globally
                let ev=srv_buf_new(512);
                srv_buf_text(ev,"{\"id\":");srv_buf_json_str(ev,slug,slug_len);
                srv_buf_text(ev,",\"name\":");srv_buf_json_str(ev,load64(name_buf),load64(name_buf+8));
                srv_buf_text(ev,",\"revision\":");srv_buf_int(ev,rev);
                srv_buf_text(ev,",\"updatedAt\":");srv_buf_int(ev,updated);
                srv_buf_text(ev,",\"sizeBytes\":");srv_buf_int(ev,content_len);
                let ap=load64(auth_b);if !load8(ap) {ap="You";}
                let lp=load64(lbl_b);if !load8(lp) {lp="Updated";}
                srv_buf_text(ev,",\"author\":");srv_buf_json_str(ev,ap,srv_len(ap));
                srv_buf_text(ev,",\"label\":");srv_buf_json_str(ev,lp,srv_len(lp));
                srv_buf_text(ev,",\"clientId\":");srv_buf_json_str(ev,load64(cid_b),load64(cid_b+8));
                srv_buf_text(ev,",\"activity\":");srv_append_activity_json(ev,slug);
                srv_buf_text(ev,"}");
                srv_sse_broadcast_raw(slug,0,"doc_update",load64(ev),load64(ev+8));
                srv_sse_broadcast_raw(0,1,"catalog_update",load64(ev),load64(ev+8));
                srv_buf_free(ev);

                let resp=srv_buf_new(512);
                srv_buf_text(resp,"{\"ok\":true,\"id\":");
                srv_buf_json_str(resp,slug,slug_len);
                srv_buf_text(resp,",\"name\":");
                srv_buf_json_str(resp,load64(name_buf),load64(name_buf+8));
                srv_buf_text(resp,",\"revision\":");srv_buf_int(resp,rev);
                srv_buf_text(resp,",\"updatedAt\":");srv_buf_int(resp,updated);
                srv_buf_text(resp,",\"sizeBytes\":");srv_buf_int(resp,content_len);
                srv_buf_text(resp,",\"author\":");srv_buf_json_str(resp,ap,srv_len(ap));
                srv_buf_text(resp,",\"lastLabel\":");srv_buf_json_str(resp,lp,srv_len(lp));
                srv_buf_text(resp,"}");
                srv_send_json(fd,"200 OK",load64(resp),load64(resp+8),deadline);
                srv_buf_free(resp);
            }
            srv_buf_free(name_buf);srv_buf_free(auth_b);srv_buf_free(lbl_b);srv_buf_free(cid_b);
            srv_buf_free(dom_b);srv_buf_free(sum_b);srv_buf_free(desc_b);srv_buf_free(tags_b);
            }
        }else if srv_eq(m_str,"DELETE") {
            let del=srv_delete_project(db,table,meta_table,slug);
            if del==0 {srv_send_error(fd,"404 Not Found","Project not found",deadline);}
            else if del<0 {srv_send_error(fd,"500 Internal Server Error",flexdb_error(db),deadline);}
            else {
                let cb=srv_buf_new(128);srv_buf_text(cb,"{\"id\":");srv_buf_json_str(cb,slug,slug_len);srv_buf_text(cb,"}");
                srv_sse_broadcast_raw(0,1,"catalog_update",load64(cb),load64(cb+8));
                srv_buf_free(cb);
                let msg="{\"ok\":true}";
                srv_send_json(fd,"200 OK",msg,srv_len(msg),deadline);
            }
        }else {
            srv_send_error(fd,"405 Method Not Allowed","Method not allowed",deadline);
        }
        srv_buf_free(slug_buf);
    }else if srv_eq(m_str,"GET") && (srv_eq(p_str,"/project") || srv_eq(p_str,"/project/") || srv_starts_with(p_str,"/project/")) {
        let rest=p_str+9;let rest_len=0;
        if p_len>9 {rest_len=p_len-9;}
        if rest_len>0 && load8(rest+rest_len-1)==47 {rest_len=rest_len-1;}
        if rest_len==0 || srv_slug_valid(rest,rest_len) {
            srv_handle_static(fd,web_dir,"/index.html",deadline);
        }else {
            srv_send_error(fd,"404 Not Found","Not found",deadline);
        }
    }else if srv_eq(m_str,"GET") {
        srv_handle_static(fd,web_dir,p_str,deadline);
    }else {
        srv_send_error(fd,"404 Not Found","Not found",deadline);
    }

    if chunked_body {srv_buf_free(chunked_body);}
    srv_buf_free(method);
    srv_buf_free(path);
    srv_buf_free(req);
    return ret_code;
}

fn srv_seed_file(db,table,meta_table,seed_path) {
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
        let dom="3d";
        if srv_ci_contains(load64(slug_buf),load64(slug_buf+8),"puppybot",8) {dom="3d+pcb";}
        srv_upsert_meta(db,meta_table,load64(slug_buf),"", "",dom,"Seeded project","Seed","Initial seed",0,0,0);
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
    let auth_token=0;
    let auth_required=0;
    let pub_url=0;
    let allow_orig=0;
    let pbin="workdir/flexscript/puppycad";
    let timeout_ms=60000;

    let i=1;
    while i<argc {
        let flag=load64(argv+i*8);
        if srv_eq(flag,"--auth-required") {auth_required=1;i=i+1;}
        else if i+1<argc {
            let val=load64(argv+(i+1)*8);
            if srv_eq(flag,"--host") {host=val;}
            else if srv_eq(flag,"--port") {port=val;}
            else if srv_eq(flag,"--db") {db_path=val;}
            else if srv_eq(flag,"--web") {web_dir=val;}
            else if srv_eq(flag,"--auth-token") {auth_token=val;}
            else if srv_eq(flag,"--public-url") {pub_url=val;}
            else if srv_eq(flag,"--allowed-origin") {allow_orig=val;}
            else if srv_eq(flag,"--puppycad-bin") {pbin=val;}
            else if srv_eq(flag,"--tool-timeout-ms") {
                let tv=srv_parse_int(val,srv_len(val));
                if tv>=1000 && tv<=600000 {timeout_ms=tv;}
            }
            i=i+2;
        }else {i=i+1;}
    }

    if !auth_token {auth_token=srv_getenv("PUPPYCAD_AUTH_TOKEN");}
    if !pub_url {pub_url=srv_getenv("PUBLIC_URL");}
    if !allow_orig {allow_orig=srv_getenv("ALLOWED_ORIGIN");}
    let ebin=srv_getenv("PUPPYCAD_BIN");if ebin && load8(ebin) {pbin=ebin;}

    if pub_url && load8(pub_url) {
        let pl=srv_len(pub_url);
        while pl>1 && load8(pub_url+pl-1)==47 {pl=pl-1;}
        let trimmed=alloc(pl+1);srv_copy(trimmed,pub_url,pl);store8(trimmed+pl,0);
        srv_public_url=trimmed;
    }
    if allow_orig && load8(allow_orig) {srv_allowed_origin=allow_orig;}
    srv_puppycad_bin=pbin;
    srv_tool_timeout_ms=timeout_ms;

    // Ignore SIGPIPE so closed client sockets never kill the server.
    let ign=alloc(32);srv_zero(ign,32);store64(ign,1);
    syscall(13,13,ign,0,8,0,0);
    syscall(11,ign,32,0,0,0,0);

    // Block SIGINT (2) and SIGTERM (15) and handle them cleanly via signalfd4.
    let smask=alloc(8);store64(smask,(1<<1)|(1<<14)); // bit (sig-1)
    syscall(14,0,smask,0,8,0,0); // SIG_BLOCK
    let sigfd=syscall(289,-1,smask,8,0x80800,0,0); // signalfd4(SFD_NONBLOCK|SFD_CLOEXEC)
    syscall(11,smask,8,0,0,0,0);

    if !srv_hub_init() || !srv_mcp_init() {
        syscall(1,2,"Server hub/MCP init failed\n",27,0,0,0);
        return 1;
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
    let meta_table=srv_ensure_meta_table(db);
    if !table || !meta_table || !srv_auth_tables_init(db) {
        syscall(1,2,"Failed to initialize FlexDB tables\n",35,0,0,0);
        close_flexdb(db);
        return 1;
    }

    if auth_token && load8(auth_token) {
        srv_auth_enabled=1;
        let mk0=m_mark();
        if !srv_key_upsert(db,auth_token,"admin","Bootstrap Admin Key","projects:read projects:write admin",0) {
            syscall(1,2,"Failed to store bootstrap auth token hash (OpenSSL 3 libcrypto required)\n",75,0,0,0);
            close_flexdb(db);
            return 1;
        }
        m_reset(mk0);
    }else if auth_required {
        srv_auth_enabled=1;
    }

    i=1;
    while i+1<argc {
        let flag=load64(argv+i*8);let val=load64(argv+(i+1)*8);
        if srv_eq(flag,"--seed") {srv_seed_file(db,table,meta_table,val);}
        i=i+2;
    }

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
    srv_buf_text(banner,", multiplayer=sse, mcp=/mcp, auth=");
    if srv_auth_enabled {srv_buf_text(banner,"on");}else {srv_buf_text(banner,"off");}
    srv_buf_text(banner,")\n");
    syscall(1,1,load64(banner),load64(banner+8),0,0,0);
    srv_buf_free(banner);

    let pfds=alloc((SRV_MAX_SLOTS+8)*8);
    let sse_slot_map=alloc((SRV_MAX_SLOTS+8)*8);
    let tmp_probe=alloc(128);
    let last_housekeep=srv_now_ms();
    let last_prune=last_housekeep;
    let running=1;

    while running {
        let nfds=1;
        store64(pfds,(listener&0xffffffff)|(1<<32));
        store64(sse_slot_map,-1);
        let sig_slot=-1;
        if sigfd>=0 {
            sig_slot=nfds;
            store64(pfds+nfds*8,(sigfd&0xffffffff)|(1<<32));
            store64(sse_slot_map+nfds*8,-2);
            nfds=nfds+1;
        }
        let si=0;
        while si<SRV_MAX_SLOTS {
            let s=srv_sse+si*256;
            if load64(s) {
                let sfd=load64(s+8);
                store64(pfds+nfds*8,(sfd&0xffffffff)|(1<<32));
                store64(sse_slot_map+nfds*8,si);
                nfds=nfds+1;
            }
            si=si+1;
        }
        let pr=syscall(7,pfds,nfds,250,0,0,0);
        if pr>0 {
            if sig_slot>=0 && ((load64(pfds+sig_slot*8)>>48)&1) {
                syscall(0,sigfd,tmp_probe,128,0,0,0);
                running=0;
            }
            let lrev=(load64(pfds)>>48)&0xffff;
            if running && (lrev&1) {
                let acc_more=1;
                while acc_more {
                    let client=syscall(288,listener,0,0,0x80800,0,0);
                    if client>=0 {
                        let mk=m_mark();
                        let rc=srv_handle_client(client,db,table,meta_table,web_dir);
                        m_reset(mk);
                        if rc!=2 {tcp_close(client);}
                    }else {acc_more=0;}
                }
            }
            let k=1;
            while k<nfds {
                let slot=load64(sse_slot_map+k*8);
                if slot>=0 {
                    let rev=(load64(pfds+k*8)>>48)&0xffff;
                    if rev {
                        let s=srv_sse+slot*256;
                        let sfd=load64(s+8);
                        let n=syscall(45,sfd,tmp_probe,64,0x40,0,0);
                        if n<=0 && n!=-11 && n!=-4 {
                            store64(s,0);
                            tcp_close(sfd);
                            srv_peer_remove_fd(sfd);
                        }else if rev&24 {
                            store64(s,0);
                            tcp_close(sfd);
                            srv_peer_remove_fd(sfd);
                        }
                    }
                }
                k=k+1;
            }
        }
        let now=srv_now_ms();
        if running && now-last_housekeep>=5000 {
            last_housekeep=now;
            srv_peer_expire(now);
            let pi=0;
            while pi<SRV_MAX_SLOTS {
                let s=srv_sse+pi*256;
                if load64(s) && now-load64(s+24)>=15000 {
                    store64(s+24,now);
                    if !srv_send_nonblock(load64(s+8),": ping\n\n",8) {
                        let sfd=load64(s+8);
                        store64(s,0);
                        tcp_close(sfd);
                        srv_peer_remove_fd(sfd);
                    }
                }
                pi=pi+1;
            }
        }
        if running && now-last_prune>=60000 {
            last_prune=now;
            let mkp=m_mark();
            srv_prune_expired(db,now);
            srv_mcp_session_expire(now);
            m_reset(mkp);
        }
    }
    let ci=0;
    while ci<SRV_MAX_SLOTS {
        let s=srv_sse+ci*256;
        if load64(s) {tcp_close(load64(s+8));store64(s,0);}
        ci=ci+1;
    }
    tcp_close(listener);
    if sigfd>=0 {syscall(3,sigfd,0,0,0,0,0);}
    close_flexdb(db);
    return 0;
}
