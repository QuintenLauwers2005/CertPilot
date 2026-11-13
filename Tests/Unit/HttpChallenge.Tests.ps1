BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Add-CPHttpChallenge.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Remove-CPHttpChallenge.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Wait-CPHttpChallenge.ps1"

    # Lege versie van de cmdlet uit IISAdministration; de tests vervangen ze met Mock.
    function Get-IISSite { }

    # Een site zoals Get-IISSite ze geeft: bindings, en de fysieke map via Applications['/'].
    function New-FakeSite {
        param([string]$Name, [string]$Path, [string[]]$Binding)
        $bindings = foreach ($item in $Binding) {
            $protocol, $information = $item -split ' ', 2
            [PSCustomObject]@{ Protocol = $protocol; BindingInformation = $information }
        }
        [PSCustomObject]@{
            Name         = $Name
            Bindings     = @($bindings)
            Applications = @{ '/' = [PSCustomObject]@{ VirtualDirectories = @{ '/' = [PSCustomObject]@{ PhysicalPath = $Path } } } }
        }
    }

    $script:challenge = @{
        ComputerName = '192.168.56.20'
        DnsName      = 'kritiek-01.certpilot.local'
        Token        = 'Tok3n_abc-XYZ'
    }
    $script:value = 'Tok3n_abc-XYZ.sleutelvingerafdruk'
}

Describe 'Add-CPHttpChallenge' {
    BeforeEach {
        $script:siteRoot = Join-Path $TestDrive ('site-' + [guid]::NewGuid())
        $script:otherRoot = Join-Path $TestDrive ('ander-' + [guid]::NewGuid())
        $null = New-Item -Path $siteRoot, $otherRoot -ItemType Directory

        Mock Write-CPLog { }
        Mock Import-Module { }
        Mock Invoke-Command { & $ScriptBlock @ArgumentList }
        Mock Get-IISSite {
            New-FakeSite -Name 'ok-01' -Path $otherRoot -Binding 'https *:443:ok-01.certpilot.local', 'http *:80:ok-01.certpilot.local'
            New-FakeSite -Name 'kritiek-01' -Path $siteRoot -Binding 'https *:443:kritiek-01.certpilot.local', 'http *:80:kritiek-01.certpilot.local'
        }
    }

    It 'zet het bestand met de waarde in de map van de juiste site' {
        Add-CPHttpChallenge @challenge -Value $value
        $file = Join-Path $siteRoot '.well-known\acme-challenge\Tok3n_abc-XYZ'
        $file | Should -Exist
        Test-Path (Join-Path $otherRoot '.well-known') | Should -BeFalse
    }

    It 'schrijft de waarde exact: zonder BOM en zonder regeleinde' {
        Add-CPHttpChallenge @challenge -Value $value
        $bytes = [System.IO.File]::ReadAllBytes((Join-Path $siteRoot '.well-known\acme-challenge\Tok3n_abc-XYZ'))
        [System.Text.Encoding]::ASCII.GetString($bytes) | Should -BeExactly $value
    }

    It 'zet een web.config met een mimeMap voor bestanden zonder extensie' {
        Add-CPHttpChallenge @challenge -Value $value
        $config = Get-Content (Join-Path $siteRoot '.well-known\acme-challenge\web.config') -Raw
        $config | Should -Match '<remove fileExtension="\." />'
        $config | Should -Match '<mimeMap fileExtension="\." mimeType="text/plain" />'
        $config | Should -Match 'CertPilot: voor HTTP-01'
        ([xml]$config).configuration | Should -Not -BeNullOrEmpty
    }

    It 'laat een bestaande web.config ongemoeid' {
        $folder = New-Item -Path (Join-Path $siteRoot '.well-known\acme-challenge') -ItemType Directory -Force
        Set-Content -Path (Join-Path $folder 'web.config') -Value '<configuration />'
        Add-CPHttpChallenge @challenge -Value $value
        Get-Content (Join-Path $folder 'web.config') -Raw | Should -Match '^<configuration />'
    }

    It 'vindt de site ook met een binding op een vast IP-adres, ongeacht hoofdletters' {
        Mock Get-IISSite { New-FakeSite -Name 'kritiek-01' -Path $siteRoot -Binding 'http 192.168.56.20:80:Kritiek-01.CertPilot.local' }
        Add-CPHttpChallenge @challenge -Value $value
        Join-Path $siteRoot '.well-known\acme-challenge\Tok3n_abc-XYZ' | Should -Exist
    }

    It 'geeft een duidelijke fout als geen site een http-binding op poort 80 heeft voor de naam' {
        Mock Get-IISSite {
            New-FakeSite -Name 'kritiek-01' -Path $siteRoot -Binding 'https *:443:kritiek-01.certpilot.local', 'http *:8080:kritiek-01.certpilot.local'
            New-FakeSite -Name 'Default Web Site' -Path $otherRoot -Binding 'http *:80:'
        }
        { Add-CPHttpChallenge @challenge -Value $value } |
            Should -Throw '*kritiek-01.certpilot.local*192.168.56.20*geen site met een http-binding op poort 80*'
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
    }

    It 'neemt een andere naam die op dezelfde eindigt niet voor de juiste' {
        Mock Get-IISSite { New-FakeSite -Name 'x' -Path $otherRoot -Binding 'http *:80:nietkritiek-01.certpilot.local.evil' }
        { Add-CPHttpChallenge @challenge -Value $value } | Should -Throw '*geen site*'
    }

    It 'weigert een token met tekens buiten base64url, zoals <Token>' -ForEach @(
        @{ Token = '..\..\web.config' }
        @{ Token = 'a/b' }
        @{ Token = 'a b' }
    ) {
        { Add-CPHttpChallenge -ComputerName '192.168.56.20' -DnsName 'kritiek-01.certpilot.local' -Token $Token -Value $value } |
            Should -Throw
        Should -Invoke Invoke-Command -Times 0
    }

    It 'stuurt naam, token en waarde mee als argumenten, met een account als dat er is' {
        Mock Invoke-Command { 'kritiek-01' }
        $credential = [pscredential]::new('CERTPILOT\Administrator', (ConvertTo-SecureString 'x' -AsPlainText -Force))
        Add-CPHttpChallenge @challenge -Value $value -Credential $credential
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq '192.168.56.20' -and $Credential.UserName -eq 'CERTPILOT\Administrator' -and
            $ArgumentList[0] -eq 'kritiek-01.certpilot.local' -and $ArgumentList[1] -eq 'Tok3n_abc-XYZ' -and $ArgumentList[2] -eq $value
        }
    }

    It 'schrijft de site in het log, maar nooit de waarde' {
        Add-CPHttpChallenge @challenge -Value $value
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Info' -and $Message -like '*kritiek-01.certpilot.local*site kritiek-01' }
        Should -Invoke Write-CPLog -Times 0 -ParameterFilter { $Message -like '*sleutelvingerafdruk*' }
    }

    It 'doet niets met -WhatIf' {
        Add-CPHttpChallenge @challenge -Value $value -WhatIf
        Should -Invoke Invoke-Command -Times 0
        Test-Path (Join-Path $siteRoot '.well-known') | Should -BeFalse
    }
}

