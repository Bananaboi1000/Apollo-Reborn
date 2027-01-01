#import "ApolloRedditSearchModel.h"
#include <math.h>

static NSDictionary *RFDict(id obj) { return [obj isKindOfClass:NSDictionary.class] ? obj : nil; }
static NSArray *RFArray(id obj) { return [obj isKindOfClass:NSArray.class] ? obj : nil; }
static NSString *RFString(id obj) { return [obj isKindOfClass:NSString.class] ? obj : @""; }
static NSNumber *RFNumber(id obj) { return [obj isKindOfClass:NSNumber.class] ? obj : nil; }
static BOOL RFFlag(id obj) { return RFNumber(obj).boolValue; }
static NSString *RFUnescape(NSString *text) {
    text = [RFString(text) stringByReplacingOccurrencesOfString:@"&lt;" withString:@"<"];
    text = [text stringByReplacingOccurrencesOfString:@"&gt;" withString:@">"];
    return [text stringByReplacingOccurrencesOfString:@"&amp;" withString:@"&"];
}

NSArray<NSString *> *RFSearchTitles(void) {
    return @[@"All", @"Posts", @"Communities", @"Media", @"Comments", @"Profiles"];
}

BOOL RFSearchSlug(NSString *name) {
    if (name.length < 2 || name.length > 21) return NO;
    NSCharacterSet *valid = [NSCharacterSet characterSetWithCharactersInString:
        @"abcdefghijklmnopqrstuvwxyzABCDEFGHIJKLMNOPQRSTUVWXYZ0123456789_"];
    return [name rangeOfCharacterFromSet:valid.invertedSet].location == NSNotFound;
}

