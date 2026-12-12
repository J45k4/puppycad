// Desktop-independent file, manufacturing and editing contracts.
import "support/geometry.flex";
import "cad/project-access.flex";
import "cad/sketch-dimension.flex";

fn before_all() {
    tc_setup();
    ft_setenv("DISPLAY","");ft_setenv("WAYLAND_DISPLAY","");ft_setenv("XAUTHORITY","");
    ft_setenv("LIBGL_ALWAYS_SOFTWARE","1");
    return 0;
}
fn after_all() {return tc_cleanup();}

fn test_project_roundtrip_v4_fixtures() {
    let solids=" assembly.pcad extrude-options.pcad extruded-rectangle.pcad face-sketch.pcad feature-tree.pcad revolve-loft-finish.pcad segmented-primitives.pcad segmented-slot.pcad ";
    let standalone=" legacy-flared-shell.pcad legacy-partbuilder.pcad sensor-unit.pcad ";
    let files=ft_dir_entries("tests/fixtures");let i=0;let exported=0;let inspected=0;
    while i<ft_vec_len(files) {
        let name=ft_vec_get(files,i);let token=ft_p_cat3(" ",name," ");
        if ft_p_ends(name,".pcad") && !ft_p_has(standalone,token) {
            let path=tc_fixture(name);
            let report=cad_project_inspect_source(tc_read(path));
            ft_require(report && !j_get(report,"readOnly"),m_cat("editable document ",name));
            inspected=inspected+1;
            let out=tc_convert("--roundtrip",path,tc_path("roundtrip.pcad"));
            tc_expect(tc_load(out),tc_load(path),name);
            let pkg=tc_path(m_cat(name,".3mf"));
            if ft_p_has(solids,token) {
                let bodies=j_get(geo_package(geo_export(out,pkg)),"bodies");
                let body=pc_first(bodies);
                ft_require(body,name);
                while body {ft_gt(j_integer(body,"volume"),0,name);body=load64(body+24);}
                exported=exported+1;
            }else {
                tc_run(tc_pair("--export",out,pkg),1);
                ft_ok(!ft_exists(pkg),m_cat("no solid ",name));
            }
        }
        i=i+1;
    }
    ft_eq(exported,8,"exported all solid fixtures");
    ft_ge(inspected,16,"inspected all editable files");
    return 0;
}

fn test_project_binary_container() {
    let doc=tc_load(tc_arm);let packed=tc_convert("--pack",tc_arm,tc_path("packed.pcad"));
    ft_bytes_eq(tc_read(packed),"PCAD",4,"binary signature");
    let info=ft_proc_stdout(tc_run(ft_vec_push(tc_cmd("--inspect"),packed),0));
    ft_str_has(info,"[META v1]","metadata chunk");ft_str_has(info,"[IR01 v1]","IR chunk");
    tc_expect(tc_load(tc_convert("--unpack",packed,tc_path("unpacked.json"))),doc,"unpack");
    let binary=tc_convert("--roundtrip",packed,tc_path("roundtrip-binary.pcad"));
    ft_bytes_eq(tc_read(binary),"PCAD",4,"preserve binary encoding");
    tc_expect(tc_document(binary),doc,"binary round trip");
    tc_expect(tc_load(tc_convert("--roundtrip",packed,tc_path("roundtrip.json"))),doc,"JSON conversion");
    return 0;
}

fn protected_source(doc) {
    let raw=ft_p_cat3("  ",j_encode(doc),"\r\n");
    let src=tc_write(tc_path("protected.pcad"),raw);
    let out=tc_convert("--roundtrip",src,tc_path("protected-out.pcad"));
    tc_unchanged(out,raw,m_len(raw));
    let before=m_take(144);let after=m_take(144);
    ft_require_eq(syscall(4,src,before,0,0,0,0),0,"stat before save");
    tc_convert("--roundtrip",src,src);
    ft_require_eq(syscall(4,src,after,0,0,0,0),0,"stat after save");
    ft_eq(load64(before+8),load64(after+8),"unchanged inode");
    ft_bytes_eq(before+88,after+88,16,"unchanged mtime");
    return 0;
}

fn bad_roundtrip(text,len) {
    let src=tc_path("invalid.pcad");let dest=tc_write(tc_path("out.pcad"),"original");
    ft_require_eq(ft_write_file(src,text,len,384),0,"write malformed input");
    tc_run(tc_pair("--roundtrip",src,dest),1);
    tc_unchanged(dest,"original",8);
    return 0;
}

