#include "QishuiNativeBridge.h"

#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <mutex>

namespace {

typedef char* (*HttpCbFn)(const char* url, const char* headers);
typedef char* (*WsCbFn)(const char* url);
typedef void  (*FreeCbFn)(void* ptr);

std::mutex g_mutex;
bool g_initialized = false;
void* g_dylib_handle = nullptr;
HttpCbFn g_http_cb = nullptr;
WsCbFn   g_ws_cb   = nullptr;
FreeCbFn g_free_cb = nullptr;

void OnSetHttpCallback(HttpCbFn fn) { g_http_cb = fn; }
void OnSetWSCallback(WsCbFn fn)     { g_ws_cb = fn; }
void OnSetFreeCallback(FreeCbFn fn) { g_free_cb = fn; }

constexpr const char* kQishuiAppID = "386088";
constexpr const char* kQishuiLicense =
    "WJVHlKXeEf6NN7DikUZdPbauNQ5Zsl5upJ80r5CvhDyFz1rK13+paw7Ljld/fpuzpCsZKaLQWgxUnuzpDQANnykWhz9DYHp"
    "9N34Y9YnIbCvvR9qblHqJhVw8k5Va/ClEywHCmvPzdNcnwM/dDZegyADBVK9XXiL6zEf0DTkiiokegkXNCMfLy81wXsSr7O"
    "PnM4ZI/Eq9OHpOX5k9ZUWNOBdA7QWT+pRP5FNcs0qlsT6Biw1FFMJynh13e2C819yXHGxcQLEyZ8h1+deAdbwO4AqNoTY=";

} // namespace

extern "C" bool qishui_metasec_init(const char* dylib_path, const char* device_id) {
    std::lock_guard<std::mutex> lock(g_mutex);
    if (g_initialized && g_http_cb != nullptr) {
        return true;
    }
    if (!dylib_path || dylib_path[0] == '\0') {
        return false;
    }

    void* handle = dlopen(dylib_path, RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        return false;
    }

    using O0O0Fn = void** (*)();
    using MSBridgeMLFn = int (*)(int, const char*);

    auto o0o0 = reinterpret_cast<O0O0Fn>(dlsym(handle, "o0o0"));
    auto msBridgeML = reinterpret_cast<MSBridgeMLFn>(dlsym(handle, "MSBridgeML"));
    if (!o0o0 || !msBridgeML) {
        dlclose(handle);
        return false;
    }

    void** vt = o0o0();
    if (!vt) {
        dlclose(handle);
        return false;
    }

    auto createCfg     = reinterpret_cast<void* (*)(const char*, const char*, int)>(vt[0x78 / 8]);
    auto destroyCfg    = reinterpret_cast<void (*)(void*)>(vt[0x80 / 8]);
    auto setDeviceId   = reinterpret_cast<void (*)(void*, const char*)>(vt[0x88 / 8]);
    auto setClientType = reinterpret_cast<void (*)(void*, int)>(vt[0x98 / 8]);
    auto initSdkCfg    = reinterpret_cast<int (*)(void*)>(vt[0xd0 / 8]);
    auto getMgr        = reinterpret_cast<void* (*)(const char*)>(vt[0xe0 / 8]);

    if (!createCfg || !destroyCfg || !setDeviceId || !setClientType || !initSdkCfg || !getMgr) {
        dlclose(handle);
        return false;
    }

    void* cfg = createCfg(kQishuiAppID, kQishuiLicense, 99999);
    if (!cfg) {
        dlclose(handle);
        return false;
    }

    const char* did = (device_id && device_id[0] != '\0') ? device_id : "7481920394817263105";
    setDeviceId(cfg, did);
    setClientType(cfg, 0);
    int ok = initSdkCfg(cfg);
    if (ok) {
        (void)getMgr(kQishuiAppID);
    }
    destroyCfg(cfg);

    if (!ok) {
        dlclose(handle);
        return false;
    }

    char bridgeCmd[512];
    std::snprintf(bridgeCmd,
                  sizeof(bridgeCmd),
                  "set_http_cb\r\n%p\r\nset_ws_cb\r\n%p\r\nset_mssdk_free\r\n%p",
                  reinterpret_cast<void*>(&OnSetHttpCallback),
                  reinterpret_cast<void*>(&OnSetWSCallback),
                  reinterpret_cast<void*>(&OnSetFreeCallback));
    msBridgeML(1, bridgeCmd);

    g_dylib_handle = handle;
    g_initialized = (g_http_cb != nullptr);
    return g_initialized;
}

extern "C" int qishui_metasec_sign_http(const char* url,
                                        const char* headers_crlf,
                                        char* out_buf,
                                        size_t out_cap) {
    if (!url || !out_buf || out_cap == 0) {
        return -1;
    }
    std::lock_guard<std::mutex> lock(g_mutex);
    if (!g_initialized || !g_http_cb) {
        return -1;
    }
    const char* hdrs = headers_crlf ? headers_crlf : "";
    char* signed_str = g_http_cb(url, hdrs);
    if (!signed_str) {
        return -1;
    }
    size_t len = std::strlen(signed_str);
    if (len + 1 > out_cap) {
        if (g_free_cb) g_free_cb(signed_str);
        return -1;
    }
    std::memcpy(out_buf, signed_str, len + 1);
    if (g_free_cb) {
        g_free_cb(signed_str);
    }
    return static_cast<int>(len);
}
