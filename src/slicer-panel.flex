// Dark preview chrome is composed in logical pixels like the design toolbar.
// Each region uses the same layout for painting and pointer hit testing.
global sl_header_tex=0;
global sl_footer_tex=0;
global sl_panel_tex=0;
global sl_menu_tex=0;
global sl_label_font=0;
global sl_heading_font=0;
global sl_settings_open=0;

fn sl_panel_close() {
    if sl_header_tex {render_texture_close(puppy_device,sl_header_tex);sl_header_tex=0;}
    if sl_footer_tex {render_texture_close(puppy_device,sl_footer_tex);sl_footer_tex=0;}
    if sl_panel_tex {render_texture_close(puppy_device,sl_panel_tex);sl_panel_tex=0;}
    if sl_menu_tex {render_texture_close(puppy_device,sl_menu_tex);sl_menu_tex=0;}
    sl_label_font=0;sl_heading_font=0;return 1;
}

fn sl_canvas(rgb,w,h,x,y) {
    let c=m_take(48);store64(c,rgb);store64(c+8,w);store64(c+16,h);
    store64(c+24,x);store64(c+32,y);store64(c+40,0);return c;
}

fn sl_box(c,x,y,w,h,color) {
    if load64(c) {
        puppy_ui_rect(load64(c),load64(c+8),load64(c+16),x,y,w,h,color>>16,(color>>8)&255,color&255);
    }
    return 0;
}

fn sl_dot(c,x,y,r,color) {
    if load64(c) {
        let w=load64(c+8);let h=load64(c+16);
        puppy_pcb_fill_circle(load64(c),w,h,0,0,w,h,x,y,r,color>>16,(color>>8)&255,color&255);
    }
    return 0;
}

fn sl_text(c,x,y,right,text,tone,font) {
    if !load64(c) || y<0 || y>load64(c+16)+18 {return 0;}
    return puppy_ui_tinted_text(load64(c),load64(c+8),load64(c+16),x,y,text,right,font,tone);
}

fn sl_label(c,x,y,right,text) {return sl_text(c,x,y,right,text,180,sl_label_font);}
fn sl_value(c,x,y,right,text) {return sl_text(c,x,y,right,text,239,puppy_toolbar_font);}
fn sl_section(c,y,text) {return sl_text(c,18,y,load64(c+8)-16,text,228,sl_heading_font);}

fn sl_hit(c,id,x,y,w,h) {
    let px=load64(c+24);let py=load64(c+32);
    if px>=x && px<x+w && py>=y && py<y+h {store64(c+40,id);return 1;}
    return 0;
}

fn sl_button(c,id,x,y,w,h,text,style) {
    if !load64(c) {if style!=4 {sl_hit(c,id,x,y,w,h);}return 0;}
    let hovered=sl_hover==id;
    let col=0x293d46;let tone=230;
    if hovered {col=0x395762;tone=255;}
    if style==1 || style==2 {
        col=0x16695f;tone=255;
        if style==2 {col=0x117a6e;}
        if hovered {col=0x208779;}
    }else if style==3 {col=0x5e4430;if hovered {col=0x805436;}}
    else if style==4 {col=0x24333b;tone=141;}
    sl_box(c,x+2,y,w-4,h,col);sl_box(c,x,y+2,w,h-4,col);
    if style==1 {sl_box(c,x+4,y+h-2,w-8,2,0x60e6c1);}
    let start=x+sl_max(2,(w-puppy_toolbar_text_width(text))/2);
    sl_text(c,start,y+h/2+5,x+w-2,text,tone,puppy_toolbar_font);
    return 0;
}

