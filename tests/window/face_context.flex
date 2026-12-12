import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_perspective_hover_vertex_menu_and_edge_preview() {
    let block_path=tc_path("Face sketch block.pcad");
    ui_copy(("tests/fixtures/extruded-rectangle.pcad"),block_path);
    ui_open(block_path,"selects a dimension",0);
    ui_pointer(100,150);
    ui_sync(200);
    let baseline=ui_frame("edge-preview-before.png");
    ui_pointer(480,290);
    ui_sync(200);
    let before=ui_frame("face-hover-3d.png");
    ft_gt(tc_count_pixels(before,0,76,960,640,0xffb833,22),150,"hovered face");image_free(before);
    ui_pointer(511,341);
    ui_sync(200);
    ui_highlight("vertex-hover-3d.png",0xffa600,15);
    ui_pointer(100,150);
    ui_sync(200);
    ui_check_view(baseline,"vertex-hover-3d-cleared.png",1);
    ui_click(511,341);
    ui_verify("Vertex (80, -50, 60 mm)");
    ui_clicks(511,341,3,1);
    ui_verify("Center view here");
    ui_click(540,381);
    ui_verify("Copied 80, -50, 60 mm");
    ui_clicks(511,341,3,1);
    ui_key("Return");
    ui_verify("Centered on vertex");
    ui_key("Home");
    ui_verify("View fitted");
    ui_pointer(512,380);
    ui_sync(200);
    ui_highlight("edge-hover-3d.png",0xffb833,40);
    ui_clicks(512,380,3,1);
    ui_verify("Fillet edge");
    ui_key("Escape");
    ui_click(100,150);
    ui_click(512,380);
    ui_verify("Selected Block   |   Edge (60 mm)");
    ui_key("h");
    ui_verify("Selected edges 1");
    let one=ui_frame("chamfer-preview-1mm.png");
    ui_key("d");
    ui_type("5");
    ui_key("Return");
    ui_verify("Distance 5 mm");
    ui_check_view(one,"chamfer-preview-5mm.png",0);image_free(one);
    ui_key("Escape");
    ui_verify("Edge finish cancelled");
    ui_pointer(100,150);ui_sync(120);
    ui_check_view(baseline,"chamfer-cancelled.png",1);image_free(baseline);
    ui_click(512,380);
    ui_verify("Selected Block   |   Edge (60 mm)");
    ui_key("Shift_L+h");
    ui_verify("Selected edges 1");
    ui_key("d");
    ui_type("0.8");
    ui_key("Return");
    ui_verify("Radius 0.8 mm");
    ui_key("Return");
    ui_verify("Fillet 1  radius 0.8 mm");
    ui_key("Control_L+z");
    ui_verify("Block");
    ui_key("F12");
    ui_verify("Block sketch");
    ui_pointer(100,150);
    ui_sync(200);
    let clean=ui_frame("vertex-hover-sketch-none.png");let ink=ui_ink(clean,0);
    let x=load64(ink);let y=load64(ink+8);let mid=(x+load64(ink+16))/2;
    ui_pointer(x,y);ui_sync(200);ui_highlight("vertex-hover-sketch.png",0xffa600,20);
    ui_pointer(mid,y);ui_sync(200);ui_highlight("sketch-midpoint-hover.png",0xffd60a,40);
    ui_pointer(100,150);
    ui_sync(200);
    ui_check_view(clean,"vertex-hover-sketch-cleared.png",1);image_free(clean);
    ui_clicks(x,y,3,1);
    ui_verify("Line from vertex");
    ui_key("Return");
    ui_verify("Click the two endpoints");
    ui_key("Escape");
    ui_key("F12");
    ui_verify("Part workspace");
    ui_click(480,290);
    ui_verify("Selected Block   |   Face");
    let face=ui_frame("face-sel-v4-top.png");ft_gt(tc_count_pixels(face,0,76,960,640,0xffa600,22),100,"selected top face outline");
    let green=0;y=76;
    while y<640 {
        x=0;
        while x<960 {
            let c=tc_pixel(face,x,y);if ((c>>8)&255)>(c>>16)+25 {green=green+1;}
            x=x+1;
        }
        y=y+1;
    }
    image_free(face);ft_gt(green,5000,"part color retained");
    ui_pointer(291,55);
    ui_sync(200);
    ui_tooltip("part-icon-tooltip.png",150,440);
    ui_click(480,290);
    ui_verify("Selection cleared");
    let cleared=ui_frame("face-sel-v4-unselected.png");
    ft_eq(ui_view_color(cleared,0xffa600),0,"second click cleared selection");image_free(cleared);
    ui_key("Escape");ui_closed();
    return 0;
}
