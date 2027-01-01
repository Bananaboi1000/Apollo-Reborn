// Apollo builds a discussion as optional media, a separate details node, then
// replies. Put the identity/title in the table's scrolling header so media,
// galleries, body links, polls and the original reply nodes stay interactive.
#import "ApolloDuoRail.h"

static char RFThreadKey, RFThreadLiftKey, RFThreadMeasureKey, RFThreadStyleKey, RFReplyKey;

static UIViewController *RFThreadOwner(UIView *view) {
    for (UIResponder *r = view; r; r = r.nextResponder)
        if ([r isKindOfClass:ApolloClassCommentsViewController]) return (UIViewController *)r;
    return nil;
}

static NSString *RFString(id object, SEL key) {
    id raw = ApolloSendObject(object, key);
    return [raw isKindOfClass:NSString.class] ? raw : nil;
}

// Ask the native sheet for the actions allowed on this exact post/comment.
// Showing the real sheet is preferable when the requested action is absent.
static void RFThreadMenu(id target, id anchor, SEL selector, UIButton *source, RFAction action) {
    if (!source.window || ![target respondsToSelector:selector]) return;
    dispatch_block_t present = ^{
        ((void (*)(id, SEL, id))objc_msgSend)(target, selector, anchor ?: source);
    };
    if (action == RFMore) {
        ApolloNativeActionMenuPresentFromPoint(source, CGPointMake(CGRectGetMidX(source.bounds),
            CGRectGetMidY(source.bounds)),target,present);
        return;
    }
    id sheet = ApolloNativeActionMenuCaptureController(source,present);
    if (!sheet) return;
    uint16_t kind = 12;
    if (action == RFUp) kind = ApolloNativeActionMenuHasAction(sheet,4) ? 4 : 3;
    if (action == RFDown) kind = ApolloNativeActionMenuHasAction(sheet,6) ? 6 : 5;
    if (action == RFCrosspost) kind = 1;
    if (action == RFShare) kind = ApolloNativeActionMenuHasAction(sheet,15) ? 15 : 207;
    if (ApolloNativeActionMenuHasAction(sheet,kind)) ApolloNativeActionMenuInvokeAction(sheet,kind);
    else present();
}

static void RFPostAction(UIViewController *owner, id cell, UIButton *source, RFAction action) {
    if (!owner || !source.window) return;
    id native = ApolloObjectIvar(cell, "quickBarNode");
    const char *control = action == RFUp ? "upvoteButton" : action == RFDown ? "downvoteButton" :
        action == RFComments ? "replyButton" : action == RFShare ? "shareButton" : NULL;
    if (native && control && RFTap(ApolloObjectIvar(native,control))) return;
    RFThreadMenu(owner,ApolloObjectIvar(owner,"moreOptionsBarButtonItem"),
        @selector(moreOptionsBarButtonItemTappedWithSender:),source,action);
}

@interface RFDiscussionHeading : UIView
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) id cell;
@property(nonatomic,strong) UIImageView *icon;
@property(nonatomic,strong) UIButton *community, *author, *more;
@property(nonatomic,strong) UILabel *title, *flair;
@property(nonatomic,strong) UIView *nativeBanner;
@property(nonatomic) CGFloat columnX;
- (CGFloat)update:(id)link width:(CGFloat)width;
@end

