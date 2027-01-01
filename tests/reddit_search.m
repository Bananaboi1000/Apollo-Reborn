#import "../src/ApolloRedditSearchModel.h"
#import "../src/ApolloRedditDrawerModel.h"
#include <assert.h>
#include <stdio.h>

static NSDictionary *child(NSString *type, NSDictionary *data) {
    return @{@"kind":type,@"data":data};
}
static NSDictionary *listing(NSArray *items, NSString *cursor) {
    return @{@"kind":@"Listing",@"data":@{@"children":items,@"after":cursor ?: NSNull.null}};
}

static void testDrawer(void) {
    for (int w=240; w<=1400; ++w) {
        double panel = RFDrawerWidth(w);
        assert(panel > 0 && panel <= 380 && panel + 54 <= w);
        assert(!RFDrawerShouldClose(5,-10,panel));
        assert(RFDrawerShouldClose(3,-600,panel));
        assert(RFDrawerShouldClose(panel/2,-60,panel));
        assert(!RFDrawerShouldClose(panel/2,350,panel));
    }
    assert(RFDrawerWidth(461) == 350);
    NSArray *items = @[@"r/Tools", @"u/UserAccount", @" /r/Birds/ ", @"tools", NSNull.null,
                       @"u_test", @"bad+multi", @"News", @"BIRDS"];
    NSArray *favorites = @[@"Tools", @"u/Other", @"r/Games"];
    assert(([RFDrawerNames(items,favorites,YES) isEqual:@[@"Tools", @"Games", @"Birds", @"News"]]));
    assert(([RFDrawerNames(items,nil,NO) isEqual:@[@"Tools", @"Birds", @"News"]]));
    assert(RFDrawerNames(nil,nil,YES).count == 0);
    assert(([RFDrawerChangingFavorite(favorites,@"games",NO) isEqual:@[@"Tools",@"u/Other"]]));
    assert([RFDrawerChangingFavorite(favorites,@"tools",YES) isEqual:favorites]);
    assert([RFDrawerChangingFavorite(favorites,@"../other",YES) isEqual:favorites]);
    assert([RFDrawerChangingFavorite(favorites,@"News",YES).lastObject isEqual:@"News"]);
    assert(favorites.count == 3);
    puts("Passed drawer layout, dismiss gestures, recent visits, subscriptions and stars");
}

