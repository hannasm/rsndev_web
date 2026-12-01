/* Build-only native DOCX renderer, injected by the PowerShell export workflow. */
(function () {
    'use strict';
    const templates = new Map();

    // Store only the already-selected export model, never the authored facts or
    // interview notes. A related custom XML part survives native Word export
    // without adding invisible text to the document body.
    function packDocument(document, model, d) {
        const escape = value => String(value).replace(/&/g, '&amp;').replace(/</g, '&lt;').replace(/>/g, '&gt;').replace(/"/g, '&quot;');
        const ns = 'urn:rsndev:resume:1';
        const xml = '<?xml version="1.0" encoding="UTF-8" standalone="yes"?>';
        // getRandomValues also works on locally hosted HTTP pages, where
        // randomUUID may be unavailable because the origin is not secure.
        const idBytes = crypto.getRandomValues(new Uint8Array(16));
        idBytes[6] = (idBytes[6] & 15) | 64;
        idBytes[8] = (idBytes[8] & 63) | 128;
        const idHex = Array.from(idBytes, b => b.toString(16).padStart(2, '0')).join('');
        const itemId = idHex.replace(/^(........)(....)(....)(....)(............)$/, '$1-$2-$3-$4-$5').toUpperCase();
        document.Document.Relationships.addRelationship('ResumeData',
            'http://schemas.openxmlformats.org/officeDocument/2006/relationships/customXml', '../customXml/resume-data.xml');
        document.ContentTypes.addOverride('application/xml', '/customXml/resume-data.xml');
        document.ContentTypes.addOverride('application/vnd.openxmlformats-officedocument.customXmlProperties+xml', '/customXml/resume-data-properties.xml');
        return d.Packer.toBlob(document, undefined, [
            { path: 'customXml/resume-data.xml', data: xml + '<resumeData xmlns="' + ns + '" contentType="application/json" profile="' + escape(model.profile) + '">' + escape(JSON.stringify(model)) + '</resumeData>' },
            { path: 'customXml/resume-data-properties.xml', data: xml + '<ds:datastoreItem ds:itemID="{' + itemId + '}" xmlns:ds="http://schemas.openxmlformats.org/officeDocument/2006/customXml"><ds:schemaRefs><ds:schemaRef ds:uri="' + ns + '"/></ds:schemaRefs></ds:datastoreItem>' },
            { path: 'customXml/_rels/resume-data.xml.rels', data: xml + '<Relationships xmlns="http://schemas.openxmlformats.org/package/2006/relationships"><Relationship Id="rIdProperties" Type="http://schemas.openxmlformats.org/officeDocument/2006/relationships/customXmlProps" Target="resume-data-properties.xml"/></Relationships>' }
        ]);
    }

    async function createBlob(model) {
        if (model.version !== 1 || (model.template !== 'standard' && !templates.has(model.template))) throw new Error('This resume template does not support Word export yet.');
        const d = window.docx;
        if (!d) throw new Error('The export workflow must load the DOCX library first.');
        if (templates.has(model.template)) return templates.get(model.template)(model, d);
        const fontSize = Math.round(model.presentation.fontSizePt * 2);
        const accent = '174E70';
        const text = (value, options = {}) => new d.TextRun({ text: String(value), ...options });
        const paragraph = (value, options = {}) => new d.Paragraph({ children: [text(value)], spacing: { after: 80 }, ...options });
        const link = (label, url) => new d.ExternalHyperlink({ link: url, children: [text(label, { style: 'Hyperlink' })] });
        const bullet = value => paragraph(value, { bullet: { level: 0 }, keepLines: true, spacing: { after: 70 } });
        const children = [
            paragraph(model.person.name, { heading: d.HeadingLevel.TITLE, spacing: { after: 100 } }),
            paragraph(model.person.headline, { spacing: { after: 120 } }),
            new d.Paragraph({ children: [text(model.person.location + '  |  '), link(model.person.email, 'mailto:' + model.person.email), text('  |  '), link(model.person.telephone, 'tel:' + model.person.telephone.replace(/[ -]/g, ''))], spacing: { after: 60 } }),
            new d.Paragraph({ children: [link(model.person.website.replace(/^https:\/\//, '').replace(/\/$/, ''), model.person.website), ...model.person.links.flatMap(item => [text('  |  '), link(item.url.replace(/^https:\/\//, '').replace(/\/$/, ''), item.url)])], spacing: { after: 140 } })
        ];
        for (const section of model.sections) {
            children.push(paragraph(section.title, { heading: d.HeadingLevel.HEADING_1, pageBreakBefore: section.pageBreakBefore, keepNext: true, spacing: { before: 160, after: 90 } }));
            if (section.id === 'summary') { children.push(paragraph(section.text)); continue; }
            if (section.id === 'skills') {
                const runs = [];
                for (const item of section.items) {
                    if (runs.length) runs.push(text(' · '));
                    runs.push(text(item.name, { bold: item.emphasized }));
                    if (item.description) runs.push(text(' — ' + item.description));
                }
                children.push(new d.Paragraph({ children: runs, spacing: { after: 80 } }));
                continue;
            }
            if (section.id === 'accomplishments') {
                for (const item of section.items) children.push(bullet(item.text));
                continue;
            }
            for (const item of section.items) {
                children.push(new d.Paragraph({
                    children: [item.url ? link(item.heading, item.url) : text(item.heading, { bold: true }), ...(item.dateLabel ? [text('  |  ' + item.dateLabel, { size: fontSize - 2, color: '45556A' })] : [])],
                    heading: d.HeadingLevel.HEADING_2, keepNext: true, spacing: { before: 120, after: 40 }
                }));
                if (item.subtitle) children.push(paragraph(item.subtitle, { keepNext: true, spacing: { after: 40 } }));
                for (const note of item.notes || []) children.push(paragraph(note, { keepNext: true, spacing: { after: 40 } }));
                if (item.summary) children.push(paragraph(item.summary));
                for (const value of item.responsibilities || []) children.push(bullet(value));
                for (const value of item.accomplishments || []) children.push(bullet(value.text));
                if (item.technicalScope) children.push(paragraph('Technical scope: ' + item.technicalScope));
            }
        }
        const margin = Math.round(model.presentation.marginInches * 1440);
        const document = new d.Document({
            creator: model.person.name,
            title: model.person.name + ' — Resume',
            description: model.person.headline,
            styles: {
                default: {
                    document: { run: { font: model.presentation.fontFamily, size: fontSize, color: '182637' }, paragraph: { spacing: { line: 260 } } },
                    title: { run: { size: 48, bold: true, color: '182637' } },
                    heading1: { run: { size: fontSize, bold: true, color: accent } },
                    heading2: { run: { size: fontSize, bold: true, color: '182637' } }
                }
            },
            sections: [{
                properties: { page: { size: { width: 12240, height: 15840 }, margin: { top: margin, right: margin, bottom: margin, left: margin, header: 300, footer: 300 } } },
                headers: { default: new d.Header({ children: [paragraph(model.person.name + ' · Resume', { spacing: { after: 0 } })] }) },
                footers: { default: new d.Footer({ children: [new d.Paragraph({ alignment: d.AlignmentType.RIGHT, children: [text('Page '), new d.TextRun({ children: [d.PageNumber.CURRENT] }), text(' of '), new d.TextRun({ children: [d.PageNumber.TOTAL_PAGES] })] })] }) },
                children
            }]
        });
        return packDocument(document, model, d);
    }

    window.ResumeDocx = Object.freeze({ createBlob, packDocument, registerTemplate(name, renderer) {
        if (name === 'standard' || typeof renderer !== 'function' || templates.has(name)) throw new Error('Invalid or duplicate Word template registration.');
        templates.set(name, renderer);
    } });

})();

