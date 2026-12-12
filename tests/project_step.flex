import "support/geometry.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn step_fixture(name) {
    return ft_path_join(ft_getenv("FLEXSCRIPT_LIB"),m_cat("cad/tests/fixtures/",name));
}

fn step_digest(path) {
    let args=ft_vec_push(ft_vec_push(ft_vec_new(),"sha256sum"),path);
    return tc_before(ft_proc_stdout(tc_run(args,0))," ");
}

fn step_import_args(src,dest,assembly) {
    let args=tc_pair("--import-step",src,dest);
    if assembly {ft_vec_push(args,"--assembly");}
    return args;
}

fn step_compare(name,assembly) {
    let src=step_fixture(m_cat(name,".step"));
    let expected=tc_load(step_fixture(m_cat(name,".pcad")));
    let drawing=tc_path(m_cat(name,".json"));let binary=tc_path(m_cat(name,".pcad"));
    tc_run(step_import_args(src,drawing,assembly),0);
    tc_run(step_import_args(src,binary,assembly),0);
    ft_bytes_eq(tc_read(binary),"PCAD",4,"binary STEP import");
    tc_expect(tc_document(binary),expected,"binary STEP parity");
    tc_expect(tc_load(drawing),expected,"STEP document parity");
    let before=tc_read(drawing);
    tc_run(step_import_args(src,drawing,assembly),1);
    tc_unchanged(drawing,before,m_len(before));
    return binary;
}

fn step_reject(original,old,replacement,reason,assembly) {
    let bad=tc_write(tc_path("invalid.step"),tc_substitute(original,old,replacement));
    let out=tc_path("rejected.pcad");
    let res=tc_run(step_import_args(bad,out,assembly),1);
    ft_str_has(ft_proc_stderr(res),reason,"STEP diagnostic");
    ft_ok(!ft_exists(out),"no partial drawing");
    return 0;
}

fn test_step_bracket() {
    let source=step_fixture("step-bracket.step");
    let bodies=tc_output(ft_vec_push(tc_cmd("--step-bodies"),source),0);
    tc_expect(bodies,tc_json("[{\"id\":900001,\"name\":\"Puppy's L Ø\"}]"),"body identities");
    let path=step_compare("step-bracket",0);
    ft_str_eq(j_value(tc_get(tc_document(path),"nodes/0/import/sha256")),step_digest(source),"original STEP digest");
    let body=geo_stl(geo_export(path,tc_path("bracket.stl")));
    geo_bounds(body,"[0,20,0,20,0,5]",0);geo_volume(body,1500000000,0);
    let list=j_array();j_add(list,0,body);
    geo_step_check(geo_export(path,tc_path("reexported.step")),list,1);
    return 0;
}

fn test_step_rejects_broken_brep() {
    let text=tc_read(step_fixture("step-bracket.step"));
    step_reject(text,".CENTI.",".KILO.","unit",0);
    step_reject(text,"#132=FACETED_BREP_SHAPE_REPRESENTATION","#132=UNRELATED_REPRESENTATION","context",0);
    step_reject(text,"#21,#20,#19,#18,#17,#16","#16,#17,#18,#19,#20,#21","winding",0);
    step_reject(text,"#15,#14,#13,#12,#11,#10","#15,#14,#13,#12,#11,#15","repeats",0);
    step_reject(text,"#104=FACE_OUTER_BOUND('',#103,.F.);","#104=FACE_OUTER_BOUND('',#103,.U.);","orientation",0);
    step_reject(text,"#102,#105,#108","#102,#102,#108","distinct",0);
    step_reject(text,"#132=FACETED_BREP_SHAPE_REPRESENTATION","#1=FACETED_BREP_SHAPE_REPRESENTATION","Duplicate",0);
    step_reject(text,"END-ISO-10303-21;","END-ISO-10303-21; garbage","Unexpected",0);
    return 0;
}

