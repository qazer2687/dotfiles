/*
 * strata-tray - a tray icon (freedesktop StatusNotifierItem) whose menu starts and stops the
 * models a `strata launch` setup knows about.
 *
 * It exports an item and a com.canonical.dbusmenu menu on the session bus, which any SNI host
 * (waybar's `tray` module among them) shows as an icon. It only speaks D-Bus and the shell
 * commands it is given on the command line: it knows nothing about strata's code and starts
 * nothing until a menu entry is clicked, so the tray can autostart at boot without loading a
 * model. A list command fills the menu with one entry per model; a `strata launch --status`
 * poll keeps the icon, the tooltip and which entries are greyed out honest about what is up.
 *
 * Build: cc strata-tray.c $(pkg-config --cflags --libs gio-2.0) -DICON_DIR='"/store/.../share/strata-tray"'
 */

#include <gio/gio.h>
#include <glib.h>
#include <stdlib.h>
#include <string.h>

#define SNI_IFACE "org.kde.StatusNotifierItem"
#define MENU_IFACE "com.canonical.dbusmenu"
#define PROPS_IFACE "org.freedesktop.DBus.Properties"
#define WATCHER_NAME "org.kde.StatusNotifierWatcher"
#define WATCHER_PATH "/StatusNotifierWatcher"
#define ITEM_PATH "/StatusNotifierItem"
#define MENU_PATH "/Menu"
#define ITEM_ID "strata"
#define ITEM_TITLE "Strata"
#define ID_ROOT 0
/* Model entries get IDs 1..N in list order; the stop entry keeps a fixed ID far above any
 * plausible list length so the two can never collide. */
#define ID_STOP 1000

#ifndef ICON_DIR
#define ICON_DIR "."
#endif

/* Every SNI host and libdbusmenu start by reading properties, so both objects answer this. */
#define PROPS_INTERFACE                                                        \
    "  <interface name='" PROPS_IFACE "'>"                                     \
    "    <method name='Get'><arg type='s' direction='in' name='interface'/>"  \
    "      <arg type='s' direction='in' name='name'/><arg type='v' direction='out' name='value'/></method>" \
    "    <method name='GetAll'><arg type='s' direction='in' name='interface'/>" \
    "      <arg type='a{sv}' direction='out' name='properties'/></method>"     \
    "  </interface>"

typedef struct {
  GMainLoop *loop;
  GDBusConnection *bus;
  const char *list_cmd;   /* what prints the models the menu offers */
  const char *start_tmpl; /* what a model entry runs; %s is replaced with the model name */
  const char *stop_cmd;   /* what the "Stop Strata" entry runs */
  const char *status_cmd; /* what the status poll runs */
  gint interval;          /* seconds between status checks */
  gboolean serving;       /* the last status check found something serving */
  gboolean checked;       /* a status check has answered: the state is known */
  char *status_line;      /* the line the status command printed, shown in the tooltip */
  gboolean checking;      /* a status command is in flight */
  GHashTable *serving_models; /* names the last status report found serving */
  GPtrArray *models;      /* the model names the menu lists, in order */
  gboolean listed;        /* a list command has answered at least once */
  gboolean listing;       /* a list command is in flight */
  gboolean registered;    /* the watcher accepted our item */
  guint poll_id;
  guint retry_id;
  guint menu_revision;
} App;

static App app;

static const char *icon_name(void) { return app.serving ? ITEM_ID : ITEM_ID "-idle"; }

static const char *tooltip_text(void) {
  if (app.status_line) return app.status_line;
  return app.checked ? "not serving" : "status unknown";
}

static const char *model_name(gint id) { return g_ptr_array_index(app.models, id - 1); }

static gboolean is_model(gint id) {
  return id >= 1 && (guint)id <= app.models->len;
}

static const char *item_label(gint id) {
  if (id == ID_STOP) return "Stop Strata";
  if (is_model(id)) return model_name(id);
  return ITEM_TITLE;
}

static gboolean is_item(gint id) { return id == ID_STOP || is_model(id); }

/* An entry is greyed out only once the state is known; both commands are safe to run either way. */
static gboolean item_enabled(gint id) {
  if (!app.checked) return TRUE;
  if (id == ID_STOP) return app.serving;
  if (is_model(id)) return !g_hash_table_contains(app.serving_models, model_name(id));
  return TRUE;
}

