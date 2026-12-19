// GWFeatures.mm - runtime feature engine driven by the IL2CPP reflection
// bridge. Every gameplay write lives in this translation unit; the menu and
// the ESP canvas only read the Esp/Logs/Status snapshots.

#include "GWFeatures.hpp"
#include "GWIl2Cpp.hpp"
#include "GWConfig.hpp"
#include "GWDevice.hpp"
#include "GWRuntime.hpp"
#include "GWSkinCatalog.hpp"

#import <Foundation/Foundation.h>

#include <algorithm>
#include <chrono>
#include <cmath>
#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

namespace gw {
namespace {

using namespace il2;

constexpr float kPi = 3.14159265358979323846f;
constexpr float kRadToDeg = 180.0f / kPi;

// ---- cached runtime lookup ----------------------------------------------

struct Runtime {
    bool classes = false;

    void* objectCls = nullptr;
    void* componentCls = nullptr;
    void* goCls = nullptr;
    void* transformCls = nullptr;
    void* cameraCls = nullptr;
    void* screenCls = nullptr;
    void* lightCls = nullptr;
    void* rendererCls = nullptr;
    void* particleCls = nullptr;
    void* qualityCls = nullptr;
    void* renderSettingsCls = nullptr;
    void* behaviourCls = nullptr;

    void* pcCls = nullptr;
    void* gcCls = nullptr;
    void* chatCls = nullptr;
    void* photonNetCls = nullptr;
    void* photonPlayerCls = nullptr;
    void* photonViewCls = nullptr;
    void* wallHackCls = nullptr;
    void* cullingCls = nullptr;
    void* movementCls = nullptr;
    void* lockCls = nullptr;
    void* aimingCls = nullptr;
    void* skeletonCls = nullptr;
    void* armsCls = nullptr;
    void* premierCls = nullptr;
    void* buyCls = nullptr;
    void* hudCls = nullptr;
    void* bloomCls = nullptr;
    void* dofCls = nullptr;
    void* toneCls = nullptr;
    void* radarCls = nullptr;
    void* radarMgrCls = nullptr;
    void* fogCls = nullptr;
    void* grenadeMgrCls = nullptr;
    void* occCls = nullptr;
    void* weaponMatCls = nullptr;
    void* invCls = nullptr;
    void* pnCls = nullptr;
    void* tracersCls = nullptr;
    void* bulletTraceCls = nullptr;
    void* bulletPenCls = nullptr;
    void* hitmarkerCls = nullptr;
    void* weaponParamsCls = nullptr;
    void* gameManagerCls = nullptr;
    void* gameSettingsCls = nullptr;

