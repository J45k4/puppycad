import "support/live.flex";

fn before_all() {return ui_setup("3600x1600x24");}
fn after_each() {return live_close();}
fn after_all() {return ui_cleanup();}

fn esp_step(steps,name) {
    let ops=j_get(steps,name);
    if j_kind(ops)==4 {ops=j_get(ops,"ops");}
    let result=live_step(steps,name);
    live_ok(result);
    ft_eq(j_integer(result,"applied"),cg_j_count(ops),name);
    return result;
}

fn esp_shot(name) {return live_shot(ft_p_cat3("esp32-",name,".png"),"{}",1000);}

fn esp_component(expected) {
    let q=live_board();
    if expected {ft_str_eq(j_string(q,"selectedComponentId"),expected,"selected U1");}
    else {ft_ok(!j_value(j_get(q,"selectedComponentId")),"no component selected");}
    return 0;
}

fn esp_electronics(steps) {
    esp_step(steps,"circuit");
    let erc=j_get(live_query("{\"include_netlist\":true}"),"erc");
    tc_fields(erc,"{\"componentCount\":23,\"errorCount\":0,\"warningCount\":0}");
    live_action("{\"op\":\"open_netlist\",\"open\":true,\"tab\":\"nets\"}");
    esp_shot("netlist");
    live_action("{\"op\":\"open_netlist\",\"open\":false}");
    esp_step(steps,"schematic");esp_shot("circuit");
    live_action("{\"op\":\"open_schematic\",\"open\":false}");
    esp_step(steps,"board");
    let drc=j_get(live_board(),"drc");
    tc_fields(drc,"{\"placementCount\":23,\"unroutedCount\":0,\"errorCount\":0}");
    esp_shot("pcb-2d");
    let netlist=j_get(live_query("{\"include_netlist\":true}"),"netlist");
    let u1=j_string(tc_one(j_get(netlist,"components"),"reference","U1"),"id");
    let power=j_string(tc_named(j_get(netlist,"nets"),"3V3"),"id");
    ft_require(load8(u1) && load8(power),"component and power net IDs");
    live_ok(live_action("{\"op\":\"focus_pcb_item\",\"component\":\"U1\"}"));
    esp_component(u1);esp_shot("pcb-2d-focus-u1");
    live_ok(live_action("{\"op\":\"focus_pcb_item\",\"net\":\"3V3\"}"));
    ft_str_eq(j_string(live_board(),"selectedNetId"),power,"selected 3V3 net");
    let path=pc_first(tc_json("[\"servo.net\",\"servo.net.json\",\"servo.kicad_pcb\"]"));
    while path {
        let out=tc_path(j_value(path));
        live_ok(live_export(out,"export"));ft_gt(tc_file_size(out),200,j_value(path));
        path=load64(path+24);
    }
    let kicad=tc_read(tc_path("servo.kicad_pcb"));
    let token=pc_first(tc_json("[\"(kicad_pcb\",\"ESP32-WROOM\",\"USB_C\",\"JST_PH_2\",\"SOT-23-6\",\"(segment\",\"(via\",\"(zone\"]"));
    while token {ft_str_has(kicad,j_value(token),j_value(token));token=load64(token+24);}
    return u1;
}

fn esp_hover(x,y,name) {
    ui_pointer(x-2,y-2);ui_sync(50);ui_pointer(x,y);ui_sync(160);
    return tc_image_read(esp_shot(name));
}

fn esp_hover_u1(u1,prefix) {
    esp_component(u1);esp_shot(m_cat(prefix,"-focus-u1"));
    ui_click(310,160);esp_component(0);
    image_free(esp_hover(480,340,m_cat(prefix,"-hover-u1")));
    return 0;
}

fn esp_trace(img,x0,y0,x1,y1) {
    let y=y0;
    while y<y1 {
        let x=x0;
        while x<x1 {
            let c=tc_pixel(img,x,y);
            if (c&255)>175 && (c>>16)<110 && ((c>>8)&255)>120 {return cg_v(x,y,0);}
            x=x+1;
        }
        y=y+1;
    }
    ft_require(0,m_cat("no B.Cu trace in region starting at x=",m_int(x0)));
    return 0;
}

