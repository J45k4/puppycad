import "course-mesh.flex";

fn veh_label(rgb,w,h,x,y,text,right,tone) {
    return puppy_ui_tinted_text(rgb,w,h,x,y,text,right,puppy_toolbar_font,tone);
}
fn veh_format(x,decimals) {return puppy_hud_fmt_fixed(f64_to_i64_round(f64_mul(x,f64_from_i64(1000000))),decimals,0);}
fn veh_mm_label(x) {return m_cat(veh_format(veh_mm(x),1)," mm");}
fn veh_compact_mm(symbol,x,span) {
    let decimals=1;if span<112 {decimals=0;}
    return m_cat(symbol,m_cat(veh_format(veh_mm(x),decimals),"mm"));
}
fn veh_panel_button(rgb,w,h,x,y,width,label,active,mx,my) {
    if !rgb {return mx>=x && mx<x+width && my>=y && my<y+26;}
    if active {puppy_ui_rect(rgb,w,h,x,y,width,26,38,103,88);}
    else {puppy_ui_rect(rgb,w,h,x,y,width,26,45,64,69);}
    veh_label(rgb,w,h,x+9,y+18,label,x+width-4,239);
    return 0;
}
fn veh_corner_name(i) {
    if i==0 {return "Front left";}
    if i==1 {return "Front right";}
    if i==2 {return "Rear left";}
    return "Rear right";
}
fn veh_gauge(rgb,w,h,x,y,span,g,a) {
    let fraction=f64_div(load64(g+VC_LOAD),load64(a+VA_REST_LOAD));
    let px=f64_to_i64_round(f64_mul(fraction,f64_from_i64(span/2)));
    puppy_ui_rect(rgb,w,h,x,y,span,5,50,73,78);
    if px>span {puppy_ui_rect(rgb,w,h,x,y,span,5,242,178,95);}
    else if px>0 {puppy_ui_rect(rgb,w,h,x,y,px,5,105,206,173);}
    else {puppy_ui_rect(rgb,w,h,x,y,span,5,224,112,85);}
    puppy_ui_rect(rgb,w,h,x+span/2,y-2,1,9,211,228,228);return 1;
}
fn veh_card(project,rgb,w,h,x,span,i,mx,my) {
    let v=load64(veh_preview_scene+VH_SOLVER);let g=veh_corner(v,i);let a=veh_axle(v,i);
    let left=x+13;let right=x+span-12;
    if span<155 {left=x+6;right=x+span-4;}
    let manual=load64(veh_preview_scene+VH_MANUAL);
    let short=span<232;
    if manual && h>=183 {
        let ww=48;if short {ww=29;}
        let minus="-10";let plus="+10";if short {minus="-";plus="+";}
        if veh_panel_button(rgb,w,h,right-ww*2-5,149,ww,minus,0,mx,my) {return veh_post_move(project,i,-10);}
        if veh_panel_button(rgb,w,h,right-ww,149,ww,plus,1,mx,my) {return veh_post_move(project,i,10);}
    }
    if !rgb {return 0;}
    if i {puppy_ui_rect(rgb,w,h,x,63,1,h-101,53,73,79);}
    if veh_focus==i+1 {puppy_ui_rect(rgb,w,h,x+3,63,span-6,21,38,86,76);}
    let name=veh_corner_name(i);if span<208 {name=veh_id(i);}
    let load=load64(g+VC_LOAD);
    let label=m_cat(veh_format(veh_m(load),2)," kN");
    let col=right-78;if span<155 {col=left+24;label=m_cat(veh_format(veh_m(load),1),"kN");}
    if f64_gt(load,0) {
        veh_label(rgb,w,h,left,81,name,col-2,249);
        puppy_ui_text_rgb(rgb,w,h,col,81,label,right,puppy_toolbar_font,131,222,193);
    }else {
        veh_label(rgb,w,h,left,81,name,col-2,250);
        let text="Lifted";if span<112 {text="Lift";}
        puppy_ui_text_rgb(rgb,w,h,col,81,text,right,puppy_toolbar_font,255,164,108);
    }
    veh_gauge(rgb,w,h,left,89,right-left,g,a);
    let travel=veh_mm_label(load64(g+VC_DZ));let stroke=veh_mm_label(load64(g+VG_STROKE));
    if span<148 {
        veh_label(rgb,w,h,left,115,veh_compact_mm("T ",load64(g+VC_DZ),span),right,245);
        if h>=179 {veh_label(rgb,w,h,left,137,veh_compact_mm("S ",load64(g+VG_STROKE),span),right,190);}
    }else {
        veh_label(rgb,w,h,left,115,m_cat("Travel  ",travel),right,231);
        if h>=179 {veh_label(rgb,w,h,left,137,m_cat("Stroke  ",stroke),right,196);}
    }
    if span>=283 && h>=183 {
        let split=left+(right-left)/2+4;
        veh_label(rgb,w,h,split,115,m_cat("Spring  ",m_cat(veh_format(veh_m(load64(g+VC_SPRING)),2)," kN")),right,231);
        veh_label(rgb,w,h,split,137,m_cat("Damper  ",m_cat(veh_format(load64(g+VC_DAMPER),0)," N")),right,196);
    }
    if h>=196 {
        let road=m_cat("Road  ",veh_mm_label(load64(g+VC_ROAD)));
        if span<185 {road=veh_compact_mm("R ",load64(g+VC_ROAD),span);}
        let held=load64(v+VE_STICK)&(1<<i);
        if load64(v+VE_MU_WIDTH) {
            road=m_cat("Grip  ",veh_format(load64(g+VC_MU),2));
            if span<155 {road=veh_format(load64(g+VC_MU),2);}
            if held && span<283 {road=m_cat(road,"  Locked");}
        }
        let end=right;if manual {end=right-105;if short {end=right-64;}}
        if end-left>=65 {veh_label(rgb,w,h,left,167,road,end,206);}
        if !manual && span>=283 {
            let text=m_cat("Steer  ",m_cat(veh_format(veh_deg(veh_steer_angle(g)),2),"°"));
            if i>=2 {text=m_cat("Arm  ",m_cat(veh_format(veh_deg(f64_atan2(load64(g+VG_ARM_S),load64(g+VG_ARM_C))),2),"°"));}
            if i>=2 && load64(a+VA_LEVER_I) {text=m_cat("Bar  ",m_cat(veh_format(veh_deg(load64(g+VC_BAR_ANGLE)),2),"°"));}
            if load64(v+VE_MU_WIDTH) || (!load64(v+VE_STEER_INPUT) && f64_gt(load64(g+VC_BRAKE_CAP),0)) {
                text=m_cat("Brake  ",m_cat(veh_format(cad_f64_abs(load64(g+VC_BRAKE)),0)," N·m"));
                if held {text=m_cat("Locked  ",m_cat(veh_format(cad_f64_abs(load64(g+VC_BRAKE)),0)," N·m"));}
            }
            let col2=left+(right-left)/2+4;
            if f64_gt(load64(g+VC_PLANE_FORCE),0) {
                let part="Frame  ";if load64(a+VA_WISH) {part="Arm  ";}
                text=m_cat(part,m_cat(veh_format(veh_m(load64(g+VC_PLANE_FORCE)),2)," kN"));
                puppy_ui_text_rgb(rgb,w,h,col2,167,text,right,puppy_toolbar_font,255,177,106);
            }else if held && load64(v+VE_MU_WIDTH) {
                puppy_ui_text_rgb(rgb,w,h,col2,167,text,right,puppy_toolbar_font,255,190,103);
            }else {veh_label(rgb,w,h,col2,167,text,right,206);}
        }
    }
    return 0;
}
fn veh_banner(rgb,w,h,v) {
    let flags=load64(v+VE_LIMITS);let message="";
    if flags&512 {message="    Wishbone hit";}
    if flags&640 {
        if flags&128 {message=m_cat(message,"    Lever hit frame");}
        if w>=850 {
            let peak=0;let j=0;
            while j<4 {peak=cad_f64_max(peak,load64(veh_corner(v,j)+VC_PEAK_PLANE));j=j+1;}
            message=m_cat(message,m_cat("    Peak support  ",m_cat(veh_format(veh_m(peak),2)," kN")));
        }
    }
    if flags&1024 {message=m_cat(message,"    Outside contact map");}
    if flags&256 {message=m_cat(message,"    Bar over center");}
    if flags&33 {
        let i=0;let peak=0;let lift=0;let corner=0;
        while i<4 {
            let g=veh_corner(v,i);
            peak=cad_f64_max(peak,load64(g+VC_MAX_LINK_FORCE));
            if load64(g+VC_LIFT_NS)>lift {lift=load64(g+VC_LIFT_NS);corner=i;}
            i=i+1;
        }
        if flags&32 {
            if w>=700 && f64_gt(peak,0) {
                message=m_cat(message,m_cat("    Link limit  ",m_cat(veh_format(veh_m(peak),2)," kN")));
            }else {message=m_cat(message,"    Link travel limit");}
        }
        if flags&1 {
            message=m_cat(message,"    Tire lift");
            if w>=700 && lift>0 {
                message=m_cat(message,m_cat("  ",m_cat(veh_id(corner),m_cat("  ",m_cat(veh_format(cad_f64_frac(lift,1000000),1)," ms")))));
            }
        }
    }
    if flags&6 {message=m_cat(message,"    Damper travel exceeded");}
    if flags&8 {message=m_cat(message,"    Coil unloaded");}
    if flags&64 {message=m_cat(message,"    Coil bind");}
    if flags&16 {message=m_cat(message,"    Steering limit");}
    let rear=veh_axle(v,2);
    if f64_ge(load64(rear+VA_BUMP_GAP),load64(rear+VA_STROKE)) {message=m_cat(message,"    Rear stop engages too late");}
    let y=h-30;
    puppy_ui_rect(rgb,w,h,0,y,w,30,31,46,51);
    if m_len(message) {puppy_ui_text_rgb(rgb,w,h,0,y+20,message,w-12,puppy_toolbar_font,248,184,113);}
    else {veh_label(rgb,w,h,14,y+20,"Estimated parameters",w-8,192);}
    let hint="Load marker = static load";
    if load64(v+VE_MU_WIDTH) {
        hint="Blue = lower grip";
        if load64(v+VE_LOCKING) && w>=820 {
            let at=w-548;
            if at>puppy_toolbar_text_width(message)+22 {
                veh_label(rgb,w,h,at,y+20,"Brake lock rows    FL / FR / RL / RR",w-237,202);
            }
        }
    }
    if flags&641 {hint="Orange lift   /   Red impact";}
    if load64(veh_preview_scene+VH_MANUAL) {hint="Adjust posts in 10 mm steps";}
    let x=w-228;
    if w>=490 && x>puppy_toolbar_text_width(message)+22 {veh_label(rgb,w,h,x,y+20,hint,w-10,174);}
    return 1;
}
// A horizontal segment shows lift, or a stack of four traces shows
// brake holds in a split test. A vertical tick marks a hardware impact.
// Show only the history up to the playhead.
fn veh_timeline_events(rgb,w,h,duration) {
    if !veh_preview_scene || duration<=0 || w<=32 {return 1;}
    let v=load64(veh_preview_scene+VH_SOLVER);let i=0;
    let span=w-32;let limit=duration*1000000;
    let start=0;let end=4;
    if veh_focus {start=veh_focus-1;end=veh_focus;}
    i=start;
    while i<end {
        let g=veh_corner(v,i);let j=0;let log=load64(g+VC_LIFT_LOG+VI_DATA);
        while log && j<load64(g+VC_LIFT_LOG+VI_COUNT) && j<VEH_INTERVAL_RECORDS {
            let l=load64(log+j*16)*span/limit;let r=load64(log+j*16+8)*span/limit;
            puppy_ui_rect(rgb,w,h,16+l,48,puppy_limit(r-l,1,span),6,248,172,91);
            j=j+1;
        }
        if load64(v+VE_MU_WIDTH) {
            log=load64(g+VC_HOLD_LOG+VI_DATA);j=0;
            while log && j<load64(g+VC_HOLD_LOG+VI_COUNT) && j<VEH_INTERVAL_RECORDS {
                let l=load64(log+j*16)*span/limit;let r=load64(log+j*16+8)*span/limit;
                puppy_ui_rect(rgb,w,h,16+l,43+5*i,puppy_limit(r-l,1,span),3,244,181,101);
                j=j+1;
            }
        }
        i=i+1;
    }
    i=start;
    while i<end {
        let g=veh_corner(v,i);let j=0;let log=load64(g+VC_HIT_LOG);
        while log && j<load64(g+VC_HIT_COUNT) && j<VEH_HIT_RECORDS {
            let x=veh_ns(load64(log+j*VEH_HIT_BYTES))*span/limit;
            puppy_ui_rect(rgb,w,h,15+x,44,3,14,251,105,79);j=j+1;
        }
        i=i+1;
    }
    return 1;
}
fn veh_eps_strip(rgb,w,h,x,y,end,v) {
    let s=load64(v+VE_STATE);let status=load64(v+VE_EPS_STATUS);
    if x+70>end {return x;}
    if status {
        let label="EPS off";
        if status==EP_POWER {label="EPS cut";}
        if status==EP_SENSOR {label="Sensor";}
        if status==EP_LOW {label="Low V";}
        if status==EP_OVERCURRENT {label="Trip";}
        puppy_ui_text_rgb(rgb,w,h,x,y,label,end,puppy_toolbar_font,255,170,102);
    }else if load64(v+VE_EPS_FLAGS)&4 {
        puppy_ui_text_rgb(rgb,w,h,x,y,"EPS hot",end,puppy_toolbar_font,255,170,102);
    }else {puppy_ui_text_rgb(rgb,w,h,x,y,"EPS on",end,puppy_toolbar_font,142,221,202);}
    x=x+72;
    if x+136<=end {
        veh_label(rgb,w,h,x,y,m_cat("Driver  ",m_cat(veh_format(load64(v+VE_EPS_HAND),1)," N·m")),end,236);
        x=x+138;
    }
    if x+134<=end {
        veh_label(rgb,w,h,x,y,m_cat("Assist  ",m_cat(veh_format(load64(v+VE_EPS_ASSIST),1)," N·m")),end,236);
        x=x+136;
    }
    if x+113<=end {
        veh_label(rgb,w,h,x,y,m_cat("Motor  ",m_cat(veh_format(load64(s+VS_CURRENT),1)," A")),end,209);
        x=x+117;
    }
    if x+93<=end {
        veh_label(rgb,w,h,x,y,m_cat("Bus  ",m_cat(veh_format(load64(v+VE_EPS_BUS_W),0)," W")),end,209);
        x=x+99;
    }
    if x+86<=end {
        veh_label(rgb,w,h,x,y,m_cat(veh_format(load64(s+VS_WINDING),1)," °C"),end,209);
        x=x+91;
    }
    return x;
}
fn veh_panel_steer(rgb,w,h,x,v,s) {
    if load64(v+VE_EPS) {return veh_eps_strip(rgb,w,h,x,26,w-37,v);}
    let target=veh_deg(load64(load64(v+VE_INPUT)));
    let angle=veh_deg(load64(veh_crank(v,s)));
    let demand=m_cat("Input  ",m_cat(veh_format(target,1),"°"));
    let actual=m_cat("Crank  ",m_cat(veh_format(angle,1),"°"));
    let torque=m_cat(veh_format(load64(v+VE_GEAR_TORQUE),0)," N·m");
    if x+265<w {
        puppy_ui_text_rgb(rgb,w,h,x,26,demand,x+106,puppy_toolbar_font,142,221,202);
        puppy_ui_text_rgb(rgb,w,h,x+109,26,actual,x+220,puppy_toolbar_font,142,221,202);
        x=x+224;
        if x+147<w {
            veh_label(rgb,w,h,x,26,torque,x+100,212);x=x+105;
        }
        if x+230<w {
            let left=veh_deg(veh_steer_angle(veh_corner(v,0)));
            let right=veh_deg(veh_steer_angle(veh_corner(v,1)));
            let fl=m_cat("FL ",m_cat(veh_format(left,1),"°"));
            let fr=m_cat("FR ",m_cat(veh_format(right,1),"°"));
            veh_label(rgb,w,h,x,26,m_cat(fl,m_cat("    ",fr)),x+185,223);x=x+190;
        }
    }
    return x;
}