static GVariant *item_property(gint id, const char *name) {
  if (g_str_equal(name, "label")) return g_variant_new_string(item_label(id));
  if (g_str_equal(name, "enabled")) return g_variant_new_boolean(item_enabled(id));
  if (g_str_equal(name, "visible")) return g_variant_new_boolean(TRUE);
  if (g_str_equal(name, "type")) return is_item(id) ? g_variant_new_string("standard") : NULL;
  if (g_str_equal(name, "children-display"))
    return id == ID_ROOT ? g_variant_new_string("submenu") : NULL;
  return NULL;
}

static void add_item_props(GVariantBuilder *props, gint id, const gchar *const *wanted,
                           gsize n_wanted) {
  const char *names[] = {"label", "enabled", "visible", "type", "children-display"};
  for (gsize i = 0; i < G_N_ELEMENTS(names); i++) {
    gboolean keep = n_wanted == 0;
    for (gsize j = 0; j < n_wanted && !keep; j++) {
      if (g_str_equal(wanted[j], names[i])) keep = TRUE;
    }
    if (!keep) continue;
    GVariant *value = item_property(id, names[i]);
    if (value != NULL) g_variant_builder_add(props, "{sv}", names[i], value);
  }
}

/* A dbusmenu layout node (i a{sv} av): the models hang straight off the root, then the stop entry. */
static GVariant *menu_node(gint id, const gchar *const *wanted, gsize n_wanted) {
  GVariantBuilder props;
  GVariantBuilder kids;

  g_variant_builder_init(&props, G_VARIANT_TYPE("a{sv}"));
  add_item_props(&props, id, wanted, n_wanted);
  g_variant_builder_init(&kids, G_VARIANT_TYPE("av"));
  if (id == ID_ROOT) {
    for (guint i = 0; i < app.models->len; i++)
      g_variant_builder_add(&kids, "v", menu_node((gint)i + 1, wanted, n_wanted));
    g_variant_builder_add(&kids, "v", menu_node(ID_STOP, wanted, n_wanted));
  }
  return g_variant_new("(ia{sv}av)", id, &props, &kids);
}

/* ---------------------------------------------------------------- running the commands */

static void start_status_check(void);

static void check_soon(gpointer data) {
  start_status_check();
}

/* Fire and forget: strata's own launcher detaches the server, so this child only has to hand the
 * request over. Its output goes to our stdout, which for a user service is the journal. */
static void run_command(const char *cmd) {
  static char *argv[] = {"sh", "-c", NULL, NULL};
  g_autoptr(GError) err = NULL;

  if (cmd == NULL || *cmd == '\0') {
    g_printerr("strata-tray: this menu entry has no command.\n");
    return;
  }
  argv[2] = (char *)cmd;
  if (!g_spawn_async(NULL, argv, NULL, G_SPAWN_SEARCH_PATH, NULL, NULL, NULL, &err)) {
    g_printerr("strata-tray: could not run '%s': %s\n", cmd, err->message);
    return;
  }
  g_message("strata-tray: ran '%s'", cmd);
  /* Ask for the new state shortly after: a launch takes a moment to be reported as running. */
  g_timeout_add_once(2000, check_soon, NULL);
  g_timeout_add_once(10000, check_soon, NULL);
}

static void publish_state(gboolean serving, const char *line, GHashTable *serving_models) {
  gboolean first_check = !app.checked;
  gboolean icon_changed = serving != app.serving;
  gboolean text_changed = g_strcmp0(line, app.status_line) != 0;

  app.serving = serving;
  g_free(app.status_line);
  app.status_line = line != NULL ? g_strdup(line) : NULL;
  app.checked = TRUE;
  g_hash_table_unref(app.serving_models);
  app.serving_models =
      serving_models != NULL ? serving_models : g_hash_table_new(g_str_hash, g_str_equal);

  if (icon_changed) g_dbus_connection_emit_signal(app.bus, NULL, ITEM_PATH, SNI_IFACE, "NewIcon", NULL, NULL);
  if (text_changed) g_dbus_connection_emit_signal(app.bus, NULL, ITEM_PATH, SNI_IFACE, "NewToolTip", NULL, NULL);
  if (icon_changed || first_check) {
    /* Which entry is greyed out is a menu property, so ask the host to read the layout again. */
    app.menu_revision++;
    g_dbus_connection_emit_signal(app.bus, NULL, MENU_PATH, MENU_IFACE, "LayoutUpdated",
                                  g_variant_new("(ui)", app.menu_revision, ID_ROOT), NULL);
  }
}

