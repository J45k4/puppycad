import "support/drag.flex";

fn before_all() {return live_setup("960x640x24");}
fn after_all() {return live_cleanup();}

fn copper_center_x(img,y0,y1) {
    let y=y0;let sx=0;let n=0;
    while y<y1 {
        let x=80;
        while x<880 {
            let c=tc_pixel(img,x,y);let r=c>>16;let g=(c>>8)&255;let b=c&255;
            if r>150 && g>70 && g<160 && b<110 && r-b>55 {
                sx=sx+x;n=n+1;
            }
            x=x+1;
        }
        y=y+1;
    }
    return cg_v(sx,n,0);
}

fn test_grounded_blocks_drag_and_pcb_follows_ungrounded_group() {
    let ops=tc_json("{\"ops\":[{\"op\":\"create_part\",\"name\":\"Base\",\"color\":\"#4c6b78\"},{\"op\":\"add_sketch\",\"plane\":\"XY\"},{\"op\":\"add_rectangle\",\"cx\":0,\"cy\":0,\"width\":60,\"height\":40},{\"op\":\"extrude\",\"depth\":10},{\"op\":\"create_assembly\",\"name\":\"GroundAsm\"},{\"op\":\"insert_occurrence\",\"assembly\":\"GroundAsm\",\"part\":\"Base\",\"name\":\"BaseOcc\"},{\"op\":\"ground_occurrence\",\"assembly\":\"GroundAsm\",\"instance\":\"BaseOcc\"},{\"op\":\"set_camera\",\"yaw\":0,\"pitch\":85,\"zoom\":160,\"pan\":[0,0,0]}]}");
    live_ok(live_call("cad_apply",ops));
    tc_wait(150);
    let before_g=drag_assembly("before_g.json");
    drag_steps(480,350,590,350,6,60,300,0,0);
    let after_g=drag_assembly("after_g.json");
    ft_lt(tc_dist(tc_translation(after_g,"BaseOcc"),tc_translation(before_g,"BaseOcc")),10000,"grounded occurrence stays anchored on drag");

    // Ungrounded Carrier + synced PCB fastened together: dragging Carrier must move PCB overlay live!
    live_close();
    live_open(tc_path("pcb_group.pcad"));
    let p_ops=tc_json("{\"fit\":true,\"ops\":[{\"op\":\"create_part\",\"name\":\"Carrier\",\"color\":\"#55606e\"},{\"op\":\"add_sketch\",\"plane\":\"XY\"},{\"op\":\"add_rectangle\",\"cx\":20,\"cy\":20,\"width\":40,\"height\":40},{\"op\":\"extrude\",\"depth\":6},{\"op\":\"set_board_outline\",\"width\":40,\"height\":40,\"thickness\":1.6},{\"op\":\"add_net\",\"name\":\"SIG\"},{\"op\":\"add_track\",\"net\":\"SIG\",\"layer\":\"F.Cu\",\"start\":[4,20],\"end\":[36,20],\"width\":2.5},{\"op\":\"add_track\",\"net\":\"SIG\",\"layer\":\"F.Cu\",\"start\":[4,12],\"end\":[36,12],\"width\":2.5},{\"op\":\"add_track\",\"net\":\"SIG\",\"layer\":\"F.Cu\",\"start\":[4,28],\"end\":[36,28],\"width\":2.5},{\"op\":\"create_assembly\",\"name\":\"GroupAsm\"},{\"op\":\"insert_occurrence\",\"assembly\":\"GroupAsm\",\"part\":\"Carrier\",\"name\":\"CarrierOcc\"},{\"op\":\"sync_pcb_to_3d\",\"assembly\":\"GroupAsm\",\"name\":\"PcbOcc\",\"translation\":[0,0,6]},{\"op\":\"add_mate\",\"assembly\":\"GroupAsm\",\"type\":\"fasten\",\"name\":\"Mount\",\"a\":{\"instance\":\"CarrierOcc\",\"position\":[20,20,6]},\"b\":{\"instance\":\"PcbOcc\",\"position\":[20,20,0]}},{\"op\":\"set_camera\",\"yaw\":0,\"pitch\":89,\"zoom\":260}]}");
    live_ok(live_call("cad_apply",p_ops));
    tc_wait(200);
    let p_before=live_output("pcb-drag-before.png");
    let p_mid=live_output("pcb-drag-mid.png");
    live_capture(p_before,"{\"studio\":true}");
    let img0=tc_image_read(p_before);
    let c0=copper_center_x(img0,120,560);
    image_free(img0);
    ft_gt(load64(c0+8),20,"assembly PCB copper visible before drag");
    let cx0=load64(c0)/load64(c0+8);
    drag_steps(cx0,340,cx0+140,340,8,80,400,p_mid,8);
    let img1=tc_image_read(p_mid);
    let c1=copper_center_x(img1,120,560);
    image_free(img1);
    ft_gt(load64(c1+8),20,"assembly PCB copper visible mid-drag");
    let cx1=load64(c1)/load64(c1+8);
    ft_gt(cx1-cx0,50,"PCB overlay tracks dragged Carrier group live mid-drag");
    let after_p=drag_assembly("after_p.json");
    let dc=tc_dist(tc_translation(after_p,"CarrierOcc"),tc_json("{\"x\":0,\"y\":0,\"z\":0}"));
    ft_gt(dc,2000000,"ungrounded Carrier moved on drag");
    let tp=tc_translation(after_p,"PcbOcc");
    let tc=tc_translation(after_p,"CarrierOcc");
    ft_lt(cg_abs(tc_num(j_get(tp,"x"))-tc_num(j_get(tc,"x"))),100000,"PcbOcc X follows CarrierOcc");
    ft_lt(cg_abs(tc_num(j_get(tp,"y"))-tc_num(j_get(tc,"y"))),100000,"PcbOcc Y follows CarrierOcc");
    return 0;
}
