#include "QipaoNativeBridge.h"
#include "QipaoMetaSecSDK.hpp"

#include <CommonCrypto/CommonDigest.h>
#include <cstdio>
#include <cstdlib>
#include <cstring>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <mutex>
#include <string>
#include <sys/stat.h>
#include <vector>

namespace {

using qipao::metasec::FreeCallback;
using qipao::metasec::HttpSignCallback;
using qipao::metasec::MetaSecVTable;
using qipao::metasec::SdkConfigHandle;
using qipao::metasec::WsSignCallback;

std::mutex       g_mutex;
bool             g_initialized  = false;
void*            g_dylib_handle = nullptr;
HttpSignCallback g_http_cb      = nullptr;
WsSignCallback   g_ws_cb        = nullptr;
FreeCallback     g_free_cb      = nullptr;
std::string      g_active_did;
const MetaSecVTable* g_vtable   = nullptr;

void OnSetHttpCallback(HttpSignCallback fn) { g_http_cb = fn; }
void OnSetWSCallback(WsSignCallback fn)     { g_ws_cb = fn; }
void OnSetFreeCallback(FreeCallback fn)     { g_free_cb = fn; }

constexpr const char* kQipaoAppID   = "386088";
constexpr const char* kQipaoChannel = "mac_official";
constexpr int         kQipaoMode    = 99999;
constexpr const char* kDefaultDid   = "7481920394817263105";
constexpr const char* kQipaoLicense =
    "WJVHlKXeEf6NN7DikUZdPbauNQ5Zsl5upJ80r5CvhDyFz1rK13+paw7Ljld/fpuzpCsZKaLQWgxUnuzpDQANnykWhz9DYHp"
    "9N34Y9YnIbCvvR9qblHqJhVw8k5Va/ClEywHCmvPzdNcnwM/dDZegyADBVK9XXiL6zEf0DTkiiokegkXNCMfLy81wXsSr7O"
    "PnM4ZI/Eq9OHpOX5k9ZUWNOBdA7QWT+pRP5FNcs0qlsT6Biw1FFMJynh13e2C819yXHGxcQLEyZ8h1+deAdbwO4AqNoTY=";

bool FileExists(const std::string& path) {
    if (path.empty()) return false;
    struct stat st {};
    return ::stat(path.c_str(), &st) == 0 && S_ISREG(st.st_mode);
}

std::string ParentDir(const std::string& path, int levels = 1) {
    std::string cur = path;
    for (int i = 0; i < levels; ++i) {
        auto pos = cur.find_last_of('/');
        if (pos == std::string::npos) return {};
        cur.resize(pos);
    }
    return cur;
}

std::vector<std::string> ResolveCandidatePaths(const char* explicit_path) {
    std::vector<std::string> candidates;
    if (explicit_path && explicit_path[0] != '\0') {
        candidates.emplace_back(explicit_path);
    }
    if (const char* env_path = std::getenv("QIPAO_METASEC_DYLIB_PATH")) {
        if (env_path[0] != '\0') {
            candidates.emplace_back(env_path);
        }
    }

    // 1. Relative to running executable (`.../Contents/MacOS/Qipao` -> `.../Contents/Frameworks/libMetaSecML.dylib`)
    uint32_t exec_size = 0;
    _NSGetExecutablePath(nullptr, &exec_size);
    if (exec_size > 0) {
        std::string exec_buf(exec_size, '\0');
        if (_NSGetExecutablePath(exec_buf.data(), &exec_size) == 0) {
            exec_buf.resize(std::strlen(exec_buf.c_str()));
            std::string contents_dir = ParentDir(exec_buf, 2);
            if (!contents_dir.empty()) {
                candidates.push_back(contents_dir + "/Frameworks/libMetaSecML.dylib");
            }
        }
    }

    // 2. Relative to this C++ translation unit at compile time (`.../Packages/QipaoCore/Sources/QipaoNativeBridge/...` -> repo `Frameworks/libMetaSecML.dylib`)
    const std::string compile_file = __FILE__;
    std::string repo_root = ParentDir(compile_file, 5);
    if (!repo_root.empty()) {
        candidates.push_back(repo_root + "/Frameworks/libMetaSecML.dylib");
    }

    return candidates;
}

void ReleaseSdkString(char* ptr) {
    if (!ptr) return;
    if (g_free_cb) {
        g_free_cb(ptr);
    } else {
        std::free(ptr);
    }
}

} // namespace

