#include "napi/native_api.h"
#include "securevault_core.h"
#include <string>

static void SecureZeroString(std::string& s) {
  if (s.empty()) {
    return;
  }
  volatile char* p = &s[0];
  for (size_t i = 0; i < s.size(); ++i) {
    p[i] = 0;
  }
}

static napi_value CreateUtf8Result(napi_env env, const char* text) {
  napi_value out = nullptr;
  const char* safe = text ? text : "{\"ok\":false,\"error\":\"ERR_NULL\"}";
  if (napi_create_string_utf8(env, safe, NAPI_AUTO_LENGTH, &out) != napi_ok) {
    return nullptr;
  }
  return out;
}

static bool GetStringArg(napi_env env, napi_value val, std::string& out) {
  napi_valuetype vtype = napi_undefined;
  if (napi_typeof(env, val, &vtype) != napi_ok || vtype != napi_string) {
    return false;
  }
  size_t len = 0;
  if (napi_get_value_string_utf8(env, val, nullptr, 0, &len) != napi_ok) {
    return false;
  }
  out.assign(len, '\0');
  if (len > 0 && napi_get_value_string_utf8(env, val, &out[0], len + 1, &len) != napi_ok) {
    SecureZeroString(out);
    return false;
  }
  return true;
}

static napi_value SvInvoke(napi_env env, napi_callback_info info) {
  std::string cmd;
  std::string jsonArgs;
  try {
    size_t argc = 2;
    napi_value args[2] = {nullptr};
    if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
      return CreateUtf8Result(env, "{\"ok\":false,\"error\":\"ERR_ARGS\"}");
    }
    if (!GetStringArg(env, args[0], cmd) || !GetStringArg(env, args[1], jsonArgs)) {
      SecureZeroString(cmd);
      SecureZeroString(jsonArgs);
      return CreateUtf8Result(env, "{\"ok\":false,\"error\":\"ERR_ARGS_TYPE\"}");
    }
    char* raw = sv_invoke(cmd.c_str(), jsonArgs.c_str());
    napi_value result = CreateUtf8Result(env, raw);
    if (raw) {
      sv_free_string(raw);
    }
    SecureZeroString(cmd);
    SecureZeroString(jsonArgs);
    return result;
  } catch (...) {
    SecureZeroString(cmd);
    SecureZeroString(jsonArgs);
    return CreateUtf8Result(env, "{\"ok\":false,\"error\":\"ERR_NATIVE_EXCEPTION\"}");
  }
}

EXTERN_C_START
static napi_value Init(napi_env env, napi_value exports) {
  napi_property_descriptor desc[] = {
      {"svInvoke", nullptr, SvInvoke, nullptr, nullptr, nullptr, napi_default, nullptr}
  };
  napi_define_properties(env, exports, sizeof(desc) / sizeof(desc[0]), desc);
  return exports;
}
EXTERN_C_END

static napi_module demoModule = {
    .nm_version = 1,
    .nm_flags = 0,
    .nm_filename = nullptr,
    .nm_register_func = Init,
    .nm_modname = "suoxia_napi",
    .nm_priv = nullptr,
    .reserved = {0},
};

extern "C" __attribute__((constructor)) void RegisterSuoxiaModule(void) {
  napi_module_register(&demoModule);
}
