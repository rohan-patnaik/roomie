# --- Official download sources -----------------------------------------

# The Omarchy versions seen installing next to Windows in a virtual PC: see docs/TESTING.md.
$OmarchyTried = @('4.0.*', '4.5.0-rc3')

function Get-WebText([string]$Url) {
    for ($attempt = 1; ; $attempt++) {
        try {
            $response = Invoke-WebRequest -Uri $Url -UseBasicParsing -TimeoutSec 60
            # A checksum or version list that came over plain HTTP proves nothing, wherever it was redirected from.
            $landed = $response.BaseResponse.ResponseUri
            if ($landed -and $landed.Scheme -ne 'https') { throw "$Url was redirected to an insecure address ($landed)." }
            $content = $response.Content
            if ($content -is [byte[]]) { $content = [Text.Encoding]::UTF8.GetString($content) }
            return $content
        } catch {
            if ($attempt -ge 3) { throw }
            Write-Log "Trying $Url again: $($_.Exception.Message)"
            Start-Sleep -Seconds 3
        }
    }
}

# The user's Downloads folder, wherever they have moved it, or a folder on the drive asked for.
function Get-DownloadFolder([string]$Drive) {
    $folder = try { (New-Object -ComObject Shell.Application).Namespace('shell:Downloads').Self.Path } catch { $null }
    if (-not $folder -or -not (Test-Path -LiteralPath $folder)) { $folder = Join-Path $env:USERPROFILE 'Downloads' }
    if ($Drive -and -not $folder.StartsWith("$Drive`:", [StringComparison]::OrdinalIgnoreCase)) { $folder = "$Drive`:\roomie" }
    New-Item -ItemType Directory -Path $folder -Force | Out-Null
    $folder
}

function ConvertTo-Version([string]$Text) {
    if ($Text -notmatch '\.') { $Text += '.0' }
    [version]$Text
}

function New-Download([string]$Url, [string]$Sha256, [int64]$Size) {
    [pscustomobject]@{ Url = $Url; Sha256 = $Sha256; Size = $Size; FileName = ([uri]$Url).Segments[-1] }
}

