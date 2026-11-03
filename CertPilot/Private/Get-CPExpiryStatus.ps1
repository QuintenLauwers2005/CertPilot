function Get-CPExpiryStatus {
    [CmdletBinding()]
    [OutputType([string])]
    param(
        # Negatief betekent dat het certificaat al vervallen is, dus geen ondergrens.
        [Parameter(Mandatory)]
        [int]$DaysRemaining,

        [ValidateRange(1, 3650)]
        [int]$CriticalDays = 7,

        [ValidateRange(1, 3650)]
        [int]$WarningDays = 30
    )

    # Elke drempel kan apart geldig zijn terwijl de combinatie dat niet is.
    if ($CriticalDays -ge $WarningDays) {
        throw [System.ArgumentException]::new(
            "CriticalDays ($CriticalDays) moet kleiner zijn dan WarningDays ($WarningDays)."
        )
    }

    if ($DaysRemaining -lt 0) {
        'Vervallen'
    }
    elseif ($DaysRemaining -lt $CriticalDays) {
        'Kritiek'
    }
    elseif ($DaysRemaining -lt $WarningDays) {
        'Waarschuwing'
    }
    else {
        'OK'
    }
}