@implementation RFDiscussionHeading
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        self.backgroundColor = UIColor.systemBackgroundColor;
        self.autoresizingMask = UIViewAutoresizingFlexibleWidth;
        _icon = [UIImageView new];
        _icon.contentMode = UIViewContentModeScaleAspectFill;
        _icon.layer.cornerRadius = 16;
        _icon.clipsToBounds = YES;
        _icon.tintColor = UIColor.systemOrangeColor;
        [self addSubview:_icon];
        _community = [UIButton buttonWithType:UIButtonTypeSystem];
        _author = [UIButton buttonWithType:UIButtonTypeSystem];
        _more = [UIButton buttonWithType:UIButtonTypeSystem];
        for (UIButton *b in @[_community, _author]) {
            b.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
            b.titleLabel.font = [UIFont systemFontOfSize:13 weight:b == _author ? UIFontWeightRegular : UIFontWeightSemibold];
            [b setTitleColor:b == _author ? UIColor.secondaryLabelColor : ApolloRedditFeedInk() forState:UIControlStateNormal];
            b.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
            [b addTarget:self action:@selector(visit:) forControlEvents:UIControlEventTouchUpInside];
            [self addSubview:b];
        }
        _more.accessibilityLabel = @"Post options";
        _more.tintColor = ApolloRedditFeedInk();
        [_more setImage:RFIcon(RFMore, NO) forState:UIControlStateNormal];
        [_more addTarget:self action:@selector(options:) forControlEvents:UIControlEventTouchUpInside];
        [self addSubview:_more];
        _title = [UILabel new];
        _title.numberOfLines = 0;
        _title.textColor = ApolloRedditFeedInk();
        _title.font = [[UIFontMetrics metricsForTextStyle:UIFontTextStyleHeadline]
            scaledFontForFont:[UIFont systemFontOfSize:17 weight:UIFontWeightSemibold]];
        _title.adjustsFontForContentSizeCategory = YES;
        _title.accessibilityTraits = UIAccessibilityTraitHeader;
        [self addSubview:_title];
        _flair = [UILabel new];
        _flair.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
        _flair.backgroundColor = UIColor.secondarySystemFillColor;
        _flair.textColor = UIColor.labelColor;
        _flair.textAlignment = NSTextAlignmentCenter;
        _flair.layer.cornerRadius = 10;
        _flair.clipsToBounds = YES;
        [self addSubview:_flair];
    }
    return self;
}
- (void)visit:(UIButton *)sender {
    id info = ApolloObjectIvar(self.cell,"postInfoNode");
    id node = ApolloObjectIvar(info, sender == self.author ? "authorButtonNode" : "subredditButtonNode");
    if (!RFTap(node)) [self options:sender];
}
- (void)options:(UIButton *)sender { RFPostAction(self.owner,self.cell,sender,RFMore); }
- (CGFloat)update:(id)link width:(CGFloat)width {
    id info = ApolloObjectIvar(self.cell, "postInfoNode");
    NSString *name = RFString(link,@selector(subreddit)) ?: @"Reddit";
    if (![name hasPrefix:@"r/"] && ![name hasPrefix:@"u/"]) name = [@"r/" stringByAppendingString:name];
    NSString *author = RFString(link,@selector(author)) ?: @"[deleted]";
    if (![author hasPrefix:@"u/"]) author = [@"u/" stringByAppendingString:author];
    NSString *age = RFAge(link,info);
    if (age.length) author = [author stringByAppendingFormat:@" · %@",age];
    if (![self.community.currentTitle isEqualToString:name]) [self.community setTitle:name forState:UIControlStateNormal];
    if (![self.author.currentTitle isEqualToString:author]) [self.author setTitle:author forState:UIControlStateNormal];
    id image = ApolloSendObject(ApolloObjectIvar(info,"subredditIconNode"),@selector(image));
    self.icon.image = [image isKindOfClass:UIImage.class] ? image : [UIImage systemImageNamed:@"person.2.circle.fill"];
    self.title.text = RFString(link,@selector(title));
    self.flair.text = RFString(link,@selector(linkFlairText));
    self.flair.hidden = !self.flair.text.length;
    CGFloat margin = ApolloFeedPillLayout(width,0,0).margin;
    CGFloat left = self.columnX + margin, y = CGRectGetHeight(self.nativeBanner.bounds);
    CGFloat span = MAX(1,width - margin*2);
    if (self.nativeBanner) self.nativeBanner.frame = CGRectMake(0,0,CGRectGetWidth(self.bounds),y);
    self.icon.frame = CGRectMake(left,y+10,32,32);
    self.community.frame = CGRectMake(left+40,y+3,MAX(1,span-78),23);
    self.author.frame = CGRectMake(left+40,y+24,MAX(1,span-78),23);
    self.more.frame = CGRectMake(left+span-36,y+3,44,44);
    CGFloat h = ceil([self.title sizeThatFits:CGSizeMake(span, CGFLOAT_MAX)].height);
    self.title.frame = CGRectMake(left,y+53,span,h);
    y += 53 + h + 9;
    if (!self.flair.hidden) {
        self.flair.frame = CGRectMake(left,y,MIN(span,ceil(self.flair.intrinsicContentSize.width)+18),22);
        y += 31;
    }
    return y;
}
@end

