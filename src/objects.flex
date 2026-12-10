import "design-tree.flex";
// The panel indexes evaluated occurrences by their full ID. Identically named
// copies can be selected independently without modifying the document.
global puppy_catalog=0;
global puppy_placement_open=0;
global puppy_placement_slot=-1;
global puppy_tree_open=0;
global puppy_tree_texture=0;
global puppy_tree_dirty=1;
global puppy_tree_width=0;
global puppy_tree_height=0;
global puppy_tree_scroll=0;
global puppy_tree_folded=0;
global puppy_folded_paths=0;
global puppy_search=0;
global puppy_search_active=0;
global puppy_search_cursor=0;
global puppy_search_anchor=0;
global puppy_search_scroll=0;
global puppy_definition=0;
global puppy_copy_index=0;
global puppy_copy_focus=0;
global puppy_definition_click_time=0;
global puppy_pointer_x=0;
global puppy_pointer_y=0;
global puppy_design_custom_width=0;
global puppy_objects_custom_width=0;
global puppy_panel_resize_mode=0;
global puppy_panel_resize_hover=0;
global puppy_panel_resize_start_x=0;
global puppy_panel_resize_start_w=0;
global puppy_panel_resize_prev_custom=0;
global puppy_panel_resize_moved=0;
global puppy_panel_resize_click_time=0;
global puppy_panel_resize_click_kind=0;
global puppy_panel_cursor=0;
global PUPPY_PANEL_RESIZE_HIT=4;

