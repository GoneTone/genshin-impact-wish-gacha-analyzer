#include "single_instance.h"

#include <windows.h>

#include <cstdint>
#include <cwchar>
#include <string>
#include <vector>

namespace {

// 須與 win32_window.cpp 的 kWindowClassName 相同。
constexpr const wchar_t kRunnerWindowClassName[] =
    L"FLUTTER_RUNNER_WIN32_WINDOW";

constexpr const wchar_t kMutexNamePrefix[] =
    L"Local\\FlutterRunnerSingleInstance-";

constexpr DWORD kMaxPathChars = 32768;

constexpr ULONGLONG kHiddenWaitMs = 10000;
constexpr DWORD kHiddenPollMs = 100;

// 轉成長路徑並轉小寫，讓大小寫不同或 8.3 短路徑啟動的同一個 exe 得到同一把鍵。
std::wstring NormalizePath(const std::wstring& path) {
  std::vector<wchar_t> buffer(kMaxPathChars);
  DWORD length = ::GetLongPathNameW(path.c_str(), buffer.data(), kMaxPathChars);
  std::wstring result = (length > 0 && length < kMaxPathChars)
                            ? std::wstring(buffer.data(), length)
                            : path;
  if (!result.empty()) {
    ::CharLowerBuffW(result.data(), static_cast<DWORD>(result.size()));
  }
  return result;
}

std::wstring CurrentExeKey() {
  std::vector<wchar_t> buffer(kMaxPathChars);
  DWORD length =
      ::GetModuleFileNameW(nullptr, buffer.data(), kMaxPathChars);
  if (length == 0 || length >= kMaxPathChars) {
    return L"";
  }
  return NormalizePath(std::wstring(buffer.data(), length));
}

std::wstring ProcessExeKey(DWORD pid) {
  HANDLE process =
      ::OpenProcess(PROCESS_QUERY_LIMITED_INFORMATION, FALSE, pid);
  if (process == nullptr) {
    return L"";
  }
  std::vector<wchar_t> buffer(kMaxPathChars);
  DWORD length = kMaxPathChars;
  BOOL ok = ::QueryFullProcessImageNameW(process, 0, buffer.data(), &length);
  ::CloseHandle(process);
  if (!ok || length == 0) {
    return L"";
  }
  return NormalizePath(std::wstring(buffer.data(), length));
}

// FNV-1a 64 位元；mutex 名稱有長度上限，不能直接放完整路徑。
std::wstring HashKey(const std::wstring& key) {
  uint64_t hash = 14695981039346656037ull;
  for (wchar_t ch : key) {
    hash ^= static_cast<uint16_t>(ch);
    hash *= 1099511628211ull;
  }
  wchar_t hex[17];
  swprintf_s(hex, L"%016llx", static_cast<unsigned long long>(hash));
  return hex;
}

struct FindContext {
  const std::wstring* exe_key;
  DWORD self_pid;
  HWND found;
};

BOOL CALLBACK FindRunnerWindow(HWND hwnd, LPARAM lparam) {
  auto* context = reinterpret_cast<FindContext*>(lparam);
  wchar_t class_name[64];
  if (::GetClassNameW(hwnd, class_name, 64) == 0 ||
      wcscmp(class_name, kRunnerWindowClassName) != 0) {
    return TRUE;
  }
  DWORD pid = 0;
  ::GetWindowThreadProcessId(hwnd, &pid);
  if (pid == 0 || pid == context->self_pid) {
    return TRUE;
  }
  std::wstring key = ProcessExeKey(pid);
  if (key.empty() ||
      ::CompareStringOrdinal(key.c_str(), static_cast<int>(key.size()),
                             context->exe_key->c_str(),
                             static_cast<int>(context->exe_key->size()),
                             TRUE) != CSTR_EQUAL) {
    return TRUE;
  }
  context->found = hwnd;
  return FALSE;
}

}  // namespace

bool HandOffToRunningInstance() {
  const std::wstring exe_key = CurrentExeKey();
  if (exe_key.empty()) {
    return false;
  }

  const std::wstring mutex_name = kMutexNamePrefix + HashKey(exe_key);
  HANDLE mutex = ::CreateMutexW(nullptr, FALSE, mutex_name.c_str());
  const DWORD error = ::GetLastError();
  // 系統管理員身分開的那份建立的 mutex，一般權限開不了，會回拒絕存取，也算已有一份。
  const bool already_running =
      (mutex != nullptr && error == ERROR_ALREADY_EXISTS) ||
      (mutex == nullptr && error == ERROR_ACCESS_DENIED);
  // 只要照常啟動，handle 就刻意不關、持有到行程結束由系統釋放：舊的那份結束後由這份接手，
  // 之後再開仍會被擋下。
  if (!already_running) {
    return false;
  }

  FindContext context{&exe_key, ::GetCurrentProcessId(), nullptr};
  ::EnumWindows(FindRunnerWindow, reinterpret_cast<LPARAM>(&context));
  if (context.found == nullptr) {
    // 例如軟體內更新時舊版正在關閉：照常啟動，不能讓 App 打不開。
    return false;
  }
  // 隱藏可能是首份還在還原視窗狀態（強制顯示會破壞最大化還原），也可能是關閉中或啟動卡住，
  // 所以只等它自己顯示；視窗消失或等太久就照常啟動。
  const ULONGLONG deadline = ::GetTickCount64() + kHiddenWaitMs;
  while (!::IsWindowVisible(context.found)) {
    if (!::IsWindow(context.found) || ::GetTickCount64() >= deadline) {
      return false;
    }
    ::Sleep(kHiddenPollMs);
  }
  if (::IsIconic(context.found)) {
    ::ShowWindow(context.found, SW_RESTORE);
  }
  ::SetForegroundWindow(context.found);
  if (mutex != nullptr) {
    ::CloseHandle(mutex);
  }
  return true;
}
