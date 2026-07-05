# Commercial viability — blockers and remediations

Assessment date: 2026-07-05. Business model under review: sell Skim as a paid
iPhone instrument, promoted gently through posted short-form videos of esoteric
public-domain texts rendered by the `skim-video` exporter.

This is analysis, not backlog. Commitments still live only in
[ROADMAP.md](ROADMAP.md).

## What is already working in the model's favor

- The core build is green (`swift build`, `swift run CoreChecks` all passing),
  including the in-flight video-export refactor.
- The content engine exists: `skim-video` renders 1080×1920 MP4s from Markdown
  with real pacing and a SKIM watermark — the marketing asset pipeline is code,
  not manual labor.
- `PrivacyInfo.xcprivacy` already declares no tracking and local-only user
  content, which makes the privacy story trivially strong.
- The philosophy (no accounts, no subscription-justifying cloud services) is
  compatible with the simplest, highest-trust price model: pay once, own it.

---

## Tier 1 — blocks charging money at all

### 1. No monetization mechanism exists

There is no StoreKit code, no price decision, no paywall, and no gating
anywhere in the app. As written, the product cannot produce revenue.

**Remediation.** The philosophy rules out most of the menu (no accounts, no
streak-driven subscriptions), which conveniently points at the two options that
fit a "calm instrument": paid-up-front, or free-with-one-time-unlock (e.g. free
tier reads clipboard, one lifetime IAP unlocks export + comprehension). Either
is implementable with StoreKit 2 and no account. Decide the model first — it
changes App Store metadata, the content CTA, and the first-run experience.

### 2. No App Store distribution path

`project.yml` signs with a personal development team, `MARKETING_VERSION` is
0.1, and there is no App Store Connect record, no screenshots, description,
keywords, age rating, or review notes. The app currently reaches exactly one
device: Joe's.

**Remediation.** Enroll in the paid Apple Developer Program, create the App
Store Connect record early (this also reserves the name — see blocker 4),
switch `project.yml` to the distribution team, and assemble metadata. Budget a
review cycle: BYOK key entry and "minimum functionality" are the two guidelines
a reviewer is most likely to poke at.

### 3. No privacy policy or web presence

The App Store requires a privacy policy URL and a support URL. Neither exists.
The content model also needs a destination — a posted video with no link
underneath it is a dead end.

**Remediation.** One static landing page (what it is, App Store link, privacy
policy, support email). The privacy policy is short and true: everything is
local, the only network call is the user's own OpenAI key to OpenAI. This is
days of work, not weeks, but it gates both App Review and the flywheel.

### 4. Name and trademark risk on "Skim"

"Skim" is crowded: theSkimm (large media brand in an adjacent
reading/content space), the long-standing Skim PDF reader on macOS, and a high
chance the exact App Store name is taken. Discovering this *after* posting
months of watermarked content would forfeit the accumulated brand equity.

**Remediation.** Before the first post: search the App Store for name
availability, run a USPTO/TESS knockout search, and reserve the name in App
Store Connect. If "Skim" is unavailable, rename now while the cost is one
watermark string and an asset — the CLI already parameterizes branding.

---

## Tier 2 — blocks a credible 1.0 launch

### 5. The retention engine requires users to bring an OpenAI API key

The philosophy stakes the entire repeat-use loop (doubt → proof → escalation)
on the comprehension check, and the check is BYOK-only. Approximately zero
mainstream App Store customers have an OpenAI API key. As shipped, the feature
that "earns the right to drop speed-reader" is invisible to the paying
audience — they get the parlor trick and churn, exactly as §7 of the
philosophy predicts.

**Remediation, in order of fit with the current rules:**
1. **On-device Apple Foundation Models** as the default comprehension provider
   (iOS 26+), keeping BYOK as the power-user path. No key, no server, no
   per-user cost, fully inside the "never logged" posture.
2. If on-device quality proves insufficient, a developer-key proxy is the
   conventional answer — but that directly contradicts the CLAUDE.md rule
   against developer-owned keys and adds recurring cost that pressures toward
   subscription pricing. Treat that as an explicit policy decision, not a
   default.

### 6. The gesture language is undiscoverable without onboarding

Hold-to-read, slide-for-speed, flick-for-sentence are invisible controls on a
deliberately chrome-free surface. The first-read lesson is currently in the
roadmap's "Next" tier — meaning paying strangers would meet a blank screen the
philosophy calls sacred and most would never find the instrument inside it.

