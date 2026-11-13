BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Get-CPDnsNodeName.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Add-CPDnsTxtRecord.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Remove-CPDnsTxtRecord.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Wait-CPDnsTxtRecord.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Add-CPHttpChallenge.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Wait-CPHttpChallenge.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Remove-CPHttpChallenge.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Providers\Acme.ps1"

    # Lege versies van de cmdlets van Posh-ACME. Posh-ACME staat niet op de CI-server,
    # en zo hangen de tests ook lokaal niet af van de echte module. De tests geven
    # ze gedrag met Mock.
    function Set-PAServer { [CmdletBinding()] param($DirectoryUrl) }
    function Get-PAAccount { [CmdletBinding()] param([switch]$List, $Status) }
    function Set-PAAccount { [CmdletBinding()] param($ID) }
    function New-PAAccount { [CmdletBinding()] param([switch]$AcceptTOS) }
    function New-PAOrder { [CmdletBinding()] param($Domain, $KeyLength, $PfxPassSecure, [switch]$AlwaysNewKey, [switch]$Force) }
    function Get-PAAuthorization { [CmdletBinding()] param($AuthURLs) }
    function Get-KeyAuthorization { [CmdletBinding()] param($Token, [switch]$ForDNS) }
    function Send-ChallengeAck { [CmdletBinding()] param($ChallengeUrl) }
    function Get-PAOrder { [CmdletBinding()] param($Name, [switch]$Refresh) }
    function Submit-OrderFinalize { [CmdletBinding()] param($Order) }
    function Complete-PAOrder { [CmdletBinding()] param($Order) }

    function New-Authorization {
        param([string]$Name, [string]$Status = 'pending', [string]$ErrorDetail, [string]$ErrorType = 'dns-01')
        $challenges = foreach ($type in 'dns-01', 'http-01') {
            $challenge = [PSCustomObject]@{ type = $type; error = $null }
            if ($ErrorDetail -and $type -eq $ErrorType) { $challenge.error = [PSCustomObject]@{ detail = $ErrorDetail } }
            $challenge
        }
        [PSCustomObject]@{
            identifier  = [PSCustomObject]@{ type = 'dns'; value = $Name }
            status      = $Status
            DNS01Token  = "token-$Name"
            DNS01Url    = "https://ca/challenge/$Name"
            HTTP01Token = "httptoken_$($Name -replace '[^A-Za-z0-9]', '-')"
            HTTP01Url   = "https://ca/http/$Name"
            challenges  = @($challenges)
        }
    }

    $script:requestParameters = @{
        DnsName      = 'web1.certpilot.local'
        DirectoryUrl = 'https://localhost:9000/acme/acme/directory'
        ZoneName     = 'certpilot.local'
        DnsServer    = '192.168.56.10'
    }
}