function Resolve-Download($Distro) {
    switch ($Distro.Kind) {
        'ubuntu' {
            # SHA256SUMS lists every point release; take the newest desktop ISO.
            $sums = Get-WebText ($Distro.Base + 'SHA256SUMS')
            $pattern = '(?m)^([0-9a-f]{64}) \*?(' + [regex]::Escape($Distro.Prefix) + '-([\d.]+)-desktop-amd64\.iso)\s*$'
            $best = $null
            foreach ($m in [regex]::Matches($sums, $pattern)) {
                $v = ConvertTo-Version $m.Groups[3].Value
                if (-not $best -or $v -gt $best.Version) { $best = @{ Version = $v; Sha = $m.Groups[1].Value; File = $m.Groups[2].Value } }
            }
            if (-not $best) { throw "Could not find the $($Distro.Name) ISO on $($Distro.Source)." }
            return New-Download ($Distro.Base + $best.File) $best.Sha 0
        }
        'mint' {
            $base = 'https://mirrors.edge.kernel.org/linuxmint/stable/'
            $versions = [regex]::Matches((Get-WebText $base), 'href="(\d+(?:\.\d+)?)/"') |
                ForEach-Object { $_.Groups[1].Value } |
                Sort-Object { ConvertTo-Version $_ } -Descending
            foreach ($v in $versions) {
                try { $sums = Get-WebText "$base$v/sha256sum.txt" } catch { continue }
                $m = [regex]::Match($sums, "(?m)^([0-9a-f]{64}) \*?(linuxmint-[\d.]+-$($Distro.Edition)-64bit\.iso)")
                if ($m.Success) { return New-Download "$base$v/$($m.Groups[2].Value)" $m.Groups[1].Value 0 }
            }
            throw 'Could not find the Linux Mint ISO on the mirror.'
        }
        'pop' {
            $build = Invoke-RestMethod -Uri 'https://api.pop-os.org/builds/24.04/generic' -UseBasicParsing -TimeoutSec 60
            return New-Download $build.url $build.sha_sum ([int64]$build.size)
        }
        'elementary' {
            # The link carries an expiring token, so read it from the site each time.
            # elementary does not publish a checksum; the download is HTTPS from their server.
            $m = [regex]::Match((Get-WebText 'https://elementary.io/'), 'https://dl\.elementaryos\.org/[^"''\s<>]+-amd64[^"''\s<>]*\.iso')
            if (-not $m.Success) { throw 'Could not find the download link on elementary.io.' }
            return New-Download $m.Value $null 0
        }
        'zorin' {
            $base = 'https://mirrors.edge.kernel.org/zorinos-isos/'
            $majors = [regex]::Matches((Get-WebText $base), 'href="(\d+)/"') | ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object -Descending
            foreach ($major in $majors) {
                try { $sums = Get-WebText "$base$major/SHA256SUMS.txt" } catch { continue }
                # Rereleases of a version are named -r1, -r2 and so on.
                $best = $null
                foreach ($m in [regex]::Matches($sums, '(?m)^([0-9a-f]{64})\s+\*?(Zorin-OS-([\d.]+)-Core-64-bit(?:-r(\d+))?\.iso)\s*$')) {
                    $v = ConvertTo-Version $m.Groups[3].Value
                    $r = if ($m.Groups[4].Success) { [int]$m.Groups[4].Value } else { 0 }
                    if (-not $best -or $v -gt $best.Version -or ($v -eq $best.Version -and $r -gt $best.Revision)) {
                        $best = @{ Version = $v; Revision = $r; Sha = $m.Groups[1].Value; File = $m.Groups[2].Value }
                    }
                }
                if ($best) { return New-Download "$base$major/$($best.File)" $best.Sha 0 }
            }
            throw 'Could not find the Zorin OS ISO on the mirror.'
        }
        'debian' {
            $base = 'https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/'
            $m = [regex]::Match((Get-WebText ($base + 'SHA256SUMS')), '(?m)^([0-9a-f]{64}) \*?\s*(debian-live-[\d.]+-amd64-gnome\.iso)\s*$')
            if (-not $m.Success) { throw 'Could not find the Debian live ISO on cdimage.debian.org.' }
            return New-Download ($base + $m.Groups[2].Value) $m.Groups[1].Value 0
        }
        'fedora' {
            # Fedora's own list has beta releases too, whose version isn't a plain number.
            $best = @(Invoke-RestMethod -Uri 'https://fedoraproject.org/releases.json' -UseBasicParsing -TimeoutSec 60) |
                ForEach-Object { $_ } |
                Where-Object { $_.variant -eq 'Workstation' -and $_.arch -eq 'x86_64' -and $_.version -match '^\d+$' -and $_.link -like '*.iso' } |
                Sort-Object { [int]$_.version } -Descending | Select-Object -First 1
            if (-not $best) { throw 'Could not find Fedora Workstation in the list on fedoraproject.org.' }
            return New-Download $best.link $best.sha256 ([int64]$best.size)
        }
        'ultramarine' {
            $base = 'https://images.fyralabs.com/isos/ultramarine/'
            $versions = [regex]::Matches((Get-WebText $base), 'href="(\d+)/"') | ForEach-Object { [int]$_.Groups[1].Value } | Sort-Object -Descending
            foreach ($v in $versions) {
                $file = "ultramarine-$($Distro.Edition)-$v-live-anaconda-x86_64.iso"
                try { $sums = Get-WebText "$base$v/$file.sha256sum" } catch { continue }
                $m = [regex]::Match($sums, '^[0-9a-f]{64}')
                if ($m.Success) { return New-Download "$base$v/$file" $m.Value 0 }
            }
            throw 'Could not find the Ultramarine ISO on images.fyralabs.com.'
        }
        'cachyos' {
            # cachyos.org and its main mirror only speak TLS 1.3, which Windows 10 can't. Their CDN has
            # the files and the checksums but no folder list, so the first mirror on their download page says which builds exist.
            $builds = [regex]::Matches((Get-WebText 'https://mirror.zyner.org/cachyos/ISO/desktop/'), 'href="(\d{6})/"') | ForEach-Object { $_.Groups[1].Value } | Sort-Object -Descending
            foreach ($build in $builds) {
                $url = "https://cdn77.cachyos.org/ISO/desktop/$build/cachyos-desktop-linux-$build.iso"
                try { $sums = Get-WebText "$url.sha256" } catch { continue }
                $m = [regex]::Match($sums, '^[0-9a-f]{64}')
                if ($m.Success) { return New-Download $url $m.Value 0 }
            }
            throw "Could not find the CachyOS ISO on CachyOS's download servers."
        }
        'omarchy' {
            # From 4.5 the name ends in -x86, next to an -aarch64 one.
            $m = [regex]::Match((Get-WebText 'https://omarchy.org/'), 'https://iso\.omarchy\.org/omarchy-(\d+\.\d+\.\d+(?:-rc\d+)?)(?:-x86)?\.iso')
            if (-not $m.Success) { throw 'Could not find the Omarchy ISO on omarchy.org.' }
            # Each version has changed its installer, so only those seen installing next to Windows are taken.
            $version = $m.Groups[1].Value
            if (-not @($OmarchyTried | Where-Object { $version -like $_ }).Count) { throw "omarchy.org now offers version $version, and roomie has only tried $(($OmarchyTried -replace '\.\*$') -join ' and ')." }
            $sum = [regex]::Match((Get-WebText "$($m.Value).sha256"), '^[0-9a-f]{64}')
            if (-not $sum.Success) { throw 'Could not find the checksum for the Omarchy ISO.' }
            return New-Download $m.Value $sum.Value 0
        }
        'arch' {
            $base = 'https://geo.mirror.pkgbuild.com/iso/latest/'
            $m = [regex]::Match((Get-WebText ($base + 'sha256sums.txt')), '(?m)^([0-9a-f]{64}) \*?\s*(archlinux-\d{4}\.\d{2}\.\d{2}-x86_64\.iso)\s*$')
            if (-not $m.Success) { throw 'Could not find the Arch Linux ISO on the mirror.' }
            return New-Download ($base + $m.Groups[2].Value) $m.Groups[1].Value 0
        }
    }
    throw "Unknown system '$($Distro.Id)'."
}

