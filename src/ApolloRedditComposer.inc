// The native composer continues to own the draft, attachments, limits and
// submission. Only decorate the subreddit form. Replies and DMs use a different VC.
#import <SafariServices/SafariServices.h>
#import <objc/message.h>
#import "ApolloSubredditInfoCache.h"
#import "ApolloUserProfileCache.h"
#include "ApolloCommunityLayout.h"

static char RFFormKey, RFFormOriginalTitleKey, RFFormFlairKey, RFFormSkipKey;

static NSString *RFPostingDestination(UIViewController *vc) {
    id sub = ApolloObjectIvar(vc,"subreddit");
    NSString *slug = ApolloSendObject(sub,@selector(name));
    if (![slug isKindOfClass:NSString.class] || !slug.length)
        slug = ApolloReadSwiftStringIvar(vc,"subredditName");
    if ([slug hasPrefix:@"r/"]) slug = [slug substringFromIndex:2];
    if (!slug.length || [slug hasPrefix:@"u_"] || [slug containsString:@"/"]) return nil;
    return slug;
}
static UIView *RFDescendant(UIView *v, Class type) {
    if ([v isKindOfClass:type]) return v;
    for (UIView *child in v.subviews) {
        UIView *found = RFDescendant(child,type);
        if (found) return found;
    }
    return nil;
}
static NSString *RFMediaTitle(UISegmentedControl *types, NSInteger i) {
    if (i < 0 || i >= (NSInteger)types.numberOfSegments) return nil;
    return [[types titleForSegmentAtIndex:i] lowercaseString];
}
static BOOL RFPhotoMode(NSString *mode) {
    return [@[@"media",@"image",@"photo",@"photos",@"video"] containsObject:mode ?: @""];
}
static BOOL RFIsChooser(UITableViewCell *cell) {
    if (![cell.reuseIdentifier isEqualToString:@"BasicCell"]) return NO;
    UILabel *label = (UILabel *)RFDescendant(cell.contentView,UILabel.class);
    NSString *s = label.text.lowercaseString;
    return [@[@"choose media",@"choose photos",@"choose photo",@"choose from photos",@"add photos"] containsObject:s ?: @""];
}

@interface RFComposerControls : NSObject
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) UITableView *table;
@property(nonatomic,weak) UISegmentedControl *types;
@property(nonatomic,weak) UIBarButtonItem *next;
@property(nonatomic,strong) UIView *oldTitle, *footer;
@property(nonatomic,strong) UIButton *rules, *destination, *more;
@property(nonatomic,strong) UIView *navigation;
@property(nonatomic,strong) UIVisualEffectView *dock;
@property(nonatomic,strong) UIScrollView *strip;
@property(nonatomic,strong) NSArray<UIButton *> *buttons;
@property(nonatomic,copy) NSArray<NSString *> *modes;
@property(nonatomic,copy) NSString *slug;
@property(nonatomic) BOOL appearanceQueued;
@property(nonatomic) BOOL reviewOpen;
- (void)update;
- (void)restyleCells;
@end

