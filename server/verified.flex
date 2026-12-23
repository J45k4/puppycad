// Formally verified security and framing kernels for the PuppyCAD server.
// Checked with: ./build.sh verify  (flexscript verify server/verified.flex --no-trusted)
//
// Scope bitmask:
//   1 = projects:read
//   2 = projects:write
//   4 = admin (implies read + write + cross-owner access)

// --- 1. Auth, OAuth scope, and ACL policy kernel ---

spec fn srv_eff_spec(mask) {
    if (mask & 4) != 0 { return 7; }
    return mask & 3;
}

spec fn srv_can_access_spec(auth_enabled, caller_scopes, owner_matches, is_write) {
    if !auth_enabled { return 1; }
    let eff = srv_eff_spec(caller_scopes);
    if is_write && (eff & 2) == 0 { return 0; }
    if !is_write && (eff & 3) == 0 { return 0; }
    if (eff & 4) != 0 { return 1; }
    if owner_matches != 0 { return 1; }
    return 0;
}

reads nothing;
modifies nothing;
ensures result == srv_eff_spec(mask);
ensures (result & ~7) == 0;
ensures ((mask & 4) != 0) == ((result & 4) != 0);
ensures ((mask & 4) != 0) || (result == (mask & 3));
fn srv_policy_effective_scopes(mask) {
    if (mask & 4) != 0 { return 7; }
    return mask & 3;
}

reads nothing;
modifies nothing;
ensures (result & 4) == 0;
ensures (result & ~3) == 0;
ensures (result & ~srv_eff_spec(granted_mask)) == 0;
ensures !has_requested || ((result & ~(requested_mask & 3)) == 0);
fn srv_policy_oauth_intersect(requested_mask, has_requested, granted_mask) {
    let eff = srv_policy_effective_scopes(granted_mask) & 3;
    if !has_requested { return eff; }
    return (requested_mask & 3) & eff;
}

reads nothing;
modifies nothing;
ensures result == 0 || result == 1;
ensures !result || ((srv_eff_spec(requested_scopes) & ~srv_eff_spec(caller_scopes)) == 0);
ensures !result || target_owner_matches || ((caller_scopes & 4) != 0);
ensures !result || ((requested_scopes & 4) == 0) || ((caller_scopes & 4) != 0);
fn srv_policy_can_create_key(caller_scopes, target_owner_matches, requested_scopes) {
    let eff = srv_policy_effective_scopes(caller_scopes);
    if !target_owner_matches && (eff & 4) == 0 { return 0; }
    if (requested_scopes & ~7) != 0 { return 0; }
    if (requested_scopes & 7) == 0 { return 0; }
    let req_eff = srv_policy_effective_scopes(requested_scopes);
    if (req_eff & ~eff) != 0 { return 0; }
    return 1;
}

reads nothing;
modifies nothing;
ensures result == 0 || result == 1;
ensures result == srv_can_access_spec(auth_enabled, caller_scopes, owner_matches, is_write);
ensures !auth_enabled || !is_write || !result || ((srv_eff_spec(caller_scopes) & 2) != 0);
ensures !auth_enabled || is_write || !result || ((srv_eff_spec(caller_scopes) & 3) != 0);
ensures !auth_enabled || !result || owner_matches != 0 || ((caller_scopes & 4) != 0);
fn srv_policy_can_access_project(auth_enabled, caller_scopes, owner_matches, is_write) {
    if !auth_enabled { return 1; }
    let eff = srv_policy_effective_scopes(caller_scopes);
    if is_write && (eff & 2) == 0 { return 0; }
    if !is_write && (eff & 3) == 0 { return 0; }
    if (eff & 4) != 0 { return 1; }
    if owner_matches != 0 { return 1; }
    return 0;
}

reads nothing;
modifies nothing;
ensures result == 0 || result == 1;
ensures !result || srv_can_access_spec(auth_enabled, caller_scopes, src_owner_matches, 0);
ensures !auth_enabled || !result || ((srv_eff_spec(caller_scopes) & 2) != 0);
ensures !dst_exists || !result || srv_can_access_spec(auth_enabled, caller_scopes, dst_owner_matches, 1);
fn srv_policy_can_duplicate(auth_enabled, caller_scopes, src_owner_matches, dst_exists, dst_owner_matches) {
    if !srv_policy_can_access_project(auth_enabled, caller_scopes, src_owner_matches, 0) { return 0; }
    if auth_enabled && (srv_policy_effective_scopes(caller_scopes) & 2) == 0 { return 0; }
    if dst_exists && !srv_policy_can_access_project(auth_enabled, caller_scopes, dst_owner_matches, 1) { return 0; }
    return 1;
}

