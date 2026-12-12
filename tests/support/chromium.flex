import "server.flex";
import "base64.flex";
import "websocket";

global chrome_pid=0;
global chrome_socket=0;
global chrome_id=0;

fn chrome_executable() {
    let path=ft_getenv("CHROME_BIN");
    if path && load8(path) {return ft_find_exe(path);}
    let choice=pc_first(tc_json("[\"chromium\",\"chromium-browser\",\"google-chrome\"]"));
    while choice {
        path=ft_find_exe(j_value(choice));
        if ft_isreg(path) {return path;}
        choice=load64(choice+24);
    }
    return 0;
}

fn chrome_event(event) {
    let name=j_string(event,"method");let params=j_get(event,"params");
    if m_eq(name,"Runtime.exceptionThrown") ||
        (m_eq(name,"Runtime.consoleAPICalled") && m_eq(j_string(params,"type"),"error")) {
        ft_ok(0,j_encode(event));
    }
    if m_eq(name,"Log.entryAdded") {
        let entry=j_get(params,"entry");
        if m_eq(j_string(entry,"level"),"error") && !ft_p_has(j_string(entry,"url"),"favicon.ico") {
            ft_ok(0,j_encode(entry));
        }
    }
    return 0;
}

// A page may emit events before any reply, including while taking a screenshot.
fn chrome_call(method,params) {
    chrome_id=chrome_id+1;
    let cmd=j_object();cg_j_int(cmd,"id",chrome_id);cg_j_text(cmd,"method",method);
    if params {j_add(cmd,"params",params);}
    let text=j_encode(cmd);
    ft_require(websocket_stream_send(chrome_socket,1,text,m_len(text),5000),method);
    let deadline=net_now()+15000;
    while net_now()<deadline {
        let kind=websocket_stream_receive(chrome_socket,deadline-net_now());
        if kind==1 {
            let msg=tc_json(m_slice(websocket_data(chrome_socket),websocket_size(chrome_socket)));
            if j_integer(msg,"id")==chrome_id {
                if j_get(msg,"error") {ft_require(0,m_cat(method,j_encode(msg)));}
                return j_get(msg,"result");
            }
            chrome_event(msg);
        }else if kind!=9 && kind!=10 {
            ft_require(0,m_cat("DevTools stream closed during ",method));
        }
    }
    ft_require(0,m_cat("DevTools timed out during ",method));
    return 0;
}

fn chrome_eval(expression) {
    let args=tc_json("{\"returnByValue\":true}");cg_j_text(args,"expression",expression);
    let result=chrome_call("Runtime.evaluate",args);
    if j_get(result,"exceptionDetails") {ft_require(0,j_encode(result));}
    return tc_get(result,"result/value");
}

fn chrome_open(exe,name,url) {
    let profile=tc_path(m_cat("chrome-",name));
    ft_require_eq(ft_mkdir_p(profile),0,"private Chromium profile");
    ft_setenv("HOME",tc_dir);
    ft_setenv("XDG_CONFIG_HOME",tc_path("config"));ft_setenv("XDG_CACHE_HOME",tc_path("cache"));
    ft_setenv("CHROMIUM_USER_FLAGS",0);
    let args=ft_vec_push(ft_vec_new(),exe);
    tc_args(args,"--headless=new --disable-dev-shm-usage --disable-crash-reporter --disable-background-networking --no-first-run");
    tc_args(args,"--remote-debugging-port=0 --enable-webgl --enable-unsafe-webgpu --enable-features=Vulkan");
    tc_args(args,"--use-vulkan=swiftshader --use-gl=angle --use-angle=swiftshader --enable-unsafe-swiftshader --ignore-gpu-blocklist");
    ft_vec_push(args,m_cat("--user-data-dir=",profile));
    tc_args(args,"--window-size=1280,800 about:blank");
    chrome_pid=tc_start(args,0,-1,-1);
    let info=ft_path_join(profile,"DevToolsActivePort");
    let deadline=ft_proc_now_ms()+15000;
    while (!ft_isreg(info) || tc_file_size(info)<8) && ft_proc_now_ms()<deadline {
        ft_require(tc_reap(chrome_pid,0)== -1,"Chromium exited before DevTools startup");
        tc_wait(50);
    }
    let port=tc_before(tc_read(info),"\n");
    let base=m_cat("http://127.0.0.1:",port);
    let page=0;
    while !page && ft_proc_now_ms()<deadline {
        let targets=web_text(web_request("GET",m_cat(base,"/json/list"),"",0,0,200));
        page=tc_find(tc_json(targets),"type","page");
        if !page {tc_wait(50);}
    }
    ft_require(page,"Chromium page target");
    let target=j_string(page,"webSocketDebuggerUrl");
    let path=tc_after(target,m_cat("ws://127.0.0.1:",port));
    chrome_socket=websocket_connect("127.0.0.1",port,path,"",5000,16777216,0);
    ft_require(chrome_socket,"DevTools WebSocket handshake");
    chrome_call("Page.enable",0);chrome_call("Runtime.enable",0);chrome_call("Log.enable",0);
    chrome_call("Emulation.setDeviceMetricsOverride",tc_json("{\"width\":1280,\"height\":800,\"deviceScaleFactor\":1,\"mobile\":false}"));
    let nav=j_object();cg_j_text(nav,"url",url);
    let result=chrome_call("Page.navigate",nav);
    if j_get(result,"errorText") {ft_require(0,j_string(result,"errorText"));}
    return 0;
}

fn chrome_close() {
    if chrome_socket {websocket_free(chrome_socket);chrome_socket=0;}
    tc_stop(chrome_pid);chrome_pid=0;return 0;
}
