// Auth, API Keys, OAuth 2.1 + PKCE + DCR, Project ACLs, Share Links, Revision Snapshots, and Artifacts.
// All secrets (keys, auth codes, access tokens, artifact tokens, share tokens) are stored SHA-256 hashed in FlexDB.

global srv_auth_enabled=0;
global srv_public_url=0;
global srv_allowed_origin=0;

global srv_tbl_keys=0;
global srv_tbl_oauth_clients=0;
global srv_tbl_oauth_codes=0;
global srv_tbl_oauth_tokens=0;
global srv_tbl_acl=0;
global srv_tbl_revisions=0;
global srv_tbl_artifacts=0;

global SRV_MAX_REVISIONS=10;

fn srv_auth_tables_init(db) {
    let t=flexdb_table(db,"api_keys");
    if !t {
        if !flexdb_begin(db) {return 0;}
        let sc=flexdb_schema(db);
        flexdb_column(db,sc,"key_hash",2,0);
        flexdb_column(db,sc,"prefix",2,0);
        flexdb_column(db,sc,"owner_id",2,0);
        flexdb_column(db,sc,"name",2,0);
        flexdb_column(db,sc,"scopes",2,0);
        flexdb_column(db,sc,"created_at",1,0);
        flexdb_column(db,sc,"expires_at",1,0);
        flexdb_column(db,sc,"revoked",1,0);
        t=flexdb_create(db,"api_keys",sc);
        if !t || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    }
    srv_tbl_keys=t;

    t=flexdb_table(db,"oauth_clients");
    if !t {
        if !flexdb_begin(db) {return 0;}
        let sc=flexdb_schema(db);
        flexdb_column(db,sc,"client_id",2,0);
        flexdb_column(db,sc,"client_name",2,0);
        flexdb_column(db,sc,"redirect_uris",2,0);
        flexdb_column(db,sc,"created_at",1,0);
        t=flexdb_create(db,"oauth_clients",sc);
        if !t || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    }
    srv_tbl_oauth_clients=t;

    t=flexdb_table(db,"oauth_codes");
    if !t {
        if !flexdb_begin(db) {return 0;}
        let sc=flexdb_schema(db);
        flexdb_column(db,sc,"code_hash",2,0);
        flexdb_column(db,sc,"client_id",2,0);
        flexdb_column(db,sc,"owner_id",2,0);
        flexdb_column(db,sc,"redirect_uri",2,0);
        flexdb_column(db,sc,"code_challenge",2,0);
        flexdb_column(db,sc,"scope",2,0);
        flexdb_column(db,sc,"expires_at",1,0);
        flexdb_column(db,sc,"used",1,0);
        t=flexdb_create(db,"oauth_codes",sc);
        if !t || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    }
    srv_tbl_oauth_codes=t;

    t=flexdb_table(db,"oauth_tokens");
    if !t {
        if !flexdb_begin(db) {return 0;}
        let sc=flexdb_schema(db);
        flexdb_column(db,sc,"token_hash",2,0);
        flexdb_column(db,sc,"client_id",2,0);
        flexdb_column(db,sc,"owner_id",2,0);
        flexdb_column(db,sc,"scope",2,0);
        flexdb_column(db,sc,"expires_at",1,0);
        flexdb_column(db,sc,"revoked",1,0);
        t=flexdb_create(db,"oauth_tokens",sc);
        if !t || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    }
    srv_tbl_oauth_tokens=t;

    t=flexdb_table(db,"project_acl");
    if !t {
        if !flexdb_begin(db) {return 0;}
        let sc=flexdb_schema(db);
        flexdb_column(db,sc,"slug",2,0);
        flexdb_column(db,sc,"owner_id",2,0);
        flexdb_column(db,sc,"share_token_hash",2,0);
        flexdb_column(db,sc,"created_at",1,0);
        t=flexdb_create(db,"project_acl",sc);
        if !t || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    }
    srv_tbl_acl=t;

    t=flexdb_table(db,"project_revisions");
    if !t {
        if !flexdb_begin(db) {return 0;}
        let sc=flexdb_schema(db);
        flexdb_column(db,sc,"rev_key",2,0);
        flexdb_column(db,sc,"slug",2,0);
        flexdb_column(db,sc,"revision",1,0);
        flexdb_column(db,sc,"created_at",1,0);
        flexdb_column(db,sc,"author",2,0);
        flexdb_column(db,sc,"label",2,0);
        flexdb_column(db,sc,"data",3,0);
        t=flexdb_create(db,"project_revisions",sc);
        if !t || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    }
    srv_tbl_revisions=t;

    t=flexdb_table(db,"artifacts");
    if !t {
        if !flexdb_begin(db) {return 0;}
        let sc=flexdb_schema(db);
        flexdb_column(db,sc,"token_hash",2,0);
        flexdb_column(db,sc,"slug",2,0);
        flexdb_column(db,sc,"owner_id",2,0);
        flexdb_column(db,sc,"filename",2,0);
        flexdb_column(db,sc,"mime",2,0);
        flexdb_column(db,sc,"sha256",2,0);
        flexdb_column(db,sc,"size_bytes",1,0);
        flexdb_column(db,sc,"created_at",1,0);
        flexdb_column(db,sc,"expires_at",1,0);
        flexdb_column(db,sc,"data",3,0);
        t=flexdb_create(db,"artifacts",sc);
        if !t || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    }
    srv_tbl_artifacts=t;
    return 1;
}

fn srv_cell_to_cstr(cell) {
    let n=flexdb_bytes(cell);
    if n<=0 {return "";}
    return m_slice(load64(cell+8),n);
}

fn srv_scope_has(scopes,wanted) {
    if !scopes || !wanted {return 0;}
    let wlen=srv_len(wanted);
    let i=0;
    while load8(scopes+i) {
        while load8(scopes+i)==32 {i=i+1;}
        let start=i;
        while load8(scopes+i) && load8(scopes+i)!=32 {i=i+1;}
        let tlen=i-start;
        if tlen==wlen && srv_const_eq(scopes+start,tlen,wanted,wlen) {return 1;}
        if tlen==5 && srv_const_eq(scopes+start,5,"admin",5) {return 1;}
    }
    return 0;
}

fn srv_scope_contains_exact(scopes,wanted) {
    if !scopes || !wanted {return 0;}
    let wlen=srv_len(wanted);
    let i=0;
    while load8(scopes+i) {
        while load8(scopes+i)==32 {i=i+1;}
        let start=i;
        while load8(scopes+i) && load8(scopes+i)!=32 {i=i+1;}
        let tlen=i-start;
        if tlen==wlen && srv_const_eq(scopes+start,tlen,wanted,wlen) {return 1;}
    }
    return 0;
}

fn srv_scopes_to_mask(scopes) {
    let m=0;
    if srv_scope_contains_exact(scopes,"projects:read") {m=m|1;}
    if srv_scope_contains_exact(scopes,"projects:write") {m=m|2;}
    if srv_scope_contains_exact(scopes,"admin") {m=m|4;}
    return m;
}

fn srv_mask_to_scopes(mask) {
    if (mask&4)!=0 {return "projects:read projects:write admin";}
    if (mask&3)==3 {return "projects:read projects:write";}
    if (mask&1)!=0 {return "projects:read";}
    if (mask&2)!=0 {return "projects:write";}
    return 0;
}

fn srv_oauth_intersect_scopes(requested,granted) {
    let has_req=requested!=0 && load8(requested)!=0;
    let m=srv_policy_oauth_intersect(srv_scopes_to_mask(requested),has_req,srv_scopes_to_mask(granted));
    return srv_mask_to_scopes(m);
}

