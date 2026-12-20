// Mass properties, volume integration, material library, overrides, BOM mass,
// center of gravity, weight distribution, product requirements, and UI check.
import "support/live.flex";

global mp_blank=0;

fn before_all() {
    live_setup("1280x800x24");
    mp_blank=tc_copy(live_doc());
    return 0;
}
fn after_all() {return live_cleanup();}

fn mp_reset(name,mat) {
    let req=j_object();
    j_add(req,"save",j_new(5,0));
    j_add(req,"document",tc_copy(mp_blank));
    live_ok(live_call("cad_set_doc",req));
    let rename=tc_json("{\"op\":\"rename\"}");
    cg_j_text(rename,"target",j_string(tc_row(mp_blank,"items",0),"id"));
    cg_j_text(rename,"name",name);
    live_ok(live_op(rename));
    if m_len(mat) {
        let app=tc_json("{\"op\":\"set_appearance\"}");
        cg_j_text(app,"target",name);cg_j_text(app,"material",mat);
        live_ok(live_op(app));
    }
    return 0;
}

fn mp_mass_of(doc) {
    let p=tc_write(tc_path("mass-case.pcad"),j_encode(doc));
    return tc_output(tc_project(p,"query --mass --bom"),0);
}

fn mp_check_req(path,spec,expected_exit) {
    let r=tc_input(tc_project(path,"check-requirements -"),j_encode(spec),expected_exit);
    ft_eq(j_value(j_get(r,"passed")),expected_exit==0,"mass req passed matches exit");
    return r;
}

fn test_mass_box_hole_and_multibody() {
    // 100x50x20 mm aluminum block (100,000 mm^3, 0.27 kg, CG [0, 0, 10]).
    mp_reset("Plate","aluminum");
    let ops=tc_json("[{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"BaseSk\"},{\"op\":\"add_rectangle\",\"sketch\":\"BaseSk\",\"cx\":0,\"cy\":0,\"width\":100,\"height\":50},{\"op\":\"extrude\",\"sketch\":\"BaseSk\",\"profile\":1,\"depth\":20,\"endCondition\":\"blind\",\"name\":\"Body\"}]");
    live_ok(live_ops(ops));
    let q=live_query("{\"include_mass\":true,\"include_bom\":true}");
    live_ok(q);
    let mp=j_get(q,"massProperties");
    tc_fields(mp,"{\"format\":\"puppycad-mass-1\",\"massComplete\":true,\"unknownMassQuantity\":0,\"unlocatedMassQuantity\":0,\"computedMassQuantity\":1,\"overrideMassQuantity\":0}");
    tc_near(j_get(mp,"totalVolumeMm3"),100000000000,1000000,"box volume mm3");
    tc_near(j_get(mp,"totalMassKg"),270000,100,"box mass kg");
    tc_near(tc_get(mp,"centerOfMassMm/0"),0,1000,"box cg x");
    tc_near(tc_get(mp,"centerOfMassMm/1"),0,1000,"box cg y");
    tc_near(tc_get(mp,"centerOfMassMm/2"),10000000,1000,"box cg z");

    // Cut an off-center 20x10 through-hole at cx=25, cy=0 (volume = 4,000 mm^3).
    // Remaining volume = 96,000 mm^3, mass = 0.2592 kg, CG x = (-4000*25)/96000 = -1.041667 mm.
    let cut=tc_json("[{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"CutSk\"},{\"op\":\"add_rectangle\",\"sketch\":\"CutSk\",\"cx\":25,\"cy\":0,\"width\":20,\"height\":10},{\"op\":\"extrude\",\"sketch\":\"CutSk\",\"profile\":1,\"depth\":20,\"operation\":\"cut\",\"name\":\"Hole\"}]");
    live_ok(live_ops(cut));
    let qcut=live_query("{\"include_mass\":true}");
    live_ok(qcut);
    let mpc=j_get(qcut,"massProperties");
    tc_near(j_get(mpc,"totalVolumeMm3"),96000000000,1000000,"hole subtracted volume mm3");
    tc_near(j_get(mpc,"totalMassKg"),259200,100,"hole subtracted mass kg");
    tc_near(tc_get(mpc,"centerOfMassMm/0"),-1041667,2000,"hole shifted cg x");
    tc_near(tc_get(mpc,"centerOfMassMm/1"),0,2000,"hole shifted cg y");
    tc_near(tc_get(mpc,"centerOfMassMm/2"),10000000,2000,"hole shifted cg z");

    // Multi-body unassembled part with massKg override must apply override ONCE, not per body.
    mp_reset("Pair","steel");
    let mb_ops=tc_json("[{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S1\"},{\"op\":\"add_rectangle\",\"sketch\":\"S1\",\"cx\":0,\"cy\":0,\"width\":20,\"height\":20},{\"op\":\"extrude\",\"sketch\":\"S1\",\"profile\":1,\"depth\":10,\"operation\":\"newBody\",\"name\":\"B1\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S2\"},{\"op\":\"add_rectangle\",\"sketch\":\"S2\",\"cx\":60,\"cy\":0,\"width\":20,\"height\":20},{\"op\":\"extrude\",\"sketch\":\"S2\",\"profile\":1,\"depth\":10,\"operation\":\"newBody\",\"name\":\"B2\"}]");
    live_ok(live_ops(mb_ops));
    let mb_q=j_get(live_query("{\"include_mass\":true}"),"massProperties");
    // 2 * (20*20*10) = 8000 mm^3; steel 7850 -> 0.0628 kg; CG x = 30
    tc_near(j_get(mb_q,"totalVolumeMm3"),8000000000,1000000,"multibody volume");
    tc_near(j_get(mb_q,"totalMassKg"),62800,100,"multibody steel mass");
    tc_near(tc_get(mb_q,"centerOfMassMm/0"),30000000,2000,"multibody cg x");
    live_ok(live_action("{\"op\":\"set_mass\",\"target\":\"Pair\",\"massKg\":1.5}"));
    let mb_ov=j_get(live_query("{\"include_mass\":true}"),"massProperties");
    tc_near(j_get(mb_ov,"totalMassKg"),1500000,100,"multibody override applied once");
    return 0;
}

