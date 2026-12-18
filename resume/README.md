# Resume publishing

Commands below run from the repository root using PowerShell 7.4 or newer.

## Layout and ownership

- `resume.html` at the repository root: generated public entry document.
- `resume/data/resume.json`: reviewed public facts for the standard résumé.
- `resume/.private-resume/data/resume.json`: ignored master for applications,
  additional facts, assessments, and wording variants. The public build works
  on a clean checkout without this file.
- `resume/data/profiles/standard.json`: selections and presentation settings.
- `resume/templates/`: authored standard HTML and print styling.
- `resume/scripts/`: builders, validators, export helpers, and regression checks.
- `resume/resume-downloads.js` and `resume/resume-host.js`: authored website code.
- `resume/scripts/Resume.Word.js`: build-only native Word renderer.
- `resume/vendor/`: pinned build dependencies with licenses and hashes.
- `resume/resume-standard.html`, `resume-standard.json`, CSS, and cover pages:
  generated projections. Never edit these instead of their source files.
- `resume/sean_hanna_resume_full.pdf` and `.docx`: public generated downloads.
- `resume/.resume-preview/`: ignored standard browser QA artifacts; Nginx creates no snapshots.
- `resume/.private-resume/example/`: ignored confidential template, profile, references,
  renderer, and outputs. Private profiles use the private master when installed.

The builder writes the actual resume HTML at the site root, referencing assets
under `resume/`. The generated alias and cover document use relative assets in
that folder. `index.html` remains an authored navigation shell; `#resume` always
loads the generic document. There is no public private-package route or download.

The site panels use DemandJS prefetch links, loading each resume document on first
visibility and retaining it for later visits. `resume-host.js` prepares the fetched
HTML for the panel; it does not fetch documents or manage hash navigation. Without
JavaScript, a direct link opens the standalone resume. No resume iframes are used.

## Build and validate

```powershell
./resume/scripts/Build-ResumeExports.ps1
./resume/scripts/Build-ResumeExports.ps1 -PrivatePackagePath resume/.private-resume/example -RefreshPrivateArchive

# HTML/JSON/CSS only, or a non-mutating freshness check:
./resume/scripts/Build-Resume.ps1
./resume/scripts/Build-Resume.ps1 -Check

./resume/scripts/Test-Resume.ps1
./resume/scripts/Test-ResumeValidation.ps1
./resume/scripts/Test-ResumeRendering.ps1
./resume/scripts/Test-PrivateResumePackage.ps1
./resume/scripts/Test-ResumeBrowser.ps1
```

Full export requires installed Chrome/Edge; `-BrowserPath` selects another
Chromium installation. It verifies browser rendering and embedded data before
copying deliverables. Standard PDF pagination is checked at two Letter pages,
with three pages for cover-letter packages. Word has native document structures;
visual pagination still needs review in Word or LibreOffice. Word export excludes
the editable cover letter.

`Build-ResumeExports.ps1` runs three distinct steps: build HTML/JSON, generate
PDF/Word through `Export-ResumeDocuments.ps1`, then validate staged files through
`Test-ResumeBrowser.ps1` before copying them to the download locations. Generation
and validation share `Resume.Browser.ps1` for local Chromium access. Tests inspect
existing deliverables; their screenshots, print previews, and synthetic fixtures
are never published as downloads. Run the full build after changing resume data
before running browser validation alone.

To generate documents independently, without running browser QA or publishing:

```powershell
./resume/scripts/Export-ResumeDocuments.ps1 -HtmlPath resume/resume-standard.html -JsonPath resume/resume-standard.json -OutputDirectory resume/.resume-preview/exports
./resume/scripts/Test-ResumeBrowser.ps1 -ExportDirectory resume/.resume-preview/exports
```

`Build-Resume.ps1 -OutputDirectory` writes a standalone bundle into another
folder; it does not package the full website or change the root entry document.
The normal build updates the root entry and the artifacts under `resume/`.

## Downloads and embedded data

Stored PDF/Word deliverables use `sean_hanna_resume_full.<ext>`. Browser download
controls append the current UTC time in ISO 8601 basic format:
`sean_hanna_resume_full_YYYYMMDDTHHmmssZ.<ext>`. Both timestamps refresh on click.
This format is valid on Windows. Both links download prebuilt files; neither
generates a document in the visitor's browser. JavaScript-free downloads and
direct file URLs retain the stable filename. The DOCX and PDF libraries run only
in the local Chromium session launched by the PowerShell export workflow.
Private-template Word downloads use the same naming convention; their files remain private.

Generated PDFs attach the selected projection as `resume.json`, with MIME type
`application/json` and associated-file relationship `Data`. Word embeds the same
selected model as XML-escaped JSON in `customXml/resume-data.xml`, with namespace
`urn:rsndev:resume:1`; reading the root element's text recovers the JSON. Tests
reopen the serialized documents and compare their embedded data with the projection.
Neither format embeds the full canonical facts or editorial/interview notes.

