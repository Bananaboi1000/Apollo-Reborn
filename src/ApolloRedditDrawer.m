// The cover menu is presented over the current scene, so opening it leaves
// Apollo's feed, scroll position and native jump-bar delegate in place.
#import <UIKit/UIKit.h>
#import <objc/runtime.h>
#import <SafariServices/SafariServices.h>
#import "ApolloRedditDrawerModel.h"
#import "ApolloRedditFeed.h"
#import "ApolloRedditHome.h"
#import "ApolloAccountCredentials.h"
#import "ApolloAccountSubscriptions.h"
#import "ApolloCommon.h"
#import "ApolloFavoritesSorting.h"
#import "ApolloGalleryImageLoader.h"
#import "ApolloNativeSubredditIcons.h"
#import "ApolloSearchRecents.h"
#import "ApolloState.h"
#import "ApolloSubredditInfoCache.h"
#import "ApolloToast.h"
#import "UserDefaultConstants.h"

typedef NS_ENUM(NSInteger, RFDrawerSection) {
    RFMenuMain, RFMenuRecent, RFMenuResources, RFMenuPro, RFMenuCommunities, RFMenuCount
};

static UIFont *RFMenuFont(CGFloat size, BOOL bold) {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:
        [UIFont systemFontOfSize:size weight:bold ? UIFontWeightSemibold : UIFontWeightRegular]
        maximumPointSize:size * 1.28];
}
static UIImage *RFMenuIcon(NSString *name, CGFloat size) {
    return [UIImage systemImageNamed:name withConfiguration:
        [UIImageSymbolConfiguration configurationWithPointSize:size weight:UIImageSymbolWeightMedium]];
}

// The three outlined circles and the small AD badge use the same ink as
// the system symbols in the other rows, including in dark mode.
static UIImage *RFMenuMark(BOOL badge) {
    UIGraphicsImageRenderer *renderer = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(20,20)];
    UIImage *image = [renderer imageWithActions:^(__unused UIGraphicsImageRendererContext *context) {
        [UIColor.blackColor setStroke];
        if (badge) {
            UIBezierPath *box = [UIBezierPath bezierPathWithRoundedRect:CGRectMake(2,4,16,12) cornerRadius:3];
            box.lineWidth = 1.65;
            [box stroke];
            NSDictionary *attributes = @{NSFontAttributeName:[UIFont systemFontOfSize:7 weight:UIFontWeightHeavy],
                                         NSForegroundColorAttributeName:UIColor.blackColor};
            CGSize text = [@"AD" sizeWithAttributes:attributes];
            [@"AD" drawAtPoint:CGPointMake((20-text.width)/2,(20-text.height)/2) withAttributes:attributes];
        } else {
            const CGPoint dots[] = {{10,5.5},{5,14},{15,14}};
            for (int i=0; i<3; ++i) {
                UIBezierPath *ring = [UIBezierPath bezierPathWithOvalInRect:CGRectMake(dots[i].x-3,dots[i].y-3,6,6)];
                ring.lineWidth = 1.8;
                [ring stroke];
            }
        }
    }];
    return [image imageWithRenderingMode:UIImageRenderingModeAlwaysTemplate];
}

@interface RFDrawerCell : UITableViewCell
@property(nonatomic, strong) UIImageView *glyph;
@property(nonatomic, strong) UILabel *headline, *detail;
@property(nonatomic, strong) ApolloGalleryImageRequest *request;
@property(nonatomic, copy) NSString *community;
- (void)showCommunity:(NSString *)name imageURL:(NSURL *)url;
@end

