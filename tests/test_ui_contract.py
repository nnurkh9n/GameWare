"""Source-contract checks; these do not replace an iOS build or device test."""
from pathlib import Path
import re
import unittest

ROOT = Path(__file__).resolve().parents[1]


class UIContract(unittest.TestCase):
    def test_menu_bindings_exist_and_catalog_keys_are_unique(self):
        config = (ROOT / "src/GWConfig.hpp").read_text(encoding="utf-8")
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        fields = re.findall(r'X\((\w+),\s*"([^"]+)"', config)
        names = [f[0] for f in fields]
        keys = [f[1] for f in fields]
        self.assertEqual(len(names), len(set(names)))
        self.assertEqual(len(keys), len(set(keys)))
        self.assertFalse(set(re.findall(r'&Config::(\w+)', menu)) - set(names))
        self.assertIn(("radarHack", "feat.radar"), fields)

    def test_overlay_settings_do_not_target_the_game_key_window(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertFalse("sharedApplication.keyWindow" in menu)
        self.assertIn("void gw::PresentMenu()", menu)
        self.assertIn("void gw::DismissMenu()", menu)

    def test_menu_has_no_direct_gameplay_writes(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        for forbidden in ("InstallRedirect(", "StorePtr(", "reinterpret_cast"):
            self.assertNotIn(forbidden, menu)
        self.assertNotIn("SETTINGS ONLY", menu)

    def test_menu_only_reads_feature_bridge_snapshots(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertIn('#include "GWFeatures.hpp"', menu)
        calls = set(re.findall(r'Features::(\w+)\s*\(', menu))
        self.assertTrue(calls)
        self.assertLessEqual(calls, {"Esp", "Logs", "Statuses", "StatusSummary", "FovCircleNorm"})

    def test_feature_engine_is_wired_into_build_and_bootstrap(self):
        makefile = (ROOT / "Makefile").read_text(encoding="utf-8")
        main = (ROOT / "src/GWMain.mm").read_text(encoding="utf-8")
        self.assertIn("src/GWIl2Cpp.mm", makefile)
        self.assertIn("src/GWFeatures.mm", makefile)
        self.assertIn('#include "GWFeatures.hpp"', main)
        self.assertIn("Features::Init()", main)
        self.assertIn("Features::Start()", main)

    def test_feature_engine_consumes_config_catalog(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        config = (ROOT / "src/GWConfig.hpp").read_text(encoding="utf-8")
        self.assertIn("TouchConfig", engine)
        self.assertIn("CF_BOOL_FIELDS", engine)
        self.assertIn("CF_FLOAT_FIELDS", engine)
        self.assertIn("CF_INT_FIELDS", engine)
        fields = set(re.findall(r'X\((\w+),\s*"', config))
        self.assertIn("trigAutoStop", fields)
        self.assertNotIn("cfg.triggerAutoStop", engine)
        self.assertIn("cfg.trigAutoStop", engine)

    def test_persistence_has_bounded_terminated_strings(self):
        source = (ROOT / "src/GWConfig.mm").read_text(encoding="utf-8")
        self.assertIn("StringAt(c, i)[cap - 1] = 0", source)
        self.assertIn("std::isfinite", source)

    def test_foundation_tests_use_an_isolated_defaults_provider(self):
        source = (ROOT / "src/GWConfig.mm").read_text(encoding="utf-8")
        test = (ROOT / "tests/config_test.mm").read_text(encoding="utf-8")
        workflow = (ROOT / ".github/workflows/build.yml").read_text(encoding="utf-8")
        self.assertIn("#ifdef GW_CONFIG_TESTING", source)
        self.assertIn("return ConfigTestDefaults();", source)
        self.assertIn("initWithSuiteName:domain", test)
        self.assertIn("@finally", test)
        self.assertIn("removePersistentDomainForName:domain", test)
        self.assertNotIn("setSearchList:", test)
        self.assertIn("-DGW_CONFIG_TESTING", workflow)

    def test_settings_bootstrap_does_not_install_hooks(self):
        main = (ROOT / "src/GWMain.mm").read_text(encoding="utf-8")
        makefile = (ROOT / "Makefile").read_text(encoding="utf-8")
        self.assertFalse("InstallRegistryHooks()" in main)
        self.assertFalse("src/GWHook.mm" in makefile)
        self.assertFalse("src/GWRegistry.mm" in makefile)

    def test_ui_state_is_applied_after_changes_and_refresh(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertGreaterEqual(menu.count("ApplyUiSettings();"), 4)
        self.assertIn("panel.hidden = !Cfg().showMenu", menu)
        self.assertIn("[fab applyHiddenState:Cfg().fabHidden]", menu)

    def test_categories_use_a_vertical_sidebar(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertIn("rail.showsVerticalScrollIndicator = !_compactLayout", menu)
        self.assertIn('@"GameWare"', menu)
        self.assertFalse('@"GameWare.cc"' in menu)

    def test_panel_actions_do_not_retain_the_panel(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertIn("__weak CFPanel* weakSelf = self", menu)
        self.assertFalse("^{ ResetDefaults(); [self refresh]; }" in menu)

    def test_unimplemented_map_buttons_are_disabled(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertFalse("^{ /* FILL" in menu)
        self.assertIn("b.enabled = (cb != nil)", menu)

    def test_overlay_window_passes_empty_space_to_the_game(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertTrue("@interface GWOverlayWindow : UIWindow" in menu)
        self.assertTrue("hit == self.rootViewController.view" in menu)
        self.assertTrue("[[GWOverlayWindow alloc] initWithWindowScene:scene]" in menu)

    def test_menu_waits_for_an_active_scene_and_cleans_up_observer(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertTrue("UISceneActivationStateForegroundActive" in menu)
        self.assertTrue("UISceneDidActivateNotification" in menu)
        self.assertTrue("removeObserver:gSceneObserver" in menu)

    def test_portrait_layout_uses_horizontal_tabs_and_rebuilds_pages(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertIn("_compactLayout = frame.size.width <= 520", menu)
        self.assertIn("rail.showsHorizontalScrollIndicator = NO", menu)
        self.assertIn("[self buildPages]", menu)
        self.assertIn("- (void)layoutSubviews", menu)

    def test_panel_and_floating_button_respect_safe_area_after_resize(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        self.assertIn("root.safeAreaInsets", menu)
        self.assertIn("CGRectInset(bounds", menu)
        self.assertIn("ClampToSafeBounds(f, self.superview)", menu)
        self.assertIn("[fab applyHiddenState:Cfg().fabHidden]", menu)

    def test_streamer_mode_conceals_with_alpha_never_hidden(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        config = (ROOT / "src/GWConfig.hpp").read_text(encoding="utf-8")
        runtime = (ROOT / "src/GWRuntime.hpp").read_text(encoding="utf-8")
        self.assertIn("bool ScreenCaptured();", runtime)
        for key in ("streamerMode", "streamerHideEsp", "streamerHideMenu", "streamerHideFab"):
            self.assertIn('X(%s,' % key, config)
        self.assertNotIn("streamerHideGame", config)
        body = _function_body(menu, "static void ApplyStreamerState()")
        # `hidden` is the panel's own state; concealment must not fight it.
        self.assertNotIn(".hidden =", body)
        self.assertIn("alpha = 0.0", body)
        self.assertIn("ScreenCaptured()", body)
        self.assertIn("viewWithTag:97", body)
        self.assertIn("viewWithTag:99", body)

    def test_streamer_mode_is_applied_every_canvas_tick(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        timer = _function_body(menu, "gCanvasTimer = [NSTimer scheduledTimerWithTimeInterval")
        self.assertIn("ApplyStreamerState();", timer)
        self.assertIn("gConcealedMask = 0;", menu)

    def test_skin_picker_drives_the_catalog_not_game_memory(self):
        menu = (ROOT / "src/GWMenu.mm").read_text(encoding="utf-8")
        makefile = (ROOT / "Makefile").read_text(encoding="utf-8")
        self.assertIn('#include "GWSkinCatalog.hpp"', menu)
        for symbol in ("SkinTileImage", "ChipsRow", "SkinGridRow", "ApplySkinPick"):
            self.assertIn(symbol, menu)
        self.assertIn("CGImageCreateWithImageInRect", menu)
        self.assertIn("src/GWSkinCatalogGenerated.mm", makefile)
        self.assertIn("src/GWSkinAtlas.mm", makefile)

    def test_fog_uses_the_global_fog_effect_with_captured_restore(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn('UClass("UnityStandardAssets.ImageEffects", "GlobalFog")', engine)
        for field in ('"distanceFog"', '"heightFog"', '"startDistance"', '"heightDensity"'):
            self.assertIn(field, engine)
        self.assertIn("void RestoreFog()", engine)
        self.assertIn("ApplyFog(cfg);", engine)
        self.assertNotIn("fog ambience unresolved: RenderSettings fog has no setters", engine)

    def test_offense_channel_uses_photon_rpc_and_is_gated(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn("bool RaiseRpc(", engine)
        self.assertIn("RpcSecure", engine)
        self.assertIn('"Suicide"', engine)
        self.assertIn('"SetHidden"', engine)
        self.assertIn("void ApplyOffense(const Ctx& c, const Config& cfg)", engine)
        self.assertIn("ApplyOffense(c, cfg);", engine)
        self.assertIn('GetField<int>(entries, "_size", size)', engine)
        self.assertIn("skins::kTileCount", engine)
        self.assertIn('add("Offense"', engine)          # reported, not claimed
        self.assertIn('"partial"', engine)

    def test_device_spoof_swizzles_vendor_identifier(self):
        device = (ROOT / "src/GWDevice.mm").read_text(encoding="utf-8")
        self.assertIn("@selector(identifierForVendor)", device)
        self.assertIn("method_setImplementation", device)
        self.assertIn("ScrubDefaults", device)
        self.assertIn("gw.device.ident", device)
        makefile = (ROOT / "Makefile").read_text(encoding="utf-8")
        self.assertIn("src/GWDevice.mm", makefile)

    def test_auto_wall_asks_bullet_trace_for_the_static_path(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn('ClassAny("ScarletWork.Hit", "BulletTrace")', engine)
        self.assertIn('"TryStaticPath", 6', engine)
        self.assertIn('ClassAny("ScarletWork.Hit", "BulletPenetration")', engine)
        self.assertIn('"Power", 1', engine)
        self.assertIn("cfg.legitAutoWall && cfg.legitWalls != 2", engine)
        self.assertIn("cfg.trigAutoWall", engine)
        self.assertIn("if (gates.wall) {", engine)

    def test_tracers_and_hitmarker_call_the_engine_spawners(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn('ClassAny("ScarletWork.Game.Effects", "BulletTracers")', engine)
        self.assertIn('"Spawn", 3', engine)
        self.assertIn('"get_Hitmarker"', engine)
        self.assertIn('"Hit", 4', engine)
        self.assertIn("void ShotFeedback(", engine)
        self.assertIn("if (fired && haveFirePoint) ShotFeedback", engine)

    def test_backtrack_reads_the_network_snapshot_list(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn('ClassAny("", "PlayerNetwork")', engine)
        self.assertIn('"_snapshots"', engine)
        self.assertIn("bool HistoricalPoint(", engine)
        self.assertIn("void ApplyBacktrack(", engine)
        self.assertIn("ApplyBacktrack(c, cfg, pick);", engine)

    def test_movement_tuning_scales_source_fields_and_restores(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn('FieldObj(mv, "_movement")', engine)
        for field in ('"BunnyJumpMaxSpeedFactor"', '"AirAccelerate"',
                      '"AirWishSpeedCap"', '"LadderClimbSpeed"'):
            self.assertIn(field, engine)
        self.assertIn("void RestoreTuning(void* tune)", engine)
        self.assertIn("ApplyTuning(mv, cfg);", engine)
        self.assertIn("ClampFallVelocity(mv)", engine)
        self.assertIn('FieldObj(mv, "_core")', engine)
        self.assertIn('"Velocity", v', engine)
        self.assertNotIn("noFallDamage unresolved", engine)
        self.assertNotIn("fastLadder unresolved", engine)

    def test_smoke_and_flash_checks_ask_the_grenade_manager(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn('UClass("ScarletWork.Game.Grenades", "GrenadeManager")', engine)
        self.assertIn('"_smokes"', engine)
        self.assertIn('"_blindEnd"', engine)
        self.assertIn('"Blocks", 3', engine)
        self.assertIn("bool SmokeCovers(const Vector3& from, const Vector3& to)", engine)
        self.assertIn("bool FlashBlinded()", engine)
        self.assertIn("lg.smoke = cfg.legitSmokeCheck;", engine)
        self.assertIn("lg.flash = cfg.legitFlashCheck;", engine)
        self.assertIn("tg.smoke = cfg.trigSmoke;", engine)
        self.assertIn("tg.flash = cfg.trigFlash;", engine)
        self.assertIn("if (gates.smoke && SmokeCovers(c.camPos, p)) continue;", engine)
        self.assertIn("if (gates.flash && FlashBlinded()) return best;", engine)
        self.assertNotIn("smoke/flash checks unresolved", engine)

    def test_visible_only_uses_the_game_spotting_query(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn('UClass("", "OccclisonController")', engine)
        self.assertIn('"IsSeenBy", 2', engine)
        self.assertIn("bool SeenByLocal(const Ctx& c, const Vector3& p)", engine)
        self.assertIn("cfg.legitVisibleOnly", engine)
        self.assertIn("if (gates.visible && !SeenByLocal(c, p)) continue;", engine)

    def test_radar_hack_uses_the_dumped_manager_instead_of_logging_unresolved(self):
        engine = (ROOT / "src/GWFeatures.mm").read_text(encoding="utf-8")
        self.assertIn('UClass("", "RadarManager")', engine)
        self.assertIn('"AddVisible", 3', engine)
        self.assertIn('"RemoveAllVisible", 1', engine)
        self.assertIn('"get_ActorNumber"', engine)
        self.assertNotIn("radarHack unresolved: no validated radar display hook", engine)
        self.assertIn("ApplyRadar(c, cfg);", engine)

    def test_generated_skin_catalog_matches_the_atlas_and_categories(self):
        generated = (ROOT / "src/GWSkinCatalogGenerated.mm").read_text(encoding="utf-8")
        atlas = (ROOT / "src/GWSkinAtlas.mm").read_text(encoding="utf-8")
        header = (ROOT / "src/GWSkinCatalog.hpp").read_text(encoding="utf-8")
        tiles = int(re.search(r"kTileCount = (\d+);", generated).group(1))
        weapons = int(re.search(r"kWeaponCount = (\d+);", generated).group(1))
        categories = int(re.search(r"kCategoryCount = (\d+);", generated).group(1))
        length = int(re.search(r"kAtlasJPEGLength = (\d+);", atlas).group(1))
        self.assertGreater(tiles, 200)
        self.assertEqual(categories, 8)

        cats = _initializer_block(generated, "kCategories")
        cat_rows = re.findall(r'\{ "([^"]+)", (\d+), (\d+) \}', cats)
        self.assertEqual(len(cat_rows), categories)
        self.assertLessEqual(max(int(f) + int(c) for _, f, c in cat_rows), weapons)

        wpns = _initializer_block(generated, "kWeapons")
        wpn_rows = re.findall(r'\{ "([^"]+)", (\d+), (\d+) \}', wpns)
        self.assertEqual(len(wpn_rows), weapons)
        spans = [(int(f), int(f) + int(c)) for _, f, c in wpn_rows]
        self.assertEqual(sum(int(c) for _, _, c in wpn_rows), tiles)
        ordered = sorted(spans)
        self.assertEqual(ordered[0][0], 0)
        for left, right in zip(ordered, ordered[1:]):
            self.assertEqual(left[1], right[0])

        self.assertIn("kAtlasColumns = 16", header)
        self.assertIn("kAtlasCellW = 96", header)
        self.assertIn("kAtlasCellH = 72", header)
        self.assertGreater(atlas.count("0x"), length // 2)


def _initializer_block(source: str, name: str) -> str:
    """Return the text of `const ... name[] = { ... };` including braces' contents."""
    start = source.index("%s[] = {" % name)
    return source[start:source.index("};", start)]


def _function_body(source: str, opener: str) -> str:
    """Return the text of the brace-delimited block that starts at `opener`."""
    start = source.index(opener)
    brace = source.index("{", start)
    depth = 0
    for i in range(brace, len(source)):
        if source[i] == "{":
            depth += 1
        elif source[i] == "}":
            depth -= 1
            if depth == 0:
                return source[brace:i + 1]
    raise AssertionError("unbalanced block for %r" % opener)


if __name__ == "__main__":
    unittest.main()
