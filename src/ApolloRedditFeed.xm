// Reddit-style posts, scoped to Apollo's two feed cell types. The feed's
// Texture nodes continue to own text, media, swipes, navigation and voting.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "ApolloClasses.h"
#import "ApolloCommon.h"
#import "ApolloSwiftRuntime.h"
#import "ApolloNativeActionMenus.h"
#import "ApolloTextureDecls.h"
#import "ApolloRedditFeed.h"
#import "ApolloFeedPillLayout.h"
#include <atomic>

static NSString *const RFDefaultsKey = @"ApolloReborn.RedditFeedCards";
static char RFMeasureKey, RFChromeKey, RFFeedTableKey;
static std::atomic<bool> RFEnabled;

BOOL ApolloRedditFeedEnabled(void) {
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        id saved = [NSUserDefaults.standardUserDefaults objectForKey:RFDefaultsKey];
        RFEnabled.store(!saved || [saved boolValue]);
    });
    return RFEnabled.load();
}

void ApolloRedditFeedSetEnabled(BOOL enabled) {
    if (ApolloRedditFeedEnabled() == enabled) return;
    RFEnabled.store(enabled);
    if (!enabled) RFExitAlternateHomeFeed();
    [NSUserDefaults.standardUserDefaults setBool:enabled forKey:RFDefaultsKey];
    [NSNotificationCenter.defaultCenter postNotificationName:@"com.christianselig.PostCellAppearanceUpdated"
                                                     object:nil];
}

// Only the per-pass layout specs are edited on Texture's measurement queue.
// No screen geometry or views are touched here. ApolloMediaHinge supplies
// the column width, including for Focused mode on a folded/unfolded Duo.
@interface RFMeasurement : NSObject
@property (nonatomic) CGFloat width, top, bottom;
@property (nonatomic) BOOL upper, large, insetMedia;
@end
@implementation RFMeasurement
@end

static BOOL RFContains(id spec, id target) {
    if (!target) return NO;
    if (spec == target) return YES;
    if (![spec isKindOfClass:ApolloClassASLayoutSpec]) return NO;
    for (id child in [(ASLayoutSpec *)spec children]) {
        if (RFContains(child, target)) return YES;
    }
    return NO;
}

static BOOL RFInsetMedia(id spec, id media, CGFloat margin) {
    if (!media || ![spec isKindOfClass:ApolloClassASLayoutSpec]) return NO;
    if ([spec isKindOfClass:ApolloClassASInsetLayoutSpec]) {
        UIEdgeInsets insets = [(ASInsetLayoutSpec *)spec insets];
        margin -= MIN(insets.left, insets.right);
    }
    NSArray *children = [(ASLayoutSpec *)spec children];
    NSUInteger index = [children indexOfObjectIdenticalTo:media];
    if (children.count && index != NSNotFound) {
        if (margin > 0) {
            NSMutableArray *copy = [children mutableCopy];
            copy[index] = [ApolloClassASInsetLayoutSpec
                insetLayoutSpecWithInsets:UIEdgeInsetsMake(0, margin, 0, margin) child:media];
            [(ASLayoutSpec *)spec setChildren:copy];
        }
        return YES;
    }
    for (id child in children) if (RFInsetMedia(child, media, margin)) return YES;
    return NO;
}

static id RFMeasure(id cell, id spec, CGFloat width, BOOL large) {
    if (!ApolloRedditFeedEnabled() || !spec || !ApolloClassASInsetLayoutSpec ||
        !isfinite(width) || width < 160 || width > 4096 || !ApolloObjectIvar(cell, "link")) {
        objc_setAssociatedObject(cell, &RFMeasureKey, nil, OBJC_ASSOCIATION_RETAIN);
        return spec;
    }
    id info = ApolloObjectIvar(cell, "postInfoNode");
    // A hidden or de-duplicated post has an empty layout. Never pad one.
    if (!RFContains(spec, info)) {
        objc_setAssociatedObject(cell, &RFMeasureKey, nil, OBJC_ASSOCIATION_RETAIN);
        return spec;
    }
    RFMeasurement *m = [RFMeasurement new];
    m.width = width;
    m.large = large;
    m.upper = RFContains(spec, ApolloObjectIvar(cell, "upperSubredditNode"));
    m.top = m.upper ? 4 : 32;
    ApolloFeedPills pills = ApolloFeedPillLayout(width, 0, 0);
    // Large cards already have a dedicated stats row. Compact cards put
    // those stats by the thumbnail, so give them a separate full-width row.
    m.bottom = pills.height - (large ? 32 : 0);
    if (large) m.insetMedia = RFInsetMedia(spec, ApolloObjectIvar(cell, "richMediaNode"), pills.margin);
    objc_setAssociatedObject(cell, &RFMeasureKey, m, OBJC_ASSOCIATION_RETAIN);
    id table = ApolloSendObject(cell, @selector(owningNode));
    if (table && !objc_getAssociatedObject(table, &RFFeedTableKey))
        objc_setAssociatedObject(table, &RFFeedTableKey, @YES, OBJC_ASSOCIATION_RETAIN);
    return [ApolloClassASInsetLayoutSpec
        insetLayoutSpecWithInsets:UIEdgeInsetsMake(m.top, 0, m.bottom, 0) child:spec];
}

