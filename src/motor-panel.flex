// Read-only engineering view. A report snapshot is owned by this view,
// separate from the potentially expensive general MRC and its joint sweep.
global puppy_motor_last=0;
global puppy_motor_variant=0;
global puppy_motor_generation=-1;

fn puppy_motor_clear() {
    if puppy_motor_last {puppy_drop(puppy_motor_last);puppy_motor_last=0;}
    puppy_motor_generation= -1;puppy_motor_variant=0;return 0;
}
fn puppy_motor_profile(project) {
    let saved=j_get(j_get(cad_project_item(project),"data"),"motorAnalysis");
    if saved {return cg_json_copy(saved);}
    // The local companion is read only in response to opening this view.
    // No path from a model or remote analysis request is dereferenced.
    if puppy_path && m_len(puppy_path) {
        let path=m_cat(puppy_path,".motor.json");
        let stat=m_take(144);
        if syscall(4,path,stat,0,0,0,0)==0 {
            if (load64(stat+24)&0xf000)!=0x8000 {return 0;}
            let text=puppy_read_limit(path,1048576);
            if !text {return 0;}
            return j_parse(text);
        }
    }
    return puppy_motor_detect(project);
}
fn puppy_motor_refresh(project,profile) {
    puppy_motor_clear();
    if !profile {profile=puppy_motor_profile(project);}
    let result=0;
    if j_kind(profile)!=4 {
        result=drv_invalid(drv_report("motor","Profile could not be read"),"profile","Expected a JSON object up to 1 MiB");
    }else {
        let req=cg_json_copy(profile);cg_j_text(req,"kind","motor");
        result=puppy_sim_run(project,req);
    }
    puppy_motor_last=puppy_snapshot(j_encode(result));puppy_motor_generation=puppy_doc_gen;
    puppy_mrc_dirty=1;puppy_mrc_sel_idx=8;puppy_mrc_scroll=0;
    if !j_get(j_get(result,"drive_cycle"),"demand") {
        puppy_mrc_sel_idx=0;if j_get(result,"assembly") {puppy_mrc_sel_idx=10;}if j_get(result,"geometry") {puppy_mrc_sel_idx=9;}
    }
    return 1;
}
fn puppy_motor_case(report) {
    if puppy_motor_variant {
        let v=drv_at(j_get(report,"variants"),puppy_motor_variant-1);if v {return v;}
    }
    return report;
}
fn puppy_motor_label(i) {
    if i==0 {return "Winding";}if i==1 {return "Magnetic field";}
    if i==2 {return "Thermal network";}if i==3 {return "Gear mesh";}
    if i==4 {return "Tolerances";}if i==5 {return "Bearing life";}
    if i==6 {return "Power path";}if i==7 {return "Fatigue";}
    if i==8 {return "Drive cycle";}if i==9 {return "Geometry";}return "Assembly";
}
fn puppy_motor_row(report,i) {
    if i==9 {return j_get(report,"geometry");}if i==10 {return j_get(report,"assembly");}
    return j_get(report,cad_drive_kind(i));
}
fn puppy_motor_state(row) {
    let s=j_string(row,"status");if !m_len(s) {return "unverified";}return s;
}
fn puppy_motor_badge(rgb,w,h,x,y,right,row) {
    let state=puppy_motor_state(row);let r=149;let g=171;let b=181;let text="NO DATA";
    if m_eq(state,"passed") {r=99;g=213;b=176;text="PASS";}
    if m_eq(state,"failed") {r=255;g=146;b=111;text="FAIL";}
    if m_eq(state,"invalid") {r=250;g=188;b=86;text="INVALID";}
    if m_eq(state,"unverified") && j_get(row,"issues") {text="UNVERIFIED";}
    puppy_ui_text_rgb(rgb,w,h,x,y,text,right,puppy_toolbar_font,r,g,b);return 1;
}
fn puppy_motor_value(v) {
    if !v {return "—";}
    if j_kind(v)==1 {return j_signed(j_value(v));}
    let x=drv_raw(v);if !f64_is_finite(x) {return "—";}
    if f64_gt(cad_f64_abs(x),drv_i(1000000000)) || (cad_f64_abs(x) && f64_lt(cad_f64_abs(x),cad_f64_pow10(-6))) {
        return j_encode(v);
    }
    let digits=2;if f64_lt(cad_f64_abs(x),cad_f64_one()) {digits=4;}
    if f64_lt(cad_f64_abs(x),cad_f64_frac(1,1000)) {digits=6;}
    return puppy_hud_fmt_fixed(f64_to_i64_round(drv_scale(x,1000000)),digits,0);
}
fn puppy_motor_metric(rgb,w,h,x,y,right,title,value,units) {
    puppy_ui_tinted_text(rgb,w,h,x,y,title,right-80,puppy_toolbar_font,178);
    let text=m_cat(value,units);let left=right-puppy_toolbar_text_width(text);
    if left<x+90 {left=x+90;}
    puppy_ui_text(rgb,w,h,left,y,text,right);return 0;
}
// A cycle sample describes the interval that ENDS at its timestamp.
// Draw a second colour only where the delivered torque fell short. Never
// extend a tripped simulation through the rest of the requested motion.
fn puppy_motor_intervals(rgb,w,h,left,top,right,base,cycle,duration,scale) {
    let p=drv_first(j_get(cycle,"samples"));
    let mid=(base+top)/2;let amp=(base-top)/2-4;
    let px=left;let py=mid;let actual=mid;let first=1;
    let sparse=j_integer(cycle,"sampleStride")>1;
    while p {
        let tx=left+f64_to_i64_round(drv_scale(f64_div(drv_get(p,"timeS"),duration),right-left-1));
        let target=mid-f64_to_i64_round(drv_scale(f64_div(drv_get(p,"requestedNm"),scale),amp));
        let got=mid-f64_to_i64_round(drv_scale(f64_div(drv_get(p,"deliveredNm"),scale),amp));
        if first && sparse {px=tx;}
        if !first && !sparse {
            puppy_sch_line(rgb,w,h,left,top,right,base,px,py,px,target,2,91,209,187);
            if actual!=py || target!=got {puppy_sch_line(rgb,w,h,left,top,right,base,px,actual,px,got,2,255,146,111);}
        }
        if first || !sparse {py=target;actual=got;}
        puppy_sch_line(rgb,w,h,left,top,right,base,px,py,tx,target,2,91,209,187);
        if actual!=py || target!=got {puppy_sch_line(rgb,w,h,left,top,right,base,px,actual,tx,got,2,255,146,111);}
        px=tx;py=target;actual=got;first=0;p=drv_next(p);
    }
    return 0;
}
// Unsolved schedules show one block of demand. Solved schedules show
// elapsed time across repetitions. Magnetic plots use rotor angle.
fn puppy_motor_spark(rgb,w,h,x,y,right,bottom,cycle,magnetic) {
    let p=drv_first(j_get(cycle,"demand"));
    let peak=drv_get(cycle,"outputPeakNm");let duration=drv_get(cycle,"blockDurationS");
    let dx="timeS";let dy="outputNm";let heading="Requested torque · Nm";let end=j_get(cycle,"blockDurationS");
    let unit=" s";
    let solved= !magnetic && drv_first(j_get(cycle,"samples"));
    if solved {
        end=j_get(cycle,"durationS");duration=drv_raw(end);
        if j_integer(cycle,"sampleStride")>1 {heading="Sampled demand · Nm";}
        else if j_value(j_get(cycle,"tracked")) {heading="Requested and delivered torque · Nm";}
    }
    if magnetic {
        p=drv_first(j_get(cycle,"samples"));let row=p;peak=0;dx="rotorDeg";dy="torqueNm";unit="°";
        heading="Shaft torque · Nm";
        while row {
            peak=cad_f64_max(peak,cad_f64_abs(drv_get(row,dy)));end=j_get(row,dx);row=drv_next(row);
        }
        duration=drv_raw(end);
    }
    if !p || !f64_gt(peak,0) || !f64_gt(duration,0) || bottom-y<95 {return y;}
    let limit=drv_get(cycle,"continuousNm");let scale=peak;
    if f64_gt(limit,peak) {scale=limit;}
    puppy_ui_text_rgb(rgb,w,h,x,y,heading,right,puppy_toolbar_font,91,209,187);
    if solved && j_integer(cycle,"limitedSteps") {
        puppy_ui_text_rgb(rgb,w,h,x+puppy_toolbar_text_width(heading)+20,y,"Delivered at limit",right,puppy_toolbar_font,255,146,111);
    }
    let left=x+62;let top=y+12;let base=bottom-16;let mid=(base+top)/2;let amp=(base-top)/2-4;
    puppy_ui_rect(rgb,w,h,left,top,right-left,base-top,13,23,28);
    puppy_ui_rect(rgb,w,h,left,mid,right-left,1,69,93,102);
    if f64_gt(limit,0) {
        let ofs=f64_to_i64_round(drv_scale(f64_div(limit,scale),amp));
        let j=left;
        while j<right-4 {
            puppy_ui_rect(rgb,w,h,j,mid-ofs,4,1,222,167,89);puppy_ui_rect(rgb,w,h,j,mid+ofs,4,1,222,167,89);
            j=j+8;
        }
    }
    puppy_ui_tinted_text(rgb,w,h,x,top+10,puppy_motor_value(drv_json(scale)),left-2,puppy_toolbar_font,168);
    puppy_ui_tinted_text(rgb,w,h,x,base,m_cat("-",puppy_motor_value(drv_json(scale))),left-2,puppy_toolbar_font,168);
    if solved {
        puppy_motor_intervals(rgb,w,h,left,top,right,base,cycle,duration,scale);
    }else {
        let px=left;let py=mid;let first=1;
        while p {
            let ptx=left+f64_to_i64_round(drv_scale(f64_div(drv_get(p,dx),duration),right-left-1));
            let pty=mid-f64_to_i64_round(drv_scale(f64_div(drv_get(p,dy),scale),amp));
            if !first {
                if !magnetic {puppy_sch_line(rgb,w,h,left,top,right,base,px,py,ptx,py,2,91,209,187);px=ptx;}
                puppy_sch_line(rgb,w,h,left,top,right,base,px,py,ptx,pty,2,91,209,187);
            }
            px=ptx;py=pty;first=0;p=drv_next(p);
        }
        puppy_sch_line(rgb,w,h,left,top,right,base,px,py,right-1,py,2,91,209,187);
    }
    puppy_ui_tinted_text(rgb,w,h,left,base+15,m_cat("0",unit),right,puppy_toolbar_font,170);
    if f64_gt(limit,0) && right-left>238 {
        let text=m_cat("Continuous target  ±",m_cat(puppy_motor_value(j_get(cycle,"continuousNm"))," Nm"));
        puppy_ui_text_rgb(rgb,w,h,left+37,base+15,text,right-64,puppy_toolbar_font,222,167,89);
    }
    puppy_ui_tinted_text(rgb,w,h,right-62,base+15,m_cat(puppy_motor_value(end),unit),right,puppy_toolbar_font,170);
    return bottom+24;
}
fn puppy_motor_fields(i) {
    if i==0 {return "[[\"coilsPerPhase\",\"Coils per phase\",\"\"],[\"turnsPerPhase\",\"Turns per phase\",\"\"],[\"windingFactor\",\"Winding factor\",\"\"],[\"insulatedFill\",\"Insulated fill\",\"\"],[\"phaseResistanceOhm\",\"Phase resistance\",\" Ω\"],[\"lossW\",\"Copper loss\",\" W\"]]";}
    if i==1 {return "[[\"torqueNmPerArms\",\"Torque constant\",\" Nm/A\"],[\"meanTorqueNm\",\"Mean shaft torque\",\" Nm\"],[\"peakSteelT\",\"Peak steel field\",\" T\"],[\"nonlinearPeakSteelT\",\"B-H peak steel field\",\" T\"],[\"ripplePeakToPeakNm\",\"Torque ripple\",\" Nm\"],[\"coggingPeakNm\",\"Peak cogging\",\" Nm\"],[\"backEmfPhaseVrms\",\"Phase back EMF\",\" V\"],[\"triangles\",\"Elements\",\"\"]]";}
    if i==2 {return "[[\"durationS\",\"Elapsed time\",\" s\"],[\"heatJ\",\"Heat input\",\" J\"]]";}
    if i==3 {return "[[\"ratio\",\"Reduction\",\" : 1\"],[\"idealSunToothN\",\"Ideal sun force per planet\",\" N\"],[\"idealRingToothN\",\"Ideal ring force per planet\",\" N\"],[\"rootMPa\",\"Tooth root\",\" MPa\"],[\"contactMPa\",\"Contact pressure\",\" MPa\"],[\"minBacklashMm\",\"Minimum backlash\",\" mm\"],[\"minContactRatio\",\"Contact ratio\",\"\"],[\"wearMm3\",\"Estimated wear\",\" mm³\"]]";}
    if i==4 {return "[[\"nominalMm\",\"Nominal gap\",\" mm\"],[\"minMm\",\"Required minimum\",\" mm\"],[\"worstMinMm\",\"Worst minimum\",\" mm\"],[\"worstMaxMm\",\"Worst maximum\",\" mm\"],[\"lowerMarginMm\",\"Lower margin\",\" mm\"],[\"upperMarginMm\",\"Upper margin\",\" mm\"]]";}
    if i==5 {return "[[\"equivalentN\",\"Equivalent load\",\" N\"],[\"lifeMillionRev\",\"L10 life\",\" Mrev\"],[\"lifeHours\",\"L10 life\",\" h\"]]";}
    if i==6 {return "[[\"intervals\",\"Power intervals\",\"\"],[\"peakBusV\",\"Peak bus\",\" V\"],[\"minimumTapV\",\"Minimum tap\",\" V\"],[\"peakReverseA\",\"Reverse current\",\" A\"],[\"lossJ\",\"Loss\",\" J\"]]";}
    if i==7 {return "[[\"cyclesPerBlock\",\"Cycles per block\",\"\"],[\"maxCorrectedMPa\",\"Equivalent stress\",\" MPa\"],[\"totalDamage\",\"Cumulative damage\",\"\"],[\"blocksToLimit\",\"Blocks to limit\",\"\"]]";}
    if i==8 {return "[[\"outputRmsNm\",\"RMS demand\",\" Nm\"],[\"outputPeakNm\",\"Peak demand\",\" Nm\"],[\"idealShaftRmsNm\",\"Ideal motor RMS\",\" Nm\"],[\"continuousAvailableNm\",\"Steady capacity\",\" Nm\"],[\"peakBusV\",\"Peak bus\",\" V\"],[\"minTorqueMarginNm\",\"Torque margin\",\" Nm\"],[\"firstLimitedS\",\"First shortfall\",\" s\"],[\"firstDeratingS\",\"First derating\",\" s\"],[\"firstTripS\",\"First trip\",\" s\"],[\"peakPhaseArms\",\"Peak phase current\",\" A RMS\"],[\"rmsDensityAmm2\",\"RMS current density\",\" A/mm²\"]]";}
    return "[[\"slots\",\"Slots in cross-section\",\"\"],[\"slotRootRadiusMm\",\"Slot root radius\",\" mm\"],[\"slotFraction\",\"Slot opening fraction\",\"\"],[\"windingEnvelopePerSlotMm2\",\"Winding space per slot\",\" mm²\"],[\"tipRadiusMm\",\"Stator tip radius\",\" mm\"],[\"magnetInnerRadiusMm\",\"Magnet inner radius\",\" mm\"],[\"radialEnvelopeGapMm\",\"Radial gap\",\" mm\"],[\"stackLengthMm\",\"Stack length\",\" mm\"],[\"activeLengthMm\",\"Axial overlap\",\" mm\"]]";
}