@implementation RFDrawerCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        self.backgroundColor = UIColor.systemBackgroundColor;
        _glyph = [UIImageView new];
        _glyph.clipsToBounds = YES;
        _glyph.tintColor = UIColor.secondaryLabelColor;
        _headline = [UILabel new];
        _headline.textColor = UIColor.labelColor;
        _headline.adjustsFontSizeToFitWidth = YES;
        _headline.minimumScaleFactor = .78;
        _detail = [UILabel new];
        _detail.textColor = UIColor.secondaryLabelColor;
        _detail.font = RFMenuFont(13,NO);
        for (UIView *v in @[_glyph,_headline,_detail]) [self.contentView addSubview:v];
    }
    return self;
}
- (void)prepareForReuse {
    [super prepareForReuse];
    [self.request cancel];
    self.request = nil;
    self.community = nil;
    self.accessoryView = nil;
    self.accessibilityCustomActions = nil;
    self.accessibilityValue = nil;
    self.accessibilityLabel = nil;
    self.detail.text = nil;
    self.glyph.image = nil;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.contentView.bounds), h = CGRectGetHeight(self.contentView.bounds);
    CGFloat x = self.glyph.image ? 48 : 16;
    self.glyph.frame = CGRectMake(14, floor((h-24)/2), 24, 24);
    self.glyph.layer.cornerRadius = self.community ? 12 : 0;
    CGFloat first = ceil(self.headline.font.lineHeight);
    CGFloat second = self.detail.text.length ? ceil(self.detail.font.lineHeight) : 0;
    CGFloat y = floor((h-first-second)/2);
    self.headline.frame = CGRectMake(x, y, MAX(0,w-x-6), first);
    self.detail.frame = CGRectMake(x, y+first, MAX(0,w-x-6), second);
}
- (void)showCommunity:(NSString *)name imageURL:(NSURL *)url {
    self.headline.text = [@"r/" stringByAppendingString:name];
    self.community = name;
    self.glyph.image = RFMenuIcon(@"person.2.circle.fill",20);
    if (![url.scheme.lowercaseString isEqualToString:@"https"]) return;
    __weak RFDrawerCell *weakCell = self;
    self.request = [ApolloGalleryImageLoader.sharedLoader loadThumbnailAtURL:url completion:^(UIImage *image) {
        RFDrawerCell *cell = weakCell;
        if (!image || ![cell.community isEqualToString:name]) return;
        cell.glyph.contentMode = UIViewContentModeScaleAspectFill;
        cell.glyph.image = image;
    }];
}
- (void)dealloc { [_request cancel]; }
@end

@interface RFCommunityDrawer : UIViewController <UITableViewDelegate,UITableViewDataSource,UIGestureRecognizerDelegate,
    UIViewControllerTransitioningDelegate, UIViewControllerAnimatedTransitioning>
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) id account;
@property(nonatomic,copy) NSString *username;
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) UIButton *shade;
@property(nonatomic,strong) UIView *panel;
@property(nonatomic,copy) NSArray<NSString *> *recent, *communities;
@property(nonatomic,copy) NSSet<NSString *> *stars;
@property(nonatomic,copy) NSDictionary<NSString *, NSURL *> *icons;
@property(nonatomic) BOOL allRecent, hideResources, hideCommunities, opened, closing;
@property(nonatomic,strong) UIPercentDrivenInteractiveTransition *openingPull;
@property(nonatomic) CGFloat pullWidth;
- (BOOL)sameAccount;
- (void)refreshMenu;
- (void)close;
@end

static RFCommunityDrawer *RFDrawerForOwner(UIViewController *owner) {
    RFCommunityDrawer *menu = [RFCommunityDrawer new];
    menu.owner = owner;
    menu.account = ApolloActiveAccountClient();
    menu.username = ApolloActiveAccountUsername().lowercaseString ?: @"";
    menu.modalPresentationStyle = UIModalPresentationOverFullScreen;
    menu.modalPresentationCapturesStatusBarAppearance = NO;
    return menu;
}

BOOL RFOpenRedditDrawer(UIViewController *owner) {
    if (!owner.viewIfLoaded.window || owner.navigationController.topViewController != owner ||
        !ApolloRedditFeedEnabled()) return NO;
    if (owner.presentedViewController || owner.navigationController.presentedViewController) return YES;
    [owner.view endEditing:YES];
    [owner presentViewController:RFDrawerForOwner(owner) animated:NO completion:nil];
    return YES;
}