fn test_mass_materials_and_scale() {
    // Verify built-in material library densities and preservation of non-preset names.
    mp_reset("Coupon","aluminum");
    live_ok(live_ops(tc_json("[{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S\"},{\"op\":\"add_rectangle\",\"sketch\":\"S\",\"cx\":0,\"cy\":0,\"width\":100,\"height\":100},{\"op\":\"extrude\",\"sketch\":\"S\",\"profile\":1,\"depth\":10,\"name\":\"E\"}]")));
    // Volume = 100,000 mm^3 = 0.0001 m^3, so massKg = density / 10000.
    let cases=tc_json("[[\"aluminum\",270000],[\"steel\",785000],[\"stainless steel\",800000],[\"TITANIUM\",450000],[\"glass\",250000],[\"polycarbonate\",120000],[\"abs\",104000],[\"pla\",124000],[\"FR-4\",185000],[\"Aluminum 6061\",270000],[\"aluminum 7075\",281000],[\"carbon fiber\",160000],[\"delrin\",141000],[\"ptfe\",220000]]");
    let c=pc_first(cases);
    while c {
        let mname=j_value(pc_first(c));let exp=j_value(load64(pc_first(c)+24));
        let op=tc_json("{\"op\":\"set_appearance\",\"target\":\"Coupon\"}");
        cg_j_text(op,"material",mname);
        live_ok(live_op(op));
        let mp=j_get(live_query("{\"include_mass\":true}"),"massProperties");
        tc_fields(mp,"{\"massComplete\":true}");
        tc_near(j_get(mp,"totalMassKg"),exp,100,mname);
        c=load64(c+24);
    }
    // Generic labels intentionally trigger unknown_material warnings.
    let unk=tc_json("[\"plastic\",\"default\",\"fabric\",\"metal\"]");
    let u=pc_first(unk);
    while u {
        let op=tc_json("{\"op\":\"set_mass\",\"target\":\"Coupon\"}");
        cg_j_text(op,"material",j_value(u));
        live_ok(live_op(op));
        let mp=j_get(live_query("{\"include_mass\":true}"),"massProperties");
        tc_fields(mp,"{\"massComplete\":false,\"totalMassKg\":null,\"unknownMassQuantity\":1}");
        ft_str_eq(j_string(tc_row(mp,"warnings",0),"code"),"unknown_material",j_value(u));
        u=load64(u+24);
    }
    // Test scaled [2,1,1] and mirrored [-1,1,1] occurrences in an assembly.
    live_ok(live_action("{\"op\":\"set_appearance\",\"target\":\"Coupon\",\"material\":\"aluminum\"}"));
    live_ok(live_ops(tc_json("[{\"op\":\"create_assembly\",\"name\":\"ScaleAsm\"},{\"op\":\"insert_occurrence\",\"part\":\"Coupon\",\"name\":\"Scaled2x\",\"translation\":[0,0,0],\"scale\":[2,1,1]},{\"op\":\"insert_occurrence\",\"part\":\"Coupon\",\"name\":\"MirrorX\",\"translation\":[300,0,0],\"scale\":[-1,1,1]}]")));
    let smp=j_get(live_query("{\"include_mass\":true,\"assembly\":\"ScaleAsm\"}"),"massProperties");
    tc_fields(smp,"{\"massComplete\":true,\"unknownMassQuantity\":0}");
    // 2x = 200,000 mm^3 (0.54 kg), mirror -1x = 100,000 mm^3 (0.27 kg) -> total 0.81 kg.
    tc_near(j_get(smp,"totalVolumeMm3"),300000000000,2000000,"scaled+mirrored volume");
    tc_near(j_get(smp,"totalMassKg"),810000,200,"scaled+mirrored mass");
    return 0;
}