fn sl_side_width(w) {if w<820 {return sl_min(w,282);}return 304;}
fn sl_view_width(w) {if w<650 {return w;}return w-sl_side_width(w);}
// The web host places its Catalog, Live and menu buttons at top right.
// On narrower canvases keep slicer controls in a second row below them.
fn sl_header_height(w) {if puppy_web_mode && w<760 {return 92;}return 54;}
fn sl_header_end(w) {if puppy_web_mode && w>=760 {return w-248;}return w;}
fn sl_footer_height(w,h) {
    if h<390 {return 76;}
    if sl_view_width(w)<550 {return 130;}
    return 108;
}
fn sl_part_x(w) {if w<690 || sl_header_height(w)>54 {return 10;}return 116;}
fn sl_part_width(w) {
    let end=sl_header_end(w)-242;if w<650 {end=end-84;}
    if w<440 {end=w-160;}
    if w>=300 && w<440 {end=w-228;}
    return puppy_limit(end-sl_part_x(w),40,300);
}

fn sl_header(c) {
    let w=load64(c+8);let h=load64(c+16);
    sl_box(c,0,0,w,h,0x192a32);sl_box(c,0,h-1,w,1,0x36505b);
    if w>=690 || (h>54 && w>=370) {
        let i=0;
        while i<3 {
            sl_box(c,18+i*3,32-i*6,20,3,sl_role_color(i));i=i+1;
        }
        sl_text(c,52,33,111,"Slicer",247,sl_heading_font);
    }
    let x=sl_part_x(w);let width=sl_part_width(w);let y=h-43;
    let name=load64(load64(sl_job+32)+40);
    if !cad_project_is_studio(puppy_project_ro()) {
        sl_button(c,1,x,y,width,32,"",sl_choose);
        sl_value(c,x+12,y+21,x+width-26,name);
        let k=0;while k<5 {sl_box(c,x+width-21+k,y+14+k,9-2*k,1,0xc0d6df);k=k+1;}
    }else {sl_value(c,x,y+21,x+width,name);}
    let end=sl_header_end(w);let tx=end-232;
    if w<650 {tx=tx-84;sl_button(c,6,end-148,y,76,32,"Settings",sl_settings_open);}
    if w>=440 {
        sl_button(c,2,tx,y,48,32,"3D",!sl_top);
        sl_button(c,3,tx+50,y,62,32,"Layer",sl_top);
        sl_button(c,4,tx+118,y,44,32,"Fit",0);
    }else if w>=300 {
        let label="Layer";if sl_top {label="3D";}
        sl_button(c,3-sl_top,end-216,y,62,32,label,0);
    }
    sl_button(c,5,end-64,y,52,32,"Exit",0);
    return load64(c+40);
}

fn sl_dim(nm) {return sl_mm((nm+5000)/10000*10);}
fn sl_dims(x,y,z) {return m_cat(sl_dim(x),m_cat(" × ",m_cat(sl_dim(y),m_cat(" × ",m_cat(sl_dim(z)," mm")))));}
fn sl_stepper(c,y,name,text,id) {
    let w=load64(c+8);
    sl_value(c,18,y+20,w-155,name);
    sl_button(c,id,w-152,y,30,30,"−",0);sl_button(c,id+1,w-48,y,30,30,"+",0);
    if load64(c) {sl_value(c,w-85-puppy_toolbar_text_width(text)/2,y+20,w-49,text);}
    return 0;
}

fn sl_axis_label(axis) {
    if axis==1 {return "−Z";}if axis==2 {return "+Y";}if axis==3 {return "−Y";}
    if axis==4 {return "+X";}if axis==5 {return "−X";}return "+Z";
}

fn sl_wrapped(c,y,text,tone,lines) {
    if !load64(c) {return y;}
    let w=load64(c+8);
    return puppy_mrc_wrapped_text(load64(c),w,load64(c+16),18,y,w-12,18,text,puppy_toolbar_font,tone,lines);
}