// A single native Back gesture owns one presentation. Never begin a pop
// underneath it or hand a half-finished sequence back to the navigation stack.
static char RFDrawerPullKey;
BOOL RFHandleDrawerPull(UINavigationController *nav, UIPanGestureRecognizer *pan) {
    RFCommunityDrawer *menu = objc_getAssociatedObject(pan, &RFDrawerPullKey);
    UIViewController *owner = nav.topViewController;
    if (pan.state == UIGestureRecognizerStateBegan) {
        if (!RFIsHome(owner) || !RFProvidesRedditSearch(owner) || !owner.viewIfLoaded.window ||
            nav.transitionCoordinator || owner.presentedViewController || nav.presentedViewController ||
            nav.tabBarController.presentedViewController || nav.isBeingDismissed ||
            [NSUserDefaults.standardUserDefaults boolForKey:@"DisableNavigationGestures"]) return NO;
        CGFloat width = RFDrawerWidth(owner.view.window.bounds.size.width);
        if (width < 1) return NO;
        menu = RFDrawerForOwner(owner);
        menu.pullWidth = width;
        objc_setAssociatedObject(pan, &RFDrawerPullKey, menu, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (!UIAccessibilityIsReduceMotionEnabled()) {
            menu.openingPull = [UIPercentDrivenInteractiveTransition new];
            menu.openingPull.completionCurve = UIViewAnimationCurveEaseOut;
            menu.modalPresentationStyle = UIModalPresentationCustom;
            menu.transitioningDelegate = menu;
            [owner presentViewController:menu animated:YES completion:nil];
        }
        return YES;
    }
    if (!menu) return NO;
    CGFloat dx = [pan translationInView:nav.view].x;
    if (pan.state == UIGestureRecognizerStateChanged) {
        [menu.openingPull updateInteractiveTransition:RFDrawerPullProgress(dx, menu.pullWidth)];
        return YES;
    }
    objc_setAssociatedObject(pan, &RFDrawerPullKey, nil, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    BOOL commit = RFDrawerPullOpens(dx, [pan velocityInView:nav.view].x, menu.pullWidth,
        pan.state == UIGestureRecognizerStateEnded) && owner == menu.owner && owner.viewIfLoaded.window &&
        RFIsHome(owner) && RFProvidesRedditSearch(owner) && [menu sameAccount];
    if (menu.openingPull) {
        if (commit) [menu.openingPull finishInteractiveTransition];
        else [menu.openingPull cancelInteractiveTransition];
    } else if (commit) {
        // Reduce Motion uses the same threshold without moving the panel.
        RFOpenRedditDrawer(owner);
    }
    return YES;
}

@implementation RFCommunityDrawer
- (BOOL)sameAccount {
    return self.account == ApolloActiveAccountClient() &&
        [self.username isEqualToString:(ApolloActiveAccountUsername().lowercaseString ?: @"")];
}
- (void)menuChanged:(NSNotification *)note {
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!self.closing && self.viewIfLoaded.window) [self refreshMenu];
    });
}
- (void)refreshMenu {
    if (![self sameAccount]) { [self close]; return; }
    self.recent = RFDrawerNames(ApolloSearchRecentSubreddits(),nil,NO);
    id user = ApolloSendObject(self.account, @selector(currentUser));
    id subs = ApolloSendObject(user, @selector(subscribedSubreddits));
    NSArray *favorites = ApolloFavoritesSortingIsAvailable() ?
        [NSUserDefaults.standardUserDefaults stringArrayForKey:UDKeyApolloFavoriteSubreddits] : nil;
    self.stars = [NSSet setWithArray:[RFDrawerNames(favorites,nil,NO) valueForKey:@"lowercaseString"]];
    self.communities = RFDrawerNames([subs isKindOfClass:NSArray.class] ? subs : nil, favorites, YES);
    [self.table reloadData];
}
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.accessibilityViewIsModal = YES;
    self.view.backgroundColor = UIColor.clearColor;
    _shade = [UIButton buttonWithType:UIButtonTypeCustom];
    _shade.backgroundColor = [UIColor colorWithWhite:0 alpha:.32];
    _shade.accessibilityLabel = @"Close menu";
    _shade.alpha = 0;
    [_shade addTarget:self action:@selector(close) forControlEvents:UIControlEventTouchUpInside];
    [self.view addSubview:_shade];
    _panel = [UIView new];
    _panel.backgroundColor = UIColor.systemBackgroundColor;
    _panel.layer.shadowColor = UIColor.blackColor.CGColor;
    _panel.layer.shadowOffset = CGSizeMake(4,0);
    _panel.layer.shadowRadius = 8;
    _panel.layer.shadowOpacity = .13;
    [self.view addSubview:_panel];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStyleGrouped];
    _table.backgroundColor = UIColor.systemBackgroundColor;
    _table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _table.separatorStyle = UITableViewCellSeparatorStyleNone;
    _table.estimatedRowHeight = _table.estimatedSectionHeaderHeight = _table.estimatedSectionFooterHeight = 0;
    if (@available(iOS 15.0,*)) _table.sectionHeaderTopPadding = 0;
    [_table registerClass:RFDrawerCell.class forCellReuseIdentifier:@"DrawerItem"];
    _table.delegate = self;
    _table.dataSource = self;
    [_panel addSubview:_table];
    UIPanGestureRecognizer *pan = [[UIPanGestureRecognizer alloc] initWithTarget:self action:@selector(drag:)];
    pan.delegate = self;
    [_panel addGestureRecognizer:pan];
    self.icons = ApolloNativeSubredditIconURLs([NSUserDefaults.standardUserDefaults dataForKey:@"SubredditIconData"]);
    for (NSString *name in @[ApolloSearchRecentsDidChangeNotification, ApolloSubscribedSubredditsUpdatedNotification,
          ApolloFavoriteSubredditsUpdatedNotification, ApolloFavoritesSortingStateDidChangeNotification,
          @"com.christianselig.RedditCurrentAccountChanged", @"com.christianselig.RedditAccountChanged"]) {
        [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(menuChanged:) name:name object:nil];
    }
    [self refreshMenu];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGRect bounds = self.view.bounds;
    self.shade.frame = bounds;
    CGFloat w = RFDrawerWidth(bounds.size.width), h = bounds.size.height;
    self.panel.bounds = CGRectMake(0,0,w,h);
    self.panel.center = CGPointMake(w/2,h/2);
    UIEdgeInsets safe = self.view.safeAreaInsets;
    CGFloat left = MIN(safe.left,w/4);
    self.table.frame = CGRectMake(left,safe.top,w-left,MAX(0,h-safe.top-safe.bottom));
    if (!self.opened && !UIAccessibilityIsReduceMotionEnabled())
        self.panel.transform = CGAffineTransformMakeTranslation(-w,0);
}
- (id<UIViewControllerAnimatedTransitioning>)animationControllerForPresentedController:(UIViewController *)presented
    presentingController:(UIViewController *)presenting sourceController:(UIViewController *)source {
    return self;
}
- (id<UIViewControllerInteractiveTransitioning>)interactionControllerForPresentation:
    (id<UIViewControllerAnimatedTransitioning>)animator {
    return self.openingPull;
}
- (NSTimeInterval)transitionDuration:(id<UIViewControllerContextTransitioning>)context {
    return .24;
}
- (void)animateTransition:(id<UIViewControllerContextTransitioning>)context {
    self.view.frame = [context finalFrameForViewController:self];
    [context.containerView addSubview:self.view];
    [self.view layoutIfNeeded];
    self.opened = YES;
    self.panel.transform = CGAffineTransformMakeTranslation(-self.panel.bounds.size.width,0);
    [UIView animateWithDuration:[self transitionDuration:context] delay:0 options:UIViewAnimationOptionCurveLinear
        animations:^{
            self.shade.alpha = 1;
            self.panel.transform = CGAffineTransformIdentity;
        } completion:^(__unused BOOL finished) {
            BOOL cancelled = context.transitionWasCancelled;
            if (cancelled) [self.view removeFromSuperview];
            [context completeTransition:!cancelled];
            self.openingPull = nil;
        }];
}
- (void)announceMenu {
    if (!self.closing) UIAccessibilityPostNotification(UIAccessibilityScreenChangedNotification,
        [self.table cellForRowAtIndexPath:[NSIndexPath indexPathForRow:0 inSection:RFMenuMain]]);
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.opened) { [self announceMenu]; return; }
    self.opened = YES;
    [UIView animateWithDuration:UIAccessibilityIsReduceMotionEnabled() ? 0 : .24 delay:0
        options:UIViewAnimationOptionCurveEaseOut animations:^{
            self.shade.alpha = 1;
            self.panel.transform = CGAffineTransformIdentity;
        } completion:^(__unused BOOL finished) {
            [self announceMenu];
        }];
}
- (void)finish:(void (^)(UIViewController *))action {
    if (self.closing) return;
    self.closing = YES;
    UIViewController *owner = self.owner;
    BOOL reduce = UIAccessibilityIsReduceMotionEnabled();
    [UIView animateWithDuration:reduce ? 0 : .19 delay:0
        options:UIViewAnimationOptionBeginFromCurrentState | UIViewAnimationOptionCurveEaseIn animations:^{
            self.shade.alpha = 0;
            self.panel.transform = CGAffineTransformMakeTranslation(-self.panel.bounds.size.width,0);
        } completion:^(__unused BOOL finished) {
            [self dismissViewControllerAnimated:NO completion:^{
                if (action && owner.viewIfLoaded.window && owner.navigationController.topViewController == owner &&
                    [self sameAccount]) action(owner);
            }];
        }];
}
- (void)close { [self finish:nil]; }
- (BOOL)accessibilityPerformEscape { [self close]; return YES; }
- (NSArray<UIKeyCommand *> *)keyCommands {
    return @[[UIKeyCommand keyCommandWithInput:UIKeyInputEscape modifierFlags:0 action:@selector(close)]];
}
- (BOOL)gestureRecognizerShouldBegin:(UIGestureRecognizer *)gesture {
    if (self.closing || UIAccessibilityIsReduceMotionEnabled()) return NO;
    CGPoint v = [(UIPanGestureRecognizer *)gesture velocityInView:self.view];
    return v.x < 0 && fabs(v.x) > fabs(v.y);
}
- (BOOL)gestureRecognizer:(UIGestureRecognizer *)gesture
        shouldRecognizeSimultaneouslyWithGestureRecognizer:(UIGestureRecognizer *)other {
    return other == self.table.panGestureRecognizer;
}
- (void)drag:(UIPanGestureRecognizer *)pan {
    CGFloat width = self.panel.bounds.size.width;
    if (self.closing || width < 1) return;
    CGFloat distance = MIN(width, MAX(0,-[pan translationInView:self.view].x));
    if (pan.state == UIGestureRecognizerStateChanged) {
        self.panel.transform = CGAffineTransformMakeTranslation(-distance,0);
        self.shade.alpha = 1 - distance/width;
    } else if (pan.state == UIGestureRecognizerStateEnded || pan.state == UIGestureRecognizerStateCancelled) {
        if (pan.state == UIGestureRecognizerStateEnded &&
            RFDrawerShouldClose(distance,[pan velocityInView:self.view].x,width)) { [self close]; return; }
        [UIView animateWithDuration:.18 animations:^{
            self.panel.transform = CGAffineTransformIdentity;
            self.shade.alpha = 1;
        }];
    }
}

