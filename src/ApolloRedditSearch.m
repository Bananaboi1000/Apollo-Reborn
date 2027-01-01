// Native global search. Each presentation owns its query, listings and tab offsets.
// No web session, account credentials or search history are copied into this screen.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import "ApolloAccountCredentials.h"
#import "ApolloAccountSubscriptions.h"
#import "ApolloClasses.h"
#import "ApolloCommon.h"
#import "ApolloGalleryFilters.h"
#import "ApolloGalleryImageLoader.h"
#import "ApolloNativeActionMenus.h"
#import "ApolloRedditFeed.h"
#import "ApolloRedditSearchModel.h"
#import "ApolloSearchRecents.h"
#import "ApolloSearchRowLayout.h"
#import "ApolloState.h"
#import "ApolloSubredditInfoCache.h"
#import "ApolloTagFilterStore.h"
#import "ApolloTagFilters.h"
#import "ApolloThemeRuntime.h"
#import "ApolloToast.h"

static UIFont *RFSearchFont(CGFloat size, UIFontWeight weight) {
    return [UIFontMetrics.defaultMetrics scaledFontForFont:[UIFont systemFontOfSize:size weight:weight]
                                         maximumPointSize:ceil(size * 1.38)];
}

static UILabel *RFSearchLabel(UIView *parent, UIColor *color) {
    UILabel *label = [UILabel new];
    label.textColor = color;
    label.lineBreakMode = NSLineBreakByTruncatingTail;
    [parent addSubview:label];
    return label;
}

static BOOL RFSearchConceal(RFSearchHit *hit) {
    return hit.spoiler || (hit.adult && ApolloShouldBlurNSFWMediaInSubreddit(hit.name));
}

static BOOL RFSearchHasArt(RFSearchHit *hit) {
    return hit.thumbnail || hit.media || hit.domain.length || hit.spoiler || hit.adult;
}

static RFSearchLayout RFRow(RFSearchHit *hit, RFSearchTab kind, CGFloat width, BOOL join) {
    BOOL person = kind == RFSearchCommunities || kind == RFSearchProfiles;
    CGFloat name = ceil(RFSearchFont(person ? 14 : 12, UIFontWeightSemibold).lineHeight);
    CGFloat meta = ceil(RFSearchFont(12, UIFontWeightRegular).lineHeight);
    BOOL art = !person && kind != RFSearchComments && RFSearchHasArt(hit);
    RFSearchLayout g = RFSearchMetrics(width,person,join,art,name,0,meta);
    if (person) return g;
    UIFont *font = RFSearchFont(14,UIFontWeightRegular);
    CGRect r = [hit.title boundingRectWithSize:CGSizeMake(MAX(1,g.titleWidth),CGFLOAT_MAX)
        options:NSStringDrawingUsesLineFragmentOrigin | NSStringDrawingUsesFontLeading
        attributes:@{NSFontAttributeName:font} context:nil];
    CGFloat maxLines = kind == RFSearchComments ? 4 : 3;
    CGFloat h = ceil(MAX(font.lineHeight, MIN(r.size.height, font.lineHeight * maxLines))) + 1;
    return RFSearchMetrics(width,NO,NO,art,name,h,meta);
}

@interface RFSearchCell : UITableViewCell
@property(nonatomic,strong) UILabel *byline, *headline, *stats, *site;
@property(nonatomic,strong) UIImageView *icon, *preview, *badge;
@property(nonatomic,strong) UIButton *join;
@property(nonatomic,strong) RFSearchHit *hit;
@property(nonatomic) RFSearchTab kind;
@property(nonatomic,strong) ApolloGalleryImageRequest *iconRequest, *artRequest;
@property(nonatomic,copy) void (^joinAction)(RFSearchHit *);
- (void)showHit:(RFSearchHit *)hit kind:(RFSearchTab)kind icon:(NSURL *)icon
     membership:(NSString *)membership join:(void (^)(RFSearchHit *))joinAction;
@end

