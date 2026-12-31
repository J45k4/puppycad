import "support/chromium.flex";
import "support/display.flex";
import "support/images.flex";
import "support/slider.flex";

fn before_all() {return xv_setup("1280x800x24");}
fn after_each() {return chrome_close();}
fn after_all() {
    if im_context {image_context_free(im_context);im_context=0;}
    return xv_cleanup();
}

fn embed_wait_ready() {
    let deadline=ft_proc_now_ms()+30000;
    while ft_proc_now_ms()<deadline {
        let ready=chrome_eval("Boolean(window.__puppyViz && window.__puppyViz.state && window.__puppyViz.state.ready)");
        if j_value(ready) {return 0;}
        tc_wait(200);
    }
    let st=chrome_eval("document.getElementById('status')?.textContent || ''");
    ft_require(0,m_cat("embed viz did not initialize: ",j_value(st)));
    return 0;
}

fn embed_mouse(kind,btn,x,y) {
    let ev=j_object();
    cg_j_text(ev,"type",kind);
    cg_j_text(ev,"button",btn);
    cg_j_int(ev,"x",x);
    cg_j_int(ev,"y",y);
    if m_eq(kind,"mousePressed") || m_eq(kind,"mouseReleased") {cg_j_int(ev,"clickCount",1);}
    chrome_call("Input.dispatchMouseEvent",ev);
    return 0;
}

// DevTools acknowledges pointer events before the next animation frame
// delivers them to the editor. An empty pick is meaningful only afterwards.
fn embed_wait_input() {
    let deadline=ft_proc_now_ms()+10000;
    while ft_proc_now_ms()<deadline {
        let idle=chrome_eval("!window.__puppyViz.host.hasQueuedEvents && !window.__puppyViz.host.isPointerDown");
        if j_value(idle) {return 0;}
        tc_wait(25);
    }
    ft_require(0,"embedded viewer did not finish processing pointer input");
    return 0;
}

// Staged open queues a canvas resize. Wait for that input to drain and a
// complete frame to reach the compositor before sampling the pick surface.
fn embed_presented() {
    embed_wait_input();
    let args=tc_json("{\"returnByValue\":true,\"awaitPromise\":true}");
    cg_j_text(args,"expression","new Promise(done => requestAnimationFrame(() => requestAnimationFrame(() => done(!window.__puppyViz.state.fatal))))");
    let r=chrome_call("Runtime.evaluate",args);
    ft_require(j_value(tc_get(r,"result/value")),"viewer presented a frame without a fatal error");
    return 0;
}

fn embed_shot(name) {
    let shot=chrome_call("Page.captureScreenshot",tc_json("{\"format\":\"png\"}"));
    let path=tc_path(name);
    tc_decode_image(j_string(shot,"data"),path);
    return tc_image_read(path);
}

fn embed_reuses_scene(preset) {
    let scene=chrome_eval("(() => { const {exports:e,host}=window.__puppyViz; const m=e.m_mark(); try { return JSON.parse(host.readCString(e.j_encode(e.puppy_scene_status()))); } finally { e.m_reset(m); } })()");
    ft_require(j_value(j_get(scene,"retained")),"embedded model still uses the engine");
    ft_str_eq(j_string(scene,"preset"),preset,"embedded scene lighting");
    ft_eq(j_integer(scene,"geometryBytes"),0,"embedded view change reuses geometry");
    return scene;
}

fn embed_explode_button(name) {
    chrome_eval(ft_p_cat3("document.getElementById('btn-",name,"').click()"));
    let deadline=ft_proc_now_ms()+10000;
    while ft_proc_now_ms()<deadline {
        if j_value(chrome_eval("window.__puppyViz.state.explodeT0===0")) {return embed_presented();}
        tc_wait(40);
    }
    ft_require(0,m_cat(name," transition did not finish"));
    return 0;
}

fn embed_find_interior(img,bx,by,bw,bh,bg_rgb) {
    let found=0;let px=0;let py=0;
    let y=by+bh/8;let yend=by+bh*7/8;
    let xstart=bx+bw/8;let xend=bx+bw*7/8;
    while y<yend && !found {
        let x=xstart;
        while x<xend && !found {
            let ok=1;let dy=-4;
            while dy<=4 && ok {
                let dx=-4;
                while dx<=4 && ok {
                    if tc_color_near(tc_pixel(img,x+dx,y+dy),bg_rgb,16) {ok=0;}
                    dx=dx+4;
                }
                dy=dy+4;
            }
            if ok {found=1;px=x;py=y;}
            x=x+4;
        }
        y=y+4;
    }
    if !found {tc_image_save(img,"workdir/flexscript/failed-embed-pick.png");}
    ft_require(found,"found interior non-background assembly pixel for click-pick");
    return cg_v(px,py,0);
}

