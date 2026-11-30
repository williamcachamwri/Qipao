#ifndef QIPAO_METASEC_SDK_HPP
#define QIPAO_METASEC_SDK_HPP

#include <cstddef>
#include <cstdint>

namespace qipao::metasec {

// 原生安全签名配置不透明句柄
struct SdkConfigHandle;

// 按应用编号隔离的签名管理器不透明句柄
struct SdkManagerHandle;

using HttpSignCallback = char* (*)(const char* url, const char* headers_crlf);
using WsSignCallback   = char* (*)(const char* url);
using FreeCallback     = void  (*)(void* ptr);

// 原生安全动态库导出的四十一槽位固定二进制派发表
struct MetaSecVTable {
    void* internal_crypto_ops[15];                                                    // 内部密码学基础算子槽位
    SdkConfigHandle* (*create_cfg)(const char* app_id, const char* license, int mode);// 创建签名配置句柄
    void (*destroy_cfg)(SdkConfigHandle* cfg);                                        // 释放签名配置句柄
    void (*set_device_id)(SdkConfigHandle* cfg, const char* device_id);               // 写入配置设备标识
    void (*set_bd_device_id)(SdkConfigHandle* cfg, const char* bd_device_id);         // 写入内部设备标识
    void (*set_client_type)(SdkConfigHandle* cfg, int client_type);                   // 设置桌面客户端类型
    void (*set_install_id)(SdkConfigHandle* cfg, const char* install_id);             // 写入安装会话标识
    void (*set_session_id)(SdkConfigHandle* cfg, const char* session_id);             // 写入登录会话标识
    void (*set_channel)(SdkConfigHandle* cfg, const char* channel);                   // 设置发行渠道名称
    void (*set_region_type)(SdkConfigHandle* cfg, int region_type);                   // 设置服务区域编号
    void (*add_custom_info)(SdkConfigHandle* cfg, const char* key, const char* val);  // 附加自定义环境键值
    void (*add_advance_info)(SdkConfigHandle* cfg, const char* key, const char* val); // 附加高级风控参数
    int  (*init_sdk_cfg)(SdkConfigHandle* cfg);                                       // 提交配置并启动签名内核
    void* reserved_slot_27;                                                           // 保留槽位二十七
    SdkManagerHandle* (*get_mgr)(const char* app_id);                                 // 获取指定应用的签名管理器
    void (*mgr_set_device_id)(SdkManagerHandle* mgr, const char* device_id);          // 动态更新管理器设备标识
    void (*mgr_set_bd_device_id)(SdkManagerHandle* mgr, const char* bd_device_id);    // 动态更新内部设备标识
    void (*mgr_set_install_id)(SdkManagerHandle* mgr, const char* install_id);        // 动态更新安装标识
    void (*mgr_set_session_id)(SdkManagerHandle* mgr, const char* session_id);        // 动态更新会话标识
    void (*mgr_report_scene)(SdkManagerHandle* mgr, const char* scene_name);          // 上报当前业务场景名
    void* mgr_extra_ops[2];                                                           // 管理器扩展保留槽位
    int  (*ms_bridge_core)(int cmd_type, const char* crlf_commands);                  // 桥接指令核心分发入口
    void* reserved_null_37;                                                           // 空指针保留槽位三十七
    void* reserved_null_38;                                                           // 空指针保留槽位三十八
    char* (*mgr_do_sign)(SdkManagerHandle* mgr, const char* input);                   // 执行底层摘要签名
    void* reserved_slot_40;                                                           // 保留槽位四十
};

static_assert(sizeof(MetaSecVTable) == 0x148, "MetaSecVTable must match exact 328-byte ABI of _o0o0()");

}

#endif
