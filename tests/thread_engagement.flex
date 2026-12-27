// A socket head, a cylindrical shank and a blind tap drill. Exercise the
// physical test using saved facets, independently of any robot generator.
import "support/slider.flex";

fn before_all() {return tc_setup();}
fn after_all() {return tc_cleanup();}

fn thread_test_tri(f,a,b,c) {
    j_add(f,0,j_number(a));j_add(f,0,j_number(b));j_add(f,0,j_number(c));return 1;
}

// Revolve four radius / z rows. The bottom and top have independent caps.
fn thread_test_solid(part,profile) {
    let node=tc_json("{\"id\":\"body\",\"name\":\"Solid\",\"type\":\"faceted\",\"operation\":\"newBody\",\"import\":{\"format\":\"step-faceted-v1\",\"file\":\"part.step\",\"sha256\":\"0123456789abcdef0123456789abcdef0123456789abcdef0123456789abcdef\",\"entity\":1,\"name\":\"Solid\"}}");
    let v=j_array();let f=j_array();let rings=tc_json(profile);
    let r=0;
    while r<4 {
        let row=tc_at(rings,r);let radius=cg_number(tc_at(row,0));
        let i=0;
        while i<16 {
            let p=j_array();
            j_add(p,0,cg_json_number(radius*cg_cos(22500*i)/1000000));
            j_add(p,0,cg_json_number(radius*cg_sin(22500*i)/1000000));
            j_add(p,0,tc_copy(tc_at(row,1)));j_add(v,0,p);
            let a=r*16+i;let b=r*16+(i+1)%16;
            if r<3 {
                thread_test_tri(f,a,b,b+16);thread_test_tri(f,a,b+16,a+16);
            }
            if i>=1 && i<15 {
                if r==0 {thread_test_tri(f,0,b,a);}
                if r==3 {thread_test_tri(f,48,a,b);}
            }
            i=i+1;
        }
        r=r+1;
    }
    j_add(node,"vertices",v);j_add(node,"triangles",f);
    let nodes=j_array();j_add(nodes,0,node);
    tc_set(part,"data/cad/nodes",nodes);return 1;
}

fn thread_test_fixture() {
    let doc=tc_load(tc_arm);tc_set(doc,"selectedPath",tc_json("[2]"));
    thread_test_solid(tc_row(doc,"items",0),"[[3.5,-4],[3.5,0],[2,0],[2,10]]");
    thread_test_solid(tc_row(doc,"items",1),"[[1.65,11],[1.65,5],[8,5],[8,14]]");
    let data=tc_data(doc);
    tc_update(data,"{\"instances\":[{\"id\":\"a\",\"name\":\"A\",\"partId\":\"part-base\"},{\"id\":\"b\",\"name\":\"B\",\"partId\":\"part-arm\"}],\"connectors\":[],\"mates\":[],\"actuators\":[]}");
    ground_link(data,"a","{\"x\":0,\"y\":0,\"z\":0}");ground_link(data,"b","{\"x\":0,\"y\":0,\"z\":0}");
    let m=tc_json("{\"rules\":{\"checkSupport\":false},\"interfaces\":[],\"connections\":[]}");
    let s=tc_json("{\"id\":\"s\",\"partId\":\"part-base\",\"name\":\"Seat\",\"kind\":\"bolt_pattern\",\"role\":\"external_thread\",\"thread\":\"M4\",\"origin\":{\"x\":0,\"y\":0,\"z\":0},\"axis\":{\"x\":0,\"y\":0,\"z\":1},\"uAxis\":{\"x\":1,\"y\":0,\"z\":0},\"thicknessMm\":10,\"holes\":[[0,0]]}");
    let t=tc_copy(s);
    tc_update(t,"{\"id\":\"p\",\"name\":\"Pilot\",\"partId\":\"part-arm\",\"role\":\"thru\",\"holeDiameterMm\":3.3,\"thicknessMm\":6,\"axis\":{\"x\":0,\"y\":0,\"z\":-1},\"origin\":{\"x\":0,\"y\":0,\"z\":5}}");
    j_add(j_get(m,"interfaces"),0,s);j_add(j_get(m,"interfaces"),0,t);
    j_add(j_get(m,"connections"),0,tc_json("{\"id\":\"thread\",\"name\":\"Tap\",\"kind\":\"thread_engagement\",\"a\":{\"instanceId\":\"a\",\"interface\":\"Seat\"},\"b\":{\"instanceId\":\"b\",\"interface\":\"Pilot\",\"holeIndex\":0}}"));
    cg_j_set(doc,"mechanical",m);return doc;
}