fn srv_public_base(hdr_ptr,hdr_end) {
    if srv_public_url && load8(srv_public_url) {return srv_public_url;}
    let h=srv_buf_new(128);
    let host="127.0.0.1:8080";
    if srv_extract_header(hdr_ptr,hdr_end,"Host",h) && load64(h+8)>0 {
        host=m_slice(load64(h),load64(h+8));
    }
    srv_buf_free(h);
    return m_cat("http://",host);
}

fn srv_html_escape(s) {
    let b=m_buffer();
    let i=0;
    while s && load8(s+i) {
        let c=load8(s+i);
        if c==38 {m_text(b,"&amp;");}
        else if c==60 {m_text(b,"&lt;");}
        else if c==62 {m_text(b,"&gt;");}
        else if c==34 {m_text(b,"&quot;");}
        else if c==39 {m_text(b,"&#39;");}
        else {m_append(b,s+i,1);}
        i=i+1;
    }
    return m_data(b);
}

fn srv_url_encode(s) {
    let b=m_buffer();
    let hex="0123456789ABCDEF";
    let i=0;
    while s && load8(s+i) {
        let c=load8(s+i);
        let ok=(c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) || c==45 || c==95 || c==46 || c==126;
        if ok {m_append(b,s+i,1);}
        else {
            m_text(b,"%");
            m_append(b,hex+((c>>4)&15),1);
            m_append(b,hex+(c&15),1);
        }
        i=i+1;
    }
    return m_data(b);
}

// --- API keys ---
fn srv_key_upsert(db,raw_token,owner_id,name,scopes,expires_at) {
    let tlen=srv_len(raw_token);
    if tlen<8 {return 0;}
    let h=srv_sha256_hex(raw_token,tlen);
    if !h {return 0;}
    let plen=tlen;if plen>12 {plen=12;}
    let prefix=m_slice(raw_token,plen);
    let now=srv_now_ms();

    let existing=0;
    let q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_keys),0,flexdb_eq(),flexdb_text(q,h));
        if res && flexdb_count(res)>0 {existing=flexdb_rowid(flexdb_at(res,0));}
        flexdb_query_close(q);
    }
    if !flexdb_begin(db) {return 0;}
    let v=flexdb_values(db);
    flexdb_add(db,v,flexdb_text(db,h));
    flexdb_add(db,v,flexdb_text(db,prefix));
    flexdb_add(db,v,flexdb_text(db,owner_id));
    flexdb_add(db,v,flexdb_text(db,name));
    flexdb_add(db,v,flexdb_text(db,scopes));
    flexdb_add(db,v,flexdb_int(db,now));
    flexdb_add(db,v,flexdb_int(db,expires_at));
    flexdb_add(db,v,flexdb_int(db,0));
    let ok=0;
    if existing>0 {ok=flexdb_update(srv_tbl_keys,existing,v);}
    else {ok=flexdb_insert(srv_tbl_keys,v)!=0;}
    if !ok || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    return prefix;
}

fn srv_verify_token_str(db,tok,tlen,out_owner,out_scopes,keys_only) {
    if !tok || tlen<8 {return 0;}
    let h=srv_sha256_hex(tok,tlen);
    if !h {return 0;}
    let now=srv_now_ms();

    let q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_keys),0,flexdb_eq(),flexdb_text(q,h));
        if res && flexdb_count(res)>0 {
            let row=flexdb_at(res,0);
            let stored_h=srv_cell_to_cstr(flexdb_cell(row,0));
            let exp=flexdb_word(flexdb_cell(row,6));
            let rev=flexdb_word(flexdb_cell(row,7));
            if rev==0 && (exp==0 || now<exp) && srv_const_eq(stored_h,srv_len(stored_h),h,64) {
                if out_owner {store64(out_owner,srv_cell_to_cstr(flexdb_cell(row,2)));}
                if out_scopes {store64(out_scopes,srv_cell_to_cstr(flexdb_cell(row,4)));}
                flexdb_query_close(q);
                return 1;
            }
        }
        flexdb_query_close(q);
    }
    if keys_only {return 0;}

    q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_oauth_tokens),0,flexdb_eq(),flexdb_text(q,h));
        if res && flexdb_count(res)>0 {
            let row=flexdb_at(res,0);
            let stored_h=srv_cell_to_cstr(flexdb_cell(row,0));
            let exp=flexdb_word(flexdb_cell(row,4));
            let rev=flexdb_word(flexdb_cell(row,5));
            if rev==0 && (exp==0 || now<exp) && srv_const_eq(stored_h,srv_len(stored_h),h,64) {
                if out_owner {store64(out_owner,srv_cell_to_cstr(flexdb_cell(row,2)));}
                if out_scopes {store64(out_scopes,srv_cell_to_cstr(flexdb_cell(row,3)));}
                flexdb_query_close(q);
                return 1;
            }
        }
        flexdb_query_close(q);
    }
    return 0;
}

fn srv_extract_cookie_token(hdr_ptr,hdr_end,out_buf) {
    let ck=srv_buf_new(256);
    if !srv_extract_header(hdr_ptr,hdr_end,"Cookie",ck) {
        srv_buf_free(ck);return 0;
    }
    let s=load64(ck);let n=load64(ck+8);
    let pos=0;
    while pos<n {
        while pos<n && (load8(s+pos)==32 || load8(s+pos)==59) {pos=pos+1;}
        let semi=pos;
        while semi<n && load8(s+semi)!=59 {semi=semi+1;}
        if semi-pos>15 && srv_starts_with(s+pos,"puppycad_token=") {
            let vlen=semi-pos-15;
            if vlen>0 {
                srv_buf_append(out_buf,s+pos+15,vlen);
                srv_buf_free(ck);
                return 1;
            }
        }
        pos=semi+1;
    }
    srv_buf_free(ck);
    return 0;
}

fn srv_extract_req_token(hdr_ptr,hdr_end,out_buf) {
    let auth=srv_buf_new(256);
    if srv_extract_header(hdr_ptr,hdr_end,"Authorization",auth) {
        let s=load64(auth);let n=load64(auth+8);
        if n>7 && srv_ci_starts_with(s,n,"Bearer ") {
            let v=s+7;let vl=n-7;
            while vl>0 && load8(v)==32 {v=v+1;vl=vl-1;}
            if vl>0 {
                srv_buf_append(out_buf,v,vl);
                srv_buf_free(auth);
                return 1;
            }
        }
    }
    srv_buf_free(auth);
    return srv_extract_cookie_token(hdr_ptr,hdr_end,out_buf);
}

fn srv_authenticate(db,hdr_ptr,hdr_end,out_owner,out_scopes) {
    if !srv_auth_enabled {
        if out_owner {store64(out_owner,"default");}
        if out_scopes {store64(out_scopes,"projects:read projects:write admin");}
        return 1;
    }
    let tb=srv_buf_new(256);
    let ok=0;
    if srv_extract_req_token(hdr_ptr,hdr_end,tb) {
        ok=srv_verify_token_str(db,load64(tb),load64(tb+8),out_owner,out_scopes,0);
    }
    srv_buf_free(tb);
    return ok;
}

fn srv_send_unauthorized(fd,hdr_ptr,hdr_end,deadline) {
    let base=srv_public_base(hdr_ptr,hdr_end);
    let eh=m_cat("WWW-Authenticate: Bearer resource_metadata=\"",m_cat(base,"/.well-known/oauth-protected-resource\"\r\n"));
    let body="{\"ok\":false,\"error\":\"Unauthorized\"}";
    return srv_send_response(fd,"401 Unauthorized","application/json; charset=utf-8",eh,body,srv_len(body),deadline);
}

