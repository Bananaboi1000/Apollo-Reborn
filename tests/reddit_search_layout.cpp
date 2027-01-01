#include "../src/ApolloSearchRowLayout.h"
#include <cassert>
#include <cstdio>
#include <initializer_list>

int main() {
    unsigned cases = 0;
    for (int w=206; w<=1400; w++) {
        for (int size : {15, 18, 21}) {
            for (int lines : {1, 2, 3, 4}) {
                for (int thumb : {0, 1}) {
                    const auto g = RFSearchMetrics(w,0,0,thumb,size,lines*size,size);
                    assert(g.titleWidth >= 119);
                    assert(g.titleY >= g.avatar + 14);
                    assert(g.titleWidth + g.pad <= g.previewX);
                    assert(g.previewX + g.previewWidth <= w - g.pad);
                    assert(g.summaryY > g.titleY + lines*size);
                    assert(g.height >= g.summaryY + size + 9);
                    assert(g.height >= g.titleY + g.previewHeight + 9);
                    if (thumb) assert(g.previewWidth >= 52 && g.titleWidth + g.pad + 9 == g.previewX);
                    else assert(g.previewWidth == 0 && g.titleWidth == w - 2*g.pad);
                    const auto c = RFSearchMetrics(w,1,thumb,0,size,0,size);
                    assert(c.titleWidth >= 80);
                    assert(c.avatar + c.pad < c.textX);
                    assert(c.textX + c.titleWidth + c.joinWidth <= w - c.pad);
                    assert(c.height >= 3*size + 20);
                    cases += 2;
                }
            }
        }
    }
    printf("Passed %u search result layouts\n",cases);
}
