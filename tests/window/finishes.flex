import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn edge_finish(kind,lower,shortcut,field) {
    let path=tc_path(m_cat(kind," edges.pcad"));ui_copy(ui_fixture("edge-source.pcad"),path);
    ui_open(path,"selects a dimension",0);
    ui_key("3");
    ui_verify("Top view");
    let img=ui_frame(0);let cx=image_width(img)/2;let cy=image_height(img)/2;
    let surface=tc_pixel(img,cx,cy);
    ft_require(((surface>>8)&255)>(surface>>16) && (surface>>16)>55,"green top face");
    let left=0;let right=image_width(img)-1;let top=78;let bottom=image_height(img)-1;
    while left<cx && !ui_filled(img,left,cy) {left=left+1;}
    while right>cx && !ui_filled(img,right,cy) {right=right-1;}
    while top<cy && !ui_filled(img,cx,top) {top=top+1;}
    while bottom>cy && !ui_filled(img,cx,bottom) {bottom=bottom-1;}
    image_free(img);let edge_y=bottom-1;
    ui_click(291,55);
    ui_verify("Pick straight edges");
    ui_click(145,55);
    ui_verify("Fillet");
    ui_key("Escape");
    ui_verify("Edge finish cancelled");
    ui_key(shortcut);
    ui_verify("Pick straight edges");
    ui_click(25,92);
    ui_verify("closer to a visible edge");
    ui_click(cx,edge_y);
    ui_verify("Selected edges 1");
    ui_click(cx,edge_y);
    ui_verify("Selected edges 0");
    ui_click(cx,edge_y);
    ui_verify("Selected edges 1");
    ui_click(right-1,cy);
    ui_verify("Selected edges 2");
    let samples=0;let deadline=ft_proc_now_ms()+2000;
    while samples<=200 && ft_proc_now_ms()<deadline {
        img=ui_frame(0);
        samples=tc_count_pixels(img,left-2,top-2,right+3,bottom+3,0xffb833,2);
        if samples>200 {tc_image_save(img,ui_output("selected-finish-edges.png"));}
        image_free(img);
        if samples<=200 {tc_wait(50);}
    }
    ft_gt(samples,200,"picked edges highlighted");
    ui_click(296,55);
    ui_verify(m_cat(kind," created"));
    ui_verify(ft_p_cat3(kind," 1  ",m_cat(field," 1 mm")));
    ui_key("F2");
    ui_type("2.125");
    ui_key("Return");
    ui_verify(m_cat(field," 2.125 mm"));
    ui_key("Control_L+z");ui_verify(m_cat(field," 1 mm"));
    ui_key("Control_L+y");ui_verify(m_cat(field," 2.125 mm"));
    ui_save();
    ui_key("Escape");
    ui_closed();
    let saved=ui_data(path);let finish=tc_last(tc_get(saved,"cad/nodes"));
    tc_fields(finish,"{\"type\":\"edgeFinish\"}");ft_str_eq(j_string(finish,"kind"),lower,"edge finish kind");
    tc_expect(j_get(finish,field),tc_json("2.125"),"edited finish size");
    tc_expect(tc_last(tc_get(saved,"tree/orderedNodeIds")),j_get(finish,"id"),"finish is last in tree");
    ft_eq(cg_j_count(j_get(finish,"edges")),2,"finished edge count");
    ui_open(path,"selects a dimension",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("reference-finish.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    if m_eq(kind,"Fillet") {ui_shot("finished-fillet.png");}
    ui_key("Escape");
    ui_closed();
    return 0;
}

fn test_chamfer_two_edges() {return edge_finish("Chamfer","chamfer","h","distance");}
fn test_fillet_two_edges() {return edge_finish("Fillet","fillet","Shift_L+h","radius");}
