// 星集控 · 引导看门狗（Stelarith Guard）v0.1 · 2026-12-02
//
// ── 它为什么存在 ───────────────────────────────────────────────────────────
// 主程序的 OTA 逻辑和主程序是同一份代码：一台卡在 0.6.80 的机器，OTA 模块也是
// 0.6.80 的。主程序崩了、旧到不认识新协议、或者 OTA 模块坏了，它自己升不动。
// 这个 exe 只做一件事 —— 查清单 → 下载 → 校验 → 替换 → 拉起，不含任何业务，
// 不依赖 Qt，自身几乎不变更。装一次，长期兜底。
//
// ── 与主程序的分工（不许越界）────────────────────────────────────────────
//   主程序 OTA：上课时段门、空闲窗口、考试避让、退避、回滚、托盘提示 —— 体验层。
//   Guard     ：**只在主程序长时间没上报版本 / 明确卡住时**出手，做最后一道。
//               v0.1 先实现"手动触发 + 单轮检查"，常驻自愈等 v0.2 再开（见 README）。
//
// ── v0.1 做到哪 ───────────────────────────────────────────────────────────
//   ✅ 读 guard.ini；单实例互斥；日志滚动
//   ✅ WinHTTP 拉 /api/ota/latest（带 Bearer 令牌）
//   ✅ 比对版本（三段数字，忽略 -rc 后缀）；下载 + BCrypt SHA256 校验
//   ✅ 停进程 → 备份 → 覆盖 → 拉起；失败退避
//   ⏳ v0.2：常驻服务模式、主程序心跳看护、失败回滚旧 exe
//   ⏳ v0.3：静默自替换（guard 自身升级走同一个清单）
//
// 构建：cmake -S . -B build && cmake --build build --config Release
#define WIN32_LEAN_AND_MEAN
#include <windows.h>
#include <winhttp.h>
#include <bcrypt.h>
#include <tlhelp32.h>
#include <winver.h>

#include <cstdarg>
#include <cstdio>
#include <cstring>
#include <string>
#include <vector>

#pragma comment(lib, "winhttp.lib")
#pragma comment(lib, "bcrypt.lib")

namespace {

constexpr wchar_t kMutexName[] = L"Global\\StelarithGuard_Singleton";
constexpr int kMaxLogBytes = 1024 * 1024;

std::wstring g_dir;      // guard.exe 所在目录
std::wstring g_logPath;

std::wstring widen(const std::string &s)
{
    if (s.empty()) return {};
    int n = MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), nullptr, 0);
    std::wstring w(n, L'\0');
    MultiByteToWideChar(CP_UTF8, 0, s.data(), int(s.size()), w.data(), n);
    return w;
}

std::string narrow(const std::wstring &w)
{
    if (w.empty()) return {};
    int n = WideCharToMultiByte(CP_UTF8, 0, w.data(), int(w.size()), nullptr, 0, nullptr, nullptr);
    std::string s(n, '\0');
    WideCharToMultiByte(CP_UTF8, 0, w.data(), int(w.size()), s.data(), n, nullptr, nullptr);
    return s;
}

/** 日志：guard.log，超过 1MB 轮转成 .1（只留一代，够排障、不撑爆教室机磁盘）。 */
void logf(const char *fmt, ...)
{
    FILE *f = nullptr;
    if (_wfopen_s(&f, g_logPath.c_str(), L"a, ccs=UTF-8") != 0 || !f) return;
    SYSTEMTIME st;
    GetLocalTime(&st);
    std::fprintf(f, "[%04d-%02d-%02d %02d:%02d:%02d] ", st.wYear, st.wMonth, st.wDay,
                 st.wHour, st.wMinute, st.wSecond);
    va_list ap;
    va_start(ap, fmt);
    std::vfprintf(f, fmt, ap);
    va_end(ap);
    std::fprintf(f, "\n");
    std::fclose(f);
    // 轮转放在写之后：先保证这条落盘，再决定要不要搬家
    WIN32_FILE_ATTRIBUTE_DATA fad{};
    if (GetFileAttributesExW(g_logPath.c_str(), GetFileExInfoStandard, &fad)
        && fad.nFileSizeLow > kMaxLogBytes) {
        std::wstring old = g_logPath + L".1";
        MoveFileExW(g_logPath.c_str(), old.c_str(), MOVEFILE_REPLACE_EXISTING);
    }
}

