// Unit tests for 3D Section View plane clipping, hole-aware cap triangulation, and 2D overlap detection.
import "test";
import "cad/api.flex";
import "../src/section-view.flex";

global puppy_device=0;
global puppy_material=0;
global puppy_mesh_bounds=0;
global puppy_hover_verts=0;
global puppy_hover_tris=0;
global puppy_hover_part_boxes=0;
global puppy_hover_part_count=0;
global puppy_hover_vis_first=0;
global puppy_hover_vis_end=0;
global puppy_toolbar_quad=0;
global puppy_toolbar_font=0;
global puppy_capture_clean=0;
global GUI_MOUSE_MOVE=1;global GUI_MOUSE_UP=2;global GUI_MOUSE_DOWN=3;
global GUI_KEY_DOWN=4;global GUI_KEY_ESCAPE=27;global GUI_WHEEL=5;
global GUI_FOCUS=6;global GUI_CLOSE=7;global GUI_QUIT=8;

fn puppy_limit(v,lo,hi) {if v<lo {return lo;}if v>hi {return hi;}return v;}
fn puppy_shaded_mesh() {return 0;}
fn puppy_colored_mesh() {return 0;}
fn puppy_display_number(nm) {return "0";}
fn puppy_ui_framebuffer(n) {return 0;}
fn puppy_ui_rect(rgb,w,h,x,y,rw,rh,r,g,b) {return 0;}
fn puppy_ui_text(rgb,w,h,x,y,t,mr) {return 0;}
fn puppy_ui_upload(tex,rgb,w,h) {return 0;}
fn puppy_ray(x,y) {return 0;}
fn puppy_eye(d) {return 0;}
fn puppy_radius_mm() {return 50;}
fn puppy_distance() {return 142;}
fn puppy_capture_project_pt(px,py,pz,eye,dist,w,h,out) {return 0;}
fn puppy_project_ro() {return 0;}
fn puppy_title(p,t) {return 1;}
fn render_mesh_upload(m,d,c,u) {return 1;}
fn render_mesh_close(m) {return 0;}
fn render_cull(d,e) {return 0;}
fn render_material_state(m,a,c) {return 0;}
fn render_studio_draw_overlay(d,m,mesh,mode,prim,f,c) {return 1;}
fn render_studio_set_clip(m,e,nx,ny,nz,dist) {return 0;}
fn render_studio_set_clip_slot(m,s,e,nx,ny,nz,dist) {return 0;}
fn render_studio_flush(m) {return 1;}
fn render_rgba_texture(d) {return 0;}
fn render_texture_close(d,t) {return 0;}
fn render_ui_draw(d,q,t,x,y,w,h) {return 1;}
fn render_float(p,v,s) {return 0;}
fn gui_width(w) {return 800;}
fn gui_height(w) {return 600;}
fn gui_pointer_capture(w,e) {return 0;}
fn gui_event_kind(e) {return 0;}
fn gui_event_code(e) {return 0;}
fn gui_event_x(e) {return 0;}
fn gui_event_y(e) {return 0;}
fn gui_event_button(e) {return 0;}
fn gui_event_modifiers(e) {return 0;}
fn gui__zero(p,n) {let i=0;while i<n {store8(p+i,0);i=i+1;}return p;}

fn sv_push_seg(segs,u0,v0,u1,v1) {
    let sg=m_take(32);
    store64(sg,f64_from_i64(u0));
    store64(sg+8,f64_from_i64(v0));
    store64(sg+16,f64_from_i64(u1));
    store64(sg+24,f64_from_i64(v1));
    cg_push(segs,sg);
    return 1;
}

fn sv_tris_area(tris) {
    let sum=f64_from_i64(0);
    let i=0;let n=cg_count(tris);
    while i<n {
        let t=cg_at(tris,i);
        let a=puppy_sec3d_cross2(load64(t),load64(t+8),load64(t+16),load64(t+24),load64(t+32),load64(t+40));
        sum=f64_add(sum,f64_div(a,f64_from_i64(2)));
        i=i+1;
    }
    return f64_to_i64_round(sum);
}

fn test_tilted_plane_clip_and_flip() {
    let mark=m_mark();cg_begin();
    // Tilted plane through (10mm, 0, 0) with normal (1, 1, 0)
    puppy_sec3d_begin_plane(10000000,0,0,1000000,1000000,0,0,0);
    ft_require(puppy_sec3d_active==1,"section active");
    ft_require(puppy_sec3d_point_clipped(20000000,0,0)==1,"point on +N side is clipped");
    ft_require(puppy_sec3d_point_clipped(0,0,0)==0,"point on -N side is kept");
    puppy_sec3d_flip();
    ft_require(puppy_sec3d_point_clipped(20000000,0,0)==0,"flipped: +N side is now kept");
    ft_require(puppy_sec3d_point_clipped(0,0,0)==1,"flipped: -N side is now clipped");
    puppy_sec3d_clear();
    ft_require(puppy_sec3d_active==0,"section cleared");
    m_reset(mark);
    return 0;
}

