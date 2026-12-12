import "process.flex";
import "http/client.flex";

global web_pid=0;
global web_port=0;
global web_base=0;

fn web_free_port() {
    let fd=syscall(41,2,1,0,0,0,0);
    ft_require(fd>=0,"open TCP socket");
    let sa=ft_p_zero(m_take(16),16);
    store8(sa,2);store8(sa+4,127);store8(sa+7,1);
    let len=m_take(8);store64(len,16);
    ft_require_eq(syscall(49,fd,sa,16,0,0,0),0,"bind loopback port zero");
    ft_require_eq(syscall(51,fd,sa,len,0,0,0),0,"get assigned port");
    syscall(3,fd,0,0,0,0,0);
    return m_int((load8(sa+2)<<8)|load8(sa+3));
}

// Return the SDK response so callers can inspect headers and binary bodies.
// Each successful call transfers ownership to the caller.
fn web_request(method,url,headers,body,size,status) {
    let options=http_client_options();
    store64(options,15000);store64(options+8,16777216);
    let response=http_client_start(method,url,headers,body,size,options);
    http_client_options_free(options);
    ft_require(response,m_cat("HTTP request ",url));
    if http_client_wait(response)!=1 {ft_require(0,m_cat(url,m_cat(" ",http_client_error(response))));}
    if http_client_status(response)!=status {
        m_print(2,ft_p_cat3(method," ",url));m_print(2,"\n");
        if http_client_size(response)<2048 {m_print(2,http_client_data(response));m_print(2,"\n");}
        ft_require_eq(http_client_status(response),status,url);
    }
    return response;
}

fn web_text(response) {
    let text=m_slice(http_client_data(response),http_client_size(response));
    http_client_free(response);return text;
}

fn web_get(path,status) {return web_request("GET",m_cat(web_base,path),"",0,0,status);}
fn web_json(path) {return tc_json(web_text(web_get(path,200)));}

fn web_post(path,body) {
    return web_text(web_request("POST",m_cat(web_base,path),"Content-Type: application/json",body,m_len(body),200));
}

fn web_upload(path,data,size) {
    let r=web_request("PUT",m_cat(web_base,path),"Content-Type: application/octet-stream",data,size,200);
    return tc_json(web_text(r));
}

fn web_verify_bytes(path,data,size,name) {
    let r=web_get(path,200);
    if name {ft_str_eq(http_client_header(r,"X-Project-Name"),name,"project name header");}
    ft_require_eq(http_client_size(r),size,path);
    ft_bytes_eq(http_client_data(r),data,size,path);
    http_client_free(r);return 0;
}

fn web_start(db,seeds) {
    ft_require(!web_pid,"one server per test");
    web_port=web_free_port();web_base=m_cat("http://127.0.0.1:",web_port);
    let args=tc_args(ft_vec_new(),"workdir/flexscript/puppycad-server --host 127.0.0.1 --port");
    ft_vec_push(args,web_port);ft_vec_push(args,"--db");ft_vec_push(args,db);
    tc_args(args,"--web workdir/flexscript/web");
    let i=0;
    while seeds && i<ft_vec_len(seeds) {
        ft_vec_push(args,"--seed");ft_vec_push(args,ft_vec_get(seeds,i));i=i+1;
    }
    web_pid=tc_start(args,0,-1,-1);
    let deadline=ft_proc_now_ms()+10000;
    let fd=-1;
    while fd<0 && ft_proc_now_ms()<deadline {
        ft_require(tc_reap(web_pid,0)== -1,"server exited during startup");
        fd=tcp_connect("127.0.0.1",web_port,500);
        if fd<0 {tc_wait(50);}
    }
    ft_require(fd>=0,"FlexDB server listening");tcp_close(fd);
    let health=web_json("/api/health");
    tc_fields(health,"{\"ok\":true,\"storage\":\"flexdb\"}");
    return health;
}

fn web_stop() {tc_stop(web_pid);web_pid=0;return 0;}
fn web_cleanup() {web_stop();return tc_cleanup();}

fn web_agent(mode,id) {
    let args=tc_cmd(mode);
    ft_vec_push(args,"--server");ft_vec_push(args,web_base);
    ft_vec_push(args,"--project");ft_vec_push(args,id);
    return args;
}
