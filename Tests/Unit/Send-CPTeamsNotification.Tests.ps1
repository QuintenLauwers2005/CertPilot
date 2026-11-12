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