**Remediation.** Pull the first-read lesson into launch scope. For this
business model it is not polish; it is the conversion step between "installed
from a video" and "felt the thing the video promised."

### 7. Roadmap "Now" items are genuinely load-bearing for paid users

Reading-state protection across interruption/migration and cleanup-wired
imports are the difference between a demo and a product someone paid for.
Losing a reading position after a phone call is forgivable in a free beta and a
one-star review in a paid app. (Phrase reading, by contrast, is an improvement
— not a launch blocker.)

**Remediation.** Treat roadmap items 1–2 plus the first-read lesson as the 1.0
line. Also: commit the in-flight video-export refactor — the content engine
should not live only in an uncommitted working tree.

---

## Tier 3 — blocks the content flywheel

### 8. "Public domain" is a trap for esoteric texts specifically

The original works are ancient; the *readable English translations are not*.
Most of the translations people actually recognize — Hermetica, Nag Hammadi /
Gnostic texts, Kabbalah, Tao Te Ching, I Ching — are 20th-century and still in
copyright. Posting a Copenhaver Hermetica passage or a Wilhelm/Baynes I Ching
rendering is straightforward infringement with a monetized commercial motive
attached, on platforms with automated rights matching.

**Remediation.** Source only editions verifiably in the US public domain —
pre-1930 publications (Project Gutenberg, sacred-texts.com's older scans:
Mead's Hermetica, Legge's I Ching and Tao Te Ching, Mathers' Kabbalah
Denudata, the KJV, Westcott, early Theosophical material). Keep a one-line
provenance log per post (source edition, publication year, URL). The older
diction is arguably an aesthetic asset for this genre, not a compromise.

### 9. No way to know whether posts convert

The philosophy correctly bans in-app analytics — but the business still needs
to know if the flywheel spins, or months of gentle posting is indistinguishable
from silence.

**Remediation.** All measurement can live outside the app, at zero cost to the
philosophy: App Store Connect analytics (Apple-side page views, conversion,
territories), per-platform campaign links (App Store `?pt=…&ct=…` tokens) so
each channel's installs are attributable, and the landing page as the redirect
point. No SDK, no in-app change.

### 10. Silent videos need a self-contained CTA

Exports are silent 30fps MP4s. On mute-by-default feeds that is fine, but a
viewer who is intrigued has no path: the watermark says SKIM, and (per blocker
4) the App Store may not.

**Remediation.** Add an end-card to the CLI output — final 2–3 seconds with the
mark, the one-line promise ("for when your attention won't hold the page"), and
the store name to search. The CLI already has card and branding options; this
is an extension of existing machinery, not new architecture.

### 11. Platform sensitivity of occult-adjacent content

Esoteric/occult material is occasionally age-gated, down-ranked, or
demonetized on short-form platforms, and could complicate the app's own age
rating if samples ship in-app.

**Remediation.** Low risk at "gentle promotion" volume, but frame posts as
literature/history rather than practice ("reading the 1906 Mead translation")
and keep bundled in-app samples innocuous (the first-read lesson text need not
be esoteric).

---

## Tier 4 — structural and legal hygiene

### 12. No LICENSE or copyright notice

The repo has no license file. If it is ever public (or ever takes a
contribution), the IP position of a commercial product becomes ambiguous.

**Remediation.** Decide closed vs. open explicitly. For a paid app the default
is: keep the repo private, add a proprietary `LICENSE` and copyright notice.

### 13. No business/tax scaffolding

Selling requires the Apple paid-apps agreement, banking and tax forms, and a
decision about selling as an individual vs. an LLC (an LLC also cleans up the
trademark filing in blocker 4). Standard, cheap, but on the critical path to
the first dollar.

### 14. Single maintainer, no CI

`CoreChecks` is a real harness but runs only when Joe runs it. A pre-launch
minimum: a CI job running `swift build`, `swift run CoreChecks`, `swift run
VideoChecks`, and the simulator build on every push. Cheap insurance once
strangers' money is involved.

---

## Suggested critical path

1. **Name check + App Store Connect reservation** (blocker 4) — do first; it
   can invalidate the brand on everything else.
2. **Pick the price model** (1) → landing page + privacy policy (3) →
   developer program + metadata (2, 13).
3. **1.0 line**: reading-state protection, cleanup wiring, first-read lesson,
   commit the export refactor (6, 7).
4. **Comprehension without BYOK** (5) — on-device provider; the loop must work
   for a stranger.
5. **Flywheel setup**: provenance-logged pre-1930 sources, end-card, campaign
   links (8, 9, 10).
