// End-to-end tests for PuppyCAD's pure Flexscript remote MCP HTTP service,
// OAuth 2.1 + PKCE + DCR, sandboxing, revision conflicts, share links, and SIGTERM persistence.
import "support/server.flex";

global svc_token=0;

fn svc_start(db) {
    svc_token="test-admin-secret-12345";
    ft_require(!web_pid,"one server per test");
    web_port=web_free_port();web_base=m_cat("http://127.0.0.1:",web_port);
    let args=tc_args(ft_vec_new(),"workdir/flexscript/puppycad-server --host 127.0.0.1 --port");
    ft_vec_push(args,web_port);ft_vec_push(args,"--db");ft_vec_push(args,db);
    tc_args(args,"--web workdir/flexscript/web --puppycad-bin workdir/flexscript/puppycad");
    ft_vec_push(args,"--public-url");ft_vec_push(args,web_base);
    ft_vec_push(args,"--auth-token");ft_vec_push(args,svc_token);
    web_pid=tc_start(args,0,-1,-1);
    let deadline=ft_proc_now_ms()+10000;
    let fd=-1;
    while fd<0 && ft_proc_now_ms()<deadline {
        ft_require(tc_reap(web_pid,0)== -1,"service exited during startup");
        fd=tcp_connect("127.0.0.1",web_port,500);
        if fd<0 {tc_wait(50);}
    }
    ft_require(fd>=0,"MCP service listening");tcp_close(fd);
    let health=web_json("/api/health");
    tc_fields(health,"{\"ok\":true,\"mcp\":true,\"authEnabled\":true}");
    return health;
}

fn svc_auth_hdr(token) {
    return m_cat("Authorization: Bearer ",token);
}

fn svc_mcp_post(token,sid,body,status) {
    let hdr=m_cat("Content-Type: application/json\r\n",svc_auth_hdr(token));
    if sid && m_len(sid) {
        hdr=m_cat(hdr,m_cat("\r\nMcp-Session-Id: ",sid));
    }
    return web_request("POST",m_cat(web_base,"/mcp"),hdr,body,m_len(body),status);
}

fn svc_mcp_tool_text(resp_json) {
    let res=j_get(resp_json,"result");
    ft_require(res!=0,"MCP result object");
    let content=j_get(res,"content");
    ft_require(content && j_kind(content)==3 && load64(content+16),"MCP content array");
    return j_string(load64(content+16),"text");
}

fn svc_sse_read(fd,first,second) {
    let buffer=ft_buf_new();let scratch=m_take(4096);
    let deadline=net_now()+8000;
    while net_now()<deadline {
        let n=tcp_read(fd,scratch,4096,deadline);
        ft_require(n>0,m_cat("SSE read failed before ",first));
        ft_buf_append(buffer,scratch,n);
        let text=ft_buf_data(buffer);
        if ft_p_has(text,first) && ft_p_has(text,second) && ft_p_ends(text,"\n\n") {return text;}
    }
    ft_require(0,m_cat("incomplete SSE stream ",ft_buf_data(buffer)));
    return 0;
}

fn before_all() {return tc_setup();}
fn after_each() {return web_stop();}
fn after_all() {return web_cleanup();}

