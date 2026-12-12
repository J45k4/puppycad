// Persistent JSON-RPC on the actual MCP stdin/stdout pipes.
import "process.flex";

fn rpc_open(args) {
    let pipes=m_take(16);
    ft_require_eq(syscall(293,pipes,0x80000,0,0,0,0),0,"MCP request pipe");
    ft_require_eq(syscall(293,pipes+8,0x80000,0,0,0,0),0,"MCP response pipe");
    let input=load64(pipes)&0xffffffff;let output=load64(pipes+8)>>32;
    let pid=tc_start(args,0,input,output);
    syscall(3,input,0,0,0,0,0);syscall(3,output,0,0,0,0,0);
    // pid, request fd, response fd, next id, pending bytes, length, offset
    let client=ft_p_zero(m_take(56),56);
    store64(client,pid);store64(client+8,load64(pipes)>>32);
    store64(client+16,load64(pipes+8)&0xffffffff);store64(client+24,1);
    store64(client+32,m_take(16384));
    return client;
}

fn rpc_close(client) {
    if !client || !load64(client) {return 0;}
    syscall(3,load64(client+8),0,0,0,0,0);
    let status=tc_reap(load64(client),5000);
    if status== -1 {tc_stop(load64(client));}
    syscall(3,load64(client+16),0,0,0,0,0);
    ft_eq(status,0,"MCP process closed cleanly");
    store64(client,0);
    return 0;
}

fn rpc_read(client) {
    let fd=load64(client+16);let chunk=load64(client+32);
    let buf=ft_buf_new();let ready=m_take(8);
    while 1 {
        let n=load64(client+40);let i=load64(client+48);
        if i>=n {
            store64(ready,fd|(1<<32));
            let ok=syscall(7,ready,1,120000,0,0,0);
            ft_require(ok>0,"MCP response timeout");
            n=syscall(0,fd,chunk,16384,0,0,0);
            ft_require(n>0,"unexpected end of MCP response");
            store64(client+40,n);i=0;
        }
        let start=i;
        while i<n && load8(chunk+i)!=10 {i=i+1;}
        ft_buf_append(buf,chunk+start,i-start);
        store64(client+48,i+1);
        ft_require(ft_buf_len(buf)<=67108864,"bounded MCP response");
        if i<n {return ft_buf_data(buf);}
    }
    return 0;
}

fn rpc_request(client,method,params) {
    let id=load64(client+24);store64(client+24,id+1);
    let request=j_object();cg_j_text(request,"jsonrpc","2.0");cg_j_int(request,"id",id);
    cg_j_text(request,"method",method);
    if !params {params=j_object();}
    j_add(request,"params",params);
    let wire=m_cat(j_encode(request),"\n");let len=m_len(wire);let sent=0;
    while sent<len {
        let n=syscall(1,load64(client+8),wire+sent,len-sent,0,0,0);
        ft_require(n>0,"write MCP request");sent=sent+n;
    }
    while 1 {
        let response=tc_json(rpc_read(client));
        if j_integer(response,"id")==id {
            if !j_get(response,"result") {ft_require(0,j_encode(response));}
            return j_get(response,"result");
        }
    }
    return 0;
}

fn rpc_init(client) {
    return rpc_request(client,"initialize",tc_json("{\"protocolVersion\":\"2024-11-05\"}"));
}

fn rpc_tool(client,name,args) {
    let params=j_object();cg_j_text(params,"name",name);
    if !args {args=j_object();}
    j_add(params,"arguments",args);
    return rpc_request(client,"tools/call",params);
}

fn rpc_text(result) {return j_string(tc_row(result,"content",0),"text");}

fn rpc_call(client,name,args) {
    let result=rpc_tool(client,name,args);
    if j_value(j_get(result,"isError")) {
        ft_require(0,ft_p_cat3(name," failed: ",rpc_text(result)));
    }
    return tc_json(rpc_text(result));
}
