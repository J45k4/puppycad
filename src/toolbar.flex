// Native text and hit targets are composed in logical window pixels. The
// toolbar texture is uploaded when its content or window width changes.
import "gui/text/font.flex";
import "text-input.flex";
global puppy_toolbar_font=0;
global puppy_ui_fb=0;
global puppy_ui_fb_cap=0;
global puppy_toolbar_context=0;
global puppy_toolbar_quad=0;
global puppy_toolbar_texture=0;
global puppy_toolbar_width=0;
global puppy_toolbar_dirty=1;
global puppy_status=0;
global puppy_bar_page=0;
global puppy_breadcrumb_assembly_left=0;
global puppy_breadcrumb_assembly_right=0;
global puppy_breadcrumb_part_left=0;
global puppy_breadcrumb_part_right=0;
global puppy_toolbar_hover_id=0;
global puppy_toolbar_hover_cx=0;
global puppy_toolbar_hover_text=0;

fn puppy_toolbar_open() {
    puppy_toolbar_context=tf_context();
    if !puppy_toolbar_context {return gui__fail(tf_error);}
    puppy_toolbar_font=tf_font_open(puppy_toolbar_context,"sans-serif",15,0,0);
    if !puppy_toolbar_font {return gui__fail(tf_error);}
    puppy_toolbar_quad=render_ui_quad(puppy_device);
    puppy_toolbar_texture=render_rgba_texture(puppy_device);
    return puppy_toolbar_quad && puppy_toolbar_texture;
}
fn puppy_bar_rect(rgb,w,x,y,width,height,r,g,b) {
    return puppy_ui_rect(rgb,w,76,x,y,width,height,r,g,b);
}
// Persistent RGBA scratch surface for full-canvas 2D panels. The per-frame
// scratch arena caps a single allocation at 16 MB, which ultrawide / 4K windows exceed.
fn puppy_ui_framebuffer(bytes) {
    if bytes<=0 || bytes>268435456 {return 0;}
    if puppy_ui_fb && bytes<=puppy_ui_fb_cap {return puppy_ui_fb;}
    let cap=(bytes+65535)/65536*65536;
    let next=alloc(cap);
    if next<=0 {return 0;}
    if puppy_ui_fb {syscall(11,puppy_ui_fb,puppy_ui_fb_cap,0,0,0,0);}
    puppy_ui_fb=next;puppy_ui_fb_cap=cap;
    return puppy_ui_fb;
}
fn puppy_ui_framebuffer_free() {
    if puppy_ui_fb {syscall(11,puppy_ui_fb,puppy_ui_fb_cap,0,0,0,0);puppy_ui_fb=0;puppy_ui_fb_cap=0;}
    return 1;
}
fn puppy_ui_rect(rgb,w,h,x,y,width,height,r,g,b) {
    let x0=x;if x0<0 {x0=0;}
    let y0=y;if y0<0 {y0=0;}
    let x1=x+width;if x1>w {x1=w;}
    let y1=y+height;if y1>h {y1=h;}
    if x1<=x0 || y1<=y0 {return 0;}
    let px32=(r&255)|((g&255)<<8)|((b&255)<<16)|(255<<24);
    let px64=px32|(px32<<32);
    let row=y0;
    while row<y1 {
        let p=rgb+(row*w+x0)*4;
        let end=rgb+(row*w+x1)*4;
        let end8=end-7;
        while p<end8 {store64(p,px64);p=p+8;}
        if p<end {store8(p,r);store8(p+1,g);store8(p+2,b);store8(p+3,255);}
        row=row+1;
    }
    return 0;
}
fn puppy_ui_font_text_width(font,text) {
    if !font || !text {return 0;}
    let shape=tf_shape(font,text,m_len(text),0);
    if !shape {return 0;}
    let width=0;let i=0;
    while i<load64(shape) {width=width+load64(shape+64+i*48+16);i=i+1;}
    tf_shape_free(shape);
    return (width+63)/64;
}
fn puppy_toolbar_text_width(text) {
    return puppy_ui_font_text_width(puppy_toolbar_font,text);
}
fn puppy_bar_text(rgb,w,x,baseline,text,right) {
    return puppy_ui_text(rgb,w,76,x,baseline,text,right);
}
fn puppy_ui_text(rgb,w,h,x,baseline,text,right) {
    return puppy_ui_font_text(rgb,w,h,x,baseline,text,right,puppy_toolbar_font);
}
fn puppy_ui_text_rgb(rgb,w,h,x,baseline,text,right,font,r,g,b) {
    return puppy_ui_clipped_text_rgb(rgb,w,h,x,baseline,text,x,right,font,r,g,b);
}
fn puppy_ui_font_text(rgb,w,h,x,baseline,text,right,font) {
    return puppy_ui_tinted_text(rgb,w,h,x,baseline,text,right,font,236);
}
fn puppy_ui_tinted_text(rgb,w,h,x,baseline,text,right,font,tone) {
    return puppy_ui_clipped_text(rgb,w,h,x,baseline,text,x,right,font,tone);
}
fn puppy_ui_clipped_text(rgb,w,h,x,baseline,text,clip_left,clip_right,font,tone) {
    return puppy_ui_clipped_text_rgb(rgb,w,h,x,baseline,text,clip_left,clip_right,font,tone,tone,tone);
}
fn puppy_ui_clipped_text_rgb(rgb,w,h,x,baseline,text,clip_left,clip_right,font,r,g,b) {
    if !font || !text {return 0;}
    let shape=tf_shape(font,text,m_len(text),0);
    if !shape {return 0;}
    let i=0;let pen=x*64;
    while i<load64(shape) && pen/64<clip_right+16 {
        let glyph=shape+64+i*48;let slot=tf_glyph_bitmap(font,load64(glyph));
        if slot {
            let bitmap=slot+152;let cols=bytes_load32(bitmap+4);let rows=bytes_load32(bitmap);
            let left=(pen+load64(glyph+32))/64+tf_i32(slot+192);
            let top=baseline-load64(glyph+40)/64-tf_i32(slot+196);let dy=0;
            while dy<rows && load8(bitmap+26)==2 {
                let dx=0;while dx<cols {
                    let px=left+dx;let py=top+dy;
                    if px>=0 && px>=clip_left && px<w && px<clip_right && py>=0 && py<h {
                        let alpha=load8(load64(bitmap+16)+dy*tf_i32(bitmap+8)+dx);
                        let dst=rgb+(py*w+px)*4;
                        store8(dst,(load8(dst)*(255-alpha)+r*alpha)/255);
                        store8(dst+1,(load8(dst+1)*(255-alpha)+g*alpha)/255);
                        store8(dst+2,(load8(dst+2)*(255-alpha)+b*alpha)/255);
                    }
                    dx=dx+1;
                }
                dy=dy+1;
            }
        }
        pen=pen+load64(glyph+16);i=i+1;
    }
    tf_shape_free(shape);return 1;
}
fn puppy_bar_button(rgb,w,x,width,label) {
    puppy_bar_rect(rgb,w,x,42,width,26,48,68,70);
    return puppy_bar_text(rgb,w,x+8,60,label,x+width);
}
fn puppy_bar_pill(rgb,w,x,width,active,hover_id,label,pad_x) {
    let br=44;let bg=64;let bb=68;
    if active {puppy_bar_rect(rgb,w,x,42,width,26,118,196,166);br=42;bg=74;bb=68;}
    else if puppy_toolbar_hover_id==hover_id {br=56;bg=80;bb=84;}
    puppy_bar_rect(rgb,w,x+1,43,width-2,24,br,bg,bb);
    return puppy_bar_text(rgb,w,x+pad_x,60,label,x+width-4);
}
// Blend 16×16 masks into the toolbar texture. The marks . + # encode white coverage,
// while B/b encode Onshape-style sky-blue anchor rings and o encodes a dark hollow center.
fn puppy_bar_icon(rgb,w,x,y,mask,tone,mirror) {
    // Icon rows use cg_push. An interrupted or incomplete mask has no
    // pixels for the missing rows, so never dereference them.
    if cg_count(mask)<16 {return 0;}
    let row=0;while row<16 {
        let line=cg_at(mask,row);let col=0;while col<16 && x+col<w {
            let sample=col;if mirror {sample=15-col;}
            let mark=load8(line+sample);
            if x+col>=0 {
                let pixel=rgb+((y+row)*w+x+col)*4;
                if mark==66 {
                    store8(pixel,88);store8(pixel+1,176);store8(pixel+2,255);
                }else if mark==98 {
                    store8(pixel,(load8(pixel)+88*2)/3);
                    store8(pixel+1,(load8(pixel+1)+176*2)/3);
                    store8(pixel+2,(load8(pixel+2)+255*2)/3);
                }else if mark==111 {
                    store8(pixel,30);store8(pixel+1,44);store8(pixel+2,48);
                }else {
                    let coverage=0;
                    if mark==46 {coverage=1;}else if mark==43 {coverage=2;}else if mark==35 {coverage=3;}
                    if coverage {
                        let channel=0;while channel<3 {
                            store8(pixel+channel,(load8(pixel+channel)*(3-coverage)+tone*coverage)/3);
                            channel=channel+1;
                        }
                    }
                }
            }
            col=col+1;
        }
        row=row+1;
    }
}
fn puppy_bar_history(rgb,w,x,width,redo) {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"      +.        ");
    cg_push(mask,"     ##.        ");
    cg_push(mask,"   .###+..      ");
    cg_push(mask,"  .########+.   ");
    cg_push(mask," +###########.  ");
    cg_push(mask," +############  ");
    cg_push(mask,"  .###########+ ");
    cg_push(mask,"   .###.   .### ");
    cg_push(mask,"     +#.     +# ");
    cg_push(mask,"      +.      # ");
    cg_push(mask,"              . ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    let offset=0;let id=1;if redo {offset=8;id=2;}
    let tone=126;if load64(puppy_history+offset) {tone=236;}
    puppy_bar_icon_bg(rgb,w,x,width,id);
    return puppy_bar_icon(rgb,w,x+(width-16)/2,48,mask,tone,redo);
}
fn puppy_bar_sketch(rgb,w,x,width,label) {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"          +##.  ");
    cg_push(mask,"         +#++#. ");
    cg_push(mask,"        +#+#.+# ");
    cg_push(mask,"       +#. +#+# ");
    cg_push(mask,"      +#.   ##. ");
    cg_push(mask,"     +#.   +#.  ");
    cg_push(mask,"    +#.   +#.   ");
    cg_push(mask,"   +#.   +#.    ");
    cg_push(mask,"  .#.   +#.     ");
    cg_push(mask,"  ++   +#.      ");
    cg_push(mask,"  #. .+#.       ");
    cg_push(mask," .####+.        ");
    cg_push(mask," +#+.           ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    puppy_bar_rect(rgb,w,x,42,width,26,48,68,70);
    puppy_bar_icon(rgb,w,x+5,47,mask,236,0);
    puppy_bar_rect(rgb,w,x+5,62,15,1,143,217,184);
    return puppy_bar_text(rgb,w,x+25,60,label,x+width-4);
}
fn puppy_bar_icon_bg(rgb,w,x,width,id) {
    let r=48;let g=68;let b=70;
    if id && puppy_toolbar_hover_id==id {r=66;g=92;b=96;}
    return puppy_bar_rect(rgb,w,x,42,width,26,r,g,b);
}
fn puppy_bar_row1_icon(rgb,w,x,width,id,mask) {
    let r=45;let g=64;let b=67;
    if id && puppy_toolbar_hover_id==id {r=66;g=92;b=96;}
    puppy_bar_rect(rgb,w,x,6,width,28,r,g,b);
    return puppy_bar_icon(rgb,w,x+(width-16)/2,12,mask,236,0);
}
fn puppy_close_button_left(w) {return w-46;}
fn puppy_close_button_hit(w,x,y) {if puppy_web_mode {return 0;}return w>=58 && x>=w-46 && x<w-12 && y>=6 && y<34;}
fn puppy_icon_close() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"   #+      +#   ");
    cg_push(mask,"   +#+    +#+   ");
    cg_push(mask,"    +#+  +#+    ");
    cg_push(mask,"     +#++#+     ");
    cg_push(mask,"      +##+      ");
    cg_push(mask,"      +##+      ");
    cg_push(mask,"     +#++#+     ");
    cg_push(mask,"    +#+  +#+    ");
    cg_push(mask,"   +#+    +#+   ");
    cg_push(mask,"   #+      +#   ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_bar_close(rgb,w) {
    if puppy_web_mode || w<58 {return 0;}
    let x=puppy_close_button_left(w);
    let r=45;let g=64;let b=67;
    if puppy_toolbar_hover_id==102 {r=116;g=48;b=52;}
    puppy_bar_rect(rgb,w,x,6,34,28,r,g,b);
    return puppy_bar_icon(rgb,w,x+9,12,puppy_icon_close(),236,0);
}
fn puppy_toolbar_finish(rgb,w) {
    puppy_bar_close(rgb,w);
    puppy_ui_upload(puppy_toolbar_texture,rgb,w,76);
    puppy_toolbar_width=w;puppy_toolbar_dirty=0;return 1;
}
fn puppy_bar_icon_only(rgb,w,x,width,id,mask,active) {
    puppy_bar_icon_bg(rgb,w,x,width,id);
    puppy_bar_icon(rgb,w,x+(width-16)/2,47,mask,236,0);
    if active {puppy_bar_rect(rgb,w,x,66,width,2,143,217,184);}
    return 1;
}
fn puppy_bar_chevron(rgb,w,cx,cy,bright) {
    let r=182;let g=202;let b=202;
    if bright {r=236;g=244;b=244;}
    puppy_bar_rect(rgb,w,cx,cy,1,1,r,g,b);puppy_bar_rect(rgb,w,cx+4,cy,1,1,r,g,b);
    puppy_bar_rect(rgb,w,cx+1,cy+1,1,1,r,g,b);puppy_bar_rect(rgb,w,cx+3,cy+1,1,1,r,g,b);
    puppy_bar_rect(rgb,w,cx+2,cy+2,1,1,r,g,b);
}
fn puppy_bar_split_icon(rgb,w,x,icon_id,drop_id,group,mask,active) {
    let ir=48;let ig=68;let ib=70;
    if icon_id && puppy_toolbar_hover_id==icon_id {ir=66;ig=92;ib=96;}
    puppy_bar_rect(rgb,w,x,42,26,26,ir,ig,ib);
    let dr=44;let dg=62;let db=65;
    let open=puppy_tmenu_group==group;
    let dhover=open || (drop_id && puppy_toolbar_hover_id==drop_id);
    if dhover {dr=66;dg=92;db=96;}
    puppy_bar_rect(rgb,w,x+26,42,12,26,dr,dg,db);
    puppy_bar_rect(rgb,w,x+26,46,1,18,68,92,96);
    puppy_bar_icon(rgb,w,x+5,47,mask,236,0);
    puppy_bar_chevron(rgb,w,x+30,54,dhover);
    if active {puppy_bar_rect(rgb,w,x,66,38,2,143,217,184);}
    return 1;
}
fn puppy_icon_save() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"  ###########   ");
    cg_push(mask,"  #  BBB  # ##  ");
    cg_push(mask,"  #  B B  #  #  ");
    cg_push(mask,"  #  BBB  #  #  ");
    cg_push(mask,"  #  #####   #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #  ######  #  ");
    cg_push(mask,"  #  #bbbb#  #  ");
    cg_push(mask,"  #  #bbbb#  #  ");
    cg_push(mask,"  #  #bbbb#  #  ");
    cg_push(mask,"  #  #bbbb#  #  ");
    cg_push(mask,"  ############  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_save_clean() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"  ###########   ");
    cg_push(mask,"  #  ###  # ##  ");
    cg_push(mask,"  #  # #  #  #  ");
    cg_push(mask,"  #  ###  #  #  ");
    cg_push(mask,"  #  #####   #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #  ######  #  ");
    cg_push(mask,"  #  #....#  #  ");
    cg_push(mask,"  #  #....#  #  ");
    cg_push(mask,"  #  #....#  #  ");
    cg_push(mask,"  #  #....#  #  ");
    cg_push(mask,"  ############  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_save_as() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask," #########      ");
    cg_push(mask," # BBB # ##     ");
    cg_push(mask," # B B #  #     ");
    cg_push(mask," # ####   #     ");
    cg_push(mask," #        #     ");
    cg_push(mask," # ###### #  B  ");
    cg_push(mask," # #bbbb# # BBB ");
    cg_push(mask," # #bbbb# #  B  ");
    cg_push(mask," # #bbbb# #     ");
    cg_push(mask," # #bbbb# #     ");
    cg_push(mask," ##########     ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_rename_file() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"          BB    ");
    cg_push(mask,"         B##B   ");
    cg_push(mask,"        B##B    ");
    cg_push(mask,"       B##B     ");
    cg_push(mask,"      B##B      ");
    cg_push(mask,"     B##B       ");
    cg_push(mask,"    B##B        ");
    cg_push(mask,"   B#BB         ");
    cg_push(mask,"   BBB  ######  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_new_file() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"  ########      ");
    cg_push(mask,"  #      ##     ");
    cg_push(mask,"  #      # #    ");
    cg_push(mask,"  #      ###    ");
    cg_push(mask,"  #        #    ");
    cg_push(mask,"  #        # B  ");
    cg_push(mask,"  #        #BBB ");
    cg_push(mask,"  #        # B  ");
    cg_push(mask,"  #        #    ");
    cg_push(mask,"  #        #    ");
    cg_push(mask,"  ##########    ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_bar_save(rgb,w,x,width) {
    let main_w=width-16;let drop_x=x+main_w;let drop_w=16;
    let open=puppy_tmenu_group==7;
    let dhover=open || puppy_toolbar_hover_id==303;
    if puppy_has_unsaved_changes() {
        puppy_bar_icon_bg(rgb,w,x,main_w,3);
        let dr=44;let dg=62;let db=65;
        if dhover {dr=66;dg=92;db=96;}
        puppy_bar_rect(rgb,w,drop_x,42,drop_w,26,dr,dg,db);
        puppy_bar_rect(rgb,w,drop_x,46,1,18,74,98,100);
        puppy_bar_icon(rgb,w,x+(main_w-16)/2,47,puppy_icon_save(),236,0);
        let dx=drop_x-7;let dy=46;
        puppy_bar_rect(rgb,w,dx+1,dy,2,4,255,178,56);
        puppy_bar_rect(rgb,w,dx,dy+1,4,2,255,178,56);
        puppy_bar_chevron(rgb,w,drop_x+6,54,dhover);
        puppy_bar_rect(rgb,w,x,66,width,2,255,178,56);
        return 1;
    }
    let r=40;let g=56;let b=59;
    if puppy_toolbar_hover_id==3 {r=52;g=72;b=75;}
    puppy_bar_rect(rgb,w,x,42,main_w,26,r,g,b);
    let dr=37;let dg=52;let db=55;
    if dhover {dr=58;dg=80;db=84;}
    puppy_bar_rect(rgb,w,drop_x,42,drop_w,26,dr,dg,db);
    puppy_bar_rect(rgb,w,drop_x,46,1,18,62,82,86);
    puppy_bar_icon(rgb,w,x+(main_w-16)/2,47,puppy_icon_save_clean(),126,0);
    puppy_bar_chevron(rgb,w,drop_x+6,54,dhover);
    return 1;
}
fn puppy_icon_fit() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"  ####    ####  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"                ");
    cg_push(mask,"      BBBB      ");
    cg_push(mask,"      BooB      ");
    cg_push(mask,"      BooB      ");
    cg_push(mask,"      BBBB      ");
    cg_push(mask,"                ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  ####    ####  ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_collision() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"       BB       ");
    cg_push(mask,"       BB       ");
    cg_push(mask,"  #### BB ####  ");
    cg_push(mask,"  #++# BB #++#  ");
    cg_push(mask,"  #++# BB #++#  ");
    cg_push(mask,"  #++# BB #++#  ");
    cg_push(mask,"  #++# BB #++#  ");
    cg_push(mask,"  #++# BB #++#  ");
    cg_push(mask,"  #++# BB #++#  ");
    cg_push(mask,"  #++# BB #++#  ");
    cg_push(mask,"  #### BB ####  ");
    cg_push(mask,"       BB       ");
    cg_push(mask,"       BB       ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_mate_fasten() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"   ##++++++##   ");
    cg_push(mask,"  #++++++++++#  ");
    cg_push(mask,"  ###++++++###  ");
    cg_push(mask,"  #  ######  #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  ###      ###  ");
    cg_push(mask,"  #bb#    #bb#  ");
    cg_push(mask,"  #bb#    #bb#  ");
    cg_push(mask,"  #bbb####bbb#  ");
    cg_push(mask,"  #bbbbbbbbbb#  ");
    cg_push(mask,"  #bbbbbbbbbb#  ");
    cg_push(mask,"   ##bbbbbb##   ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_mate_revolute() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"    #++++++#    ");
    cg_push(mask,"    #++++++#    ");
    cg_push(mask,"    ########    ");
    cg_push(mask,"    #      #    ");
    cg_push(mask,"  BB#      #BB  ");
    cg_push(mask," B  #      #  B ");
    cg_push(mask," B  # B  B #  B ");
    cg_push(mask," BB #BB  BB# BB ");
    cg_push(mask,"  BBBB    BBBB  ");
    cg_push(mask,"    # B  B #    ");
    cg_push(mask,"    #      #    ");
    cg_push(mask,"    #      #    ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_mate_slider() {
    let mask=cg_array();
    cg_push(mask,"       BB       ");
    cg_push(mask,"      BBBB      ");
    cg_push(mask,"     B BB B     ");
    cg_push(mask,"     # BB #     ");
    cg_push(mask," B  #++BB++#  B ");
    cg_push(mask," B  #++++++#  B ");
    cg_push(mask," B  ########  B ");
    cg_push(mask," B  #      #  B ");
    cg_push(mask," B  #      #  B ");
    cg_push(mask," B  #      #  B ");
    cg_push(mask," B  #      #  B ");
    cg_push(mask," B  #      #  B ");
    cg_push(mask," B  #      #  B ");
    cg_push(mask,"     #    #     ");
    cg_push(mask,"      ####      ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_new_sketch() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"   B       +##. ");
    cg_push(mask,"   B      +#++#.");
    cg_push(mask," BBBBB   +#+#.+#");
    cg_push(mask,"   B    +#. +#+#");
    cg_push(mask,"   B   +#.   ##.");
    cg_push(mask,"      +#.   +#. ");
    cg_push(mask,"     +#.   +#.  ");
    cg_push(mask,"    +#.   +#.   ");
    cg_push(mask,"   .#.   +#.    ");
    cg_push(mask,"   ++   +#.     ");
    cg_push(mask,"   #. .+#.      ");
    cg_push(mask,"  .####+.       ");
    cg_push(mask,"  +#+.          ");
    cg_push(mask,"  BBBBBBBBBBBB  ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_edit_sketch() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"          +##.  ");
    cg_push(mask,"         +#++#. ");
    cg_push(mask,"        +#+#.+# ");
    cg_push(mask,"       +#. +#+# ");
    cg_push(mask,"      +#.   ##. ");
    cg_push(mask,"     +#.   +#.  ");
    cg_push(mask,"    +#.   +#.   ");
    cg_push(mask,"   +#.   +#.    ");
    cg_push(mask,"  .#.   +#.     ");
    cg_push(mask,"  ++   +#.      ");
    cg_push(mask,"  #. .+#.       ");
    cg_push(mask," .####+.        ");
    cg_push(mask," +#+.           ");
    cg_push(mask,"  BBBBBBBBBBBB  ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_loft() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"     BBBBBB     ");
    cg_push(mask,"    BooooooB    ");
    cg_push(mask,"     BBBBBB     ");
    cg_push(mask,"    #      #    ");
    cg_push(mask,"    #  ++  #    ");
    cg_push(mask,"   #   ++   #   ");
    cg_push(mask,"   #  ++++  #   ");
    cg_push(mask,"  #   ++++   #  ");
    cg_push(mask,"  #  ++++++  #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  BBBBBBBBBBBB  ");
    cg_push(mask," BooooooooooooB ");
    cg_push(mask,"  BBBBBBBBBBBB  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_history() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"   ##      ##   ");
    cg_push(mask,"  #    B     #  ");
    cg_push(mask," #     B      # ");
    cg_push(mask," #     B      # ");
    cg_push(mask,"#      B       #");
    cg_push(mask,"#      B       #");
    cg_push(mask,"#      BBBBB   #");
    cg_push(mask,"#              #");
    cg_push(mask," #            # ");
    cg_push(mask," #            # ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"   ##      ##   ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_minus() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"   ##########   ");
    cg_push(mask,"   ##########   ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_plus() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"   ##########   ");
    cg_push(mask,"   ##########   ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_set_value() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"  ############  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #  #  #  B #  ");
    cg_push(mask,"  # ###### B #  ");
    cg_push(mask,"  #  #  #  B #  ");
    cg_push(mask,"  #  #  #  B #  ");
    cg_push(mask,"  # ###### B #  ");
    cg_push(mask,"  #  #  #  B #  ");
    cg_push(mask,"  #        B #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  ############  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_export() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"       BB       ");
    cg_push(mask,"      BBBB      ");
    cg_push(mask,"     BB  BB     ");
    cg_push(mask,"       BB       ");
    cg_push(mask,"       BB       ");
    cg_push(mask,"       BB       ");
    cg_push(mask,"  ##   BB   ##  ");
    cg_push(mask,"  #    BB    #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  ############  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_step() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"          BBBB  ");
    cg_push(mask,"            BB  ");
    cg_push(mask,"     ##    B B  ");
    cg_push(mask,"   ##++## B  B  ");
    cg_push(mask,"  #++++++#      ");
    cg_push(mask,"  ###++###      ");
    cg_push(mask,"  #..##bb#      ");
    cg_push(mask,"  #..#bbb#      ");
    cg_push(mask,"  #..#bbb#      ");
    cg_push(mask,"  #..#bbb#      ");
    cg_push(mask,"   ###bb##      ");
    cg_push(mask,"     ###        ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_objects() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"    ######      ");
    cg_push(mask,"   #      #     ");
    cg_push(mask,"  #   BB   #    ");
    cg_push(mask,"  #  B  B  #    ");
    cg_push(mask,"  #   BB   #    ");
    cg_push(mask,"   #      #     ");
    cg_push(mask,"    ######      ");
    cg_push(mask,"         ##     ");
    cg_push(mask,"          ##    ");
    cg_push(mask,"           ##   ");
    cg_push(mask,"            ##  ");
    cg_push(mask,"             #  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_new_part() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"            B   ");
    cg_push(mask,"     ##    BBB  ");
    cg_push(mask,"   ##++##   B   ");
    cg_push(mask,"  #++++++#      ");
    cg_push(mask,"  ###++###      ");
    cg_push(mask,"  #..##bb#      ");
    cg_push(mask,"  #..#bbb#      ");
    cg_push(mask,"  #..#bbb#      ");
    cg_push(mask,"  #..#bbb#      ");
    cg_push(mask,"  #..#bbb#      ");
    cg_push(mask,"   ###bb##      ");
    cg_push(mask,"     ###        ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_new_assembly() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"            B   ");
    cg_push(mask,"   ####    BBB  ");
    cg_push(mask,"   #++#     B   ");
    cg_push(mask,"   #++#         ");
    cg_push(mask,"   ######       ");
    cg_push(mask,"      #bb#      ");
    cg_push(mask,"      #bb#      ");
    cg_push(mask,"   ######       ");
    cg_push(mask,"   #++#         ");
    cg_push(mask,"   #++#         ");
    cg_push(mask,"   ####         ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_next_item() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"        BB      ");
    cg_push(mask,"         BB     ");
    cg_push(mask,"  BBBBBBBBBB    ");
    cg_push(mask,"         BB     ");
    cg_push(mask,"        BB      ");
    cg_push(mask,"                ");
    cg_push(mask,"      ##        ");
    cg_push(mask,"     ##         ");
    cg_push(mask,"    ##########  ");
    cg_push(mask,"     ##         ");
    cg_push(mask,"      ##        ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_select() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"   #            ");
    cg_push(mask,"   ##           ");
    cg_push(mask,"   #+#          ");
    cg_push(mask,"   #++#         ");
    cg_push(mask,"   #+++#        ");
    cg_push(mask,"   #++++#       ");
    cg_push(mask,"   #+++++#      ");
    cg_push(mask,"   #++++++#     ");
    cg_push(mask,"   #+++++++#    ");
    cg_push(mask,"   #++++####    ");
    cg_push(mask,"   #+++#        ");
    cg_push(mask,"   #+# +#       ");
    cg_push(mask,"   ##   +#      ");
    cg_push(mask,"         #      ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_line() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"            BBB ");
    cg_push(mask,"           #BoB ");
    cg_push(mask,"          # BBB ");
    cg_push(mask,"         #      ");
    cg_push(mask,"        #       ");
    cg_push(mask,"       #        ");
    cg_push(mask,"      #         ");
    cg_push(mask,"     #          ");
    cg_push(mask,"    #           ");
    cg_push(mask,"   #            ");
    cg_push(mask,"  #             ");
    cg_push(mask," BBB            ");
    cg_push(mask," BoB            ");
    cg_push(mask," BBB            ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_rect() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"            BBB ");
    cg_push(mask,"  ##########BoB ");
    cg_push(mask,"  #         BBB ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask," BBB##########  ");
    cg_push(mask," BoB            ");
    cg_push(mask," BBB            ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_center_rect() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"            BBB ");
    cg_push(mask,"  ##########BoB ");
    cg_push(mask,"  #         BBB ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #   BBB    #  ");
    cg_push(mask,"  #   BoB    #  ");
    cg_push(mask,"  #   BBB    #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"  ############  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_3pt_rect() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"        BBB     ");
    cg_push(mask,"       #BoB#    ");
    cg_push(mask,"      # BBB #   ");
    cg_push(mask,"     #       #  ");
    cg_push(mask,"    #         # ");
    cg_push(mask,"   #          # ");
    cg_push(mask,"  #         BBB ");
    cg_push(mask,"  #         BoB ");
    cg_push(mask,"  #        #BBB ");
    cg_push(mask,"   #      #     ");
    cg_push(mask,"    #    #      ");
    cg_push(mask,"     BBB#       ");
    cg_push(mask,"     BoB        ");
    cg_push(mask,"     BBB        ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_3pt_center_rect() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"        ###     ");
    cg_push(mask,"       #   #    ");
    cg_push(mask,"      #     #   ");
    cg_push(mask,"     #    BBB   ");
    cg_push(mask,"    #     BoB   ");
    cg_push(mask,"   #  BBB BBB   ");
    cg_push(mask,"  #   BoB   #   ");
    cg_push(mask,"  #   BBB  #    ");
    cg_push(mask,"   #      #     ");
    cg_push(mask,"    #    #      ");
    cg_push(mask,"     BBB#       ");
    cg_push(mask,"     BoB        ");
    cg_push(mask,"     BBB        ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_diameter_circle() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"   ##     BBB   ");
    cg_push(mask,"  #       BoB   ");
    cg_push(mask," #       bBBB   ");
    cg_push(mask," #      b    #  ");
    cg_push(mask,"#      b      # ");
    cg_push(mask,"#     b       # ");
    cg_push(mask,"#    b        # ");
    cg_push(mask,"#   b         # ");
    cg_push(mask," BBB         #  ");
    cg_push(mask," BoB         #  ");
    cg_push(mask," BBB        #   ");
    cg_push(mask,"   ##     ##    ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_3pt_circle() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"      BBB       ");
    cg_push(mask,"   ###BoB###    ");
    cg_push(mask,"  #   BBB   #   ");
    cg_push(mask," #           #  ");
    cg_push(mask," #           #  ");
    cg_push(mask,"#             # ");
    cg_push(mask,"#             # ");
    cg_push(mask,"#             # ");
    cg_push(mask,"#             # ");
    cg_push(mask," BBB       BBB  ");
    cg_push(mask," BoB       BoB  ");
    cg_push(mask," BBB       BBB  ");
    cg_push(mask,"   ##     ##    ");
    cg_push(mask,"     #####      ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_ellipse() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"      BBB       ");
    cg_push(mask,"   ###BoB###    ");
    cg_push(mask,"  #   BBB   #   ");
    cg_push(mask," #           #  ");
    cg_push(mask,"#     BBB   BBB ");
    cg_push(mask,"#     BoB   BoB ");
    cg_push(mask,"#     BBB   BBB ");
    cg_push(mask," #           #  ");
    cg_push(mask,"  #         #   ");
    cg_push(mask,"   #########    ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_tangent_arc() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"           BBB  ");
    cg_push(mask,"          #BoB  ");
    cg_push(mask,"         # BBB  ");
    cg_push(mask,"        #       ");
    cg_push(mask,"       #        ");
    cg_push(mask,"      #         ");
    cg_push(mask,"     #          ");
    cg_push(mask,"    BBB         ");
    cg_push(mask,"   #BoB         ");
    cg_push(mask,"  # BBB         ");
    cg_push(mask,"  #             ");
    cg_push(mask,"  #             ");
    cg_push(mask,"  #             ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_slot() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"    ########    ");
    cg_push(mask,"   #        #   ");
    cg_push(mask,"  #          #  ");
    cg_push(mask," #  BBB  BBB  # ");
    cg_push(mask," #  BoB  BoB  # ");
    cg_push(mask," #  BBB  BBB  # ");
    cg_push(mask,"  #          #  ");
    cg_push(mask,"   #        #   ");
    cg_push(mask,"    ########    ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_control_spline() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"  BBB       BBB ");
    cg_push(mask,"  BoB b b b BoB ");
    cg_push(mask,"  BBB      #BBB ");
    cg_push(mask,"  b       #     ");
    cg_push(mask,"         #      ");
    cg_push(mask,"  b     #       ");
    cg_push(mask,"       #        ");
    cg_push(mask,"  b   #         ");
    cg_push(mask,"     #          ");
    cg_push(mask,"  b #           ");
    cg_push(mask,"   #            ");
    cg_push(mask," BBB            ");
    cg_push(mask," BoB            ");
    cg_push(mask," BBB            ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_periodic_spline() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"      BBB       ");
    cg_push(mask,"    ##BoB##     ");
    cg_push(mask,"   #  BBB  #    ");
    cg_push(mask,"  #         #   ");
    cg_push(mask,"  #         #   ");
    cg_push(mask,"   #       #    ");
    cg_push(mask,"   #       #    ");
    cg_push(mask,"  #         #   ");
    cg_push(mask," BBB       BBB  ");
    cg_push(mask," BoB       BoB  ");
    cg_push(mask," BBB       BBB  ");
    cg_push(mask,"   ##     ##    ");
    cg_push(mask,"     #####      ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_datum_point() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"       B        ");
    cg_push(mask,"       B        ");
    cg_push(mask,"       B        ");
    cg_push(mask,"     BBBBB      ");
    cg_push(mask,"     BoooB      ");
    cg_push(mask,"  BBBBoooBBBB   ");
    cg_push(mask,"     BoooB      ");
    cg_push(mask,"     BBBBB      ");
    cg_push(mask,"       B        ");
    cg_push(mask,"       B        ");
    cg_push(mask,"       B        ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_for_tool(tool) {
    if tool==0 {return puppy_icon_rect();}
    if tool==10 {return puppy_icon_center_rect();}
    if tool==11 {return puppy_icon_3pt_rect();}
    if tool==12 {return puppy_icon_3pt_center_rect();}
    if tool==1 {return puppy_icon_circle();}
    if tool==9 {return puppy_icon_diameter_circle();}
    if tool==8 {return puppy_icon_3pt_circle();}
    if tool==7 {return puppy_icon_ellipse();}
    if tool==3 {return puppy_icon_arc();}
    if tool==-4 {return puppy_icon_tangent_arc();}
    if tool==13 {return puppy_icon_polygon();}
    if tool==14 {return puppy_icon_slot();}
    if tool==4 {return puppy_icon_spline();}
    if tool==5 {return puppy_icon_control_spline();}
    if tool==6 {return puppy_icon_periodic_spline();}
    if tool==-1 {return puppy_icon_point();}
    if tool==-2 {return puppy_icon_datum_point();}
    return puppy_icon_rect();
}
fn puppy_label_for_tool(tool) {
    if tool==0 {return "Corner rectangle (R)";}
    if tool==10 {return "Center rectangle (Shift+R)";}
    if tool==11 {return "3-point rectangle (T)";}
    if tool==12 {return "3-point center rectangle (Shift+T)";}
    if tool==1 {return "Center circle (C)";}
    if tool==9 {return "Diameter circle (Shift+D)";}
    if tool==8 {return "3-point circle (Shift+C)";}
    if tool==7 {return "Ellipse (Shift+E)";}
    if tool==3 {return "3-point arc (A)";}
    if tool==-4 {return "Tangent arc (Shift+J)";}
    if tool==13 {return "Polygon (Shift+G)";}
    if tool==14 {return "Slot (Shift+S)";}
    if tool==4 {return "Fit spline (S)";}
    if tool==5 {return "Control spline (B)";}
    if tool==6 {return "Periodic spline (K)";}
    if tool==-1 {return "Point (.)";}
    if tool==-2 {return "Construction point (Shift+.)";}
    return "Corner rectangle (R)";
}
fn puppy_icon_circle() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"   ##     BBB   ");
    cg_push(mask,"  #       BoB   ");
    cg_push(mask," #        BBB   ");
    cg_push(mask," #           #  ");
    cg_push(mask,"#     BBB     # ");
    cg_push(mask,"#     BoB     # ");
    cg_push(mask,"#     BBB     # ");
    cg_push(mask,"#             # ");
    cg_push(mask," #           #  ");
    cg_push(mask," #           #  ");
    cg_push(mask,"  #         #   ");
    cg_push(mask,"   ##     ##    ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_arc() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"      BBB       ");
    cg_push(mask,"    ##BoB##     ");
    cg_push(mask,"   #  BBB  #    ");
    cg_push(mask,"  #         #   ");
    cg_push(mask,"  #    #    #   ");
    cg_push(mask,"  #   ###   #   ");
    cg_push(mask,"  #    #    #   ");
    cg_push(mask,"  #         #   ");
    cg_push(mask," BBB       BBB  ");
    cg_push(mask," BoB       BoB  ");
    cg_push(mask," BBB       BBB  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_polygon() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"     ##  ##     ");
    cg_push(mask,"   ##     BBB   ");
    cg_push(mask,"  #   bbb BoB   ");
    cg_push(mask,"  #  b   bBBB   ");
    cg_push(mask,"  # b BBB b #   ");
    cg_push(mask,"  # b BoB b #   ");
    cg_push(mask,"  # b BBB b #   ");
    cg_push(mask,"   # b   b #    ");
    cg_push(mask,"   #  bbb  #    ");
    cg_push(mask,"    #     #     ");
    cg_push(mask,"    #     #     ");
    cg_push(mask,"    #######     ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_spline() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"            BBB ");
    cg_push(mask,"            BoB ");
    cg_push(mask,"           #BBB ");
    cg_push(mask,"           #    ");
    cg_push(mask,"          #     ");
    cg_push(mask,"         #      ");
    cg_push(mask,"      BBB       ");
    cg_push(mask,"      BoB       ");
    cg_push(mask,"     #BBB       ");
    cg_push(mask,"    #           ");
    cg_push(mask,"   #            ");
    cg_push(mask," BBB            ");
    cg_push(mask," BoB            ");
    cg_push(mask," BBB            ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_point() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"     BBBBBB     ");
    cg_push(mask,"    BBooooBB    ");
    cg_push(mask,"    BooooooB    ");
    cg_push(mask,"    BooooooB    ");
    cg_push(mask,"    BBooooBB    ");
    cg_push(mask,"     BBBBBB     ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_profile() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"  ############  ");
    cg_push(mask,"  #bbbbbbbbbb#  ");
    cg_push(mask,"  #bbbbbbbbbb#  ");
    cg_push(mask,"  #bbbbbbbbbb#  ");
    cg_push(mask,"  #bbbbbbbbbb#  ");
    cg_push(mask,"  #bbbb#######  ");
    cg_push(mask,"  #bbbb#        ");
    cg_push(mask,"  #bbbb#        ");
    cg_push(mask,"  #bbbb#        ");
    cg_push(mask,"  #bbbb#        ");
    cg_push(mask,"  #bbbb#        ");
    cg_push(mask,"  #bbbb#        ");
    cg_push(mask,"  ######        ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_dimensions() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask," #            # ");
    cg_push(mask," #            # ");
    cg_push(mask," #  #      #  # ");
    cg_push(mask," # ##      ## # ");
    cg_push(mask," ############## ");
    cg_push(mask," # ##      ## # ");
    cg_push(mask," #  #      #  # ");
    cg_push(mask," #            # ");
    cg_push(mask," #            # ");
    cg_push(mask,"                ");
    cg_push(mask,"    BBBBBBBB    ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_solid() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"     ##++##     ");
    cg_push(mask,"   ##++++++##   ");
    cg_push(mask,"  #++++++++++#  ");
    cg_push(mask,"  ###++++++###  ");
    cg_push(mask,"  #..##++##bb#  ");
    cg_push(mask,"  #....##bbbb#  ");
    cg_push(mask,"  #....#bbbbb#  ");
    cg_push(mask,"  #....#bbbbb#  ");
    cg_push(mask,"  #....#bbbbb#  ");
    cg_push(mask,"   ##..#bbb##   ");
    cg_push(mask,"     ###b##     ");
    cg_push(mask,"       ##       ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_icon_patterns() {
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"  ####    ####  ");
    cg_push(mask,"  #bb#    #bb#  ");
    cg_push(mask,"  #bb#    #bb#  ");
    cg_push(mask,"  ####    ####  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"  ####    ####  ");
    cg_push(mask,"  #bb#    #bb#  ");
    cg_push(mask,"  #bb#    #bb#  ");
    cg_push(mask,"  ####    ####  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    return mask;
}
fn puppy_bar_select(rgb,w,x,width,label) {
    puppy_bar_rect(rgb,w,x,42,width,26,48,68,70);
    puppy_bar_icon(rgb,w,x+4,47,puppy_icon_select(),236,0);
    return puppy_bar_text(rgb,w,x+23,60,label,x+width-4);
}
fn puppy_bar_extrude(rgb,w,x,width,label) {
    let fill=cg_array();
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"        ####    ");
    cg_push(fill,"       .        ");
    cg_push(fill,"       . ++++   ");
    cg_push(fill,"       . ++++   ");
    cg_push(fill,"       . ++++   ");
    cg_push(fill,"         ++++   ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask," ##########     ");
    cg_push(mask," ##        #    ");
    cg_push(mask," # #        #   ");
    cg_push(mask," #  ##########  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask," #  # ###### #  ");
    cg_push(mask," #  # ##    ##  ");
    cg_push(mask," #  # # ######  ");
    cg_push(mask," #  # # #    #  ");
    cg_push(mask," #  # # #    #  ");
    cg_push(mask,"  # # # #    #  ");
    cg_push(mask,"   ##  ##    #  ");
    cg_push(mask,"    ##########  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    puppy_bar_rect(rgb,w,x,42,width,26,48,68,70);
    puppy_bar_icon(rgb,w,x+4,47,fill,190,0);
    puppy_bar_icon(rgb,w,x+4,47,mask,236,0);
    return puppy_bar_text(rgb,w,x+22,60,label,x+width-3);
}
fn puppy_bar_extrude_icon(rgb,w,x,width,id) {
    let fill=cg_array();
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"        ####    ");
    cg_push(fill,"       .        ");
    cg_push(fill,"       . ++++   ");
    cg_push(fill,"       . ++++   ");
    cg_push(fill,"       . ++++   ");
    cg_push(fill,"         ++++   ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask," ##########     ");
    cg_push(mask," ##        #    ");
    cg_push(mask," # #        #   ");
    cg_push(mask," #  ##########  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask," #  # ###### #  ");
    cg_push(mask," #  # ##    ##  ");
    cg_push(mask," #  # # ######  ");
    cg_push(mask," #  # # #    #  ");
    cg_push(mask," #  # # #    #  ");
    cg_push(mask,"  # # # #    #  ");
    cg_push(mask,"   ##  ##    #  ");
    cg_push(mask,"    ##########  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    puppy_bar_icon_bg(rgb,w,x,width,id);
    puppy_bar_icon(rgb,w,x+(width-16)/2,47,fill,190,0);
    puppy_bar_icon(rgb,w,x+(width-16)/2,47,mask,236,0);
    return 1;
}
fn puppy_part_step_x(project) {
    let part=cad_project_part(project);let feature=puppy_feature(project);
    let x=354;
    if (pc_nodes(part) && feature) || (pc_legacy_solid_part(part) && !puppy_empty) {x=394;}
    if feature && puppy_line_button(project) {x=x+40;}
    return x+8;
}
fn puppy_toolbar_hover_info(project,w,x,y) {
    if !project {return 0;}
    if !puppy_design_drag_active && !puppy_reader_report && puppy_close_button_hit(w,x,y) {
        return cg_v(102,w-29,"Close window");
    }
    if puppy_number_text || puppy_design_drag_active || puppy_tmenu_group || puppy_patterns || puppy_line_report || puppy_history_rows || puppy_edge_kind || puppy_loft_open
        || puppy_extrusion_open || puppy_revolve_open || puppy_shell_open || (puppy_mating && !puppy_mate_preset) || puppy_step_input
        || puppy_plane_chooser || puppy_support_stage || puppy_sheet_scene || puppy_construction_ids || puppy_reader_report {
        return 0;
    }
    if puppy_workspace_toolbar_compact(project,w) {return 0;}
    let is_part=!puppy_draft && !cad_project_is_studio(project) && cad_project_part(project);
    if y>=6 && y<34 {
        if is_part {
            let ox=12;if puppy_isolated {ox=108;}
            if !puppy_sketch && !puppy_empty && x>=ox && x<ox+34 {return cg_v(101,ox+17,"Objects & search (T)");}
        }
        return 0;
    }
    if y<42 || y>=68 {return 0;}
    if x>=12 && x<64 {return cg_v(1,38,"Undo (Ctrl+Z)");}
    if x>=70 && x<122 {return cg_v(2,96,"Redo (Ctrl+Y)");}
    if x>=128 && x<164 {
        if puppy_has_unsaved_changes() {return cg_v(3,146,"Save unsaved changes (Ctrl+S)");}
        return cg_v(3,146,"All changes saved (Ctrl+S)");
    }
    if x>=164 && x<180 {return cg_v(303,172,"File options (Save as, Rename, New)");}
    if (puppy_draft || puppy_camera_available()) && x>=w-46 && x<w-12 {return cg_v(4,w-29,"Fit view (Home)");}
    if cad_project_is_studio(project) && !puppy_draft {
        let bom_x=w-192;if j_get(project,"electrical") {bom_x=w-270;}
        if x>=bom_x && x<bom_x+54 {
            return cg_v(49,bom_x+27,"Bill of Materials — parts, hardware & procurement");
        }
        if j_get(project,"electrical") && x>=w-210 && x<w-138 {
            return cg_v(48,w-174,"Circuit — schematic, netlist, components, and ERC");
        }
        return 0;
    }
    if !puppy_draft && !cad_project_is_studio(project) && m_eq(j_string(cad_project_item(project),"type"),"assembly") {
        if x>=194 && x<228 {return cg_v(42,211,"Fastened mate — lock two parts rigidly together");}
        if x>=234 && x<268 {return cg_v(43,251,"Revolute mate — rotate around one shared axis");}
        if x>=274 && x<308 {return cg_v(44,291,"Slider mate — slide along one axis");}
        if w>=940 && !puppy_empty && x>=puppy_product_entry_x(w)-62 && x<puppy_product_entry_x(w)-6 {return cg_v(116,puppy_product_entry_x(w)-34,"Slice part or assembly (Ctrl+Shift+P)");}
        if x>=puppy_product_entry_x(w) && x<w-368 {return cg_v(115,(puppy_product_entry_x(w)+w-368)/2,"View mode (F5) — try the assembled product");}
        if x>=w-362 && x<w-308 {return cg_v(50,w-335,"Mechanical Rules Check — mount holes, clearances & BVH collisions");}
        if x>=w-302 && x<w-248 {return cg_v(49,w-275,"Bill of Materials — parts, servos, PCBs & hardware");}
        if x>=w-242 && x<w-170 {return cg_v(48,w-206,"Circuit — schematic, netlist, components, and ERC");}
        if x>=w-164 && x<w-92 {return cg_v(47,w-128,"Motion timeline — keyframe & play assembly animations");}
        if x>=w-86 && x<w-52 {
            if puppy_collision_mode {return cg_v(41,w-69,"Collision stop: ON (K)");}
            return cg_v(41,w-69,"Collision stop: OFF (K)");
        }
        let servo=puppy_servo(j_get(cad_project_item(project),"data"));
        if servo && !puppy_mating {
            if x>=324 && x<354 {return cg_v(45,339,"Decrease servo angle (-)");}
            if x>=360 && x<390 {return cg_v(46,375,"Increase servo angle (+)");}
        }
        return 0;
    }
    if is_part {
        let part=cad_project_part(project);let feature=puppy_feature(project);
        if pc_nodes(part) && x>=194 && x<228 {return cg_v(30,211,"New sketch (Shift+S)");}
        if (pc_nodes(part) || pc_legacy_solid_part(part)) && puppy_draft_sketch(project) && x>=234 && x<268 {
            if puppy_sketch {return cg_v(31,251,"Part workspace (F12)");}
            return cg_v(31,251,"Edit sketch (F12)");
        }
        if !puppy_sketch && !puppy_empty && pc_nodes(part) && x>=274 && x<308 {return cg_v(32,291,"Fillet / Chamfer edges (H / Shift+H)");}
        if pc_nodes(part) && x>=314 && x<348 {return cg_v(33,331,"Loft between sketches (Shift+L)");}
        if ((pc_nodes(part) && feature) || (pc_legacy_solid_part(part) && !puppy_empty)) && x>=354 && x<388 {return cg_v(34,371,"Feature history (F7)");}
        if feature && puppy_line_button(project) && x>=394 && x<428 {return cg_v(35,411,"Dimensions & constraints (F8)");}
        if feature {
            let sx=puppy_part_step_x(project);
            if x>=sx && x<sx+30 {return cg_v(36,sx+15,"Decrease value (-)");}
            if x>=sx+36 && x<sx+66 {return cg_v(37,sx+51,"Increase value (+)");}
            if x>=sx+72 && x<sx+106 {return cg_v(38,sx+89,"Set value (F2)");}
        }
        if w>=920 && !puppy_empty && x>=w-326 && x<w-270 {return cg_v(116,w-298,"Slice part (Ctrl+Shift+P)");}
        if x>=w-264 && x<w-210 {return cg_v(49,w-237,"Bill of Materials — parts, servos, PCBs & hardware");}
        if x>=w-204 && x<w-132 {return cg_v(48,w-168,"Circuit — schematic, netlist, components, and ERC");}
        if !puppy_empty && x>=w-126 && x<w-92 {return cg_v(39,w-109,"Export STL (Ctrl+E)");}
        if !puppy_empty && x>=w-86 && x<w-52 {return cg_v(40,w-69,"Export STEP (Ctrl+Shift+E)");}
        return 0;
    }
    if !puppy_draft || puppy_revolve_axis || puppy_curves_page {return 0;}
    if x>=w-86 && x<w-52 {return cg_v(24,w-69,"Dimension (D)");}
    if x>=194 && x<228 {return cg_v(10,211,"Select (Esc / Shift+P)");}
    if x>=234 && x<268 {return cg_v(11,251,"Line (L)");}
    if x>=274 && x<300 {return cg_v(12,287,puppy_label_for_tool(puppy_rect_tool));}
    if x>=300 && x<312 {return cg_v(112,306,"More rectangle tools");}
    if x>=314 && x<340 {return cg_v(13,327,puppy_label_for_tool(puppy_circle_tool));}
    if x>=340 && x<352 {return cg_v(113,346,"More circle tools");}
    if x>=354 && x<380 {return cg_v(14,367,puppy_label_for_tool(puppy_arc_tool));}
    if x>=380 && x<392 {return cg_v(114,386,"More arc tools");}
    if x>=394 && x<420 {return cg_v(15,407,puppy_label_for_tool(puppy_poly_tool));}
    if x>=420 && x<432 {return cg_v(115,426,"More polygon & slot tools");}
    if x>=434 && x<460 {return cg_v(16,447,puppy_label_for_tool(puppy_spline_tool));}
    if x>=460 && x<472 {return cg_v(116,466,"More spline tools");}
    if x>=474 && x<500 {return cg_v(17,487,puppy_label_for_tool(puppy_point_tool));}
    if x>=500 && x<512 {return cg_v(117,506,"More point tools");}
    if x>=522 && x<556 {return cg_v(18,539,"Extrude (X)");}
    if x>=562 && x<608 {
        if puppy_profile_selected {return cg_v(19,585,m_cat("Profile ",m_cat(m_int(puppy_profile_index)," (P)")));}
        return cg_v(19,585,"Select profile (P)");
    }
    let next_x=614;
    if puppy_line_button(project) {
        if x>=614 && x<648 {return cg_v(20,631,"Dimensions & constraints (F8)");}
        next_x=654;
    }
    if puppy_draft_on_face(project) {
        if x>=614 && x<676 {return cg_v(21,645,m_cat("Operation: ",m_cat(puppy_operation(project)," (O)")));}
        next_x=682;
    }
    if puppy_pending_face_index(project)>=0 {
        if x>=next_x && x<next_x+34 {return cg_v(22,next_x+17,"Toggle solid preview (V)");}
        next_x=next_x+40;
    }
    if w>=860 && x>=next_x && x<next_x+34 {return cg_v(23,next_x+17,"Sketch patterns (F5)");}
    return 0;
}
fn puppy_toolbar_hover_update(project,w,x,y) {
    let info=puppy_toolbar_hover_info(project,w,x,y);
    let id=0;if info {id=load64(info);}
    if !id {
        if puppy_toolbar_hover_text {puppy_drop(puppy_toolbar_hover_text);puppy_toolbar_hover_text=0;}
        puppy_toolbar_hover_cx=0;
    }else {
        puppy_toolbar_hover_cx=load64(info+8);
        let txt=load64(info+16);
        if !puppy_toolbar_hover_text || !m_eq(puppy_toolbar_hover_text+24,txt) {
            if puppy_toolbar_hover_text {puppy_drop(puppy_toolbar_hover_text);}
            puppy_toolbar_hover_text=puppy_snapshot(txt);
        }
    }
    if id==puppy_toolbar_hover_id {return 0;}
    puppy_toolbar_hover_id=id;puppy_toolbar_dirty=1;return 1;
}
fn puppy_draw_fillet_icon(rgb,w,x,y) {
    let fill=cg_array();
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"     +++++      ");
    cg_push(fill,"   +++++++      ");
    cg_push(fill,"  ++++++        ");
    cg_push(fill,"  ++++          ");
    cg_push(fill,"  +++           ");
    cg_push(fill,"  ..            ");
    cg_push(fill,"  ..            ");
    cg_push(fill,"  ..            ");
    cg_push(fill,"  ..            ");
    cg_push(fill,"   .            ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"   ##      #    ");
    cg_push(mask,"  #         #   ");
    cg_push(mask," #      ######  ");
    cg_push(mask," #    ##     #  ");
    cg_push(mask," #   #       #  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask,"  # #        #  ");
    cg_push(mask,"   ##        #  ");
    cg_push(mask,"    ##########  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    puppy_bar_icon(rgb,w,x,y,fill,190,0);
    return puppy_bar_icon(rgb,w,x,y,mask,236,0);
}
fn puppy_draw_chamfer_icon(rgb,w,x,y) {
    let fill=cg_array();
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"     +++++      ");
    cg_push(fill,"    ++++++      ");
    cg_push(fill,"   +++++        ");
    cg_push(fill,"  ++++          ");
    cg_push(fill,"  +++           ");
    cg_push(fill,"  ..            ");
    cg_push(fill,"  ..            ");
    cg_push(fill,"  ..            ");
    cg_push(fill,"  ..            ");
    cg_push(fill,"   .            ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    cg_push(fill,"                ");
    let mask=cg_array();
    cg_push(mask,"                ");
    cg_push(mask,"     ######     ");
    cg_push(mask,"    #      #    ");
    cg_push(mask,"   #        #   ");
    cg_push(mask,"  #     ######  ");
    cg_push(mask," #     #     #  ");
    cg_push(mask," #    #      #  ");
    cg_push(mask," #   #       #  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask," #  #        #  ");
    cg_push(mask,"  # #        #  ");
    cg_push(mask,"   ##        #  ");
    cg_push(mask,"    ##########  ");
    cg_push(mask,"                ");
    cg_push(mask,"                ");
    puppy_bar_icon(rgb,w,x,y,fill,190,0);
    return puppy_bar_icon(rgb,w,x,y,mask,236,0);
}
fn puppy_bar_fillet(rgb,w,x,width,label,active) {
    puppy_bar_rect(rgb,w,x,42,width,26,48,68,70);
    puppy_draw_fillet_icon(rgb,w,x+4,47);
    if active {puppy_bar_rect(rgb,w,x,66,width,2,143,217,184);}
    return puppy_bar_text(rgb,w,x+23,60,label,x+width-3);
}
fn puppy_bar_chamfer(rgb,w,x,width,label,active) {
    puppy_bar_rect(rgb,w,x,42,width,26,48,68,70);
    puppy_draw_chamfer_icon(rgb,w,x+4,47);
    if active {puppy_bar_rect(rgb,w,x,66,width,2,143,217,184);}
    return puppy_bar_text(rgb,w,x+23,60,label,x+width-3);
}
fn puppy_action_bar(rows,rgb,w,click) {
    let count=cg_count(rows);if !count {return 1;}let width=puppy_limit((w-16)/count-8,1,112);
    let x=12;let i=0;
    while i<cg_count(rows) {
        let entry=cg_at(rows,i);
        if rgb {
            let label=load64(entry);
            if m_eq(label,"Fillet") {puppy_bar_fillet(rgb,w,x,width,label,puppy_edge_kind && m_eq(puppy_edge_kind,"fillet"));}
            else if m_eq(label,"Chamfer") {puppy_bar_chamfer(rgb,w,x,width,label,puppy_edge_kind && m_eq(puppy_edge_kind,"chamfer"));}
            else {puppy_bar_button(rgb,w,x,width,label);}
        }
        else if click>=x && click<x+width {return puppy_command(load64(entry+8),load64(entry+16));}
        x=x+width+8;i=i+1;
    }
    return 1;
}
fn puppy_loft_actions() {
    let rows=cg_array();
    puppy_compact_button(rows,"Next sketch",43,0);puppy_compact_button(rows,"Next profile",19,0);
    if puppy_loft_first {
        puppy_compact_button(rows,"Create loft",40,0);puppy_compact_button(rows,"Join loft",40,3);
    }else {puppy_compact_button(rows,"Use profile",40,0);}
    puppy_compact_button(rows,"Cancel",GUI_KEY_ESCAPE,0);return rows;
}
fn puppy_line_button(project) {
    let nodes=pc_nodes(cad_project_part(project));let sketch=puppy_draft_sketch(project);
    if puppy_draft {return !puppy_draft_on_face(project) && sketch && pc_line_entities(nodes,sketch);}
    let row=pc_first(nodes);while row {
        if m_eq(j_string(row,"type"),"sketch") && pc_line_entities(nodes,row) {return 1;}
        row=load64(row+24);
    }
    return 0;
}
fn puppy_bar_breadcrumb(rgb,w,x,right,label,pad) {
    let end=x+puppy_limit(puppy_toolbar_text_width(label)+pad*2,0,right-x);
    if puppy_pointer_x>=x && puppy_pointer_x<end && puppy_pointer_y>=6 && puppy_pointer_y<34 {
        puppy_bar_rect(rgb,w,x,6,end-x,28,45,64,67);
    }else {
        puppy_bar_rect(rgb,w,x,6,end-x,28,37,53,56);
    }
    puppy_bar_text(rgb,w,x+pad,25,label,end-pad);
    puppy_bar_rect(rgb,w,x,29,end-x,1,143,217,184);
    return end;
}
fn puppy_workspace_toolbar_compact(project,w) {
    if w<800 {return 1;}
    let part=cad_project_part(project);if !part {return 0;}
    if puppy_draft && pc_legacy_solid_part(part) {return 1;}
    let assembly=puppy_workspace_parent(project,part);
    if !assembly && !puppy_sketch {return 0;}
    // Use the compact row when the toolbar controls crowd out the ancestor links.
    let path_width=puppy_toolbar_text_width(puppy_workspace_heading(project,1))+4;
    let divider=puppy_toolbar_text_width(" › ");
    if assembly {path_width=path_width+puppy_toolbar_text_width("Assembly")+divider;}
    if puppy_sketch {path_width=path_width+puppy_toolbar_text_width("Part")+divider;}
    let start=12;
    if puppy_isolated {start=start+96;}
    if !puppy_sketch && !puppy_empty {start=start+86;}
    if puppy_draft {start=98;}
    if puppy_active_field(project) {start=start+86;}
    return w-513-start<path_width;
}
fn puppy_toolbar_breadcrumbs(project,rgb,w,x,right) {
    if right<=x {return x;}
    let heading=puppy_workspace_heading(project,0);
    let part=cad_project_part(project);
    let assembly=puppy_workspace_parent(project,part);
    let assembly_label="";let part_label="";
    let divider=" › ";let divider_width=puppy_toolbar_text_width(divider);
    let heading_width=puppy_toolbar_text_width(heading);
    let required=heading_width;let links=0;
    if assembly {
        assembly_label=m_cat("Assembly / ",puppy_design_item_name(assembly,"assembly"));
        required=required+puppy_toolbar_text_width(assembly_label)+divider_width;links=links+1;
    }
    if puppy_sketch && part {
        part_label=m_cat("Part / ",puppy_document_name(project));
        required=required+puppy_toolbar_text_width(part_label)+divider_width;links=links+1;
    }
    if assembly && required>right-x {
        required=required-puppy_toolbar_text_width(assembly_label)+puppy_toolbar_text_width("Assembly");
        assembly_label="Assembly";
    }
    if m_len(part_label) && required>right-x {
        required=required-puppy_toolbar_text_width(part_label)+puppy_toolbar_text_width("Part");
        part_label="Part";
    }
    if required>right-x {
        heading=puppy_workspace_heading(project,1);
        let compact_width=puppy_toolbar_text_width(heading);
        required=required-heading_width+compact_width;heading_width=compact_width;
    }
    let pad=0;if links {pad=puppy_limit((right-x-required-4)/(2*links),0,5);}
    if assembly {
        puppy_breadcrumb_assembly_left=x;
        x=puppy_bar_breadcrumb(rgb,w,x,right,assembly_label,pad);
        puppy_breadcrumb_assembly_right=x;
        puppy_bar_text(rgb,w,x,25,divider,right);x=puppy_limit(x+divider_width,x,right);
    }
    if m_len(part_label) {
        puppy_breadcrumb_part_left=x;
        x=puppy_bar_breadcrumb(rgb,w,x,right,part_label,pad);
        puppy_breadcrumb_part_right=x;
        puppy_bar_text(rgb,w,x,25,divider,right);x=puppy_limit(x+divider_width,x,right);
    }
    let end=x+puppy_limit(heading_width+4,0,right-x);
    puppy_bar_text(rgb,w,x,25,heading,end);
    return end;
}
fn puppy_toolbar_workspace_status(rgb,w,project,label) {
    let x=12;let part=cad_project_part(project);
    if part && (puppy_sketch || puppy_workspace_parent(project,part)) {
        let path_edge=puppy_limit(w-66-puppy_toolbar_text_width(label),w/2,w-54);
        x=puppy_toolbar_breadcrumbs(project,rgb,w,x,path_edge)+8;
    }
    return puppy_bar_text(rgb,w,x,25,label,w-54);
}
fn puppy_toolbar_build(w) {
    puppy_breadcrumb_assembly_right=0;puppy_breadcrumb_part_right=0;
    if puppy_reader_report {
        let rgb=m_take(w*76*4);puppy_reader_bar(rgb,w);puppy_ui_upload(puppy_toolbar_texture,rgb,w,76);
        puppy_toolbar_width=w;puppy_toolbar_dirty=0;return 1;
    }
    let project=puppy_project_ro();
    let part=cad_project_item(project);let feature=puppy_feature(project);
    let rgb=m_take(w*76*4);puppy_bar_rect(rgb,w,0,0,w,76,30,43,47);
    puppy_bar_rect(rgb,w,0,75,w,1,73,96,95);
    if puppy_product_view {puppy_product_bar(rgb,w,0,0);return puppy_toolbar_finish(rgb,w);}
    if puppy_extrusion_open || puppy_revolve_open || puppy_shell_open {
        if puppy_number_text {puppy_number_bar(rgb,w,project,1);}
        else {
            let label="";if puppy_status {label=puppy_status+24;}
            puppy_toolbar_workspace_status(rgb,w,project,label);
            if w<800 {puppy_compact_bar(rgb,w,project,-1);}
            else {puppy_action_bar(puppy_feature_preview_actions(),rgb,w,-1);}
        }
        return puppy_toolbar_finish(rgb,w);
    }
    if puppy_plane_chooser || puppy_assembly_choice_kind {
        if puppy_status {puppy_toolbar_workspace_status(rgb,w,project,puppy_status+24);}
        let actions=0;if puppy_assembly_choice_kind {actions=puppy_assembly_choice_actions();}else {actions=puppy_plane_actions();}
        puppy_action_bar(actions,rgb,w,-1);
        return puppy_toolbar_finish(rgb,w);
    }
    if puppy_support_stage {
        if puppy_status {puppy_toolbar_workspace_status(rgb,w,project,puppy_status+24);}
        puppy_action_bar(puppy_support_actions(),rgb,w,-1);
        return puppy_toolbar_finish(rgb,w);
    }
    if puppy_sheet_scene {
        let scene=j_parse(puppy_sheet_scene+24);
        let title=j_string(scene,"name");
        if puppy_status {title=puppy_status+24;}
        if puppy_sheet_entry {puppy_number_bar(rgb,w,project,0);}
        else {
            puppy_bar_text(rgb,w,12,25,title,w-54);
            puppy_action_bar(puppy_sheet_actions(),rgb,w,-1);
        }
        return puppy_toolbar_finish(rgb,w);
    }
    if puppy_step_input || (puppy_mating && !puppy_mate_preset) || puppy_construction_ids {
        if puppy_status {puppy_toolbar_workspace_status(rgb,w,project,puppy_status+24);}
        let rows=0;if puppy_construction_ids {rows=puppy_construction_actions();}else if puppy_mating {rows=puppy_mate_actions();}else {rows=puppy_step_actions(project);}
        puppy_action_bar(rows,rgb,w,-1);return puppy_toolbar_finish(rgb,w);
    }
    if puppy_history_rows {
        let label="Feature history";if puppy_history_preview {label="Feature preview";}
        if puppy_status {label=m_cat(label,m_cat("  /  ",puppy_status+24));}
        puppy_toolbar_workspace_status(rgb,w,project,label);
        puppy_compact_bar(rgb,w,project,-1);return puppy_toolbar_finish(rgb,w);
    }
    if puppy_edge_kind && !puppy_number_text {
        let label=puppy_edge_label();
        if puppy_status && !m_eq(label,puppy_status+24) {label=m_cat(label,m_cat("  /  ",puppy_status+24));}
        puppy_toolbar_workspace_status(rgb,w,project,label);
        if w<800 {puppy_compact_bar(rgb,w,project,-1);}else {puppy_action_bar(puppy_edge_actions(),rgb,w,-1);}
        return puppy_toolbar_finish(rgb,w);
    }
    if puppy_loft_open {
        let label="";if puppy_status {label=puppy_status+24;}
        puppy_toolbar_workspace_status(rgb,w,project,label);
        if w<800 {puppy_compact_bar(rgb,w,project,-1);}else {puppy_action_bar(puppy_loft_actions(),rgb,w,-1);}
        return puppy_toolbar_finish(rgb,w);
    }
    if puppy_number_text && puppy_rename_mode!=1 && !puppy_dim_target_id {
        puppy_number_bar(rgb,w,project,1);return puppy_toolbar_finish(rgb,w);
    }
    if puppy_patterns {
        let label=puppy_pattern_hint(project);if puppy_status {label=puppy_status+24;}
        puppy_toolbar_workspace_status(rgb,w,project,label);
        if w<800 {puppy_compact_bar(rgb,w,project,-1);}else {puppy_action_bar(puppy_pattern_actions(project),rgb,w,-1);}
        return puppy_toolbar_finish(rgb,w);
    }
    if puppy_line_report {
        let status_right=w-54;
        if puppy_direction_available() {status_right=puppy_direction_button_left(w)-8;puppy_direction_draw(rgb,w);}
        let path_edge=puppy_limit(w/2,12,status_right);
        let status_x=puppy_toolbar_breadcrumbs(project,rgb,w,12,path_edge)+8;
        let label=puppy_line_label();
        if puppy_status && !m_eq(label,puppy_status+24) {
            let label_end=status_x+puppy_toolbar_text_width(label)+16;
            if label_end+puppy_toolbar_text_width(puppy_status+24)<=status_right {
                puppy_bar_text(rgb,w,status_x,25,label,label_end-8);status_x=label_end;
            }
            label=puppy_status+24;
        }
        puppy_bar_text(rgb,w,status_x,25,label,status_right);
        if w<800 {puppy_compact_bar(rgb,w,project,-1);}else {puppy_action_bar(puppy_line_actions(),rgb,w,-1);}
        return puppy_toolbar_finish(rgb,w);
    }
    let compact=puppy_workspace_toolbar_compact(project,gui_width(load64(puppy_device)));
    let is_part=!puppy_draft && !cad_project_is_studio(project) && cad_project_part(project);
    let title_x=12;
    if puppy_isolated {
        puppy_bar_rect(rgb,w,12,6,86,28,45,64,67);puppy_bar_text(rgb,w,20,25,"Show all",98);title_x=108;
    }
    if !puppy_sketch && !puppy_empty {
        if is_part && !compact {
            puppy_bar_row1_icon(rgb,w,title_x,34,101,puppy_icon_objects());
            title_x=title_x+44;
        }else {
            puppy_bar_rect(rgb,w,title_x,6,76,28,45,64,67);
            puppy_bar_text(rgb,w,title_x+8,25,"Objects",title_x+76);
            title_x=title_x+86;
        }
        if !compact {
            if puppy_ehist_open {
                puppy_bar_rect(rgb,w,title_x,6,68,28,118,196,166);
                puppy_bar_rect(rgb,w,title_x+1,7,66,26,34,72,66);
            }else {
                puppy_bar_rect(rgb,w,title_x,6,68,28,45,64,67);
            }
            puppy_bar_text(rgb,w,title_x+9,25,"History",title_x+66);
            title_x=title_x+76;
        }
    }
    if !compact && puppy_draft {
        puppy_bar_rect(rgb,w,12,6,76,28,45,64,67);puppy_bar_text(rgb,w,20,25,"Revolve",88);title_x=98;
    }
    let status_edge=w-54;
    if cad_project_is_studio(project) {
        status_edge=w-310;if pc_first(j_get(project,"nodes")) {status_edge=w-398;}
    }else if cad_project_part(project) && !is_part {
        status_edge=w-513;
    }
    if compact {status_edge=w-54;}
    let title_end=puppy_toolbar_breadcrumbs(project,rgb,w,title_x,status_edge);
    if !cad_project_is_studio(project) && !compact && puppy_draft {
        puppy_bar_rect(rgb,w,w-151,6,97,28,45,64,67);
        puppy_bar_text(rgb,w,w-144,25,"Done sketch",w-54);
    }else if cad_project_is_studio(project) && !compact {
        if pc_first(j_get(project,"nodes")) {
            puppy_bar_rect(rgb,w,w-390,6,80,28,45,64,67);puppy_bar_text(rgb,w,w-382,25,"History",w-310);
        }
        puppy_bar_rect(rgb,w,w-302,6,112,28,45,64,67);puppy_bar_text(rgb,w,w-294,25,"Import STEP",w-190);
        let label="Perspective";if puppy_is_ortho() {label="Orthographic";}
        puppy_bar_rect(rgb,w,w-182,6,128,28,45,64,67);
        puppy_bar_text(rgb,w,w-174,25,label,w-54);
    }
    if compact {
        let info="";if puppy_status {info=puppy_status+24;}
        if !m_len(info) || m_eq(info,"Edited") {
            if cad_project_is_studio(project) {info=puppy_studio_label(project);}
            else if feature {info=m_cat(puppy_field(feature),m_cat(" ",m_cat(puppy_display_dimension(project,feature),puppy_property_unit(feature,puppy_property))));}
            else if m_eq(j_string(part,"type"),"assembly") {
                let data=j_get(part,"data");let servo=puppy_servo(data);if servo {info=puppy_servo_label(data,servo);}
            }
        }
        puppy_bar_text(rgb,w,title_end+4,25,info,w-54);
        puppy_compact_bar(rgb,w,project,-1);return puppy_toolbar_finish(rgb,w);
    }
    if puppy_draft {
        let label="More tools";if puppy_curves_page==1 {label="Curves";}if puppy_curves_page==2 {label="Conics";}if puppy_curves_page==3 {label="Profiles";}
        if puppy_curves_page==4 {label="Edit";}
        puppy_bar_rect(rgb,w,w-420,6,85,28,45,64,67);puppy_bar_text(rgb,w,w-413,25,label,w-335);
    }
    if !is_part && !puppy_sketch && !puppy_empty && pc_nodes(cad_project_part(project)) {
        puppy_bar_rect(rgb,w,w-420,6,85,28,45,64,67);
        puppy_draw_fillet_icon(rgb,w,w-416,12);
        puppy_bar_text(rgb,w,w-396,25,"Edges",w-335);
    }
    if !is_part && pc_nodes(cad_project_part(project)) {
        puppy_bar_rect(rgb,w,w-505,6,76,28,45,64,67);
        puppy_bar_text(rgb,w,w-497,25,"Loft",w-429);
    }
    if puppy_status && status_edge-title_end>=72 {
        puppy_bar_text(rgb,w,title_end+8,25,puppy_status+24,status_edge);
    }
    puppy_bar_history(rgb,w,12,52,0);puppy_bar_history(rgb,w,70,52,1);
    puppy_bar_save(rgb,w,128,52);
    if cad_project_is_studio(project) {
        if puppy_studio_field(project) {
            puppy_bar_button(rgb,w,194,38,"-");puppy_bar_button(rgb,w,238,38,"+");puppy_bar_button(rgb,w,288,78,"Next field");
        }
        puppy_bar_button(rgb,w,376,68,"Export");let left=452;
        if puppy_pick_id && j_get(project,"assembly") {
            let pins=j_get(j_get(project,"assembly"),"fixed_instances");let label="Fix";if j_get(pins,puppy_pick_id+24) {label="Unfix";}
            puppy_bar_button(rgb,w,452,97,label);left=557;
        }
        let label_right=w-198;
        if j_get(project,"electrical") {label_right=w-276;}
        puppy_bar_text(rgb,w,left,60,puppy_studio_label(project),label_right);
        let bom_x=w-192;if j_get(project,"electrical") {bom_x=w-270;}
        puppy_bar_pill(rgb,w,bom_x,54,puppy_bom_open,49,"BOM",10);
        if j_get(project,"electrical") {puppy_bar_pill(rgb,w,w-210,72,puppy_sch_open,48,"Circuit",16);}
    }else if puppy_draft && puppy_revolve_axis {
        puppy_bar_button(rgb,w,194,76,"X axis");puppy_bar_button(rgb,w,278,76,"Y axis");puppy_bar_button(rgb,w,362,76,"Cancel");
    }else if puppy_draft && puppy_curves_page {puppy_curve_bar(project,rgb,w,-1);}
    else if puppy_draft {
        puppy_bar_rect(rgb,w,186,45,1,20,68,92,96);
        puppy_bar_icon_only(rgb,w,194,34,10,puppy_icon_select(),puppy_tool==-10);
        puppy_bar_icon_only(rgb,w,234,34,11,puppy_icon_line(),puppy_tool==2);
        let rect_active=puppy_tool==0 || puppy_tool==10 || puppy_tool==11 || puppy_tool==12;
        let circ_active=puppy_tool==1 || puppy_tool==9 || puppy_tool==8 || puppy_tool==7;
        let arc_active=puppy_tool==3 || puppy_tool==-4;
        let poly_active=puppy_tool==13 || puppy_tool==14;
        let spline_active=puppy_tool==4 || puppy_tool==5 || puppy_tool==6;
        let pt_active=puppy_tool==-1 || puppy_tool==-2;
        puppy_bar_split_icon(rgb,w,274,12,112,1,puppy_icon_for_tool(puppy_rect_tool),rect_active);
        puppy_bar_split_icon(rgb,w,314,13,113,2,puppy_icon_for_tool(puppy_circle_tool),circ_active);
        puppy_bar_split_icon(rgb,w,354,14,114,3,puppy_icon_for_tool(puppy_arc_tool),arc_active);
        puppy_bar_split_icon(rgb,w,394,15,115,4,puppy_icon_for_tool(puppy_poly_tool),poly_active);
        puppy_bar_split_icon(rgb,w,434,16,116,5,puppy_icon_for_tool(puppy_spline_tool),spline_active);
        puppy_bar_split_icon(rgb,w,474,17,117,6,puppy_icon_for_tool(puppy_point_tool),pt_active);
        puppy_bar_rect(rgb,w,516,45,1,20,68,92,96);
        puppy_bar_extrude_icon(rgb,w,522,34,18);
        puppy_bar_icon_bg(rgb,w,562,46,19);
        puppy_bar_icon(rgb,w,568,47,puppy_icon_profile(),236,0);
        let prof_num="-";if puppy_profile_selected {prof_num=m_int(puppy_profile_index);}
        puppy_bar_text(rgb,w,589,60,prof_num,606);
        let label_x=614;
        if puppy_line_button(project) {
            puppy_bar_icon_only(rgb,w,614,34,20,puppy_icon_dimensions(),0);label_x=654;
        }
        if puppy_draft_on_face(project) {
            puppy_bar_icon_bg(rgb,w,614,62,21);
            puppy_bar_text(rgb,w,622,60,puppy_operation(project),674);
            label_x=682;
        }
        if puppy_pending_face_index(project)>=0 {
            puppy_bar_icon_only(rgb,w,label_x,34,22,puppy_icon_solid(),0);label_x=label_x+40;
        }
        if w>=860 {
            puppy_bar_icon_only(rgb,w,label_x,34,23,puppy_icon_patterns(),0);label_x=label_x+42;
        }
        puppy_bar_icon_only(rgb,w,w-86,34,24,puppy_icon_dimensions(),puppy_tool==-11);
        puppy_bar_text(rgb,w,label_x+4,60,j_string(puppy_draft_sketch(project),"name"),w-94);
    }else if m_eq(j_string(part,"type"),"assembly") {
        let data=j_get(part,"data");let servo=puppy_servo(data);
        puppy_bar_rect(rgb,w,186,45,1,20,68,92,96);
        puppy_bar_icon_only(rgb,w,194,34,42,puppy_icon_mate_fasten(),puppy_mating && puppy_mate_preset==1);
        puppy_bar_icon_only(rgb,w,234,34,43,puppy_icon_mate_revolute(),puppy_mating && puppy_mate_preset==2);
        puppy_bar_icon_only(rgb,w,274,34,44,puppy_icon_mate_slider(),puppy_mating && puppy_mate_preset==3);
        if !puppy_mating && servo {
            puppy_bar_rect(rgb,w,316,45,1,20,68,92,96);
            puppy_bar_icon_only(rgb,w,324,30,45,puppy_icon_minus(),0);
            puppy_bar_icon_only(rgb,w,360,30,46,puppy_icon_plus(),0);
            let edge=puppy_product_entry_x(w)-6;
            if w>=940 && !puppy_empty {edge=edge-62;}
            puppy_bar_text(rgb,w,398,60,puppy_servo_label(data,servo),edge);
        }
        let view_x=puppy_product_entry_x(w);
        if w>=940 && !puppy_empty {puppy_bar_pill(rgb,w,view_x-62,56,0,116,"Slice",11);}
        if w>=856 {puppy_bar_pill(rgb,w,view_x,90,0,115,"View mode",8);}
        else {puppy_bar_pill(rgb,w,view_x,42,0,115,"View",4);}
        puppy_bar_pill(rgb,w,w-362,54,puppy_mrc_open,50,"MRC",11);
        puppy_bar_pill(rgb,w,w-302,54,puppy_bom_open,49,"BOM",10);
        puppy_bar_pill(rgb,w,w-242,72,puppy_sch_open,48,"Circuit",16);
        puppy_bar_pill(rgb,w,w-164,72,puppy_motion_open,47,"Motion",11);
        puppy_bar_icon_only(rgb,w,w-86,34,41,puppy_icon_collision(),puppy_collision_mode);
    }else if is_part {
        let part_node=cad_project_part(project);
        puppy_bar_rect(rgb,w,186,45,1,20,68,92,96);
        if pc_nodes(part_node) {
            puppy_bar_icon_only(rgb,w,194,34,30,puppy_icon_new_sketch(),puppy_picking_face);
        }
        if (pc_nodes(part_node) || pc_legacy_solid_part(part_node)) && puppy_draft_sketch(project) {
            let sk_icon=puppy_icon_edit_sketch();
            if puppy_sketch {sk_icon=puppy_icon_solid();}
            puppy_bar_icon_only(rgb,w,234,34,31,sk_icon,0);
        }
        if !puppy_sketch && !puppy_empty && pc_nodes(part_node) {
            puppy_bar_icon_bg(rgb,w,274,34,32);
            puppy_draw_fillet_icon(rgb,w,283,47);
        }
        if pc_nodes(part_node) {
            puppy_bar_icon_only(rgb,w,314,34,33,puppy_icon_loft(),0);
        }
        if (pc_nodes(part_node) && feature) || (pc_legacy_solid_part(part_node) && !puppy_empty) {
            puppy_bar_icon_only(rgb,w,354,34,34,puppy_icon_history(),0);
        }
        if feature && puppy_line_button(project) {
            puppy_bar_icon_only(rgb,w,394,34,35,puppy_icon_dimensions(),0);
        }
        if feature {
            let sx=puppy_part_step_x(project);
            puppy_bar_rect(rgb,w,sx-8,45,1,20,68,92,96);
            puppy_bar_icon_only(rgb,w,sx,30,36,puppy_icon_minus(),0);
            puppy_bar_icon_only(rgb,w,sx+36,30,37,puppy_icon_plus(),0);
            puppy_bar_icon_only(rgb,w,sx+72,34,38,puppy_icon_set_value(),0);
            let label=m_cat(j_string(feature,"name"),m_cat(" / ",m_cat(puppy_field(feature),m_cat("   ",m_cat(puppy_display_dimension(project,feature),puppy_property_unit(feature,puppy_property))))));
            let edge=w-272;if w>=920 && !puppy_empty {edge=edge-62;}
            puppy_bar_text(rgb,w,sx+116,60,label,edge);
        }
        if w>=920 && !puppy_empty {puppy_bar_pill(rgb,w,w-326,56,0,116,"Slice",11);}
        puppy_bar_pill(rgb,w,w-264,54,puppy_bom_open,49,"BOM",10);
        puppy_bar_pill(rgb,w,w-204,72,puppy_sch_open,48,"Circuit",16);
        if !puppy_empty {
            puppy_bar_icon_only(rgb,w,w-126,34,39,puppy_icon_export(),0);
            puppy_bar_icon_only(rgb,w,w-86,34,40,puppy_icon_step(),0);
        }
    }else if feature {
        puppy_bar_button(rgb,w,194,38,"-");puppy_bar_button(rgb,w,238,38,"+");
        let label=m_cat(j_string(feature,"name"),m_cat(" / ",m_cat(puppy_field(feature),m_cat("   ",m_cat(puppy_display_dimension(project,feature),puppy_property_unit(feature,puppy_property))))));
        puppy_bar_button(rgb,w,376,68,"Export");
        let label_x=656;
        if w>=900 && puppy_line_button(project) {puppy_bar_button(rgb,w,656,90,"Dimensions");label_x=754;}
        puppy_bar_text(rgb,w,label_x,60,label,w-140);
    }
    if cad_project_is_studio(project) && !puppy_empty {puppy_bar_button(rgb,w,w-132,64,"STEP");}
    if puppy_draft || puppy_camera_available() {
        puppy_bar_icon_only(rgb,w,w-46,34,4,puppy_icon_fit(),0);
    }
    return puppy_toolbar_finish(rgb,w);
}
fn puppy_breadcrumb_target(x,y) {
    if y<6 || y>=34 {return 0;}
    if x>=puppy_breadcrumb_assembly_left && x<puppy_breadcrumb_assembly_right {return 1;}
    if puppy_sketch && x>=puppy_breadcrumb_part_left && x<puppy_breadcrumb_part_right {return 2;}
    return 0;
}
fn puppy_breadcrumb_navigate(project,target) {
    puppy_forget_click();puppy_design_menu_close();puppy_menu_rows=0;puppy_vmenu_close();
    puppy_search_focus(0);puppy_design_focus=0;
    if puppy_number_text {puppy_number_close();}
    if puppy_line_report {puppy_line_end();}
    if puppy_patterns {puppy_pattern_end();}
    if puppy_extrusion_open {puppy_extrusion_close();}
    if puppy_revolve_open {puppy_revolve_close();}
    if puppy_support_sketch {puppy_support_end();}
    if puppy_history_rows {puppy_history_close();}
    if puppy_edge_kind {puppy_edge_close();}
    if puppy_loft_open {puppy_loft_close();}
    if puppy_construction_ids {puppy_construction_key(project,GUI_KEY_ESCAPE);}
    puppy_plane_chooser=0;puppy_picking_face=0;
    if target==1 {return puppy_workspace_return_to_assembly(project);}
    return puppy_workspace_return_to_part(project);
}
fn puppy_ui_upload(tex,rgb,w,h) {
    return render_rgba_upload(puppy_device,tex,rgb,w,h,0);
}
fn puppy_ui_upload_sub(tex,rgb,w,h) {
    return render_rgba_sub(puppy_device,tex,rgb,w,h);
}
fn puppy_toolbar_draw(w,h) {
    let window=load64(puppy_device);let logical=gui_width(window);
    if logical<=0 || logical>16384 {return 0;}
    if puppy_toolbar_width!=logical || puppy_toolbar_dirty {
        // A large PCB can take the previous geometry pass past its deadline.
        // Start UI composition with a fresh work budget for its icon arrays.
        cg_begin();
        puppy_toolbar_build(logical);
    }
    let height=76*h/gui_height(window);
    return render_ui_draw(puppy_device,puppy_toolbar_quad,puppy_toolbar_texture,0,h-height,w,height);
}

// A compact window pages through the same editor commands. Drawing and input
// use one ordered list so a clipped or invisible button cannot receive a click.
fn puppy_compact_button(rows,label,key,mods) {return cg_push(rows,cg_v(label,key,mods));}
fn puppy_curve_buttons(rows) {
    puppy_compact_button(rows,"3-point arc",4,0);puppy_compact_button(rows,"Fit spline",22,0);
    puppy_compact_button(rows,"Control spline",5,0);puppy_compact_button(rows,"Periodic spline",14,0);
    if puppy_tool>=4 && puppy_tool<=6 {puppy_compact_button(rows,"Finish",40,0);}
    puppy_compact_button(rows,"Point",55,0);puppy_compact_button(rows,"Datum",55,3);puppy_compact_button(rows,"Offset",61,0);
    puppy_compact_button(rows,"Tangent arc",13,3);puppy_compact_button(rows,"Smooth",13,0);
}
fn puppy_profile_buttons(rows) {
    puppy_compact_button(rows,"Diameter circle",7,3);
    puppy_compact_button(rows,"Center rectangle",21,3);
    puppy_compact_button(rows,"3-pt rectangle",23,0);
    puppy_compact_button(rows,"3-pt centered",23,3);
    puppy_compact_button(rows,"Polygon",10,3);
    puppy_compact_button(rows,"Slot",22,3);
}
fn puppy_curve_bar(project,rgb,w,x) {
    if puppy_curves_page==4 {
        if x>=194 && x<279 {return puppy_command(20,0);}
        if x>=287 && x<372 {return puppy_command(20,3);}
        if rgb {
            puppy_bar_button(rgb,w,194,85,"Trim");puppy_bar_button(rgb,w,287,85,"Extend");
            if puppy_tool==-8 {puppy_bar_rect(rgb,w,194,66,85,2,143,217,184);}
            if puppy_tool==-9 {puppy_bar_rect(rgb,w,287,66,85,2,143,217,184);}
        }
        return 1;
    }
    if puppy_curves_page==3 {
        let rows=cg_array();puppy_profile_buttons(rows);
        let left=194;let width=puppy_limit((w-68-left-8*(cg_count(rows)-1))/cg_count(rows),1,144);let i=0;
        while i<cg_count(rows) {
            let row=cg_at(rows,i);
            if x>=left && x<left+width {return puppy_command(load64(row+8),load64(row+16));}
            if rgb {
                let label=load64(row);
                if width<110 {
                    if i==0 {label="Dia. circle";}
                    if i==1 {label="Center rect.";}
                    if i==2 {label="3-pt rect.";}
                    if i==3 {label="3-pt center";}
                }
                puppy_bar_button(rgb,w,left,width,label);
                if puppy_tool==i+9 {puppy_bar_rect(rgb,w,left,66,width,2,143,217,184);}
            }
            left=left+width+8;i=i+1;
        }
        return 1;
    }

    if puppy_curves_page==2 {
        if x>=194 && x<280 {return puppy_command(8,3);}if x>=288 && x<416 {return puppy_command(6,3);}if x>=424 && x<534 {return puppy_command(27,3);}
        if x>=542 && x<664 {return puppy_command(26,0);}
        if puppy_draft_on_face(project) {
            let width=puppy_limit(w-740,0,100);
            let pick_width=puppy_limit(w-848,0,100);
            if x>=672 && x<672+width {return puppy_command(24,3);}
            if pick_width>=80 && x>=780 && x<780+pick_width {return puppy_command(24,0);}
            if rgb {
                let label="Use edges";if width<80 {label="Edges";}
                puppy_bar_button(rgb,w,672,width,label);
                if pick_width>=80 {puppy_bar_button(rgb,w,780,pick_width,"Pick edge");}
            }
        }
        if rgb {
            puppy_bar_button(rgb,w,194,86,"Ellipse");puppy_bar_button(rgb,w,288,128,"3-point circle");puppy_bar_button(rgb,w,424,110,"Split");puppy_bar_button(rgb,w,542,122,"Construction");
            if puppy_tool==7 {puppy_bar_rect(rgb,w,194,66,86,2,143,217,184);}
            if puppy_tool==-6 {puppy_bar_rect(rgb,w,424,66,110,2,143,217,184);}
            if puppy_tool==8 {puppy_bar_rect(rgb,w,288,66,128,2,143,217,184);}
        }return 1;
    }
    let rows=cg_array();puppy_curve_buttons(rows);let widths=cg_v(94,88,112);let left=194;let i=0;
    let total=94+88+112+115+54+66+66+92+68;if puppy_tool>=4 && puppy_tool<=6 {total=total+72;}
    let space=puppy_limit(w-68-left-8*(cg_count(rows)-1),1,total);
    while i<cg_count(rows) {
        let entry=cg_at(rows,i);let key=load64(entry+8);let mods=load64(entry+16);let label=load64(entry);
        let width=115;if i<3 {width=load64(widths+i*8);}if key==40 {width=72;}
        let active=i<4 && puppy_tool==i+3;
        if key==55 {width=54;active=puppy_tool==-1;if mods {width=66;active=puppy_tool==-2;}}
        if key==61 {width=66;active=puppy_tool==-3;}
        if key==13 {width=68;active=puppy_tool==-5;if mods {width=92;active=puppy_tool==-4;if space<total {label="Tangent";}}}
        width=width*space/total;
        if space<total && i==0 {label="Arc";}if space<total && i==2 {label="Control";}if space<total && i==3 {label="Periodic";}
        if x>=left && x<left+width {return puppy_command(key,mods);}
        if rgb {puppy_bar_button(rgb,w,left,width,label);if active {puppy_bar_rect(rgb,w,left,66,width,2,143,217,184);}}
        left=left+width+8;i=i+1;
    }
    return 1;
}
fn puppy_compact_actions(project) {
    if puppy_extrusion_open || puppy_revolve_open || puppy_shell_open {return puppy_feature_preview_actions();}
    if puppy_patterns {return puppy_pattern_actions(project);}
    if puppy_line_report {return puppy_line_actions();}
    if puppy_history_rows {return puppy_history_actions(project);}
    if puppy_edge_kind {return puppy_edge_actions();}
    if puppy_loft_open {return puppy_loft_actions();}
    let rows=cg_array();let studio=cad_project_is_studio(project);
    let solid=!puppy_sketch && !puppy_empty;let assembly=m_eq(j_string(cad_project_item(project),"type"),"assembly");
    let legacy=pc_legacy_solid_part(cad_project_part(project));
    puppy_compact_button(rows,"Undo",29,192);puppy_compact_button(rows,"Redo",28,192);
    puppy_compact_button(rows,"Save",22,192);
    if studio || (!puppy_draft && !puppy_empty) {
        let editable=0;if studio {editable=puppy_studio_field(project);}
        else if assembly {editable=puppy_servo(j_get(cad_project_item(project),"data"));}
        else {editable=puppy_feature(project);}
        if editable {
            puppy_compact_button(rows,"−",45,0);puppy_compact_button(rows,"+",46,0);
            puppy_compact_button(rows,"Next field",43,0);
        }
        puppy_compact_button(rows,"Export STL",8,192);puppy_compact_button(rows,"Export 3MF",8,960);
        puppy_compact_button(rows,"Export STEP",8,195);
        if studio {puppy_compact_button(rows,"Import STEP",12,192);}
    }
    if legacy && puppy_draft {
        puppy_compact_button(rows,"Done sketch",69,0);puppy_compact_button(rows,"Dimensions",65,0);
        puppy_compact_button(rows,"Line",15,0);puppy_compact_button(rows,"Circle",6,0);
        puppy_compact_button(rows,"Rectangle",21,0);puppy_compact_button(rows,"Point",55,0);
        puppy_compact_button(rows,"Construction point",55,3);puppy_compact_button(rows,"Fit",74,0);
        puppy_compact_button(rows,"Smooth",13,0);
        puppy_compact_button(rows,"Patterns",62,0);
        return rows;
    }
    if studio {
        if puppy_pick_id && j_get(project,"assembly") {
            let label="Fix";if j_get(j_get(j_get(project,"assembly"),"fixed_instances"),puppy_pick_id+24) {label="Unfix";}
            puppy_compact_button(rows,label,19,0);
        }
    }else {
        if puppy_draft && puppy_revolve_axis {
            puppy_compact_button(rows,"X axis",27,0);puppy_compact_button(rows,"Y axis",28,0);
            puppy_compact_button(rows,"Cancel",37,0);
        }else if puppy_draft {
            puppy_compact_button(rows,"Done sketch",69,0);
            puppy_compact_button(rows,"Select",19,1);
            puppy_compact_button(rows,"Rectangle",21,0);puppy_compact_button(rows,"Circle",6,0);
            puppy_compact_button(rows,"Line",15,0);puppy_compact_button(rows,"Extrude",27,0);
            puppy_compact_button(rows,"Revolve",37,0);puppy_curve_buttons(rows);puppy_compact_button(rows,"Ellipse",8,3);puppy_compact_button(rows,"3-point circle",6,3);puppy_compact_button(rows,"Split",27,3);puppy_compact_button(rows,"Construction",26,0);puppy_compact_button(rows,"Fit sketch",74,0);
            puppy_profile_buttons(rows);
            puppy_compact_button(rows,"Next profile",19,0);puppy_compact_button(rows,"Patterns",62,0);
            puppy_compact_button(rows,"Trim",20,0);puppy_compact_button(rows,"Extend",20,3);
            puppy_compact_button(rows,"Dimension",7,0);
            if puppy_draft_on_face(project) {
                puppy_compact_button(rows,puppy_operation(project),18,0);
                puppy_compact_button(rows,"Use edges",24,3);puppy_compact_button(rows,"Pick edge",24,0);
            }
            if puppy_pending_face_index(project)>=0 {puppy_compact_button(rows,"Solid",25,0);}
        }else if assembly {
            if !puppy_empty {puppy_compact_button(rows,"View mode",62,0);puppy_compact_button(rows,"Solve",25,0);puppy_compact_button(rows,"Mate",13,0);}
            puppy_compact_button(rows,"Choose part",19,0);puppy_compact_button(rows,"Insert",12,0);
        }else if pc_nodes(cad_project_part(project)) || legacy {
            if puppy_draft_sketch(project) {
                let label="Edit sketch";if puppy_sketch {label="Part";}
                puppy_compact_button(rows,label,69,0);
            }
            if !legacy {puppy_compact_button(rows,"New sketch",22,3);}
            if m_eq(j_string(puppy_feature(project),"type"),"extrude") {puppy_compact_button(rows,"Extrusion options",61,0);}
        }
        if !assembly && pc_nodes(cad_project_part(project)) {
            puppy_compact_button(rows,"Loft",38,0);
            if solid {puppy_compact_button(rows,"Edges",11,0);}
        }
        puppy_compact_button(rows,"New part",17,3);puppy_compact_button(rows,"New assembly",4,3);
        if puppy_has_other_item(project) {puppy_compact_button(rows,"Next item",63,0);}
    }
    if puppy_camera_available() {
        puppy_compact_button(rows,"Fit",74,0);
        let projection="Orthographic";if puppy_is_ortho() {projection="Perspective";}
        puppy_compact_button(rows,projection,18,0);
    }
    if cad_project_part(project) {puppy_compact_button(rows,"History",64,0);puppy_compact_button(rows,"Dimensions",65,0);}
    if puppy_active_field(project) {puppy_compact_button(rows,"Set value",59,0);}
    if studio && pc_first(j_get(project,"nodes")) {puppy_compact_button(rows,"History",64,0);}
    if sl_available() {puppy_compact_button(rows,"Slice",19,195);}
    return rows;
}
fn puppy_compact_bar(rgb,w,project,click) {
    cg_begin();let rows=puppy_compact_actions(project);let slots=puppy_limit((w-72)/104,1,8);
    let cell=puppy_limit((w-72)/slots,1,300);let pages=(cg_count(rows)+slots-1)/slots;
    puppy_bar_page=puppy_limit(puppy_bar_page,0,pages-1);
    if click>=0 {
        if click>=6 && click<34 {puppy_bar_page=(puppy_bar_page+pages-1)%pages;}
        else if click>=w-34 && click<w-6 {puppy_bar_page=(puppy_bar_page+1)%pages;}
        else if click>=36 && click<36+slots*cell {
            let entry=cg_at(rows,puppy_bar_page*slots+(click-36)/cell);
            if entry {return puppy_command(load64(entry+8),load64(entry+16));}
        }
        puppy_toolbar_dirty=1;return 1;
    }
    puppy_bar_button(rgb,w,6,28,"‹");puppy_bar_button(rgb,w,w-34,28,"›");
    let i=0;while i<slots {
        let entry=cg_at(rows,puppy_bar_page*slots+i);
        if entry {
            let x=36+i*cell;let width=cell-3;let label=load64(entry);
            if m_eq(label,"Undo") || m_eq(label,"Redo") {puppy_bar_history(rgb,w,x,width,m_eq(label,"Redo"));}
            else if m_eq(label,"Edit sketch") {puppy_bar_sketch(rgb,w,x,width,"Sketch");}
            else if m_eq(label,"New sketch") {puppy_bar_sketch(rgb,w,x,width,label);}
            else if m_eq(label,"Extrude") {puppy_bar_extrude(rgb,w,x,width,label);}
            else if m_eq(label,"Select") {puppy_bar_select(rgb,w,x,width,label);}
            else if m_eq(label,"Fillet") {puppy_bar_fillet(rgb,w,x,width,label,puppy_edge_kind && m_eq(puppy_edge_kind,"fillet"));}
            else if m_eq(label,"Chamfer") {puppy_bar_chamfer(rgb,w,x,width,label,puppy_edge_kind && m_eq(puppy_edge_kind,"chamfer"));}
            else if m_eq(label,"Edges") {puppy_bar_fillet(rgb,w,x,width,label,0);}
            else {puppy_bar_button(rgb,w,x,width,label);}
        }
        i=i+1;
    }
    return 1;
}
