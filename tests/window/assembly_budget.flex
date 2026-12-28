import "../support/window-checks.flex";
import "../support/cylinder-grid.flex";

fn before_all() {return ui_setup("1100x780x24");}
fn after_all() {return ui_cleanup();}

fn test_hover_late_solid_vertex_and_move_camera() {
    // The cylinders consume 102,400 vertices. Place a sharp corner of a
    // separate block in the gap at the centre of the plan view.
    let doc=tc_cylinder_grid(32,25,64);
    let data=j_get(tc_row(doc,"items",1),"data");
    cg_j_text(data,"meshBudget","xl");
    let block=tc_copy(tc_row(tc_load(tc_arm),"items",0));
    cg_j_text(block,"id","corner-block");
    let rect=tc_row(tc_get(block,"data/cad"),"nodes",4);
    tc_update(rect,"{\"p0\":{\"x\":0,\"y\":0},\"p1\":{\"x\":2,\"y\":2}}");
    j_add(j_get(doc,"items"),0,block);
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"corner\",\"name\":\"Corner\",\"partId\":\"corner-block\",\"transform\":{\"translation\":{\"x\":186,\"y\":144,\"z\":0}}}"));
    let original=j_encode(doc);
    let path=tc_write(tc_path("xl-corner.json"),original);
    ui_open(path,"Assembly opened",0);
    ui_pointer(200,160);ui_sync(120);
    // Software rendering can take several seconds per XL redraw. Wait
    // for the actual view and selection, including on busy CI workers.
    ui_key("3");ui_verify_with_timeout("Top view",15000);
    let clean=ui_frame(0);
    ui_pointer(480,320);ui_sync(0);
    let hover=ui_await_view_with_timeout(clean,0,960,"xl-vertex-hover.png",15000);
    ft_gt(tc_count_pixels(hover,470,310,490,330,0xffa600,0),10,"late solid vertex badge");
    image_free(clean);image_free(hover);
    ui_click(480,320);ui_verify_with_timeout("Selected Corner   |   Vertex",15000);
    let before=ui_frame(0);
    ui_drag(3,480,320,560,370);
    let rotated=ui_await_view_with_timeout(before,0,960,"xl-orbit.png",15000);image_free(before);
    ui_drag(2,480,320,530,360);
    let panned=ui_await_view_with_timeout(rotated,0,960,"xl-pan.png",15000);
    ft_ok(!tc_region_equal(panned,rotated,200,176,740,576),"pan moved the geometry");
    image_free(rotated);image_free(panned);
    ui_stop();
    tc_unchanged(path,original,m_len(original));
    return 0;
}

fn test_pick_last_instance_beyond_524288_triangles() {
    // 2,304 cylinders, 294,912 vertices and 580,608 triangles. Both the
    // geometry evaluator and the picker must retain the final cylinder.
    let doc=tc_cylinder_grid(48,48,64);
    let data=j_get(tc_row(doc,"items",1),"data");
    cg_j_text(data,"meshBudget","xl");
    // Put the last instance alone at the centre of the plan view.
    let last=tc_row(data,"instances",2303);
    let pos=j_get(j_get(last,"transform"),"translation");
    tc_update(pos,"{\"x\":282,\"y\":282}");
    let path=tc_write(tc_path("xl-grid.json"),j_encode(doc));
    ui_open(path,"Assembly opened",0);
    ui_key("3");ui_verify_with_timeout("Top view",15000);
    ui_click(480,320);
    ui_verify_with_timeout("Cylinder 2303",15000);
    image_free(ui_frame("xl-last-pick.png"));
    ui_stop();
    return 0;
}

fn test_display_smoothing_cannot_lock_a_valid_assembly() {
    // At 8 segments the authored grid fits the normal 10,000 triangle
    // budget. The viewport alone would raise each circle to 28 segments.
    let data=j_encode(tc_cylinder_grid(10,10,8));
    let path=tc_write(tc_path("grid.json"),data);
    ui_open(path,"Assembly opened",0);
    ui_key("3");ui_verify("Top view");
    image_free(ui_frame("assembly-display-budget.png"));
    ui_stop();
    tc_unchanged(path,data,m_len(data));
    return 0;
}
