#pragma once
#include <math.h>

// All measurements use the visible column, after UIKit reserves any trailing rail.
typedef struct {
    double pad, avatar, textX, titleWidth, previewX, previewWidth, previewHeight;
    double titleY, summaryY, height, joinWidth;
} RFSearchLayout;

static inline RFSearchLayout RFSearchMetrics(double width, int person, int join, int art,
                                            double nameLine, double bodyHeight, double detailLine) {
    RFSearchLayout g = {};
    g.pad = width < 286 ? 10 : 14;
    double usable = width - g.pad * 2;
    if (person) {
        g.avatar = width < 280 ? 32 : 38;
        g.textX = g.pad + g.avatar + 8;
        g.joinWidth = join ? (width < 280 ? 56 : 65) : 0;
        g.titleWidth = width - g.textX - g.pad - (join ? g.joinWidth + 6 : 0);
        g.height = fmax(68, 20 + nameLine + detailLine * 2 + 4);
    } else {
        g.avatar = fmax(21, nameLine);
        g.titleY = 11 + g.avatar + 5;
        g.textX = g.pad;
        g.previewWidth = art ? fmin(112, fmax(52, floor(usable * 0.225))) : 0;
        g.previewX = width - g.pad - g.previewWidth;
        g.previewHeight = floor(g.previewWidth * 0.75);
        g.titleWidth = usable - (art ? (g.previewWidth + 9) : 0);
        g.summaryY = g.titleY + bodyHeight + 7;
        g.height = ceil(fmax(g.summaryY + detailLine, g.titleY + g.previewHeight) + 10);
    }
    return g;
}
