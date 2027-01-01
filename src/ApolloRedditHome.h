#pragma once
#include <math.h>
#include <stdbool.h>
#include <stddef.h>

typedef enum {
    RFHomeForYou, RFHomeFollowing, RFHomeNews, RFHomePopular, RFHomeTabCount,
    RFHomeLatest = RFHomeTabCount  // Drawer shortcut, no fifth tab.
} RFHomeTab;

typedef enum { RFBarNative, RFBarRedditSearch, RFBarCommunity } RFBarMode;

static inline RFBarMode RFCoverBarMode(double width, double height, bool community,
                                      bool active, bool hasQuery) {
    if (width < 200 || height < 44 || active) return RFBarNative;
    if (community) return RFBarCommunity;
    return hasQuery ? RFBarNative : RFBarRedditSearch;
}

// Following means the ordinary Home listing. For You is still owned by
// Apollo's per-account preference and is selected only after sign-in.
static inline RFHomeTab RFSelectedHomeTab(RFHomeTab listing, bool forYou) {
    if (listing == RFHomeLatest) return RFHomeFollowing;
    if (listing == RFHomeNews || listing == RFHomePopular) return listing;
    return forYou ? RFHomeForYou : RFHomeFollowing;
}

// Called for Home listings only. The same path serves refresh and pagination.
static inline const char *RFHomeListingPath(RFHomeTab listing, bool style, bool forYouCursor) {
    if (!style || forYouCursor) return NULL;
    if (listing == RFHomeNews) return "r/news+worldnews+science+technology/new.json";
    if (listing == RFHomePopular) return "r/popular/hot.json";
    if (listing == RFHomeLatest) return "new.json";
    return NULL;
}

#ifdef __OBJC__
#import <Foundation/Foundation.h>

// Give each first page of News a distinct request URL, including a pull
// dispatched off the main thread. Keep the same sort on every page, leave
// RDK's pagination alone, and never mutate the caller's parameter dictionary.
static inline id RFHomeListingParameters(RFHomeTab listing, bool firstPage, id parameters) {
    if (listing != RFHomeNews || !firstPage ||
        (parameters && ![parameters isKindOfClass:NSDictionary.class])) return parameters;
    NSMutableDictionary *fresh = [parameters mutableCopy] ?: [NSMutableDictionary dictionary];
    fresh[@"_"] = NSUUID.UUID.UUIDString;
    return fresh;
}
#endif

// Use shared edges so rounding cannot overlap adjacent buttons. In narrow
// columns give Following a little of the shorter News label's spare room.
static inline double RFHomeTabEdge(double width, int edge) {
    const double step = fmin(148, width / RFHomeTabCount);
    double x = (width - step * RFHomeTabCount) / 2 + edge * step;
    if (edge == RFHomeNews) x += fmax(0, fmin(8, fmin(step - 44, 76 - step)));
    return floor(x);
}
