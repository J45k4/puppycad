import "support/geometry.flex";
import "support/cylinder-grid.flex";
import "cad/project.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn test_large_pose_lookup_handles_collisions_and_invalid_references() {
    cg_begin();
    let data=tc_json("{\"instances\":[],\"mates\":[],\"connectors\":[]}");
    let i=0;
    while i<40 {
        let id=m_cat("panel-",m_int(i));
        // These two IDs hash to the final slot of the 81-slot table.
        if i==0 {id="A54Aa";}
        if i==39 {id="A54BB";}
        let part=j_object();cg_j_text(part,"id",id);
        j_add(j_get(data,"instances"),0,part);
        let anchor=tc_json("{\"instanceId\":null,\"position\":{\"y\":0,\"z\":0}}");
        cg_j_text(anchor,"id",id);cg_j_int(j_get(anchor,"position"),"x",i+1);
        let pin=tc_json("{\"id\":\"pin\"}");cg_j_text(pin,"instanceId",id);
        j_add(j_get(data,"connectors"),0,anchor);j_add(j_get(data,"connectors"),0,pin);
        let mate=tc_json("{\"type\":\"fasten\",\"a\":{\"instanceId\":null},\"b\":{\"connectorId\":\"pin\"}}");
        cg_j_text(mate,"id",id);cg_j_text(j_get(mate,"a"),"connectorId",id);
        cg_j_text(j_get(mate,"b"),"instanceId",id);j_add(j_get(data,"mates"),0,mate);
        i=i+1;
    }
    let rows=pc_assembly_poses(data);
    ft_require(rows,"indexed ground fastens");
    ft_eq(cg_count(rows),40,"one solved pose per occurrence");
    i=0;
    while i<40 {
        ft_eq(load64(load64(cg_at(rows,i)+24)+72),(i+1)*1000000,"distinct anchors in document order");
        i=i+1;
    }
    let part=tc_row(data,"instances",39);let mate=tc_row(data,"mates",39);
    cg_j_text(part,"id","A54Aa");
    ft_ok(!pc_assembly_poses(data),"reject repeated occurrence");
    ft_str_eq(cg_error,"Duplicate or empty assembly instance ID","duplicate instance");
    cg_begin();cg_j_text(part,"id","A54BB");cg_j_text(mate,"id","A54Aa");
    ft_ok(!pc_assembly_poses(data),"reject repeated mate");
    ft_str_eq(cg_error,"Duplicate or empty assembly mate ID","duplicate mate");
    cg_begin();cg_j_text(mate,"id","A54BB");cg_j_text(j_get(mate,"b"),"instanceId","missing");
    ft_ok(!pc_assembly_poses(data),"reject unknown endpoint after an edit");
    ft_str_eq(cg_error,"Unknown mate instance","missing occurrence");
    cg_begin();
    return 0;
}

fn test_body_edge_index_after_xl_mesh() {
    cg_begin();
    cg_vertex_index(131072);
    ft_eq(cg_vertex(cg_v(10000000,0,0)),0,"first vertex");
    ft_eq(cg_vertex(cg_v(10000100,0,0)),0,"100 nm weld range");
    ft_eq(cg_vertex(cg_v(10000101,0,0)),1,"outside weld range");
    pc_body_edges(cg_array());
    ft_eq(cg_mesh_bin_mask,4095,"straight-edge table and hash agree");
    cg_vertex_index(131072);
    pc_body_curved_edges(cg_array());
    ft_eq(cg_mesh_bin_mask,4095,"curved-edge table and hash agree");
    return 0;
}

