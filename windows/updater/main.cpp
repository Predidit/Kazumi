// kazumi_update.exe --pid <pid> --app-dir <dir> --staging <dir>
// Replies READY or ERROR <message>, then swaps the directories after exit.

#include <windows.h>
#include <shellapi.h>

#include <cwchar>
#include <filesystem>
#include <string>
#include <system_error>

namespace fs = std::filesystem;

namespace {

constexpr DWORD kExitTimeoutMs = 60 * 1000;
constexpr ULONGLONG kRetryTimeoutMs = 30 * 1000;
constexpr DWORD kRetryIntervalMs = 250;
constexpr wchar_t kAppExe[] = L"kazumi.exe";
constexpr const wchar_t* kRequiredFiles[] = {
    L"kazumi.exe",
    L"flutter_windows.dll",
    L"data\\app.so",
};

struct Args {
  DWORD pid = 0;
  fs::path app_dir;
  fs::path staging;
};

std::string ToUtf8(const std::wstring& text) {
  const int size = ::WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
                                         static_cast<int>(text.size()),
                                         nullptr, 0, nullptr, nullptr);
  std::string result(size, '\0');
  ::WideCharToMultiByte(CP_UTF8, 0, text.c_str(),
                        static_cast<int>(text.size()), result.data(), size,
                        nullptr, nullptr);
  return result;
}

void Reply(const std::wstring& line) {
  const HANDLE out = ::GetStdHandle(STD_OUTPUT_HANDLE);
  if (out == nullptr || out == INVALID_HANDLE_VALUE) {
    return;
  }
  const std::string data = ToUtf8(line + L"\n");
  DWORD written = 0;
  ::WriteFile(out, data.data(), static_cast<DWORD>(data.size()), &written,
              nullptr);
}

fs::path FullPath(const wchar_t* path) {
  const DWORD size = ::GetFullPathNameW(path, 0, nullptr, nullptr);
  if (size == 0) {
    return {};
  }
  std::wstring result(size, L'\0');
  const DWORD length =
      ::GetFullPathNameW(path, size, result.data(), nullptr);
  result.resize(length);
  while (result.size() > 3 && result.back() == L'\\') {
    result.pop_back();
  }
  return result;
}

bool ParseArgs(Args& args) {
  int argc = 0;
  LPWSTR* argv = ::CommandLineToArgvW(::GetCommandLineW(), &argc);
  if (argv == nullptr) {
    return false;
  }
  bool valid = argc == 7;
  for (int i = 1; valid && i + 1 < argc; i += 2) {
    const std::wstring name = argv[i];
    if (name == L"--pid") {
      args.pid = std::wcstoul(argv[i + 1], nullptr, 10);
    } else if (name == L"--app-dir") {
      args.app_dir = FullPath(argv[i + 1]);
    } else if (name == L"--staging") {
      args.staging = FullPath(argv[i + 1]);
    } else {
      valid = false;
    }
  }
  ::LocalFree(argv);
  return valid && args.pid != 0 && !args.app_dir.empty() &&
         !args.staging.empty();
}

bool SamePath(const fs::path& a, const fs::path& b) {
  const std::wstring& x = a.native();
  const std::wstring& y = b.native();
  return ::CompareStringOrdinal(x.c_str(), static_cast<int>(x.size()),
                                y.c_str(), static_cast<int>(y.size()),
                                TRUE) == CSTR_EQUAL;
}

bool IsFile(const fs::path& path) {
  const DWORD attributes = ::GetFileAttributesW(path.c_str());
  return attributes != INVALID_FILE_ATTRIBUTES &&
         !(attributes & FILE_ATTRIBUTE_DIRECTORY);
}

bool Exists(const fs::path& path) {
  return ::GetFileAttributesW(path.c_str()) != INVALID_FILE_ATTRIBUTES;
}

std::wstring Validate(const Args& args) {
  if (!args.app_dir.has_filename() ||
      !SamePath(args.app_dir.parent_path(), args.staging.parent_path())) {
    return L"更新目录无效。";
  }
  if (!IsFile(args.app_dir / kAppExe)) {
    return L"安装目录中没有 kazumi.exe。";
  }
  for (const wchar_t* file : kRequiredFiles) {
    if (!IsFile(args.staging / file)) {
      return L"更新包缺少文件：" + std::wstring(file);
    }
  }
  return {};
}

DWORD MoveWithRetry(const fs::path& from, const fs::path& to) {
  const ULONGLONG deadline = ::GetTickCount64() + kRetryTimeoutMs;
  for (;;) {
    if (::MoveFileExW(from.c_str(), to.c_str(), 0)) {
      return ERROR_SUCCESS;
    }
    const DWORD error = ::GetLastError();
    const bool transient = error == ERROR_ACCESS_DENIED ||
                           error == ERROR_SHARING_VIOLATION ||
                           error == ERROR_LOCK_VIOLATION;
    if (!transient || ::GetTickCount64() >= deadline) {
      return error;
    }
    ::Sleep(kRetryIntervalMs);
  }
}

void RemoveTree(const fs::path& path, ULONGLONG timeout_ms) {
  const ULONGLONG deadline = ::GetTickCount64() + timeout_ms;
  for (;;) {
    std::error_code error;
    fs::remove_all(path, error);
    if (!error || ::GetTickCount64() >= deadline) {
      return;
    }
    ::Sleep(kRetryIntervalMs);
  }
}

