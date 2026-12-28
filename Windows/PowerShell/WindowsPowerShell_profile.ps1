if ($env:TERM -ne 'dumb') {
    Invoke-Expression (&starship init powershell)
}
$env:Path += ";C:\Program Files\Neovim\bin"

# Git tab-completion
Import-Module posh-git

# Fuzzy branch switcher using fzf
function gb {
    $branch = git branch --format='%(refname:short)' | fzf
    if ($branch) { git switch $branch }
}
