import "support/server.flex";
import "support/rpc.flex";

fn before_all() {return tc_setup();}
fn after_all() {return web_cleanup();}

fn remote_check(id,expected) {
    let args=web_agent("--live",id);
    ft_vec_push(args,"check-requirements");ft_vec_push(args,tc_spec);
    return tc_output(args,expected);
}

fn test_remote_read_only_reports_and_pinned_prototype_repair() {
    web_start(tc_path("requirements.flexdb"),0);
    let arm=tc_read(tc_arm);let size=tc_file_size(tc_arm);
    web_upload("/api/projects/arm?name=Arm.pcad",arm,size);
    let result=remote_check("arm",0);tc_fields(result,"{\"passed\":true,\"passedCount\":2}");
    let query=tc_args(web_agent("--live","arm"),"query --bom-usage --assembly");
    ft_vec_push(query,"Arm assembly");
    tc_fields(j_get(tc_output(query,0),"bomUsage"),"{\"unused\":[]}");
    web_verify_bytes("/api/projects/arm",arm,size,0);
    let args=web_agent("--mcp","arm");
    ft_vec_push(args,"--requirements");ft_vec_push(args,tc_spec);
    let agent=rpc_open(args);rpc_init(agent);
    let report=rpc_call(agent,"cad_check_requirements",0);let spec=tc_load(tc_spec);
    tc_expect(tc_drop(report,"spec"),spec,"pinned source");
    tc_expect(report,result,"MCP and CLI agree on saved arm");

    rpc_call(agent,"cad_catalog_open",tc_json("{\"project\":\"prototype\",\"create\":true}"));
    let empty=rpc_call(agent,"cad_check_requirements",0);
    tc_expect(j_get(empty,"spec"),spec,"requirements before the first part");
    tc_fields(empty,"{\"failedCount\":2}");
    let rows=j_get(empty,"results");ft_eq(cg_j_count(rows),2,"two unavailable rules");
    let row=pc_first(rows);
    while row {tc_fields(row,"{\"code\":\"unavailable\"}");row=load64(row+24);}
    let doc=tc_json(arm);tc_set(doc,"selectedPath",tc_json("[2]"));
    tc_set(tc_last(j_get(doc,"items")),"data/mates/1/limits",tc_json("[-10,90]"));
    let edit=j_object();j_add(edit,"document",doc);
    let failed=rpc_call(agent,"cad_set_doc",edit);
    tc_fields(tc_get(failed,"requirements/results/1"),"{\"code\":\"travel_limit\"}");
    tc_fields(remote_check("prototype",1),"{\"failedCount\":1}");
    let repair=tc_json("{\"ops\":[{\"op\":\"set_mate_limits\",\"mate\":\"Elbow\",\"min\":-90,\"max\":90}]}");
    let fixed=j_get(rpc_call(agent,"cad_apply",repair),"requirements");
    tc_fields(fixed,"{\"passed\":true}");
    tc_expect(remote_check("prototype",0),fixed,"CLI observes saved repair");
    let sweep=tc_output(tc_args(web_agent("--live","prototype"),"query --mrc --sweep --samples 3"),0);
    tc_fields(j_get(sweep,"mrc"),"{\"sweepSamples\":3,\"errorCount\":0}");
    web_verify_bytes("/api/projects/arm",arm,size,0);
    rpc_close(agent);return 0;
}
