# Changelog

## 1.0.2 (CI candidate)
- Build identity includes the actual target framework in help, version, console output and logs.
- Embedded license display and byte-exact `--export-licenses [PATH]`; refuse to overwrite existing files. CI distributes only the NET48 executable; release recovers license files from that same tested executable for the ZIP. Both target frameworks test license export and build identity.
- NET48/NET11 multi-target; Windows and Linux integration tests.
- GNU-style CLI options; help without arguments; UTF-8 console and separate opt-in logs.
- Computerhof and PS-E-Rechnung pinned to exact commits; Mustang/KoSIT tags pinned.
- CI, cross-platform XML comparison, independent validation, tag-based release and weekly compatibility check.
- Apache-2.0 license and third-party notices. XML-only; no changes to DeLaPro or Syncfusion.
- Existing AVX mapping preserved. Reference CI succeeded before the latest changes; see docs/Pruefstatus.md for current verification status.
