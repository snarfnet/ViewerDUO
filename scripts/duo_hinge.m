// Moves the hinge of an iPhone Duo simulator: duo_hinge <degrees>, 0 = closed, 180 = flat.
//
// For screenshots only. simctl starts every iPhone Duo closed and has no command to open it, so the inner display stayed
// black. This runs inside the simulator (simctl spawn) and asks the test service SpringBoard itself has for this. The
// service is private and may be gone with any Xcode; the app does not know about it, and a failure here only costs
// pictures. How to reach it was found out by devicehubctl (Chris Thoma, MIT licence, github.com/christhoma/devicehubctl).
#import <Foundation/Foundation.h>
#import <dlfcn.h>

/// Filled in by Apple's own parser and handed on as it is.
typedef struct { int64_t words[8]; } SwapSettings;

@interface NSObject (SpringBoardDisplayTool)
- (void)swapDisplayWithSettings:(SwapSettings)settings completionHandler:(void (^)(NSError *))done;
- (void)unlockForTestingWithCompletion:(void (^)(void))done;
@end

int main(int argc, char **argv) {
    @autoreleasepool {
        double degrees = argc > 1 ? atof(argv[1]) : 180;
        NSString *root = @"/System/Library/PrivateFrameworks/";
        dlopen([root stringByAppendingString:@"SpringBoardServices.framework/SpringBoardServices"].UTF8String, RTLD_NOW);
        void *lib = dlopen([root stringByAppendingString:@"SpringBoardFoundation.framework/SpringBoardFoundation"].UTF8String, RTLD_NOW);
        BOOL (*parse)(NSArray *, SwapSettings *, NSError **) = lib ? dlsym(lib, "SBFDisplayToolSwapSettingsFromArguments") : NULL;
        NSObject *tool = [NSClassFromString(@"SBSDisplayToolServiceConnection") new];
        if (!parse || !tool) { fprintf(stderr, "this simulator has no hinge service\n"); return 3; }

        SwapSettings settings = {0};
        NSError *error = nil;
        NSArray *arguments = @[[NSString stringWithFormat:@"-position=%.4f", degrees / 180], @"-duration=1", @"-wait"];
        if (!parse(arguments, &settings, &error)) { fprintf(stderr, "%s\n", error.localizedDescription.UTF8String); return 2; }

        for (int attempt = 0; attempt < 10; attempt++) {
            __block NSError *answer = [NSError errorWithDomain:@"duo_hinge" code:1 userInfo:@{NSLocalizedDescriptionKey: @"no answer"}];
            dispatch_semaphore_t done = dispatch_semaphore_create(0);
            [tool swapDisplayWithSettings:settings completionHandler:^(NSError *e) { answer = e; dispatch_semaphore_signal(done); }];
            dispatch_semaphore_wait(done, dispatch_time(DISPATCH_TIME_NOW, 20 * NSEC_PER_SEC));
            error = answer;
            if (!error) break;
            // Another fold may still be on its way.
            usleep(700000);
        }
        dispatch_semaphore_t unlocked = dispatch_semaphore_create(0);
        [tool unlockForTestingWithCompletion:^{ dispatch_semaphore_signal(unlocked); }];
        dispatch_semaphore_wait(unlocked, dispatch_time(DISPATCH_TIME_NOW, 3 * NSEC_PER_SEC));
        if (error) { fprintf(stderr, "%s\n", error.localizedDescription.UTF8String); return 1; }
        printf("hinge at %.0f degrees\n", degrees);
        return 0;
    }
}
