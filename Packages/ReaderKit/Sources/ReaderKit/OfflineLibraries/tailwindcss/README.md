# Tailwind CSS in the browser (MIT, see LICENSE)

Unmodified files. Versions 3 and 4 name classes and read their settings differently, so
each note gets the one it asks for.

| File | Version | Source |
|---|---|---|
| `play-3.js` | 3.4.17 | https://cdn.tailwindcss.com/3.4.17 |
| `play-3-plugins.js` | 3.4.17 | https://cdn.tailwindcss.com/3.4.17?plugins=forms,typography,aspect-ratio,container-queries |
| `browser-4.js` | 4.3.5 | `package/dist/index.global.js` of https://registry.npmjs.org/@tailwindcss/browser/-/browser-4.3.5.tgz |

Package integrity of `browser-4.js`:
`sha512-jm+efl1BzNaCMLSd1gSApQjaXYbuiwUtJLVPA2JVEZqN1MluOlZLR2LVnWvokY9B6Di1uJKq4SGMS/rupr0kbg==`.
The Play CDN publishes no checksum; ours are in `scripts/offline_libraries.json`.

`play-3-plugins.js` serves every `?plugins=` list. A note that asks for one plugin gets all
four; only the forms plugin changes elements on its own (the look of plain inputs).
