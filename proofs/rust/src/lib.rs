//! A safe Rust translation of `bench/corpus/pair_order/prog.c`, and a wrong
//! one that the refinement proof must reject.

pub struct Pair {
    pub lo: i32,
    pub hi: i32,
}

pub fn order(p: &mut Pair) -> i32 {
    if p.lo > p.hi {
        let t = p.lo;
        p.lo = p.hi;
        p.hi = t;
        1
    } else {
        0
    }
}

pub fn pair_order(a: i32, b: i32) -> i32 {
    let mut s = Pair { lo: a, hi: b };
    let sw = order(&mut s);
    s.hi - s.lo + sw
}

// off by one on purpose
pub fn pair_order_off(a: i32, b: i32) -> i32 {
    let mut s = Pair { lo: a, hi: b };
    let sw = order(&mut s);
    s.hi - s.lo + sw + 1
}

#[cfg(test)]
mod tests {
    // every input the C baseline records as defined gives the C result
    #[test]
    fn agrees_with_c_baseline() {
        let text = std::fs::read_to_string("../../bench/baseline/pair_order.txt").unwrap();
        let mut n = 0;
        for line in text.lines().filter(|l| !l.starts_with('#')) {
            let (input, out) = line.split_once('\t').unwrap();
            let ab: Vec<i32> = input.split_whitespace().map(|x| x.parse().unwrap()).collect();
            assert_eq!(super::pair_order(ab[0], ab[1]).to_string(), out, "input {input}");
            n += 1;
        }
        assert!(n >= 90, "only {n} defined inputs");
    }
}
