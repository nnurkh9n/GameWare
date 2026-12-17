// GWConfig.hpp - declarative settings tree for the in-game panel.
//
// Field lists use X-macros so the Config struct, the persistence tables and
// the UI bindings all come from one definition. Everything is off/conservative
// by default. Settings are consumed by the runtime feature engine in
// GWFeatures.mm; FILL entries mark targets that still require build-specific
// resolution and are reported as partial/unresolved until then.

#pragma once

#include <cstring>
#include <string>
#include <vector>

namespace gw {

struct Palette { const char* name; float r, g, b; };
extern const Palette kPalettes[];
extern const int     kPaletteCount;
void PaletteColor(int index, float outRGBA[4]);
const char* PaletteName(int index);

enum AimPart { AimHead = 0, AimChest = 1, AimNeck = 2, AimNearest = 3 };

// ---- field catalog: X(name, storage-key, default) ------------------------
#define CF_BOOL_FIELDS(X) \
    /* master (resolvable) */ \
    X(wallhack,            "wallhack",          false) \
    X(noCulling,           "noCulling",         false) \
    X(aimAssist,           "aim",               false) \
    X(skinChanger,         "skins",             false) \
    X(showMenu,            "menu",              false) \
    /* offense */ \
    X(hwidSpoof,           "feat.hwid",         false) \
    X(unlockAllSkins,      "inv.unlockall",     false) /* FILL: entry injection from template */ \
    X(killAllPlayers,      "feat.killall",      false) /* FILL: remote PunRPC Suicide */ \
    X(laggerOn,            "feat.lagger",       false) /* FILL: remote PunRPC SetHidden */ \
    /* visuals (resolvable) */ \
    X(espBox,              "espBox",            false) \
    X(espHealth,           "espHealth",         false) \
    X(espName,             "espName",           false) \
    X(espDistance,         "espDist",           false) \
    X(espTeamCheck,        "espTeam",           false) \
    /* aim tuning (resolvable) */ \
    X(aimIgnoreTeammates,  "ignoreTeam",        true) \
    /* Rage / MAIN */ \
    X(rageEnabled,         "rage.on",           false) /* FILL: master gate for rage profile */ \
    X(rageSilentAim,       "rage.silent",       false) /* FILL: needs outbound-angle channel */ \
    X(rageAutoFire,        "rage.autofire",     false) /* FILL */ \
    X(rageRefineShot,      "rage.refine",       false) /* FILL */ \
    X(rageRapidFire,       "rage.rapid",        false) /* FILL */ \
    X(rageSpoofFps,        "rage.spoffps",      false) /* FILL */ \
    X(rageFovOn,           "rage.fov.on",       false) /* FILL */ \
    X(rageSelftrack,       "rage.selftrack",    false) /* FILL */ \
    /* Rage / SELECTION */ \
    X(rageHitHead,         "rage.hitHead",      true)  /* FILL: bone selection */ \
    X(rageHitChest,        "rage.hitChest",     false) /* FILL */ \
    X(rageHitStomach,      "rage.hitStomach",   false) /* FILL */ \
    X(rageHitArms,         "rage.hitArms",      false) /* FILL */ \
    X(rageHitLegs,         "rage.hitLegs",      false) /* FILL */ \
    X(rageHitFeet,         "rage.hitFeet",      false) /* FILL */ \
    X(rageExtrapolation,   "rage.extrap",       false) /* FILL */ \
    X(rageHitChance,       "rage.hitChance",    false) /* FILL */ \
    X(rageDoubleTapHC,     "rage.dt.hc",        false) /* FILL */ \
    X(rageStrict,          "rage.strict",       false) /* FILL */ \
    X(rageQuickScope,      "rage.quickscope",   false) /* FILL */ \
    /* Rage / OTHER */ \
    X(rageDelayOnPeek,     "rage.delay.peek",   false) /* FILL */ \
    X(rageDelayUnlag,      "rage.delay.unlag",  false) /* FILL */ \
    X(rageDelayLethal,     "rage.delay.lethal", false) /* FILL */ \
    X(rageOnlyScope,       "rage.onlyscope",    false) /* FILL */ \
    X(rageForceShot,       "rage.forceshot",    false) /* FILL */ \
    X(ragePeekAssist,      "rage.peek",         false) /* FILL */ \
    X(rageDuckPeek,        "rage.duckpeek",     false) /* FILL */ \
    X(rageQuickPeek,       "rage.quickpeek",    false) /* FILL */ \
    X(rageRetreatOnShot,   "rage.retreat",      false) /* FILL */ \
    X(rageAutoStop,        "rage.autostop",     false) /* FILL */ \
    X(rageDoublePrecision, "rage.dblprec",      false) /* FILL */ \
    X(rageDoubleTap,       "rage.doubletap",    false) /* FILL */ \
    X(rageStopOnShift,     "rage.stopshift",    false) /* FILL */ \
    X(rageTickbaseShift,   "rage.tickbase",     false) /* FILL */ \
    /* Rage / ANTI-AIM */ \
    X(antiAimEnabled,      "aa.on",             false) /* FILL */ \
    X(aaDisableOnUse,      "aa.disableuse",     false) /* FILL */ \
    X(aaDisableOnFreeze,   "aa.disablefreeze",  false) /* FILL */ \
    X(aaFreeStand,         "aa.freestand",      false) /* FILL */ \
    X(aaAvoidBackstab,     "aa.backstab",       false) /* FILL */ \
    X(aaManualLeft,        "aa.manualleft",     false) /* FILL */ \
    X(aaManualRight,       "aa.manualright",    false) /* FILL */ \
    X(aaRandomJitter,      "aa.randjitter",     false) /* FILL */ \
    X(aaMouseOverride,     "aa.mouseover",      false) /* FILL */ \
    X(aaMouseReturn,       "aa.mousereturn",    false) /* FILL */ \
    /* Legit / AIMBOT */ \
    X(legitAimEnabled,     "legit.aim",         false) /* FILL: separate from resolvable aimAssist */ \
    X(legitRecoilH,        "legit.recoilH",     false) /* FILL */ \
    X(legitRecoilV,        "legit.recoilV",     false) /* FILL */ \
    X(legitAutoWall,       "legit.autowall",    false) /* FILL */ \
    X(legitMultiPoint,     "legit.multipoint",  false) /* FILL */ \
    X(legitLethalOnly,     "legit.lethal",      false) /* FILL */ \
    X(legitAirborne,       "legit.airborne",    false) /* FILL */ \
    X(legitVisibleOnly,    "legit.visible",     false) \
    X(legitSmokeCheck,     "legit.smoke",       false) \
    X(legitFlashCheck,     "legit.flash",       false) \
    /* Legit / TRIGGERBOT */ \
    X(triggerEnabled,      "trig.on",           false) /* FILL */ \
    X(triggerMagnet,       "trig.magnet",       false) /* FILL */ \
    X(trigSmoke,           "trig.smoke",        false) \
    X(trigFlash,           "trig.flash",        false) \
    X(trigAutoWall,        "trig.wall",         false) /* FILL */ \
    X(trigLethalOnly,      "trig.lethal",       false) /* FILL */ \
    X(trigAutoStop,        "trig.autostop",     false) /* FILL */ \
    /* Legit / BACKTRACK */ \
    X(backtrackEnabled,    "bt.on",             false) /* FILL */ \
    /* Misc / MOVEMENT */ \
    X(bunnyHop,            "mov.bhop",          false) \
    X(airStrafe,           "mov.strafe",        false) \
    X(strafeAvoidCollision,"mov.strafe.coll",   false) /* FILL */ \
    X(strafeViewAngles,    "mov.strafe.angles", false) /* FILL */ \
    X(strafeMovementKeys,  "mov.strafe.keys",   false) /* FILL */ \
    X(strafeHoldJump,      "mov.strafe.hold",   false) /* FILL */ \
    X(strafeStopShift,     "mov.strafe.shift",  false) /* FILL */ \
    X(strafeStopRelease,   "mov.strafe.release",false) /* FILL */ \
    X(strafeSubtick,       "mov.strafe.subtick",false) /* FILL */ \
    X(strafeBot,           "mov.strafebot",     false) /* FILL */ \
    X(jumpBug,             "mov.jumpbug",       false) /* FILL */ \
    X(jumpBugOnLanding,    "mov.jumpbug.land",  false) /* FILL */ \
    X(noFallDamage,        "mov.nofall",        false) \
    X(standaloneQuickStop, "mov.quickstop",     false) /* FILL */ \
    X(strafeAssist,        "mov.strafeassist",  false) /* FILL */ \
    X(edgeJump,            "mov.edgejump",      false) /* FILL */ \
    X(slowWalk,            "mov.slowwalk",      false) /* FILL */ \
    X(slowWalkRandomize,   "mov.slowwalk.rand", false) /* FILL */ \
    X(fastLadder,          "mov.ladder",        false) \
    X(airDuck,             "mov.airduck",       false) /* FILL */ \
    /* Misc / FEATURES */ \
    X(quickSwitch,         "feat.quickswitch",  false) /* FILL */ \
    X(radarHack,           "feat.radar",        false) /* FILL: no validated radar/display hook */ \
    X(superToss,           "feat.supertoss",    false) /* FILL */ \
    X(knifeBot,            "feat.knifebot",     false) /* FILL */ \
    X(preventAfk,          "feat.noafk",        false) /* FILL */ \
    X(hitSound,            "feat.hitsound",     false) /* FILL */ \
    X(killSound,           "feat.killsound",    false) /* FILL */ \
    X(tracerOn,            "tracer.on",         false) \
    X(hitMarkerOn,         "hm.on",             false) \
    X(autoBuyPrimary,      "feat.buy.primary",  false) /* FILL */ \
    X(autoBuySecondary,    "feat.buy.secondary",false) /* FILL */ \
    X(autoBuyUtility,      "feat.buy.utility",  false) /* FILL */ \
    X(autoGrenade,         "feat.grenade",      false) /* FILL */ \
    X(autoAccept,          "feat.accept",       false) /* FILL */ \
    X(logDamageDealt,      "log.dealt",         false) /* FILL */ \
    X(logDamageTaken,      "log.taken",         false) /* FILL */ \
    X(logPurchases,        "log.buy",           false) /* FILL */ \
    X(logBomb,             "log.bomb",          false) /* FILL */ \
    X(logMisses,           "log.miss",          false) /* FILL */ \
    /* Misc / IDENTITY + CHAT */ \
    X(overrideName,        "id.name.on",        false) /* FILL */ \
    X(clanTag,             "id.tag.on",         false) /* FILL */ \
    X(tagAnimation,        "id.tag.anim",       false) /* FILL */ \
    X(killSay,             "chat.kill",         false) /* FILL */ \
    X(deathSay,            "chat.death",        false) /* FILL */ \
    /* Ambience / effects (FILL: needs world/render state hooks) */ \
    X(ambNight,            "amb.night",         false) \
    X(ambFullbright,       "amb.fullbright",    false) \
    X(ambSky,              "amb.sky",           false) \
    X(ambSun,              "amb.sun",           false) \
    X(ambFog,              "amb.fog",           false) \
    X(ambBloom,            "amb.bloom",         false) \
    X(ambExposure,         "amb.exposure",      false) \
    X(ambDof,              "amb.dof",           false) \
    X(ambRain,             "amb.rain",          false) \
    X(ambSnow,             "amb.snow",          false) \
    X(ambStars,            "amb.stars",         false) \
    X(ambWind,             "amb.wind",          false) \
    X(ambLightning,        "amb.lightning",     false) \
    X(ambWet,              "amb.wet",           false) \
    X(ambLightStrikeKill,  "amb.light.kill",    false) /* FILL */ \
    X(ambLightSkyFlash,    "amb.light.flash",   false) /* FILL */ \
    X(remFog,              "amb.rm.fog",        false) \
    X(remLighting,         "amb.rm.light",      false) \
    X(remPost,             "amb.rm.post",       false) \
    X(remShadows,          "amb.rm.shadow",     false) \
    X(remSkybox,           "amb.rm.sky",        false) \
    X(remParticles,        "amb.rm.particles",  false) \
    /* Inventory (skinId/skinChanger are resolvable; the rest FILL) */ \
    X(invStattrack,        "inv.stattrack",     false) \
    X(invStickers,         "inv.stickers",      false) \
    X(invGraffiti,         "inv.graffiti",      false) \
    X(invKnife,            "inv.knife",         false) \
    X(invGloves,           "inv.gloves",        false) \
    X(uiVerbose,           "ui.verbose",        true) \
    X(uiDumpOnce,          "ui.dumponce",       true) \
    X(fabHidden,           "fabHidden",         false) \
    /* Streamer mode: conceal the overlay while the screen is captured */ \
    X(streamerMode,        "stream.mode",       false) \
    X(streamerHideEsp,     "stream.esp",        true) \
    X(streamerHideMenu,    "stream.menu",       true) \
    X(streamerHideFab,     "stream.fab",        true)

#define CF_FLOAT_FIELDS(X) \
    X(aimFovPx,             "fov",              140.0f) /* resolvable */ \
    X(aimGain,              "gain",             0.30f)  /* resolvable */ \
    X(aimMaxDegPerTick,     "maxDeg",           6.0f)   /* resolvable */ \
    X(headHeight,           "head",             1.62f)  /* resolvable */ \
    X(aimHeadBias,          "headBias",         0.0f)   /* resolvable */ \
    X(espMaxDistance,       "espMax",           250.0f) /* resolvable */ \
    X(whRefreshSec,         "whRefresh",        0.35f)  /* resolvable */ \
    X(fabX,                 "fabX",             -1.0f) \
    X(fabY,                 "fabY",             -1.0f) \
    X(menuScale,            "ui.menuScale",     1.0f) \
    X(rageAimSpeed,         "rage.speed",       1.0f)  /* FILL */ \
    X(rageMaxWalls,         "rage.maxwalls",    1.0f)  /* FILL */ \
    X(rageReactionTime,     "rage.reaction",    0.0f)  /* FILL */ \
    X(rageKillDelay,        "rage.killdelay",   0.0f)  /* FILL */ \
    X(rageMinDamage,        "rage.mindmg",      1.0f)  /* FILL */ \
    X(aaPitchOffset,        "aa.pitchoff",      0.0f)  /* FILL */ \
    X(aaYawOffset,          "aa.yawgoff",       0.0f)  /* FILL */ \
    X(aaSpinSpeed,          "aa.spinspeed",     12.0f) /* FILL */ \
    X(aaSpinRange,          "aa.spinrange",     180.0f)/* FILL */ \
    X(aaJitterRange,        "aa.jitterrange",   30.0f) /* FILL */ \
    X(aaJitterSpeed,        "aa.jitterspeed",   8.0f)  /* FILL */ \
    X(aaModifierDegree,     "aa.moddeg",        0.0f)  /* FILL */ \
    X(aaMouseSpeed,         "aa.mousespeed",    1.0f)  /* FILL */ \
    X(legitAimFov,          "legit.fov",        120.0f)/* FILL */ \
    X(legitSmoothing,       "legit.smooth",     0.4f)  /* FILL */ \
    X(legitHumanize,        "legit.human",      0.2f)  /* FILL */ \
    X(legitRecoilHValue,    "legit.recoilHval", 0.0f)  /* FILL */ \
    X(legitRecoilVValue,    "legit.recoilVval", 0.0f)  /* FILL */ \
    X(legitMinDamage,       "legit.mindmg",     1.0f)  /* FILL */ \
    X(legitReactionTime,    "legit.reaction",   0.0f)  /* FILL */ \
    X(triggerDelay,         "trig.delay",       0.0f)  /* FILL */ \
    X(triggerHitChance,     "trig.hc",          100.0f)/* FILL */ \
    X(triggerMinDamageVal,  "trig.mindmgval",   1.0f)  /* FILL */ \
    X(backtrackTime,        "bt.time",          200.0f)/* FILL */ \
    X(turnSpeed,            "mov.turn",         1.0f)  /* FILL */ \
    X(slowWalkSpeed,        "mov.slowwalk.speed", 0.5f)/* FILL */ \
    X(hitSoundVolume,       "feat.hitsound.vol",0.5f)  /* FILL */ \
    X(killSoundVolume,      "feat.killsound.vol",0.5f) /* FILL */ \
    X(autoGrenadeMinDamage, "feat.grenade.dmg", 1.0f)  /* FILL */ \
    X(ambDarkness,          "amb.night.dark",   0.5f)  /* FILL */ \
    X(ambFullbrightInt,     "amb.fullbright.i", 1.0f)  /* FILL */ \
    X(ambSunInt,            "amb.sun.i",        1.0f)  /* FILL */ \
    X(ambFogDistance,       "amb.fog.dist",     100.0f)/* FILL */ \
    X(ambFogDensity,        "amb.fog.dens",     0.5f)  /* FILL */ \
    X(ambFogFalloff,        "amb.fog.fall",     0.5f)  /* FILL */ \
    X(ambBloomAmount,       "amb.bloom.amt",    1.0f)  /* FILL */ \
    X(ambExposureLevel,     "amb.exposure.lvl", 1.0f)  /* FILL */ \
    X(ambDofNear,           "amb.dof.near",     1.0f)  /* FILL */ \
    X(ambDofFar,            "amb.dof.far",      50.0f) /* FILL */ \
    X(ambWindStrength,      "amb.wind.str",     0.5f)  /* FILL */ \
    X(ambWindDirection,     "amb.wind.dir",     0.0f)  /* FILL */ \
    X(ambWindGusts,         "amb.wind.gust",    0.5f)  /* FILL */ \
    X(ambLightInterval,     "amb.light.int",    10.0f) /* FILL */ \
    X(ambLightVolume,       "amb.light.vol",    0.5f)  /* FILL */ \
    X(ambWetness,           "amb.wet.value",    0.5f)  /* FILL */

#define CF_INT_FIELDS(X) \
    X(laggerTarget,        "feat.lagger.pick",  0) /* FILL: index into remote player list */ \
    X(aimPart,             "aimPart",           AimHead) /* resolvable */ \
    X(colorEnemy,          "colEnemy",          0) /* resolvable */ \
    X(colorTeam,           "colTeam",           2) /* resolvable */ \
    X(tickMs,              "tickMs",            16) \
    X(fabSize,             "fabSize",           56) \
    X(rageWeaponProfile,   "rage.profile",      0) /* FILL: 0 global, per-weapon */ \
    X(rageHistory,         "rage.history",      0) /* FILL: 0 off,1 min,2 max */ \
    X(rageRemoveSpread,    "rage.spread",       0) /* FILL: 0 off,1 full,2 seed */ \
    X(rageYawBase,         "aa.yawbase",        0) /* FILL: 0 local view,1 targets */ \
    X(aaPitchMode,         "aa.pitch.mode",     0) /* FILL: 0 off,1 down,2 up,3 zero,4 random */ \
    X(aaYawMode,           "aa.yaw.mode",       0) /* FILL: 0 back,1 static,2 spin,3 jitter */ \
    X(aaModifier,          "aa.mod",            0) /* FILL */ \
    X(legitWeapon,         "legit.weapon",      0) /* FILL */ \
    X(legitTarget,         "legit.target",      AimHead) /* FILL: maps to aimPart */ \
    X(legitWalls,          "legit.walls",       0) /* FILL: 0 block,1 pen,2 ignore */ \
    X(triggerSeed,         "trig.seed",         0) /* FILL: 0 none,1 restricted,2 unrestricted */ \
    X(jumpBugMode,         "mov.jb.mode",       0) /* FILL: 0 always,1 on key */ \
    X(ambMap,              "amb.map",           0) /* FILL: 0 global, maps... */ \
    X(ambPreset,           "amb.preset",        5) /* FILL: 0..5 presets */ \
    X(ambSkybox,           "amb.skybox",        0) /* FILL */ \
    X(rageDoubleTapMode,   "rage.dt.mode",      0) /* FILL: 0 fast,1 slow */ \
    X(rageDoubleTapShots,  "rage.dt.shots",     2) /* FILL */ \
    X(rageDoubleTapCharge, "rage.dt.charge",    0) /* FILL */ \
    X(rageQuickStopMode,   "rage.qs.mode",      0) /* FILL: 0 early,1 between,2 force,3 air */ \
    X(ragePeekColor,       "rage.peek.col",     0) /* FILL */ \
    X(aaColor,             "aa.col",            6) /* FILL */ \
    X(hitMarkerColor,      "hm.col",            8) /* FILL */ \
    X(tracerLocalColor,    "tracer.local.col",  3) /* FILL */ \
    X(tracerStyle,         "tracer.style",      0) /* 0..8, TracerStyle */ \
    X(tracerEnemyColor,    "tracer.enemy.col",  0) /* FILL */ \
    X(tracerTeamColor,     "tracer.team.col",   4) /* FILL */ \
    X(logColorDealt,       "log.dealt.col",     2) /* FILL */ \
    X(logColorTaken,       "log.taken.col",     0) /* FILL */ \
    X(logColorBuy,         "log.buy.col",       4) /* FILL */ \
    X(logColorBomb,        "log.bomb.col",      1) /* FILL */ \
    X(logColorMiss,        "log.miss.col",      7) /* FILL */ \
    X(ambNightColor,       "amb.night.col",     4) /* FILL */ \
    X(ambFullbrightColor,  "amb.fullbright.col", 7) /* FILL */ \
    X(ambSkyColor,         "amb.sky.col",       4) /* FILL */ \
    X(ambSunColor,         "amb.sun.col",       8) /* FILL */ \
    X(ambFogColor,         "amb.fog.col",       7) /* FILL */ \
    /* Skin picker cursor (skinId / invWeaponId stay the applied truth) */ \
    X(invCategory,          "inv.cat",           0) /* index into gw::skins::kCategories */ \
    X(invWeaponSel,         "inv.weapon",        0) /* index inside the category */ \
    X(invSkinSel,           "inv.skin",          -1) /* tile index, -1 = nothing picked */

struct Config {
#define CF_DECL_B(name, key, def) bool  name = def;
#define CF_DECL_F(name, key, def) float name = def;
#define CF_DECL_I(name, key, def) int   name = def;
    CF_BOOL_FIELDS(CF_DECL_B)
    CF_FLOAT_FIELDS(CF_DECL_F)
    CF_INT_FIELDS(CF_DECL_I)
#undef CF_DECL_B
#undef CF_DECL_F
#undef CF_DECL_I

    // strings are kept separately (fixed size, no heap in the hot path)
    char skinId[64]       = "ak47_asiimov";
    char invWeaponId[64]  = "ak47_asiimov";
    char invKnifeId[64]   = "knife_default";
    char invGlovesId[64]  = "ctgloves";
    char identityName[48] = "";
    char identityTag[32]  = "";
    char killSayText[96]  = "";
    char deathSayText[96] = "";
};

Config& Cfg();

void LoadConfig();
void SaveConfig();
void ResetDefaults();

void                          SaveNamedConfig(const std::string& name);
bool                          LoadNamedConfig(const std::string& name);
void                          DeleteNamedConfig(const std::string& name);
std::vector<std::string>      ListNamedConfigs();
void                          SaveUi();

} // namespace gw
