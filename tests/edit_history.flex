import "support/history.flex";

fn before_all() {return ui_setup("1280x800x24");}
fn after_all() {return live_cleanup();}

fn test_edit_history_checkpoints_on_generated_board() {
    let path=tc_path("history.pcad");live_open(path);live_example("power-board");
    live_action("{\"op\":\"set_board_outline\",\"width\":100,\"height\":90}");
    return history_branches(path,"sample-");
}
