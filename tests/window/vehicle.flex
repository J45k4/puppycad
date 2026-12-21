import "../support/live.flex";
import "../support/vehicle.flex";

fn before_all() {return ui_setup("1920x1200x24");}
fn after_all() {return ui_cleanup();}
fn vv_status() {
    let v=j_get(tc_output(live_cmd("status"),0),"viewMode");
    ft_require(v,"View mode is active");
    ft_require(!j_get(v,"error"),m_cat("vehicle preview failed ",j_string(v,"error")));
    return v;
}
fn vv_at(ms) {
    // The live socket can be served between two queued pointer events.
    // Observe the requested time before checking solver or screen state.
    let until=ft_proc_now_ms()+6000;let state=vv_status();
    while j_integer(j_get(state,"vehicle"),"timeMs")!=ms && ft_proc_now_ms()<until {
        ui_sync(30);state=vv_status();
    }
    ft_require_eq(j_integer(j_get(state,"vehicle"),"timeMs"),ms,"reached paused study time");
    // One further event loop iteration presents the software-rendered frame.
    ui_sync(30);return j_get(vv_status(),"vehicle");
}
fn vv_open(path) {
    ui_open_args(ft_vec_push(tc_cmd("--view-mode"),path),"View mode",1);
    ffi_call(ui_x("XMoveWindow"),ui_dpy,ui_win,0,0,0,0);
    return ui_resize(1280,800);
}
fn vv_close() {
    ui_key("Escape");ui_verify("View mode");ft_ok(!j_get(vv_status(),"vehicle"),"back to ordinary controls");
    ui_key("Escape");ui_verify("Assembly");ui_key("Escape");return ui_closed();
}
fn test_vehicle_dock_replay_posts_and_undo_safety() {
    let path=tc_copy_file(vt_fixture(),tc_path("four-post.pcad"));
    vv_open(path);
    let initial=j_get(tc_output(live_cmd("inspect"),0),"document");
    // Open from the View mode toolbar. This fixture has no doors or named views.
    ui_click(1030,20);ui_verify("Suspension");
    tc_fields(vv_status(),"{\"study\":\"Bench\",\"running\":false}");
    let baseline=ui_frame(0);
    // Seek to 250 ms, forward, then back. Compare against a fresh CLI run
    // including the tire forces, spin, damper speed, acceleration and pose.
    ui_click(276,635);
    let sample=vt_run("{\"study\":\"Bench\",\"durationMs\":250}");
    tc_expect(vv_at(250),j_get(sample,"state"),"solver and UI timestamps agree");
    let client=rpc_open(live_args("--mcp --socket"));rpc_init(client);
    let args=tc_json("{\"kind\":\"vehicle\",\"spec\":{\"study\":\"Bench\",\"durationMs\":250}}");
    let result=rpc_call(client,"cad_analyze",args);rpc_close(client);
    tc_expect(j_get(result,"state"),j_get(sample,"state"),"MCP and CLI agree");
    let compat=rpc_open(ft_vec_push(ft_vec_new(),"mcp/puppycad_mcp.py"));rpc_init(compat);
    let alt=rpc_call(compat,"cad_analyze",args);rpc_close(compat);
    tc_expect(j_get(alt,"state"),j_get(sample,"state"),"compatibility bridge and CLI agree");
    let posed=ui_frame("vehicle-bench.png");
    ft_gt(tc_changed(baseline,posed,80,105,1100,550),600,"wheel movement is visible above the timeline");
    image_free(baseline);
    ui_click(1004,635);vv_at(950);ui_click(276,635);
    tc_expect(vv_at(250),j_get(sample,"state"),"deterministic checkpoint seek");
    let replay=ui_frame(0);
    ft_ok(tc_region_equal(posed,replay,100,120,1100,550),"same geometry after rewind");
    image_free(posed);image_free(replay);
    ui_click(180,704-100);
    ft_eq(j_integer(vv_at(270),"timeMs"),270,"single step advances 20 ms");
    ui_click(336,56);ui_verify("Manual rig");
    ui_clicks(285,745,1,2);ui_click(548,745);ui_sync(550);ui_key("space");
    let manual=vv_status();
    tc_fields(manual,"{\"study\":\"Manual rig\",\"running\":false}");
    vt_near(manual,"vehicle/wheels/FL/roadMm",20000000,1);
    vt_near(manual,"vehicle/wheels/FR/roadMm",-10000000,1);
    vt_near(manual,"vehicle/wheels/RL/roadMm",0,1);
    ft_gt(vt_num(manual,"vehicle/rollDeg"),100000,"corner commands roll the body");
    image_free(ui_frame("vehicle-posts.png"));
    let frames=tc_path("live-rig-frames");
    let opts=" --animation test-bench --frames 5 --clean --no-planes";
    let movie=tc_output(live_cmd(m_cat("record ",m_cat(frames,opts))),0);
    tc_fields(movie,"{\"ok\":true,\"frames\":5}");
    tc_expect(j_get(vv_status(),"vehicle"),j_get(manual,"vehicle"),"recording a saved study restores live post commands");
    let still=tc_path("live-rig-still.png");
    live_ok(tc_output(live_cmd(m_cat("screenshot ",m_cat(still," --animation test-bench --at 300 --clean --no-planes"))),0));
    ft_ok(tc_files_same(still,ft_path_join(frames,"frame-0001.png")),"live still and recorded frame agree");
    tc_expect(j_get(vv_status(),"vehicle"),j_get(manual,"vehicle"),"screenshot restores live post commands");
    let active=tc_path("active-rig.png");let repeat=tc_path("replayed-rig.png");
    live_ok(tc_output(live_cmd(m_cat("screenshot ",m_cat(active," --clean --no-planes"))),0));
    let shot=tc_json("{\"animation\":\"test-manual\",\"clean\":true,\"planes\":false}");
    cg_j_text(shot,"out",repeat);cg_j_int(shot,"at_ms",j_integer(j_get(manual,"vehicle"),"timeMs"));
    let camera=rpc_open(live_args("--mcp --socket"));rpc_init(camera);
    live_ok(rpc_call(camera,"cad_screenshot",shot));rpc_close(camera);
    ft_ok(tc_files_same(active,repeat),"MCP replays the operator's manual ramps through the requested time");
    tc_expect(j_get(vv_status(),"vehicle"),j_get(manual,"vehicle"),"capturing the same rig leaves the scene intact");
    ui_click(112,604);
    vt_near(vv_at(0),"wheels/FL/roadMm",0,1);
    let after=j_get(tc_output(live_cmd("inspect"),0),"document");
    tc_expect(initial,after,"manual control never edits saved mates or motion clips");
    ft_ok(tc_files_same(path,vt_fixture()),"disk model unchanged");
    return vv_close();
}
fn test_vehicle_still_and_recording_share_a_solver() {
    let base=tc_path("base.png");let pose=tc_path("pose.png");
    let opts="--clean --studio --no-planes --width 640 --height 480 --zoom 120 --animation test-bench";
    tc_render(vt_fixture(),base,m_cat(opts," --at 0"));
    tc_render(vt_fixture(),pose,m_cat(opts," --at 300"));
    ft_ok(!tc_files_same(base,pose),"clean capture includes articulation");
    let frames=tc_path("vehicle-frames");
    tc_render(vt_fixture(),frames,m_cat(opts," --record --frames 5"));
    ft_ok(tc_files_same(base,ft_path_join(frames,"frame-0000.png")),"initial recording matches static pose");
    ft_ok(tc_files_same(pose,ft_path_join(frames,"frame-0001.png")),"300 ms step matches independent rendering");
    return 0;
}
fn test_vehicle_hud_uses_physical_channels() {
    let hud=tc_write(tc_path("vehicle.hud.json"),"{\"title\":\"Ride study\",\"width\":800,\"height\":520,\"animation\":\"test-bench\",\"panes\":[{\"title\":\"Front rise\",\"zoom\":130}],\"telemetry\":[{\"title\":\"Front left load\",\"corner\":\"FL\",\"channel\":\"loadN\",\"unit\":\" N\",\"min\":0,\"max\":8000},{\"title\":\"Body roll\",\"channel\":\"rollDeg\",\"min\":-2,\"max\":2}]}");
    let base=tc_path("hud-rest.png");let moved=tc_path("hud-moved.png");
    tc_render(vt_fixture(),base,m_cat("--hud ",m_cat(hud," --at 0")));
    tc_render(vt_fixture(),moved,m_cat("--hud ",m_cat(hud," --at 250")));
    let a=tc_image_read(base);let b=tc_image_read(moved);
    ft_gt(tc_changed(a,b,24,128,772,369),150,"HUD model moves");
    ft_gt(tc_changed(a,b,24,422,775,508),150,"HUD telemetry changes");
    tc_image_save(b,"workdir/vehicle-hud-test.png");image_free(a);image_free(b);return 0;
}

