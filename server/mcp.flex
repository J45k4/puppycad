// Pure Flexscript Streamable HTTP MCP endpoint (/mcp, spec 2025-03-26)
// and isolated one-shot subprocess runner (`puppycad --mcp-exec`).

global srv_puppycad_bin=0;
global srv_tool_timeout_ms=60000;
global srv_mcp_sessions=0;
global srv_mcp_envp=0;
global srv_mcp_env_buf=0;

global SRV_MCP_MAX_SESSIONS=128;
global SRV_MCP_SESSION_STRIDE=256; // active(8), last_ms(8), sid(64), owner(64), active_proj(112)
global SRV_MCP_MAX_OUT=16777216;   // 16 MiB stdout cap from --mcp-exec

fn srv_mcp_env_match(entry,key) {
    let i=0;
    while load8(key+i) {
        if load8(entry+i)!=load8(key+i) {return 0;}
        i=i+1;
    }
    return load8(entry+i)==61;
}

fn srv_mcp_envp_init() {
    if srv_mcp_envp {return 1;}
    srv_mcp_envp=alloc(16*8);
    if srv_mcp_envp<=0 {return 0;}
    srv_zero(srv_mcp_envp,16*8);
    let cnt=0;
    let fd=syscall(2,"/proc/self/environ",0x80000,0,0,0,0);
    if fd>=0 {
        srv_mcp_env_buf=alloc(65536);
        if srv_mcp_env_buf>0 {
            let sz=0;let more=1;
            while more && sz<65535 {
                let n=syscall(0,fd,srv_mcp_env_buf+sz,65535-sz,0,0,0);
                if n>0 {sz=sz+n;}
                else if n!=-4 {more=0;}
            }
            store8(srv_mcp_env_buf+sz,0);
            let has_path=0;
            let pos=0;
            while pos<sz && cnt<14 {
                let ent=srv_mcp_env_buf+pos;
                let elen=srv_len(ent);
                if elen>0 {
                    let keep=srv_mcp_env_match(ent,"PATH")
                        || srv_mcp_env_match(ent,"HOME")
                        || srv_mcp_env_match(ent,"XDG_RUNTIME_DIR")
                        || srv_mcp_env_match(ent,"LD_LIBRARY_PATH")
                        || srv_mcp_env_match(ent,"MESA_GL_VERSION_OVERRIDE")
                        || srv_mcp_env_match(ent,"LIBGL_ALWAYS_SOFTWARE")
                        || srv_mcp_env_match(ent,"GALLIUM_DRIVER");
                    if keep {
                        if srv_mcp_env_match(ent,"PATH") {has_path=1;}
                        store64(srv_mcp_envp+cnt*8,ent);
                        cnt=cnt+1;
                    }
                }
                pos=pos+elen+1;
            }
            if !has_path && cnt<15 {
                store64(srv_mcp_envp+cnt*8,"PATH=/usr/local/bin:/usr/bin:/bin");
                cnt=cnt+1;
            }
        }
        syscall(3,fd,0,0,0,0,0);
    }
    if cnt==0 {
        store64(srv_mcp_envp,"PATH=/usr/local/bin:/usr/bin:/bin");
        cnt=1;
    }
    store64(srv_mcp_envp+cnt*8,0);
    return 1;
}

fn srv_mcp_init() {
    srv_mcp_sessions=alloc(SRV_MCP_MAX_SESSIONS*SRV_MCP_SESSION_STRIDE);
    if srv_mcp_sessions<=0 {return 0;}
    srv_zero(srv_mcp_sessions,SRV_MCP_MAX_SESSIONS*SRV_MCP_SESSION_STRIDE);
    return srv_mcp_envp_init();
}

fn srv_mcp_session_create(owner_id) {
    let sid=srv_random_token("mcp_",24);
    if !sid {return 0;}
    let now=srv_now_ms();
    let free_slot=-1;let oldest_slot=0;let oldest_ms=now;
    let i=0;
    while i<SRV_MCP_MAX_SESSIONS {
        let s=srv_mcp_sessions+i*SRV_MCP_SESSION_STRIDE;
        if !load64(s) {
            if free_slot<0 {free_slot=i;}
        }else if load64(s+8)<oldest_ms {
            oldest_ms=load64(s+8);oldest_slot=i;
        }
        i=i+1;
    }
    let idx=free_slot;if idx<0 {idx=oldest_slot;}
    let s=srv_mcp_sessions+idx*SRV_MCP_SESSION_STRIDE;
    srv_zero(s,SRV_MCP_SESSION_STRIDE);
    store64(s,1);
    store64(s+8,now);
    srv_set_cstr(s+16,64,sid,srv_len(sid));
    srv_set_cstr(s+80,64,owner_id,srv_len(owner_id));
    return sid;
}

fn srv_mcp_session_find(sid,owner_id) {
    if !sid || !load8(sid) {return 0;}
    let i=0;
    while i<SRV_MCP_MAX_SESSIONS {
        let s=srv_mcp_sessions+i*SRV_MCP_SESSION_STRIDE;
        if load64(s) && srv_eq(s+16,sid) {
            if owner_id && load8(owner_id) && !srv_eq(s+80,owner_id) {return -1;}
            store64(s+8,srv_now_ms());
            return s;
        }
        i=i+1;
    }
    return 0;
}

fn srv_mcp_session_expire(now) {
    if !srv_mcp_sessions {return 0;}
    let i=0;
    while i<SRV_MCP_MAX_SESSIONS {
        let s=srv_mcp_sessions+i*SRV_MCP_SESSION_STRIDE;
        if load64(s) && now-load64(s+8)>7200000 { // 2 h idle TTL
            store64(s,0);
        }
        i=i+1;
    }
    return 1;
}

// --- Temp sandbox directory helpers ---
fn srv_mktemp_sandbox() {
    let rnd=srv_random_hex(8);
    if !rnd {return 0;}
    let pid=syscall(39,0,0,0,0,0,0);
    let dir=m_cat("/tmp/pcad-mcp-",m_cat(m_int(pid),m_cat("-",rnd)));
    if syscall(83,dir,448,0,0,0,0)!=0 {return 0;} // 0700
    let out=m_cat(dir,"/out");
    if syscall(83,out,448,0,0,0,0)!=0 {
        syscall(84,dir,0,0,0,0,0);
        return 0;
    }
    return dir;
}

