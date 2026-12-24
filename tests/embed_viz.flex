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

fn embed_shot(name) {
    let shot=chrome_call("Page.captureScreenshot",tc_json("{\"format\":\"png\"}"));
    let path=tc_path(name);
    tc_decode_image(j_string(shot,"data"),path);
    return tc_image_read(path);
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
    ft_require(found,"found interior non-background assembly pixel for click-pick");
    return cg_v(px,py,0);
}

fn test_embed_mode_orbit_pick_and_motion() {
    let exe=chrome_executable();
    if !exe {ft_skip("headless Chromium unavailable, set CHROME_BIN");return 0;}
    if !ft_isreg("workdir/flexscript/web/puppycad.wasm") {
        ft_skip("puppycad.wasm not built; run ./build.sh web");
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

    // Verify live explode offsets and restore.
    chrome_eval("(() => { const ex=window.__puppyViz.exports; ex.puppy_web_set_explode_offset(0n, 45000000n, 0n, 25000000n); ex.puppy_web_set_explode(1000000n); ex.puppy_web_draw_now(); return 1; })()");
    tc_wait(250);
    let exp_img=embed_shot("embed-explode.png");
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
