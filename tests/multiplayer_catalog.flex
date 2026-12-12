// Server catalog, browser event stream and command-line agent integration.
import "support/server.flex";

fn before_all() {return tc_setup();}
fn after_each() {return web_stop();}
fn after_all() {return web_cleanup();}

fn catalog_open(db) {
    // Use the server's PuppyBot domain classification with a tiny real PCB.
    let doc=tc_load(tc_fixture("extruded-rectangle.pcad"));
    cg_j_set(doc,"electrical",tc_load(tc_fixture("project/netlist.json")));
    let board=tc_write(tc_path("puppybot.pcad"),j_encode(doc));
    let seeds=ft_vec_new();ft_vec_push(seeds,board);ft_vec_push(seeds,tc_arm);
    ft_vec_push(seeds,tc_copy_file(tc_fixture("dimensions.pcad"),tc_path("untitled.pcad")));
    let health=web_start(tc_path(db),seeds);
    tc_fields(health,"{\"multiplayer\":true,\"projects\":3}");
    return 0;
}

fn catalog_duplicate() {
    web_post("/api/projects/assembly/duplicate?to=assembly-v2&name=Assembly%20V2.pcad","");
    web_verify_bytes("/api/projects/assembly-v2",tc_read(tc_arm),tc_file_size(tc_arm),"Assembly V2.pcad");
    return 0;
}

fn test_catalog_api() {
    catalog_open("catalog.flexdb");
    ft_ok(pc_find(web_json("/api/projects?q=puppy"),"puppybot"),"search by name");
    ft_ok(pc_find(web_json("/api/projects?domain=pcb"),"puppybot"),"filter by domain");
    let meta="/api/projects/puppybot/meta";
    let fields="{\"description\":\"PuppyBot CM5 Rover\",\"tags\":\"robotics, cm5, pcb\"}";
    web_post(meta,fields);tc_fields(web_json(meta),fields);

    let thumbnail="/api/projects/puppybot/thumbnail";
    let bytes="PNG_THUMB_TEST_1234";
    http_client_free(web_request("PUT",m_cat(web_base,thumbnail),"Content-Type: image/png",bytes,m_len(bytes),200));
    web_verify_bytes(thumbnail,bytes,m_len(bytes),0);
    return catalog_duplicate();
}

fn catalog_command(cmd) {
    let args=web_agent("--live","puppybot");
    ft_vec_push(args,"--author");ft_vec_push(args,"AI Agent");ft_vec_push(args,cmd);
    return args;
}

fn catalog_events(fd,first,second) {
    let buffer=ft_buf_new();let scratch=m_take(4096);
    let deadline=net_now()+8000;
    while net_now()<deadline {
        let n=tcp_read(fd,scratch,4096,deadline);
        ft_require(n>0,m_cat("SSE read failed before ",first));
        ft_buf_append(buffer,scratch,n);
        let text=ft_buf_data(buffer);
        if ft_p_has(text,first) && ft_p_has(text,second) && ft_p_ends(text,"\n\n") {return text;}
    }
    ft_require(0,m_cat("incomplete SSE stream ",ft_buf_data(buffer)));
    return 0;
}

fn test_multiplayer_sse_and_agent_sync() {
    catalog_open("sync.flexdb");catalog_duplicate();
    let fd=tcp_connect("127.0.0.1",web_port,5000);
    ft_require(fd>=0,"SSE TCP connected");
    let request="GET /api/projects/puppybot/events?clientId=browser-1&name=Browser&kind=browser HTTP/1.1\r\nHost: 127.0.0.1\r\nAccept: text/event-stream\r\n\r\n";
    ft_require_eq(tcp_write(fd,request,m_len(request),net_now()+8000),1,"SSE request sent");
    let hello=catalog_events(fd,"event: hello","\"revision\":1");
    ft_str_has(hello,"event: hello","browser subscribed");
    tc_fields(tc_output(catalog_command("catalog"),0),"{\"count\":4}");

    let args=catalog_command("apply");
    ft_vec_push(args,"[{\"op\":\"add_pcb_text\",\"board\":\"board-1\",\"text\":\"FLEX_AGENT\",\"layer\":\"F.SilkS\",\"at\":[20,30],\"size\":1.5},{\"op\":\"create_checkpoint\",\"name\":\"Agent Live Sync\"}]");
    tc_fields(tc_output(args,0),"{\"revision\":2}");
    let events=catalog_events(fd,"event: doc_update","\"kind\":\"agent\"");
    tcp_close(fd);
    ft_str_has(events,"\"revision\":2","browser received revision 2");
    ft_str_has(events,"\"author\":\"AI Agent\"","update author");
    ft_str_has(events,"event: presence","agent joined the room");
    let project=web_get("/api/projects/puppybot",200);
    ft_str_eq(http_client_header(project,"X-Project-Revision"),"2","project revision header");
    let path=tc_path("updated.pcad");
    ft_require_eq(ft_write_file(path,http_client_data(project),http_client_size(project),384),0,path);
    http_client_free(project);
    tc_fields(tc_get(tc_document(path),"electrical/boards/0/texts/0"),"{\"text\":\"FLEX_AGENT\"}");
    return 0;
}
