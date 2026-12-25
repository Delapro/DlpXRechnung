# Changelog

## 1.0.2 (CI candidate)
- Supply the explicit Transfer 2.0 seller contact to Computerhof before XRechnung writer validation; preserve the final CII mapping and add missing-contact name/phone negative tests. No endpoint fallback or validation bypass.
- Replace transfer format 1.0 with 2.0 for BTV master data; map all seller identifiers and schemes, legal/address/contact fields, distinct seller/buyer endpoints, explicit payment codes 10/30/58 and all bank accounts, optional prior invoice references, and explicitly released XML invoice comments. Preserve attachments and extend SANITIZED allowlists; ORIGINAL unchanged. Add all-profile mapping tests and supplied synthetic fixture. No legacy fallback, new CLI switch, dependency or automatic profile change.
- Add explicit XRechnung 3.0 Extension and multiple embedded BG-24 attachments via generator-independent CII postprocessing. Preserve original file bytes with SHA-256 control-read, enforce profile-specific MIME codes and safe bounded relative file references; Base64 encoding only in the converter. Optional NONE/ORIGINAL/SANITIZED transfer attachment, default NONE. Add positive and expected-negative KoSIT cases; no PDF processing, new dependencies or automatic profile change.
- Add opt-in integration-test mock mode in the same executable (`--mock`, process gate `DLPXRECHNUNG_ALLOW_MOCK=1`, optional `--mock-exitcode 0/2/3/4/5`). Reuse secure transfer checks, atomic output and logging; simulated errors preserve the target, successful mocks write a non-invoice marker XML. Add smoke tests for both frameworks; normal conversion and release validation unchanged.
- Map current AVX PaymentTerms to BT-20 alongside the existing discount terms; map flagged document allowances to BG-20 without changing transferred invoice totals. Verify serialized allowances and payment text. Add positive and negative regression cases to both target-framework smoke tests.
- Manual PowerShell 7.4+ repository-context export for chat handovers, including working-tree changes, Git status, diff statistics and recent commit subjects. ZIP filename includes the first twelve HEAD characters and a dirty marker for local changes. No generated absolute repository-path field in the ZIP; no CI or release integration.
- NET48 packaging now uses pinned ILRepack 2.0.48 after normal assembly compilation. Removed the custom embedded-DLL resolver and temporary diagnostic workflow. Validate metadata and run all smoke tests against the merged executable before distribution. NET11 and invoice mapping unchanged.
- Build identity includes the actual target framework in help, version, console output and logs.
- Embedded license display and byte-exact `--export-licenses [PATH]`; refuse to overwrite existing files. CI distributes only the NET48 executable; release recovers license files from that same tested executable for the ZIP. Both target frameworks test license export and build identity.
- NET48/NET11 multi-target; Windows and Linux integration tests.
- GNU-style CLI options; help without arguments; UTF-8 console and separate opt-in logs.
- Computerhof and PS-E-Rechnung pinned to exact commits; Mustang/KoSIT tags pinned.
- CI, cross-platform XML comparison, independent validation, tag-based release and weekly compatibility check.
- Apache-2.0 license and third-party notices. XML-only; no changes to DeLaPro or Syncfusion.
- Existing AVX mapping preserved except for the documented optional extensions. Reference CI succeeded before the latest changes; see docs/Pruefstatus.md for current verification status.
