import "../support/live.flex";

fn before_all() {return ui_setup("1440x1000x24");}
fn after_all() {return ui_cleanup();}

fn sl_window_status() {return tc_output(live_cmd("status"),0);}

fn test_slicer_playback_and_settings_do_not_edit_the_design() {
    let path=tc_copy_file(tc_fixture("extruded-rectangle.pcad"),tc_path("block.pcad"));
    ui_open(path,"selects a dimension",1);ui_resize(960,640);
    let initial=sl_window_status();
    ui_key("Control_L+Shift_L+p");ui_verify("Layer 300 / 300");
    let frame=ui_frame("slicer-block.png");
    ft_require(tc_count_pixels(frame,0,54,656,532,0xba9af5,4)>10000,"top skin rendered in 3D");
    image_free(frame);
    ui_click(803,602);ui_verify("All layers analyzed");
    tc_fields(tc_get(sl_window_status(),"slicer/build"),"{\"layers\":300,\"emptyLayers\":0,\"sectionVolumeMm3\":960000}");
    ui_key("Home");ui_verify("Layer 1 / 300");
    ui_key("Right");ui_verify("Layer 2 / 300");
    ui_key("space");ui_sync(380);ui_key("space");
    let preview=j_get(sl_window_status(),"slicer");
    ft_require(j_integer(preview,"layer")>2 && !j_value(j_get(preview,"playing")),"Space starts and pauses simulation");
    ui_drag(1,24,592,328,592);ui_verify("Layer 151 / 300");
    ui_click(868,101);ui_verify("Creality K1 Max");
    ui_click(786,200);ui_verify("/ 500");
    ft_require(!tc_get(sl_window_status(),"slicer/build"),"placement invalidates previous totals");
    ui_click(812,28);ui_sync(150);frame=ui_frame("slicer-layer.png");
    ft_require(tc_count_pixels(frame,0,54,656,532,0xf6b863,4)>2000,"infill visible in top view");
    ft_require(tc_count_pixels(frame,0,54,656,532,0x60e6c1,4)>300,"walls visible in top view");
    image_free(frame);
    ui_drag(1,270,260,305,282);ui_clicks(280,260,4,1);ui_key("f");
    ui_key("Control_L+s");ui_key("Control_L+z");ui_key("Delete");
    tc_fields(tc_output(live_cmd("undo"),1),"{\"ok\":false}");
    ui_key("Escape");ui_verify("selects a dimension");
    let after=sl_window_status();
    ft_require(!j_get(after,"slicer") && !j_value(j_get(after,"unsaved")),"return to a clean editor");
    tc_expect(j_get(after,"camera"),j_get(initial,"camera"),"slicer has an independent camera");
    ui_click(664,55);ui_verify("Slicer");ui_click(919,24);ui_verify("selects a dimension");
    ui_key("Escape");return ui_closed();
}

fn test_slice_assembly_choose_part_and_restore_selection() {
    let doc=tc_load(tc_arm);cg_j_set(doc,"selectedPath",tc_json("[2]"));
    let path=tc_write(tc_path("assembly.pcad"),j_encode(doc));
    ui_open(path,"Assembly opened",1);ui_resize(960,640);
    ui_click(468,55);ui_verify("Slicer  |  Arm assembly");
    ui_click(211,27);ui_sync(100);image_free(ui_frame("slicer-choose.png"));
    ui_click(188,138);ui_verify("Slicer  |  Arm  |");
    let status=sl_window_status();
    tc_fields(j_get(status,"slicer"),"{\"part\":\"Arm\",\"layers\":25,\"fits\":true}");
    ft_str_eq(j_string(j_get(status,"activeItem"),"id"),"assembly-1","assembly stays active");
    ui_click(195,22);ui_click(183,104);ui_verify("Slicer  |  Base  |");
    ui_resize(590,460);ui_click(476,23);ui_click(512,103);ui_verify("Creality K1 Max");
    ui_clicks(512,264,5,4);image_free(ui_frame("slicer-compact.png"));
    ui_key("Escape");ui_key("Escape");ui_verify("Assembly opened");
    ui_key("Escape");ui_closed();
    tc_expect(tc_load(path),doc,"choosing a part never changes the file");
    return 0;
}

fn test_startup_layer_overhang_jump_and_process_controls() {
    let path=tc_copy_file(tc_fixture("face-sketch.pcad"),tc_path("boss.pcad"));
    let args=tc_args(ft_vec_push(tc_cmd("--slicer"),path),"--printer k1-max --layer 80 --walls 3 --infill 10 --supports --gyroid --filament");
    ft_vec_push(args,"Generic PLA @Creality K1 Max 0.4 nozzle");
    ui_open_args(args,"Layer 80 / 100",1);ui_resize(960,640);
    let before=tc_get(sl_window_status(),"slicer/settings");
    tc_fields(before,"{\"gyroid\":1,\"supports\":1,\"filament\":\"Generic PLA @Creality K1 Max 0.4 nozzle\"}");
    ui_click(868,101);
    tc_expect(tc_get(sl_window_status(),"slicer/settings"),before,"reselecting the active printer preserves the process");
    ui_click(870,435);ui_verify("Layer 26 / 100");
    ui_click(930,279);ui_click(823,315);ui_click(930,242);
    let status=j_get(sl_window_status(),"slicer");
    tc_fields(j_get(status,"settings"),"{\"layer\":220,\"walls\":4,\"infill\":5,\"printer\":\"k1-max\"}");
    ui_key("End");ui_verify("Layer 91 / 91");ui_key("l");ui_key("Home");ui_verify("Layer 1 / 91");
    ui_key("Escape");ui_verify("selects a dimension");ui_key("Escape");return ui_closed();
}

