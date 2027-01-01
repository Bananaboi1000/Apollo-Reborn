// Keep Apollo's profile controller and its account, posts, comments, edit and
// saved-item routes. Only the signed-in user's portrait header changes.
#import <UIKit/UIKit.h>
#import <objc/message.h>
#import <objc/runtime.h>
#import "ApolloRedditFeed.h"
#import "ApolloDuoAccount.h"
#import "ApolloDuoSplitView.h"
#import "ApolloProfileEditorWebViewController.h"
#import "ApolloSwiftRuntime.h"
#import "ApolloUserProfileCache.h"

@protocol RFIdentity
@property(nonatomic,readonly) BOOL duoLandscape, settingsPreviewMode;
@property(nonatomic,readonly) CGFloat statCardsTrailingInset;
@property(nonatomic,readonly) NSInteger statLinkKarma, statCommentKarma;
@property(nonatomic,readonly) NSTimeInterval statCreatedUTC;
@property(nonatomic,readonly) NSString *username;
@property(nonatomic,readonly) UIImageView *snoovatarImageView, *avatarImageView;
@property(nonatomic,readonly) NSURL *currentProfileImageURL;
@property(nonatomic,readonly) UIViewController *hostViewController;
- (CGFloat)apollo_contentWidthForWidth:(CGFloat)width;
@end

static BOOL RFUseProfile(UIView<RFIdentity> *header) {
    return ApolloRedditFeedEnabled() && !header.settingsPreviewMode && !header.duoLandscape &&
        header.hostViewController && ApolloDuoSplitIsOwnAccountController(header.hostViewController);
}

// The selection belongs to one profile controller. Background page requests
// can read its immutable index without touching views or account information.
static char RFSelectionKey, RFRefreshKey;
NSInteger RFProfileListing(UIViewController *owner) {
    if (!owner || !ApolloRedditFeedEnabled()) return -1;
    NSNumber *index = objc_getAssociatedObject(owner,&RFSelectionKey);
    return index ? index.integerValue : -1;
}

