import "support/live.flex";

fn before_all() {return live_setup("990x720x24");}
fn after_all() {return live_cleanup();}

fn fab_layers() {
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"2d\",\"layer\":\"In1.Cu\",\"visibleLayers\":\"all\",\"showLayers\":true,\"fit\":true}");
    live_shot("pcb-layers-2d.png","{}",10000);
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"2d\",\"layer\":\"In1.Cu\",\"visibleLayers\":\"In1.Cu\",\"showLayers\":false}");
    let inner1=live_shot("pcb-solo-in1.png","{}",1000);
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"2d\",\"layer\":\"In2.Cu\",\"visibleLayers\":\"In2.Cu\",\"showLayers\":false}");
    let inner2=live_shot("pcb-solo-in2.png","{}",1000);
    ft_ok(!tc_files_same(inner1,inner2),"different inner layers");
    return 0;
}

fn fab_models(steps,project) {
    // The connector is a stepped binary STL, the capacitor an ASCII STL.
    let connector=ft_path_abs(tc_fixture("pcb/connector.stl"));
    let capacitor=ft_path_abs(tc_fixture("pcb/capacitor.stl"));
    let part=live_action("{\"op\":\"create_part\",\"name\":\"ShieldCan\"}");
    let id=j_string(part,"lastCreatedId");ft_require(load8(id),"shield part id");
    live_step(steps,"shield");tc_run(live_cmd("save"),0);
    let source=tc_copy_file(project,tc_path("src_part.pcad"));
    let step=tc_convert("--export",source,tc_path("pkg.step"));
    ft_gt(tc_file_size(step),200,"shield STEP");
    live_step(steps,"board");fab_layers();

    tc_set(steps,"models/0/stlPath",j_text(connector));
    tc_set(steps,"models/1/stlPath",j_text(capacitor));
    tc_set(steps,"models/2/stepPath",j_text(step));
    tc_set(steps,"models/3/partId",j_text(id));
    live_step(steps,"models");
    live_shot("pcb-layers-3d.png","{}",10000);
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"3d\",\"preset\":\"iso\",\"visibleLayers\":\"all\",\"showLayers\":false}");
    live_shot("pcb-3d-custom-models.png","{}",10000);
    return connector;
}

fn fab_files(dir) {
    let names=tc_json("[\"F_Cu.gtl\",\"B_Cu.gbl\",\"In1_Cu.g1\",\"In2_Cu.g2\",\"F_Mask.gts\",\"B_Mask.gbs\",\"F_Paste.gtp\",\"B_Paste.gbp\",\"F_SilkS.gto\",\"B_SilkS.gbo\",\"Edge_Cuts.gm1\",\"PTH.drl\",\"NPTH.drl\",\"cpl.csv\",\"bom.csv\"]");
    let file=pc_first(names);
    while file {
        let path=ft_path_join(dir,m_cat("unit-",j_value(file)));
        ft_gt(tc_file_size(path),0,path);file=load64(file+24);
    }
    let gerber=tc_read(ft_path_join(dir,"unit-In1_Cu.g1"));
    let token=pc_first(tc_json("[\"%FSLAX46Y46*%\",\"%MOMM*%\",\"G36*\",\"G37*\",\"M02*\",\"%ADD10\"]"));
    while token {ft_str_has(gerber,j_value(token),"inner Gerber");token=load64(token+24);}
    let drill=tc_read(ft_path_join(dir,"unit-PTH.drl"));
    ft_str_starts(drill,"M48\nFMAT,2\nMETRIC,TZ\n","Excellon header");
    ft_str_has(drill,"T1C","drill tool");ft_ok(ft_p_ends(drill,"T0\nM30\n"),"Excellon trailer");
    tc_file_has(ft_path_join(dir,"unit-NPTH.drl"),"T1C3.200");
    let cpl=tc_read(ft_path_join(dir,"unit-cpl.csv"));
    ft_str_starts(cpl,"Designator,Val,Package,Mid X,Mid Y,Rotation,Layer\n","CPL header");
    ft_eq(tc_count(cpl,"\n"),5,"header plus four placements");
    let cap=tc_before(tc_after(cpl,"\nC1,100uF,1206,30.0000,25.0000,"),"\n");
    ft_ok(ft_p_ends(cap,",top"),"capacitor on front");
    ft_str_has(cpl,"\nU2,RF_MOD,SOIC-8,55.0000,25.0000,0,bottom","module on back");
    return 0;
}

fn test_four_layer_gerbers_drills_placement_and_3d_models() {
    let project=tc_path("project.pcad");
    let connector=fab_models(live_scenario("pcb-fabrication"),project);
    let dir=tc_path("fab-out");
    let request=tc_json("{\"ops\":[{\"op\":\"export_pcb_fab\",\"prefix\":\"unit\"}],\"save\":true}");
    cg_j_text(tc_row(request,"ops",0),"dir",dir);
    let manifest=tc_load(j_string(live_call("cad_apply",request),"lastCreatedId"));
    // The two vias and the four pin header pads are plated.
    tc_fields(manifest,"{\"copperLayerCount\":4,\"viaCount\":2,\"pthCount\":6}");
    ft_ge(j_integer(manifest,"npthCount"),2,"mounting holes");
    fab_files(dir);
    let kicad=tc_convert("--export",project,tc_path("board.kicad_pcb"));
    tc_file_has(kicad,connector);tc_file_has(kicad,"(model ");
    return 0;
}