// --- Project ACL & Share Tokens ---
fn srv_acl_get_owner(db,slug) {
    let owner="";
    let q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_acl),0,flexdb_eq(),flexdb_text(q,slug));
        if res && flexdb_count(res)>0 {
            owner=srv_cell_to_cstr(flexdb_cell(flexdb_at(res,0),1));
        }
        flexdb_query_close(q);
    }
    if !load8(owner) {return "admin";}
    return owner;
}

fn srv_acl_ensure(db,slug,owner_id) {
    let q=flexdb_query(db);
    let found=0;
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_acl),0,flexdb_eq(),flexdb_text(q,slug));
        if res && flexdb_count(res)>0 {found=1;}
        flexdb_query_close(q);
    }
    if found {return 1;}
    if !flexdb_begin(db) {return 0;}
    let v=flexdb_values(db);
    flexdb_add(db,v,flexdb_text(db,slug));
    flexdb_add(db,v,flexdb_text(db,owner_id));
    flexdb_add(db,v,flexdb_text(db,""));
    flexdb_add(db,v,flexdb_int(db,srv_now_ms()));
    let ok=flexdb_insert(srv_tbl_acl,v)!=0;
    if !ok || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    return 1;
}

fn srv_project_can_access(db,slug,owner_id,scopes,is_write) {
    let sm=srv_scopes_to_mask(scopes);
    let owner_matches=0;
    if srv_auth_enabled && (sm&4)==0 {
        let p_owner=srv_acl_get_owner(db,slug);
        owner_matches=srv_eq(p_owner,owner_id);
    }
    return srv_policy_can_access_project(srv_auth_enabled,sm,owner_matches,is_write);
}

fn srv_acl_set_share(db,slug,owner_id) {
    let tok=srv_random_token("pcad_sh_",24);
    if !tok {return 0;}
    let h=srv_sha256_hex(tok,srv_len(tok));
    if !h {return 0;}
    let existing=0;let cur_owner=owner_id;let created=srv_now_ms();
    let q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_acl),0,flexdb_eq(),flexdb_text(q,slug));
        if res && flexdb_count(res)>0 {
            let row=flexdb_at(res,0);
            existing=flexdb_rowid(row);
            cur_owner=srv_cell_to_cstr(flexdb_cell(row,1));
            created=flexdb_word(flexdb_cell(row,3));
        }
        flexdb_query_close(q);
    }
    if !flexdb_begin(db) {return 0;}
    let v=flexdb_values(db);
    flexdb_add(db,v,flexdb_text(db,slug));
    flexdb_add(db,v,flexdb_text(db,cur_owner));
    flexdb_add(db,v,flexdb_text(db,h));
    flexdb_add(db,v,flexdb_int(db,created));
    let ok=0;
    if existing>0 {ok=flexdb_update(srv_tbl_acl,existing,v);}
    else {ok=flexdb_insert(srv_tbl_acl,v)!=0;}
    if !ok || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    return tok;
}

fn srv_acl_find_by_share(db,tok) {
    let tlen=srv_len(tok);
    if tlen<8 {return 0;}
    let h=srv_sha256_hex(tok,tlen);
    if !h {return 0;}
    let slug=0;
    let q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_acl),2,flexdb_eq(),flexdb_text(q,h));
        if res && flexdb_count(res)>0 {
            let row=flexdb_at(res,0);
            let sh=srv_cell_to_cstr(flexdb_cell(row,2));
            if srv_const_eq(sh,srv_len(sh),h,64) {
                slug=srv_cell_to_cstr(flexdb_cell(row,0));
            }
        }
        flexdb_query_close(q);
    }
    return slug;
}

fn srv_acl_delete(db,slug) {
    let rid=srv_find_rowid(db,srv_tbl_acl,slug);
    if rid<=0 {return 0;}
    if flexdb_begin(db) {
        if !flexdb_delete(srv_tbl_acl,rid) || !flexdb_commit(db) {flexdb_rollback(db);}
    }
    return 1;
}

// --- Revision Snapshots (keep last SRV_MAX_REVISIONS per project) ---
fn srv_rev_snapshot_current(db,table,meta_table,slug) {
    let q=flexdb_query(db);
    if !q {return 0;}
    let res=flexdb_where(q,flexdb_scan(q,table),0,flexdb_eq(),flexdb_text(q,slug));
    if !res || flexdb_count(res)==0 {flexdb_query_close(q);return 0;}
    let row=flexdb_at(res,0);
    let bc=flexdb_cell(row,4);
    let sz=flexdb_bytes(bc);
    if sz<=0 || sz>33554432 {flexdb_query_close(q);return 0;}
    let dbuf=alloc(sz+1);
    if dbuf<=0 || flexdb_blob_read(bc,0,dbuf,sz)!=sz {
        if dbuf>0 {syscall(11,dbuf,sz+1,0,0,0,0);}
        flexdb_query_close(q);
        return 0;
    }
    let ts=flexdb_word(flexdb_cell(row,2));
    flexdb_query_close(q);

    let auth_b=srv_buf_new(64);let lbl_b=srv_buf_new(128);
    let st_buf=alloc(16);
    srv_read_meta_fields(db,meta_table,slug,0,0,0,0,st_buf,auth_b,lbl_b,st_buf+8);
    let rev=load64(st_buf);if rev<=0 {rev=1;}
    syscall(11,st_buf,16,0,0,0,0);

    let rkey=m_cat(slug,m_cat("@",m_int(rev)));
    let existing=srv_find_rowid(db,srv_tbl_revisions,rkey);
    let ok=0;
    if flexdb_begin(db) {
        let v=flexdb_values(db);
        flexdb_add(db,v,flexdb_text(db,rkey));
        flexdb_add(db,v,flexdb_text(db,slug));
        flexdb_add(db,v,flexdb_int(db,rev));
        flexdb_add(db,v,flexdb_int(db,ts));
        let ap=load64(auth_b);if !load8(ap) {ap="You";}
        let lp=load64(lbl_b);if !load8(lp) {lp="Saved";}
        flexdb_add(db,v,flexdb_text(db,ap));
        flexdb_add(db,v,flexdb_text(db,lp));
        let blob=flexdb_blob(db,dbuf,sz);
        if blob {
            flexdb_add(db,v,blob);
            if existing>0 {ok=flexdb_update(srv_tbl_revisions,existing,v);}
            else {ok=flexdb_insert(srv_tbl_revisions,v)!=0;}
        }
        if ok && !flexdb_commit(db) {flexdb_rollback(db);ok=0;}
        else if !ok {flexdb_rollback(db);}
    }
    srv_buf_free(auth_b);srv_buf_free(lbl_b);
    syscall(11,dbuf,sz+1,0,0,0,0);

    // Prune oldest snapshots beyond SRV_MAX_REVISIONS.
    let count=0;let min_rev=999999999;let min_rid=0;
    q=flexdb_query(db);
    if q {
        res=flexdb_where(q,flexdb_scan(q,srv_tbl_revisions),1,flexdb_eq(),flexdb_text(q,slug));
        if res {
            count=flexdb_count(res);
            let i=0;
            while i<count {
                let r=flexdb_at(res,i);
                let rv=flexdb_word(flexdb_cell(r,2));
                if rv<min_rev {min_rev=rv;min_rid=flexdb_rowid(r);}
                i=i+1;
            }
        }
        flexdb_query_close(q);
    }
    if count>SRV_MAX_REVISIONS && min_rid>0 {
        if flexdb_begin(db) {
            if !flexdb_delete(srv_tbl_revisions,min_rid) || !flexdb_commit(db) {flexdb_rollback(db);}
        }
    }
    return ok;
}

