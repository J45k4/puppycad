import "support/live.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_each() {return live_close();}
fn after_all() {return ui_cleanup();}

fn power_query(misaligned) {
    let q=live_query("{\"include_pcb\":true,\"include_pdn\":true,\"pdn\":{\"net\":\"PWR\",\"fromRef\":\"J1\",\"toRef\":\"J2\",\"gridMm\":0.5}}");
    tc_issue(j_get(q,"drc"),"mezzanine_misaligned",misaligned);
    tc_fields(j_get(q,"pdn"),"{\"status\":\"ok\"}");
    return tc_num(tc_get(q,"pdn/resistanceMohm"));
}

fn test_pdn_parallel_copper_and_mezzanine_registration() {
    live_open(tc_path("power.pcad"));
    // A 20 mm x 2 mm copper strip has ten squares, about 4.8 milliohms.
    live_example("power-board");
    let r=power_query(0);ft_ge(r,3000000,"single strip minimum");ft_le(r,6500000,"single strip maximum");
    // Connect a second layer in parallel and displace the connector by 0.2 mm.
    live_example("power-parallel");ft_lt(power_query(1),r,"vias and parallel track lower resistance");
    return 0;
}

fn box_clearance(expected,tolerance) {
    let m=live_json("cad_measure","{\"a\":\"BoxA\",\"b\":\"BoxB\",\"clearance\":true}");
    return tc_near(j_get(m,"minClearanceMm"),expected,tolerance,"exact clearance between boxes");
}

fn test_exact_clearance_plug_approach_and_svg_section() {
    live_open(tc_path("boxes.pcad"));live_example("section-boxes");
    box_clearance(5000000,50000);tc_issue(live_mrc(),"plug_approach_blocked",1);
    let move=tc_json("{\"op\":\"move_occurrence\",\"assembly\":\"ClearAsm\",\"instance\":\"BoxB\",\"translation\":[15,0,0],\"rotation\":[0,0,45]}");
    live_op(tc_copy(move));
    // At 45 degrees the gap is 10 - 5 * sqrt(2) mm.
    box_clearance(2928932,150000);
    tc_set(move,"translation/0",j_number(40));live_op(move);
    tc_issue(live_mrc(),"plug_approach_blocked",0);

    let path=live_output("section-test.svg");
    let op=tc_json("{\"op\":\"export_section\",\"axis\":\"Z\",\"offsetMm\":5,\"title\":\"BoxA & BoxB Z=5mm\"}");
    cg_j_text(op,"out",path);live_op(op);
    let section=j_get(live_query("{\"include_section\":true,\"axis\":\"Z\",\"offsetMm\":5}"),"section");
    ft_eq(j_integer(section,"partCount"),2,"two sectioned boxes");
    ft_ge(j_integer(section,"segmentCount"),8,"section contours");
    let svg=tc_read(path);
    ft_str_has(svg,"<svg","SVG root");ft_str_has(svg,"<line","section geometry");
    ft_str_has(svg,"BoxA","first box");ft_str_has(svg,"BoxB","second box");
    let png=live_output("studio-test.png");live_capture(png,"{\"yaw\":35,\"pitch\":25,\"fit\":true,\"studio\":true}");
    image_free(tc_image_read(png));return 0;
}