@implementation RFComposerControls
- (instancetype)init {
    if ((self = [super init])) {
        _rules = [UIButton buttonWithType:UIButtonTypeSystem];
        _rules.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        _rules.titleLabel.adjustsFontSizeToFitWidth = YES;
        _rules.titleLabel.minimumScaleFactor = .73;
        NSString *lead = @"Remember to follow ";
        NSMutableAttributedString *line = [[NSMutableAttributedString alloc] initWithString:
            [lead stringByAppendingString:@"community rules"] attributes:@{
            NSFontAttributeName:[UIFont systemFontOfSize:15], NSForegroundColorAttributeName:UIColor.systemBlueColor}];
        [line addAttribute:NSForegroundColorAttributeName value:UIColor.secondaryLabelColor range:NSMakeRange(0,lead.length)];
        [_rules setAttributedTitle:line forState:UIControlStateNormal];
        [_rules addTarget:self action:@selector(showRules) forControlEvents:UIControlEventTouchUpInside];
        _destination = [UIButton buttonWithType:UIButtonTypeSystem];
        _destination.layer.cornerRadius = 19;
        _destination.backgroundColor = UIColor.tertiarySystemFillColor;
        _destination.titleLabel.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
        _destination.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _destination.titleLabel.adjustsFontSizeToFitWidth = YES;
        _destination.titleLabel.minimumScaleFactor = .72;
        _destination.tintColor = UIColor.labelColor;
        [_destination addTarget:self action:@selector(options:) forControlEvents:UIControlEventTouchUpInside];
        _more = [UIButton buttonWithType:UIButtonTypeSystem];
        _more.accessibilityLabel = @"Post options";
        [_more setImage:[UIImage systemImageNamed:@"ellipsis"] forState:UIControlStateNormal];
        _more.tintColor = UIColor.labelColor;
        [_more addTarget:self action:@selector(options:) forControlEvents:UIControlEventTouchUpInside];
        _navigation = [[UIView alloc] initWithFrame:CGRectMake(0,0,220,44)];
        [_navigation addSubview:_destination];
        [_navigation addSubview:_more];
        _dock = [[UIVisualEffectView alloc] initWithEffect:[UIBlurEffect effectWithStyle:UIBlurEffectStyleSystemThinMaterial]];
        _dock.layer.cornerRadius = 24;
        _dock.clipsToBounds = YES;
        _dock.layer.borderWidth = .5;
        _dock.layer.borderColor = UIColor.separatorColor.CGColor;
        _strip = [UIScrollView new];
        _strip.showsHorizontalScrollIndicator = NO;
        _strip.autoresizingMask = UIViewAutoresizingFlexibleWidth | UIViewAutoresizingFlexibleHeight;
        [_dock.contentView addSubview:_strip];
        _footer = [[UIView alloc] initWithFrame:CGRectMake(0,0,1,68)];
    }
    return self;
}
- (void)showRules {
    UIViewController *vc = self.owner;
    if (!vc.viewIfLoaded.window || vc.presentedViewController || ![self.slug isEqualToString:RFPostingDestination(vc)]) return;
    NSURL *url = [[[NSURL URLWithString:@"https://www.reddit.com/r/"] URLByAppendingPathComponent:self.slug]
        URLByAppendingPathComponent:@"about/rules/"];
    if (url) [vc presentViewController:[[SFSafariViewController alloc] initWithURL:url] animated:YES completion:nil];
}
- (void)useOriginal {
    UIViewController *vc = self.owner;
    objc_setAssociatedObject(vc,&RFFormSkipKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    self.types.alpha = 1;
    self.types.accessibilityElementsHidden = NO;
    if (vc.navigationItem.titleView == self.navigation) vc.navigationItem.titleView = self.oldTitle;
    if (self.next.target == self) {
        self.next.title = objc_getAssociatedObject(self.next,&RFFormOriginalTitleKey) ?: @"Post";
        self.next.target = vc;
        self.next.action = @selector(postButtonTapped:);
    }
    [self.dock removeFromSuperview];
    [self.rules removeFromSuperview];
    if (self.table.tableFooterView == self.footer) self.table.tableFooterView = nil;
    self.table.separatorStyle = UITableViewCellSeparatorStyleSingleLine;
    self.table.backgroundColor = UIColor.systemGroupedBackgroundColor;
    for (UITableViewCell *cell in self.table.visibleCells) {
        UILabel *flair = objc_getAssociatedObject(cell,&RFFormFlairKey);
        if (flair) {
            [flair removeFromSuperview];
            cell.contentView.alpha = 1;
            objc_setAssociatedObject(cell,&RFFormFlairKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
    }
    objc_setAssociatedObject(vc,&RFFormKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    // Leave the editing cells and their text in place.
    [vc.view setNeedsLayout];
}
- (void)options:(UIButton *)button {
    if (self.owner.presentedViewController) return;
    NSString *title = [@"r/" stringByAppendingString:self.slug];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:title message:nil preferredStyle:UIAlertControllerStyleActionSheet];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Community rules" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *a) { [self showRules]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Use Apollo controls for this draft" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *a) { [self useOriginal]; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Cancel" style:UIAlertActionStyleCancel handler:nil]];
    sheet.popoverPresentationController.sourceView = button;
    sheet.popoverPresentationController.sourceRect = button.bounds;
    [self.owner presentViewController:sheet animated:YES completion:nil];
}
- (void)review:(UIBarButtonItem *)item {
    UIViewController *vc = self.owner;
    NSString *slug = RFPostingDestination(vc);
    if (self.reviewOpen || !vc.viewIfLoaded.window || vc.presentedViewController || vc.transitionCoordinator ||
        !item.enabled || self.next != item || item.target != self || ![self.slug isEqualToString:slug]) return;
    NSString *title = nil;
    UITextView *titleField = (UITextView *)RFDescendant([self.table cellForRowAtIndexPath:
        [NSIndexPath indexPathForRow:0 inSection:0]].contentView,UITextView.class);
    if (titleField.text.length) title = titleField.text;
    NSString *prompt = [NSString stringWithFormat:@"Post to r/%@?",slug];
    UIAlertController *sheet = [UIAlertController alertControllerWithTitle:prompt message:title
        preferredStyle:UIAlertControllerStyleAlert];
    self.reviewOpen = YES;
    __weak RFComposerControls *weak = self;
    [sheet addAction:[UIAlertAction actionWithTitle:@"Keep editing" style:UIAlertActionStyleCancel
        handler:^(__unused UIAlertAction *a) { weak.reviewOpen = NO; }]];
    [sheet addAction:[UIAlertAction actionWithTitle:@"Post" style:UIAlertActionStyleDefault
        handler:^(__unused UIAlertAction *a) {
            RFComposerControls *form = weak;
            form.reviewOpen = NO;
            if (!form || !vc.viewIfLoaded.window || form.next != item || !item.enabled || item.target != form ||
                ![slug isEqualToString:RFPostingDestination(vc)]) return;
            // This is the only publishing path. Run the storyboard Post action
            // once, letting Apollo validate the title, flair, media and permissions.
            [UIApplication.sharedApplication sendAction:@selector(postButtonTapped:) to:vc from:item forEvent:nil];
        }]];
    [vc presentViewController:sheet animated:YES completion:nil];
}
- (void)activate:(UIButton *)sender {
    UISegmentedControl *seg = self.types;
    if (!seg || !self.owner.viewIfLoaded.window || self.owner.presentedViewController) return;
    if (sender.tag < 0) {
        [self.owner.view endEditing:YES];
        return;
    }
    NSInteger i = sender.tag;
    if (i >= (NSInteger)seg.numberOfSegments || !seg.enabled || ![seg isEnabledForSegmentAtIndex:i]) return;
    NSString *kind = RFMediaTitle(seg,i);
    if (i >= (NSInteger)self.modes.count || ![kind isEqualToString:self.modes[i]]) return;
    BOOL media = RFPhotoMode(kind);
    if (i != seg.selectedSegmentIndex) {
        seg.selectedSegmentIndex = i;
        [seg sendActionsForControlEvents:UIControlEventValueChanged];
        [self.owner.view setNeedsLayout];
    }
    if (!media) return;
    // Only invoke a positively identified, currently visible picker row.
    // Never guess at a row number, especially in a draft with existing media.
    dispatch_async(dispatch_get_main_queue(), ^{
        if (self.owner.presentedViewController || !self.owner.viewIfLoaded.window ||
            objc_getAssociatedObject(self.owner,&RFFormKey) != self ||
            seg != self.types || i != seg.selectedSegmentIndex) return;
        UITableView *table = self.table;
        [table layoutIfNeeded];
        for (UITableViewCell *cell in table.visibleCells) {
            NSIndexPath *path = [table indexPathForCell:cell];
            if (path && path.section == 0 && RFIsChooser(cell) &&
                [table.delegate respondsToSelector:@selector(tableView:didSelectRowAtIndexPath:)]) {
                [table.delegate tableView:table didSelectRowAtIndexPath:path];
                break;
            }
        }
    });
}
- (void)installDock:(UIView *)root {
    if (self.dock.superview == root) return;
    if (@available(iOS 15.0, *)) {} else { return; }
    [root addSubview:self.dock];
    self.dock.translatesAutoresizingMaskIntoConstraints = NO;
    UILayoutGuide *safe = root.safeAreaLayoutGuide;
    NSLayoutConstraint *wide = [self.dock.widthAnchor constraintEqualToAnchor:safe.widthAnchor constant:-32];
    wide.priority = UILayoutPriorityDefaultHigh;
    [NSLayoutConstraint activateConstraints:@[
        [self.dock.heightAnchor constraintEqualToConstant:48],
        [self.dock.centerXAnchor constraintEqualToAnchor:safe.centerXAnchor],
        [self.dock.widthAnchor constraintLessThanOrEqualToConstant:500], wide,
        [self.dock.bottomAnchor constraintEqualToAnchor:root.keyboardLayoutGuide.topAnchor constant:-8]
    ]];
}
- (void)populateDock:(NSArray<NSString *> *)modes {
    if (![modes isEqualToArray:self.modes]) {
        self.modes = modes;
        for (UIButton *b in self.buttons) [b removeFromSuperview];
        NSMutableArray *buttons = [NSMutableArray new];
        // Never invent submission modes: only mirror the ones on this sheet.
        for (NSInteger rank = 0; rank <= 5; rank++) {
            for (NSInteger i = 0; i < (NSInteger)modes.count; i++) {
                NSString *s = modes[i];
                NSInteger order = [s isEqualToString:@"link"] ? 0 : RFPhotoMode(s) ? 1 :
                    [s isEqualToString:@"text"] ? 2 : [s isEqualToString:@"poll"] ? 3 : 4;
                if (rank == 5) { if (i) break; order = 5; }
                if (order != rank) continue;
                UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
                b.tag = rank == 5 ? -1 : i;
                NSArray *symbols = @[@"link",@"photo.on.rectangle",@"text.alignleft",@"list.bullet",@"square.and.pencil",@"keyboard.chevron.compact.down"];
                UIImage *image = [UIImage systemImageNamed:symbols[rank]
                    withConfiguration:[UIImageSymbolConfiguration configurationWithPointSize:18 weight:UIImageSymbolWeightSemibold]];
                if (rank == 4 || !image)
                    [b setTitle:rank == 5 ? @"Done" : s.capitalizedString forState:UIControlStateNormal];
                else [b setImage:image forState:UIControlStateNormal];
                b.accessibilityLabel = rank == 5 ? @"Dismiss keyboard" : rank == 1 ? @"Add media" : s.capitalizedString;
                [b addTarget:self action:@selector(activate:) forControlEvents:UIControlEventTouchUpInside];
                [self.strip addSubview:b];
                [buttons addObject:b];
            }
        }
        self.buttons = buttons;
    }
    CGFloat w = CGRectGetWidth(self.dock.bounds);
    if (w < 1) w = MAX(100,MIN(500,CGRectGetWidth(self.owner.view.safeAreaLayoutGuide.layoutFrame)-32));
    RFComposeGeometry geometry = RFComposeMetrics(w+(w < 268 ? 16 : 32),0,(int)self.buttons.count);
    CGFloat each = geometry.button;
    CGFloat origin = MAX(0,(w-geometry.content)/2);
    self.strip.frame = CGRectMake(0,0,w,48);
    NSUInteger i = 0;
    for (UIButton *b in self.buttons) {
        b.frame = CGRectMake(origin + i++*each,0,each,48);
        BOOL selected = b.tag >= 0 && b.tag == self.types.selectedSegmentIndex;
        b.enabled = b.tag < 0 || (b.tag < (NSInteger)self.types.numberOfSegments && self.types.enabled && [self.types isEnabledForSegmentAtIndex:b.tag]);
        b.tintColor = selected ? UIColor.systemBlueColor : UIColor.labelColor;
        b.accessibilityTraits = UIAccessibilityTraitButton | (selected ? UIAccessibilityTraitSelected : 0);
    }
    self.strip.contentSize = CGSizeMake(MAX(w, i * each),48);
}
- (void)restyleCells {
    UITableView *table = self.table;
    for (UITableViewCell *cell in table.visibleCells) {
        NSIndexPath *path = [table indexPathForCell:cell];
        if (!path) continue;
        cell.backgroundColor = UIColor.systemBackgroundColor;
        cell.contentView.backgroundColor = UIColor.systemBackgroundColor;
        // Format the native TitleCell itself, with no second draft or delegate.
        if ([cell.reuseIdentifier isEqualToString:@"TitleCell"]) {
            UITextView *field = (UITextView *)RFDescendant(cell.contentView,UITextView.class);
            if (field && !field.markedTextRange) {
                UIFont *display = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleTitle2]
                    scaledFontForFont:[UIFont systemFontOfSize:23 weight:UIFontWeightBold] maximumPointSize:33];
                if (![field.font isEqual:display]) field.font = display;
                field.backgroundColor = UIColor.clearColor;
                UIColor *ink = ApolloReadBoolIvar(self.owner,"titleTextViewShowingPlaceholder",NO) ?
                    UIColor.secondaryLabelColor : UIColor.labelColor;
                if (![field.textColor isEqual:ink]) field.textColor = ink;
            }
            UIView *body = [cell.contentView viewWithTag:0xA901B0F];
            body.backgroundColor = UIColor.systemBackgroundColor;
            [body viewWithTag:0xA901B12].hidden = YES;
            [body viewWithTag:0xA901B11].hidden = YES;
            UILabel *label = (UILabel *)[body viewWithTag:0xA901B10];
            if ([label isKindOfClass:UILabel.class] && [label.text isEqualToString:@"Text (optional)"])
                label.text = @"body text (optional)";
        }
        if (![cell.reuseIdentifier isEqualToString:@"BasicCell"]) continue;
        UILabel *primary = (UILabel *)RFDescendant(cell.contentView,UILabel.class);
        UILabel *chip = objc_getAssociatedObject(cell,&RFFormFlairKey);
        NSString *text = primary.text.lowercaseString;
        BOOL isFlair = path.section > 0 && ([text isEqualToString:@"set flair"] ||
            [text isEqualToString:@"add flair"] || [text isEqualToString:@"select flair"]);
        if (!isFlair && chip) {
            cell.contentView.alpha = 1;
            [chip removeFromSuperview];
            objc_setAssociatedObject(cell,&RFFormFlairKey,nil,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        }
        if (isFlair) {
            if (!chip) {
                chip = [UILabel new];
                chip.text = @"Add flair  ⌄";
                chip.textAlignment = NSTextAlignmentCenter;
                chip.font = [UIFont systemFontOfSize:14 weight:UIFontWeightSemibold];
                chip.layer.borderWidth = 1;
                chip.layer.cornerRadius = 16;
                chip.isAccessibilityElement = NO;
                [cell addSubview:chip];
                objc_setAssociatedObject(cell,&RFFormFlairKey,chip,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
            }
            chip.layer.borderColor = UIColor.secondaryLabelColor.CGColor;
            chip.frame = CGRectMake(12,MAX(1,(CGRectGetHeight(cell.bounds)-34)/2),112,34);
            cell.contentView.alpha = .02;
            // Let the original row and its accessibility action open Apollo's picker.
        } else if (RFIsChooser(cell)) {
            primary.font = [UIFont systemFontOfSize:15 weight:UIFontWeightSemibold];
            primary.textColor = UIColor.labelColor;
            cell.tintColor = UIColor.labelColor;
        } else if ([text isEqualToString:@"text (optional)"]) {
            primary.textColor = UIColor.secondaryLabelColor;
        }
    }
}
- (void)update {
    UIViewController *vc = self.owner;
    UITableView *table = self.table;
    UISegmentedControl *types = self.types;
    NSString *slug = RFPostingDestination(vc);
    if (!slug || !types.superview || !table || !vc.viewIfLoaded.window) return;
    NSMutableArray *modes = [NSMutableArray new];
    for (NSInteger i = 0; i < (NSInteger)types.numberOfSegments; i++) {
        NSString *s = RFMediaTitle(types,i);
        if (!s.length) { [self useOriginal]; return; }
        [modes addObject:s];
    }
    if (modes.count < 1) return;
    if (!self.slug || ![self.slug isEqualToString:slug]) {
        self.slug = slug;
        [self.destination setTitle:[NSString stringWithFormat:@"  r/%@  ⌄  ",slug] forState:UIControlStateNormal];
        ApolloSubredditInfo *info = [ApolloSubredditInfoCache.sharedCache cachedInfoForSubreddit:slug];
        UIImage *image = info.iconURL ? [ApolloUserProfileCache.sharedCache cachedImageForURL:info.iconURL] : nil;
        if (image) {
            UIGraphicsImageRenderer *render = [[UIGraphicsImageRenderer alloc] initWithSize:CGSizeMake(20,20)];
            UIImage *small = [render imageWithActions:^(__unused UIGraphicsImageRendererContext *ctx) {
                [[UIBezierPath bezierPathWithOvalInRect:CGRectMake(0,0,20,20)] addClip];
                [image drawInRect:CGRectMake(0,0,20,20)];
            }];
            [self.destination setImage:[small imageWithRenderingMode:UIImageRenderingModeAlwaysOriginal] forState:UIControlStateNormal];
        } else [self.destination setImage:nil forState:UIControlStateNormal];
    }
    if (self.rules.superview != types.superview) [types.superview addSubview:self.rules];
    CGRect row = CGRectInset(types.frame,9,0);
    self.rules.frame = row;
    types.alpha = 0;
    types.accessibilityElementsHidden = YES;
    if (!table.hidden && vc.navigationItem.titleView != self.navigation) {
        self.oldTitle = vc.navigationItem.titleView;
        vc.navigationItem.titleView = self.navigation;
    }
    CGFloat navWidth = CGRectGetWidth(vc.navigationController.navigationBar.safeAreaLayoutGuide.layoutFrame);
    CGFloat wanted = MAX(96,MIN(navWidth-145,285));
    if (fabs(self.destination.frame.size.width + (self.more.hidden ? 0 : 48) - wanted) > .5)
        self.navigation.bounds = CGRectMake(0,0,wanted,44);
    self.more.hidden = wanted < 155;
    self.more.frame = CGRectMake(wanted-44,0,44,44);
    self.destination.frame = CGRectMake(0,3,wanted-(self.more.hidden ? 0 : 48),38);
    UIBarButtonItem *post = ApolloSendObject(vc,@selector(postBarButtonItem));
    if ([post isKindOfClass:UIBarButtonItem.class] && post.target == vc &&
        post.action == @selector(postButtonTapped:) && !post.customView && [vc respondsToSelector:post.action]) {
        self.next = post;
        objc_setAssociatedObject(post,&RFFormOriginalTitleKey,post.title,OBJC_ASSOCIATION_COPY_NONATOMIC);
        post.target = self;
        post.action = @selector(review:);
        post.title = @"Next";
    }
    vc.view.backgroundColor = UIColor.systemBackgroundColor;
    table.backgroundColor = UIColor.systemBackgroundColor;
    if (table.separatorStyle != UITableViewCellSeparatorStyleNone) table.separatorStyle = UITableViewCellSeparatorStyleNone;
    if (!table.tableFooterView) table.tableFooterView = self.footer;
    [self installDock:vc.view];
    [self populateDock:modes];
    [self restyleCells];
}
@end

static void RFStylePostForm(UIViewController *vc) {
    if (!vc.viewIfLoaded.window || objc_getAssociatedObject(vc,&RFFormSkipKey)) return;
    RFComposerControls *form = objc_getAssociatedObject(vc,&RFFormKey);
    if (!ApolloRedditFeedEnabled()) {
        if (form) [form useOriginal];
        return;
    }
    if (!RFPostingDestination(vc).length) return;
    UISegmentedControl *types = ApolloObjectIvar(vc,"postTypeSegmentedControl");
    UITableView *table = ApolloSendObject(vc,@selector(tableView));
    if (![table isKindOfClass:UITableView.class] || ![types isKindOfClass:UISegmentedControl.class] ||
        !types.superview || types.numberOfSegments < 1 || CGRectGetWidth(types.bounds) < 150) return;
    if (!form) {
        form = [RFComposerControls new];
        form.owner = vc;
        objc_setAssociatedObject(vc,&RFFormKey,form,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    form.table = table;
    form.types = types;
    if (form.appearanceQueued) return;
    form.appearanceQueued = YES;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (vc.viewIfLoaded.window && objc_getAssociatedObject(vc,&RFFormKey) == form) [form update];
        form.appearanceQueued = NO;
    });
}