    void* findObjects1 = nullptr;
    void* findObject1 = nullptr;
    void* getTransform = nullptr;
    void* getPosition = nullptr;
    void* getEuler = nullptr;
    void* setEuler = nullptr;
    void* worldToViewport = nullptr;
    void* screenW = nullptr;
    void* screenH = nullptr;
    void* getMainCamera = nullptr;
};

Runtime gRT;

bool gInitialized = false;
bool gStarted = false;

// ---- snapshots -----------------------------------------------------------

std::vector<EspItem> gEsp;
std::vector<LogLine> gLogs;

struct ModState {
    bool wallResolved = false;
    bool espWorked = false;
    bool aimWorked = false;
    bool rageWorked = false;
    bool aaWorked = false;
    bool triggerWorked = false;
    bool moveWorked = false;
    bool miscWorked = false;
    bool chatWorked = false;
    bool ambWorked = false;
    bool skinResolved = false;
    bool radarResolved = false;
    bool offenseWorked = false;
    bool unlockResolved = false;
    bool tracerWorked = false;
    bool hitMarkerWorked = false;
    bool backtrackWorked = false;
};

ModState gMod;

// ---- small helpers -------------------------------------------------------

void AddLog(float r, float g, float b, const char* fmt, ...) {
    char buf[192];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    LogLine l;
    l.text = buf;
    l.r = r; l.g = g; l.b = b;
    gLogs.push_back(l);
    if (gLogs.size() > 24) gLogs.erase(gLogs.begin());
}

void AddLogPalette(int palette, const char* fmt, ...) {
    float rgba[4] = {1, 1, 1, 1};
    PaletteColor(palette, rgba);
    char buf[192];
    va_list ap;
    va_start(ap, fmt);
    vsnprintf(buf, sizeof(buf), fmt, ap);
    va_end(ap);
    AddLog(rgba[0], rgba[1], rgba[2], "%s", buf);
}

void* UClass(const char* ns, const char* name) {
    CrashStage(name);
    return ClassAny(ns, name);
}

void* Method(void* klass, const char* name, int argc) {
    if (!klass) return nullptr;
    return FindMethod(klass, name, argc);
}

void* MethodOf(void* object, const char* name, int argc) {
    if (!object) return nullptr;
    return FindMethod(KlassOf(object), name, argc);
}

void* CallObj0(void* obj, const char* name, bool* ok = nullptr) {
    if (ok) *ok = false;
    if (!obj) return nullptr;
    void* m = MethodOf(obj, name, 0);
    if (!m) return nullptr;
    return InvokeObj(m, obj, nullptr, ok);
}

bool CallBoolM(void* obj, const char* name, bool* ok = nullptr) {
    if (ok) *ok = false;
    if (!obj) return false;
    void* m = MethodOf(obj, name, 0);
    if (!m) return false;
    return InvokeBool(m, obj, nullptr, ok);
}

bool PhotonPlayerIsLocal(void* pl) {
    if (!pl) return false;
    bool v = false;
    if (GetField<bool>(pl, "IsLocal", v)) return v;
    bool ok = false;
    bool b = CallBoolM(pl, "get_IsLocal", &ok);
    return ok && b;
}

bool CallNumberM(void* obj, const char* name, double& out) {
    out = 0.0;
    if (!obj) return false;
    void* m = MethodOf(obj, name, 0);
    if (!m) return false;
    return InvokeNumber(m, obj, nullptr, out);
}

bool CallVoidM(void* obj, const char* name, int argc, void** params = nullptr) {
    if (!obj) return false;
    void* m = MethodOf(obj, name, argc);
    if (!m) return false;
    bool ok = false;
    InvokeRaw(m, obj, params, &ok);
    return ok;
}

std::string Il2String(void* str) {
    std::string out;
    if (!str) return out;
    char buf[160];
    if (StringToUtf8(str, buf, sizeof(buf))) out = buf;
    return out;
}

std::string CallString(void* obj, const char* name) {
    if (!obj) return std::string();
    void* s = CallObj0(obj, name);
    return Il2String(s);
}

void* FieldObj(void* obj, const char* name) {
    if (!obj) return nullptr;
    void* v = nullptr;
    if (!GetField<void*>(obj, name, v)) return nullptr;
    return v;
}

bool FieldBool(void* obj, const char* name, bool fallback = false) {
    bool v = fallback;
    if (!obj) return fallback;
    if (!GetField<bool>(obj, name, v)) return fallback;
    return v;
}

bool SetFloatField(void* obj, const char* name, float v) {
    if (!obj) return false;
    return SetField(obj, name, &v);
}

bool GetTransformPos(void* transform, Vector3& out) {
    out = Vector3{0, 0, 0};
    if (!transform || !gRT.getPosition) return false;
    bool ok = false;
    InvokeValue(gRT.getPosition, transform, nullptr, &out, sizeof(out), &ok);
    return ok;
}

bool GetTransformEuler(void* transform, Vector3& out) {
    out = Vector3{0, 0, 0};
    if (!transform || !gRT.getEuler) return false;
    bool ok = false;
    InvokeValue(gRT.getEuler, transform, nullptr, &out, sizeof(out), &ok);
    return ok;
}

bool SetTransformEuler(void* transform, const Vector3& euler) {
    if (!transform || !gRT.setEuler) return false;
    Vector3 copy = euler;
    void* args[] = {&copy};
    bool ok = false;
    InvokeRaw(gRT.setEuler, transform, args, &ok);
    return ok;
}

Vector3 Sub(const Vector3& a, const Vector3& b) { return Vector3{a.x - b.x, a.y - b.y, a.z - b.z}; }

float Len(const Vector3& v) { return sqrtf(v.x * v.x + v.y * v.y + v.z * v.z); }

float NormDeg(float a) {
    while (a > 180.0f) a -= 360.0f;
    while (a < -180.0f) a += 360.0f;
    return a;
}

float ClampF(float v, float lo, float hi) { return v < lo ? lo : (v > hi ? hi : v); }

std::chrono::steady_clock::time_point Now() { return std::chrono::steady_clock::now(); }

// ---- reflection helpers --------------------------------------------------

void* SingletonInstance(void* klass) {
    if (!klass) return nullptr;
    void* m = Method(klass, "get_Instance", 0);
    if (!m) return nullptr;
    bool ok = false;
    void* obj = InvokeObj(m, nullptr, nullptr, &ok);
    return ok ? obj : nullptr;
}

void* GetComponentByType(void* obj, void* klass) {
    if (!obj || !klass) return nullptr;
    void* typeObj = TypeObjectFor(klass);
    if (!typeObj) return nullptr;
    void* m = MethodOf(obj, "GetComponent", 1);
    if (!m) return nullptr;
    void* args[] = {&typeObj};
    bool ok = false;
    void* comp = InvokeObj(m, obj, args, &ok);
    return (ok && Alive(comp)) ? comp : nullptr;
}

void* FindObjectOfType(void* klass) {
    if (!klass || !gRT.objectCls || !gRT.findObject1) return nullptr;
    void* typeObj = TypeObjectFor(klass);
    if (!typeObj) return nullptr;
    void* args[] = {&typeObj};
    bool ok = false;
    void* obj = InvokeObj(gRT.findObject1, nullptr, args, &ok);
    return (ok && obj) ? obj : nullptr;
}

void* FindObjectsOfTypeArray(void* klass, bool includeInactive) {
    if (!klass || !gRT.objectCls) return nullptr;
    void* typeObj = TypeObjectFor(klass);
    if (!typeObj) return nullptr;
    void* m = nullptr;
    if (includeInactive) {
        m = Method(gRT.objectCls, "FindObjectsOfType", 2);
        if (m) {
            bool inc = true;
            void* args[] = {&typeObj, &inc};
            bool ok = false;
            void* arr = InvokeObj(m, nullptr, args, &ok);
            if (ok) return arr;
        }
    }
    m = gRT.findObjects1 ? gRT.findObjects1 : Method(gRT.objectCls, "FindObjectsOfType", 1);
    if (!m) return nullptr;
    void* args[] = {&typeObj};
    bool ok = false;
    void* arr = InvokeObj(m, nullptr, args, &ok);
    return ok ? arr : nullptr;
}

std::vector<void*> FindObjectsOfType(void* klass, bool includeInactive = false) {
    std::vector<void*> out;
    void* arr = FindObjectsOfTypeArray(klass, includeInactive);
    if (!arr) return out;
    uint32_t n = ArrayLength(arr);
    void** elems = reinterpret_cast<void**>(ArrayElements(arr));
    if (!elems) return out;
    out.reserve(n);
    for (uint32_t i = 0; i < n; ++i) {
        if (elems[i]) out.push_back(elems[i]);
    }
    return out;
}

bool WorldToViewport(void* cam, const Vector3& world, Vector3& out) {
    out = Vector3{0, 0, 0};
    if (!cam || !gRT.worldToViewport) return false;
    Vector3 copy = world;
    void* args[] = {&copy};
    bool ok = false;
    InvokeValue(gRT.worldToViewport, cam, args, &out, sizeof(out), &ok);
    return ok;
}

int StaticScreenWidth() {
    if (!gRT.screenW) return 1920;
    bool ok = false;
    int w = InvokeInt(gRT.screenW, nullptr, nullptr, &ok);
    return (ok && w > 0) ? w : 1920;
}

int StaticScreenHeight() {
    if (!gRT.screenH) return 1080;
    bool ok = false;
    int h = InvokeInt(gRT.screenH, nullptr, nullptr, &ok);
    return (ok && h > 0) ? h : 1080;
}

// ---- config consumption --------------------------------------------------
// Reads every persisted field so future catalog additions cannot silently
// become dead settings; the sink prevents the reads from being optimized out.
volatile int gConfigSink = 0;

void TouchConfig() {
    const Config& c = Cfg();
    int sum = 0;
#define CF_TOUCH_B(name, key, def) sum += (c.name ? 1 : 0);
#define CF_TOUCH_F(name, key, def) sum += std::isfinite(c.name) ? 1 : 0;
#define CF_TOUCH_I(name, key, def) sum += (int)(c.name != 0) ? 1 : 0;
    CF_BOOL_FIELDS(CF_TOUCH_B)
    CF_FLOAT_FIELDS(CF_TOUCH_F)
    CF_INT_FIELDS(CF_TOUCH_I)
#undef CF_TOUCH_B
#undef CF_TOUCH_F
#undef CF_TOUCH_I
    sum += (int)strlen(c.skinId);
    sum += (int)strlen(c.invWeaponId);
    sum += (int)strlen(c.invKnifeId);
    sum += (int)strlen(c.invGlovesId);
    sum += (int)strlen(c.identityName);
    sum += (int)strlen(c.identityTag);
    sum += (int)strlen(c.killSayText);
    sum += (int)strlen(c.deathSayText);
    gConfigSink = sum;
}

// ---- entity snapshot -----------------------------------------------------

struct Ent {
    void* pc = nullptr;
    void* pl = nullptr;
    Vector3 feet{0, 0, 0};
    Vector3 head{0, 0, 0};
    Vector3 chest{0, 0, 0};
    float health = -1.0f;
    float distance = 0.0f;
    bool friendly = false;
    bool local = false;
    std::string name;
    std::string team;
};

struct Ctx {
    void* localPc = nullptr;
    void* localPlayer = nullptr;
    void* camera = nullptr;
    void* camT = nullptr;
    Vector3 camPos{0, 0, 0};
    Vector3 camEuler{0, 0, 0};
    bool haveEuler = false;
    int screenW = 1920;
    int screenH = 1080;
    std::string localTeam;
    int localActor = 0;
    bool haveActor = false;
    std::vector<Ent> ents;
};

void* FindLocalPc() {
    CrashStage("fpc:singleton");
    void* gc = gRT.gcCls ? SingletonInstance(gRT.gcCls) : nullptr;
    if (!gc && gRT.gcCls) gc = FindObjectOfType(gRT.gcCls);
    if (gc) {
        CrashStage("fpc:getter");
        void* m = MethodOf(gc, "get_PlayerController", 0);
        if (m) {
            bool ok = false;
            void* pc = InvokeObj(m, gc, nullptr, &ok);
            if (ok && Alive(pc)) return pc;
        }
    }
    if (gRT.pcCls) {
        CrashStage("fpc:find");
        auto all = FindObjectsOfType(gRT.pcCls, false);
        for (void* pc : all) {
            CrashStage("fpc:loop");
            if (!Alive(pc)) continue;
            void* pl = CallObj0(pc, "get_Player");
            CrashStage("fpc:isLocal");
            bool local = PhotonPlayerIsLocal(pl);
            if (local) return pc;
            void* view = CallObj0(pc, "get_Photon");
            if (view) {
                bool ok = false;
                local = CallBoolM(view, "get_IsMine", &ok);
                if (ok && local) return pc;
            }
        }
    }
    return nullptr;
}

void* FindLocalCamera(void* localPc) {
    if (localPc) {
        CrashStage("cam:fps");
        void* cam = FieldObj(localPc, "_fpsCamera");
        if (!Alive(cam)) cam = CallObj0(localPc, "get_FpsCamera");
        if (Alive(cam)) return cam;
        cam = FieldObj(localPc, "_mainCamera");
        if (!Alive(cam)) cam = CallObj0(localPc, "get_MainCamera");
        if (Alive(cam)) return cam;
    }
    if (gRT.cameraCls && gRT.getMainCamera) {
        CrashStage("cam:main");
        bool ok = false;
        void* cam = InvokeObj(gRT.getMainCamera, nullptr, nullptr, &ok);
        if (ok && Alive(cam)) return cam;
    }
    if (gRT.cameraCls) {
        CrashStage("cam:find");
        void* cam = FindObjectOfType(gRT.cameraCls);
        if (Alive(cam)) return cam;
    }
    return nullptr;
}

void* LocalPhotonPlayer(void* localPc, void* gc) {
    void* pl = nullptr;
    if (gRT.photonNetCls) {
        CrashStage("lpp:net");
        void* m = Method(gRT.photonNetCls, "get_LocalPlayer", 0);
        if (m) {
            bool ok = false;
            void* p = InvokeObj(m, nullptr, nullptr, &ok);
            if (ok && p) pl = p;
        }
    }
    if (!pl && gc) { CrashStage("lpp:gc"); pl = CallObj0(gc, "get_Player"); }
    if (!pl && localPc) { CrashStage("lpp:pc"); pl = CallObj0(localPc, "get_Player"); }
    return pl;
}

float ReadHealth(void* pc, bool& ok) {
    ok = false;
    double v = 0.0;
    if (!pc) return -1.0f;
    if (!CallNumberM(pc, "get_Health", v)) return -1.0f;
    ok = true;
    float health = (float)(v / 100.0);
    return ClampF(health, 0.0f, 1.0f);
}

Vector3 HeadPosFor(void* pc, const Vector3& feet, float headHeight, float bias) {
    Vector3 fallback{feet.x, feet.y + headHeight + bias, feet.z};
    if (!gRT.skeletonCls) return fallback;
    void* skel = GetComponentByType(pc, gRT.skeletonCls);
    if (!skel) return fallback;
    void* bone = CallObj0(skel, "GetHeadBone");
    if (!bone) return fallback;
    Vector3 p{0, 0, 0};
    if (GetTransformPos(bone, p)) {
        if (std::fabs(p.x) + std::fabs(p.y) + std::fabs(p.z) > 0.001f) {
            p.y += bias;
            return p;
        }
    }
    return fallback;
}

void BuildCtx(Ctx& c) {
    Config& cfg = Cfg();
    CrashStage("ctx:screen");
    c.screenW = StaticScreenWidth();
    c.screenH = StaticScreenHeight();

    CrashStage("ctx:gc");
    void* gc = gRT.gcCls ? SingletonInstance(gRT.gcCls) : nullptr;
    if (!gc && gRT.gcCls) gc = FindObjectOfType(gRT.gcCls);
    CrashStage("ctx:localpc");
    c.localPc = FindLocalPc();
    CrashStage("ctx:player");
    c.localPlayer = LocalPhotonPlayer(c.localPc, gc);
    if (c.localPlayer) {
        c.localTeam = CallString(c.localPlayer, "get_Team");
        bool okActor = false;
        c.localActor = CallInt(c.localPlayer, "get_ActorNumber", &okActor);
        c.haveActor = okActor;
    }

    CrashStage("ctx:camera");
    c.camera = FindLocalCamera(c.localPc);
    if (c.camera) {
        CrashStage("ctx:camtransform");
        bool ok = false;
        c.camT = gRT.getTransform ? InvokeObj(gRT.getTransform, c.camera, nullptr, &ok) : nullptr;
        if (!Alive(c.camT)) c.camT = CallObj0(c.camera, "get_transform");
        if (Alive(c.camT)) {
            CrashStage("ctx:campos");
            GetTransformPos(c.camT, c.camPos);
            c.haveEuler = GetTransformEuler(c.camT, c.camEuler);
        }
    }
    if (!c.camT) c.haveEuler = false;

    if (!gRT.pcCls) return;
    CrashStage("ctx:pcs");
    auto pcs = FindObjectsOfType(gRT.pcCls, false);
    float headHeight = ClampF(cfg.headHeight, 0.5f, 3.0f);
    float bias = ClampF(cfg.aimHeadBias, -1.0f, 1.0f);
    for (void* pc : pcs) {
        CrashStage("ctx:loop:a");
        if (!Alive(pc)) continue;
        bool isLocal = (pc == c.localPc);
        if (!isLocal) {
            void* pl = CallObj0(pc, "get_Player");
            if (pl && c.localPlayer && pl == c.localPlayer) isLocal = true;
            if (!isLocal) isLocal = PhotonPlayerIsLocal(pl);
            if (!isLocal) {
                void* view = CallObj0(pc, "get_Photon");
                if (view) {
                    bool ok = false;
                    isLocal = CallBoolM(view, "get_IsMine", &ok);
                }
            }
        }
        CrashStage("ctx:loop:b");
        bool dead = FieldBool(pc, "_isDeath", false);
        bool okDeath = false;
        bool callDead = CallBoolM(pc, "get_IsDeath", &okDeath);
        if (okDeath) dead = callDead;

        Ent e;
        e.pc = pc;
        e.local = isLocal;
        CrashStage("ctx:loop:c");
        void* t = gRT.getTransform ? InvokeObj(gRT.getTransform, pc, nullptr, nullptr) : nullptr;
        if (!Alive(t)) t = CallObj0(pc, "get_transform");
        if (!Alive(t)) continue;
        if (!GetTransformPos(t, e.feet)) continue;
        CrashStage("ctx:loop:d");
        e.head = HeadPosFor(pc, e.feet, headHeight, bias);
        float chestY = e.feet.y + (e.head.y - e.feet.y) * 0.70f;
        e.chest = Vector3{e.feet.x, chestY, e.feet.z};

        CrashStage("ctx:loop:e");
        bool hok = false;
        e.health = ReadHealth(pc, hok);
        void* pl = CallObj0(pc, "get_Player");
        e.pl = pl;
        if (pl) {
            e.name = CallString(pl, "get_NickName");
            e.team = CallString(pl, "get_Team");
        }
        e.friendly = !c.localTeam.empty() && !e.team.empty() && e.team == c.localTeam;
        if (c.camera) {
            Vector3 d = Sub(e.feet, c.camPos);
            e.distance = Len(d);
        }
        if (dead && !e.local) {
            // keep dead entity out of aim/esp lists but retain local death state
            continue;
        }
        c.ents.push_back(std::move(e));
        CrashStage("ctx:loop:f");
    }
}

// ---- aim math ------------------------------------------------------------

Vector3 PartPoint(const Ent& e, int part, bool rageStyle, const Config& cfg) {
    float headY = e.head.y;
    float feetY = e.feet.y;
    float span = headY - feetY;
    if (span < 0.1f) span = 1.7f;
    if (!rageStyle) {
        switch (part) {
            case AimChest: return e.chest;
            case AimNeck: return Vector3{e.feet.x, feetY + span * 0.86f, e.feet.z};
            case AimNearest: return e.chest;
            case AimHead:
            default: return e.head;
        }
    }
    // Rage hitbox selection booleans.
    if (cfg.rageHitFeet) return Vector3{e.feet.x, feetY + span * 0.05f, e.feet.z};
    if (cfg.rageHitLegs) return Vector3{e.feet.x, feetY + span * 0.30f, e.feet.z};
    if (cfg.rageHitStomach) return Vector3{e.feet.x, feetY + span * 0.55f, e.feet.z};
    if (cfg.rageHitArms) return Vector3{e.feet.x, feetY + span * 0.72f, e.feet.z};
    if (cfg.rageHitChest) return e.chest;
    if (cfg.rageHitHead) return e.head;
    return e.head;
}

float ScreenDistancePx(const Ctx& c, const Vector3& viewport) {
    float sx = viewport.x * (float)c.screenW;
    float sy = (1.0f - viewport.y) * (float)c.screenH;
    float cx = 0.5f * (float)c.screenW;
    float cy = 0.5f * (float)c.screenH;
    float dx = sx - cx;
    float dy = sy - cy;
    return sqrtf(dx * dx + dy * dy);
}

// ---- smoke / flash awareness --------------------------------------------
//
// GrenadeManager owns the live SmokeField and the local blind window, so both
// questions are asked of the game itself: does a cloud cover the shot, and is
// the local view still inside a flash. No grenade tracking, no geometry
// guesses.

void* gGrenadeMgr = nullptr;
std::chrono::steady_clock::time_point gNextGrenadeProbe = Now() - std::chrono::seconds(5);

void* GrenadeManager() {
    if (Alive(gGrenadeMgr)) return gGrenadeMgr;
    gGrenadeMgr = nullptr;
    if (!gRT.grenadeMgrCls) return nullptr;
    const auto now = Now();
    if (now < gNextGrenadeProbe) return nullptr;
    // The manager is a scene singleton: probing is not free, so twice a second.
    gNextGrenadeProbe = now + std::chrono::seconds(2);
    void* mgr = SingletonInstance(gRT.grenadeMgrCls);
    if (!Alive(mgr)) mgr = FindObjectOfType(gRT.grenadeMgrCls);
    gGrenadeMgr = Alive(mgr) ? mgr : nullptr;
    return gGrenadeMgr;
}

double GameClock(void* mgr) {
    double clock = 0.0;
    if (!mgr) return 0.0;
    GetField<double>(mgr, "_clock", clock);
    return clock;
}

// True when an active cloud covers the segment between two points.
bool SmokeCovers(const Vector3& from, const Vector3& to) {
    void* mgr = GrenadeManager();
    if (!mgr) return false;
    void* smokes = nullptr;
    if (!GetField<void*>(mgr, "_smokes", smokes) || !Alive(smokes)) return false;
    // MethodInfo pointers are image metadata: stable for the process lifetime.
    static void* blocks = nullptr;
    static void* count = nullptr;
    if (!blocks) blocks = MethodOf(smokes, "Blocks", 3);
    if (!blocks) {
        LogOnce(0x47471027, "[feature] smoke check unresolved: SmokeField.Blocks missing");
        return false;
    }
    if (!count) count = MethodOf(smokes, "get_Count", 0);
    if (count) {
        // An empty field is the common case; skip the geometry when it is.
        bool countOk = false;
        int clouds = InvokeInt(count, smokes, nullptr, &countOk);
        if (countOk && clouds <= 0) return false;
    }
    Vector3 a = from, b = to;
    double clock = GameClock(mgr);
    void* args[] = {&a, &b, &clock};
    bool ok = false;
    bool covered = InvokeBool(blocks, smokes, args, &ok);
    return ok && covered;
}

// True while the local view is still inside a flash blind window.
bool FlashBlinded() {
    void* mgr = GrenadeManager();
    if (!mgr) return false;
    double blindEnd = 0.0;
    if (!GetField<double>(mgr, "_blindEnd", blindEnd)) return false;
    return blindEnd > GameClock(mgr);
}

// Is the point visible to the local team, per the game's own spotting pass?
// Returns true when the query is unavailable, so an unresolved build degrades
// to "no filter" instead of silently dropping every target.
bool SeenByLocal(const Ctx& c, const Vector3& p) {
    if (!gRT.occCls || !c.localPlayer) return true;
    static void* seen = nullptr;
    if (!seen) seen = Method(gRT.occCls, "IsSeenBy", 2);
    if (!seen) {
        LogOnce(0x47471028, "[feature] visible-only unresolved: OccclisonController.IsSeenBy missing");
        return true;
    }
    void* spotter = c.localPlayer;
    Vector3 copy = p;
    void* args[] = {&spotter, &copy};
    bool ok = false;
    bool visible = InvokeBool(seen, nullptr, args, &ok);
    return ok ? visible : true;
}

// Per-call gates handed to PickTarget by each aim mode.
// BulletTrace.TryStaticPath(Vector3 from, Vector3 to, float damage, float power,
//                           out float ratio, out int walls)
// is the same routine the game runs before it lets a shot pass a wall, so the
// answer matches what the server would accept instead of guessing with a mask.
bool StaticPath(const Vector3& from, const Vector3& to, float damage, float power,
                float& ratio, int& walls) {
    ratio = 0.0f;
    walls = 0;
    if (!gRT.bulletTraceCls) return false;
    static void* m = nullptr;
    if (!m) m = Method(gRT.bulletTraceCls, "TryStaticPath", 6);
    if (!m) return false;
    Vector3 a = from;
    Vector3 b = to;
    void* args[] = {&a, &b, &damage, &power, &ratio, &walls};
    bool ok = false;
    bool pass = InvokeBool(m, nullptr, args, &ok);
    return ok && pass;
}

struct Gates {
    bool smoke = false;
    bool flash = false;
    bool visible = false;
    bool wall = false;
    float damage = 100.0f;
    float power = 0.0f;
    float minRatio = 0.0f;
};

struct Pick {
    bool found = false;
    int entIndex = -1;
    Vector3 point{0, 0, 0};
    float px = 1e9f;
    float health = 0.0f;
};

Pick PickTarget(const Ctx& c, const Config& cfg, int part, float fovPx, bool ignoreTeammates,
                bool rageStyle, Gates gates = Gates{}) {
    Pick best;
    if (!c.camera) return best;
    if (gates.flash && FlashBlinded()) return best;
    for (size_t i = 0; i < c.ents.size(); ++i) {
        const Ent& e = c.ents[i];
        if (e.local) continue;
        if (ignoreTeammates && e.friendly) continue;
        Vector3 p = PartPoint(e, part, rageStyle, cfg);
        if (gates.smoke && SmokeCovers(c.camPos, p)) continue;
        if (gates.visible && !SeenByLocal(c, p)) continue;
        if (gates.wall) {
            float ratio = 0.0f;
            int walls = 0;
            if (!StaticPath(c.camPos, p, gates.damage, gates.power, ratio, walls)) continue;
            if (ratio < gates.minRatio) continue;
        }
        Vector3 vp{0, 0, 0};
        if (!WorldToViewport(c.camera, p, vp)) continue;
        if (!std::isfinite(vp.x) || !std::isfinite(vp.y) || vp.z <= 0.01f) continue;
        float px = ScreenDistancePx(c, vp);
        if (px > fovPx) continue;
        if (px < best.px) {
            best.found = true;
            best.entIndex = (int)i;
            best.px = px;
            best.point = p;
            best.health = e.health;
        }
    }
    return best;
}

bool RotateCameraToward(const Ctx& c, const Vector3& target, float gain, float maxDeg,
                        float pitchExtra = 0.0f, float yawExtra = 0.0f, void* localPc = nullptr) {
    if (!c.camT || !c.haveEuler) return false;
    Vector3 dir = Sub(target, c.camPos);
    float horizontal = sqrtf(dir.x * dir.x + dir.z * dir.z);
    if (horizontal < 0.001f && std::fabs(dir.y) < 0.001f) return false;
    float targetYaw = atan2f(dir.x, dir.z) * kRadToDeg;
    float targetPitch = -atan2f(dir.y, std::max(horizontal, 0.001f)) * kRadToDeg;

    Vector3 euler = c.camEuler;
    float curPitch = NormDeg(euler.x);
    float curYaw = euler.y;
    float dYaw = NormDeg(targetYaw - NormDeg(curYaw));
    float dPitch = NormDeg(targetPitch - curPitch);

    gain = ClampF(gain, 0.01f, 1.0f);
    float stepYaw = ClampF(dYaw * gain, -maxDeg, maxDeg);
    float stepPitch = ClampF(dPitch * gain, -maxDeg, maxDeg);

    float newPitch = ClampF(curPitch + stepPitch + pitchExtra, -89.0f, 89.0f);
    float newYaw = curYaw + stepYaw + yawExtra;
    Vector3 out{newPitch, newYaw, 0.0f};
    bool ok = SetTransformEuler(c.camT, out);

    // Also mirror the vertical angle into PlayerLock.rotationX when available.
    if (localPc && gRT.lockCls) {
        void* lock = CallObj0(localPc, "get_PlayerLock");
        if (!lock) lock = GetComponentByType(localPc, gRT.lockCls);
        if (lock) {
            float limit = 89.0f;
            double v = 0.0;
            if (CallNumberM(lock, "get_LookXLimit", v) && v > 1.0 && v <= 89.0) limit = (float)v;
            SetFloatField(lock, "rotationX", ClampF(newPitch, -limit, limit));
        }
    }
    return ok;
}

// ---- wallhack / culling --------------------------------------------------

bool gWallWasOn = false;
bool gNoCullWasOn = false;
std::chrono::steady_clock::time_point gLastWallRefresh = Now() - std::chrono::seconds(10);

void ApplyWallAndCulling(const Ctx& c, const Config& cfg) {
    float interval = ClampF(cfg.whRefreshSec, 0.05f, 5.0f);
    auto now = Now();
    bool due = std::chrono::duration<float>(now - gLastWallRefresh).count() >= interval;
    if (cfg.wallhack && gRT.wallHackCls) {
        if (due) {
            Color col{1, 0.16f, 0.16f, 1};
            float rgba[4] = {1, 0.16f, 0.16f, 1};
            PaletteColor(cfg.colorEnemy, rgba);
            col = Color{rgba[0], rgba[1], rgba[2], 1.0f};
            auto hooks = FindObjectsOfType(gRT.wallHackCls, true);
            int applied = 0;
            for (void* wh : hooks) {
                if (!Alive(wh)) continue;
                void* m = MethodOf(wh, "SetOnOutline", 1);
                if (!m) continue;
                Color copy = col;
                void* args[] = {&copy};
                bool ok = false;
                InvokeRaw(m, wh, args, &ok);
                if (ok) ++applied;
            }
            gMod.wallResolved = applied > 0;
            if (!gWallWasOn && applied > 0) {
                AddLog(1.0f, 0.4f, 0.4f, "wallhack outline on (%d targets)", applied);
                Log("[feature] wallhack outline applied to %d components", applied);
            }
            gWallWasOn = applied > 0;
            gLastWallRefresh = now;
        }
    } else if (gWallWasOn && !cfg.wallhack) {
        if (gRT.wallHackCls) {
            auto hooks = FindObjectsOfType(gRT.wallHackCls, true);
            for (void* wh : hooks) {
                if (!Alive(wh)) continue;
                CallVoidM(wh, "SetOff", 0);
            }
        }
        gWallWasOn = false;
        gMod.wallResolved = false;
        AddLog(0.8f, 0.8f, 0.8f, "wallhack outline off");
    }

    if ((cfg.noCulling || cfg.wallhack) && gRT.pcCls && (due || !gNoCullWasOn)) {
        auto pcs = FindObjectsOfType(gRT.pcCls, false);
        int applied = 0;
        for (void* pc : pcs) {
            if (!Alive(pc)) continue;
            bool b = false;
            void* args[] = {&b};
            if (CallVoidM(pc, "SetOccluded", 1, args)) ++applied;
        }
        if (cfg.noCulling) {
            gMod.wallResolved = applied > 0 || gMod.wallResolved;
            if (!gNoCullWasOn && applied > 0) {
                AddLog(0.6f, 0.9f, 1.0f, "no-culling active (%d players)", applied);
                Log("[feature] no-culling SetOccluded(false) on %d players", applied);
            }
        }
        gNoCullWasOn = cfg.noCulling || cfg.wallhack;
        gLastWallRefresh = now;
    } else if (!cfg.noCulling && !cfg.wallhack && gNoCullWasOn) {
        gNoCullWasOn = false;
    }
}

// ---- radar ---------------------------------------------------------------
//
// RadarManager keeps a per-observer set of visible enemies and a last-known
// position table; RadarView draws from that cache. The hack re-adds every
// enemy to the local observer's set on a short interval, so the game's own
// line-of-sight removals are undone without hiding the real spotting state.

void* gRadarMgr = nullptr;
bool gRadarWasOn = false;
std::chrono::steady_clock::time_point gLastRadar = Now() - std::chrono::seconds(10);

void ApplyRadar(const Ctx& c, const Config& cfg) {
    if (!cfg.radarHack) {
        if (gRadarWasOn && Alive(gRadarMgr)) {
            void* rm = MethodOf(gRadarMgr, "RemoveAllVisible", 1);
            if (rm) {
                for (const Ent& e : c.ents) {
                    if (!e.pl || e.local || e.friendly) continue;
                    void* args[] = {e.pl};
                    bool ok = false;
                    InvokeRaw(rm, gRadarMgr, args, &ok);
                }
            }
            AddLog(0.8f, 0.8f, 0.8f, "radar hack off");
        }
        gRadarWasOn = false;
        gRadarMgr = nullptr;
        gMod.radarResolved = false;
        return;
    }

    if (!gRT.radarMgrCls) {
        LogOnce(0x47471010, "[feature] radarHack unresolved: RadarManager not found");
        return;
    }
    void* mgr = Alive(gRadarMgr) ? gRadarMgr : SingletonInstance(gRT.radarMgrCls);
    if (!Alive(mgr)) mgr = FindObjectOfType(gRT.radarMgrCls);
    if (!Alive(mgr)) {
        LogOnce(0x47471010, "[feature] radarHack unresolved: no RadarManager instance");
        return;
    }
    gRadarMgr = mgr;

    void* add = MethodOf(mgr, "AddVisible", 3);
    if (!add) {
        LogOnce(0x47471010, "[feature] radarHack unresolved: RadarManager.AddVisible not resolved");
        return;
    }
    if (!c.localPlayer) return;
    bool okActor = false;
    int actor = CallInt(c.localPlayer, "get_ActorNumber", &okActor);
    if (!okActor) return;

    const auto now = Now();
    if (std::chrono::duration<float>(now - gLastRadar).count() < 0.1f) return;
    gLastRadar = now;

    int added = 0;
    for (const Ent& e : c.ents) {
        if (!e.pl || e.local || e.friendly) continue;
        Vector3 pos = e.feet;
        int observer = actor;
        void* args[] = {e.pl, &observer, &pos};
        bool ok = false;
        InvokeRaw(add, mgr, args, &ok);
        if (ok) ++added;
    }
    gMod.radarResolved = added > 0;
    if (!gRadarWasOn && added > 0) {
        AddLog(0.5f, 0.85f, 1.0f, "radar hack: %d enemies spotted", added);
        Log("[feature] radar AddVisible on %d enemies", added);
    }
    gRadarWasOn = added > 0;
}

// ---- ESP snapshot --------------------------------------------------------

bool AnyEspOn(const Config& cfg) {
    return cfg.espBox || cfg.espHealth || cfg.espName || cfg.espDistance || cfg.espTeamCheck;
}

void BuildEsp(const Ctx& c, const Config& cfg) {
    gEsp.clear();
    gMod.espWorked = false;
    if (!AnyEspOn(cfg) || !c.camera) return;
    float aspect = (float)c.screenW / std::max(1.0f, (float)c.screenH);
    float maxDist = cfg.espMaxDistance > 0.0f ? cfg.espMaxDistance : 1e9f;
    for (const Ent& e : c.ents) {
        if (e.local) continue;
        if (e.distance > maxDist) continue;
        Vector3 hv{0, 0, 0}, fv{0, 0, 0};
        if (!WorldToViewport(c.camera, e.head, hv)) continue;
        if (!WorldToViewport(c.camera, e.feet, fv)) continue;
        if (!std::isfinite(hv.x) || !std::isfinite(hv.y) || !std::isfinite(fv.x) || !std::isfinite(fv.y))
            continue;
        if (hv.z <= 0.01f || fv.z <= 0.01f) continue;
        float top = 1.0f - std::max(hv.y, fv.y);
        float bottom = 1.0f - std::min(hv.y, fv.y);
        float h = std::fabs(bottom - top);
        if (h < 0.005f) h = 0.01f;
        float w = h * 0.55f / std::max(0.1f, aspect);
        float cx = 0.5f * (hv.x + fv.x);
        EspItem item;
        item.x = ClampF(cx - w * 0.5f, 0.0f, 1.0f);
        item.y = ClampF(std::min(top, bottom), 0.0f, 1.0f);
        item.w = w;
        item.h = h;
        item.health = e.health;
        item.distance = e.distance;
        item.friendly = cfg.espTeamCheck && e.friendly;
        if (cfg.espName) item.name = e.name;
        if (!cfg.espName) item.name.clear();
        gEsp.push_back(std::move(item));
    }
    gMod.espWorked = !gEsp.empty();
}

// ---- firing / aim / rage / trigger --------------------------------------

bool gFireHeld = false;
void* gFireArms = nullptr;

void* LocalHud(void* localPc, void* gc) {
    if (localPc) {
        void* hud = FieldObj(localPc, "_hudController");
        if (Alive(hud)) return hud;
        hud = CallObj0(localPc, "get_HudController");
        if (Alive(hud)) return hud;
    }
    if (gc) {
        void* hud = CallObj0(gc, "get_HudController");
        if (Alive(hud)) return hud;
    }
    if (gRT.hudCls) {
        void* hud = FindObjectOfType(gRT.hudCls);
        if (Alive(hud)) return hud;
    }
    return nullptr;
}

void* LocalArms(void* localPc) {
    if (!localPc || !gRT.armsCls) return nullptr;
    void* arms = CallObj0(localPc, "get_ArmsController");
    if (!Alive(arms)) arms = GetComponentByType(localPc, gRT.armsCls);
    return Alive(arms) ? arms : nullptr;
}

// ---- shot feedback -------------------------------------------------------
//
// BulletTracers.Spawn and Hitmarker.Hit are the same entry points the game's
// own shot path uses, so a shot this build raises produces the same visuals as
// a manual one. The tracer color palettes in the config are not exposed by the
// spawner (it picks a Profile by TracerStyle), which is why the card offers a
// style index instead of a colour.

void* ActiveWeapon(void* arms) {
    if (!arms) return nullptr;
    void* wc = FieldObj(arms, "mainWeapon");
    return Alive(wc) ? wc : nullptr;
}

float WeaponPower(void* arms) {
    if (!arms || !gRT.bulletPenCls) return 0.0f;
    void* wc = ActiveWeapon(arms);
    if (!wc) return 0.0f;
    void* ctrl = CallObj0(wc, "get_Controller");
    if (!ctrl) return 0.0f;
    void* idm = MethodOf(ctrl, "get_WeaponId", 0);
    if (!idm) return 0.0f;
    bool ok = false;
    int id = InvokeInt(idm, ctrl, nullptr, &ok);
    if (!ok) return 0.0f;
    static void* pm = nullptr;
    if (!pm) pm = Method(gRT.bulletPenCls, "Power", 1);
    if (!pm) return 0.0f;
    void* args[] = {&id};
    bool ok2 = false;
    float p = InvokeFloat(pm, nullptr, args, &ok2);
    return ok2 ? p : 0.0f;
}

bool MuzzlePoint(void* arms, Vector3& out) {
    out = Vector3{0, 0, 0};
    void* wc = ActiveWeapon(arms);
    if (!wc) return false;
    void* mz = CallObj0(wc, "get_Muzzle");
    if (!Alive(mz)) return false;
    return GetTransformPos(mz, out);
}

void SpawnTracer(const Vector3& from, const Vector3& to, int style) {
    if (!gRT.tracersCls) return;
    static void* m = nullptr;
    if (!m) m = Method(gRT.tracersCls, "Spawn", 3);
    if (!m) return;
    Vector3 a = from;
    Vector3 b = to;
    void* args[] = {&a, &b, &style};
    bool ok = false;
    InvokeRaw(m, nullptr, args, &ok);
}

void PlayHitmarker(const Ctx& c, const Vector3& at, int victim) {
    if (!gRT.hitmarkerCls) return;
    void* hud = LocalHud(c.localPc, nullptr);
    if (!hud) return;
    void* hm = CallObj0(hud, "get_Hitmarker");
    if (!Alive(hm)) return;
    void* m = MethodOf(hm, "Hit", 4);
    if (!m) return;
    Vector3 pos = at;
    bool head = false;
    bool kill = false;
    void* args[] = {&pos, &head, &kill, &victim};
    bool ok = false;
    InvokeRaw(m, hm, args, &ok);
}

void ShotFeedback(const Ctx& c, const Config& cfg, void* arms, const Vector3& aimPoint) {
    if (!cfg.tracerOn && !cfg.hitMarkerOn) return;
    Vector3 muzzle{0, 0, 0};
    bool haveMuzzle = MuzzlePoint(arms, muzzle);
    if (cfg.tracerOn && haveMuzzle) {
        SpawnTracer(muzzle, aimPoint, cfg.tracerStyle);
        gMod.tracerWorked = true;
    }
    if (cfg.hitMarkerOn) {
        PlayHitmarker(c, aimPoint, 0);
        gMod.hitMarkerWorked = true;
    }
}

// ---- backtrack -----------------------------------------------------------
//
// PlayerNetwork buffers the last 60 interpolated states in a List<Snapshot>,
// each carrying Time (double), Position, Velocity and the eye angles. Reading
// that list gives the position the target occupied N milliseconds ago. Whether
// the server rewinds the hitbox to that position is a server-side property, so
// the module reports partial: the aim point is historical, the acceptance is
// not provable from the client.

bool SnapshotStride(void* items, size_t& stride) {
    void** base = (void**)ArrayElements(items);
    if (!base) return false;
    double t0 = *(double*)((char*)base + 0x0);
    if (!std::isfinite(t0)) return false;
    const size_t candidates[] = {0x38, 0x33, 0x40};
    for (size_t s : candidates) {
        double t1 = *(double*)((char*)base + s);
        if (!std::isfinite(t1)) continue;
        double d = t1 - t0;
        if (d > 0.0001 && d < 0.2) {
            stride = s;
            return true;
        }
    }
    return false;
}

bool HistoricalPoint(void* pc, float backMs, Vector3& out) {
    out = Vector3{0, 0, 0};
    if (!pc || !gRT.pnCls) return false;
    void* pn = GetComponentByType(pc, gRT.pnCls);
    if (!pn) {
        // PlayerController caches the component on the network field.
        pn = FieldObj(pc, "_network");
        if (!pn) pn = FieldObj(pc, "_playerNetwork");
    }
    if (!Alive(pn)) return false;
    void* list = FieldObj(pn, "_snapshots");
    if (!list) return false;
    void* items = nullptr;
    int size = 0;
    if (!GetField<void*>(list, "_items", items) || !items) return false;
    if (!GetField<int>(list, "_size", size) || size < 2) return false;
    size_t stride = 0;
    if (!SnapshotStride(items, stride)) return false;
    void** base = (void**)ArrayElements(items);
    if (!base) return false;

    int back = (int)(backMs / 16.7f);
    if (back < 1) back = 1;
    if (back > size - 1) back = size - 1;
    char* snap = (char*)base + stride * (size_t)(size - 1 - back);
    if (*(bool*)(snap + 0x32)) return false;   // teleport frames are not history
    Vector3 pos = *(Vector3*)(snap + 0x8);
    if (!std::isfinite(pos.x) || !std::isfinite(pos.y) || !std::isfinite(pos.z)) return false;
    out = pos;
    return true;
}

// Swaps the aim point of a resolved pick for the position the target held
// backtrackTime milliseconds ago.
void ApplyBacktrack(const Ctx& c, const Config& cfg, Pick& pick) {
    if (!cfg.backtrackEnabled || !pick.found) return;
    if (pick.entIndex < 0 || (size_t)pick.entIndex >= c.ents.size()) return;
    Vector3 hist{0, 0, 0};
    if (!HistoricalPoint(c.ents[(size_t)pick.entIndex].pc,
                         ClampF(cfg.backtrackTime, 0.0f, 800.0f), hist))
        return;
    hist.y += 1.5f;   // snapshots are rooted at the feet
    pick.point = hist;
    gMod.backtrackWorked = true;
}


bool SetFire(void* arms, bool want) {
    if (!arms) {
        if (gFireHeld && gFireArms) {
            bool b = false;
            void* args[] = {&b};
            CallVoidM(gFireArms, "Fire", 1, args);
        }
        gFireHeld = false;
        gFireArms = nullptr;
        return false;
    }
    if (gFireHeld && gFireArms != arms) {
        bool b = false;
        void* args[] = {&b};
        CallVoidM(gFireArms, "Fire", 1, args);
        gFireHeld = false;
        gFireArms = nullptr;
    }
    if (want) {
        bool ok = false;
        bool can = CallBoolM(arms, "get_CanShoot", &ok);
        if (!ok) can = CallBoolM(arms, "get_IsFireAllowed", &ok);
        if (!ok) can = true;
        if (!can) return gFireHeld;
        if (!gFireHeld) {
            bool b = true;
            void* args[] = {&b};
            if (CallVoidM(arms, "Fire", 1, args)) {
                gFireHeld = true;
                gFireArms = arms;
            }
        }
    } else if (gFireHeld && gFireArms == arms) {
        bool b = false;
        void* args[] = {&b};
        CallVoidM(arms, "Fire", 1, args);
        gFireHeld = false;
        gFireArms = nullptr;
    }
    return gFireHeld;
}

float gAimLastTime = 0.0f;   // seconds accumulated with a target
float gLegitLastTime = 0.0f;
float gRageLastTime = 0.0f;
float gTriggerLastTime = 0.0f;
float gTickDt = 0.004f;
float gAntiTime = 0.0f;

void ApplyAimAndCombat(const Ctx& c, const Config& cfg) {
    void* arms = LocalArms(c.localPc);
    bool wantFire = false;
    Vector3 firePoint{0, 0, 0};
    bool haveFirePoint = false;

    // --- aim assist ------------------------------------------------------
    if (cfg.aimAssist) {
        float fov = ClampF(cfg.aimFovPx, 4.0f, 1000.0f);
        Pick pick = PickTarget(c, cfg, cfg.aimPart, fov, cfg.aimIgnoreTeammates, false);
        if (pick.found) {
            float gain = ClampF(cfg.aimGain, 0.01f, 1.0f);
            float maxDeg = ClampF(cfg.aimMaxDegPerTick, 0.1f, 45.0f);
            if (RotateCameraToward(c, pick.point, gain, maxDeg, 0.0f, 0.0f, c.localPc)) {
                gMod.aimWorked = true;
                gAimLastTime += gTickDt;
            }
        }
    }

    // --- legit aimbot ----------------------------------------------------
    if (cfg.legitAimEnabled) {
        float fov = ClampF(cfg.legitAimFov, 4.0f, 1200.0f);
        int part = (cfg.legitTarget >= AimHead && cfg.legitTarget <= AimNearest)
            ? cfg.legitTarget : cfg.aimPart;
        bool skipAir = false;
        if (!cfg.legitAirborne && c.localPc) {
            void* mv = CallObj0(c.localPc, "get_MovementController");
            if (mv) {
                bool ok = false;
                bool ground = CallBoolM(mv, "get_IsGround", &ok);
                if (ok && !ground) skipAir = true;
            }
        }
        Gates lg;
        lg.smoke = cfg.legitSmokeCheck;
        lg.flash = cfg.legitFlashCheck;
        lg.visible = cfg.legitVisibleOnly;
        if (cfg.legitAutoWall && cfg.legitWalls != 2) {
            lg.wall = true;
            lg.damage = 100.0f;
            lg.power = WeaponPower(arms);
            // 0 keeps the line strictly clear, 1 accepts a penetrated path
            // that still carries most of the damage.
            lg.minRatio = cfg.legitWalls == 1 ? 0.6f : 0.0f;
        }
        Pick pick = skipAir ? Pick()
                            : PickTarget(c, cfg, part, fov, cfg.aimIgnoreTeammates, false, lg);
        if (pick.found && cfg.legitLethalOnly && pick.health >= 0.0f && pick.health > 0.5f) {
            pick.found = false;
        }
        if (pick.found && cfg.legitMinDamage > 0.0f && pick.health >= 0.0f &&
            pick.health * 100.0f + 0.01f < cfg.legitMinDamage) {
            pick.found = false;
        }
        ApplyBacktrack(c, cfg, pick);
        if (pick.found) {
            gLegitLastTime += gTickDt;
            if (gLegitLastTime >= ClampF(cfg.legitReactionTime, 0.0f, 2.0f) &&
                gLegitLastTime >= ClampF(cfg.triggerDelay, 0.0f, 1.0f)) {
                float smooth = ClampF(cfg.legitSmoothing, 0.01f, 0.99f);
                float human = ClampF(cfg.legitHumanize, 0.0f, 1.0f);
                float gain = ClampF((1.0f - smooth) * (1.0f - human * 0.5f), 0.02f, 1.0f);
                float maxDeg = std::max(0.25f, ClampF(cfg.aimMaxDegPerTick, 0.1f, 45.0f) * gain * 2.0f);
                float pitchExtra = cfg.legitRecoilV
                    ? -ClampF(cfg.legitRecoilVValue, -180.0f, 180.0f) * 0.01f * gTickDt : 0.0f;
                float yawExtra = cfg.legitRecoilH
                    ? -ClampF(cfg.legitRecoilHValue, -180.0f, 180.0f) * 0.01f * gTickDt : 0.0f;
                if (RotateCameraToward(c, pick.point, gain, maxDeg, pitchExtra, yawExtra, c.localPc)) {
                    gMod.aimWorked = true;
                }
            }
        } else {
            gLegitLastTime = 0.0f;
        }
    }

    // --- rage ------------------------------------------------------------
    if (cfg.rageEnabled) {
        float fov = cfg.rageFovOn ? ClampF(cfg.aimFovPx, 4.0f, 1500.0f) : 140.0f;
        Pick pick = PickTarget(c, cfg, cfg.aimPart, fov, cfg.aimIgnoreTeammates, true);
        if (pick.found && cfg.rageMinDamage > 0.0f && pick.health >= 0.0f &&
            pick.health * 100.0f + 0.01f < cfg.rageMinDamage) {
            pick.found = false;
        }
        ApplyBacktrack(c, cfg, pick);
        if (pick.found) {
            gRageLastTime += gTickDt;
            float reaction = ClampF(cfg.rageReactionTime, 0.0f, 2.0f);
            if (gRageLastTime >= reaction) {
                float speed = ClampF(cfg.rageAimSpeed, 0.05f, 4.0f);
                float gain = ClampF(cfg.aimGain * speed, 0.02f, 1.0f);
                float maxDeg = std::max(0.25f, ClampF(cfg.aimMaxDegPerTick, 0.1f, 45.0f) * speed);
                if (RotateCameraToward(c, pick.point, gain, maxDeg, 0.0f, 0.0f, c.localPc)) {
                    gMod.rageWorked = true;
                }
                if (arms && cfg.rageQuickScope) CallVoidM(arms, "TryScope", 0);
                bool canFireNow = true;
                if (cfg.rageOnlyScope && arms) {
                    bool scoped = FieldBool(arms, "isScoped", false);
                    if (!scoped) {
                        CallVoidM(arms, "TryScope", 0);
                        canFireNow = false;
                    }
                }
                if (cfg.rageAutoFire && canFireNow) {
                    // Catalog hitChance is a boolean gate: when enabled the
                    // shot is rolled against the target's screen offset so
                    // some ticks skip the pulse. Strict requires a weakened
                    // target to fire.
                    bool chanceOk = !cfg.rageHitChance ||
                        fmodf(gRageLastTime * 977.0f + pick.px * 3.0f, 100.0f) >= 15.0f;
                    bool lethalOk = !cfg.rageStrict || (pick.health >= 0.0f && pick.health < 0.5f);
                    if (chanceOk && lethalOk) {
                        wantFire = true;
                        firePoint = pick.point;
                        haveFirePoint = true;
                    }
                }
            }
        } else {
            gRageLastTime = 0.0f;
        }
    }

    // --- triggerbot ------------------------------------------------------
    if (cfg.triggerEnabled) {
        float fov = 18.0f;
        if (cfg.triggerMagnet) fov = 40.0f;
        Gates tg;
        tg.smoke = cfg.trigSmoke;
        tg.flash = cfg.trigFlash;
        if (cfg.trigAutoWall) {
            tg.wall = true;
            tg.damage = 100.0f;
            tg.power = WeaponPower(arms);
            tg.minRatio = 0.5f;
        }
        Pick pick = PickTarget(c, cfg, cfg.aimPart, fov, cfg.aimIgnoreTeammates, false, tg);
        if (pick.found && cfg.triggerMinDamageVal > 0.0f && pick.health >= 0.0f &&
            pick.health * 100.0f + 0.01f < cfg.triggerMinDamageVal) {
            pick.found = false;
        }
        if (pick.found && cfg.trigLethalOnly && pick.health >= 0.0f && pick.health > 0.5f) {
            pick.found = false;
        }
        if (pick.found) {
            gTriggerLastTime += gTickDt;
            float delay = ClampF(cfg.triggerDelay, 0.0f, 2.0f);
            if (gTriggerLastTime >= delay) {
                float chance = ClampF(cfg.triggerHitChance, 0.0f, 100.0f);
                float seed = (float)(cfg.triggerSeed * 13 + 7);
                float roll = fmodf((float)(gTriggerLastTime * 977.0f + pick.px * 3.0f + seed +
                                           pick.point.y * 11.0f), 100.0f);
                bool ok = roll < chance;
                if (cfg.trigAutoStop) {
                    // fold auto-stop into the fire pulse rather than movement.
                    ok = ok && gTriggerLastTime > delay;
                }
                if (ok) {
                    wantFire = true;
                    firePoint = pick.point;
                    haveFirePoint = true;
                    gMod.triggerWorked = true;
                }
            }
        } else {
            gTriggerLastTime = 0.0f;
        }
    }

    bool fired = SetFire(arms, wantFire);
    if (fired && haveFirePoint) ShotFeedback(c, cfg, arms, firePoint);
}

// ---- anti-aim ------------------------------------------------------------

// Anti-aim keeps the view orientation the player/aim code last established and
// applies its offset relative to that base. Writing the offset straight onto
// the live euler every tick would accumulate and spin the camera.
bool gAaActive = false;
bool gAaHasOutput = false;
void* gAaCam = nullptr;
Vector3 gAaBaseEuler{0, 0, 0};
Vector3 gAaLastOutput{0, 0, 0};

void ResetAntiAimState() {
    gAaActive = false;
    gAaHasOutput = false;
    gAaCam = nullptr;
}

void ApplyAntiAim(const Ctx& c, const Config& cfg) {
    if (!cfg.antiAimEnabled) {
        if (gAaActive) {
            if (c.camT && c.haveEuler && gAaCam == c.camT) {
                // Write back the base angle plus any movement made since the
                // last offset write so disabling does not leave the offset.
                Vector3 base = gAaBaseEuler;
                if (gAaHasOutput) {
                    base.x += NormDeg(c.camEuler.x - gAaLastOutput.x);
                    base.y += NormDeg(c.camEuler.y - gAaLastOutput.y);
                }
                base.z = c.camEuler.z;
                SetTransformEuler(c.camT, base);
            }
            ResetAntiAimState();
        }
        return;
    }
    if (!c.camT || !c.haveEuler) return;

    if (!gAaActive || gAaCam != c.camT) {
        gAaCam = c.camT;
        gAaBaseEuler = c.camEuler;
        gAaActive = true;
        gAaHasOutput = false;
    } else if (gAaHasOutput) {
        // Fold user/aim movement since the previous output into the base.
        gAaBaseEuler.x += NormDeg(c.camEuler.x - gAaLastOutput.x);
        gAaBaseEuler.y += NormDeg(c.camEuler.y - gAaLastOutput.y);
    }
    if (cfg.aaDisableOnUse && gFireHeld) {
        Vector3 euler{gAaBaseEuler.x, gAaBaseEuler.y, c.camEuler.z};
        if (SetTransformEuler(c.camT, euler)) {
            gAaLastOutput = euler;
            gAaHasOutput = true;
        }
        return;
    }

    float pitchOff = cfg.aaPitchOffset;
    float yawOff = cfg.aaYawOffset;
    if (cfg.aaPitchMode == 1) pitchOff = -std::fabs(cfg.aaPitchOffset) - 10.0f;
    else if (cfg.aaPitchMode == 2) pitchOff = std::fabs(cfg.aaPitchOffset) + 10.0f;
    else if (cfg.aaPitchMode == 3) pitchOff = 0.0f;
    else if (cfg.aaPitchMode == 4) {
        pitchOff = sinf(gAntiTime * ClampF(cfg.aaJitterSpeed, 1.0f, 60.0f)) *
                   ClampF(cfg.aaJitterRange, 0.0f, 89.0f);
    }

    float yawModeOff = 0.0f;
    if (cfg.aaYawMode == 1) yawModeOff = cfg.aaYawOffset;
    else if (cfg.aaYawMode == 2) {
        yawModeOff = sinf(gAntiTime * ClampF(cfg.aaSpinSpeed, 0.1f, 90.0f)) *
                     ClampF(cfg.aaSpinRange, 0.0f, 180.0f);
    } else if (cfg.aaYawMode == 3) {
        yawModeOff = sinf(gAntiTime * ClampF(cfg.aaJitterSpeed, 1.0f, 90.0f)) *
                     ClampF(cfg.aaJitterRange, 0.0f, 180.0f);
    } else if (cfg.aaYawMode == 0) {
        yawModeOff = 180.0f;
    }
    if (cfg.aaManualLeft) yawOff -= 90.0f;
    if (cfg.aaManualRight) yawOff += 90.0f;
    if (cfg.aaFreeStand) yawOff += 25.0f * sinf(gAntiTime * 2.0f);
    if (cfg.aaAvoidBackstab) yawOff += 35.0f;
    if (cfg.aaRandomJitter) yawOff += sinf(gAntiTime * ClampF(cfg.aaJitterSpeed, 1.0f, 90.0f) * 1.7f) *
                                    ClampF(cfg.aaJitterRange, 0.0f, 180.0f) * 0.5f;
    yawOff += yawModeOff;
    if (cfg.aaMouseOverride) yawOff += ClampF(cfg.aaModifierDegree, -90.0f, 90.0f);
    if (cfg.aaModifier != 0) yawOff += cfg.aaModifier * ClampF(cfg.aaMouseSpeed, 0.0f, 10.0f) * 3.0f;
    Vector3 euler = c.camEuler;
    euler.x = ClampF(NormDeg(gAaBaseEuler.x) + pitchOff, -89.0f, 89.0f);
    euler.y = NormDeg(gAaBaseEuler.y + yawOff);
    if (SetTransformEuler(c.camT, euler)) {
        gAaLastOutput = euler;
        gAaHasOutput = true;
        gMod.aaWorked = true;
    }
}

// ---- movement / misc -----------------------------------------------------

// ---- movement tuning -----------------------------------------------------
//
// PlayerMovement keeps a SourceMovementTuning instance (_movement) whose
// public fields are the live Source parameters, and a SourceGameMovement
// (_core) that integrates velocity. Scaling those fields is the same
// mechanism the game uses for its own walk/duck modifiers, so nothing here
// fights the simulation, and every value is restored from a capture.

struct MoveTune {
    bool captured = false;
    float bunnyFactor = 0.0f;
    float airAccelerate = 0.0f;
    float airWishCap = 0.0f;
    float maxSpeed = 0.0f;
    float ladderClimb = 0.0f;
};

MoveTune gTune;

void RestoreTuning(void* tune) {
    if (!tune) return;
    SetField(tune, "BunnyJumpMaxSpeedFactor", &gTune.bunnyFactor);
    SetField(tune, "AirAccelerate", &gTune.airAccelerate);
    SetField(tune, "AirWishSpeedCap", &gTune.airWishCap);
    SetField(tune, "LadderClimbSpeed", &gTune.ladderClimb);
    gTune.captured = false;
}

void ApplyTuning(void* mv, const Config& cfg) {
    if (!mv) return;
    void* tune = FieldObj(mv, "_movement");
    if (!tune) return;
    const bool want = cfg.bunnyHop || cfg.airStrafe || cfg.fastLadder;
    if (!want) {
        if (gTune.captured) {
            RestoreTuning(tune);
            AddLog(0.8f, 0.8f, 0.8f, "movement tuning restored");
        }
        return;
    }
    if (!gTune.captured) {
        bool ok = GetField<float>(tune, "BunnyJumpMaxSpeedFactor", gTune.bunnyFactor);
        ok = GetField<float>(tune, "AirAccelerate", gTune.airAccelerate) && ok;
        ok = GetField<float>(tune, "AirWishSpeedCap", gTune.airWishCap) && ok;
        ok = GetField<float>(tune, "MaxSpeed", gTune.maxSpeed) && ok;
        ok = GetField<float>(tune, "LadderClimbSpeed", gTune.ladderClimb) && ok;
        if (!ok) {
            LogOnce(0x47471029, "[feature] movement tuning unresolved: SourceMovementTuning fields missing");
            return;
        }
        gTune.captured = true;
    }
    if (cfg.bunnyHop) {
        // No speed is lost by jumping: the bunny factor caps at 1.
        float f = std::max(gTune.bunnyFactor, 1.0f);
        if (SetField(tune, "BunnyJumpMaxSpeedFactor", &f)) gMod.moveWorked = true;
    }
    if (cfg.airStrafe) {
        float accel = std::max(gTune.airAccelerate * 3.0f, 30.0f);
        float cap = std::max(gTune.airWishCap, gTune.maxSpeed);
        SetField(tune, "AirAccelerate", &accel);
        if (SetField(tune, "AirWishSpeedCap", &cap)) gMod.moveWorked = true;
    }
    if (cfg.fastLadder) {
        float climb = std::max(gTune.ladderClimb * 2.0f, 4.0f);
        if (SetField(tune, "LadderClimbSpeed", &climb)) gMod.moveWorked = true;
    }
}

// Fall damage is a function of the landing speed, so the honest fix is to cap
// the simulated velocity while falling instead of hiding the damage call.
void ClampFallVelocity(void* mv) {
    if (!mv) return;
    void* core = FieldObj(mv, "_core");
    if (!core) return;
    Vector3 v{0, 0, 0};
    if (!GetField<Vector3>(core, "Velocity", v)) return;
    const float safe = -550.0f;  // MaxSafeFallSpeed is 580 in this build
    if (v.y < safe) {
        v.y = safe;
        if (SetField(core, "Velocity", &v)) gMod.moveWorked = true;
    }
}

bool gSlowWalkOn = false;
bool gBhopOn = false;
bool gAirDuckOn = false;
bool gQuickSwitchOn = false;

void ApplyMovement(const Ctx& c, const Config& cfg) {
    void* mv = nullptr;
    if (c.localPc) {
        mv = CallObj0(c.localPc, "get_MovementController");
        if (!Alive(mv)) mv = FieldObj(c.localPc, "_movementController");
    }

    // bunny hop convars
    if (gRT.movementCls) {
        if (cfg.bunnyHop && !gBhopOn) {
            bool t = true;
            SetStaticField(gRT.movementCls, "AutoBunnyHopping", &t);
            SetStaticField(gRT.movementCls, "EnableBunnyHopping", &t);
            gBhopOn = true;
            AddLog(0.5f, 1.0f, 0.6f, "bunny hop convars enabled");
            Log("[feature] bunnyhop convars enabled");
        } else if (!cfg.bunnyHop && gBhopOn) {
            bool f = false;
            SetStaticField(gRT.movementCls, "AutoBunnyHopping", &f);
            SetStaticField(gRT.movementCls, "EnableBunnyHopping", &f);
            gBhopOn = false;
        }
    }

    if (mv) {
        if (cfg.bunnyHop && cfg.strafeHoldJump) {
            bool ok = false;
            bool ground = CallBoolM(mv, "get_IsGround", &ok);
            if (ok && ground) CallVoidM(mv, "JumpEvent", 0);
        }
        // slow walk
        if (cfg.slowWalk) {
            float speed = ClampF(cfg.slowWalkSpeed, 0.05f, 2.0f);
            if (cfg.slowWalkRandomize) {
                float wob = sinf(gAntiTime * 5.3f) * 0.12f;
                speed = ClampF(speed * (1.0f + wob), 0.05f, 2.0f);
            }
            float f = speed;
            void* args[] = {&f};
            if (CallVoidM(mv, "ChangeSpeed", 1, args)) {
                gSlowWalkOn = true;
                gMod.moveWorked = true;
            }
        } else if (gSlowWalkOn) {
            if (gRT.movementCls) {
                void* m = Method(gRT.movementCls, "ResetConVars", 0);
                if (m) {
                    bool ok = false;
                    InvokeRaw(m, nullptr, nullptr, &ok);
                }
            }
            gSlowWalkOn = false;
            AddLog(0.8f, 0.8f, 0.8f, "slow walk restored");
        }

        if (cfg.preventAfk) {
            float zero = 0.0f;
            if (SetField(mv, "_afkTimer", &zero)) gMod.moveWorked = true;
        }

        if (cfg.airDuck) {
            bool okG = false, okC = false;
            bool ground = CallBoolM(mv, "get_IsGround", &okG);
            bool crouch = CallBoolM(mv, "get_IsCrouch", &okC);
            if (okG && !ground && (!okC || !crouch) && !gAirDuckOn) {
                CallVoidM(mv, "ToggleCrouch", 0);
                gAirDuckOn = true;
                gMod.moveWorked = true;
            }
            if (okG && ground) gAirDuckOn = false;
        }

        if (cfg.quickSwitch && !gQuickSwitchOn) {
            // best-effort: select best available slot on rising edge
            void* gc = gRT.gcCls ? SingletonInstance(gRT.gcCls) : nullptr;
            void* hud = LocalHud(c.localPc, gc);
            if (hud) {
                CallVoidM(hud, "SelectBestAvailable", 0);
                gMod.miscWorked = true;
            }
            gQuickSwitchOn = true;
        } else if (!cfg.quickSwitch) {
            gQuickSwitchOn = false;
        }
    }

    ApplyTuning(mv, cfg);
    if (cfg.noFallDamage) ClampFallVelocity(mv);

    // Settings in this group without a validated target are logged once.
    if (cfg.jumpBug || cfg.jumpBugOnLanding || cfg.edgeJump || cfg.standaloneQuickStop ||
        cfg.jumpBugMode != 0)
        LogOnce(0x47471003, "[feature] jump/quick-stop movement unresolved");
    if (cfg.strafeAvoidCollision || cfg.strafeViewAngles ||
        cfg.strafeMovementKeys || cfg.strafeStopShift || cfg.strafeStopRelease ||
        cfg.strafeSubtick || cfg.strafeBot || cfg.strafeAssist || cfg.turnSpeed != 1.0f)
        LogOnce(0x47471004, "[feature] strafe helper subset unresolved");
}

bool gAcceptHandled = false;
bool gBuyHandled = false;
int gLastKills = -1;
int gLastDeaths = -1;
bool gChatBaseline = false;

void SendChatMessage(void* chat, const char* text) {
    if (!chat || !text || !*text) return;
    void* s = NewString(text);
    if (!s) return;
    bool team = false;
    void* args[] = {&s, &team};
    void* m = MethodOf(chat, "Send", 2);
    if (!m) return;
    bool ok = false;
    InvokeRaw(m, chat, args, &ok);
    if (ok) AddLogPalette(3, "chat: %s", text);
}

void ApplyMisc(const Ctx& c, const Config& cfg) {
    // auto accept (matchmaking ready check)
    if (cfg.autoAccept && gRT.premierCls) {
        void* view = FindObjectOfType(gRT.premierCls);
        bool vis = false;
        if (view) vis = CallBoolM(view, "get_Visible");
        if (vis && !gAcceptHandled) {
            void* m = MethodOf(view, "Accept", 0);
            bool ok = false;
            if (m) InvokeRaw(m, view, nullptr, &ok);
            if (!ok) {
                int one = 1;
                bool mine = true;
                void* args[] = {&one, &mine};
                ok = CallVoidM(view, "SetAccepted", 2, args);
            }
            if (ok) {
                gAcceptHandled = true;
                gMod.miscWorked = true;
                AddLogPalette(2, "auto-accept sent");
                Log("[feature] autoAccept invoked");
            }
        } else if (!vis) {
            gAcceptHandled = false;
        }
    }

    // auto buy
    bool wantBuy = cfg.autoBuyPrimary || cfg.autoBuySecondary || cfg.autoBuyUtility;
    if (wantBuy && gRT.buyCls) {
        void* buy = nullptr;
        void* gc = gRT.gcCls ? SingletonInstance(gRT.gcCls) : nullptr;
        void* hud = LocalHud(c.localPc, gc);
        if (hud) buy = CallObj0(hud, "get_BuyMenu");
        if (!buy) buy = FindObjectOfType(gRT.buyCls);
        bool open = false;
        if (buy) open = CallBoolM(buy, "get_IsOpened");
        if (open && !gBuyHandled) {
            CallVoidM(buy, "RefreshItems", 0);
            void* m = MethodOf(buy, "AutoBuy", 0);
            if (!m) m = MethodOf(buy, "Rebuy", 0);
            bool ok = false;
            if (m) InvokeRaw(m, buy, nullptr, &ok);
            if (ok) {
                gBuyHandled = true;
                gMod.miscWorked = true;
                AddLogPalette(4, "auto-buy executed");
                Log("[feature] autoBuy invoked (primary=%d secondary=%d utility=%d grenade=%d)",
                    (int)cfg.autoBuyPrimary, (int)cfg.autoBuySecondary,
                    (int)cfg.autoBuyUtility, (int)cfg.autoGrenade);
            }
        } else if (!open) {
            gBuyHandled = false;
        }
    }

    // chat reactions on kill/death counters
    if ((cfg.killSay || cfg.deathSay) && gRT.chatCls && c.localPlayer) {
        double kills = 0.0, deaths = 0.0;
        bool okK = CallNumberM(c.localPlayer, "get_Kills", kills);
        bool okD = CallNumberM(c.localPlayer, "get_Deaths", deaths);
        if (okK && okD) {
            int k = (int)kills, d = (int)deaths;
            gMod.chatWorked = true;
            if (!gChatBaseline) {
                gLastKills = k;
                gLastDeaths = d;
                gChatBaseline = true;
            } else {
                if (k < gLastKills || d < gLastDeaths) {
                    gLastKills = k;
                    gLastDeaths = d;
                }
                if (k > gLastKills) {
                    gLastKills = k;
                    if (cfg.killSay && cfg.killSayText[0]) {
                        void* chat = SingletonInstance(gRT.chatCls);
                        if (!chat) chat = FindObjectOfType(gRT.chatCls);
                        if (chat) SendChatMessage(chat, cfg.killSayText);
                    }
                }
                if (d > gLastDeaths) {
                    gLastDeaths = d;
                    if (cfg.deathSay && cfg.deathSayText[0]) {
                        void* chat = SingletonInstance(gRT.chatCls);
                        if (!chat) chat = FindObjectOfType(gRT.chatCls);
                        if (chat) SendChatMessage(chat, cfg.deathSayText);
                    }
                }
            }
        }
    } else {
        gChatBaseline = false;
    }

    if (cfg.overrideName || cfg.clanTag || cfg.tagAnimation)
        LogOnce(0x47471012, "[feature] identity override unresolved: no validated profile write path");
    if (cfg.hitSound || cfg.killSound)
        LogOnce(0x47471013, "[feature] hit/kill sound unresolved: no validated audio clip binding");
    if (cfg.superToss || cfg.knifeBot || cfg.autoGrenade)
        LogOnce(0x47471014, "[feature] toss/knife/grenade helper unresolved");
    if (cfg.logDamageDealt || cfg.logDamageTaken || cfg.logPurchases || cfg.logBomb || cfg.logMisses)
        LogOnce(0x47471015, "[feature] combat event logs unresolved: damage events not hooked");
    if (cfg.rageSilentAim || cfg.rageRefineShot || cfg.rageRapidFire || cfg.rageSpoofFps ||
        cfg.rageSelftrack || cfg.rageExtrapolation || cfg.rageDoubleTapHC ||
        cfg.rageDoubleTap || cfg.rageDoublePrecision || cfg.rageDelayOnPeek ||
        cfg.rageDelayUnlag || cfg.rageDelayLethal || cfg.rageForceShot ||
        cfg.ragePeekAssist || cfg.rageDuckPeek || cfg.rageQuickPeek ||
        cfg.rageRetreatOnShot || cfg.rageAutoStop || cfg.rageStopOnShift ||
        cfg.rageTickbaseShift || cfg.rageWeaponProfile != 0 || cfg.rageHistory != 0 ||
        cfg.rageRemoveSpread != 0 || cfg.rageDoubleTapMode != 0 ||
        cfg.rageQuickStopMode != 0 || cfg.ragePeekColor != 0 ||
        cfg.rageMaxWalls != 1.0f || cfg.rageKillDelay > 0.0f ||
        cfg.rageDoubleTapShots != 2 || cfg.rageDoubleTapCharge != 0)
        LogOnce(0x47471016, "[feature] rage subset partial: silent aim/rapid fire/tickbase unresolved");
    if (cfg.antiAimEnabled &&
        (cfg.aaDisableOnFreeze || cfg.aaMouseReturn || cfg.aaColor != 6))
        LogOnce(0x47471025, "[feature] anti-aim subset partial: freeze/yaw-base/visual options limited");
    if (cfg.backtrackEnabled && !gMod.backtrackWorked)
        LogOnce(0x47471017, "[feature] backtrack: no snapshot history for the current target yet");
    if (cfg.legitMultiPoint || cfg.legitWeapon != 0)
        LogOnce(0x47471018, "[feature] legit subset partial: multi-point/weapon limits unresolved");
    if (cfg.tracerLocalColor != 3 || cfg.tracerEnemyColor != 0 ||
        cfg.tracerTeamColor != 4 || cfg.hitMarkerColor != 8)
        LogOnce(0x47471026, "[feature] tracer/marker colors not exposed by the spawner; style index used");
}

// ---- inventory / skins ---------------------------------------------------
//
// Build 8 exposes one local entry for a skin: ArmsController.SetSkin(string
// skin, StatTrak stattrak). It loads the material for the held weapon and
// applies it to the viewmodel; anything that needs the server (the PunRPC
// path in WeaponMaterialManager) is out of scope and left alone.

void* gSkinArms = nullptr;
void* gSkinWeapon = nullptr;
std::string gSkinId;

void* NewStatTrak(bool enable, int kills) {
    static void* cls = nullptr;
    if (!cls) cls = UClass("", "StatTrak");
    if (!cls) return nullptr;
    void* obj = il2::NewObject(cls);
    if (!obj) return nullptr;
    void* ctor = Method(cls, ".ctor", 2);
    if (ctor) {
        bool on = enable;
        int count = kills;
        void* args[] = {&on, &count};
        bool ok = false;
        il2::InvokeRaw(ctor, obj, args, &ok);
    }
    return obj;
}

void ApplyInventory(const Ctx& c, const Config& cfg) {
    const bool wantSkin  = cfg.skinChanger && cfg.skinId[0];
    const bool wantKnife = cfg.invKnife && cfg.invKnifeId[0];
    if (!wantSkin && !wantKnife) {
        gSkinArms = nullptr;
        gSkinWeapon = nullptr;
        gSkinId.clear();
        if (cfg.invStattrack || cfg.invStickers || cfg.invGraffiti || cfg.invGloves)
            LogOnce(0x47471027, "[feature] inventory subset unresolved: stattrack/stickers/graffiti/gloves need a validated write path");
        return;
    }

    void* arms = LocalArms(c.localPc);
    if (!arms) return;
    void* weapon = CallObj0(arms, "get_CurrentController");
    if (!Alive(weapon)) weapon = nullptr;

    bool ok = false;
    const bool knife = CallBoolM(arms, "get_isKnife", &ok);
    const char* want = nullptr;
    if (knife && wantKnife) want = cfg.invKnifeId;
    else if (wantSkin) want = cfg.skinId;
    if (!want) return;
    if (gSkinArms == arms && gSkinWeapon == weapon && gSkinId == want) return;

    void* m = MethodOf(arms, "SetSkin", 2);
    if (!m) {
        LogOnce(0x47471028, "[feature] ArmsController.SetSkin(string, StatTrak) not resolved");
        return;
    }

    uint32_t stattrakRoot = 0;
    void* stattrak = nullptr;
    if (cfg.invStattrack) {
        stattrak = NewStatTrak(true, 0);
        if (stattrak) stattrakRoot = il2::Root(stattrak);
    }
    void* skin = il2::NewString(want);
    if (!skin) return;
    void* args[] = {skin, stattrak};
    bool invoked = false;
    il2::InvokeRaw(m, arms, args, &invoked);
    if (stattrakRoot) il2::Unroot(stattrakRoot);

    gSkinArms = arms;
    gSkinWeapon = weapon;
    gSkinId = want;
    if (invoked) {
        gMod.skinResolved = true;
        AddLogPalette(cfg.colorTeam, "skin -> %s", want);
        Log("[feature] skin applied: %s (knife=%d)", want, (int)knife);
    } else {
        LogOnce(0x47471029, "[feature] ArmsController.SetSkin threw for %s", want);
    }
}

// ---- ambience ------------------------------------------------------------

struct SavedLight {
    void* obj = nullptr;
    Color color{1, 1, 1, 1};
    float intensity = 1.0f;
    bool enabled = true;
};

struct AmbSave {
    bool captured = false;
    void* cam = nullptr;
    Color camBg{0, 0, 0, 1};
    int camFlags = 1;
    std::vector<SavedLight> lights;
    void* bloom = nullptr;
    float bloomIntensity = 1.0f;
    bool bloomEnabled = true;
    void* tone = nullptr;
    float toneExposure = 1.0f;
    bool toneEnabled = true;
    void* dof = nullptr;
    float dofFocalLength = 10.0f;
    float dofFocalSize = 0.05f;
    float dofAperture = 5.0f;
    float dofMaxBlur = 2.0f;
    bool dofEnabled = true;
    std::vector<void*> renderersShadow;
    std::vector<void*> particles;
    // GlobalFog image effect (distance/height fog lives here, not in
    // RenderSettings: build 8 only exposes fog getters on that class).
    void* fog = nullptr;
    bool fogDistance = false;
    bool fogHeight = false;
    bool fogEnabled = true;
    float fogStart = 0.0f;
    float fogHeightDensity = 0.0f;
};

AmbSave gAmb;
int gAmbTick = 0;
bool gFogDirty = false;
std::chrono::steady_clock::time_point gNextFogProbe = Now();

bool AnyAmbOn(const Config& cfg) {
    return cfg.ambNight || cfg.ambFullbright || cfg.ambSky || cfg.ambSun ||
           cfg.ambFog || cfg.ambBloom || cfg.ambExposure || cfg.ambDof ||
           cfg.ambRain || cfg.ambSnow || cfg.ambStars || cfg.ambWind ||
           cfg.ambLightning || cfg.ambWet || cfg.ambLightStrikeKill ||
           cfg.ambLightSkyFlash || cfg.remFog || cfg.remLighting ||
           cfg.remPost || cfg.remShadows || cfg.remSkybox || cfg.remParticles;
}

bool SupportedAmbOn(const Config& cfg) {
    return cfg.ambNight || cfg.ambFullbright || cfg.ambSky || cfg.ambSun ||
           cfg.ambBloom || cfg.ambExposure || cfg.ambDof ||
           cfg.remFog || cfg.ambFog ||
           cfg.remLighting || cfg.remPost || cfg.remShadows ||
           cfg.remSkybox || cfg.remParticles;
}

Color PaletteColor4(int index, float alpha = 1.0f) {
    float rgba[4] = {1, 1, 1, 1};
    PaletteColor(index, rgba);
    return Color{rgba[0], rgba[1], rgba[2], alpha};
}

bool GetColorMethod(void* obj, const char* name, Color& out) {
    if (!obj) return false;
    void* m = MethodOf(obj, name, 0);
    if (!m) return false;
    bool ok = false;
    InvokeValue(m, obj, nullptr, &out, sizeof(out), &ok);
    return ok;
}

bool GetNumberMethod(void* obj, const char* name, float& out) {
    out = 0.0f;
    double d = 0.0;
    if (!obj || !CallNumberM(obj, name, d)) return false;
    out = (float)d;
    return true;
}

void SetFloatMethod(void* obj, const char* name, float v) {
    if (!obj) return;
    void* m = MethodOf(obj, name, 1);
    if (!m) return;
    void* args[] = {&v};
    bool ok = false;
    InvokeRaw(m, obj, args, &ok);
}

void SetIntMethod(void* obj, const char* name, int v) {
    if (!obj) return;
    void* m = MethodOf(obj, name, 1);
    if (!m) return;
    void* args[] = {&v};
    bool ok = false;
    InvokeRaw(m, obj, args, &ok);
}

void SetBoolMethod(void* obj, const char* name, bool v) {
    if (!obj) return;
    void* m = MethodOf(obj, name, 1);
    if (!m) return;
    void* args[] = {&v};
    bool ok = false;
    InvokeRaw(m, obj, args, &ok);
}

void CaptureAmbience() {
    gAmb = AmbSave();
    gAmb.captured = true;
    if (gRT.cameraCls) {
        void* cam = FindLocalCamera(nullptr);
        if (Alive(cam)) {
            gAmb.cam = cam;
            GetColorMethod(cam, "get_backgroundColor", gAmb.camBg);
            double f = 0.0;
            if (CallNumberM(cam, "get_clearFlags", f)) gAmb.camFlags = (int)f;
        }
    }
    if (gRT.lightCls) {
        for (void* l : FindObjectsOfType(gRT.lightCls, false)) {
            if (!Alive(l)) continue;
            SavedLight sl;
            sl.obj = l;
            GetColorMethod(l, "get_color", sl.color);
            GetNumberMethod(l, "get_intensity", sl.intensity);
            bool ok = false;
            sl.enabled = CallBoolM(l, "get_enabled", &ok);
            if (!ok) sl.enabled = true;
            gAmb.lights.push_back(sl);
        }
    }
    if (gRT.bloomCls) {
        void* b = FindObjectOfType(gRT.bloomCls);
        if (Alive(b)) {
            gAmb.bloom = b;
            float f = 1.0f;
            if (GetField<float>(b, "bloomIntensity", f)) gAmb.bloomIntensity = f;
            bool ok = false;
            gAmb.bloomEnabled = CallBoolM(b, "get_enabled", &ok);
            if (!ok) gAmb.bloomEnabled = true;
        }
    }
    if (gRT.toneCls) {
        void* t = FindObjectOfType(gRT.toneCls);
        if (Alive(t)) {
            gAmb.tone = t;
            float f = 1.0f;
            if (GetField<float>(t, "exposureAdjustment", f)) gAmb.toneExposure = f;
            bool ok = false;
            gAmb.toneEnabled = CallBoolM(t, "get_enabled", &ok);
            if (!ok) gAmb.toneEnabled = true;
        }
    }
    if (gRT.dofCls) {
        void* d = FindObjectOfType(gRT.dofCls);
        if (Alive(d)) {
            gAmb.dof = d;
            float f = 0.0f;
            if (GetField<float>(d, "focalLength", f)) gAmb.dofFocalLength = f;
            if (GetField<float>(d, "focalSize", f)) gAmb.dofFocalSize = f;
            if (GetField<float>(d, "aperture", f)) gAmb.dofAperture = f;
            if (GetField<float>(d, "maxBlurSize", f)) gAmb.dofMaxBlur = f;
            bool ok = false;
            gAmb.dofEnabled = CallBoolM(d, "get_enabled", &ok);
            if (!ok) gAmb.dofEnabled = true;
        }
    }
    if (gRT.fogCls) {
        void* f = FindObjectOfType(gRT.fogCls);
        if (Alive(f)) {
            gAmb.fog = f;
            bool b = false;
            if (GetField<bool>(f, "distanceFog", b)) gAmb.fogDistance = b;
            if (GetField<bool>(f, "heightFog", b)) gAmb.fogHeight = b;
            float v = 0.0f;
            if (GetField<float>(f, "startDistance", v)) gAmb.fogStart = v;
            if (GetField<float>(f, "heightDensity", v)) gAmb.fogHeightDensity = v;
            bool ok = false;
            gAmb.fogEnabled = CallBoolM(f, "get_enabled", &ok);
            if (!ok) gAmb.fogEnabled = true;
        }
    }
    if (gRT.rendererCls && Cfg().remShadows) {
        for (void* r : FindObjectsOfType(gRT.rendererCls, false)) {
            if (Alive(r)) gAmb.renderersShadow.push_back(r);
        }
    }
    if (gRT.particleCls && Cfg().remParticles) {
        for (void* p : FindObjectsOfType(gRT.particleCls, false)) {
            if (Alive(p)) gAmb.particles.push_back(p);
        }
    }
}

void RestoreFog() {
    if (!Alive(gAmb.fog)) return;
    SetBoolMethod(gAmb.fog, "set_enabled", gAmb.fogEnabled);
    bool d = gAmb.fogDistance, h = gAmb.fogHeight;
    if (SetField(gAmb.fog, "distanceFog", &d) && SetField(gAmb.fog, "heightFog", &h)) {
        float start = gAmb.fogStart;
        float density = gAmb.fogHeightDensity;
        SetField(gAmb.fog, "startDistance", &start);
        SetField(gAmb.fog, "heightDensity", &density);
    }
    gFogDirty = false;
}

void ApplyFog(const Config& cfg) {
    if (!cfg.remFog && !cfg.ambFog) {
        if (gFogDirty) RestoreFog();
        return;
    }
    if (!gRT.fogCls) {
        LogOnce(0x47471021, "[feature] fog unresolved: GlobalFog class not found in this build");
        return;
    }
    if (!Alive(gAmb.fog)) {
        // Probing the scene is not free; retry twice a second, not every tick.
        if (Now() < gNextFogProbe) return;
        gNextFogProbe = Now() + std::chrono::seconds(2);
        gAmb.fog = FindObjectOfType(gRT.fogCls);
    }
    void* fog = gAmb.fog;
    if (!Alive(fog)) {
        LogOnce(0x47471021, "[feature] fog unresolved: no GlobalFog component on the scene camera");
        return;
    }
    if (cfg.remFog) {
        SetBoolMethod(fog, "set_enabled", false);
        gFogDirty = true;
        gMod.ambWorked = true;
        return;
    }
    SetBoolMethod(fog, "set_enabled", true);
    bool distance = true, height = true;
    SetField(fog, "distanceFog", &distance);
    SetField(fog, "heightFog", &height);
    float start = ClampF(cfg.ambFogDistance, 0.0f, 500.0f);
    float density = ClampF(cfg.ambFogDensity, 0.001f, 10.0f);
    SetField(fog, "startDistance", &start);
    SetField(fog, "heightDensity", &density);
    gFogDirty = true;
    gMod.ambWorked = true;
}

void RestoreAmbience() {
    if (!gAmb.captured) return;
    if (Alive(gAmb.cam)) {
        void* m = MethodOf(gAmb.cam, "set_backgroundColor", 1);
        if (m) {
            Color c = gAmb.camBg;
            void* args[] = {&c};
            bool ok = false;
            InvokeRaw(m, gAmb.cam, args, &ok);
        }
        SetIntMethod(gAmb.cam, "set_clearFlags", gAmb.camFlags);
    }
    for (const SavedLight& sl : gAmb.lights) {
        if (!Alive(sl.obj)) continue;
        void* m = MethodOf(sl.obj, "set_color", 1);
        if (m) {
            Color c = sl.color;
            void* args[] = {&c};
            bool ok = false;
            InvokeRaw(m, sl.obj, args, &ok);
        }
        SetFloatMethod(sl.obj, "set_intensity", sl.intensity);
        SetBoolMethod(sl.obj, "set_enabled", sl.enabled);
    }
    if (Alive(gAmb.bloom)) {
        SetField(gAmb.bloom, "bloomIntensity", &gAmb.bloomIntensity);
        SetBoolMethod(gAmb.bloom, "set_enabled", gAmb.bloomEnabled);
    }
    if (Alive(gAmb.tone)) {
        SetField(gAmb.tone, "exposureAdjustment", &gAmb.toneExposure);
        SetBoolMethod(gAmb.tone, "set_enabled", gAmb.toneEnabled);
    }
    if (Alive(gAmb.dof)) {
        SetField(gAmb.dof, "focalLength", &gAmb.dofFocalLength);
        SetField(gAmb.dof, "focalSize", &gAmb.dofFocalSize);
        SetField(gAmb.dof, "aperture", &gAmb.dofAperture);
        SetField(gAmb.dof, "maxBlurSize", &gAmb.dofMaxBlur);
        SetBoolMethod(gAmb.dof, "set_enabled", gAmb.dofEnabled);
    }
    for (void* r : gAmb.renderersShadow) {
        if (!Alive(r)) continue;
        SetIntMethod(r, "set_shadowCastingMode", 1);
        SetBoolMethod(r, "set_receiveShadows", true);
    }
    for (void* p : gAmb.particles) {
        if (!Alive(p)) continue;
        bool withChildren = true;
        void* m = MethodOf(p, "Play", 1);
        if (m) {
            void* args[] = {&withChildren};
            bool ok = false;
            InvokeRaw(m, p, args, &ok);
        }
    }
    RestoreFog();
    gAmb = AmbSave();
    gMod.ambWorked = false;
}

void ApplyAmbience(const Ctx& c, const Config& cfg) {
    (void)c;
    bool any = AnyAmbOn(cfg);
    bool supported = SupportedAmbOn(cfg);
    if (!any) {
        if (gAmb.captured) {
            RestoreAmbience();
            AddLog(0.8f, 0.8f, 0.8f, "ambience restored");
        }
        return;
    }
    if (!supported) {
        if (gAmb.captured) RestoreAmbience();
        LogOnce(0x47471020, "[feature] weather/fog ambience unresolved: no validated world hooks");
        return;
    }
    if (!gAmb.captured) {
        CaptureAmbience();
        AddLogPalette(5, "ambience captured and applied");
        Log("[feature] ambience capture camera=%p lights=%d", gAmb.cam, (int)gAmb.lights.size());
    }
    ApplyFog(cfg);
    if ((gAmbTick++ % 12) != 0) return;

    void* cam = Alive(gAmb.cam) ? gAmb.cam : (gAmb.cam = FindLocalCamera(nullptr));
    Color nightCol = PaletteColor4(cfg.ambNightColor);
    float dark = ClampF(cfg.ambDarkness, 0.0f, 1.0f);
    Color fullCol = PaletteColor4(cfg.ambFullbrightColor);
    Color skyCol = PaletteColor4(cfg.ambSkyColor);
    Color sunCol = PaletteColor4(cfg.ambSunColor);

    if (Alive(cam)) {
        bool setBg = false;
        Color bg = gAmb.camBg;
        int flags = gAmb.camFlags;
        if (cfg.remSkybox) {
            bg = Color{0.0f, 0.0f, 0.0f, 1.0f};
            flags = 2; // SolidColor
            setBg = true;
        }
        if (cfg.ambSky) {
            bg = skyCol;
            flags = 2;
            setBg = true;
        }
        if (cfg.ambNight) {
            bg = Color{nightCol.r * (1.0f - dark * 0.85f),
                       nightCol.g * (1.0f - dark * 0.85f),
                       nightCol.b * (1.0f - dark * 0.85f), 1.0f};
            flags = 2;
            setBg = true;
        }
        if (cfg.ambFullbright) {
            float i = ClampF(cfg.ambFullbrightInt, 0.0f, 4.0f);
            bg = Color{fullCol.r * i, fullCol.g * i, fullCol.b * i, 1.0f};
            flags = 2;
            setBg = true;
        }
        if (setBg) {
            void* m = MethodOf(cam, "set_backgroundColor", 1);
            if (m) {
                Color copy = bg;
                void* args[] = {&copy};
                bool ok = false;
                InvokeRaw(m, cam, args, &ok);
                if (ok) gMod.ambWorked = true;
            }
            SetIntMethod(cam, "set_clearFlags", flags);
            double f = 0.0;
            if (CallNumberM(cam, "get_clearFlags", f)) (void)f;
        }
    }

    if (gRT.lightCls && (cfg.ambNight || cfg.ambFullbright || cfg.ambSky ||
                         cfg.ambSun || cfg.ambSunInt != 1.0f || cfg.remLighting)) {
        auto lights = FindObjectsOfType(gRT.lightCls, false);
        for (void* l : lights) {
            if (!Alive(l)) continue;
            if (cfg.remLighting) {
                SetBoolMethod(l, "set_enabled", false);
                gMod.ambWorked = true;
                continue;
            }
            SetBoolMethod(l, "set_enabled", true);
            float baseI = 1.0f;
            bool foundBase = false;
            for (const SavedLight& sl : gAmb.lights) {
                if (sl.obj == l) {
                    baseI = sl.intensity;
                    foundBase = true;
                    break;
                }
            }
            if (!foundBase) foundBase = GetNumberMethod(l, "get_intensity", baseI);
            float intensity = baseI;
            Color col = sunCol;
            if (cfg.ambNight) {
                intensity = baseI * (1.0f - dark * 0.8f);
                col = Color{nightCol.r, nightCol.g, nightCol.b, 1.0f};
            }
            if (cfg.ambFullbright) {
                intensity = std::max(intensity, 2.0f * ClampF(cfg.ambFullbrightInt, 0.0f, 4.0f));
                col = fullCol;
            }
            if (cfg.ambSky) col = skyCol;
            if (cfg.ambSun) {
                intensity = baseI * ClampF(cfg.ambSunInt, 0.0f, 4.0f);
                col = sunCol;
            }
            void* cm = MethodOf(l, "set_color", 1);
            if (cm) {
                Color copy = col;
                void* args[] = {&copy};
                bool ok = false;
                InvokeRaw(cm, l, args, &ok);
                if (ok) gMod.ambWorked = true;
            }
            SetFloatMethod(l, "set_intensity", ClampF(intensity, 0.0f, 8.0f));
        }
    }

    // post processing
    if (gRT.bloomCls) {
        void* b = Alive(gAmb.bloom) ? gAmb.bloom : FindObjectOfType(gRT.bloomCls);
        if (Alive(b)) {
            if (cfg.remPost) {
                SetBoolMethod(b, "set_enabled", false);
                gMod.ambWorked = true;
            } else if (cfg.ambBloom) {
                float v = gAmb.bloomIntensity * ClampF(cfg.ambBloomAmount, 0.0f, 4.0f);
                if (SetField(b, "bloomIntensity", &v)) gMod.ambWorked = true;
            }
        }
    }
    if (gRT.toneCls) {
        void* t = Alive(gAmb.tone) ? gAmb.tone : FindObjectOfType(gRT.toneCls);
        if (Alive(t)) {
            if (cfg.remPost) {
                SetBoolMethod(t, "set_enabled", false);
                gMod.ambWorked = true;
            } else if (cfg.ambExposure) {
                float v = gAmb.toneExposure * ClampF(cfg.ambExposureLevel, 0.0f, 4.0f);
                if (SetField(t, "exposureAdjustment", &v)) gMod.ambWorked = true;
            }
        }
    }
    if (gRT.dofCls) {
        void* d = Alive(gAmb.dof) ? gAmb.dof : FindObjectOfType(gRT.dofCls);
        if (Alive(d)) {
            if (cfg.remPost) {
                SetBoolMethod(d, "set_enabled", false);
                gMod.ambWorked = true;
            } else if (cfg.ambDof) {
                float nearV = ClampF(cfg.ambDofNear, 0.1f, 20.0f);
                float farV = ClampF(cfg.ambDofFar, nearV + 1.0f, 500.0f);
                float focal = nearV;
                float fsize = ClampF((farV - nearV) / 100.0f, 0.01f, 5.0f);
                bool ok = SetField(d, "focalLength", &focal);
                ok = SetField(d, "focalSize", &fsize) || ok;
                if (ok) gMod.ambWorked = true;
            }
        }
    }
    if (cfg.remShadows && gRT.rendererCls) {
        auto rs = FindObjectsOfType(gRT.rendererCls, false);
        for (void* r : rs) {
            if (!Alive(r)) continue;
            SetIntMethod(r, "set_shadowCastingMode", 0);
            SetBoolMethod(r, "set_receiveShadows", false);
        }
        gMod.ambWorked = true;
    }
    if (cfg.remParticles && gRT.particleCls) {
        auto ps = FindObjectsOfType(gRT.particleCls, false);
        for (void* p : ps) {
            if (!Alive(p)) continue;
            bool withChildren = true;
            void* m = MethodOf(p, "Stop", 1);
            if (m) {
                void* args[] = {&withChildren};
                bool ok = false;
                InvokeRaw(m, p, args, &ok);
            }
        }
        gMod.ambWorked = true;
    }

    if (cfg.ambRain || cfg.ambSnow || cfg.ambStars || cfg.ambWind ||
        cfg.ambLightning || cfg.ambWet || cfg.ambLightStrikeKill || cfg.ambLightSkyFlash)
        LogOnce(0x47471022, "[feature] weather/lightning ambience unresolved: no weather classes in dump");
    if (cfg.ambSkybox != 0 || cfg.ambSkyColor != 4)
        LogOnce(0x47471023, "[feature] ambSkybox preset selection not exposed; sky color used");
    if (cfg.ambMap != 0 || cfg.ambPreset != 5)
        LogOnce(0x47471024, "[feature] per-map/preset ambience selection not exposed");
}

// ---- offense -------------------------------------------------------------
//
// Three engine channels, all through the runtime bridge:
//   * mass kill / per-player hide: PlayerController declares [PunRPC] methods
//     Suicide() and SetHidden(int,bool,string). PhotonView.RpcSecure raises the
//     event for a view id, so raising it on a remote player's view makes that
//     player's own client run the method against its own body.
//   * unlock all: InventoryController._entries is the List<InventoryEntry> the
//     grid draws. Entries are appended from a cloned template, so the cell
//     renders with a real definition even for a skin the profile never owned.
//   * hardware id: GWDevice.mm swaps the vendor identifier and drops the cached
//     copies the game keeps in NSUserDefaults.

void* gInt32Cls = nullptr;
void* gBoolCls = nullptr;
float gKillAcc = 0.0f;
float gLaggerAcc = 0.0f;
bool gUnlockDone = false;

void* BoxValue(void* klass, const void* value, size_t size) {
    if (!klass || !value || size == 0 || size > 8) return nullptr;
    void* box = NewObject(klass);
    if (!box) return nullptr;
    std::memcpy((char*)box + 0x10, value, size);
    return box;
}

// PUN 2 has both RPC(string, RpcTarget, object[]) and
// RpcSecure(string, RpcTarget, bool, object[]). The four-argument form cannot
// be confused with the Player-targeted overload, so it goes first.
bool RaiseRpc(void* view, const char* method, int target, void** args, int argc) {
    if (!view || !gRT.objectCls) return false;
    void* name = NewString(method);
    void* arr = NewArray(gRT.objectCls, (size_t)(argc > 0 ? argc : 0));
    if (!name || !arr) return false;
    if (argc > 0) {
        void** elems = (void**)ArrayElements(arr);
        if (!elems) return false;
        for (int i = 0; i < argc; i++) elems[i] = args[i];
    }
    int t = target;
    bool ok = false;
    void* secure = MethodOf(view, "RpcSecure", 4);
    if (secure) {
        bool encrypt = false;
        void* p[4] = { name, &t, &encrypt, arr };
        InvokeRaw(secure, view, p, &ok);
        if (ok) return true;
    }
    void* plain = MethodOf(view, "RPC", 3);
    if (!plain) return false;
    void* p3[3] = { name, &t, arr };
    InvokeRaw(plain, view, p3, &ok);
    return ok;
}

void ApplyMassKill(const Ctx& c, const Config& cfg) {
    if (!cfg.killAllPlayers) { gKillAcc = 0.0f; return; }
    if (!gRT.pcCls) return;
    gKillAcc += gTickDt;
    if (gKillAcc < 0.50f) return;
    gKillAcc = 0.0f;

    auto all = FindObjectsOfType(gRT.pcCls, false);
    int raised = 0;
    for (void* pc : all) {
        if (!Alive(pc) || pc == c.localPc) continue;
        void* view = CallObj0(pc, "get_Photon");
        if (!view) continue;
        if (RaiseRpc(view, "Suicide", 0, nullptr, 0)) raised++;
    }
    if (raised > 0) {
        gMod.offenseWorked = true;
        Log("%s", "[offense] kill-all: remote views accepted the Suicide RPC");
    } else {
        LogOnce(0x47471032, "[offense] kill-all unresolved: no remote PhotonView accepted the RPC");
    }
}

void ApplyLagger(const Ctx& c, const Config& cfg) {
    if (!cfg.laggerOn) { gLaggerAcc = 0.0f; return; }
    if (!gRT.pcCls) return;
    gLaggerAcc += gTickDt;
    if (gLaggerAcc < 0.25f) return;
    gLaggerAcc = 0.0f;

    if (!gInt32Cls) gInt32Cls = ClassAny("System", "Int32");
    if (!gBoolCls) gBoolCls = ClassAny("System", "Boolean");

    auto all = FindObjectsOfType(gRT.pcCls, false);
    std::vector<void*> views;
    for (void* pc : all) {
        if (!Alive(pc) || pc == c.localPc) continue;
        void* view = CallObj0(pc, "get_Photon");
        if (view) views.push_back(view);
    }
    if (views.empty()) {
        LogOnce(0x47471033, "[offense] lagger unresolved: no remote player views found");
        return;
    }
    int pick = cfg.laggerTarget;
    if (pick < 0) pick = 0;
    void* view = views[(size_t)pick % views.size()];

    int reason = 0;
    bool hidden = true;
    void* src = NewString("gw-lagger");
    void* boxedReason = BoxValue(gInt32Cls, &reason, sizeof(reason));
    void* boxedHidden = BoxValue(gBoolCls, &hidden, sizeof(hidden));
    if (!boxedReason || !boxedHidden || !src) return;
    void* args[] = { boxedReason, boxedHidden, src };
    if (RaiseRpc(view, "SetHidden", 0, args, 3)) {
        gMod.offenseWorked = true;
    } else {
        LogOnce(0x47471034, "[offense] lagger unresolved: SetHidden RPC rejected");
    }
}

void ApplyUnlockAll(const Config& cfg) {
    if (!cfg.unlockAllSkins || gUnlockDone) return;
    if (!gRT.invCls) {
        LogOnce(0x47471035, "[offense] unlock-all unresolved: InventoryController class missing");
        return;
    }
    void* inv = FindObjectOfType(gRT.invCls);
    if (!inv) return;
    void* entries = FieldObj(inv, "_entries");
    if (!entries) return;

    void* arr = nullptr;
    int size = 0;
    if (!GetField<void*>(entries, "_items", arr) || !arr) return;
    if (!GetField<int>(entries, "_size", size) || size <= 0) return;
    void** items = (void**)ArrayElements(arr);
    if (!items || !Alive(items[0])) return;

    void* tpl = items[0];
    void* tplItem = FieldObj(tpl, "Item");
    if (!tplItem) return;
    void* entryCls = KlassOf(tpl);
    void* itemCls = KlassOf(tplItem);
    void* add = MethodOf(entries, "Add", 1);
    if (!entryCls || !itemCls || !add) return;

    unsigned injected = 0;
    for (unsigned i = 0; i < skins::kTileCount; i++) {
        const char* id = skins::kTiles[i].id;
        if (!id) continue;
        void* entry = NewObject(entryCls);
        void* item = NewObject(itemCls);
        if (!entry || !item) break;
        // Template fields up to Next/Tail keep the cell renderable; Count is
        // forced to one so the stack does not merge into the template's pile.
        std::memcpy((char*)entry + 0x10, (char*)tpl + 0x10, 0x40);
        std::memcpy((char*)item + 0x10, (char*)tplItem + 0x10, 0x58);
        void* name = NewString(id);
        void* uid = NewString(id);
        if (!name || !uid) break;
        SetField(item, "Name", &name);
        SetField(item, "uid", &uid);
        int count = 1;
        SetField(entry, "Count", &count);
        SetField(entry, "Item", &item);
        bool ok = false;
        void* args[] = { &entry };
        InvokeRaw(add, entries, args, &ok);
        if (ok) injected++;
    }

    gUnlockDone = true;
    if (injected > 0) {
        gMod.unlockResolved = true;
        Log("%s", "[offense] unlock-all: catalog injected into the inventory grid");
    } else {
        LogOnce(0x47471037, "[offense] unlock-all unresolved: entry template rejected");
    }
}

void ApplyOffense(const Ctx& c, const Config& cfg) {
    device::SetSpoof(cfg.hwidSpoof);
    ApplyUnlockAll(cfg);
    ApplyMassKill(c, cfg);
    ApplyLagger(c, cfg);
}

// ---- statuses ------------------------------------------------------------

bool AnyMovementOn(const Config& c) {
    return c.bunnyHop || c.airStrafe || c.strafeAvoidCollision || c.strafeViewAngles ||
           c.strafeMovementKeys || c.strafeHoldJump || c.strafeStopShift ||
           c.strafeStopRelease || c.strafeSubtick || c.strafeBot || c.jumpBug ||
           c.jumpBugOnLanding || c.noFallDamage || c.standaloneQuickStop ||
           c.strafeAssist || c.edgeJump || c.slowWalk || c.slowWalkRandomize ||
           c.fastLadder || c.airDuck;
}

bool MovementSupported(const Config& c) {
    return c.bunnyHop || c.strafeHoldJump || c.slowWalk || c.preventAfk ||
           c.airDuck || c.quickSwitch;
}

bool AnyMiscOn(const Config& c) {
    return c.quickSwitch || c.radarHack || c.superToss || c.knifeBot || c.preventAfk ||
           c.hitSound || c.killSound || c.autoBuyPrimary || c.autoBuySecondary ||
           c.autoBuyUtility || c.autoGrenade || c.autoAccept || c.overrideName ||
           c.clanTag || c.tagAnimation || c.killSay || c.deathSay || c.skinChanger ||
           c.logDamageDealt || c.logDamageTaken || c.logPurchases || c.logBomb ||
           c.logMisses;
}

std::string JoinNames(const std::vector<std::string>& v) {
    std::string out;
    for (size_t i = 0; i < v.size(); ++i) {
        if (i) out += ",";
        out += v[i];
    }
    return out;
}

std::string StateForGroup(bool enabled, bool resolved, bool partial) {
    if (!enabled) return "idle";
    if (!resolved) return "unresolved";
    return partial ? "partial" : "active";
}

} // namespace

// ---- public API ----------------------------------------------------------

bool Features::Init() {
    if (gInitialized) return true;
    CrashStage("engine:api");
    if (!il2::Init()) {
        Log("[feature] il2cpp init failed (missing=%d)", il2::MissingCount());
        return false;
    }
    if (!gRT.classes) {
        gRT.objectCls = UClass("UnityEngine", "Object");
        gRT.componentCls = UClass("UnityEngine", "Component");
        gRT.goCls = UClass("UnityEngine", "GameObject");
        gRT.transformCls = UClass("UnityEngine", "Transform");
        gRT.cameraCls = UClass("UnityEngine", "Camera");
        gRT.screenCls = UClass("UnityEngine", "Screen");
        gRT.lightCls = UClass("UnityEngine", "Light");
        gRT.rendererCls = UClass("UnityEngine", "Renderer");
        gRT.particleCls = UClass("UnityEngine", "ParticleSystem");
        gRT.qualityCls = UClass("UnityEngine", "QualitySettings");
        gRT.renderSettingsCls = UClass("UnityEngine", "RenderSettings");
        gRT.behaviourCls = UClass("UnityEngine", "Behaviour");

        gRT.pcCls = UClass("", "PlayerController");
        gRT.gcCls = UClass("ScarletWork.Game", "GameController");
        gRT.chatCls = UClass("ScarletWork.Game", "ChatManager");
        gRT.photonNetCls = UClass("Photon.Pun", "PhotonNetwork");
        gRT.photonPlayerCls = UClass("Photon.Realtime", "Player");
        gRT.photonViewCls = UClass("Photon.Pun", "PhotonView");
        gRT.wallHackCls = UClass("ScarletWork.Game", "TournamentWallHack");
        gRT.cullingCls = UClass("", "PlayerCulling");
        gRT.movementCls = UClass("", "PlayerMovement");
        gRT.lockCls = UClass("ScarletWork.Game", "PlayerLock");
        gRT.aimingCls = UClass("", "PlayerAiming");
        gRT.skeletonCls = UClass("ScarletWork.Game", "PlayerSkeleton");
        gRT.armsCls = UClass("", "ArmsController");
        gRT.premierCls = UClass("ScarletWork.Premier.UI", "PremierAcceptView");
        gRT.buyCls = UClass("ScarletWork.Game.BuyMenu", "BuyMenuView");
        gRT.hudCls = UClass("", "HudController");
        gRT.bloomCls = UClass("UnityStandardAssets.ImageEffects", "Bloom");
        gRT.dofCls = UClass("UnityStandardAssets.ImageEffects", "DepthOfField");
        gRT.toneCls = UClass("UnityStandardAssets.ImageEffects", "Tonemapping");
        gRT.radarCls = UClass("ScarletWork.Game.Radar", "RadarView");
        gRT.radarMgrCls = UClass("", "RadarManager");
        gRT.fogCls = UClass("UnityStandardAssets.ImageEffects", "GlobalFog");
        gRT.grenadeMgrCls = UClass("ScarletWork.Game.Grenades", "GrenadeManager");
        gRT.occCls = UClass("", "OccclisonController");
        gRT.weaponMatCls = UClass("ScarletWork.Game", "WeaponMaterialManager");
        gRT.invCls = UClass("", "InventoryController");
        gRT.pnCls = UClass("", "PlayerNetwork");
        gRT.tracersCls = UClass("ScarletWork.Game.Effects", "BulletTracers");
        gRT.bulletTraceCls = UClass("ScarletWork.Hit", "BulletTrace");
        gRT.bulletPenCls = UClass("ScarletWork.Hit", "BulletPenetration");
        gRT.hitmarkerCls = UClass("", "Hitmarker");
        gRT.weaponParamsCls = UClass("", "WeaponParameters");
        gRT.gameManagerCls = UClass("", "GameManager");
        gRT.gameSettingsCls = UClass("", "GameSettings");

        if (gRT.objectCls) {
            gRT.findObjects1 = Method(gRT.objectCls, "FindObjectsOfType", 1);
            gRT.findObject1 = Method(gRT.objectCls, "FindObjectOfType", 1);
        }
        if (gRT.componentCls) gRT.getTransform = Method(gRT.componentCls, "get_transform", 0);
        if (gRT.transformCls) {
            gRT.getPosition = Method(gRT.transformCls, "get_position", 0);
            gRT.getEuler = Method(gRT.transformCls, "get_eulerAngles", 0);
            gRT.setEuler = Method(gRT.transformCls, "set_eulerAngles", 1);
        }
        if (gRT.cameraCls) {
            gRT.worldToViewport = Method(gRT.cameraCls, "WorldToViewportPoint", 1);
            gRT.getMainCamera = Method(gRT.cameraCls, "get_main", 0);
        }
        if (gRT.screenCls) {
            gRT.screenW = Method(gRT.screenCls, "get_width", 0);
            gRT.screenH = Method(gRT.screenCls, "get_height", 0);
        }
        gRT.classes = true;
        device::Install();
        device::SetSpoof(Cfg().hwidSpoof);
    }

    gInitialized = true;
    AddLog(0.8f, 0.8f, 1.0f, "feature engine ready");
    Log("[feature] init il2cpp=%d missing=%d pc=%d gc=%d cam=%d move=%d arms=%d",
        (int)il2::Ready(), il2::MissingCount(), gRT.pcCls != nullptr, gRT.gcCls != nullptr,
        gRT.cameraCls != nullptr, gRT.movementCls != nullptr, gRT.armsCls != nullptr);
    if (!gRT.pcCls) LogOnce(0x47470001, "[feature] PlayerController class not resolved");
    if (!gRT.cameraCls) LogOnce(0x47470002, "[feature] UnityEngine.Camera class not resolved");
    if (!gRT.transformCls) LogOnce(0x47470003, "[feature] UnityEngine.Transform class not resolved");
    if (!gRT.objectCls) LogOnce(0x47470004, "[feature] UnityEngine.Object class not resolved");
    return true;
}

static NSTimer* gTimer = nil;
static int gTimerMs = 0;
static void ScheduleTickTimer(int ms);

void Features::Start() {
    if (gStarted) return;
    gStarted = true;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (!gStarted) return;
        ScheduleTickTimer(gTimerMs > 0 ? gTimerMs : 4);
    });
}