static BOOL RFSelectListing(UIView<RFIdentity> *header, NSInteger index) {
    UIViewController *owner = header.hostViewController;
    SEL reload = @selector(refreshControlActivatedWithSender:);
    if (![owner respondsToSelector:reload]) return NO;
    UIView *ancestor = header.superview;
    while (ancestor && ![ancestor isKindOfClass:UITableView.class]) ancestor = ancestor.superview;
    UITableView *table = (UITableView *)ancestor;
    if (index >= 0 && (!table || ApolloDuoAccountIsOverviewTable(table))) return NO;
    if (index == 0 || index == 1) {
        Class client = NSClassFromString(@"RDKClient");
        SEL route = index == 0 ? @selector(submissionsByUserWithUsername:pagination:completion:)
                               : @selector(commentsByUserWithUsername:pagination:completion:);
        if (!client || !class_getInstanceMethod(client,route) ||
            !class_getInstanceVariable(owner.class, "pagination")) return NO;
    }
    RFProfileShowListing(table,index == 0 || index == 1);
    NSNumber *previous = objc_getAssociatedObject(owner,&RFSelectionKey);
    if (previous ? previous.integerValue == index : index < 0) return YES;
    objc_setAssociatedObject(owner,&RFSelectionKey,index < 0 ? nil : @(index),OBJC_ASSOCIATION_RETAIN);
    if (objc_getAssociatedObject(owner,&RFRefreshKey)) return YES;
    objc_setAssociatedObject(owner,&RFRefreshKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    __weak UIViewController *weakOwner = owner;
    dispatch_async(dispatch_get_main_queue(), ^{
        UIViewController *vc = weakOwner;
        if (!vc) return;
        objc_setAssociatedObject(vc,&RFRefreshKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        if (vc.isViewLoaded) ((void (*)(id,SEL,id))objc_msgSend)(vc,reload,nil);
    });
    return YES;
}

static UILabel *RFWhite(CGFloat size, BOOL heavy) {
    UILabel *v = [UILabel new];
    v.font = [UIFont systemFontOfSize:size weight:heavy ? UIFontWeightBold : UIFontWeightRegular];
    v.textColor = heavy ? UIColor.whiteColor : [UIColor colorWithWhite:.92 alpha:1];
    v.adjustsFontSizeToFitWidth = YES;
    v.minimumScaleFactor = .75;
    return v;
}

static NSString *RFKarma(NSInteger n) {
    if (n == -1) return @"–";
    if (n >= 1000000) return [NSString stringWithFormat:@"%.1fM", n / 1000000.0];
    if (n >= 10000) return [NSString stringWithFormat:@"%.0fK", n / 1000.0];
    return [NSNumberFormatter localizedStringFromNumber:@(n) numberStyle:NSNumberFormatterDecimalStyle];
}

static NSString *RFAccountAge(NSTimeInterval created) {
    if (created <= 0) return @"–";
    NSDate *date = [NSDate dateWithTimeIntervalSince1970:created];
    NSDateComponents *age = [NSCalendar.currentCalendar components:NSCalendarUnitYear|NSCalendarUnitMonth|NSCalendarUnitDay
        fromDate:date toDate:NSDate.date options:0];
    if (age.year > 0) return [NSString stringWithFormat:@"%ldy", (long)age.year];
    if (age.month > 0) return [NSString stringWithFormat:@"%ldmo", (long)age.month];
    return [NSString stringWithFormat:@"%ldd", (long)MAX(0, age.day)];
}

@interface RFProfile : UIView
@property(nonatomic,weak) UIView<RFIdentity> *header;
@property(nonatomic,strong) UIView *face, *tabs, *line, *rule;
@property(nonatomic,strong) CAGradientLayer *shade;
@property(nonatomic,strong) UILabel *name, *handle, *bio;
@property(nonatomic,strong) UIButton *account, *edit;
@property(nonatomic,strong) UIImageView *image;
@property(nonatomic,strong) NSArray<UILabel *> *numbers, *captions;
@property(nonatomic,strong) NSArray<UIView *> *bars;
@property(nonatomic,strong) NSArray<UIButton *> *choices;
@property(nonatomic,copy) NSURL *avatarURL;
@property(nonatomic,copy) NSString *user;
@property(nonatomic) NSInteger selection;
- (void)configure:(UIView<RFIdentity> *)header;
@end

@implementation RFProfile
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _face = [UIView new];
        [self addSubview:_face];
        _shade = [CAGradientLayer layer];
        _shade.colors = @[(id)[UIColor colorWithRed:.23 green:.40 blue:.68 alpha:1].CGColor,
                          (id)[UIColor colorWithRed:.07 green:.12 blue:.20 alpha:1].CGColor,
                          (id)UIColor.blackColor.CGColor];
        _shade.locations = @[@0, @.48, @.72];
        [_face.layer addSublayer:_shade];
        _image = [UIImageView new];
        _image.contentMode = UIViewContentModeScaleAspectFit;
        _image.tintColor = UIColor.whiteColor;
        _image.clipsToBounds = YES;
        [_face addSubview:_image];
        _name = RFWhite(23, YES);
        _handle = RFWhite(14, NO);
        _bio = RFWhite(13, NO);
        _bio.numberOfLines = 2;
        for (UIView *v in @[_name,_handle,_bio]) [_face addSubview:v];
        _edit = [UIButton buttonWithType:UIButtonTypeSystem];
        _edit.titleLabel.font = [UIFont systemFontOfSize:16 weight:UIFontWeightSemibold];
        [_edit setTitle:@"Edit" forState:UIControlStateNormal];
        [_edit setTitleColor:UIColor.whiteColor forState:UIControlStateNormal];
        [_edit addTarget:self action:@selector(editProfile) forControlEvents:UIControlEventTouchUpInside];
        [_face addSubview:_edit];
        _account = [UIButton buttonWithType:UIButtonTypeSystem];
        _account.backgroundColor = [UIColor colorWithRed:.80 green:.88 blue:1 alpha:.88];
        _account.layer.cornerRadius = 22;
        _account.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _account.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        [_account setTitleColor:UIColor.blackColor forState:UIControlStateNormal];
        [_account addTarget:self action:@selector(accounts) forControlEvents:UIControlEventTouchUpInside];
        [_face addSubview:_account];
        _rule = [UIView new];
        _rule.backgroundColor = [UIColor colorWithWhite:1 alpha:.19];
        [_face addSubview:_rule];
        _numbers = @[RFWhite(19,YES), RFWhite(19,YES), RFWhite(19,YES), RFWhite(19,YES)];
        _captions = @[RFWhite(12,NO), RFWhite(12,NO), RFWhite(12,NO), RFWhite(12,NO)];
        _bars = @[[UIView new], [UIView new], [UIView new]];
        for (NSUInteger i = 0; i < 4; ++i) {
            _captions[i].text = (@[@"Karma", @"Post karma", @"Comment karma", @"Account age"])[i];
            for (UILabel *v in @[_numbers[i], _captions[i]]) {
                v.textAlignment = NSTextAlignmentCenter;
                [_face addSubview:v];
            }
            if (i < 3) {
                _bars[i].backgroundColor = _rule.backgroundColor;
                [_face addSubview:_bars[i]];
            }
        }
        _tabs = [UIView new];
        _tabs.backgroundColor = UIColor.systemBackgroundColor;
        [self addSubview:_tabs];
        NSMutableArray *choices = [NSMutableArray array];
        for (NSString *title in @[@"Posts", @"Comments", @"About"]) {
            UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
            b.tag = choices.count;
            [b setTitle:title forState:UIControlStateNormal];
            b.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
            b.titleLabel.adjustsFontSizeToFitWidth = YES;
            [b addTarget:self action:@selector(choose:) forControlEvents:UIControlEventTouchUpInside];
            [_tabs addSubview:b];
            [choices addObject:b];
        }
        _choices = choices;
        _line = [UIView new];
        _line.backgroundColor = [UIColor colorWithRed:.13 green:.34 blue:.77 alpha:1];
        _line.userInteractionEnabled = NO;
        [_tabs addSubview:_line];
    }
    return self;
}
- (BOOL)pointInside:(CGPoint)point withEvent:(UIEvent *)event {
    // When showing About, Apollo's bio, social links and badge book are live.
    return (!self.face.hidden || CGRectContainsPoint(self.tabs.frame, point)) && [super pointInside:point withEvent:event];
}
- (void)editProfile { ApolloProfileEditorOpenFromViewController(self.header.hostViewController); }
- (void)accounts {
    id vc = self.header.hostViewController;
    SEL action = @selector(accountsBarButtonItemTappedWithSender:);
    if ([vc respondsToSelector:action])
        ((void (*)(id,SEL,id))objc_msgSend)(vc, action, ApolloObjectIvar(vc, "accountsBarButtonItem") ?: self.account);
}
- (void)choose:(UIButton *)button {
    if (button.tag == self.selection && RFProfileListing(self.header.hostViewController) == self.selection) return;
    self.selection = button.tag;
    self.face.hidden = self.selection == 2;
    [self setNeedsLayout];
    if (!RFSelectListing(self.header,button.tag) && button.tag < 2)
        ApolloDuoAccountOpenShortcut(self.header.hostViewController,button.currentTitle);
}
- (void)configure:(UIView<RFIdentity> *)header {
    self.header = header;
    NSString *user = header.username;
    if (![user isEqualToString:self.user]) {
        self.user = user;
        self.avatarURL = nil;
        self.image.image = nil;
    }
    NSInteger selected = RFProfileListing(header.hostViewController);
    self.selection = selected >= 0 ? selected : 0;
    self.face.hidden = self.selection == 2;
    RFSelectListing(header,self.selection);
    ApolloUserProfileCache *cache = [ApolloUserProfileCache sharedCache];
    ApolloUserProfileInfo *profile = [cache cachedInfoForUsername:user];
    self.name.text = profile.displayName.length ? profile.displayName : user;
    self.handle.text = [@"u/" stringByAppendingString:user];
    self.bio.text = profile.aboutText;
    BOOL switchable = [header.hostViewController respondsToSelector:@selector(accountsBarButtonItemTappedWithSender:)];
    self.account.enabled = switchable;
    [self.account setTitle:[self.handle.text stringByAppendingString:switchable ? @"  ⌄" : @""] forState:UIControlStateNormal];
    NSInteger a = header.statLinkKarma, b = header.statCommentKarma;
    self.numbers[0].text = RFKarma(a == -1 || b == -1 ? -1 : a + b);
    self.numbers[1].text = RFKarma(a);
    self.numbers[2].text = RFKarma(b);
    self.numbers[3].text = RFAccountAge(header.statCreatedUTC);
    NSURL *url = header.currentProfileImageURL;
    BOOL snoo = url && [url isEqual:profile.snoovatarURL];
    self.image.image = (url ? [cache cachedImageForURL:url] : nil) ?:
        (snoo ? header.snoovatarImageView.image : header.avatarImageView.image) ?: [UIImage systemImageNamed:@"person.crop.circle.fill"];
    if (url && ![url isEqual:self.avatarURL]) {
        self.avatarURL = url;
        __weak RFProfile *weak = self;
        [cache requestImageForURL:url completion:^(UIImage *image) {
            RFProfile *p = weak;
            if (image && [url isEqual:p.avatarURL] && [user isEqualToString:p.user]) p.image.image = image;
        }];
    }
    self.image.layer.cornerRadius = snoo ? 0 : 100;
    [self setNeedsLayout];
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds), h = CGRectGetHeight(self.bounds) - 46;
    CGFloat right = [self.header apollo_contentWidthForWidth:w];
    if (right < 180 || right > w) right = w;
    CGFloat pad = 16, span = right - 2 * pad;
    self.face.frame = CGRectMake(0, 0, w, h);
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    self.shade.frame = self.face.bounds;
    [CATransaction commit];
    CGFloat top = MAX(10, self.safeAreaInsets.top + 5);
    CGFloat end = h - (self.bio.text.length ? 188 : 156);
    BOOL room = end > top + 120;
    self.account.hidden = !room;
    self.account.frame = CGRectMake(pad, top, MIN(span, ceil(self.account.titleLabel.intrinsicContentSize.width) + 34), 44);
    CGFloat size = MIN(126, MAX(44, end - top - (room ? 54 : 4)));
    self.image.frame = CGRectMake(pad, end - size, size, size);
    if (self.image.layer.cornerRadius > 0) self.image.layer.cornerRadius = size * .5;
    CGFloat name = MIN(span - 60, ceil(self.name.intrinsicContentSize.width));
    self.name.frame = CGRectMake(pad, end + 4, name, 35);
    self.edit.frame = CGRectMake(pad + name + 5, end, 54, 44);
    self.handle.frame = CGRectMake(pad, end + 42, span, 22);
    self.bio.frame = CGRectMake(pad, end + 65, span, 36);
    self.rule.frame = CGRectMake(pad, h - 78, span, .5);
    CGFloat step = (right - 12) / 4;
    for (NSUInteger i = 0; i < 4; ++i) {
        self.numbers[i].frame = CGRectMake(8 + i*step, h - 66, step - 4, 26);
        self.captions[i].frame = CGRectMake(8 + i*step, h - 40, step - 4, 20);
        if (i < 3) self.bars[i].frame = CGRectMake(6 + (i+1)*step, h - 66, .5, 46);
    }
    self.tabs.frame = CGRectMake(0, h, w, 46);
    for (UIButton *button in self.choices) {
        button.frame = CGRectMake(button.tag * right/3, 0, right/3, 46);
        BOOL active = self.selection == button.tag;
        button.accessibilityTraits = UIAccessibilityTraitButton | (active ? UIAccessibilityTraitSelected : 0);
        [button setTitleColor:active ? UIColor.labelColor : UIColor.secondaryLabelColor forState:UIControlStateNormal];
        if (active) {
            CGFloat len = MIN(right/3-8, ceil(button.titleLabel.intrinsicContentSize.width)+8);
            self.line.frame = CGRectMake(floor(CGRectGetMidX(button.frame) - len/2), 44, len, 2);
        }
    }
}
@end

static char RFProfileKey;
%hook ApolloProfileHeaderView
- (CGFloat)preferredHeightForWidth:(CGFloat)width {
    CGFloat native = %orig;
    return RFUseProfile((UIView<RFIdentity> *)self) ? MAX(300, native) + 46 : native;
}
- (void)layoutSubviews {
    %orig;
    UIView<RFIdentity> *header = (UIView<RFIdentity> *)self;
    RFProfile *profile = objc_getAssociatedObject(header, &RFProfileKey);
    if (!RFUseProfile(header) || !header.username.length || CGRectGetHeight(header.bounds) < 290 ||
        CGRectGetWidth(header.bounds) < 190) {
        if (profile && (!ApolloRedditFeedEnabled() || header.duoLandscape || !header.username.length))
            RFSelectListing(header,-1);
        [profile removeFromSuperview];
        return;
    }
    if (!profile) {
        profile = [RFProfile new];
        objc_setAssociatedObject(header, &RFProfileKey, profile, OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (!CGRectEqualToRect(profile.frame,header.bounds)) profile.frame = header.bounds;
    if (profile.superview != header) [header addSubview:profile];
    [profile configure:header];
}
%end
