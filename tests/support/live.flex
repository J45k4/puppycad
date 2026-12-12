import "window.flex";
import "rpc.flex";

global live_client=0;

fn live_args(options) {
    return ft_vec_push(tc_cmd(options),ft_getenv("PUPPYCAD_LIVE_SOCK"));
}

fn live_cmd(words) {return tc_args(live_args("--live --socket"),words);}

fn live_open(path) {
    // The test owns its working copy, registry and Unix socket.
    ui_open(path,"PuppyCAD  |  ",1);
    let until=ft_proc_now_ms()+15000;let ready=0;
    while !ready && ft_proc_now_ms()<until {
        if ft_exists(ft_getenv("PUPPYCAD_LIVE_SOCK")) {
            let probe=ft_proc_run(live_cmd("status"),0,5000);
            if !ft_proc_status(probe) {ready=j_value(j_get(tc_json(ft_proc_stdout(probe)),"ok"));}
        }
        if !ready {tc_wait(50);}
    }
    ft_require(ready,"editor live socket ready");
    live_client=rpc_open(live_args("--mcp --socket"));
    let init=rpc_init(live_client);
    ft_str_eq(j_value(tc_get(init,"serverInfo/name")),"puppycad-mcp","native MCP server");
    return live_client;
}

fn live_close() {
    rpc_close(live_client);live_client=0;
    return ui_stop();
}

fn live_setup(screen) {
    ui_setup(screen);
    return live_open(tc_path("project.pcad"));
}

fn live_cleanup() {
    live_close();
    return ui_cleanup();
}

fn live_call(method,params) {return rpc_call(live_client,method,params);}
fn live_json(method,params) {return live_call(method,tc_json(params));}
fn live_query(text) {return live_json("cad_query",text);}
fn live_apply(text) {return live_json("cad_apply",text);}
fn live_ops(ops) {let params=j_object();j_add(params,"ops",ops);return live_call("cad_apply",params);}
fn live_fixture(path) {return live_call("cad_apply",tc_load(tc_fixture(path)));}
fn live_doc() {return j_get(live_call("cad_inspect",0),"document");}

fn live_capture(path,options) {
    let args=tc_json(options);cg_j_text(args,"out",path);
    let result=live_call("cad_screenshot",args);
    ft_gt(tc_file_size(path),1000,"captured PNG");
    return result;
}

fn live_example(name) {return live_fixture(ft_p_cat3("live/",name,".json"));}

fn live_op(op) {
    let list=j_array();j_add(list,0,op);
    return live_ops(list);
}

fn live_action(op) {return live_op(tc_json(op));}
fn live_undo() {return live_action("{\"op\":\"undo\"}");}
fn live_save() {return live_action("{\"op\":\"save\"}");}
fn live_output(name) {return ft_path_abs(ft_path_join("workdir/flexscript",name));}

fn live_export(path,mode) {
    let args=j_object();cg_j_text(args,"output",path);cg_j_text(args,"mode",mode);
    return live_call("cad_export",args);
}

fn live_unpack(filename) {
    let path=tc_path(filename);live_export(path,"unpack");return tc_load(path);
}

fn live_assembly(filename) {
    return j_get(tc_one(j_get(live_unpack(filename),"items"),"type","assembly"),"data");
}

fn live_mrc() {return j_get(live_query("{\"include_mrc\":true}"),"mrc");}
fn live_board() {return live_query("{\"include_pcb\":true}");}

fn live_ok(result) {return tc_fields(result,"{\"ok\":true}");}

fn live_shot(name,options,minimum) {
    let path=live_output(name);live_capture(path,options);
    ft_gt(tc_file_size(path),minimum,name);
    return path;
}

fn live_fabricate(dir,prefix) {
    let op=j_object();cg_j_text(op,"op","export_pcb_fab");
    cg_j_text(op,"dir",dir);cg_j_text(op,"prefix",prefix);
    return live_ok(live_op(op));
}

fn live_scenario(name) {return tc_load(tc_fixture(ft_p_cat3("live/",name,".json")));}

fn live_step(scenario,name) {
    let step=j_get(scenario,name);
    ft_require(step,m_cat("missing operations for ",name));
    if j_kind(step)==3 {return live_ops(tc_copy(step));}
    return live_call("cad_apply",tc_copy(step));
}

fn live_sweep(samples) {
    let args=tc_json("{\"include_mrc\":true,\"sweep_joints\":true}");
    cg_j_int(args,"samples",samples);
    let report=j_get(live_call("cad_query",args),"mrc");
    ft_require(report,"swept MRC report");return report;
}
