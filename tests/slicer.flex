import "support/cli.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn slice_block(words,rc) {return tc_output(tc_project(tc_fixture("extruded-rectangle.pcad"),m_cat("slice ",words)),rc);}
fn slice_invalid(words,why) {
    let run=tc_run(tc_project(tc_fixture("extruded-rectangle.pcad"),m_cat("slice ",words)),1);
    return ft_str_has(ft_proc_stderr(run),why,words);
}

fn test_block_perimeters_skin_and_whole_build_volume() {
    let result=slice_block("--layer 4 --all-layers",0);
    tc_fields(result,"{\"ok\":true,\"status\":\"clear\",\"mode\":\"simulation\",\"printer\":\"Generic FDM\",\"sizeMm\":[160,100,60],\"buildVolumeMm\":[220,220,250],\"layerCount\":300,\"bedContactMm2\":16000,\"overhangProjectionMm2\":0,\"fits\":true,\"layerHeightValid\":true,\"errors\":[],\"warnings\":[]}");
    tc_fields(j_get(result,"layer"),"{\"number\":4,\"zMm\":0.8,\"sampleMm\":0.7,\"areaMm2\":16000,\"contours\":1,\"holes\":0}");
    // Wall centre lines inset by half the 0.42 mm line width, then 0.63 mm.
    tc_fields(tc_get(result,"layer/pathLengthMm"),"{\"outer\":518.32,\"inner\":514.96,\"infill\":5604.24,\"skin\":0}");
    let build=j_get(result,"build");
    tc_fields(build,"{\"layers\":300,\"emptyLayers\":0,\"sectionVolumeMm3\":960000,\"filamentDiameterMm\":1.75}");
    let mm=tc_num(j_get(build,"filamentMm"));
    ft_require(mm>75000000000 && mm<77000000000,"nominal filament length in mm");
    let hollow=slice_block("--layer 4 --walls 1 --infill 0",0);
    tc_fields(j_get(hollow,"layer"),"{\"segments\":4,\"pathLengthMm\":{\"outer\":518.32,\"inner\":0,\"infill\":0,\"skin\":0}}");
    let first=slice_block("--layer 1 --walls 1 --infill 0",0);
    ft_require(tc_num(tc_get(first,"layer/pathLengthMm/skin"))>0,"bottom skin survives zero infill");
    let last=slice_block("--layer 261 --layer-height 0.23",0);
    tc_fields(j_get(last,"layer"),"{\"number\":261,\"zMm\":60,\"sampleMm\":59.9}");
    ft_require(tc_num(tc_get(last,"layer/pathLengthMm/skin"))>0,"partial top skin");
    return 0;
}

fn test_oriented_batch_preserves_last_skin_and_layer_totals() {
    // Four complete 64-plane batches, then a short batch whose last
    // plane clips a 0.16 mm layer. Compare the selected layer with a
    // separate single-plane request and the original full-path totals.
    let opts="--orientation y --layer-height .32 --layer 313";
    let single=slice_block(opts,0);
    let all=slice_block(m_cat(opts," --all-layers"),0);
    tc_expect(j_get(all,"layer"),j_get(single,"layer"),"Identical selected layer in the batch");
    tc_fields(j_get(all,"layer"),"{\"number\":313,\"sampleMm\":99.92,\"areaMm2\":9600,\"segments\":146,\"contours\":1,\"holes\":0}");
    tc_fields(tc_get(all,"layer/pathLengthMm"),"{\"outer\":438.32,\"inner\":434.96,\"infill\":0,\"skin\":21848.16}");
    tc_fields(j_get(all,"build"),"{\"layers\":313,\"emptyLayers\":0,\"segments\":15799,\"pathLengthMm\":1425201.04,\"sectionVolumeMm3\":960000}");
    return 0;
}

fn test_fractional_face_centres_and_a_thin_final_slice_retain_the_box_corners() {
    let doc=tc_load(tc_fixture("extruded-rectangle.pcad"));
    let rect=tc_get(doc,"items/0/data/cad/nodes/4");
    cg_j_set(rect,"p0",tc_json("{\"x\":0,\"y\":0}"));
    cg_j_set(rect,"p1",tc_json("{\"x\":22.153,\"y\":22.293}"));
    cg_j_set(tc_get(doc,"items/0/data/cad/nodes/5"),"depth",tc_json("28.678"));
    let path=tc_write(tc_path("fractional.pcad"),j_encode(doc));
    // Both face midpoints fall on a half micrometre. On the final layer
    // the sample is only two micrometres below the top of the block.
    let report=tc_output(tc_project(path,"slice --orientation -z --layer-height .243 --layer 119"),0);
    tc_fields(report,"{\"layerCount\":119,\"bedContactMm2\":493.856829}");
    tc_fields(j_get(report,"layer"),"{\"zMm\":28.678,\"sampleMm\":28.676,\"areaMm2\":493.856829}");
    tc_fields(tc_get(report,"layer/pathLengthMm"),"{\"outer\":87.212}");
    return 0;
}

