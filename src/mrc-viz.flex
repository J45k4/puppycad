// Interactive MRC Split-Pane Visualizer: Joint Stack-Up Diagrams, Machine Netlist Graph, & Live Rules.

global puppy_mrc_draw_gmode=-1;
global puppy_mrc_draw_gpan_x=0;
global puppy_mrc_draw_gpan_y=0;
global puppy_mrc_draw_gsk=-1;
global puppy_mrc_draw_gsi=-1;

fn puppy_mrc_conn_row_obj(c) {
    let o=j_object();
    cg_j_text(o,"kind","conn");
    cg_j_text(o,"badge",j_string(c,"status"));
    let kd=j_string(c,"kind");
    let piv=j_string(c,"pivot");
    let desc=kd;
    if m_len(piv) {desc=m_cat(kd,m_cat(": ",piv));}
    cg_j_text(o,"title",m_cat(j_string(c,"name"),m_cat(" (",m_cat(desc,")"))));
    cg_j_text(o,"detail",m_cat(j_string(c,"a"),m_cat(" <-> ",j_string(c,"b"))));
    return o;
}

fn puppy_mrc_jtype_row_obj(jt) {
    let o=j_object();
    cg_j_text(o,"kind","jtype");
    let bi=j_value(j_get(jt,"builtin"))!=0;
    let bd="custom";if bi {bd="preset";}
    cg_j_text(o,"badge",bd);
    cg_j_text(o,"title",j_string(jt,"name"));
    let rad=j_string(jt,"radial");
    let ret=j_string(jt,"retention");
    let det=rad;
    if m_len(ret) {det=m_cat(det,m_cat(" | ret: ",ret));}
    cg_j_text(o,"detail",det);
    return o;
}

fn puppy_mrc_issue_in_filter(issue,flt) {
    let code=j_string(issue,"code");
    if flt==1 {return m_eq(j_string(issue,"severity"),"error");}
    if flt==3 {return m_eq(code,"mesh_collision");}
    if flt==7 {return m_eq(code,"insufficient_clearance") || m_eq(code,"tolerance_clearance");}
    return 1;
}

fn puppy_mrc_rows_for_filter(rep,flt) {
    let out=cg_array();
    if flt==2 {
        let c=pc_first(j_get(rep,"connections"));
        while c {
            cg_push(out,puppy_mrc_conn_row_obj(c));
            c=load64(c+24);
        }
        return out;
    }
    if flt==4 {
        let jt=pc_first(j_get(rep,"jointTypes"));
        while jt {
            cg_push(out,puppy_mrc_jtype_row_obj(jt));
            jt=load64(jt+24);
        }
        return out;
    }
    let iss=pc_first(j_get(rep,"issues"));
    while iss {
        let code=j_string(iss,"code");
        let sev=j_string(iss,"severity");
        if puppy_mrc_issue_in_filter(iss,flt) {
            let o=j_object();
            cg_j_text(o,"kind","issue");
            cg_j_text(o,"badge",sev);
            cg_j_text(o,"title",code);
            if flt==7 {
                let pair=m_cat(j_string(iss,"instanceA"),m_cat(" / ",j_string(iss,"instanceB")));
                cg_j_text(o,"detail",m_cat(pair,m_cat("   ",j_string(iss,"pose"))));
                cg_j_text(o,"checkId",j_string(iss,"checkId"));
                cg_j_text(o,"measure",puppy_geo_gap_text(cg_number_bounded(j_get(iss,"gapMm"),1000000)));
            }else {cg_j_text(o,"detail",j_string(iss,"message"));}
            cg_push(out,o);
        }
        iss=load64(iss+24);
    }
    if flt==0 && cg_count(out)==0 {
        let c=pc_first(j_get(rep,"connections"));
        while c {
            cg_push(out,puppy_mrc_conn_row_obj(c));
            c=load64(c+24);
        }
    }
    return out;
}

fn puppy_mrc_nth(arr,idx) {
    if !arr || idx<0 {return 0;}
    let p=pc_first(arr);let i=0;
    while p {
        if i==idx {return p;}
        i=i+1;p=load64(p+24);
    }
    return 0;
}

fn puppy_mrc_fix_hint(code) {
    if m_eq(code,"pivot_pinch_risk") {return "Add 0.2-0.4 mm axial clearance between moving hub and base, or use a flanged bearing/washer.";}
    if m_eq(code,"unbridged_pivot_gap") {return "Reduce axial gap below maxGapMm, or add a spacer/clevis shoulder to bridge the span.";}
    if m_eq(code,"missing_axial_retention") {return "Specify axial retention (nyloc_nut, heat_set_insert, e_clip, captive_print, or washer_screw).";}
    if m_eq(code,"bore_undersized") {return "Enlarge the bore hole cut and mount interface holeDiameterMm to match boreDiaMm.";}
    if m_eq(code,"cantilever_pivot_wobble") {return "Use 2 spaced bearings (bearingCount: 2), thicken the hub, or switch to a double-shear clevis_pin.";}
    if m_eq(code,"missing_torque_coupling") {return "Add a physical horn_drive connection or set drive to spline / d_shaft / keyed_hub.";}
    if m_eq(code,"undriven_revolute") {return "Attach an actuator, add a coupling, or mark drive: \"passive\" if free-spinning.";}
    if m_eq(code,"unspecified_revolute_joint") {return "Add a revolute_joint connection referencing this revolute mate with a pivot preset or custom jointType.";}
    if m_eq(code,"unknown_joint_type") {return "Register this custom joint type with add_joint_type or pick a built-in pivot preset.";}
    if m_eq(code,"missing_pivot_strategy") {return "Set 'pivot' on the revolute_joint connection (e.g. bearing_pivot, clevis_pin, print_in_place, custom).";}
    if m_eq(code,"unsupported_part") {return "Connect this part to a grounded component via mechanical.connections (or disable requirePhysicalConnections).";}
    if m_eq(code,"bom_joint_hardware_shortage") || m_eq(code,"bom_fastener_shortage") {return "Add the missing bearings, nuts, or fasteners via add_hardware or add_bom_item.";}
    if m_eq(code,"insufficient_wall") {return "Move the hole inward or widen the part flange so solid radial wall >= minWallMm.";}
    if m_eq(code,"missing_bore") || m_eq(code,"missing_clearance_hole") {return "Cut the missing through-hole or bearing pocket in the part geometry.";}
    if m_eq(code,"target_missing_material") {return "Ensure solid material exists at 1.5-2.5 mm depth behind the threaded/insert interface.";}
    if m_eq(code,"plug_approach_blocked") {return "Clear obstructing parts from the connector plug approach prism.";}
    if m_eq(code,"unconnected_cable_port") {return "Add a mechanical connection (kind: \"cable\") to every required cable_port.";}
    if m_eq(code,"cable_overstretched") {return "Increase maxLengthMm, add slack, or re-route the cable ports closer together.";}
    if m_eq(code,"cable_insufficient_slack") {return "Increase maxLengthMm or reduce minSlackMm so the harness has enough service loop.";}
    if m_eq(code,"cable_connector_mismatch") {return "Match connectorType on both cable_port interfaces.";}
    if m_eq(code,"missing_cable_body") {return "Point cableInstanceId to a valid wire/cable part instance in the assembly.";}
    if m_eq(code,"cable_endpoint_detached") {return "Route the physical cable body so its ends reach both connected cable_port origins.";}
    if m_eq(code,"cable_collision") {return "Add link-attached guide waypoints ('guides') or run auto_route_cables so the flex cable clears all parts.";}
    if m_eq(code,"cable_bend_radius") {return "Increase bendMm or add guide waypoints so the cable avoids sharp hairpin bends.";}
    if m_eq(code,"cable_port_buried") {return "Move the cable_port origin to the outer surface and point axis outward (or run auto_route_cables with fixBadPorts/snapPorts).";}
    if m_eq(code,"cable_port_detached") {return "Seat the cable_port origin within cablePortSeatToleranceMm of its owner part surface (or run auto_route_cables with snapPorts).";}
    if m_eq(code,"cable_guide_buried") {return "Move the guide waypoint outside solid geometry (or re-run auto_route_cables).";}
    if m_eq(code,"cable_guide_detached") {return "Move the guide waypoint closer to its anchor instance or increase maxOffsetMm / maxCableGuideOffsetMm.";}
    if m_eq(code,"cable_guide_missing_instance") {return "Set guide instanceId to a valid occurrence in this assembly.";}
    if m_eq(code,"cable_forced_wrap") {return "Re-route the nominal cable path around obstacles (run auto_route_cables) so it does not rely on PBD push-out wrapping.";}
    if m_eq(code,"insufficient_clearance") || m_eq(code,"tolerance_clearance") {
        return "Increase the separation at the reported pose. Allow for both parts' tolerances. Declare intentional seating on the connection.";
    }
    if m_eq(code,"guide_misaligned") || m_eq(code,"missing_prismatic_mate") {return "Match the slider to the guide occurrences. Align the two interface axes and check the transverse offset.";}
    if m_eq(code,"unspecified_prismatic_joint") {return "Declare a prismatic_joint connection for the slider and its guide, using the same two occurrences and mate ID.";}
    if m_eq(code,"missing_cable_connections") {return "Connect the cable ports in this assembly and check the product's required cable count.";}
    if m_eq(code,"ground_clearance") {return "Check the ground plane and travel limits. Raise the low point or change its path.";}
    if m_eq(code,"pinch_risk") {return "Review the closing gap throughout motion. Change the path, add a guard or keep the gap open.";}
    if m_eq(code,"pinch_unverified") {return "Run Sweep Joints or define a motion that changes the gap between the two parts.";}
    if m_eq(code,"tool_access_blocked") {return "Check tool diameter, reach and approach direction at the reported hole. Move the obstruction or change the mount.";}
    if m_eq(code,"insertion_blocked") || m_eq(code,"removal_blocked") {return "Try a different approach, split the assembly or change the order of operations.";}
    if m_eq(code,"assembly_blocked") || m_eq(code,"assembly_unverified") {return "Check the reported approach sides, seated parts and installation order.";}
    if m_eq(code,"bearing_land") || m_eq(code,"bearing_fit") {return "Check the bearing axis, seat diameters and worst-case clearance limits.";}
    if m_eq(code,"bearing_stop") {return "Check the axial location and radius of the retaining shoulder.";}
    if m_eq(code,"sweep_unverified") || m_eq(code,"sweep_failed") {return "Review joint limits and constraints, and split complex motion into shorter keyframed segments.";}
    if m_eq(code,"invalid_geometry_rule") {return "Verify the named check, referenced parts, joint limits and dimensions.";}
    if m_eq(code,"mesh_collision") {return "Separate intersecting parts or adjust joint limits / animation keyframes.";}
    if m_eq(code,"floating_part") {return "Move or extend this part so it physically contacts a grounded component within maxContactGapMm.";}
    return "Inspect the referenced mount interfaces and assembly geometry in 3D.";
}