/** 极简 ini 读取：只有 [guard] 一节、key=value、忽略注释。 */
std::wstring iniValue(const std::wstring &path, const wchar_t *key, const wchar_t *defVal = L"")
{
    FILE *f = nullptr;
    if (_wfopen_s(&f, path.c_str(), L"r, ccs=UTF-8") != 0 || !f) return defVal;
    wchar_t line[2048];
    std::wstring out = defVal;
    const size_t klen = wcslen(key);
    while (fgetws(line, 2048, f)) {
        wchar_t *p = line;
        while (*p == L' ' || *p == L'\t') ++p;
        if (*p == L'#' || *p == L';' || *p == L'\0') continue;
        if (wcsncmp(p, key, klen) == 0) {
            wchar_t *eq = wcschr(p, L'=');
            if (!eq) continue;
            wchar_t *v = eq + 1;
            while (*v == L' ' || *v == L'\t') ++v;
            wchar_t *end = v + wcslen(v);
            while (end > v && (end[-1] == L'\n' || end[-1] == L'\r' || end[-1] == L' ')) --end;
            out.assign(v, end);
            break;
        }
    }
    std::fclose(f);
    return out;
}

/** 极简 JSON 取值：`"key":"value"` / `"key":123`。够取清单里的 version/url/sha256。 */
std::string jsonValue(const std::string &body, const char *key)
{
    std::string pat = std::string("\"") + key + "\":";
    size_t p = body.find(pat);
    if (p == std::string::npos) return {};
    p += pat.size();
    while (p < body.size() && (body[p] == ' ' || body[p] == '\t')) ++p;
    if (p >= body.size()) return {};
    if (body[p] == '"') {
        size_t e = body.find('"', p + 1);
        if (e == std::string::npos) return {};
        return body.substr(p + 1, e - p - 1);
    }
    size_t e = p;
    while (e < body.size() && body[e] != ',' && body[e] != '}' && body[e] != '\r' && body[e] != '\n') ++e;
    std::string v = body.substr(p, e - p);
    while (!v.empty() && (v.back() == ' ' || v.back() == '\t')) v.pop_back();
    return v;
}

