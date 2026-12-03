#include "my_application.h"

#include <flutter_linux/flutter_linux.h>

#ifdef GHOST_HAVE_X11
#include <gdk/gdkx.h>
#include <X11/Xlib.h>
#include <X11/keysym.h>
#endif

#include "flutter/generated_plugin_registrant.h"

struct _MyApplication {
  GtkApplication parent_instance;
  char** dart_entrypoint_arguments;
  GtkWindow* window;
  GtkStatusIcon* tray;
  FlMethodChannel* desktop;
  gint old_width;
  gint old_height;
  gboolean hotkey;

};

G_DEFINE_TYPE(MyApplication, my_application, GTK_TYPE_APPLICATION)

static void quick_capture(MyApplication* self) {
  if (!self->window || !self->desktop || self->old_width != 0) return;
  gtk_window_get_size(self->window, &self->old_width, &self->old_height);
  gtk_window_resize(self->window, 460, 420);
  gtk_window_present(self->window);
  fl_method_channel_invoke_method(self->desktop, "capture", nullptr, nullptr,
                                  nullptr, nullptr);
}

#ifdef GHOST_HAVE_X11
static GdkFilterReturn hotkey_event(GdkXEvent* xevent, GdkEvent*, gpointer data) {
  auto* event = static_cast<XEvent*>(xevent);
  auto* self = MY_APPLICATION(data);
  if (self->hotkey && event->type == KeyPress &&
      event->xkey.keycode == XKeysymToKeycode(event->xkey.display, XK_g) &&
      (event->xkey.state & (ControlMask | ShiftMask)) == (ControlMask | ShiftMask)) {
    quick_capture(self);
    return GDK_FILTER_REMOVE;
  }
  return GDK_FILTER_CONTINUE;
}

static void set_hotkey(MyApplication* self, gboolean enabled) {
  GdkDisplay* display = gdk_display_get_default();
  if (!GDK_IS_X11_DISPLAY(display) || self->hotkey == enabled) return;
  Display* xdisplay = gdk_x11_display_get_xdisplay(display);
  Window root = DefaultRootWindow(xdisplay);
  const auto code = XKeysymToKeycode(xdisplay, XK_g);
  const unsigned int masks[] = {0, LockMask, Mod2Mask, LockMask | Mod2Mask};
  gdk_x11_display_error_trap_push(display);
  for (const auto mask : masks) {
    if (enabled) {
      XGrabKey(xdisplay, code, ControlMask | ShiftMask | mask, root, False,
               GrabModeAsync, GrabModeAsync);
    } else {
      XUngrabKey(xdisplay, code, ControlMask | ShiftMask | mask, root);
    }
  }
  XSync(xdisplay, False);
  const int error = gdk_x11_display_error_trap_pop(display);
  if (enabled && error == 0) {
    gdk_window_add_filter(nullptr, hotkey_event, self);
    self->hotkey = TRUE;
  } else if (self->hotkey) {
    gdk_window_remove_filter(nullptr, hotkey_event, self);
    self->hotkey = FALSE;
  }
}
#else
static void set_hotkey(MyApplication*, gboolean) {}
#endif

static void desktop_call(FlMethodChannel*, FlMethodCall* call, gpointer data) {
  auto* self = MY_APPLICATION(data);
  const gchar* name = fl_method_call_get_name(call);
  if (g_str_equal(name, "restoreWindow") && self->window && self->old_width > 0) {
    gtk_window_resize(self->window, self->old_width, self->old_height);
    self->old_width = 0;
  } else if (g_str_equal(name, "hotkey")) {
    FlValue* args = fl_method_call_get_args(call);
    set_hotkey(self, fl_value_get_type(args) == FL_VALUE_TYPE_BOOL && fl_value_get_bool(args));
  }
  fl_method_call_respond_success(call, nullptr, nullptr);
}

// Called when first Flutter frame received.
static void first_frame_cb(MyApplication* self, FlView* view) {
  gtk_widget_show(gtk_widget_get_toplevel(GTK_WIDGET(view)));
}

