#pragma once
#import <UIKit/UIKit.h>

__BEGIN_DECLS
BOOL ApolloRedditFeedEnabled(void);
UIColor *ApolloRedditFeedInk(void);
void ApolloRedditFeedSetEnabled(BOOL enabled);
BOOL ApolloRedditFeedOwnsTouch(UIView *view);
void ApolloRedditFeedOpenDiscussion(id cell, UIView *view);
__END_DECLS
