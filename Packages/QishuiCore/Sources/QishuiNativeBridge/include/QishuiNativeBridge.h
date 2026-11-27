#ifndef QISHUI_NATIVE_BRIDGE_H
#define QISHUI_NATIVE_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

/// Initializes `libMetaSecML.dylib` at `dylib_path` for `aid = 386088` with the given 19-digit `device_id`.
/// Safe to call multiple times; subsequent calls return `true` once initialized.
bool qishui_metasec_init(const char* dylib_path, const char* device_id);

/// Generates `X-Helios` and `X-Medusa` signature header lines (`key\r\nvalue\r\n...`) for `url`
/// given `headers_crlf` (`Header-Name\r\nHeader-Value\r\n...`).
/// Returns the number of bytes written to `out_buf` (excluding NUL), or `-1` on failure.
int qishui_metasec_sign_http(const char* url,
                             const char* headers_crlf,
                             char* out_buf,
                             size_t out_cap);

/// Decodes Qishui's `encrypt_info.spade_a` Base64 token into the 32-char hex AES-128 key (`out_key_hex`)
/// and method identifier (`out_method`). Supports both v1 and `app_v2` / `web_v2` payloads.
bool qishui_spade_decode(const char* spade_b64,
                         char* out_key_hex,
                         size_t key_cap,
                         char* out_method,
                         size_t method_cap);

/// Reads the stable macOS `IOPlatformUUID` hardware identifier without spawning any helper process.
bool qishui_read_platform_uuid(char* out_buf, size_t out_cap);

#ifdef __cplusplus
}
#endif

#endif /* QISHUI_NATIVE_BRIDGE_H */
