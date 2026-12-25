#include <jni.h>
#include <limits.h>
#include <stdlib.h>
#include <string.h>
#include "securevault_core.h"

static void secure_zero(void* ptr, size_t len) {
    if (!ptr || len == 0) return;
    volatile unsigned char* p = (volatile unsigned char*)ptr;
    while (len--) {
        *p++ = 0;
    }
}

static jbyteArray make_utf8_byte_array(JNIEnv* env, const char* s) {
    const char* text = s ? s : "{\"ok\":false,\"error\":\"ERR_NULL\"}";
    size_t slen = strlen(text);
    if (slen > (size_t)INT_MAX) {
        const char* err = "{\"ok\":false,\"error\":\"ERR_RESPONSE_TOO_LARGE\"}";
        slen = strlen(err);
        text = err;
    }
    jsize len = (jsize)slen;
    jbyteArray arr = (*env)->NewByteArray(env, len);
    if (arr && len > 0) {
        (*env)->SetByteArrayRegion(env, arr, 0, len, (const jbyte*)text);
    }
    return arr;
}

static char* copy_jbytearray_cstr(JNIEnv* env, jbyteArray arr, size_t* out_len) {
    if (out_len) *out_len = 0;
    if (!arr) return NULL;
    jsize len = (*env)->GetArrayLength(env, arr);
    if (len < 0) return NULL;
    char* buf = (char*)malloc((size_t)len + 1);
    if (!buf) return NULL;
    if (len > 0) {
        (*env)->GetByteArrayRegion(env, arr, 0, len, (jbyte*)buf);
        if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            secure_zero(buf, (size_t)len);
            free(buf);
            return NULL;
        }
    }
    buf[len] = '\0';
    if (out_len) *out_len = (size_t)len;
    return buf;
}

JNIEXPORT jbyteArray JNICALL
Java_app_suoxia_vault_bridge_RustCore_svInvokeBytes(
    JNIEnv* env,
    jobject thiz,
    jbyteArray cmd,
    jbyteArray args_json
) {
    (void)thiz;
    size_t cmd_len = 0;
    size_t args_len = 0;
    char* c_cmd = copy_jbytearray_cstr(env, cmd, &cmd_len);
    char* c_args = copy_jbytearray_cstr(env, args_json, &args_len);
    if (!c_cmd || !c_args) {
        secure_zero(c_cmd, cmd_len);
        secure_zero(c_args, args_len);
        free(c_cmd);
        free(c_args);
        return make_utf8_byte_array(env, "{\"ok\":false,\"error\":\"ERR_JNI_ARGS\"}");
    }
    char* raw = sv_invoke(c_cmd, c_args);
    jbyteArray out = make_utf8_byte_array(env, raw);
    if (raw) {
        sv_free_string(raw);
    }
    secure_zero(c_cmd, cmd_len);
    secure_zero(c_args, args_len);
    free(c_cmd);
    free(c_args);
    return out;
}