@implementation RFSearchCell
- (instancetype)initWithStyle:(UITableViewCellStyle)style reuseIdentifier:(NSString *)identifier {
    if ((self = [super initWithStyle:style reuseIdentifier:identifier])) {
        UIView *v = self.contentView;
        self.backgroundColor = UIColor.systemBackgroundColor;
        _icon = [UIImageView new];
        _preview = [UIImageView new];
        for (UIImageView *image in @[_icon,_preview]) {
            image.contentMode = UIViewContentModeScaleAspectFill;
            image.clipsToBounds = YES;
            image.backgroundColor = UIColor.secondarySystemFillColor;
            image.tintColor = UIColor.secondaryLabelColor;
            [v addSubview:image];
        }
        _preview.layer.cornerRadius = 5;
        _badge = [UIImageView new];
        _badge.tintColor = UIColor.whiteColor;
        _badge.backgroundColor = [UIColor colorWithWhite:0 alpha:.68];
        _badge.contentMode = UIViewContentModeCenter;
        _badge.clipsToBounds = YES;
        _badge.layer.cornerRadius = 9;
        [_preview addSubview:_badge];
        _site = RFSearchLabel(_preview, UIColor.whiteColor);
        _site.backgroundColor = [UIColor colorWithWhite:0 alpha:.64];
        _site.font = [UIFont systemFontOfSize:11 weight:UIFontWeightMedium];
        _site.textAlignment = NSTextAlignmentCenter;
        _byline = RFSearchLabel(v,UIColor.labelColor);
        _headline = RFSearchLabel(v,UIColor.labelColor);
        _stats = RFSearchLabel(v,UIColor.secondaryLabelColor);
        _stats.adjustsFontSizeToFitWidth = YES;
        _stats.minimumScaleFactor = .8;
        _join = [UIButton buttonWithType:UIButtonTypeSystem];
        _join.layer.cornerRadius = 15;
        _join.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _join.titleLabel.adjustsFontSizeToFitWidth = YES;
        _join.titleLabel.minimumScaleFactor = .82;
        [_join addTarget:self action:@selector(joinTapped) forControlEvents:UIControlEventTouchUpInside];
        [v addSubview:_join];
    }
    return self;
}
- (void)joinTapped { if (_joinAction) _joinAction(_hit); }
- (void)prepareForReuse {
    [super prepareForReuse];
    [_iconRequest cancel]; [_artRequest cancel];
    self.hit = nil;
    self.joinAction = nil;
}
- (void)showHit:(RFSearchHit *)hit kind:(RFSearchTab)kind icon:(NSURL *)icon
     membership:(NSString *)membership join:(void (^)(RFSearchHit *))joinAction {
    [_iconRequest cancel]; [_artRequest cancel];
    self.hit = hit;
    self.kind = kind;
    BOOL person = kind == RFSearchCommunities || kind == RFSearchProfiles;
    BOOL hidden = RFSearchConceal(hit);
    BOOL profile = kind == RFSearchProfiles;
    _icon.image = [UIImage systemImageNamed:profile ? @"person.crop.circle.fill" : @"person.2.circle.fill"];
    _icon.contentMode = UIViewContentModeScaleAspectFit;
    _byline.font = RFSearchFont(person ? 14 : 12,UIFontWeightSemibold);
    _byline.adjustsFontSizeToFitWidth = YES;
    _byline.minimumScaleFactor = .82;
    NSString *label = [(profile ? @"u/" : @"r/") stringByAppendingString:hit.name];
    NSMutableAttributedString *text = [[NSMutableAttributedString alloc] initWithString:label];
    NSString *age = RFSearchAge(hit.created,NSDate.date.timeIntervalSince1970);
    if (age.length) {
        [text appendAttributedString:[[NSAttributedString alloc] initWithString:[@"  ·  " stringByAppendingString:age]
            attributes:@{NSForegroundColorAttributeName:UIColor.secondaryLabelColor,
                         NSFontAttributeName:RFSearchFont(12,UIFontWeightRegular)}]];
    }
    _byline.attributedText = text;
    _headline.textColor = person ? UIColor.secondaryLabelColor : UIColor.labelColor;
    _headline.font = RFSearchFont(person ? 12 : 14,UIFontWeightRegular);
    _headline.numberOfLines = person ? 1 : kind == RFSearchComments ? 4 : 3;
    _headline.text = hit.title;
    _stats.font = RFSearchFont(12,UIFontWeightRegular);
    _stats.text = hit.summary;
    _join.hidden = !membership.length;
    _join.enabled = [membership isEqualToString:@"Join"];
    _join.backgroundColor = _join.enabled ? UIColor.labelColor : UIColor.secondarySystemFillColor;
    [_join setTitle:membership forState:UIControlStateNormal];
    [_join setTitleColor:UIColor.systemBackgroundColor forState:UIControlStateNormal];
    [_join setTitleColor:UIColor.secondaryLabelColor forState:UIControlStateDisabled];
    _join.accessibilityLabel = membership ? [NSString stringWithFormat:@"%@ %@",membership,label] : nil;
    self.joinAction = joinAction;
    _preview.hidden = person || kind == RFSearchComments || !RFSearchHasArt(hit);
    _preview.image = [UIImage systemImageNamed:hidden ? @"eye.slash" : hit.domain.length ? @"link" : @"photo"];
    _preview.contentMode = UIViewContentModeCenter;
    _site.text = hidden ? (hit.spoiler ? @"Spoiler" : @"NSFW") : hit.domain;
    _site.hidden = !_site.text.length;
    _badge.hidden = hidden || (!hit.video && !hit.gallery);
    _badge.image = [UIImage systemImageNamed:hit.video ? @"play.fill" : @"square.on.square"
                          withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:10]];
    __weak RFSearchCell *weakCell = self;
    ApolloGalleryImageLoader *loader = ApolloGalleryImageLoader.sharedLoader;
    if (icon && !hidden) {
        _iconRequest = [loader loadThumbnailAtURL:icon completion:^(UIImage *image) {
            RFSearchCell *cell = weakCell;
            if (cell.hit != hit || !image) return;
            cell.icon.contentMode = UIViewContentModeScaleAspectFill;
            cell.icon.image = image;
        }];
    }
    if (!_preview.hidden && hit.thumbnail && !hidden) {
        _artRequest = [loader loadThumbnailAtURL:hit.thumbnail completion:^(UIImage *image) {
            RFSearchCell *cell = weakCell;
            if (cell.hit != hit || !image) return;
            cell.preview.contentMode = UIViewContentModeScaleAspectFill;
            cell.preview.image = image;
        }];
    }
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    if (!_hit) return;
    CGFloat w = self.contentView.bounds.size.width, h = self.contentView.bounds.size.height;
    RFSearchLayout g = RFRow(_hit,_kind,w,!_join.hidden);
    _icon.layer.cornerRadius = g.avatar/2;
    if (_kind == RFSearchCommunities || _kind == RFSearchProfiles) {
        _icon.frame = CGRectMake(g.pad,floor((h-g.avatar)/2),g.avatar,g.avatar);
        CGFloat nameH = ceil(_byline.font.lineHeight)+1, meta = ceil(_stats.font.lineHeight)+2;
        CGFloat y = floor((h-nameH-(_headline.text.length ? meta : 0)-(_stats.text.length ? meta : 0))/2);
        _byline.frame = CGRectMake(g.textX,y,g.titleWidth,nameH);
        y += nameH;
        _headline.frame = CGRectMake(g.textX,y,g.titleWidth,meta);
        if (_headline.text.length) y += meta;
        _stats.frame = CGRectMake(g.textX,y,g.titleWidth,meta);
        _join.frame = CGRectMake(w-g.pad-g.joinWidth,floor(h/2)-15,g.joinWidth,30);
    } else {
        _icon.frame = CGRectMake(g.pad,11,g.avatar,g.avatar);
        CGFloat left = g.pad + g.avatar + 6;
        _byline.frame = CGRectMake(left,11,MAX(0,w-g.pad-left),g.avatar);
        _headline.frame = CGRectMake(g.pad,g.titleY,g.titleWidth,g.summaryY-g.titleY-7);
        CGFloat statsW = g.summaryY < g.titleY+g.previewHeight+2 ? g.titleWidth : w-g.pad*2;
        _stats.frame = CGRectMake(g.pad,g.summaryY,statsW,ceil(_stats.font.lineHeight)+1);
        _preview.frame = CGRectMake(g.previewX,g.titleY,g.previewWidth,g.previewHeight);
        _site.frame = CGRectMake(0,g.previewHeight-19,g.previewWidth,19);
        _badge.frame = CGRectMake(3,g.previewHeight-21,18,18);
    }
}
@end