static void status_check_done(GObject *source, GAsyncResult *result, gpointer data) {
  GSubprocess *sp = G_SUBPROCESS(source);
  g_autoptr(GError) err = NULL;
  g_autoptr(GBytes) out = NULL;

  app.checking = FALSE;
  if (!g_subprocess_communicate_finish(sp, result, &out, NULL, &err) ||
      !g_subprocess_get_if_exited(sp) || g_subprocess_get_exit_status(sp) != 0) {
    /* A report that never arrived means nothing known is serving: the icon goes dim rather
     * than holding a state nobody vouches for. */
    g_printerr("strata-tray: the status command failed; showing not serving.\n");
    publish_state(FALSE, NULL, NULL);
    return;
  }

  gsize size = 0;
  const char *bytes = out != NULL ? g_bytes_get_data(out, &size) : NULL;
  g_autofree char *text = g_strndup(bytes != NULL ? bytes : "", size);
  g_auto(GStrv) lines = g_strsplit_set(text, "\r\n", -1);
  const char *match = NULL;
  GHashTable *serving = g_hash_table_new(g_str_hash, g_str_equal);

  /* `strata launch --status` prints one line per running launch: "<name>: <state> at <url>". */
  for (gchar **line = lines; *line != NULL; line++) {
    const char *text_line = g_strstrip(*line);
    const char *colon = strstr(text_line, ": ");
    if (colon == NULL || strstr(colon, " at ") == NULL) continue;
    g_autofree char *name = g_strndup(text_line, (gsize)(colon - text_line));
    g_hash_table_add(serving, g_strdup(name));
    if (match == NULL) match = text_line;
  }
  publish_state(g_hash_table_size(serving) > 0, match, serving);
}

static void start_status_check(void) {
  g_autoptr(GError) err = NULL;
  g_autoptr(GSubprocess) sp = NULL;

  if (app.checking || app.status_cmd == NULL || *app.status_cmd == '\0') return;
  app.checking = TRUE;
  sp = g_subprocess_new(G_SUBPROCESS_FLAGS_STDOUT_PIPE, &err, "/bin/sh", "-c", app.status_cmd, NULL);
  if (sp == NULL) {
    app.checking = FALSE;
    g_printerr("strata-tray: could not run the status command: %s\n", err->message);
    return;
  }
  g_subprocess_communicate_async(sp, NULL, NULL, status_check_done, NULL);
}

static gboolean poll_tick(gpointer data) {
  start_status_check();
  return G_SOURCE_CONTINUE;
}

/* ---------------------------------------------------------------- the model list */

static void refresh_model_list(void);

static void list_done(GObject *source, GAsyncResult *result, gpointer data) {
  GSubprocess *sp = G_SUBPROCESS(source);
  g_autoptr(GError) err = NULL;
  g_autoptr(GBytes) out = NULL;

  app.listing = FALSE;
  if (!g_subprocess_communicate_finish(sp, result, &out, NULL, &err) ||
      !g_subprocess_get_if_exited(sp) || g_subprocess_get_exit_status(sp) != 0) {
    g_printerr("strata-tray: the list command failed; keeping the last list.\n");
    return;
  }

  gsize size = 0;
  const char *bytes = out != NULL ? g_bytes_get_data(out, &size) : NULL;
  g_autofree char *text = g_strndup(bytes != NULL ? bytes : "", size);
  g_auto(GStrv) lines = g_strsplit_set(text, "\r\n", -1);

  /* One model per line; the first whitespace-separated field is its name (`strata launch
   * --list-presets` prints a table whose first column is the name the start command wants). */
  g_autoptr(GPtrArray) models = g_ptr_array_new_with_free_func(g_free);
  for (gchar **line = lines; *line != NULL; line++) {
    const char *text_line = g_strstrip(*line);
    if (*text_line == '\0') continue;
    gsize n = strcspn(text_line, " \t");
    if (n == 0) continue;
    g_ptr_array_add(models, g_strndup(text_line, n));
  }

  gboolean changed = !app.listed || models->len != app.models->len;
  for (guint i = 0; i < models->len && !changed; i++)
    changed = strcmp(model_name((gint)i + 1), g_ptr_array_index(models, i)) != 0;
  if (!changed) return;

  g_ptr_array_unref(app.models);
  app.models = g_ptr_array_ref(models);
  app.listed = TRUE;

  /* The host may be showing a stale menu: ask it to read the new layout. */
  app.menu_revision++;
  g_dbus_connection_emit_signal(app.bus, NULL, MENU_PATH, MENU_IFACE, "LayoutUpdated",
                                g_variant_new("(ui)", app.menu_revision, ID_ROOT), NULL);
}