fn sl_support_panel(c,y,settings) {
    let w=load64(c+8);
    sl_box(c,16,y,w-32,1,0x344953);
    sl_section(c,y+25,"Supports");
    let plan=load64(sl_job+112);
    let on=j_integer(settings,"supports");let bed=j_integer(settings,"bedOnly");
    if plan && load64(plan+16) {
        sl_button(c,49,w-168,y+7,150,26,m_cat("Roof  ",m_cat(m_int(load64(plan+64)),"  →")),0);
        sl_box(c,w-161,y+14,3,12,sl_role_color(5));
    }else {sl_label(c,w-111,y+25,w-12,"S to toggle");}
    sl_button(c,46,18,y+39,49,29,"Off",!on);
    sl_button(c,47,70,y+39,79,29,"Bed only",on && bed);
    sl_button(c,48,152,y+39,w-170,29,"Everywhere",on && !bed);
    let note="Preview removable support material.";
    if on {
        if !plan {note="Resolve machine limits first.";}
        else if load64(plan+40) {note="Some overhangs need support on the part.";}
        else if !load64(plan+16) {
            note="No overhangs need support.";
            if load64(sl_job+72) {note="No room for supports below overhangs.";}
        }else {
            let range=m_cat(m_int(load64(plan+16)),m_cat("–",m_int(load64(plan+24))));
            note=m_cat("Layers ",m_cat(range,"  ·  1 layer gap"));
        }
    }
    if plan && load64(plan+40) {sl_box(c,9,y+74,3,15,0xf6b863);}
    sl_label(c,18,y+86,w-9,note);
    return y+98;
}

fn sl_machine_panel(c,y,settings) {
    let w=load64(c+8);
    sl_box(c,16,y,w-32,1,0x344953);
    let action="Check in Creality Print";let style=2;
    if sl_check_pid {action="Checking in Creality Print…";style=4;}
    else if puppy_web_mode {action="Native app required";style=4;}
    else if load64(load64(sl_job+32)+48) {action="Choose a part first";style=4;}
    else if sl_blocked(sl_job) {action="Resolve limits first";style=4;}
    else if sl_result {action="Check again in Creality Print";style=0;}
    sl_button(c,34,18,y+11,w-36,34,action,style);
    let choice=sl_filament_choice();
    if m_len(choice) {
        let n=0;while load8(choice+n) && load8(choice+n)!=64 {n=n+1;}
        if n>0 && load8(choice+n-1)==32 {n=n-1;}
        let custom=m_len(j_string(settings,"filament"))!=0;
        sl_label(c,18,y+71,82,"Filament");
        sl_button(c,37,80,y+53,68,27,"Saved",!custom);
        sl_button(c,38,151,y+53,w-169,27,m_slice(choice,n),custom);y=y+36;
    }
    let gyroid=j_integer(settings,"gyroid");
    sl_label(c,18,y+71,82,"Infill");
    sl_button(c,44,80,y+53,68,27,"Saved",!gyroid);
    sl_button(c,45,151,y+53,w-169,27,"Gyroid",gyroid);
    y=y+104;
    if !sl_result {
        sl_label(c,18,y,w-12,"Offline check with saved presets.");
        sl_label(c,18,y+19,w-12,"Preview paths are simulated.");
        return y+26;
    }
    let result=j_parse(sl_result+24);
    if !j_value(j_get(result,"ok")) {return sl_wrapped(c,y,j_string(result,"error"),234,12);}
    let grams=puppy_display_number(cg_number_bounded(j_get(result,"filamentGrams"),1000000));
    let stats=m_cat(j_string(result,"estimatedTime"),m_cat("   ·   ",m_cat(grams,m_cat(" g ",j_string(result,"material")))));
    sl_value(c,18,y,w-10,stats);
    let detail="No support paths";if j_value(j_get(result,"supportPaths")) {detail="Includes supports";}
    sl_label(c,18,y+20,w-10,m_cat(m_int(j_integer(result,"layers")),m_cat(" layers   ·   ",detail)));
    let mismatch=sl_material_warning(sl_job,result);
    if mismatch {
        sl_box(c,9,y+29,3,18,0xf6b863);
        sl_text(c,18,y+43,w-10,mismatch,229,sl_label_font);y=y+22;
    }
    let warning=j_string(result,"warning");
    if m_len(warning) {
        if m_eq(warning,"It seems object part.stl has floating regions. Please re-orient the object or enable support generation.") {
            warning="Floating regions. Try supports or another build direction.";
        }else if m_eq(warning,"It seems object part.stl has floating cantilever. Please re-orient the object or enable support generation.") {
            warning="Floating cantilever. Try supports or another build direction.";
        }
        sl_box(c,9,y+29,3,18,0xf6b863);
        return sl_wrapped(c,y+43,warning,228,16);
    }
    sl_dot(c,22,y+38,4,0x60e6c1);
    sl_value(c,34,y+43,w-10,"Sliced without warnings");
    return y+52;
}

