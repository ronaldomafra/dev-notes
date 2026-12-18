project(
  'io.github.ronaldomafra.DevNotes',
  ['c', 'vala'],
  version: '1.2.0',
  meson_version: '>= 0.59.4',
  default_options: [
    'warning_level=2',
  ],
)

i18n = import('i18n')
gnome = import('gnome')

app_id = meson.project_name()
version = meson.project_version()

add_project_arguments(
  [
    '--enable-experimental',
  ],
  language: 'vala'
)

subdir('lib')
subdir('po')
subdir('data')
subdir('src')
subdir('search-provider')
subdir('mcp')

# Editores embutidos (sem internet): draw.io enxuto e Excalidraw.
web_dir = get_option('datadir') / 'dev-notes' / 'web'
install_subdir('web/drawio', install_dir: web_dir)
install_subdir('web/excalidraw/app', install_dir: web_dir / 'excalidraw', strip_directory: true)

gnome.post_install(
  glib_compile_schemas: true,
  gtk_update_icon_cache: true,
  update_desktop_database: true
)
