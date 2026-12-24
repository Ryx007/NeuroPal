// Child-process side of childJobs.js. Receives ONE job (childWork.js lists
// them), runs it, sends the result back, exits.
const { run } = require('./childWork');

// Off-heap memory (Buffers from unzipping) isn't bounded by
// --max-old-space-size, so watch the whole process too.
const RSS_LIMIT = Number(process.env.CHILD_RSS_LIMIT_MB || 700) * 1024 * 1024;
const guard = setInterval(() => {
    if (process.memoryUsage().rss > RSS_LIMIT) {
        process.send?.({ type: 'error', message: 'the file needs more memory to read than this server allows' });
        process.exit(3);
    }
}, 100);
guard.unref();

process.once('message', async (job) => {
    try {
        const result = await run(job, (done, total) => process.send?.({ type: 'progress', done, total }));
        process.send({ type: 'done', result }, () => process.exit(0));
    } catch (err) {
        process.send(
            { type: 'error', message: String(err?.message || err), status: err?.expose ? err.status : undefined },
            () => process.exit(1),
        );
    }
});