fn sl_sidebar(c) {
    let w=load64(c+8);let h=load64(c+16);let y=-sl_scroll;
    let settings=load64(sl_job+40);let k1=m_eq(j_string(settings,"printer"),"k1-max");
    sl_box(c,0,0,w,h,0x192a32);sl_box(c,0,0,1,h,0x36505b);
    sl_section(c,y+24,"Printer");
    sl_label(c,w-123,y+24,w-10,m_cat(sl_mm(j_integer(settings,"nozzle"))," mm nozzle"));
    let mid=w/2;
    sl_button(c,10,18,y+35,mid-20,31,"Generic FDM",!k1);
    sl_button(c,11,mid+2,y+35,w-mid-20,31,"K1 Max",k1);
    sl_label(c,18,y+86,w-14,m_cat("Bed    ",sl_dims(j_integer(settings,"bedX")*1000,j_integer(settings,"bedY")*1000,j_integer(settings,"bedZ")*1000)));
    sl_box(c,16,y+98,w-32,1,0x344953);
    sl_section(c,y+121,"Build direction");
    sl_label(c,w-120,y+121,w-8,"Axis pointing up");
    let i=0;
    while i<6 {
        let x=18+(w-33)*i/6;
        sl_button(c,20+i,x,y+131,18+(w-33)*(i+1)/6-x-3,30,sl_axis_label(i),j_integer(settings,"axis")==i);
        i=i+1;
    }
    sl_stepper(c,y+174,"Layer height",m_cat(sl_mm(j_integer(settings,"layer"))," mm"),12);
    sl_stepper(c,y+210,"Walls",m_int(j_integer(settings,"walls")),14);
    sl_stepper(c,y+246,"Infill",m_cat(m_int(j_integer(settings,"infill")),"%"),16);
    sl_box(c,16,y+288,w-32,1,0x344953);
    sl_section(c,y+312,"Geometry check");
    let status="Fits bed";let color=0x60e6c1;
    if sl_risky(sl_job) {status="Review";color=0xf6b863;}
    if sl_blocked(sl_job) {status="Blocked";color=0xff776a;}
    sl_dot(c,w-97,y+307,4,color);sl_value(c,w-85,y+312,w-8,status);
    sl_value(c,18,y+336,w-12,sl_dims(load64(sl_job),load64(sl_job+8),load64(sl_job+16)));
    y=y+357;
    if !load64(sl_job+80) {sl_value(c,18,y,w-8,"Exceeds build volume");y=y+20;}
    if !load64(sl_job+88) {
        sl_value(c,18,y,w-8,m_cat("Use ",m_cat(sl_mm(j_integer(settings,"minLayer")),m_cat("–",m_cat(sl_mm(j_integer(settings,"maxLayer"))," mm layers")))));
        y=y+20;
    }
    if load64(load64(sl_job+32)+48) {sl_value(c,18,y,w-8,"Assembly in place. Select a part.");y=y+20;}
    if !load64(sl_job+56) {sl_value(c,18,y,w-8,"No flat face on the bed");}
    else {sl_label(c,18,y,w-8,m_cat("Bed contact    ",m_cat(sl_dim(load64(sl_job+56))," mm²")));}
    y=y+11;
    if load64(sl_job+72) {
        let label="Overhangs";if !sl_show_risk {label="Show risks";}
        sl_button(c,30,18,y,mid-21,28,label,0);
        if sl_show_risk {sl_box(c,23,y+8,3,12,0xff776a);}
        sl_button(c,31,mid+2,y,w-mid-20,28,m_cat("Layer ",m_cat(m_int(load64(sl_job+72)),"  →")),3);
        y=y+39;
    }else {sl_label(c,18,y+12,w-8,"No steep overhangs found");y=y+27;}
    y=sl_support_panel(c,y,settings);
    if k1 && !puppy_web_mode {y=sl_machine_panel(c,y,settings);}
    else {
        sl_box(c,16,y,w-32,1,0x344953);
        sl_section(c,y+26,"Simulation");
        let totals=load64(sl_job+104);let n=load64(sl_job+48);
        if load64(totals)==n {
            let metres=sl_mm((sl_filament_um(totals)+5000)/10000*10);
            sl_value(c,18,y+51,w-12,m_cat("Est. ",m_cat(metres," m of 1.75 mm filament")));
            if load64(totals+64)>0 {
                let um=load64(totals+64)*1000/2405282;
                let length=m_cat(sl_mm((um+5000)/10000*10)," m");
                if um<1000000 {length=m_cat(sl_mm((um+500)/1000*1000)," mm");}
                sl_label(c,18,y+72,w-10,m_cat("Includes ",m_cat(length," for supports")));
                y=y+20;
            }
            if load64(totals+8) {
                sl_button(c,36,18,y+62,w-36,28,m_cat("Empty layer ",m_cat(m_int(load64(totals+16)),"  →")),3);y=y+99;
            }else {sl_label(c,18,y+72,w-10,m_cat("Paths on all ",m_cat(m_int(n)," layers")));y=y+82;}
        }else {
            let action="Analyze all layers";let style=2;
            if sl_blocked(sl_job) {style=4;action="Resolve limits first";}
            else if sl_scanning {action=m_cat("Pause   ·   ",m_cat(m_int(load64(totals)*100/n),"%"));style=0;}
            else if load64(totals) {action="Resume analysis";}
            sl_button(c,35,18,y+38,w-36,34,action,style);y=y+80;
        }
        sl_label(c,18,y+14,w-10,"Rectilinear infill · 0.42 mm lines");
        if puppy_web_mode {sl_label(c,18,y+35,w-10,"Use the native app for Creality Print.");}
        else {sl_label(c,18,y+35,w-10,"Choose K1 Max to check in Creality Print.");}
        y=y+45;
    }
    if load64(c) {
        sl_scroll_max=sl_max(0,y+sl_scroll+13-h);
        if sl_scroll_max>0 {
            let thumb=h*h/(h+sl_scroll_max);
            sl_box(c,w-5,(h-thumb)*sl_scroll/sl_scroll_max,3,thumb,0x64808b);
        }
    }
    return load64(c+40);
}

