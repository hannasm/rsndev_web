# Resume architecture and migration

## Original implementation audited (before migration)

The repository is a static website with no package manifest or tracked deployment
pipeline. `nginx.conf` supplies a local server configuration, and `CNAME` records
the public domain. The user confirmed historical Nginx hosting. No hosting change
is needed for this project; a future PowerShell preview server can be evaluated
independently when the user's reference implementation is available.

`index.html` has a hash-target shell and loads full HTML documents into its panels
with DemandJS. The resume panel loads `resume.html` and `resume_config.html`.
Cover-letter panels also load the resume, sometimes with
`display_resume_config.html`. `imports.js` writes stylesheet and script imports.
Global styling lives in `content.css`, `menu.css`, `fonts.css`, and related assets.

`resume.html` combines contact information, summary, a skill list, and a timeline
containing employment, education, training, projects, research, and awards. Its
inline styles control skill categories, timeline trimming, and simplified skill
layout through radio/checkbox inputs and sibling selectors. These interactions
are CSS-driven and should stay that way. Native disclosure elements can handle
future expandable sections.

JavaScript is nevertheless required to load the resume in the site shell and
apply configuration colors. `resume_config.html` randomizes colors and writes
inline styles and CSS rules; its MasonFlex initialization is commented out.
`display_resume_config.html` exposes the otherwise hidden configuration panel.
There is no persistent profile configuration or native DOCX renderer today.

Print rules already hide menus/controls and discourage timeline entry splitting.
They do not establish explicit Letter margins, and broad keep-together rules may
conflict with long documents. Resume heading selectors are global, multiple panels
can introduce duplicate input IDs/names, and hidden filter inputs lose keyboard
focus because they use `display: none`. The color code targets `div.skill` while
the current skill elements are `li`. These should be corrected during rendering
integration, not through unrelated global changes in the data phase.

The hidden `promptInjection` container contains separately maintained JSON-LD with
a trailing comma that fails strict JSON parsing. Its CSS attempts to print almost
invisible script text. Content has drifted from the visible resume, including
omitted MIT training and an older occupation title. Contact details are repeated
in the cover letter as well. The generated replacement should use an ordinary
non-rendering `application/ld+json` script, with no invisible printable content.

The checked-in server configuration does not document how extensionless `/resume`
resolves in production. Preserve `/resume`, the hash route, and cover-letter routes
when integrating the new page; verify actual behavior rather than assuming a
hosting rewrite. Browser, print, and production-route checks remain future work.

## Decisions

1. The standard profile reads only reviewed public data from `data/resume.json`.
   Private profiles read the full source under `.private-resume/data/`.
   Both data files use the same schema and stable identifiers.
2. Explicit profiles reference stable IDs. The public template is `standard`; private templates live in packages such as
   `example`. Targeted profiles reference their chosen template without inheritance.
3. Consulting engagements are independent of employment. Acquisition transitions
   retain continuous employment and both recognizable organization names.
4. JSON Schema handles shapes and allowed values. PowerShell handles identity,
   reference resolution, calendar validity, chronology, and publication rules.
5. PowerShell is the development toolchain. No Node.js, package manager, runtime
   framework, database, or application server is introduced.
6. `Build-Resume.ps1` resolves a standard profile once, then produces static HTML,
   public JSON-LD, and a sanitized export payload. HTML content and styles must be
   available without JavaScript; CSS handles simple presentation controls.
7. Browser printing supplies PDF with template-specific Letter print CSS. A
   locally stored, pinned DOCX library generates native Word structures during
   the export build. DOCX formatting is implemented explicitly, not translated from CSS.
8. Public generated artifacts will be checked in and remain static Nginx-served files.
   Source JSON, templates, and generated files must have a clear ownership rule.
   `Build-Resume.ps1 -Check` detects stale artifacts without modifying them.

## Incremental delivery

The data-and-validation phase adds canonical data, schemas, profile selections,
PowerShell validation, regression checks, and the data-quality report. The original
website files stay operational while the new model is reviewed.

The standard HTML now lives at `resume.html` with `resume-standard.html` as an
alias. `resume/templates/standard.html`, `standard.css`, and
`print.css` define the presentation. PowerShell resolves content and wording,
escapes values, and generates static HTML, CSS, and a sanitized document JSON file.
Accomplishments are assigned once, with dedicated engagements/projects preferred
over employment. The draft has a restrained single-column layout, public contact
links, CSS radio filtering, and responsive screen styles. The filters support
overlapping categories and retain keyboard focus. Letter print CSS resets filters
to show all selected skills, hides controls, and permits long career entries to
span pages while keeping individual bullets together.

