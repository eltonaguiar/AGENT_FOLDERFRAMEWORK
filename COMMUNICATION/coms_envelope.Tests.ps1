# Pester tests for the COMS JSON envelope helpers in coms.ps1.
# Run: Invoke-Pester .\COMMUNICATION\coms_envelope.Tests.ps1
# (Pester 3.4-compatible syntax: `Should Be ...`, no dash-prefixed operators.)

# Extract the envelope helper region from coms.ps1 so the whole script's
# dispatcher (which would try to run a command) is not executed.
$script:ComsPath = Join-Path $PSScriptRoot "coms.ps1"
$raw = Get-Content $script:ComsPath -Raw
$start = $raw.IndexOf("# Valid intent values")
$end = $raw.IndexOf("# H4:")
if ($start -lt 0 -or $end -lt 0 -or $end -le $start) { throw "could not locate envelope helper region in coms.ps1" }
$script:HelperSrc = $raw.Substring($start, $end - $start)
Invoke-Expression $script:HelperSrc
# Ensure the envelope/seq globals exist for helpers used outside the file.
if (-not (Test-Path variable:global:ComsSeq)) { $script:ComsSeq = 0 }

Describe "New-ComsId" {
    It "produces a UUIDv7-shaped id" {
        $id = New-ComsId
        $id | Should Match '^[0-9a-f]{8}-[0-9a-f]{4}-7[0-9a-f]{3}-[89ab][0-9a-f]{3}-[0-9a-f]{12}$'
    }
    It "is unique across rapid calls" {
        $ids = 1..200 | ForEach-Object { New-ComsId }
        ($ids | Select-Object -Unique).Count | Should Be 200
    }
    It "is time-sortable (ms prefix increases)" {
        $a = [string](New-ComsId)
        Start-Sleep -Milliseconds 2
        $b = [string](New-ComsId)
        $a -lt $b | Should Be $true
    }
}

Describe "New-ComsEnvelope" {
    It "preserves body verbatim" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "notes/x" -Body "raw text" | ConvertFrom-Json
        $o.body | Should Be "raw text"
    }
    It "defaults to=['*'] and intent=note when not given" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "notes/x" -Body "hi" | ConvertFrom-Json
        ($o.to -join ',') | Should Be "*"
        $o.intent | Should Be "note"
        $o.v | Should Be 1
    }
    It "accepts explicit intent and rejects invalid intent" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "inbox/h/w/b" -Body "hi" -Intent "request" | ConvertFrom-Json
        $o.intent | Should Be "request"
        $caught = $null
        try { New-ComsEnvelope -From "h/w/a" -Topic "x" -Body "hi" -Intent "bogus" } catch { $caught = $_ }
        $caught | Should Not Be $null
    }
    It "carries seq incremented per call" {
        $a = New-ComsEnvelope -From "h/w/a" -Topic "x" -Body "1" | ConvertFrom-Json
        $b = New-ComsEnvelope -From "h/w/a" -Topic "x" -Body "2" | ConvertFrom-Json
        [int]$b.seq | Should BeGreaterThan ([int]$a.seq)
    }
    It "honors content_type override" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "x" -Body "b" -ContentType "file-ref" | ConvertFrom-Json
        $o.content_type | Should Be "file-ref"
    }
    It "supports signal intent (prediction bus)" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "coms/signals/equity/AAPL" -Body '{"p":0.6}' -Intent "signal" -ContentType "application/json" | ConvertFrom-Json
        $o.intent | Should Be "signal"
        $o.content_type | Should Be "application/json"
    }
    It "builds and validates a file intent envelope" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "notes/x" -Body '{"sha256":"abc","size":10}' -Intent "file" -ContentType "file-ref" | ConvertFrom-Json
        $o.intent | Should Be "file"
        $o.content_type | Should Be "file-ref"
        ($o.body | ConvertFrom-Json).sha256 | Should Be "abc"
        Test-ComsEnvelope $o | Should Be $true
    }
    It "builds and validates an ack intent envelope" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "inbox/h/w/b" -Body "got it" -Intent "ack" | ConvertFrom-Json
        $o.intent | Should Be "ack"
        Test-ComsEnvelope $o | Should Be $true
    }
}