@interface RFDiscussion : NSObject
@property(nonatomic,weak) UIViewController *owner;
@property(nonatomic,weak) UITableView *table;
@property(nonatomic,weak) id cell;
@property(nonatomic,strong) RFDiscussionHeading *heading;
@property(nonatomic,strong) UIButton *join;
@property(nonatomic) BOOL addedInset, queued;
- (void)refresh;
- (void)stop;
@end

// Mutate only stack children in the current layout. Never drop an entire
// post if the API returns a different layout or a single leaf.
static BOOL RFOnlyNode(id spec,id target) {
    if (spec == target) return YES;
    if (![spec isKindOfClass:ApolloClassASLayoutSpec]) return NO;
    NSArray *children = [(ASLayoutSpec *)spec children];
    return children.count == 1 && RFOnlyNode(children.firstObject,target);
}

static void RFExclude(id spec,id target) {
    if (!target || ![spec isKindOfClass:ApolloClassASLayoutSpec]) return;
    NSArray *children = [(ASLayoutSpec *)spec children];
    BOOL stack = [spec isKindOfClass:ApolloClassASStackLayoutSpec];
    NSMutableArray *kept = [NSMutableArray array];
    for (id child in children) {
        if (stack && RFOnlyNode(child,target)) continue;
        RFExclude(child,target);
        [kept addObject:child];
    }
    if (kept.count && kept.count != children.count) [(ASLayoutSpec *)spec setChildren:kept];
}

static void RFMarkLifted(id cell,NSString *identity) {
    if (!cell) return;
    NSString *old = objc_getAssociatedObject(cell,&RFThreadLiftKey);
    if (old == identity || [old isEqualToString:identity]) return;
    objc_setAssociatedObject(cell,&RFThreadLiftKey,identity,OBJC_ASSOCIATION_COPY);
    if ([cell respondsToSelector:@selector(invalidateCalculatedLayout)]) [(ASDisplayNode *)cell invalidateCalculatedLayout];
    [(ASDisplayNode *)cell setNeedsLayout];
}

static id RFDiscussionLayout(id cell,id spec,CGFloat width,BOOL media) {
    if (!spec || !ApolloRedditFeedEnabled() || !isfinite(width) || width < 165 || width > 4096 ||
        !ApolloClassASInsetLayoutSpec) {
        objc_setAssociatedObject(cell,&RFThreadMeasureKey,nil,OBJC_ASSOCIATION_RETAIN);
        return spec;
    }
    RFMeasurement *m = [RFMeasurement new];
    m.width = width;
    if (media) {
        id rich = ApolloObjectIvar(cell,"richMediaNode");
        m.insetMedia = RFInsetMedia(spec,rich,ApolloFeedPillLayout(width,0,0).margin);
    } else {
        id link = ApolloObjectIvar(cell,"link");
        NSString *moved = objc_getAssociatedObject(cell,&RFThreadLiftKey);
        if (moved.length && [moved isEqualToString:RFString(link,@selector(fullName))]) {
            RFExclude(spec,ApolloObjectIvar(cell,"titleNode"));
            RFExclude(spec,ApolloObjectIvar(cell,"postInfoNode"));
        }
        id bar = ApolloObjectIvar(cell,"quickBarNode");
        m.large = RFContains(spec,bar);
        CGFloat height = ApolloFeedPillLayout(width,0,0).height;
        // When the quick bar was disabled, give the actions their own space.
        m.bottom = m.large ? MAX(0,height-44) : height;
        if (m.bottom > 0) spec = [ApolloClassASInsetLayoutSpec
            insetLayoutSpecWithInsets:UIEdgeInsetsMake(0,0,m.bottom,0) child:spec];
    }
    objc_setAssociatedObject(cell,&RFThreadMeasureKey,m,OBJC_ASSOCIATION_RETAIN);
    return spec;
}

