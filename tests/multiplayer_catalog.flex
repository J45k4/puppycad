// Native Flexscript integration test for PuppyCAD Server Catalog, Multiplayer SSE, and AI Agent Sync.
import "test";
import "test/proc.flex";
import "http/client.flex";

global mp_tmp=0;
global mp_port_str=0;
global mp_base_url=0;
global mp_srv_pid=0;

fn mp_str_len(s) {
    let n=0;
    if s {while load8(s+n) {n=n+1;}}
    return n;
}

fn mp_cat(a,b) {
    let na=mp_str_len(a);let nb=mp_str_len(b);
    let p=alloc(na+nb+1);
    let i=0;while i<na {store8(p+i,load8(a+i));i=i+1;}
    let j=0;while j<nb {store8(p+na+j,load8(b+j));j=j+1;}
    store8(p+na+nb,0);
    return p;
}

fn mp_int_str(n) {
    let buf=alloc(32);
    let i=30;store8(buf+31,0);
    if n==0 {store8(buf+i,48);i=i-1;}
    while n>0 {store8(buf+i,48+(n%10));n=n/10;i=i-1;}
    return buf+i+1;
}

fn mp_free_port() {
    let fd=syscall(41,2,1,0,0,0,0); // AF_INET, SOCK_STREAM
    if fd<0 {return 0;}
    let sa=alloc(16);
    store8(sa,2);store8(sa+1,0); // AF_INET
    store8(sa+2,0);store8(sa+3,0); // port 0
    store8(sa+4,127);store8(sa+5,0);store8(sa+6,0);store8(sa+7,1); // 127.0.0.1
    let lenp=alloc(8);store64(lenp,16);
    let p=0;
    if syscall(49,fd,sa,16,0,0,0)==0 && syscall(51,fd,sa,lenp,0,0,0)==0 {
        p=(load8(sa+2)<<8)|load8(sa+3);
    }
    syscall(3,fd,0,0,0,0,0);
    syscall(11,sa,16,0,0,0,0);
    syscall(11,lenp,8,0,0,0,0);
    return p;
}

fn mp_http(method,path,headers,body,body_len) {
    let url=mp_cat(mp_base_url,path);
    let opts=http_client_options();
    store64(opts,15000);
    store64(opts+8,8388608);
    let r=http_client_start(method,url,headers,body,body_len,opts);
    ft_require(r!=0,"http_client_start succeeded");
    let w=http_client_wait(r);
    ft_require_eq(w,1,"http_client_wait completed");
    let st=http_client_status(r);
    let sz=http_client_size(r);
    let d=http_client_data(r);
    let copy=alloc(sz+1);
    let i=0;while i<sz {store8(copy+i,load8(d+i));i=i+1;}
    store8(copy+sz,0);
    let rev_h=http_client_header(r,"X-Project-Revision");
    let rev_copy=0;
    if rev_h {rev_copy=mp_cat(rev_h,"");}
    http_client_free(r);
    http_client_options_free(opts);

    let out=alloc(32);
    store64(out,st);
    store64(out+8,copy);
    store64(out+16,sz);
    store64(out+24,rev_copy);
    return out;
}

fn before_all() {
    mp_tmp=ft_temp_dir("puppycad-mp-flex-");
    ft_require(mp_tmp!=0,"created temp dir");
    let port=mp_free_port();
    ft_require(port>0,"allocated ephemeral port");
    mp_port_str=mp_int_str(port);
    mp_base_url=mp_cat("http://127.0.0.1:",mp_port_str);

    let db_path=ft_path_join(mp_tmp,"mp.flexdb");
    let srv_bin="./workdir/flexscript/puppycad-server";
    let argv=alloc(16*8);
    store64(argv+0*8,srv_bin);
    store64(argv+1*8,"--host");store64(argv+2*8,"127.0.0.1");
    store64(argv+3*8,"--port");store64(argv+4*8,mp_port_str);
    store64(argv+5*8,"--db");store64(argv+6*8,db_path);
    store64(argv+7*8,"--web");store64(argv+8*8,"workdir/flexscript/web");
    store64(argv+9*8,"--seed");store64(argv+10*8,"workdir/puppybot.pcad");
    store64(argv+11*8,"--seed");store64(argv+12*8,"tests/fixtures/assembly.pcad");
    store64(argv+13*8,"--seed");store64(argv+14*8,"untitled.pcad");
    store64(argv+15*8,0);
    let envp=alloc(8);store64(envp,0);

    let pid=syscall(57,0,0,0,0,0,0);
    if pid==0 {
        syscall(59,srv_bin,argv,envp,0,0,0);
        syscall(60,127,0,0,0,0,0);
    }
    ft_require(pid>0,"forked puppycad-server");
    mp_srv_pid=pid;

    // Poll /api/health until server is ready
    let ready=0;let tries=0;
    let ts=alloc(16);store64(ts,0);store64(ts+8,100000000);
    while !ready && tries<50 {
        let fd=tcp_connect("127.0.0.1",mp_port_str,500);
        if fd>=0 {tcp_close(fd);ready=1;}
        else {syscall(35,ts,0,0,0,0,0);}
        tries=tries+1;
    }
    syscall(11,ts,16,0,0,0,0);
    ft_require(ready==1,"puppycad-server listening");
    return 0;
}

