// Hardware integration data lives outside the repository. Open only test
// copies. Set PUPPYCAD_TEST_HARDWARE=1 to require these local projects.
import "live.flex";

fn hw_setup(screen) {
    let flag=ft_getenv("PUPPYCAD_TEST_HARDWARE");
    if flag && m_eq(flag,"1") {ui_setup(screen);return 1;}
    ft_skip("requires local hardware projects (PUPPYCAD_TEST_HARDWARE=1)");
    return 0;
}

fn hw_cleanup() {
    if xv_server {return live_cleanup();}
    return 0;
}

fn hw_project(name,copy) {
    let root=ft_getenv("PUPPYCAD_HARDWARE_DIR");
    if !root || !load8(root) {root="workdir";}
    let src=ft_path_join(root,name);
    ft_require(ft_isreg(src),m_cat("required hardware fixture missing: ",src));
    return tc_copy_file(src,tc_path(copy));
}

fn hw_robot() {return hw_project("puppybot.pcad","puppybot.pcad");}
fn hw_cm5() {return hw_project("puppybot-designs/cm5-stack/puppybot-cm5.pcad","puppybot-cm5.pcad");}