// Preserve the native representation of hidden scores, and prefer Apollo's
// count when the model doesn't publish one. Some builds use ASTextNode2.
static NSString *RFNodeText(id node, NSUInteger depth) {
    if (!node || !depth) return nil;
    id text = ApolloSendObject(node, @selector(attributedText));
    if ([text isKindOfClass:NSAttributedString.class] && [text length]) return [text string];
    id title = ApolloSendObject(node, @selector(titleNode));
    if (title && title != node) {
        NSString *value = RFNodeText(title, depth - 1);
        if (value.length) return value;
    }
    for (id child in ApolloSendObject(node, @selector(subnodes))) {
        NSString *value = RFNodeText(child, depth - 1);
        if (value.length) return value;
    }
    return nil;
}

static NSNumber *RFNumber(id link, NSString *key) {
    if (![link respondsToSelector:NSSelectorFromString(key)]) return nil;
    id number = [link valueForKey:key];
    return [number isKindOfClass:NSNumber.class] ? number : nil;
}

static NSString *RFCount(id link, id info, BOOL score) {
    id node = ApolloObjectIvar(info, score ? "pointsButtonNode" : "commentsInfoNode");
    NSString *display = [RFNodeText(node, 5) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    if (score && ([RFNumber(link, @"isScoreHidden") boolValue] || [RFNumber(link, @"scoreHidden") boolValue] || [RFNumber(link, @"hideScore") boolValue] ||
                  (display.length && [display rangeOfCharacterFromSet:NSCharacterSet.decimalDigitCharacterSet].location == NSNotFound)))
        return @"Vote";
    NSNumber *count = score ? RFNumber(link, @"score") : (RFNumber(link, @"commentCount") ?:
        RFNumber(link, @"numberOfComments") ?: RFNumber(link, @"numComments") ?: RFNumber(link, @"totalComments"));
    if (count) {
        double value = count.doubleValue;
        if (fabs(value) >= 1000000) return [NSString stringWithFormat:@"%.1fM", value / 1000000];
        if (fabs(value) >= 10000) return [NSString stringWithFormat:@"%.1fK", value / 1000];
        return [NSNumberFormatter localizedStringFromNumber:count numberStyle:NSNumberFormatterDecimalStyle];
    }
    return display.length ? display : (score ? @"Vote" : @"");
}

static NSString *RFAge(id link, id info) {
    id date = ApolloSendObject(link, @selector(createdUTC));
    if (![date isKindOfClass:NSDate.class]) return RFNodeText(ApolloObjectIvar(info, "ageButtonNode"), 4);
    NSInteger s = MAX(0, (NSInteger)-[(NSDate *)date timeIntervalSinceNow]);
    NSInteger unit = s < 60 ? 1 : s < 3600 ? 60 : s < 86400 ? 3600 : s < 604800 ? 86400 :
                     s < 2592000 ? 604800 : s < 31536000 ? 2592000 : 31536000;
    NSString *suffix = unit == 1 ? @"s" : unit == 60 ? @"m" : unit == 3600 ? @"h" :
                       unit == 86400 ? @"d" : unit == 604800 ? @"w" : unit == 2592000 ? @"mo" : @"y";
    return [NSString stringWithFormat:@"%ld%@", (long)(s / unit), suffix];
}

static CALayer *RFLayer(id node, UIView *host) {
    if (![node respondsToSelector:@selector(isNodeLoaded)] || ![(ASDisplayNode *)node isNodeLoaded]) return nil;
    CALayer *layer = ApolloSendObject(node, @selector(layer));
    if (!layer || CGRectIsEmpty(layer.bounds)) return nil;
    for (CALayer *p = layer.superlayer; p; p = p.superlayer) if (p == host.layer) return layer;
    return nil;
}

static CGRect RFFrame(CALayer *layer, UIView *host) {
    return layer ? [layer convertRect:layer.bounds toLayer:host.layer] : CGRectNull;
}

static BOOL RFTap(id node) {
    SEL tap = @selector(sendActionsForControlEvents:withEvent:);
    if (![node respondsToSelector:tap]) return NO;
    ((void (*)(id, SEL, NSUInteger, id))objc_msgSend)(node, tap, (NSUInteger)(1 << 4), nil);
    return YES;
}

typedef NS_ENUM(NSInteger, RFAction) { RFUp, RFDown, RFComments, RFCrosspost, RFShare, RFMore };

// Menu kinds from ApolloNativeActionMetadata. Use the live post controller's
// allowed actions. Crosspost must open its composer, never auto-submit.
static void RFPerform(id cell, UIView *source, RFAction action) {
    UIView *host = ApolloNodeView(cell);
    if (!source.window || ![source isDescendantOfView:host]) return;
    if (action == RFComments) {
        ApolloRedditFeedOpenDiscussion(cell, host);
        return;
    }
    id options = ApolloObjectIvar(cell, "optionButtonsNode");
    if (action == RFUp || action == RFDown) {
        id button = ApolloObjectIvar(options, action == RFUp ? "upvoteButton" : "downvoteButton")
            ?: ApolloObjectIvar(cell, action == RFUp ? "upvoteButtonNode" : "downvoteButtonNode");
        if (RFTap(button)) return;
    }
    SEL show = @selector(moreOptionsButtonTappedWithSender:);
    if (![cell respondsToSelector:show]) return;
    id info = ApolloObjectIvar(cell, "postInfoNode");
    id sender = ApolloObjectIvar(options, "moreOptionsButton") ?: ApolloObjectIvar(cell, "moreOptionsButtonNode")
        ?: ApolloObjectIvar(info, "pointsButtonNode") ?: cell;
    dispatch_block_t open = ^{
        ((void (*)(id, SEL, id))objc_msgSend)(cell, show, sender);
    };
    if (action == RFMore) {
        ApolloNativeActionMenuPresentFromPoint(source, CGPointMake(CGRectGetMidX(source.bounds),
            CGRectGetMidY(source.bounds)), cell, open);
        return;
    }
    id menu = ApolloNativeActionMenuCaptureController(source, open);
    if (!menu) return; // Apollo may have presented its own sheet asynchronously.
    uint16_t kind = action == RFCrosspost ? 1 : action == RFShare ? 15 :
        action == RFUp ? (ApolloNativeActionMenuHasAction(menu, 4) ? 4 : 3) :
                         (ApolloNativeActionMenuHasAction(menu, 6) ? 6 : 5);
    if (action == RFShare && !ApolloNativeActionMenuHasAction(menu, kind)) kind = 207;
    if (ApolloNativeActionMenuHasAction(menu, kind)) {
        ApolloNativeActionMenuInvokeAction(menu, kind);
    } else {
        // Archived posts or communities can disallow specific actions.
        // Offer the real choices, never invent a local vote or post.
        open();
    }
}

// Thin outline glyphs on a 24-point grid, drawn once and tinted by state.
static UIImage *RFIcon(RFAction action, BOOL filled) {
    static UIImage *images[8];
    NSInteger key = filled && (action == RFUp || action == RFDown) ? 6 + action : action;
    if (images[key]) return images[key];
    UIGraphicsImageRenderer *r = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(18, 18)];
    UIImage *image = [r imageWithActions:^(UIGraphicsImageRendererContext *ctx) {
        CGContextRef c = ctx.CGContext;
        CGContextScaleCTM(c, .75, .75);
        CGContextSetLineJoin(c, kCGLineJoinRound);
        CGContextSetLineCap(c, kCGLineCapRound);
        CGContextSetLineWidth(c, 2);
        CGContextSetStrokeColorWithColor(c, UIColor.blackColor.CGColor);
        CGContextSetFillColorWithColor(c, UIColor.blackColor.CGColor);
        if (action == RFUp || action == RFDown) {
            if (action == RFDown) {
                CGContextTranslateCTM(c, 24, 24);
                CGContextRotateCTM(c, M_PI);
            }
            CGPoint arrow[] = {{2,12},{12,2},{22,12},{16,12},{16,20},{14,22},{10,22},{8,20},{8,12}};
            CGContextAddLines(c, arrow, sizeof(arrow)/sizeof(arrow[0]));
            CGContextClosePath(c);
        } else if (action == RFComments) {
            CGContextMoveToPoint(c, 2, 22);
            CGContextAddLineToPoint(c, 5, 18);
            CGContextAddCurveToPoint(c, -1, 11, 4, 2, 12, 2);
            CGContextAddCurveToPoint(c, 25, 2, 26, 22, 12, 22);
            CGContextClosePath(c);
        } else if (action == RFCrosspost) {
            for (int i = 0; i < 2; i++) {
                CGContextMoveToPoint(c, 20, 12);
                CGContextAddQuadCurveToPoint(c, 20, 5, 12, 5);
                CGContextAddLineToPoint(c, 8, 5);
                CGContextMoveToPoint(c, 11, 2);
                CGContextAddLineToPoint(c, 8, 5);
                CGContextAddLineToPoint(c, 11, 8);
                CGContextTranslateCTM(c, 24, 24);
                CGContextRotateCTM(c, M_PI);
            }
        } else if (action == RFShare) {
            CGContextMoveToPoint(c, 2, 21);
            CGContextAddQuadCurveToPoint(c, 3, 9, 13, 8);
            CGContextAddLineToPoint(c, 13, 3);
            CGContextAddLineToPoint(c, 22, 11);
            CGContextAddLineToPoint(c, 13, 20);
            CGContextAddLineToPoint(c, 13, 15);
            CGContextAddQuadCurveToPoint(c, 7, 15, 2, 21);
            CGContextClosePath(c);
        } else {
            for (int i = 0; i < 3; i++) CGContextFillEllipseInRect(c, CGRectMake(2 + i*8, 10, 4, 4));
            return;
        }
        CGContextDrawPath(c, filled ? kCGPathFillStroke : kCGPathStroke);
    }];
    images[key] = [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
    return images[key];
}

UIColor *ApolloRedditFeedInk(void) {
    static UIColor *ink;
    static dispatch_once_t once;
    dispatch_once(&once, ^{
        ink = [UIColor colorWithDynamicProvider:^UIColor *(UITraitCollection *traits) {
            return traits.userInterfaceStyle == UIUserInterfaceStyleDark ? UIColor.whiteColor :
                [UIColor colorWithRed:.09 green:.105 blue:.11 alpha:1];
        }];
    });
    return ink;
}

@interface RFButton : UIButton
@property (nonatomic, strong) UIImageView *glyph;
@property (nonatomic, strong) UILabel *count;
@end
@implementation RFButton
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _glyph = [UIImageView new];
        _count = [UILabel new];
        _count.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        _count.adjustsFontSizeToFitWidth = YES;
        _count.minimumScaleFactor = .68;
        _count.textAlignment = NSTextAlignmentCenter;
        self.isAccessibilityElement = YES;
        [self addSubview:_glyph];
        [self addSubview:_count];
    }
    return self;
}
- (void)setHighlighted:(BOOL)highlighted {
    [super setHighlighted:highlighted];
    self.alpha = highlighted ? .46 : 1;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = self.bounds.size.width, y = CGRectGetMidY(self.bounds);
    CGFloat n = MIN(MAX(0, w - 31), ceil(self.count.intrinsicContentSize.width));
    if (n < 0) n = 0;
    CGFloat x = floor((w - 18 - (n ? 5 + n : 0)) / 2);
    self.glyph.frame = CGRectMake(x, y - 9, 18, 18);
    self.count.frame = CGRectMake(x + 23, y - 10, n, 20);
}
@end

