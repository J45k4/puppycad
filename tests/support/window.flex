import "display.flex";
import "images.flex";
import "render";

global ui_x11=0;
global ui_xtest=0;
global ui_dpy=0;
global ui_root=0;
global ui_win=0;
global ui_pid=0;
global ui_ffi=0;

fn ui_x(name) {
    let p=ffi_symbol(ui_x11,name);
    if !p {ft_require(0,m_cat("missing Xlib symbol ",name));}
    return p;
}

fn ui_sync(ms) {
    ffi_call(ui_x("XSync"),ui_dpy,0,0,0,0,0);
    if ms {tc_wait(ms);}
    return 0;
}

fn ui_setup(screen) {
    xv_setup(screen);
    ui_x11=ffi_open("libX11.so.6");ui_xtest=ffi_open("libXtst.so.6");
    ft_require(ui_x11 && ui_xtest,"X11 and XTest libraries");
    ui_ffi=ffi_words_context();ft_require(ui_ffi,"FFI adapter");
    ffi_call(ui_x("XSetAuthorization"),"MIT-MAGIC-COOKIE-1",18,xv_cookie,16,0,0);
    let deadline=ft_proc_now_ms()+5000;
    while !ui_dpy && ft_proc_now_ms()<deadline {
        ui_dpy=ffi_call(ui_x("XOpenDisplay"),xv_display,0,0,0,0,0);
        if !ui_dpy {tc_wait(25);}
    }
    ft_require(ui_dpy,"authenticate with private Xvfb");
    ui_root=ffi_call(ui_x("XDefaultRootWindow"),ui_dpy,0,0,0,0,0);
    return 0;
}

fn ui_stop() {
    tc_stop(ui_pid);ui_pid=0;ui_win=0;
    return 0;
}

fn ui_cleanup() {
    ui_stop();
    if ui_dpy {ffi_call(ui_x("XCloseDisplay"),ui_dpy,0,0,0,0,0);ui_dpy=0;}
    ffi_words_free(ui_ffi);
    if im_context {image_context_free(im_context);im_context=0;}
    return xv_cleanup();
}

fn ui_name(win) {
    let name=m_take(8);store64(name,0);
    if !ffi_call_i32(ui_x("XFetchName"),ui_dpy,win,name,0,0,0) || !load64(name) {return "";}
    let text=m_slice(load64(name),m_len(load64(name)));
    ffi_call(ui_x("XFree"),load64(name),0,0,0,0,0);
    return text;
}

fn ui_title() {return ui_name(ui_win);}

fn ui_find(ready) {
    // SDL creates and destroys probe windows during startup. Keep the tree
    // stable until the window names have been copied.
    ffi_call(ui_x("XGrabServer"),ui_dpy,0,0,0,0,0);
    let info=ft_p_zero(m_take(32),32);
    let win=0;
    if ffi_call_i32(ui_x("XQueryTree"),ui_dpy,ui_root,info,info+8,info+16,info+24) {
        let windows=load64(info+16);let i=0;
        while i<load64(info+24) {
            let child=load64(windows+i*8);
            let name=ui_name(child);
            if load8(name) && ft_p_has(name,ready) {win=child;}
            i=i+1;
        }
        if windows {ffi_call(ui_x("XFree"),windows,0,0,0,0,0);}
    }
    ffi_call(ui_x("XUngrabServer"),ui_dpy,0,0,0,0,0);ui_sync(0);
    return win;
}

fn ui_verify(wanted) {return ui_verify_with_timeout(wanted,4500);}
fn ui_verify_with_timeout(wanted,timeout_ms) {
    let deadline=ft_proc_now_ms()+timeout_ms;
    let actual=ui_title();
    while !ft_p_has(actual,wanted) && ft_proc_now_ms()<deadline {
        tc_wait(25);actual=ui_title();
    }
    if !ft_p_has(actual,wanted) {
        image_free(ui_frame("failed-window.png"));
        ft_require(0,ft_p_cat3(m_cat("expected window title containing ",wanted)," but saw ",actual));
    }
    ft_str_has(actual,wanted,"window title");
    return 0;
}

fn ui_key_event(code,down) {
    ffi_call(ffi_symbol(ui_xtest,"XTestFakeKeyEvent"),ui_dpy,code,down,0,0,0);
    return 0;
}

fn ui_chord(text) {
    let i=0;
    while load8(text+i) && load8(text+i)!=43 {i=i+1;}
    let symbol=ffi_call(ui_x("XStringToKeysym"),m_slice(text,i),0,0,0,0,0);
    let code=ffi_call_u32(ui_x("XKeysymToKeycode"),ui_dpy,symbol,0,0,0,0)&255;
    ft_require(code,m_cat("keyboard mapping for ",text));
    ui_key_event(code,1);
    if load8(text+i) {ui_chord(text+i+1);}
    ui_key_event(code,0);
    return 0;
}

fn ui_key(text) {ui_chord(text);return ui_sync(75);}

fn ui_type(text) {
    let i=0;
    while load8(text+i) {
        let c=load8(text+i);let stroke=m_slice(text+i,1);
        if c==46 {stroke="period";}
        else if c==45 {stroke="minus";}
        else if c==32 {stroke="space";}
        else if c==61 {stroke="equal";}
        else if c==35 {stroke="Shift_L+3";}
        else if c==43 {stroke="Shift_L+equal";}
        else if c==42 {stroke="Shift_L+8";}
        ui_key(stroke);i=i+1;
    }
    return 0;
}

