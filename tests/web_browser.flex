import "support/chromium.flex";
import "support/display.flex";
import "support/images.flex";

fn before_all() {return xv_setup("1280x800x24");}
fn after_each() {chrome_close();return web_stop();}
fn after_all() {
    if im_context {image_context_free(im_context);im_context=0;}
    return xv_cleanup();
}

fn browser_ready(backend) {
    let deadline=ft_proc_now_ms()+25000;
    let state=0;
    while ft_proc_now_ms()<deadline {
        // Navigation can create a document before its root element exists.
        // Keep polling until the editor publishes both readiness fields.
        state=chrome_eval("({status:document.documentElement?.dataset.status || '', backend:document.documentElement?.dataset.backend || '', pathname:location.pathname, search:location.search})");
        let status=j_string(state,"status");
        if ft_p_starts(status,"Error:") || ft_p_starts(status,"Open failed:") {ft_require(0,status);}
        if m_len(status) && m_len(j_string(state,"backend")) {
            ft_str_eq(j_string(state,"backend"),backend,"requested graphics backend active");
            ft_str_eq(j_string(state,"pathname"),"/project/demo","canonical project path");
            ft_ok(!ft_p_has(j_string(state,"search"),"project="),"legacy query parameter removed");
            return 0;
        }
        tc_wait(250);
    }
    ft_require(0,m_cat("editor bootstrap timed out ",j_encode(state)));
    return 0;
}

fn browser_cursor(x,expected) {
    let move=tc_json("{\"type\":\"mouseMoved\",\"y\":260}");cg_j_int(move,"x",x);
    chrome_call("Input.dispatchMouseEvent",move);
    let deadline=ft_proc_now_ms()+2500;
    let cursor=chrome_eval("document.getElementById('puppycad-canvas').style.cursor");
    while !m_eq(j_value(cursor),expected) && ft_proc_now_ms()<deadline {
        tc_wait(50);cursor=chrome_eval("document.getElementById('puppycad-canvas').style.cursor");
    }
    ft_str_eq(j_value(cursor),expected,"Design tree cursor");
    return 0;
}

fn browser_new_project() {
    chrome_eval("(() => {document.getElementById('btn-web-menu').click(); document.getElementById('btn-new').click(); document.getElementById('new-project-name').value='My Test Robot.pcad'; document.getElementById('new-project-form').dispatchEvent(new Event('submit',{cancelable:true,bubbles:true}));})()");
    let path="/project/demo";let deadline=ft_proc_now_ms()+8000;
    while m_eq(path,"/project/demo") && ft_proc_now_ms()<deadline {
        tc_wait(200);path=j_value(chrome_eval("location.pathname"));
    }
    ft_require(ft_p_starts(path,"/project/") && m_len(path)==19,m_cat("generated project path ",path));
    let i=9;
    while i<19 {
        let c=load8(path+i);
        ft_ok((c>=97 && c<=122) || (i>9 && c>=48 && c<=57),"valid random project id");
        i=i+1;
    }
    return 0;
}

fn browser_lighting(name) {
    let deadline=ft_proc_now_ms()+8000;
    let value="";
    while ft_proc_now_ms()<deadline {
        value=j_value(chrome_eval("document.getElementById('puppycad-canvas').dataset.viewport || ''"));
        if m_eq(value,name) {return 1;}
        tc_wait(40);
    }
    return ft_str_eq(value,name,"retained viewport preset");
}

