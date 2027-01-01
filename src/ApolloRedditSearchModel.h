#pragma once
#import <Foundation/Foundation.h>

typedef NS_ENUM(NSInteger, RFSearchTab) {
    RFSearchAll, RFSearchPosts, RFSearchCommunities, RFSearchMedia, RFSearchComments, RFSearchProfiles
};

NSArray<NSString *> *RFSearchTitles(void);
NSString *RFSearchTerm(NSString *text);
BOOL RFSearchSlug(NSString *name);
NSString *RFSearchCount(NSInteger number);
NSString *RFSearchAge(NSTimeInterval time, NSTimeInterval now);

@interface RFSearchHit : NSObject
@property(nonatomic,copy) NSString *name, *title, *summary, *domain, *postID, *author;
@property(nonatomic,strong) NSURL *url, *avatar, *thumbnail;
@property(nonatomic,strong) NSNumber *subscribed;
@property(nonatomic) BOOL media, video, gallery, adult, spoiler;
@property(nonatomic) NSTimeInterval created;
@end

// All and Posts share one post listing. Media reads it without mutating it.
// A new query owns new page objects so out-of-order completions can be dropped.
@interface RFSearchPage : NSObject
@property(nonatomic,readonly) RFSearchTab kind;
@property(nonatomic,readonly) NSArray<RFSearchHit *> *hits;
@property(nonatomic,readonly) NSString *after;
@property(nonatomic) BOOL started, busy, failed;
@property(nonatomic,strong) NSURLSessionTask *task;
- (instancetype)initWithKind:(RFSearchTab)kind;
- (NSString *)path;
- (NSString *)pathForTerm:(NSString *)term;
- (NSDictionary *)parametersForTerm:(NSString *)term;
- (BOOL)appendResponse:(id)response term:(NSString *)term hide:(BOOL (^)(NSDictionary *post))hide;
- (BOOL)appendComments:(id)response matching:(NSString *)term community:(NSString *)community;
- (BOOL)hasExactMatch:(NSString *)name;
- (void)prependExactCommunity:(NSDictionary *)data term:(NSString *)term;
@end
