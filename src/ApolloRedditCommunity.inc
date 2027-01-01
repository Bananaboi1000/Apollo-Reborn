// Included inside the original subreddit header module. Reuse its own imagery,
// membership state, signed-in controller and data source, including the carousel.
#include "ApolloCommunityLayout.h"

static char RFPanelKey, RFTagListKey, RFTagOwnerKey;

NSString *RFCommunityName(UIViewController *owner) {
    if (!owner || ![owner isKindOfClass:ApolloClassPostsViewController] ||
        ApolloSpecialFeedSlugFromViewController(owner).length) return nil;
    return ApolloSubredditNameFromViewController(owner);
}

static BOOL RFUseCommunity(ApolloSubredditHeaderView *h, CGFloat width) {
    return ApolloRedditFeedEnabled() && width >= 224 && h.hostViewController &&
           h.subredditName.length && [h.hostViewController isKindOfClass:ApolloClassPostsViewController];
}

static UIFont *RFDescriptionFont(void) {
    return [[UIFontMetrics metricsForTextStyle:UIFontTextStyleBody]
        scaledFontForFont:[UIFont systemFontOfSize:14] maximumPointSize:22];
}
static RFCommunityGeometry RFMeasureCommunity(ApolloSubredditHeaderView *h, CGFloat width) {
    CGFloat pad = width < 288 ? 12 : 16;
    CGFloat height = 0;
    if (sSubredditShowDescription && h.aboutLabel.text.length) {
        UIFont *font = RFDescriptionFont();
        height = ceil([h.aboutLabel.text boundingRectWithSize:CGSizeMake(width - 2*pad,CGFLOAT_MAX)
            options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
            attributes:@{NSFontAttributeName:font} context:nil].size.height);
        if (!h.aboutExpanded) height = MIN(height,ceil(3*font.lineHeight));
        height += 3;
    }
    return RFCommunityMetrics(width,height,sSubredditShowBanner,sSubredditShowIcon,sSubredditShowJoinButton);
}
static CGFloat RFCommunityHeight(ApolloSubredditHeaderView *h, CGFloat width) {
    return RFMeasureCommunity(h,width).height;
}

@interface RFCommunityPanel : UIView
@property(nonatomic,weak) ApolloSubredditHeaderView *host;
@property(nonatomic,strong) UILabel *name, *members, *summary;
@property(nonatomic,strong) UIButton *join, *details, *flair, *sort;
@property(nonatomic,strong) UIScrollView *strip;
@property(nonatomic,strong) UIView *divider;
@property(nonatomic,copy) NSArray<NSString *> *displayed;
@property(nonatomic,copy) NSString *community;
- (void)refreshChips;
- (void)update:(ApolloSubredditHeaderView *)header metrics:(RFCommunityGeometry)g;
@end

static void RFUpdateMembership(ApolloSubredditHeaderView *h) {
    RFCommunityPanel *panel = objc_getAssociatedObject(h,&RFPanelKey);
    if (!panel) return;
    UIButton *join = panel.join;
    NSString *title = h.subscribeButton.currentTitle ?: (h.subscribed ? @"Joined" : @"Join");
    if (![join.currentTitle isEqualToString:title]) [join setTitle:title forState:UIControlStateNormal];
    join.enabled = h.subscribeButton.enabled;
    join.backgroundColor = h.subscribed ? UIColor.clearColor : UIColor.labelColor;
    join.layer.borderWidth = h.subscribed ? 1 : 0;
    join.layer.borderColor = UIColor.secondaryLabelColor.CGColor;
    [join setTitleColor:h.subscribed ? UIColor.secondaryLabelColor : UIColor.systemBackgroundColor forState:UIControlStateNormal];
    join.alpha = join.enabled ? 1 : .55;
}

