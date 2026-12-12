import "../support/hardware.flex";
import "../support/pcb-advanced.flex";

fn after_all() {return hw_cleanup();}

fn test_cm5_footprint_library_four_layer_routing() {
    if !hw_setup("990x720x24") {return 0;}
    let dir="puppybot-designs/cm5-stack/PuppyBot.pretty/";
    let jack=hw_project(m_cat(dir,"USB_C_Receptacle_HRO_TYPE-C-31-M-12_Edge.kicad_mod"),"usbc.kicad_mod");
    let esp=hw_project(m_cat(dir,"ESP32-S3-WROOM-1_Edge.kicad_mod"),"esp32.kicad_mod");
    live_open(tc_path("four-layer.pcad"));
    return pcb_four_layer(jack,esp);
}
