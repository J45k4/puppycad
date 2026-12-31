// Dynamic right-click context menu for selected 3D vertices, edges, faces, and 2D sketch vertices.
global puppy_vmenu_open=0;
global puppy_vmenu_x=0;
global puppy_vmenu_y=0;
global puppy_vmenu_choice=0;
global puppy_vmenu_tex=0;
global PUPPY_VMENU_WIDTH=196;
global PUPPY_VMENU_ROW=26;
global puppy_draft_notice=0;
global puppy_vmenu_profile=0;
global puppy_tmenu_group=0;
global puppy_tmenu_x=0;
global puppy_tmenu_choice=0;
global PUPPY_TMENU_WIDTH=248;
global PUPPY_TMENU_ROW=28;
global puppy_rect_tool=0;
global puppy_circle_tool=1;
global puppy_arc_tool=3;
global puppy_poly_tool=13;
global puppy_spline_tool=4;
global puppy_point_tool=-1;

fn puppy_tmenu_close() {
    if !puppy_tmenu_group {return 0;}
    puppy_tmenu_group=0;puppy_tmenu_choice=0;puppy_toolbar_dirty=1;return 1;
}
fn puppy_tmenu_entries(group) {
    cg_begin();
    let rows=cg_array();
    if group==1 {
        cg_push(rows,cg_v("Corner rectangle  (R)",0,puppy_icon_rect()));
        cg_push(rows,cg_v("Center rectangle  (Shift+R)",10,puppy_icon_center_rect()));
        cg_push(rows,cg_v("3-point rectangle  (T)",11,puppy_icon_3pt_rect()));
        cg_push(rows,cg_v("3-pt center rect  (Shift+T)",12,puppy_icon_3pt_center_rect()));
    }else if group==2 {
        cg_push(rows,cg_v("Center circle  (C)",1,puppy_icon_circle()));
        cg_push(rows,cg_v("Diameter circle  (Shift+D)",9,puppy_icon_diameter_circle()));
        cg_push(rows,cg_v("3-point circle  (Shift+C)",8,puppy_icon_3pt_circle()));
        cg_push(rows,cg_v("Ellipse  (Shift+E)",7,puppy_icon_ellipse()));
    }else if group==3 {
        cg_push(rows,cg_v("3-point arc  (A)",3,puppy_icon_arc()));
        cg_push(rows,cg_v("Tangent arc  (Shift+J)",-4,puppy_icon_tangent_arc()));
    }else if group==4 {
        cg_push(rows,cg_v("Polygon  (Shift+G)",13,puppy_icon_polygon()));
        cg_push(rows,cg_v("Slot  (Shift+S)",14,puppy_icon_slot()));
    }else if group==5 {
        cg_push(rows,cg_v("Fit spline  (S)",4,puppy_icon_spline()));
        cg_push(rows,cg_v("Control spline  (B)",5,puppy_icon_control_spline()));
        cg_push(rows,cg_v("Periodic spline  (K)",6,puppy_icon_periodic_spline()));
    }else if group==6 {
        cg_push(rows,cg_v("Point  (.)",-1,puppy_icon_point()));
        cg_push(rows,cg_v("Construction point  (Shift+.)", -2,puppy_icon_datum_point()));
    }else if group==7 {
        cg_push(rows,cg_v("Save  (Ctrl+S)",-101,puppy_icon_save()));
        cg_push(rows,cg_v("Save as...",-102,puppy_icon_save_as()));
        if puppy_file_format!=PUPPY_FILE_BINARY {cg_push(rows,cg_v("Save as binary (.pcad)...",-105,puppy_icon_save_as()));}
        if puppy_file_format!=PUPPY_FILE_JSON {cg_push(rows,cg_v("Save as JSON (.json)...",-106,puppy_icon_save_as()));}
        if puppy_file_format!=PUPPY_FILE_IR {cg_push(rows,cg_v("Save as text IR (.pcad.ir)...",-107,puppy_icon_save_as()));}
        cg_push(rows,cg_v("Rename file...  (Ctrl+Shift+S)",-103,puppy_icon_rename_file()));
        cg_push(rows,cg_v("New project...  (Ctrl+N)",-104,puppy_icon_new_file()));
        if sl_available() {cg_push(rows,cg_v("Slicer  (Ctrl+Shift+P)",-108,puppy_icon_export()));}
    }
    return rows;
}
fn puppy_tmenu_active_tool(group) {
    if group==1 {return puppy_rect_tool;}
    if group==2 {return puppy_circle_tool;}
    if group==3 {return puppy_arc_tool;}
    if group==4 {return puppy_poly_tool;}
    if group==5 {return puppy_spline_tool;}
    if group==6 {return puppy_point_tool;}
    return -999;
}
fn puppy_tmenu_open(group,x) {
    if puppy_tmenu_group==group {return puppy_tmenu_close();}
    let rows=puppy_tmenu_entries(group);let count=cg_count(rows);
    if !count {return 0;}
    let window=load64(puppy_device);let w=gui_width(window);
    let mw=puppy_limit(PUPPY_TMENU_WIDTH,1,w-8);
    puppy_tmenu_group=group;
    puppy_tmenu_x=puppy_limit(x,4,w-mw-4);
    let active=puppy_tmenu_active_tool(group);
    puppy_tmenu_choice=0;let i=0;
    while i<count {
        if load64(cg_at(rows,i)+8)==active {puppy_tmenu_choice=i;}
        i=i+1;
    }
    puppy_vmenu_close();puppy_menu_rows=0;puppy_views_open=0;puppy_design_menu_close();puppy_search_focus(0);
    puppy_toolbar_dirty=1;
    return 1;
}
fn puppy_tmenu_activate(choice) {
    let group=puppy_tmenu_group;
    let rows=puppy_tmenu_entries(group);
    let entry=cg_at(rows,choice);
    puppy_tmenu_close();
    if !entry {return 1;}
    let project=cad_project_open(puppy_history+24);
    let tid=load64(entry+8);
    if group==7 {
        if tid==-101 {return puppy_command(22,192);}
        if tid==-102 {return puppy_save_as_begin(project);}
        if tid==-103 {return puppy_rename_file_begin(project);}
        if tid==-104 {return puppy_new_project_begin(project);}
        if tid==-105 {return puppy_save_format_begin(project,PUPPY_FILE_BINARY);}
        if tid==-106 {return puppy_save_format_begin(project,PUPPY_FILE_JSON);}
        if tid==-107 {return puppy_save_format_begin(project,PUPPY_FILE_IR);}
        if tid==-108 {return sl_current();}
        return 1;
    }
    return puppy_draft_select_tool(project,tid);
}
fn puppy_tmenu_event(event) {
    if !puppy_tmenu_group {return 0;}
    if puppy_tmenu_group!=7 && (!puppy_draft || puppy_revolve_axis || puppy_curves_page) {puppy_tmenu_close();return 0;}
    let kind=gui_event_kind(event);let key=gui_event_code(event);
    let rows=puppy_tmenu_entries(puppy_tmenu_group);let count=cg_count(rows);
    if !count {puppy_tmenu_close();return 0;}
    let window=load64(puppy_device);let mw=puppy_limit(PUPPY_TMENU_WIDTH,1,gui_width(window)-8);
    if kind==GUI_MOUSE_MOVE || kind==GUI_MOUSE_DOWN {
        let ex=gui_event_x(event);let ey=gui_event_y(event);
        let dx=ex-puppy_tmenu_x;let dy=ey-75;
        let inside=dx>=0 && dx<mw && dy>=0 && dy<count*PUPPY_TMENU_ROW;
        if kind==GUI_MOUSE_MOVE {
            if inside {puppy_tmenu_choice=dy/PUPPY_TMENU_ROW;return 1;}
            return 0;
        }
        if inside && gui_event_button(event)==1 {return puppy_tmenu_activate(dy/PUPPY_TMENU_ROW);}
        let same_drop=ey>=42 && ey<68 && ex>=puppy_tmenu_x+26 && ex<puppy_tmenu_x+38;
        if puppy_tmenu_group==7 {same_drop=ey>=42 && ey<68 && ex>=164 && ex<180;}
        puppy_tmenu_close();
        if same_drop {return 1;}
        if ey>=42 && ey<68 {return 0;}
        return 1;
    }
    if kind==GUI_KEY_DOWN {
        if key==40 || key==88 || key==44 {return puppy_tmenu_activate(puppy_tmenu_choice);}
        if key==GUI_KEY_UP_ARROW || key==GUI_KEY_DOWN_ARROW {
            let step=1;if key==GUI_KEY_UP_ARROW {step=count-1;}
            puppy_tmenu_choice=(puppy_tmenu_choice+step)%count;return 1;
        }
        if key==GUI_KEY_ESCAPE {puppy_tmenu_close();return 1;}
        puppy_tmenu_close();return 0;
    }
    if kind==GUI_WHEEL || kind==GUI_RESIZE || (kind==GUI_FOCUS && !gui_event_code(event)) {
        puppy_tmenu_close();return 1;
    }
    return 0;
}
fn puppy_tmenu_draw(pw,ph) {
    if !puppy_tmenu_group || (puppy_tmenu_group!=7 && !puppy_draft) || puppy_reader_report {return 0;}
    let rows=puppy_tmenu_entries(puppy_tmenu_group);let count=cg_count(rows);
    if !count {puppy_tmenu_close();return 0;}
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    let mw=puppy_limit(PUPPY_TMENU_WIDTH,1,w-8);
    let mh=count*PUPPY_TMENU_ROW+2;
    let rgb=m_take(mw*mh*4);
    puppy_ui_rect(rgb,mw,mh,0,0,mw,mh,89,111,109);
    let i=0;while i<count {
        let entry=cg_at(rows,i);
        let top=1+i*PUPPY_TMENU_ROW;
        let label=load64(entry);let tid=load64(entry+8);let mask=load64(entry+16);
        let active=puppy_tmenu_group!=7 && puppy_tool==tid;
        if i==puppy_tmenu_choice {
            puppy_ui_rect(rgb,mw,mh,1,top,mw-2,PUPPY_TMENU_ROW,53,76,72);
            puppy_ui_rect(rgb,mw,mh,1,top+2,3,PUPPY_TMENU_ROW-4,143,217,184);
        }else if active {
            puppy_ui_rect(rgb,mw,mh,1,top,mw-2,PUPPY_TMENU_ROW,38,56,59);
            puppy_ui_rect(rgb,mw,mh,1,top+2,3,PUPPY_TMENU_ROW-4,143,217,184);
        }else {
            puppy_ui_rect(rgb,mw,mh,1,top,mw-2,PUPPY_TMENU_ROW,30,43,47);
        }
        puppy_ui_rect(rgb,mw,mh,1,top+PUPPY_TMENU_ROW-1,mw-2,1,44,62,65);
        puppy_bar_icon(rgb,mw,10,top+6,mask,236,0);
        puppy_ui_text(rgb,mw,mh,34,top+19,label,mw-8);
        i=i+1;
    }
    if !puppy_vmenu_tex {
        puppy_vmenu_tex=render_rgba_texture(puppy_device);
        if !puppy_vmenu_tex {return 0;}
    }
    puppy_ui_upload(puppy_vmenu_tex,rgb,mw,mh);
    let tx=puppy_tmenu_x;let ty=74;
    let x0=tx*pw/w;let x1=(tx+mw)*pw/w;let y0=ph-(ty+mh)*ph/h;let y1=ph-ty*ph/h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_vmenu_tex,x0,y0,x1-x0,y1-y0);
}