@interface RFActions : UIView
@property (nonatomic, strong) NSArray<RFButton *> *buttons;
@property (nonatomic, strong) NSArray<UIView *> *outlines;
@property (nonatomic, strong) UIView *split;
@end
@implementation RFActions
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        NSMutableArray *outlines = [NSMutableArray array];
        for (NSUInteger i = 0; i < 4; ++i) {
            UIView *v = [UIView new];
            v.userInteractionEnabled = NO;
            v.layer.cornerRadius = 16;
            v.layer.borderWidth = 1;
            [self addSubview:v];
            [outlines addObject:v];
        }
        _outlines = outlines;
        _split = [UIView new];
        _split.userInteractionEnabled = NO;
        [self addSubview:_split];
        NSMutableArray *buttons = [NSMutableArray array];
        for (NSString *name in @[@"Upvote", @"Downvote", @"Comments", @"Crosspost", @"Share"]) {
            RFButton *b = [RFButton new];
            b.tag = buttons.count;
            b.accessibilityLabel = name;
            b.glyph.image = RFIcon((RFAction)b.tag, NO);
            [self addSubview:b];
            [buttons addObject:b];
        }
        _buttons = buttons;
    }
    return self;
}

- (void)showScore:(NSString *)score comments:(NSString *)comments vote:(NSInteger)vote {
    self.buttons[RFUp].count.text = score;
    self.buttons[RFUp].accessibilityValue = score;
    self.buttons[RFComments].count.text = comments;
    self.buttons[RFComments].accessibilityValue = comments;
    for (RFButton *b in self.buttons) {
        BOOL selected = (b.tag == RFUp && vote == 0) || (b.tag == RFDown && vote == 1);
        b.selected = selected;
        b.glyph.image = RFIcon((RFAction)b.tag, selected);
        UIColor *ink = selected ? (b.tag == RFUp ? UIColor.systemOrangeColor : UIColor.systemIndigoColor) : ApolloRedditFeedInk();
        b.glyph.tintColor = ink;
        b.count.textColor = ink;
        [b setNeedsLayout];
    }
    [self setNeedsLayout];
}