fn puppy_mrc_wrapped_text(rgb,pw,ph,x,y,max_x,line_h,text,font,tone,max_lines) {
    if !text || !m_len(text) {return y;}
    let width=max_x-x-2;if width<1 {return y;}
    let n=m_len(text);
    let pos=0;let lines=0;let cy=y;
    while pos<n && lines<max_lines {
        // The text hit test returns the closest UTF-8 caret. Back up if
        // that caret is past the edge so a dimension never loses digits.
        let end=pos+puppy_text_hit_offset(text+pos,width);
        if end>pos && puppy_toolbar_text_width(m_slice(text+pos,end-pos))>width {
            end=puppy_utf8_prev(text,end);
        }
        if end<=pos {end=puppy_utf8_next(text,pos,n);}
        if end<n {
            let sp=end;
            while sp>pos && load8(text+sp)!=32 {sp=sp-1;}
            if sp>pos {end=sp;}
        }
        let line=m_slice(text+pos,end-pos);
        puppy_ui_clipped_text(rgb,pw,ph,x,cy,line,x,max_x,font,tone);
        cy=cy+line_h;lines=lines+1;
        pos=end;
        while pos<n && load8(text+pos)==32 {pos=pos+1;}
    }
    return cy;
}

fn puppy_mrc_kv_row(rgb,pw,ph,x,y,right_x,label,val,val_tone) {
    puppy_ui_clipped_text(rgb,pw,ph,x,y,label,x,x+94,puppy_toolbar_font,155);
    if puppy_toolbar_text_width(val)>right_x-x-96 {
        return puppy_mrc_wrapped_text(rgb,pw,ph,x,y+18,right_x,18,val,puppy_toolbar_font,val_tone,2);
    }
    puppy_ui_clipped_text(rgb,pw,ph,x+96,y,val,x+96,right_x,puppy_toolbar_font,val_tone);
    return y+18;
}

// --- Live 2D Cross-Section Joint Stack-Up Blueprint ---
fn puppy_mrc_draw_joint_diagram(rgb,pw,ph,dx,dy,dw,dh,spec,is_preset) {
    let x0=dx;let y0=dy;let x1=dx+dw;let y1=dy+dh;
    puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,x0,y0,dw,dh,14,22,27);
    let gx=x0+20;
    while gx<x1 {
        puppy_sch_line(rgb,pw,ph,x0,y0,x1,y1,gx,y0,gx,y1,1,21,32,40);
        gx=gx+20;
    }
    let gy=y0+20;
    while gy<y1 {
        puppy_sch_line(rgb,pw,ph,x0,y0,x1,y1,x0,gy,x1,gy,1,21,32,40);
        gy=gy+20;
    }
    // Blueprint border
    puppy_sch_line(rgb,pw,ph,x0,y0,x1,y1,x0,y0,x1-1,y0,1,48,70,78);
    puppy_sch_line(rgb,pw,ph,x0,y0,x1,y1,x0,y1-1,x1-1,y1-1,1,48,70,78);
    puppy_sch_line(rgb,pw,ph,x0,y0,x1,y1,x0,y0,x0,y1-1,1,48,70,78);
    puppy_sch_line(rgb,pw,ph,x0,y0,x1,y1,x1-1,y0,x1-1,y1-1,1,48,70,78);

    let cy=y0+dh/2;
    let cx=x0+dw/2;
    // Dashed centerline
    let sx=x0+10;
    while sx<x1-12 {
        puppy_sch_line(rgb,pw,ph,x0,y0,x1,y1,sx,cy,sx+6,cy,1,68,94,106);
        sx=sx+12;
    }

    let kd=j_string(spec,"kind");
    let piv=j_string(spec,"pivot");
    if !m_len(piv) {piv=j_string(spec,"pivotName");}
    if !m_len(piv) {piv=j_string(spec,"name");}
    let rad=j_string(spec,"radial");
    let ret=j_string(spec,"retention");
    let shear=j_string(spec,"shear");
    let bcnt=j_integer(spec,"bearingCount");if bcnt<=0 {bcnt=1;}
    let is_failed=m_eq(j_string(spec,"status"),"failed");

    let gap_r=68;let gap_g=186;let gap_b=118;
    if is_failed {gap_r=218;gap_g=68;gap_b=68;}

    if m_len(kd) && !m_eq(kd,"revolute_joint") {
        // Rigid bolted / clamped stack-up
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-58,cy-36,56,72,118,134,148);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+2,cy-36,56,72,174,122,68);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-2,cy-36,4,72,gap_r,gap_g,gap_b);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-72,cy-12,14,24,78,88,98);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-58,cy-6,122,12,92,102,112);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+58,cy-11,12,22,108,120,132);
    }else if m_eq(piv,"living_hinge") || m_eq(rad,"flexure") {
        // Continuous flexure bridge
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-80,cy-34,58,68,118,134,148);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+22,cy-34,58,68,204,110,48);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-22,cy-5,44,10,82,190,168);
    }else if m_eq(piv,"print_in_place") || m_eq(rad,"integrated_boss") {
        // Printed boss + captive lip + clearance channel
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-72,cy-36,44,72,118,134,148);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-28,cy-14,56,28,134,150,164);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+28,cy-20,10,40,134,150,164);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-18,cy-38,44,20,204,110,48);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-18,cy+18,44,20,204,110,48);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-26,cy-36,6,72,gap_r,gap_g,gap_b);
    }else if m_eq(piv,"clevis_pin") || m_eq(shear,"double") {
        // Double-shear U-clevis fork wrapping both sides of the moving hub
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-68,cy-42,26,84,118,134,148);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-42,cy-42,102,14,118,134,148);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-42,cy+28,102,14,118,134,148);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+38,cy-42,22,84,118,134,148);
        // Moving hub centered inside fork
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-34,cy-22,64,44,204,110,48);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-40,cy-22,4,44,gap_r,gap_g,gap_b);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+32,cy-22,4,44,gap_r,gap_g,gap_b);
        // Clevis pin + nut
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-80,cy-11,12,22,78,88,98);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-68,cy-6,134,12,92,102,112);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+60,cy-10,12,20,108,120,132);
    }else if m_eq(piv,"servo_direct") {
        // Servo body + spline + horn pocket in hub
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-84,cy-30,52,60,48,58,68);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-32,cy-10,20,20,214,178,74);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-12,cy-36,56,72,204,110,48);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-12,cy-16,18,32,188,200,210);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-17,cy-34,4,68,gap_r,gap_g,gap_b);
    }else {
        // bearing_pivot / bushing_pivot / shoulder_bolt / custom bore_and_shaft
        // Left stationary base
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-70,cy-36,44,72,118,134,148);
        // Axial running gap band
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-25,cy-36,5,72,gap_r,gap_g,gap_b);
        // Moving hub outer walls (top & bottom around bore)
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-18,cy-38,68,18,204,110,48);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-18,cy+20,68,18,204,110,48);
        if m_eq(rad,"bearing_pocket") || m_eq(piv,"bearing_pivot") {
            let n_brg=1;if bcnt>=2 {n_brg=2;}
            let bw=52;if n_brg==2 {bw=26;}
            let bi=0;
            while bi<n_brg {
                let bx=cx-14+bi*30;
                // Bearing outer + inner race
                puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,bx,cy-20,bw,40,168,180,192);
                puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,bx+2,cy-14,bw-4,28,32,42,48);
                // Flange lip
                if bi==0 {
                    puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,bx-3,cy-24,3,48,196,208,218);
                }
                // Steel balls top & bottom
                let ball_x=bx+bw/2;
                puppy_pcb_fill_circle(rgb,pw,ph,x0,y0,x1,y1,ball_x,cy-11,4,225,232,240);
                puppy_pcb_fill_circle(rgb,pw,ph,x0,y0,x1,y1,ball_x,cy+11,4,225,232,240);
                bi=bi+1;
            }
        }else {
            // Brass bushing / shoulder sleeve
            puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-20,cy-16,70,32,214,178,74);
        }
        // Bolt head + shaft
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-84,cy-12,14,24,78,88,98);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx-70,cy-6,136,12,92,102,112);
        // Axial retention nut/clip on right
        if m_len(ret) && !m_eq(ret,"none") {
            puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+52,cy-11,13,22,108,120,132);
            if m_eq(ret,"nyloc_nut") {
                puppy_pcb_fill_rect_clipped(rgb,pw,ph,x0,y0,x1,y1,cx+62,cy-9,3,18,68,136,214);
            }
        }
    }

    // Callout header & footer inside blueprint
    let top_b=m_buffer();
    if is_preset {
        m_text(top_b,"Clearance: ");
        m_text(top_b,puppy_mrc_fmt_mm(cg_number(j_get(spec,"minClearanceMm"))));
        m_text(top_b," .. ");
        m_text(top_b,puppy_mrc_fmt_mm(cg_number(j_get(spec,"maxGapMm"))));
    }else if j_get(spec,"gapMm") {
        m_text(top_b,"Gap: ");
        m_text(top_b,puppy_mrc_fmt_mm(cg_number(j_get(spec,"gapMm"))));
        if j_get(spec,"maxGapMm") {
            m_text(top_b," (max ");
            m_text(top_b,puppy_mrc_fmt_mm(cg_number(j_get(spec,"maxGapMm"))));
            m_text(top_b,")");
        }
    }else {
        m_text(top_b,"Cross-Section Stack-Up");
    }
    cg_error=0;
    let top_tone=185;if is_failed {top_tone=235;}
    puppy_ui_clipped_text(rgb,pw,ph,x0+8,y0+15,m_data(top_b),x0+8,x1-8,puppy_toolbar_font,top_tone);

    let bot_b=m_buffer();
    let bd=cg_number(j_get(spec,"boreDiaMm"));
    if !cg_error && bd>0 {m_text(bot_b,"Bore ");m_text(bot_b,puppy_mrc_fmt_mm(bd));m_text(bot_b," | ");}
    cg_error=0;
    if m_len(ret) {m_text(bot_b,"Ret: ");m_text(bot_b,ret);}
    else {m_text(bot_b,"Base <-> Moving Hub");}
    puppy_ui_clipped_text(rgb,pw,ph,x0+8,y1-8,m_data(bot_b),x0+8,x1-8,puppy_toolbar_font,180);
    return 1;
}