// --- 2. Optimistic revision lock kernel ---

reads nothing;
modifies nothing;
ensures result == 0 || result == 1;
ensures (result == 1) == (exists != 0 && has_expected != 0 && expected_rev != current_rev);
fn srv_policy_rev_conflict(exists, has_expected, expected_rev, current_rev) {
    if exists != 0 && has_expected != 0 && expected_rev != current_rev { return 1; }
    return 0;
}

requires current_rev >= 0 && current_rev < 0x7fffffffffffffff;
reads nothing;
modifies nothing;
ensures result >= 1 && result > old(current_rev);
fn srv_policy_next_rev(current_rev) {
    if current_rev <= 0 { return 1; }
    return current_rev + 1;
}

// --- 3. Input sanitizers (slug + OAuth redirect URI) ---

reads nothing;
modifies nothing;
ensures result == 0 || result == 1;
ensures !result || (c != 0 && c != 47 && c != 92 && c >= 45 && c <= 122);
fn srv_slug_char_ok(c) {
    if (c >= 48 && c <= 57) || (c >= 65 && c <= 90) || (c >= 97 && c <= 122) || c == 45 || c == 95 || c == 46 {
        return 1;
    }
    return 0;
}

requires n >= 0 && n <= 1024;
requires readable_bytes(s, n);
reads bytes(s, n);
modifies nothing;
ensures result == 0 || result == 1;
ensures !result || (n >= 1 && n <= 96);
ensures !result || !(n == 1 && load8(s) == 46);
ensures !result || !(n >= 2 && load8(s) == 46 && load8(s + 1) == 46);
fn srv_slug_valid_checked(s, n) {
    if n < 1 || n > 96 { return 0; }
    let i = 0;
    invariant i >= 0 && i <= n;
    decreases n - i;
    while i < n {
        let c = load8(s + i);
        if !srv_slug_char_ok(c) { return 0; }
        if c == 46 && i + 1 < n {
            if load8(s + i + 1) == 46 { return 0; }
        }
        i = i + 1;
    }
    if n == 1 && load8(s) == 46 { return 0; }
    if n >= 2 && load8(s) == 46 && load8(s + 1) == 46 { return 0; }
    return 1;
}

requires n >= 0 && n <= 4096;
requires readable_bytes(uri, n);
reads bytes(uri, n);
modifies nothing;
ensures result == 0 || result == 1;
ensures !result || n >= 8;
ensures !result || (load8(uri) == 104 && load8(uri + 1) == 116 && load8(uri + 2) == 116 && load8(uri + 3) == 112);
ensures !result || load8(uri + 4) == 115 || (n >= 16 && (n == 16 || load8(uri + 16) == 58 || load8(uri + 16) == 47));
fn srv_oauth_redirect_ok_checked(uri, n) {
    if n >= 8
        && load8(uri) == 104 && load8(uri + 1) == 116 && load8(uri + 2) == 116 && load8(uri + 3) == 112
        && load8(uri + 4) == 115 && load8(uri + 5) == 58 && load8(uri + 6) == 47 && load8(uri + 7) == 47 {
        return 1;
    }
    if n >= 16
        && load8(uri) == 104 && load8(uri + 1) == 116 && load8(uri + 2) == 116 && load8(uri + 3) == 112
        && load8(uri + 4) == 58 && load8(uri + 5) == 47 && load8(uri + 6) == 47 {
        let is_ip = load8(uri + 7) == 49 && load8(uri + 8) == 50 && load8(uri + 9) == 55
            && load8(uri + 10) == 46 && load8(uri + 11) == 48 && load8(uri + 12) == 46
            && load8(uri + 13) == 48 && load8(uri + 14) == 46 && load8(uri + 15) == 49;
        let is_lh = load8(uri + 7) == 108 && load8(uri + 8) == 111 && load8(uri + 9) == 99
            && load8(uri + 10) == 97 && load8(uri + 11) == 108 && load8(uri + 12) == 104
            && load8(uri + 13) == 111 && load8(uri + 14) == 115 && load8(uri + 15) == 116;
        if is_ip || is_lh {
            if n == 16 { return 1; }
            let sep = load8(uri + 16);
            if sep == 58 || sep == 47 { return 1; }
        }
    }
    return 0;
}

// --- 4. Overflow-free HTTP framing and buffer growth math ---

