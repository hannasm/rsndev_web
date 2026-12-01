/* Build-time PDF post-processing, evaluated by PowerShell in local Chromium.
   No page includes this helper or loads pdf-lib during ordinary browsing. */
(function () {
    'use strict';
    const p = globalThis.PDFLib;
    globalThis.ResumePdf = Object.freeze({
        async attach(pdfBase64, json) {
            const model = JSON.parse(json);
            if (model.version !== 1 || typeof model.template !== 'string' || !/^[a-z][a-z0-9]*(-[a-z0-9]+)*$/.test(model.template)) throw new Error('Expected a selected resume export model.');
            const pdf = await p.PDFDocument.load(pdfBase64, { updateMetadata: false });
            if (pdf.catalog.has(p.PDFName.of('AF')) || pdf.catalog.lookupMaybe(p.PDFName.of('Names'), p.PDFDict)?.has(p.PDFName.of('EmbeddedFiles'))) {
                throw new Error('Input PDF already has attachments; regenerate from HTML first.');
            }
            await pdf.attach(new TextEncoder().encode(json), 'resume.json', {
                mimeType: 'application/json',
                description: 'Selected resume data (' + model.profile + ')',
                afRelationship: p.AFRelationship.Data
            });
            const result = await pdf.saveAsBase64({ useObjectStreams: false });
            // Re-open the saved file, not the in-memory object, to verify the
            // attachment, relation, MIME type, bytes, and page count survived.
            const actual = await this.inspect(result);
            if (actual.json !== json || actual.pages !== pdf.getPageCount() || actual.name !== 'resume.json' || actual.mimeType !== 'application/json' || actual.relationship !== 'Data') {
                throw new Error('PDF attachment round-trip failed.');
            }
            return result;
        },
        async inspect(pdfBase64) {
            const pdf = await p.PDFDocument.load(pdfBase64, { updateMetadata: false });
            const names = pdf.catalog.lookup(p.PDFName.of('Names'), p.PDFDict)
                .lookup(p.PDFName.of('EmbeddedFiles'), p.PDFDict).lookup(p.PDFName.of('Names'), p.PDFArray);
            if (names.size() !== 2) throw new Error('Expected exactly one resume attachment.');
            const ref = names.get(1);
            const associated = pdf.catalog.lookup(p.PDFName.of('AF'), p.PDFArray);
            if (associated.size() !== 1 || associated.get(0).toString() !== ref.toString()) throw new Error('Attachment association missing.');
            const spec = pdf.context.lookup(ref, p.PDFDict);
            const stream = spec.lookup(p.PDFName.of('EF'), p.PDFDict).lookup(p.PDFName.of('F'), p.PDFRawStream);
            return {
                pages: pdf.getPageCount(), name: names.lookup(0).decodeText(),
                mimeType: stream.dict.lookup(p.PDFName.of('Subtype'), p.PDFName).decodeText(),
                relationship: spec.lookup(p.PDFName.of('AFRelationship'), p.PDFName).decodeText(),
                json: new TextDecoder('utf-8', { fatal: true }).decode(p.decodePDFRawStream(stream).decode())
            };
        }
    });
})();