@implementation RFDiscussion
- (instancetype)init {
    if ((self = [super init])) {
        _heading = [RFDiscussionHeading new];
        _join = [UIButton buttonWithType:UIButtonTypeSystem];
        _join.backgroundColor = UIColor.systemBackgroundColor;
        _join.tintColor = ApolloRedditFeedInk();
        _join.titleLabel.font = [UIFont systemFontOfSize:16];
        _join.titleLabel.adjustsFontSizeToFitWidth = YES;
        _join.titleLabel.minimumScaleFactor = .7;
        _join.titleLabel.lineBreakMode = NSLineBreakByTruncatingTail;
        _join.contentHorizontalAlignment = UIControlContentHorizontalAlignmentLeft;
        _join.contentEdgeInsets = UIEdgeInsetsMake(0,16,0,12);
        [_join setImage:[UIImage systemImageNamed:@"plus"] forState:UIControlStateNormal];
        [_join setTitleColor:UIColor.secondaryLabelColor forState:UIControlStateNormal];
        _join.layer.cornerRadius = 23;
        _join.layer.borderWidth = .5;
        _join.layer.borderColor = [UIColor colorWithWhite:.54 alpha:.6].CGColor;
        _join.layer.shadowColor = UIColor.blackColor.CGColor;
        _join.layer.shadowOpacity = .08;
        _join.layer.shadowRadius = 8;
        _join.layer.shadowOffset = CGSizeMake(0,1);
        [_join addTarget:self action:@selector(reply:) forControlEvents:UIControlEventTouchUpInside];
    }
    return self;
}
- (void)reply:(UIButton *)source {
    RFPostAction(self.owner,self.cell,source,RFComments);
}
- (void)stop {
    [_join removeFromSuperview];
    if (_addedInset) {
        _addedInset = NO;
        UIEdgeInsets safe = self.owner.additionalSafeAreaInsets;
        safe.bottom -= 58;
        self.owner.additionalSafeAreaInsets = safe;
    }
    if (self.table.tableHeaderView == self.heading) {
        UIView *banner = self.heading.nativeBanner;
        [banner removeFromSuperview];
        self.table.tableHeaderView = banner;
    }
    self.heading.nativeBanner = nil;
    RFMarkLifted(self.cell,nil);
    self.cell = nil;
    self.table = nil;
}
- (void)refresh {
    UIViewController *owner = self.owner;
    UIView *root = owner.viewIfLoaded;
    if (!root.window || !ApolloRedditFeedEnabled()) { [self stop]; return; }
    id tableNode = ApolloObjectIvar(owner,"tableNode");
    id view = ApolloNodeView(tableNode);
    if (![view isKindOfClass:UITableView.class]) return;
    UITableView *table = view;
    if (self.table && self.table != table) [self stop];
    self.table = table;
    CGFloat tableWidth = CGRectGetWidth(table.bounds);
    if (tableWidth < 180 || CGRectGetHeight(root.bounds) < 200) return;
    id cell = self.cell;
    if (!cell) {
        SEL find = @selector(nodeForRowAtIndexPath:);
        id data = [tableNode respondsToSelector:find] ? tableNode : table;
        if (![data respondsToSelector:find] || !table.numberOfSections) return;
        NSInteger count = [table numberOfRowsInSection:0];
        for (NSInteger row = 0; row < MIN(count,6); row++) {
            NSIndexPath *path = [NSIndexPath indexPathForRow:row inSection:0];
            id item = ((id (*)(id,SEL,id))objc_msgSend)(data,find,path);
            if ([item isKindOfClass:ApolloClassCommentsHeaderCellNode]) { cell = item; break; }
        }
        if (!cell) return;
        self.cell = cell;
    }
    id link = ApolloObjectIvar(cell,"link");
    NSString *identity = RFString(link,@selector(fullName));
    if (!identity.length || !RFString(link,@selector(title)).length) return;
    RFMeasurement *m = objc_getAssociatedObject(cell,&RFThreadMeasureKey);
    CGFloat width = m.width > 165 ? MIN(tableWidth,m.width) : tableWidth;
    CGFloat rail = ApolloDuoRailFeedContentWidth(table);
    if (rail > 165) width = MIN(width, rail);
    if (ApolloDuoUsesCoverContentInsets() && ApolloDuoRailHasVisibleSideBar() && rail < 165)
        width = MIN(width,MAX(180, CGRectGetWidth(root.bounds) - MAX(80, root.safeAreaInsets.right)));
    CGFloat x = ApolloDuoUsesCoverContentInsets() ? 0 : MAX(0, (tableWidth-width)/2);
    RFDiscussionHeading *h = self.heading;
    h.owner = owner;
    h.cell = cell;
    h.columnX = x;
    BOOL install = table.tableHeaderView != h;
    BOOL atStart = fabs(table.contentOffset.y + table.adjustedContentInset.top) < 2;
    if (install) {
        UIView *original = table.tableHeaderView;
        [h.nativeBanner removeFromSuperview];
        h.nativeBanner = original;
        if (original) {
            table.tableHeaderView = nil;
            [h addSubview:original];
        }
    }
    CGFloat height = [h update:link width:width];
    CGRect frame = CGRectMake(0,0,tableWidth,height);
    if (install || !CGSizeEqualToSize(h.frame.size,frame.size)) {
        h.frame = frame;
        table.tableHeaderView = h;
        if (atStart && !table.dragging && !table.decelerating &&
            fabs(table.contentOffset.y + table.adjustedContentInset.top) > 1)
            [table setContentOffset:CGPointMake(table.contentOffset.x,-table.adjustedContentInset.top) animated:NO];
    }
    RFMarkLifted(cell,table.tableHeaderView == h ? identity : nil);

    BOOL locked = [RFNumber(link,@"locked") boolValue] || [RFNumber(link,@"archived") boolValue];
    self.join.enabled = !locked;
    NSString *title = locked ? @"   Comments closed" : @"   Join the conversation";
    if (![self.join.currentTitle isEqualToString:title]) [self.join setTitle:title forState:UIControlStateNormal];
    if (!self.addedInset) {
        self.addedInset = YES;
        UIEdgeInsets safe = owner.additionalSafeAreaInsets;
        safe.bottom += 58;
        owner.additionalSafeAreaInsets = safe;
    }
    if (self.join.superview != root) [root addSubview:self.join];
    CGFloat bottom = MAX(8,root.safeAreaInsets.bottom - 58 + 6);
    CGFloat lead = [table convertPoint:CGPointMake(x,0) toView:root].x;
    CGFloat joinWidth = MIN(width-32,CGRectGetWidth(root.bounds)-lead-32);
    CGFloat y = CGRectGetMaxY(root.bounds)-bottom-46;
    id jump = ApolloObjectIvar(owner,"commentJumpButton");
    if ([jump isKindOfClass:UIView.class] && [(UIView *)jump window] && ![(UIView *)jump isHidden]) {
        CGRect f = [(UIView *)jump convertRect:[(UIView *)jump bounds] toView:root];
        if (CGRectGetMaxY(f) > y && CGRectGetMinX(f) > lead+160)
            joinWidth = MIN(joinWidth, CGRectGetMinX(f) - lead - 22);
    }
    CGRect joinFrame = CGRectMake(lead+16,y,MAX(1,joinWidth),46);
    if (!CGRectEqualToRect(joinFrame,self.join.frame)) self.join.frame = joinFrame;
}
@end

