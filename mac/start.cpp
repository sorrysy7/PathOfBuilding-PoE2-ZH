// PoB2-ZH launcher for Apple Silicon.
// Based on the loading model of PathOfBuilding-Mac (MIT, Steven Schmid).
// The content-addressed runtime lives separately from the user's builds.
#include <cstdio>
#include <cstdlib>

#include <string>
#include <filesystem>
#include <stdexcept>
#include <vector>
#include <cerrno>
#include <unistd.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>

namespace fs = std::filesystem;
static void env(const char *key, const std::string &value) {
    if (setenv(key,value.c_str(),1) != 0) throw std::runtime_error(key);
}
static void *lib(const fs::path &p) {
    void *h = dlopen(p.c_str(),RTLD_LAZY | RTLD_GLOBAL);
    if (!h) throw std::runtime_error(dlerror());
    return h;
}
int main() try {
    uint32_t n=0;
    _NSGetExecutablePath(nullptr,&n);
    std::vector<char> exec(n+1);
    if (_NSGetExecutablePath(exec.data(),&n)!=0) throw std::runtime_error("Cannot determine executable location.");
    const auto bin=fs::canonical(exec.data()).parent_path();
    const auto res=bin.parent_path()/"Resources";
    const char *runtime=getenv("POB2_RUNTIME");
    if (!runtime || !*runtime || !getenv("POB2_PROFILE"))
        throw std::runtime_error("Please use the PoB2-ZH launcher.");
    const auto src=fs::path(runtime);
    env("POB_MAC_USER_DIR",getenv("POB2_PROFILE"));
    env("SG_BASE_PATH",res);
    env("POB_MAC_VERSION","dev");
    env("SSL_CERT_FILE",res/"cacert.pem");
    env("LUA_PATH",(src/"?.lua").string()+";"+(src/"?/init.lua").string()+";"+(src/"lua/?.lua").string()+";"+(src/"lua/?/init.lua").string()+";"+(res/"lua/?.lua").string()+";"+(res/"lua/?/init.lua").string());
    env("LUA_CPATH",(bin/"?.dylib").string());
    lib(bin/"libGLESv2.dylib");
    lib(bin/"libEGL.dylib");
    auto sg=lib(bin/"libSimpleGraphic.dylib");
    auto run=reinterpret_cast<int (*)(int,char**)>(dlsym(sg,"RunLuaFileAsWin"));
    if (!run) throw std::runtime_error(dlerror());
    std::string entry=(src/"Launch.lua").string();
    char *args[]={entry.data(),nullptr};
    return run(1,args);
} catch(const std::exception &e) {
    std::fprintf(stderr,"PoB2-ZH: %s\n",e.what());
    return 1;
}
