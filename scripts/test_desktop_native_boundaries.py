"""Run exact production C++ function bodies with OS/Flutter boundary stubs.

These host unit tests never load the core or touch user data. They do not replace
Windows/Linux application builds or device tests.
"""
from pathlib import Path
import shutil
import subprocess
import tempfile
import unittest

ROOT = Path(__file__).resolve().parent.parent


def function(path, signature):
    source = (ROOT / path).read_text()
    start = source.index(signature)
    opening = source.index('{', start)
    depth, end = 1, opening + 1
    while depth:
        depth += (source[end] == '{') - (source[end] == '}')
        end += 1
    return source[start:end]


COMMON = r'''
#include <cassert>
#include <cstdlib>
#include <cstring>
#include <memory>
#include <stdexcept>
#include <string>
#include <vector>
'''


class DesktopNativeBoundariesTest(unittest.TestCase):
    @classmethod
    def setUpClass(cls):
        cls.compiler = shutil.which('c++') or shutil.which('clang++')
        if cls.compiler is None:
            raise unittest.SkipTest('A host C++ compiler is required for native boundary tests')

    def run_cpp(self, source, standard='c++17'):
        with tempfile.TemporaryDirectory(prefix='jasmine-native-unit-') as directory:
            root = Path(directory)
            file, output = root / 'test.cc', root / 'test'
            file.write_text(COMMON + source)
            compiled = subprocess.run(
                [self.compiler, f'-std={standard}', '-pthread', str(file), '-o', str(output)],
                capture_output=True, text=True, timeout=30)
            self.assertEqual(compiled.returncode, 0, compiled.stderr)
            executed = subprocess.run([str(output)], capture_output=True, text=True, timeout=10)
            self.assertEqual(executed.returncode, 0, executed.stdout + executed.stderr)

    def test_font_change_before_engine_creation_and_after_disposal(self):
        handler = function('windows/runner/flutter_window.cpp', 'LRESULT\nFlutterWindow::MessageHandler(')
        self.run_cpp(r'''
#include <optional>
using HWND = void*;
using LRESULT = long;
using UINT = unsigned int;
using WPARAM = unsigned long;
using LPARAM = long;
const UINT WM_FONTCHANGE = 29;
class Win32Window {
public:
  LRESULT MessageHandler(HWND, UINT, WPARAM, LPARAM) noexcept { return 42; }
};
struct Engine { int reloads = 0; void ReloadSystemFonts() { reloads++; } };
struct Controller {
  Engine state;
  bool ready = true;
  std::optional<LRESULT> handled;
  Engine* engine() { return ready ? &state : nullptr; }
  std::optional<LRESULT> HandleTopLevelWindowProc(HWND, UINT, WPARAM, LPARAM) { return handled; }
};
class FlutterWindow : public Win32Window {
public:
  std::unique_ptr<Controller> flutter_controller_;
  LRESULT MessageHandler(HWND, UINT, WPARAM, LPARAM) noexcept;
};
''' + handler + r'''
int main() {
  FlutterWindow window;
  assert(window.MessageHandler(nullptr, WM_FONTCHANGE, 0, 0) == 42);
  window.flutter_controller_ = std::make_unique<Controller>();
  window.flutter_controller_->ready = false;
  assert(window.MessageHandler(nullptr, WM_FONTCHANGE, 0, 0) == 42);
  window.flutter_controller_->ready = true;
  assert(window.MessageHandler(nullptr, WM_FONTCHANGE, 0, 0) == 42);
  assert(window.flutter_controller_->state.reloads == 1);
  window.flutter_controller_->handled = 99;
  assert(window.MessageHandler(nullptr, WM_FONTCHANGE, 0, 0) == 99);
  assert(window.flutter_controller_->state.reloads == 1);
  window.flutter_controller_.reset();
  assert(window.MessageHandler(nullptr, WM_FONTCHANGE, 0, 0) == 42);
}
''')

    def test_optional_dpi_lookup_releases_loaded_library(self):
        enable = function('windows/runner/win32_window.cpp', 'void EnableFullDpiSupportIfAvailable(')
        self.run_cpp(r'''
using HWND = void*;
using HMODULE = void*;
using BOOL = int;
using EnableNonClientDpiScaling = BOOL(HWND);
bool library_available = true, function_available = false;
int loads = 0, frees = 0, calls = 0;
HMODULE LoadLibraryA(const char*) {
  loads++; return library_available ? reinterpret_cast<void*>(1) : nullptr;
}
BOOL enable_dpi(HWND) { calls++; return 1; }
EnableNonClientDpiScaling* GetProcAddress(HMODULE, const char*) {
  return function_available ? &enable_dpi : nullptr;
}
void FreeLibrary(HMODULE library) {
  assert(library != nullptr);
  assert(!function_available || calls == 1);
  frees++;
}
''' + enable + r'''
int main() {
  EnableFullDpiSupportIfAvailable(nullptr);
  assert(loads == 1 && frees == 1 && calls == 0);
  function_available = true;
  EnableFullDpiSupportIfAvailable(nullptr);
  assert(loads == 2 && frees == 2 && calls == 1);
  library_available = false;
  EnableFullDpiSupportIfAvailable(nullptr);
  assert(loads == 3 && frees == 2 && calls == 1);
}
''')

    def test_windows_bridge_rejects_bad_arguments_and_null_response(self):
        invoke = function('windows/runner/methods_plugin.cpp', 'void InvokeThread(')
        handle = function('windows/runner/methods_plugin.cpp', 'void MethodsPlugin::HandleMethodCall(')
        self.run_cpp(r'''
#include <thread>
#include <variant>
struct ResultState {
  int success = 0, errors = 0, unsupported = 0;
  bool throw_success = false;
  std::string code, value;
};
namespace flutter {
using EncodableValue = std::variant<std::monostate, int, std::string>;
template<class T> struct MethodResult {
  ResultState& state;
  explicit MethodResult(ResultState& s) : state(s) {}
  void Success(const T& v) {
    if (state.throw_success) throw std::runtime_error("callback failure");
    state.success++; state.value = std::get<std::string>(v);
  }
  void Error(const std::string& code, const std::string&) { state.errors++; state.code = code; }
  void NotImplemented() { state.unsupported++; }
};
template<class T> struct MethodCall {
  std::string name;
  const T* args;
  const std::string& method_name() const { return name; }
  const T* arguments() const { return args; }
};
}
using Value = flutter::EncodableValue;
using Result = flutter::MethodResult<Value>;
int calls = 0, frees = 0;
bool null_response = false;
char* invoke_ffi(const char*) { calls++; return null_response ? nullptr : strdup("fixture response"); }
void free_str_ffi(char* value) { assert(value); frees++; free(value); }
class MethodsPlugin {
public:
  void HandleMethodCall(const flutter::MethodCall<Value>&, std::unique_ptr<Result>);
};
''' + invoke + '\n' + handle + r'''
int main() {
  MethodsPlugin plugin;
  Value wrong = 42;
  for (const Value* args : {static_cast<const Value*>(nullptr), static_cast<const Value*>(&wrong)}) {
    ResultState state;
    plugin.HandleMethodCall({"invoke", args}, std::make_unique<Result>(state));
    assert(state.errors == 1 && state.code == "invalid_arguments" && calls == 0);
  }
  ResultState empty;
  null_response = true;
  InvokeThread("{}", std::make_unique<Result>(empty));
  assert(empty.errors == 1 && empty.code == "native_error" && frees == 0);
  null_response = false;
  ResultState ok;
  InvokeThread("{}", std::make_unique<Result>(ok));
  assert(ok.success == 1 && ok.value == "fixture response" && frees == 1);
  ResultState callback;
  callback.throw_success = true;
  try { InvokeThread("{}", std::make_unique<Result>(callback)); assert(false); }
  catch (const std::runtime_error&) {}
  assert(frees == 2);
}
''')

    def test_windows_data_path_preserves_location_and_handles_long_unicode_paths(self):
        conversion = function('windows/runner/utils.cpp', 'std::string Utf8FromUtf16(')
        path = function('windows/runner/utils.cpp', 'std::string GetApplicationDataPath(')
        self.run_cpp(r'''
#include <codecvt>
#include <locale>
using DWORD = unsigned long;
const int CP_UTF8 = 65001, WC_ERR_INVALID_CHARS = 128;
std::wstring cwd;
bool fail_size = false, fail_read = false, changed_size = false, fail_convert = false;
DWORD GetCurrentDirectoryW(DWORD size, wchar_t* out) {
  if (!size) return fail_size ? 0 : cwd.size() + 1;
  if (fail_read) return 0;
  if (changed_size) return size + 5;
  assert(size > cwd.size());
  std::copy(cwd.begin(), cwd.end(), out); out[cwd.size()] = L'\0';
  return cwd.size();
}
int WideCharToMultiByte(int encoding, int flags, const wchar_t* value, int length,
                        char* out, int size, void*, void*) {
  assert(encoding == CP_UTF8 && flags == WC_ERR_INVALID_CHARS && length == -1);
  if (fail_convert) return 0;
  const auto converted = std::wstring_convert<std::codecvt_utf8<wchar_t>>().to_bytes(value);
  if (out) {
    assert(size == static_cast<int>(converted.size() + 1));
    std::memcpy(out, converted.c_str(), size);
  }
  return converted.size() + 1;
}
''' + conversion + '\n' + path + r'''
int main() {
  assert(Utf8FromUtf16(nullptr).empty());
  assert(Utf8FromUtf16(L"").empty());
  assert(Utf8FromUtf16(L"fixture") == "fixture");
  cwd = L"C:\\fixture";
  assert(GetApplicationDataPath() == "C:\\fixture\\data\\application");
  cwd = L"C:\\fixture\\";
  assert(GetApplicationDataPath() == "C:\\fixture\\data\\application");
  cwd = L"C:\\测试\\" + std::wstring(4096, L'x');
  const auto expected = std::wstring_convert<std::codecvt_utf8<wchar_t>>().to_bytes(cwd + L"\\data\\application");
  assert(GetApplicationDataPath() == expected);
  assert(GetApplicationDataPath().find('\0') == std::string::npos);
  fail_size = true; assert(GetApplicationDataPath().empty()); fail_size = false;
  fail_read = true; assert(GetApplicationDataPath().empty()); fail_read = false;
  changed_size = true; assert(GetApplicationDataPath().empty()); changed_size = false;
  fail_convert = true; assert(GetApplicationDataPath().empty());
}
''', standard='c++17')

    def test_linux_startup_rejects_unusable_directories_without_initializing_core(self):
        main = function('linux/main.cc', 'int main(').replace('int main(', 'int startup_main(', 1)
        self.run_cpp(r'''
#include <cstdarg>
#include <cstdio>
#include <map>
#define g_autofree
#define g_autoptr(T) T*
#define G_APPLICATION(app) (app)
using gchar = char;
struct passwd { char* pw_dir; };
passwd account;
bool has_account = true, mkdir_fails = false;
std::map<std::string, std::string> environment;
std::string initialized_path;
int init_calls = 0, app_calls = 0;
int getuid() { return 1234; }
passwd* getpwuid(int) { return has_account ? &account : nullptr; }
const char* g_getenv(const char* key) {
  auto found = environment.find(key);
  return found == environment.end() ? nullptr : found->second.c_str();
}
char* g_strdup(const char* value) { assert(value); return strdup(value); }
char* g_build_filename(const char* first, ...) {
  assert(first && first[0]);
  std::string result(first);
  va_list args; va_start(args, first);
  while (const char* next = va_arg(args, const char*)) { result += "/"; result += next; }
  va_end(args);
  return strdup(result.c_str());
}
int g_mkdir_with_parents(const char*, int mode) { assert(mode == 0700); return mkdir_fails ? -1 : 0; }
void init_ffi(const char* path) { init_calls++; initialized_path = path; }
struct MyApplication {};
MyApplication* my_application_new() { static MyApplication app; app_calls++; return &app; }
int g_application_run(MyApplication*, int, char**) { return 0; }
''' + main + r'''
int main() {
  auto run = [] { init_calls = app_calls = 0; return startup_main(0, nullptr); };
  account.pw_dir = const_cast<char*>("/existing-account");
  environment["HOME"] = "/different-home";
  assert(run() == 0 && initialized_path == "/existing-account/.local/share/jasmine");
  has_account = false;
  environment["XDG_DATA_HOME"] = "/configured/data";
  assert(run() == 0 && initialized_path == "/configured/data/jasmine");
  environment["XDG_DATA_HOME"] = "";
  assert(run() == 0 && initialized_path == "/different-home/.local/share/jasmine");
  has_account = true; account.pw_dir = nullptr;
  assert(run() == 0 && initialized_path == "/different-home/.local/share/jasmine");
  account.pw_dir = const_cast<char*>(""); environment.erase("HOME");
  assert(run() != 0 && init_calls == 0 && app_calls == 0);
  has_account = false; environment["HOME"] = "";
  assert(run() != 0 && init_calls == 0 && app_calls == 0);
  environment["XDG_DATA_HOME"] = "/unwritable"; mkdir_fails = true;
  assert(run() != 0 && init_calls == 0 && app_calls == 0);
}
''', standard='c++14')

    def test_linux_bridge_converts_null_output_to_error(self):
        complete = function('linux/methods_plugin.cc', 'static void invoke_task_complete(')
        self.run_cpp(r'''
#define g_autoptr(T) T*
#define G_TASK(task) (task)
#define FL_METHOD_RESPONSE(response) (response)
using gchar = char;
using gpointer = void*;
struct GObject {};
struct GError { const char* message; };
struct FlValue { std::string value; };
struct FlMethodResponse { std::string code, value; };
struct FlMethodCall { int replies = 0; FlMethodResponse reply; };
struct InvokeTaskData { FlMethodCall* method_call; gchar* params; };
struct GTask { InvokeTaskData* data; char* result; GError* error; };
using GAsyncResult = GTask;
int frees = 0;
void* g_task_get_task_data(GTask* task) { return task->data; }
void* g_task_propagate_pointer(GTask* task, GError** error) { *error = task->error; return task->result; }
FlMethodResponse* fl_method_error_response_new(const char* code, const char*, void*) {
  return new FlMethodResponse{code, ""};
}
void g_error_free(GError*) {}
FlValue* fl_value_new_string(const char* value) { assert(value); return new FlValue{value}; }
FlMethodResponse* fl_method_success_response_new(FlValue* value) {
  return new FlMethodResponse{"", value->value};
}
void free_str_ffi(char* value) { assert(value); frees++; free(value); }
void fl_method_call_respond(FlMethodCall* call, FlMethodResponse* response, void*) {
  call->replies++; call->reply = *response;
}
''' + complete + r'''
int main() {
  FlMethodCall call;
  InvokeTaskData data{&call, nullptr};
  GTask task{&data, nullptr, nullptr};
  invoke_task_complete(nullptr, &task, nullptr);
  assert(call.replies == 1 && call.reply.code == "native_error" && frees == 0);
  task.result = strdup("fixture response");
  invoke_task_complete(nullptr, &task, nullptr);
  assert(call.replies == 2 && call.reply.code.empty() && call.reply.value == "fixture response" && frees == 1);
  GError error{"fixture error"}; task.error = &error; task.result = nullptr;
  invoke_task_complete(nullptr, &task, nullptr);
  assert(call.replies == 3 && call.reply.code == "INVOKE_ERROR" && frees == 1);
}
''', standard='c++14')


if __name__ == '__main__':
    unittest.main()
