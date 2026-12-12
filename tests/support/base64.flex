import "cli.flex";
import "websocket/handshake.flex";

// Both the MCP bridge and Chromium return screenshots as base64 strings.
fn tc_decode_image(encoded,path) {
    let n=m_len(encoded);
    ft_require(n>0 && n%4==0,"padded base64 image");
    ft_require(ws_crypto_init(),"OpenSSL libcrypto");
    let decode=ffi_symbol(ws_crypto,"EVP_DecodeBlock");ft_require(decode,"base64 decoder");
    let data=m_take(3*(n/4));
    let bytes=ffi_call_i32(decode,data,encoded,n,0,0,0);
    ft_require(bytes>0,"invalid base64 image");
    if load8(encoded+n-1)==61 {bytes=bytes-1;}
    if load8(encoded+n-2)==61 {bytes=bytes-1;}
    ft_require(bytes>1000,"image payload");
    if path {ft_require_eq(ft_write_file(path,data,bytes,384),0,path);}
    return cg_v(data,bytes,0);
}
