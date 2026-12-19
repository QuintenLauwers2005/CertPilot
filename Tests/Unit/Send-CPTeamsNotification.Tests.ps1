BeforeAll {
    . "$PSScriptRoot\..\..\CertPilot\Private\Write-CPLog.ps1"
    . "$PSScriptRoot\..\..\CertPilot\Private\Send-CPTeamsNotification.ps1"

    $script:secretUrl = 'https://prod-00.westeurope.logic.azure.com/workflows/geheim123/triggers/manual/paths/invoke?sig=GEHEIM'
}

Describe 'Send-CPTeamsNotification' {
    BeforeEach {
        $script:webhookFile = Join-Path $TestDrive 'webhook.txt'
        Set-Content -Path $webhookFile -Value ("  $secretUrl  ") -NoNewline
        $script:sentBody = $null

        Mock Write-CPLog { }
        Mock Invoke-RestMethod { $script:sentBody = [System.Text.Encoding]::UTF8.GetString($Body) }
    }

    It 'stuurt een Adaptive Card naar het adres uit het bestand, zonder spaties' {
        Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'Test' | Should -BeTrue
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly -ParameterFilter {
            $Uri -eq $secretUrl -and $Method -eq 'Post' -and $ContentType -like 'application/json*'
        }
        $card = $sentBody | ConvertFrom-Json
        $card.type | Should -Be 'message'
        $card.attachments[0].contentType | Should -Be 'application/vnd.microsoft.card.adaptive'
        $card.attachments[0].content.type | Should -Be 'AdaptiveCard'
    }

    It 'toont de titel in de kleur van -Style' {
        $null = Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'CertPilot: 1 mislukt' -Style Attention
        $title = ($sentBody | ConvertFrom-Json).attachments[0].content.body[0]
        $title.text | Should -Be 'CertPilot: 1 mislukt'
        $title.color | Should -Be 'Attention'
    }

    It 'zet de gegevens in een FactSet, in volgorde en als tekst' {
        $null = Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' -Fact ([ordered]@{ Certificaten = 15; 'Te vernieuwen' = 6; Mislukt = 0 })
        $factSet = ($sentBody | ConvertFrom-Json).attachments[0].content.body | Where-Object type -eq 'FactSet'
        $factSet.facts.title | Should -Be @('Certificaten', 'Te vernieuwen', 'Mislukt')
        $factSet.facts.value | Should -Be @('15', '6', '0')
    }

    It 'toont maximaal 10 details, met het aantal dat niet getoond wordt' {
        $details = 1..13 | ForEach-Object { "cert-$_ : fout" }
        $null = Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' -Detail $details
        $lines = @(($sentBody | ConvertFrom-Json).attachments[0].content.body | Where-Object { $_.text -like '- *' })
        $lines | Should -HaveCount 11
        $lines[-1].text | Should -Be '- ... en nog 3'
    }

    It 'logt de verzending, zonder het adres' {
        $null = Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'Test'
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -eq 'Teams-melding verstuurd: Test' }
        Should -Invoke Write-CPLog -Times 0 -ParameterFilter { $Message -like '*geheim123*' }
    }

    Context 'fouten: nooit een fout gooien, en het adres nooit tonen' {
        It 'waarschuwt als het bestand niet bestaat' {
            $result = Send-CPTeamsNotification -WebhookFile (Join-Path $TestDrive 'weg.txt') -Title 'T' -WarningVariable warnings -WarningAction SilentlyContinue
            $result | Should -BeFalse
            "$warnings" | Should -BeLike '*bestaat niet*'
            Should -Invoke Invoke-RestMethod -Times 0
        }

        It 'weigert een bestand zonder https-adres, zonder de inhoud te tonen' {
            Set-Content -Path $webhookFile -Value 'http://geen-https/geheim'
            $result = Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' -WarningVariable warnings -WarningAction SilentlyContinue
            $result | Should -BeFalse
            "$warnings" | Should -BeLike '*bevat geen geldig webhook-adres*'
            "$warnings" | Should -Not -BeLike '*geen-https*'
            Should -Invoke Invoke-RestMethod -Times 0
        }

        It 'gooit geen fout als Teams niet antwoordt, en verbergt het adres in de melding' {
            Mock Invoke-RestMethod { throw "Response status code does not indicate success: 404 (Not Found) for $secretUrl" }
            $ErrorActionPreference = 'Stop'
            { Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' -WarningAction SilentlyContinue } | Should -Not -Throw
            $result = Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' -WarningVariable warnings -WarningAction SilentlyContinue
            $result | Should -BeFalse
            "$warnings" | Should -BeLike '*404 (Not Found) for <webhook>*'
            "$warnings" | Should -Not -BeLike '*geheim123*'
            Should -Invoke Write-CPLog -Times 0 -ParameterFilter { $Message -like '*geheim123*' }
        }
    }
}

