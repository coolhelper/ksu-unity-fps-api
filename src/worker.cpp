// 常驻 worker：通过 libil2cpp.so 导出的 C API 调用引擎自己的
// UnityEngine.Application.set_targetFrameRate(165)。
// 全程只做「函数调用」，不写游戏代码段、不改函数体、不写 Unity 全局变量。
#include <dlfcn.h>
#include <pthread.h>
#include <unistd.h>
#include <cstdio>
#include <cstring>
#include <cstdlib>
#include <cerrno>
#include <time.h>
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

// 等 libil2cpp.so 出现在 maps 里；轮询 /proc/self/maps 而不是 hook do_dlopen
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

// 找 UnityEngine.Application.set_targetFrameRate：
// 遍历 domain 里所有 assembly，直接试 class_from_name，省掉对 assembly 名称的依赖
static Il2CppMethod* find_setter(Il2CppDomain* domain) {
    size_t count = 0;
    const Il2CppAssembly** list = p_domain_get_assemblies(domain, &count);
    if (!list) return nullptr;
    for (size_t i = 0; i < count; ++i) {
        Il2CppImage* img = p_assembly_get_image(list[i]);
        if (!img) continue;
        Il2CppClass* klass = p_class_from_name(img, "UnityEngine", "Application");
        if (!klass) continue;
        // set_targetFrameRate(int) —— 1 个参数
        Il2CppMethod* m = p_class_get_method_from_name(klass, "set_targetFrameRate", 1);
        if (m) return m;
    }
    return nullptr;
}

// 返回 false 表示托管层抛了异常，调用方应停止重刷
static bool invoke_setter(Il2CppMethod* m, int fps) {
    void* args[] = { &fps };            // primitive 参数传值地址，无需装箱
    Il2CppObject* exc = nullptr;
    p_runtime_invoke(m, nullptr, args, &exc);   // 静态方法 obj=nullptr
    if (exc) { LOGE("runtime_invoke threw exception, stop reapply"); return false; }
    return true;
}

static int read_conf_int(const char* path, const char* key, int def) {
    FILE* f = fopen(path, "re");
    if (!f) return def;
    char line[256];
    int val = def;
    const size_t kl = strlen(key);
    while (fgets(line, sizeof(line), f)) {
        if (line[0] == '#' || strncmp(line, key, kl) != 0 || line[kl] != '=') continue;
        char* v = line + kl + 1;
        char* end = nullptr;
        long n = strtol(v, &end, 10);
        // 允许 0：REAPPLY_MS=0 表示只调用一次。
        if (end != v && n >= 0 && n <= 86400000L) val = (int)n;
        break;
    }
    fclose(f);
    return val;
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

    // CONF_PATH 编译进 worker.so 自身，不依赖即将被 dlclose 的宿主 so
    const int fps     = read_conf_int(CONF_PATH, "TARGET_FPS", t.fps_default);
    // 只读毫秒键；旧 conf 里的 REAPPLY_INTERVAL（秒）不再生效，
    // 找不到键时用内置默认 REAPPLY_MS
    const int reap_ms = read_conf_int(CONF_PATH, "REAPPLY_MS", REAPPLY_MS);
    LOGI("worker up, target=%d, reapply=%dms", fps, reap_ms);
    if (fps <= 0 || fps > 240) {
        LOGE("invalid target fps: %d", fps);
        return nullptr;
    }

    void* h = wait_for_il2cpp(120);
    if (!h) { LOGE("libil2cpp.so not loaded after 120s, give up"); return nullptr; }
    if (!load_api(h)) { LOGE("il2cpp API symbols incomplete (protected/renamed?)"); return nullptr; }
    LOGI("il2cpp API resolved");

    // so 刚进 maps 时 il2cpp_init 往往还没跑完，此时碰任何 VM API 都会
    // 触发 il2cpp 内部断言 -> abort()。UFU 的 delay 参数就是干这个的。
    int start_delay = read_conf_int(CONF_PATH, "START_DELAY_MS", START_DELAY_MS);
    if (start_delay > 0) usleep(start_delay * 1000);

    // 自建线程必须先 attach，然后才能调用 domain_get_assemblies /
    // class_from_name / runtime_invoke 等 VM API。顺序反了必崩。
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

    // 游戏若高频写回：用接近帧间隔的重复调用把值刷回来，
    // 仍然不 patch 任何写回指令、不写游戏内存。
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
