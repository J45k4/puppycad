import "live.flex";

fn drag_steps(x,y,tx,ty,steps,delay,settle,shot,capture_at) {
    ui_pointer(x,y);ui_sync(80);ui_button(1,1);ui_sync(100);
    let i=1;
    while i<=steps {
        let px=(x*(steps-i)+tx*i+steps/2)/steps;
        let py=(y*(steps-i)+ty*i+steps/2)/steps;
        ui_pointer(px,py);ui_sync(delay);
        if shot && i==capture_at {live_capture(shot,"{}");}
        i=i+1;
    }
    ui_button(1,0);ui_sync(0);
    tc_wait(settle);
    return 0;
}

fn drag_assembly(name) {
    live_save();return live_assembly(name);
}
