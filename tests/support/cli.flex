// Helpers for exercising the same executable a user runs. No shell expansion.
import "test";
import "test/proc.flex";
import "cad/project-nodes.flex";
import "cad/api.flex";
import "cad/project-number.flex";

global tc_editor=0;
global tc_arm=0;
global tc_spec=0;
global tc_dir=0;

fn tc_setup() {
    ft_env_init(-1,0);
    tc_editor="workdir/flexscript/puppycad";
    tc_arm="tests/fixtures/assembly.pcad";
    tc_spec="examples/arm.requirements.json";
    tc_dir=ft_temp_dir("puppycad-");
    ft_require(tc_dir,"create test directory");
    return 0;
}

fn tc_cleanup() {
    if tc_dir {ft_eq(ft_rm_rf(tc_dir),0,"clean test files");tc_dir=0;}
    return 0;
}

fn tc_path(name) {return ft_path_join(tc_dir,name);}

fn tc_write(path,text) {
    ft_require_eq(ft_write_file(path,text,m_len(text),384),0,m_cat("write ",path));
    return path;
}

fn tc_read(path) {
    let source=ft_read_file(path,0);
    ft_require(source,m_cat("read ",path));
    return source;
}

fn tc_json(text) {
    let node=j_parse(text);
    if !node {ft_require(0,m_cat("expected JSON: ",text));}
    return node;
}

fn tc_load(path) {return tc_json(tc_read(path));}
fn tc_copy(node) {return tc_json(j_encode(node));}

fn tc_at(rows,index) {
    let row=pc_first(rows);
    while row && index>0 {row=load64(row+24);index=index-1;}
    ft_require(row,"missing array element");
    return row;
}

fn tc_row(doc,key,index) {return tc_at(j_get(doc,key),index);}
fn tc_data(doc) {return j_get(tc_row(doc,"items",2),"data");}

fn tc_remove(parent,node) {
    let link=parent+16;
    let prev=0;
    while load64(link) && load64(link)!=node {prev=load64(link);link=prev+24;}
    ft_require(node && load64(link)==node,"remove existing field or row");
    store64(link,load64(node+24));
    if load64(parent+40)==node {store64(parent+40,prev);}
    store64(node+24,0);
    return node;
}

fn tc_drop(parent,key) {return tc_remove(parent,j_get(parent,key));}

fn tc_update(node,fields) {
    let obj=tc_json(fields);
    let p=load64(obj+16);
    while p {
        let next=load64(p+24);
        cg_j_set(node,load64(p+32),p);
        p=next;
    }
    return node;
}

// Only split literal option lists. Use ft_vec_push for paths and payloads.
fn tc_args(args,words) {
    let start=0;let i=0;
    while load8(words+i) {
        if load8(words+i)==32 {
            if i>start {ft_vec_push(args,m_slice(words+start,i-start));}
            start=i+1;
        }
        i=i+1;
    }
    if i>start {ft_vec_push(args,words+start);}
    return args;
}

fn tc_cmd(words) {return tc_args(ft_vec_push(ft_vec_new(),tc_editor),words);}
fn tc_project(path,words) {return tc_args(ft_vec_push(tc_cmd("--project"),path),words);}

fn tc_run(args,expected) {return tc_run_with_timeout(args,expected,60000);}
fn tc_run_with_timeout(args,expected,timeout_ms) {
    let r=ft_proc_run(args,0,timeout_ms);
    if ft_proc_status(r)!=expected {
        let i=0;
        while i<ft_vec_len(args) {m_print(2,ft_vec_get(args,i));m_print(2," ");i=i+1;}
        m_print(2,"\n");m_print(2,ft_proc_stderr(r));m_print(2,ft_proc_stdout(r));
    }
    ft_require_eq(ft_proc_status(r),expected,"command exit status");
    return r;
}

fn tc_output(args,expected) {return tc_json(ft_proc_stdout(tc_run(args,expected)));}

// ft_proc_run inherits stdin. Supply even malformed and empty documents verbatim.
fn tc_input(args,text,expected) {
    let path=tc_write(tc_path("stdin"),text);
    let saved=syscall(32,0,0,0,0,0,0);
    let fd=syscall(2,path,0,0,0,0,0);
    ft_require(saved>=0 && fd>=0,"open test input");
    ft_require_eq(syscall(33,fd,0,0,0,0,0),0,"redirect stdin");
    syscall(3,fd,0,0,0,0,0);
    let r=tc_run(args,expected);
    ft_require_eq(syscall(33,saved,0,0,0,0,0),0,"restore stdin");
    syscall(3,saved,0,0,0,0,0);
    return tc_json(ft_proc_stdout(r));
}

fn tc_unchanged(path,before,size) {
    let len=m_take(8);
    let after=ft_read_file(path,len);
    ft_require(after,"read original document");
    ft_require_eq(load64(len),size,"read-only operation preserved file size");
    ft_bytes_eq(after,before,size,"read-only operation preserved bytes");
    return 0;
}