fn srv_revisions_json(db,table,meta_table,slug) {
    let arr=j_array();
    let q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_revisions),1,flexdb_eq(),flexdb_text(q,slug));
        if res {
            let cnt=flexdb_count(res);let i=0;
            while i<cnt {
                let r=flexdb_at(res,i);
                let o=j_object();
                j_add(o,"revision",j_number(flexdb_word(flexdb_cell(r,2))));
                j_add(o,"updatedAt",j_number(flexdb_word(flexdb_cell(r,3))));
                j_add(o,"author",j_text(srv_cell_to_cstr(flexdb_cell(r,4))));
                j_add(o,"label",j_text(srv_cell_to_cstr(flexdb_cell(r,5))));
                j_add(arr,0,o);
                i=i+1;
            }
        }
        flexdb_query_close(q);
    }
    let st_buf=alloc(16);
    srv_read_meta_fields(db,meta_table,slug,0,0,0,0,st_buf,0,0,st_buf+8);
    let cur_rev=load64(st_buf);if cur_rev<=0 {cur_rev=1;}
    syscall(11,st_buf,16,0,0,0,0);
    let out=j_object();
    j_add(out,"ok",j_new(5,1));
    j_add(out,"project",j_text(slug));
    j_add(out,"currentRevision",j_number(cur_rev));
    j_add(out,"snapshots",arr);
    return j_encode(out);
}

fn srv_revert_project(db,table,meta_table,slug,target_rev,actor_name,out_new_rev) {
    let rkey=m_cat(slug,m_cat("@",m_int(target_rev)));
    let q=flexdb_query(db);
    if !q {return 0;}
    let res=flexdb_where(q,flexdb_scan(q,srv_tbl_revisions),0,flexdb_eq(),flexdb_text(q,rkey));
    if !res || flexdb_count(res)==0 {flexdb_query_close(q);return -1;}
    let row=flexdb_at(res,0);
    let bc=flexdb_cell(row,6);
    let sz=flexdb_bytes(bc);
    let dbuf=alloc(sz+1);
    if dbuf<=0 || flexdb_blob_read(bc,0,dbuf,sz)!=sz {
        if dbuf>0 {syscall(11,dbuf,sz+1,0,0,0,0);}
        flexdb_query_close(q);return 0;
    }
    flexdb_query_close(q);

    // Fetch current project filename.
    let pname=m_cat(slug,".pcad");
    q=flexdb_query(db);
    if q {
        res=flexdb_where(q,flexdb_scan(q,table),0,flexdb_eq(),flexdb_text(q,slug));
        if res && flexdb_count(res)>0 {
            pname=srv_cell_to_cstr(flexdb_cell(flexdb_at(res,0),1));
        }
        flexdb_query_close(q);
    }

    srv_rev_snapshot_current(db,table,meta_table,slug);
    let updated=srv_upsert_project(db,table,slug,pname,dbuf,sz);
    syscall(11,dbuf,sz+1,0,0,0,0);
    if !updated {return 0;}
    let lbl=m_cat("Reverted to rev ",m_int(target_rev));
    let ap=actor_name;if !ap || !load8(ap) {ap="You";}
    let rev=srv_upsert_meta(db,meta_table,slug,0,0,0,0,ap,lbl,1,0,0);
    if rev<=0 {rev=1;}
    if out_new_rev {store64(out_new_rev,rev);}
    srv_activity_push(slug,rev,updated,ap,lbl,"revert");

    let ev=srv_buf_new(512);
    srv_buf_text(ev,"{\"id\":");srv_buf_json_str(ev,slug,srv_len(slug));
    srv_buf_text(ev,",\"name\":");srv_buf_json_str(ev,pname,srv_len(pname));
    srv_buf_text(ev,",\"revision\":");srv_buf_int(ev,rev);
    srv_buf_text(ev,",\"updatedAt\":");srv_buf_int(ev,updated);
    srv_buf_text(ev,",\"sizeBytes\":");srv_buf_int(ev,sz);
    srv_buf_text(ev,",\"author\":");srv_buf_json_str(ev,ap,srv_len(ap));
    srv_buf_text(ev,",\"label\":");srv_buf_json_str(ev,lbl,srv_len(lbl));
    srv_buf_text(ev,",\"clientId\":\"revert\"");
    srv_buf_text(ev,",\"activity\":");srv_append_activity_json(ev,slug);
    srv_buf_text(ev,"}");
    srv_sse_broadcast_raw(slug,0,"doc_update",load64(ev),load64(ev+8));
    srv_sse_broadcast_raw(0,1,"catalog_update",load64(ev),load64(ev+8));
    srv_buf_free(ev);
    return 1;
}

// --- Artifacts (signed-token short-lived exports) ---
fn srv_artifact_store(db,slug,owner_id,filename,mime,data_ptr,data_len,ttl_ms,out_sha) {
    let tok=srv_random_token("pcad_art_",24);
    if !tok {return 0;}
    let th=srv_sha256_hex(tok,srv_len(tok));
    let sha=srv_sha256_hex(data_ptr,data_len);
    if !th || !sha {return 0;}
    let now=srv_now_ms();
    if !flexdb_begin(db) {return 0;}
    let v=flexdb_values(db);
    flexdb_add(db,v,flexdb_text(db,th));
    flexdb_add(db,v,flexdb_text(db,slug));
    flexdb_add(db,v,flexdb_text(db,owner_id));
    flexdb_add(db,v,flexdb_text(db,filename));
    flexdb_add(db,v,flexdb_text(db,mime));
    flexdb_add(db,v,flexdb_text(db,sha));
    flexdb_add(db,v,flexdb_int(db,data_len));
    flexdb_add(db,v,flexdb_int(db,now));
    flexdb_add(db,v,flexdb_int(db,now+ttl_ms));
    let blob=flexdb_blob(db,data_ptr,data_len);
    if !blob {flexdb_rollback(db);return 0;}
    flexdb_add(db,v,blob);
    let ok=flexdb_insert(srv_tbl_artifacts,v)!=0;
    if !ok || !flexdb_commit(db) {flexdb_rollback(db);return 0;}
    if out_sha {store64(out_sha,sha);}
    return tok;
}