- (void)layoutSubviews {
    [super layoutSubviews];
    ApolloFeedPills p = ApolloFeedPillLayout(self.bounds.size.width,
        self.buttons[RFUp].count.intrinsicContentSize.width,
        self.buttons[RFComments].count.intrinsicContentSize.width);
    CGFloat y = p.twoRows ? 44 : 0;
    self.buttons[RFUp].frame = CGRectMake(p.margin, 0, p.up, 44);
    self.buttons[RFDown].frame = CGRectMake(p.margin + p.up, 0, p.down, 44);
    self.buttons[RFComments].frame = CGRectMake(p.margin + p.up + p.down + p.gap, 0, p.comments, 44);
    self.buttons[RFCrosspost].frame = CGRectMake(p.crosspostX, y, p.action, 44);
    self.buttons[RFShare].frame = CGRectMake(p.shareX, y, p.action, 44);
    CGRect votes = CGRectUnion(self.buttons[RFUp].frame, self.buttons[RFDown].frame);
    UIColor *line = [UIColor colorWithWhite:self.traitCollection.userInterfaceStyle == UIUserInterfaceStyleDark
        ? .29 : .89 alpha:1];
    self.split.frame = CGRectMake(p.margin + p.up, 14, 1, 16);
    self.split.backgroundColor = line;
    for (NSUInteger i = 0; i < 4; ++i) {
        CGRect frame = i ? self.buttons[i + 1].frame : votes;
        UIView *outline = self.outlines[i];
        outline.frame = CGRectInset(frame, i >= 2 ? 2 : 0, 6);
        outline.layer.borderColor = line.CGColor;
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    [self setNeedsLayout];
}
@end

// These views are siblings of the original card content. They cover only the
// metadata strips. The image, text, polls and inline video stay fully native.
@interface RFHeader : UIView
@property (nonatomic, strong) UIButton *community, *more;
@property (nonatomic, strong) UIImageView *avatar;
@property (nonatomic, strong) UILabel *name, *age;
@end
@implementation RFHeader
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _community = [UIButton buttonWithType:UIButtonTypeCustom];
        _community.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        [self addSubview:_community];
        _avatar = [UIImageView new];
        _avatar.contentMode = UIViewContentModeScaleAspectFill;
        _avatar.clipsToBounds = YES;
        _avatar.layer.cornerRadius = 11;
        _avatar.tintColor = UIColor.secondaryLabelColor;
        [_community addSubview:_avatar];
        _name = [UILabel new];
        _name.font = [UIFont systemFontOfSize:13 weight:UIFontWeightSemibold];
        _name.textColor = ApolloRedditFeedInk();
        [_community addSubview:_name];
        _age = [UILabel new];
        _age.font = [UIFont systemFontOfSize:13];
        _age.textColor = UIColor.secondaryLabelColor;
        [self addSubview:_age];
        _more = [UIButton buttonWithType:UIButtonTypeSystem];
        _more.tag = RFMore;
        _more.accessibilityLabel = @"More options";
        [_more setImage:RFIcon(RFMore, NO) forState:UIControlStateNormal];
        _more.tintColor = ApolloRedditFeedInk();
        [self addSubview:_more];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat width = self.bounds.size.width, height = self.bounds.size.height;
    CGFloat inset = ApolloFeedPillLayout(width, 0, 0).margin;
    CGFloat right = width - inset + 11;
    self.more.frame = CGRectMake(right - 44, 0, 44, height);
    CGFloat area = CGRectGetMinX(self.more.frame) - inset - 29;
    CGFloat age = MIN(MAX(0, area - 56), MAX(0, ceil(self.age.intrinsicContentSize.width)));
    CGFloat name = MAX(0, MIN(area - age, ceil(self.name.intrinsicContentSize.width)));
    self.community.frame = CGRectMake(inset, 0, 29 + name, height);
    self.avatar.frame = CGRectMake(0, floor(height / 2) - 11, 22, 22);
    self.name.frame = CGRectMake(29, 0, name, height);
    self.age.frame = CGRectMake(CGRectGetMaxX(self.community.frame), 0, age, height);
}
@end