fn puppy_draft_notice_clear() {
    if !puppy_draft_notice {return 0;}
    puppy_drop(puppy_draft_notice);puppy_draft_notice=0;return 1;
}
fn puppy_draft_notice_set(message) {
    puppy_draft_notice_clear();
    if message && m_len(message) {puppy_draft_notice=puppy_snapshot(message);}
    return 1;
}
fn puppy_vmenu_close() {
    if !puppy_vmenu_open {return 0;}
    puppy_vmenu_open=0;puppy_vmenu_choice=0;puppy_vmenu_entity_clear();return 1;
}
fn puppy_vmenu_cleanup() {
    puppy_vmenu_close();puppy_tmenu_close();puppy_draft_notice_clear();
    puppy_vmenu_tex=0;return 1;
}
fn puppy_vmenu_find_instance_row(project,inst_id,expand_parent) {
    if !project || !inst_id || !m_len(inst_id) {return 0;}
    let active=cad_project_item(project);
    let rows=puppy_design_rows(project);let count=cg_count(rows);let i=0;
    while i<count {
        let r=cg_at(rows,i);
        if m_eq(load64(r+16),"instance") && m_eq(j_string(load64(r+24),"id"),inst_id)
            && puppy_design_owner(r)==active {return r;}
        i=i+1;
    }
    if !expand_parent {return 0;}
    let expanded=0;
    i=0;
    while i<count {
        let r=cg_at(rows,i);
        if m_eq(load64(r+16),"assembly") && load64(r+24)==active && load64(r+56) && !load64(r+72) {
            puppy_design_fold(r);
            expanded=1;
        }
        i=i+1;
    }
    if expanded {
        rows=puppy_design_rows(project);count=cg_count(rows);
    }
    let inst=pc_find(j_get(j_get(active,"data"),"instances"),inst_id);
    let gname=0;if inst {gname=j_string(inst,"group");}
    if gname && m_len(gname) {
        i=0;
        while i<count {
            let r=cg_at(rows,i);
            if m_eq(load64(r+16),"group") && m_eq(load64(r),gname) && puppy_design_owner(r)==active && load64(r+56) && !load64(r+72) {
                puppy_design_fold(r);
                expanded=1;
            }
            i=i+1;
        }
    }
    if expanded {
        return puppy_vmenu_find_instance_row(project,inst_id,0);
    }
    return 0;
}
fn puppy_vmenu_entries(project) {
    cg_begin();
    let rows=cg_array();
    if puppy_vmenu_open==1 {
        cg_push(rows,cg_v("Center view here",10,0));
        cg_push(rows,cg_v("Copy coordinates",11,0));
        if pc_nodes(cad_project_part(project)) {cg_push(rows,cg_v("New sketch...",12,0));}
        if !cad_project_is_studio(project) && m_eq(j_string(cad_project_item(project),"type"),"assembly") && !puppy_empty {
            cg_push(rows,cg_v("Mate",13,0));
        }
        if cad_project_is_studio(project) && puppy_pick_id && j_get(project,"assembly") {
            let pins=j_get(j_get(project,"assembly"),"fixed_instances");
            let label="Fix occurrence";if j_get(pins,puppy_pick_id+24) {label="Unfix occurrence";}
            cg_push(rows,cg_v(label,14,0));
        }
        if !puppy_empty {cg_push(rows,cg_v("Properties",32,0));}
        cg_push(rows,cg_v("Fit view",15,0));
        cg_push(rows,cg_v("Clear selection",16,0));
        if puppy_mrc_available(project) && m_eq(j_string(cad_project_item(project),"type"),"assembly") {
            cg_push(rows,cg_v("Analyse motor",64,0));
        }
        return rows;
    }
    if puppy_vmenu_open==2 {
        if puppy_selected_edge {
            cg_push(rows,cg_v("Fillet edge",20,0));
            cg_push(rows,cg_v("Chamfer edge",21,0));
        }
        if puppy_sel_edge_length>0 {cg_push(rows,cg_v("Copy length",22,0));}
        if !puppy_empty {cg_push(rows,cg_v("Properties",32,0));}
        cg_push(rows,cg_v("Fit view",15,0));
        cg_push(rows,cg_v("Clear selection",16,0));
        return rows;
    }
    if puppy_vmenu_open==3 {
        if puppy_selected_face {cg_push(rows,cg_v("New sketch on face",30,0));}
        if puppy_sel_face_normal_valid {
            cg_push(rows,cg_v("Normal to face",31,0));
            if !puppy_sec3d_active {
                cg_push(rows,cg_v("Section view",33,0));
            }else {
                if puppy_sec3d_active<PUPPY_SEC3D_MAX {cg_push(rows,cg_v("Add section cut",36,0));}
                cg_push(rows,cg_v("Replace section",33,0));
            }
        }
        if puppy_sec3d_active {
            cg_push(rows,cg_v("Flip section",34,0));
            cg_push(rows,cg_v("Exit section view",35,0));
        }
        if !puppy_empty {cg_push(rows,cg_v("Properties",32,0));}
        cg_push(rows,cg_v("Fit view",15,0));
        cg_push(rows,cg_v("Clear selection",16,0));
        return rows;
    }
    if puppy_vmenu_open==4 {
        cg_push(rows,cg_v("Line from vertex",40,0));
        cg_push(rows,cg_v("Circle at vertex",41,0));
        cg_push(rows,cg_v("Rectangle from vertex",42,0));
        if puppy_line_button(project) {cg_push(rows,cg_v("Dimensions & constraints",43,0));}
        cg_push(rows,cg_v("Center view here",44,0));
        cg_push(rows,cg_v("Copy coordinates",45,0));
        if puppy_sketch_sel_count()>0 || puppy_vmenu_entity {
            let cnt=puppy_sketch_sel_count();if !cnt {cnt=1;}
            cg_push(rows,cg_v(puppy_sketch_delete_menu_label(cnt),47,0));
        }
        cg_push(rows,cg_v("Clear selection",46,0));
        return rows;
    }
    if puppy_vmenu_open==5 && puppy_vmenu_profile>0 {
        let label=m_int(puppy_vmenu_profile);
        cg_push(rows,cg_v(m_cat("Extrude profile ",label),50,0));
        cg_push(rows,cg_v(m_cat("Select profile ",label),51,0));
        cg_push(rows,cg_v("Select regions",52,0));
        let cnt=1;let multi=puppy_sketch_sel_count();
        if multi>1 {
            let sketch=puppy_draft_sketch(project);let sk_id=j_string(sketch,"id");
            let model=puppy_sketch_model(project,sk_id);
            if model {
                let nodes=pc_nodes(cad_project_part(model));
                let pids=puppy_profile_entity_ids(nodes,pc_find(nodes,sk_id),puppy_vmenu_profile);
                let row=pc_first(pids);
                while row {if puppy_sketch_sel_has(j_value(row)) {cnt=multi;}row=load64(row+24);}
            }
        }
        cg_push(rows,cg_v(puppy_sketch_delete_menu_label(cnt),54,0));
        cg_push(rows,cg_v("Fit view",53,0));
        return rows;
    }
    if puppy_vmenu_open==7 && puppy_draft && puppy_sketch_sel_count()>0 {
        cg_push(rows,cg_v(puppy_sketch_delete_menu_label(puppy_sketch_sel_count()),70,0));
        if puppy_line_button(project) {cg_push(rows,cg_v("Dimensions & constraints",43,0));}
        cg_push(rows,cg_v("Fit view",53,0));
        cg_push(rows,cg_v("Clear selection",71,0));
        return rows;
    }
    if puppy_vmenu_open==6 && !cad_project_is_studio(project) && puppy_pick_id {
        let item=cad_project_item(project);
        let inst=0;
        if item && m_eq(j_string(item,"type"),"assembly") {
            inst=pc_find(j_get(j_get(item,"data"),"instances"),puppy_pick_id+24);
        }
        if inst {
            cg_push(rows,cg_v("Replace part",60,0));
            let clabel="Enable collision";
            if puppy_instance_collision_enabled(inst) {clabel="Disable collision";}
            cg_push(rows,cg_v(clabel,61,0));
            cg_push(rows,cg_v("Rename",62,0));
            cg_push(rows,cg_v("Properties",32,0));
            cg_push(rows,cg_v("Mate",13,0));
            if puppy_sel_face_normal_valid {
                if !puppy_sec3d_active {
                    cg_push(rows,cg_v("Section view",33,0));
                }else {
                    if puppy_sec3d_active<PUPPY_SEC3D_MAX {cg_push(rows,cg_v("Add section cut",36,0));}
                    cg_push(rows,cg_v("Replace section",33,0));
                }
            }
            if puppy_sec3d_active {
                cg_push(rows,cg_v("Flip section",34,0));
                cg_push(rows,cg_v("Exit section view",35,0));
            }
            cg_push(rows,cg_v("Fit view",15,0));
            cg_push(rows,cg_v("Clear selection",16,0));
            if sl_available() && m_len(j_string(inst,"partId")) {cg_push(rows,cg_v("Slice part",63,0));}
            if puppy_mrc_available(project) {cg_push(rows,cg_v("Analyse motor",64,0));}
        }
        return rows;
    }
    return rows;
}
fn puppy_vmenu_open_at(kind,x,y) {
    let project=puppy_project_ro();
    puppy_vmenu_open=kind;
    let rows=puppy_vmenu_entries(project);let count=cg_count(rows);
    if !count {puppy_vmenu_open=0;return 0;}
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    let mw=puppy_limit(PUPPY_VMENU_WIDTH,1,w-8);
    let mh=count*PUPPY_VMENU_ROW+2;
    puppy_vmenu_x=puppy_limit(x,4,w-mw-4);
    puppy_vmenu_y=puppy_limit(y,76,h-mh-4);
    puppy_vmenu_choice=0;
    puppy_menu_rows=0;puppy_views_open=0;puppy_design_menu_close();puppy_search_focus(0);
    return puppy_title(project,load64(cg_at(rows,0)));
}
fn puppy_vmenu_activate(choice) {
    let project=cad_project_open(puppy_history+24);
    let rows=puppy_vmenu_entries(project);
    let entry=cg_at(rows,choice);
    let vmenu_ent=0;
    if puppy_vmenu_entity {vmenu_ent=m_slice(puppy_vmenu_entity+24,m_len(puppy_vmenu_entity+24));}
    puppy_vmenu_close();
    if !entry {return 1;}
    let action=load64(entry+8);
    if action==63 {return sl_current();}
    if action==64 {return puppy_mrc_open_view(project,8,0);}
    if action==10 {
        store64(puppy_pan,puppy_sel_vx-load64(puppy_center)*1000000);
        store64(puppy_pan+8,puppy_sel_vy-load64(puppy_center+8)*1000000);
        store64(puppy_pan+16,puppy_sel_vz-load64(puppy_center+16)*1000000);
        puppy_hover_clear();
        return puppy_title(project,"Centered on vertex");
    }
    if action==11 {
        let coords=puppy_vertex_coords_text();
        gui_clipboard_copy(coords);
        return puppy_title(project,m_cat("Copied ",coords));
    }
    if action==12 {return puppy_start_plane_chooser(project);}
    if action==13 {return puppy_command(13,0);}
    if action==14 {return puppy_command(19,0);}
    if action==15 {return puppy_fit();}
    if action==16 {puppy_clear_pick();puppy_design_clear_selection();return puppy_title(project,"Selection cleared");}
    if action==20 {return puppy_edge_begin(project,1);}
    if action==21 {return puppy_edge_begin(project,0);}
    if action==22 && puppy_sel_edge_length>0 {
        let rounded=(puppy_sel_edge_length+5000)/10000*10000;
        let length_text=m_cat(puppy_display_number(rounded)," mm");
        gui_clipboard_copy(length_text);
        return puppy_title(project,m_cat("Copied ",length_text));
    }
    if action==30 && puppy_selected_face {return puppy_open_face_sketch(project,j_parse(puppy_selected_face+24));}
    if action==31 && puppy_sel_face_normal_valid {
        puppy_camera_align_normal(puppy_sel_face_normal);
        return puppy_title(project,"Normal to face");
    }
    if action==32 {return puppy_props_open_active(project);}
    if action==33 && puppy_sel_face_normal_valid && puppy_sel_face_point {
        puppy_sec3d_begin_face(load64(puppy_sel_face_point),load64(puppy_sel_face_point+8),load64(puppy_sel_face_point+16),
            load64(puppy_sel_face_normal),load64(puppy_sel_face_normal+8),load64(puppy_sel_face_normal+16));
        return puppy_title(project,"Section view — drag arrow or slider");
    }
    if action==34 {
        puppy_sec3d_flip();
        return puppy_title(project,"Section flipped");
    }
    if action==35 {
        puppy_sec3d_clear();
        return puppy_title(project,"Section view closed");
    }
    if action==36 && puppy_sel_face_normal_valid && puppy_sel_face_point {
        puppy_sec3d_add_face(load64(puppy_sel_face_point),load64(puppy_sel_face_point+8),load64(puppy_sel_face_point+16),
            load64(puppy_sel_face_normal),load64(puppy_sel_face_normal+8),load64(puppy_sel_face_normal+16));
        return puppy_title(project,"Added section cut — drag arrow or slider");
    }
    if action==40 || action==41 || action==42 {
        puppy_curves_page=0;puppy_tool=2;
        if action==41 {puppy_tool=1;}if action==42 {puppy_tool=0;}
        puppy_anchor=1;
        puppy_ax=puppy_sketch_sel_x;puppy_ay=puppy_sketch_sel_y;
        puppy_mx=puppy_sketch_sel_x;puppy_my=puppy_sketch_sel_y;
        return puppy_title(project,puppy_draft_hint());
    }
    if action==43 {return puppy_command(65,0);}
    if action==44 {
        puppy_draft_cx=puppy_sketch_sel_x;puppy_draft_cy=puppy_sketch_sel_y;
        return puppy_title(project,"Centered on vertex");
    }
    if action==45 {
        let coords=m_cat(puppy_display_number(puppy_sketch_sel_x),m_cat(", ",m_cat(puppy_display_number(puppy_sketch_sel_y)," mm")));
        gui_clipboard_copy(coords);
        return puppy_title(project,m_cat("Copied ",coords));
    }
    if action==46 {
        puppy_sketch_sel_clear();
        puppy_design_clear_selection();
        return puppy_title(project,"Selection cleared");
    }
    if action==47 {
        if puppy_sketch_sel_count()>0 {return puppy_sketch_delete_selected(project);}
        if vmenu_ent {
            let ids=j_array();j_add(ids,0,j_text(vmenu_ent));
            return puppy_sketch_delete_apply(project,j_string(puppy_draft_sketch(project),"id"),ids);
        }
        return 1;
    }
    if action==50 && puppy_vmenu_profile>0 {
        puppy_profile_index=puppy_vmenu_profile;puppy_profile_selected=1;
        return puppy_extrusion_begin(project,0);
    }
    if action==51 && puppy_vmenu_profile>0 {
        puppy_profile_index=puppy_vmenu_profile;puppy_profile_selected=1;
        return puppy_title(project,m_cat("Profile ",m_int(puppy_profile_index)));
    }
    if action==52 {
        puppy_curves_page=0;puppy_anchor=0;puppy_tool=-10;
        return puppy_title(project,puppy_draft_hint());
    }
    if action==53 {
        if !puppy_fit_sketch(project,0) {return puppy_title(project,cg_error);}
        return puppy_title(project,"Sketch fitted");
    }
    if action==54 && puppy_vmenu_profile>0 {
        let sk_id=j_string(puppy_draft_sketch(project),"id");
        let model=puppy_sketch_model(project,sk_id);
        if model {
            let nodes=pc_nodes(cad_project_part(model));
            let prof_ids=puppy_profile_entity_ids(nodes,pc_find(nodes,sk_id),puppy_vmenu_profile);
            let del_ids=prof_ids;
            if puppy_sketch_sel_count()>1 {
                let row=pc_first(prof_ids);let matched=0;
                while row && !matched {if puppy_sketch_sel_has(j_value(row)) {matched=1;}row=load64(row+24);}
                if matched {del_ids=j_parse(puppy_sketch_sel_ids+24);}
            }
            return puppy_sketch_delete_apply(project,sk_id,del_ids);
        }
        return 1;
    }
    if action==70 {return puppy_sketch_delete_selected(project);}
    if action==71 {
        puppy_sketch_sel_clear();puppy_profile_selected=0;puppy_profile_hover=0;
        puppy_design_clear_selection();
        return puppy_title(project,"Selection cleared");
    }
    if (action==60 || action==61 || action==62) && !cad_project_is_studio(project) && puppy_pick_id {
        let item=cad_project_item(project);
        let inst=0;
        if item && m_eq(j_string(item,"type"),"assembly") {
            inst=pc_find(j_get(j_get(item,"data"),"instances"),puppy_pick_id+24);
        }
        if !inst {return 1;}
        if action==60 {return puppy_replace_begin(project,inst);}
        if action==61 {
            let enabled=!puppy_instance_collision_enabled(inst);
            let updated=puppy_set_instance_collision(project,item,inst,enabled);
            if !updated {return 1;}
            puppy_push(updated);puppy_tree_dirty=1;puppy_toolbar_dirty=1;
            let status="Collision disabled for ";if enabled {status="Collision enabled for ";}
            let name=j_string(inst,"name");if !m_len(name) {name=j_string(inst,"id");}
            return puppy_title(updated,m_cat(status,name));
        }
        if action==62 {
            let row=puppy_vmenu_find_instance_row(project,j_string(inst,"id"),1);
            if row {return puppy_rename_item_begin(project,row);}
        }
    }
    return 1;
}
fn puppy_vmenu_event(event) {
    if puppy_tmenu_event(event) {return 1;}
    let kind=gui_event_kind(event);let key=gui_event_code(event);
    if !puppy_vmenu_open {
        if kind==GUI_KEY_DOWN && !puppy_search_active && !puppy_button
            && (key==101 || key==118 || (key==67 && (gui_event_modifiers(event)&3))) {
            let window=load64(puppy_device);
            let mx=gui_width(window)/2;let my=gui_height(window)/2;
            if puppy_draft {
                if puppy_sketch_sel_count()>0 {return puppy_vmenu_open_at(7,mx,my);}
                if puppy_profile_selected && puppy_profile_index>0 {
                    puppy_vmenu_profile=puppy_profile_index;
                    return puppy_vmenu_open_at(5,mx,my);
                }
                if puppy_sketch_sel_vertex {return puppy_vmenu_open_at(4,mx,my);}
            }
            if !puppy_sketch && !puppy_empty {
                if puppy_selected_vertex {return puppy_vmenu_open_at(1,mx,my);}
                let project=puppy_project_ro();
                if !cad_project_is_studio(project) {
                    if puppy_face_tube_count {return puppy_vmenu_open_at(2,mx,my);}
                    if puppy_face_fill_count {return puppy_vmenu_open_at(3,mx,my);}
                    if puppy_pick_id && m_eq(j_string(cad_project_item(project),"type"),"assembly") {
                        return puppy_vmenu_open_at(6,mx,my);
                    }
                }
            }
        }
        return 0;
    }
    let project=puppy_project_ro();
    let rows=puppy_vmenu_entries(project);let count=cg_count(rows);
    if !count {puppy_vmenu_close();return 0;}
    let window=load64(puppy_device);let mw=puppy_limit(PUPPY_VMENU_WIDTH,1,gui_width(window)-8);
    let mh=count*PUPPY_VMENU_ROW+2;
    if kind==GUI_MOUSE_MOVE || kind==GUI_MOUSE_DOWN {
        let dx=gui_event_x(event)-puppy_vmenu_x;let dy=gui_event_y(event)-puppy_vmenu_y-1;
        let inside=dx>=0 && dx<mw && dy>=0 && dy<count*PUPPY_VMENU_ROW;
        if kind==GUI_MOUSE_MOVE {
            if inside {puppy_vmenu_choice=dy/PUPPY_VMENU_ROW;}
            return 1;
        }
        if inside && gui_event_button(event)==1 {return puppy_vmenu_activate(dy/PUPPY_VMENU_ROW);}
        puppy_vmenu_close();
        return 0;
    }
    if kind==GUI_KEY_DOWN {
        if key==40 || key==88 || key==44 {return puppy_vmenu_activate(puppy_vmenu_choice);}
        if key==GUI_KEY_UP_ARROW || key==GUI_KEY_DOWN_ARROW {
            let step=1;if key==GUI_KEY_UP_ARROW {step=count-1;}
            puppy_vmenu_choice=(puppy_vmenu_choice+step)%count;
            return puppy_title(project,load64(cg_at(rows,puppy_vmenu_choice)));
        }
        if key==74 {puppy_vmenu_choice=0;return 1;}
        if key==77 {puppy_vmenu_choice=count-1;return 1;}
        if key==GUI_KEY_ESCAPE || key==43 {
            puppy_vmenu_close();
            return puppy_title(project,"Menu dismissed");
        }
        return 1;
    }
    if kind==GUI_WHEEL || kind==GUI_RESIZE || (kind==GUI_FOCUS && !gui_event_code(event)) {
        puppy_vmenu_close();return 1;
    }
    return 0;
}
fn puppy_vmenu_draw(pw,ph) {
    if !puppy_vmenu_open {
        let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
        if puppy_tmenu_group && puppy_tmenu_draw(pw,ph) {return 1;}
        if puppy_design_drag_active && puppy_design_drag_part_name && !puppy_reader_report {
            let part=puppy_design_drag_part_name+24;
            let text=m_cat("Drag ",m_cat(part," to a folder"));
            if puppy_design_drag_kind==1 {text=m_cat("Drag ",m_cat(part," to an assembly or folder"));}
            if puppy_design_drag_kind==4 {text=m_cat("Drag ",m_cat(part," to an assembly"));}
            let br=92;let bg=124;let bb=128;let fr=24;let fg=34;let fb=37;
            if puppy_design_drag_target_kind && puppy_design_drag_target_name {
                let prefix="+ Insert ";
                if puppy_design_drag_target_kind>=3 {prefix="Move ";}
                text=m_cat(prefix,m_cat(part,m_cat(" › ",puppy_design_drag_target_name+24)));
                if puppy_design_drag_target_kind==2 && puppy_collision_hit {
                    text=m_cat(text," (Contact)");
                    br=255;bg=178;bb=56;fr=54;fg=42;fb=26;
                }else {
                    br=143;bg=217;bb=184;fr=28;fg=54;fb=53;
                }
            }
            let tw=puppy_limit(puppy_toolbar_text_width(text)+22,96,w-16);
            let th=26;
            let tx=puppy_limit(puppy_pointer_x+14,8,w-tw-8);
            let ty=puppy_limit(puppy_pointer_y+14,78,h-th-8);
            let rgb=m_take(tw*th*4);
            puppy_ui_rect(rgb,tw,th,0,0,tw,th,br,bg,bb);
            puppy_ui_rect(rgb,tw,th,1,1,tw-2,th-2,fr,fg,fb);
            puppy_ui_text(rgb,tw,th,11,18,text,tw-8);
            if !puppy_vmenu_tex {
                puppy_vmenu_tex=render_rgba_texture(puppy_device);
                if !puppy_vmenu_tex {return 0;}
            }
            puppy_ui_upload(puppy_vmenu_tex,rgb,tw,th);
            let x0=tx*pw/w;let x1=(tx+tw)*pw/w;let y0=ph-(ty+th)*ph/h;let y1=ph-ty*ph/h;
            return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_vmenu_tex,x0,y0,x1-x0,y1-y0);
        }
        if puppy_draft_notice && !puppy_reader_report {
            let left=12;if puppy_design_open && puppy_design_available() {left=puppy_design_width()+12;}
            let max_w=w-left-12;if max_w<120 {return 1;}
            let text=puppy_draft_notice+24;
            let nw=puppy_limit(puppy_toolbar_text_width(text)+28,160,max_w);
            let nh=28;let nx=left+(max_w-nw)/2;let ny=86;
            let rgb=m_take(nw*nh*4);
            puppy_ui_rect(rgb,nw,nh,0,0,nw,nh,255,166,0);
            puppy_ui_rect(rgb,nw,nh,1,1,nw-2,nh-2,54,42,26);
            puppy_ui_text(rgb,nw,nh,14,19,text,nw-12);
            if !puppy_vmenu_tex {
                puppy_vmenu_tex=render_rgba_texture(puppy_device);
                if !puppy_vmenu_tex {return 0;}
            }
            puppy_ui_upload(puppy_vmenu_tex,rgb,nw,nh);
            let x0=nx*pw/w;let x1=(nx+nw)*pw/w;let y0=ph-(ny+nh)*ph/h;let y1=ph-ny*ph/h;
            return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_vmenu_tex,x0,y0,x1-x0,y1-y0);
        }
        if !puppy_toolbar_hover_id || !puppy_toolbar_hover_text || puppy_reader_report {return 1;}
        let text=puppy_toolbar_hover_text+24;let cx=puppy_toolbar_hover_cx;
        let tw=puppy_limit(puppy_toolbar_text_width(text)+20,64,w-16);
        let th=26;let tx=puppy_limit(cx-tw/2,8,w-tw-8);
        let ty=74;if puppy_toolbar_hover_id>=100 {ty=38;}
        let rgb=m_take(tw*th*4);
        puppy_ui_rect(rgb,tw,th,0,0,tw,th,92,134,140);
        puppy_ui_rect(rgb,tw,th,1,1,tw-2,th-2,24,34,37);
        puppy_ui_text(rgb,tw,th,10,18,text,tw-8);
        if !puppy_vmenu_tex {
            puppy_vmenu_tex=render_rgba_texture(puppy_device);
            if !puppy_vmenu_tex {return 0;}
        }
        puppy_ui_upload(puppy_vmenu_tex,rgb,tw,th);
        let x0=tx*pw/w;let x1=(tx+tw)*pw/w;let y0=ph-(ty+th)*ph/h;let y1=ph-ty*ph/h;
        return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_vmenu_tex,x0,y0,x1-x0,y1-y0);
    }
    let project=puppy_project_ro();
    let rows=puppy_vmenu_entries(project);let count=cg_count(rows);
    if !count {puppy_vmenu_close();return 1;}
    let window=load64(puppy_device);let w=gui_width(window);let h=gui_height(window);
    let mw=puppy_limit(PUPPY_VMENU_WIDTH,1,w-8);
    let mh=count*PUPPY_VMENU_ROW+2;
    let rgb=m_take(mw*mh*4);
    puppy_ui_rect(rgb,mw,mh,0,0,mw,mh,89,111,109);
    let i=0;while i<count {
        let top=1+i*PUPPY_VMENU_ROW;let label=load64(cg_at(rows,i));
        if i==puppy_vmenu_choice {
            puppy_ui_rect(rgb,mw,mh,1,top,mw-2,PUPPY_VMENU_ROW,53,76,72);
            puppy_ui_rect(rgb,mw,mh,1,top+2,3,PUPPY_VMENU_ROW-4,143,217,184);
        }else {
            puppy_ui_rect(rgb,mw,mh,1,top,mw-2,PUPPY_VMENU_ROW,30,43,47);
        }
        puppy_ui_rect(rgb,mw,mh,1,top+PUPPY_VMENU_ROW-1,mw-2,1,44,62,65);
        puppy_ui_text(rgb,mw,mh,12,top+18,label,mw-8);
        i=i+1;
    }
    if !puppy_vmenu_tex {
        puppy_vmenu_tex=render_rgba_texture(puppy_device);
        if !puppy_vmenu_tex {return 0;}
    }
    puppy_ui_upload(puppy_vmenu_tex,rgb,mw,mh);
    let x0=puppy_vmenu_x*pw/w;let x1=(puppy_vmenu_x+mw)*pw/w;
    let y0=ph-(puppy_vmenu_y+mh)*ph/h;let y1=ph-puppy_vmenu_y*ph/h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_vmenu_tex,x0,y0,x1-x0,y1-y0);
}