static void RFRequestThread(UIViewController *owner, id cell) {
    if (!owner || !owner.viewIfLoaded.window) return;
    RFDiscussion *d = objc_getAssociatedObject(owner,&RFThreadKey);
    if (!ApolloRedditFeedEnabled()) { [d stop]; return; }
    if (!d) {
        d = [RFDiscussion new];
        d.owner = owner;
        objc_setAssociatedObject(owner,&RFThreadKey,d,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (cell) d.cell = cell;
    if (d.queued) return;
    d.queued = YES;
    __weak RFDiscussion *weak = d;
    dispatch_async(dispatch_get_main_queue(), ^{
        RFDiscussion *state = weak;
        if (!state) return;
        // Keep the guard up while UITableView lays out the new header.
        [state refresh];
        state.queued = NO;
    });
}

@interface RFThreadStyle : RFCard
@end
@implementation RFThreadStyle
- (void)tapped:(UIButton *)source {
    RFAction action = (RFAction)source.tag;
    id cell = self.cell;
    UIViewController *owner = RFThreadOwner(source);
    if (!cell || !owner) return;
    if (action == RFComments) {
        // The count goes to the first comment. The fixed pill composes.
        UITableView *table = (UITableView *)ApolloNodeView(ApolloObjectIvar(owner,"tableNode"));
        SEL find = @selector(nodeForRowAtIndexPath:);
        if ([table isKindOfClass:UITableView.class] && [table respondsToSelector:find] && table.numberOfSections) {
            NSInteger n = MIN(12,[table numberOfRowsInSection:0]);
            for (NSInteger i=0; i<n; i++) {
                NSIndexPath *p = [NSIndexPath indexPathForRow:i inSection:0];
                id node = ((id (*)(id,SEL,id))objc_msgSend)(table,find,p);
                if ([node isKindOfClass:ApolloClassCommentCellNode]) {
                    [table scrollToRowAtIndexPath:p atScrollPosition:UITableViewScrollPositionTop animated:YES];
                    return;
                }
            }
        }
    }
    RFPostAction(owner,cell,source,action);
    if (action != RFUp && action != RFDown) return;
    __weak RFThreadStyle *weak = self;
    for (NSNumber *delay in @[@.12,@.75,@2.2])
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),
            dispatch_get_main_queue(),^{ if (weak.actions.window) [weak refresh]; });
}
@end

