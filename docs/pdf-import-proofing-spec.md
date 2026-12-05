# PDF import, Proof, and Source Lens

Status: implemented in the native iOS app on 2026-08-15.

This is a local-first source workflow for turning a PDF into reviewable reading
text. It is not a promise that arbitrary PDF layout can be converted perfectly,
and it is not a general-purpose Markdown exporter. Skim keeps the original PDF,
shows its interpretation beside that source, and asks the reader to approve the
result before it enters Reads.

## User flow

1. **Choose a source.** Import one PDF from Files, open a PDF into Skim, or enter
   a direct public HTTPS PDF link. A link that requires a browser session must be
   downloaded first and attached from Files.
2. **Stage a private copy.** Skim copies the file into its Application Support
   container. Link downloads go directly from the host to an ephemeral local
   file; they do not pass through an OCR service.
3. **Inspect and extract.** Skim checks the PDF signature, permissions, password,
   page count, and file size. It extracts pages sequentially and checkpoints each
   completed page.
4. **Proof beside the source.** Before sectioning, the original PDF and parsed
   reading blocks share one review surface. Regular-width iPads use a draggable
   split view; compact layouts switch between Source and Reading Text. Linked
   scrolling follows semantic blocks rather than assuming that equal scroll
   percentages represent the same content.
5. **Review the reading path.** Skim proposes sections from the authored PDF
   outline, corrected headings, a recognized contents page, or conservative
   word-count fallback—in that order. The reader can rename, reorder, include,
   exclude, split, or merge those sections.
6. **Add to Reads.** Each approved section becomes a child read under one PDF
   document in the library. Import completion does not replace a read already in
   progress.
7. **Return to the source while reading.** Source Lens opens the matched word or
   passage as a cropped PDF view, can expand to the full native page, can restart
   reading at the matched block, and can save a source issue flag.
8. **Revise an approved document.** A retained PDF's library menu exposes
   **Review Proof**. It reopens the saved source, blocks, and flags; corrections
   autosave in Proof, and existing child reads remain available until the revised
   section plan is explicitly approved.

## Extraction architecture

- `PDFDownloadService` accepts only HTTPS URLs without embedded credentials. It
  uses an ephemeral `URLSession` with cookies, credential storage, and caching
  disabled; guards redirects; streams to disk; rejects HTML responses; and
  enforces the byte limit while downloading. Durable link provenance stores
  only the HTTPS origin (including an explicit port), never URL credentials,
  path, query, or fragment. A response-derived filename is accepted only when
  the server supplies a filename in `Content-Disposition`; otherwise Skim uses
  a generic local name.
- `PDFSourceStager` copies Files imports or adopts downloads into a UUID-scoped
  directory as `source.pdf`. The original is retained independently of the
  parsed text and may be deleted later without deleting sections or progress.
- `PDFImportService` uses PDFKit for metadata, outlines, embedded text, and text
  geometry. Embedded text remains authoritative when it is sufficiently dense
  and legible.
- Sparse or garbled pages fall back to Apple's Vision text recognition, one page
  at a time. A mixed page can keep trustworthy embedded text while OCR fills
  only non-overlapping scanned regions. Vision OCR runs on the device: **it
  needs no API key, account, upload, or per-page payment**. Automatic language
  detection and language correction are enabled.
- Extraction assigns ordered blocks such as heading, paragraph, list item,
  quote, caption, table, equation, figure, or source placeholder. Repeated
  running headers and footers remain recoverable but start excluded from the
  reading path.
- Tables, equations, figures, low-confidence OCR, and uncertain reading order
  are marked for review. Complex content may remain as a source-linked
  placeholder instead of being flattened into misleading prose.
- The PDF cleanup profile is deliberately conservative. It repairs trustworthy
  line-wrap artifacts such as soft hyphenation but retains citations, URLs,
  figure labels, and other text that the web-paste cleanup profile may remove.

## Source mapping and Proof

Every parsed block retains provenance:

