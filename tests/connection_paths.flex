// Exercise the public requirement checker with three installed solids.
import "support/slider.flex";
import "../src/assembly-members.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn test_a_partial_list_of_path_members_must_never_pass() {
    let data=tc_data(path_candidate());
    let names=tc_json("[\"Forearm\",\"arm-1\",\"Base\"]");
    let bodies=cg_array();
    cg_begin();
    let inst=pc_first(j_get(data,"instances"));
    while inst {
        cg_push(bodies,cg_v(j_string(inst,"id"),0,0));
        inst=load64(inst+24);
    }
    // Model a path evaluated after a lengthy mechanical check. The next
    // periodic time check is on the third push, after one valid edge.
    let partial=cg_array();
    cg_work=253;cg_deadline=0;
    let ok=puppy_req_members(data,bodies,names,partial);
    let error=cg_error;cg_begin();
    ft_eq(cg_count(partial),2,"the third member exceeded the budget");
    ft_str_has(error,"time budget","retain the reason the sequence is incomplete");
    ft_eq(ok,0,"a passing prefix is not a complete path");
    let full=cg_array();
    ft_eq(puppy_req_members(data,bodies,names,full),1,"a fresh check resolves all the members");
    ft_eq(cg_count(full),3,"the final body is present");
    return 0;
}

fn path_candidate() {
    let doc=grounded_arm();
    let mech=tc_json("{\"interfaces\":[],\"connections\":[]}");
    let faces=j_get(mech,"interfaces");
    j_add(faces,0,tc_json("{\"name\":\"top\",\"partId\":\"part-base\",\"axis\":{\"z\":1},\"origin\":{\"z\":10}}"));
    j_add(faces,0,tc_json("{\"name\":\"bottom\",\"partId\":\"part-arm\",\"axis\":{\"z\":-1},\"origin\":{\"z\":0}}"));
    j_add(faces,0,tc_json("{\"name\":\"end\",\"partId\":\"part-arm\",\"axis\":{\"z\":1},\"origin\":{\"y\":15,\"z\":5}}"));
    let edges=j_get(mech,"connections");
    j_add(edges,0,tc_json("{\"id\":\"mount\",\"kind\":\"weld_seam\",\"a\":{\"instanceId\":\"base-1\",\"interface\":\"top\"},\"b\":{\"instanceId\":\"arm-1\",\"interface\":\"bottom\"}}"));
    j_add(edges,0,tc_json("{\"id\":\"elbow\",\"kind\":\"bearing_bore\",\"a\":{\"instanceId\":\"arm-1\",\"interface\":\"end\"},\"b\":{\"instanceId\":\"arm-2\",\"interface\":\"bottom\"}}"));
    cg_j_set(doc,"mechanical",mech);
    return doc;
}

fn path_request(paths) {
    return ft_p_cat3("{\"version\":1,\"assembly\":\"Arm assembly\",\"rules\":[{\"id\":\"structure\",\"type\":\"mechanical\",\"connectionPaths\":",paths,"}]}");
}

fn check_path(doc,paths,status) {
    let input=tc_write(tc_path("path.json"),j_encode(doc));
    let res=tc_input(tc_project(input,"check-requirements -"),path_request(paths),status);
    return tc_row(res,"results",0);
}