fn sl_legend(c,x,y,label,color) {
    sl_box(c,x,y-9,11,9,color);sl_label(c,x+17,y,load64(c+8)-6,label);return 1;
}

fn sl_footer(c) {
    let w=load64(c+8);let h=load64(c+16);let n=load64(sl_job+48);
    sl_box(c,0,0,w,h,0x16262e);sl_box(c,0,0,w,1,0x36505b);
    let play="Play";if sl_playing {play="Pause";}
    sl_button(c,40,16,12,65,30,play,2);
    sl_button(c,41,88,12,34,30,"‹",0);sl_button(c,42,126,12,34,30,"›",0);
    let count=m_cat("Layer ",m_cat(m_int(sl_index),m_cat(" / ",m_int(n))));
    sl_value(c,174,32,w-10,count);
    let z=m_cat("Z  ",m_cat(sl_dim(sl_layer_z(sl_job,sl_index))," mm"));
    if w>=438 {sl_value(c,329,32,w-10,z);}
    if w>=570 {
        let path=m_cat(sl_dim(sl_shown_length*1000)," mm path");
        let start=sl_max(438,w-18-puppy_toolbar_text_width(path));sl_label(c,start,32,w-10,path);
    }
    let track=sl_max(1,w-44);let progress=0;if n>1 {progress=track*(sl_index-1)/(n-1);}
    sl_box(c,22,58,track,5,0x405963);sl_box(c,22,58,progress,5,0x39b6a4);
    sl_dot(c,22+progress,60,8,0x60e6c1);sl_dot(c,22+progress,60,3,0x1d4b4d);
    sl_hit(c,43,10,46,w-20,28);
    if h>80 {
        if sl_notice {sl_value(c,17,93,w-10,sl_notice+24);}
        else if sl_shown_error {sl_value(c,17,93,w-10,sl_shown_error+24);}
        else if !sl_shown_count {sl_value(c,17,93,w-10,"No simulated paths on this layer");}
        else {
            sl_legend(c,18,93,"Outer",sl_role_color(0));sl_legend(c,88,93,"Inner",sl_role_color(1));
            sl_legend(c,155,93,"Infill",sl_role_color(2));sl_legend(c,217,93,"Skin",sl_role_color(3));
            let edge=282;let y=93;
            if h>108 {edge=18;y=116;}
            if load64(sl_job+112) {
                sl_legend(c,edge,y,"Support",sl_role_color(4));edge=edge+86;
                sl_legend(c,edge,y,"Interface",sl_role_color(5));edge=edge+91;
            }
            if sl_show_risk && load64(sl_job+64)>0 && w>=edge+87 {
                sl_legend(c,edge,y,"Overhang",0xff776a);edge=edge+95;
            }
            if w>=edge+181 {sl_label(c,w-174,y,w-8,"Space to play  ·  ← → step");}
        }
    }
    return load64(c+40);
}

