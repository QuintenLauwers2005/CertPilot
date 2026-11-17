$folders = 'Private', 'Providers', 'Targets', 'Gui', 'Public'
foreach ($folder in $folders) {
    $files = Get-ChildItem -Path "$PSScriptRoot\$folder\*.ps1" -ErrorAction SilentlyContinue
    foreach ($file in $files) {
        . $file.FullName
    }
}

$public = Get-ChildItem -Path "$PSScriptRoot\Public\*.ps1" -ErrorAction SilentlyContinue
Export-ModuleMember -Function $public.BaseName