@interface RFSearchSection : NSObject
@property(nonatomic,copy) NSString *title;
@property(nonatomic) RFSearchTab kind;
@property(nonatomic,copy) NSArray<RFSearchHit *> *hits;
@end
@implementation RFSearchSection
@end

// Same raw RedditKit listing completion that Home uses. Let the active client own
// authorization, pagination parameters, and the existing API-key-free transport.
static NSURLSessionTask *RFRead(id client, NSString *path, NSDictionary *parameters,
                                void (^done)(id response, NSError *error)) {
    SEL sel = @selector(fullListingWithPath:parameters:pagination:completion:);
    void (^main)(id, NSError *) = ^(id response, NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{ done(response,error); });
    };
    if (![client respondsToSelector:sel]) {
        main(nil,[NSError errorWithDomain:@"RFSearch" code:1 userInfo:nil]);
        return nil;
    }
    id task = ((id (*)(id,SEL,id,id,id,id))objc_msgSend)(client,sel,path,parameters,nil,main);
    return [task respondsToSelector:@selector(cancel)] ? task : nil;
}

@interface RFSearchField : UISearchTextField
@end
@implementation RFSearchField
- (CGSize)intrinsicContentSize { return CGSizeMake(720,36); }
@end

@interface RFRedditSearchController : UIViewController <UITableViewDataSource, UITableViewDelegate, UITextFieldDelegate>
@property(nonatomic,weak) UIViewController *source;
@property(nonatomic,strong) RFSearchField *field;
@property(nonatomic,strong) UIScrollView *strip;
@property(nonatomic,strong) NSArray<UIButton *> *buttons;
@property(nonatomic,strong) UIView *underline;
@property(nonatomic,strong) UITableView *table;
@property(nonatomic,strong) NSMutableArray<RFSearchSection *> *sections;
@property(nonatomic,strong) NSMutableDictionary<NSNumber *, NSNumber *> *offsets;
@property(nonatomic,strong) NSMutableSet<NSString *> *joining;
@property(nonatomic,strong) NSDictionary<NSNumber *, RFSearchPage *> *pages;
@property(nonatomic,strong) RFSearchPage *recent, *localComments;
@property(nonatomic,strong) ApolloGalleryFilters *filters;
@property(nonatomic,strong) NSSet<NSString *> *excluded;
@property(nonatomic,strong) id account;
@property(nonatomic,copy) NSString *initialText, *term;
@property(nonatomic) RFSearchTab selected;
@property(nonatomic) BOOL opensDirectory;
@property(nonatomic) BOOL firstAppearance, waiting, committed, checkedExact, localDone;
@property(nonatomic) NSUInteger nextPost, batchEnd, revision, mediaBudget;
@property(nonatomic) CGFloat lastWidth;
- (void)render;
- (NSArray<RFSearchHit *> *)mediaRows;
- (void)resetQuery:(NSString *)query;
- (void)layoutStrip:(BOOL)animated;
- (void)startVisible;
- (void)loadPage:(RFSearchPage *)page;
- (void)advanceComments;
- (void)lookupMissingExact;
- (void)joinHit:(RFSearchHit *)hit;
@end

static BOOL RFShowSearch(UIViewController *owner, NSString *text, BOOL directory) {
    UINavigationController *nav = owner.navigationController;
    if (!ApolloRedditFeedEnabled() || !owner.viewIfLoaded.window || nav.topViewController != owner ||
        [owner isKindOfClass:RFRedditSearchController.class] || (text && !RFSearchTerm(text).length)) return NO;
    RFRedditSearchController *vc = [RFRedditSearchController new];
    vc.source = owner;
    vc.opensDirectory = directory;
    vc.initialText = text;
    vc.navigationItem.largeTitleDisplayMode = UINavigationItemLargeTitleDisplayModeNever;
    [owner.view endEditing:YES];
    [nav pushViewController:vc animated:YES];
    return YES;
}

BOOL RFOpenRedditSearch(UIViewController *owner, NSString *text) {
    return RFShowSearch(owner, text, NO);
}
BOOL RFOpenCommunityDirectory(UIViewController *owner) {
    return RFShowSearch(owner, nil, YES);
}

