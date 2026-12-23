// Cryptographic helpers for PuppyCAD service (OpenSSL 3 libcrypto SHA-256 + Linux getrandom).
global srv_crypto_lib=0;
global srv_sha256_fn=0;

fn srv_crypto_init() {
    if srv_sha256_fn {return 1;}
    srv_crypto_lib=ffi_open("libcrypto.so.3");
    if !srv_crypto_lib {return 0;}
    srv_sha256_fn=ffi_symbol(srv_crypto_lib,"SHA256");
    return srv_sha256_fn!=0;
}

fn srv_sha256_raw(data,len,out32) {
    if !srv_crypto_init() {return 0;}
    let p=data;
    if !p || len==0 {p="";len=0;}
    return ffi_call(srv_sha256_fn,p,len,out32,0,0,0)==out32;
}

fn srv_hex_encode(src,len,dst) {
    if !src || !dst || len<0 || len>4096 {return 0;}
    return srv_hex_encode_checked(src,len,dst);
}

// Returns 64-char lowercase hex SHA-256 digest in current m_take arena (or 0 on error).
fn srv_sha256_hex(data,len) {
    let raw=m_take(32);
    if !srv_sha256_raw(data,len,raw) {return 0;}
    let out=m_take(65);
    srv_hex_encode(raw,32,out);
    return out;
}

// RFC 4648 base64url encoding without '=' padding. Returns encoded length.
fn srv_b64url_encode(src,len,dst) {
    if !src || !dst || len<0 || len>4096 {return 0;}
    let i=0;let j=0;
    while i+3<=len {
        srv_b64url_encode_group(src+i,dst+j);
        i=i+3;j=j+4;
    }
    if i<len {j=j+srv_b64url_encode_tail(src+i,len-i,dst+j);}
    store8(dst+j,0);
    return j;
}

fn srv_sha256_b64url(data,len) {
    let raw=m_take(32);
    if !srv_sha256_raw(data,len,raw) {return 0;}
    let out=m_take(srv_b64url_encoded_len(32)+1);
    srv_b64url_encode(raw,32,out);
    return out;
}

fn srv_random_bytes(dst,n) {
    let at=0;
    while at<n {
        let k=syscall(318,dst+at,n-at,0,0,0,0);
        if k>0 {at=at+k;}
        else if k!=-4 {return 0;}
    }
    return 1;
}

fn srv_random_token(prefix,n_bytes) {
    if n_bytes<0 || n_bytes>4096 {return 0;}
    let rnd=m_take(n_bytes);
    if !srv_random_bytes(rnd,n_bytes) {return 0;}
    let enc_cap=srv_b64url_encoded_len(n_bytes)+1;
    let enc=m_take(enc_cap);
    srv_b64url_encode(rnd,n_bytes,enc);
    if prefix && load8(prefix) {return m_cat(prefix,enc);}
    return enc;
}

fn srv_random_hex(n_bytes) {
    let rnd=m_take(n_bytes);
    if !srv_random_bytes(rnd,n_bytes) {return 0;}
    let out=m_take(n_bytes*2+1);
    srv_hex_encode(rnd,n_bytes,out);
    return out;
}

fn srv_const_eq(a,alen,b,blen) {
    if !a || !b || alen<0 || blen<0 || alen>4096 || blen>4096 {return 0;}
    return srv_const_eq_checked(a,alen,b,blen);
}
