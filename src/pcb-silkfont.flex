// Shared 4x6 vector stroke font for 2D & 3D PCB silkscreen markings.
// Glyph coordinates are in tenths of grid units: x in 0..40, y in 0..60 (origin bottom-left).

fn puppy_pcb_silk_push_seg(buf,gx0,gy0,gx1,gy1) {
    let r=m_take(32);
    store64(r,gx0);store64(r+8,gy0);
    store64(r+16,gx1);store64(r+24,gy1);
    m_append(buf,r,32);
    return 1;
}

fn puppy_pcb_silk_align_code(align_s) {
    if !align_s || !m_len(align_s) {return 0;}
    if m_eq(align_s,"left") {return 1;}
    if m_eq(align_s,"right") {return 2;}
    return 0;
}

fn puppy_pcb_silk_glyph(ch,segs) {
    if ch>=97 && ch<=122 {ch=ch-32;}
    if ch==32 {return 1;} // space

    // Digits 0-9
    if ch==48 { // 0
        puppy_pcb_silk_push_seg(segs,10,0,30,0);puppy_pcb_silk_push_seg(segs,30,0,40,12);
        puppy_pcb_silk_push_seg(segs,40,12,40,48);puppy_pcb_silk_push_seg(segs,40,48,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,10,60);puppy_pcb_silk_push_seg(segs,10,60,0,48);
        puppy_pcb_silk_push_seg(segs,0,48,0,12);puppy_pcb_silk_push_seg(segs,0,12,10,0);
        puppy_pcb_silk_push_seg(segs,5,10,35,50);
        return 1;
    }
    if ch==49 { // 1
        puppy_pcb_silk_push_seg(segs,8,0,34,0);puppy_pcb_silk_push_seg(segs,21,0,21,60);
        puppy_pcb_silk_push_seg(segs,21,60,10,48);
        return 1;
    }
    if ch==50 { // 2
        puppy_pcb_silk_push_seg(segs,0,48,10,60);puppy_pcb_silk_push_seg(segs,10,60,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,40,48);puppy_pcb_silk_push_seg(segs,40,48,40,36);
        puppy_pcb_silk_push_seg(segs,40,36,0,0);puppy_pcb_silk_push_seg(segs,0,0,40,0);
        return 1;
    }
    if ch==51 { // 3
        puppy_pcb_silk_push_seg(segs,0,50,10,60);puppy_pcb_silk_push_seg(segs,10,60,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,40,50);puppy_pcb_silk_push_seg(segs,40,50,40,38);
        puppy_pcb_silk_push_seg(segs,40,38,30,30);puppy_pcb_silk_push_seg(segs,14,30,30,30);
        puppy_pcb_silk_push_seg(segs,30,30,40,22);puppy_pcb_silk_push_seg(segs,40,22,40,10);
        puppy_pcb_silk_push_seg(segs,40,10,30,0);puppy_pcb_silk_push_seg(segs,30,0,10,0);
        puppy_pcb_silk_push_seg(segs,10,0,0,10);
        return 1;
    }
    if ch==52 { // 4
        puppy_pcb_silk_push_seg(segs,30,0,30,60);puppy_pcb_silk_push_seg(segs,30,60,0,20);
        puppy_pcb_silk_push_seg(segs,0,20,40,20);
        return 1;
    }
    if ch==53 { // 5
        puppy_pcb_silk_push_seg(segs,38,60,0,60);puppy_pcb_silk_push_seg(segs,0,60,0,34);
        puppy_pcb_silk_push_seg(segs,0,34,30,34);puppy_pcb_silk_push_seg(segs,30,34,40,24);
        puppy_pcb_silk_push_seg(segs,40,24,40,10);puppy_pcb_silk_push_seg(segs,40,10,30,0);
        puppy_pcb_silk_push_seg(segs,30,0,8,0);puppy_pcb_silk_push_seg(segs,8,0,0,10);
        return 1;
    }
    if ch==54 { // 6
        puppy_pcb_silk_push_seg(segs,36,54,28,60);puppy_pcb_silk_push_seg(segs,28,60,12,60);
        puppy_pcb_silk_push_seg(segs,12,60,0,46);puppy_pcb_silk_push_seg(segs,0,46,0,10);
        puppy_pcb_silk_push_seg(segs,0,10,10,0);puppy_pcb_silk_push_seg(segs,10,0,30,0);
        puppy_pcb_silk_push_seg(segs,30,0,40,10);puppy_pcb_silk_push_seg(segs,40,10,40,24);
        puppy_pcb_silk_push_seg(segs,40,24,30,32);puppy_pcb_silk_push_seg(segs,30,32,0,32);
        return 1;
    }
    if ch==55 { // 7
        puppy_pcb_silk_push_seg(segs,0,60,40,60);puppy_pcb_silk_push_seg(segs,40,60,14,0);
        return 1;
    }
    if ch==56 { // 8
        puppy_pcb_silk_push_seg(segs,10,30,30,30);puppy_pcb_silk_push_seg(segs,30,30,40,40);
        puppy_pcb_silk_push_seg(segs,40,40,40,50);puppy_pcb_silk_push_seg(segs,40,50,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,10,60);puppy_pcb_silk_push_seg(segs,10,60,0,50);
        puppy_pcb_silk_push_seg(segs,0,50,0,40);puppy_pcb_silk_push_seg(segs,0,40,10,30);
        puppy_pcb_silk_push_seg(segs,10,30,0,20);puppy_pcb_silk_push_seg(segs,0,20,0,10);
        puppy_pcb_silk_push_seg(segs,0,10,10,0);puppy_pcb_silk_push_seg(segs,10,0,30,0);
        puppy_pcb_silk_push_seg(segs,30,0,40,10);puppy_pcb_silk_push_seg(segs,40,10,40,20);
        puppy_pcb_silk_push_seg(segs,40,20,30,30);
        return 1;
    }
    if ch==57 { // 9
        puppy_pcb_silk_push_seg(segs,4,6,12,0);
        puppy_pcb_silk_push_seg(segs,12,0,28,0);puppy_pcb_silk_push_seg(segs,28,0,40,14);
        puppy_pcb_silk_push_seg(segs,40,14,40,50);puppy_pcb_silk_push_seg(segs,40,50,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,10,60);puppy_pcb_silk_push_seg(segs,10,60,0,50);
        puppy_pcb_silk_push_seg(segs,0,50,0,36);puppy_pcb_silk_push_seg(segs,0,36,10,28);
        puppy_pcb_silk_push_seg(segs,10,28,40,28);
        return 1;
    }

    // Uppercase A-Z (65..90)
    if ch==65 { // A
        puppy_pcb_silk_push_seg(segs,0,0,0,46);puppy_pcb_silk_push_seg(segs,0,46,12,60);
        puppy_pcb_silk_push_seg(segs,12,60,28,60);puppy_pcb_silk_push_seg(segs,28,60,40,46);
        puppy_pcb_silk_push_seg(segs,40,46,40,0);puppy_pcb_silk_push_seg(segs,0,24,40,24);
        return 1;
    }
    if ch==66 { // B
        puppy_pcb_silk_push_seg(segs,0,0,0,60);puppy_pcb_silk_push_seg(segs,0,60,28,60);
        puppy_pcb_silk_push_seg(segs,28,60,38,50);puppy_pcb_silk_push_seg(segs,38,50,38,40);
        puppy_pcb_silk_push_seg(segs,38,40,28,32);puppy_pcb_silk_push_seg(segs,0,32,28,32);
        puppy_pcb_silk_push_seg(segs,28,32,40,22);puppy_pcb_silk_push_seg(segs,40,22,40,10);
        puppy_pcb_silk_push_seg(segs,40,10,28,0);puppy_pcb_silk_push_seg(segs,28,0,0,0);
        return 1;
    }
    if ch==67 { // C
        puppy_pcb_silk_push_seg(segs,40,48,30,60);puppy_pcb_silk_push_seg(segs,30,60,10,60);
        puppy_pcb_silk_push_seg(segs,10,60,0,48);puppy_pcb_silk_push_seg(segs,0,48,0,12);
        puppy_pcb_silk_push_seg(segs,0,12,10,0);puppy_pcb_silk_push_seg(segs,10,0,30,0);
        puppy_pcb_silk_push_seg(segs,30,0,40,12);
        return 1;
    }
    if ch==68 { // D
        puppy_pcb_silk_push_seg(segs,0,0,0,60);puppy_pcb_silk_push_seg(segs,0,60,26,60);
        puppy_pcb_silk_push_seg(segs,26,60,40,46);puppy_pcb_silk_push_seg(segs,40,46,40,14);
        puppy_pcb_silk_push_seg(segs,40,14,26,0);puppy_pcb_silk_push_seg(segs,26,0,0,0);
        return 1;
    }
    if ch==69 { // E
        puppy_pcb_silk_push_seg(segs,40,60,0,60);puppy_pcb_silk_push_seg(segs,0,60,0,0);
        puppy_pcb_silk_push_seg(segs,0,0,40,0);puppy_pcb_silk_push_seg(segs,0,32,32,32);
        return 1;
    }
    if ch==70 { // F
        puppy_pcb_silk_push_seg(segs,40,60,0,60);puppy_pcb_silk_push_seg(segs,0,60,0,0);
        puppy_pcb_silk_push_seg(segs,0,32,32,32);
        return 1;
    }
    if ch==71 { // G
        puppy_pcb_silk_push_seg(segs,40,48,30,60);puppy_pcb_silk_push_seg(segs,30,60,10,60);
        puppy_pcb_silk_push_seg(segs,10,60,0,48);puppy_pcb_silk_push_seg(segs,0,48,0,12);
        puppy_pcb_silk_push_seg(segs,0,12,10,0);puppy_pcb_silk_push_seg(segs,10,0,30,0);
        puppy_pcb_silk_push_seg(segs,30,0,40,12);puppy_pcb_silk_push_seg(segs,40,12,40,28);
        puppy_pcb_silk_push_seg(segs,40,28,22,28);
        return 1;
    }
    if ch==72 { // H
        puppy_pcb_silk_push_seg(segs,0,0,0,60);puppy_pcb_silk_push_seg(segs,40,0,40,60);
        puppy_pcb_silk_push_seg(segs,0,30,40,30);
        return 1;
    }
    if ch==73 { // I
        puppy_pcb_silk_push_seg(segs,10,60,30,60);puppy_pcb_silk_push_seg(segs,20,60,20,0);
        puppy_pcb_silk_push_seg(segs,10,0,30,0);
        return 1;
    }
    if ch==74 { // J
        puppy_pcb_silk_push_seg(segs,16,60,40,60);puppy_pcb_silk_push_seg(segs,32,60,32,12);
        puppy_pcb_silk_push_seg(segs,32,12,22,0);puppy_pcb_silk_push_seg(segs,22,0,10,0);
        puppy_pcb_silk_push_seg(segs,10,0,0,12);
        return 1;
    }
    if ch==75 { // K
        puppy_pcb_silk_push_seg(segs,0,0,0,60);puppy_pcb_silk_push_seg(segs,40,60,0,26);
        puppy_pcb_silk_push_seg(segs,10,35,40,0);
        return 1;
    }
    if ch==76 { // L
        puppy_pcb_silk_push_seg(segs,0,60,0,0);puppy_pcb_silk_push_seg(segs,0,0,40,0);
        return 1;
    }
    if ch==77 { // M
        puppy_pcb_silk_push_seg(segs,0,0,0,60);puppy_pcb_silk_push_seg(segs,0,60,20,30);
        puppy_pcb_silk_push_seg(segs,20,30,40,60);puppy_pcb_silk_push_seg(segs,40,60,40,0);
        return 1;
    }
    if ch==78 { // N
        puppy_pcb_silk_push_seg(segs,0,0,0,60);puppy_pcb_silk_push_seg(segs,0,60,40,0);
        puppy_pcb_silk_push_seg(segs,40,0,40,60);
        return 1;
    }
    if ch==79 { // O
        puppy_pcb_silk_push_seg(segs,10,0,30,0);puppy_pcb_silk_push_seg(segs,30,0,40,12);
        puppy_pcb_silk_push_seg(segs,40,12,40,48);puppy_pcb_silk_push_seg(segs,40,48,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,10,60);puppy_pcb_silk_push_seg(segs,10,60,0,48);
        puppy_pcb_silk_push_seg(segs,0,48,0,12);puppy_pcb_silk_push_seg(segs,0,12,10,0);
        return 1;
    }
    if ch==80 { // P
        puppy_pcb_silk_push_seg(segs,0,0,0,60);puppy_pcb_silk_push_seg(segs,0,60,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,40,50);puppy_pcb_silk_push_seg(segs,40,50,40,38);
        puppy_pcb_silk_push_seg(segs,40,38,30,28);puppy_pcb_silk_push_seg(segs,30,28,0,28);
        return 1;
    }
    if ch==81 { // Q
        puppy_pcb_silk_push_seg(segs,10,0,30,0);puppy_pcb_silk_push_seg(segs,30,0,40,12);
        puppy_pcb_silk_push_seg(segs,40,12,40,48);puppy_pcb_silk_push_seg(segs,40,48,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,10,60);puppy_pcb_silk_push_seg(segs,10,60,0,48);
        puppy_pcb_silk_push_seg(segs,0,48,0,12);puppy_pcb_silk_push_seg(segs,0,12,10,0);
        puppy_pcb_silk_push_seg(segs,24,14,42,-4);
        return 1;
    }
    if ch==82 { // R
        puppy_pcb_silk_push_seg(segs,0,0,0,60);puppy_pcb_silk_push_seg(segs,0,60,30,60);
        puppy_pcb_silk_push_seg(segs,30,60,40,50);puppy_pcb_silk_push_seg(segs,40,50,40,38);
        puppy_pcb_silk_push_seg(segs,40,38,30,28);puppy_pcb_silk_push_seg(segs,30,28,0,28);
        puppy_pcb_silk_push_seg(segs,22,28,40,0);
        return 1;
    }
    if ch==83 { // S
        puppy_pcb_silk_push_seg(segs,40,50,30,60);puppy_pcb_silk_push_seg(segs,30,60,10,60);
        puppy_pcb_silk_push_seg(segs,10,60,0,50);puppy_pcb_silk_push_seg(segs,0,50,0,40);
        puppy_pcb_silk_push_seg(segs,0,40,10,32);puppy_pcb_silk_push_seg(segs,10,32,30,28);
        puppy_pcb_silk_push_seg(segs,30,28,40,20);puppy_pcb_silk_push_seg(segs,40,20,40,10);
        puppy_pcb_silk_push_seg(segs,40,10,30,0);puppy_pcb_silk_push_seg(segs,30,0,10,0);
        puppy_pcb_silk_push_seg(segs,10,0,0,10);
        return 1;
    }
    if ch==84 { // T
        puppy_pcb_silk_push_seg(segs,0,60,40,60);puppy_pcb_silk_push_seg(segs,20,60,20,0);
        return 1;
    }
    if ch==85 { // U
        puppy_pcb_silk_push_seg(segs,0,60,0,12);puppy_pcb_silk_push_seg(segs,0,12,10,0);
        puppy_pcb_silk_push_seg(segs,10,0,30,0);puppy_pcb_silk_push_seg(segs,30,0,40,12);
        puppy_pcb_silk_push_seg(segs,40,12,40,60);
        return 1;
    }
    if ch==86 { // V
        puppy_pcb_silk_push_seg(segs,0,60,20,0);puppy_pcb_silk_push_seg(segs,20,0,40,60);
        return 1;
    }
    if ch==87 { // W
        puppy_pcb_silk_push_seg(segs,0,60,10,0);puppy_pcb_silk_push_seg(segs,10,0,20,30);
        puppy_pcb_silk_push_seg(segs,20,30,30,0);puppy_pcb_silk_push_seg(segs,30,0,40,60);
        return 1;
    }
    if ch==88 { // X
        puppy_pcb_silk_push_seg(segs,0,60,40,0);puppy_pcb_silk_push_seg(segs,40,60,0,0);
        return 1;
    }
    if ch==89 { // Y
        puppy_pcb_silk_push_seg(segs,0,60,20,30);puppy_pcb_silk_push_seg(segs,40,60,20,30);
        puppy_pcb_silk_push_seg(segs,20,30,20,0);
        return 1;
    }
    if ch==90 { // Z
        puppy_pcb_silk_push_seg(segs,0,60,40,60);puppy_pcb_silk_push_seg(segs,40,60,0,0);
        puppy_pcb_silk_push_seg(segs,0,0,40,0);
        return 1;
    }

    // Symbols: + - _ / \ . , : ; ( ) [ ] # ! ? = * & % ' "
    if ch==43 { // +
        puppy_pcb_silk_push_seg(segs,6,30,34,30);puppy_pcb_silk_push_seg(segs,20,16,20,44);
        return 1;
    }
    if ch==45 { // -
        puppy_pcb_silk_push_seg(segs,6,30,34,30);
        return 1;
    }
    if ch==95 { // _
        puppy_pcb_silk_push_seg(segs,0,0,40,0);
        return 1;
    }
    if ch==47 { // /
        puppy_pcb_silk_push_seg(segs,4,0,36,60);
        return 1;
    }
    if ch==92 { // backslash
        puppy_pcb_silk_push_seg(segs,4,60,36,0);
        return 1;
    }
    if ch==46 { // .
        puppy_pcb_silk_push_seg(segs,17,0,23,0);puppy_pcb_silk_push_seg(segs,20,0,20,6);
        return 1;
    }
    if ch==44 { // ,
        puppy_pcb_silk_push_seg(segs,22,8,16,-6);
        return 1;
    }
    if ch==58 { // :
        puppy_pcb_silk_push_seg(segs,20,40,20,46);puppy_pcb_silk_push_seg(segs,20,10,20,16);
        return 1;
    }
    if ch==59 { // ;
        puppy_pcb_silk_push_seg(segs,20,40,20,46);puppy_pcb_silk_push_seg(segs,22,14,16,-4);
        return 1;
    }
    if ch==40 { // (
        puppy_pcb_silk_push_seg(segs,28,60,16,45);puppy_pcb_silk_push_seg(segs,16,45,16,15);
        puppy_pcb_silk_push_seg(segs,16,15,28,0);
        return 1;
    }
    if ch==41 { // )
        puppy_pcb_silk_push_seg(segs,12,60,24,45);puppy_pcb_silk_push_seg(segs,24,45,24,15);
        puppy_pcb_silk_push_seg(segs,24,15,12,0);
        return 1;
    }
    if ch==91 { // [
        puppy_pcb_silk_push_seg(segs,28,60,14,60);puppy_pcb_silk_push_seg(segs,14,60,14,0);
        puppy_pcb_silk_push_seg(segs,14,0,28,0);
        return 1;
    }
    if ch==93 { // ]
        puppy_pcb_silk_push_seg(segs,12,60,26,60);puppy_pcb_silk_push_seg(segs,26,60,26,0);
        puppy_pcb_silk_push_seg(segs,26,0,12,0);
        return 1;
    }
    if ch==35 { // #
        puppy_pcb_silk_push_seg(segs,12,0,16,60);puppy_pcb_silk_push_seg(segs,26,0,30,60);
        puppy_pcb_silk_push_seg(segs,4,20,38,20);puppy_pcb_silk_push_seg(segs,4,40,38,40);
        return 1;
    }
    if ch==33 { // !
        puppy_pcb_silk_push_seg(segs,20,60,20,18);puppy_pcb_silk_push_seg(segs,20,6,20,0);
        return 1;
    }
    if ch==63 { // ?
        puppy_pcb_silk_push_seg(segs,4,48,12,60);puppy_pcb_silk_push_seg(segs,12,60,28,60);
        puppy_pcb_silk_push_seg(segs,28,60,36,50);puppy_pcb_silk_push_seg(segs,36,50,36,38);
        puppy_pcb_silk_push_seg(segs,36,38,20,26);puppy_pcb_silk_push_seg(segs,20,26,20,16);
        puppy_pcb_silk_push_seg(segs,20,6,20,0);
        return 1;
    }
    if ch==61 { // =
        puppy_pcb_silk_push_seg(segs,6,38,34,38);puppy_pcb_silk_push_seg(segs,6,22,34,22);
        return 1;
    }
    if ch==42 { // *
        puppy_pcb_silk_push_seg(segs,20,16,20,44);puppy_pcb_silk_push_seg(segs,8,22,32,38);
        puppy_pcb_silk_push_seg(segs,8,38,32,22);
        return 1;
    }
    if ch==38 { // &
        puppy_pcb_silk_push_seg(segs,38,0,6,42);puppy_pcb_silk_push_seg(segs,6,42,6,52);
        puppy_pcb_silk_push_seg(segs,6,52,14,60);puppy_pcb_silk_push_seg(segs,14,60,26,60);
        puppy_pcb_silk_push_seg(segs,26,60,32,52);puppy_pcb_silk_push_seg(segs,32,52,32,42);
        puppy_pcb_silk_push_seg(segs,32,42,0,18);puppy_pcb_silk_push_seg(segs,0,18,0,8);
        puppy_pcb_silk_push_seg(segs,0,8,10,0);puppy_pcb_silk_push_seg(segs,10,0,26,0);
        puppy_pcb_silk_push_seg(segs,26,0,38,16);
        return 1;
    }
    if ch==37 { // %
        puppy_pcb_silk_push_seg(segs,4,0,36,60);
        puppy_pcb_silk_push_seg(segs,4,50,12,50);puppy_pcb_silk_push_seg(segs,12,50,12,58);
        puppy_pcb_silk_push_seg(segs,12,58,4,58);puppy_pcb_silk_push_seg(segs,4,58,4,50);
        puppy_pcb_silk_push_seg(segs,28,2,36,2);puppy_pcb_silk_push_seg(segs,36,2,36,10);
        puppy_pcb_silk_push_seg(segs,36,10,28,10);puppy_pcb_silk_push_seg(segs,28,10,28,2);
        return 1;
    }
    if ch==39 { // '
        puppy_pcb_silk_push_seg(segs,20,60,18,44);
        return 1;
    }
    if ch==34 { // "
        puppy_pcb_silk_push_seg(segs,14,60,14,44);puppy_pcb_silk_push_seg(segs,26,60,26,44);
        return 1;
    }

    // Fallback: small hollow box for unsupported glyphs
    puppy_pcb_silk_push_seg(segs,6,10,34,10);puppy_pcb_silk_push_seg(segs,34,10,34,50);
    puppy_pcb_silk_push_seg(segs,34,50,6,50);puppy_pcb_silk_push_seg(segs,6,50,6,10);
    return 1;
}