fn test_embed_mode_orbit_pick_and_motion() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {
        ft_skip("Run flexscript build --target wasm32 to create puppycad.wasm");
        return 0;
    }

    let doc=grounded_arm();
    cg_j_set(doc,"selectedPath",tc_json("[2]"));
    let data=tc_data(doc);
    let anims=j_array();
    let clip=tc_json("{\"id\":\"anim-demo\",\"name\":\"Demo\",\"durationMs\":1000,\"fps\":24,\"loop\":true,\"tracks\":[]}");
    let tr=j_object();
    cg_j_text(tr,"mateId","mate-elbow");
    cg_j_text(tr,"easing","linear");
    let kfs=j_array();
    j_add(kfs,0,tc_json("{\"t\":0,\"angle\":30}"));
    j_add(kfs,0,tc_json("{\"t\":1000,\"angle\":90}"));
    j_add(tr,"keyframes",kfs);
    j_add(j_get(clip,"tracks"),0,tr);
    j_add(anims,0,clip);
    cg_j_set(data,"animations",anims);

    let json_path=tc_write(tc_path("embed-demo.json"),j_encode(doc));
    tc_write(tc_path("embed-demo.viz.json"),"{\"fitExplode\":true,\"explode\":{\"base-1\":[0,0,550]}}");
    let pcad_path=tc_path("embed-demo.pcad");
    let pack_args=ft_vec_new();
    ft_vec_push(pack_args,tc_editor);
    ft_vec_push(pack_args,"--pack");
    ft_vec_push(pack_args,json_path);
    ft_vec_push(pack_args,pcad_path);
    tc_run(pack_args,0);

    let html_path=tc_path("embed-demo.html");
    let py=ft_find_exe("python3");
    ft_require(py,"python3 available");
    let viz_args=ft_vec_new();
    ft_vec_push(viz_args,py);
    ft_vec_push(viz_args,"tools/pack_t3_viz.py");
    ft_vec_push(viz_args,pcad_path);
    ft_vec_push(viz_args,html_path);
    ft_vec_push(viz_args,"--yaw");
    ft_vec_push(viz_args,"-35");
    ft_vec_push(viz_args,"--pitch");
    ft_vec_push(viz_args,"22");
    tc_run(viz_args,0);

    // Both gzip streams use a zero modification time, so repacking the
    // same input later can reuse the matching native preview.
    let packed=tc_read(html_path);
    ft_ok(ft_p_has(packed,"const PCAD_B64 = \"H4sIAAAAAAA"),"stable project gzip header");
    ft_ok(ft_p_has(packed,"const WASM_B64 = \"H4sIAAAAAAA"),"stable viewer gzip header");

    let url=m_cat("file://",ft_path_abs(html_path));
    chrome_open(exe,"embed",url);
    embed_wait_ready();

    // Set a known custom light background and verify no editor chrome covers corner pixel.
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_set_bg_rgb(240n,242n,245n,1n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let rest=embed_shot("embed-rest.png");
    let box=chrome_eval("(() => { const r=document.getElementById('puppycad-canvas').getBoundingClientRect(); return {x:Math.round(r.left),y:Math.round(r.top),w:Math.round(r.width),h:Math.round(r.height)}; })()");
    let bx=j_integer(box,"x");let by=j_integer(box,"y");let bw=j_integer(box,"w");let bh=j_integer(box,"h");
    let corner=tc_pixel(rest,bx+8,by+8);
    ft_ok(tc_color_near(corner,0xf0f2f5,4),"top-left canvas corner matches custom light bg without editor chrome");

    ft_eq(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_viewport_mode())")),1,"embedded Design scene");
    chrome_eval("document.getElementById('btn-studio').click()");
    ft_eq(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_viewport_mode())")),2,"embedded Studio scene");
    embed_reuses_scene("studio");
    let studio=embed_shot("embed-studio.png");
    ft_ok(tc_color_near(tc_pixel(studio,bx+8,by+8),0xf0f2f5,4),"custom background survives Studio");
    ft_ok(!tc_region_equal(rest,studio,bx+bw/4,by+bh/4,bx+bw*3/4,by+bh*3/4),"lighting changes on the model");
    image_free(studio);
    chrome_eval("document.getElementById('btn-studio').click()");
    ft_eq(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_viewport_mode())")),1,"return to Design");

    // Left-drag orbits without changing doc_gen.
    let gen0=j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_doc_gen())"));
    let cx=bx+bw/2;let cy=by+bh/2;
    embed_mouse("mousePressed","left",cx,cy);
    embed_mouse("mouseMoved","left",cx+110,cy-45);
    embed_mouse("mouseReleased","left",cx+110,cy-45);
    tc_wait(250);
    let orbited=embed_shot("embed-orbit.png");
    ft_ok(!tc_region_equal(rest,orbited,bx,by,bx+bw,by+bh),"left-drag orbits viewport in embed mode");
    let gen1=j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_doc_gen())"));
    ft_eq(gen1,gen0,"orbit drag does not modify document generation");
    image_free(orbited);

    // Return home and click a Flexscript-verified interior solid pixel (+/-4px) to pick a part label, then clear.
    chrome_eval("window.__puppyViz.selectView('home')");
    tc_wait(250);
    let pt=embed_find_interior(rest,bx,by,bw,bh,0xf0f2f5);
    let pkx=load64(pt);let pky=load64(pt+8);
    embed_mouse("mouseMoved","none",pkx,pky);
    tc_wait(50);
    embed_mouse("mousePressed","left",pkx,pky);
    tc_wait(50);
    embed_mouse("mouseReleased","left",pkx,pky);
    tc_wait(300);
    let picked=j_value(chrome_eval("document.getElementById('picked').textContent"));
    ft_gt(m_len(picked),0,m_cat("clicking assembly picks a part label at ",m_cat(m_int(pkx),m_cat(",",m_int(pky)))));
    chrome_eval("document.getElementById('btn-studio').click()");
    embed_reuses_scene("studio");
    ft_str_eq(j_value(chrome_eval("window.__puppyViz.host.readCString(window.__puppyViz.exports.puppy_web_picked_label())")),picked,"relighting keeps the picked part");
    chrome_eval("document.getElementById('btn-studio').click()");
    embed_reuses_scene("design");
    chrome_eval("(() => { window.__puppyViz.exports.puppy_web_clear_pick(); window.__puppyViz.exports.puppy_web_draw_now(); return 1; })()");
    tc_wait(150);
    let cleared=j_value(chrome_eval("window.__puppyViz.host.readCString(window.__puppyViz.exports.puppy_web_picked_label())"));
    ft_eq(m_len(cleared),0,"clear_pick empties picked label");

    // Verify per-part visibility mask hide and reset.
    let pcount=j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_part_count())"));
    ft_ge(pcount,3,"embed part count exposed");
    let cat_ok=j_value(chrome_eval("(() => { const h=window.__puppyViz.host, ex=window.__puppyViz.exports; const arr=JSON.parse(h.readCString(ex.puppy_web_part_catalog_json())); return Array.isArray(arr) && arr.length===Number(ex.puppy_web_part_count()) && arr[0].id===h.readCString(ex.puppy_web_part_name(0n)); })()"));
    ft_ok(cat_ok,"part catalog JSON matches part_count and part_name(0)");
    chrome_eval("(() => { const ex=window.__puppyViz.exports; for (let i=0; i<Number(ex.puppy_web_part_count()); i++) ex.puppy_web_part_set_vis(BigInt(i),0n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(200);
    let hidden_img=embed_shot("embed-hidden.png");
    ft_ok(!tc_region_equal(rest,hidden_img,bx,by,bx+bw,by+bh),"hiding all parts updates rendered viewport");
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_vis_reset(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(200);
    let vis_back=embed_shot("embed-vis-back.png");
    ft_ok(tc_region_equal(rest,vis_back,bx,by,bx+bw,by+bh),"vis_reset restores full rendered geometry");
    image_free(hidden_img);
    image_free(vis_back);

    // The fitted button follows a long explode without losing any solids.
    let radius=j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_radius_mm())"));
    embed_explode_button("explode");
    ft_gt(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_radius_mm())")),radius*2,"fit follows the separated parts");
    ft_eq(j_integer(embed_reuses_scene("design"),"visible"),pcount,"all exploded parts remain visible");
    embed_explode_button("normal");
    ft_eq(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_radius_mm())")),radius,"restore assembled framing");

    // Verify live explode offsets and restore.
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_set_explode_offset(0n, 45000000n, 0n, 25000000n); ex.puppy_web_set_explode(1000000n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let exp_img=embed_shot("embed-explode.png");
    embed_reuses_scene("design");
    ft_ok(!tc_region_equal(rest,exp_img,bx,by,bx+bw,by+bh),"live explode moves rendered geometry");
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_set_explode(0n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let exp_back=embed_shot("embed-explode-back.png");
    ft_ok(tc_region_equal(rest,exp_back,bx,by,bx+bw,by+bh),"explode=0 restores rest pose");
    image_free(exp_img);
    image_free(exp_back);

    // Verify animation metadata and pixel motion + restore.
    ft_eq(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_anim_count())")),1,"one animation clip exposed");
    ft_str_eq(j_value(chrome_eval("window.__puppyViz.host.readCString(window.__puppyViz.exports.puppy_web_anim_name(0n))")),"Demo","animation clip name");
    ft_eq(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_anim_duration_ms(0n))")),1000,"animation duration ms");

    chrome_eval("window.__puppyViz.selectAnim(0); window.__puppyViz.exports.puppy_web_anim_set(0n,500n,0n); window.__puppyViz.exports.puppy_web_draw_now();");
    tc_wait(250);
    let mid=embed_shot("embed-mid.png");
    embed_reuses_scene("design");
    ft_ok(!tc_region_equal(rest,mid,bx,by,bx+bw,by+bh),"seeking animation moves rendered geometry");

    chrome_eval("window.__puppyViz.selectAnim(0);");
    tc_wait(250);
    let back=embed_shot("embed-back.png");
    ft_ok(tc_region_equal(rest,back,bx,by,bx+bw,by+bh),"stopping animation restores rest pose");

    // Verify batch visibility API matches hide and reset.
    chrome_eval("(() => { const ex=window.__puppyViz.exports; const n=Number(ex.puppy_web_part_count()); for (let i=0; i<n; i++) ex.puppy_web_part_set_vis_raw(BigInt(i),0n); ex.puppy_web_vis_commit(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(200);
    let batch_hidden=embed_shot("embed-batch-hidden.png");
    ft_ok(!tc_region_equal(rest,batch_hidden,bx,by,bx+bw,by+bh),"batch vis hide updates rendered viewport");
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_vis_reset(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(200);
    let batch_back=embed_shot("embed-batch-back.png");
    ft_ok(tc_region_equal(rest,batch_back,bx,by,bx+bw,by+bh),"vis_reset restores geometry after batch hide");
    image_free(batch_hidden);
    image_free(batch_back);

    // Verify sustained puppy_motion_tick() and stop/start cycles do not leak WASM arena memory.
    let tick_res=chrome_eval("(() => { const viz=window.__puppyViz; const ex=viz.exports; if (viz.state.rafId) { cancelAnimationFrame(viz.state.rafId); viz.state.rafId=0; } viz.selectAnim(0); ex.puppy_web_anim_set(0n,0n,1n); const realNow=performance.now.bind(performance); let fakeNow=realNow(); performance.now=()=>fakeNow; for (let i=0;i<5;i++) { fakeNow+=20; ex.puppy_motion_tick(); } ex.puppy_web_draw_now(); const startMem=ex.memory.buffer.byteLength; for (let i=0;i<3000;i++) { fakeNow+=20; ex.puppy_motion_tick(); if (i%200===0) ex.puppy_web_draw_now(); } const afterTicks=ex.memory.buffer.byteLength; for (let c=0;c<10;c++) { ex.puppy_web_anim_stop(); ex.puppy_web_anim_set(0n,250n,0n); ex.puppy_web_draw_now(); } ex.puppy_web_anim_stop(); const afterCycles=ex.memory.buffer.byteLength; performance.now=realNow; ex.puppy_web_part_set_vis_raw(0n,1n); ex.puppy_web_vis_commit(); ex.puppy_web_vis_fit(); ex.puppy_web_draw_now(); return {startMem,afterTicks,afterCycles}; })()");
    ft_eq(j_integer(tick_res,"afterTicks"),j_integer(tick_res,"startMem"),"3000 puppy_motion_tick frames do not grow WASM memory");
    ft_eq(j_integer(tick_res,"afterCycles"),j_integer(tick_res,"startMem"),"10 anim set/stop cycles keep fast cache warm with flat WASM memory");

    image_free(rest);
    image_free(mid);
    image_free(back);
    return 0;
}

fn embed_count_red(img,bx,by,bw,bh) {
    let n=0;
    let y=by+4;let yend=by+bh-4;
    let xstart=bx+4;let xend=bx+bw-4;
    while y<yend {
        let x=xstart;
        while x<xend {
            let c=tc_pixel(img,x,y);
            let r=c>>16;let g=(c>>8)&255;let b=c&255;
            if r>190 && g<95 && b<95 {n=n+1;}
            x=x+2;
        }
        y=y+2;
    }
    return n;
}

fn test_embed_mode_cable_visibility_filter() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {
        ft_skip("Run flexscript build --target wasm32 to create puppycad.wasm");
        return 0;
    }

    let doc=grounded_arm();
    cg_j_set(doc,"selectedPath",tc_json("[2]"));
    let mech=tc_json("{\"rules\":{\"checkCables\":false,\"minCableBendRadiusMm\":4},\"interfaces\":[],\"connections\":[],\"jointTypes\":[]}");
    let ifs=j_get(mech,"interfaces");
    let conns=j_get(mech,"connections");
    j_add(ifs,0,tc_json("{\"id\":\"if-base-p\",\"partId\":\"part-base\",\"name\":\"P-out\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"JST-XH-2\",\"required\":false,\"origin\":{\"x\":0,\"y\":-10,\"z\":10},\"axis\":{\"x\":0,\"y\":0,\"z\":1},\"uAxis\":{\"x\":1,\"y\":0,\"z\":0}}"));
    j_add(ifs,0,tc_json("{\"id\":\"if-arm-p\",\"partId\":\"part-arm\",\"name\":\"P-in\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"JST-XH-2\",\"required\":false,\"origin\":{\"x\":0,\"y\":15,\"z\":5},\"axis\":{\"x\":0,\"y\":0,\"z\":1},\"uAxis\":{\"x\":1,\"y\":0,\"z\":0}}"));
    let ci=0;
    while ci<20 {
        let cb=tc_json("{\"assemblyId\":\"assembly-1\",\"kind\":\"cable\",\"flex\":true,\"connectorType\":\"JST-XH-2\",\"diameterMm\":3.2,\"minBendRadiusMm\":4,\"bendMm\":38,\"color\":\"#ef4444\",\"minSlackMm\":0,\"lengthMm\":98,\"a\":{\"instanceId\":\"base-1\",\"interface\":\"P-out\"},\"b\":{\"instanceId\":\"arm-2\",\"interface\":\"P-in\"}}");
        cg_j_text(cb,"id",m_cat("mc-vis-",m_int(ci)));
        cg_j_text(cb,"name",m_cat("VisCable",m_int(ci)));
        j_add(conns,0,cb);
        ci=ci+1;
    }
    cg_j_set(doc,"mechanical",mech);

    let json_path=tc_write(tc_path("embed-cables.json"),j_encode(doc));
    let pcad_path=tc_path("embed-cables.pcad");
    let pack_args=ft_vec_new();
    ft_vec_push(pack_args,tc_editor);
    ft_vec_push(pack_args,"--pack");
    ft_vec_push(pack_args,json_path);
    ft_vec_push(pack_args,pcad_path);
    tc_run(pack_args,0);

    let html_path=tc_path("embed-cables.html");
    let py=ft_find_exe("python3");
    ft_require(py,"python3 available");
    let viz_args=ft_vec_new();
    ft_vec_push(viz_args,py);
    ft_vec_push(viz_args,"tools/pack_t3_viz.py");
    ft_vec_push(viz_args,pcad_path);
    ft_vec_push(viz_args,html_path);
    ft_vec_push(viz_args,"--yaw");
    ft_vec_push(viz_args,"-35");
    ft_vec_push(viz_args,"--pitch");
    ft_vec_push(viz_args,"22");
    tc_run(viz_args,0);

    chrome_open(exe,"embed-cables",m_cat("file://",ft_path_abs(html_path)));
    embed_wait_ready();
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_set_bg_rgb(240n,242n,245n,1n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let box=chrome_eval("(() => { const r=document.getElementById('puppycad-canvas').getBoundingClientRect(); return {x:Math.round(r.left),y:Math.round(r.top),w:Math.round(r.width),h:Math.round(r.height)}; })()");
    let bx=j_integer(box,"x");let by=j_integer(box,"y");let bw=j_integer(box,"w");let bh=j_integer(box,"h");

    let all_img=embed_shot("embed-cables-all.png");
    let red_all=embed_count_red(all_img,bx,by,bw,bh);
    ft_gt(red_all,20,"all 20 flex cables render red when both endpoints are visible");

    // Hide only arm-2 (endpoint b); base-1 and arm-1 stay visible, cable must hide.
    chrome_eval("(() => { const h=window.__puppyViz.host, ex=window.__puppyViz.exports; const arr=JSON.parse(h.readCString(ex.puppy_web_part_catalog_json())); for (let i=0; i<arr.length; i++) { if (arr[i].id==='arm-2') ex.puppy_web_part_set_vis_raw(BigInt(i),0n); } ex.puppy_web_vis_commit(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let hide_img=embed_shot("embed-cables-hide-b.png");
    let red_hide=embed_count_red(hide_img,bx,by,bw,bh);
    ft_eq(red_hide,0,"hiding cable endpoint hides flex cables attached to it");

    // Hide only base-1 (endpoint a); arm-1 and arm-2 stay visible, cable must hide.
    chrome_eval("(() => { const h=window.__puppyViz.host, ex=window.__puppyViz.exports; const arr=JSON.parse(h.readCString(ex.puppy_web_part_catalog_json())); for (let i=0; i<arr.length; i++) { ex.puppy_web_part_set_vis_raw(BigInt(i), arr[i].id==='base-1' ? 0n : 1n); } ex.puppy_web_vis_commit(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let hide_a_img=embed_shot("embed-cables-hide-a.png");
    let red_hide_a=embed_count_red(hide_a_img,bx,by,bw,bh);
    ft_eq(red_hide_a,0,"hiding other cable endpoint hides flex cables attached to it");

    // Reset visibility and confirm cables return identically.
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_vis_reset(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let reset_img=embed_shot("embed-cables-reset.png");
    ft_ok(tc_region_equal(all_img,reset_img,bx,by,bx+bw,by+bh),"vis_reset restores all 20 flex cables");

    image_free(all_img);
    image_free(hide_img);
    image_free(hide_a_img);
    image_free(reset_img);
    return 0;
}

fn test_embed_mode_staged_open_and_live_cables() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {
        ft_skip("Run flexscript build --target wasm32 to create puppycad.wasm");
        return 0;
    }

    let doc=grounded_arm();
    cg_j_set(doc,"selectedPath",tc_json("[2]"));
    let data=tc_data(doc);
    let anims=j_array();
    let clip=tc_json("{\"id\":\"anim-flex\",\"name\":\"Flex\",\"durationMs\":1000,\"fps\":60,\"loop\":true,\"tracks\":[]}");
    let tr=j_object();
    cg_j_text(tr,"mateId","mate-elbow");
    cg_j_text(tr,"easing","linear");
    let kfs=j_array();
    j_add(kfs,0,tc_json("{\"t\":0,\"angle\":20}"));
    j_add(kfs,0,tc_json("{\"t\":1000,\"angle\":100}"));
    j_add(tr,"keyframes",kfs);
    j_add(j_get(clip,"tracks"),0,tr);
    j_add(anims,0,clip);
    cg_j_set(data,"animations",anims);

    let mech=tc_json("{\"rules\":{\"checkCables\":false,\"minCableBendRadiusMm\":4},\"interfaces\":[],\"connections\":[],\"jointTypes\":[]}");
    let ifs=j_get(mech,"interfaces");
    let conns=j_get(mech,"connections");
    j_add(ifs,0,tc_json("{\"id\":\"if-base-p\",\"partId\":\"part-base\",\"name\":\"P-out\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"JST-XH-2\",\"required\":false,\"origin\":{\"x\":0,\"y\":-10,\"z\":10},\"axis\":{\"x\":0,\"y\":0,\"z\":1},\"uAxis\":{\"x\":1,\"y\":0,\"z\":0}}"));
    j_add(ifs,0,tc_json("{\"id\":\"if-arm-p\",\"partId\":\"part-arm\",\"name\":\"P-in\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"JST-XH-2\",\"required\":false,\"origin\":{\"x\":0,\"y\":15,\"z\":5},\"axis\":{\"x\":0,\"y\":0,\"z\":1},\"uAxis\":{\"x\":1,\"y\":0,\"z\":0}}"));
    let ci=0;
    while ci<8 {
        let cb=tc_json("{\"assemblyId\":\"assembly-1\",\"kind\":\"cable\",\"flex\":true,\"connectorType\":\"JST-XH-2\",\"diameterMm\":3.4,\"minBendRadiusMm\":4,\"bendMm\":34,\"color\":\"#ef4444\",\"minSlackMm\":0,\"lengthMm\":110,\"a\":{\"instanceId\":\"base-1\",\"interface\":\"P-out\"},\"b\":{\"instanceId\":\"arm-2\",\"interface\":\"P-in\"}}");
        cg_j_text(cb,"id",m_cat("mc-st-",m_int(ci)));
        cg_j_text(cb,"name",m_cat("StagedCable",m_int(ci)));
        j_add(conns,0,cb);
        ci=ci+1;
    }
    cg_j_set(doc,"mechanical",mech);

    let json_path=tc_write(tc_path("embed-staged.json"),j_encode(doc));
    let pcad_path=tc_path("embed-staged.pcad");
    let pack_args=ft_vec_new();
    ft_vec_push(pack_args,tc_editor);
    ft_vec_push(pack_args,"--pack");
    ft_vec_push(pack_args,json_path);
    ft_vec_push(pack_args,pcad_path);
    tc_run(pack_args,0);

    let html_path=tc_path("embed-staged.html");
    let py=ft_find_exe("python3");
    ft_require(py,"python3 available");
    let viz_args=ft_vec_new();
    ft_vec_push(viz_args,py);
    ft_vec_push(viz_args,"tools/pack_t3_viz.py");
    ft_vec_push(viz_args,pcad_path);
    ft_vec_push(viz_args,html_path);
    ft_vec_push(viz_args,"--yaw");
    ft_vec_push(viz_args,"-35");
    ft_vec_push(viz_args,"--pitch");
    ft_vec_push(viz_args,"22");
    tc_run(viz_args,0);

    chrome_open(exe,"embed-staged",m_cat("file://",ft_path_abs(html_path)));
    embed_wait_ready();
    let has_stage=j_value(chrome_eval("typeof window.__puppyViz.exports.puppy_web_open_stage === 'function'"));
    ft_ok(has_stage,"puppy_web_open_stage exported in embed WASM");

    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_set_bg_rgb(240n,242n,245n,1n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let box=chrome_eval("(() => { const r=document.getElementById('puppycad-canvas').getBoundingClientRect(); return {x:Math.round(r.left),y:Math.round(r.top),w:Math.round(r.width),h:Math.round(r.height)}; })()");
    let bx=j_integer(box,"x");let by=j_integer(box,"y");let bw=j_integer(box,"w");let bh=j_integer(box,"h");

    let img0=embed_shot("embed-staged-0.png");
    ft_gt(embed_count_red(img0,bx,by,bw,bh),20,"staged open renders red flex cables at rest");

    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_anim_set(0n,500n,0n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let img1=embed_shot("embed-staged-500.png");
    ft_ok(!tc_region_equal(img0,img1,bx,by,bx+bw,by+bh),"seeking animation updates geometry and cables");
    ft_gt(embed_count_red(img1,bx,by,bw,bh),20,"flex cables stay visible and red at t=500ms");

    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_anim_set(0n,1000n,0n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let img2=embed_shot("embed-staged-1000.png");
    ft_ok(!tc_region_equal(img1,img2,bx,by,bx+bw,by+bh),"seeking to t=1000ms moves geometry and cables further");
    ft_gt(embed_count_red(img2,bx,by,bw,bh),20,"flex cables stay visible and red at t=1000ms");

    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_anim_stop(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let img_rst=embed_shot("embed-staged-stop.png");
    ft_ok(tc_region_equal(img0,img_rst,bx,by,bx+bw,by+bh),"anim_stop restores rest pose and cables");

    let quat_res=chrome_eval("(() => { const ex=window.__puppyViz.exports; const mem=ex.memory.buffer; const dv=new DataView(mem); const out=Number(ex.m_take(32n)); const pos=Number(ex.m_take(24n)); const rot=Number(ex.m_take(24n)); const pose=Number(ex.m_take(96n)); const mk=ex.m_mark(); const fail=(m)=>({ok:false,msg:m}); dv.setBigInt64(pose+0,1000000n,true); dv.setBigInt64(pose+32,1000000n,true); dv.setBigInt64(pose+64,1000000n,true); dv.setBigInt64(pose+8,0n,true); dv.setBigInt64(pose+16,0n,true); dv.setBigInt64(pose+24,0n,true); dv.setBigInt64(pose+40,0n,true); dv.setBigInt64(pose+48,0n,true); dv.setBigInt64(pose+56,0n,true); dv.setBigInt64(pose+72,0n,true); dv.setBigInt64(pose+80,0n,true); dv.setBigInt64(pose+88,0n,true); if (Number(ex.puppy_gpu_pack_delta(BigInt(out),BigInt(pose)))!==0) return fail('ident'); dv.setBigInt64(pose+72,12500000n,true); dv.setBigInt64(pose+80,-4000000n,true); dv.setBigInt64(pose+88,3250000n,true); if (Number(ex.puppy_gpu_pack_delta(BigInt(out),BigInt(pose)))!==2) return fail('trans'); if (Math.abs(dv.getFloat32(out+20,true)-0.0125)>1e-5 || Math.abs(dv.getFloat32(out+24,true)+0.004)>1e-5 || Math.abs(dv.getFloat32(out+28,true)-0.00325)>1e-5) return fail('trans-val'); const cases=[['tr_pos_90z',0,0,90000,1000000,2000000,3000000],['tr_pos_euler',15000,-25000,35000,-5000000,7000000,11000000],['branch_x180',180000,0,0,0,5000000,0],['branch_y180',0,180000,0,5000000,0,0],['branch_z180',0,0,180000,0,0,5000000],['combined_euler',90000,45000,-60000,2000000,-3000000,4000000]]; for (const [name,rx,ry,rz,tx,ty,tz] of cases) { dv.setBigInt64(pos+0,BigInt(tx),true); dv.setBigInt64(pos+8,BigInt(ty),true); dv.setBigInt64(pos+16,BigInt(tz),true); dv.setBigInt64(rot+0,BigInt(rx),true); dv.setBigInt64(rot+8,BigInt(ry),true); dv.setBigInt64(rot+16,BigInt(rz),true); ex.puppy_kin_euler_pose(BigInt(pos),BigInt(rot),BigInt(pose)); const md=Number(ex.puppy_gpu_pack_delta(BigInt(out),BigInt(pose))); if (md!==3) return fail(name+':mode='+md); const qx=dv.getFloat32(out+4,true), qy=dv.getFloat32(out+8,true), qz=dv.getFloat32(out+12,true), qw=dv.getFloat32(out+16,true); const n2=qx*qx+qy*qy+qz*qz+qw*qw; if (Math.abs(n2-1)>1e-4) return fail(name+':norm='+n2); const m=[0,1,2,3,4,5,6,7,8].map(i=>Number(dv.getBigInt64(pose+i*8,true))/1e6); const vx=1.0, vy=-0.7, vz=0.4; const mx=m[0]*vx+m[1]*vy+m[2]*vz, my=m[3]*vx+m[4]*vy+m[5]*vz, mz=m[6]*vx+m[7]*vy+m[8]*vz; const cx=qy*vz-qz*vy+qw*vx, cy=qz*vx-qx*vz+qw*vy, cz=qx*vy-qy*vx+qw*vz; const rxv=vx+2*(qy*cz-qz*cy), ryv=vy+2*(qz*cx-qx*cz), rzv=vz+2*(qx*cy-qy*cx); if (Math.abs(rxv-mx)>1e-3 || Math.abs(ryv-my)>1e-3 || Math.abs(rzv-mz)>1e-3) return fail(name+':rot'); if (Math.abs(dv.getFloat32(out+20,true)-tx/1e9)>1e-5 || Math.abs(dv.getFloat32(out+24,true)-ty/1e9)>1e-5 || Math.abs(dv.getFloat32(out+28,true)-tz/1e9)>1e-5) return fail(name+':tr'); } ex.m_reset(mk); return {ok:true,msg:'ok'}; })()");
    ft_ok(j_value(j_get(quat_res,"ok")),m_cat("pure-i64 puppy_gpu_pack_delta passed: ",j_string(quat_res,"msg")));

    let close_ok=j_value(chrome_eval("(() => { const viz=window.__puppyViz; if (viz.state.rafId) { cancelAnimationFrame(viz.state.rafId); viz.state.rafId=0; } viz.state.fatal=true; return Number(viz.exports.puppy_web_close())===0; })()"));
    ft_ok(close_ok,"puppy_web_close succeeds cleanly after staged open");

    image_free(img0);
    image_free(img1);
    image_free(img2);
    image_free(img_rst);
    return 0;
}

fn embed_faceted_doc() {
    return tc_json("{\"version\":4,\"revision\":1,\"selectedPath\":[1],\"items\":[{\"id\":\"part-box\",\"type\":\"part\",\"name\":\"FacetBox\",\"color\":\"#4a7eb5\",\"material\":\"aluminum\",\"data\":{\"cad\":{\"nodes\":[{\"id\":\"p-xy\",\"type\":\"referencePlane\",\"name\":\"XY\",\"plane\":\"XY\"},{\"id\":\"f-box\",\"type\":\"faceted\",\"name\":\"BoxBody\",\"operation\":\"newBody\",\"import\":{\"format\":\"step-faceted-v1\",\"file\":\"box.step\",\"sha256\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"entity\":1,\"name\":\"BoxBody\"},\"vertices\":[[0,0,0],[20,0,0],[20,15,0],[0,15,0],[0,0,10],[20,0,10],[20,15,10],[0,15,10]],\"triangles\":[0,2,1,0,3,2,4,5,6,4,6,7,0,1,5,0,5,4,3,6,2,3,7,6,0,4,7,0,7,3,1,2,6,1,6,5]}]}}},{\"id\":\"asm-fac\",\"type\":\"assembly\",\"name\":\"FacetAsm\",\"data\":{\"instances\":[{\"id\":\"base-1\",\"name\":\"BaseBox\",\"partId\":\"part-box\",\"color\":\"#4a7eb5\",\"transform\":{\"translation\":{\"x\":0,\"y\":0,\"z\":0},\"rotation\":{\"x\":0,\"y\":0,\"z\":0},\"scale\":{\"x\":1,\"y\":1,\"z\":1}}},{\"id\":\"arm-1\",\"name\":\"ArmBox\",\"partId\":\"part-box\",\"color\":\"#e07846\",\"transform\":{\"translation\":{\"x\":25,\"y\":0,\"z\":0},\"rotation\":{\"x\":0,\"y\":0,\"z\":0},\"scale\":{\"x\":1,\"y\":1,\"z\":1}}},{\"id\":\"mir-1\",\"name\":\"MirrorBox\",\"partId\":\"part-box\",\"color\":\"#3d855c\",\"transform\":{\"translation\":{\"x\":0,\"y\":25,\"z\":0},\"rotation\":{\"x\":0,\"y\":0,\"z\":0},\"scale\":{\"x\":-1,\"y\":1,\"z\":1}}}],\"connectors\":[{\"id\":\"c-base-h\",\"instanceId\":\"base-1\",\"position\":{\"x\":20,\"y\":7.5,\"z\":5},\"rotation\":{\"x\":0,\"y\":0,\"z\":0}},{\"id\":\"c-arm-h\",\"instanceId\":\"arm-1\",\"position\":{\"x\":0,\"y\":7.5,\"z\":5},\"rotation\":{\"x\":0,\"y\":0,\"z\":0}}],\"mates\":[{\"id\":\"mate-hinge\",\"type\":\"revolute\",\"a\":{\"instanceId\":\"base-1\",\"connectorId\":\"c-base-h\"},\"b\":{\"instanceId\":\"arm-1\",\"connectorId\":\"c-arm-h\"}}],\"actuators\":[{\"id\":\"srv-hinge\",\"type\":\"servo\",\"mateId\":\"mate-hinge\",\"homeDeg\":0,\"minDeg\":-90,\"maxDeg\":90}],\"animations\":[{\"id\":\"anim-swing\",\"name\":\"Swing\",\"durationMs\":1000,\"fps\":60,\"loop\":true,\"tracks\":[{\"mateId\":\"mate-hinge\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":90}]}]}]}}],\"mechanical\":{\"rules\":{\"checkCables\":false,\"minCableBendRadiusMm\":3},\"interfaces\":[{\"id\":\"if-box-a\",\"partId\":\"part-box\",\"name\":\"PortA\",\"kind\":\"cable_port\",\"role\":\"port\",\"connectorType\":\"JST-XH-2\",\"required\":false,\"origin\":{\"x\":10,\"y\":0,\"z\":5},\"axis\":{\"x\":0,\"y\":-1,\"z\":0},\"uAxis\":{\"x\":1,\"y\":0,\"z\":0}}],\"connections\":[{\"id\":\"mc-fac-1\",\"name\":\"FacCable\",\"assemblyId\":\"asm-fac\",\"kind\":\"cable\",\"flex\":true,\"connectorType\":\"JST-XH-2\",\"diameterMm\":2.8,\"minBendRadiusMm\":3,\"bendMm\":25,\"color\":\"#ef4444\",\"minSlackMm\":0,\"lengthMm\":90,\"a\":{\"instanceId\":\"base-1\",\"interface\":\"PortA\"},\"b\":{\"instanceId\":\"arm-1\",\"interface\":\"PortA\"}}],\"jointTypes\":[]}}");
}

fn embed_faceted_html(doc) {
    let json_path=tc_write(tc_path("embed-faceted.json"),j_encode(doc));
    let pcad_path=tc_path("embed-faceted.pcad");
    let pack_args=ft_vec_new();
    ft_vec_push(pack_args,tc_editor);
    ft_vec_push(pack_args,"--pack");
    ft_vec_push(pack_args,json_path);
    ft_vec_push(pack_args,pcad_path);
    tc_run(pack_args,0);

    let html_path=tc_path("embed-faceted.html");
    let py=ft_find_exe("python3");
    ft_require(py,"python3 available");
    let viz_args=ft_vec_new();
    ft_vec_push(viz_args,py);
    ft_vec_push(viz_args,"tools/pack_t3_viz.py");
    ft_vec_push(viz_args,pcad_path);
    ft_vec_push(viz_args,html_path);
    ft_vec_push(viz_args,"--yaw");
    ft_vec_push(viz_args,"-35");
    ft_vec_push(viz_args,"--pitch");
    ft_vec_push(viz_args,"25");
    tc_run(viz_args,0);
    return html_path;
}

fn test_embed_exploded_ortho_closeup() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {ft_skip("puppycad.wasm not built");return 0;}
    let path=embed_faceted_html(embed_faceted_doc());
    chrome_open(exe,"embed-closeup",m_cat("file://",ft_path_abs(path)));
    embed_wait_ready();
    // Both parts move outside the original bounds. Looking down X, the
    // orange arm covers the blue base even at a zoom distance inside the gap.
    chrome_eval("(() => {const e=window.__puppyViz.exports; e.puppy_web_part_set_vis(2n,0n); e.puppy_web_set_explode_offset(0n,0n,60000000n,0n); e.puppy_web_set_explode_offset(1n,60000000n,60000000n,0n); e.puppy_web_set_explode(1000000n);})()");
    chrome_eval("(() => {const e=window.__puppyViz.exports; e.puppy_web_set_ortho(1n); e.puppy_web_standard_view(1n); e.puppy_web_vis_fit(); e.puppy_web_zoom(8n); e.puppy_web_draw_now();})()");
    let centre=chrome_eval("(() => {const r=document.querySelector('#puppycad-canvas').getBoundingClientRect(); return {x:Math.floor(r.x+r.width/2),y:Math.floor(r.y+r.height/2)};})()");
    let x=j_integer(centre,"x");let y=j_integer(centre,"y");
    let img=embed_shot("embed-exploded-closeup.png");
    let rgb=tc_pixel(img,x,y);
    image_free(img);
    ft_gt(rgb>>16,(rgb&255)+20,"nearest orange face remains visible at maximum zoom");
    // Exercise the packed host's touch mapping as well as native picking.
    chrome_eval("window.touchAt=(type,id,dx)=>{const c=document.querySelector('#puppycad-canvas'), r=c.getBoundingClientRect(); c.dispatchEvent(new PointerEvent('pointer'+type,{pointerType:'touch',pointerId:id,clientX:r.x+r.width/2+dx,clientY:r.y+r.height/2}));}; touchAt('down',1,0); touchAt('up',1,0)");
    embed_wait_input();
    let label=j_value(chrome_eval("window.__puppyViz.host.readCString(window.__puppyViz.exports.puppy_web_picked_label())"));
    ft_str_eq(label,"ArmBox","pick hits the visible face of the exploded part");
    let before=j_value(chrome_eval("(() => {const e=window.__puppyViz.exports; e.puppy_web_clear_pick(); e.puppy_web_vis_fit(); e.puppy_web_zoom(5n); e.puppy_web_draw_now(); return Number(e.puppy_zoom_val());})()"));
    chrome_eval("touchAt('down',1,-10); touchAt('down',2,10); touchAt('move',1,-70); touchAt('move',2,70); touchAt('up',2,70); touchAt('up',1,-70)");
    embed_wait_input();
    ft_lt(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_zoom_val())")),before,"pinch zooms while panning");
    ft_str_eq(j_value(chrome_eval("window.__puppyViz.host.readCString(window.__puppyViz.exports.puppy_web_picked_label())")),"","pinch never selects the first contact");
    return 0;
}