fn thread_test_check(doc) {
    let path=tc_write(tc_path("thread.json"),j_encode(doc));
    let binary=tc_convert("--pack",path,tc_path("thread.pcad"));
    return j_get(tc_output(tc_project(binary,"query --mrc"),0),"mrc");
}

fn thread_test_reject(doc) {
    let report=thread_test_check(doc);
    tc_issue(report,"invalid_thread_engagement",1);tc_issue(report,"mesh_collision",1);return 1;
}

fn test_thread_driver_access_from_head_and_selected_pilot() {
    let doc=thread_test_fixture();
    let checks=tc_json("[{\"id\":\"socket\",\"type\":\"toolAccess\",\"connection\":\"Tap\",\"side\":\"a\",\"diameterMm\":3,\"lengthMm\":20,\"reverse\":true,\"offsetMm\":4.01}]");
    cg_j_set(tc_get(doc,"mechanical/rules"),"checks",checks);
    tc_fields(tc_row(thread_test_check(doc),"checks",0),"{\"holesChecked\":1,\"status\":\"passed\"}");
    tc_set(checks,"0/offsetMm",j_number(3));
    tc_issue(thread_test_check(doc),"tool_access_blocked",1);
    cg_j_set(tc_at(checks,0),"against",tc_json("[\"B\"]"));
    tc_fields(tc_row(thread_test_check(doc),"checks",0),"{\"holesChecked\":1,\"status\":\"passed\"}");
    tc_set(checks,"0/against",tc_json("[\"A\",\"B\"]"));
    tc_issue(thread_test_check(doc),"tool_access_blocked",1);
    tc_set(doc,"mechanical/interfaces/1/holes",tc_json("[[4,0],[0,0]]"));
    tc_set(doc,"mechanical/connections/0/b/holeIndex",j_number(1));
    tc_set(checks,"0/side",j_text("b"));tc_set(checks,"0/reverse",j_new(5,0));
    tc_set(checks,"0/offsetMm",j_number(10));
    tc_fields(tc_row(thread_test_check(doc),"checks",0),"{\"holesChecked\":1,\"status\":\"passed\"}");
    return 0;
}

fn test_thread_contact_is_explicit_and_pair_specific() {
    let doc=thread_test_fixture();
    tc_fields(thread_test_check(doc),"{\"checkedPairs\":1,\"passedConnections\":1,\"errorCount\":0,\"collisionCount\":0}");
    let copy=tc_copy(doc);tc_set(copy,"mechanical/connections",j_array());
    tc_issue(thread_test_check(copy),"mesh_collision",1);
    let data=tc_data(doc);
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"c\",\"name\":\"C\",\"partId\":\"part-arm\"}"));
    ground_link(data,"c","{\"x\":0,\"y\":0,\"z\":0}");
    tc_fields(thread_test_check(doc),"{\"checkedPairs\":3,\"passedConnections\":1,\"collisionCount\":2}");
    return 0;
}

fn test_thread_rejects_blocked_pilot_embedded_head_and_overlong_screw() {
    let doc=thread_test_fixture();let part=tc_row(doc,"items",1);
    thread_test_solid(part,"[[1.65,9.95],[1.65,5],[8,5],[8,14]]");thread_test_reject(doc);
    thread_test_solid(part,"[[1.65,11],[1.65,-1],[8,-1],[8,14]]");thread_test_reject(doc);
    thread_test_solid(part,"[[1.25,11],[1.25,5],[8,5],[8,14]]");thread_test_reject(doc);
    doc=thread_test_fixture();tc_set(doc,"mechanical/interfaces/1/thicknessMm",j_number(4));thread_test_reject(doc);
    tc_set(doc,"mechanical/interfaces/0/thicknessMm",j_number(9));thread_test_reject(doc);
    return 0;
}