fn puppy_pcb_silk_xform(lx,ly,ox_um,oy_um,c,s,is_bottom,out_xy) {
    let rx=(lx*c-ly*s)/1000000;
    let ry=(lx*s+ly*c)/1000000;
    if is_bottom {
        store64(out_xy,ox_um-rx);
        store64(out_xy+8,oy_um+ry);
    }else {
        store64(out_xy,ox_um+rx);
        store64(out_xy+8,oy_um+ry);
    }
    return 1;
}

// Emit world-space 32-byte line segments [wx0, wy0, wx1, wy1] in um into `out_segs` (m_buffer).
fn puppy_pcb_silk_segments(text,ox_um,oy_um,size_um,rot_deg,is_bottom,align_code,out_segs) {
    if !text || !out_segs {return 0;}
    let n=m_len(text);
    if n<=0 {return 0;}
    if size_um<200 {size_um=1200;}
    let char_w=(size_um*40)/60;
    let pitch=(size_um*55)/60;
    let total_w=(n-1)*pitch+char_w;
    let base_x=-(total_w/2);
    if align_code==1 {base_x=0;}
    else if align_code==2 {base_x=-total_w;}
    let base_y=-(size_um/2);

    let r=((rot_deg%360)+360)%360;
    let c=cg_cos(r*1000);let s=cg_sin(r*1000);
    let p0=m_take(16);let p1=m_take(16);
    let gsegs=m_buffer();
    let i=0;
    while i<n {
        let ch=load8(text+i);
        store64(gsegs+8,0);
        puppy_pcb_silk_glyph(ch,gsegs);
        let cnt=load64(gsegs+8)/32;
        let gdata=m_data(gsegs);
        let cx_off=base_x+i*pitch;
        let k=0;
        while k<cnt {
            let seg=gdata+k*32;
            let lx0=cx_off+(load64(seg)*size_um)/60;
            let ly0=base_y+(load64(seg+8)*size_um)/60;
            let lx1=cx_off+(load64(seg+16)*size_um)/60;
            let ly1=base_y+(load64(seg+24)*size_um)/60;
            puppy_pcb_silk_xform(lx0,ly0,ox_um,oy_um,c,s,is_bottom,p0);
            puppy_pcb_silk_xform(lx1,ly1,ox_um,oy_um,c,s,is_bottom,p1);
            let rec=m_take(32);
            store64(rec,load64(p0));store64(rec+8,load64(p0+8));
            store64(rec+16,load64(p1));store64(rec+24,load64(p1+8));
            m_append(out_segs,rec,32);
            k=k+1;
        }
        i=i+1;
    }
    return load64(out_segs+8)/32;
}

