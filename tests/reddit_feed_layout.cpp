#include "../src/ApolloFeedPillLayout.h"
#include <initializer_list>
#include <cassert>
#include <cstdio>

int main() {
    unsigned cases = 0;
    for (int w = 160; w <= 1200; ++w) {
        for (int s : {0, 7, 16, 34, 77, 145}) {
            for (int c : {0, 7, 16, 34, 77, 145}) {
                auto p = ApolloFeedPillLayout(w, s, c);
                assert(p.up >= 44 && p.down >= 44 && p.comments >= 44 && p.action >= 44);
                double end = p.margin + p.up + p.down + p.gap + p.comments;
                assert(end <= w - p.margin);
                if (!p.twoRows) assert(end + p.gap <= p.crosspostX);
                assert(p.crosspostX >= p.margin && p.crosspostX + p.action + p.gap <= p.shareX);
                assert(p.shareX + p.action == w - p.margin);
                assert(p.height == (p.twoRows ? 88 : 44));
                if (w >= 260) assert(!p.twoRows);
                ++cases;
            }
        }
    }
    printf("Passed %u feed layout cases\n", cases);
}
