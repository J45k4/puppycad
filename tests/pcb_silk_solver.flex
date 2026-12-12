import "support/live.flex";

fn before_all() {return live_setup("1280x800x24");}
fn after_all() {return live_cleanup();}

fn silk_clean() {
    let drc=j_get(live_board(),"drc");
    tc_issue(drc,"silk_overlap",0);tc_issue(drc,"silk_over_pad",0);tc_issue(drc,"silk_off_board",0);
    return 0;
}

fn test_dense_resistor_labels_manual_override_reset_and_bake() {
    let ops=tc_json("[{\"op\":\"set_board_outline\",\"width\":50,\"height\":35,\"thickness\":1.6}]");
    let i=0;
    while i<6 {
        let c=tc_json("{\"op\":\"add_component\",\"value\":\"10k\",\"footprint\":\"0603\"}");
        cg_j_text(c,"reference",m_cat("R",m_int(i+1)));j_add(ops,0,c);i=i+1;
    }
    i=0;
    while i<6 {
        let p=tc_json("{\"op\":\"place_footprint\",\"at\":[0,18],\"rotation\":0,\"side\":\"front\"}");
        cg_j_text(p,"component",m_cat("R",m_int(i+1)));
        tc_set(p,"at/0",j_number(12+i*3));j_add(ops,0,p);i=i+1;
    }
    // Text occupies the naive reference positions above R2 and R3.
    j_add(ops,0,tc_json("{\"op\":\"add_pcb_text\",\"text\":\"MOTOR BANK\",\"at\":[16.5,20.4],\"layer\":\"F.SilkS\",\"size\":1.2,\"thickness\":0.18}"));
    live_ok(live_ops(ops));silk_clean();
    let dir=tc_path("fab");live_fabricate(dir,"silk");
    ft_gt(tc_file_size(ft_path_join(dir,"silk-F_SilkS.gto")),200,"front silk Gerber");

    live_ok(live_action("{\"op\":\"place_ref_label\",\"component\":\"R1\",\"at\":[11.2,18],\"rotation\":0,\"size\":0.95,\"locked\":true}"));
    tc_issue(j_get(live_board(),"drc"),"silk_over_pad",1);
    live_ok(live_action("{\"op\":\"place_ref_label\",\"component\":\"R1\",\"reset\":true}"));silk_clean();
    live_ok(live_action("{\"op\":\"solve_silkscreen\",\"bake\":true}"));
    let placements=tc_get(live_doc(),"electrical/boards/0/placements");
    ft_eq(cg_j_count(placements),6,"six solved placements");
    let row=pc_first(placements);
    while row {
        let pos=j_get(row,"ref_at");
        ft_ok(j_kind(pos)==3 && cg_j_count(pos)==2,"baked XY");
        ft_ok(j_get(row,"ref_rot") && j_get(row,"ref_size"),"baked rotation and size");
        row=load64(row+24);
    }
    return 0;
}