NSString *RFSearchTerm(NSString *text) {
    NSString *trim = [RFString(text) stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    NSString *s = [trim stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    if ([s.lowercaseString hasPrefix:@"r/"] && RFSearchSlug([s substringFromIndex:2]))
        return [s substringFromIndex:2];
    if ([s.lowercaseString hasPrefix:@"u/"] || [s.lowercaseString hasPrefix:@"user/"]) {
        NSString *user = [s substringFromIndex:[s rangeOfString:@"/"].location+1];
        if (user.length && ![user containsString:@"/"] &&
            [user rangeOfCharacterFromSet:NSCharacterSet.whitespaceAndNewlineCharacterSet].location == NSNotFound) return user;
    }
    return trim;
}

NSString *RFSearchCount(NSInteger number) {
    double n = fabs((double)number);
    if (n < 1000) return [NSString stringWithFormat:@"%ld", (long)number];
    BOOL millions = n >= 999950;
    double value = (double)number / (millions ? 1000000.0 : 1000.0);
    NSString *count = [NSString stringWithFormat:@"%.1f", value];
    if ([count hasSuffix:@".0"]) count = [count substringToIndex:count.length-2];
    return [count stringByAppendingString:millions ? @"M" : @"k"];
}

NSString *RFSearchAge(NSTimeInterval time, NSTimeInterval now) {
    if (time <= 0 || !isfinite(time)) return @"";
    double delta = MAX(0, now-time);
    if (delta < 60) return @"now";
    const int periods[] = {31536000, 2592000, 604800, 86400, 3600, 60};
    NSArray *units = @[@"y", @"mo", @"w", @"d", @"h", @"m"];
    for (int i=0; i<6; ++i)
        if (delta >= periods[i]) return [NSString stringWithFormat:@"%.0f%@",floor(delta/periods[i]),units[i]];
    return @"";
}

// Only load Reddit's thumbnail and avatar hosts, never contact a result's linked site.
static NSURL *RFAsset(id string) {
    if (![RFString(string) hasPrefix:@"https://"]) return nil;
    NSURL *url = [NSURL URLWithString:RFUnescape(string)];
    NSString *host = url.host.lowercaseString;
    if (url.user || url.password || url.port) return nil;
    return [host hasSuffix:@".redd.it"] || [host hasSuffix:@".redditmedia.com"] ||
           [host hasSuffix:@".redditstatic.com"] || [host hasSuffix:@".reddit.com"] ? url : nil;
}

static NSURL *RFThumb(NSDictionary *data) {
    NSDictionary *image = RFDict(RFArray(RFDict(data[@"preview"])[@"images"]).firstObject);
    NSURL *smaller = nil;
    for (id value in RFArray(image[@"resolutions"])) {
        NSDictionary *candidate = RFDict(value);
        NSURL *url = RFAsset(candidate[@"url"]);
        if (!url) continue;
        smaller = url;
        if (RFNumber(candidate[@"width"]).integerValue >= 200) return url;
    }
    NSURL *thumb = smaller ?: RFAsset(data[@"thumbnail"]);
    if (thumb) return thumb;
    NSString *key = RFString(RFDict(RFArray(RFDict(data[@"gallery_data"])[@"items"]).firstObject)[@"media_id"]);
    NSDictionary *media = RFDict(RFDict(data[@"media_metadata"])[key]);
    for (id candidate in RFArray(media[@"p"])) {
        NSURL *url = RFAsset(RFDict(candidate)[@"u"]);
        if (url) return url;
    }
    return RFAsset(RFDict(image[@"source"])[@"url"]);
}

static NSURL *RFResultURL(NSString *group, NSString *name) {
    if (!name.length || name.length > 100 || [name containsString:@"/"] ||
        [name isEqualToString:@".."] || [name isEqualToString:@"."]) return nil;
    NSURLComponents *c = [NSURLComponents componentsWithString:@"https://www.reddit.com/"];
    c.path = [NSString stringWithFormat:@"/%@/%@/",group,name];
    return c.URL;
}

@implementation RFSearchHit
@end

static RFSearchHit *RFMakeHit(RFSearchTab kind, NSDictionary *d) {
    RFSearchHit *hit = [RFSearchHit new];
    hit.adult = RFFlag(d[@"over_18"]) || RFFlag(d[@"over18"]);
    if (kind == RFSearchCommunities) {
        hit.name = RFString(d[@"display_name"]);
        if (!RFSearchSlug(hit.name) || [hit.name.lowercaseString hasPrefix:@"u_"]) return nil;
        hit.url = RFResultURL(@"r",hit.name);
        hit.avatar = RFAsset(d[@"community_icon"]) ?: RFAsset(d[@"icon_img"]);
        hit.subscribed = RFNumber(d[@"user_is_subscriber"]);
        NSNumber *count = RFNumber(d[@"subscribers"]);
        hit.title = count ? [NSString stringWithFormat:@"%@ member%@",RFSearchCount(count.integerValue),
                             count.integerValue == 1 ? @"" : @"s"] : @"";
        hit.summary = RFUnescape(d[@"public_description"]);
        if (!hit.summary.length) hit.summary = RFUnescape(d[@"title"]);
    } else if (kind == RFSearchProfiles) {
        NSDictionary *profile = RFDict(d[@"subreddit"]);
        hit.name = RFString(d[@"name"]);
        hit.url = RFResultURL(@"user",hit.name);
        hit.adult |= RFFlag(profile[@"over_18"]);
        hit.avatar = RFAsset(d[@"icon_img"]) ?: RFAsset(d[@"snoovatar_img"]);
        NSNumber *karma = RFNumber(d[@"total_karma"]);
        hit.title = karma ? [RFSearchCount(karma.integerValue) stringByAppendingString:@" karma"] : @"";
        hit.summary = RFUnescape(profile[@"public_description"]);
        if (!hit.summary.length) hit.summary = RFUnescape(profile[@"title"]);
    } else {
        hit.name = RFString(d[@"subreddit"]);
        hit.title = RFUnescape(d[@"title"]);
        if (!hit.title.length || !hit.name.length || RFFlag(d[@"hidden"]) || RFFlag(d[@"author_is_blocked"])) return nil;
        NSString *path = RFString(d[@"permalink"]);
        if ([path hasPrefix:@"/r/"] && [path containsString:@"/comments/"])
            hit.url = [NSURL URLWithString:[@"https://www.reddit.com" stringByAppendingString:path]];
        if (!hit.url) hit.url = RFResultURL(@"comments",RFString(d[@"id"]));
        hit.postID = RFString(d[@"id"]);
        if (hit.postID.length > 20 || [hit.postID rangeOfCharacterFromSet:
            NSCharacterSet.alphanumericCharacterSet.invertedSet].location != NSNotFound) hit.postID = nil;
        hit.created = RFNumber(d[@"created_utc"]).doubleValue;
        NSInteger score = RFNumber(d[@"score"]).integerValue, comments = RFNumber(d[@"num_comments"]).integerValue;
        NSString *votes = RFFlag(d[@"hide_score"]) || !RFNumber(d[@"score"]) ? @"Vote" :
            [NSString stringWithFormat:@"%@ upvote%@",RFSearchCount(score),score == 1 ? @"" : @"s"];
        hit.summary = [NSString stringWithFormat:@"%@  ·  %@ comment%@",votes,RFSearchCount(comments),comments == 1 ? @"" : @"s"];
        NSDictionary *parent = RFDict(RFArray(d[@"crosspost_parent_list"]).firstObject);
        NSDictionary *m = parent ?: d;
        hit.adult |= RFFlag(m[@"over_18"]);
        hit.spoiler = RFFlag(d[@"spoiler"]) || RFFlag(m[@"spoiler"]);
        hit.avatar = RFAsset(RFDict(d[@"sr_detail"])[@"community_icon"]) ?: RFAsset(RFDict(d[@"sr_detail"])[@"icon_img"]);
        hit.thumbnail = RFThumb(d) ?: (parent ? RFThumb(parent) : nil);
        NSString *hint = RFString(m[@"post_hint"]);
        NSString *extension = [NSURL URLWithString:RFString(m[@"url"])].pathExtension.lowercaseString;
        hit.video = RFFlag(m[@"is_video"]) || [hint hasSuffix:@":video"] ||
                    [RFString(m[@"domain"]) isEqualToString:@"v.redd.it"] ||
                    (extension && [@[@"mp4",@"mov",@"webm"] containsObject:extension]);
        hit.gallery = RFFlag(m[@"is_gallery"]) || RFDict(m[@"gallery_data"]) != nil;
        hit.media = hit.video || hit.gallery || [hint isEqualToString:@"image"] ||
                    [RFString(m[@"domain"]) isEqualToString:@"i.redd.it"] ||
                    (extension && [@[@"jpg",@"jpeg",@"png",@"gif",@"gifv",@"webp",@"avif"] containsObject:extension]);
        if (!hit.media && !RFFlag(m[@"is_self"]) && ![RFString(m[@"domain"]) hasPrefix:@"self."])
            hit.domain = RFString(m[@"domain"]);
    }
    return hit.url ? hit : nil;
}

@implementation RFSearchPage {
    NSMutableArray<RFSearchHit *> *_rows;
    NSMutableSet<NSString *> *_seen;
    NSMutableSet<NSString *> *_cursors;
}
@synthesize after = _after;

- (instancetype)initWithKind:(RFSearchTab)kind {
    if ((self = [super init])) {
        _kind = kind;
        _rows = [NSMutableArray new];
        _seen = [NSMutableSet new];
        _cursors = [NSMutableSet new];
    }
    return self;
}
- (NSArray<RFSearchHit *> *)hits { return _rows; }
- (NSString *)path { return self.kind == RFSearchCommunities ? @"subreddits/search.json" : @"search.json"; }
- (NSString *)pathForTerm:(NSString *)term {
    return self.kind == RFSearchCommunities && !term.length ? @"subreddits/popular.json" : self.path;
}
- (NSDictionary *)parametersForTerm:(NSString *)term {
    NSMutableDictionary *p = [@{@"raw_json":@"1", @"limit":@"25"} mutableCopy];
    if (term.length) p[@"q"] = term;
    if (self.kind != RFSearchCommunities) p[@"type"] = self.kind == RFSearchProfiles ? @"user" : @"link";
    if (self.kind == RFSearchPosts) {
        p[@"sort"] = @"relevance";
        p[@"sr_detail"] = @"1";
    }
    if (_after.length) p[@"after"] = _after;
    return p;
}
- (BOOL)hasExactMatch:(NSString *)name {
    return _rows.count && [_rows.firstObject.name caseInsensitiveCompare:name] == NSOrderedSame;
}
- (void)insert:(RFSearchHit *)hit term:(NSString *)term {
    NSString *key = hit.url.absoluteString.lowercaseString;
    if (!key || [_seen containsObject:key]) return;
    [_seen addObject:key];
    if (_kind != RFSearchPosts && [hit.name caseInsensitiveCompare:term] == NSOrderedSame)
        [_rows insertObject:hit atIndex:0];
    else [_rows addObject:hit];
}
- (void)prependExactCommunity:(NSDictionary *)data term:(NSString *)term {
    if (_kind != RFSearchCommunities || !RFSearchSlug(term)) return;
    RFSearchHit *hit = RFMakeHit(_kind,RFDict(data));
    if (hit && [hit.name caseInsensitiveCompare:term] == NSOrderedSame) [self insert:hit term:term];
}
- (BOOL)appendResponse:(id)response term:(NSString *)term hide:(BOOL (^)(NSDictionary *))hide {
    NSDictionary *listing = RFDict(RFDict(response)[@"data"]);
    NSArray *children = RFArray(listing[@"children"]);
    if (!children) return NO;
    NSString *expected = _kind == RFSearchCommunities ? @"t5" : _kind == RFSearchProfiles ? @"t2" : @"t3";
    BOOL matching = NO;
    for (id child in children) {
        NSDictionary *item = RFDict(child);
        NSDictionary *data = RFDict(item[@"data"]);
        NSString *type = RFString(item[@"kind"]);
        if (!data || (![type isEqualToString:expected] &&
            !(_kind == RFSearchProfiles && [type isEqualToString:@"user"]))) continue;
        matching = YES;
        if (_kind == RFSearchPosts && hide && hide(data)) continue;
        [self insert:RFMakeHit(_kind,data) term:term];
    }
    if (children.count && !matching) return NO;
    NSString *next = RFString(listing[@"after"]);
    _after = next.length && ![_cursors containsObject:next] ? [next copy] : nil;
    if (_after) [_cursors addObject:_after];
    return YES;
}

// Community listings contain recent comments. Thread responses are [post, comments].
// In the latter only show comments that really contain the search words.
- (void)addChildren:(NSArray *)children words:(NSArray<NSString *> *)words community:(NSString *)community depth:(int)depth {
    if (depth > 4) return;
    for (id child in children) {
        NSDictionary *entry = RFDict(child);
        if (![RFString(entry[@"kind"]) isEqualToString:@"t1"]) continue;
        NSDictionary *d = RFDict(entry[@"data"]);
        NSDictionary *replies = RFDict(RFDict(d[@"replies"])[@"data"]);
        if (replies) [self addChildren:RFArray(replies[@"children"]) words:words community:community depth:depth+1];
        NSString *body = RFUnescape(d[@"body"]);
        NSString *name = RFString(d[@"subreddit"]);
        if (!body.length || !name.length || [body isEqualToString:@"[deleted]"] ||
            [body isEqualToString:@"[removed]"] || RFFlag(d[@"author_is_blocked"]) ||
            [body containsString:@">!"]) continue;
        if (community.length && [name caseInsensitiveCompare:community] != NSOrderedSame) continue;
        BOOL match = YES;
        for (NSString *word in words) {
            if (word.length && ![body localizedCaseInsensitiveContainsString:word]) { match = NO; break; }
        }
        if (!match) continue;
        NSString *path = RFString(d[@"permalink"]);
        if (![path hasPrefix:@"/r/"] || ![path containsString:@"/comments/"]) continue;
        RFSearchHit *hit = [RFSearchHit new];
        hit.name = name;
        hit.author = RFString(d[@"author"]);
        hit.url = [NSURL URLWithString:[@"https://www.reddit.com" stringByAppendingString:path]];
        hit.title = body;
        hit.adult = RFFlag(d[@"over_18"]);
        hit.created = RFNumber(d[@"created_utc"]).doubleValue;
        NSInteger votes = RFNumber(d[@"score"]).integerValue;
        NSString *score = RFFlag(d[@"score_hidden"]) || !RFNumber(d[@"score"]) ? @"" :
            [NSString stringWithFormat:@"  ·  %@ upvote%@",RFSearchCount(votes),votes == 1 ? @"" : @"s"];
        hit.summary = [NSString stringWithFormat:@"u/%@%@",hit.author.length ? hit.author : @"[deleted]",score];
        [self insert:hit term:@""];
    }
}
- (BOOL)appendComments:(id)response matching:(NSString *)term community:(NSString *)community {
    NSArray *thread = RFArray(response);
    NSDictionary *listing = RFDict(RFDict(thread.count > 1 ? thread[1] : response)[@"data"]);
    NSArray *children = RFArray(listing[@"children"]);
    if (!children) return NO;
    NSArray *words = [term componentsSeparatedByCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    [self addChildren:children words:words community:community depth:0];
    if (community.length) {
        NSString *cursor = RFString(listing[@"after"]);
        _after = cursor.length && ![_cursors containsObject:cursor] ? [cursor copy] : nil;
        if (_after) [_cursors addObject:_after];
    }
    return YES;
}
@end