fn test_thread_rejects_wrong_pilot_misalignment_and_bad_specs() {
    let doc=thread_test_fixture();let c=tc_get(doc,"mechanical/connections/0");
    tc_set(c,"b/holeIndex",j_number(1));thread_test_reject(doc);
    tc_set(c,"b/holeIndex",j_text("0"));thread_test_reject(doc);
    tc_set(c,"b/holeIndex",j_number(0));cg_j_set(c,"allowOverlap",j_new(5,1));thread_test_reject(doc);
    doc=thread_test_fixture();tc_set(doc,"mechanical/interfaces/1/thread",j_text("M3"));thread_test_reject(doc);
    doc=thread_test_fixture();tc_set(tc_data(doc),"connectors/0/position/x",tc_json("0.1"));thread_test_reject(doc);
    doc=thread_test_fixture();c=tc_copy(tc_get(doc,"mechanical/connections/0"));cg_j_text(c,"id","other");
    j_add(tc_get(doc,"mechanical/connections"),0,c);thread_test_reject(doc);
    return 0;
}

fn thread_test_sweep(doc,samples) {
    let path=tc_write(tc_path("service.json"),j_encode(doc));
    let args=m_cat("query --mrc --animation Service --samples ",m_int(samples));
    return j_get(tc_output(tc_project(path,args),0),"mrc");
}

fn test_axial_rotation_can_reject_flush_shoulder_but_not_intruding_shank() {
    let doc=thread_test_fixture();let m=tc_get(doc,"mechanical");
    tc_set(m,"connections",j_array());tc_set(m,"interfaces",j_array());
    tc_update(j_get(m,"rules"),"{\"minClearanceMm\":0,\"checkPhysicalContact\":false}");
    let part=tc_row(doc,"items",1);
    thread_test_solid(part,"[[2.15,11],[2.15,0],[8,0],[8,14]]");
    let data=tc_data(doc);
    tc_update(tc_row(data,"mates",0),"{\"type\":\"revolute\",\"name\":\"Spin\",\"limits\":[0,360]}");
    tc_set(data,"animations",tc_json("[{\"name\":\"Service\",\"id\":\"test\",\"durationMs\":1000,\"tracks\":[{\"mateId\":\"ground-a\",\"easing\":\"linear\",\"keyframes\":[{\"t\":0,\"angle\":0},{\"t\":1000,\"angle\":360}]}]}]"));
    tc_fields(thread_test_sweep(doc,2),"{\"sweepComplete\":true,\"sweepProbes\":0,\"collisionCount\":0}");
    thread_test_solid(part,"[[1.65,11],[1.65,0],[8,0],[8,14]]");
    tc_issue(thread_test_sweep(doc,2),"mesh_collision",1);
    return 0;
}

