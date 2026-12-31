# AKSARA — Open Access Readiness & Repository Audit for EPrints

**Free & open source | v0.2.1 — bug-fix preview | LGPL-3.0-only**

*Beyond Statistics, Towards Verified Accessibility.*

AKSARA is an independent, read-only administrative plugin for EPrints. Developed by the Difoss Development Team, it helps repository managers distinguish access settings from verified local file readiness, and identify deposits that require attention.

[Download AKSARA](https://github.com/slimsetd/aksara-eprints/releases/tag/v0.2.1) · [Detailed documentation](source/lib/aksara_oa/docs/README.md) · [Difoss website](https://holding.setiadifoss.org) · [Subscribe on YouTube](https://youtube.com/@difoss)

<!-- DIFOSS-DOWNLOADS-START -->
## GitHub Usage Statistics

| Indicator | Count |
|---|---:|
| Source / Release ZIP Downloads | 2 |
| Total Release Asset Downloads | 21 |
| Git Clones (14 days) | 0 |
| Unique Cloners (14 days) | 0 |
| Repository Views (14 days) | 0 |

Release asset counts updated: 2026-12-31 09:28 UTC
Traffic last measured: 2026-12-24 10:24 UTC

Source: GitHub API. Counts cover explicitly uploaded public release assets (including source ZIPs), not GitHub's automatically generated source archives. Git clone and view traffic is a rolling 14-day measure and requires authorized traffic access. These measures do not establish installations or unique users.
<!-- DIFOSS-DOWNLOADS-END -->

## Main features

- Archive-level open access readiness and readiness-gap percentages.
- Classification of public/local-ready, embargoed, restricted, metadata-only and review-required deposits.
- Recorded access and licence coverage; primary-document and derived-document distinction.
- Local file existence, readability and recorded-size checks using active archive storage configuration.
- Filterable deposit details and separate file-level storage audit.
- UTF-8 CSV exports for repository managers.
- Administrator-only access; no external analytics service, schema changes or changes to records.

AKSARA complements usage analytics such as IRStats2. It can help repository administrators identify issues affecting scholarly discoverability and readiness for Google Scholar indexing and visibility evaluation (including Webometrics-related institutional work). It does not test anonymous HTTP retrieval, guarantee legal open access, indexing, citation counts or ranking outcomes.

## Validation and requirements

- EPrints 3.4.7 with the Bazaar ingredient enabled; EPrints administrator access.
- 92 automated mock checks passed, including 14 new URL-filter and rendering regression checks.
- The development deployment was tested by the lead developer on a local EPrints 3.4.7 demonstration archive with over 4,000 deposits; dashboard and CSV export were checked.
- Version 0.2.1 fixes a dashboard rendering failure when storage audit filters contain underscore-delimited file states. The original 0.2.0 deployment was tested on the demonstration archive; 0.2.1 passes automated regression checks and native EPM unpack verification. Validate the upgrade on a test archive before production use.

## Install

Download the EPM and SHA256SUMS.txt from the versioned GitHub release. Verify the EPM's checksum before installing. Back up repository configuration and data. Run the following from the EPrints installation directory as the EPrints service user; replace ARCHIVE_ID and the actual package location.

```bash
ingredients/bazaar/tools/epm install /path/to/aksara_oa-0.2.1.epm
ingredients/bazaar/tools/epm enable ARCHIVE_ID aksara_oa
bin/generate_static ARCHIVE_ID --reload
```

Have the system administrator validate and reload/restart Apache as appropriate. Open Admin → Editorial Tools → AKSARA. Test the dashboard and both CSV exports as an administrator; verify editors/ordinary users and anonymous visitors cannot access reports or exports. The storage CSV contains server-side paths; keep it internal.

For an existing AKSARA installation, back up configuration and data, disable AKSARA in every enabled archive, uninstall the old AKSARA package, install the new EPM, enable the intended archives, regenerate static pages and reload Apache. Verify the dashboard and both CSV exports. Do not uninstall unrelated packages.

If migrating from TERBUKA, verify AKSARA before disabling and uninstalling only the legacy package. Do not remove another package or any deposits. To deactivate AKSARA:

```bash
ingredients/bazaar/tools/epm disable ARCHIVE_ID aksara_oa
bin/generate_static ARCHIVE_ID --reload
```

Restart Apache as appropriate. Uninstall only after disabling across all archives.

## Source and licence

The source directory retains the original package files and metadata. The included mock tests run via `perl tests/report.t`. See the detailed documentation for the methodology, data dictionary, limitations and bounded scans. Source and native EPM payloads were compared byte-for-byte before this release.

Difoss contributions: LGPL-3.0-only. The required GNU LGPL and GPL licence texts and notices are included. EPrints is supplied by EPrints Services, University of Southampton. This independent extension is not officially endorsed by EPrints.

## Credits

Developed by the Difoss Development Team.

- Lead Developer: Dwi Fajar Saputra — dwifajar@upnvj.ac.id
- Technical Support: halo@setiadifoss.org
- Website: https://holding.setiadifoss.org
- Subscribe: https://youtube.com/@difoss
