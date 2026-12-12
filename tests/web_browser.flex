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
        state=chrome_eval("({status:document.documentElement.dataset.status || '', backend:document.documentElement.dataset.backend || '', pathname:location.pathname, search:location.search})");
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

fn browser_check(backend,route) {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    web_start(tc_path(m_cat(backend,".flexdb")),0);
    web_upload("/api/projects/demo?name=Assembly.pcad",tc_read(tc_arm),tc_file_size(tc_arm));
    chrome_open(exe,backend,m_cat(web_base,route));
    browser_ready(backend);tc_wait(800);
    let shot=chrome_call("Page.captureScreenshot",tc_json("{\"format\":\"png\"}"));
    let path=ft_p_cat3("workdir/flexscript/web-puppycad-",backend,".png");
    tc_decode_image(j_string(shot,"data"),path);
    ft_gt(tc_file_size(path),25000,"nonblank editor screenshot");
    let img=tc_image_read(path);
    ft_eq(image_width(img),1280,"viewport width");ft_eq(image_height(img),800,"viewport height");
    // The toolbar alone can exceed the PNG size threshold. Check for the
    // top face of the Base block in the rendered viewport on both backends.
    ft_gt(tc_count_pixels(img,400,250,890,550,0x80b79e,20),10000,"visible assembly geometry");
    image_free(img);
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