fn srv_rm_rf_bounded(dir,depth) {
    if depth>3 {return 0;}
    let dfd=syscall(2,dir,0x90000,0,0,0,0); // O_RDONLY | O_DIRECTORY | O_CLOEXEC
    if dfd<0 {return 0;}
    let buf=alloc(8192);
    if buf>0 {
        let reading=1;
        while reading {
            let n=syscall(217,dfd,buf,8192,0,0,0); // getdents64
            if n<=0 {reading=0;}
            else {
                let off=0;
                while off<n {
                    let reclen=load8(buf+off+16)|(load8(buf+off+17)<<8);
                    let dtype=load8(buf+off+18);
                    let name=buf+off+19;
                    if !srv_eq(name,".") && !srv_eq(name,"..") {
                        let child=m_cat(dir,m_cat("/",name));
                        if dtype==4 {
                            srv_rm_rf_bounded(child,depth+1);
                        }else {
                            if syscall(87,child,0,0,0,0,0)!=0 {
                                srv_rm_rf_bounded(child,depth+1);
                            }
                        }
                    }
                    if reclen<=0 {off=n;}else {off=off+reclen;}
                }
            }
        }
        syscall(11,buf,8192,0,0,0,0);
    }
    syscall(3,dfd,0,0,0,0,0);
    syscall(84,dir,0,0,0,0,0);
    return 1;
}

fn srv_write_file_all(path,ptr,len) {
    let fd=syscall(2,path,0x80241,384,0,0,0); // O_WRONLY|O_CREAT|O_TRUNC|O_CLOEXEC, 0600
    if fd<0 {return 0;}
    let sent=0;let ok=1;
    while ok && sent<len {
        let n=syscall(1,fd,ptr+sent,len-sent,0,0,0);
        if n>0 {sent=sent+n;}
        else if n!=-4 {ok=0;}
    }
    syscall(3,fd,0,0,0,0,0);
    return ok && sent==len;
}

fn srv_read_file_alloc(path,out_size) {
    let fd=syscall(2,path,0x80000,0,0,0,0);
    if fd<0 {return 0;}
    let st=alloc(144);let sz=0;
    if syscall(5,fd,st,0,0,0,0)==0 {sz=load64(st+48);}
    syscall(11,st,144,0,0,0,0);
    if sz<0 || sz>33554432 {syscall(3,fd,0,0,0,0,0);return 0;}
    let buf=alloc(sz+1);
    if buf<=0 {syscall(3,fd,0,0,0,0,0);return 0;}
    let at=0;let ok=1;
    while ok && at<sz {
        let n=syscall(0,fd,buf+at,sz-at,0,0,0);
        if n>0 {at=at+n;}
        else if n!=-4 {ok=0;}
    }
    syscall(3,fd,0,0,0,0,0);
    if !ok {syscall(11,buf,sz+1,0,0,0,0);return 0;}
    store8(buf+at,0);
    if out_size {store64(out_size,at);}
    return buf;
}

fn srv_safe_rel_path(rel) {
    if !rel || !load8(rel) {return 0;}
    if load8(rel)==47 {return 0;}
    let i=0;
    while load8(rel+i) {
        let c=load8(rel+i);
        if c==92 {return 0;}
        if c==46 && load8(rel+i+1)==46 {return 0;}
        i=i+1;
    }
    return 1;
}

fn srv_safe_filename(name) {
    let b=m_buffer();
    let i=0;
    while name && load8(name+i) {
        let c=load8(name+i);
        let ok=(c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) || c==45 || c==95 || c==46;
        if ok {m_append(b,name+i,1);}
        else {m_text(b,"_");}
        i=i+1;
    }
    if load64(b+8)==0 {return "artifact.bin";}
    return m_data(b);
}

// --- Isolated subprocess runner with pipe I/O, close_range, signal reset, and wall-clock kill ---
fn srv_run_mcp_exec(proj_path,sandbox_out,stdin_ptr,stdin_len,timeout_ms,out_buf) {
    if !srv_puppycad_bin || !load8(srv_puppycad_bin) {return -1;}
    let in_p=alloc(8);let out_p=alloc(8);
    store64(in_p,0);store64(out_p,0);
    if syscall(293,in_p,0x80000,0,0,0,0)!=0 {syscall(11,in_p,8,0,0,0,0);syscall(11,out_p,8,0,0,0,0);return -1;}
    if syscall(293,out_p,0x80000,0,0,0,0)!=0 {
        syscall(3,load64(in_p)&0xffffffff,0,0,0,0,0);
        syscall(3,(load64(in_p)>>32)&0xffffffff,0,0,0,0,0);
        syscall(11,in_p,8,0,0,0,0);syscall(11,out_p,8,0,0,0,0);
        return -1;
    }
    let in_r=load64(in_p)&0xffffffff;
    let in_w=(load64(in_p)>>32)&0xffffffff;
    let out_r=load64(out_p)&0xffffffff;
    let out_w=(load64(out_p)>>32)&0xffffffff;
    syscall(11,in_p,8,0,0,0,0);
    syscall(11,out_p,8,0,0,0,0);

    let pid=syscall(57,0,0,0,0,0,0);
    if pid<0 {
        syscall(3,in_r,0,0,0,0,0);syscall(3,in_w,0,0,0,0,0);
        syscall(3,out_r,0,0,0,0,0);syscall(3,out_w,0,0,0,0,0);
        return -1;
    }
    if pid==0 {
        // Unblock all signals and restore default SIGPIPE before execve.
        let zmask=m_take(8);store64(zmask,0);
        syscall(14,2,zmask,0,8,0,0); // SIG_SETMASK
        let dfl=m_take(32);srv_zero(dfl,32);
        syscall(13,13,dfl,0,8,0,0); // SIGPIPE -> SIG_DFL

        syscall(33,in_r,0,0,0,0,0);
        syscall(33,out_w,1,0,0,0,0);
        let devnull=syscall(2,"/dev/null",2,0,0,0,0);
        if devnull>=0 {syscall(33,devnull,2,0,0,0,0);}
        // Close every inherited fd >= 3 so listener, SSE clients, and FlexDB fd never leak.
        if syscall(436,3,4294967295,0,0,0,0)!=0 {
            let fdi=3;while fdi<256 {syscall(3,fdi,0,0,0,0,0);fdi=fdi+1;}
        }
        let argv=m_take(64);
        store64(argv,srv_puppycad_bin);
        store64(argv+8,"--mcp-exec");
        store64(argv+16,"--project");
        store64(argv+24,proj_path);
        store64(argv+32,"--sandbox-dir");
        store64(argv+40,sandbox_out);
        store64(argv+48,0);
        syscall(59,srv_puppycad_bin,argv,srv_mcp_envp,0,0,0);
        syscall(60,127,0,0,0,0,0);
        return 0;
    }

    syscall(3,in_r,0,0,0,0,0);
    syscall(3,out_w,0,0,0,0,0);
    syscall(72,in_w,4,0x800,0,0,0);
    syscall(72,out_r,4,0x800,0,0,0);

    let deadline=srv_now_ms()+timeout_ms;
    let in_off=0;let in_open=1;
    let out_open=1;let timed_out=0;
    if stdin_len<=0 {syscall(3,in_w,0,0,0,0,0);in_open=0;}

    let pfds=alloc(16);
    let scratch=alloc(65536);
    while (in_open || out_open) && !timed_out {
        let now=srv_now_ms();
        let rem=deadline-now;
        if rem<=0 {timed_out=1;}
        else {
            if rem>250 {rem=250;}
            let nf=0;let in_slot=-1;let out_slot=-1;
            if in_open {
                store64(pfds+nf*8,(in_w&0xffffffff)|(4<<32)); // POLLOUT
                in_slot=nf;nf=nf+1;
            }
            if out_open {
                store64(pfds+nf*8,(out_r&0xffffffff)|(1<<32)); // POLLIN
                out_slot=nf;nf=nf+1;
            }
            let pr=syscall(7,pfds,nf,rem,0,0,0);
            if pr>0 {
                if in_slot>=0 {
                    let irev=(load64(pfds+in_slot*8)>>48)&0xffff;
                    if irev {
                        let left=stdin_len-in_off;
                        if left>65536 {left=65536;}
                        let nw=syscall(1,in_w,stdin_ptr+in_off,left,0,0,0);
                        if nw>0 {
                            in_off=in_off+nw;
                            if in_off>=stdin_len {syscall(3,in_w,0,0,0,0,0);in_open=0;}
                        }else if nw!=-4 && nw!=-11 {
                            syscall(3,in_w,0,0,0,0,0);in_open=0;
                        }
                    }
                }
                if out_slot>=0 {
                    let orev=(load64(pfds+out_slot*8)>>48)&0xffff;
                    if orev {
                        let nr=syscall(0,out_r,scratch,65536,0,0,0);
                        if nr>0 {
                            if load64(out_buf+8)+nr<=SRV_MCP_MAX_OUT {
                                srv_buf_append(out_buf,scratch,nr);
                            }else {
                                timed_out=2;
                            }
                        }else if nr==0 {
                            syscall(3,out_r,0,0,0,0,0);out_open=0;
                        }else if nr!=-4 && nr!=-11 {
                            syscall(3,out_r,0,0,0,0,0);out_open=0;
                        }
                    }
                }
            }
        }
    }
    syscall(11,pfds,16,0,0,0,0);
    syscall(11,scratch,65536,0,0,0,0);
    if in_open {syscall(3,in_w,0,0,0,0,0);}
    if out_open {syscall(3,out_r,0,0,0,0,0);}
    if timed_out {
        syscall(62,pid,9,0,0,0,0); // SIGKILL
    }
    let st=alloc(8);store64(st,0);
    syscall(61,pid,st,0,0,0,0); // wait4
    let raw_st=load64(st)&0xffffffff;
    syscall(11,st,8,0,0,0,0);
    if timed_out==1 {return -2;}
    if timed_out==2 {return -3;}
    if (raw_st&0x7f)!=0 {return -4;}
    return (raw_st>>8)&0xff;
}

