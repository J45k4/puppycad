// Exercise the real on-disk interchange paths, including Git's temp files.
import "support/cli.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn ir_dump(path) {return ft_proc_stdout(tc_run(ft_vec_push(tc_cmd("--dump"),path),0));}
fn ir_cycle(source) {
    let ir=tc_convert("--ir",source,tc_path("design.pcad.ir"));
    let binary=tc_convert("--pack",ir,tc_path("design.pcad"));
    let first=tc_convert("--pack",source,tc_path("direct.pcad"));
    ft_ok(tc_files_same(first,binary),"identical IR01 and container after the text round trip");
    ft_str_eq(ir_dump(ir),ir_dump(source),"document ordering and numeric tokens");
    let reprinted=tc_convert("--unpack",binary,tc_path("unpacked.pcad.ir"));
    ft_ok(tc_files_same(ir,reprinted),"canonical text, byte for byte");
    let stdout=ft_proc_stdout(tc_run(ft_vec_push(tc_cmd("--ir"),binary),0));
    ft_str_eq(stdout,tc_read(ir),"Git textconv output has no CLI chatter");
    return ir;
}

fn test_ir_native_studio_and_step() {
    let ir=ir_cycle(tc_arm);
    ft_ok(tc_files_same(ir,"examples/arm.pcad.ir"),"arm example stays current");
    ft_str_has(tc_read(ir),"id \"mate-elbow\" {","named block");
    tc_fields(tc_output(tc_project(ir,"status"),0),"{\"binary\":false,\"format\":\"pcad-ir\"}");
    tc_fields(tc_output(ft_vec_push(tc_project(ir,"check-requirements"),tc_spec),0),"{\"passed\":true}");
    tc_expect(tc_load(tc_convert("--roundtrip",ir,tc_path("arm.json"))),tc_load(tc_arm),"text to JSON");
    ft_ok(tc_files_same(ir,tc_convert("--roundtrip",tc_arm,tc_path("arm.pcad.ir"))),"JSON to text");
    ir_cycle("tests/fixtures/sensor-unit.pcad");
    let step=ft_path_join(ft_getenv("FLEXSCRIPT_LIB"),"cad/tests/fixtures/step-bracket.step");
    let imported=tc_convert("--import-step",step,tc_path("bracket.pcad.ir"));
    ft_str_starts(tc_read(imported),"pcad-ir 1 {\n","STEP import chooses text by extension");
    ir_cycle(imported);
    return 0;
}

fn test_ir_literal_types_and_unknown_fields() {
    let source=tc_write(tc_path("extensions.json"),
        "{\"version\":4,\"items\":[],\"extension key\":{\"\":null,\"yes\":true,\"no\":false,\"µ\":\"Ä\\n\\\"\\\\\\t\",\"name\":\"# { [ ] }\",\"odd\\\"name\":-12.345600E+08,\"big\":9223372036854775808,\"empty\":{}},\"array\":[null,\"\",-1,2.50,3,{},[],{\"id\":2,\"name\":\"Example\"},{\"name\":\"L Ø\"}],\"triangles\":[0,1,2,3,4,5,6,7,8,9,10,11,12,13,14]}");
    let ir=ir_cycle(source);
    ft_str_has(tc_read(ir),"    0 1 2\n    3 4 5\n","one face per line");
    ft_str_has(tc_read(ir),"\"odd\\\"name\" = -12.345600E+08","quoted key and decimal precision");
    let temp=tc_write(tc_path("git-blob"),m_cat("\r\n ",tc_read(ir)));
    ft_str_eq(ir_dump(temp),ir_dump(source),"content sniffing without a suffix");
    let crlf=tc_write(tc_path("future.pcad.ir"),"pcad-ir 1 {\r\n\tversion = 9\r\n\r\n items = []\r\n}\r\n");
    ft_str_eq(ir_dump(crlf),"{\"version\":9,\"items\":[]}\n","CRLF and blank lines");
    ft_ok(tc_files_same(crlf,tc_convert("--roundtrip",crlf,tc_path("protected.pcad.ir"))),"read-only roundtrip preserves source bytes");
    return 0;
}

fn test_ir_independent_edits_merge_and_rebuild() {
    let base=tc_convert("--ir",tc_arm,tc_path("base.pcad.ir"));
    let text=tc_read(base);
    let left=tc_write(tc_path("left.pcad.ir"),tc_substitute(text,"homeDeg = 30","homeDeg = 5"));
    let right=tc_write(tc_path("right.pcad.ir"),tc_substitute(text,"name = \"Base block\"","name = \"Mounting block\""));
    let args=tc_args(ft_vec_new(),"git merge-file -p");
    ft_vec_push(args,left);ft_vec_push(args,base);ft_vec_push(args,right);
    let merged=tc_write(tc_path("merged.pcad.ir"),ft_proc_stdout(tc_run(args,0)));
    ft_str_eq(tc_read(merged),tc_substitute(tc_read(right),"homeDeg = 30","homeDeg = 5"),"only two lines changed");
    let packed=tc_convert("--pack",merged,tc_path("merged.pcad"));
    ft_ok(tc_files_same(merged,tc_convert("--ir",packed,tc_path("rebuilt.pcad.ir"))),"no reflow after merge");
    let after=tc_json(ir_dump(packed));
    tc_fields(tc_get(after,"items/2/data/actuators/0"),"{\"homeDeg\":5}");
    ft_str_has(j_encode(after),"Mounting block","second edit survived");
    return 0;
}