fn test_mass_purchased_overrides_and_precedence() {
    mp_reset("BatteryMod","aluminum");
    let pid=j_string(tc_row(live_doc(),"items",0),"id");
    live_ok(live_ops(tc_json("[{\"op\":\"set_bom_meta\",\"target\":\"BatteryMod\",\"procurement\":\"purchased\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S\"},{\"op\":\"add_rectangle\",\"sketch\":\"S\",\"cx\":0,\"cy\":0,\"width\":100,\"height\":100},{\"op\":\"extrude\",\"sketch\":\"S\",\"profile\":1,\"depth\":100,\"name\":\"E\"},{\"op\":\"create_assembly\",\"name\":\"Pack\"},{\"op\":\"insert_occurrence\",\"part\":\"BatteryMod\",\"name\":\"ModA\",\"translation\":[0,0,0]},{\"op\":\"insert_occurrence\",\"part\":\"BatteryMod\",\"name\":\"ModB\",\"translation\":[200,0,0]}]")));
    // Purchased aluminum-marked part must NOT count casing material volume as mass.
    let p1=j_get(live_query("{\"include_mass\":true,\"assembly\":\"Pack\"}"),"massProperties");
    tc_fields(p1,"{\"massComplete\":false,\"totalMassKg\":null,\"unknownMassQuantity\":2}");
    ft_str_eq(j_string(tc_row(p1,"warnings",0),"code"),"purchased_unknown_mass","purchased rule");

    // Invalid massKg / densityKgM3 rejected by set_mass and set_bom_meta.
    let bad_ops=tc_json("[\"{\\\"op\\\":\\\"set_mass\\\",\\\"target\\\":\\\"BatteryMod\\\",\\\"massKg\\\":0}\",\"{\\\"op\\\":\\\"set_mass\\\",\\\"target\\\":\\\"BatteryMod\\\",\\\"massKg\\\":-2}\",\"{\\\"op\\\":\\\"set_bom_meta\\\",\\\"target\\\":\\\"BatteryMod\\\",\\\"densityKgM3\\\":\\\"bad\\\"}\"]");
    let bo=pc_first(bad_ops);
    while bo {
        let req=j_object();let arr=j_array();j_add(arr,0,tc_json(j_value(bo)));j_add(req,"ops",arr);
        let res=rpc_tool(live_client,"cad_apply",req);
        ft_ok(j_value(j_get(res,"isError")),m_cat("reject invalid: ",j_value(bo)));
        bo=load64(bo+24);
    }

    // Explicit densityKgM3 on purchased part resolves both units (1,000,000 mm^3 * 1800 / 1e9 = 1.8 kg each).
    live_ok(live_action("{\"op\":\"set_mass\",\"target\":\"BatteryMod\",\"densityKgM3\":1800}"));
    let p2=j_get(live_query("{\"include_mass\":true,\"assembly\":\"Pack\"}"),"massProperties");
    tc_fields(p2,"{\"massComplete\":true,\"unknownMassQuantity\":0,\"computedMassQuantity\":2,\"overrideMassQuantity\":0}");
    tc_near(j_get(p2,"totalMassKg"),3600000,100,"explicit density on purchased");

    // Linked custom BOM line overrides part density; massKg wins over densityKgM3.
    let add=tc_json("{\"op\":\"add_bom_item\",\"id\":\"bom-mod\",\"name\":\"Battery Module COTS\",\"quantity\":2,\"procurement\":\"purchased\",\"massKg\":10}");
    cg_j_text(add,"part_id",pid);
    live_ok(live_op(add));
    let p3=j_get(live_query("{\"include_mass\":true,\"assembly\":\"Pack\"}"),"massProperties");
    tc_fields(p3,"{\"massComplete\":true,\"overrideMassQuantity\":2}");
    tc_near(j_get(p3,"totalMassKg"),20000000,100,"custom BOM line massKg overrides part density");

    // Instance override wins over custom BOM line for ModB only (10 + 12.5 = 22.5 kg).
    live_ok(live_action("{\"op\":\"set_mass\",\"instance\":\"ModB\",\"massKg\":12.5}"));
    let p4=j_get(live_query("{\"include_mass\":true,\"assembly\":\"Pack\"}"),"massProperties");
    tc_near(j_get(p4,"totalMassKg"),22500000,100,"instance override wins");

    // Clearing instance override with null falls back to custom BOM line (20 kg).
    live_ok(live_action("{\"op\":\"set_mass\",\"instance\":\"ModB\",\"massKg\":null}"));
    let p5=j_get(live_query("{\"include_mass\":true,\"assembly\":\"Pack\"}"),"massProperties");
    tc_near(j_get(p5,"totalMassKg"),20000000,100,"null clears instance override");

    // Clearing custom BOM line massKg falls back to part density (3.6 kg).
    live_ok(live_action("{\"op\":\"set_bom_meta\",\"target\":\"bom-mod\",\"massKg\":null}"));
    let p6=j_get(live_query("{\"include_mass\":true,\"assembly\":\"Pack\"}"),"massProperties");
    tc_near(j_get(p6,"totalMassKg"),3600000,100,"null clears bom line override");
    return 0;
}