fn test_hole_aware_cap_triangulation() {
    let mark=m_mark();cg_begin();
    let segs=cg_array();
    // Outer square 20x20 mm (CCW): (0,0)->(20,0)->(20,20)->(0,20) in nm
    let S=20000000;
    sv_push_seg(segs,0,0,S,0);
    sv_push_seg(segs,S,0,S,S);
    sv_push_seg(segs,S,S,0,S);
    sv_push_seg(segs,0,S,0,0);
    // Inner hole square 6x6 mm (CW): (7,7)->(7,13)->(13,13)->(13,7)
    let L=7000000;let H=13000000;
    sv_push_seg(segs,L,L,L,H);
    sv_push_seg(segs,L,H,H,H);
    sv_push_seg(segs,H,H,H,L);
    sv_push_seg(segs,H,L,L,L);

    let tris=cg_array();
    puppy_sec3d_triangulate_segments(segs,tris);
    ft_require(cg_count(tris)>4,"hole-bridged square produces triangles");
    // Expected area: (20^2 - 6^2) mm^2 = 364 mm^2 = 364e12 nm^2
    let area=sv_tris_area(tris);
    ft_require(area>363000000000000,"area matches outer minus hole");
    ft_require(area<365000000000000,"area matches outer minus hole upper");
    m_reset(mark);
    return 0;
}

fn test_2d_overlap_detection() {
    let mark=m_mark();cg_begin();
    let ta=m_take(48);
    store64(ta,f64_from_i64(0));store64(ta+8,f64_from_i64(0));
    store64(ta+16,f64_from_i64(10000000));store64(ta+24,f64_from_i64(0));
    store64(ta+32,f64_from_i64(0));store64(ta+40,f64_from_i64(10000000));

    let tb=m_take(48);
    store64(tb,f64_from_i64(2000000));store64(tb+8,f64_from_i64(2000000));
    store64(tb+16,f64_from_i64(12000000));store64(tb+24,f64_from_i64(2000000));
    store64(tb+32,f64_from_i64(2000000));store64(tb+40,f64_from_i64(12000000));

    let ov=cg_array();
    puppy_sec3d_tri_overlap(ta,tb,ov);
    ft_require(cg_count(ov)>0,"overlapping triangles produce red interference triangles");
    ft_require(sv_tris_area(ov)>1000000000000,"overlap area > 1 mm^2");

    // Disjoint triangle
    let tc=m_take(48);
    store64(tc,f64_from_i64(30000000));store64(tc+8,f64_from_i64(0));
    store64(tc+16,f64_from_i64(40000000));store64(tc+24,f64_from_i64(0));
    store64(tc+32,f64_from_i64(30000000));store64(tc+40,f64_from_i64(10000000));
    let ov2=cg_array();
    puppy_sec3d_tri_overlap(ta,tc,ov2);
    ft_require(cg_count(ov2)==0,"disjoint triangles produce 0 overlap triangles");
    m_reset(mark);
    return 0;
}

fn test_multi_plane_section_cuts() {
    let mark=m_mark();cg_begin();
    // Cut 1: X > 10mm clipped
    puppy_sec3d_begin_plane(10000000,0,0,1000000,0,0,0,0);
    // Cut 2: Y > 5mm clipped
    puppy_sec3d_add_plane(0,5000000,0,0,1000000,0,0,0);
    // Cut 3: Z > 2mm clipped
    puppy_sec3d_add_plane(0,0,2000000,0,0,1000000,0,0);
    ft_require(puppy_sec3d_active==3,"three active cuts");
    ft_require(puppy_sec3d_sel==2,"third cut selected");
    ft_require(puppy_sec3d_point_clipped(0,0,0)==0,"origin kept");
    ft_require(puppy_sec3d_point_clipped(20000000,0,0)==1,"clipped by cut 1");
    ft_require(puppy_sec3d_point_clipped(0,10000000,0)==1,"clipped by cut 2");
    ft_require(puppy_sec3d_point_clipped(0,0,10000000)==1,"clipped by cut 3");

    // Flip cut 2 (now Y < 5mm clipped)
    puppy_sec3d_select_slot(1);
    puppy_sec3d_flip();
    ft_require(puppy_sec3d_point_clipped(0,0,0)==1,"origin now clipped by flipped cut 2");
    ft_require(puppy_sec3d_point_clipped(0,10000000,0)==0,"Y=10mm now kept");

    // Remove cut 2 -> cuts 1 and 3 remain
    puppy_sec3d_remove_slot(1);
    ft_require(puppy_sec3d_active==2,"two active cuts after remove");
    ft_require(puppy_sec3d_point_clipped(0,0,0)==0,"origin kept again after cut 2 removed");
    ft_require(puppy_sec3d_point_clipped(20000000,0,0)==1,"cut 1 still active");
    ft_require(puppy_sec3d_point_clipped(0,0,10000000)==1,"cut 3 still active");

    puppy_sec3d_clear();
    ft_require(puppy_sec3d_active==0,"all cuts cleared");
    m_reset(mark);
    return 0;
}