#pragma mark - Sections

- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return RFMenuCount; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    switch (section) {
        case RFMenuMain: return 4;
        case RFMenuRecent: return self.allRecent ? self.recent.count : MIN(1U,self.recent.count);
        case RFMenuResources: return self.hideResources ? 0 : 2;
        case RFMenuPro: return 1;
        case RFMenuCommunities: return self.hideCommunities ? 0 : MAX(1U,self.communities.count);
        default: return 0;
    }
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)index {
    if (index.section == RFMenuResources) return MAX(52,ceil(RFMenuFont(15,NO).lineHeight + RFMenuFont(13,NO).lineHeight + 12));
    return 50;
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    if (section == RFMenuMain || section == RFMenuPro ||
        (section == RFMenuRecent && !self.recent.count)) return CGFLOAT_MIN;
    return 50;
}
- (CGFloat)tableView:(UITableView *)tableView heightForFooterInSection:(NSInteger)section {
    if (section == RFMenuCommunities || (section == RFMenuRecent && !self.recent.count)) return CGFLOAT_MIN;
    return section == RFMenuMain ? 7 : 1;
}
- (UIView *)tableView:(UITableView *)tableView viewForFooterInSection:(NSInteger)section {
    CGFloat h = [self tableView:tableView heightForFooterInSection:section];
    if (h < 1) return nil;
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0,0,tableView.bounds.size.width,h)];
    UIView *line = [[UIView alloc] initWithFrame:CGRectMake(0,h-.6,footer.bounds.size.width,.6)];
    line.backgroundColor = UIColor.separatorColor;
    line.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleTopMargin;
    [footer addSubview:line];
    return footer;
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    if ([self tableView:tableView heightForHeaderInSection:section] < 1) return nil;
    BOOL recent = section == RFMenuRecent;
    BOOL toggle = !recent || self.recent.count > 1;
    BOOL expanded = recent ? self.allRecent : (section == RFMenuResources ? !self.hideResources : !self.hideCommunities);
    CGFloat w = tableView.bounds.size.width;
    UIButton *button = [UIButton buttonWithType:UIButtonTypeCustom];
    button.frame = CGRectMake(0,0,w,50);
    button.tag = section;
    button.backgroundColor = UIColor.systemBackgroundColor;
    CGFloat right = recent && toggle ? 89 : 44;
    UILabel *title = [[UILabel alloc] initWithFrame:CGRectMake(16,0,MAX(0,w-right-16),50)];
    title.font = RFMenuFont(15.5,YES);
    title.text = recent ? @"Recently Visited" : section == RFMenuResources ? @"Resources" : @"Your Communities";
    title.textColor = UIColor.labelColor;
    title.adjustsFontSizeToFitWidth = YES;
    title.minimumScaleFactor = .78;
    title.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    [button addSubview:title];
    button.accessibilityLabel = title.text;
    button.accessibilityTraits = UIAccessibilityTraitHeader;
    if (!toggle) { button.userInteractionEnabled = NO; return button; }
    button.accessibilityTraits |= UIAccessibilityTraitButton;
    button.accessibilityValue = expanded ? @"Expanded" : @"Collapsed";
    if (recent) {
        UILabel *more = [[UILabel alloc] initWithFrame:CGRectMake(w-right,0,right-16,50)];
        more.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        more.text = expanded ? @"Show less" : @"See all";
        more.textColor = UIColor.secondaryLabelColor;
        more.textAlignment = NSTextAlignmentRight;
        more.font = RFMenuFont(15,YES);
        more.adjustsFontSizeToFitWidth = YES;
        [button addSubview:more];
        button.accessibilityHint = more.text;
    } else {
        UIImageView *icon = [[UIImageView alloc] initWithImage:RFMenuIcon(expanded ? @"chevron.down" : @"chevron.right",13)];
        icon.tintColor = UIColor.secondaryLabelColor;
        icon.center = CGPointMake(w-26,25);
        icon.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        [button addSubview:icon];
    }
    [button addTarget:self action:@selector(toggleSection:) forControlEvents:UIControlEventTouchUpInside];
    return button;
}
- (void)toggleSection:(UIButton *)sender {
    switch (sender.tag) {
        case RFMenuRecent: self.allRecent = !self.allRecent; break;
        case RFMenuResources: self.hideResources = !self.hideResources; break;
        case RFMenuCommunities: self.hideCommunities = !self.hideCommunities; break;
        default: return;
    }
    [self.table reloadData];
    UIAccessibilityPostNotification(UIAccessibilityLayoutChangedNotification, nil);
}