// Implements GApplication::activate.
static void my_application_activate(GApplication* application) {
  MyApplication* self = MY_APPLICATION(application);

  GtkWindow* window =
      GTK_WINDOW(gtk_application_window_new(GTK_APPLICATION(application)));
  gtk_window_set_default_size(window, 1280, 720);

  // If you want to use a header bar, uncomment the following lines.
  // Header bars are commonly used in GNOME based desktop environments and
  // allow additional widgets to be added to the title bar.
  // See https://docs.gtk.org/gtk3/class.HeaderBar.html
  // GtkHeaderBar* header_bar = GTK_HEADER_BAR(gtk_header_bar_new());
  // gtk_widget_show(GTK_WIDGET(header_bar));
  // gtk_header_bar_set_show_close_button(header_bar, TRUE);
  // gtk_window_set_titlebar(window, GTK_WIDGET(header_bar));

  self->window = window;
  gtk_window_set_title(window, "GhostThread");

  g_autoptr(FlDartProject) project = fl_dart_project_new();
  fl_dart_project_set_dart_entrypoint_arguments(
      project, self->dart_entrypoint_arguments);

  FlView* view = fl_view_new(project);
  GdkRGBA background_color;
  // Background defaults to black, override it here if necessary, e.g. #00000000
  // for transparent.
  gdk_rgba_parse(&background_color, "#000000");
  fl_view_set_background_color(view, &background_color);
  gtk_widget_show(GTK_WIDGET(view));
  gtk_container_add(GTK_CONTAINER(window), GTK_WIDGET(view));

  // Show the window when Flutter renders.
  // Requires the view to be realized so we can start rendering.
  g_signal_connect_swapped(view, "first-frame", G_CALLBACK(first_frame_cb),
                           self);
  gtk_widget_realize(GTK_WIDGET(view));

  fl_register_plugins(FL_PLUGIN_REGISTRY(view));
  g_autoptr(FlStandardMethodCodec) codec = fl_standard_method_codec_new();
  self->desktop = fl_method_channel_new(
      fl_engine_get_binary_messenger(fl_view_get_engine(view)),
      "ghostthread/desktop", FL_METHOD_CODEC(codec));
  fl_method_channel_set_method_call_handler(self->desktop, desktop_call, self, nullptr);
  G_GNUC_BEGIN_IGNORE_DEPRECATIONS
  self->tray = gtk_status_icon_new_from_icon_name("document-new");
  gtk_status_icon_set_tooltip_text(self->tray, "Capture a GhostThread thought");
  gtk_status_icon_set_visible(self->tray, TRUE);
  G_GNUC_END_IGNORE_DEPRECATIONS
  g_signal_connect_swapped(self->tray, "activate", G_CALLBACK(quick_capture), self);

  gtk_widget_grab_focus(GTK_WIDGET(view));
}

// Implements GApplication::local_command_line.
static gboolean my_application_local_command_line(GApplication* application,
                                                  gchar*** arguments,
                                                  int* exit_status) {
  MyApplication* self = MY_APPLICATION(application);
  // Strip out the first argument as it is the binary name.
  self->dart_entrypoint_arguments = g_strdupv(*arguments + 1);

  g_autoptr(GError) error = nullptr;
  if (!g_application_register(application, nullptr, &error)) {
    g_warning("Failed to register: %s", error->message);
    *exit_status = 1;
    return TRUE;
  }

  g_application_activate(application);
  *exit_status = 0;

  return TRUE;
}

// Implements GApplication::startup.
static void my_application_startup(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application startup.

  G_APPLICATION_CLASS(my_application_parent_class)->startup(application);
}

// Implements GApplication::shutdown.
static void my_application_shutdown(GApplication* application) {
  // MyApplication* self = MY_APPLICATION(object);

  // Perform any actions required at application shutdown.

  G_APPLICATION_CLASS(my_application_parent_class)->shutdown(application);
}

// Implements GObject::dispose.
static void my_application_dispose(GObject* object) {
  MyApplication* self = MY_APPLICATION(object);
  set_hotkey(self, FALSE);
  g_clear_object(&self->desktop);
  g_clear_object(&self->tray);
  g_clear_pointer(&self->dart_entrypoint_arguments, g_strfreev);
  G_OBJECT_CLASS(my_application_parent_class)->dispose(object);
}

static void my_application_class_init(MyApplicationClass* klass) {
  G_APPLICATION_CLASS(klass)->activate = my_application_activate;
  G_APPLICATION_CLASS(klass)->local_command_line =
      my_application_local_command_line;
  G_APPLICATION_CLASS(klass)->startup = my_application_startup;
  G_APPLICATION_CLASS(klass)->shutdown = my_application_shutdown;
  G_OBJECT_CLASS(klass)->dispose = my_application_dispose;
}

static void my_application_init(MyApplication* self) {}

MyApplication* my_application_new() {
  // Set the program name to the application ID, which helps various systems
  // like GTK and desktop environments map this running application to its
  // corresponding .desktop file. This ensures better integration by allowing
  // the application to be recognized beyond its binary name.
  g_set_prgname(APPLICATION_ID);

  return MY_APPLICATION(g_object_new(my_application_get_type(),
                                     "application-id", APPLICATION_ID, "flags",
                                     G_APPLICATION_NON_UNIQUE, nullptr));
}
