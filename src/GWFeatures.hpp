// GWFeatures.hpp - runtime feature engine, read-only snapshots for the UI.

#pragma once

#include <string>
#include <vector>

namespace gw {

struct EspItem {
    float x = 0.0f;
    float y = 0.0f;
    float w = 0.0f;
    float h = 0.0f;
    float health = -1.0f;
    float distance = 0.0f;
    bool friendly = false;
    std::string name;
};

struct LogLine {
    std::string text;
    float r = 1.0f;
    float g = 1.0f;
    float b = 1.0f;
};

struct FeatureStatus {
    std::string name;
    std::string state; // idle | active | partial | unresolved
};

class Features {
public:
    static bool Init();
    static void Start();
    static void Stop();
    static void Tick();

    static const std::vector<EspItem>& Esp();
    static const std::vector<LogLine>& Logs();
    static std::vector<FeatureStatus> Statuses();
    static std::string StatusSummary();
    static float FovCircleNorm();
};

} // namespace gw
