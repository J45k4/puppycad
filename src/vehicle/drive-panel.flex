import "driving.flex";

fn veh_drive_hint(d) {
    if !d {return "Unable to start";}
    let status=load64(d+VDR_STATUS);
    if status==1 {return "Finished  ·  All five gates clear";}
    if status==2 {return m_cat("Cone strike  ·  Gate ",m_int((load64(d+VDR_HIT)+1)/2));}
    if status==3 {return "Missed gate";}
    if status==4 {return "Outside the course";}
    if status==5 {return "Past the stop box";}
    if status==6 {return "Time limit reached";}
    if !puppy_motion_playing {
        if !puppy_motion_time_ms {return "Ready  ·  Press W or run the demo";}
        return "Paused  ·  Space to resume";
    }
    let i=load64(d+VDR_GATES);
    if i>=VDR_COUNT {
        if load64(d+VDR_STOP_US) {return "Hold the brake";}
        return "Stop inside the green box";
    }
    let text=m_cat("Gate ",m_cat(m_int(i+1)," of 5"));
    let gap=veh_gate_x(i)-veh_drive_mm(load64(d+VDR_X));
    if gap<=0 {return m_cat(text,"  ·  Passing");}
    let side="  ·  Left  ";if i&1 {side="  ·  Right  ";}
    return m_cat(text,m_cat(side,m_cat(m_int((gap+500)/1000)," m")));
}
fn veh_drive_bar(rgb,w,x,y) {
    let d=veh_drive_state();let auto=d && load64(d+VDR_SOURCE);
    let v=0;if d {v=load64(veh_preview_scene+VH_SOLVER);}
    let eps=v && load64(v+VE_EPS);
    let status=0;if d {status=load64(d+VDR_STATUS);}
    if rgb {
        puppy_bar_rect(rgb,w,0,0,w,76,23,36,41);
        puppy_bar_rect(rgb,w,12,10,3,20,115,214,177);
        let name="Drive  /  Slalom";if w<720 {name="Drive";}
        puppy_bar_text(rgb,w,24,25,name,155);
        puppy_bar_rect(rgb,w,0,39,w,37,32,49,54);
        puppy_bar_rect(rgb,w,0,75,w,1,73,96,95);
        let hint=veh_drive_hint(d);let end=w-8;
        if w>870 {end=332;}
        if status>1 {puppy_ui_text_rgb(rgb,w,76,14,62,hint,end,puppy_toolbar_font,255,164,108);}
        else {puppy_ui_text_rgb(rgb,w,76,14,62,hint,end,puppy_toolbar_font,134,229,199);}
        if w>870 {
            let help="A / D   Steer      W   Accelerate      S   Brake      Space   Pause      R   Reset";
            if auto {help="Press a driving key or drag a control to take the wheel";}
            if eps && w>=1080 && !load64(v+VE_EPS_STATUS) {help=m_cat(help,"      E   Cut EPS");}
            if status {help="R   New run      G   Run demo      Esc   Back to view";}
            puppy_ui_tinted_text(rgb,w,76,338,62,help,w-12,puppy_toolbar_font,213);
        }
        if eps && w>=720 {
            veh_eps_strip(rgb,w,76,164,25,w-535,v);
        }else if w>=940 {
            let mode="Manual";if auto {mode="Demo";}
            puppy_bar_text(rgb,w,166,25,mode,w-530);
            puppy_ui_tinted_text(rgb,w,76,245,25,"Estimated parameters",w-522,puppy_toolbar_font,166);
        }
    }
    let project=puppy_project_ro();let right=w-52;
    let back="Back to view";let backw=123;if w<650 {back="Back";backw=59;}
    right=right-backw;
    if puppy_product_button(rgb,w,x,y,right,7,backw,back,0) {return veh_view_leave();}
    if w>=585 {
        let camera="Overhead";if veh_drive_camera {camera="Chase";}
        right=right-106;
        if puppy_product_button(rgb,w,x,y,right,7,100,camera,0) {
            veh_drive_camera=!veh_drive_camera;return veh_drive_camera_fit();
        }
    }
    if w>=433 {
        right=right-74;
        if puppy_product_button(rgb,w,x,y,right,7,68,"Reset",0) {return veh_drive_restart(project,0);}
    }
    let label="Start";if puppy_motion_playing {label="Pause";}else if puppy_motion_time_ms {label="Resume";}
    if status {label="Retry";}
    let span=85;if w<435 {span=67;if !puppy_motion_playing && !status {label="Play";}}
    right=right-span-6;
    if puppy_product_button(rgb,w,x,y,right,7,span,label,0) {
        if status {return veh_drive_restart(project,0);}
        return veh_drive_toggle();
    }
    let toggle="Run demo";if auto && !status {toggle="Take wheel";}
    span=111;if w<652 {span=70;toggle="Demo";if auto && !status {toggle="Drive";}}
    if puppy_product_button(rgb,w,x,y,right-span-6,7,span,toggle,1) {
        if auto && !status {return veh_drive_takeover();}
        return veh_drive_restart(project,1);
    }
    return 1;
}