extern "C" int qipao_metasec_init_status(const char* dylib_path, const char* device_id) {
    std::lock_guard<std::mutex> lock(g_mutex);
    const char* did = (device_id && device_id[0] != '\0') ? device_id : kDefaultDid;

    if (g_initialized && g_http_cb != nullptr) {
        if (g_active_did != did && g_vtable && g_vtable->get_mgr && g_vtable->mgr_set_device_id) {
            if (auto* mgr = g_vtable->get_mgr(kQipaoAppID)) {
                g_vtable->mgr_set_device_id(mgr, did);
                g_active_did = did;
            }
        }
        return QIPAO_METASEC_INIT_OK;
    }

    std::string resolved_path;
    for (const auto& cand : ResolveCandidatePaths(dylib_path)) {
        if (FileExists(cand)) {
            resolved_path = cand;
            break;
        }
    }
    if (resolved_path.empty()) {
        return QIPAO_METASEC_INIT_DYLIB_NOT_FOUND;
    }

    void* handle = dlopen(resolved_path.c_str(), RTLD_NOW | RTLD_LOCAL);
    if (!handle) {
        return QIPAO_METASEC_INIT_DLOPEN_FAILED;
    }

    using O0O0Fn       = const MetaSecVTable* (*)();
    using MSBridgeMLFn = int (*)(int, const char*);

    auto o0o0       = reinterpret_cast<O0O0Fn>(dlsym(handle, "o0o0"));
    auto msBridgeML = reinterpret_cast<MSBridgeMLFn>(dlsym(handle, "MSBridgeML"));
    if (!o0o0 || !msBridgeML) {
        dlclose(handle);
        return QIPAO_METASEC_INIT_SYMBOL_MISSING;
    }

    const MetaSecVTable* vt = o0o0();
    if (!vt || !vt->create_cfg || !vt->destroy_cfg || !vt->set_device_id ||
        !vt->set_client_type || !vt->init_sdk_cfg || !vt->get_mgr) {
        dlclose(handle);
        return QIPAO_METASEC_INIT_VTABLE_INVALID;
    }

    SdkConfigHandle* cfg = vt->create_cfg(kQipaoAppID, kQipaoLicense, kQipaoMode);
    if (!cfg) {
        dlclose(handle);
        return QIPAO_METASEC_INIT_CONFIG_FAILED;
    }

    vt->set_device_id(cfg, did);
    if (vt->set_install_id) {
        vt->set_install_id(cfg, did);
    }
    if (vt->set_channel) {
        vt->set_channel(cfg, kQipaoChannel);
    }
    vt->set_client_type(cfg, 0);

    const int ok = vt->init_sdk_cfg(cfg);
    if (ok) {
        (void)vt->get_mgr(kQipaoAppID);
    }
    vt->destroy_cfg(cfg);

    if (!ok) {
        dlclose(handle);
        return QIPAO_METASEC_INIT_CONFIG_FAILED;
    }

    char bridge_cmd[512];
    std::snprintf(bridge_cmd,
                  sizeof(bridge_cmd),
                  "set_http_cb\r\n%p\r\nset_ws_cb\r\n%p\r\nset_mssdk_free\r\n%p",
                  reinterpret_cast<void*>(&OnSetHttpCallback),
                  reinterpret_cast<void*>(&OnSetWSCallback),
                  reinterpret_cast<void*>(&OnSetFreeCallback));
    msBridgeML(1, bridge_cmd);

    if (g_http_cb == nullptr) {
        // SDK 内部状态已初始化，ObjC 运行时注册的类无法安全卸载，因此这里不 dlclose，
        // 仅保留句柄以避免重复 dlopen 引用计数泄漏。
        g_dylib_handle = handle;
        return QIPAO_METASEC_INIT_CALLBACK_MISSING;
    }

    g_dylib_handle = handle;
    g_vtable       = vt;
    g_active_did   = did;
    g_initialized  = true;
    return QIPAO_METASEC_INIT_OK;
}

extern "C" bool qipao_metasec_init(const char* dylib_path, const char* device_id) {
    return qipao_metasec_init_status(dylib_path, device_id) == QIPAO_METASEC_INIT_OK;
}

extern "C" bool qipao_metasec_is_initialized(void) {
    std::lock_guard<std::mutex> lock(g_mutex);
    return g_initialized && g_http_cb != nullptr;
}

extern "C" int qipao_metasec_sign_http(const char* url,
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
    const size_t len = std::strlen(signed_str);
    if (len + 1 > out_cap) {
        ReleaseSdkString(signed_str);
        return -1;
    }
    std::memcpy(out_buf, signed_str, len + 1);
    ReleaseSdkString(signed_str);
    return static_cast<int>(len);
}

extern "C" int qipao_metasec_sign_ws(const char* url,
                                      char* out_buf,
                                      size_t out_cap) {
    if (!url || !out_buf || out_cap == 0) {
        return -1;
    }
    std::lock_guard<std::mutex> lock(g_mutex);
    if (!g_initialized || !g_ws_cb) {
        return -1;
    }
    char* signed_str = g_ws_cb(url);
    if (!signed_str) {
        return -1;
    }
    const size_t len = std::strlen(signed_str);
    if (len + 1 > out_cap) {
        ReleaseSdkString(signed_str);
        return -1;
    }
    std::memcpy(out_buf, signed_str, len + 1);
    ReleaseSdkString(signed_str);
    return static_cast<int>(len);
}

extern "C" bool qipao_metasec_ss_stub(const void* data,
                                       size_t data_len,
                                       char* out_hex,
                                       size_t out_cap) {
    if (!out_hex || out_cap < 33) {
        return false;
    }
    unsigned char digest[CC_MD5_DIGEST_LENGTH];
    static const unsigned char kEmptyByte = 0;
    const void* src = (data != nullptr) ? data : &kEmptyByte;
#pragma clang diagnostic push
#pragma clang diagnostic ignored "-Wdeprecated-declarations"
    CC_MD5(src, static_cast<CC_LONG>(data_len), digest);
#pragma clang diagnostic pop

    static constexpr char kHexUpper[] = "0123456789ABCDEF";
    for (size_t i = 0; i < CC_MD5_DIGEST_LENGTH; ++i) {
        out_hex[i * 2]     = kHexUpper[(digest[i] >> 4) & 0x0F];
        out_hex[i * 2 + 1] = kHexUpper[digest[i] & 0x0F];
    }
    out_hex[32] = '\0';
    return true;
}