BOOL ApolloRedditFeedOwnsTouch(UIView *view) {
    for (UIView *v = view; v && ![v isKindOfClass:UITableViewCell.class]; v = v.superview)
        if ([v isKindOfClass:RFActions.class] || [v isKindOfClass:RFHeader.class] || objc_getAssociatedObject(v, &RFChromeKey)) return YES;
    return NO;
}

@interface RFCard : NSObject
@property (nonatomic, weak) id cell;
@property (nonatomic, strong) RFHeader *header;
@property (nonatomic, strong) RFActions *actions;
@property (nonatomic, strong) NSMapTable<CALayer *, NSNumber *> *opacities;
@property (nonatomic, weak) CALayer *media;
@property (nonatomic) CGFloat oldRadius;
@property (nonatomic) BOOL oldMask;
@property (nonatomic) NSUInteger voteGeneration;
@end

@implementation RFCard
- (instancetype)init {
    if ((self = [super init])) {
        _opacities = [NSMapTable weakToStrongObjectsMapTable];
        _actions = [RFActions new];
        _header = [RFHeader new];
        [_header.more addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        for (UIButton *button in _actions.buttons)
            [button addTarget:self action:@selector(tapped:) forControlEvents:UIControlEventTouchUpInside];
        [_header.community addTarget:self action:@selector(visitCommunity)
                    forControlEvents:UIControlEventTouchUpInside];
    }
    return self;
}

- (void)visitCommunity {
    id cell = self.cell;
    if (!cell || !self.header.window) return;
    id info = ApolloObjectIvar(cell,"postInfoNode");
    if ([self.header.name.text hasPrefix:@"u/"] && RFTap(ApolloObjectIvar(info,"authorButtonNode"))) return;
    if (!RFTap(ApolloObjectIvar(cell, "upperSubredditNode")))
        RFTap(ApolloObjectIvar(ApolloObjectIvar(cell, "postInfoNode"), "subredditButtonNode"));
}

- (void)refresh {
    id cell = self.cell, link = ApolloObjectIvar(cell, "link");
    id info = ApolloObjectIvar(cell, "postInfoNode");
    if (!link || !info) return;
    NSString *community = ApolloSendObject(link, @selector(subreddit));
    if (![community isKindOfClass:NSString.class]) community = nil;
    NSString *name = community.length ? community : @"Reddit";
    if (community.length && ![community hasPrefix:@"r/"] && ![community hasPrefix:@"u/"])
        name = [@"r/" stringByAppendingString:community];
    BOOL single = ApolloReadBoolIvar(cell,"inSpecificSubreddit",NO) && !ApolloReadBoolIvar(info,"censorUsername",NO);
    NSString *author = single ? ApolloSendObject(link,@selector(author)) : nil;
    if (![author isKindOfClass:NSString.class]) author = nil;
    if (author.length) name = [author hasPrefix:@"u/"] ? author : [@"u/" stringByAppendingString:author];
    NSString *flair = ApolloSendObject(link,@selector(linkFlairText));
    if ([flair isKindOfClass:NSString.class]) RFRecordFlair(self.header,community,flair);
    self.header.name.text = name;
    self.header.community.accessibilityLabel = name;
    id icon = ApolloObjectIvar(cell, "upperSubredditIconNode");
    id image = ApolloSendObject(icon, @selector(image)) ?:
        ApolloSendObject(ApolloObjectIvar(info, "subredditIconNode"), @selector(image));
    if (author.length) image = nil; // Apollo has no author avatar on its feed nodes.
    self.header.avatar.image = [image isKindOfClass:UIImage.class] ? image :
        [UIImage systemImageNamed:author.length ? @"person.crop.circle.fill" : @"person.2.circle.fill"];
    NSString *age = RFAge(link, info);
    self.header.age.text = age.length ? [@"  ·  " stringByAppendingString:age] : nil;
    [self.header setNeedsLayout];
    NSNumber *status = RFNumber(link, @"voteStatus");
    [self.actions showScore:RFCount(link, info, YES) comments:RFCount(link, info, NO)
                       vote:status ? status.integerValue : 2];
}

- (void)tapped:(UIButton *)sender {
    id cell = self.cell;
    if (!cell || !ApolloRedditFeedEnabled()) return;
    RFPerform(cell, sender, (RFAction)sender.tag);
    if (sender.tag != RFUp && sender.tag != RFDown) return;
    // Read Apollo's optimistic state and its reconciliation. Never increment
    // locally, and never deliver a late response to another post.
    [self refresh];
    NSUInteger generation = ++self.voteGeneration;
    __weak RFCard *weakCard = self;
    __weak id original = ApolloObjectIvar(cell, "link");
    for (NSNumber *delay in @[@0.15, @0.8, @2.5]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW, (int64_t)(delay.doubleValue * NSEC_PER_SEC)),
                       dispatch_get_main_queue(), ^{
            RFCard *card = weakCard;
            if (card.voteGeneration == generation && original &&
                ApolloObjectIvar(card.cell, "link") == original && card.actions.window) [card refresh];
        });
    }
}