reads nothing;
modifies nothing;
ensures result >= -1 && result <= 15;
ensures (result >= 0) == ((c >= 48 && c <= 57) || (c >= 65 && c <= 70) || (c >= 97 && c <= 102));
fn srv_hex_val_checked(c) {
    if c >= 48 && c <= 57 { return c - 48; }
    if c >= 65 && c <= 70 { return c - 55; }
    if c >= 97 && c <= 102 { return c - 87; }
    return -1;
}

requires acc >= 0 && acc <= max_val && max_val >= 0 && max_val <= 1000000000000000;
reads nothing;
modifies nothing;
ensures result == -1 || (result >= old(acc) && result <= max_val && result == old(acc) * 10 + (c - 48));
fn srv_dec_acc_step(acc, c, max_val) {
    if c < 48 || c > 57 { return -1; }
    let next = acc * 10 + (c - 48);
    if next > max_val { return -1; }
    return next;
}

requires n >= 0 && n <= 64 && max_val >= 0 && max_val <= 1000000000000000;
requires readable_bytes(s, n);
reads bytes(s, n);
modifies nothing;
ensures result == -1 || (result >= 0 && result <= max_val);
ensures n > 0 || result == -1;
fn srv_parse_uint_bounded(s, n, max_val) {
    if n <= 0 { return -1; }
    let v = 0;
    let i = 0;
    invariant i >= 0 && i <= n && v >= 0 && v <= max_val;
    decreases n - i;
    while i < n {
        v = srv_dec_acc_step(v, load8(s + i), max_val);
        if v < 0 { return -1; }
        i = i + 1;
    }
    return v;
}

requires acc >= 0 && acc <= max_val && max_val >= 0 && max_val <= 0x03ffffffffffffff;
reads nothing;
modifies nothing;
ensures result == -1 || (result >= old(acc) && result <= max_val);
fn srv_hex_acc_step(acc, c, max_val) {
    let hv = srv_hex_val_checked(c);
    if hv < 0 { return -1; }
    let next = (acc << 4) | hv;
    if next > max_val { return -1; }
    return next;
}

requires cap >= 1 && cap <= max_cap && max_cap >= 1 && max_cap <= 0x20000000;
reads nothing;
modifies nothing;
ensures result == 0 || (result >= cap && result >= need + 1 && result <= max_cap);
ensures (need >= 0 && need < max_cap) == (result > 0);
fn srv_buf_next_cap(cap, need, max_cap) {
    if need < 0 || need >= max_cap { return 0; }
    if need + 1 <= cap { return cap; }
    let next_cap = cap;
    ghost let step = 0;
    invariant step >= 0 && step <= 29;
    invariant next_cap >= cap && next_cap <= max_cap;
    invariant next_cap == max_cap || next_cap >= (1 << step);
    decreases 29 - step;
    while next_cap < need + 1 {
        if next_cap + next_cap >= max_cap {
            next_cap = max_cap;
        } else {
            next_cap = next_cap + next_cap;
        }
        proof { step = step + 1; }
    }
    return next_cap;
}

// --- 5. Constant-time compare, hex, and base64url byte-memory kernels ---

requires v >= 0 && v < 16;
reads nothing;
modifies nothing;
ensures (result >= 48 && result <= 57) || (result >= 97 && result <= 102);
fn srv_hex_nibble(v) {
    if v < 10 { return 48 + v; }
    return 87 + v;
}

requires len >= 0 && len <= 4096;
requires readable_bytes(src, len);
requires writable_bytes(dst, len * 2 + 1);
requires disjoint_bytes(src, len, dst, len * 2 + 1);
reads bytes(src, len);
reads bytes(dst, len * 2 + 1);
modifies bytes(dst, len * 2 + 1);
ensures result == old(len) * 2;
ensures load8(dst + old(len) * 2) == 0;
fn srv_hex_encode_checked(src, len, dst) {
    let i = 0;
    invariant i >= 0 && i <= len;
    decreases len - i;
    while i < len {
        let b = load8(src + i);
        store8(dst + i * 2, srv_hex_nibble((b >> 4) & 15));
        store8(dst + i * 2 + 1, srv_hex_nibble(b & 15));
        i = i + 1;
    }
    store8(dst + len * 2, 0);
    return len * 2;
}

requires v >= 0 && v < 64;
reads nothing;
modifies nothing;
ensures (result >= 65 && result <= 90) || (result >= 97 && result <= 122)
    || (result >= 48 && result <= 57) || result == 45 || result == 95;
fn srv_b64url_char(v) {
    if v < 26 { return 65 + v; }
    if v < 52 { return 71 + v; }
    if v < 62 { return v - 4; }
    if v == 62 { return 45; }
    return 95;
}

