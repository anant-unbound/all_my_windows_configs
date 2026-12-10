if ($env:TERM -ne 'dumb') {
    Invoke-Expression (&starship init powershell)
}
$env:Path += ";C:\Program Files\Neovim\bin"