// --- JSON-RPC / MCP helpers ---
fn srv_mcp_send_rpc_res(fd,id_json,res_json,extra_hdr,deadline) {
    let b=m_buffer();
    m_text(b,"{\"jsonrpc\":\"2.0\",\"id\":");
    m_text(b,id_json);
    m_text(b,",\"result\":");
    m_text(b,res_json);
    m_text(b,"}");
    let s=m_data(b);
    return srv_send_response(fd,"200 OK","application/json; charset=utf-8",extra_hdr,s,srv_len(s),deadline);
}

fn srv_mcp_send_rpc_err(fd,id_json,code,msg,extra_hdr,deadline) {
    let b=m_buffer();
    m_text(b,"{\"jsonrpc\":\"2.0\",\"id\":");
    if id_json && load8(id_json) {m_text(b,id_json);}else {m_text(b,"null");}
    m_text(b,",\"error\":{\"code\":");
    m_text(b,j_signed(code));
    m_text(b,",\"message\":");
    m_escape(b,msg,1);
    m_text(b,"}}");
    let s=m_data(b);
    return srv_send_response(fd,"200 OK","application/json; charset=utf-8",extra_hdr,s,srv_len(s),deadline);
}

fn srv_mcp_send_tool_text(fd,id_json,text,is_error,extra_hdr,deadline) {
    let res=m_buffer();
    m_text(res,"{\"content\":[{\"type\":\"text\",\"text\":");
    m_escape(res,text,1);
    m_text(res,"}],\"isError\":");
    if is_error {m_text(res,"true");}else {m_text(res,"false");}
    m_text(res,"}");
    return srv_mcp_send_rpc_res(fd,id_json,m_data(res),extra_hdr,deadline);
}