fn test_pocket_clips_fill_and_internal_skins_follow_faces() {
    let path=tc_fixture("face-sketch.pcad");
    let dest=tc_path("layer with spaces.svg");
    let result=tc_output(ft_vec_push(tc_project(path,"slice --layer 80 --svg"),dest),0);
    tc_fields(result,"{\"status\":\"review\",\"ok\":true,\"firstOverhangLayer\":26,\"overhangProjectionMm2\":120}");
    tc_fields(j_get(result,"layer"),"{\"contours\":2,\"holes\":1,\"areaMm2\":4487.84322}");
    let svg=tc_read(dest);
    ft_str_has(svg,"stroke-width=\"420\"","width in micrometres");
    ft_str_has(svg,"M41600 59160 L41600 40686","infill stops before pocket");
    ft_str_has(svg,"M41600 19314 L41600 840","infill resumes after pocket");
    let before=tc_output(tc_project(path,"slice --layer 57 --infill 0"),0);
    let floor=tc_output(tc_project(path,"slice --layer 58 --infill 0"),0);
    let boss=tc_output(tc_project(path,"slice --layer 26"),0);
    ft_require(!tc_num(tc_get(before,"layer/pathLengthMm/skin")),"sparse interior below the pocket floor");
    ft_require(tc_num(tc_get(floor,"layer/pathLengthMm/skin"))>0,"three layers of skin at pocket floor");
    ft_require(tc_num(tc_get(boss,"layer/pathLengthMm/skin"))>0 && tc_num(tc_get(boss,"layer/pathLengthMm/infill"))>0,
        "boss starts with dense skin while main body stays sparse");
    return 0;
}

fn test_support_ribs_interface_and_air_gap_under_a_side_boss() {
    let path=tc_fixture("face-sketch.pcad");
    let dest=tc_path("support.svg");
    let plain=tc_output(tc_project(path,"slice --layer 4 --all-layers"),0);
    let result=tc_output(ft_vec_push(tc_project(path,"slice --supports --layer 4 --all-layers --svg"),dest),0);
    tc_fields(plain,"{\"support\":{\"mode\":\"off\",\"generated\":false}}");
    tc_fields(result,"{\"printer\":\"Generic FDM\",\"status\":\"review\",\"firstOverhangLayer\":26}");
    tc_fields(j_get(result,"support"),"{\"mode\":\"everywhere\",\"generated\":true,\"firstLayer\":1,\"lastLayer\":24,\"firstRoofLayer\":24,\"gapLayers\":1,\"interfaceLayers\":2,\"onModel\":false,\"skippedOnModel\":false}");
    tc_fields(tc_get(result,"layer/pathLengthMm"),"{\"support\":98.7,\"supportInterface\":0}");
    ft_str_has(tc_read(dest),"class=\"support\" stroke=\"#f674ae\" d=\"M80590 39870 L80590 20130\"","sparse rib clears the 80 mm wall");
    let build=j_get(result,"build");let base=j_get(plain,"build");
    tc_fields(build,"{\"supportLayers\":24,\"emptyLayers\":0}");
    tc_expect(j_get(build,"sectionVolumeMm3"),j_get(base,"sectionVolumeMm3"),"supports are separate from the model");
    let extra=tc_num(j_get(build,"extrusionVolumeMm3"))-tc_num(j_get(base,"extrusionVolumeMm3"));
    ft_require(extra>0 && extra==tc_num(j_get(build,"supportVolumeMm3")),"support volume included in total exactly once");
    ft_require(tc_num(j_get(build,"supportFilamentMm"))>0 && tc_num(j_get(build,"filamentMm"))>tc_num(j_get(base,"filamentMm")),"support filament included");
    let foot=tc_output(tc_project(path,"slice --supports --layer 1"),0);
    tc_fields(tc_get(foot,"layer/pathLengthMm"),"{\"support\":241.92,\"supportInterface\":0}");
    let below=tc_output(tc_project(path,"slice --supports --layer 23"),0);
    tc_fields(tc_get(below,"layer/pathLengthMm"),"{\"support\":0,\"supportInterface\":241.92}");
    let roof=tc_output(ft_vec_push(tc_project(path,"slice --supports --bed-only --layer 24 --svg"),dest),0);
    tc_fields(j_get(roof,"support"),"{\"mode\":\"bed-only\",\"generated\":true,\"skippedOnModel\":false}");
    tc_fields(tc_get(roof,"layer/pathLengthMm"),"{\"support\":0,\"supportInterface\":256.62}");
    ft_str_has(tc_read(dest),"class=\"supportInterface\" stroke=\"#ffc4df\"","roof has its own role and colour");
    let gap=tc_output(tc_project(path,"slice --supports --layer 25"),0);
    let ledge=tc_output(tc_project(path,"slice --supports --layer 26"),0);
    tc_fields(tc_get(gap,"layer/pathLengthMm"),"{\"support\":0,\"supportInterface\":0}");
    tc_fields(tc_get(ledge,"layer/pathLengthMm"),"{\"support\":0,\"supportInterface\":0}");
    let thicker=tc_output(tc_project(path,"slice --supports --layer-height .25"),0);
    tc_fields(j_get(thicker,"support"),"{\"firstRoofLayer\":19,\"lastLayer\":19}");
    tc_fields(thicker,"{\"firstOverhangLayer\":21}");
    return 0;
}

