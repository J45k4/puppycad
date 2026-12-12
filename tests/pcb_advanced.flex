import "support/pcb-advanced.flex";

fn before_all() {return live_setup("990x720x24");}
fn after_all() {return live_cleanup();}

fn test_four_layer_footprints_clearances_zoom_and_routing() {
    return pcb_four_layer(ft_path_abs(tc_fixture("pcb/jack.kicad_mod")),ft_path_abs(tc_fixture("pcb/module.kicad_mod")));
}