fn test_xl_export_crosses_response_limit_with_local_vertex_numbers() {
    // 1,600 closed cylinders have 204,800 vertices and 403,200 triangles.
    let doc=tc_cylinder_grid(40,40,64);
    let data=j_get(tc_row(doc,"items",1),"data");
    cg_j_text(data,"meshBudget","xl");
    tc_update(tc_row(doc,"items",0),"{\"color\":\"#3b434a\",\"material\":\"steel\"}");
    cg_j_text(tc_row(data,"instances",0),"material","rubber");
    cg_j_text(tc_row(data,"instances",1599),"color","#3a9b96");
    let input=tc_write(tc_path("xl.json"),j_encode(doc));
    let file=geo_export(input,tc_path("xl.3mf"));
    ft_gt(tc_file_size(file),8388608,"XL model exceeds a normal UI response");
    tc_run(ft_vec_push(tc_args(ft_vec_new(),"unzip -tq"),file),0);
    let response=tc_output(tc_project(input,"query --bom --bom-usage --mrc"),0);
    ft_eq(cg_j_count(j_get(response,"objects")),1600,"geometry for every occurrence");
    tc_fields(tc_row(response,"objects",0),"{\"id\":\"cylinder-0\",\"color\":\"#3b434a\",\"material\":\"rubber\"}");
    tc_fields(tc_row(response,"objects",1),"{\"id\":\"cylinder-1\",\"color\":\"#3b434a\",\"material\":\"steel\"}");
    tc_fields(tc_row(response,"objects",1599),"{\"id\":\"cylinder-1599\",\"color\":\"#3a9b96\",\"material\":\"steel\"}");
    tc_fields(tc_get(response,"bom/summary"),"{\"lineCount\":1,\"totalQuantity\":1600}");
    tc_fields(j_get(response,"bomUsage"),"{\"lines\":1,\"quantity\":1600,\"allocated\":1600,\"issues\":[]}");
    let report=j_get(response,"mrc");
    tc_issue(report,"missing_geometry",0);
    ft_eq(j_integer(report,"checkedPairs"),1600*1599/2,"index all XL bodies before measuring pairs");
    return 0;
}

fn test_incomplete_mesh_stops_before_connection_probes() {
    // The part grid exceeds the default mesh budget. Do not pretend to
    // evaluate any connections, contacts or sweeps with missing solids.
    let input=tc_write(tc_path("incomplete.json"),j_encode(tc_cylinder_grid(10,10,32)));
    let result=tc_output(tc_project(input,"query --mrc --sweep"),0);
    let report=j_get(result,"mrc");
    tc_fields(report,"{\"status\":\"failed\",\"checkedConnections\":0,\"checkedPairs\":0,\"errorCount\":1,\"sweepComplete\":false}");
    tc_issue(report,"missing_geometry",1);
    return 0;
}

fn test_large_assembly_budget_preserves_occurrences() {
    let doc=tc_cylinder_grid(10,10,32);
    let data=j_get(tc_row(doc,"items",1),"data");
    let input=tc_write(tc_path("cad.json"),j_encode(doc));
    let output=tc_path("large.3mf");
    let rejected=tc_run(ft_vec_push(ft_vec_push(tc_cmd("--export"),input),output),1);
    ft_str_has(ft_proc_stderr(rejected),"10000 triangles","default budget enforced");
    cg_j_text(data,"meshBudget","large");tc_write(input,j_encode(doc));
    let pkg=geo_package(geo_export(input,output));
    ft_eq(cg_j_count(j_get(pkg,"bodies")),100,"all occurrences");
    let triangles=0;let i=0;
    while i<100 {
        let body=tc_row(pkg,"bodies",i);
        ft_str_eq(j_string(body,"name"),m_cat("Cylinder ",m_int(i)),"occurrence name");
        let x=12000000*(i%10);let y=12000000*(i/10);
        ft_eq(geo_bound(body,0),x-3000000,"xmin");ft_eq(geo_bound(body,1),x+3000000,"xmax");
        ft_eq(geo_bound(body,2),y-3000000,"ymin");ft_eq(geo_bound(body,3),y+3000000,"ymax");
        triangles=triangles+j_integer(body,"triangles");i=i+1;
    }
    ft_gt(triangles,10000,"large budget used");ft_le(triangles,30000,"still bounded");
    return 0;
}

fn test_xl_json_encode_above_8mib() {
    let chunk="0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef";
    let pad=chunk;
    let d=0;while d<4 {pad=m_cat(pad,pad);d=d+1;} // 1024 bytes
    let arr=j_array();let tail=0;let count=9000;let i=0;
    while i<count {
        let item=j_text(pad);
        if !tail {store64(arr+16,item);}else {store64(tail+24,item);}
        tail=item;i=i+1;
    }
    let encoded=j_encode(arr);
    let elen=m_len(encoded);
    ft_gt(elen,8388608,"encoded JSON crosses 8 MiB response limit");
    let parsed=j_parse(encoded);
    ft_require(parsed,"large JSON re-parses cleanly");
    ft_eq(cg_j_count(parsed),count,"all elements preserved");
    let first=load64(parsed+16);
    ft_str_eq(j_value(first),pad,"first element matches");
    return 0;
}
