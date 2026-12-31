// Project each labelled cube face onto the camera's right and up axes. Mouse
// picking inverts the same two projected edges used to draw each face.
global puppy_cube_quad=0;
global puppy_cube_atlas=0;
global puppy_views_open=0;
global puppy_named_atlas=0;
global puppy_named_gen=-1;
global PUPPY_NAMED_VIEWS=10;
global puppy_menu_rows=0;
global puppy_menu_x=0;
global puppy_menu_y=0;
// The context menu starts with either Fix, Unfix or Fit view; Fit view is last.
global puppy_menu_first=0;
global puppy_menu_selected=0;
global PUPPY_VIEW_ATLAS_HEIGHT=960;
fn puppy_view_name(face) {
    if face==0 {return "Front";}if face==1 {return "Right";}if face==2 {return "Top";}
    if face==3 {return "Back";}if face==4 {return "Left";}if face==5 {return "Bottom";}return "Isometric";
}
fn puppy_standard_view(face) {
    puppy_views_open=0;
    render_orbit_standard_view(puppy_orbit,face);
    puppy_hover_clear();
    let project=puppy_project_ro();
    if cad_project_is_studio(project) {render_orbit_fit(puppy_orbit);}
    return puppy_title(project,m_cat(puppy_view_name(face)," view"));
}
// Assembly-authored inspection views. Store the eye and sight line in model
// coordinates so a different overall bounding box (e.g. open doors) doesn't
// move the viewer. Invalid optional metadata must not disturb the camera.
fn puppy_named_views() {
    if !puppy_views_open || puppy_draft || puppy_pcb3d_active() || puppy_isolated || puppy_sketch {return 0;}
    let data=j_get(cad_project_item(puppy_project_ro()),"data");
    let views=j_get(data,"cameraViews");
    if !j_get(data,"instances") || j_kind(views)!=3 {return 0;}
    let rows=cg_array();
    let v=pc_first(views);let i=0;
    while v && i<PUPPY_NAMED_VIEWS {
        let name=j_string(v,"name");
        if m_len(name) && m_len(name)<=48 {
            let err=cg_error;cg_error=0;
            let eye=puppy_live_vec3(j_get(v,"eyeMm"));
            let target=puppy_live_vec3(j_get(v,"targetMm"));
            if eye && target && !cg_error {
                let delta=cg_sub(eye,target);
                if cg_abs(load64(delta))>=1000 || cg_abs(load64(delta+8))>=1000 || cg_abs(load64(delta+16))>=1000 {
                    let view=m_take(32);store64(view,name);store64(view+8,eye);store64(view+16,delta);
                    store64(view+24,j_string(v,"anchorId"));cg_push(rows,view);
                }
            }
            cg_error=err;
        }
        v=load64(v+24);i=i+1;
    }
    return rows;
}
fn puppy_named_view(view) {
    puppy_views_open=0;
    let eye=load64(view+8);let normal=load64(view+16);
    // Reframe a control at its current position only when its preset is
    // selected. The camera stays put while the mechanism itself runs.
    let anchor=puppy_product_anchor_delta(load64(view+24));
    if anchor {
        eye=ca_point(anchor,eye);
        normal=cg_sub(ca_point(anchor,normal),anchor+72);
    }
    let length2=0;let k=0;
    while k<24 {let d=load64(normal+k)/1000;length2=length2+d*d;k=k+8;}
    puppy_camera_align_normal(normal);
    render_orbit_set_ortho(puppy_orbit,0);
    let rad=puppy_radius_mm();
    render_orbit_set_zoom(puppy_orbit,puppy_limit((render_root(length2)-2000)/(10*rad),12,2000));
    // The orbit radius is quantized. Put that rounding into the target
    // offset instead of displacing the eye through a nearby surface.
    let distance=puppy_distance();k=0;
    while k<24 {
        store64(puppy_pan+k,load64(eye+k)-load64(puppy_center+k)*1000000+distance*load64(puppy_cam_basis+48+k));
        k=k+8;
    }
    return puppy_title(puppy_project_ro(),m_cat(load64(view)," view"));
}
fn puppy_named_labels(views) {
    if puppy_named_atlas && puppy_named_gen==puppy_doc_gen {return 1;}
    if !puppy_named_atlas {puppy_named_atlas=render_rgba_texture(puppy_device);}
    if !puppy_named_atlas {return 0;}
    let w=96;let h=24*PUPPY_NAMED_VIEWS;let rgb=m_take(w*h*4);
    let i=0;
    while i<cg_count(views) {
        let y=24*i;
        puppy_ui_rect(rgb,w,h,0,y,w,24,36,53,57);
        puppy_ui_rect(rgb,w,h,0,y+23,w,1,63,87,88);
        puppy_ui_rect(rgb,w,h,1,y+2,3,20,143,217,184);
        puppy_ui_text(rgb,w,h,10,y+17,load64(cg_at(views,i)),94);
        i=i+1;
    }
    if !render_rgba_upload(puppy_device,puppy_named_atlas,rgb,w,h,1) {return 0;}
    puppy_named_gen=puppy_doc_gen;
    return 1;
}
fn puppy_cube_init() {
    puppy_cube_quad=render_atlas_quad(puppy_device);
    if !puppy_cube_quad {return 0;}
    puppy_cube_atlas=render_rgba_texture(puppy_device);if !puppy_cube_atlas {return 0;}
    // Six square face labels followed by the view chooser and normal/focused context actions.
    let font=tf_font_open(puppy_toolbar_context,"sans-serif",28,0,0);if !font {return 0;}
    let w=96;let h=PUPPY_VIEW_ATLAS_HEIGHT;let rgb=m_take(w*h*4);let i=0;
    while i<6 {
        let y=i*96;puppy_ui_rect(rgb,w,h,0,y,96,96,92,129,126);
        puppy_ui_rect(rgb,w,h,3,y+3,90,90,44+(i%3)*3,66+(i%3)*3,69+(i%3)*3);
        let label=puppy_view_name(i);let shape=tf_shape(font,label,m_len(label),0);
        let width=0;if shape {
            let j=0;while j<load64(shape) {width=width+load64(shape+64+j*48+16);j=j+1;}tf_shape_free(shape);
        }
        puppy_ui_font_text(rgb,w,h,(96-width/64)/2,y+58,label,95,font);i=i+1;
    }
    i=0;while i<14 {
        let y=576+i*24;let label="Views";if i {label=puppy_view_name(i-1);}
        if i>=8 {
            let action=(i-8)%3;label="Fit view";if action==0 {label="Fix";}if action==1 {label="Unfix";}
        }
        puppy_ui_rect(rgb,w,h,0,y,96,24,36,53,57);
        puppy_ui_rect(rgb,w,h,0,y+23,96,1,63,87,88);
        if i>=11 {puppy_ui_rect(rgb,w,h,1,y+2,3,20,143,217,184);}
        puppy_ui_text(rgb,w,h,10,y+17,label,94);
        if !i {
            let k=0;while k<4 {puppy_ui_rect(rgb,w,h,76+k,y+10+k,7-2*k,1,200,216,214);k=k+1;}
        }
        i=i+1;
    }
    // Both positions of the lighting switch share the cube's texture.
    let small=tf_font_open(puppy_toolbar_context,"sans-serif",12,0,0);if !small {return 0;}
    i=0;while i<2 {
        let y=912+24*i;
        puppy_ui_rect(rgb,w,h,0,y,96,24,36,53,57);
        puppy_ui_rect(rgb,w,h,48*i,y,48,24,48,97,84);
        puppy_ui_rect(rgb,w,h,48*i,y+22,48,2,143,217,184);
        puppy_ui_font_text(rgb,w,h,(48-puppy_ui_font_text_width(small,"Design"))/2,y+16,"Design",47,small);
        puppy_ui_font_text(rgb,w,h,48+(48-puppy_ui_font_text_width(small,"Studio"))/2,y+16,"Studio",95,small);
        i=i+1;
    }
    return render_rgba_upload(puppy_device,puppy_cube_atlas,rgb,w,h,1);
}
fn puppy_show_lighting(h,menu_y) {return puppy_scene_drawn && !puppy_views_open && h>=menu_y+56;}
fn puppy_cube_available() {
    if veh_view && (gui_width(load64(puppy_device))<460 || gui_height(load64(puppy_device))<450) {return 0;}
    return puppy_camera_available() || (puppy_draft && !puppy_reader_report && !puppy_loft_open);
}
fn puppy_cube_top() {
    if puppy_pcb3d_active() {return 122;}
    return 80;
}
fn puppy_cube_basis() {
    if puppy_draft && !puppy_draft_3d && puppy_draft_resolve_frame(puppy_project_ro()) {
        let u=puppy_draft_frame+24;let v=puppy_draft_frame+48;let n=puppy_draft_frame+72;
        let out=m_take(72);let k=0;
        while k<24 {
            store64(out+k,load64(u+k)/1000);
            store64(out+24+k,load64(v+k)/1000);
            store64(out+48+k,-load64(n+k)/1000);
            k=k+8;
        }
        render_normalize(out);render_normalize(out+24);render_normalize(out+48);
        return out;
    }
    let window=load64(puppy_device);
    let w=gui_width(window);let h=gui_height(window);
    if w>0 && h>0 && puppy_sync_view(w,h) {return render_view_basis(puppy_view);}
    return puppy_cam_basis;
}
fn puppy_cube_rect(x,y,w,h) {
    let window=load64(puppy_device);let width=gui_width(window);let height=gui_height(window);
    let pw=gui_pixel_width(window);let ph=gui_pixel_height(window);
    return render_viewport(puppy_device,x*pw/width,ph-(y+h)*ph/height,(x+w)*pw/width-x*pw/width,(y+h)*ph/height-y*ph/height);
}
fn puppy_cube_draw() {
    if !puppy_cube_available() {puppy_views_open=0;return 1;}
    let window=load64(puppy_device);let width=gui_width(window);let x=width-104;let h=gui_height(window);
    let pw=gui_pixel_width(window);let ph=gui_pixel_height(window);
    let top=puppy_cube_top();let menu_y=top+90;
    let bottom_pad=0;if puppy_pcb3d_active() {bottom_pad=26;}
    if x<0 || h<top+116+bottom_pad {return 1;}
    if !puppy_cube_quad && !puppy_cube_init() {return 0;}
    let basis=puppy_cube_basis();
    let vx=x*pw/width;let vy=ph-(top+96)*ph/h;
    let vw=(x+96)*pw/width-vx;let vh=ph-top*ph/h-vy;
    if !render_view_cube_draw(puppy_device,puppy_cube_quad,puppy_cube_atlas,basis,RENDER_UP_Z,vx,vy,vw,vh,96,PUPPY_VIEW_ATLAS_HEIGHT) {return 0;}
    let views=puppy_named_views();let total=8+cg_count(views);
    let i=0;let count=1;if puppy_views_open {count=total;}
    if total>8 && !puppy_named_labels(views) {return 0;}
    // Drawing and picking use the same row height on short windows.
    let row=puppy_limit((h-menu_y-bottom_pad)/total,1,24);
    while i<count {
        puppy_cube_rect(x,menu_y+i*row,96,row);
        let tex=puppy_cube_atlas;let offset=576+i*24;let height=PUPPY_VIEW_ATLAS_HEIGHT;
        if i>=8 {tex=puppy_named_atlas;offset=(i-8)*24;height=PUPPY_NAMED_VIEWS*24;}
        if !render_atlas_draw(puppy_device,puppy_cube_quad,tex,0,0,1,0,0,1,1,offset,24,height) {return 0;}
        i=i+1;
    }
    if puppy_show_lighting(h,menu_y) {
        puppy_cube_rect(x,menu_y+28,96,24);
        if !render_atlas_draw(puppy_device,puppy_cube_quad,puppy_cube_atlas,0,0,1,0,0,1,1,912+24*puppy_studio,24,PUPPY_VIEW_ATLAS_HEIGHT) {return 0;}
    }
    if puppy_menu_rows {
        i=0;while i<puppy_menu_rows {
            let action=puppy_menu_first;if i {action=2;}
            if i==puppy_menu_selected {action=action+3;}
            puppy_cube_rect(puppy_menu_x,puppy_menu_y+i*24,96,24);
            if !render_atlas_draw(puppy_device,puppy_cube_quad,puppy_cube_atlas,0,0,1,0,0,1,1,768+action*24,24,PUPPY_VIEW_ATLAS_HEIGHT) {return 0;}
            i=i+1;
        }
    }
    return 1;
}
fn puppy_menu_activate(row) {
    puppy_menu_rows=0;
    if row || puppy_menu_first==2 {return puppy_fit();}
    return puppy_command(19,0);
}
fn puppy_context_event(event) {
    let kind=gui_event_kind(event);let key=gui_event_code(event);
    if !puppy_menu_rows {
        if kind!=GUI_KEY_DOWN || puppy_search_active || puppy_sketch || puppy_empty || puppy_button {return 0;}
        if key!=101 && key!=118 && !(key==67 && (gui_event_modifiers(event)&3)) {return 0;}
        let window=load64(puppy_device);
        return puppy_open_context_menu(gui_width(window)/2,gui_height(window)/2,0);
    }
    if kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_MOVE {
        let x=gui_event_x(event)-puppy_menu_x;let y=gui_event_y(event)-puppy_menu_y;
        let inside=x>=0 && x<96 && y>=0 && y<24*puppy_menu_rows;
        if kind==GUI_MOUSE_MOVE {
            if inside {puppy_menu_selected=y/24;}return 1;
        }
        if inside && gui_event_button(event)==1 {return puppy_menu_activate(y/24);}
        puppy_menu_rows=0;return 0;
    }
    if kind==GUI_KEY_DOWN {
        if key==40 || key==88 || key==44 {return puppy_menu_activate(puppy_menu_selected);}
        if key==GUI_KEY_DOWN_ARROW || key==GUI_KEY_UP_ARROW {puppy_menu_selected=(puppy_menu_selected+1)%puppy_menu_rows;}
        else if key==74 {puppy_menu_selected=0;}
        else if key==77 {puppy_menu_selected=puppy_menu_rows-1;}
        else if key==GUI_KEY_ESCAPE || key==43 {
            puppy_menu_rows=0;puppy_title(puppy_project_ro(),"Menu dismissed");
        }
        return 1;
    }
    if kind==GUI_RESIZE || kind==GUI_FOCUS && !gui_event_code(event) {puppy_menu_rows=0;return 1;}
    if kind==GUI_WHEEL {return 1;}
    return 0;
}
fn puppy_cube_click(x,y) {
    if !puppy_cube_available() || puppy_anchor {return 0;}
    let window=load64(puppy_device);let h=gui_height(window);x=x-gui_width(window)+104;
    let top=puppy_cube_top();let menu_y=top+90;
    let bottom_pad=0;if puppy_pcb3d_active() {bottom_pad=26;}
    if h<top+116+bottom_pad || x<0 || x>=96 || y<top {puppy_views_open=0;return 0;}
    let views=puppy_named_views();let total=8+cg_count(views);
    let row=puppy_limit((h-menu_y-bottom_pad)/total,1,24);
    if y>=menu_y && y<menu_y+row {puppy_views_open=!puppy_views_open;puppy_named_gen=-1;return 1;}
    if puppy_show_lighting(h,menu_y) && y>=menu_y+28 && y<menu_y+52 {return puppy_set_studio(x>=48);}
    if puppy_views_open && y>=menu_y+row && y<menu_y+total*row {
        if y>=menu_y+8*row {return puppy_named_view(cg_at(views,(y-menu_y)/row-8));}
        if puppy_draft && !puppy_draft_3d {puppy_draft_enter_3d(puppy_project_ro());}
        return puppy_standard_view((y-menu_y)/row-1);
    }
    puppy_views_open=0;if y>=menu_y {return 0;}
    let face=render_view_cube_pick(puppy_cube_basis(),RENDER_UP_Z,x,y-top,96,m_take(48));
    if face>=0 {
        if puppy_draft && !puppy_draft_3d {puppy_draft_enter_3d(puppy_project_ro());}
        return puppy_standard_view(face);
    }
    return 0;
}