fn veh_focus_panel(project,rgb,w,h,x,mx,my,v) {
    let i=veh_focus-1;let g=veh_corner(v,i);
    if x+193<w && !load64(veh_preview_scene+VH_MANUAL) && load64(g+VC_HIT_LOG) {
        if veh_panel_button(rgb,w,h,x,8,82,"Prev hit",0,mx,my) {return veh_jump_hit(project,0);}
        if veh_panel_button(rgb,w,h,x+87,8,82,"Next hit",0,mx,my) {return veh_jump_hit(project,1);}
        x=x+187;
    }
    if !rgb {return 0;}
    let bar=m_cat("Bar  ",m_cat(veh_format(veh_deg(load64(g+VC_BAR_ANGLE)),2),"°"));
    if x+125<w {veh_label(rgb,w,h,x,26,bar,x+122,232);x=x+123;}
    let link=m_cat("Link  ",m_cat(veh_format(veh_m(load64(g+VC_LINK_FORCE)),2)," kN"));
    if x+135<w {veh_label(rgb,w,h,x,26,link,x+130,232);x=x+135;}
    if x+145<w {
        let message="Clear of stops";
        if f64_gt(load64(g+VC_PLANE_FORCE),0) {
            message="Lever on frame";
            if load64(veh_axle(v,i)+VA_WISH) {
                message="Lever on arm";if load64(v+VE_UPPER)&(1<<i) {message="Link on arm";}
            }
            puppy_ui_text_rgb(rgb,w,h,x,26,message,x+139,puppy_toolbar_font,255,190,103);
        }else if load64(g+VC_HIT_LOG) {veh_label(rgb,w,h,x,26,message,x+139,196);}
        x=x+145;
    }
    let count=load64(g+VC_HIT_COUNT);
    if count && count<=VEH_HIT_RECORDS && x+183<w {
        let last=load64(g+VC_HIT_LOG)+(count-1)*VEH_HIT_BYTES;
        let msg=m_cat("Last hit  ",m_cat(veh_format(load64(last+16),3)," N·s"));
        veh_label(rgb,w,h,x,26,msg,w-8,231);
    }
    return 0;
}