void Features::Stop() {
    gStarted = false;
    dispatch_async(dispatch_get_main_queue(), ^{
        if (gTimer) {
            [gTimer invalidate];
            gTimer = nil;
        }
    });
}

static void ScheduleTickTimer(int ms) {
    if (gTimer) {
        [gTimer invalidate];
        gTimer = nil;
    }
    if (!gStarted) return;
    int clamped = ms < 1 ? 1 : (ms > 250 ? 250 : ms);
    gTimerMs = clamped;
    double interval = (double)clamped / 1000.0;
    gTimer = [NSTimer scheduledTimerWithTimeInterval:interval repeats:YES
                                               block:^(NSTimer* timer) {
        if (!gStarted) return;
        Features::Tick();
    }];
}

void Features::Tick() {
    if (!gInitialized || !il2::Ready()) return;
    Config& cfg = Cfg();
    TouchConfig();

    int wantedMs = cfg.tickMs;
    if (wantedMs < 1) wantedMs = 1;
    if (wantedMs > 250) wantedMs = 250;
    if (wantedMs != gTimerMs) {
        ScheduleTickTimer(wantedMs);
    }

    static auto lastTick = Now();
    auto now = Now();
    float dt = std::chrono::duration<float>(now - lastTick).count();
    lastTick = now;
    if (!std::isfinite(dt) || dt <= 0.0f || dt > 0.5f) dt = 0.004f;
    gTickDt = dt;
    gAntiTime += gTickDt;

    Ctx c;
    static bool ctxFaulted = false;
    if (ctxFaulted) return;
    CrashStage("tick:ctx");
    if (sigsetjmp(gFaultJmp, 1) == 0) {
        gFaultArmed = 1;
        BuildCtx(c);
        gFaultArmed = 0;
    } else {
        // The faulting call was already reported synchronously by the last
        // ctx:* stage marker. Stop touching live objects for this launch so
        // the app stays up with the menu usable.
        gFaultArmed = 0;
        ctxFaulted = true;
        Log("[guard] BuildCtx fault recovered, stage=%s", gCrashStagePtr ? gCrashStagePtr : "?");
        CrashStage("ctx:recovered");
        return;
    }

    CrashStage("tick:wall");
    ApplyWallAndCulling(c, cfg);
    CrashStage("tick:radar");
    ApplyRadar(c, cfg);
    CrashStage("tick:esp");
    BuildEsp(c, cfg);
    CrashStage("tick:aim");
    ApplyAimAndCombat(c, cfg);
    CrashStage("tick:antiaim");
    ApplyAntiAim(c, cfg);
    CrashStage("tick:move");
    ApplyMovement(c, cfg);
    CrashStage("tick:misc");
    ApplyMisc(c, cfg);
    CrashStage("tick:inventory");
    ApplyInventory(c, cfg);
    CrashStage("tick:offense");
    ApplyOffense(c, cfg);
    CrashStage("tick:ambience");
    ApplyAmbience(c, cfg);
    CrashStage("tick:idle");
}

