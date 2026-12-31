// 常驻 worker：通过 libil2cpp.so 导出的 C API 调用引擎自身的
// UnityEngine.Application.set_targetFrameRate(120)。
// 只做函数调用；不写游戏代码段、不改函数体、不写 Unity 全局变量、
// 不读写游戏数据目录、不读取任何外部配置文件。
#include <dlfcn.h>
#include <pthread.h>
#include <unistd.h>
#include <time.h>
#include <cstdio>
#include <cstring>
#include <cerrno>
#include <android/log.h>

#include "config.h"

#define LOGI(...) __android_log_print(ANDROID_LOG_INFO,  LOG_TAG, __VA_ARGS__)
#define LOGE(...) __android_log_print(ANDROID_LOG_ERROR, LOG_TAG, __VA_ARGS__)

// ---- il2cpp 导出 API（只用 dlsym 取符号，不 hook、不 patch）----
using Il2CppDomain  = void;
using Il2CppAssembly = void;
using Il2CppImage   = void;
using Il2CppClass   = void;
using Il2CppMethod  = void;
using Il2CppObject  = void;
using Il2CppThread  = void;

static Il2CppDomain*  (*p_domain_get)();
static Il2CppThread*  (*p_thread_attach)(Il2CppDomain*);
static const Il2CppAssembly** (*p_domain_get_assemblies)(Il2CppDomain*, size_t*);
static Il2CppImage*   (*p_assembly_get_image)(const Il2CppAssembly*);
static Il2CppClass*   (*p_class_from_name)(Il2CppImage*, const char*, const char*);
static Il2CppMethod*  (*p_class_get_method_from_name)(Il2CppClass*, const char*, int);
static Il2CppObject*  (*p_runtime_invoke)(Il2CppMethod*, void*, void**, Il2CppObject**);

static bool load_api(void* h) {
    p_domain_get               = (decltype(p_domain_get))dlsym(h, "il2cpp_domain_get");
    p_thread_attach            = (decltype(p_thread_attach))dlsym(h, "il2cpp_thread_attach");
    p_domain_get_assemblies    = (decltype(p_domain_get_assemblies))dlsym(h, "il2cpp_domain_get_assemblies");
    p_assembly_get_image       = (decltype(p_assembly_get_image))dlsym(h, "il2cpp_assembly_get_image");
    p_class_from_name          = (decltype(p_class_from_name))dlsym(h, "il2cpp_class_from_name");
    p_class_get_method_from_name = (decltype(p_class_get_method_from_name))dlsym(h, "il2cpp_class_get_method_from_name");
    p_runtime_invoke           = (decltype(p_runtime_invoke))dlsym(h, "il2cpp_runtime_invoke");
    return p_domain_get && p_thread_attach && p_domain_get_assemblies &&
           p_assembly_get_image && p_class_from_name &&
           p_class_get_method_from_name && p_runtime_invoke;
}

// 等 libil2cpp.so 出现在 maps 里；不 hook do_dlopen。
static void* wait_for_il2cpp(int timeout_s) {
    char line[512];
    for (int i = 0; i < timeout_s * 2; ++i) {
        FILE* f = fopen("/proc/self/maps", "re");
        if (f) {
            while (fgets(line, sizeof(line), f)) {
                if (strstr(line, IL2CPP_LIB_NAME)) { fclose(f); goto loaded; }
            }
            fclose(f);
        }
        usleep(500000);
    }
    return nullptr;
loaded:
    void* h = dlopen(IL2CPP_LIB_NAME, RTLD_NOLOAD | RTLD_LAZY);
    if (!h) h = dlopen(IL2CPP_LIB_NAME, RTLD_LAZY);
    return h;
}

// 遍历 domain 的所有 assembly 查找 UnityEngine.Application.set_targetFrameRate(Int32)。
static Il2CppMethod* find_setter(Il2CppDomain* domain) {
    size_t count = 0;
    const Il2CppAssembly** list = p_domain_get_assemblies(domain, &count);
    if (!list) return nullptr;
    for (size_t i = 0; i < count; ++i) {
        Il2CppImage* img = p_assembly_get_image(list[i]);
        if (!img) continue;
        Il2CppClass* klass = p_class_from_name(img, "UnityEngine", "Application");
        if (!klass) continue;
        Il2CppMethod* m = p_class_get_method_from_name(klass, "set_targetFrameRate", 1);
        if (m) return m;
    }
    return nullptr;
}

// 返回 false 表示托管层抛了异常，调用方应停止重刷。
static bool invoke_setter(Il2CppMethod* m, int fps) {
    void* args[] = { &fps };
    Il2CppObject* exc = nullptr;
    p_runtime_invoke(m, nullptr, args, &exc);
    if (exc) { LOGE("runtime_invoke threw exception, stop reapply"); return false; }
    return true;
}

struct Task { int fps_default; };

static void sleep_ms(int ms) {
    struct timespec ts;
    ts.tv_sec = ms / 1000;
    ts.tv_nsec = (long)(ms % 1000) * 1000000L;
    while (nanosleep(&ts, &ts) == -1 && errno == EINTR) {}
}

static void* run(void* arg) {
    Task t = *static_cast<Task*>(arg);
    delete static_cast<Task*>(arg);

    const int fps = t.fps_default;
    const int reap_ms = REAPPLY_MS;
    LOGI("worker up, target=%d, reapply=%dms (compiled)", fps, reap_ms);
    if (fps <= 0 || fps > 240) {
        LOGE("invalid target fps: %d", fps);
        return nullptr;
    }

    void* h = wait_for_il2cpp(120);
    if (!h) { LOGE("libil2cpp.so not loaded after 120s, give up"); return nullptr; }
    if (!load_api(h)) { LOGE("il2cpp API symbols incomplete (protected/renamed?)"); return nullptr; }
    LOGI("il2cpp API resolved");

    // so 进 maps 不等于 il2cpp_init 完成；等固定窗口再访问 VM API。
    if (START_DELAY_MS > 0) usleep(START_DELAY_MS * 1000);

    Il2CppDomain* domain = nullptr;
    for (int i = 0; i < 120; ++i) {
        domain = p_domain_get();
        if (domain) break;
        usleep(500000);
    }
    if (!domain) { LOGE("il2cpp domain not ready"); return nullptr; }
    p_thread_attach(domain);
    LOGI("thread attached to il2cpp domain");

    Il2CppMethod* setter = nullptr;
    for (int i = 0; i < 120; ++i) {
        setter = find_setter(domain);
        if (setter) break;
        usleep(500000);
    }
    if (!setter) { LOGE("set_targetFrameRate not found"); return nullptr; }

    if (!invoke_setter(setter, fps)) return nullptr;
    LOGI("called Application.set_targetFrameRate(%d) via il2cpp API", fps);

    // 游戏写回目标帧率时，用引擎自己的 setter 调用回来，仍然不 patch 任何代码。
    if (reap_ms > 0) {
        long calls = 0;
        for (;;) {
            sleep_ms(reap_ms);
            if (!invoke_setter(setter, fps)) break;
            if (++calls % 200 == 0) LOGI("reapplied %ld times (target=%d)", calls, fps);
        }
    }
    return nullptr;
}

void fps_worker_start(int fps_default) {
    auto* t = new Task{fps_default};
    pthread_t tid;
    if (pthread_create(&tid, nullptr, run, t) == 0) pthread_detach(tid);
    else delete t;
}
