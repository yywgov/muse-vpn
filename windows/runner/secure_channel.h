// 穿云 1.35.2 #2 - 订阅地址加密用的系统密钥库通道（com.chuanyun.app/secure）：Windows DPAPI（当前用户）。
// Part of 穿云 (GPLv3).
#ifndef RUNNER_SECURE_CHANNEL_H_
#define RUNNER_SECURE_CHANNEL_H_

#include <flutter/binary_messenger.h>

// 注册通道（通道对象放在 secure_channel.cpp 的静态变量里，活到进程结束）。
void RegisterChuanyunSecureChannel(flutter::BinaryMessenger* messenger);

#endif  // RUNNER_SECURE_CHANNEL_H_