Describe 'Request-CPAcmeCertificate' {
    BeforeEach {
        # Houdt de volgorde van de stappen bij.
        $script:steps = New-Object System.Collections.Generic.List[string]
        $script:acknowledged = $false
        $script:names = @('web1.certpilot.local')
        $script:orderStatus = 'pending'

        Mock Write-CPLog { }
        Mock Start-Sleep { }
        Mock Set-PAServer { }
        Mock Get-PAAccount { [PSCustomObject]@{ id = 'acct-1'; status = 'valid' } }
        Mock Set-PAAccount { }
        Mock New-PAAccount { }
        Mock New-PAOrder { [PSCustomObject]@{ Name = 'web1.certpilot.local'; status = $script:orderStatus; authorizations = @('https://ca/authz/1') } }
        Mock Get-PAAuthorization {
            foreach ($name in $script:names) {
                New-Authorization -Name $name -Status $(if ($script:acknowledged) { 'valid' } else { 'pending' })
            }
        }
        Mock Get-KeyAuthorization { "txt-$Token" }
        Mock Add-CPDnsTxtRecord { $script:steps.Add("add $RecordName") }
        Mock Wait-CPDnsTxtRecord { $script:steps.Add("wait $RecordName") }
        Mock Send-ChallengeAck { $script:steps.Add("ack $ChallengeUrl"); $script:acknowledged = $true }
        Mock Remove-CPDnsTxtRecord { $script:steps.Add("remove $RecordName") }
        Mock Add-CPHttpChallenge { $script:steps.Add("http-add $DnsName") }
        Mock Wait-CPHttpChallenge { $script:steps.Add("http-wait $DnsName") }
        Mock Remove-CPHttpChallenge { $script:steps.Add("http-remove $DnsName") }
        Mock Get-PAOrder { [PSCustomObject]@{ Name = $Name; status = $(if ($script:steps -contains 'finalize') { 'valid' } else { 'ready' }) } }
        Mock Submit-OrderFinalize { $script:steps.Add('finalize') }
        Mock Complete-PAOrder {
            $script:steps.Add('complete')
            [PSCustomObject]@{
                Subject = 'CN=web1.certpilot.local'; Thumbprint = 'ABC123'; NotBefore = [datetime]'2026-11-10'
                NotAfter = [datetime]'2026-12-27'; PfxFullChain = 'C:\posh\fullchain.pfx'; PfxFile = 'C:\posh\cert.pfx'
            }
        }
    }

    Context 'een geslaagde aanvraag' {
        It 'doorloopt de stappen in de juiste volgorde' {
            $null = Request-CPAcmeCertificate @requestParameters
            $script:steps | Should -Be @(
                'add _acme-challenge.web1.certpilot.local'
                'wait _acme-challenge.web1.certpilot.local'
                'ack https://ca/challenge/web1.certpilot.local'
                'remove _acme-challenge.web1.certpilot.local'
                'finalize'
                'complete'
            )
        }

        It 'geeft een CertPilot.IssuedCertificate met het PFX met de volledige keten' {
            $result = Request-CPAcmeCertificate @requestParameters
            $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.IssuedCertificate'
            $result.Provider | Should -Be 'Acme'
            $result.Thumbprint | Should -Be 'ABC123'
            $result.PfxPath | Should -Be 'C:\posh\fullchain.pfx'
            $result.DnsNames | Should -Be @('web1.certpilot.local')
        }

        It 'zet de waarde van Get-KeyAuthorization in het TXT-record' {
            $null = Request-CPAcmeCertificate @requestParameters
            Should -Invoke Get-KeyAuthorization -Times 1 -Exactly -ParameterFilter { $Token -eq 'token-web1.certpilot.local' -and $ForDNS }
            Should -Invoke Add-CPDnsTxtRecord -Times 1 -Exactly -ParameterFilter {
                $Value -eq 'txt-token-web1.certpilot.local' -and $ZoneName -eq 'certpilot.local' -and $DnsServer -eq '192.168.56.10'
            }
        }

        It 'maakt per naam een record, en wacht op alle records voor de CA controleert' {
            $script:names = @('web1.certpilot.local', 'www.certpilot.local')
            $null = Request-CPAcmeCertificate @requestParameters -DnsName 'web1.certpilot.local', 'www.certpilot.local'
            $script:steps[0..3] | Should -Be @(
                'add _acme-challenge.web1.certpilot.local'
                'add _acme-challenge.www.certpilot.local'
                'wait _acme-challenge.web1.certpilot.local'
                'wait _acme-challenge.www.certpilot.local'
            )
            Should -Invoke Remove-CPDnsTxtRecord -Times 2 -Exactly
        }

        It 'zet het record voor een wildcard op de naam zonder *' {
            # Volgens ACME heeft de identifier van *.certpilot.local de waarde certpilot.local.
            $script:names = @('certpilot.local')
            $null = Request-CPAcmeCertificate @requestParameters -DnsName '*.certpilot.local'
            Should -Invoke Add-CPDnsTxtRecord -Times 1 -Exactly -ParameterFilter { $RecordName -eq '_acme-challenge.certpilot.local' }
        }

        It 'vraagt een nieuwe sleutel en een eigen PFX-wachtwoord' {
            $null = Request-CPAcmeCertificate @requestParameters -KeyLength 'ec-256'
            Should -Invoke New-PAOrder -Times 1 -Exactly -ParameterFilter {
                $AlwaysNewKey -and $Force -and $KeyLength -eq 'ec-256' -and
                $PfxPassSecure -is [securestring] -and $PfxPassSecure.Length -eq 32
            }
        }

        It 'maakt bij elke aanvraag een ander PFX-wachtwoord' {
            $first = (Request-CPAcmeCertificate @requestParameters).PfxPassword
            $script:steps.Clear(); $script:acknowledged = $false
            $second = (Request-CPAcmeCertificate @requestParameters).PfxPassword
            $first | Should -BeOfType [securestring]
            [pscredential]::new('x', $first).GetNetworkCredential().Password |
                Should -Not -Be ([pscredential]::new('x', $second).GetNetworkCredential().Password)
        }

        It 'gebruikt een bestaand geldig account' {
            $null = Request-CPAcmeCertificate @requestParameters
            Should -Invoke Set-PAServer -Times 1 -Exactly -ParameterFilter { $DirectoryUrl -eq 'https://localhost:9000/acme/acme/directory' }
            Should -Invoke Set-PAAccount -Times 1 -Exactly -ParameterFilter { $ID -eq 'acct-1' }
            Should -Invoke New-PAAccount -Times 0
        }

        It 'maakt een account aan als er geen geldig is' {
            Mock Get-PAAccount { }
            $null = Request-CPAcmeCertificate @requestParameters
            Should -Invoke New-PAAccount -Times 1 -Exactly -ParameterFilter { $AcceptTOS }
        }

        It 'slaat de challenges over als de order al klaar is' {
            $script:orderStatus = 'ready'
            $result = Request-CPAcmeCertificate @requestParameters
            Should -Invoke Add-CPDnsTxtRecord -Times 0
            Should -Invoke Send-ChallengeAck -Times 0
            $result.Thumbprint | Should -Be 'ABC123'
        }

        It 'geeft DnsCredential alleen door als die is opgegeven' {
            $dnsCredential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\dns', (ConvertTo-SecureString 'x' -AsPlainText -Force))
            $null = Request-CPAcmeCertificate @requestParameters
            Should -Invoke Add-CPDnsTxtRecord -Times 1 -Exactly -ParameterFilter { -not $PesterBoundParameters.ContainsKey('Credential') }

            $script:steps.Clear(); $script:acknowledged = $false
            $null = Request-CPAcmeCertificate @requestParameters -DnsCredential $dnsCredential
            Should -Invoke Add-CPDnsTxtRecord -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\dns' }
            Should -Invoke Remove-CPDnsTxtRecord -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\dns' }
        }

        It 'logt het begin en de uitgifte' {
            $null = Request-CPAcmeCertificate @requestParameters
            Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like 'ACME-aanvraag gestart voor web1.certpilot.local*' }
            Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like 'Certificaat uitgegeven voor web1.certpilot.local: thumbprint ABC123*' }
        }
    }

    Context 'fouten' {
        It 'geeft de reden van de CA door als de challenge afgekeurd wordt, en ruimt op' {
            Mock Get-PAAuthorization {
                $status = if ($script:acknowledged) { 'invalid' } else { 'pending' }
                New-Authorization -Name 'web1.certpilot.local' -Status $status -ErrorDetail 'There was a problem with a DNS query'
            }
            { Request-CPAcmeCertificate @requestParameters } |
                Should -Throw -ExpectedMessage 'ACME-aanvraag voor web1.certpilot.local mislukt: De CA keurde de DNS-01-challenge af. web1.certpilot.local: There was a problem with a DNS query'
            Should -Invoke Remove-CPDnsTxtRecord -Times 1 -Exactly
            Should -Invoke Complete-PAOrder -Times 0
            Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
        }

        It 'laat de CA niet controleren als het record niet verschijnt, en ruimt op' {
            Mock Wait-CPDnsTxtRecord { throw [System.TimeoutException]::new('TXT-record verscheen niet') }
            { Request-CPAcmeCertificate @requestParameters } | Should -Throw -ExpectedMessage '*TXT-record verscheen niet*'
            Should -Invoke Send-ChallengeAck -Times 0
            Should -Invoke Remove-CPDnsTxtRecord -Times 1 -Exactly
        }

        It 'ruimt alleen de records op die aangemaakt werden' {
            $script:names = @('web1.certpilot.local', 'www.certpilot.local')
            Mock Add-CPDnsTxtRecord {
                if ($RecordName -like '*www*') { throw 'DC1 antwoordt niet' }
                $script:steps.Add("add $RecordName")
            }
            { Request-CPAcmeCertificate @requestParameters -DnsName 'web1.certpilot.local', 'www.certpilot.local' } | Should -Throw '*DC1 antwoordt niet*'
            Should -Invoke Remove-CPDnsTxtRecord -Times 1 -Exactly -ParameterFilter { $RecordName -eq '_acme-challenge.web1.certpilot.local' }
        }

        It 'stopt na de time-out als de CA blijft wachten' {
            Mock Get-PAAuthorization { New-Authorization -Name 'web1.certpilot.local' -Status 'pending' }
            { Request-CPAcmeCertificate @requestParameters -ValidationTimeoutSeconds 10 } |
                Should -Throw -ExpectedMessage '*niet goed binnen 10 seconden*'
            Should -Invoke Start-Sleep -Times 4 -Exactly
            Should -Invoke Remove-CPDnsTxtRecord -Times 1 -Exactly
        }

        It 'geeft een duidelijke fout als de order niet geldig wordt' {
            Mock Get-PAOrder { [PSCustomObject]@{ Name = $Name; status = 'invalid' } }
            { Request-CPAcmeCertificate @requestParameters } |
                Should -Throw -ExpectedMessage 'ACME-aanvraag voor web1.certpilot.local kon niet afgerond worden: de order heeft status invalid in plaats van valid.'
            Should -Invoke Complete-PAOrder -Times 0
        }

        It 'geeft een duidelijke fout als de ACME-server niet bereikbaar is' {
            Mock Set-PAServer { throw 'No connection could be made' }
            { Request-CPAcmeCertificate @requestParameters } | Should -Throw -ExpectedMessage '*mislukt: No connection could be made'
            Should -Invoke New-PAOrder -Times 0
            Should -Invoke Add-CPDnsTxtRecord -Times 0
        }

        It 'zegt hoe je Posh-ACME installeert als het ontbreekt' {
            Mock Get-Command -ParameterFilter { $Name -eq 'New-PAOrder' } { }
            Mock Import-Module -ParameterFilter { $Name -eq 'Posh-ACME' } { throw 'not found' }
            { Request-CPAcmeCertificate @requestParameters } | Should -Throw -ExpectedMessage '*Install-Module Posh-ACME -Scope CurrentUser*'
        }

        It 'weigert een directory-adres zonder https' {
            { Request-CPAcmeCertificate @requestParameters -DirectoryUrl 'http://localhost:9000/acme/acme/directory' } | Should -Throw
        }
    }

    Context 'HTTP-01' {
        BeforeEach {
            $script:httpParameters = @{
                DnsName      = 'web1.certpilot.local'
                DirectoryUrl = 'https://localhost:9000/acme/acme/directory'
                Challenge    = 'Http01'
                WebServer    = '192.168.56.20'
            }
        }

        It 'doorloopt de stappen met de HTTP-functies, en raakt DNS niet aan' {
            $result = Request-CPAcmeCertificate @httpParameters
            $script:steps | Should -Be @(
                'http-add web1.certpilot.local'
                'http-wait web1.certpilot.local'
                'ack https://ca/http/web1.certpilot.local'
                'http-remove web1.certpilot.local'
                'finalize'
                'complete'
            )
            Should -Invoke Add-CPDnsTxtRecord -Times 0
            Should -Invoke Remove-CPDnsTxtRecord -Times 0
            $result.Thumbprint | Should -Be 'ABC123'
        }

        It 'gebruikt de key authorization zonder -ForDNS, met het HTTP-01-token' {
            $null = Request-CPAcmeCertificate @httpParameters
            Should -Invoke Get-KeyAuthorization -Times 1 -Exactly -ParameterFilter { $Token -eq 'httptoken_web1-certpilot-local' -and -not $ForDNS }
            Should -Invoke Add-CPHttpChallenge -Times 1 -Exactly -ParameterFilter {
                $ComputerName -eq '192.168.56.20' -and $DnsName -eq 'web1.certpilot.local' -and
                $Token -eq 'httptoken_web1-certpilot-local' -and $Value -eq 'txt-httptoken_web1-certpilot-local'
            }
            Should -Invoke Wait-CPHttpChallenge -Times 1 -Exactly -ParameterFilter { $Value -eq 'txt-httptoken_web1-certpilot-local' }
        }

        It 'plaatst per naam een bestand, en wacht op alle bestanden voor de CA controleert' {
            $script:names = @('web1.certpilot.local', 'www.certpilot.local')
            $null = Request-CPAcmeCertificate @httpParameters -DnsName 'web1.certpilot.local', 'www.certpilot.local'
            $script:steps[0..3] | Should -Be @('http-add web1.certpilot.local', 'http-add www.certpilot.local', 'http-wait web1.certpilot.local', 'http-wait www.certpilot.local')
        }

        It 'geeft Credential door aan de webserver, ook via de oude naam DnsCredential' {
            $credential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\Administrator', (ConvertTo-SecureString 'x' -AsPlainText -Force))
            $null = Request-CPAcmeCertificate @httpParameters -DnsCredential $credential
            Should -Invoke Add-CPHttpChallenge -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\Administrator' }
            Should -Invoke Remove-CPHttpChallenge -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CERTPILOT\Administrator' }
        }

        It 'geeft de reden van de CA door uit de http-01-challenge, en ruimt op' {
            Mock Get-PAAuthorization {
                $status = if ($script:acknowledged) { 'invalid' } else { 'pending' }
                New-Authorization -Name 'web1.certpilot.local' -Status $status -ErrorType 'http-01' -ErrorDetail 'Connection refused'
            }
            { Request-CPAcmeCertificate @httpParameters } |
                Should -Throw -ExpectedMessage 'ACME-aanvraag voor web1.certpilot.local mislukt: De CA keurde de HTTP-01-challenge af. web1.certpilot.local: Connection refused'
            Should -Invoke Remove-CPHttpChallenge -Times 1 -Exactly
            Should -Invoke Complete-PAOrder -Times 0
        }

        It 'laat de CA niet controleren als het bestand niet bereikbaar is, en ruimt op' {
            Mock Wait-CPHttpChallenge { throw [System.TimeoutException]::new('gaf de verwachte inhoud niet') }
            { Request-CPAcmeCertificate @httpParameters } | Should -Throw -ExpectedMessage '*gaf de verwachte inhoud niet*'
            Should -Invoke Send-ChallengeAck -Times 0
            Should -Invoke Remove-CPHttpChallenge -Times 1 -Exactly
        }

        It 'ruimt niets op als het plaatsen al mislukte' {
            Mock Add-CPHttpChallenge { throw 'geen site met een http-binding op poort 80' }
            { Request-CPAcmeCertificate @httpParameters } | Should -Throw -ExpectedMessage '*geen site met een http-binding*'
            Should -Invoke Remove-CPHttpChallenge -Times 0
        }

        It 'weigert een wildcard voor er iets naar de CA gaat' {
            { Request-CPAcmeCertificate @httpParameters -DnsName '*.certpilot.local' } |
                Should -Throw -ExpectedMessage 'HTTP-01 kan geen wildcardcertificaat aanvragen (`*.certpilot.local). Gebruik DNS-01.'
            Should -Invoke Set-PAServer -Times 0
        }

        It 'weigert HTTP-01 zonder -WebServer' {
            $httpParameters.Remove('WebServer')
            { Request-CPAcmeCertificate @httpParameters } | Should -Throw -ExpectedMessage 'Voor HTTP-01 is -WebServer nodig.'
            Should -Invoke Set-PAServer -Times 0
        }

        It 'logt welke challenge gebruikt wordt' {
            $null = Request-CPAcmeCertificate @httpParameters
            Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -like 'ACME-aanvraag gestart voor web1.certpilot.local*met HTTP-01' }
        }
    }

    It 'weigert DNS-01 zonder zone of DNS-server' {
        { Request-CPAcmeCertificate -DnsName 'web1.certpilot.local' -DirectoryUrl 'https://ca/dir' -ZoneName 'certpilot.local' } |
            Should -Throw -ExpectedMessage 'Voor DNS-01 zijn -ZoneName en -DnsServer nodig.'
        Should -Invoke Set-PAServer -Times 0
    }

    It 'doet niets met -WhatIf' {
        Request-CPAcmeCertificate @requestParameters -WhatIf
        Should -Invoke Set-PAServer -Times 0
        Should -Invoke New-PAOrder -Times 0
    }
}