fn sl_parts() {
    let doc=puppy_project_ro();let item=cad_project_item(doc);
    let rows=cg_array();
    if m_eq(j_string(item,"type"),"assembly") {cg_push(rows,item);}
    return sl_list_parts(rows,j_get(doc,"items"));
}
fn sl_visible(w,h,n) {return sl_min(sl_max(1,(h-sl_header_height(w)-14)/32),n);}
fn sl_part_menu(c,items) {
    let w=load64(c+8);let h=load64(c+16);
    sl_box(c,0,0,w,h,0x41616d);sl_box(c,1,1,w-2,h-2,0x192a32);
    let n=cg_count(items);let visible=(h-8)/32;
    sl_offset=puppy_limit(sl_offset,0,sl_max(0,n-visible));
    let i=0;
    while i<visible {
        let row=cg_at(items,i+sl_offset);let y=4+i*32;
        let item_id=j_string(row,"id");
        if m_eq(item_id,sl_selected+24) {sl_box(c,4,y,w-8,31,0x16695f);}
        else if i+sl_offset==sl_hot_part {sl_box(c,4,y,w-8,31,0x304b56);}
        let type="Part";if m_eq(j_string(row,"type"),"assembly") {type="Assembly";}
        sl_value(c,12,y+21,w-90,j_string(row,"name"));sl_label(c,w-82,y+21,w-9,type);
        sl_hit(c,100+i+sl_offset,0,y,w,32);
        i=i+1;
    }
    if visible<n {sl_box(c,w-5,4+(h-8)*sl_offset/n,3,(h-8)*visible/n,0x60e6c1);}
    return load64(c+40);
}