fn after_all() {
    if mp_srv_pid>0 {
        syscall(62,mp_srv_pid,15,0,0,0,0);
        syscall(61,mp_srv_pid,0,0,0,0,0);
        mp_srv_pid=0;
    }
    if mp_tmp {ft_rm_rf(mp_tmp);mp_tmp=0;}
    return 0;
}

fn test_catalog_api() {
    let h=mp_http("GET","/api/health","",0,0);
    ft_eq(load64(h),200,"health HTTP 200");
    ft_str_has(load64(h+8),"\"multiplayer\":true","health reports multiplayer=true");
    ft_str_has(load64(h+8),"\"projects\":3","health reports 3 seeded projects");

    let q=mp_http("GET","/api/projects?q=puppy","",0,0);
    ft_eq(load64(q),200,"catalog search HTTP 200");
    ft_str_has(load64(q+8),"\"id\":\"puppybot\"","search finds puppybot");

    let d=mp_http("GET","/api/projects?domain=pcb","",0,0);
    ft_eq(load64(d),200,"catalog domain=pcb HTTP 200");
    ft_str_has(load64(d+8),"\"id\":\"puppybot\"","domain=pcb includes puppybot");

    let meta_body="{\"description\":\"PuppyBot CM5 Rover\",\"tags\":\"robotics, cm5, pcb\"}";
    let pm=mp_http("POST","/api/projects/puppybot/meta","Content-Type: application/json",meta_body,mp_str_len(meta_body));
    ft_eq(load64(pm),200,"meta update HTTP 200");

    let gm=mp_http("GET","/api/projects/puppybot/meta","",0,0);
    ft_eq(load64(gm),200,"get meta HTTP 200");
    ft_str_has(load64(gm+8),"PuppyBot CM5 Rover","meta description persisted");
    ft_str_has(load64(gm+8),"robotics, cm5, pcb","meta tags persisted");

    let fake_png="PNG_THUMB_TEST_1234";
    let pt=mp_http("PUT","/api/projects/puppybot/thumbnail","Content-Type: image/png",fake_png,mp_str_len(fake_png));
    ft_eq(load64(pt),200,"thumbnail PUT HTTP 200");
    let gt=mp_http("GET","/api/projects/puppybot/thumbnail","",0,0);
    ft_eq(load64(gt),200,"thumbnail GET HTTP 200");
    ft_str_eq(load64(gt+8),fake_png,"thumbnail bytes round-trip");

    let dup=mp_http("POST","/api/projects/assembly/duplicate?to=assembly-v2&name=Assembly%20V2.pcad","",0,0);
    ft_eq(load64(dup),200,"duplicate HTTP 200");
    let gdup=mp_http("GET","/api/projects/assembly-v2","",0,0);
    ft_eq(load64(gdup),200,"duplicated project GET HTTP 200");
    return 0;
}