fn test_supports_respect_solid_floors_and_bed_only_placement() {
    // Cut a horizontal slot from Z=2 to Z=8. All overhangs sit above
    // the solid lower shelf, with no vertical route to the bed.
    let doc=tc_load(tc_fixture("legacy-partbuilder.pcad"));
    cg_j_text(tc_get(doc,"items/0/data/solidSteps/1"),"operation","cut");
    cg_j_int(tc_get(doc,"items/0/data/features/3"),"depth",6);
    let path=tc_write(tc_path("shelves.pcad"),j_encode(doc));
    let bed=tc_output(tc_project(path,"slice --supports --bed-only --all-layers"),0);
    tc_fields(j_get(bed,"support"),"{\"mode\":\"bed-only\",\"generated\":false,\"onModel\":false,\"skippedOnModel\":true}");
    tc_fields(j_get(bed,"build"),"{\"supportLayers\":0,\"supportFilamentMm\":0}");
    ft_str_has(j_encode(j_get(bed,"warnings")),"Bed-only supports cannot reach","inaccessible overhang is still flagged");
    let result=tc_output(tc_project(path,"slice --supports --layer 12 --all-layers"),0);
    tc_fields(j_get(result,"support"),"{\"generated\":true,\"onModel\":true,\"footprintMm2\":0,\"firstLayer\":12,\"lastLayer\":39}");
    tc_fields(j_get(result,"build"),"{\"supportLayers\":28,\"sectionVolumeMm3\":2624}");
    ft_require(tc_num(tc_get(result,"layer/pathLengthMm/supportInterface"))>0,"interface above the lower shelf");
    let gap=tc_output(tc_project(path,"slice --supports --layer 11"),0);
    tc_fields(tc_get(gap,"layer/pathLengthMm"),"{\"support\":0,\"supportInterface\":0}");
    return 0;
}

fn test_inverted_pocket_has_a_roof_but_a_through_bore_stays_open() {
    let path=tc_fixture("face-sketch.pcad");
    let opts="slice --supports --orientation -z --layer 4 --all-layers";
    let pocket=tc_output(tc_project(path,opts),0);
    tc_fields(j_get(pocket,"support"),"{\"firstRoofLayer\":24,\"lastLayer\":39}");
    let doc=tc_load(path);
    cg_j_int(tc_get(doc,"items/0/data/cad/nodes/9"),"depth",20);
    let through=tc_write(tc_path("through.pcad"),j_encode(doc));
    let bore=tc_output(tc_project(through,opts),0);
    tc_fields(j_get(bore,"layer"),"{\"holes\":1}");
    // Removing the pocket ceiling leaves only the outboard boss. Its
    // support paths must match those for the original part right side up.
    let boss=tc_output(tc_project(path,"slice --supports --all-layers"),0);
    tc_expect(j_get(bore,"support"),j_get(boss,"support"),"no support inside the through hole");
    tc_expect(tc_get(bore,"build/supportPathLengthMm"),tc_get(boss,"build/supportPathLengthMm"),"only the boss has support paths");
    ft_require(tc_num(tc_get(pocket,"build/supportVolumeMm3"))>tc_num(tc_get(bore,"build/supportVolumeMm3")),"inverted pocket needs extra material");
    return 0;
}

