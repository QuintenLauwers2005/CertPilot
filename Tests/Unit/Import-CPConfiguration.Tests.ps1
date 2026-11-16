BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Import-CPConfiguration.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\ConvertFrom-CPSubnet.ps1"

    # Schrijft een configuratiebestand in TestDrive:. Elke sleutel kan je weglaten
    # of vervangen, zodat elke test alleen toont wat ze verandert.
    function New-ConfigFile {
        param(
            [hashtable]$Values = @{},
            [string[]]$Without = @(),
            [string]$Name = 'CertPilot.psd1'
        )
        $settings = [ordered]@{
            Servers      = "@('192.168.56.20', 'WEB2')"
            CriticalDays = '7'
            WarningDays  = '30'
            LogPath      = "'..\logs'"
            ReportPath   = "'C:\CertPilot\reports'"
        }
        foreach ($key in $Values.Keys) { $settings[$key] = $Values[$key] }
        foreach ($key in $Without) { $settings.Remove($key) }

        $lines = @('@{') + @($settings.Keys | ForEach-Object { '    {0} = {1}' -f $_, $settings[$_] }) + @('}')
        $path = Join-Path -Path 'TestDrive:\config' -ChildPath $Name
        New-Item -Path (Split-Path $path) -ItemType Directory -Force | Out-Null
        Set-Content -Path $path -Value $lines
        $path
    }
}

