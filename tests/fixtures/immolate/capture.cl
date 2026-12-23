// Trace the pinned upstream library without modifying it. See ../README.md.
#include "lib/immolate.cl"

int trace(__constant char *name, int len) {
    seed s = s_new(name, len);
    instance inst = i_new(s);
    instance check = i_new(s);
    double before = pseudohash(text_concat(type_str(R_Erratic), s_to_string(&s)));
    for (int i = 1; i <= 52; i++) {
        double mixed = get_node_child(&inst, (__private ntype[]){N_Type},
                                      (__private int[]){R_Erratic}, 1);
        double after = inst.rngCache.nodes[0].rngState;
        lrandom rng = randomseed(mixed);
        ulong index = l_randint(&rng, 1, CARDS[0]);

        // Check the decomposed call against the chooser used by init_erratic_deck.
        if (index < 1 || index > 52 || CARDS[index] != randchoice_simple(&check, R_Erratic, CARDS))
            return 1;
        printf("%s,%d,%.17g,%.17g,%.17g,%.17g,%.17g,%lu\n",
               name, i, inst.hashedSeed, before, after, mixed, rng.out.d, index);
        before = after;
    }
    return 0;
}

int capture(void) {
    printf("seed,draw,seed_hash,stream_before,stream_after,random_seed,unit,card_index\n");
    return trace("A", 1) || trace("FIRPCJF6", 8) || trace("SNZYYE", 6);
}