# --- Download ------------------------------------------------------------

# The ISO is checked in a folder the user can write to, and used later. Between the two, anything running
# as that user could swap it. So the file is opened once, shared for reading only, and kept open until the
# installer has been copied from it: what was hashed is what gets used.
$script:IsoLock = $null

function Lock-Iso([string]$Path) {
    Unlock-Iso
    # Done before the hold, because changing it needs write access: Windows refuses to mount sparse files.
    if ((Get-Item -LiteralPath $Path).Attributes -band [IO.FileAttributes]::SparseFile) {
        & fsutil.exe sparse setflag $Path 0 | Out-Null
        Write-Log 'Cleared the sparse flag on the ISO.'
    }
    $script:IsoLock = [IO.File]::Open($Path, [IO.FileMode]::Open, [IO.FileAccess]::Read, [IO.FileShare]::Read)
}

function Unlock-Iso {
    if ($script:IsoLock) { try { $script:IsoLock.Dispose() } catch { } }
    $script:IsoLock = $null
}

function Get-LockedIsoSha256 {
    [void]$script:IsoLock.Seek(0, 'Begin')
    $sha = [Security.Cryptography.SHA256]::Create()
    try { -join ($sha.ComputeHash($script:IsoLock) | ForEach-Object { $_.ToString('X2') }) } finally { $sha.Dispose() }
}