/** HTTP GET（https，带可选 Bearer）。返回体写入 out；成功返回 200，否则 0。 */
DWORD httpGet(const std::wstring &url, const std::wstring &token, std::string *out)
{
    URL_COMPONENTS uc{};
    uc.dwStructSize = sizeof(uc);
    wchar_t host[512]{}, path[4096]{};
    uc.lpszHostName = host; uc.dwHostNameLength = 511;
    uc.lpszUrlPath = path;  uc.dwUrlPathLength = 4095;
    if (!WinHttpCrackUrl(url.c_str(), (DWORD)url.size(), 0, &uc)) {
        logf("URL 解析失败：%s", narrow(url).c_str());
        return 0;
    }
    HINTERNET ses = WinHttpOpen(L"StelarithGuard/0.1", WINHTTP_ACCESS_TYPE_DEFAULT_PROXY,
                                WINHTTP_NO_PROXY_NAME, WINHTTP_NO_PROXY_BYPASS, 0);
    if (!ses) { logf("WinHTTP 会话创建失败"); return 0; }
    HINTERNET con = WinHttpConnect(ses, host, uc.nPort, 0);
    if (!con) { WinHttpCloseHandle(ses); logf("WinHTTP 连接失败：%s", narrow(host).c_str()); return 0; }
    DWORD flags = (uc.nScheme == INTERNET_SCHEME_HTTPS) ? WINHTTP_FLAG_SECURE : 0;
    HINTERNET req = WinHttpOpenRequest(con, L"GET", path, nullptr, WINHTTP_NO_REFERER,
                                       WINHTTP_DEFAULT_ACCEPT_TYPES, flags);
    if (!req) {
        WinHttpCloseHandle(con); WinHttpCloseHandle(ses);
        logf("WinHTTP 建请求失败");
        return 0;
    }
    // 证书策略用系统默认（校验证书链）；不跳过吊销检查 —— 升级通道不为自己开口子。
    if (!token.empty()) {
        std::wstring hdr = L"Authorization: Bearer " + token;
        WinHttpAddRequestHeaders(req, hdr.c_str(), (DWORD)-1L, WINHTTP_ADDREQ_FLAG_ADD);
    }
    DWORD status = 0, len = sizeof(status);
    if (!WinHttpSendRequest(req, WINHTTP_NO_ADDITIONAL_HEADERS, 0, WINHTTP_NO_REQUEST_DATA, 0, 0, 0)
        || !WinHttpReceiveResponse(req, nullptr)) {
        logf("HTTP 请求失败：%d", int(GetLastError()));
        WinHttpCloseHandle(req); WinHttpCloseHandle(con); WinHttpCloseHandle(ses);
        return 0;
    }
    WinHttpQueryHeaders(req, WINHTTP_QUERY_STATUS_CODE | WINHTTP_QUERY_FLAG_NUMBER,
                        WINHTTP_HEADER_NAME_BY_INDEX, &status, &len, WINHTTP_NO_HEADER_INDEX);
    if (out) {
        DWORD avail = 0;
        do {
            avail = 0;
            if (!WinHttpQueryDataAvailable(req, &avail) || avail == 0) break;
            std::string buf(avail, '\0');
            DWORD got = 0;
            if (!WinHttpReadData(req, buf.data(), avail, &got) || got == 0) break;
            out->append(buf.data(), got);
            if (out->size() > 4 * 1024 * 1024) break;   // 清单不会超过 4MB
        } while (avail > 0);
    }
    WinHttpCloseHandle(req); WinHttpCloseHandle(con); WinHttpCloseHandle(ses);
    return status;
}

bool downloadTo(const std::wstring &url, const std::wstring &token, const std::wstring &destPath)
{
    std::string body;
    DWORD st = httpGet(url, token, &body);
    if (st != 200 || body.empty()) {
        logf("下载失败：HTTP %lu，字节 %zu", st, body.size());
        return false;
    }
    FILE *f = nullptr;
    if (_wfopen_s(&f, destPath.c_str(), L"wb") != 0 || !f) {
        logf("下载落盘失败：打不开 %s", narrow(destPath).c_str());
        return false;
    }
    size_t wr = std::fwrite(body.data(), 1, body.size(), f);
    std::fclose(f);
    if (wr != body.size()) {
        logf("下载落盘不完整：%zu/%zu", wr, body.size());
        return false;
    }
    return true;
}

/** SHA256（BCrypt，系统自带，不引 OpenSSL）。 */
std::string sha256OfFile(const std::wstring &path)
{
    FILE *f = nullptr;
    if (_wfopen_s(&f, path.c_str(), L"rb") != 0 || !f) return {};
    BCRYPT_ALG_HANDLE alg = nullptr;
    if (BCryptOpenAlgorithmProvider(&alg, BCRYPT_SHA256_ALGORITHM, nullptr, 0) != 0) {
        std::fclose(f);
        return {};
    }
    BCRYPT_HASH_HANDLE h = nullptr;
    BCryptCreateHash(alg, &h, nullptr, 0, nullptr, 0, 0);
    std::vector<unsigned char> buf(1 << 20);
    size_t n = 0;
    while ((n = std::fread(buf.data(), 1, buf.size(), f)) > 0)
        BCryptHashData(h, buf.data(), (ULONG)n, 0);
    std::fclose(f);
    unsigned char digest[32]{};
    BCryptFinishHash(h, digest, sizeof(digest), 0);
    BCryptDestroyHash(h);
    BCryptCloseAlgorithmProvider(alg, 0);
    static const char *hex = "0123456789abcdef";
    std::string out;
    for (unsigned char c : digest) { out += hex[c >> 4]; out += hex[c & 15]; }
    return out;
}

