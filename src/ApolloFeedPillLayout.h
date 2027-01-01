#pragma once
#include <math.h>

// In points, relative to the feed column, never the screen. The outlines
// are smaller than the hit regions. Reserve both trailing actions first.
typedef struct {
    double margin, gap, up, down, comments, crosspostX, shareX, action, height;
    bool twoRows;
} ApolloFeedPills;

static inline ApolloFeedPills ApolloFeedPillLayout(double width, double scoreWidth, double commentWidth) {
    const double margin = width >= 320 ? 16 : (width >= 260 ? 12 : 8);
    const double available = width - 2 * margin;
    const bool two = available < 5 * 44 + 3 * 4;
    const double gap = available < 280 ? 4 : 6;
    const double action = available < 280 ? 44 : 46;
    const double left = available - (two ? gap : (2 * action + 3 * gap));
    const double scoreExtra = fmin(58, fmax(0, scoreWidth - 4));
    const double commentExtra = fmin(60, fmax(0, commentWidth + 2));
    const double down = 44;
    const double factor = fmin(1, fmax(0, left - 132) / fmax(1, scoreExtra + commentExtra));
    const double up = 44 + floor(factor * scoreExtra);
    const double comments = 44 + floor(factor * commentExtra);
    const double shareX = width - margin - action;
    return (ApolloFeedPills){margin, gap, up, down, comments, shareX - action - gap, shareX, action,
                             two ? 88.0 : 44.0, two};
}

// The reply strip occupies the trailing part of its own content column.
struct RFReplyLayout {
    double width, more, reply, up, down;
};
static inline RFReplyLayout RFReplyLayoutForWidth(double column) {
    double width = fmin(254, column - 16);
    double reply = width >= 234 ? 84 : 44;
    return {width,44,reply,width-reply-88,44};
}
static inline bool RFUseNewsSource(bool news, bool style, bool forYouCursor) {
    return news && style && !forYouCursor;
}