static void refresh_model_list(void) {
  g_autoptr(GError) err = NULL;
  g_autoptr(GSubprocess) sp = NULL;

  if (app.listing || app.list_cmd == NULL || *app.list_cmd == '\0') return;
  app.listing = TRUE;
  sp = g_subprocess_new(G_SUBPROCESS_FLAGS_STDOUT_PIPE, &err, "/bin/sh", "-c", app.list_cmd, NULL);
  if (sp == NULL) {
    app.listing = FALSE;
    g_printerr("strata-tray: could not run the list command: %s\n", err->message);
    return;
  }
  g_subprocess_communicate_async(sp, NULL, NULL, list_done, NULL);
}

/* ---------------------------------------------------------------- the D-Bus objects */

static GVariant *item_property_value(const char *name) {
  GVariantBuilder pixmaps;

  if (g_str_equal(name, "Id")) return g_variant_new_string(ITEM_ID);
  if (g_str_equal(name, "Category")) return g_variant_new_string("ApplicationStatus");
  if (g_str_equal(name, "Title")) return g_variant_new_string(ITEM_TITLE);
  if (g_str_equal(name, "Status")) return g_variant_new_string("Active");
  if (g_str_equal(name, "IconName")) return g_variant_new_string(icon_name());
  if (g_str_equal(name, "IconThemePath")) return g_variant_new_string(ICON_DIR);
  if (g_str_equal(name, "Menu")) return g_variant_new_object_path(MENU_PATH);
  if (g_str_equal(name, "ItemIsMenu")) return g_variant_new_boolean(TRUE);
  if (g_str_equal(name, "ToolTip")) {
    g_variant_builder_init(&pixmaps, G_VARIANT_TYPE("a(iiay)"));
    return g_variant_new("(sa(iiay)ss)", icon_name(), &pixmaps, ITEM_TITLE, tooltip_text());
  }
  return NULL;
}

static GVariant *menu_property_value(const char *name) {
  GVariantBuilder paths;

  if (g_str_equal(name, "Version")) return g_variant_new_uint32(0);
  if (g_str_equal(name, "TextDirection")) return g_variant_new_string("ltr");
  if (g_str_equal(name, "Status")) return g_variant_new_string("Show");
  if (g_str_equal(name, "IconThemePath")) {
    g_variant_builder_init(&paths, G_VARIANT_TYPE("as"));
    return g_variant_builder_end(&paths);
  }
  return NULL;
}

static GVariant *property_value(const char *iface, const char *name) {
  if (g_str_equal(iface, MENU_IFACE)) return menu_property_value(name);
  return item_property_value(name);
}

static const char *const sni_names[] = {"Id",        "Category",  "Title",        "Status",
                                        "IconName",  "IconThemePath", "Menu",     "ItemIsMenu",
                                        "ToolTip"};
static const char *const menu_names[] = {"Version", "TextDirection", "Status", "IconThemePath"};

/* An empty interface name in a property request means the one this object exports. */
static const char *chosen_interface(const char *path, const char *iface) {
  if (iface == NULL || *iface == '\0') return g_str_equal(path, MENU_PATH) ? MENU_IFACE : SNI_IFACE;
  return iface;
}

static void add_props(GVariantBuilder *dict, const char *iface) {
  const char *const *names = sni_names;
  gsize n = G_N_ELEMENTS(sni_names);
  if (g_str_equal(iface, MENU_IFACE)) {
    names = menu_names;
    n = G_N_ELEMENTS(menu_names);
  }
  for (gsize i = 0; i < n; i++)
    g_variant_builder_add(dict, "{sv}", names[i], property_value(iface, names[i]));
}

