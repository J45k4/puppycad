import "support/display.flex";

fn before_all() {
    xv_setup("1280x800x24");
    ft_setenv("PUPPYCAD_LIVE_DISABLE","1");
    return 0;
}
fn after_all() {return xv_cleanup();}

fn physics_instances(args) {
    let report=tc_output(tc_cmd(args),0);
    ft_ok(j_value(j_get(report,"ok")),"simulation produced telemetry");
    tc_expect(j_get(report,"fault"),j_number(0),"no solver fault");
    return j_get(report,"instances");
}

fn test_physics_falling_cube() {
    let bodies=physics_instances("--simulate tests/fixtures/physics/falling-cube.pcad --animation Drop --duration 600");
    let height=cg_number(j_get(j_get(tc_at(bodies,0),"posMm"),"z"));
    ft_le(cg_abs(height),2000000,"cube settled within 2 mm of floor");
    return 0;
}

fn test_physics_passive_wheel_rolls() {
    let bodies=physics_instances("--simulate tests/fixtures/physics/rear-drive.pcad --animation Drive --duration 1200");
    let chassis=pc_find(bodies,"inst-chassis");let front=pc_find(bodies,"inst-fl");
    ft_require(chassis && front,"chassis and left front wheel present");
    let x=cg_number(j_get(j_get(chassis,"posMm"),"x"));
    let vx=cg_number(j_get(j_get(chassis,"velMmPerSec"),"x"));
    let wy=cg_number(j_get(j_get(front,"omegaRadPerSec"),"y"));
    ft_gt(x,150000000,"rear drive moves chassis forward over 150 mm");
    ft_gt(wy,4000000,"passive front wheel rotates above 4 rad/s");
    let speed=cg_abs(vx);if speed<1000000 {speed=1000000;}
    ft_lt(cg_abs(vx-wy*34)*5,speed,"less than 20 percent slip with 34 mm wheel radius");
    return 0;
}

fn test_physics_capture_drive() {
    let path=tc_path("drive.gif");
    let result=tc_render("tests/fixtures/physics/rear-drive.pcad",path,"--clean --studio --grid --animation Drive --frames 12 --fps 12");
    ft_eq(j_integer(result,"frames"),12,"rendered drive frames");
    ft_gt(tc_file_size(path),10000,"rendered drive GIF");
    ft_bytes_eq(tc_read(path),"GIF",3,"valid GIF header");
    return 0;
}