fn esp_gold(img) {
    let y=130;let n=0;
    while y<460 {
        let x=280;
        while x<660 {
            let c=tc_pixel(img,x,y);
            if (c>>16)>190 && ((c>>8)&255)>130 && (c&255)<100 {n=n+1;}
            x=x+1;
        }
        y=y+1;
    }
    return n;
}

fn esp_trace_hover(point,base,name,pick) {
    let x=load64(point);let y=load64(point+8);
    let gold=esp_hover(x,y,name);
    ft_gt(esp_gold(gold),base+40,name);image_free(gold);
    if pick {ui_click(x,y);esp_component(0);}
    return 0;
}

fn esp_bottom(u1) {
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"3d\",\"preset\":\"iso\"}");
    esp_shot("pcb-3d-iso");
    live_ok(live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"3d\",\"preset\":\"iso\",\"focusComponent\":\"U1\"}"));
    esp_hover_u1(u1,"pcb-3d");
    live_action("{\"op\":\"open_pcb\",\"open\":true,\"view\":\"3d\",\"preset\":\"bottom\"}");
    let img=tc_image_read(esp_shot("pcb-3d-bottom"));
    let a=esp_trace(img,550,260,600,305);let b=esp_trace(img,445,330,480,365);
    let base=esp_gold(img);
    // Empty space inside a diagonal trace's bounding box must not select it.
    let x=load64(a)-12;let y=load64(a+8)-12;
    ft_lt(tc_pixel(img,x,y)&255,150,"empty board");image_free(img);
    let empty=esp_hover(x,y,"pcb-3d-bottom-hover-empty");
    ft_le(esp_gold(empty),base+5,"no highlight inside empty bounds");image_free(empty);
    esp_trace_hover(a,base,"pcb-3d-bottom-hover-diag1",1);
    esp_trace_hover(b,base,"pcb-3d-bottom-hover-diag2",1);
    ui_click(310,160);ui_drag(3,480,300,510,275);
    let tilted=tc_image_read(esp_shot("pcb-3d-bottom-tilted"));
    // Follow the same VBAT net on its wide diagonal near the top edge.
    let trace=esp_trace(tilted,519,272,533,287);base=esp_gold(tilted);image_free(tilted);
    return esp_trace_hover(trace,base,"pcb-3d-bottom-tilted-hover",0);
}

fn esp_white(path) {
    let img=tc_image_read(path);let y=76;let count=0;
    while y<image_height(img)-30 {
        let x=image_width(img)*22/100;
        while x<image_width(img)-10 {
            let c=tc_pixel(img,x,y);
            if (c>>16)>215 && ((c>>8)&255)>215 && (c&255)>215 {count=count+1;}
            x=x+1;
        }
        y=y+1;
    }
    image_free(img);return count;
}

fn esp_silk(steps,path) {
    esp_step(steps,"silk");
    let board=live_board();let texts=tc_get(board,"pcb/0/texts");
    ft_eq(cg_j_count(texts),3,"three labels");tc_fields(j_get(board,"drc"),"{\"errorCount\":0}");
    let edit=tc_json("{\"save\":true,\"ops\":[{\"op\":\"update_pcb_text\",\"text\":\"ESP32-S3 CTRL\",\"rotation\":0},{\"op\":\"remove_pcb_text\"}]}");
    cg_j_text(tc_row(edit,"ops",0),"id",j_string(tc_at(texts,0),"id"));
    cg_j_text(tc_row(edit,"ops",1),"id",j_string(tc_at(texts,2),"id"));
    tc_fields(live_call("cad_apply",edit),"{\"ok\":true,\"applied\":2}");
    texts=tc_get(live_board(),"pcb/0/texts");
    ft_eq(cg_j_count(texts),2,"temporary label removed");
    ft_str_eq(j_string(tc_at(texts,0),"text"),"ESP32-S3 CTRL","front label changed");
    let file=tc_path("silk-check.kicad_pcb");let args=j_object();
    cg_j_text(args,"input",path);cg_j_text(args,"output",file);live_call("cad_export",args);
    let kicad=tc_read(file);
    ft_str_has(kicad,"(gr_text \"ESP32-S3 CTRL\"","front text");ft_str_has(kicad,"(layer \"F.SilkS\")","front layer");
    ft_str_has(kicad,"(gr_text \"BOT REV1\"","back text");ft_str_has(kicad,"(layer \"B.SilkS\")","back layer");
    ft_str_has(kicad,"(justify mirror)","mirrored back text");
    let doc=tc_output(ft_vec_push(tc_cmd("--dump"),path),0);
    ft_eq(cg_j_count(tc_get(doc,"electrical/boards/0/texts")),2,"binary label round trip");
    live_action("{\"op\":\"open_pcb\",\"view\":\"3d\",\"preset\":\"top\",\"visibleLayers\":[\"F.Cu\",\"F.Silk\",\"Board\"]}");
    let on=esp_white(esp_shot("pcb-3d-silk-on"));
    live_action("{\"op\":\"open_pcb\",\"view\":\"3d\",\"preset\":\"top\",\"visibleLayers\":[\"F.Cu\",\"Board\"]}");
    ft_gt(on,esp_white(esp_shot("pcb-3d-silk-off"))+80,"front silk visible");
    live_action("{\"op\":\"open_pcb\",\"view\":\"3d\",\"visibleLayers\":\"all\"}");
    return live_action("{\"op\":\"open_pcb\",\"open\":false}");
}

