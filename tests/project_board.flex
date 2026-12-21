import "support/geometry.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn board_project() {
    let doc=tc_load(tc_fixture("extruded-rectangle.pcad"));
    cg_j_set(doc,"electrical",tc_load(tc_fixture("project/netlist.json")));
    return doc;
}

fn test_wire_pins_keeps_sheets_separate() {
    let doc=board_project();
    let detail=tc_json("{\"id\":\"detail\",\"name\":\"Detail\",\"mode\":\"editable\",\"placements\":[],\"connections\":[]}");
    j_add(tc_get(doc,"electrical/sheets"),0,detail);
    let path=tc_convert("--pack",tc_write(tc_path("sheets.json"),j_encode(doc)),tc_path("sheets.pcad"));
    let ops=tc_json("[{\"op\":\"add_component\",\"reference\":\"R2\",\"pin_count\":2},{\"op\":\"add_component\",\"reference\":\"R3\",\"pin_count\":2},{\"op\":\"place_symbol\",\"sheet\":\"detail\",\"component\":\"R2\",\"x\":260,\"y\":180}]");
    let wire="{\"op\":\"wire_pins\",\"sheet\":\"detail\",\"fromComponent\":\"R2\",\"fromPin\":\"1\",\"toComponent\":\"R3\",\"toPin\":\"2\"}";
    j_add(ops,0,tc_json(wire));j_add(ops,0,tc_json(wire));
    tc_run(ft_vec_push(tc_project(path,"apply"),j_encode(ops)),0);
    let saved=tc_document(path);
    tc_expect(tc_get(saved,"electrical/sheets/0"),tc_get(doc,"electrical/sheets/0"),"main sheet unchanged");
    let sheet=tc_get(saved,"electrical/sheets/1");
    ft_eq(cg_j_count(j_get(sheet,"placements")),2,"only the wire endpoints belong on the detail sheet");
    tc_fields(tc_get(sheet,"placements/0"),"{\"x\":260,\"y\":180}");
    ft_eq(cg_j_count(j_get(sheet,"connections")),1,"rewiring adds no duplicate link");
    ft_str_eq(j_string(tc_get(sheet,"connections/0/ends/1"),"symbol_id"),j_string(tc_get(sheet,"placements/1"),"id"),"missing endpoint placed");
    return 0;
}

fn test_board_netlist_exports() {
    let doc=board_project();let src=tc_write(tc_path("netlist.json"),j_encode(doc));
    let binary=tc_convert("--pack",src,tc_path("netlist.pcad"));
    tc_expect(tc_document(binary),doc,"electrical and part data preserved");
    let rt=tc_load(tc_convert("--roundtrip",src,tc_path("netlist-rt.json")));
    tc_expect(j_get(rt,"electrical"),j_get(doc,"electrical"),"electrical round trip");
    let net=tc_read(geo_export(binary,tc_path("board.net")));
    ft_str_has(net,"(export (version \"E\")","KiCad format");
    ft_str_has(net,"(comp (ref \"U1\")","reference");ft_str_has(net,"(footprint \"SOT-223\")","footprint");
    ft_str_has(net,"(net (code \"3\") (name \"3V3\") (class \"Power\")","net class");
    ft_str_has(net,"(node (ref \"R1\") (pin \"1\") (pintype \"passive\"))","pin type");
    let pcb=tc_read(geo_export(binary,tc_path("board.kicad_pcb")));
    ft_str_has(pcb,"(kicad_pcb (version 20240108)","board version");
    ft_str_has(pcb,"(footprint \"SOT-223\"","package");ft_str_has(pcb,"(layer \"Edge.Cuts\")","outline");
    ft_str_has(pcb,"(segment ","traces");ft_str_has(pcb,"(via ","vias");ft_str_has(pcb,"(zone ","zones");
    let json=tc_load(geo_export(src,tc_path("board.net.json")));
    ft_str_eq(j_string(json,"format"),"puppycad.netlist","native netlist");
    let erc=j_get(json,"erc");ft_str_eq(j_string(erc,"status"),"passed","ERC");
    tc_fields(erc,"{\"errorCount\":0,\"warningCount\":0}");
    let studio=tc_fixture("sensor-unit.pcad");
    ft_str_has(tc_read(geo_export(studio,tc_path("sensor.net"))),"(name \"VCC\")","Studio net");
    let board=tc_read(geo_export(studio,tc_path("sensor.kicad_pcb")));
    ft_str_has(board,"(kicad_pcb","Studio board");ft_str_has(board,"(footprint \"HEADER_1X02_P2_54\"","Studio header");
    ft_str_has(board,"(segment ","Studio tracks");
    return 0;
}

fn socket_footprint(board) {
    return tc_before(tc_after(board,"(footprint \"DF40HC(3.0)-100DS-0.4V\""),"\n  )");
}