/* Fill the start template's %s with the clicked model's name. */
static void click_model(gint id) {
  const char *name = model_name(id);
  const char *hole = app.start_tmpl != NULL ? strstr(app.start_tmpl, "%s") : NULL;

  if (app.start_tmpl == NULL || *app.start_tmpl == '\0') {
    g_printerr("strata-tray: no start command.\n");
    return;
  }
  if (hole == NULL) {
    g_printerr("strata-tray: the start command has no %%s for the model name.\n");
    return;
  }
  g_autoptr(GString) cmd = g_string_new_len(app.start_tmpl, (gsize)(hole - app.start_tmpl));
  g_string_append(cmd, name);
  g_string_append(cmd, hole + 2);
  run_command(cmd->str);
}

static void handle_click(gint id) {
  if (id == ID_STOP) run_command(app.stop_cmd);
  else if (is_model(id)) click_model(id);
}

static void on_method_call(GDBusConnection *bus, const char *sender, const char *path,
                           const char *interface, const char *method, GVariant *arguments,
                           GDBusMethodInvocation *call, gpointer data) {
  if (g_str_equal(interface, PROPS_IFACE)) {
    /* Get asks for (interface, name), GetAll for (interface): read the first argument either way. */
    g_autoptr(GVariant) iface_arg = g_variant_get_child_value(arguments, 0);
    const char *iface = chosen_interface(path, g_variant_get_string(iface_arg, NULL));

    if (g_str_equal(method, "GetAll")) {
      GVariantBuilder dict;
      g_variant_builder_init(&dict, G_VARIANT_TYPE("a{sv}"));
      add_props(&dict, iface);
      g_dbus_method_invocation_return_value(call, g_variant_new("(a{sv})", &dict));
      return;
    }

    g_autoptr(GVariant) name_arg = g_variant_get_child_value(arguments, 1);
    const char *name = g_variant_get_string(name_arg, NULL);
    GVariant *value = property_value(iface, name);
    if (value == NULL) {
      g_dbus_method_invocation_return_error(call, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_PROPERTY,
                                            "No such property: %s", name);
      return;
    }
    g_dbus_method_invocation_return_value(call, g_variant_new("(v)", value));
    return;
  }

  if (g_str_equal(interface, SNI_IFACE)) {
    /* Clicking the icon pops the menu (ItemIsMenu), so these stay empty: nothing a host does to
     * the icon itself can start a model load by accident. */
    g_dbus_method_invocation_return_value(call, NULL);
    return;
  }

  if (g_str_equal(method, "GetLayout")) {
    g_autoptr(GVariant) parent_arg = g_variant_get_child_value(arguments, 0);
    g_autoptr(GVariant) wanted = g_variant_get_child_value(arguments, 2);
    g_autofree const gchar **names = g_variant_get_strv(wanted, NULL);
    gint parent = g_variant_get_int32(parent_arg);

    g_autoptr(GVariant) depth_arg = g_variant_get_child_value(arguments, 1);
    (void)depth_arg; /* depth: two entries deep at most, so one reply holds the whole menu */
    GVariant *layout = menu_node(is_item(parent) ? parent : ID_ROOT, names, g_strv_length((gchar **)names));
    g_dbus_method_invocation_return_value(call,
                                          g_variant_new("(u@(ia{sv}av))", app.menu_revision, layout));
    return;
  }

  if (g_str_equal(method, "GetGroupProperties")) {
    g_autoptr(GVariant) wanted = g_variant_get_child_value(arguments, 1);
    g_autofree const gchar **names = g_variant_get_strv(wanted, NULL);
    GVariantBuilder out;
    GVariantBuilder props;
    g_variant_builder_init(&out, G_VARIANT_TYPE("a(ia{sv})"));

    g_variant_builder_init(&props, G_VARIANT_TYPE("a{sv}"));
    add_item_props(&props, ID_ROOT, names, g_strv_length((gchar **)names));
    g_variant_builder_add(&out, "(ia{sv})", ID_ROOT, &props);
    for (guint i = 0; i < app.models->len; i++) {
      g_variant_builder_init(&props, G_VARIANT_TYPE("a{sv}"));
      add_item_props(&props, (gint)i + 1, names, g_strv_length((gchar **)names));
      g_variant_builder_add(&out, "(ia{sv})", (gint)i + 1, &props);
    }
    g_variant_builder_init(&props, G_VARIANT_TYPE("a{sv}"));
    add_item_props(&props, ID_STOP, names, g_strv_length((gchar **)names));
    g_variant_builder_add(&out, "(ia{sv})", ID_STOP, &props);

    g_dbus_method_invocation_return_value(call, g_variant_new("(a(ia{sv}))", &out));
    return;
  }

  if (g_str_equal(method, "GetProperty")) {
    gint id = ID_ROOT;
    const char *name = NULL;
    g_variant_get(arguments, "(is)", &id, &name);
    GVariant *value = item_property(id, name);
    if (value == NULL) {
      g_dbus_method_invocation_return_error(call, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_PROPERTY,
                                            "No such menu property: %s", name);
      return;
    }
    g_dbus_method_invocation_return_value(call, g_variant_new("(v)", value));
    return;
  }

  if (g_str_equal(method, "Event")) {
    g_autoptr(GVariant) id_arg = g_variant_get_child_value(arguments, 0);
    g_autoptr(GVariant) event_arg = g_variant_get_child_value(arguments, 1);
    const char *event = g_variant_get_string(event_arg, NULL);
    if (g_str_equal(event, "Clicked")) handle_click(g_variant_get_int32(id_arg));
    g_dbus_method_invocation_return_value(call, NULL);
    return;
  }

  if (g_str_equal(method, "EventGroup")) {
    g_autoptr(GVariant) events = g_variant_get_child_value(arguments, 0);
    GVariantBuilder errors;
    g_variant_builder_init(&errors, G_VARIANT_TYPE("ai"));
    gsize n = g_variant_n_children(events);
    for (gsize i = 0; i < n; i++) {
      g_autoptr(GVariant) one = g_variant_get_child_value(events, i);
      g_autoptr(GVariant) id_arg = g_variant_get_child_value(one, 0);
      g_autoptr(GVariant) event_arg = g_variant_get_child_value(one, 1);
      const char *event = g_variant_get_string(event_arg, NULL);
      if (g_str_equal(event, "Clicked")) handle_click(g_variant_get_int32(id_arg));
    }
    g_dbus_method_invocation_return_value(call, g_variant_new("(ai)", &errors));
    return;
  }

  if (g_str_equal(method, "AboutToShow")) {
    refresh_model_list(); /* the host wants fresh entries: ask now, not on the next tick */
    start_status_check();
    g_dbus_method_invocation_return_value(call, g_variant_new("(b)", FALSE));
    return;
  }

  if (g_str_equal(method, "AboutToShowGroup")) {
    refresh_model_list();
    start_status_check();
    GVariantBuilder needed;
    GVariantBuilder errors;
    g_variant_builder_init(&needed, G_VARIANT_TYPE("ai"));
    g_variant_builder_init(&errors, G_VARIANT_TYPE("ai"));
    g_dbus_method_invocation_return_value(call, g_variant_new("(aiai)", &needed, &errors));
    return;
  }

  g_dbus_method_invocation_return_error(call, G_DBUS_ERROR, G_DBUS_ERROR_UNKNOWN_METHOD,
                                        "Unknown method: %s", method);
}