fn test_mass_cg_distribution_and_unlocated() {
    // Two 100x100x100 mm aluminum cubes (2.7 kg each) placed at X=0 and X=1000,
    // with one overridden to 8.1 kg -> total 10.8 kg, CG X = (0*2.7 + 1000*8.1)/10.8 = 750 mm.
    mp_reset("Cube","aluminum");
    live_ok(live_ops(tc_json("[{\"op\":\"set_bom_meta\",\"target\":\"Cube\",\"category\":\"Frame\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S\"},{\"op\":\"add_rectangle\",\"sketch\":\"S\",\"cx\":0,\"cy\":0,\"width\":100,\"height\":100},{\"op\":\"extrude\",\"sketch\":\"S\",\"profile\":1,\"depth\":100,\"name\":\"E\"},{\"op\":\"create_assembly\",\"name\":\"Rig\"},{\"op\":\"insert_occurrence\",\"part\":\"Cube\",\"name\":\"Left\",\"translation\":[0,0,0]},{\"op\":\"insert_occurrence\",\"part\":\"Cube\",\"name\":\"Right\",\"translation\":[1000,0,0],\"massKg\":8.1}]")));
    let q=live_query("{\"include_mass\":true,\"assembly\":\"Rig\"}");
    let mp=j_get(q,"massProperties");
    tc_fields(mp,"{\"massComplete\":true,\"unlocatedMassQuantity\":0,\"computedMassQuantity\":1,\"overrideMassQuantity\":1}");
    tc_near(j_get(mp,"totalMassKg"),10800000,100,"total 10.8 kg");
    tc_near(tc_get(mp,"centerOfMassMm/0"),750000000,1000,"cg x 750 mm");
    tc_near(tc_get(mp,"centerOfMassMm/1"),0,1000,"cg y 0 mm");
    tc_near(tc_get(mp,"centerOfMassMm/2"),50000000,1000,"cg z 50 mm");
    // Bounds X: [-50, 1050] (span 1100 mm). CG fraction X = (750 - (-50))/1100 = 800/1100 = 0.727273.
    let bal=j_get(mp,"balance");
    tc_fields(bal,"{\"complete\":true}");
    tc_near(tc_get(bal,"cgFraction/0"),727273,200,"cgFraction x");
    tc_near(tc_get(bal,"spanBalancePercent/x/1"),72727273,500,"spanBalance pos x");
    tc_near(tc_get(bal,"spanBalancePercent/x/0"),27272727,500,"spanBalance neg x");
    tc_fields(tc_row(mp,"byKind",0),"{\"kind\":\"mechanical\",\"sharePercent\":100}");
    tc_fields(tc_row(mp,"byCategory",0),"{\"category\":\"Frame\",\"sharePercent\":100}");

    // Add an unmodeled custom BOM item with massKg -> massComplete stays true,
    // centerOfMassMm becomes null, locatedCenterOfMassMm stays [750, 0, 50].
    live_ok(live_action("{\"op\":\"add_bom_item\",\"name\":\"Glue Kit\",\"kind\":\"hardware\",\"category\":\"Consumable\",\"quantity\":1,\"massKg\":1.2}"));
    let q2=j_get(live_query("{\"include_mass\":true,\"assembly\":\"Rig\"}"),"massProperties");
    tc_fields(q2,"{\"massComplete\":true,\"unlocatedMassQuantity\":1,\"centerOfMassMm\":null}");
    tc_near(j_get(q2,"totalMassKg"),12000000,100,"total with unmodeled item 12.0 kg");
    tc_near(j_get(q2,"locatedMassKg"),10800000,100,"located mass 10.8 kg");
    tc_near(tc_get(q2,"locatedCenterOfMassMm/0"),750000000,1000,"located cg x preserved");
    ft_eq(cg_j_count(j_get(q2,"byKind")),2,"two kinds in distribution");
    tc_near(j_get(tc_row(q2,"byKind",0),"sharePercent"),90000000,500,"mechanical share 90%");
    tc_near(j_get(tc_row(q2,"byKind",1),"sharePercent"),10000000,500,"hardware share 10%");
    return 0;
}

