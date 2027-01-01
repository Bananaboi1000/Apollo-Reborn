// A cover-display header for Posts only. Keep the actual jump bar installed:
// Apollo owns its search field, switcher delegate and navigation transitions.
#import <UIKit/UIKit.h>
#import <SafariServices/SafariServices.h>
#import "ApolloClasses.h"
#import "ApolloCommon.h"
#import "ApolloDuoRail.h"
#import "ApolloNativeActionMenus.h"
#import "ApolloRedditFeed.h"
#import "ApolloSubredditSwitcherSheet.h"
#import "ApolloSwiftRuntime.h"

#include "ApolloRedditHome.inc"

static char RFBarKey, RFVisibleKey;
static NSString *const RFHomeBackID = @"ApolloReborn.RedditFeed.HomeDrawerBack";

@interface RFFeedBar : UIView
@property (nonatomic, weak) UIViewController *owner;
@property (nonatomic, weak) UIView *title;
@property (nonatomic, weak) UINavigationItem *drawerBackItem;
@property (nonatomic, strong) UIAction *savedBackAction;
@property (nonatomic) CGFloat savedAlpha;
@property (nonatomic, strong) UIButton *searchPill;
@property (nonatomic, strong) UIVisualEffectView *leftPill, *rightPill, *communityPill;
@property (nonatomic) BOOL isCommunity;
- (void)communities;
@end

static UIButton *RFBarButton(NSString *symbol, NSString *label, id target, SEL action) {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.accessibilityLabel = label;
    UIImageSymbolConfiguration *config = [UIImageSymbolConfiguration configurationWithPointSize:18
        weight:UIImageSymbolWeightMedium];
    [b setImage:[UIImage systemImageNamed:symbol withConfiguration:config] forState:UIControlStateNormal];
    b.tintColor = UIColor.labelColor;
    [b addTarget:target action:action forControlEvents:UIControlEventTouchUpInside];
    return b;
}

static UIVisualEffectView *RFPill(NSArray<UIButton *> *buttons) {
    UIVisualEffectView *v = [[UIVisualEffectView alloc] initWithEffect:
        [UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
    v.layer.cornerRadius = 22;
    v.clipsToBounds = YES;
    v.layer.borderWidth = .5;
    v.layer.borderColor = [UIColor colorWithWhite:.5 alpha:.35].CGColor;
    CGFloat x = 0;
    for (UIButton *b in buttons) {
        b.frame = CGRectMake(x, 0, 44, 44);
        [v.contentView addSubview:b];
        x += 44;
    }
    v.frame = CGRectMake(0, 0, x, 44);
    return v;
}

// Use the same subreddit-constrained field and return action as a manual search.
void RFCommunitySearch(UIViewController *owner, NSString *query) {
    if (!owner.viewIfLoaded.window) return;
    UISearchController *search = owner.navigationItem.searchController;
    UITextField *field = ApolloObjectIvar(owner,"searchTextField");
    if (![field isKindOfClass:UITextField.class]) field = nil;
    if (search) {
        search.active = YES;
        [search.searchBar becomeFirstResponder];
    } else if (field && !field.hidden && field.window) {
        [field becomeFirstResponder];
    }
    if (!query.length && (search || field.isFirstResponder)) return;
    if (!search && !field.isFirstResponder) {
        NSString *slug = RFCommunityName(owner);
        if (!slug.length) return;
        NSURLComponents *c = [NSURLComponents componentsWithString:@"https://www.reddit.com"];
        c.path = [NSString stringWithFormat:@"/r/%@/search/",slug];
        c.queryItems = @[[NSURLQueryItem queryItemWithName:@"q" value:query ?: @""],
                         [NSURLQueryItem queryItemWithName:@"restrict_sr" value:@"1"]];
        if (c.URL) [owner presentViewController:[[SFSafariViewController alloc] initWithURL:c.URL] animated:YES completion:nil];
        return;
    }
    NSString *slug = RFCommunityName(owner);
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!owner.viewIfLoaded.window || ![slug isEqualToString:RFCommunityName(owner)]) return;
        if (search) {
            UISearchBar *bar = search.searchBar;
            bar.text = query;
            if ([bar.delegate respondsToSelector:@selector(searchBar:textDidChange:)])
                [bar.delegate searchBar:bar textDidChange:query];
            else [bar.searchTextField sendActionsForControlEvents:UIControlEventEditingChanged];
            if ([bar.delegate respondsToSelector:@selector(searchBarSearchButtonClicked:)])
                [bar.delegate searchBarSearchButtonClicked:bar];
        } else {
            field.text = query;
            [field sendActionsForControlEvents:UIControlEventEditingChanged];
            if ([field.delegate respondsToSelector:@selector(textFieldShouldReturn:)])
                [field.delegate textFieldShouldReturn:field];
        }
    });
}

