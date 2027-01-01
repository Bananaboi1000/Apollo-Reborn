#pragma once

// Points in the local feed column, with any pane and sidebar already excluded.
struct RFCommunityGeometry {
    double pad, banner, icon, titleX, titleWidth, joinX, joinWidth, aboutY, linksY, chipsY, height;
};
static inline RFCommunityGeometry RFCommunityMetrics(double width, double textHeight,
                                                      bool banner, bool icon, bool join) {
    RFCommunityGeometry g = {};
    g.pad = width < 288 ? 12 : 16;
    g.banner = !banner ? 0 : (width < 320 ? 74 : (width > 530 ? 118 : 84));
    g.icon = !icon ? 0 : (width < 300 ? 38 : 48);
    g.titleX = g.pad + (icon ? g.icon + 9 : 0);
    g.joinWidth = !join ? 0 : (width < 300 ? 61 : 72);
    g.joinX = width - g.pad - g.joinWidth;
    g.titleWidth = g.joinX - g.titleX - (join ? 7 : 0);
    g.aboutY = g.banner + 76;
    g.linksY = g.aboutY + textHeight;
    g.chipsY = g.linksY + 44;
    g.height = g.chipsY + 52;
    return g;
}
struct RFComposeGeometry {
    double left, width, button, content, bottom;
};
static inline RFComposeGeometry RFComposeMetrics(double width, double bottom, int actions) {
    const double pad = width < 300 ? 8 : 16;
    double span = width - 2*pad;
    if (span > 500) span = 500;
    double each = span / (actions > 0 ? actions : 1);
    if (each < 44) each = 44;
    if (each > 72) each = 72;
    if (actions > 0 && actions * each < span) span = actions * each;
    return {(width - span)/2, span, each, actions * each, bottom - 56};
}