fn test_opencar_replay_through_frame_contact_and_full_lock() {
    let source=tc_opencar("Rolling-Chassis.pcad.ir");if !source {return 0;}
    // Use the two-edge case from the convergence test. At the standard
    // 40 km/h only the lever strikes with the revised front end.
    let doc=tc_output(ft_vec_push(tc_cmd("--dump"),source),0);
    let clip=tc_named(tc_get(doc,"items/0/data/animations"),"Short hump");
    tc_set(clip,"vehicle/speedKmh",j_number(42));
    let path=tc_write(tc_path("steering-study.pcad"),j_encode(doc));
    vv_open(path);ui_key("s");ui_verify("Suspension");
    ui_click(180,56);ui_verify("Speed bump");ui_click(520,635);
    let impact=vv_at(1090);
    ft_gt(vt_num(impact,"wheels/RL/subframeForceN"),800000000,"rear support is loaded");
    vt_near(impact,"wheels/RL/loadN",0,1);
    let shot=ui_frame("vehicle-contact.png");
    ft_gt(tc_count_pixels(shot,80,170,1160,565,0xf39653,3),45,"orange road edge at unloaded tire");
    ft_gt(tc_count_pixels(shot,80,170,1160,565,0x58c4a4,3),100,"green road edge at loaded tire");
    ui_click(750,635);vv_at(1587);
    let trace=ui_frame(0);
    ft_gt(tc_count_pixels(trace,470,625,734,644,0xfb694f,3),45,"two subframe strike ticks");
    ft_gt(tc_count_pixels(trace,470,625,734,644,0xf8ac5b,3),250,"two tire lift intervals");
    image_free(trace);ui_click(430,635);
    let before=vv_at(895);
    vt_near(before,"energy/impactLossJ",0,1);
    let rewound=ui_frame(0);
    ft_eq(tc_count_pixels(rewound,470,625,734,644,0xfb694f,3),0,"future strikes disappear");
    image_free(rewound);
    ui_click(520,635);
    tc_expect(vv_at(1090),impact,"rewind and repeat first impact");
    let again=ui_frame(0);
    ft_ok(tc_region_equal(shot,again,90,120,1150,570),"identical tire, road and suspension after rewind");
    ft_ok(tc_region_equal(shot,again,20,625,1200,644),"restored event log ends at playhead");
    image_free(shot);image_free(again);
    ui_click(940,56);ui_verify("Full lock");ui_click(458,635);
    let lock=vv_at(850);
    let check=vt_analysis(path,"{\"study\":\"Full lock\",\"durationMs\":850}",0);
    tc_expect(lock,j_get(check,"state"),"solver and rig agree after alternating posts and steering input");
    vt_near(lock,"steerCommandDeg",32000000,1);
    ft_lt(vt_num(lock,"crankDeg"),31900000,"live gear has compliance");
    ft_gt(vt_num(lock,"wheels/FL/steerDeg")-vt_num(lock,"wheels/FR/steerDeg"),6000000,"steered inner wheel leads by over six degrees");
    image_free(ui_frame("vehicle-lock.png"));
    ui_click(1160,56);ui_verify("Short hump");ui_click(302,635);
    let hit=vv_at(595);
    ft_gt(vt_num(hit,"wheels/FL/wishboneForceN"),9000000000,"drop link hits wishbone");
    let hump=vt_analysis(path,"{\"study\":\"Short hump\",\"durationMs\":595}",0);
    tc_expect(hit,j_get(hump,"state"),"active contact agrees with CLI");
    ui_click(180,635);vv_at(341);ui_click(302,635);
    tc_expect(vv_at(595),hit,"restore the upper contact after rewind");
    let car=ui_frame("vehicle-wishbone.png");
    ui_click(865,20);ui_sync(120);
    tc_fields(vv_status(),"{\"linkView\":\"FL\"}");
    tc_expect(vv_at(595),hit,"isolating a link keeps the vehicle state");
    let detail=ui_frame("vehicle-link-view.png");
    ft_gt(tc_changed(car,detail,130,130,1080,565),10000,"focused corner has its own camera and visible parts");
    ft_gt(tc_count_pixels(detail,130,130,1080,565,0xf2b34e,38),400,"loaded drop link is highlighted");
    image_free(detail);
    ui_click(479,604);vv_at(591);
    ui_click(479,604);
    let lever=vv_at(316);
    vt_near(lever,"wheels/FL/barAngleDeg",vt_num(lever,"wheels/FL/minLeverDeg"),1);
    ui_click(580,604);
    let rod=vv_at(591);
    vt_near(rod,"wheels/FL/barAngleDeg",vt_num(rod,"wheels/FL/maxLeverDeg"),1);
    ui_click(580,604);vv_at(607);
    ui_click(580,604);vv_at(635);
    ui_click(580,604);vv_at(1077);
    ui_click(302,635);tc_expect(vv_at(595),hit,"jump ahead and rewind through two different stops");
    ui_click(819,20);ui_sync(160);
    tc_fields(vv_status(),"{\"linkView\":\"all\"}");
    let restored=ui_frame(0);
    ft_ok(tc_region_equal(car,restored,100,124,1110,555),"whole camera and assembly restored");
    image_free(car);image_free(restored);
    // The eleventh clip pages into the study bar. Grip is sampled at
    // the world positions of the contact patches as the car yaws.
    ui_click(1251,56);ui_verify("Split grip");ui_click(406,635);
    let braking=vv_at(1250);
    tc_fields(tc_get(braking,"wheels/FL"),"{\"brakeHolding\":true,\"friction\":0.18}");
    tc_fields(tc_get(braking,"wheels/FR"),"{\"brakeHolding\":false,\"friction\":0.9}");
    let locked=ui_frame("vehicle-split.png");
    ft_gt(tc_count_pixels(locked,80,170,1160,565,0x7290b8,42),1000,"two surface colours visible");
    ft_gt(tc_count_pixels(locked,210,625,411,646,0xf4b565,4),720,"front and rear brake hold rows");
    ui_click(796,635);let crossed=vv_at(2500);
    tc_fields(tc_get(crossed,"wheels/FL"),"{\"brakeHolding\":false,\"friction\":0.9}");
    ft_lt(vt_num(crossed,"yawDeg"),-40000000,"body yaw against a fixed road");
    ui_click(406,635);tc_expect(vv_at(1250),braking,"restore coupled brake constraints");
    let rollback=ui_frame(0);
    ft_ok(tc_region_equal(locked,rollback,40,130,1190,570),"repeat split road and chassis");
    ft_ok(tc_region_equal(locked,rollback,20,626,1190,646),"brake intervals restored on rewind");
    image_free(locked);image_free(rollback);
    return vv_close();
}

