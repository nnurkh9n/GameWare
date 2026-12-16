// GWSkinCatalog.hpp - read-only skin picker catalog.
//
// Generated tables (GWSkinCatalogGenerated.mm, GWSkinAtlas.mm) describe every
// weapon skin and glove shipped with CounterFlame 1.4.1. Tile indices are also
// atlas cell indices, so the menu can slice a preview with pure geometry and
// never touches game memory.

#pragma once

#include <cstdint>

namespace gw {
namespace skins {

struct Tile {
    const char* id;      // engine skin key, e.g. "ak47_asiimov"
    const char* label;   // display suffix, e.g. "Asiimov"
};

struct Weapon {
    const char* label;   // e.g. "AK-47"
    uint16_t first;      // first tile index
    uint16_t count;      // tiles owned by this weapon
};

struct Category {
    const char* label;   // e.g. "Rifles"
    uint16_t first;      // first weapon index
    uint16_t count;      // weapons in this category
};

extern const Tile kTiles[];
extern const unsigned kTileCount;
extern const Weapon kWeapons[];
extern const unsigned kWeaponCount;
extern const Category kCategories[];
extern const unsigned kCategoryCount;

constexpr uint16_t kAtlasColumns = 16;
constexpr uint16_t kAtlasCellW = 96;
constexpr uint16_t kAtlasCellH = 72;

extern const unsigned char kAtlasJPEG[];
extern const unsigned kAtlasJPEGLength;

} // namespace skins
} // namespace gw