- (void)conceal:(CALayer *)layer {
    if (!layer) return;
    if (![self.opacities objectForKey:layer]) [self.opacities setObject:@(layer.opacity) forKey:layer];
    layer.opacity = 0;
}

- (void)roundMedia:(CALayer *)media {
    if (self.media != media) {
        self.media.cornerRadius = self.oldRadius;
        self.media.masksToBounds = self.oldMask;
        self.media = media;
        self.oldRadius = media.cornerRadius;
        self.oldMask = media.masksToBounds;
    }
    media.cornerRadius = 15;
    media.masksToBounds = YES;
}

- (void)detach {
    ++self.voteGeneration;
    for (CALayer *layer in self.opacities) layer.opacity = [self.opacities objectForKey:layer].floatValue;
    [self.opacities removeAllObjects];
    [self roundMedia:nil];
    [self.header removeFromSuperview];
    [self.actions removeFromSuperview];
}

- (void)placeInView:(UIView *)host measurement:(RFMeasurement *)m {
    id cell = self.cell;
    CALayer *upper = RFLayer(ApolloObjectIvar(cell, "upperSubredditNode"), host);
    CALayer *stats = RFLayer(ApolloObjectIvar(cell, "postInfoNode"), host);
    CALayer *media = RFLayer(ApolloObjectIvar(cell, "richMediaNode"), host);
    CGFloat width = MIN(m.width, CGRectGetWidth(host.bounds));
    CGFloat height = CGRectGetHeight(host.bounds);
    ApolloFeedPills pills = ApolloFeedPillLayout(width, 0, 0);
    CGFloat x = (CGRectGetWidth(host.bounds) - width) * .5;
    CGRect header = RFFrame(upper, host);
    CGRect info = RFFrame(stats, host);
    // Follow an off-centre Focused column from the real rendered row.
    if (x > 1 && !CGRectIsNull(info))
        x = MIN(2*x, MAX(0, CGRectGetMinX(info) - pills.margin));
    CGFloat mid = (m.upper && !CGRectIsNull(header)) ? CGRectGetMidY(header) : 19;
    CGFloat y = height - pills.height;
    if (m.large && !CGRectIsNull(info) && CGRectGetMidY(info) > height - m.bottom - 50)
        y = MIN(y, floor(CGRectGetMidY(info) - 18));
    if (media) y = MAX(y, CGRectGetMaxY(RFFrame(media, host)));
    if (width < 160 || y < mid + 15 || y + pills.height > height + .5) {
        [self detach];
        return;
    }
    [self conceal:upper];
    [self conceal:RFLayer(ApolloObjectIvar(cell, "upperSubredditIconNode"), host)];
    [self conceal:stats];
    [self conceal:RFLayer(ApolloObjectIvar(cell, "optionButtonsNode"), host)];
    if (!m.large) {
        [self conceal:RFLayer(ApolloObjectIvar(cell, "upvoteButtonNode"), host)];
        [self conceal:RFLayer(ApolloObjectIvar(cell, "downvoteButtonNode"), host)];
        [self conceal:RFLayer(ApolloObjectIvar(cell, "moreOptionsButtonNode"), host)];
    }
    [self roundMedia:m.insetMedia ? media : nil];
    self.header.frame = CGRectMake(x, MAX(0, floor(mid) - 16), width, 32);
    self.actions.frame = CGRectMake(x, y, width, pills.height);
    if (self.header.superview != host) [host addSubview:self.header];
    if (self.actions.superview != host) [host addSubview:self.actions];
    if (host.subviews.lastObject != self.actions) {
        [host bringSubviewToFront:self.header];
        [host bringSubviewToFront:self.actions];
    }
    [self refresh];
}
@end