@implementation RFRedditSearchController
- (void)viewDidLoad {
    [super viewDidLoad];
    self.view.backgroundColor = UIColor.systemBackgroundColor;
    _firstAppearance = YES;
    _joining = [NSMutableSet new];
    _offsets = [NSMutableDictionary new];
    _field = [[RFSearchField alloc] initWithFrame:CGRectMake(0,0,260,36)];
    _field.placeholder = @"Search Reddit";
    _field.accessibilityLabel = @"Search Reddit";
    _field.text = self.initialText;
    _field.font = RFSearchFont(16,UIFontWeightRegular);
    _field.backgroundColor = UIColor.secondarySystemFillColor;
    _field.layer.cornerRadius = 18;
    _field.clipsToBounds = YES;
    _field.autocapitalizationType = UITextAutocapitalizationTypeNone;
    _field.autocorrectionType = UITextAutocorrectionTypeNo;
    _field.returnKeyType = UIReturnKeySearch;
    _field.enablesReturnKeyAutomatically = YES;
    _field.clearButtonMode = UITextFieldViewModeWhileEditing;
    _field.delegate = self;
    [_field addTarget:self action:@selector(edited:) forControlEvents:UIControlEventEditingChanged];
    [_field setContentCompressionResistancePriority:UILayoutPriorityDefaultLow forAxis:UILayoutConstraintAxisHorizontal];
    self.navigationItem.titleView = _field;
    if ([self.source respondsToSelector:@selector(moreOptionsBarButtonItemTappedWithSender:)] &&
        [self.source isKindOfClass:ApolloClassPostsViewController]) {
        self.navigationItem.rightBarButtonItem = [[UIBarButtonItem alloc]
            initWithBarButtonSystemItem:UIBarButtonSystemItemAdd target:self action:@selector(compose)];
        self.navigationItem.rightBarButtonItem.accessibilityLabel = @"Create post";
    }

    _strip = [UIScrollView new];
    _strip.showsHorizontalScrollIndicator = NO;
    _strip.scrollsToTop = NO;
    _strip.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _strip.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view addSubview:_strip];
    NSMutableArray *buttons = [NSMutableArray new];
    for (NSString *name in RFSearchTitles()) {
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        button.tag = buttons.count;
        button.accessibilityIdentifier = [@"RFSearch." stringByAppendingString:name];
        [button setTitle:name forState:UIControlStateNormal];
        [button addTarget:self action:@selector(selectTab:) forControlEvents:UIControlEventTouchUpInside];
        [_strip addSubview:button];
        [buttons addObject:button];
    }
    _buttons = buttons;
    _underline = [UIView new];
    _underline.userInteractionEnabled = NO;
    _underline.backgroundColor = UIColor.labelColor;
    _underline.layer.cornerRadius = 1;
    [_strip addSubview:_underline];
    UIView *line = [UIView new];
    line.backgroundColor = UIColor.separatorColor;
    line.translatesAutoresizingMaskIntoConstraints = NO;
    [self.view insertSubview:line belowSubview:_strip];
    _table = [[UITableView alloc] initWithFrame:CGRectZero style:UITableViewStylePlain];
    _table.translatesAutoresizingMaskIntoConstraints = NO;
    _table.keyboardDismissMode = UIScrollViewKeyboardDismissModeOnDrag;
    _table.contentInsetAdjustmentBehavior = UIScrollViewContentInsetAdjustmentNever;
    _table.backgroundColor = self.view.backgroundColor;
    _table.separatorInset = UIEdgeInsetsZero;
    _table.estimatedRowHeight = 0;
    _table.estimatedSectionHeaderHeight = 0;
    _table.estimatedSectionFooterHeight = 0;
    _table.sectionFooterHeight = 0;
    if (@available(iOS 15.0,*)) _table.sectionHeaderTopPadding = 0;
    [_table registerClass:RFSearchCell.class forCellReuseIdentifier:@"RFSearchResult"];
    _table.dataSource = self;
    _table.delegate = self;
    [self.view addSubview:_table];
    UILayoutGuide *safe = self.view.safeAreaLayoutGuide;
    NSLayoutYAxisAnchor *bottom = safe.bottomAnchor;
    if (@available(iOS 15.0,*)) bottom = self.view.keyboardLayoutGuide.topAnchor;
    [NSLayoutConstraint activateConstraints:@[
        [_strip.leadingAnchor constraintEqualToAnchor:safe.leadingAnchor],
        [_strip.trailingAnchor constraintEqualToAnchor:safe.trailingAnchor],
        [_strip.topAnchor constraintEqualToAnchor:safe.topAnchor],
        [_strip.heightAnchor constraintEqualToConstant:46],
        [line.leadingAnchor constraintEqualToAnchor:_strip.leadingAnchor],
        [line.trailingAnchor constraintEqualToAnchor:_strip.trailingAnchor],
        [line.bottomAnchor constraintEqualToAnchor:_strip.bottomAnchor],
        [line.heightAnchor constraintEqualToConstant:.5],
        [_table.leadingAnchor constraintEqualToAnchor:_strip.leadingAnchor],
        [_table.trailingAnchor constraintEqualToAnchor:_strip.trailingAnchor],
        [_table.topAnchor constraintEqualToAnchor:_strip.bottomAnchor],
        [_table.bottomAnchor constraintEqualToAnchor:bottom]
    ]];
    [NSNotificationCenter.defaultCenter addObserver:self selector:@selector(refreshMembership:)
        name:ApolloSubscribedSubredditsUpdatedNotification object:nil];
    [self resetQuery:self.initialText];
}
- (void)compose {
    UIViewController *owner = self.source;
    UINavigationController *nav = self.navigationController;
    if (!owner || nav.topViewController != self || ![nav.viewControllers containsObject:owner]) return;
    [self.field resignFirstResponder];
    [nav popToViewController:owner animated:NO];
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!owner.viewIfLoaded.window || nav.topViewController != owner) return;
        if (!ApolloNativeActionMenuInvokePostsAction(owner,nav.navigationBar,51))
            ApolloShowToastWithStyle(@"Open a community to create a post",nil,ApolloToastStyleInfo,nil);
    });
}
- (void)viewDidAppear:(BOOL)animated {
    [super viewDidAppear:animated];
    if (self.account != ApolloActiveAccountClient()) {
        [self.joining removeAllObjects];
        [self resetQuery:nil];
        self.field.text = @"";
    }
    if (self.firstAppearance) {
        self.firstAppearance = NO;
        if (!self.term.length && !self.opensDirectory) [self.field becomeFirstResponder];
        else { self.committed = YES; [self startVisible]; }
    } else {
        [self render];
        if (self.term.length || self.selected == RFSearchCommunities) [self startVisible];
    }
}
- (void)viewWillDisappear:(BOOL)animated {
    [self.field resignFirstResponder];
    [super viewWillDisappear:animated];
}
- (void)viewDidLayoutSubviews {
    [super viewDidLayoutSubviews];
    CGFloat width = CGRectGetWidth(self.table.bounds);
    if (width > 0 && width != self.lastWidth) {
        self.lastWidth = width;
        [self layoutStrip:NO];
        [self render];
    }
}
- (void)traitCollectionDidChange:(UITraitCollection *)previous {
    [super traitCollectionDidChange:previous];
    if (self.table && ![self.traitCollection.preferredContentSizeCategory isEqual:previous.preferredContentSizeCategory]) {
        [self layoutStrip:NO];
        [self render];
    }
}
- (void)layoutStrip:(BOOL)animated {
    CGFloat x = 2, w = self.strip.bounds.size.width;
    UIButton *selected = self.buttons[self.selected];
    for (UIButton *b in self.buttons) {
        BOOL active = b == selected;
        [b setTitleColor:active ? UIColor.labelColor : UIColor.secondaryLabelColor forState:UIControlStateNormal];
        b.titleLabel.font = RFSearchFont(15,active ? UIFontWeightBold : UIFontWeightSemibold);
        b.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
        CGFloat size = MAX(50,ceil([b.currentTitle sizeWithAttributes:@{NSFontAttributeName:b.titleLabel.font}].width) + 28);
        b.frame = CGRectMake(x,0,size,44);
        x += size;
    }
    self.strip.contentSize = CGSizeMake(x+2,46);
    void (^position)(void) = ^{
        self.underline.frame = CGRectMake(CGRectGetMinX(selected.frame)+14,44,
                                          CGRectGetWidth(selected.frame)-28,2);
    };
    BOOL motion = animated && !UIAccessibilityIsReduceMotionEnabled();
    if (motion) [UIView animateWithDuration:.18 animations:position]; else position();
    if (w > 0) [self.strip scrollRectToVisible:selected.frame animated:motion];
}
- (void)selectTab:(UIButton *)button {
    [self.field resignFirstResponder];
    self.offsets[@(self.selected)] = @(self.table.contentOffset.y);
    self.selected = (RFSearchTab)button.tag;
    if (self.selected == RFSearchMedia) self.mediaBudget = 1;
    [self layoutStrip:YES];
    self.committed = YES;
    [self startVisible];
    [self.table layoutIfNeeded];
    CGFloat maxY = MAX(0,self.table.contentSize.height - self.table.bounds.size.height);
    self.table.contentOffset = CGPointMake(0,MIN(maxY,MAX(0,self.offsets[@(self.selected)].doubleValue)));
}
- (void)cancelReads {
    for (RFSearchPage *page in self.pages.allValues) {
        [page.task cancel]; page.task = nil;
    }
    [self.localComments.task cancel]; self.localComments.task = nil;
}
- (void)dealloc { [self cancelReads]; }
- (void)resetQuery:(NSString *)query {
    [self cancelReads];
    self.revision++;
    self.term = RFSearchTerm(query);
    self.committed = self.waiting = self.checkedExact = self.localDone = NO;
    self.nextPost = self.batchEnd = self.mediaBudget = 0;
    self.account = ApolloActiveAccountClient();
    self.excluded = ApolloFilteredSubredditNames(ApolloSendObject(self.account,@selector(currentUser)));
    self.filters = [ApolloGalleryFilters filtersForSourceViewController:self.source];
    self.pages = @{@(RFSearchPosts):[[RFSearchPage alloc] initWithKind:RFSearchPosts],
                   @(RFSearchCommunities):[[RFSearchPage alloc] initWithKind:RFSearchCommunities],
                   @(RFSearchProfiles):[[RFSearchPage alloc] initWithKind:RFSearchProfiles],
                   @(RFSearchComments):[[RFSearchPage alloc] initWithKind:RFSearchComments]};
    self.localComments = [[RFSearchPage alloc] initWithKind:RFSearchComments];
    [self.offsets removeAllObjects];
    self.table.contentOffset = CGPointZero;
    if (!self.term.length) {
        self.selected = self.opensDirectory ? RFSearchCommunities : RFSearchAll;
        [self layoutStrip:NO];
        self.recent = [[RFSearchPage alloc] initWithKind:RFSearchCommunities];
        NSMutableArray *recent = [NSMutableArray new];
        for (NSString *name in ApolloSearchRecentSubreddits()) {
            NSString *slug = RFSearchTerm(name);
            if (RFSearchSlug(slug)) [recent addObject:@{@"kind":@"t5",@"data":@{@"display_name":slug}}];
        }
        [self.recent appendResponse:@{@"data":@{@"children":recent}} term:@"" hide:nil];
    }
}
- (void)edited:(UITextField *)field {
    [self resetQuery:field.text];
    if (!self.term.length && self.selected == RFSearchCommunities) { [self startVisible]; return; }
    self.waiting = self.term.length > 0;
    [self render];
    if (!self.waiting || field.markedTextRange || self.term.length < 2) return;
    NSUInteger revision = self.revision;
    __weak RFRedditSearchController *weak = self;
    dispatch_after(dispatch_time(DISPATCH_TIME_NOW, 420 * NSEC_PER_MSEC),dispatch_get_main_queue(), ^{
        RFRedditSearchController *vc = weak;
        if (vc.revision == revision && vc.waiting && vc.viewIfLoaded.window) [vc startVisible];
    });
}
- (BOOL)textFieldShouldReturn:(UITextField *)field {
    if (!RFSearchTerm(field.text).length) return NO;
    if (![self.term isEqualToString:RFSearchTerm(field.text)]) [self resetQuery:field.text];
    [field resignFirstResponder];
    self.committed = YES;
    [self startVisible];
    return YES;
}


