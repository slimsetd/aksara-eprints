# Changelog

## 0.2.1 — storage filter stability
- Fix dashboard rendering when file audit states contain underscores, including size mismatch, unknown size, non-regular files, unsafe paths, remote and storage unverified states.
- Validate each URL parameter against its allowed values; retain strict page and format checks.
- Add 14 regression checks (92 automated checks in total).
- No database schema, deposit, theme or access-classification changes.

## 0.2.0 — AKSARA identity and readiness gap
- Rename TERBUKA to AKSARA (package ID: aksara_oa, screen: Aksara).
- Preserve access, embargo, licence, storage path and CSV audits.
- Add configured-public versus locally ready deposit comparison and gap, using one archive denominator.

## 0.1.1 — physical storage verification (TERBUKA)
- Resolve configured archive and documents roots.
- Verify registered local main and supplementary files, named and generic storage.
- Classify missing, empty, unreadable, size mismatch, unsafe and unverified files.
- File-level path dashboard and separate storage audit CSV.
- Keep configured public documents separate from verified local readiness.

## 0.1.0 — development preview (TERBUKA)
- Admin-only archive access audit and licence coverage.
- Primary document classification, derived-document exclusion, embargo review.
- Year/type summaries, overlapping quality flags, filtered paginated records,
  UTF-8 CSV export and bounded scanning.
- Native EPM packaging; no schema or theme modification.
