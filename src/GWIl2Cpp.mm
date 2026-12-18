// GWIl2Cpp.mm - dynamic bridge to the IL2CPP API exported by UnityFramework.
//
// Every symbol is resolved with dlsym() at runtime. No Unity code is patched
// and no build-specific RVAs are required: classes, methods and fields are
// looked up by name through the exported il2cpp_* API.

#include "GWIl2Cpp.hpp"
#include "GWRuntime.hpp"

#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <pthread.h>

#include <mutex>
#include <string>
#include <unordered_map>
#include <vector>

namespace gw {
namespace il2 {

// ---- function table ------------------------------------------------------
namespace {

struct Api {
    void* (*domain_get)();
    void* (*domain_assembly_open)(void*, const char*);
    void* (*assembly_get_image)(void*);
    const void* const* (*domain_get_assemblies)(void*, size_t*);
    void* (*class_from_name)(void*, const char*, const char*);
    void* (*class_get_method_from_name)(void*, const char*, int);
    void* (*class_get_methods)(void*, void**);
    void* (*class_get_parent)(void*);
    void* (*class_get_field_from_name)(void*, const char*);
    void* (*class_get_fields)(void*, void**);
    void  (*field_get_value)(void*, void*, void*);
    void  (*field_set_value)(void*, void*, void*);
    void  (*field_static_get_value)(void*, void*);
    void  (*field_static_set_value)(void*, void*);
    void* (*field_get_type)(void*);
    const char* (*field_get_name)(void*);
    int   (*field_get_flags)(void*);
    int   (*type_get_type)(void*);
    void* (*runtime_invoke)(void*, void*, void**, void**);
    void* (*object_new)(void*);
    void* (*object_unbox)(void*);
    void* (*string_new)(const char*);
    void* (*string_new_len)(const char*, uint32_t);
    int32_t (*string_length)(void*);
    uint16_t* (*string_chars)(void*);
    void* (*array_new)(void*, uintptr_t);
    void* (*array_new_specific)(void*, uintptr_t);
    void* (*array_class_get)(void*, uint32_t);
    uint32_t (*array_length)(void*);
    void* (*array_new_full)(void*, uintptr_t*, uintptr_t*);
    uint32_t (*gchandle_new)(void*, bool);
    void* (*gchandle_get_target)(uint32_t);
    void  (*gchandle_free)(uint32_t);
    void* (*thread_attach)(void*);
    void* (*thread_current)();
    void* (*object_get_class)(void*);
    uint32_t (*class_value_size)(void*, uint32_t*);
    void* (*class_get_element_class)(void*);
    void* (*class_get_type)(void*);
    void* (*type_get_object)(void*);
    const char* (*method_get_name)(void*);
    int   (*method_get_param_count)(void*);
    void* (*method_get_return_type)(void*);
    void* (*method_get_param)(void*, uint32_t);
    const char* (*class_get_name)(void*);
    const char* (*class_get_namespace)(void*);
    const char* (*image_get_name)(void*);
    uint32_t (*class_get_rank)(void*);
    void  (*runtime_class_init)(void*);
    void* (*class_from_il2cpp_type)(void*);
    void* (*class_enum_basetype)(void*);
    int   (*class_is_enum)(void*);
    char* (*format_exception)(void*, char*, int);
    void  (*free_mem)(void*);
};

Api gA;
bool gInitTried = false;
bool gReady = false;
int gMissing = 0;
void* gDomain = nullptr;
void* gThread = nullptr;
std::mutex gMutex;
std::unordered_map<std::string, void*> gImages;
std::unordered_map<std::string, void*> gClasses;
std::unordered_map<std::string, void*> gMethods;
std::unordered_map<std::string, void*> gFields;

template <typename T>
void Bind(T& fn, const char* name, bool required, void* handle) {
    fn = nullptr;
    const char* plain = name;
    std::string under = std::string("_") + name;
    if (handle) {
        fn = reinterpret_cast<T>(dlsym(handle, plain));
        if (!fn) fn = reinterpret_cast<T>(dlsym(handle, under.c_str()));
    }
    if (!fn) fn = reinterpret_cast<T>(dlsym(RTLD_DEFAULT, plain));
    if (!fn) fn = reinterpret_cast<T>(dlsym(RTLD_DEFAULT, under.c_str()));
    if (!fn && required) ++gMissing;
}

void* FindUnityHandle() {
    for (uint32_t i = 0; i < _dyld_image_count(); ++i) {
        const char* name = _dyld_get_image_name(i);
        if (!name) continue;
        if (!strstr(name, "UnityFramework")) continue;
        void* h = dlopen(name, RTLD_NOW | RTLD_NOLOAD);
        if (h) return h;
    }
    return nullptr;
}

bool LoadApi() {
    void* h = FindUnityHandle();
    Bind(gA.domain_get, "il2cpp_domain_get", true, h);
    Bind(gA.domain_assembly_open, "il2cpp_domain_assembly_open", true, h);
    Bind(gA.assembly_get_image, "il2cpp_assembly_get_image", true, h);
    Bind(gA.domain_get_assemblies, "il2cpp_domain_get_assemblies", false, h);
    Bind(gA.class_from_name, "il2cpp_class_from_name", true, h);
    Bind(gA.class_get_method_from_name, "il2cpp_class_get_method_from_name", true, h);
    Bind(gA.class_get_methods, "il2cpp_class_get_methods", true, h);
    Bind(gA.class_get_parent, "il2cpp_class_get_parent", true, h);
    Bind(gA.class_get_field_from_name, "il2cpp_class_get_field_from_name", true, h);
    Bind(gA.class_get_fields, "il2cpp_class_get_fields", false, h);
    Bind(gA.field_get_value, "il2cpp_field_get_value", true, h);
    Bind(gA.field_set_value, "il2cpp_field_set_value", true, h);
    Bind(gA.field_static_get_value, "il2cpp_field_static_get_value", true, h);
    Bind(gA.field_static_set_value, "il2cpp_field_static_set_value", true, h);
    Bind(gA.field_get_type, "il2cpp_field_get_type", true, h);
    Bind(gA.field_get_name, "il2cpp_field_get_name", false, h);
    Bind(gA.field_get_flags, "il2cpp_field_get_flags", true, h);
    Bind(gA.type_get_type, "il2cpp_type_get_type", true, h);
    Bind(gA.runtime_invoke, "il2cpp_runtime_invoke", true, h);
    Bind(gA.object_new, "il2cpp_object_new", true, h);
    Bind(gA.object_unbox, "il2cpp_object_unbox", true, h);
    Bind(gA.string_new, "il2cpp_string_new", true, h);
    Bind(gA.string_new_len, "il2cpp_string_new_len", false, h);
    Bind(gA.string_length, "il2cpp_string_length", false, h);
    Bind(gA.string_chars, "il2cpp_string_chars", false, h);
    Bind(gA.array_new, "il2cpp_array_new", false, h);
    Bind(gA.array_new_specific, "il2cpp_array_new_specific", false, h);
    Bind(gA.array_class_get, "il2cpp_array_class_get", false, h);
    Bind(gA.array_length, "il2cpp_array_length", true, h);
    Bind(gA.array_new_full, "il2cpp_array_new_full", false, h);
    Bind(gA.gchandle_new, "il2cpp_gchandle_new", true, h);
    Bind(gA.gchandle_get_target, "il2cpp_gchandle_get_target", true, h);
    Bind(gA.gchandle_free, "il2cpp_gchandle_free", true, h);
    Bind(gA.thread_attach, "il2cpp_thread_attach", true, h);
    Bind(gA.thread_current, "il2cpp_thread_current", false, h);
    Bind(gA.object_get_class, "il2cpp_object_get_class", true, h);
    Bind(gA.class_value_size, "il2cpp_class_value_size", true, h);
    Bind(gA.class_get_element_class, "il2cpp_class_get_element_class", false, h);
    Bind(gA.class_get_type, "il2cpp_class_get_type", true, h);
    Bind(gA.type_get_object, "il2cpp_type_get_object", true, h);
    Bind(gA.method_get_name, "il2cpp_method_get_name", true, h);
    Bind(gA.method_get_param_count, "il2cpp_method_get_param_count", true, h);
    Bind(gA.method_get_return_type, "il2cpp_method_get_return_type", true, h);
    Bind(gA.method_get_param, "il2cpp_method_get_param", true, h);
    Bind(gA.class_get_name, "il2cpp_class_get_name", true, h);
    Bind(gA.class_get_namespace, "il2cpp_class_get_namespace", true, h);
    Bind(gA.image_get_name, "il2cpp_image_get_name", true, h);
    Bind(gA.class_get_rank, "il2cpp_class_get_rank", false, h);
    Bind(gA.runtime_class_init, "il2cpp_runtime_class_init", false, h);
    Bind(gA.class_from_il2cpp_type, "il2cpp_class_from_il2cpp_type", false, h);
    Bind(gA.class_enum_basetype, "il2cpp_class_enum_basetype", false, h);
    Bind(gA.class_is_enum, "il2cpp_class_is_enum", false, h);
    Bind(gA.format_exception, "il2cpp_format_exception", false, h);
    Bind(gA.free_mem, "il2cpp_free", false, h);
    if (gMissing > 0) {
        Log("[il2cpp] missing %d required exports", gMissing);
        return false;
    }
    return true;
}

void ReportException(void* method, void* exc) {
    char msg[256];
    msg[0] = 0;
    if (gA.format_exception && exc) {
        if (gA.format_exception(exc, msg, (int)sizeof(msg) - 1)) {
            msg[sizeof(msg) - 1] = 0;
        }
    }
    int key = (int)(reinterpret_cast<uintptr_t>(method) & 0x7fffffff);
    if (msg[0]) {
        void* n = gA.method_get_name ? nullptr : nullptr;
        (void)n;
        LogOnce(key, "[il2cpp] managed exception in %p: %s", method, msg);
    } else {
        LogOnce(key, "[il2cpp] managed exception in %p", method);
    }
}

std::string MakeKey(const char* a, const char* b, const char* c) {
    std::string k;
    k.reserve((a ? strlen(a) : 0) + (b ? strlen(b) : 0) + (c ? strlen(c) : 0) + 2);
    if (a) k += a;
    k += '|';
    if (b) k += b;
    k += '|';
    if (c) k += c;
    return k;
}

} // namespace

bool Init() {
    std::lock_guard<std::mutex> lock(gMutex);
    if (gInitTried) return gReady;
    gInitTried = true;
    if (!LoadApi()) return false;
    gDomain = gA.domain_get();
    if (!gDomain) {
        Log("[il2cpp] domain_get returned null");
        return false;
    }
    gThread = gA.thread_current ? gA.thread_current() : nullptr;
    if (!gThread) gThread = gA.thread_attach(gDomain);
    gReady = true;
    return true;
}

bool Ready() { return gReady; }
int MissingCount() { return gMissing; }

void* Image(const char* imageName) {
    if (!gReady || !imageName) return nullptr;
    std::string key = imageName;
    std::lock_guard<std::mutex> lock(gMutex);
    auto it = gImages.find(key);
    if (it != gImages.end()) return it->second;
    std::string asmName = imageName;
    const std::string suffix = ".dll";
    if (asmName.size() > suffix.size() &&
        asmName.compare(asmName.size() - suffix.size(), suffix.size(), suffix) == 0) {
        asmName.resize(asmName.size() - suffix.size());
    }
    void* assembly = gA.domain_assembly_open(gDomain, asmName.c_str());
    void* image = assembly ? gA.assembly_get_image(assembly) : nullptr;
    gImages[key] = image;
    return image;
}

void* Class(const char* imageName, const char* ns, const char* name) {
    if (!gReady || !name) return nullptr;
    const char* image = imageName ? imageName : "Assembly-CSharp.dll";
    const char* space = ns ? ns : "";
    std::string key = MakeKey(image, space, name);
    std::lock_guard<std::mutex> lock(gMutex);
    auto it = gClasses.find(key);
    if (it != gClasses.end()) return it->second;
    void* img = nullptr;
    {
        // Image() also locks gMutex; resolve without re-locking by inlining here.
        auto iit = gImages.find(image);
        if (iit != gImages.end()) img = iit->second;
        else {
            std::string asmName = image;
            const std::string suffix = ".dll";
            if (asmName.size() > suffix.size() &&
                asmName.compare(asmName.size() - suffix.size(), suffix.size(), suffix) == 0) {
                asmName.resize(asmName.size() - suffix.size());
            }
            void* assembly = gA.domain_assembly_open(gDomain, asmName.c_str());
            img = assembly ? gA.assembly_get_image(assembly) : nullptr;
            gImages[std::string(image)] = img;
        }
    }
    void* klass = img ? gA.class_from_name(img, space, name) : nullptr;
    // No eager il2cpp_runtime_class_init: looking a class up must not run its
    // static constructor. The runtime initialises classes lazily on first use.
    gClasses[key] = klass;
    return klass;
}

void* ClassNS(const char* imageName, const char* name,
              const char* const* namespaces, int namespaceCount) {
    if (!name) return nullptr;
    for (int i = 0; i < namespaceCount; ++i) {
        void* k = Class(imageName, namespaces && namespaces[i] ? namespaces[i] : "", name);
        if (k) return k;
    }
    return nullptr;
}

void* ClassAny(const char* ns, const char* name) {
    if (!gReady || !name) return nullptr;
    const char* space = ns ? ns : "";
    std::string key = std::string("any|") + space + "|" + name;
    std::lock_guard<std::mutex> lock(gMutex);
    auto it = gClasses.find(key);
    if (it != gClasses.end()) return it->second;
    void* result = nullptr;
    // Prefer well-known game images first so resolution order is stable.
    const char* preferred[] = { "Assembly-CSharp.dll", "mscorlib.dll" };
    for (const char* imgName : preferred) {
        void* img = nullptr;
        auto iit = gImages.find(imgName);
        if (iit != gImages.end()) img = iit->second;
        if (!img) {
            std::string asmName = imgName;
            const std::string suffix = ".dll";
            if (asmName.size() > suffix.size() &&
                asmName.compare(asmName.size() - suffix.size(), suffix.size(), suffix) == 0) {
                asmName.resize(asmName.size() - suffix.size());
            }
            void* assembly = gA.domain_assembly_open(gDomain, asmName.c_str());
            img = assembly ? gA.assembly_get_image(assembly) : nullptr;
            gImages[std::string(imgName)] = img;
        }
        if (img) {
            result = gA.class_from_name(img, space, name);
            if (result) break;
        }
    }
    if (!result && gA.domain_get_assemblies) {
        size_t count = 0;
        const void* const* assemblies = gA.domain_get_assemblies(gDomain, &count);
        for (size_t i = 0; assemblies && i < count && !result; ++i) {
            if (!assemblies[i]) continue;
            void* img = gA.assembly_get_image(const_cast<void*>(assemblies[i]));
            if (!img) continue;
            result = gA.class_from_name(img, space, name);
        }
    }
    gClasses[key] = result;
    return result;
}

void* KlassOf(void* object) {
    if (!gReady || !object || !gA.object_get_class) return nullptr;
    return gA.object_get_class(object);
}

const char* ClassName(void* klass) {
    if (!gReady || !klass) return "";
    const char* n = gA.class_get_name(klass);
    return n ? n : "";
}

void* ParentOf(void* klass) {
    if (!gReady || !klass) return nullptr;
    return gA.class_get_parent(klass);
}

void* FindMethod(void* klass, const char* name, int argc) {
    if (!gReady || !klass || !name) return nullptr;
    std::string key = MakeKey(name, "", "");
    // Include class and argc in the cache key.
    key = std::to_string((uintptr_t)klass) + "|" + key + "|" + std::to_string(argc);
    {
        std::lock_guard<std::mutex> lock(gMutex);
        auto it = gMethods.find(key);
        if (it != gMethods.end()) return it->second;
    }
    void* result = nullptr;
    for (void* k = klass; k && !result; k = gA.class_get_parent(k)) {
        if (argc >= 0) {
            result = gA.class_get_method_from_name(k, name, argc);
            if (result) break;
        }
        void* iter = nullptr;
        while (void* m = gA.class_get_methods(k, &iter)) {
            const char* mn = gA.method_get_name(m);
            if (!mn || strcmp(mn, name) != 0) continue;
            int pc = gA.method_get_param_count(m);
            if (argc < 0 || pc == argc) {
                result = m;
                break;
            }
        }
    }
    std::lock_guard<std::mutex> lock(gMutex);
    gMethods[key] = result;
    return result;
}

void* FindMethodAny(void* klass, const char* name, int* outArgc) {
    void* result = nullptr;
    int foundArgc = -1;
    if (!gReady || !klass || !name) {
        if (outArgc) *outArgc = -1;
        return nullptr;
    }
    for (void* k = klass; k && !result; k = gA.class_get_parent(k)) {
        void* iter = nullptr;
        while (void* m = gA.class_get_methods(k, &iter)) {
            const char* mn = gA.method_get_name(m);
            if (!mn || strcmp(mn, name) != 0) continue;
            result = m;
            foundArgc = gA.method_get_param_count(m);
            break;
        }
    }
    if (outArgc) *outArgc = foundArgc;
    return result;
}

void* FindField(void* klass, const char* name) {
    if (!gReady || !klass || !name) return nullptr;
    std::string key = std::to_string((uintptr_t)klass) + "|" + name;
    {
        std::lock_guard<std::mutex> lock(gMutex);
        auto it = gFields.find(key);
        if (it != gFields.end()) return it->second;
    }
    void* result = nullptr;
    for (void* k = klass; k && !result; k = gA.class_get_parent(k)) {
        result = gA.class_get_field_from_name(k, name);
    }
    if (!result && gA.class_get_fields && gA.field_get_name) {
        // Fallback linear scan (covers names the quick lookup rejected).
        for (void* k = klass; k && !result; k = gA.class_get_parent(k)) {
            void* iter = nullptr;
            while (void* f = gA.class_get_fields(k, &iter)) {
                const char* fn = gA.field_get_name(f);
                if (fn && strcmp(fn, name) == 0) {
                    result = f;
                    break;
                }
            }
        }
    }
    std::lock_guard<std::mutex> lock(gMutex);
    gFields[key] = result;
    return result;
}

void* InvokeRaw(void* method, void* self, void** params, bool* ok) {
    if (ok) *ok = false;
    if (!gReady || !method) return nullptr;
    void* exc = nullptr;
    void* ret = gA.runtime_invoke(method, self, params, &exc);
    if (exc) {
        ReportException(method, exc);
        return nullptr;
    }
    if (ok) *ok = true;
    return ret;
}

bool InvokeBool(void* method, void* self, void** params, bool* ok) {
    bool localOk = false;
    void* ret = InvokeRaw(method, self, params, &localOk);
    if (ok) *ok = localOk;
    if (!localOk || !ret) return false;
    void* p = gA.object_unbox(ret);
    return p ? *reinterpret_cast<uint8_t*>(p) != 0 : false;
}

int InvokeInt(void* method, void* self, void** params, bool* ok) {
    bool localOk = false;
    void* ret = InvokeRaw(method, self, params, &localOk);
    if (ok) *ok = localOk;
    if (!localOk || !ret) return 0;
    void* p = gA.object_unbox(ret);
    return p ? *reinterpret_cast<int32_t*>(p) : 0;
}

float InvokeFloat(void* method, void* self, void** params, bool* ok) {
    bool localOk = false;
    void* ret = InvokeRaw(method, self, params, &localOk);
    if (ok) *ok = localOk;
    if (!localOk || !ret) return 0.0f;
    void* p = gA.object_unbox(ret);
    return p ? *reinterpret_cast<float*>(p) : 0.0f;
}

void* InvokeObj(void* method, void* self, void** params, bool* ok) {
    bool localOk = false;
    void* ret = InvokeRaw(method, self, params, &localOk);
    if (ok) *ok = localOk;
    if (!localOk) return nullptr;
    return ret;
}

bool InvokeValue(void* method, void* self, void** params, void* out, size_t size, bool* ok) {
    if (ok) *ok = false;
    if (!out || size == 0) return false;
    bool localOk = false;
    void* ret = InvokeRaw(method, self, params, &localOk);
    if (ok) *ok = localOk;
    if (!localOk || !ret) return false;
    void* p = gA.object_unbox(ret);
    if (!p) return false;
    memcpy(out, p, size);
    return true;
}

bool InvokeNumber(void* method, void* self, void** params, double& out) {
    out = 0.0;
    if (!gReady || !method) return false;
    void* retType = gA.method_get_return_type ? gA.method_get_return_type(method) : nullptr;
    int t = retType ? gA.type_get_type(retType) : 0;
    // Value-type returns are boxed; enums need their underlying primitives.
    if (t == 0x11 && retType && gA.class_from_il2cpp_type && gA.class_enum_basetype) {
        void* klass = gA.class_from_il2cpp_type(retType);
        void* baseType = klass ? gA.class_enum_basetype(klass) : nullptr;
        if (baseType) t = gA.type_get_type(baseType);
    }
    bool ok = false;
    void* ret = InvokeRaw(method, self, params, &ok);
    if (!ok || !ret) return false;
    void* p = gA.object_unbox(ret);
    if (!p) return false;
    switch (t) {
        case 0x0c: out = *reinterpret_cast<float*>(p); return true;   // R4
        case 0x0d: out = *reinterpret_cast<double*>(p); return true;  // R8
        case 0x0a: out = (double)*reinterpret_cast<int64_t*>(p); return true;
        case 0x0b: out = (double)*reinterpret_cast<uint64_t*>(p); return true;
        case 0x08: out = (double)*reinterpret_cast<int32_t*>(p); return true;
        case 0x09: out = (double)*reinterpret_cast<uint32_t*>(p); return true;
        case 0x06: out = (double)*reinterpret_cast<int16_t*>(p); return true;
        case 0x07: out = (double)*reinterpret_cast<uint16_t*>(p); return true;
        case 0x02: case 0x03: case 0x04: case 0x05:
            out = (double)*reinterpret_cast<uint8_t*>(p); return true;
        case 0x11: {
            // Unknown value type: assume 32-bit enum/scalar if size matches.
            void* klass = gA.class_from_il2cpp_type ? gA.class_from_il2cpp_type(retType) : nullptr;
            uint32_t align = 0;
            uint32_t sz = klass && gA.class_value_size ? gA.class_value_size(klass, &align) : 4;
            if (sz == 1) out = (double)*reinterpret_cast<uint8_t*>(p);
            else if (sz == 2) out = (double)*reinterpret_cast<int16_t*>(p);
            else if (sz == 8) out = (double)*reinterpret_cast<int64_t*>(p);
            else out = (double)*reinterpret_cast<int32_t*>(p);
            return true;
        }
        case 0x18: out = (double)*reinterpret_cast<intptr_t*>(p); return true;
        case 0x19: out = (double)*reinterpret_cast<uintptr_t*>(p); return true;
        default: return false;
    }
}

void* Call(void* object, const char* name, int argc, void** params, bool* ok) {
    if (ok) *ok = false;
    if (!object || !name) return nullptr;
    void* m = FindMethod(KlassOf(object), name, argc);
    if (!m) return nullptr;
    return InvokeRaw(m, object, params, ok);
}

bool CallBool(void* object, const char* name, bool* ok) {
    if (ok) *ok = false;
    if (!object || !name) return false;
    void* m = FindMethod(KlassOf(object), name, 0);
    if (!m) return false;
    return InvokeBool(m, object, nullptr, ok);
}

int CallInt(void* object, const char* name, bool* ok) {
    if (ok) *ok = false;
    if (!object || !name) return 0;
    void* m = FindMethod(KlassOf(object), name, 0);
    if (!m) return 0;
    return InvokeInt(m, object, nullptr, ok);
}

bool CallNumber(void* object, const char* name, double& out) {
    out = 0.0;
    if (!object || !name) return false;
    void* m = FindMethod(KlassOf(object), name, 0);
    if (!m) return false;
    return InvokeNumber(m, object, nullptr, out);
}

void* CallObj(void* object, const char* name, int argc, void** params, bool* ok) {
    if (ok) *ok = false;
    if (!object || !name) return nullptr;
    void* m = FindMethod(KlassOf(object), name, argc);
    if (!m) return nullptr;
    return InvokeObj(m, object, params, ok);
}

Vector3 InvokeVector3(void* method, void* self, void** params, bool* ok) {
    Vector3 v{0, 0, 0};
    if (!InvokeValue(method, self, params, &v, sizeof(v), ok)) return Vector3{0, 0, 0};
    return v;
}

Vector3 CallVector3(void* object, const char* name, bool* ok) {
    Vector3 v{0, 0, 0};
    if (ok) *ok = false;
    if (!object || !name) return v;
    void* m = FindMethod(KlassOf(object), name, -1);
    if (!m) return v;
    return InvokeVector3(m, object, nullptr, ok);
}

void* NewObject(void* klass) {
    if (!gReady || !klass) return nullptr;
    if (gA.runtime_class_init) gA.runtime_class_init(klass);
    return gA.object_new(klass);
}

void* NewString(const char* utf8) {
    if (!gReady || !gA.string_new) return nullptr;
    return gA.string_new(utf8 ? utf8 : "");
}

bool StringToUtf8(void* il2string, char* out, size_t cap) {
    if (!out || cap == 0) return false;
    out[0] = 0;
    if (!il2string || !gReady) return false;
    int32_t len = 0;
    uint16_t* chars = nullptr;
    if (gA.string_length && gA.string_chars) {
        len = gA.string_length(il2string);
        chars = gA.string_chars(il2string);
    } else {
        // Il2CppString layout on 64-bit: klass+monitor (0x0..0xF), length
        // (int32 at +0x10), UTF-16 chars at +0x14.
        len = *reinterpret_cast<int32_t*>(reinterpret_cast<char*>(il2string) + 0x10);
        chars = reinterpret_cast<uint16_t*>(reinterpret_cast<char*>(il2string) + 0x14);
    }
    if (!chars || len < 0) return false;
    size_t o = 0;
    for (int32_t i = 0; i < len && o + 4 < cap; ++i) {
        uint32_t c = chars[i];
        if (c >= 0xD800 && c <= 0xDBFF && i + 1 < len) {
            uint32_t lo = chars[i + 1];
            if (lo >= 0xDC00 && lo <= 0xDFFF) {
                c = 0x10000 + ((c - 0xD800) << 10) + (lo - 0xDC00);
                ++i;
            }
        }
        if (c < 0x80) {
            out[o++] = (char)c;
        } else if (c < 0x800) {
            out[o++] = (char)(0xC0 | (c >> 6));
            out[o++] = (char)(0x80 | (c & 0x3F));
        } else if (c < 0x10000) {
            out[o++] = (char)(0xE0 | (c >> 12));
            out[o++] = (char)(0x80 | ((c >> 6) & 0x3F));
            out[o++] = (char)(0x80 | (c & 0x3F));
        } else {
            out[o++] = (char)(0xF0 | (c >> 18));
            out[o++] = (char)(0x80 | ((c >> 12) & 0x3F));
            out[o++] = (char)(0x80 | ((c >> 6) & 0x3F));
            out[o++] = (char)(0x80 | (c & 0x3F));
        }
    }
    out[o] = 0;
    return true;
}

void* NewArray(void* elementKlass, size_t len) {
    if (!gReady || !elementKlass) return nullptr;
    if (gA.array_new) return gA.array_new(elementKlass, (uintptr_t)len);
    if (gA.array_class_get && gA.array_new_specific) {
        void* arrKlass = gA.array_class_get(elementKlass, 1);
        return arrKlass ? gA.array_new_specific(arrKlass, (uintptr_t)len) : nullptr;
    }
    return nullptr;
}

uint32_t ArrayLength(void* array) {
    if (!gReady || !array) return 0;
    if (gA.array_length) return gA.array_length(array);
    return 0;
}

void* ArrayElements(void* array) {
    if (!array) return nullptr;
    // Il2CppArray: object header (0x10), bounds (0x8), max_length (0x8).
    return reinterpret_cast<char*>(array) + 0x20;
}

uint32_t ValueSize(void* klass) {
    if (!gReady || !klass || !gA.class_value_size) return 0;
    uint32_t align = 0;
    return gA.class_value_size(klass, &align);
}

void* TypeObjectFor(void* klass) {
    if (!gReady || !klass) return nullptr;
    void* t = gA.class_get_type(klass);
    return t ? gA.type_get_object(t) : nullptr;
}

void FieldGetValueRaw(void* field, void* object, void* out) {
    if (!gReady || !field || !out) return;
    gA.field_get_value(field, object, out);
}

bool SetField(void* object, const char* name, const void* value) {
    if (!object || !name || !value) return false;
    void* f = FindField(KlassOf(object), name);
    if (!f) return false;
    gA.field_set_value(f, object, const_cast<void*>(value));
    return true;
}

bool GetStaticField(void* klass, const char* name, void* out) {
    if (!klass || !name || !out) return false;
    void* f = FindField(klass, name);
    if (!f) return false;
    size_t sz = sizeof(void*);
    int t = FieldTypeEnum(f);
    switch (t) {
        case 0x02: case 0x03: case 0x04: case 0x05: sz = 1; break;
        case 0x06: case 0x07: sz = 2; break;
        case 0x08: case 0x09: case 0x0c: sz = 4; break;
        case 0x0a: case 0x0b: case 0x0d: sz = 8; break;
        case 0x11: {
            void* ty = gA.field_get_type ? gA.field_get_type(f) : nullptr;
            void* cl = (ty && gA.class_from_il2cpp_type) ? gA.class_from_il2cpp_type(ty) : nullptr;
            uint32_t align = 0;
            uint32_t vs = (cl && gA.class_value_size) ? gA.class_value_size(cl, &align) : 0;
            if (vs > 0 && vs <= 64) sz = vs;
            break;
        }
        default: sz = sizeof(void*); break;
    }
    if (sz > 64) sz = 64;
    memset(out, 0, sz);
    gA.field_static_get_value(f, out);
    return true;
}

bool SetStaticField(void* klass, const char* name, const void* value) {
    if (!klass || !name || !value) return false;
    void* f = FindField(klass, name);
    if (!f) return false;
    gA.field_static_set_value(f, const_cast<void*>(value));
    return true;
}

uint32_t Root(void* object) {
    if (!gReady || !object) return 0;
    return gA.gchandle_new(object, false);
}

void* Rooted(uint32_t handle) {
    if (!gReady || !handle) return nullptr;
    return gA.gchandle_get_target(handle);
}

void Unroot(uint32_t handle) {
    if (!gReady || !handle) return;
    gA.gchandle_free(handle);
}

int FieldTypeEnum(void* field) {
    if (!gReady || !field) return 0;
    void* t = gA.field_get_type(field);
    return t ? gA.type_get_type(t) : 0;
}

int FieldFlags(void* field) {
    if (!gReady || !field) return 0;
    return gA.field_get_flags(field);
}

} // namespace il2
} // namespace gw