#pragma mark - Listings

- (id)reader {
    return self.account ?: ApolloSendObject(ApolloClassRDKClient, @selector(sharedClient));
}
- (BOOL)accept:(NSUInteger)revision {
    if (self.revision != revision) return NO;
    if (self.account == ApolloActiveAccountClient()) return YES;
    [self.joining removeAllObjects];
    self.field.text = @"";
    [self resetQuery:nil];
    [self render];
    return NO;
}
- (void)startVisible {
    self.waiting = NO;
    if ((!self.term.length && self.selected != RFSearchCommunities) ||
        ![self accept:self.revision]) { [self render]; return; }
    RFSearchPage *posts = self.pages[@(RFSearchPosts)];
    RFSearchPage *subs = self.pages[@(RFSearchCommunities)];
    RFSearchPage *users = self.pages[@(RFSearchProfiles)];
    if (self.selected == RFSearchAll || self.selected == RFSearchCommunities || self.selected == RFSearchComments) {
        if (!subs.started) [self loadPage:subs];
        [self lookupMissingExact];
    }
    if (self.selected == RFSearchProfiles) {
        if (!users.started) [self loadPage:users];
    } else if (self.selected != RFSearchCommunities && !posts.started) [self loadPage:posts];
    if (self.selected == RFSearchComments) [self advanceComments];
    [self render];
}
- (BOOL)hidePost:(NSDictionary *)post {
    if ([self.filters hidesPost:post]) return YES;
    NSString *name = [post[@"subreddit"] isKindOfClass:NSString.class] ? post[@"subreddit"] : @"";
    if ([self.excluded containsObject:name.lowercaseString]) return YES;
    if (!sTagFilterEnabled || ![sTagFilterMode isEqualToString:@"hide"]) return NO;
    if ([post[@"over_18"] isEqual:@YES] &&
        [ApolloTagFilterStore effectiveValueForKey:ApolloTagFilterOverrideNSFWKey inSubreddit:name]) return YES;
    return [post[@"spoiler"] isEqual:@YES] &&
        [ApolloTagFilterStore effectiveValueForKey:ApolloTagFilterOverrideSpoilerKey inSubreddit:name];
}
- (void)loadPage:(RFSearchPage *)page {
    if (!page || page.busy || (!self.term.length && page.kind != RFSearchCommunities) ||
        ![self accept:self.revision]) return;
    page.started = page.busy = YES;
    page.failed = NO;
    NSUInteger revision = self.revision;
    __weak RFRedditSearchController *weak = self;
    page.task = RFRead(self.reader,[page pathForTerm:self.term],[page parametersForTerm:self.term],^(id result, NSError *error) {
        RFRedditSearchController *vc = weak;
        if (![vc accept:revision]) return;
        page.task = nil;
        page.busy = NO;
        page.failed = error != nil || ![page appendResponse:result term:vc.term hide:^BOOL(NSDictionary *post) {
            return [vc hidePost:post];
        }];
        if (page.kind == RFSearchCommunities) [vc lookupMissingExact];
        if (vc.selected == RFSearchComments) [vc advanceComments];
        if (vc.selected == RFSearchMedia && page.kind == RFSearchPosts && page.after && vc.mediaBudget &&
            !page.failed && ![vc mediaRows].count) {
            vc.mediaBudget--;
            [vc loadPage:page];
        }
        [vc render];
    });
}
- (void)lookupMissingExact {
    RFSearchPage *page = self.pages[@(RFSearchCommunities)];
    if (!self.committed || self.checkedExact || !page.started || page.busy ||
        !RFSearchSlug(self.term) || [page hasExactMatch:self.term]) return;
    // A relevance-ranked first page need not contain the subreddit by name.
    // Only try a direct lookup on submission, never after every keystroke.
    self.checkedExact = YES;
    page.busy = YES;
    NSUInteger revision = self.revision;
    NSString *path = [NSString stringWithFormat:@"r/%@/about.json",self.term];
    __weak RFRedditSearchController *weak = self;
    page.task = RFRead(self.reader,path,@{@"raw_json":@"1"},^(id result, NSError *error) {
        RFRedditSearchController *vc = weak;
        if (![vc accept:revision]) return;
        page.task = nil;
        page.busy = NO;
        if (!error && [result isKindOfClass:NSDictionary.class]) [page prependExactCommunity:result[@"data"] term:vc.term];
        if (vc.selected == RFSearchComments) [vc advanceComments];
        [vc render];
    });
}
- (NSArray<RFSearchHit *> *)mediaRows {
    NSMutableArray *hits = [NSMutableArray new];
    for (RFSearchHit *hit in self.pages[@(RFSearchPosts)].hits) if (hit.media) [hits addObject:hit];
    return hits;
}