fn browser_check(backend,route) {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    web_start(tc_path(m_cat(backend,".flexdb")),0);
    web_upload("/api/projects/demo?name=Assembly.pcad",tc_read(tc_arm),tc_file_size(tc_arm));
    chrome_open(exe,backend,m_cat(web_base,route));
    browser_ready(backend);browser_lighting("design");tc_wait(800);
    let shot=chrome_call("Page.captureScreenshot",tc_json("{\"format\":\"png\"}"));
    let path=ft_p_cat3("workdir/flexscript/web-puppycad-",backend,".png");
    tc_decode_image(j_string(shot,"data"),path);
    ft_gt(tc_file_size(path),25000,"nonblank editor screenshot");
    let img=tc_image_read(path);
    ft_eq(image_width(img),1280,"viewport width");ft_eq(image_height(img),800,"viewport height");
    // The toolbar alone can exceed the PNG size threshold. Check for the
    // top face of the Base block in the rendered viewport on both backends.
    ft_gt(tc_count_pixels(img,400,250,890,550,0x80b79e,20),10000,"visible assembly geometry");
    browser_slicer_click(1244,210);
    browser_lighting("studio");
    let studio=chrome_call("Page.captureScreenshot",tc_json("{\"format\":\"png\"}"));
    let studio_path=ft_p_cat3("workdir/flexscript/web-studio-",backend,".png");
    tc_decode_image(j_string(studio,"data"),studio_path);
    let lit=tc_image_read(studio_path);
    ft_ok(!tc_region_equal(img,lit,615,389,664,425),"Studio relights the top face");
    ft_ok(tc_color_near(tc_pixel(lit,1100,660),0xeef1f5,5),"Studio background");
    image_free(img);image_free(lit);
    browser_slicer_click(1199,210);browser_lighting("design");
    browser_cursor(254,"ew-resize");browser_cursor(100,"default");
    if m_eq(backend,"webgl2") {browser_new_project();}
    return 0;
}

fn test_browser_webgl2_project_route_and_new_document() {
    return browser_check("webgl2","/project/demo?backend=webgl2");
}

fn test_browser_webgpu_legacy_project_query() {
    return browser_check("webgpu","/?project=demo&backend=webgpu");
}

fn browser_slicer_key(code,key,mods) {
    let args=j_object();cg_j_text(args,"type","keyDown");cg_j_text(args,"code",code);
    cg_j_text(args,"key",key);cg_j_int(args,"modifiers",mods);
    chrome_call("Input.dispatchKeyEvent",args);
    cg_j_text(args,"type","keyUp");chrome_call("Input.dispatchKeyEvent",args);
    return 0;
}

fn browser_slicer_layer(wanted) {
    let deadline=ft_proc_now_ms()+8000;
    let title=j_value(chrome_eval("document.title"));
    while !ft_p_has(title,wanted) && ft_proc_now_ms()<deadline {
        tc_wait(70);title=j_value(chrome_eval("document.title"));
    }
    return ft_str_has(title,wanted,"slicer displayed the requested layer");
}

fn browser_slicer_click(x,y) {
    let args=tc_json("{\"type\":\"mousePressed\",\"button\":\"left\",\"buttons\":1,\"clickCount\":1}");
    cg_j_int(args,"x",x);cg_j_int(args,"y",y);
    chrome_call("Input.dispatchMouseEvent",args);
    cg_j_text(args,"type","mouseReleased");cg_j_int(args,"buttons",0);
    chrome_call("Input.dispatchMouseEvent",args);
    return 0;
}

fn browser_supports(backend) {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    let name=m_cat("supports-",backend);let fixture=tc_fixture("face-sketch.pcad");
    web_start(tc_path(m_cat(name,".flexdb")),0);
    web_upload("/api/projects/demo?name=Boss.pcad",tc_read(fixture),tc_file_size(fixture));
    chrome_open(exe,name,m_cat(web_base,m_cat("/project/demo?backend=",backend)));
    browser_ready(backend);
    browser_slicer_key("KeyP","P",10);browser_slicer_layer("Layer 100 / 100");
    browser_slicer_key("KeyS","s",0);
    browser_slicer_key("Home","Home",0);browser_slicer_layer("Layer 1 / 100");
    browser_slicer_click(879,28);
    browser_slicer_key("PageUp","PageUp",0);browser_slicer_key("PageUp","PageUp",0);
    browser_slicer_key("ArrowRight","ArrowRight",0);browser_slicer_key("ArrowRight","ArrowRight",0);
    browser_slicer_layer("Layer 23 / 100");
    let shot=chrome_call("Page.captureScreenshot",tc_json("{\"format\":\"png\"}"));
    let path=ft_p_cat3("workdir/flexscript/web-",name,".png");
    tc_decode_image(j_string(shot,"data"),path);
    let img=tc_image_read(path);
    ft_gt(tc_count_pixels(img,0,55,972,630,0xffc4df,5),2500,"support interface below the boss in the browser");
    image_free(img);
    // The host's project and collaboration menus occupy the upper right.
    // Exit must stay clickable beside them and below them on a phone.
    if m_eq(backend,"webgl2") {
        chrome_call("Emulation.setDeviceMetricsOverride",tc_json("{\"width\":390,\"height\":720,\"deviceScaleFactor\":1,\"mobile\":false}"));
        tc_wait(350);
        shot=chrome_call("Page.captureScreenshot",tc_json("{\"format\":\"png\"}"));
        tc_decode_image(j_string(shot,"data"),"workdir/flexscript/web-supports-compact.png");
        img=tc_image_read("workdir/flexscript/web-supports-compact.png");
        ft_gt(tc_count_pixels(img,0,680,390,720,0xffc4df,5),40,"interface legend visible on narrow canvases");
        image_free(img);
        browser_slicer_click(351,65);
    }else {browser_slicer_click(994,28);}
    browser_slicer_layer("selects a dimension");
    return 0;
}

