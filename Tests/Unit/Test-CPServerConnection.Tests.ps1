BeforeAll {
    Import-Module "$PSScriptRoot\..\..\CertPilot\CertPilot.psd1" -Force

    $script:credential = [System.Management.Automation.PSCredential]::new('CONTOSO\admin', (ConvertTo-SecureString 'x' -AsPlainText -Force))

    function Invoke-ConnectionTest {
        param([string[]]$ComputerName, [System.Management.Automation.PSCredential]$Credential = [System.Management.Automation.PSCredential]::Empty)
        InModuleScope CertPilot -Parameters @{ ComputerName = $ComputerName; Credential = $Credential } {
            param($ComputerName, $Credential)
            Test-CPServerConnection -ComputerName $ComputerName -Credential $Credential
        }
    }

    # Een fout zoals Invoke-Command ze geeft, met de foutcode van WinRM.
    function New-RemotingError {
        param([string]$Message, [int]$Code = 0)
        $exception = [System.Management.Automation.Remoting.PSRemotingTransportException]::new($Message)
        $exception.ErrorCode = $Code
        [System.Management.Automation.ErrorRecord]::new($exception, 'PSSessionStateBroken', 'OpenError', $null)
    }
}

AfterAll {
    Remove-Module CertPilot -ErrorAction SilentlyContinue
}

Describe 'Test-CPServerConnection' {
    BeforeEach {
        Mock Test-CPTcpPort -ModuleName CertPilot { $true }
        Mock Invoke-Command -ModuleName CertPilot { [PSCustomObject]@{ IsAdmin = $true; IIS = $true } }
    }

    It 'is in orde met adminrechten en IIS' {
        $result = Invoke-ConnectionTest -ComputerName '192.168.56.20' -Credential $script:credential
        $result.PSObject.TypeNames[0] | Should -Be 'CertPilot.ConnectionTest'
        $result.Status | Should -Be 'OK'
        $result.Message | Should -Be 'Verbonden als administrator. IIS draait.'
        Should -Invoke Test-CPTcpPort -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $ComputerName -eq '192.168.56.20' -and $Port -eq 5985 }
        Should -Invoke Invoke-Command -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { $Credential.UserName -eq 'CONTOSO\admin' }
    }

    It 'gebruikt het eigen Windows-account zonder -Credential' {
        $null = Invoke-ConnectionTest -ComputerName 'localhost'
        Should -Invoke Invoke-Command -ModuleName CertPilot -Times 1 -Exactly -ParameterFilter { -not $PesterBoundParameters.ContainsKey('Credential') }
    }

    It 'test elke server apart' {
        $results = @(Invoke-ConnectionTest -ComputerName '10.0.0.1', '10.0.0.2')
        $results.ComputerName | Should -Be @('10.0.0.1', '10.0.0.2')
    }

    It 'meldt een naam die niet bestaat, zonder verder te testen' {
        $result = Invoke-ConnectionTest -ComputerName 'bestaat-niet.invalid'
        $result.Status | Should -Be 'Fout'
        $result.Message | Should -BeLike 'De naam bestaat-niet.invalid is onbekend.*'
        Should -Invoke Test-CPTcpPort -ModuleName CertPilot -Times 0 -Exactly
    }

    It 'legt uit hoe WinRM aan te zetten op <Name>' -ForEach @(
        @{ Name = 'een server'; Computer = '10.0.0.1'; Expected = 'De server antwoordt niet op poort 5985*Enable-PSRemoting*firewall*' }
        @{ Name = 'deze pc'; Computer = 'localhost'; Expected = 'Remoting staat niet aan op deze pc. Voer een keer Enable-PSRemoting uit*als administrator.' }
    ) {
        Mock Test-CPTcpPort -ModuleName CertPilot { $false }
        $result = Invoke-ConnectionTest -ComputerName $Computer
        $result.Status | Should -Be 'Fout'
        $result.Message | Should -BeLike $Expected
        Should -Invoke Invoke-Command -ModuleName CertPilot -Times 0 -Exactly
    }

    Context 'aanmelden mislukt' {
        It '<Name>' -ForEach @(
            @{ Name = 'toegang geweigerd op deze pc, zonder account: PowerShell als administrator'
                Computer = 'localhost'; WithCredential = $false; Text = 'Access is denied.'; Code = 5
                Expected = 'Toegang geweigerd. Start PowerShell als administrator*' }
            @{ Name = 'toegang geweigerd op een server: het account en het secure channel'
                Computer = '10.0.0.1'; WithCredential = $true; Text = 'Connecting to remote server 10.0.0.1 failed: Access is denied.'; Code = 5
                Expected = 'Toegang geweigerd. Heeft het account adminrechten*Test-ComputerSecureChannel*' }
            @{ Name = 'toegang geweigerd in een Nederlandse Windows'
                Computer = '10.0.0.1'; WithCredential = $true; Text = 'Toegang geweigerd.'; Code = 0
                Expected = 'Toegang geweigerd. Heeft het account*' }
            @{ Name = 'een IP-adres buiten TrustedHosts: het commando om het toe te voegen'
                Computer = '10.0.0.1'; WithCredential = $true; Text = 'The WinRM client cannot process the request ... the TrustedHosts configuration setting.'; Code = 0
                Expected = "Deze pc vertrouwt 10.0.0.1 nog niet.*Set-Item WSMan:\localhost\Client\TrustedHosts -Value '10.0.0.1' -Concatenate" }
            @{ Name = 'Kerberos: de volledige naam'
                Computer = '10.0.0.1'; WithCredential = $true; Text = 'WinRM cannot process the request. Kerberos authentication error.'; Code = 0
                Expected = 'Aanmelden met Kerberos mislukte*volledige naam*' }
            @{ Name = 'een andere fout: de tekst van Windows'
                Computer = '10.0.0.1'; WithCredential = $true; Text = 'Iets onverwachts.'; Code = 0
                Expected = 'Aanmelden mislukte: Iets onverwachts.' }
        ) {
            $script:remotingError = New-RemotingError -Message $Text -Code $Code
            Mock Invoke-Command -ModuleName CertPilot { throw $script:remotingError }
            $credential = if ($WithCredential) { $script:credential } else { [System.Management.Automation.PSCredential]::Empty }
            $result = Invoke-ConnectionTest -ComputerName $Computer -Credential $credential
            $result.Status | Should -Be 'Fout'
            $result.Message | Should -BeLike $Expected
        }
    }

    Context 'verbonden, met een opmerking' {
        It 'zonder adminrechten' {
            Mock Invoke-Command -ModuleName CertPilot { [PSCustomObject]@{ IsAdmin = $false; IIS = $true } }
            $result = Invoke-ConnectionTest -ComputerName '10.0.0.1'
            $result.Status | Should -Be 'Let op'
            $result.Message | Should -BeLike '*geen administrator*'
        }

        It 'zonder IIS op een server: alleen Remote Desktop' {
            Mock Invoke-Command -ModuleName CertPilot { [PSCustomObject]@{ IsAdmin = $true; IIS = $false } }
            (Invoke-ConnectionTest -ComputerName '10.0.0.1').Message | Should -BeLike '*IIS draait niet*Remote Desktop*'
        }

        It 'zonder IIS op deze pc: hoe IIS aan te zetten' {
            Mock Invoke-Command -ModuleName CertPilot { [PSCustomObject]@{ IsAdmin = $true; IIS = $false } }
            $result = Invoke-ConnectionTest -ComputerName 'localhost'
            $result.Status | Should -Be 'Let op'
            $result.Message | Should -BeLike '*IIS staat niet op deze pc*Windows-onderdelen*'
        }
    }
}

