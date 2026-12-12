import "../support/window-checks.flex";

fn before_all() {return ui_setup("990x720x24");}
fn after_all() {return ui_cleanup();}

fn test_unknown_feature_protects_source_and_previous_export() {
    let path=tc_path("Unsupported feature.pcad");
    let doc=tc_load(tc_fixture("extruded-rectangle.pcad"));let graph=tc_get(doc,"items/0/data/cad");
    j_add(j_get(graph,"nodes"),0,tc_json("{\"id\":\"future-7\",\"type\":\"futureBlend\",\"payload\":\"精密 — untouched\"}"));
    j_add(j_get(graph,"rootNodeIds"),0,j_text("future-7"));
    let original=ft_p_cat3("   ",j_encode(doc),"\r\n");tc_write(path,original);
    let sentinel=tc_write(ui_suffix(path,".3mf"),"previous export");
    let attempt=0;
    while attempt<2 {
        ui_open(path,"Read-only  |  Geometry preview",0);
        ui_verify("Unsupported CAD record: futureBlend  (future-7)");
        ui_capture("read-only-preview.png",0,-1,0x77a382);
        ui_key("Right");
        ui_click(150,55);
        ui_key("F2");
        ui_key("plus");
        ui_key("Control_L+s");
        ui_key("Control_L+Alt_L+e");
        ui_click(24,53);
        ui_verify("Read-only  |  File source");
        ui_key("End");
        ui_shot("read-only-source.png");
        ui_key("Control_L+z");
        ui_key("F7");
        ui_click(420,260);
        ui_key("Home");
        ui_key("Tab");
        ui_verify("Read-only  |  Geometry preview");
        ui_key("Escape");
        ui_closed();
        tc_unchanged(path,original,m_len(original));ft_str_eq(tc_read(sentinel),"previous export","original 3MF retained");
        ft_eq(ui_artifacts("Unsupported feature",".3mf"),1,"no new 3MF");
        attempt=attempt+1;
    }
    return 0;
}

fn test_unknown_line_constraint_disables_sketch_edits() {
    let path=tc_path("Unsupported line relation.pcad");
    let source=tc_load(tc_fixture("graph-constrained-line.pcad"));
    tc_set(pc_find(ui_item_nodes(source,0),"horizontal-1"),"constraint/type",j_text("futureLineAxis"));
    let original=j_encode(source);tc_write(path,original);
    ui_open(path,"Read-only  |  Saved sketch",0);
    ui_verify("Sketch relation needs solver support: futureLineAxis");
    ui_capture("read-only-sketch.png",1,-1,0x77a382);
    ui_key("l");
    ui_click(320,300);
    ui_click(460,420);
    ui_key("Control_L+s");
    ui_key("Tab");
    ui_verify("File source");
    ui_key("Tab");
    ui_verify("Saved sketch");
    ui_key("Escape");
    ui_closed();
    tc_unchanged(path,original,m_len(original));
    return 0;
}

fn test_suppressed_feature_in_other_part_and_extension_metadata() {
    let path=tc_path("Other part.pcad");
    let drawing=tc_load(tc_fixture("extruded-rectangle.pcad"));
    tc_set(drawing,"extensionMetadata",tc_json("{\"type\":\"futureBlend\",\"payload\":[1,2,3]}"));
    let other=tc_update(tc_copy(tc_row(drawing,"items",0)),"{\"id\":\"hidden-part\",\"name\":\"Other part\"}");
    j_add(j_get(drawing,"items"),0,other);tc_set(other,"data/tree/rollbackIndex",j_number(0));
    let unsupported=tc_json("{\"id\":\"hidden-1\",\"type\":\"futureBlend\",\"suppressed\":true}");
    let more=tc_get(other,"data/cad/nodes");j_add(more,0,unsupported);
    let original=j_encode(drawing);tc_write(path,original);
    ui_open(path,"Read-only  |  Geometry preview",0);
    ui_verify("Unsupported CAD record: futureBlend  (hidden-1)");
    ui_key("F6");
    ui_key("Shift_L+n");
    ui_key("Control_L+s");
    ui_key("Escape");
    ui_closed();
    tc_unchanged(path,original,m_len(original));
    tc_remove(more,unsupported);tc_write(path,j_encode(drawing));
    ui_open(path,"selects a dimension",0);
    ui_key("equal");
    ui_save();
    ui_key("Escape");
    ui_closed();
    let saved=tc_document(path);
    tc_expect(j_get(saved,"extensionMetadata"),j_get(drawing,"extensionMetadata"),"arbitrary metadata preserved");
    tc_expect(tc_row(saved,"items",1),other,"second part unchanged");
    ft_eq(j_integer(saved,"revision"),j_integer(drawing,"revision")+1,"revision advanced once");
    return 0;
}

fn test_future_schema_source_paging() {
    let path=tc_path("Future standalone.pcad");
    let doc=tc_json("{\"format\":\"puppycorp.pcad\",\"schema_version\":2,\"units\":\"mm\",\"nodes\":[],\"futureData\":[]}");
    let i=0;
    while i<250 {
        let entry=ft_p_cat3("entry-",j_signed(i),m_slice(" xxxxxxxxxxxxxxxxxxxxxx",1+i%23));
        j_add(j_get(doc,"futureData"),0,j_text(entry));i=i+1;
    }
    let original=j_encode(doc);tc_write(path,original);
    ui_open(path,"Read-only  |  File source",0);
    let first=ui_frame(0);ui_key("Next");let second=ui_frame(0);
    ft_ok(!tc_region_equal(first,second,0,76,960,640),"source paged down");image_free(second);
    ui_key("Home");let home=ui_frame(0);
    ft_ok(tc_region_equal(first,home,0,76,960,640),"home restored source page");
    image_free(first);image_free(home);
    ui_key("Control_L+s");
    ui_key("Tab");
    ui_verify("Unsupported standalone schema");
    ui_key("Escape");
    ui_closed();
    ui_protected(path,original);
    return 0;
}