fn puppy_objects_button(x) {
    let left=12;if puppy_isolated {left=108;}
    let project=puppy_project_ro();
    let bw=76;
    if !puppy_draft && !cad_project_is_studio(project) && cad_project_part(project)
        && !puppy_workspace_toolbar_compact(project,gui_width(load64(puppy_device))) {bw=34;}
    return x>=left && x<left+bw;
}
fn puppy_search_focus(active) {
    if active!=puppy_search_active {
        puppy_search_active=active;gui_text_focus(load64(puppy_device),active);puppy_tree_dirty=1;
        if active {
            let n=m_len(puppy_query());
            puppy_search_cursor=n;puppy_search_anchor=0;puppy_search_scroll=0;puppy_caret_reset();
        }
    }
    return 1;
}
fn puppy_objects_toggle() {
    puppy_panel_resize_clear();
    puppy_ehist_open=0;
    puppy_design_focus=0;puppy_search_focus(0);puppy_query_set("");puppy_tree_open=!puppy_tree_open;
    if !puppy_tree_open {puppy_search_focus(0);}
    puppy_tree_dirty=1;return 1;
}
fn puppy_panel_max_width(win_w) {
    let max_w=win_w*2/3;
    if win_w-180<max_w {max_w=win_w-180;}
    return puppy_limit(max_w,130,win_w);
}
fn puppy_panel_clamp_width(kind,target) {
    let win_w=gui_width(load64(puppy_device));
    let max_w=puppy_panel_max_width(win_w);
    let min_w=150;if kind==2 {min_w=180;}else if kind==3 {min_w=240;}
    if max_w<min_w {min_w=max_w;}
    return puppy_limit(target,min_w,max_w);
}
fn puppy_objects_width() {
    if puppy_objects_custom_width {return puppy_panel_clamp_width(2,puppy_objects_custom_width);}
    let w=gui_width(load64(puppy_device));return puppy_limit(w*2/3,1,288);
}
fn puppy_panel_cursor_set(kind) {
    if kind!=puppy_panel_cursor {
        puppy_panel_cursor=kind;
        if puppy_device && load64(puppy_device) {gui_cursor(load64(puppy_device),kind);}
    }
    return 1;
}
fn puppy_panel_resize_kind() {
    if puppy_reader_report || puppy_step_input || puppy_extrusion_view_active || puppy_extrusion_open || puppy_revolve_open || puppy_shell_open {return 0;}
    if puppy_ehist_open {return 3;}
    if puppy_design_available() {
        if puppy_design_open {return 1;}
        return 0;
    }
    if puppy_history_rows || (puppy_tree_open && !puppy_sketch && !puppy_empty && puppy_catalog) {return 2;}
    return 0;
}
fn puppy_panel_resize_width(kind) {
    if kind==1 {return puppy_design_width();}
    if kind==2 {return puppy_objects_width();}
    if kind==3 {return puppy_ehist_width();}
    return 0;
}
fn puppy_panel_resize_can_hover() {
    if !puppy_panel_resize_kind() {return 0;}
    if puppy_design_menu_count || puppy_tmenu_group || puppy_vmenu_open || puppy_menu_rows || puppy_mate_type_open || puppy_views_open
        || puppy_number_text || puppy_button || puppy_design_drag_armed || puppy_design_drag_active || puppy_draft_panning
        || puppy_draft_orbit_down || puppy_anchor || puppy_join_drag || puppy_line_drag || puppy_pattern_drag || puppy_planes_drag_active {
        return 0;
    }
    return 1;
}
fn puppy_panel_resize_hit(x,y) {
    let kind=puppy_panel_resize_kind();
    if !kind || y<76 {return 0;}
    if puppy_props_panel_contains(x,y) || puppy_mate_panel_contains(x,y) {return 0;}
    let pw=puppy_panel_resize_width(kind);
    if x>=pw-PUPPY_PANEL_RESIZE_HIT && x<pw+PUPPY_PANEL_RESIZE_HIT {return kind;}
    return 0;
}
fn puppy_panel_resize_clear() {
    let changed=puppy_panel_resize_mode || puppy_panel_resize_hover;
    if puppy_panel_resize_mode && puppy_device && load64(puppy_device) {
        gui_pointer_capture(load64(puppy_device),0);
    }
    puppy_panel_resize_mode=0;puppy_panel_resize_hover=0;puppy_panel_resize_moved=0;
    puppy_panel_cursor_set(GUI_CURSOR_DEFAULT);
    if changed {puppy_tree_dirty=1;}
    return changed;
}
fn puppy_panel_resize_sync_hover(x,y) {
    if puppy_panel_resize_mode {
        puppy_panel_cursor_set(GUI_CURSOR_SIZE_HORIZONTAL);
        return 0;
    }
    let want=puppy_panel_resize_can_hover() && puppy_panel_resize_hit(x,y)!=0;
    let cur_c=GUI_CURSOR_DEFAULT;if want {cur_c=GUI_CURSOR_SIZE_HORIZONTAL;}
    puppy_panel_cursor_set(cur_c);
    if want!=puppy_panel_resize_hover {
        puppy_panel_resize_hover=want;puppy_tree_dirty=1;return 1;
    }
    return 0;
}
fn puppy_panel_draw_border(rgb,w,h) {
    if puppy_panel_resize_mode {
        puppy_ui_rect(rgb,w,h,w-3,0,3,h,143,217,184);
    }else if puppy_panel_resize_hover {
        puppy_ui_rect(rgb,w,h,w-2,0,2,h,114,174,158);
    }else {
        puppy_ui_rect(rgb,w,h,w-1,0,1,h,74,96,95);
    }
    return 1;
}
fn puppy_panel_resize_apply(kind,x) {
    let clamped=puppy_panel_clamp_width(kind,puppy_panel_resize_start_w+(x-puppy_panel_resize_start_x));
    if kind==1 {
        if puppy_design_custom_width!=clamped {puppy_design_custom_width=clamped;puppy_tree_dirty=1;}
    }else if kind==2 {
        if puppy_objects_custom_width!=clamped {puppy_objects_custom_width=clamped;puppy_tree_dirty=1;}
    }else if kind==3 {
        if puppy_ehist_custom_width!=clamped {puppy_ehist_custom_width=clamped;puppy_tree_dirty=1;}
    }
    return 1;
}
fn puppy_panel_resize_event(event) {
    let kind=gui_event_kind(event);
    let x=puppy_pointer_x;let y=puppy_pointer_y;
    if kind==GUI_MOUSE_MOVE || kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_UP {
        x=gui_event_x(event);y=gui_event_y(event);
    }
    if puppy_panel_resize_mode {
        if kind==GUI_MOUSE_MOVE {
            if !puppy_panel_resize_moved && cg_abs(x-puppy_panel_resize_start_x)>=2 {
                puppy_panel_resize_moved=1;
            }
            puppy_panel_resize_apply(puppy_panel_resize_mode,x);
            return 1;
        }
        if kind==GUI_MOUSE_UP && gui_event_button(event)==1 {
            let mode=puppy_panel_resize_mode;
            let moved=puppy_panel_resize_moved;
            if moved {
                puppy_panel_resize_apply(mode,x);
                puppy_panel_resize_click_time=0;puppy_panel_resize_click_kind=0;
            }else {
                let now=gui_ticks();
                if puppy_panel_resize_click_time && puppy_panel_resize_click_kind==mode && now-puppy_panel_resize_click_time<=420 {
                    if mode==1 {puppy_design_custom_width=0;}
                    else if mode==2 {puppy_objects_custom_width=0;}
                    else if mode==3 {puppy_ehist_custom_width=0;}
                    puppy_panel_resize_click_time=0;puppy_panel_resize_click_kind=0;
                }else {
                    puppy_panel_resize_click_time=now;puppy_panel_resize_click_kind=mode;
                }
            }
            puppy_panel_resize_mode=0;puppy_panel_resize_moved=0;
            if puppy_device && load64(puppy_device) {gui_pointer_capture(load64(puppy_device),0);}
            puppy_panel_resize_sync_hover(x,y);
            puppy_tree_dirty=1;
            return 1;
        }
        if kind==GUI_KEY_DOWN && gui_event_code(event)==GUI_KEY_ESCAPE {
            if puppy_panel_resize_mode==1 {puppy_design_custom_width=puppy_panel_resize_prev_custom;}
            else if puppy_panel_resize_mode==2 {puppy_objects_custom_width=puppy_panel_resize_prev_custom;}
            puppy_panel_resize_mode=0;puppy_panel_resize_moved=0;
            puppy_panel_resize_click_time=0;puppy_panel_resize_click_kind=0;
            if puppy_device && load64(puppy_device) {gui_pointer_capture(load64(puppy_device),0);}
            puppy_panel_resize_sync_hover(puppy_pointer_x,puppy_pointer_y);
            puppy_tree_dirty=1;
            return 1;
        }
        if kind==GUI_FOCUS && !gui_event_code(event) {
            puppy_panel_resize_clear();
            return 1;
        }
        if kind==GUI_CLOSE || kind==GUI_QUIT {
            puppy_panel_resize_clear();
            return 0;
        }
        return kind==GUI_MOUSE_DOWN || kind==GUI_MOUSE_UP || kind==GUI_WHEEL;
    }
    if !puppy_panel_resize_can_hover() {return 0;}
    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
        let hit=puppy_panel_resize_hit(x,y);
        if !hit {return 0;}
        puppy_design_menu_close();puppy_design_eye_clear();puppy_search_focus(0);
        puppy_hover_clear();puppy_sketch_hover_clear();
        puppy_panel_resize_mode=hit;puppy_panel_resize_hover=1;
        puppy_panel_resize_start_x=x;puppy_panel_resize_start_w=puppy_panel_resize_width(hit);
        if hit==1 {puppy_panel_resize_prev_custom=puppy_design_custom_width;}
        else {puppy_panel_resize_prev_custom=puppy_objects_custom_width;}
        puppy_panel_resize_moved=0;
        if puppy_device && load64(puppy_device) {gui_pointer_capture(load64(puppy_device),1);}
        puppy_panel_cursor_set(GUI_CURSOR_SIZE_HORIZONTAL);
        puppy_tree_dirty=1;
        return 1;
    }
    if kind==GUI_MOUSE_MOVE && puppy_panel_resize_hover {
        puppy_design_eye_clear();puppy_hover_clear();puppy_sketch_hover_clear();
        return 1;
    }
    return 0;
}
fn puppy_select_entry(entry) {
    puppy_clear_pick();puppy_pick_id=puppy_snapshot(j_string(entry,"id"));
    puppy_first=j_integer(entry,"first");puppy_last=puppy_first+j_integer(entry,"count");
    return 1;
}
fn puppy_fold_ascii(c) {if c>=65 && c<=90 {return c+32;}return c;}
fn puppy_matches(text,query) {
    if !query || !load8(query) {return 1;}
    let i=0;while load8(text+i) {
        let j=0;while load8(query+j) && puppy_fold_ascii(load8(text+i+j))==puppy_fold_ascii(load8(query+j)) {j=j+1;}
        if !load8(query+j) {return 1;}i=i+1;
    }
    return 0;
}
fn puppy_query() {if puppy_search {return puppy_search+24;}return "";}
fn puppy_query_set(text) {
    let next=0;if m_len(text) {next=puppy_snapshot(text);}
    if puppy_search {puppy_drop(puppy_search);}puppy_search=next;
    let n=m_len(puppy_query());
    puppy_search_cursor=n;puppy_search_anchor=n;puppy_search_scroll=0;
    puppy_assembly_choice_cursor=-1;
    puppy_tree_scroll=0;puppy_design_scroll=0;puppy_tree_dirty=1;return 1;
}
fn puppy_panel_group(rows,children,bit,label) {
    if !cg_count(children) {return 0;}
    cg_push(rows,cg_v(0,label,bit));
    if !(puppy_tree_folded&bit) || load8(puppy_query()) {
        let i=0;while i<cg_count(children) {cg_push(rows,cg_at(children,i));i=i+1;}
    }
    return 1;
}
fn puppy_panel_field(fields,index,property,label,id,query) {
    if puppy_matches(label,query) || puppy_matches(id,query) {cg_push(fields,cg_v(2,label,cg_v(index,property,0)));}
    return 1;
}
fn puppy_branch_states() {
    if puppy_folded_paths {return j_parse(puppy_folded_paths+24);}return j_object();
}
fn puppy_branch_depth(id) {
    let i=0;let depth=0;while load8(id+i) {if load8(id+i)==47 {depth=depth+1;}i=i+1;}return depth;
}
fn puppy_add_parents(rows,seen,folded,id,query) {
    let i=0;let start=0;
    while load8(id+i) {
        if load8(id+i)==47 {
            let path=m_slice(id,i);let closed=j_get(folded,path) && !load8(query);
            if !j_get(seen,path) {
                let sign="− ";if closed {sign="+ ";}
                cg_push(rows,cg_v(3,m_cat(sign,m_slice(id+start,i-start)),path));j_add(seen,path,j_number(1));
            }
            if closed {return 0;}start=i+1;
        }
        i=i+1;
    }
    return 1;
}
fn puppy_toggle_branch(path) {
    let folded=puppy_branch_states();
    if !pcs_remove(folded,path) {j_add(folded,path,j_number(1));}
    if puppy_folded_paths {puppy_drop(puppy_folded_paths);}
    puppy_folded_paths=puppy_snapshot(j_encode(folded));return 1;
}
fn puppy_panel_rows(project,parts) {
    cg_begin();let rows=cg_array();let query=puppy_query();let bodies=cg_array();let part=pc_first(parts);
    let nested=cad_project_is_studio(project) && j_get(project,"assembly_definitions");
    let seen=j_object();let closed=puppy_branch_states();
    while part {
        let name=j_string(part,"name");let id=j_string(part,"id");
        if (puppy_matches(name,query) || puppy_matches(id,query)) && (!nested || puppy_add_parents(bodies,seen,closed,id,query)) {
            if !m_len(name) {name=id;}cg_push(bodies,cg_v(1,name,part));
        }
        part=load64(part+24);
    }
    let group="Bodies";let item=cad_project_item(project);
    if j_get(project,"assembly") || m_eq(j_string(item,"type"),"assembly") {group="Occurrences";}
    puppy_panel_group(rows,bodies,1,group);
    if puppy_pick_id && m_eq(j_string(item,"type"),"assembly") {
        let data=j_get(item,"data");let mates=cg_array();let mate=pc_first(j_get(data,"mates"));
        while mate {
            if pm_touches(mate,puppy_pick_id+24) {
                let other=puppy_other_instance(data,mate,puppy_pick_id+24);
                let label=m_cat(puppy_mate_name(mate),m_cat(" · ",other));
                if puppy_matches(label,query) || puppy_matches(j_string(mate,"id"),query) || puppy_matches(j_string(mate,"type"),query) {
                    cg_push(mates,cg_v(5,label,mate));
                }
            }mate=load64(mate+24);
        }
        puppy_panel_group(rows,mates,8,"Mates");
    }
    let designs=cg_array();
    if j_get(project,"assembly") {
        let definition=pc_first(j_get(project,"parts"));
        while definition {
            let id=j_string(definition,"id");let name=j_string(definition,"name");if !m_len(name) {name=id;}
            if puppy_matches(name,query) || puppy_matches(id,query) {cg_push(designs,cg_v(4,name,definition));}
            definition=load64(definition+24);
        }
    }else if m_eq(j_string(item,"type"),"assembly") {
        let list=puppy_collect_items(j_get(project,"items"),cg_array());let di=0;
        while di<cg_count(list) {
            let definition=cg_at(list,di);
            let id=j_string(definition,"id");let name=j_string(definition,"name");if !m_len(name) {name=id;}
            if m_eq(j_string(definition,"type"),"part") && (puppy_matches(name,query) || puppy_matches(id,query)) {
                cg_push(designs,cg_v(4,name,definition));
            }
            di=di+1;
        }
    }
    puppy_panel_group(rows,designs,4,"Part definitions");
    let fields=cg_array();let index=0;
    if cad_project_is_studio(project) {
        let editable=cad_studio_properties(project);
        while index<cg_count(editable) {
            let f=cg_at(editable,index);let value=0;
            if load64(f+16) {value=cg_number(load64(f+16));}
            let label=m_cat(load64(f+24),m_cat("   ",m_cat(puppy_display_number(value),m_cat(" ",load64(f+32)))));
            puppy_panel_field(fields,index,0,label,j_string(load64(f),"id"),query);index=index+1;
        }
    }else if m_eq(j_string(item,"type"),"assembly") {
        let data=j_get(item,"data");let servo=pc_first(j_get(data,"actuators"));
        while servo {
            if m_eq(j_string(servo,"type"),"servo") && j_get(servo,"homeDeg") {
                puppy_panel_field(fields,index,0,puppy_servo_label(data,servo),j_string(servo,"id"),query);index=index+1;
            }
            servo=load64(servo+24);
        }
    }else {
        let bar=j_get(j_get(j_get(item,"data"),"tree"),"rollbackIndex");let position=0;
        let feature=pc_first(pc_nodes(item));while feature && (!bar || position<j_value(bar)) {
            if pc_model_feature(feature) {position=position+1;}
            if puppy_driving_feature(feature) {
                let rectangle=puppy_rectangle(project,feature);
                let count=puppy_property_count(feature,rectangle);let property=0;
                while property<count {
                    let name=puppy_property_name(feature,property);
                    let value=puppy_feature_measure(feature,property,rectangle);
                    let label=m_cat(j_string(feature,"name"),m_cat(" / ",m_cat(name,m_cat("   ",m_cat(puppy_display_number(value),puppy_property_unit(feature,property))))));
                    puppy_panel_field(fields,index,property,label,j_string(feature,"id"),query);
                    property=property+1;
                }
                index=index+1;
            }
            feature=load64(feature+24);
        }
    }
    puppy_panel_group(rows,fields,2,"Driving fields");return rows;
}
// The same row height and limits drive the drawing, scrolling and hit targets.
fn puppy_panel_capacity(h) {
    if (puppy_definition || puppy_pick_id) && h>=175 {return puppy_limit((h-48-118)/28,0,200);}
    return puppy_limit((h-48-4)/28,0,200);
}
fn puppy_panel_offset(rows,h) {
    let last=cg_count(rows)-puppy_panel_capacity(h);if last<0 {last=0;}
    puppy_tree_scroll=puppy_limit(puppy_tree_scroll,0,last);return puppy_tree_scroll;
}
fn puppy_part_copies(parts) {
    let copies=cg_array();let entry=pc_first(parts);
    while entry {
        if m_eq(j_string(entry,"part"),puppy_definition+24) {cg_push(copies,entry);}
        entry=load64(entry+24);
    }
    return copies;
}
fn puppy_copy_choose(project,copies,index) {
    let count=cg_count(copies);puppy_copy_focus=1;puppy_tree_dirty=1;
    if !count {return puppy_title(project,"No placed occurrences");}
    puppy_copy_index=(index+count)%count;
    return puppy_title(project,m_cat("Occurrence ",j_string(cg_at(copies,puppy_copy_index),"id")));
}
fn puppy_copy_isolate(project,copies) {
    let entry=cg_at(copies,puppy_copy_index);if !entry || puppy_body_count<2 {return 1;}
    puppy_select_entry(entry);return puppy_isolate(project,j_string(entry,"id"));
}
fn puppy_definition_inspector(rgb,w,h,parts) {
    let copies=puppy_part_copies(parts);let count=cg_count(copies);let y=h-115;
    puppy_ui_rect(rgb,w,h,0,y,w,1,72,91,92);
    puppy_ui_text(rgb,w,h,12,y+23,m_cat("Part  ",puppy_definition+24),w-6);
    if !count {puppy_ui_text(rgb,w,h,12,y+51,"No placed occurrences",w-6);return 1;}
    let entry=cg_at(copies,puppy_copy_index);
    puppy_ui_text(rgb,w,h,12,y+45,j_string(entry,"name"),w-6);
    puppy_ui_text(rgb,w,h,12,y+66,j_string(entry,"id"),w-6);
    if puppy_body_count>1 {
        puppy_ui_rect(rgb,w,h,10,h-37,84,28,50,73,75);puppy_ui_text(rgb,w,h,19,h-18,"Isolate",92);
    }
    if count>1 {
        puppy_ui_rect(rgb,w,h,102,h-37,32,28,50,73,75);puppy_ui_text(rgb,w,h,113,h-18,"‹",134);
        puppy_ui_rect(rgb,w,h,144,h-37,32,28,50,73,75);puppy_ui_text(rgb,w,h,154,h-18,"›",176);
        puppy_ui_text(rgb,w,h,184,h-18,m_cat(m_int(puppy_copy_index+1),m_cat(" / ",m_int(count))),w-6);
    }
    return 1;
}
fn puppy_mate_inspector(rgb,w,h,data,mate) {
    let y=h-115;puppy_ui_rect(rgb,w,h,0,y,w,1,72,91,92);
    puppy_ui_text(rgb,w,h,12,y+21,m_cat(puppy_mate_name(mate),m_cat(" · ",j_string(mate,"type"))),w-8);
    let a=j_string(j_get(mate,"a"),"connectorId");let b=j_string(j_get(mate,"b"),"connectorId");
    puppy_ui_text(rgb,w,h,12,y+44,m_cat(a,m_cat(" → ",b)),w-8);
    puppy_ui_text(rgb,w,h,12,y+66,j_string(mate,"id"),w-8);
    puppy_ui_rect(rgb,w,h,10,h-37,100,28,50,73,75);puppy_ui_text(rgb,w,h,18,h-18,"Remove mate",110);
    if m_eq(j_string(mate,"type"),"revolute") {
        let servo=pc_mate_servo(data,j_string(mate,"id"));let label="Set angle";
        if servo {label=m_cat(puppy_display_number(pc_pose_number(j_get(servo,"homeDeg")))," deg");}
        puppy_ui_rect(rgb,w,h,118,h-37,puppy_limit(w-128,0,128),28,50,73,75);puppy_ui_text(rgb,w,h,126,h-18,label,w-10);
    }return 1;
}
// The placement grid uses the same coordinates for painting and hit testing.
fn puppy_placement_group(slot) {
    if slot<3 {return "translation";}if slot<6 {return "rotation";}return "scale";
}
fn puppy_placement_axis(slot) {
    if slot%3==0 {return "x";}if slot%3==1 {return "y";}return "z";
}
fn puppy_placement_label(slot) {
    if slot<3 {return "Move (mm)";}if slot<6 {return "Rotate (°)";}return "Scale";
}
fn puppy_placement_cell(transform,slot) {
    return pc_pose_number(j_get(j_get(transform,puppy_placement_group(slot)),puppy_placement_axis(slot)));
}
fn puppy_placement_column(w) {return (w-94)/3;}
fn puppy_placement_grid(rgb,w,h,project) {
    let transform=cad_project_instance_transform(project,puppy_pick_id+24);let top=h-115;
    puppy_ui_rect(rgb,w,h,0,top,w,1,72,91,92);
    puppy_ui_text(rgb,w,h,10,top+20,m_cat("Placement · ",puppy_pick_id+24),w-58);
    puppy_ui_text(rgb,w,h,w-52,top+20,"Back",w-6);
    if !transform {puppy_ui_text(rgb,w,h,10,top+50,cg_error,w-6);return 1;}
    let width=puppy_placement_column(w);let slot=0;
    while slot<9 {
        let left=88+slot%3*width;let y=top+26+slot/3*29;
        if slot%3==0 {puppy_ui_text(rgb,w,h,8,y+17,puppy_placement_label(slot),86);}
        puppy_ui_rect(rgb,w,h,left,y,width-3,24,50,73,75);
        let label=m_cat(puppy_placement_axis(slot),m_cat(" ",puppy_display_number(puppy_placement_cell(transform,slot))));
        puppy_ui_text(rgb,w,h,left+4,y+17,label,left+width-4);slot=slot+1;
    }return 1;
}
fn puppy_placement_click(project,x,y,w) {
    if y<26 {
        if x>=w-58 {puppy_placement_open=0;puppy_tree_dirty=1;}return 1;
    }
    let width=puppy_placement_column(w);if width<4 || x<88 || x>=88+3*width || (x-88)%width>=width-3 {return 1;}
    let row=(y-26)/29;if row>=3 || (y-26)%29>=24 {return 1;}
    puppy_placement_slot=row*3+(x-88)/width;let field=puppy_active_field(project);
    if !field {puppy_placement_slot=-1;return puppy_title(project,cg_error);}return puppy_number_open(project,field);
}
fn puppy_panel_inspector(rgb,w,h,part,project) {
    let item=cad_project_item(project);
    if !part {return 1;}
    if puppy_selected_mate {
        let data=j_get(item,"data");let mate=pc_find(j_get(data,"mates"),puppy_selected_mate+24);
        if mate {return puppy_mate_inspector(rgb,w,h,data,mate);}
    }
    if puppy_placement_open {return puppy_placement_grid(rgb,w,h,project);}
    let y=h-115;puppy_ui_rect(rgb,w,h,0,y,w,1,72,91,92);let end=w-8;
    if m_eq(j_string(item,"type"),"assembly") {
        end=w-100;puppy_ui_rect(rgb,w,h,end,y+4,90,26,50,73,75);puppy_ui_text(rgb,w,h,end+8,y+22,"Placement",w-10);
    }
    puppy_ui_text(rgb,w,h,12,y+22,j_string(part,"name"),end);
    puppy_ui_text(rgb,w,h,12,y+42,j_string(part,"id"),w-8);
    let bounds=pc_first(j_get(part,"bounds"));let size=cg_sub(cg_vector(load64(bounds+24),0),cg_vector(bounds,0));
    let dimensions=m_cat(puppy_display_number(load64(size)),m_cat(" × ",puppy_display_number(load64(size+8))));
    puppy_ui_text(rgb,w,h,12,y+65,m_cat(dimensions,m_cat(" × ",m_cat(puppy_display_number(load64(size+16))," mm"))),w-8);
    if puppy_body_count>1 {
        let label="Isolate";if puppy_isolated {label="Show all";}
        puppy_ui_rect(rgb,w,h,10,h-37,94,28,50,73,75);puppy_ui_text(rgb,w,h,18,h-18,label,104);
    }
    if m_eq(j_string(item,"type"),"assembly") {
        puppy_ui_rect(rgb,w,h,110,h-37,puppy_limit(w-120,0,146),28,50,73,75);puppy_ui_text(rgb,w,h,118,h-18,"Remove instance",w-10);
    }return 1;
}
fn puppy_panel_build(w,h) {
    let project=puppy_project_ro();let parts=j_parse(puppy_catalog+24);
    let rows=puppy_panel_rows(project,parts);let first=puppy_panel_offset(rows,h);let query=puppy_query();
    let rgb=m_take(w*h*4);puppy_ui_rect(rgb,w,h,0,0,w,h,32,45,49);
    puppy_ui_rect(rgb,w,h,10,8,w-20,31,20,30,34);
    if puppy_search_active {puppy_ui_rect(rgb,w,h,10,37,w-20,2,143,217,184);}
    if !load8(query) {
        puppy_ui_tinted_text(rgb,w,h,18,29,"Search names or IDs",w-42,puppy_toolbar_font,142);
        if puppy_search_active && puppy_caret_visible() {puppy_ui_rect(rgb,w,h,18,14,1,19,230,248,240);}
    }else {
        puppy_search_scroll=puppy_text_scroll_update(query,puppy_search_cursor,w-58,puppy_search_scroll);
        puppy_ui_text_field(rgb,w,h,18,w-38,29,14,19,query,puppy_search_cursor,puppy_search_anchor,puppy_search_scroll,puppy_search_active,puppy_caret_visible());
        puppy_ui_text(rgb,w,h,w-34,29,"×",w-12);
    }
    let j=0;while j<puppy_panel_capacity(h) && first+j<cg_count(rows) {
        let row=cg_at(rows,first+j);let kind=load64(row);let y=48+j*28;let label=load64(row+8);
        if !kind {
            let sign="−";if !load8(query) && (puppy_tree_folded&load64(row+16)) {sign="+";}
            puppy_ui_text(rgb,w,h,12,y+19,m_cat(sign,m_cat("  ",label)),w-8);
        }else {
            let selected=kind==2 && !puppy_definition && !puppy_pick_id && puppy_selected==load64(load64(row+16)) && puppy_property==load64(load64(row+16)+8);
            if kind==1 && puppy_pick_id {selected=m_eq(j_string(load64(row+16),"id"),puppy_pick_id+24);}
            if kind==5 && puppy_selected_mate {selected=m_eq(j_string(load64(row+16),"id"),puppy_selected_mate+24);}
            if kind==4 && puppy_definition {selected=m_eq(j_string(load64(row+16),"id"),puppy_definition+24);}
            if selected {puppy_ui_rect(rgb,w,h,8,y,w-16,26,54,77,75);}
            let left=30;
            if kind==1 {left=left+12*puppy_limit(puppy_branch_depth(j_string(load64(row+16),"id")),0,4);}
            if kind==3 {left=left+12*puppy_branch_depth(load64(row+16));}
            puppy_ui_text(rgb,w,h,left,y+18,label,w-10);
        }
        j=j+1;
    }
    if !cg_count(rows) {puppy_ui_text(rgb,w,h,12,68,"No matches",w-8);}
    if puppy_definition && h>=175 {puppy_definition_inspector(rgb,w,h,parts);}
    else if puppy_pick_id && h>=175 {puppy_panel_inspector(rgb,w,h,pc_find(parts,puppy_pick_id+24),project);}
    puppy_panel_draw_border(rgb,w,h);
    puppy_ui_upload(puppy_tree_texture,rgb,w,h);puppy_tree_width=w;puppy_tree_height=h;puppy_tree_dirty=0;return 1;
}
fn puppy_objects_draw(w,h) {
    puppy_panel_resize_sync_hover(puppy_pointer_x,puppy_pointer_y);
    let design=puppy_design_available();
    if !puppy_ehist_open && !design && !puppy_history_rows && (!puppy_tree_open || puppy_sketch || puppy_empty || !puppy_catalog) {return 1;}
    let window=load64(puppy_device);let width=puppy_objects_width();let height=gui_height(window)-76;
    if puppy_ehist_open {width=puppy_ehist_width();}
    else if design {width=puppy_design_width();if !puppy_design_open {width=85;height=28;}}
    if height<=0 || height>16384 {return 1;}
    if !puppy_tree_texture {
        puppy_tree_texture=render_rgba_texture(puppy_device);if !puppy_tree_texture {return 0;}
    }
    if puppy_tree_dirty || puppy_tree_width!=width || puppy_tree_height!=height {
        if puppy_ehist_open {puppy_ehist_panel(width,height);}
        else if design {
            if puppy_design_open {puppy_design_panel(width,height);}else {
                let rgb=m_take(width*height*4);puppy_ui_rect(rgb,width,height,0,0,width,height,42,61,64);
                puppy_ui_text(rgb,width,height,10,19,"Design  ›",width-3);puppy_ui_upload(puppy_tree_texture,rgb,width,height);
            }puppy_tree_width=width;puppy_tree_height=height;puppy_tree_dirty=0;
        }else if puppy_history_rows {puppy_history_panel(width,height);}else {puppy_panel_build(width,height);}}
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_tree_texture,0,h-(76+height)*h/gui_height(window),width*w/gui_width(window),height*h/gui_height(window));
}
fn puppy_panel_click(x,y) {
    puppy_forget_click();let w=puppy_objects_width();let h=gui_height(load64(puppy_device))-76;y=y-76;
    let previous=puppy_definition_click_time;puppy_definition_click_time=0;puppy_copy_focus=0;
    if y>=8 && y<40 {
        if x>=w-40 {puppy_query_set("");}
        else if puppy_search_active {
            let pos=puppy_text_hit_offset(puppy_query(),x-18+puppy_search_scroll);
            puppy_search_cursor=pos;puppy_search_anchor=pos;puppy_caret_reset();puppy_tree_dirty=1;
        }
        return puppy_search_focus(1);
    }
    puppy_search_focus(0);let project=cad_project_open(puppy_history+24);
    let parts=j_parse(puppy_catalog+24);
    if puppy_definition && h>=175 && y>=h-115 {
        let copies=puppy_part_copies(parts);puppy_copy_focus=1;
        if y>=h-37 && y<h-9 {
            if x>=10 && x<94 {return puppy_copy_isolate(project,copies);}
            if cg_count(copies)>1 && x>=102 && x<134 {return puppy_copy_choose(project,copies,puppy_copy_index-1);}
            if cg_count(copies)>1 && x>=144 && x<176 {return puppy_copy_choose(project,copies,puppy_copy_index+1);}
        }
        return 1;
    }
    if puppy_pick_id && !puppy_selected_mate && h>=175 && y>=h-115 && m_eq(j_string(cad_project_item(project),"type"),"assembly") {
        if puppy_placement_open {return puppy_placement_click(project,x,y-(h-115),w);}
        if y>=h-111 && y<h-85 && x>=w-100 && x<w-10 {puppy_placement_open=1;puppy_tree_dirty=1;return 1;}
    }
    if puppy_pick_id && y>=h-37 && y<h-9 && h>=175 && m_eq(j_string(cad_project_item(project),"type"),"assembly") {
        if puppy_selected_mate {
            if x>=10 && x<110 {return puppy_delete_selection(project);}
            if x>=118 && x<w-10 && x<246 {
                let field=puppy_active_field(project);if field {return puppy_number_open(project,field);}
            }return 1;
        }
        if x>=110 && x<w-10 && x<256 {return puppy_delete_selection(project);}
    }
    if y>=h-37 && y<h-9 && x>=10 && x<104 && puppy_pick_id && puppy_body_count>1 && h>=175 {
        if puppy_isolated {return puppy_isolate(project,0);}return puppy_isolate(project,puppy_pick_id+24);
    }
    if y<48 || (y-48)/28>=puppy_panel_capacity(h) {return 1;}
    let rows=puppy_panel_rows(project,parts);
    let row=cg_at(rows,puppy_panel_offset(rows,h)+(y-48)/28);if !row {return 1;}
    let kind=load64(row);let value=load64(row+16);puppy_tree_dirty=1;
    if !kind {puppy_tree_folded=puppy_tree_folded^value;return 1;}
    if kind==3 {return puppy_toggle_branch(value);}
    if kind==5 {
        puppy_mate_selection(j_string(value,"id"));return puppy_title(project,m_cat("Selected mate   ",puppy_mate_name(value)));
    }
    if kind==4 {
        let id=j_string(value,"id");let now=gui_ticks();
        let same=puppy_definition && m_eq(puppy_definition+24,id);
        if !same {puppy_clear_pick();puppy_definition=puppy_snapshot(id);puppy_copy_index=0;}
        let copies=puppy_part_copies(parts);
        if !same && puppy_isolated {
            let i=0;while i<cg_count(copies) {
                if m_eq(j_string(cg_at(copies,i),"id"),puppy_isolated+24) {puppy_copy_index=i;}i=i+1;
            }
        }
        puppy_definition_click_time=now;
        if previous && same && now-previous<=420 && cg_count(copies)==1 {return puppy_copy_isolate(project,copies);}
        return puppy_copy_choose(project,copies,puppy_copy_index);
    }
    if kind==2 {
        puppy_clear_pick();puppy_property=load64(value+8);puppy_selected=load64(value);
        return puppy_title(project,load64(row+8));
    }
    if puppy_isolated && !m_eq(puppy_isolated+24,j_string(value,"id")) {puppy_isolate(project,0);}
    puppy_select_entry(value);return puppy_title(project,m_cat("Selected ",load64(row+8)));
}
fn puppy_objects_event(event) {
    if puppy_design_available() {
        let kind=gui_event_kind(event);let x=puppy_pointer_x;let y=puppy_pointer_y-76;
        if puppy_design_drag_event(event) {return 1;}
        if puppy_design_menu_event(event,x,y) {return 1;}
        let inside=x>=0 && x<puppy_design_width() && y>=0;
        if !puppy_design_open {inside=x>=0 && x<85 && y>=0 && y<28;}
        if kind==GUI_MOUSE_DOWN && !puppy_button {
            if inside {
                if gui_event_button(event)==1 {
                    if puppy_design_open {
                        if !puppy_design_drag_try_arm(x,y) {puppy_design_click(x,y);}
                    }else {puppy_design_toggle();}
                }
                if gui_event_button(event)==3 && puppy_design_open {puppy_design_click_time=0;return puppy_design_context(x,y);}
                return 1;
            }puppy_design_focus=0;puppy_design_click_time=0;puppy_search_focus(0);
        }
        if inside && kind==GUI_WHEEL && puppy_design_open {
            if !puppy_design_last_count {
                let project=puppy_project_ro();
                let rows=puppy_design_rows(project);
                puppy_design_last_count=cg_count(rows);
                puppy_design_last_has_footer=puppy_design_has_footer(rows)!=0;
            }
            let cap=puppy_design_capacity_for(gui_height(load64(puppy_device))-76,puppy_design_last_has_footer);
            let max=puppy_design_last_count-cap;if max<0 {max=0;}
            let next_sc=puppy_limit(puppy_design_scroll-gui_event_dy(event)*3,0,max);
            if next_sc!=puppy_design_scroll {puppy_design_scroll=next_sc;puppy_tree_dirty=1;}
            return 1;
        }
        if kind==GUI_KEY_DOWN && puppy_design_focus && puppy_sheet_setting<0 && !puppy_search_active && !(gui_event_modifiers(event)&0x3c3) {
            let key=gui_event_code(event);
            if key==76 && puppy_design_open && !puppy_assembly_choice_kind {
                let project=puppy_project_ro();
                let row=puppy_design_selected(puppy_design_rows(project));
                if row && m_eq(load64(row+16),"geometry") && puppy_design_owner(row)==cad_project_part(project) {
                    return puppy_design_delete_geometry(project,row);
                }
            }
            if key==59 && puppy_design_open && !puppy_assembly_choice_kind {
                let project=puppy_project_ro();
                if !puppy_active_field(project) {
                    let row=puppy_design_selected(puppy_design_rows(project));
                    if puppy_design_renameable(row) {return puppy_rename_item_begin(project,row);}
                }
            }
            if key==40 || (key>=79 && key<=82) {return puppy_design_navigation(key);}
        }
        return puppy_search_event(event);
    }
    if !puppy_tree_open || puppy_sketch || puppy_empty || !puppy_catalog {puppy_search_focus(0);return 0;}
    let kind=gui_event_kind(event);
    let inside=puppy_pointer_x>=0 && puppy_pointer_x<puppy_objects_width() && puppy_pointer_y>=76;
    if kind==GUI_MOUSE_DOWN {
        if !inside {puppy_copy_focus=0;puppy_definition_click_time=0;puppy_search_focus(0);return 0;}
        if gui_event_button(event)==1 {puppy_panel_click(puppy_pointer_x,puppy_pointer_y);}return 1;
    }
    if kind==GUI_WHEEL && inside && !puppy_button {
        puppy_tree_scroll=puppy_tree_scroll-gui_event_dy(event)*3;puppy_tree_dirty=1;return 1;
    }
    if kind==GUI_FOCUS && !gui_event_code(event) {puppy_search_focus(0);}
    if puppy_definition && puppy_copy_focus && !puppy_search_active && kind==GUI_KEY_DOWN && !(gui_event_modifiers(event)&0x3c3) {
        let key=gui_event_code(event);
        if key==GUI_KEY_RIGHT || key==GUI_KEY_LEFT || key==40 || key==88 {
            let project=puppy_project_ro();let copies=puppy_part_copies(j_parse(puppy_catalog+24));
            if key==40 || key==88 {return puppy_copy_isolate(project,copies);}
            let step=1;if key==GUI_KEY_LEFT {step=-1;}
            return puppy_copy_choose(project,copies,puppy_copy_index+step);
        }
    }
    return puppy_search_event(event);
}
fn puppy_search_replace(add,remove_left,remove_right) {
    let cur=puppy_query();let n=m_len(cur);
    let at=puppy_limit(puppy_search_cursor,0,n);let end=at;
    if puppy_search_anchor!=at {
        let a=puppy_limit(puppy_search_anchor,0,n);
        if a<at {at=a;}else {end=a;}
    }else {
        end=puppy_limit(at+remove_right,0,n);at=puppy_limit(at-remove_left,0,n);
        while at>0 && (load8(cur+at)&192)==128 {at=at-1;}
        while end<n && (load8(cur+end)&192)==128 {end=end+1;}
    }
    let len=m_len(add);
    if len+n-(end-at)>120 {return 1;}
    let next=m_cat(m_slice(cur,at),m_cat(add,cur+end));
    puppy_query_set(next);
    puppy_search_cursor=at+len;puppy_search_anchor=puppy_search_cursor;
    puppy_caret_reset();
    return 1;
}
fn puppy_search_event(event) {
    if !puppy_search_active {return 0;}let kind=gui_event_kind(event);
    if kind==GUI_FOCUS && !gui_event_code(event) {puppy_search_focus(0);return 0;}
    if kind==GUI_TEXT {return puppy_search_replace(gui_event_text(event),0,0);}
    if kind==GUI_IME {
        let data=gui_ime_data(gui_event_code(event));
        if data && load64(data+64) && !load64(data+80) {puppy_search_replace(load64(data+96),0,0);}
        return 1;
    }
    if kind==GUI_KEY_DOWN {
        let key=gui_event_code(event);
        if key>=224 && key<=231 {return 1;}
        if key==60 && puppy_design_available() {return puppy_design_toggle();}
        if key==GUI_KEY_ESCAPE || key==40 {return puppy_search_focus(0);}
        let mods=gui_event_modifiers(event);let ctrl=(mods&192)!=0;let shift=(mods&3)!=0;
        let cur=puppy_query();let n=m_len(cur);
        if ctrl {
            if key==4 {puppy_search_anchor=0;puppy_search_cursor=n;puppy_caret_reset();puppy_tree_dirty=1;return 1;}
            if key==6 || key==27 {
                if puppy_search_anchor!=puppy_search_cursor {
                    let low=puppy_limit(puppy_search_anchor,0,n);let high=puppy_limit(puppy_search_cursor,0,n);
                    if high<low {let t=low;low=high;high=t;}
                    gui_clipboard_copy(m_slice(cur+low,high-low));
                    if key==27 {return puppy_search_replace("",0,0);}
                }
                return 1;
            }
            if key==42 {
                if puppy_search_anchor!=puppy_search_cursor {return puppy_search_replace("",0,0);}
                puppy_search_anchor=puppy_text_word_prev(cur,puppy_search_cursor);
                return puppy_search_replace("",0,0);
            }
            if key==76 {
                if puppy_search_anchor!=puppy_search_cursor {return puppy_search_replace("",0,0);}
                puppy_search_anchor=puppy_text_word_next(cur,puppy_search_cursor,n);
                return puppy_search_replace("",0,0);
            }
            if key!=74 && key!=77 && key!=GUI_KEY_LEFT && key!=GUI_KEY_RIGHT {puppy_search_focus(0);return 0;}
        }
        if key==42 || key==76 {return puppy_search_replace("",key==42,key==76);}
        if key==74 || key==77 || key==GUI_KEY_LEFT || key==GUI_KEY_RIGHT {
            let pos=puppy_limit(puppy_search_cursor,0,n);
            let has_sel=puppy_search_anchor!=pos;
            if key==74 {pos=0;}
            else if key==77 {pos=n;}
            else if key==GUI_KEY_LEFT {
                if !shift && has_sel && !ctrl {
                    let a=puppy_limit(puppy_search_anchor,0,n);
                    if a<pos {pos=a;}
                }else if ctrl {pos=puppy_text_word_prev(cur,pos);}
                else {pos=puppy_utf8_prev(cur,pos);}
            }else {
                if !shift && has_sel && !ctrl {
                    let a=puppy_limit(puppy_search_anchor,0,n);
                    if a>pos {pos=a;}
                }else if ctrl {pos=puppy_text_word_next(cur,pos,n);}
                else {pos=puppy_utf8_next(cur,pos,n);}
            }
            puppy_search_cursor=pos;
            if !shift {puppy_search_anchor=pos;}
            puppy_caret_reset();puppy_tree_dirty=1;
            return 1;
        }
        return 1;
    }
    return 0;
}