fn test_ir_set_doc_uses_destination_format() {
    let ir=tc_convert("--ir",tc_arm,tc_path("active.pcad.ir"));
    let binary=tc_convert("--pack","tests/fixtures/sensor-unit.pcad",tc_path("sensor.pcad"));
    tc_output(ft_vec_push(tc_project(ir,"set-doc"),binary),0);
    ft_str_starts(tc_read(ir),"pcad-ir 1 {\n","IR destination stays text");
    ft_str_eq(ir_dump(ir),ir_dump(binary),"set from binary source");
    let json=tc_write(tc_path("destination.json"),tc_read(tc_arm));
    tc_output(ft_vec_push(tc_project(json,"set-doc"),ir),0);
    ft_str_starts(tc_read(json),"{","JSON destination stays JSON");
    tc_output(ft_vec_push(tc_project(binary,"set-doc"),"examples/arm.pcad.ir"),0);
    ft_bytes_eq(tc_read(binary),"PCAD",4,"binary destination stays binary");
    ft_str_eq(ir_dump(binary),ir_dump(tc_arm),"set from text IR");
    return 0;
}

fn ir_reject(path,reason) {
    let out=tc_write(tc_path("existing.pcad"),"original");
    let r=tc_run(tc_pair("--pack",path,out),1);
    ft_str_has(ft_proc_stderr(r),reason,"line diagnostic");
    tc_unchanged(out,"original",8);
    return 0;
}
fn ir_invalid(text,line) {
    return ir_reject(tc_write(tc_path("broken.pcad.ir"),text),m_cat("PCAD text IR line ",m_int(line)));
}
fn test_ir_errors_include_lines_and_preserve_destinations() {
    ir_invalid("pcad-ir 2 {\n}\n",1);
    ir_invalid("pcad-ir 1 {\n  version = 4\n  \"version\" = 5\n}\n",3);
    ir_invalid("pcad-ir 1 {\n  items = [\n    id \"a\" {\n      id = \"b\"\n    }\n  ]\n}\n",4);
    ir_invalid("pcad-ir 1 {\n<<<<<<< HEAD\n}\n",2);
    ir_reject(tc_write(tc_path("merge.pcad.ir"),"pcad-ir 1 {\n  =======\n}\n"),"Unresolved Git merge conflict");
    ir_invalid("pcad-ir 1 {\n  items = [\n    name 2. {\n  ]\n}\n",3);
    ir_invalid("pcad-ir 1 {\n  items = [\n    1-2\n  ]\n}\n",3);
    ir_invalid("pcad-ir 1 {\n  x = \"a\" garbage\n}\n",2);
    ir_invalid("pcad-ir 1 {\n  x = [\n  }\n}\n",3);
    ir_invalid("pcad-ir 1 {\n  a = [\n",3);
    ir_invalid("pcad-ir 1 {\n}\n}\n",3);
    let nested=m_buffer();m_text(nested,"pcad-ir 1 {\n");let i=0;
    while i<34 {m_text(nested,"a = {\n");i=i+1;}
    ir_invalid(m_data(nested),34);
    let path=tc_path("nul.pcad.ir");let data=m_cat("pcad-ir 1 {\n}\n","junk");store8(data+14,0);
    ft_require_eq(ft_write_file(path,data,18,384),0,"write NUL after closing brace");
    return ir_reject(path,"Unexpected NUL");
}

fn test_ir_large_assembly_and_saved_checkpoints() {
    let source=tc_opencar("OpenCar-EV1.pcad.ir");if !source {return 0;}
    let car=tc_convert("--pack",source,tc_path("original.pcad"));
    let ir=tc_convert("--ir",car,tc_path("OpenCar.pcad.ir"));
    ft_ok(tc_files_same(source,ir),"full assembly keeps its canonical text through binary conversion");
    ft_gt(tc_file_size(ir),8388608,"exercise the large text file path");
    ft_ok(tc_files_same(car,tc_convert("--pack",ir,tc_path("OpenCar.pcad"))),"lossless car with both checkpoint documents");
    let original=tc_read(ir);
    let apply=ft_vec_push(tc_project(ir,"apply"),"{\"op\":\"set_appearance\",\"target\":\"part-1\",\"material\":\"steel\"}");
    tc_fields(tc_output(apply,0),"{\"ok\":true,\"saved\":true}");
    let saved=tc_read(ir);
    ft_str_has(saved,"material = \"steel\"","part changed");
    ft_ok(m_eq(tc_after(saved,"  editHistory = {"),tc_after(original,"  editHistory = {")),"checkpoint block stays byte-identical across a material edit");
    return 0;
}