fn puppy_mrc_draw_conn_inspector(rgb,pw,ph,rep,c,ix0,iw) {
    let rx=ix0+iw-10;
    let x=ix0+12;
    let y=66;
    let st=j_string(c,"status");
    let br=42;let bg=112;let bb=76;
    if m_eq(st,"failed") {br=148;bg=48;bb=48;}
    puppy_ui_rect(rgb,pw,ph,x,48,60,18,br,bg,bb);
    puppy_ui_tinted_text(rgb,pw,ph,x+6,61,st,x+58,puppy_toolbar_font,245);
    puppy_ui_clipped_text(rgb,pw,ph,x+68,61,j_string(c,"name"),x+68,rx,puppy_toolbar_font,238);

    let ep=m_cat(j_string(c,"a"),m_cat(" <-> ",j_string(c,"b")));
    puppy_ui_clipped_text(rgb,pw,ph,x,80,ep,x,rx,puppy_toolbar_font,185);

    puppy_mrc_draw_joint_diagram(rgb,pw,ph,x,88,iw-24,154,c,0);

    y=260;
    let kd=j_string(c,"kind");
    y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Kind",kd,225);
    let piv=j_string(c,"pivot");
    if m_len(piv) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Pivot",piv,230);}
    let rad=j_string(c,"radial");
    if m_len(rad) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Radial",rad,210);}
    if j_get(c,"gapMm") {
        let gtxt=puppy_mrc_fmt_mm(cg_number(j_get(c,"gapMm")));cg_error=0;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Axial Gap",gtxt,210);
    }
    let ret=j_string(c,"retention");
    if m_len(ret) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Retention",ret,210);}
    let sh=j_string(c,"shear");
    if m_len(sh) {
        let bc=j_integer(c,"bearingCount");
        if bc>1 {sh=m_cat(sh,m_cat(" (x",m_cat(m_int(bc),")")));}
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Shear",sh,210);
    }
    let drv=j_string(c,"drive");
    if m_len(drv) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Drive",drv,210);}
    let bmpn=j_string(c,"bearingMpn");
    if m_len(bmpn) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Bearing",bmpn,215);}
    let fst=j_string(c,"fastener");
    if m_len(fst) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Fastener",fst,215);}
    let th=j_string(c,"thread");
    if m_len(th) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Thread",th,215);}
    if j_get(c,"distanceMm") {
        let dtxt=puppy_mrc_fmt_mm(cg_number(j_get(c,"distanceMm")));cg_error=0;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Port Dist",dtxt,215);
    }
    if j_get(c,"lengthMm") {
        let ltxt=puppy_mrc_fmt_mm(cg_number(j_get(c,"lengthMm")));cg_error=0;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Cable Len",ltxt,215);
    }
    if j_get(c,"arcLengthMm") {
        let atxt=puppy_mrc_fmt_mm(cg_number(j_get(c,"arcLengthMm")));cg_error=0;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Arc Length",atxt,215);
    }
    if j_get(c,"tautLengthMm") {
        let ttxt=puppy_mrc_fmt_mm(cg_number(j_get(c,"tautLengthMm")));cg_error=0;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Taut Len",ttxt,215);
    }
    if j_get(c,"slackMm") {
        let stxt=puppy_mrc_fmt_mm(cg_number(j_get(c,"slackMm")));cg_error=0;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Slack",stxt,215);
    }
    if j_get(c,"minBendRadiusMm") {
        let btxt=puppy_mrc_fmt_mm(cg_number(j_get(c,"minBendRadiusMm")));cg_error=0;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Min Bend R",btxt,215);
    }
    if j_get(c,"maxLengthMm") {
        let mtxt=puppy_mrc_fmt_mm(cg_number(j_get(c,"maxLengthMm")));cg_error=0;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Max Length",mtxt,215);
    }
    let ctyp=j_string(c,"connectorType");
    if m_len(ctyp) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Connector",ctyp,215);}

    // Show any issues matching this connection
    let cname=j_string(c,"name");
    let iss=pc_first(j_get(rep,"issues"));
    while iss && y<ph-42 {
        if m_eq(j_string(iss,"connection"),cname) {
            y=y+4;
            puppy_ui_clipped_text(rgb,pw,ph,x,y,m_cat("! ",j_string(iss,"code")),x,rx,puppy_toolbar_font,235);
            y=puppy_mrc_wrapped_text(rgb,pw,ph,x,y+15,rx,14,j_string(iss,"message"),puppy_toolbar_font,190,2);
        }
        iss=load64(iss+24);
    }
    return 1;
}

fn puppy_mrc_draw_jtype_inspector(rgb,pw,ph,jt,ix0,iw) {
    let rx=ix0+iw-10;
    let x=ix0+12;
    let bi=j_value(j_get(jt,"builtin"))!=0;
    let bd="custom";if bi {bd="preset";}
    puppy_ui_rect(rgb,pw,ph,x,48,60,18,42,112,76);
    puppy_ui_tinted_text(rgb,pw,ph,x+6,61,bd,x+58,puppy_toolbar_font,245);
    puppy_ui_clipped_text(rgb,pw,ph,x+68,61,j_string(jt,"name"),x+68,rx,puppy_toolbar_font,238);
    puppy_ui_clipped_text(rgb,pw,ph,x,80,"Joint Type Contract",x,rx,puppy_toolbar_font,175);

    puppy_mrc_draw_joint_diagram(rgb,pw,ph,x,88,iw-24,154,jt,1);

    let y=260;
    y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Radial",j_string(jt,"radial"),220);
    let mcl=puppy_mrc_fmt_mm(cg_number(j_get(jt,"minClearanceMm")));cg_error=0;
    y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Min Clear",mcl,210);
    let mg=puppy_mrc_fmt_mm(cg_number(j_get(jt,"maxGapMm")));cg_error=0;
    y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Max Gap",mg,210);
    let ret=j_string(jt,"retention");if !m_len(ret) {ret="(required on conn)";}
    y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Retention",ret,210);
    y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Shear",j_string(jt,"shear"),210);
    let drv=j_string(jt,"drive");if m_len(drv) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Drive",drv,210);}
    if j_value(j_get(jt,"hasBomHardware")) {
        let hwb=m_buffer();
        let hw=pc_first(j_get(jt,"bomHardware"));
        if !hw {m_text(hwb,"None (hardware-free)");}
        while hw {
            if m_len(m_data(hwb)) {m_text(hwb,", ");}
            m_text(hwb,m_int(j_integer(hw,"qty")));m_text(hwb,"x ");m_text(hwb,j_string(hw,"match"));
            hw=load64(hw+24);
        }
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"BOM Hw",m_data(hwb),210);
    }
    return 1;
}

