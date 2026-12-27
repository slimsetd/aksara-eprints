# AKSARA — Open Access Readiness & Repository Audit for EPrints

Bug-fix preview version 0.2.1 | Difoss Development Team

AKSARA provides a read-only administrative access audit of the live archive,
using the EPrints 3.4.7 object API. It does not modify deposits, metadata,
documents, access permissions, retention dates or repository workflows. It
does not require a new database table, API key, analytics service, or theme.

## Requirements and operation

- Target: EPrints 3.4.7, with the Bazaar ingredient enabled.
- EPrints administrator (usertype = admin). Editors, depositors and anonymous
  visitors are intentionally denied, including direct CSV URLs.
- Install and enable the EPM through native EPrints package management.
- Regenerate static pages and reload Apache as appropriate for your deployment.
- In Admin → Editorial Tools, open AKSARA — Open Access Report.
- Click any status card to filter the detail table. Download CSV exports
  all matching published deposits, not just the 100 visible on the current page. The storage audit CSV exports file-level checks and server paths. Both are admin-only.
- Disable the EPM to remove the report from the archive. No deposit is removed.

## Identity and migration

AKSARA 0.2.0 succeeds TERBUKA 0.1.1 under a new native package ID
(aksara_oa). Both applications are read-only. For a safe migration,
install and verify AKSARA first, then disable and uninstall only the
legacy package using the migration script. No metadata or documents
are relocated.

## Interpretation and data dictionary

The unit is an archived deposit. The denominator is all records in the virtual
archive dataset, regardless of whether a document is attached. Inbox and buffer
totals are displayed separately and never included in the denominator or CSV.
Other non-live states are excluded. Volatile versions (EPrints relation
isVolatileVersionOf, such as derived text or thumbnails) are not primary docs.

| Status | Meaning |
| --- | --- |
| Public — local files ready | At least one non-volatile document has explicit public security, no recorded embargo, a registered non-empty main file and every registered file passes the local audit (regular, readable, size matches). |
| Active embargo | No eligible public document or review-required document; at least one primary document has a valid embargo date today or later (UTC). |
| Restricted access | No eligible public, review-required, or embargoed doc; at least one document has validuser or staffonly security. |
| Metadata only | No non-volatile documents. Volatile-only deposits are additionally flagged. |
| Review required | No eligible public document and at least one non-volatile document has missing/unknown security, missing/empty main-file metadata, invalid embargo, a past embargo date still set, or failed/unverified local storage. |

These are mutually exclusive. Precedence is public, review, embargo, restricted,
metadata. A public deposit may also have non-public documents (mixed-access flag).
Flags can overlap; each flag is counted once per deposit. An expired embargo
is not automatically opened. A public security value with a future embargo
is classified conservatively as embargo and flagged as a conflict.

## Physical-file verification

The root is read from EPrints' active archive configuration (archiveroot and
documents_path); the filesystem root is resolved at runtime. For the standard
EPrints 3.4.7 Local storage implementation, each document directory is the
recorded eprint.dir under documents_path and the document's zero-padded pos.
A registered Local copy is required. EPrints checks its generic file-ID.bin
first, then its recorded sourceid (named file). The report follows this
candidate order conservatively and displays the actual/expected path. It
refuses traversal and symbolic links underneath the resolved storage root.
This is a stat and permission audit; the report does not read file contents,
calculate hashes, fetch URLs, contact remote storage or alter files.
Remote-only/unregistered files, unavailable root or unavailable Local plugin
are unverified, not counted as local readiness. Custom storage is not assumed
compatible. For absent files, the expected named path and generic candidate
are reported when available. A remote-only or unregistered copy shows the
expected local directory, not an invented file path.

A file is ready when regular, readable by the report process, non-empty and
equal in size to the registered filesize. File checks include main and
supplementary registered files of non-volatile archived documents. If the main
file is not registered this remains a document-level review even when no
file-level records are available. An inaccessible or invalid file blocks that
document's readiness; an unverified remote copy never proves local readiness.
Results reflect the executing OS account (web server for the web report,
eprints for the CLI smoke test) and filesystem state during the scan. No
guarantee of anonymous HTTP download, checksum integrity or legal OA. A public
security setting without embargo is counted separately, regardless of storage.

Readiness gap is measured at deposit level: number of distinct deposits with
at least one primary public document and no recorded embargo on that
document, minus distinct deposits with at least one locally ready public
document. Both percentages use every archived deposit as denominator;
the difference is reported in percentage points, not a percentage change.
The gap is a local file-readiness indicator, not evidence of anonymous
HTTP availability or legal open-access licensing.

A recorded licence code does not imply an open licence: licence data are
reported separately for qualifying public documents. Empty, unknown,
unspecified and none codes are treated as missing. A deposit with a licence
on one public document does not establish licensing for the other docs.

Reference for target implementation:
https://github.com/eprints/eprints3.4/blob/v3.4.7/perl_lib/EPrints/DataObj/Document.pm
https://github.com/eprints/eprints3.4/blob/v3.4.7/perl_lib/EPrints/DataObj/EPrint.pm
https://github.com/eprints/eprints3.4/blob/v3.4.7/perl_lib/EPrints/Plugin/Storage/Local.pm

The report scans archived deposits and the document dataset once, skipping
non-archive documents before classification. Initial scan limits are 20,000
archived deposits, 100,000 total document records and 100,000 audited file records. If exceeded, the report
does not present a partial percentage. Limits are archive configuration
settings; evaluate performance before increasing. The detail view is paginated
at 100 rows; server-side scanning is still required on each page/CSV request.
Reports describe the observed state during the scan, not a transactional snapshot.
Refresh if concurrent deposit changes affect totals.

Deposit CSV contains archived metadata, access statuses and quality indicators. Storage CSV also contains administrative filenames, filesystem paths, storage states, and file sizes; no file contents or account information. Do not publish storage CSV.
UTF-8 BOM, quoted fields and spreadsheet formula neutralization are included.
Handle exported data under institutional policy.

## Development status

92 automated checks with simulated EPrints object interfaces and temporary physical files passed, including URL filters for every storage state and dashboard rendering with an actual size-mismatch fixture.
The corrected EPM payload was compared against source by native unpack. Validate plugin registration, role restrictions, live rendering and both CSV exports in a test archive before production use.
Target version is 3.4.7; other versions and custom security schemes are not
claimed compatible.

## Credits

Developed by the Difoss Development Team.
Lead Developer: Dwi Fajar Saputra — dwifajar@upnvj.ac.id
Technical Support: halo@setiadifoss.org
Website: https://holding.setiadifoss.org
Subscribe: https://youtube.com/@difoss

Difoss contributions: LGPL-3.0-only (see LICENSES).
This independent extension uses the EPrints API; EPrints is supplied by
EPrints Services, University of Southampton. No endorsement is implied.
