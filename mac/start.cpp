// PoB2-ZH launcher for Apple Silicon.
// Based on the loading model of PathOfBuilding-Mac (MIT, Steven Schmid).
// The content-addressed runtime lives separately from the user's builds.
#include <cstdio>
#include <cstdlib>
#include <fstream>
#include <string>
#include <filesystem>
#include <stdexcept>
#include <vector>
#include <cerrno>
#include <unistd.h>
#include <dlfcn.h>
#include <mach-o/dyld.h>
#include <sys/clonefile.h>
namespace fs = std::filesystem;
static void env(const char *key, const std::string &value) {
    if (setenv(key,value.c_str(),1) != 0) throw std::runtime_error(key);
}
static void *lib(const fs::path &p) {
    void *h = dlopen(p.c_str(),RTLD_LAZY | RTLD_GLOBAL);
    if (!h) throw std::runtime_error(dlerror());
    return h;
}
static void seedExamples(const fs::path &src, const fs::path &support) {
    if (!fs::is_directory(src)) return;
    const fs::path builds = support / "Path of Building (PoE2)" / "Builds";
    const fs::path marker = support / ".examples-seeded";
    if (fs::exists(marker)) return;
    fs::create_directories(builds);
    for (auto &file : fs::directory_iterator(src)) {
        if (file.is_regular_file() && file.path().extension()==".xml")
            fs::copy_file(file.path(), builds/file.path().filename(), fs::copy_options::skip_existing);
    }
    std::ofstream(marker) << "1\n";
}
static fs::path makeRuntime(const fs::path &res, const fs::path &support) {
    std::string revision;
    std::ifstream(res/"runtime-id") >> revision;
    if (revision.size()!=32 || revision.find_first_not_of("0123456789abcdef")!=std::string::npos)
        throw std::runtime_error("Missing PoB runtime ID.");
    auto folder=support/"Runtime";
    fs::create_directories(folder);
    auto dest=folder/revision;
    if (fs::is_regular_file(dest/"Launch.lua")) return dest;
    std::string pattern=(folder/".staging-XXXXXX").string();
    if (!mkdtemp(pattern.data())) throw std::runtime_error("Failed to prepare PoB runtime directory.");
    auto tmp=fs::path(pattern);
    try {
        // APFS clones are copy-on-write. Older volumes get a regular copy.
        if (clonefile((res/"src").c_str(),(tmp/"src").c_str(),0)!=0)
            fs::copy(res/"src",tmp/"src",fs::copy_options::recursive|fs::copy_options::overwrite_existing);
        if (!fs::is_regular_file(tmp/"src"/"Launch.lua")) throw std::runtime_error("Incomplete Lua runtime.");
        std::error_code ec;
        fs::rename(tmp/"src",dest,ec);
        if(ec && !fs::is_regular_file(dest/"Launch.lua")) throw std::runtime_error(ec.message());
    } catch (...) {
        std::error_code ignored;
        fs::remove_all(tmp,ignored);
        throw;
    }
    std::error_code ignored;
    fs::remove_all(tmp,ignored);
    return dest;
}
int main() try {
    uint32_t n=0;
    _NSGetExecutablePath(nullptr,&n);
    std::vector<char> exec(n+1);
    if (_NSGetExecutablePath(exec.data(),&n)!=0) throw std::runtime_error("Cannot determine executable location.");
    const auto bin=fs::canonical(exec.data()).parent_path();
    const auto res=bin.parent_path()/"Resources";
    const char *home=getenv("HOME");
    if (!home || !*home) throw std::runtime_error("Missing home directory.");
    const auto support=fs::path(home)/"Library/Application Support/PoB2-ZH";
    const auto src=makeRuntime(res,support);
    seedExamples(res/"Examples",support);
    env("POB_MAC_USER_DIR",support);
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
    std::string entry=(src/"mac_entry.lua").string();
    char *args[]={entry.data(),nullptr};
    return run(1,args);
} catch(const std::exception &e) {
    std::fprintf(stderr,"PoB2-ZH: %s\n",e.what());
    return 1;
}
