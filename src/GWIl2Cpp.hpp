// GWIl2Cpp.hpp - dynamic bridge to the IL2CPP runtime exported by
// UnityFramework. CounterFlame's UnityFramework exports the il2cpp_* API, so
// classes, methods and fields can be resolved by name on the live process
// without patching Unity code or needing hard-coded RVAs.

#pragma once

#include <cstddef>
#include <cstdint>
#include <cstring>

namespace gw {
namespace il2 {

struct Vector3 { float x, y, z; };
struct Vector2 { float x, y; };
struct Quaternion { float x, y, z, w; };
struct Color { float r, g, b, a; };

bool Init();
bool Ready();
int  MissingCount();

// ---- images / classes ----------------------------------------------------
void* Image(const char* imageName);
void* Class(const char* imageName, const char* ns, const char* name);
void* ClassNS(const char* imageName, const char* name,
              const char* const* namespaces, int namespaceCount);
// Searches every loaded assembly image for the class (robust when the
// assembly name of an engine type differs between Unity versions).
void* ClassAny(const char* ns, const char* name);
void* KlassOf(void* object);
const char* ClassName(void* klass);
void* ParentOf(void* klass);

// ---- members -------------------------------------------------------------
void* FindMethod(void* klass, const char* name, int argc);
void* FindMethodAny(void* klass, const char* name, int* outArgc = nullptr);
void* FindField(void* klass, const char* name);

// ---- invocation ----------------------------------------------------------
void* InvokeRaw(void* method, void* self, void** params, bool* ok = nullptr);
bool  InvokeBool(void* method, void* self, void** params = nullptr, bool* ok = nullptr);
int   InvokeInt(void* method, void* self, void** params = nullptr, bool* ok = nullptr);
float InvokeFloat(void* method, void* self, void** params = nullptr, bool* ok = nullptr);
void* InvokeObj(void* method, void* self, void** params = nullptr, bool* ok = nullptr);
bool  InvokeNumber(void* method, void* self, void** params, double& out);
bool  InvokeValue(void* method, void* self, void** params, void* out, size_t size,
                  bool* ok = nullptr);

void* Call(void* object, const char* name, int argc, void** params = nullptr,
           bool* ok = nullptr);
bool  CallBool(void* object, const char* name, bool* ok = nullptr);
int   CallInt(void* object, const char* name, bool* ok = nullptr);
bool  CallNumber(void* object, const char* name, double& out);
void* CallObj(void* object, const char* name, int argc = 0, void** params = nullptr,
              bool* ok = nullptr);

Vector3 InvokeVector3(void* method, void* self, void** params = nullptr, bool* ok = nullptr);
Vector3 CallVector3(void* object, const char* name, bool* ok = nullptr);

// ---- allocation / strings / arrays --------------------------------------
void* NewObject(void* klass);
void* NewString(const char* utf8);
bool  StringToUtf8(void* il2string, char* out, size_t cap);
void* NewArray(void* elementKlass, size_t len);
uint32_t ArrayLength(void* array);
void* ArrayElements(void* array);
uint32_t ValueSize(void* klass);
void* TypeObjectFor(void* klass);

// ---- fields --------------------------------------------------------------
void  FieldGetValueRaw(void* field, void* object, void* out);
bool  SetField(void* object, const char* name, const void* value);
bool  GetStaticField(void* klass, const char* name, void* out);
bool  SetStaticField(void* klass, const char* name, const void* value);

template <typename T>
inline bool GetField(void* object, const char* name, T& out) {
    if (!object) return false;
    void* f = FindField(KlassOf(object), name);
    if (!f) return false;
    std::memset(&out, 0, sizeof(T));
    FieldGetValueRaw(f, object, &out);
    return true;
}

// ---- GC roots for managed objects cached between ticks -------------------
uint32_t Root(void* object);
void*    Rooted(uint32_t handle);
void     Unroot(uint32_t handle);

// Field type classification helpers (Il2CppTypeEnum values).
int FieldTypeEnum(void* field);
int FieldFlags(void* field);

} // namespace il2
} // namespace gw