/* ---------------------------------------------------------------- registering with the tray host */

static const char *sni_xml =
    "<node>"
    "  <interface name='" SNI_IFACE "'>"
    "    <method name='ContextMenu'><arg type='i' direction='in' name='x'/><arg type='i' direction='in' name='y'/></method>"
    "    <method name='Activate'><arg type='i' direction='in' name='x'/><arg type='i' direction='in' name='y'/></method>"
    "    <method name='SecondaryActivate'><arg type='i' direction='in' name='x'/><arg type='i' direction='in' name='y'/></method>"
    "    <method name='Scroll'><arg type='i' direction='in' name='delta'/><arg type='s' direction='in' name='orientation'/></method>"
    "    <signal name='NewTitle'/>"
    "    <signal name='NewIcon'/>"
    "    <signal name='NewAttentionIcon'/>"
    "    <signal name='NewOverlayIcon'/>"
    "    <signal name='NewToolTip'/>"
    "    <signal name='NewStatus'><arg type='s' name='status'/></signal>"
    "    <property name='Id' type='s' access='read'/>"
    "    <property name='Category' type='s' access='read'/>"
    "    <property name='Title' type='s' access='read'/>"
    "    <property name='Status' type='s' access='read'/>"
    "    <property name='IconThemePath' type='s' access='read'/>"
    "    <property name='IconName' type='s' access='read'/>"
    "    <property name='IconPixmap' type='a(iiay)' access='read'/>"
    "    <property name='ToolTip' type='(sa(iiay)ss)' access='read'/>"
    "    <property name='Menu' type='o' access='read'/>"
    "    <property name='ItemIsMenu' type='b' access='read'/>"
    "  </interface>"
    PROPS_INTERFACE
    "</node>";