fn test_browser_webgl2_support_preview() {return browser_supports("webgl2");}
fn test_browser_webgpu_support_preview() {return browser_supports("webgpu");}

fn test_browser_download_preserves_pcad_ir() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    let path="examples/arm.pcad.ir";
    web_start(tc_path("ir.flexdb"),0);
    web_upload("/api/projects/demo?name=Arm.pcad.ir",tc_read(path),tc_file_size(path));
    chrome_open(exe,"ir",m_cat(web_base,"/project/demo?backend=webgl2"));
    browser_ready("webgl2");
    let opts=j_object();cg_j_text(opts,"behavior","allow");cg_j_text(opts,"downloadPath",ft_path_abs(tc_dir));
    chrome_call("Page.setDownloadBehavior",opts);
    chrome_eval("document.getElementById('btn-download').click()");
    let dest=tc_path("Arm.pcad.ir");let deadline=ft_proc_now_ms()+10000;
    while !ft_isreg(dest) && ft_proc_now_ms()<deadline {tc_wait(100);}
    ft_require(ft_isreg(dest),"download retained .pcad.ir filename");
    ft_ok(tc_files_same(path,dest),"WASM opening and downloading an IR project preserves canonical text");
    return 0;
}

fn browser_ir_click(x,y) {
    let ev=tc_json("{\"type\":\"mousePressed\",\"button\":\"left\",\"clickCount\":1}");
    cg_j_int(ev,"x",x);cg_j_int(ev,"y",y);
    chrome_call("Input.dispatchMouseEvent",ev);
    cg_j_text(ev,"type","mouseReleased");chrome_call("Input.dispatchMouseEvent",ev);
    return tc_wait(150);
}

fn test_browser_save_as_text_keeps_original_project() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    web_start(tc_path("ir-copy.flexdb"),0);
    web_upload("/api/projects/demo?name=Arm.pcad",tc_read(tc_arm),tc_file_size(tc_arm));
    chrome_open(exe,"ir-copy",m_cat(web_base,"/project/demo?backend=webgl2"));
    browser_ready("webgl2");tc_wait(350);
    browser_ir_click(172,55);browser_ir_click(200,173);
    let key=tc_json("{\"type\":\"keyDown\",\"code\":\"Enter\",\"key\":\"Enter\",\"windowsVirtualKeyCode\":13}");
    chrome_call("Input.dispatchKeyEvent",key);
    cg_j_text(key,"type","keyUp");chrome_call("Input.dispatchKeyEvent",key);
    let deadline=ft_proc_now_ms()+6000;let path="/project/demo";
    while m_eq(path,"/project/demo") && ft_proc_now_ms()<deadline {
        tc_wait(150);path=j_value(chrome_eval("location.pathname"));
    }
    ft_require(!m_eq(path,"/project/demo"),m_cat("new project after Save as IR, saw ",j_value(chrome_eval("document.documentElement.dataset.status"))));
    ft_str_eq(j_value(chrome_eval("document.getElementById('current-project-label').textContent")),"Arm.pcad.ir","copy filename");
    let copy=web_text(web_get(m_cat("/api/projects/",path+9),200));
    ft_str_starts(copy,"pcad-ir 1 {\n","browser stored the new project as text");
    web_verify_bytes("/api/projects/demo",tc_read(tc_arm),tc_file_size(tc_arm),"Arm.pcad");
    return 0;
}