fn test_embed_exploded_pcb_pick() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {ft_skip("puppycad.wasm not built");return 0;}
    let doc=embed_faceted_doc();
    cg_j_set(doc,"electrical",tc_load(tc_fixture("project/netlist.json")));
    cg_j_text(tc_get(doc,"items/0"),"pcbBoardId","board-1");
    tc_set(doc,"items/0/data/cad/nodes/1/vertices",tc_json("[[0,0,0],[60,0,0],[60,40,0],[0,40,0],[0,0,1.6],[60,0,1.6],[60,40,1.6],[0,40,1.6]]"));
    tc_set(doc,"electrical/boards/0/placements/1/at",tc_json("[30,20]"));
    let path=embed_faceted_html(doc);
    chrome_open(exe,"embed-pcb-pick",m_cat("file://",ft_path_abs(path)));
    embed_wait_ready();
    // Hide the other boards and move the visible one 120 mm during explosion.
    chrome_eval("(() => {const e=window.__puppyViz.exports; e.puppy_web_part_set_vis(0n,0n); e.puppy_web_part_set_vis(2n,0n); e.puppy_web_set_explode_offset(1n,240000000n,0n,0n); e.puppy_web_set_explode(500000n);})()");
    chrome_eval("(() => {const e=window.__puppyViz.exports; e.puppy_web_set_ortho(1n); e.puppy_web_standard_view(2n); e.puppy_web_vis_fit(); e.puppy_web_zoom(8n); e.puppy_web_draw_now();})()");
    let centre=chrome_eval("(() => {const r=document.querySelector('#puppycad-canvas').getBoundingClientRect();return {x:Math.floor(r.x+r.width/2),y:Math.floor(r.y+r.height/2)};})()");
    let x=j_integer(centre,"x");let y=j_integer(centre,"y");
    embed_mouse("mousePressed","left",x,y);
    embed_mouse("mouseReleased","left",x,y);
    embed_wait_input();
    let label=j_value(chrome_eval("window.__puppyViz.host.readCString(window.__puppyViz.exports.puppy_web_picked_label())"));
    ft_ok(ft_p_starts(label,"U1"),m_cat("component follows exploded board, got ",label));
    chrome_eval("(() => {const e=window.__puppyViz.exports; e.puppy_web_clear_pick(); e.puppy_web_part_set_vis(1n,0n); e.puppy_web_draw_now();})()");
    embed_mouse("mousePressed","left",x,y);
    embed_mouse("mouseReleased","left",x,y);
    embed_wait_input();
    ft_str_eq(j_value(chrome_eval("window.__puppyViz.host.readCString(window.__puppyViz.exports.puppy_web_picked_label())")),"","hidden board ignores the tap");
    return 0;
}

