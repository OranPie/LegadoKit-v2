#ifndef QUICKJS_HELPERS_H
#define QUICKJS_HELPERS_H

#include "quickjs.h"

// Swift can't import JS_MKVAL-based macros, so provide inline functions
static inline JSValue QJS_NewNull(void) {
    return JS_MKVAL(JS_TAG_NULL, 0);
}

static inline JSValue QJS_NewUndefined(void) {
    return JS_MKVAL(JS_TAG_UNDEFINED, 0);
}

static inline JSValue QJS_NewFalse(void) {
    return JS_MKVAL(JS_TAG_BOOL, 0);
}

static inline JSValue QJS_NewTrue(void) {
    return JS_MKVAL(JS_TAG_BOOL, 1);
}

// Swift can't import simple #define integer macros reliably, provide as inline functions
static inline int32_t QJS_EVAL_TYPE_GLOBAL(void) {
    return JS_EVAL_TYPE_GLOBAL;
}

static inline int32_t QJS_GPN_STRING_MASK(void) {
    return JS_GPN_STRING_MASK;
}

static inline int32_t QJS_GPN_ENUM_ONLY(void) {
    return JS_GPN_ENUM_ONLY;
}

static inline JSValue QJS_NewCFunctionRaw(JSContext *ctx, void *func, const char *name, int length) {
    return JS_NewCFunction(ctx, (JSCFunction *)func, name, length);
}

#endif /* QUICKJS_HELPERS_H */
