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
void RFExitNews(void);
__END_DECLS
