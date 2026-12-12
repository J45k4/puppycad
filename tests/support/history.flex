import "live.flex";

fn edit_status() {return j_get(live_call("cad_status",0),"editHistory");}

fn checkpoint(status) {
    let node=tc_find(j_get(status,"nodes"),"label","Pre-autoroute baseline");
    return tc_fields(node,"{\"pinned\":true}");
}

fn history_shot(name,tag) {
    let path=live_output(m_cat(tag,name));
    tc_fields(tc_output(ft_vec_push(live_cmd("screenshot"),path),0),"{\"ok\":true}");
    image_free(tc_image_read(path));return 0;
}

fn history_branches(path,tag) {
    live_example("history-main");let cp=checkpoint(edit_status());
    live_example("history-branch");let fork=edit_status();
    tc_fields(fork,"{\"open\":true}");
    ft_ge(j_integer(fork,"count"),4,"branch node count");
    ft_ge(j_integer(fork,"checkpointCount"),1,"pinned checkpoint");
    let row=pc_first(j_get(fork,"nodes"));
    while row && j_integer(row,"branchCol")!=1 {row=load64(row+24);}
    ft_ok(row,"forked branch column");
    history_shot("edit-history-3d-pcb.png",tag);
    let compare=tc_json("{\"op\":\"open_history\",\"open\":true}");
    j_add(compare,"compareId",tc_copy(j_get(cp,"id")));live_op(compare);
    history_shot("edit-history-compare.png",tag);
    live_save();live_close();
    ft_ok(ft_p_starts(tc_read(path),"PCAD"),"persisted binary project");

    live_open(path);
    let restored=edit_status();
    ft_ge(j_integer(restored,"checkpointCount"),1,"checkpoint survived restart");
    let saved=checkpoint(restored);tc_fields(saved,"{\"saved\":true}");
    live_action("{\"op\":\"restore_history\",\"name\":\"Pre-autoroute baseline\"}");
    tc_expect(j_get(edit_status(),"activeId"),j_get(saved,"id"),"restored checkpoint is active");
    return 0;
}