fn test_ir_unrelated_edits_keep_checkpoint_metadata_and_order() {
    let source=tc_load(tc_arm);
    let history=tc_json("{\"extension\":\"keep\",\"checkpoints\":[{\"id\":413,\"name\":\"Original\",\"domain\":2,\"author\":0,\"custom\":1.000}]}");
    j_add(tc_row(history,"checkpoints",0),"document",tc_copy(source));
    j_add(source,"editHistory",history);j_add(source,"afterHistory",j_text("last field"));
    let project=tc_convert("--ir",tc_write(tc_path("older.json"),j_encode(source)),tc_path("older.pcad.ir"));
    let before=tc_read(project);
    tc_fields(tc_output(tc_project(project,"status"),0),"{\"unsaved\":false}");
    let cmd=ft_vec_push(tc_project(project,"apply"),"{\"op\":\"set_appearance\",\"target\":\"Base\",\"material\":\"aluminum\"}");
    tc_fields(tc_output(cmd,0),"{\"saved\":true}");
    ft_str_eq(tc_after(tc_read(project),"  editHistory = {"),tc_after(before,"  editHistory = {"),"extension keys, IDs, field order and checkpoint contents");
    return 0;
}

// Deep arrays expand when printed, even with a small compact document.
fn ir_nested_source(n) {
    let b=m_buffer();m_text(b,"{\"rows\":");let i=0;
    while i<29 {m_text(b,"[");i=i+1;}
    while n>1 {m_text(b,"null,");n=n-1;}
    m_text(b,"null");
    while i {m_text(b,"]");i=i-1;}
    m_text(b,"}");return tc_write(tc_path("nested.json"),m_data(b));
}
fn test_ir_large_buffer_roundtrip_and_overflow_protection() {
    let source=ir_nested_source(270000);
    let ir=tc_convert("--ir",source,tc_path("large.pcad.ir"));
    ft_gt(tc_file_size(ir),16777216,"expanded text exceeds the normal arena allocation size");
    ft_ok(tc_files_same(source,tc_convert("--unpack",ir,tc_path("nested-again.json"))),"complete final row");
    let out=tc_write(tc_path("keep.pcad.ir"),"preserve");
    let fail=tc_run(tc_pair("--ir",ir_nested_source(530000),out),1);
    ft_str_has(ft_proc_stderr(fail),"32 MiB","bounded writer error");
    tc_unchanged(out,"preserve",8);
    return 0;
}

fn test_ir_compact_faceted_rows_keep_tokens_and_triangle_order() {
    // At depth 27, whitespace alone would nearly consume the 32 MiB file.
    // This is a serialization fixture, independent of solid evaluation.
    let b=m_buffer();m_text(b,"{\"rows\":");
    let i=0;while i<25 {m_text(b,"[");i=i+1;}
    let k=0;
    while k<68 {
        if k {m_text(b,",");}
        m_text(b,"{\"type\":\"faceted\",\"vertices\":[");
        let n=0;
        while n<3200 {
            if n {m_text(b,",");}
            m_text(b,"[-2,1.2300,0]");n=n+1;
        }
        m_text(b,"],\"triangles\":[");
        n=0;
        while n<3200 {
            if n {m_text(b,",");}
            m_text(b,"0,2,1,1,3,0");n=n+1;
        }
        m_text(b,"]}");k=k+1;
    }
    while i {m_text(b,"]");i=i-1;}
    m_text(b,"}");
    let source=tc_write(tc_path("mesh-rows.json"),m_data(b));
    let ir=tc_convert("--ir",source,tc_path("mesh-rows.pcad.ir"));
    ft_lt(tc_file_size(ir),8388608,"compact rows fit without raising the file limit");
    let text=tc_read(ir);
    ft_str_has(text,"\n  [-2,1.2300,0]\n","exact coordinate tokens");
    ft_str_has(text,"\n  0 2 1\n  1 3 0\n","one triangle per line");
    ft_ok(tc_files_same(source,tc_convert("--unpack",ir,tc_path("mesh-copy.json"))),"lossless mesh round trip");
    return 0;
}

// A string table just below 8 MiB + its IR01 node stream used to abort
// in the UI response writer before reaching the larger CAD file limit.
fn test_large_binary_pcad_string_table_roundtrip() {
    let path=tc_path("many-strings.json");
    let p=m_take(9000000);let n=1;store8(p,91);
    let i=0;
    while i<8192 {
        if i {store8(p+n,44);n=n+1;}
        store8(p+n,34);n=n+1;
        let s=m_int(i);let k=m_len(s);m_copy(p+n,s,k);n=n+k;
        while k<1021 {store8(p+n,97);n=n+1;k=k+1;}
        store8(p+n,34);n=n+1;i=i+1;
    }
    store8(p+n,93);store8(p+n+1,0);tc_write(path,p);
    let packed=tc_convert("--pack",path,tc_path("many-strings.pcad"));
    ft_gt(tc_file_size(packed),8388608,"IR01 payload exceeds eight MiB");
    ft_ok(tc_files_same(path,tc_convert("--unpack",packed,tc_path("again.json"))),"all string IDs and bytes restored");
    return 0;
}
