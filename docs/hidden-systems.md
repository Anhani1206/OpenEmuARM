# System visibility

No systems are intentionally hidden from the user interface in the current
build. Pokémon Mini appears in the console list when both its PokeMini core and
`Pokemon mini.oesystemplugin` are bundled in the app.

The PokeMini system plugin is outside the main app target. Both
`Scripts/release.sh` and `Scripts/notarize.sh` use
`Scripts/bundle-pokemini-system-plugin.sh` to add it before the app is signed.

Neo Geo is enabled once per library database when its system plugin is
available. Later changes made by the user are preserved.