fn test_opencar_eps_rewind_across_loss_of_power() {
    let source=tc_opencar("Rolling-Chassis.pcad.ir");if !source {return 0;}
    let path=tc_copy_file(source,tc_path("eps-test.pcad.ir"));
    vv_open(path);ui_key("s");ui_verify("Suspension");
    ui_click(24,56);ui_verify("EPS effort");ui_click(24,56);ui_verify("EPS cut");
    ui_click(640,635);
    let after=vv_at(2500);
    tc_fields(j_get(after,"eps"),"{\"status\":\"powerLoss\",\"powered\":false}");
    vt_near(after,"eps/currentA",0,0);
    let cut=vt_analysis(source,"{\"study\":\"EPS cut\",\"durationMs\":2500}",0);
    tc_expect(after,j_get(cut,"state"),"seeking past a trip agrees with the CLI");
    image_free(ui_frame("vehicle-eps-cut.png"));
    ui_click(484,635);
    let before=vv_at(1875);
    tc_fields(j_get(before,"eps"),"{\"status\":\"assisting\",\"powered\":true}");
    ft_gt(vt_num(before,"eps/assistNm"),10000000,"rewind restores motor and controller");
    image_free(ui_frame("vehicle-eps.png"));
    ui_click(640,635);
    tc_expect(vv_at(2500),after,"current, winding temperature and fault survive checkpoint replay");
    return vv_close();
}

fn vv_hud_frame(path,hud,ms) {
    let dest=tc_path(m_cat(ms,"-eps.png"));
    let args=tc_args(ft_vec_push(ft_vec_push(tc_cmd("--render"),path),dest),"--clean --studio --no-planes --hud");
    tc_output(ft_vec_push(tc_args(ft_vec_push(args,hud),"--at"),ms),0);
    return tc_image_read(dest);
}
fn test_opencar_eps_hud_motor_channels() {
    let path=tc_opencar("Rolling-Chassis.pcad.ir");if !path {return 0;}
    let hud=tc_opencar("EPS.hud.json");
    let a=vv_hud_frame(path,hud,"2250");let b=vv_hud_frame(path,hud,"2310");
    ft_gt(tc_changed(a,b,280,800,780,890),100,"driver effort and assist change on power loss");
    ft_gt(tc_changed(a,b,1070,800,1570,890),100,"current and power no longer drawn");
    tc_image_save(b,"workdir/vehicle-eps-hud.png");
    image_free(a);image_free(b);return 0;
}
