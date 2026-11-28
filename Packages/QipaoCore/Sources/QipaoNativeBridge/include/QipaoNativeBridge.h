#ifndef QIPAO_NATIVE_BRIDGE_H
#define QIPAO_NATIVE_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Initializes the MetaSec C++ SDK bridge for `aid = 386088` with the given 19-digit `device_id`.
/// If `dylib_path` is `NULL` or empty, C++ automatically resolves the embedded `arm64` runtime path
/// relative to the host bundle, executable, or source tree.
bool qipao_metasec_init(const char* dylib_path, const char* device_id);

/// Generates `X-Helios` and `X-Medusa` signature header lines (`key\r\nvalue\r\n...`) for `url`
/// given `headers_crlf` (`Header-Name\r\nHeader-Value\r\n...`).
/// Returns the number of bytes written to `out_buf` (excluding NUL), or `-1` on failure.
int qipao_metasec_sign_http(const char* url,
                             const char* headers_crlf,
                             char* out_buf,
                             size_t out_cap);

/// Generates WebSocket signature parameter string via `g_ws_cb` for `url`.
/// Returns the number of bytes written to `out_buf` (excluding NUL), or `-1` on failure.
int qipao_metasec_sign_ws(const char* url,
                           char* out_buf,
                           size_t out_cap);

/// Computes uppercase 32-character hexadecimal MD5 (`X-SS-STUB`) directly in C++ via CommonCrypto.
bool qipao_metasec_ss_stub(const void* data,
                            size_t data_len,
                            char* out_hex,
                            size_t out_cap);

/// Decodes Qipao's `encrypt_info.spade_a` Base64 token into the 32-char hex AES-128 key (`out_key_hex`)
/// and method identifier (`out_method`). Supports both v1 and `app_v2` / `web_v2` payloads.
bool qipao_spade_decode(const char* spade_b64,
                         char* out_key_hex,
                         size_t key_cap,
                         char* out_method,
                         size_t method_cap);

/// Reads the stable macOS `IOPlatformUUID` hardware identifier without spawning any helper process.
bool qipao_read_platform_uuid(char* out_buf, size_t out_cap);

#ifdef __cplusplus
}
#endif

#endif /* QIPAO_NATIVE_BRIDGE_H */
