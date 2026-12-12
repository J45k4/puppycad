import "live.flex";

// Run the same import, DRC, and routing sequence against the small redistributable
// footprints and, in the hardware suite, the CM5 carrier's actual footprint library.
fn pcb_import(steps,jack,module_path) {
    tc_set(steps,"components/15/path",j_text(jack));
    tc_set(steps,"components/16/path",j_text(module_path));
    live_step(steps,"components");
    let components=tc_get(live_doc(),"electrical/components");
    let j1=tc_one(components,"reference","J1");
    let u1=tc_one(components,"reference","U1");
    let m1=tc_one(components,"reference","M1");
    ft_ge(cg_j_count(tc_get(j1,"landPattern/pads")),12,"imported jack pads");
    ft_ok(tc_get(u1,"landPattern/courtyard"),"imported module courtyard");
    ft_eq(cg_j_count(tc_get(m1,"landPattern/pads")),20,"custom mezzanine row pair");
    return 0;
}

fn pcb_rules() {
    let report=j_get(live_board(),"drc");
    ft_require(j_get(report,"issues"),"DRC report");
    return report;
}

fn pcb_crossings(steps) {
    live_step(steps,"board");
    let report=pcb_rules();
    tc_issue(report,"copper_clearance",0);
    tc_issue(report,"diff_pair_skew",1);
    // Replace the extra differential pair length with two crossing inner tracks.
    let index=j_integer(report,"trackCount");
    let track=m_cat("trk-",m_int(index));
    tc_set(steps,"short/0/track",j_text(track));
    live_step(steps,"short");
    tc_issue(pcb_rules(),"copper_clearance",1);
    tc_set(steps,"keepout/0/track",j_text(track));
    tc_set(steps,"keepout/1/track",j_text(m_cat("trk-",m_int(index+1))));
    live_step(steps,"keepout");report=pcb_rules();
    tc_issue(report,"keepout_violation",1);tc_issue(report,"min_drill_violation",1);
    return 0;
}

fn pcb_zoom() {return j_integer(j_get(live_call("cad_status",0),"pcb2d"),"zoomPercent");}

fn pcb_wheel(button,n) {
    ui_pointer(625,410);ui_sync(0);
    while n>0 {ui_button(button,1);ui_button(button,0);ui_sync(20);n=n-1;}
    tc_wait(200);
    return pcb_zoom();
}

fn pcb_views(steps) {
    live_step(steps,"plan");
    live_shot("pcb-4layer-2d.png","{}",1000);
    let z=pcb_zoom();ft_ge(z,10,"fitted zoom lower bound");ft_le(z,1333,"fitted zoom upper bound");
    z=pcb_wheel(4,28);ft_gt(z,1500,"deep 2D wheel zoom");ft_le(z,5000,"maximum zoom");
    live_shot("pcb-2d-closeup-zoom.png","{}",1000);
    ft_lt(pcb_wheel(5,10),z,"wheel zoom out");
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"3d\",\"preset\":\"iso\"}");
    live_shot("pcb-4layer-3d.png","{}",1000);
    return 0;
}

fn pcb_race() {return j_get(live_call("cad_status",0),"autorouteRace");}
fn pcb_race_closed() {return ft_ok(!j_value(j_get(pcb_race(),"active")),"race closed");}

fn pcb_seeded_routing(steps) {
    live_step(steps,"seeded");
    ft_gt(j_integer(pcb_rules(),"trackCount"),0,"seeded tracks");
    live_action("{\"op\":\"start_autoroute_race\",\"baseSeed\":0,\"paused\":true,\"hideSidebar\":true}");
    let race=pcb_race();tc_fields(race,"{\"active\":true}");
    ft_eq(cg_j_count(j_get(race,"seeds")),6,"default seeds");
    live_action("{\"op\":\"step_autoroute_race\",\"steps\":3}");
    race=pcb_race();tc_fields(race,"{\"active\":true}");
    let seed=pc_first(j_get(race,"seeds"));let advanced=0;
    while seed {
        if j_integer(seed,"stage")>=1 {advanced=1;}
        seed=load64(seed+24);
    }
    ft_ok(advanced,"race advanced in three steps");
    live_action("{\"op\":\"step_autoroute_race\",\"finish\":true}");
    race=pcb_race();tc_fields(race,"{\"done\":true}");
    ft_require(j_get(race,"winner"),"winning seed");
    ft_ge(j_integer(race,"winner"),0,"winner lower bound");ft_lt(j_integer(race,"winner"),6,"winner upper bound");
    ft_eq(cg_j_count(j_get(race,"seeds")),6,"six finished seeds");
    seed=pc_first(j_get(race,"seeds"));
    while seed {
        tc_fields(seed,"{\"stage\":6}");ft_gt(j_integer(seed,"routed"),0,"seed routed tracks");
        seed=load64(seed+24);
    }
    live_action("{\"op\":\"apply_autoroute_race\"}");pcb_race_closed();
    ft_gt(j_integer(pcb_rules(),"trackCount"),0,"winning seed applied");
    live_action("{\"op\":\"start_autoroute_race\",\"baseSeed\":10,\"paused\":true}");
    live_action("{\"op\":\"cancel_autoroute_race\"}");pcb_race_closed();
    return 0;
}