fn test_mcp_http_cad_loop_and_sse() {
    svc_start(tc_path("mcp_loop.flexdb"));

    // Unauthenticated requests must return 401 with RFC 9728 WWW-Authenticate header.
    let unauth=web_request("POST",m_cat(web_base,"/mcp"),"Content-Type: application/json","{}",2,401);
    ft_str_has(http_client_header(unauth,"WWW-Authenticate"),"oauth-protected-resource","WWW-Authenticate header");
    http_client_free(unauth);
    http_client_free(web_get("/api/projects",401));

    // Initialize MCP Streamable HTTP session.
    let init_r=svc_mcp_post(svc_token,0,"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"initialize\",\"params\":{\"protocolVersion\":\"2025-03-26\",\"capabilities\":{},\"clientInfo\":{\"name\":\"flextest\",\"version\":\"1.0\"}}}",200);
    let sid_raw=http_client_header(init_r,"Mcp-Session-Id");
    ft_require(sid_raw && m_len(sid_raw)>8,"Mcp-Session-Id header issued");
    let sid=m_slice(sid_raw,m_len(sid_raw));
    let init_j=tc_json(web_text(init_r));
    tc_fields(j_get(init_j,"result"),"{\"protocolVersion\":\"2025-03-26\"}");

    // Notification returns 202 Accepted.
    http_client_free(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"method\":\"notifications/initialized\"}",202));

    // tools/list includes annotations and remote tools.
    let list_txt=web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/list\"}",200));
    ft_str_has(list_txt,"\"readOnlyHint\":true","readOnlyHint annotation");
    ft_str_has(list_txt,"\"cad_screenshot\"","screenshot tool listed");
    ft_str_has(list_txt,"\"cad_export\"","export tool listed");
    ft_str_has(list_txt,"\"cad_revert\"","revert tool listed");

    // Create project via cad_catalog_open(create=true).
    let open_j=tc_json(web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_catalog_open\",\"arguments\":{\"project\":\"mcp-box\",\"create\":true,\"name\":\"Box.pcad\"}}}",200)));
    let open_p=tc_json(svc_mcp_tool_text(open_j));
    tc_fields(open_p,"{\"ok\":true,\"project\":\"mcp-box\",\"created\":true}");
    ft_str_has(j_string(open_p,"viewerUrl"),"/project/mcp-box?live=1","viewerUrl returned");

    // Subscribe to room SSE using Bearer header (verifies live browser sync).
    let fd=tcp_connect("127.0.0.1",web_port,5000);
    ft_require(fd>=0,"SSE connected");
    let sse_req=m_cat("GET /api/projects/mcp-box/events?clientId=b1&name=Browser&kind=browser HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer ",m_cat(svc_token,"\r\nAccept: text/event-stream\r\n\r\n"));
    ft_require_eq(tcp_write(fd,sse_req,m_len(sse_req),net_now()+8000),1,"SSE req sent");
    svc_sse_read(fd,"event: hello","\"revision\":1");

    // Apply rectangle + extrude via sandboxed puppycad --mcp-exec.
    let apply_body="{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_apply\",\"arguments\":{\"ops\":[{\"op\":\"add_rectangle\",\"x0\":0,\"y0\":0,\"x1\":30,\"y1\":20},{\"op\":\"extrude\",\"depth\":10}]}}}";
    let apply_j=tc_json(web_text(svc_mcp_post(svc_token,sid,apply_body,200)));
    ft_require(!j_value(j_get(j_get(apply_j,"result"),"isError")),"cad_apply succeeded");
    let apply_p=tc_json(svc_mcp_tool_text(apply_j));
    tc_fields(apply_p,"{\"ok\":true,\"revision\":2}");
    let ev=svc_sse_read(fd,"event: doc_update","\"revision\":2");
    tcp_close(fd);
    ft_str_has(ev,"\"author\":\"MCP Agent\"","SSE author");

    // Query with MRC and run shell_audit analysis.
    let q_j=tc_json(web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_query\",\"arguments\":{\"include_mrc\":true}}}",200)));
    ft_require(!j_value(j_get(j_get(q_j,"result"),"isError")),"cad_query ok");
    let an_j=tc_json(web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":6,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_analyze\",\"arguments\":{\"kind\":\"shell_audit\"}}}",200)));
    ft_require(!j_value(j_get(j_get(an_j,"result"),"isError")),"cad_analyze ok");

    let motor_j=tc_json(web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":61,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_analyze\",\"arguments\":{\"kind\":\"drive_cycle\",\"spec\":{\"ratio\":8,\"continuousNm\":14,\"steps\":[{\"outputNm\":16,\"outputRpm\":0,\"durationS\":1}]}}}}",200)));
    ft_require(!j_value(tc_get(motor_j,"result/isError")),"a failed design target is valid analysis data");
    ft_str_has(j_encode(motor_j),"outputRmsNm","service forwards motor study and specification");
    // Headless screenshot returns inline base64 PNG.
    let sh_j=tc_json(web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":7,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_screenshot\",\"arguments\":{\"width\":320,\"height\":240,\"studio\":true}}}",200)));
    let sh_res=j_get(sh_j,"result");
    ft_require(!j_value(j_get(sh_res,"isError")),"cad_screenshot ok");
    let img_item=load64(load64(j_get(sh_res,"content")+16)+24);
    ft_require(img_item!=0,"screenshot image content item");
    ft_str_eq(j_string(img_item,"mimeType"),"image/png","PNG mimeType");
    ft_str_starts(j_string(img_item,"data"),"iVBORw0KGgo","valid PNG base64 header");

    // Export STEP returns signed download URL (no filesystem path).
    let ex_j=tc_json(web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":8,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_export\",\"arguments\":{\"format\":\"step\"}}}",200)));
    ft_require(!j_value(j_get(j_get(ex_j,"result"),"isError")),"cad_export ok");
    let ex_p=tc_json(svc_mcp_tool_text(ex_j));
    let art0=load64(j_get(ex_p,"artifacts")+16);
    let dl_url=j_string(art0,"downloadUrl");
    ft_str_has(dl_url,"/api/artifacts/","signed artifact URL");
    let step_txt=web_text(web_request("GET",dl_url,"",0,0,200));
    ft_str_has(step_txt,"ISO-10303-21","valid STEP download");

    // Revisions list and revert back to revision 1.
    let revs_j=tc_json(web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":9,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_revisions\",\"arguments\":{}}}",200)));
    let revs_p=tc_json(svc_mcp_tool_text(revs_j));
    ft_str_has(j_encode(revs_p),"\"revision\":1","snapshot rev 1 recorded");
    let rv_j=tc_json(web_text(svc_mcp_post(svc_token,sid,"{\"jsonrpc\":\"2.0\",\"id\":10,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_revert\",\"arguments\":{\"revision\":1}}}",200)));
    tc_fields(tc_json(svc_mcp_tool_text(rv_j)),"{\"ok\":true,\"revertedTo\":1,\"revision\":3}");

    // Close MCP session cleanly.
    http_client_free(web_request("DELETE",m_cat(web_base,"/mcp"),m_cat(svc_auth_hdr(svc_token),m_cat("\r\nMcp-Session-Id: ",sid)),0,0,200));
    return 0;
}

