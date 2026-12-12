import "../support/hardware.flex";

fn after_all() {return hw_cleanup();}

fn test_puppybot_subsystems_and_silkscreen_in_2d_and_3d() {
    if !hw_setup("1280x800x24") {return 0;}
    live_open(hw_robot());let q=live_query("{}");
    ft_ok(!j_value(j_get(q,"readOnly")),"editable PuppyBot project");
    ft_ge(cg_j_count(j_get(q,"objects")),170,"assembly instances");
    let doc=live_doc();let items=j_get(doc,"items");
    ft_eq(cg_j_count(items),2,"assembly and parts folder");
    tc_fields(tc_at(items,0),"{\"type\":\"assembly\"}");
    let parts=tc_fields(tc_at(items,1),"{\"kind\":\"folder\",\"name\":\"Parts\"}");
    ft_eq(cg_j_count(j_get(parts,"items")),9,"nine subsystem folders");
    tc_fields(j_get(doc,"electrical"),"{\"name\":\"PuppyBot Electronics\"}");
    live_shot("puppybot-organized-tree.png","{}",10000);

    let issues=tc_get(live_board(),"drc/issues");ft_require(j_kind(issues)==3,"PCB issues");
    let overlaps=tc_select(issues,"code","silk_overlap");
    ft_le(cg_j_count(overlaps),5,"silkscreen overlap limit");
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"2d\",\"fit\":true}");
    tc_wait(300);live_shot("pcb-silk-puppybot-2d.png","{}",10000);
    live_apply("{\"ops\":[{\"op\":\"open_pcb\",\"open\":true,\"view\":\"3d\",\"preset\":\"iso\"},{\"op\":\"set_camera\",\"yaw\":10,\"pitch\":62,\"zoom\":55,\"pan\":[-10,5,0]}]}");
    tc_wait(350);live_shot("pcb-silk-puppybot-3d.png","{}",10000);
    return 0;
}