fn puppy_mrc_draw_issue_inspector(rgb,pw,ph,iss,ix0,iw) {
    let rx=ix0+iw-10;
    let x=ix0+12;
    let sev=j_string(iss,"severity");
    let code=j_string(iss,"code");
    let br=148;let bg=48;let bb=48;
    if m_eq(sev,"warning") {br=148;bg=102;bb=38;}
    puppy_ui_rect(rgb,pw,ph,x,48,62,18,br,bg,bb);
    puppy_ui_tinted_text(rgb,pw,ph,x+6,61,sev,x+60,puppy_toolbar_font,245);
    puppy_ui_clipped_text(rgb,pw,ph,x+68,61,code,x+68,rx,puppy_toolbar_font,238);

    let y=86;
    puppy_ui_clipped_text(rgb,pw,ph,x,y,"Diagnostic",x,rx,puppy_toolbar_font,165);
    y=puppy_mrc_wrapped_text(rgb,pw,ph,x,y+18,rx,16,j_string(iss,"message"),puppy_toolbar_font,225,5);

    y=y+6;
    let cn=j_string(iss,"connection");
    if m_len(cn) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Connection",cn,210);}
    let ia=j_string(iss,"instanceA");let ib=j_string(iss,"instanceB");
    if m_len(ia) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Part A",ia,210);}
    if m_len(ib) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Part B",ib,210);}
    let pose=j_string(iss,"pose");let check=j_string(iss,"checkId");
    if m_len(check) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Check",check,210);}
    let motion=j_string(iss,"motionId");
    if m_len(motion) && !m_eq(motion,check) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Motion",motion,210);}
    if m_len(pose) {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Pose",pose,210);}
    if j_get(iss,"holeIndex") {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Hole index",m_int(j_integer(iss,"holeIndex")),210);}
    if j_get(iss,"progress") && !m_len(pose) {
        let pct=cg_number(j_get(iss,"progress"))*100;
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Travel",puppy_mrc_fmt_value(pct,"%"),210);
    }
    if j_get(iss,"gapMm") {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Gap",puppy_geo_gap_text(cg_number_bounded(j_get(iss,"gapMm"),1000000)),210);}
    if j_get(iss,"openGapMm") {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Open gap",puppy_geo_gap_text(cg_number_bounded(j_get(iss,"openGapMm"),1000000)),210);}
    if j_get(iss,"minGapMm") {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Gauge",puppy_geo_gap_text(cg_number(j_get(iss,"minGapMm"))),210);}
    if j_get(iss,"minClearanceMm") {y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Required",puppy_geo_gap_text(cg_number(j_get(iss,"minClearanceMm"))),210);}
    if j_get(iss,"toleranceStackMm") && cg_number_bounded(j_get(iss,"toleranceStackMm"),1000000)>0 {
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Allowance",puppy_geo_gap_text(cg_number_bounded(j_get(iss,"toleranceStackMm"),1000000)),210);
        y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Worst gap",puppy_geo_gap_text(cg_number_bounded(j_get(iss,"worstCaseGapMm"),1000000)),210);
    }
    y=y+12;
    puppy_ui_clipped_text(rgb,pw,ph,x,y,"Recommended fix",x,rx,puppy_toolbar_font,175);
    puppy_mrc_wrapped_text(rgb,pw,ph,x,y+18,rx,16,puppy_mrc_fix_hint(code),puppy_toolbar_font,215,5);
    return 1;
}

fn puppy_mrc_draw_node_inspector(rgb,pw,ph,rep,nd,ix0,iw) {
    let rx=ix0+iw-10;
    let x=ix0+12;
    let gnd=j_value(j_get(nd,"grounded"))!=0;
    let sup=j_value(j_get(nd,"supported"))!=0;
    let st="FLOATING";let br=148;let bg=48;let bb=48;
    if gnd {st="Grounded";br=42;bg=112;bb=76;}
    else if sup {st="Supported";br=46;bg=102;bb=128;}
    puppy_ui_rect(rgb,pw,ph,x,48,74,18,br,bg,bb);
    puppy_ui_tinted_text(rgb,pw,ph,x+6,61,st,x+72,puppy_toolbar_font,245);
    puppy_ui_clipped_text(rgb,pw,ph,x+80,61,j_string(nd,"name"),x+80,rx,puppy_toolbar_font,238);

    let y=88;
    let dep=j_integer(nd,"depth");
    let dtxt="Unreachable";if dep>=0 {dtxt=m_cat("Hop ",m_int(dep));}
    y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Graph Depth",dtxt,215);
    let kin="No";if j_value(j_get(nd,"isKinematic")) {kin="Yes";}
    y=puppy_mrc_kv_row(rgb,pw,ph,x,y,rx,"Kinematic",kin,215);

    y=y+10;
    puppy_ui_clipped_text(rgb,pw,ph,x,y,"Connected Links:",x,rx,puppy_toolbar_font,175);
    y=y+18;
    let nid=j_string(nd,"id");
    let e=pc_first(j_get(j_get(rep,"graph"),"edges"));
    while e && y<ph-36 {
        if m_eq(j_string(e,"aId"),nid) || m_eq(j_string(e,"bId"),nid) {
            let line=m_cat(j_string(e,"name"),m_cat(" (",m_cat(j_string(e,"label"),")")));
            puppy_ui_clipped_text(rgb,pw,ph,x,y,line,x,rx,puppy_toolbar_font,215);
            y=y+17;
        }
        e=load64(e+24);
    }
    return 1;
}

fn puppy_mrc_rule_meta(idx,out_title,out_desc) {
    if idx==0 {store64(out_title,"Check Support");store64(out_desc,"Every collision-enabled part must have a support path back to a grounded instance.");return "checkSupport";}
    if idx==1 {store64(out_title,"Check BOM Hardware");store64(out_desc,"Verify required screws, bearings, bushings, and retention nuts exist in the BOM.");return "checkBom";}
    if idx==2 {store64(out_title,"Check Revolute Joints");store64(out_desc,"Require a matching physical revolute_joint connection for each hinge or rotating shaft.");return "checkRevoluteJoints";}
    if idx==3 {store64(out_title,"Strict Physical Conns");store64(out_desc,"Require mechanical connections for support even when there are CAD fasten mates.");return "requirePhysicalConnections";}
    if idx==4 {store64(out_title,"Check Cables");store64(out_desc,"Require a cable connection for each required cable port.");return "checkCables";}
    if idx==5 {store64(out_title,"Check Prismatic Joints");store64(out_desc,"Require a matching physical prismatic_joint connection for each slider and guide.");return "checkPrismaticJoints";}
    if idx==6 {store64(out_title,"Min Clearance");store64(out_desc,"Minimum mesh separation in static and moving poses, except declared contacts. Zero disables the nominal gap requirement.");return "minClearanceMm";}
    if idx==7 {store64(out_title,"Tolerance Per Part");store64(out_desc,"Worst-case allowance on each part. Required separation equals minimum clearance plus twice this value.");return "toleranceMm";}
    if idx==8 {store64(out_title,"Seating Tolerance");store64(out_desc,"Maximum allowed gap on rigid bolted or clamped seating planes.");return "seatingToleranceMm";}
    if idx==9 {store64(out_title,"Hole Alignment Tol");store64(out_desc,"Maximum radial hole center offset between mated bolt patterns or bores.");return "alignmentToleranceMm";}
    if idx==10 {store64(out_title,"Min Radial Wall");store64(out_desc,"Minimum solid wall thickness around clearance holes and bearing pockets.");return "minWallMm";}
    return 0;
}

fn puppy_mrc_draw_rule_inspector(rgb,pw,ph,rule_idx,ix0,iw) {
    let rx=ix0+iw-10;let x=ix0+12;
    let tp=m_take(8);let dp=m_take(8);
    puppy_mrc_rule_meta(rule_idx,tp,dp);
    puppy_ui_clipped_text(rgb,pw,ph,x,64,load64(tp),x,rx,puppy_toolbar_font,238);
    puppy_mrc_wrapped_text(rgb,pw,ph,x,90,rx,16,load64(dp),puppy_toolbar_font,205,6);
    puppy_ui_clipped_text(rgb,pw,ph,x,186,"Click [ON]/[OFF] or [-]/[+] on the left to edit.",x,rx,puppy_toolbar_font,165);
    return 1;
}

fn puppy_mrc_draw_inspector(rgb,pw,ph,rep,split_x) {
    let ix0=split_x+1;let iw=pw-ix0;
    puppy_ui_rect(rgb,pw,ph,split_x,41,1,ph-67,52,74,78);
    puppy_ui_rect(rgb,pw,ph,ix0,41,iw,ph-67,17,24,28);

    let flt=puppy_mrc_filter;
    if flt==6 {
        let ridx=puppy_mrc_sel_idx;if ridx<0 || ridx>=11 {ridx=0;}
        return puppy_mrc_draw_rule_inspector(rgb,pw,ph,ridx,ix0,iw);
    }
    if flt==5 {
        let g=j_get(rep,"graph");
        if puppy_mrc_graph_sel_kind==2 {
            let e=puppy_mrc_nth(j_get(g,"edges"),puppy_mrc_graph_sel_idx);
            if e {
                let cidx=j_integer(e,"connIndex");
                if cidx>=0 {
                    let conn=puppy_mrc_nth(j_get(rep,"connections"),cidx);
                    if conn {return puppy_mrc_draw_conn_inspector(rgb,pw,ph,rep,conn,ix0,iw);}
                }
                puppy_ui_clipped_text(rgb,pw,ph,ix0+12,62,j_string(e,"name"),ix0+12,pw-10,puppy_toolbar_font,238);
                puppy_ui_clipped_text(rgb,pw,ph,ix0+12,82,m_cat(j_string(e,"aName"),m_cat(" -> ",j_string(e,"bName"))),ix0+12,pw-10,puppy_toolbar_font,195);
                puppy_ui_clipped_text(rgb,pw,ph,ix0+12,104,j_string(e,"label"),ix0+12,pw-10,puppy_toolbar_font,215);
                return 1;
            }
        }else if puppy_mrc_graph_sel_kind==1 {
            let nd=puppy_mrc_nth(j_get(g,"nodes"),puppy_mrc_graph_sel_idx);
            if nd {return puppy_mrc_draw_node_inspector(rgb,pw,ph,rep,nd,ix0,iw);}
        }
        puppy_ui_clipped_text(rgb,pw,ph,ix0+12,66,"Machine Netlist Graph",ix0+12,pw-10,puppy_toolbar_font,235);
        puppy_mrc_wrapped_text(rgb,pw,ph,ix0+12,92,pw-10,16,"Click any node or joint edge to inspect its stack-up and requirements. Drag canvas to pan.",puppy_toolbar_font,185,4);
        return 1;
    }
    if flt==4 {
        let jt=puppy_mrc_nth(j_get(rep,"jointTypes"),puppy_mrc_sel_idx);
        if jt {return puppy_mrc_draw_jtype_inspector(rgb,pw,ph,jt,ix0,iw);}
        return 1;
    }
    let rows=puppy_mrc_rows_for_filter(rep,flt);
    let cnt=cg_count(rows);
    if cnt==0 {
        puppy_ui_clipped_text(rgb,pw,ph,ix0+12,66,"No item selected.",ix0+12,pw-10,puppy_toolbar_font,180);
        return 1;
    }
    let sel=puppy_mrc_sel_idx;if sel<0 || sel>=cnt {sel=0;}
    let row=cg_at(rows,sel);
    if m_eq(j_string(row,"kind"),"conn") {
        let c=puppy_mrc_nth(j_get(rep,"connections"),sel);
        if c {return puppy_mrc_draw_conn_inspector(rgb,pw,ph,rep,c,ix0,iw);}
    }else {
        let iss=puppy_mrc_nth(j_get(rep,"issues"),sel);
        if flt==1 || flt==3 || flt==7 {
            // Find matching filtered issue
            let cur=pc_first(j_get(rep,"issues"));let k=0;iss=0;
            while cur {
                if puppy_mrc_issue_in_filter(cur,flt) {if k==sel {iss=cur;}k=k+1;}
                cur=load64(cur+24);
            }
        }
        if iss {return puppy_mrc_draw_issue_inspector(rgb,pw,ph,iss,ix0,iw);}
    }
    return 1;
}

// --- Interactive Rules Tab ---
fn puppy_mrc_draw_rules(rgb,pw,ph,rep,right_x) {
    let rules=j_get(rep,"rules");
    let tp=m_take(8);let dp=m_take(8);
    let ry=48;let idx=0;
    while idx<11 {
        let k=puppy_mrc_rule_meta(idx,tp,dp);
        let bg_r=24;let bg_g=33;let bg_b=38;
        if idx==puppy_mrc_sel_idx {bg_r=36;bg_g=52;bg_b=62;}
        puppy_ui_rect(rgb,pw,ph,10,ry,right_x-20,30,bg_r,bg_g,bg_b);
        puppy_ui_clipped_text(rgb,pw,ph,18,ry+19,load64(tp),18,right_x-136,puppy_toolbar_font,230);
        if idx<6 {
            let defv=0;if idx<2 {defv=1;}
            let on=puppy_mrc_rule_bool(rules,k,defv);
            let lbl="OFF";let br=58;let bg=70;let bb=76;
            if on {lbl="ON";br=42;bg=118;bb=78;}
            puppy_ui_rect(rgb,pw,ph,right_x-76,ry+5,56,20,br,bg,bb);
            puppy_ui_tinted_text(rgb,pw,ph,right_x-58,ry+19,lbl,right_x-24,puppy_toolbar_font,245);
        }else {
            let v=puppy_extra_number(rules,k);cg_error=0;
            let vtxt=puppy_mrc_fmt_mm(v);
            puppy_ui_clipped_text(rgb,pw,ph,right_x-136,ry+19,vtxt,right_x-136,right_x-66,puppy_toolbar_font,215);
            puppy_ui_rect(rgb,pw,ph,right_x-64,ry+5,24,20,44,62,70);
            puppy_ui_tinted_text(rgb,pw,ph,right_x-55,ry+19,"-",right_x-42,puppy_toolbar_font,240);
            puppy_ui_rect(rgb,pw,ph,right_x-36,ry+5,24,20,44,62,70);
            puppy_ui_tinted_text(rgb,pw,ph,right_x-28,ry+19,"+",right_x-14,puppy_toolbar_font,240);
        }
        ry=ry+34;idx=idx+1;
    }
    return 1;
}

fn puppy_mrc_click_rules(project,lx,ly,right_x) {
    if ly<48 {return 0;}
    let idx=(ly-48)/34;
    if idx<0 || idx>=11 {return 0;}
    puppy_mrc_sel_idx=idx;puppy_mrc_dirty=1;
    let meta=m_take(16);let k=puppy_mrc_rule_meta(idx,meta,meta+8);
    if idx<6 && lx>=right_x-76 && lx<right_x-20 {
        if !project {project=puppy_project_ro();}
        let updated=j_parse(j_encode(project));
        let mech=puppy_mrc_ensure_mechanical(updated);
        let rules=j_get(mech,"rules");
        let defv=0;if idx<2 {defv=1;}
        let cur=puppy_mrc_rule_bool(rules,k,defv);
        cg_j_set(rules,k,j_new(5,cur==0));
        puppy_push(updated);
        puppy_mrc_refresh(updated,puppy_mrc_last_sweep);
        return puppy_title(updated,"MRC rule updated");
    }
    if idx>=6 && lx>=right_x-64 && lx<right_x-12 {
        let step=50000;if idx==8 || idx==9 {step=100000;}
        let delta=step;
        if lx<right_x-40 {delta=-step;}
        else if lx<right_x-36 {return 1;}
        if !project {project=puppy_project_ro();}
        let updated=j_parse(j_encode(project));
        let mech=puppy_mrc_ensure_mechanical(updated);
        let rules=j_get(mech,"rules");
        let cur=puppy_extra_number(puppy_geo_rules(project,0),k);
        let floor=50000;if idx==6 || idx==7 {floor=0;}
        let nxt=puppy_limit(cur+delta,floor,5000000000);
        cg_j_set(rules,k,cg_json_number(nxt));
        puppy_push(updated);
        puppy_mrc_refresh(updated,puppy_mrc_last_sweep);
        return puppy_title(updated,"MRC tolerance updated");
    }
    return 1;
}

// --- Interactive 2D Machine Netlist Graph ---
fn puppy_mrc_graph_effective_mode(graph) {
    if puppy_mrc_graph_mode==1 || puppy_mrc_graph_mode==2 {return puppy_mrc_graph_mode;}
    let ncnt=cg_j_count(j_get(graph,"nodes"));
    if ncnt>16 {return 1;}
    return 2;
}

fn puppy_mrc_graph_layout(graph,gx0,gy0,gx1,gy1,mode) {
    let nodes=j_get(graph,"nodes");
    let max_dep=0;let has_float=0;
    let nd=pc_first(nodes);
    while nd {
        let show=1;if mode==1 && !j_value(j_get(nd,"isKinematic")) {show=0;}
        if show {
            let d=j_integer(nd,"depth");
            if d<0 {has_float=1;}
            else if d>max_dep {max_dep=d;}
        }
        nd=load64(nd+24);
    }
    let col_counts=alloc((max_dep+3)*8);
    let ci=0;while ci<max_dep+3 {store64(col_counts+ci*8,0);ci=ci+1;}
    let out=cg_array();
    let idx=0;
    nd=pc_first(nodes);
    while nd {
        let show=1;if mode==1 && !j_value(j_get(nd,"isKinematic")) {show=0;}
        if show {
            let d=j_integer(nd,"depth");
            let col=d;if col<0 {col=max_dep+1;}
            let row_i=load64(col_counts+col*8);
            store64(col_counts+col*8,row_i+1);
            let nw=114;let nh=26;
            let nx=gx0+14+col*138+puppy_mrc_graph_pan_x;
            let ny=gy0+36+row_i*38+puppy_mrc_graph_pan_y;
            let rec=m_take(56);
            store64(rec,nd);store64(rec+8,idx);
            store64(rec+16,nx);store64(rec+24,ny);
            store64(rec+32,nw);store64(rec+40,nh);
            store64(rec+48,j_string(nd,"id"));
            cg_push(out,rec);
        }
        idx=idx+1;nd=load64(nd+24);
    }
    syscall(11,col_counts,(max_dep+3)*8,0,0,0,0);
    return out;
}

fn puppy_mrc_find_layout_node(layout,nid) {
    let i=0;let n=cg_count(layout);
    while i<n {
        let rec=cg_at(layout,i);
        if m_eq(load64(rec+48),nid) {return rec;}
        i=i+1;
    }
    return 0;
}

fn puppy_mrc_draw_dashed_line(rgb,w,h,cx0,cy0,cx1,cy1,x0,y0,x1,y1,th,r,g,b) {
    let dx=x1-x0;let dy=y1-y0;
    let dist=puppy_pcb_isqrt(dx*dx+dy*dy);
    if dist<4 {return puppy_sch_line(rgb,w,h,cx0,cy0,cx1,cy1,x0,y0,x1,y1,th,r,g,b);}
    let seg=10;let steps=dist/seg;if steps<1 {steps=1;}
    let i=0;
    while i<steps {
        if (i&1)==0 {
            let ax=x0+dx*i/steps;let ay=y0+dy*i/steps;
            let bx=x0+dx*(i+1)/steps;let by=y0+dy*(i+1)/steps;
            puppy_sch_line(rgb,w,h,cx0,cy0,cx1,cy1,ax,ay,bx,by,th,r,g,b);
        }
        i=i+1;
    }
    return 1;
}

fn puppy_mrc_draw_sub_btn(rgb,w,h,x,y,bw,bh,label,active) {
    let br=34;let bg=50;let bb=56;
    if active {br=42;bg=92;bb=68;}
    puppy_ui_rect(rgb,w,h,x,y,bw,bh,br,bg,bb);
    puppy_ui_clipped_text(rgb,w,h,x+8,y+15,label,x+6,x+bw-6,puppy_toolbar_font,235);
    return 1;
}

fn puppy_mrc_draw_graph(rgb,pw,ph,rep,gx0,gy0,gx1,gy1) {
    let graph=j_get(rep,"graph");
    let mode=puppy_mrc_graph_effective_mode(graph);
    puppy_pcb_fill_rect_clipped(rgb,pw,ph,gx0,gy0,gx1,gy1,gx0,gy0,gx1-gx0,gy1-gy0,14,21,25);

    // Sub-toolbar inside graph (y = gy0+4 .. gy0+26)
    puppy_mrc_draw_sub_btn(rgb,pw,ph,gx0+6,gy0+4,78,22,"Kinematic",mode==1);
    puppy_mrc_draw_sub_btn(rgb,pw,ph,gx0+90,gy0+4,74,22,"All Nodes",mode==2);
    puppy_mrc_draw_sub_btn(rgb,pw,ph,gx0+170,gy0+4,54,22,"Reset",0);

    let cx0=gx0;let cy0=gy0+32;let cx1=gx1;let cy1=gy1-22;
    let layout=puppy_mrc_graph_layout(graph,gx0,gy0,gx1,gy1,mode);

    // Draw edges first
    let edges=j_get(graph,"edges");
    let e=pc_first(edges);let eidx=0;
    while e {
        let ra=puppy_mrc_find_layout_node(layout,j_string(e,"aId"));
        let rb=puppy_mrc_find_layout_node(layout,j_string(e,"bId"));
        if ra && rb {
            let ax=load64(ra+16)+load64(ra+32)/2;let ay=load64(ra+24)+load64(ra+40)/2;
            let bx=load64(rb+16)+load64(rb+32)/2;let by=load64(rb+24)+load64(rb+40)/2;
            let kd=j_string(e,"kind");let st=j_string(e,"status");
            let er=72;let eg=148;let eb=198;let th=2;
            if m_eq(kd,"revolute_joint") || m_eq(kd,"prismatic_joint") {er=228;eg=138;eb=52;}
            else if m_eq(kd,"coupling") {er=168;eg=112;eb=224;}
            else if m_eq(kd,"cable") {er=56;eg=189;eb=248;}
            if m_eq(st,"warning") {er=222;eg=161;eb=51;}
            if m_eq(st,"failed") {er=224;eg=68;eb=68;}
            if puppy_mrc_graph_sel_kind==2 && puppy_mrc_graph_sel_idx==eidx {er=120;eg=235;eb=255;th=3;}
            if m_eq(kd,"coupling") {
                puppy_mrc_draw_dashed_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ax,ay,bx,by,th,er,eg,eb);
            }else {
                puppy_sch_line(rgb,pw,ph,cx0,cy0,cx1,cy1,ax,ay,bx,by,th,er,eg,eb);
            }
            if m_eq(kd,"revolute_joint") || m_eq(kd,"bare_revolute") {
                let mx=(ax+bx)/2;let my=(ay+by)/2;
                puppy_pcb_fill_circle(rgb,pw,ph,cx0,cy0,cx1,cy1,mx,my,5,er,eg,eb);
            }
        }
        eidx=eidx+1;e=load64(e+24);
    }

    // Draw nodes on top
    let i=0;let n=cg_count(layout);
    while i<n {
        let rec=cg_at(layout,i);
        let nd=load64(rec);let nidx=load64(rec+8);
        let nx=load64(rec+16);let ny=load64(rec+24);
        let nw=load64(rec+32);let nh=load64(rec+40);
        let gnd=j_value(j_get(nd,"grounded"))!=0;
        let sup=j_value(j_get(nd,"supported"))!=0;
        let herr=j_value(j_get(nd,"hasError"))!=0;
        let hwrn=j_value(j_get(nd,"hasWarning"))!=0;
        let br=58;let bg=136;let bb=156;
        if gnd {br=68;bg=168;bb=108;}
        if hwrn {br=210;bg=148;bb=54;}
        if !sup || herr {br=216;bg=68;bb=68;}
        if puppy_mrc_graph_sel_kind==1 && puppy_mrc_graph_sel_idx==nidx {br=120;bg=235;bb=255;}
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,cx0,cy0,cx1,cy1,nx,ny,nw,nh,br,bg,bb);
        puppy_pcb_fill_rect_clipped(rgb,pw,ph,cx0,cy0,cx1,cy1,nx+2,ny+2,nw-4,nh-4,26,37,43);
        let tx0=nx+6;if tx0<cx0 {tx0=cx0;}
        let tx1=nx+nw-6;if tx1>cx1 {tx1=cx1;}
        if tx1>tx0 && ny+19>=cy0 && ny+6<cy1 {
            puppy_ui_clipped_text(rgb,pw,ph,tx0,ny+19,j_string(nd,"name"),tx0,tx1,puppy_toolbar_font,235);
        }
        i=i+1;
    }

    // Legend bar
    puppy_pcb_fill_rect_clipped(rgb,pw,ph,gx0,gy0,gx1,gy1,gx0,gy1-22,gx1-gx0,22,22,32,37);
    puppy_ui_rect(rgb,pw,ph,gx0+8,gy1-15,10,8,72,148,198);
    puppy_ui_clipped_text(rgb,pw,ph,gx0+22,gy1-6,"Rigid",gx0+22,gx0+64,puppy_toolbar_font,190);
    puppy_ui_rect(rgb,pw,ph,gx0+68,gy1-15,10,8,228,138,52);
    puppy_ui_clipped_text(rgb,pw,ph,gx0+82,gy1-6,"Revolute",gx0+82,gx0+142,puppy_toolbar_font,190);
    puppy_ui_rect(rgb,pw,ph,gx0+146,gy1-15,10,8,168,112,224);
    puppy_ui_clipped_text(rgb,pw,ph,gx0+160,gy1-6,"Coupling",gx0+160,gx0+222,puppy_toolbar_font,190);
    puppy_ui_rect(rgb,pw,ph,gx0+226,gy1-15,10,8,224,68,68);
    puppy_ui_clipped_text(rgb,pw,ph,gx0+240,gy1-6,"Issue/Float",gx0+240,gx1-6,puppy_toolbar_font,190);
    return 1;
}

fn puppy_mrc_graph_hit(rep,lx,ly,gx0,gy0,gx1,gy1) {
    let graph=j_get(rep,"graph");
    let mode=puppy_mrc_graph_effective_mode(graph);
    let layout=puppy_mrc_graph_layout(graph,gx0,gy0,gx1,gy1,mode);
    let i=0;let n=cg_count(layout);
    while i<n {
        let rec=cg_at(layout,i);
        let nx=load64(rec+16);let ny=load64(rec+24);
        let nw=load64(rec+32);let nh=load64(rec+40);
        if lx>=nx && lx<nx+nw && ly>=ny && ly<ny+nh {
            puppy_mrc_graph_sel_kind=1;
            puppy_mrc_graph_sel_idx=load64(rec+8);
            puppy_mrc_dirty=1;
            return 1;
        }
        i=i+1;
    }
    let e=pc_first(j_get(graph,"edges"));let eidx=0;
    let best_d2=324;let best_idx=-1;
    while e {
        let ra=puppy_mrc_find_layout_node(layout,j_string(e,"aId"));
        let rb=puppy_mrc_find_layout_node(layout,j_string(e,"bId"));
        if ra && rb {
            let ax=load64(ra+16)+load64(ra+32)/2;let ay=load64(ra+24)+load64(ra+40)/2;
            let bx=load64(rb+16)+load64(rb+32)/2;let by=load64(rb+24)+load64(rb+40)/2;
            let mx=(ax+bx)/2;let my=(ay+by)/2;
            let d2=(lx-mx)*(lx-mx)+(ly-my)*(ly-my);
            if d2<best_d2 {best_d2=d2;best_idx=eidx;}
        }
        eidx=eidx+1;e=load64(e+24);
    }
    if best_idx>=0 {
        puppy_mrc_graph_sel_kind=2;
        puppy_mrc_graph_sel_idx=best_idx;
        puppy_mrc_dirty=1;
        return 1;
    }
    return 0;
}

// Keep the two rightmost actions reachable at the default window size.
fn puppy_mrc_sweep_x(pw) {if pw<760 {return pw-168;}return pw-212;}
fn puppy_mrc_motor_x(pw) {if pw<704 {return 418;}return 470;}
// --- Main MRC Panel Draw & Event Loop ---
fn puppy_mrc_draw(w,h) {
    if !puppy_mrc_open || !puppy_history || puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 1;}
    let r=m_take(32);if !puppy_pcb_rect(r) {return 1;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    let window=load64(puppy_device);
    let pw_px=gui_pixel_width(window);let ph_px=gui_pixel_height(window);
    if pw_px<=0 || ph_px<=0 {return 1;}
    if puppy_mrc_filter==8 {
        if !puppy_motor_last || puppy_motor_generation!=puppy_doc_gen {puppy_motor_refresh(puppy_project_ro(),0);}
    }else if !puppy_mrc_last_report {
        let project=puppy_project_ro();
        if !puppy_mrc_available(project) {return 1;}
        puppy_mrc_refresh(project,0);
    }
    let active_report=puppy_mrc_last_report;
    if puppy_mrc_filter==8 {active_report=puppy_motor_last;}
    if !active_report {return 1;}
    let need_rebuild=!puppy_mrc_tex || puppy_mrc_dirty
        || puppy_mrc_draw_scroll!=puppy_mrc_scroll
        || puppy_mrc_draw_sel!=puppy_mrc_sel_idx
        || puppy_mrc_draw_flt!=puppy_mrc_filter
        || puppy_mrc_draw_report!=active_report
        || puppy_mrc_draw_gmode!=puppy_mrc_graph_mode
        || puppy_mrc_draw_gpan_x!=puppy_mrc_graph_pan_x
        || puppy_mrc_draw_gpan_y!=puppy_mrc_graph_pan_y
        || puppy_mrc_draw_gsk!=puppy_mrc_graph_sel_kind
        || puppy_mrc_draw_gsi!=puppy_mrc_graph_sel_idx
        || puppy_mrc_tex_w!=pw || puppy_mrc_tex_h!=ph;
    let rgb=0;
    if need_rebuild {
        let rep=j_parse(active_report+24);
        if !rep {return 1;}
        rgb=puppy_ui_framebuffer(pw*ph*4);if !rgb {return 0;}
        puppy_ui_rect(rgb,pw,ph,0,0,pw,ph,19,28,32);
        puppy_ui_rect(rgb,pw,ph,0,0,pw,40,29,43,48);
        puppy_ui_rect(rgb,pw,ph,0,40,pw,1,52,74,78);
        puppy_ui_text(rgb,pw,ph,12,25,"MRC",52);

        puppy_sch_draw_btn(rgb,pw,ph,58,36,"All",puppy_mrc_filter==0,0);
        puppy_sch_draw_btn(rgb,pw,ph,98,38,"Err",puppy_mrc_filter==1,0);
        puppy_sch_draw_btn(rgb,pw,ph,140,54,"Conns",puppy_mrc_filter==2,0);
        puppy_sch_draw_btn(rgb,pw,ph,198,44,"Cols",puppy_mrc_filter==3,0);
        puppy_sch_draw_btn(rgb,pw,ph,246,54,"Joints",puppy_mrc_filter==4,0);
        puppy_sch_draw_btn(rgb,pw,ph,304,54,"Graph",puppy_mrc_filter==5,0);
        puppy_sch_draw_btn(rgb,pw,ph,362,52,"Rules",puppy_mrc_filter==6,0);
        if pw>=704 {puppy_sch_draw_btn(rgb,pw,ph,418,48,"Gaps",puppy_mrc_filter==7,0);}
        if pw>=652 {puppy_sch_draw_btn(rgb,pw,ph,puppy_mrc_motor_x(pw),60,"Motor",puppy_mrc_filter==8,0);}
        let ax=puppy_mrc_sweep_x(pw);let label="Sweep Joints";
        if pw<760 {label="Sweep";}
        if puppy_mrc_filter==8 {label="Checks";}
        puppy_sch_draw_btn(rgb,pw,ph,ax,pw-108-ax,label,puppy_mrc_filter!=8 && puppy_mrc_last_sweep!=0,0);
        puppy_sch_draw_btn(rgb,pw,ph,pw-102,88,"Back to 3D",0,0);

        if puppy_mrc_filter==8 {puppy_motor_draw(rgb,pw,ph,rep);}
        else {
            let split_x=pw;
            if pw>=660 {split_x=pw-320;}

            if puppy_mrc_filter==5 {
                puppy_mrc_draw_graph(rgb,pw,ph,rep,10,48,split_x-8,ph-30);
            }else if puppy_mrc_filter==6 {
                puppy_mrc_draw_rules(rgb,pw,ph,rep,split_x);
            }else {
                let rows=puppy_mrc_rows_for_filter(rep,puppy_mrc_filter);
                let cnt=cg_count(rows);
                let ry=48;let max_vis=(ph-84)/26;if max_vis<1 {max_vis=1;}
                if puppy_mrc_scroll>cnt-max_vis {puppy_mrc_scroll=cnt-max_vis;}
                if puppy_mrc_scroll<0 {puppy_mrc_scroll=0;}

                let idx=puppy_mrc_scroll;let vis=0;
                while idx<cnt && vis<max_vis {
                    let row=cg_at(rows,idx);
                    let bg_r=24;let bg_g=33;let bg_b=38;
                    if idx==puppy_mrc_sel_idx {bg_r=36;bg_g=52;bg_b=62;}
                    puppy_ui_rect(rgb,pw,ph,10,ry,split_x-20,24,bg_r,bg_g,bg_b);
                    let badge=j_string(row,"badge");
                    let br=42;let bg=112;let bb=76;
                    if m_eq(badge,"error") || m_eq(badge,"failed") {br=148;bg=48;bb=48;}
                    else if m_eq(badge,"warning") {br=148;bg=102;bb=38;}
                    puppy_ui_rect(rgb,pw,ph,14,ry+3,62,18,br,bg,bb);
                    puppy_ui_tinted_text(rgb,pw,ph,20,ry+16,badge,74,puppy_toolbar_font,245);
                    let mid_x=split_x-190;if mid_x<190 {mid_x=190;}
                    let title=j_string(row,"title");
                    if puppy_mrc_filter==7 {title=j_string(row,"measure");mid_x=184;}
                    puppy_ui_clipped_text(rgb,pw,ph,84,ry+16,title,84,mid_x,puppy_toolbar_font,230);
                    puppy_ui_clipped_text(rgb,pw,ph,mid_x+8,ry+16,j_string(row,"detail"),mid_x+8,split_x-16,puppy_toolbar_font,190);
                    ry=ry+26;idx=idx+1;vis=vis+1;
                }
                if cnt==0 {
                    puppy_ui_tinted_text(rgb,pw,ph,18,72,"No mechanical issues or connections in this view.",split_x-18,puppy_toolbar_font,180);
                }
            }

            if split_x<pw {
                puppy_mrc_draw_inspector(rgb,pw,ph,rep,split_x);
            }

            puppy_ui_rect(rgb,pw,ph,0,ph-26,pw,26,29,43,48);
            let sb=m_buffer();
            m_text(sb,"Status: ");m_text(sb,j_string(rep,"status"));
            m_text(sb," | Errors: ");m_text(sb,m_int(j_integer(rep,"errorCount")));
            m_text(sb," | Warnings: ");m_text(sb,m_int(j_integer(rep,"warningCount")));
            m_text(sb," | Conns: ");m_text(sb,m_int(j_integer(rep,"passedConnections")));
            m_text(sb,"/");m_text(sb,m_int(j_integer(rep,"checkedConnections")));
            m_text(sb," | Collisions: ");m_text(sb,m_int(j_integer(rep,"collisionCount")));
            m_text(sb," | Gaps: ");m_text(sb,m_int(j_integer(rep,"clearanceCount")));
            puppy_ui_clipped_text(rgb,pw,ph,14,ph-8,m_data(sb),14,pw-14,puppy_toolbar_font,225);
        }
    }

    if !puppy_mrc_tex {
        puppy_mrc_tex=render_rgba_texture(puppy_device);
        if !puppy_mrc_tex {return 0;}
        puppy_mrc_tex_w=0;puppy_mrc_tex_h=0;
    }
    if need_rebuild {
        if puppy_mrc_tex_w==pw && puppy_mrc_tex_h==ph {
            puppy_ui_upload_sub(puppy_mrc_tex,rgb,pw,ph);
        }else {
            puppy_ui_upload(puppy_mrc_tex,rgb,pw,ph);
            puppy_mrc_tex_w=pw;puppy_mrc_tex_h=ph;
        }
        puppy_mrc_dirty=0;
        puppy_mrc_draw_scroll=puppy_mrc_scroll;
        puppy_mrc_draw_sel=puppy_mrc_sel_idx;
        puppy_mrc_draw_flt=puppy_mrc_filter;
        puppy_mrc_draw_report=active_report;
        puppy_mrc_draw_gmode=puppy_mrc_graph_mode;
        puppy_mrc_draw_gpan_x=puppy_mrc_graph_pan_x;
        puppy_mrc_draw_gpan_y=puppy_mrc_graph_pan_y;
        puppy_mrc_draw_gsk=puppy_mrc_graph_sel_kind;
        puppy_mrc_draw_gsi=puppy_mrc_graph_sel_idx;
    }
    let x0=px*pw_px/w;let x1=(px+pw)*pw_px/w;
    let y0=ph_px-(py+ph)*ph_px/h;let y1=ph_px-py*ph_px/h;
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_mrc_tex,x0,y0,x1-x0,y1-y0);
}

fn puppy_mrc_handle_event(project,event,w,h) {
    if !puppy_mrc_open {return 0;}
    let kind=gui_event_kind(event);
    let r=m_take(32);if !puppy_pcb_rect(r) {return 0;}
    let px=load64(r);let py=load64(r+8);let pw=load64(r+16);let ph=load64(r+24);
    if kind==GUI_MOUSE_MOVE {
        if puppy_mrc_graph_drag && puppy_mrc_filter==5 {
            let lx=gui_event_x(event)-px;let ly=gui_event_y(event)-py;
            puppy_mrc_graph_pan_x=puppy_mrc_graph_pan_x+(lx-puppy_mrc_graph_dx);
            puppy_mrc_graph_pan_y=puppy_mrc_graph_pan_y+(ly-puppy_mrc_graph_dy);
            puppy_mrc_graph_dx=lx;puppy_mrc_graph_dy=ly;
            puppy_mrc_dirty=1;
            return 1;
        }
        return 0;
    }
    if kind==GUI_MOUSE_UP && gui_event_button(event)==1 {
        if puppy_mrc_graph_drag {puppy_mrc_graph_drag=0;return 1;}
        return 0;
    }
    if kind==GUI_KEY_DOWN {
        let code=gui_event_code(event);
        if code==GUI_KEY_ESCAPE {
            if !project {project=puppy_project_ro();}
            puppy_mrc_open=0;puppy_mrc_dirty=1;puppy_toolbar_dirty=1;return puppy_title(project,"MRC closed");
        }
        return 1;
    }
    let mx=puppy_pointer_x;let my=puppy_pointer_y;
    if kind!=GUI_WHEEL {mx=gui_event_x(event);my=gui_event_y(event);}
    let lx=mx-px;let ly=my-py;
    if lx<0 || lx>=pw || ly<0 || ly>=ph {return 0;}
    if kind==GUI_WHEEL {
        let dy=gui_event_dy(event);
        if puppy_mrc_filter==5 {
            puppy_mrc_graph_pan_y=puppy_mrc_graph_pan_y+dy*24;
            puppy_mrc_dirty=1;
            return 1;
        }
        let next_sc=puppy_mrc_scroll-dy*2;
        if next_sc<0 {next_sc=0;}
        if next_sc!=puppy_mrc_scroll {puppy_mrc_scroll=next_sc;puppy_mrc_dirty=1;return 1;}
        return 0;
    }
    let split_x=pw;if pw>=660 {split_x=pw-320;}
    if kind==GUI_MOUSE_DOWN && gui_event_button(event)==1 {
        if ly>=7 && ly<33 {
            if lx>=58 && lx<94 {puppy_mrc_filter=0;puppy_mrc_scroll=0;puppy_mrc_sel_idx=0;puppy_mrc_dirty=1;return 1;}
            if lx>=98 && lx<136 {puppy_mrc_filter=1;puppy_mrc_scroll=0;puppy_mrc_sel_idx=0;puppy_mrc_dirty=1;return 1;}
            if lx>=140 && lx<194 {puppy_mrc_filter=2;puppy_mrc_scroll=0;puppy_mrc_sel_idx=0;puppy_mrc_dirty=1;return 1;}
            if lx>=198 && lx<242 {puppy_mrc_filter=3;puppy_mrc_scroll=0;puppy_mrc_sel_idx=0;puppy_mrc_dirty=1;return 1;}
            if lx>=246 && lx<300 {puppy_mrc_filter=4;puppy_mrc_scroll=0;puppy_mrc_sel_idx=0;puppy_mrc_dirty=1;return 1;}
            if lx>=304 && lx<358 {puppy_mrc_filter=5;puppy_mrc_scroll=0;puppy_mrc_dirty=1;return 1;}
            if lx>=362 && lx<414 {puppy_mrc_filter=6;puppy_mrc_scroll=0;puppy_mrc_sel_idx=0;puppy_mrc_dirty=1;return 1;}
            if pw>=704 && lx>=418 && lx<466 {puppy_mrc_filter=7;puppy_mrc_scroll=0;puppy_mrc_sel_idx=0;puppy_mrc_dirty=1;return 1;}
            if pw>=652 && lx>=puppy_mrc_motor_x(pw) && lx<puppy_mrc_motor_x(pw)+60 {
                if !project {project=puppy_project_ro();}
                return puppy_mrc_open_view(project,8,0);
            }
            if lx>=puppy_mrc_sweep_x(pw) && lx<pw-108 {
                if !project {project=puppy_project_ro();}
                if puppy_mrc_filter==8 {return puppy_mrc_open_view(project,0,0);}
                let result=puppy_mrc_refresh(project,1);
                if !j_value(j_get(result,"sweepComplete")) {return puppy_title(project,"MRC joint sweep incomplete");}
                return puppy_title(project,"MRC joint sweep complete");
            }
            if lx>=pw-102 && lx<pw-14 {
                if !project {project=puppy_project_ro();}
                puppy_mrc_open=0;puppy_mrc_dirty=1;puppy_toolbar_dirty=1;return puppy_title(project,"MRC closed");
            }
        }
        if puppy_mrc_filter==8 {
            if !project {project=puppy_project_ro();}
            return puppy_motor_click(project,lx,ly,pw,ph);
        }
        if puppy_mrc_filter==5 && lx>=10 && lx<split_x-8 && ly>=48 && ly<ph-30 {
            if ly>=52 && ly<78 {
                if lx>=16 && lx<94 {puppy_mrc_graph_mode=1;puppy_mrc_dirty=1;return 1;}
                if lx>=100 && lx<172 {puppy_mrc_graph_mode=2;puppy_mrc_dirty=1;return 1;}
                if lx>=178 && lx<232 {puppy_mrc_graph_pan_x=0;puppy_mrc_graph_pan_y=0;puppy_mrc_dirty=1;return 1;}
            }
            if puppy_mrc_last_report {
                let rep=j_parse(puppy_mrc_last_report+24);
                if rep && puppy_mrc_graph_hit(rep,lx,ly,10,48,split_x-8,ph-30) {return 1;}
            }
            puppy_mrc_graph_drag=1;puppy_mrc_graph_dx=lx;puppy_mrc_graph_dy=ly;
            return 1;
        }
        if puppy_mrc_filter==6 && lx<split_x && ly>=48 && ly<ph-26 {
            return puppy_mrc_click_rules(project,lx,ly,split_x);
        }
        if ly>=48 && ly<ph-26 && lx<split_x {
            let nsel=puppy_mrc_scroll+(ly-48)/26;
            if nsel!=puppy_mrc_sel_idx {puppy_mrc_sel_idx=nsel;puppy_mrc_dirty=1;}
            return 1;
        }
        return 1;
    }
    return 0;
}

fn puppy_mrc_event(event) {
    if !puppy_mrc_open || !puppy_history || puppy_sheet_scene || puppy_reader_report || puppy_history_rows {return 0;}
    let w=gui_width(load64(puppy_device));
    let h=gui_height(load64(puppy_device));
    return puppy_mrc_handle_event(0,event,w,h);
}

fn puppy_mrc_apply_select(op) {
    let gm=j_string(op,"graph_mode");
    if m_eq(gm,"kinematic") {puppy_mrc_graph_mode=1;}
    else if m_eq(gm,"all") {puppy_mrc_graph_mode=2;}
    else if m_len(gm) {puppy_mrc_graph_mode=0;}
    let jsel=j_get(op,"select");
    if puppy_mrc_filter==8 && jsel && puppy_motor_last {
        let k=0;let key=j_string(op,"select");
        while k<11 {
            let match=j_kind(jsel)==1 && j_integer(op,"select")==k;
            if k<9 && m_eq(key,cad_drive_kind(k)) {match=1;}
            if k==9 && m_eq(key,"geometry") {match=1;}
            if k==10 && m_eq(key,"assembly") {match=1;}
            if match && puppy_motor_row(j_parse(puppy_motor_last+24),k) {
                puppy_mrc_sel_idx=k;puppy_mrc_scroll=0;puppy_mrc_dirty=1;return 1;
            }
            k=k+1;
        }
        return 0;
    }
    if !jsel || !puppy_mrc_last_report {return 0;}
    let rep=j_parse(puppy_mrc_last_report+24);
    if !rep {return 0;}
    if j_kind(jsel)==1 {
        let idx=j_integer(op,"select");
        if puppy_mrc_filter==5 {puppy_mrc_graph_sel_kind=2;puppy_mrc_graph_sel_idx=idx;}
        else {puppy_mrc_sel_idx=idx;}
        if puppy_mrc_filter==7 && idx>2 {puppy_mrc_scroll=idx-2;}
        puppy_mrc_dirty=1;
        return 1;
    }
    let want=j_string(op,"select");
    if !m_len(want) {return 0;}
    if puppy_mrc_filter==5 {
        let g=j_get(rep,"graph");
        let e=pc_first(j_get(g,"edges"));let ei=0;
        while e {
            if m_eq(j_string(e,"name"),want) {
                puppy_mrc_graph_sel_kind=2;puppy_mrc_graph_sel_idx=ei;puppy_mrc_dirty=1;return 1;
            }
            ei=ei+1;e=load64(e+24);
        }
        let nd=pc_first(j_get(g,"nodes"));let ni=0;
        while nd {
            if m_eq(j_string(nd,"name"),want) || m_eq(j_string(nd,"id"),want) {
                puppy_mrc_graph_sel_kind=1;puppy_mrc_graph_sel_idx=ni;puppy_mrc_dirty=1;return 1;
            }
            ni=ni+1;nd=load64(nd+24);
        }
        return 0;
    }
    if puppy_mrc_filter==4 {
        let jt=pc_first(j_get(rep,"jointTypes"));let ji=0;
        while jt {
            if m_eq(j_string(jt,"name"),want) || m_eq(j_string(jt,"id"),want) {
                puppy_mrc_sel_idx=ji;puppy_mrc_dirty=1;return 1;
            }
            ji=ji+1;jt=load64(jt+24);
        }
        return 0;
    }
    let rows=puppy_mrc_rows_for_filter(rep,puppy_mrc_filter);
    let i=0;let n=cg_count(rows);
    while i<n {
        let r=cg_at(rows,i);
        let t=j_string(r,"title");
        if m_eq(t,want) || puppy_mrc_str_has(t,want)
            || (puppy_mrc_filter==7 && (m_eq(j_string(r,"checkId"),want) || puppy_mrc_str_has(j_string(r,"detail"),want))) {
            if puppy_mrc_filter==7 && i>2 {puppy_mrc_scroll=i-2;}
            puppy_mrc_sel_idx=i;puppy_mrc_dirty=1;return 1;
        }
        i=i+1;
    }
    return 0;
}