Describe 'Remove-CPHttpChallenge' {
    BeforeEach {
        $script:siteRoot = Join-Path $TestDrive ('site-' + [guid]::NewGuid())
        $null = New-Item -Path $siteRoot -ItemType Directory

        Mock Write-CPLog { }
        Mock Write-Warning { }
        Mock Import-Module { }
        Mock Invoke-Command { & $ScriptBlock @ArgumentList }
        Mock Get-IISSite { New-FakeSite -Name 'kritiek-01' -Path $siteRoot -Binding 'http *:80:kritiek-01.certpilot.local' }

        # Wat Add-CPHttpChallenge achterlaat.
        Add-CPHttpChallenge @challenge -Value $value
        $script:folder = Join-Path $siteRoot '.well-known\acme-challenge'
    }

    It 'verwijdert het bestand, en de mappen als er niets anders in staat' {
        Remove-CPHttpChallenge @challenge
        Join-Path $siteRoot '.well-known' | Should -Not -Exist
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Info' -and $Message -like '*verwijderd, met de map' }
    }

    It 'laat de mappen staan als er nog een andere challenge in staat' {
        Set-Content -Path (Join-Path $folder 'AnderToken') -Value 'x'
        Remove-CPHttpChallenge @challenge
        Join-Path $folder 'Tok3n_abc-XYZ' | Should -Not -Exist
        Join-Path $folder 'AnderToken' | Should -Exist
        Join-Path $folder 'web.config' | Should -Exist
    }

    It 'laat een web.config die niet van CertPilot is staan' {
        Set-Content -Path (Join-Path $folder 'web.config') -Value '<configuration />'
        Remove-CPHttpChallenge @challenge
        Join-Path $folder 'Tok3n_abc-XYZ' | Should -Not -Exist
        Join-Path $folder 'web.config' | Should -Exist
    }

    It 'laat .well-known staan als daar nog iets anders in zit' {
        Set-Content -Path (Join-Path $siteRoot '.well-known\security.txt') -Value 'Contact: x'
        Remove-CPHttpChallenge @challenge
        Join-Path $siteRoot '.well-known\acme-challenge' | Should -Not -Exist
        Join-Path $siteRoot '.well-known\security.txt' | Should -Exist
    }

    It 'vindt het in orde als het bestand er niet meer is' {
        Remove-CPHttpChallenge @challenge
        Remove-CPHttpChallenge @challenge
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like '*bestand bestond niet meer' }
        Should -Invoke Write-Warning -Times 0
    }

    It 'vindt het in orde als de site er niet meer is' {
        Mock Get-IISSite { }
        { Remove-CPHttpChallenge @challenge } | Should -Not -Throw
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like '*geen site gevonden*' }
    }

    It 'gooit geen fout als de webserver onbereikbaar is, maar waarschuwt' {
        Mock Invoke-Command { throw 'Access is denied.' }
        { Remove-CPHttpChallenge @challenge } | Should -Not -Throw
        Should -Invoke Write-Warning -Times 1 -Exactly -ParameterFilter { $Message -like '*Access is denied. Verwijder .well-known\acme-challenge\Tok3n_abc-XYZ met de hand.' }
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Warning' }
    }

    It 'weigert een token met tekens buiten base64url' {
        { Remove-CPHttpChallenge -ComputerName '192.168.56.20' -DnsName 'kritiek-01.certpilot.local' -Token '..\web.config' } | Should -Throw
    }

    It 'doet niets met -WhatIf' {
        Remove-CPHttpChallenge @challenge -WhatIf
        Join-Path $folder 'Tok3n_abc-XYZ' | Should -Exist
    }
}

