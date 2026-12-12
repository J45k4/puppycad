import "../support/history.flex";
import "../support/hardware.flex";

fn after_all() {return hw_cleanup();}

fn test_puppybot_edit_history_checkpoints_across_restart() {
    if !hw_setup("1280x800x24") {return 0;}
    let path=hw_robot();live_open(path);
    return history_branches(path,"");
}
