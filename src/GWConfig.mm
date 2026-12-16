#include "GWConfig.hpp"
#include "GWRuntime.hpp"

#import <Foundation/Foundation.h>
#include <cstring>
#include <algorithm>
#include <cmath>

namespace gw {

const Palette kPalettes[] = {
    {"Red", 1.00f, 0.16f, 0.16f}, {"Orange", 1.00f, 0.52f, 0.10f},
    {"Green", 0.20f, 1.00f, 0.35f}, {"Cyan", 0.15f, 0.85f, 1.00f},
    {"Blue", 0.25f, 0.45f, 1.00f}, {"Purple", 0.70f, 0.35f, 1.00f},
    {"Pink", 1.00f, 0.35f, 0.75f}, {"White", 1.00f, 1.00f, 1.00f},
    {"Yellow", 1.00f, 0.92f, 0.20f},
};
const int kPaletteCount = sizeof(kPalettes) / sizeof(kPalettes[0]);

void PaletteColor(int index, float outRGBA[4]) {
    if (index < 0 || index >= kPaletteCount) index = 0;
    outRGBA[0] = kPalettes[index].r; outRGBA[1] = kPalettes[index].g;
    outRGBA[2] = kPalettes[index].b; outRGBA[3] = 1.0f;
}
const char* PaletteName(int index) {
    if (index < 0 || index >= kPaletteCount) index = 0;
    return kPalettes[index].name;
}

Config& Cfg() { static Config c; return c; }

// ---- generated persistence tables ---------------------------------------
template <typename T> struct Field { const char* key; T Config::*at; };

#define CF_TBL_B(name, key, def) {key, &Config::name},
#define CF_TBL_F(name, key, def) {key, &Config::name},
#define CF_TBL_I(name, key, def) {key, &Config::name},
static const Field<bool>  kBools[]  = { CF_BOOL_FIELDS(CF_TBL_B) };
static const Field<float> kFloats[] = { CF_FLOAT_FIELDS(CF_TBL_F) };
static const Field<int>   kInts[]   = { CF_INT_FIELDS(CF_TBL_I) };
#undef CF_TBL_B
#undef CF_TBL_F
#undef CF_TBL_I

static const char* kStrings[] = {
    "skinId", "invWeaponId", "invKnifeId", "invGlovesId",
    "identityName", "identityTag", "killSayText", "deathSayText",
};
static char* StringAt(Config& c, int i) {
    switch (i) {
        case 0: return c.skinId;      case 1: return c.invWeaponId;
        case 2: return c.invKnifeId;  case 3: return c.invGlovesId;
        case 4: return c.identityName;case 5: return c.identityTag;
        case 6: return c.killSayText; case 7: return c.deathSayText;
    }
    return c.skinId;
}

#ifdef GW_CONFIG_TESTING
NSUserDefaults* ConfigTestDefaults();
static NSUserDefaults* UD() { return ConfigTestDefaults(); }
#else
static NSUserDefaults* UD() { return [NSUserDefaults standardUserDefaults]; }
#endif

static void WriteTo(NSMutableDictionary* d) {
    Config& c = Cfg();
    for (const auto& f : kBools)  d[@(f.key)] = @((c.*f.at));
    for (const auto& f : kFloats) d[@(f.key)] = @((c.*f.at));
    for (const auto& f : kInts)   d[@(f.key)] = @((c.*f.at));
    for (int i = 0; i < 8; ++i) {
        NSString* k = @(kStrings[i]);
        d[k] = @(StringAt(c, i) ?: "");
    }
}

static void ReadFrom(NSDictionary* d) {
    if (![d isKindOfClass:NSDictionary.class]) return;
    Config& c = Cfg();
    for (const auto& f : kBools) {
        id v = d[@(f.key)];
        if ([v isKindOfClass:NSNumber.class]) c.*f.at = [v boolValue];
    }
    for (const auto& f : kFloats) {
        id v = d[@(f.key)];
        if ([v isKindOfClass:NSNumber.class] && std::isfinite([v floatValue]))
            c.*f.at = [v floatValue];
    }
    for (const auto& f : kInts) {
        id v = d[@(f.key)];
        if ([v isKindOfClass:NSNumber.class]) c.*f.at = [v intValue];
    }
    for (int i = 0; i < 8; ++i) {
        id v = d[@(kStrings[i])];
        if ([v isKindOfClass:[NSString class]]) {
            size_t cap = i <= 3 ? 64 : i == 4 ? 48 : i == 5 ? 32 : 96;
            strncpy(StringAt(c, i), [v UTF8String] ?: "", cap - 1);
            StringAt(c, i)[cap - 1] = 0;
        }
    }
    c.fabSize = std::clamp(c.fabSize, 40, 110);
    c.menuScale = std::clamp(c.menuScale, 0.65f, 1.25f);
    // The skin picker re-clamps these against the generated catalog; the caps
    // here only keep stale presets from pointing outside any table.
    c.invCategory  = std::clamp(c.invCategory, 0, 7);
    c.invWeaponSel = std::clamp(c.invWeaponSel, 0, 63);
    c.invSkinSel   = std::clamp(c.invSkinSel, -1, 511);
}

void LoadConfig() {
    NSDictionary* root = [UD() dictionaryForKey:@"gw.state"];
    ReadFrom(root);
    if (root) Log("[config] state restored (skin=%s)", Cfg().skinId);
    else      Log("[config] no saved state, defaults");
}

void SaveConfig() {
    NSMutableDictionary* d = [NSMutableDictionary dictionary];
    WriteTo(d);
    [UD() setObject:d forKey:@"gw.state"];
    [UD() synchronize];
}

void SaveUi() { SaveConfig(); }

void ResetDefaults() {
    Cfg() = Config{};
    SaveConfig();
    Log("[config] defaults restored");
}

void SaveNamedConfig(const std::string& name) {
    if (name.empty()) return;
    NSMutableDictionary* all = [NSMutableDictionary dictionaryWithDictionary:
                                ([UD() dictionaryForKey:@"gw.presets"] ?: @{})];
    NSMutableDictionary* d = [NSMutableDictionary dictionary];
    WriteTo(d);
    all[@(name.c_str())] = d;
    [UD() setObject:all forKey:@"gw.presets"];
    [UD() synchronize];
    Log("[config] preset \"%s\" saved", name.c_str());
}

bool LoadNamedConfig(const std::string& name) {
    NSDictionary* all = [UD() dictionaryForKey:@"gw.presets"];
    NSDictionary* d = all[@(name.c_str())];
    if (![d isKindOfClass:NSDictionary.class]) return false;
    Cfg() = Config{};
    ReadFrom(d);
    SaveConfig();
    Log("[config] preset \"%s\" loaded", name.c_str());
    return true;
}

void DeleteNamedConfig(const std::string& name) {
    NSMutableDictionary* all = [NSMutableDictionary dictionaryWithDictionary:
                                ([UD() dictionaryForKey:@"gw.presets"] ?: @{})];
    [all removeObjectForKey:@(name.c_str())];
    [UD() setObject:all forKey:@"gw.presets"];
    [UD() synchronize];
}

std::vector<std::string> ListNamedConfigs() {
    std::vector<std::string> out;
    NSDictionary* all = [UD() dictionaryForKey:@"gw.presets"];
    for (id key in all.allKeys)
        if ([key isKindOfClass:NSString.class] && [key UTF8String])
            out.push_back([key UTF8String]);
    std::sort(out.begin(), out.end());
    return out;
}

} // namespace gw
