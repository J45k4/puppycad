import "support/server.flex";

fn before_all() {return tc_setup();}
fn after_all() {return web_cleanup();}

fn test_static_assets_spa_and_wasm() {
    web_start(tc_path("static.flexdb"),0);
    ft_str_has(web_text(web_get("/",200)),"puppycad-canvas","editor canvas");
    let page=web_text(web_get("/project/qwertsadsf",200));
    ft_str_has(page,"puppycad-canvas","project canvas");
    ft_str_has(page,"/style.css","root stylesheet");ft_str_has(page,"/app.js","root script");
    http_client_free(web_get("/project/bad/extra",404));
    let wasm=web_get("/puppycad.wasm",200);
    ft_str_has(http_client_header(wasm,"Content-Type"),"application/wasm","WASM MIME type");
    let path="workdir/flexscript/web/puppycad.wasm";let size=tc_file_size(path);
    ft_gt(size,1000000,"full editor WASM");
    ft_require_eq(http_client_size(wasm),size,"WASM length");
    ft_bytes_eq(http_client_data(wasm),tc_read(path),size,"WASM bytes");
    http_client_free(wasm);return web_stop();
}

fn test_inline_and_external_blobs_persist_after_restart() {
    let path=tc_convert("--pack",tc_fixture("extruded-rectangle.pcad"),tc_path("part.pcad"));
    let sample=tc_read(path);let size=tc_file_size(path);
    ft_lt(size,4096,"inline project below blob threshold");
    let large=m_take(16384);
    ft_require_eq(syscall(318,large,16384,0,0,0,0),16384,"random binary blob");
    let db=tc_path("projects.flexdb");
    web_start(db,0);
    let meta=web_upload("/api/projects/demo?name=Demo%20Part.pcad",sample,size);
    tc_fields(meta,"{\"ok\":true,\"id\":\"demo\",\"name\":\"Demo Part.pcad\"}");
    ft_eq(j_integer(meta,"sizeBytes"),size,"upload length");
    web_upload("/api/projects/large-asm?name=Large%20Asm.pcad",large,16384);
    let catalog=web_json("/api/projects");
    ft_ok(pc_find(catalog,"demo"),"listed inline project");
    ft_ok(pc_find(catalog,"large-asm"),"listed external blob");
    web_verify_bytes("/api/projects/demo",sample,size,"Demo Part.pcad");
    web_verify_bytes("/api/projects/large-asm",large,16384,0);
    web_stop();
    web_start(db,0);
    web_verify_bytes("/api/projects/demo",sample,size,"Demo Part.pcad");
    web_verify_bytes("/api/projects/large-asm",large,16384,0);
    http_client_free(web_request("DELETE",m_cat(web_base,"/api/projects/large-asm"),"",0,0,200));
    http_client_free(web_get("/api/projects/large-asm",404));
    web_upload("/api/projects/demo?name=Assembly.pcad",tc_read(tc_arm),tc_file_size(tc_arm));
    web_verify_bytes("/api/projects/demo",tc_read(tc_arm),tc_file_size(tc_arm),"Assembly.pcad");
    return web_stop();
}

fn test_remote_apply_keeps_pcad_ir() {
    let path="examples/arm.pcad.ir";
    web_start(tc_path("ir.flexdb"),0);
    web_upload("/api/projects/arm?name=Arm.pcad.ir",tc_read(path),tc_file_size(path));
    let edit=tc_args(web_agent("--live","arm"),"apply");
    ft_vec_push(edit,"[{\"op\":\"set_appearance\",\"target\":\"Base\",\"material\":\"aluminum\"}]");
    tc_fields(tc_output(edit,0),"{\"ok\":true,\"applied\":1}");
    let res=web_get("/api/projects/arm",200);
    ft_str_eq(http_client_header(res,"X-Project-Name"),"Arm.pcad.ir","remote project name");
    let data=web_text(res);
    ft_str_starts(data,"pcad-ir 1 {\n","remote edit keeps the format");
    let saved=tc_write(tc_path("remote.pcad.ir"),data);
    let doc=tc_output(ft_vec_push(tc_cmd("--dump"),saved),0);
    tc_fields(tc_row(doc,"items",0),"{\"name\":\"Base\",\"material\":\"aluminum\"}");
    let replace=tc_args(web_agent("--live","arm"),"set-doc");
    tc_fields(tc_output(ft_vec_push(replace,path),0),"{\"ok\":true}");
    web_verify_bytes("/api/projects/arm",tc_read(path),tc_file_size(path),"Arm.pcad.ir");
    return web_stop();
}
