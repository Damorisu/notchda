// Copyright (c) 2026 Notchda contributors
// This file is licensed under the BSD 3-Clause License.

#import <Foundation/Foundation.h>

#import "MediaRemoteAdapter.h"
#import "adapter/env.h"
#import "adapter/globals.h"
#import "adapter/now_playing.h"
#import "private/MediaRemote.h"
#import "utility/helpers.h"

#define FEEDBACK_METADATA_TIMEOUT_MILLIS 2000

static NSDictionary *readCurrentNowPlayingInformation(void) {
    dispatch_semaphore_t semaphore = dispatch_semaphore_create(0);
    __block NSDictionary *information = nil;

    g_mediaRemote.getNowPlayingInfo(
        g_serialdispatchQueue, ^(NSDictionary *currentInformation) {
          information = [currentInformation copy];
          dispatch_semaphore_signal(semaphore);
        });

    dispatch_time_t timeout = dispatch_time(
        DISPATCH_TIME_NOW,
        FEEDBACK_METADATA_TIMEOUT_MILLIS * NSEC_PER_MSEC);
    if (dispatch_semaphore_wait(semaphore, timeout) != 0) {
        failf(@"Reading now playing metadata for feedback timed out after %d "
              @"milliseconds",
              FEEDBACK_METADATA_TIMEOUT_MILLIS);
    }
    if (information.count == 0) {
        fail(@"No now playing metadata is available for feedback");
    }
    return information;
}

static BOOL metadataFlagIsEnabled(NSDictionary *information, NSString *key) {
    id value = information[key];
    return [value respondsToSelector:@selector(boolValue)] &&
           [value boolValue];
}

static id usableIdentifier(id value) {
    if (value == nil || value == [NSNull null]) {
        return nil;
    }
    if ([value isKindOfClass:[NSString class]]) {
        NSString *trimmed = [(NSString *)value
            stringByTrimmingCharactersInSet:
                [NSCharacterSet whitespaceAndNewlineCharacterSet]];
        return trimmed.length > 0 ? value : nil;
    }
    // MediaRemote identifiers are normally strings, but some players expose
    // numeric persistent IDs. Preserve those verbatim for the private API.
    if ([value isKindOfClass:[NSNumber class]]) {
        return value;
    }
    return nil;
}

static NSDictionary *feedbackUserInfo(NSDictionary *information) {
    id trackIdentifier =
        usableIdentifier(information[kMRMediaRemoteNowPlayingInfoUniqueIdentifier]);
    if (trackIdentifier == nil) {
        trackIdentifier = usableIdentifier(
            information[kMRMediaRemoteNowPlayingInfoContentItemIdentifier]);
    }
    if (trackIdentifier == nil) {
        fail(@"The current track does not provide an identifier for feedback");
    }

    NSMutableDictionary *userInfo = [@{
        kMRMediaRemoteOptionTrackID : trackIdentifier,
    } mutableCopy];

    id stationIdentifier = usableIdentifier(
        information[kMRMediaRemoteNowPlayingInfoRadioStationIdentifier]);
    id stationHash = usableIdentifier(
        information[kMRMediaRemoteNowPlayingInfoRadioStationHash]);
    if ((stationIdentifier == nil) != (stationHash == nil)) {
        fail(@"The current track provides incomplete station identifiers for "
             @"feedback");
    }
    if (stationIdentifier != nil) {
        userInfo[kMRMediaRemoteOptionStationID] = stationIdentifier;
        userInfo[kMRMediaRemoteOptionStationHash] = stationHash;
    }
    return [userInfo copy];
}

void adapter_feedback(MRAFeedback feedback) {
    NSString *supportKey = nil;
    MRCommand command = kMRLikeTrack;
    NSString *name = nil;

    switch (feedback) {
    case kMRAFeedbackLike:
        supportKey = kMRMediaRemoteNowPlayingInfoSupportsIsLiked;
        command = kMRLikeTrack;
        name = @"like";
        break;
    case kMRAFeedbackDislike:
        supportKey = kMRMediaRemoteNowPlayingInfoSupportsIsBanned;
        command = kMRBanTrack;
        name = @"dislike";
        break;
    default:
        failf(@"Invalid feedback value: %d", feedback);
    }

    NSDictionary *information = readCurrentNowPlayingInformation();
    if (!metadataFlagIsEnabled(information, supportKey)) {
        failf(@"The now playing application does not support '%@' feedback",
              name);
    }

    NSDictionary *userInfo = feedbackUserInfo(information);
    if (!g_mediaRemote.sendCommand(command, userInfo)) {
        failf(@"Failed to send '%@' feedback", name);
    }
    waitForCommandCompletion();
}

static MRAFeedback feedback_0_feedback(void) {
    NSString *value =
        getEnvFuncParamSafe(@"adapter_feedback", 0, @"feedback");
    if ([value isEqualToString:@"like"]) {
        return kMRAFeedbackLike;
    }
    if ([value isEqualToString:@"dislike"]) {
        return kMRAFeedbackDislike;
    }
    failf(@"Invalid feedback: '%@' (expected 'like' or 'dislike')", value);
    return kMRAFeedbackLike;
}

void adapter_feedback_env() { adapter_feedback(feedback_0_feedback()); }