fn pcb_copper_checks(report) {
    tc_issue(report,"copper_clearance",0);tc_issue(report,"minimum_track_width",0);
    tc_issue(report,"copper_edge_clearance",0);tc_issue(report,"min_drill_violation",0);
    ft_gt(j_integer(report,"trackCount"),0,"routed tracks");
    return 0;
}

fn pcb_fine_pitch(steps) {
    live_step(steps,"finePitch");
    let report=pcb_rules();pcb_copper_checks(report);
    let nets=tc_get(live_query("{\"include_pcb\":true,\"include_netlist\":true}"),"netlist/nets");
    let first=j_string(tc_named(nets,"FP_SIG1"),"id");
    let second=j_string(tc_named(nets,"FP_SIG2"),"id");
    let issue=pc_first(j_get(report,"issues"));
    while issue {
        if m_eq(j_string(issue,"code"),"unrouted_net") {
            let id=j_string(issue,"netId");
            ft_ok(!m_eq(id,first) && !m_eq(id,second),"both 0.4 mm pitch signals routed");
        }
        issue=load64(issue+24);
    }
    return 0;
}

fn pcb_grid(size) {
    let race=pcb_race();
    ft_eq(j_integer(race,"cols"),size,"grid columns");ft_eq(j_integer(race,"rows"),size,"grid rows");
    ft_eq(j_integer(race,"count"),size*size,"grid count");
    ft_eq(cg_j_count(j_get(race,"seeds")),size*size,"grid seeds");
    return race;
}

fn pcb_parallel_routing(steps) {
    live_action("{\"op\":\"start_autoroute_race\",\"baseSeed\":0,\"cols\":4,\"rows\":4,\"paused\":true,\"hideSidebar\":true}");
    tc_fields(pcb_grid(4),"{\"active\":true}");
    live_apply("{\"ops\":[{\"op\":\"step_autoroute_race\",\"finish\":true},{\"op\":\"apply_autoroute_race\",\"index\":15}]}");
    pcb_race_closed();
    live_action("{\"op\":\"start_autoroute_race\",\"baseSeed\":5,\"seeds\":9,\"paused\":true}");
    pcb_grid(3);live_action("{\"op\":\"cancel_autoroute_race\"}");
    live_action("{\"op\":\"start_autoroute_race\",\"baseSeed\":0,\"cols\":12,\"rows\":12,\"paused\":true,\"hideSidebar\":true}");
    pcb_grid(12);live_action("{\"op\":\"cancel_autoroute_race\"}");

    // The unpaused race runs the workers in parallel.
    live_step(steps,"parallel");pcb_race_closed();pcb_copper_checks(pcb_rules());
    live_step(steps,"placement");
    let race=pcb_race();tc_fields(race,"{\"active\":true,\"done\":true,\"optimizePlacement\":true}");
    ft_eq(cg_j_count(j_get(race,"seeds")),2,"placement seeds");
    let seed=pc_first(j_get(race,"seeds"));
    while seed {tc_fields(seed,"{\"placeViolations\":0}");seed=load64(seed+24);}
    live_step(steps,"preview");
    tc_fields(pcb_race(),"{\"active\":true}");
    live_action("{\"op\":\"apply_autoroute_race\",\"keepOpen\":false}");
    let report=pcb_rules();pcb_copper_checks(report);
    tc_issue(report,"courtyard_overlap",0);tc_issue(report,"keepout_violation",0);
    return 0;
}

fn pcb_four_layer(jack,module_path) {
    let steps=live_scenario("four-layer");
    pcb_import(steps,jack,module_path);
    pcb_crossings(steps);
    pcb_views(steps);
    pcb_seeded_routing(steps);
    pcb_fine_pitch(steps);
    return pcb_parallel_routing(steps);
}