function Test-Sha256([string]$Path, [string]$Expected) {
    Set-Stage 2
    Set-Status 'Checking the download against the official checksum (takes a minute)...'
    Lock-Iso $Path
    $good = (Get-LockedIsoSha256) -eq $Expected.ToUpperInvariant()
    if (-not $good) { Unlock-Iso }
    $good
}

# Refuses early rather than filling the drive and failing an hour in.
function Assert-DownloadRoom([string]$Path, [int64]$Total, [int64]$Done) {
    $needed = $(if ($Total) { $Total } else { 7GB }) - $Done + 1GB
    $root = [IO.Path]::GetPathRoot($Path)
    $free = ([IO.DriveInfo]$root).AvailableFreeSpace
    if ($free -lt $needed) {
        throw ('The download needs {0:N0} GB free on {1} and only {2:N0} GB is free. Free up some space, choose another drive for the download, or download the ISO yourself and pick "Use an ISO file".' -f ($needed / 1GB), $root, ($free / 1GB))
    }
}

# curl.exe ignores Windows' proxy setting, so pass it on.
function Get-CurlProxy([string]$Url) {
    try {
        $proxy = [Net.WebRequest]::GetSystemWebProxy().GetProxy([uri]$Url)
        if ($proxy -and $proxy.AbsoluteUri -ne ([uri]$Url).AbsoluteUri) { $proxy.AbsoluteUri }
    } catch { }
}

function Get-CurlMessage([int]$Code) {
    switch ($Code) {
        5 { return "Couldn't reach the proxy set in Windows. Check its settings, or try another network, and click Install again; it will pick up where it left off." }
        { $_ -in 6, 7 } { return "Couldn't reach the download server. Check the internet connection and click Install again; it will pick up where it left off." }
        56 { return "The connection dropped, or a work network's proxy refused it. Try another network, or download the ISO yourself and pick ""Use an ISO file""." }
        23 { return "Couldn't save the download. Check the drive has free space and click Install again." }
        28 { return 'The download stalled. Check the internet connection and click Install again; it will pick up where it left off.' }
        { $_ -in 35, 60 } { return "A secure connection to the download server failed. Check this PC's date and time are correct, then click Install again." }
    }
    if ($Code -eq 22) { return 'The download server returned an error. It may be busy, or a proxy may be blocking it. Click Install again later; it will pick up where it left off.' }
    "The download stopped (curl error $Code). Check the internet connection and click Install again; it will pick up where it left off."
}

