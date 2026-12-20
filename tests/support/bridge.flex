import "live.flex";

fn bridge_args(compat) {
    if compat {return ft_vec_push(ft_vec_new(),"mcp/puppycad_mcp.py");}
    return live_args("--mcp --socket");
}

fn bridge_tools(client,compat) {
    let init=rpc_init(client);
    ft_str_eq(j_value(tc_get(init,"serverInfo/name")),"puppycad-mcp","MCP initialization");
    let tools=j_get(rpc_request(client,"tools/list",0),"tools");
    let names=tc_json("[\"cad_status\",\"cad_inspect\",\"cad_query\",\"cad_analyze\",\"cad_check_requirements\",\"cad_measure\",\"cad_apply\",\"cad_set_doc\",\"cad_screenshot\",\"cad_export\"]");
    if !compat {
        j_add(names,0,j_text("cad_record"));j_add(names,0,j_text("cad_catalog_list"));j_add(names,0,j_text("cad_catalog_open"));
    }
    ft_eq(cg_j_count(tools),cg_j_count(names),"expected tool count");
    let name=pc_first(names);
    while name {ft_ok(tc_find(tools,"name",j_value(name)),j_value(name));name=load64(name+24);}
    return 0;
}

fn bridge_readonly(spec) {
    let before=live_call("cad_inspect",0);
    let compat=0;
    while compat<2 {
        let client=rpc_open(bridge_args(compat));
        bridge_tools(client,compat);
        let all=rpc_call(client,"cad_query",tc_json("{\"include_bom_usage\":true}"));
        ft_eq(j_integer(j_get(all,"bomUsage"),"assembliesChecked"),1,"one assembly");
        tc_expect(tc_get(all,"bomUsage/unusedInProject"),j_array(),"all BOM parts used");
        let request=tc_json("{\"include_bom_usage\":true}");cg_j_text(request,"assembly",j_string(spec,"assembly"));
        let usage=j_get(rpc_call(client,"cad_query",request),"bomUsage");
        tc_expect(j_get(usage,"unused"),j_array(),"nothing unused in selected assembly");
        ft_gt(j_integer(usage,"lines"),0,"nonempty BOM");
        let args=j_object();j_add(args,"requirements",tc_copy(spec));
        let report=rpc_call(client,"cad_check_requirements",args);
        ft_ok(j_value(j_get(report,"ok")) && !j_value(j_get(report,"passed")),"valid spec with missing part");
        ft_eq(j_integer(report,"passedCount"),1,"installed rule");ft_eq(j_integer(report,"failedCount"),1,"missing rule");
        ft_str_eq(j_value(tc_get(report,"results/1/code")),"missing_instance","actionable failure");
        let cli=tc_input(live_cmd("check-requirements -"),j_encode(spec),1);
        tc_expect(report,cli,"live CLI and MCP agree");
        rpc_close(client);compat=compat+1;
    }
    tc_expect(live_call("cad_inspect",0),before,"read-only MCP inspection");
    return 0;
}

fn bridge_pinned(spec,mate,minimum,rule) {
    let compat=0;
    while compat<2 {
        let file=tc_path("criteria.json");
        let args=bridge_args(compat);ft_vec_push(args,"--requirements");ft_vec_push(args,file);
        syscall(87,file,0,0,0,0,0);
        let i=0;
        while i<2 {
            if i {tc_write(file,"{}");}
            let rejected=ft_proc_run(args,0,10000);
            ft_gt(ft_proc_status(rejected),0,"reject missing or invalid pinned spec");
            ft_gt(ft_proc_stderr_len(rejected),0,"diagnostic");
            ft_ok(!ft_p_has(ft_proc_stderr(rejected),"Traceback"),"clean error");i=i+1;
        }
        tc_write(file,j_encode(spec));
        let client=rpc_open(args);
        let info=rpc_init(client);
        ft_str_has(j_string(info,"instructions"),"cad_check_requirements","pinned instructions");
        tc_write(file,"{}");
        let tools=j_get(rpc_request(client,"tools/list",0),"tools");
        let check=tc_find(tools,"name","cad_check_requirements");
        ft_require(check,"pinned check tool");
        ft_ok(!cg_j_count(tc_get(check,"inputSchema/required")),"no replacement spec needed");
        let report=rpc_call(client,"cad_check_requirements",0);
        tc_expect(j_get(report,"spec"),spec,"spec held independently of source file");
        let name=pc_first(tc_json("[\"cad_check_requirements\",\"cad_apply\",\"cad_set_doc\"]"));
        while name {
            let attempt=rpc_tool(client,j_value(name),tc_json("{\"requirements\":{}}"));
            ft_ok(j_value(j_get(attempt,"isError")),"override rejected");
            ft_str_has(rpc_text(attempt),"pinned","locked target");
            name=load64(name+24);
        }
        i=0;
        while i<2 {
            let edit=tc_json("{\"ops\":[{\"op\":\"set_mate_limits\",\"max\":45}]}");
            tc_set(edit,"ops/0/mate",j_text(mate));tc_set(edit,"ops/0/min",j_number(minimum));
            if i {tc_set(edit,"ops/0/max",j_number(90));}
            let result=j_get(rpc_call(client,"cad_apply",edit),"requirements");
            ft_require(result,"fresh report attached to edit");
            ft_eq(j_value(j_get(result,"passed")),i,"repair restores travel");
            if !i {ft_str_eq(j_string(tc_row(result,"results",rule),"code"),"travel_limit","failed limit");}
            i=i+1;
        }
        report=rpc_call(client,"cad_check_requirements",0);
        ft_ok(j_value(j_get(report,"passed")),"pinned recheck passed");
        tc_expect(j_get(report,"spec"),spec,"edit kept original criteria");
        rpc_close(client);compat=compat+1;
    }
    return 0;
}
