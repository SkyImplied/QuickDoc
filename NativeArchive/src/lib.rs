//! In-process archive engine. Swift owns the private staging directory and publishes
//! results only after all readers have finished checking the archive.
use anyhow::{bail, ensure, Context, Result};
use sevenz_rust2 as seven;
use std::{
    ffi::{c_char, CStr},
    fs::{self, File},
    io::{self, BufReader, Read},
    os::unix::fs::PermissionsExt,
    path::{Component, Path, PathBuf},
};

fn utf8(path: &Path) -> Result<&str> {
    path.to_str().context("文件名不是 UTF-8")
}

fn walk(
    path: &Path,
    base: &Path,
    visit: &mut impl FnMut(&Path, &str, &fs::Metadata) -> Result<()>,
) -> Result<()> {
    let meta = path.symlink_metadata()?;
    ensure!(
        meta.is_dir() || meta.is_file(),
        "无法打包链接或特殊文件：{}",
        path.display()
    );
    let name = utf8(path.strip_prefix(base)?)?;
    ensure!(!name.contains('\\'), "文件名包含反斜杠：{name}");
    visit(path, name, &meta)?;
    if meta.is_dir() {
        for child in fs::read_dir(path)? {
            walk(&child?.path(), base, visit)?;
        }
    }
    Ok(())
}

fn pack(paths: &[PathBuf], out: &Path, format: &str, password: Option<&str>) -> Result<()> {
    let base = paths[0].parent().context("无法确定上级目录")?;
    match format {
        "rar" => {
            let mut builder = rars::Builder::new(rars::ArchiveVersion::Rar50)
                .compression_level(Some(3))
                .password(password.map(|s| s.as_bytes().to_vec()))
                .header_encryption(password.is_some());
            for path in paths {
                builder.add_path(path, utf8(path.strip_prefix(base)?)?.as_bytes())?;
            }
            builder.write_to_path(out, None)?;
        }
        "zip" => {
            let mut writer = zip::ZipWriter::new(File::create_new(out)?);
            for path in paths {
                walk(path, base, &mut |path, name, meta| {
                    let opts = zip::write::SimpleFileOptions::default()
                        .unix_permissions(meta.permissions().mode() & 0o777);
                    if meta.is_dir() {
                        writer.add_directory(name, opts)?;
                    } else {
                        let mut opts = opts
                            .large_file(meta.len() >= 0xffff0000)
                            .compression_method(zip::CompressionMethod::Deflated);
                        if let Some(p) = password {
                            opts = opts.with_aes_encryption(zip::AesMode::Aes256, p);
                        }
                        writer.start_file(name, opts)?;
                        io::copy(&mut File::open(path)?, &mut writer)?;
                    }
                    Ok(())
                })?;
            }
            writer.finish()?.sync_all()?;
        }
        "7z" => {
            let mut writer = seven::ArchiveWriter::new(File::create_new(out)?)?;
            if let Some(p) = password {
                writer.set_content_methods(vec![
                    seven::encoder_options::AesEncoderOptions::new(p.into()).into(),
                    seven::EncoderMethod::LZMA2.into(),
                ]);
                writer.set_encrypt_header(true);
            }
            for path in paths {
                walk(path, base, &mut |path, name, meta| {
                    let entry = seven::ArchiveEntry::from_path(path, name.to_owned());
                    let reader = if meta.is_file() && meta.len() > 0 {
                        Some(File::open(path)?)
                    } else {
                        None
                    };
                    writer.push_archive_entry(entry, reader)?;
                    Ok(())
                })?;
            }
            writer.finish()?.sync_all()?;
        }
        _ => bail!("未知压缩格式"),
    }
    Ok(())
}

// Never create links or overwrite an earlier file, including case-folding collisions.
fn extract_entry(root: &Path, name: &Path, dir: bool, reader: &mut dyn Read) -> Result<()> {
    ensure!(
        name.components()
            .all(|c| matches!(c, Component::Normal(_) | Component::CurDir))
            && !utf8(name)?.contains('\\'),
        "压缩包内路径不安全"
    );
    let path = root.join(name);
    if dir {
        fs::create_dir_all(path)?;
    } else {
        fs::create_dir_all(path.parent().context("文件路径无效")?)?;
        let mut file = File::create_new(&path)
            .with_context(|| format!("无法创建文件（可能重名）：{}", name.display()))?;
        io::copy(reader, &mut file)?;
    }
    Ok(())
}

struct Decoder<'a> {
    reader: &'a mut dyn Read,
    failed: bool,
}

impl Read for Decoder<'_> {
    fn read(&mut self, buf: &mut [u8]) -> io::Result<usize> {
        let result = self.reader.read(buf);
        self.failed = result.is_err();
        result
    }
}