fn test_thread_withdrawal_checks_axis_stroke_and_intermediate_motion() {
    let doc=thread_test_fixture();
    let c=tc_get(doc,"mechanical/connections/0");
    cg_j_int(c,"withdrawalMm",6);
    tc_update(tc_data(doc),"{\"animations\":[{\"id\":\"service\",\"name\":\"Service\",\"durationMs\":1200,\"tracks\":[{\"mateId\":\"ground-a\",\"easing\":\"smooth\",\"keyframes\":[{\"t\":0,\"position\":[0,0,0],\"rotation\":[0,0,0]},{\"t\":600,\"position\":[0,0,-6],\"rotation\":[0,0,3600]},{\"t\":1200,\"position\":[0,0,0],\"rotation\":[0,0,0]}]}]}]}");
    let r=thread_test_sweep(doc,9);
    tc_fields(r,"{\"sweepComplete\":true,\"checkedPairs\":1,\"errorCount\":0,\"collisionCount\":0}");
    tc_fields(tc_get(r,"connections/0"),"{\"holeIndex\":0,\"withdrawalMm\":6,\"engagementMm\":5}");
    // With only two samples, the screw clears the part at the middle
    // key. A cross-axis rotation or a sideways path must still be caught.
    let key=tc_get(tc_data(doc),"animations/0/tracks/0/keyframes/1");
    tc_set(key,"rotation",tc_json("[360,0,0]"));
    tc_issue(thread_test_sweep(doc,2),"mesh_collision",1);
    tc_set(key,"rotation",tc_json("[0,0,0]"));
    tc_set(key,"position",tc_json("[2,0,-6]"));
    tc_issue(thread_test_sweep(doc,2),"mesh_collision",1);
    tc_set(key,"position",tc_json("[0,0,1]"));
    tc_issue(thread_test_sweep(doc,5),"mesh_collision",1);
    tc_set(key,"position",tc_json("[0,0,-4]"));
    tc_set(c,"withdrawalMm",j_number(2));
    tc_issue(thread_test_sweep(doc,5),"mesh_collision",1);
    tc_set(c,"withdrawalMm",j_number(11));thread_test_reject(doc);
    return 0;
}

fn test_raw_overlap_measurements_identify_verified_thread_contacts() {
    let doc=thread_test_fixture();
    let path=tc_write(tc_path("thread-contact.json"),j_encode(doc));
    let report=tc_output(tc_project(path,"measure --mesh"),0);
    tc_fields(report,"{\"overlapCount\":1,\"threadContactCount\":1,\"otherOverlapCount\":0}");
    tc_fields(tc_get(report,"overlaps/0"),"{\"threadEngagementMm\":5}");
    tc_fields(tc_output(tc_project(path,"measure B A"),0),"{\"meshOverlapping\":true,\"threadEngagementMm\":5}");

    let data=tc_data(doc);
    j_add(j_get(data,"instances"),0,tc_json("{\"id\":\"c\",\"name\":\"C\",\"partId\":\"part-arm\"}"));
    ground_link(data,"c","{\"x\":0,\"y\":0,\"z\":0}");
    let scan=tc_output(tc_project(tc_write(path,j_encode(doc)),"measure --mesh"),0);
    tc_fields(scan,"{\"overlapCount\":3,\"threadContactCount\":1,\"otherOverlapCount\":2}");
    ft_ok(!tc_get(scan,"overlaps/0/threadEngagementMm"),"unverified overlaps are listed first");
    tc_fields(tc_get(scan,"overlaps/2"),"{\"threadEngagementMm\":5}");
    tc_set(doc,"mechanical/interfaces/1/thicknessMm",j_number(4));
    let failed=tc_output(tc_project(tc_write(path,j_encode(doc)),"measure --mesh"),0);
    tc_fields(failed,"{\"overlapCount\":3,\"threadContactCount\":0,\"otherOverlapCount\":3}");
    return 0;
}

fn test_thread_contact_rejects_bad_metadata_and_disabled_collisions() {
    let doc=thread_test_fixture();
    tc_set(doc,"mechanical/interfaces/1/holes",tc_json("[[]]"));thread_test_reject(doc);
    tc_set(doc,"mechanical/interfaces/1/holes",tc_json("[[0,0],[12,0]]"));
    tc_set(doc,"mechanical/connections/0/b",tc_json("{\"instanceId\":\"b\",\"interface\":\"Pilot\"}"));
    thread_test_reject(doc);
    doc=thread_test_fixture();
    cg_j_set(tc_get(doc,"mechanical/connections/0"),"allowContact",j_new(5,0));thread_test_reject(doc);
    doc=thread_test_fixture();
    cg_j_set(tc_get(tc_data(doc),"instances/0"),"collision",j_new(5,0));
    tc_issue(thread_test_check(doc),"invalid_thread_engagement",1);
    return 0;
}