fn srv_mcp_tools_json() {
    let b=m_buffer();
    m_text(b,"{\"tools\":[");
    m_text(b,"{\"name\":\"cad_catalog_list\",\"description\":\"List and search designs owned by the caller in the PuppyCAD project catalog.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"q\":{\"type\":\"string\"},\"domain\":{\"type\":\"string\",\"enum\":[\"all\",\"3d\",\"pcb\",\"3d+pcb\"]},\"live\":{\"type\":\"boolean\"}}}},");
    m_text(b,"{\"name\":\"cad_catalog_open\",\"description\":\"Select the active project for this MCP session, or create a new blank design with create=true. Returns viewerUrl.\",\"annotations\":{\"readOnlyHint\":false,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"create\":{\"type\":\"boolean\"},\"name\":{\"type\":\"string\"},\"description\":{\"type\":\"string\"},\"tags\":{\"type\":\"string\"}},\"required\":[\"project\"]}},");
    m_text(b,"{\"name\":\"cad_revisions\",\"description\":\"List saved revision snapshots for a project.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"}}}},");
    m_text(b,"{\"name\":\"cad_revert\",\"description\":\"Restore a project to a previous saved revision snapshot (creates a new revision and broadcasts live SSE update).\",\"annotations\":{\"readOnlyHint\":false,\"destructiveHint\":true,\"idempotentHint\":false,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"revision\":{\"type\":\"integer\"}},\"required\":[\"revision\"]}},");
    m_text(b,"{\"name\":\"cad_share\",\"description\":\"Generate or rotate a read-only share URL for a project.\",\"annotations\":{\"readOnlyHint\":false,\"destructiveHint\":false,\"idempotentHint\":false,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"}}}},");
    m_text(b,"{\"name\":\"cad_status\",\"description\":\"Get project status, format, active item, revision, peers, and edit history.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"}}}},");
    m_text(b,"{\"name\":\"cad_inspect\",\"description\":\"Read the project document JSON or compact summary of items/features/instances/mates.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"summary\":{\"type\":\"boolean\"}}}},");
    m_text(b,"{\"name\":\"cad_query\",\"description\":\"Query evaluated 3D geometry bounds, edges/faces, electrical netlist/ERC, PCB DRC, BOM, mass properties, Mechanical Rules Check (MRC), shell audit, beam FEA, aero, PDN resistance, or 2D cross-section.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"include_edges\":{\"type\":\"boolean\"},\"include_faces\":{\"type\":\"boolean\"},\"include_netlist\":{\"type\":\"boolean\"},\"include_pcb\":{\"type\":\"boolean\"},\"include_bom\":{\"type\":\"boolean\"},\"include_bom_usage\":{\"type\":\"boolean\"},\"include_mass\":{\"type\":\"boolean\"},\"include_audit\":{\"type\":\"boolean\"},\"include_fea\":{\"type\":\"boolean\"},\"include_aero\":{\"type\":\"boolean\"},\"include_section_props\":{\"type\":\"boolean\"},\"include_mrc\":{\"type\":\"boolean\"},\"require_joint_specs\":{\"type\":\"boolean\"},\"sweep_joints\":{\"type\":\"boolean\"},\"board\":{\"type\":\"string\"},\"assembly\":{\"type\":\"string\"},\"animation\":{\"type\":\"string\"},\"samples\":{\"type\":\"integer\"},\"include_pdn\":{\"type\":\"boolean\"},\"pdn\":{\"type\":\"object\"},\"include_section\":{\"type\":\"boolean\"},\"axis\":{\"type\":\"string\"},\"offsetMm\":{\"type\":\"number\"}}}},");
    m_text(b,"{\"name\":\"cad_analyze\",\"description\":\"Run native engineering simulations: shell_audit, section_props, beam_fea, size_opt, solid_fea, topo_opt, aero, crash, vehicle, motor (coupled drive review) or an individual motor study. Inspect status and issues separately from ok.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"kind\":{\"type\":\"string\",\"enum\":[\"shell_audit\",\"section_props\",\"beam_fea\",\"size_opt\",\"solid_fea\",\"topo_opt\",\"aero\",\"crash\",\"vehicle\",\"motor\",\"winding\",\"electromagnetics\",\"thermal_network\",\"gear_analysis\",\"tolerance_stack\",\"bearing_load\",\"power_integrity\",\"fatigue\",\"drive_cycle\"]},\"spec\":{\"type\":\"object\"}},\"required\":[\"kind\"]}},");
    m_text(b,"{\"name\":\"cad_measure\",\"description\":\"Measure pairwise clearance/overlap between two objects, scan all pairs (AABB or exact BVH mesh), or sweep an animation clip.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"a\":{\"type\":\"string\"},\"b\":{\"type\":\"string\"},\"animation\":{\"type\":\"string\"},\"samples\":{\"type\":\"integer\"},\"mesh\":{\"type\":\"boolean\"},\"clearance\":{\"type\":\"boolean\"}}}},");
    m_text(b,"{\"name\":\"cad_check_requirements\",\"description\":\"Evaluate a version 1 product requirements spec against an assembly.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"requirements\":{\"type\":\"object\"}},\"required\":[\"requirements\"]}},");
    m_text(b,"{\"name\":\"cad_apply\",\"description\":\"Apply an atomic batch of CAD/ECAD/PCB/MRC operations, save a new revision, and broadcast live SSE updates to open browser viewers. Supports optional expected_revision for optimistic locking. Host-path ops (import_step, import_footprint, export_pcb_fab, export_section, save, file-path set_footprint_model) are blocked remotely.\",\"annotations\":{\"readOnlyHint\":false,\"destructiveHint\":false,\"idempotentHint\":false,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"expected_revision\":{\"type\":\"integer\"},\"ops\":{\"type\":\"array\",\"items\":{\"type\":\"object\"}},\"requirements\":{\"type\":\"object\"}},\"required\":[\"ops\"]}},");
    m_text(b,"{\"name\":\"cad_set_doc\",\"description\":\"Replace the full project document atomically, save a new revision, and broadcast live SSE updates. Supports optional expected_revision.\",\"annotations\":{\"readOnlyHint\":false,\"destructiveHint\":true,\"idempotentHint\":false,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"expected_revision\":{\"type\":\"integer\"},\"document\":{\"type\":\"object\"},\"requirements\":{\"type\":\"object\"}},\"required\":[\"document\"]}},");
    m_text(b,"{\"name\":\"cad_screenshot\",\"description\":\"Render a headless 3D PNG screenshot and return it inline as MCP image content (no filesystem paths).\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"view\":{\"type\":\"string\",\"enum\":[\"current\",\"iso\",\"top\",\"front\",\"right\",\"back\",\"left\",\"bottom\",\"fit\"]},\"yaw\":{\"type\":\"number\"},\"pitch\":{\"type\":\"number\"},\"roll\":{\"type\":\"number\"},\"zoom\":{\"type\":\"number\"},\"pan\":{\"type\":\"array\",\"items\":{\"type\":\"number\"}},\"orthographic\":{\"type\":\"boolean\"},\"fit\":{\"type\":\"boolean\"},\"width\":{\"type\":\"integer\"},\"height\":{\"type\":\"integer\"},\"animation\":{\"type\":\"string\"},\"at_ms\":{\"type\":\"integer\"},\"clean\":{\"type\":\"boolean\"},\"studio\":{\"type\":\"boolean\"},\"grid\":{\"type\":\"boolean\"},\"planes\":{\"type\":\"boolean\"},\"sketches\":{\"type\":\"boolean\"},\"dimensions\":{\"type\":\"boolean\"},\"mrc_overlay\":{\"type\":\"boolean\"}}}},");
    m_text(b,"{\"name\":\"cad_export\",\"description\":\"Export a project to a short-lived signed HTTPS download URL using a format allowlist (step, stl, 3mf, pdf, net, net.json, kicad_pcb, bom.csv, bom.json, pcad.ir, json).\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"format\":{\"type\":\"string\",\"enum\":[\"step\",\"stl\",\"3mf\",\"pdf\",\"net\",\"net.json\",\"kicad_pcb\",\"bom.csv\",\"bom.json\",\"pcad.ir\",\"json\"]},\"assembly\":{\"type\":\"string\"}},\"required\":[\"format\"]}},");
    m_text(b,"{\"name\":\"cad_export_fab\",\"description\":\"Export PCB Gerber/Excellon/CPL/BOM fabrication files and return signed download URLs.\",\"annotations\":{\"readOnlyHint\":true,\"destructiveHint\":false,\"idempotentHint\":true,\"openWorldHint\":false},\"inputSchema\":{\"type\":\"object\",\"properties\":{\"project\":{\"type\":\"string\"},\"board\":{\"type\":\"string\"}}}}");
    m_text(b,"]}");
    return m_data(b);
}