fn esp_tray(steps,u1) {
    esp_step(steps,"tray");
    let result=esp_step(steps,"sync");
    let id=j_string(result,"lastCreatedId");ft_require(load8(id),"synced PCB occurrence");
    let measure=tc_json("{\"b\":\"TrayOcc\"}");cg_j_text(measure,"a",id);
    let gap=live_call("cad_measure",measure);
    live_ok(gap);tc_near(j_get(gap,"minGapMm"),4000000,49999,"4 mm standoffs");
    live_shot("esp32-pcb-assembly.png","{\"view\":\"iso\",\"fit\":true}",1000);
    image_free(esp_hover(480,330,"asm-hover-test"));
    live_ok(live_action("{\"op\":\"focus_pcb_item\",\"component\":\"U1\"}"));
    esp_hover_u1(u1,"asm");
    ui_click(480,340);esp_component(u1);
    let step=tc_path("controller-asm.step");
    let args=tc_json("{\"assembly\":\"ControllerAssembly\",\"mode\":\"export\"}");cg_j_text(args,"output",step);
    live_ok(live_call("cad_export",args));
    ft_gt(tc_file_size(step),400,"controller assembly STEP");
    return 0;
}

fn esp_bom(steps) {
    esp_step(steps,"bom");
    let report=live_query("{\"include_bom\":true,\"assembly\":\"ControllerAssembly\"}");
    live_ok(report);
    tc_fields(tc_get(report,"bom/summary"),"{\"actuatorLines\":1,\"pcbLines\":1}");
    let csv=tc_path("servo-bom.csv");
    live_ok(live_export(csv,"export"));tc_file_has(csv,"STS3215-C018");

    ui_pointer(100,300);ui_sync(50);
    let i=0;
    while i<25 {ui_button(5,1);ui_button(5,0);ui_sync(10);i=i+1;}
    tc_wait(150);
    let tree=tc_image_read(esp_shot("design-tree-bottom"));
    let y=image_height(tree)-100;let bright=0;
    while y<image_height(tree)-10 {
        let x=12;
        while x<240 {
            let c=tc_pixel(tree,x,y);
            if (c>>16)>110 || ((c>>8)&255)>110 || (c&255)>110 {bright=bright+1;}
            x=x+1;
        }
        y=y+1;
    }
    image_free(tree);ft_gt(bright,40,"bottom tree rows visible");

    ui_click(685,55);ui_verify("BOM opened");
    let start=ft_proc_now_ms();i=0;
    while i<120 {ui_pointer(350+(i%40)*8,180+(i%25)*8);i=i+1;}
    i=0;while i<25 {ui_button(5,1);ui_button(5,0);i=i+1;}
    ui_sync(0);
    live_ok(tc_output(live_cmd("status"),0));
    ft_lt(ft_proc_now_ms()-start,1000,"BOM hover and scroll burst under a second");
    return 0;
}

