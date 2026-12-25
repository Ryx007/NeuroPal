const { Schema, model } = require('mongoose');

// Reader annotations: highlights, bookmarks, and margin notes. Anchored to
// the document's word-index space (the same global index the karaoke reader
// uses), so an annotation survives re-renders and maps 1:1 onto the text
// view. `page` is stored when created from the Original-pages view.

const AnnotationSchema = new Schema(
    {
        userId: {
            type: Schema.Types.ObjectId,
            ref: 'User',
            required: true,
            index: true,
        },
        documentId: {
            type: Schema.Types.ObjectId,
            ref: 'Document',
            required: true,
            index: true,
        },

        kind: {
            type: String,
            enum: ['highlight', 'bookmark'],
            required: true,
        },

        // The id the device made for it (a UUID), so a phone can create,
        // edit and delete while offline and sync later. Rows from before
        // that go by their _id.
        clientId: { type: String, maxlength: 64 },
        // When the person changed it, by the device's clock: the newer copy
        // wins a merge (packages/reader newerAnnotation). `updatedAt` is only
        // when this row was last written.
        changedAt: { type: Date },

        // Word-index anchor: the word's index in a text document; in an EPUB
        // chapter × 1 000 000 + the word's index in that chapter (spine
        // order). For bookmarks wordEnd === wordStart.
        wordStart: { type: Number, required: true, min: 0 },
        wordEnd: { type: Number, required: true, min: 0 },

        // Display color (theme token name or hex) — highlights only.
        color: { type: String, trim: true, maxlength: 32 },

        // The selected text (or nearby text for bookmarks) so the annotation
        // is meaningful in lists even without loading the document.
        excerpt: { type: String, trim: true, maxlength: 600 },

        // Optional user note attached to a highlight.
        note: { type: String, trim: true, maxlength: 4000 },

        // Original-pages context, when known.
        page: { type: Number, min: 1 },
        // The printed page as the reader shows it ("12", "xiv").
        pageLabel: { type: String, trim: true, maxlength: 20 },

        deletedAt: { type: Date, default: null },
    },
    { timestamps: true },
);

AnnotationSchema.index({ userId: 1, documentId: 1, wordStart: 1 });
AnnotationSchema.index(
    { userId: 1, documentId: 1, clientId: 1 },
    { unique: true, partialFilterExpression: { clientId: { $type: 'string' } } },
);

module.exports = model('Annotation', AnnotationSchema);
