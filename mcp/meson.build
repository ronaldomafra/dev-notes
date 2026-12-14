# devnotes-mcp: servidor MCP (Model Context Protocol) por stdio, para agentes
# como Claude Code e Codex. Roda dentro do Flatpak do app:
#   flatpak run --command=devnotes-mcp io.github.ronaldomafra.DevNotes
# Plano e decisões: docs/PLANO-MCP.md

mcp_conf = configuration_data()
mcp_conf.set_quoted('APP_ID', app_id)
mcp_conf.set_quoted('VERSION', version)
mcp_conf.set_quoted('GNOMELOCALEDIR', get_option('prefix') / get_option('localedir'))
mcp_conf.set_quoted('PKGDATADIR', get_option('prefix') / get_option('datadir') / 'dev-notes')
configure_file(output: 'config.h', configuration: mcp_conf)

mcp_resources = gnome.compile_resources('mcp-resources',
  'devnotes-mcp.gresource.xml',
  source_dir: meson.project_source_root() / 'src',
  c_name: 'devnotes_mcp'
)

mcp_sources = [
  'main.vala',
  'transport.vala',
  'server.vala',
  'tool.vala',
  'notes.vala',
  'tools/notebook_tools.vala',
  'tools/note_write_tools.vala',
  'tools/folder_tools.vala',
  'tools/diagram_tools.vala',
  'drawio_renderer.vala',
  'permission.vala',
  meson.project_source_root() / 'src/ui/diagram/editor_scheme.vala',
  lib_sources,
  mcp_resources,
]

executable(
  'devnotes-mcp',
  mcp_sources,
  dependencies: [
    dependency('glib-2.0'),
    dependency('gobject-2.0'),
    dependency('gio-2.0'),
    dependency('gio-unix-2.0'),
    dependency('gtk4'),
    dependency('gee-0.8'),
    dependency('libadwaita-1'),
    dependency('webkitgtk-6.0'),
    dependency('json-glib-1.0'),
    meson.get_compiler('vala').find_library('posix'),
  ],
  c_args: [
    '-DGETTEXT_PACKAGE="' + app_id + '"',
    '-DG_LOG_DOMAIN="DevNotesMcp"',
  ],
  vala_args: [
    meson.project_source_root() / 'src/config.vapi',
    '--target-glib=2.72.1',
  ],
  install: true,
)