fn test_project_protected_inputs() {
    let future=tc_load(tc_fixture("extruded-rectangle.pcad"));
    j_add(tc_get(future,"items/0/data/cad/nodes"),0,tc_json("{\"type\":\"futureSolid\",\"id\":\"future\"}"));
    protected_source(future);
    protected_source(tc_json("{\"version\":9,\"items\":[],\"payload\":\"exact\"}"));
    protected_source(cg_j_int(tc_load(tc_fixture("sensor-unit.pcad")),"schema_version",2));
    bad_roundtrip("{bad json}",10);
    let junk=m_slice("{\"version\":4,\"items\":[]} junk",29);store8(junk+24,0);
    bad_roundtrip(junk,29);
    bad_roundtrip("{\"unrelated\":true}",18);
    return 0;
}

fn test_project_studio_lid() {
    let sensor=tc_fixture("sensor-unit.pcad");
    let out=tc_convert("--roundtrip",sensor,tc_path("sensor.pcad"));
    tc_expect(tc_load(out),tc_load(sensor),"standalone sensor round trip");
    let dest=geo_export(out,tc_path("sensor.stl"));
    let files=ft_dir_entries(tc_dir);let i=0;let n=0;
    while i<ft_vec_len(files) {
        let file=ft_vec_get(files,i);
        if ft_p_starts(file,"sensor-") && ft_p_ends(file,".stl") {n=n+1;}
        i=i+1;
    }
    ft_eq(n,6,"one STL per occurrence");
    let lid=tc_path("sensor-Enclosure-lid.stl");
    let obj=geo_stl(lid);
    geo_bounds(obj,"[0,102,-1.414214,29.698494,13,44.112708]",10);
    geo_volume(obj,102*42*2*1000000,85680);
    tc_write(out,j_encode(cg_j_int(tc_load(sensor),"schema_version",2)));
    let before=tc_read(lid);let size=tc_file_size(lid);
    tc_run(tc_pair("--export",out,dest),1);
    tc_unchanged(lid,before,size);
    return 0;
}

fn named_part(name,volume) {
    let src=tc_fixture(name);
    geo_volume(geo_stl(geo_export(src,tc_path("part.stl"))),volume*1000000,1);
    ft_gt(cg_j_count(j_get(geo_package(geo_export(src,tc_path("part.3mf"))),"bodies")),0,name);
    return 0;
}

fn test_project_body_names_and_rollback() {
    named_part("extruded-rectangle.pcad",960000);
    named_part("extrude-options.pcad",816000);
    named_part("feature-tree.pcad",537500);
    let doc=tc_load(tc_fixture("feature-tree.pcad"));
    let data=tc_get(doc,"items/0/data");
    let nodes=tc_get(data,"cad/nodes");
    let part=tc_copy(pc_find(nodes,"native-extrude-1"));
    tc_update(part,"{\"id\":\"separate-body\",\"name\":\"Another extrusion\",\"depth\":20}");
    j_add(nodes,0,part);
    j_add(tc_get(data,"cad/rootNodeIds"),0,j_text("separate-body"));
    j_add(tc_get(data,"tree/orderedNodeIds"),0,j_text("separate-body"));
    let i=0;
    while i<2 {
        if i {tc_set(data,"tree/rollbackIndex",j_number(1));}
        let src=tc_write(tc_path("names.pcad"),j_encode(doc));
        let model=geo_package(geo_export(src,tc_path("names.3mf")));
        ft_eq(cg_j_count(j_get(model,"bodies")),2-i,"active bodies");
        let body=tc_row(model,"bodies",0);
        ft_gt(j_integer(body,"volume"),0,"first body");
        if i {ft_str_eq(j_string(body,"name"),"Extrusion 1","authored name before join");}
        else {
            ft_str_eq(j_string(body,"name"),"Body 1","first body after join");
            let second=tc_row(model,"bodies",1);
            ft_str_eq(j_string(second,"name"),"Body 2","second body after join");
            ft_gt(j_integer(second,"volume"),0,"second body");
        }
        i=i+1;
    }
    return 0;
}