@implementation RFFeedBar
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _leftPill = RFPill(@[RFBarButton(@"line.3.horizontal", @"Open community menu", self, @selector(communities))]);
        _rightPill = RFPill(@[RFBarButton(@"plus", @"Create post", self, @selector(compose:))]);
        _searchPill = RFBarButton(@"magnifyingglass.circle.fill", @"Search Reddit", self, @selector(search));
        _searchPill.backgroundColor = UIColor.systemBackgroundColor;
        _searchPill.layer.cornerRadius = 21;
        _searchPill.layer.borderWidth = .5;
        _searchPill.layer.borderColor = [UIColor colorWithWhite:.45 alpha:.45].CGColor;
        _searchPill.titleLabel.font = [UIFont systemFontOfSize:16];
        _searchPill.titleLabel.adjustsFontSizeToFitWidth = YES;
        _searchPill.tintColor = [UIColor colorWithRed:1 green:.27 blue:0 alpha:1];
        [_searchPill setTitleColor:UIColor.secondaryLabelColor forState:UIControlStateNormal];
        [self addSubview:_searchPill];
        [self addSubview:_leftPill];
        [self addSubview:_rightPill];
        _communityPill = RFPill(@[RFBarButton(@"magnifyingglass",@"Search community",self,@selector(communitySearch)),
            RFBarButton(@"plus",@"Create community post",self,@selector(compose:)),
            RFBarButton(@"arrowshape.turn.up.right",@"Share community",self,@selector(shareCommunity:)),
            RFBarButton(@"ellipsis",@"Community options",self,@selector(moreCommunity:))]);
        _communityPill.hidden = YES;
        [self addSubview:_communityPill];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    self.leftPill.hidden = self.rightPill.hidden = self.searchPill.hidden = self.isCommunity;
    self.communityPill.hidden = !self.isCommunity;
    if (self.isCommunity) {
        self.communityPill.frame = CGRectMake(MAX(0,CGRectGetWidth(self.bounds)-184),0,176,44);
        return;
    }
    self.leftPill.frame = CGRectMake(16, 0, 44, 44);
    CGFloat w = CGRectGetWidth(self.bounds);
    self.rightPill.frame = CGRectMake(w - 60, 0, 44, 44);
    self.searchPill.frame = CGRectMake(68, 1, MAX(0, w - 136), 42);
    NSString *text = w >= 280 ? @"  Search Reddit" : @"";
    if (![self.searchPill.currentTitle isEqualToString:text])
        [self.searchPill setTitle:text forState:UIControlStateNormal];
}
- (BOOL)pointInside:(CGPoint)p withEvent:(UIEvent *)event {
    if (self.isCommunity) return CGRectContainsPoint(self.communityPill.frame,p);
    return CGRectContainsPoint(self.searchPill.frame, p) || CGRectContainsPoint(self.leftPill.frame, p) || CGRectContainsPoint(self.rightPill.frame, p);
}
// Keep the system chevron, including its position on the Duo rail. UIKit
// copies UIActions, so match by identifier when restoring the previous one.
- (void)routeBackOnItem:(UINavigationItem *)item {
    if (@available(iOS 16.0, *)) {
        UINavigationItem *old = self.drawerBackItem;
        if (old == item) return;
        if ([old.backAction.identifier isEqualToString:RFHomeBackID])
            old.backAction = self.savedBackAction;
        self.drawerBackItem = item;
        self.savedBackAction = item.backAction;
        if (!item) return;
        __weak RFFeedBar *weakBar = self;
        item.backAction = [UIAction actionWithTitle:@"Open community menu" image:nil
            identifier:RFHomeBackID handler:^(__unused UIAction *action) {
                RFFeedBar *bar = weakBar;
                UIViewController *owner = bar.owner;
                if (bar.drawerBackItem && RFIsHome(owner) && RFProvidesRedditSearch(owner))
                    [bar communities];
            }];
    }
}
- (void)restoreTitle {
    [self routeBackOnItem:nil];
    if (self.title) self.title.alpha = self.savedAlpha;
    self.title = nil;
    [self removeFromSuperview];
}
- (void)communities {
    if (RFOpenRedditDrawer(self.owner)) return;
    UIWindow *window = self.window;
    [self restoreTitle]; // Classic mode edits the title in place.
    if (!ApolloPresentPostsTabSubredditSheet(window)) {
        UINavigationController *nav = self.owner.navigationController;
        SEL go = @selector(goToJumpBar);
        if ([nav respondsToSelector:go]) ((void (*)(id, SEL))objc_msgSend)(nav, go);
    }
    [self.owner.viewIfLoaded setNeedsLayout];
}
- (void)search {
    UIViewController *owner = self.owner;
    if (RFOpenRedditSearch(owner,nil)) return;
    UISearchController *search = owner.navigationItem.searchController;
    if (search) {
        [self restoreTitle];
        search.active = YES;
        [search.searchBar becomeFirstResponder];
        return;
    }
    // Resolve the Search tab by content so reordered tabs still work.
    UITabBarController *tabs = owner.tabBarController;
    for (UIViewController *tab in tabs.viewControllers) {
        UIViewController *root = [tab isKindOfClass:UINavigationController.class]
            ? ((UINavigationController *)tab).viewControllers.firstObject : tab;
        if ([root isKindOfClass:ApolloClassSearchViewController]) {
            tabs.selectedViewController = tab;
            return;
        }
    }
    [self communities]; // A searchable subreddit list is available on older tab layouts.
}
- (void)communitySearch {
    [self restoreTitle];
    RFCommunitySearch(self.owner,nil);
    [self.owner.viewIfLoaded setNeedsLayout];
}
- (void)shareCommunity:(UIButton *)sender {
    NSString *slug = RFCommunityName(self.owner);
    if (!slug.length || !sender.window) return;
    NSURL *url = [[NSURL URLWithString:@"https://www.reddit.com/r/"] URLByAppendingPathComponent:slug];
    UIActivityViewController *sheet = [[UIActivityViewController alloc] initWithActivityItems:@[url] applicationActivities:nil];
    sheet.popoverPresentationController.sourceView = sender;
    sheet.popoverPresentationController.sourceRect = sender.bounds;
    [self.owner presentViewController:sheet animated:YES completion:nil];
}
- (void)moreCommunity:(UIButton *)sender {
    SEL action = @selector(moreOptionsBarButtonItemTappedWithSender:);
    UIViewController *owner = self.owner;
    if (![owner respondsToSelector:action] || !sender.window) return;
    ApolloNativeActionMenuPresentFromPoint(sender, CGPointMake(22,22), owner, ^{
        ((void (*)(id,SEL,id))objc_msgSend)(owner,action,sender);
    });
}
- (void)compose:(UIButton *)sender {
    UIViewController *owner = self.owner;
    SEL menu = @selector(moreOptionsBarButtonItemTappedWithSender:);
    if (![owner respondsToSelector:menu] || !sender.window) return;
    dispatch_block_t open = ^{
        ((void (*)(id, SEL, id))objc_msgSend)(owner, menu, sender);
    };
    id sheet = ApolloNativeActionMenuCaptureController(sender, open);
    if (!sheet) return;
    if (ApolloNativeActionMenuHasAction(sheet, 51)) ApolloNativeActionMenuInvokeAction(sheet, 51);
    else open();
}
@end

