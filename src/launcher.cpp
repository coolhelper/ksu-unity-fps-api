// Zygisk 宿主模块（单 so 版）：pre 只判包名，post 起常驻 worker 线程
// worker 代码已编进本 so，因此不再 dlclose 模块库：线程代码段必须常驻。
#include <sys/types.h>   // 官方 zygisk.hpp 用到 dev_t / ino_t，需先包含
#include <zygisk.hpp>
#include <cstring>
#include <android/log.h>

#include "config.h"

using zygisk::Api;
using zygisk::AppSpecializeArgs;
using zygisk::ModuleBase;

// 同 so 内实现，见 worker.cpp；不再走 dlsym，也不需要导出符号
void fps_worker_start(int fps_default);

class Launcher : public ModuleBase {
public:
    void onLoad(Api* api, JNIEnv* env) override { api_ = api; env_ = env; }

    // zygote 刚 fork、尚未 specialize：此时 ART 未初始化，绝不能起线程
    void preAppSpecialize(AppSpecializeArgs* args) override {
        matched_ = match(args);
        // 不调用 DLCLOSE_MODULE_LIBRARY：本 so 内有常驻线程代码
    }

    // specialize 完成、已有正常 app 身份后才起线程（官方推荐时机）
    void postAppSpecialize(const AppSpecializeArgs*) override {
        if (!matched_) return;
        fps_worker_start(TARGET_FPS);
    }

private:
    // AppSpecializeArgs::nice_name 是 jstring&（官方 zygisk.hpp），不是 char*
    bool match(AppSpecializeArgs* args) {
        if (!args || !args->nice_name || !env_) return false;
        const char* n = env_->GetStringUTFChars(args->nice_name, nullptr);
        if (!n) return false;
        const size_t l = strlen(TARGET_PACKAGE);
        bool ok = false;
        if (l > 0 && strncmp(n, TARGET_PACKAGE, l) == 0) {
            ok = (n[l] == '\0' || n[l] == ':');   // 兼容 :remote 子进程
        }
        env_->ReleaseStringUTFChars(args->nice_name, n);
        return ok;
    }

    Api* api_ = nullptr;
    JNIEnv* env_ = nullptr;
    bool matched_ = false;
};

REGISTER_ZYGISK_MODULE(Launcher);
