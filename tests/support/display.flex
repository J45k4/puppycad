// Each GUI suite owns a private, authenticated Xvfb display. Never send input
// to the developer's desktop, even when flextest is launched from a GUI.
import "process.flex";

global xv_server=0;
global xv_display=0;
global xv_cookie=0;

fn xv_setup(screen) {
    tc_setup();
    let xvfb=ft_find_exe("Xvfb");
    if !ft_exists(xvfb) {xvfb="workdir/flexscript/headless/Xvfb";}
    let n=90+(syscall(39,0,0,0,0,0,0)%400);
    while ft_exists(m_cat("/tmp/.X11-unix/X",m_int(n))) || ft_exists(ft_p_cat3("/tmp/.X",m_int(n),"-lock")) {n=n+1;}
    xv_display=m_cat(":",m_int(n));
    let auth=tc_write(tc_path("auth"),"");
    xv_cookie=m_take(16);
    ft_require_eq(syscall(318,xv_cookie,16,0,0,0,0),16,"generate X11 authorization");
    let args=tc_args(ft_vec_new(),"xauth -f");
    ft_vec_push(args,auth);ft_vec_push(args,"add");ft_vec_push(args,xv_display);
    ft_vec_push(args,".");ft_vec_push(args,ft__p_hex(xv_cookie,16));
    tc_run(args,0);
    ft_setenv("DISPLAY",xv_display);ft_setenv("XAUTHORITY",auth);
    ft_setenv("WAYLAND_DISPLAY","");ft_setenv("WAYLAND_SOCKET","");
    ft_setenv("SDL_VIDEODRIVER","x11");ft_setenv("SDL_AUDIODRIVER","dummy");
    ft_setenv("LIBGL_ALWAYS_SOFTWARE","1");ft_setenv("GALLIUM_DRIVER","llvmpipe");ft_setenv("LP_NUM_THREADS","2");
    ft_setenv("PUPPYCAD_LIVE_REGISTRY",tc_path("active.json"));
    ft_setenv("PUPPYCAD_LIVE_SOCK",tc_path("editor.sock"));
    ft_setenv("PUPPYCAD_BIN",ft_path_abs(tc_editor));
    let server=ft_vec_push(ft_vec_new(),xvfb);
    ft_vec_push(server,xv_display);tc_args(server,"-screen 0");ft_vec_push(server,screen);
    tc_args(server,"-noreset -nolisten tcp -auth");ft_vec_push(server,auth);
    xv_server=tc_start(server,0,-1,-1);
    let socket=m_cat("/tmp/.X11-unix/X",m_int(n));
    let deadline=ft_proc_now_ms()+5000;
    while !ft_exists(socket) && ft_proc_now_ms()<deadline {tc_wait(20);}
    ft_require(ft_exists(socket) && tc_reap(xv_server,0)== -1,"Xvfb listening");
    return 0;
}

fn xv_cleanup() {
    tc_stop(xv_server);xv_server=0;
    return tc_cleanup();
}