fn tc_file_size(path) {
    let st=m_take(144);
    ft_require_eq(syscall(4,path,st,0,0,0,0),0,m_cat("stat ",path));
    return load64(st+48);
}

fn tc_bytes_same(a,b,n) {
    let i=0;
    while i+8<=n {
        if load64(a+i)!=load64(b+i) {return 0;}
        i=i+8;
    }
    while i<n {
        if load8(a+i)!=load8(b+i) {return 0;}
        i=i+1;
    }
    return 1;
}

fn tc_files_same(a,b) {
    let size=tc_file_size(a);
    return size==tc_file_size(b) && tc_bytes_same(tc_read(a),tc_read(b),size);
}

fn tc_render(path,dest,options) {
    let args=ft_vec_push(ft_vec_push(tc_cmd("--render"),path),dest);
    let result=tc_output(tc_args(args,options),0);
    ft_ok(j_value(j_get(result,"ok")),m_cat("render ",dest));
    return result;
}

fn tc_num(node) {
    ft_require(j_kind(node)==1 || j_kind(node)==6,"numeric JSON field");
    return pc_serial_number(node,6,1000000,9000000000000);
}

fn tc_equal(a,b) {
    if !a || !b {return a==b;}
    let kind=j_kind(a);
    if (kind==1 || kind==6) && (j_kind(b)==1 || j_kind(b)==6) {
        if kind==1 && j_kind(b)==1 {return j_value(a)==j_value(b);}
        return tc_num(a)==tc_num(b);
    }
    if kind!=j_kind(b) {return 0;}
    if kind==2 {return m_eq(j_value(a),j_value(b));}
    if kind!=3 && kind!=4 {return j_value(a)==j_value(b);}
    if cg_j_count(a)!=cg_j_count(b) {return 0;}
    let x=load64(a+16);let y=load64(b+16);
    while x {
        if kind==4 {y=j_get(b,load64(x+32));}
        if !tc_equal(x,y) {return 0;}
        if kind==3 {y=load64(y+24);}
        x=load64(x+24);
    }
    return 1;
}

fn tc_expect(actual,expected,label) {
    // Both an absent field and an explicit JSON null encode as "null".
    if !actual || !expected {
        ft_ok(actual==expected,m_cat(label," (missing JSON value)"));return 0;
    }
    if !tc_equal(actual,expected) {ft_str_eq(j_encode(actual),j_encode(expected),label);}
    else {ft_ok(1,label);}
    return 0;
}

fn tc_find(rows,key,name) {
    let row=pc_first(rows);
    while row {
        if m_eq(j_string(row,key),name) {return row;}
        row=load64(row+24);
    }
    return 0;
}

fn tc_get(doc,path) {
    let i=0;
    while doc && load8(path+i) {
        if load8(path+i)==47 {i=i+1;}
        let start=i;
        while load8(path+i) && load8(path+i)!=47 {i=i+1;}
        let key=m_slice(path+start,i-start);
        if j_kind(doc)==3 {doc=tc_at(doc,m_number(key));}
        else {doc=j_get(doc,key);}
    }
    return doc;
}

fn tc_replace(node,value) {
    store64(node,j_kind(value));store64(node+8,j_value(value));
    store64(node+16,load64(value+16));store64(node+40,load64(value+40));
    return node;
}

fn tc_set(doc,path,value) {
    let i=m_len(path);
    while i>0 && load8(path+i-1)!=47 {i=i-1;}
    let parent=doc;
    if i>1 {parent=tc_get(doc,m_slice(path,i-1));}
    ft_require(parent,m_cat("path exists: ",path));
    let key=path+i;
    if !value {tc_drop(parent,key);}
    else if j_kind(parent)==3 {tc_replace(tc_at(parent,m_number(key)),value);}
    else {cg_j_set(parent,key,value);}
    return doc;
}

// Fixture variants contain only the fields that change between successive
// designs. Paths address named fields and zero-based array elements.
fn tc_patch(doc,fields) {
    let remove=pc_first(j_get(fields,"remove"));
    while remove {tc_set(doc,j_value(remove),0);remove=load64(remove+24);}
    let changes=j_get(fields,"set");
    if changes {
        let field=load64(changes+16);
        while field {tc_set(doc,load64(field+32),tc_copy(field));field=load64(field+24);}
    }
    return doc;
}

fn tc_fixture(name) {
    if m_eq(name,"constrained-plate.pcad") {
        return ft_path_join(ft_getenv("FLEXSCRIPT_LIB"),"cad/tests/fixtures/constrained-plate.pcad");
    }
    return ft_path_join("tests/fixtures",name);
}