fn test_board_fine_pitch_socket_and_stackup() {
    let doc=board_project();let board=tc_get(doc,"electrical/boards/0");
    let chip=tc_json("{\"id\":\"socket\",\"reference\":\"M1\",\"value\":\"CM5\",\"footprint\":\"DF40HC(3.0)-100DS-0.4V\",\"pins\":[]}");
    let placement=tc_json("{\"component_id\":\"socket\",\"footprint\":\"DF40HC(3.0)-100DS-0.4V\",\"at\":[30,8],\"rotation\":0,\"side\":\"front\",\"pad_pins\":[]}");
    let i=1;
    while i<=100 {
        let pin=j_object();let number=m_int(i);
        cg_j_text(pin,"id",m_cat("p",number));cg_j_text(pin,"number",number);
        cg_j_text(pin,"name",m_cat("P",number));cg_j_text(pin,"role","passive");
        j_add(j_get(chip,"pins"),0,pin);j_add(j_get(placement,"pad_pins"),0,j_text(j_string(pin,"id")));
        i=i+1;
    }
    j_add(tc_get(doc,"electrical/components"),0,chip);j_add(j_get(board,"placements"),0,placement);
    let src=tc_write(tc_path("socket.json"),j_encode(doc));
    let pcb=geo_export(src,tc_path("socket.kicad_pcb"));let text=tc_read(pcb);
    ft_ok(!ft_p_has(text,"\"In1.Cu\" signal"),"two layers by default");
    let footprint=socket_footprint(text);
    ft_eq(tc_count(footprint,"(pad \""),100,"all contacts");
    i=0;
    while i<100 {
        let x=cg_decimal(-9800000+(i/2)*400000);let y="1.540000";if i%2 {y="-1.540000";}
        let prefix=ft_p_cat3("(pad \"",m_int(i+1),"\" smd rect (at ");
        let expected=ft_p_cat3(prefix,ft_p_cat3(x," ",y),") (size 0.200000 0.700000)");
        footprint=tc_after(footprint,expected);
        i=i+1;
    }
    cg_j_int(board,"copperLayerCount",4);cg_j_set(board,"impedanceControlled",j_new(5,1));
    let zone=tc_json("{\"id\":\"power-region\",\"layer\":\"B.Cu\",\"priority\":2,\"outline\":[[2,2],[4,2],[4,4],[2,4]]}");
    cg_j_text(zone,"net_id",j_value(tc_get(doc,"electrical/nets/0/id")));
    cg_j_set(board,"zones",j_array());j_add(j_get(board,"zones"),0,zone);
    let stack=tc_json("[{\"thickness\":0.035},{\"type\":\"prepreg\",\"thickness\":0.1164,\"material\":\"FR4 2116\",\"epsilonR\":4.16},{\"thickness\":0.0152},{\"type\":\"core\",\"thickness\":1.265},{\"thickness\":0.0152},{\"type\":\"prepreg\",\"thickness\":0.1164},{\"thickness\":0.035}]");
    cg_j_set(board,"stackup",tc_copy(stack));
    cg_j_set(chip,"landPattern",tc_json("{\"footprint\":\"DF40HC(3.0)-100DS-0.4V\",\"min\":[-2,-1],\"max\":[2,1],\"pads\":[{\"number\":\"1\",\"at\":[-1.25,0.5],\"size\":[0.25,0.75],\"shape\":\"rect\"},{\"number\":\"2\",\"at\":[1.25,-0.5],\"size\":[1,1],\"shape\":\"circle\",\"drill\":0.5}]}"));
    tc_write(src,j_encode(doc));text=tc_read(geo_export(src,pcb));footprint=socket_footprint(text);
    ft_str_has(text,"(name \"power-region\") (hatch edge 0.5) (priority 2)","zone priority");
    let layers=tc_before(tc_after(text,"(stackup "),"(pad_to_mask_clearance");
    ft_str_has(layers,"(thickness 0.1164) (material \"FR4 2116\") (epsilon_r 4.16)","dielectric properties");
    ft_str_has(layers,"(dielectric_constraints yes)","impedance controlled");
    ft_str_has(text,"(1 \"In1.Cu\" signal) (2 \"In2.Cu\" signal)","inner signals");
    ft_eq(tc_count(layers,"(layer \""),7,"seven stack layers");
    let layer=pc_first(tc_json("[\"F.Cu\",\"dielectric 1\",\"In1.Cu\",\"dielectric 2\",\"In2.Cu\",\"dielectric 3\",\"B.Cu\"]"));
    while layer {layers=tc_after(layers,ft_p_cat3("(layer \"",j_value(layer),"\""));layer=load64(layer+24);}
    ft_eq(tc_count(footprint,"(pad \""),2,"library override");
    ft_str_has(footprint,"(pad \"1\" smd rect (at -1.250000 -0.500000) (size 0.250000 0.750000)","rectangular pad");
    ft_str_has(footprint,"(pad \"2\" thru_hole circle (at 1.250000 0.500000) (size 1.000000 1.000000) (drill 0.500000)","drilled pad");
    i=0;
    while i<3 {
        let invalid=tc_copy(stack);
        if i==0 {tc_remove(invalid,tc_at(invalid,6));}
        else if i==1 {cg_j_int(tc_at(invalid,6),"thickness",0);}
        else {tc_replace(tc_at(invalid,1),tc_json("{\"thickness\":0.2,\"type\":\"foil\"}"));}
        cg_j_set(board,"stackup",invalid);tc_write(src,j_encode(doc));
        tc_run(tc_pair("--export",src,pcb),1);tc_unchanged(pcb,text,m_len(text));i=i+1;
    }
    return 0;
}