function Invoke-Curl([string]$Url, [string]$Part, [int64]$Total, [string]$Name, [switch]$NoRevocationCheck) {
    # -C - resumes a half-finished download if Install is clicked again. The speed limit
    # ends a connection that has quietly died, which --retry then reopens.
    # HTTPS only, including every redirect: a mirror can't hand the download to a plain HTTP server.
    $curlArgs = @('--proto', '=https', '--proto-redir', '=https', '-L', '--fail', '--silent', '--show-error', '--retry', '5', '--retry-delay', '5',
        '--connect-timeout', '30', '--speed-limit', '1024', '--speed-time', '120',
        '-C', '-', '-o', "`"$Part`"", "`"$Url`"")
    if ($NoRevocationCheck) { $curlArgs = @('--ssl-no-revoke') + $curlArgs }
    $proxy = Get-CurlProxy $Url
    # An empty -U : means sign in to the proxy as the current Windows user.
    if ($proxy) { $curlArgs = @('--proxy', "`"$proxy`"", '--proxy-anyauth', '-U', ':') + $curlArgs }
    $curl = Join-Path $env:SystemRoot 'System32\curl.exe'
    $proc = Start-Process -FilePath $curl -ArgumentList $curlArgs -PassThru -WindowStyle Hidden
    $null = $proc.Handle   # keeps ExitCode readable after the process exits
    $Sync.ChildPid = $proc.Id   # lets the app stop the download if it is closed
    Set-Status "Downloading $Name..."
    while (-not $proc.HasExited) {
        if ($Total -and (Test-Path -LiteralPath $Part)) {
            $done = (Get-Item -LiteralPath $Part).Length
            $Sync.Status = 'Downloading {0}... {1:N1} of {2:N1} GB' -f $Name, ($done / 1GB), ($Total / 1GB)
            Set-ByteProgress $done $Total
        }
        Start-Sleep -Milliseconds 700
    }
    $Sync.ChildPid = $null   # that number can go to another process now
    $proc.ExitCode
}

function Test-ServerAnswers([string]$Url) {
    try { [void](Invoke-WebRequest -Uri $Url -Method Head -UseBasicParsing -TimeoutSec 60); $true } catch { $false }
}

function Invoke-Download($Download, [string]$Path) {
    Set-Stage 1
    $part = "$Path.part"
    $total = $Download.Size
    if (-not $total) {
        try {
            $head = Invoke-WebRequest -Uri $Download.Url -Method Head -UseBasicParsing -TimeoutSec 60
            $total = [int64]($head.Headers['Content-Length'] | Select-Object -First 1)
        } catch { $total = 0 }
    }
    $done = if (Test-Path -LiteralPath $part) { (Get-Item -LiteralPath $part).Length } else { 0 }
    # Bigger than the real file means it came from a different release.
    if ($total -and $done -gt $total) {
        Remove-Item -LiteralPath $part -Force
        $done = 0
    }
    Assert-DownloadRoom $Path $total $done

    if ($total -and $done -eq $total) {
        Write-Log 'Download already complete.'
    } elseif (-not (Test-Path (Join-Path $env:SystemRoot 'System32\curl.exe'))) {
        Set-Status "Downloading $($Download.FileName)..."
        Start-BitsTransfer -Source $Download.Url -Destination $part
    } else {
        $code = Invoke-Curl $Download.Url $part $total $Download.FileName
        # 22 and 33: the server refused to resume, usually because the partial file is already
        # whole or is from an older link. Start from zero once, but only if the server is
        # answering: 22 is also any HTTP error, and that shouldn't cost gigabytes of progress.
        if ($code -in 22, 33 -and (Test-Path -LiteralPath $part) -and (Test-ServerAnswers $Download.Url)) {
            Write-Log "The server would not resume the download (curl error $code); starting again."
            Remove-Item -LiteralPath $part -Force
            $code = Invoke-Curl $Download.Url $part $total $Download.FileName
        }
        # Antivirus and work networks that look inside HTTPS often leave a certificate whose revocation
        # can't be checked. The certificate is still checked, and so is the checksum afterwards.
        if ($code -eq 35) {
            Write-Log 'The secure connection failed (curl error 35); trying once without the revocation check.'
            $code = Invoke-Curl $Download.Url $part $total $Download.FileName -NoRevocationCheck
        }
        if ($code -ne 0) { throw (Get-CurlMessage $code) }
    }

    $size = (Get-Item -LiteralPath $part).Length
    if ($total -and $size -ne $total) {
        Remove-Item -LiteralPath $part -Force
        throw ('The download came out the wrong size ({0:N0} bytes, expected {1:N0}). Click Install to download it again.' -f $size, $total)
    }
    Move-Item -LiteralPath $part -Destination $Path -Force
}

# With no checksum to go on, this is what stops a web page saved as an ISO being used again and again.
function Test-IsoFile([string]$Path) {
    $stream = [IO.File]::OpenRead($Path)
    try {
        [void]$stream.Seek(32769, 'Begin')
        $bytes = New-Object byte[] 5
        $stream.Read($bytes, 0, 5) -eq 5 -and [Text.Encoding]::ASCII.GetString($bytes) -ceq 'CD001'
    } finally { $stream.Dispose() }
}

# For projects that publish no checksum, the hash of what roomie downloaded itself, kept where only
# administrators can write. Without it, any ISO-shaped file left at that path would be used.
$DownloadsRecordPath = Join-Path $StateDir 'downloads.json'

function Get-RememberedSha256([string]$Path) {
    if (-not (Test-Path -LiteralPath $DownloadsRecordPath)) { return $null }
    try {
        $record = Get-Content -LiteralPath $DownloadsRecordPath -Raw | ConvertFrom-Json
        $entry = @($record | Where-Object { $_.Path -eq $Path }) | Select-Object -First 1
        if ($entry) { [string]$entry.Sha256 }
    } catch { $null }
}

function Save-RememberedSha256([string]$Path, [string]$Sha256) {
    $record = @()
    if (Test-Path -LiteralPath $DownloadsRecordPath) {
        try { $record = @(Get-Content -LiteralPath $DownloadsRecordPath -Raw | ConvertFrom-Json | Where-Object { $_.Path -ne $Path }) } catch { }
    }
    $record += [pscustomobject]@{ Path = $Path; Sha256 = $Sha256; Saved = (Get-Date).ToString('s') }
    Write-StateFile $DownloadsRecordPath (ConvertTo-Json @($record) -Depth 3)
}

function Get-Iso($Download, [string]$Path) {
    if (Test-Path -LiteralPath $Path) {
        $good = if ($Download.Sha256) { Test-Sha256 $Path $Download.Sha256 } else {
            $remembered = Get-RememberedSha256 $Path
            if (-not $remembered) { Write-Log "roomie didn't download the copy in $Path itself, and there's no checksum to check it against." }
            $remembered -and (Test-Sha256 $Path $remembered)
        }
        if ($good) {
            Write-Log "Using the copy already in $Path"
            return
        }
        Write-Log 'The file already downloaded is damaged; downloading it again.'
        Remove-Item -LiteralPath $Path -Force
    }
    Invoke-Download $Download $Path
    if ($Download.Sha256) {
        if (-not (Test-Sha256 $Path $Download.Sha256)) {
            Remove-Item -LiteralPath $Path -Force
            throw 'The downloaded file is damaged (checksum does not match). Click Install to download it again.'
        }
        Write-Log 'Checksum matches the official one.'
    } else {
        if (-not (Test-IsoFile $Path)) {
            Remove-Item -LiteralPath $Path -Force
            throw 'What downloaded isn''t an ISO. A network filter or a busy server may have sent a web page instead. Click Install to try again.'
        }
        Lock-Iso $Path
        Save-RememberedSha256 $Path (Get-LockedIsoSha256)
        Write-Log 'This project does not publish a checksum. The file came over a secure HTTPS connection from its official server.'
    }
}

# --- Your own ISO, checked against the official list --------------------------

# Where the project publishes the checksum for a file of this name, most likely first. Nothing for a
# name no project here uses: that ISO is unknown, not wrong.
function Get-OfficialChecksumUrls([string]$FileName) {
    $ubuntu = @(Get-Catalog | Where-Object Kind -eq 'ubuntu' | ForEach-Object { $_.Prefix })
    if ($FileName -cmatch '^([a-z-]+)-(\d+\.\d+)(\.\d+)?-desktop-amd64\.iso$' -and $ubuntu -contains $Matches[1]) {
        $id = $Matches[1]; $short = $Matches[2]; $full = $Matches[2] + $Matches[3]
        # A point release has its own folder once the next one is out, and the plain one has the newest.
        $folders = @($full, $short) | Select-Object -Unique
        if ($id -eq 'ubuntu') { return $folders | ForEach-Object { "https://releases.ubuntu.com/$_/SHA256SUMS" } }
        return $folders | ForEach-Object { "https://cdimage.ubuntu.com/$id/releases/$_/release/SHA256SUMS" }
    }
    switch -Regex ($FileName) {
        '^linuxmint-(\d+(?:\.\d+)?)-\w+-64bit\.iso$' { return "https://mirrors.edge.kernel.org/linuxmint/stable/$($Matches[1])/sha256sum.txt" }
        '^Zorin-OS-(\d+)(?:\.\d+)*-Core-64-bit(?:-r\d+)?\.iso$' { return "https://mirrors.edge.kernel.org/zorinos-isos/$($Matches[1])/SHA256SUMS.txt" }
        '^debian-live-(\d+\.\d+\.\d+)-amd64-\w+\.iso$' {
            return 'https://cdimage.debian.org/debian-cd/current-live/amd64/iso-hybrid/SHA256SUMS',
                "https://cdimage.debian.org/cdimage/archive/$($Matches[1])-live/amd64/iso-hybrid/SHA256SUMS"
        }
        '^archlinux-(\d{4}\.\d{2}\.\d{2})-x86_64\.iso$' { return "https://geo.mirror.pkgbuild.com/iso/$($Matches[1])/sha256sums.txt" }
        '^cachyos-desktop-linux-(\d{6})\.iso$' { return "https://cdn77.cachyos.org/ISO/desktop/$($Matches[1])/$FileName.sha256" }
        '^ultramarine-\w+-(\d+)-live-anaconda-x86_64\.iso$' { return "https://images.fyralabs.com/isos/ultramarine/$($Matches[1])/$FileName.sha256sum" }
        '^omarchy-\d+\.\d+\.\d+(?:-rc\d+)?(?:-x86)?\.iso$' { return "https://iso.omarchy.org/$FileName.sha256" }
        '^Fedora-Workstation-Live-.*\.iso$' { return 'https://fedoraproject.org/releases.json' }
    }
}

# The official SHA256 for a file of this name, and where it came from, or nothing.
function Find-OfficialSha256([string]$FileName) {
    foreach ($url in @(Get-OfficialChecksumUrls $FileName)) {
        try { $text = Get-WebText $url } catch { continue }
        $sha = $null
        if ($url -like '*/releases.json') {
            $entry = @($text | ConvertFrom-Json) | ForEach-Object { $_ } |
                Where-Object { $_.link -and $_.sha256 -and ([uri]$_.link).Segments[-1] -eq $FileName } | Select-Object -First 1
            if ($entry) { $sha = $entry.sha256 }
        } elseif ($url -match '\.sha256(sum)?$') {
            $m = [regex]::Match($text, '^\s*([0-9a-fA-F]{64})')
            if ($m.Success) { $sha = $m.Groups[1].Value }
        } else {
            $m = [regex]::Match($text, '(?m)^([0-9a-fA-F]{64})\s+\*?' + [regex]::Escape($FileName) + '\s*$')
            if ($m.Success) { $sha = $m.Groups[1].Value }
        }
        if ($sha) { return [pscustomobject]@{ Sha256 = $sha.ToUpperInvariant(); Source = ([uri]$url).Host } }
    }
}

# For an ISO someone picked: match, unknown, or refused. Needs the ISO held (Lock-Iso) first, so the
# file checked is the file used. Can't reach the server, or a name no project uses: carry on, and say so.
function Test-OwnIso([string]$Path) {
    $name = [IO.Path]::GetFileName($Path)
    Set-Status "Looking up the official checksum for $name..."
    $official = try { Find-OfficialSha256 $name } catch { Write-Log "Could not look up a checksum for $name`: $($_.Exception.Message)"; $null }
    if (-not $official) {
        Write-Log "No official checksum found for $name, so it's used as it is."
        Set-Status "roomie couldn't find an official checksum for $name, so it's used as it is."
        return [pscustomobject]@{ Result = 'unknown'; Source = $null }
    }
    Set-Status "Checking $name against the checksum from $($official.Source) (takes a minute)..."
    if ((Get-LockedIsoSha256) -ne $official.Sha256) {
        Unlock-Iso
        throw "$name is named like an official ISO, but it doesn't match the checksum $($official.Source) publishes for it. It may be damaged or changed. Download it again from the project's site, or let roomie download it."
    }
    Write-Log "$name matches the official checksum from $($official.Source)."
    Set-Status "$name matches the official checksum from $($official.Source)."
    [pscustomobject]@{ Result = 'match'; Source = $official.Source }
}