static void RFPlaceThread(id cell, BOOL media) {
    if (!NSThread.isMainThread || ![(ASDisplayNode *)cell isNodeLoaded]) return;
    RFThreadStyle *style = objc_getAssociatedObject(cell,&RFThreadStyleKey);
    RFMeasurement *m = objc_getAssociatedObject(cell,&RFThreadMeasureKey);
    UIView *host = ApolloNodeView(cell);
    if (!host || !m || !ApolloRedditFeedEnabled()) { [style detach]; return; }
    if (!style) {
        style = [RFThreadStyle new];
        style.cell = cell;
        objc_setAssociatedObject(cell,&RFThreadStyleKey,style,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    if (media) {
        CALayer *photo = RFLayer(ApolloObjectIvar(cell,"richMediaNode"),host);
        if (photo) [style roundMedia:photo];
        return;
    }
    UIViewController *owner = RFThreadOwner(host);
    if (!owner) return;
    RFRequestThread(owner,cell);
    CALayer *native = RFLayer(ApolloObjectIvar(cell,"quickBarNode"),host);
    CGRect bar = RFFrame(native,host);
    if (m.large && CGRectIsNull(bar)) { [style detach]; return; }
    CGFloat width = MIN(m.width,CGRectGetWidth(host.bounds));
    if (width < 165) { [style detach]; return; }
    CGFloat height = ApolloFeedPillLayout(width,0,0).height;
    CGFloat x = MAX(0,(CGRectGetWidth(host.bounds)-width)/2);
    if (m.large) x = MAX(0,MIN(2*x,CGRectGetMidX(bar)-width/2));
    CGFloat y = m.large ? CGRectGetMidY(bar) - 22 : CGRectGetHeight(host.bounds) - height;
    y = MAX(0,MIN(y,CGRectGetHeight(host.bounds)-height));
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    if (native) [style conceal:native];
    [style conceal:RFLayer(ApolloObjectIvar(cell,"quickBarSeparatorNode"),host)];
    style.actions.frame = CGRectMake(x,y,width,height);
    if (style.actions.superview != host) [host addSubview:style.actions];
    [style refresh];
    [CATransaction commit];
}

// Keep the native comment text, avatar, flair and indentation. The action
// strip is measured only for expanded comment bodies, never collapsed rows.
static char RFReplyMeasureKey;
static id RFCommentLayout(id cell, id spec, CGFloat width) {
    BOOL visible = ApolloRedditFeedEnabled() && spec && isfinite(width) && width >= 210 && width <= 4096 &&
        ApolloClassASInsetLayoutSpec && RFContains(spec,ApolloObjectIvar(cell,"bodyNode")) &&
        !RFContains(spec,ApolloObjectIvar(cell,"postContextNode")) &&
        RFContains(spec,ApolloObjectIvar(cell,"moreOptionsNode"));
    objc_setAssociatedObject(cell,&RFReplyMeasureKey,visible ? @(width) : nil,OBJC_ASSOCIATION_RETAIN);
    if (!visible) return spec;
    return [ApolloClassASInsetLayoutSpec insetLayoutSpecWithInsets:UIEdgeInsetsMake(0,0,40,0) child:spec];
}

@interface RFReplyButtons : UIView
@property(nonatomic,weak) id cell;
@property(nonatomic,strong) UIButton *more, *reply, *up, *down;
@property(nonatomic,strong) NSMapTable<CALayer *,NSNumber *> *layersToRestore;
- (void)update;
- (void)detach;
@end
@implementation RFReplyButtons
- (UIButton *)make:(NSString *)label action:(RFAction)action {
    UIButton *b = [UIButton buttonWithType:UIButtonTypeSystem];
    b.tag = action;
    b.accessibilityLabel = label;
    UIImage *image = action == RFComments ? [UIImage systemImageNamed:@"arrowshape.turn.up.left"] : RFIcon(action,NO);
    [b setImage:image forState:UIControlStateNormal];
    b.tintColor = UIColor.secondaryLabelColor;
    b.titleLabel.font = [UIFont systemFontOfSize:12 weight:UIFontWeightSemibold];
    b.titleLabel.adjustsFontSizeToFitWidth = YES;
    b.titleLabel.minimumScaleFactor = .68;
    [b addTarget:self action:@selector(tap:) forControlEvents:UIControlEventTouchUpInside];
    [self addSubview:b];
    return b;
}
- (instancetype)initWithFrame:(CGRect)frame {
    if ((self = [super initWithFrame:frame])) {
        _layersToRestore = [NSMapTable weakToStrongObjectsMapTable];
        _more = [self make:@"Comment options" action:RFMore];
        _reply = [self make:@"Reply" action:RFComments];
        _up = [self make:@"Upvote comment" action:RFUp];
        _down = [self make:@"Downvote comment" action:RFDown];
    }
    return self;
}
- (void)layoutSubviews {
    [super layoutSubviews];
    CGFloat w = CGRectGetWidth(self.bounds);
    RFReplyLayout strip = RFReplyLayoutForWidth(w+16);
    CGFloat reply = strip.reply;
    NSString *text = w >= 234 ? @"  Reply" : @"";
    if (![self.reply.currentTitle isEqualToString:text]) [self.reply setTitle:text forState:UIControlStateNormal];
    self.more.frame = CGRectMake(0,0,strip.more,40);
    self.reply.frame = CGRectMake(strip.more,0,reply,40);
    self.up.frame = CGRectMake(strip.more+reply,0,strip.up,40);
    self.down.frame = CGRectMake(w-strip.down,0,strip.down,40);
}
- (void)update {
    id comment = ApolloObjectIvar(self.cell,"comment");
    NSNumber *status = RFNumber(comment,@"voteStatus");
    NSInteger vote = status ? status.integerValue : 2;
    NSString *score = RFCount(comment,nil,YES);
    [self.up setTitle:[@" " stringByAppendingString:score] forState:UIControlStateNormal];
    self.up.accessibilityValue = score;
    for (UIButton *b in @[self.up,self.down]) {
        BOOL on = (b == self.up && vote == 0) || (b == self.down && vote == 1);
        [b setImage:RFIcon((RFAction)b.tag,on) forState:UIControlStateNormal];
        b.tintColor = !on ? UIColor.secondaryLabelColor : b == self.up ? UIColor.systemOrangeColor : UIColor.systemIndigoColor;
    }
    self.reply.enabled = ![RFNumber(comment,@"isLocked") boolValue] && ![RFNumber(comment,@"archived") boolValue];
}
- (void)tap:(UIButton *)b {
    id cell = self.cell, comment = ApolloObjectIvar(cell,"comment");
    id button = ApolloObjectIvar(cell,"moreOptionsNode");
    if (!cell || !comment || !button) return;
    SEL sel = @selector(moreOptionsTappedWithSender:);
    if ([cell respondsToSelector:sel]) RFThreadMenu(cell,button,sel,b,(RFAction)b.tag);
    else RFTap(button);
    if (b != self.up && b != self.down) return;
    __weak RFReplyButtons *weak = self;
    __weak id original = comment;
    for (NSNumber *delay in @[@.12,@.75,@2.2]) {
        dispatch_after(dispatch_time(DISPATCH_TIME_NOW,(int64_t)(delay.doubleValue*NSEC_PER_SEC)),
            dispatch_get_main_queue(),^{
                if (weak.window && original && ApolloObjectIvar(weak.cell,"comment") == original) [weak update];
            });
    }
}
- (void)hideNative:(CALayer *)layer {
    if (!layer) return;
    if (![self.layersToRestore objectForKey:layer]) [self.layersToRestore setObject:@(layer.opacity) forKey:layer];
    layer.opacity = 0;
}
- (void)detach {
    for (CALayer *layer in self.layersToRestore) layer.opacity = [self.layersToRestore objectForKey:layer].floatValue;
    [self.layersToRestore removeAllObjects];
    [self removeFromSuperview];
}
@end

static void RFPlaceReplies(id cell) {
    if (!NSThread.isMainThread || ![(ASDisplayNode *)cell isNodeLoaded]) return;
    RFReplyButtons *buttons = objc_getAssociatedObject(cell,&RFReplyKey);
    NSNumber *limit = objc_getAssociatedObject(cell,&RFReplyMeasureKey);
    UIView *host = ApolloNodeView(cell);
    CGFloat width = MIN(limit.doubleValue,CGRectGetWidth(host.bounds));
    CGFloat height = CGRectGetHeight(host.bounds);
    if (width < 210 || height < 65 || !ApolloRedditFeedEnabled() || !RFThreadOwner(host)) {
        [buttons detach];
        return;
    }
    if (!buttons) {
        buttons = [RFReplyButtons new];
        objc_setAssociatedObject(buttons,&RFChromeKey,@YES,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
        buttons.cell = cell;
        objc_setAssociatedObject(cell,&RFReplyKey,buttons,OBJC_ASSOCIATION_RETAIN_NONATOMIC);
    }
    CALayer *more = RFLayer(ApolloObjectIvar(cell,"moreOptionsNode"),host);
    CGFloat right = width + (CGRectGetWidth(host.bounds)-width)/2 - 8;
    if (more && CGRectGetWidth(host.bounds) > width+1) {
        right = MIN(CGRectGetWidth(host.bounds)-4,MAX(width-8,CGRectGetMaxX(RFFrame(more,host))+6));
    }
    CGFloat span = RFReplyLayoutForWidth(width).width;
    [CATransaction begin];
    [CATransaction setDisableActions:YES];
    [buttons hideNative:more];
    [buttons hideNative:RFLayer(ApolloObjectIvar(cell,"pointsNode"),host)];
    buttons.frame = CGRectMake(right-span,height-40,span,40);
    if (buttons.superview != host) [host addSubview:buttons];
    [buttons update];
    [CATransaction commit];
}