// The native bar and the custom one must make the same choice even during
// viewWillAppear, before the cover buttons have been attached to the bar.
static RFBarMode RFPostsBarMode(UIViewController *posts, CGFloat *contentWidth) {
    if (![posts isKindOfClass:ApolloClassPostsViewController] || !ApolloRedditFeedEnabled() ||
        posts.tabBarController.selectedIndex != 0 || !ApolloDuoUsesCoverContentInsets() ||
        !ApolloDuoRailHasVisibleSideBar()) return RFBarNative;
    UINavigationController *nav = posts.navigationController;
    UINavigationBar *host = nav.navigationBar;
    UIView *title = posts.navigationItem.titleView;
    if (nav.topViewController != posts || !host.window || ![title isKindOfClass:ApolloClassJumpBar] ||
        ApolloOpenSubredditSwitcherList(title)) return RFBarNative;
    UIView *table = ApolloNodeView(ApolloObjectIvar(posts, "tableNode"));
    CGFloat width = [table isKindOfClass:UITableView.class] ? ApolloDuoRailFeedContentWidth((UITableView *)table) : 0;
    width = MIN(width, CGRectGetWidth(host.bounds));
    if (contentWidth) *contentWidth = width;
    UISearchController *search = posts.navigationItem.searchController;
    UITextField *field = ApolloObjectIvar(posts, "searchTextField");
    BOOL query = search.searchBar.text.length || ([field isKindOfClass:UITextField.class] && field.text.length);
    return RFCoverBarMode(width, CGRectGetHeight(host.bounds), RFCommunityName(posts).length > 0,
                          search.isActive, query);
}

