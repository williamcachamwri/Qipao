#ifndef QIPAO_METASEC_SDK_HPP
#define QIPAO_METASEC_SDK_HPP

#include <cstddef>
#include <cstdint>

namespace qipao::metasec {

/// Opaque SDK configuration handle allocated by `MetaSecVTable::create_cfg` (`RVA 0x7dcc`).
struct SdkConfigHandle;

/// Opaque per-AppID manager instance returned by `MetaSecVTable::get_mgr` (`RVA 0xa1e8`).
struct SdkManagerHandle;

using HttpSignCallback = char* (*)(const char* url, const char* headers_crlf);
using WsSignCallback   = char* (*)(const char* url);
using FreeCallback     = void  (*)(void* ptr);

/// Exact 41-slot (`0x148` = 328-byte) dispatch table returned by `_o0o0()` (`RVA 0xb82c` -> `0x29fff8`),
/// reconstructed via native ARM64 Ghidra 12.1.4 decompilation of `MSSDK v04.06.01.07-bugfix`.
struct MetaSecVTable {
    void* internal_crypto_ops[15];                                                    // [0x00..0x0e] 0x746c..0x7bdc
    SdkConfigHandle* (*create_cfg)(const char* app_id, const char* license, int mode);// [0x0f] +0x078 (0x7dcc)
    void (*destroy_cfg)(SdkConfigHandle* cfg);                                        // [0x10] +0x080 (0x7f40)
    void (*set_device_id)(SdkConfigHandle* cfg, const char* device_id);               // [0x11] +0x088 (0x7f5c)
    void (*set_bd_device_id)(SdkConfigHandle* cfg, const char* bd_device_id);         // [0x12] +0x090 (0x82b0)
    void (*set_client_type)(SdkConfigHandle* cfg, int client_type);                   // [0x13] +0x098 (0x85f0)
    void (*set_install_id)(SdkConfigHandle* cfg, const char* install_id);             // [0x14] +0x0a0 (0x89a0)
    void (*set_session_id)(SdkConfigHandle* cfg, const char* session_id);             // [0x15] +0x0a8 (0x8ce4)
    void (*set_channel)(SdkConfigHandle* cfg, const char* channel);                   // [0x16] +0x0b0 (0x9078)
    void (*set_region_type)(SdkConfigHandle* cfg, int region_type);                   // [0x17] +0x0b8 (0x9430)
    void (*add_custom_info)(SdkConfigHandle* cfg, const char* key, const char* val);  // [0x18] +0x0c0 (0x95c4)
    void (*add_advance_info)(SdkConfigHandle* cfg, const char* key, const char* val); // [0x19] +0x0c8 (0x99dc)
    int  (*init_sdk_cfg)(SdkConfigHandle* cfg);                                       // [0x1a] +0x0d0 (0x9e04)
    void* reserved_slot_27;                                                           // [0x1b] +0x0d8 (0xa0e4)
    SdkManagerHandle* (*get_mgr)(const char* app_id);                                 // [0x1c] +0x0e0 (0xa1e8)
    void (*mgr_set_device_id)(SdkManagerHandle* mgr, const char* device_id);          // [0x1d] +0x0e8 (0xa368)
    void (*mgr_set_bd_device_id)(SdkManagerHandle* mgr, const char* bd_device_id);    // [0x1e] +0x0f0 (0xa650)
    void (*mgr_set_install_id)(SdkManagerHandle* mgr, const char* install_id);        // [0x1f] +0x0f8 (0xa934)
    void (*mgr_set_session_id)(SdkManagerHandle* mgr, const char* session_id);        // [0x20] +0x100 (0xac18)
    void (*mgr_report_scene)(SdkManagerHandle* mgr, const char* scene_name);          // [0x21] +0x108 (0xb36c)
    void* mgr_extra_ops[2];                                                           // [0x22..0x23] +0x110..0x118
    int  (*ms_bridge_core)(int cmd_type, const char* crlf_commands);                  // [0x24] +0x120 (0x5ff0)
    void* reserved_null_37;                                                           // [0x25] +0x128 (nullptr)
    void* reserved_null_38;                                                           // [0x26] +0x130 (nullptr)
    char* (*mgr_do_sign)(SdkManagerHandle* mgr, const char* input);                   // [0x27] +0x138 (0xb4b8)
    void* reserved_slot_40;                                                           // [0x28] +0x140 (0xa158)
};

static_assert(sizeof(MetaSecVTable) == 0x148, "MetaSecVTable must match exact 328-byte ABI of _o0o0()");

} // namespace qipao::metasec

#endif /* QIPAO_METASEC_SDK_HPP */