The standalone page uses neither DemandJS nor `imports.js`. It opens directly from
disk and requires no page JavaScript for reading. Its JSON-LD includes selected Person, current
Organization/Occupation, credential, education, and CreativeWork information.
Historical employers are not described as current employers; partial dates are
not fabricated into exact Schema.org dates. Schema.org vocabulary references:
[Person](https://schema.org/Person) and
[EducationalOccupationalCredential](https://schema.org/EducationalOccupationalCredential).

The standard page has a canonical link to `/resume`. `nginx.conf` explicitly maps
that extensionless URL to the generated file and redirects `/resume/` to `/resume`.
The running server has not been reconfigured or reloaded; Nginx syntax validation
must run on the hosting machine where Nginx is installed.

The builder never modifies `index.html`. Its panels use the existing DemandJS
`link rel="prefetch" type="text/html" class="demand"` convention to load root
`resume.html` and `resume/resume-cover.html` when first visible. DemandJS owns
visibility detection, fetching, insertion, and reuse on subsequent visits. There
are no resume iframes or separate hash-driven fetches. A noscript direct link
opens the standalone document when JavaScript is unavailable.
`resume/resume-host.js` adapts the fetched HTML through the DemandJS HTML handler,
assigning unique IDs and radio names per panel, preserving generated print settings,
resolving relative downloads, and initializing download filenames and cover controls.
Filter CSS uses input values, and selectors
affecting the site's flex layout are scoped to active resume routes. Print CSS
includes only the active resume panel and uses a named Letter page.

Cover-letter fields retain their existing behavior, with unique IDs and accessible
labels. `resume/templates/cover.html` owns its prose; contact information is generated
from the canonical person record and no street address is copied. A misspelled
script type was corrected, and the obsolete current-job wording was made generic.
Both cover-letter routes now use the same deterministic resume styling; their old
random color configuration is retired. The two old configuration HTML URLs remain
compatibility links. Markdown conversion is guarded so an unavailable remote
converter cannot prevent unrelated HTML panels from loading through DemandJS.

Native DOCX output now uses the same selected-content contract, with checks for
content parity and private-field exclusion. `Resume.ExportData.ps1` injects the
vendored docx 9.16.2 bundle and `scripts/Resume.Word.js` into the local build's Chromium
session, then generates Word from the selected JSON projection. Website pages
load only the small `resume-downloads.js` helper to timestamp static file downloads.
Word output uses native headings, paragraphs, bullet lists,
hyperlinks, Letter page settings, explicit page breaks, and headers/footers with
page-number fields. It exports the resume only; cover-letter editing remains a
browser-print feature. Export failures stop the build. The library is
pinned with its MIT license and hash in `vendor/docx-9.16.2/README.md`.

`Build-ResumeExports.ps1` builds the selected projections, invokes
`Export-ResumeDocuments.ps1` to generate staged PDF/DOCX files, then runs
`Test-ResumeBrowser.ps1` against those files before copying them to the public
`resume/` folder. Generation does not invoke tests; browser tests only inspect
the deliverables and create separate QA previews/fixtures. Both use the shared
Chromium lifecycle and transport in `Resume.Browser.ps1`. Its optional
private-package argument keeps all private deliverables under the ignored package.
Static PDF and Word downloads survive integration into `#resume` and work without
JavaScript on the standalone page. Neither generation library loads for visitors.

`resume/scripts/Resume.Pdf.js` uses pinned pdf-lib 1.17.1 during export to attach the exact
selected JSON projection as `resume.json` (`application/json`, AFRelationship
`Data`). It reopens the saved PDF and verifies the attachment bytes and page count.
The shared Word packer stores the selected model as escaped JSON text in a related
custom XML part (`customXml/resume-data.xml`, namespace `urn:rsndev:resume:1`).
Word checks extract the ZIP part and compare the parsed JSON with the projection.
HTML scripts remain non-printing; ordinary browser printing does not preserve
those scripts or create attachments. These attachments are data, not invisible
resume body text, and make no claim of automatic ingestion by recruiting systems.

Private renderers, schemas, profiles, artwork, reference documents, and outputs belong
to the ignored `resume/.private-resume/example/` package. `Build-PrivateResume.ps1 -PackagePath resume/.private-resume/example -Draft`
loads that package with the private master when installed. There is no public private-package hash
panel or generated private document in the site root. The build-only Word renderer allows
the package to register its own renderer without embedding branded formatting in
public code. A non-draft private build rejects review selections and incomplete
skill assessments or spoken-language entries before writing.

`Manage-PrivateResumePackage.ps1` exports/imports a ZIP with a hash manifest,
optionally including output. Import validates paths and hashes and does not run
scripts. The ZIP is not encrypted and must remain in approved private storage.
The default preview and Nginx configuration deny private paths; Git ignores alone
do not protect a working checkout served over HTTP. Prefer a deployment containing
only public files. See the root README for commands and hosting requirements.
Detailed template measurements remain in the private package, not these docs.

## Standard resume validation

`Test-ResumeRendering.ps1` checks selected content, one-time accomplishment
placement, named variants, section order, safe escaping, metadata exclusion,
JSON-LD, and deterministic/stale-output behavior with isolated fixtures.

`Test-ResumeBrowser.ps1` is optional PowerShell-only local QA using an installed
Chrome/Edge executable and its DevTools protocol. It launches a separate hidden
browser and disposable profile, disables page JavaScript, exercises keyboard
filtering, checks 1280px/390px/320px layouts, and writes screenshots and a PDF into
the ignored `resume/.resume-preview/` directory. The standard draft was verified to
print to two US Letter pages with browser headers/footers disabled. Other browser
engines and manually changed print settings may paginate differently. The QA PDF
is not a deployed artifact, and automated PDF generation is not required to use
the resume. Protocol references:
[Chrome headless](https://developer.chrome.com/docs/chromium/headless) and
[Page.printToPDF](https://chromedevtools.github.io/devtools-protocol/tot/Page/#method-printToPDF).

The browser check now also launches `Start-ResumePreview.ps1` temporarily to test
the extensionless URL, integrated hash routes, mobile flex layout, editable cover
fields, and unrelated DemandJS navigation. It stops its server and browser after
testing. The preview server listens only on loopback and serves static GET/HEAD
requests; it does not replace Nginx or implement production hosting.

The generated DOCX is inspected as ZIP/XML. Checks confirm valid OOXML parts,
native lists, headers, footers, page-number fields, Letter dimensions, and inclusion
of every selected content item independently of screen filtering. Native Word
pagination has not been visually verified in Word or LibreOffice. The two-page
resume and three-page cover-letter packages refer to browser PDF output.