fn test_step_assembly_occurrence_ids() {
    let path=step_compare("step-mounts",1);
    let pkg=geo_package(geo_export(path,tc_path("mounts.3mf")));
    let bodies=j_get(pkg,"bodies");
    ft_eq(cg_j_count(bodies),2,"two solid mounts");
    geo_bounds(tc_at(bodies,0),"[0,20,0,20,0,5]",0);geo_volume(tc_at(bodies,0),1500000000,1000);
    geo_bounds(tc_at(bodies,1),"[60,80,30,50,5,10]",0);geo_volume(tc_at(bodies,1),1500000000,1000);
    geo_step_check(geo_export(path,tc_path("mounts.step")),bodies,1);
    let original=tc_read(step_fixture("step-mounts.step"));
    let text=tc_substitute(original,"('right','right mount'","('left','right mount'");
    text=tc_substitute(text,"('bracket','L bracket'","('world','L bracket'");
    let renamed=tc_write(tc_path("duplicate.step"),text);let out=tc_path("duplicate.pcad");
    tc_run(step_import_args(renamed,out,1),0);
    ft_bytes_eq(tc_read(out),"PCAD",4,"binary duplicate import");
    let doc=tc_document(out);
    ft_str_eq(j_value(tc_get(doc,"parts/0/id")),"step-part-302","renamed part");
    let items=tc_get(doc,"assembly/instances");
    ft_str_eq(j_string(tc_at(items,0),"id"),"left","first occurrence id");
    ft_str_eq(j_string(tc_at(items,1),"id"),"step-occurrence-420","unique fallback id");
    ft_str_eq(j_string(tc_at(items,1),"step_id"),"left","retain source id");
    ft_str_eq(j_string(tc_at(items,0),"assembly"),"mount","left subassembly");
    ft_str_eq(j_string(tc_at(items,1),"assembly"),"mount","right subassembly");
    step_reject(original,"#403,#401);","#403,#401);\n#900101=CONTEXT_DEPENDENT_SHAPE_REPRESENTATION(#403,#401);","Ambiguous",1);
    step_reject(original,"#402=ITEM_DEFINED_TRANSFORMATION('','',#202,#200)","#402=ITEM_DEFINED_TRANSFORMATION('','',#204,#200)","belong",1);
    step_reject(original,"(6.,3.,.5)","(600.,3.,.5)","5000 mm",1);
    step_reject(original,"#312,#302,$","#312,#322,$","cycle",1);
    return 0;
}

fn test_step_frozen_sensor_entities() {
    let doc=tc_load(tc_fixture("sensor-unit.pcad"));
    cg_j_text(j_get(doc,"assembly"),"name","Sensor unit assembly");
    let path=tc_write(tc_path("sensor.json"),j_encode(doc));
    let step=geo_export(path,tc_path("design.STEP"));
    let baseline=tc_read(step);
    ft_str_starts(baseline,"ISO-10303-21;","STEP header");
    ft_ok(ft_p_ends(baseline,"END-ISO-10303-21;\n"),"STEP footer");
    ft_eq(tc_count(baseline,"=FACETED_BREP("),5,"five definitions");
    ft_eq(tc_count(baseline,"=NEXT_ASSEMBLY_USAGE_OCCURRENCE("),6,"six occurrences");
    ft_str_has(baseline,"SI_UNIT(.MILLI.,.METRE.)","mm units");
    ft_ok(!ft_p_has(baseline,"Frozen source"),"native header");
    let entities=tc_write(tc_path("entities"),tc_after(baseline,"\nDATA;\n"));
    ft_str_eq(step_digest(entities),"11888f0916f929892a84bd488cccf77b622242e7acc1b295856ebe5db2884790","Biscuit ea4670d AP214 geometry");
    geo_export(path,step);tc_unchanged(step,baseline,m_len(baseline));
    let base=pc_find(j_get(doc,"parts"),"base");
    j_add(j_get(doc,"nodes"),0,tc_json("{\"id\":\"void\",\"type\":\"box\",\"size\":[1,1,1],\"position\":[50,20,0.5]}"));
    let cut=tc_json("{\"id\":\"void-cut\",\"type\":\"subtract\",\"b\":\"void\"}");
    cg_j_text(cut,"a",j_string(base,"node"));j_add(j_get(doc,"nodes"),0,cut);cg_j_text(base,"node","void-cut");
    tc_write(path,j_encode(doc));
    let r=tc_run(tc_pair("--export",path,step),1);
    ft_str_has(ft_proc_stderr(r),"void shell","disconnected shell rejected");
    tc_unchanged(step,baseline,m_len(baseline));
    return 0;
}

fn step_arm(path,dest) {
    let args=tc_pair("--export",path,dest);
    ft_vec_push(args,"--assembly");ft_vec_push(args,"Arm assembly");tc_run(args,0);
    return dest;
}

fn test_step_scaled_instance() {
    let doc=tc_load(tc_arm);let data=tc_data(doc);let link=tc_row(data,"instances",2);
    cg_j_text(link,"name","Link's Käpälä");
    let path=tc_path("arm.json");let dest=tc_path("arm.StP");let scaled=0;
    while scaled<2 {
        if scaled {
            cg_j_set(data,"mates",j_array());cg_j_set(data,"actuators",j_array());
            tc_set(link,"transform/scale",tc_json("{\"x\":-2,\"y\":1,\"z\":1}"));
        }
        tc_write(path,j_encode(doc));let text=tc_read(step_arm(path,dest));
        ft_eq(tc_count(text,"=FACETED_BREP("),2+scaled,"nonuniform scale creates its own local definition");
        ft_eq(tc_count(text,"=NEXT_ASSEMBLY_USAGE_OCCURRENCE("),3,"three occurrence placements");
        ft_str_has(text,"Link''s K","STEP apostrophe escaping");ft_str_has(text,"00E4","STEP Unicode escape");
        scaled=scaled+1;
    }
    let bodies=j_get(geo_package(step_arm(path,tc_path("scaled.3mf"))),"bodies");
    ft_eq(cg_j_count(bodies),3,"three solids");
    geo_step_check(dest,bodies,0);
    return 0;
}
