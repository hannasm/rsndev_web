# Public résumé review

The tracked source and published documents share one audience. Keep only
facts approved for public release in `data/resume.json`. Store interview
notes, assessments, client details, and tailored wording in the ignored
`.private-resume/data/` directory. Review free text manually, including
organization names, project descriptions, links, dates, and scale estimates.

## Before publishing

1. Run `./resume/scripts/Test-Resume.ps1 -ForPublication` from the repository root.
   Public validation rejects unselected records, variant maps, assessment
   evidence, and disclosure notes. It cannot determine whether ordinary prose
   contains confidential information.
2. Check the standard profile for the intended order and coverage. New private
   facts require an explicit public edit. The builder never drops sections
   to meet the page target.
3. Run `./resume/scripts/Build-ResumeExports.ps1` to regenerate the site and both
   downloads. Browser tests check page counts and compare the data embedded in
   the PDF and Word files with the selected public document.
4. Review the changes in Git, including generated HTML, JSON, and downloads.
   Check that only approved files are staged. Keep a separate secure backup of
   ignored files. Changes to the current tree leave previous revisions intact.