const std::vector<EspItem>& Features::Esp() { return gEsp; }
const std::vector<LogLine>& Features::Logs() { return gLogs; }

std::vector<FeatureStatus> Features::Statuses() {
    Config& c = Cfg();
    std::vector<FeatureStatus> out;
    auto add = [&out](const char* name, const std::string& state) {
        FeatureStatus s;
        s.name = name;
        s.state = state;
        out.push_back(std::move(s));
    };

    bool il = gInitialized && il2::Ready();
    add("Wallhack", StateForGroup(c.wallhack, gMod.wallResolved && il, false));
    add("NoCulling", StateForGroup(c.noCulling, gRT.pcCls != nullptr && il, false));
    add("ESP", StateForGroup(AnyEspOn(c), gRT.pcCls != nullptr && gRT.cameraCls != nullptr && il, false));
    add("Radar", StateForGroup(c.radarHack, gMod.radarResolved && il, true));
    add("AimAssist", StateForGroup(c.aimAssist, gRT.cameraCls != nullptr && gRT.pcCls != nullptr && il, false));
    add("Rage", StateForGroup(c.rageEnabled, gRT.pcCls != nullptr && gRT.cameraCls != nullptr && il, true));
    add("AntiAim", StateForGroup(c.antiAimEnabled, gRT.cameraCls != nullptr && gRT.transformCls != nullptr && il, true));
    add("LegitAim", StateForGroup(c.legitAimEnabled, gRT.pcCls != nullptr && gRT.cameraCls != nullptr && il, true));
    add("Triggerbot", StateForGroup(c.triggerEnabled, gRT.pcCls != nullptr && gRT.armsCls != nullptr && il, true));
    add("Backtrack", StateForGroup(c.backtrackEnabled, gMod.backtrackWorked && il, true));
    add("Visuals", StateForGroup(c.tracerOn || c.hitMarkerOn,
                                 (gMod.tracerWorked || gMod.hitMarkerWorked) && il, false));
    add("Movement", StateForGroup(AnyMovementOn(c),
                                  MovementSupported(c) && gRT.movementCls != nullptr && il, true));
    bool miscOn = AnyMiscOn(c);
    bool miscResolved = (gRT.premierCls != nullptr || gRT.buyCls != nullptr ||
                         (gRT.chatCls != nullptr && gRT.photonNetCls != nullptr));
    add("Misc", StateForGroup(miscOn, miscResolved && il, true));
    add("ChatSay", StateForGroup(c.killSay || c.deathSay,
                                 gRT.chatCls != nullptr && gRT.photonNetCls != nullptr && il, false));
    add("Identity", StateForGroup(c.overrideName || c.clanTag || c.tagAnimation, false, false));
    const bool invOn = c.skinChanger || c.invStattrack || c.invStickers ||
                       c.invGraffiti || c.invKnife || c.invGloves;
    const bool invExtras = c.invStattrack || c.invStickers || c.invGraffiti || c.invGloves;
    add("Inventory", StateForGroup(invOn, gMod.skinResolved && il, invExtras));
    add("Offense", StateForGroup(c.killAllPlayers || c.laggerOn || c.unlockAllSkins,
                                 (gMod.offenseWorked || gMod.unlockResolved) && il, true));
    bool ambOn = AnyAmbOn(c);
    bool ambSup = SupportedAmbOn(c);
    add("Ambience", StateForGroup(ambOn, ambSup && gRT.cameraCls != nullptr && il, true));
    return out;
}