fn test_project_fixed_rectangle_corners() {
    let mask=0;
    while mask<4 {
        let doc=cad_project_open(tc_read(tc_fixture("extruded-rectangle.pcad")));
        let nodes=tc_get(doc,"items/0/data/cad/nodes");
        let rect=tc_at(nodes,4);
        cg_j_set(tc_at(nodes,3),"relations",j_array());let relations=j_get(tc_at(nodes,3),"relations");
        let k=0;
        while k<2 {
            if mask&(1<<k) {
                let point=m_cat("p",m_int(k));
                let rule=tc_json("{\"type\":\"fixed\",\"anchor\":{}}");
                cg_j_text(rule,"id",m_cat("fix-",point));
                cg_j_text(j_get(rule,"anchor"),"entityId",j_string(rect,"id"));
                cg_j_text(j_get(rule,"anchor"),"point",point);
                j_add(rule,"position",tc_copy(j_get(rect,point)));j_add(relations,0,rule);
            }
            k=k+1;
        }
        let before=j_encode(doc);
        let result=cad_project_dimension(doc,j_string(rect,"id"),"width",j_number(161));
        if mask==3 {
            ft_ok(!result,"two fixed corners prevent width edit");
            ft_str_has(cg_error,"Both rectangle corners are fixed","rejection reason");
            ft_str_eq(j_encode(doc),before,"rejected edit preserved graph");
        }else {
            ft_require(result,"resize rectangle");
            let xmin=-80500000;if mask==1 {xmin=-80000000;}if mask==2 {xmin=-81000000;}
            let edited=tc_get(doc,"items/0/data/cad/nodes/4");
            ft_eq(tc_num(tc_get(edited,"p0/x")),xmin,"lower corner");
            ft_eq(tc_num(tc_get(edited,"p1/x")),xmin+161000000,"upper corner");
            let rows=tc_get(doc,"items/0/data/cad/nodes/3/relations");
            ft_eq(tc_num(j_get(tc_at(rows,cg_j_count(rows)-1),"value")),161000000,"driving width");
            let src=tc_write(tc_path("edited.json"),j_encode(doc));
            let body=geo_stl(geo_export(src,tc_path("width.stl")));
            ft_eq(geo_bound(body,0),xmin,"manufactured width minimum");
            ft_eq(geo_bound(body,1),xmin+161000000,"manufactured width maximum");
            ft_eq(geo_bound(body,2),-50000000,"y min");ft_eq(geo_bound(body,3),50000000,"y max");
            ft_eq(geo_bound(body,4),0,"z min");ft_eq(geo_bound(body,5),60000000,"z max");
            geo_volume(body,966000000000,1);
        }
        mask=mask+1;
    }
    return 0;
}

fn test_project_multiple_bodies_and_atomic_exports() {
    let doc=tc_load(tc_fixture("extruded-rectangle.pcad"));
    let nodes=tc_get(doc,"items/0/data/cad/nodes");
    let first=tc_at(nodes,5);
    let second=tc_update(tc_copy(first),"{\"id\":\"second-body\",\"depth\":8,\"name\":\"Block & two\"}");
    j_add(nodes,0,second);
    cg_j_text(first,"name","Block <one>");
    let title="Plate \"wide\" & β";cg_j_text(tc_row(doc,"items",0),"name",title);
    let src=tc_write(tc_path("two.json"),j_encode(doc));
    let dest=geo_export(src,tc_path("two.3MF"));let pkg=geo_package(dest);
    ft_str_eq(j_string(pkg,"title"),title,"escaped title");
    ft_eq(cg_j_count(j_get(pkg,"bodies")),2,"two solids");
    let a=tc_row(pkg,"bodies",0);let b=tc_row(pkg,"bodies",1);
    ft_str_eq(j_string(a,"name"),"Block <one>","escaped angle brackets");
    ft_str_eq(j_string(b,"name"),"Block & two","escaped ampersand");
    geo_bounds(a,"[-80,80,-50,50,0,60]",0);geo_volume(a,960000000000,1);
    geo_bounds(b,"[-80,80,-50,50,0,8]",0);geo_volume(b,128000000000,1);
    let step=tc_read(geo_export(src,tc_path("two.step")));
    ft_eq(tc_count(step,"=PRODUCT("),1,"one STEP product");ft_eq(tc_count(step,"=FACETED_BREP("),2,"two BReps");
    ft_str_has(step,"Plate \"wide\" &","part name");ft_str_has(step,"Block <one>","first solid");ft_str_has(step,"Block & two","second solid");
    let size=tc_file_size(dest);let before=tc_read(dest);
    geo_export(src,dest);tc_unchanged(dest,before,size);
    tc_run(tc_pair("--export",tc_fixture("splines.pcad"),dest),1);tc_unchanged(dest,before,size);
    let stl=geo_export(src,tc_path("body.stl"));let extra=tc_path("body-2.stl");
    geo_volume(geo_stl(stl),960000000000,1);geo_volume(geo_stl(extra),128000000000,1);
    ft_require_eq(syscall(87,extra,0,0,0,0,0),0,"replace second destination with directory");
    ft_require_eq(syscall(83,extra,448,0,0,0,0),0,"make blocked destination");
    before=tc_read(stl);size=tc_file_size(stl);cg_j_int(first,"depth",7);tc_write(src,j_encode(doc));
    tc_run(tc_pair("--export",src,stl),1);tc_unchanged(stl,before,size);
    ft_ok(ft_isdir(extra),"blocked second file preserved");
    tc_run(tc_pair("--export",tc_fixture("splines.pcad"),stl),1);tc_unchanged(stl,before,size);
    return 0;
}

