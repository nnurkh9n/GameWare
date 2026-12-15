// Host-side Foundation tests. No game process or UIKit is required.
#import <Foundation/Foundation.h>
#include "GWConfig.hpp"
#include <cmath>
#include <cstdio>
#include <cstdlib>
#include <cstring>

namespace gw {
static NSUserDefaults* testDefaults = nil;
NSUserDefaults* ConfigTestDefaults() { return testDefaults; }
void Log(const char*, ...) {}
}

static void Require(bool condition, const char* message) {
    if (condition) return;
    [NSException raise:@"GWTestFailure" format:@"%s", message];
}

int main() {
    @autoreleasepool {
        using namespace gw;
        // All config writes use a disposable suite, never the host domain.
        NSString* domain = [NSString stringWithFormat:@"gw.tests.%@", NSUUID.UUID.UUIDString];
        NSUserDefaults* defaults = [[NSUserDefaults alloc] initWithSuiteName:domain];
        testDefaults = defaults;
        NSUserDefaults* host = NSUserDefaults.standardUserDefaults;
        id hostState = [host objectForKey:@"gw.state"];
        id hostPresets = [host objectForKey:@"gw.presets"];
        @try {
        Require(defaults != nil, "Isolated defaults suite created");

        ResetDefaults();
        Require(!Cfg().rageEnabled && !Cfg().radarHack && !Cfg().wallhack,
                "Gameplay masters must default to off");
        Require(Cfg().fabSize == 56 && Cfg().menuScale == 1.0f, "UI defaults");
        Cfg().radarHack = true;
        Cfg().fabSize = 90;
        Cfg().menuScale = 0.8f;
        std::strcpy(Cfg().identityName, "Roundtrip");
        SaveConfig();
        Cfg() = Config{};
        LoadConfig();
        Require(Cfg().radarHack && Cfg().fabSize == 90, "Boolean/integer roundtrip");
        Require(std::fabs(Cfg().menuScale - 0.8f) < 0.001f, "Float roundtrip");
        Require(std::strcmp(Cfg().identityName, "Roundtrip") == 0, "String roundtrip");

        SaveNamedConfig("z-last");
        SaveNamedConfig("a-first");
        Cfg().fabSize = 40;
        Require(LoadNamedConfig("a-first") && Cfg().fabSize == 90, "Preset restore");
        auto names = ListNamedConfigs();
        Require(names.size() == 2 && names[0] == "a-first", "Sorted preset listing");
        DeleteNamedConfig("a-first");
        Require(!LoadNamedConfig("a-first"), "Deleted preset must not load");

        [defaults setObject:@{@"fabSize": @999, @"ui.menuScale": @99,
                              @"fov": @"wrong type", @"fabX": @(NAN),
                              @"identityName": [@"x" stringByPaddingToLength:200
                                                           withString:@"x" startingAtIndex:0]}
                     forKey:@"gw.state"];
        Cfg() = Config{};
        LoadConfig();
        Require(Cfg().fabSize == 110 && Cfg().menuScale == 1.25f, "UI bounds");
        Require(Cfg().aimFovPx == 140.0f && Cfg().fabX == -1, "Invalid values ignored");
        Require(std::strlen(Cfg().identityName) == 47, "String bounded and terminated");
        ResetDefaults();
        Require(Cfg().identityName[0] == 0 && !Cfg().radarHack, "Full defaults reset");
        id currentState = [host objectForKey:@"gw.state"];
        id currentPresets = [host objectForKey:@"gw.presets"];
        Require(hostState == currentState || [hostState isEqual:currentState],
                "Host state unchanged");
        Require(hostPresets == currentPresets || [hostPresets isEqual:currentPresets],
                "Host presets unchanged");
        } @catch (NSException* exception) {
            fprintf(stderr, "FAIL: %s\n", exception.reason.UTF8String);
            return 1;
        } @finally {
            [defaults removePersistentDomainForName:domain];
            [defaults synchronize];
            testDefaults = nil;
        }
        puts("Config Foundation tests passed");
    }
}