fn srv_handle_get_artifact(fd,db,tok,deadline) {
    let tlen=srv_len(tok);
    if tlen<8 {return srv_send_error(fd,"404 Not Found","Artifact not found",deadline);}
    let th=srv_sha256_hex(tok,tlen);
    if !th {return srv_send_error(fd,"500 Internal Server Error","Hash error",deadline);}
    let now=srv_now_ms();
    let q=flexdb_query(db);if !q {return srv_send_error(fd,"500 Internal Server Error","Query failed",deadline);}
    let res=flexdb_where(q,flexdb_scan(q,srv_tbl_artifacts),0,flexdb_eq(),flexdb_text(q,th));
    if !res || flexdb_count(res)==0 {
        flexdb_query_close(q);
        return srv_send_error(fd,"404 Not Found","Artifact not found",deadline);
    }
    let row=flexdb_at(res,0);
    let stored_h=srv_cell_to_cstr(flexdb_cell(row,0));
    let exp=flexdb_word(flexdb_cell(row,8));
    if !srv_const_eq(stored_h,srv_len(stored_h),th,64) || (exp>0 && now>=exp) {
        flexdb_query_close(q);
        return srv_send_error(fd,"404 Not Found","Artifact expired",deadline);
    }
    let fname=srv_cell_to_cstr(flexdb_cell(row,3));
    let mime=srv_cell_to_cstr(flexdb_cell(row,4));
    let bc=flexdb_cell(row,9);
    let sz=flexdb_bytes(bc);
    let buf=alloc(sz+1);
    if buf<=0 {flexdb_query_close(q);return srv_send_error(fd,"500 Internal Server Error","Out of memory",deadline);}
    let got=flexdb_blob_read(bc,0,buf,sz);
    flexdb_query_close(q);
    let ok=0;
    if got==sz {
        let hdr=m_cat("Content-Disposition: attachment; filename=\"",m_cat(fname,"\"\r\nX-Content-Type-Options: nosniff\r\n"));
        ok=srv_send_response(fd,"200 OK",mime,hdr,buf,sz,deadline);
    }else {
        ok=srv_send_error(fd,"500 Internal Server Error","Artifact read failed",deadline);
    }
    syscall(11,buf,sz+1,0,0,0,0);
    return ok;
}

// Prune expired artifacts, oauth_codes, and oauth_tokens during housekeeping.
fn srv_prune_expired(db,now) {
    let tbls=alloc(24);store64(tbls,srv_tbl_artifacts);store64(tbls+8,srv_tbl_oauth_codes);store64(tbls+16,srv_tbl_oauth_tokens);
    let exp_cols=alloc(24);store64(exp_cols,8);store64(exp_cols+8,6);store64(exp_cols+16,4);
    let ti=0;
    while ti<3 {
        let tbl=load64(tbls+ti*8);let ec=load64(exp_cols+ti*8);
        let rids=alloc(64*8);let rn=0;
        let q=flexdb_query(db);
        if q {
            let res=flexdb_scan(q,tbl);
            if res {
                let cnt=flexdb_count(res);let i=0;
                while i<cnt && rn<64 {
                    let row=flexdb_at(res,i);
                    let exp=flexdb_word(flexdb_cell(row,ec));
                    if exp>0 && now>=exp {store64(rids+rn*8,flexdb_rowid(row));rn=rn+1;}
                    i=i+1;
                }
            }
            flexdb_query_close(q);
        }
        let k=0;
        while k<rn {
            if flexdb_begin(db) {
                if !flexdb_delete(tbl,load64(rids+k*8)) || !flexdb_commit(db) {flexdb_rollback(db);}
            }
            k=k+1;
        }
        syscall(11,rids,64*8,0,0,0,0);
        ti=ti+1;
    }
    syscall(11,tbls,24,0,0,0,0);
    syscall(11,exp_cols,24,0,0,0,0);
    return 1;
}

// --- OAuth 2.1 + PKCE + Dynamic Client Registration ---
fn srv_oauth_redirect_ok(uri) {
    if !uri {return 0;}
    let n=srv_len(uri);
    if n>4096 {return 0;}
    return srv_oauth_redirect_ok_checked(uri,n);
}

fn srv_oauth_client_lookup(db,client_id,out_name,out_uris) {
    let q=flexdb_query(db);if !q {return 0;}
    let res=flexdb_where(q,flexdb_scan(q,srv_tbl_oauth_clients),0,flexdb_eq(),flexdb_text(q,client_id));
    let found=0;
    if res && flexdb_count(res)>0 {
        let row=flexdb_at(res,0);
        if out_name {store64(out_name,srv_cell_to_cstr(flexdb_cell(row,1)));}
        if out_uris {store64(out_uris,srv_cell_to_cstr(flexdb_cell(row,2)));}
        found=1;
    }
    flexdb_query_close(q);
    return found;
}

fn srv_oauth_uri_in_list(uris_json,target) {
    let arr=j_parse(uris_json);
    if !arr || j_kind(arr)!=3 {return 0;}
    let item=load64(arr+16);
    while item {
        if j_kind(item)==2 && srv_eq(j_value(item),target) {return 1;}
        item=load64(item+24);
    }
    return 0;
}

fn srv_handle_oauth_well_known_resource(fd,hdr_ptr,hdr_end,deadline) {
    let base=srv_public_base(hdr_ptr,hdr_end);
    let obj=j_object();
    j_add(obj,"resource",j_text(m_cat(base,"/mcp")));
    let as_arr=j_array();j_add(as_arr,0,j_text(base));j_add(obj,"authorization_servers",as_arr);
    let sc=j_array();j_add(sc,0,j_text("projects:read"));j_add(sc,0,j_text("projects:write"));j_add(obj,"scopes_supported",sc);
    let bm=j_array();j_add(bm,0,j_text("header"));j_add(obj,"bearer_methods_supported",bm);
    let s=j_encode(obj);
    return srv_send_json(fd,"200 OK",s,srv_len(s),deadline);
}

fn srv_handle_oauth_well_known_server(fd,hdr_ptr,hdr_end,deadline) {
    let base=srv_public_base(hdr_ptr,hdr_end);
    let obj=j_object();
    j_add(obj,"issuer",j_text(base));
    j_add(obj,"authorization_endpoint",j_text(m_cat(base,"/oauth/authorize")));
    j_add(obj,"token_endpoint",j_text(m_cat(base,"/oauth/token")));
    j_add(obj,"registration_endpoint",j_text(m_cat(base,"/oauth/register")));
    let rt=j_array();j_add(rt,0,j_text("code"));j_add(obj,"response_types_supported",rt);
    let gt=j_array();j_add(gt,0,j_text("authorization_code"));j_add(obj,"grant_types_supported",gt);
    let cm=j_array();j_add(cm,0,j_text("S256"));j_add(obj,"code_challenge_methods_supported",cm);
    let am=j_array();j_add(am,0,j_text("none"));j_add(obj,"token_endpoint_auth_methods_supported",am);
    let sc=j_array();j_add(sc,0,j_text("projects:read"));j_add(sc,0,j_text("projects:write"));j_add(obj,"scopes_supported",sc);
    let s=j_encode(obj);
    return srv_send_json(fd,"200 OK",s,srv_len(s),deadline);
}

fn srv_handle_oauth_register(fd,db,body_ptr,body_len,deadline) {
    if body_len<=0 {return srv_send_error(fd,"400 Bad Request","Missing request body",deadline);}
    let obj=j_parse(m_slice(body_ptr,body_len));
    if !obj || j_kind(obj)!=4 {return srv_send_error(fd,"400 Bad Request","Invalid JSON",deadline);}
    let cname=j_string(obj,"client_name");
    if !load8(cname) {cname="MCP Client";}
    let uris=j_get(obj,"redirect_uris");
    if !uris || j_kind(uris)!=3 || !load64(uris+16) {
        return srv_send_error(fd,"400 Bad Request","redirect_uris array required",deadline);
    }
    let item=load64(uris+16);
    while item {
        if j_kind(item)!=2 || !srv_oauth_redirect_ok(j_value(item)) {
            return srv_send_error(fd,"400 Bad Request","Invalid redirect_uri scheme",deadline);
        }
        item=load64(item+24);
    }
    let cid=srv_random_token("pcad_cli_",16);
    if !cid {return srv_send_error(fd,"500 Internal Server Error","Entropy failure",deadline);}
    let uris_str=j_encode(uris);
    if !flexdb_begin(db) {return srv_send_error(fd,"500 Internal Server Error","DB error",deadline);}
    let v=flexdb_values(db);
    flexdb_add(db,v,flexdb_text(db,cid));
    flexdb_add(db,v,flexdb_text(db,cname));
    flexdb_add(db,v,flexdb_text(db,uris_str));
    flexdb_add(db,v,flexdb_int(db,srv_now_ms()));
    let ok=flexdb_insert(srv_tbl_oauth_clients,v)!=0;
    if !ok || !flexdb_commit(db) {
        flexdb_rollback(db);
        return srv_send_error(fd,"500 Internal Server Error","Client registration failed",deadline);
    }
    let resp=j_object();
    j_add(resp,"client_id",j_text(cid));
    j_add(resp,"client_name",j_text(cname));
    j_add(resp,"redirect_uris",uris);
    j_add(resp,"token_endpoint_auth_method",j_text("none"));
    let gt=j_array();j_add(gt,0,j_text("authorization_code"));j_add(resp,"grant_types",gt);
    let rt=j_array();j_add(rt,0,j_text("code"));j_add(resp,"response_types",rt);
    let rs=j_encode(resp);
    return srv_send_json(fd,"201 Created",rs,srv_len(rs),deadline);
}