fn ui_open(path,ready,tree) {
    let args=0;if path {args=ft_vec_push(tc_cmd(""),path);}
    return ui_open_args(args,ready,tree);
}

fn ui_open_args(args,ready,tree) {
    ft_require(!ui_pid,"close previous editor before opening another");
    if args {ui_pid=tc_start(args,0,-1,-1);}
    else {ui_pid=tc_start(ft_vec_push(ft_vec_new(),ft_path_abs("run.sh")),tc_dir,-1,-1);}
    let deadline=ft_proc_now_ms()+15000;
    // The launcher rebuilds the whole editor before opening the window.
    // Ordinary GUI tests start the installed executable directly.
    if !args {deadline=ft_proc_now_ms()+120000;}
    while !ui_win && ft_proc_now_ms()<deadline {
        ui_win=ui_find(ready);
        if !ui_win {
            ft_require(tc_reap(ui_pid,0)== -1,"editor still running");
            tc_wait(30);
        }
    }
    if !ui_win {
        let other=ui_find("");
        if other {m_print(2,ui_name(other));}
        ft_require(0,m_cat("editor did not open: ",ready));
    }
    ffi_call(ui_x("XSetInputFocus"),ui_dpy,ui_win,2,0,0,0);
    ui_sync(140);
    if !tree {ui_key("F3");}
    return 0;
}

fn ui_closed() {
    // An active sketch tool consumes Escape and returns to selection first.
    let status=tc_reap(ui_pid,210);
    if status== -1 {
        if ui_find("Click a sketch region to select")==ui_win {ui_key("Escape");}
        status=tc_reap(ui_pid,3000);
    }
    if status== -1 {m_print(2,ui_title());m_print(2,"\n");image_free(ui_frame("failed-close.png"));}
    ft_require_eq(status,0,"editor closed normally");
    ui_pid=0;ui_win=0;
    return 0;
}

fn ui_resize(w,h) {
    ffi_call(ui_x("XResizeWindow"),ui_dpy,ui_win,w,h,0,0);
    return ui_sync(220);
}

fn ui_pointer(x,y) {
    let a=ft_p_zero(m_take(72),72);
    store64(a,ui_dpy);store64(a+16,ui_win);store64(a+56,x);store64(a+64,y);
    ffi_words_call(ui_ffi,ui_x("XWarpPointer"),a,9);
    return 0;
}

fn ui_button(button,down) {
    ffi_call(ffi_symbol(ui_xtest,"XTestFakeButtonEvent"),ui_dpy,button,down,0,0,0);
    return 0;
}

fn ui_clicks(x,y,button,n) {
    ui_pointer(x,y);
    while n>0 {ui_button(button,1);ui_button(button,0);n=n-1;}
    return ui_sync(110);
}

fn ui_click(x,y) {return ui_clicks(x,y,1,1);}

fn ui_drag_begin(button,x,y) {
    ui_pointer(x,y);ui_sync(120);ui_button(button,1);return ui_sync(120);
}

fn ui_drag_end(button) {ui_button(button,0);return ui_sync(120);}

fn ui_drag(button,x,y,tx,ty) {
    ui_drag_begin(button,x,y);ui_pointer(tx,ty);ui_sync(130);return ui_drag_end(button);
}

fn ui_frame(name) {
    ui_sync(0);
    let attr=ft_p_zero(m_take(160),160);
    ft_require(ffi_call_i32(ui_x("XGetWindowAttributes"),ui_dpy,ui_win,attr,0,0,0),"read window size");
    let w=load64(attr+8)&0xffffffff;let h=load64(attr+8)>>32;
    let args=ft_p_zero(m_take(64),64);
    store64(args,ui_dpy);store64(args+8,ui_win);store64(args+32,w);store64(args+40,h);
    store64(args+48,-1);store64(args+56,2);
    let input=ffi_words_call(ui_ffi,ui_x("XGetImage"),args,8);
    ft_require(input && (load64(input+48)&0xffffffff)==32,"32-bit Xvfb frame");
    let src=load64(input+16);let stride=load64(input+40)>>32;
    let img=image_create(tc_images(),w,h,0);ft_require(img,"capture buffer");
    let y=0;
    while y<h {
        let x=0;let p=src+y*stride;let q=image_pixels(img)+image_stride(img)*y;
        while x<w {
            store8(q,load8(p+2));store8(q+1,load8(p+1));store8(q+2,load8(p));store8(q+3,255);
            p=p+4;q=q+4;x=x+1;
        }
        y=y+1;
    }
    ffi_call(ui_x("XDestroyImage"),input,0,0,0,0,0);
    if name {tc_image_save(img,ft_path_join("workdir/flexscript",name));}
    return img;
}

fn ui_hold(stroke,down) {
    let symbol=ffi_call(ui_x("XStringToKeysym"),stroke,0,0,0,0,0);
    let code=ffi_call_u32(ui_x("XKeysymToKeycode"),ui_dpy,symbol,0,0,0,0)&255;
    ft_require(code,stroke);ui_key_event(code,down);return ui_sync(0);
}
