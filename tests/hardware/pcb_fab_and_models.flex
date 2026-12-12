import "../support/hardware.flex";

fn after_all() {return hw_cleanup();}

fn test_cm5_fabrication_and_dense_board_in_both_3d_views() {
    if !hw_setup("990x720x24") {return 0;}
    let board=hw_cm5();let dir=tc_path("cm5-fab-out");
    let manifest=tc_output(tc_pair("--export-fab",board,dir),0);
    tc_fields(manifest,"{\"status\":\"ok\",\"copperLayerCount\":4}");
    ft_ge(j_integer(manifest,"viaCount"),400,"dense board via count");
    let file=pc_first(tc_json("[\"pcb-In1_Cu.g1\",\"pcb-In2_Cu.g2\",\"pcb-PTH.drl\",\"pcb-cpl.csv\"]"));
    while file {
        ft_gt(tc_file_size(ft_path_join(dir,j_value(file))),0,j_value(file));file=load64(file+24);
    }

    // Large vertex buffers previously froze both the PCB and synchronized part views.
    live_open(board);
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"3d\",\"preset\":\"iso\"}");
    live_shot("cm5-native-pcb-3d-check.png","{}",10000);
    live_apply("{\"ops\":[{\"op\":\"open_pcb\",\"open\":false},{\"op\":\"open_item\",\"target\":\"PuppyBot CM5 carrier\"}]}");
    live_shot("cm5-native-part-3d-check.png","{}",10000);
    return 0;
}
