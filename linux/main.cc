#include "my_application.h"
#include "rust.h"
#include <glib.h>
#include <pwd.h>
#include <stdio.h>
#include <stdlib.h>
#include <unistd.h>

#include "rust1.h"

int main(int argc, char** argv) {
  const gchar* xdg_data_home = g_getenv("XDG_DATA_HOME");
  g_autofree gchar* data_home = nullptr;
  if (xdg_data_home != nullptr && xdg_data_home[0] != '\0') {
    data_home = g_strdup(xdg_data_home);
  } else {
    const struct passwd* pw = getpwuid(getuid());
    // Keep the existing passwd-based location; HOME is only a fallback when
    // the current UID has no usable account record (for example in a container).
    const gchar* home = pw != nullptr && pw->pw_dir != nullptr && pw->pw_dir[0] != '\0'
        ? pw->pw_dir : g_getenv("HOME");
    if (home == nullptr || home[0] == '\0') {
      fprintf(stderr, "Unable to determine the application data directory\n");
      return EXIT_FAILURE;
    }
    data_home = g_build_filename(home, ".local", "share", nullptr);
  }

  g_autofree gchar* jasmine_data_dir = g_build_filename(data_home, "jasmine", nullptr);
  if (g_mkdir_with_parents(jasmine_data_dir, 0700) != 0) {
    fprintf(stderr, "Unable to create the application data directory\n");
    return EXIT_FAILURE;
  }

  printf("DATA_DIR : %s\n", jasmine_data_dir);
  init_ffi(jasmine_data_dir);
  g_autoptr(MyApplication) app = my_application_new();
  return g_application_run(G_APPLICATION(app), argc, argv);
}