fn test_mass_mismatch_excluded_suppressed() {
    mp_reset("Pin","steel");
    let pid=j_string(tc_row(live_doc(),"items",0),"id");
    live_ok(live_ops(tc_json("[{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S\"},{\"op\":\"add_rectangle\",\"sketch\":\"S\",\"cx\":0,\"cy\":0,\"width\":10,\"height\":10},{\"op\":\"extrude\",\"sketch\":\"S\",\"profile\":1,\"depth\":10,\"name\":\"E\"},{\"op\":\"create_assembly\",\"name\":\"Asm\"},{\"op\":\"insert_occurrence\",\"part\":\"Pin\",\"name\":\"P1\",\"translation\":[0,0,0]},{\"op\":\"insert_occurrence\",\"part\":\"Pin\",\"name\":\"P2\",\"translation\":[20,0,0]},{\"op\":\"insert_occurrence\",\"part\":\"Pin\",\"name\":\"P3\",\"translation\":[40,0,0]}]")));
    // Mark P2 excluded and P3 suppressed, then add a mismatched custom BOM line for part-1 (qty 2 vs 1 installed).
    let doc=live_doc();
    let insts=tc_get(doc,"items/1/data/instances");
    cg_j_set(tc_named(insts,"P2"),"exclude_from_bom",j_new(5,1));
    cg_j_set(tc_named(insts,"P3"),"suppressed",j_new(5,1));
    let bom_line=tc_json("{\"id\":\"bom-pin\",\"name\":\"Pin Line\",\"kind\":\"mechanical\",\"quantity\":2,\"procurement\":\"manufactured\"}");
    cg_j_text(bom_line,"part_id",pid);
    let bom=tc_json("{\"currency\":\"USD\",\"items\":[]}");
    j_add(j_get(bom,"items"),0,bom_line);
    cg_j_set(doc,"bom",bom);
    let r=mp_mass_of(doc);
    let mp=j_get(r,"massProperties");
    tc_fields(mp,"{\"massComplete\":false,\"totalMassKg\":null,\"quantityMismatchCount\":1,\"excludedOccurrences\":1,\"suppressedOccurrences\":1}");
    ft_str_eq(j_string(tc_row(mp,"warnings",0),"code"),"quantity_mismatch","mismatch warning");
    return 0;
}