/** 三段数字比较：0.6.88 vs 0.6.80；后缀（-rc.1/-beta）不参与 —— 与主程序语义对齐。 */
int cmpVersion(const std::string &a, const std::string &b)
{
    int ai[3]{}, bi[3]{};
    auto parse = [](const std::string &s, int out[3]) {
        size_t i = 0;
        for (int k = 0; k < 3 && i < s.size(); ++k) {
            int v = 0;
            while (i < s.size() && s[i] >= '0' && s[i] <= '9') { v = v * 10 + (s[i] - '0'); ++i; }
            out[k] = v;
            if (i < s.size() && s[i] == '.') ++i;
            else break;
        }
    };
    parse(a, ai);
    parse(b, bi);
    for (int k = 0; k < 3; ++k) {
        if (ai[k] != bi[k]) return ai[k] < bi[k] ? -1 : 1;
    }
    return 0;
}

/** 读 exe 的 FileVersion（主程序 exe 有版本资源；取不到返回空串）。 */
std::string fileVersion(const std::wstring &path)
{
    DWORD dummy = 0;
    DWORD size = GetFileVersionInfoSizeW(path.c_str(), &dummy);
    if (!size) return {};
    std::vector<unsigned char> buf(size);
    if (!GetFileVersionInfoW(path.c_str(), 0, size, buf.data())) return {};
    VS_FIXEDFILEINFO *info = nullptr;
    UINT len = 0;
    if (!VerQueryValueW(buf.data(), L"\\", (void **)&info, &len) || !info) return {};
    char out[64];
    std::snprintf(out, sizeof(out), "%u.%u.%u",
                  (info->dwFileVersionMS >> 16) & 0xffff,
                  info->dwFileVersionMS & 0xffff,
                  (info->dwFileVersionLS >> 16) & 0xffff);
    return out;
}

void killProcessByName(const std::wstring &name)
{
    HANDLE snap = CreateToolhelp32Snapshot(TH32CS_SNAPPROCESS, 0);
    if (snap == INVALID_HANDLE_VALUE) return;
    PROCESSENTRY32W pe{};
    pe.dwSize = sizeof(pe);
    if (Process32FirstW(snap, &pe)) {
        do {
            if (_wcsicmp(pe.szExeFile, name.c_str()) == 0) {
                HANDLE p = OpenProcess(PROCESS_TERMINATE, FALSE, pe.th32ProcessID);
                if (p) {
                    TerminateProcess(p, 0);
                    CloseHandle(p);
                    logf("已停止进程 %ls（PID %lu）", pe.szExeFile, pe.th32ProcessID);
                }
            }
        } while (Process32NextW(snap, &pe));
    }
    CloseHandle(snap);
}

bool deploy(const std::wstring &pkgPath, const std::wstring &target, const std::wstring &procName)
{
    // 备份：覆盖前留一份，v0.2 的回滚要用它（v0.1 先只管留档）
    std::wstring bak = target + L".guard-bak";
    CopyFileW(target.c_str(), bak.c_str(), FALSE);
    killProcessByName(procName);
    Sleep(1500);   // 让主程序退出、句柄释放（Windows 覆盖运行中 exe 必失败）
    for (int i = 0; i < 10; ++i) {
        if (CopyFileW(pkgPath.c_str(), target.c_str(), FALSE)) {
            logf("已覆盖主程序：%s", narrow(target).c_str());
            STARTUPINFOW si{};
            si.cb = sizeof(si);
            PROCESS_INFORMATION pi{};
            std::wstring dir = target.substr(0, target.find_last_of(L"\\/"));
            if (CreateProcessW(target.c_str(), nullptr, nullptr, nullptr, FALSE,
                               0, nullptr, dir.c_str(), &si, &pi)) {
                CloseHandle(pi.hThread);
                CloseHandle(pi.hProcess);
                logf("已拉起新版本");
                return true;
            }
            logf("拉起失败：%d", int(GetLastError()));
            return false;
        }
        Sleep(1000);
    }
    logf("覆盖失败（重试 10 次仍被占用）：%s", narrow(target).c_str());
    return false;
}

} // namespace

