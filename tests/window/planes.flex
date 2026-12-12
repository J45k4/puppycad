import "../support/window-checks.flex";
import "../support/live.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn plain_part(nodes) {
    ft_eq(cg_j_count(nodes),3,"only reference planes");
    tc_fields(tc_at(nodes,0),"{\"name\":\"Top\"}");
    tc_fields(tc_at(nodes,1),"{\"name\":\"Front\"}");
    tc_fields(tc_at(nodes,2),"{\"name\":\"Right\"}");
    return 0;
}

fn inspect_part() {return tc_get(tc_output(live_cmd("inspect"),0),"document/items/1/data");}

fn plane_ring(img,left,top,right) {
    let sumx=0;let sumy=0;let count=0;let y=top;
    while y<270 {
        let x=left;
        while x<right {
            let c=tc_pixel(img,x,y);
            if (c&255)>(c>>16)+40 {sumx=sumx+x;sumy=sumy+y;count=count+1;}
            x=x+1;
        }
        y=y+1;
    }
    ft_require(count,"blue plane corner ring");return cg_v(sumx/count,sumy/count,count);
}

fn test_new_project_formats_and_reference_plane_controls() {
    let original=tc_path("collision-bin.pcad");ui_copy(tc_fixture("extruded-rectangle.pcad"),original);
    ui_open(original,"selects a dimension",1);
    ui_key("Control_L+n");
    ui_verify("New project");
    ft_eq(ui_pixel("new-project-bar.png",300,55),0x141e22,"new project bar");
    ui_type("collision-bin");
    ui_key("Return");
    ui_verify("File already exists");
    ui_key("Control_L+a");
    ui_type("fresh-proj");
    ui_key("Return");
    ui_verify("New project: fresh-proj.pcad");
    ui_save();
    let fresh_dst=tc_path("fresh-proj.pcad");
    ft_ok(tc_files_same(original,tc_fixture("extruded-rectangle.pcad")),"original project preserved");
    ft_ok(ft_p_starts(tc_read(fresh_dst),"PCAD"),"bare name defaults to binary");
    let doc=tc_document(fresh_dst);tc_fields(tc_row(doc,"items",0),"{\"name\":\"fresh-proj\"}");
    plain_part(ui_item_nodes(doc,0));
    ui_key("Control_L+n");
    ui_verify("New project");
    ui_key("Control_L+a");
    ui_type("fresh-json.pcad.json");
    ui_key("Return");
    ui_verify("New project: fresh-json.pcad.json");
    ui_save();
    let fresh_json_dst=tc_path("fresh-json.pcad.json");
    ft_eq(load8(tc_read(fresh_json_dst)),123,"explicit JSON extension");
    tc_fields(tc_row(tc_load(fresh_json_dst),"items",0),"{\"name\":\"fresh-json\"}");
    ui_key("Shift_L+n");
    ui_verify("Created Part 2");
    plain_part(tc_get(inspect_part(),"cad/nodes"));
    ui_click(232,290);
    ui_verify("Hidden Top");
    ui_key("Control_L+z");
    ui_verify("Part 2  |  Solid");
    let visible=tc_get(inspect_part(),"tree/planeVisibility/plane-top");
    ft_ok(!visible || j_value(visible),"undo restores default visibility");
    ui_pointer(300,110);
    ui_sync(120);
    let rest=ui_frame("plane-rest.png");
    ui_pointer(540,240);
    ui_sync(150);
    let hover=ui_frame("plane-hover-3d.png");
    ft_gt(tc_changed(rest,hover,254,76,960,640),500,"3D plane hover highlight");image_free(hover);
    ui_click(540,240);
    ui_verify("Selected Front");
    ui_pointer(300,110);
    ui_sync(120);
    let selected=ui_frame("plane-selected-3d.png");
    ft_gt(tc_changed(rest,selected,254,76,960,640),2000,"3D plane selection highlight");
    let ring=plane_ring(selected,545,210,595);let hx=load64(ring);let hy=load64(ring+8);image_free(selected);
    ui_drag(1,hx,hy,(hx+72),(hy-36));
    ui_verify("Resized Front");
    let resized=ui_frame("plane-resized-3d.png");ring=plane_ring(resized,590,150,700);image_free(resized);
    ft_gt(load64(ring),hx+30,"ring moved right");ft_lt(load64(ring+8),hy-15,"ring moved up");
    let bounds=tc_get(inspect_part(),"tree/planeBounds/plane-front");
    ft_eq(cg_j_count(bounds),4,"saved plane bounds");
    ft_gt(tc_num(tc_at(bounds,1)),60000000,"width");ft_gt(tc_num(tc_at(bounds,3)),60000000,"height");
    ui_key("Control_L+z");
    ui_verify("Part 2  |  Solid");
    ft_ok(!tc_get(inspect_part(),"tree/planeBounds/plane-front"),"resize undone");
    ui_click(300,110);
    ui_verify("Selection cleared");
    ui_pointer(80,290);
    ui_sync(150);
    let tree=ui_frame("plane-hover-tree.png");
    ft_gt(tc_changed(rest,tree,254,76,960,640),500,"highlight plane from tree");image_free(tree);image_free(rest);
    ui_click(70,290);
    ui_verify("Selected Top");
    ui_click(100,622);
    ui_verify("Editing Sketch 1");
    ui_click(460,320);
    ui_click(560,400);
    ui_verify("Sketch edited");
    ui_pointer(620,360);
    ui_sync(0);
    ui_button(3,1);
    ui_sync(0);
    let step=1;
    while step<=8 {
        ui_pointer((620-(step*18)),(360-(step*12)));
        ui_sync(0);
        tc_wait(20);
        step=step+1;
    }
    ui_button(3,0);
    ui_sync(150);
    let orbit=ui_frame("plane-orbit-sketch.png");
    ft_gt(ui_sketch_samples(orbit,76,640),100,"sketch visible after orbit");image_free(orbit);
    ui_click(600,350);
    ui_click(680,410);
    ui_verify("Sketch edited");
    ui_key("n");
    ui_verify("Normal to sketch");
    let nodes=tc_get(inspect_part(),"cad/nodes");
    ft_eq(cg_j_count(tc_select(nodes,"type","sketchCornerRectangle")),2,"rectangles before and after orbit");
    ui_key("F12");
    ui_verify("Part workspace");
    ui_save();
    ui_key("Escape");
    ui_key("Escape");
    ui_closed();
    return 0;
}