- a zero-based PDF page index;
- one or more page-normalized crop-box rectangles, using a bottom-left origin;
- extraction method and confidence;
- alignment granularity (`word`, `sentence`, `block`, `page`, or `unmapped`);
- source text and, where trustworthy, UTF-16 reading ranges for individual
  source words.

Proof renders those rectangles as PDFKit highlights. Selecting or scrolling a
reading block moves the source to its page; changing pages or tapping a source
position moves the reading pane to the nearest mapped block. Programmatic
scrolls are suppressed from the reverse link so the panes do not chase each
other. PDFKit does not expose a reliable public within-page viewport-center
signal, so passive scrolling within one PDF page does not claim more precise
reverse synchronization than a page change or explicit tap. The link can be
turned off when the reader wants to inspect the panes independently.

Proof supports direct text edits, block type and heading-level corrections,
include/exclude, reset to extracted text, reorder, split, merge, regional
re-OCR, manual flags, and marking a block's unresolved flags as resolved.
Filters expose all blocks, review candidates, or flagged blocks. Automatic and
manual flags persist with their source region and resolution status.

The review surface adapts at compact widths and accessibility Dynamic Type
sizes, keeps its primary controls at least 44 points, and exposes selected
filters, source matches, block actions, and recovery choices to VoiceOver.

Mapping is intentionally honest after correction. If text is edited, split, or
merged, stale word offsets are discarded and the retained geometry falls back
to block-level alignment. Source Lens uses a word crop only when a validated
word alignment covers the current reader offset with sufficient confidence;
otherwise it labels and shows the matched passage.

## Sectioning and library behavior

Authored structure wins in this order:

1. top-level PDF outline entries;
2. corrected top-level heading blocks;
3. entries inferred from a `Contents` or `Table of Contents` block;
4. block-safe automatic chunks.

Unstructured documents of at most 8,000 words remain one section. Longer
unstructured documents target 6,000-word stopping points. An authored section
over 12,000 words is split into numbered parts. A single oversized block is
never cut merely to meet a target.

Finalization stores canonical UTF-16 ranges for every included block, which is
the join between the reading cursor and Source Lens. PDF children remain under
their document instead of leaking into the legacy standalone Recents list. The
library tracks document and section progress, active section, pinning, rename,
source-only deletion, and whole-document deletion.

For a ready document with a retained source, **Review Proof** is a revision of
the existing document rather than a second import. Its current sections seed the
section editor with their stable section and child-read identifiers. Approving
the revision atomically replaces the approved section set and Source Lens ranges:

- stable source-block lineage assigns each old child-read identity to at most one
  surviving section, retaining its creation date, saved pace, reading hand, pin
  state, and progress where that identity lands;
- if its text changed, an available saved UTF-16 character anchor is clamped to
  the new body and takes precedence over a stale token index on the next resume;
- reordering updates ordinals without discarding the surviving read's state;
- when an active section is split, its identity and cursor follow the half that
  contains the unread position; a preceding half becomes completed and the
  other half receives a new identity;
- a merge retains the first available stable identity, unions pinning, and stops
  aggregate progress at the first unfinished contributing source instead of
  skipping unread text; and
- the document's active section follows its surviving child-read identity,
  otherwise the first included section becomes active.

## Persistence and recovery

The lifecycle is durable: `provisional`, `extracting`, `proofing`, `sectioning`,
`ready`, `failed`, or `cancelled`. Metadata, blocks, source regions, sections,
flags, and child reads live in SQLite. The retained PDF and JSON snapshots for
completed pages, the extraction envelope, and section-plan edits live in the
document's Application Support directory with iOS file protection.

Each completed page is first written as a bounded checkpoint envelope containing
the retained source SHA-256, page index, next-page index, and total page count.
SQLite then atomically commits both that checkpoint position and the page's
canonical blocks. Recovery accepts only a contiguous, hash-matching prefix at or
below SQLite's committed cutoff, so an artifact written just before a crash can
never advance the import by itself. Snapshot reads are bounded and refuse
non-regular or symbolic-link artifacts.