fn srv_mcp_blank_doc_json(name) {
    let o=j_object();
    j_add(o,"version",j_number(4));
    j_add(o,"revision",j_number(0));
    let sp=j_array();j_add(sp,0,j_number(0));j_add(o,"selectedPath",sp);
    let item=j_object();
    j_add(item,"id",j_text("native-part-1"));
    j_add(item,"type",j_text("part"));
    j_add(item,"name",j_text(name));
    let data=j_object();
    j_add(data,"features",j_array());
    let cad=j_object();
    let nodes=j_parse("[{\"id\":\"plane-top\",\"type\":\"referencePlane\",\"name\":\"Top\",\"plane\":\"XY\"},{\"id\":\"plane-front\",\"type\":\"referencePlane\",\"name\":\"Front\",\"plane\":\"XZ\"},{\"id\":\"plane-right\",\"type\":\"referencePlane\",\"name\":\"Right\",\"plane\":\"YZ\"},{\"id\":\"native-sketch-1\",\"type\":\"sketch\",\"name\":\"Sketch 1\",\"targetId\":\"plane-top\",\"relations\":[],\"variables\":[],\"dimensions\":[]}]");
    j_add(cad,"nodes",nodes);
    let roots=j_parse("[\"plane-top\",\"plane-front\",\"plane-right\",\"native-sketch-1\"]");
    j_add(cad,"rootNodeIds",roots);
    j_add(data,"cad",cad);
    let tree=j_parse("{\"orderedNodeIds\":[\"native-sketch-1\"],\"dirtySketchIds\":[]}");
    j_add(data,"tree",tree);
    j_add(item,"data",data);
    let items=j_array();j_add(items,0,item);j_add(o,"items",items);
    return j_encode(o);
}

fn srv_mcp_project_ext(name) {
    let n=srv_len(name);
    if srv_ends_with(name,n,".pcad.ir") {return ".pcad.ir";}
    if srv_ends_with(name,n,".json") {return ".json";}
    return ".pcad";
}

fn srv_mcp_is_write_tool(name,args) {
    if srv_eq(name,"cad_apply") || srv_eq(name,"cad_set_doc") || srv_eq(name,"cad_revert") || srv_eq(name,"cad_share") {return 1;}
    if srv_eq(name,"cad_catalog_open") && j_value(j_get(args,"create")) {return 1;}
    return 0;
}

