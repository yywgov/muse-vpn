// 穿云 1.35.2 #2 - 订阅地址加密用的系统密钥库通道（com.chuanyun.app/secure），Windows 版：
// Dart 侧生成随机数据密钥，这里用 DPAPI（CryptProtectData，当前用户范围）把它包起来 / 解开；
// 只有同一 Windows 用户能解开。不加任何依赖（crypt32 是系统库）。
// Part of 穿云 (GPLv3).

#include "secure_channel.h"

#include <windows.h>
#include <wincrypt.h>
#include <dpapi.h>

#include <flutter/encodable_value.h>
#include <flutter/method_channel.h>
#include <flutter/standard_method_codec.h>

#include <memory>
#include <string>
#include <vector>

namespace {

std::unique_ptr<flutter::MethodChannel<flutter::EncodableValue>> g_channel;

// 熵：与数据密钥一起绑定，防止别的程序拿同一用户的 DPAPI 随手解开
const char kEntropy[] = "chuanyun-subscription-key-v1";

bool Dpapi(bool protect, const std::vector<uint8_t>& in, std::vector<uint8_t>* out) {
  DATA_BLOB input{static_cast<DWORD>(in.size()), const_cast<BYTE*>(in.data())};
  DATA_BLOB entropy{static_cast<DWORD>(sizeof(kEntropy) - 1),
                    reinterpret_cast<BYTE*>(const_cast<char*>(kEntropy))};
  DATA_BLOB result{0, nullptr};
  BOOL ok = protect
                ? CryptProtectData(&input, L"Chuanyun", &entropy, nullptr, nullptr,
                                   CRYPTPROTECT_UI_FORBIDDEN, &result)
                : CryptUnprotectData(&input, nullptr, &entropy, nullptr, nullptr,
                                     CRYPTPROTECT_UI_FORBIDDEN, &result);
  if (!ok) return false;
  out->assign(result.pbData, result.pbData + result.cbData);
  SecureZeroMemory(result.pbData, result.cbData);
  LocalFree(result.pbData);
  return true;
}

void Handle(const flutter::MethodCall<flutter::EncodableValue>& call,
            std::unique_ptr<flutter::MethodResult<flutter::EncodableValue>> result) {
  const std::string& method = call.method_name();
  if (method == "available") {
    result->Success(flutter::EncodableValue(true));
    return;
  }
  if (method != "wrap" && method != "unwrap") {
    result->NotImplemented();
    return;
  }
  const auto* args = std::get_if<flutter::EncodableMap>(call.arguments());
  if (args == nullptr) {
    result->Error("secure", "no arguments");
    return;
  }
  auto it = args->find(flutter::EncodableValue("data"));
  if (it == args->end()) {
    result->Error("secure", "no data");
    return;
  }
  const auto* data = std::get_if<std::vector<uint8_t>>(&it->second);
  if (data == nullptr) {
    result->Error("secure", "data is not bytes");
    return;
  }
  std::vector<uint8_t> out;
  if (!Dpapi(method == "wrap", *data, &out)) {
    result->Error("secure", "dpapi failed", flutter::EncodableValue(static_cast<int>(GetLastError())));
    return;
  }
  result->Success(flutter::EncodableValue(out));
}

}  // namespace

void RegisterChuanyunSecureChannel(flutter::BinaryMessenger* messenger) {
  g_channel = std::make_unique<flutter::MethodChannel<flutter::EncodableValue>>(
      messenger, "com.chuanyun.app/secure", &flutter::StandardMethodCodec::GetInstance());
  g_channel->SetMethodCallHandler(Handle);
}