int main(void) {
    @autoreleasepool {
        testDrawer();
        assert(([RFSearchTitles() isEqual:@[@"All",@"Posts",@"Communities",@"Media",@"Comments",@"Profiles"]]));
        assert([RFSearchTerm(@" /r/SampleClub/ \n") isEqual:@"SampleClub"]);
        assert([RFSearchTerm(@"u/Example-1") isEqual:@"Example-1"]);
        assert([RFSearchTerm(@"r/Club stats") isEqual:@"r/Club stats"]);
        assert([RFSearchTerm(@"C++ & iOS") isEqual:@"C++ & iOS"]);
        assert(!RFSearchSlug(@"../demo") && !RFSearchSlug(@"test?x=2"));
        assert([RFSearchAge(100,172900) isEqual:@"2d"]);
        assert([RFSearchCount(1219) isEqual:@"1.2k"]);
        assert([RFSearchCount(427000) isEqual:@"427k"]);
        RFSearchPage *subs = [[RFSearchPage alloc] initWithKind:RFSearchCommunities];
        assert([subs.path isEqual:@"subreddits/search.json"]);
        assert([[subs pathForTerm:@""] isEqual:@"subreddits/popular.json"]);
        assert(![subs parametersForTerm:@""][@"q"]);
        assert([[subs pathForTerm:@"sample"] isEqual:subs.path]);
        NSDictionary *exact = child(@"t5",@{@"display_name":@"SampleClub",@"subscribers":@427000,
            @"user_is_subscriber":@NO,@"public_description":@"One &amp; two"});
        NSDictionary *similar = child(@"t5",@{@"display_name":@"SampleClub2"});
        NSDictionary *first = listing(@[similar,NSNull.null,exact,exact],@"t5_123");
        assert([subs appendResponse:first term:@"sampleclub" hide:nil]);
        assert([subs hasExactMatch:@"SAMPLECLUB"] && subs.hits.count == 2);
        assert([subs.hits.firstObject.title isEqual:@"427k members"]);
        assert([subs.hits.firstObject.summary isEqual:@"One & two"]);
        assert([subs.hits.firstObject.subscribed isEqual:@NO]);
        assert([[subs parametersForTerm:@"test"][@"after"] isEqual:@"t5_123"]);
        assert([[subs parametersForTerm:@""][@"after"] isEqual:@"t5_123"]);
        assert([subs appendResponse:first term:@"sampleclub" hide:nil]);
        assert(!subs.after && subs.hits.count == 2);
        [subs prependExactCommunity:@{@"display_name":@"Wrong"} term:@"Mystery"];
        assert(subs.hits.count == 2);
        [subs prependExactCommunity:@{@"display_name":@"Mystery"} term:@"mystery"];
        assert([subs hasExactMatch:@"Mystery"]);
        RFSearchPage *posts = [[RFSearchPage alloc] initWithKind:RFSearchPosts];
        assert(![posts appendResponse:NSNull.null term:@"x" hide:nil]);
        assert(![posts appendResponse:first term:@"x" hide:nil]);
        assert([[posts parametersForTerm:@"x"][@"type"] isEqual:@"link"]);
        NSDictionary *video = child(@"t3",@{@"subreddit":@"SampleClub",@"id":@"abc",@"title":@"Clip",
            @"score":@1219,@"num_comments":@400,@"is_video":@YES,@"thumbnail":@"default",
            @"preview":@{@"images":@[@{@"resolutions":@[@{@"width":@216,
                @"url":@"https://preview.redd.it/a.jpg?w=216&amp;s=1"}]}]}});
        NSDictionary *link = child(@"t3",@{@"subreddit":@"SampleClub",@"id":@"def",@"title":@"News",
            @"domain":@"example.org",@"thumbnail":@"https://example.org/photo.png"});
        NSDictionary *text = child(@"t3",@{@"subreddit":@"SampleClub",@"id":@"ghi",@"title":@"Question",
            @"is_self":@YES,@"thumbnail":NSNull.null,@"hide_score":@YES});
        NSDictionary *album = child(@"t3",@{@"subreddit":@"SampleClub",@"id":@"jkl",@"title":@"Images",
            @"is_gallery":@YES,@"spoiler":@YES});
        NSDictionary *hidden = child(@"t3",@{@"subreddit":@"Muted",@"id":@"zzz",@"title":@"Filtered"});
        NSDictionary *result = listing(@[video,link,text,album,hidden,video,NSNull.null],nil);
        assert([posts appendResponse:result term:@"test" hide:^BOOL(NSDictionary *post) {
            return [post[@"subreddit"] isEqual:@"Muted"];
        }]);
        assert(posts.hits.count == 4 && !posts.after);
        RFSearchHit *clip = posts.hits.firstObject;
        assert(clip.video && clip.media && [clip.thumbnail.query isEqual:@"w=216&s=1"]);
        assert([clip.summary isEqual:@"1.2k upvotes  ·  400 comments"]);
        assert([clip.url.path containsString:@"/comments/abc"]);
        assert(!posts.hits[1].media && !posts.hits[1].thumbnail && posts.hits[1].domain.length);
        assert(!posts.hits[2].thumbnail && [posts.hits[2].summary hasPrefix:@"Vote"]);
        assert(posts.hits[3].media && posts.hits[3].gallery && posts.hits[3].spoiler);
        RFSearchPage *users = [[RFSearchPage alloc] initWithKind:RFSearchProfiles];
        assert([[users parametersForTerm:@"example"][@"type"] isEqual:@"user"]);
        NSDictionary *user = child(@"t2",@{@"name":@"Example-1",@"total_karma":@351,@"subreddit":NSNull.null});
        assert([users appendResponse:listing(@[user],nil) term:@"example" hide:nil]);
        assert([users.hits.firstObject.url.path containsString:@"/user/Example-1"]);
        RFSearchPage *comments = [[RFSearchPage alloc] initWithKind:RFSearchComments];
        NSDictionary *reply = child(@"t1",@{@"subreddit":@"SampleClub",@"body":@"First and second",
            @"permalink":@"/r/SampleClub/comments/abc/t/xyz/",@"author":@"Someone"});
        NSDictionary *other = child(@"t1",@{@"subreddit":@"SampleClub",@"body":@"Not just first",
            @"permalink":@"/r/SampleClub/comments/abc/t/qrs/",@"replies":listing(@[reply],nil)});
        NSArray *thread = @[listing(@[video],nil), listing(@[other,reply,child(@"more",@{})],nil)];
        assert([comments appendComments:thread matching:@"FIRST second" community:nil]);
        assert(comments.hits.count == 1 && [comments.hits.firstObject.author isEqual:@"Someone"]);
        assert([comments appendComments:thread[1] matching:nil community:@"Another"]);
        assert(comments.hits.count == 1);
        assert([comments appendComments:thread[1] matching:nil community:@"sampleclub"]);
        assert(comments.hits.count == 2);
        puts("Native search model checks passed");
    }
    return 0;
}
