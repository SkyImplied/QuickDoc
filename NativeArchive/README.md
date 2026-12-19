# QuickDoc NativeArchive

QuickDoc links this Rust static library through the C module in `include`.
Finder Sync passes selected paths to the app. Swift handles password prompts,
private staging, quarantine propagation and exclusive publication. The library
uses zip, sevenz-rust2 and rars (RAR 5, level 3) for reading and writing,
and tar, flate2, bzip2 and lzma-rust2 for additional read formats.
No external archiver is invoked. Symlinks and special files are not supported.

## Local build on macOS

Install Rust with Cargo and the Apple command line tools. Install the Rust
target for each architecture requested by Xcode. From the repository root,
run `script/build_archive.sh` with a QuickDoc 1.8.4 app path as its optional
argument. It uses the app's compiled assets and login helper. Output is
`build/QuickDoc.app`. The Xcode app target also builds the static library.

## Regression tests

Run from the repository root. Extra arguments to the test binary may be
archives containing a file called sample with the contents hi and a newline.

```sh
script/native_archive.sh
swiftc -I NativeArchive/include QuickDoc/Services/ArchiveService.swift \
  QuickDoc/Support/ArchiveRequest.swift script/archive_tests.swift \
  build/native/libquickdoc_archive.a -o build/native-tests
build/native-tests
```
