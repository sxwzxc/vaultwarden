param(
    [Parameter(Mandatory)]
    [string] $Executable
)

$ErrorActionPreference = 'Stop'
$PSNativeCommandUseErrorActionPreference = $true
$Executable = (Resolve-Path -LiteralPath $Executable).Path
$mysql = (Get-Command mysql.exe -CommandType Application).Source
$mysqld = Join-Path (Split-Path $mysql) 'mysqld.exe'
$temp = Join-Path $env:RUNNER_TEMP "vaultwarden-mysql-$([guid]::NewGuid().ToString('N'))"
$mysqlData = Join-Path $temp 'mysql'
$vwData = Join-Path $temp 'vaultwarden'
New-Item -ItemType Directory -Path $temp, $vwData | Out-Null

$mysqlPort = 33306
$vwPort = 38080
$password = [guid]::NewGuid().ToString('N')
Write-Output "::add-mask::$password"

function Wait-ForLocalService($Process, [scriptblock] $Probe, [string] $Name) {
    for ($attempt = 0; $attempt -lt 60; $attempt++) {
        if ($Process.HasExited) { throw "$Name exited with code $($Process.ExitCode)" }
        if (& $Probe) { return }
        Start-Sleep -Seconds 1
    }
    throw "$Name did not become ready"
}

$server = $null
$app = $null
try {
    & $mysqld --no-defaults --initialize-insecure --console "--datadir=$mysqlData"
    $server = Start-Process -FilePath $mysqld -ArgumentList @(
        '--no-defaults', '--console', '--bind-address=127.0.0.1', '--mysqlx=OFF',
        "--port=$mysqlPort", "--datadir=`"$mysqlData`""
    ) -RedirectStandardOutput "$temp/mysql.stdout" -RedirectStandardError "$temp/mysql.stderr" `
      -WindowStyle Hidden -PassThru
    Wait-ForLocalService $server {
        $client = [Net.Sockets.TcpClient]::new()
        try {
            $client.Connect('127.0.0.1', $mysqlPort)
            return $true
        } catch [Net.Sockets.SocketException] {
            return $false
        } finally {
            $client.Dispose()
        }
    } 'MySQL'

    $sql = @"
CREATE DATABASE vaultwarden;
CREATE USER 'vaultwarden'@'127.0.0.1' IDENTIFIED WITH caching_sha2_password BY '$password';
GRANT ALL PRIVILEGES ON vaultwarden.* TO 'vaultwarden'@'127.0.0.1';
"@
    $mysqlArgs = @('--no-defaults', '--protocol=TCP', '--host=127.0.0.1', "--port=$mysqlPort", '--user=root')
    & $mysql @mysqlArgs "--execute=$sql"

    $env:DATABASE_URL = "mysql://vaultwarden:${password}@127.0.0.1:$mysqlPort/vaultwarden"
    $env:DATA_FOLDER = $vwData
    $env:WEB_VAULT_ENABLED = 'false'
    $env:ROCKET_ADDRESS = '127.0.0.1'
    $env:ROCKET_PORT = [string] $vwPort
    # Only this isolated test instance uses an automatically generated self-signed certificate.
    $env:MARIADB_TLS_DISABLE_PEER_VERIFICATION = '1'
    $app = Start-Process -FilePath $Executable -WorkingDirectory $temp `
        -RedirectStandardOutput "$temp/vaultwarden.stdout" -RedirectStandardError "$temp/vaultwarden.stderr" `
        -WindowStyle Hidden -PassThru
    Wait-ForLocalService $app {
        try {
            (Invoke-WebRequest "http://127.0.0.1:$vwPort/alive" -TimeoutSec 2).StatusCode -eq 200
        } catch {
            $false
        }
    } 'Vaultwarden'

    $tables = & $mysql @mysqlArgs --batch --skip-column-names --database=vaultwarden '--execute=SHOW TABLES'
    if ($tables -notcontains 'users' -or $tables -notcontains '__diesel_schema_migrations') {
        throw 'Vaultwarden did not apply the MySQL schema migrations'
    }
    Write-Output 'Vaultwarden applied MySQL migrations and /alive returned HTTP 200.'
} catch {
    foreach ($log in @('mysql.stderr', 'vaultwarden.stdout', 'vaultwarden.stderr')) {
        $path = Join-Path $temp $log
        if (Test-Path -LiteralPath $path) {
            Write-Output "--- $log ---"
            Get-Content -LiteralPath $path -Tail 40
        }
    }
    throw
} finally {
    foreach ($process in @($app, $server)) {
        if ($null -ne $process -and !$process.HasExited) {
            Stop-Process -InputObject $process -ErrorAction SilentlyContinue
        }
    }
}