#pragma mark - Favorites

- (void)saveStar:(NSString *)name add:(BOOL)add {
    if (self.closing || ![self sameAccount] || !ApolloFavoritesSortingIsAvailable()) return;
    NSUserDefaults *defaults = NSUserDefaults.standardUserDefaults;
    NSArray *current = [defaults stringArrayForKey:UDKeyApolloFavoriteSubreddits];
    if (!current && [defaults objectForKey:UDKeyApolloFavoriteSubreddits]) return;
    NSArray *changed = RFDrawerChangingFavorite(current ?: @[],name,add);
    if ([changed isEqualToArray:current]) return;
    [defaults setObject:changed forKey:UDKeyApolloFavoriteSubreddits];
    [NSNotificationCenter.defaultCenter postNotificationName:ApolloFavoriteSubredditsUpdatedNotification object:nil];
}
- (void)toggleStar:(NSString *)name {
    if (self.closing || ![self sameAccount] || self.presentedViewController) return;
    BOOL add = ![self.stars containsObject:name.lowercaseString];
    if (!sConfirmFavoriteToggle) { [self saveStar:name add:add]; return; }
    NSString *label = add ? @"Add to Favorites" : @"Remove from Favorites";
    UIAlertController *alert = [UIAlertController alertControllerWithTitle:[@"r/" stringByAppendingString:name]
        message:nil preferredStyle:UIAlertControllerStyleAlert];
    [alert addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    __weak RFCommunityDrawer *weak = self;
    [alert addAction:[UIAlertAction actionWithTitle:label style:UIAlertActionStyleDefault handler:^(__unused UIAlertAction *a) {
        [weak saveStar:name add:add];
    }]];
    [self presentViewController:alert animated:YES completion:nil];
}
- (void)addStar:(RFDrawerCell *)cell name:(NSString *)name {
    BOOL active = [self.stars containsObject:name.lowercaseString];
    NSString *label = active ? @"Remove from Favorites" : @"Add to Favorites";
    __weak RFCommunityDrawer *weak = self;
    UIButton *star = [UIButton buttonWithType:UIButtonTypeSystem];
    star.frame = CGRectMake(0,0,44,44);
    [star setImage:RFMenuIcon(active ? @"star.fill" : @"star",18) forState:UIControlStateNormal];
    star.tintColor = active ? UIColor.systemOrangeColor : UIColor.secondaryLabelColor;
    star.accessibilityLabel = [NSString stringWithFormat:@"%@, r/%@",label,name];
    [star addAction:[UIAction actionWithHandler:^(__unused UIAction *action) {
        [weak toggleStar:name];
    }] forControlEvents:UIControlEventTouchUpInside];
    cell.accessoryView = star;
    cell.accessibilityValue = active ? @"Favorite" : nil;
    cell.accessibilityCustomActions = @[[[UIAccessibilityCustomAction alloc] initWithName:label
        actionHandler:^BOOL(__unused UIAccessibilityCustomAction *a) { [weak toggleStar:name]; return YES; }]];
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    RFDrawerCell *cell = [tableView dequeueReusableCellWithIdentifier:@"DrawerItem" forIndexPath:index];
    cell.headline.font = RFMenuFont(15.5,index.section == RFMenuPro);
    cell.headline.textColor = UIColor.labelColor;
    cell.glyph.contentMode = UIViewContentModeCenter;
    cell.accessibilityTraits = UIAccessibilityTraitButton;
    NSInteger row = index.row;
    if (index.section == RFMenuMain) {
        cell.headline.text = (@[@"Popular", @"Latest", @"Explore Communities", @"Start a Community"])[row];
        NSString *symbol = (@[@"arrow.up.right.circle", @"clock", @"", @"plus"])[row];
        cell.glyph.image = row == 2 ? RFMenuMark(NO) : RFMenuIcon(symbol,18);
    } else if (index.section == RFMenuResources) {
        cell.headline.text = row == 0 ? @"Reddit Premium" : @"Reddit Ads";
        cell.detail.text = row == 0 ? @"Ad-free browsing" : @"Promote your business";
        cell.glyph.image = row == 0 ? RFMenuIcon(@"shield.lefthalf.filled",17) : RFMenuMark(YES);
    } else if (index.section == RFMenuPro) {
        cell.headline.text = @"Reddit Pro";
        UIImageView *arrow = [[UIImageView alloc] initWithImage:RFMenuIcon(@"chevron.right",13)];
        arrow.tintColor = UIColor.secondaryLabelColor;
        cell.accessoryView = arrow;
    } else if (index.section == RFMenuCommunities && !self.communities.count) {
        cell.headline.text = @"Explore Communities";
        cell.glyph.image = RFMenuIcon(@"magnifyingglass",17);
    } else {
        NSString *name = index.section == RFMenuRecent ? self.recent[row] : self.communities[row];
        NSURL *url = self.icons[name.lowercaseString] ?: [ApolloSubredditInfoCache.sharedCache cachedInfoForSubreddit:name].iconURL;
        [cell showCommunity:name imageURL:url];
        if (index.section == RFMenuCommunities && ApolloFavoritesSortingIsAvailable()) [self addStar:cell name:name];
    }
    cell.accessibilityLabel = cell.detail.text.length ?
        [NSString stringWithFormat:@"%@, %@",cell.headline.text,cell.detail.text] : cell.headline.text;
    [cell setNeedsLayout];
    return cell;
}

#pragma mark - Navigation

- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];
    if (self.closing || ![self sameAccount]) { [self close]; return; }
    NSInteger row = index.row, section = index.section;
    if (section == RFMenuMain && row < 2) {
        [self finish:^(UIViewController *owner) {
            UINavigationController *nav = owner.navigationController;
            for (UIViewController *page in nav.viewControllers.reverseObjectEnumerator) {
                if (!RFIsHome(page)) continue;
                if (page != owner) [nav popToViewController:page animated:NO];
                RFChooseHome(page,row == 0 ? RFHomePopular : RFHomeLatest);
                if (row == 1) ApolloShowToastWithStyle(@"Following · Newest first",nil,ApolloToastStyleInfo,@"clock");
                return;
            }
            // The jump bar can replace Home in place, leaving no Home page
            // to pop to. Keep these shortcuts useful in that stack too.
            NSURL *url = [NSURL URLWithString:row == 0 ? @"https://www.reddit.com/r/popular/" : @"https://www.reddit.com/new/"];
            NSURL *route = ApolloURLByConvertingResolvedURLToApolloScheme(url);
            if (!route || !ApolloRouteURLThroughAppInScene(route,owner.view.window.windowScene))
                ApolloPresentWebURLFromViewController(owner,url);
        }];
    } else if ((section == RFMenuMain && row == 2) || (section == RFMenuCommunities && !self.communities.count)) {
        [self finish:^(UIViewController *owner) { RFOpenCommunityDirectory(owner); }];
    } else if (section == RFMenuRecent || section == RFMenuCommunities) {
        NSString *name = section == RFMenuRecent ? self.recent[row] : self.communities[row];
        [self finish:^(UIViewController *owner) {
            NSURL *url = [NSURL URLWithString:[NSString stringWithFormat:@"https://www.reddit.com/r/%@/",name]];
            NSURL *route = ApolloURLByConvertingResolvedURLToApolloScheme(url);
            if (!route || !ApolloRouteURLThroughAppInScene(route,owner.view.window.windowScene))
                ApolloPresentWebURLFromViewController(owner,url);
        }];
    } else {
        NSString *web = section == RFMenuMain ? @"https://www.reddit.com/subreddits/create/" :
            section == RFMenuPro ? @"https://www.business.reddit.com/pro" :
            row == 0 ? @"https://www.reddit.com/premium/" : @"https://www.business.reddit.com/";
        [self finish:^(UIViewController *owner) {
            SFSafariViewController *page = [[SFSafariViewController alloc] initWithURL:[NSURL URLWithString:web]];
            [owner presentViewController:page animated:YES completion:nil];
        }];
    }
}
@end