// Draw the wheel at the actual handwheel angle. The grip at twelve
// o'clock moves left on a positive turn. Front tire angles are separate.
fn veh_drive_wheel(rgb,w,h,x,y,angle) {
    let a=veh_deg(angle);let j=0;let x0=0;let y0=0;
    while j<=48 {
        let deg=f64_sub(cad_f64_frac(j*360,48),a);
        let t=veh_rad(deg);
        let dx=f64_to_i64_round(f64_mul(f64_from_i64(33),f64_sin(t)));
        let dy=f64_to_i64_round(f64_mul(f64_from_i64(33),f64_cos(t)));
        if j==12 || j==24 || j==36 {
            puppy_sch_line(rgb,w,h,0,0,w,h,x,y,x+dx,y-dy,5,109,144,151);
        }
        if j {
            if j<3 || j>46 {puppy_sch_line(rgb,w,h,0,0,w,h,x0,y0,x+dx,y-dy,6,118,228,190);}
            else {puppy_sch_line(rgb,w,h,0,0,w,h,x0,y0,x+dx,y-dy,5,184,206,209);}
        }
        x0=x+dx;y0=y-dy;j=j+1;
    }
    return puppy_hud_rrect(rgb,w,h,x-9,y-9,18,18,9,83,115,120);
}
fn veh_drive_map(rgb,w,h,x,span,d) {
    let first=x+10;let size=span-24;let mid=77;
    puppy_hud_rrect(rgb,w,h,x,35,span,84,6,26,40,47);
    let j=0;
    while j<size {
        let dx=veh_course_line(j*VDR_END/size)*5/1000;
        puppy_ui_rect(rgb,w,h,first+j,mid-dx-1,1,2,91,129,135);j=j+1;
    }
    puppy_ui_rect(rgb,w,h,first+size-8,mid-11,14,23,52,124,99);
    let i=0;
    while i<VDR_COUNT {
        let cx=first+veh_gate_x(i)*size/VDR_END;let side=0;
        while side<2 {
            let cy=mid-veh_cone_y(i,side)*5/1000;
            if i<load64(d+VDR_GATES) {puppy_hud_rrect(rgb,w,h,cx-3,cy-3,7,7,3,102,213,167);}
            else {puppy_hud_rrect(rgb,w,h,cx-3,cy-3,7,7,3,252,159,83);}
            side=side+1;
        }
        i=i+1;
    }
    let cx=first+veh_drive_mm(load64(d+VDR_X))*size/VDR_END;let cy=mid-veh_drive_mm(load64(d+VDR_Y))*5/1000;
    puppy_hud_rrect(rgb,w,h,cx-7,cy-5,14,11,3,231,247,247);
    puppy_ui_rect(rgb,w,h,cx+2,cy-4,2,9,35,74,81);
    return 1;
}
fn veh_drive_columns(w) {
    let start=puppy_limit(w*17/100,84,208);let middle=start+(w-start)*46/100;let end=w;
    if w>=875 {end=w*69/100;middle=start+(end-start)*49/100;}
    return veh_xyz(start,middle,end);
}
fn veh_drive_pedal_bar(rgb,w,h,x,span,y,gas,amount) {
    let name="S   Brake";if gas {name="W   Accelerator";}
    if span<184 {name="S";if gas {name="W";}}
    veh_label(rgb,w,h,x,y,name,x+span-42,228);
    let text=m_cat(m_int((amount+5)/10),"%");
    puppy_ui_text_rgb(rgb,w,h,x+span-44,y,text,x+span+2,puppy_hud_font(puppy_hud_f_badge),203,225,222);
    puppy_hud_rrect(rgb,w,h,x,y+10,span,11,4,53,75,82);
    let n=span*amount/1000;
    if n>0 {
        if gas {puppy_hud_rrect(rgb,w,h,x,y+10,n,11,3,99,214,171);}
        else {puppy_hud_rrect(rgb,w,h,x,y+10,n,11,3,248,133,91);}
    }
    return 1;
}
fn veh_drive_panel(rgb,w,h) {
    puppy_hud_ensure_resources();
    puppy_ui_rect(rgb,w,h,0,0,w,h,19,31,37);puppy_ui_rect(rgb,w,h,0,0,w,1,82,111,113);
    let d=veh_drive_state();
    if !d {
        if veh_preview_error {veh_label(rgb,w,h,15,34,veh_preview_error+24,w-15,225);}
        return 1;
    }
    let v=load64(veh_preview_scene+VH_SOLVER);let col=veh_drive_columns(w);
    let a=load64(col);let b=load64(col+8);let end=load64(col+16);
    let speed=f64_mul(load64(d+VDR_SPEED),cad_f64_frac(36,10));
    let large=puppy_hud_font(puppy_hud_f_title);let small=puppy_hud_font(puppy_hud_f_flow);
    let value=veh_format(speed,1);if a<133 {value=veh_format(speed,0);}
    puppy_ui_text_rgb(rgb,w,h,14,39,value,a-3,large,237,251,249);
    puppy_ui_text_rgb(rgb,w,h,14,60,"km/h",a-4,small,141,219,196);
    let time=m_cat(veh_format(cad_f64_frac(puppy_motion_time_ms,1000),2)," s");
    let distance=m_cat(veh_format(load64(d+VDR_DISTANCE),0)," m");
    puppy_ui_tinted_text(rgb,w,h,14,91,time,a-4,small,211);
    puppy_ui_tinted_text(rgb,w,h,14,113,distance,a-4,small,190);
    puppy_ui_rect(rgb,w,h,a,14,1,h-28,53,75,82);puppy_ui_rect(rgb,w,h,b,14,1,h-28,53,75,82);
    let angle=veh_handwheel(v);
    let left=a+14;let right=b-14;let span=right-left;
    if span>=258 {veh_drive_wheel(rgb,w,h,left+37,55,angle);left=left+90;}
    let steer="A / D   Steering";if right-left<123 {steer="A / D";}
    puppy_ui_tinted_text(rgb,w,h,left,30,steer,right,small,226);
    let degrees=m_cat(veh_format(cad_f64_abs(veh_deg(angle)),1),"°");
    if f64_gt(angle,0) {degrees=m_cat("L  ",degrees);}
    else if f64_lt(angle,0) {degrees=m_cat("R  ",degrees);}
    puppy_ui_text_rgb(rgb,w,h,left,56,degrees,right,puppy_hud_font(puppy_hud_f_mval),146,227,201);
    // Both readings are solved road-wheel angles, after column wind-up,
    // Ackermann geometry and suspension travel.
    let fl=m_cat("FL ",m_cat(veh_format(veh_deg(veh_steer_angle(veh_corner(v,0))),2),"°"));
    let fr=m_cat("FR ",m_cat(veh_format(veh_deg(veh_steer_angle(veh_corner(v,1))),2),"°"));
    if right-left>=168 {
        puppy_ui_tinted_text(rgb,w,h,left,80,fl,left+84,small,207);
        puppy_ui_tinted_text(rgb,w,h,left+86,80,fr,right,small,207);
    }else {
        puppy_ui_tinted_text(rgb,w,h,left,75,fl,right,small,207);
        puppy_ui_tinted_text(rgb,w,h,left,93,fr,right,small,207);
    }
    let fraction=f64_div(load64(load64(v+VE_INPUT)),load64(v+VE_MAX_STEER));
    let center=a+14+span/2;
    let dx=f64_to_i64_round(f64_mul(fraction,f64_from_i64(span/2)));
    puppy_hud_rrect(rgb,w,h,a+14,105,span,8,3,53,75,82);
    puppy_ui_rect(rgb,w,h,center,101,1,16,167,196,200);
    puppy_hud_rrect(rgb,w,h,center-dx-4,99,8,20,3,123,226,194);
    veh_drive_pedal_bar(rgb,w,h,b+14,end-b-28,32,1,load64(d+VDR_GAS));
    veh_drive_pedal_bar(rgb,w,h,b+14,end-b-28,92,0,load64(d+VDR_BRAKE));
    if end<w {
        let count=m_cat(m_int(load64(d+VDR_GATES))," / 5 gates");
        veh_label(rgb,w,h,end+16,24,count,end+119,237);
        let gap=m_cat("Closest  ",m_cat(veh_format(load64(d+VDR_GAP),2)," m"));
        puppy_ui_tinted_text(rgb,w,h,end+126,24,gap,w-10,small,193);
        veh_drive_map(rgb,w,h,end+14,w-end-28,d);
    }
    return 1;
}