fn test_mass_exports_studio_and_roundtrip() {
    mp_reset("Block","aluminum");
    live_ok(live_ops(tc_json("[{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S\"},{\"op\":\"add_rectangle\",\"sketch\":\"S\",\"cx\":0,\"cy\":0,\"width\":100,\"height\":50},{\"op\":\"extrude\",\"sketch\":\"S\",\"profile\":1,\"depth\":20,\"name\":\"E\"},{\"op\":\"set_mass\",\"target\":\"Block\",\"densityKgM3\":2800,\"massKg\":0.5},{\"op\":\"save\"}]")));
    let csv=tc_path("mass.bom.csv");
    live_ok(live_export(csv,"export"));
    tc_file_has(csv,"unit_mass_kg,extended_mass_kg,mass_source,mass_warning");
    tc_file_has(csv,"0.500000,0.500000,override");
    let jsonp=tc_path("mass.bom.json");
    live_ok(live_export(jsonp,"export"));
    let bj=tc_load(jsonp);
    tc_fields(j_get(bj,"summary"),"{\"massComplete\":true}");
    tc_near(tc_get(bj,"summary/totalMassKg"),500000,100,"bom.json totalMassKg");

    // Roundtrip binary .pcad and text .pcad.ir preserve massKg and densityKgM3.
    let bin=tc_path("rt.pcad");
    let ir=tc_path("rt.pcad.ir");
    let unpacked=tc_path("rt-out.json");
    live_ok(live_export(bin,"pack"));
    tc_convert("--ir",bin,ir);
    tc_convert("--unpack",ir,unpacked);
    let rt_part=tc_row(tc_load(unpacked),"items",0);
    tc_near(j_get(rt_part,"massKg"),500000,10,"roundtrip massKg");
    tc_near(j_get(rt_part,"densityKgM3"),2800000000,10,"roundtrip densityKgM3");

    // Studio fixture mass query succeeds cleanly.
    let studio=tc_output(tc_project(tc_fixture("sensor-unit.pcad"),"query --mass"),0);
    live_ok(studio);
    ft_str_eq(j_string(j_get(studio,"massProperties"),"format"),"puppycad-mass-1","studio mass format");
    return 0;
}