fn srv_mcp_handle_tool_call(fd,db,table,meta_table,hdr_ptr,hdr_end,owner_id,scopes,session,id_json,name,args,extra_hdr,deadline) {
    if !args || j_kind(args)!=4 {args=j_object();}
    let base=srv_public_base(hdr_ptr,hdr_end);
    let is_write=srv_mcp_is_write_tool(name,args);
    if srv_auth_enabled {
        if is_write && !srv_scope_has(scopes,"projects:write") {
            return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Insufficient scope: projects:write required\"}",1,extra_hdr,deadline);
        }
        if !is_write && !srv_scope_has(scopes,"projects:read") && !srv_scope_has(scopes,"projects:write") {
            return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Insufficient scope: projects:read required\"}",1,extra_hdr,deadline);
        }
    }

    // 1. Direct FlexDB tools: catalog_list, catalog_open, revisions, revert, share.
    if srv_eq(name,"cad_catalog_list") {
        let qv=j_string(args,"q");let dv=j_string(args,"domain");
        let want_live=j_value(j_get(args,"live"))!=0;
        let q=flexdb_query(db);if !q {return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Query failed\"}",1,extra_hdr,deadline);}
        let res=flexdb_scan(q,table);
        let arr=j_array();
        if res {
            let cnt=flexdb_count(res);let i=0;
            let st_buf=alloc(16);
            while i<cnt {
                let row=flexdb_at(res,i);
                let slug=srv_cell_to_cstr(flexdb_cell(row,0));
                if srv_project_can_access(db,slug,owner_id,scopes,0) {
                    let pname=srv_cell_to_cstr(flexdb_cell(row,1));
                    let desc=srv_buf_new(256);let tags=srv_buf_new(128);
                    let dom=srv_buf_new(32);let sum=srv_buf_new(128);
                    srv_read_meta_fields(db,meta_table,slug,desc,tags,dom,sum,st_buf,0,0,st_buf+8);
                    let rev=load64(st_buf);if rev<=0 {rev=1;}
                    let peers=srv_peer_count_slug(slug,0);
                    let keep=1;
                    if load8(qv) {
                        let m=srv_ci_contains(pname,srv_len(pname),qv,srv_len(qv))
                            || srv_ci_contains(slug,srv_len(slug),qv,srv_len(qv))
                            || srv_ci_contains(load64(desc),load64(desc+8),qv,srv_len(qv))
                            || srv_ci_contains(load64(tags),load64(tags+8),qv,srv_len(qv));
                        if !m {keep=0;}
                    }
                    let dstr=load64(dom);if !load8(dstr) {dstr="3d";}
                    if keep && load8(dv) && !srv_eq(dv,"all") && !srv_ci_contains(dstr,srv_len(dstr),dv,srv_len(dv)) {keep=0;}
                    if keep && want_live && peers<=0 {keep=0;}
                    if keep {
                        let item=j_object();
                        j_add(item,"id",j_text(slug));
                        j_add(item,"name",j_text(pname));
                        j_add(item,"domain",j_text(dstr));
                        j_add(item,"revision",j_number(rev));
                        j_add(item,"sizeBytes",j_number(flexdb_word(flexdb_cell(row,3))));
                        j_add(item,"liveCount",j_number(peers));
                        j_add(item,"viewerUrl",j_text(m_cat(base,m_cat("/project/",m_cat(slug,"?live=1")))));
                        j_add(arr,0,item);
                    }
                    srv_buf_free(desc);srv_buf_free(tags);srv_buf_free(dom);srv_buf_free(sum);
                }
                i=i+1;
            }
            syscall(11,st_buf,16,0,0,0,0);
        }
        flexdb_query_close(q);
        let out=j_object();
        j_add(out,"ok",j_new(5,1));
        j_add(out,"count",j_number(0));
        let cn=0;let ch=load64(arr+16);while ch {cn=cn+1;ch=load64(ch+24);}
        let co=j_get(out,"count");store64(co+8,cn);
        j_add(out,"projects",arr);
        return srv_mcp_send_tool_text(fd,id_json,j_encode(out),0,extra_hdr,deadline);
    }

    if srv_eq(name,"cad_catalog_open") {
        let slug=j_string(args,"project");
        if !srv_slug_valid(slug,srv_len(slug)) {
            return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Invalid project slug\"}",1,extra_hdr,deadline);
        }
        let exists=srv_find_rowid(db,table,slug)>0;
        if exists && !srv_project_can_access(db,slug,owner_id,scopes,0) {
            return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Forbidden\"}",1,extra_hdr,deadline);
        }
        let created=0;
        if !exists {
            if !j_value(j_get(args,"create")) {
                return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Project not found (pass create=true to create)\"}",1,extra_hdr,deadline);
            }
            let pname=j_string(args,"name");if !load8(pname) {pname=m_cat(slug,".pcad");}
            let blank=srv_mcp_blank_doc_json(pname);
            let up=srv_upsert_project(db,table,slug,pname,blank,srv_len(blank));
            if !up {return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Failed to create project\"}",1,extra_hdr,deadline);}
            srv_acl_ensure(db,slug,owner_id);
            srv_upsert_meta(db,meta_table,slug,j_string(args,"description"),j_string(args,"tags"),"3d","New design","MCP Agent","Created project",0,0,0);
            let cb=srv_buf_new(128);srv_buf_text(cb,"{\"id\":");srv_buf_json_str(cb,slug,srv_len(slug));srv_buf_text(cb,"}");
            srv_sse_broadcast_raw(0,1,"catalog_update",load64(cb),load64(cb+8));
            srv_buf_free(cb);
            created=1;
        }
        if session && session>0 {srv_set_cstr(session+144,112,slug,srv_len(slug));}
        let st_buf=alloc(16);
        srv_read_meta_fields(db,meta_table,slug,0,0,0,0,st_buf,0,0,st_buf+8);
        let rev=load64(st_buf);if rev<=0 {rev=1;}
        syscall(11,st_buf,16,0,0,0,0);
        let out=j_object();
        j_add(out,"ok",j_new(5,1));
        j_add(out,"project",j_text(slug));
        j_add(out,"created",j_new(5,created));
        j_add(out,"revision",j_number(rev));
        j_add(out,"viewerUrl",j_text(m_cat(base,m_cat("/project/",m_cat(slug,"?live=1")))));
        return srv_mcp_send_tool_text(fd,id_json,j_encode(out),0,extra_hdr,deadline);
    }

    // Resolve target project slug for remaining tools.
    let slug=j_string(args,"project");
    if !load8(slug) && session && session>0 {slug=session+144;}
    if !srv_slug_valid(slug,srv_len(slug)) {
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"No active project (call cad_catalog_open or pass 'project')\"}",1,extra_hdr,deadline);
    }
    if !srv_project_can_access(db,slug,owner_id,scopes,is_write) {
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Forbidden\"}",1,extra_hdr,deadline);
    }

    if srv_eq(name,"cad_revisions") {
        return srv_mcp_send_tool_text(fd,id_json,srv_revisions_json(db,table,meta_table,slug),0,extra_hdr,deadline);
    }
    if srv_eq(name,"cad_revert") {
        let trev=j_integer(args,"revision");
        let nrev_p=alloc(8);store64(nrev_p,0);
        let rc=srv_revert_project(db,table,meta_table,slug,trev,"MCP Agent",nrev_p);
        let nrev=load64(nrev_p);syscall(11,nrev_p,8,0,0,0,0);
        if rc<0 {return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Revision snapshot not found\"}",1,extra_hdr,deadline);}
        if rc==0 {return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Revert failed\"}",1,extra_hdr,deadline);}
        let out=j_object();
        j_add(out,"ok",j_new(5,1));
        j_add(out,"project",j_text(slug));
        j_add(out,"revertedTo",j_number(trev));
        j_add(out,"revision",j_number(nrev));
        j_add(out,"viewerUrl",j_text(m_cat(base,m_cat("/project/",m_cat(slug,"?live=1")))));
        return srv_mcp_send_tool_text(fd,id_json,j_encode(out),0,extra_hdr,deadline);
    }
    if srv_eq(name,"cad_share") {
        let tok=srv_acl_set_share(db,slug,owner_id);
        if !tok {return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Failed to create share link\"}",1,extra_hdr,deadline);}
        let out=j_object();
        j_add(out,"ok",j_new(5,1));
        j_add(out,"project",j_text(slug));
        j_add(out,"shareUrl",j_text(m_cat(base,m_cat("/share/",tok))));
        return srv_mcp_send_tool_text(fd,id_json,j_encode(out),0,extra_hdr,deadline);
    }

    // 2. CAD engine tools executed in an isolated one-shot `puppycad --mcp-exec` sandbox.
    let q=flexdb_query(db);
    if !q {return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Query failed\"}",1,extra_hdr,deadline);}
    let res=flexdb_where(q,flexdb_scan(q,table),0,flexdb_eq(),flexdb_text(q,slug));
    if !res || flexdb_count(res)==0 {
        flexdb_query_close(q);
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Project not found\"}",1,extra_hdr,deadline);
    }
    let row=flexdb_at(res,0);
    let pname=srv_cell_to_cstr(flexdb_cell(row,1));
    let bc=flexdb_cell(row,4);
    let sz=flexdb_bytes(bc);
    let pbuf=alloc(sz+1);
    let got=0;
    if pbuf>0 {got=flexdb_blob_read(bc,0,pbuf,sz);}
    flexdb_query_close(q);
    if got!=sz {
        if pbuf>0 {syscall(11,pbuf,sz+1,0,0,0,0);}
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Failed to read project blob\"}",1,extra_hdr,deadline);
    }

    let st_buf=alloc(16);
    srv_read_meta_fields(db,meta_table,slug,0,0,0,0,st_buf,0,0,st_buf+8);
    let base_rev=load64(st_buf);if base_rev<=0 {base_rev=1;}
    syscall(11,st_buf,16,0,0,0,0);

    // Optional optimistic lock check before running expensive mutating tool.
    let has_exp=j_get(args,"expected_revision")!=0;
    let exp_rev=j_integer(args,"expected_revision");
    if is_write && srv_policy_rev_conflict(1,has_exp,exp_rev,base_rev) {
        syscall(11,pbuf,sz+1,0,0,0,0);
        let co=j_object();
        j_add(co,"ok",j_new(5,0));
        j_add(co,"error",j_text("Revision conflict"));
        j_add(co,"currentRevision",j_number(base_rev));
        return srv_mcp_send_tool_text(fd,id_json,j_encode(co),1,extra_hdr,deadline);
    }

    let sbox=srv_mktemp_sandbox();
    if !sbox {
        syscall(11,pbuf,sz+1,0,0,0,0);
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Failed to create sandbox dir\"}",1,extra_hdr,deadline);
    }
    let proj_path=m_cat(sbox,m_cat("/proj",srv_mcp_project_ext(pname)));
    let sbox_out=m_cat(sbox,"/out");
    let wrote=srv_write_file_all(proj_path,pbuf,sz);
    syscall(11,pbuf,sz+1,0,0,0,0);
    if !wrote {
        srv_rm_rf_bounded(sbox,0);
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Failed to stage project file\"}",1,extra_hdr,deadline);
    }

    let exec_req=j_object();
    j_add(exec_req,"name",j_text(name));
    j_add(exec_req,"arguments",args);
    let exec_in=j_encode(exec_req);

    let out_buf=srv_buf_new(4096);
    let rc=srv_run_mcp_exec(proj_path,sbox_out,exec_in,srv_len(exec_in),srv_tool_timeout_ms,out_buf);
    if rc==-2 {
        srv_buf_free(out_buf);srv_rm_rf_bounded(sbox,0);
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Tool execution timed out\"}",1,extra_hdr,deadline);
    }
    if rc==-3 {
        srv_buf_free(out_buf);srv_rm_rf_bounded(sbox,0);
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Tool output exceeded 16 MiB limit\"}",1,extra_hdr,deadline);
    }
    if rc!=0 || load64(out_buf+8)==0 {
        srv_buf_free(out_buf);srv_rm_rf_bounded(sbox,0);
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Worker process failed\"}",1,extra_hdr,deadline);
    }

    let parsed=j_parse(m_slice(load64(out_buf),load64(out_buf+8)));
    srv_buf_free(out_buf);
    if !parsed || j_kind(parsed)!=4 {
        srv_rm_rf_bounded(sbox,0);
        return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Invalid worker JSON output\"}",1,extra_hdr,deadline);
    }

    let ok_flag=j_value(j_get(parsed,"ok"))!=0;
    let mutated=j_value(j_get(parsed,"mutated"))!=0;
    let cur_rev=base_rev;
    if ok_flag && mutated {
        // Re-check current revision right before committing mutation.
        let stb=alloc(16);
        srv_read_meta_fields(db,meta_table,slug,0,0,0,0,stb,0,0,stb+8);
        let latest_rev=load64(stb);if latest_rev<=0 {latest_rev=1;}
        syscall(11,stb,16,0,0,0,0);
        if has_exp && exp_rev!=latest_rev {
            srv_rm_rf_bounded(sbox,0);
            let co=j_object();
            j_add(co,"ok",j_new(5,0));
            j_add(co,"error",j_text("Revision conflict"));
            j_add(co,"currentRevision",j_number(latest_rev));
            return srv_mcp_send_tool_text(fd,id_json,j_encode(co),1,extra_hdr,deadline);
        }
        let nsz_p=alloc(8);store64(nsz_p,0);
        let nbuf=srv_read_file_alloc(proj_path,nsz_p);
        let nsz=load64(nsz_p);syscall(11,nsz_p,8,0,0,0,0);
        if !nbuf {
            srv_rm_rf_bounded(sbox,0);
            return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Failed to read mutated project\"}",1,extra_hdr,deadline);
        }
        srv_rev_snapshot_current(db,table,meta_table,slug);
        let updated=srv_upsert_project(db,table,slug,pname,nbuf,nsz);
        syscall(11,nbuf,nsz+1,0,0,0,0);
        if !updated {
            srv_rm_rf_bounded(sbox,0);
            return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Failed to save updated project\"}",1,extra_hdr,deadline);
        }
        let lbl=j_string(parsed,"label");if !load8(lbl) {lbl="Updated via MCP";}
        cur_rev=srv_upsert_meta(db,meta_table,slug,0,0,0,0,"MCP Agent",lbl,1,0,0);
        if cur_rev<=0 {cur_rev=latest_rev+1;}
        srv_activity_push(slug,cur_rev,updated,"MCP Agent",lbl,"mcp");
        srv_peer_upsert(slug,"mcp","MCP Agent","agent","#38d9f5","mcp",lbl,-1);
        srv_broadcast_presence(slug);

        let ev=srv_buf_new(512);
        srv_buf_text(ev,"{\"id\":");srv_buf_json_str(ev,slug,srv_len(slug));
        srv_buf_text(ev,",\"name\":");srv_buf_json_str(ev,pname,srv_len(pname));
        srv_buf_text(ev,",\"revision\":");srv_buf_int(ev,cur_rev);
        srv_buf_text(ev,",\"updatedAt\":");srv_buf_int(ev,updated);
        srv_buf_text(ev,",\"sizeBytes\":");srv_buf_int(ev,nsz);
        srv_buf_text(ev,",\"author\":\"MCP Agent\",\"label\":");
        srv_buf_json_str(ev,lbl,srv_len(lbl));
        srv_buf_text(ev,",\"clientId\":\"mcp\"");
        srv_buf_text(ev,",\"activity\":");srv_append_activity_json(ev,slug);
        srv_buf_text(ev,"}");
        srv_sse_broadcast_raw(slug,0,"doc_update",load64(ev),load64(ev+8));
        srv_sse_broadcast_raw(0,1,"catalog_update",load64(ev),load64(ev+8));
        srv_buf_free(ev);
    }

    // Store generated export artifacts in FlexDB with short-lived download tokens.
    let arts_in=j_get(parsed,"artifacts");
    if ok_flag && arts_in && j_kind(arts_in)==3 && load64(arts_in+16) {
        let dl_arr=j_array();
        let aitem=load64(arts_in+16);
        while aitem {
            let rel=j_string(aitem,"file");
            let fnm=srv_safe_filename(j_string(aitem,"filename"));
            let mm=j_string(aitem,"mime");if !load8(mm) {mm="application/octet-stream";}
            if srv_safe_rel_path(rel) {
                let fpath=m_cat(sbox_out,m_cat("/",rel));
                let fsz_p=alloc(8);store64(fsz_p,0);
                let fbuf=srv_read_file_alloc(fpath,fsz_p);
                let fsz=load64(fsz_p);syscall(11,fsz_p,8,0,0,0,0);
                if fbuf {
                    let sha_p=m_take(8);store64(sha_p,"");
                    let atok=srv_artifact_store(db,slug,owner_id,fnm,mm,fbuf,fsz,3600000,sha_p);
                    syscall(11,fbuf,fsz+1,0,0,0,0);
                    if atok {
                        let ao=j_object();
                        j_add(ao,"filename",j_text(fnm));
                        j_add(ao,"mime",j_text(mm));
                        j_add(ao,"sizeBytes",j_number(fsz));
                        j_add(ao,"sha256",j_text(load64(sha_p)));
                        j_add(ao,"expiresInSeconds",j_number(3600));
                        j_add(ao,"downloadUrl",j_text(m_cat(base,m_cat("/api/artifacts/",m_cat(atok,m_cat("/",fnm))))));
                        j_add(dl_arr,0,ao);
                    }
                }
            }
            aitem=load64(aitem+24);
        }
        srv_rm_rf_bounded(sbox,0);
        let resp=j_object();
        j_add(resp,"ok",j_new(5,1));
        j_add(resp,"project",j_text(slug));
        j_add(resp,"revision",j_number(cur_rev));
        j_add(resp,"viewerUrl",j_text(m_cat(base,m_cat("/project/",m_cat(slug,"?live=1")))));
        j_add(resp,"artifacts",dl_arr);
        return srv_mcp_send_tool_text(fd,id_json,j_encode(resp),0,extra_hdr,deadline);
    }

    srv_rm_rf_bounded(sbox,0);

    // Enrich text payload with viewerUrl and revision for mutating tools.
    let content=j_get(parsed,"content");
    if content && j_kind(content)==3 {
        if ok_flag && mutated {
            let first=load64(content+16);
            if first && j_kind(first)==4 && srv_eq(j_string(first,"type"),"text") {
                let txt_obj=j_parse(j_string(first,"text"));
                if txt_obj && j_kind(txt_obj)==4 {
                    j_add(txt_obj,"project",j_text(slug));
                    j_add(txt_obj,"revision",j_number(cur_rev));
                    j_add(txt_obj,"viewerUrl",j_text(m_cat(base,m_cat("/project/",m_cat(slug,"?live=1")))));
                    let tn=j_get(first,"text");
                    store64(tn+8,j_encode(txt_obj));
                }
            }
        }
        let res_obj=j_object();
        j_add(res_obj,"content",content);
        j_add(res_obj,"isError",j_new(5,!ok_flag));
        return srv_mcp_send_rpc_res(fd,id_json,j_encode(res_obj),extra_hdr,deadline);
    }
    return srv_mcp_send_tool_text(fd,id_json,"{\"ok\":false,\"error\":\"Empty worker content\"}",1,extra_hdr,deadline);
}

