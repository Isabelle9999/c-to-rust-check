/* surface | holdem_hands | int holdem_hands(int a, int b) */
/* adapted; see THIRD_PARTY_NOTICES. CardCompare, HandCompare, HandClassify
   and the helpers HandClassify calls (HandIsFourOfAKind, HandIsFullHouse,
   HandIsFlush, HandIsStraight, HandIsWheel, HandIsThreeOfAKind,
   HandIsTwoPair, HandIsPair) are upstream's, with Suit, Rank, Card and
   HandType from the headers, with these changes: the definitions ordered
   so each comes before its first call and the prototypes removed;
   HandIsStraightFlush, HandIsWheelFlush and HandIsHighCard dropped, as
   nothing calls them; bool written _Bool, true 1 and false 0; HAND_LENGTH
   expanded to 5; upstream's comments dropped; size_t declared here as glibc
   gives it on x86-64 instead of by <stdlib.h>, <stddef.h> and <stdbool.h>.
   HandSort is not taken. the entry holdem_hands is new: it deals two hands
   of five distinct cards from a and b, some fixed hands among the choices,
   puts each in the order HandSort gives (the rank with the most cards
   first, ties by rank, highest first), and returns both classifications
   and the sign of HandCompare */
typedef unsigned long size_t;

typedef enum { InvalidSuit, Club, Diamond, Heart, Spade } Suit;
typedef enum {
    InvalidRank, Deuce, Trey, Four, Five, Six, Seven,
    Eight, Nine, Ten, Jack, Queen, King, Ace
} Rank;

typedef struct {
    Rank rank;
    Suit suit;
} Card;

typedef enum {
    InvalidHand, HighCard, Pair, TwoPair, ThreeOfAKind,
    Wheel, Straight, Flush, FullHouse, FourOfAKind, WheelFlush,
    StraightFlush,
} HandType;

int CardCompare(const Card* a, const Card* b) {
    return a->rank - b->rank;
}

static _Bool HandIsFourOfAKind(const Card* cards) {
    return cards[0].rank == cards[3].rank;
}

static _Bool HandIsFullHouse(const Card* cards) {
    return cards[0].rank == cards[2].rank
        && cards[3].rank == cards[4].rank;
}

static _Bool HandIsFlush(const Card* cards) {
    for (size_t i = 1; i < 5; ++i)
        if (cards[i].suit != cards[0].suit)
            return 0;

    return 1;
}

static _Bool HandIsStraight(const Card* cards) {
    return cards[0].rank == cards[1].rank + 1
        && cards[0].rank == cards[4].rank + 4;
}

static _Bool HandIsWheel(const Card* cards) {
       return cards[0].rank == Ace && cards[1].rank == Five;
}

static _Bool HandIsThreeOfAKind(const Card* cards) {
    return cards[0].rank == cards[2].rank;
}

static _Bool HandIsTwoPair(const Card* cards) {
    return cards[2].rank == cards[3].rank;
}

static _Bool HandIsPair(const Card* cards) {
    return cards[0].rank == cards[1].rank;
}

HandType HandClassify(Card* cards) {
    if (HandIsFlush(cards)) {
        if (HandIsStraight(cards)) return StraightFlush;
        if (HandIsWheel(cards))    return WheelFlush;
        return Flush;
    }
    else {
        if (HandIsFourOfAKind(cards))   return FourOfAKind;
        if (HandIsFullHouse(cards))     return FullHouse;
        if (HandIsStraight(cards))      return Straight;
        if (HandIsWheel(cards))         return Wheel;
        if (HandIsThreeOfAKind(cards))  return ThreeOfAKind;
        if (HandIsTwoPair(cards))       return TwoPair;
        if (HandIsPair(cards))          return Pair;
        return HighCard;
    }
}

int HandCompare(Card* hand1, Card* hand2) {
    HandType hand1_type = HandClassify(hand1);
    HandType hand2_type = HandClassify(hand2);
    int diff = hand1_type - hand2_type;

    if (diff != 0)
        return diff;

    for (size_t i = 0; i < 5; ++i) {
        int cmp = CardCompare(&hand1[i], &hand2[i]);
        if (cmp != 0)
            return cmp;
    }
    return 0;
}

/* card indices: flush, straight, ace-high straight, wheel, wheel flush,
   straight flush, quads, full house, trips, two pair */
static const int fixed[50] = {
    0, 3, 5, 7, 11,
    3, 17, 31, 45, 7,
    12, 24, 36, 48, 8,
    25, 26, 40, 2, 16,
    38, 26, 27, 28, 29,
    46, 47, 48, 49, 50,
    5, 18, 31, 44, 11,
    10, 23, 36, 1, 14,
    6, 19, 32, 12, 13,
    9, 22, 2, 15, 33,
};

static void deal(Card *h, unsigned v) {
    int used[52];
    unsigned sel = v % 20u;
    for (int i = 0; i < 52; i++)
        used[i] = 0;
    for (int i = 0; i < 5; i++) {
        int idx;
        if (sel < 10u) {
            idx = fixed[sel * 5u + (unsigned)i];
        } else {
            v = v * 1103515245u + 12345u;
            idx = (int)((v >> 16) % 52u);
            while (used[idx])
                idx = (idx + 1) % 52;
        }
        used[idx] = 1;
        h[i].rank = (Rank)(idx % 13 + 1);
        h[i].suit = (Suit)(idx / 13 + 1);
    }
}

/* most cards of a rank first, then higher rank */
static void order(Card *h) {
    int cnt[14];
    for (int r = 0; r < 14; r++)
        cnt[r] = 0;
    for (int i = 0; i < 5; i++)
        cnt[h[i].rank]++;
    for (int i = 1; i < 5; i++) {
        Card c = h[i];
        int k = cnt[c.rank] * 16 + (int)c.rank;
        int j = i;
        while (j > 0 && cnt[h[j - 1].rank] * 16 + (int)h[j - 1].rank < k) {
            h[j] = h[j - 1];
            j--;
        }
        h[j] = c;
    }
}

int holdem_hands(int a, int b) {
    Card h1[5];
    Card h2[5];
    deal(h1, (unsigned)a);
    deal(h2, (unsigned)b);
    order(h1);
    order(h2);
    int c1 = (int)HandClassify(h1);
    int c2 = (int)HandClassify(h2);
    int cmp = HandCompare(h1, h2);
    int sign = (cmp > 0) - (cmp < 0);
    return c1 * 64 + c2 * 4 + sign + 1;
}
