#include "ApolloRedditHome.h"

// Home's own table scrolls these tabs out of the way. Keep any native banner
// below them, including the account-specific header provided by Apollo.
@interface RFHomeTabs : UIView
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,strong) UIView *underline, *banner;
@property(nonatomic,strong) NSArray<UIButton *> *buttons;
@end

@implementation RFHomeTabs
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.systemGroupedBackgroundColor;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        NSMutableArray *items = [NSMutableArray array];
        for (NSString *title in @[@"For You", @"Following", @"News", @"Popular"]) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            [b setTitle:title forState:UIControlStateNormal];
            b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
            b.titleLabel.adjustsFontSizeToFitWidth = YES;
            b.titleLabel.minimumScaleFactor = .78;
            b.tag = items.count;
            b.accessibilityHint = (@[@"Apollo Reborn recommendations", @"Your Home subscriptions",
                @"News, world news, science and technology", @"Popular posts across Reddit"])[items.count];
            [b addTarget:self action:@selector(selectTab:) forControlEvents:UIControlEventTouchUpInside];
            [items addObject:b];
            [self addSubview:b];
        }
        self.buttons = items;
        self.underline = [UIView new];
        self.underline.userInteractionEnabled = NO;
        self.underline.backgroundColor = UIColor.labelColor;
        self.underline.layer.cornerRadius = 1.25;
        [self addSubview:self.underline];
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(sourceChanged:)
            name:@"RFHomeSourceChanged" object:nil];
    }
    return self;
}
- (void)sourceChanged:(NSNotification *)note { [self setNeedsLayout]; }
- (void)selectTab:(UIButton *)sender {
    RFChooseHome(self.owner, sender.tag);
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    UITableView *table = [self.superview isKindOfClass:UITableView.class] ? (UITableView *)self.superview : nil;
    CGFloat w = table && ApolloDuoRailHasVisibleSideBar() ? ApolloDuoRailFeedContentWidth(table) : 0;
    if (w < 160) w = CGRectGetWidth(self.bounds);
    w = MIN(CGRectGetWidth(self.bounds), w);
    NSInteger current = RFHomeSelection();
    for (UIButton *b in self.buttons) {
        CGFloat x = RFHomeTabEdge(w, (int)b.tag);
        CGFloat step = RFHomeTabEdge(w, (int)b.tag + 1) - x;
        b.frame = CGRectMake(x, 0, step, 44);
        BOOL selected = b.tag == current;
        b.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
        [b setTitleColor:selected ? UIColor.labelColor : UIColor.secondaryLabelColor forState:UIControlStateNormal];
        if (selected) {
            CGFloat line = MIN(step - 8, ceil([b.titleLabel sizeThatFits:CGSizeMake(step, 40)].width));
            self.underline.frame = CGRectMake(floor(CGRectGetMidX(b.frame) - line / 2), 41.5, line, 2.5);
        }
    }
    if (self.banner) self.banner.frame = CGRectMake(0, 44, CGRectGetWidth(self.bounds), CGRectGetHeight(self.bounds)-44);
}
@end

static void RFUpdateTabs(UIViewController *owner) {
    if (!owner.viewIfLoaded.window) return;
    id view = ApolloNodeView(ApolloObjectIvar(owner, "tableNode"));
    if (![view isKindOfClass:UITableView.class]) return;
    UITableView *table = view;
    UIView *header = table.tableHeaderView;
    RFHomeTabs *tabs = [header isKindOfClass:RFHomeTabs.class] ? (RFHomeTabs *)header : nil;
    BOOL show = ApolloRedditFeedEnabled() && RFIsHome(owner) && owner.tabBarController.selectedIndex == 0;
    if (!show) {
        if (tabs) {
            UIView *banner = tabs.banner;
            [banner removeFromSuperview];
            if (banner) banner.frame = CGRectMake(0, 0, CGRectGetWidth(table.bounds), CGRectGetHeight(banner.bounds));
            table.tableHeaderView = banner;
        }
        return;
    }
    if (tabs) {
        [tabs setNeedsLayout];
        return;
    }
    if (CGRectGetWidth(table.bounds) < 180) return;
    CGFloat top = -table.adjustedContentInset.top;
    BOOL atStart = fabs(table.contentOffset.y - top) < 1;
    tabs = [[RFHomeTabs alloc] initWithFrame:CGRectMake(0, 0, CGRectGetWidth(table.bounds), 44 + CGRectGetHeight(header.bounds))];
    tabs.owner = owner;
    tabs.banner = header;
    if (header) {
        table.tableHeaderView = nil;
        [tabs addSubview:header];
    }
    table.tableHeaderView = tabs;
    if (atStart && !table.dragging && !table.decelerating && fabs(table.contentOffset.y - top) > 1)
        [table setContentOffset:CGPointMake(table.contentOffset.x, -table.adjustedContentInset.top) animated:NO];
}
