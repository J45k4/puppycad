// Shared single-line text-field helpers: UTF-8 and word navigation,
// HarfBuzz-shaped caret measurement and hit-testing, smooth horizontal
// scrolling, caret blink timing, and clipped selection/caret painting.
global puppy_caret_epoch=0;
global puppy_caret_phase=0;

fn puppy_utf8_prev(text,pos) {
    if pos<=0 {return 0;}
    let i=pos-1;
    while i>0 && (load8(text+i)&192)==128 {i=i-1;}
    return i;
}
fn puppy_utf8_next(text,pos,n) {
    if pos>=n {return n;}
    let i=pos+1;
    while i<n && (load8(text+i)&192)==128 {i=i+1;}
    return i;
}
fn puppy_text_is_word(c) {
    return (c>=48 && c<=57) || (c>=65 && c<=90) || (c>=97 && c<=122) || c==95 || c>=128;
}
fn puppy_text_word_prev(text,pos) {
    let i=puppy_limit(pos,0,m_len(text));
    let done=0;
    while i>0 && !done {
        let prev=puppy_utf8_prev(text,i);
        if puppy_text_is_word(load8(text+prev)) {done=1;}
        else {i=prev;}
    }
    done=0;
    while i>0 && !done {
        let prev=puppy_utf8_prev(text,i);
        if puppy_text_is_word(load8(text+prev)) {i=prev;}
        else {done=1;}
    }
    return i;
}
fn puppy_text_word_next(text,pos,n) {
    let i=puppy_limit(pos,0,n);
    let done=0;
    while i<n && !done {
        if puppy_text_is_word(load8(text+i)) {done=1;}
        else {i=puppy_utf8_next(text,i,n);}
    }
    done=0;
    while i<n && !done {
        if puppy_text_is_word(load8(text+i)) {i=puppy_utf8_next(text,i,n);}
        else {done=1;}
    }
    return i;
}
fn puppy_text_word_bounds(text,pos,out) {
    let n=m_len(text);
    let i=puppy_limit(pos,0,n);
    if !n {store64(out,0);store64(out+8,0);return 0;}
    if i==n || !puppy_text_is_word(load8(text+i)) {
        if i>0 && puppy_text_is_word(load8(text+puppy_utf8_prev(text,i))) {
            i=puppy_utf8_prev(text,i);
        }
    }
    let want=puppy_text_is_word(load8(text+puppy_limit(i,0,n-1)));
    let start=i;let done=0;
    while start>0 && !done {
        let prev=puppy_utf8_prev(text,start);
        if puppy_text_is_word(load8(text+prev))==want {start=prev;}
        else {done=1;}
    }
    let end=i;done=0;
    while end<n && !done {
        if puppy_text_is_word(load8(text+end))==want {end=puppy_utf8_next(text,end,n);}
        else {done=1;}
    }
    store64(out,start);store64(out+8,end);return 1;
}
fn puppy_text_offset_x(text,offset) {
    let n=m_len(text);
    offset=puppy_limit(offset,0,n);
    if !offset {return 0;}
    let shape=tf_shape(puppy_toolbar_font,text,n,0);
    if !shape {return puppy_toolbar_text_width(m_slice(text,offset));}
    if load64(shape+32)==5 {
        tf_shape_free(shape);
        return puppy_toolbar_text_width(m_slice(text,offset));
    }
    let count=load64(shape);
    let pen=0;let at=0;let found=-1;let bad=0;
    while at<count && found<0 && !bad {
        let first=shape+64+at*48;
        let start=load64(first+8);
        let end=at+1;let width=load64(first+16);
        while end<count && load64(shape+64+end*48+8)==start {
            width=width+load64(shape+64+end*48+16);
            end=end+1;
        }
        let stop=n;
        if end<count {stop=load64(shape+64+end*48+8);}
        if start<0 || stop<start || stop>n || width<0 {bad=1;}
        else if offset<=start {found=pen;}
        else if offset<stop {
            let total_cp=0;let part_cp=0;let k=start;
            while k<stop {
                if k<offset {part_cp=part_cp+1;}
                total_cp=total_cp+1;
                k=puppy_utf8_next(text,k,stop);
            }
            if total_cp>0 {found=pen+width*part_cp/total_cp;}
            else {found=pen;}
        }else {
            pen=pen+width;at=end;
        }
    }
    tf_shape_free(shape);
    if bad {return puppy_toolbar_text_width(m_slice(text,offset));}
    if found<0 {found=pen;}
    return (found+32)/64;
}
fn puppy_text_hit_offset(text,target_x) {
    let n=m_len(text);
    if !n || target_x<=0 {return 0;}
    let shape=tf_shape(puppy_toolbar_font,text,n,0);
    let bad=0;let best=0;let best_dist=target_x;
    if !shape || load64(shape+32)==5 {
        if shape {tf_shape_free(shape);}
        bad=1;
    }else {
        let count=load64(shape);
        let pen=0;let at=0;
        while at<count && !bad {
            let first=shape+64+at*48;
            let start=load64(first+8);
            let end=at+1;let width=load64(first+16);
            while end<count && load64(shape+64+end*48+8)==start {
                width=width+load64(shape+64+end*48+16);
                end=end+1;
            }
            let stop=n;
            if end<count {stop=load64(shape+64+end*48+8);}
            if start<0 || stop<start || stop>n || width<0 {bad=1;}
            else {
                let total_cp=0;let k=start;
                while k<stop {total_cp=total_cp+1;k=puppy_utf8_next(text,k,stop);}
                if total_cp<1 {total_cp=1;}
                let cp=0;k=start;
                while k<stop {
                    k=puppy_utf8_next(text,k,stop);
                    cp=cp+1;
                    let px=(pen+width*cp/total_cp+32)/64;
                    let dist=cg_abs(px-target_x);
                    if dist<=best_dist {best_dist=dist;best=k;}
                }
                pen=pen+width;at=end;
            }
        }
        tf_shape_free(shape);
    }
    if bad {
        best=0;best_dist=target_x;let i=0;
        while i<n {
            let next=puppy_utf8_next(text,i,n);
            let px=puppy_toolbar_text_width(m_slice(text,next));
            let dist=cg_abs(px-target_x);
            if dist<=best_dist {best_dist=dist;best=next;}
            i=next;
        }
    }
    return best;
}
fn puppy_text_scroll_update(text,cursor,avail_w,prev_scroll) {
    let usable=avail_w-2;if usable<1 {usable=1;}
    let total_w=puppy_text_offset_x(text,m_len(text));
    if total_w<=usable {return 0;}
    let caret_x=puppy_text_offset_x(text,cursor);
    let scroll=puppy_limit(prev_scroll,0,total_w-usable);
    if caret_x<scroll {scroll=caret_x;}
    if caret_x>scroll+usable {scroll=caret_x-usable;}
    return puppy_limit(scroll,0,total_w-usable);
}
fn puppy_caret_reset() {
    puppy_caret_epoch=gui_ticks();
    puppy_caret_phase=0;
    return 1;
}
fn puppy_caret_visible() {
    return ((gui_ticks()-puppy_caret_epoch)/530)%2==0;
}
fn puppy_caret_tick() {
    let active_num=puppy_number_text && puppy_number_cursor==puppy_number_anchor;
    let active_search=puppy_search_active && puppy_search_cursor==puppy_search_anchor;
    let active_props=puppy_props_open && puppy_props_hex_focus && puppy_props_hex_cursor==puppy_props_hex_anchor;
    if !active_num && !active_search && !active_props {return 0;}
    let phase=(gui_ticks()-puppy_caret_epoch)/530;
    if phase==puppy_caret_phase {return 0;}
    puppy_caret_phase=phase;
    if (active_num && puppy_rename_mode==1) || active_search {puppy_tree_dirty=1;}
    if active_num && puppy_rename_mode!=1 && !puppy_dim_target_id {puppy_toolbar_dirty=1;}
    return 1;
}
fn puppy_ui_text_field(rgb,w,h,tx,text_right,baseline,caret_top,caret_h,text,cursor,anchor,scroll_px,focused,show_caret) {
    if text_right<=tx {return 0;}
    let n=m_len(text);
    cursor=puppy_limit(cursor,0,n);
    anchor=puppy_limit(anchor,0,n);
    if focused && cursor!=anchor {
        let low=cursor;let high=anchor;
        if high<low {low=anchor;high=cursor;}
        let sx0=puppy_limit(tx-scroll_px+puppy_text_offset_x(text,low),tx,text_right);
        let sx1=puppy_limit(tx-scroll_px+puppy_text_offset_x(text,high),tx,text_right);
        if sx1>sx0 {puppy_ui_rect(rgb,w,h,sx0,caret_top,sx1-sx0,caret_h,54,102,98);}
    }
    puppy_ui_clipped_text(rgb,w,h,tx-scroll_px,baseline,text,tx,text_right,puppy_toolbar_font,238);
    if focused && show_caret && cursor==anchor {
        let cx=puppy_limit(tx-scroll_px+puppy_text_offset_x(text,cursor),tx,text_right-1);
        puppy_ui_rect(rgb,w,h,cx,caret_top,1,caret_h,230,248,240);
    }
    return 1;
}