fn srv_handle_oauth_authorize_get(fd,db,query_ptr,query_len,deadline) {
    let rt=srv_buf_new(32);let cid=srv_buf_new(96);let ruri=srv_buf_new(512);
    let cc=srv_buf_new(128);let ccm=srv_buf_new(16);let state=srv_buf_new(256);let scope=srv_buf_new(128);
    srv_extract_query_param(query_ptr,query_len,"response_type=",rt);
    srv_extract_query_param(query_ptr,query_len,"client_id=",cid);
    srv_extract_query_param(query_ptr,query_len,"redirect_uri=",ruri);
    srv_extract_query_param(query_ptr,query_len,"code_challenge=",cc);
    srv_extract_query_param(query_ptr,query_len,"code_challenge_method=",ccm);
    srv_extract_query_param(query_ptr,query_len,"state=",state);
    srv_extract_query_param(query_ptr,query_len,"scope=",scope);

    let err=0;
    let cname_p=m_take(8);store64(cname_p,"");
    let uris_p=m_take(8);store64(uris_p,"");
    if !srv_eq(load64(rt),"code") {err="Unsupported response_type (expected code)";}
    else if !srv_eq(load64(ccm),"S256") || load64(cc+8)<32 {err="PKCE S256 code_challenge required";}
    else if !srv_oauth_client_lookup(db,load64(cid),cname_p,uris_p) {err="Unknown client_id";}
    else if !srv_oauth_uri_in_list(load64(uris_p),load64(ruri)) {err="Unregistered redirect_uri";}

    let ok=0;
    if err {
        ok=srv_send_error(fd,"400 Bad Request",err,deadline);
    }else {
        let sc_str=srv_oauth_intersect_scopes(load64(scope),"projects:read projects:write");if !sc_str {sc_str="projects:read projects:write";}
        let h=m_buffer();
        m_text(h,"<!DOCTYPE html><html><head><meta charset='utf-8'><meta name='viewport' content='width=device-width,initial-scale=1'>");
        m_text(h,"<title>Authorize PuppyCAD</title>");
        m_text(h,"<style>body{font-family:system-ui,sans-serif;background:#111418;color:#eef2f6;display:flex;align-items:center;justify-content:center;min-height:100vh;margin:0}form{background:#1b2028;border:1px solid #2e3744;border-radius:12px;padding:24px;max-width:400px;width:90%}h1{font-size:18px;margin:0 0 8px}p{font-size:13px;color:#a7b2c2;line-height:1.4}label{display:block;font-size:12px;margin:16px 0 6px;color:#cbd5e1}input[type=password]{width:100%;box-sizing:border-box;padding:10px;border-radius:8px;border:1px solid #3b4656;background:#0e1116;color:#fff;font-size:14px}button{margin-top:16px;width:100%;padding:10px;border:0;border-radius:8px;background:#38d9f5;color:#081018;font-weight:600;cursor:pointer}</style></head><body>");
        m_text(h,"<form method='POST' action='/oauth/authorize'><h1>Authorize ");
        m_text(h,srv_html_escape(load64(cname_p)));
        m_text(h,"</h1><p>Enter your PuppyCAD API key to grant <strong>");
        m_text(h,srv_html_escape(sc_str));
        m_text(h,"</strong> access to your designs.</p>");
        m_text(h,"<input type='hidden' name='client_id' value='");m_text(h,srv_html_escape(load64(cid)));m_text(h,"'>");
        m_text(h,"<input type='hidden' name='redirect_uri' value='");m_text(h,srv_html_escape(load64(ruri)));m_text(h,"'>");
        m_text(h,"<input type='hidden' name='code_challenge' value='");m_text(h,srv_html_escape(load64(cc)));m_text(h,"'>");
        m_text(h,"<input type='hidden' name='state' value='");m_text(h,srv_html_escape(load64(state)));m_text(h,"'>");
        m_text(h,"<input type='hidden' name='scope' value='");m_text(h,srv_html_escape(sc_str));m_text(h,"'>");
        m_text(h,"<label for='api_key'>PuppyCAD API Key</label><input id='api_key' name='api_key' type='password' required autocomplete='off'>");
        m_text(h,"<button type='submit'>Authorize</button></form></body></html>");
        let hs=m_data(h);
        ok=srv_send_response(fd,"200 OK","text/html; charset=utf-8",0,hs,srv_len(hs),deadline);
    }
    srv_buf_free(rt);srv_buf_free(cid);srv_buf_free(ruri);
    srv_buf_free(cc);srv_buf_free(ccm);srv_buf_free(state);srv_buf_free(scope);
    return ok;
}

fn srv_handle_oauth_authorize_post(fd,db,body_ptr,body_len,deadline) {
    let api_key=srv_buf_new(256);let cid=srv_buf_new(96);let ruri=srv_buf_new(512);
    let cc=srv_buf_new(128);let state=srv_buf_new(256);let scope=srv_buf_new(128);
    srv_extract_query_param(body_ptr,body_len,"api_key=",api_key);
    srv_extract_query_param(body_ptr,body_len,"client_id=",cid);
    srv_extract_query_param(body_ptr,body_len,"redirect_uri=",ruri);
    srv_extract_query_param(body_ptr,body_len,"code_challenge=",cc);
    srv_extract_query_param(body_ptr,body_len,"state=",state);
    srv_extract_query_param(body_ptr,body_len,"scope=",scope);

    let owner_p=m_take(8);store64(owner_p,"");
    let scopes_p=m_take(8);store64(scopes_p,"");
    let uris_p=m_take(8);store64(uris_p,"");
    let ok=0;
    if !srv_oauth_client_lookup(db,load64(cid),0,uris_p) || !srv_oauth_uri_in_list(load64(uris_p),load64(ruri)) {
        ok=srv_send_error(fd,"400 Bad Request","Invalid client or redirect_uri",deadline);
    }else if load64(cc+8)<32 {
        ok=srv_send_error(fd,"400 Bad Request","Missing code_challenge",deadline);
    }else if !srv_verify_token_str(db,load64(api_key),load64(api_key+8),owner_p,scopes_p,1) {
        ok=srv_send_error(fd,"401 Unauthorized","Invalid API key",deadline);
    }else {
        let sc=srv_oauth_intersect_scopes(load64(scope),load64(scopes_p));
        if !sc {
            ok=srv_send_error(fd,"400 Bad Request","invalid_scope",deadline);
        }else {
        let code=srv_random_token("pcad_code_",24);
        let ch=srv_sha256_hex(code,srv_len(code));
        let now=srv_now_ms();
        let saved=0;
        if code && ch && flexdb_begin(db) {
            let v=flexdb_values(db);
            flexdb_add(db,v,flexdb_text(db,ch));
            flexdb_add(db,v,flexdb_text(db,load64(cid)));
            flexdb_add(db,v,flexdb_text(db,load64(owner_p)));
            flexdb_add(db,v,flexdb_text(db,load64(ruri)));
            flexdb_add(db,v,flexdb_text(db,load64(cc)));
            flexdb_add(db,v,flexdb_text(db,sc));
            flexdb_add(db,v,flexdb_int(db,now+300000)); // 5 min TTL
            flexdb_add(db,v,flexdb_int(db,0));
            saved=flexdb_insert(srv_tbl_oauth_codes,v)!=0;
            if saved && !flexdb_commit(db) {flexdb_rollback(db);saved=0;}
            else if !saved {flexdb_rollback(db);}
        }
        if !saved {
            ok=srv_send_error(fd,"500 Internal Server Error","Failed to issue code",deadline);
        }else {
            let sep="?";
            if srv_ci_contains(load64(ruri),load64(ruri+8),"?",1) {sep="&";}
            let loc=m_cat(load64(ruri),m_cat(sep,m_cat("code=",srv_url_encode(code))));
            if load64(state+8)>0 {
                loc=m_cat(loc,m_cat("&state=",srv_url_encode(load64(state))));
            }
            let eh=m_cat("Location: ",m_cat(loc,"\r\n"));
            ok=srv_send_response(fd,"302 Found","text/plain",eh,"",0,deadline);
        }
        }
    }
    srv_buf_free(api_key);srv_buf_free(cid);srv_buf_free(ruri);
    srv_buf_free(cc);srv_buf_free(state);srv_buf_free(scope);
    return ok;
}