fn test_paths_require_direct_checked_edges() {
    let doc=path_candidate();
    let paths="[{\"id\":\"chain\",\"instances\":[\"Forearm\",\"arm-1\",\"Base\"],\"kinds\":[\"bearing_bore\",\"weld_seam\"]},{\"id\":\"second\",\"instances\":[\"Base\",\"Upper arm\"]}]";
    let res=check_path(doc,paths,0);
    let first=tc_row(res,"connectionPaths",0);
    ft_str_eq(j_encode(j_get(first,"connections")),"[\"elbow\",\"mount\"]","reverse traversal consumes both direct edges");
    tc_fields(first,"{\"id\":\"chain\",\"passed\":true}");
    tc_fields(tc_row(res,"connectionPaths",1),"{\"id\":\"second\",\"passed\":true}");
    let wrong=check_path(doc,"[{\"id\":\"wrong\",\"instances\":[\"Base\",\"Upper arm\"],\"kinds\":[\"bolted\"]}]",1);
    tc_fields(wrong,"{\"code\":\"connection_path\",\"passed\":false}");
    tc_fields(tc_row(wrong,"connectionPaths",0),"{\"aId\":\"base-1\",\"bId\":\"arm-1\",\"kind\":\"bolted\",\"passed\":false}");
    let short=check_path(doc,"[{\"id\":\"skip\",\"instances\":[\"Base\",\"Forearm\"]}]",1);
    tc_fields(tc_row(short,"connectionPaths",0),"{\"code\":\"missing_connection\",\"passed\":false}");
    // A fasten mate is still present when the mounting declaration is removed.
    let edges=j_get(j_get(doc,"mechanical"),"connections");
    tc_remove(edges,pc_first(edges));
    let missing=check_path(doc,paths,1);
    tc_fields(tc_row(missing,"connectionPaths",0),"{\"code\":\"missing_connection\",\"aId\":\"arm-1\",\"bId\":\"base-1\"}");
    ft_str_eq(j_encode(tc_get(missing,"connectionPaths/0/connections")),"[\"elbow\"]","retain passing prefix");
    return 0;
}

fn test_paths_report_invalid_members_and_bad_connections() {
    let doc=path_candidate();
    let res=check_path(doc,"[{\"id\":\"alias\",\"instances\":[\"arm-1\",\"Upper arm\"]},{\"id\":\"missing\",\"instances\":[\"Base\",\"Absent\"]},{\"id\":\"ok\",\"instances\":[\"Base\",\"arm-1\"]}]",1);
    ft_str_has(j_string(tc_row(res,"connectionPaths",0),"message"),"Repeated","name alias cannot supply a second member");
    ft_str_has(j_string(tc_row(res,"connectionPaths",1),"message"),"Absent","show missing name");
    tc_fields(tc_row(res,"connectionPaths",2),"{\"passed\":true}");
    tc_update(tc_row(j_get(doc,"mechanical"),"interfaces",0),"{\"origin\":{\"z\":40}}");
    let broken=check_path(doc,"[{\"id\":\"bad\",\"instances\":[\"Base\",\"arm-1\"]}]",1);
    tc_fields(broken,"{\"code\":\"mechanical_issues\",\"passed\":false}");
    tc_fields(tc_row(broken,"connectionPaths",0),"{\"code\":\"missing_connection\",\"passed\":false}");
    ft_ok(pc_first(j_get(broken,"issues")),"retain underlying geometry diagnosis");
    return 0;
}

fn reject_path(paths) {
    let res=tc_input(tc_cmd("--validate-requirements -"),path_request(paths),2);
    ft_str_eq(j_string(res,"status"),"invalid",paths);
    return 0;
}

fn test_path_schema() {
    reject_path("[]");
    reject_path("{}");
    reject_path("[{\"id\":\"a\",\"instances\":[\"a\"]}]");
    reject_path("[{\"id\":\"a\",\"instances\":[\"a\",\"a\"]}]");
    reject_path("[{\"id\":\"a\",\"instances\":[\"a\",\"b\"],\"kinds\":[\"cable\"]}]");
    reject_path("[{\"id\":\"a\",\"instances\":[\"a\",\"b\"],\"kinds\":[\"bolted\",\"bolted\"]}]");
    reject_path("[{\"id\":\"a\",\"instances\":[\"a\",\"b\"],\"kind\":\"press_fit\"}]");
    reject_path("[{\"id\":\"a\",\"instances\":[\"a\",\"b\"]},{\"id\":\"a\",\"instances\":[\"b\",\"c\"]}]");
    return 0;
}
