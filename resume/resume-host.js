/* DemandJS owns visibility detection, fetching, and one-time insertion.
   This adapter prepares standalone resume documents for the site's panels. */
(function () {
    'use strict';
    function inject(demand, target, html) {
        const panel = target.closest('main.resume-host');
        const source = target.href;
        const parsed = new DOMParser().parseFromString(html, 'text/html');
        // Imported documents can live below the site root. Resolve their
        // resource/download links relative to the document that owns them.
        parsed.querySelectorAll('[href], [src]').forEach(element => {
            for (const attribute of ['href', 'src']) {
                const value = element.getAttribute(attribute);
                if (value && !value.startsWith('#')) element.setAttribute(attribute, new URL(value, new URL(source, location.href)).href);
            }
        });
        const wrapper = document.createElement('div');
        wrapper.className = 'resume-document resume-embedded';
        // Include the generated page/font settings without duplicating them
        // in the authored site shell. Only these local authored pages load.
        parsed.head.querySelectorAll('style').forEach(style => wrapper.appendChild(document.importNode(style, true)));
        for (const child of parsed.body.children) {
            if (child.matches('script:not([type="application/json"]), .resume-skip-link, .resume-footer')) continue;
            let copy = document.importNode(child, true);
            if (copy.tagName === 'MAIN') {
                const div = document.createElement('div');
                for (const attribute of copy.attributes) div.setAttribute(attribute.name, attribute.value);
                div.append(...copy.childNodes);
                copy = div;
            }
            if (copy.matches('.resume-toolbar')) {
                copy.querySelectorAll('a:not(.resume-download-pdf):not(.resume-download-docx)').forEach(link => link.remove());
                const link = document.createElement('a');
                link.href = source;
                link.textContent = 'Standalone / print view';
                copy.prepend(link);
            }
            wrapper.appendChild(copy);
        }
        wrapper.querySelectorAll('[id], [for], [aria-labelledby], [name]').forEach(element => {
            for (const attribute of ['id', 'for', 'aria-labelledby', 'name']) {
                if (element.hasAttribute(attribute)) element.setAttribute(attribute, element.getAttribute(attribute).split(' ').map(value => panel.id + '-' + value).join(' '));
            }
        });
        // Let DemandJS register the inserted content and complete its own load.
        demand.injectHtml(target, '<body>' + wrapper.outerHTML + '</body>');
        const inserted = panel.querySelector('.resume-embedded');
        // Bind cover controls on the inserted nodes, after DemandJS parses them.
        inserted.querySelectorAll('input[onchange]').forEach(input => {
            input.removeAttribute('onchange');
            input.addEventListener('change', () => {
                for (const suffix of ['_value', '_value_2']) {
                    const output = document.getElementById(input.id + suffix);
                    if (output) output.textContent = input.value;
                }
            });
        });
        panel.dataset.resumeLoaded = 'true';
        if (window.ResumeDownloads) window.ResumeDownloads.initialize(panel);
    }
    window.ResumeHost = Object.freeze({ inject });
})();
