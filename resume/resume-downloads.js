/* Static downloads with filesystem-safe ISO 8601 UTC filenames. */
(function () {
    'use strict';
    function downloadName(extension, date = new Date()) {
        const timestamp = date.toISOString().replace(/[-:]/g, '').replace(/\.\d{3}Z$/, 'Z');
        return 'sean_hanna_resume_full_' + timestamp + '.' + extension;
    }
    function initialize(root = document) {
        root.querySelectorAll('a.resume-download-pdf, a.resume-download-docx').forEach(link => {
            if (link.dataset.downloadInitialized) return;
            link.dataset.downloadInitialized = 'true';
            const extension = link.classList.contains('resume-download-docx') ? 'docx' : 'pdf';
            const update = () => { link.download = downloadName(extension); };
            update();
            link.addEventListener('click', update);
        });
    }
    window.ResumeDownloads = Object.freeze({ initialize, downloadName });
    initialize();
})();