fn sl_action_at(x,y,w,h) {
    let top=sl_header_height(w);let bottom=sl_footer_height(w,h);
    let vw=sl_view_width(w);let side=sl_side_width(w);
    if y<top {return sl_header(sl_canvas(0,w,top,x,y));}
    if sl_choose {
        let items=sl_parts();
        return sl_part_menu(sl_canvas(0,sl_part_width(w),sl_visible(w,h,cg_count(items))*32+8,x-sl_part_x(w),y-top),items);
    }
    if (vw<w || sl_settings_open) && x>=w-side {return sl_sidebar(sl_canvas(0,side,h-top,x-w+side,y-top));}
    if y>=h-bottom {return sl_footer(sl_canvas(0,vw,bottom,x,y-h+bottom));}
    return -1;
}

fn sl_blit(tex,c,x,y,pw,ph) {
    let w=gui_width(load64(puppy_device));let h=gui_height(load64(puppy_device));
    let width=load64(c+8);let height=load64(c+16);
    let x0=x*pw/w;let x1=(x+width)*pw/w;let y0=y*ph/h;let y1=(y+height)*ph/h;
    return puppy_ui_upload(tex,load64(c),width,height)
        && render_ui_draw(puppy_device,puppy_toolbar_quad,tex,x0,ph-y1,x1-x0,y1-y0);
}

fn sl_draw(pw,ph,do_swap) {
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    if w<1 || h<1 {return 1;}
    if !sl_header_tex {
        sl_header_tex=render_rgba_texture(puppy_device);sl_footer_tex=render_rgba_texture(puppy_device);
        sl_panel_tex=render_rgba_texture(puppy_device);sl_menu_tex=render_rgba_texture(puppy_device);
        sl_label_font=tf_font_open(puppy_toolbar_context,"sans-serif",13,0,0);
        sl_heading_font=tf_font_open(puppy_toolbar_context,"sans-serif",16,1,0);
        if !sl_label_font {sl_label_font=puppy_toolbar_font;}
        if !sl_heading_font {sl_heading_font=puppy_toolbar_font;}
    }
    let top=sl_header_height(w);let bottom=sl_footer_height(w,h);
    let vw=sl_view_width(w);let side=sl_side_width(w);
    if !render_begin(puppy_device,0,pw,ph) {return 0;}
    render_clear_color(puppy_device,13,25,32,255);
    if h<=top+bottom || w<260 {return render_finish(puppy_device,do_swap);}
    let y1=(h-bottom)*ph/h;
    if !render_viewport(puppy_device,0,ph-y1,vw*pw/w,y1-top*ph/h) {return 0;}
    if !sl_scene(sl_job,sl_index,vw,h-top-bottom) {return 0;}
    let rgb=puppy_ui_framebuffer(sl_max(w*sl_max(top,bottom),sl_max(304,side)*h)*4);if !rgb {return 0;}
    let c=sl_canvas(rgb,w,top,0,0);sl_header(c);
    if !sl_blit(sl_header_tex,c,0,0,pw,ph) {return 0;}
    c=sl_canvas(rgb,vw,bottom,0,0);sl_footer(c);
    if !sl_blit(sl_footer_tex,c,0,h-bottom,pw,ph) {return 0;}
    if vw<w || sl_settings_open {
        c=sl_canvas(rgb,side,h-top,0,0);sl_sidebar(c);
        if sl_scroll>sl_scroll_max {sl_scroll=sl_scroll_max;sl_sidebar(c);}
        if !sl_blit(sl_panel_tex,c,w-side,top,pw,ph) {return 0;}
    }
    if sl_choose {
        let items=sl_parts();let visible=sl_visible(w,h,cg_count(items));
        c=sl_canvas(rgb,sl_part_width(w),visible*32+8,0,0);sl_part_menu(c,items);
        if !sl_blit(sl_menu_tex,c,sl_part_x(w),top,pw,ph) {return 0;}
    }
    return render_finish(puppy_device,do_swap);
}
