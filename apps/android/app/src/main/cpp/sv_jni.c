#include <jni.h>
#include <stdlib.h>
#include <string.h>
#include "securevault_core.h"

static jbyteArray make_utf8_byte_array(JNIEnv* env, const char* s) {
    const char* text = s ? s : "{\"ok\":false,\"error\":\"ERR_NULL\"}";
    jsize len = (jsize)strlen(text);
    jbyteArray arr = (*env)->NewByteArray(env, len);
    if (arr && len > 0) {
        (*env)->SetByteArrayRegion(env, arr, 0, len, (const jbyte*)text);
    }
    return arr;
}

static char* copy_jbytearray_cstr(JNIEnv* env, jbyteArray arr) {
    if (!arr) return NULL;
    jsize len = (*env)->GetArrayLength(env, arr);
    if (len < 0) return NULL;
    char* buf = (char*)malloc((size_t)len + 1);
    if (!buf) return NULL;
    if (len > 0) {
        (*env)->GetByteArrayRegion(env, arr, 0, len, (jbyte*)buf);
        if ((*env)->ExceptionCheck(env)) {
            (*env)->ExceptionClear(env);
            free(buf);
            return NULL;
        }
    }
    buf[len] = '\0';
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
    char* c_cmd = copy_jbytearray_cstr(env, cmd);
    char* c_args = copy_jbytearray_cstr(env, args_json);
    if (!c_cmd || !c_args) {
        free(c_cmd);
        free(c_args);
        return make_utf8_byte_array(env, "{\"ok\":false,\"error\":\"ERR_JNI_ARGS\"}");
    }
    char* raw = sv_invoke(c_cmd, c_args);
    jbyteArray out = make_utf8_byte_array(env, raw);
    if (raw) {
        sv_free_string(raw);
    }
    free(c_cmd);
    free(c_args);
    return out;
}