On the next launch, Skim offers an interrupted import rather than resuming it
invisibly or replacing the active read. Recovery continues at the next page or
reopens saved Proof and section edits. Proof mutations persist before their
in-memory presentation changes; multi-row operations commit in one database
transaction and leave the last durable state visible if saving fails. The close
flow can keep the import for later or, after explicit confirmation, delete its
scoped database records and source directory.

PDF passwords are used only in memory and are never persisted. A protected PDF
therefore asks for its password again after recovery and when Source Lens needs
to reopen the retained source.

## Limits and known limitations

- Maximum source size: **100 MiB**.
- Maximum page count: **1,000 pages**.
- Page coordinate spaces, render dimensions, extracted line/word geometry,
  blocks, metadata fields, page labels, outline titles, and both per-page and
  complete serialized text payloads have additional defensive ceilings.
- PDFKit must materialize some framework-owned values—most notably a page's
  embedded string, its line-selection array, metadata attributes, and outline
  labels—before it exposes their sizes. Skim measures those values immediately,
  caps what it retains, and stops before expanding excessive line/word geometry,
  but this is not a sandbox for a deliberately hostile PDF decoder exploit.
- Remote imports must be direct HTTPS PDFs. Authenticated pages, cookie-backed
  downloads, ordinary webpages, and Safari article extraction are not handled.
  Literal and currently resolved private, loopback, link-local, documentation,
  and other special-use IP destinations are rejected for the initial request
  and every redirect. URLSession still owns DNS resolution for the actual
  connection, so these checks are local defense-in-depth rather than a hardened
  server-side URL-fetch boundary.
- Copy-restricted PDFs are rejected; Skim honors the owner's extraction
  permission. Password-protected PDFs work only with the correct password.
- OCR quality depends on the scan and the Vision capabilities of the current OS
  and device. A poor scan can still require manual correction or a better copy.
- Multi-column order is heuristic. Tables, mathematical notation, illustrations,
  footnotes, and unusual typography are deliberately proof-first and may remain
  source placeholders rather than faithful Markdown structures.
- Markdown is a Proof representation of typed blocks. Final reads use canonical
  approved text plus structured block/source metadata; there is no `.md` export
  in this flow.
- Deleting the retained source keeps parsed sections and progress but permanently
  disables Source Lens and **Review Proof** for that document.

## Verification corpus

The deterministic corpus in `Tests/SkimTests/Fixtures/PDFs/` contains exactly
eight PDFs:

- `single_column_outline.pdf` — metadata, bookmarks, headings, and word geometry;
- `two_column.pdf` — column reading order and left/right placement;
- `repeated_headers_footers.pdf` — reversible running-matter detection;
- `soft_hyphen_wraps.pdf` — conservative wrap repair and traceability;
- `image_only_scan.pdf` — Vision OCR or an honest source placeholder;
- `mixed_embedded_scan.pdf` — same-page hybrid extraction that keeps embedded
  text and fills a non-overlapping scanned region with OCR;
- `complex_layout.pdf` — table, equation, figure, geometry, and review flags;
- `encrypted_password.pdf` — locked, wrong-password, and successful local unlock
  paths.

The focused PDF suite currently has **49 tests** across import fixtures, core
models and storage, extraction limits, download security, Proof editing, source
identity, ready-document revision, and reader/library behavior. It covers
resumable hash-bound checkpoints, regional OCR geometry, same-page hybrid
extraction, typed limits and cancellation, exact UTF-16 section assembly,
Source Lens lookup, next-section continuation, split/merge progress mapping,
source replacement, crash-safe deletion, and source-only deletion.

The complete `SkimTests` suite passes **68/68**, `CoreChecks` passes, and the iPad
UI test passes the full sample flow into draggable side-by-side Proof with a
source highlight synchronized to the selected parsed block.
