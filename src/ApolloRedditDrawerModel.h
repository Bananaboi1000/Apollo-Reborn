#pragma once
#import <Foundation/Foundation.h>
#import "ApolloRedditSearchModel.h"
#include <math.h>

// A 350 pt menu on a 460 pt cover, with space to tap outside it.
static inline double RFDrawerWidth(double width) {
    return floor(fmax(0, fmin(width - 54, fmin(380, fmax(270, width * .76)))));
}

static inline BOOL RFDrawerShouldClose(double travel, double velocity, double width) {
    return velocity < -475 || (velocity <= 200 && travel >= width * .32);
}

static inline NSString *RFDrawerName(id value) {
    if (![value isKindOfClass:NSString.class]) return nil;
    NSString *name = [value stringByTrimmingCharactersInSet:NSCharacterSet.whitespaceAndNewlineCharacterSet];
    name = [name stringByTrimmingCharactersInSet:[NSCharacterSet characterSetWithCharactersInString:@"/"]];
    if ([name.lowercaseString hasPrefix:@"r/"]) name = [name substringFromIndex:2];
    if ([name.lowercaseString hasPrefix:@"u_"] || !RFSearchSlug(name)) return nil;
    return name;
}

// The active account's favorites keep their stored ordering. Subscriptions
// use their display casing, omit profiles, and appear only once.
static inline NSArray<NSString *> *RFDrawerNames(NSArray *names, NSArray *favorites, BOOL sort) {
    NSMutableArray<NSString *> *list = [NSMutableArray array];
    NSMutableSet<NSString *> *seen = [NSMutableSet set];
    for (id item in favorites) {
        NSString *name = RFDrawerName(item);
        if (!name || [seen containsObject:name.lowercaseString]) continue;
        [seen addObject:name.lowercaseString];
        [list addObject:name];
    }
    NSMutableArray<NSString *> *rest = [NSMutableArray array];
    for (id item in names) {
        NSString *name = RFDrawerName(item);
        if (!name || [seen containsObject:name.lowercaseString]) continue;
        [seen addObject:name.lowercaseString];
        [rest addObject:name];
    }
    if (sort) [rest sortUsingSelector:@selector(localizedCaseInsensitiveCompare:)];
    [list addObjectsFromArray:rest];
    return list;
}

static inline NSArray<NSString *> *RFDrawerChangingFavorite(NSArray *current, NSString *name, BOOL add) {
    if (!RFSearchSlug(name)) return current;
    NSMutableArray *result = [NSMutableArray array];
    BOOL found = NO;
    for (id entry in current) {
        if ([RFDrawerName(entry).lowercaseString isEqualToString:name.lowercaseString]) {
            found = YES;
            if (!add) continue;
        }
        [result addObject:entry];
    }
    if (add && !found) [result addObject:name];
    return result;
}