// The comments tab uses two native sources. Show the current community's recent
// comments first, then search a small batch of matching threads on demand.
// Never fan out a request per result or present an unfiltered post as a comment.
- (void)advanceComments {
    RFSearchPage *subs = self.pages[@(RFSearchCommunities)];
    RFSearchPage *posts = self.pages[@(RFSearchPosts)];
    RFSearchPage *matches = self.pages[@(RFSearchComments)];
    RFSearchPage *local = self.localComments;
    if (self.selected != RFSearchComments || !self.committed || self.waiting ||
        subs.busy || !subs.started || local.busy || matches.busy || !self.viewIfLoaded.window ||
        ![self accept:self.revision]) return;
    NSUInteger revision = self.revision;
    __weak RFRedditSearchController *weak = self;
    if (!self.localDone && [subs hasExactMatch:self.term]) {
        self.localDone = YES;
        NSString *slug = subs.hits.firstObject.name;
        local.started = local.busy = YES;
        local.failed = NO;
        NSString *path = [NSString stringWithFormat:@"r/%@/comments.json",slug];
        NSMutableDictionary *params = [@{@"limit":@"25", @"raw_json":@"1"} mutableCopy];
        if (local.after) params[@"after"] = local.after;
        local.task = RFRead(self.reader,path,params,^(id result, NSError *error) {
            RFRedditSearchController *vc = weak;
            if (![vc accept:revision]) return;
            local.task = nil;
            local.busy = NO;
            local.failed = error != nil || ![local appendComments:result matching:nil community:slug];
            [vc advanceComments];
            [vc render];
        });
        return;
    }
    if (posts.busy || !posts.started || matches.failed) return;
    if (!matches.started) {
        self.batchEnd = 3;
        matches.started = YES;
    }
    while (self.nextPost < posts.hits.count && self.nextPost < self.batchEnd) {
        RFSearchHit *hit = posts.hits[self.nextPost++];
        if (!hit.postID.length || RFSearchConceal(hit)) continue;
        matches.busy = YES;
        NSString *path = [NSString stringWithFormat:@"comments/%@.json",hit.postID];
        matches.task = RFRead(self.reader,path,@{@"limit":@"40", @"depth":@"2", @"sort":@"top", @"raw_json":@"1"},
            ^(id result, NSError *error) {
                RFRedditSearchController *vc = weak;
                if (![vc accept:revision]) return;
                matches.task = nil;
                matches.busy = NO;
                matches.failed = error != nil || ![matches appendComments:result matching:vc.term community:nil];
                [vc advanceComments];
                [vc render];
            });
        return;
    }
}

#pragma mark - Membership