Describe 'Import-CPConfiguration' {
    Context 'een geldig bestand' {
        BeforeAll {
            $script:config = Import-CPConfiguration -Path (New-ConfigFile)
        }

        It 'geeft de servers en drempels terug' {
            $config.Servers | Should -Be @('192.168.56.20', 'WEB2')
            $config.CriticalDays | Should -Be 7
            $config.WarningDays | Should -Be 30
        }

        It 'heeft het type CertPilot.Configuration' {
            $config.PSObject.TypeNames[0] | Should -Be 'CertPilot.Configuration'
        }

        It 'maakt een relatief pad volledig, tegenover de map van het bestand' {
            $expected = Join-Path -Path (Get-PSDrive TestDrive).Root -ChildPath 'logs'
            $config.LogPath | Should -Be ([System.IO.Path]::GetFullPath($expected))
        }

        It 'laat een volledig pad ongemoeid' {
            $config.ReportPath | Should -Be 'C:\CertPilot\reports'
        }

        It 'zet een enkele server om naar een lijst' {
            $single = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Servers = "'WEB1'" })
            , $single.Servers | Should -BeOfType [string[]]
            $single.Servers | Should -Be @('WEB1')
        }
    }

    It 'leest het voorbeeldbestand van het project zonder fouten' {
        $example = "$PSScriptRoot\..\..\CertPilot\Config\CertPilot.example.psd1"
        $config = Import-CPConfiguration -Path $example -WarningVariable warnings
        $config.CriticalDays | Should -BeLessThan $config.WarningDays
        $warnings | Should -HaveCount 0
    }

    Context 'een ontbrekende sleutel' {
        It 'meldt <Key> ontbreekt in de configuratie' -TestCases @(
            @{ Key = 'Servers' }
            @{ Key = 'CriticalDays' }
            @{ Key = 'WarningDays' }
            @{ Key = 'LogPath' }
            @{ Key = 'ReportPath' }
        ) {
            $path = New-ConfigFile -Without $Key
            { Import-CPConfiguration -Path $path } | Should -Throw -ExpectedMessage "*$Key ontbreekt in de configuratie*"
        }

        It 'meldt alle problemen samen' {
            $path = New-ConfigFile -Without 'CriticalDays', 'LogPath'
            $thrown = { Import-CPConfiguration -Path $path } | Should -Throw -PassThru
            $thrown.Exception.Message | Should -BeLike '*CriticalDays ontbreekt*'
            $thrown.Exception.Message | Should -BeLike '*LogPath ontbreekt*'
        }
    }

    Context 'ongeldige waarden' {
        It 'weigert <Omschrijving>' -TestCases @(
            @{ Omschrijving = 'een drempel als tekst'; Values = @{ CriticalDays = "'7'" }; Message = '*CriticalDays moet een geheel getal zijn*' }
            @{ Omschrijving = 'een drempel met komma'; Values = @{ WarningDays = '30.5' }; Message = '*WarningDays moet een geheel getal zijn*' }
            @{ Omschrijving = 'een drempel van 0'; Values = @{ CriticalDays = '0' }; Message = '*CriticalDays moet tussen 1 en 3650*' }
            @{ Omschrijving = 'omgekeerde drempels'; Values = @{ CriticalDays = '30'; WarningDays = '7' }; Message = '*CriticalDays (30) moet kleiner zijn dan WarningDays (7)*' }
            @{ Omschrijving = 'gelijke drempels'; Values = @{ CriticalDays = '30'; WarningDays = '30' }; Message = '*moet kleiner zijn dan*' }
            @{ Omschrijving = 'een lege serverlijst'; Values = @{ Servers = '@()' }; Message = '*Servers bevat geen enkele server*' }
            @{ Omschrijving = 'een lege servernaam'; Values = @{ Servers = "@('WEB1', '')" }; Message = '*Servers mag alleen*' }
            @{ Omschrijving = 'een leeg pad'; Values = @{ ReportPath = "''" }; Message = '*ReportPath moet een niet-leeg pad zijn*' }
        ) {
            $path = New-ConfigFile -Values $Values
            { Import-CPConfiguration -Path $path } | Should -Throw -ExpectedMessage $Message
        }

        It 'waarschuwt voor een onbekende sleutel, zoals een tikfout' {
            $path = New-ConfigFile -Values @{ WarningDay = '30' }
            $null = Import-CPConfiguration -Path $path -WarningVariable warnings -WarningAction SilentlyContinue
            "$warnings" | Should -BeLike '*Onbekende sleutel WarningDay*'
        }
    }

    Context 'het optionele blok Acme' {
        It 'is niet verplicht' {
            (Import-CPConfiguration -Path (New-ConfigFile)).Acme | Should -BeNullOrEmpty
        }

        It 'geeft DirectoryUrl, DnsZone en DnsServer terug' {
            $acme = "@{ DirectoryUrl = 'https://localhost:9000/acme/acme/directory'; DnsZone = 'certpilot.local'; DnsServer = '192.168.56.10' }"
            $config = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Acme = $acme })
            $config.Acme.DirectoryUrl | Should -Be 'https://localhost:9000/acme/acme/directory'
            $config.Acme.DnsZone | Should -Be 'certpilot.local'
            $config.Acme.DnsServer | Should -Be '192.168.56.10'
            $config.Acme.Challenge | Should -Be 'Dns01'
        }

        It 'aanvaardt Http01 zonder DnsZone en DnsServer' {
            $config = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Acme = "@{ DirectoryUrl = 'https://ca/dir'; Challenge = 'Http01' }" })
            $config.Acme.Challenge | Should -Be 'Http01'
            $config.Acme.DnsZone | Should -BeNullOrEmpty
        }

        It 'aanvaardt Dns01 als expliciete keuze' {
            $acme = "@{ DirectoryUrl = 'https://ca/dir'; Challenge = 'Dns01'; DnsZone = 'certpilot.local'; DnsServer = 'dc1' }"
            (Import-CPConfiguration -Path (New-ConfigFile -Values @{ Acme = $acme })).Acme.Challenge | Should -Be 'Dns01'
        }

        It 'weigert <Omschrijving>' -TestCases @(
            @{ Omschrijving = 'een onbekende challenge'; Acme = "@{ DirectoryUrl = 'https://ca/dir'; Challenge = 'TlsAlpn01' }"; Message = '*Acme.Challenge moet Dns01 of Http01 zijn, maar is "TlsAlpn01"*' }
            @{ Omschrijving = 'Dns01 zonder DnsZone'; Acme = "@{ DirectoryUrl = 'https://ca/dir'; Challenge = 'Dns01'; DnsServer = 'dc1' }"; Message = '*Acme.DnsZone ontbreekt in de configuratie*' }
            @{ Omschrijving = 'Http01 met een lege DnsServer'; Acme = "@{ DirectoryUrl = 'https://ca/dir'; Challenge = 'Http01'; DnsServer = '' }"; Message = '*Acme.DnsServer moet een niet-lege tekst zijn*' }
            @{ Omschrijving = 'Http01 zonder DirectoryUrl'; Acme = "@{ Challenge = 'Http01' }"; Message = '*Acme.DirectoryUrl ontbreekt in de configuratie*' }
            @{ Omschrijving = 'een ontbrekende DnsServer'; Acme = "@{ DirectoryUrl = 'https://ca/dir'; DnsZone = 'certpilot.local' }"; Message = '*Acme.DnsServer ontbreekt in de configuratie*' }
            @{ Omschrijving = 'een lege DnsZone'; Acme = "@{ DirectoryUrl = 'https://ca/dir'; DnsZone = ''; DnsServer = 'dc1' }"; Message = '*Acme.DnsZone moet een niet-lege tekst zijn*' }
            @{ Omschrijving = 'een adres zonder https'; Acme = "@{ DirectoryUrl = 'http://ca/dir'; DnsZone = 'certpilot.local'; DnsServer = 'dc1' }"; Message = '*Acme.DirectoryUrl moet met https:// beginnen*' }
            @{ Omschrijving = 'een tekst in plaats van een blok'; Acme = "'https://ca/dir'"; Message = '*Acme moet een blok*' }
        ) {
            $path = New-ConfigFile -Values @{ Acme = $Acme }
            { Import-CPConfiguration -Path $path } | Should -Throw -ExpectedMessage $Message
        }

        It 'waarschuwt voor een onbekende sleutel in het blok' {
            $acme = "@{ DirectoryUrl = 'https://ca/dir'; DnsZone = 'certpilot.local'; DnsServer = 'dc1'; DnsSrever = 'x' }"
            $null = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Acme = $acme }) -WarningVariable warnings -WarningAction SilentlyContinue
            "$warnings" | Should -BeLike '*Onbekende sleutel Acme.DnsSrever*'
        }
    }

    Context 'het optionele blok Notification' {
        It 'is niet verplicht' {
            (Import-CPConfiguration -Path (New-ConfigFile)).Notification | Should -BeNullOrEmpty
        }

        It 'vult omgevingsvariabelen in en gebruikt OnChange als standaard' {
            $config = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Notification = "@{ TeamsWebhookFile = '%TEMP%\webhook.txt' }" })
            $config.Notification.TeamsWebhookFile | Should -Be ([System.IO.Path]::GetFullPath((Join-Path $env:TEMP 'webhook.txt')))
            $config.Notification.When | Should -Be 'OnChange'
        }

        It 'maakt een relatief pad volledig, tegenover de map van het bestand' {
            $config = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Notification = "@{ TeamsWebhookFile = '..\geheim\webhook.txt'; When = 'Always' }" })
            $expected = [System.IO.Path]::GetFullPath((Join-Path (Get-PSDrive TestDrive).Root 'geheim\webhook.txt'))
            $config.Notification.TeamsWebhookFile | Should -Be $expected
            $config.Notification.When | Should -Be 'Always'
        }

        It 'weigert <Omschrijving>' -TestCases @(
            @{ Omschrijving = 'een ontbrekend TeamsWebhookFile'; Notification = "@{ When = 'Always' }"; Message = '*Notification.TeamsWebhookFile ontbreekt*' }
            @{ Omschrijving = 'een leeg TeamsWebhookFile'; Notification = "@{ TeamsWebhookFile = '' }"; Message = '*Notification.TeamsWebhookFile moet een niet-leeg pad zijn*' }
            @{ Omschrijving = 'een onbekende waarde bij When'; Notification = "@{ TeamsWebhookFile = 'x.txt'; When = 'Soms' }"; Message = '*Notification.When moet Always, OnChange, OnFailure zijn, maar is "Soms"*' }
            @{ Omschrijving = 'een tekst in plaats van een blok'; Notification = "'https://teams'"; Message = '*Notification moet een blok*' }
        ) {
            $path = New-ConfigFile -Values @{ Notification = $Notification }
            { Import-CPConfiguration -Path $path } | Should -Throw -ExpectedMessage $Message
        }
    }

    Context 'het optionele blok Discovery' {
        It 'is niet verplicht' {
            (Import-CPConfiguration -Path (New-ConfigFile)).Discovery | Should -BeNullOrEmpty
        }

        It 'geeft de zone terug, met poort 443 als standaard' {
            $config = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Discovery = "@{ ZoneName = 'certpilot.local'; DnsServer = '192.168.56.10' }" })
            $config.Discovery.ZoneName | Should -Be 'certpilot.local'
            $config.Discovery.DnsServer | Should -Be '192.168.56.10'
            $config.Discovery.Subnet | Should -BeNullOrEmpty
            $config.Discovery.Port | Should -Be @(443)
        }

        It 'aanvaardt alleen bereiken, met eigen poorten' {
            $config = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Discovery = "@{ Subnet = @('192.168.56.0/24', '10.0.0.0/24'); Port = @(443, 3389) }" })
            $config.Discovery.ZoneName | Should -BeNullOrEmpty
            $config.Discovery.Subnet | Should -Be @('192.168.56.0/24', '10.0.0.0/24')
            $config.Discovery.Port | Should -Be @(443, 3389)
        }

        It 'weigert <Omschrijving>' -TestCases @(
            @{ Omschrijving = 'een zone zonder DNS-server'; Discovery = "@{ ZoneName = 'certpilot.local' }"; Message = '*Discovery.ZoneName en Discovery.DnsServer horen samen*' }
            @{ Omschrijving = 'een lege DNS-server'; Discovery = "@{ ZoneName = 'certpilot.local'; DnsServer = '' }"; Message = '*Discovery.DnsServer moet een niet-lege tekst zijn*' }
            @{ Omschrijving = 'een blok zonder bron'; Discovery = '@{ Port = 443 }'; Message = '*Discovery heeft ZoneName en DnsServer nodig, of Subnet*' }
            @{ Omschrijving = 'een te groot bereik'; Discovery = "@{ Subnet = '10.0.0.0/8' }"; Message = '*Discovery.Subnet: Het bereik 10.0.0.0/8 is te groot*' }
            @{ Omschrijving = 'een ongeldig bereik'; Discovery = "@{ Subnet = 'web1' }"; Message = '*Discovery.Subnet: Ongeldig bereik "web1"*' }
            @{ Omschrijving = 'een poort buiten het bereik'; Discovery = "@{ Subnet = '10.0.0.0/24'; Port = 70000 }"; Message = '*Discovery.Port moet*' }
            @{ Omschrijving = 'een poort als tekst'; Discovery = "@{ Subnet = '10.0.0.0/24'; Port = 'https' }"; Message = '*Discovery.Port moet*' }
            @{ Omschrijving = 'een tekst in plaats van een blok'; Discovery = "'certpilot.local'"; Message = '*Discovery moet een blok*' }
        ) {
            $path = New-ConfigFile -Values @{ Discovery = $Discovery }
            { Import-CPConfiguration -Path $path } | Should -Throw -ExpectedMessage $Message
        }

        It 'waarschuwt voor een onbekende sleutel in het blok' {
            $path = New-ConfigFile -Values @{ Discovery = "@{ Subnet = '10.0.0.0/24'; Poort = 443 }" }
            $null = Import-CPConfiguration -Path $path -WarningVariable warnings -WarningAction SilentlyContinue
            "$warnings" | Should -BeLike '*Onbekende sleutel Discovery.Poort*'
        }
    }

    Context 'Provider en het optionele blok Adcs' {
        It 'is niet verplicht: dan is de provider Acme' {
            $config = Import-CPConfiguration -Path (New-ConfigFile)
            $config.Provider | Should -Be 'Acme'
            $config.Adcs | Should -BeNullOrEmpty
        }

        It 'vult het sjabloon WebServer en de server uit de CA aan' {
            $config = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Provider = "'Adcs'"; Adcs = "@{ CertificationAuthority = 'DC1.certpilot.local\Lab-CA' }" })
            $config.Provider | Should -Be 'Adcs'
            $config.Adcs.CertificationAuthority | Should -Be 'DC1.certpilot.local\Lab-CA'
            $config.Adcs.Template | Should -Be 'WebServer'
            $config.Adcs.Server | Should -Be 'DC1.certpilot.local'
        }

        It 'neemt Template en Server over als ze er staan' {
            $config = Import-CPConfiguration -Path (New-ConfigFile -Values @{ Adcs = "@{ CertificationAuthority = 'DC1\Lab-CA'; Template = 'CertPilotWeb'; Server = '192.168.56.10' }" })
            $config.Adcs.Template | Should -Be 'CertPilotWeb'
            $config.Adcs.Server | Should -Be '192.168.56.10'
        }

        It 'weigert <Omschrijving>' -TestCases @(
            @{ Omschrijving = 'een onbekende provider'; Values = @{ Provider = "'Vault'" }; Message = '*Provider moet Acme of Adcs zijn, maar is "Vault"*' }
            @{ Omschrijving = 'Adcs zonder blok Adcs'; Values = @{ Provider = "'Adcs'" }; Message = '*Provider Adcs heeft een blok Adcs nodig*' }
            @{ Omschrijving = 'Acme zonder blok Acme'; Values = @{ Provider = "'Acme'" }; Message = '*Provider Acme heeft een blok Acme nodig*' }
            @{ Omschrijving = 'een blok zonder CA'; Values = @{ Adcs = "@{ Template = 'WebServer' }" }; Message = '*Adcs.CertificationAuthority ontbreekt*' }
            @{ Omschrijving = 'een CA zonder server'; Values = @{ Adcs = "@{ CertificationAuthority = 'Lab-CA' }" }; Message = '*Adcs.CertificationAuthority moet <server>\<naam van de CA> zijn*' }
            @{ Omschrijving = 'een leeg sjabloon'; Values = @{ Adcs = "@{ CertificationAuthority = 'DC1\Lab-CA'; Template = '' }" }; Message = '*Adcs.Template moet een niet-lege tekst zijn*' }
            @{ Omschrijving = 'een tekst in plaats van een blok'; Values = @{ Adcs = "'DC1\Lab-CA'" }; Message = '*Adcs moet een blok*' }
        ) {
            $path = New-ConfigFile -Values $Values
            { Import-CPConfiguration -Path $path } | Should -Throw -ExpectedMessage $Message
        }

        It 'waarschuwt voor een onbekende sleutel in het blok' {
            $path = New-ConfigFile -Values @{ Adcs = "@{ CertificationAuthority = 'DC1\Lab-CA'; Sjabloon = 'WebServer' }" }
            $null = Import-CPConfiguration -Path $path -WarningVariable warnings -WarningAction SilentlyContinue
            "$warnings" | Should -BeLike '*Onbekende sleutel Adcs.Sjabloon*'
        }
    }

    Context 'een bestand dat niet bestaat of niet te lezen is' {
        It 'geeft een duidelijke fout als het bestand niet bestaat' {
            $thrown = { Import-CPConfiguration -Path 'TestDrive:\bestaatniet.psd1' } | Should -Throw -PassThru
            $thrown.Exception | Should -BeOfType [System.IO.FileNotFoundException]
            $thrown.Exception.Message | Should -BeLike 'Configuratiebestand niet gevonden: *bestaatniet.psd1*'
        }

        It 'geeft een duidelijke fout bij een kapot bestand' {
            $path = 'TestDrive:\kapot.psd1'
            Set-Content -Path $path -Value '@{ Servers = '
            { Import-CPConfiguration -Path $path } | Should -Throw -ExpectedMessage '*kon niet gelezen worden*'
        }

        It 'weigert code in het bestand' {
            $path = New-ConfigFile -Values @{ Servers = '(Get-Date)' }
            { Import-CPConfiguration -Path $path } | Should -Throw -ExpectedMessage '*kon niet gelezen worden*'
        }
    }
}
