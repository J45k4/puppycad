// Native remote HTTP/HTTPS client for AI Agents (`puppycad --mcp --server URL` & `--live --server URL`).
// Connects to `puppycad-server` FlexDB + SSE multiplayer hub using Flexscript's `http/client.flex`.
import "http/client.flex";

global puppy_remote_server=0;
global puppy_remote_slug=0;
global puppy_remote_author=0;
global puppy_remote_cid=0;
global puppy_remote_last_rev=0;
global puppy_remote_last_name=0;
global puppy_remote_token=0;

fn puppy_remote_get_author() {
    if puppy_remote_author && m_len(puppy_remote_author) {return puppy_remote_author;}
    return "Agent";
}

fn puppy_remote_persist_str(s) {
    if !s {return 0;}
    let n=m_len(s);
    let p=alloc(n+1);
    if p<=0 {return 0;}
    if n>0 {m_copy(p,s,n);}
    store8(p+n,0);
    return p;
}

fn puppy_remote_ensure_cid() {
    if !puppy_remote_cid || !load8(puppy_remote_cid) {
        let tmp=m_cat("agent-",m_int(syscall(39,0,0,0,0,0,0)));
        puppy_remote_cid=puppy_remote_persist_str(tmp);
    }
    return puppy_remote_cid;
}

fn puppy_remote_trim_slash(url) {
    let n=m_len(url);
    while n>1 && load8(url+n-1)==47 {n=n-1;}
    return puppy_remote_persist_str(m_slice(url,n));
}