// Compute world-space axis-aligned bounding box [min_x, min_y, max_x, max_y] in um.
fn puppy_pcb_silk_bounds(text,ox_um,oy_um,size_um,thick_um,rot_deg,is_bottom,align_code,out_box) {
    if !text || !out_box {return 0;}
    let n=m_len(text);
    if n<=0 {
        store64(out_box,ox_um);store64(out_box+8,oy_um);
        store64(out_box+16,ox_um);store64(out_box+24,oy_um);
        return 0;
    }
    if size_um<200 {size_um=1200;}
    let hw=thick_um/2;if hw<60 {hw=60;}
    let char_w=(size_um*40)/60;
    let pitch=(size_um*55)/60;
    let total_w=(n-1)*pitch+char_w;
    let base_x=-(total_w/2);
    if align_code==1 {base_x=0;}
    else if align_code==2 {base_x=-total_w;}
    let base_y=-(size_um/2);

    let lx0=base_x-hw;let ly0=base_y-hw;
    let lx1=base_x+total_w+hw;let ly1=base_y+size_um+hw;
    let r=((rot_deg%360)+360)%360;
    let c=cg_cos(r*1000);let s=cg_sin(r*1000);
    let pt=m_take(16);
    let min_x=0;let min_y=0;let max_x=0;let max_y=0;
    let k=0;
    while k<4 {
        let lx=lx0;let ly=ly0;
        if k==1 || k==2 {lx=lx1;}
        if k==2 || k==3 {ly=ly1;}
        puppy_pcb_silk_xform(lx,ly,ox_um,oy_um,c,s,is_bottom,pt);
        let wx=load64(pt);let wy=load64(pt+8);
        if k==0 {min_x=wx;max_x=wx;min_y=wy;max_y=wy;}
        else {
            if wx<min_x {min_x=wx;}if wx>max_x {max_x=wx;}
            if wy<min_y {min_y=wy;}if wy>max_y {max_y=wy;}
        }
        k=k+1;
    }
    store64(out_box,min_x);store64(out_box+8,min_y);
    store64(out_box+16,max_x);store64(out_box+24,max_y);
    return 1;
}
