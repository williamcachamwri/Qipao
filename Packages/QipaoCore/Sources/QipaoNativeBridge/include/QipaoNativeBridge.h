#ifndef QIPAO_NATIVE_BRIDGE_H
#define QIPAO_NATIVE_BRIDGE_H

#include <stdbool.h>
#include <stddef.h>
#include <stdint.h>

#ifdef __cplusplus
extern "C" {
#endif

// 使用十九位设备号初始化原生签名桥接库并自动解析内嵌动态库路径
bool qipao_metasec_init(const char* dylib_path, const char* device_id);

// 原生签名组件初始化状态返回码（仅允许向后追加，不可修改已有数值）
typedef enum QipaoMetaSecInitStatus {
    QIPAO_METASEC_INIT_OK                = 0, // 初始化成功并完成设备号绑定
    QIPAO_METASEC_INIT_DYLIB_NOT_FOUND   = 1, // 所有候选路径均未找到签名动态库
    QIPAO_METASEC_INIT_DLOPEN_FAILED     = 2, // 动态库加载或系统签名校验失败
    QIPAO_METASEC_INIT_SYMBOL_MISSING    = 3, // 缺少核心导出符号导致二进制接口不兼容
    QIPAO_METASEC_INIT_VTABLE_INVALID    = 4, // 签名函数派发表为空或关键槽位缺失
    QIPAO_METASEC_INIT_CONFIG_FAILED     = 5, // 签名配置对象创建或引擎初始化失败
    QIPAO_METASEC_INIT_CALLBACK_MISSING  = 6  // 签名桥接层未成功回传签名函数回调
} QipaoMetaSecInitStatus;

// 执行签名动态库初始化并返回可诊断的结构化状态码
int qipao_metasec_init_status(const char* dylib_path, const char* device_id);

// 只读查询当前进程签名动态库是否已完成初始化
bool qipao_metasec_is_initialized(void);

// 基于请求地址与键值请求头串生成双签名头并写入输出缓冲区
int qipao_metasec_sign_http(const char* url,
                             const char* headers_crlf,
                             char* out_buf,
                             size_t out_cap);

// 为长连接地址生成签名查询参数并写入输出缓冲区
int qipao_metasec_sign_ws(const char* url,
                           char* out_buf,
                           size_t out_cap);

// 使用系统摘要库直接计算三十二位大写十六进制请求体指纹
bool qipao_metasec_ss_stub(const void* data,
                            size_t data_len,
                            char* out_hex,
                            size_t out_cap);

// 解码汽水音频流加密信封并输出三十二位十六进制密钥与算法标识
bool qipao_spade_decode(const char* spade_b64,
                         char* out_key_hex,
                         size_t key_cap,
                         char* out_method,
                         size_t method_cap);

// 直接通过系统硬件注册表读取本机稳定硬件唯一标识
bool qipao_read_platform_uuid(char* out_buf, size_t out_cap);

#ifdef __cplusplus
}
#endif

#endif