fn srv_handle_mcp(fd,db,table,meta_table,m_str,hdr_ptr,hdr_end,body_ptr,body_len,deadline) {
    // DNS rebinding / Origin validation when explicit allowed origin is configured.
    if srv_allowed_origin && load8(srv_allowed_origin) && !srv_eq(srv_allowed_origin,"*") {
        let orig=srv_buf_new(256);
        if srv_extract_header(hdr_ptr,hdr_end,"Origin",orig) && load64(orig+8)>0 {
            if !srv_eq(load64(orig),srv_allowed_origin) {
                srv_buf_free(orig);
                return srv_send_error(fd,"403 Forbidden","Origin not allowed",deadline);
            }
        }
        srv_buf_free(orig);
    }

    let owner_p=m_take(8);store64(owner_p,"");
    let scopes_p=m_take(8);store64(scopes_p,"");
    if !srv_authenticate(db,hdr_ptr,hdr_end,owner_p,scopes_p) {
        return srv_send_unauthorized(fd,hdr_ptr,hdr_end,deadline);
    }
    let owner_id=load64(owner_p);
    let scopes=load64(scopes_p);

    if srv_eq(m_str,"GET") {
        let eh="Allow: POST, DELETE, OPTIONS\r\n";
        let body="{\"ok\":false,\"error\":\"Use POST /mcp\"}";
        return srv_send_response(fd,"405 Method Not Allowed","application/json; charset=utf-8",eh,body,srv_len(body),deadline);
    }

    let sid_b=srv_buf_new(128);
    let has_sid=srv_extract_header(hdr_ptr,hdr_end,"Mcp-Session-Id",sid_b) && load64(sid_b+8)>0;
    let req_sid=load64(sid_b);

    if srv_eq(m_str,"DELETE") {
        if has_sid {
            let s=srv_mcp_session_find(req_sid,owner_id);
            if s==-1 {srv_buf_free(sid_b);return srv_send_error(fd,"403 Forbidden","Session owned by another user",deadline);}
            if s>0 {store64(s,0);}
        }
        srv_buf_free(sid_b);
        return srv_send_response(fd,"200 OK","application/json; charset=utf-8",0,"{\"ok\":true}",11,deadline);
    }

    if !srv_eq(m_str,"POST") {
        srv_buf_free(sid_b);
        return srv_send_error(fd,"405 Method Not Allowed","Method not allowed",deadline);
    }

    let req=j_parse(m_slice(body_ptr,body_len));
    if !req || j_kind(req)!=4 {
        srv_buf_free(sid_b);
        return srv_mcp_send_rpc_err(fd,"null",-32700,"Parse error",0,deadline);
    }
    let req_id=j_get(req,"id");
    let method=j_string(req,"method");
    let params=j_get(req,"params");

    // JSON-RPC notifications have no id -> 202 Accepted.
    if !req_id || j_kind(req_id)<=0 || srv_eq(method,"notifications/initialized") {
        srv_buf_free(sid_b);
        return srv_send_response(fd,"202 Accepted","text/plain",0,"",0,deadline);
    }
    let id_json=j_encode(req_id);

    if srv_eq(method,"initialize") {
        let sid=srv_mcp_session_create(owner_id);
        srv_buf_free(sid_b);
        if !sid {return srv_mcp_send_rpc_err(fd,id_json,-32000,"Session creation failed",0,deadline);}
        let eh=m_cat("Mcp-Session-Id: ",m_cat(sid,"\r\n"));
        let res=j_object();
        j_add(res,"protocolVersion",j_text("2025-03-26"));
        let caps=j_object();j_add(caps,"tools",j_object());j_add(res,"capabilities",caps);
        let info=j_object();j_add(info,"name",j_text("puppycad-service"));j_add(info,"version",j_text("1.0.0"));
        j_add(res,"serverInfo",info);
        j_add(res,"instructions",j_text("Call cad_catalog_list or cad_catalog_open to select or create a project. Verify edits with cad_query(include_mrc=true) and cad_screenshot. Use cad_export to get signed download URLs."));
        return srv_mcp_send_rpc_res(fd,id_json,j_encode(res),eh,deadline);
    }

    let session=0;let extra_hdr=0;
    if has_sid {
        session=srv_mcp_session_find(req_sid,owner_id);
        if session==-1 {
            srv_buf_free(sid_b);
            return srv_send_error(fd,"403 Forbidden","Session owned by another user",deadline);
        }
        if session>0 {extra_hdr=m_cat("Mcp-Session-Id: ",m_cat(req_sid,"\r\n"));}
    }
    srv_buf_free(sid_b);

    if srv_eq(method,"ping") {
        return srv_mcp_send_rpc_res(fd,id_json,"{}",extra_hdr,deadline);
    }
    if srv_eq(method,"tools/list") {
        return srv_mcp_send_rpc_res(fd,id_json,srv_mcp_tools_json(),extra_hdr,deadline);
    }
    if srv_eq(method,"tools/call") {
        let tname=j_string(params,"name");
        let targs=j_get(params,"arguments");
        return srv_mcp_handle_tool_call(fd,db,table,meta_table,hdr_ptr,hdr_end,owner_id,scopes,session,id_json,tname,targs,extra_hdr,deadline);
    }
    return srv_mcp_send_rpc_err(fd,id_json,-32601,m_cat("Method not found: ",method),extra_hdr,deadline);
}
