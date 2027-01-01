#pragma once
#import <UIKit/UIKit.h>

__BEGIN_DECLS
BOOL ApolloRedditFeedEnabled(void);
UIColor *ApolloRedditFeedInk(void);
void ApolloRedditFeedSetEnabled(BOOL enabled);
BOOL ApolloRedditFeedOwnsTouch(UIView *view);
void ApolloRedditFeedOpenDiscussion(id cell, UIView *view);
BOOL RFIsHome(UIViewController *owner);
NSInteger RFHomeSelection(void);
void RFChooseHome(UIViewController *owner, NSInteger tab);
void RFExitAlternateHomeFeed(void);
BOOL RFProvidesRedditSearch(UIViewController *owner);
BOOL RFOpenRedditDrawer(UIViewController *owner);
BOOL RFHandleDrawerPull(UINavigationController *navigation, UIPanGestureRecognizer *pan);
BOOL RFOpenCommunityDirectory(UIViewController *owner);
// Modes are scoped to an opted-in, attached, own-profile controller.
NSInteger RFProfileListing(UIViewController *owner);
void RFProfileShowListing(UITableView *table, BOOL show);
NSString *RFCommunityName(UIViewController *owner);
BOOL RFOpenRedditSearch(UIViewController *owner, NSString *text);
void RFCommunitySearch(UIViewController *owner, NSString *query);
void RFRecordFlair(UIView *view, NSString *community, NSString *flair);
__END_DECLS
