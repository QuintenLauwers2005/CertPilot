BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Providers\Adcs.ps1"

    # Een nagebootste CA: een root met sleutel, die een CSR tekent zoals AD CS dat doet.
    $caKey = [System.Security.Cryptography.RSA]::Create(2048)
    $caRequest = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new(
        'CN=Test-AD-CA', $caKey, [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
    $caRequest.CertificateExtensions.Add([System.Security.Cryptography.X509Certificates.X509BasicConstraintsExtension]::new($true, $false, 0, $true))
    $script:ca = $caRequest.CreateSelfSigned((Get-Date).AddDays(-1), (Get-Date).AddYears(5))

    function script:Invoke-TestCaSign {
        param([string]$Csr)
        # certreq aanvaardt ook de kop NEW CERTIFICATE REQUEST; .NET alleen CERTIFICATE REQUEST.
        $request = [System.Security.Cryptography.X509Certificates.CertificateRequest]::LoadSigningRequestPem(($Csr -replace 'NEW CERTIFICATE REQUEST', 'CERTIFICATE REQUEST'),
            [System.Security.Cryptography.HashAlgorithmName]::SHA256,
            [System.Security.Cryptography.X509Certificates.CertificateRequestLoadOptions]::UnsafeLoadCertificateExtensions,
            [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
        $serial = [byte[]]::new(8)
        [System.Security.Cryptography.RandomNumberGenerator]::Fill($serial)
        $request.Create($script:ca, (Get-Date).AddMinutes(-5), (Get-Date).AddYears(2), $serial)
    }

    # Een nagebootste certreq.exe: een functie gaat voor een programma met dezelfde naam.
    # Zo draait het echte scriptblok van de provider, zonder echte CA.
    function global:certreq.exe {
        $script:certreqArgs = $args
        $requestFile, $certificateFile, $chainFile = $args[-3], $args[-2], $args[-1]
        $script:certreqFolder = Split-Path -Path $requestFile -Parent
        switch ($script:certreqMode) {
            'Issued' {
                $csr = Get-Content -LiteralPath $requestFile -Raw
                $issued = if ($script:signOtherKey) {
                    $other = [System.Security.Cryptography.RSA]::Create(2048)
                    $otherRequest = [System.Security.Cryptography.X509Certificates.CertificateRequest]::new('CN=ander', $other,
                        [System.Security.Cryptography.HashAlgorithmName]::SHA256, [System.Security.Cryptography.RSASignaturePadding]::Pkcs1)
                    Invoke-TestCaSign -Csr $otherRequest.CreateSigningRequestPem()
                }
                else {
                    Invoke-TestCaSign -Csr $csr
                }
                # Het certificaat als Base64 met kop, de keten binair: beide vormen komen voor.
                Set-Content -LiteralPath $certificateFile -Value $issued.ExportCertificatePem() -Encoding Ascii
                $chain = [System.Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
                $null = $chain.Add([System.Security.Cryptography.X509Certificates.X509Certificate2]::new($script:ca.RawData))
                $null = $chain.Add($issued)
                [System.IO.File]::WriteAllBytes($chainFile, $chain.Export([System.Security.Cryptography.X509Certificates.X509ContentType]::Pkcs7))
                'RequestId: 5'
                'RequestId: "5"'
                'Certificate retrieved(Issued) Issued'
                $global:LASTEXITCODE = 0
            }
            'Pending' {
                'RequestId: 7'
                'RequestId: "7"'
                'Certificate request is pending: Taken Under Submission (0)'
                $global:LASTEXITCODE = 0
            }
            'Denied' {
                'RequestId: 8'
                'RequestId: "8"'
                'Certificate not issued (Denied) Denied by Policy Module'
                $global:LASTEXITCODE = 2
            }
            'TemplateLab' {
                # De echte uitvoer uit het labo, met een sjabloon dat niet bestaat.
                'RequestId: 5'
                'RequestId: "5"'
                'Certificate not issued (Denied) Denied by Policy Module  0x80094800, The request was for a certificate template that is not supported by the Active Directory Certificate Services policy: BestaatNiet.'
                'The requested certificate template is not supported by this CA. 0x80094800 (-2146875392 CERTSRV_E_UNSUPPORTED_CERT_TYPE)'
                'Certificate Request Processor: The requested certificate template is not supported by this CA. 0x80094800 (-2146875392 CERTSRV_E_UNSUPPORTED_CERT_TYPE)'
                'Denied by Policy Module  0x80094800, The request was for a certificate template that is not supported by the Active Directory Certificate Services policy: BestaatNiet.'
                $global:LASTEXITCODE = -2146875392
            }
        }
    }

    $script:credential = New-Object System.Management.Automation.PSCredential ('CERTPILOT\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force))
    $script:authority = 'DC1.certpilot.local\Test-AD-CA'
}

AfterAll {
    Remove-Item -Path 'Function:\certreq.exe' -ErrorAction SilentlyContinue
}

Describe 'Request-CPAdcsCertificate' {
    BeforeEach {
        $script:certreqMode = 'Issued'
        $script:signOtherKey = $false
        $script:savedLocalAppData = $env:LOCALAPPDATA
        $env:LOCALAPPDATA = (New-Item -ItemType Directory -Path (Join-Path $TestDrive ([guid]::NewGuid())) -Force).FullName
        Mock Write-CPLog { }
        Mock Invoke-Command { & $ScriptBlock @ArgumentList }
    }

    AfterEach {
        $env:LOCALAPPDATA = $script:savedLocalAppData
    }

    It 'geeft een CertPilot.IssuedCertificate met een PFX: certificaat, sleutel en keten' {
        $result = Request-CPAdcsCertificate -DnsName 'web.certpilot.local', 'www.certpilot.local' -CertificationAuthority $authority -Credential $credential -Confirm:$false

        $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.IssuedCertificate'
        $result.Provider | Should -Be 'Adcs'
        $result.Subject | Should -Be 'CN=web.certpilot.local'
        $result.DnsNames | Should -Be @('web.certpilot.local', 'www.certpilot.local')
        $result.PfxPath | Should -BeLike "$env:LOCALAPPDATA\CertPilot\Adcs\web.certpilot.local\$($result.Thumbprint).pfx"

        $plain = [System.Net.NetworkCredential]::new('', $result.PfxPassword).Password
        $pfx = [System.Security.Cryptography.X509Certificates.X509Certificate2Collection]::new()
        $pfx.Import($result.PfxPath, $plain, [System.Security.Cryptography.X509Certificates.X509KeyStorageFlags]::EphemeralKeySet)
        $leaf = @($pfx | Where-Object HasPrivateKey)
        $leaf | Should -HaveCount 1
        $leaf[0].Thumbprint | Should -Be $result.Thumbprint
        $leaf[0].Issuer | Should -Be 'CN=Test-AD-CA'
        ($leaf[0].Extensions | Where-Object { $_.Oid.Value -eq '2.5.29.17' }).Format($false) | Should -BeLike '*web.certpilot.local*www.certpilot.local*'
        @($pfx | Where-Object { -not $_.HasPrivateKey }).Thumbprint | Should -Be $script:ca.Thumbprint
    }

    It 'dient in op de CA-server, met de CA, het sjabloon en het account' {
        $null = Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority $authority -Template 'CertPilotWeb' -Credential $credential -Confirm:$false
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter {
            $ComputerName -eq 'DC1.certpilot.local' -and $Credential.UserName -eq 'CERTPILOT\admin' -and
            $ScriptBlock.ToString() -like '*CertPilot:adcs-submit*'
        }
        $script:certreqArgs[0..5] | Should -Be @('-submit', '-q', '-config', $authority, '-attrib', 'CertificateTemplate:CertPilotWeb')
    }

    It 'gebruikt -Server in plaats van de server uit de CA, en WebServer als standaardsjabloon' {
        $null = Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority $authority -Server '192.168.56.10' -Confirm:$false
        Should -Invoke Invoke-Command -Times 1 -Exactly -ParameterFilter { $ComputerName -eq '192.168.56.10' -and -not $PesterBoundParameters.ContainsKey('Credential') }
        $script:certreqArgs[5] | Should -Be 'CertificateTemplate:WebServer'
    }

    It 'ruimt de tijdelijke map op de CA-server op' {
        $null = Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority $authority -Confirm:$false
        $script:certreqFolder | Should -BeLike "$env:TEMP\CertPilot-*"
        Test-Path -LiteralPath $script:certreqFolder | Should -BeFalse
    }

    It 'meldt een aanvraag die op goedkeuring wacht, met het aanvraagnummer' {
        $script:certreqMode = 'Pending'
        { Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority $authority -Confirm:$false } |
            Should -Throw -ExpectedMessage 'AD CS-aanvraag voor web.certpilot.local mislukt: de aanvraag 7 wacht op goedkeuring door een beheerder van de CA.'
        Get-ChildItem -Path $env:LOCALAPPDATA -Recurse -Filter '*.pfx' | Should -BeNullOrEmpty
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Level -eq 'Error' }
    }

    It 'geeft de reden als de CA weigert' {
        $script:certreqMode = 'Denied'
        { Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority $authority -Confirm:$false } |
            Should -Throw -ExpectedMessage 'AD CS-aanvraag voor web.certpilot.local mislukt: certreq gaf geen certificaat (aanvraag 8, exit code 2): Certificate not issued (Denied) Denied by Policy Module'
    }

    It 'geeft de reden maar een keer, met de foutcode, ook als certreq ze herhaalt' {
        $script:certreqMode = 'TemplateLab'
        { Request-CPAdcsCertificate -DnsName 'adcs-fout.certpilot.local' -CertificationAuthority $authority -Template 'BestaatNiet' -Confirm:$false } |
            Should -Throw -ExpectedMessage ('AD CS-aanvraag voor adcs-fout.certpilot.local mislukt: certreq gaf geen certificaat (aanvraag 5, exit code -2146875392): ' +
                'Certificate not issued (Denied) Denied by Policy Module 0x80094800, The request was for a certificate template that is not supported by the Active Directory Certificate Services policy: BestaatNiet. ' +
                '(CERTSRV_E_UNSUPPORTED_CERT_TYPE)')
    }

    It 'weigert een certificaat dat niet bij de sleutel past' {
        $script:signOtherKey = $true
        { Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority $authority -Confirm:$false } |
            Should -Throw -ExpectedMessage '*past niet bij de sleutel van de aanvraag.'
        Get-ChildItem -Path $env:LOCALAPPDATA -Recurse -Filter '*.pfx' | Should -BeNullOrEmpty
    }

    It 'laat een fout bij remoting door, met de naam' {
        Mock Invoke-Command { throw 'WinRM cannot complete the operation' }
        { Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority $authority -Confirm:$false } |
            Should -Throw -ExpectedMessage 'AD CS-aanvraag voor web.certpilot.local mislukt: WinRM cannot complete the operation'
    }

    It 'weigert een CA zonder server' {
        { Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority 'Test-AD-CA' -Confirm:$false } | Should -Throw
    }

    It 'doet niets met -WhatIf' {
        $null = Request-CPAdcsCertificate -DnsName 'web.certpilot.local' -CertificationAuthority $authority -WhatIf
        Should -Invoke Invoke-Command -Times 0
    }
}