fn test_support_caps_respect_the_edges_of_a_full_width_bed() {
    // A 300 mm shelf on a 298 mm base leaves one support cell at each
    // edge. The 0.42 mm line diameter includes a 0.21 mm cap at each end.
    let doc=tc_load(tc_fixture("legacy-partbuilder.pcad"));
    let left=tc_get(doc,"items/0/data/features/0");
    let right=tc_get(doc,"items/0/data/features/2");
    cg_j_int(tc_get(left,"entities/0"),"width",298);
    cg_j_int(tc_get(left,"entities/0"),"height",12);
    cg_j_set(left,"vertices",tc_json("[{\"x\":149,\"y\":6},{\"x\":-149,\"y\":6},{\"x\":-149,\"y\":-6},{\"x\":149,\"y\":-6}]"));
    cg_j_int(tc_get(right,"entities/0"),"width",300);
    cg_j_set(right,"vertices",tc_json("[{\"x\":150,\"y\":6},{\"x\":-150,\"y\":6},{\"x\":-150,\"y\":-6},{\"x\":150,\"y\":-6}]"));
    let step=tc_get(doc,"items/0/data/solidSteps/1");cg_j_text(step,"operation","join");
    cg_j_set(step,"translation",tc_json("{\"x\":0,\"y\":0,\"z\":10}"));
    let path=tc_write(tc_path("wide.pcad"),j_encode(doc));let dest=tc_path("wide.svg");
    let report=tc_output(ft_vec_push(tc_project(path,"slice --printer k1-max --supports --layer 1 --svg"),dest),0);
    tc_fields(report,"{\"fits\":true,\"sizeMm\":[300,12,18]}");
    let svg=tc_read(dest);
    ft_str_has(svg,"M210 11670 L375 11670","left cap touches plate edge");
    ft_str_has(svg,"M299625 11670 L299790 11670","right cap touches plate edge");
    return 0;
}

fn test_supports_do_not_pad_a_self_supporting_solid_or_override_machine_limits() {
    let plain=slice_block("--all-layers",0);
    let solid=slice_block("--supports --all-layers",0);
    tc_fields(j_get(solid,"support"),"{\"mode\":\"everywhere\",\"generated\":false,\"footprintMm2\":0}");
    tc_expect(j_get(solid,"build"),j_get(plain,"build"),"identical totals for a block");
    let blocked=tc_output(tc_project(tc_fixture("face-sketch.pcad"),"slice --printer k1-max --supports --layer-height .32 --all-layers"),1);
    tc_fields(blocked,"{\"status\":\"blocked\",\"support\":{\"mode\":\"everywhere\",\"generated\":false}}");
    ft_require(!j_get(blocked,"build"),"blocked simulation does not estimate filament");
    return 0;
}

fn test_placement_machine_limits_and_translation() {
    let sideways=slice_block("--printer k1-max --orientation -y --layer-height 0.25",0);
    tc_fields(sideways,"{\"orientation\":\"-y\",\"sizeMm\":[160,60,100],\"bedContactMm2\":9600,\"layerCount\":400,\"printer\":\"Creality K1 Max\",\"buildVolumeMm\":[300,300,300]}");
    tc_fields(slice_block("--orientation x",0),"{\"sizeMm\":[100,60,160],\"bedContactMm2\":6000}");
    tc_fields(slice_block("--orientation -x",0),"{\"sizeMm\":[100,60,160],\"bedContactMm2\":6000}");
    tc_fields(slice_block("--orientation -z",0),"{\"sizeMm\":[160,100,60],\"bedContactMm2\":16000}");
    tc_fields(slice_block("--printer k1-max --layer-height 0.32",1),"{\"ok\":false,\"status\":\"blocked\",\"fits\":true,\"layerHeightValid\":false}");
    tc_fields(slice_block("--printer generic --layer-height 0.32",0),"{\"layerHeightValid\":true,\"layerCount\":188}");
    let doc=tc_load(tc_fixture("extruded-rectangle.pcad"));
    cg_j_int(tc_get(doc,"items/0/data/cad/nodes/5"),"depth",280);
    let path=tc_write(tc_path("tall.pcad"),j_encode(doc));
    tc_fields(tc_output(tc_project(path,"slice"),1),"{\"status\":\"blocked\",\"fits\":false,\"sizeMm\":[160,100,280]}");
    tc_fields(tc_output(tc_project(path,"slice --printer k1-max"),0),"{\"status\":\"clear\",\"fits\":true}");
    let shifted=tc_output(tc_project(tc_fixture("legacy-partbuilder.pcad"),"slice"),0);
    tc_fields(shifted,"{\"sizeMm\":[8,12,8],\"bedContactMm2\":96,\"layerCount\":40}");
    return 0;
}

