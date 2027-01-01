#import "InfoRowSettingsViewController.h"

#import "ApolloCommon.h"
#import "ApolloRedditFeed.h"
#import "ApolloState.h"
#import "UserDefaultConstants.h"

// Run after Apollo has registered its initial defaults. A chosen host is
// never migrated silently. A new install uses Apollo's built-in Reddit path.
static NSString *const RFPreviousUploadSettings = @"ApolloReborn.Feed.PreviousUploadSettings";
__attribute__((constructor)) static void RFConfigurePhotoDefault(void) {
    dispatch_async(dispatch_get_main_queue(), ^{
        NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
        NSString *domain = NSBundle.mainBundle.bundleIdentifier;
        if (!domain.length) return;
        NSDictionary *saved = [d persistentDomainForName:domain];
        if (ApolloRedditFeedEnabled()) {
            // Only opt into the built-in community layout if the user has
            // never picked one. Do not enable the optional web carousel.
            if (!saved[UDKeyShowSubredditHeaders]) {
                [d registerDefaults:@{UDKeyShowSubredditHeaders:@YES}];
                sShowSubredditHeaders = YES;
                if (!saved[UDKeySubredditHeaderImmersive]) {
                    [d registerDefaults:@{UDKeySubredditHeaderImmersive:@NO}];
                    sSubredditHeaderImmersive = NO;
                }
            }
            if (!saved[UDKeyCommunityHighlights]) {
                [d registerDefaults:@{UDKeyCommunityHighlights:@YES}];
                sCommunityHighlights = YES;
            }
        }
        if (saved[UDKeyImageUploadProvider]) return;
        [d registerDefaults:@{UDKeyImageUploadProvider: @(ImageUploadProviderReddit)}];
        sImageUploadProvider = ImageUploadProviderReddit;
    });
}

static void RFSetNativePhotos(BOOL enabled) {
    NSUserDefaults *d = NSUserDefaults.standardUserDefaults;
    if (enabled) {
        [d setObject:@[@(sImageUploadProvider), @(sCommentLinkHost), @(sCommentLinkPreferNative)]
              forKey:RFPreviousUploadSettings];
        sImageUploadProvider = ImageUploadProviderReddit;
        sCommentLinkHost = CommentLinkHostOff;
        sCommentLinkPreferNative = YES;
    } else {
        NSArray *before = [d arrayForKey:RFPreviousUploadSettings];
        sImageUploadProvider = before.count == 3 ? [before[0] integerValue] : ImageUploadProviderImgur;
        sCommentLinkHost = before.count == 3 ? [before[1] integerValue] : CommentLinkHostOff;
        sCommentLinkPreferNative = before.count == 3 && [before[2] boolValue];
        [d removeObjectForKey:RFPreviousUploadSettings];
    }
    [d setInteger:sImageUploadProvider forKey:UDKeyImageUploadProvider];
    [d setInteger:sCommentLinkHost forKey:UDKeyCommentLinkHost];
    [d setBool:sCommentLinkPreferNative forKey:UDKeyCommentLinkPreferNative];
    [NSNotificationCenter.defaultCenter postNotificationName:ApolloCommentLinkHostChangedNotification object:nil];
}

@implementation InfoRowSettingsViewController

- (void)viewDidLoad {
    [super viewDidLoad];
    self.title = @"Info Row";
}

- (void)viewWillAppear:(BOOL)animated {
    [super viewWillAppear:animated];
    // Translation's marker prerequisites live on another settings screen. A
    // form rebuild refreshes both the disabled switch and the explanatory
    // footer after returning here, without any index-based table updates.
    [self rebuildForm];
}

- (BOOL)translationMarkerAvailable {
    return sTapToTranslate || sShowTranslationTitleDetails || sShowTranslationDetails;
}