// Exercise the local line protocol directly. A stalled large-canvas redraw
// should fail this request promptly even if a bridge would keep retrying.
fn esp_socket(request) {
    let path=ft_getenv("PUPPYCAD_LIVE_SOCK");let len=m_len(path);
    ft_require(len<108,"local socket path");
    let addr=ft_p_zero(m_take(110),110);store8(addr,1);
    ft_p_copy(addr+2,path,len);
    let fd=syscall(41,1,1,0,0,0,0);
    ft_require(fd>=0,"open AF_UNIX stream");
    let timeout=ft_p_zero(m_take(16),16);store64(timeout,5);
    ft_require_eq(syscall(54,fd,1,20,timeout,16,0),0,"receive timeout");
    ft_require_eq(syscall(54,fd,1,21,timeout,16,0),0,"send timeout");
    ft_require_eq(syscall(42,fd,addr,len+3,0,0,0),0,"connect to editor");
    let wire=m_cat(j_encode(request),"\n");let bytes=m_len(wire);
    ft_require_eq(syscall(1,fd,wire,bytes,0,0,0),bytes,"send short command");
    syscall(48,fd,1,0,0,0,0);
    let buffer=ft_buf_new();let chunk=m_take(65536);let n=1;
    while n>0 {
        n=syscall(0,fd,chunk,65536,0,0,0);
        ft_require(n>=0,"read live response before timeout");
        ft_buf_append(buffer,chunk,n);
    }
    syscall(3,fd,0,0,0,0,0);
    return live_ok(tc_json(ft_buf_data(buffer)));
}

fn esp_ultrawide(path) {
    live_close();live_open(path);
    esp_socket(tc_json("{\"cmd\":\"apply\",\"ops\":[{\"op\":\"open_pcb\",\"open\":true,\"view\":\"2d\"}]}"));
    ffi_call(ui_x("XMoveWindow"),ui_dpy,ui_win,0,0,0,0);
    ui_resize(3440,1440);tc_wait(300);
    let attr=ft_p_zero(m_take(160),160);
    ft_require(ffi_call_i32(ui_x("XGetWindowAttributes"),ui_dpy,ui_win,attr,0,0,0),"ultrawide window");
    ft_eq(load64(attr+8)&0xffffffff,3440,"ultrawide width");
    ft_eq(load64(attr+8)>>32,1440,"ultrawide height");
    let out=live_output("esp32-pcb-2d-ultrawide.png");
    let request=tc_json("{\"cmd\":\"screenshot\"}");cg_j_text(request,"out",out);
    esp_socket(request);
    let image=tc_image_read(out);
    ft_gt(image_width(image),1000,"ultrawide screenshot after downsampling");
    image_free(image);
    let i=0;
    while i<40 {ui_pointer(600+i*20,500+(i%5)*10);ui_sync(5);i=i+1;}
    ui_button(2,1);i=0;
    while i<30 {ui_pointer(1600+i*6,700+i*3);ui_sync(5);i=i+1;}
    ui_button(2,0);ui_sync(0);
    let start=ft_proc_now_ms();
    esp_socket(tc_json("{\"cmd\":\"status\"}"));
    ft_lt(ft_proc_now_ms()-start,2000,"status after panning a canvas over 16 MiB");
    ft_eq(tc_reap(ui_pid,0),-1,"editor still running");
    return 0;
}

fn test_esp32_servo_controller() {
    let steps=live_scenario("esp32-controller");
    let path=tc_path("esp32-servo-controller.pcad");live_open(path);
    let u1=esp_electronics(steps);
    esp_bottom(u1);
    esp_silk(steps,path);
    esp_tray(steps,u1);
    esp_bom(steps);
    esp_ultrawide(path);
    return 0;
}

fn test_multistart_routing_respects_the_usb_pair_skew_limit() {
    live_open(tc_path("usb.pcad"));
    let steps=live_scenario("esp32-controller");
    esp_step(steps,"circuit");
    // All seven candidates connect the board. The layout with the fewest
    // vias used to win even though the two USB traces differed by too much.
    let route=tc_find(tc_get(steps,"board/ops"),"op","auto_route_pcb");
    cg_j_int(route,"seed",1);cg_j_int(route,"seeds",7);
    esp_step(steps,"board");
    let report=j_get(live_board(),"drc");
    tc_fields(report,"{\"unroutedCount\":0,\"errorCount\":0}");
    tc_issue(report,"diff_pair_skew",0);
    return 0;
}
