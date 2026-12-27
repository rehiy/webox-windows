param(
    [ValidateSet('Install','Start','Stop','Remove','Status','Check')]
    [string]$Action = 'Status',
    [int]$HttpPort = 80,
    [int]$MysqlPort = 3306,
    [int]$RedisPort = 6379,
    [int]$PhpPort = 9701
)
$ErrorActionPreference = 'Stop'
$Root = $PSScriptRoot
$R = $Root.Replace('\','/')
if ($R -notmatch '^[A-Za-z]:/[ -~]*$' -or $R.Contains('"')) { throw 'Use a local ASCII directory.' }
$Cyg = '/cygdrive/' + $R.Substring(0,1).ToLowerInvariant() + $R.Substring(2)
$Nssm = "$Root\runtime\nssm.exe"
$Names = @('WeBoxModern-MySQL','WeBoxModern-Redis','WeBoxModern-PHP','WeBoxModern-Nginx')
function Invoke-Exe([string]$Exe, [string[]]$Arguments) {
    & $Exe @Arguments
    if ($LASTEXITCODE -ne 0) { throw "$Exe exited with code $LASTEXITCODE" }
}
function Write-Config {
    foreach ($Dir in @('config','storage/mysql','storage/redis','storage/php','storage/php/session','storage/php/upload','storage/nginx','storage/nginx/logs','module/nginx/logs','webroot')) {
        New-Item -ItemType Directory -Path "$Root/$Dir" -Force | Out-Null
    }
    @"
[mysqld]
basedir="$R/module/mysql"
datadir="$R/storage/mysql"
bind-address=127.0.0.1
port=$MysqlPort
"@ | Set-Content -Encoding ASCII "$Root/config/my.ini"
    @"
bind 127.0.0.1
protected-mode yes
port $RedisPort
dir "$Cyg/storage/redis"
save ""
appendonly yes
"@ | Set-Content -Encoding ASCII "$Root/config/redis.conf"
    @"
[PHP]
extension_dir="$R/module/php85/ext"
extension=bz2
extension=curl
extension=gd
extension=mbstring
extension=exif
extension=fileinfo
extension=ftp
extension=mysqli
extension=openssl
extension=pdo_mysql
extension=pdo_pgsql
extension=pdo_sqlite
extension=soap
extension=sockets
extension=xsl
extension=redis
zend_extension=php_xdebug.dll
xdebug.mode=off
expose_php=Off
display_errors=Off
log_errors=On
error_log="$R/storage/php/error.log"
session.save_path="$R/storage/php/session"
upload_tmp_dir="$R/storage/php/upload"
date.timezone=Asia/Shanghai
"@ | Set-Content -Encoding ASCII "$Root/config/php.ini"
    @"
daemon off;
worker_processes 1;
error_log "$R/storage/nginx/logs/error.log";
pid "$R/storage/nginx/nginx.pid";
events { worker_connections 1024; }
http {
    include "$R/module/nginx/conf/mime.types";
    default_type application/octet-stream;
    client_body_temp_path "$R/storage/nginx/client_body_temp";
    proxy_temp_path "$R/storage/nginx/proxy_temp";
    fastcgi_temp_path "$R/storage/nginx/fastcgi_temp";
    uwsgi_temp_path "$R/storage/nginx/uwsgi_temp";
    scgi_temp_path "$R/storage/nginx/scgi_temp";
    server {
        listen 127.0.0.1:$HttpPort;
        server_name localhost;
        root "$R/webroot";
        index index.php index.html;
        location / { try_files `$uri `$uri/ =404; }
        location ~ \.php`$ {
            try_files `$uri =404;
            include "$R/module/nginx/conf/fastcgi_params";
            fastcgi_param SCRIPT_FILENAME `$document_root`$fastcgi_script_name;
            fastcgi_pass 127.0.0.1:$PhpPort;
        }
    }
}
"@ | Set-Content -Encoding ASCII "$Root/config/nginx.conf"
}
function Install-Service([string]$Name,[string]$Exe,[string]$Parameters,[string]$Directory) {
    Invoke-Exe $Nssm @('install',$Name,$Exe)
    Invoke-Exe $Nssm @('set',$Name,'AppDirectory',$Directory)
    Invoke-Exe $Nssm @('set',$Name,'AppParameters',$Parameters)
    Invoke-Exe $Nssm @('set',$Name,'Start','SERVICE_DEMAND_START')
}
function Check-Components {
    Invoke-Exe "$Root/module/nginx/nginx.exe" @('-v')
    Invoke-Exe "$Root/module/mysql/bin/mariadbd.exe" @('--version')
    Invoke-Exe "$Root/module/redis/redis-server.exe" @('--version')
    $Modules = & "$Root/module/php85/php.exe" -c "$Root/config/php.ini" -m
    if ($LASTEXITCODE -ne 0 -or $Modules -notcontains 'redis' -or $Modules -notcontains 'xdebug' -or $Modules -notcontains 'pdo_mysql') { throw 'Required PHP extensions failed to load' }
    Invoke-Exe "$Root/module/nginx/nginx.exe" @('-p',"$Root/module/nginx",'-c',"$Root/config/nginx.conf",'-t')
}
switch ($Action) {
    Install {
        if ($Names | Where-Object { Get-Service -Name $_ -ErrorAction SilentlyContinue }) { throw 'Services already exist. Remove them before installing a new bundle.' }
        if (Test-Path "$Root/config") { throw 'Configuration already exists; use a fresh package directory.' }
        Write-Config
        Check-Components
        if ((Get-ChildItem "$Root/storage/mysql" -Force | Measure-Object).Count -ne 0) { throw 'Refusing to initialize an existing MariaDB data directory.' }
        Invoke-Exe "$Root/module/mysql/bin/mariadb-install-db.exe" @("--datadir=$Root/storage/mysql")
        Install-Service $Names[0] "$Root/module/mysql/bin/mariadbd.exe" "--defaults-file=`"$Root/config/my.ini`"" "$Root/module/mysql"
        Install-Service $Names[1] "$Root/module/redis/redis-server.exe" "`"$Cyg/config/redis.conf`"" "$Root/module/redis"
        Install-Service $Names[2] "$Root/module/php85/php-cgi.exe" "-b 127.0.0.1:$PhpPort -c `"$Root/config/php.ini`"" "$Root/module/php85"
        Invoke-Exe $Nssm @('set',$Names[2],'AppEnvironmentExtra','PHP_FCGI_MAX_REQUESTS=0')
        Install-Service $Names[3] "$Root/module/nginx/nginx.exe" "-p `"$Root/module/nginx`" -c `"$Root/config/nginx.conf`"" "$Root/module/nginx"
        foreach ($Name in $Names) { Start-Service -Name $Name }
    }
    Start { foreach ($Name in $Names) { Start-Service -Name $Name } }
    Stop { for ($i=$Names.Count-1; $i -ge 0; $i--) { Stop-Service -Name $Names[$i] } }
    Remove {
        for ($i=$Names.Count-1; $i -ge 0; $i--) {
            if (Get-Service -Name $Names[$i] -ErrorAction SilentlyContinue) {
                Stop-Service -Name $Names[$i] -ErrorAction SilentlyContinue
                Invoke-Exe $Nssm @('remove',$Names[$i],'confirm')
            }
        }
    }
    Status { Get-Service -Name $Names -ErrorAction SilentlyContinue | Format-Table }
    Check { Check-Components }
}