fn srv_handle_oauth_token(fd,db,body_ptr,body_len,deadline) {
    let grant=srv_buf_new(64);let code=srv_buf_new(128);let ruri=srv_buf_new(512);
    let cid=srv_buf_new(96);let ver=srv_buf_new(256);
    if body_len>0 && load8(body_ptr)==123 {
        let obj=j_parse(m_slice(body_ptr,body_len));
        if obj && j_kind(obj)==4 {
            srv_buf_text(grant,j_string(obj,"grant_type"));
            srv_buf_text(code,j_string(obj,"code"));
            srv_buf_text(ruri,j_string(obj,"redirect_uri"));
            srv_buf_text(cid,j_string(obj,"client_id"));
            srv_buf_text(ver,j_string(obj,"code_verifier"));
        }
    }else {
        srv_extract_query_param(body_ptr,body_len,"grant_type=",grant);
        srv_extract_query_param(body_ptr,body_len,"code=",code);
        srv_extract_query_param(body_ptr,body_len,"redirect_uri=",ruri);
        srv_extract_query_param(body_ptr,body_len,"client_id=",cid);
        srv_extract_query_param(body_ptr,body_len,"code_verifier=",ver);
    }

    let ok=0;
    if !srv_eq(load64(grant),"authorization_code") {
        ok=srv_send_error(fd,"400 Bad Request","unsupported_grant_type",deadline);
    }else if load64(code+8)<8 || load64(ver+8)<32 {
        ok=srv_send_error(fd,"400 Bad Request","invalid_request",deadline);
    }else {
        let ch=srv_sha256_hex(load64(code),load64(code+8));
        let computed=srv_sha256_b64url(load64(ver),load64(ver+8));
        let now=srv_now_ms();
        let rowid=0;let sc="";let owner="";let st_cid="";let st_uri="";let st_cc="";let exp=0;let used=1;
        let q=flexdb_query(db);
        if q {
            let res=flexdb_where(q,flexdb_scan(q,srv_tbl_oauth_codes),0,flexdb_eq(),flexdb_text(q,ch));
            if res && flexdb_count(res)>0 {
                let row=flexdb_at(res,0);
                rowid=flexdb_rowid(row);
                st_cid=srv_cell_to_cstr(flexdb_cell(row,1));
                owner=srv_cell_to_cstr(flexdb_cell(row,2));
                st_uri=srv_cell_to_cstr(flexdb_cell(row,3));
                st_cc=srv_cell_to_cstr(flexdb_cell(row,4));
                sc=srv_cell_to_cstr(flexdb_cell(row,5));
                exp=flexdb_word(flexdb_cell(row,6));
                used=flexdb_word(flexdb_cell(row,7));
            }
            flexdb_query_close(q);
        }
        if rowid<=0 || used!=0 || now>=exp
            || !srv_eq(st_cid,load64(cid))
            || !srv_eq(st_uri,load64(ruri))
            || !computed
            || !srv_const_eq(computed,srv_len(computed),st_cc,srv_len(st_cc)) {
            ok=srv_send_error(fd,"400 Bad Request","invalid_grant",deadline);
        }else {
            // Mark authorization code as used (single-use) before minting access token.
            let marked=0;
            if flexdb_begin(db) {
                let uv=flexdb_values(db);
                flexdb_add(db,uv,flexdb_text(db,ch));
                flexdb_add(db,uv,flexdb_text(db,st_cid));
                flexdb_add(db,uv,flexdb_text(db,owner));
                flexdb_add(db,uv,flexdb_text(db,st_uri));
                flexdb_add(db,uv,flexdb_text(db,st_cc));
                flexdb_add(db,uv,flexdb_text(db,sc));
                flexdb_add(db,uv,flexdb_int(db,exp));
                flexdb_add(db,uv,flexdb_int(db,1));
                marked=flexdb_update(srv_tbl_oauth_codes,rowid,uv);
                if marked && !flexdb_commit(db) {flexdb_rollback(db);marked=0;}
                else if !marked {flexdb_rollback(db);}
            }
            let atok=srv_random_token("pcad_oat_",32);
            let ath=0;if atok {ath=srv_sha256_hex(atok,srv_len(atok));}
            let saved=0;
            if marked && atok && ath && flexdb_begin(db) {
                let tv=flexdb_values(db);
                flexdb_add(db,tv,flexdb_text(db,ath));
                flexdb_add(db,tv,flexdb_text(db,st_cid));
                flexdb_add(db,tv,flexdb_text(db,owner));
                flexdb_add(db,tv,flexdb_text(db,sc));
                flexdb_add(db,tv,flexdb_int(db,now+86400000)); // 24 h TTL
                flexdb_add(db,tv,flexdb_int(db,0));
                saved=flexdb_insert(srv_tbl_oauth_tokens,tv)!=0;
                if saved && !flexdb_commit(db) {flexdb_rollback(db);saved=0;}
                else if !saved {flexdb_rollback(db);}
            }
            if !saved {
                ok=srv_send_error(fd,"500 Internal Server Error","token_issue_failed",deadline);
            }else {
                let resp=j_object();
                j_add(resp,"access_token",j_text(atok));
                j_add(resp,"token_type",j_text("Bearer"));
                j_add(resp,"expires_in",j_number(86400));
                j_add(resp,"scope",j_text(sc));
                let rs=j_encode(resp);
                ok=srv_send_json(fd,"200 OK",rs,srv_len(rs),deadline);
            }
        }
    }
    srv_buf_free(grant);srv_buf_free(code);srv_buf_free(ruri);
    srv_buf_free(cid);srv_buf_free(ver);
    return ok;
}

