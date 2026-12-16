/* passport-tap: GTK2 module. A tap (press and release on the same item, without
 * panning) activates a GtkIconView item, as on the N900. Maemo Leste's GTK only
 * activates icon-view items on a double click, which HildonPannableArea does not
 * pass through, so Settings items only highlight on this phone.
 * Load with GTK_MODULES=passport-tap. */
#include <gtk/gtk.h>

#define PRESS_KEY "passport-tap-press"

static gboolean on_press(GSignalInvocationHint *hint, guint n, const GValue *v, gpointer d)
{
    GObject *o = g_value_get_object(&v[0]);
    if (!GTK_IS_ICON_VIEW(o)) return TRUE;
    GdkEventButton *ev = (GdkEventButton *) g_value_get_boxed(&v[1]);
    if (!ev || ev->button != 1 || ev->type != GDK_BUTTON_PRESS) return TRUE;
    GtkTreePath *p = gtk_icon_view_get_path_at_pos(GTK_ICON_VIEW(o), (gint) ev->x, (gint) ev->y);
    g_object_set_data_full(o, PRESS_KEY, p, (GDestroyNotify) gtk_tree_path_free);
    return TRUE;
}

static gboolean on_release(GSignalInvocationHint *hint, guint n, const GValue *v, gpointer d)
{
    GObject *o = g_value_get_object(&v[0]);
    if (!GTK_IS_ICON_VIEW(o)) return TRUE;
    GdkEventButton *ev = (GdkEventButton *) g_value_get_boxed(&v[1]);
    GtkTreePath *pressed = g_object_get_data(o, PRESS_KEY);
    if (!ev || ev->button != 1 || !pressed) return TRUE;
    GtkTreePath *p = gtk_icon_view_get_path_at_pos(GTK_ICON_VIEW(o), (gint) ev->x, (gint) ev->y);
    if (p && gtk_tree_path_compare(p, pressed) == 0)
        gtk_icon_view_item_activated(GTK_ICON_VIEW(o), p);
    if (p) gtk_tree_path_free(p);
    g_object_set_data(o, PRESS_KEY, NULL);
    return TRUE;
}

G_MODULE_EXPORT void gtk_module_init(gint *argc, gchar ***argv)
{
    GType t = GTK_TYPE_WIDGET;
    g_type_class_ref(t);
    g_signal_add_emission_hook(g_signal_lookup("button-press-event", t), 0, on_press, NULL, NULL);
    g_signal_add_emission_hook(g_signal_lookup("button-release-event", t), 0, on_release, NULL, NULL);
}
