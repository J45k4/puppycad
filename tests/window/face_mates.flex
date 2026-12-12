import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn face_mate(path,left,right,y,digit,kind) {
    ui_key("3");
    ui_verify("Top view");
    ui_key("j");
    ui_verify("Pick a vertex, edge or face on the first instance");
    ui_click(left,y);
    ui_verify("Pick on the second instance");
    ui_key("6");
    ui_verify("Bottom view");
    ui_click(right,y);
    ui_verify("Choose a mate type");
    ui_key(digit);
    ui_verify(m_cat("Created mate   ",kind));
    ui_save();
    let made=ui_assembly(path);
    ft_eq(cg_j_count(j_get(made,"connectors")),2,"one connector on each plate");
    ft_eq(cg_j_count(j_get(made,"mates")),1,"one mate created");
    ft_str_eq(j_string(tc_row(made,"mates",0),"type"),kind,"mate kind");
    ui_key("Control_L+Alt_L+e");ui_verify("Exported");
    // Subsequent GUI exports choose a fresh name when the previous file exists.
    let gui=tc_path(m_cat(kind,"-gui.3mf"));
    ft_require_eq(syscall(82,ui_suffix(path,".3mf"),gui,0,0,0,0),0,"move the new export");
    geo_compare_packages(gui,geo_export(path,tc_path(m_cat(kind,"-cli.3mf"))));
    return ui_key("Control_L+z");
}

fn test_ground_cancel_and_create_all_mate_types() {
    let path=tc_path("face-mate.pcad");
    let fixture=ui_fixture("face-mate.pcad");ui_copy(fixture,path);
    ui_open(path,"Assembly opened",0);
    ui_key("3");
    ui_verify("Top view");
    let img=ui_frame("mate-top-view.png");let y=image_height(img)/2;
    let spans=ui_spans(img,y,120,11);ft_require_eq(cg_count(spans),2,"two plates");
    let left=load64(cg_at(spans,0)+16);let right=load64(cg_at(spans,1)+16);
    image_free(img);
    ui_click(right,y);
    ui_verify("Selected Right plate");
    ui_key("g");
    ui_verify("Fastened to world");
    ui_key("Control_L+z");
    ui_save();
    tc_expect(j_get(tc_document(path),"items"),j_get(tc_load(fixture),"items"),"undo grounding");
    ui_key("Control_L+y");
    ui_save();
    let grounded=ui_assembly(path);let connectors=j_get(grounded,"connectors");
    ft_require_eq(cg_j_count(connectors),2,"one world and one local connector");
    let world=tc_at(connectors,0);
    tc_fields(world,"{\"instanceId\":null,\"position\":{\"x\":100,\"y\":0,\"z\":0}}");
    ui_length(tc_get(world,"rotation/z"),15,999);
    tc_fields(tc_at(connectors,1),"{\"instanceId\":\"right\"}");
    tc_fields(tc_row(grounded,"mates",0),"{\"type\":\"fasten\"}");
    ui_key("Control_L+z");
    ui_key("m");
    ui_verify("Pick a vertex, edge or face on the first instance");
    ui_click(left,y);
    ui_verify("Pick on the second instance");
    ui_click(left,y);
    ui_verify("different instance");
    ui_click(right,y);
    ui_verify("Choose a mate type");
    ui_shot("assembly-mate-choices.png");
    ui_key("Escape");
    ui_verify("Mate cancelled");
    face_mate(path,left,right,y,"2","revolute");
    face_mate(path,left,right,y,"3","prismatic");
    face_mate(path,left,right,y,"4","planar");
    face_mate(path,left,right,y,"5","ball");
    ui_key("3");
    ui_verify("Top view");
    ui_click(left,y);
    ui_verify("Selected Left plate");
    ui_pointer(right,y);
    ui_sync(0);
    ui_key("j");
    ui_verify("Choose a mate type");
    ui_key("1");
    ui_verify("Created mate   fasten");
    ui_save();
    let made=ui_assembly(path);
    ft_eq(cg_j_count(j_get(made,"connectors")),2,"two face connectors");
    tc_fields(tc_row(made,"connectors",0),"{\"instanceId\":\"left\"}");
    tc_fields(tc_row(made,"connectors",1),"{\"instanceId\":\"right\"}");
    tc_expect(j_get(made,"mates"),tc_json("[{\"id\":\"mate-1\",\"type\":\"fasten\",\"a\":{\"instanceId\":\"left\",\"connectorId\":\"connector-1\"},\"b\":{\"instanceId\":\"right\",\"connectorId\":\"connector-2\"}}]"),"plate fastener");
    ui_key("Escape");
    ui_closed();
    ui_open(path,"Assembly opened",0);
    ui_key("Control_L+Alt_L+e");
    ui_verify("Exported");
    let reference=tc_path("mate-reference.3mf");
    geo_export(path,reference);
    geo_compare_packages(ui_suffix(path,".3mf"),reference);
    ui_key("Escape");
    ui_closed();
    return 0;
}