fn test_multiplayer_sse_and_agent_sync() {
    // 1. Connect browser-style SSE listener to puppybot room
    let sse_fd=tcp_connect("127.0.0.1",mp_port_str,5000);
    ft_require(sse_fd>=0,"SSE TCP connected");
    let req="GET /api/projects/puppybot/events?clientId=browser-1&name=Browser&kind=browser HTTP/1.1\r\nHost: 127.0.0.1\r\nAccept: text/event-stream\r\n\r\n";
    let deadline=net_now()+8000;
    ft_require(tcp_write(sse_fd,req,mp_str_len(req),deadline)==1,"SSE request sent");

    let buf=ft_buf_new();
    let scratch=alloc(4096);
    let got_hello=0;
    let tries=0;
    while !got_hello && tries<20 {
        let n=tcp_read(sse_fd,scratch,4095,net_now()+1000);
        if n>0 {
            ft_buf_append(buf,scratch,n);
            let s=ft_buf_data(buf);
            // Check for event: hello
            let slen=ft_buf_len(buf);
            let i=0;while i+12<=slen {
                if load8(s+i)==101 && load8(s+i+7)==104 && load8(s+i+8)==101 {got_hello=1;}
                i=i+1;
            }
        }
        tries=tries+1;
    }
    ft_str_has(ft_buf_data(buf),"event: hello","received SSE hello");
    ft_str_has(ft_buf_data(buf),"\"revision\":1","initial revision is 1");

    // 2. Run native AI Agent CLI against the server: catalog + apply
    let cat_args=ft_vec_new();
    ft_vec_push(cat_args,"./workdir/flexscript/puppycad");
    ft_vec_push(cat_args,"--live");
    ft_vec_push(cat_args,"--server");ft_vec_push(cat_args,mp_base_url);
    ft_vec_push(cat_args,"--project");ft_vec_push(cat_args,"puppybot");
    ft_vec_push(cat_args,"--author");ft_vec_push(cat_args,"AI Agent");
    ft_vec_push(cat_args,"catalog");
    let cat_res=ft_proc_run(cat_res_args(cat_args),0,15000);
    ft_eq(ft_proc_status(cat_res),0,"agent catalog exit 0");
    ft_str_has(ft_proc_stdout(cat_res),"\"count\":4","agent sees all 4 catalog projects");

    let ap_args=ft_vec_new();
    ft_vec_push(ap_args,"./workdir/flexscript/puppycad");
    ft_vec_push(ap_args,"--live");
    ft_vec_push(ap_args,"--server");ft_vec_push(ap_args,mp_base_url);
    ft_vec_push(ap_args,"--project");ft_vec_push(ap_args,"puppybot");
    ft_vec_push(ap_args,"--author");ft_vec_push(ap_args,"AI Agent");
    ft_vec_push(ap_args,"apply");
    ft_vec_push(ap_args,"[{\"op\":\"add_pcb_text\",\"board\":\"board-1\",\"text\":\"FLEX_AGENT\",\"layer\":\"F.SilkS\",\"at\":[20,70],\"size\":1.5},{\"op\":\"create_checkpoint\",\"name\":\"Agent Live Sync\"}]");
    let ap_res=ft_proc_run(ap_args,0,20000);
    ft_eq(ft_proc_status(ap_res),0,"agent apply exit 0");
    ft_str_has(ft_proc_stdout(ap_res),"\"revision\":2","agent apply bumped revision to 2");

    // 3. Verify open SSE browser stream received doc_update + presence
    let ev_buf=ft_buf_new();
    let rtries=0;
    while rtries<12 {
        let n=tcp_read(sse_fd,scratch,4095,net_now()+400);
        if n>0 {ft_buf_append(ev_buf,scratch,n);}
        else {rtries=12;}
        rtries=rtries+1;
    }
    tcp_close(sse_fd);
    let ev_txt=ft_buf_data(ev_buf);
    ft_str_has(ev_txt,"event: doc_update","SSE received doc_update");
    ft_str_has(ev_txt,"\"revision\":2","SSE doc_update has revision 2");
    ft_str_has(ev_txt,"\"author\":\"AI Agent\"","SSE doc_update has AI Agent author");
    ft_str_has(ev_txt,"event: presence","SSE received presence");
    ft_str_has(ev_txt,"\"kind\":\"agent\"","SSE presence includes AI Agent peer");

    // 4. Verify GET /api/projects/puppybot returns X-Project-Revision: 2
    let gp=mp_http("GET","/api/projects/puppybot","",0,0);
    ft_eq(load64(gp),200,"GET updated project HTTP 200");
    ft_str_eq(load64(gp+24),"2","X-Project-Revision header is 2");
    return 0;
}

fn cat_res_args(v) {return v;}