- (void)refreshMembership:(NSNotification *)note {
    if (self.viewIfLoaded.window && [self accept:self.revision]) [self render];
}
- (NSString *)membership:(RFSearchHit *)hit {
    if (!sSubredditShowJoinButton || !self.account || (!self.term.length && self.selected != RFSearchCommunities)) return nil;
    if ([self.joining containsObject:hit.name.lowercaseString]) return @"Joining…";
    BOOL joined = hit.subscribed.boolValue;
    BOOL known = ApolloAccountSubscriptionListState(hit.name,&joined);
    if (!known && !hit.subscribed) return nil;
    return joined ? @"Joined" : @"Join";
}
- (void)joinHit:(RFSearchHit *)hit {
    if (![self accept:self.revision] || ![[self membership:hit] isEqualToString:@"Join"]) return;
    id client = self.account;
    SEL sel = @selector(subscribeToSubredditWithName:completion:);
    if (![client respondsToSelector:sel]) return;
    NSString *name = hit.name;
    [self.joining addObject:name.lowercaseString];
    [self render];
    __weak RFRedditSearchController *weak = self;
    void (^done)(NSError *) = ^(NSError *error) {
        dispatch_async(dispatch_get_main_queue(), ^{
            if (client != ApolloActiveAccountClient()) return;
            if (!error) {
                hit.subscribed = @YES;
                ApolloAccountApplySubscriptionChange(name,YES);
            }
            RFRedditSearchController *vc = weak;
            if (vc.account != client) return;
            [vc.joining removeObject:name.lowercaseString];
            if (error && vc.viewIfLoaded.window)
                ApolloShowToastWithStyle(@"Couldn’t join the community",@"Try again in a moment.",ApolloToastStyleError,nil);
            [vc render];
        });
    };
    ((id (*)(id,SEL,id,id))objc_msgSend)(client,sel,name,[done copy]);
}


#pragma mark - Results

