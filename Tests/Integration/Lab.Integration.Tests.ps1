<#
    Integratietests: CertPilot tegen het labo (DC1, WEB1 en de step-ca op de beheer-pc).

    Ze draaien niet in CI, want GitHub kan het labo niet bereiken. Lokaal:

        Invoke-Pester -Path .\Tests\Integration -Output Detailed

    Vereist:
      - WEB1 (192.168.56.20) en DC1 (192.168.56.10) draaien;
      - het account in %LOCALAPPDATA%\CertPilot-lab\dc1-credential.xml (Export-Clixml);
      - voor de volledige keten: de container certpilot-ca draait, en het labo is net
        teruggezet met Initialize-CPLab.ps1 -Reset;
      - voor RDP: Initialize-CPLabRdp.ps1 op WEB1 (anders worden die tests overgeslagen);
      - voor AD CS: Initialize-CPLabAdcs.ps1 op DC1 (anders worden die tests overgeslagen).

    Let op: de test van de volledige keten verandert het labo echt. De andere tests
    laten het labo achter zoals ze het vonden: RDP gaat terug naar zijn certificaat,
    de testcertificaten en PFX-bestanden worden verwijderd. Alleen de database van de
    AD CS-CA houdt de aanvragen bij.
#>

Describe 'Inventaris tegen WEB1' -Tag 'Integration' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
        $script:web1 = '192.168.56.20'
        $credentialFile = Join-Path $env:LOCALAPPDATA 'CertPilot-lab\dc1-credential.xml'
        if (-not (Test-Path -LiteralPath $credentialFile)) {
            throw "Integratietests vereisen een account in $credentialFile (Get-Credential | Export-Clixml)."
        }
        $script:cred = Import-Clixml -LiteralPath $credentialFile

        # De 15 testsites van Initialize-CPLab.ps1.
        $script:labSites = @(
            'vervallen-01', 'vervallen-02', 'vervallen-03', 'kritiek-01', 'kritiek-02', 'kritiek-03',
            'waarschuwing-01', 'waarschuwing-02', 'waarschuwing-03', 'waarschuwing-04',
            'ok-01', 'ok-02', 'ok-03', 'ok-04', 'ok-05'
        )
    }

    It 'geeft de 15 labocertificaten, elk met precies de site die bij de naam past' {
        $inventory = @(Get-CPCertificateInventory -ComputerName $web1 -Credential $cred)
        foreach ($site in $labSites) {
            $matching = @($inventory | Where-Object { $_.Subject -eq "CN=$site.certpilot.local" })
            $matching | Should -HaveCount 1 -Because "$site hoort een certificaat te hebben"
            $matching[0].Sites | Should -Be @($site)
        }
    }

    It 'meldt een server die niet bestaat, en verwerkt WEB1 toch' {
        $inventory = @(Get-CPCertificateInventory -ComputerName $web1, 'bestaat-niet.certpilot.local' -Credential $cred `
                -WarningVariable warnings -WarningAction SilentlyContinue)
        "$warnings" | Should -BeLike '*Server bestaat-niet.certpilot.local mislukt*'
        @($inventory | Where-Object ComputerName -eq $web1).Count | Should -BeGreaterOrEqual 15
        @($inventory | Where-Object ComputerName -eq 'bestaat-niet.certpilot.local') | Should -HaveCount 0
    }
}

Describe 'Volledige keten tegen het labo' -Tag 'Integration' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
        $script:web1 = '192.168.56.20'
        $script:cred = Import-Clixml -LiteralPath (Join-Path $env:LOCALAPPDATA 'CertPilot-lab\dc1-credential.xml')

        $script:caProblem = $null
        try {
            $null = Invoke-RestMethod -Uri 'https://localhost:9000/health' -TimeoutSec 5
        }
        catch {
            $script:caProblem = 'de CA op https://localhost:9000 antwoordt niet ({0}). Start Docker Desktop.' -f $_.Exception.Message
        }
    }

    It 'vernieuwt de vervallen en kritieke certificaten, en daarna zijn er geen meer' {
        if ($caProblem) {
            Set-ItResult -Skipped -Because $caProblem
            return
        }
        $before = @(Get-CPCertificateInventory -ComputerName $web1 -Credential $cred | Test-CPCertificateExpiry)
        $todo = @($before | Where-Object Status -in 'Kritiek', 'Vervallen')
        if ($todo.Count -eq 0) {
            Set-ItResult -Skipped -Because 'er is niets kritiek of vervallen. Voer eerst Initialize-CPLab.ps1 -Reset uit op WEB1.'
            return
        }

        # -Provider Acme: ook als Provider = 'Adcs' in de configuratie staat.
        $results = @($todo |
                Invoke-CPCertificateRenewal -Credential $cred -Provider Acme |
                Install-CPCertificate -Credential $cred -RemoveOldCertificate)

        $results | Should -HaveCount $todo.Count
        $results.Result | Should -Not -Contain 'Mislukt'

        $after = @(Get-CPCertificateInventory -ComputerName $web1 -Credential $cred | Test-CPCertificateExpiry)
        @($after | Where-Object Status -in 'Kritiek', 'Vervallen') | Should -HaveCount 0
        foreach ($result in $results) {
            $renewed = @($after | Where-Object { $_.Thumbprint -eq $result.Thumbprint })
            $renewed | Should -HaveCount 1 -Because "$($result.Subject) hoort met het nieuwe certificaat in de inventaris te staan"
            $renewed[0].Issuer | Should -BeLike '*CertPilot-Lab-CA*'
            $renewed[0].Sites.Count | Should -Be 1
        }
    }
}

Describe 'Netwerkscan tegen het labo' -Tag 'Integration' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
        $script:web1 = '192.168.56.20'
        $script:cred = Import-Clixml -LiteralPath (Join-Path $env:LOCALAPPDATA 'CertPilot-lab\dc1-credential.xml')
        $script:labSites = @(
            'vervallen-01', 'vervallen-02', 'vervallen-03', 'kritiek-01', 'kritiek-02', 'kritiek-03',
            'waarschuwing-01', 'waarschuwing-02', 'waarschuwing-03', 'waarschuwing-04',
            'ok-01', 'ok-02', 'ok-03', 'ok-04', 'ok-05'
        )
        $script:inventory = @(Get-CPCertificateInventory -ComputerName $web1 -Credential $cred)
        $script:scan = @(Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer '192.168.56.10' -Credential $cred -Port 443, 3389)
    }

    It 'vindt elke labosite op poort 443, met hetzelfde certificaat als de inventaris' {
        foreach ($site in $labSites) {
            $found = @($scan | Where-Object { $_.ComputerName -eq "$site.certpilot.local" -and $_.Port -eq 443 })
            $found | Should -HaveCount 1 -Because "$site hoort via het netwerk gevonden te worden"
            $found[0].Address | Should -Be $web1
            $expected = @($inventory | Where-Object { $_.Subject -eq "CN=$site.certpilot.local" })
            $found[0].Thumbprint | Should -Be $expected[0].Thumbprint -Because "$site toont via het netwerk het certificaat uit de inventaris"
        }
    }

    It 'toont RDP een keer voor WEB1, met het certificaat uit de inventaris' {
        $rdp = @($inventory | Where-Object { $_.Sites -contains 'RDP' })
        if ($rdp.Count -eq 0) {
            Set-ItResult -Skipped -Because 'Remote Desktop op WEB1 gebruikt geen certificaat uit LocalMachine\My. Voer Initialize-CPLabRdp.ps1 uit.'
            return
        }
        $found = @($scan | Where-Object { $_.Port -eq 3389 -and $_.Address -eq $web1 })
        $found | Should -HaveCount 1
        $found[0].Thumbprint | Should -Be $rdp[0].Thumbprint
    }
}

Describe 'Remote Desktop als target' -Tag 'Integration' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
        $script:web1 = '192.168.56.20'
        $script:cred = Import-Clixml -LiteralPath (Join-Path $env:LOCALAPPDATA 'CertPilot-lab\dc1-credential.xml')
        $script:session = New-PSSession -ComputerName $web1 -Credential $cred
        $script:original = InModuleScope CertPilot -Parameters @{ S = $session } { param($S) Get-CPRdpBinding -Session $S }
        $script:rdpProblem = if (-not $original) { 'Remote Desktop op WEB1 gebruikt geen certificaat uit LocalMachine\My. Voer Initialize-CPLabRdp.ps1 uit.' }
    }

    AfterAll {
        if ($session) {
            Remove-PSSession -Session $session
        }
    }

    # CSP is het geval van een geimporteerde PFX: de sleutel staat in Crypto\RSA\MachineKeys,
    # terwijl .NET er een CNG-object voor geeft (extra 6, stap 3).
    It 'zet RDP om naar een certificaat met een <Soort>-sleutel, controleert het, en zet het terug' -TestCases @(
        @{ Soort = 'CNG'; KeyProvider = 'Microsoft Software Key Storage Provider' }
        @{ Soort = 'CSP'; KeyProvider = 'Microsoft Enhanced RSA and AES Cryptographic Provider' }
    ) {
        if ($rdpProblem) {
            Set-ItResult -Skipped -Because $rdpProblem
            return
        }
        # Zonder leesrecht voor NETWORK SERVICE: dat moet Set-CPRdpBinding zelf geven.
        $test = Invoke-Command -Session $session -ArgumentList $KeyProvider {
            param($keyProvider)
            (New-SelfSignedCertificate -DnsName 'WEB1.certpilot.local' -FriendlyName 'CertPilot-Integratietest' -Provider $keyProvider `
                -CertStoreLocation 'Cert:\LocalMachine\My' -NotAfter (Get-Date).AddDays(30)).Thumbprint
        }
        $moduleParameters = @{ S = $session; Old = $original.Thumbprint; New = $test }
        try {
            $changed = InModuleScope CertPilot -Parameters $moduleParameters {
                param($S, $Old, $New)
                Set-CPRdpBinding -Session $S -OldThumbprint $Old -NewThumbprint $New -Confirm:$false
            }
            $changed.Thumbprint | Should -Be $test

            $mismatch = @(InModuleScope CertPilot -Parameters ($moduleParameters + @{ B = $changed }) {
                    param($S, $Old, $New, $B)
                    Test-CPRemoteTlsCertificate -Session $S -Binding $B -Thumbprint $New
                })
            $mismatch | Should -HaveCount 0

            (Find-CPTlsEndpoint -ComputerName $web1 -Port 3389).Thumbprint | Should -Be $test
        }
        finally {
            $null = InModuleScope CertPilot -Parameters $moduleParameters {
                param($S, $Old, $New)
                Set-CPRdpBinding -Session $S -OldThumbprint $New -NewThumbprint $Old -Confirm:$false
            }
            Invoke-Command -Session $session -ArgumentList $test { param($thumbprint) Remove-Item -LiteralPath "Cert:\LocalMachine\My\$thumbprint" -DeleteKey }
        }

        $now = InModuleScope CertPilot -Parameters @{ S = $session } { param($S) Get-CPRdpBinding -Session $S }
        $now.Thumbprint | Should -Be $original.Thumbprint
    }
}