requires len >= 0 && len <= 4096;
reads nothing;
modifies nothing;
ensures result >= 0 && result <= old(len) + old(len);
ensures result + result + result <= (old(len) << 2) + 4;
fn srv_b64url_encoded_len(len) {
    let i = 0;
    let j = 0;
    invariant i >= 0 && i <= len;
    invariant j >= 0 && j <= i + i;
    invariant j + j + j == (i << 2);
    decreases len - i;
    while i + 3 <= len {
        i = i + 3;
        j = j + 4;
    }
    if i == len { return j; }
    if i + 1 == len { return j + 2; }
    return j + 3;
}

requires readable_bytes(src_p, 3);
requires writable_bytes(dst_p, 4);
reads bytes(src_p, 3);
modifies bytes(dst_p, 4);
ensures result == 0;
fn srv_b64url_encode_group(src_p, dst_p) {
    let b0 = load8(src_p);
    let b1 = load8(src_p + 1);
    let b2 = load8(src_p + 2);
    let n = (b0 << 16) | (b1 << 8) | b2;
    store8(dst_p, srv_b64url_char((n >> 18) & 63));
    store8(dst_p + 1, srv_b64url_char((n >> 12) & 63));
    store8(dst_p + 2, srv_b64url_char((n >> 6) & 63));
    store8(dst_p + 3, srv_b64url_char(n & 63));
    return 0;
}

requires rem == 1 || rem == 2;
requires readable_bytes(src_p, rem);
requires writable_bytes(dst_p, rem + 1);
reads bytes(src_p, rem);
modifies bytes(dst_p, rem + 1);
ensures result == rem + 1;
fn srv_b64url_encode_tail(src_p, rem, dst_p) {
    let b0 = load8(src_p);
    let b1 = 0;
    if rem == 2 { b1 = load8(src_p + 1); }
    let n = (b0 << 16) | (b1 << 8);
    store8(dst_p, srv_b64url_char((n >> 18) & 63));
    store8(dst_p + 1, srv_b64url_char((n >> 12) & 63));
    if rem == 2 {
        store8(dst_p + 2, srv_b64url_char((n >> 6) & 63));
        return 3;
    }
    return 2;
}

requires ca >= 0 && ca <= 255 && cb >= 0 && cb <= 255;
reads nothing;
modifies nothing;
ensures (result == 0) == (diff == 0 && ca == cb);
ensures diff == 0 || result != 0;
fn srv_const_eq_acc_step(diff, ca, cb) {
    return diff | (ca ^ cb);
}

requires alen >= 0 && alen <= 4096 && blen >= 0 && blen <= 4096;
requires readable_bytes(a, alen);
requires readable_bytes(b, blen);
reads bytes(a, alen);
reads bytes(b, blen);
modifies nothing;
ensures result == 0 || result == 1;
ensures alen == blen || result == 0;
fn srv_const_eq_checked(a, alen, b, blen) {
    let maxn = alen;
    if blen > maxn { maxn = blen; }
    let diff = alen ^ blen;
    let i = 0;
    invariant i >= 0 && i <= maxn && maxn >= alen && maxn >= blen && maxn <= 4096;
    invariant alen == blen || diff != 0;
    decreases maxn - i;
    while i < maxn {
        let ca = 0;
        if i < alen { ca = load8(a + i); }
        let cb = 0;
        if i < blen { cb = load8(b + i); }
        diff = srv_const_eq_acc_step(diff, ca, cb);
        i = i + 1;
    }
    if diff == 0 { return 1; }
    return 0;
}

requires readable_bytes(a, 8);
requires readable_bytes(b, 8);
reads bytes(a, 8);
reads bytes(b, 8);
modifies nothing;
ensures result == (forall k in 0..8: load8(a + k) == load8(b + k));
fn srv_const_eq_exact_8(a, b) {
    let diff = 0;
    diff = srv_const_eq_acc_step(diff, load8(a), load8(b));
    diff = srv_const_eq_acc_step(diff, load8(a + 1), load8(b + 1));
    diff = srv_const_eq_acc_step(diff, load8(a + 2), load8(b + 2));
    diff = srv_const_eq_acc_step(diff, load8(a + 3), load8(b + 3));
    diff = srv_const_eq_acc_step(diff, load8(a + 4), load8(b + 4));
    diff = srv_const_eq_acc_step(diff, load8(a + 5), load8(b + 5));
    diff = srv_const_eq_acc_step(diff, load8(a + 6), load8(b + 6));
    diff = srv_const_eq_acc_step(diff, load8(a + 7), load8(b + 7));
    if diff == 0 { return 1; }
    return 0;
}