Describe 'Send-CPTeamsNotification bij een tijdelijke fout' {
    BeforeEach {
        $script:webhookFile = Join-Path $TestDrive 'webhook.txt'
        Set-Content -Path $webhookFile -Value $secretUrl -NoNewline
        $script:calls = 0
        Mock Write-CPLog { }
        Mock Start-Sleep { }
    }

    It 'probeert opnieuw na een netwerkfout, met de pauzes 10 en 30 seconden' {
        Mock Invoke-RestMethod {
            $script:calls++
            if ($script:calls -lt 3) { throw [System.Net.Http.HttpRequestException]::new("No such host is known. ($secretUrl)") }
        }
        Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' | Should -BeTrue
        Should -Invoke Invoke-RestMethod -Times 3 -Exactly
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 10 }
        Should -Invoke Start-Sleep -Times 1 -Exactly -ParameterFilter { $Seconds -eq 30 }
        Should -Invoke Write-CPLog -Times 1 -Exactly -ParameterFilter { $Message -eq 'Teams-melding: poging 1 mislukt, nieuwe poging over 10 seconden.' }
        Should -Invoke Write-CPLog -Times 0 -ParameterFilter { $Message -like '*geheim123*' }
    }

    It 'geeft na drie mislukte pogingen $false, zonder het adres te tonen' {
        Mock Invoke-RestMethod { throw [System.Net.Http.HttpRequestException]::new("No such host is known. ($secretUrl)") }
        $result = Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' -WarningVariable warnings -WarningAction SilentlyContinue
        $result | Should -BeFalse
        Should -Invoke Invoke-RestMethod -Times 3 -Exactly
        "$warnings" | Should -BeLike 'Teams-melding niet verstuurd: No such host is known. (<webhook>)'
    }

    It 'probeert opnieuw bij <Code> van Teams' -ForEach @(
        @{ Code = 503 }
        @{ Code = 429 }
    ) {
        Mock Invoke-RestMethod {
            $script:calls++
            if ($script:calls -eq 1) {
                throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('fout', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]$Code))
            }
        }
        Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' | Should -BeTrue
        Should -Invoke Invoke-RestMethod -Times 2 -Exactly
    }

    It 'probeert niet opnieuw bij 404: dat gaat niet vanzelf over' {
        Mock Invoke-RestMethod { throw [Microsoft.PowerShell.Commands.HttpResponseException]::new('404', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::NotFound)) }
        Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' -WarningAction SilentlyContinue | Should -BeFalse
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly
        Should -Invoke Start-Sleep -Times 0 -Exactly
    }

    It 'probeert maar een keer met een lege RetrySeconds' {
        Mock Invoke-RestMethod { throw [System.Net.Http.HttpRequestException]::new('weg') }
        Send-CPTeamsNotification -WebhookFile $webhookFile -Title 'T' -RetrySeconds @() -WarningAction SilentlyContinue | Should -BeFalse
        Should -Invoke Invoke-RestMethod -Times 1 -Exactly
    }
}

Describe 'Test-CPTransientWebError' {
    It '<Name>: <Expected>' -ForEach @(
        @{ Name = 'naam niet gevonden'; Exception = [System.Net.Http.HttpRequestException]::new('No such host is known.'); Expected = $true }
        @{ Name = 'socket'; Exception = [System.Net.Sockets.SocketException]::new(11001); Expected = $true }
        @{ Name = 'time-out'; Exception = [System.Threading.Tasks.TaskCanceledException]::new(); Expected = $true }
        @{ Name = '502'; Exception = [Microsoft.PowerShell.Commands.HttpResponseException]::new('x', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::BadGateway)); Expected = $true }
        @{ Name = '400'; Exception = [Microsoft.PowerShell.Commands.HttpResponseException]::new('x', [System.Net.Http.HttpResponseMessage]::new([System.Net.HttpStatusCode]::BadRequest)); Expected = $false }
        @{ Name = 'een gewone fout'; Exception = [System.InvalidOperationException]::new('x'); Expected = $false }
    ) {
        Test-CPTransientWebError -Exception $Exception | Should -Be $Expected
    }
}