fn offline_view(path,overlay) {
    let png=tc_path("offline.png");
    let args=ft_vec_push(tc_project(path,"render"),png);
    if overlay {ft_vec_push(args,"--mrc-overlay");}
    let meta=tc_output(tc_args(args,"--yaw 35 --pitch 22 --width 320 --height 200"),0);
    ft_ok(j_value(j_get(meta,"ok")),"headless EGL render");
    ft_eq(j_integer(meta,"width"),320,"output width");ft_eq(j_integer(meta,"height"),200,"output height");
    ft_gt(tc_file_size(png),1000,"PNG data");
    let header=tc_read(png);
    ft_eq(load64(header),0x0a1a0a0d474e5089,"PNG signature");
    return 0;
}

fn test_project_offline_edits_and_floating_parts() {
    let path=tc_convert("--pack",tc_arm,tc_path("cli.pcad"));
    let status=tc_output(tc_project(path,"status"),0);
    ft_ok(j_value(j_get(status,"ok")) && j_value(j_get(status,"binary")),"binary file recognized");
    ft_ok(j_get(tc_output(tc_project(path,"inspect"),0),"document"),"inspection");
    ft_ok(j_get(tc_output(tc_project(path,"query --bom"),0),"bom"),"BOM query");
    let apply=tc_output(ft_vec_push(tc_project(path,"apply"),tc_read(tc_fixture("project/create-part.json"))),0);
    ft_eq(j_integer(apply,"applied"),4,"four edits");ft_ok(j_value(j_get(apply,"saved")),"edits saved");
    let saved=tc_output(tc_project(path,"inspect"),0);
    ft_ok(tc_find(tc_get(saved,"document/items"),"name","CliTestBlock"),"new part persisted");
    offline_view(path,0);
    tc_run(ft_vec_push(tc_project(path,"apply"),tc_read(tc_fixture("project/floating.json"))),0);
    let report=j_get(tc_output(tc_project(path,"query --mrc"),0),"mrc");
    ft_eq(j_integer(report,"floatingCount"),1,"only the detached part floats");
    let issue=tc_row(report,"floating",0);
    ft_str_eq(j_string(issue,"instance"),"Floater","floating occurrence");
    ft_lt(cg_abs(tc_num(j_get(issue,"gapMm"))-25000000),200000,"25 mm air gap");
    ft_ok(tc_find(j_get(report,"issues"),"code","floating_part"),"floating issue");
    offline_view(path,1);
    let fix="[{\"op\":\"move_occurrence\",\"assembly\":\"MrcFloatAsm\",\"instance\":\"Floater\",\"translation\":[0,0,20]},{\"op\":\"add_mate\",\"assembly\":\"MrcFloatAsm\",\"name\":\"MateFloatSeated\",\"type\":\"fasten\",\"a\":{\"instance\":\"Base\",\"position\":[0,0,20]},\"b\":{\"instance\":\"Floater\",\"position\":[0,0,0]}}]";
    tc_run(ft_vec_push(tc_project(path,"apply"),fix),0);
    report=j_get(tc_output(tc_project(path,"query --mrc"),0),"mrc");
    tc_fields(report,"{\"floatingCount\":0,\"collisionCount\":0}");
    ft_str_eq(j_string(report,"status"),"passed","mechanical checks after repair");
    return 0;
}
