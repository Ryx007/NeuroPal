// What a child process (childWorker.js) can be asked to do.
//   {kind:'extract', filePath, docType, opts, prepare}  → textExtractor.extractText,
//        plus `prepared` (chunks, chapters, pages) when prepare is set
//   {kind:'prepare', text, tocDraft, pagesText}         → prepareText
//   {kind:'epub-unpack', src, dest}                      → epubUnpack.unpackEpub

async function run(job, onProgress) {
    if (job.kind === 'extract') {
        const { extractText } = require('./textExtractor');
        const result = await extractText(job.filePath, job.docType, {
            ...job.opts,
            ...(onProgress ? { onOcrProgress: onProgress } : {}),
        });
        if (!job.prepare) return result;
        const { prepareText } = require('./prepareText');
        const { toc: tocDraft, pagesText, ...rest } = result;
        const prepared = result.text && result.text.trim() ? prepareText({ text: result.text, tocDraft, pagesText }) : null;
        return { ...rest, prepared };
    }
    if (job.kind === 'prepare') {
        return require('./prepareText').prepareText(job);
    }
    if (job.kind === 'epub-unpack') {
        return require('./epubUnpack').unpackEpub(job.src, job.dest);
    }
    throw new Error(`unknown job kind: ${job.kind}`);
}

module.exports = { run };