Describe 'AD CS als provider' -Tag 'Integration' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
        $script:cred = Import-Clixml -LiteralPath (Join-Path $env:LOCALAPPDATA 'CertPilot-lab\dc1-credential.xml')
        $script:adcs = @{ CA = 'DC1.certpilot.local\CertPilot-Lab-AD-CA'; Server = '192.168.56.10'; C = $cred }

        $script:adcsProblem = $null
        try {
            $ping = Invoke-Command -ComputerName $adcs.Server -Credential $cred -ErrorAction Stop { $null = & certutil.exe -ping 2>&1; $LASTEXITCODE }
            if ($ping -ne 0) {
                $script:adcsProblem = 'de CA op DC1 antwoordt niet op certutil -ping. Voer Initialize-CPLabAdcs.ps1 uit op DC1.'
            }
        }
        catch {
            $script:adcsProblem = 'DC1 is niet bereikbaar ({0}).' -f $_.Exception.Message
        }
    }

    It 'geeft een certificaat met twee namen, met de sleutel en de root in het PFX' {
        if ($adcsProblem) {
            Set-ItResult -Skipped -Because $adcsProblem
            return
        }
        $issued = InModuleScope CertPilot -Parameters $adcs {
            param($CA, $Server, $C)
            Request-CPAdcsCertificate -DnsName 'integratietest.certpilot.local', 'www-integratietest.certpilot.local' `
                -CertificationAuthority $CA -Server $Server -Credential $C -Confirm:$false
        }
        try {
            $issued.Provider | Should -Be 'Adcs'
            $issued.Subject | Should -Be 'CN=integratietest.certpilot.local'
            $issued.NotAfter | Should -BeGreaterThan (Get-Date).AddDays(700)

            $plain = [System.Net.NetworkCredential]::new('', $issued.PfxPassword).Password
            $pfx = [System.Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
            $pfx.Import($issued.PfxPath, $plain, [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet)
            $leaf = @($pfx | Where-Object HasPrivateKey)
            $leaf | Should -HaveCount 1
            $leaf[0].Thumbprint | Should -Be $issued.Thumbprint
            $leaf[0].Issuer | Should -BeLike 'CN=CertPilot-Lab-AD-CA*'
            ($leaf[0].Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.17' }).Format($false) |
                Should -BeLike '*integratietest.certpilot.local*www-integratietest.certpilot.local*'
            @($pfx | Where-Object { -not $_.HasPrivateKey -and $_.Subject -like 'CN=CertPilot-Lab-AD-CA*' }) | Should -HaveCount 1
        }
        finally {
            if ($issued -and $issued.PfxPath) {
                Remove-Item -LiteralPath (Split-Path -Path $issued.PfxPath -Parent) -Recurse -Force
            }
        }
    }

    It 'geeft een korte fout met de reden bij een sjabloon dat niet bestaat' {
        if ($adcsProblem) {
            Set-ItResult -Skipped -Because $adcsProblem
            return
        }
        $failure = {
            InModuleScope CertPilot -Parameters $adcs {
                param($CA, $Server, $C)
                Request-CPAdcsCertificate -DnsName 'integratietest-fout.certpilot.local' -Template 'BestaatNiet' `
                    -CertificationAuthority $CA -Server $Server -Credential $C -Confirm:$false
            }
        } | Should -Throw -PassThru -ExpectedMessage '*certreq gaf geen certificaat (aanvraag *): *BestaatNiet.*CERTSRV_E_UNSUPPORTED_CERT_TYPE*'
        $failure.Exception.Message | Should -Not -BeLike '*Certificate Request Processor*'
        $failure.Exception.Message | Should -Not -BeLike '*RequestId*'
    }
}