fn test_select_part_and_block_assembly_machine_checks() {
    let doc=tc_load(tc_arm);cg_j_set(doc,"selectedPath",tc_json("[2]"));
    let path=tc_write(tc_path("assembly.pcad"),j_encode(doc));
    let report=tc_output(tc_project(path,"slice --check-creality"),1);
    tc_fields(report,"{\"name\":\"Arm assembly\",\"status\":\"blocked\",\"ok\":false}");
    ft_str_has(j_string(j_get(report,"crealityPrint"),"error"),"individual part","assembly is never submitted");
    let part=tc_output(tc_project(path,"slice --part Arm --orientation y"),0);
    tc_fields(part,"{\"name\":\"Arm\",\"bodies\":1,\"sizeMm\":[10,5,40],\"bedContactMm2\":50}");
    let packed=tc_convert("--pack",path,tc_path("packed.pcad"));
    let ir=tc_convert("--ir",packed,tc_path("assembly.pcad.ir"));
    tc_expect(tc_output(tc_project(ir,"slice --part part-arm --orientation y"),0),part,"part by id in IR");
    tc_expect(tc_output(tc_project(packed,"slice --part part-arm --orientation y"),0),part,"part by id in binary");
    tc_expect(tc_load(path),doc,"slicing does not change assembly selection or document");
    return 0;
}

fn test_invalid_slice_options_and_unavailable_solids() {
    slice_invalid("--part Missing","Part not found");
    slice_invalid("--printer other","--printer");
    slice_invalid("--orientation front","--orientation");
    slice_invalid("--layer 0","positive");
    slice_invalid("--layer 301","outside");
    slice_invalid("--layer 2 --layer 3","Duplicate");
    slice_invalid("--layer-height 0.1234","millimetres");
    slice_invalid("--walls 0","--walls");
    slice_invalid("--infill 101","--infill");
    slice_invalid("--svg project.pcad",".svg");
    slice_invalid("--printer generic --check-creality","--printer k1-max");
    slice_invalid("--bed-only","--supports");
    slice_invalid("--gyroid","--check-creality");
    slice_invalid("--filament PLA","--check-creality");
    slice_invalid("--all-parts --part Arm","--all-parts");
    slice_invalid("--all-parts --svg drawing.svg","--all-parts");
    let run=tc_run(tc_project(tc_fixture("two-parts.pcad"),"slice"),1);
    ft_str_has(ft_proc_stderr(run),"solid","reject sketch-only part");
    let blocked=slice_block("--check-creality --layer-height 0.4",1);
    tc_fields(blocked,"{\"status\":\"blocked\",\"ok\":false}");
    ft_str_has(j_string(j_get(blocked,"crealityPrint"),"error"),"layer height","no external slicer on blocked job");
    return 0;
}

fn test_batch_reports_every_definition_once_and_continues_after_an_error() {
    let result=tc_output(tc_project(tc_arm,"slice --all-parts --all-layers --layer-height .2"),0);
    tc_fields(result,"{\"mode\":\"batch\",\"ok\":true,\"status\":\"clear\",\"counts\":{\"total\":2,\"clear\":2,\"review\":0,\"blocked\":0}}");
    tc_fields(tc_get(result,"parts/0"),"{\"id\":\"part-base\",\"name\":\"Base\"}");
    tc_fields(tc_get(result,"parts/1"),"{\"id\":\"part-arm\",\"name\":\"Arm\"}");
    tc_fields(tc_get(result,"parts/1/build"),"{\"layers\":25,\"emptyLayers\":0}");
    let doc=tc_load(tc_fixture("two-parts.pcad"));
    let part=tc_get(tc_load(tc_fixture("extruded-rectangle.pcad")),"items/0");
    cg_j_text(part,"id","part-two");cg_j_text(part,"name","Block");
    let first=tc_get(doc,"items/0");store64(first+24,part);
    let path=tc_write(tc_path("mixed.pcad"),j_encode(doc));
    let mixed=tc_output(tc_project(path,"slice --all-parts"),1);
    tc_fields(mixed,"{\"ok\":false,\"status\":\"blocked\",\"counts\":{\"total\":2,\"clear\":1,\"review\":0,\"blocked\":1}}");
    ft_str_has(j_string(tc_get(mixed,"parts/0"),"error"),"solid","first part has no solid");
    tc_fields(tc_get(mixed,"parts/1"),"{\"ok\":true,\"name\":\"Block\"}");
    return 0;
}