// Draw and hit-test the same button rectangles to keep narrow windows usable.
fn veh_panel(project,rgb,w,h,mx,my) {
    let clip=puppy_motion_active_clip(project);let dur=puppy_motion_num_ms(clip,"durationMs");
    let left=12;let play="Play";if puppy_motion_playing {play="Pause";}
    if rgb {
        puppy_ui_rect(rgb,w,h,0,0,w,h,22,32,36);
        puppy_ui_rect(rgb,w,h,0,0,w,1,75,105,109);
        puppy_ui_rect(rgb,w,h,0,1,w,41,29,43,48);
    }
    if !veh_view {
        if veh_panel_button(rgb,w,h,left,8,126,j_string(clip,"name"),0,mx,my) {return veh_cycle(project,1);}
        left=left+132;
        if veh_panel_button(rgb,w,h,w-42,8,30,"x",0,mx,my) {return puppy_motion_toggle(project);}
    }
    if veh_panel_button(rgb,w,h,left,8,68,play,1,mx,my) {return veh_play(project);}
    left=left+73;
    if veh_panel_button(rgb,w,h,left,8,65,"Reset",0,mx,my) {return veh_reset(project);}
    left=left+70;
    if left+115<w {
        if veh_panel_button(rgb,w,h,left,8,60,"Step",0,mx,my) {return veh_step(project,20);}
        left=left+65;
    }
    if left+122<w {
        if veh_panel_button(rgb,w,h,left,8,69,"0.25x",veh_slow,mx,my) {veh_slow=!veh_slow;veh_speed_carry=0;return 1;}
        left=left+85;
    }
    if !rgb && my>=41 && my<62 {
        puppy_motion_scrubbing=1;return veh_scrub(project,mx,w);
    }
    if left+152<w {
        if rgb {
            let t=m_cat(veh_format(cad_f64_frac(puppy_motion_time_ms,1000),3),m_cat(" / ",puppy_motion_format_secs(dur)));
            veh_label(rgb,w,h,left,26,t,w-42,236);
        }
        left=left+150;
    }
    if rgb {
        let bands=0;
        if veh_preview_scene {
            let v=load64(veh_preview_scene+VH_SOLVER);
            if load64(v+VE_MU_WIDTH) && load64(v+VE_LOCKING) {bands=1;}
        }
        if dur>0 {
            let px=puppy_motion_time_ms*(w-32)/dur;
            if bands {
                let j=0;
                while j<4 {
                    puppy_ui_rect(rgb,w,h,16,43+5*j,w-32,3,46,63,68);
                    puppy_ui_rect(rgb,w,h,16,43+5*j,px,3,57,98,93);
                    j=j+1;
                }
            }else {
                puppy_ui_rect(rgb,w,h,16,49,w-32,4,53,75,80);
                puppy_ui_rect(rgb,w,h,16,49,px,4,91,188,157);
            }
            veh_timeline_events(rgb,w,h,dur);
            if bands {puppy_ui_rect(rgb,w,h,14+px,42,5,20,152,229,199);}
            else {puppy_ui_rect(rgb,w,h,13+px,45,7,12,152,229,199);}
        }
        if veh_preview_error {puppy_ui_text_rgb(rgb,w,h,18,92,veh_preview_error+24,w-15,puppy_toolbar_font,255,169,100);}
    }
    if !veh_preview_scene {return 1;}
    let v=load64(veh_preview_scene+VH_SOLVER);let s=load64(v+VE_STATE);
    if veh_focus {
        if veh_focus_panel(project,rgb,w,h,left,mx,my,v) {return 1;}
    }else if rgb && left+160<w {
        let R=veh_rotation(load64(s+VS_EULER),load64(s+VS_EULER+8),load64(s+VS_EULER+16));
        let u=veh_unrotate(R,s+VS_VEL);
        let speed=m_cat(veh_format(f64_mul(load64(u),cad_f64_frac(36,10)),1)," km/h");
        veh_label(rgb,w,h,left,26,speed,w-50,235);left=left+112;
        if load64(v+VE_MU_WIDTH) && left+155<w {
            veh_label(rgb,w,h,left,26,m_cat("Yaw  ",m_cat(veh_format(veh_deg(load64(s+VS_EULER+16)),2),"°")),w-50,235);
            left=left+125;
        }
        if load64(v+VE_GEAR_I) && load64(v+VE_STEER_INPUT) {
            left=veh_panel_steer(rgb,w,h,left,v,s);
        }
        if left+150<w {veh_label(rgb,w,h,left,26,m_cat("Roll  ",m_cat(veh_format(veh_deg(load64(s+VS_EULER)),2),"°")),w-50,211);left=left+118;}
        if left+150<w {veh_label(rgb,w,h,left,26,m_cat("Pitch  ",m_cat(veh_format(veh_deg(load64(s+VS_EULER+8)),2),"°")),w-50,211);left=left+118;}
        if left+185<w {veh_label(rgb,w,h,left,26,m_cat("Heave  ",veh_mm_label(load64(s+VS_POS+16))),w-50,211);left=left+149;}
        if left+185<w {veh_label(rgb,w,h,left,26,m_cat("Vertical  ",m_cat(veh_format(load64(v+VE_ACCEL+16),2)," m/s²")),w-50,211);}
    }
    let i=0;
    while i<4 {
        if veh_card(project,rgb,w,h,w*i/4,w/4,i,mx,my) {return 1;}
        i=i+1;
    }
    if rgb && h>=206 {veh_banner(rgb,w,h,v);}
    return 1;
}
fn veh_panel_event(project,event,r) {
    let kind=gui_event_kind(event);
    let x=gui_event_x(event)-load64(r);let y=gui_event_y(event)-load64(r+8);
    let w=load64(r+16);let h=load64(r+24);
    if puppy_motion_scrubbing {
        if kind==GUI_MOUSE_MOVE {return veh_scrub(project,x,w);}
        if kind==GUI_MOUSE_UP {puppy_motion_scrubbing=0;return veh_scrub(project,x,w);}
    }
    if kind==GUI_KEY_DOWN && !puppy_number_text && !puppy_search_active && !(gui_event_modifiers(event)&0x3c3) {
        let key=gui_event_code(event);
        if key==44 {return veh_play(project);}
        if key==21 {return veh_reset(project);}
        if key==79 {return veh_step(project,20);}
        if key==80 {return veh_step(project,-20);}
    }
    if x<0 || y<0 || x>=w || y>=h {return 0;}
    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {return veh_panel(project,0,w,h,x,y);}
    return kind==GUI_MOUSE_MOVE || kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_UP || kind==GUI_WHEEL;
}