static const char *menu_xml =
    "<node>"
    "  <interface name='" MENU_IFACE "'>"
    "    <method name='GetLayout'><arg type='i' direction='in' name='parentId'/>"
    "      <arg type='i' direction='in' name='recursionDepth'/><arg type='as' direction='in' name='propertyNames'/>"
    "      <arg type='u' direction='out' name='revision'/><arg type='(ia{sv}av)' direction='out' name='layout'/></method>"
    "    <method name='GetGroupProperties'><arg type='ai' direction='in' name='ids'/>"
    "      <arg type='as' direction='in' name='propertyNames'/><arg type='a(ia{sv})' direction='out' name='properties'/></method>"
    "    <method name='GetProperty'><arg type='i' direction='in' name='id'/><arg type='s' direction='in' name='name'/>"
    "      <arg type='v' direction='out' name='value'/></method>"
    "    <method name='Event'><arg type='i' direction='in' name='id'/><arg type='s' direction='in' name='eventId'/>"
    "      <arg type='v' direction='in' name='data'/><arg type='u' direction='in' name='timestamp'/></method>"
    "    <method name='EventGroup'><arg type='a(isvu)' direction='in' name='events'/>"
    "      <arg type='ai' direction='out' name='idErrors'/></method>"
    "    <method name='AboutToShow'><arg type='i' direction='in' name='id'/><arg type='b' direction='out' name='needUpdate'/></method>"
    "    <method name='AboutToShowGroup'><arg type='ai' direction='in' name='ids'/>"
    "      <arg type='ai' direction='out' name='updatesNeeded'/><arg type='ai' direction='out' name='idErrors'/></method>"
    "    <signal name='LayoutUpdated'><arg type='u' name='revision'/><arg type='i' name='parent'/></signal>"
    "    <signal name='ItemActivationRequested'><arg type='i' name='id'/><arg type='u' name='timestamp'/></signal>"
    "    <property name='Version' type='u' access='read'/>"
    "    <property name='TextDirection' type='s' access='read'/>"
    "    <property name='Status' type='s' access='read'/>"
    "    <property name='IconThemePath' type='as' access='read'/>"
    "  </interface>"
    PROPS_INTERFACE
    "</node>";

static gboolean try_register(gpointer data) {
  g_autoptr(GError) err = NULL;

  if (app.registered) {
    app.retry_id = 0;
    return G_SOURCE_REMOVE;
  }
  g_autoptr(GVariant) reply = g_dbus_connection_call_sync(
      app.bus, WATCHER_NAME, WATCHER_PATH, WATCHER_NAME, "RegisterStatusNotifierItem",
      g_variant_new("(s)", g_dbus_connection_get_unique_name(app.bus)), NULL, G_DBUS_CALL_FLAGS_NONE,
      5000, NULL, &err);

  app.retry_id = 0;
  if (reply != NULL) {
    app.registered = TRUE;
    g_message("strata-tray: registered with the tray");
    start_status_check();
    return G_SOURCE_REMOVE;
  }
  g_message("strata-tray: no tray to register with yet (%s); trying again", err->message);
  return G_SOURCE_CONTINUE;
}

static void schedule_register(void) {
  if (app.registered || app.retry_id != 0) return;
  app.retry_id = g_timeout_add(5000, try_register, NULL);
}

/* Waybar (or any other host) owns the watcher: register again whenever it appears or restarts. */
static void on_name_owner_changed(GDBusConnection *bus, const char *sender, const char *path,
                                  const char *interface, const char *signal, GVariant *params,
                                  gpointer data) {
  const char *name = NULL;
  const char *old_owner = NULL;
  const char *new_owner = NULL;

  (void)bus;
  (void)sender;
  (void)path;
  (void)interface;
  (void)signal;
  (void)data;
  g_variant_get(params, "(sss)", &name, &old_owner, &new_owner);
  if (!g_str_equal(name, WATCHER_NAME)) return;
  if (*new_owner != '\0') {
    app.registered = FALSE;
    if (try_register(NULL) == G_SOURCE_CONTINUE) schedule_register();
  } else if (*old_owner != '\0') {
    app.registered = FALSE; /* the tray host went away: wait for it to come back */
    schedule_register();
  }
}