fn test_nested_parts_with_duplicate_names_can_still_be_checked_by_id() {
    let doc=tc_load(tc_arm);
    let parts=j_get(doc,"items");
    let arm=tc_at(parts,1);store64(arm+24,0);cg_j_text(arm,"name","Base");
    let folder=tc_json("{\"id\":\"box\",\"kind\":\"folder\",\"name\":\"Frame\"}");
    let wrapped=tc_json("{\"version\":4,\"items\":[],\"selectedPath\":[0,0]}");
    j_add(folder,"items",parts);j_add(j_get(wrapped,"items"),0,folder);
    let path=tc_write(tc_path("folder.pcad"),j_encode(wrapped));
    let run=tc_run(tc_project(path,"slice --part Base"),1);
    ft_str_has(ft_proc_stderr(run),"Ambiguous part name","name must identify a single part");
    tc_fields(tc_output(tc_project(path,"slice --part part-arm"),0),"{\"sizeMm\":[10,40,5],\"name\":\"Base\"}");
    tc_fields(tc_output(tc_project(path,"slice --all-parts"),0),"{\"counts\":{\"total\":2,\"clear\":2,\"review\":0,\"blocked\":0}}");
    return 0;
}

fn test_filament_mismatch_and_invalid_preset_when_enabled() {
    if !m_eq(ft_getenv("PUPPYCAD_TEST_CREALITY"),"1") {ft_skip("set PUPPYCAD_TEST_CREALITY=1 for local presets");return 0;}
    let doc=tc_load(tc_arm);cg_j_text(tc_get(doc,"items/1"),"material","PETG");
    let path=tc_write(tc_path("polymer.pcad"),j_encode(doc));
    let opts="slice --part Arm --check-creality --gyroid --filament";
    let pla="Generic PLA @Creality K1 Max 0.4 nozzle";
    let result=tc_output(ft_vec_push(tc_project(path,opts),pla),0);
    tc_fields(result,"{\"ok\":true,\"status\":\"review\",\"designMaterial\":\"PETG\"}");
    ft_str_has(j_encode(j_get(result,"warnings")),"Preset uses PLA","different design and slicer materials");
    ft_str_eq(j_string(j_get(result,"crealityPrint"),"filament"),pla,"quoted preset name in G-code");
    ft_str_eq(j_string(j_get(result,"crealityPrint"),"infillPattern"),"gyroid","pattern confirmed in G-code");
    let bad=tc_output(ft_vec_push(tc_project(path,opts),"../invalid"),1);
    tc_fields(bad,"{\"ok\":false,\"status\":\"blocked\"}");
    ft_str_has(j_string(j_get(bad,"crealityPrint"),"error"),"Invalid filament preset","filament must be a preset name");
    return 0;
}

fn test_creality_print_flatpak_dry_run_when_enabled() {
    if !m_eq(ft_getenv("PUPPYCAD_TEST_CREALITY"),"1") {ft_skip("set PUPPYCAD_TEST_CREALITY=1 with the K1 Max profile selected");return 0;}
    let path=tc_fixture("assembly.pcad");
    let result=tc_output(tc_project(path,"slice --part Arm --check-creality --orientation y --walls 3 --infill 20 --layer-height 0.25"),0);
    let check=j_get(result,"crealityPrint");tc_fields(check,"{\"ok\":true,\"supports\":false,\"supportMode\":\"off\",\"layers\":160}");
    ft_str_has(j_string(check,"machine"),"K1 Max","real machine preset");
    ft_require(tc_num(j_get(check,"filamentMm"))>0,"reported filament length");
    ft_require(tc_num(j_get(check,"filamentGrams"))>0 && m_len(j_string(check,"estimatedTime"))>0,"material and duration");
    result=tc_output(tc_project(tc_fixture("face-sketch.pcad"),"slice --check-creality --supports --bed-only"),0);
    tc_fields(j_get(result,"crealityPrint"),"{\"ok\":true,\"supports\":true,\"supportMode\":\"bed-only\",\"supportPaths\":true}");
    return 0;
}