Describe 'Test-CPLocalComputer' {
    It '<Name> is <Expected>' -ForEach @(
        @{ Name = 'localhost'; Expected = $true }
        @{ Name = '127.0.0.1'; Expected = $true }
        @{ Name = '::1'; Expected = $true }
        @{ Name = '.'; Expected = $true }
        @{ Name = '192.168.56.20'; Expected = $false }
        @{ Name = 'web1.contoso.local'; Expected = $false }
    ) {
        InModuleScope CertPilot -Parameters @{ Name = $Name } { param($Name) Test-CPLocalComputer -ComputerName $Name } | Should -Be $Expected
    }

    It 'herkent de eigen computernaam' {
        InModuleScope CertPilot { Test-CPLocalComputer -ComputerName ([Environment]::MachineName) } | Should -BeTrue
    }
}

Describe 'Test-CPTcpPort' {
    It 'geeft True voor een poort die luistert, en False voor een gesloten poort' {
        $listener = [System.Net.Sockets.TcpListener]::new([System.Net.IPAddress]::Loopback, 0)
        $listener.Start()
        try {
            $port = $listener.LocalEndpoint.Port
            InModuleScope CertPilot -Parameters @{ Port = $port } { param($Port) Test-CPTcpPort -ComputerName '127.0.0.1' -Port $Port -TimeoutMilliseconds 2000 } | Should -BeTrue
        }
        finally {
            $listener.Stop()
        }
        InModuleScope CertPilot -Parameters @{ Port = $port } { param($Port) Test-CPTcpPort -ComputerName '127.0.0.1' -Port $Port -TimeoutMilliseconds 500 } | Should -BeFalse
    }
}
