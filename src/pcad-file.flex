import "pcad-binary.flex";
import "pcad-text.flex";

global PUPPY_FILE_JSON=0;
global PUPPY_FILE_BINARY=1;
global PUPPY_FILE_IR=2;
global puppy_file_format=0;

fn puppy_path_base(path) {
    let base=path;let i=0;
    while load8(path+i) {if load8(path+i)==47 {base=path+i+1;}i=i+1;}
    return base;
}
fn puppy_path_dir(path) {
    let base=puppy_path_base(path);
    return m_slice(path,base-path);
}
fn puppy_path_is_json(path) {
    let n=m_len(path);
    return n>=5 && m_eq(path+n-5,".json");
}
fn puppy_path_is_pcad(path) {
    let n=m_len(path);
    return n>=5 && m_eq(path+n-5,".pcad");
}
fn puppy_path_stem(path) {
    let base=puppy_path_base(path);let n=m_len(base);
    if n>=10 && m_eq(base+n-10,".pcad.json") {n=n-10;}
    else if puppy_path_is_ir(base) {n=n-8;}
    else if n>=5 && (m_eq(base+n-5,".pcad") || m_eq(base+n-5,".json")) {n=n-5;}
    return m_slice(base,n);
}
fn puppy_path_is_ir(path) {
    let n=m_len(path);
    return n>=8 && m_eq(path+n-8,".pcad.ir");
}
fn puppy_path_format(path) {
    if puppy_path_is_ir(path) {return PUPPY_FILE_IR;}
    if puppy_path_is_json(path) {return PUPPY_FILE_JSON;}
    return PUPPY_FILE_BINARY;
}
fn puppy_format_name(format) {
    if format==PUPPY_FILE_IR {return "pcad-ir";}
    if format==PUPPY_FILE_BINARY {return "binary";}
    return "json";
}
fn puppy_format_suffix(format) {
    if format==PUPPY_FILE_IR {return ".pcad.ir";}
    if format==PUPPY_FILE_BINARY {return ".pcad";}
    return ".json";
}
fn puppy_project_filename(name,format) {
    if puppy_path_is_pcad(name) || puppy_path_is_json(name) || puppy_path_is_ir(name) {return name;}
    return m_cat(name,puppy_format_suffix(format));
}
fn puppy_valid_basename(base) {
    let stem=puppy_path_stem(base);
    return m_len(stem) && !m_eq(stem,".");
}
fn puppy_new_name(path) {
    let name=puppy_path_stem(path);
    if !m_len(name) {return "Untitled";}
    return name;
}

// Check the magic as well as the suffix so Git's temporary files work too.
fn puppy_input_format(raw,path) {
    let ptr=load64(raw);let size=load64(raw+8);
    if puppy_is_binary_pcad(ptr,size) {return PUPPY_FILE_BINARY;}
    if puppy_is_text_ir(ptr,size) || puppy_path_is_ir(path) {return PUPPY_FILE_IR;}
    return PUPPY_FILE_JSON;
}
fn puppy_raw_document(raw,format) {
    let ptr=load64(raw);let size=load64(raw+8);
    if format==PUPPY_FILE_BINARY {return puppy_bin_unpack_doc(ptr,size);}
    if format==PUPPY_FILE_IR {return puppy_text_decode(ptr,size);}
    if m_len(ptr)!=size {return cg_fail("Unexpected NUL byte in project JSON");}
    let doc=j_parse(ptr);
    if !doc {return cg_fail("Invalid PCAD document");}
    return doc;
}

// The editor evaluates compact JSON. The conflict check must compare the
// original bytes that were actually parsed, including whitespace and CRLF.
fn puppy_load_pcad_source(path,keep_snapshot) {
    let mark=m_mark();
    let raw=puppy_read_bytes(path);
    if !raw {return 0;}
    let format=puppy_input_format(raw,path);
    let source=load64(raw);
    if format==PUPPY_FILE_JSON {
        if m_len(source)!=load64(raw+8) {return cg_fail("Unexpected NUL byte in project JSON");}
    }else {
        let doc=puppy_raw_document(raw,format);
        if !doc {return 0;}
        source=j_encode(doc);
    }
    puppy_file_format=format;
    if keep_snapshot {puppy_disk=puppy_disk_snapshot(load64(raw),load64(raw+8));}
    if format!=PUPPY_FILE_JSON {
        // The CAD SDK parses the compact source into its own tree. Recycle
        // the decoder arena before opening a second copy of a large assembly.
        let compact=puppy_snapshot(source);m_reset(mark);
        let clen=load64(compact+16);
        if clen>=16777215 {source=m_take_block(PUPPY_FILE_LIMIT);m_copy(source,compact+24,clen+1);}
        else {source=m_slice(compact+24,clen);}
        puppy_drop(compact);
    }
    return source;
}
fn puppy_serialize_document(project,format,include_cache) {
    if format==PUPPY_FILE_BINARY {return puppy_bin_pack(project,include_cache);}
    if format==PUPPY_FILE_IR {return puppy_text_encode(project);}
    let text=j_encode(project);
    let out=m_take(16);store64(out,text);store64(out+8,m_len(text));
    return out;
}

// CLI and MCP share identical inspection and conversion semantics.
fn puppy_file_summary(raw,path) {
    let input=puppy_input_format(raw,path);
    if input==PUPPY_FILE_BINARY {return puppy_bin_inspect_text(load64(raw),load64(raw+8));}
    if !puppy_raw_document(raw,input) {return 0;}
    let name="PCAD JSON";if input==PUPPY_FILE_IR {name="PCAD text IR v1";}
    return m_cat(name,m_cat(" (",m_cat(m_int(load64(raw+8))," bytes)\n")));
}
fn puppy_convert_payload(raw,path,mode,output) {
    let doc=puppy_raw_document(raw,puppy_input_format(raw,path));
    if !doc {return 0;}
    let format=PUPPY_FILE_JSON;
    if m_eq(mode,"pack") {format=PUPPY_FILE_BINARY;}
    else if m_eq(mode,"ir") || (output && puppy_path_is_ir(output)) {format=PUPPY_FILE_IR;}
    return puppy_serialize_document(doc,format,0);
}