// --- Session / Key Management HTTP handlers ---
fn srv_handle_auth_session(fd,db,hdr_ptr,hdr_end,body_ptr,body_len,deadline) {
    let tok_b=srv_buf_new(256);
    if body_len>0 && load8(body_ptr)==123 {
        let obj=j_parse(m_slice(body_ptr,body_len));
        if obj && j_kind(obj)==4 {
            let t=j_string(obj,"token");
            if load8(t) {srv_buf_text(tok_b,t);}
        }
    }
    if load64(tok_b+8)==0 {srv_extract_req_token(hdr_ptr,hdr_end,tok_b);}
    let owner_p=m_take(8);store64(owner_p,"default");
    let scopes_p=m_take(8);store64(scopes_p,"projects:read projects:write admin");
    let valid=1;
    if srv_auth_enabled {
        valid=srv_verify_token_str(db,load64(tok_b),load64(tok_b+8),owner_p,scopes_p,0);
    }
    let ok=0;
    if !valid {
        ok=srv_send_error(fd,"401 Unauthorized","Invalid token",deadline);
    }else {
        let base=srv_public_base(hdr_ptr,hdr_end);
        let eh=0;
        if srv_auth_enabled && load64(tok_b+8)>0 {
            eh=m_cat("Set-Cookie: puppycad_token=",m_cat(load64(tok_b),"; HttpOnly; SameSite=Lax; Path=/"));
            if srv_starts_with(base,"https://") {eh=m_cat(eh,"; Secure");}
            eh=m_cat(eh,"\r\n");
        }
        let resp=j_object();
        j_add(resp,"ok",j_new(5,1));
        j_add(resp,"owner",j_text(load64(owner_p)));
        j_add(resp,"scopes",j_text(load64(scopes_p)));
        let rs=j_encode(resp);
        ok=srv_send_response(fd,"200 OK","application/json; charset=utf-8",eh,rs,srv_len(rs),deadline);
    }
    srv_buf_free(tok_b);
    return ok;
}

fn srv_handle_auth_logout(fd,hdr_ptr,hdr_end,deadline) {
    let eh="Set-Cookie: puppycad_token=; HttpOnly; SameSite=Lax; Path=/; Max-Age=0\r\n";
    let body="{\"ok\":true}";
    return srv_send_response(fd,"200 OK","application/json; charset=utf-8",eh,body,srv_len(body),deadline);
}

fn srv_handle_auth_me(fd,db,hdr_ptr,hdr_end,deadline) {
    let owner_p=m_take(8);store64(owner_p,"");
    let scopes_p=m_take(8);store64(scopes_p,"");
    let authed=srv_authenticate(db,hdr_ptr,hdr_end,owner_p,scopes_p);
    let resp=j_object();
    j_add(resp,"ok",j_new(5,1));
    j_add(resp,"authEnabled",j_new(5,srv_auth_enabled!=0));
    j_add(resp,"authenticated",j_new(5,authed!=0));
    if authed {
        j_add(resp,"owner",j_text(load64(owner_p)));
        j_add(resp,"scopes",j_text(load64(scopes_p)));
    }
    let rs=j_encode(resp);
    return srv_send_json(fd,"200 OK",rs,srv_len(rs),deadline);
}

fn srv_handle_create_key(fd,db,caller_owner,caller_scopes,body_ptr,body_len,deadline) {
    let obj=j_object();
    if body_len>0 {
        let p=j_parse(m_slice(body_ptr,body_len));
        if p && j_kind(p)==4 {obj=p;}
    }
    let owner=j_string(obj,"owner");
    let is_admin=srv_scope_has(caller_scopes,"admin");
    if !load8(owner) {owner=caller_owner;}
    else if !srv_eq(owner,caller_owner) && !is_admin {
        return srv_send_error(fd,"403 Forbidden","Only admin can create keys for other owners",deadline);
    }
    let name=j_string(obj,"name");if !load8(name) {name="API Key";}
    let caller_m=srv_scopes_to_mask(caller_scopes);
    let scopes=j_string(obj,"scopes");
    if !load8(scopes) {
        scopes=srv_mask_to_scopes(srv_policy_oauth_intersect(0,0,caller_m));
        if !scopes {return srv_send_error(fd,"403 Forbidden","No delegatable scopes",deadline);}
    }
    let req_m=srv_scopes_to_mask(scopes);
    if !srv_policy_can_create_key(caller_m,srv_eq(owner,caller_owner),req_m) {
        return srv_send_error(fd,"403 Forbidden","Cannot grant requested scope or owner",deadline);
    }
    let raw_key=srv_random_token("pcad_",24);
    if !raw_key {return srv_send_error(fd,"500 Internal Server Error","Entropy failure",deadline);}
    let prefix=srv_key_upsert(db,raw_key,owner,name,scopes,0);
    if !prefix {return srv_send_error(fd,"500 Internal Server Error","Key creation failed",deadline);}
    let resp=j_object();
    j_add(resp,"ok",j_new(5,1));
    j_add(resp,"key",j_text(raw_key));
    j_add(resp,"prefix",j_text(prefix));
    j_add(resp,"owner",j_text(owner));
    j_add(resp,"name",j_text(name));
    j_add(resp,"scopes",j_text(scopes));
    let rs=j_encode(resp);
    return srv_send_json(fd,"201 Created",rs,srv_len(rs),deadline);
}

fn srv_handle_delete_key(fd,db,caller_owner,caller_scopes,prefix,deadline) {
    let is_admin=srv_scope_has(caller_scopes,"admin");
    let rowid=0;let kh="";let own="";let nm="";let sc="";let cr=0;let exp=0;
    let q=flexdb_query(db);
    if q {
        let res=flexdb_where(q,flexdb_scan(q,srv_tbl_keys),1,flexdb_eq(),flexdb_text(q,prefix));
        if res && flexdb_count(res)>0 {
            let row=flexdb_at(res,0);
            rowid=flexdb_rowid(row);
            kh=srv_cell_to_cstr(flexdb_cell(row,0));
            own=srv_cell_to_cstr(flexdb_cell(row,2));
            nm=srv_cell_to_cstr(flexdb_cell(row,3));
            sc=srv_cell_to_cstr(flexdb_cell(row,4));
            cr=flexdb_word(flexdb_cell(row,5));
            exp=flexdb_word(flexdb_cell(row,6));
        }
        flexdb_query_close(q);
    }
    if rowid<=0 {return srv_send_error(fd,"404 Not Found","Key not found",deadline);}
    if !is_admin && !srv_eq(own,caller_owner) {return srv_send_error(fd,"403 Forbidden","Forbidden",deadline);}
    let ok=0;
    if flexdb_begin(db) {
        let v=flexdb_values(db);
        flexdb_add(db,v,flexdb_text(db,kh));
        flexdb_add(db,v,flexdb_text(db,prefix));
        flexdb_add(db,v,flexdb_text(db,own));
        flexdb_add(db,v,flexdb_text(db,nm));
        flexdb_add(db,v,flexdb_text(db,sc));
        flexdb_add(db,v,flexdb_int(db,cr));
        flexdb_add(db,v,flexdb_int(db,exp));
        flexdb_add(db,v,flexdb_int(db,1));
        ok=flexdb_update(srv_tbl_keys,rowid,v);
        if ok && !flexdb_commit(db) {flexdb_rollback(db);ok=0;}
        else if !ok {flexdb_rollback(db);}
    }
    if !ok {return srv_send_error(fd,"500 Internal Server Error","Revoke failed",deadline);}
    let msg="{\"ok\":true}";
    return srv_send_json(fd,"200 OK",msg,srv_len(msg),deadline);
}