- (NSArray<ApolloSettingsSection *> *)buildForm {
    __weak typeof(self) weakSelf = self;

    ApolloSettingsRow *redditFeed =
        [ApolloSettingsRow switchRowWithID:@"infoRow.redditFeed"
                                     title:@"Reddit-style Feed"
                                      isOn:^BOOL { return ApolloRedditFeedEnabled(); }
                                  onToggle:^(UISwitch *sender) {
        ApolloRedditFeedSetEnabled(sender.isOn);
    }];

    ApolloSettingsRow *photos =
        [ApolloSettingsRow switchRowWithID:@"infoRow.nativePhotos"
                                     title:@"Upload Photos to Reddit"
                                      isOn:^BOOL { return sImageUploadProvider == ImageUploadProviderReddit &&
                                                           sCommentLinkHost == CommentLinkHostOff; }
                                  onToggle:^(UISwitch *sender) { RFSetNativePhotos(sender.isOn); }];

    ApolloSettingsRow *magnifier =
        [ApolloSettingsRow switchRowWithID:@"infoRow.magnifier"
                                     title:@"Magnify Info Row on Hold"
                                      isOn:^BOOL { return sIconRowMagnifier; }
                                  onToggle:^(UISwitch *sender) {
        sIconRowMagnifier = sender.isOn;
        [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:UDKeyIconRowMagnifier];
        ApolloLog(@"[InfoRowSettings] magnifier=%d", sender.isOn);
    }];

    ApolloSettingsRow *upvote =
        [ApolloSettingsRow switchRowWithID:@"infoRow.upvote"
                                     title:@"Upvote"
                                      isOn:^BOOL { return sInfoRowTapUpvote; }
                                  onToggle:^(UISwitch *sender) {
        sInfoRowTapUpvote = sender.isOn;
        [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:UDKeyInfoRowTapUpvote];
        ApolloLog(@"[InfoRowSettings] upvote=%d", sender.isOn);
    }];

    ApolloSettingsRow *comments =
        [ApolloSettingsRow switchRowWithID:@"infoRow.comments"
                                     title:@"Comments"
                                      isOn:^BOOL { return sInfoRowTapComments; }
                                  onToggle:^(UISwitch *sender) {
        sInfoRowTapComments = sender.isOn;
        [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:UDKeyInfoRowTapComments];
        ApolloLog(@"[InfoRowSettings] comments=%d", sender.isOn);
    }];

    ApolloSettingsRow *popup =
        [ApolloSettingsRow switchRowWithID:@"infoRow.popup"
                                     title:@"Popup"
                                      isOn:^BOOL { return sInfoRowPopupMode && !sInfoRowOverlayMode; }
                                  onToggle:^(UISwitch *sender) {
        sInfoRowPopupMode = sender.isOn;
        if (sender.isOn) sInfoRowOverlayMode = NO;
        [weakSelf persistInfoModesAndReloadRows];
    }];
    popup.enabled = ^BOOL { return !sInfoRowOverlayMode; };

    ApolloSettingsRow *overlay =
        [ApolloSettingsRow switchRowWithID:@"infoRow.overlay"
                                     title:@"Overlay"
                                      isOn:^BOOL { return sInfoRowOverlayMode && !sInfoRowPopupMode; }
                                  onToggle:^(UISwitch *sender) {
        sInfoRowOverlayMode = sender.isOn;
        if (sender.isOn) sInfoRowPopupMode = NO;
        [weakSelf persistInfoModesAndReloadRows];
    }];
    overlay.enabled = ^BOOL { return !sInfoRowPopupMode; };

    ApolloSettingsRow *translation =
        [ApolloSettingsRow switchRowWithID:@"infoRow.translation"
                                     title:@"Translation"
                                      isOn:^BOOL {
        return [weakSelf translationMarkerAvailable] && sInfoRowTapTranslation;
    }
                                  onToggle:^(UISwitch *sender) {
        sInfoRowTapTranslation = sender.isOn;
        [[NSUserDefaults standardUserDefaults] setBool:sender.isOn forKey:UDKeyInfoRowTapTranslation];
        ApolloLog(@"[InfoRowSettings] translation=%d", sender.isOn);
    }];
    translation.enabled = ^BOOL { return [weakSelf translationMarkerAvailable]; };

    ApolloSettingsRow *threeStateVoting =
        [ApolloSettingsRow switchRowWithID:@"infoRow.threeStateVoting"
                                     title:@"Add Downvote Tap"
                                      isOn:^BOOL { return sThreeStateVoting; }
                                  onToggle:^(UISwitch *sender) {
        sThreeStateVoting = sender.isOn;
        [[NSUserDefaults standardUserDefaults] setBool:sender.isOn
                                                forKey:UDKeyThreeStateVoting];
        ApolloLog(@"[InfoRowSettings] threeStateVoting=%d", sender.isOn);
    }];

    NSString *actionsFooter = @"Choose what the info-row icons do when tapped. Comments still opens the post when off; it just no longer jumps straight to the comments.\n\nPopup and Overlay control how % upvoted, timestamp and edited reveal their full details. Pick one style or neither.\n\nHold the score on one of your own comments for Reddit's author-only Comment Insights. Apollo shows Reddit-reported upvotes and ratio, and calculates downvotes only when the ratio is reliable. This uses the Reddit web session shared by Chat and Polls.";
    if ([self translationMarkerAvailable]) {
        actionsFooter = [actionsFooter stringByAppendingString:@"\n\nTranslation controls the 🌐 marker beside a post's stats. The Translate line under comment text remains controlled from Translation settings."];
    } else {
        actionsFooter = [actionsFooter stringByAppendingString:@"\n\nTranslation becomes available after enabling Tap to Translate or a Details toggle in Translation settings."];
    }

    actionsFooter = [actionsFooter stringByAppendingString:
        @"\n\nAdd Downvote Tap makes tapping a score cycle through upvote, downvote and no vote."];

    return @[
        [ApolloSettingsSection sectionWithTitle:@"Feed Layout"
                                         footer:@"Use Reddit-style feed tabs, post cards, conversations and profile. Reopen a screen to refresh its layout."
                                           rows:@[ redditFeed ]],
        [ApolloSettingsSection sectionWithTitle:@"Photos"
                                         footer:@"Choose an image post and attach a photo. Reddit must allow media in the community. Turning this off restores your previous upload settings or uses Imgur if none were saved."
                                           rows:@[ photos ]],
        [ApolloSettingsSection sectionWithTitle:@"Magnifier"
                                         footer:@"Press and hold a post's info row to zoom its icons in a glass card, then slide and release to activate one."
                                           rows:@[ magnifier ]],
        [ApolloSettingsSection sectionWithTitle:@"Tap Actions"
                                         footer:actionsFooter
                                           rows:@[ upvote, comments, popup, overlay, translation, threeStateVoting ]],
    ];
}

- (void)persistInfoModesAndReloadRows {
    NSUserDefaults *defaults = [NSUserDefaults standardUserDefaults];
    [defaults setBool:sInfoRowPopupMode forKey:UDKeyInfoRowPopupMode];
    [defaults setBool:sInfoRowOverlayMode forKey:UDKeyInfoRowOverlayMode];
    [self reloadRowWithID:@"infoRow.popup"];
    [self reloadRowWithID:@"infoRow.overlay"];
    ApolloLog(@"[InfoRowSettings] detail mode popup=%d overlay=%d", sInfoRowPopupMode, sInfoRowOverlayMode);
}

@end