fn test_support_modes_roof_jump_and_generated_paths() {
    let path=tc_copy_file(tc_fixture("face-sketch.pcad"),tc_path("support.pcad"));
    let args=tc_args(ft_vec_push(tc_cmd("--slicer"),path),"--supports --bed-only --layer 4");
    ui_open_args(args,"Layer 4 / 100",1);ui_resize(960,760);
    tc_fields(tc_get(sl_window_status(),"slicer/support"),"{\"mode\":\"bed-only\",\"generated\":true,\"firstRoofLayer\":24}");
    ui_key("l");ui_sync(130);let frame=ui_frame("slicer-support-ribs.png");
    ft_require(tc_count_pixels(frame,0,54,656,598,0xf674ae,5)>350,"pink support ribs on a sparse layer");
    image_free(frame);
    ui_click(864,480);ui_verify("Layer 24 / 100");
    frame=ui_frame("slicer-support-roof.png");
    ft_require(tc_count_pixels(frame,0,54,656,598,0xffc4df,5)>1800,"dense interface above the ribs");
    image_free(frame);
    ui_key("Right");ui_verify("Layer 25 / 100");
    frame=ui_frame("slicer-support-gap.png");
    ft_require(!tc_count_pixels(frame,0,54,656,598,0xffc4df,5),"empty layer between the roof and the boss");
    image_free(frame);
    ui_click(805,614);ui_verify("All layers analyzed");
    tc_fields(tc_get(sl_window_status(),"slicer/build"),"{\"supportLayers\":24}");
    ui_key("s");let result=j_get(sl_window_status(),"slicer");
    tc_fields(j_get(result,"support"),"{\"mode\":\"off\",\"generated\":false}");
    ft_require(!j_get(result,"build"),"support placement invalidates filament totals");
    ui_key("s");tc_fields(tc_get(sl_window_status(),"slicer/support"),"{\"mode\":\"everywhere\",\"generated\":true}");
    ui_click(762,514);ui_click(868,101);ui_verify("Creality K1 Max");
    tc_fields(tc_get(sl_window_status(),"slicer/support"),"{\"mode\":\"bed-only\",\"generated\":true}");
    ui_key("Escape");ui_verify("selects a dimension");
    ft_require(!j_value(j_get(sl_window_status(),"unsaved")),"supports never edit the design");
    ui_key("Escape");return ui_closed();
}

fn test_real_creality_result_follows_only_the_checked_plan_when_enabled() {
    if !m_eq(ft_getenv("PUPPYCAD_TEST_CREALITY"),"1") {ft_skip("set PUPPYCAD_TEST_CREALITY=1 for the local Flatpak");return 0;}
    let path=tc_copy_file(tc_fixture("face-sketch.pcad"),tc_path("real-check.pcad"));
    ui_open_args(tc_args(ft_vec_push(tc_cmd("--slicer"),path),"--printer k1-max --layer 26"),"Layer 26",1);
    ui_resize(960,760);ui_click(868,513);ui_click(876,625);ui_click(816,586);
    ui_key("Right");ui_verify("Layer 27 / 100");ui_verify(" |  Creality Print  ");
    let result=tc_get(sl_window_status(),"slicer/crealityPrint");
    tc_fields(result,"{\"ok\":true,\"supports\":true,\"supportMode\":\"everywhere\",\"supportPaths\":true,\"infillPattern\":\"gyroid\"}");
    ui_click(868,101);
    tc_expect(tc_get(sl_window_status(),"slicer/crealityPrint"),result,"same settings retain the machine result");
    ui_click(927,281);
    ft_require(!tc_get(sl_window_status(),"slicer/crealityPrint"),"wall change clears prior result");
    ui_key("Escape");ui_verify("selects a dimension");ui_key("Escape");return ui_closed();
}

fn test_slice_occurrence_from_tree_preserves_the_assembly() {
    let path=tc_copy_file(tc_fixture("window/replace-occurrence.pcad"),tc_path("instance.pcad"));
    ui_open(path,"Assembly opened",1);ui_resize(960,640);
    ui_clicks(105,291,3,1);ui_verify("Selected Upper arm");ui_click(135,410);
    ui_verify("Slicer  |  Arm  |");tc_fields(tc_get(sl_window_status(),"slicer"),"{\"part\":\"Arm\",\"layers\":25}");
    ui_key("Escape");ui_verify("Selected Upper arm");
    ft_require(!j_value(j_get(sl_window_status(),"unsaved")),"occurrence remains selected without editing the assembly");
    ui_key("Escape");return ui_closed();
}
