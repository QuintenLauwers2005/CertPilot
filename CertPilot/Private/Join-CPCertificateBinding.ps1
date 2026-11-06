function Join-CPCertificateBinding {
    <#
    .SYNOPSIS
        Koppelt certificaten aan IIS-bindings en maakt de inventarisobjecten.
    .DESCRIPTION
        Verwacht de records van Get-CPRemoteCertificateData. Bindings worden gekoppeld
        op servernaam en thumbprint. Elk certificaat levert een object van het type
        CertPilot.CertificateInventoryItem op; zonder binding is Sites een lege lijst.
        Praat niet met servers en is dus volledig te testen met eigen invoer.
    #>
    [CmdletBinding()]
    [OutputType('CertPilot.CertificateInventoryItem')]
    param(
        [Parameter(Mandatory, ValueFromPipeline)]
        [AllowEmptyCollection()]
        [AllowNull()]
        [object[]]$InputObject,

        # Vast te zetten in tests; standaard nu.
        [datetime]$ReferenceDate = (Get-Date)
    )

    begin {
        $records = New-Object -TypeName 'System.Collections.Generic.List[object]'
    }

    process {
        foreach ($record in $InputObject) {
            if ($null -ne $record) {
                $records.Add($record)
            }
        }
    }

    end {
        $bindingsByKey = @{}
        foreach ($binding in $records) {
            if ($binding.RecordType -ne 'Binding' -or -not $binding.CertificateHash) {
                continue
            }
            $key = '{0}|{1}' -f $binding.ComputerName, $binding.CertificateHash.ToUpperInvariant()
            if (-not $bindingsByKey.ContainsKey($key)) {
                $bindingsByKey[$key] = New-Object -TypeName 'System.Collections.Generic.List[object]'
            }
            $bindingsByKey[$key].Add($binding)
        }

        $matchedKeys = @{}
        foreach ($certificate in $records) {
            if ($certificate.RecordType -ne 'Certificate') {
                continue
            }
            $key = '{0}|{1}' -f $certificate.ComputerName, $certificate.Thumbprint.ToUpperInvariant()
            $certificateBindings = @()
            if ($bindingsByKey.ContainsKey($key)) {
                # ToArray in plaats van @(): in PowerShell 7.6 geeft @() rond een
                # List[object] met PSCustomObjects de fout 'Argument types do not match'.
                $certificateBindings = $bindingsByKey[$key].ToArray()
                $matchedKeys[$key] = $true
            }

            [PSCustomObject]@{
                PSTypeName    = 'CertPilot.CertificateInventoryItem'
                ComputerName  = $certificate.ComputerName
                Thumbprint    = $certificate.Thumbprint
                Subject       = $certificate.Subject
                DnsNames      = [string[]]@($certificate.DnsNameList | Where-Object { $_ })
                Issuer        = $certificate.Issuer
                NotBefore     = $certificate.NotBefore
                NotAfter      = $certificate.NotAfter
                # In UTC, zodat het uur van zomer- of wintertijd geen dag verschil geeft.
                DaysRemaining = [int][math]::Floor(($certificate.NotAfter.ToUniversalTime() - $ReferenceDate.ToUniversalTime()).TotalDays)
                HasPrivateKey = $certificate.HasPrivateKey
                Sites         = [string[]]@($certificateBindings | ForEach-Object { $_.SiteName } | Sort-Object -Unique)
                Bindings      = @($certificateBindings | ForEach-Object {
                        [PSCustomObject]@{
                            SiteName = $_.SiteName
                            Protocol = $_.Protocol
                            HostName = $_.HostName
                            Port     = $_.Port
                        }
                    })
            }
        }

        foreach ($key in $bindingsByKey.Keys) {
            if (-not $matchedKeys.ContainsKey($key)) {
                foreach ($binding in $bindingsByKey[$key]) {
                    Write-Warning ('Binding {0} van site {1} op {2} verwijst naar certificaat {3}, dat niet in LocalMachine\My staat.' -f $binding.BindingInformation, $binding.SiteName, $binding.ComputerName, $binding.CertificateHash)
                }
            }
        }
    }
}
