#include "../src/ApolloFeedPillLayout.h"
#include "../src/ApolloCommunityLayout.h"
#include "../src/ApolloRedditHome.h"
#include <initializer_list>
#include <cassert>
#include <cstdio>
#include <cstring>

static void testHomeDrawer() {
    for (auto mode : {RFBarNative, RFBarRedditSearch, RFBarCommunity}) {
        for (int flags = 0; flags < 4; ++flags) {
            bool home = flags & 1, back = flags & 2;
            assert(RFHomeDrawerBack(mode,home,back) == (mode == RFBarRedditSearch && flags == 3));
        }
    }
    assert(!RFDrawerPullOpens(500,1200,0,true));
    assert(RFDrawerPullProgress(55,0) == 0);
    for (int width = 240; width <= 380; ++width) {
        assert(RFDrawerPullProgress(-1,width) == 0);
        assert(RFDrawerPullProgress(width / 2.,width) == .5);
        assert(RFDrawerPullProgress(width + 50,width) == 1);
        assert(!RFDrawerPullOpens(-30,0,width,true));
        assert(!RFDrawerPullOpens(20,1400,width,true));  // short swipe
        assert(!RFDrawerPullOpens(44,549,width,true));
        assert(RFDrawerPullOpens(44,550,width,true));    // flick
        assert(!RFDrawerPullOpens(.29 * width,0,width,true));
        assert(RFDrawerPullOpens(.31 * width,0,width,true));
        assert(!RFDrawerPullOpens(.55 * width,-320,width,true));  // reversing
        assert(!RFDrawerPullOpens(width,850,width,false));        // cancelled
    }
    puts("Passed Home Back routing and drawer pulls, reversals and cancellations at 141 widths");
}

static void testHome() {
    static_assert(RFHomeTabCount == 4 && RFHomePopular == 3, "Popular follows News");
    assert(RFSelectedHomeTab(RFHomeFollowing, true) == RFHomeForYou);
    assert(RFSelectedHomeTab(RFHomeFollowing, false) == RFHomeFollowing);
    assert(RFSelectedHomeTab(RFHomeLatest, true) == RFHomeFollowing);
    assert(RFSelectedHomeTab(RFHomeLatest, false) == RFHomeFollowing);
    for (auto tab : {RFHomeNews, RFHomePopular}) {
        assert(RFSelectedHomeTab(tab, false) == tab);
        assert(RFSelectedHomeTab(tab, true) == tab);
    }
    for (auto tab : {RFHomeForYou, RFHomeFollowing, RFHomeNews, RFHomePopular, RFHomeLatest}) {
        for (int flags = 0; flags < 4; ++flags) {
            const char *path = RFHomeListingPath(tab, flags & 1, flags & 2);
            if (flags != 1 || tab < RFHomeNews) assert(!path);
            else if (tab == RFHomeNews)
                assert(path && !strcmp(path, "r/news+worldnews+science+technology/new.json"));
            else if (tab == RFHomePopular) assert(path && !strcmp(path, "r/popular/hot.json"));
            else assert(path && !strcmp(path, "new.json"));
        }
    }
    for (int width = 176; width <= 1200; ++width) {
        double x = RFHomeTabEdge(width, 0);
        assert(x >= 0);
        for (int tab = 0; tab < RFHomeTabCount; ++tab) {
            double right = RFHomeTabEdge(width, tab + 1);
            assert(right <= width && right - x >= 44);
            if (width >= 240 && tab == RFHomeFollowing) assert(right - x >= 68);
            x = right;
        }
    }
    // The controller reserved for community search and a query being
    // restored from a result must never be replaced by the global button.
    for (double w : {190.,200.,240.,376.,412.}) {
        for (double h : {32.,44.,96.}) {
            for (int flags = 0; flags < 8; ++flags) {
                auto mode = RFCoverBarMode(w,h,flags & 1,flags & 2,flags & 4);
                bool fits = w >= 200 && h >= 44;
                assert((mode == RFBarRedditSearch) == (fits && flags == 0));
                assert((mode == RFBarCommunity) == (fits && (flags & 3) == 1));
            }
        }
    }
    puts("Passed 1025 four-tab widths, 20 listing routes and 120 cover search states");
}

#ifdef __OBJC__
static void testNewsRefresh() {
    @autoreleasepool {
        NSDictionary *initial = @{@"limit": @25, @"raw_json": @1};
        NSDictionary *first = RFHomeListingParameters(RFHomeNews, true, initial);
        NSDictionary *pull = RFHomeListingParameters(RFHomeNews, true, initial);
        assert(first[@"_"] && pull[@"_"] && ![first[@"_"] isEqual:pull[@"_"]]);
        assert(!initial[@"_"] && [pull[@"limit"] isEqual:@25] && [pull[@"raw_json"] isEqual:@1]);
        NSDictionary *empty = RFHomeListingParameters(RFHomeNews, true, nil);
        assert(empty[@"_"]);
        NSDictionary *next = @{@"after": @"t3_next"};
        assert(RFHomeListingParameters(RFHomeNews, false, next) == next);
        for (auto tab : {RFHomeFollowing, RFHomeForYou, RFHomePopular, RFHomeLatest})
            assert(RFHomeListingParameters(tab, true, initial) == initial);
        puts("Passed fresh News requests, original parameters, pagination and isolated feeds");
    }
}
#endif

int main() {
    testHome();
    testHomeDrawer();
#ifdef __OBJC__
    testNewsRefresh();
#endif
    unsigned communityCases = 0;
    for (int width = 224; width <= 1200; ++width) {
        for (int flags = 0; flags < 8; ++flags) {
            for (int lines : {0,1,3,18}) {
                auto g = RFCommunityMetrics(width,lines*17,flags&1,flags&2,flags&4);
                assert(g.titleX >= g.pad + g.icon && g.titleWidth >= 75);
                assert(g.titleX + g.titleWidth <= g.joinX && g.joinX + g.joinWidth <= width - g.pad);
                assert(g.linksY >= g.aboutY + lines*17 && g.chipsY >= g.linksY + 44);
                assert(g.height >= g.chipsY + 48);
                ++communityCases;
            }
            auto d = RFComposeMetrics(width,312,flags+1);
            assert(d.left >= 8 && d.left + d.width <= width - 8);
            assert(d.button >= 44 && d.content >= d.width - .01);
            assert(d.bottom + 48 == 304);
        }
    }
    printf("Passed %u community layouts and 7816 composer layouts\n",communityCases);

    for (int w=210; w<=1200; ++w) {
        auto r = RFReplyLayoutForWidth(w);
        assert(r.width <= w - 16 && r.width <= 254);
        assert(r.up >= 44 && r.more >= 44 && r.reply >= 44 && r.down >= 44);
        assert(r.more + r.reply + r.up + r.down == r.width);
    }
    puts("Passed 991 reply widths");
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