Describe 'Wait-CPHttpChallenge' {
    BeforeEach {
        Mock Start-Sleep { }
        $script:waitParameters = @{ DnsName = 'kritiek-01.certpilot.local'; Token = 'Tok3n_abc-XYZ'; Value = $value }
    }

    It 'stopt meteen als het bestand er bij de eerste poging is' {
        Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = $value } }
        { Wait-CPHttpChallenge @waitParameters } | Should -Not -Throw
        Should -Invoke Invoke-WebRequest -Times 1 -Exactly -ParameterFilter {
            $Uri -eq 'http://kritiek-01.certpilot.local/.well-known/acme-challenge/Tok3n_abc-XYZ' -and $NoProxy
        }
        Should -Invoke Start-Sleep -Times 0
    }

    It 'probeert opnieuw na een 404, tot het bestand verschijnt' {
        $script:calls = 0
        Mock Invoke-WebRequest {
            $script:calls++
            if ($script:calls -lt 3) { throw 'Response status code does not indicate success: 404 (Not Found).' }
            [PSCustomObject]@{ StatusCode = 200; Content = $value }
        }
        Wait-CPHttpChallenge @waitParameters -RetryIntervalSeconds 2
        Should -Invoke Invoke-WebRequest -Times 3 -Exactly
        Should -Invoke Start-Sleep -Times 2 -Exactly -ParameterFilter { $Seconds -eq 2 }
    }

    It 'aanvaardt de inhoud ook als bytes' {
        Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = [System.Text.Encoding]::UTF8.GetBytes($value) } }
        { Wait-CPHttpChallenge @waitParameters } | Should -Not -Throw
    }

    It 'wacht ook bij een andere inhoud, en noemt die inhoud niet in de fout' {
        Mock Invoke-WebRequest { [PSCustomObject]@{ StatusCode = 200; Content = 'geheime-andere-waarde' } }
        $caught = $null
        try { Wait-CPHttpChallenge @waitParameters -RetryCount 3 } catch { $caught = $_ }
        $caught.Exception.Message | Should -BeLike '*andere inhoud*'
        $caught.Exception.Message | Should -Not -BeLike '*geheime-andere-waarde*'
        Should -Invoke Invoke-WebRequest -Times 3 -Exactly
    }

    It 'geeft na de laatste poging een TimeoutException met de URL en het laatste probleem' {
        Mock Invoke-WebRequest { throw 'No such host is known.' }
        $caught = $null
        try { Wait-CPHttpChallenge @waitParameters -RetryCount 2 } catch { $caught = $_ }
        $caught.Exception | Should -BeOfType [System.TimeoutException]
        $caught.Exception.Message | Should -BeLike 'http://kritiek-01.certpilot.local/.well-known/acme-challenge/Tok3n_abc-XYZ*2 poging(en)*No such host is known.'
        Should -Invoke Start-Sleep -Times 1 -Exactly
    }

    It 'weigert een token met tekens buiten base64url' {
        { Wait-CPHttpChallenge -DnsName 'kritiek-01.certpilot.local' -Token '../x' -Value $value } | Should -Throw
    }
}
