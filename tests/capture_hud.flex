// Headless tests for native Flexscript Capture HUD (--hud) and multi-pane rendering.
import "support/display.flex";
import "support/images.flex";

fn before_all() {
    xv_setup("1280x800x24");
    ft_setenv("PUPPYCAD_LIVE_DISABLE","1");
    return 0;
}

fn after_all() {
    if im_context {image_context_free(im_context);}
    return xv_cleanup();
}

fn make_hud_arm_doc() {
    let doc=tc_load(tc_arm);
    cg_j_set(doc,"selectedPath",tc_json("[2]"));
    cg_j_set(tc_data(doc),"animations",tc_json("[{\"id\":\"test-cycle\",\"name\":\"Cycle\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"mate-elbow\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":500,\"angle\":60},{\"t\":1000,\"angle\":0}]}]}]"));
    return tc_write(tc_path("hud-arm.pcad"),j_encode(doc));
}

fn test_hud_single_frame_dual_pane_and_telemetry() {
    let source=make_hud_arm_doc();
    let hud_json="{\"title\":\"HUD Smoke Test\",\"width\":960,\"height\":540,\"animation\":\"Cycle\",\"badge\":\"ACTIVE\",\"badgeColor\":\"#15805c\",\"flowPrefix\":\"Flow:\",\"flowSteps\":[\"Base\",\"Elbow\"],\"panes\":[{\"title\":\"Full Iso\",\"yaw\":38,\"pitch\":24,\"zoom\":200,\"legend\":[{\"color\":\"#66ad94\",\"label\":\"Arm\"}]},{\"title\":\"Top Ortho (Filtered)\",\"yaw\":0,\"pitch\":89,\"orthographic\":true,\"zoom\":200,\"hide\":[\"Base\"],\"footerLeft\":\"Filtered view\",\"footerRight\":\"Ortho\"}],\"telemetry\":[{\"title\":\"Elbow Joint\",\"mateId\":\"mate-elbow\",\"min\":0,\"max\":60,\"accent\":\"#d6601e\",\"showTurns\":true,\"turnsSuffix\":\"turn\",\"subtitle\":\"Solved mate angle\"}]}";
    let hud_path=tc_write(tc_path("smoke.hud.json"),hud_json);
    let out_png=tc_path("hud-smoke.png");
    let meta=tc_render(source,out_png,m_cat(m_cat("--hud ",hud_path)," --at 500"));
    ft_eq(j_integer(meta,"width"),960,"HUD PNG width");
    ft_eq(j_integer(meta,"height"),540,"HUD PNG height");
    ft_eq(j_integer(meta,"atMs"),500,"HUD timestamp echoed");
    ft_gt(tc_file_size(out_png),10000,"HUD PNG non-empty");
    let img=tc_image_read(out_png);
    // Header white background vs non-white badge/title pixels
    let hdr_bg=tc_pixel(img,10,5);
    let hdr_nonbg=960*76-tc_count_pixels(img,0,0,960,76,hdr_bg,8);
    ft_gt(hdr_nonbg,800,"header draws title, badge, and flow steps");
    // Telemetry footer card draws text and progress fill
    let ftr_bg=tc_pixel(img,5,535);
    let ftr_nonbg=960*104-tc_count_pixels(img,0,436,960,104,ftr_bg,8);
    ft_gt(ftr_nonbg,2000,"telemetry card renders text and bar");
    // Left and right panes must differ (different camera + hide filter)
    let vp_bg=tc_pixel(img,25,130);
    let left_ink=400*280-tc_count_pixels(img,25,125,400,280,vp_bg,6);
    let right_ink=400*280-tc_count_pixels(img,500,125,400,280,vp_bg,6);
    ft_gt(left_ink,500,"left pane renders geometry");
    ft_gt(right_ink,200,"right pane renders filtered geometry");
    ft_ok(left_ink!=right_ink,"left and right panes render distinct views");
    tc_image_save(img,"workdir/render-hud-test.png");
    image_free(img);
    return 0;
}

fn test_hud_timeline_recording_frames_and_gif() {
    let source=make_hud_arm_doc();
    let hud_json="{\"title\":\"Timeline Test\",\"width\":640,\"height\":420,\"fps\":12,\"gifFps\":12,\"gifWidth\":480,\"animation\":\"Cycle\",\"panes\":[{\"title\":\"Cutaway\",\"yaw\":35,\"pitch\":24,\"zoom\":190}],\"telemetry\":[{\"title\":\"Elbow\",\"mateId\":\"mate-elbow\",\"min\":0,\"max\":60,\"accent\":\"#15805c\"}],\"timeline\":[{\"fromMs\":0,\"toMs\":500,\"frames\":4,\"badge\":\"FWD\",\"badgeColor\":\"#15805c\"},{\"atMs\":500,\"frames\":2,\"badge\":\"HOLD\",\"badgeColor\":\"#1c5d99\"},{\"fromMs\":500,\"toMs\":0,\"frames\":4,\"badge\":\"REV\",\"badgeColor\":\"#cc661d\"}]}";
    let hud_path=tc_write(tc_path("timeline.hud.json"),hud_json);
    let frames=tc_path("hud-frames");
    let meta=tc_render(source,frames,m_cat("--record --hud ",hud_path));
    ft_eq(j_integer(meta,"frames"),10,"total timeline frames");
    let files=ft_dir_entries(frames);
    ft_require_eq(ft_vec_len(files),10,"ten PNG frames written");
    let gif=tc_path("hud.gif");
    let gmeta=tc_render(source,gif,m_cat("--hud ",hud_path));
    ft_eq(j_integer(gmeta,"frames"),10,"GIF timeline frames");
    ft_gt(tc_file_size(gif),5000,"GIF non-empty");
    let raw=tc_read(gif);
    ft_bytes_eq(raw,"GIF",3,"GIF header");
    return 0;
}