/* ---------------------------------------------------------------- main */

static const GDBusInterfaceVTable vtable = {on_method_call, NULL, NULL};

static void export_object(const char *path, GDBusNodeInfo *info, const char *iface) {
  g_autoptr(GError) err = NULL;
  GDBusInterfaceInfo *interface = g_dbus_node_info_lookup_interface(info, iface);

  if (interface == NULL ||
      g_dbus_connection_register_object(app.bus, path, interface, &vtable, NULL, NULL, &err) == 0) {
    g_printerr("strata-tray: could not export %s as %s: %s\n", path, iface,
               err != NULL ? err->message : "?");
    exit(1);
  }
}

static GOptionEntry entries[] = {
    {"list", 0, 0, G_OPTION_ARG_STRING, &app.list_cmd, "command that lists the models to offer", "CMD"},
    {"start", 0, 0, G_OPTION_ARG_STRING, &app.start_tmpl, "command a model entry runs, with %s for the name", "CMD"},
    {"stop", 0, 0, G_OPTION_ARG_STRING, &app.stop_cmd, "command the \"Stop Strata\" entry runs", "CMD"},
    {"status", 0, 0, G_OPTION_ARG_STRING, &app.status_cmd, "command that reports what is serving", "CMD"},
    {"status-interval", 0, 0, G_OPTION_ARG_INT, &app.interval, "seconds between status checks (default 15)", "SECS"},
    {NULL, 0, 0, 0, NULL, NULL, NULL},
};

int main(int argc, char **argv) {
  g_autoptr(GOptionContext) options =
      g_option_context_new("- tray icon that starts and stops a strata launch");
  g_autoptr(GError) err = NULL;
  g_autoptr(GDBusNodeInfo) item_info = NULL;
  g_autoptr(GDBusNodeInfo) menu_info = NULL;

  g_option_context_add_main_entries(options, entries, NULL);
  if (!g_option_context_parse(options, &argc, &argv, &err)) {
    g_printerr("strata-tray: %s\n", err->message);
    return 1;
  }
  if (app.interval <= 0) app.interval = 15;

  app.models = g_ptr_array_new_with_free_func(g_free);
  app.serving_models = g_hash_table_new(g_str_hash, g_str_equal);

  app.loop = g_main_loop_new(NULL, FALSE);
  app.bus = g_bus_get_sync(G_BUS_TYPE_SESSION, NULL, &err);
  if (app.bus == NULL) {
    g_printerr("strata-tray: no session bus: %s\n", err->message);
    return 1;
  }
  g_dbus_connection_set_exit_on_close(app.bus, TRUE);

  item_info = g_dbus_node_info_new_for_xml(sni_xml, &err);
  menu_info = g_dbus_node_info_new_for_xml(menu_xml, &err);
  if (item_info == NULL || menu_info == NULL) {
    g_printerr("strata-tray: broken introspection: %s\n", err != NULL ? err->message : "?");
    return 1;
  }

  /* Two objects on one bus name: the item, and the menu it points at. */
  export_object(ITEM_PATH, item_info, SNI_IFACE);
  export_object(ITEM_PATH, item_info, PROPS_IFACE);
  export_object(MENU_PATH, menu_info, MENU_IFACE);
  export_object(MENU_PATH, menu_info, PROPS_IFACE);

  g_dbus_connection_signal_subscribe(app.bus, "org.freedesktop.DBus", "org.freedesktop.DBus",
                                    "NameOwnerChanged", "/org/freedesktop/DBus", NULL,
                                    G_DBUS_SIGNAL_FLAGS_NONE, on_name_owner_changed, NULL, NULL);

  if (try_register(NULL) == G_SOURCE_CONTINUE) schedule_register();
  refresh_model_list(); /* the menu can be filled before any tray host shows up */
  app.poll_id = g_timeout_add(app.interval * 1000, poll_tick, NULL);

  g_main_loop_run(app.loop);
  return 0;
}