Describe 'Dashboard met de gegevens uit het labo' -Tag 'Integration' {
    BeforeAll {
        Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force
        $script:cred = Import-Clixml -LiteralPath (Join-Path $env:LOCALAPPDATA 'CertPilot-lab\dc1-credential.xml')
    }

    It 'toont elk certificaat uit de inventaris, met de scan, en laadt niets van buiten' {
        $status = @(Get-CPCertificateInventory -ComputerName '192.168.56.20' -Credential $cred | Test-CPCertificateExpiry)
        $scan = @(Find-CPTlsEndpoint -ZoneName 'certpilot.local' -DnsServer '192.168.56.10' -Credential $cred)
        $file = $status | Export-CPDashboard -Path (Join-Path $TestDrive 'dashboard') -Scan $scan
        $html = Get-Content -LiteralPath $file.FullName -Raw

        foreach ($item in $status) {
            $html | Should -Match ([regex]::Escape($item.Subject))
        }
        $tiles = [regex]::Matches($html, '<div class="tile status-\w+" data-status="\w+"><div class="count">(\d+)</div>') |
            ForEach-Object { [int]$_.Groups[1].Value }
        ($tiles | Measure-Object -Sum).Sum | Should -Be $status.Count
        $html | Should -Match 'id="scan"'
        $html | Should -Not -Match '(src|href)\s*=\s*"(https?:)?//'
    }
}