fn test_oauth21_pkce_dcr_flow() {
    svc_start(tc_path("oauth.flexdb"));

    // RFC 9728 & RFC 8414 discovery metadata.
    let prm=web_json("/.well-known/oauth-protected-resource");
    ft_str_has(j_string(prm,"resource"),"/mcp","protected resource URL");
    let asm=web_json("/.well-known/oauth-authorization-server");
    ft_str_has(j_string(asm,"authorization_endpoint"),"/oauth/authorize","auth endpoint");
    ft_str_has(j_string(asm,"token_endpoint"),"/oauth/token","token endpoint");
    ft_str_has(j_string(asm,"registration_endpoint"),"/oauth/register","DCR endpoint");

    // Dynamic Client Registration (RFC 7591).
    let reg_body="{\"client_name\":\"ChatGPT Test\",\"redirect_uris\":[\"https://chatgpt.com/connector_platform_oauth_redirect\"]}";
    let reg_r=web_request("POST",m_cat(web_base,"/oauth/register"),"Content-Type: application/json",reg_body,m_len(reg_body),201);
    let reg_j=tc_json(web_text(reg_r));
    let cid=j_string(reg_j,"client_id");
    ft_str_starts(cid,"pcad_cli_","client_id issued");

    // RFC 7636 Appendix B PKCE S256 test vector.
    let verifier="dBjftJeZ4CVP-mB92K27uhbUJU1p1r_wW1gFWFOEjXk";
    let challenge="E9Melhoa2OwvFrEMTJguCHaoeK1t8URWbuGJSstw-cM";
    let ruri="https%3A%2F%2Fchatgpt.com%2Fconnector_platform_oauth_redirect";

    // GET /oauth/authorize renders consent HTML.
    let auth_html=web_text(web_get(m_cat("/oauth/authorize?response_type=code&client_id=",m_cat(cid,m_cat("&redirect_uri=",m_cat(ruri,m_cat("&code_challenge_method=S256&code_challenge=",m_cat(challenge,"&state=xyz123")))))),200));
    ft_str_has(auth_html,"ChatGPT Test","consent page shows client name");

    // POST /oauth/authorize rejects bad key.
    let bad_form=m_cat("client_id=",m_cat(cid,m_cat("&redirect_uri=",m_cat(ruri,m_cat("&code_challenge=",m_cat(challenge,"&state=xyz123&api_key=wrong-key"))))));
    http_client_free(web_request("POST",m_cat(web_base,"/oauth/authorize"),"Content-Type: application/x-www-form-urlencoded",bad_form,m_len(bad_form),401));

    // POST /oauth/authorize redirects with code + state on valid API key.
    let good_form=m_cat("client_id=",m_cat(cid,m_cat("&redirect_uri=",m_cat(ruri,m_cat("&code_challenge=",m_cat(challenge,m_cat("&state=xyz123&scope=projects%3Aread+projects%3Awrite&api_key=",svc_token)))))));
    let redir=web_request("POST",m_cat(web_base,"/oauth/authorize"),"Content-Type: application/x-www-form-urlencoded",good_form,m_len(good_form),302);
    let loc_raw=http_client_header(redir,"Location");
    ft_require(loc_raw && m_len(loc_raw)>10,"Location header issued");
    let loc=m_slice(loc_raw,m_len(loc_raw));
    http_client_free(redir);
    ft_str_has(loc,"state=xyz123","OAuth state echoed");
    ft_str_has(loc,"code=pcad_code_","OAuth auth code issued");
    // Extract code between "code=" and "&state=".
    let ci=0;while load8(loc+ci) && !m_eq(m_slice(loc+ci,5),"code=") {ci=ci+1;}
    let cstart=loc+ci+5;
    let clen=0;while load8(cstart+clen) && load8(cstart+clen)!=38 {clen=clen+1;}
    let code=m_slice(cstart,clen);

    // Reject wrong PKCE verifier.
    let bad_tok=m_cat("grant_type=authorization_code&code=",m_cat(code,m_cat("&redirect_uri=",m_cat(ruri,m_cat("&client_id=",m_cat(cid,"&code_verifier=wrong_verifier_00000000000000000000000000"))))));
    http_client_free(web_request("POST",m_cat(web_base,"/oauth/token"),"Content-Type: application/x-www-form-urlencoded",bad_tok,m_len(bad_tok),400));

    // Exchange with valid RFC 7636 verifier -> access token.
    let good_tok=m_cat("grant_type=authorization_code&code=",m_cat(code,m_cat("&redirect_uri=",m_cat(ruri,m_cat("&client_id=",m_cat(cid,m_cat("&code_verifier=",verifier)))))));
    let tok_j=tc_json(web_text(web_request("POST",m_cat(web_base,"/oauth/token"),"Content-Type: application/x-www-form-urlencoded",good_tok,m_len(good_tok),200)));
    let oat=j_string(tok_j,"access_token");
    ft_str_starts(oat,"pcad_oat_","OAuth access token issued");

    // Auth code replay must fail.
    http_client_free(web_request("POST",m_cat(web_base,"/oauth/token"),"Content-Type: application/x-www-form-urlencoded",good_tok,m_len(good_tok),400));

    // Use OAuth Bearer token against /mcp.
    let mcp_ok=web_text(svc_mcp_post(oat,0,"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/list\"}",200));
    ft_str_has(mcp_ok,"\"cad_catalog_list\"","OAuth token works on /mcp");

    // Reject localhost prefix spoofing in DCR redirect_uris.
    let evil_reg="{\"client_name\":\"Evil\",\"redirect_uris\":[\"http://localhost.evil.com/cb\"]}";
    http_client_free(web_request("POST",m_cat(web_base,"/oauth/register"),"Content-Type: application/json",evil_reg,m_len(evil_reg),400));

    // Read-only key cannot mint write-scoped API keys or escalate scopes via OAuth.
    let ro_kb="{\"owner\":\"reader\",\"name\":\"RO Key\",\"scopes\":\"projects:read\"}";
    let ro_kj=tc_json(web_text(web_request("POST",m_cat(web_base,"/api/keys"),m_cat("Content-Type: application/json\r\n",svc_auth_hdr(svc_token)),ro_kb,m_len(ro_kb),201)));
    let ro_key=j_string(ro_kj,"key");
    let esc_kb="{\"name\":\"Esc\",\"scopes\":\"projects:read projects:write\"}";
    http_client_free(web_request("POST",m_cat(web_base,"/api/keys"),m_cat("Content-Type: application/json\r\n",svc_auth_hdr(ro_key)),esc_kb,m_len(esc_kb),403));

    let ro_form=m_cat("client_id=",m_cat(cid,m_cat("&redirect_uri=",m_cat(ruri,m_cat("&code_challenge=",m_cat(challenge,m_cat("&state=ro1&scope=projects%3Aread+projects%3Awrite+admin&api_key=",ro_key)))))));
    let ro_redir=web_request("POST",m_cat(web_base,"/oauth/authorize"),"Content-Type: application/x-www-form-urlencoded",ro_form,m_len(ro_form),302);
    let ro_loc_raw=http_client_header(ro_redir,"Location");
    ft_require(ro_loc_raw && m_len(ro_loc_raw)>10,"RO Location header issued");
    let ro_loc=m_slice(ro_loc_raw,m_len(ro_loc_raw));
    http_client_free(ro_redir);
    let rci=0;while load8(ro_loc+rci) && !m_eq(m_slice(ro_loc+rci,5),"code=") {rci=rci+1;}
    let rcstart=ro_loc+rci+5;
    let rclen=0;while load8(rcstart+rclen) && load8(rcstart+rclen)!=38 {rclen=rclen+1;}
    let ro_code=m_slice(rcstart,rclen);
    let ro_tok_body=m_cat("grant_type=authorization_code&code=",m_cat(ro_code,m_cat("&redirect_uri=",m_cat(ruri,m_cat("&client_id=",m_cat(cid,m_cat("&code_verifier=",verifier)))))));
    let ro_tok_j=tc_json(web_text(web_request("POST",m_cat(web_base,"/oauth/token"),"Content-Type: application/x-www-form-urlencoded",ro_tok_body,m_len(ro_tok_body),200)));
    ft_str_eq(j_string(ro_tok_j,"scope"),"projects:read","OAuth scope intersected to projects:read");
    let ro_oat=j_string(ro_tok_j,"access_token");
    let ro_list=tc_json(web_text(svc_mcp_post(ro_oat,0,"{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_catalog_list\",\"arguments\":{}}}",200)));
    ft_require(!j_value(j_get(j_get(ro_list,"result"),"isError")),"RO OAuth token can list catalog");
    let ro_write=tc_json(web_text(svc_mcp_post(ro_oat,0,"{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_apply\",\"arguments\":{\"project\":\"ro-test\",\"ops\":[]}}}",200)));
    ft_require(j_value(j_get(j_get(ro_write,"result"),"isError")),"RO OAuth token blocked from cad_apply");

    // Requesting only disallowed scope returns 400.
    let bad_sc_form=m_cat("client_id=",m_cat(cid,m_cat("&redirect_uri=",m_cat(ruri,m_cat("&code_challenge=",m_cat(challenge,m_cat("&state=ro2&scope=projects%3Awrite&api_key=",ro_key)))))));
    http_client_free(web_request("POST",m_cat(web_base,"/oauth/authorize"),"Content-Type: application/x-www-form-urlencoded",bad_sc_form,m_len(bad_sc_form),400));

    // Admin-issued OAuth token has admin scope stripped, so it must NOT read Bob's private project.
    let bk_body="{\"owner\":\"bob\",\"name\":\"Bob Key\",\"scopes\":\"projects:read projects:write\"}";
    let bk_j=tc_json(web_text(web_request("POST",m_cat(web_base,"/api/keys"),m_cat("Content-Type: application/json\r\n",svc_auth_hdr(svc_token)),bk_body,m_len(bk_body),201)));
    let bob_tok=j_string(bk_j,"key");
    let bput_hdr=m_cat("Content-Type: application/octet-stream\r\n",svc_auth_hdr(bob_tok));
    http_client_free(web_request("PUT",m_cat(web_base,"/api/projects/bob-private"),bput_hdr,"{}",2,200));
    http_client_free(web_request("GET",m_cat(web_base,"/api/projects/bob-private"),svc_auth_hdr(oat),0,0,403));
    return 0;
}