// Keep only display strings from the currently attached feed. A new subreddit
// in the same Posts controller must not inherit its predecessor's categories.
void RFRecordFlair(UIView *view, NSString *community, NSString *flair) {
    if (!NSThread.isMainThread || !view.window || !community.length ||
        !flair.length || flair.length > 100 || [flair isEqualToString:@"All"]) return;
    UIResponder *responder = view;
    while (responder && ![responder isKindOfClass:UIViewController.class]) responder = responder.nextResponder;
    UIViewController *owner = (UIViewController *)responder;
    if (!owner || !ApolloSubredditNamesEqual(RFCommunityName(owner),community)) return;
    NSMutableArray *items = objc_getAssociatedObject(owner,&RFTagListKey);
    if (!ApolloSubredditNamesEqual(objc_getAssociatedObject(owner,&RFTagOwnerKey),community)) {
        items = [NSMutableArray new];
        objc_setAssociatedObject(owner,&RFTagOwnerKey,community,OBJC_ASSOCIATION_COPY_NONATOMIC);
        objc_setAssociatedObject(owner,&RFTagListKey,items,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (items.count >= 16 || [items containsObject:flair]) return;
    [items addObject:flair];
    ApolloSubredditHeaderView *host = objc_getAssociatedObject(owner,kApolloSubredditHeaderViewKey);
    if (host) [(RFCommunityPanel *)objc_getAssociatedObject(host,&RFPanelKey) refreshChips];
}

@implementation RFCommunityPanel
- (UIButton *)button:(NSString *)text action:(SEL)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = .76;
    if (text) [b setTitle:text forState:UIControlStateNormal];
    b.tintColor = UIColor.systemBlueColor;
    [b addTarget:self action:action forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b];
    return b;
}
- (instancetype)init {
    if ((self = [super initWithFrame:CGRectZero])) {
        self.backgroundColor = UIColor.systemBackgroundColor;
        _name = [UILabel new]; _members = [UILabel new]; _summary = [UILabel new];
        for (UILabel *label in @[_name,_members,_summary]) [self addSubview:label];
        _name.font = [UIFont systemFontOfSize:20 weight:UIFontWeightBold];
        _name.accessibilityTraits = UIAccessibilityTraitHeader;
        _name.adjustsFontSizeToFitWidth = YES;
        _name.minimumScaleFactor = .69;
        _members.font = [UIFont systemFontOfSize:13];
        _members.textColor = UIColor.secondaryLabelColor;
        _members.adjustsFontSizeToFitWidth = YES;
        _join = [self button:nil action:@selector(joinTapped)];
        _join.layer.cornerRadius = 17;
        _details = [self button:@"See more" action:@selector(seeMore)];
        _details.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        _flair = [self button:@"User flair" action:@selector(changeFlair)];
        _sort = [self button:nil action:@selector(sortPosts)];
        [_sort setImage:[UIImage systemImageNamed:@"slider.horizontal.3"] forState:UIControlStateNormal];
        _sort.tintColor = UIColor.secondaryLabelColor;
        _sort.accessibilityLabel = @"Sort posts";
        _divider = [UIView new];
        _divider.backgroundColor = UIColor.separatorColor;
        [self addSubview:_divider];
        _strip = [UIScrollView new];
        _strip.showsHorizontalScrollIndicator = NO;
        [self addSubview:_strip];
    }
    return self;
}
- (void)joinTapped { [self.host apollo_subscribeTapped]; }
- (void)changeFlair { [self.host apollo_userFlairTapped]; }
- (void)seeMore {
    ApolloSubredditHeaderView *h = self.host;
    BOOL truncated = self.summary.numberOfLines > 0 && self.summary.text.length &&
        ceil([self.summary.text boundingRectWithSize:CGSizeMake(CGRectGetWidth(self.summary.bounds),CGFLOAT_MAX)
        options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
        attributes:@{NSFontAttributeName:self.summary.font} context:nil].size.height) > ceil(3*self.summary.font.lineHeight);
    if (truncated || h.aboutExpanded) {
        h.aboutExpanded = !h.aboutExpanded;
        [h setNeedsLayout];
        if (h.heightInvalidationBlock) h.heightInvalidationBlock();
    } else if (!ApolloNativeActionMenuInvokePostsAction(h.hostViewController,self.details,36)) {
        [self sortOrMenu:@selector(moreOptionsBarButtonItemTappedWithSender:) source:self.details];
    }
}
- (void)sortOrMenu:(SEL)action source:(UIButton *)sender {
    UIViewController *vc = self.host.hostViewController;
    if ([vc respondsToSelector:action])
        ((void (*)(id,SEL,id))objc_msgSend)(vc,action,sender);
}
- (void)sortPosts {
    [self sortOrMenu:@selector(sortBarButtonItemTappedWithSender:) source:self.sort];
}
- (void)choose:(UIButton *)button {
    UIViewController *owner = self.host.hostViewController;
    if (!ApolloSubredditNamesEqual(RFCommunityName(owner),self.community)) return;
    if (button.tag == 0) {
        UITableView *table = ApolloSubredditFindTableView(owner);
        if (!table || !table.tableHeaderView) return;
        CGFloat y = CGRectGetHeight(table.tableHeaderView.bounds) - table.adjustedContentInset.top;
        CGFloat bottom = table.contentSize.height - CGRectGetHeight(table.bounds) + table.adjustedContentInset.bottom;
        [table setContentOffset:CGPointMake(table.contentOffset.x,MAX(-table.adjustedContentInset.top,MIN(y,bottom)))
                       animated:!UIAccessibilityIsReduceMotionEnabled()];
        return;
    }
    if (button.tag >= (NSInteger)self.displayed.count) return;
    NSString *tag = [self.displayed[button.tag] stringByReplacingOccurrencesOfString:@"\"" withString:@" "];
    RFCommunitySearch(owner,[NSString stringWithFormat:@"flair:\"%@\"",tag]);
}
- (void)refreshChips {
    UIViewController *owner = self.host.hostViewController;
    NSArray *tags = ApolloSubredditNamesEqual(objc_getAssociatedObject(owner,&RFTagOwnerKey),self.community) ?
        objc_getAssociatedObject(owner,&RFTagListKey) : nil;
    NSArray *choices = [@[@"All"] arrayByAddingObjectsFromArray:tags ?: @[]];
    if ([self.displayed isEqualToArray:choices]) return;
    self.displayed = choices;
    for (UIView *v in self.strip.subviews.copy) if ([v isKindOfClass:UIButton.class]) [v removeFromSuperview];
    CGFloat x = 4;
    NSInteger i = 0;
    for (NSString *name in choices) {
        UIButton *chip = [UIButton buttonWithType:UIButtonTypeSystem];
        chip.tag = i++;
        chip.titleLabel.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
        chip.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [chip setTitle:chip.tag ? name : @"✓  All" forState:UIControlStateNormal];
        [chip setTitleColor:UIColor.labelColor forState:UIControlStateNormal];
        chip.accessibilityLabel = chip.tag ? [@"Search this community for " stringByAppendingString:name] : @"Show all posts";
        if (!chip.tag) chip.accessibilityTraits |= UIAccessibilityTraitSelected;
        CGFloat w = MAX(60,MIN(200,ceil([chip sizeThatFits:CGSizeMake(400,44)].width)+24));
        chip.frame = CGRectMake(x,6,w,36);
        chip.layer.cornerRadius = 9;
        chip.backgroundColor = chip.tag ? UIColor.systemBackgroundColor : UIColor.secondarySystemFillColor;
        chip.layer.borderColor = UIColor.separatorColor.CGColor;
        chip.layer.borderWidth = 1;
        [chip addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
        [self.strip addSubview:chip];
        x += w+8;
    }
    self.strip.contentSize = CGSizeMake(x+8,48);
}
- (void)update:(ApolloSubredditHeaderView *)h metrics:(RFCommunityGeometry)g {
    self.host = h;
    if (![self.community isEqualToString:h.subredditName]) {
        self.community = h.subredditName;
        self.strip.contentOffset = CGPointZero;
    }
    CGFloat w = CGRectGetWidth(self.bounds), pad = g.pad, y = g.linksY-g.banner;
    self.name.text = [self.community hasPrefix:@"r/"] ? self.community : [@"r/" stringByAppendingString:self.community];
    self.members.text = h.memberCountText ?: h.communityTitle;
    self.name.frame = CGRectMake(g.titleX,self.members.text.length ? 11 : 22,g.titleWidth,26);
    self.members.frame = CGRectMake(g.titleX,38,g.titleWidth,21);
    self.join.hidden = !sSubredditShowJoinButton;
    self.join.frame = CGRectMake(g.joinX,21,g.joinWidth,34);
    RFUpdateMembership(h);
    self.summary.text = h.aboutLabel.text;
    self.summary.hidden = !sSubredditShowDescription || !self.summary.text.length;
    self.summary.font = RFDescriptionFont();
    self.summary.numberOfLines = h.aboutExpanded ? 0 : 3;
    self.summary.frame = CGRectMake(pad,76,w-2*pad,y-76);
    [self.details setTitle:h.aboutExpanded ? @"See less" : @"See more" forState:UIControlStateNormal];
    self.details.frame = CGRectMake(pad,y,88,44);
    self.flair.hidden = ![h apollo_userFlairButtonShown];
    self.flair.frame = CGRectMake(pad+92,y,88,44);
    self.divider.frame = CGRectMake(0,y+44,w,.5);
    self.sort.frame = CGRectMake(pad-8,y+46,44,44);
    self.strip.frame = CGRectMake(pad+36,y+44,w-pad-36,48);
    [self refreshChips];
}
@end

static void RFLayoutCommunity(ApolloSubredditHeaderView *h, BOOL enabled) {
    RFCommunityPanel *panel = objc_getAssociatedObject(h,&RFPanelKey);
    if (!enabled && !panel) return;
    for (UIView *v in @[h.displayNameLabel,h.nameLabel,h.subscribeButton,h.userFlairButton,
                         h.sidebarButton,h.aboutLabel,h.aboutToggleButton]) {
        v.hidden = enabled;
    }
    if (!enabled) {
        [panel removeFromSuperview];
        objc_setAssociatedObject(h,&RFPanelKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        return;
    }
    if (!panel) {
        panel = [RFCommunityPanel new];
        objc_setAssociatedObject(h,&RFPanelKey,panel,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        [h addSubview:panel];
        [h bringSubviewToFront:h.iconImageView];
    }
    CGFloat w = CGRectGetWidth(h.bounds);
    RFCommunityGeometry g = RFMeasureCommunity(h,w);
    h.bannerImageView.hidden = !sSubredditShowBanner;
    h.bannerImageView.alpha = 1;
    h.bannerImageView.frame = CGRectMake(0,0,w,g.banner);
    h.iconImageView.hidden = !sSubredditShowIcon;
    h.iconImageView.frame = CGRectMake(g.pad,g.banner+(76-g.icon)/2,g.icon,g.icon);
    h.iconImageView.layer.cornerRadius = g.icon/2;
    panel.frame = CGRectMake(0,g.banner,w,g.height-g.banner);
    [panel update:h metrics:g];
}