int wmain(int argc, wchar_t **argv)
{
    wchar_t exePath[MAX_PATH]{};
    GetModuleFileNameW(nullptr, exePath, MAX_PATH);
    g_dir = std::wstring(exePath).substr(0, std::wstring(exePath).find_last_of(L"\\/"));
    g_logPath = g_dir + L"\\guard.log";

    HANDLE mtx = CreateMutexW(nullptr, TRUE, kMutexName);
    if (!mtx || GetLastError() == ERROR_ALREADY_EXISTS) {
        logf("已有一个 guard 实例在跑，本次退出");
        return 2;
    }

    std::wstring ini = g_dir + L"\\guard.ini";
    std::wstring base = iniValue(ini, L"base", L"https://control.245959623.xyz");
    std::wstring product = iniValue(ini, L"product", L"agent");
    std::wstring channel = iniValue(ini, L"channel", L"stable");
    std::wstring token = iniValue(ini, L"token", L"");
    std::wstring target = iniValue(ini, L"target", L"C:\\Program Files\\Stelarith\\stelarith-agent-qt.exe");
    std::wstring procName = iniValue(ini, L"processName", L"stelarith-agent-qt.exe");
    int intervalSec = _wtoi(iniValue(ini, L"intervalSec", L"600").c_str());
    if (intervalSec < 60) intervalSec = 60;

    logf("Stelarith Guard v0.1 启动：target=%s channel=%s", narrow(target).c_str(), narrow(channel).c_str());

    // --once：跑一轮就退出（部署验收 / 计划任务用）。不带参数则常驻。
    bool once = (argc > 1 && wcscmp(argv[1], L"--once") == 0);

    int failCount = 0;
    for (;;) {
        std::string cur = fileVersion(target);
        std::wstring url = base + L"/api/ota/latest?product=" + product + L"&channel=" + channel;
        std::string body;
        DWORD st = httpGet(url, token, &body);
        if (st != 200) {
            logf("查清单失败：HTTP %lu", st);
            failCount++;
        } else if (!jsonValue(body, "ok").empty() && jsonValue(body, "ok") == "true") {
            // latest 是嵌一层对象：直接全文找 version/url/sha256（清单体积很小）
            std::string ver = jsonValue(body, "version");
            std::string dl = jsonValue(body, "url");
            std::string sha = jsonValue(body, "sha256");
            if (ver.empty() || dl.empty() || sha.size() != 64) {
                logf("清单字段不全（version=%s sha=%zu）—— 本轮跳过", ver.c_str(), sha.size());
            } else if (cmpVersion(ver, cur) <= 0) {
                logf("已最新：本机 v%s，云端 v%s", cur.c_str(), ver.c_str());
                failCount = 0;
            } else {
                logf("发现新版 v%s（本机 v%s），开始下载", ver.c_str(), cur.c_str());
                std::wstring pkgDir = g_dir + L"\\pkg";
                CreateDirectoryW(pkgDir.c_str(), nullptr);
                std::wstring pkg = pkgDir + L"\\stelarith-agent-setup-" + widen(ver) + L".exe";
                if (downloadTo(widen(dl), token, pkg)) {
                    std::string got = sha256OfFile(pkg);
                    if (_stricmp(got.c_str(), sha.c_str()) != 0) {
                        logf("sha256 不匹配：期望 %s 实际 %s —— 丢弃，绝不执行", sha.c_str(), got.c_str());
                        DeleteFileW(pkg.c_str());
                        failCount++;
                    } else if (deploy(pkg, target, procName)) {
                        failCount = 0;
                        if (once) { logf("--once 完成，退出"); return 0; }
                    } else {
                        failCount++;
                    }
                } else {
                    failCount++;
                }
            }
        } else {
            logf("清单不可用（云端无发布 / 鉴权失败）：HTTP %lu", st);
            failCount++;
        }

        if (once) {
            logf("--once 完成（失败计数 %d），退出", failCount);
            return failCount == 0 ? 0 : 1;
        }
        int wait = intervalSec;
        if (failCount > 0) {
            int shift = failCount > 4 ? 4 : failCount;
            wait = intervalSec << shift;                 // 2^n 退避
            if (wait > 3600) wait = 3600;
        }
        Sleep(DWORD(wait) * 1000);
    }
    return 0;
}
