#include "QipaoNativeBridge.h"

#include <algorithm>
#include <cstdint>
#include <cstring>
#include <string>
#include <vector>

namespace {

inline int Popcount32(uint32_t x) {
    return __builtin_popcount(x);
}

struct Base64Table {
    int8_t values[256];
    Base64Table() {
        std::memset(values, -1, sizeof(values));
        const char* alphabet = "ABCDEFGHIJKLMNOPQRSTUVWXYZabcdefghijklmnopqrstuvwxyz0123456789+/";
        for (int i = 0; i < 64; ++i) {
            values[static_cast<uint8_t>(alphabet[i])] = static_cast<int8_t>(i);
        }
    }
};

// 使用 C++11 线程安全的局部静态初始化（magic static）。
// 旧实现以非原子 `bool initialized` 标记懒加载，音频解析与视频流加载器并发解码 spade 时存在数据竞争（UB）。
const int8_t* Base64DecodeTable() {
    static const Base64Table table;
    return table.values;
}

} // namespace

extern "C" bool qipao_spade_decode(const char* spade_b64,
                                    char* out_key_hex,
                                    size_t key_cap,
                                    char* out_method,
                                    size_t method_cap) {
    if (!spade_b64 || !out_key_hex || key_cap < 2) {
        return false;
    }

    const int8_t* dec_table = Base64DecodeTable();
    std::vector<uint8_t> raw;
    raw.reserve(64);

    uint32_t val = 0;
    int valb = -8;
    for (const unsigned char* p = reinterpret_cast<const unsigned char*>(spade_b64); *p != '\0'; ++p) {
        unsigned char c = *p;
        if (c == '=') break;
        int8_t d = dec_table[c];
        if (d < 0) continue;
        val = (val << 6) + static_cast<uint32_t>(d);
        valb += 6;
        if (valb >= 0) {
            raw.push_back(static_cast<uint8_t>((val >> valb) & 0xFF));
            valb -= 8;
        }
    }

    const int len = static_cast<int>(raw.size());
    if (len < 4) return false;

    const int8_t w23 = static_cast<int8_t>(raw[0] ^ raw[1] ^ raw[2]);
    const int w24 = (len - static_cast<int>(w23)) + 0x2f;
    if (w23 < 0x31 || w24 < 1 || 1 + w24 > len) {
        return false;
    }

    const int tail_len = static_cast<int>(w23) - 0x30;
    const int prefix_end = len - tail_len;
    if (prefix_end < 2 || tail_len < 0) {
        return false;
    }
    const uint8_t tail_xor = raw[prefix_end - 2] ^ raw[prefix_end - 1];

    std::string tag(static_cast<size_t>(tail_len), '\0');
    for (int i = 0; i < tail_len; ++i) {
        tag[static_cast<size_t>(i)] = static_cast<char>(raw[len - tail_len + i] ^ tail_xor);
    }

    std::vector<uint8_t> buf(static_cast<size_t>(w24));
    std::memcpy(buf.data(), raw.data() + 1, static_cast<size_t>(w24));

    const bool is_v2 = (tag == "app_v2" || tag == "web_v2");
    const int limit9 = len - static_cast<int>(w23) + 0x2c;

    if (!is_v2) {
        uint8_t orig0 = buf[0];
        buf[0] = static_cast<uint8_t>((orig0 ^ 0xFA) - 0x15);
        uint8_t a = orig0;
        uint8_t b = 0x55;
        for (int i = 1; i < w24; ++i) {
            uint8_t cur = buf[static_cast<size_t>(i)];
            uint8_t sel = ((i & 1) == 0) ? a : b;
            if ((i & 1) == 0) a = cur; else b = cur;
            int pc = Popcount32(static_cast<uint32_t>(i));
            buf[static_cast<size_t>(i)] = static_cast<uint8_t>(((sel ^ cur) - pc) - 0x15);
        }
    } else {
        int eff_len = 1;
        if (w24 >= 2) {
            for (int i = 0; i < w24; i += 2) {
                if (i + 1 < w24) std::swap(buf[static_cast<size_t>(i)], buf[static_cast<size_t>(i + 1)]);
                if (i == limit9) break;
            }
            eff_len = w24;
        }
        uint8_t orig0 = buf[0];
        buf[0] = static_cast<uint8_t>((orig0 ^ 0xFA) - 0x6A);
        uint8_t a = orig0;
        uint8_t b = 0x55;
        for (int i = 1; i < eff_len; ++i) {
            uint8_t cur = buf[static_cast<size_t>(i)];
            uint8_t sel_xor = ((i & 1) == 0) ? a : b;
            uint8_t sel_sub = ((i & 1) == 0) ? b : a;
            if ((i & 1) == 0) a = cur; else b = cur;
            int pc = Popcount32(static_cast<uint32_t>(i));
            buf[static_cast<size_t>(i)] = static_cast<uint8_t>(((sel_xor ^ cur) - (sel_sub + pc)) - 0x15);
        }
        if (w24 >= 2) {
            for (int i = 0; i < eff_len; i += 2) {
                if (i + 1 < w24) std::swap(buf[static_cast<size_t>(i)], buf[static_cast<size_t>(i + 1)]);
                if (i == limit9) break;
            }
        }
    }

    const uint8_t c0 = buf[0];
    int method_id_len = -1;
    if (c0 >= '0' && c0 <= '9') method_id_len = c0 - '0';
    else if (c0 >= 'a' && c0 <= 'z') method_id_len = c0 - 'a' + 10;
    if (method_id_len < 0) return false;

    const int rem = w24 - method_id_len;
    if (rem < 2) return false;

    const size_t key_hex_len = static_cast<size_t>(rem - 1);
    if (key_hex_len + 1 > key_cap) return false;

    std::memcpy(out_key_hex, buf.data() + 1, key_hex_len);
    out_key_hex[key_hex_len] = '\0';

    if (out_method && method_cap > 0) {
        if (method_id_len >= 1) {
            const int start_off = len - method_id_len - static_cast<int>(w23) + 0x2f;
            if (start_off >= 0 && start_off + method_id_len <= w24 &&
                static_cast<size_t>(method_id_len) + 1 <= method_cap) {
                std::memcpy(out_method, buf.data() + start_off, static_cast<size_t>(method_id_len));
                out_method[method_id_len] = '\0';
            } else {
                out_method[0] = '\0';
            }
        } else {
            out_method[0] = '\0';
        }
    }
    return true;
}
