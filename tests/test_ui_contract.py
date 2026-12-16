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


if __name__ == "__main__":
    unittest.main()