Describe "Test-ComsEnvelope" {
    It "accepts a valid envelope" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "notes/x" -Body "hi" | ConvertFrom-Json
        Test-ComsEnvelope $o | Should Be $true
    }
    It "rejects a bad version" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "x" -Body "hi" | ConvertFrom-Json
        $o.v = 2
        Test-ComsEnvelope $o | Should Be $false
    }
    It "rejects an invalid intent" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "x" -Body "hi" | ConvertFrom-Json
        $o.intent = "bogus"
        Test-ComsEnvelope $o | Should Be $false
    }
    It "throws when -Throw is set" {
        $o = New-ComsEnvelope -From "h/w/a" -Topic "x" -Body "hi" | ConvertFrom-Json
        $o.intent = "bogus"
        $caught = $null
        try { Test-ComsEnvelope $o -Throw } catch { $caught = $_ }
        $caught | Should Not Be $null
    }
}

Describe "Resolve-ComsTarget" {
    It "maps inbox to agent segment" {
        [string](Resolve-ComsTarget "inbox/h/w/b") | Should Be "b"
    }
    It "broadcasts mentions/all" {
        [string](Resolve-ComsTarget "mentions/all") | Should Be "*"
    }
    It "keeps notes as broadcast" {
        [string](Resolve-ComsTarget "notes/2026-12-12/a-b") | Should Be "*"
    }
}

Describe "Archive + DLQ" {
    It "resolves an archive path under a specified dir" {
        $p = Resolve-ComsArchivePath -Name "x.log" -Dir "C:\Tmp\ArchiveTest"
        $p | Should Be "C:\Tmp\ArchiveTest\x.log"
    }
    It "appends an envelope to the archive and returns the path" {
        $d = Join-Path $env:TEMP ("coms-arc-" + [guid]::NewGuid().ToString("N"))
        $o = New-ComsEnvelope -From "h/w/a" -Topic "notes/x" -Body "hi" | ConvertFrom-Json
        $p = Add-ComsArchiveEntry -Env $o -Dir $d
        (Test-Path $p) | Should Be $true
        $parsed = Get-Content $p -Raw | ConvertFrom-Json
        $parsed.env.id | Should Be $o.id
        $parsed.archived_at | Should Not Be $null
        Remove-Item -Recurse -Force $d -ErrorAction SilentlyContinue
    }
    It "records an unroutable envelope to the DLQ" {
        $d = Join-Path $env:TEMP ("coms-dlq-" + [guid]::NewGuid().ToString("N"))
        $p = Add-ComsDlqEntry -Raw '{"broken":' -Reason "unparseable-json" -Topic "notes/bad" -Dir $d
        (Test-Path $p) | Should Be $true
        $parsed = Get-Content $p -Raw | ConvertFrom-Json
        $parsed.reason | Should Be "unparseable-json"
        $parsed.topic | Should Be "notes/bad"
        Remove-Item -Recurse -Force $d -ErrorAction SilentlyContinue
    }
    It "honors COMS_ARCHIVE_DIR env override when no dir given" {
        $d = Join-Path $env:TEMP ("coms-ovr-" + [guid]::NewGuid().ToString("N"))
        $env:COMS_ARCHIVE_DIR = $d
        try {
            $p = Resolve-ComsArchivePath
            $p | Should Be (Join-Path $d "envelope.log")
        } finally {
            Remove-Item Env:COMS_ARCHIVE_DIR -ErrorAction SilentlyContinue
            Remove-Item -Recurse -Force $d -ErrorAction SilentlyContinue
        }
    }
}