// One cell per starting slot. Signs are the lead orientations, with
// return slots and the full series order preserved in the JSON report.
fn puppy_motor_coils(rgb,w,h,x,y,right,coils) {
    let count=cg_j_count(coils);if !count || count>36 || right-x<318 {return y;}
    let across=(right-x)/32;if across>12 {across=12;}
    let lines=(count+across-1)/across;
    if y+lines*43>h-125 {return y;}
    puppy_ui_tinted_text(rgb,w,h,x,y,"Slot and lead polarity",right,puppy_toolbar_font,188);
    let at=drv_first(coils);let i=0;let width=(right-x)/across;
    while at {
        let left=x+width*(i%across);let top=y+9+(i/across)*43;
        let sign="+";let phase=j_integer(at,"phase");
        if phase<0 {sign="-";phase= -phase;}
        let name="U";let r=242;let g=172;let b=105;
        if phase==2 {name="V";r=108;g=214;b=191;}
        if phase==3 {name="W";r=155;g=191;b=249;}
        puppy_ui_rect(rgb,w,h,left,top,width-3,40,28,44,51);
        let number=m_int(j_integer(at,"startSlot"));let label=m_cat(sign,name);
        puppy_ui_tinted_text(rgb,w,h,left+(width-3-puppy_toolbar_text_width(number))/2,top+15,number,left+width,puppy_toolbar_font,174);
        puppy_ui_text_rgb(rgb,w,h,left+(width-3-puppy_toolbar_text_width(label))/2,top+33,label,left+width,puppy_toolbar_font,r,g,b);
        i=i+1;at=drv_next(at);
    }
    return y+30+lines*43;
}
fn puppy_motor_height(h,report) {
    let rows=9;if j_get(report,"geometry") {rows=10;}if j_get(report,"assembly") {rows=11;}
    return puppy_limit((h-167)/rows,19,39);
}
fn puppy_motor_split(w) {return puppy_limit(w/3,215,275);}
fn puppy_motor_draw(rgb,w,h,base) {
    let report=puppy_motor_case(base);
    let variants=cg_j_count(j_get(base,"variants"));
    let split=puppy_motor_split(w);let height=puppy_motor_height(h,base);let x=split+22;let right=w-20;
    puppy_ui_rect(rgb,w,h,0,40,w,h-40,18,28,33);
    puppy_ui_rect(rgb,w,h,0,41,w,78,26,40,47);
    let name=j_string(report,"name");if !m_len(name) {name="Motor analysis";}
    let end=w-202;
    if variants {
        end=end-102;
        let label=m_cat("Case ",m_cat(m_int(1+puppy_motor_variant),m_cat(" / ",m_int(variants+1))));
        puppy_mrc_draw_sub_btn(rgb,w,h,end+5,49,94,23,label,0);
    }
    if end>365 {
        puppy_motor_badge(rgb,w,h,end-102,66,end,report);end=end-109;
    }
    puppy_ui_text_rgb(rgb,w,h,17,66,name,end,puppy_toolbar_font,238,246,247);
    puppy_mrc_draw_sub_btn(rgb,w,h,w-197,49,78,23,"Refresh",0);
    puppy_mrc_draw_sub_btn(rgb,w,h,w-114,49,102,23,"Copy JSON",0);
    let basis=j_string(base,"basis");if !m_len(basis) {basis="Simulation results are conditional on the supplied data. Hardware qualification is separate.";}
    if m_eq(j_string(report,"status"),"invalid") {
        let issue=drv_first(j_get(report,"issues"));
        while issue && !m_eq(j_string(issue,"status"),"invalid") {issue=drv_next(issue);}
        if issue {basis=m_cat(j_string(issue,"field"),m_cat("  ·  ",j_string(issue,"reason")));}
    }
    puppy_mrc_wrapped_text(rgb,w,h,17,89,right,18,basis,puppy_toolbar_font,186,2);
    puppy_ui_rect(rgb,w,h,split,119,1,h-119,51,69,76);
    let idx=puppy_mrc_sel_idx;let i=0;
    while i<11 {
        let row=puppy_motor_row(report,i);if i>=9 {row=puppy_motor_row(base,i);}
        let y=130+height*i;
        if i<9 || row {
            if i==idx {
                puppy_ui_rect(rgb,w,h,7,y,split-14,height-2,36,64,69);
                puppy_ui_rect(rgb,w,h,7,y,3,height-2,99,211,182);
            }
            puppy_ui_text(rgb,w,h,18,y+height/2+4,puppy_motor_label(i),split-106);
            puppy_motor_badge(rgb,w,h,split-101,y+height/2+4,split-6,row);
        }
        i=i+1;
    }
    let row=puppy_motor_row(report,idx);if idx>=9 {row=puppy_motor_row(base,idx);}
    if !row {row=report;}
    puppy_ui_text_rgb(rgb,w,h,x,153,puppy_motor_label(idx),right-104,puppy_toolbar_font,105,217,192);
    puppy_motor_badge(rgb,w,h,right-97,153,right,row);
    let y=puppy_mrc_wrapped_text(rgb,w,h,x,178,right,18,j_string(row,"model"),puppy_toolbar_font,181,2)+14;
    if (idx==8 || idx==1) && h>495 {
        y=puppy_motor_spark(rgb,w,h,x,y,right,y+puppy_limit(h-475,102,155),row,idx==1);
    }
    if idx==0 {y=puppy_motor_coils(rgb,w,h,x,y,right,j_get(row,"coils"));}
    let lines=cg_array();
    let fields=drv_first(j_parse(puppy_motor_fields(idx)));
    while fields {
        let key=j_value(drv_first(fields));let val=j_get(row,key);
        if val {cg_push(lines,cg_v(j_value(drv_at(fields,1)),puppy_motor_value(val),j_value(drv_at(fields,2))));}
        fields=drv_next(fields);
    }
    let temperatures=drv_first(j_get(row,"temperatures"));
    while temperatures {
        cg_push(lines,cg_v(m_cat("Peak · ",j_string(temperatures,"id")),puppy_motor_value(j_get(temperatures,"peakC"))," °C"));
        temperatures=drv_next(temperatures);
    }
    let check=drv_first(j_get(row,"checks"));
    while check {
        cg_push(lines,cg_v(j_string(check,"id"),j_string(check,"status"),""));
        check=drv_next(check);
    }
    if idx==3 && j_get(row,"sunStage") {
        let a=j_get(row,"sunStage");let b=j_get(row,"ringStage");
        if j_get(a,"activeLineMarginMm") {cg_push(lines,cg_v("Sun flank margin",puppy_motor_value(j_get(a,"activeLineMarginMm"))," mm"));}
        if j_get(b,"activeLineMarginMm") {cg_push(lines,cg_v("Ring flank margin",puppy_motor_value(j_get(b,"activeLineMarginMm"))," mm"));}
    }
    let list=j_get(row,"issues");let count=cg_j_count(list);
    let level=3;
    while level>0 {
        let issue=drv_first(list);
        while issue {
            if drv_severity(j_string(issue,"status"))==level {
                let key=j_string(issue,"field");let reason=j_string(issue,"reason");
                let text=m_cat(key,m_cat("  ·  ",reason));
                if m_eq(key,"continuousNm") && level==2 {text="RMS demand exceeds the continuous target";}
                if m_eq(key,"minMm") && level==2 {text="Clearance falls below the required minimum";}
                cg_push(lines,cg_v(text,0,level));
            }
            issue=drv_next(issue);
        }
        level=level-1;
    }
    let total=cg_count(lines);let visible=puppy_limit(1+(h-39-y)/22,1,1000);
    let last=total-visible;if last<0 {last=0;}
    puppy_mrc_scroll=puppy_limit(puppy_mrc_scroll,0,last);
    let line=puppy_mrc_scroll;
    while line<total && line<puppy_mrc_scroll+visible {
        let v=cg_at(lines,line);
        if load64(v+8) {puppy_motor_metric(rgb,w,h,x,y,right,load64(v),load64(v+8),load64(v+16));}
        else if load64(v+16)==1 {puppy_ui_text_rgb(rgb,w,h,x,y,load64(v),right,puppy_toolbar_font,156,179,187);}
        else {puppy_ui_text_rgb(rgb,w,h,x,y,load64(v),right,puppy_toolbar_font,249,167,111);}
        y=y+22;line=line+1;
    }
    puppy_ui_rect(rgb,w,h,0,h-28,w,28,29,43,48);
    let footer="Design screening only    ·    Choose a study to inspect its results";
    if count || last {
        footer=m_cat(m_int(count)," findings");if count==1 {footer="1 finding";}
        if last {footer=m_cat(footer,m_cat("    ·    Scroll to review    ·    ",m_cat(m_int(line),m_cat(" / ",m_int(total)))));}
        footer=m_cat(footer,"    ·    Copy JSON for details");
    }
    puppy_ui_tinted_text(rgb,w,h,15,h-9,footer,w-12,puppy_toolbar_font,195);
    return 1;
}
fn puppy_motor_click(project,x,y,w,h) {
    if y>=46 && y<78 && x>=w-299 && x<w-205 && puppy_motor_last {
        let n=cg_j_count(j_get(j_parse(puppy_motor_last+24),"variants"));
        if n {
            puppy_motor_variant=(puppy_motor_variant+1)%(n+1);
            puppy_mrc_scroll=0;puppy_mrc_dirty=1;
        }
        return 1;
    }
    if y>=46 && y<78 && x>=w-197 && x<w-12 {
        if x<w-117 {return puppy_motor_refresh(project,0);}
        if puppy_motor_last {gui_clipboard_copy(puppy_motor_last+24);return puppy_title(project,"Copied motor analysis");}
    }
    if x<puppy_motor_split(w) && y>=130 && y<h-28 && puppy_motor_last {
        let base=j_parse(puppy_motor_last+24);
        let k=(y-130)/puppy_motor_height(h,base);
        if k<9 || (k<=10 && puppy_motor_row(base,k)) {
            puppy_mrc_sel_idx=k;puppy_mrc_scroll=0;puppy_mrc_dirty=1;
        }
    }
    return 1;
}
