# WeBox Windows x64

Independent development bundle: Nginx 1.30.9, MariaDB 11.8.10 LTS, PHP 8.5.14 NTS (VS17), Redis 8.12.2 (community Cygwin Windows port), phpredis 6.4.0, Xdebug 3.5.3 (off by default), existing NSSM service wrapper. PHP 8.5 is retained because a stable Xdebug build for PHP 8.6 is not available.

Install the [Microsoft Visual C++ x64 runtime](https://aka.ms/vc14/vc_redist.x64.exe), extract to a new local ASCII path, and use an elevated PowerShell:

```powershell
powershell -ExecutionPolicy Bypass -File .\WeBox.ps1 Install
.\WeBox.ps1 Status
.\WeBox.ps1 Check
.\WeBox.ps1 Stop
.\WeBox.ps1 Start
.\WeBox.ps1 Remove
```

All services listen on localhost. MariaDB is initialized with a fresh data directory and a local root account; set a password before allowing any other access. This is a development bundle, not a hardened production package. Ports can be changed with `-HttpPort`, `-MysqlPort`, `-RedisPort`, and `-PhpPort` at installation. Edit the generated files in config after installation.

Do not copy old MariaDB 10.5 data files into the new directory. Export the databases from the old service and import the SQL into the new instance; migrate web files and review PHP compatibility. Redis is a community Windows port, not an official Redis Windows server. Back up and separately migrate Redis data. Service names are independent of the legacy bundle. Remove stops and unregisters the new services but preserves data and configuration.

To build from the repository: `python modern/build_package.py`. Checksums of all downloaded archives and extension binaries are fixed in the build script; CI verifies the new package before uploading it as an artifact. No old database files or executable PHP parser are copied into the new bundle.