fs::path OldSibling(const fs::path& app_dir) {
  const std::wstring prefix =
      L"." + app_dir.filename().native() + L".kazumi-old-";
  for (ULONGLONG id = ::GetTickCount64();; ++id) {
    fs::path candidate = app_dir.parent_path() / (prefix + std::to_wstring(id));
    if (!Exists(candidate)) {
      return candidate;
    }
  }
}

std::wstring ToLower(std::wstring text) {
  ::CharLowerBuffW(text.data(), static_cast<DWORD>(text.size()));
  return text;
}

// Keeps user files; binaries come only from the new version.
void CarryOverUserFiles(const fs::path& old_dir, const fs::path& app_dir) {
  WIN32_FIND_DATAW data;
  const HANDLE find =
      ::FindFirstFileW((old_dir / L"*").c_str(), &data);
  if (find == INVALID_HANDLE_VALUE) {
    return;
  }
  do {
    const std::wstring name = data.cFileName;
    if (name == L"." || name == L"..") {
      continue;
    }
    const std::wstring extension =
        ToLower(fs::path(name).extension().native());
    if (extension == L".exe" || extension == L".dll" ||
        Exists(app_dir / name)) {
      continue;
    }
    ::MoveFileExW((old_dir / name).c_str(), (app_dir / name).c_str(), 0);
  } while (::FindNextFileW(find, &data));
  ::FindClose(find);
}

void Launch(const fs::path& app_dir) {
  const fs::path exe = app_dir / kAppExe;
  std::wstring command = L"\"" + exe.native() + L"\"";
  STARTUPINFOW startup = {};
  startup.cb = sizeof(startup);
  PROCESS_INFORMATION process = {};
  if (::CreateProcessW(exe.c_str(), command.data(), nullptr, nullptr, FALSE,
                       0, nullptr, app_dir.c_str(), &startup, &process)) {
    ::CloseHandle(process.hThread);
    ::CloseHandle(process.hProcess);
  }
}

std::wstring SystemMessage(DWORD error) {
  LPWSTR buffer = nullptr;
  const DWORD length = ::FormatMessageW(
      FORMAT_MESSAGE_ALLOCATE_BUFFER | FORMAT_MESSAGE_FROM_SYSTEM |
          FORMAT_MESSAGE_IGNORE_INSERTS,
      nullptr, error, 0, reinterpret_cast<LPWSTR>(&buffer), 0, nullptr);
  std::wstring message = length > 0 ? std::wstring(buffer, length)
                                    : L"错误代码 " + std::to_wstring(error);
  ::LocalFree(buffer);
  while (!message.empty() &&
         (message.back() == L'\n' || message.back() == L'\r')) {
    message.pop_back();
  }
  return message;
}

void ShowFailure(const std::wstring& message) {
  ::MessageBoxW(nullptr, message.c_str(), L"Kazumi 更新失败",
                MB_OK | MB_ICONWARNING | MB_TOPMOST | MB_SETFOREGROUND);
}

int Swap(const Args& args) {
  const fs::path old_dir = OldSibling(args.app_dir);
  DWORD error = MoveWithRetry(args.app_dir, old_dir);
  if (error != ERROR_SUCCESS) {
    RemoveTree(args.staging, 0);
    Launch(args.app_dir);
    ShowFailure(L"已保留原版本。\n" + SystemMessage(error));
    return 1;
  }
  error = MoveWithRetry(args.staging, args.app_dir);
  if (error != ERROR_SUCCESS) {
    if (MoveWithRetry(old_dir, args.app_dir) != ERROR_SUCCESS) {
      ShowFailure(L"更新中断，请手动恢复。\n新版本：" +
                  args.staging.native() + L"\n原版本：" +
                  old_dir.native());
      return 1;
    }
    RemoveTree(args.staging, 0);
    Launch(args.app_dir);
    ShowFailure(L"已保留原版本。\n" + SystemMessage(error));
    return 1;
  }
  CarryOverUserFiles(old_dir, args.app_dir);
  Launch(args.app_dir);
  RemoveTree(old_dir, 10 * 1000);
  return 0;
}

}  // namespace

int APIENTRY wWinMain(_In_ HINSTANCE, _In_opt_ HINSTANCE, _In_ wchar_t*,
                      _In_ int) {
  Args args;
  if (!ParseArgs(args)) {
    Reply(L"ERROR 更新参数无效。");
    return 2;
  }
  const HANDLE app = ::OpenProcess(SYNCHRONIZE, FALSE, args.pid);
  if (app == nullptr) {
    Reply(L"ERROR 无法等待 Kazumi 退出。");
    return 1;
  }
  const std::wstring error = Validate(args);
  if (!error.empty()) {
    ::CloseHandle(app);
    Reply(L"ERROR " + error);
    return 1;
  }
  Reply(L"READY");

  const DWORD wait = ::WaitForSingleObject(app, kExitTimeoutMs);
  ::CloseHandle(app);
  if (wait != WAIT_OBJECT_0) {
    RemoveTree(args.staging, 0);
    ShowFailure(L"等待 Kazumi 退出超时，更新已取消。");
    return 1;
  }
  return Swap(args);
}