fn unpack(input: &Path, out: &Path, password: Option<&str>) -> Result<()> {
    let ext = input
        .extension()
        .and_then(|x| x.to_str())
        .unwrap_or("")
        .to_ascii_lowercase();
    match ext.as_str() {
        "rar" => {
            let mut opts = rars::ExtractDirOptions::default();
            opts.read =
                rars::ArchiveReadOptions::with_optional_password(password.map(str::as_bytes));
            opts.restore_modes = false;
            opts.symlinks = rars::SymlinkPolicy::Skip;
            let archive = rars::ArchiveReader::read_path_with_options(input, opts.read)?;
            let result = archive.extract_to_dir(out, &opts)?;
            ensure!(
                result.skipped_links.is_empty(),
                "RAR 中包含链接，已停止解压。"
            );
        }
        "zip" => {
            let mut archive = zip::ZipArchive::new(BufReader::new(File::open(input)?))?;
            for index in 0..archive.len() {
                let mut entry = match password {
                    Some(p) => archive.by_index_decrypt(index, p.as_bytes())?,
                    None => archive.by_index(index)?,
                };
                ensure!(!entry.is_symlink(), "ZIP 中包含链接，已停止解压。");
                let name = entry.enclosed_name().context("ZIP 文件路径无效")?;
                extract_entry(out, &name, entry.is_dir(), &mut entry)?;
            }
        }
        "7z" => {
            seven::decompress_with_extract_fn_password_and_limits(
                File::open(input)?,
                out,
                password.unwrap_or_default().into(),
                seven::ExtractLimits::new()
                    .max_entries(1_000_000)
                    .max_memory_kb(1024 * 1024),
                |entry, reader, path| {
                    let name = path
                        .strip_prefix(out)
                        .map_err(|_| seven::Error::Other("文件路径无效".into()))?;
                    // Forward decoder failures to sevenz as I/O errors so it can
                    // distinguish bad passwords from output/path failures.
                    let mut stream = Decoder {
                        reader,
                        failed: false,
                    };
                    if let Err(err) = extract_entry(out, name, entry.is_directory(), &mut stream) {
                        if stream.failed {
                            return Err(seven::Error::Io(io::Error::other(err), "".into()));
                        }
                        return Err(seven::Error::Other(format!("{err:#}").into()));
                    }
                    Ok(true)
                },
            )?;
        }
        _ => {
            let src = BufReader::new(File::open(input)?);
            let mut reader: Box<dyn Read> = match ext.as_str() {
                "gz" | "tgz" => Box::new(flate2::read::MultiGzDecoder::new(src)),
                "bz2" | "tbz" | "tbz2" => Box::new(bzip2::read::MultiBzDecoder::new(src)),
                "xz" | "txz" => Box::new(lzma_rust2::XzReader::new(src, true)),
                "tar" => Box::new(src),
                _ => bail!("暂不支持此压缩格式"),
            };
            let lower = utf8(input)?.to_ascii_lowercase();
            if ext == "tar"
                || ext.starts_with('t')
                || [".tar.gz", ".tar.bz2", ".tar.xz"]
                    .iter()
                    .any(|s| lower.ends_with(s))
            {
                for item in tar::Archive::new(&mut reader).entries()? {
                    let mut item = item?;
                    let name = item.path()?.into_owned();
                    let kind = item.header().entry_type();
                    ensure!(kind.is_dir() || kind.is_file(), "TAR 中包含链接或特殊文件");
                    extract_entry(out, &name, kind.is_dir(), &mut item)?;
                }
                io::copy(&mut reader, &mut io::sink())?;
            } else {
                extract_entry(
                    out,
                    Path::new(input.file_stem().context("文件名无效")?),
                    false,
                    &mut reader,
                )?;
            }
        }
    }
    Ok(())
}

fn password_error(e: &anyhow::Error) -> bool {
    use zip::result::ZipError;
    matches!(
        e.downcast_ref::<ZipError>(),
        Some(ZipError::InvalidPassword | ZipError::UnsupportedArchive(ZipError::PASSWORD_REQUIRED))
    ) || matches!(
        e.downcast_ref::<seven::Error>(),
        Some(seven::Error::PasswordRequired | seven::Error::MaybeBadPassword(_))
    ) || matches!(
        e.downcast_ref::<rars::Error>().map(|e| e.kind()),
        Some(rars::ErrorKind::PasswordRequired | rars::ErrorKind::BadPassword)
    )
}

/// # Safety
/// All strings must be NUL terminated. Sources is a nonempty NUL-separated UTF-8
/// buffer of exactly len bytes. Error storage is writable for capacity bytes.
#[no_mangle]
pub unsafe extern "C" fn qd_archive(
    op: *const c_char,
    sources: *const u8,
    len: usize,
    dest: *const c_char,
    secret: *const c_char,
    error: *mut u8,
    capacity: usize,
) -> i32 {
    let result = std::panic::catch_unwind(|| -> Result<()> {
        let op = CStr::from_ptr(op).to_str()?;
        let paths = std::str::from_utf8(std::slice::from_raw_parts(sources, len))?
            .split('\0')
            .map(PathBuf::from)
            .collect::<Vec<_>>();
        let out = Path::new(CStr::from_ptr(dest).to_str()?);
        let password = CStr::from_ptr(secret).to_str()?;
        let password = (!password.is_empty()).then_some(password);
        // Keep codec stacks separate from Swift's cooperative executor.
        std::thread::scope(|scope| {
            std::thread::Builder::new()
                .stack_size(16 << 20)
                .spawn_scoped(scope, || {
                    if op == "extract" {
                        unpack(&paths[0], out, password)
                    } else {
                        pack(&paths, out, op, password)
                    }
                })?
                .join()
                .unwrap_or_else(|_| Err(anyhow::anyhow!("压缩引擎异常")))
        })
    });
    let message = match result {
        Ok(Ok(())) => return 0,
        Ok(Err(e)) if password_error(&e) => return 2,
        Ok(Err(e)) => format!("{e:#}"),
        Err(_) => "压缩引擎异常".into(),
    };
    if capacity > 0 {
        let n = message.len().min(capacity - 1);
        std::ptr::copy_nonoverlapping(message.as_ptr(), error, n);
        *error.add(n) = 0;
    }
    1
}