fn test_mass_requirements_rules() {
    // Reject malformed mass rules (exit 2).
    let bad=tc_json("[\"{\\\"version\\\":1,\\\"assembly\\\":\\\"A\\\",\\\"rules\\\":[{\\\"id\\\":\\\"m\\\",\\\"type\\\":\\\"mass\\\",\\\"maxMassKg\\\":0}]}\",\"{\\\"version\\\":1,\\\"assembly\\\":\\\"A\\\",\\\"rules\\\":[{\\\"id\\\":\\\"m\\\",\\\"type\\\":\\\"mass\\\",\\\"minMassKg\\\":5,\\\"maxMassKg\\\":2}]}\",\"{\\\"version\\\":1,\\\"assembly\\\":\\\"A\\\",\\\"rules\\\":[{\\\"id\\\":\\\"m\\\",\\\"type\\\":\\\"mass\\\",\\\"centerOfMassBoundsMm\\\":{\\\"minMm\\\":[10,0,0],\\\"maxMm\\\":[0,0,0]}}]}\",\"{\\\"version\\\":1,\\\"assembly\\\":\\\"A\\\",\\\"rules\\\":[{\\\"id\\\":\\\"m\\\",\\\"type\\\":\\\"mass\\\",\\\"unknownKey\\\":1}]}\"]");
    let b=pc_first(bad);
    while b {
        let res=tc_input(tc_cmd("--validate-requirements -"),j_value(b),2);
        ft_str_eq(j_string(res,"status"),"invalid","invalid mass rule rejected");
        b=load64(b+24);
    }

    // Build an assembly with 1 kg known + 1 unknown purchased item.
    mp_reset("Known","aluminum");
    live_ok(live_ops(tc_json("[{\"op\":\"set_mass\",\"target\":\"Known\",\"massKg\":1.0},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S1\"},{\"op\":\"add_rectangle\",\"sketch\":\"S1\",\"cx\":0,\"cy\":0,\"width\":10,\"height\":10},{\"op\":\"extrude\",\"sketch\":\"S1\",\"profile\":1,\"depth\":10,\"name\":\"E1\"},{\"op\":\"create_part\",\"name\":\"Mystery\",\"material\":\"aluminum\"},{\"op\":\"set_bom_meta\",\"target\":\"Mystery\",\"procurement\":\"purchased\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S2\"},{\"op\":\"add_rectangle\",\"sketch\":\"S2\",\"cx\":0,\"cy\":0,\"width\":10,\"height\":10},{\"op\":\"extrude\",\"sketch\":\"S2\",\"profile\":1,\"depth\":10,\"name\":\"E2\"},{\"op\":\"create_assembly\",\"name\":\"Target\"},{\"op\":\"insert_occurrence\",\"part\":\"Known\",\"name\":\"K1\",\"translation\":[0,0,0]},{\"op\":\"insert_occurrence\",\"part\":\"Mystery\",\"name\":\"M1\",\"translation\":[200,0,0]},{\"op\":\"save\"}]")));
    let p=tc_path("req-mass.pcad");
    live_ok(live_export(p,"pack"));

    // Partial total (1.0 kg < 600 kg) must NEVER pass.
    let r_unk=mp_check_req(p,tc_json("{\"version\":1,\"assembly\":\"Target\",\"rules\":[{\"id\":\"w\",\"type\":\"mass\",\"maxMassKg\":600}]}"),1);
    ft_str_eq(j_string(tc_row(r_unk,"results",0),"code"),"unknown_mass","partial total fails unknown_mass");

    // Set Mystery to 4.0 kg -> total 5.0 kg, CG X = 160 mm.
    live_ok(live_action("{\"op\":\"set_mass\",\"target\":\"Mystery\",\"massKg\":4.0}"));
    live_ok(live_save());
    live_ok(live_export(p,"pack"));
    let r_hi=mp_check_req(p,tc_json("{\"version\":1,\"assembly\":\"Target\",\"rules\":[{\"id\":\"w\",\"type\":\"mass\",\"maxMassKg\":4.5}]}"),1);
    ft_str_eq(j_string(tc_row(r_hi,"results",0),"code"),"mass_exceeded","exceeds maxMassKg");
    let r_lo=mp_check_req(p,tc_json("{\"version\":1,\"assembly\":\"Target\",\"rules\":[{\"id\":\"w\",\"type\":\"mass\",\"minMassKg\":6.0}]}"),1);
    ft_str_eq(j_string(tc_row(r_lo,"results",0),"code"),"mass_below_minimum","below minMassKg");
    let r_cg=mp_check_req(p,tc_json("{\"version\":1,\"assembly\":\"Target\",\"rules\":[{\"id\":\"w\",\"type\":\"mass\",\"maxMassKg\":6.0,\"centerOfMassBoundsMm\":{\"minMm\":[-50,-50,-50],\"maxMm\":[100,50,50]}}]}"),1);
    ft_str_eq(j_string(tc_row(r_cg,"results",0),"code"),"center_of_mass_out_of_bounds","cg out of bounds");
    mp_check_req(p,tc_json("{\"version\":1,\"assembly\":\"Target\",\"rules\":[{\"id\":\"w\",\"type\":\"mass\",\"minMassKg\":4.5,\"maxMassKg\":5.5,\"requireLocated\":true,\"centerOfMassBoundsMm\":{\"minMm\":[150,-10,0],\"maxMm\":[170,10,10]}}]}"),0);

    // Adding an unmodeled item triggers unlocated_mass when requireLocated is true.
    live_ok(live_action("{\"op\":\"add_bom_item\",\"name\":\"Tape\",\"kind\":\"hardware\",\"quantity\":1,\"massKg\":0.2}"));
    live_ok(live_save());
    live_ok(live_export(p,"pack"));
    let r_unloc=mp_check_req(p,tc_json("{\"version\":1,\"assembly\":\"Target\",\"rules\":[{\"id\":\"w\",\"type\":\"mass\",\"maxMassKg\":6.0,\"requireLocated\":true}]}"),1);
    ft_str_eq(j_string(tc_row(r_unloc,"results",0),"code"),"unlocated_mass","unmodeled item fails requireLocated");
    return 0;
}