// Product models live in a separate checkout. Only a missing default
// directory is optional. A configured or partial checkout must be usable.
fn tc_opencar(name) {
    let root=ft_getenv("PUPPYCAD_OPENCAR_DIR");
    if !root || !load8(root) {
        root="designs/opencar";
        if !ft_exists(root) {ft_skip("OpenCar integration data unavailable (set PUPPYCAD_OPENCAR_DIR)");return 0;}
    }
    let path=ft_path_join(root,name);
    ft_require(ft_isreg(path),m_cat("Required OpenCar file missing: ",path));
    return path;
}

fn tc_count(text,token) {
    let i=0;let n=0;let len=m_len(token);
    while load8(text+i) {
        if len && ft_p_starts(text+i,token) {n=n+1;i=i+len;}
        else {i=i+1;}
    }
    return n;
}

fn tc_pair(option,source,dest) {
    return ft_vec_push(ft_vec_push(tc_cmd(option),source),dest);
}

fn tc_convert(option,source,dest) {
    tc_run(tc_pair(option,source,dest),0);
    return dest;
}

fn tc_document(path) {
    if ft_p_starts(tc_read(path),"PCAD") {return tc_output(ft_vec_push(tc_cmd("--dump"),path),0);}
    return tc_load(path);
}

fn tc_pos(text,needle) {
    let i=0;
    while load8(text+i) {
        if ft_p_starts(text+i,needle) {return i;}
        i=i+1;
    }
    return -1;
}

fn tc_after(text,needle) {
    let at=tc_pos(text,needle);
    ft_require(at>=0,m_cat("expected text ",needle));
    return text+at+m_len(needle);
}

fn tc_before(text,needle) {
    let at=tc_pos(text,needle);
    ft_require(at>=0,m_cat("expected text ",needle));
    return m_slice(text,at);
}

fn tc_substitute(text,needle,replacement) {
    ft_require_eq(tc_count(text,needle),1,m_cat("single occurrence of ",needle));
    return ft_p_cat3(tc_before(text,needle),replacement,tc_after(text,needle));
}

fn tc_select(rows,key,name) {
    let list=j_array();let row=pc_first(rows);
    while row {
        if m_eq(j_string(row,key),name) {j_add(list,0,tc_copy(row));}
        row=load64(row+24);
    }
    return list;
}

fn tc_one(rows,key,name) {
    let list=tc_select(rows,key,name);
    ft_require_eq(cg_j_count(list),1,ft_p_cat3("expected one ",key,m_cat(" = ",name)));
    return pc_first(list);
}

fn tc_fields(row,expected) {
    let obj=tc_json(expected);let field=load64(obj+16);
    while field {
        let key=load64(field+32);
        ft_require(j_get(row,key),m_cat("missing field ",key));
        tc_expect(j_get(row,key),field,key);
        field=load64(field+24);
    }
    return row;
}

fn tc_pair_matches(a,b,x,y) {
    return (tc_equal(a,x) && tc_equal(b,y)) || (tc_equal(a,y) && tc_equal(b,x));
}

fn tc_contains(raw,size,needle) {
    let n=m_len(needle);let i=0;
    while i+n<=size {
        if load8(raw+i)==load8(needle) && tc_bytes_same(raw+i,needle,n) {return 1;}
        i=i+1;
    }
    return 0;
}

fn tc_file_has(path,text) {
    let size=m_take(8);let raw=ft_read_file(path,size);ft_require(raw,path);
    ft_ok(tc_contains(raw,load64(size),text),ft_p_cat3(path," contains ",text));return 0;
}

fn tc_last(rows) {return tc_at(rows,cg_j_count(rows)-1);}

fn tc_has_issue(report,code) {
    let issues=j_get(report,"issues");ft_require(j_kind(issues)==3,"issue list");
    return tc_find(issues,"code",code)!=0;
}

fn tc_issue(report,code,expected) {
    let found=tc_has_issue(report,code);
    if found!=expected {m_print(2,j_encode(j_get(report,"issues")));m_print(2,"\n");}
    ft_eq(found,expected,code);return 0;
}

fn tc_near(node,expected,tol,label) {
    ft_le(cg_abs(tc_num(node)-expected),tol,label);
    return 0;
}

fn tc_named(rows,name) {
    let row=tc_find(rows,"name",name);
    ft_require(row,m_cat("no row named ",name));return row;
}

fn tc_instance(asm,name) {return tc_named(j_get(asm,"instances"),name);}
fn tc_rotation(asm,name) {return tc_get(tc_instance(asm,name),"transform/rotation/z");}
fn tc_translation(asm,name) {return tc_get(tc_instance(asm,name),"transform/translation");}

fn tc_copy_file(source,dest) {
    ft_require_eq(ft_write_file(dest,tc_read(source),tc_file_size(source),384),0,dest);
    return dest;
}

fn tc_xyz(node) {
    return cg_v(tc_num(j_get(node,"x")),tc_num(j_get(node,"y")),tc_num(j_get(node,"z")));
}

fn tc_dist(a,b) {return cg_distance(tc_xyz(a),tc_xyz(b));}