fn veh_drive_pointer(event,r) {
    let kind=gui_event_kind(event);
    if kind!=GUI_MOUSE_DOWN && kind!=GUI_MOUSE_MOVE && kind!=GUI_MOUSE_UP && kind!=GUI_WHEEL {return 0;}
    let x=gui_event_x(event)-load64(r);let y=gui_event_y(event)-load64(r+8);
    let w=load64(r+16);let h=load64(r+24);
    if veh_drive_axis && kind==GUI_MOUSE_UP {veh_drive_axis=0;veh_drive_value=0;return 1;}
    if !veh_drive_axis && (x<0 || y<0 || x>=w || y>=h) {return 0;}
    let col=veh_drive_columns(w);let a=load64(col);let b=load64(col+8);let end=load64(col+16);
    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
        if x>=a && x<b {veh_drive_axis=1;}
        if x>=b && x<end {veh_drive_axis=2;if y>=h/2 {veh_drive_axis=3;}}
    }
    if veh_drive_axis {
        if veh_drive_axis==1 {veh_drive_value=puppy_limit(1000-(x-a-14)*2000/(b-a-28),-1000,1000);}
        else {veh_drive_value=puppy_limit((x-b-14)*1000/(end-b-28),0,1000);}
        veh_drive_takeover();
    }
    return 1;
}