fn test_security_conflicts_share_and_sigterm() {
    let db=tc_path("sec.flexdb");
    svc_start(db);

    // Create a second non-admin user key.
    let kb="{\"owner\":\"bob\",\"name\":\"Bob Key\",\"scopes\":\"projects:read projects:write\"}";
    let k_j=tc_json(web_text(web_request("POST",m_cat(web_base,"/api/keys"),m_cat("Content-Type: application/json\r\n",svc_auth_hdr(svc_token)),kb,m_len(kb),201)));
    let bob_key=j_string(k_j,"key");
    ft_str_starts(bob_key,"pcad_","bob key created");

    // Admin creates project "admin-only".
    let open_j=tc_json(web_text(svc_mcp_post(svc_token,0,"{\"jsonrpc\":\"2.0\",\"id\":1,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_catalog_open\",\"arguments\":{\"project\":\"admin-only\",\"create\":true}}}",200)));
    tc_fields(tc_json(svc_mcp_tool_text(open_j)),"{\"ok\":true,\"project\":\"admin-only\"}");

    // Bob cannot read or mutate admin-only via REST or MCP.
    http_client_free(web_request("GET",m_cat(web_base,"/api/projects/admin-only"),svc_auth_hdr(bob_key),0,0,403));
    let bob_mcp=tc_json(web_text(svc_mcp_post(bob_key,0,"{\"jsonrpc\":\"2.0\",\"id\":2,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_status\",\"arguments\":{\"project\":\"admin-only\"}}}",200)));
    ft_require(j_value(j_get(j_get(bob_mcp,"result"),"isError")),"bob blocked from admin-only in MCP");

    // Bob cannot overwrite admin-only via /duplicate.
    let put_hdr=m_cat("Content-Type: application/octet-stream\r\n",svc_auth_hdr(bob_key));
    http_client_free(web_request("PUT",m_cat(web_base,"/api/projects/bob-proj"),put_hdr,"{}",2,200));
    http_client_free(web_request("POST",m_cat(web_base,"/api/projects/bob-proj/duplicate?to=admin-only"),svc_auth_hdr(bob_key),"",0,403));

    // Embedded ".." slugs are rejected with 400.
    http_client_free(web_request("GET",m_cat(web_base,"/api/projects/bad..slug"),svc_auth_hdr(svc_token),0,0,400));

    // Overflowing 20-digit Content-Length is rejected with 413 instead of wrapping to 4.
    let rfd=tcp_connect("127.0.0.1",web_port,2000);
    ft_require(rfd>=0,"raw tcp connect");
    let raw_req=m_cat("PUT /api/projects/admin-only HTTP/1.1\r\nHost: 127.0.0.1\r\nAuthorization: Bearer ",m_cat(svc_token,"\r\nContent-Length: 18446744073709551620\r\nConnection: close\r\n\r\n"));
    let dl=net_now()+3000;
    ft_require(tcp_write(rfd,raw_req,m_len(raw_req),dl),"raw overflow request write");
    let rbuf=m_take(512);
    let rn=tcp_read(rfd,rbuf,511,dl);
    tcp_close(rfd);
    ft_require(rn>12,"raw overflow response read");
    store8(rbuf+rn,0);
    ft_str_has(rbuf,"413","overflowing Content-Length returns 413");

    // Optimistic revision conflict on REST PUT and MCP cad_apply.
    let stale_hdr=m_cat("Content-Type: application/octet-stream\r\nX-Expected-Revision: 99\r\n",svc_auth_hdr(svc_token));
    http_client_free(web_request("PUT",m_cat(web_base,"/api/projects/admin-only"),stale_hdr,"{}",2,409));
    let stale_mcp=tc_json(web_text(svc_mcp_post(svc_token,0,"{\"jsonrpc\":\"2.0\",\"id\":3,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_apply\",\"arguments\":{\"project\":\"admin-only\",\"expected_revision\":99,\"ops\":[]}}}",200)));
    ft_require(j_value(j_get(j_get(stale_mcp,"result"),"isError")),"MCP stale expected_revision rejected");

    // Sandbox rejects path traversal and host-path ops.
    let bad_ex=tc_json(web_text(svc_mcp_post(svc_token,0,"{\"jsonrpc\":\"2.0\",\"id\":4,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_export\",\"arguments\":{\"project\":\"admin-only\",\"format\":\"step\",\"output\":\"../etc/passwd\"}}}",200)));
    ft_require(j_value(j_get(j_get(bad_ex,"result"),"isError")),"path traversal blocked");
    let bad_op=tc_json(web_text(svc_mcp_post(svc_token,0,"{\"jsonrpc\":\"2.0\",\"id\":5,\"method\":\"tools/call\",\"params\":{\"name\":\"cad_apply\",\"arguments\":{\"project\":\"admin-only\",\"ops\":[{\"op\":\"import_step\",\"path\":\"/etc/passwd\"}]}}}",200)));
    ft_require(j_value(j_get(j_get(bad_op,"result"),"isError")),"import_step blocked remotely");

    // Read-only share link works without authentication.
    let sh_j=tc_json(web_text(web_request("POST",m_cat(web_base,"/api/projects/admin-only/share"),svc_auth_hdr(svc_token),"",0,200)));
    let sh_url=j_string(sh_j,"shareUrl");
    ft_str_has(sh_url,"/share/pcad_sh_","shareUrl issued");
    let si=0;while load8(sh_url+si) && !m_eq(m_slice(sh_url+si,7),"/share/") {si=si+1;}
    let sh_tok=sh_url+si+7;
    http_client_free(web_get(m_cat("/api/share/",sh_tok),200));

    // Graceful SIGTERM shutdown flushes FlexDB cleanly (exit code 0) and persists keys + projects.
    let pid=web_pid;
    ft_require_eq(syscall(62,pid,15,0,0,0,0),0,"SIGTERM sent");
    let exit_code=-1;let tries=0;
    while exit_code==-1 && tries<100 {
        exit_code=tc_reap(pid,0);
        if exit_code==-1 {tc_wait(50);tries=tries+1;}
    }
    web_pid=0;
    ft_require_eq(exit_code,0,"clean exit 0 on SIGTERM");

    // Restart and confirm project + Bob's API key persisted.
    svc_start(db);
    let bob_list=web_text(web_request("GET",m_cat(web_base,"/api/projects"),svc_auth_hdr(bob_key),0,0,200));
    ft_require(!ft_p_has(bob_list,"admin-only"),"bob still cannot see admin-only after restart");
    http_client_free(web_request("GET",m_cat(web_base,"/api/projects/admin-only"),svc_auth_hdr(svc_token),0,0,200));
    return 0;
}