BOOL RFProvidesRedditSearch(UIViewController *owner) {
    return RFPostsBarMode(owner, NULL) == RFBarRedditSearch;
}

static void RFUpdateBar(UIViewController *posts) {
    BOOL visible = objc_getAssociatedObject(posts, &RFVisibleKey) && posts.viewIfLoaded.window;
    if (visible) RFUpdateTabs(posts);
    RFFeedBar *bar = objc_getAssociatedObject(posts, &RFBarKey);
    CGFloat width = 0;
    RFBarMode mode = visible ? RFPostsBarMode(posts, &width) : RFBarNative;
    if (mode == RFBarNative) {
        [bar restoreTitle];
        return;
    }
    UINavigationBar *host = posts.navigationController.navigationBar;
    UIView *title = posts.navigationItem.titleView;
    if (!bar) {
        bar = [RFFeedBar new];
        bar.owner = posts;
        objc_setAssociatedObject(posts, &RFBarKey, bar, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    BOOL community = mode == RFBarCommunity;
    if (bar.isCommunity != community) {
        bar.isCommunity = community;
        [bar setNeedsLayout];
    }
    if (bar.title != title) {
        [bar restoreTitle];
        bar.title = title;
        bar.savedAlpha = title.alpha;
    }
    if (title.alpha != 0) title.alpha = 0;
    CGRect frame = CGRectMake(0, MAX(0, floor(CGRectGetMidY(host.bounds) - 22)), width, 44);
    if (!CGRectEqualToRect(bar.frame, frame)) bar.frame = frame;
    if (bar.superview != host) [host addSubview:bar];
    BOOL hasBack = posts.navigationController.viewControllers.count > 1 && !posts.navigationItem.hidesBackButton;
    [bar routeBackOnItem:RFHomeDrawerBack(mode, RFIsHome(posts), hasBack) ? posts.navigationItem : nil];
}

// Let Apollo arbitrate navigation vs. post actions, scrolling and galleries.
// Route only the accepted whole-page Back pan. Once claimed, the drawer
// consumes that pan through its terminal event, even if Home disappears.
%hook _TtC6Apollo26ApolloNavigationController
- (void)screenEdgePanned:(UIPanGestureRecognizer *)gesture {
    UINavigationController *nav = (UINavigationController *)self;
    if (gesture == ApolloObjectIvar(nav, "leftScreenEdgePanGestureRecognizer") &&
        RFHandleDrawerPull(nav, gesture)) return;
    %orig(gesture);
}
%end

%hook _TtC6Apollo19PostsViewController
- (void)viewDidAppear:(BOOL)animated {
    %orig;
    objc_setAssociatedObject(self, &RFVisibleKey, @YES, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    RFUpdateBar((UIViewController *)self);
}
- (void)viewDidLayoutSubviews {
    %orig;
    RFUpdateBar((UIViewController *)self);
}
- (void)viewWillDisappear:(BOOL)animated {
    objc_setAssociatedObject(self, &RFVisibleKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    [(RFFeedBar *)objc_getAssociatedObject(self, &RFBarKey) restoreTitle];
    %orig;
}
%end