HTML contains JSON-LD and the selected export model in non-printing script elements.
Ordinary **Print → Save as PDF** does not attach JSON; use **Download PDF** for that.
PDF processing uses locally vendored pdf-lib in the PowerShell/Chromium export
session. It does not load during ordinary site browsing. No Node.js is required.
Embedding is not a verified integration with any applicant tracking system.

## Private applications

Edit the private master first for new experience or tailored wording. Keep the
profile and its outputs under `resume/.private-resume/`. The standard renderer
selects the private master automatically for a profile in this directory.

```powershell
$application = 'resume/.private-resume/applications/example'
./resume/scripts/Build-Resume.ps1 -ProfilePath "$application/profile.json" -OutputDirectory "$application/resume"
```

Promote selected facts to the public source by hand after reviewing the wording.
Use the same record IDs for shared facts. Update the public profile when adding
or removing records. Changes to one file never silently update the other.
Back up the ignored data directory separately from application packages.

## Confidential package

The `example` path below is illustrative; replace it with your installed package.
Package paths are explicit, with no organization-specific defaults.

```powershell
./resume/scripts/Manage-PrivateResumePackage.ps1 -Action Import -PackagePath resume/.private-resume/example -ArchivePath C:/private/example-resume-private.zip
./resume/scripts/Build-PrivateResume.ps1 -PackagePath resume/.private-resume/example
./resume/scripts/Build-PrivateResume.ps1 -PackagePath resume/.private-resume/example -Check
# Run any additional rendering/validation tests documented by your package.
./resume/scripts/Test-ResumeBrowser.ps1 -PrivatePackagePath resume/.private-resume/example
./resume/scripts/Manage-PrivateResumePackage.ps1 -Action Export -PackagePath resume/.private-resume/example -IncludeArtifacts -Force
```

Private HTML/JSON/CSS and `sean_hanna_resume_full.pdf` / `.docx` live in
`resume/.private-resume/example/output/`. For package ID `example`, the default archive is
`resume/.private-resume/packages/example-resume-private.zip`. Export excludes disposable
`output/qa/` files. Import checks paths and SHA-256 hashes, refuses conflicting
files unless `-Force` is supplied, and never executes package code. Building does
execute package code, so use a trusted bundle. Hashes establish integrity, not
source authenticity. The ZIP is **not encrypted**; use approved private storage.
The source bundle depends on the canonical data and this repository's scripts.

Each package defines its own validation and publication checks. Use `-Draft` for unresolved
content; otherwise incomplete selections/assessments fail before rendering.
Private templates and source are in the read-only Nginx repository mount; all
preview/server configurations block `resume/.private-resume/`, `data/`, `templates/`,
`scripts/`, and `docs/` under `resume/`. For distribution, copy only the public site
files. Keep private source data and packages outside the deployed tree.

See [editing conventions](data/README.md), [architecture](docs/resume-architecture.md),
and the [data-quality report](docs/resume-data-quality.md).

## Package integration contract

An installed package supplies its own `package.json`, for example:

```json
{
  "version": 1,
  "id": "example",
  "entry": "scripts/Build-ExampleResume.ps1",
  "exportEntry": "scripts/Export-ExampleResume.ps1",
  "browserChecks": "scripts/Test-ExampleBrowser.ps1",
  "exports": { "pdf": "example.pdf", "docx": "example.docx" }
}
```

`entry` is the trusted build script. It receives `RepositoryRoot` (the `resume/`
directory), `PackageRoot`, `DataPath`, `OutputDirectory`, `Draft`, and `Check`.
The package owns its profile schema and can call `Test-Resume.ps1` with explicit
`-ProfileSchemaPath` and `-ProfileValidationPath`; the latter is trusted package
code dot-sourced after common validation for each profile. Without these overrides,
the shared validator uses the strict standard profile schema.

Full export requires `exportEntry`, `browserChecks`, and `exports`. The export
entry receives `RepositoryRoot`, `PackageRoot`, `OutputDirectory`, and optionally
`BrowserPath`. It calls `Export-ResumeDocuments.ps1` with its HTML, selected JSON,
and optional Word renderer, writing the declared filenames into `output/exports/`.
The browser script is dot-sourced in the local QA session with DevTools helpers,
`PrivatePackagePath`, `PrivateExportDirectory`, `privateManifest`, and `artifactRoot`.
It validates those existing files; any test-only artifacts go in `output/qa/private/`.
After all checks pass, the shared builder copies the staged files to
`output/sean_hanna_resume_full.pdf` / `.docx`. Standard exports use a separate
staging directory, so matching filenames cannot overwrite them. Additional private
rendering and schema regression tests belong in the package and are documented there.