fn puppy_remote_url_enc(s) {
    let b=m_buffer();
    let hex="0123456789ABCDEF";
    let i=0;
    while load8(s+i) {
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

// Execute HTTP request; returns 40-byte [ok, status, data_ptr, data_len, err_str] in current arena.
fn puppy_remote_req(method,url,headers,body,body_len) {
    let out=m_take(40);
    store64(out,0);store64(out+8,0);store64(out+16,0);store64(out+24,0);store64(out+32,"HTTP error");
    let opts=http_client_options();
    if !opts {store64(out+32,"Out of memory for HTTP options");return out;}
    store64(opts,30000);
    store64(opts+8,16777216); // 16 MiB response cap
    let hdr_use=headers;
    if puppy_remote_token && m_len(puppy_remote_token) {
        let ab=m_cat("Authorization: Bearer ",m_cat(puppy_remote_token,"\r\n"));
        if hdr_use && m_len(hdr_use) {hdr_use=m_cat(ab,hdr_use);}
        else {hdr_use=ab;}
    }
    let r=http_client_start(method,url,hdr_use,body,body_len,opts);
    if !r {
        store64(out+32,http_client_message);
        http_client_options_free(opts);
        return out;
    }
    let w=http_client_wait(r);
    if w!=1 {
        let em=http_client_error(r);
        if !em || !load8(em) {em="HTTP request failed";}
        store64(out+32,m_slice(em,m_len(em)));
        http_client_free(r);http_client_options_free(opts);
        return out;
    }
    let st=http_client_status(r);
    let sz=http_client_size(r);
    let dptr=http_client_data(r);
    let copy=m_take(sz+1);
    if sz>0 && dptr {m_copy(copy,dptr,sz);}
    store8(copy+sz,0);

    let rh=http_client_header(r,"X-Project-Revision");
    if rh && load8(rh) {
        let rv=m_number(rh);
        if rv>0 {puppy_remote_last_rev=rv;}
    }
    let nh=http_client_header(r,"X-Project-Name");
    if nh && load8(nh) {
        puppy_remote_last_name=puppy_remote_persist_str(nh);
    }

    store64(out,1);store64(out+8,st);store64(out+16,copy);store64(out+24,sz);store64(out+32,"");
    http_client_free(r);http_client_options_free(opts);
    return out;
}

fn puppy_remote_send_presence(slug,action_label) {
    if !m_len(puppy_remote_server) || !m_len(slug) {return 0;}
    puppy_remote_ensure_cid();
    let url=m_cat(puppy_remote_server,m_cat("/api/projects/",m_cat(puppy_remote_url_enc(slug),"/presence")));
    let body=j_object();
    cg_j_text(body,"clientId",puppy_remote_cid);
    cg_j_text(body,"name",puppy_remote_get_author());
    cg_j_text(body,"kind","agent");
    cg_j_text(body,"color","#38d9f5");
    cg_j_text(body,"view","mcp");
    if action_label && m_len(action_label) {cg_j_text(body,"action",action_label);}
    let js=j_encode(body);
    let res=puppy_remote_req("POST",url,"Content-Type: application/json",js,m_len(js));
    return load64(res);
}

fn puppy_remote_domain_of(doc) {
    let has_3d=0;let has_pcb=0;
    if cad_project_is_studio(doc) {
        if cg_j_count(j_get(doc,"parts"))>0 {has_3d=1;}
        let el=j_get(doc,"electrical");
        if el && cg_j_count(j_get(el,"boards"))>0 {has_pcb=1;}
    }else {
        if cg_j_count(j_get(doc,"items"))>0 {has_3d=1;}
        let el=j_get(doc,"electrical");
        if el && cg_j_count(j_get(el,"boards"))>0 {has_pcb=1;}
    }
    if has_3d && has_pcb {return "3d+pcb";}
    if has_pcb {return "pcb";}
    return "3d";
}

fn puppy_remote_fetch_doc(slug) {
    if !m_len(puppy_remote_server) {return cg_fail("No --server URL configured");}
    if !m_len(slug) {return cg_fail("No --project selected (use cad_catalog_open or --project SLUG)");}
    puppy_remote_last_rev=0;
    puppy_remote_last_name=puppy_remote_persist_str(m_cat(slug,".pcad"));
    let url=m_cat(puppy_remote_server,m_cat("/api/projects/",puppy_remote_url_enc(slug)));
    let res=puppy_remote_req("GET",url,"",0,0);
    if !load64(res) {return cg_fail(load64(res+32));}
    let st=load64(res+8);
    if st==404 {return cg_fail(m_cat("Project not found on server: ",slug));}
    if st<200 || st>=300 {return cg_fail(m_cat("Server GET failed with HTTP ",m_int(st)));}
    let ptr=load64(res+16);
    let doc=0;
    let format=puppy_input_format(res+16,puppy_remote_last_name);
    puppy_file_format=format;
    if format!=PUPPY_FILE_JSON {
        doc=puppy_raw_document(res+16,format);
        if !doc {return 0;}
    }else {
        let rep=cad_project_inspect_source(ptr);
        if !rep {return 0;}
        doc=j_get(rep,"document");
    }
    let eh_saved=j_get(doc,"editHistory");
    let had_eh=eh_saved!=0;
    if had_eh {puppy_j_remove(doc,"editHistory");}
    puppy_history=0;puppy_root=0;puppy_saved_history=0;
    let sn=puppy_history_snapshot(j_encode(doc));
    puppy_history=sn;puppy_root=sn;puppy_saved_history=sn;puppy_doc_gen=puppy_doc_gen+1;
    puppy_ehist_init(doc,sn,eh_saved);
    return doc;
}

fn puppy_remote_push_doc(slug,doc,label) {
    if !m_len(puppy_remote_server) || !m_len(slug) || !doc {return cg_fail("Missing server/project/doc");}
    puppy_remote_ensure_cid();
    let format=PUPPY_FILE_BINARY;
    if puppy_path_is_ir(puppy_remote_last_name) {format=PUPPY_FILE_IR;}
    let packed=puppy_serialize_document(doc,format,0);
    if !packed {return 0;}
    let ptr=load64(packed);let sz=load64(packed+8);
    let dom=puppy_remote_domain_of(doc);
    let m=m_take(40);
    let sum_snap=puppy_ehist_compute_metrics(doc,m,m+8,m+16,m+24,m+32);
    let pname=puppy_remote_last_name;
    if !m_len(pname) {pname=m_cat(slug,".pcad");}
    let lbl=label;if !lbl || !m_len(lbl) {lbl="Updated by AI Agent";}

    let hb=m_buffer();
    m_text(hb,"Content-Type: application/octet-stream\r\n");
    m_text(hb,"X-Project-Name: ");m_text(hb,pname);m_text(hb,"\r\n");
    m_text(hb,"X-Author: ");m_text(hb,puppy_remote_get_author());m_text(hb,"\r\n");
    m_text(hb,"X-Edit-Label: ");m_text(hb,lbl);m_text(hb,"\r\n");
    m_text(hb,"X-Client-Id: ");m_text(hb,puppy_remote_cid);m_text(hb,"\r\n");
    m_text(hb,"X-Project-Domain: ");m_text(hb,dom);m_text(hb,"\r\n");
    m_text(hb,"X-Project-Summary: ");m_text(hb,sum_snap+24);m_text(hb,"\r\n");
    puppy_drop(sum_snap);

    let url=m_cat(puppy_remote_server,m_cat("/api/projects/",m_cat(puppy_remote_url_enc(slug),m_cat("?name=",puppy_remote_url_enc(pname)))));
    let res=puppy_remote_req("PUT",url,m_data(hb),ptr,sz);
    if !load64(res) {return cg_fail(load64(res+32));}
    let st=load64(res+8);
    if st<200 || st>=300 {return cg_fail(m_cat("Server PUT failed with HTTP ",m_int(st)));}
    let parsed=j_parse(load64(res+16));
    if parsed && j_integer(parsed,"revision")>0 {puppy_remote_last_rev=j_integer(parsed,"revision");}
    puppy_remote_send_presence(slug,lbl);
    return 1;
}

fn puppy_remote_op_label(kind) {
    if m_eq(kind,"apply_autoroute_race") {return "Apply Place+Route";}
    if m_eq(kind,"auto_route_pcb") {return "Auto-route PCB";}
    if m_eq(kind,"auto_place_pcb") {return "Auto-place PCB";}
    if m_eq(kind,"place_footprint") {return "Moved footprint";}
    if m_eq(kind,"solve_silkscreen") {return "Solved silkscreen";}
    if m_eq(kind,"add_pcb_text") {return "Added PCB text";}
    if m_eq(kind,"add_copper_zone") {return "Added copper zone";}
    if m_eq(kind,"create_checkpoint") {return "Saved checkpoint";}
    if m_eq(kind,"drive_mate") {return "Drove arm joints";}
    if m_eq(kind,"create_part") {return "Added 3D part";}
    if m_eq(kind,"insert_occurrence") {return "Mounted part";}
    if m_eq(kind,"move_occurrence") {return "Moved occurrence";}
    if m_len(kind) {return kind;}
    return "Updated by AI Agent";
}

fn puppy_remote_exec_json(cmd,args) {
    if m_eq(cmd,"catalog_list") {
        let url=m_cat(puppy_remote_server,"/api/projects");
        let sep="?";
        let qv=j_string(args,"q");
        if m_len(qv) {url=m_cat(url,m_cat(sep,m_cat("q=",puppy_remote_url_enc(qv))));sep="&";}
        let dv=j_string(args,"domain");
        if m_len(dv) {url=m_cat(url,m_cat(sep,m_cat("domain=",puppy_remote_url_enc(dv))));sep="&";}
        if j_value(j_get(args,"live")) {url=m_cat(url,m_cat(sep,"live=1"));}
        let res=puppy_remote_req("GET",url,"",0,0);
        if !load64(res) {return j_encode(puppy_live_err(load64(res+32)));}
        let arr=j_parse(load64(res+16));
        if !arr {return j_encode(puppy_live_err("Invalid catalog JSON from server"));}
        let out=puppy_live_ok();
        cg_j_text(out,"server",puppy_remote_server);
        if m_len(puppy_remote_slug) {cg_j_text(out,"activeProject",puppy_remote_slug);}
        cg_j_int(out,"count",cg_j_count(arr));
        cg_j_set(out,"projects",arr);
        return j_encode(out);
    }

    if m_eq(cmd,"catalog_open") {
        let slug=j_string(args,"project");
        if !m_len(slug) {slug=j_string(args,"id");}
        if !m_len(slug) {return j_encode(puppy_live_err("Missing 'project' slug"));}
        let url=m_cat(puppy_remote_server,m_cat("/api/projects/",m_cat(puppy_remote_url_enc(slug),"/meta")));
        let res=puppy_remote_req("GET",url,"",0,0);
        if !load64(res) {return j_encode(puppy_live_err(load64(res+32)));}
        if load64(res+8)==404 {
            if !j_value(j_get(args,"create")) {
                return j_encode(puppy_live_err(m_cat("Project not found on server: ",slug)));
            }
            let pname=j_string(args,"name");if !m_len(pname) {pname=m_cat(slug,".pcad");}
            let blank=cad_project_new(pname);
            puppy_remote_last_name=pname;
            if !puppy_remote_push_doc(slug,blank,"Created project") {
                return j_encode(puppy_live_err(cg_error));
            }
            let desc=j_string(args,"description");
            let tags=j_string(args,"tags");
            if m_len(desc) || m_len(tags) {
                let mu=m_cat(puppy_remote_server,m_cat("/api/projects/",m_cat(puppy_remote_url_enc(slug),"/meta")));
                let mb=j_object();
                if m_len(desc) {cg_j_text(mb,"description",desc);}
                if m_len(tags) {cg_j_text(mb,"tags",tags);}
                let ms=j_encode(mb);
                puppy_remote_req("POST",mu,"Content-Type: application/json",ms,m_len(ms));
            }
            res=puppy_remote_req("GET",url,"",0,0);
        }
        puppy_remote_slug=puppy_remote_persist_str(slug);
        puppy_remote_send_presence(puppy_remote_slug,"Opened project");
        if load64(res) && load64(res+8)==200 {return load64(res+16);}
        let out=puppy_live_ok();cg_j_text(out,"project",puppy_remote_slug);
        return j_encode(out);
    }

    if m_eq(cmd,"status") {
        let doc=puppy_remote_fetch_doc(puppy_remote_slug);
        if !doc {return j_encode(puppy_live_err(cg_error));}
        let mu=m_cat(puppy_remote_server,m_cat("/api/projects/",m_cat(puppy_remote_url_enc(puppy_remote_slug),"/meta")));
        let mres=puppy_remote_req("GET",mu,"",0,0);
        let out=puppy_live_ok();
        cg_j_text(out,"mode","server");
        cg_j_text(out,"format",puppy_format_name(puppy_file_format));
        cg_j_text(out,"server",puppy_remote_server);
        cg_j_text(out,"project",puppy_remote_slug);
        cg_j_text(out,"name",puppy_remote_last_name);
        cg_j_int(out,"revision",puppy_remote_last_rev);
        cg_j_int(out,"itemCount",cg_j_count(j_get(doc,"items")));
        let act=cad_project_item(doc);
        if act {cg_j_text(out,"activeItem",j_string(act,"name"));}
        if load64(mres) && load64(mres+8)==200 {
            let mp=j_parse(load64(mres+16));
            if mp {
                if j_get(mp,"peers") {cg_j_set(out,"peers",j_get(mp,"peers"));}
                if j_get(mp,"activity") {cg_j_set(out,"activity",j_get(mp,"activity"));}
            }
        }
        let st_local=puppy_live_cmd_status(doc);
        let eh=j_get(st_local,"editHistory");
        if eh {j_add(out,"editHistory",j_parse(j_encode(eh)));}
        return j_encode(out);
    }

    if m_eq(cmd,"inspect") {
        let doc=puppy_remote_fetch_doc(puppy_remote_slug);
        if !doc {return j_encode(puppy_live_err(cg_error));}
        return j_encode(puppy_live_cmd_inspect(doc,args));
    }

    if m_eq(cmd,"query") || m_eq(cmd,"check_requirements") {
        let doc=puppy_remote_fetch_doc(puppy_remote_slug);
        if !doc {return j_encode(puppy_live_err(cg_error));}
        if m_eq(cmd,"check_requirements") {return j_encode(puppy_req_report(doc,args));}
        return j_encode(puppy_live_cmd_query(doc,args));
    }

    if m_eq(cmd,"measure") {
        let doc=puppy_remote_fetch_doc(puppy_remote_slug);
        if !doc {return j_encode(puppy_live_err(cg_error));}
        return j_encode(puppy_live_measure_doc(doc,args));
    }

    if m_eq(cmd,"analyze") {
        let doc=puppy_remote_fetch_doc(puppy_remote_slug);
        if !doc {return j_encode(puppy_live_err(cg_error));}
        let req=j_object();
        let spec=j_get(args,"spec");
        if spec && j_kind(spec)==4 {req=j_parse(j_encode(spec));}
        if m_len(j_string(args,"kind")) {cg_j_set(req,"kind",j_new(2,j_string(args,"kind")));}
        return j_encode(puppy_sim_run(doc,req));
    }

    if m_eq(cmd,"apply") {
        let doc=puppy_remote_fetch_doc(puppy_remote_slug);
        if !doc {return j_encode(puppy_live_err(cg_error));}
        let ops=j_get(args,"ops");
        if !ops || j_kind(ops)!=3 {return j_encode(puppy_live_err("Missing 'ops' array"));}
        let flags=m_take(64);gui__zero(flags,64);
        let first_kind="";let has_cp=0;
        let op=pc_first(ops);let idx=0;
        while op {
            let prev_mut=load64(flags);
            let okind=j_string(op,"op");
            if m_eq(okind,"create_checkpoint") {has_cp=1;}
            cg_begin();
            let next=puppy_live_exec_op(doc,op,flags);
            if !next {
                let err=puppy_live_err(cg_error);
                cg_j_int(err,"failedOpIndex",idx);
                return j_encode(err);
            }
            if !m_len(first_kind) && (load64(flags) && !prev_mut || m_eq(okind,"create_checkpoint")) {
                first_kind=okind;
            }
            doc=next;
            op=load64(op+24);idx=idx+1;
        }
        let lbl=puppy_remote_op_label(first_kind);
        if load64(flags) || has_cp {
            puppy_ehist_inject_into_doc(doc);
            if !puppy_remote_push_doc(puppy_remote_slug,doc,lbl) {
                return j_encode(puppy_live_err(cg_error));
            }
        }
        let out=puppy_live_ok();
        cg_j_int(out,"applied",idx);
        cg_j_text(out,"project",puppy_remote_slug);
        cg_j_int(out,"revision",puppy_remote_last_rev);
        cg_j_text(out,"label",lbl);
        if load64(flags+48) {cg_j_text(out,"lastCreatedId",load64(flags+48));}
        if j_get(args,"requirements") {j_add(out,"requirements",puppy_req_report(doc,args));}
        return j_encode(out);
    }

    if m_eq(cmd,"set_doc") {
        let doc=j_get(args,"document");
        if !doc || j_kind(doc)!=4 {return j_encode(puppy_live_err("Missing 'document' object"));}
        // A direct set-doc may be the first call for this project. Use the
        // destination name instead of inheriting the last catalog entry.
        let url=m_cat(puppy_remote_server,m_cat("/api/projects/",m_cat(puppy_remote_url_enc(puppy_remote_slug),"/meta")));
        let res=puppy_remote_req("GET",url,"",0,0);
        if !load64(res) {return j_encode(puppy_live_err(load64(res+32)));}
        if load64(res+8)!=200 && load64(res+8)!=404 {return j_encode(puppy_live_err("Cannot read project metadata"));}
        let name=j_string(j_parse(load64(res+16)),"name");
        if !m_len(name) {name=m_cat(puppy_remote_slug,".pcad");}
        puppy_remote_last_name=puppy_remote_persist_str(name);
        let staged=j_parse(j_encode(doc));
        if !puppy_remote_push_doc(puppy_remote_slug,staged,"Replaced document") {
            return j_encode(puppy_live_err(cg_error));
        }
        let out=puppy_live_ok();
        cg_j_text(out,"project",puppy_remote_slug);
        cg_j_int(out,"revision",puppy_remote_last_rev);
        if j_get(args,"requirements") {j_add(out,"requirements",puppy_req_report(staged,args));}
        return j_encode(out);
    }

    return j_encode(puppy_live_err(m_cat("Unsupported remote command: ",cmd)));
}

fn puppy_remote_mcp_call(id_json,name,args) {
    if !args {args=j_object();}
    let resp=0;
    if m_eq(name,"cad_catalog_list") {resp=puppy_remote_exec_json("catalog_list",args);}
    else if m_eq(name,"cad_catalog_open") {resp=puppy_remote_exec_json("catalog_open",args);}
    else if m_eq(name,"cad_status") {resp=puppy_remote_exec_json("status",args);}
    else if m_eq(name,"cad_inspect") {resp=puppy_remote_exec_json("inspect",args);}
    else if m_eq(name,"cad_check_requirements") {resp=puppy_remote_exec_json("check_requirements",args);}
    else if m_eq(name,"cad_query") {resp=puppy_remote_exec_json("query",args);}
    else if m_eq(name,"cad_measure") {resp=puppy_remote_exec_json("measure",args);}
    else if m_eq(name,"cad_analyze") {resp=puppy_remote_exec_json("analyze",args);}
    else if m_eq(name,"cad_apply") {resp=puppy_remote_exec_json("apply",args);}
    else if m_eq(name,"cad_set_doc") {resp=puppy_remote_exec_json("set_doc",args);}
    else if m_eq(name,"cad_export") {
        let output=j_string(args,"output");
        let doc=puppy_remote_fetch_doc(puppy_remote_slug);
        if !doc {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
        if !m_len(output) {return puppy_mcp_send_tool_text(id_json,"Missing 'output' path",1);}
        if !puppy_export(doc,output,0) {return puppy_mcp_send_tool_text(id_json,cg_error,1);}
        let res=j_object();j_add(res,"ok",j_new(5,1));cg_j_text(res,"output",output);
        return puppy_mcp_send_tool_text(id_json,j_encode(res),0);
    }else {
        return puppy_mcp_send_tool_text(id_json,m_cat("Tool not available in remote server mode: ",name),1);
    }
    return puppy_mcp_send_tool_text(id_json,resp,!puppy_mcp_resp_ok(resp));
}

fn puppy_remote_live_cli(server,slug,author,sub,argc,argv,idx) {
    puppy_remote_server=puppy_remote_trim_slash(server);
    if slug && m_len(slug) {puppy_remote_slug=slug;}
    if author && m_len(author) {puppy_remote_author=author;}

    let cmd=sub;let args=j_object();
    if m_eq(sub,"catalog") {
        cmd="catalog_list";
        if idx+1<argc {cg_j_text(args,"q",load64(argv+(idx+1)*8));}
    }else if m_eq(sub,"check-requirements") {
        if argc!=idx+2 {return puppy_req_cli_invalid("Expected one requirements file");}
        let spec=puppy_req_input(load64(argv+(idx+1)*8));
        let valid=puppy_req_validate(spec);
        if !j_value(j_get(valid,"ok")) {return puppy_req_cli_invalid(j_string(valid,"error"));}
        cmd="check_requirements";j_add(args,"requirements",spec);
    }else if m_eq(sub,"query") {
        if !puppy_query_flags(args,argc,argv,idx+1) {return puppy_error(cg_error);}
    }else if m_eq(sub,"measure") {
        if idx+1<argc {cg_j_text(args,"a",load64(argv+(idx+1)*8));}
        if idx+2<argc {cg_j_text(args,"b",load64(argv+(idx+2)*8));}
    }else if m_eq(sub,"apply") || m_eq(sub,"set-doc") {
        let src=0;
        if idx+1>=argc || m_eq(load64(argv+(idx+1)*8),"-") {src=puppy_read_stdin();}
        else {
            let arg=load64(argv+(idx+1)*8);
            let first=load8(arg);
            if first==123 || first==91 {src=arg;}
            else if m_eq(sub,"set-doc") {src=puppy_load_pcad_source(arg,0);}
            else {src=puppy_read(arg);}
        }
        if !src {return puppy_error("Cannot read JSON input");}
        let parsed=j_parse(src);
        if !parsed {return puppy_error("Invalid JSON input");}
        if m_eq(sub,"apply") {
            if j_kind(parsed)==3 {cg_j_set(args,"ops",parsed);}
            else {args=parsed;}
        }else {
            cmd="set_doc";
            if j_get(parsed,"document") {args=parsed;}
            else {cg_j_set(args,"document",parsed);}
        }
    }
    let resp=puppy_remote_exec_json(cmd,args);
    m_print(1,resp);m_print(1,"\n");
    if m_eq(cmd,"check_requirements") {return puppy_req_exit(j_parse(resp));}
    if puppy_mcp_resp_ok(resp) {return 0;}
    return 1;
}
