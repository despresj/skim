# Quality-of-life feature ideas

The strongest direction is to make Skim easier to enter, safer to navigate, and
faster to recover from interruptions—without adding dashboards or configuration.
These ideas treat the product philosophy as a constraint.

## 1. Incoming Text Shelf

When clipboard text, a deep link, or a file arrives during an active read, pause
and save before showing a subtle `New text · ~6 min` chip. Offer **Read now**,
**Save for later**, or **Keep reading** instead of silently replacing the session.

- Impact: Very high
- Effort: Medium

## 2. Recognize Re-imported Text

Use the existing cleaned-text hash to detect when someone imports the same
passage again. Offer **Continue at 42%** or **Start over** instead of creating
duplicate entries in Recents.

- Impact: High
- Effort: Medium

## 3. Native Quick Read Actions

Add App Intents for **Read Clipboard in Skim** and **Read Text in Skim**. They
would appear automatically in Shortcuts, Spotlight, Siri, widgets, and the
Action Button without users manually building URL-encoding shortcuts.

- Impact: High
- Effort: Medium

## 4. Tap-to-Jump Threadline

While paused, let the user tap any visible sentence in Threadline to move the
playhead to its beginning. A small accent flash and haptic confirm the move;
holding then continues from there.

- Impact: High
- Effort: Medium

## 5. Forgiving Progress Scrubbing

Show a short sentence preview while scrubbing and snap release to the start of
that sentence rather than an arbitrary word. Preserve the old position briefly
with a **Return** action in case the seek was accidental.

- Impact: High
- Effort: Medium

## 6. Copy or Capture the Current Sentence

Add **Copy sentence** and **Share sentence** beside the existing full-text copy
action. Optionally mirror the Mac capture behavior by appending the sentence and
source title to a local Markdown file.

- Impact: High
- Effort: Small

## 7. Resume With a Memory Cue

Put one or two lines surrounding the saved position on the main Resume card,
with the stopped-at phrase accented. This answers “What was I in the middle of?”
before the user commits to reopening it.

- Impact: Medium-high
- Effort: Small

## 8. Calmer Reads Shelf

Separate Recents into **Continue** and a collapsed **Finished** section. Add a
swipe-to-archive action using the already-reserved archived state, avoiding
folders, tags, and library-management overhead.

- Impact: Medium-high
- Effort: Medium

## 9. Source-Aware Titles

Prefer a Markdown heading, file name, shared page title, or first meaningful
sentence over the current first-few-words title. Better automatic naming makes
Recents dramatically more useful without asking users to organize anything.

- Impact: Medium
- Effort: Small

## 10. Look Up Without Losing Position

While paused, provide **Look up current word** using the native dictionary or
translation surface. Returning lands on the exact same word, avoiding the
context loss of copying into another app.

- Impact: Medium-high
- Effort: Small-medium

## 11. Hosted Link Reader

Give a hosted Skim book a **Read a URL** field. Paste a public article URL and
the service retrieves the page, extracts its main text, cleans it into the same
document model as the built-in Markdown chapters, and opens it in the calm
full-text book view with a clear **Start Skim** action. The result should feel
like a loose chapter of the book, not a second import product.

Preserve the title, byline, source domain, canonical URL, and a one-tap link to
the original. Before displacing an active read, show an extraction preview with
the title, word count, and estimated time, then route the result through the
Incoming Text Shelf's **Read now**, **Save for later**, and **Keep reading**
decision. A previously imported URL should use cleaned-content identity to
offer **Continue** or **Start over**.

Version one should accept public server-rendered HTML plus raw Markdown and
plain-text URLs. It should fail honestly on authenticated pages, paywalls,
JavaScript-only shells, anti-bot challenges, and PDFs, with **Paste the text
instead** as the recovery path. Equations, tables, and code that survive
extraction should become deliberate reading cards rather than streams of markup
tokens.

Treat imported pages as private, resumable reads in the ordinary Recents model,
not publishable book chapters or the start of a managed cloud library. Never
forward browser credentials, execute fetched scripts, or allow the fetcher to
reach localhost, private networks, or metadata services. The source remains
authoritative; Skim keeps only the cleaned reading copy and the reader's place.

- Impact: Very high
- Effort: Large

## Suggested build order

Start with **Incoming Text Shelf → Recognize Re-imported Text → Copy or Capture
the Current Sentence → Tap-to-Jump Threadline**. These deliver the most everyday
relief while reinforcing Skim’s core promise: the reader can trust the
instrument to hold their place and help them recover the thread. Evaluate the
**Hosted Link Reader** only after incoming-session replacement and durable
content identity are trustworthy, because URL extraction is another inbound
source and should reuse those protections rather than inventing a parallel
reader lifecycle.