static void RFPlace(id cell) {
    if (!NSThread.isMainThread || ![(ASDisplayNode *)cell isNodeLoaded]) return;
    RFMeasurement *m = objc_getAssociatedObject(cell, &RFMeasureKey);
    RFCard *card = objc_getAssociatedObject(cell, &RFChromeKey);
    UIView *host = ApolloNodeView(cell);
    if (!m || !host || !ApolloRedditFeedEnabled()) {
        [card detach];
        return;
    }
    if (!card) {
        card = [RFCard new];
        card.cell = cell;
        objc_setAssociatedObject(cell, &RFChromeKey, card, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [card placeInView:host measurement:m];
    [CATransaction commit];
}

static void RFIconArrived(id cell) {
    __weak id weakCell = cell;
    dispatch_async(dispatch_get_main_queue(), ^{
        RFCard *card = objc_getAssociatedObject(weakCell, &RFChromeKey);
        if (card.header.window) [card refresh];
    });
}

%hook _TtC6Apollo17LargePostCellNode
- (id)layoutSpecThatFits:(struct ApolloTextureSizeRange)range {
    return RFMeasure(self, %orig, range.max.width, YES);
}
- (void)layout {
    %orig;
    RFPlace(self);
}
- (void)didEnterVisibleState {
    %orig;
    RFPlace(self);
}
- (void)subredditIconAvailableWithNotification:(id)notification {
    %orig;
    RFIconArrived(self);
}
%end

%hook _TtC6Apollo19CompactPostCellNode
- (id)layoutSpecThatFits:(struct ApolloTextureSizeRange)range {
    return RFMeasure(self, %orig, range.max.width, NO);
}
- (void)layout {
    %orig;
    RFPlace(self);
}
- (void)didEnterVisibleState {
    %orig;
    RFPlace(self);
}
- (void)subredditIconAvailableWithNotification:(id)notification {
    %orig;
    RFIconArrived(self);
}
%end

// Only trim separators in tables measured as feeds. Respect the zero height
// returned for hidden posts and pinned community highlights.
%hook _TtC6Apollo22ThickSeparatorCellNode
- (id)calculateLayoutThatFits:(struct ApolloTextureSizeRange)range {
    id layout = %orig;
    if (!ApolloRedditFeedEnabled() || ![layout respondsToSelector:@selector(size)]) return layout;
    id table = ApolloSendObject(self, @selector(owningNode));
    if (!table || !objc_getAssociatedObject(table, &RFFeedTableKey)) return layout;
    CGSize size = ((CGSize (*)(id, SEL))objc_msgSend)(layout, @selector(size));
    SEL make = @selector(layoutWithLayoutElement:size:);
    if (size.height <= 1 || ![ApolloClassASLayout respondsToSelector:make]) return layout;
    return ((id (*)(id, SEL, id, CGSize))objc_msgSend)(ApolloClassASLayout, make, self,
        CGSizeMake(size.width, 1)) ?: layout;
}
%end

#include "ApolloRedditThread.inc"

%hook _TtC6Apollo23RichMediaHeaderCellNode
- (id)layoutSpecThatFits:(struct ApolloTextureSizeRange)range {
    return RFDiscussionLayout(self, %orig, range.max.width, YES);
}
- (void)layout {
    %orig;
    RFPlaceThread(self,YES);
}
- (void)didEnterVisibleState {
    %orig;
    RFPlaceThread(self,YES);
}
%end

%hook _TtC6Apollo22CommentsHeaderCellNode
- (id)layoutSpecThatFits:(struct ApolloTextureSizeRange)range {
    return RFDiscussionLayout(self, %orig, range.max.width, NO);
}
- (void)layout {
    %orig;
    RFPlaceThread(self,NO);
}
- (void)didEnterVisibleState {
    %orig;
    RFPlaceThread(self,NO);
}
%end

%hook _TtC6Apollo15CommentCellNode
- (id)layoutSpecThatFits:(struct ApolloTextureSizeRange)range {
    return RFCommentLayout(self, %orig, range.max.width);
}
- (void)layout {
    %orig;
    RFPlaceReplies(self);
}
- (void)didEnterVisibleState {
    %orig;
    RFPlaceReplies(self);
}
%end

%hook _TtC6Apollo22CommentsViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    RFRequestThread((UIViewController *)self,nil);
}
- (void)viewDidLayoutSubviews {
    %orig;
    RFRequestThread((UIViewController *)self,nil);
}
%end
