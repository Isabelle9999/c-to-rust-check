/* C11 6.8.6.1 goto, 6.8.1 labels, 6.8.6.2 continue, 6.8.3 the null
   statement; lifetimes by 6.2.4p6 and 6.8p3 */
int f(int k) {
    /* a cleanup ladder: each failure undoes what was set up before it */
    if (k == 0) {
        int r = 0;
        for (int fail = 0; fail < 4; fail++) {
            int n = 0;
            if (fail == 0) goto none;
            n += 1;
            if (fail == 1) goto undo1;
            n += 2;
            if (fail == 2) goto undo2;
            n += 4;
            r += 1000;
        undo2:
            n += 20;
        undo1:
            n += 300;
        none:
            r = r * 10 + n % 10;
        }
        return r;
    }
    /* out of two loops */
    if (k == 1) {
        int i, j, s = 0;
        for (i = 0; i < 10; i++)
            for (j = 0; j < 10; j++) {
                s += i * j;
                if (i * j == 12) goto found;
            }
        return -1;
    found:
        return i * 1000 + j * 100 + s;
    }
    /* a retry loop */
    if (k == 2) {
        int tries = 0, v = 1;
    retry:
        tries++;
        v *= 3;
        if (v < 100) goto retry;
        return tries * 1000 + v;
    }
    /* a state machine of labels */
    if (k == 3) {
        int n = 6, steps = 0;
    even:
        steps++;
        if (n == 1) goto done;
        if (n % 2) goto odd;
        n /= 2;
        goto even;
    odd:
        n = 3 * n + 1;
        steps += 100;
        goto even;
    done:
        return steps;
    }
    /* continue in a for, a while and a do */
    if (k == 4) {
        int s = 0, i = 0;
        for (int j = 0; j < 6; j++) {
            if (j % 2) continue;
            s += j;
        }
        while (i < 6) {
            i++;
            if (i % 3 == 0) continue;
            s += 10 * i;
        }
        i = 0;
        do {
            i++;
            if (i == 2) continue;
            s += 1000 * i;
        } while (i < 4);
        return s;
    }
    /* continue in a switch reaches the loop */
    if (k == 5) {
        int s = 0;
        for (int i = 0; i < 5; i++) {
            switch (i) {
            case 1:
                continue;
            case 3:
                s += 1000;
                break;
            default:
                s += i;
            }
            s += 10;
        }
        return s;
    }
    /* continue in the inner loop, break in the outer */
    if (k == 6) {
        int s = 0;
        for (int i = 0; i < 10; i++) {
            if (i == 4) break;
            for (int j = 0; j < 4; j++) {
                if (j == i) continue;
                s += j;
            }
            s += 100;
        }
        return s;
    }
    /* into a loop body: the rest of it, then the test */
    if (k == 7) {
        int i = 5, s = 0;
        goto inl;
        while (i < 8) {
            s += 10;
        inl:
            s++;
            i++;
        }
        return s * 100 + i;
    }
    /* into a case from outside the switch, through the later cases */
    if (k == 8) {
        int s = 0;
        goto mid;
        switch (k) {
        case 0:
            s += 1;
        mid:
            s += 10;
            /* fall through */
        case 1:
            s += 100;
            /* fall through */
        case 2:
            s += 1000;
            break;
        case 3:
            s += 10000;
        }
        return s;
    }
    /* from one case back to an earlier one */
    if (k == 9) {
        int s = 0, n = 0;
        switch (n + 2) {
        case 0:
        back:
            s += 1;
            /* fall through */
        case 1:
            s += 10;
            break;
        case 2:
            s += 100;
            if (n++ < 2) goto back;
        }
        return s * 10 + n;
    }
    /* back over a declaration with an initializer: it runs again */
    if (k == 10) {
        int n = 0, s = 0;
    again10:
        n++;
        int x = n * 3;
        s = s * 10 + x;
        if (n < 3) goto again10;
        return s;
    }
    /* back over an object with an initializer: it runs again */
    if (k == 11) {
        int n = 0, s = 0;
    again11:
        n++;
        int a[2] = {n, n * 10};
        int *p = &a[1];
        s += a[0] + *p;
        if (n < 3) goto again11;
        return s;
    }
    /* a block enclosing both ends keeps its object */
    if (k == 12) {
        int n = 0;
        {
            int x = 7;
            int *p = &x;
        loop12:
            n++;
            {
                int y = n;
                *p += y;
                if (y < 3) goto loop12;
            }
            return x * 10 + n;
        }
    }
    /* into an if's else arm */
    if (k == 13) {
        int r = 0;
        if (k > 0) {
            r = 1;
            goto els;
        } else {
            r = 2;
        els:
            r += 10;
        }
        return r;
    }
    /* null statements */
    if (k == 14) {
        int i;
        for (i = 0; i < 9; i++)
            ;
        if (i == 9) goto out14;
        i = 0;
    out14: ;
        return i;
    }
    /* undefined: 6.7.9p10, a scalar whose declaration the jump passed */
    if (k == 15) {
        goto past15;
        int u = 5;
    past15:
        return u + k;
    }
    /* undefined: 6.2.4p2, a pointer into a block the goto left, read */
    if (k == 16) {
        int *p = 0;
        {
            int y = k;
            p = &y;
            goto left16;
        }
    left16:
        return *p;
    }
    /* and used in arithmetic */
    if (k == 17) {
        int *p = 0;
        {
            int y[2] = {k, k};
            p = y;
            goto left17;
        }
    left17:
        return (int)(p + 1 - p);
    }
    /* undefined: 6.2.4p6, a block entered by a jump, read before a store */
    if (k == 18) {
        goto in18;
        {
            int a[2];
            a[0] = 1;
        in18:
            return a[0];
        }
    }
    /* and past the initializer */
    if (k == 19) {
        goto in19;
        {
            int a[2] = {1, 2};
        in19:
            return a[1];
        }
    }
    /* undefined: 6.2.4p6, back over an object without an initializer */
    if (k == 20) {
        int n = 0;
        {
        back20:
            n++;
            int a[1];
            if (n > 1) return a[0];
            a[0] = k;
            goto back20;
        }
    }
    /* forward past a declaration this block instance already reached: it
       keeps its value (6.2.4p6) */
    if (k == 21) {
        int r = 0, n = 0;
        {
        top21:
            if (n) goto past21;
            int a = 5;
            n = 1;
            goto top21;
        past21:
            r = a;
        }
        return r;
    }
    /* and a pointer to an object declared before it */
    if (k == 22) {
        int r = 0, n = 0;
        {
        top22:
            if (n) goto past22;
            int a = 5;
            int *p = &a;
            n = 1;
            goto top22;
        past22:
            r = a + (p == &a);
        }
        return r;
    }
    /* undefined: 6.2.4p6, a loop body's next pass past its declaration;
       here the earlier pass's value, a missed report */
    if (k == 23) {
        int r = 0;
        for (int i = 0; i < 2; i++) {
            if (i) goto past23;
            int a = 5;
        past23:
            r = r * 10 + a;
        }
        return r;
    }
    /* undefined: 6.2.4p6, a switch body entered again by a jump past its
       initializer */
    if (k == 24) {
        int n = 0;
    top24:
        if (n) goto in24;
        switch (k) {
        case 24:
            n = 1;
            int w = 5;
        in24:
            if (n == 2) return w;
            n = 2;
        }
        goto top24;
    }
    /* undefined: 6.2.4p6, back over a declaration without an initializer
       in a case; here the value kept, a missed report */
    if (k == 25) {
        int r = 0;
        switch (k) {
        case 25:
            r = 0;
        again25: ;
            int z;
            if (r == 1) return z;
            z = 7;
            r = 1;
            goto again25;
        }
        return r;
    }
    return 0;
}