fn test_mass_bom_screenshot() {
    mp_reset("ChassisPlate","aluminum");
    live_ok(live_ops(tc_json("[{\"op\":\"set_bom_meta\",\"target\":\"ChassisPlate\",\"category\":\"Frame\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S1\"},{\"op\":\"add_rectangle\",\"sketch\":\"S1\",\"cx\":0,\"cy\":0,\"width\":400,\"height\":200},{\"op\":\"extrude\",\"sketch\":\"S1\",\"profile\":1,\"depth\":10,\"name\":\"E1\"},{\"op\":\"create_part\",\"name\":\"BatteryPack\",\"material\":\"aluminum\"},{\"op\":\"set_bom_meta\",\"target\":\"BatteryPack\",\"procurement\":\"purchased\",\"category\":\"Battery\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S2\"},{\"op\":\"add_rectangle\",\"sketch\":\"S2\",\"cx\":0,\"cy\":0,\"width\":200,\"height\":150},{\"op\":\"extrude\",\"sketch\":\"S2\",\"profile\":1,\"depth\":80,\"name\":\"E2\"},{\"op\":\"create_part\",\"name\":\"MotorUnit\",\"material\":\"steel\",\"massKg\":8.4},{\"op\":\"set_bom_meta\",\"target\":\"MotorUnit\",\"procurement\":\"purchased\",\"category\":\"Drivetrain\"},{\"op\":\"add_sketch\",\"plane\":\"Top\",\"name\":\"S3\"},{\"op\":\"add_rectangle\",\"sketch\":\"S3\",\"cx\":0,\"cy\":0,\"width\":120,\"height\":120},{\"op\":\"extrude\",\"sketch\":\"S3\",\"profile\":1,\"depth\":120,\"name\":\"E3\"},{\"op\":\"create_assembly\",\"name\":\"DemoEV\"},{\"op\":\"insert_occurrence\",\"part\":\"ChassisPlate\",\"name\":\"Plate1\",\"translation\":[0,0,0]},{\"op\":\"insert_occurrence\",\"part\":\"BatteryPack\",\"name\":\"Batt1\",\"translation\":[0,0,20]},{\"op\":\"insert_occurrence\",\"part\":\"MotorUnit\",\"name\":\"Motor1\",\"translation\":[140,0,20]},{\"op\":\"add_bom_item\",\"name\":\"M6 Bolt Kit\",\"kind\":\"hardware\",\"category\":\"Fastener\",\"quantity\":12,\"massKg\":0.015}]")));
    live_ok(live_action("{\"op\":\"open_bom\",\"open\":true,\"filter\":\"all\",\"select\":\"BatteryPack\"}"));
    tc_wait(150);
    live_capture(ft_path_abs("workdir/bom-mass-view.png"),"{}");
    live_ok(live_action("{\"op\":\"open_bom\",\"open\":true,\"filter\":\"all\",\"select\":\"ChassisPlate\"}"));
    tc_wait(100);
    live_capture(ft_path_abs("workdir/bom-mass-view-known.png"),"{}");
    live_action("{\"op\":\"open_bom\",\"open\":false}");
    return 0;
}

fn test_mass_opencar_smoke() {
    let car=tc_opencar("OpenCar-EV1.pcad.ir");if !car {return 0;}
    let q=tc_output(tc_project(car,"query --mass"),0);
    live_ok(q);
    let mp=j_get(q,"massProperties");
    tc_fields(mp,"{\"format\":\"puppycad-mass-1\",\"massComplete\":false,\"totalMassKg\":null,\"quantityMismatchCount\":0}");
    let lines=j_get(mp,"lines");
    let cross=tc_named(lines,"CrossmemberBeam");
    // BOM lines aggregate occurrences. Check unit mass on the physical
    // occurrence, including both the original and hollow Stage 5 member.
    tc_fields(cross,"{\"quantity\":6,\"massSource\":\"material\",\"densityKgM3\":2700}");
    let member=tc_named(j_get(mp,"occurrences"),"CrossmemberBeam");
    let unit=tc_num(j_get(member,"volumeMm3"))*2700/1000000000;
    ft_ok(cg_abs(unit-2489616)<5000 || cg_abs(unit-1595575)<5000,"solid or Stage 5 hollow crossmember");
    tc_near(j_get(member,"unitMassKg"),unit,2,"individual crossmember from material volume");
    tc_near(j_get(cross,"massKg"),unit*6,10000,"six installed crossmembers");
    tc_near(j_get(cross,"massKg"),tc_num(j_get(member,"massKg"))*6,6,"installed mass agrees with occurrence sum");
    let batt=tc_named(lines,"LFP_10S_Module_5kWh");
    tc_fields(batt,"{\"massSource\":\"unknown\",\"unknownMassQuantity\":12,\"massKg\":null}");
    ft_ok(tc_find(j_get(mp,"warnings"),"code","purchased_unknown_mass")!=0,"purchased battery warning");
    let r=mp_check_req(car,tc_json("{\"version\":1,\"assembly\":\"OpenCar EV-1 (60 kWh)\",\"rules\":[{\"id\":\"curb.weight\",\"type\":\"mass\",\"maxMassKg\":600}]}"),1);
    ft_str_eq(j_string(tc_row(r,"results",0),"code"),"unknown_mass","opencar 600kg fails unknown_mass");
    return 0;
}