fn test_embed_mode_faceted_staged_open() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {
        ft_skip("Run flexscript build --target wasm32 to create puppycad.wasm");
        return 0;
    }

    let html_path=embed_faceted_html(embed_faceted_doc());
    chrome_open(exe,"embed-faceted",m_cat("file://",ft_path_abs(html_path)));
    embed_wait_ready();
    ft_eq(j_value(chrome_eval("Number(window.__puppyViz.exports.puppy_web_part_count())")),3,"faceted staged open reports 3 parts");

    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_set_bg_rgb(240n,242n,245n,1n); ex.puppy_web_draw_now(); return 1; })()");
    embed_presented();
    ft_eq(j_integer(embed_reuses_scene("design"),"visible"),3,"all three solid parts are in the frame");
    let box=chrome_eval("(() => { const r=document.getElementById('puppycad-canvas').getBoundingClientRect(); return {x:Math.round(r.left),y:Math.round(r.top),w:Math.round(r.width),h:Math.round(r.height)}; })()");
    let bx=j_integer(box,"x");let by=j_integer(box,"y");let bw=j_integer(box,"w");let bh=j_integer(box,"h");
    let img0=embed_shot("embed-faceted-0.png");
    ft_gt(embed_count_red(img0,bx,by,bw,bh),10,"faceted staged open renders red flex cable");

    let hit=embed_find_interior(img0,bx,by,bw,bh,0xf0f2f5);
    embed_mouse("mousePressed","left",load64(hit),load64(hit+8));
    embed_mouse("mouseReleased","left",load64(hit),load64(hit+8));
    tc_wait(200);
    let lbl=j_value(chrome_eval("window.__puppyViz.host.readCString(window.__puppyViz.exports.puppy_web_picked_label())"));
    ft_ok(m_len(lbl)>0,"clicking faceted part returns picked label");

    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_clear_pick(); ex.puppy_web_part_set_vis(2n,0n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(200);
    let img_hide=embed_shot("embed-faceted-hide.png");
    ft_ok(!tc_region_equal(img0,img_hide,bx,by,bx+bw,by+bh),"hiding mirrored faceted part changes viewport");
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_vis_reset(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(200);
    let img_reset=embed_shot("embed-faceted-reset.png");
    ft_ok(tc_region_equal(img0,img_reset,bx,by,bx+bw,by+bh),"vis_reset restores mirrored faceted part");

    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_anim_set(0n,1000n,0n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(200);
    let img_anim=embed_shot("embed-faceted-anim.png");
    ft_ok(!tc_region_equal(img0,img_anim,bx,by,bx+bw,by+bh),"seeking revolute anim moves faceted parts");

    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_anim_stop(); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(200);
    let img_stop=embed_shot("embed-faceted-stop.png");
    ft_ok(tc_region_equal(img0,img_stop,bx,by,bx+bw,by+bh),"anim_stop restores faceted rest pose");

    let mem_res=chrome_eval("(() => { const viz=window.__puppyViz; const ex=viz.exports; if (viz.state.rafId) { cancelAnimationFrame(viz.state.rafId); viz.state.rafId=0; } ex.puppy_web_anim_set(0n,0n,1n); const realNow=performance.now.bind(performance); let fakeNow=realNow(); performance.now=()=>fakeNow; for (let i=0;i<5;i++) { fakeNow+=16; ex.puppy_motion_tick(); } ex.puppy_web_draw_now(); const startMem=ex.memory.buffer.byteLength; for (let i=0;i<600;i++) { fakeNow+=16; ex.puppy_motion_tick(); } const afterMem=ex.memory.buffer.byteLength; ex.puppy_web_anim_stop(); performance.now=realNow; return {startMem,afterMem}; })()");
    ft_eq(j_integer(mem_res,"afterMem"),j_integer(mem_res,"startMem"),"600 ticks on faceted staged open do not grow WASM memory");

    let quat_res=chrome_eval("(() => { const ex=window.__puppyViz.exports; const mem=ex.memory.buffer; const dv=new DataView(mem); const out=Number(ex.m_take(32n)); const pos=Number(ex.m_take(24n)); const rot=Number(ex.m_take(24n)); const pose=Number(ex.m_take(96n)); const mk=ex.m_mark(); const fail=(m)=>({ok:false,msg:m}); dv.setBigInt64(pose+0,1000000n,true); dv.setBigInt64(pose+32,1000000n,true); dv.setBigInt64(pose+64,1000000n,true); dv.setBigInt64(pose+8,0n,true); dv.setBigInt64(pose+16,0n,true); dv.setBigInt64(pose+24,0n,true); dv.setBigInt64(pose+40,0n,true); dv.setBigInt64(pose+48,0n,true); dv.setBigInt64(pose+56,0n,true); dv.setBigInt64(pose+72,0n,true); dv.setBigInt64(pose+80,0n,true); dv.setBigInt64(pose+88,0n,true); if (Number(ex.puppy_gpu_pack_delta(BigInt(out),BigInt(pose)))!==0) return fail('ident'); dv.setBigInt64(pose+72,12500000n,true); dv.setBigInt64(pose+80,-4000000n,true); dv.setBigInt64(pose+88,3250000n,true); if (Number(ex.puppy_gpu_pack_delta(BigInt(out),BigInt(pose)))!==2) return fail('trans'); if (Math.abs(dv.getFloat32(out+20,true)-0.0125)>1e-5 || Math.abs(dv.getFloat32(out+24,true)+0.004)>1e-5 || Math.abs(dv.getFloat32(out+28,true)-0.00325)>1e-5) return fail('trans-val'); const cases=[['tr_pos_90z',0,0,90000,1000000,2000000,3000000],['tr_pos_euler',15000,-25000,35000,-5000000,7000000,11000000],['branch_x180',180000,0,0,0,5000000,0],['branch_y180',0,180000,0,5000000,0,0],['branch_z180',0,0,180000,0,0,5000000],['combined_euler',90000,45000,-60000,2000000,-3000000,4000000]]; for (const [name,rx,ry,rz,tx,ty,tz] of cases) { dv.setBigInt64(pos+0,BigInt(tx),true); dv.setBigInt64(pos+8,BigInt(ty),true); dv.setBigInt64(pos+16,BigInt(tz),true); dv.setBigInt64(rot+0,BigInt(rx),true); dv.setBigInt64(rot+8,BigInt(ry),true); dv.setBigInt64(rot+16,BigInt(rz),true); ex.puppy_kin_euler_pose(BigInt(pos),BigInt(rot),BigInt(pose)); const md=Number(ex.puppy_gpu_pack_delta(BigInt(out),BigInt(pose))); if (md!==3) return fail(name+':mode='+md); const qx=dv.getFloat32(out+4,true), qy=dv.getFloat32(out+8,true), qz=dv.getFloat32(out+12,true), qw=dv.getFloat32(out+16,true); const n2=qx*qx+qy*qy+qz*qz+qw*qw; if (Math.abs(n2-1)>1e-4) return fail(name+':norm='+n2); const m=[0,1,2,3,4,5,6,7,8].map(i=>Number(dv.getBigInt64(pose+i*8,true))/1e6); const vx=1.0, vy=-0.7, vz=0.4; const mx=m[0]*vx+m[1]*vy+m[2]*vz, my=m[3]*vx+m[4]*vy+m[5]*vz, mz=m[6]*vx+m[7]*vy+m[8]*vz; const cx=qy*vz-qz*vy+qw*vx, cy=qz*vx-qx*vz+qw*vy, cz=qx*vy-qy*vx+qw*vz; const rxv=vx+2*(qy*cz-qz*cy), ryv=vy+2*(qz*cx-qx*cz), rzv=vz+2*(qx*cy-qy*cx); if (Math.abs(rxv-mx)>1e-3 || Math.abs(ryv-my)>1e-3 || Math.abs(rzv-mz)>1e-3) return fail(name+':rot'); if (Math.abs(dv.getFloat32(out+20,true)-tx/1e9)>1e-5 || Math.abs(dv.getFloat32(out+24,true)-ty/1e9)>1e-5 || Math.abs(dv.getFloat32(out+28,true)-tz/1e9)>1e-5) return fail(name+':tr'); } ex.m_reset(mk); return {ok:true,msg:'ok'}; })()");
    ft_ok(j_value(j_get(quat_res,"ok")),m_cat("pure-i64 puppy_gpu_pack_delta passed: ",j_string(quat_res,"msg")));

    let close_ok=j_value(chrome_eval("(() => { const viz=window.__puppyViz; if (viz.state.rafId) { cancelAnimationFrame(viz.state.rafId); viz.state.rafId=0; } viz.state.fatal=true; return Number(viz.exports.puppy_web_close())===0; })()"));
    ft_ok(close_ok,"puppy_web_close succeeds cleanly after faceted staged open");

    image_free(img0);
    image_free(img_hide);
    image_free(img_reset);
    image_free(img_anim);
    image_free(img_stop);
    return 0;
}

fn test_embed_phone_preview_and_repeated_facets() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {ft_skip("puppycad.wasm not built");return 0;}

    // Interleaved geometry spans multiple stage-2 chunks. Ranges, names and
    // bounds must stay in instance order when the prototype scratch is reused.
    let doc=embed_faceted_doc();
    let part=tc_copy(tc_get(doc,"items/0"));
    cg_j_set(part,"id",j_text("wide"));
    let verts=tc_get(part,"data/cad/nodes/1/vertices");
    let v=pc_first(verts);
    while v {
        let x=pc_first(v);
        if j_value(x)==20 {store64(x+8,27);}
        v=load64(v+24);
    }
    j_add(j_get(doc,"items"),0,part);
    let insts=j_array();
    let i=0;
    while i<168 {
        let inst=tc_copy(tc_get(doc,"items/1/data/instances/0"));
        cg_j_set(inst,"id",j_text(m_cat("slot-",m_int(i))));
        if i%2 {cg_j_set(inst,"partId",j_text("wide"));}
        cg_j_set(tc_get(inst,"transform/translation"),"x",j_number((i%14)*30));
        cg_j_set(tc_get(inst,"transform/translation"),"y",j_number((i/14)*22));
        j_add(insts,0,inst);
        i=i+1;
    }
    let data=tc_get(doc,"items/1/data");
    cg_j_set(data,"instances",insts);cg_j_set(data,"mates",j_array());
    cg_j_set(data,"connectors",j_array());cg_j_set(data,"animations",j_array());
    cg_j_set(doc,"mechanical",j_object());
    let path=embed_faceted_html(doc);
    let preview="<body><section data-puppycad-preview hidden><button data-open-3d>Load</button><p data-preview-error hidden></p></section>";
    let init="<script>Object.defineProperty(navigator,'userAgent',{value:'iPhone Safari'}); Object.defineProperty(window,'devicePixelRatio',{value:3}); window.started=0; const compile=WebAssembly.compile; WebAssembly.compile=(...args)=>{started++;return compile(...args)};</script>";
    tc_write(path,tc_substitute(tc_read(path),"<body>",m_cat(preview,init)));
    chrome_open(exe,"embed-phone",m_cat("file://",ft_path_abs(path)));
    let until=ft_proc_now_ms()+15000;
    let visible=0;
    while !visible && ft_proc_now_ms()<until {
        visible=j_value(chrome_eval("!!window.__puppyVizReady && !document.querySelector('[data-puppycad-preview]').hidden"));
        if !visible {tc_wait(100);}
    }
    ft_require(visible,"mobile preview appears before renderer startup");
    ft_eq(j_value(chrome_eval("window.started")),0,"no WASM compiled on phone navigation");
    chrome_eval("document.querySelector('[data-open-3d]').click(); true");
    embed_wait_ready();
    ft_eq(j_value(chrome_eval("window.started")),1,"one explicit launch");
    ft_ok(j_value(chrome_eval("(() => {const c=document.querySelector('canvas');return c.width<=1.5*c.clientWidth+1 && c.width*c.height<=801000 && !window.__puppyViz.host.gl.getContextAttributes().antialias})()")),"bound the mobile backing store and disable multisampling");
    let ok=chrome_eval("(() => {const v=window.__puppyViz, cat=JSON.parse(v.host.readCString(v.exports.puppy_web_part_catalog_json()));return cat.length===168 && cat.every((p,i)=>p.id==='slot-'+i && p.first===i*36 && p.count===36 && p.bounds[1][0]-p.bounds[0][0]===(i%2 ? 27:20))})()");
    ft_ok(j_value(ok),"all faceted copies keep original ranges and sizes");
    chrome_eval("document.querySelector('canvas').dispatchEvent(new Event('webglcontextlost',{cancelable:true}));true");
    ft_ok(j_value(chrome_eval("!document.querySelector('[data-puppycad-preview]').hidden && document.querySelector('[data-open-3d]').hidden && !document.querySelector('[data-preview-error]').hidden")),"the preview is still usable after context loss");
    return 0;
}

fn test_embed_faceted_part_restores_full_arrays() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {ft_skip("puppycad.wasm not built");return 0;}
    // A standalone part goes through the general mesher, not the assembly uploader.
    let doc=embed_faceted_doc();
    cg_j_set(doc,"selectedPath",tc_json("[0]"));
    let path=embed_faceted_html(doc);
    chrome_open(exe,"embed-faceted-part",m_cat("file://",ft_path_abs(path)));
    embed_wait_ready();
    let arrays=chrome_eval("(() => {const e=window.__puppyViz.exports;const doc=e.puppy_project_ro(), item=e.cad_project_item(doc), host=window.__puppyViz.host; const get=(p,k)=>e.j_get(p,host.allocCString(k));const nd=e.pc_first(get(get(get(item,'data'),'cad'),'nodes'));const shape=new DataView(e.memory.buffer).getBigInt64(Number(nd)+24,true);return [Number(e.cg_j_count(get(shape,'vertices'))),Number(e.cg_j_count(get(shape,'triangles')))]})()");
    tc_expect(arrays,tc_json("[8,36]"),"fallback mesher can still read both complete arrays");
    return 0;
}
