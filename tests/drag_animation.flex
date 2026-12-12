import "support/drag.flex";

fn before_all() {return live_setup("960x640x24");}
fn after_all() {return live_cleanup();}

fn orange_center(img,y0,y1) {
    let y=y0;let sx=0;let sy=0;let n=0;
    while y<y1 {
        let x=300;
        while x<620 {
            let c=tc_pixel(img,x,y);let r=c>>16;let g=(c>>8)&255;let b=c&255;
            if r>155 && g>55 && g<150 && b<80 && r-b>90 {
                sx=sx+x;sy=sy+y;n=n+1;
            }
            x=x+1;
        }
        y=y+1;
    }
    ft_require(n,"orange bar visible in studio render");return cg_v(sx/n,sy/n,n);
}

fn drag_arm(point,dx,dy) {
    let x=load64(point);let y=load64(point+8);
    return drag_steps(x,y,x+dx,y+dy,8,120,600,0,0);
}

fn test_drag_passive_gear_locked_joint_and_four_bar() {
    live_example("drag-arms");
    let path=live_output("drag-synthetic-top.png");live_capture(path,"{\"studio\":true}");
    let img=tc_image_read(path);let arm=orange_center(img,100,220);let locked=orange_center(img,240,380);
    image_free(img);
    drag_arm(arm,60,20);
    let gear=drag_assembly("gear.json");
    let a=tc_num(tc_rotation(gear,"ArmA"));let b=tc_num(tc_rotation(gear,"ArmB"));
    ft_gt(cg_abs(b),5000000,"passive arm rotated");
    ft_lt(cg_abs(a+b),100000,"gear symmetry");
    ft_lt(tc_dist(tc_translation(gear,"ArmB"),tc_json("{\"x\":20,\"y\":0,\"z\":8}")),50000,"joint remains pinned");
    let joint=tc_named(j_get(gear,"mates"),"JointB");
    let servo=tc_find(j_get(gear,"actuators"),"mateId",j_string(joint,"id"));
    tc_fields(servo,"{\"exclude_from_bom\":true}");

    live_undo();
    let undone=drag_assembly("undo.json");
    tc_near(tc_rotation(undone,"ArmA"),0,49999,"undo master");tc_near(tc_rotation(undone,"ArmB"),0,49999,"undo slave");
    drag_arm(locked,60,25);
    let fixed=drag_assembly("locked.json");
    ft_lt(tc_dist(tc_translation(fixed,"LockedArm"),tc_json("{\"x\":0,\"y\":0,\"z\":8}")),50000,"locked pivot stationary");
    tc_near(tc_rotation(fixed,"LockedArm"),0,49999,"zero travel respected");

    live_example("drag-linkage");tc_wait(150);drag_arm(arm,55,15);
    let bars=drag_assembly("four-bar.json");
    a=tc_num(tc_rotation(bars,"ArmA"));b=tc_num(tc_rotation(bars,"ArmB"));
    ft_gt(cg_abs(b),5000000,"four-bar moved");ft_lt(cg_abs(a-b),100000,"parallelogram stays aligned");
    return 0;
}
