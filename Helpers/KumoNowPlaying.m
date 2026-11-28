// Reads the system-wide Now Playing info (the same source as Control Center) and prints it
// to stdout as one JSON line per change.
//
// Since macOS 15.4, MediaRemote only returns Now Playing info to Apple-entitled processes.
// Kumo runs this code inside /usr/bin/perl (an Apple binary that is allowed) via DynaLoader,
// the approach popularised by ungive/mediaremote-adapter. Commands (play, pause, skip) are
// not restricted, so Kumo sends those itself.
#import <Foundation/Foundation.h>
#include <dlfcn.h>
#include <unistd.h>

typedef void (*MRGetInfo)(dispatch_queue_t, void (^)(NSDictionary *));
typedef void (*MRGetPID)(dispatch_queue_t, void (^)(int));
typedef void (*MRGetPlaying)(dispatch_queue_t, void (^)(Boolean));
typedef void (*MRRegister)(dispatch_queue_t);

static MRGetInfo getInfo;
static MRGetPID getPID;
static MRGetPlaying getPlaying;
static dispatch_queue_t queue;
static NSString *lastLine;
static NSUInteger lastArtworkHash;

static void emit(void) {
    getInfo(queue, ^(NSDictionary *info) {
        getPID(queue, ^(int pid) {
            getPlaying(queue, ^(Boolean playing) {
                NSMutableDictionary *out = [NSMutableDictionary dictionary];
                out[@"pid"] = @(pid);
                out[@"playing"] = @(playing);
                NSDictionary *keys = @{
                    @"kMRMediaRemoteNowPlayingInfoTitle": @"title",
                    @"kMRMediaRemoteNowPlayingInfoArtist": @"artist",
                    @"kMRMediaRemoteNowPlayingInfoAlbum": @"album",
                    @"kMRMediaRemoteNowPlayingInfoDuration": @"duration",
                    @"kMRMediaRemoteNowPlayingInfoElapsedTime": @"elapsed",
                    @"kMRMediaRemoteNowPlayingInfoPlaybackRate": @"rate",
                };
                for (NSString *key in keys) {
                    id value = info[key];
                    if ([value isKindOfClass:NSString.class] || [value isKindOfClass:NSNumber.class]) out[keys[key]] = value;
                }
                id stamp = info[@"kMRMediaRemoteNowPlayingInfoTimestamp"];
                if ([stamp isKindOfClass:NSDate.class]) out[@"timestamp"] = @([stamp timeIntervalSince1970]);

                // Artwork is only sent when it changes, to keep lines small.
                NSData *art = info[@"kMRMediaRemoteNowPlayingInfoArtworkData"];
                NSUInteger artHash = [art isKindOfClass:NSData.class] ? art.hash ^ art.length : 0;
                out[@"artworkId"] = @(artHash);
                NSData *json = [NSJSONSerialization dataWithJSONObject:out options:NSJSONWritingSortedKeys error:nil];
                NSString *line = [[NSString alloc] initWithData:json encoding:NSUTF8StringEncoding];
                if (artHash != lastArtworkHash) {
                    lastArtworkHash = artHash;
                    if (artHash && art.length < 3 * 1024 * 1024) out[@"artwork"] = [art base64EncodedStringWithOptions:0];
                    json = [NSJSONSerialization dataWithJSONObject:out options:NSJSONWritingSortedKeys error:nil];
                    lastLine = nil;
                }
                if ([line isEqualToString:lastLine]) return;
                lastLine = line;
                fwrite(json.bytes, 1, json.length, stdout);
                fputc('\n', stdout);
                fflush(stdout);
            });
        });
    });
}

void kumo_now_playing_run(void) {
    void *mr = dlopen("/System/Library/PrivateFrameworks/MediaRemote.framework/MediaRemote", RTLD_NOW);
    if (!mr) exit(2);
    getInfo = (MRGetInfo)dlsym(mr, "MRMediaRemoteGetNowPlayingInfo");
    getPID = (MRGetPID)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationPID");
    getPlaying = (MRGetPlaying)dlsym(mr, "MRMediaRemoteGetNowPlayingApplicationIsPlaying");
    MRRegister reg = (MRRegister)dlsym(mr, "MRMediaRemoteRegisterForNowPlayingNotifications");
    if (!getInfo || !getPID || !getPlaying || !reg) exit(3);

    queue = dispatch_queue_create("kumo.nowplaying", DISPATCH_QUEUE_SERIAL);
    reg(queue);
    for (NSString *name in @[@"kMRMediaRemoteNowPlayingInfoDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationIsPlayingDidChangeNotification",
                             @"kMRMediaRemoteNowPlayingApplicationDidChangeNotification"]) {
        [NSNotificationCenter.defaultCenter addObserverForName:name object:nil queue:nil
                                                    usingBlock:^(NSNotification *n) { emit(); }];
    }

    // Quit when Kumo goes away (stdin closes).
    dispatch_source_t input = dispatch_source_create(DISPATCH_SOURCE_TYPE_READ, STDIN_FILENO, 0, queue);
    dispatch_source_set_event_handler(input, ^{
        char buf[256];
        if (read(STDIN_FILENO, buf, sizeof buf) <= 0) exit(0);
    });
    dispatch_resume(input);

    // A slow safety poll (every 15 s) in case a player doesn't post change notifications.
    dispatch_source_t timer = dispatch_source_create(DISPATCH_SOURCE_TYPE_TIMER, 0, 0, queue);
    dispatch_source_set_timer(timer, DISPATCH_TIME_NOW, 15 * NSEC_PER_SEC, 5 * NSEC_PER_SEC);
    dispatch_source_set_event_handler(timer, ^{ emit(); });
    dispatch_resume(timer);

    CFRunLoopRun();
}
