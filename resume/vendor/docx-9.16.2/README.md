# docx browser bundle

Pinned version: **9.16.2**, MIT license (see `LICENSE`).

- Project: https://github.com/dolanmiu/docx
- Browser file: https://unpkg.com/docx@9.16.2/dist/index.iife.js
- License: https://unpkg.com/docx@9.16.2/LICENSE
- npm metadata: https://registry.npmjs.org/docx/9.16.2
- `index.iife.js` SHA-256: `1280B200B7384C883A64E524EC9281C09E92D3E0016D459D1F58A2C30B62EC0A`

This upstream prebuilt file is vendored unchanged. No npm installation or Node.js
build is required. `scripts/Resume.ExportData.ps1` injects it and `scripts/Resume.Word.js`
into local Chromium during the export build. Website downloads serve the prebuilt
Word file and never load this library. No runtime copy is fetched from a CDN.

For updates, select an explicit version, download its browser bundle and license,
record the new hash, update the path in `scripts/Resume.ExportData.ps1`, and run browser/DOCX
validation. Do not replace the file using an unpinned `latest` URL.
