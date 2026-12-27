"""Build a fresh Windows x64 bundle from checksum-locked upstream files."""
import argparse
import hashlib
import json
from pathlib import Path
import shutil
import tempfile
import urllib.request
import zipfile

ROOT = Path(__file__).resolve().parents[1]
SOURCES = {
    "nginx.zip": ("https://nginx.org/download/nginx-1.30.9.zip", "db2abd0f1a9fcee92a07ecaeb929a721fe40efe1171ea8cecb3317297791559a"),
    "mariadb.zip": ("https://archive.mariadb.org/mariadb-11.8.10/winx64-packages/mariadb-11.8.10-winx64.zip", "05d04b46763ea3dc9111bfc82dc061e0a158c682a73d31ba34b13f2653c88d17"),
    "redis.zip": ("https://github.com/redis-windows/redis-windows/releases/download/8.12.2/Redis-8.12.2-Windows-x64-cygwin.zip", "964c49e2798e28d72cf5cc52e044f607d3c84f17278365005512307a3130e70d"),
    "php85.zip": ("https://downloads.php.net/~windows/releases/archives/php-8.5.14-nts-Win32-vs17-x64.zip", "4cebe0d74f4945e2713062466d5d7cd32c50868ea38bc5606fe95360d582d8ae"),
    "phpredis85.zip": ("https://downloads.php.net/~windows/pecl/releases/redis/6.4.0/php_redis-6.4.0-8.5-nts-vs17-x64.zip", "908b31727f26911354dde0c773f9b5f2388d49ad6caded236f34d3b4dd87cc26"),
    "xdebug.dll": ("https://xdebug.org/files/php_xdebug-3.5.3-8.5-nts-vs17-x86_64.dll", "0a0d52bf276dad7e5f90ac30a5110b3119d291b20c118be0cb7f5752064f1811"),
}


def download(cache, filename):
    url, expected = SOURCES[filename]
    cache.mkdir(parents=True, exist_ok=True)
    target = cache / filename
    if not target.exists():
        temporary = target.with_suffix(target.suffix + ".part")
        with urllib.request.urlopen(url, timeout=120) as source, temporary.open("wb") as output:
            shutil.copyfileobj(source, output)
        temporary.replace(target)
    with target.open("rb") as stream:
        actual = hashlib.file_digest(stream, "sha256").hexdigest()
    if actual != expected:
        raise ValueError(f"Checksum mismatch: {target}")
    return target


def unpack(archive, output, prefix=None):
    output.mkdir(parents=True, exist_ok=True)
    with zipfile.ZipFile(archive) as source:
        for info in source.infolist():
            name = info.filename
            if prefix:
                if not name.startswith(prefix + "/"):
                    raise ValueError(f"Unexpected archive entry: {name}")
                name = name[len(prefix) + 1:]
            if not name:
                continue
            destination = (output / name).resolve()
            if not destination.is_relative_to(output.resolve()):
                raise ValueError(f"Unsafe archive entry: {name}")
            if info.is_dir():
                destination.mkdir(parents=True, exist_ok=True)
                continue
            destination.parent.mkdir(parents=True, exist_ok=True)
            with source.open(info) as stream, destination.open("wb") as file:
                shutil.copyfileobj(stream, file)


def build(cache, output):
    if output.exists():
        raise FileExistsError(f"Refusing to overwrite {output}")
    files = {name: download(cache, name) for name in SOURCES}
    output.parent.mkdir(parents=True, exist_ok=True)
    with tempfile.TemporaryDirectory(dir=output.parent) as temporary:
        stage = Path(temporary) / "webox"
        module = stage / "module"
        unpack(files["nginx.zip"], module / "nginx", "nginx-1.30.9")
        unpack(files["mariadb.zip"], module / "mysql", "mariadb-11.8.10-winx64")
        unpack(files["redis.zip"], module / "redis", "Redis-8.12.2-Windows-x64-cygwin")
        unpack(files["php85.zip"], module / "php85")
        unpack(files["phpredis85.zip"], module / "php85" / "pecl" / "redis")
        shutil.copy2(files["xdebug.dll"], module / "php85" / "ext" / "php_xdebug.dll")
        shutil.copy2(module / "php85" / "pecl" / "redis" / "php_redis.dll", module / "php85" / "ext")
        (stage / "runtime").mkdir()
        shutil.copy2(ROOT / "runtime" / "nssm.exe", stage / "runtime")
        shutil.copytree(ROOT / "webroot" / "org.example.www", stage / "webroot")
        for filename in ["WeBox.ps1", "README.md"]:
            shutil.copy2(ROOT / "modern" / filename, stage)
        (stage / "components.json").write_text(json.dumps(SOURCES, indent=2) + "\n", encoding="utf-8")
        for name in ("nginx/nginx.exe", "mysql/bin/mariadbd.exe", "mysql/bin/mariadb-install-db.exe", "redis/redis-server.exe", "php85/php-cgi.exe", "php85/ext/php_redis.dll", "php85/ext/php_xdebug.dll"):
            if not (module / name).is_file():
                raise ValueError(f"Missing component: {name}")
        stage.rename(output)


if __name__ == "__main__":
    parser = argparse.ArgumentParser(description=__doc__)
    parser.add_argument("--cache", type=Path, default=ROOT / ".cache")
    parser.add_argument("--output", type=Path, default=ROOT / "dist" / "webox")
    args = parser.parse_args()
    build(args.cache.resolve(), args.output.resolve())