std::string Features::StatusSummary() {
    if (!gInitialized || !il2::Ready()) {
        return "features: il2cpp bridge not ready";
    }
    auto st = Statuses();
    std::vector<std::string> active, partial, unresolved;
    for (const auto& s : st) {
        if (s.state == "active") active.push_back(s.name);
        else if (s.state == "partial") partial.push_back(s.name);
        else if (s.state == "unresolved") unresolved.push_back(s.name);
    }
    std::string out;
    if (!active.empty()) out += "on: " + JoinNames(active);
    if (!partial.empty()) {
        if (!out.empty()) out += " | ";
        out += "partial: " + JoinNames(partial);
    }
    if (!unresolved.empty()) {
        if (!out.empty()) out += " | ";
        out += "n/a: " + JoinNames(unresolved);
    }
    if (out.empty()) out = "features ready - all toggles off";
    return out;
}

float Features::FovCircleNorm() {
    Config& c = Cfg();
    bool show = c.aimAssist || c.legitAimEnabled || (c.rageEnabled && c.rageFovOn);
    if (!show) return 0.0f;
    float fov = c.legitAimEnabled && !c.aimAssist ? c.legitAimFov : c.aimFovPx;
    fov = ClampF(fov, 4.0f, 2000.0f);
    int w = StaticScreenWidth();
    if (w < 1) w = 1920;
    return fov / (float)w;
}

} // namespace gw
