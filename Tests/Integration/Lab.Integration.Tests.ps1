<#
    Integratietests: CertPilot tegen het labo (DC1, WEB1 en de step-ca op de beheer-pc).

    Ze draaien niet in CI, want GitHub kan het labo niet bereiken. Lokaal:

        Invoke-Pester -Path .\Tests\Integration -Output Detailed

    Vereist:
      - WEB1 (192.168.56.20) en DC1 (192.168.56.10) draaien;
      - het account in %LOCALAPPDATA%\CertPilot-lab\dc1-credential.xml (Export-Clixml);
      - voor de volledige keten: de container certpilot-ca draait, en het labo is net
        teruggezet met Initialize-CPLab.ps1 -Reset.

    Let op: de test van de volledige keten verandert het labo echt.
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

        $results = @($todo |
                Invoke-CPCertificateRenewal -Credential $cred |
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
