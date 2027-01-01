#pragma once
#include <math.h>

enum RFHomeTab {
    RFHomeForYou, RFHomeFollowing, RFHomeNews, RFHomePopular, RFHomeTabCount
};

enum RFBarMode { RFBarNative, RFBarRedditSearch, RFBarCommunity };

static inline RFBarMode RFCoverBarMode(double width, double height, bool community,
                                      bool active, bool hasQuery) {
    if (width < 200 || height < 44 || active) return RFBarNative;
    if (community) return RFBarCommunity;
    return hasQuery ? RFBarNative : RFBarRedditSearch;
}

// Following means the ordinary Home listing. For You is still owned by
// Apollo's per-account preference and is selected only after sign-in.
static inline RFHomeTab RFSelectedHomeTab(RFHomeTab listing, bool forYou) {
    if (listing == RFHomeNews || listing == RFHomePopular) return listing;
    return forYou ? RFHomeForYou : RFHomeFollowing;
}

// Called for Home listings only. The same path serves refresh and pagination.
static inline const char *RFHomeListingPath(RFHomeTab listing, bool style, bool forYouCursor) {
    if (!style || forYouCursor) return nullptr;
    if (listing == RFHomeNews) return "r/news+worldnews+science+technology/hot.json";
    if (listing == RFHomePopular) return "r/popular/hot.json";
    return nullptr;
}

// Use shared edges so rounding cannot overlap adjacent buttons. In narrow
// columns give Following a little of the shorter News label's spare room.
static inline double RFHomeTabEdge(double width, int edge) {
    const double step = fmin(148, width / RFHomeTabCount);
    double x = (width - step * RFHomeTabCount) / 2 + edge * step;
    if (edge == RFHomeNews) x += fmax(0, fmin(8, fmin(step - 44, 76 - step)));
    return floor(x);
}
