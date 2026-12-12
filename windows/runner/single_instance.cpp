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
constexpr ULONGLONG kNoWindowGraceMs = 1500;
constexpr DWORD kPollMs = 100;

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

// 自己與對方都用同一支 API 取路徑，subst 磁碟、junction 等啟動方式才會得到一致的鍵。
std::wstring ImageKey(HANDLE process) {
  std::vector<wchar_t> buffer(kMaxPathChars);
  DWORD length = kMaxPathChars;
  if (!::QueryFullProcessImageNameW(process, 0, buffer.data(), &length) ||
      length == 0) {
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
  std::wstring key = ImageKey(process);
  ::CloseHandle(process);
  return key;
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

BOOL CALLBACK FindRunnerWindowProc(HWND hwnd, LPARAM lparam) {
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

HWND FindRunnerWindow(const std::wstring& exe_key) {
  FindContext context{&exe_key, ::GetCurrentProcessId(), nullptr};
  ::EnumWindows(FindRunnerWindowProc, reinterpret_cast<LPARAM>(&context));
  return context.found;
}

}  // namespace

UINT SingleInstanceActivateMessage() {
  static const UINT message =
      ::RegisterWindowMessageW(L"FlutterRunnerSingleInstanceActivate");
  return message;
}

void AllowSingleInstanceActivation(HWND hwnd) {
  ::ChangeWindowMessageFilterEx(hwnd, SingleInstanceActivateMessage(),
                                MSGFLT_ALLOW, nullptr);
}

void ActivateRunnerWindow(HWND hwnd) {
  if (::IsIconic(hwnd)) {
    ::ShowWindow(hwnd, SW_RESTORE);
  }
  ::SetForegroundWindow(hwnd);
}

bool HandOffToRunningInstance(std::string* fallback_reason) {
  const std::wstring exe_key = ImageKey(::GetCurrentProcess());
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

  // 首份建立 mutex 後要再過一下才建立視窗（同時連點兩次時常落在這段），先給一段寬限；
  // 仍找不到多半是舊的那份正在關閉（例如軟體內更新），照常啟動，不能讓 App 打不開。
  HWND window = nullptr;
  const ULONGLONG grace_deadline = ::GetTickCount64() + kNoWindowGraceMs;
  while ((window = FindRunnerWindow(exe_key)) == nullptr) {
    if (::GetTickCount64() >= grace_deadline) {
      *fallback_reason = "no-window";
      return false;
    }
    ::Sleep(kPollMs);
  }
  // 隱藏可能是首份還在還原視窗狀態（強制顯示會破壞最大化還原），也可能是關閉中或啟動卡住，
  // 所以只等它自己顯示；視窗消失或等太久就照常啟動。
  const ULONGLONG hidden_deadline = ::GetTickCount64() + kHiddenWaitMs;
  while (!::IsWindowVisible(window)) {
    if (!::IsWindow(window)) {
      *fallback_reason = "window-gone";
      return false;
    }
    if (::GetTickCount64() >= hidden_deadline) {
      *fallback_reason = "hidden-timeout";
      return false;
    }
    ::Sleep(kPollMs);
  }
  DWORD window_pid = 0;
  ::GetWindowThreadProcessId(window, &window_pid);
  ::AllowSetForegroundWindow(window_pid);
  ::PostMessageW(window, SingleInstanceActivateMessage(), 0, 0);
  if (mutex != nullptr) {
    ::CloseHandle(mutex);
  }
  return true;
}
