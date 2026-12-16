#include "napi/native_api.h"
#include "securevault_core.h"
#include <string>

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
    return false;
  }
  return true;
}

static napi_value SvInvoke(napi_env env, napi_callback_info info) {
  size_t argc = 2;
  napi_value args[2] = {nullptr};
  if (napi_get_cb_info(env, info, &argc, args, nullptr, nullptr) != napi_ok || argc < 2) {
    napi_value empty;
    napi_create_string_utf8(env, "{\"ok\":false,\"error\":\"ERR_ARGS\"}", NAPI_AUTO_LENGTH, &empty);
    return empty;
  }
  std::string cmd;
  std::string jsonArgs;
  if (!GetStringArg(env, args[0], cmd) || !GetStringArg(env, args[1], jsonArgs)) {
    napi_value badType;
    napi_create_string_utf8(env, "{\"ok\":false,\"error\":\"ERR_ARGS_TYPE\"}", NAPI_AUTO_LENGTH, &badType);
    return badType;
  }
  char* raw = sv_invoke(cmd.c_str(), jsonArgs.c_str());
  napi_value result;
  napi_create_string_utf8(env, raw ? raw : "{\"ok\":false,\"error\":\"ERR_NULL\"}", NAPI_AUTO_LENGTH, &result);
  if (raw) {
    sv_free_string(raw);
  }
  return result;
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