- (void)addSection:(NSString *)title kind:(RFSearchTab)kind hits:(NSArray<RFSearchHit *> *)hits {
    if (!hits.count) return;
    RFSearchSection *s = [RFSearchSection new];
    s.title = title;
    s.kind = kind;
    s.hits = hits;
    [self.sections addObject:s];
}
- (RFSearchPage *)primary {
    if (self.selected == RFSearchAll || self.selected == RFSearchMedia) return self.pages[@(RFSearchPosts)];
    return self.pages[@(self.selected)];
}
- (void)more {
    if (![self accept:self.revision]) return;
    if (self.selected == RFSearchComments) {
        RFSearchPage *matches = self.pages[@(RFSearchComments)];
        RFSearchPage *posts = self.pages[@(RFSearchPosts)];
        if (matches.failed) {
            matches.failed = NO;
            if (self.nextPost > 0) self.nextPost--;
        } else {
            self.batchEnd = self.nextPost + 3;
        }
        if (posts.failed || (self.nextPost >= posts.hits.count && posts.after)) [self loadPage:posts];
        [self advanceComments];
    } else {
        if (self.selected == RFSearchMedia) self.mediaBudget = 1;
        [self loadPage:self.primary];
    }
    [self render];
}
- (void)moreLocal {
    self.localDone = NO;
    [self advanceComments];
    [self render];
}
- (void)retryCommunities {
    [self loadPage:self.pages[@(RFSearchCommunities)]];
    [self render];
}
- (void)render {
    if (!self.table) return;
    self.sections = [NSMutableArray new];
    RFSearchPage *subs = self.pages[@(RFSearchCommunities)];
    RFSearchPage *posts = self.pages[@(RFSearchPosts)];
    RFSearchPage *primary = self.primary;
    NSString *message = nil, *action = nil, *extra = nil;
    SEL extraAction = NULL;
    BOOL busy = NO;
    if (!self.term.length && self.selected != RFSearchCommunities) {
        [self addSection:@"Recently visited" kind:RFSearchCommunities hits:self.recent.hits];
        if (!self.sections.count) message = @"Find a community, post, or profile";
    } else if (self.waiting) {
        if (self.term.length < 2) message = @"Tap Search to see results";
        else busy = YES;
    } else {
        busy = primary.busy;
        switch (self.selected) {
            case RFSearchAll:
                if (subs.hits.count) [self addSection:@"Communities" kind:RFSearchCommunities hits:@[subs.hits.firstObject]];
                [self addSection:@"Posts" kind:RFSearchPosts hits:posts.hits];
                busy |= subs.busy;
                if (subs.failed && !subs.busy) {
                    extra = @"Retry communities";
                    extraAction = @selector(retryCommunities);
                }
                break;
            case RFSearchMedia:
                [self addSection:nil kind:RFSearchPosts hits:self.mediaRows];
                break;
            case RFSearchComments: {
                if (self.localComments.hits.count) {
                    NSString *heading = [@"Latest in r/" stringByAppendingString:self.localComments.hits.firstObject.name];
                    [self addSection:heading kind:RFSearchComments hits:self.localComments.hits];
                }
                [self addSection:@"Matches in related posts" kind:RFSearchComments hits:primary.hits];
                busy |= self.localComments.busy || subs.busy || posts.busy;
                if (!self.committed) message = @"Tap Search to look through comments";
                else if (!busy) {
                    if (self.localComments.failed || self.localComments.after) {
                        extra = self.localComments.failed ? @"Retry community comments" : @"More community comments";
                        extraAction = @selector(moreLocal);
                    }
                    if (primary.failed || posts.failed) action = @"Retry related posts";
                    else if (self.nextPost < posts.hits.count || posts.after) action = @"Check more posts";
                    if (!self.sections.count) message = primary.failed || posts.failed || self.localComments.failed ?
                        @"Couldn’t load comments" : @"No matches in the posts checked";
                }
                break;
            }
            case RFSearchCommunities:
            case RFSearchProfiles:
            case RFSearchPosts:
                [self addSection:nil kind:self.selected hits:primary.hits];
                break;
        }
        if (self.selected != RFSearchComments && !busy) {
            if (primary.failed) {
                action = @"Try again";
                message = self.selected == RFSearchProfiles ? @"Couldn’t load profiles" :
                    self.selected == RFSearchCommunities ? @"Couldn’t load communities" : @"Couldn’t load posts";
            } else if (primary.after.length) action = @"Load more";
            if (!self.sections.count && !message) message = self.selected == RFSearchMedia && primary.after ?
                @"No media in these posts" : @"No results found";
        }
    }
    [self.table reloadData];
    if (!busy && !message && !action && !extra) {
        self.table.tableFooterView = nil;
        return;
    }
    CGFloat width = MAX(180, CGRectGetWidth(self.table.bounds));
    UIView *footer = [[UIView alloc] initWithFrame:CGRectMake(0,0,width,60)];
    CGFloat y = self.sections.count ? 8 : 35;
    if (busy) {
        UIActivityIndicatorView *spinner = [[UIActivityIndicatorView alloc]
            initWithActivityIndicatorStyle:UIActivityIndicatorViewStyleMedium];
        spinner.center = CGPointMake(width/2,y+20);
        spinner.accessibilityLabel = @"Searching Reddit";
        [footer addSubview:spinner];
        [spinner startAnimating];
        y += 40;
    }
    if (message) {
        UILabel *status = RFSearchLabel(footer,UIColor.secondaryLabelColor);
        status.font = RFSearchFont(14,UIFontWeightRegular);
        status.numberOfLines = 0;
        status.textAlignment = NSTextAlignmentCenter;
        status.text = message;
        CGFloat h = ceil([status sizeThatFits:CGSizeMake(width-32,CGFLOAT_MAX)].height)+10;
        status.frame = CGRectMake(16,y,width-32,h);
        y += h;
    }
    for (NSString *label in @[extra ?: @"", action ?: @""]) {
        if (!label.length) continue;
        UIButton *button = [UIButton buttonWithType:UIButtonTypeSystem];
        [button setTitle:label forState:UIControlStateNormal];
        button.titleLabel.font = RFSearchFont(14,UIFontWeightSemibold);
        button.titleLabel.adjustsFontSizeToFitWidth = YES;
        button.tintColor = ApolloThemeAccentColor() ?: self.view.tintColor;
        button.frame = CGRectMake(8,y,width-16,44);
        [button addTarget:self action:[label isEqualToString:extra] ? extraAction : @selector(more)
         forControlEvents:UIControlEventTouchUpInside];
        [footer addSubview:button];
        y += 44;
    }
    footer.frame = CGRectMake(0,0,width,y+12);
    self.table.tableFooterView = footer;
}
- (NSInteger)numberOfSectionsInTableView:(UITableView *)tableView { return self.sections.count; }
- (NSInteger)tableView:(UITableView *)tableView numberOfRowsInSection:(NSInteger)section {
    return self.sections[section].hits.count;
}
- (CGFloat)tableView:(UITableView *)tableView heightForHeaderInSection:(NSInteger)section {
    return self.sections[section].title.length ? 44 : 0;
}
- (UIView *)tableView:(UITableView *)tableView viewForHeaderInSection:(NSInteger)section {
    RFSearchSection *group = self.sections[section];
    if (!group.title.length) return nil;
    CGFloat width = CGRectGetWidth(tableView.bounds);
    UIButton *header = [UIButton buttonWithType:UIButtonTypeCustom];
    header.frame = CGRectMake(0,0,width,44);
    header.backgroundColor = UIColor.systemBackgroundColor;
    header.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
    header.tag = group.kind;
    header.accessibilityLabel = group.title;
    header.accessibilityTraits = UIAccessibilityTraitHeader;
    UILabel *label = RFSearchLabel(header,UIColor.labelColor);
    label.frame = CGRectMake(14,0,MAX(0,width-49),44);
    label.autoresizingMask = UIViewAutoresizingFlexibleWidth;
    label.text = group.title;
    label.font = RFSearchFont(16,UIFontWeightSemibold);
    label.adjustsFontSizeToFitWidth = YES;
    label.minimumScaleFactor = .75;
    if (self.term.length && self.selected == RFSearchAll) {
        header.accessibilityTraits |= UIAccessibilityTraitButton;
        UIImageView *more = [[UIImageView alloc] initWithImage:[UIImage systemImageNamed:@"chevron.right"
            withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:12 weight:UIImageSymbolWeightSemibold]]];
        more.tintColor = UIColor.labelColor;
        more.contentMode = UIViewContentModeCenter;
        more.frame = CGRectMake(width-35,0,26,44);
        more.autoresizingMask = UIViewAutoresizingFlexibleLeftMargin;
        [header addSubview:more];
        [header addTarget:self action:@selector(selectTab:) forControlEvents:UIControlEventTouchUpInside];
    } else header.userInteractionEnabled = NO;
    return header;
}
- (CGFloat)tableView:(UITableView *)tableView heightForRowAtIndexPath:(NSIndexPath *)index {
    RFSearchSection *section = self.sections[index.section];
    RFSearchHit *hit = section.hits[index.row];
    BOOL join = section.kind == RFSearchCommunities && [self membership:hit].length;
    return RFRow(hit,section.kind,MAX(180,tableView.bounds.size.width),join).height;
}
- (UITableViewCell *)tableView:(UITableView *)tableView cellForRowAtIndexPath:(NSIndexPath *)index {
    RFSearchSection *section = self.sections[index.section];
    RFSearchHit *hit = section.hits[index.row];
    RFSearchCell *cell = [tableView dequeueReusableCellWithIdentifier:@"RFSearchResult" forIndexPath:index];
    NSURL *icon = hit.avatar;
    if (!icon && section.kind != RFSearchProfiles) {
        for (RFSearchHit *sub in self.pages[@(RFSearchCommunities)].hits) {
            if ([sub.name caseInsensitiveCompare:hit.name] == NSOrderedSame) { icon = sub.avatar; break; }
        }
        if (!icon) icon = [ApolloSubredditInfoCache.sharedCache cachedInfoForSubreddit:hit.name].iconURL;
    }
    NSString *membership = section.kind == RFSearchCommunities ? [self membership:hit] : nil;
    __weak RFRedditSearchController *weak = self;
    [cell showHit:hit kind:section.kind icon:icon membership:membership join:^(RFSearchHit *sub) {
        [weak joinHit:sub];
    }];
    return cell;
}
- (void)tableView:(UITableView *)tableView didSelectRowAtIndexPath:(NSIndexPath *)index {
    [tableView deselectRowAtIndexPath:index animated:YES];
    if (![self accept:self.revision]) return;
    RFSearchHit *hit = self.sections[index.section].hits[index.row];
    [self.field resignFirstResponder];
    NSURL *route = ApolloURLByConvertingResolvedURLToApolloScheme(hit.url);
    if (!route || !ApolloRouteURLThroughAppInScene(route,self.view.window.windowScene))
        ApolloPresentWebURLFromViewController(self,hit.url);
}
@end
